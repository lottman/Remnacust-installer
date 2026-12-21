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
HELPER_BUNDLE_SHA256='d6c4f77c3a5bd234d1a588863f1955299d2b25041bd80c99b35d2f8571ac253d'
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
# DATA JyRG+nrNN+8SFTbajXZnsOHdeT/43b9vY/8bBfzf4P7vPmhnefu/9Tv7/9+6/u9nWCsimPnq0MVCEt6k/C+WDkqm0xUpHHU/HY+p
# DATA RhrTkx+meI/gfXV/+XpO9S1eLGap+nL5i2SuPuNFN5NkpL4m6W9eHPhqtUwmuj5wsEA/hf4aT+f2dy4ZjPkJJ3v7Z3jrRZnDrOI9
# DATA Pz4+OzjB5IzKN7Mf+icHL4/29l+fng2/OHjx6uDkdPhl6xtodnD0jNr80IdPw3Wt9o72vzg+oRvNyVWLJ8QWo43qp9PaH3PL4Wev
# DATA j569OBiefrEHXHa3Yt8CUvnRRs17fvji4BTTUSr5DV7hPE9RVfGb7ZbIO83LfnO0BPvy4oqx2PAdbcjS7ZET9SknSnRLy/ZWLnzb
# DATA 8nIGyqm5BQjn1sjrVcDCU62NEVpKHCX4u2Md04QsAc13WhaMEj0hMeCc75Yphb+Lnww/ao9Vpea93PvZ8GTvKywt33eLaNAjXHB4
# DATA 1s49yp0si6q42KquIVbmjuIQ4Kg6FTEkMkTP1RUnI77cpE4ErsvUyW0lVqfyrmzbhhzxpQaYUa0uy5X3RXgP38TqtuUdb21RugrV
# DATA mlL/qX66s2mdfsDv543NC/un2se1TysqRnrvGQe5v0CYl0ClizNhvv4Qb0iI1XUekqiJYZ8lXR1ZrWyqQzSUezFO+IjYcjWHzYs1
# DATA xjG0ghFeKb2I9YiSDNCB9Ry5cky1xXWKat591QfU2U0DjSrd2ajorp11ZBjwTpqEj44t7Ffw1l/E9ShNJ1XTKfxqzUSXygZSoU0n
# DATA 6GSJsGsTGD9Wq8g7NMSUpirzyJr/E79132I80zfzyXKM03QZL8wZJeG1WHRk5oTZ6Gtd2vtynlymKoPnyx5y20Y8izh7B9jygznG
# DATA h+Z2pjII1UKROExm8vB8ZxNP9WD/FwwSPi8roYxgVfGhnVWEIuPZ3tmeX5EKivbGwIf7e/tfHPi2HKANor532ne0F7DfWu0xJ+tf
# DATA z+K3c743xJmlL1cVmfXAebHI0pVymAgos/DetX4pFzIaHUPGCmYhKBAuP+LlXODl4fMqsyH/E+ZHQp8KYodG5e0chBYp186bsiTV
# DATA 0UZlo3beutBskYpDaXanE1ruGQAECnRTLqY3CN5mBbhzv4ufYbi6vatMneRAVU+ZBm+T6Wq6q5i84ZAPFtzMHy0v4v8LxjaddsCK
# DATA YZiTspoEC6rpYM74W4fOkRp5gHQO614B4qv5QYbN4mBqxqIr8HblZzqFUJWZQJ8th3ZIOABXkOePgJdqnS3T1J9gpo1LJXlZp69b
# DATA 4DoZ1UVgXbKAw+MPMHqnPehvPQZX0lFhfJmxdc4Ne9bHnWMRk7gn3lXYiKU7tEXY1LGKvwnDVXStjju6rhRePVdvXTy4r17PstV8
# DATA TtmoakcpuCu1f30Jy9CpmVx8d1lbDpWj3arRHGR9qyFZaNGF4261F+6Yse6U7LFKT9FTVXlK9huuLSnc+lQhl0RRRzvlG9LY/WDm
# DATA 5QpbUZWa56bKKRWAT+UU0sbKkYirZ06Ibl7AGsNP89s/BQ2/9qeidP4pa5zfgMpZk6OjjxCHDnYRKKqZU5C1Fha5WIVGIqKM1BbZ
# DATA HHoHkG+Jd8DDdIE9mOox3xZulTPrwo3JSVXumGHBnOxMzh0uFVxN/8e+0wjpQDHsbwkHFsozuyFbTd3hHR2QCUDV7UAKEyvhEXyM
# DATA aWsdF8WtYMkirhQvCWXA1upSlkzKJjpy8B2u/g6LMDo9r6sz8WkdXeSMzpbLAZ535WaPXDYmaY/FKj32GSCHw+ttfKcsDbmvripK
# DATA Ik3Crlwk7NvpRVf8ZauFJAXWKXLVDOLP3CKvIFDzMn51Px9wHS6IJ4ch+FHKRdRwH1QcESOs5qNdLXA0Ju4/z1zU9vhi8TWsx+m5
# DATA yIL05Ze2OKbWfGSlVqg3L/dfIuQuvVvILbQprxS1nuTV1YxTvK8UcGdddLqG+PV1ewWyAfZlznPI1O8hMlM8Wr9Uknxb6AA3kfUK
# DATA bALli6qzxlKr2xvUakqj1/LFMaQUooFhTf0zc6RbVhL36Mcfy8wVDDs4xl1x+fU5RBd05/idpExzej0tdtWiFbXWtXx7VQWuj6CK
# DATA 1j8dxVGU0/otpTpnN8qZ8ZztmK/Ad48RWQf9FWwE26ITYxgHjcjBV+F7LtHcOh/sXJQYhI4RSNtgvcnnKEdqGFEu5Csy//664qrr
# DATA hY7CXYn0+UUiJ/HZU9sY9btiFcmQdU2uVr4u2QfowG18Dv/B48u079PRz3eTtPEZrvPhcZX7rpVaDkBSOcNBub7yhoNo7o+QeQfu
# DATA NLOC2FMqoJxZplmIa5gNnZJJ4PB8umC3sthhM0gysA0sU8QwuYJUxUGgYvmxWmCD8oB0xc5DXO0M5gDi6ja/iFnOEcGdkojk7ktd
# DATA DvwMzEap9KtfbEjpXu1lNE+U6GXsYY2RJxUzTkNXHvnmm/zPj/NA4DXjBRIVPFbyJ11QuFgjXFgoj9+Sr55mxk1qTFnqho6boTbr
# DATA dkWrmqfzquJztXXcXb/msHl1VVPxuVapZlG8KJMpYQBCyq6G95BISVfL+YrODRjCrD1Aw/yOIt2bNZRbKgPkhONDoiDv1ZqNUz5o
# DATA RMCcBYtD+KVa1OewIdFbnT8ihOojRiz8XUdbqPsgCLpd+FN2LAez+2nJ8f26jSBXulh8W3M6/q1KjAytskWcZVXGG25gUrmxogJB
# DATA tdvUFbVFaLCg0FXbcFEfss8edN1RL9/WqqGX/Jw9JmB+wpEo9hxSQRRs3JCpK9eXdrHl3xQRZ8QU3sjLqDxPgL7f7tB/kWs3mxeq
# DATA G7Zf6AEegQpmlzF6x21JVscX3HqSljSHjhQUGERTehrXL+col9gp1N7eS+u81dpRrUw7c8uCLlihPZRP9KcGOhC4wAbrLzXNTih2
# DATA J/aP83alRINTZJIzYLQ7BfVd3dOXByenh8dHamCu7NFgn+hjXH3SqxQS42iG+q3ErNByMWfUWdbctzLhXEzw3UGPMeIewwptN7H9
# DATA VJEI3qxNlTbUeSanCuiaBXYIh8jQlFVxVv37xhQ5nAQxsn6PJRPb3tWuSMynMd7IHdVp3i25s9bUdWse60LDgo93lUIHmomLrbfj
# DATA 8Pa7ewWQ4/qq3d1ZG69q3faAk6zTOxhiVPc6IfuZLXfb+lJ3xfOkHHLBBaDW/5EufstdoHvW3n7LJuFT25YBZD27n3XUnNcITnUj
# DATA JLVWW4T9BSI7hswWWYopn43hVeJbWMOfFHlbxqbqXKPpEeYv3cjGZY4WVQOVdccbxZm/edtscqTLtFlTB+iRItCcVFMXJ+l+2QS+
# DATA 5+ov0ZTAPu715HSfMnBNN4A4a929hwrjFE6Am8ZlIZ219RcfjYbLeBary2683K2rRZ+DPkh9r7tBlZ90PQ3qDKA+92cfBiw5A8gl
# DATA uF6BihUvrrnQVhRgRkhkAd3wpVKcT4kjGezSW7nqhuph5nqTJCXcYU99yWGgKxgAXtB1YanGVERzaXKYDIk0SsoX5de6avsE768f
# DATA J/reelKIMdcoIA5D5cBUEhJSJn7GsPw4ebtbaYiBt4lRkGSxa22g2nrK+g2dObrmuIFT5JHDhBTffsx72onT7brtdVNT7V9tuXtL
# DATA J6SZPnuveigv2iG0KaSJdk+MH0pvaqYnDcpMU06jd/StcXDws8NT2BLyDUT4wctXZ1/f3VNipfDkh/7ejO5asoLfeH3TfDWaJNkV
# DATA bYMMZb3ZA+p+0askK+luvkhDsFLwMD6VD1nClolXwBT4Sj9fBZdUYgcWf5A0vbLZ/ybM6H6GBJSijruX8Cauh0K4L7sg+l+XVZXW
# DATA x8DJazpcXyDBaZZHk3kit1eYe1Q+sjmJ9btCrn4T6dmpLGO2/6NxLj4U5d0D0kAWKpl2JZVgODmysZguF7G1mWxfg6t6rPVkCJHQ
# DATA hndedzy4dpoSvaDD9WBa1n4rhQfSuaI1u3QAWgdUTw1jBJW61rseKBiQr2Fwb2PC0qNbS/D30c2Rpr4dPLwgxeYPlDZQ1Qw0Iqla
# DATA BCHQkCVZW7rugKjRk/JXGefWu44xX+jELnjAJQuU1ktNJU3IMtB01QPWV/mLpREzSKwW1x4uhMG0+b/IEYN86u33n//favWK5/9b
# DATA rf7v8v+/j38bGxsnMVao8rPVnC6siSOrMjLncEst6wCdApgQGkHjEJWN8Wpi3017T7o/pet/iyT91Uj0Gf3Lrf6IPlfPOzl4dXx6
# DATA eHZ8ckiZ7nweSUrAoL/h8ipcNJL0ySRdLsGkf2IusNVlYgo/5a9tWt9HsbKM01/J43zfkxQ0sDKo8g9KbnHhzrjMzf1zVZVwir/k
# DATA h6Hfoec7j29cJKRa+LxaLufZzpMnl6CLrEboFdfDneQmcedM1oD5qC4Yjjvv8OXe51h/MHcOQvxIO+fNze1gc8zJPzXv2cHesxeH
# DATA R5gDTzFcFWiZp1lC1ZT0rQkm+6/y+xXnWrlCNNhcdi350r9foeCvKoSeb7WQZju6mQIDdlgwGWJJ7ipvKUwnT5eUcVG86UWX8LHu
# DATA NaLXEFx+3won6DRtjALhQy4YeRjxTY35uIPCqxV9MF2QGmr1yHcXMJwP3ITj3LhatQA5gUU4Cy4zU0H0k8LzZ2RNmyZe8R5F641H
# DATA Xs+QLi4p8GWulWhwJ3KRpVV7+Aa9p+cwBSnWNnbvG+RijzYtUY06mwWd60UsFGRFX7tc3uB04Sj3vB15BubOR9mKVue1C3tBAfB8
# DATA seXLSyr6JiMl7JTOA2/Nkg5y8WYw9yze5fwpJCPQdECzlKwmHImuDLZm5QeTLGVqJws0E5cY/J4EWZw1cr3uXadgDwbZG+z5GRUf
# DATA RM8Nd4Bnz+g96Mj/OWYo8+8RdhxPxm5n5StYOjdOoHfxIU9LsHdRUlxLVbC0Ng6m1uNJmCRcNlDMobsZr3yu1WzP2ETH/hRl7ay5
# DATA AbR07ctu/VwLz7n5cuFG0/gldYSH0F79GJXgOonpIavCudw+1Hr51odOE+HUDNe5lVz/uklSujFNYboYJ6hal+Corn686zfzjtwz
# DATA Lm2pXAbE9EQ7BU0jiCiJBpR70N4jc5cMOT52La2hsVjNqudS0BKL9OH0LuqcAiZO3TCYL/ECaJku/4iREvWRQdmdgrrfadYN4DUn
# DATA C0WNmC0jaE15ON3HJ+II1cOSwBrDM3RQxVGm5zxJpsnSzc20MszzYwNI1grykrhtZNVHyPfBNuLcUXXzHt+3xZeMOqFZacaRWTOd
# DATA 2ySeRHwUCm8jgDd3+H2O+cpYWItwyFJLmfQJla8X0quoOosBF1bUhcydFCm11CyLCpfPXS7SFd2foGYGQ9hX/qkX9d3ZMjaYjpj3
# DATA mL9A5t27BtHeHSYWf0ydu+A4K6J7dy88rFqlF7nGp5TVfRPHcwEOLz8AZqr2Df1m6TL5TYSYbTcLuHBQrIjTGtKyrSWhMXOPKpDf
# DATA 2XrBiRvel8mt+2MG+GB+wiu5j8Cqqq66QE6SsI/Qvi02v3Kc+qnKjtvp0BqW9Zf4uvdI22noKKTLVCM8qMf61FS0/ErNukBdc3IE
# DATA ANd150HIoxzYmhTVAIYmde8uZ6Z0u7LjhiUyqND7pHy3qUqnS+CcYW7vuQzPGpIO86HNfh+L03lqYkzi3EfpakaWpuOJlAaO3luy
# DATA sc3wlhbMh43xvjkQhPeglDfzWnwqHWNXcorGjj5cd3TC2bdW7JXfOL+rf7KrN/1OWUnOEy0zBUXAeHDzRDvrhSN7YnfBbkbWHy8W
# DATA rrd3BO3e3BuOdM2AEi7+4CXoP/S1eBvD+4iyTYxIsC0TxZMYbdqnwFN8KsJbV+xwDkRIqYNSu97V9Qqru5hSHV69NLWczsZL+smu
# DATA 33pckNLSI071x7KwpSwPqylmTWTWYbqa8PV56ISf3CrFNlmuWxzub1zZx0UFkN8J7He2d0abykIMT3X1YLo1XTHYHKVUat/Ftf6t
# DATA i/DaJtG3KejLsgfjmnwV066yXNe0R1ZrledlBdh6XdmQD/iylaR2y+KKS1jd1UZfSGb/r+cc1kUafotjPFD/pT1odVz/b3PQG7R+
# DATA 5//9nvy/X0pUVecDCueQi7zY6Sq2PyosYKEzg7vP35ur23Kv+7fuvwI77BWY3G/XeIMt36/Ua7HrT/BBZ1Jb5SwXex1282UorMRo
# DATA vneNNN37DzJTYtLVavaGfG9L4ImTYDqKgh3niIJl7dWwRkY+QssQKUWQ+nOPHPHzkgoZKuTNoaplcAn8KAPbRyk/cnkzzcdEyax0
# DATA dkvLpwZPVGEWvgykqOhPYHFL39P8cZOdFOu7sLJZ5WpNTjLkigB0gsB5LJTHz2GO96mT7//L+19ybW9VyPvv4M+/fPjLD3/+/h+F
# DATA Mjff//r93+IV9u//AQuB60oeAn9mHfTLXUEtl3/aZ+rMMzmf+ogy83cPzoBqjcsMqPQ4FiD/9QMzoMRp0k7fBecVSuu+2PEDItIA
# DATA CZRJg+fEn81FQoEsBV3ByTcJrea4wKAcmKv6LCEoOdEzC3HF9KB5go43pJlzxod7TzmOwj+TM0Jw5/gwOWBLsOnT4HShTDKzs6DT
# DATA hd0Sb3RIllZD+eHBs4Dv/y+FV67nTlj/9Ye/IJLCSu7wCcu/f/gLqgn/4T/B47+n8vP/CC/9Ex8ZLCmgL8RigUjHENASAOam7pRl
# DATA AgqmUb+LhBMspvDh7kGY/wsWnv81Evn7vwWqQVh+zWXxsSw9UIpVmB7r3b//R5jKX8L3v1oLL5EMQFg3kQWC/TwH90V5Rphcdza2
# DATA Akvv9Ch3m+9gE99tgj2yerv5Dju8awDnblz+opJLx5orF8b4niCW1fPOO4ZS1/27UIPxMJWCFWPCBnRxHi2BOplkPWRjwjnf+5gs
# DATA S5sbwULAMvzq/T99+OuSXfw3lVrZuas1d64/Eh2/L9GwCl/Nnj8Rb6anL9xkB8a3nRoz2r95//fw5Zcf/tzHP/gByAxmdy/Pevyx
# DATA Fxfi/8He23a3lV1ngvnMX3El98rFVYEQKalUZahQ1SyJVcVYIjUk5aoyhWBAABThAgEEFxBF01zLiZNJZ8XTSXrmQ6+Z1ZPJmvk6
# DATA a1UqduLYLvsvSH9hfsmc/XLO2eflXlxSqnJPd9zpEnHvuef97L3Pfnm2RQGAbGlxBABtCyysBP/UlrBLj1odqb9J8Kx9jQOl7BD0
# DATA WI39py9/o/7flxXWGkkxJndB+o19I5dMzWvsjRJcPfE8RKyl50TTD65b+4U6ADeZfeY3+5PTMVD0m3gkbgaHAT+nmTmcTU7Vlaij
# DATA P+ksZiMmp9SFt8wpEV+RdELl9OwDgcF5LgrIrkaIkSP+nAnxT17+s/r7715+nagZ/gWmH/k5ZgGBnfibl79MPh7OP1kc+gHcxXpK
# DATA MQaKcUVErkwiOGCRA3qNCA4aTO3GjdtXOi+8GWAAPynZJCwCaoFEh6uoNe3NQ7HPSegDJC9r+hJficy4IvJbGafWEn4UGeXfI0P8
# DATA OS8S5VThHCiJWig6I+rMJFiroocJ1eqGUujuHkjRq+0bUYk1tQo40wH85hS4fMAg4VstkIcOtCzUxrFryQmEE964yBraznqc37iB
# DATA L52oGO6IkUowAysKHuadFkS8eBjZd1WYWG8Kh66pd170SEITuCWb7gbVwBZo0eLsUDX6hykgb4wRmsYpt6J6qcWncgu6CV0U3zgj
# DATA IBQGmjznRZvzg5rPJjmTC5QG0tK99behCKPoqzwzDq0g2UwVBykO9iOl/PmpwCbDUS1xB3CkTh6TI3dWqgX0bkE1oVQaGfV/wl7/
# DATA qRrI34D4oOS7UPRUj75SZOWnyId+6U0JiK/qq1d/KY4iPHSuRkhvDOzi8Oisw3GyDDQm98wwcrUWo6qCYrL3ycaqKhSje0Lw/kqt
# DATA JJF2ReTTosBl6mA6ayr58Q2H2aP1An0uFie1E4p1N5lZRbl3i3hB8S5++VV08GrcsFb/AeWK3ySQaQtIpnrw25f/KuQGoFG5Y+es
# DATA GNDPormjU6mJyPiQVYKj+TDvdA/zyWgxZ2f0tNFA9yh8C0CXeUEsv+ahNQMhgGEBAidAgwpUF8DUhQaFSLU71Hyx+Pk73P4/S6IT
# DATA +4s0Oi49grxS08DbvgImBvnH1FH6K8iARsfpUo1ji6Cz9mLcwT5HThQxaILU6CS8PK0szuivJ7Nwlwcfa9iGqB9C8cwrouFUtES4
# DATA 1WUdc3KNOxqeO1061APlAMLou4upQgdMcuh61m5f4vAhgTFyClDDnwNzePlPcNAEBTU092u40eCx1CJM4YWGGBxSxyKcCTEwm047
# DATA WFNZUXRdC+q5+vLyfebP1aj/iRjsq/9J/f3LJSttIZ1ElyWKhnaqFLcCT/2qQ8SkmlNwFX1XW77G/xmWFe5kaln/nDQzdGivwG1w
# DATA bFKGEnpPG6JMzNFln2xTrvG/YO+VPPQ7yf2RktiGPWsEBQ12ji501BYz2XvWGaLvlDIyPauHSdQdjSanpAP0J66up9Lc9tvGJ5Vd
# DATA V9fbF44tX/fdnkjzCDcceivwRYFbruDOhFkZ/wlP27/A6So6elpQA0+IltPySrAu574ITe4UG47wqaSESW7e7eQsoeOh0U/1GbqI
# DATA L2vefT7o10i5767o9evX70OPcG3UOV90R0jp+3xPYS/5sbZtzI+7oLHg6DZyXLTUFYwnLk8w4FOc69XiEYWyAB5/7aRQDPWih8Eo
# DATA RT8uwXqxUkXw+t+kCuM+BdP+VktCI5VKHRqlC3+gn4cVOImAv/uaSgabj1Seun/GXKigkVRHroKCqkhguQxAVCErKvQPATORWHGw
# DATA FbhSTFiPPS1W3CiBefITx7stWtzvlKWmhGOlaWseNG+hkqCWHo4mh5QIga4+BR4wxCArwk55M3FZxtlaxjhdWSUAx+JKV+ICJmxa
# DATA LcYZ1sAPLi2q/V7ENF9gofu7PwRmBtZuaWLkya25dBDFcshljuISAeUSwsm3m8GbfG+cKFqtecSTggpM0ioSYpvjh5cin32T4bXz
# DATA 7rNynyFjEK1Wn9Wxp7+PXOSuuq2spPaDqzYsVHVWLax9Q6+aBl0H/NL3pG2ObBKhcaZFcv0PqAoybUf9krWaVywZ4f9B6LB5FuRj
# DATA 517BUTGdasbBUfwU6oFSPZ6MnRz6BCIRq/VLqvNztPNvuR20Q67bnlaW+xOn1ZOReYu5ffozo09vyFw8NSJ+CLvLUKSA9/p1Ew0o
# DATA rJlFcXKSHI4bhwtAbSmoPh8U1qNvav7MmCusnpig6lg+ew1hU5eAhuQdWgAowuwV28QTFfaUNgqgIuH32RLvXWJGe2e5utFsvlD3
# DATA u/Ur+hw62Yx+H/5/EP695ud/W7tz+86/+f99S/5/+7PuOKdDqS60lANLMTKI/8k5xgG0CYOZusHaYG9Fp0BynizmVBZxRVQR8Bnv
# DATA jvLqqd96k+nZ6yd1Gz5TnTe/5t159UhyneptNgKRm5Bn3GfgxgyWWewPP8MRJbYcqlnq8NdijH+7KeTgIFNelrFilHMIrILDjrfo
# DATA DurSlKxl0WAYNkaRaj1UStkmRuVlOwPSg3+YsY14AuO52xIz/SeKBuhYBcW9YXWULNkD5VXyyJAHknktHbQ6kY2kP+w+G0+UYN0j
# DATA nYeSnRF2Zj5J8uPJqdkoSORwo6A0u+CeUAAZ7hi2fauPyfKEr+rJZEq704lJZABHnELK8SXvMjoJjqt+oG9a1v2zQZmGzMtSlDl/
# DATA NqpoFcBb5E/Ze+RfwZDnpjrRI6NsCEuT94Q9+L/VZeFfQcMWNIQmQHBTcd3aoml9dDohDXdkY5bd/phpgiOGiJKdQI9x6/V6XWof
# DATA s/ZRcKsgffbXvtuFuo69/J3rXAF9NlCx6gY273QRwEJ6DfOBMHn55Cazyfs6sDlr1n24ntjYBsY5FhNErhnqY4Q0784be52tRzsP
# DATA NmuEdDzvwDvrMwsF/zBZmyi2WAxND05t/LUiLXDznuDddqB+Vdkx/xveUr9U86iupHTv/BX62PwWdEi/A/syLIu6hv5azWxwJ//N
# DATA q5+S/R1u3/9CfohosP/1q/+YukCQHZ5rvqrybDtOFik8Spt2PwIcKMWCNBOCf05Rr8o/kx/D9KyvY4LG5+quBWpdng31AK+YBDeh
# DATA n6rffhKQeL+aVpeqJjTvqSMw5E6hXDeeQzy4B5C9AJ2KcJUdqCeo7a1x+TgUNmcVgD1yNAG1uiY6OZO4QH7EhlwFIu+nvYfb33P3
# DATA k9GdmiK7mx+HRczbB1u7JW/3du579RdqXKsTSNh2SJW+hE33K7klyUYuNmXckbCkf0S95CM6Ve+8QwaOwsNziYH9g9rvpNz5RxzS
# DATA L5JXf05EDVxyywekjhN6f/8z++/qiYCPFKVDezMokH4FHrzqEbm81UQDd9eUAOG18ssE8ncYJ4/udDo667jUjv6BuCy8yDvsVF9S
# DATA sEizIG8IyhET0CFNcrI0UPkDOsftOjzf6ew+2Nl++Lk6q/hLba/N+/s7u+bB9s5HOw8f7nzKYKryEsrnQxU7wtNh23SsjDXnzIuj
# DATA jppI0ykmEe16op8QdWg7OzwkyNriZSpikiQqIqIUTzN1WZr7S/ISRFefX7O7AewKIMDs6wSkl4oLGcJxq8UVjWsvAnoXm1WYcsLm
# DATA s2/tcPUEEIIDtkUe/f58rERxFVXlvZGSLp2WOYbHXCnYX1FoPkCg7Qz7EsQ9iC4I9WpiN5FhkdIBk+pl0OdmuG5nJm20N7TRHaM7
# DATA l7fCjKHB8Mza0noT9X1kRahraZ3ME2VFM0qpZKMpXFBy80kwyBzgoGs8BgCgjfiMOBJddBTkWOX0lpmw1yvV4Vi3xEhWgqrVq6Bu
# DATA 9UxW7iymPnOe6rSCRPOfFIX8R5QA0XVQtw2fa4Ex3CWZlO/sjcMfI86z7aSdabbDQjQNTE0whyaECErQplqMNdZrPzUUaOBFIJEx
# DATA xfysIs8poQypxNdkjUgUYwIbwq/JgdqaTZCroOv+P6GDIfoSouiNsSShyFynHtbBGZb/SgGlmeQufHKQgr5gjx8at1TGXO4cq2uh
# DATA vsWZeFogFS7XEZ7aXFjNfRbIwPgOH6p7NuBe8L2bPkIrWvMm5aChJxR0pD3p4eLj3hRVBQ3oItof1bRTF0va5W8Waha0lRp+T9Vl
# DATA +XQy65vf6iaxfOX+1sZT/KlUnrimLmQcX8OKKnHgz8gDnhjET5Aj/CbBhVSCCMctgaj+6i/R5PSvxRdQAzJmVRa1GvQdY/X0MtV5
# DATA eLAX4K8/WQwA6RX+PJp1n53YNCoOuFDRUjBekcZJUwXYK0VjxWCAZGcwfl4DlSwn75YANV8MzvipqToWldadq85DZNos/ePaB83B
# DATA C1iRg+TpvP1W9gHsAxtqo2rk6Bl4faPVuPHvUklGIV32AJTcNa6VUIJAimo88ugqvCDAOkgSYMpTyGjSaUL3gYa0zFbUlR2Nus/y
# DATA FlZZYk/g+uEfnQlZJ0LG7CpvhQ3wKwdqV31uUsOriy2owAElWgk/kKgb/5vrHI8GSFuvwWLcl84qRzowDx048FMH7EIcbYYJRsCV
# DATA QEMuIueoQR0NCn9XdCj4Ykw4YDIMDwxdHO54OBz3U7wciPcaDA5KwC2UfhckYfe+RdsBzFyKaUGtJiC+emaUIm98M80ObrX9J2vt
# DATA K4+dIywgguicxnLRPKeaLpqzSepLjvTdZMYrK1LgVBFtj9KXf88cBJzYf4b8l0XWX4FKQBEiEmx/keheJHTli3shbj8bjl84yYpo
# DATA v+Gw5CbGF7yLp7PJizMy4tBpclhNPflCLXwr7XX7/bPUag8Nhah98N41kRy3sdrOXBJB1RGVqH0QlGU7PWjMoat4q+Ibk+GErKK0
# DATA czpW+2aCIOz04YqL6QZy8GJsick4Rk14eExIDAnZkq6Nulf6LwzPgJrfF2mzXGQ43h0waxTAi2vS9Hpo6RxMykn2x7Wn+Q3M4TBD
# DATA J4Sn+VtZ7eCP7ymKW7uXBQCowqeHxsMpOfEfxRFwAWjq6NEtRI6kv2+3iW7G7KDqQoEy3Zpwux5LWCFNtXRCRqSmAu8IoD7AM4hQ
# DATA S0LYS/IqoXyNxMi+4+CCigPGfVGdQdKRnqcUT02VwCP+W9d0rmsKczq5IYKAUnNEoYKyJ/R9xG1qjFIqTyhVgVzjHLXBWJWLWIA9
# DATA f8v4CTVw00ADWbLqP7zwVDQ4jxqVEH5k4d6ROTJzRyfOO3W5/PQPIBqBjgTknJ+jGPwLkHhR1P0alSU/pydfgUz8O/S4+UpRpb9R
# DATA T3+DotNsAJE+A6Ig9+RVHKkWXMUp4AjVoubNq79OiyEVTdJYgIWqJ0K5GNw2SLAy5g3LQICNt6xW1BxJ9ZjvSVC5yZAldj/ldQqy
# DATA VIUqfhTIDBvH7skqD1RbbcQANvrYID8eZrRvcFpQbAKbD9KowV/F558j5E5Ib+uZF4z27p133iluANMJXMgVUb3X+WH7Qx3HZNaD
# DATA qUdTznVk1Vbis2K0HSyK6YbGzxE8D7w88DpUtzllbDrHBXvyYgkSI+BDDk5H+Nuym1EItGfqPKC/HHDiA7vX0GZhOwT3WvxA6+48
# DATA YY2ZCqHj4SQTByPwWE8C1/K7NuyhCD+cTcao16EZVbffOeWUzyNyfUGwDs8TXFPU52biD/Q1FJYEPRqFBlETO76Sa8Om7JE//fpF
# DATA KpxjcClR8giWlfoCtw7ois0t1XYDtardVcTRBogZ6j5r8LHdSO4RLKRPqL2desqfyJffSfaPB4rj5vNE7zo4Td3F/HgyG6pTN3w+
# DATA 4PDZ8eAUOnWPL2WUE4ust1OAFZ5PJmHmmCNtZB2Oi7qA+sDZ8BmiCLfc44ULImxBJjyV1r0u6JrvyxQZPzBe7MTB6nqbYH/1Va7o
# DATA WkjXJ3MXVC3qrkbve44LUpTOiButrelcNdOkdbtw4TXt8hdv0WIZnb85cMq3MbQCqtWHFCxb2Csg6IyCaR4axF+iHxZDN+WDRFCR
# DATA imH+UO36VQyltno+fowCIANe8iN1OLyQaFuJPUF1DtIQZwqaO0rrnDJO91JTHPBYhOPIk06DQc0UDwTGmLQc9wbsWCZCLVyvOXaJ
# DATA qEFRPVb2mkxvpDagRENmDpUsNJtORuzTiM/UAqyiN8eCnWQdeFmpQdSxHRHszgNOc6+Va/XkhtAYgoFn2EMXCkb5cd+j+/meJpNY
# DATA oO21iaQzJL8yjIHGKult2yg+EdPRBKmUUHENUKhV8dohD2LsccGEVhE+FaAYup0D7bd+OJmMahLxkP+mQe/NaRUM4eC0cXq2Yaug
# DATA UIPEu5no5vGzJjojKXlmMIU/arSNpEVaB9gbm7T7Ab329/mMu9A0g7EDznnE+YWQNaCTQAxZgIafFnFWU1faG7ytP/LFQE+aQd4f
# DATA nCyQAaycU/kTJgmr3Hbj7GSUhv2rlVSAyUsb8xdwGMiVAseN7t5+iSzInFzipxMZR+BzANNp9AYDcLQKDU9aJ+yaoOrgVNU5GShe
# DATA qR+ATwjKqPI3MBX+PRwj1K18RC6XilPMBqfd0YjRxm/wt6PJZHrY7X0h6wP9dWc2oFl0jLZGd23FHXLgq+k3NhXl2RSjUmXbhpXA
# DATA oQKmU6MEwE4hvqZqC8i1VnXDzP+hLmi+FkhexMwly7QF1zhUV6tSoMF2IUXAJ4WuZAD/8NfWlcqui3M3QD+ASNcxRZv9xFieYKKB
# DATA PmtRB4n9aLLoH426iE6aPusBIcgquob9nEC7UIcPuFAG7O23aAL+x2T/4V7BoNRST2Z9Y4BhS2YFY6k1POmtWXlK7BdmRiDTQj4f
# DATA dNEeBzeDfnekvny9GfgJ+RWB5eJP4ZYO13h//NppynTJNZdBn/fUu0c6usL004y/5pwnMz7nMGWl84HtItKRGPjycf/vaN3/ksCi
# DATA cMSf7O8/3gMoHPhjFcf/c7S8IcyJtNF86SHq6M0Bxv+fo5PVz0wsUfHkFUDwwVgrLm+11QVtyVdso/q6bG2/Cu1QX776C7/baKdD
# DATA UinoGfysGbJqNjb98PUAkR3ymLLo3blzm0WAF7PuWbQRSatJFpe/lzS1RYW5tXdtcxqQ2e7EVuFGJjOFWAdcMr+0XjNsCz/Rw9jb
# DATA fPjR3v7mxsMO7rjO453dfS2tcZWyG3TGIi3Wwk7rebcPZN4P55U3bn3WtOzmDecTtei7XERLac4ZLe1oeKTRRdVvu9qx8FoQ5kQM
# DATA yYc8Os6mJPt3dzrElQD52+7gut1nFz4OBlaH1q3b1dyH/p6Mva/+Otl4vFV3ThYAAzFS0JfJZ6rJwLnMYgOxc5nrJRLbGjAjZXsK
# DATA b/cwiKomIuq/nb9YpRfWPeFfGM1JOCcYSvhrSV2ZEhJ93fN4AA/Q3R0wtHfXLjUA23/1YZU+Rqm8ibnOj7szssgs8WNiN8aYTxLK
# DATA as4dKeJGArWSL41PRkQ2dIwj9oV0v7y+wovS9lZvBQ4cWOB9ZS95dgBNtJXSwZiMYDJqxpfDcdewoye5lpEcrdNGBX8w41sfncoV
# DATA L4rMOpWICZCVPplhCo2DVI39YK19ub4ErclZhrV6QMMM6+KVJI8WIFxcMnPjCdRkuvJ6yZyUDVBIALRA7rQchF+0ncko75QRs5bL
# DATA Gf/ZIqHFDT2lPk2N5OU/oOjxl+h9+SXYpn+BxSmMnBzGtL8NIOl+jZ/ScxZcv+SHvzLQcjQl3pVLPUQbCLykZUr1LNh7WsvMhntn
# DATA McK5I7bHQtDDKfp/MOr8z+TUkG8y4shZZ33yDxIsAIj9Yio8++gBORfyiVt1AISX5Lqn7yFx/XBWw2vx2uQd8FWmeKZcJoJQt3PU
# DATA xOCtnyIAEMBcaxqRijXlDSdVU6eeqP+C+z9t/6a9q7taF9IoN5PzC0x/Cbcp85MULM3kAJSL02OAHm+qP0gbgGixNBDuFv3ILgS2
# DATA eckF2RUsavFrWPw2IpMHsQRjhV1fJC4XdT3XwyViJhnRrG/C4MXcaVlI5jpOZUkVw6PYGK61/Lpj0hoUcybGC6pGZRFU8RGvQOoZ
# DATA KsOWhcrO7cBFYDgJeqO6WNKboh5psH/49EPsWCuomgTGDehYy90J5NdwdKT+BosMXxlcrnAtTtk5tVQoM+AKnZvOO2xZn7Y0mthW
# DATA unhqGCWhlXZV0epYeSUEFqqnlVZl2S0HzY9lOsP7UIyspJ4N+4AxrVi3G7UImKnMOEMEV64DCMM2dZK1F1AGz88q+cGUA9zTaJZd
# DATA N6hevoYXWjbtRjMYUvWkIwjB0WyQH9c0xITpfd2X0eol1lN/rQyACzlQd4jOtlx9op7ueJU4OjiSptuR1wJDEFMIVO+h/RK9DRFN
# DATA eDhu5IM5Z/+ppZw3iqweLswV+j5FXBUpeyo4qOGFc6EtCsYZ0TWPYwnHPE7fmBTA4NVKbrCpac4RC2RCMG5X7ZGbz7uzm6PhocV7
# DATA v6kEhbR6YNL/ZbQqRgggoPafUdzJP1IwqEGlKXTX23+4p6Sn/yLVNiQs/QLvXFIO+0q7HKv//kcJD4lzrO0Y5+SL2WRHTNA4ke8l
# DATA cVl7JtVp7w1mkA5YleH5bxZODbJ37YfJFwsBowpGt9HwR4N+x2yXA94E5Qta7q/iDYbYIm4AkdT3pqa6vCGdMQf7Za0thxvZThfl
# DATA XYps77IxAu6a2JttkXMZooXERDkVhxNqhu6el4LdrGiXm/8DNCLcpIWa4gcGp4m9eI3iUu8gnlcT8uh/Z7x74cJsXx5QhW3PLRhq
# DATA QHYgS3IV6m7jhJNXjPz6L74vGkY+/gWqer+GAA19rflVaYgYH+l75InmuttyFEDBXDupNF+c2VOwjH4fGCrajlZxcItgxByLqZm3
# DATA zNtOHe37FplZRx0VXyNeZ88Zs8CsjOZ9AWRuOQ2mkDQb+yDd4x64W9yxKD/Cwdo0OmKrPxiAlQjFnvL9zipG8yE3mwX+ooSSi72k
# DATA s3CpSFsT+IM2tJ85ewVutMACOGIkvr18tENn5bhf0stV9VgcF84ca4QzNaXh22K7LQvRWHgDowpRrHcjWGVdviTS7w/6j2GD4nfA
# DATA B7wSZOVXG8sVQqH0wRLPiXoipJbh0aUFuIJV25XupwwE5zmq6tQK/zNZ0DydBEJUI1JCqOn4ugrr/iVj57sgdoHByRqWIiOPDdh/
# DATA o4UA/NzRz0JJ9mixK+jtDapNO1IICdN7gfUE9xMvpD4MzLiMfwo27WVtKeze6zuroBTPWxr/svcSfTCl4FQjZ/0GeKIsuamIC5Vw
# DATA hQLfTYN2ESiphV4jvmyuGdnVeCxxAI7+703Zd6AbyzaaqZWVHuUalisoWFxna52o1fEHN+vqZNVbiSTM0ndAXG+ND4mqMWcc9ZiB
# DATA pxXY9+qVF8d1RilYCU+XgjKb7nvdjKJB6W0pGqGmB7T98db2Z53tjUebnU829j7JwgiMyDZ1qD1izUXKuRWNBs+6vbNLzaQ2MHXm
# DATA vWkBUEdoOY1quMRDI9RSh+rcsStNzrI44SDiSnEWjLjyIx++9C5194BNMEYBs5JXf2eiUMHQ6BQ3GvWvUBSRSnStWffDMTiXIyrz
# DATA f4nC8Z9Jb4aSxXQ0ksYG6Bgx4/baZabz/zqtm4rR+wHvLmQuLwrYio1k1xCinQ5SjW176/hWVeVbJbbDmCkDQhR5VvdITEQxihd7
# DATA 3LbLrzFOcgJ27U31mcNKPKBzeHRgSrblTMHe09NFPsJZqIwiBrxcG4VSpse+iXuvUhTdKqFyIysXiwcwVV3UXJYF72LtSnC5OZj3
# DATA bmKtN6GiRv/m2lqkfods2zYKPc2HEqUN23IYFummbSxg3gFI687hAqV3hAxbv/XuvafjSyi2InGm6F1GiVQ5axT5XCEFikaYqhdM
# DATA 7+jAlfbRuw6xNovocs1MkoCh7aEnZtmyOIsN5VdPB4cMc2xo/M6Dzc7GfUXiH2/sf7LElwHbDCyFofLN2cPwEXfMBgRFObfbGOyF
# DATA 4i7Ed4o7a1A2FrTJNEkE8i4ViupkCLQUK62un+cu+BEbpiEZXUp2nH6o60Dv8LjgScZ6cRuiOg4cGz+QFsdc7kRznacf7e5s73c2
# DATA tx90Huw82tjaBmWj9I0QI3+8sb350BbTb6z6A6z3cM11cDnUQ28SKbgLwDUUcVzi/9DOHNoKLXiXNj3o0FWA/Ql8koK9vNaq6pjg
# DATA ztlBuvfkw87jJx8+3Lqvp0I3hAG1IehEKFMWha0djCm+wczLgWv0QlX/GMkeqn5Ou88HqxHIbxP5tiIE1WCvRjaO8PiI7hsuqK2O
# DATA 8jrSIhw9eYdpSUc1z32xZRzXiklPwUIH/nztUDT3796649PJNOIQWEeKstRhDbS7RTJgRHbMSvrvuldK9l/oXWlzS5R6EUZH6zbn
# DATA D9f0LNRYOSqtQr3VpRUtusHJ6XjQdxqMBShJrZn7RT1+TLK6Y0ttZ+IgLEHfujIJixGg9soVqNS3SSbOI9SsWULLLtyl5m0WkNBH
# DATA Gv+3cOHjpSHMtYD64NqRg43N4yKQwZorr9/G8oX6JjibS6xM+0Wd5CAmdjVqH6BHE/7KcCvR97FYKy61EqiqNTmngFHdA4z75QBj
# DATA AZn2wHhICmbhZZ4gFirijblO3j7k2dTvCJ5kPA+LTigJVuYLqof82lqJdFMiY61RdlIZ6CCG3ZSLbd3FfJL6wb6v7w0j6y0MI5Jp
# DATA RnlYtqDxCfNCibBiPbYqIUXIwwrd07nhlu7xleMzguijr9xk7r+4V3Rz0lAYnqIote58ereiHN3C/4obT8sx8itGwIF09A9K3+Ct
# DATA 0vJ9V0L4o8FsPjwCmsqbvFVz6J08DNmSbWvIQ2kze2Jf5a20ztAlhVTWEpLM+gs6p6rQNVtW8xhxCrXTSNhDtQvv6ypbQSMYrYgm
# DATA hhZ31PPUxqbLxyC140jdiiYFqaE/MTFSnXkV6j6SC9+NG/ypR7ZwJqTTuAw2rqVHi9GodwxOQNPBCZyp6Wz4XBE4/JkVRsVGPE7U
# DATA X07UZGXfct/5nRxeO0WAnjHkTPokBJM0FTGIi/ldhuViSpK/WddanQrEAS6H5i8EIpyfcduF/DojgAUMO/SU9ATh0zFDcq/OnN2g
# DATA 5JMrygjLKrqauFA0e7GbcJEgIJexbeG4uJflAcz2S//CXGGs11oV+h9xaaVWbQwHPXBNodyqhwAaAZ/6AvUnnmemaEL/yFbi2evi
# DATA MjdV7Erduk9XE7srWsHiwvnyxSgV3b+TPEQ8OErnscgBagUyjRKfyJPp4lCNKHmy+zAhzHjKJMuwboTRq2Z4NsjzRjWtFIXrPxuA
# DATA ADqiDKVjJgG8eckjvxCzhj9bAplcCFlYZHbnar0MT+P+VPEWSR/ljtB1odePNqdvPtre+HTj+6BIBf2YmjqKH4rpnXBZdCOZgwqr
# DATA KEPFERVtdR4RAumavy/teM1flvteh4XanrdCpSMVqQYupbEpbbpov3oOfYrq9QL5Bm2zSyJex+CuDcszlRYgX0cJrPkoK3Dt92m5
# DATA /aAd8muvNmQk4JpuQNsY38N27DuQVxJxbSwODxrN1QkfzixaEgvFBL/3Ys4wl4pznzEdsIBMph7wQqEwH/AOMY9XTRYYB3JkOO4P
# DATA XhDiSBabZz3U05miCRaOx3Mwl2nDyU7mYQ5JAC2JPbQUbocSEjJEgtMXM8gUryKMxA5/O+gfsWIGs5rSG3K+qEHO+0NPv4O8UWFV
# DATA mXfKsWJ4mF5NijY0SjmYquFcnbmtOQqx8rvMB0SLo/f4Tlc6AM9AT5HIH/fcQUlW62+Eji5zUTPZywkFb5wQzoATpouO99EMgDWS
# DATA vvcWWTRoquEWzm/bsTzLeYws84YL8J4g7mtqkJh6g1V1SGcDCdrUH0xz8+NwMRz1GetKXS9QrQLeeiVApjdqB+lqn5Mk8DRRhApV
# DATA ia7hqAO9QQmh3Vwy3gQF3LZotqLSGzHxbv+sDGSJ8SoHHA+lA9pqZBcohp3hrJ8HkNVs8GLQW8y7hyPEytpKo4nNwB2eMMFwZ5mW
# DATA GlO182BloH2abLRMrE5JG44ECiwRxvGywAxBmSXJ1MmVrM4MqkCYZ8SmhWuoCcV0kHVKtct4PEBZJot56/baGquoKRWk+HDP/Lnp
# DATA 5ny8jIuudNIkF10JgZO8/BW5f6zqmP9XP436gFsAnV9qsFLKy8Te5f+MihzwQ/+1OuqYFw6vi0z5lDwJhFEmQuL4zOLEBkT1KHqy
# DATA TfdwOHSjAa0k1Dnor0K1dCPn4MosmluG6+M7igik2wDxxv0ssl8j8XcyaYs6mLCqbdttL1YPm7WReqmJLMsq8/CKBhbJlwX0Fceb
# DATA Yqjb63Ppq3He2QmdQMUFJZ1MXZONJFqjPuaTxnH4jOxDGhHF6zu5e/i7mwZREHMS5w1aLx5LLAeeZPqaWXMVXGnmKIcE+KaLMhnc
# DATA Z0zgl/U6oAoi0Lw8DMZOtYlxYj4YVG9jMUaH95NhDre6zuSL1jKoeFe2oWrqAoCXMXe9Tlgs3rru3wnlOyKyHUkJJU6d9LzPbJIo
# DATA 29WlApIb3W2JQ8slBxHpjZwuSFpjrqR2YQd1yNWpUtAqjhi45ZImRfioc9J0sEMB9+X2yEE7q+xoHJVRHHEP0ZjwFLpNyNxePACh
# DATA kWXMuC8GZzJj0iUJuU3DI8LhzTxWAX1jiAVtNdBRiP+C3p7Asv6DYzn45k+r1TMECNZ8QCVStgtozQXKNa26gWstnyxUDRILcnc6
# DATA OcEQ2eJny7KCNRJwRX35FaJBaNdQ7bYLWRtN2IdjtbnygXEEqsvQFtfTDLvAxkBUV5KJyyOkfqZytn80QJ/cmXaHmkUGxiFkc/Zh
# DATA nVCZqbCDMrvMwOGpo0gctAlxC3J/Fy+7TfbNAhmlHvYjOjnwf5wc+AYTJdd42okGORfVsnZE6UHuCHNWgJ/rKW96K1BP5BxwbC5y
# DATA ePE4a4hASPWFmlNZElLqyBIXwUWn+mHXrrukWjBA2pFZdjaraMSoJaJMUfcKZaq6kfJsIk+HIWQFtzINCH9N3/fjBCAUm6LiH4tF
# DATA WvjDrkWgrqmmAG0lWzI1Vv4iu6OUu+qu/8Flq3q9Oow06tYTKJXcsCtH3Gxz1gQpDhY37VO0WEmq3pMzgxGXDIJegRxM/1/xVfQ6
# DATA VrfY0UARXo9ZxQanlULaRurI8C4GcNNl9NHuZj5u8EUUx52Vs+aIhmSmWYS+zirYGNhYIXY+BWyIDx3UMfcz4x1QDMdONfkjNfo4
# DATA b2L9ctFqKXk6RV+JfhYYVIvmxtSCjh384wpT5X76epOl63pj07X8nJWJ20W47RWVpRH5wgRRtrQLeDN6W2bMdwjaxhuwvhM72kHM
# DATA RYU2DlRPY3XyD513lUpb9TXGYmCpmzb4Est0+93pnFH2vbDMwlRiVbQNhXnNHV2tSW7O6SnxR02wJ4mLY2Qnlq5CG4wnphRBfRZz
# DATA cL55kL8ux0cUdSd7U8tI2g1X1wHF5qmTvChyAQ62W6jFSrNlEFZazxV4TFfnWlX1YkYaqq4WQ4iqQCvmCnRGUPW5RVSki0lrIqKi
# DATA otItqKkz6p5NFhi57QghIZusSEsCVlkolUTvUrCkK9WWkW8UH6rvN/FPxUXEbdtR0bqXcJNJ2bChSqmUXxNinA1q54VoffaYNqNZ
# DATA PbwFiSU08DD9DOZfAAuaVXLWejOIm6jS9HqmyN0jfZ+q4vJKXpx1hil81J3K69OypAmZzrL7fDAbHp1hfDyTomYVVRbfdM2ytT1v
# DATA 05iqy1EBN8Mt3VUyMtJr2xnJBLISpb/lztcMd9Z4PtGuOIkcvTp1rur4GGlJRQZhJ6DKZWzqQS292Z0Ob0J2pJuUuyMlLwNog/bF
# DATA TY0IOgWsM4oYGA0PG7PBnygRed5AM2KH3ta8d8iyP1EzPlLvznUmoP6g2+cUVji1JxM1EZPxsFcDXf/6LcJYPD2G1E1BgffM50Jd
# DATA 5utOwBrHHW7AP+T/pi1eb2egylCsTs1cHrlns005tjKu3Gk8RwruCWLVAjcONcHxjw4n/TM3XY/uKSrxautrt+4kNxL8R81WcYIo
# DATA L7ka1CuQsSJvdcpXag0Ob1npA1uSd+0wfzhRx2cDXLfAoFVHdJCShFKkNrIaJlQUgn4PLXpfmuTR5JZNKD9fv/rpy18TestXmAz6
# DATA 5e8w8v4XoESM3Em8NWAexPsUFVINsD+WabgopRjBgimpfTYIk62j05pijKpUAqmz0zx58mTrQcMXHWuU3gU92SDTLrbf46CqO2t3
# DATA sjKyUH3zxQdd29nDYdbFlNfdqVDDwMe+NNfNbZAQHsl8NBhMa7eYUca1vpwUglARfusB8xB+j9bz8mr+5OU/q7//7uXXbAKGTAuE
# DATA 1Rdm+Y5BL/zapK7U2frIXPsaZt9rQs5Zbhr4Xy3u0C9e/RUASPjJNWF0MXt9yOmK5S5jhf7WBK9hPgVwLHQjsInt0SdB0VdSCFDw
# DATA BmjJU09rjp81yJSGfzrqanwCClUbbBWpWPcyjXTcVF9ehZk2x1BFG6RiFWCzWiVmLsz11pAnqqGZQ9xskxx1liMHVaXw78bG7NkC
# DATA ts9jfFMT8m2r0+lPep1OJr5sgM9llz+ppaZnKTh2TMCjpnWgjVrGpqXz2kmvBe2yIEajfg3HRxMDCxtrUN0yKY4fYOtaj3GTAadX
# DATA YlxfWkbj31pJxekuyit8KfVjudhpubRaJYGtGqnT1ls1Kqm8crgtrp5Qz2zdRTllKtSFXj/ZvaIynJCFi2FtOgK4Q6a/HH2Jzccn
# DATA i/lC3WTPOuqIjxb58Pmg82w2WUxr8Y/jndKl1HC6Pdx8KWkB5mpNAXZXiXKt1MmAklasH3zCSps4Aqer0jZ4tHD3Z7yRvBYmEls+
# DATA 9a7HVHSopZWooWi1Q9nXbtwObODVIV6IbHoHoA+pZ4ViE1PmxNfEugFivA3gYT81Lov/QOm8ljk0ejxxsdxrHmkDJqcJB0ggRKRL
# DATA M6JxkwNifM70uDnOEBI0kuOM20sEZUiokRL2ojspMc2G4NvNee7wE7rVu2Pg37QI/IMv+/zLRjzyA4PyJn+T4yD+ltmTwqR3IMT5
# DATA c+9nwLPVWmigSD48W8xFCipmVRSgqcm/JPmSFQjyL3MQkjb1qDeejxwRxHFH8PglXeuIcE+AxU1yunihthCdIykFey1VEhec7ToU
# DATA 2enc393c2E9+TD92H3y6q//e3vlo5+HDnU/rlPraNkN3u7xx1McGbKtqRKcpXu2gBVeAxdE0juBFDf5T5ycPd+5/r7P5mXttcKWd
# DATA SKA07Tm8ofUXJ0pek4qpZVtQq5jqyWCcQ4xCN+8Nhy32NAZL6HjeupWBAKEWtoNOpZ0O7v5OB3Zvp5NaD+18+Gy8OMEFhz+7o8be
# DATA 1sf7m7uP6on9/cmTx9K7kJ7TPzWqoJ6MuieH/W5yo9NMyOl1OK/py6UjqJJEI+XKmrxOmDvG9wZndJWI3KpIfN47U1z0ZPPFcC5c
# DATA BTxA5wFVZtB97nNoB+5zbskTwzMdUPryH+xVw1wmzb0j8NaJup0ucTVFeFEJeSagmX4HYEyKmv3Bv/3v9/i/k+7sR4eKBk3Pvrk2
# DATA 1tT/7t65g/+q/3n/3r595527+hk/f+edu3f/IFn7NiZgAU75qsn/Ttf/O9duLvLZzcPh+OZg/DyZnikOP769cv369d1Bt69oB26P
# DATA NEcwQUTTwZAJ1OLkyfxYSdPPjmNhiqp8Q9WywvxS3+n0bzCPAsUC6tef66fPBnPUpfBPwGMbDQ/1T+Ao+u9JvoI+U3ApV0U0W4Zb
# DATA ly4yM40piq3/hDb131K14z1z+upqbc3TxbBPfWDiq/uASgbFMSbdvmJSvZEaUGLcAkgTYtQM5uqrBs06GSW/QPS14j2cgFg1MYVo
# DATA jGFfvWiJWBvyoEJhggP5bEjIivRS9hXl9FRm6AKels/7w3FjmHfn87Na6OfpjiB9RL7MiQghVNXOhhAIQlL+ZIyJ0buUweZEf99M
# DATA XBmdu8RL3+B/azRs5Hc0cuJaw/F0MdcvzfRuT7RZ2Vexg5JNv2NNOw+NIr7oTYeL1+Duird2JQFNwfQF4u1J/kxNvzoOasvXk/Hg
# DATA VLWxdH6gYVO/+uOHiHh7Dw4OHpcjCuhDXScEUdrBbEyHtoedznA8nHc63DNS1E++UBshdbCRrOGBVCcmohX66sQoNPLesZIGtJ/v
# DATA OVlADFTJhVGx2hBYsMM24MTbX7BGp+AdhL/U5M3O6M+jWfcZbIao46s3R0/Us66dA5RdJ4u5OANqvk3duuY0Pp5WSwPJoAnL9t4M
# DATA dP3WO4019f/WYbAjiLWGMvCj2VxPL6r0eHdwMpkzrcu1docidGhpuwlWnOztfZLMF2MYGRwGKJHKIL7RUQPXEv/CBaUVbMyUrDec
# DATA YuoQXmn3K96H6MH52epHk9lpd9Yf9FcfzybgNJvY5ZRv1V/wzs7ABc2dTV1YYYI4gdSF26FKhi9xQEF0t+dPHjsDBIOqMzCisEO7
# DATA msETfQPgGAonHA1hqcW8gJ/xFIOqRXD0TXbHu3FDzqOTm9UuhrsXuOxBurFQPZwNf8RYFKBs/nCgLtYzpGn2c3vp684B4tX3F0cj
# DATA ViFiJn9U8w80u6zDx0gXYVpoTcRdC99mDS6bxcdxH+KHx/PVfU6w4U7Ui9XT01OI/TlZNa1ShhvbYjizjtuG4iEDRaFhW80gLrl2
# DATA W2AkwUn9eHOfLevrWQVPb7VRwh22K3YPzA9YcHHrwAS24D+GbLcM+XZAh0J7GF6fxb6mazoyBG0fvbPMQKrRARjMxTFP3r6ljZPC
# DATA RllkooRsIFxRlryf+N8usxz6xAtEON0bRVom6lI7ezYocFRktizsrLonMTf4SxkMjR8kSRBRS1+Zxdg9TrJGb395NQONu3Pru/Xk
# DATA 7bVb8J/b8J87F4Rhyxv2veRWvGlp1lM0RH+QFa5+gA2xbGFwMydH3eFo0G8ix0i0A7gdRCaDNyMLUYvaK+vJPm3emPWyZPJ+77Oi
# DATA PhkPUJfME3MPTMjgPHOiivaSxzt7+7Ar0GPWj2qFzqnb3cmUwuSsYU4oUPBNPakhXsWR2ujzzPEryRcjOMT9eUPfWBD90qu6DgXg
# DATA 2Y9U643FvBdTixVWNswnQFi7c6qswWgatfQHwHrfWltrrq15QTNUV2P+I7BKxUMPTXNcVtdK37SiHebzxV90c12i5pdu2D5ntr/c
# DATA VdXpHwgb8/j5YKbk0Bx84PM/WXT7INNN5l1UHrcAkKc7HJMNyrjGw83PYfEETIDXTvKm0OKoAHThu8xMzepiNMJ0RbVZerCx+oPu
# DATA 6o/WVr/bWW2f367fvnuhvvHi5gvlUxJ5+5MBMeuj4Ryl977N/JTQPHgbczZQH2LA3IoOvlnknZPuFAUUuhOBgLJxf3/r+5toAFE3
# DATA L3V3Agey9MHW3saHDzcfoBw2PFH3SXz8cOvR1j49HbyYgl0Rnm5+9nhrl55Oxp1jypFrqzBZa+3csSuTSadme7d0RsZfjCenY60X
# DATA SHRNZO6CntahHfCQBx2wbRK4cQcLENLhWlb3SsBnnfmse3Q07OkyclnXkvda1AT88d21tXfWv/vdW2/feefO2ne/u65vLVgKexAp
# DATA tGx0W2P03E64F2rvLuAGm5tFBB/5Z2com0VG1oHdO+/oYjSIdDyh52nWWEynSha2KHy6PnND2d7p7G7uKeqr1vLBxufwz6ebm9+D
# DATA fx/tbO9/An98vrmxKy8rRQuVq9YmM4gzwOYT2y3yH+vO4NAhjEM76BFwAWxImvHN6G0/75l6DPgCfJYcDnoTAAAxBeUx4NQ6tOMO
# DATA YCYP9JZst+VutY+xQ2Z3W2OH3/jOdueTnYcPoP6zPNFn4B7aI5/TcQW+1mcNubnBAdr94NTSEUugyLvC0Cj8HFdbovf8YDCbKAba
# DATA HecJhHrjgWX4HkkqGsnmi+PuIsfgj16PEkacqN8JNZDwAW84F1zYzO+3/EbNgVOzuR6kZqB5xj1lKYwmHxfx4EBcGFOoJPaAml2l
# DATA c+Yic/MWuSb3iOd76C/Zrp5bmnSo1O6bexasKjlazBe4VGOwFuYJOmBbvZK8Xse2qrUGQrdL9tCTHDzWKI2nEmiSH6nFvafk5bm6
# DATA 1lMXT7pniWp1TLygO0KclSSfgsCvaUf3Gbolrzis+NyyrSZ7zest3uQ1MLR9Ay6wVs6g80CvUspEaGkQP9aWnVuK2K2u31q9vb5/
# DATA 63bz7e+q//tBAFuTck8fwmp+CKHPqj0m4c67PU04mmZiwXsGWdgW0Mdxd7QHfB3hx0Bcxdzw4OBXQ36fZQGwXipMguCLb0aiSCFj
# DATA 4aYxzkXa536nO08DMe1Av90g2HZ/7sS3IrvzEGGKbAv8LJX5IxeCmLYgzKLGpbJkVa3p8xFENeOsTX5Ivgv5cbc/OYWo51wMw1Zz
# DATA GfI9Bc1ObzJqirPAIhdqXRkEjLTPws1Cf6ekLkw3Wddx8xBLXLO9Jv8L/PlELRzonWpiKFrTZwf4WD/BknKoXvE8t0VdpBTdN836
# DATA eD6DTF/ufUErvLn0ga6F/D9plI6YDLVHooXLNdqmb1YN6aXHsdma7ay5LeieuqeBriGZmzMA+vguyjbqtk8l4NftW1X6/Fj31ehj
# DATA HVFViqkclKb+RFF1NuDk3C7p5KNEQ4RTFJgKgqWK92x7koRbWGp2ZUZJIfU7EE3FWm0rywqHuI56r4lH1kCEXKFO1cib6s+D1fW2
# DATA v09Krw3rd+t378C9QTWXVVkYiR1Aalyt7+sm+TGYiWBHkM6YE9GFXtM8geHypFgF7jsMeF4chte3uuFsxtcS87fyTQxsM+P+oM+j
# DATA +U5y3yxNooQitVnmqKLUHozJ4Lkaw+nxgOo/Qc0NcuAu4M6BsxZIMHwhx/sjUaLhYNRHKdO5stmDE5IVl3IgNdWjtfyyHmNgRZyr
# DATA bYgio95TrxySxG/0vJAVQW8z8L8FqUa/RQh+/76Nk4+XVoMnH2XfG5h77prkUKZeWSQw29m61eQMn42RHZ3namZpJ7iqjdzJTp+T
# DATA PwyiBJrDE2XiCAh8ITcUcDzbw+hHbSRauls2IE2Tnw40WutOh87VW5NJ9VxrdWuofYJgWYi8QTPzzcOzVb13ME7HoQkgkpkAwu7R
# DATA AAxj1kwgwYus6VMGZxgrqZOt1MK80FDUsqg92CEeQ+Mw8VmAy6SOlo69ylHPjPIi2HfQsnPQpswudZxLy6MnR0f5QKjJ1+rJOnlB
# DATA uJVqTL+lc/UB1djSmkP6iSBhf4jCnXlD1buMDWXcOJAVviKg3oMUf7l5u50XuLnxizA4BgpaFQ4iTUFmmWpUFaefnQ808rG6zKEh
# DATA GlfoHmkD9cNugoChibp3Dyf91IstBXdzRjw+4N60wzDrUOWUEUyjbyYq7veDBRlLBiyKUdMY3pojdCL0wWQS94J6B2Pwcq3F+pHd
# DATA o7nQdxf44awoyBRYAmEBcEncPh8qofgLnxU6EwLdFNW8H6ulSJ2i3Sn1sGmNLOcX9V4LuhevdBOr4DsoKL0HYJxinQaGdzio/uzf
# DATA tEota0iOcx5cU59W3rhN6sOFQzGwiAZKZKxIq0vGgE3yL13Mp4t5UYbzInsyecOYLqM2ANbgEGzJqp7DCXjTQG08SFu2FWlc0bXJ
# DATA 6Lk2/JmyjBFDyOQ5Q1yi878Go6snPoDM8Eh8LweFLtDjs5p4q3gB1J9VUamqcakbfAJ2gjO4yDgToKMp80bvWHWoJois6Bpvpxb4
# DATA StD46UnHeDtIyVcUczgS2N+Fuw1hW99/srff2Xi81dnf+d7mNhDXXUCM78G6gEWCzMOJSdGtVcQtp6pHG7s/+HBju/Nkb3MXkvWi
# DATA Bo91pt2+Ep5UDcalRyQSNmJ8vLrHG3t7n+7sPpDV6U+gT2JyjFMB/zQsAyQ0wzOwLzexqDkWrJ7Qf8o7XdO0dsFWeeSvIBMAHkKH
# DATA KiK+gFf/HAPKrQIsyriGLEqs0icAT2PZ80E69CQNeRmBbWjln1ZLu57TFx2s0Ao+VH+2XA1Mn1N5e6PC8wL1iBGldhvAWF0xQd+7
# DATA xSbG/iHrxQyjFoWtTpbKnIWFAyuyajaFbZRE9U67Z2CorUvVrmt9iUwOP7T6Tu2Gre9k6m4B1zLf6kthQ+7qkownHtR1n4TsH+KF
# DATA mMqk/KWhFPWlRRcyVWaVea+gBDiVBOVHlv7+8OhogNB9dCO4h41O1JwBL1ESr8eN0V+fme15yl3BY8Fzn+rJVw/1nzLOqhkd7kUW
# DATA BKO6w3BjUrXveD0BB45CN3KsDjeV7bJ3wH2BAsIhBl3M2pYsczp3e6h1j9qGwiSapjW9KGTQEqzdsmU6ESn1HiYN/1BPcKM+whyZ
# DATA /s690Eo9sCsdsaDQTM6tkHEB0mG3f6YeqhssBhsvDq7rBblOOdUWGm4EimvdLmXE6SnxhD5d8hko6hTbnufcPHU/u0hlF1F5g16B
# DATA TDYoA4+qomkM/352XjguWNcyGvZ4NlA9eHY8N3ZzyRHVfZ2E50ayi5aPxC6DG1/Un511lNDjB3ekD9TqqecmQpQM80QGw6PjYj6Y
# DATA 2J8zRVhhzOTUmd6XrsVozJ8fq0MCXfsAd3qiPgA2h/aFM1BY+926Dxt0VDxeCC4UnWHpAxTzrB0GFXYblaK84PoBTSP+shmoEDKF
# DATA 111e1JAYgA2UUpkxmWjf02bsCFkspusWvbSc1lqX2ggyafRSV+hu5UlQBcIDHVZLkYNqmJa5ezPe2neSDeubBPYVJf+OJordso4p
# DATA MSA95IGOjsQAYDPuDQF5HqH5k0MloPZHZ3QHbEQbcmL1X3+K49Osr72ae/HrMuZVfJTv83hJmw1x8EPY37MBnL+pOefziZ2PKNAD
# DATA bHVjBUnbmieEY6JUttW7rqu2Z6a08pjL3HLWrW/7ig0ptmKGjWRH82sHMi229wqYpB4An/F2lF2yLBxhj4J7RxgcK0OZxVFThdxw
# DATA 75ONW2/f3XvyaA/9WiibHodBNPLjrnpZm3poxceDF/3hMzieqOZJkHlMKRWr+v10nJI5CCVg1MeLm9uz0eSwlt5g0p9lLg8litxn
# DATA LsbTdJ230PU2sDrJGWUh85yKabc2pww9hAKW6/hrsZTRdWeosybz171ETDfqlXJseqEeg/WdRS/mU0ryo2M66eOhSqOwBFdCJAiD
# DATA rFEeAofa1IcFuBcpLshO9JuCVtyrVKWWSHNQtQG8uqzC1UUDHaDnHIeet9bVDT3WCEppIVSA9P3SukNbmXhd1B0lnqwSyF8s4jzW
# DATA kzM0ExRHtwcf6JvQKt+Eyr7W8ebRUHPYaeuoJXfvgPDo7bU1IT/osHE72c1k/f/9yf/yNvgB0n3T2BQjdzqTHYkjdJdGyi4LYL3k
# DATA XUREuaL78B/t7Ww/QEj1wqsKEZyr3TjMU0NkMI8LSZUoX4Lehrz0GsLMJQgANq+kYUDrVVW0OBxKNZsVB+Wu/7cQu+pn4/n24z/f
# DATA uX331pob/7m+vn5n/d/iP3+/8Z87p+NkMlbC9BzRvfqD5NmiO+snaK+4l3wxGEwxygkOmOIhCPaAfiln1gfquTqQUDwaCYo3PM5k
# DATA J0I4+QkBRpi4THUUxxP9YzjlPJevHxl6PBq8sD8W8+HI/Jp3TaynTfpk4kgHJ1MgFSsr++BimOjMoqAnJhxEnK10ZXdnZ19r6gkA
# DATA 2JRbRUhFg5qSrTzY/GjjycP9zs6n25u7Hf4yvTmZzu1H6cqT7S2vxhyJUp//LWqgoSHRspX7O9v7uzsPO493dwBV0q1tcXR6UyaV
# DATA bPT9GmGJZhPo8d7W/uZVa8lJYL//cGtze//KXRkNKSTw0cZnHaig8+Hn+5t74BRpA2XMS3iuRGicws7+5mc4v2l68GQ8nLdXHghp
# DATA zir9ceuzNgvXdAXBcFvjwfx0MvsC5IMGewT1IcvFTM/zCuWSap0oWWaIBmwut3LAKT3bK8AzW+rCCNkoVzZfDHp74HbYMmeSz2NS
# DATA tnFuYq8U7dbwxCvkUondBE7VUjLPysEWYTu3Vz7tAq/78CzSMTUXekk3P9r6DGbnwM7ENswExjq2n0J+6BEknNGPFDM9hBV9OpZC
# DATA MWFP9GkSTQk4QXkr1Uu/8fgxtOQ1dB9XNk/tBuEuHaUH5/bLC7cvtB+S/fuP4x3heFwuRmYL2yFr5LsRZoTDqDIHPpecI2KZ5FD2
# DATA 4BA0oGZcRa87BR/WDsnc9LAk5TC1jv+VCen0LYV3oBPdYlxNDY1sDKcdpyRm1RuajH4rbkgJ3KyHL0YDBBRaSzANAL4Y5h3cML1u
# DATA PncfLzBtL96g/NuaBK/cSLhYj0N+tx5DPWr+xoO5dDVKHfMrCIXUVmbydKqlBWOmqqQO/hCIMeSkPGIQWD1u/M1eF92T4Qg9g4fT
# DATA uxjUmDZT8gKwoK7DaWq0oFx9YJ2owe2npl9n+v2QchBbYV9/r/6++/bbt9/OyuZIa8/xvIDYKuzlUNNsMUJ/1TT1+2a9VmrWySFV
# DATA sn1vmvSx0LkufpEMh0eoHrg+mlzHQzCdP5URnEXfndPsXSQ5bK7kHOfs4jI19GeTqS7oLPORoj3kCjGE7XCObFW1eL4Cqh90zAJx
# DATA Hn7jvRMEddAMHk8mWtRXUvxkBm5rq+tr6uoHhvMz7tu9lXMzfRdqXXsnU6ploC6jqzr27ocL9Xiq7psrVOT53fJCFxe6c/Cb+haZ
# DATA WvW0dOLUe5gWWd8RRW4XDFe/LR0w1Kb+D0i6PjaUpBlnuYZTwXtRmPOAhKXjozlFHlHwN35AEIgDeIBLo2mjS0R0TQ1aVQy7xLQe
# DATA RdXmqVuR+NA/J7sEs6G1ot0xHTdMGZ6ouqk6DcnUHed0TYdonaO0P0A/lHCHPSXk71jHkQASQUhBtYZTZu7WejirPfzvEf43ZTYh
# DATA 2s/CL0rKcn63nrqqnw7H/clpDQKQ+W/jq7mB3KBvRq16Sb7gvdEEwifQV1ON6v5gpgRzJEggxUM0f8LMKunNuvnxgFPF07y89vJj
# DATA 0egSUkbc19gDV9sHgsCoadueJJNT8Jqkm8wQnAJQKAJ9uuLSZPXXclWuWM8QEAEBKK5h2aSS77oz9BH+46f5DXv+1Y+n56AVw0nI
# DATA 533FrUGr1nikZPqth1vbm4WpT2NTk+Nke5Oe4s5g9M6lc8ZKJ7GDYi6rIo7pyfTZrItHNqG8QTxRaOECTwaN0EG0BK3Y85wORqJz
# DATA lTUk7G7Rpq+5+HOQwiQhT0hB/M1gFR0kKgivOyxf30uORt1nuRaM7imCJ1kQ1asWeAA3voXPWIhlWB71721jITvLwkNMBAVDMens
# DATA LVmsFLZG+i5Gx16k8eMTXSjZqJqlq7XIcwR/rr99Qn3QxEaCIrOAyK5gACxoHN3Qnb7Mt03KMbuDowUF9ydcXgem9Ot4d57MuujB
# DATA pu/RjZMv4O46BdNEC5siXzWMCVYCaStt4F5cjYFDe5iHR32LdQh1e1iH0BqNmQRn89Y4nZkO0kw4JUwYtS1jgaER1Gd05pzASU6R
# DATA CJxB0nznGdJUMc4Sa0voTKiIrDmbYDJtwPeoIcZLZ1mWbrzV4IXp3bX6uf3mIg0SaevMGDNRtSOeyVvhW1zzW0l6Ux0gOCiio5z7
# DATA UXaR+966gnqgntwoGyLwHBDDRa8jgjgGBdsiRhSvIonT5VaI4arn4FWHuqLG6fFQcYJUPXNj0NWDwjTXNBmBR6V+Tvs+eM2hN14R
# DATA dLqMfA2EuJapfzoLNYZriBGmLvgD9WtJeYx5/cNkbbJ261bZ/DwZg7N98uSjTxOxjrpeGdxDDekEqsLQMJh3GepGF6Ju+PwLnjb2
# DATA Olt7u5sf1/RXuq84GvmwYMD+d+EYX2OcHIJnB4IWWrj4UxJZfxLI08cZNPTLWIPWb3l5ZovqqOngP9fvwI1lUt/kva46JeIQozyb
# DATA 1j5oKtKQfXCwtvrd9vl6/e0LPtB1HlJWSuVhUrhbmN1hMT5hNQtZ6/MYsWbSQ0fRiw0mTkQ11i9D97w0H8Az1REkkHfgdoupzscW
# DATA U2elhV9Dro4KX6HHhF2KOKyTrVYkVrdiRNW2OHAV9wJzjCppDJwOhp0rPanfwAgKRxH3EfF2Bm/ON7TmMpUDq7ZNBmPSMSG/uyIf
# DATA M8pyuAucTJ4PHAZ2VW7CgMRNSyJKdF5aEGDvDwxghkdZaJsG9wx6B79uaVd/ZLLTQiXX1LBU62pCtVRWdvE00Wch+/hvh1uagcY5
# DATA iFlPdQHr6DUt4wP/tTFU/x0ytfeBp12C1cYnaRmrFT4MivEh9JET0/vUN2bcp2aeejYEfuoYEB7jUrAdqAYMs7t6tLH6UaN5s/1W
# DATA pk0INctJFW+t21/ZB5nPWv1VwV4unaNwckpZr7+TNHXAxg7W2x6qFNAnEizsR9daTFvggk8U5KQ7JcQsquZWW8dW18GHDL/wTn/1
# DATA 0RwORhMIXphPVEcm82MMfkAtjQy4UDQ3ZjNiWmsBJtW934RhRMivwzhu1A4ijK0tZkanv5TMDozNqcVYSOcT5IXjs9SwIvXfTGBe
# DATA opFOHtylzBeHwbyIR+EmjV7C3T1Oy8GxOvTrG2O8ZtzOOMzOiguHNL5AOlkmXYXVF0zVUunDjaRHg6q8zptzgY4PwSlprly6R94c
# DATA g31TzdzFZYkSGxWMNRPu53V2IYUDq273LMlkmbi7ZyuXXEi7GSulz9Lb3RO3IrPMEtho0B0vpp0p5vslPE/truqqN9Q77S7gZCij
# DATA EFbSVnUP88looaaXYCEaDbb1kYJpnpcw7SPNkLhH+FUTpnl+fCFwVkzCdwRWuTEDT/R8QFnTWGLIM9IStUvCtxDJr2Vra4w85s3z
# DATA DJlRtyfzj8DfJuJQH4CmMBwU8vuH29+rQTuG1y8h0MEUsJClZsH080KCo6CMZcJT7czg6QAl3cwupuyh6RULG2B4Dk6s03UjbuhI
# DATA sVrYGsaWyC5RsIlTiZmb7+9/lmXxZv0qHBnqwdauO6fxSigK3quoFkhjTk0wXfoBUikY2bp8ysKV6/ySZZdeV+S8cnFiK8zHFabW
# DATA O6sIbUtnlUAGvA45BzY44BE+EE+Wgw1wKpyd7Yef+8lw7O/tDyF1jUOfSs6NDytblkNndhhTLPPhhW/w1CJngf+MJ7WsXP4uXHFx
# DATA FJLozq+6OyLIcdV2hEfsBDa1kbxrFIjvoBhzYD8UzSo3f1/uRANO7PWAFwqvFn30KFa35fnR6rsWbpQ3V+94OOrPeNPw/ivlLJYl
# DATA Sw4SimPcBY7P1c1YFEW9d3I8PjNqHz2eFf92cJOAd2AKeuAbwVsJAc2NZAADaFzZioJonFndVxOpLgZnzrLmkXU1g9EcFXvWcHNe
# DATA BpOIX8hZpK/4qn00ARlZX8xzZt6RNmcDE1SLv53F1iV88UAJMj6uL2opGEKrwApASC+XMQAY7m9NAE4WDbdbaAGtxTYcuHPGNxyf
# DATA KYeYovPnTUI7GujgofW7t9+9Y8EZ4LNA3PdpGXRu2h3OcswqnsfAjQWiP0Mk1TUizhhDGMNtyWBJVEWFnSgQUMikjOOi6GBf+0oQ
# DATA VwCw5MCPBQBXBlF04OaDJq+7ySFk3Ojg0DvgNdPCP50jLsGS5phsFQGTquwKMQrfXU094k2BzgYk+tfg71kHEp/Z/YrGefO8rFkS
# DATA 9EdqGGonsp9cnqyu4teUd5SBM04pGQOY8pzth4dadKJhJeNgV1oUkcyZZG+Trwjx0jFB0KbF0HJscRf7h0ok+Bls1jSVM6hVFFiL
# DATA ToHazgym1LzbO+4wCqgYEapnYc2vMr+7VB3XXjrD4d7hdtGvMoubYNIDwpJrH1hMubX63VsXqd/t8m3Hw9bfeIv+BhaclCs9jFKm
# DATA am+SV0Gq/uBWaU+gSASxcVAY4xxV1xr5cRpKc0Zn55A4qsGhaiyqPRkPTbRQEOKtl4o7oMOz+k2pA6NUBYUR6EW6ElFKsSz0tKSi
# DATA pN/CZzWIfFCsKpdxcroTpJOq3kHdoRrweawej8ltBF2CnwfNW4imdZB6kRqH3fz46ZgdhZLVweLpGLGaHFoKG5GqARUdItqCfAKA
# DATA sYNekprNasrAuKgEaAaySB5RGkt0YiFEG241LVPfwdtNjbTobAjEiUGLBMRfsPKQP7dVq1dEy6gQ/FcXAkVGPnzBbtXTxbg3X1DQ
# DATA du+4O8tb6b0//PF779ey1KsNTCzzQT4FP0hsVVUPdXiloJUBQn+jr61zUwX/rBoWY9AqHArbSfxTz91ov5VyMp/o5bDgf/iBs2zf
# DATA YXTLf4daDEL4gd//o/O7av3Q4ckMZK4uZOmCAb0HSUZQqaGfmYozfM5Qlvws92+ahdvE2yp80C2Ju9xO08dIyS4S9LlmKJa6QIxy
# DATA IFnoi6sewLHpkTekhwJnsxHr95x7WP25+nZjfb2x5j251dBhmBcSyIxnBIR00krQg4O1NlSvuyxerLcZXFzRizRKhE5nIBbPED3T
# DATA jwlBd7qtFLlOTRPhxdFpR4eDIJqLSUpupoeeWhgl7kwThsDtZUhydOOM/6aH914iS6qb361LUgmaSB1Fm+gjdCCrbfptmO7y5xo4
# DATA WE8rnL+eSdbsT2mVfoGMSOmjMOZ3FX5zmL+eXfh3FVQCwOZoHhUZmhcWRW9cLKvhNDXUuVpQMw/cWx7huD94kbSCOabtcDxEN0Yo
# DATA 8p5clKaL4ojTicVw69HISPcFn74FRltnTcWmNEVwc+KnB06NPkIilW9xF+NWBDNwfc1zasziFa6bJS+WGmC1iUOXe4t7PNmDjiSp
# DATA zwER1M3E2a5hucRHAawHeRTq2s1gM4ZfcKDrWIrZQT/kmdst6od6jgGMJl+4PoiwSnq/48IEWg884PouI0VjE6bS/OZuCXPFML5Q
# DATA 9x1beewWYMiOUzpq1glKhRcIHxxXLdjHCwqNMFKXaRxAYZEzi1wApuIw9jIOvwt5FAiv+Vm0IcA15huRuUX4EZyR0CITVhTMS/R6
# DATA f+WudMcANqWu4sO5jS/SHUrZyPQYfTB0ZhiZ2Vs7ktDVzCkeAGrLGxL5zyDOq+Yn7GXyvnUycVQ704ziLzx/Ev218GGB1bMVLjM5
# DATA ixwvMM+JMwZHh1kc+UVNUYYsXUgD2Zteom4/UhBUuoGCfskW1itlsQjJwyE6iKIxxFJEYbMkRDNJoq3ESwFodYqtyiME7d6zHZoQ
# DATA KFO6Eq2zFqs0LT3+yD0KJFh3u5s+Ml4In2VxiLCbdOIvSXd+b/NWuAXkEpvUecgnSEOR95RgojVSK2Ev41PnUiaM978HRm0mG+BZ
# DATA Mp5428vTw5LZOtdcR3hi64jUk8lzQNswKnKC+BEPwNHT1w7IyPI6eA9pDcGUIPNariZYMBvsAfQVGG+WORoqF9/b9tWosobzAh8D
# DATA kyp4ggZu6H2NFwu5YagIo2DMQ3UT8Xunc6GqG3bdITlmdEgxANsUZ6YVcYXVRevJYIx5wzI2KOAPUs66PQ5oDq2LFsm8Ga8tc+fM
# DATA slKBD5fY5NRhL3p28RHb2oxYCzbw3U2dPbM/FCigaahwDJeJA7u9zeRiDIjtZCTMIaO3xZ1LHL7HeWIwzfl+b0qnAkHzA49aQ/11
# DATA t1qJG81ezUUjBrnmLZ4/Qrt8NlQ+yypBsXlLR3H4sbXTVBbLl66ZdkwAPy9/aVwoisja8HeXWRyHYIVL4zvD+ZpmF8OQNmjH9r+W
# DATA FvgRFnjspEsVMkfpJbx6ltYWbil22+OdFff+CfesHnArmIQqG9Jf11rgMsc+UTGPuSLHvituYc/FMLKHabZvLt/KxgRF49WIfrnP
# DATA FkfdcSFL1DyzLlhhBX66osPX/KR9gusENwVuKGjSMVAaaznce9goOZtMh8jmACylAfpHRBCr4U8NLtjoy4RT4N+hGE9QK9clXZXj
# DATA Drqzwah7tup4166Cd20DAHVT8qFquJiS0nk24U4YX+9lrlHgQ6o9YYs9sxhIwwfV4D9rw6nNgArxrWkjRWlA/UAD6pQkgeE0cOWK
# DATA qT+LfLhsbXgF0f0AXzPWet1B148p/ImaKCoh0rM2KAI3WzYtuApqtGyDPuJlOR9OLxoQiLoSJrl2SDoWryd31r57Vw7ZCG5HqQHA
# DATA eTo2oDePJzkD3+SgbFENJatH5cA3br8c/IkA5cOfMEXV7npoH9q5EUj8rCR0uPZBE6OHf8w4DFkA72BDrtSqXyQhA1DV29DjO3du
# DATA c8xxwoaH5Pqst9rrqirUcL3aVlXx6w7lBsO2os3Pu7NhF1ejtjTuWW0T7irPy0Xi9qeMZx2lvTlTHUyJxH4SlCy1dCRqpcLuY0bZ
# DATA jt1LcIr0dZq3u37p38Qd8gHRbCnDNABtys7X62hg1YnL/SbthEU2xx1SmE5R+i49Tk4PWy1vOZwUU7JZ9xD6k+AYpYZRTzs8X5I7
# DATA Y0ecisLI57wBOAeKKR5QJXiEQsm1pKcRBgvOYyfdGfBR8Ogn+oHcHvmC2WNN2Fm+lio/VpPcIxSHw4EBOE4vcb04UuICNEm8sczg
# DATA Sv1R21AH846HAfkCBuf72lA54oUIHCbcuHBWuSfwPhOZRuGzguukK6IAAlniCydFBu3jwWjqGPwdlyFr/9G95/JFyo4avXctjVFc
# DATA wKfjbwAYEIgBFA522fVyaD3VGbRu0OCiFVwCfM+pLYsdHF6qgmmueA+mzlZY42ibwhvMBU8qEvJWVv69h6cohdTRpGdwHBjX8Kg3
# DATA no/IAUK97LDLrm4fnqWha5spanLvhM67pgx78N7f3dzY1w67uw8+3V3mzAtWlLvaiuIGjXjOt7b937fnresGfVkXXJgyQMzWMyf9
# DATA NXGdGke4gtI/mZ7DfHU2P7PFz8DRLg5RAagXYKd0pi2u4+tQ+IoOVcldTyv9NGrJvkKcazHYD0dj6YMjwtDzJrY0hIA4Q2S8K0pd
# DATA S0WxHpdGON+AD6Xcpa4aJnyIpkxRfApWq8XMby3KAWjvdK21q3iraV/pMje1K5v1yoDvpJ5NKF+NdXEleOVfXy/jSngJjTxbVbcn
# DATA 0jEz1MKHYsY9G9ryxVAR29Ab1YFI6tTLL+9w6/fXOAsnreg8+b5u9xLW5BwEQ5uEVgczBNip1Ld2FvV1wI/rNv1Jdfuxv1n7vpOF
# DATA THDge36U60as+3yMPy3bPOUbqGSPlE1k6V54zUksnsjiyYz0ooj1+7uyYL7d8NPchjeFlLoyFtvVyDP3BNVLRVGw41pKGMe9+Qgp
# DATA 8zDX4HSrSqBD5eJy9GMhnAlAxDS9ykGVei9wHm+AbvOLwVlekxwyxjEKg3Ajw+yq5ser6l4FaYTcxm1AGfiwLdPV1b0ORbP/2Owg
# DATA sxNUo61EkvowxH9BRhWZq6qB2N36Rl/DX43N7Z3N7f16Yn7tbz56vP+5ebD52dbeflmanGJSSQfAM8zSAipyTxHlxreGoOtMIgCd
# DATA JsqloAzKCDiAOgpbsvC6QQ0hHT0xAHvy+UEAZEWPL4lf+3tAvFJNwgUgANnAa4mDR1RqmqDiAdYGStneKylsL4EgIpGZFtnPIoq1
# DATA UuZTm9zUy3tqHLifDyeLvBOJJ4neviTsBGp746XM5KCmkQNtnN2CSBay8SILlrCF8ZeOodl5tSKAlizGW8AV3detBG3Vsd54Rmt3
# DATA yrS/V+xD6/gF6YxEtAIejGofJdpNi75xRg2auUC49fzSjOQYb029RmeBrBhRWT9d0RriHE0XMRRqd25eE1EV2AXaegKdQz2JBogB
# DATA vW8H9hisxkWbKMZyrHDMBCLLBAMGzykyHmv1kc9kFKUFNQv7pz1kKaeONbYGOEc+XoSz8X3ti19bHN7JqcLHZYjMPe64TgedMTou
# DATA KQhk1XM2KzeNudP6pzQTCWjmnvmm2yv12h6LpiNWmh3cNLvwIo62htKdc+jd+WI7uHPa2xFltH/0W/J8ErRdeM48h4ks2rRXqB2c
# DATA 2bBIwXI55wKpeX9xMmWzauYvMul8jXb3KsJYWJJ8cV5HJiWQbhkxEUHYCGQ4b9sL+S1Q/rh6EWNmQfjfBoZ+xnDg+NSV5pWsLO6W
# DATA m/IFPorson8lkpOmNwxDMMsNW4ju7ds/1PAPkJgWD7D0NrJswSPEvuqOK/hUgtg56eswU92Vctjhey8fGgVZOEncUC6mQeO+4/Er
# DATA cRsxZLRCLGUS1l8lgoiKNfB3X2UvePoOmGpaF7EW5gdqKTHgbTgXjRiAvXZJt1e50dIiSChXp+Q5GOa2W1v68aomq/EccbYqFPXL
# DATA alOE3O8IZLOLFx6O0cYSfFDWQKAvLJo2J9BU57ejsrEkd5iOTkf2tMyChloiFJ4o1ThebopCNR3YObguNIszsqW7LCB6mUQi/ZI7
# DATA UWbupXuXDNzGL4V46cpRAeIThxrZC1s4JL8v3jGQKChOrLPXE5OpncKHKzSGUW7OgeRz6gYQhWuIhcgp1e2DE7pA35XqaZdp8JZr
# DATA 8d6IJi+iR9Pbu+FcTwpuJWGwSPaaLonu3DF+HoYOHhUGUqCkhS0hG1szFVojRHzL6Hb4Z0wnWL5jPcprMZhKL8FxRGzf7gjZLY6G
# DATA LyA6SvV4lRZVwCY9nwz7OdrGbqK9fKY4f67I7WyS23wOs7xRqLr4FtQJutlLKzuu3DeYD2FtdQy2VS2ujoXVw0CCiopQ9aUtkiHs
# DATA 4lbIyE4i4SHu0HtAICQgnxo4klpsAzMD1NqwI13cGq4gMt5eIc2hQ42eZULBeTDIv8E5cjV55jPzSOj1nB57mNFLDlaceF5KN+WT
# DATA VpgRn86VQnYYFYvPCIWeBSO4HArG2t5SAtisQpO1z+6VUxTKysqt0GKWoKDEaC/GxPY0Cq4reT0eKVeCTBktb919nWKN6WRq9Vf1
# DATA xEqVBbdJEro8b/csgvd52Ut0dC+jmO7tYJEgIjhq7pFCXWR4rsINXZXnvLlTVGg4sTTF3wZvZLDLwTaL5rowOirakWLFb1bBHlNA
# DATA 1+hq+KYJWoUNXk9iyt6yzYtictH909tRMlNXwNtMFRVycHPa7d9L/mfYKt9Q7uel+Z/X127dXXvby/+8duudO/+W//nb+J+flFn/
# DATA zueXy8/cA61DHs3WfNzNIRGz+Tk/GV0yb3M9ebyYDR4D4k9BGudBT4kOeTR185l5vFBCuDqI9zf2Nx7ufNx5vLH/iRYrrDLfGs9T
# DATA czY6SszojibPyNsTnPp0HTrZ8C3ONCwTDj/a2N76aHNv32YkBpdifAXG7ocb9PQuPcLoS52j+O6dMJ8xJIURtaOBfGv7Y/ONeu++
# DATA 0B/evRPpnCn1YPMxTsO7K3v7qked7Y1H6HLbMEmYiAiv/NHOk93tjYeRAqsigyEXRtE/UhU5kO5u3t/cerxvCtiaDru9LxZTrmTn
# DATA 4YPO3v6TD8Eymb53rT/BTYYb6P334L/JqDt+1ro+GF9//z1IOYCoRflg3rqOoKDqKYbjvc/RJu/dpJ/vTfUTuCJYX+T3bk7ff+8m
# DATA Vg+xJFsPNrf3tz7a2tylQKXe5GQ6BC6DYG4ayQ2B3O68c/H0B2prfLL5WaTsEWYBuHuHyuzvfG9zu7DU7VtUavOz/c3tva2d7T20
# DATA ITWgVxhb1Mtz/PeH9E/+/Bn+O38x58coq6WNF1z+dHCojurwSDHg9ELt/t6oq+7Je2qy6Vppb5hGYZzrYLZOCBzpg0YuBYwsB4tk
# DATA FZ7pTfrgyeOHW/dhI/7R3s5253ubnzvGkTg0pAsLyX2HmSAM2mbUbii0KoQYeXg2Dxx2GJozCjjrBdpVQKDsCAhKFuRqEuuOZWwY
# DATA +YOBeLo76C0wMIXWKeJzE8zj1vb3Nx5uPcBZVPc4pKz4jZ4eJHEefqqH2mGzRWdOthcA22CUVfVr/V1UaqRPn2KAGr4o6diT7b2N
# DATA jzY7G3t7m/tIgtPMQXOXhF4m6ANJPw7qDhdUQtm9pvFdNcSIgXkHnJG3fWg0CLCPQTVurP5AozWaPzsNPOjffRsRG7uzeRTIDV7A
# DATA JJxTcFCjkV5QTOJsLqD1Gmn0Y68btQ+aitX+eDob/7i7ePHj8WL0Y0UvDtZVt348ms7xj0wVetpo3Mg+4F5hvtGtUEw/4l644PeZ
# DATA CZjMF0dHwxdq+54OIEUO394tEcqusKIRlNxOf4Jy7qX3nbOsvPfeT269fbvCEXiw82hjazuWiswQM6yxMYO86FNcH7VadNiH/XFX
# DATA /dRnv5v3hkP1myeqCLTyMidUd0+eUYkKybnPabgaKqcEYVRtCcma7q5f6De4SxSrk5aJ4iA/mGwoa0m3TvLSSLMsu+zER2k0KDQD
# DATA JG7HD+4NpHjQmxxuXaamhtppx5NZhX1NsBh2W///PeUDTIe6C3fnimzCCzCozkn8hWfDQzWVOSoHQCn94s7a2hKWjRO09/mjh1vb
# DATA 33N9eeMZGcqzJyxpTC7KxvZ9JV7v7LqN1iY5ubzCJRtRQsk+Udxk1HOxNNdEWQ6JKrP16e4W+nwVDMHOW0vMm/D0zdEl5/VnEzuz
# DATA vbPfUR9u3lf9+PzSHUE3hKsns6jcQ1Xfk4cbu3jdKcxH0SHrDFEUDP7AtmNpYyTtsWrY4HCbo83xsjfkEW9nQa5te5bjGsjOSfeL
# DATA gc0CYpOWIEjg22873bZ/Fh8rpGi21YCsYaM4VtGUHXBsDt0e0rihE4VTiraiDk2KTXhAvz2/w1mh0xBOrLCuucMOvYPUMberjSee
# DATA 81ZTV9WbzlG/RS0GSmM7kIj7e1HuEW4kkoDEHJ/QpFbSj1I9MpjeKBu1DO9zJ6XUras0vs/uCnkCeAP42VyKD47wQaJc7C1vdjSj
# DATA mYADo50WYi/B6w+3tjcUCYKXMRtkR2SBweYykY9FyW6D7kkEc9yEhVKJillZNOy3IF72kRvzaZ8vy7fi0zXU7zzcerS1H2ZY4d4W
# DATA 5VjpHs0Hs6Wji2ViQc992+fheFL3hiB/n0B4T2dMsOQ1bNV8ZX7RR+an+aZEuMLx3/9kY/vjzQdhcpeCuGWHxDS9TWwSxjtmeC0M
# DATA XDPCQNMNinWtwsIAGd/Q5cd9pZx+EHHWmze8j8RuaZBvFMXYg/WmB72r87XYNuACiJUbuhOLhS6lClEqiC3FRNfSmGutaLmiJFWU
# DATA VuQywhQtse3cpUOgA5rDTIY8Jd4g+yvJeCXazZZHbxXQ58sZEJduj9DuJ4+wO9/iTYSd0jkL+GaUi/OagJZN6+RrMfXetHsGZYBb
# DATA EcicUPk7sc+BLr88ZViVez1RNq7z0dbe3tb2x+Ht3ukuQ721dL99VaPFnHk6o5wPLv7PbHA0BNDwVDcLWj/4HbA4bEgCfdC3Rs/C
# DATA Bdw0EJT4FV8gyA8/Bf63hMtpTYAzJw/UvzIvgyo+644wPTW0gTjw3C2TPYIRpABFhjDju/mc/E9r/D2fy3TwvDtKsxIsYltNA4A0
# DATA 61jV/Qm+JnRijK/zijXctFKK276BoQN/47HwKDrQfb9tL0fvdFaDDwn3mD57A32ZdcE1Bio2ui+p6I6rq/fOxvPui6iWWvFhNY2X
# DATA V1hH+hjRjKFirHuaMcaGc4Srnk0peLHQRUYDqLhANUmafcwShadiMGfh6hpYafLe8eCkq13Uc1L+4m6CQgf6fduP2HTfeger0kxp
# DATA EWpymrO54oD70C4YCRQViNyOch/eoW7fsVVesUsRg5GqH+/WqhkXiCjsozfZ6gnP9bCPkXRg0KNQAhPFgAiTEHyN8x9wrbCNA6is
# DATA 7SqcrfFPKll1WSxmflkNaaw9ra712gQjlpcxip82SA1toM71c9jsJ90Xw5PFSVGSF5nRxUvmwhPONRmzna4Q9Jg1M53ra+AaVPNm
# DATA 9fbdtaydZVcgNjJmnfErcfZomcqQ4xnUwGwCeH1b71MKsdcb1VrQL9ND/MCJqR/1EaUQtluYKcYJkiKMpmiYFNnXXKhKPUL1sNFT
# DATA 8hc0BVGSY90oj08MnxuzGyV9+mJtDRXcuh+8S/inT7yzJShEl58gjUd5fk76/YsLpztasMdRCpsXGrCzqjI9Vd1RhOf+5ic7Dx9s
# DATA 7nYAUHbzs32vJzRzELZS8+bVVQqnmFaEeqHNW7QVYVLvrN2Jv4pSj/O0ezhZzI1NHn/dFA1cNIaYPGqALhG8TStpOnc3/4cn6nL5
# DATA QEmqH2/uWfHRwRzKeXd6UBTgxQaQ4WgORXnZBNc6iY7sE30fGXtmV9y2WslJ1gRbJ9ykG2ml0YC4rdbt4cMtMCKGhnxDQdtEEAoN
# DATA RZ6sr3OwnisS1jRUTRM18t8r4Q/ZheRC3m2CBD11nttWHYZehcSM0H4Z+ELAhDX1EbDSujgidXRb0TieVE09+ZPFZM5ewJkhDcGh
# DATA sQH+A4EnWUKXGO5ZklhNpTKTsgr2irGmLicbrhs+GwT1XBF/XpyUVVj+/RXkuN3NbaALUoyL7R1aPvTjMvOu5kIt0Vzrr+kxyH9s
# DATA n+ZlljKVt00MFgfXpAmHK9NEzFff2975dJsoq5as3M6L/ZYf6OrbZusZ0+nZuCcVYULX1YrouqrpKL419XeguUBFEgwppnCI6rfL
# DATA lDYyYphE9kBpcwlt9qe7crBOGM3mZ/cffuNqblb9QPhNgbKblb80bLyQ+K+ORov82IXKKtsurgXC0y37qiizdoEOmpeDaEHfcfvg
# DATA 3V4TUQXs9zEY54obddDVosUpNoCidQBWiTM+5gO1o7pqyfNWLa0DgW+mmc63lQU3WO6H+uBk2OOplZ0p2AVw+iaz7uwsIeundA4V
# DATA 7o847asAPQwepg34zx3FSI4HL9jQQutiaqv7MxJRBZdo8aof5SUqR147za5E/8K03/Ho/NjXTCYExchnvY5DB9ShzOedAtJgKVtD
# DATA vgpoABNfarPA2MrYA6ac2Qn8ImpIcCb8zZk2DVBkqUlTdIxnL64CVScN7pEmmzTHq9IoKEQtyGgPj4sz2hs7yGzQU3dIkWNgPpmj
# DATA fo4CTAGQllMYckPqVijSE/L7pnujmkHw+xRJLhfA6KXM2/C6rBsY5bAkx15TgYw5K0j1Fx6YQv5H332jHFC9nQ0HzHRyNNbPBG/D
# DATA jO/il5/LiEcWDp3rbUZ9AuElCsyFpaTCjTYGZjiNuKCDIguX+P0k9DBvFnqcxYW7/d3N0DTqnynIJYDDTm7SSHCB4kMgexWVQouV
# DATA +nI0OdVhwXkMikMmRJgPnw80G9C/O/NJjfFUIa5L7b1aVjSB5e5HuJiv45VVZAGKY63YgeGKmqQtqQ0rrptRZ8Xf66Osv2eJC3cB
# DATA mKvjXxYjvVSwXxUYFwXgshcAsUr0q1nq8njFTWip41stpyuFpfvDZ4McKDVHxTTy4+6tt+/Wiuv/Jhwroig7r+FsEfvfJRwwCtb2
# DATA DTplXHOXB30g9IPheIJH0PGJkF+on1lzqcdsFReH4nNoEwO7PS/9jBiu+Xh5Hw8ZJkA6l5yo+y5gQ96t25qy5Q7CvD5YY7NSxvHX
# DATA mSB7dBqLKfiw1bDh5R/ZmV0lnXGF70jhZSZo/Rte/GquPAUd/dY9ed7k6AP2g8iClvOEw+E9oK5W9FdNBvJG1QSFYtMlnB5YQvZI
# DATA trnEaXUbi0dZJvtn9DWIdOMqbIwXu8RQdXzbY6AlnrjumC6l714Yg5i5iiaEe1W94r6R3oC7G3tn+l27olX0i+GYtLKs1ULFLKq1
# DATA rM0OXqu7TWi7u5od1T7GxtucHt7BikCgAr+5yBAPbMerWAv9T4KgH6NtxII8EW2cNfdRxDBEBVi5a+c+GIKxlTkfRGxmhW3ganjj
# DATA /WTzs3CgWK5SYAhFDOxb1afVYrN8NBwnTodDI1vMwBax12N1pZ3HEpcyasqeV3BaBIYzADfe6WhyBrhqMQ2kfavuMiZ61pGAMcPS
# DATA DINhIxt49fm6ToDmKpKkLpSqCHycNpH8eJElYbSK5xo8gASTWB9uWfr7stZFGGoaBLw8HswQL5J9SQpAxuNs58Mne5+HPiPOrV7K
# DATA thINqUyojujoYjMktRHjeSRzK8ein+TPe7N58JYeY5i0kllc12969VDtjA8fQjqc9SoaugBey7laVEkio+ZF/N7+MFisciT4yyzS
# DATA 1TPVdFRfELq9NhocQRTk8Nnx3GW0+VneAEqsaM2Jk+pKMdjFizTksHj0CFxreMhaYII5aNx/8PAh5/lY5IMOwh0IMJ+jxZhRQMyW
# DATA 4ioI4lJtkO78loPYozppvipK5Wk7pIs2urNn2CPQxnHfeh1ErTS/wPmjMxUPlrxeqPdttxVAb4HI+5ZTSagfhbnH+yH80dG6Xv2W
# DATA 1gRe41+diBJVt1hzKkDBmFX68IIygNadatxS+EYXu4VJ8tYKU7gzJntfjE+tGi2qNfRhAQjtNRkL9j7fM+kKkKaZXzuPt3f29548
# DATA fnxRsoZ0MPjw1Hro7gqaP8VHzRNrQsH0E+QgCQqWfK4OB8yUo73W7+1O1MzFlPfUwuJNTDMc983YBPXKxv7WzjbpWvZEZu7Khyxy
# DATA RpYersLTs/QERUezsb/zaOt+RxuTFb/tPNne+P7G1kNwJ5c+Qd/Kcat65IJjR8tOihn8Mzh6csNAMfG7U2A4MkfRq1IeM3YK5nMW
# DATA VuqWlnuNP1n3IV1tSGvZcQxXdekxMkBPhQwabVkoVMaO2UrIYq+2n8i8xTMnjQLeaWR70jXtFt3w16mjzeXeJ4ZkEJYKYvUJ8dI1
# DATA fBoXFiIUAnQhCqNIpgZbme7lzSSl1vIU/jZCKVznHHqj22uJStCXkp6D2O9XnrNhQZe23iP8vmII94cb97/35DGCtZaFpFP2pkBY
# DATA j6sAJgAcCZY6Re7A8wydr8S3gSU6qhqYdU/1NbvgjuDcDixOj+c2UnbzD3MxiFzZNquLSdBgnZ96AyVpORuoO+sdg12gWaR/4AKq
# DATA rxLpp0Qj8QZ0CraDRoVQZxS5b1uXwChGgUqBL/W2o1hDuOOKcErKITLcay0fYsfp6kBe1EN1hJ4QnLJ2kGu5FtUOcOnl6gEumGXV
# DATA NQR0YlMpydidZU+Bc0mmMAZ/G8rCBYcjWjqLpC4xG9ajBRA1IE83krvuaUg+UWyxSh6emGVSF5MvV6kaNiH4g6fCs7ENMc0FhVfO
# DATA wK1m4Bx2wUXqyXzyxUCJkJNRv56MB6cMrVhnFiWRO/Q6xEjbik2yUNB1CuwWTTtinmARFkW5P3gOcyq+cV9WupXSHKM+7PO9/c1H
# DATA QgbU28NpQm2WmkAvAxcgnCLh1uBF03M1GO2/tuZG9hStpFDjxLe0CViJlnRpsNFaGyLaTNY1HW2W0rN6IHxJYtaMUDJNiZu4ZcLP
# DATA ae83k9c5SheZ7zuk+ZPeZ+Qs4/DQ9PT0lELYYBMqshXfqVBAvbhcHDMzRG9+cV+ov/kIsbzE6XxAbJC7HVJljPo8bUqeGpyqv+HA
# DATA OVMIZfbewAx6tepF4bOd0uGGB/jHhYzBMrsJebN24/WQD28kt5bNoPlCWtu1v56zchKGkJw7o8BOJBMdDcfD/LiInjl6UL5BCI/Z
# DATA wSFsfl/6wp0jszw9C4o4zoFYIkYZRI6wKhQlaDqqfXQpKvJt2v08msxJ2ECvdEdQTaJqiIQUc/JLKlfXU+PrH6t1oAVpDU/FG5yh
# DATA ksaNao+rqNOsZ5HIZ7oRuYxGRi/yItft/gsSdOZ5NKXOsq1E1fxQnZAx+soV7lmpkuTioflPv7iyBZArqBccx9cXu4mcuXSMqRYT
# DATA rLqgT0YSt+TkzcnkFcx22FlPSEUcztCKRUWzuOwuBtvW2PhyF8Qk9/ASHZOmKwr0cWQ/X8KHVWjXE/ODFiEi8kdnCxavgkCPxQov
# DATA EbTIlW8RXNy0Go278gDvLJWU6KmpHreu8zI3jv3dje29jfv7NlpJQ5THDOL2UoNSaeHtyb06cEWk+qzCN9yNuXIZYTTyqWA7VkS0
# DATA nGUp1xu8mCpRFiMkxT4I8rc7i86A7HTxhHOjK3nNdelUUY8su4j0FjPUYbVeS4ZiO9FzzZ2gTYfv1fm3Xf5MGyYhUxWUN/4kmF0h
# DATA Pp3BNVR339wn7Xm3aXlGuFnsvOMbnJmW7sBStT/NqyvqUvpPQXRWygSRMl2S3B2OGHAJFQHX1TdzbyQbo2AtJE5CDzwbPsNgMPdo
# DATA uZ+uuEbxcFxUS1a+6S9527dn7NnAkeP08sKsUyIunoioHcTciHik8jYU7+MV+mnFRreVeuIfAF+Ujh8TuG94o+QPvF1dPHa7LSPX
# DATA a+yqbTQi46J8GxFGRU991L1CcTQw1VP7pk53416ik4IC1cPzUEKL6tEjg2PGeZfbbcnEiyUq0fBcZiiRAUgSiB2sxlXYNnN/5/ub
# DATA u59DSPlHD7fu76dZGd0yw11+vMJhhSsZLg7ZOgtIljntpk+Ya4k/XkotSwf8bfJGLnDNMBw3iXMxF6uEPhvhTctTCeooMCtLlB5R
# DATA 1kbY0qz+zAqFH2msw/n1W9I94OuatBD6S8GXvnO+g7DSSLPP2N61+p0kfTYYD2a4JdWH+px4eh/jqdg0ApvxXVwijFzoW7K6JM+H
# DATA 3RFFW+vT6rjh8MPiODTjkhGP+rpMnLPROVwm1Fl38A3FejlqGh1jcfnwLjJ/GAbBkAHgchUL3DoazjDIZAwpk7hELD8Y2PmxaHGW
# DATA Y29R/C8tuqIE2IBrY9h0ufd14CDjhW5Rc1VDt2LhI68Jgx0CGL9PNkEnsuQaudvq3CVZxYEG2jxnwUF6EvMbBEaxfsuQxZKqYiFh
# DATA 1XrkGJqLOuaMHZV6+legjDO9rYdAe9nrjiAWLlwlDqDMxxBA2Qaz5zFfXhfOT+sMfKbq2hZXCiaDlZRZWKEI0WVmAG8WOdhtTOdA
# DATA x0YyKhgQOH5eBPYR44hYQ94cO/AZDj8znEuyDM7Yyvgc4gblY3W00pkimpMTjA/BmHMNDiAuatIEWYrqAdHjoHDkqgxtggR4EVd4
# DATA 3QmrFjOPyAuAumZu3NGAAIM6UlkfBXBAm3sGpM6umeOw4xjc7NmwqpyIizlfxmzpqqprG/4daK/VrMQU104IOk23jXPh2uC3LxmY
# DATA QmVShSRM0fOJpeRVvlXsGRXYhghvEXosRDnnJrIi7NV+qySLFLn/6wCo5wNW/1QxVplO6e/8y4qY5Cj1rkAyCGEjoBjm7hUN55Lk
# DATA wvTODZhxaYIoJJ63JZkQRfhZ+8KP9ZAb6sobqNomupTaMcIHYteMyCjiKtRisbl650lbF9m/JGXRFMFbUA6fOw0Uhb4dtF2Xtnq1
# DATA r0ykX4nwUPc/N2+c8L/CDpRuldg9H54xipMzGVeZ6hLQKELungx75EY87KsPh0fDwQxNOeIno0np7teWbxKL3QmSKTwR1bVaIR/P
# DATA rCIzH4y0Xr9Wkd979Ib4P6dibNAQazxSgjczLLMlWCZ+pd84N3fdoyi01qXhtST4pIOxpdsRGFs2tv+LAUgQPq5PYP+PcNhSLwBf
# DATA hvXdhFhJFKYEcT+7LCrlvDtTdx4MAId+30wCvAxmZVTQQOoXdkDCG+Enpie+56uF4Lpzxx0AQ3hY3LpzHv0NiQLEgIWK8FJa8WeD
# DATA xuzZaHJYS2+kWXZRB+S/1qh7ctjvYrGmnwGurnO50BBiulofQ2U8YMVY6M5T4i7lRLg2zTa2sa5NLdvGA6M55rGpYQU9MlgE9Omo
# DATA 45ZvjIui1tlhS/pmOKTUcfsxM1Tg+1NFeRf1/XEMFUaPcy3iI1I1+Fxqwy/r6NhxLJjiUZAFUspXTBf7qZAjo9wHSWDKN6GoOBbx
# DATA vCsSz4o2nyN9RcZk5S49U1Ls0liKmMY7vKxRwbpRLXZsa4X3syg0e/h1sR9CpHjlm9XHm9ubuxvCoPyNXq6uev+wdn7RIyqVeZEV
# DATA XFTEjchGNcR0RQ8KXRmG6VwqviKtevUB36PCm2bmXCrLysU9pMogfYwnQefx5vYDF13X2jsKpOTLqHZC00Zkw+L4KnpNcE2Vxmn3
# DATA d4QUssGaBKFim3zMVZHmxfMcccZrCmuTIfBt/Qz8aalFPbDXsoYzPep3vHWJ+vLzxZkaX+6nYyOWZBP+Irmv5WrpMfvXB6/HTntL
# DATA 5U0br1WVhfGmsZbIutcH473vHPpyvkbfv6bawFUZeNPoXD28SStwXMY6HS5nhyyVCgg9HbA21BAqEfa5m39UyYszdJV6hn83NmbP
# DATA FjDZj/FNTcBKt9ItYuDJ4WLcV2w8UeSvO0qAyGp2kSNhnCzmCc4baL4gAwP0OW+YRMhQMyCad7rcWC1dXZXIbKC5bD02ioSiL0ja
# DATA LC0jkFjUJHTVzBg1a+l3NHurM3L7rNYfloCAvfRowkiYmKuNU94azNEVPuNtU7mDmjyvik2k+TBCsPF3+A98meOGyaLpxeF1Azoe
# DATA nH86wKFSAJ0t8DPueOC2gy+d7JvWIUC9ibEXv4wWQ/VvVpKXWuZ42BRPa+dVjeVPFqozeSJ2JxLF6FTWzd43WwF64e3TYJ4ckdOd
# DATA gLozW/XCSeA3UWVqaOdfPs92zqrNlz85/H3XTmE/WYzV3QxmErYMVL3IFVUtmBPHZhKdE208wR/WeCG3QNmsTGdDdSQENDM1XQWb
# DATA OQtYx9oyQ1cEOSTowHmKJZip4N9w6Q/7o+RiuOe2AIkgn6vr/Czo0Loi+ea4mvQ2oIyzKV1EggBzUtsrcTurUwWkDYCLK+ITdTqo
# DATA 6up0YDU6HfZTgK4p+XZeQ56jJuwPfn//A+6E+0hrKRvTszfdxpr63907d/Bf9T/n31vr67fv3H5HP6Pn6+vvvPP2HyRr38YELACl
# DATA QjX/B/99/s/PGHd+ndRc15vr9esoslxvHpxfH/avN6+jgDhXdEYduev165hbQz1++bevfvLqL17+8tWfvfzFy1+9+rNXP331k5df
# DATA Ji9/mbz8nfrrt6/+VD1TT15+DX+9/Orlb9XHQnCCKv5P9fpfXv6jKvyTgq/qifr3L1QLv3n116rIy1/DK9WoKqqq/BW0pv7vV+rp
# DATA r1/9THXjp+rfv1EfUo2q+G9f/ZV6+fOXv2yo5lEVdr15fl1nflGdeO9af4KAE5iq4/2nT8fvwR/JSElqradPrw/G6j/vv3c86Pbf
# DATA f+9kMO9iXqV8MIeXqIXD9/gGDj88fj4cnAIAk/pTa+Lg8emwPz9u9ZV02hus4o+6tjms5kpoHLTWbV3H8/l0FfjEc/j0PtWyugfZ
# DATA 1obzs9XHk9Gwd+Y1wMLcaj7rJU/TfDA6epreS2jK/Yfzs9HAezY8eeY8Qae85r3/j713XXLkuM5FX6UcssRuEcAAhXv3zHAPbxK3
# DATA SYrmUGI4RP4oAIVGaQAUWAV0DzSeCEqyrbNDjqMdPhFHcRxxtmP/OP8pWdzmpiQqwn6B7lfwk5z1rZWZlVW4NLqnu+eWEskGClVZ
# DATA eVmZ68uVmd/nxb2fUPOrn6bk/HBzL0jDMuXFugT6l7LAtezqau1YRlDI/z3vOEoXjJ7nYS+OH3gsskNo+WiEuc2IHNIoHg9Sdqnz
# DATA ESHsgNyrl04AwGVSAp1sD3F1uk7ubeKFQYqFkHkM51rx7s8XgyU/GyeDaAqCJ8VZS8AQ0HwC6knONZv63Q8QMwdMGmKfive33l8v
# DATA onDuHcdjgpC3b8lNt3lnUBKOUYyoLyWj7A7x/VaQkr2kt3C9kh4f4TfGprh3QsnfoouvPpyM+a12StxK6SgM5+vSQxNU+ml6wcd4
# DATA RVE/Jk0Bsv6VW36COzBBCJO7t2/JjfSBewK6CUQK2UQ4mITH7aGCU6fOMqYkOU8Popmdm2/BDeKm+/QDWkfZwe1bgfQ2vNV6vocJ
# DATA Sq442SIiksm3CqUxDY4J60RBeRz0pFreA/6iy9FRoIwPb9iQ3g+OwwT9mNOy7krJfqIwNffdnwXowJ66XrwdJmju/RD2eBInD7ht
# DATA +NZblB9VqSiwQMwBHtX1c1sJSmVVMcOqEp6Qkal296NRQE04A7Y2R+fIxOkzYb5phZKv3b09o9tCD89S91h6o+CYPsTHiBJDr3DE
# DATA HQAClPwzWoPhKiw1rnj0LE2/eeMdIXrqbXN0sWW8QNPhYR3w0l2X3jq7e3sQHWf5lqEhLVpGbzGfFzpMvileJ7CqX9MLaf4MZl9V
# DATA 0YVUsBAZTwfUq3Pp7dJotyivsHOp7TXVri5Ipft3f5B4s4gytphRJdHQMlxQpcTxGNXto7rfCMb9BS98DscxzyLCQHaSezzae4Mk
# DATA OMGIgx2EqGFqL2Mc3iAOpSkH4Ry8iDQTIQy8QN+ijGOFmSlymDKpHxPUjxBMl1q/iP2Z8t6Cwd29PaQpASxxlu9RZF12VSB6LLMN
# DATA pJspXlF6dONd3fa5rGTyaXjmHo/s3wkms0Pg/uOgv0SGvH//N+9C+ZdW07m+hUEJ/Un5cnL62Wudt3fe/jxvL2Z5CSd/xT7+ci7+
# DATA fA//HDn4K/bvO7n3i3n3G3HuYpF28Y1Df3Z6EA/45/tOGunjNNQe9J52mxIWpDeyd9f+0y4ycE2QFTMeqqOWVHYyKw7PqCZSVdCP
# DATA Ena+HAgsVARXD0Ma7YJTDsuNwyBh0YAJOW2yrHGJHTAVIpqEA6+3iMZzlADjYypFppz+MMUjjLZ0/nQJ8IbMo/c1HkiLgEDgQDwd
# DATA LyveO3ON4fpQJ4fHR8WR2+KIdbY8rqFAMICH4TAlZxGNUmZYgL6epsyY5N0PwwfeZ2Qr2BamFylG4XjGMS9k0guGQ7QSAEkwDOdL
# DATA U8K/iRdJ5qNV0QjppF6ymBqo2cO2qjCpeG8pSSNUKcqxmAGtAGdqK4SNp4xh6AaINcQASTQ8pLgnGC/nUZ/RDZUtTObYK3BERQiw
# DATA j0NvokNa/VHYf8ChU14i4vBpLjP/+fn/k6qyIlrM+4vSfjyjdBhPWm1W8d5A+3u8vs/cGlSwJUqu0sITyOoxXhFOqKWGOlGO3FJf
# DATA DyIai8ZhiXEg9FIAlKVup1nOqU/MubHpGbrD1IjHRxCUYc3uvhmfTAXmoSJlD1ufLAZ74wpZEzuVW1KAcMoq9XKMcP1QDH0Up9K0
# DATA 2L2YMMR/EIazrFMH/T6w/zhGZ+j3+foREorAxQiKJ65M8h5IJ61478d834JbjW4PE24y1KXpUUh0hgyPQj1IkPm8h9EmmksRKGm7
# DATA u1CNLci42cxVb9W9MnxIYBFFPKHETFUMefKSa8h3KMdmA1QKGhHs+xvIAOPhIAu1UBLpE6yDAFmseK9j8JE9DGiSBH4xpLFFmSu9
# DATA ByfF+DcxKYX2Lz3N2c3Z7DTD2REm3xjYvwzWvwKonwdNhPe/+6gXPyT48lMI5fTYSst05TEeekSIJx6Py72Q5sJRnBykE0p69Bjp
# DATA PpoECVnDQfUQKyVHCUI/B8dBslcuz4JZmOwf9uMxPSKXCJftH2L8Oqi1Zw9v1Sqtpie/IK39Q+xnpyH/pHySBLODHlnggzKVbfA4
# DATA eCTJRFPqINH8ECoC5QU2qRLWC8vxcEgFOqj4fjh5HByMkM4jvmcA1RHuJGUy/v6DKfXdA3/28LEYSSmazhbzkuwDK+EJ+JpHnEX1
# DATA Ln1nRf4+GkQpueEl/cyvHo7Dh4fkLY6mZd46eNAPIW59+BPqndFwWVb9S1+m+SmBFvjVg0Zj9vBwJuDggGqCxkyvVqnh76G0wEFt
# DATA 9tBLaUoz8Kz6W6loDB7Teb6mqbz6smrNJBhEi1T9LF9KlANpj/KJ5KnVrB7SVCqldGYxq3QfFqrxABMYVScV08V07WRXHlnZpGFq
# DATA msrOqxVzUEn9mBEqdo2n4eAOFq8/fbRSUC6+nYCYmErigFoGXmXwKJ4FfZoNHlSaTV0aNQck4xgSQEjLhAcjeCD1aP4iG0XhmphI
# DATA 4aI2mOK9iwl1i2X+6iPq2rCYg3qhUfkusn35WdsyNc1jyQeN13s/5ikSu3HqlZ/uWxfRlPGn+ys2zDPpg1q1+u2c0bXI6DZYF16/
# DATA v3s/zkwXlltpW4arja2uC1HIf8m6KPlX2fWpax6qrPJnMeLy6iBC3a6cjhL6clB9nEuOsPqnj3Tmqo9NhVi1UOtUKW0ytuin4QEj
# DATA J3JTj3l+ZPr3URINDo9oGKrUuWS5blKtyt0VLpJ5ZtNgwMm0kUqx/9upNijVIfQdqP0fbW0jXbpaxW/qVKUCKV/hEXnxR3bC7WrV
# DATA PFL1Kg165PGoVhr5pVG9NFNDeHkez+jxUU1GP3kd5leAyZJQCfrQ8HeT2Z5faeDVpValeXxSalbwZZ9G9GpD5VTVyf7hmJAQmQTC
# DATA rsiA/EpDAmt4lMqVar1Jjx5OgoeqDLVWf3SoMtWLqX9OqKB1zrS/W+ZqMpyW6pQ1nyseWat1zska5cVvojrz7+Y31+XN9BJP1Tql
# DATA WC8mmH+Se8ZjVLAuWqvdHz2OJkel9PjIWA1rrh1a/VUZSLCYx49lTlzi/Qri0VVXgTBdza+SIZcwYdrDk17Za2FMNxkRJ2WndK6t
# DATA Fh0Xh8vJ989PwnDKllyrNAumXKs2zbBiqm2d5T6ucPRC6rItddmQuvRX61LXml8lg1jrh2gukS8QjwuMHvAf6Xi+cq389zGHQ86t
# DATA hWI/3fR2LxDPpaL6dwCBPy1CjwODVA4L3fJxBdGgR6Bp4BuH0cNwcPjTMsdgqNyH6JTlGlr5ENoeVNOo6A1DtBkWUE5OWVzQI6SC
# DATA Jx9XCNLEenAsizphC22XH/XoP2bvG8bexWSaHtSGiUf/bhrfuINy+l6FkAO9hsvKQ6yGNVmTNprUEeTuYXS0SEIDJLOr/YCjoVY6
# DATA lY6fZP0Tpap0+LVqKnG+LXQKz9ekj1YU4C9UTbOamTXfvd6m1cM8IOWzsHNnsiuVhu+V4a9p55Jf5NFgmL+Lqg4t92iHtkzCGc0K
# DATA 9+olsnNqlL1qiVqWho0sR48r/SAZPLI8i+V1Wuzqi1aYLpIhDoufgy+2w1F5rzc7wOy/3B9F48FqMfmWCsLnpcpkQZPSRzZA4CuU
# DATA EH63jacrdXiC7f02Guiu7VPr4XOTBtkG/Vunf1uAVoV2YvvMNQDH7PLdZQNQNw4GiRRGQynzwXQ+kjrZ86f7ni7LppbwV1Hb44qJ
# DATA mxZtnYYBKhYGCXOLp9CAVKBx/HCt8Pr4gBQRq7ScXLuDvs1XPdv5tau4TuWJ5rvYKFWmGnH08JLrJSyf87iC2IJBe/512iXexIs5
# DATA qxBR+5aKwLcL9EB/bQ/ktGRT4aPcYCVwzx7nPWVzW2xAlYz9R2PdjNLqC3UZjk5GfCwTo9UBTcp4FNU5OqCizJemjOwJK7L9PYex
# DATA K02NmlX382VY0bHINUi7YZeueoi7yryAo96SxTHH0aMd4EZhjkIjB82bon74yK6S4nxMd0fdPcTvVqRRaHp5ZIEok/XqDm5CnvUC
# DATA TDdoPriDkeRswzPffHwDplvtELZPyY/XXnU3gJbPpTezHLP6KSXnPj16VIgbUAcJjorREYG2W2zTNJAvk8gkbzOd1uqkckPX7AUF
# DATA bKt70opvLeCC4hAugEAl6cmkEI8c1Kx5Vq3BI6V0hayii8GbQZCOwnwF/3gUDQbh9NNcB/oLESIMpvPH1N0emTjYQ4bu9twI84Ps
# DATA fY1zur5dlZ1NHbsQdgumyxOEoR9jbURaeRhMovHy4A2CWDH55dInr7wb9fQe+vfiafzJK6UJ/eF0832e6nJAfjgap1Y1+bvbo4ql
# DATA PCpEpYpBqwJe1+/0crNb7sJqEnVedz3Me0fOsa8mPlmKddvdrwOdOwDAosl3slxavc+ygSb8q7ohF9bgmcpu8UkasbNodWEmusEc
# DATA KrNoPC4n8cn5KFth6nk4M62uh9FG9hMGcdP/G2qAniOEx+kVe8Fj/kk3HA2R42CWEipRH+wJtG2B7Jjno9J8INMyrosD5CbnR3cy
# DATA xvk2rPW4QjkIH/FILgP4Qe1Wuca+0YoRWaBBMEO8mM8Wcz7ZUKwsmVPxbv8ylm3WoFkccwvmcfJIu911WFYsWg90xqAf/5dJOIiC
# DATA PQuitWhY23+0MehgRxrqLYy9KqqQ7y0Kk6x6JzYWOY2B6a5Uk20zPD/dOP8sdMo6Zq52Vebnkybo0uSxmudGFwJjGqxuzo/98vVT
# DATA yDoWG/IzxB2rZQUwbJ6W+0MdY2xaKEU/eNeeS9nm6Rfgs4axq3bRqLNdcB2WNMrdmB8Oy0johb16N2uc3ITClzCdmmrm3cPupd+5
# DATA uDyIrJn/8EBOpmTKPeMlzbSchINFPxyUJzE3i3yl3rFuTYwT/27puwey6YM+BEP0m2AaTbKQUebnD3lRJFrzi86GnPLRfVG6YUkv
# DATA RhUDHoKPuTUV/LBCvrJSZ40KjALU3LBH89MHZrZRvOnx49yKod61hR2C9Md7OBlPee0T+/IObt06OTmpnNQrcXJ0y69Wq7fUBi9s
# DATA IHo9fogbq17VazXoH172hcV7sgGQvvNFTway7HvCz9V8fB6SC+I9U/VqfdDoYuPj3dtMe8K7hd6rtbxad1T3jzvf9xvHteqI/tv5
# DATA fq3109zDQ39YH9blYWQxvyqakocMn7yQHZrI02SeSxCP1f42vjHbjEWG21viF943l+2uU5ufzFV70fkg29Fj9gCEA14LX5oNeFaV
# DATA dKteo9H06t2G5zer43rV92qderlebXu1Rj1fMYPWoBdWV2u1XffqnfqPau3W2Pdr5W7T82v0eLVzTH/fRdLNqp9PKhwOa1zHPF14
# DATA wOX/VqPZrDbD7GLZNH195aVItVM7bvi1SbXs1xp4Zbnb5cyojHg1sYpLvsH3q57fqB3X/Pq4Vqt5zc6P/G7np+816l2vXiPz8Tvj
# DATA WrVdbrR/5Lc6+eJ1+t0wCFaSbDepVrqjml+dlFtV+ucYHxt0ud7ojGo1utxs0j/H9LGQ816rV20M1+W8sdFS1fZFMtQDnFB8pCLB
# DATA B8rCD3l+f6A6y6Ge2h58q9Vs9eq4YKJP9Aj/79AAmtUr/sG3wlrYDNuHKsZ28K1mt9VuNw8FYRx8qzfsd/p4gsPO9POgVfcHh7K8
# DATA f/DJK/fDozj0fvgOTRc+CkaEPUv3ePtYSkNhOQ2TCM/qIW2n2zE8VbDbkiBTNqQfCJr0/HzQuSNAwNxuvJGa33wvpD4dBSVJurA0
# DATA d1gMhAGcldqVxvFJqS2BME5Y7ZTbZXq/Nb5FM9V8isVAuQ3zVMOsPqBj6Hk/kbtrlkOVAjn5BviffoSdRI8usDyQrQVIBLAAiyRo
# DATA Vb0YuPEQoi1uxMhHBaobwWyutKWVop0H7lRkb8XGGDZcJ1J5vNrXf4Ku/skr2L1Hg0TUn/NO8ilvgPT+EsRl3p27Zgtk5bNFmCzv
# DATA 876AONlL9617zc33kiRYVoZJPNlb/9y98ZgetZ5Ve/n+KlyC5FE/gx5ewXZAyi3PLb1XvU9eObAzOAknOOUtAmfvBbM9TtSokjNx
# DATA 8oNwWfKGwXgM4973HoE4gP4rCQghP+8puy+ZgPb1O1TVe1amXgXX2f6h0S9mHRd66WI89l7z9iQXlVGQ4mX7dEldoaTkyoGVgQMP
# DATA Rz+F04Bp/Q+9xzjy3B9RrtQbLpIiHn9sl5oP50uxlSjtI/14Ko/rHw5VXeTKn24of0nyDSuZHkXDpRbIMtWCLTZryjLEIfHVTAbL
# DATA PUye901ThKDC/cu9T175lkR+P3mFkgZpUTiGGGwFd6vTGXQjvh0WkhzFJxvTFDB64TSni8leNNjPSvP+YtILkz1O8xPQC9KvFV2b
# DATA uUcHahPpntDCIXHhxaA3ffIKvt6i7hxND/UxFznj8kqW+0WC7P/ww3crsuPyB3w8hL6DBc57HVx8P0Y6n5a8R0j4MRpDHg3sjiRP
# DATA vzUOmXfjk1cCroaggt1/4L5Jxvim84veRDnGpf446j+gPoWtpx9FkzBezPf29tHHkakkPCZQkWWK0oHCPOFXVRWSFaxv6FbAbAIv
# DATA t+spnmJD895wioKjbfAAE+pNQBjy1jFl+l3F2UJppIveJKKGLHnhMTfbXXqMP1bAPkN/35SNWXuqqTkhmo7TVOhH0AmJ5su9fUp/
# DATA ihseq6z+JbL3YzlwERyHn1ImK/TgW0F/tKc2f/KLxgSa00BI7Xh0oQzhK/Lz40/VG/9CRsAo5b97fAO9UT/34091K1H9Y3c8GED3
# DATA JX25vmTOTL6/Ql5lvBiEqcpGNiDSr/Q+s0lufk+T6KOFra1vyNp97rR7S/CCmmfyxo93vkaGeV+KQwOMfMZ5o8eHOqt72eNr2obt
# DATA Be/TxbmKqtKfd6gOKoDcRaCaprZ7x8gFVIrveGtvP/B+XKnw50Fp3R2moQgBpygm54OHV6swkulcFWF0y54x1Wr2oS9mA72ZPLeB
# DATA X9X762rb+/o97ofyjKTFW9pTtZ0dZ0IJUByHFe7hj+XfvHmbBa+8jccPMwPnW1LdbPSTqRTz8OYmlIepDU0qaEQksoIBPnll3U4+
# DATA O1v8u2SMP0oGuBkk+cwe5Hc9Esu3dSbKJ29sG1UQJGPjtfDLtmwfqLx8AirQCWEPsTaThU2Ws6E+dQaU9eivhO+mRzQZBPTxGMZ7
# DATA 5r10sWBlurdssKtDc6BivWXBbDK7Ubaj6wdw1Xho/qZGcrmBvD7NrRiM8S36e3G4l675jnCimurnSmYmZE75NalF72//lnINg6Dx
# DATA a7JHf+J345MweYMqb89UMXWElEnc9CtzTxNKQsHZrnFigu6rHnpWh0Cl5o2OLtimweSNIAGi6/agmc9NZolcln3vO9/x9nTW7tzR
# DATA OUGmOCFjAqbe7txRRYH94hZZ1qM3/wVnQbobf9yXsrz6qjSUAjtYOdTVz18yuINv+3JHlqzUB0bHauaRFOORtCFuMInIb/vqnoL7
# DATA kLTYSjmHYcqOg1pet+iazsj9CH3RMgoUx7Tj1g6ce4hehDwqM6VK1ons5y0ONyrEsbd/5y5jxk9eedscCkM3eXUPsO+TV6TrUfm/
# DATA K995DsjdfR6/jW11e/7+qyjwv/+u8gn9b/qmniXH8ZxDrV4w92o0Y3lVEuDDZpQAPbT+PQSebuVvzd5V43f9x2+sB3WGdniuP5HO
# DATA LTPA7ECmO5jtDmafdzDbHch+oQ9ke7ntxuoc9DN9UNtEzvjn3AnAsXV8+/6MWffg2aIBZE306e3sdt5WzOfknq3z3M/LqcbziFvs
# DATA QCnnXyLOd2/TSFvshnqRDNkwKxUdWe+yVvDkQjDmb/mD6sXFK+nS/RiVK29aTvs6GyqOffcHK2tfDFMJDxQO/lvP8BcuB1fA7C43
# DATA 7QG1O/hgqL2Ah5L5EpuKzfMz4Q1IRwGfiNUW5akNFzQt5OPIix75NQ9RXQ9zEErzM84H71KK4qTi/WAWTvmc75DP7tND6jA/G6tH
# DATA aY1gdWSTnmxDYMEn3E1vhlYDJTRVvAE7Mu94hRi35hHg88ScbUILBLKPcC7N0PD8FY45w+BwupuVIbwPFibc601xmdmP5B0R/bSY
# DATA ATakFQ9Yin9MGVLFQwR5qMcMgNRUtyG4HDMFwHCREIpYrLIhvJiHbU0KDr059HYeestbmOPXcfw6F4VtGwHidfHu3McWNosOAq9B
# DATA bBPEeYaB5+lxvG1zl9jd59l0dTkkx+sfjD+wKKK25Ohr3NgYhATHckxAV7KKAu5N9m9LTFR3wCmvR6GRJDXznBmusiscFePtH5Um
# DATA byLSXNhUfN4QhYuTgPcbNdVmknDGu48qMrLf4jwWsipRCGMO+LZDRvVTJp/mgslmvdK6wmxKZIR+1lEavnBbAq0qU/oekynz0O2Y
# DATA B/wscz7efLd24Fdv34oVKize01T3NLfcU6uqm+hDdtctyVZWFIXVdW2qVTB6MOsGc5vyiGADP8FAIpnQe3lPsCqnWg2F99KmmV2S
# DATA kSc65hfNyE/PpQZuSRKYP6naknVaO5Xskt6hZq7ctQBngAmZNQDY1FQMGqXbL6hUIH4xgPI9coY0Pgto1FFrq//Dx4ZT7vkMFI2j
# DATA jRLBkRXv3mDg8ZlYBQtS7T4zDOm9izUUxeqJiYDxtAvQr0ugl0GpAHEacfBG7MKgt80W4zH/uMAyLDn1KNHg/4dpKMw7QmIjvD9R
# DATA L6IqFqp6TSKlbR4LtilngWAJgAVDaYxEmNdEKaaFVKSpDH6a5Yrx+hgE+tYoBx/YC5kvkyuNB3hpEm6NFx812w7QAWcHnM8DzgWA
# DATA 5JCzQ87b4fAzwFj5Eb2NO0cqnHnBQPWGDDYXOBvhXAzPGzMiPgjn1KDTI6G2y1MvirZYPITfihUFZMaUKHyIRZBciM9iu6K0gtqy
# DATA eHtUZ/45TeSsOzvluC4hM0NSCQSDfUrgWwwku0yGHQ+H2P4Fmj4eC1JvFJ/Qzx61kLhLruuKp8AFKC0pd8fwuxhn4iEPDFznFn2l
# DATA xKy4OHmnNw84mnkvgbsaG09nSmQX7V0OygV9wjgg0jyhESsrGTxvmacMsiGaJVODccrbxYB0UMQjwmKpHtUG1HgjGs24lbiYcsqH
# DATA UpgyqTjCiASdjmTuJCBGx8viCaHGuWIXDIAKHniaKWRLOd8MljwSby8o2lBClWhjXcb7Kv44DEMq1iAaMrUfze4A1EBwiD2M2IdA
# DATA ZjWXLRiso0y/oCviF4aA3kcs5+OxTiESZGTF2rQIDJIp6oIYRNdbLMWol3PYMzaJbinkh2G6poACK3ImvEqoakydUCrHLU/ACg8j
# DATA G6MLstdJwnUgFk1a0jgSSnHBIMLZO3F0glMVmSRZ74fgfxlQJRIuZOyH4gPnLQhM8BMPJOKqQ8osdgbrnsg7BU/qqbSmOh1GyYQX
# DATA R9bNbblQH1HdyHwcWr8zHCMlmGTY1qkHGfScLX6nEr+W+6k+2BwJCqjpeZAKFubRyXtPk3vS6MpiDwylleS3iSFT53nA8BhTAwK+
# DATA 1NLBYh5h2AgS5umaKOZJZj+VAQX6UhI2JoSA62pKsbG0fzWNT8Q+0Uuoi2CMBGGrLvCbMac/x75K1Lb0RSrQDKEEHhrZtwkuseIK
# DATA 6PzUytjSEI2NSFfC04WEmpuqjzASVZiUkJocB6SxIyNYYZDNDcM8RZgui2yyZj5h08paOF8w8wuI9h8/LhkNnfkRRH6Tpa2g8/+d
# DATA /eL096ffnP6v0y+VRs6Xp3+i/39x9mvv9F+haUM/fE7//npVOud/0A9f0U1f4X4Wv/nT2a9Ov/Toy2+NiM7XlKhc5q8Q2vn52a9K
# DATA 3tnf0XP0DG6Des439KY/sIzPP9APoqnzh9Ovzn6pM/NnuuX3ItQDsR2npfMczGYwKOP4Eg04Pfozz5FmH4UxpZNEfQ3BKt5bD2dj
# DATA 8c9jHhFDGRvSUTSj0WJsRSP04IhVxFmYxQyyuVA8Hiv/RC/VNL9bRXWwnKjSUz3FSevk5zd6BLlpYZ11LXN98jqZ6ZhbAemyy8UH
# DATA xsI3be5+V76zR79ihR32a8qtx2pzK5ypE9jZsdmuXmIHa+8ho080TikLMTL4Re0hIJOGYQ6YjsifcD0y3X46x0y1sFtZS3MiCXMo
# DATA JZqv6Oucb36bA5pretbTktk5vxhOZ8chgetAAlpw55IA4CUJbt6Y878W37+T67+o578Zxy/muVoPmQbPs9e7rkOMx6oBluLJv3pN
# DATA eVeFPOh1k5laSVSNR3WW4KVK+CaUqklV3ZQ8RYHtJaPlfDThVOSACVfQrhI8qsmyhUgaiMcsL7PASi1Y0ueo7bmKz8oxuWFwHMMr
# DATA KK0ZnWO8QMRN2J3SgxoxqHN1hxleEMUixH4AI06C6dwOi/XjmdPYcRo7TmPnOjV2dvUqO01zdkXJNwz5L4P4rwLwO7Udp7bj1Hac
# DATA 2o5T23FqO05tx6ntOLUdp7bj1Hac2o5T23FqO05tx6ntOLUdp7bj1Hac2o5T23FqO05tx6ntOLUdp7bj1Hac2s6zpLbjN4PLqu20
# DATA h81h/zlS21lde95Jc4drV9UedmV6/K5WK8eQ1mwUar3R6uR1c8KwM1TCRjjcSNnrc6L1FtOA9DlVX5Jhqoxao5UX8alTha+RRmo3
# DATA vIZf9aBuU2t2x7VO1fNbBdWeVq3Z7PRWlXIada9R6/6o1m2MGp1j329Oau2aV/1RrVofNdrH9Vo+C31/0Oj11hSi2almhaj5XVOI
# DATA ej4Bv+sPmquKPVSxXqPtj1QtWuo55oEV9ZzWJdRz2GIt9Rwy/px6TrPRCS6jntMchMNapp7T8lu19sCo5/Q7veGgm6nntFrNWuf6
# DATA 1XOUjZfZjI1fqIuCjna3uZvWBarq7EdK3eOTUoeRVG6NqdkfHe6stFN8mwpw26EtgRjqLhwtuBq5HTvFVbkdNdHsGLCKNj7knRyj
# DATA YBCfHFQ9RDeqnm7JnEAP9+vVV+iwu4HmbVk/ydV64abcWpm484IYzuGG/QCr3kqpJK2L1Mq67ZaU1VCjXJvuKJllNEz+zg+lqjFj
# DATA s4pPrrXPwYi5yrMbUxVGT16AQpzKjlPZcSo7TmXHqew4lR2nsuNUdpzKjlPZcSo7TmXn5VLZiYaC37DuAYt/ZH8T27mjPKZyXPJb
# DATA iW1x//CxJdPzSOoNlXGHk8GpI5PMq/QE5Hc+eeXV1Xcooz7UDkW9ZPXG7BZ1QIPuYpx7qESC3scxLun5DOXHSz6do99azFLF+xt1
# DATA Bt46lMYHz9DWZFAmC2V9A/3w2jaPf0VVYTCzKSovTlXmD+dZmWl0/OSVd62Td6YYNFyqEshEt3DOxx1Bd0fQdz6Cnj8Q5s6iu7Po
# DATA q6cGN/JtPgtn1As2nustNjkNR/6YgBbGnGZsKYr4NhqEQZqTbuET0WC2hHIRe5qUhjM5J6yZVHgrXeG07K5n0LkIzM8IX87kfIoS
# DATA lF6FEOpM+Ph6TLuI/K05DKp2Wa3y1yvsChPkT4oNXhGH6x8zPnNzhbfbgv4z5HRM9qLUqurNLO8GEDM1unzOc7xbd5jh035qhaEd
# DATA iBKHOzGgyX1M7rqJ0F0NqZzW99TnzXfL8XpmueNPm+/kMVfRzPbDzffJuM3l509bSOXloKmmcxccarO5w8Vs4XLPWQLi5zata/YL
# DATA ovU81Ol5gHzSdV6sswLZJof1zSggqJotL1lwbfznb/67KUcx41b9z5iiFGPOOJhl/KtqKZH3pCULUCQAo8VMxTAFEzxzUYOtNCIr
# DATA ZFGmYDYjm2R+XRqY0ftoEjudy/F/8LHOwX+keWiZq5oXPzTJ7AkZtzosrmJeds/MTj7rrpEdrDaBM1xWRTE1o49e0gWOBbOl0L2W
# DATA EECRtfVCTZQZ6kUb6O//5+YG0kYvzfMOmoEMOdUN9NFJTH00oYHN06f8UgVBaExaTBGJJJc0q3jvkJcHyJnEx0JIQWVgwgEQGxyF
# DATA PKyigWT/sGqnULNbqNZ68lYxJbixdjHDwkWb5R//x+ZmUUOMtIrQgfbjhCYjpudM1URYLvM0p8ecrsyrLJ+8WYCONRDoIAy+QxrD
# DATA 4xPVRHkcydTsDItzftC6HM0Bop+8lewS3VhDZePyhUe4X29uKT3GS1N9HCQTj3d3ZUPcCa6JOM7gGFzY1DJH1DC8foGxLhR3Px0I
# DATA lUbI7LHgmQ6nEMGRFlCzgV7Iyh3RXDg5sDvW/plVJ568fbJi3FjrPIkH+r//dXcP9AacbJiIS7B4wCeMqylfyQOFtLlLBWNmLw+8
# DATA yYL8zzhIsE9uBvpkVLT3IwGPysEQRIKGgXQbtPiTt0Quu89DV/mnXbvK/Xg493ow+wCtkw1r8PE9qqIJuGzAGdMnz4PJATNCB4Of
# DATA BNifoyw+RWMljMejSTTGeQPUFFgqCKl/toiErQYsiEysIg2oGaGvoKvkinGpBsqDQIlo2iDQXJHqvvt+rGOPmlOIZx8qJhgnosoI
# DATA Bx3zIK4bVhH/PIl20MtB7uLEuV0o7RKhNBc5e0kiZxfV634m2B1z+y+3y3bLnJsc6RxbNQlRHnFQa6Ny9zPKAvkckaadxw1t73u8
# DATA DhXv1V5y5Vrea2lENyl6r5Zc3WbYsSX4gklQxasZSmwOJpUkdiRskCexCVxkQSal2qcCwhOIchuav6yhS94iFflS0AJSMtgZIUVI
# DATA i1zYa6xG8XOzTWZ8mpfiAn8fka7pEUQDRWBceHsMFbjFLKiFbxRn1oGhEwWszkhFbSZRj2MmhFjn0lqY9wB9e9iIC77N45w9yGY2
# DATA qSzergpO1GnW4YW7UNcWarjyMoFHOwkHHx183Bk+2rbm1mHdOuwTosaNIPV61mHfE91Pmyk6Uzx8OkoVN6ESznt/YF58bDC3zKl+
# DATA yuS11a0r64XZQlK2PLZpbdFe3rBXazbdXwi0F5YSNj2VC//mYtqbniiGKYth1k3PFaNnxajgxpXTXCvwJivkFOY0iAZsD7LQ9Npt
# DATA TV+pmkXdC/1y2XMqWuLqnKlWOi8uguOQudbfsxGVp3XvaVC3MZWEzPSrd1AR500Fk2WuAz2/EuJYaJqzEuoMI32qkGo8tt8SzrQ/
# DATA kRknQ/BQz6SMiCT1H7NatWCoQKnRM3juTT2QYGyx3bOnCEJ4AmAgu3rqYyBxGXtk3XEgoWXeV045AXE3FmjUE7fi1YbL5o3rg8aZ
# DATA rWV7C6HjqccoaulCC5+vAf7ioGRLHJCpkOJJThvwvysRv29O/0T//vH0K8jwfeXhG8vyfQOtvz+dfglRvlV1wP95+mdW/Puduvur
# DATA 0689Fgr87ekfzv7P09+ffnH2c3r2DyrRr5WE4Ndnv8A1+u2bs889+gJFQhEChDIh8iDPQbCQdQP/7MQAnwfUnxu7h+EJYQeeRM8C
# DATA UNcqEQCM6pMh6CN6oOzSMiA08GFV9p6S1Y17rHmghueeHrT0mL2Y8WvQhTg9Ahl9iZ+E88VsqwTgPVBdeINFis0u1J+dAGAO7+tR
# DATA 4qb1/1ab5frU/xhhscJKdmvO3op65rfCZTiLQkIb+v631AUPLEOQ0I6TK5YBZPYwloRezNn/qzNa1MWcEuCuTXj1UoA01mARnPr8
# DATA NBpi0GExeBZxxna5JH4IDp2Qzy4LlAdghRXS4NafYwvDgqn/5cdUbT7Re0+0oUlIlZA4a9xgGhcdTVdkAXc3y81YZ6XjPS1xwN0L
# DATA 40QCHUK4OoSgpQEvBQxejiDgjYGCa8AEO0GCCyOCmwUEYqLF6jAw4JnpVdchCWiVWi1/bciiFhfj8MWDpXeUBINFoET/0mz1ATSG
# DATA +TU2lhrML0osZdMnluaPOfSEtTamRUxnYR+e30CxncQBjV9nZm4qcCr76KgCh5AvYwMsx8MyjJPHWbKhigcWWxyfDQQ5IEbHCngq
# DATA D0pbDcWfJXQp5bVU1doKvskiIWeWbzTVV/HeDyEgJxdk0979BWBIEi+ORt5iSs00lzPs/OLUyQg6GUEnI3iNMoI7u6GdJkkXBdQ3
# DATA Oke4zBThKmcITlXQqQo6VUGnKuhUBZ2qoFMVdKqCTlXQqQo6VUGnKuhUBZ2qoFMVdKqCTlXQqQo6VUGnKuhUBZ2qoFMVdKqCTlXQ
# DATA qQo6VUGnKvjMqAqG7XAwrF1SVbDW8cNG8BypChZXoHfSFMyL53Ublnheu2rE89r5eh30w8ZguEZ9r+Xb6nuNTH2v1d1Yt1nDTGrV
# DATA jufX2l6t1vA6ba/bLNeavldr1Ki96Krf9jqdgixfu9Xt9DrrZPlyWeZ9mKv5pRdakoe1tslvMy8wWQ1b/faa533fz56vVzPJxM5u
# DATA z9fllaq+mn5WX7s932ha+a9b9b3j+5sdS/KxUW9f9P21lt3etSz/9R3zb9uLtC0/3tjt8VbbLr4t9rhj9csjqvit7kXfn6+96g6v
# DATA v4hIpHQSLRIpY5klEtlvB4N2LS8SaR4xIpF+td5rdnMikX6v0W41M5HIfnVQHQyNSGSj3+p0GplI5LA2aHWG1y4SOcV4Xk4fLLN1
# DATA DjlCeRxewbqDb4U6NOZi/GBeqxFhDvrIy2g2g2n9mj0sqsLtZCrgLsrjeysV+06NcnZTrMxlVC96KF1EaUF9j6qSR7vWWqVlqRp6
# DATA drWo2zy9qyVfN3rWin3yuUBrQdBxyw4FtR9BylFO6YdJeADSy80qjaYeSoXiboF+xUYubW0vDqaYJhM8uGImAp/8XWqKU3AqkE4F
# DATA 0qlAOhVIpwLpVCCdCqRTgXQqkE4F0qlAOhXIl0wFclXEcRIc3QHUo1EdZ8yoyLfkqz7JgkpQkovv2YwC6FWv0tNkC29jQ+Rebf/V
# DATA T175j99UWPHw3lqeAX5mT9IPZnLYAG+kZPZNOj7S+fcvJJ030OP5+NIkmC6GAfP0y6kuOY9I3XkmR99wqCoQyYXwId3Ihz8JDqTk
# DATA 2nIKibkzOu70vTt9f87p+zVHuNxZfHcW/0nO4m/k47zWM/rCiBjzQeTsuLe4ldcMP+fTp4+5Ca5O8XagUTVZGPIBWYU69yaTfaWS
# DATA qHvolAMgGaGfTsIMa+aCYbRsN/NMkpNoKuteVcU6yatAim8S+2341816isYp26Zy0XxbiZis29dM7v3musz7VtY7uYxXK83NWTf+
# DATA 3s66vqjsaG8QHiUhTdXPKYGVlimBfc2UoLW2+ut27df8LZW/kaFT9xJYtAwQzys7p+VxWQ+R7kykN+sj7jnYh3nTfH2XoVdFOLLe
# DATA W2ad3L6BSfaFPl+aO0znMpTIkyLPaEwiS4Nv7i1FyjE3LmneAeav0KnROEIgUAFEzPdmAhsGEeZ+/Bg4hJlS4yRYiuOR5mTfn2pi
# DATA jaNFQB5nHoZMDa6ILT6jAY7gF47WK1KQNTnagcDzxTuwXvCKDlk7ZH0Osi6AJoeqHarOoerN2krPEvNVvhcEpr4M+dUPob9n2I6w
# DATA ip1xHTGfDELiJcPfJNLF4SRKZ0xB431k1FUYvDNvTojI3EnIyqwlT+/ZgFcKZ1jGT+gR2E8RUecVHFfIrsx95PrfjhT10ShOop/G
# DATA hvJGMfgHXhoMoa8TJgSKmILJtEo6izOGdKYoYtIoNYsIg3TJnncUT0KQ8vBsgnBfSXQyhIoH95K3JscaAULwYJVSbWEVQbGBY6vC
# DATA hilDDtsMQp33d0HMkx8AsXVCsfZADzIbEA0mWkwDBjZkVxXv9Wgaw4boGS2zq4HANHw4ZyDJSyqoIDWOxinCVmqEVRBITGDCL7OE
# DATA QteBibVl+ytbGGEcH+kSfogTzdJuYla5OVuEBVmwf0QZWZHRXRAKr/FSseXziJ8+EEvL/IbeFCn0rynzvw5B1c6F0IykLHrKcmEe
# DATA nwWD3Daqd55uK9QHQuclvSJcKsoseOrZhIcwKaOwggn9bC9rDw4AZuA0mBvCsMwfUV2QwVIZZcKp+JSoyrDLdYz9JWzKOEKT2Aa9
# DATA TBEb59w8pATmBA6jAdRgK96bMXdJuD/DTAYSOAUYhxj8Eis3KwpIjKzO5X01eekFqrEXFoO+WU8xmqTmijiJpVzQJPtqcpZ/nn/M
# DATA T7304lRuWlXlKZAaz7KxjBULxHIzUXtFs/9E76sZ5YlxsFTS4XmoktJIeLXv9NmFslzPIJrI+HO1b8A2xbvva9+BMs3CaT8aX+1b
# DATA eA/3W7oH6SU0ewS92vc1RcBiGJo9Q9TxGEtOqbfl33VrMb42DdoXb37llGjd1Gp3ymA3kXrhJ1IXlZ59tiiEzZ7e69AwLVb2lSuY
# DATA rmE6Pl+/dJxTUBAOYA5D5nmFt8jrPls8ys8jheiOcgtebmO5BuEZ3arUi5lsVFYmx9m0t+QdgaE5m9NgFuYFmABjq5WZh/ZpCmzz
# DATA xwprKyZN6bwwK82iCYVIgsbfQqCbs1pCL8fh+UTSsMlJMNNCDju1wZoW/SAJOaKeY8NOwzTVWoUvEXTLFK56wYMwyclb/cvpl1Cd
# DATA Ovv89E9Kg+r3LHP1xdn/wXJV/9s7+3vITJ3+dlXc6p+hVsWCVNCx+vzsH73T35396vTPp1+e/ZIS/arknf4b3fJH+v5zfPdOvzGp
# DATA QTVrs+DVz6FrRf91mlbPg5It2TCeR7CBDIwpsAOWexYXQWgrYk8wQGgCdOVqcMKcTEIaUw5a8Lg0VMI8A7kUY4yT/bWikUcjR8qR
# DATA rq0SVq9jAy36SYjBwglY2QBUBoGbVq8qtsj1aVeBEnpQeO9aySo2MXPjm2xw1yNWRV5vpjb9wkqxSTgeBEveR0j28SB0glXntduV
# DATA 61S9jm7ALTALE5wVZcZ6HMcbssC2nL70CLuDy0Stglhb8PR6P8jyj5JwEIWIRkOjgMbUMEG0K1tOUeNiNCU4tJAa9iaLVMYzgWFL
# DATA UfXuR7NwRcVqF0vdjGcKXe9pqVftUginW+VQwKVRgJapuoTzfykiTzfk+K/c7+/k9nf1+jfl9MUY86U3Tv5pdZbrUJ/KF9EbheMZ
# DATA 0AkBD0gwm8xlBU5Gy/loghVZKfqBuFoQveOEy5w/QFoa1SKrozRgQs3oHQL4wTH5yVRXRyLUZrz1AGuyyYK5FCn/k8joAm3XnlK7
# DATA IxBhCrFEHfKZLnHEnPsNzlxCHBYgYHki9gWpQIgy+v8gBy94H6DeRKGkgPglTKAAqSn6B3sqgPP0GvliHoMeqs9KXU5gyglMOYGp
# DATA 6xOYOs+P7DSX2R3q3iBqvwxovxrM7pSknJKUU5JySlJOScopSTklKack5ZSknJKUU5JySlJOScopSTklKack5ZSknJKUU5JySlJO
# DATA ScopSTklKack5ZSknJKUU5JySlLPjJJUq95o+e1LKkkNh8PmoP8cKUnlV5530pGyK8VvefV257Nyo1zrdLxas1H2qz79rXk1+qfR
# DATA 9ehrvob6YadXb67qQXXbng/Vp7pXq3Ym5ZpP/zTU14IQFFVytd9bJwRV60rCVP6IHLeWPqpb0kv1ZstqeqWDJKJEeeGqsBGEzXAl
# DATA o412zfM7VOymV6v7k3qnXGs01beVfIa93nBtPuur9lVteo1mc9Sq1t6rNXyv0amNmpovztLAajb8cF2SqxbbalBO67UfdRuTquc3
# DATA y/RPrTPx6TXULB18Lvsd+rL6Q+GlnU6r7ve3vPQiUkfSQ7TUkXQ2S+qoV23X/EFe6mjI/7OljuhrMKzmpI6GtcGwV8ukjto9qqrA
# DATA SB0Ngn6z28ykjjqNZrXWvHapI95hUmboYWsJqczmZ581eEJP/kvd3J4M2JpGMjPYJvLDnit78w7qQ7kgXMsE4WTpbVWgyEp7NSDP
# DATA Hla2zdFD4YNdxYk00vCLCXgX8NdbHtvuvDeKEFktaMcCPYHQm8tTaNw2WrWtmjZfP5uL45SEnJKQUxJySkJOScgpCTklIack5JSE
# DATA nJKQUxJySkIvvZLQUOkI8dErKnDp5M7wu3JptBzI6iHEfgjclFLzUxowouSrS3N1GdKIrC5r9aG3kS4rCA1fpRo6Yn2gjymHcvEk
# DATA L0Skfr9PyfPP6dqf35mCFAlggd7H9y3X3vdRPA/Gcr6P73ovmI8qHDfYG7568mr66lLdbOsMZSdZ3FFpd1Q6f1TaOtfkDky7A9Ob
# DATA qfyegYPUOJM6zMw8WHoBfs/Rm8+Z+UTsGS1gKMJhNyX8DNq88Tg+2X7WdxI95OPHsySOh/r8MXjGTUcl/4utKIskTJ+A25w8YrJE
# DATA UeZUJSifPm55z0sXMwyq4UD16Cg1ykeEbJSwUUIOD9YJOr1xNMciTkyTh5SZsEXIpJ8sJr1DcMNEUz6PnZpD1UMEe4/5/O7HCOHm
# DATA GEwS5nQXBu20H8f8RH8xA822nGvexqD9BjBEspR9dB67qKxoQ5CsgwUQSXKrTsNwkOrhTMqbzhOBy9SOo3g84LOuyDkVlubATAeO
# DATA VhnityPK8njJROGm2kzbCbMO06TjVLpmRecyYCI3jucoOl3qxSdjLxinMR8M3koR/jaZN3cdObZNbw0Tq/GYsLnHaJOrS98cpfoU
# DATA /QlsEcMzk/uMcb4X43jFY0b1bCTvY0NKCHr0aMwnc3E2Pq14bzBbM9uupwVqYA6UeaSK0gYDbATitMwxRMXqH8zPI3XnmuM8n5Aj
# DATA MbyC2I6K8+8ejtLgZdR1ggm/jhwdt46ihO8v5tK42FYzU6eBhSfenPfGlXGkVLhgFj8FTT2L46SG0fyBpCfxFU6RoOHYrpLInOcO
# DATA ksnleM1fFyJqVB11/gsTm6MTXjWz+YeofDTeEMFpGZ2ugdA807YUwiM0BQNRL+MjuAZOc8PMyKBmqvoehln4vGugOL/Hw77BSopN
# DATA 4uaYwF+cg9xZIm5G4WYU+RlF0aTctMJNK3aePmycflzftOI+qiKTw5Hs6CnFM88NeBMSpRJIo8sc+fL2js6TxdQPmAHLXMjUOaqX
# DATA ESStbpb1zEJ7dMv39Rdv79vnZdZ+0GQ4dzFT8eysy3OjaWW5u6uCKscbWaFkPN8hl+r2TOJVfc9BqpWs2ZVZzyukbsmaBD3p51xU
# DATA codM6gdNLs2FDNdW2udl1N+W0Y1CqDJ/hbeyetrzq4YqXS1K82RHhrP0bRpbqHd4R2YuXvJanW97xm69CUHq1Ks31D0niE/TLJ8m
# DATA 0uFRgoGSn9KSWZh+i24W38jDEX9VPGwyMzUipxGz1UZ9M9ThjeFDWTPRUwYsg2FSj7QKVGZMz2WNZZrANhWtMnlaViEw6c+mJZI7
# DATA dfog1CxoO6icvjjY26nvOOy9PZrvgPYLCbQvqrLzlIlQeQdwtkF2FYDaIjRMOhjoCLbhC5UibFahear0qc8FrSD/94o1jQpEr1et
# DATA aLRClbtWz2gH8lprH3VGYYtvIYgr42BYMgo6jLIW6UgBrIKdYqe4tKzaLX57VL/7dhJh3Qa7FDmKSJegUR89BIbh6L+c52K1wygP
# DATA d2gCiVlguG7ZRbFqCpGp8JOqgwy8hUtBnjyAoWmpFVE1qMVk1873faxZIeeE7wo5F9pds6hCueP1C9MnhGNUL8soDVIcJ8P2bGu1
# DATA iOlTeekJZxG3ZBjdfsfc8rG2aczqv5zf+1gJUgt0evoc5slRg/zCHi+ZjM2qH+VRiU9iBQKLYJszSi9bV68vDXenpRxEwK0PHR5L
# DATA O+ifTr88/cPpN2c/O/0Koj+nvz/7FYv6QD3oZ6zh8zn9BnWhX6+KB608fPqns19Bbuhnp38++/z0i9Pf0Y+/ZA2ir0seffry9Osy
# DATA PfEVkvb4nm/oHnqHSAttFBOi1PGWL+gNdKMTFHr2EfUPwV/G68Q8mii1sGVJFgRxSQZatTs1CY+gv6zpnGXhX9mrce4JkzbnVKZp
# DATA NN6qIfTGKBBWA4sy3OkIWehaDQk3rSS0rl2uT02INwSM4pm58WN1Yb2m0DDKhum3o7mJBF+xmpCIGjNekFiRpejzsusI7dJiV64m
# DATA dM8T4XUIgZfni15oWl4i+BH20E482Qle8d6LyQKmRgiRGvEYfO+g9MAaAXN4AJYFarNLgM9j2fSRIHw4YT1GCdYx+BKxRpDEFsWD
# DATA tpvkZhCzpp89Lemg7UVwokHO01/E02udoEs6+JcjdHZTzv1afPtOrv1inv36HbuY5WoNZBtdb663XIdQUFYykGhRAulqnueIuGGz
# DATA pt78p/O7MGXnQ04sJ6IbEAowEf/O+iZYAmO1FbUllN8yCaZUutSUW0prkheZocmMhrDpfCfZIOCrOQ7yox4opWFCo13m9CNZ7tcL
# DATA W0iGyeRYxMgoACWhVJWRRF6KoHLJ8vQxZH7ioUgX40VkiN79OYodccQjGnrUqx6IGsoJDRTYM4g+yBsMEtSdDog69SCnHuTUg65R
# DATA PWg3n7KjqPn5mPeGwftlsPuTQnenHeS0g5x2kNMOctpBTjvIaQc57SCnHeS0g5x2kNMOctpBTjvIaQc57SCnHeS0g5x2kNMOctpB
# DATA TjvIaQc57SCnHeS0g5x2kNMOema0g8LqsDr0L6kdVOvU+83qc6QdtLruvJN+0JEpMu8izGvNDJrhYFjdpDVz93Y/SoD/RdjHl4Io
# DATA YZ82kzQwvUGtphSGcre3qo1zbrd0fihtj+7x6LdyrUt/q/Rvt/l9uj6udat0reX5tQZda5Xb3bLf8EeN7ns+BIvanVG7ManVm+VG
# DATA c9Ral5OGvynjSsDo1lHOgBp+DZmhN0zKNa96LBI9W6oxHPa6rfUSSdUV86Q8N/3qqNWovodSN7rN40Z10qg2yo0qfSpKEHWDdq+1
# DATA Lmn/4mpAYvNaDUi6j6UGRMXot+t5NaBau95pdG01IL/a6DQHOTUgv9Ost4JMDag3HDQGA6MG1Ky3e50wUwMaDvvDTv+61YAUKFkf
# DATA +NBlLWAt5Ymwca28HYV4dDPcTnZvUfjHTJTWTYp0GA1z3VKj0mD9H5/1f1bXo1r5TGlwYw3Tgl24IFTjQVI+wtQYehbVQXhUstbe
# DATA 7c+e3509LH2rXm22Wz0O++2XNqfUvWBSOsvpLOxfVJVIY15ED1cglbUit3lxXC2FS0y4nNIPk/BgECQPNmsPZTVcsrO+GXMUYK/Y
# DATA EGMnpyTklISckpBTEnJKQk5JyCkJOSUhpyTklISckpBTEnpplYSU0s9H1rGu7Dx3/hxXUYZHdIPklDfVkVYXwo4AdCOo8/QnFRbz
# DATA eSOeMAH6yiFvPt6GpSRhqwpwUCWequNrmpA2f1BM+qhM5PRJC3fG2Z1xzh21cUed3VHnSx513kg+eD1HoN+OmOuCz9JyCLJ4elYf
# DATA hX7W6DZugo9bOReYDtmrogxHKff6k/Moms2zZsDKrhiS5s5abu6mTdJcq1XzNM3NLVTX7PxA6aJGL75wW7CsYVGWezKCa/3Q7ZgH
# DATA U5tCusXLPR/S2KfkhdhObt+KFUngmidaXF3kW7xb3jwJHzBX5LmPNflFNgyYANAwfXL+2VtSmh2Iqt/S9gmT9WCyzy9L9XthkC5A
# DATA Go2Dtf0gyQiq78+Fko9Gkjieyw1yrBm0PsERyJ4Rjzohn1XxfsjObRwek9FgAMSgOlFpczdW4jRxYoiHkpjgZMX7kBcABBrJA8y3
# DATA qIj9yJ0s0dDUENE8R18NMa3csX05R+olC5zxxpHrAAfsweFo/Dn4Awmxkc1y46c0O1uks1D4D5kxO5guhnDECeZSkiB0kQbRcIgr
# DATA ix7zqUfw05QYy+6sw3qKhICKMN+Z4PpFOefr6K0dfLXgq8OrLwVevSi39VOm7OF17WwBdju39T3yRgwaGUAyjk0zKgrWUUi3cFzf
# DATA NNnPc8F3cR201qt2feXU1ms5nS5Lb50t+ms4JohCYZ8QyqJscxmpNcOfJUEaEdTkpSB6XcV7XXiDaJYkZDVhMAVE+RgkQkL3ksK5
# DATA scyoKDiyuQFGEeqKNPEzYbiYMA+Bugf0Bq0YcjHD+YEmYjGsTiYc/nIxnuRqxoEhB4YKY6qL5rloXn7s3IiinjKhIesBQ7g4Ho+F
# DATA Z78o2K36SZBmFH4V723R6WaUtI6eL8flN0vifjiAGrdQ0cXJZ4tQYjlPos99LzKizkaNd04eVGsCTqK5SE2LJ/WYy4VzsOBOfhQs
# DATA jshrfkhuWKsFljgBgSWy3KPkHTBgBMMhgmIcKslCnsZPvzOFv5+Lfu1CqUWEk144AAnaIOwl5JFFFZldKJMAYofSVilr8f4ZPaPI
# DATA AQdkCoiDMqegggapRhdgjkO8JpFgqSKfJgwwGIe9IKl47wI/IZtkpFS5gRICGwQYYCCJ0BsL8dqIifHWERnyx9RiLZSQbArV68+o
# DATA 4aMheN4mIdb+ov5WMfIRs1qz8UzniOBwFNkU+WOIcsTDoXdELksXUfZJeuMFVWo/AGMj2zHk1YOTYCmBKZ1P1YapDutw9bEfoGRU
# DATA zqleUmHgRnyJWbgPFa0hqDATPlmgDNeYc05YYw77Yb0Rr0cZCDdGnVWp2dOIbwFNOOuDZ0TVIJwyPYtgTEyFj6BMwvRP0Zh+Luk4
# DATA FBcgE9vpB0myZObGe1RnAcftVEKiMC/icVrH5zhgSr6skt4PIy6VxIkV+yVCckdxPLDC7fLWmDoaecOh9LV8E15O7Bt9ecmsjzTG
# DATA vHZhsW/k7arFvgWXR9LBFX9hNIVwfDi4BtHv16F5r+hC1daRa9D4/rjAQnotb2Jx73fRNWSMIb8m23JSUcy52rfxKaCPjUoiVohm
# DATA QZR4DxAtDlZLd52K4i/GVMcSl4mDZHCE2LotL/P/KhmZb1jUBeowX3qnX53+69nnZ79a1ZP5F7rv96e/FckXvouVX6AK883pH+nj
# DATA F6wl81XJM/oyX53+4fQLyNV8hZ/K+qmvPPr6hU6KbqMX/vzsF0pchvJx9vcea8z8Fto0UKFxojLPgUzjVGt2rcTiZmEMCWjluedC
# DATA MP2Gnq9J3OOIt23DySnRMObuZXrhTLnLOD7KnnaFi+lgq8rMPb4le7PTmMnN5szIcNMqM6vtcn0aM1xAc9f3QCROdT0eFu8bgPvZ
# DATA CHphv+88CZZXKS1DfSAljJ0IgTnNNIDGeCaGhnDiMtub6spVZcwgNIgIxvOJPYE6BF/xFEjuo4ce24X3IW8PkLDtEfZHrttULtqH
# DATA 4GjXTN9os2k4Z05z7P0gH56uaMhss7zNOGWlDz0t/Zht2XfqMc6lP5FL13Iyl/LkL0dM9ua8+DU48Z18+I4u/Lo9uNhisdjZtsmn
# DATA 2GOuQ1KmWNBMWcZwTmQ5p9oMAyUxg/Ab0w0g0jWlJk1ltRbFMPoZ4lYhPXEcJSwXg8bSsjJU8iDFRRwZN4rCWA0Vx3oBEZkl0BbH
# DATA diXFI9lmhmkCfeyNJeJ2lIR8HkCqXW91U7F18v6gQuDv5+qRHML/c5UkFmbIy4yEiROLcWIxTizmGsVizvEZu0nCn4tsbxSeX0qn
# DATA +onAudOHcfowTh/G6cM4fRinD+P0YZw+jNOHcfowTh/G6cM4fRinD+P0YZw+jNOHcfowTh/G6cM4fRinD+P0YZw+jNOHcfowTh/G
# DATA 6cM8M/owrXaj16heUh9mOBz6g+FzpA9TXHPeSR3GrpZ61as126N6u37sdxvfp+/5Gum12+3GYLU6m75X61SpQtvHfqP1ffqef45s
# DATA s9NTuizcltJW0nBL0WHxc7wSjW6+jRuNQkZ6YbddTND365dNcFDt+u3WSoId/2pzWG/UrjaHDTGdq8uh3SjUlldQh1ajXDDBDa1s
# DATA NcqV5NBulCvJod0oV5JDu1HqkvjV9ZQLJnh+T7mSHNqNciU5tBvlSnKYa5Rm42p7ygUTPL+nXEkOc41yFTnMNcpV5LDpW325m2/l
# DATA Wr2QorqQqNovOv9WWC9IcbW6jaCxVixtnehYs1m3RMck/cRIglkgRae6op/mN58sgWanayXQ7F48gVwRuq0nLMJuCVxEz0wwmtYz
# DATA E7hn6ZkFjVajHub1zIb8P1vPjL52w2FOzyzsDILeINMza/darWbL6JkNWv1a0Mn0zDr9RuBfu56ZinqoDQ1mJiTBeMKSHKCwohd6
# DATA kdrMzzq8Urlm0T+fclHH7HshgdgoKElOCntR1iRnByJ5kSefulr3PT8bZvqyfpecvp0mx0fhbktFzV0Wp61Ui6vOdsxE20g+7OzL
# DATA RH5l9bBWtxaJ1b01Px+F0ebKeyxHwSA+4YUYrLhVPW1zVt12OWDBs2Izm9uwn05PYlVtVzdroNl1ek5Ew6qtgk3yZNl3QmhOCM0J
# DATA oTkhNCeE5oTQnBCaE0JzQmhOCM0JoTkhtJdbCO2Rsu6IGu6OkjLDZyp0iYukLuLoHipCbhfWzTs0sJHN7MG0ojvVw+g2P3EYvfrq
# DATA /iNc5NsOo+HeSTQldEU4bDmbx68BxH8IUYzJjzid/Ue6B83usNAaC4HsNfxuo9tq+93WLc7S/nf5j8pC7w4w4A9p9l73ZeCt7R8O
# DATA 4kfyjuIr9nr7h4+ZNnOv9+Pqp3fv0Lv2D4XyDRe+zUm/Wjt8HBJYV1xwVl5E/40T3FP52Ke7FfvobEFeTw17jyV7MI476uefxNF0
# DATA j0crqkHow6EzvKp+lAXavb2g1KPmCF7tlQg9ZkhelXYc3dmIZscRGmYc2QZ5R7oHtRu9ScpGM0e8ljG+zAhwgBz9foatBNPB3jja
# DATA P5Q6yv/Oq9I0cVdD8d1adT9/A1ywys8buLcip6fJ2B5ryTpz9NMxqzhmlVVmFXMY2LGrOHaVC7KrbCTFvgbWlQ9Bx6UZQMYx830w
# DATA Z5chXnm6RF43oU7HUICuSiTIi4dcmHNk6dRD2YikvufYZFcU6WqWIF3LlqOrbRGjY/gC08cHzD/QFAUxOnVPJkanH1rRiGtJUg8F
# DATA Im3WkmOf9Bai6+fdWRM2YEKg593IDLsfnYRjGkTPudevqnunBIEL9+4uXcfmjV7OLfrcqtb9ldZoEH+UEnoIB4Zqz9DrEMgytDgC
# DATA 34tUO6wktxttD5PYeGm8SKDlOxQ5FfBvC2oEh0OmTydRCwKJU0XjQ0VceurQvSGLoXeusMWM6ndt/h8qU50aZqwbhRGZXZvWRl3V
# DATA AuOd1OZeBMaQzJc40OlA5yrozNCFQ50Odabn4smnxvV3n6WGOJMc4obkKMzfgE4jSDaJ+klsUeAtGKEq/ruAete0D3WLVe474xSz
# DATA HqWcoRYpYSq5fjyZhEk/0j6QkWsSYqUFGxd25v7jks3u3pdoVW+JmFmIXSZwo0ZASbR/yZliL8Ua/i113m0VoqrwLCyRPylwqjCH
# DATA /jEDQOYKH3yGdFrI6aj8yXKDEA7qzK/FnibmC50g9TmPPK07zEBpP7UC7BA0RV+A1pTcF23DgRqcv8kAbtNd/RiKG9RdjvnmN7Kv
# DATA m59hI8LdH+DDFnQpjlkjPAmh2pAETmILvMu1MPZ8SIdWRzszSQcalIx2B0esZXVH1aVdFwU5IN4NY/q5BIPZmpIF3+7/5+f/V8uU
# DATA ophtVbMKiimqSjKQZL4UMEb4jj0TNHk0kmQnRNO+MnDXgOeL3r3BANR49LRoAfXR2cj6eaLI+snQXsGDDP/EO7IiilZMBjalt1S8
# DATA 14Nppgo4HcikVH56G4oweEm9Sk7WqATpYyeXqteC9Vyiehubqzdni1LLwMuC4akg82Cs6/ke68mQk5iVpNb0xJprLcAmgHk0CW1R
# DATA ttl4wbNnml8uBNGzApKK6Hv3ognqakhoLR1BrIqhNy7VfHydxSlD9Ir3FsQX8ZpBlPYXKRqIU5JFyauoZdPfLlq/m+tW9Vxdqxjx
# DATA aeid44Ou0zextyfw6v/xmzq0kgZUJ1g8mELP/ATyQWRbC6o7aguZ4qdejRq0i6CFrL/0Q5qDVLwPaMimqfc9MWwxXyhAsU4Sn1f0
# DATA EN449F6378AZQgmX8ExabfKqeN+nryEbMrX/lRnypat4+wiRq+aPydHSJIOSSHQdGzg7pI5fFj6nTAsM3IFkXzCmmdShrPikMhbI
# DATA 3TBSxGkCJT2OCaE8+D64S3EyMGXe0sAkEky1KFVJXka/YQlF8saVfhQJ5Sn0yI6jmHqIejiQkefZGDxaFxo8/noR8cqndt66EaSC
# DATA yX7Jx8Gw2QAZA2lgJNMhVLuXjqMZ1Sd3Dh5bIHTG05se85vqiCAYVOHVhYmVhybvKJxL03EVYiExjSchLhwtQh448HQ0lYkKjUvz
# DATA Kxk+rt/5vcF+CZpIkTFtMyxKWGN+EsuALFWL0TgVCU0hSg6jhLzbCVLRdsw0tpFh+KXpOrp+ono+YUFmdcY7aWjCaUUarY/V5I7S
# DATA xhOTGAu5PHfASMGyEzK8ALMWKzcPV2TZ2IYr5opU1l3qYGqBVxMJi/8WqGjBV+puI+540iiV87SeXoSQSzbbciEXF3JZo6Dgoiwv
# DATA fpRlYwDlmVJUyB0VWPWUY1trwRtHcxxxZiYUlsSEiqXyJhyCyR7k8yRcsU9bguFZ5io/Tz/JOvghq5J89OXubRpIi/1NH33PHa/r
# DATA yFk+61y+XAjGMhwW5SRWjqRL/+3HsA5523La11lRLI9Z3M0ms+f2WCPMYT3HX7g8aiVm5N+9z5jcmAhEkIPp0qxafT8+gRzyUtnO
# DATA ax5fWCA6RajqNe8Nuj+kwRRgCCAkQ8KvYRIWTdjgpumJzB7m2Gjn8dIx8+9HStFVa1NBjDYgbAZ9XHCXEfDqxQ/DFb2ovLW8HbFg
# DATA JgcgqToW/TkVUpr9ZVhysnUuY9bjtlUu/5llKf8XJCfPfu1BkfL0d6dfn36xqnBZuPPPmeAl7i95Zz+ja1/Rf785/do7++XZz0+/
# DATA xBO49yvc/geRwKTbvzn93dl/g3ilRx8+p9v+KLc6HcvnALJ5Kcf9E3UA0Yz1KDRPznkkqHiyW95LFzJhlQ35rFsrD3IHhs9gZ8IR
# DATA galMo4aYsHKHQ5wMSwsj3jy/RcXydaEBE6kMJ2GZh3DS6W9awLLQJNenXgkccGwN98rwWAVdfio+oUzQPPGhMkmY4BQRsSsVtOTd
# DATA EqMg5XgNpH9UoFwhGCdquWsLXrm85T3g0iPBKkY7usTD5gABNi0QZMYsAdpvRsNh1MeGfGxblh03odYA17dOQ0qDfk4k3L+iaLmT
# DATA DW6GJfne9bR0LXcqhBO4dL7+CXy9lre8uIt/SSI0N+Ter9q77+TcL+zbb8y1i1nmqiGTuXxq/eY6RC5zZcSUPMgXDNtKpQBIdjKb
# DATA iyucJRh6oFM3CnoRL/zNU91q9MTRERZYHpAZpDKPJztWy9yYbotnNh54HJFBYvlLFP5SMP4lu0pcohqNJiCmDZT/MQ31OMOGNRAl
# DATA 7ahzz9teV2QllSWVc2BBFoQ4l0yRglRQh6gArHym5VmYlBnVUQssJjzKHlowATciy2UCbBthg9PAdBqYTgPzWjQwd3YwO81kLoCH
# DATA bw7aXwbZXxGwd+KYThzTiWM6cUwnjunEMZ04phPHdOKYThzTiWM6cUwnjunEMZ04phPHdOKYThzTiWM6cUwnjunEMZ04phPHdOKY
# DATA ThzTiWM6ccxnRhzTb9VD1ty6pDhmN+w+R+KYuZXnnZQxLam3WjNTWaznVcXahQqvy+9S43nJskanVW2vqXDIbrb8UaMxKTcaXq0z
# DATA EqkzS3isqEaWCY/VV0TfqlZeC5JqK3mttjbltddrdZrBSl59n/LaaV1VXrtWXtudrXlVYnZr89rodfjXfF7rtarnk/1eTV7rnSux
# DATA gXa/0wpqK3ltVK/SBhrtK7GBQTsYtFbttdG9Shtotq7EBtqtTq/dW8lrs/PkNmAlR6k1Wu1Rq149rrW+3ynI49KA2m9eTsSOxlIt
# DATA YifDsiVi12jRsNHZQcRuMGzmRewaYWNQzUTsmu1Ws900Inb9Tj/s9TMRu3q32Wn71y5ihz1UZVnd0N61YenXWWp1Hcac2f0X06Ur
# DATA Bl3r2VJrS4KunDKfU9ktltraFkvVc8Is0dVVGRVr1tMMTBTUlKvbXFGHQ0wNC07ynzr/bnThoinZlNcRZTgxhkZenU5ZzTqVvcsp
# DATA xsmKgVrEXdsEJrRXjBdsFJuzWmALNl21GKcv5/TlnL6c05dz+nJOX87pyzl9Oacv5/TlnL6c05dz+nJGX47ZG5WUHMc8qdDfla98
# DATA eI++3tK/itAcg81PXnlLHf8bmJOQOKzHSmasydYPo/Eep87KasKfmVY+of9N781xmySrflACbOobi8PodAc04fb4BM+axG8VU+Fk
# DATA rEdT9ghG7szxILqD9psP2rsD9i/wAfuLsh8+Mwfvs8DWdjZEJnnj06xT8lCELECwPKLv27gQn+45/efsxOp57DtZoPI6uBELLARX
# DATA TIxY5HE4hxXxnhLoYTIEqlXqQyknZqiFPlggGsM7GLyjBUTBeiFrgwUW6zd4D2iyDj/tvU1XY5Dca/ZDoYliiQbFrkB2G2sCZzlR
# DATA zqauyBtQ/XymHOfQe2IQeBo2Fz6cybRCsUwXWQ+3MikVuhyi17b4BbNu34/J043UaXXZ/KrJt98PQLdoaPqT8CRIcKBeEYqeBGM5
# DATA mh8oA/XGKAjrJHAAPQoSIaaQzOfPQ88DJkn9wWKOIplD0EWO8tU86lo2qg1TaQlWseEBApswPHwZhIGhUg9SZmlQxFoBy9PwafVo
# DATA viV770D15gKZwyhiMmYRaWhDAgFmSo0fJErAIB6nSo/RqOlwMskD7wSjEOcXp+23ZPIDec2aSnyJTqzbqTiM7DByESMXrMrRUjla
# DATA qsug441o/Nroqr4XcR9gkBAooifNYEM19sDirrphTsSbEAeW4A6L4AA9JiFqDiyV2+WB9WNmdDIXMoXbRvU8ieB6VYDsDirBEnWC
# DATA ZK8JMPElDgnh5edkWD9vMmwuZBlurs+w5FFluVbMcnVznjk0ZpsuTGuPX3xLIlP751ZzXoVZf8/y7K/Nc/OyWdYBM7rhvfUxt3Ny
# DATA nCVgMm1dsup6bbatXCvz0Zlu5vK8URD59UU0HlgeDaPF86uL/J64YfHuwYyP3vACtp5LGeFkHr34lIhih5Lij+ihEHpc97xheMIh
# DATA bQ4cz01EFTxYa4jkjxImqjP+fxoea80rQwH2QzWu66EQgmsBZNGxf5YBecX7G0IKA5730MhoDbME+wfYGSSsa1ojU0LZMpByZ6ES
# DATA yZsZemBKR9MM0YGL5pumbC8wCLe9qwPhDoSvBKpX0JbD4Q6Hb4PVzw5trHJ2uhtwDAx9wWaBh9wO+SrTC48zV6coSksZiym7GkNw
# DATA Cr5O7K2C10HiM6HshHtVQUT0uaEIoqSLSGRm5DDIJs7VS6snZy/ljg0K/B6MQs8iyDsPnH7yLvrJU46h4gmJpm6+U8LJMoXApy3K
# DATA yTqsaAX/oGL77CsoZ7VxQRnJjzZLSOp6FRHJe7nIPULaZDIQpU1CNFNBMDUJj6jGTHyW47AiiUX/GWLurNhnySJTvpFum84jmjDL
# DATA CgTPlSveG0GSLEHKGk/z4fEkYM1GRq3zZKmixEzKij2QiWQMMfN4quPkavJgd9Js9Ud3kWx1yeyBFC+/pfimfjWLIl3gzb7cMQNo
# DATA nJqZyBNphWamfMFmfmtzM+tOoZrZBP2zJRnZa8Ejhm7odzHEAuQEosmaEGLXqxypJVkvXADCFM1LL5J4Oo5PxkuhhE6Y2RiDK3yR
# DATA WeqhNucNfBggR2ZUfKIm3F60G2vE3ChzwXb8cIuYcTZe6R4r0iOKIjkJocVKLmc6UGTg3JJaCSzrp4MooFnghAHqMJwvyZ8uUMeR
# DATA Cl4FuicruTEzmedFF/KumT5aapZwyPk+xIyUY24cAcMCYSSCa0/cN7cV9Mba9dJj8P2dx2Ay2DndIuq6oTdl7e30wXJl/NXaNtKs
# DATA QDVCNM0gYxROonTG3NfeuzxiBhwlGAfJEWilwcw4TbVO/UmcyPgqfUUG12EAiWSEBa6kX64v1bM/rH5/52FV+S7CV6DXR1ED5agG
# DATA gVawNl1S1r0xXMYaLAoORbSFT8eBHAdNqfSto6MpQj0yEdUIE4EVpgYH6ExmCfPV06grzcz5uIq+t0PBnouh9c0LDa2a1h3AZJAE
# DATA J+ggvDthHA2thWoVXNN3KPQQBtgWSpUD2nvBOzaewYyGG0tDnv5iXvE45GfWstX2gH4SzFDnfCRU76fQEbIna9etJbxUi96sgPcT
# DATA RWhf/JhiJoHZD8nbR/00L4H55dnnp1+c/vH0q7Nf0uefQc8SspV/pD8/g47l2ef64jpZzG9O/0D///L067N/YLnLs79jUcw/iiQm
# DATA J/07uvJL1s/8mpUzvbNfnP09BDTPfsHqmJT26R/O/pGS+AX9/TW9k1LATT+jH35PP9M9/0ov+er0T2e/cjKZz0WgFNvSMFypYVFZ
# DATA HiedHkgsil1Yj6YHJf5+hM3uiKL2IVmnhFqOA45cBWaKYGKugYcoXH9U8d56OBsDvtBgisZCrhWgydiBt+pnvjEm/yU9EflzCpp2
# DATA DFWPGTetoLnSKNenoclGae7C1kJeU1cRwBXFTTLtKDa33+evHki7FmOQhF2lgGaUSlYQPZSdjSHO/AbQD1qGc6eeuUvbXYNyJq+S
# DATA 8mp5NMFUF6kZA1DD0zzkI2p92DEf6/feC4N0oZZvqcYWEIVidQW0HI2VJvacss6QN4/GoQpZJxwvJ4A0WIxX5TR3M8nNSKfY156W
# DATA ouZu5XCSmg4XXAcu0Fqbl4EDL8Vy6o1BgatHAjsBgQvhgJuDAWKXhVqw5TaftT51HTqcheJzoRGmZu1Ck5mi+KZmKM4q5xhBjLHS
# DATA 47QP0nBt8dKzYf7LBPj021AZEsvR8pXpg3DeR9x7VznOzONbiIEyl2bufyI4YYB9eWCNAkMN5deTFPlkTQ4P8MI35S0elFUcH/08
# DATA TXkfmcd7uASL6KAieSUUV+JRSq2TN0pw2Cowy2hOetNJbzrpzWuR3tzJ1+w0BboIaL7JKcBlZgBXNQFw0ptOetNJbzrpTSe96aQ3
# DATA nfSmk9500ptOetNJbzrpTSe96aQ3nfSmk9500ptOetNJbzrpTSe96aQ3nfSmk9500ptOetNJbzrpzWdGerPebAxa/mWlN1vD9rDz
# DATA HElvFhafdxLfpNQjcoteX2jGulyX/aWoG3azivUbwkPFv/itvH5hdzAMO6u1DE1Avz6q+c3Pyh2vWfP8mlerdvlPvVnuNDzCx+Vu
# DATA vdwst7vlmt/y/G657Xu1Nn2p5xuj1ek0u6G8I59nv+Fneab3ZXlu+VmWRVnUMoxmvRWuSlm2u16t2R51OuNyrUrZa3/Wpcy26mWf
# DATA fmh1yrVap9wuN5vlWqNbsJZa2A9rBc3DXisYBv46zcPGuqI0JPd9leO2JcLYsIqSt/FBp9/vrVFkrHW8ut/5rNMqN6gk9a5XpTJ1
# DATA vJpf/axMbVFvUAlrXkFaMQjbjdbavDU77SxvlLBVzV3LMqp5tchao99oXUKpkbueVmqUXmwpNVJe+t1dlBpzV6DU6IedcGApNQat
# DATA QXuQKTW2B/4gsJQaa81+p37tSo3Y217eBmnI4VoxLsHG5iGNZGxRQpRyWCvMiBudb3v4l6CGx3AjS0L7W2uJUX5lOLlj1N+38rd2
# DATA LsEpglDYjvlXcTfPQTQ0PbQAeC4Uqtr9YsKKEv7KRCELddKkOqF/6/JvbrWq0TSyke3mt9cqPApYpDLLnC9bLrUWsNZLOG6UajzX
# DATA GDSeXG8FUim+3Xw7p1NoGp7FFiZDTgfS6UA6HUinA+l0IJ0OpNOBdDqQTgfS6UA6HUinA+l0IIcBOvedWln0FGXTMcQfCc1oycf7
# DATA +rz7SajimSz3uKfkInEBT0hSMNW3sdFvr8aSjP2JaD/mElFzVSsVuXJ+MkIiC/JkdZxejtp7syjsh/o0Is7IIX7YQ3vkdSCzkzfu
# DATA dLg7Hb7z6fDiES13UNwdFN/Ou/3MHCC/Hz2ULlQi/zRdYsk/kkOWtvCNOfJokaaiy4zlUCeefbB66hlHQXnkVWenh0hFTmamwTi8
# DATA IH22YbWU0CN3cbo5niA0ap/zdszZuzBn844SNkV82Hwfxkvc9iP6u4Uzm5ziXOQPP5CPzwNftqmDC5JEvr6ZJFLVphBEvo5TnEMc
# DATA 64ZTyvggsVnGI+ROpoLz4DidD11WmvIsQeA5joZygjmeswpEyq4JISgk4w1DsqMxABFNWGI5eMwl0YooT8KdedkqeWPHKnlLc4KS
# DATA T9YV8nowBq8Ac/Vydqkz8QVz5lqWcJhW1BsiukxPo6Z4gYTnddCcI9eMP9QFCf1FcjIfiU2vomJ0P7hgvfxoc71Ij1KWshgwMsls
# DATA ZBokNCf1pjSn9TDOsDAoqFuxIAGagUz8B4iGTSqcikIZCAlS1hGhzzOM98dLDW6eoo381x1t5IN4wRwWP1kcZfWh2aZnmn06ngyx
# DATA aQQyDTQIzDC9QodgNSMlYzQgqEHOrE8VNx7FC5x4q3gfYULA3ArMlCC47mgc/NQQdTwh+2w2FF6wfj7Ywj2rB1WpIZpfezN9SWro
# DATA gyQ+hg1QmWl2cxQa6VjeJEdGEyz6YOG4N/UWUxRXjzAgCGZBVMgyjcG8D6poXlx+iv3mwx37DRu1Ym6xJGuZkWESL8A+vgBTxVjA
# DATA Q8JnZBHvhyrWYKBHFjAtRzKUMiyziXgDMRcar4v1cbNUti8LQ0MGs90k3E3Cd56Euxn3Cz7j3jiZfqYp23gfi9nRIqqsvKvl7m3q
# DATA 0MUW1vsvUVyzra4jWymtzaFyIRjztyL92cq+SDGYfoydQ/Ky5bSvc6JOGt/9wcq2Sj3JX2WXsx7jL1yanH8f55S9ID7BWi/MODYg
# DATA 86QJvI4vZA/x0Wl2N88ob93zROe0I7GtZ7ZUifnmgIPZQLUFqP3nb/5Jwwh+5cgXKjtBkN48HI956qKEJoTR63vAn6l3JCgrmLNa
# DATA xAAsbDRjGS0mPd1cgZeMlvPRRKFZBqw8NziK5GdBfkxGhmkzSM0szi+P9zyCpEtRI5eotpIwI5wzbIB6BVpkhjLpipMgWeHUzTco
# DATA ixoZ4MiKVS8hrZaVjENtDrXtjNpW7M2tnbi1k0sgto3g8DrJd1mgaah49JnMHXXNC/E5Dt6nTwi/DQjgnJ9nr7WsLJ0IVmRsOchd
# DATA y61pyFI/XX6bxl8++81XvL3+5Dyhe/2oGc7MBbPCIAdEipLxtbzQvS0ZX63UNq+/qA0Fdmbl0i65NQ+b7GZXTH67V5ldtfGCfn9P
# DATA 8//O43nOJPa+fV62TSIm29mVc6q5auW7vjXbCr6aBTPZlcqrXGLyIW/xMF0htSSiYGF3b8uZYJVntT3ZDqpll2T8iUSqaka+W4HY
# DATA W5LEE4o/CbZiKa1sCLBZqX+Ymv0l6HwG3L4nwVTD1MySwyejaBxm40QEtto59uokTHlrVjqoN4cZeTPTA6sVTkBc2bgiW98I6hZM
# DATA QO+08gZKqs+MBpo7GEOqNfZQqRYTuh/bg7N0mE+6H0zBHTyjAkQ4pxgkM17o5cgxpMgRrjwZhQLgs4ELJQPRNI9rvLBFoKPiKTE7
# DATA lNAQTaeLGQ09ij84Ty59i+v9ZUHPlggXz9F5DmHrcP2GNbi+PPu56F1BOeub039V0lwQ54IW1xerClz/Qrd9BYEukdY6/TcrHfrE
# DATA Alt/oHu0yNafzn51+r+NStfpF3TjV/yu3539N1bowkkH7/S3p1+e/hsZTTB2glvPBf5ncG9t3YBUYBJD3nWCcYLtzeAYVmpNQU9O
# DATA QxKz99HIOBXW7xPmDZelC027XVK6oUfo7KOgh3FKZuvChs02A7LzXogZwjaxrY/pLpMhJ7WVg/7ZyHDTaluFVrk+rS1R+zb6T7wl
# DATA 23qrdedPUmpufWPewK5SYisQYSstrqAWCKUwTl7rnOa6cmmtDwICnfiZct2slqrVKnsNqgAaoireB+RADOphBQuedI2CGdaC9c7/
# DATA edA7RCZFjjo1IhRorvAhOQKcLShqaJ1rbpthSr7zPC3xrHML4HSznHu/aveuNbMu7tVfjmDeDXr0q3boO/nznd35jXhzscZc0e0Y
# DATA 3bPUh65DIytXcJb4SZVmu11MmnQHqVo0G2DRrAdkHmAncYkKGkHShzpNREUYR9CSmg70a4dBNEa8sh9Aq4i1hfLFgrcNTEVPyMHp
# DATA BeZoms5QJIRIqYfsqpaVpcycAam8j/LPKk28FX1ENofwCl3kM+V82pzjG1Os8PEcdsEKUbNAArDxgCWzBBak5qw4lej+ksDbQ0TK
# DATA okGgTrKHAgzDFPsQo3SEdcwAUY2+6K6gXNEQGxD7o3ASeLzznVW4ZuyLnJSWk9JyUlrXKKV1rg/aaaqzI3y+uVnAZSYBVzAHcNJZ
# DATA TjrLSWc56SwnneWks5x0lpPOctJZTjrLSWc56SwnneWks5x0lpPOctJZTjrLSWc56SwnneWks5x0lpPOctJZTjrLSWc56axnRjrL
# DATA bzSqzUtLZzWG7WH7OZLOyq067yScxRXLeelyxYk0U7WWo6No1Tr5Cq93u5trvFrvNlaFnLo+S1KppCxxqXa10+321olL1SWRfpQw
# DATA BZV6WcvSlqpzPvnAXCevJjXo1tutdc83mzs93+11W711z3cauzzfCXvtoFashInfqHu+3yqTYTe7bN7+pF5rlmt+zeNrZblWrtXq
# DATA 5VqjXW63vVqnZifNG0YL8lydQWfQXVeDLBdWsPx212vUa2TweLVXHXWrheRM3a0k172EBBZ3IS2BJb3RksCqt1q9tn8ZCaxq2A0D
# DATA SwLLp4TamQSWP6gOGpkElt9p1Vrd65fAoplQmX7fadLu++Qr83GrnKcRj6dT9PiAnNF90hhOgU9dYJ1AokMr6xLxFuNHhZCJ5QNW
# DATA 7g4KsN9A8Y6C4tkD2msX54Hr5nw6StjhKKGsDiJOuGaxrZUvRH4hQOaInj3xUUAue8K4wTUrdkUZrrURH22o+QjDJtEuEzxW2UHc
# DATA 2Jp+8fdz6in/ohaKw3HF3NaTzc8bP33OazZM4TbLehkD30mOa5vxbp7WF4x5nU0uxudOLjkLTufL6Xw5nS+n8+V0vpzOl9P5cjpf
# DATA TufL6Xw5nS+n8/WS6XzBFtQJ+XBwaKt+zbFkyhWB0t0RW48XST+EgbBVHUZDBpmqY95tVgF45iOIFbyVJDHy+KZCXuheBHlojE6O
# DATA ZEw2r71TANPWnIAhbAmTi5Kof2FbI7fDvmiOmUToOw0Vn7zCuEbgufd2dvSfcPQyXTMW7B8+Zoz+KMsNtloOoylVh1I1YxpRxftw
# DATA bCX/BgYf6q4IqZZwjnESyBkqbnW8tYc9yjS/5BdZ+VOEujTU4CTU+7HBp94Jziwq9Em/cQbJrLn2cWqnrH+kX17bhju4Dal9snLd
# DATA yUq2/yiXGSGjMnnQJI3qTTgNiHwI6j98bMD8J6+YxCvIG73VXHiVxiqosNE16u3ZMchbcqOuDT57VCyvKq4xtq39hcu5rvF2S4Ym
# DATA c3g9JcR4WepsTzB0f56Macr3t38rX7EZkL7uf+c78p0epTr95JW3WOLhlf1HG5C3At00FKbz+4zY96RRHcW9Y1O4FJuCY1F4sVkU
# DATA Lspu/1TZFUwAVkokZH0Wk/s8gLndfV/TcHNJ+SDrAtSW0eaCvKnP7mfMA5JLPLTtwfvcb3mbFxaFNj6Vqw4BC1bfy566hZxqHkI+
# DATA GruR4N4oMSkqBOrV28ntnzmyiefgcDX/94qVE/KkGFetm1DkGlmrmnBRlqyPk0hBt2jKWo2E3QBmDEuW4QFh5rIUCPgERGaThXA4
# DATA LDlOXTIE+mKMynjYUOAlU2G0tzg9wHEQMKKPh3MWV0pCDqOzApcS3GKg7/HCIPONT8OHHONVzBrn6hi9GOfkTQoO3DlwtxO4KzDl
# DATA OM4sx5l1AVS3ETpeF5fWO0LYRIat5vIqiMBmnin73DRj402Q3KvIgq5cXfTbeieGZhzXt4E1XSJluMzBshzBOlXkeMwRbRZAwFox
# DATA e7fvIMR0iDFNPh2oCwpRy7eS/OGwuLrtx7WSX6p/Sk5R52gDpbwKqtG73uFPbLJ5CWJzixlbs4dWFIB9lmw4iT3eSrJFeLghwBu6
# DATA h4U7V4SCN5LJmxhWZjrPL488pjxCL6Uw0jqKs4UhOJtJrykpCrP/GhwH92WIVWxmUFjRYVB0E1UPzPd2Ms1zoQlrVgCRFjskp/ix
# DATA yGGC9EwkksZLFQg13R0MV0LARU+f4HQXu07mnLLCfxXPNBc8ImHkRX++UCpM42iCi7zRCIRVIIljtQtwd6U6KwVDyKYiNkzOphbS
# DATA WvnQKeaWeoXfhA7VnM9Yzvm08y8GQs3cjIOoDqLuBFFtLOIAqgOoW4Hn0yZ7fT/XSaZwdPNokoky3ZdlUiZALVkqgFI67y1NgwiC
# DATA RRzf4eqi39FVBjH7avByMltocET5wpaz6dLwQe7I4MrZNbkRJSiyAhA6CiCgzkr9PmR+Swwea6J16sTxGqQqexRgYPxJqQMpJKN/
# DATA zMCVucLUE5CcDzkdlTvZc2OGpc1aRWbjA4v+yOc8rrTuMEOi/dQKZMTOAXhHDIxyX7QNYaJH6ljy5rssHluRcTRft6QcptERl/1N
# DATA /rQFu+a1wWUngQ1YlJr5JtiYa2PsrpbOegkBdl0bFxRgf/R4swK7VKwosGMSF2qNdBW0X2ol9o+wZZRKnixS2e7FFjhl7lRFpIs5
# DATA EJQ59Qp0hE0YATZQeL0FAV3FmBr1K96bEROsLpho15tEKc8eZa8LtiuxiihvApFr3Ft5ZViUGCBBRK9LlD7bE0vbFyzoghX8n//w
# DATA h801nLNGqWimdE1CIf5FXDXqR3Mjec+/ZOpLzH1LoFq4VOOZPnU/J2tLmMcXh1fnkeDze0M+FE5zg0kvOlpA91GFfkt6uBOpKFF/
# DATA DAjsM4VvNODfZMJ+FTV6SVudpLvZ6vvBREwBVNZZ1Ym1YIoDBlvZ5yustuCpHodzSGLJ7ibztMcyHhi9WOhjCWlZUeuaghkQHYLQ
# DATA H2WHRk9qCrVBwXSQp29+f30h4xOtM849leKzRbgIdf29ixkcJm00gc6YmE+CiIM5fEEdNw8hAP2mdEhekxDDSTND5YRR9UMcLeD6
# DATA pAqcIoTECc3lKcj0hlBRJFeJRrsS0zND+wUr8p0ttqechNRhcYXSmyfBMfnNEyqDrswP1VGCkSLIDsQsE8Iw4SBVoIBGuemcheOQ
# DATA FnCJzE+oI0/NyKBG1QmNGinPJSNQPFrLqpm43DxSdO4hzX81Czew31Ot1492rdePWIHPWq7C+casd6vlsCQ8wn5wOSBCBUmVy4C3
# DATA ydjrDeV5yrGKDBmGwyHXsD0OBL2UyatphsbhHblHmTNGU0F9EQbbn8hu1kKF5kGC7Fm0QYK5ItVDuFbvLtQTOw62qF1/NBD1RzH4
# DATA swLES6kldUO8FAtvtowetURoK+j98+k3Z393+uXp/z7909mvoXt39jNI4tF/vzn97dmvRBrvd6dfnH1++hX+nv7p9KuzX68q6tnp
# DATA sFbez1iND89+c/ZLPHX6NV1kvT2R3qO/f/Toli/P/oGe+/PZzyGnhxz0kvCkbKT3vj77Bf39NX5mxb0/Omm95yFaI5Zm683LlPNB
# DATA hF46lW3BUGz4oYnNCPM94BghhgGYfhgpyPoGfn+gt5MkYT+aKcyVLjAecW+fxEzWv1VJ7w3Jl9WBnJieHaVB7dy0jt5qm1yflJ6Y
# DATA TraS+KGYklCeFG/GSGStOYYn16KWzTuqZ+rQBVWFTBjxtkk4XTg9vR3a7Mol9QTW81jOQw+izBI36xGA0KOb4Hkexj7KhiUy1/hE
# DATA ifpohXPmWRPpXz50gEaLJhOc0YGYEDW2ESO+kP1tkQEudqqnJbF3fiGcxp7z80/o57Wk3qXc+0uyAHMjrv0aPPtOjv0ifv1m3LqY
# DATA ZLEGLGm9p9l1rkNJr1hUvSgiIdWA6SYLHjG1XSLyv+ITSyKKJYuzssYqTBbH4Tye8TNhygfaY4JL81E8SHeRyfsQdSjLWMUcUfUi
# DATA QsAbd6n4kwgbTGJCZdizJY4+Mxd6Z5AuEgiDBUwwSpXM8fySDtsnIfoPl2jJLSM8OKIEiMAKK9VpY0iDsch99RGs1npmTg3PqeE5
# DATA NbxrVMPbxXvsNFfZFezeKG6/DGy/CtTuVPGcKp5TxXOqeE4Vz6niOVU8p4rnVPGcKp5TxXOqeE4Vz6niOVU8p4rnVPGcKp5TxXOq
# DATA eE4Vz6niOVU8p4rnVPGcKp5TxXOqeM+MKl6z5ffq7cuq4g2H3XDwHKniFVeedxLGy6m+1buWaly9Wjeqb7V2O68bN+x3uqpuKIMR
# DATA eVaTRD1LotGoZm3ji9qeHJ7yu7n02g2/X++vNJTfrHm+74/8dvW41mh8Vm553Vq5Vm96XZ/+VMsdfCl3/TUttyrN1/QptWZ11Gh9
# DATA 1m577Vq5QXZQa5yjOmcSW5GJ89trK6BjKfdR5i3jrDezCqjn3vutRt9v1asrWa63ql6tWfusTGVtkLWU27VJs0F5/6zsd/WVSxeg
# DATA 5l9C6I57hRa6kw5mCd21G/V6o7GD0N1g2MoL3QWDbr+RCd21W81uq2mE7gbtfrVnCd21a/Vao30DQnfoUuXteMNj92LdWtSH+15I
# DATA o0AUlCThwmLeilRcnRfMsuWyfNIKt6wEqXQNrQQiC/F+O611EfgLOVWPY29VBk7qGbUEtrboJqy6mkkDy/MSciptka5bv1WgqGi3
# DATA KrO2tmaM49OrX9VtanA7WMF1QREn7eak3Zy0m5N2c9JuTtrNSbs5aTcn7eak3Zy0m5N2e8mk3WwxNyk2H9i6I0JqA5xye2X/u/KN
# DATA lxxZlktJnsXzYCz3o0e9+l4w///Ze9smN44r39Ov9SlqZsLBbhMAUQAKD6KauhStpxlJ5iVpa+9aWkcBKDRKBFAQCuhmW1aEbN+5
# DATA MxPjWEfsTsRG3Li7Exu7EftmX2js0bUsW5oX+wW6v8J8kj3/czKzsvDUQD+TTNkkgUJVVj7nyZOZ/1+/xDPJHb64e5tyAMdR6T3K
# DATA iTaGxsxszLfv5N5xR77Rjyn3ItPkLWzH2/HtUD6Uw2RWIPPvnAuGn104cqYJYjIFNEc63CFqd4h62SHquWM+7ji1O0697XHqNcK3
# DATA l3XMWloB28HQa5dVVnPM+hqFPK6CutBVx7NVzcBXb2d/V0na6mY3YgdGJgCvnsr6JvU9YxbkWQzDmAXoAoVtYN+/LDphiwWvRZX8
# DATA 1cK3Mp5CitkMaygGHKqW/D8luvp5E19zwUTYry+LcNOKcGXz+PKgCkobx4OjSVdOiaR6KNPtVd9zHIiFGPpWDJt2BPPRW8l7eKBa
# DATA VGREg55f3MMDtvJ4GGOAFyYn+kDyuz2obKIP4WP4KQ90aHspmSXjAvs0qZUO4PUfHHlQ0kQli8HLE6NIvPVC55Jax+fGqRmqELsU
# DATA BAUIM6evA+wkMHpUSPo4OPMnuCZH6RTr7jylYgmmIVvElggAToOzAiMvo3ZxksyTtZu7thgATDb0fmkyjHRH9B7NXg4wQ+ozAIPb
# DATA dwe7g1WCEO2srzkd0PDiHCx2kFhnya63ZJ3d+oLbrdtCYa9dHogXzK2F4EWjb5CTBGTqT8qi24p/0OZjpDBF1jJUr11V6DlR4LgM
# DATA bOqCAtJFk1OXqEkth6dupoQ4V/+Q1TZNgUWk35ggrWpYZ9X2TEGa9/ToidAsFTiV5qeyLRZhntU9ykm6hB42SsyGyj5DBaMPaaQM
# DATA JQQmNSlvoCh08lt8gzFK5iW4Oc6PWOxVohxRFusYv2smajHPASmqomc0jScFVmbn2GhV9pyFphXvbXwAG6QIiqwAHMFYE+2HWJhb
# DATA H+vHgK6oWPM2pairI/6mlrjq0uwWsaEkcO4VeMpX8I6wWVZUndBjTJP9CCpWJc8yqhNWFh16DCpQ1JdV0dUvXIzxSyRgY/dJztJ0
# DATA luYySzM3TjmPqfOYnmagXr8wpcQgVcqKkyQZskodN4hMnnIwkKayVCSxpOp5QZwVBRmMoDuHZoT1aaaCsWfFk9U71a54GXE7Cthb
# DATA bCUodUdpk2q5kcNEzzdm7CZcwOEAGxhEINtBwTaBgonFZZtWq+40fm6mu+gvq+/XKp2cq+rz6ru1jGfe/Lj5GLEs/7bkuPiv+vXV
# DATA KBddGIJy+dEoos5kzK7FIo4sassQ6xt+4O3bKxmVWpkuKDfih5EikNEUBFvlBkcFstux97dN9aKHr1OMlwgZe0hSrHnIqY6UewgY
# DATA W4dh2hctVW2h06XBIL0IDs6V5N+Tw4Tzr0vj1Dife9VyPvdqTSv3HvNCDZLNfa3KJCiWAug8ZTlKkcaUu8QvPIiAL8JmXU8dwhWh
# DATA 0gvIrVwb3D7DgtUZZjVoybO3qU+l2L014ansWCYwWb5V5mpdtRFY+TaFKcXLZGw4xaPZFEMOREsH+YkVjxgM66GaR7MrRcEzk7AD
# DATA 7Ggc3IC8q2+Rdw9QBSYiK5GtD+ayb67aVSvluewr8FSaTdR9KYqU5qmilApin7RG7EfvTsJDbOXVSwOsN5stDZwnz+w+fMsse391
# DATA fmWjgUL4JU9DbV3rTHqLORXCjQC6T+iFB2RzGDOdLNyn1PAGCu3UZdXhYdJlkp/Xxzqw90iEgplphStm+cSsyqQ00FOusyYvWvRF
# DATA ZJs9mG1d0yqrMy4bGCXjjGMgb6DpPHyMq8rrMvL8JtWwrs6r0KvWec8QVVRsC2QXAk2XlCNGbDfGyHNdS7z9Waz4XsyNVd4bNht5
# DATA y/lNRXi9KA6JDOPVi6eQmLU5Xv/38dcnvzr+9vgrMLa+9o7/9fh3x18f//fjrxi99dUisOt/p5/+5fg7MLZO/h63eILkOv634z/R
# DATA T9+c/PLkHwsIh8KksL6l3/7onfwdfirSHV/T77/iN319/C29+auTLxgPBmSXIoD9ir7+kQKknxyz63lwqWRQP3SZQ5sHJH1IGsMH
# DATA Sk1S4wIns86U1e+lQ6EMi6YCXzzA9C8eigtS2i1cqD2cPgcHAAol/BQ4jLwRlbd7dpRGfhIO1mK83sTKeDc8MjF1HC/b16I6iKsG
# DATA eS0plcsjealamC0ZPVbVchBTPCdH8/dLbdQ3v5urpBcJ84LLUMVEtPBlZ36k4+WAXpsV3YUzvR5HGeggY0FMAEnVXZahcnDJeSl6
# DATA G+wFEhlhhiqYU8Tw/Bzha8l7J+7q2TH1bjK9FueUSukC2ev0yrjanllsZdeF9jo9FQ7t5cyBizcHNO3rbFbAS7HaclUWwGUYABuN
# DATA /1sO/1cz+kvFXMgFC/p1wxrVZXDAFpIPqCnWhlLmvK9PWYFrIFSvOAnz6Xx3qrZG8BYIFgmJw4l5kw6KUy4LTihO5TrYiAz2hH29
# DATA 8AdhA04K11s0CQcFZcnRgBZ3Zyi+qMvFCGNtQjWE15C7GeaJI6xNAbNjBOYBBSouDzinqI3DNROPipTFDGL3yLqYxqNIO6p4+Qyh
# DATA YxkaZktBbBZ6sdghBgTlKGGOEuYoYZdHCdtwyNloDrSp6Xy104CzzAIuYhLgSGGOFOZIYY4U5khhjhTmSGGOFOZIYY4U5khhjhTm
# DATA SGGOFOZIYY4U5khhjhTmSGGOFOZIYY4U5khhjhTmSGGOFOZIYY4UdmNIYbV2tcs/n4kU1ugFvfZzRApbWHreCBVm54sfeFW/2Q/q
# DATA rTnaVJ16x2a0jDZVbUoOcRlJGdRYkVJIWb6fU+qZL7uKbxdePZf/5p250IOWf4mht+pZ4LVWLnBJVRa4X63bELBc4K1es93uzQde
# DATA D1oXHnoO9FYTFptAyvx6BnoLmrkAoiAMm9WFZkGPe77fPKgFg0rT8xunEMhW14nGGQBk3Ng0gEzabQ5AFoSt+gYAstwVAMiCbqdX
# DATA zgBk9U4QNcsGQNbpdSrdyAKQBbVOq3XpADLdQNfCp0p+oClkufvN6KgXCIJNaGP5IDRvLOvHdU4tODKtR9tYlFnyzKbLAqW6skAq
# DATA tuOhUlqyJuyzQZR7c86jIJYBnuP5i/Em+QHZCTCplngkK8YjKZkyv8yyZKEvWHhB5a6ea1Hv7Wd2yVz0m2zPLeOitVqtPA0Nq8yr
# DATA KWW5civMlcUaayd/45zvwbgPHYbMYcgchsxhyByGzGHIHIbMYcgchsxhyByGzGHIXjIMGeoChdIdRIWIl4m6e+UCO93505jM7ijd
# DATA ++nHBThUD6I9tmAL6Ggf4qc9VMm7pkLz6TJYR5Od3c/i3o48tPuZDppaKEyQcNSJSiOyUHeL6lV37eDvsqqzPrixI9HbvYuu4KNb
# DATA T7JjbF3BiX1uzXGwj1C/X0oRxz7WvBfpp6coqazkQRPjyY7qraBPLOmnBIy6t/fGavd++gMYdncpfQj8Nfpt9zN+em98l89kUJzo
# DATA x7/gaxSPpanJJdhk/V2T4Xel1mFCz40+q2GU528pfWfKe4WE0yd/jPKz9wSHpPLnLycUfSZ4UH7EiWSf2PJ3P1/9Oia9daJ4sLND
# DATA SS0izbt32LQF5E1lCcWEkmzqBTUkTn2J3bi7n2UVxroscbfvo4yzuXhZDVKxRK5KDqmxYPezLMNQdCjOmLIxfk2R81jSDemMb9/W
# DATA N5fGMzJNPlMxf1XuxCk7uq/AEaGJ9Yc4dffvX/yTOtMIbF5829+lLoYisRB80d9dEzaOR9phP8JxSV7+WAz986wufK7qCE8mdZtc
# DATA rMrqgbu52n9X6tkeZrC66lk3FCpBOd+iJrORSAkLoY+rA7cyuvD6OgM3a/PqqQnOkJ72FJev3V1YNT/Lgbl+Zl2TeASV1aw9qEQh
# DATA KjpJZg64JFp8BiUe0HzI9Km6BprHZKzYzUWagj2MRzRdXBYoVtLooWgukxwzxulMnFFnwulLvPj6EtuSZG6C7gSvrOT89etxMu/j
# DATA EDyIHBBf1Qenw328apoMkwnNzNYyZW6iaMXzc4T7MkgzixobF42aWSZickbWjJdbIpIqzSts9/yylgYWzKaRE6OXqVsg4Cn1JBP5
# DATA sIXen5JVVhDXk2jZI/LG8pbVvGSMWSTgesJ66M8mU5b6itV7xzTyj0Q/IVFSH0bEfo3Qx2nKoy/QEf1cw3EmlDOhNjSh5vpXJ9rl
# DATA RLus4Xel8XUTxLzemMVgauVlq4yU19uiC2U3JYw84yhBQzvsJ7kRShACegArefchYoOiY02dUObCCj4WPaXmGA7iHhRvILoN54NI
# DATA SI2iqKsxY9vyU0xEFfBByWlDWr2wREnLwVM2gacMEyk61rtXn9cBUSbsRhMJfPm8+m7s9hFu9gP+tPpObe4ovhB/fh7QKXbubamS
# DATA 34ThuFonPyuLHMuCvXpaHJ9nRdnIhvFrksz2+1lj+IRh7yzhoXFJsxEZj6xFlW2YRns+SGLWtuqweejpE/SwGmcsNjdm+V4YmxSH
# DATA /Wh6EZSBc+RfsF3+/TBKn3rsbLfQAtDGVXAnk16WjBNXeMo8Q9t0OAwHTymvtHwgh4fbZgNguhnV6EUjLgMWb8MpCK87m2hxXRqk
# DATA LoZpkTXDbeEMlfX5lrVqybc3aIyXfX/M1JnFpvYp24rqXBStFDLE6tEILAvJS5amk8WEVNG7onRa8v6GgRhRpz+KP51FRkGRKilN
# DATA 6MBKmPYx7eiHXBORr1NVcS8gN7Nuatu8PKUO6l5PcvJDqjusgqilmg2G1GQSpZGrEFuoCjVqkPBk4XaeQgpyzpRVuRey7KJC/g0i
# DATA NcnkbFcackbUu5cfhq+rBde3a8FvhAO2I9RUIbJZNDAOOEPS2RgTMEpgOGkfqblBR3QWZadzyeOVGuQuy5FPFNuNcq0XRRBRxFSL
# DATA LIooHUedmImwon45OWI9QzMJH0WHF5GD9ti3bQUsr8/CbChVsBVUrom5qCm4NO0acteGzl6Resw0rBOCykMZdUgGNkx17KDw+mQR
# DATA on4hy1gFlIUPqVJDB/IAW8XUHpsbC1V5gVwbWRDOr+H8Ghv6NfI1zbk1nFvjjGtCK10gl6ZRrqpsjv4KU5yqufFuXDsrY513g5mM
# DATA Kzn2vNGblzmw+1udXNTXzKSXdzXYI6e5ome9nEvZ+UjsDKFvSa8npkHYFbsg55DgXS30M9tIptfZUdtTdpVfRLfwEW/oxyskUupp
# DATA 0zPq72aeX5XjmxgGJmTck/HCZ+5wcRg+kzvKck4uGvPRvNW+E94kwymxynTjqKqnTVT1dxPVyqlR9ZsbR1W2/SCy/Om0uOnbs9iZ
# DATA KyZ+tWXR863oVdbETq0KGn+WnAvg6R94e3d4n+KQTGy5kc2PyfDeayKtkGUhjoXYdTC7lKtzYxrcp3Ic944EkVVk45ux2oe5tMKB
# DATA IyYRTQa7lqmdU/j/T2SbdvQElSbmPYySBqQjU4bDkIZ3wHbG9CgZaJiBKSpQNovVQEpFJ1STLaGkmr2/FtISQ3IyKDLMknds0Vu6
# DATA 4GEmQhOFF6XgdeOf/zzGkMLuldEshSB/ekS2bzJMMy+qHbN+NBifsnA8V6rZ4rHtV82WgSX/Zc8WPf4QH7ISP1NgspVLGmU0taqP
# DATA 2LBcYi+HVW6xDmcTsonJpLNph/+N4YVfgTaYZxCe/AZ/L9IO/+vxl8wj/NPxd8e/907+88mvj789/ubkv9CT39EnxS1kxiGIhRI4
# DATA h+wxEPFLYBRPvqAbfnfyD/TQN7jtu+N/pXD0k78//g64xK8Zg0hBOubh8zDDMNUrm1hwhQfxBDlKzxSUv5I7HI3EYOEkQ3eWCJNF
# DATA 9JBKUWgEMKwMwYN6Um30jOOoQ7PxdXDDR3obAw0AjFZzaENrMqEL7KrhhgulcnloQ1VH9G3gbGjiDv+ycD+2r1gd7uOkp/a0XDja
# DATA kCOQAxvGKVd2hzXcrNguHGv45rPxAL1MqJ0hw6Q7G4QgrydT1uwpeR+i7+e+K9vnxYtf2BhPz5r9TxSH2ZB7ylS2QcGFkkxDvZYV
# DATA jgQdswA0PL0KrrZa5lvWdeEMT0+Dwxm6kf4cI73mFp5lgH85PIVXNrhf/Ni+0dC+5ch+NQO7VMu5PLCYhdfVci4DTjiXSqwAgASk
# DATA OH9xx0qsPuc4n6BQXJoKKgfamt5EnaJ4ePO1bCvWEt2wkkbsFZ3Ptw2JhMbLmsUunSYdXnHk8Vij4pgfx7WkS3PtUWqiH80miRcO
# DATA Gf/GQ35EZkPcibE0nrMJchZA9AwHixF4N4I3Su2oVmuFZD1Qcb4fhSkixLZdZwpXjBiJ7NURSp2srauibs+OpH45WqGjFTpa4WXR
# DATA Cjccajaa2mxqGV+ljX8WE/8iLHzHKnSsQscqdKxCxyp0rELHKnSsQscqdKxCxyp0rELHKnSsQscqdKxCxyp0rELHKnSsQscqdKxC
# DATA xyp0rELHKnSsQscqdKzCG8MqDPxaLeickVUYdXt+1HiOWIVzC89bkwoD36v65YNiq/Wp3yhWG14joL/71aDyaa3lVbx6xas2Dlqt
# DATA XC51/Ha105vH2FFY9aUYu9oC2VBO+gnAr5UH+AVVf47gV2tmZS3H1jKCX9SMws4iONHiAzaDXPCVaisffKu6MnSTzFzotXKwJvTg
# DATA TKHbJdL0vVqtcVBrDalrLdZaB7XWxjntL8IIG74X+I1+PQjmQukEnXa7sxRFuT12UNqNxg5KE7Swg/Vu0Gx0T8UOhr12r57DDnbp
# DATA 727Fwg5260EjMNjBdqdTa9cs7GAlqDWrl44dNNvUIPy/v9F8fQ23T+xbb8Eu0ub43NvMQKmmXm9H1N3EYUHitxRgGKiVuMoCrQ8L
# DATA iwsvmHO720ajLpD8vJvMPc+HHeDV5Y8dJlunG+dQoE0nZIoYufmg7oXzhoqFDcxH1t5coEd0texVXubtlcWUfNIq8H3yX+qPPeNe
# DATA Txycy9bCfJ6sMVvWJpntCQccdMBBBxx0wEEHHHTAQQccdMBBBxx0wEEHHHTAwZcMOGjz3STZ4sUQUhofFUf0d3/QLN+ulAs0s1Q/
# DATA HXIR7sqUTWO+3pRDMnzQDY3sNv8KLl1niIAj7//737xWGd+6UTQufUT/jUBbo3Dv7ZVf/+jWh6ylzufoeKEGgdCPEkSJpzwUYQnL
# DATA HL5BXLz2Ee5lOl7YThHirnkKn/hd79pH2SR1XpRO4UeOXvX+/Vf/LyKzkPadaqV8W66yuCe6BgSpUWYOIebOdp92ttud6X7Rz3Rv
# DATA Swq7CWe951xs6zFh76FpmCdK3vuo9ra2y1I42LWeDn9+jkZeBgVs/jD7RTPAFiUBzkoAy/tr9Vn995jaJRVBXtOLjK7ND+F6DL1u
# DATA Qj+kh3xG+yGckKhaLAXUD+NJyXscT9n9pAXfpQKKcPlsLMeTVeHmju+HmZTRGKKNSY/PImeiOXMKNwvl/DSCqRwauR3YRFevdHNN
# DATA p2CtFuSMIWcMzRtDCz2qE71xojenmVE3QwznodRXJlp0E4O/+CRpG0WcR0a7gZphvD9S5C+loabwkRMaFjoQt+jhZlGSSEPgV+Ee
# DATA 1Xgc3pDP8h2iQwM35MDWblmimbIx+OsJVGfgH8uUbGweDPsuRLXD4b42w31RUqBPopI+5VazGvbFbkeRheaPq+/l7bncszzhT88D
# DATA vMvKiy25K4/X8JN0rgpx5QFaBZWu2FYCXHlymIhYUzKDYEwIORaBrAzRUrREImp4yF4okWUS85DGtQN4kX8OeZbJMK9eJCpFZPsl
# DATA 2XgXQhCGakcoGvU9NpT1mVNpNGp2sFzYeVEA2iy8iU2SJdDkmJZywNiABWXOGHrAEoQ+H//qzCX3aOOSeyQHzMVK10X3HmwRdIQh
# DATA swGoOPaV+nfKpK9ozOo4iiWUR4eh+FjSR9S+qQhkknpf8xnhMVT7org3HURTBRaYqLik42R6/iLLpezqyizrTbYssx+to5WpfknK
# DATA 7EcQIEI+thOKkA2IYmkivY6iBc32hZFFuUudOC4mPbJGDE+rFx2K5pQe3KYiCY87ZXGHS/qQ6W/MXDGNjku/PUuPzl9a+TQ9B8X1
# DATA wcbF9UEIcDsvZlBfn/Go0r5o6ZvGQL3ePvzhT6MjsfbbIRS0vH4ylIaFycGIQ2ONupFHBTUBLQyoHPCq2AHfi58JPo6hCVlhzgu/
# DATA nb/Q8im7skLLRuEty+zJ6jLT47nqFUU5ENey8hJ/BPbhYxigJpQKK3AgjhiWR+6ocYK9cd59Lt8e47uoE4IIGcY9sTxxbMobz/jw
# DATA HIsnjIB2uYB+L4v7zS+RyqYl8kGklOswfEzVT4pwKeeDIj3ASHMSa0OE+hKPj3ehBRyJIKGAAVWr4f6NZ9YIAGY3D2Vxqo0UlK7o
# DATA 311Am1lMyJmK6WoJc+fCmLwMfjYrCOdoc462eUebXaWcj8352M642LjSJ3dJgtMyJZeZHkZAVG7YmMbFdo1Qg0siz+U8WXrvCex9
# DATA 3mSN5acm75vhmbD6/RTQWRaK6a6sSxk17jTUWX1DDtuh9pYZcBfPC9SuvZ3O8FTAnQSQAe7UdwtwtxQb58tlDY4rbwy5k908cBfi
# DATA gzDGhIIMlWLOqzkHonog8x7qEBZ8do0yY7+wrd07xEIm7y9qlFd7+XyfH3kSPUNP1LWeol/WPFbjx96hu4/sZ2rlNW7ClYg6bZpi
# DATA Ny1ZatPnF1Jnu+4O+xSK9wlZnqPoqGRLPitdZ+kE4BA6TDyfW1o4UbA4vWFtTNMkZbpj1Zk6C4oTplc8cFPQxh0vDg3uW8Rjr9z9
# DATA Wl2bX6y2nXkMuKQCq1bKXO+sFk591EzDL9We3E6+pkJvWsmwUyhahb1AFv4z6fpGFMeBTBVZNXs8mwD0LgvbScr6qZZA9gYQuRfE
# DATA eM4QctSLRJ1J2JtaCLn39bXiyd8ef3fyy5NfASJ3/PtFdNw/L8W/0Zev6Klfn3xx8ktc9uifr+ji7/jvLwGOoyvfHH958ncGCff1
# DATA 8VdKIR0KX2Nop9KQ7TBxN97UZ8s89Eyd8f46PAi9N7uxnMUS0Xu1r4Rnv71JHI261IHwt8NkMuga6x+e79lYfKdwJYjrbHDEdN0E
# DATA Lm2hiLLTIFugUD0PnoqeUUPrrkXIvQEBDdaa8Phv4Uk4jlw2IzCdwlVz5JYXzeXB5PoUHSYXZHBqrq/6+mkwuQehSIJfBlCON1+R
# DATA 7Uj/0pggriuM5mgwDii3WdFdOFBO8ixkM2eEzk3mVWY6pQ0bNZkaSgdFlouuKLzAR8Mb+l22tvdnITWKaUR92w/j9GkB1g89/eDh
# DATA j710HClSBo6/U9qUKsyMbSC4Fqcb0OaW19HVJs7SNnhTsHPLE+PQc856uCTrQWPpzmw0vBQuxKszGC7JXtjIXNjSWrg6Y0Eq6bLM
# DATA MIbCzWxol0Gxs7IBoDksEnejMThUZMqYgdrkEM/mV2RLJxkOZ+iusYD3LmYQHXZYsKRISvnSiewRfxKxg0K8f8iwVG22p5Geioyv
# DATA 9+IJn6JN040JdwBppco3q2FilCEHZBFOxM+hfu3RXDnmAw68I+j95BMa0TxOXocyMOlNS94jHW85oKBgYfNO4AW7Rc4KaASZ0bRg
# DATA khnyA7o4kA7uUybHHfEec9pH4q7hvZzRiDk6OCGP1gUQmaoSlKuOeeeYd455d4nMuw1HrzMd7Fpnll/5TOMiPKpnnWc4AJ4D4DkA
# DATA ngPgOQCeA+A5AJ4D4DkAngPgOQCeA+A5AJ4D4DkAngPgOQCeA+A5AJ4D4DkAngPgOQCeA+A5AJ4D4DkAngPg3RgAXsWvdquVswPw
# DATA qs8VAG/ZCvRGFDyLF1fJcHRyGi3L98acQmnQzGVXLWg1gmiOrFapUAHU1pDVrFe3zvzqZqVdqVfP/upK/cyvrjYb7Vr37K+uVs/8
# DATA 6nqlVa01zv7qWvnayrrWuLayDmrXVtZ1/9rKOteuW82rzPBcu97u1efN8Fy73u7V583wXLve7tXnblzlayvrXLu+2rLOteurLetc
# DATA u77asrbbdSWoX2WG2+16y1efN8Ptdr3lq8+b4Xa73vLV525c5Wsra7tdX3FZ2+36isvabtdXXNZ2u676tSs1FVpnfvV5M9xu11u+
# DATA +rwZbrfrLV997sZVvrayttv1FZe13a6vuKztdn0lZW27Hiplr9qo9IN6+aARvENf806HRrse1DpLH6vVGvxYtb74WA2OjsY25pia
# DATA gFhweb+eC9JvVquVxZgE5cCrBEG/Uh5WA6/cr5TncqMdREG7sRTJ3jwTTb2a0dTFn2PR1JvlMArqeZq636r6lSBHU5/jq4Om3o5a
# DATA nV5GUw8q9XqtbWjqYavdC8sZTb3mB51K+dJp6uwMLrZ5k77xdMpiu8aiZ97Wpjis7WfmgehmKW7ZspveqNHgDZrYnslM9MXdjnX4
# DATA WeU1fBBss20ZdWtbxkqguxXqeta6FJdyWgZm2UXXCD6W0A+7yeGrLfoRf8qeKsXPS/SqIVxgK5ZgKwvBrc/DLEBPbTXV+9dk2cr8
# DATA Ol6y+0Ct9eoaZpYB1F7QzNNdmDtRkF/eLq+GrdsltcYdvqyusZOb/eoOqu6g6g6q7qDqDqruoOoOqu6g6g6q7qDqDqruoOovGVQ9
# DATA sxiVdsPOrrHvKNXeI9H+yIQ/7gqxirtstpUHR4wrF1GR4jDpRnuCrqCLss0WjTq7JiITRdgge5UgqAd8FbM8kU1L9zQbnafGCnGu
# DATA fkOj1IB0RAwuiCmE2faaEng8VLCR7Je6vCCZdhEyFya+oJpz2yilNFRHO+VCvbYL4wgHVXbu/PQj9d+re3/1F/h3wsF8fGe/QOVq
# DATA cdq5bL1FOD1UBfY+OwhH8WAQvlopjAczmvanr1YLkIx7Nfj8pxwVnsaauHys8fSPZ/v7USrjIguQeY/uv/+qwcZ3oniwgzfcns+e
# DATA H5T8JtPk347fEGj9Gyz/k+nwzoUiAYgADk3yEYTmx49jgcr7pYoOEp2zYolgVBDBC2jqidAhv1DVGWjiTSHPNyVzWdcgURKCZIsC
# DATA 0nMmZBqydPX1deYUZ3DcW2HJfmYmGpBIm5OnpaezSr57FyMLHFdzGjkQ+1AJgJKLLXnDMZaB4C8LeYEOp1PndOq20ambE3NxinVO
# DATA sW6J5s9qlsVNUbLzxhO0U9bQysfJSNndz0u67c8gjQthplXabQpsMQJvNu7EKmjM71iNVYtVMY12XpIuj9ZakKMz9/Ur9x5iaKKu
# DATA RUdcvOFabuonMm4rxbSMfAUbOGFCPTCAQN1gGafIKvpTFqiX4FJo+Xoy5uup7l2IxUJrSqnNAbHlWU8yzhPKVhTnCNr4lJQYxrXm
# DATA EPKRv6TH0YmeAaImsl7oqczDNFKtUurjdP9Q2UUst5cp3aqhUaf/sTGkPG1IQbEOeB9RKqb5sFBPVA7FrGNR8n6CkXPhkU5/Bt1i
# DATA rT+mzJWSx5OG3EAreGABoIqntpCjCmcWBRmXUOiTnht9LGNWYkSYQcX0KnOWIF2XI/dVFy85onp1biwmN6bJWLENuK4kE1aTg/pZ
# DATA OhtjhMaWY+g5U13rRF2r/5+GTwWuAKuQ7RlMvsZHqlD14BIehkeZRSUDkMQevmrvScSOTB03BruGlinGIGJ7yOG6FU/XJZvfj7d9
# DATA klCmtTEYhlznaN6gE/4ePCieZdtrVUCmQeX1AoWGyqJdFCUsbI255FhKLuxSFx4bso0SlNMJEBk6DX/SE4xMUE6zbhjQGWatzJhq
# DATA TLXTppzKBupzBskRe33nIWuiDPbiC5xlo44zUJ2Buo2B6szRl8ccXWlm3nBhZXuBfxFhNsjZqdJi6O9pnwck2CrKQs0eYb0ehcK6
# DATA qfLLz5ea6GlAB2srh+DmeIvMvdeog55vqfo4Wm6TV7M8t8lLHTULB/xtWXtZPCYmrb+TwC0lbzwadXR0lPrSvR8tnDJjDz7ZPCuE
# DATA vK1n+Qunaw4CpjfSaK3sN5TN2NfK05w/2hhjg225eLOyyrQ8MPM6ZmPLljQMThrsYY/q6YLBfOUNzLw5ajn45vAV83XhjVmMmr+o
# DATA ty2VYoHYdSrhY6ReXKCITCIyXcI2Wd0K8DHX3nH6VZqCJgD3q/ceDwX4TblpaMjc3FjLN1RE5IP8rIVlwEF9H0fJeEAt9ENe90Be
# DATA ZPMPVjNTxEWRSc7phOcNx2mIiqtBb8ZanEdKc5RV6enoqsmfMfYxe9DlqZhpMsPATgiZcTKWBLMU1VWp0l4TsYcTMiI70/URe8Dr
# DATA DV4Ki/9IR09dlJk0W+BeiKrEeYScPJywanZyOKIpG/0UDyGHrivr0tg8kMneYmxeQpFix012VvxZrfj5Kuf8zM7PfG4DfuV04fL8
# DATA zIYnPs/jMFi1G4n5ugr+sl75pR/efDaWfTu8Ck6mTJTMUu1rPYVnnAVj+j3rkgH4Nk8DMPsbA42N0f8hd4OIWB5grG/IGMtmmjDP
# DATA FVar7PhNOe5XM4jVOrxM8/jj6ntR6my2sd9+DaN4MWW8lm5Sh2+MmFCG+c7b8RunIqatYPJ5oC+aeNZOK5ZgC840r/or6B9FVS5g
# DATA Twi1V8qE9ZE2j1vYaX0l402fFt3qprHljRxZBzakjoH6jrk4YneOjRqfdvOccfluYnffS8li0ss0dlQ3YFK/qVHJ3EFMIl6z0J7p
# DATA 5xdQbdYKpAMehLMRzYewIJBO84xqk/4u4DRsdvEagUUZQs8+AZkZCGnpZUrefVw+iMnesRfJ2BKKnnXUaoYn6xHqqENPUTOxwSMU
# DATA gM1Rig1rPOvgGZsYUbxWoQylSRgrehNY0uFYeuq58swcKKp3zDaR5DLWco8YJM8iFzkrdsmjORzTEg4Tr7DNg5iYadVNIsFHqZmf
# DATA B07UISoZZQYjQztThfcxo9DpnOwXbdZkAbNnadyBlydOLGT28X87+fXxH07+EVTr4z+d/Ob42+MvT37rgZ1NP/zr8dcnv12kZ//T
# DATA 8XfHf6b7/v7425Pf0t3Hf6CH/43u/eXJbwoeffqOnvz98XcnvwJFG0ELSfuX9PfXx18zR/sLeuRf6BaQtP/o0V3gdf+Ggv2agv0S
# DATA Tx//jqL1R36Sgvgd/f0tsNwnXzi69s2fEFInlgyjIshygsjS3CnuqzrUTAHCG/AyMK+WP1QjRKht2oIgwdg5RWbceBApXpiiXVHv
# DATA N9FQe2aDZUbrWor2IzxEfVDk0Nm5+V7WPVw1PNsqkcsjZqtalVozPb7AFTOdv7sdhVl3/QZ94crYjmisv0hUNoXL7OpYj2Rqa8XC
# DATA pO4lZWVvUGgXTsp+0E+gUx8CYk5j6kjbr5TB7HZSREnuTajcFvaAi8+XLBbqpA6iwV3Etc/bpMi+S20vVZhKb6g3p2xT/1ZbMFlr
# DATA ui729amRd9hrN6yfc1jXeOvtRvOXw3N7hSP5RQ7kG43jWw3jVzKKS000Sc92+15rU7kMQLVJo2wPXZU87ryVx4fLuSA7KSkN+yyV
# DATA EU77koYeNkL2ZclWVp9peh4KmXbSP5r2h1mBWXshQ50bClmMoXgTIvUHiWeiK+BdzVzm2IwST1rNcjhvybvPP7JAdypkYlZ0liUs
# DATA 1asioHSajMna6isK7jRsI8PkgJ1YD1mqDCCb8qsTp6JPobO0A2eE40s7vrTjS18iX3qjIWWj+cqGhu/V2O5nMd0vwHJ3IGkHknYg
# DATA aQeSdiBpB5J2IGkHknYgaQeSdiBpB5J2IGkHknYgaQeSdiBpB5J2IGkHknYgaQeSdiBpB5J2IGkHknYgaQeSvjEg6VqlGgbBGUHS
# DATA vWqv3AueI5C0WXHeiB5t5wdcrEHQr5crB9Vq+R36/vP5fIyC1hK8VdPzm7V+UKsfNIG3auYf6/jdRteff2zo1wKvQo9Wy0W/4VWq
# DATA 9MGrNou1mlel/9NvjWLTq1U9wLP8YrXJ1yq4PfCqLa/q425cLnstr9YsVnz7rbwTMs+2qnaDsF5exrZaUjcCxKdx4FfmAW3tettv
# DATA d5aFUluA8dmUtGoeGSzhWgCvelZ9q3mSeRQGjfZCDCuV+vljWPGrWQyD6gXHsNW6gBg261kMG/WLjWG1UTl/DKvcJC6plGvUSM4d
# DATA w1q1cnmlHPjN88cwKAeXV8pBy7+AGDaaF1zK24D0ZBDSID0ZzyyQXqsW+NVWHqQ3j83jK+E8SK/XbUVBBtKrh0HUaBqQXqfR7tIc
# DATA 3YD0WmQdV5uXDtLj7Z/FddZ9qTrHp/vcemiRRZdzCfnN/KxHZwLbWHDZUt5j0+NOsdKN9ndzIc8R+t6OaFyPw4LEfd75XWXXtyx5
# DATA M5xvfv1ehcyTtU3X1ErafGd/btVKOoLx9MajnOVuHAs4YqB94dgYVtxyCai2zAHNfjgrPOUFW8TzqdqULw0UhuWVaGB5Zfl2qIVX
# DATA lBBrslmtWT6ZqLox2CVMVnHQaa2G7mUlXLDLZM0sYrG2qeRa1Ug5u9cXDk8FUOtXTqOygtpuPuoggA4C6CCADgLoIIAOAugggA4C
# DATA 6CCADgLoIIAOAviSQQBRF9REcY+t00KIQ58FSPhOCizDVr4r+cGnw/aktsTd/2kPPxZRW+5yICIesaeGN/WV4vbTcqFSqBXq1EfG
# DATA vfkeUt22u6sfN3ff5deZirgzKsTgv410t7ennrB6vd27o7W5BICcHrGy+Kn3yCj5bO/eM/0G6cnoirJzn6nujP4Dvc6eY4xxdGxn
# DATA 97NcTt7lQ8DaVuQM3Z1L1WjvHiWIj1/CGOV5O5ofn4NDEkpy8lNh/iho7pUUBG+Xzbn8NPSjW+q8HzqKrFbu0ajLErJyypjqozDw
# DATA HsmhYyRhTB0sY+5MwqZs8QK59xfq7bti+S8vm1NSMk329we5lBRiaueoRZIkDvSn+P6xKQIFVEz2uFZq2z/tQOcRyd0t7Od+epsm
# DATA EVSxExqyIsqYUedICo1fQ28rv+43y69Wq+W7+6V9uhfG4k9ww3026ndwaqGgApRt6Li8q++Ono2TEQTbwsGjcDh+kuSfLfuLz94u
# DATA leuIECVkREW0s4/A9Be5G0p68YhXNnEne6B25FMy3lkWYoOKSQrwoWQmCyYC7riDD7d9ZjYmPa/JRcqJ1798v3mX6+KeNZFBSReq
# DATA ZazACQASbpSE69rnak7Cyvgawairw2dZ3b+rqsbnug3wFHiK7UZchPcf7B3GI5pYlfhUOdfLZ9Nf/EJdPIzaT+Op/ZP0Fg92p30a
# DATA p703JxOu3XIk3RqnkT7OIqkHv/gF5oP3H1CEwsMwptkfZx/66SHGySWVectWlIytRiT9ozSUu5/zbN/OEykjiXPevFg8vi6iR6LA
# DATA A+lDOcXdjryIpmm6bVK/Y6ayS7o6Ph8XD2hal+v0UGTmMRnydq1YUqCqFJYEiTV+esQEZT3HWfu6tHoJRnxq5lCt07JxWjbLtGzy
# DATA B62dqI0TtdlU1GalAPllid28iXUXHl2hNjGKbNkWLXxzfQJqV6EyLqYAXX6CD94OiiO9M4xHs2l0mo61ftZ0TuaCkVxWquHzktCy
# DATA N0RpQlfWSVjrY74UbT6uC8X4I3RZnN8JC2dQ6fACWl9Wmrg4KQC5P58xZj3JygnzI5ulvGQtecNToDLfmc8I7cHJssLcmiWdH/Tn
# DATA 1K3Xv8vf/F1+PpvxYGWrd1U2f1cl9y5+sLrVu6qbv6uaexc/WNvqXbXN31VbkFq/F2z1rmDzdwW5d/GD9a3eVd/8XfXcu/jBxlbv
# DATA amz+rsaC/vu9pnmX1lcxbXiluro9fX0BxNT1UCFIF61EZI021Pc9FbQSjs7QVE46MBkhMXsANpkn6UNILU1yXZ6E4Be8asELeDhq
# DATA gKIVjVhI1cMOAg5agMJDQwKzIkYD1XL/qYf+lWEGluyX8bZnqlI0TGHeoBXBMAgiTLEat9cD20DK/PkXE3LQVjd1Wj91cjOlF3Om
# DATA tC2I9dplQXlzV7bP6zIQnpb85gVzO23x0qWwzpU4WdYQ5JOHpqUKFwUy42uwsjdAHPU5EQvcUN7cy3YOauNKvJZ6viwndih3aDIN
# DATA FU2oJBlD675SaA0nLHIFxygZQ3iazCqyr5h/ymsvItY6lmk8b+2CDiPm6byrqYAHVEFlyo08oadCigf0jgPsRBQq0D7YZCw/SS9n
# DATA Rg50+bQY+va5CLOPNSPntGOvUjL9eiylXLV0xpIzlpYZS7muyrmZX3o380oj6/o11XXNp+ocsqz0ETwAI7qPNyNlGuvjCZomZIDn
# DATA Gtn+jObH7GqeREoDe0Hem5qLUQC3lMETNcXnOjTnWM5ZDYsi6uY+Gld1M+YRiUrX6Ctj2Ex6PS88SOIur36Okjhll/hEa2pLd5CB
# DATA x7OEaUW3kveYhmivR6GJiHrK66RylBiD70DikvL+RQRyZLTAqWeZtVNq9LOpGG4sIwfmd1cT4RDjkve+0tn2hnFnkoz77IBR+Lgo
# DATA 7LBbHs9TDkC3Gt3Xck985u4J2dYYKTV4nSmPo6mYEWkm/TxIsJFlCpqvbMAbhww1tLo9DdArefeRmRR0PB4r8DaCYJfcXQ8L27jK
# DATA 6O1Q7rLL3MMZCfTFI+SORr9LujlV3iG9jVfG1yTvgxB2jXCL9xOjOo+rbG5RScAslgLW2Hkqdank02SYTCbJodL3lurPq+S6aLjq
# DATA e5KJI+zrTGYdaMAwBl18V9kh3ixtwnA30HQqKgx8irK8Lj1vsTw/e8awwLMAyBmQRcdTkAjWoligShE+wSA15SGsTyaDbVhSm8Sk
# DATA gU29VExDur2HE+poCmYclOoAHKJgAvCipxHD51HzKBuHUkhMnibLch9VeQASPUVmNsLAjDWlZJzOJ1LsqdNIQW9IPeeVK8RHclRy
# DATA YTbvEUa0ebDJbaS1et2idhxjmFvpVV7nRM4vlJhSWJN5mV+ZX3nO1/ryWvpFmpVpfBf7Gl4ukUaTsbCEWcCN6GLfxgsmj7hkTWWd
# DATA otOxOmG0lIt9Ky+dYN/36oaZf+Gd2eCcvvgXd/aTIS7pbd0kmaQ23/Kfj787+VsAKU/+kbmTv2TC5Rcnvz3+7yBKHn99/NUi4PKf
# DATA mWAJPOUX3vE3+Idhlt8cf33ytx6jL784+Xv682shXKqA6UWMtfyWAv/q+M+aXslgTLrtG1Auvzr5B/rtjw5hefPnbY9lpjVJYCSx
# DATA KYxFo2S2358yI0dkptXwOoinUNeQU8RmIjYbaduFTCmMeiHDW2XAZwsmlZkbMCgwC0M+g7qWX/mYd1xQXxgPvE/IYmQjypEsszmc
# DATA 7gWuGmO5tGAuD2jJ9TK15o+6mgryKH8zKqu59aGquRjeLpJmScYqCymoNUzZa0JNYuxIlhuU1oWDLO+rrVUDah5HxcNw8DQjNZFZ
# DATA Dd4O8D8qWbB1OyGOG9EoO4E8m8LrhF2MEAYaNYoiMvKxAE/18ojnBoqChPPz4wWS5Sk1b7VZsqw5XRfR8pREOJ6lG+PPM8ZrmOVZ
# DATA h/aXwjV7ZcP65YzqGw3q24zpVzCkS71ckgNmQL/G9nMZhMslSfVoHkqfmD0XqmVSSS5iWeB1zhDZHncwziLFnNxlUeaNz+rhSSKg
# DATA QOmb2lg35/iGHLdRDrW3Cdwy5+hGlFQyjPYnu7ux1c87pDk21oBF+SAVKqD34zQzoWTkJ8sNu7x7FLMYhoCgCeMRry0Z2iWsnVhe
# DATA oDzDKDReyLpvoSGVb7Ub0Rg5jMlsOOxHHIvQY9OEN9j1Ike7dLRLR7u8RNrlJkPMRlOajWziqzbvz2Ldn9u4d8hLh7x0yEuHvHTI
# DATA S4e8dMhLh7x0yEuHvHTIS4e8dMhLh7x0yEuHvHTIS4e8dMhLh7x0yEuHvHTIS4e8dMhLh7x0yEuHvLwxyMtKrRYG9bMiL5tRq917
# DATA jpCXS1aet4Vf1iperV73KN88v1oe+OXA8xvl92qNptdoDirNildtznEt6d72Ig5z6LeqXoUyOvCLTfq75bXqxVpQ9P1ihcIPfv5+
# DATA zaewm8GgXi365YbXbHh+pVEM6JZasUqvbxUrQbHamCuTIGq0u4t8wCpFu/GpH5SLQdmrNH2vPK1Vm175oNF8p1bNh1HvNLuNymIY
# DATA zZoX1MqfFivlRrFJkarUij7lBcUoQEyLzcYpZE0TuQWOnt+U13XiCWZLHS7+OkfC63DR+lJzJwIqzMW3GzRrtdoZaHlcfzUtT5qC
# DATA Rctr14Oo6m9Ay6t3oxwtL2p0g1Y7o+UFvTpsa0PLq7ZrzUpGy2s2ar4fXTotj6t9cb1hwN79Od80FRXOXn5uBaBtgxw7TRK9iHNT
# DATA +bro/8MfauF3T1tDWG7srIK/WbE8ncJnQ/bkwe0ge7VFyF4WzBaQPe2AXJlHdk6rDFUYO1X/bI9Rhe00NgbMILZiG4Eeu9UCV3k1
# DATA +y7L14KdVWvMiVNywhDtHHzOweccfM7B5xx8zsHnHHzOweccfM7B5xx8zsHnXiL4HKcNpxGK2uahNL6+bkBjBJHkEMsNLe1PPUMf
# DATA Q28w2Lu3M1jgO6kU7+qO7HUK5tnHMq35qYcPu7cH+UrGNX+39EkSjyiAj+g/8KHuGvPyo1v62HkWl9L0GfL1o1s/XDiRrgK4jc+a
# DATA FPXA7FDQoWrwk2YrOYVwd7B6zcFqd6D6JTlQva1e+PUetGa/ZOZKW8QRDXJamPtJ0sXZYo/9hOaYLZMkEMgane3rPp/9PJxR5L8v
# DATA WKt92UHyi1ZtX34uf6l++wbH5DM/rdEPj0SgDqWtZSdV5TAaM08iikKaDCMIwfDRWqlqfAJeud+YyCK6gfnz5dnJ8QJkkMnWzBo7
# DATA zxmhZwoPcNLrwTGtDzSL7iECl6rGr5g/fL6NiPhCNZEDuWFmnVyPWM11nGY1zzuDyhlUS9TosgrlBGucYM1Z7aiV9trlCNlwn66b
# DATA AVlSol3BGhj9ZJrsT8Jx3xIVvzbdtAsAWNK4/EMlQ2ONXltqFosxgEAuULBYjf16MB+GY84ca8xfpnx7IarFH7K8t/SNVBuhkIKe
# DATA 7xKEi9+Crc4vGnnRM8pHLx1duHwwixa/O0png3Aq6uVHKnmHSOiYOvGeR/3dYHAZssUz1lSaau7MjDXA51rDxb43EOVpSHx3PRGh
# DATA 1+McDX8X+y6mPz6MJilLMWGlivn2IgvDbKNiGJMBPxtTg4wuWI26kXWicxY0FWcIHqwwQMTgvmCJ6DnWZDYtkyDzjkl6SGsFecMj
# DATA Y35Ib2NwlBkA0lZUN8tBmaI8Jgd2/VFN6ChTn5IBTU4cpSukpToALGpdKUuXCqpALC7lPYbAdzTyGLwy6lBBafmpnqIeUN4XjEJW
# DATA onpnLWmKhacjrZXEM6LJrN2GSD6XCzOJUU2SAeOLZRwQjaPJDEJens40o+Ol3JuRvMAsdodKN3Uz1OOLM/2wDAo3AXETkIUJSN7C
# DATA dFMQNwXJT0FWTiyuW0tT8TqYadEPxwwbDjHDsMWx00jp7mkpyDmxSEbtaHVIhT6KZDJj6TxObQFIjJWDQ/CTZoILmZd4lBY7o6ZM
# DATA fReVwkG0ROlxU7VNTu343lu8tJnFu32UzY6Yu9yexYOu0eJTkWFH46LbWB0etQD0Gr0tq/0MrMInZWEpC0j/mMGzzRVWEegzK4Z7
# DATA Nlmcld0rNHRbSclDwNV7zRYCWKXq82uyMUK93LrD9Kz2U68l3MNmhh/W4DHGUrNR97FtmShH7vztNEFVhxne5k+r7+wM4mGbI4oP
# DATA q++jjjnBpiy68035mN17R9J2bw5Trm1NWY23TU2MKGsMzVzpYjOwNHt1RjqznMNJ10xPefODTFRVPubzYQ7MxTupTXcgOwtkYjvj
# DATA 22ve06FJxny8TaZCObJ671HMrKZuxDAhaq1V8RIMk3Q6OFLwS/wEK9FIsfNajfC64tFUhsBI5DCxSzLtJ0pPNBTouRaPZaD4yEjN
# DATA UsvlabF2byspTA+WmbIO1UGtq83A+hYZ+CHNiQfsu48nHZouZlmIOSp1DEBx2R2dmuXAU0Ldwidqiw71ZA94lYBtY95bCbN9mLTx
# DATA CPV+kdRpKoqnqSyaKQoYl8VFZJfVSrbMr9ba/DJNTjLsR5D8pHaxH5msgjeB78nnkUFwSUaWvA9pzCx4rJIXkxF2pPxPCiJG3blQ
# DATA 4mS3irjDNGeehg3GuEXdi8gq0/FsmVGNtRmlejHJpnfgxxFzPh5ZtYpfTRXikGKZsiMmnAzU6qn2zcCJgG1wIbRqZaWLp9n4Gd6/
# DATA /aPMXxhhCRB78oWcC+AY93ncDiGpy+gKvula22SwRZt8DyA69GnU7oqU6KJArkxtsy9TcxNqncpIa+UtCtMjLO5pIhw9Qja/SA9z
# DATA footkgLjZc3Ir7OC+ZXNa9h7CRUxjZGD6IjdBFkdG9AvmYWjvLvi8KPZLTVB9sRlxhoyhHp4dljpRVS1KCrWFtSBcSInUXWUrBVx
# DATA QYFGOIk7S/MtPxDL3jp7IDZXJBvufZDoXXBaeZpNMLU7DU4RVZKKEq3zu3QaQ+xFcUBkLLFxNAWa10aJ/V8CEvOO/3D8pcdYL9C/
# DATA /nzyX46/PP7z8deLGLH/5/ir42+Kx38CAOzkVwCQ/RtwYSe/pOv/evwt/f07+vu7498ff+ed/FpCR9BfAzr25fGfTn5z/M3Jr+nf
# DATA 3+JNYJHRmymMLymELzWY7M/HXzqa2HNAgR7Jyg/28XSUSn1GgR5HyZj5jQxY56Gd2p4YiN0EyufsbcRAY7mklRgu34U+OhNW5zdQ
# DATA DxKLhDw7j9dSxd6GucTs9tGRw4nZPhTVEVw1TSxfIJeLEYtH1hrum7qW6l8WWWKjKQ4Bmj4WX2WkiyYXyRMLp4Io6IcpDaewYMnS
# DATA TXo9hxPbtNQunCn2IBx0sOoYyQLYUQaoDoe8056XQAa8TuL1MJXwmAvHcn9mlQMk3eEw4skvxhJeR4x/HjF9w+vG0XQJRuzUSrfa
# DATA Osm1petjiJ2aAscRc6P7RYzumie29aD+UiyKXNWAfsHj+caLIVuN5lc0mEuNtPMg2251/U3nMlBidlrFMax2cPQTeg6LD/mEIgUm
# DATA lrqwsEi0JunvgsE+GKdCVeKkTcP0qdqrggjEI5wcwzE+lSWbocQAMJKh+gC8LgVr6mZkJ6k2Mqx3tE0A+FSCjXawCbC2FZOBsMQu
# DATA mEF3IZ4usweUNcDgI9gBWL1Kn1JgJh4xnONcm6h+DbBLG3vIZtNJLGWWjDrRZJQ6jpjjiDmO2CVzxDYaaTY8gbGhcXxlRv7ZfI8X
# DATA YOI7mpijiTmamKOJOZqYo4k5mpijiTmamKOJOZqYo4k5mpijiTmamKOJOZqYo4k5mpijiTmamKOJOZqYo4k5mpijiTmamKOJ3Rya
# DATA WCeoLJKuNqWJ9Xq1qPkc0cTsZedtMWJ+UPWqrcanxWq56FP+NKpFP6gPijVgtfxPfb9aDDy/VvH8csVrVIoND3fhDr8JDFg+67q9
# DATA VqvRWyCMAfBVK7e8Cr2j1vBqrWKLLlS8Zh1BBl4AjJfnI+wWXldt5YMN6s1us7cEzFUtW2CuSiswYC6/nK8P7VqjFi0JIKhZAVQt
# DATA sldzsUrUlpHBKo1tn7fypVpteFXKh0rgNYv0l+8PKzWf8shD5pY5i1cnxC5FurMWBP2g0ZwjnZkHFkhn9TNwyrhlGE4ZNzKLU0b1
# DATA qNEIN+CUhb1qjlPWq3QbnbrFKWvVe42MU9ZtdmrtWsYpqzTr1Xrj0jll42h6KqUM44u+bwPMl+Uoq7KbrNTk5TEMabuLJDATssac
# DATA 5Wa6teD7XkB/KgE7HXNoLslRCUFFeDOnmkqVcaxVzHR37u2VGvsC2Y03Z9uI52kNwkunq5CL35ohPHebdoE5ZJdDdjlkl0N2OWSX
# DATA Q3Y5ZJdDdjlkl0N2OWSXQ3a9ZMguZXFYHK5ueJTuvR9O+6XeIKGJDcy+j27hMBal/gcwae6oa3w+ChflK02zYKhSq2Hr86Nb98c0
# DATA wXsGF2U0OKLcuI2gb1Ou9GYiF8bHw3qWzpU6a8WrSCBlAamlD3OF6nAWNMgQpBy7CfmQNg6omDNYovfnKFvu2PG2x47dceMX9bjx
# DATA WfBaN+AYMrvvtL9rPWVLBKxMvJceVV7C17oph5efqzN8lwHcyh+3vmDS1lxlOCtiy3KkZofIVU5nWBDIM4qAvFJd4ezqV++9xRN8
# DATA 1pXTOnRcfSAUOlJ6c3IQ1lSfw5CeaCeHOO0c7c8GkO/TsnNDyIkmPajhd2cTrqDhZKil79WZeH63jsB9sq1jMn5526yOgqaEUfb0
# DATA sEjaZi3OKfxEHm9OEcsES60DThv07Lgt4ERlO8KLu2STzSZtIzz5khz1tMJwdpWzq9aItdmVy+m6OF2XbQ2qNbity9F7+ZtRcoju
# DATA XxQH2uG+aKxBckMNbP7Vy4ldAF2LVyDUDhB9LacNzxN9uvrjEfQWIiXDYtxi3s7T/d05EtCI14Ey0I4KwnRT+nsOh0SJpi4ZejLD
# DATA mOVtyyX02dSzyJYcMY6wlzP7cYWcvfghAPSxBVvG2OJKg/3OqfHVz2f9qr6QQbia5WVxtmOM7Tp2lNdEmD0lTGmCuzrTsUFGnRJX
# DATA 9aiJqv6ew4Wtjae/JpZzBCW1voTWqpwuokbOVd2iJKFS3XtN9pqqeKo1RlvLN7skvUt8ICmg8VcxW+9IEOejQFnMJqt928JHSp9e
# DATA IV5CNHujD/gmXE92A+YGzVop0bNYVFx4uEOPo11Qn86oF4JWeTrb34/YAw1gBK9MqA4imQBjAagSq0pjFOZARwBUDDSNSxho7BtX
# DATA 7Q4CKmTKz9gfT0UDPRgoBIf7hhELBSoYp6mM5N24x9IpU9EfYmVnT23ljUx8RI4e0kQcjSXqRJkkEcsqw9OIyHjhmOocBrhN2U4v
# DATA iLGbG8GcuevM3ZXm7oJp4yxeZ/GuNmFviMLhA1bfg2ZxD4NMPGIZs+V8J82XzaQAJ9EwZkRHYZXq3lvCFFwYbljYbH8Wd4EzzAZG
# DATA Co3aa3cGACEPb/MmcB6asCBwaO6jcd0wTbXviYf6HzMnAOPZJKGhI5zqMZft8CE18BlMKGUHhPuTSOMrF4dMpX9IIXVpqDbJgatq
# DATA YeBkaUCIy7DnKGJNOC+cokJThO/a1HZNhoye8fYovCMG1IByfcWMQCTekgPe36QYnJqfO9YML2zkFFDIs2jSibHfMQdBlQzngmHR
# DATA PkuoUHnJSt7b4GxxN8reNIZ29WFz8V0MMAGxEu6696Ip97OcDJg24XTO34aDayayHh9uAPtkXRrvazlK09/rRH6IWZtm76i+HyqT
# DATA BdHc02AiPIL1RyroQVpgOkZqqJ3a6BIz6QMEhp7yCCaY2mjJI8uEh6Q2LO2oG3dCKUGFz0RWLtR0C3MWPaMxb3C0LpUf8JFiY34x
# DATA vkSn8z7v9FSHRGaTAjzJrDA+1MXP00dFyokBP1Hm6whKfEr802KkcZLySpUl73EUPWVKCNyyzPNAXvKtqlpoxcocX4b9p8INgdoi
# DATA HMTaURymPKkN90dJGqcLZA42xE7T+X6SUMfE+Zl1QdxqtiZFs09bj0EXwom23NyqMcC9zU7sSyBDv4/qq/fBUHMNUXVF/11PUy6B
# DATA Ev0g5yxHm6XyFrrsJZCi34unPCubULcFIUiBQipmDfecIjB5CbDohwN5JzpITm3WuHia1b0EUPR96oB0i0cv1TX6ulyk8BZNuhfM
# DATA Tn7R528WF4eemqY2Fue/AoJz/O3xlye/Ov725B+Pv/JOvgCihr5+RZe/PvntIhnnnxl18y8MtcnfffxHpuR49NMvj393/NXJP6hQ
# DATA /mdwcejadyd/iyfoVb+lX/5ML/yjd/J3OdKOBdNxaJzngCzMYDajXSuMLHh+gfQoyDZU4QL3uNs6BJT7UFlU+xErBj+Fw1lwwlPN
# DATA SmTIKA+iYAjuD9YTcN6Lwh6/xeFvcnNMbu9XTb+xCuPy0DeStKxb5LrT43nY/K0YOcyNPNWb9I+m/eFF4m54ky1Ne/qo8V2eEQC5
# DATA x1sxcbvD3pxaYhfOu8EkN2ljjsn1THussVNETYe5fxmEk6Famsomn3EqruiFPdSin862rcwlqLSoF8O0jkwXOLgX8Dfr699q4yNr
# DATA R9eFvVkfc0e8cYP2FoO2BttsN1a/HL7gqxmnL3KY3miU3nyQvvwxWqqfSbQZkK+uLVwGqcakRwjJ6XxC9P6LbBMD2xP9ZKhhMFaZ
# DATA yEyXBjQMdmGXE8oUdEOkSBVjuZPMJsKmyMZXnXA5yk4vQV5x8Jtxa9QUPzcGh8a5rkdvM26ndGN3Noj0lkhewoJX0UvHUSeO0oKJ
# DATA f8YuVo7WQSyu14g627AXTY9yrkCVDsbpMiaaUcAdSVQ+QQ5Q4wA1DlBz8YCa0weOjeYcm9ivV2N/n8X8Pq/17WA0DkbjYDQORuNg
# DATA NA5G42A0DkbjYDQORuNgNA5G42A0DkbjYDQORuNgNA5G42A0DkbjYDQORuNgNA5G42A0DkbjYDQORnNzYDTVWlTtnhVG4/eC5wpG
# DATA Y5abtyXRVCtNr1or9xk/U6l5fq36TjWo5LOj02uWg0X+SY0SUK01fuJXqvP8k1rQqTWX8U+4lPLBVFstr1Kr/Ee/VfEqlTL9aXgt
# DATA /1M/aHpNz29UPD/w6V1Vr9Kqflrx60W/SmUIYk6t6NfpliJ9o5tqdJNPD9T+Y6VFj1a8KoVQbX7qw4tc82p0T7WeS1ctarbq5UVA
# DATA jESoSCZ80febQ79G+YIX1cvA88yltdPqtsLOsrQq9AyVYkzmh2LX1MpBxq6ptcpWBa7Jl6Mltbnbieqd3hnYMVyRDTuG24TFjqlV
# DATA GmFQPZUd0+51e/UcO4bi0+y0LXZMtd7igIQdQ51EK4wsdkwQtKu1S2fHDKgVnAqPgdPo8+xWQ3mxOC4qdYuOPXbuVejf5vdtc7vB
# DATA 5kMW5OlIGps3w5vtZG/xslgY11VpyfopWVgeliq9uvzJheYpi8YAZXgUNb1/jlwjRTyXYgoTlpEXyB/jGpVkN2Fc2f4c31rjUUE0
# DATA KMN8+qP+1RYmW688IK6k1WxQlvmsy8+xl2bEyoAc1MZBbRzUxkFtHNTGQW0c1MZBbRzUxkFtHNTGQW1eMqiNNgi1tM+t3dfXjWYM
# DATA v9G9Pp+6UI8V0Acu7Vo9lTKrUu3di3Xvtccm8e5dtPOPbj3I1LxwWMWScxlRDitNF0xf88wac/LBnRt254atky/u9LA7PXza6eGV
# DATA WpOXcqr4DdRcKM1lgZuTxdeqP3EBeunQmsObD6PoKZ9wlDZ7Rq25bGy5OLW5KBooVe62rJJQhmj1QeXovgTZOX3eWIHbxlSq3Qm0
# DATA 5zyaI0WDo0vQnHt3hEPNU+lhU6WUDXu5lwlUX4L43BN2fak0kgmienOqEzR2FKF+3b0E3blHcpQYPkAy5VSSDVzgUsqVtec+wFnr
# DATA 0AjQoeXJCAeThcxL7IWaTaILVp9THhgjHZ9pMuaUAbLDrToh5tQsZRi6gGmuB7Ek6jNReJGAh4Tq3GF97o1Kmbpmd3KkMzpDNYSD
# DATA Q3ALhxFLyOMWLFSRoTEYlLz34p5pDgXgHgaLbVGpqI4QlYnXpx8nERasBkfyJHcvh2Eq0dFEIaVWy3VQVN7R2ODNFe1qmlRgif1A
# DATA BUCtg6Ip9aUP3+BEnYiHTiY92qMhZZVkgM4VfdyfuskRTr7zNgMaT1gKgEbqeYmfuZHqUYTjgOoUt0xa5Q4Zd06XjX/OTx475KSz
# DATA 3zP73VnsL5zFvi1S8hp1gHgx3yxEr+dIvhWz/LmCo0D0fOTxXt41EMkrlg+68XIal8GHzESOLhoOactBnZUMaW1S0NOmRzhWZaqD
# DATA TPxYOEUJT1XmChK7GqQU1e5GEBvfmMjDoAFgC52GNt73BrNhPEpmNEU0NtGIKnkCEZtxNBhA2h1jaF8prpP9NSp5P2qL3D4ZJth0
# DATA DS2lPpmkCnPAPBv9djsab8NA47s4MToWH8AuoiAodlR5qdZYZhebfHx+JOJtCEcptNTDlCXUpYVojechJKwn697Pbmgv9+63pQWl
# DATA ZF6mvBRd8t5P0qm2/0RciNk/OtZ3kUHSvsBegvIN9dewDSBsT90IVXWWDZmPyYsuEmP1DM5Wc7aaPTI4Z+vL62xdzZy8TgnH93mx
# DATA UtdnJcDGR68tKCWk9RiOcADtNmk/mfOmwG4EBkyyE007Dkvew0wMEKdwRKXNoH24DNlpEFr6gezTZN9BL+54KU33O8az0uatZJlm
# DATA oGgubqgBySkWx0fW+GWtDzEZhZOJ5gnx4RK8B16fJUaiOuO4SLtU69yopPxJ+cmUJ0v/mAERzRXOcWBHIg5Hnlbup2QwsFKwlABp
# DATA Fs+5msjn12RLgHq5dYfpKO2nXku4w8zcd1h9xog5GOil0Rj+0ERZc/O3k93ArSo5XH3PPps9jMziT6vvbLOdxhrZE7FS9J13JFVZ
# DATA Psh4rL2FsgJt+/kwNKxxFa61GS3PZzjpGic8L/iLO17loJUDcyAp3hlsWr8spXMVmsw4J+6bBMzHWPJyzAbbA4g4xhMImaLeZ2Yr
# DATA 7LWi0uQsiMRoETMzrUFKw9gw6Ubsx5/CnoXhpy04QSnZzkQ4II1UZ8RCQ9rInno/pwG3ZPtXN/SlemabHFsa+aSYrNESZgC8Yrmb
# DATA GxE9Yzld523ZrYonq3xbltDj1SWkq7EU0uMx+2DzJUTNmDsS8bgD+wKtzD7ZP+IGDT2p68rqt9iBZg0Ez8sqiEitJlAfxZQDpYsd
# DATA jMpKOX/Z2Cm4+QXzcNOCeRhOBiwqGw6GumAeJz2GsY5oVGPN1ENM8mgE3c/PzUre/YMkxsyY8t649Qu265tLZUz9CyZnXTVLxPTw
# DATA 3OVhR/zKyiPre7csj79eXR66F5fy+GsyWBY6slmnMxuwmiwWAdVJQtU49GRVsfSol+KVBJzHpiGj5L1DreuoQEVIZkgSD0TleMi9
# DATA WDIcivwzGRdDYYnRTzFy0KwXn7+gshTd/GJ6tGkxPZq12/P92RssYq16s2j0SXKU9WBajKvkfRjTdLc7o45+X5aijHyyXhXKLDww
# DATA tSmvOuFM6HjnLgs72je/E3tr007sjXjS5R0DIziAqHGMrMbTF8Xr/mwYd4tYKGSJcVUePOqkbNhDWmgKy/zDUHOps3V+m7eHEja9
# DATA HYVExpPaNgEtZLiHzl1Oiwk6U2nl7T/Zxmjbf+aK5P29DxK94VBrcIvJLxY3L/0z1DKkGQuyQ5eyWji9HCbac+3xylhoaT+Jcii0
# DATA /+P4X05+ffy7k9+AVQaMGX3+5fFXx/96/C39/TvGo/3RY9jZ18d/OvnNIhjtvzJG7cvjP9Gzv/foLw7w+OsChXj8B/rG6DP633fH
# DATA X5mX2CQ1uunPx1/hk+Ko/SuoaHi/vPe74387+UdHRXsOoNxmmwNveU2mhxq7asjcEC8W8mqBZ0a8zSqCiadZAICGwp3AMjLUAQic
# DATA AR3oGHQDRXSlejyZ8p4xPNeTJSzjFICnYy05DcryaApi5zt8mu3r4y7iqulp8wVyeQg1Gi3CQbKfIb54hyG/fJ7DfacXZ930W/HU
# DATA wndcHEMNprQ6t4EamsgIztng8Gmnl9aF89PeFwy41ybjAju6aN7fp3HHTC8L2shKExyGQkbCkEUy0d2pPa2Y3yjS+DOopERZ58Q6
# DATA XwWyqWQ5chKxZ5EJs/qYwJCKSPAaGKymC2y19fVytREz18quC7C2PvoOsObG/wse/zWE7QzD/kuxvHc1Q/6Fj/gbDfhbjPeXP9xL
# DATA Rcwn3YzyN6v5XAa3LZ9wHiQ5Qwx0zKS6fYSQCnKGcTKTV0lcpwJ0SochFr7M0psn/VI7SuHSiiZYmuRE00CdHVtQ0evGPcN2o2Qf
# DATA eYpksiGzbaLMNd5WgyMrZFCwXyLqPMXYpNBkXMeEe8WnhnknkNDm4pT3UKVToXHx0myUTsVUQL5klsNdRTEDPWs6oxCG4WjWw+eJ
# DATA bSQozyv8BGzTTI6Kycgh2xyyzSHbLhHZtsHostFEZxOT+Art+rOY9ee16h24zYHbHLjNgdscuM2B2xy4zYHbHLjNgdscuM2B2xy4
# DATA zYHbHLjNgdscuM2B2xy4zYHbHLjNgdscuM2B2xy4zYHbHLjNgdtuDLjND6qdavms4LagV496zxG4Lb/mvC29jWxVr1prfloPitW6
# DATA 16wW/WplQP9UKl4z8Pwy/VL1/Ap9qhcr1UG95QV1r1X2Ko1PqzW66lUDr1Z5x/dbnxabxWrDq/jFYC5Lo1av0m3PQc/8Rq1erS2D
# DATA nrUWS65S9mrloB80KgfV+jv0Nf8CE1aewlahFFTqgdfwi35zWKw1vFrTa5SLfoO+1Lxa3as36cvGEfOrCzELfEDiGp8Wq1SoReRF
# DATA /X0KALEdVOlCjhbHOznzL4t6jfoKzJ2qwJ14wifsnkmlr2ToN7/BIDlWNajnW4AJlgKAYePJ02VkrScPN5v5at/r8Xfd/7IcKou/
# DATA VptUbyiMLbFx3Iw0Nk5apIWNi4JmLQjy2Di6qVap57BxcyA5wca1uq0MG1fr1IOgkWHjup1Ou5dh41rdaqscXTo2Du3vdGxcVRsF
# DATA YhLoZ1bw45DMOf9i8H2vRn+q9KcefN8OYo4X9+6QphLTArYCI77eB6zYQV/tmNvTpKBcvjvvzBN3T6F5cFjgVbIVK2IqGoBXjT/b
# DATA dKmgVLPywqtO8sF4ej9FziAx8yXsqtYuPu3lzDPtVCZV6I8faJOffUXxlCysTg5kp33Y1C9XFvBz5dV8OZP7BTsH1pgipySQrQTH
# DATA kXMcOceRcxw5x5FzHDnHkXMcOceRcxw5x5FzHLmXjCOnLI58BxCPKPw92Hsf3ZI2Rwm/Ld+hCMPZwCbmR7eehBOo0PIjntyM5nWb
# DATA L1C1eAub6Xb83duUG51h6SP6b3TfOiX+5o/zx/D44ffDab/EM/QdDucHfilACNnxviWHxjPlW0hxmW5fo+ayYyvuELU7RL3JIWr7
# DATA aJM7S+3OUq/RS77eM9ZyNLigz/ouOWn9yJwLlDpSyCurmUO9cmBVCbLwWWLY0YdKh1lO8kassp8dnhyHR5hMy+FJaK2MrJOTG2sg
# DATA vyWqx21hRHVBoMKrQ9OhoyNwuseb6B53wnQWKtk0fFp9J7pUylrc+qF8XH0vdbDdJOGM/pF8fB4UkLO82FIE8cFqEUSdqyKCSEbZ
# DATA 5KgLHaJwdBCmmQIiTk5S84KCeCdht8lsPMa5Z2w0wGE0byKykCnwHHKYnb1g1NSikketOsbR4TkdHR4Pu5OjgheF6RE3lPPrHs6l
# DATA 4cokKq36d3GKoaYmK51q2A6TGczIrGw6s7RPNTdikVycQZcj1KHIVbOZkxkRsCphlwiGAQXVB/cOXUSmTK30HPh4+Az1A/7Stmae
# DATA nEudOkvAc1AwH25cMI+oqhfhVjmCBrilHMoHmwtUIuOIWw83G91AGCSDgqP+CA1H64biHCEUq6AYHo3ZNkSGW2oaIjiAtS0Z3+JB
# DATA P5mx9Oj59V1zSbmyUjpz5/bepp3b+zF2zkDDYzaxlJFpgkJzPuwKnCZj3XR68WQIcdLZ2FMFk0xYgo1/FfWSQ0rUJGlLdzeJ8JV1
# DATA w2ajPhlVUDewZTzOUyS5mF9ZiViD5JZF8mR1kZjhVsrkySSMB6KXEpJZYwqFvk9hnMB+SySHuzTtgZGHqmlomJNQNQelWQ2YsFaa
# DATA yZQkMrE3EWEZHIna27kLJh/9m99WHm/aVj6UOSlNUOMxVWFTMKjdsJxp6i5bhGBY8zDO01GoeoxTHu8xzQePFhtzFTIrFc1wJRI+
# DATA ZVFrlC48p+cuirkYv7xaxy+CnIh+3Hm3nHdrE++WXcWcd8t5tzb2Yq10gl2Od4uFtwwAL/T2k0RE8bRv68bq167zfeFIg2d7wBac
# DATA WkI3xYYRtQ9ZX8t5m9TyDKOZRth/zxNVtVC60xnuKreXbpgyKUUpSqjmedOVZVeM66fCu2sn6LnRiw1jNpAqvK16GPKWV72RNxrz
# DATA 1uuSv9pBxitIqOWJKtexUS3L+8nUjSZm+sEF15SvCL2we7qver7XGa72Y/mlgB0IFFgcTejuUpC7f8GXpSws4yiUTTcUxJtavnCu
# DATA l7XMJJQfRYEPF+lUye4r23TJLkkTj8U8G9N4OJUN6XckiHMaQGKkYDCy2putZvlkIu5XIcaiH1hQiR6wXuNIe2kLMmNgG469IuF+
# DATA GMuuK2yJF4wUzR5KnoHcZfW05HGhFXjws4AsLF6ZBQm9ylRbx3gdrKlxPBKMFcIki9hIEGJBkRXUcGgMko7tI2meIswXQoHSXkVM
# DATA Z/vg1/JOgWwNU01bR1qCkvUqM9nJGVuoR57ZLqD3xI3ZhtF4WWT1C294ZkONMz2d6bmJ6elszRfX1lxpHd5AtWo+0WFOFyyaYQPL
# DATA DH0bZifHChTySSTLhKm2QrOHWHaJO9+bp2598yVf+W85p3PvNepB5xuWPhaIcM0Rrqac8LPOLMqFcMDf5kW454/rSTPtJJgsyLuO
# DATA Rh0xv43+1b0fLZz24x18VIgL4ubWU/yF07KBsHh2bEXbY3Nw8MPwiKcv0HM2htkDXrKTydHILArCn7hPIY2PZHlR5k6gEY7DA567
# DATA lLxHvJw11RaUukfZZ6iVcBmLM44Nnvm1rhDr4WSlaVrHRpVgvjK9+Ww8QKhp/Axb12UZUqr3lcM9rtx4yjBlVKEOosH+jLoLG1b2
# DATA zye/PvkVY8lAEPuaP/8J6DLGhv0eRDH8cvLrRUrZ/2p+/OXxN8dfA0X2b3zh9ye/Pv4TLhW84z8cf8kosl/hO27g1538Pf0BiOx3
# DATA 9DqAzL6mn79klNk3FMC3+O3kCwrmG8DKTr7wKIwv6cLf4yLQaI5d9lxYh0gbT73gD2G5cl17XwWRNJw8xSpfOIoKcHvQrHTCc8dx
# DATA KNMfDDI0Q8VRaV5Dgl6GNxtxYKxNPosHzEalFh3ybk6aWIZTgaRG2KpPndlaapnApCMZKB20zLYVrQ7jqtFlc6VyeeSybiznMFNz
# DATA 5w/VFa6oC/QyjHvmTqp0UhMnFwwv43l+nPIGBDQH3hmmo+oIZpuV2oVTzHRn04v5uXAgTqW004+6M9kmMhB2PCQ/GOTMvZjHaq+e
# DATA HxSH8Qi2djigyo19JHe1p5fRGWKFTSIKWEAK8QhdsJiByjKSNjkw+OZNq+ZqEyff1K4LX7Y28o5e5iyAC7MANLds+4H/pXAQXeWg
# DATA f9Fj/kZD/pYj/qUP+FIfc4m36WU3ovlcBrcsl2Ivkjl6Kh4ppnB7SS+/b4+zYdqnWO7zugkaXYx9msYyYsTRMBxzwuW16KPk3ADV
# DATA TlCXsNSikUmyX5NHXKn3nhFnSzfElnHOqUrhUXbM8DoZ8AEEEXfZoTYMqAhSxNLr4sAPXv50lBzK6Yiu2lwKbNQ44qLuJ7MJ2F/M
# DATA oIrb8QBZBeuOQSs0HjFuCsaCaCAwnsucIVAgp1GyHD7lOGaOY+Y4ZpfIMdtwpNloyrOBfXx1Jv5ZLPxzGvgOZOZAZg5k5kBmDmTm
# DATA QGYOZOZAZg5k5kBmDmTmQGYOZOZAZg5k5kBmDmTmQGYOZOZAZg5k5kBmDmTmQGYOZOZAZg5k5kBmNwZkVmnWgkblrCCzXi/slZ8j
# DATA kFluxXlbjlmd8qRc69frzYNqq/ZOfR5BVonqnd5iTpZ9yspaP2g2+HMVkDH1uUYZy5+bTc+nHK7WykO/WS7Sv+qzrz/PQb0o57u9
# DATA yjKoV6W5EIVKQFEoVz71G2XP94Fg8yp+eerDbdw8DR/WCMJGZ+mbgvoCDs1vBOCSedVKsVXz/HoNEDQ/oIzzq0x+q7VOeV2nWm8v
# DATA p5VZELUipgMhBPqlRnutJSAziksGMqNIGZCZ4NiyFlCr9hqVjfO3vuRVlXIje1XV9y/xVVUhssmrKvXGJb4qqNipapYv8VV1RtHp
# DATA VFUvOAO3gspxl6ahctI7WlC5WqVebXbzULl5hNxSqFzkR41ukEHlgm49alYNVK5T70QdCypXpfc265cOlZPdhUVZZtDDXJVnEJ5e
# DATA nTK2S1PMP/uZeSjc2xF15nFYWKS/1ZbR3+D/bBwcFuri/1QhD8PNIG+lxjq3pp6eZYHOL5DY5r0unwXPpiqZXDgsbrHC9fVX7SZ1
# DATA YN2802s7O8xjdy2WqlaD4aysWmPPLcQ5Py26ROvQMeYcY84x5hxjzjHmHGPOMeYcY84x5hxjzjHmHGPuJWPMoS7EU5rhT0JosVMF
# DATA u2uwc3v3PjNzknG6x/VEeik+v4yrH1stXxr+3j3T7OPezl/wo6rh7n6muHRauQhiqHLmixFHY+6qxbi8+7m8ujuTtec9O6AfCO4O
# DATA lzIEHnPpZEnHvrfo7/7AD277AaKjQ7snAbRnNF9EoZqYsdwsK9COoqibgnennwEkT2QIUqO91IsOpQMZy6k8EfuiS3yCMZccZDRO
# DATA Me5ps36CF0tWyeLTDk/odkuy+LCzExYOCjEVQnhbGdoHuz/YialplF+vl1/1dwtlbPriVo/1p73h3r2d4b09v1Yrv/7RrQ+oSvIR
# DATA Sw4VGaQMH86n3iChOevwTr28+/1KbZdmYF3Ws9qpFD66Vcbd/Jh+Zvh9unHxprtZzZEsRw3YSTnWqurAebTH8dtB6hk1+O9f/BMy
# DATA Nr2LK7f3lhXmTvxavhBf94NXyzo3OdS7n++WPkniET3L4EKJtPp4e8kre/EoTvtKFNUPdGHitKw4XASA+OMRVCYEB4DnGXq4M1dh
# DATA irpW7NrVghoP1yOTLbsUybtc4FQSRT2roOdfX2cycstD48nC+QzjIBlD6tCxVs7Q4hY6ZM1W1JXOzLsocH0eujR9hn7GiqOE/ViH
# DATA qR+iARdhGUyjPojmlCKcUsR6pQjrmKLTi3B6EVvrRazUKb0UHYmHs2nWAHjXltb0lJHdiErcRBmjq9CxF2NFZNwnYsXMKdfjUqZb
# DATA r+83nZe5YITey61X1YK5Eq5foUevBlxWpJ/iZDnzkIyw944aeU9T0jfBmChlVzIl/Vp5mZR+1ZbSb1TKtpa+H6yW0rcMGkSfI04T
# DATA E5pVcbXKy+nnbrbyzQ5iQS2fY3avWtb2x2pd/RrHsxacfmedw6wvCXNBe18fYKR080HEe8ooFmYQWg7dKr+onMmYUJg0cJry5aYd
# DATA H/OZkCun97PxjIdCmYDcsy7PFcjFvPYRxk1u8fZbs6uX81I5+OjRQDuhbiL35vxPGd4zK5eVdATpyRQm4PlFIrwH/55I3ShjRVvy
# DATA tnKG0Zjp0oTOsvtznTybQRD+yN2iBHipCrP2DCRnWE+D4QYs5qAZBKs0aPKiMzYVbJH/tZwTJhmYmz9gJNQrFOzb0kOQDQE7lW/w
# DATA /Itb5C0MNy9x85JT5iU5+9NNTdzU5PQZx7VK3GGMRwXXkUDmDDKVu7fMRESAB6z5ZNoalV6YssgVBKdYc8yIUBVEOW0YiuPSCKFp
# DATA sYb5ycUcegHbbGzst/BobQNM+JofivBcJIRZuErRvikxVKFTM6VhRhdlT/rpDNHc599m6RGNuSNmelECpbMoKAiRTI/0QMtAeu4u
# DATA 0qc60HE/mSb7k3DMQ/U4giGt5H3jCUuPSRLzw940ZKzy+8lElHXVWDcPNxVEsmX5SWrFHLFwaNyRoW87VBhkbBNUHZv47rE6dQgU
# DATA OfTh7gs/TbAS/dDGi8JDDsIAS63Bt7cu9nGXrbq1kZ83HiUFBikgEOHUEISh4j81oOcOC8Ip/IXWJM6U9YRlm9feU8XSRpctfAKr
# DATA 1w6l/q5J033ssB8lILfOJ0vMhDw3dkFV0VRkMgsfwr2v3ox8JbOtD4KvQjZIFvAPAPYi8lhL7rBsG4yaAirRSJIC5h28t8ksVfmh
# DATA Ao4pH+4fJHGXJalZpQ0ABclSGqASJsYOIbU25pNuvDtl+ZSeY/03QhNRDnCZlOk4Y0E9J1yd9GQWBh264TDpSuNG4fFlU1aePjyX
# DATA 9Hrwqeuy0xrWUoYFbzxrk4ViPcf6c9wIwy4sIG/CdVgqK41dDC/mV3ogsdOgQ5Z2Sm1yXRIfAw2u4F5TDCJWEkEokxdSzxBD24u6
# DATA O0rrmJ7vzQaDI8VbUTFlN07KFVXSPcyRCllZUPqEw36i1BGpg8ROUCriSR/tUAoMffw8olYM0xfPnna0MGdLb6wG7UznF9p03pYV
# DATA ds3q0Pae//WwsCcYCTTsko0qqe/raWE3R036uZBUPY0gke371yyvi4SK5RWyL5opNq84vhQpptxvrOaNQuVdaGQESY1IxaxJBrY7
# DATA NBrrTuzeB6xdIlwxmqqwPrFMmuh99DvueSvOLGf0HpDMHsEuFxoZ1ZvsXpmZwKaV3ekJLLwYUmRH6qY7yWBV8xR7GXYuqi9PLcJl
# DATA Dsa1mBC4Yg3JeUF/HBYYyxCPJ6jRaWSamSg4h2a6KttsyLAf4i6yc3PeVrK5IVpsa6Gzpc1TSMmpGYuSawN3YZ1twdZ70ay8DGt2
# DATA GLWV+LVNNftfjr86/pfiyd8ef8eUsa+Pvz3+PdPF6NPJfz754vhLmzB28mtcWQSc/Z+4fPw7evgrRpR95dGXL+ni13T5W5DJjn/n
# DATA 8T1/YMbZP8h9J79VILMvQVKjF/ya/v2tAplxfL5EnE7+Dgw05p39/vg7+oHu/6Njmz0vtqw0cjQ8Lb7OS1aGvIl1IJrDibo4T94S
# DATA Cm6KVo84Uiv/MVQWmSEv3qPkgL084STzKlkkRDSPtSizd+aj4XBmtk2bdRRXTTNbUjCXRzQTn0q68HJ1ff522UFg7n4UpTQCdWTA
# DATA 5kK6YLSZuJdEzx+uFVn4Y2qBA5ttVHgXzjW771l659nMwNQAXjSGkM5swBSO9hH+xmkK5Z4D9UQiKHbOg4c/pvtF07ygORV6v4uB
# DATA mLD9cwB4sUcXBws8sw1r5mobZ7HZXRfdbMOkOM6ZswbOag1orNnZjICXwql1hQbAZYz/Gw3/243+Vzj4S/1cyAkLdXYtLegyyGYL
# DATA iWS6GWVVuhgtMM5kWdmj6oma+qqAngreO0+ePHxcUAdL1cowlwzvGZ2Q/cArO5wMjNBwSmQ0pYkqS+150Hmqx9xN8WamKniU11AG
# DATA yxsASFncAeYsMwLygLPxJOrCN5I3CmxjoMDNFJ2FBwNj1FHmAVsF4FCJeSjIKY5/Sq/J6GbsVEmPUj5Kqe5pO76Z45s5vtml8s02
# DATA G2s2mvhsZSBfrcV/FoP/wux9hz1z2DOHPXPYM4c9c9gzhz1z2DOHPXPYM4c9c9gzhz1z2DOHPXPYM4c9c9gzhz1z2DOHPXPYM4c9
# DATA c9gzhz1z2DOHPXPYs5uDPWvVWvX6WbFn1V6j136OsGcL688boc84c1XmMSVMaFu1Su6wmF+v5HO9KiwnyfZmLuO6zSiIenP4pmoz
# DATA CATVNY9vqkkWW/GQd0s8hH2VxaM6f2itkkWjNo+tW8YLq1u8ML/VNAyqHCHtr2rdpt+oLtacZo2qTrMvdc5KXlhvtzrhUn7auuRV
# DATA hJR2ScmrWDSvjZNHD11Y8qrC+Lqk5FXV01sljx46V/KqlcqNaCTVavPyGkm17p+jkVSb5XM3Ejt5F95IcsnbupEgeedtJHbyLryR
# DATA 5JK3dSNB8s7bSAK/eSMaSVCtXV4joVico5EEjfq5G4mdvAtvJLnkbd1IkLzzNhI7eRfeSHLJ27qRIHlnayQ2sLXc9GpBcFCr96ut
# DATA 2kGxVh8W/Vbdq9UPqqcBVFc3grPQMNnSNTRMNpotGma1Xa80g7PQMMtR2PMtGma1HjVrhobZ7nS63Y5Fw/QD+flyaZhqM6/M7ixn
# DATA j1p2M3xMnrCTiW471Vq8xr5k20QuVMxfF++Z36qwuGTW5CWzUhNbZWTRLBeqWjBfG3KdV8/yj+lZ4PLNhtndNJvcn4TD3BrdaclV
# DATA zyxZnl+8Qa/UL+T54t2ZF3HVDkl5kS9FJK6AhUCw1LCI+lTVLr9c0Gq14IHZDt7JHqMlqWK34YLveXG70Erup6N1Olqno3U6Wqej
# DATA dTpap6N1Olqno3U6WqejdTpap6N1XgCtcxHNuR+3FUARq3MwPRUcUzOo6Modv1xrBo363dycRT3Gh4fxmEYckmE+G+PKbR9PVmp3
# DATA FRvzTXWMHfoBo2l/cGQ4V4xIpJhQvXoL+/t3KoxFfDt+Q5CK7+GcuZxSHg9mqQfBZk+9iJ9VUVr1/H2vEnzfvC0T2pF5KeXBQcSo
# DATA zh2Kww+wxr+7LCSbZWidM3WCME4QJicIs3jo2KnDOHWYs6vDrFRSvkzVGN1ZQw5C2guKi5UcsNGGd95YEjI3R8fsKoCGMlQy6EMG
# DATA Mlbh4KungAT1k7luPs0h2+BGWAoS9C2OIN9U1ncanOBqmqAZzsESVJ8RNguWjDEo6iR4O38Tv3EaENEKziTFvmZSE5yelsoWyRBr
# DATA Az0AvKJiEuy8f3p89XMmsuaCFdPNMn3DmGo7iNsphBIhOZLZLdR1jePotOqSBZKBJ7NLJuqN02JeXxPrlZA/0wXoKROPh6qQn3vo
# DATA 3zLSn7EQI9P7oWeiOiYsD24eXSOvA9uAizQc8hyAl2dYEEbNNTs0qWK1aIaaYG8kTW8K3mGfKh8Zh5P9yApN5W6vR31tezaBbwPP
# DATA 0eRqEkGhKZ5qgR/lr5aZR8qy3KzERFXqSAxk1sG061nJe5AM2S1GXV9BifWMukb/KRNdUpO5rjwRTpQuUmbLZJDZIcVrNmHfqhIf
# DATA 2oAa+KIpxTjmiZsIrJgIOJv/pbD5tyWd3BSlSHunxHrkydsxj5iilsjr0RCJG7FqD7WtYbSWfXJ98pLPl7raaerSc3s8LgN8siig
# DATA edHwk2U6pEsBKLmy01tipCIvA/y9BXtemwhL72BVz7V3vCGmtTE0tpT7VuQ/xlXGLDgIkIhofIZTKXNlbm6Cw3ycTbs1XvGdJ++/
# DATA V/AePH5cUOOwtBceFpSWOyCWMi8SocUxVEJDraTKSo1UCkb2M06zeYMG23EDj6cYttcQFR9LZyAb3tbDIu9bkVCVWKfoPpRAR0oe
# DATA lWPHCaKEdSPQ/KJRB4qgo4jip/RYC1R7qbr29TKbyLPmVVnXojnzHcgpUdeCs2JN62grmCIb3OqAYST+DIGRwuwX7Xs2oCdHShJT
# DATA xbLkPdScGsScV8d0RxZ6vTAezCbraJaPJBgsXK3iWb5EFrjdXzsb3NngS21wVUmcJ9554nPW3Urj/ebot3Odxkid4ZxDTzyFxgMv
# DATA vpo4xca9hAfJvPi4dqHP089mY+AES95PsEf8yCBa6I7urAMRmSHGYiNtbPztTDRme2djIfdMt0CaJ77ee00bfo9xzJsbNvQrUgXA
# DATA lhmH6gteu2OsxKn03tMJPoowN17VEWc92RuThMZgatj9pTf8WMb0HqjNK275ECYbUila3Cw2jVvv4J139PtlMJqPhjJUlQFnLB5+
# DATA U/feD9XmRK7BBQ/DSo/6/oTKjLGfVNWmXb5TjREFTwbjgpbaBucOmOK0L+F2VbRWxOP9cER1qmvbgiYy9zMJ/LnfJQq26WbsLyrR
# DATA SQTxbl480JbX6RH5STyZzqCozlLiVhxUAbOZx7WVJeW5T5kkAxOZH41ZUcXcQJU8mrJK+pgHT8qgwUBX9dSKzx1VUHdUpVvBpV+P
# DATA /X6s7bws78XkC7tDGvT1LCdj+2glcUVqT/vJbNDldinm7AiWHzaeY2ol6upSwCWP7UuygAfJ0ZCDIPscPOsQ4vCWDD1Y9J8kbR44
# DATA lcT8bMQsRBXSOiD4KDlUeuXadA6nfR39DycsZ0/13mNxE3F283qL9huz05mscQom1N5m9FLU2fE9+IEZqZmNCyQUIIv6dp4YgVQ/
# DATA goOdhvNopO/tKtZjtja4LjHviytapScU8Xz41Y17X3nWETG9npFxFfrRYKz6M1nwtPoilsGngTLJQRXGUfgUJSw9Juoe1iy70RAv
# DATA sGdYCqxAoch8kLHwaAX21EzZMTb43Kx/on7Gww0Z4i+Wbf/55x9//tHo1ivfe9H/o6yPBj9DhxGPZoCqjo8u/B1Yu6zXat9T68Zz
# DATA //rlIKh8r5z9972y7zfK9e955avIgBnaHL3+ey/nf3/5l3/5aCaEiA51IHGXxxlUilsp70UuMvYjqyDeg/fepV6DlzmpfSeDLi/h
# DATA 0wMlCusVkUoh23afD9vo75+Qfag/J+krPHqh0x/EbU9dfkhf9S0T82A6ayv/jL6CI1kYDvT3GZkur7zy4aP7Dx+++QgbqG/duvUK
# DATA n7F5RW2w7Mm+anY27dBkshu92ktv7fJuRpwMuQUG3x3qFe+A6nunM4hpBnPr7iuy1bqXlpAPcPM9Php1dvBQwbtF8/XmLWsH6i12
# DATA ChURejHLrVu7u9q/VIqexdMdf/fuK/P7PvNR43NkP1MP0Ruodzwc8ZuzgKIOcqvg/VRFZvm7Py684nneZ1M5RfKqz9sdCsPw2Ruz
# DATA HvY++vVqs1Z4Slbm43h/FA5evfX43bf/5t333rtVSKfdOHn1p7foOg0Ptwq3xvEY/6jvH3++q7JHbUyNJhMaen7xC71RNeUA7Qu8
# DATA WC4bX1dniewh3sud1tLPdzEWTBN1rELlv44GP/g6F9QRvwQHo/D6v5DDQ6U4fRz2onfJLtrHIQXcXkJ+PcBK9i7unLvmveaVl12+
# DATA x6dtlqZBX1FxPYQhs6PiO/9Guj87tTUflPf5K6jEr7xCU2i4KX/GdKOdeJSOaRT+mRQ6T/53X0URIwt4BR2XYAPwhxJbEymmUDu3
# DATA ird28cMgGu3Ig5SQwK/gGp6cRCXsJ+BtxDuTWz+9X/wfw+LPy8XWz0p3Xv0PxY9v38q/EP9NQkzlfoKEvYni37n17ugAp32snoSf
# DATA ubXLz6iBeI9bei4xuzoRcgtXlh2q+dOf4aQuxbTm/cDDhl71z/o4cLhe9KxDtm4qE0kVA9ibky56A/RHJd79sKPeiarzM+yv3tnd
# DATA zeVpSjGdhqMOqiI/XvBwesBkp7q6S9XO8zfKHTXVVRjTaKJip6/v6Xj+tPyx/KBvxJ5vuYkPJd56t0vFcks9Ho0O4kkyGqq94fZ9
# DATA NJ3rxft072ef78qVN0cHciTITup8JQiLPaoBH39Wr31ON5tY7OpKY2WN9fK57LF+2VWN5zyZhNPQcsCFv2KyLp1GPLJzIHvFYjHy
# DATA /QUcveVI3iI7D09LMHxhMn/hWbk8d2nvltqzItey9y1P1o9H6WyM4YpmF1Y0VaLwH5/2/BmlTHoK3jG4Q68peP7ufGKWt9affWw1
# DATA 249/QE/i1OppMdMZblcfes6KGWd5iYbHaNRVB1BNe50Nd1DIuKVEkw3q3vicH8oe6xCUPfw0Sr4S1Ddovm9a0VjWhP8Ka0twbHhD
# DATA xfH6YdJ5itM1+IcqHz04OeLpU0Hmyx2ujzjJgIJDpywwPTL9SypI7MCivlfR8mDLYE7L9D61SHRX6GdwSemZP3zQLBmK6WLaD7H/
# DATA Spqr6f32KLKjiC+KI0uZLqUnEWyXcHL0QxYWTCZHLGwXP9u7RS8ehZ0ZDpSbkRydN01Vu/rmLAOp1H6mrBjuVc0tu94d75Zd08wj
# DATA 2meeoDtJ0hIIYTs6nAKu/OhnHz760Qfv/SfvF/LtwaM37z/RX978Hx68V/DKCZAeJkxOHf3c63Jo2SuoezqUyFNzi8JhvjbKNTVQ
# DATA oh2WPqGC21FV5jY3zewlUzvhnNGKp7ZnWYklKrCdn+Zuw3+3ulxL0F3KU/hUFPcuPppcL2W5vofDXrAuS/irRgNSP3pWWAy6WFRV
# DATA gkPX/dWreNp847cZc1peTtPsYneSjPfuw+JaFm6ql2jIPt0bJfSewyJmvvH/z967L7d1nfmC/TefYtvx6Q1IuPAmWYYCu2mJidmW
# DATA JQ5J2UlTDAokNknEIIBgA5LYNLt86XRyJqlk0pWamuqq7j6pMw8gK1asOLbzCtIrzJPMd1v3tQFQidM9czrntEXsvfa6r29919+H
# DATA iWRyrgVWroorlxJF0wtZjlaIvYQtgl8qnlfVok4N/kY2RV34+Bp/CIPtVrtXQWXBeDLKWuxC2dwZTSTwWv3J3GdzZbHCdlN6XnYX
# DATA 0joxsqiKiUI91bDkFp/vulJ1ehSw8ITORyaJE0u6pBMb21SS+Qvh6P39aG0/Ysp40tvjcfvg2O7rXrhqsf/NO+dLUyddIvNcBnv+
# DATA +b7XOVuqXGHOgHho5Dv745L8Ej65cYG5tYRM7lQwvQQHYBrRbw/R5aPnkQfotp7YsBtTlmh0wusD19hB5i5PwtPUtL6+uf7u7bu3
# DATA bs1cOfgSpKTYl2a9rqjl+g4COJRFAsCbqCTbmIQipNxKwq6tjY5Iq79Jb2TpuBjG8rXa8h5kgKow3TAm5XthbYyib4iFj34BxZAX
# DATA kw/pH/w0l044BJviNkpGmMFyNelPJeFfJGAIN/sQ03Am6/QPArHqir4lN3795psJiZ05pQYVUmsrrGvJHby02wml7knQe6mPWsqD
# DATA BO6n9hCYGo8R2Sbl/jpKYentAfpxmx15oHXo+/T8sDs6yToprhFstFYL2YEW8G/NJG21cMVarZQ7zcv3n1SVOMIo9pPsm1D7zaf/
# DATA W1m8snrV1/8tLi6t/pf+7y/xv2+9VJ/ko/p+t18H1iEZno6PB/2VhZdffpmAOzhfLRpf2DCGNga0+KK5YjDMVNJb5cC1pdiohKSt
# DATA Xg/IwhStIJoprq6qX+jTpP4+bueoG1Q/u4gPNrKUgC+uT2QLov55PBl3e/oXyRD6V94r1kLCfGiFZHtk6yN9/eT4eMTJ8PQDOG+O
# DATA 8pJ6Pxn1oPNMRNUQ4BnJgUBjyI6SsCA/4Wnn29NcpHJDwHyv2bQOuWsQf5L9U1oivTDEtKNFZZT9MBNTIM4NC6A5rZtq9+7waNTu
# DATA ZO8i8IFqOOyLvqJgmvjmQoeyEohJudEcMaWNDEQVk08JxgeXVH3Hl7+luCGBh0pYyhsSQtFBNCWHqrSs6mMhY0hqU9EAoMNPkyUZ
# DATA bmOMgTFjJUtR1UrS5Ve1bt7KT0/QX6Zk8ZU0zPTZvz57kjz7/NmjZ3989vT5R89/9uwx/P3k2ZfJ83+EP37/7A/J8588e/L8Q3j2
# DATA efL8o2dPn30JRb5+9gcoji8+evbF80+e/wJe0dd/wJ+NBOUI5Oy5B3I9Snc47rF2gkx9iX/kwgOSPNsa2JwfmU6bSl9yWKQTyYD1
# DATA 4HnuTE6GuXqX9dHO2WrnB90u8yfocoZ3bXNZCWusk+lUSDgmdCcReE/eR/Ix1FJuzYi5wFpA75vOiCL8gydiYiMgWmK33AVH0/wD
# DATA lCCbJD0WiZ5Y08Ex7ICSCKHYzf6gVOZtUS6WU3EWo68PexNEogmaQTdlvxVTaoDmBUpEpkCreJ1tnQ+UoQl9CZgLkNDckWiRv3XY
# DATA sSR6Zz5FrN+6aYv1Nze21m/s3Nn6vtvlQMx2xmG35n4X5cHlW0oTH/k2+IYHiyevRhs4p0kpB2s36dMZpJdywNm2LAoqrRZH7ZQg
# DATA sqEKaqVA4V16o2GUZ3vOr+re2WLl6tK59b78xr1a+bI82DtbrlxdQTnIbtoiC//z2Rdw/H8Hh/xjJBCfwYn/EkjAV8mzT4kSPPsj
# DATA kISv4eXXUBCpwaMKPIMnH8KzR8mzp1jiE/j7qVZjEylkRWEP4VBKahLgotIekS28PtTpRZWZNZUi0nm6S6l4N0WP0bxRryPtkXnV
# DATA FeBRr7eH3Tq0le7F53nxymIwDf/Hs8+Q9AGVe4TEDwgiDw9GCnNCJBPG/xTfIUH8KU3Glzhf8PPZV8++ApL4ROu6QUwlPbCjLa2k
# DATA jj57Kfl2U3TQVLyMv5dnrQ/25imuzlNsGNt/jN18NG/3DYnnu+D5L59/jGRdL57oCCwNNmlfWINNHbX1e2PC6KF/A+EcxskvZBM4
# DATA Fh+9ht7pcarcvdbYs6tTs3XKArytq40t5Qsv5O8t0V5h/fhHcvcH9b3L5RIcxro5e7XWP1Th6aVy/Y1UlL2BepwrRDe+PoI6HZEy
# DATA GWb3LK2hYF+rpefsAWxe0Se7y3tqJ8GslWcM3R9vwznavHko8qNq9k5C3+Fhfv6rZ19WDAVQp51O/iMo/AgrgmJAGZ49Rhog9AEq
# DATA V3P9h+c/hx32NW5P3Lnw+5fWrDKQYewk81iX9vAkq3HbU4hfdvuyUadPwoyzQBPyBzhasOQJDepzYXagx89/DlyO3WNRRImhAZEN
# DATA bWrHb2Nkjod1MUp3oaOvl3X6cGUoSHVZBTiDElNp/EX2LCiCh5E2pqwAfqUJLO5l2Jb4nMwfUIz+bTZDCn2oXkrhPLyUfsPDeP5J
# DATA ZNW+ev4JzAltY7yWPqO99XM+t/H7i26n68472MYwYU94IrHqYMs+/3nCJfCh3gmy3NTt2GqDlFoaD97P+u76FhuwgVzcq03/DVTB
# DATA rtJn6bnnnyBlh5GtbW5UzWGcY0PIiErp2uZma/PO1k5zZXFp8V5/a/2d22vvrb273tpcu71+q3V361ZT0tgQd/ygfT9rrCDuQz91
# DATA TmFqvoTOtHbuvL1+m4wVNAhmxTdu76xv3V671frb93Za2+s3ttZ3qIjIvzUq2jrOHpZWkHt367/X39m6u73T2ty6873vN5fu9d9Z
# DATA 2/q7N9dut26tf3ftxvdbtzZuv91av7325q31m03CmiVDDa8WSq4+FxZbIdLViwYZ5RuBtlUMGl3eqDIUrgJ+Xb1yZeVKsET/zrTT
# DATA EBvems9/xjsMdjDUhS/5e3dRTAOq9+wQTOq8eUYhHOGu3kzILC5P4QZhR+GFCF1GJuEL2DhfQb+fIM358vkvhRmUN4+UriXC+El/
# DATA LRNfyVjoGy6rcXYeGst14WkuArQau3sOf46m77jZm0zYBxqebpoh23RvF77aIzA7+q6Q5Cu31pYY20qWbW2YZaMcZJz72WjUBZk+
# DATA TY0uhFEkSfWhLLcD9CzuHnBgAeFXaJ9ZRUOT/QwdiFkLQkwKqoOb/qyh02s4c7e5nXfQiqYZUq4Ab2T4JnUlHuk3adf0j5fCssHN
# DATA 9TkRWbiXYOcAzXnCW/5Xz35NlBUfIa1FUvwZqiLgKAADgpVWVennv3BItXMd0yJwH+ipzF8ezoOMeDsbowk9j0xGzntJdqIcJlVh
# DATA eC8nxDR+RXzN77FzyD14l8pXMiD8B36LHwCymXiO4MADfwEXHH4E1eFthRP2xCxJfN7FraO4b/PMvFwFX0BffsH3hnQiGBbfwP4C
# DATA CCuuOlHGnbMUCGp91Hh1EXVXFwQ6FgjxelM3tUaxFKcbu+nNtZ21N9e21/E2SvfKNfWtbZQpvZ2dks6ukgTaR689bV2VFVevohct
# DATA rBVu0z/QyiHpJmL4hBkQ5NHwoeGleUGBswTS+XnidNzwVtIP9acWl7XgQVKkRSCRluD6E01xjik+0X5XtCLeKaDHUgU/wUCczD4N
# DATA W+xOAuW6OU0Iauc8rwa2ORmjtDI2o6UtK27rNgzPOr44FlYoATdNln0cVckqP/+ZLde6jOQZGFhpegtPTOGQyHjY6xL8D8w+/amW
# DATA hgOw8Al1WPWee7bGH6mLqeypMekzVmOexxpD4yaq4kr+tJFPV1qu9VjERvlP9ce9tMQOwf1mhwurf5QmQFVlDQee02DSjc01rgAF
# DATA 0e/2Bvvt3sbm/avqoddrGJzew/C5mjHh7vVj1aVw4mWHI1S5BPSKkhGTEpTLNB1qe9mKZRJgsEht0gemu3RJVcS2AfTxwitNzg8p
# DATA jKm4TbukJlIkFCuDzCmOX1ZEJD9ixRjICV+Q0vxp9HqgF3wLXFd81GMisT8n8c6mEAnrJ55YWjXrQnCOvZqR2CUhM/DiNzR2EKbi
# DATA V8i/Ft0OBdTNugdUt2xKK91+YULrdhbKcQE9bU9QFrQurlry7Nd88z6mrv+UXvxexvq5rOrvaSVIfrmBEoYe1+31nffubL3t8Uux
# DATA KVbpOgYyXvmdk3NlSYqX0XeWGccDZqFb9o3nMfbCFOd0XQUtGZ4lNJhgRFY5+IIZ9MKPyD+2sRB4DZ2dO9RbawUjrHbo1UqlmfSF
# DATA dEDW/p8TksNZPH2iDbm266ejstFSFHFSH5LM+zR5e/37zXfXbt1dV3oSeOB56pAkoPNf20IB6ysxhp7y66JgEHU2ghqmDCPa86/I
# DATA yPYZMVtfs1biIxLULeFKdLOszUHB6/fpHEIJubqq0TC5c9zGXHnF9HTqBHtiKvz5v4vYR9pSnlprveipNwD4+sda8FYe9dAz23Cq
# DATA YiqMQXVhql+0470twrfr2m5Jssjk4jR+TiTuJ0pHFNAxpsc4pq956DCoX0akWnNs0VLWyo/by1eu2qPpdI8wmrGpPARqUqRsvGwt
# DATA uzBZwtLRftwOiIfs4HjSfx8PGbHRvfbJfqfdUBY9ysVgxR2UK8l+6uvTuUc1jlEuUX3OuOT9cfaQ/9K2Go5EbeFA4Eo1nrsivA8G
# DATA 49CrV6xmPU5WwiRvyHwr6WzRqRlHgvZguqOHaLLGD+An3mBDY0ncfmsNZm777jvbhuqilnHoWLnniBBhDRrXXDadoW7OpQChTWOM
# DATA 5GQ9oY3+mM8obyg4CPqyZlMsDrdujwOjIdiH2Nk+5ctpkqSXuYeXyeHf66Vak/uERtDipTHzXuFbpI/G7pSj42YvEzmIK0ZKyxej
# DATA wQNiBYO+214MZVabkCO0zXUXmkpgHdrVQ/J9LSdJyVudMrrvDR4UG0qUGYDYeOx2lKMpXDlFpL62eBi6LkRt/PzHeIN8AlTrS4vc
# DATA UlLGJs1gPWaHICtwbCuqF7Kt4WlALHCDKztHdCz/4vdSODTuJSr6p+3CIvWKNTqaRmKw1dgUVRDQK7jvjbd4jeOwa+h2IV7C48x/
# DATA qFy9c/1EeBunoOZW9JYltRPvWpvr4H5QF1OlACOXD2Vk7TmVkPMBqrT8E323/34fo/U17Kt8kXrBRTLubzf9LWZtL1K1q8VwVwAf
# DATA qRXgu9xXmtCkqZuOz1c4j+X49NDIJEYfPyHZ0BpK8fBvE9wJvpIO8Dyk7nKr+yFVyeGrmDtiVOoywewS9Ua0BoqnoYp21fISwly6
# DATA Vy7Hq7SG6+2QspHXol/SVaAUBdiDXTtkRKYN99lhF3o2IhdeqXqPoz+xVSL7yl3DBM9Jl2QM0i1nJfQ3RbtyyrcWSex3D5klsCZi
# DATA ni/92UAdx65kEUnZEEdpaUgI4UZ2OekIj57L0xiyTrrnUFf1Ae8j3BykCtoacP5An4dwh01xvLQFqiP5wNu78x2o/1suVCHJ/wiU
# DATA 67fAFIOo/PyfDBVjVSUQc5KVgTsDcRRZ04COEw3UFJJZZ1fEGjq3oGsCEWpPF6UbRGaT9PZ+PuhhPjVrguRLXW8dHyzMdUkARz7o
# DATA 3adMQXlrlPXa4+79rDUe2HFSyAg4ZcmkGoZaOSx9VXMrU/j5nwlDbBwAmYl/jBZWmllSZKD1noTxZ7/Fe4ellkc0348tM6IarDo0
# DATA RKzC63B2h+nq+iXUDdI6yfgfITkt7rDLprtztSA7oJ9NxqM2AknwTlAaCeBrNZYMogjh/BvbDKIJHvUxxJfzKPXap9koTzCTa9I+
# DATA HCOO+aBPCWTJT/S6gLVwEDqjreiGtKUm5mBj6Ju6MdV3tdP2Sc++Ss0Lfs5hIdXC7wrfw+u9cBMbZJ16ovXq/kEoXOKI72lUvyqt
# DATA uefSWggjBlo7i3SJtEIzag88BGX1KRQEOuqFbwN9uubGb9O4jDyKB+4sVehJaSM5OzeaEGVzuLM9zeTg9oK8U/2ZldeFnO0j4mif
# DATA 0ulErla7uSudH3EbeEx+LI4iX6Ka4bE28oiB4nEBvWVLG4vvn5HOjdWWRIufOIoI1xPGLFbMLiqgRerkBXKkcGVxEcW6PLnctJtz
# DATA wZEc5H6LXeHUyeRbiaDaMi6TAA11+1VydtXTK9heIM/fZxClQa+jUZtoOy34d+osJ+yokIJMPakd/hEVys8/Vh2oBrIlR98rfkK1
# DATA Ki7U5vzKjFIhNXkRdnM31XOO9jRDOWVU3JpTCnlN5A1NY65XhEEd0PwI+UesrMw/G861UzwXStVg0VLFE3k9ME1rL/pC8sOcEz62
# DATA 2SajJHSUayGn1ZgjOlFtY81uk78JwVg4bF6xsnSGo0bhlGkvZYVErc+W27I/CFU+ys3YL+NirypBkgq3xG/8+bqIEBwOcg7J111L
# DATA 3XPSblD+JbgbCMc7K6kgDSuQs2ewBsSEpNXHau1Q9Y/ikG1tOqMb7FCYuUrSQjAFpd45p0nBYgU6qV/DiD8l0wcbjR4pN9UkZJ8e
# DATA h9oolRDU3bz6cM8hBFDUJ1tp1XbBAP5CScA+Hebb6NZxX8c3jylDM6WOdtjlqDJl0wzfEoNVhzlYUsX60CcZA20zjPbkxNYJ2TNJ
# DATA pNXqmmuMVwVnkc75eyw+Pwhw2IaZOwZW09Rjd3LUPWmTD3Uxg2V1T4p7EqKqRCyJ0/fvC8w6Yhu2+8lElDPquiWi63oJKIJu95lz
# DATA 9/jL7cZH8WHkZ/bgiiOmcNu5kUvyj5G9XnJ45Lju+Z4VPWSdEA0AsEL+d25DrJs27Sst+O07N9db2ztrO+s6HmZjfZtOrBBRggfC
# DATA G1Y6Y8ZFSvYi4jpjeThvk5sKODVa4oDyKXMo7QfHPq1tVL750ooTk3CZk26OYNVuVBir+vK4gVG+1wKJRzckVgkn0rPHSK8UKIyO
# DATA xrPtIOHUsVo/OvgmzcBfJ4uDV1991UjEepbtAPGtjFEkBDk4u98dTPJk4521765XkknOiRHQH/BBZqWL7o9F9weHZYhomFaNjHSX
# DATA /GgyGLeTH8KWwIudFvIBxYWPMpjaSUbR511CLcLsXR2RYiksYzI04eYSjMgkoOKdPHIn3HPPqJLP3JK2dtCdTJKk55cA1UVKX8Fi
# DATA Ss+KFojKVQKZTfvQ9tr9FgNLol65Jdx8iYdW4VnGmP+D4y6lgbdcOQVzRAhCp4lbWikO5IelomxxlfTCViuw9GByTSgPKh3yCscQ
# DATA d4FFah50EaeN1vRBe9Qx+gS0/RarhFmtTsEmMpxp5QLG45/JBcNW+PyBraMcKfZIGXkT4tKegPD5CXvGeFoi8hMx6vFfFPgUehZf
# DATA mWyFhOVAyMWQ4oAOc7JnJML5BwiL9cG9VyLQcLb3vONcwqpF7NfTZ5+zFRuVUMBRkyHpk8hUiMCCgjdFkMSGdp8Dkynfu14qeVg4
# DATA ennvjj/mpX659EbjXo3/LJ8tVTjYj7+eZ9DK/ZOdkT4i80V8qGxmCsen9lbLDNTdbsFYgy/E39C9IsJJ8b97wdnxqynPa1BkM489
# DATA U67Tb4T7FuwSclpjA754zCRAc4HbLaFHA8jxwxKBgjlu6TW4kjAOandxL7mUrJZ3G6sem4YVB7OCZ4LfTB3fb8QrAsXsR7SFZbkl
# DATA 3kiPDPVGn7E2SQaOvh/TLJDXWW+PlOJ3mmLAlvoxHybHC/kzUew/5YB01viqnWWwoHP3+NhvpDBcgS3vA3cbRr5RWXb8ovJ8zf6i
# DATA ErRgrEn+PrUKWT4rlHvA7qFQMqdOwSaCd65rZ//Ub0WcJaecABMU7NrcEX7P+ENoV02nG177ZPiDqXEKacnV/9Q/uP7MmUm5wCDt
# DATA vgZL4Vflo2PyglqLMX9b8q12O8JpUM/0DFiFwiFZfsjBLo21dAG/FMe7gWO1/4l0iB9xbKZHnwIDzhMdT+hTLs6tgP2lBB3O8cMn
# DATA 28xeIVSxe3icl2z7Fk6MndaAJ+KCmkEj726jSe321Wz5p8V+pyuF57qXBbMczOe/wfzwFGjv1z9QYOGnQSTH10SSPqH/fvzssfA4
# DATA F53L4ZC8KnY52Yn4pjebpufkuBfYvGVHOJHsuP+4QrP95Lfe2NaOK9xt8k0wN/8DhvQpBVc+ev6L5/9diLeaHxXSENW6/ZHjWqAC
# DATA 4RrQdfpj2rGfQE1PQjbqCx3zIgAvzYKoMXGx39yUgEELXFYYhZVlpX/mqkjtvLr42lU1KwfHvG+oHfavY7vbPUJWu0deKwSnuhfO
# DATA yj87Iy7YFFFt9lO6+cgZkR5YYyjS24uLxRTlvNZ9FwpR4h3pxNVFXTf2orAErIwkzf2yTfnEJW2GzvJfrShdn8VW8/KV7LMPAz1m
# DATA QLqUKlPrtlRmABk7P3eGTx2rBNJRnq2jk+8moUmWy9r6T/wZsmLoNF1D0KP3s9O8tHtJ6pEm9uxPatnDMaqC57MvK18+W/3uWS+0
# DATA II21NwJ3s7mN63NcHKHqOB5op3uq9N5nbBohN1S2/qFHGCvzGxFft6Dz2kNZkXxM9U4T4dif0xrQgdTMjUrVxGE3vpCNO5T/Ksfu
# DATA Fu1q5PrXmnPBpflThVLKGNTurCp/ZebTqTgrLad44POIjdv9XODPF7H80IJqsN1CGy9htUQXeYoLjO4srZJt9bUdXIxnDA/WWUmj
# DATA zbE9teI73z193Gj5mz0J5gQAD4VBLcYHvGi+HI+zb+pcAP0QV0zEnqt1smyIf4iiyvIUNAwV3uxpRVF5iRZH7fBLzeBhkStOgX/A
# DATA L5WT/FdkVsPLnZApEoyVgjn7LTrjULioCRF//om62m2MBIsZjDjBxLk2dfibalZ2zQHfo7Eb0Ir40ZLiQVCMG4BisypfarNE0W3v
# DATA sNtFeyU7PMxIQQidLynN4SxyNc+IdMXTxlSs78Efv1fjIT5P+7AWrr6RLR4VDZdAq3Ftdfd4gPzcibMOQ5C4UBCD5NSLYy1Fovdd
# DATA gi7FPUQAZzq5CPeuOzBWm5qsBRo1Mw6lTe0NXMVUhGk82LTZJBGlkHhfQOwgFcmXHJGCm81EO0mkmoTcxEA9LBjh8NwpguXur6gv
# DATA 1SiD/d9FBhQ3r7eikj1DRZTKYvwNLcbu4l5tpNGK6El1SeMXNVQZezmstggNCX6Nj0YMJK7+/pHAoXe69BjWFJMBICY48CgPyVGu
# DATA 3enQE2DIssPu+2nUOvns3wtPLh72n8LuR8b0JxSrBevzBUeBKg1VwifoKR4UOiIUgIblCEzrQ/Kg/IUtM31iLYysw65MIEZy0V9+
# DATA gdpwMCyl+5NuDxNpkBHBsvnsHHdzISGIE4ImhAHB1aGLEyUH0C4e+Ho0HPTYxI03puIVrPpGmA816+P+YGBisUFhXoE+9AghOHsY
# DATA vAMV9inxgY4fQ7hiuBBr4QhtiH8c59mlS7GAR5/7Mgko8A61xKWGCG8alDBF/X76yisqNllvUfuWiVFd+/7Q2g7slGWWsrsYVkyS
# DATA /F6sz5IKBMoyzJVdjziZ8mdu3CwpxvmmsNThzBao3sW+W3AD6i0+Oex0GCqvKFfh1RslDMUTNWUtwzvCKfyf7IbQa1c459rkOCLq
# DATA qEpu3N7eWbt9Y7218/3NdVxWpGZwQoiQMU7vgMH2D46zzqSXjdJzX2vI/yvtDwa9GVtPqDBzws58KvrcbCZFVWgaVC7ogDXzMB+i
# DATA G8WW4Jd1CPkUcltq45edy1bmCfUIf8ZrVzM5Jrb2ERvwPiecuifAlj6V8GDHe2r65cuwtnQsLifp9dA2EmpdneBRNpNpZ9rHxWZU
# DATA 7b+urcGui1ZIDxpW5hviKSPUxdvDPX1lO5vY6M8s/hK/cLRl+GBuVdlsxvPrGOP5JI5JQ2bmLyRGfwZzPYV0zyL/Mwg5i2IHvTbL
# DATA Yk6LU0kDzKj+zibolCdWXsTO0EsEhBNnW6bP0WNHYlFghlYURWibN6bd3+LaRIArrqsN/qVIxWQc/EpxPWj5Y2C+C+54b9efudPY
# DATA SIjexC7/czeQwhWOScq1sUx1/BQSuqZy4AjNe03WhlcSWzfa3CVhnlV/5T390qgQm3YBK/NUhO+2fJAJ3g7R1QPDo/3lDha7C6WE
# DATA NygsuMmEnpFOjL6zoC7/yBd8sam5e0/uNL2faX6nqN9r51X99+p5dVX/WIEX115r7+85T9TfS+wnpxuLkxlG9ZgK8xkGRjxKLnY/
# DATA PCHy/4gdI36CeCjKFcDgqf88iJDYLVgAZITNsOzQiTPtKdFIljB6R6v/G77fKPES7LkpGifZg26mFx3QiU5Q+m/4mDVrpJgyqizO
# DATA EIUOXg2lZ1HRvvCER4XdklOLpeTPintXbxvPq+hROFe+WDO1+KQJV1C6GhKFfgZBHYWWEAuIlwTNmC++7bbJ6I/Xznf4j6vnfycO
# DATA +vdUbDN1C4VcDwBcJ+MJ9dmRcFYVluUHTPtRX/Fgr4Kn+C3HvwbNm5jWAFbZdNyDRHKvdAfs6Gu8UbQ+gxzBYoacBtwHIDt/SteD
# DATA uj7oXIn+1WBSV6t2gE8IJVS4wqb76Ctj51bKIwppd+KDAMLc4HzclzQjMYdBdCQ0WxJ/ed5OBExCEZz6Xe5Drs3piVcYKfNHdN5B
# DATA K1vhlRvXYocmR+zkrHCgklWSh7JX9EngK+0aG/SMHAQAlaLE9lpxldmFLyMArPNM0NccQENOXcIsfWFrtqeYrW0n9d1L3DFDdYFn
# DATA uGQGK1SX7Eph+KXltx5EH+nsq8WGBBM/EWIA4YmQKmYE4LjYQMqfwbOMsKeDuEiKmZ9t/zip6g7+reQNeMz38JQFEH+xx1jcEAkn
# DATA CJEg6nVA90l3XHQkxfzRckGGpp/iFz0S88RaUB1elIUyOEcC14IN1Jg7bja+ddhSHURrhkEe3CnL0k8PjKWff85PmmaZ9x9r6sVQ
# DATA c4W7w0HVMW7pNFGuQ/psG3qh/7idgSd0HTclzObySJSONlcxr7zZHP6H2D7ZpTamN7mFc+TpQOleT9p94MA7Cao9rLxx4rTPjaDr
# DATA IiYzx3+VG7ntGh7j3Of0GLwQMrnaNfILGAhM3n4RJzaL0eZHF8Ew/wueXNG4K8AyYbpdW6y5oNTuLLC1WkSUXc8fk5ctY6ixp/EU
# DATA kjl91vhUafkEKwid8SzGJMa9Bzm4bZc7383Mu5IdZ9s9h/FVtVzAOx2BksnBXnAhUIjzNXiz90msEzEbMy+boyPCz/a+IQNHBDAf
# DATA 6A6dpfMY5VMOAAoTPsPqsxYGcrWYPKlArpIEuyCxulDovYs0xv84MGN9Ax+ObegDodpz8VPkMPhRe8xzc284AF+qMTGmRRBJ4ZHn
# DATA MrM4WFXK8N17BjxJ8erzB20G0XQ6hI5mJRKz6QNQ+QhBZuizUIIs0IFvssNBkOkcpDNAJAKJyuVMXDoaDDoy3KnHUy2r7Xq8V8Rc
# DATA hRtxvtDR/1XDRov3DIeNinK7Tfuhl6GlePCgjykb++1hfjwYh8ZvG/M5vT/oTU7UdWPcqcanQ1QxpfvdfofMZdzphp1vEA39vE6N
# DATA xB2aMG0vFLrO9NZ8ihzhC+niEtfTtuGSH+2AS+VoTza8LWpr5PiPc5dsRMPgPTHRD1Ln4c1DaMxJLltUWqOJ/qmacr8jMVxB/lW2
# DATA riyFScq/1DXYmnAWUBUEpXwpR1kva+eZ5KxuLMx0vPTAZV9PVhcDTaOWrfuwcUfdA+0QCmd4cD/jPJKwsVlxL13w3UCnZ5557dxE
# DATA rtFPHb0mbZaLe6XizTjCTMeWyYdOdJmr+8LPLielxUo5uZSUVpOqCH7wvBxMNNlSSnZw5cwYTj9sMxhCKp4uFTMY7Zii/GQCT6MF
# DATA 11XJwXYet48IkVTqqI0scOdG6jG3CkMZPZo4mRV83giBlKWyoKtmN8xex4VCxNS0RNZnqesy1FWGKqql+8Hj8hv04o1G+6RzdfWD
# DATA 9ujk6io8pHviyANlMrOjkEc1SL7RF1UsrNXgpb/+kyEDEZdM5W42XPPcTv1XSo+OD0a17sDkkaqzV5f+Fe41uTZaAqBuvDk1O6Wb
# DATA NgMllIqmv2FjPhIGEpcWQ3c7dGFb8HxmzozHmfZBoz+qw9Hg4an3s8pC/ch2ULPc20JXN+Phxk5v58FuNGhic3vVoIMFRaPO54gR
# DATA d8CxPNsdTBmqO+q6QYZvF7F1mn9HMD6GCkFLseGURF2u9OZqG2kuCl/Rv65ZzC4W6UOsY5Vob6MlvabwngKOxuml07dz+9DYIjWP
# DATA GDN04B8sg3JmF5lEOSbtHB30/Bsw9yENmFMysdPyW64nC+ggb5bKTtLplgVHG960br12po6Wyedd/J1uX13VBv1Dc9xWBwRJxLC9
# DATA ViMByshFQrmnO8BrJYLuiZ5no8jVPYm8s6cwDtkgV8LofQHHMH79D6tmv8os+RmrrCPKVQRe4Q6qMJ5FLhfaoewd5vsB+mNX7Lpd
# DATA lzaAWaJTMDGxD3WpVDMmhpoPu/0+2qOjW0pIu5lWh7DLBT/HzVUwSInz2o3hN6ie7c0zWv1mvrhYe439WHgoWBgPj58psGP7TSG0
# DATA cqk4ttd2D1FPy+oKlGGAuMKY4UHFTq+7s2/03IQ+8NjtK/481OJRy42Iw/pcG6aw1XJkF118J00/Mtw/P8pqzp1zyL5sTK+djImW
# DATA RrODnuC9SEY8yQrou9oaD1r+kAvfivvlCrdkcxEw1hq7I9SUHid34sDjXkfKelv23UMj9ZmykZCmRO0MFSHu7Y54AjNvSf2NeSa7
# DATA oOHOygZvDbjLhcNqSNfPQ6Z0jviKubZrrAPOxF5oX3p9od736BjbazAYHVGiErO/aiyFuaAu07e6rrsbEdTVy3Lo9u4fkQsdDw75
# DATA rBi0smPYQP2KuMkroRyJnzMxpXAYlYALCZmp1EFH4Yw4AoLyhFwqHwHfx0oIl0EshYOqBJxNyKy57bneCRSz/wW1SLxUUdQrz5C3
# DATA L7SnwSyNivwb4HSpGnyfV/X8dRlLGCQ1andhRe5ys+9yq4SlLK6vLp6M7aOtstlj1rb/zo7Gjbir6yP6jqcAPqyIcxIZl9Rb3ime
# DATA u4GCMLYNwNrLyLexaAQmPV0VY6iJqaSmWmNixpH6n900gotlvtW6YCSqdpWqi6YkMJ3HDt71xeB9CzHl2ypsMq41jaIWiAc8wxZ8
# DATA A6gEqefAcSH0Be5cgOUR9bPQeEG9Xslz7wm8HGbC6qN7ThDD+vwXGMmmkskbjFl+Y6EwGYOPbLYiNAXPsaRxIUxS25ROyV2+ST9N
# DATA QmFEmAYG9VaRcpzUjs0Fkxzuq/3TJGuPel3isYQW53xHZ+2OVd2A0B6HIMO3x4Lg2IXKuycZfHWC3HF+3O4MHrh4s7UQZsH1G63/
# DATA R3qN1mf4jOo+/6d0GZ1jz+kBiNOoWQTPZ7Qe8xh1YUltaBJxIXVPQ00FCLt1NSKwuy68QcxNqxFANxixwj5I4pM86IMM1vMzPMS2
# DATA hqMtUB+6/TH1FfeIlz+sP2ECTCjeeFF7kErstGLlOlBxKZooYzyKBOT+TvsJWkHVXzu52n7Jzy62K/T4XhjpRQh6xNDtMgyRxFCW
# DATA 7+IUgAd1IbpOscFTvENCJCG7qP3YFDYVxGr9SwJHyPWOl6AigMUAYq5mgIfiuiFFUZ1463xtYeIUw6dMAYJwIwCfuAPweb9GFB7C
# DATA Ye+inhBEoaeW8PBELIHdSHBhU7FEb35j0TJecyVz0oqU0hZsBdcU45VNX/3EzzGMJu0ZdYlOnsJoeqH8IVNyh3ge5cqJbwpJu07g
# DATA X5w3Du6/z+Hp71X83NfMg3lAmvTIIOU6ST98j+F+J3tY0ZxgRqbBtkaongmbE8uG83py7RLmwKH/THEMN7BR5PL99PlPVQ7YT3ms
# DATA 8MBNX0suOGi8iaDkqNwZDbeXlUSlo2gkYcoMyVCHk4AlT9iisji4urh4XjhwD7UD+qRUooTi7U2JDepdSdibohk44JcjfsTRnBoV
# DATA lZ6qONWEHfFCS671G1CT7TShtuls15RDcT2RCs+nuVLYnGhL3UsGkI7vJSsTKOGnA7vbdFJlzKR5yoErZtYgL0rLEtAwRMEyUjRi
# DATA jnxoL9Xxc/IXbwUnWqzAm9Lw8uuaJIN0htx8niCtSTC916mSShmNvD1CZSPlTGU0d6rUqgtnv5asUwIxZBbgs5xA38kTrNcRSOsh
# DATA AnZQI8JRkEf3uBaHWQ/5rVne7fZZiPOhgqD9Z5G4fGnL51UV4n85KBFC/c/vn695qT+bf1Lc698KMZb0X+v0D+w2J226k/jKPmHx
# DATA at1zZxECVIopObw/9kCELLbFhikgjQbDGLjDYpVWp5uT9FuysO0t3aYmKIJpr7hd3Mw2mr22F8TNC1ZMV8SGIPzkbBOCVvl7bqAX
# DATA sjxomsSNinJFygRX/L+EGcIJ4tTzQpdQMZl/8sh3ILW9MCi4FT82ie2L+OVfaK0LdbWFZ6kkP+QGGIzeZ9BqV1k4v/mkJlWghs8g
# DATA OEU1glLSUQfqDkgP0npa4MtvZb1PaOYYVulpYZKvQo6pWjXXXAECKj7Y02ZueSB86ZzzwpdBi+9MH9qq4jeMR6ukJqOeDK0p9DON
# DATA E/V1VJb82AKi5sCVsq/om56s3JliguZ1wGafJJYKcPYUR1QpjKsRh+SdL5ezjLcALkMdRf3aRseN65SUIigcrF01ppwwdV0P+HMb
# DATA 2hiFzg/pPP/MCpyRBBCeNpR0k06PuYXW2+vfjxyD/xlv+AmrmjG3LTcJYqRdj6MZOCOooJO2wALYbJBFtQM+UHYm+yczDW0osuLB
# DATA BHhuyoJ567gCNBLtdGeEQXZL5r93040OMGFuxY783YAjw3XsEdc/HrUtpIDdvfMp2a8b7h2Pkn13czDisJsh/GEAmMj9ffPOFkFE
# DATA L8P/UtfPlSqQmxC60M/hnJ1oZ6n4lSiOrI6LVMUFN2CEkTTVnohRgBKb3fyT7k8BZb/QLWj5mwg6SrG/iYfEHsZLzQVpWAieLsQo
# DATA 9YQOZoe1D2MM6irmDSNiMXof4s+z0sF8M1mePXENl/iV4yBf5I/h+mGcFwOzTYVjK8XIKcN7BdsNHwfscmmKA2j5RYG3PFocATEM
# DATA exf7YhqqYeCu9KJIlVEctG8Ip/I/yv/3RWFHdaYWl8ENc26zPvYL9DDQZsJfPft1JRGMtaja04F3+gagA8V3mQ6667RVhL9nRK6B
# DATA 9qwsOF8lqn1OvD7LBVy7rled8uax9aUlq8L3mt4V9okgAF3yOB3rzy27ULBVFBvPmHymK40XOIwzAU0vcPzjlz/DfE/d6cZvZQqv
# DATA 6igiRoMxMELstwiHrKGq2IUfHLAMf7DJ1eLMSMCQF/LBeXHduxYzQjQShXFkVuTTYoalHNPfhHjWkcMSBcecGbm8S7bvmhUe00yR
# DATA 9KGTTBP1CGZMBSX3og3aiE2R2lGdpReCRDW2wR/SiR4zkY13eu8CA1T2O1w4NSB2y5B1rhgvDd0fdTurFRdOCCqOKa7IfCtfXnDu
# DATA zy5dgkeV5NIlXcN5mFK94hxHB0ELvi5BX4c98vM/hiuEWQ78q4X7zWVVc8OlqrJoGx7gySqpJ8r6mecPOOE4o+/lNcYuO84ellaW
# DATA yws6KQLxXTG8Pu8L2OKbd7Z3vru1vt3aXNvefu/O1k3S/HNDXvSEVfju9voWBVFYt6V+efNN95VfiwcueGjds416Xf1onKlunP+N
# DATA od6d/caV1ZXlenHt39m6c3untX77ZuvmnXfWNjB8Pz0ej4c51I1bzaxIurl2e/2WKabf+FVu332ztXn3zVsbN0xhh8OajHp5yVlV
# DATA s/J4tHavNVDKeuu9jZvQs7U3b61D79a/s3b3Fi4NsB+TLBzIO+s7Wxs3zFy3OyddcjJRL3DFoiu7vFoOantv/c237tx5WzZE6631
# DATA tZtUbXRfiKYeDipGLspm1iy0e0R5w4Xc87A9HmejPgXg/QAnfpTVCJ46w5Nfpqi5Zu3SK6nL0Km8kfJ5hXqB1sjaOx4Zle7hJ5N9
# DATA U14S+7UaSUBgVGWHvfZR3qQqpyS2pfovNwlgFWoIydVlemUTB/xEiAEhQCAt4AmmiM/9THnm8Q8lLcsrNwCSEiMp+Fc/VxL+fjm9
# DATA N7rXR9zXly/k70eApVrhcR3deyRNlChFzQ0r2aVsSHYEasc/2MYoLJ1j0xm2T9GiDYNDM0QN/0arVp5dXa3tX10VK5uaFoUHxZFG
# DATA jgd1JCuc1E037ftlFz5H3u2+LwyDeGi1b2Sj8WZ2gifnhw/Gm5N9oNtvC1Q99MR6jT/hDf7ykXTZHfZdXHf2gnWMDiXzopLsnA75
# DATA z2BV7In9DFV+4gBJ4MUq9+IjyizAKkGDLPcIoWQQMvYj8jT++NlTUlaz3pYgnJ7GE57Kzjx8WTM2zTPeb+f3+qZDzfRMEF1hT78M
# DATA e3h7/dZ3tnfW12613trZ2dymL2FJX1tdXVmgqtZuvAP1re28BU/T+v32qN7r7te1JFtvH5xk1QfZ/mgwGKcLt7+7cft7rdtr8M1b
# DATA a9v0DRkkR6RTz8n42dqfgNgv1u8rS8vXYXfD+bLOE4lvaMcB2a1TciNcEUQNF7GaHcA/ozRNF2AP7SbV7STSu9GkX6faavng4P1k
# DATA 7zraDBn+BB8ARWy+8koJ7vekjnJEvZ+N65N+96E+pC+xCegwSf9bjgTi5VdekQ9fTj5I4GoaJtX1H8HMUCu7tT18+8orqdUQdf4k
# DATA qVZnd1B03Qvw/7OH2UFSF3cuYsvIR7KWHydUPqkeISxodjIAweLw8Hq6AFOxZ88irkyL0oqXfCAarZUblTznZ/RRc5YUKThI5fBf
# DATA bzvg49EgNZA4iJDBiDjybdCsPA9droNW1fTL7wD9o6ReBFmJrC/IeBKnmZ+SAwh6fDxCOT3mI43nobq4pCmogkST+k/ex+rJhWFx
# DATA 8OqVK5WEuuKmUj/Jxm2EvoMRq+/Y1UGND84DXGij0gBVv0DtMoYeJslYfYxuEYhb/BIImiSAYyGeBruI9pxYXF6ed9CiUEDr2iNv
# DATA /PBgxgwcHEOTJRq8MnI+aHfHvAWIFSupKNjuSTaYjJvLi9IxvA7tGE4nozahawCf8Q7hHbFuDK6FTrsHIqqllKZKtAsmXrCiplYV
# DATA sK7agoj22sh6h+hT3KNy1FCMGhY0GCvq2j2xdBR4KRQArI7fpCcaswdure4hCiDZlDyFhCgCJfM6+hIcHEMFtSHcblq3b2oJThJ2
# DATA dTH5tlPG81D6djNZWllafHV57qNkuyqF9xjvrO2qQQ/Tcb6UVQV1M1ZvjO+LqPCz9qEwhCr3eBX/9+Y6XD7JjfWtnY3vbNxY21mn
# DATA p7VLb9C/ICkE79KKapI4z21n/bCZYMC/CYcTDEY0dZaRUJmxHg6V9gPvQbgIauLUlOe92ub6Oy0cdms8AKFhi/4uYSdAsCiXa53u
# DATA UZarKaBeE1uMX8J9jj4NAu7Tkpdwq5HzABJ5azrLTg01QR0jVjn5gOt7d31r4zvfb33vyuJrQOphymCT33gL5CHnS5BSuieTEysD
# DATA OX67c2tboojwz/tLrWUJkGl3YM/hJkZiUINbazBGl98S3i9CH5i6HKMFmQkEksGg+Ld1ZW6IlfDaqE3Aj3cbHsrqOOagg/AYwgmo
# DATA aYTx9dEXadAvldKl5Vdri/D/llLN2RtyBjNQWkb8joel2lJFd6vqdxkzirdz4C0fFPjZYCfUtD4YtYct7lEJvmAbBvBPimg0tcCJ
# DATA dQIzNxkVKT/MHePsNf4E6eAwy0a0zfa7/fYIdsFgdCIMut5veO2ojVvcjJsZhIFpP0SnYgciEJ0yMITuJyqnk432C9ulyuSCcn58
# DATA lJYLW1NDyDO8FXqlw/S76ztABPEk1pdqSygwvQXT1EjO1Gyd47MbemkbyUEP/axQsoL/w8SXJK6Uy9NmcnlxEYlhlxTn3AUgwvdL
# DATA wMQqI0d5d2kP9+jq4uL02eLLhMGLHMlQS6oic9zZFoHDFj420AfTlz6MZJbnjjumexPRYcAtmveybFiqLZsgIrcgL6hL3uw88rKa
# DATA HxLE/x8SC3z4K85JjAIOBvjt3Ngkvyjk22s/BDaWAJKAMFW4yXJZkr78URICIJH9uUr7ElJcNIv8jrN+IbtC7G6VbUGKE1EiBNoi
# DATA S0YXlHfR+QvaFDerS3i+hA1ojQ+GtPvJ30z4jVZvMBiiJxmHDlYSZGxaaBnC69eJJ5yl1xv38la70xllec6+LClKGo3ZUgvQ1YRs
# DATA WS3UVQ4OBj0TiacHFE9Y4yogdGFH/o4Mlrlp+XYWW6S3yiGFjOJqJWexT86V33bgDGMZwFRM3E+IlfjSv12/dqxdzpQqhTP0Y5GI
# DATA 9mJDicA4hbD5DtPdBlwLzlOHPQzmAUUNZ4p1aK2zbaxD6HZJmMVDc5E0CqaG+qL3SY9g/1B8lgNzmHL+IXp8Jg2cX0eRFC8/eUBO
# DATA sXYHVHgqcwYXqFl/w9fPnA2x8ltrBNX+Nyl3akgCQEpOrfJHkzYpuw9BgFX2+FfwDV49hoCXk7MzJbiuLi9dT8610wQUx1PJ3/zD
# DATA peQHZ3ZHzqG9N0oNdpotv/FKrCJUIzCXzgeb5kcLafaRd/wGwq1hGBE4N9cWpyRQIelK4mGfavXdo4QyozzBBIZOFiGJmv25cNh8
# DATA LNQ9ax2J9mR8PBh1x6fW/BNLq3u1urrCZp/D1MyuPhSpJbHouRjh2vBOgMlbsDaMOmnXFv0dY5eiY1dQRPgbUkznpMqwVRSrq6vX
# DATA F2CBFma0HmvOqZ/mwYy3sO0zsyfPqcoBW3+Sf0h+UL9Xe5D1elXChmLNFwhbvV7WP8rqLk73K6qnbEEHwnzm6k+kB87xPB1mpFuu
# DATA w2np9q0C3by9jyEQLLhBT62XY2TcyLHxlcmomzRXF1f5pZwPPYC6te9XFq8lylpyprfM+Suj7EeTDPUNoy6dC5x5czYY8tBT8V02
# DATA G+Vy4u6Ts5Dw0JwCrdNXWZ6QnFBbln9XZGWgyCgjb9xjILfAu76f6WHP2DJwpr0tc+Z3oGBP+IuPvbBF8MhdDTW7Urfpv/VlC80K
# DATA BV8PR9378Nr9dsb04Notz5wP3Hb1ST6qw/SNMmYp6sfjkx6/h3UfUDCP+SRDlrJF+Pewj5I6/KdmfdDptI5ByoFJ/V71BkvOVdSD
# DATA V++wOQw4kLzfPTxM2r0H7dM8+GoLcRxH2ai6Oeh1D05RAdk9GEuAUfXBcdavHowGeS5PnGr0Pv7BPyT1hzgB6MRft8/ZQa+LGCIg
# DATA kLX2B51T1l4smqNyNBoetFidwCIcnIPF3HuPQsW098hd019wdKYxcNRFYuDixxFGce9erfTGSxZJoaupk/VPMfzyevwEe+cd/1Pn
# DATA Uy8HFs/rwgIbPTc2373aur2+896drbfxTtNdbHWH96+2MrSt5qld+Mad29/Z+C4alqnttAO7k5xO0/1Rt8OofFmfyBFUsQovhDG2
# DATA nmL2dWKk7SpagyFlvzqzXf/62RhdYmpcd+0IjgqsOOkyVUVpvz1Oz6UqDfxz5vrTYdmqjAY+WcIP3IxXNF6RB5TfqW3cx5RV2P9O
# DATA Rfnr2mEXc3iWylAsR08bcFm9Zb/IAuhWVSjAkWPGYWPz/tUGJ1fjMAdlS3rKWZIpdbUkcZH8A9rbmh3PPBdQ6EFkm6ADqnTEiplF
# DATA 5TZHQKiXu+G3ex5g1WCovEXV96x+tXdEJPlsKVYaN55sQc7bJD/IEc0pb29PjXBkQC3t/0359qr5FvdypOhD5C7bPR6B+47yP9O7
# DATA WJPe+Ga7i9rbmwe/lMYqlvkOPGxnHrMKHzOuG//6E2rXUwiEOAd2AmOR2ftyopaO/ozOjIoWopTZziypHFVS4HKStlCnEG5CzlY1
# DATA u1g01EHO2FNKBsIzXpXz83S2+Grrswoi2p/oEN0izL5Yegyd3rAoPQaemm/CB3k2kpvTqmwF2lm+/zK5pBGJLXKa5cm36/CkIU8S
# DATA 4nm2lEaIZFQQdiJ+8k9IK4WW+Oc/FgAqgqia5UILomQbPUp9rF9N18sF2bPVh1EXQatW9ockGdLyg1QFHPKov7KETlMTVHVe3Eoq
# DATA N1LKbZ37IUPRnnu30UVuJDEyhkl0TRCfO3XRLZKf5gfjEGhZHgdXSMR1k0sW+mmaBiiTOUWph4nMVU4LKR240aInixfQC/vjHpHv
# DATA exTodq9Wu3yvpuQ5Ib3kJ0U6pfFIYeAjlVxMYxrk0DVLuqN8s8rTjhefIFkJyYCkRx96l1OeOD/xsPZFV4hAdsaj4Cjp/ipmwNrW
# DATA oTuZNZt4BDDcMaDcccV6cGRDJuTsnCCHVD9yC/aQll3exByXu0qn4lyC6jks4mL4lbpmi74+etCaXkF4JlV5xMMa07bXlX87WYxk
# DATA Dvb7YD4MegcVxGf2Amf996Y/hTF46jqN8UY8PbtmYtFXFw1sSxVd85TP7Bm1vvSHGtagNiQ7out1mrItDSGNzpm6FxwhQH1iZICg
# DATA /RhPTRAealiNZBFdRayBwpPzBccpOsLUiyO1amfGtR56SeoTi8EEEWZqIbJv441FdxRzUpjsGbbVIzIAkPWIlKPARX3EtiaCDCQE
# DATA F3WTx0hWmPtm19zTOJ2qYwtFd05s9cJBVzxpMJCiy1b46nRBS7sv4RXiTFf8u1IBEyLcHhFdK/gtZB9r7M/r3BZ61NPWWNbW6bjp
# DATA gNpnLBg3vPTcHInisUyOw30osmNil1736HisRIOKXFctVG81JRienPfgOTnw4Xd17AEGZrCLHAE+qMLZ+EAc6+r8VoCVZCqwA4PJ
# DATA eDgZl9qjowmGDNiB4IEfgQQgcTie/KiNJn3zNQKcDWGUWYvrFSsjqnrVn+JSsHTFclX2DcBW9Ttcfv3hEDOGz+DNzKlCq+zPXY6Z
# DATA DxqKSLq76HDiQuTJmGil0E7+DbanEuNIm/m4A+OsoaJwWCov6AXiPVAiOfuwjRHSyEUFiVutrZLUE10a/obiPu/rYn5OGWM8wpbb
# DATA oqGZhkD+rIlbeThGDU3E3k3uKIWfDAeaOuyjYhUFn0q1izQibfcYeFKunXJUoxThCCn944/Zhv/syXU1Mub6nPyZRpR90B51WD8k
# DATA PVatm3fqwMOCkgHc8huX87abdofk3PtD+i/pJag4xQIeDx7Yw1Gefbq+XfqLJoL/QsrHLylNykR5/3Wy++JkaT2k3GdQ/QSBCHNx
# DATA CNS/HBwJrrRQPWdPXtFmkUFwVZZCwOu4ZW3US9vkd7s0jD1/Exdnl601/qaK+ZCWrmBKK13fiwt2v0/obv6YPDT+EXm75x9FB6Y0
# DATA BXNu5aIOFezUsBMw7VO6Ya259qco84EZtWFmXuOtYe1pVrixiBaOoX2AdLoF3/IAltPiGd1aq1Ie1Q+f/5RQfz/2FRz9jLV9JC3W
# DATA QlqiG2suGwHss+QmXWdWn+c7tIn42FcS8eajaYBjyNdjasF74XmsooNYG/nX9Oystk1Wp5q4+52fIxpYaflaBRnUxXIQmuRHzNuN
# DATA SGhy0B4c+dGY660kKysoiNtEzMrlpfb7D+6/UbrXuVy+V7P/gdqEwsiAw/wSXBdmuHEzuNHz2hFsmiFyS+jbJXNVtMpVyifNukN/
# DATA eWWd1tEUlyXL1y6jL5MCk1qurazUli4b5bzFu8TuJfH+dwip/Yl1tTjDFaaHNYLDq2M8gTlru0lLXrx9pfv6o+BEXk9ur+3Invst
# DATA 7nNUCZD3FnMA8EuxZMR0Tdmekc4eArPzAK6VqsrvxDS6fyhDiJ/b4uGoDxOpL9A2fq6GAA+fuIqQJxq+/EKHThzEokhTU5TV+lu8
# DATA 5/RlaQ6Q8NT4Zy+PnNXbaN8+Rwx60mqhm2pugU6JFpoaiNp8Yld1tPVuP0df0ZRzPsAVbUM5aPAVV7NfkO2kyHgktuY5DEc32XA0
# DATA w1y0TtIf7gjX4jPbWKS/9O1MYdGNqQahi2RgkR8vUI1aJqqmYI/9f9mgNIWTKTQJOCYe9ld9QnF6j/HoUvGneGNrOI4XAFa+njjV
# DATA W4RB2x5U2gsGqkd8QiUA+xnlcIpN7s94VjOaEgG0wCghNKSIYA5s+WQ8wNnjO3ZweJgWGJqJFCLH9yV5isAV2lezAF9RaCNRw0+Q
# DATA D8Hwxo9tzPnPyMktEqnowQjFwIUlxMXJLF1JLk1PvrW7V7ZifWjMeDngABuh5DWfS4C4NvgY3dFo2IjGIv7dC/RDeyVHqlNqght2
# DATA loOIy7hWI+jA1UrydnbKTuQYS0C+P457o5nEfhqLkw2bRKfuUsZVuhaYjFsMPxEYayNb/xQ22adkZtAzeT0pRjqPnyhGdtVpMnnO
# DATA 2znHqXwjfUxtwPv+uCTNIdOerMH5aUyHw2MDs2eXfP4zdJjlMJ5TUoZAF4NdFPdJYZJyCOTtuBQDGtWmdI20pkNMUh3t0kxXFhcX
# DATA 2ez+8LSpkZcoxo+93Km0D3VRgNPmPSZHfGhhiVqgswCkv0UICMrfngOC9VM+CfSQnG8pADPVztip/Y6rX11dUU+7/f3BpN+RF9f4
# DATA zSX7E9/bX8cyxl3+u4deVwyZtbtkxy/GQzNx/z6WnSEhdIb6uqFldiim077jvF9ys74ypA+Zh5zuvtSc0blfkzcRxahz7gfLB5m0
# DATA 7pgWwnNLnvNq8E35mHVi9lCdxfhzDjXqj/1NDaUQcMntsxf7qq0E1vGLrFhhlyKRiiY702eUPu0Ja1X+LN01XdNoNbsUhxJL1CQx
# DATA UP75jZzcMCsOZnTiJjil00rU7V5iU57/LFnb3Kg46/MU0TEY1fRR8r1R+9QAN3wliZwkKIVgGyxo0umnMIquUJAFbs4QGpFJTf4C
# DATA S7TW+9E5mPbiJzroOdL/8GhdW5zaW9NZKDhPxwpiHubcaLzhCzeeHhmnWrAQV2bHMP2FJ7+WPPtnP9mS4zsmcR24U/VxrFnZvty7
# DATA MpLm20cEVrlXqFXMtAZCX2vt5jsbt13cl/noncnfEmHwDTh2gPPg4V0X420XA+f0BkdHrJM4s3yTUT/BEMoo0wwV9u0ZyBAPq+gG
# DATA joVWFgn+BR9RUXh0JRUfa9QLDlSqc6BhI/SQSif9HkqH+XgwHGYd0q5w85h6lP8KEJgKXZRVfgVBpOzYUMLnQTWTXvekKw7T/YH0
# DATA 9yzNB4fYs6XF1WtXXr0KHTpujzrmwfn5+XwI0SBfKGcnHrpwgU3hBbP+fcaeJ8Rts6T1BGNl76flvah+l8I5m7tOvJsEFjWIk4x/
# DATA dn/Qm5xgxgBB36xyADS71qMzvQHlZFT/vFGHVa7DKOryoKDmToYBeHlr0G/aoJGdffFE73cIHI/SyksW2mM4oOPj0/TcwZNkMNDZ
# DATA H51Hu8GvD44zYC3P0jHsMERfTm+8c7O6/db6rVukBJ+Mekn1MN+m6I5GvY5+/z1kynHqlupcB+XcIJsAzAn5ui+Swk8syLSpc4bC
# DATA HI+6hPJ8lTnQ0bg1zEbdQYfPQm4DY4Y0JUClRIylIQb8MXZhqgmIZYNCLBKEgIpvLQ0A11h6rYYs/wtuMvbsOD6h+I5memVp+WSf
# DATA a1MQfzDHO3+Hw7y7cwPX0ewv1UMTtWGhv05pbp4FHB61ujkq3U+T6t3klVfOHBy986TacR7efPM8WMyVWWu5vHhediL08oK55hMj
# DATA B6fxWm25tlxt94bdfvY3DATQaGeLq+0ri8sr2bXOQefg8Go7y15dvbK6fNBeuZYtZVeAnry23+5cu3Yte3V/+XD/tdcOlleW96+2
# DATA r67sLy+hqWzec1s0sWKNsb4nm5IYf+DY4V/8iyNp0bTCEF78FGj5SXYCe6Y6pIgifpfBkRxrIxIG6XC/8LfXNfmH4nT84nBa6MJ4
# DATA 9dVX+RVSN/xrsXBAxdvEQAtXD3oEdFvN5+jPEC+bP22XWAjkFgmEUjClDokjoqgOSJT40b+Oxj0U8z3PXfs9M3DFEIrFX1KMrYpi
# DATA 918EzmeRT5uKpUDHqOA1QgpfW6xgaOx5IaKz4g1twYGN4+z8+oWwTxrvLSY20EPN3zGkm8N/PWVeMY3i/ea7NsJx4Ky/F6cF4RqF
# DATA u5e5lubZpUv87a7iY2jvFYYNNGIxA5ErcAqlt79XVB85w0POIeS8j527GMsRrDByH0vRYxtnEF7sop9++kmaIeS6NE490sMMjdgv
# DATA y/VvxoN9r6uQIuEDXi7XEGGuNGq+rnylsofdcWlUG7z/xmJjqVyuHZBNvFT2SsCrIvrlUJkrs6jM0nKEsVh2GQu5IZD24BHH3FFe
# DATA bl1FcCwCaai1Zu7OPYe0h+yEy/rIRsFZ4bcFp4LfNpZrS0u11+RqDLiI7965uf7m3e/iwE4mvXEX7eoIE7KIXIXsvPQaBqBjb4F8
# DATA NFipqP6sTzrDaWxFnAsOzsgN7CpniCHcPXJhpP7X9SsE46vIjFRxUht1/K95Jj6Zdf7XtkZYjatEXmdWRZTxy6vGzwKmAyTPOFDL
# DATA ZD1J7Mxh6k9ca24Q88bxX5YTM6YpYYgUtYSRVWed/O6e5Q5C6TmsUxxJGuwUoiM5t0xkByY1U7y1XpyHFV666fDRWhNjJHsZY2XK
# DATA 5gDmQW2LaCRyWkmCb0B4zZ2PBkf1fDLE1SEk/ViXQ8qN9qg6zoPivmLdELJX8PXBYJTpFA2xz3Ed3VJ7cdaGlKG4hrF9tBcou3zt
# DATA Kd0FDNtjvS+HUpDat3sK3CUYGUHxFS/JuJfjWS264C0woyLKRW8bS7WVJSBehnTF9ufCNLY7BrY6bacxJhF7Vhs6xLAC5K/WqYvf
# DATA HRUiijSd9L3g3F201tlH5IIVPnjwQFUYw1fAPu5FYiJ8JWskEC26DyK7rhji1YcR07TUrvFFCff5nyNLlunr7DxZQaKscFtGcqoj
# DATA D+ml0sJfftV+qizKfBTJk8WTKDycIHQ2bDriV0zKFF3QxuGJZh1h67JkP3l4ynPx8DTsLuffaiTKWJIOHvSzjtVTcqdQi1WeUxko
# DATA jgU213x31MvDFENTAfAvJBbaSUPPnJY3KexYXB7cNzz2gLmfdnidCnYQIOUuQuzyPpzAnzX8z2qpXPYisqLJzNXhmyqFlSNchzNe
# DATA G+C26Voy2NylwGubrP12DGJlLrLBBjGvlGMmm2HgacSGi8XeglJbUoi2gOMM596fbICdbo1xTLHKPFYubN6F5cX2Y7aYWK4OO8mc
# DATA zuphpztCFJ6SiRORz0ndglJMjkCcJU6HiGfxb9/baTkZL/DH1vrNDf6L0jzYiRrwb5V/IS2TU5KEcZ+5yTCg3M2NrfUbO+pXkMyi
# DATA EstGgQ9NVhz45SSxcXMwKfATVKJ1WhEtDDsnXdCTjFIWmIJWetDAxUq73pAjTqQDwMyQ7gUZaEnb0EeX1V737zOE4213FkI3KzYX
# DATA N81H6GbTKU0DRiYuXEUft3t+AgLprm5aGadhSrgxos16NFNQOQvmQFz7UCnQAlYD5emWly/JTYKYq3zHjZi/HNq6o7RJ0g1GJro5
# DATA cxdY8QDSCTevXiN04X2R/ImWA/SFcigqU/8FvGR9XzmdPUwFwkYBN6LBsAdA4yh3RUEONZVa3cfmmJpUbe7cWYjIhjF+fqqfipdg
# DATA 51wfYidBe8BlnNk05HyhGFVApcuKhuh3Z1FYvhhU0i49g4YkqnFxSW4V1k0X5dwfTkyf7eitorBDKmkSl73UTKZe1IVsQ5D40brs
# DATA wg5iPyKlyxeEKWAts04sboIHfsmxCH+UWIQvyZX4w2jkMwUf0thRNEl04KFyLz6hHA32jtvPYOWB3rYPx8hPtnu9wYPQCU8BQMdI
# DATA iA2TNeh1UAx94G1rbqTsKNdK1KL2aJjWgg1ty6ubPZA0wMHqO3jVscoCl4j/S7uOwmQKCu0cU91IIo3buZNwk8N8NBbmPjPBEZux
# DATA yeeds0jmvtgmRGiMniAgvNTUkxw/g3/q5DkxsSTBkjM4J3U6APYcWIOsU9otnfBKo9MyhnPLz+3BZHRgP7iZYbAF0XPr6dZ7qaQF
# DATA p8g2yVD7DjUHFJRcxtXGZTk6p/3b0j3iP8wOlt/W5sW5HA16mAM13e/2O6LrIpZkkNdkoaU/6+/cXrtxd3untXXnDtFwcmPQugjo
# DATA rXGRIXUIV45DSslKqItW1SvxUrdcqLg/ctGZkYmXEL8l7AE1ThsCQD1T0OTyAVf/reQOxraNjzP4v1GG94Ryahn22n0QRUU1IC2e
# DATA tE+T/QwRILNOLVm/n4HArpJlSoVUkgLk2/vdHiGUSPY8zoPF550UW3BnkP0QqS2Be40HQtO6GJ60oDKOsnsQr9GfmpNYZamXejGn
# DATA jHHDUo3RYQzp3dRU5RSXAUPHlSCh3Ux9SAh0SWs1VQWY0pHim3Dvmacre3Ys0/wkgL9e3lP7h2QMkCx21lsss9zZ2ljfnrO+nI6p
# DATA 8gPjqpc8xdgo68GxvU8ZqKm4OQE19a41HvCBUvnVTRni1IMPu3lrrm9d5t7JUCe9wrVFH1P1gBJq5nTpL3MIuRtwfc+YSqukcKMD
# DATA Ud1tVw8RgPpsZRmjr93aEABB6nIeLxH7Fl+BXbVQe+FahKeYful9a+0iJvQBHYiRdzRyI3YagbCT8bsQesW18N3m4/uO2D9Rrn8T
# DATA NiusBRkUb7SHa52O/HVzNCAEgM1R9363l6Gb3J5zhXociuH2yOs+rMs7TEBn7ItG8duN5IzypLSH5dpkOMxGtPlw6jC+o/sQal7b
# DATA bKmk4+0hteaJQJhxIiA0Olcy3DUuQBkuAvaGLxzpF/5jLhv6ZV01kcTCasSKL5KKmrr65ANg+Y2N6Xx+SmA3QVNZ3Eb1wm1A/TzM
# DATA mXMHO9Si5MUFo/7JIX9iKmhobhkZ5PgpMzi4BYaDBhkXUKgXG0IasX5halLLShYtGNq5Gnj9W78tRFu4aznNFhGXUIVghfkoUJu5
# DATA nXIlHl6/15nUcBdb1fj11Nr9g+NINkSMb3GyISXzZF97/olkq2RXY/KtccMSRLVRuqAiojynzgGvQmzBATQS2EEl6FMjM8eLeCAf
# DATA we7DSItPrWgQ5U0dgFE+VQ9xBr4G+c8mrZoz9cZtM7WCknPQa7PiIKKhIEsHf6lMS/anlqhS6hjWOlRxUa50uwQRCQSusR7iZhm3
# DATA R0ec6ZT/slWuVtHaiEFw0jrb1+q0bvP5T3DXTVVWC9K6VHioe1HM4Vg6MVHVQFH/mpRKmomTW9yRRQKQIT2v/HF5hvZJ8dV4Tz8c
# DATA l/gmd9lHvdJuNKNw1gTeSatCDwTshtpm/ATphwtKpzk3aV92vohdjkxrFyAQHUZl4G0lqCn0XSPOG5bss2U2ozqqXM49vYIFLK88
# DATA e6dOsuYmfOdPnGdKipyWHriovu3IVJRic/GS9yFLsuSHyDNgKSxiW92pkyA9xAmWxT6llnfaALmXg4bjIMeFSqaCCNXfC9MXoUqa
# DATA mvFtKntpIRBx1B5tFMDkBpvVnJPIti0X4+VZytXIacSdyYyzqmsvfsanzhs6ez7/EK6txyqRGbLGHD/2FWGw+xPFV4KQfbrSKLmR
# DATA 8NLwfzx9XtfKJo1DM7FN3qU0LmVgHbZRs3acSSpb3EWkQtbXBtno5e/ddKNDnp5TLfWUmZWf459lsvgP2RdwVzz0DGmtaLY8TmBD
# DATA xfLBALMRkvC+GyFzUy483EyKFjdtOucufvTyKSiNjufqBnK8h1QvZ9BtTd4Eew4nwxppwYVso4U697KyPJ8xWWkkStekaDKvi1BE
# DATA 9NvkPdSQEVukHbfCrlq5PVOxrkitn6nDqvrcQW3EuoAphbOdI5puJ9vGfbjTHm30Dwd4w6FrXE1+W/iKLbJTZyCGSgbbEhqMKwnm
# DATA 8wT514ZbHIzbqFyDjlCmXCkBvWuZZBaqltb+6ZhmbBGXDqusYYyIC1cuD5PXk6XF5dVLl5ZpX1Az8Ohqckk9j5EAHKPouKQnJskv
# DATA 2gazTk7qsbx9mCUUwmXnZuIvaoU9x/SY2BGDc4iJYDDnyMPCCaIBhfOpCvoMG3n5AWUwFeuSXqNH/Ulv0D/6ZhpWlRc1ng/bozwr
# DATA bFsSrVOhhLOhwO3C9mmQ30l5TDpOs1wn3aOR4slYjCKvnoOxJUm1pCX06cvaJxV9FHB1WrSczWW9QVbQoIHpWPjF0iL8T/r48ssv
# DATA v4kTk3DiG9a99gZH3QPYZbRZWPpNHoy6BLHU7Y8HtHEIsAEhJO5jp6EbWQ0qW3C4TRK87KtWHZIDopXNZHFB5xVVZ3AAp7yEfw32
# DATA f9hUw2NPwdEHKY20C2e06R9iggaRafHUl5lKuBq8ZhqHfbncTJZctNQ2p35mjSBVUSMZnHVevhKCa3ndnmg8ruHXIKW290GOnYwz
# DATA FlXTWi2lbLDtIPul2UF3+3RQ++GpJgBRhHHChrkbaRTlWHrRzVlIVoyJfsyobYmeMHgkm7s8pVd6E/djBAfrCXsj9XPOZkYDtx+9
# DATA bu3ipMp7pqgHFpkLqJo+SAkF1rrdcKQ+ddtinkGcz9IlVp7GptEW3DztbVRQmkqSs/ygPUQKAFutE5XG3CmTxYuamq0pnAaPfrev
# DATA mXjDqQ3bpwia5lEi6WUECsyeBDfB/OIiIqQgj5oLBkok3fxMrR7TCTiT1qCKlq/Gzf0p/cDr9ngy7vYw48H7rUnePsrUatYO0X70
# DATA bWeHXk6urhZdvxY6FZyOw8PuAeb6wtR47xORBTbrhGGvvQNt0/2o/KluZbkO6Lxyr8LR8DeSOeACG1JlNocvT+D8GzBc9b9vJesP
# DATA D3qTnApjImo8QMNRdh9nOulM2FtFnf2cvaqQE1UXCLtlLUSSW2OXK87K0l2QPtxPibgzoF9j6mY8OIYNUKL1t84Eefv9dbI4WFpa
# DATA YlPK4uDqYiSRARvumLUv2nom+bcuHT9v+z1MimtZi9ogI3bRQiOfVZKrV66sXC3I5Sz0hmopTtFcuJIPYMbGo0kfV6NTkKOaZ7SG
# DATA S5OVqKF4OTMt1SYZmQrKSn2HsD+OS5HXee0wP+0flFQ5mMT+QIF+apAouMG0I8jwNMb1WPpjtW0c2gt/sye5hdyK1hrjNYZuJyiE
# DATA ykFB8YlSvlbF4zyKlb5J+xErR9M54n037bcbm+v0PBuN/OfC/XRPCCsCTdJtNCsRPPqotIQhnar4+91ezype0+Cp2ruVn5NkKJNM
# DATA eGBQRBsIHV/EAAh+Cj/pwplXHD2J5Va4Tv/g0YddhltwMvLVUdIleRkDoqehWtvEg1KnxOfW6063fdQfwFE/yBmYVBWGpvhwLV1d
# DATA ubZarnUySpGeTsaH1WsY+YRdyYF95OS+abRFrMRvUYccqHIP2t1xSUHgL1v0Q2glxmvdGEx6zFkdguDLrDISC+Lx7DEYfaP3xsky
# DATA RNMY+BUh38ZNzgl3l95o90nogEund0oHy7p7rmtnB+uIAFGnKPeOAqmjvoTSkt7oqHXqZUBtNvmBnBTl9YxhA9YoRfeGjfbszUqb
# DATA +wB1bfbesND9hwPcNfG7rWBn2a+CNRT/4357mB8P7ENBWlLo/6TfdBMmcD4NLtQsoFE28NrYU2X4xgnxMFlLBL9FbYuT9vsgL/KF
# DATA icAxlAOeWbd9mDeMbqXt8KMJsEtQ10HWHaL7jNR3MDjOSFmoxlZLtmDuCPTp/SwbMqscWfle+xT+C2R4MKFUKjwSBswlBTMmjbCJ
# DATA qwHTVQNVuru9vQq7FAsTNm9+CXW4TKccbF/dGSEWGr1X/Ios9dtGR+Bo/Z4lthux6Mpxqm2T3Nak3yceKDCe/buGNNfo5l+hKrVQ
# DATA /fy1YycULCVLHUvpYkT3+kkRQhEPwvYc94yiooO1CpMydE/bCvEnyi2SopkFPnoobLRx63rJ1uWK9v7FnEiwes/2bWEKfkEYAwpk
# DATA K2pl9eb40TQFf2pmIiITaCnAckazU6YVnVSXz4Apxg92lS4SdjlNOT901eIuSz7VW8kofnHyRSFb4FbD9e1FvQkKZ/WPlN/h53NM
# DATA n9HjBJNoOYfjNHUk26xFNJ1zFvBorpIaayjM2PItQXJPcyMy9ztDENNJokKBYtLNj4kOJu39HKldLztqU8pmDLJxKzPbmS40Zq3q
# DATA CJ+Clyn8SVKasCx5LbmdYV7u/AH58hC1BGEfXTx8eWvKra/t8jRQ5jQso1rsdaEX67+GOWsco/zT6OJaNp3r7AyFgJ1fkb1M4Gop
# DATA 6S5BSn84A+k+rsFTp4iUUehLpfSRl2QPjY56g/1SeiktezsWdXnIYWEegB6uWSkQZlVaAYdk4byV1Bvt9uFmIChPm8ip+UIITfuP
# DATA yfN/JO+IP6AzxONwXp/GDs0UlaLWauCgYa0577c1QlHBsYRapGEk9a1tCrAUvYUD/s0UMx/viMfPf/b8p8pMGHN8oT1Gm4KcpV2C
# DATA 7E0ADciTxYPFUrMwVTpHzyLtUxCjsVOoN5luHTJNBv9Z/kzlCnGWlqPyKFMArqNMQwJIMq4a3SiOfVBFHSOvEv3GOTPM06EshQdH
# DATA 0NOt4DVUrnQHkxz7ZT0GSoZqldPgRBFriBxDydRs+yTw+7iOmN/N6XrHhVuSwYp/SZfhERsmXaVd9yjLx15ZBvmKlC7IE6RYi6ur
# DATA 5yRQYJXTD7p3ExKcvqJ7BIvJAJiceBfI65fsNYqW70+FsGqs3F8i/GWw3dFJ0JoMCqSkeHtCxqvDu/rDUZtAvyKPqypR1DnLhGrV
# DATA eH44QzFt3P1Jv9NDPMa5XSPtXr00e+vXUSXCU1o4o//sTcsTNSlfc94RZmefqkzTjznRmnVLoQsH+RLghLp83rNHlIIAq/kJPVPL
# DATA YOGPIuAnVfQYndJMMnlJe/DYTXzidDC+wdQJla1k0WE4NfhXi7eoV47Z46lT9a9zpZhz5uZXOlsLDJrSN8ALob9yGdmbUGdgG+Q1
# DATA HUrWt3N9olhJ+jjg04gj6WJiW0sxja7KyXDwAOW+QZ5j3BiyVgftEZsl+tkDqzIWEiyny2Rzst8DFoxYngfHA2hBiZvKdNjunyai
# DATA e8Gog5ql0eFaugy5bCG+I+uLiRRo49qMBXH1hpkI7hXLBcL+TKJ0rAYpD19T3Kspqq9Bmk36U3znUXeBaZ4yNhk0fAsEhTKRlgum
# DATA n3SD2F4Ff91pbd28c/vW95MP+Jfi3PWD23e+c+fWrTvvuVtyHCO+Wm1qmvQyF/tKFOtL1mnZX7K+g3S+LZD0QXouyaUjiPyNQJL8
# DATA k8KDxGA+7A1OTziStCgK2vvmpD16nwT/dEtVnPw/H/6aGBGV2N749ONZU+waHLB7fQFVEtgjFZJsJD4r7Wix06xOP+qalHWCbTu7
# DATA qWqKHWHc1VDx4JSw29yRfmIHfK2cy4gTwgc+0eLdGvrf8T1Mk8ux4YXodnmt3WE8ID4g5hBZpmlON23WrU6FTOaSkvNOQKRi6b/C
# DATA VmNfCmoyJnwivypafNhZz/6FXM9wtTnVxMfsghaGEGPh/wE7AHGjf6KkG+t2Ud/Z7fvZ3wjbRLKHiRddA3Mv7KYJfR0QJLsbCvtl
# DATA by9WK1wHbnpyuK2+Jv+8T6yAw+mNMRnTE1rec9I96udWGDzN52W0hSR26BfKM8S5szrqK1JbyYCr+hw9ue7h89NFhOulpER1Dikt
# DATA MiUjw2u/JlYUq3WcAfqQTrD4JSLIvXWz1RKVFIBuSSj1JWWl/JAVPgq98lHYLqJcPgECnifVXjsASRJX9z9CwU+RS4DG5RMaSyUx
# DATA /pKU4gQ7R4lOMDiUoC4lhOgxbSechSeJyib37GktbDDlvWjw1/U3KFM9lUo5J90js6PZXxHPhMITLIdj+T8prcxXBNz+My/+gLxg
# DATA ocqwQgZSC2vDTj7hbenHMsDmDOsZZUcg7qD8EB80n1asgnxtDzrRQwcPE1YfK6SCZEgxVmRrFFqPR2sCK1o1oEDxg78XieUySISV
# DATA CHSnRmysDtt5/mAw6tTGDwnI0YIOqyiUrwoDc1VkFisizOEfiK/lxn25xI19fkIRUZ8ODZPlBMMHRJLqsYIemOkSfkOM9mU3hBsp
# DATA umqYxddCRYqXhTFDTVy3f9QUE1rZcUMlwuzrVjiVEOkZQDqws6DjAf/Oxq31bZzhgNk1w7Uul4h1hIzuZKZ2h8zGWpkN91rRjeI6
# DATA ATtA3j0lmnTyl72nBPFuv5M9nHHnPP9ZBanOjxPjkq7JFiXeiBHyNN2zE5jKHqbtyUgXCmzVsQiBmNEx7rjmwKE7takF0zV5ygSK
# DATA BsWvLRFGWQvNC734nuWQmsk4DocUF/yJJzLRVCFBd3rCq2iqcNi6ItQrOOswz48IXviRw7uZTUHMTEG9ZXeRC/O40nWq7nKqmZkx
# DATA J6uLacOCFlL3OQfg7/l82OzeFfNE4YTidPybu4vwSpt7JgTE01PDHZFntzc4mxy+U+B1RBTkKJvV49/w9Ux7/p8iQNMNYWSOsrn2
# DATA xPR9YSFaexMTNDDv5vA3SNBEZK9wYx7HZ066nGDDrgV3Zz2AeIGruSZCrZzq8m5jZdm9WWae4TAmi9c/epxlgXlHTPoKIKGTzqrU
# DATA 2gDBOC6w3PPs9/iy8k6P1TnXUTejLjzk1hAtcOc68a42D/dH1mD5d8UnkqjpQ9JO0dAS+uiJygf47GnIM6pWvh3W+HqdjVqCaVy9
# DATA VBc2GvcpBfi4vGU0B+GzpxXURmndHX/19NnnrNlnqelJVCsXdhYZIZmP383BjzIet+x+JcRPYzw52TYheuhpf8SN4FR+KiX/oONQ
# DATA nfw+IZv7G0vgeCISzGPo22eUNwsHzumSRIQgScTMkgiEyoYPbL/Sbka1d8AmKPCB5z9WspDY3kltqPkUKy+n8DCKVsS5F9qYhnth
# DATA VQ7ho8mpJYftETmLHtHftbXR0QSb2qQ3WhMEJ7bZagEP3mqVrS9RRG+15ZNSOhhmIxVmdHA8QL1IU/BZEaOReGFUFg4kGcZ41O7n
# DATA mNCZIEKRx6kKu03f2H8zgCj8okAClVy9PSK2mlxGqhKwXrWhyRh8nYCt8O8jhl9n4pZSmqH8uMpHSbK0dw9PrQcOyUKY0OChJH8I
# DATA nkvnuWuT4ZHK7ouIxN1x1UoNj4mZUKtuPVLg8VUrBTUaqyyvCWpQVKfeY+WKZftYjMSVR9fE040NVaUD9mQVvJbOx1+qcfBbZzLG
# DATA iFCq19KA4ph1V9mVWcWonCGiu6xaVfG614sKqIDKwgLKBWlqM0ZmtLezx4sXt2HBSE5rReP7FXf2hPBXC9/zwhe/l43F2cGm9gWT
# DATA X+RTahqJgxMGQY6O8iYq1aeODXbatI5xeKpZjcKS1pmuOtHaBeXNuRFrWTOd0VPahfBZlfBX4MM2WdWaKW3qFmfintokwVAP/vQ6
# DATA EFC2esKoMmbbFSVe3bOGmHtZEGe2Ipl/dAWY5aF4Eeg7weINPqW0s3M2q9ByX3SG8DKpKsDfF6iEaba7OQpH7Q+U8r1NJ0+RS2PO
# DATA beh8yud+vl66vHXQ5aXFmUSIrlez31RK5JSUQpKuSdfIb2ev1IVmGlNqFb9F05oRPMVnX8rSP1g6N2gv+KumORIDGMpXTYH7BX1k
# DATA gceaqGaNN+Llsbc+U0HKYh+jh4h1iFF7lJ6+7CmnrM+0Oc1HL6emNrDLiBm9uXZ7/VZrY/Pdq63b6zvv3dl6W0E2+YHXsWTzgowi
# DATA xNFgx0S7ZXmWlL0c4JQwPMkwvVzusNIsRZVSgrYhfTf5g1kYrvZwGB6eTPZKO/4EvccU0nh8ES120iwiumm3NBh4XvIXc3qVwnQ0
# DATA 3HlQ5k6/rkoSrPkcPbaYnka4tYIa/Vwgcbgbv2v+eltGtfZ+j5R1iCwxHyYYIY8Z+CsgBWu3brlYYY5BU+VRJNGYkUDs10MDfUbu
# DATA +D78uj4uOGXcX5MZWvofzYjkoAs4ndC49mYU0fQknAOyg2BglAQSRzdtlB1GcxOEhvlmE10tYrkl56QG7iI6cydn8hR2BMWASCk+
# DATA Xf1BOn1z2hKQmV5+0MKXGUdm1AxmxtT6fDHlQptd4DyKgMCET2wB38Pfy4OyEFuvi3NOrVVE+aFiB6YPMyZ6WXdKJDzkgkRjqhBn
# DATA KQKkmB1Tooq5w77IIrpSq5VeN4fGxi150ZIrOY9dgiHVpB/yibkdZycRMzWp5dbkQh7wXi+V5xlUTEtg7dFCPPupQzT78GIXj6cM
# DATA sM8KvmjJC+dGnrKoRXM8vRO+/sG2LjFH7XTjInQgoijwaYzyQSk6wDZJYLaLcEWkuvl2Hj2R5rRvreA0sv684tmtDJ0xn5noH/dT
# DATA 2YphAkrTEZKryxECJhJwK7aBbCxth2QE7vPThlZJZo3Acwhmp+hufzgZOzg65IHUMMZXFEPZGbfh+D3SyzhPyRFyhrhOob4UE2Ll
# DATA 8yvaZtMUVk5+DSo11w6a68hObU5O73zb1Rc5Zh3TQvVaeG65Aw6MOhW1ukGLUbGOoPRrhn0fsQxnTJSrS7XWgp63+PmFSIpWHTem
# DATA 7R5VqjSLW7BSeUXJqEqKgZt7xlgDfe30HkrplpSe1tOQhtAP+XJGt4x+3efCKpgphHCZVJHY1rzoDEpCSb/P+rqmn+qyVjs/SKk1
# DATA lTZEpeSI9H49nukKBSAY+PW4Ix7y/tqaaDVrY2vvzScsF16L2soxdYvwyYVipWknU/O9nKyNfzDMfDi3qIiasV9CxVXDlzK0bSlM
# DATA oBZv0uli+SIdUJaVOfugsnD/ubsxc62ctmYumSaec+gMZjZNTD82WexyzfGgOrmO5lesXGpT+yCZ+8wazGLYJP9VfmqQCeDvGnuT
# DATA 9VF+KC1auSRaRF9bLeuMSWxxOahT51tz0UnrnAhziquDFd4zD0gzhmV/QS6dlMg8jNrTHamJIwT9KA0rKteqs9n0Z6arHCTrYgxd
# DATA t97rYLgrVyKKSJXbFH+WQgrgZtbT1DeWzs7YEUzOgFkSmflIp71reg2o55XEyc1nFXOelwM90Ky8fiD2Us4fKvcg20c7eGno3xww
# DATA nY6Dpn15FG16ti+H96W6aOh9aS4GQmcctS/HqQSb02NaU+AULCJq4RUae2E3Q7eLTjZQYchZ3Wh/YL+L7J3oPrMf2gkbK5E0icX7
# DATA JVz42Zvmz3CXu1WsIzjeJoaNc67QGdXMwa9cfzFuQfk4WNER05IjNd2cH6pOQXpCAPO4XBlJWjnNIEKFMPXevCn4bFwD+m5qFifO
# DATA Vz5VDp5t6YhB3sWy3EFjsYR2xXm4mjLmOMbWjOWhL20xMUhcFrDcczPjSnWu7c9Vyk80Iwf0tA4HZp9nvzHRDuTi/EeKlf0YXZqf
# DATA Ts+gEqQD0PfpLMk+bQQbWlKexS7b+E0S+yCaDl19hYSrQRmbSoZbCksxgdcpnlvod1+yX5VjFo5G0h3C2qD1rNYdailQa0SR4HSB
# DATA 8FmYI0WTRDjGQRrRwCykqt4rgCmXRKWYsCnM0lQUQOYz40Al77N16D5qpTiobBoGPddgBZ8Vqz7IX+sCNlsvEbOyHTc8BWnKJvaG
# DATA dUOfh0smXi/FVEsokJRbCyROq5LZ0uPCArTboq3UatHwWy3cpK2WTIAT9cnefHYO1xDOC1HXCI2rMY1JV2f8357/FA7vpxw5VeAa
# DATA OjOOiJoDyoS8fRPZf4YqscDSCHps+zQfZyfrD7vj0pIziJLJP1tJ3s5O5S9MMiB/6ky1hPP0t9t3bt8kIDc/Z+23kg1SZVLStm7/
# DATA oDfpKBxNysSWN5I+4bbQ+JNR9kOGreJITgrqnvR6CTZQ+4anr5Y8+3cT7/385wz6JCA8Ouys4uJA/Yzj5S26zBFobrrC5z9DvMIL
# DATA rcZf/f/qf3C49nt41cLpqQ1Pv5E2EGnl6uoq/Qv/8/9dvLqyov+m50tLi0urf5Us/iUmYIJBWdD8X/2v+b+XX34Zzw8QRXbCUOHi
# DATA FJ6tsj2ybrqLQLSjrJe1c4TOY1SCpdpy7bXl2sLCzjHGfdgFKeFvMj6G64EgSiWokIClu0eY5OY46w0pdvGYMoPfz/DtYHJ0vECF
# DATA tDyd7NzYrDIy92HWRuQ74toRV8H0EY0L+PQYeEnoXYbRSOhv0KlB37IRQTZ04CbdxxsU0Rv7A+1EcmDfDQQD/jA7mDCaDKIxIgvK
# DATA yLgLiM4+6yYKyEa6M2s8x3AX2Z1O/0KExonpPPhh/h9w/l+9emXJP//Liyv/df7/Ev9LJ3kmfHV6fWEBDkI+Ts6SzVE3P2nf6HVJ
# DATA i8O/knMKgqNjXUr/ZkgP6wdUJi1fl29/+GBsF0Mu5EG2z5a4sm5h+8adTUq3d4dSuxI6+N9npV1OlZfTyWmoHBN+DEHeQCBR4Ekl
# DATA kEdl2AviqOR93pD4huICyOFDNXvYw8NJn+GeRtkkx9uxNBo8KEtiQMFrhSfJX/81/lOTvIkOvobdEEVKpVDaqDvxMxAwYYLWxvRp
# DATA H1mpDz5InBevU2rtm8ipl8vB9/kByAJ5DejqEQJWQCU8p+rJBx84rPhc31xOltSopKgwhrkb7djgrExOp6QmZBlPS/R10nw9WhX9
# DATA LsNMny8stBGRJdEzDtLh/S6KICXeXRVKb6SSA6s1QOX2S/Uf7C5WX2tXD/fOrp1X9d+r59VV/WMFXlx7rb2/5zxRfy8tn79Sr42z
# DATA fFzCVnD+MQeQNXGYe2dwqFITv8SaYUwGlGJhfqzm7tvJynIZMalhZ+C6CWDwRp/kdXVP8QUD33Xg0HTbmKfwukJohX3De2n6TrLL
# DATA Kx9kFKbQ1TPhaau1h90dPHF5DXEU7/a7P5qAuJc8wHuwAcebxnuenEvj9XqyleUTaJtSbyZturCrJIopHMeKcqnC5miPnqrcf5jN
# DATA BIczQPzbUXZ/cCD36GEy6h4dj/OaXjbdYdhmL+nzpZ6W1QrT5PtTKUqshGhJcnDc7h9lnevKqE/cgM4i5oB0cHwHD5XTVvVgObH2
# DATA pplBWNCCKSR8fpw+pEUNq4e8N3HNKok6tQ1zaPE/tf7gQQkjzZYWk0vJytUr8N9rV1fpnkOPaDoajWS3VqvxAZIgT2dtdpCFGvQ6
# DATA ydGoDcNhsQwkfxj5cIDZeDAzNiJ3ToBtgnUgrHqN8FmDtUWWQtU24JTebdw97QMN9Elo5s4iIw/WpX06PlUJ6LsjYYNiC6r+not4
# DATA WPPIK1Ew+0pXwXv3DOf8vEIrcSazZ03e+bmzzEKs4UqqIcdZOpMlgztvhMvWIMKLOFk9DHRd29ywtILdNizmO2idO+wNBiMioLwV
# DATA OmuUQAxR5ylt+xItpv4QulNA4d9IzhAltY22kQamFcjOE9hQUDBoSX0cNnReTs4rlhs0EqEKnOl272gAB/b4BEby1jb6H9EemkJk
# DATA vzMYbTBZipJbhJnud0jXaFPe4KE6UAe9dvckv24D5kO3+CniTsMqsI+LqcI0daa7j8dBBrAHA4CjcICghVBV/VKylnS6h4eMx03W
# DATA GsJdBpLzPux4Q1YxfVgOZAzPotrCteRSPTl3LKTSN9i6/Bc5YvBdjnsBX8gVIO+Jbjbte8C6Ael8/TlvJatR57wY+j/15NikX1F+
# DATA rKthj0afGHteHManrJO/BZezVY++o01t5+FJnHG/027lDhD7WGPzAOX460xgaYBIKwD59ujoPmdMb2K+CTU/PC9cO4J3wrkBNuTM
# DATA 3ZSRmRwwZ4mmogkmLCkxz/tGjat6lzWjb9SY3X2jlg97KNfVUsRMT954A1PQvd5MXsUzHlpuOu3hGLOO434sad6Y0N7aw2GdVO48
# DATA xLyuGGv5qDo8Sss17s3mUbl0FjVbwCD6DHe5TRuzoecJLsLazbWdtTfXttdbd7duVUDCf9hIlisz6tlhCPl3uj3gjRtAelqLCPzd
# DATA 7fQy79UKvwrqO0eqlB8cZydtHjm0XirqVrmWZ4hNvdketWFLMcAGfQtLC9ObUmT3AdI0tyWkoJiSDnY7cAMR4Btq2pZnSrLW9lZV
# DATA NMaFEfQ5kJvioAYMTxfJTPfvmdFBFglZESZviT2uNDwQ5ZI8m0aI7XkyTivbd9/cvrG1sbmzced2a+fO2+u3W3fvbtx0i69tbopj
# DATA SyVI0TGluq31u9BlqtQoQGvIUZSY44Jz5OUWYV09v5VgeutTmlJ1AOmYAXWtZTyVRSDczz7HR4ToiT4nGhXlJxYOEhnUvqDc4gZn
# DATA JMBMiWuNf/Xs12STi6OF+ghXNYq7U3P3sDu+QR4iyRJcS9ZIBTlSxiqE+BVyuKTjVGJph084Xu0DTop3ZrZAJbYbKkpOPr++8BfQ
# DATA /7TM6f+zqoKn63+Wrlxd9fW/K8uv/pf+5y+l/90kPsqsvfIKp7xEqGaFc0sSRaA+caSsrAMSGCWvFCsQUsqrq+oXKoLU34N8gTIH
# DATA oO9br7uvzEboS6KKjDL1F5r/9N86gYx6Ms5OhijfcYWTEVxJ+xz2qmpFhyC8rBd01RzFIrAf7IJI3t/koc8a3MPOPHC0Cn3W/L79
# DATA 5q07N94um3yciDrb4WScHcSCkCRsnJHTsjsyfj9h1CJ6P7/3UntZGJVYqLbd2tjeWv9uyUaAdyDhVd5bTOgUy3BkjImldOP2u2u3
# DATA Nm7KrYK4KS4mmgeNzFB4qiFkiyUFw9kiTRVc4Bk8LZXPoxj1i6++Wp7VI9OT1jt4W7253trc2nh3bWfdSaRAV5NMqElgdcVPYKUd
# DATA TBecwAdeefqvkz+NnsgWiRZ2EhNZLgP0llwVaCl6+oNwIWYsgsrAwtu1FrjTSqfVNmavK4Z8VrK/9o4p7K4pqXrMYaWSHURGoH7j
# DATA IJYXV69R6Pa9e5SMyy6LQbSDUad0UEZ92Ao+kp/ApS8tv8rRo/ZX5Xmmg6O7iZui0uIZYvt1UYCndAQlAoorDx0j1GQylpcPKEYS
# DATA pY8HaOdOktksnV26JM4JyuGKIoBCf6vz4OSa6mSuXyB5Uny2gPKs3VJzdXvt3bWNW2tvOsdYBbhz0LTd6m1+s52NUYGT2+3f9qLi
# DATA /dp0WgkiDzZ8qG4Oh47PhESU0uNBTgr5/VG3Q1AOaR99bctOzghqgxWifm/hKTttY7ITPNWYtt2fadW/WM6ldHet+nft6t9jDgTz
# DATA Z6tW3QP6BRv1PGXF3oUmXZAHCibfbM8kRYfNRp3yBGjEUg0RK1uUnKzUD9sVTk+GLBDy+5t3tsiNnUE4tP+67Vlkta//xJw71A/7
# DATA HHOANOEFSB/VK6oL7lOoQt2qhjSoYwhvaiS52esNlRGsFMETaDKDRXEr0BzAM/ytdHPqt0KWVb9/NMk4jxb+OBy1j4j50IXhytWt
# DATA EqI6t0Yv8fIH2rD4IiTHHdhLTTUWHYkvu21a3W/t7GxuS81b6//b3Y2t9Zupc+tone3IbOuKqhoo/ebWnTfXkYwBm8V6C5VwHISJ
# DATA tcn4eDASmbSRpG+CQA1khqAEffHvvbV311trmxt804B4QQED0VJ6JgS+9j2Er9U7mBVT0ovd9HtVkF4etEedrIN/kZtXCueptgj/
# DATA bym9Hi+5ORoAtd5L9KyitORpLXGrE4OG7fHY2/u0oiShr+HfNxjqrodoAxWdJzRnDSpCVrCARt/V6L9Y7hpqVUEiV6ohUa2Rcj3P
# DATA tH7tMEPCMWOOBG4cyKcMFJMfiKN+SqIvbErURbd7De4G/2AtHBm2VMO1wfvKniT7h2Ok2gfYAdYroNoVmbzmIkLUTPrv583dPXyB
# DATA ZJi7XeLh0FuyyKjq9wedU5hM/Pxyk16LKet697CET19fvUT5kPA/5TNn0q5H+qUqhp6dc19qQ0xg++YEFbY15M9L9ByE4XM9zeRO
# DATA 1iQvMs6SLsXh7QHwwVxRuTYesF6LuDlg5sx0sW/nBx8oTS39fqnZTAdkWSZLHReq6SX1SusX1mfRqbeGuKDPrFsFvDhXmSSSs4Me
# DATA nEG1+Wg/4tjPF0q0uUvl5ut6Mytjd5OXjSh7vT3s1tkYXtfG8PJ1GHhJ+q+eKtdNHIGopsuRAWisoOuqWTGAh60Wmcqtb6H6vLk2
# DATA GrVPa92c/hVEirz8hjKsy781+Re+hc6/5H6E9ZRj3bWbhM+w3O7i3husEZ+7x/X0MoXqZne3Nm6o0BRVmWjXgeCUS2WtsoJ18fVV
# DATA li6JfRgteB+Nbf8IoSy1dgpLfcWuipys4DN+GtVM0eVQSaAMwWNifh7OCsa6MNMAofjbeMGUfMzTfcGU+Wqr5tJ1pDLkv0QiAxTY
# DATA z0oSF2PkABFg5NIBusKh+BXlYCUsUbEEFQoZ0oYtYdCjaZfl5tp311sb7+B/Q36KRGsl+td2MhTs26PTmyrQqMQgM5isWOXVpB1B
# DATA Q66yCH446AGBdvJrqBA+flUWaAClEsOoQ9NhYcxYBUrpD9LIfdC02SfWkUbuXyrlqFFjLHtJVsJJQ/YijHuQHodsYZHKi2URFv99
# DATA Lvv/be/dm9u6rjzR/puf4liO5wAUAD70sAMH7VAULLMjkRySiuMGERRIgCRiEEBwQEkMzanYmZ5OV1JJTdf949ZUdXf1vbfu34pj
# DATA x44dO1+B+kaz12O/9zk4oGh3OkMkFoHz2M+11157PX6LvxqiPz3IZetMsqHUW0hcOh9uEyHWuvuYThwiPsuchgDdqAdPiooyG1Bk
# DATA UwJPwuPwL4pKDk6Q52lP0CbDBFUIVk/EgUZM7LigOqJPK8V8jedcB+UywbiWyyNx+sCjTpdhXk04RmpFekxK2hjgdTGhSGCxHgRe
# DATA csGxkL7kylXcdCo3cjRvq6+u83jakgWqX1ldrW9vt94WKxbEW8oRiud0YjugJ9TIRZipJ435cI2CZW3RXiveF/y42wEd+xM40csx
# DATA Ie3jm1Fy1B6T90dE6YoEBzo1cjAD9zMc1SlhG5wg5nSm1jCkGGdAtAOp2BleCN+hxR9XjZ7FgXUvHsAOn8/JzENQlm4UsBzMOpcU
# DATA ZNwcNcPE8sZ3ud8EYybxT4IFDSdHkJwhpRw7/xqf5UsRvqRTPJkDU4GSIDeGPOS/opL6yrGyQFmwFQyQSBA2ZzFOlRiMs/NzuYNQ
# DATA h6pOEt2GFY4GB4az+XnJikNhbJw3NRDJVorm52n6zgOHZWPoNLqhWTBBtpzF6DAlmi4JOoa+i9/w57wUeWRTYprRW6V7bhTXzFbz
# DATA /RYlMJy+BMV+KfUQjyDE/fH69uNNUA+os6avCYKsXSZYnAJCLFkoiBhJF1L2lDQsvHzVJAs/oIpSc8HWQNIz9RS0OqgplMsfwZP1
# DATA Bg74wpaWBxpk6pnUpmTUKG82IMxL1qw3K7puNeCVmsN/cg736sb62w/XVncCw2yOLkaynYm9bQKKjr6gFcrZTtVX5TvGuLcnkzZw
# DATA L4Al8SkDMfdjmfzSzpZtjIMshIfA7pm86bfzPCtQzWgYONAWoGQ86Il3k0JjXtcJg1wseqtZdQHDwfhpy2EEIY+IPzStnHvI8At4
# DATA pyR9ADkysDpncy9FnJQ+jSnT4C1iLiCdKtqrKnt3b7PlAN9rxBTpAIn1HIsCZZMg70NUmvELxBOaKbIitQnqLMkXcG03veI4f++3
# DATA 5v/PUZ9XHgaUbf9dXr79+m3H/rt8+9r//1uz/26fDvbF2XsAxkIITiFPG9vzeDjuHfYwtXLbzHFELng6EQPKVyjwYWapZxPDustX
# DATA OEeuNMYe7A8mffkDYDXFG/Kniga+UhsyHPgvYy3+Qf09UFD6se9zK9vbaw/WH9XXdzDyAQURSFQ0jn9ceKtK7h6NaHfSvFl8y3sd
# DATA b8zXKvPfiYGPVR6BRW+/306S6D4uR9pq9K6jUlSIcSGGOBiOj8EZiTlWqq2PN1/zGE6ska189Hb0t9GdpWXyq2SnLEgYvZvs7r72
# DATA 1qu7zxYXy7vPlg52n71+0IyZhXlWPLPpMXW0xap13h4dMwLzaMMeQVd8Y4QRF52qlM9pS2DwHDIXIMRLdPv2raB5YvYOwpvUQ1VI
# DATA hfRQhbjXGbRjtZ8UK31IHMymaet0bgXE89cCFGdFBWviMPCIgD78bTtv60ElADSBdYHV9w5ac+NKLAcM+ycuwV/RsQ7ltQOXSMhR
# DATA ibm59Tc0+Dl56UBF3e8XnMzkYsUsPpPesDc/gG9i3cQA/TWeFPkoMVYtMBwxvdIRvcWvocF2P1ETf0Wr392lc3mn+Fau+i5B9Zxd
# DATA VtqqGtXyUlOSMaUalAOJliukfnlPzktfuqrAtNxepGmpxPJwBb/pCKiz1ln9X+COr5T/XnS20vpv5eZNcWnBvVacp2GHhIKz95QF
# DATA OKQSMooYDjfSpWZEQSOW3GYm4MXKTW4WSLDLZ0uNOwOMAK7kabM4Ha28DUf2nXfiwPK7CjcgXqMAv7M+nLwN+D/OUgXvGh6JasiB
# DATA 1QKvwb58o/5FhdkdjBaXb0fz9Me4OwDIMZiNJT+ltn5qdt+h5eXgwSzf/GLuz/ak7foMGV24GS0VzcUGjxftbl6Otng+oTyxGL7v
# DATA SESwOPqgPyTPFHs5SF+Vigp4Bsb6fjzFW+3dLUmUq1v1lZ1pFFuSZ440+mrfTKGvgFtaKrEpUnq5WfTU2ChLQgzN/vtcZ4mvQd9a
# DATA 9R+J7hq/1+95KtF78G5vcLi24SzRlPY93ry/slNv3Xu8/Z6l6ZSvnPa6/Q7zPZ5tc26lVxJCdYBLUlJAYsx0TFKkSVguOgUfZmQi
# DATA QH3SlWCqAf1QSnbC9GFf39hpPVpZX3mgVEdKX5iRft5k1+q6z7P1LYtx6xqsZ8IQhrNQDMhfmL0+BH9Ks4GIUsYzNnDanMkeTQUT
# DATA FMwYQVLqWIq+V0PWgTeL8Gvpbpp44pTFAjps3gHBhTZodFRaKi0tv6EclWzPK6w2VKFRGfc3rel8Gxv/xiXphXTwtehMT6vMPFkl
# DATA QcC/YYgFCP94PqfhBrGsc6XeoSZSjlBsrCn+Its0i6dn3E1AiSMZjEUBTBoLFTcFz6RiWlIeD3oh4J3sMVzdeLS5se2obQOcxT/d
# DATA sR6XImeker4YVPfNWL0Wh2A6GzBYoK/DbcweIn2Tfs+5pgRFnMGMJUHLC/YISdy1WeKOQ8+FDIpOwlW28bYkTVrZS+QNspU2mqGq
# DATA LK9ZLieIDebW1FA/7HJhUAgFBN3v+JlwWQF6LuC7DQKgbzrqXrwn1d14jMArvpWH5lRW0ZQrQl6wBCF8FiShW8uX4wdSANKAoMw9
# DATA eTCZiqSlULQBT/u02JRaA1duL3EAx1xhGbkmjj/qprWSBgMj0biLnjOOUrdobWBcSHotElqOH2yI8xx4lfApsSa42VKxsdS0nM8l
# DATA dlyjCoc/8FS8IZ67Ed8w6OinJ0MUDejBRTNjUUdexo4U8MmSFFlJu97rq1fheSHQVlUT2FUaohUXWb0Sm2wF7n0vwmNlAUuSx0j4
# DATA Yaawj1+Ni7kZi304NEeOmrlUFfU2AwoL+Rgoo3BQxT6IurRXpfIJIxrxXm2piINvjLXppMVkJZPQFKaRofZ0wRZocqQ1429dTXt+
# DATA fRqVhtAS03CqSUKlltb+rNKjylvBfvvowCKzNVu181amy6uQPdJDhs5m2HSmFPKY6VQfMsBm8HPDr8Q2zYYwSkH7igpoqDOMMSrH
# DATA gZ5piDea2lPJTA5l7e/yLVeJOjfjts6kKCsjbSLqNVhyPuyiPpB13BXOClKcC9MFJz23yMOojYqT4Agq94hUMALixF4MulrMO+fU
# DATA ieRRoSKIH0iOKmEciS/sxce9JEF/H2sxncXYWSHCcafFQYVCF8UlbtlR95msQKbPped7nXO5DrXdgcNWCNOjhiEAjKQFJyE+a+DB
# DATA SZ8W9BnVPzRbZ5WU1c1hBepIpvPvELJZbQZGYfJP6oS/9o0BpBo8nYspzGEhhrk66U74Ih6T5BSgkxQh1W7JOTgPaVvo3Yb/dBOK
# DATA owY19Dw280uM76ysP6iHGLteUbJyajNlh3Ou+dRnibvHww7gynW0/H9pdprFSp2UlizOzqU5xmQwx0tKtSYiNL8dJKSpku5MTNoV
# DATA hbN4cYgfy7Njikid3vT0nTK9L5XRcFQQ1buhQp7UHPT288vDjULKIanPq4yIrgMSFeK9xz4FeGDsnByPEuXy1h0k4EzUTvZ7PVJ8
# DATA Q5QegJTUlmVO+hxui1wBMnMY/7049hwUQhsproFX7JMESS9K0DNEZbb/QWUp05hKfdxAs7CTPQzKwdK8uadV7zwOZCaGpKYMf/z2
# DATA XBYlKT5yqQ5xu+GPCsMBl1yeGvHHa1Ro1sCNC4pQO/IrdGL2K5W8TZ2drffcE798Os/GojLJSYUiXUgWWD8ozpCh1DJl6BiYydE5
# DATA /nahCLu51RAqx9bc0bWXU+lyuZQFBFTEtcXh6wA7QplPEtIIpTjW6Hxux+1B7wCkEM70pj0MG1bzgsnbZGIuvAgL8xlOPaeGw1Si
# DATA ph4kuG85frw6IZwjiRkFFU2RKVcl557Ajq0tqW2uOzg5RrDTgiQaPXRNJxPdBF2gDcWHr13XFRT0plsMVxQQWQ3yCZkAcWaBjox+
# DATA hxfoLLKIUWnKeKbUEaasQpgmGNCbS/c0CnPZpevBnP4mT5XMPmjrLaURo5106/gV4gC9OZTUMQY39ETIzVzmrFNFqEwG56qmyQrO
# DATA yGdv9GjLPRmQqn9u9o09NLa5J0cbVw2mqo4B89Z54a8DCdzy/zvuHTK+35W6AGb7/91auvX6HRf/ZWn5zrX/37fxefWVhZNkvLDX
# DATA GyxA0MTodHI0HNyCKLGN0aQs2ATnNIbQ0fZAw2V6uKQWdCRgcTpegexO1x4for/dnPIKHJ2SNx5oMmDlSk88+ZsCeX8Gp8GXdgP0
# DATA 4GMgU4FEkgEvv+l+gaYX4dylE7gFoWg6XRpSsaPpGH/idP32nmB7PhLCKgMga1XaQ3zSivkyrbZUkLIaVyhgSZ4KZXqWCnhli4ls
# DATA iVcJaEEClsHd3MUYr+qz8JRXZaiEftWzJZs6aI7vN7pYg6B/C4zkqD1GPJJlhUeCV0xIEnEB9kSdtk8eaWWX7RNuuj1AoTeYmW+s
# DATA pDfcHde2Ox2PgusuplcuDU45J5lOpGR1YjgNtluU7KFXNmE2AIlfNJjShE3XM0ZF2n32DWVazVCrcZNqKjUcd7bGf0uhmDtlnK+x
# DATA Og6DqR6LlVmDVWieYIoSJ0eG07T7PSEmJXqhuUFnCUdUYuDlpcFS6LKKpZXhFC+1nKUWFhMLoa5a+o9SkiEZ7aDPOvMF2RtGDKHO
# DATA S2MnxEI5T9xf3waQFeMRHw8nC4ulNL1n77BTLGff1FCyM/AHequpTv9StUyJ/Mhp3XKKtk41V+GCnAp6cuaAnpx/u6AnORwJ6VpB
# DATA N71kOyszUZW0qzSYBG/fvuV0uKb9rnGo3lgspltPVKaiFG5B80dZEidDytRdwH8NkgKF2RMxAsCo7dVa4jDubNycUvA+1kIt53CH
# DATA mk1I9hIJBXwiUSrWKYMmUizV2jjEERe16MyqTzQOo9NoXXOwmwyz5eADUePbWxvrO636+n2djA/NuE+wneK14rnbogFX6bVJ2chA
# DATA pGsZUYJof7g8G5xzgg6TLo/3JTgqoM0LyQyD8gtWO6maV6P7yDIkJlrCvl/t/fEwSSLMUKCCvVUI22SIgOf76FuJmT+5sJ8ADD/c
# DATA kq9wrC1hEIjrFASz1wXBl3w5O4SP3j7e6x2eDE8SjsvlKNqEPZnhLamhNAcDAuTxBj5vXKsxPVLAe/hwzJD8BSMWv2CUM/OcpX2w
# DATA fUhNDXJicDdWjjOWmyrZTHSjAvMWsrKowGO94CUtq9HNWFgHYVQC2/Va9YJ5qNsT5j7hmFBP/a1XmZguhXylKgHWBaBZT9Kxu4Ks
# DATA Wy1Mq4/sWSrh1BOPUyYGq6yRTZrw/luQBsDyuxer5aQ/0UrApEvAiqKZ2kit0evIjMa1mAn0ABc0h2CzhhkGLanz+wimrYoaPh2g
# DATA wQ+LrIz5oSq51Cw2Kc/j0f640hsu9IcT8KNe0OHCHhyM5eRiDAKRMtQ1ZWbHXSGA9PgcZTdqgRpVXlKeP1W7L6hJU68rEcFvpBXy
# DATA 7N8+n059UHj+/RPdxvQPV8+sp3gq3U+6x+CgFjrDOhHkBQ98QOIRyHOjuqAC5ymQHOrwjcPyDkwk1MDDCwTsuhmC6rTTwU3RWWVA
# DATA /FKtCqVZHg/sjUFPYTRzrS/4T6eNFVdljzKaX1Re4AQVAsHGQuyGPJcojdQM3A3x012T4lKhMW+81CRDWI1ix/fbI8gi1hqeTEYn
# DATA 8uKEcKdqS28sKqbJ/aRugSJUD5CRWpRj/En8tc4UULVhawMaljmYoniEp0jGyISvJyj/MhBKMhnST4RDkWAoCPFyDnYXhk4xvE0p
# DATA 8Qz6fmGrKTsjxjsZQDzddkLA/QU74VEM+d1O9o8i48QACSFf/PziY8BJii6+fvHRiw8xiyQknfz4xS8gJ2R08bHMKBk7UPPgQv/+
# DATA QLCK6KDfxh4zgtOHmMmXpQ5+WUI/ITDTJ1jtHy4+B/gmqsVJROnXBZlCwP1mCLAngx5kLBYVGvBQ0cVn4v0/Y3rLfwIQc7+M1faA
# DATA IUYBxEjKONzQTrt7jOaxmC8gnJWJP/VpqEzmEW12dTJUPfj+F5j6+OeYePMjQLsSIxPO9yluBAa66Mysoka0ywIxUoZCon8yZBAF
# DATA CLKkW+o43BtIIpKXgNAYjssE35ID8HlaU38TmaRz8Tx2c4TKA4WfZbZwEF/8L8oALYbjk4vnsrbCmVpy50Uml88Q4Qsa9kvMFP0c
# DATA gPFL1KpPojNv+Z5X4SL0/7wSmWmoGdBeUPWvRIHwMiCDQcLTFx/Zzrh6cQlmobkUOokAwykQRg+qWEzXLC8WxIeUcZy1QkEhYOj1
# DATA NXhYnn6uPdg/sk+MPNowuwUY3ueYNRYya/9+OjpaCqFbKrSG6y8zspok455t7kh6MAxaw7GwA0iKTXMU1KNShyZDG+FGoWiZ6jz1
# DATA mt39/9tKe/tHxYFeaiCYOhSkVSmS3WE0K1r3ZVbhBPWezq7osBKjEE00pEDXelix3UGWbhwOBHqSw0EQl2N0ZW3E5QN+E+4Vm02J
# DATA FcLWC4pTapE1kKGxUFnIl8jA2yIvRJUFm3OdhvZnUVm/2x3VCJkbvmoUK3ORaMNDKMsCRNLpX3OpQNW69byQSNbiMCWz8EfSgqfj
# DATA lfwQLVhh3mJF6YmfVTOmn1SXqpbE59J4ZvAUpk6p+cylOJcWZGNLS0QwDIEWzxNJSuGjXB4My6gaGGG6AnUNIMKQD2E+V7p8AK6J
# DATA uGexhwjMMIhdrrHCEePmHN88yzXbCb3Bs07qmv1nsVJ/x4uTNkl7tQYSmuQRWOZMTHzkoprMixXKdQC7qY2GPw1i3vKKBYtdpSMo
# DATA Hr6wV1vRVZkHANT4a9N6tMGZ5pvySGXdRVe/eO+k1wfhR7v76bdnhAOzNXguINh0iDZdMWmpZZ1OwX1LaQ8l94YVdayTKuwyZBsT
# DATA 5QdOgedzlvsWTqTBo4q+5xbCW4JuWppNMfOgtJxWTib7OOUHcKUQv/bea8evdXZee+e1R69t/z35tgW9vhrVN1jRNINrFiI+RNIj
# DATA DByyKAoV1xqNI7tU0OiRgGEEsQbHpBRZ0PpVuQghKtkM5qxGitTO53yPEGxcSbWgOJflSEbtJtKXzmT53pTmCvtd+sX8TmptrJFS
# DATA V43RsuswkueZi+9pO2mNCZ5TFKhVYBLX08iVoA7mLQxVcJgsneLK5TYd0Mrln570MH2uGm/JLN2gJrNczfh0AwKM3ULM1CdHsySD
# DATA OZsaFbu/FsJoKmwpB2SwdWLwhEDEtE+5kURCt1+5sXdKRsoDAxdWCrneKmVzv4lvyVqDVtVxXjYbY0LO+liZZnMctMwUv8gUgrHd
# DATA qHSxadaTAD5syATiOKzKUl1FTJCBN4IlNs1Ygo4Y7lG/vS+YGAAmxd/5juPtl6vvKU0z81+Z4MiBMSddqsJG5nk1FDTVdFWPFjTI
# DATA TkMzX53q1mqMlcNXVCEBDBNvqU2R5D1VVoqcHlDiaTFcJwltTpXbJH+RQ+ONA/SgN2lxoyUHN6aWhsiX3IuhmTXhA51xQ8OGeOpJ
# DATA UEwt2UI5NqPoHfJUQa9G25PhaIQoaYcSiTahS5VoJZLMCxNp9RLRZs4ui5YlcRaPELRWulOJEXyGJuD79yre3FKjlcYN5d5OV3Jy
# DATA 8UPKUAEY4nlBGeUOBRCbTBX1rA16HT1u4ADnbwLmcjde9/1OW6irgaCfwt3FYjhgO7Arqa5dcl+yqrjSrcjd8mjEzvzwq6Nuu4/R
# DATA 29m71Dv4mHkFHjlJwu7M+XY8MiRyA0BdS3wrpiunrj0hrfw08w06bJPJB/Di0rcNb8PQAjaWgVx1ulMvH57+RWlW4RjEulUE1wcl
# DATA x1eg3CPt19d8xvoMVXu58klOUZnEYVvlnli674emSc59TazNgRx1DMjLnD8586Ri74hzGynLBR/qpE2aM0j/PvU4qXMTvPgl6Boj
# DATA UzN68cWLX0QXv4czJ17iXATBEUAFSGE5D9p6QHX1EWqNv7z4GrSVoDj+E6iMv0Z1+Sfcgd/ONDMpmokc7Du8B7f67VPI4EHKmavX
# DATA qTDnmJ+XZwu9Rb/NgSuhLp3bQo0vOphaL/xu+eWkxAnIIhiKVm27tMnm31I1Kq8dtOMcN/4Ddyzy9idFIRwtCwpya5xg5iDprFxZ
# DATA GR+eADvbxDsFaeQUfa+1WmLbaLWKxptgYmy1+ZVCrLT8BPMP6pAakEmyP+REAIkQV6TFDPWVUo4grWe33yEtJ4VtkfjEZln4RVY/
# DATA srGx5ouwbtAcJ+3syGJjFeBUhiMK/JQ5YdDyjGIT2ucwAcvJuG9q/ILdK6PiAFuZMQjlMobNQPTf6ahbUwnD0KBYk+/gH3gr0adK
# DATA +FUxjJOCk6qxS5OZ6R0clpLpHmFxAHyInL7Ebu5Id3jTsH7bfhNI0fIYFW4jz6khh9PUu3wIX6XpsmQpvI5jpgIk2ViwCP63xu3v
# DATA oWsuF+96j3gbp2ugo43yKzRQCbY/E58NKqupQ5rbqAdTNdUgGVHrG7pbzayp5eSLJk+zdhup9jcfpqLpQIff+SSH3y0DAF5RZwn8
# DATA pUwBSsmvqaclVgmY98WktdDu0WohBbRawFRarTjgekrsJtVLUmXm+EH3dHpeDjAjdB301zG4GcUX/4Zb+ae0e+c0CFlWSLArvxkF
# DATA TKasci6RYZRzFGFabdjRv37xW6gECiODKmzyf4TSof5KJCjxObcGEiNh1R/jux+iJQ9lOCEToEhXisRrH1KiJdCV/6ORMxxb9jnQ
# DATA LtqysE5AoIXTZg3CM8hpwCDFU0qJVFj66wjgusr4LzyoXjn8e3b819LinaU7bv7v5eXl16/jv/5j47+2NMw7JurojgmBg7T7XvxX
# DATA 8qbYnASz3OtNIBWXdHJgaS/JFwPmo8bL7Ikt9k8II8VfPiIMsy/+xceHzWRGxjaG4zo1Fr/WbanEbiXDec+UmkqWFzzLyz0ArOhN
# DATA TsmAW7Ugn+0Y90K8uxhXfjIEB3qInoaDzPvSp5082k21Ymw4FEm7a7GokY2sOPlGdfl2U+FK7w/HgKCqYYAwCF17tFJaNwMOQeGr
# DATA etamJJbiJ72UCUBqZoRhXIOt+oO17Z2t92Ib38lEdqJyD/vDvUI8L7FdLc9k6RESqHiWyg2PAUtQs4PHZX2QbBK1OoEJzpM29wHU
# DATA v7qxdd9PyAwlZULRqjnzHTHJXT4wdQY07pzqB1zSrjTSyV5dDwxoUJQ1IkJ8zF2TZjZJGSYrmg666/U0mFGcXIGftp90y0F7KMF1
# DATA wIMAtM9LLNjAx4I9QZ6gJtq5Yfm3B4TXBUeZ8zx91AL7S3U0+yjAuSEGvZ8ihJSB9YoUDIEAUJgh6eOjZt4im3DJTmGhWNIrYRhL
# DATA k6Z3NjYAvvI9JOpt2y2KypBxu3wctTHIcAttd8roY65drIcHEfmQkt7/GG0DzL1lGIo48HWftfclxcqkdcSGHUDwrIWgiL7lOJch
# DATA OzKvh3gbhxmeG3WnrxIbLNR4OkAduvqpENZpzbEOU5I3sNIe1pJRvLWivGpNl4KSseDi4rnHv/DlYHSGofTvdRLDemEZFVIsGDL+
# DATA oWgHKAwEJSeUeuOuDGcO5LFvlw8gaPhsabl09/Z5HHZMhJLysvDVjfWdlbX1+hZgdtbXdzbsjUQR8ixGlHloALnwi+EhPZ0+4Ivx
# DATA GD4lbDc9AQspHA+DQXvDhcwHQ/pxFSsypYpZQkrO/ahYlDeQWVlcy4i3SLFy6N1xhmCZQFgMeOnTgBoqFBlHYBCq1kcZU5ErxicI
# DATA D2QUWYHcdoIY/LikhiquacZwOoaDgEJE6kGKOYCezXHnFvn7EbmWqYDxOIQmF+wjOzGmeDzPheBs0MOEvQDgD4v5yXkQWFAv2oDK
# DATA P2z5MVOmOLHJARxrP4dKNhoPp8YTm43KQhPspUQjbZDBYR7r4a6mRCsGnaxppFL64aUSTTVgelubgnTAPDsAZJJkdT1VvEYZ1wEu
# DATA c+oeJhWZCzUemEpgH4IQ87Kw5N2eFIpZWIl5U6YUQjlTzFhTGhnyvYfL3vNLi4uLxWI2fGL2AG28K7aQcK7kkPdvjtzExZwg78Ts
# DATA GrYc2LRcDTlMVwgE6BB27koZVMTc1GTJudSzIRlmbu5h/cHKKsmWlOZ8+xve//JugRJDge0dGKiLYqoFpMBdSckupzO75tit/JGQ
# DATA AMEnoxEelqc0Iq2ltBRSW2gD1k5t6azhpkWFRXHYNZQ1rXFXiH1wVpCuEVXpjiidJrI98Iq+dK/xApR/2BSIgvTAf8d3TNl4MdoL
# DATA zMm4Z2bVpV07DDiEjEx1OSKclQKrZRrzCDNaShQc3qzhZcwwDMNTJy0tWg4EHheVKacgrcF0dJCTSlVshzoV/UQ5gQfUlpZHFeVu
# DATA Vy97QPmGDyeXOZhc9aHEDYU/0P46ljBvLBTyWTN9etY6BoZVGvBTYIhEUTkwBmxy1r9ecVoRhufRsoDvoDOteWoNUM29jonHpe8W
# DATA 80WqB3l8Pt+zS0SkmxzUUUziZmGvzxQZH8bYWZR5mjLtxOGdNmY4aeQ/ZVh+3g0/H82Mpw//5AFjavx0+BnlFaDTRBhw+zJHCcM7
# DATA XGkZx4Wphwvn3JnjaPGSx4pLHSnyHidyHiWu7hiReTi4gjPG7OeLFL8/TR5zOU8i+U8hAZQQE0lCHzkw/4Wrm9aOXOKmYKVpgjv4
# DATA vnU7yaoSx1CVOUWuPL9aCIuSGl7ZZI1qQfJZ1xXJVKytH1JLgqtuvimtac1ULrnPwRlh+UT6Q2H+0SzxAqnp0dqDrZWdtY311vbG
# DATA 463VemwF2krvJA4/GhHEjWbqYm7183TJnS+T248gzQbBQllGS9zdoHCtR+cnbbMgX/Qo/ZVaDq6dMgC4nFT6t0dr249Wdlbf8S2I
# DATA oFvn+gVfRuKmDUa6XNHsECJs/tl3L5SMqYc6ah4kC9Qgz4noasfWF1k36kBb2jRjYR35Gd3oJTM1eoogtIxSEM5SHqGVTrX3bXqa
# DATA MuukvEx0DgO3L1VPxnEsUNllTl0NkLiNjMj1rfr9OB23NM+hyUXCyTNq2/WtH66pVfgqChRJJPZ/NHuVCRlKWr5oN08gDk4MQbQ3
# DATA Hj5NUHk9OpkklTlPsmkEIpfmQwun6aWTDGlYp2emvoQJ3xUIUvYqqYURF2TOPAZobgmZHIiAloSPtJoG4mEcNHVPciLb6ox7DV5P
# DATA 2FIWrORvgmwxFwDnCpjzJZU0XBFjkGtOzljXtR5A8+hH09weuK2Y1jmLIlce3Vt78Hjj8TZNyc7K1oP6TjxbjkCj7zpR4KIMhPd4
# DATA l5NrCwUHKiLGEL1qIERPeQJoKxJfwrPfufKROQFBWIgCXN/g5HhPqTPQYo18JGJgNMZgg9rfVLAiEhF81B0DjkKCmEKIOIaLEqPY
# DATA QGOkzNbgcYTZtpVIji3gunNrJf6TKCMsS+BVaCOMZeXZFY3KmMnnCgiDETJB2SpCVpWA2pP9kfEUzNoe5MscHGrY3k0xfeL8jWsL
# DATA JhdaxA9Bo/hrwtDBlmFOVFbSD4D3l250Bjgl1GhCgHJ2kaYE/OwdHHRRPbO2qUs/hoBLAOuM2tjOSrSOO4QQ54CO2wPDXRFyhHYB
# DATA rjDIJBwZ0lnfWvviLe+pqHiGBiK9gmnqAymQWqcL5iK8RzpCh3ETPTxr6klfdNCPmS00Xk3lYVzAmfJ5ZJ2Acnh0Fp8u1Qt1wqR3
# DATA fuBZ2jF/KiCV0gFM13qcX40A/Wq0I/ikmhBYYOTkI/mqnD7Yr550kfWOk6PeCBBrBwR3JA9aHcaf9CxLod3CHNXgnqEfCO0cObG+
# DATA fONBIMM7xFG0IZ63NRkitRikkNNMoBfFJZBG51JwPJXth409Fdf6o5K/h1PSpyW0r5GflnFlOHZslaotr8xoX3KLcuRsjQieDjKa
# DATA 4llYLGbxuqAgygxTUncRsgtfwruOKC8AuT8NGJ8v2jA7fmYzM6sEUTBdNqND6VKB/lB2VGqVmSvZjknK408MkD3IpyFvFHn7mr6J
# DATA LyHu6V5IMU86whmuu+YeJSURfy6zwuzdc5yL/sJAk1RLxrLNaQV5KVMbV3qJKH8CmWELOB2lTKdO1zIkPcz9zdU/9HiHdC9NqZRm
# DATA 4bq3hPwwc/KrNVxfjUNXShvolVDFWgyTzhElNMkGfHmnbfnSS9RwNvOMGxqKwSJWGyWGywlizxgSrvcSqtYMJ890ZAVMrasf5Mvg
# DATA ISIzH9u95z0n2KLpO89Uf5JcXiS6lyXVoPhk0H7S7vXbewSyEqfpo6/kOJmupqZ2YfJEamDMwdni0t5w2Df909WRJKM8il6uUj8b
# DATA VXHAazr+61iqbqa+lVWs9v9JJfvzAEiqOkW3O6cMCaNAlpclpgmANXDOXdwijoeC3w0HvX3Mys3PE2TXEQBaeg99TxURAtEKL5eZ
# DATA l4rt52+fDh3P/q0uGnj1fX/BFLW0MdZPAyHZyBXe+xkrE0pz0EqC0PgpXbLK8dthr/uMZtjIHVnsWGOBSiiMTPXqyv33lI8Q76qW
# DATA AluFk2udtY4w18Id4hyY8Npd45LkZv2hOE7n11dvbNbJGmKrrfPp2TXag9Vi2dqUFlHAcpZkAqgPtnDiSCRNu0IMwqf6JDIEVooF
# DATA iM0exZulxUWFOLE/7A/HgWJNO7FBclltVa1gsAqFbhFoo5wwqfMp+qKWP5qv1HjGTUFLciVJVSrowtylDVXfRJxYSNMHGjw5uwrc
# DATA FI22EwhFAXTF3kQ8x+pAgKICE2J3BBofzFwqlX3T5IO/WAxYG/pVY5iGUF1No0rgyCUfnmpnYTMHaAu219YfSPhW1NwrfZ9Jiqzu
# DATA 2sA4RrBcddp9MBKx+AmmQUSUxHnisJakEkmt7uSoPTH0CjD1XCLGjAIVkEriEFRhqGeYPB2WJUHojI7S1tKWyXCQJCqMa9npnCJU
# DATA c6quAM5Kq/IxElVEq1oEcVYDEExxL5byKs2A1SUKZVOHcju40BABaLvpqgz3CfLzM8+yzTXarjLo3iRbGQgntO5pVQAtG0dsMo/U
# DATA Yj3RQqu5h1BxNIzOdge0mjE7L4+Jd56s3lpcWtwdnJtZx4+H4lBKyZWosw3uVpOa8kSQ/7E1drggQXHPCYpMX9kSZutjV14qAJBb
# DATA eEcEHWucmoCIn2cQGnyDQAF5wOxSkdy53IXuZH8Bn1vQBEIqOiAH6mLRTBGjqEZ/B9cV6pY9hRr+GIOJBe+qyTTAULmcF81uVYly
# DATA yq+EyDQl8EqXwjk/oJFvwI7R1inlJGOQ9ZHfMpFZF0pIWpTu/LzoZMniN63DDOZGah9LbyiTcQWyd6dwsHdWtlv365v19fv19R3J
# DATA z6Q2JwdkdFqGespNb0QNlsNox+Es9TNgFauz6gwwxC7ccFNHqeJ06amqGtrfOm+jkCPspN1ndCzazgEbUnDvoThzigPcm+yxJHfJ
# DATA SIyQ6a/+qp3BI2IJIjqGTGWkXEngGCAYeXsQGYOI+7BWGis+Aa1u4gnwQDlNNYw8ROY8wKhDMc3UYqRAA6XEg2E8O8KyhvXJfi3/
# DATA 89PhmFPftAGZbcg12ndTQ3LzqQEvEdtLDv/tfosa4EbkGs0qkgVH/VYeik4eJVWiCrRPCfHV4b1Zxenz6hlQRdWMzeV1poNy4Ynz
# DATA Ymj9nLM/GKCGdixY6/94iNtUEskNeavZMeYSdKBOCgZ6URjUy8HFTVkdGaQscXMxaWisMnh3W+yo5SL3qXlQsRrk+dVpT7oeEQab
# DATA E/InM/muBjzkUj1jnDfpQS22P/x8Pp73tsIZy6H0VXh8wJBxv0DeuXNQvJluLUD9xVyGx636ow1xdketwurG+ttrW4/qDviGvbir
# DATA jus4rXd7j7bfcJSgB2E5KOQdjtkqPaSMprWUlfwqbZuc5jITgsJtkXoZxW9pCJdXOXfmYTeljWRcz1mV0TjNGorpAKDG85LlFDMT
# DATA qzjD5/kzpyyNYKysyhprCS0AGumcp2IhF4/b6kIxNa6WSwyQkt92yF4LsgQStknhxm0wCPlCbjM46qD3yCJmfyPXWxV7naZhpRp7
# DATA ZMngSiZwBYGlKARN1HLLfUDqi1m9H8BVhaAdYqBhbj4NbzW4lk0WMstQTFnfrnwxQy3WODrluADBKaJJoArjqZMBHbS92A06zNjo
# DATA BRxI5Bm8gpFUmb3knnK+CbQ6ODbqdJ+rcCTGVMXW7NC4mSEZJmxuNmQujKQLk2uGEmiqVxYR0CV2cjqdyq3f4JRVL+2XYoxV+bYN
# DATA jZQGxqEl4pzSuO015crlikRfEgHM9Pn3RfWiXQ8rmkw8een1Losx4gBCCDsK8sp6xlRaaHnddA2lbFFm1HHaXJaYU2uF8mY7Sdhx
# DATA VBIEgwXigWdf/IaRFr9Rn4N4gvvSOJCIadDZtJU6OcM/2Yup9TxycvllFGedWNc1W2bbYpurFdyRb1XI+O/IdGUWzYbo79gNBSHH
# DATA scETTSfWFsN3rHGAaxQRBvFXSe9n3ehvo7t37ty6O4s3en39h4YspJ1SwZOjB4rofmEc/zgQBl4rGKEB5ebN3Ur27+J3KKNJlr4O
# DATA YkkqjzzEJOWwWbMcNs1pchw07c2LMqYRXct8YKuPt3da24/vba9urW1iiNBW/fF2nfsG6hAqWjCO3YGy6L1cOAzZPZ0QGDOeneOS
# DATA LJndfryopWJ5yU/v/J/WTJNDtUjTGM5FF7SrZNnYGWJCA2maB5jMgbZWJ1oqDBO9GzBelDFcdCDRoXbs7ev6/FHw68tFUec7ZaYE
# DATA yKWMjY/IwY1pyIY0G9yApgNBaa8EKwwqJ5LGlJ6IM/J6fZUX8n99vLblnpbT2uA5H8DUdPKAddj6/pmzFtJrwZyFmQKflvzmz8RR
# DATA q6rajAevQCIt+8SYgh4SzOFyfp6RUy11UiGZc46F4zmPycESAkd3PGkxr20xY038yGRiF6WXSDboWnPSB94zD7jM5tx/2d8SGkxA
# DATA TSMXj/IQcJ3J5Hg8poH4IZWGRB/AhveTVgfe48Vyf+PddbHw79db9x5urP6gfl+MltjpQFjHUsF/HkzH+GPOpfNQbk99Py27ZwrF
# DATA +HSh0+rJzd19L/BoZgo/2gb1w7wRFNMzxM3kCYjSmLmaaYCKJbcrqplGijneYC+TMzCt9FDmSDrZcqfQfpov0VQee95fkA0ve3Xn
# DATA WMTfhFXr8laqme1hWVatbygr4auwF1PG06QrZlF86Z++iYc+I5xIRsMkXYjPprvDfh/qi8ihoDL3n97mE7JoXZ0t8eqtg5e0Tl6N
# DATA LdHa/q/c9uVvvfPzhbPYNYVJpOxpuxOyTF+o0UcucM6YZlHLn63y8ra3S9gVMi1l33ger6BT5LTEk6ZT5Gz2q9ntYi9jrslttPCz
# DATA 6mWo3/2QCt+AYNnL7HtZBjguXBnWsJz8r6cZC2ca8BQTowEn/xLGs8uZkWSmQK7FybicmXfvKuxDl83Jd21byrAtfdsJC1MZnZmv
# DATA kOjqZGxrGB1BX8f+paB40lOp+D0cfiG9Q1wtZcGtrqjjDw2385DtwD+RIBiE0pGSS2yNnFKGz05rsQQ2iacjl+SEK2FcihAmxdxV
# DATA nRlzDT2HRFqGDBtGJkfUMTBiexwq7cH+0XA83Ynz/tpWfRUQLNCHpP5oc+c9HUfZk/AAM9gyLKuMkuokpITRGSHyI0Bc0QBlxXpe
# DATA os1oKwGnXRUjo0hH+eDmC4XZ2viRUSiRpBHeLmOVw4HDdltq2qtd9tQtL62jG49W1jxVJdqt8yO4kia915/QOakPsdM1UUCF8aTl
# DATA wZNnEa0ackZlnC9a1IwpYuBR/xRGfubYnH5y1a3InDmJviBm7u8EdbTqP1rb3tmOvaVIqhtmNemqF2J/lt6ld2B136dy0+N3RcfU
# DATA jLvME6P2eP+o96TLJ1suC91uo+Fgv/umTEBvqNNejU4GCJzQ1TX2IGtMe8BxGF0wplDimL0xLHvt5Mv1palkVMNmdLE2is6lo/HY
# DATA QjZIgnMF2J4JHREo5rLIWi5SBe4TctAW5BH+xHIG089nd71EcFyt4fvGSOiX94/EiwV8r5iBAW6lchOP8Nah9fcBRX3taDIZVRc0
# DATA 0Hv11iKFuoUehmmWy6Ay1jDBIR2Sb6Eume22AGnO7PhdIzqxCp5VguaTMvhljroUnCnEVFSfVKOG5Q6iqio6ivd4hLhA4vmDeGn5
# DATA 9cqi+N9S9QyunmOIjKupJ6YDb5w5YBEkbpXHw36ae4lb0vDwkAKbz+LOuIfpiMlIWZY6oOFI6g/P4uP2szKY3uGhpcVj0kE+K3N/
# DATA 41vxuVsBxZzuH3X338cSJmLsoKvx6qP7KF0KqkOeiv8edAFJ4QbPux4MGIUFNLYKWXmByrxRrAjuMyiMa38rw80xJeq4Mnz/rcXq
# DATA UrFY2UdghkLReULcYuQEUaCQaKDpd5DJc2CzviB4G3ApcWFpmYJRx5PWqDvuDcGTLl5eTOLz87TNFUa8ISdLHOOmAnvA0Y6+2hbq
# DATA Mxnk7jkR0bT480zR8bppvB24bePLMliCIRhU6mxLbUL2Z+uNM/WGaMW5eguaBNlzYLK0vyF3gQvQTXNlizRlrbWQdFyVFLMvF3dW
# DATA 9DpoGNhl5JnFBOhidbmytFT5rhBRRr1BN87BFJTBE0bnwcb9+r3HD+DhYzF8PTi3TfZHtcUYR1Hyg/iNxeobyPBu375VFf8ZXxdO
# DATA OiOkYhkRF+I3epjQJ6waikyrjodKpixDGGx1Af7V12hkqgusB7a812nMZBNopHRJkizMcvDa+TSeTMJUWQpT4rDgqve/Gfc7h3vZ
# DATA /sVVBFMp+JTimLDdKAB/XgLdK1qQFfTl/CVgelI9Ak2NWqYyNFXvn0OD2pmuUZCHM1u3GVRE5baJnbuRTYQsakPKMdozJi+v8k4/
# DATA ThBUSCb1rayMD09gtW7inYKEvgOFQaslZq/VKhpvVgR9t9r8SiFWEe5As4S6XGvESp9e1jDQBNKC7v0xQflM+NDDmgxtfzkZdxVf
# DATA Lp+M+3yHTwNlACbHHQzEKrV3K39KPKoIemH4CDxJljloFZnXSdItA9/Rv6gkko1czAO5FYYwG5oZI1MuA/mKpyEKt7aJKjDpAGNI
# DATA l6aTve1AFKNEj8iBqQl3rSGyx0P3WPa1d2ynIaWinmGZbFWhzpEBxQR7CHcQxFDteizuJGjSx2fxDzydaMQp+FWxwRSClOKiTKDX
# DATA WufkeJQUggDjWC5pOPCrgWeOv00+2R0kgrxa7WS/12OIaZbl+1kt7MaW4heN7vgwKdnEDKArmL5OjrkYPH0FXk7yXGoasWqR04KS
# DATA re0CX0zUXLntKaq5UK86Fjw99BIoftoQ83kBvysLHb2U6jQZ6NSUucBlnUEdEgBMtfYyE+7yjIz6XPBmd5QMfRuNNytHLtEqg21l
# DATA NMjAC3bbAhcvX7HmkCaASdgDPeco8C+DMDPbIbm723upu56tVmPRoBLWbYrhy6xUWcZAgsYjxvNqgP5ZSIdHYl054RwYavHs7spN
# DATA 0ciczAp/b2LRabOTdyFmV6s34Koj+oLpIrvq2RnRtKZYO74Hoq+coVOaVUxfJ+ReSantIabN8qMMbrbF80usHb09+8BJnl3C74Ua
# DATA TmmiaCw2sys0RIC0s6VB7tJv/ipmS4tfblc1qlHaPMmSTUu5RNjKJjmNuSVEXdGwFpqNWi1sUqsF67DV4hbBHCe9w8EJAisW4Gu7
# DATA X9lee7BT33pUivTvdx5vmonm6Tr9KVABpYhTscy3xEnsVOtafP8Xkr3nLu38SeLC9mkiaLUOtWhXTtCwDJ90R+PuQe9Zhv+nDdVr
# DATA pelVoIa5EmMGmieOwglmRHfRntOlGtGii3+OLv784ucXn1784eIr8e8foxcfvvhIXHgufn7+4n9cfBrB9Rcficcuvr745OKLiy9f
# DATA /ObFP4pH4f5vo4sv4M5zfPnLi88r0cX/K555Lor7/MVH8Pbzi0+g/BcfWs9F8H+o+POLjy+eiye/evErqPy/i0f+ePFltLK5VhZX
# DATA vxZlQU3P34R2/eLFP0FB4vrH4vtvxK/nogVOg59jg0X5F59d/AlfxgIq7imbdLgrq6v17e3W2ytrD3lA/k2U9bVo1Kfi7xdQWq5+
# DATA c6V/xpf/KJ6nSiOzuBe/xhF5Z2dnc7usx6UUice/xl78QhT5FX//tbhOr30oKvxNePSew+hF5kA5w/HiV7IDfxY/PxRPwRT9ixg4
# DATA egwa+4VqvjVmL37ljRm6rLfeFmPVegSxPffAYLT2w5WdOg7d/5cyedhB0e4/wE857V/BCIiLQHnPob9kZcHOQSPwktHJxbuLi6Lp
# DATA /48sVo44/n4uGi567DVYGiR1w7GhDol+ffG7F78Sc0s0OAtZRtg8HDQczD9xq36H/f1UfF26G/2gdy+1YTo+INCutKXzO/HlM2jn
# DATA L8Rzn5fwLlb/JRDm5/L3cx5GJMBqBPrtpLrAPofdZ+3jUR+9Ab3GIYVy0yxm8X9RDaJVglR/D8Rjtwwr+1SM5i+w4g/Fw1iWmDd+
# DATA 9Uueri9f/Boo3S0AafTP2JNfX3wmivkjjkT7ZDI0W3mezpQlG0QXKs2hhfxw8a+iZJim54JLfO4xjsBK4cn8DCkQVuIvM5a1+Po/
# DATA o4s/iDn5OdL2lzgTX4invhLk8/nF7/EO1f0bYGeirC9weiWVCa72K1GkaALcFfcEUX5UgU3jb64/f3mfSV/IQKffbB2L4nP39m38
# DATA Kz7O3+Xl20t35TW+/vrS8t2/iRa/jQE4AdWbqPL/0Pm/cePGanc8oVDsbsROSiCFc15Zbfwm3WL3abQlLXHS0YvCJDBou3eM51mp
# DATA DZa/qSDS5clrcH6S34fJHMYRgTWn39uL+DIcLuQjY1WYFinVlVP1VbDQEZwv5qhAlo5lgXSWLlmGrRZdTEoRnmhYyS2OAoMk6Rfm
# DATA 4WBQQpBTDss9aPf6cG5jJl2LhSTyKfBIwet+jvxQ8sLNujgIAOcVPPfzF/+duS2wauaVLI+BsIAbx9fwoNgZSWSzZLjPkdmKKj6C
# DATA osRTX+DW/jx2kekNgVt0vtCIuSfghwh9gUSOkBqtBl0Sh7X2aAK9GZ5M4CJZHBWq9R3D7QVxxMkusD/sZGWRc0YogKRdIYwr6cyo
# DATA KbA1avfGhaNhMmE4D32rRMmDzKlLarHyByTvK/km21vE2+Cb1ntCEUJ4WDWKLLK6RhRsIObjec561Y6xBye2fcRLFDvziKIm8Xe8
# DATA O9gd7y7GU1W0dGBBwQeIhLdoKV8KkSJCYQ6ERxCnWXwUsgeeFz5/8Q9ADCBgfoyvCCrx80yPDCQJ6JUPAbC0uHw7msc/Uxv87z7t
# DATA sWjAFKwaDyKIbLzoW1mKnSjJfW6KlkLm+CUIl9Gj3j2V6m+r2+6gJ1SUDF12BFPf/ekJuMeAczi40J4kjFkrUYzB9gE0VFEE0CJC
# DATA F3OM38CLU1wl1cTeKSj8i2qirasUzMJ8IH52Z/G7aIwbDMHPAb6hb0Z3gCaVN+7eRgcbZBSqWtmrDVHK9vZDGW2SRB3MWIWYpr0E
# DATA MQnAV2jCuPlvimUCaiIxkYOfdcdDmdWAgkv4eVqxKmHVXtwZdhPCNzCXTSwdIaf2BNaO+KUXn92XnMHGJiqPxymDZAQS4yfAFoGK
# DATA HNn897AWgLboRPc823XzKspXfADGAVd5YK8oWFxIjxnaQqx7MmjXtvdc5Vy9/DzNMFf2GRjOQSDh0zkTjrofwy5ljKjgBuLKczwC
# DATA PffOJjk45bfSCk4oRbJE0icSAPEBDIKW/MC/aYv8mTRwvRrBPEkYhiTaG06Ooq3tFVyw9dX72ytvig2KU+Qcg4sg3j0edk76PcTM
# DATA MdjV6GSv39sHRGOPCMQtwcYsegjxG2ZmgZJG8nVxS9LTqA2pTsj8myRVWabkl9rh2GjcKzWnksxV+W+eLkLvG7AdiGn4Wsg+H6Gw
# DATA 85HUjaHCLiT0vPiF9MMEc21woPRqQct6h7wEnLGqdLogyBS8VEairAo+BpPcmgxbiXhw0EkKWKFMDlaj5GBLTUg9KQmjMhg+LUja
# DATA qJxM9osV+CVacTwqTOFdKO99EaHe7Y80CnzEDwl+cFb/Jzitf0Xqzecv/hFVEh+++K2dBSmwB6ogktHpdIHLsHylyV56W72cGMfT
# DATA 2QVTlsQQcYI6FmIoI1F4SMbDuRGcLv4XDR2KTL/HRiWO7IUcRclehpClVD1igD8UNPwlakX+GHtND/gEh7yAjRc8P2AYM6DrQgw5
# DATA svaPxI5TGXWPyX7UewIJO+EnCyj9js5HZbp/YCmG9YTyUMpaF+C2BXsyU57ii/8flV2f4ub6qSXogQBoy7OmSOiOqXj9T3i4UaOK
# DATA cqIhz4oOSoT0kSWfUav9qOGA2cTGBwQBUgzQz8Sax0EizuD0uT0ZHvf2uS534FQ5li2EzR/5qxVdc8NOs2bJQCzEspKUqLmRDGTj
# DATA LFY26aWHknrdHjn9dKPQ7IfRJ0k+L5MhycSnhCoISZH4gC7WCeg7R7DGaxh9R67zCEN80HtWiyuTflKOA7OJcMnDpHLQAc5fMCuJ
# DATA n+7FaFgSLL3bPnazZsE1Nlx6HTOeOOifJEdOGCDUl5wO9gvyGdGHwbBgRHMPE+WTT5OOQe60LiFSsW90AbkbSoypc8U8WsHmJYXj
# DATA 7uRo2CkxDoKDwGemKKcHrOgymYncOBHCFf9QePfWG7cDt4GfRf8lWhwuvv56Fo+9v75ttrkqeIHYyv+gjB3G0Q+46dr6mmIcEdoI
# DATA pK0E2cJdcaZyMMdMVVKFkFbY1VBDikkMNfNVYh2w0w8OC3GjM0iau4P4JnbT8M6Q89XtY0ZqSIKh3FbFO8pHrzs+7k0o9L5wBnda
# DATA +/3hSeeg3waT/qhHVu8YAQNo3sgLQT3ECX/o3cP9Ib3Gb6mpS3lVpoCgdlLCCbcR3WNOchRoHIiBRiIKszdGsUoeMmoCyU89bSTb
# DATA foLuKGJEgcXxjzH/UPk7qJAKJpyYll/i4p+BOJThlqhIbBcv/oEE+C/R0Iv7z+/YAPIVH+gEDZaV+uw5WTLhkdhBhjPh/mRfGZ4n
# DATA t0jxL0jSn158JioDi9WH2gD3C9zwjMVg1c/s7jIhRBbbpdIgRLfyk2FvUDiIz94/B/v5E/DSJ1eUkjX8MrtHBWEVMfcu8xpwNjek
# DATA NqSgUiTZTg5BMKSEs6kYrGC28yPWYgSAGolBx7EBDVm5uVtu3vy+vlIxwSObZ8slSByKpU0XX9JUtrRoNE8/EpwB/ZtjDpCg1sY3
# DATA 8e/NGGMhkOplR8w0sTjb/USjg9p7ri7ce1x+XXjSHi/0e3s6FfCCuLxgyYVpDxmyoswTpLgoVX1TztRNDACJb4rXbsZ+HIgdRmbk
# DATA HXK1HUbfRMkJqaPza08cH7HoZg1Zyk3gYkTdWGwxb3PLUxMnGU5M5lnDDJKRbvG0RuA0N5apfsRCwNJ1ir4ACes8Ku394265QcTb
# DATA bCjEU4AK4gKn8xqHaAXXQZeHP8E58SNkdn+ymB23icQCaqwfX6412vhEpkZ7hsWkeCBanz/BI+rn0crqo7pS9yZo9Bab2ai7Lw6I
# DATA YhJJZ/Ksu7+NSW1+ejIE/8YIdCYd9HXcn5BuJjnq9vvyPulPhCDYHtEuhh3RMZK7u0BDu+ITG5GTN+jiDfPaa3Dttde4hQZ9UHIq
# DATA bjD/jYsLkhZuxjKI0E6QGjceD3oTIWvcNyIhtrq2IW3n4bZ5Rt4drBwIWabGEV/lIYiIXfawizhcmmvbHbzbht0i+CzyJqsxHJIj
# DATA 2rMDgQRCSEqOhuK5x4/ayfu1RSHd7Q7U6NduCEZHY3ozvrELSiLeqO7evn2JAcLFk2t45MAYgyLWlRi0dh/61NiBksRbG4PVtpDD
# DATA O+1xbb4s/hct3iot3akuLlaBT1ld3xKEJfbNn3U797v99ul2d7926y48tQlK+QQOA7WJ2GOx/DWybDZpdLude6c1bHyiBtYZi0Bo
# DATA zKWiYnIFxEgsCYpkGaFKz5QzFNABxl8Avgmp9yZHKlZzLCVZw1e1YYRymFpp8ZP1hpYvK+3qGMhCmd6sMJGEoQJV1Bh8xU6buS5G
# DATA fhTITWWN829KmZaDJ2sys7L/pMX5T8Y4KO5boLQahUNLHHdUNeCGG7Or7WpXpHW5XbH0Xe0KarzadiQ3tMn0gfXclUenltO0VNVN
# DATA r8Z0VZ+tToOEjKqNE2i7IoVBUTKfQtsVU4QOF+yEp5KgafaERU2z/Et3g8i7aiXmhXFTm7b4SjthyFGYwSQNaGtyca4QrKJ/Vkwh
# DATA GV53tiT6avSDbneElkqJXxTJrRhP3JDTe7DfPwG08wg8M/aGkziJ+oBGwAeSpOJnSW/Ek74MIuVlWTUG01rNFOzJnTKN4RUtFBR5
# DATA yVvPwro0n7HTZdJGwMNkgVCGlU0k6BpJmCf9JJDPneUX8FMiwDajJyi7WHehzSGMp6DMQuaFr1/8Ax0fX/xPcszAAyYa5+GAKXZm
# DATA JwUQuaGLKhtWY5rFN81b0JJmDjfyKd7dYfdq2Lo9T2tLMXIp72uwvv+EAEswgSuryEgkEy8/6cFxxeAHOuWgRCDpRv3hYcVx2Y8v
# DATA /tVwbBEjWhUHKMOvESH5dO7RLrVd95x1u7HpEsMOi+his7a+VtIOFeL/bG6HiF3oSM1IpZbudLn0f6KL4snB09bhSXvc+Qa9ALP9
# DATA /5aW79xdtv3/lhZvLS1e+/99S/5/O12wbbfHvT4APiRgaIG8oYxD9Pjtd4UUi9l0eTsqkf69N6Cks2CJGFOC6dMsF8CD/cGkP4O/
# DATA X3J0MumpFyheZjYPQP4N2EVSwYUOOxThNcVvjtz+wt5xYvN3HOVu38n2uugOntTO5ueHiUwSIPbXh6utlYfoMr9qKHyn+tltkUej
# DATA sY+Bj9gnZNV88SGctnUExOfS5obhGOLf38JF8YqY1jejAD89EELXU8CpuvgYfGQwnuAXL34TT/XhE2PWMrZDmQ9EQhAe9dBMaQzy
# DATA JtpuLHQtG+mXrdfwZuVpWzBoOdh3bi/mAdSkNyegrB5Ai4rpCQUClSwtejD7RuN36Kn6s5GNVqcLe7/X77tAkrqWLHOabUijU6ZW
# DATA MEk7Tqp22qePbP00mGLR+voR6tCBHL5UAUKCTLSF+yUseWKbCVrywKhG5m+zfOxxPmvfX5exb9zdGw4nLclOC2LYSqwi25+I45FY
# DATA ZEKiGfaFJFNjlYun+i3DWMsSQAI6GfQmtVQFjfci4sNqVZamPKr3SmjvC8sPIycFcv253CuO2+P3UbNOLxHqC4FlxKx53EG0PDHc
# DATA ZXTw+slwTyxw0WnA5hsNn4qX+sMkgeHr997vSkWlOItNxu1B0oNtDw+WruZRjOLLqx2ZE8DUldJUZDhRuAid3Vs0Q4ya1CFCe5Sq
# DATA 0FSIRZCnotOjrKyTozr6UdRkeg8awSKltdodpOoN7RJNzSGAyvGoiEJuRJwzV+yF7b1+19Aybg6TSW3hJBkv7PUGC+PjqHwQec2w
# DATA qklT0SEiVPkEDkCGms7QVqJHvLGgYkqhLsgejvpSJeY9RU2OaS1VMM+5NU/USkgbgUKTrFX68/BWRkG+VSbOKawAhfJuR26QpYiC
# DATA lkXTOAyhK4ZPnMP519Oj3v5RjWSmCv4oSanMTBwmXidkQcw+RdIQb6VYmrgpvwEIo72nE07wwVPxENZQiMUP28wgLng7OBdob/Xs
# DATA 0FyjsUY+J5Fymr4/Ht6ooCtfAtsBJSI5SSCvOA25ZaHIqJfbmVFioLwQb/v3kEjFjk9fczTyJ+wjJXjam1J6NsLx/kyxwBdf8RhK
# DATA W4gaXr5QFmNkPSKI0n1IXLJnQhbGGhL11JRucYSjw7Wlo/TH2C0SLdVFcNx0A4tpLJTjh9+RTi9pj49bwH/Bg4JJFYnO3gOLoU2Q
# DATA IavFYoxQ0xbY+oLYpcz6VwSPkeXLVHIgW4DODVQYUgiuRCsRyHGCg0mU1DGgrqIfL6gq+lGPHfANltFxIW/3h/0+AyyVy7gbY9uI
# DATA t5fLgv0QzdUQF1IzOnEPdxhIKzIS1HNaW9nfPxm399F2sQTaMlo4Ohu55FTNYjB1hlxpxgswEcYb09aPJ9sYGk1srDj3HYvxenrU
# DATA HTDYPAePtXt9Q3MZbozdetOkmsElcq7iNJLXyxbdwtkL+edi8X4O4a8f27R98embEfknoU/zH6UFNlWEQX7AN+TFr6EIMJOCUzR6
# DATA QFpgtGplFIr2eJlbEmOH4RoAhDpl0/nGMdpyIpEF32VaiuEMIQ7YNdWirTrAXN+vb+UC/+JiqEtJhX82lqpNhUUlr1WXmqB2BZT9
# DATA uEl6RPO+yTJlqcwyKViMi1lsOmbzaaKvdnp7fvE7dHAHKvIt418oLX/Rc+OLF8S0OwI6+BBU+sP9971zGTjCI4TJgE+Q4tdGa3Wr
# DATA vrITfUA/tu6/uyW/r2+8vfHw4ca7lqRC6P1CbByfjAAKR+KTHIzh9OI4tiJWvgN+sra+Y2KfZGOh+HgoMg2AfqO19mDdVdr+oHu6
# DATA NxTi0ZpsaaGYDckyU6vCCC3GqLDhe/qxFKbJGDNQgInTprhYgH9KfAWAVVr1H2Vopj1ZUAOSvbyFwRvMDLCYWAkxKOCI/zCc9c10
# DATA /vc1oiG8+AeMuCFeGdZGxbbZw1xOhuFjNntGBthN2ORg1qqMDqbtAoN5/wnVar9K1aEFOiglivgvzcZAiWrK7UNwRfyGTACZ+v+l
# DATA xTt3b99y9f+vL17H/38rn1dfUQdvyEA+Op0cDQe35m7cuPGQU7dDJiCiEumkVoF1wqneKY07ZjhAODjIazAenhweoUSopObchoGj
# DATA dgIGAfXzuL1PlgIAfkE9Bmw5dBP0voDMsgUxwcnkHcEa+1cBLyBESPUdXK0mVG268QF4hmVtwMpOxn1RV2VMrZN1cmNLcBs2jjnV
# DATA AOI9Ri3a4QGxiYN3GPN8jrKTo0Gd7fUtdPUXkpyRI2Fu9eEanJhwzvswwaRykRJGPLe6sb4jBLH6FmBt7WxtPMTHbTEElKnjYT+e
# DATA 265v/XBttW6fwRikDilGqRHnHq+v7bS2NjZ2tGwTchab23y8BSk8IBFpSpnlJ0ui5p2VB/VtDJFCLQZnd+kMnw5QkYORUpRkkmFo
# DATA KetFzKk9T/kFcOboDcRUMmht70De2RfkPBAvFOcerfyo9XDjQeveeztYpRE2r9S2lEJqPDwUY51wdpyxnGlBUIChiGj2paj7RIfH
# DATA iFWxCeGTyVG0ByY2sY7EOIzomaTE2T2kXCrF6ASPye2nEZOhjASHNUbnN6K4Gig1Wz3I+IgXWBlFR247wYaVRxU9XGD5KMRsnvEF
# DATA VpsY6QRZO8MuHKI+mcVcNkLqH/RDaQobo7zDrgyE5okWpeCY6KQ+nEOLZp1w5OGI2e34mpvHSDd+dp8HW/XtbVvsdjpMOVLkvKJK
# DATA QfbLybk5GIJaDCNA4Z9C4Pwti7FGWFsNWPIB5PP14eRtIAcnmswo4CzGUUL/HMqsgX9RndrtrADGt2gRnKiRkgBJHUHSGcolMaDk
# DATA xTp50huiLk5W0ODSmwq9AF4SzEIsqS6moQEeJAg1kdoQAA4kryZBsGA+1L5QsPCeCvkyUUgFNKcVMCA/K2BNEEFrXZWNKvq9bxi9
# DATA aDbkg+D6dNx+Vlgs4VSU3b7okWkWvSIrxFmoLTUeUfu1miiVXsRljHMITmkQorD7bHGxvPts6WD32esH4st3D5qcMg2fLYoz6PJi
# DATA c87uBE8MtLsQuHozapzFbT2PWBLA6BMToQfFb/x73iw2ysu3q24dnIVwhbLMi4LmQpn7MKchvxPyaaVSXO5G/l1Vh+H4vMB2jMfn
# DATA PE1tONVrcL1MX6AOzzMWqn3CUGcK08NKelMV09sYXulItuK6Q8XOelLai1G/y9FWesBGRwiTzt6f/EjMAwy7PCXoVg2xWa/PVT0r
# DATA N2QbAN/wTBbPm6zomqgucTPHoo5ALj/YpLlIa1G6/nuA1UpMXXBu/Tae1uVlGrcGjlu1GUzTqIcA3VEKvNyTk+OCKrSBBTYzyxbM
# DATA oTCVRxT9VKPonKEaUYsWq0GXD3euOBNYH02KYHlRPnOdXjLqt0+jNkbUtSE3Q3RjMWKwgRsV1/8gm2QNr0Avla0QVQ1S1puHR6By
# DATA I1mDsYK8TUjWN6MleWNVDD3wnX53UKBxDWXwQNLdnmBGDetZTlzH5I8HbKzCTevUHe8Tf1taXAy8QwRAjZvHZxbMWtwmJca2aCwZ
# DATA fZnSb0hmWQ2zUKfQbr89SiDFCc6WeMmiyoJRz4Egh+SIKiJ56CkQYbAluH0VvR5ARPgxNGRLUpdRr7xkbvf+lnIu2Pl+X5CCJQ8Z
# DATA TpZSWSyIhRi/RPjoDw+Z6bOnA++5kDMVUhUFMnJKroIpL/yckHmjK9cG6HivELxEcbqUHMnYZku/xjKgmW5Ghd8fdMLq1Xe3NtYf
# DATA vid1qpaytf6j1YeZylYPoUCJYsAn/SyZVZexquchKBcaD6cEK/rMnSo9eRWCK5Jhl+qylWCU/H71HQoeDwAOyGesBLppqAhiRPb7
# DATA kML4oOP6QRlcSqtWDzoc1+/TZQupu0AHID5bQZzHRAeB8uGIpJ1C3AAZgfLqTcYHuIPHr71Xfu24/Fpn57V3qq89qr62/fcxufZV
# DATA Do9pj0cxooleCXQOgZRZ8IuqIi+JWEXUxieTg/IbEI0KPU9qMbt5SBmE2yQ9j/xuMRoTU1rXWJ820eSiypXNzfr6fZcUUx2s1HCD
# DATA RpVaWnUd4FPGP2YIarINSVxxpZyGPFrKs4NuFvOWLE7gECYJiHtwZMqmMIOJUd45iW7lsTK5LFKHGAcnlRMyA/x2R4oXCNyy+Czz
# DATA q+yhMcVZGiGpNDF6h+5u2uJzRZzdOoeDRuXx+soPxTCs3HtYj1NZsGyLPzXTTF9b981VIOle/15HTPt8joZjCSuCQU/2LB8LHsAQ
# DATA SOg3CJgZ9FzAb9BxQqlst9a2t+oPCrIQibWRGsWSYxT1CeBksN+mg4ZZPkN9WIot2yhHrU+63felQOO9X7bfd7oI6qmaLAdOGwX7
# DATA 6QCNphpwsntMwcD4osJwkP02S4L2iH/BmDxBp7fCHvLsxjIdWNQTjSo8NhZSW4cfAQGYHgLXby6HwcPSWX1Ga7qDDp9kYJAh22xh
# DATA HJfhA4waEA2i5jyD0kc/qL+Ht2LyPNfjvNc97A0GKQXdqz9YW89dFKAXUJtgy0dAD106KN/wJnlaCLnge/quvObQKw9U3Niq319Z
# DATA 3anfj4w2NHEPFk80uFzAdiqy+kIcfwSPSjSmlbXm+a4EhPLPsZZBi06vDcpjIo/fsyoA1PHJzL1ci85kjZS5s6Q4I+dllT8DqfZY
# DATA zKEshAZPlZfkoR+0ylAV5k6UNyuH/eFeIZ6XSo1G9e5t0BfhQ+qpYM2JkFC8t28ta+gwqhLET648Q5uAIC62KgHf8VidYWbFd+jI
# DATA Y4jxuK0H+J0x3uBGQmYNLKJhvN4sFq/8oAxjofcgQxrvdbOGJLghhRImX2p7epktKm3XSd2vMrYhxueY9AYn3blAoIuRwjqd/+dk
# DATA n+bpiNBSkTYrwJzhXCS43Y93k/nCW9XuMzCO7SY3i28VGBKm1TTQY5rzRfFgDR6uzBe/Y2etBmNN5VGxGtb5aM5K3OcDoJOngtQ/
# DATA QL7yAUt5H+jAyA8AY+mt97unH8CWCUoyiFn+IGn3Jx90EoQOgM40lppY81rKKMslRg8vNw2PN0zRvXtjN46LwVdFw0EhgiUUo7+t
# DATA RberqQFKDk+ld9w15QmS3oKhYhBFZAjajMIZtR/Rn/Ab3GLuHuALxAZwA3Kafo6YkTVxtSSRXuhEb6xF2m/gj/Kpp7pKxibUlDEo
# DATA vI1LFX7hrd5xsdA+mRyJJf4zVCUKQmlUa00irj1BAN3xB2Iie/tFoLHdbcCkGce7S0bZ5qbq1hBzHaKwxg3Bs97a3bOIU1zfrq9u
# DATA 1Xc+2FzZ3n53Y+v+B5ju5QPeNltviX3zA/HA/fr6ztrKww9WNtfo2srjnXc2ttb+fgXSIhXdQrky1Zli48e7491B82Ycz9aB6UJF
# DATA YzfZ3W7OvyVqnSbKfPCdYlxKFQ6ymrG71z39O6OTJgRU2u+92KaBrPILAMsjXm/yX1HGzUq5OV9dWIChSxa+X23erNK35s3ve2P4
# DATA /ezWP1va2200FstvNecbUXlB/Pv98n+T1iLvPQnptX/UHrf3IcAagXnUL7Ge8ElQkJoXIT5iEoPcJpiUfhsX063liHwcrRuv1KKl
# DATA 5dezRFYl0N3n42LEOTsTivpuJxNCcq9EO0ddpbC1VHekqQTPEcJqR7eKCsDwsTxoa6nlyU8cheVXytw7Id0wvAGQI7KxcEl+P+fD
# DATA bR8Qeyct5YjSYj+VgrbAb5ERPDo+mYD3cfQQX0EM+hK0cyDY0QQbDN4T5CQgfrYnBDwfTdqHhul9NEx6fFTW0Z4k8mzVH62vrELK
# DATA qa365sb22s7G1nuUF3gyOW4PFhTqTVk117WfpWKjCTpfcH4Dbarm5DOKb9Uf1le26yraU5r12GmloBVPsUzEJHa6yqGQSk72wKV2
# DATA AWtcONMVny9Iz6AFmou3lFtHC103ameul/654QRPOGVJ7Sxe2Yd9CNQi4MABASmAj/pk0OHqb6JEW4LM7aLc8iobCKsgkJf34Voc
# DATA iNGNHwsqLK8ccl5sPQXmOSI+pzcNx0/23ikoJw8jZQYIYeNuMhoOkq53AuXrJBMt37nLniRwxFRzDdufeBys4vqJS00gjryNZgIF
# DATA m0RlbMMqty6gXl6GYsRSwD5iMYzq0T5EpZam5IJTq3iCt372FXHI/MluR/B0+Q/wyfahE605tuvsjNsHYGvpJVgeptb0HhqJHV2m
# DATA praevEzHOa8D9AW80K2wL77GDEk+SeJNNWUmTIEoPCrWoIgtF/8W3xLDY5Y8pRM/rG9tC6lBKd/GeO6enAjWXThujwBRlcuToOeQ
# DATA yUujJA1OC/AS0OnS7ddvv3Hr7u3XyZIBV8VOhEVepi08dtSkm1FhsVQU66BwOyrj6qByddis5U5TzbTYhI9dQZ9u1ISPUwCFWePH
# DATA AcK4nAE79461ihFXWqLq5hqG7R1IRMhUxfK/sXotRP4w0eRfvGZdPOBYBg8re1LMRKmglEZ+/vjx2n1+FcUL/JpzZf3Xx/XtnfR2
# DATA JeLSyHRDacmI+WOx68hfnORWQQFXp3i/sQNEwAlszsDdFr9tE5noc5buKb9C/PH69srb9dbmys47sdWifHZN+bBn1fS9+vSYKUrS
# DATA g2VAs9I11B67aFj6+XRALINIVFElVFO5lkyjIvW9sdh0lH4ULIpmOTM9uHqjSHx9ZXOzRUcpFKtDGF/g6VyLqCcMn2Xqk5Sixuqb
# DATA EUIBeghb5fpjXWsNjhAHgPB5dvf2udQ0sIbB75JUBCBMLuUBMgBkmY3Q06B3vbWcSUSP1ra319YfyAHgXRm0FID5etzerwy6T7k4
# DATA Bf9bitjrtiTdryvJUVtIHiiNdXqHIPoVA75j6XRfEuI7KV2rVP25g+ItCwKaKpgLt+jlMeAZMqS+xEQQZBdjhQzekICD4B6Iodp6
# DATA 5sB5BVHH2JFdcBLGBCzET4b9k+MuOAI3LBdB5R3ZwNdJFYXfIHkTldg7CCpXCsYSwCeZOVMeJ7ggZSQETUTXL88BG1hM3tKVAsV3
# DATA 45aNlRt5NS4KqWS5WWwamh61DMXsnY7g4BXv9QYmxCMBwjGzKWrAx6pfJbtXtyBOQNwHVnU+F/JeML0MYKtoyIY0Q9GbFr1zVa1H
# DATA G4/Xd6Ditx+ure4EkqFx8Y7hDmdP6r1krSFKt7cWiQhsVCCHBPXuppe0yk+RlkA95UVYQezTVyW5FHza0UVQzEqvg3AE7GRZRXPu
# DATA rHmfeOo4YbgsJIpRE8s/z33AVwDc7XZavJHixtA5OR4lBWmPLqaiWnDAdmEK5isoCcQRHwgbchVHBeIvqDeQbp0S3cLFwnUAKXzA
# DATA 26QHigkT41YFwHDwS1S+h6Z3o2sUXRHqFzqCUEQsvmSODtxCHYfXKADvgKqHgzJ7JuwO+BrC0tpwvPmxLkKkqyMvFiIO2Chx8Lk7
# DATA tV7qSI0t4ENllAg/whBBsl9XGBpxuTwYPhVfuDUzlzSmkUotQR4KECBFSLCgk5+cssBoSC6GBggAcAHzrA8c61TlPRW8EDe1NyXd
# DATA QUxnuxNNADuGttVuW2zZONxKB5QqYqrEA+kbZ0YaAkvUlLLpSwmYEluT6gowKh2XoaVHE+w1UzCT13jExT7QNeXGLHGNG3ZrOfpe
# DATA zRaAatHtxe/eVZjlR9qmwLpRwjHeHSPEDuqDwD0/bhb/guQmmbLBl5GUjyZqpKoqJrvV6okV22qJJvQPyLZsRiyLi5V0slOP6COO
# DATA fsM856jqUOTCunxHeOMcYZbp7ntGYe0nXW63p5qwhiWrPH7XiU/QIeukL+34bUaDds1ttWtx53zyjrd7T4Z2MfQsCAHgpU0RTmz4
# DATA j5TdnJ4SrFW2Jgw/YRHe+sZOa21dHMQfgjeYrlqqiajkRsy/AzAd3hN6WMChiwlGqinBDcA8D0+PF1O4c+BMH8o4JQ+YOLBEOZ4P
# DATA QGaM2BV4Okn7QCSnRepv3ZAtMSRxBiixr98YcTBQiiIuVoe95duQfgQez+e6FVZ3uIOautoKMVSF/cOpccNcwoPPQ/FNT4DTsOxZ
# DATA YDq23BDVIjV8ETVdoy+Lv9Q1kKcTOVvpY+IIo9ii5XcNCXHIsQCKcByZXCcP+ABYXL65gaIbQlzHkK7wDPEsiTLtOCAMcxRjdtLF
# DATA A5gMeKQDnhF/FJX1u2YgwSIoHl9fXkyJU4F3OO4Na6zJ+En2xagJCt2pb2093tyxOJNqMvZMlEKw40KCqqp2AFK4mVjAJDzRFTOp
# DATA AXdXnTvQHnYIqpnYARifHiAZbpoKmLKMiyMOTqE5Pze2Kz+8mpno/lF74HNP1BkjASCyB5kQQGHc3idMnCCHkTdRZ2owzrRgriy5
# DATA bvM+OAjce7z9nuf/eRoKpCLvYb+bFUC8PBLiW+9nXXMFUr+LockIlXIf/6S5dKZ3xHB1Jp9O8lE2F32LnA1pOogzK1pSm9ysO5sO
# DATA VVXBxfJ8IVGWjCOHkNkPx+1ON8fens7hkeEEOZXoGiohzPGnjgqJYvi01ekliFtmQS15HYEQQtlOZBdQIZHWcXsgiuuQzQuJdWo/
# DATA Nlce1FuP1h5soYsJdmdty+IJqWsAfqasALr1jdI/e5Pn3jmnLx5DHRiK4U6Jz/H33lrG3ht8WbNM3LjVz3SvrplFDodByPqnd+wS
# DATA G5ZdgLNrfS9j15pp/vPvGMqRzZW/aKOAgDoKs9fzUDVZjzG5VS1sa32dHhUzFtEYE1fvZq/JQMS2k18jlWJTVCmExZiJVMg6tTLC
# DATA vAEYoAFgaEJzHFpSdlgLKd5TIIZatUUFqhuMvvSo/QyUYEAD8ICrnsOX7oHyB5VyqfUxSB3sKlrsK7F0CpmyumOuHy70OrFktOIS
# DATA iA5qP7G0S5ajR4jYCpfEqrIIb4pgJo6LWzstFUHE8lLND3WaC7t7qp0lp6geeHAcl/nkU26e3bp7vssPhqK6ZiDhlCVuddgJNJHB
# DATA UABQawsLMMmWrHBJAeHKT4QzseZLb2LOplysTjlg+ttYnrMjGf09EAPQjzDTSxNBrcvgHuiopWRMWyEnlRbdAlv74y5HP6FEMp1Z
# DATA UnQeIqHogD9jvUBuG3ZDzLcgfOq22wUsJcwCGuoY1GRUJ/G7GBBIUiMMcdHItVszh0/vXAru25hCQ9Qoho99Vyy6qtHX8qscA92W
# DATA ZkgOuRKJ96Uk3ys/R7yU+BbaPJQY9jI8mRyjAhGuKm08AbY2Vh+u6b756Vdpx5WqSsS1AZ/QuJkxm+gPwQXTXKaVi2vSVC6o783w
# DATA TujIRvOU9CUsE5yCQwEMUKc3qBlv3q//cP3xw4d4B+QCuf4o35T6GRIhXl9aXAzL4BnLenXj0ebD+g7u/PbSzkcPGlpGyhM6U/qM
# DATA cVSXk3B6ByYTDJMTB8gTTMD0IZLh8uK7FEEuJVjhet/YrPN6DwoczJkMUI9mAA8oxxqzrC0nnj4zU60exv4JHLRSQEZQN3h30U1c
# DATA g/kAWqTd5H6Sut5ePz7wuqdzZ3HKLsQemjYmNaxNMfb2EkZHtw8r0ISmXkl3ikbGJATnCSrdoEaf4ACfpyPEoIhOBRqgp99tixYC
# DATA nNneePg0geTErLUA6BmggEm3f1oJc8s0dUjqgT/9Zi4rS7rgZpFHwBIjhsuY+mqmG4m1ihi2nr1TcmiRQZsvl03NINRidp3YZbQi
# DATA 2ruTn8fpZDzmyEN4R5sFZwwRLaYVG9Qlz89zzsu4/UR0Ht0cquoldi1n5xrVJO12ww/6B1mFayYeckHYDBmLBuXcNPvty3MPJJty
# DATA Q+XIwPzQozayM2Mix1ar0BsMuqGgXLyOcaIMd0Cu0tLR2rXhMg4oApaXfBByCzDHBcmBAb0ZkFuCoruLsK3b6eBsi9oKiCkFY0PC
# DATA hXF//V4xUysWFNhlHjKoWIhaaxspWiZ7/DJ3N2uYLaoLNMo/3fBcPkOfASyrFM23wgGuuqqZW8z1P8TzpbWhKS299HXwz950p4Wu
# DATA /CXjJK5jKdDRpJR6NL+81jlF7TKNvYYN2dN0uZaG4qX0mZe0tGc1MLVx09AFL9UB5dhEsw7uPHK2XYadrypwn1ivv1vfcip6NdoY
# DATA dBWmLgoaPxmKjrb7wI+Tk4OD3n4PHbsgrk/GKEKIFmgdYFTa4gB31EsQ1MYLRTeBukyOx+gKCo9SwixU8/MwJnYLpqsBLlAGymWx
# DATA WsYrXHozNQT85ZG9shG+cp4ZUsrNULorz1c6MIUU6dL1VWvbXX9WZj3hPl1KEZ8qiXw76vc0Vbenkg87wJRS1fBTdfbfjmre1Mr/
# DATA pajgc8m4V6mQn+K8BAHn1kMzqeEzCfiqlO+G3v0yGndXb522o7+031kubPIMnXVvcDAMaeY5rDQLLlxHIhECUO4ykqMZ9dxw3zQh
# DATA hLTrU0iueCWKc2wFa8+nk/AVK85bYRu9odYkKjus5lTHoaZJq9h5yLodYr6sVsfW2LsSuoEB6deMkQ7v3xSl5maNNkAENjZ2OB7H
# DATA 4qL6CRbE/m7jnrVPmjgEGMTcWlt/e6P1tljgXB5QdjE1niRQQH19Z+s9swQkbMeBy5km2tNhknQOh7mZzv/2+rRzMBjEp3tu5oq4
# DATA +DeduIdy+3z84leYl+tD+Gl5MKSci2RKwFoGzEQuxTMpt4UAAO0ry7B0R1euCm9iRGENogrzhPxM1VgjLbO6Gr+H9trvpqmqNciA
# DATA NiUi/aQ8jZ7pHQ0T0CBeoBZIGAlJuUPT6+HCwTxHitaDGz+UiWn0NJ2pr+dVTmxzJgs8VyEe4hW+F17A57uDGyoEIL0doazSxsbk
# DATA dSj6nj4KBestzuTqIxcmHJC26iv334tnacpMx7JLHM8sB3umAjU5mlW+UtOzd0lHJxOkIVA7sikvygaEAnVn2sno0tW/Gt0jrTLU
# DATA Ryl2ERf/uH0Kxy3MuNSOBl3AjR9RlhidZ6kyN1U7q+iZB7QWpiupopFPSTJQwi4Wl84GvyHu/M+aGVs51iCrXBVydUKeuU8vvnzx
# DATA 64h2UtlqSgeTj+/qE8xeW0hWJWPrMqyYEuAxzI1N4+C3xZZT6dldrrCEwtM+E0EzNkfr0dr2o5Wd1Xfil5llTqwEk/yvF7/zs6V+
# DATA hplSIZ3eLymFYDxlUqce1/KYPKeJeo7ZNVvICxedqvOhegPZTnynn+xURMWpxbvZc5z8D0YaHddhc3o6nWz/grBlwE40AiFxZo6i
# DATA YKvPU8TlSxh2MrVR36gR/FVESeOjB2HIQBBhhBr2TrR3SjGmo2FvMKlEm2IQIJA42kRFy8KgO4FDdqBUVjZAdOqwhOcbUUe0PxxB
# DATA XjOl6Oz02oeDYTLp7YMKczKk/WVfpkW/lMk+xR7fMiHs86tBjeUw1fR1aV7kkT/5NnPNhMOhN6Vc4fUpPO2rVMYmk5bNXSU9e7SM
# DATA imuaFAzA335ve6f+qLW5svoDyJgiPZvEQXDz8U6c1dNg3lRjDazizrNpL4NBhwjAMdK/fierJhz/aRlbjW1KJmzlU29QYXUp9R4P
# DATA nBvw5iRCv5x/SC4JCo5TUvF+3EvEIBza4D+eSin1aZUDZtB7to34iwUzx2Vl54hSIh4+6j1bG5SsBJgVfAl5Fb0q0wMgMEBrgq8m
# DATA pnIGtIFg7eEV57q4iN1gQNHgpajd6fB6T05GolUYCaJeLAbeAfQWPp0W7ng2yUDZCj5KtL2AMffcFhoSzh9aCKcVLZp5B4gdHosy
# DATA RTGs6vTMq9YiJESCUf9UxpKJJVBCDDHnrb1h59TG1cCH1IkzYI/oDjotiStYgKfSHiIwxUK8ShCaZQDEkBkxJaBiQEkZKMCCWCwh
# DATA xCKiLcR5q37YHRxOpMQNxizot+tviq/rt5NQ75+iYZpEDCzDGvIjnLw0+jMD47OJyoQD0OIZ4TbkQZ4PmaIRVgBE0/a422K0AGwN
# DATA 95bxEUxQYoJIEP/cQ0BiPPlgDcV0yy7ue0h5txdvgYAlzVvx2xtb99bu36+vx+c5VLzydCGzkYKP5oP6Dnnb4h1SM0O+WJIj4mx7
# DATA uG7YMmCa0bixL1w4RDZH/ZSOIAHBpxAvgJKbQvsXUv1ss1qjtNhQNFlhnTKbV9vSw25qQyU6Y0p76M2mhHdayMYFJ/xEOB0uf3MR
# DATA ZOljitUj+jl9W7z8MBLBcTTv7K2hUPKXrN1yR6Yo2EvRfiDyOGfLNje2X7ZpfeTIisIMJtSCBI4+5240M0mMyyNsaRXmafG2nXF7
# DATA kBx0x+U6bG4UK8jqN35bUEallwjm2Jto1dxi9D04tRT0M6iytEFyr4yYGefTQECk2cN9B2E/nbYUM90xDBEWSpaIcDg+E8YLfQVc
# DATA IBDvBOPiGZdsq/ukh+qF8297yYYIE1v6ksSJi2+hvU/xlH+dVLl85+5fEVHCjAUwHHRo2DdBm5pTc/w/NKgh29IkMdqKFZKXdLua
# DATA +cl++VJ7QyqRk1h4Td7/GcjbVuN+S4Rt0rRnm7kKOk6Xqa3DwW3rcACmu7c3Hq/fdw8H36ha1GrQd8mDRymAYDmZvqWk77kt9qks
# DATA NZLu0yV0Se48GmPRGbaEPAjwcNYZ07wPPCH8AKlVpGMOTZPvNQ9PKURA4xUF1YckbFwPYwE6L4esne59/FmYHrbMmILbG6s/qJtU
# DATA bpZneYyix42pfJpIBRS56JSkGoYw1/GharBYCXR913RMYEUV/mkdDDFZECZY7YE/PCfXBDpqtUCKabVimfV4nKAjh1h/+L2yMj48
# DATA ARjDTbyjMm2BhbQlZKD9VqtovAn5yVptfqWgXRzReXMTNeAMNIy/xPlsOJosKJdNabkJFmbutPtHQ0A2rhHIMYqH2mnSQTZAmHQZ
# DATA dCqGoiyRMPFZGVrSzOyGjIPMfIiU58U30+7323vdfsZ9NLNlVwHeoOkFoNo04z6j92Y8wbiU3AgOZuVn8Q88LfVPEKqKm2n3pMc2
# DATA 1kUXXXIb3Xzrz+AsvnVC+W7IrYTWtoKthlwhQCs6qYKoqGKHwuo4oLk08wa+ReYN/CoGjL/h7PB3nAn+jqMu0dHD9RIFmTiTALzv
# DATA VsXBT/idR5p/8ahmV+JRpwXpZkO4ulXnqoBXhC4WsTV1WcUKOqzKYcsuzFxjGSVq/Am8iD97HT03IVR60ku7RRXn/ub6c/25/lx/
# DATA rj/Xn+vP9ef6c/25/lx/rj/Xn+vP9ef6c/25/lx/rj/Xn+vP9ef6c/25/lx/rj/Xn+vP9ef6c/25/lx/Qp//DexKjrMAoA8A
# END_REMNACUST_HELPERS_V1
REMNACUST_INSTALLER_PAYLOAD_V1
if [[ $EUID == 0 ]]; then
    bash "$directory/installer.sh" "$@"
else
    sudo bash "$directory/installer.sh" "$@"
fi
