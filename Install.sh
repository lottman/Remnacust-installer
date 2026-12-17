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
HELPER_BUNDLE_SHA256='fd8be82c9eb1ed4128587dc7d58c5af828fc078ea677ff8a7d9a88e6f5302541'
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
# DATA r/nmXaLCRrsBZLjm3Xnf+8O/D7H/jQL+b3D/dx+0s7z93/qD/f9vXf/3M6wVEUx9dehiLglvUv4XSwclk8mSFI66n45GVCON6ckP
# DATA U7xH8L66v3w9p/oWz+fTVH25/FkyU5/xoptxMlRfk/R3Lw58tVwkY10fOJijn0J/jScz+zuXDMb8hOOd3VO89aLMYVbxnh8dne4d
# DATA Y3JG5Zvp9/3jvReHO7uvTk4vvtg7eLl3fHLxZesbaLZ3+IzafN+HTxerWu0c7n5xdEw3mpOrFk+IzYdr1U8ntT/nlhefvTp8drB3
# DATA cfLFDnDZ7Yp9C0jlB2s17/n+wd4JpqNU8hu8wnmeoqriN9stkXeal/3maAn25cUVY7HhO9qQpdsjx+pTTpTolpbtrVz4tuXlDJRT
# DATA cwsQzqyRV6uAhadaGyO0lDhK8HfHOqYJWQKa77QsGCV6QmLAOd8tUwp/Fz8ZftQeq0rNe7Hzk4vjna+wtHzfLaJBj3DB4Vk79yh3
# DATA siyq4mKruoZYmTuKQ4Cj6lTEkMgQPVdXnAz5cpM6EbguUye3lVidyruybRtyxJcaYEa1uixX3hfhffE6Vrctb3kri9JVqNaU+k/1
# DATA 06116/QDfj9rrJ/bP9U+rn1aUTHSe884yP0FwrwEKl2cCfP1L/CGhFhd5yGJmhj2WdDVkdXKujpEQ7kXo4SPiC2WM9i8WGMcQysY
# DATA 4ZXSi1iPKMkAHVjPkSvHVFtcp6jm3Vd9QJ3dNNCo0p2Niu7aWUeGAe+kSfjo2Nx+BW/9RVwP03RcNZ3Cr9ZMdKlsIBXadIJOlgjb
# DATA NoHxY7WKvENDTGmqMo+s+T/yW/ctxjN9M58sxyhNF/HcnFESXotFR6ZOmI2+1qW9L+fJZaoyeL7sIbdtxNOIs3eALT+YY7xvbmcq
# DATA g1AtFInDZCoPz7bW8VQP9n/OIOHzshLKCFYVH9pZRSgynu2c7vgVqaBobwx8uLuz+8Web8sB2iDqe6d9R3sB+63VHnOy/tU0fjPj
# DATA e0OcWfpyVZFZD5wXiyxdKYeJgDIL713rF3Iho9ExZKxgGoIC4fIjXs45Xh4+qzIb8j9hfiT0qSB2aFTezkFokXLtrClLUh2uVdZq
# DATA Z61zzRapOJRmdzqh5Z4BQKBAN+Vieo3gbVaAO/e7+BmGq9u7ytRJDlT1lEnwJpksJ9uKyRsO+WDBzfzR8iL+v2Bs02kHrBiGOSnL
# DATA cTCnmg7mjL916BypkQdIZ7DuFSC+mh9k2CwOJmYsugJvW36mUwhVmQn02XJoh4QDcAV5/gh4qdbZIk39MWbauFSSl3X6ugWuk1Gd
# DATA B9YlCzg8/gCjd9qD/sZjcCUdFcaXGVvn3LBnfdw5FjGJe+JthY1YukNbhE0dq/ibMFxF1+q4o+tK4dUz9db5g/vq1TRbzmaUjap2
# DATA lIK7UvvXl7AMnZrJ+beXteVQOdqtGs1B1gcNyUKLLhx3q71wx4x1p2SPVXqKnqrKU7LfcG1J4danCrkkijraKd+Qxu4HMy9X2Iqq
# DATA 1Dw3VU6pAHwqp5A2Vo5EXD1zQnT9HNYYfprd/iVo+LW/FKXzL1nj/AZUzpocHX2EOHSwi0BRzZyCrLWwyMUqNBIRZaS2yObQO4B8
# DATA S7wDHqYL7MFUj/lQuFXOrAs3JidVuWOGBXOyMzl3uFBwNf0f+k4jpAPFsD8QDiyUZ3ZDtpy4wzs6IBOAqtuBFCZWwiP4GNPWKi6K
# DATA W8GSRVwpXhLKgK3VpSyZlE105OBbXP0tFmF0el5XZ+LTOrrIGZ0tlwM8b8vNHrlsTNIei1V67DNADofX2/hOWRpyX11VlESahF25
# DATA SNi304uu+MtWC0kKrFPkqhnEn7lFXkGg5mX86n4+4DpcEE8OQ/CjlIuo4T6oOCJGWM1H21rgaEzcf565qO3xxeIrWI/Tc5EF6csv
# DATA bXFMrfnISq1Qb17uv0TIXXq3kFtoU14pajXJq6sZJ3hfKeDOuuh0BfHr6/YKZAPsy5znkKnfQ2SmeLR+qST5ttABbiLrFdgEyhdV
# DATA Z42lVrc3qNWURq/li2NIKUQDw4r6Z+ZIt6wk7tGPP5aZKxi2cIy74vLrc4gu6M7xO0mZ5vR6WuyqRStqrWv59qoKXB9BFa1/Moyj
# DATA KKf1W0p1zm6UM+M52zFfge8eI7IO+ivYCLZFJ8YwDhqRg6/C91yiuXU22DovMQgdI5C2wWqTz1GO1DCiXMhXZP79VcVVVwsdhbsS
# DATA 6fOzRE7is6e2Mex3xSqSIeuaXK18XbIP0IHb+Bz+g8eXad+nw59uJ2njM1zn/aMq910rtRyApHKGg3J95Q0H0dwfIfP23GlmBbGn
# DATA VEA5s0yzENcwGzolk8Dh+XTBdmW+xWaQZGAbWCaIYXIFqYqDQMXyY7XABuUB6Yqdh7jaKcwBxNVtfhGznCOCOyURyd2Xuhz4GZiN
# DATA UulXv9iQ0r3ay2ieKNHL2MMaI08qZpyGrjzyzTf5nx/ngcBrxgskKnis5E+6oHCxRji3UB6/IV89zYyb1Jiy1A0dNxfarNsWrWqW
# DATA zqqKz9VWcXf9msPm1VVNxedapZpG8bxMpoQBCCm7Gt5DIiVdLmZLOjdgCLP2AA3zO4p0b1ZQbqkMkBOOD4mCvFdrOkr5oBEBcxrM
# DATA 9+GXalGfw4ZEb3X+iBCqjxix8LcdbaHugyDoduFP2bEczO6nJcf36zaCXOli8W3N6fi3KjEytMrmcZZVGW+4gUnlxooKBNV2U1fU
# DATA FqHBgkJXbcNFfcg+e9B1R718qFVDL/k5e0zA/IQjUew5pIIo2LghU1euL+1iy78pIs6IKbyRl1F5lgB9v9mi/yLXbjbPVTdsv9AD
# DATA PAIVTC9j9I7bkqyOL7j1JC1pDh0pKDCIpvQ0rl/OUS6xU6i9vZdWeau1o1qZduaWBV2wQnson+hPDXQgcIEN1l9qmp1Q7E7sH+ft
# DATA SokGp8gkZ8Bodwrqu7qnL/eOT/aPDtXAXNmjwT7Rx7j6pFcpJMbRDPVbiVmh5WLOqLOsuQ8y4VxM8N1BjzHiHsMKbTex/VSRCN6s
# DATA TZU21HkmpwroigV2CIfI0JRVcVb9u8YUOZwEMbJ+jyUT297VrkjMpzHeyC3Vad4tubXS1HVrHutCw4KPt5VCB5qJi6235fD2u3sF
# DATA kOP6qt3dWRuvat32gJOs0zsYYlT3OiH7mS622/pSd8XzpBxywQWg1v+RLn7LXaB71t5+yybhU9uWAWQ9u5911JzXCE51IyS1VluE
# DATA /QUiOy6YLbIUUz4bw6vEt7CCPynytoxN1blG0yPMX7qRjcsczasGKuuON4ozf/Om2eRIl2mzog7QI0WgOammLk7S/bIJfM/VX6Ip
# DATA gX3c68npPmXgmm4Acda6ew8VximcADeNy0I6K+svPhoNl/E0VpfdeLlbV4s+B32Q+l53gyo/6Xoa1BlAfe7PPgxYcgaQS3C9BBUr
# DATA nl9zoa0owIyQyAK64UulOJ8SRzLYpbdy1Q3Vw8z1JklKuMOe+pLDQFcwALyg68JSjaiI5sLkMBkSaZSUL8qvddX2Cd5fP070vdWk
# DATA EGOuUUAchsqBqSQkpEz8jGH5UfJmu9IQA28doyDJfNvaQLXVlPU7OnN0zXEDp8gjhwkpvv2Y97QTp9t12+umptq/2nL3lk5IM332
# DATA XvVQXrRDaFNIE+2eGD+U3tRMTxqUmaacRm/pW2Nv7yf7J7Al5BuI8L0XL0+/vrunxErhyff9nSndtWQFv/H6ptlyOE6yK9oGGcp6
# DATA swfU/aJXSVbS3WyehmCl4GF8Kh+ygC0TL4Ep8JV+vgouqcQOLP4gaXpls/9dmNH9DAkoRR13L+FNXA+FcF92QfS/LqsqrY+Bk9d0
# DATA uLpAgtMsjybzRG6vMPeofGRzEut3hVz9JtKzU1nGbP9H41x8KMq7B6SBLFQy7UoqwXByZGM+WcxjazPZvgZX9VjpyRAioQ3vvO54
# DATA cO00JXpBh+vBtKz9XgoPpDNFa3bpALQOqJ4axggqda13PVAwIF/D4N7GhKVHt5bg76ObI019GDy8IMXmD5Q2UNUMNCKpWgQh0JAl
# DATA WVu67oCo0ePyVxnn1ruOMV/oxC54wCULlNZLTSVNyDLQdNUD1lf5i6URM0isFtceLoTBtPm/yBGDfOrtd5//32r1iuf/W63+H/L/
# DATA v4t/a2trxzFWqPKz5YwurIkjqzIy53BLLesAnQKYEBpB4xCVjdFybN9Ne0+6P6Xrf0CS/nIo+oz+5VZ/RJ+r5x3vvTw62T89Ot6n
# DATA THc+jyQlYNDfcHkVzhtJ+mScLhZg0j8xF9jqMjGFn/LXNq3uo1hZxumv5HG+73EKGlgZVPkHJbe4cGdc5ub+uapKOMVf8sPQ79Dz
# DATA ncc3LhJSLXxeLRazbOvJk0vQRZZD9Irr4Y5zk7hzJmvAfFQXDMedt/9i53OsP5g7ByF+pK2z5vpmsD7i5J+a92xv59nB/iHmwFMM
# DATA VwVaZmmWUDUlfWuCyf6r/HHFuVauEA02l11LvvQfVyj4qwqh51vNpdmWbqbAgB0WjC+wJHeVtxSmk6cLyrgo3vSiS/hY9xrRawgu
# DATA v2+FE3SaNkaB8CEXjNyP+KbGfNxB4dWKPpguSA21euS7CxjOB27CcW5crVqAHMMinAaXmakg+knh+TOypk0Tr3iPovXGI69nSOeX
# DATA FPgy10o0uBO5yNKqPXyD3tMzmIIUaxu59w1ysUeblqhGnc2CzvQiFgqyoq9dLm9wunCUe96OPANz56NsRavz2rm9oAB4vtjy5SUV
# DATA fZOREnZK54G3ZkkHuXgzmHsW73L+FJIRaDqgWUpWE45EVwZbs/KDcZYytZMFmolLDH5PgizOGrled65TsAeD7DX2/IyKD6LnhjvA
# DATA s2f0HnTk/xQzlPn3CDuOxyO3s/IVLJ0bJ9C7+JCnJdg7LymupSpYWhsHU+vxJEwSLhoo5tDdjFc+12q2Z2ysY3+KsrZW3ABauvZl
# DATA t36uhOfMfDl3o2n8kjrCQ2ivfoxKcJ3E9AWrwrncPtR6+daHThPh1AzXuZVc/7pOUroxSWG6GCeoWpfgqK5+uO03847cUy5tqVwG
# DATA xPREOwVNI4goiQaUe9DeI3OXDDk+ti2toTFfTqtnUtASi/Th9M7rnAImTt0wmC3wAmiZLv+IkRL1kUHZnoC632nWDeA1JwtFjZgt
# DATA ImhNeTjdxyfiCNXDksAawzN0UMVRpuc8TibJws3NtDLM82MDSNYK8pK4bWTVh8j3wTbi3FF18x7ft8WXjDqhWWnGkVkzndskHkd8
# DATA FApvI4A3t/h9jvnKWFiL8IKlljLpEypfL6RXUXUWAy6sqAuZOylSaqlZFhUun7ucp0u6P0HNDIawr/xTL+q7s2VsMB0x7zF/gczb
# DATA tw2ivTtMLP6YOnfBcVZE9+5eeFi1Si9yjU8pq/s6jmcCHF5+AMxU7Rv6zdJl8psIMdtuFnDhoFgRpzWkZVtLQmPmHlUgv7P1ghM3
# DATA vC+TW/fHDPDB/ISXch+BVVVddYGcJGEfoX1bbH7lOPVTlR2306E1LKsv8XXvkbbT0FFIl6lGeFCP9amJaPmVmnWBuubkCACu69aD
# DATA kEc5sDUpqgEMTereXc5M6XZlxw1LZFCh93H5blOVThfAOcPc3nMZnjUkHeZDm/0+Fqfz1MSYxLkP0+WULE3HEykNHL23ZGOb4S0t
# DATA mA8b431zIAjvQSlv5pX4VDrGtuQUjRx9uO7ohNMPVuyV3zi/q3+0rTf9VllJzmMtMwVFwHhw80Rbq4Uje2K3wW5G1h/P5663dwjt
# DATA Xt8bjnTNgBIu/uAl6N/3tXgbwfuIsnWMSLAtE8XjGG3ap8BTfCrCW1fscAZESKmDUrve1fUKqzufUB1evTS1nM7GS/rJtt96XJDS
# DATA 0iNO9MeysKUsD6spZk1k1mG6HPP1eeiEH98qxTZZrFoc7m9U2cVFBZDfCux3tndGm8pCDE919WC6NV0x2BylVGrfxrX+wUV4bZPo
# DATA Qwr6suzBuCZfxbStLNcV7ZHVWuV5WQG2Xlc25AO+bCWp3bK44hJWd7XRF5LZ/+s5h3WRht/jGA/Uf2kPWh3X/9sc9AatP/h/vyP/
# DATA 75cSVdX5gMI55CIvdrqK7Y8KC1jozODu8/fm6rbc6/6t+y/BDnsJJvebFd5gy/cr9Vrs+hN80JnUVjnLxV6H7XwZCisxmu9dI033
# DATA /oPMlJh0tZy+Jt/bAnjiOJgMo2DLOaJgWXs1rJGRj9AyREoRpP7cI0f8vKRChgp5c6hqEVwCP8rA9lHKj1zeTPMxUTIrnd3S8qnB
# DATA E1WYhS8DKSr6Y1jc0vc0f1xnJ8XqLqxsVrlak5MMuSIAnSBwHgvl8XOY433q5Lv/8u6XXNtbFfL+B/jz2/c/f//X7/5ZKHP93W/e
# DATA /T1eYf/un7AQuK7kIfBn1kG/3BXUcvmnfabOPJPzqY8oM3/34Ayo1rjMgEqPYwHy3zwwA0qcJu30bXBWobTu8y0/ICINkECZNHhO
# DATA /NlcJBTIUtAVnHyT0HKGCwzKgbmqzxKCkhM9tRBXTA+aJeh4Q5o5Y3y495TjKPwzOSMEd44PkwO2BJs+DU4XyiRTOws6ndst8UaH
# DATA ZGE1lB8ePAv47v9SeOV67oT137z/GyIprOQOn7D8+/u/oZrw7/8TPP5HKj//z/DSv/CRwZIC+kIsFoh0DAEtAWBu6k5ZJqBgEvW7
# DATA SDjBfAIf7h6E+b9g4fnfIJG/+3ugGoTlN1wWH8vSA6VYhemx3v27f4ap/By+/+1KeIlkAMK6iSwQ7Gc5uM/LM8LkurORFVh6q0e5
# DATA W38Lm/huHeyR5Zv1t9jhXQM4d+PyZ5VcOtZMuTBG9wSxrJ633jKUuu7fuRqMh6kUrBgTNqCL82gJ1Mkk6yEbE8753sdkWdrcCBYC
# DATA luFX7/7l/d+V7OJfVGpl565W3Ln+SHT8sUTDKnw1e/5EvJmevnCTHRgfOjVmtL9494/w5Zfv/9rHP/gByAxmdy/PevyxFxdiUwUA
# DATA b0srrwCgYoErO6GPKhL2wbOGLfV3Pu21X9NE+XYI/hnm/vN3/wL/94v/wd7bdreVXWeC+cxfcSX3ysVVARApqVRlqFDVLIlVxVgi
# DATA NSTlqjKFYEDiUoQLBBBcQBRNcy0nTiadFU8n6ZkPvWZWT0/WzNdZy6m4Esd22X9B+gvzS+bsl3POPi/3AqRU5Z5O3OkSce+55/3s
# DATA vc9+efYSa42kGJO7IP3GvpFLpuY19kYJrp54HiLW0nOi6fvXrf1CHYCbzD6Lm/3x6Qgo+k08EjeDw4Cf08wcTMen6krU1Z9059Mh
# DATA k1PqwlvmlIivSDqhcnr2gcDgPJcFZC9HiJEj/oIJ8U9e/pP6++9efp2oGf4K04/8ArOAwE78zctfJh8PZp/MD/wA7nI9pRgDxbgi
# DATA IlcmERywyD69RgQHDaZ248btK50X3gwwgJ9UbBIWAbVAosNV1JoezkKxz0noAyQva/kSX4XMuCLyWxmn1gp+FBnlf0WG+AteJMqp
# DATA wjlQErVQdEbUmUmwVkUPE6rVDaXQ3d2XolfHN6ISa2qXcKZ9+M0pcPmAQcK3WiAP7WtZqINj15ITCCe8cZE1dJz1OL9xA186UTHc
# DATA ESOVYAZWFDzMOy2IePEwsu+qMLHeFA5dS++86JGEJnBLttwNqoEt0KLF2aFq9A9TQN4YQzSNU25F9VKLT9UWdBO6KL5xRkAoDDR5
# DATA zosO5wc1n40LJhcoDaSVe+tvQxFG0Vd5ZhxaQbKZKg5SHOxHSvnzU4FNhqNa4A7gSJ08JkfuXKoW0LsF1YRSaWTU/wl7/adqIH8D
# DATA 4oOS70LRUz36UpGVnyIf+qU3JSC+qq9e/aU4ivDQuRohvTGwi4Ojsy7HyTLQmNwzg8jVWoxqGRST3U/WG6pQjO4JwftLtZJE2hWR
# DATA T8sCl6mD6bSl5Mc3HGaP1gv0uZif1E4o1t1kZhXl3i3jBeW7+OWX0cGrccNa/QeUK36TQKYtIJnqwW9f/ouQG4BGFY6dc8mAfhbN
# DATA HZ1KTUTGh6wSHM0HRbd3UIyH8xk7o6fNJrpH4VsAuixKYvk1D60ZCAEMCxA4ARpUYHkBTF1oUIhUu0PNF4ufv8Pt/7MkOrFfpdFx
# DATA 6REUSzUNvO1LYGKQf0wdpb+CDGh0nC7VOLYIOmsvxh3sc+REEYMmSI1OwsvTyuKM/no8DXd58LGGbYj6IZTPvCIaTkULhFtd1jEn
# DATA 17ij4bnTpUM9UAEgjL67mCq0zySHrmedziUOHxIYI6cANfwFMIeX/wgHTVBQQ3O/hhsNHkstwpReaIjBIXUsw5kQA7PptIM1lRVF
# DATA 17WknqsvL99n/lyN+h+Jwb76n9Tfv1yw0hbSSXRZomhop0pxK/DUrzpETKo5BVfRd7XFa/yfYVnhTqaW9c9JM0OH9grcBscmZSih
# DATA 97QhysQcXfbJNuUa/wv2XslDv5PcHyqJbXBojaCgwS7QhY7aYiZ7zzpD9J1SRqZn9TCJusPh+JR0gP7E1fVUmtt+x/iksuvqWufC
# DATA seXrvtsTaR7hhkNvBb4ocMtLuDNhVsZ/xNP2z3C6yo6eFtTAE6LttLwSrMu5L0KTO8W6I3wqKWFcmHfbBUvoeGj0U32GLuLLWvSe
# DATA 5/0aKffdFb1+/fp96BGujTrn894QKX2f7ynsJT/Sto3ZcQ80FhzdRo6LlrqC8cTlCQZ8inO9WjyiUBbA46+dFMqhXvQwGKXoxxVY
# DATA L1aqCF7/m1Rh3Kdg2t9qS2ikSqlDo3ThD/TzsAInEfB3X1PJYPORylP3T5gLFTSS6sgtoaAqE1guAxBVyopK/UPATCRWHGwFrhQT
# DATA 1mNPixU3KmCe/MTxbosW9ztlqSnhWGnamvutW6gkqKUHw/EBJUKgq0+JBwwxyCVhp7yZuCzjbC9inK6sEoBjcaUrcQETNq0W4wxr
# DATA 4AeXFtV+L2KaL7DQ/d0fAjMDa7c0MfLk1lw5iHI55DJHcYGAcgnh5NvN4E2+N04UrdY84klBBSZpFQmxzfHDS5HPvsnw2lnvWbXP
# DATA kDGILlef1bGnv49c5K66raqk9oNbblio6ly2sPYNvWoadB3wS9+TtjmySYTGmRbJ9T+gKsi0HfVL1mpesWSE/wehw+ZZkI+dewVH
# DATA xXSqFQdH8VOoB0r1eDJ2cugTiESs1q+ozs/Rzr/ldtAOuW57WlnuT5xWT0bmLeb26c+MPr0hc/HUiPgh7C5DkQLe69dNNKC0ZhbF
# DATA yUlyMGoezAG1paT6Ii+tR9/U/JkxV1g9MUHVsXz2GsKmLgENyTu0BFCE2Su2iScq7CltFEBFwu+zBd67xIx2zwp1o9l4oe53a1f0
# DATA OXSyGf0+/P8g/HvVz/+2euf2nX/z//uW/P/2pr1RQYdSXWgpB5ZiZBD/U3CMA2gT8qm6wdpgb0WnQHIez2dUFnFFVBHwGe8Ni+VT
# DATA vx2OJ2evn9Rt8Ex13vya9WbLR5LrVG/TIYjchDzjPgM3ZrDMYn/4GY4oseVQzVKHv+Yj/NtNIQcHmfKyjBSjnEFgFRx2vEV3UZem
# DATA ZC2LBsOwMYpU66FSyjYxKi/bGZAe/MOMbcgTGM/dlpjpP1E0QMcqKO4Nq6NkyUNQXiWPDHkgmdfSQasTWU/6g96z0VgJ1oek81Cy
# DATA M8LOzMZJcTw+NRsFiRxuFJRm59wTCiDDHcO2b/UxWZ7wVT0ZT2h3OjGJDOCIU0g5vuRdRifBcdUP9E3bun82KdOQeVmJMufPxjJa
# DATA BfAW+VP2HvkXMOS5qU70yCgbwsLkPWEP/m91WfgX0LAFDaEJENxUXLe2aFofnU5Iwx3ZmGW3P2aa4IghomQ30GPcer1eV9rHrH0U
# DATA 3CpIn/2173ahrmMvf+c6V0CfDVSsuoHNuj0EsJBew3wgTF4+ucls8r4ubM6adR+uJza2gXGOxQSRa4b6GCHNe7Pmbnfz0faDjRoh
# DATA Hc+68M76zELBP0xWx4otlkPTg1Mbf61IC9y8x3i3zdWvZXbM/4a31J+reVRXUrp3/gp9bH4LOqTfgX0ZlkVdQ3+tZja4k//m1U/J
# DATA /g63738mP0Q02P/61X9MXSDILs81X1V5th0nixQepS27HwEOlGJBWgnBP6eoV+WfyY9hetbWMEHjc3XXArUuz4Z6gFdMgpvQT9Vv
# DATA PwlIvF8tq0tVE1ocqiMw4E6hXDeaQTy4B5A9B52KcJXN1RPU9ta4fBwKm7MKwB45GoNaXROdgklcID9iQ64CkffT7sOt77n7yehO
# DATA TZGdjY/DIubtg82dire72/e9+ks1rssTSNh2SJV+DpvuV3JLko1cbMq4I2FF/4h6yUd0qt55hwwcpYfnEgP7e7XfSbnzDzikr5JX
# DATA f05EDVxyqwekjhN6f/8T++/qiYCPFKVDezMokH4FHrzqEbm81UQDd1eVAOG18ssE8ncYJ4/eZDI867rUjv6BuCy8yDvsVF9SsEir
# DATA JG8IyhFj0CGNC7I0UPl9OsedOjzf7u482N56+Lk6q/hLba+N+3vbO+bB1vZH2w8fbn/KYKryEsrnQxU7wtNh23SsjDXnzIujjppI
# DATA 0ykmEZ16op8Qdeg4OzwkyNriZSpikiQqIqIUTzN1WZr7S/ISRFefX7O7AewKIMDs6wSkl4oLGcJxq8UVjWsvAnoXm1WYcsLms2/t
# DATA cPUEEIIDtkUe/f58rERxFVXlh0MlXTotcwyPuVKwv6LQfIBA2x30JYh7EF0Q6tXEbiLDIqUDJtVL3udmuG5nJm20N7TRG6E7l7fC
# DATA jKHB8Mza0noT9X1kRahraZ3ME1VFM0qpZKMpXFBy80kwyALgoGs8BgCgjfiMOBJddBTkWOX0lpmw1yvV4Vi3xEhWgqrVq6Bu9UxW
# DATA 7iymPnOe6nQJieY/KQr5DygBouugbhs+1wJjuEsyKd/ZG4c/Rpxn20k702yHhWgamJpgDk0IEZSgTTUfaazXfmooUO5FIJExxfxc
# DATA Rp5TQhlSia/JGpEoxgQ2hF+TA7U1myBXQdf9f0QHQ/QlRNEbY0lCkblOPayDMyz/lQJKM8ld+GQ/BX3BLj80bqmMudw9VtdCfYsz
# DATA 8bRAKlyuIzy1ubCa+yyQgfEdPlT3bMC94Hs3fYRWtNZNykFDTyjoSHvSw8XHvSmqCprQRbQ/qmmnLla0y9/M1SxoKzX8nqjL8ul4
# DATA 2je/1U1i8cr9rY2n+FOpPHFNXcg4voYVVeLAn5EHPDGInyBH+E2CC6kEEY5bAlH91V+iyelfyi+gBmTMqixqNeg7xurpZarz8GAv
# DATA wF9/Ms8B6RX+PJr2np3YNCoOuFDZUjBekcZJUwXYK0VjxWCAZDcfPa+BSpaTd0uAmi/yM35qqo5FpfVmqvMQmTZN/7j2QSt/ASuy
# DATA nzyddd7KPoB9YENtVI0cPQOvb7SbN/5dKskopMvOQcld41oJJQikqOYjj67CCwKsgyQBpjyFjCbdFnQfaEjbbEVd2dGw96xoY5UV
# DATA 9gSuH/7RmZB1ImTMrvJW2AC/cqB21ecmNby62IIKHFCilfADibrxv4XO8WiAtPUazEd96axypAPz0IEDP3XALsTRZphgBFwJNOQi
# DATA co4a1NGg8PeSDgVfjAgHTIbhgaGLwx0PBqN+ipcD8V6DwUEJuIXS75Ik7N63aDuAmUsxLajVBMRXz4xS5I1vpdn+rY7/ZLVz5bFz
# DATA hAVEEJ3TWC5a51TTRWs6Tn3Jkb4bT3llRQqcZUTbo/Tlf2UOAk7sP0P+yyLrr0AloAgRCbZfJboXCV354l6IW88GoxdOsiLabzgs
# DATA uYnxBe/iyXT84oyMOHSaHFZTT75QC99OD3v9/llqtYeGQtQ+eO+aSI7bbHQyl0RQdUQlah8EZdlODxpz6CreqvjGZDghqyjtnI7U
# DATA vhkjCDt9uOJiuoEcPB9ZYjKKURMeHhMSQ0I2pWuj7pX+C8MzoOb3RdosFxmOdwfMGgXw4pq0vB5aOgeTcpL9ce1pcQNzOEzRCeFp
# DATA 8VZW2//je4ri1u5lAQCq8Omh8XBKTvxHcQRcAJo6enQLkSPp79sdopsxO6i6UKBMtyrcrkcSVkhTLZ2QEampwDsCqA/wDCLUkhD2
# DATA krxKKF8jMbLvOLig4oBxX1RnkHSk5ynFU1Ml8Ij/1jWd65rCnE5uiCCg1BxRqKDsCX0fcZsaoZTKE0pVINc4R20wVuUiFmDP3zJ+
# DATA Qk3cNNBAljT8hxeeigbnUaMSwo8s3DsyR2bh6MR5py6Wn/4eRCPQkYCc8wsUg78CiRdF3a9RWfILevIlyMS/Q4+bLxVV+hv19Dco
# DATA Ok1ziPTJiYLck1dxpFpwFaeAI1SLmjev/joth1Q0SWMBFqqeCOVicNsgwcqYNywDATbetlpRcyTVY74nQeUmQ5bY/ZTXKchSFar4
# DATA USAzbBy7J6vcV211EAPY6GOD/HiY0b7JaUGxCWw+SKMGf5Wff46QOyG9rWdeMNq7d955p7wBTCdwIVdE9V7nh+0PdByTWQ+mHi05
# DATA 15FVW4nPitF2sCimGxo9R/A88PLA61Dd5pSx6Rzn7MmLJUiMgA85OB3hb6tuRiHQnqlzn/5ywIn37V5Dm4XtENxr8QOtu/OENWYq
# DATA hI6Hk0wcjMBjPQlcy+/asIci/GA6HqFeh2ZU3X5nlFO+iMj1JcE6PE9wTVGfm4nf19dQWBL0aBQaRE3s+EquDZuyR/706xepcI7B
# DATA pUTJI1hW6gvcOqArNrdUxw3UWu6uIo42QMxQ91mDj+1Gco9gIX1C7e3UU/5EvvxOsnecK45bzBK96+A09eaz4/F0oE7d4HnO4bOj
# DATA /BQ6dY8vZZQTi6y3E4AVno3HYeaYI21kHYzKuoD6wOngGaIIt93jhQsibEEmPJXWvS7omu/LFBk/MF7sxH5jrUOwv/oqV3YtpOuT
# DATA uQuqFnVXo/c9xwUpSmfEjdbWdK6aadG6Xbjwmnb5y7douYzO3+w75TsYWgHV6kMKli3sFRB0RsE0Dw3iL9EPi6Gb8kEiqEjFMH+o
# DATA dn0DQ6mtno8fowDIgJf8SB0OLyTaVmJPUJ2DNMSZguaO0jqnjNO91BQHPBbhOPKk02BQM8UDgTEmbce9ATuWiVAL12uOXSJqUFSP
# DATA lb0m0xupDSjRkJkDJQtNJ+Mh+zTiM7UADfTmmLOTrAMvKzWIOrYjgt25z2nutXKtntwQGkMw8AwO0YWCUX7c9+h+vqvJJBboeG0i
# DATA 6QzJrwxjoLFKetsxik/EdDRBKhVUXAMUalW8dsiDGHtcMKFVhE8FKIZuZ1/7rR+Mx8OaRDzkv2nQuzNaBUM4OG2cnm3YKijUIPFu
# DATA Jbp5/KyFzkhKnskn8EeNtpG0SOsAe2OTdj+g1/4+n3IXWmYwdsAFj7i4ELIGdBKIIQvQ8NMizmrqSnuDt/VHvhjoSTPI+4OTBTKA
# DATA lXOW/oRJQoPbbp6dDNOwf7WKCjB5aXP2Ag4DuVLguNHd2y+RBZmTK/x0IuMIfA5gOo3eIAdHq9DwpHXCrgmqDk5V3ZNc8Ur9AHxC
# DATA UEaVv4Gp8O/BCKFu5SNyuVScYpqf9oZDRhu/wd8Ox+PJQe/wC1kf6K+705xm0THaGt21FXfIga+m39hUlGcTjEqVbRtWAocKmE6N
# DATA EgA7hfiaqi0g19rLG2b+D3VB87VA8iJmLlmmLbjGobpalQINtgspAj4pdCUD+Ie/tq5Udl2cuwH6AUS6jina7CfG8gQTDfRZizpI
# DATA 7Ifjef9o2EN00vTZIRCCbEnXsF8QaBfq8AEXyoC9/RZNwP+Q7D3cLRmUWurxtG8MMGzJXMJYag1PemsuPSX2CzMjkGmhmOU9tMfB
# DATA zaDfG6ovX28GfkJ+RWC5+FO4pcM13h+/dpoyXXLNZdDnXfXukY6uMP00468558mMzzlMWeV8YLuIdCQGvnjc/zta939OYFE44k/2
# DATA 9h7vAhQO/NHA8f8CLW8IcyJtND/3EHX05gDj/y/QyepnJpaofPJKIPhgrEsu73KrC9qSL9lG9XXV2n4Z2qF+/uov/G6jnQ5JpaBn
# DATA 8LNmyKrZ2PTD1wNEdshjyqJ3585tFgFeTHtn0UYkrSZZXP5e0NQmFebW3rXNaUBmuxPbpRuZzBRiHXDJ/NJ6zbAt/EQPY3fj4Ue7
# DATA exvrD7u447qPt3f2tLTGVcpu0BmLtFgLO63n3T6QeT+cV9649VnTsps3nE/Uou9wES2lOWe0sqPhkUYXVb/t5Y6F14IwJ2JIPuTR
# DATA cTYl2b97kwGuBMjfdgfX7T678HEwsDq0bt1ezn3ov5Kx99VfJ+uPN+vOyQJgIEYK+nnymWoycC6z2EDsXOZ6icS2BsxI1Z7C2z0M
# DATA YlkTEfXfzl+s0gvrnvDPjOYknBMMJfy1pK5MCYm+7no8gAfo7g4Y2rurlxqA7b/6cJk+Rqm8ibkujntTssgs8GNiN8aYTxLKas4d
# DATA KeJGArWSL41PRkQ2dIwj9oV0v7y+wovS9lZvBQ4cWOB9ZS95dgAttJXSwRgPYTJqxpfDcdewoye5lpEcrdPGEv5gxrc+OpUrXhSZ
# DATA dSoREyArfTLFFBr7qRr7/mrncn0JWpOzDGv1gIYZ1sUrSR4tQLi4ZObGE6jJdOX1ijmpGqCQAGiB3GnZD7/oOJNR3SkjZi2WM/6z
# DATA RUKLG3oqfZqaycu/R9HjL9H78udgm/4Ki1MYOTmMaX8bQNL9Gj+l5yy4/pwf/spAy9GUeFcu9RBtIPCSlinVs2DvaW0zG+6dxQjn
# DATA jtgeC0EPp+j/wajzP5NTQ77JiCNnnfXJP0iwACD284nw7KMH5FzIJ67hAAgvyHVP30Pi+sG0htfi1fE74KtM8UyFTAShbueoicFb
# DATA P0UAIIC51jQiFWvJG06qpk49Uf8F93/a/i17V3e1LqRRbiXnF5j+Em5T5icpWFrJPigXJ8cAPd5Sf5A2ANFiaSDcLfqRXQhs84oL
# DATA sitY1OLXsPhtRCYPYgnGCru+SFwt6nquhwvETDKiWd+E/MXMaVlI5jpOZUEVg6PYGK61/bpj0hoUcybGC6pGZRFU8RGvQOoZKsOW
# DATA hcrO7cBFYDgJeqO6WNGbsh5psH/49EPsWDuomgTGdehY290J5NdwdKT+BosMXxlcrnAtTtk5tVQoM+AKnZvOO2xZn7Y0mthWunhq
# DATA GCWhlXZV0epYeSUEFqqnlVZl2S0HzY9VOsP7UIyspJ4Ne58xrVi3G7UImKnMOEMEV64DCMM2dZK1F1AGz0+D/GCqAe5pNIuuG1Qv
# DATA X8NLLZt2oxkMqXrSFYTgaJoXxzUNMWF6X/dltHqF9dRfKwPgQg7UXaKzbVefqKc7XiWODo6k6XbktcAQxBQCy/fQfonehogmPBg1
# DATA i3zG2X9qKeeNIquHC3OFvk8RV0XKngoOanjhnGuLgnFGdM3jWMIxj9M3JgUweLWSG2xqmnPEApkQjNtVe+Tm89705nBwYPHebypB
# DATA IV0+MOn/MloVIwQQUPvPKO7kHygY1KDSlLrr7T3cVdLTf5FqGxKWvsI7l5TDvtQux+q//1HCQ+IcazvGOflittgREzRO5HtJXNae
# DATA SXXaD/MppANWZXj+W6VTg+xd+2HyxULAqILRbTj4Ud7vmu2yz5ugekGr/VW8wRBbxA0gkvre1FSXN6Qz5mC/rHbkcCPb6aK6S5Ht
# DATA XTVGwF0Te7Mjci5DtJCYKKficELN0N3zUrKbFe1y83+ARoSbtFBT/MDgNLEXr1Fc6h3E82pCHv3vjHcvXJjty32qsOO5BUMNyA5k
# DATA Sa5C3W2ccPIlI7/+i++LhpGPf4Gq3q8hQENfa35VGSLGR/oeeaK57rYcBVAy104qzRdn9hQsot/7hop2olXs3yIYMcdiauYt87ZT
# DATA V/u+RWbWUUfF14jX2XPGLDEro3lfAJlbToMpJM3G3k93uQfuFncsyo9wsDaNjtjqD3KwEqHYU73fWcVoPuRms8BflFBysZd0Fi4V
# DATA aWsCf9CG9jNnr8CNFlgAR4zEt5ePduisHPdLermqHovjwpljjXCmpjR8W263ZSEaC69jVCGK9W4Eq6zLl0T6/bz/GDYofgd8wCtB
# DATA Vn61sVwhFErvL/CcqCdCahkcXVqAK1m1Hel+ykBwnqOqTq3wP5MFzdNJIEQ1IiWEmo6vl2Hdv2TsfBfELjA4WcNSZOSxAftvtBCA
# DATA nzv6WSjJHi12Bb29QbVpRwohYXovsJ7gfuKF1IeBGZfxT8Gmvawtpd17fWcVlOJ5S+Nf9l6iD6YUnGrkrN8ET5QFNxVxoRKuUOC7
# DATA adAuAiW10GvEl801I7sajwUOwNH/vSn7DnRj0UYztbLSo1rDcgUFi+tsrRO1Ov7gZl2drHorkYRZ+g6I663xIVE15oyjHjPwtAP7
# DATA Xn3pxXGdUUpWwtOloMym+143o2hSeluKRqjpAW19vLn1WXdr/dFG95P13U+yMAIjsk0dao9Yc5FybkXD/Fnv8OxSM6kNTN3Z4aQE
# DATA qCO0nEY1XOKhEWqpQ3Xu2JUmZ1GccBBxpTgLRlz5kQ8/9y5194BNMEYBs5JXf2eiUMHQ6BQ3GvUvURSRSnStWffDMTiXIyrzf4nC
# DATA 8Z9Jb4aKxXQ0ksYG6Bgx4/baRabz/zatm4rR+wHvLmQuLwrYio1k1xSinQ5SjW176/i2rMp3mdgOY6YMCFHkWd0jMRHFKF7scdsu
# DATA vsY4yQnYtTfVZw4r8YDO4dG+KdmRMwV7T08X+QhnoTKKGPBibRRKmR77Ju7doCi6BqFyIysXiwcwVT3UXFYF72LtSnC5mc8Ob2Kt
# DATA N6GiZv/m6mqkfods2zZKPc0HEqUN23IYFummbSxg0QVI6+7BHKV3hAxbu/XuvaejSyi2InGm6F1GiVQ5axT5XCEFikaYqhdM7+jA
# DATA VfbRuw6xNovocs1MkoChPURPzKplcRYbyjdO8wOGOTY0fvvBRnf9viLxj9f3Plngy4BtBpbCUPnm7GH4iDtmA4KinNttDPZCeRfi
# DATA O8WdNSgbC9pkmiQCeRcKRXUyBFqKlS6vn+cu+BEbpiEZXUp2nH6o60Dv8LjgScZ6cRuiOvYdGz+QFsdc7kRznacf7Wxv7XU3th50
# DATA H2w/Wt/cAmWj9I0QI3+8vrXx0BbTb6z6A6z3cM11cDnUQ28SKbgLwDUUcVzg/9DJHNoKLXiXNj3o0FWA/Ql8koK9vNZe1jHBnbP9
# DATA dPfJh93HTz58uHlfT4VuCANqQ9CJUKYsC1vbH1F8g5mXfdfohar+EZI9VP2c9p7njQjkt4l8WxGCarBXIxtHeHxE9w0X1FZHeR1p
# DATA E46evMO0paOa577YNo5r5aSnZKEDf75OKJr7d2/d8cl4EnEIrCNFWeiwBtrdMhkwIjtmFf133Ssl+y/1rrS5JSq9CKOjdZvzh2t6
# DATA FmqsHJVWqd7q0ooW3eD4dJT3nQZjAUpSa+Z+UY8fk6zu2FI7mTgIC9C3rkzCYgSos3IFKvVtkonzCDVrVdCyC3epeZsFJPSRxv8t
# DATA Xfh4aQhzLaE+uHbkYGPzuAhksNbK67exeKG+Cc7mEivTflknOYiJXY06++jRhL8y3Er0fSzWikutBKpqTc4pYFT3AON+OcBYQKY9
# DATA MB6Sgll4mSeIhYp4Y66Ttw95NvW7gicZz8OyE0qClfmC6iG/tnYi3ZTIWGuUnVQGOohhN9ViW28+G6d+sO/re8PIekvDiGSaUR6W
# DATA LWh8wrxQIqxYj22ZkCLkYaXu6dxwW/f4yvEZQfTRl24y96/uld2cNBSGpyhKrTuf3q0oR7fxv+LG03aM/IoRcCAd/YPSN3irtH3f
# DATA lRD+KJ/OBkdAU3mTt2sOvZOHIVuwbQ15qGxmV+yrop3WGbqklMpaQpJZf0HnVJW6ZstqHiNOoXYaCXuoduF9XWU7aASjFdHE0OaO
# DATA ep7a2HT1GKR2HKlb2aQgNfQnJkaqM69C3Udy4btxgz/1yBbOhHQal8HGtfRoPhweHoMT0CQ/gTM1mQ6eKwKHP7PSqNiIx4n6y4ma
# DATA XNq33Hd+J4fXbhmgZww5kz4JwSRNRQziYn5XYbmYkuRv1rNWpxJxgMuh+QuBCGdn3HYpv84IYAHDDj0lPUH4dM2Q3KszZzeo+OSK
# DATA MsKiiq4mLpTNXuwmXCYIyGXsWDgu7mV1ALP90r8wLzHWa+0l+h9xaaVWbQwHPXBNodyqhwAaAZ/6AvUnnmemaEL/yFbi2eviMjdV
# DATA 7Erduk9XE7uXtILFhfPFi1Epun8neYh4cJTOY14A1ApkGiU+USST+YEaUfJk52FCmPGUSZZh3QijV83wNC+K5nJaKQrXf5aDADqk
# DATA DKUjJgG8eckjvxSzhj9bAJlcCllYZnbnar0MT6P+RPEWSR/ljtB1odePNqdvPNpa/3T9+6BIBf2YmjqKH4rpnXBZdCOZgwqrKMOS
# DATA Iyrb6jwiBNI1f1/a8Zq/rPa9Dgt1PG+FpY5UpBq4lMamtOWi/eo59Cmq1wvkG7TNLol4HYO7NizPVFqCfB0lsOajrMS136fl9oNO
# DATA yK+92pCRgGu6AW1jfA/bse9AXknEtbE4PGg0Vyd8MLVoSSwUE/zeixnDXCrOfcZ0wAIymXrAC4XCfMA7xDxumCwwDuTIYNTPXxDi
# DATA SBabZz3U06miCRaOx3Mwl2nDyU7mYQ5JAC2JPbQQbocSEjJEgtMXM8gUryKMxA5/O+gfsWIGs5rSG3K+qLzg/aGn30HeWGJVmXfK
# DATA sWJ4mF5NijY0SjmYqsFMnbnNGQqx8rvMB0SLo/f4Tlc6AM9AT5HIH/fcQUlW62+Eji5zUTPZywkFb5wQzoATpouO99EMgDWSvvcW
# DATA WTRoquEWzm87sTzLRYws84YL8J4g7mtikJgO84Y6pNNcgjb180lhfhzMB8M+Y12p6wWqVcBbrwLI9EZtP230OUkCTxNFqFCV6BqO
# DATA OtAblBDazSXjTVDAbctmKyq9ERPv9c+qQJYYrzLneCgd0FYju0A57Axn/dyHrGb5i/xwPusdDBErazONJjYDd3jCBMOdZVpqTtTO
# DATA g5WB9mmy0TLRmJA2HAkUWCKM42WJGYIyS5KpkytpTA2qQJhnxKaFa6oJxXSQdUq1y3g8QFnG81n79uoqq6gpFaT4cNf8ueHmfLyM
# DATA i6500iQXXQmBk7z8Fbl/NHTM/6ufRn3ALYDOLzVYKeVlYu/yf0JFDvih/1oddcwLh9dFpnxKngTCKBMhcXxmeWIDonoUPdmhezgc
# DATA umFOKwl15v0GVEs3cg6uzKK5Zbg+vqOIQLp1EG/czyL7NRJ/J5O2qIMJq9qx3fZi9bBZG6mXmsiybGkevqSBRfJlAX3F8aYY6vb6
# DATA XPpqnHd6QidQcUFJJ1PXZCOJ1rCP+aRxHD4j+5BGRPH6Tu4e/u6mQRTEnMRFk9aLxxLLgSeZvmbWXAVXmjnKIQG+6aJMBvcZE/hl
# DATA vQ6oggg0Lw+DsVNtYpyYDwbV25yP0OH9ZFDAra47/qK9CCrelW2omroA4GXMXa8TFou3rvt3QvmOiGxHUkKJUyc97zObJMp2daGA
# DATA 5EZ3W+LQdslBRHojpwuS1pgrqV3YRR3y8lQpaBVHDNxyQZMifNQ5aTrYoYT7cnvkoJ0t7WgclVEccQ/RmPAUuk3I3F48AKGRZcy4
# DATA L/IzmTHpkoTcpuER4fBmHpcBfWOIBW010FGI/4zensCy/oNjOfjmT6vVMwQI1nxAJVK2C2jNBao1rbqBa22fLCwbJBbk7nRygiGy
# DATA xc8WZQVrJuCK+vJLRIPQrqHabReyNpqwD8dqc+UD4whUl6EtrqcZdoGNgaiuJBOXR0j9TOVs/2iCPrk76Q00iwyMQ8jm7MM6oTJT
# DATA YQdldpGBw1NHkThoE+KW5P4uX3ab7JsFMko97Ed0cuD/KNn3DSZKrvG0E01yLqplnYjSg9wRZqwAP9dT3vJWoJ7IOeDYXOTw4nHW
# DATA FIGQ6gs1p7IkpNSRJS6Ci87yh1277pJqwQBpR2bZ2ayiEaOWiDJF3SuUqepGyrOJPB2GkJXcyjQg/DV9348TgFBsiop/LBZp4Q+7
# DATA FoG6ppoCtJVswdRY+YvsjlLuqrv+B5et6vXqMNKoW0+gVHLDrhxxs8NZE6Q4WN60T9FiJal6T84MRlwxCHoFcjD9f8VX0etY3WKH
# DATA uSK8HrOKDU4rhbSN1JHhXQzglsvoo93NfNzgiyiOOytnzRENyUyrDH2dVbAxsLFS7HwK2BAfOqhj7mfGO6Acjp1q8kdq9HHexPrl
# DATA otVS8nSKvhL9LDGols2NqQUdO/jHFabK/fT1JkvX9cama/E5qxK3y3Dbl1SWRuQLE0TZ1i7grehtmTHfIWgbb8D6TuxoBzEXFdo4
# DATA UD2N1ck/dN5VKm3V1xiLgaVu2uBLLNPr9yYzRtn3wjJLU4kto20ozWvu6GpNcnNOT4k/aoI9SVwcIzuxdBXaYDwxpQzqs5yD882D
# DATA /HU5PqKsO9mbWkbSbri6Dig2S53kRZELcLDdQi1Wmi2CsNJ6rsBjenmutaxezEhDy6vFEKIq0Iq5Ap0RVH1uERXpYtKaiKhYUukW
# DATA 1NQd9s7Gc4zcdoSQkE0uSUsCVlkqlUTvUrCkK8stI98oPlTfb+CfiouI27ajonUv4SaTsmFDS6VSfk2IcTaonZei9dlj2opm9fAW
# DATA JJbQwMP0M5h/ASxotpSz1ptB3ESVptczRe4e6fvUMi6v5MVZZ5jCR72JvD4tSpqQ6Sy7z/Pp4OgM4+OZFLWWUWXxTdcsW8fzNo2p
# DATA uhwVcCvc0j0lIyO9tp2RTCCrUPpb7nzNcGeN5xPtipPI0atT56qOj5GWVGQQdgKqXMamHtTSm73J4CZkR7pJuTtS8jKANmhf3NSI
# DATA oBPAOqOIgeHgoDnN/0SJyLMmmhG79LbmvUOW/Yma8aF6d64zAfXzXp9TWOHUnozVRIxHg8Ma6PrXbhHG4ukxpG4KCrxnPhfqMl93
# DATA AtY47nAT/iH/N23xejsDVYZidWrmisg9m23KsZVx5U7jOVJyTxCrFrhxqAmOf3Qw7p+56Xp0T1GJV1tbvXUnuZHgP2q2yhNEecnV
# DATA oF6BjBV5q1O+UmtweKtK79uSvGsHxcOxOj7r4LoFBq06ooNUJJQitZHVMKGiEPR7aNH7uUkeTW7ZhPLz9aufvvw1obd8icmgX/4O
# DATA I++/AiVi5E7irQHzIN6nqJBqgv2xSsNFKcUIFkxJ7dM8TLaOTmuKMapSCaTOTovkyZPNB01fdKxRehf0ZINMu9j+IQdV3Vm9k1WR
# DATA heU3X3zQte1dHGZdTHndnQo1DHzsS3O9wgYJ4ZEshnk+qd1iRhnX+nJSCEJF+K0HzEP4PVrPy6v5k5f/pP7+u5dfswkYMi0QVl+Y
# DATA 5TsGvfBrk7pSZ+sjc+1rmH2vCTlnsWngf7W4Q1+9+isAkPCTa8LoYvb6kNOVy13GCv2tCV6DYgLgWOhGYBPbo0+Coq+kEKDgDdCS
# DATA p57WHD9rkikN/3TU1fgEFKo22CpSse5lGum4qb66CjNtjqGKNsiSVYDNqkHMXJjrrSFPVEMzh7jZJjnqtEAOqkrh38316bM5bJ/H
# DATA +KYm5Nt2t9sfH3a7mfiyCT6XPf6klpqepeDYMQaPmva+NmoZm5bOaye9FrTLghiN+jUYHY0NLGysQXXLpDh+gK1rP8ZNBpxeiXF9
# DATA aRmNf2slFae7KK/wpdSP5WKn5cpqlQTWMFKnrXfZqKTqyuG22Dihntm6y3LKLFEXev1k98rKcEIWLoa16QjgLpn+CvQlNh+fzGdz
# DATA dZM966ojPpwXg+d599l0PJ/U4h/HO6VLqeH0DnHzpaQFmKk1BdhdJcq1UycDSrpk/eATVtnEEThdVbbBo4W7P+ONFLUwkdjiqXc9
# DATA pqJDraxEDUWrHaq+duN2YAM3BnghsukdgD6knhWKTUyZE18T6waI8TaAh/3UuCz+A6WLWubQ6NHYxXKveaQNmJwmHCCBEJGuzIjG
# DATA TebE+JzpcXOcISRoJMcZt5cIypBQIxXsRXdSYpoNwLeb89zhJ3Srd8fAv2kR+Adf9vmXjXjkBwblTf4mx0H8LbMnhUnvQIjz597P
# DATA gGertdBAkXx4tpiLFFTOqihAU5N/SfIlKxDkX+YgJG3q0eFoNnREEMcdweOXdK0jwj0GFjcu6OKF2kJ0jqQU7LVUSVxwtutQZLt7
# DATA f2djfS/5Mf3YefDpjv57a/uj7YcPtz+tU+pr2wzd7YrmUR8bsK2qEZ2meLWDFlwBFkfTPIIXNfhPnZ883L7/ve7GZ+61wZV2IoHS
# DATA tOfwhtafnyh5TSqmFm1BrWKqJ/mogBiFXnE4GLTZ0xgsoaNZ+1YGAoRa2C46lXa7uPu7Xdi93W5qPbSLwbPR/AQXHP7sDZu7mx/v
# DATA bew8qif29ydPHkvvQnpO/9Sognoy7J0c9HvJjW4rIafXwaymL5eOoEoSjZQra/I6Ye4Y38vP6CoRuVWR+Lx7prjoycaLwUy4CniA
# DATA zjlVZtB97nNoB+5zbskTwzMdUPry7+1Vw1wmzb0j8NaJup0ucDVFeFEJeSagmX4HYEyKmv3Bv/3v9/i/k970RweKBk3Ovrk2VtX/
# DATA 7t65g/+q/3n/3r595527+hk/f+edu3f/IFn9NiZgDk75qsl/pev/nWs358X05sFgdDMfPU8mZ4rDj26vXL9+fSfv9RXtwO2RFggm
# DATA iGg6GDKBWpwimR0rafrZcSxMUZVvqlpWmF/qO53+DeZRoFhA/foz/fRZPkNdCv8EPLbh4ED/BI6i/x4XK+gzBZdyVUSzZbh16SJT
# DATA 05ii2PpPaFP/LVU73jOnr67W1jydD/rUBya+ug+oZFAcY9zrKyZ1OFQDSoxbAGlCjJrBXH3VoFkno+QXiL5WvIcTEKsmJhCNMeir
# DATA F20Ra0MeVChMcCCfDQlZkV7KvqKcnsoMXcDTill/MGoOit5sdlYL/TzdEaSPyJc5ESGEqtrpAAJBSMofjzAxeo8y2Jzo71uJK6Nz
# DATA l3jpm/xvjYaN/I5GTlxrMJrMZ/qlmd6tsTYr+yp2ULLpd6xp56FRxBe96XLxGtxd8dauJKAJmL5AvD0pnqnpV8dBbfl6MspPVRsL
# DATA 5wcaNvWrP36IiLf34ODgcTmigD7UdUIQpR3M+mRge9jtDkaDWbfLPSNF/fgLtRFSBxvJGh5IdWIiWqGvToxCszg8VtKA9vM9JwuI
# DATA gSq5MCpWGwILdtgmnHj7C9boFLyD8JeavOkZ/Xk07T2DzRB1fPXm6Il61rNzgLLreD4TZ0DNt6lb15zGx9NuayAZNGHZ3puBrt16
# DATA p7mq/t8aDHYIsdZQBn60WmvpxTI93slPxjOmdYXW7lCEDi1tL8GKk93dT5LZfAQjg8MAJVIZxDc8auJa4l+4oLSCzamS9QYTTB3C
# DATA K+1+xfsQPTg/a3w0np72pv2833g8HYPTbGKXU75Vf8E7OwMXNHc2deESE8QJpC7cDi1l+BIHFER3e/7ksTNAMKg6AyMKO7SrGTzR
# DATA NwCOoXDC0RCWWswL+BlPMKhaBEffZHe8GzfkPDq5We1iuHuBy+6n63PVw+ngR4xFAcrmD3N1sZ4iTbOf20tfbwYQr76/OBqxShEz
# DATA +aOaf6DZZR0+RroI00JrIu5a+DZrctksPo77ED88mjX2OMGGO1EvGqenpxD7c9IwrVKGG9tiOLOO24biIbmi0LCtphCXXLstMJLg
# DATA pH68sceW9bVsCU9vtVHCHbYjdg/MD1hwcevABLbhP4Zstw35dkCHQnsYXp/FvqZrOjIEbR+9s8hAqtEBGMzFMU/evqWNk8JGWWai
# DATA hGwgXFGWvJ/43y6yHPrEC0Q43RtFWsbqUjt9lpc4KjJbFnZW3ZOYG/ylDIbGD5IkiKilr8pi7B4nWaO3v7yagcbdufXdevL26i34
# DATA z234z50LwrDlDftecivetDTrKRqiP8hKVz/Ahli0MLiZk6PeYJj3W8gxEu0AbgeRyeDNyELUovbKerJHmzdmvayYvN/7rKhPRjnq
# DATA knli7oEJGZxnTlTRw+Tx9u4e7Ar0mPWjWqFz6nZ3MqEwOWuYEwoUfFNPaohXcaQ2+ixz/EqK+RAOcX/W1DcWRL/0qq5DAXj2I9V6
# DATA cz47jKnFSisbFGMgrL0ZVdZkNI1a+gNgvW+trrZWV72gGaqrOfsRWKXioYemOS6ra6Vv2tEO8/niL3qFLlHzSzdtnzPbX+6q6vQP
# DATA hI159DyfKjm0AB/44k/mvT7IdONZD5XHbQDk6Q1GZIMyrvFw83NYPAET4LWTvCm0OCoAXfguM1WzOh8OMV1RbZrurzd+0Gv8aLXx
# DATA 3W6jc367fvvuhfrGi5svlU9J5O2Pc2LWR4MZSu99m/kpoXnwNuY0Vx9iwNyKDr6ZF92T3gQFFLoTgYCyfn9v8/sbaABRNy91dwIH
# DATA svTB5u76hw83HqAcNjhR90l8/HDz0eYePc1fTMCuCE83Pnu8uUNPx6PuMeXItVWYrLV27tiVyaRTs71bOCOjL0bj05HWCyS6JjJ3
# DATA QU/r0A54yIMO2DYJ3LiLBQjpcDWreyXgs+5s2js6GhzqMnJZV5P32tQE/PHd1dV31r773Vtv33nnzup3v7umby1YCnsQKbRodJsj
# DATA 9NxOuBdq787hBluYRQQf+WdnKJtFRtaF3Tvr6mI0iHQ0pudp1pxPJkoWtih8uj5zQ9na7u5s7Crqq9bywfrn8M+nGxvfg38fbW/t
# DATA fQJ/fL6xviMvK2ULVajWxlOIM8DmE9st8h/rTeHQIYxDJ+gRcAFsSJrxzehtP++Zegz4AnyWHOSHYwAAMQXlMeDUOrTj9mEm9/WW
# DATA 7HTkbrWPsUNmd1tjh9/49lb3k+2HD6D+syLRZ+Ae2iOf03EFvtZnDbm5wQHafX5q6YglUORdYWgUfo6rLdF7fpBPx4qB9kZFAqHe
# DATA eGAZvkeSimay8eK4Ny8w+OPwkBJGnKjfCTWQ8AFvOhdc2Mzvt/1GzYFTs7kWpGagecY9ZSmMJh8X8eBAXBhTqCL2gJpt0Dlzkbl5
# DATA i1yTe8TzPfSXbEfPLU06VGr3zT0LVpUczWdzXKoRWAuLBB2wrV5JXq9jW9VaA6HbFXvoSQEea5TGUwk0yY/U4t5T8vJMXeupiye9
# DATA s0S1OiJe0BsizkpSTEDg17Sj9wzdklccVnxu2VaLveb1Fm/xGhjavg4XWCtn0HmgVyllIrQ0iB9ry84tRewaa7cat9f2bt1uvf1d
# DATA 9X8/CGBrUu7pQ1jNDyH0WbXHJNx5t6sJR8tMLHjPIAvbBPo46g13ga8j/BiIq5gbHhz8asjvsywA1kuFSRB88c1IFClkLNw0xrlI
# DATA +9zv9mZpIKbt67frBNvuz534VmR3HiBMkW2Bn6Uyf+RcENM2hFnUuFSWNNSaPh9CVDPO2viH5LtQHPf641OIei7EMGw1lyHfE9Ds
# DATA HI6HLXEWWORCrSuDgJH2WbhZ6O+U1IXpJus6bh5iiWu21+R/gT+fqIUDvVNNDEVr+uwAH+snWFIO1SteFLaoi5Si+6ZZH89nkOnL
# DATA vS9ohTeX3te1kP8njdIRk6H2SLRwtUbb9M2qIb30ODZbs501twXdU/c00DUkc3MGQB/fRdlG3fapBPy6fWuZPj/WfTX6WEdUlWIq
# DATA B6WpP1FUneacnNslnXyUaIhwigJTQbBU8Z5tjZNwC0vNrswoKaR+B6KpXKttZVnhENdV7zXxyJqIkCvUqRp5U/2531jr+Puk8tqw
# DATA drd+9w7cG1Rz2TILI7EDSI2r9X29pDgGMxHsCNIZcyK60GuaJzBcnhSrwH2HAc/zg/D6VjeczfhaYv5WvomBbWbUz/s8mu8k983S
# DATA JEooUptlhipK7cGY5M/VGE6Pc6r/BDU3yIF7gDsHzlogwfCFHO+PRIkG+bCPUqZzZbMHJyQrLuVAaqpHa/llPcbAyjhXxxBFRr2n
# DATA Xjkkid/oeSErgt5m4H8LUo1+ixD8/n0bJx8vrQZPPsq+1zH33DXJoUy9skhgtrN1q8kZPBshOzov1MzSTnBVG4WTnb4gfxhECTSH
# DATA J8rEERD4Qm4o4Hi2h9GPOki0dLdsQJomP11otNabDJyrtyaT6rnW6tZQ+wTBshB5g2bmmwdnDb13ME7HoQkgkpkAwt5RDoYxayaQ
# DATA 4EXW9CmDM4yV1MlWamFeaChqWdQe7BKPoXGY+CzAZVJHS8deFahnRnkR7Dto2dnvUGaXOs6l5dHjo6MiF2ry1XqyRl4QbqUa02/h
# DATA XH1ANba15pB+IkjYH6JwZ95Q9S5jQxk3DmSFrwiodz/FX27ebucFbm78IgyOgYJWhYNIU5BZZjmqitPPzgca+Vhd5tAQjSt0j7SB
# DATA +mEvQcDQRN27B+N+6sWWgrs5Ix7vc286YZh1qHLKCKbRNxOV9/vBnIwlOYti1DSGtxYInQh9MJnEvaDefARerrVYP7J7NBf67gI/
# DATA nBUFmQJLICwALonb5wMlFH/hs0JnQqCbopr3Y7WUqVO0O6UeNq2R5fyi3mtB9+KVbmAVfAcFpXcOxinWaWB4h4Pqz/5NDWpZQ3Kc
# DATA 8+Ba+rTyxm1RHy4cioFFNFAiY0VaXTIGbJJ/6Xw2mc/KMpyX2ZPJG8Z0GbUBsAYHYEtW9RyMwZsGauNB2rLtSOOKro2Hz7Xhz5Rl
# DATA jBhCJi8Y4hKd/zUYXT3xAWQGR+J7OSh0gR6d1cRbxQug/mwZlaoal7rBJ2AnOIOLjDMBOpqyaB4eqw7VBJEVXePt1AZfCRo/Peka
# DATA bwcp+YpiDkcC+7twtyFs6/tPdve66483u3vb39vYAuK6A4jxh7AuYJEg83BiUnRrFXHbqerR+s4PPlzf6j7Z3diBZL2owWOdaa+v
# DATA hCdVg3HpEYmEjRgfr+7x+u7up9s7D2R1+hPok5gc41TAPw3LAAnN8Azsy00sao4Fqyf0n/JO1zKtXbBVHvkryASAh9Cliogv4NW/
# DATA wIByqwCLMq4BixIN+gTgaSx73k8HnqQhLyOwDa38025r13P6oosVWsGH6s8Wq4Hpcypvb1R4XqAeMaLUbgMYqysm6Hu32MTYP2S9
# DATA mGHUorDVyVJZsLCwb0VWzaawjYqo3knvDAy1danada0vkcnhh1bfqd2w9Z1M3S3gWuZbfSlsyF1dkvHEg7ruk5D9Q7wQU5mUvzSU
# DATA or606EKmymxp3isoAU4lQfmRpb8/ODrKEbqPbgT3sNGxmjPgJUri9bgx+uszsz1PuSt4LHjuUz356qH+U8ZZtaLDvciCYFR3GG5M
# DATA qvYdryfgwFHqRo7V4aayXfYOuC9QQDhE3sOsbckip3O3h1r3qG0oTKJpWtOLUgYtwdotW6YTkVLvYdLwD/UEN+ojzJHp79wLrdQD
# DATA u9IRCwqt5NwKGRcgHfb6Z+qhusFisPF8/7pekOuUU22u4UaguNbtUkacQyWe0KcLPgNFnWLbs4Kbp+5nF6nsIipv0CuQyQZl4FFV
# DATA tIzh38/OC8cF61pEwx5Pc9WDZ8czYzeXHFHd10l4biY7aPlI7DK48UX96VlXCT1+cEf6QK2eem4iRMkwT2QwPDou5oOJ/TlThBXG
# DATA TE6d6X3pWozG/NmxOiTQtQ9wpyfqA2BzaF84A4W13637sEGH5eOF4ELRGZY+QDHP2mFQYXdQKcoLrh/QNOIvm4EKIVN43eVFDYkB
# DATA 2EAplRmTic49bcaOkMVyum7RS6tprXWpjSCTRi91pe5WngRVIjzQYbUUOaiGaZm7N+OtfSdZt75JYF9R8u9wrNgt65gSA9JDHujo
# DATA SAwANqPDASDPIzR/cqAE1P7wjO6AzWhDTqz+609xfJr1tVdzL35dxbzKj/J9Hi9psyEOfgD7e5rD+ZuYcz4b2/mIAj3AVjdWkLSj
# DATA eUI4Jkplu3zXddX2zFRWHnOZW8y69W1fsSHFVsywkexofu1ApsX2XgmT1APgM96JskuWhSPsUXDvCINjZSizOGqqlBvufrJ+6+27
# DATA u08e7aJfC2XT4zCIZnHcUy9rEw+t+Dh/0R88g+OJap4EmceEUrGq309HKZmDUAJGfby4uT0bjg9q6Q0m/Vnm8lCiyH3mYjxN13kL
# DATA Xe8Aq5OcURYyz6mYdmtzytBDKGC5jr8WCxldb4o6azJ/3UvEdKNeqcCm5+oxWN9Z9GI+pSQ/OqbjPh6qNApLcCVEgjDIGuUhcKhN
# DATA fViAe5HiguxEvylpxb1KLdUSaQ6WbQCvLg24umigA/Sc49Dz9pq6occaQSkthAqQvl9ad2grE6/LuqPEkwaB/MUizmM9OUMzQXl0
# DATA e/CBvgk1+CZU9bWON4+GmsNOW0MtuXsHhEdvr64K+UGHjdvJbiVr/+9P/pe3wQ+Q7pvGphi505nsSByhuzBSdlEA6yXvIiLKFd2H
# DATA /2h3e+sBQqqXXlWI4FztxmGeGiKDeVxIqkT5EvQ25KXXFGYuQQCweSUNA1qvqqLN4VCq2aw8KHftv4fYVT8bz7cf//nOrTtrXvzn
# DATA 2trandv/Fv/5+43/3D4dJeOREqZniO7Vz5Nn8960n6C94l7yRZ5PMMoJDpjiIQj2gH4pZ9YH6rk6kFA8GgmKNzzOZCdCOPkJAUaY
# DATA uEx1FEdj/WMw4TyXrx8ZejzMX9gf89lgaH7NeibW0yZ9MnGk+ckESMXKyh64GCY6syjoiQkHEWcrXdnZ3t7TmnoCADblGgipaFBT
# DATA spUHGx+tP3m4193+dGtjp8tfpjfHk5n9KF15srXp1VggUerzv2UNNDUkWrZyf3trb2f7YffxzjagSrq1zY9Ob8qkks2+XyMs0XQM
# DATA Pd7d3Nu4ai0FCez3H25ubO1duSvDAYUEPlr/rAsVdD/8fG9jF5wibaCMeQnPlQiNU9jd2/gM5zdN95+MBrPOygMhzVmlP2591mbh
# DATA mq4gGG57lM9Ox9MvQD5oskdQH7JcTPU8r1AuqfaJkmUGaMDmciv7nNKzswI8s60ujJCNcmXjRX64C26HbXMm+TwmVRvnJvZK0W4N
# DATA T7xCLpXYTeBUbSXzrOxvErZzZ+XTHvC6D88iHVNzoZd046PNz2B29u1MbMFMYKxj5ynkhx5Cwhn9SDHTA1jRpyMpFBP2RJ8m0ZSA
# DATA E1S0U730648fQ0teQ/dxZYvUbhDu0lG6f26/vHD7Qvsh2bv/ON4RjsflYmS2sB2yRr4bYUY4jCpz4HPJOSKWSQ5lDw5BA2rGVRz2
# DATA JuDD2iWZmx5WpBym1vG/MiGdvqXwDnSiW4yrqaGRzcGk65TErHoDk9FvxQ0pgZv14MUwR0Ch1QTTAOCLQdHFDXPYK2bu4zmm7cUb
# DATA lH9bk+CV6wkXO+SQ383HUI+av1E+k65GqWN+BaGQ2spMnk61tGDMVJWYAHpCfdUDpXekp+udDIboCjyY3MUoxrSVktnforgOJqls
# DATA 80gdBLLLD6Bv50jjL5Lz85UE08yzbAm/8RIEUiOoqY7HYy13KpFyPAUfqsbaqrqHgBX3DPfbZHZPfTU4PJnQp7m6DjV09NcP5+rx
# DATA RN14uMjzu9WFLi50j+A3dWgwOMK7//Xh+Dq3qJ6e0zxcJAXsi+QcR39h3/en44ms74hih0vGqN9Wj1LVpv4PiIpeOEoTjFNbm86H
# DATA uTbGCYMSHKJ0dDSj2BcKP8YPCIQvhwe4Hvp0uttY19SkpcTAP0wsUVZtkboViQ/93bxDQA9aL9cbkfcqJq1OVN1UnQYF6o0KuihC
# DATA vMhR2s/REyLcVk8JezrWcTyCtENTUO7glJnbnR5O4xD/e4T/TZlQifaz8IuKspxh7FBdFk8Ho/74tAYhsPy38RZcR3rUN6NWvSRv
# DATA 5MPhGBz40VtQjep+PlWiIRIMkCMhnjxhcpkcTtV1Oudk5TQvr738WDS6hJST9TX2wNX2gaAqatq2xsn4FPz2SJYegFka2TJodBWf
# DATA ILuz5uyFIn4DwKQDqLKmJdRKwuhN0Uv1j58WN+z5Vz+enoNeBidBXWAVvwC9TvORkio3H25ubZQm34xNTYGT7U16ijuD8SMXzhmr
# DATA PcQOijlNikiaJxN1mccjm1DmGp4otLGALV1jRBAtQTvqrKCDkehsWU0J/Fq26WsuAhok0UjIF09QfDNYRQeJCsLrLkt495KjYe9Z
# DATA oVnzPUXwnopAeKpXLXAOd465z02IT8wOJ0kfrxT/3jZGFFTWlYWHmAgKBgPS2VuwWClsjfRdjM+8SOPHJ7pQslE1S1drkecI/lx7
# DATA +4T6oImNhOVlEYWdkQDazrhaoUN3lXeVlDZ28qM5hZcnXF6HRvTreHsbT3voQ6Vvcs2TL+D2NAHleBubIm8pjEpVIlE7beJebMTg
# DATA iT3UvaO+RduDuj20PWiNxkyim3lr3J5MB2kmnBImkNeWsdDECCszPHNO4LggX3jOYWi+80w5qhjnKbUldC5OxHaktOxdQJioIcpI
# DATA d1GeaJSrUWR/d7V+br+5SINUzjo3w1RU7ciB8l7yFtf8lrodqwP01KRwx45y9kHZRe57+woX1Hpyo2qIwHMUXZC91p4dg9HMCUu1
# DATA ReDX3bffvv121Q7WnhR0vRKOk6rn4NeF2orm6fFAcYJUPXOjoNWD0kTLNBmBT59+Tvs+eM3BH14RdPuLfA2EuJapf7pzNYZriFKl
# DATA rpi5+rWgPEZd/mGyOl69datqfp6MwN07efLRp4lYR12vDC+hhnQKT6Hqzmc9BlvRhagbPv+Cp83d7ubuzsbHNf2V7iuORj4sGbD/
# DATA XTjG1xgnB4HZgaCNEK6elMbUnwTyNXEGDf0y9oi1W16m07I6ajr8zLV8u9E06ptC3X3zmjjEKM+mtQ9aijRkH+yvNr7bOV+rv33B
# DATA B7rOQ8oqqTxMCncL8wvMRyd80Sd7cREj1kx66Ch60anEiajG+mXonpdoAnimOoIEMw7cbj7RGcFiCpW09GvIFrHEV2izt0sRBxay
# DATA 1YrU3laMWLYtDp3EvcAcYxkgfaeDYecqT+o3MILSUcS9FLydwZvzDa25TCbAylWTQxfu6XXid1fkY0ZdC3eBk/Hz3GFgV+UmDInb
# DATA siSiQgmjBQH2P8AQWniUhdZRcBCgd/DrlnY2RyY7ifFW/GpiWKp1dqBalmGxqJ7kaaLPQvbx3w+3NAONcxCznuoC1tVrWsUH/ltj
# DATA qP47ZGrvA0+7BKuNT9IiVius6IrxIfiOE1X61Fen36dmnnpabH7qqLAf41KwJaIGDLPXOFpvfNRs3ey8lWklds1yUsVb6/ZX9kHm
# DATA s1Z/VbCXC+conJxK1uvvJE0dsLH9tY6HawT0iQQL+9G1NtMWuOATBTnpTQiziaq51dHRvXXwYsIvvNO//GgO8uEY3OdnY9WR8ewY
# DATA 3e9RSyNd/hXNjVktmNZaiEN17zeBABHy6zCOG7X9CGPriJnRCRglswNzZ2qj/NPZGHnh6Cw1rEj9NxOoi2gmkgd3IfPFYTAv4lG4
# DATA aYsXcHeP03J4pg4++sYYrxm3Mw6zs+LCIY0vkE4WSVdh9SVTtVD6cGO50aQnr/PmXKDpPTglrZVL98ibY7CwqZm7uCxRYqOCsafB
# DATA /bzOToxwYNXtniWZLBN392zlkgtpN+NSCZz0dvfErcgsswQ2zHuj+aQ7wYyzhCipHSZd9YZ6Z/K4yxxZFERJ2qreQTEeztX0EjBB
# DATA s8nGJ1IwzYoKpn2kGRL3CL9qwTTPji8E0odJOY7QHjem4Atd5JS3iyWGIiMtUacigAix5Nq2tubQY948z5Cbc2s8+wg8PiIu3QFs
# DATA BwMSIb9/uPW9GrRjeP0CAh1MAQtZahZMPy8kPAfKWCZA0s4Mng5Q0k3tYsoeml6xsAGmz+DEOl034oaOVaqFrWF0g+wShTs4lZi5
# DATA +f7eZ1kWb9avwpGhHmzuuHMar4TisL2KaoE05tQE06UfIJWCka3Jpyxcue4XWXbpdUXOKxcntsJ8XGFqvbOK4Kp0VinM3euQc2CD
# DATA Ax7hA/F0LdgAJ2PZ3nr4uZ+Oxf7e+hCSpzj0qeLc+MCmVVlcpgcxxTIfXvgGTy1yFvjPaFzLquXv0hUXRyGJ7vxld0cEu2y5HeER
# DATA O4GObCTvGoWCOzi6HFoORbOlm78vd6KBx/V6wAuFV4s++rSq2/LsqPGuBbzkzXV4PBj2p7xpeP9VchbLkiUHCcUx7gJHiOpmLI6f
# DATA 3jsFHp8ptY8+t4p/O8g9wDswCTrwjeCtBCHmRjIAojPOVGVhHM6s7qmJVBeDM2dZi8i6msFojoo9a7pZF4NJxC/kLNJXfNU+GoOM
# DATA rC/mBTPvSJvT3IR14m9nsXUJXzxQgoyPLItaCgZxKrECENbIZQwAhvtbE4CTx8HtFlpAa7ENBw6F8Q3HZ8ohpuh+eJPwdnIdvrJ2
# DATA 9/a7dyw8AHwWiPs+LYPOTXqDaYF5rYsYvK7AlGeQnrrGZBlhEF24LRmuh6pYYicKDA4yKVO6eoxP9bWvBLIEED8OAFYAsWQwLXM3
# DATA IzH5fY0PIOdDF4feBa+ZNv7pHHEJ10NZ2BGyZ5ldIUbhO0ypR7wp0NmARP8a/D3tQuotu1/ROG+eVzVLgv5QDUPtRPbUKpJGA7+m
# DATA zJcM3XBK6QDAlOdsPzzUohNNKxkHu9LiWGTOJHubfEWIl44JQqRgxxZ3sH+oRIKfwWZNHfcvraLAWnQSzk5mUI1mvcPjLuNQihGh
# DATA ehbW/Crzu0PVce2VMxzuHW4XPfuyuAkm3Sc0s86+RTVbrd+9dZH63a7edjxs/Y236G9gwUm5cohxslTtTfIqSNUf3CrtCRSJIDoL
# DATA CmOknepaszhOQ2nO6OwcEkc1OFSNRbUno4GJVwmCjPVScQd0gFC/JXVgBJZfGgNdpisRpSCJO+jMqSjpt/BZDXzvFasqZKSW7gTp
# DATA pJbvoO5QDfg8Vo/H5DbC/sDP/dYtxHPaT71YgYNecfx0xI5CSSOfPx0hWpBDS2EjUjWgokNMVZBPALI0P0xSs1lNGRgXlQDNQBbJ
# DATA ZEljiU4sBAnDraZt6tt/u6Wx/pwNgUglaJGACABWHvLntmr1imgZFYL/6kKgyCgGL9ixdzIfHc7mFDZ8eNybFu303h/++L33a1nq
# DATA 1QYmllleTMAPEltV1UMdXiloJUfwaXRRd26q4J9Vw2IMm4RDYTuJf+q5G523Uk4nE70clvwPP3CW7TuMr/jvUItBGDPw+390fi9b
# DATA P3R4PAWZqwd5omBA70GaC1Rq6Gem4gyfM5giPyv8m2bpNvG2Ch90S+Iut9P0MVKyi4QdrhmKpS4QwwJIFvriqgdwbA7JG9LDIbP5
# DATA cPV7zn6r/my83Vxba656T241dSDghYTS4hkBIZ20EvRgf7UD1esuixdrHYa3VvQijRKh0ymIxVPEb/SjEtCdbjNFrlPTRHh+dNrV
# DATA AQmIJ2LSYpvpoacWyIc704IhcHsZkhzdOCOQ6eG9l8iS6uZ365JUgiZSx3Em+gjty2pbfhumu/y5hq7V0wrn79CkC/andJl+gYxI
# DATA CYww6rQBvznQXM8u/NsAlQCwOZpHRYZmpUXRGxfLakBHDbatFtTMA/eWRzjq5y+SdjDHtB2OB+jGCEXek4vScnEEcTqxGG49Ghnp
# DATA vuDTt8Bo66yp2JSmCG5O/HTfqdHH6KPybe5i3IpgBq6veU6NWbzCNbPk5VIDrDZx6GpvcY8ne+CFJPU5MHa6mTjbNSyX+CjAxSCP
# DATA Ql27GWzGAAAOeBpLMdvohzx1u0X9UM8xhM5krNYHEVZJ73dcmEDrgQdc32WkaNybDMg7rvXN3RJmimF8oe47tvLYLcCQHad01KwT
# DATA lAovED48q1qwj+cUGmGkLtM4wJIiZxZo9KbiMPovDgALSP6EGPws2hAg6/KNyNwi/BhCDfHDi2KuTngM/XmJXu+v3JXeCOCO1FV8
# DATA QIB6qNXQHUrZyPQYfTB0bhKZW1o7ktDVzCkeQDrLGxL5zyDSqOYn7GXyvnUycVQ7k4ziLzx/Ev218GGB1bMVLjI5iywjMM+JMwZH
# DATA hymXx0FGq1FTlKNJF9JQ6qaXqNuPFASVbqCgX7CF9UpZNDzycIgOomwMsSRF2CwJ0UySaCvxUgBemmKr8ghBu/dsh8YEC5SuROus
# DATA xSpNK48/co8SCdbd7qaPjFjBZ1kcIuwmnfhL0p3f27yVbgG5xCZ5G/IJ0lAUh0ow0RqplbCX8alzKRNGnN8DozaTDfAsGY297eXp
# DATA YclsXWiuIzyxdUzkyfg54D0YFTmBzIgH4OjpawdkbHMdvIe0hmBCoG1tVxMsmA32APoKjDfLHA2VizBt+2pUWYNZiY+BSVY7RgM3
# DATA 9L7Gi4XcMFSEYRO1A3UT8Xuns3GqG3bdITlmdEgxAF0TZ6YdcYXVRetJPsLMVRkbFPAHKWfdHgc0h9ZFi2TejNcWuXNmWaXAh0ts
# DATA srqwFz27+IhtbUasBRv47qbO39gfCBzKNFQ4hsvEocXeZnKj3MV2MhLmgPHD4s4lDt/jTCWYaHvvcEKnAmHbA49aQ/11t9qJG0+9
# DATA nItGDPTLWzx/hHb5bLB2li0FBuYtHUWCx9ZOU1ksX7lm2jEB/Lz8pXHBECJrw99dZnEcghUuje8M52uaXRQ92qBd2/9aWuJHWOKx
# DATA ky5UyByll/DqWVhbuKXYbY93Vtz7J9yzesDtYBKW2ZD+utYClzn2iYp5zJU59l1xC3suhpE9TLN9c/FWNiYoGq/GlCt8tjjsjUpZ
# DATA ouaZdcEKl+CnKzp8zU8bJ7hOcFPghoImHQOlsZbDvYeNktPxZIBsDuA6mqB/RAyrGv7U8HbNvkx5BP4divEEtXJd0lU57qA7zYe9
# DATA s4bjXdsA79omQLqm5EPVdFENpfNswp0wvt6LXKPAh1R7wpZ7ZjGUgw/rwH/WBhObgxPiW9NmitKA+oEG1AlJAoNJ4MoVU3+W+XDZ
# DATA 2vAKovsBvmas9bqDrh8T+BM1UVRCJAhtUgRutmhacBXUaNkGfcTLcj6YXDQhEHUlTLPskHQsXk/urH73rhyyEdyOUgPB8nRkYFce
# DATA jwuGXilA2aIaShpH1dArbr8koQ1hJ/wJU1Ttrgc/oZ0bgcRPK0KHax+0MHr4x4zDkAXwDjbkSq36RRIyAFW9DT2+c+c2xxwnbHhI
# DATA rk8PG4c9VYUarldbQxW/7lBuMGwr2vy8Nx30cDVqC+Oe1TbhrvK8XCRuf6p41lF6OGOqg0l52E+C0nVWjkStVNh9zGnatXsJTpG+
# DATA TvN21y/9m7hDPiCaLWWYBqBN2flaHQ2sOnW236SdsMjmuEMK0wlK35XHyelhu+0th5PkSDbrHkJ/Ehyj1CDqaYfnS3Jn7IhTURj5
# DATA XDQB50AxxX2qBI9QKLlW9DTCYMF57KQ3BT4KHv1EP5DbI18we6wFO8vXUhXHapIPCcXhIDcQu+klrhdHSlyAJok3VhlcqT9qG+pg
# DATA 3tEgIF/A4HxfGypHvBChq4QbF84q9wTeZyLXJXxWcp10RRTAwEp84aTMoH2cDyeOwd9xGbL2H917Ll+m7KjRe9fSGEWmezr6BqDp
# DATA gBhA4WCXXa8Gd1OdQesGDS5awSXg35zastjB4aUqmeYl78HU2SXWONqm8AZzpNFSIW9l5d97iH5SSB2ODw2OAyPrHR2OZkNygFAv
# DATA u+yyq9uHZ2no2maKmuwvofOuKcMevPd3Ntb3tMPuzoNPdxY584IV5a62orhBI57zrW3/9+1567pBX9YFF6YMMJv1zEl/TVyn5hGu
# DATA oPRPpucwX92Nz2zxM3C0i0NUAOoF2CmdaYvr+LoUvqJDVQrX00o/jVqyrxDnWg72w9FY+uCIMPSihS0NICDOEBnvilLXUlGsx5UR
# DATA zjfgQyl3qauGCR+iKVMUn4LVajHzW5uy0Nk7XXv1Kt5q2le6yk3tyma9lQrzh9SzCeWrsS6uBK/86+tlXAkvoZFnq+rWWDpmhlr4
# DATA UMy4Z0NbvhgoYht6ozoQSd169eUdbv3+GmfhpJWdJ9/X7V7Cmpz9YGjj0OpghgA7lfrWyaK+Dvhx3SbgWN5+7G/Wvu9kISH2fc+P
# DATA at2IdZ+P8adFm6d6A1XskaqJrNwLrzmJ5RNZPpmRXpSxfn9Xlsy3G35a2PCmkFIvjcV2NfLMPUH1UlkU7KiWEsru4WyIlHlQaHC6
# DATA hhLoULm4GH9XCGcCEDFNr3JQpd4LnMeboNv8Ij8rapJDxjhGaRBuZJg91fyooe5VkMjGbdwGlIEP2yJdXd3rUDT/jM1PMT1BNdpK
# DATA JK0Mg8yX5PSQ2ZKaiB6tb/Q1/NXc2Nre2NqrJ+bX3sajx3ufmwcbn23u7lUlaiknlXQAPMMsLaAi9xRRbnxrCLrOQNHrREUuBWVQ
# DATA RsAB1FHYkoXXDWoI6eiJAdiTzw8CICuBZlsB3vF7gLhSTYLEH6Bq4D3EASCqtEVQ8QBcA8Vq75WUrhdgDpGMTKvqJ67EWinZps2n
# DATA 6aXaNB7bzwfjedGNBJBEr1sSZwLVu/FSZnJQtciRNc72QOgK2XiZyUoYv/hLx7LsvFoRyEoW1C1gg+7rdoLG6VhvPCu1O2XawSv2
# DATA ofX0ggw6IjwBT8JyHyXaL4u+cUYNqrhAmvUc0ehMt12kYmcIr4l0CmQcbTCBLqCeRAO3gA53AjsJVuOiQJRjLC5xGgRSyhgD+c4p
# DATA Yh1r9RHJZHSjBRsL+6c9VynbijWCBvhDPo6Dsz99rYhfWxx2yanCx0uIzD1ujG4XnSS67okNZMhzNve2jBnS+o20Egk05h7Nltsr
# DATA 9dru3pbYthdxwDMUsJxj6E4Nm6Kd89eJ6IP9w9iWJ4bQ5cJz5vksZNGmvUKd4MyGRUpWxjkCSF/785MJWzYzfz1J7WoUrFeRh8KS
# DATA 5A7zOmIh4WTLoIUIyEUgRnk7XIhQgf7FVU0YSwci8DYx+jIGxcYHrDK54NISZ7U1XUCUyC76txI5aXrDMAqy3LClANu+CUINfx/p
# DATA ZvkAKy8EixY8QteX3XEln0ocOSeHGaYru1IiM3zvJcWiOAcnkxeKpjRo3Hc8fiXxIoyL1kmlTK36DaJ9qNsCl/MGO6LTd8A107oI
# DATA dzA/UFGIMWeDmWjEYNx1Krrd4EYriyChbEzIeS9McLa68OOGJqvxRGG2KhS+q2pTt3W/I5DSLF54MEIzR/BBVQOByq5s2pxYT53k
# DATA jMrGMp1hTjIdXNM2CxoqalA6onzTKCKVRUs6yG8gwLfK03KlOyyyeekkIv2SO1Gmb6WbkIydxi+FwOeKTAHoEkf7WLEvHJLfF+8Y
# DATA SCASJ9zY64lJ100RvEs0hoFmzoHkc+rG8IRriIXIL9TtgxM9QN9VqkoXKdEWK9LeiDItosrS27vpXBhK7glhvEb2ml6B7twxhB1G
# DATA 7x2VxjKgpIUtIRtbNRVaO0B8y+h2+GdMLVe9Yz3Ka2GQKq+lcVBq3/QHCSaOBi8gQEn1uEGLKpCLno8H/QLNUzfRZD1VnL9Q5HY6
# DATA LmxKhWnRLFUmfAsXfN3spdUPV+4bzIcweDo202WNno6R04MhgorKgO2lOZBR5OKGwMhOIuEh7lO7TzggIJ8aRJBabAMzA9T6qSNd
# DATA 3NqOIDjd3hbNoUOlmmVCwXkw4LvBOXKVaeYziwntwjMvOEBxInkprZBPQk2mdUHPKtExjHLDZ3hCw4HBUg6lYsVqJaFrLUN7tXvs
# DATA lfPRycqqDb5ilqCghEMvh5/2lASu13Y9HpRWAQIZLW89a1/vThvdcig1extNpEwIdr67w1FZF9nmwYwuywLe3GavTGVPR9xfrTcy
# DATA 2MXwk2VzXRovFO1IuWY0W8JCUUJ+6Kb2pumOp70gId8LcKjYpiifll38vL0js1QFTMVUsUQGZE56/K8v/yt6s8G2/IZy/y7M/7u2
# DATA euvu6tte/t/VW+/c+bf8v9/G//ykvPp3Mbtcft5DUDgU0Wy9kDRdfW9+zk6Gl8zbW08ez6f5Y8DbKUnjmx8qaaKIpu49M48haboi
# DATA BffX99Yfbn/cfby+94mWNKzK3pquU3M2ukry6A3Hz8jXElzqdB062ewtzjQrE84+Wt/a/Ghjd89mpAWHXnwFpuaH6/T0Lj3C2Eed
# DATA o/bunTCfLaRkEbWjeXpz62PzjXrvvtAf3r0T6Zwp9WDjMU7Duyu7e6pH3a31R+jw2jQpkIjgr/zR9pOdrfWHkQINkT+QC6PUH6mK
# DATA 3Dd3Nu5vbD7eMwVsTQe9wy/mE65k++GD7u7ekw/BTJi+d60/xk2GG+j99+C/ybA3eta+no+uv/8eAP4jZlCRz9rXEZJTPcVguPc5
# DATA 1uO9m/TzvYl+ArcD6wn83s3J++/dxOohkmPzwcbW3uZHmxs7FCZ0OD6ZDICjIZSaxlFDGLU771w8/YHaGp9sfBYpe4QY/HfvUJm9
# DATA 7e9tbJWWun2LSm18trextbu5vbWLlqIm9Aojew6LAv/9If1TPH+G/85ezPgxyoVp8wWXP80P1FEdHClmn16o3X847Kkr8q6abLpR
# DATA 2sul0RUXOpSsG8I2+pCNC+Eaq6EaWXtnepM+ePL44eZ92Ih/tLu91f3exueOXSQOzOiCMnLfYSYIAbYVtQ4KhQrhNR6czQJ3GQbG
# DATA jMK9emFuS+A/dgUAJAuNNYk0x/I8jPxBLp7u5IdzDAuhdYp4vATzuLn1/fWHmw9wFtXVDikrfqOnB0mch17qYWbYbMGZk2sFoC4Y
# DATA 41T9WnsX9Rnp06cYHoYvKjr2ZGt3/aON7vru7sYekuA0c7DUJaGX6fHgVhGHVIc7K2HcXtPoqhrgw4CsA8rH2z4wGYS3x4AS1xs/
# DATA 0FiJ5s9uEw/6d99GvMTedBaFUYMXMAnnFJrTbKYXFBE4nQlgu2Ya/djrRu2DlmK1P55MRz/uzV/8eDQf/ljRi/011a0fDycz/CNT
# DATA hZ42mzeyD7hXmO1zM7wSHHEvXOj5zIQrFvOjo8ELtX1Pc0hQwxd6S4SyK6xoBKO22x+jpH3pfecsK++995Nbb99e4gg82H60vrkV
# DATA SwRmiBnW2JxCXuwJro9aLTrsg/6op37qs98rDgcD9Zsnqgwy8jInVHdPnlGJyci5r2m4GqimAt9TbQnJmu6uXeg3uEsUq5NGifIQ
# DATA O5hsKGtJt06x0kyzLLvsxEdpNOgyAxxsxyntDSRY0Jsc7n2mpqbaacfj6RL7mkAp7Lb+/3vCBZiOZ0pYmimyCS/Aljoj8ReeDQ7U
# DATA VBaoiAB99Is7q6sLWDZO0O7njx5ubn3P9aSN50Oozl2woDG5KOtb95V4vb3jNlobF+RwCtd8xOgk00R5k1E3wspMD1UZHJaZrU93
# DATA NtGzq2QIdt7aYt6En22B3jivP5vYma3tva76cOO+6sfnl+4IeiBcPZXE0j1U9T15uL6D153SbBBdMswQRcHQC2w7lrRF0h6rmQ0O
# DATA tznaHK16Qx7xThZkurZnOa7t7J70vshtDg6bMgQh+t5+2+m2/bP8WCFFs60GZA0bxbGKpuyAY3Po9pDGDZ0onVI0E3VpUmy6Afrt
# DATA eRdOS/2FcGKFYc0ddugYpI65XW088Zw1mrqq3nSP+m1qMVBQ24FEnM/LMn9wI5H0H+b4hNa0in5U6qzB6ka5oGVwnTsplR5dldF1
# DATA dlfIE8AbwM+lUn5whPsRZUJve7OjGc0Y3BTttBB7CV5/uLm1rkgQvIyZH7siBws2l4lsKEp2y3snEcRvE5RJJZbMiaJBtwXxso/c
# DATA iEv7fFG2E5+uoX7n4eajzb0wvwn3tizDSe9olk8Xji6WBwXd6G2fB6Nx3RuC/H0CwTXdEYGC17BV85X5RR+Zn+abCuEKx3//k/Wt
# DATA jzcehKlVSqKGHRLT8jaxSdfuWOC1MHDNCAMtNyTVNQgLm2R8Q1cf95Vq+kHEWW/e8D4Su6VBtk8UY/fXWh7wrc6WYtuACyBWbuhO
# DATA LBK5kipEqSC2FBNdKyOetaLlipJUWVKPywhTtMS2c5cOQA5oDjMZcpJ4g+yvIt+UaDdbHDtVQp8vZ6xcuD1CG6M8wu58izcRdkrn
# DATA LOCbUS7OawJaNq2Tr8XUe5PeGZQBbkUQb0Ll70QeB7r86oRdy9zribJxnY82d3c3tz4Ob/dOdxlora377asaLeLL0yllXHDRd6b5
# DATA 0QAgu1PdLGj94HfA4rAhCbNB3xo9CxdwkzBQ2lV8gRA7/BT43wIupzUBzpw8UP/KrAiq+LQ3xOTQ0AaisHO3TO4Gxm8CDBdCbO8V
# DATA M3I9rfH3fC7T/HlvmGYVSMC2mibAWNaxqvtjfE3YwBjs5hVrukmdFLd9A0MH/sZj4VF0oft+216G3Mm0Bh8S6jB99gb6Mu2BtwxU
# DATA bHRfUtEdV1fvno1mvRdRLbXiw2oaL6+wjvQxohlDxVjvNGOEC+cIL3s2peDFQhcZDaDiEtUkafYxRxOeinzGwtU1sNIUh8f5SU97
# DATA pxek/MXdBIX29fuOHz7pvvUO1lIzpUWo8WnB5op97kOnZCRQVOBhO8p9eIe6fcdWecUuRQxGqn68W6tmXBigsI/eZKsnPNeDPsbL
# DATA gUGPoghMAAPiO0LoM85/wLXCNvahso6rcLbGP6lk1WWxmPllNaSx9rS61msTjFheviZ+2iQ1tAEa189hs5/0XgxO5idlKVZkPhUv
# DATA lQpPONdkzHa6QtBj1sx0rq2CG1LNm9Xbd1ezTpZdgdjIiHFGj8TZo2Wqwm1nSAGzCeD1bb1PKcBdb1RrQb9MD/EDJ6J92EeMQNhu
# DATA YZ4WJz6KEJKiEVJkX3OBIvUI1cPmoZK/oCmIhRzpRnl8YvjcmN0o6dMXq6uo4Nb94F3CP33inS3AALr8BGk0yPNz0u9fXDjd0YI9
# DATA jlLYvNCAnS0r01PVXUV47m98sv3wwcZOF+BcNz7b83pCMwcRKzVvXl2lcIpJPagX2rxFWxEm9c7qnfirKPU4T3sH4/nM2OTx103R
# DATA wEVzgKmbcnSJ4G26lKZzZ+N/eKIulw+UpPrxxq4VHx3En4J3pwcEAX50ANiN5lCUl00IrZNmyD7R95GRZ3bFbauVnGRNsHXCTbqZ
# DATA LjUaELfVuj18uAlGxNCQbyhohwhCqaHIk/V1BtRzRcJahqppokYehBX8IbuQXMi7TZCgp85zx6rD0IORmBHaLwNfCJiwlj4CVloX
# DATA R6SObisaRZOqqSd/Mh/P2DE4M6QhODQ22j4XaI4VdInBliWJ1VQqMwmjYK8Ya+pisuF64LNBUM8V8ef5SVWF1d9fQY7b2dgCuiDF
# DATA uNjeoeVDPy4z72ou1BLNtP6aHoP8x/ZpXmYpU3nbxABjcE2acLgyTcR89b2t7U+3iLJqycrtvNhvxb6uvmO2njGdno0OpSJM6Lra
# DATA EV3XcjqKb039HWguUJEEQ4opHKL67SqljQwWJpE9UNpcQpv96Y4crBNBs/HZ/YffuJqbVT8QeVOi7GblLw0bLyT+q6PhvDh2gaqq
# DATA totrgfB0y74qyqxdoIPm5SBa0HfcPni310QEA/t95KNCcaMuulq0OcEFULQugBpxvsUiVzuqp5a8aNfSOhD4VprpbFdZcIPlfqgP
# DATA TgaHPLWyMyW7AE7feNqbniVk/ZTOocL9Eae9AcC/4GHahP/cUYzkOH/BhhZaF1Nb3Z+RiCq4Qou3/FFeoHLktdPsSvQvTLodD8yP
# DATA fc1kQlCMYnrYdeiAOpTFrFtCGixla8pXAQ1g4kttlhhbGXbAlDM7gV9EDQnOhL8506aBaaw0aYqO8ezFVaDqpME90uRy5lBVGgVF
# DATA pwX55OFxeT55YweZ5ofqDikQ/mfjGernKLYU4GA5gSA3pG6FIjkgv2+5N6opxL1PkORygeZkPKll3obXZd1YKYclOfaaJciYs4JU
# DATA f+mBKeV/9N03ygEhcf0gZ6ZToLF+Kngb5lsXv/xMQjyycOhcbyvqEwgvUWAuLSUVbrQxML9oxAUdFFm4xO8noYd5q9TjLC7c7e1s
# DATA hKZR/0wBkj8OO7lJI8EFig+B7FVUCi1W6svh+FRHBBcxFA6ZjmA2eJ5rNqB/d2fjGqOZQgyZ2nu1rGwCq92PcDFfxyurzAIUh1mx
# DATA A8MVNSlTUhtRXDejzsq/10dZf88SF+4CMFfHvywHeVnCflViXBRwx14ARIPoV6vS5fGKm9BSx7faTldKS/cHz/ICKDVHxTSL496t
# DATA t+/Wyuv/JhwrogA7r+FsEfvfJRwwStb2DTplXHOXB30g9IPBaIxH0PGJkF+on1lrocfsMi4O5efQpuV1e175GTFc8/HiPh4wQoB0
# DATA LjlR910AarxbtzVlix2EeX2wxtZS+b5fZ4Ls0WnOJ+DDVsOGF39kZ7ZBOuMlviOFl5mgtW948Zdz5Snp6LfuyfMmRx+wH8QPtJwn
# DATA HA7vAXW1or9qMv45qiYoFZsu4fTAErJHss0lTqvbWDzKMtk/o69BkBtXYWO82CWgqePbHsMr8cR1x3QpfffCGMTMVTQh9qrqFfeN
# DATA 9Abc3dg70+/aFa2iXwxGpJVlrRYqZlGtZW128FrdbULb3dXsqPYxNt7h5OwOfASCIvjNRYa4bzu+jLXQ/yQI+jHaRizIE9HBWXMf
# DATA RQxDVICVu3bugyEYW5nzQcRmVtoGroY33k82PgsHiuWWCgyhiIE9q/q0WmyWjwajxOlwaGSLGdgi9nqsrrLzWOJSRk3Z8yWcFoHh
# DATA 5ODGOxmOzwBSLaaBtG/VXcZEzzoSMOY3mmIwbGQDN56v6fRjriJJ6kKpisDHaQPJjxdZEkareK7BOaR3xPpwy9Lfl7UuwlDTIODl
# DATA cT5FqEj2JSmB+I6znQ+f7H4e+ow4t3op20ogpCqhOqKji82Q1EaMZpG8qRyLflI8P5zOgrf0GMOklcziun7Tq4dqZ3z4EJLRrC2j
# DATA oQuQtZyrxTIpXNS8iN9bHwaLVY3DfplFunqemK7qCwKn14b5EURBDp4dz1xGW5wVTaDEitacOImmFIOdv0izeIZ7wtUaHLAWmGAO
# DATA mvcfPHzIWTbmRd5FuAOB73M0HzEOidlSXAWhW6oN0pvdUtvKQkCqTpqvyhJp2g7pos3e9Bn2CLRx3LfDLgJWml/g/NGdiAcLXs/V
# DATA +47bCiDFQOR926kk1I/C3OP9EP7oal2vfktrAq/xr25EiapbrDkVoGDMKn14Qfk36041bil8o4vdwhR1q6UJ1BkgvS/Gp1aNFtUa
# DATA +rAAhPaafAG7n++aZAFI08yv7cdb23u7Tx4/vqhYQzoYfHhqh+juCpo/xUfNE2tCweQP5CAJCpZipg4HzJSjvdbv7U7UzMWU99TC
# DATA 4k1MMxz3zdgA9cr63ub2FuladkVe7KUPWeSMLDxcpadn4QmKjmZ9b/vR5v2uNiYrftt9srX+/fXNh+BOLn2CvpXjtuyRC44dLTsp
# DATA ZvDP4OjJDQPFxO9uieHIHEWvSnnM2CmYz1lYqVta7jX+ZM1Hc7UhrVXHMVzVhcfIQE2VMmi0ZaFQGTtmKyGLvdp+IvMWz5w0Cnin
# DATA ke1J17RbdNNfp642l3ufGJJBWCoI3yfES9fwaVxYiFAI0IUogiKZGmxlupc3k5RaK1L42wilcJ1z6I1ury0qQV9Keg5iv195wYYF
# DATA Xdp6j/D7JUO4P1y//70njxGntSoknXInBcJ6XAUwBsxIsNQpcgeeZ+h8Jb4NLNFR1cC0d6qv2SV3BOd2YHF6PLeRqpt/mHFBZKq2
# DATA KVZMGgbr/HSYK0nL2UC96eEx2AVaZfoHLqD6KpF+KjQSb0CnYDtoVAh1Rqz7tnUJjGIUqBT4Um87ijWEO64Mp6QaIsO91vIhdpyu
# DATA 9uVFPVRH6AnBKesEmY5rUe0Al16sHuCCWba8hoBObColGbuz7ClwLskUxuBvQ1m45HBES2eRBCVmw3q0AKIG5OlGctc7Dcknii1W
# DATA ycMTs0jqYvLlKlXDJgR/8FR4NrYhprmg8MopuNXkzmEXXKSezMZf5EqEHA/79WSUnzLiaZ1ZlETu0OsQI20rNr9CSdcpsFs07Yh5
# DATA gkVYAOV+/hzmVHzjvlzqVkpzjPqwz3f3Nh4JGVBvD6cJtVlqAr0MXIBwioRbgxdNz9VgtP/qqhvZU7aSQo0T39ImYCVa0qXBRmtt
# DATA iGgrWdN0tFVJz+qB8CWJWStCyTQlbuGWCT+nvd9KXucoXWS+75DmT3qfkbOMw0PT09NTCmGDTajIVnynQgH14nJxzMwQvfnFfaH+
# DATA 5iPE8hIn7QGxQe52yJIx7PO0KXkqP1V/w4FzphDK7L6BGfRq1YvCZzulww0P8I8LGYNldhPyZu3G6yEf3khuLZpB84W0tmt/PWfl
# DATA JAwhOXdGgZ1IJjoajAbFcRk9c/SgfIMQHrP5AWx+X/rCnSNzOT0LijjOgVgiRhlEJrBlKErQdFT76FJU5Nu0+3k0mZOrgV7pjqCa
# DATA RNUQCSnm1JNUrq6nxtc/LteBNuQYPBVvcIYqGjeqPa6iTrOeRSKf6UbkMhoZvciLXLf7L0iPWRTRbDqLthJV80N1QkboK1e6Z6VK
# DATA kouH5j/94soWQK6gXnIcX1/sJnLm0jGmWkyw6oI+GUnckpM3J5MvYbbDznpCKuJwhlYsKprFZXcx2I6Gy5e7ICa5h5fomDS9pEAf
# DATA R/bzJXxYhU49MT9oESIif3S2YPGWEOixWOklghZ56VsEFzetRuOuPMA7SyUlemqqx63rvMyNY29nfWt3/f6ejVbScOgxg7i91KBU
# DATA Wnp7cq8OXBGpPpfhG+7GXLmMMBr5VLAdKyJazrKQ6+UvJkqUxQhJsQ+C7OnOojP4O1084dzoSl5zXbrLqEcWXUQO51PUYbVfS4Zi
# DATA O9FzzZ2gTYfv1fm3Xf5MGyYhSRWUN/4kmMkhPp3BNVR339wn7Xm3GXmGuFnsvOMbnJm27sBCtT/NqyvqUpJPQXRWqgSRKl2S3B2O
# DATA GHAJFQHX1TdzbyQbo2AtJU5CDzwdPMNgMPdouZ+uuEbxcFxUS1a96S9527dn7FnuyHF6eWHWKQcXT0TUDmJuRDxSeRuK9/EK/bRi
# DATA o9tKPfEPgC9Kx48J3De8UfIH3q4uH7vdlpHrNXbVNhqRcVG+jQijoqc+6l6pOBqY6ql9U6e7cS/RSUGB6uF5qKBF9eiRwTHjvMvt
# DATA tmDixRJVaHguM5TIACQJxA4ux1XYNnN/+/sbO59DSPlHDzfv76VZFd0yw118vMJhhSsZLg7ZOktIljntpk+Yfok/XkgtKwf8bfJG
# DATA LnDNMBw3VXM5F1sKfTbCmxZnEdRRYFaWqDyirI2wpVn9mZUKP9JYh/Prt6R7wNc1aSH0l4Ivfed8B2GlkWafsb1r9TtJ+iwf5VPc
# DATA kupDfU48vY/xVGwZgc34Li4QRi70LVldkmeD3pCirfVpddxw+GF5HJpxyYhHfV0mztnoHC4T6qw7+IZivRw1jY6xuHx4F5k/DINg
# DATA yABwuYoFbh0NphhkMoL0TFzC95fQdn4sWp7g2FsU/0uLrigBNuDaGDZd7X0dOMh4oVvU3LKhW7HwkdeEwQ4BjN8nm6ATWXKN3G11
# DATA 7pJsyYEG2jxnwUF6EvMbBEaxfsuQxYqqYiFhy/XIMTSXdcwZOyr19K9AGWd6Ww+B9rLXHUEsXHiZOIAqH0MAZcunz2O+vC6cn9YZ
# DATA +EzVtS2ulEwGKymzsEIRosvMAN7MC7DbmM6Bjo1kVDAgcPy8COwjxhGxhrw5duAzHH5mOJdkGZyslfE5xA3Kx+pop1NFNMcnGB+C
# DATA MecaHEBc1KQJshLVA6LHQeHIVRnaBMn2Iq7wuhNWLWYekRcAdc3cuKMBAQZ1ZGl9FMABbewakDq7Zo7DjmNws2fDqnIiLuZ8GbOl
# DATA l1Vd2/DvQHutZiWmuHZC0Gm6bZwL1wa/fcnAFKqSKiRhip5PLCWv8u1yz6jANkR4i9BjIco5N5EVYa/2WyVZpMz9XwdAPc9Z/bOM
# DATA scp0Sn/nX1bEJEep9xIkgxA2Aoph7l7RcC5JLkzv3IAZlyaIQuJ5R5IJUYSfdS78WA+5oa68gZbbRJdSO0b4QOyaERlFXIVaLjYv
# DATA 33nS1kX2L0lZNEXwFpTD504DZaFv+x3Xpa2+3Fcm0q9CeKj7n5s3TvhfaQcqt0rsng/PGMXJmYyrTHUFaBQhd48Hh+RGPOirDwdH
# DATA g3yKphzxk9GkdPdrizeJxe4EyRSeiOra7ZCPZ1aRWeRDrdevLcnvPXpD/J9TMTZpiDUeKcGbGZbZFiwTv9JvnJu77lEUWuvS8FoS
# DATA fNLB2NLtCIwtG9v/RQ4ShI/rE9j/Ixy20gvAl2F9NyFWEoUpQdzPLotKOetN1Z0HA8Ch3zeTAC+DWRkVNJD6pR2Q8Eb4iemJ7/lq
# DATA Ibju3HEHwBAeFrfunEd/Q6IAMWChIryUafxZ3pw+G44PaumNNMsu6oD81x72Tg76PSzW8jPA1XUuFxpCTFfrY6iMclaMhe48Fe5S
# DATA ToRry2xjG+va0rJtPDCaYx5bGlbQI4NlQJ+OOm7xxrgoa50dtqRvhkNKHbcfM0Mlvj/LKO+ivj+OocLoca5FfESWDT6X2vDLOjp2
# DATA HQumeBRkgZTyFdPFfirkyCj3QRKY8k0oKo5FPO/KxLOyzedIX5ExWblLz5QUuzSWIqYMDy9rVLBuVItd21rp/SwKzR5+Xe6HECm+
# DATA 9M3q442tjZ11YVD+Ri9XV71/WDu/6BGVyrzICi4q4kZkoxpiekkPCl0ZhulcKr4iXfbqA75HpTfNzLlUVpWLe0hVQfoYT4Lu442t
# DATA By66rrV3lEjJl1HthKaNyIbF8S3pNcE1LTVOu78jpJAN1iQIldvkY66KNC+e54gzXlNYmwyBb+tn4E9LLeqBvZY1nOlRv+utS9SX
# DATA ny/O1PhiPx0bsSSb8BfJfS1XS4/Zvz54PXbaWyhv2nitZVkYbxpriax7fTDe+86hr+Zr9P1rqg1clYE3jc7Vw5u0EsdlrNPhcnbI
# DATA UqmA0NMBa0MNoRJhn7v5R5W8OEVXqWf4d3N9+mwOk/0Y39QErHQ73SQGnhzMR33FxhNF/nrDBIisZhcFEsbxfJbgvIHmCzIwQJ+L
# DATA pkmEDDUDonm3x43V0kZDIrOB5rL92CgSyr4gabOyjEBiUZPQUzNj1KyV39HsNabk9rlcf1gCAvZySBNGwsRMbZzq1mCOrvAZb5ul
# DATA O6jJc0NsIs2HEYKNv8N/4MsCN0wWTS8Or5vQ8eD80wEOlQLobIGfcccDtx186WTftA4B6k2MvfhltBiqf7OSvNIyx8OmeFo7r2os
# DATA fzJXnSkSsTuRKEansm72vtkK0Atvnwbz5Iic7gTUndmql04Cv4kqU0M7/+J5tnO23Hz5k8Pf9+wU9pP5SN3NYCZhy0DV80JR1ZI5
# DATA cWwm0TnRxhP8YY0XcgtUzcpkOlBHQkAzU9PLYDNnAetYXWToiiCHBB04T7EEMxX8Gy79YX+UXAz33DYgERQzdZ2fBh1aUyTfHFeT
# DATA 3gaUcTali0gQYE5qZyVuZ3WqgLQBcHFFfKJuF1Vd3S6sRrfLfgrQNSXfzmrIc9SE/cHv73/AnXAfaS1lc3L2pttYVf+7e+cO/qv+
# DATA 5/x7a23t9p3b7+hn9Hxt7Z133v6DZPXbmIA5oFSo5v/gX+f//Ixx59dJzXW9tVa/jiLL9db++fVB/3rrOgqIM0Vn1JG7Xr+OuTXU
# DATA 45d/++onr/7i5S9f/dnLr17+6tWfvfrpq5+8/Hny8pfJy9+pv3776k/VM/Xk5dfw18svX/5WfSwEJ6ji/1Sv//nlP6jCPyn5qp6o
# DATA f/9CtfCbV3+tirz8NbxSjaqiqspfQWvq/36lnv761c9UN36q/v0b9SHVqIr/9tVfqZe/ePnLpmoeVWHXW+fXdeYX1Yn3rvXHCDiB
# DATA qTref/p09B78kQyVpNZ++vR6PlL/ef+947zXf/+9k3zWw7xKRT6Dl6iFw/f4Bg4/PH4+yE8BgEn9qTVx8Ph00J8dt/tKOj3MG/ij
# DATA rm0OjUIJjXl7zdZ1PJtNGsAnnsOn96mWxi5kWxvMzhqPx8PB4ZnXAAtzjWJ6mDxNi3x49DS9l9CU+w9nZ8PcezY4eeY8Qae81r1k
# DATA fPBDtfz8aqSYHxQ+6BV5Q/VFPAL4lwaJa/ZpODtiE3j9X0+eD4o5Ss+z/GA8/iLBJDtKWn52DHebY8WQjsfDfoEsdXasJOyeYq9J
# DATA cQICOF1KIE92Anp19Vyxt5Mk7xVgCJmNgbk2k93ZvH+G346n/cEIAJ4Ys1YJhv8fe2+75MhxXYu+Sjlkid0aAAMUvrtnhmf4JfGY
# DATA pGgOJYZD5I8CUGiUBkCBVUD3QOOJoCTbuifkuDrhG3EV1xH3OM6P+5+SxWMeSqIi7BfofgU/yd1r78ysrMJHo3u6e2Y4KZFsoFCV
# DATA lR87c6/cmbkWoPkE1JOcazb1e+8jZg6YNMQ+Fe9vvb9eROHcO47HBCHv3Jab7vDOoCQcoxhRX0pG2R3i++0gJXtJb+N6JT0+wm+M
# DATA TXHvhJK/TRdvPZqM+a12StxK6SgM5+vSQxNU+ml6wcd4RVE/Jk0Bsv6VW36COzBBCJN7d27LjfSBewK6CUQK2UQ4mITH7aGCU6fO
# DATA MqYkOU8Po5mdm2/BDeKmB/QDWkfZwZ3bgfQ2vNV6vocJSq442SIiksm3CqUxDY4J60RBeRz0pFreBf6iy9FRoIwPb9iQ3g+OwwT9
# DATA mNOy7krJfqIwNfc9mAXowJ66XrwdJmju/QD2eBInD7lt+NbblB9VqSiwQMwBHtX1c0cJSmVVMcOqEp6Qkal278NRQE04A7Y2R+fI
# DATA xOkzYb5phZKv3bszo9tCD89S91h6o+CYPsTHiBJDr3DEHQAClPwzWoPhKiw1rnj0LE2/eeMdIXrqbXN0sWW8QNPhYR3w0l2X3jq7
# DATA d2cQHWf5lqEhLVpGbzGfFzpMvileI7CqX9MLaf4MZl9V0YVUsBAZTwfUq3Pp7dJotymvsHOp7TXVri5Ipfv3fpB4s4gytphRJdHQ
# DATA MlxQpcTxGNXto7pfD8b9BS98DscxzyLCQHaSezzae4MkOMGIgx2EqGFqL2Mc3iAOpSkH4Ry8iDQTIQy8QN+ijGOFmSlymDKpHxPU
# DATA jxBMl1q/iP2Z8t6Gwd27M6QpASxxlu9RZF12VSB6LLMNpJspXlF6dOM93fa5rGTyaXjmPo/s3wkms0Pg/uOgv0SGvH//N+9C+ZdW
# DATA 07m+jUEJ/Un5cnL62Wudt3fe/jxvL2Z5CSd/xT7+ci7+fA//Ajn4K/bvO7n3i3n3G3HuYpF28Y1Df356EA/45/tOGunjNNQe9L52
# DATA mxIWpDeyd9f+0y4ycE2QFTMeqqOWVHYyKw7PqCZSVdCPEna+HAgsVARXD0Ma7YJTDsuNwyBh0YAJOW2yrHGJHTAVIpqEA6+3iMZz
# DATA lADjYypFppz+MMUjjLZ0/nQJ8IbMo/c1HkiLgEDgQDwdLyve23ON4fpQJ4fHR8WR2+KIdbY8rqFAMICH4TAlZxGNUmZYgL6epsyY
# DATA 5D0Iw4fep2Qr2BamFylG4XjGMS9k0guGQ7QSAEkwDOdLU8K/iRdJ5qNV0QjppF6ymBqo2cO2qjCpeG8qSSNUKcqxmAGtAGdqK4SN
# DATA p4xh6AaINcQASTQ8pLgnGC/nUZ/RDZUtTObYK3BERQiwj0NvokNa/VHYf8ihU14i4vBpLjP/+dn/k6qyIlrM+4vSfjyjdBhPWm1W
# DATA 8V5H+3u8vs/cGlSwJUqu0sITyOoxXhFOqKWGOlGO3FJfDyIai8ZhiXEg9FIAlKVup1nOqU/MubHpGbrD1IjHRxCUYc3uvRGfTAXm
# DATA oSJlD1ufLAZ74wpZEzuVW1KAcMoq9XKMcP1QDH0Up9K02L2YMMR/GIazrFMH/T6w/zhGZ+j3+foREorAxQiKJ65M8h5IJ61478V8
# DATA 34JbjW4PE24y1KXpUUh0hgyPQj1IkPm8i9EmmksRKGm7u1CNLci42cxVb9W9MnxEYBFFPKHETFUMefKSa8i3KcdmA1QKGhHs+xvI
# DATA AOPhIAu1UBLpE6yDAFmseK9h8JE9DGiSBH4xpLFFmSu9ByfF+DcxKYX2Lz3N2c3Z7DTD2REm3xjYvwzWvwKonwdNhPe/+7gXPyL4
# DATA 8lMI5fTYSst05QkeekyIJx6Py72Q5sJRnBykE0p69ATpPp4ECVnDQfUQKyVHCUI/B8dBslcuz4JZmOwf9uMxPSKXCJftH2L8Oqi1
# DATA Z49u1yqtpie/IK39Q+xnpyH/pHySBLODHlngwzKVbfAkeCzJRFPqINH8ECoC5QU2qRLWC8vxcEgFOqj4fjh5EhyMkM5jvmcA1RHu
# DATA JGUy/v7DKfXdA3/26IkYSSmazhbzkuwDK+EJ+JrHnEX1Ln1nRf4+HkQpueEl/cyvHo7DR4fkLY6mZd46eNAPIW59+BPqndFwWVb9
# DATA S1+m+SmBFvjVg0Zj9uhwJuDggGqCxkyvVqnh76G0wEFt9shLaUoz8Kz6W6loDB7Teb6mqbz6smrNJBhEi1T9LF9KlANpj/KJ5KnV
# DATA rB7SVCqldGYxq3QfFqrxABMYVScV08V07WRXHlvZpGFqmsrOqxVzUEn9mBEqdo2n4eAuFq8/ebxSUC6+nYCYmErigFoGXmXwOJ4F
# DATA fZoNHlSaTV0aNQck4xgSQEjLhAcjeCD1aP4iG0XhmphI4aI2mOK9iwl1i2X+6mPq2rCYg3qhUfkusn35WdsyNc0TyQeN13s/5ikS
# DATA u3HqlZ/sWxfRlPEn+ys2zDPpg1q1+u2c0bXI6DZYF16/v3s/zkwXlltpW4arja2uC1HIf8m6KPlX2fWpax6qrPJnMeLy6iBC3a6c
# DATA jhL6clB9kkuOsPonj3Xmqk9MhVi1UOtUKW0ytuin4QEjJ3JTT3h+ZPr3URINDo9oGKrUuWS5blKtyt0VLpJ5ZtNgwMm0kUqx/9up
# DATA NijVIfQdqP0fb20jXbpaxW/qVKUCKV/hEXnxx3bC7WrVPFL1Kg165MmoVhr5pVG9NFNDeHkez+jxUU1GP3kd5leAyZJQCfrQ8HeT
# DATA 2Z5faeDVpValeXxSalbwZZ9G9GpD5VTVyf7hmJAQmQTCrsiA/EpDAmt4lMqVar1Jjx5OgkeqDLVWf3SoMtWLqX9OqKB1zrS/W+Zq
# DATA MpyW6pQ1nyseWat1zska5cVvojrz7+Y31+XN9BJP1TqlWC8mmH+Se8YTVLAuWqvdHz2JJkel9PjIWA1rrh1a/VUZSLCYx09kTlzi
# DATA /Qri0VVXgTBdza+SIZcwYdrDk17Za2FMNxkRJ2WndK6tFh0Xh8vJ989PwnDKllyrNAumXKs2zbBiqm2d5T6pcPRC6rItddmQuvRX
# DATA 61LXml8lg1jrh2gukS8QjwuMHvAf6Xi+cq389wmHQ86thWI/3fR2LxDPpaL6dwGBPylCjwODVA4L3fJJBdGgx6Bp4BuH0aNwcPjT
# DATA MsdgqNyH6JTlGlr5ENoeVNOo6A1DtBkWUE5OWVzQY6SCJ59UCNLEenAsizphC22XH/XoP2bvG8bexWSaHtSGiUf/bhrfuINy+l6F
# DATA kAO9hsvKQ6yGNVmTNprUEeTuYXS0SEIDJLOr/YCjoVY6lY6fZP0Tpap0+LVqKnG+LXQKz9ekj1YU4C9UTbOamTXfvd6m1cM8IOWz
# DATA sHNnsiuVhu+V4a9p55Jf5NFgmL+Lqg4t93iHtkzCGc0K9+olsnNqlL1qiVqWho0sR08q/SAZPLY8i+V1Wuzqi1aYLpIhDoufgy+2
# DATA w1F5rzc7wOy/3B9F48FqMfmWCsLnpcpkQZPSxzZA4CuUEH63jacrdXiC7f02Guiu7VPr4XOTBtkG/Vunf1uAVoV2YvvMNQDH7PLd
# DATA ZQNQNw4GiRRGQynzwXQ+kjrZ86f7ni7LppbwV1Hbk4qJmxZtnYYBKhYGCXOLp9CAVKBx/HCt8Pr4gBQRq7ScXLuDvs1XPdv5tau4
# DATA TuWJ5rvYKFWmGnH08JLrJSyf86SC2IJBe/512iXexIs5qxBR+5aKwLcL9EB/bQ/ktGRT4ePcYCVwzx7nPWVzW2xAlYz9R2PdjNLq
# DATA C3UZjk5GfCwTo9UBTcp4FNU5OqCizJemjOwJK7L9PYexK02NmlX382VY0bHINUi7YZeueoi7yryAo96SxTHH0eMd4EZhjkIjB82b
# DATA on742K6S4nxMd0fdPcTvVqRRaHp5ZIEok/XqDm5CnvUCTDdoPriDkeRswzPffHwDplvtELZPyY/XXnU3gJbPpTezHLP6KSXnPj16
# DATA XIgbUAcJjorREYG2W2zTNJAvk8gkbzOd1uqkckPX7AUFbKt70opvLeCC4hAugEAl6cmkEI8c1Kx5Vq3BI6V0hayii8GbQZCOwnwF
# DATA /3gUDQbh9JNcB/oLESIMpvMn1N0emzjYI4bu9twI84PsfY1zur5dlZ1NHbsQdgumyxOEoZ9gbURaeRhMovHy4HWCWDH55dLHr7wT
# DATA 9fQe+nfjafzxK6UJ/eF0832e6nJAfjgap1Y1+bvbo4qlPC5EpYpBqwJe1+/0crNb7sJqEnVedz3Me0fOsa8mPlmKddvdrwOdOwDA
# DATA osl3slxavc+ygSb8q7ohF9bgmcpu8UkasbNodWEmusEcKrNoPC4n8cn5KFth6nk4M62uh9FG9hMGcdP/G2qAniOEx+kVe8ET/kk3
# DATA HA2R42CWEipRH+wJtG2B7Jjno9J8INMyrosD5CbnR3cyxvk2rPWkQjkIH/NILgP4Qe12uca+0YoRWaBBMEO8mM8Wcz7ZUKwsmVPx
# DATA bv8ylm3WoFkccwvmcfJYu911WFYsWg90xqCf/JdJOIiCPQuitWhY23+8MehgRxrqLYy9KqqQ7y0Kk6x6JzYWOY2B6a5Uk20zPD/d
# DATA OP8sdMo6Zq52Vebnkybo0uSxmudGFwJjGqxuzo/98vVTyDoWG/IzxB2rZQUwbJ6W+0MdY2xaKEU/eM+eS9nm6Rfgs4axq3bRqLNd
# DATA cB2WNMrdmB8Oy0johb16N2uc3ITClzCdmmrm3cPupd+5uDyIrJn/8EBOpmTKPeMlzbSchINFPxyUJzE3i3yl3rFuTYwT/27puwey
# DATA 6YM+BEP0m2AaTbKQUebnD3lRJFrzi86GnPLRfVG6YUkvRhUDHoKPuTUV/LBCvrJSZ40KjALU3LBH89OHZrZRvOnJk9yKod61hR2C
# DATA 9Md7NBlPee0T+/IObt8+OTmpnNQrcXJ0269Wq7fVBi9sIHotfoQbq17VazXoH172hcV7sgGQvvNFTway7HvCz9V8fB6SC+I9U/Vq
# DATA fdDoYuPjvTtMe8K7hd6ttbxad1T3jzvf9xvHteqI/tv5fq3109zDQ39YH9blYWQxvyqakocMn76QHZrI02SeSxCP1f42vjHbjEWG
# DATA 21viF943l+2uU5ufzFV70fkg29Fj9gCEA14LX5oNeFaVdKteo9H06t2G5zer43rV92qderlebXu1Rj1fMYPWoBdWV2u1XffqnfqP
# DATA au3W2Pdr5W7T82v0eLVzTH/fQdLNqp9PKhwOa1zHPF14yOX/VqPZrDbD7GLZNH195aVItVM7bvi1SbXs1xp4Zbnb5cyojHg1sYpL
# DATA vsH3q57fqB3X/Pq4Vqt5zc6P/G7np+826l2vXiPz8TvjWrVdbrR/5Lc6+eJ1+t0wCFaSbDepVrqjml+dlFtV+ucYHxt0ud7ojGo1
# DATA utxs0j/H9LGQ816rV20M1+W8sdFS1fZFMtQDnFB8rCLBB8rCD3l+f6A6y6Ge2h58q9Vs9eq4YKJP9Aj/79AAmtUr/sG3wlrYDNuH
# DATA KsZ28K1mt9VuNw8FYRx8qzfsd/p4gsPO9POgVfcHh7K8f/DxKw/Cozj0fvg2TRc+DEaEPUv3eftYSkNhOQ2TCM/qIW2n2zE8VbDb
# DATA kiBTNqQfCJr0/HzQuSNAwNxuvJGa33wvpD4dBSVJurA0d1gMhAGcldqVxvFJqS2BME5Y7ZTbZXq/Nb5FM9V8isVAuQ3zVMOsPqBj
# DATA 6Hk/kbtrlkOVAjn5BviffoSdRI8vsDyQrQVIBLAAiyRoVb0YuPEQoi1uxMhHBaobwWyutKWVop0H7lRkb8XGGDZcJ1J5strXf4Ku
# DATA /vEr2L1Hg0TUn/NO8ilvgPT+EsRl3t17Zgtk5dNFmCwf8L6AONlL9617zc33kyRYVoZJPNlb/9z98ZgetZ5Ve/n+KlyC5FE/gx5e
# DATA wXZAyi3PLb1b3sevHNgZnIQTnPIWgbN3g9keJ2pUyZk4+WG4LHnDYDyGce97j0EcQP+VBISQn/eUPZBMQPv6barqPStTt8B1tn9o
# DATA 9ItZx4VeuhiPvVe9PclFZRSkeNk+XVJXKCm5cmBl4MDD0U/hNGBa/0PvCY4890eUK/WGi6SIx5/YpebD+VJsJUr7WD+eyuP6h0NV
# DATA F7nypxvKX5J8w0qmR9FwqQWyTLVgi82asgxxSHw1k8FyD5PnfdMUIahw/3Lv41e+JZHfj1+hpEFaFI4hBlvB3ep0Bt2Ib4eFJEfx
# DATA ycY0BYxeOM3pYrIXDfaz0ry3mPTCZI/T/Bj0gvRrRddm7tGB2kS6J7RwSFx4MehNH7+Cr7epO0fTQ33MRc64vJLlfpEg+z/84J2K
# DATA 7Lj8AR8Poe9ggfNeAxffj5HOJyXvMRJ+gsaQRwO7I8nTb45D5t34+JWAqyGoYPcfuG+SMb7p/KI3UY5xqT+O+g+pT2Hr6YfRJIwX
# DATA 8729ffRxZCoJjwlUZJmidKAwT/hVVYVkBesbuhUwm8DL7XqKp9jQvDecouBoGzzAhHoTEIa8eUyZfkdxtlAa6aI3iaghS154zM12
# DATA jx7jjxWwz9DfN2Rj1p5qak6IpuM0FfoRdEKi+XJvn9Kf4oYnKqt/iez9WA5cBMfhJ5TJCj34ZtAf7anNn/yiMYHmNBBSOx5dKEP4
# DATA ivz8+BP1xr+QETBK+e8e30Bv1M/9+BPdSlT/2B0PBtB9SV+uL5kzk++vkFcZLwZhqrKRDYj0K73PbJKb39ck+mhha+sbsvaAO+3e
# DATA Eryg5pm88eOdr5JhPpDi0AAjn3He6Mmhzupe9viatmF7wft0ca6iqvTnHaqDCiB3Eaimqe3eMXIBleK73trbD7wfVyr8eVBad4dp
# DATA KELAKYrJ+eDh1SqMZDpXRRjdsmdMtZp96IvZQG8mz23gV/X+mtr2vn6P+6E8I2nxlvZUbWfHmVACFMdhhXv4E/k3b95mwStv4/Gj
# DATA zMD5llQ3G/1kKsU8vLkJ5WFqQ5MKGhGJrGCAj19Zt5PPzhb/Lhnjj5IBbgZJPrMH+V2PxPJtnYnyyRvbRhUEydh4LfyyLdsHKi8f
# DATA gwp0QthDrM1kYZPlbKhPnQFlPfor4bvpEU0GAX08hvGeeS9dLFiZ7i0b7OrQHKhYb1kwm8xulO3o+gFcNR6av6mRXG4gr09zKwZj
# DATA fIv+XhzupWu+LZyopvq5kpkJmVN+VWrR+9u/pVzDIGj8muzRn/id+CRMXqfK2zNVTB0hZRI3/crc04SSUHC2a5yYoPuqh57VIVCp
# DATA eaOjC7ZpMHkjSIDouj1o5nOTWSKXZd/7zne8PZ21u3d1TpApTsiYgKm3u3dVUWC/uEWW9ejNf8FZkO7GH/elLLduSUMpsIOVQ139
# DATA /CWDO/i2L3dkyUp9YHSsZh5JMR5JG+IGk4j8tq/uKbgPSYutlHMYpuw4qOV1i67pjNyP0Bcto0BxTDtu7cC5h+hFyKMyU6pknch+
# DATA 3uJwo0Ice/t37zFm/PiVt8yhMHSTW3uAfR+/Il2Pyv9d+c5zQO7u8/gtbKvb8/dvocD//rvKx/S/6Rt6lhzHcw61esHcq9GM5ZYk
# DATA wIfNKAF6aP17CDzdzt+avavG7/qP31gP6gzt8Fx/Ip1bZoDZgUx3MNsdzD7vYLY7kP2NPpDt5bYbq3PQz/VBbRM5459zJwDH1vHt
# DATA BzNm3YNniwaQNdGnt7PbeVsxn5N7vs5zvyinGs8jbrEDpZx/iTjfu0MjbbEb6kUyZMOsVHRkvctawZMLwZi/5Q+qFxevpEv3Y1Su
# DATA vGk57etsqDj2vR+srH0xTCU8UDj4bz3DX7gcXAGze9y0B9Tu4IOh9gIeSuZLbCo2z8+ENyAdBXwiVluUpzZc0LSQjyMveuTXPER1
# DATA PcxBKM1POR+8SymKk4r3g1k45XO+Qz67Tw+pw/xsrB6lNYLVkU16sg2BBZ9wN70ZWg2U0FTxBuzIvOMVYtyaR4DPE3O2CS0QyD7C
# DATA uTRDw/NXOOYMg8PpblaG8N5fmHCvN8VlZj+Sd0T002IG2JBWPGAp/jFlSBUPEeShHjMAUlPdhuByzBQAw0VCKGKxyobwzTxsa1Jw
# DATA 6M2ht/PQW97CHL+O49e5KGzbCBCvi3fnAbawWXQQeA1imyDOMww8z47jbZu7xO4+z6aryyE5Xv9g/IFFEbUlR1/jxsYgJDiWYwK6
# DATA klUUcG+yf0dioroDTnk9Co0kqZnnzHCVXeGoGG//qDR5E5Hmwqbi84YoXJwEvN+oqTaThDPefVSRkf0257GQVYlCGHPAtx0yqp8y
# DATA +TQXTDbrldYVZlMiI/SzjtLwhTsSaFWZ0veYTJmH7sQ84GeZ8/Hme7UDv3rndqxQYfGeprqnueWeWlXdRB+yu25LtrKiKKyua1Ot
# DATA gtGDWTeY25RHBBv4CQYSyYTey3uCVTnVaii8lzbN7JKMPNExv2hGfnouNXBbksD8SdWWrNPaqWSX9A41c+WeBTgDTMisAcCmpmLQ
# DATA KN1+QaUC8YsBlO+SM6TxWUCjjlpb/R8+Npxyz2egaBxtlAiOrHj3BwOPz8QqWJBq95lhSO8drKEoVk9MBIynXYB+XQK9DEoFiNOI
# DATA gzdiFwa9bbYYj/nHBZZhyalHiQb/P0xDYd4REhvh/Yl6EVWxUNVrEilt81iwTTkLBEsALBhKYyTCvCZKMS2kIk1l8NMsV4zXxyDQ
# DATA t0Y5+MBeyHyZXGk8wEuTcGt881Gz7QAdcHbA+TzgXABIDjk75LwdDj8HjJUf0tu4c6TCmRcMVG/IYHOBsxHOxfC8MSPiw3BODTo9
# DATA Emq7PPWiaIvFQ/itWFFAZkyJwodYBMmF+Cy2K0orqC2Ld0Z15p/TRM66s1OO6xIyMySVQDDYpwS+xUCyy2TY8XCI7V+g6eOxIPVG
# DATA 8Qn97FELibvkuq54ClyA0pJydwy/i3EmHvLAwHVu0VdKzIqLk3d684CjmfcTuKux8XSmRHbR3uGgXNAnjAMizRMasbKSwfOWecog
# DATA G6JZMjUYp7xdDEgHRTwiLJbqUW1AjTei0YxbiYspp3wohSmTiiOMSNDpSOZOAmJ0vCyeEGqcK3bBAKjgoaeZQraU841gySPx9oKi
# DATA DSVUiTbWZXyg4o/DMKRiDaIhU/vR7A5ADQSH2MOIfQhkVnPZgsE6yvQLuiJ+YQjofchyPh7rFCJBRlasTYvAIJmiLohBdL3FUox6
# DATA OYc9Y5PolkJ+EKZrCiiwImfCq4SqxtQJpXLc8gSs8DCyMboge50kXAdi0aQljSOhFBcMIpy9E0cnOFWRSZL1fgD+lwFVIuFCxn4o
# DATA PnDegsAEP/FQIq46pMxiZ7DuibxT8KSeSmuq02GUTHhxZN3clgv1IdWNzMeh9TvDMVKCSYZtnXqQQc/Z4ncq8Wu5n+qDzZGggJqe
# DATA B6lgYR6dvHc1uSeNriz2wFBaSX6bGDJ1nocMjzE1IOBLLR0s5hGGjSBhnq6JYp5k9lMZUKAvJWFjQgi4rqYUG0v7V9P4ROwTvYS6
# DATA CMZIELbqAr8Rc/pz7KtEbUtfpALNEErgoZF9m+ASK66Azk+tjC0N0diIdCU8XUiouan6CCNRhUkJqclxQBo7MoIVBtncMMxThOmy
# DATA yCZr5hM2rayF8wUzfwPR/pMnJaOhMz+CyG+ytBV0/r+zX5z+/vTr0/91+oXSyPni9E/0/8/Pfu2d/is0beiHz+jfX69K5/wP+uFL
# DATA uulL3M/iN386+9XpFx59+a0R0fmKEpXL/BVCOz8/+1XJO/s7eo6ewW1Qz/ma3vQHlvH5B/pBNHX+cPrl2S91Zv5Mt/xehHogtuO0
# DATA dF6A2QwGZRxfogGnR3/mOdLsozCmdJKoryFYxXvz0Wws/nnMI2IoY0M6imY0WoytaIQeHLGKOAuzmEE2F4rHY+Wf6KWa5nerqA6W
# DATA E1V6qqc4aZ38/EaPIDctrLOuZa5PXiczHXMrIF12ufjAWPimzd3vyHf26FessMN+Tbn1WG1uhTN1Ajs7NtvVS+xg7T1k9InGKWUh
# DATA Rga/qD0EZNIwzAHTEfkTrkem20/nmKkWditraU4kYQ6lRPMVfZ3zzW9zQHNNz3pWMjvnF8Pp7DgkcB1IQAvuXBIAvCTBzRtz/tfi
# DATA +3dy/Rf1/Dfj+MU8V+sh0+B5/nrXdYjxWDXAUjz5V68p76qQB71uMlMriarxqM4SvFQJ34RSNamqm5KnKLC9ZLScjyacihww4Qra
# DATA VYJHNVm2EEkD8ZjlZRZYqQVL+hy1PVfxWTkmNwyOY3gFpTWjc4wXiLgJu1N6UCMGda7uMMMLoliE2A9gxEkwndthsX48cxo7TmPH
# DATA aexcp8bOrl5lp2nOrij5hiH/ZRD/VQB+p7bj1Hac2o5T23FqO05tx6ntOLUdp7bj1Hac2o5T23FqO05tx6ntOLUdp7bj1Hac2o5T
# DATA 23FqO05tx6ntOLUdp7bj1Hac2o5T23me1Hb8ZnBZtZ32sDnsv0BqO6trzztp7nDtqtrDrkyP39Vq5RjSmo1CrTdanbxuThh2hkrY
# DATA CIcbKXt9TrTeYhqQPqfqSzJMlVFrtPIiPnWq8DXSSO2G1/CrHtRtas3uuNapen6roNrTqjWbnd6qUk6j7jVq3R/Vuo1Ro3Ps+81J
# DATA rV3zqj+qVeujRvu4Xstnoe8PGr3emkI0O9WsEDW/awpRzyfgd/1Bc1WxhyrWa7T9kapFSz3HPLCintO6hHoOW6ylnkPGn1PPaTY6
# DATA wWXUc5qDcFjL1HNafqvWHhj1nH6nNxx0M/WcVqtZ61y/eo6y8TKbsfELdVHQ0e42d9O6QFWd/Uipe3xS6jCSyq0xNfujw52Vdopv
# DATA UwFuO7QlEEPdhaMFVyO3Y6e4KrejJpodA1bRxoe8k2MUDOKTg6qH6EbV0y2ZE+jhfr36Ch12N9C8LesnuVov3JRbKxN3XhDDOdyw
# DATA H2DVWymVpHWRWlm33ZKyGmqUa9MdJbOMhsnf+aFUNWZsVvHJtfY5GDFXeXZjqsLoyQtQiFPZcSo7TmXHqew4lR2nsuNUdpzKjlPZ
# DATA cSo7TmXHqey8XCo70VDwG9Y9YPGP7W9iO3eVx1SOS34rsS3uHz6xZHoeS72hMu5yMjh1ZJK5RU9AfufjV26tvkMZ9aF2KOolqzdm
# DATA t6gDGnQX49xDJRL0Ho5xSc9nKD9e8ukc/dZilire36gz8NahND54hrYmgzJZKOsb6IdXt3n8K6oKg5lNUXlxqjJ/NM/KTKPjx6+8
# DATA Y528M8Wg4VKVQCa6hXM+7gi6O4K+8xH0/IEwdxbdnUVfPTW4kW/zeTijXrDxXG+xyWk48scEtDDmNGNLUcS30SAM0px0C5+IBrMl
# DATA lIvY06Q0nMk5Yc2kwlvpCqdldz2DzkVgfkb4cibnU5Sg9CqEUGfCx9dj2kXkb81hULXLapW/XmFXmCB/Umzwijhc/5jxmZsrvN0W
# DATA 9J8hp2OyF6VWVW9meTeAmKnR5XOe4926wwyf9lMrDO1AlDjciQFN7mNy102E7mpI5bS+pz5vvluO1zPLHX/afCePuYpmth9uvk/G
# DATA bS4/f9pCKi8HTTWdu+BQm80dLmYLl3vOEhA/t2lds18QreehTs8D5JOu82KdFcg2OaxvRgFB1Wx5yYJr4z9/899NOYoZt+p/xhSl
# DATA GHPGwSzjX1VLibwnLVmAIgEYLWYqhimY4JmLGmylEVkhizIFsxnZJPPr0sCM3keT2Olcjv+Dj3UO/iPNQ8tc1bz4oUlmT8i41WFx
# DATA FfOye2Z28ll3jexgtQmc4bIqiqkZffSSLnAsmC2F7rWEAIqsrRdqosxQL9pAf/8/NzeQNnppnrfRDGTIqW6gD09i6qMJDWyePuWX
# DATA KghCY9JiikgkuaRZxXubvDxAziQ+FkIKKgMTDoDY4CjkYRUNJPuHVTuFmt1CtdbTt4opwY21ixkWLtos//g/NjeLGmKkVYQOtB8n
# DATA NBkxPWeqJsJymac5PeZ0ZV5l+eTNAnSsgUAHYfAd0hgen6gmyuNIpmZnWJzzg9blaA4Q/fStZJfoxhoqG5cvPML9enNL6TFemuqj
# DATA IJl4vLsrG+JOcE3EcQbH4MKmljmihuH1C4x1obj76UCoNEJmjwXPdDiFCI60gJoN9EJW7ojmwsmB3bH2z6w68fTtkxXjxlrnaTzQ
# DATA //2vu3ug1+Fkw0RcgsUDPmFcTflKHiqkzV0qGDN7eeBNFuR/xkGCfXIz0Cejor0fCXhUDoYgEjQMpNugxZ++JXLZfRG6yj/t2lUe
# DATA xMO514PZB2idbFiDj+9RFU3AZQPOmD55HkwOmBE6GPwkwP4cZfEpGithPB5NojHOG6CmwFJBSP3TRSRsNWBBZGIVaUDNCH0FXSVX
# DATA jEs1UB4ESkTTBoHmilT3vfdiHXvUnEI8+1AxwTgRVUY46JgHcd2wivjnabSDXg5yFyfO7UJplwilucjZSxI5u6he93PB7pjbf7ld
# DATA tlvm3ORI59iqSYjyiINaG5W7n1MWyBeINO08bmh73+N1qHiv9pIr1/JeSyO6SdF7teTqNsOOLcEXTIIqXs1QYnMwqSSxI2GDPIlN
# DATA 4CILMinVPhUQnkCU29D8ZQ1d8hapyJeCFpCSwc4IKUJa5MJeYzWKn5ttMuPTvBQX+HuIdE2PIBooAuPC22OowC1mQS18ozizDgyd
# DATA KGB1RipqM4l6HDMhxDqX1sK8B+jbw0Zc8G0e5+xBNrNJZfF2VXCiTrMOL9yFurZQw5WXCTzaSTj46ODjzvDRtjW3DuvWYZ8SNW4E
# DATA qdezDvuu6H7aTNGZ4uGzUaq4CZVw3vsD8+Jjg7llTvVTJq+tbl1ZL8wWkrLlsU1ri/byhr1as+n+QqC9sJSw6alc+DcX0970RDFM
# DATA WQyzbnquGD0rRgU3rpzmWoE3WSGnMKdBNGB7kIWmV+9o+krVLOpe6JfLnlPRElfnTLXSeXERHIfMtf6ejag8rXtPg7qNqSRkpl+9
# DATA g4o4byqYLHMd6MWVEMdC05yVUGcY6VOFVOOx/ZZwpv2JzDgZgod6JmVEJKn/mNWqBUMFSo2ewXNv6IEEY4vtnj1FEMITAAPZ1VMf
# DATA AYnL2CPrjgMJLfO+csoJiLuxQKOeuB2vNlw2b1wfNM5sLdtbCB1PPUZRSxda+HwN8G8OSrbEAZkKKZ7ktAH/uxLx+/r0T/TvH0+/
# DATA hAzflx6+sSzf19D6+9PpFxDlW1UH/J+nf2bFv9+pu788/cpjocDfnv7h7P88/f3p52c/p2f/oBL9SkkIfnX2C1yj374++8yjL1Ak
# DATA FCFAKBMiD/IcBAtZN/DPTgzwRUD9ubF7GJ4QduBJ9CwAda0SAcCoPhmCPqIHyi4tA0IDH1Zl7ytZ3bjHmgdqeO7pQUuP2YsZvwZd
# DATA iNMjkNGX+Ek4X8y2SgDeB9WFN1ik2OxC/dkJAObwvh4lblr/b7VZrk/9jxEWK6xkt+bsrahnfjtchrMoJLSh739TXfDAMgQJ7Ti5
# DATA YhlAZg9jSejFnP2/OqNFXcwpAe7ahFcvBUhjDRbBqc9PoyEGHRaDZxFnbJdL4kfg0An57LJAeQBWWCENbv05tjAsmPpffkzV5hO9
# DATA 90QbmoRUCYmzxg2mcdHRdEUWcHez3Ix1VjresxIH3L0wTiTQIYSrQwhaGvBSwODlCALeGCi4BkywEyS4MCK4WUAgJlqsDgMDnpte
# DATA dR2SgFap1fLXhixqcTEOXzxcekdJMFgESvQvzVYfQGOYX2NjqcH8osRSNn1iaf6YQ09Ya2NaxHQW9uH5DRTbSRzQ+HVm5qYCp7KP
# DATA jipwCPkyNsByPCzDOHmcJRuqeGCxxfHZQJADYnSsgKfyoLTVUPxZQpdSXktVra3gmywScmb5RlN9Fe+9EAJyckE27T1YAIYk8eJo
# DATA 5C2m1ExzOcPOL06djKCTEXQygtcoI7izG9ppknRRQH2jc4TLTBGucobgVAWdqqBTFXSqgk5V0KkKOlVBpyroVAWdqqBTFXSqgk5V
# DATA 0KkKOlVBpyroVAWdqqBTFXSqgk5V0KkKOlVBpyroVAWdqqBTFXSqgs+NqmDYDgfD2iVVBWsdP2wEL5CqYHEFeidNwbx4Xrdhiee1
# DATA q0Y8r52v10E/bAyGa9T3Wr6tvtfI1Pda3Y11mzXMpFbteH6t7dVqDa/T9rrNcq3pe7VGjdqLrvptr9MpyPK1W91Or7NOli+XZd6H
# DATA uZpfeqEleVhrm/w28wKT1bDVb6953vf97Pl6NZNM7Oz2fF1eqeqr6Wf1tdvzjaaV/7pV3zu+v9mxJB8b9fZF319r2e1dy/Jf3zH/
# DATA tr1I2/Ljjd0eb7Xt4ttijztWvzyiit/qXvT9+dqr7vD6i4hESifRIpEyllkikf12MGjX8iKR5hEjEulX671mNycS6fca7VYzE4ns
# DATA VwfVwdCIRDb6rU6nkYlEDmuDVmd47SKRU4zn5fThMlvnkCOUx+EVrDv4VqhDYy7GD+a1GhHmoI+8jGYzmNav2cOiKtxOpgLuojy+
# DATA t1Kx79QoZzfFylxG9aKH0kWUFtT3qCp5vGutVVqWqqFnV4u6zdO7WvJ1o2et2CefC7QWBB237FBQ+xGkHOWUfpiEByC93KzSaOqh
# DATA VCjuFuhXbOTS1vbiYIppMsGDK2Yi8MnfpaY4BacC6VQgnQqkU4F0KpBOBdKpQDoVSKcC6VQgnQqkU4F8yVQgV0UcJ8HRXUA9GtVx
# DATA xoyKfFu+6pMsqAQlufiuzSiAXnWLniZbeAsbIvdq+7c+fuU/flNhxcP7a3kG+Jk9ST+YyWEDvJGS2Tfp+Ejn3z+XdF5Hj+fjS5Ng
# DATA uhgGzNMvp7rkPCJ155kcfcOhqkAkF8JHdCMf/iQ4kJJryykk5s7ouNP37vT9Oafv1xzhcmfx3Vn8pzmLv5GP81rP6AsjYswHkbPj
# DATA 3uJWXjX8nM+ePuYmuDrF24FG1WRhyAdkFercm0z2lUqi7qFTDoBkhH46CTOsmQuG0bLdzDNJTqKprHtVFeskrwIpvknst+FfN+sp
# DATA Gqdsm8pF820lYrJuXzO595vrMu9bWe/kMl6tNDdn3fh7O+v6orKjvUF4lIQ0VT+nBFZapgT2NVOC1trqr9u1X/O3VP5Ghk7dS2DR
# DATA MkC8qOyclsdlPUS6M5HerI+452Af5k3z9V2GXhXhyHpvmXVy+wYm2Rf6fGnuMJ3LUCJPijyjMYksDb65txQpx9y4pHkHmL9Cp0bj
# DATA CIFABRAx35sJbBhEmPvxY+AQZkqNk2Apjkeak31/qok1jhYBeZx5GDI1uCK2+JQGOIJfOFqvSEHW5GgHAs9v3oH1gld0yNoh63OQ
# DATA dQE0OVTtUHUOVW/WVnqemK/yvSAw9WXIr34I/T3DdoRV7IzriPlkEBIvGf4mkS4OJ1E6Ywoa70OjrsLgnXlzQkTmTkJWZi15es8G
# DATA vFI4wzJ+Qo/AfoqIOq/guEJ2Ze4j1/9WpKiPRnES/TQ2lDeKwT/w0mAIfZ0wIVDEFEymVdJZnDGkM0URk0apWUQYpEv2vKN4EoKU
# DATA h2cThPtKopMhVDy4l7w1OdYIEIIHq5RqC6sIig0cWxU2TBly2GYQ6ry/A2Ke/ACIrROKtQd6kNmAaDDRYhowsCG7qnivRdMYNkTP
# DATA aJldDQSm4aM5A0leUkEFqXE0ThG2UiOsgkBiAhN+mSUUug5MrC3bX9nCCOP4SJfwA5xolnYTs8rN2SIsyIL9I8rIiozuglB4jZeK
# DATA LZ9H/PShWFrmN/SmSKF/TZn/dQiqdi6EZiRl0VOWC/P4LBjktlG983Rbod4XOi/pFeFSUWbBU88mPIRJGYUVTOhne1l7cAAwA6fB
# DATA 3BCGZf6I6oIMlsooE07Fp0RVhl2uY+wvYVPGEZrENuhlitg45+YRJTAncBgNoAZb8d6IuUvC/RlmMpDAKcA4xOCXWLlZUUBiZHUu
# DATA 76vJSy9Qjb2wGPTNeorRJDVXxEks5YIm2VeTs/zz/GN+6qUXp3LTqipPgdR4lo1lrFgglpuJ2iua/ad6X80oT4yDpZIOz0OVlEbC
# DATA q32nzy6U5XoG0UTGn6t9A7Yp3ntP+w6UaRZO+9H4at/Ce7jf1D1IL6HZI+jVvq8pAhbD0OwZoo7HWHJKvS3/rtuL8bVp0H7z5ldO
# DATA idZNrXanDHYTqW/8ROqi0rPPF4Ww2dN7HRqmxcq+cgXTNUzH5+uXjnMKCsIBzGHIPK/wFnnd54tH+UWkEN1RbsHLbSzXIDyjW5V6
# DATA MZONysrkOJv2lrwjMDRncxrMwrwAE2BstTLz0D5NgW3+WGFtxaQpnRdmpVk0oRBJ0PhbCHRzVkvo5Tg8n0gaNjkJZlrIYac2WNOi
# DATA 7ychR9RzbNhpmKZaq/Algm6ZwlUveBgmOXmrfzn9AqpTZ5+d/klpUP2eZa4+P/s/WK7qf3tnfw+ZqdPfropb/TPUqliQCjpWn539
# DATA o3f6u7Nfnf759IuzX1KiX5a803+jW/5I33+O797p1yY1qGZtFrz6OXSt6L9O0+pFULIlG8bzCDaQgTEFdsByz+IiCG1F7AkGCE2A
# DATA rlwNTpiTSUhjykELHpeGSphnIJdijHGyv1Y08mjkSDnStVXC6jVsoEU/CTFYOAErG4DKIHDT6lXFFrk+7SpQQg8K710rWcUmZm58
# DATA gw3uesSqyOvN1KZfWCk2CceDYMn7CMk+HoZOsOq8drtynarX0A24BWZhgrOizFiP43hDFtiW05ceYXdwmahVEGsLnl7vB1n+URIO
# DATA ohDRaGgU0JgaJoh2ZcspalyMpgSHFlLD3mSRyngmMGwpqt79aBauqFjtYqmb8Uyh6z0r9apdCuF0qxwKuDQK0DJVl3D+L0Xk6YYc
# DATA /5X7/Z3c/q5e/6acvhhjvvTGyT+rznId6lP5InqjcDwDOiHgAQlmk7mswMloOR9NsCIrRT8QVwuid5xwmfMHSEujWmR1lAZMqBm9
# DATA TQA/OCY/merqSITajLceYE02WTCXIuV/EhldoO3aU2p3BCJMIZaoQz7TJY6Yc7/BmUuIwwIELE/EviAVCFFG/x/k4AXvA9SbKJQU
# DATA EL+ECRQgNUX/YE8FcJ5eI1/MY9BD9VmpywlMOYEpJzB1fQJT5/mRneYyu0PdG0TtlwHtV4PZnZKUU5JySlJOScopSTklKack5ZSk
# DATA nJKUU5JySlJOScopSTklKack5ZSknJKUU5JySlJOScopSTklKack5ZSknJKUU5JySlJOSeq5UZJq1Rstv31JJanhcNgc9F8gJan8
# DATA yvNOOlJ2pfgtr97ufFpulGudjldrNsp+1ae/Na9G/zS6Hn3N11A/7PTqzVU9qG7b86H6VPdq1c6kXPPpn4b6WhCCokqu9nvrhKBq
# DATA XUmYyh+R49bSR3VLeqnebFlNr3SQRJQoL1wVNoKwGa5ktNGueX6Hit30anV/Uu+Ua42m+raSz7DXG67NZ33VvqpNr9FsjlrV2ru1
# DATA hu81OrVRU/PFWRpYzYYfrkty1WJbDcppvfajbmNS9fxmmf6pdSY+vYaapYPPZb9DX1Z/KLy002nV/f6Wl15E6kh6iJY6ks5mSR31
# DATA qu2aP8hLHQ35f7bUEX0NhtWc1NGwNhj2apnUUbtHVRUYqaNB0G92m5nUUafRrNaa1y51xDtMygw9bC0hldn87LMGT+jJf6mb25MB
# DATA W9NIZgbbRH7Yc2Vv3kF9KBeEa5kgnCy9rQoUWWmvBuTZw8q2OXoofLirOJFGGn4xAe8C/nrLY9ud90YRIqsF7VigJxB6c3kKjdtG
# DATA q7ZV0+brZ3NxnJKQUxJySkJOScgpCTklIack5JSEnJKQUxJySkJOSeilVxIaKh0hPnpFBS6d3B1+Vy6NlgNZPYTYD4GbUmp+SgNG
# DATA lHx1aa4uQxqR1WWtPvQW0mUFoeEtqqEj1gf6iHIoF0/yQkTq9weUPP+crv357SlIkQAW6H1833LtfR/G82As5/v4rneD+ajCcYO9
# DATA 4a2TW+mtpbrZ1hnKTrK4o9LuqHT+qLR1rskdmHYHpjdT+T0HB6lxJnWYmXmw9AL8nqM3nzPzidgzWsBQhMNuSvgZtHnjcXyy/azv
# DATA JHrEx49nSRwP9flj8Iybjkr+F1tRFkmYPgW3OXnEZImizKlKUD593PK+ly5mGFTDgerRUWqUjwjZKGGjhBwerBN0euNojkWcmCYP
# DATA KTNhi5BJP1lMeofghommfB47NYeqhwj2HvP53Y8Qws0xmCTM6S4M2mk/jvmJ/mIGmm0517yNQft1YIhkKfvoPHZRWdGGIFkHCyCS
# DATA 5FadhuEg1cOZlDedJwKXqR1H8XjAZ12RcyoszYGZDhytMsRvR5Tl8ZKJwk21mbYTZh2mScepdM2KzmXARG4cz1F0utSLT8ZeME5j
# DATA Phi8lSL8LTJv7jpybJveGiZW4zFhc4/RJleXvjlK9Sn6E9gihmcm9xnjfC/G8YrHjOrZSN7HhpQQ9OjRmE/m4mx8WvFeZ7Zmtl1P
# DATA C9TAHCjzSBWlDQbYCMRpmWOIitU/mJ9H6s41x3k+IUdieAWxHRXn3z0cpcHLqOsEE34dOTpuHUUJ31/MpXGxrWamTgMLT7w5740r
# DATA 40ipcMEsfgqaehbHSQ2j+UNJT+IrnCJBw7FdJZE5zx0kk8vxmr8mRNSoOur8FyY2Rye8ambzD1D5aLwhgtMyOl0DoXmmbSmER2gK
# DATA BqJexkdwDZzmhpmRQc1U9T0Ms/B510Bxfp+HfYOVFJvEzTGBf3MOcmeJuBmFm1HkZxRFk3LTCjet2Hn6sHH6cX3TigeoikwOR7Kj
# DATA pxTPPTfgTUiUSiCNLnPky9s7Ok8WUz9gBixzIVPnqF5GkLS6WdYzC+3RLd/XX7y9b5+XWftBk+HcxUzFs7Muz42mleXurgqqHG9k
# DATA hZLxfIdcqtsziVf1PQepVrJmV2Y9r5C6JWsS9KSfc1HJHTKpHzS5NBcyXFtpn5dRf1tGNwqhyvwV3srqaS+uGqp0tSjNkx0ZztK3
# DATA aGyh3uEdmbl4yWt1vu0Zu/UmBKlTr95Q95wgPk2zfJpIh0cJBkp+SktmYfotull8Iw9H/FXxsMnM1IicRsxWG/XNUIc3ho9kzURP
# DATA GbAMhkk90ipQmTE9lzWWaQLbVLTK5GlZhcCkP5uWSO7U6YNQs6DtoHL6zcHeTn3HYe/t0XwHtL+RQPuiKjvPmAiVdwBnG2RXAagt
# DATA QsOkg4GOYBu+UCnCZhWaZ0qf+kLQCvJ/r1jTqED0etWKRitUuWv1jHYgr7X2UWcUtvgWgrgyDoYlo6DDKGuRjhTAKtgpdopLy6rd
# DATA 4ndG9XtvJRHWbbBLkaOIdAka9dEjYBiO/st5LlY7jPJwhyaQmAWG65ZdFKumEJkKP6k6yMBbuBTkyQMYmpZaEVWDWkx27Xw/wJoV
# DATA ck74rpBzod01iyqUO16/MH1COEb1sozSIMVxMmzPtlaLmD6Vl55wFnFLhtHtd8wtH2ubxqz+y/l9gJUgtUCnp89hnhw1yC/s8ZLJ
# DATA 2Kz6UR6V+CRWILAItjmj9LJ19frScHdaykEE3PrQ4bG0g/7p9IvTP5x+ffaz0y8h+nP6+7NfsagP1IN+xho+n9FvUBf69ap40MrD
# DATA p386+xXkhn52+uezz04/P/0d/fhL1iD6quTRpy9OvyrTE18iaY/v+ZruoXeItNBGMSFKHW/5nN5ANzpBoecfUf8Q/GW8TsyjiVIL
# DATA W5ZkQRCXZKBVu1OT8Aj6y5rOWRb+lb0a554waXNOZZpG460aQq+PAmE1sCjDnY6Qha7VkHDTSkLr2uX61IR4Q8AonpkbP1IX1msK
# DATA DaNsmH4rmptI8BWrCYmoMeMFiRVZij4vu47QLi125WpC9z0RXocQeHm+6IWm5SWCH2EP7cSTneAV792YLGBqhBCpEY/B9w5KD6wR
# DATA MIcHYFmgNrsE+DyWTR8JwocT1mOUYB2DLxFrBElsUTxou0luBjFr+tmzkg7aXgQnGuQ8/UU8vdYJuqSDfzlCZzfl3K/Ft+/k2i/m
# DATA 2a/fsYtZrtZAttH15nrLdQgFZSUDiRYlkK7meY6IGzZr6s1/Or8LU3Y+5MRyIroBoQAT8e+sb4IlMFZbUVtC+S2TYEqlS025pbQm
# DATA eZEZmsxoCJvOd5INAr6a4yA/6oFSGiY02mVOP5Llfr2whWSYTI5FjIwCUBJKVRlJ5KUIKpcsTx9D5iceinQxXkSG6D2Yo9gRRzyi
# DATA oUe96qGooZzQQIE9g+iDvMEgQd3pgKhTD3LqQU496BrVg3bzKTuKmp+PeW8YvF8Guz8tdHfaQU47yGkHOe0gpx3ktIOcdpDTDnLa
# DATA QU47yGkHOe0gpx3ktIOcdpDTDnLaQU47yGkHOe0gpx3ktIOcdpDTDnLaQU47yGkHOe2g50Y7KKwOq0P/ktpBtU6936y+QNpBq+vO
# DATA O+kHHZki8y7CvNbMoBkOhtVNWjP37vSjBPhfhH18KYgS9mkzSQPTG9RqSmEod3ur2jjndkvnh9L26B6PfivXuvS3Sv92m9+n6+Na
# DATA t0rXWp5fa9C1VrndLfsNf9TovutDsKjdGbUbk1q9WW40R611OWn4mzKuBIxuH+UMqOHXkBl6w6Rc86rHItGzpRrDYa/bWi+RVF0x
# DATA T8pz06+OWo3quyh1o9s8blQnjWqj3KjSp6IEUTdo91rrkvYvrgYkNq/VgKT7WGpAVIx+u55XA6q1651G11YD8quNTnOQUwPyO816
# DATA K8jUgHrDQWMwMGpAzXq71wkzNaDhsD/s9K9bDUiBkvWBD13WAtZSnggb18rbUYhHN8PtZPcWhX/MRGndpEiH0TDXLTUqDdb/8Vn/
# DATA Z3U9qpXPlAY31jAt2IULQjUeJOUjTI2hZ1EdhEcla+3d/uz53dmj0rfq1Wa71eOw335pc0rdCyals5zOwv5FVYk05kX0cAVSWSty
# DATA mxfH1VK4xITLKf0wCQ8GQfJws/ZQVsMlO+ubMUcB9ooNMXZySkJOScgpCTklIack5JSEnJKQUxJySkJOScgpCTkloZdWSUgp/Xxo
# DATA HevKznPnz3EVZXhEN0hOeVMdaXUh7AhAN4I6T39SYTGf1+MJE6CvHPLm421YShK2qgAHVeKpOr6mCWnzB8Wkj8pETp+0cGec3Rnn
# DATA 3FEbd9TZHXW+5FHnjeSD13ME+q2IuS74LC2HIIunZ/VR6OeNbuMm+LiVc4HpkL0qynCUcq8/OY+i2TxrBqzsiiFp7qzl5m7aJM21
# DATA WjVP09zcQnXNzg+ULmr04gt3BMsaFmW5JyO41g/diXkwtSmkW7zc8wGNfUpeiO3kzu1YkQSueaLF1UW+xbvtzZPwIXNFnvtYk19k
# DATA w4AJAA3TJ+efvS2l2YGo+k1tnzBZDyb74rJUvxsG6QKk0ThY2w+SjKD6wVwo+WgkieO53CDHmkHrExyB7BnxqBPyWRXvh+zcxuEx
# DATA GQ0GQAyqE5U2d2MlThMnhngoiQlOVrwPeAFAoJE8wHyLitiP3MkSDU0NEc1z9NUQ08od25dzpF6ywBlvHLkOcMAeHI7Gn4M/kBAb
# DATA 2Sw3fkqzs0U6C4X/kBmzg+liCEecYC4lCUIXaRANh7iy6DGfegQ/TYmx7M46rKdICKgI850Jrr8p53wdvbWDrxZ8dXj1pcCrF+W2
# DATA fsaUPbyunS3Abue2vk/eiEEjA0jGsWlGRcE6CukWjuubJvt5IfguroPWetWur5zaei2n02XprbNFfw3HBFEo7BNCWZRtLiO1Zviz
# DATA JEgjgpq8FESvq3ivCW8QzZKErCYMpoAoH4FESOheUjg3lhkVBUc2N8AoQl2RJn4mDBcT5iFQ95DeoBVDLmY4P9BELIbVyYTDXy7G
# DATA k1zNODDkwFBhTHXRPBfNy4+dG1HUMyY0ZD1gCBfH47Hw7BcFu1U/CdKMwq/ivSU63YyS1tHz5bj8ZkncDwdQ4xYqujj5dBFKLOdp
# DATA 9LnvR0bU2ajxzsmDak3ASTQXqWnxpB5zuXAOFtzJj4LFEXnND8gNa7XAEicgsESWe5S8AwaMYDhEUIxDJVnI0/jpt6fw93PRr10o
# DATA tYhw0gsHIEEbhL2EPLKoIrMLZRJA7FDaKmUt3j+jZxQ54IBMAXFQ5hRU0CDV6ALMcYjXJBIsVeTThAEG47AXJBXvHeAnZJOMlCo3
# DATA UEJggwADDCQRemMhXhsxMd46IkP+mFqshRKSTaF6/Sk1fDQEz9skxNpf1N8qRj5iVms2nukcERyOIpsifwRRjng49I7IZekiyj5J
# DATA b7ygSu0HYGxkO4a8enASLCUwpfOp2jDVYR2uPvYDlIzKOdVLKgzciC8xC/ehojUEFWbCJwuU4RpzzglrzGE/rDfi9SgD4caosyo1
# DATA exrxLaAJZ33wjKgahFOmZxGMianwEZRJmP4pGtPPJR2H4gJkYjv9IEmWzNx4n+os4LidSkgU5kU8Tuv4HAdMyZdV0nthxKWSOLFi
# DATA v0RI7iiOB1a4Xd4aU0cjbziUvpZvwsuJfaMvL5n1kcaYVy8s9o28XbXYt+DySDq44i+MphCODwfXIPr9GjTvFV2o2jpyDRrfHxVY
# DATA SK/lTSzu/Q66howx5NdkW04qijlX+zY+BfSRUUnECtEsiBLvIaLFwWrprlNR/Jsx1bHEZeIgGRwhtm7Ly/y/SkbmaxZ1gTrMF97p
# DATA l6f/evbZ2a9W9WT+he77/elvRfKF72LlF6jCfH36R/r4OWvJfFnyjL7Ml6d/OP0ccjVf4qeyfupLj75+rpOi2+iFPz/7hRKXoXyc
# DATA /b3HGjO/hTYNVGicqMwLINM41ZpdK7G4WRhDAlp57rkQTL+u52sS9zjibdtwcko0jLl7mV44U+4yjo+yp13hYjrYqjJzn2/J3uw0
# DATA ZnKzOTMy3LTKzGq7XJ/GDBfQ3PU9EIlTXY+HxfsG4H42gl7Y7ztPguVVSstQH0gJYydCYE4zDaAxnomhIZy4zPamunJVGTMIDSKC
# DATA 8XxiT6AOwVc8BZL76JHHduF9wNsDJGx7hP2R6zaVi/YhONo10zfabBrOmdMcez/Ih6crGjLbLG8zTlnpQ89KP2Zb9p16jHPpT+XS
# DATA tZzMpTz5yxGTvTkvfg1OfCcfvqMLv24PLrZYLHa2bfIZ9pjrkJQpFjRTljGcE1nOqTbDQEnMIPzGdAOIdE2pSVNZrUUxjH6GuFVI
# DATA TxxHCcvFoLG0rAyVPEhxEUfGjaIwVkPFsV5ARGYJtMWxXUnxSLaZYZpAH3tjibgdJSGfB5Bq11vdVGydvD+oEPj7uXokh/D/XCWJ
# DATA hRnyMiNh4sRinFiME4u5RrGYc3zGbpLw5yLbG4Xnl9Kpfipw7vRhnD6M04dx+jBOH8bpwzh9GKcP4/RhnD6M04dx+jBOH8bpwzh9
# DATA GKcP4/RhnD6M04dx+jBOH8bpwzh9GKcP4/RhnD6M04dx+jDPjT5Mq93oNaqX1IcZDof+YPgC6cMU15x3Uoexq6Ve9WrN9qjerh/7
# DATA 3cb36Xu+RnrtdrsxWK3Opu/VOlWq0Pax32h9n77nnyPb7PSULgu3pbSVNNxSdFj8HK9Eo5tv40ajkJFe2G0XE/T9+mUTHFS7fru1
# DATA kmDHv9oc1hu1q81hQ0zn6nJoNwq15RXUodUoF0xwQytbjXIlObQb5UpyaDfKleTQbpS6JH51PeWCCZ7fU64kh3ajXEkO7Ua5khzm
# DATA GqXZuNqecsEEz+8pV5LDXKNcRQ5zjXIVOWz6Vl/u5lu5Vi+kqC4kqvaLzr8V1gtSXK1uI2isFUtbJzrWbNYt0TFJPzGSYBZI0amu
# DATA 6Kf5zadLoNnpWgk0uxdPIFeEbuspi7BbAhfRMxOMpvXMBO5ZemZBo9Woh3k9syH/z9Yzo6/dcJjTMws7g6A3yPTM2r1Wq9kyemaD
# DATA Vr8WdDI9s06/EfjXrmemoh5qQ4OZCUkwnrAkByis6IVepDbzsw6vVK5Z9M+nXNQx+15IIDYKSpKTwl6UNcnZgUhe5MmnrtZ9z8+G
# DATA mb6s3yWnb6fJ8VG421JRc5fFaSvV4qqzHTPRNpIPO/sykV9ZPazVrUVidW/Nz0dhtLnyHstRMIhPeCEGK25VT9ucVbddDljwrNjM
# DATA 5jbsp9OTWFXb1c0aaHadnhPRsGqrYJM8WfadEJoTQnNCaE4IzQmhOSE0J4TmhNCcEJoTQnNCaE4I7eUWQnusrDuihrurpMzwmQpd
# DATA 4iKpizi6h4qQ24V18y4NbGQzezCt6G71MLrDTxxGt27tP8ZFvu0wGu6dRFNCV4TDlrN5/CpA/AcQxZj8iNPZf6x70OwuC62xEMhe
# DATA w+82uq22323d5iztf5f/qCz07gID/pBm73VfBt7a/uEgfizvKL5ir7d/+IRpM/d6P65+cu8uvWv/UCjfcOHbnPSt2uGTkMC64oKz
# DATA 8iL6b5zgnsrHPt2t2EdnC/J6ath7ItmDcdxVP/8kjqZ7PFpRDUIfDp3hlvpRFmj39oJSj5ojuNUrEXrMkLwq7Ti6uxHNjiM0zDiy
# DATA DfKudA9qN3qTlI1mjngtY3yZEeAAOfr9DFsJpoO9cbR/KHWU/51XpWnirobie7Xqfv4GuGCVn9dxb0VOT5OxPdGSdebop2NWccwq
# DATA q8wq5jCwY1dx7CoXZFfZSIp9DawrH4COSzOAjGPm+2DOLkO88myJvG5CnY6hAF2VSJAXD7kw58jSqYeyEUl9z7HJrijS1SxBupYt
# DATA R1fbIkbH8AWmjw+Yf6ApCmJ06p5MjE4/tKIR15KkHglE2qwlxz7pTUTXz7uzJmzAhEDPu5EZdj88Ccc0iJ5zr19V904JAhfu3V26
# DATA js0bvZxb9IVVrfsrrdEg/igl9BAODNWeodchkGVocQS+F6l2WEluN9oeJrHx0niRQMt3KHIq4N8W1AgOh0yfTqIWBBKnisaHirj0
# DATA 1KF7QxZD71xhixnV79n8P1SmOjXMWDcKIzK7Nq2NuqoFxjupzX0TGEMyX+JApwOdq6AzQxcOdTrUmZ6LJ58Z198DlhriTHKIG5Kj
# DATA MH8DOo0g2STqJ7FFgbdghKr47wLqXdM+1C1Wue+MU8x6lHKGWqSEqeT68WQSJv1I+0BGrkmIlRZsXNiZ+49LNrv3QKJVvSViZiF2
# DATA mcCNGgEl0f4lZ4q9FGv4t9R5t1WIqsKzsET+pMCpwhz6xwwAmSt88BnSaSGno/Inyw1COKgzvxZ7mpgvdILU5zzytO4wA6X91Aqw
# DATA Q9AUfQFaU3JftA0HanD+BgO4TXf1YyhuUHc55ptfz75ufoaNCHe/jw9b0KU4Zo3wJIRqQxI4iS3wLtfC2PMhHVod7cwkHWhQMtod
# DATA HLGW1R1Vl3ZdFOSAeDeM6ecSDGZrShZ8u/+fn/1fLVOKYrZVzSoopqgqyUCS+VLAGOE79kzQ5NFIkp0QTfvKwF0Dni969wcDUOPR
# DATA 06IF1EdnI+vniSLrJ0N7BQ8y/BPvyIooWjEZ2JTeUvFeC6aZKuB0IJNS+ektKMLgJfUqOVmjEqSPnVyqXgvWc4nqbWyu3pwtSi0D
# DATA LwuGp4LMg7Gu5/usJ0NOYlaSWtMTa661AJsA5tEktEXZZuMFz55pfrkQRM8KSCqi792PJqirIaG1dASxKobeuFTz8XUWpwzRK96b
# DATA EF/EawZR2l+kaCBOSRYlr6KWTX+7aP1urlvVc3WtYsSnoXeOD7pO38DensCr/8dv6tBKGlCdYPFgCj3zE8gHkW0tqO6oLWSKn3o1
# DATA atAughay/tIPaQ5S8d6nIZum3vfFsMV8oQDFOkl8XtFDeOPQe82+A2cIJVzCM2m1yavifZ++hmzI1P5XZsiXruLtI0Sumj8iR0uT
# DATA DEoi0XVs4OyQOn5Z+JwyLTBwB5J9wZhmUoey4pPKWCB3w0gRpwmU9DgmhPLge+AuxcnAlHlLA5NIMNWiVCV5Gf2GJRTJG1f6USSU
# DATA p9AjO45i6iHq4UBGnudj8GhdaPD460XEK5/aeetGkAom+yUfB8NmA2QMpIGRTIdQ7V46jmZUn9w5eGyB0BlPb3rMb6ojgmBQhVcX
# DATA JlYemryjcC5Nx1WIhcQ0noS4cLQIeeDA09FUJio0Ls2vZPi4fuf3OvslaCJFxrTNsChhjflJLAOyVC1G41QkNIUoOYwS8m4nSEXb
# DATA MdPYRobhl6br6PqJ6vmEBZnVGe+koQmnFWm0PlaTO0obT0xiLOTy3AEjBctOyPACzFqs3DxckWVjG66YK1JZ96iDqQVeTSQs/lug
# DATA ogVfqbuNuONJo1TO03r6JoRcstmWC7m4kMsaBQUXZfnmR1k2BlCeK0WF3FGBVU85trUWvHE0xxFnZkJhSUyoWCpvwiGY7EE+T8IV
# DATA +6wlGJ5nrvLz9JOsgx+yKslHX+7doYG02N/00ffc8bqOnOWzzuXLhWAsw2FRTmLlSLr0334M65C3Lad9nRXF8pjF3Wwye26PNcIc
# DATA 1nP8hcujVmJG/r0HjMmNiUAEOZguzarV9+MTyCEvle286vGFBaJThKpe9V6n+0MaTAGGAEIyJPwqJmHRhA1ump7I7GGOjXYeLx0z
# DATA /36kFF21NhXEaAPCZtDHBXcZAa9e/Chc0YvKW8tbEQtmcgCSqmPRn1MhpdlfhiUnW+cyZj1uW+Xyn1mW8n9BcvLs1x4UKU9/d/rV
# DATA 6eerCpeFO/+cCV7i/pJ39jO69iX99+vTr7yzX579/PQLPIF7v8TtfxAJTLr969Pfnf03iFd69OEzuu2PcqvTsXwBIJuXctw/UQcQ
# DATA zViPQvPknEeCiie75b10IRNW2ZDPurXyIHdg+Ax2JhwRmMo0aogJK3c4xMmwtDDizfNbVCxfExowkcpwEpZ5CCed/qYFLAtNcn3q
# DATA lcABx9ZwrwyPVdDlp+ITygTNEx8ok4QJThERu1JBS94tMQpSjtdA+kcFyhWCcaKWu7bglctb3gcuPRKsYrSjSzxsDhBg0wJBZswS
# DATA oP1GNBxGfWzIx7Zl2XETag1wfes0pDTo50TC/SuKljvZ4GZYku9dz0rXcqdCOIFL5+ufwtdrecuLu/iXJEJzQ+79qr37Ts79wr79
# DATA xly7mGWuGjKZy2fWb65D5DJXRkzJg3zBsK1UCoBkJ7O5uMJZgqEHOnWjoBfxwt881a1GTxwdYYHlIZlBKvN4smO1zI3ptnhm44HH
# DATA ERkklr9E4S8F41+yq8QlqtFoAmLaQPkf01CPM2xYA1HSjjr3vO11RVZSWVI5BxZkQYhzyRQpSAV1iArAymdanoVJmVEdtcBiwqPs
# DATA oQUTcCOyXCbAthE2OA1Mp4HpNDCvRQNzZwez00zmAnj45qD9ZZD9FQF7J47pxDGdOKYTx3TimE4c04ljOnFMJ47pxDGdOKYTx3Ti
# DATA mE4c04ljOnFMJ47pxDGdOKYTx3TimE4c04ljOnFMJ47pxDGdOKYTx3xuxDH9Vj1kza1LimN2w+4LJI6ZW3neSRnTknqrNTOVxXpe
# DATA VaxdqPC6/C41npcsa3Ra1faaCofsZssfNRqTcqPh1TojkTqzhMeKamSZ8Fh9RfStauW1IKm2ktdqa1Nee71Wpxms5NX3Ka+d1lXl
# DATA tWvltd3ZmlclZrc2r41eh3/N57Veq3o+2e/V5LXeuRIbaPc7raC2ktdG9SptoNG+EhsYtINBa9VeG92rtIFm60psoN3q9Nq9lbw2
# DATA O09vA1ZylFqj1R616tXjWuv7nYI8Lg2o/eblROxoLNUidjIsWyJ2jRYNG50dROwGw2ZexK4RNgbVTMSu2W41200jYtfv9MNePxOx
# DATA q3ebnbZ/7SJ22ENVltUN7V0bln6dpVbXYcyZ3X8xXbpi0LWeLbW2JOjKKfM5ld1iqa1tsVQ9J8wSXV2VUbFmPc3AREFNubrNFXU4
# DATA xNSw4CT/qfPvRhcumpJNeR1RhhNjaOTV6ZTVrFPZu5xinKwYqEXctU1gQnvFeMFGsTmrBbZg01WLcfpyTl/O6cs5fTmnL+f05Zy+
# DATA nNOXc/pyTl/O6cs5fTmnL2f05Zi9UUnJccyTCv1d+cqH9+jrbf2rCM0x2Pz4lTfV8b+BOQmJw3qsZMaabP0wGu9x6qysJvyZaeVj
# DATA +t/0/hy3SbLqByXApr6xOIxOd0ATbo9P8KxJ/HYxFU7GejRlj2DkzhwPojtov/mgvTtg/w0+YH9R9sPn5uB9FtjazobIJG98mnVK
# DATA HoqQBQiWR/R9Gxfisz2n/4KdWD2PfScLVF4HN2KBheCKiRGLPA7nsCLeVwI9TIZAtUp9KOXEDLXQ+wtEY3gHg3e0gChYL2RtsMBi
# DATA /QbvAU3W4ae9t+hqDJJ7zX4oNFEs0aDYFchuY03gLCfK2dQVeQOqn8+U4xx6TwwCT8PmwkczmVYoluki6+FWJqVCl0P02ha/YNbt
# DATA BzF5upE6rS6bXzX59nsB6BYNTX8SngQJDtQrQtGTYCxH8wNloN4YBWGdBA6gR0EixBSS+fx56HnAJKk/WMxRJHMIushRvppHXctG
# DATA tWEqLcEqNjxAYBOGhy+DMDBU6kHKLA2KWCtgeRo+rR7Nt2TvbajeXCBzGEVMxiwiDW1IIMBMqfGDRAkYxONU6TEaNR1OJnnonWAU
# DATA 4vzitP2WTL4vr1lTiS/RiXU7FYeRHUYuYuSCVTlaKkdLdRl0vBGNXxtd1fci7gMMEgJF9KQZbKjGHlrcVTfMiXgT4sAS3GERHKDH
# DATA JETNgaVyuzywfsyMTuZCpnDbqJ4nEVyvCpDdQSVYok6Q7DUBJr7EISG8/JwM6+dNhs2FLMPN9RmWPKos14pZrm7OM4fGbNOFae3x
# DATA i29LZGr/3GrOqzDr71me/bV5bl42yzpgRje8uz7mdk6OswRMpq1LVl2vzbaVa2U+OtPNXJ43CiK/tojGA8ujYbR4cXWR3xU3LN49
# DATA mPHRG17A1nMpI5zMoxefElHsUFL8ET0UQo/rvjcMTzikzYHjuYmoggdrDZH8UcJEdcb/T8NjrXllKMB+qMZ1PRRCcC2ALDr2zzIg
# DATA r3h/Q0hhwPMeGhmtYZZg/wA7g4R1TWtkSihbBlLuLFQieTNDD0zpaJohOnDRfNOU7RsMwm3v6kC4A+ErgeoVtOVwuMPh22D180Mb
# DATA q5yd7gYcA0NfsFngIbdDvsr0wuPM1SmK0lLGYsquxhCcgq8Te6vgdZD4TCg74V5VEBF9biiCKOkiEpkZOQyyiXP10urJ2Uu5Y4MC
# DATA vwej0LMI8s4Dp5+8i37ylGOoeEKiqZvvlHCyTCHwaYtysg4rWsE/qNg+/wrKWW1cUEbyw80SkrpeRUTyfi5yj5A2mQxEaZMQzVQQ
# DATA TE3CI6oxE5/lOKxIYtF/hpg7K/ZZssiUb6TbpvOIJsyyAsFz5Yr3epAkS5CyxtN8eDwJWLORUes8WaooMZOyYg9kIhlDzDye6ji5
# DATA mjzYnTRb/dFdJFtdMnsgxctvKb6pX82iSBd4sy93zAAap2Ym8lRaoZkpX7CZ39zczLpTqGY2Qf9sSUb2WvCIoRv6HQyxADmBaLIm
# DATA hNj1KkdqSdYLF4AwRfPSiySejuOT8VIooRNmNsbgCl9klnqozXkDHwbIkRkVn6oJtxftxhoxN8pcsB0/2CJmnI1XuseK9IiiSE5C
# DATA aLGSy5kOFBk4t6RWAsv66SAKaBY4YYA6DOdL8qcL1HGkgleB7slKbsxM5nnRhbxrpo+WmiUccr6PMCPlmBtHwLBAGIng2lP3zW0F
# DATA vbF2vfQY/GDnMZgMdk63iLpu6E1Zezt9uFwZf7W2jTQrUI0QTTPIGIWTKJ0x97X3Do+YAUcJxkFyBFppMDNOU61TfxInMr5KX5HB
# DATA dRhAIhlhgSvpl+tL9fwPq9/feVhVvovwFej1UdRAOapBoBWsTZeUdW8Ml7EGi4JDEW3h03Egx0FTKn3r6GiKUI9MRDXCRGCFqcEB
# DATA OpNZwnz1NOpKM3M+rqLv7VCwF2JofeNCQ6umdQcwGSTBCToI704YR0NroVoF1/QdCj2EAbaFUuWA9l7wjo1nMKPhxtKQp7+YVzwO
# DATA +Zm1bLU9oJ8EM9Q5HwnV+yl0hOzp2nVrCS/Vojcr4P1UEdpvfkwxk8Dsh+Tto36al8D84uyz089P/3j65dkv6fPPoGcJ2co/0p+f
# DATA Qcfy7DN9cZ0s5tenf6D/f3H61dk/sNzl2d+xKOYfRRKTk/4dXfkl62d+xcqZ3tkvzv4eAppnv2B1TEr79A9n/0hJ/IL+/preSSng
# DATA pp/RD7+nn+mef6WXfHn6p7NfOZnMFyJQim1pGK7UsKgsj5NODyQWxS6sR9ODEn8/wmZ3RFH7kKxTQi3HAUeuAjNFMDHXwEMUrj+q
# DATA eG8+mo0BX2gwRWMh1wrQZOzAW/UzXx+T/5KeiPw5BU07hqrHjJtW0FxplOvT0GSjNHdhayGvqasI4IriJpl2FJvbH/BXD6RdizFI
# DATA wq5SQDNKJSuIHsrOxhBnfgPoBy3DuVPP3KXtrkE5k1dJebU8mmCqi9SMAajhaR7yEbU+7JiP9XvvhkG6UMu3VGMLiEKxugJajsZK
# DATA E3tOWWfIm0fjUIWsE46XE0AaLMarcpq7meRmpFPsa89KUXO3cjhJTYcLrgMXaK3Ny8CBl2I59cagwNUjgZ2AwIVwwM3BALHLQi3Y
# DATA cpvPW5+6Dh3OQvG50AhTs3ahyUxRfFMzFGeVc4wgxljpcdoHabi2eOnZMP9lAnz6bagMieVo+cr0YTjvI+69qxxn5vEtxECZSzP3
# DATA PxGcMMC+PLBGgaGG8utJinyyJocHeOGb8hYPyiqOj36epryPzOM9XIJFdFCRvBKKK/EopdbJGyU4bBWYZTQnvemkN5305rVIb+7k
# DATA a3aaAl0ENN/kFOAyM4CrmgA46U0nvemkN530ppPedNKbTnrTSW866U0nvemkN530ppPedNKbTnrTSW866U0nvemkN530ppPedNKb
# DATA TnrTSW866U0nvemkN5305nMjvVlvNgYt/7LSm61he9h5gaQ3C4vPO4lvUuoRuUWvLzRjXa7L/lLUDbtZxfoN4aHiX/xWXr+wOxiG
# DATA ndVahiagXx/V/Oan5Y7XrHl+zatVu/yn3ix3Gh7h43K3Xm6W291yzW95frfc9r1am77U843R6nSa3VDekc+z3/CzPNP7sjy3/CzL
# DATA oixqGUaz3gpXpSzbXa/WbI86nXG5VqXstT/tUmZb9bJPP7Q65VqtU26Xm81yrdEtWEst7Ie1guZhrxUMA3+d5mFjXVEakvu+ynHb
# DATA EmFsWEXJ2/ig0+/31igy1jpe3e982mmVG1SSeterUpk6Xs2vflqmtqg3qIQ1ryCtGITtRmtt3pqddpY3Stiq5q5lGdW8WmSt0W+0
# DATA LqHUyF1PKzVKL7aUGikv/e4uSo25K1Bq9MNOOLCUGoPWoD3IlBrbA38QWEqNtWa/U792pUbsbS9vgzTkcK0Yl2Bj85BGMrYoIUo5
# DATA rBVmxI3Otz38S1DDY7iRJaH9rbXEKL8ynNwx6u9b+Vs7l+AUQShsx/yruJvnIBqaHloAPBcKVe1+MWFFCX9lopCFOmlSndC/dfk3
# DATA t1rVaBrZyHbz22sVHgUsUpllzpctl1oLWOslHDdKNZ5rDBpPrrcCqRTfbr6d0yk0Dc9iC5MhpwPpdCCdDqTTgXQ6kE4H0ulAOh1I
# DATA pwPpdCCdDqTTgXQ6kMMAnfturSx6irLpGOKPhGa05OMDfd79JFTxTJZ73FNykbiAJyQpmOpb2Oi3V2NJxv5EtB9ziai5qpWKXDk/
# DATA GSGRBXmyOk4vR+29WRT2Q30aEWfkED/soT3yOpDZyRt3OtydDt/5dHjxiJY7KO4Oim/n3X5uDpA/iB5JFyqRf5ouseQfySFLW/jG
# DATA HHm0SFPRZcZyqBPPPlw99YyjoDzyqrPTQ6QiJzPTYBxekD7bsFpK6JG7ON0cTxAatc95O+bsXZizeUcJmyI+bL4P4yVu+xH93cKZ
# DATA TU5xLvKH78vHF4Ev29TBBUkiX9tMEqlqUwgiX8MpziGOdcMpZXyQ2CzjEXInU8F5cJzOhy4rTXmWIPAcR0M5wRzPWQUiZdeEEBSS
# DATA 8YYh2dEYgIgmLLEcPOaSaEWUp+HOvGyVvL5jlbypOUHJJ+sKeS0Yg1eAuXo5u9SZ+II5cy1LOEwr6g0RXaanUVO8QMLzOmjOkWvG
# DATA H+qChP4iOZmPxKZXUTG6H1ywXn60uV6kRylLWQwYmWQ2Mg0SmpN6U5rTehhnWBgU1K1YkADNQCb+A0TDJhVORaEMhAQp64jQ5xnG
# DATA ++OlBjfP0Eb+64428n68YA6LnyyOsvrQbNMzzT4dT4bYNAKZBhoEZpheoUOwmpGSMRoQ1CBn1qeKG4/iBU68VbwPMSFgbgVmShBc
# DATA dzQOfmqIOp6SfTYbCi9YP+9v4Z7Vg6rUEM2vvZm+JDX0fhIfwwaozDS7OQqNdCxvkiOjCRZ9sHDcn3qLKYqrRxgQBLMgKmSZxmDe
# DATA B1U0Ly4/w37zwY79ho1aMbdYkrXMyDCJF2AfX4CpYizgIeEzsoj3QxVrMNAjC5iWIxlKGZbZRLyBmAuN18X6uFkq25eFoSGD2W4S
# DATA 7ibhO0/C3Yz7Gz7j3jiZfq4p23gfi9nRIqqsvKvl3h3q0MUW1vsvUVyzra4jWymtzaFyIRjztyL92cq+SDGYfoydQ/Ky5bSvc6JO
# DATA Gt/7wcq2Sj3JX2WXsx7jL1yanH8f55S9ID7BWi/MODYg86QJvI4vZA/x0Wl2N88pb92LROe0I7GtZ7ZUifnmgIPZQLUFqP3nb/5J
# DATA wwh+5cgXKjtBkN48HI956qKEJoTR63vAn6l3JCgrmLNaxAAsbDRjGS0mPd1cgZeMlvPRRKFZBqw8NziK5GdBfkxGhmkzSM0szi+P
# DATA 9zyCpEtRI5eotpIwI5wzbIB6BVpkhjLpipMgWeHUzTcoixoZ4MiKVS8hrZaVjENtDrXtjNpW7M2tnbi1k0sgto3g8DrJd1mgaah4
# DATA 9JnMHXXNC/E5Dt5nTwi/DQjgnJ9nr7WsLJ0IVmRsOchdy61pyFI/XX6Lxl8++81XvL3+5Dyhe/2oGc7MBbPCIAdEipLxtbzQvS0Z
# DATA X63UNq+/qA0Fdmbl0i65NQ+b7GZXTH67V5ldtfGCfn9X8//O43nOJPa+fV62TSIm29mVc6q5auW7vjXbCr6aBTPZlcqrXGLyIW/x
# DATA MF0htSSiYGH37siZYJVntT3ZDqpll2T8iUSqaka+W4HY25LEU4o/CbZiKa1sCLBZqX+Ymv0l6HwG3L4rwVTD1MySwyejaBxm40QE
# DATA tto59uokTHlrVjqoN4cZeTPTA6sVTkBc2bgiW98I6hZMQO+08gZKqs+MBpo7GEOqNfZQqRYTuh/bg7N0mE+6H0zBHTyjAkQ4pxgk
# DATA M17o5cgxpMgRrjwZhQLgs4ELJQPRNI9rvLBFoKPiKTE7lNAQTaeLGQ09ij84Ty59m+v9ZUHPlggXz9F5DmHrcP2GNbi+OPu56F1B
# DATA Oevr039V0lwQ54IW1+erClz/Qrd9CYEukdY6/TcrHfrEAlt/oHu0yNafzn51+r+NStfp53Tjl/yu3539N1bowkkH7/S3p1+c/hsZ
# DATA TTB2glsvBP5ncG9t3YBUYBJD3nWCcYLtzeAYVmpNQU9OQxKz99HIOBXW7xPmDZelC027XVK6oUfo7KOgh3FKZuvChs02A7LzXogZ
# DATA wjaxrY/oLpMhJ7WVg/7ZyHDTaluFVrk+rS1R+zb6T7wl23qrdedPUmpufWPewK5SYisQYSstrqAWCKUwTl7rnOa6cmmt9wMCnfiZ
# DATA ct2slqrVKnsNqgAaoire++RADOphBQuedI2CGdaC9c7/edA7RCZFjjo1IhRorvAROQKcLShqaJ1rbpthSr7zPCvxrHML4HSznHu/
# DATA aveuNbMu7tVfjmDeDXr0q3boO/nznd35jXhzscZc0e0Y3fPUh65DIytXcJb4SZVmu11MmnQHqVo0G2DRrAdkHmAncYkKGkHShzpN
# DATA REUYR9CSmg70a4dBNEa8sh9Aq4i1hfLFgrcNTEVPyMHpBeZoms5QJIRIqYfsqpaVpcycAam8j/LPKk28FX1ENofwCl3kM+V82pzj
# DATA G1Os8PEcdsEKUbNAArDxgCWzBBak5qw4lejBksDbI0TKokGgTrKHAgzDFPsQo3SEdcwAUY2+6K6gXNEQGxD7o3ASeLzznVW4ZuyL
# DATA nJSWk9JyUlrXKKV1rg/aaaqzI3y+uVnAZSYBVzAHcNJZTjrLSWc56SwnneWks5x0lpPOctJZTjrLSWc56SwnneWks5x0lpPOctJZ
# DATA TjrLSWc56SwnneWks5x0lpPOctJZTjrLSWc56aznRjrLbzSqzUtLZzWG7WH7BZLOyq067yScxRXLeelyxYk0U7WWo6No1Tr5Cq93
# DATA u5trvFrvNlaFnLo+S1KppCxxqXa10+321olL1SWRfpQwBZV6WcvSlqpzPvnAXCevJjXo1tutdc83mzs93+11W711z3cauzzfCXvt
# DATA oFashInfqHu+3yqTYTe7bN7+pF5rlmt+zeNrZblWrtXq5VqjXW63vVqnZifNG0YL8lydQWfQXVeDLBdWsPx212vUa2TweLVXHXWr
# DATA heRM3a0k172EBBZ3IS2BJb3RksCqt1q9tn8ZCaxq2A0DSwLLp4TamQSWP6gOGpkElt9p1Vrd65fAoplQmX7fadLu++Qr83GrnKcR
# DATA j6dT9PiAnNF90hhOgU9dYJ1AokMr6xLxFuPHhZCJ5QNW7g4KsN9A8Y6C4tkD2msX54Hr5nw6StjhKKGsDiJOuGaxrZUvRH4hQOaI
# DATA nj3xUUAue8K4wTUrdkUZrrURH22o+QjDJtEuEzxW2UHc2Jp+8fdz6in/ohaKw3HF3NaTzc8bP33OazZM4TbLehkD30mOa5vxbp7W
# DATA F4x5nU0uxudOLjkLTufL6Xw5nS+n8+V0vpzOl9P5cjpfTufL6Xw5nS+n8/WS6XzBFtQJ+XBwaKt+zbFkyhWB0t0VW48XST+EgbBV
# DATA HUZDBpmqY95rVgF45iOIFbyZJDHy+IZCXuheBHlojE6OZEw2r71bANPWnIAhbAmTi5Kof2FbI7fDvmiOmUToOw0VH7/CuEbgufdW
# DATA dvSfcPQyXTMW7B8+YYz+OMsNtloOoylVh1I1YxpRxftwbCX/OgYf6q4IqZZwjnESyBkqbnW8tYc9yjS/5BdZ+VOEujTU4CTUe7HB
# DATA p94Jziwq9Em/cQbJrLn2cWqnrH+kX17dhju4Dal9snLdzUq2/ziXGSGjMnnQJI3qTTgNiHwI6j98YsD8x6+YxCvIG73VXLhFYxVU
# DATA 2Oga9fbsGORtuVHXBp89KpZXFdcY29b+wuVc13i7JUOTObyeEmK8LHW2Jxi6P0/GNOX727+Vr9gMSF/3v/Md+U6PUp1+/MqbLPHw
# DATA yv7jDchbgW4aCtP5A0bse9KojuLesSlcik3BsSh8s1kULspu/0zZFUwAVkokZH0Wk/s8gLnde0/TcHNJ+SDrAtSW0eaCvKHP7mfM
# DATA A5JLPLTtwQfcb3mbFxaFNj6Vqw4BC1bfy566jZxqHkI+GruR4N4oMSkqBOrV28ntnzuyiRfgcDX/94qVE/KkGFetm1DkGlmrmnBR
# DATA lqyPkkhBt2jKWo2E3QBmDEuW4QFh5rIUCPgERGaThXA4LDlOXTIE+mKMynjYUOAlU2G0tzg9wHEQMKKPh3MWV0pCDqOzApcS3GKg
# DATA 7/HCIPONT8NHHONVzBrn6hh9M87JmxQcuHPgbidwV2DKcZxZjjPrAqhuI3S8Li6tt4WwiQxbzeVVEIHNPFP2uWnGxpsguVeRBV25
# DATA uuh39E4MzTiubwNrukTKcJmDZTmCdarI8Zgj2iyAgLVi9m7fQYjpEGOafDpQFxSilm8l+cNhcXXbj2slv1T/hJyiztEGSnkVVKN3
# DATA vc2f2GTzEsTmFjO2Zg+tKAD7LNlwEnu8lWSL8HBDgDd0Dwt3rggFbySTNzGszHReXB55THmEXkphpHUUZwtDcDaTXlNSFGb/NTgO
# DATA HsgQq9jMoLCiw6DoJqoemO/tZJrnQhPWrAAiLXZITvFjkcME6ZlIJI2XKhBqujsYroSAi54+wekudp3MOWWF/yqeaS54RMLIi/58
# DATA oVSYxtEEF3mjEQirQBLHahfg7kp1VgqGkE1FbJicTS2ktfKhU8wt9Qq/CR2qOZ+xnPNp578ZCDVzMw6iOoi6E0S1sYgDqA6gbgWe
# DATA z5rs9b1cJ5nC0c2jSSbK9ECWSZkAtWSpAErpvDc1DSIIFnF8h6uLfkdXGcTsq8HLyWyhwRHlC1vOpkvDB7kjgytn1+RGlKDICkDo
# DATA KICAOiv1+5D5LTF4rInWqRPHa5Cq7FGAgfEnpQ6kkIz+MQNX5gpTT0ByPuR0VO5kz40ZljZrFZmNDyz6I5/zuNK6wwyJ9lMrkBE7
# DATA B+AdMTDKfdE2hIkeqWPJm++yeGxFxtF83ZJymEZHXPY3+NMW7JrXBpedBDZgUWrmm2Bjro2xu1o66yUE2HVtXFCA/fGTzQrsUrGi
# DATA wI5JXKg10lXQfqmV2D/EllEqebJIZbsXW+CUuVMVkS7mQFDm1CvQETZhBNhA4fUWBHQVY2rUr3hvREywumCiXW8SpTx7lL0u2K7E
# DATA KqK8CUSucW/llWFRYoAEEb0uUfpsTy1tX7CgC1bwf/7DHzbXcM4apaKZ0jUJhfgXcdWoH82N5D3/kqkvMfctgWrhUo1n+tT9nKwt
# DATA YR5fHF6dR4LP7w/5UDjNDSa96GgB3UcV+i3p4U6kokT9MSCwzxS+0YB/kwn7VdToJW11ku5mq+8FEzEFUFlnVSfWgikOGGxln6+w
# DATA 2oKnehzOIYklu5vM0x7LeGD0YqGPJaRlRa1rCmZAdAhCf5QdGj2pKdQGBdNBnr35/fWFjE+0zjj3VIpPF+Ei1PX3DmZwmLTRBDpj
# DATA Yj4JIg7m8AV13DyEAPQb0iF5TUIMJ80MlRNG1Q9xtIDrkypwihASJzSXpyDTG0JFkVwlGu1KTM8M7ResyLe32J5yElKHxRVKb54E
# DATA x+Q3T6gMujI/UEcJRoogOxCzTAjDhINUgQIa5aZzFo5DWsAlMj+hjjw1I4MaVSc0aqQ8l4xA8Wgtq2bicvNI0bmHNP/VLNzAfs+0
# DATA Xj/ctV4/ZAU+a7kK5xuz3q2Ww5LwCPvB5YAIFSRVLgPeJmOvN5TnKccqMmQYDodcw/Y4EPRSJq+mGRqHd+QeZc4YTQX1RRhsfyK7
# DATA WQsVmgcJsmfRBgnmilQP4Vq9u1BP7DjYonb90UDUH8XgzwoQL6WW1A3xUiy82TJ61BKhraD3z6dfn/3d6Ren//v0T2e/hu7d2c8g
# DATA iUf//fr0t2e/Emm8351+fvbZ6Zf4e/qn0y/Pfr2qqGenw1p5P2M1Pjz79dkv8dTpV3SR9fZEeo/+/tGjW744+wd67s9nP4ecHnLQ
# DATA S8KTspHe++rsF/T31/iZFff+6KT1XoRojViarTcvU86HEXrpVLYFQ7HhhyY2I8z3gGOEGAZg+mGkIOsb+P2h3k6ShP1opjBXusB4
# DATA xL19EjNZ/1YlvdclX1YHcmJ6dpQGtXPTOnqrbXJ9UnpiOtlK4gdiSkJ5UrwZI5G15hieXItaNu+onqlDF1QVMmHE2ybhdOH09HZo
# DATA syuX1BNYz2M5Dz2IMkvcrEcAQo9ugud5GPswG5bIXOMTJeqjFc6ZZ02kf/nQARotmkxwRgdiQtTYRoz4Qva3RQa42KmelcTe+YVw
# DATA GnvOzz+ln9eSepdy7y/JAsyNuPZr8Ow7OfaL+PWbcetiksUasKT1nmXXuQ4lvWJR9aKIhFQDppsseMTUdonI/4pPLIkolizOyhqr
# DATA MFkch/N4xs+EKR9ojwkuzUfxIN1FJu8D1KEsYxVzRNWLCAFv3KXiTyJsMIkJlWHPljj6zFzonUG6SCAMFjDBKFUyx/NLOmyfhOg/
# DATA XKIlt4zw4IgSIAIrrFSnjSENxiL31UewWuuZOTU8p4bn1PCuUQ1vF++x01xlV7B7o7j9MrD9KlC7U8VzqnhOFc+p4jlVPKeK51Tx
# DATA nCqeU8VzqnhOFc+p4jlVPKeK51TxnCqeU8VzqnhOFc+p4jlVPKeK51TxnCqeU8VzqnhOFc+p4j03qnjNlt+rty+rijccdsPBC6SK
# DATA V1x53kkYL6f6Vu9aqnH1at2ovtXa7bxu3LDf6aq6oQxG5FlNEvUsiUajmrWNL2p7cnjK7+bSazf8fr2/0lB+s+b5vj/y29XjWqPx
# DATA abnldWvlWr3pdX36Uy138KXc9de03Ko0X9On1JrVUaP1abvttWvlBtlBrXGO6pxJbEUmzm+vrYCOpdxHmbeMs97MKqCee++3Gn2/
# DATA Va+uZLneqnq1Zu3TMpW1QdZSbtcmzQbl/dOy39VXLl2Amn8JoTvuFVroTjqYJXTXbtTrjcYOQneDYSsvdBcMuv1GJnTXbjW7raYR
# DATA uhu0+9WeJXTXrtVrjfYNCN2hS5W34w2P3Yt1a1Ef7nshjQJRUJKEC4t5K1JxdV4wy5bL8kkr3LISpNI1tBKILMT77bTWReAv5FQ9
# DATA jr1VGTipZ9QS2Nqim7DqaiYNLM9LyKm0Rbpu/VaBoqLdqsza2poxjk+vflW3qcHtYAXXBUWctJuTdnPSbk7azUm7OWk3J+3mpN2c
# DATA tJuTdnPSbk7a7SWTdrPF3KTYfGDrrgipDXDK7ZX978o3XnJkWS4leRbPg7Hcjx51691gPqrwTHKPL+7fohrAcVR6jwqizcAxs5jx
# DATA 7Xu5d9yWb/RjyqPIPH4L2/H2anYqH8lhMiuR4jsLyfCzK0fOtIKYTAHNkQ53iNodol53iLpwzMcdp3bHqS96nHoL8e11HbOWXsA4
# DATA GHztsspqjlk/QyKPm1BdGKjj2coy8NXbO9pXlLa62005gJERwKunsrFJfc80C/JaDJOICeiaSraBY/+y6IQtFrwWValtJr4Vfwoq
# DATA ZuPW0Az/P3tv2+PIceV7+rU+Rc4MjK6ySDaTZPJBrWrdVltPM5Lct7tt7V1LKyTJZDHVJJNiklVdlgXI1p07MxhjDewOsMDF3R0s
# DATA doF9sy809uhali3Ni/0CVV9hPsme/zkRkZF8KrKeuztkdzeZzIyM5zhxIuL/w6Fqyf9ToqufN/E1F0yE/fqyCDetCFc2jy8PqqC0
# DATA cTw4mnTllEiqhzLdXvU9x4FYiKFvxbBpRzAfvZW8h/uqRUVGNOjZxT3cZyuPhzEGeGFyog8kv9ODyib6ED6Gn/JAh7aXklkyLrBP
# DATA k1rpAF7/wZEHJU1Ushi8PDGKxFsvdC6pdXxunJqhCrFLQVCAMHP6OsBOAqNHhaSPgzN/gmtylE6x7s5TKpZgGrJFbIkA4DQ4KzDy
# DATA MmoXJ8k8Wbu5Y4sBwGRD75cmw0h3RO/S7OUAM6Q+AzC4fXewO1glCNHO+prTAQ3Pz8FiB4l1lux6S9bZrc+53botFPba5YF4wdxa
# DATA CF40+gY5SUCm/qQsuq34B20+RgpTZC1D9dpVhZ4RBY7LwKYuKCBdNDl1iZrUcnjqZkqIc/UPWW3TFFhE+vUJ0qqGdVZtzxSkeU+P
# DATA ngjNUoFTaX4q22IR5lndo5ykS+hho8RsqOwzVDD6kEbKUEJgUpPyBopCJ7/JNxijZF6Cm+P8kMVeJcoRZbGO8TtmohbzHJCiKnpG
# DATA 03hSYGV2jo1WZc9ZaFrx3sYHsEGKoMgKwBGMNdF+gIW59bF+BOiKijVvU4q6OuJvaImrLs1uERtKAudegad8Be8Im2VF1Qk9xjTZ
# DATA j6BiVfIsozphZdGhx6ACRX1ZFV39wsUYv0ACNnaf5CxNZ2kuszRz45TzmDqP6WkG6vULU0oMUqWsOEmSIavUcYPI5CkHA2kqS0US
# DATA S6qeF8RZUZDBCLpzaEZYn2YqGHtWPFm9U+2KlxG3o4C9yVaCUneUNqmWGzlM9Hxjxm7CBRwOsIFBBLIdFGwTKJhYXLZptepO4+dm
# DATA uov+svp+rdLJuao+r75by3jmzY+bjxHL8m9Ljov/il9fjXLRhSEol5+MIupMxuxaLOLIorYMsb7hB96+vZJRqZXpgnIjfhApAhlN
# DATA QbBVbnBUILsde3/bVC96+DrFeImQsYckxZqHnOpIuYeAsXUYpn3RUtUWOl0aDNKL4OBcSf49Pkw4/7o0To3zuVct53Ov1rRy7xEv
# DATA 1CDZ3NeqTIJiKYDOU5ajFGlMuUv8woMI+CJs1vXUIVwRKr2A3Mq1we0zLFidYVaDljx7i/pUit2bE57KjmUCk+VbZa7WVRuBlW9T
# DATA mFK8TMaGUzyaTTHkQLR0kJ9Y8YjBsB6qeTS7UhQ8Mwk7wI7GwQ3Iu/oWeXcfVWAishLZ+mAu++aqXbVSnsu+Ak+l2UTdl6JIaZ4q
# DATA Sqkg9klrxH707iQ8xFZevTTAerPZ0sB58szuw7fMsvdW51c2GiiEX/Ik1Na1zqQ3mVMh3Aig+4ReeEA2hzHTycJ9Qg1voNBOXVYd
# DATA HiZdJvl5fawDew9FKJiZVrhilk/MqkxKAz3lOmvyokVfRLbZg9nWNa2yOuOygVEyzjgG8gaazsNHuKq8LiPPb1IN6+q8Cr1qnfcM
# DATA UUXFtkB2IdB0STlixHZjjDzXtcTbn8WK78XcWOW9YbORt5zfVITX8+KQyDBevXgKiVmb4/V/H39z8uvj746/BmPrG+/4X49/d/zN
# DATA 8X8//prRW18vArv+d/rpX46/B2Pr5O9xiydIruN/O/4T/fTtya9O/rGAcChMCus7+u2P3snf4aci3fEN/f5rftM3x9/Rm78++YLx
# DATA YEB2KQLYr+nrHylA+skxu54Fl0oG9UOXObR5QNKHpDF8oNQkNS5wMutMWf1eOhTKsGgq8MUDTP/iobggpd3ChdrD6XNwAKBQwk+B
# DATA w8gbUXm7Z0dp5CfhYC3G6w2sjHfDIxNTx/GyfS2qg7hqkNeSUrk8kpeqhdmS0SNVLQcxxXNyNH+/1EZ98zu5SnqRMC+4DFVMRAtf
# DATA duZHOl4O6LVZ0V040+tRlIEOMhbEBJBU3WUZKgeXnJeit8FeIJERZqiCOUUMz88Rvpa8t+Ounh1T7ybTa3FOqZQukL1Or4yr7ZnF
# DATA VnZdaK/TU+HQXs4cuHhzQNO+zmYFvBCrLVdlAVyGAbDR+L/l8H81o79UzIVcsKBfN6xRXQYHbCH5gJpibShlzvv6lBW4BkL1ipMw
# DATA n853pmprBG+BYJGQOJyYN+mgOOWy4ITiVK6Djchgj9nXC38QNuCkcL1Fk3BQUJYcDWhxd4bii7pcjDDWJlRDeA25m2GeOMLaFDA7
# DATA RmAeUKDi8oBzito4XDPxqEhZzCB2j6yLaTyKtKOKl88QOpahYbYUxGahF4sdYkBQjhLmKGGOEnZ5lLANh5yN5kCbms5XOw04yyzg
# DATA IiYBjhTmSGGOFOZIYY4U5khhjhTmSGGOFOZIYY4U5khhjhTmSGGOFOZIYY4U5khhjhTmSGGOFOZIYY4U5khhjhTmSGGOFOZIYTeG
# DATA FFZrV7v885lIYY1e0Gs/Q6SwhaXnjVBhdr74gVf1m/2g3pqjTdWpd2xGy2hT1abkEJeRlEGNFSmFlOX7OaWe+bKr+Hbh1XP5b96Z
# DATA Cz1o+ZcYequeBV5r5QKXVGWB+9W6DQHLBd7qNdvt3nzg9aB14aHnQG81YbEJpMyvZ6C3oJkLIArCsFldaBb0uOf7zYNaMKg0Pb9x
# DATA CoFsdZ1onAFAxo1NA8ik3eYAZEHYqm8AIMtdAYAs6HZ65QxAVu8EUbNsAGSdXqfSjSwAWVDrtFqXDiDTDXQtfKrkB5pClrvfjI56
# DATA gSDYhDaWD0LzxrJ+XOfUgiPTerSNRZklz2y6LFCqKwukYjseKqUla8I+G0S5N+c8CmIZ4Dmevxhvkh+QnQCTaolHsmI8kpIp88ss
# DATA Sxb6goUXVO7ouRb13n5ml8xFv8n23DIuWqvVytPQsMq8mlKWK7fCXFmssXbyN875Hoz70GHIHIbMYcgchsxhyByGzGHIHIbMYcgc
# DATA hsxhyByG7AXDkKEuUCjdQVSIeJmou1cusNOdP43J7I7SvZ9/VIBD9SDaYwu2gI72AX7aQ5W8Yyo0ny6DdTTZ2f0s7u3IQ7uf6aCp
# DATA hcIECUedqDQiC3W3qF51xw7+Dqs664MbOxK93TvoCj689Tg7xtYVnNjn1hwH+wj1+6UUcexjzXuRfnqKkspKHjQxnuyo3gr6xJJ+
# DATA SsCo+/LeWO3eT38Ew+4OpQ+Bv0q/7X7GT++N7/CZDIoT/fgXfI3isTQ1uQSbrL9jMvyO1DpM6LnRZzWM8vxNpe9Mea+QcPrkj1F+
# DATA 9h7jkFT+/OWEos8ED8qPOJHsE1v+zuerX8ekt04UD3Z2KKlFpHn3Npu2gLypLKGYUJJNvaCGxKkvsRt397OswliXJe72fZRxNhcv
# DATA q0EqlshVySE1Fux+lmUYig7FGVM2xq8qch5LuiGd8csv65tL4xmZJp+pmL8id+KUHd1X4IjQxPoDnLr79y/+SZ1pBDYvftnfpS6G
# DATA IrEQfNHfXRM2jkfaYT/EcUle/lgM/fOsLnyu6ghPJnWbXKzK6oE7udp/R+rZHmawuupZNxQqQTnfoiazkUgJC6GPqwO3Mrrw2joD
# DATA N2vz6qkJzpCe9hSXr91dWDU/y4G5fmZdk3gIldWsPahEISo6SWYOuCRafAYlHtB8yPSpugaax2Ss2M1FmoI9jEc0XVwWKFbS6KFo
# DATA LpMcM8bpTJxRZ8LpSzz/+hLbkmRugu4Er6zk/PXrcTLv4RA8iBwQX9UHp8N9vGqaDJMJzczWMmVuomjFs3OE+zJIM4saGxeNmlkm
# DATA YnJG1oyXWyKSKs0rbHf9spYGFsymkROjl6lbIOAp9SQT+bCF3p+QVVYQ15No2SPyxvKW1bxkjFkk4HrCeujPJlOW+orVe8c08o9E
# DATA PyFRUh9GxH6N0MdpyqPP0RH9XMNxJpQzoTY0oeb6Vyfa5US7rOF3pfF1E8S8Xp/FYGrlZauMlNdbogtlNyWMPOMoQUM77Ce5EUoQ
# DATA AnoAK3n3IGKDomNNnVDmwgo+Fj2h5hgO4h4UbyC6DeeDSEiNoqirMWPb8lNMRBXwQclpQ1q9sERJy8FTNoGnDBMpOta7V5/XAVEm
# DATA 7EYTCXz5vPpu7PYRbvZ9/rT6Tm3uKL4Qf34W0Cl27m2pkt+E4bhaJz8rixzLgr16WhyfZ0XZyIbxa5LM9vtZY/iEYe8s4aFxSbMR
# DATA GY+sRZVtmEZ7Pkhi1rbqsHno6RP0sBpnLDY3ZvleGJsUh/1oehGUgXPkX7Bd/v04Sp947Gy30ALQxlVwJ5NelowTV3jKPEPbdDgM
# DATA B08or7R8IIeH22YDYLoZ1ehFIy4DFm/DKQivO5tocV0apC6GaZE1w23hDJX1+Za1asm312mMl31/zNSZxab2KduK6lwUrRQyxOrR
# DATA CCwLyUuWppPFhFTRu6J0WvL+hoEYUac/ij+dRUZBkSopTejASpj2Me3oh1wTka9TVXEvIDezbmrbvDylDupeT3LyA6o7rIKopZoN
# DATA htRkEqWRqxBbqAo1apDwZOF2nkAKcs6UVbkXsuyiQv4NIjXJ5GxXGnJG1LuXH4avqwXXt2vBr4cDtiPUVCGyWTQwDjhD0tkYEzBK
# DATA YDhpH6m5QUd0FmWnc8njlRrkLsuRTxTbjXKtF0UQUcRUiyyKKB1HnZiJsKJ+OTliPUMzCR9FhxeRg/bYt20FLK/PwmwoVbAVVK6J
# DATA uagpuDTtGnLXhs5ekXrMNKwTgspDGXVIBjZMdeyg8PpkEaJ+IctYBZSFD6lSQwfyAFvF1B6bGwtVeY5cG1kQzq/h/Bob+jXyNc25
# DATA NZxb44xrQitdIJemUa6qbI7+ClOcqrnxblw7K2Odd4OZjCs59rzRm5c5sPtbnVzU18ykl3c12COnuaJnvZxL2flI7Ayhb0mvJ6ZB
# DATA 2BW7IOeQ4F0t9DPbSKbX2VHbU3aVX0S38BFv6McrJFLqadMz6u9mnl+V45sYBiZk3JPxwmfucHEYPpU7ynJOLhrz0bzVvhPeJMMp
# DATA scp046iqp01U9XcT1cqpUfWbG0dVtv0gsvzptLjp27PYmSsmfrVl0fOt6FXWxE6tChp/lpwL4OkfeHu3eZ/ikExsuZHNj8nw7qsi
# DATA rZBlIY6F2HUwu5Src2Ma3KdyHPe2BJFVZOObsdqHubTCgSMmEU0Gu5apnVP4/09km3b0BJUm5j2MkgakI1OGw5CGd8B2xvQoGWiY
# DATA gSkqUDaL1UBKRSdUky2hpJq9vxbSEkNyMigyzJJ3bNFbuuBhJkIThRel4HXjX/wixpDC7pXRLIUgf3pEtm8yTDMvqh2zfjQYn7Jw
# DATA PFeq2eKx7VfNloEl/2XPFj3+AB+yEj9TYLKVSxplNLWqj9iwXGIvhlVusQ5nE7KJyaSzaYf/jeGFX4M2mGcQnvwGfy/SDv/r8VfM
# DATA I/zT8ffHv/dO/vPJl8ffHX978l/oye/pk+IWMuMQxEIJnEP2GIj4FTCKJ1/QDb87+Qd66Fvc9v3xv1I4+snfH38PXOI3jEGkIB3z
# DATA 8FmYYZjqlU0suMKDeIIcpWcKyl/JHY5GYrBwkqE7S4TJInpApSg0AhhWhuBBPak2esZx1KHZ+Dq44UO9jYEGAEarObShNZnQBXbV
# DATA cMOFUrk8tKGqI/o2cDY0cYd/Wbgf21esDvdR0lN7Wi4cbcgRyIEN45Qru8MablZsF441fOPpeIBeJtTOkGHSnQ1CkNeTKWv2lLwP
# DATA 0Pdz35Xt8+LFL2yMp2fN/ieKw2zIPWUq26DgQkmmoV7LCkeCjlkAGp5eBVdbLfMt67pwhqenweEM3Uh/jpFecwvPMsC/GJ7CKxvc
# DATA L35s32ho33Jkv5qBXarlXB5YzMLrajmXASecSyVWAEACUpy/uGMlVp9znE9QKC5NBZUDbU1vok5RPLz5WrYVa4luWEkj9orO59uG
# DATA RELjZc1il06TDq848nisUXHMj+Na0qW59ig10Y9mk8QLh4x/4yE/IrMh7sRYGs/ZBDkLIHqKg8UIvBvBG6V2VKu1QrIeqDjfi8IU
# DATA EWLbrjOFK0aMRPbqCKVO1tZVUbdnR1K/HK3Q0QodrfCyaIUbDjUbTW02tYyv0sY/i4l/ERa+YxU6VqFjFTpWoWMVOlahYxU6VqFj
# DATA FTpWoWMVOlahYxU6VqFjFTpWoWMVOlahYxU6VqFjFTpWoWMVOlahYxU6VqFjFTpW4Y1hFQZ+rRZ0zsgqjLo9P2o8Q6zCuYXnrUmF
# DATA ge9V/fJBsdX61G8Uqw2vEdDf/WpQ+bTW8ipeveJVGwetVi6XOn672unNY+worPpSjF1tgWwoJ/0E4NfKA/yCqj9H8Ks1s7KWY2sZ
# DATA wS9qRmFnEZxo8QGbQS74SrWVD75VXRm6SWYu9Fo5WBN6cKbQ7RJp+l6t1jiotYbUtRZrrYNaa+Oc9hdhhA3fC/xGvx4Ec6F0gk67
# DATA 3VmKotweOyjtRmMHpQla2MF6N2g2uqdiB8Neu1fPYQe79He3YmEHu/WgERjsYLvTqbVrFnawEtSa1UvHDpptahD+399ovr6G2yf2
# DATA rbdgF2lzfO5tZqBUU6+3Iupu4rAg8VsKMAzUSlxlgdaHhcWFF8y53W2jURdIft5N5p7nww7w6vLHDpOt041zKNCmEzJFjNx8UHfD
# DATA eUPFwgbmI2tvLtAjulr2Ki/z9spiSj5pFfg++S/1x55xrycOzmVrYT5P1pgta5PM9oQDDjrgoAMOOuCgAw464KADDjrgoAMOOuCg
# DATA Aw464OALBhy0+W6SbPFiCCmNj4oj+rs/apZfrpQLNLNUPx1yEe7KlE1jvt6QQzJ80A2N7GX+FVy6zhABR97/9795rTK+daNoXPqQ
# DATA /huBtkbh3t0rv/bhrQ9YS53P0fFCDQKhHyWIEk95KMISljl8g7h47SPcy3S8sJ0ixF3zFD7xu96xj7JJ6rwoncKPHL3i/fuv/19E
# DATA ZiHtO9VK+WW5yuKe6BoQpEaZOYSYO9t92tlud6b7eT/TvS0p7Cac9Z5zsa3HhL2LpmGeKHnvodrb2i5L4WDXejr82TkaeRkUsPnD
# DATA 7BfNAFuUBDgrASzvr9Vn9d9lapdUBHlNLzK6Nj+G6zH0ugn9kB7yGe0HcEKiarEUUD+MJyXvUTxl95MWfJcKKMLls7EcT1aFmzu+
# DATA H2ZSRmOINiY9PouciebMKdwslPOTCKZyaOR2YBNdvdLNNZ2CtVqQM4acMTRvDC30qE70xonenGZG3QwxnAdSX5lo0U0M/uKTpG0U
# DATA cR4a7QZqhvH+SJG/lIaawkdOaFjoQNyih5tFSSINgV+Fe1TjcXhDPst3iA4N3JADW7tliWbKxuCvx1CdgX8sU7KxeTDsuxDVDof7
# DATA 2gz3RUmBPolK+pRbzWrYF7sdRRaaP66+l7fncs/ymD89C/AuKy+25K48WsNP0rkqxJX7aBVUumJbCXDl8WEiYk3JDIIxIeRYBLIy
# DATA REvREomo4SF7oUSWScxDGtcO4EX+BeRZJsO8epGoFJHtl2TjXQhBGKodoWjU99hQ1mdOpdGo2cFyYedFAWiz8CY2SZZAk2NaygFj
# DATA AxaUOWPoAUsQ+nz8qzOX3MONS+6hHDAXK10X3buwRdARhswGoOLYV+rfKZO+ojGr4yiWUB4dhuJjSR9R+6YikEnqPc1nhMdQ7Yvi
# DATA 3nQQTRVYYKLiko6T6fmLLJeyqyuzrDfZssx+so5WpvolKbOfQIAI+dhOKEI2IIqlifQ6ihY02xdGFuUudeK4mPTIGjE8rV50KJpT
# DATA enCbiiQ87pTFHS7pQ6a/MXPFNDou/fYsPTp/aeXT9AwU1/sbF9f7IcDtvJhBfX3Go0r7oqVvGgP1evvwhz+JjsTab4dQ0PL6yVAa
# DATA FiYHIw6NNepGHhXUBLQwoHLAq2IHfC9+Kvg4hiZkhTkv/Hb+Qsun7MoKLRuFtyyzx6vLTI/nqlcU5UBcy8pL/BHYh49hgJpQKqzA
# DATA gThiWB65o8YJ9sZ597h8e4zvok4IImQY98TyxLEpbzzjw3MsnjAC2uUC+r0s7je/RCqblsj7kVKuw/AxVT8pwqWcD4r0ACPNSawN
# DATA EepLPD7ehRZwJIKEAgZUrYb7N55ZIwCY3TyUxak2UlC6on93AW1mMSFnKqarJcydC2PyIvjZrCCco8052uYdbXaVcj4252M742Lj
# DATA Sp/cJQlOy5RcZnoYAVG5YWMaF9s1Qg0uiTyX82TpvSew93mTNZafmrxvhmfC6vdTQGdZKKa7si5l1LjTUGf1DTlsh9pbZsBdPC9Q
# DATA u/Z2OsNTAXcSQAa4U98twN1SbJwvlzU4rrwx5E5288BdiA/CGBMKMlSKOa/mHIjqgcx7qENY8Nk1yoz9wrZ27xALmby/qFFe7eXz
# DATA fX7kcfQUPVHXeop+WfNYjR97m+4+sp+plde4CVci6rRpit20ZKlNn11Ine26O+xTKN4nZHmOoqOSLfmsdJ2lE4BD6DDxfG5p4UTB
# DATA 4vSGtTFNk5TpjlVn6iwoTphe8cBNQRt3vDg0uG8Rj71y92t1bX6x2nbmMeCSCqxaKXO9s1o49VEzDb9Ue3I7+ZoKvWklw06haBX2
# DATA Aln4T6XrG1EcBzJVZNXs8WwC0LssbCcp66daAtkbQOSeE+M5Q8hRLxJ1JmFvaiHk3tPXiid/e/z9ya9Ofg2I3PHvF9Fx/7wU/0Zf
# DATA vqanvjz54uRXuOzRP1/Txd/x318BHEdXvj3+6uTvDBLum+OvlUI6FL7G0E6lIdth4m68qc+WeeiZOuP9dXgQem90YzmLJaL3al8J
# DATA z357kzgadakD4W+HyWTQNdY/PN+zsfhO4UoQ19ngiOm6CVzaQhFlp0G2QKF6HjwVPaWG1l2LkHsdAhqsNeHx38KTcBy5bEZgOoWr
# DATA 5sgtL5rLg8n1KTpMLsjg1Fxf9fXTYHL3Q5EEvwygHG++ItuR/qUxQVxXGM3RYBxQbrOiu3CgnORZyGbOCJ2bzKvMdEobNmoyNZQO
# DATA iiwXXVF4gY+GN/S7bG3vz0JqFNOI+rYfx+mTAqwfevr+g5966ThSpAwcf6e0KVWYGdtAcC1ON6DNLa+jq02cpW3wpmDnlifGoeec
# DATA 9XBJ1oPG0p3ZaHghXIhXZzBckr2wkbmwpbVwdcaCVNJlmWEMhZvZ0C6DYmdlA0BzWCTuRmNwqMiUMQO1ySGeza/Ilk4yHM7QXWMB
# DATA 7x3MIDrssGBJkZTypRPZI/4kYgeFeP+QYanabE8jPRUZX+/FEz5Fm6YbE+4A0kqVb1bDxChDDsginIifQ/3ao7lyzAcceEfQe8kn
# DATA NKJ5nLwOZWDSm5a8hzreckBBwcLmncALdoucFdAIMqNpwSQz5Ad0cSAd3KdMjjviPea0j8Rdw3s5oxFzdHBCHq0LIDJVJShXHfPO
# DATA Me8c8+4SmXcbjl5nOti1ziy/8pnGRXhUzzrPcAA8B8BzADwHwHMAPAfAcwA8B8BzADwHwHMAPAfAcwA8B8BzADwHwHMAPAfAcwA8
# DATA B8BzADwHwHMAPAfAcwA8B8BzADwHwLsxALyKX+1WK2cH4FWfKQDeshXojSh4Fi+ukuHo5DRalu+NOYXSoJnLrlrQagTRHFmtUqEC
# DATA qK0hq1mvbp351c1Ku1Kvnv3VlfqZX11tNtq17tlfXa2e+dX1Sqtaa5z91bXytZV1rXFtZR3Urq2s6/61lXWuXbeaV5nhuXa93avP
# DATA m+G5dr3dq8+b4bl2vd2rz924ytdW1rl2fbVlnWvXV1vWuXZ9tWVtt+tKUL/KDLfb9ZavPm+G2+16y1efN8Ptdr3lq8/duMrXVtZ2
# DATA u77isrbb9RWXtd2ur7is7XZd9WtXaiq0zvzq82a43a63fPV5M9xu11u++tyNq3xtZW236ysua7tdX3FZ2+36Ssradj1Uyl61UekH
# DATA 9fJBI3ibvuadDo12Pah1lj5WqzX4sWp98bEaHB2NbcwxNQGx4PJ+PRek36xWK4sxCcqBVwmCfqU8rAZeuV8pz+VGO4iCdmMpkr15
# DATA Jpp6NaOpiz/Hoqk3y2EU1PM0db9V9StBjqY+x1cHTb0dtTq9jKYeVOr1WtvQ1MNWuxeWM5p6zQ86lfKl09TZGVxs8yZ94+mUxXaN
# DATA Rc+8rU1xWNvPzAPRzVLcsmU3vVGjwRs0sT2TmeiLux3r8LPKa/gg2GbbMurWtoyVQHcr1PWsdSku5bQMzLKLrhF8LKEfdpPDV1r0
# DATA I/6UPVWKn5foVUO4wFYswVYWglufh1mAntpqqvevybKV+XW8ZPeBWuvVNcwsA6i9oJmnuzB3oiC/vF1eDVu3S2qNO3xZXWMnN/vV
# DATA HVTdQdUdVN1B1R1U3UHVHVTdQdUdVN1B1R1U3UHVXzCoemYxKu2GnV1j31GqvYei/ZEJf9wRYhV32WwrD44YVy6iIsVh0o32BF1B
# DATA F2WbLRp1dk1EJoqwQfYqQVAP+CpmeSKblu5pNjpPjRXiXP2GRqkB6YgYXBBTCLPtNSXweKhgI9kvdXlBMu0iZC5MfEE157ZRSmmo
# DATA jnbKhXptF8YRDqrs3P75h+q/V/b+6i/w74SD+ej2foHK1eK0c9l6i3B6qArsfXYQjuLBIHylUhgPZjTtT1+pFiAZ90rw+c85KjyN
# DATA NXH5SOPpH83296NUxkUWIPMe3nvvFYON70TxYAdveHk+e35U8ptMk38rfl2g9a+z/E+mwzsXigQgAjg0yUcQmh8/jgUq75cqOkh0
# DATA zoolglFBBC+gqSdCh/xCVWegiTeFPN+UzGVdg0RJCJItCkjPmZBpyNLV19aZU5zBcW+FJfuZmWhAIm1Onpaezir57h2MLHBczWnk
# DATA QOxDJQBKLrbkDcdYBoK/LOQFOpxOndOp20anbk7MxSnWOcW6JZo/q1kWN0XJzhtP0E5ZQysfJyNldy8v6bY/gzQuhJlWabcpsMUI
# DATA vNm4E6ugMb9jNVYtVsU02nlJujxaa0GOztzXr9x9gKGJuhYdcfGGa7mpn8m4rRTTMvIVbOCECfXAAAJ1g2WcIqvoT1mgXoJLoeXr
# DATA yZivp7p3IBYLrSmlNgfElmc9yThPKFtRnCNo41NSYhjXmkPIR/6SHkcnegqImsh6oacyD9NItUqpj9P9Y2UXsdxepnSrhkad/kfG
# DATA kPK0IQXFOuB9RKmY5sNCPVE5FLOORcn7GUbOhUc6/Rl0i7X+mDJXSh5PGnIDreCBBYAqntpCjiqcWRRkXEKhT3pu9LGMWYkRYQYV
# DATA 06vMWYJ0XY7cU1285Ijq1bmxmNyYJmPFNuC6kkxYTQ7qZ+lsjBEaW46h50x1rRN1rf5/Gj4RuAKsQrZnMPkaH6lC1YNLeBgeZRaV
# DATA DEASe/iqvccROzJ13BjsGlqmGIOI7SGH61Y8XZdsfj/e9klCmdbGYBhynaN5g074u/CgeJZtr1UBmQaV1wsUGiqLdlGUsLA15pJj
# DATA KbmwS114bMg2SlBOJ0Bk6DT8SU8wMkE5zbphQGeYtTJjqjHVTptyKhuozxkkR+z1nYesiTLY8y9wlo06zkB1Buo2BqozR18cc3Sl
# DATA mXnDhZXtBf5FhNkgZ6dKi6G/p30ekGCrKAs1e4T1ehQK66bKLz9baqKnAR2srRyCm+MtMndfpQ56vqXq42i5TV7N8twmL3XULBzw
# DATA t2XtZfGYmLT+TgK3lLzxaNTR0VHqS3d/snDKjD34ZPOsEPK2nuUvnK45CJjeSKO1sl9XNmNfK09z/mhjjA225eLNyirT8sDM65iN
# DATA LVvSMDhpsIc9qqcLBvOVNzDz5qjl4JvDV8zXhddnMWr+ot62VIoFYtephI+RenGBIjKJyHQJ22R1K8DHXHvH6VdpCpoA3K/efTQU
# DATA 4DflpqEhc3NjLd9QEZEP8rMWlgEH9X0cJeMBtdAPeN0DeZHNP1jNTBEXRSY5pxOeNxynISquBr0Za3EeKc1RVqWno6smf8bYx+xB
# DATA l6dipskMAzshZMbJWBLMUlRXpUp7TcQeTMiI7EzXR+w+rzd4KSz+Ix09dVFm0myBeyGqEucRcvJwwqrZyeGIpmz0UzyEHLqurEtj
# DATA c18me4uxeQFFih032VnxZ7Xi56uc8zM7P/O5DfiV04XL8zMbnvg8j8Ng1W4k5usq+Mt65Zd+eOPpWPbt8Co4mTJRMku1r/UUnnEW
# DATA jOn3rEsG4Ns8DcDsbww0Nkb/B9wNImJ5gLG+IWMsm2nCPFdYrbLjN+W4X80gVuvwMs3jj6vvRamz2cZ++zWM4sWU8Vq6SR2+MWJC
# DATA GeY7b8Wvn4qYtoLJ54G+aOJZO61Ygi0407zqr6B/FFW5gD0h1F4pE9ZH2jxuYaf1lYw3fVp0q5vGljdyZB3YkDoG6jvm4ojdOTZq
# DATA fNrNc8blu4ndPS8li0kv09hR3YBJ/YZGJXMHMYl4zUJ7pp9dQLVZK5AOeBDORjQfwoJAOs0zqk36u4DTsNnFawQWZQg9+wRkZiCk
# DATA pZcpefdw+SAme8deJGNLKHraUasZnqxHqKMOPUXNxAaPUAA2Ryk2rPGsg2dsYkTxWoUylCZhrOhNYEmHY+mp58ozc6Co3jHbRJLL
# DATA WMs9YpA8i1zkrNglj+ZwTEs4TLzCNg9iYqZVN4kEH6Vmfh44UYeoZJQZjAztTBXex4xCp3Oyn7dZkwXMnqVxB16eOLGQ2cf/7eTL
# DATA 4z+c/COo1sd/OvnN8XfHX5381gM7m3741+NvTn67SM/+p+Pvj/9M9/398Xcnv6W7j/9AD/8b3furk98UPPr0PT35++PvT34NijaC
# DATA FpL2r+jvb46/YY72F/TIv9AtIGn/0aO7wOv+DQX7DQX7FZ4+/h1F64/8JAXxO/r7O2C5T75wdO2bPyGkTiwZRkWQ5QSRpblT3Fd1
# DATA qJkChDfgZWBeLX+gRohQ27QFQYKxc4rMuPEgUrwwRbui3m+iofbMBsuM1rUU7Yd4iPqgyKGzc/O9rHu4ani2VSKXR8xWtSq1Znp8
# DATA gStmOn93Owqz7vp1+sKVsR3RWH+RqGwKl9nVsR7J1NaKhUndC8rK3qDQLpyUfb+fQKc+BMScxtSRtl8pg9ntpIiS3JtQuS3sARef
# DATA L1ks1EkdRIM7iGuft0mRfZfaXqowld5Qb07Zpv6ttmCy1nRd7OtTI++w125YP+ewrvHW243mL4bn9gpH8oscyDcax7caxq9kFJea
# DATA aJKe7fa91qZyGYBqk0bZHroqedx5K48Pl3NBdlJSGvZZKiOc9iUNPWyE7MuSraw+0/Q8FDLtpH807Q+zArP2QoY6NxSyGEPxJkTq
# DATA 9xPPRFfAu5q5zLEZJZ60muVw3pJ3j39kge5UyMSs6CxLWKpXRUDpNBmTtdVXFNxp2EaGyQE7sR6yVBlANuVXJ05Fn0JnaQfOCMeX
# DATA dnxpx5e+RL70RkPKRvOVDQ3fq7Hdz2K6X4Dl7kDSDiTtQNIOJO1A0g4k7UDSDiTtQNIOJO1A0g4k7UDSDiTtQNIOJO1A0g4k7UDS
# DATA DiTtQNIOJO1A0g4k7UDSDiTtQNIOJH1jQNK1SjUMgjOCpHvVXrkXPEMgabPivBE92s4PuFiDoF8vVw6q1fLb9P0X8/kYBa0leKum
# DATA 5zdr/aBWP2gCb9XMP9bxu42uP//Y0K8FXoUerZaLfsOrVOmDV20WazWvSv+n3xrFplereoBn+cVqk69VcHvgVVte1cfduFz2Wl6t
# DATA Waz49lt5J2SebVXtBmG9vIxttaRuBIhP48CvzAPa2vW23+4sC6W2AOOzKWnVPDJYwrUAXvWs+lbzJPMoDBrthRhWKvXzx7DiV7MY
# DATA BtULjmGrdQExbNazGDbqFxvDaqNy/hhWuUlcUinXqJGcO4a1auXySjnwm+ePYVAOLq+Ug5Z/ATFsNC+4lLcB6ckgpEF6Mp5ZIL1W
# DATA LfCrrTxIbx6bx1fCeZBer9uKggykVw+DqNE0IL1Oo92lOboB6bXIOq42Lx2kx9s/i+us+1J1jk/3ufXQIosu5xLym/lZj84EtrHg
# DATA sqW8x6bHnWKlG+3v5kKeI/S9FdG4HocFifu887vKrm9Z8mY43/z6vQqZJ2ubrqmVtPnO/tyqlXQE4+mNRznL3TgWcMRA+8KxMay4
# DATA 5RJQbZkDmv1wVnjKC7aI51O1KV8aKAzLK9HA8sry7VALrygh1mSzWrN8MlF1Y7BLmKzioNNaDd3LSrhgl8maWcRibVPJtaqRcnav
# DATA LxyeCqDWr5xGZQW13XzUQQAdBNBBAB0E0EEAHQTQQQAdBNBBAB0E0EEAHQTwBYMAoi6oieIeW6eFEIc+C5DwnRRYhq18R/KDT4ft
# DATA SW2Ju//THn4sorbc4UBEPGJPDW/qK8Xt5+VCpVAr1KmPjHvzPaS6bXdXP27uvsOvMxVxZ1SIwX8b6W5vTz1h9Xq7d0ZrcwkAOT1i
# DATA ZfFT75FR8une3af6DdKT0RVl5z5V3Rn9B3qdPccY4+jYzu5nuZy8w4eAta3IGbo7l6rR3l1KEB+/hDHK83Y0Pz4HhySU5OSnwvxR
# DATA 0NwrKQjeLptz+Wnoh7fUeT90FFmt3KNRlyVk5ZQx1Udh4D2UQ8dIwpg6WMbcmYRN2eIFcu8v1Nt3xfJfXjanpGSa7O8PcikpxNTO
# DATA UYskSRzoz/H9I1MECqiY7HGt1LZ/2oHOI5K7W9jP/fQWTSKoYic0ZEWUMaPOkRQav4beVn7Nb5ZfqVbLd/ZL+3QvjMWf4YZ7bNTv
# DATA 4NRCQQUo29BxeVffHT0dJyMItoWDh+Fw/DjJP1v2F599uVSuI0KUkBEV0c4+AtNf5G4o6cUjXtnEneyB2pFPyXhnWYgNKiYpwAeS
# DATA mSyYCLjjDj687DOzMel5TS5STrz+5YfNO1wX96yJDEq6UC1jBU4AkHCjJFzXPldzElbG1whGXR0+y+r+HVU1PtdtgKfAU2w34iK8
# DATA d3/vMB7RxKrEp8q5Xj6d/vKX6uJh1H4ST+2fpLe4vzvt0zjtvTGZcO2WI+nWOI30cRZJPfjlLzEfvHefIhQehjHN/jj70E8PMU4u
# DATA qcxbtqJkbDUi6R+lodz5nGf7dp5IGUmc8+bF4vF1ET0SBR5IH8op7nbkRTRN022T+h0zlV3S1fH5uHhA07pcp4ciM4/JkLdrxZIC
# DATA VaWwJEis8dMjJijrOc7a16TVSzDiUzOHap2WjdOyWaZlkz9o7URtnKjNpqI2KwXIL0vs5g2su/DoCrWJUWTLtmjhm+sTULsKlXEx
# DATA BejyY3zwdlAc6e1hPJpNo9N0rPWzpnMyF4zkslINn5eElr0hShO6sk7CWh/zpWjzcV0oxh+hy+L8Tlg4g0qHF9D6stLExUkByP35
# DATA jDHrSVZOmB/ZLOUla8kbngKV+c58RmgPTpYV5tYs6fygP6duvf5d/ubv8vPZjAcrW72rsvm7Krl38YPVrd5V3fxd1dy7+MHaVu+q
# DATA bf6u2oLU+t1gq3cFm78ryL2LH6xv9a765u+q597FDza2eldj83c1FvTf7zbNu7S+imnDK9XV7enrcyCmrocKQbpoJSJrtKG+74mg
# DATA lXB0hqZy0oHJCInZA7DJPEkfQmppkuvyJAS/4FULXsDDUQMUrWjEQqoedhBw0AIUHhoSmBUxGqiW+0899K8MM7Bkv4y3PVOVomEK
# DATA 8watCIZBEGGK1bi9HtgGUubPvpiQg7a6qdP6qZObKT2fM6VtQazXLgvKm7uyfV6XgfC05DcvmNtpi5cuhXWuxMmyhiCfPDQtVbgo
# DATA kBlfg5W9AeKoz4hY4Iby5l62c1AbV+K11PNlObFDuUOTaahoQiXJGFr3lEJrOGGRKzhGyRjC02RWkX3F/FNeexGx1rFM43lrF3QY
# DATA MU/nXU0FPKAKKlNu5Ak9FVI8oHccYCeiUIH2wSZj+Ul6OTNyoMunxdC3z0WYfawZOacde5WS6ddjKeWqpTOWnLG0zFjKdVXOzfzC
# DATA u5lXGlnXr6muaz5V55BlpY/gARjRfbwZKdNYH0/QNCEDPNfI9mc0P2ZX8yRSGtgL8t7UXIwCuKUMnqgpPtehOcdyzmpYFFE399G4
# DATA qpsxj0hUukZfGcNm0ut54UESd3n1c5TEKbvEJ1pTW7qDDDyeJUwrupW8RzREez0KTUTUU14nlaPEGHwHEpeU9y8ikCOjBU49y6yd
# DATA UqOfTcVwYxk5ML+7mgiHGJe895TOtjeMO5Nk3GcHjMLHRWGH3fJ4nnIAutXovpZ74jN3T8i2xkipwetMeRRNxYxIM+nnQYKNLFPQ
# DATA fGUD3jhkqKHV7WmAXsm7h8ykoOPxWIG3EQS75O54WNjGVUZvh3KXXeYezkigLx4hdzT6XdLNqfIO6W28Mr4mee+HsGuEW7yfGNV5
# DATA XGVzi0oCZrEUsMbOU6lLJZ8mw2QySQ6VvrdUf14l10XDVd+TTBxhX2cy60ADhjHo4rvKDvFmaROGu4GmU1Fh4FOU5XXpeZPl+dkz
# DATA hgWeBUDOgCw6noJEsBbFAlWK8AkGqSkPYX0yGWzDktokJg1s6qViGtLtPZxQR1Mw46BUB+AQBROAFz2JGD6PmkfZOJRCYvI0WZb7
# DATA qMoDkOgpMrMRBmasKSXjdD6RYk+dRgp6Xeo5r1whPpKjkguzeY8wos2DTW4jrdXrFrXjGMPcSq/yOidyfqHElMKazMv8yvzKc77W
# DATA l9fSL9KsTOO72Nfwcok0moyFJcwCbkQX+zZeMHnIJWsq6xSdjtUJo6Vc7Ft56QT7vlc3zPwLb88G5/TFP7+znwxxSW/rJskktfmW
# DATA /3z8/cnfAkh58o/MnfwVEy6/OPnt8X8HUfL4m+OvFwGX/8wES+Apv/COv8U/DLP89vibk7/1GH35xcnf058vhXCpAqYXMdbyOwr8
# DATA 6+M/a3olgzHptm9Bufz65B/otz86hOXNn7c9kpnWJIGRxKYwFo2S2X5/yowckZlWw+sgnkJdQ04Rm4nYbKRtFzKlMOqFDG+VAZ8t
# DATA mFRmbsCgwCwM+QzqWn7lI95xQX1hPPA+IYuRjShHsszmcLoXuGqM5dKCuTygJdfL1Jo/6moqyKP8zais5tYHquZieLtImiUZqyyk
# DATA oNYwZa8JNYmxI1luUFoXDrK8p7ZWDah5HBUPw8GTjNREZjV4O8D/qGTB1u2EOG5Eo+wE8mwKrxN2MUIYaNQoisjIxwI81csjnhso
# DATA ChLOz48XSJan1LzVZsmy5nRdRMtTEuF4lm6MP88Yr2GWZx3aXwjX7JUN65czqm80qG8zpl/BkC71ckkOmAH9GtvPZRAulyTVo3ko
# DATA fWL2XKiWSSW5iGWB1zlDZHvcwTiLFHNyl0WZNz6rhyeJgAKlb2pj3ZzjG3LcRjnU3iZwy5yjG1FSyTDan+zuxlY/75Dm2FgDFuWD
# DATA VKiA3k/TzISSkZ8sN+zy7lHMYhgCgiaMR7y2ZGiXsHZieYHyDKPQeCHrnoWGVL7VbkRj5DAms+GwH3EsQo9NE95g14sc7dLRLh3t
# DATA 8hJpl5sMMRtNaTayia/avD+LdX9u494hLx3y0iEvHfLSIS8d8tIhLx3y0iEvHfLSIS8d8tIhLx3y0iEvHfLSIS8d8tIhLx3y0iEv
# DATA HfLSIS8d8tIhLx3y0iEvHfLyxiAvK7VaGNTPirxsRq127xlCXi5Zed4WflmreLV63aN88/xqeeCXA89vlN+tNZpeozmoNCtetTnH
# DATA taR724s4zKHfqnoVyujALzbp75bXqhdrQdH3ixUKP/jFezWfwm4Gg3q16JcbXrPh+ZVGMaBbasUqvb5VrATFamOuTIKo0e4u8gGr
# DATA FO3Gp35QLgZlr9L0vfK0Vm165YNG8+1aNR9GvdPsNiqLYTRrXlArf1qslBvFJkWqUiv6lBcUowAxLTYbp5A1TeQWOHp+U17XiSeY
# DATA LXW4+OscCa/DRetLzZ0IqDAX327QrNVqZ6Dlcf3VtDxpChYtr10Poqq/AS2v3o1ytLyo0Q1a7YyWF/TqsK0NLa/arjUrGS2v2aj5
# DATA fnTptDyu9sX1hgF79+d801RUOHv5uRWAtg1y7DRJ9CLOTeXrov8Pf6iF3zltDWG5sbMK/mbF8nQKnw3Zkwe3g+zVFiF7WTBbQPa0
# DATA A3JlHtk5rTJUYexU/bM9RhW209gYMIPYim0EeuxWC1zl1ey7LF8LdlatMSdOyQlDtHPwOQefc/A5B59z8DkHn3PwOQefc/A5B59z
# DATA 8DkHn3uB4HOcNpxGKGqbh9L42roBjRFEkkMsN7S0P/UMfQy9wWDv7s5gge+kUryrO7LXKJinH8m05ucePuy+PMhXMq75u6VPknhE
# DATA AXxI/4EPdceYlx/e0sfOs7iUpk+Rrx/e+vHCiXQVwMv4rElR980OBR2qBj9ptpJTCHcHq9ccrHYHql+QA9Xb6oVf70Fr9ktmrrRF
# DATA HNEgp4W5nyRdnC322E9ojtkySQKBrNHZvu7z2c/CGUX++4K12pcdJL9o1fbl5/KX6rdvcEw+89Ma/fBIBOpQ2lp2UlUOozHzOKIo
# DATA pMkwghAMH62VqsYn4JX7jYksohuYP1+enRwvQAaZbM2ssfOcEXqm8AAnvR4c0/pAs+geInCpavyK+cPn24iIL1QTOZAbZtbJ9YjV
# DATA XMdpVvO8M6icQbVEjS6rUE6wxgnWnNWOWmmvXY6QDffpuhmQJSXaFayB0U+myf4kHPctUfFr0027AIAljcs/VjI01ui1pWaxGAMI
# DATA 5AIFi9XYrwfzYTjmzLHG/GXKtxeiWvwBy3tL30i1EQop6PkuQbj4Tdjq/KKRFz2lfPTS0YXLB7No8TujdDYIp6JefqSSd4iEjqkT
# DATA 73nU3w0GlyFbPGNNpanmzsxYA3yuNVzsewNRnobEd9cTEXo9ztHwd7HvYvrjg2iSshQTVqqYby+yMMw2KoYxGfCzMTXI6ILVqBtZ
# DATA JzpnQVNxhuDBCgNEDO4LloieY01m0zIJMu+YpIe0VpA3PDLmh/Q2BkeZASBtRXWzHJQpymNyYNcf1YSOMvUpGdDkxFG6QlqqA8Ci
# DATA 1pWydKmgCsTiUt4jCHxHI4/BK6MOFZSWn+op6gHlfcEoZCWqd9aSplh4OtJaSTwjmszabYjkc7kwkxjVJBkwvljGAdE4mswg5OXp
# DATA TDM6Xsq9GckLzGJ3qHRTN0M9Pj/TD8ugcBMQNwFZmIDkLUw3BXFTkPwUZOXE4rq1NBWvg5kW/XDMsOEQMwxbHDuNlO6eloKcE4tk
# DATA 1I5Wh1Too0gmM5bO49QWgMRYOTgEP2kmuJB5iUdpsTNqytR3USkcREuUHjdV2+TUju++yUubWbzbR9nsiLnL7Vk86BotPhUZdjQu
# DATA uo3V4VELQK/R27Laz8AqfFIWlrKA9I8ZPNtcYRWBPrNiuGeTxVnZvUJDt5WUPARcvddsIYBVqj6/Khsj1MutO0zPaj/1asI9bGb4
# DATA YQ0eYyw1G3Uf25aJcuTO304TVHWY4S3+tPrOziAetjmi+LD6PuqYE2zKojvfkI/ZvbclbXfnMOXa1pTVeNvUxIiyxtDMlS42A0uz
# DATA V2ekM8s5nHTN9JQ3P8hEVeVjPh/mwFy8k9p0B7KzQCa2M7695j0ZmmTMx9tkKpQjq3cfxsxq6kYME6LWWhUvwTBJp4MjBb/ET7AS
# DATA jRQ7r9UIryseTWUIjEQOE7sk036i9ERDgZ5r8VgGio+M1Cy1XJ4Wa/e2ksL0YJkp61Ad1LraDKxvkYEf0Jx4wL77eNKh6WKWhZij
# DATA UscAFJfd0alZDjwl1C18orboUE92n1cJ2DbmvZUw24dJG49Q7xdJnaaieJLKopmigHFZXER2Wa1ky/xqrc0v0+Qkw34CyU9qF/uR
# DATA ySp4E/iefB4ZBJdkZMn7gMbMgscqeTEZYUfK/6QgYtSdCyVOdquIO0xz5mnYYIxb1L2IrDIdz5YZ1VibUaoXk2x6G34cMefjkVWr
# DATA +NVUIQ4plik7YsLJQK2eat8MnAjYBhdCq1ZWuniajZ/h/ds/yvyFEZYAsSdfyLkAjnGfx+0QkrqMruCbrrVNBlu0yXcBokOfRu2u
# DATA SIkuCuTK1Db7MjU3odapjLRW3qIwPcLinibC0SNk84v0MOen2CIpMF7WjPw6K5hf2byGvZtQEdMYOYiO2E2Q1bEB/ZJZOMq7Kw4/
# DATA mt1SE2RPXGasIUOoh2eHlV5EVYuiYm1BHRgnchJVR8laERcUaISTuLM03/IDseytswdic0Wy4e77id4Fp5Wn2QRTu9PgFFElqSjR
# DATA Or9LpzHEnhcHRMYSG0dToHltlNj/JSAx7/gPx195jPUC/evPJ//l+KvjPx9/s4gR+3+Ovz7+tnj8JwDATn4NANm/ARd28iu6/q/H
# DATA 39Hfv6O/vz/+/fH33smXEjqC/gbQsa+O/3Tym+NvT76kf3+LN4FFRm+mML6iEL7SYLI/H3/laGLPAAV6JCs/2MfTUSr1GQV6HCVj
# DATA 5jcyYJ2Hdmp7YiB2Eyifs7cRA43lklZiuHwX+uhMWJ3fQD1ILBLy7DxeSxV7C+YSs9tHRw4nZvtQVEdw1TSxfIFcLkYsHllruG/o
# DATA Wqp/WWSJjaY4BGj6WHyVkS6aXCRPLJwKoqAfpjScwoIlSzfp9RxObNNSu3Cm2P1w0MGqYyQLYEcZoDoc8k57XgIZ8DqJ18NUwmMu
# DATA HMv9mVUOkHSHw4gnvxhLeB0x/kXE9A2vG0fTJRixUyvdausk15aujyF2agocR8yN7hcxumue2NaD+guxKHJVA/oFj+cbL4ZsNZpf
# DATA 0WAuNdLOg2y71fU3nctAidlpFcew2sHRT+g5LD7kE4oUmFjqwsIi0ZqkvwMG+2CcClWJkzYN0ydqrwoiEI9wcgzH+FSWbIYSA8BI
# DATA huoD8LoUrKmbkZ2k2siw3tE2AeBTCTbawSbA2lZMBsISu2AG3YV4usweUNYAg49gB2D1Kn1CgZl4xHCOc22i+jXALm3sIZtNJ7GU
# DATA WTLqRJNR6jhijiPmOGKXzBHbaKTZ8ATGhsbxlRn5Z/M9XoCJ72hijibmaGKOJuZoYo4m5mhijibmaGKOJuZoYo4m5mhijibmaGKO
# DATA JuZoYo4m5mhijibmaGKOJuZoYo4m5mhijibmaGKOJnZzaGKdoLJIutqUJtbr1aLmM0QTs5edt8WI+UHVq7Yanxar5aJP+dOoFv2g
# DATA PijWgNXyP/X9ajHw/FrF88sVr1EpNjzchTv8JjBg+azr9lqtRm+BMAbAV63c8ir0jlrDq7WKLbpQ8Zp1BBl4ATBeno+wW3hdtZUP
# DATA Nqg3u83eEjBXtWyBuSqtwIC5/HK+PrRrjVq0JICgZgVQtchezcUqUVtGBqs0tn3eypdqteFVKR8qgdcs0l++P6zUfMojD5lb5ixe
# DATA nRC7FOnOWhD0g0ZzjnRmHlggndXPwCnjlmE4ZdzILE4Z1aNGI9yAUxb2qjlOWa/SbXTqFqesVe81Mk5Zt9mptWsZp6zSrFfrjUvn
# DATA lI2j6amUMowv+r4NMF+Wo6zKbrJSk5fHMKTtLpLATMgac5ab6daCH3oB/akE7HTMobkkRyUEFeHNnGoqVcaxVjHT3bm3V2rsC2Q3
# DATA 3pxtI56nNQgvna5CLn5rhvDcbdoF5pBdDtnlkF0O2eWQXQ7Z5ZBdDtnlkF0O2eWQXQ7Z9YIhu5TFYXG4uuFRuvdeOO2XeoOEJjYw
# DATA +z68hcNYlPofwaS5ra7x+ShclK80zYKhSq2Grc8Pb90b0wTvKVyU0eCIcuNlBP0y5UpvJnJhfDysZ+lcqbNWvIoEUhaQWvowV6gO
# DATA Z0GDDEHKsZuQD2njgIo5gyV6f46y5Y4db3vs2B03fl6PG58Fr3UDjiGz+077u9ZTtkTAysR76VHlJXytm3J4+Zk6w3cZwK38cesL
# DATA Jm3NVYazIrYsR2p2iFzldIYFgTyjCMgr1RXOrn717ps8wWddOa1Dx9UHQqEjpTcnB2FN9TkM6Yl2cojTztH+bAD5Pi07N4ScaNKD
# DATA Gn53NuEKGk6GWvpenYnnd+sI3CPbOibjl7fN6ihoShhlTw+LpG3W4pzCT+Tx5hSxTLDUOuC0Qc+O2wJOVLYjvLhLNtls0jbCky/I
# DATA UU8rDGdXObtqjVibXbmcrovTddnWoFqD27ocvZe/GSWH6P5FcaAd7ovGGiQ31MDmX72c2AXQtXgFQu0A0ddy2vA80aerPx1BbyFS
# DATA MizGLebtPNnfnSMBjXgdKAPtqCBMN6W/53BIlGjqkqEnM4xZ3rZcQp9NPYtsyRHjCHs5sx9XyNmLHwJAH1uwZYwtrjTY75waX/18
# DATA 1q/qCxmEq1leFmc7xtiuY0d5TYTZU8KUJrirMx0bZNQpcVWPmqjq7zlc2Np4+mtiOUdQUutLaK3K6SJq5FzVLUoSKtXdV2WvqYqn
# DATA WmO0tXyzS9K7xAeSAhp/FbP1tgRxPgqUxWyy2rctfKT06RXiJUSzN/qAb8D1ZDdgbtCslRI9jUXFhYc79DjaBfXpjHohaJWns/39
# DATA iD3QAEbwyoTqIJIJMBaAKrGqNEZhDnQEQMVA07iEgca+cdXuIKBCpvyM/fFUNNCDgUJwuG8YsVCggnGaykjejXssnTIV/SFWdvbU
# DATA Vt7IxEfk6CFNxNFYok6USRKxrDI8jYiMF46pzmGA25Tt9JwYu7kRzJm7ztxdae4umDbO4nUW72oT9oYoHN5n9T1oFvcwyMQjljFb
# DATA znfSfNlMCnASDWNGdBRWqe69KUzBheGGhc32Z3EXOMNsYKTQqL12ZwAQ8vA2bwLnoQkLAofmPhrXDdNU+554qP8pcwIwnk0SGjrC
# DATA qR5z2Q4fUgOfwYRSdkC4P4k0vnJxyFT6hxRSl4Zqkxy4qhYGTpYGhLgMe44i1oTzwikqNEX4jk1t12TI6Clvj8I7YkANKNdXzAhE
# DATA 4i054P1NisGp+bljzfDCRk4BhTyNJp0Y+x1zEFTJcC4YFu2zhAqVl6zkvQXOFnej7E1jaFcfNhffxQATECvhrns3mnI/y8mAaRNO
# DATA 5/xtOLhmIuvx4QawT9al8Z6WozT9vU7kB5i1afaO6vuhMlkQzT0NJsIjWH+kgh6kBaZjpIbaqY0uMZPeR2DoKY9ggqmNljyyTHhI
# DATA asPSjrpxJ5QSVPhMZOVCTbcwZ9FTGvMGR+tS+T4fKTbmF+NLdDrv8U5PdUhkNinAk8wK40Nd/Dx9VKScGPATZb6OoMSnxD8tRhon
# DATA Ka9UWfIeRdETpoTALcs8D+Ql36qqhVaszPFl2H8q3BCoLcJBrB3FYcqT2nB/lKRxukDmYEPsNJ3vxwl1TJyfWRfErWZrUjT7tPUY
# DATA dCGcaMvNrRoD3NvsxL4EMvR7qL56Hww11xBVV/Tf9TTlEijR93POcrRZKm+hy14CKfrdeMqzsgl1WxCCFCikYtZwzykCk5cAi34w
# DATA kHeig+TUZo2Lp1ndSwBF36MOSLd49FJdo6/LRQpv0aR7wezk533+ZnFx6KlpamNx/isgOMffHX918uvj707+8fhr7+QLIGro69d0
# DATA +ZuT3y6Scf6ZUTf/wlCb/N3Hf2RKjkc//er4d8dfn/yDCuV/BheHrn1/8rd4gl71W/rlz/TCP3onf5cj7VgwHYfGeQbIwgxmM9q1
# DATA wsiC5xdIj4JsQxUucI+7rUNAuQ+VRbUfsWLwEzicBSc81axEhozyIAqG4P5gPQHn3Sjs8Vsc/iY3x+T2ftX0G6swLg99I0nLukWu
# DATA Oz2eh83fipHD3MhTvUn/aNofXiTuhjfZ0rSnjxrf5RkBkHu8FRO3O+zNqSV24bwbTHKTNuaYXM+0xxo7RdR0mPuXQTgZqqWpbPIZ
# DATA p+KKXthDLfrpbNvKXIJKi3oxTOvIdIGDewF/s77+rTY+snZ0Xdib9TF3xBs3aG8xaGuwzXZj9YvhC76acfoih+mNRunNB+nLH6Ol
# DATA +plEmwH56trCZZBqTHqEkJzOJ0Tvv8g2MbA90U+GGgZjlYnMdGlAw2AXdjmhTEE3RIpUMZY7yWwibIpsfNUJl6Ps9BLkFQe/GbdG
# DATA TfFzY3BonOt69Dbjdko3dmeDSG+J5CUseBW9dBx14igtmPhn7GLlaB3E4nqNqLMNe9H0KOcKVOlgnC5johkF3JFE5RPkADUOUOMA
# DATA NRcPqDl94NhozrGJ/Xo19vdZzO/zWt8ORuNgNA5G42A0DkbjYDQORuNgNA5G42A0DkbjYDQORuNgNA5G42A0DkbjYDQORuNgNA5G
# DATA 42A0DkbjYDQORuNgNA5G42A0NwdGU61F1e5ZYTR+L3imYDRmuXlbEk210vSqtXKf8TOVmufXqm9Xg0o+Ozq9ZjlY5J/UKAHVWuNn
# DATA fqU6zz+pBZ1acxn/hEspH0y11fIqtcp/9FsVr1Ip05+G1/I/9YOm1/T8RsXzA5/eVfUqreqnFb9e9KtUhiDm1Ip+nW4p0je6qUY3
# DATA +fRA7T9WWvRoxatSCNXmpz68yDWvRvdU67l01aJmq15eBMRIhIpkwhd9vzn0a5QveFG9DDzPXFo7rW4r7CxLq0LPUCnGZH4odk2t
# DATA HGTsmlqrbFXgmnw5WlKbu52o3umdgR3DFdmwY7hNWOyYWqURBtVT2THtXrdXz7FjKD7NTttix1TrLQ5I2DHUSbTCyGLHBEG7Wrt0
# DATA dsyAWsGp8Bg4jT7PbjWUF4vjolK36Nhj516F/m3+0Da3G2w+ZEGejqSxeTO82U72Fi+LhXFdlZasn5KF5WGp0qvLn1xonrJoDFCG
# DATA R1HT++fINVLEcymmMGEZeYH8Ma5RSXYTxpXtz/GtNR4VRIMyzKc/6l9tYbL1ygPiSlrNBmWZz7r8HHtpRqwMyEFtHNTGQW0c1MZB
# DATA bRzUxkFtHNTGQW0c1MZBbRzU5gWD2miDUEv73Np9bd1oxvAb3evzqQv1WAF94NKu1VMpsyrV3t1Y9157bBLv3kE7//DW/UzNC4dV
# DATA LDmXEeWw0nTB9DXPrDEnH9y5YXdu2Dr54k4Pu9PDp50eXqk1eSmnil9HzYXSXBa4OVl8rfoTF6CXDq05vPkwip7wCUdps2fUmsvG
# DATA lotTm4uigVLlbssqCWWIVh9Uju5LkJ3T540VuG1MpdqdQHvOozlSNDi6BM25d0Y41DyVHjZVStmwl3uZQPUliM89ZteXSiOZIKo3
# DATA pzpBY0cR6tfdS9CdeyhHieEDJFNOJdnABS6lXFl77n2ctQ6NAB1anoxwMFnIvMReqNkkumD1OeWBMdLxmSZjThkgO9yqE2JOzVKG
# DATA oQuY5noQS6I+E4UXCXhIqM4d1ufeqJSpa3YnRzqjM1RDODgEt3AYsYQ8bsFCFRkag0HJezfumeZQAO5hsNgWlYrqCFGZeH36cRJh
# DATA wWpwJE9y93IYphIdTRRSarVcB0XlHY0N3lzRrqZJBZbYD1QA1DoomlJf+vANTtSJeOhk0qM9GlJWSQboXNHH/ambHOHkO28zoPGE
# DATA pQBopJ6X+JkbqR5GOA6oTnHLpFXukHHndNn4Z/zksUNOOvs9s9+dxf7cWezbIiWvUQeIF/PNQvR6juSbMcufKzgKRM9HHu/lXQOR
# DATA vGL5oBsvp3EZfMhM5Oii4ZC2HNRZyZDWJgU9bXqIY1WmOsjEj4VTlPBUZa4gsatBSlHtbgSx8fWJPAwaALbQaWjjPW8wG8ajZEZT
# DATA RGMTjaiSJxCxGUeDAaTdMYb2leI62V+jkveTtsjtk2GCTdfQUuqTSaowB8yz0W+3o/EWDDS+ixOjY/E+7CIKgmJHlZdqjWV2scnH
# DATA 50ci3oZwlEJLPUxZQl1aiNZ4HkLCerLu/eyG9nLvfktaUErmZcpL0SXvvSSdavtPxIWY/aNjfQcZJO0L7CUo31B/DdsAwvbUjVBV
# DATA Z9mQ+Zg87yIxVs/gbDVnq9kjg3O2vrjO1tXMyeuUcHyPFyt1fVYCbHz02oJSQlqP4QgH0G6T9pM5bwrsRmDAJDvRtOOw5D3IxABx
# DATA CkdU2gzah8uQnQahpR/IPk32HfTijpfSdL9jPCtt3kqWaQaK5uKGGpCcYnF8ZI1f1voQk1E4mWieEB8uwXvg9VliJKozjou0S7XO
# DATA jUrKn5SfTHmy9I8ZENFc4RwHdiTicORp5X5KBgMrBUsJkGbxnKuJfH5VtgSol1t3mI7SfurVhDvMzH2H1WeMmIOBXhqN4Q9NlDU3
# DATA fzvZDdyqksPV9+yz2cPILP60+s4222mskT0RK0XfeVtSleWDjMfaWygr0LafD0PDGlfhWpvR8nyGk65xwvOCv7jjVQ5aOTAHkuKd
# DATA wab1y1I6V6HJjHPinknAfIwlL8dssN2HiGM8gZAp6n1mtsJeKypNzoJIjBYxM9MapDSMDZNuxH78KexZGH7aghOUku1MhAPSSHVG
# DATA LDSkjeyp9wsacEu2f3VDX6pntsmxpZFPiskaLWEGwCuWu7kR0TOW03Xelt2qeLLKt2UJPVpdQroaSyE9GrMPNl9C1Iy5IxGPO7Av
# DATA 0Mrsk/0jbtDQk7qurH6LHWjWQPC8rIKI1GoC9VFMOVC62MGorJTzl42dgptfMA82LZgH4WTAorLhYKgL5lHSYxjriEY11kw9xCSP
# DATA RtD9/Nys5N07SGLMjCnvjVu/YLu+uVTG1L9gctZVs0RMD89dHnbEr6w8sr53y/L469XloXtxKY+/JoNloSObdTqzAavJYhFQnSRU
# DATA jUNPVhVLj3opXknAeWwaMkre29S6jgpUhGSGJPFAVI6H3Islw6HIP5NxMRSWGP0UIwfNevH5CypL0c0vpoebFtPDWbs935+9ziLW
# DATA qjeLRp8kR1kPpsW4St4HMU13uzPq6PdlKcrIJ+tVoczCA1Ob8qoTzoSOd+6ysKN98zuxNzftxF6PJ13eMTCCA4gax8hqPH1RvO7P
# DATA hnG3iIVClhhX5cGjTsqGPaSFprDMPwg1lzpb57d5eyhh09tRSGQ8qW0T0EKGe+jc5bSYoDOVVt7+k22Mtv1nrkje330/0RsOtQa3
# DATA mPxicfPSP0MtQ5qxIDt0KauF08thoj3THq+MhZb2kyiHQvs/jv/l5Mvj3538BqwyYMzo86+Ovz7+1+Pv6O/fMR7tjx7Dzr45/tPJ
# DATA bxbBaP+VMWpfHf+Jnv29R39xgMffFCjE4z/QN0af0f++P/7avMQmqdFNfz7+Gp8UR+1fQUXD++W93x//28k/OiraMwDlNtsceMtr
# DATA Mj3U2FVD5oZ4sZBXCzwz4m1WEUw8zQIANBTuBJaRoQ5A4AzoQMegGyiiK9XjyZT3jOG5nixhGacAPB1ryWlQlkdTEDvf4dNsXx93
# DATA EVdNT5svkMtDqNFoEQ6S/QzxxTsM+eXzHO7bvTjrpt+Mpxa+4+IYajCl1bkN1NBERnDOBodPO720Lpyf9p5gwL02GRfY0UXz/j6N
# DATA O2Z6WdBGVprgMBQyEoYskonuTu1pxfxGkcafQiUlyjon1vkqkE0ly5GTiD2LTJjVxwSGVESC18BgNV1gq62vl6uNmLlWdl2AtfXR
# DATA d4A1N/5f8PivIWxnGPZfiOW9qxnyL3zE32jA32K8v/zhXipiPulmlL9ZzecyuG35hPMgyRlioGMm1e0jhFSQM4yTmbxK4joVoFM6
# DATA DLHwZZbePOmX2lEKl1Y0wdIkJ5oG6uzYgopeN+4Zthsl+8hTJJMNmW0TZa7xthocWSGDgv0SUecJxiaFJuM6JtwrPjXMO4GENhen
# DATA vIcqnQqNi5dmo3QqpgLyJbMc7iiKGehZ0xmFMAxHsx4+T2wjQXle4Sdgm2ZyVExGDtnmkG0O2XaJyLYNRpeNJjqbmMRXaNefxaw/
# DATA r1XvwG0O3ObAbQ7c5sBtDtzmwG0O3ObAbQ7c5sBtDtzmwG0O3ObAbQ7c5sBtDtzmwG0O3ObAbQ7c5sBtDtzmwG0O3ObAbQ7cdmPA
# DATA bX5Q7VTLZwW3Bb161HuGwG35Nedt6W1kq3rVWvPTelCs1r1mtehXKwP6p1LxmoHnl+mXqudX6FO9WKkO6i0vqHutsldpfFqt0VWv
# DATA Gni1ytu+3/q02CxWG17FLwZzWRq1epVuew565jdq9WptGfSstVhylbJXKwf9oFE5qNbfpq/5F5iw8hS2CqWgUg+8hl/0m8NireHV
# DATA ml6jXPQb9KXm1epevUlfNo6YX12IWeADEtf4tFilQi0iL+rvUQCI7aBKF3K0ON7JmX9Z1GvUV2DuVAXuxBM+YfdUKn0lQ7/5DQbJ
# DATA sapBPd8CTLAUAAwbT54uI2s9ebjZzFf7Xo+/6/6X5VBZ/LXapHpDYWyJjeNmpLFx0iItbFwUNGtBkMfG0U21Sj2HjZsDyQk2rtVt
# DATA Zdi4WqceBI0MG9ftdNq9DBvX6lZb5ejSsXFof6dj46raKBCTQD+zgh+HZM75F4MfejX6U6U/9eCHdhBzvLh3hjSVmBawFRjx9d5n
# DATA xQ76asfcniYF5fKdeWeeuHsKzYPDAq+SrVgRU9EAvGr82aZLBaWalRdedZIPxtP7KXIGiZkvYVe1dvFpL2eeaacyqUJ//ECb/Owr
# DATA iqdkYXVyIDvtw6Z+ubKAnyuv5suZ3C/YObDGFDklgWwlOI6c48g5jpzjyDmOnOPIOY6c48g5jpzjyDmOnOPIvWAcOWVx5DuAeETh
# DATA 78He+/CWtDlK+MvyHYownA1sYn5463E4gQotP+LJzWheL/MFqhZvYjPdjr/7MuVGZ1j6kP4b3bNOib/x0/wxPH74vXDaL/EMfYfD
# DATA +ZFfChBCdrxvyaHxTPkWUlym29eouezYijtE7Q5Rb3KI2j7a5M5Su7PUa/SSr/eMtRwNLuizvktOWj805wKljhTyymrmUK8cWFWC
# DATA LHyWGHb0odJhlpO8EavsZ4cnx+ERJtNyeBJaKyPr5OTGGshviupxWxhRXRCo8OrQdOjoCJzu8Sa6x50wnYVKNg2fVt+JLpWyFrd+
# DATA IB9X30sdbDdJOKN/Ih+fBQXkLC+2FEG8v1oEUeeqiCCSUTY56kKHKBwdhGmmgIiTk9S8oCDeSdhtMhuPce4ZGw1wGM2biCxkCjyH
# DATA HGZnLxg1tajkUauOcXR4TkeHx8Pu5KjgRWF6xA3l/LqHc2m4MolKq/5dnGKoqclKpxq2w2QGMzIrm84s7VPNjVgkF2fQ5Qh1KHLV
# DATA bOZkRgSsStglgmFAQfXBvUMXkSlTKz0HPh4+Q/2Av7StmSfnUqfOEvAMFMwHGxfMQ6rqRbhVjqABbimH8sHmApXIOOLWw81GNxAG
# DATA yaDgqD9Cw9G6oThHCMUqKIZHY7YNkeGWmoYIDmBtS8a3eNBPZiw9en5911xSrqyUzty5vbtp5/ZejJ0z0PCYTSxlZJqg0JwPuwKn
# DATA yVg3nV48GUKcdDb2VMEkE5Zg419FveSQEjVJ2tLdTSJ8Zd2w2ahPRhXUDWwZj/MUSS7mV1Yi1iC5ZZE8Xl0kZriVMnk8CeOB6KWE
# DATA ZNaYQqHvUxgnsN8SyeEuTXtg5KFqGhrmJFTNQWlWAyaslWYyJYlM7E1EWAZHovZ27oLJR//mt5VHm7aVD2ROShPUeExV2BQMajcs
# DATA Z5q6yxYhGNY8jPN0FKoe45THe0zzwaPFxlyFzEpFM1yJhE9Z1BqlC8/puYtiLsYvrtbx8yAnoh933i3n3drEu2VXMefdct6tjb1Y
# DATA K51gl+PdYuEtA8ALvf0kEVE87du6sfq163xfONLg2R6wBaeW0E2xYUTtQ9bXct4mtTzDaKYR9t/zRFUtlO50hrvK7aUbpkxKUYoS
# DATA qnnedGXZFeP6qfDu2gl6bvRiw5gNpApvqx6GvOVVb+SNxrz1uuSvdpDxChJqeaLKdWxUy/J+MnWjiZl+cME15StCL+ye7iue73WG
# DATA q/1YfilgBwIFFkcTursU5O5f8GUpC8s4CmXTDQXxhpYvnOtlLTMJ5UdR4MNFOlWy+8o2XbJL0sRjMc/GNB5OZUP6bQninAaQGCkY
# DATA jKz2ZqtZPp6I+1WIsegHFlSiB6zXONJe2oLMGNiGY69IuB/GsusKW+IFI0Wzh5JnIHdZPS15XGgFHvwsIAuLV2ZBQq8y1dYxXgdr
# DATA ahyPBGOFMMkiNhKEWFBkBTUcGoOkY/tImqcI84VQoLRXEdPZPvi1vFMgW8NU09aRlqBkvcpMdnLGFuqRZ7YL6D1xY7ZhNF4WWf3c
# DATA G57ZUONMT2d6bmJ6Olvz+bU1V1qHN1Ctmk90mNMFi2bYwDJD34LZybEChXwSyTJhqq3Q7CGWXeLO9+apW998yVf+W87p3H2VetD5
# DATA hqWPBSJcc4SrKSf8rDOLciEc8Ld5Ee7543rSTDsJJgvyrqNRR8xvo3919ycLp/14Bx8V4oK4ufUUf+G0bCAsnh1b0fbYHBz8MDzi
# DATA 6Qv0nI1hdp+X7GRyNDKLgvAn7lNI4yNZXpS5E2iE4/CA5y4l7yEvZ021BaXuUfYZaiVcxuKMY4Nnfq0rxHo4WWma1rFRJZivTG88
# DATA HQ8Qaho/xdZ1WYaU6n3lcI8rN54yTBlVqINosD+j7sKGlf3zyZcnv2YsGQhi3/DnPwFdxtiw34Mohl9OvlyklP2v5sdfHX97/A1Q
# DATA ZP/GF35/8uXxn3Cp4B3/4fgrRpH9Gt9xA7/u5O/pD0Bkv6PXAWT2Df38FaPMvqUAvsNvJ19QMN8CVnbyhUdhfEUX/h4XgUZz7LJn
# DATA wjpE2njqBX8Iy5Xr2vsKiKTh5AlW+cJRVIDbg2alE547jkOZ/mCQoRkqjkrzGhL0MrzZiANjbfJZPGA2KrXokHdz0sQynAokNcJW
# DATA ferM1lLLBCYdyUDpoGW2rWh1GFeNLpsrlcsjl3VjOYeZmjt/rK5wRV2gl2HcM3dSpZOaOLlgeBnP8+OUNyCgOfDOMB1VRzDbrNQu
# DATA nGKmO5tezM+FA3EqpZ1+1J3JNpGBsOMh+cEgZ+7FPFZ79fygOIxHsLXDAVVu7CO5oz29jM4QK2wSUcACUohH6ILFDFSWkbTJgcE3
# DATA b1o1V5s4+aZ2XfiytZF39DJnAVyYBaC5ZdsP/C+Eg+gqB/2LHvM3GvK3HPEvfcCX+phLvE0vuxHN5zK4ZbkUe5HM0VPxSDGF20t6
# DATA +X17nA3TPsVyn9dN0Ohi7NM0lhEjjobhmBMur0UfJecGqHaCuoSlFo1Mkv2aPOJKvfeMOFu6IbaMc05VCo+yY4bXyYAPIIi4yw61
# DATA YUBFkCKWXhcHfvDyJ6PkUE5HdNXmUmCjxhEXdT+ZTcD+YgZV3I4HyCpYdwxaofGIcVMwFkQDgfFc5gyBAjmNkuXwKccxcxwzxzG7
# DATA RI7ZhiPNRlOeDezjqzPxz2Lhn9PAdyAzBzJzIDMHMnMgMwcycyAzBzJzIDMHMnMgMwcycyAzBzJzIDMHMnMgMwcycyAzBzJzIDMH
# DATA MnMgMwcycyAzBzJzIDMHMrsxILNKsxY0KmcFmfV6Ya/8DIHMcivO23LM6pQn5Vq/Xm8eVFu1t+vzCLJKVO/0FnOy7FNW1vpBs8Gf
# DATA q4CMqc81ylj+3Gx6PuVwtVYe+s1ykf5Vn339eQ7qRTnf7VWWQb0qzYUoVAKKQrnyqd8oe74PBJtX8ctTH27j5mn4sEYQNjpL3xTU
# DATA F3BofiMAl8yrVoqtmufXa4Cg+QFlnF9l8lutdcrrOtV6ezmtzIKoFTEdCCHQLzXaay0BmVFcMpAZRcqAzATHlrWAWrXXqGycv/Ul
# DATA r6qUG9mrqr5/ia+qCpFNXlWpNy7xVUHFTlWzfImvqjOKTqeqesEZuBVUjrs0DZWT3tGCytUq9Wqzm4fKzSPklkLlIj9qdIMMKhd0
# DATA 61GzaqBynXon6lhQuSq9t1m/dKic7C4syjKDHuaqPIPw9OqUsV2aYv7Zz8xD4d6KqDOPw8Ii/a22jP4G/2fj4LBQF/+nCnkYbgZ5
# DATA KzXWuTX19CwLdH6BxDbvdfkseDZVyeTCYXGLFa6vv2o3qQPr5p1e29lhHrtrsVS1GgxnZdUae24hzvlp0SVah44x5xhzjjHnGHOO
# DATA MecYc44x5xhzjjHnGHOOMecYcy8YYw51IZ7SDH8SQoudKtgdg53bu/uZmZOM0z2uJ9JL8fllXP3IavnS8PfummYf93b+gh9VDXf3
# DATA M8Wl08pFEEOVM1+MOBpzVy3G5Z3P5dXdmaw979kB/Uhwd7iUIfCYSydLOva9RX/3R37wsh8gOjq0uxJAe0bzRRSqiRnLzbIC7SiK
# DATA uil4d/oZQPJEhiA12ku96FA6kLGcyhOxL7rEJxhzyUFG4xTjnjbrJ3ixZJUsPu3whG63JIsPOzth4aAQUyGELytD+2D3RzsxNY3y
# DATA a/XyK/5uoYxNX9zqsf60N9y7uzO8u+fXauXXPrz1PlVJPmLJoSKDlOHD+dQbJDRnHd6ul3d/WKnt0gysy3pWO5XCh7fKuJsf088M
# DATA f0g3Lt50J6s5kuWoATspx1pVHTiP9jh+O0g9owb//Yt/Qsamd3Dl5b1lhbkTv5ovxNf84JWyzk0O9c7nu6VPknhEzzK4UCKtPr68
# DATA 5JW9eBSnfSWK6ge6MHFaVhwuAkD86QgqE4IDwPMMPdyZqzBFXSt27WpBjYfrkcmWXYrkHS5wKominlXQ86+tMxm55aHxZOF8hnGQ
# DATA jCF16FgrZ2hxCx2yZivqSmfmXRS4Pg9dmj5FP2PFUcJ+pMPUD9GAi7AMplEfRHNKEU4pYr1ShHVM0elFOL2IrfUiVuqUXoqOxIPZ
# DATA NGsAvGtLa3rKyG5EJW6ijNFV6NiLsSIy7hOxYuaU63Ep063X95vOy1wwQu/l1itqwVwJ16/Qo1cDLivST3GynHlIRth7R428pynp
# DATA m2BMlLIrmZJ+rbxMSr9qS+k3KmVbS98PVkvpWwYNos8Rp4kJzaq4WuXl9HM3W/lmB7Ggls8xu1sta/tjta5+jeNZC06/s85h1peE
# DATA uaC9rw8wUrr5IOJdZRQLMwgth26VX1TOZEwoTBo4Tfly046P+UzIldN72XjGQ6FMQO5al+cK5GJe+xDjJrd4+63Z1ct5qRx89Gig
# DATA nVA3kXtz/qcM75mVy0o6gvRkChPw7CIR3oV/T6RulLGiLXlbOcNozHRpQmfZ/blOns0gCH/kblECvFSFWXsGkjOsp8FwAxZz0AyC
# DATA VRo0edEZmwq2yP9azgmTDMzNHzAS6hUK9m3pIciGgJ3KN3j2xS3yFoabl7h5ySnzkpz96aYmbmpy+ozjWiXuMMajgutIIHMGmcrd
# DATA m2YiIsAD1nwybY1KL0xZ5AqCU6w5ZkSoCqKcNgzFcWmE0LRYw/zkYg69gG02NvZbeLS2ASZ8zQ9EeC4SwixcpWjflBiq0KmZ0jCj
# DATA i7In/XSGaO7zb7P0iMbcETO9KIHSWRQUhEimR3qgZSA9dxfpEx3ouJ9Mk/1JOOahehzBkFbyvvGEpcckiflhbxoyVvm9ZCLKumqs
# DATA m4ebCiLZsvwktWKOWDg07sjQtx0qDDK2CaqOTXz3WJ06BIoc+nD3hJ8mWIl+aONF4SEHYYCl1uDbWxf7uMtW3drIzxuPkgKDFBCI
# DATA cGoIwlDxnxrQc4cF4RT+QmsSZ8p6wrLNa++pYmmjyxY+gdVrh1J/16TpHnbYjxKQW+eTJWZCnhu7oKpoKjKZhQ/g3ldvRr6S2dYH
# DATA wVchGyQL+AcAexF5rCV3WLYNRk0BlWgkSQHzDt7bZJaq/FABx5QP9w6SuMuS1KzSBoCCZCkNUAkTY4eQWhvzSTfenbJ8Ss+x/huh
# DATA iSgHuEzKdJyxoJ4Trk56MguDDt1wmHSlcaPw+LIpK08fnkt6PfjUddlpDWspw4I3nrXJQrGeY/05boRhFxaQN+E6LJWVxi6GF/Mr
# DATA PZDYadAhSzulNrkuiY+ABldwrykGESuJIJTJC6lniKHtRd0dpXVMz/dmg8GR4q2omLIbJ+WKKuke5kiFrCwofcJhP1HqiNRBYico
# DATA FfGkj3YoBYY+fh5RK4bp82dPO1qYs6U3VoN2pvNzbTpvywq7ZnVoe8//eljYY4wEGnbJRpXU9/W0sJujJv1MSKqeRpDI9v1rltdF
# DATA QsXyCtkXzRSbVxxfihRT7jdW80ah8i40MoKkRqRi1iQD2x0ajXUndvd91i4RrhhNVVifWCZN9D76Hfe8GWeWM3oPSGaPYJcLjYzq
# DATA TXavzExg08ru9AQWXgwpsiN10+1ksKp5ir0MOxfVl6cW4TIH41pMCFyxhuS8oD8OC4xliMcT1Og0Ms1MFJxDM12VbTZk2A9xF9m5
# DATA OW8r2dwQLba10NnS5imk5NSMRcm1gbuwzrZg6z1vVl6GNTuM2kr82qaa/S/HXx//S/Hkb4+/Z8rYN8ffHf+e6WL06eQ/n3xx/JVN
# DATA GDv5ElcWAWf/Jy4f/44e/poRZV979OUruvgNXf4OZLLj33l8zx+YcfYPct/JbxXI7CuQ1OgFX9K/v1UgM47PV4jTyd+Bgca8s98f
# DATA f08/0P1/dGyzZ8WWlUaOhqfF13nJypA3sQ5EczhRF+fJW0LBTdHqEUdq5T+FyiIz5MV7lBywlyecZF4li4SI5rEWZfb2fDQczsy2
# DATA abOO4qppZksK5vKIZuJTSRderq7P3y47CMzdD6OURqCODNhcSBeMNhP3kuj5w7UiC39MLXBgs40K78K5Zvc8S+88mxmYGsCLxhDS
# DATA mQ2YwtE+wt84TaHcc6CeSATFzrn/4Kd0v2iaFzSnQu93MRATtn8OAC/26OJggWe2Yc1cbeMsNrvropttmBTHOXPWwFmtAY01O5sR
# DATA 8EI4ta7QALiM8X+j4X+70f8KB3+pnws5YaHOrqUFXQbZbCGRTDejrEoXowXGmSwre1Q9UVNfEdBTwXv78eMHjwrqYKlaGeaS4T2j
# DATA E7IfeGWHk4ERGk6JjKY0UWWpPQ86T/WYuynezFQFj/IaymB5AwApizvAnGVGQB5wNp5EXfhG8kaBbQwUuJmis/BgYIw6yjxgqwAc
# DATA KjEPBTnF8U/pNRndjJ0q6VHKRynVPW3HN3N8M8c3u1S+2WZjzUYTn60M5Ku1+M9i8F+Yve+wZw575rBnDnvmsGcOe+awZw575rBn
# DATA DnvmsGcOe+awZw575rBnDnvmsGcOe+awZw575rBnDnvmsGcOe+awZw575rBnDnt2c7BnrVqrXj8r9qzaa/TazxD2bGH9eSP0GWeu
# DATA yjymhAltq1bJHRbz65V8rleF5STZ3sxlXLcZBVFvDt9UbQaBoLrm8U01yWIrHvJuiYewr7J4VOcPrVWyaNTmsXXLeGF1ixfmt5qG
# DATA QZUjpP1Vrdv0G9XFmtOsUdVp9qXOWckL6+1WJ1zKT1uXvIqQ0i4peRWL5rVx8uihC0teVRhfl5S8qnp6q+TRQ+dKXrVSuRGNpFpt
# DATA Xl4jqdb9czSSarN87kZiJ+/CG0kueVs3EiTvvI3ETt6FN5Jc8rZuJEjeeRtJ4DdvRCMJqrXLayQUi3M0kqBRP3cjsZN34Y0kl7yt
# DATA GwmSd95GYifvwhtJLnlbNxIk72yNxAa2lpteLQgOavV+tVU7KNbqw6Lfqnu1+kH1NIDq6kZwFhomW7qGhslGs0XDrLbrlWZwFhpm
# DATA OQp7vkXDrNajZs3QMNudTrfbsWiYfiA/Xy4NU23mldmd5exRy26Gj8kTdjLRbadai9fYl2ybyIWK+eviPfNbFRaXzJq8ZFZqYquM
# DATA LJrlQlUL5mtDrvPqWf4xPQtcvtkwu5tmk/uTcJhbozstueqZJcvzizfolfqFPF+8O/MirtohKS/ypYjEFbAQCJYaFlGfqtrllwta
# DATA rRY8MNvBO9ljtCRV7DZc8D0vbhdayf10tE5H63S0TkfrdLROR+t0tE5H63S0TkfrdLROR+t0tM4LoHUuojn347YCKGJ1DqangmNq
# DATA BhVdue2Xa82gUb+Tm7Oox/jwMB7TiEMyzGdjXHnZx5OV2h3FxnxDHWOHfsBo2h8cGc4VIxIpJlSv3sT+/p0KYxHfil8XpOK7OGcu
# DATA p5THg1nqQbDZUy/iZ1WUVj1/z6sEPzRvy4R2ZF5KeXAQMapzh+LwI6zx7y4LyWYZWudMnSCME4TJCcIsHjp26jBOHebs6jArlZQv
# DATA UzVGd9aQg5D2guJiJQdstOGdN5aEzM3RMbsKoKEMlQz6kIGMVTj46ikgQf1krptPc8g2uBGWggR9iyPIN5X1nQYnuJomaIZzsATV
# DATA Z4TNgiVjDIo6Cd7O38SvnwZEtIIzSbGvmdQEp6elskUyxNpADwCvqJgEO++dHl/9nImsuWDFdLNM3zCm2g7idgqhREiOZHYLdV3j
# DATA ODqtumSBZODJ7JKJeuO0mNfXxHol5M90AXrKxOOhKuRnHvq3jPRnLMTI9H7omaiOCcuDm0fXyOvANuAiDYc8B+DlGRaEUXPNDk2q
# DATA WC2aoSbYG0nTm4J32KfKR8bhZD+yQlO52+tRX9ueTeDbwHM0uZpEUGiKp1rgR/mrZeaRsiw3KzFRlToSA5l1MO16VvLuJ0N2i1HX
# DATA V1BiPaOu0X/KRJfUZK4rT4QTpYuU2TIZZHZI8ZpN2LeqxIc2oAY+b0oxjnniJgIrJgLO5n8hbP5tSSc3RSnS3imxHnnyVswjpqgl
# DATA 8no0ROJGrNpDbWsYrWWfXJ+85LOlrnaauvTcHo/LAJ8sCmheNPxkmQ7pUgBKruz0lhipyMsAf2/CntcmwtI7WNVz7R2vi2ltDI0t
# DATA 5b4V+Y9xlTELDgIkIhqf4VTKXJmbm+AwH2XTbo1XfPvxe+8WvPuPHhXUOCzthYcFpeUOiKXMi0RocQyV0FArqbJSI5WCkf2M02ze
# DATA oMF23MDjKYbtNUTFR9IZyIa39bDIe1YkVCXWKboHJdCRkkfl2HGCKGHdCDS/aNSBIugoovgpPdYC1V6qrn29zCbyrHlV1rVoznwH
# DATA ckrUteCsWNM62gqmyAa3OmAYiT9DYKQw+0X7ng3oyZGSxFSxLHkPNKcGMefVMd2RhV4vjAezyTqa5UMJBgtXq3iWL5AFbvfXzgZ3
# DATA NvhSG1xVEueJd574nHW30ni/OfrtXKcxUmc459ATT6HxwIuvJk6xcS/hQTIvPq5d6PP0s9kYOMGS9zPsET8yiBa6ozvrQERmiLHY
# DATA SBsbfzsTjdne2VjIPdMtkOaJr3df1YbfIxzz5oYN/YpUAbBlxqH6gldvGytxKr33dIKPIsyNV3XEWU/2xiShMZgadn/pDT+VMb0H
# DATA avOKWz6AyYZUihY3i03j1tt45239fhmM5qOhDFVlwBmLh9/UvftjtTmRa3DBw7DSo74/oTJj7CdVtWmX71RjRMGTwbigpbbBuQOm
# DATA OO1LuF0VrRXxeC8cUZ3q2ragicy9TAJ/7neJgm26GfuLSnQSQbybFw+05XV6RH4WT6YzKKqzlLgVB1XAbOZxbWVJee5TJsnAROYn
# DATA Y1ZUMTdQJY+mrJI+5sGTMmgw0FU9teJzWxXUbVXpVnDp12O/H2k7L8t7MfnC7pAGfT3Lydg+WklckdrTfjIbdLldijk7guWHjeeY
# DATA Wom6uhRwyWP7kizgQXI05CDIPgfPOoQ4vCVDDxb9J0mbB04lMT8bMQtRhbQOCD5KDpVeuTadw2lfR/+DCcvZU733WNxEnN283qL9
# DATA xux0Jmucggm1txm9FHV2fA9+YEZqZuMCCQXIor6dJ0Yg1Y/gYKfhPBrpe7uK9ZitDa5LzHviilbpCUU8H351495XnnVETK9nZFyF
# DATA fjQYq/5MFjytvohl8GmgTHJQhXEUPkEJS4+Juoc1y240xAvsGZYCK1AoMh9kLDxagT01U3aMDT4365+on/FwQ4b482Xbf/75R59/
# DATA OLr10g+e9/8o66PBx+gw4tEMUNXx0YW/A2uX9VrtB2rdeO5fvxwElR+Us/9+UPb9Rrn+A698FRkwQ5uj1//gxfzvL//yLx/OhBDR
# DATA oQ4k7vI4g0pxK+W9yEXGfmQVxLv/7jvUa/AyJ7XvZNDlJXx6oERhvSRSKWTb7vNhG/39E7IP9eckfYlHL3T6g7jtqcsP6Ku+ZWIe
# DATA TGdt5Z/RV3AkC8OB/j4j0+Wllz54eO/BgzceYgP1rVu3XuIzNi+pDZY92VfNzqYdmkx2o1d66a1d3s2IkyG3wOC7Tb3ibVB9b3cG
# DATA Mc1gbt15SbZa99IS8gFuvkdHo84OHip4t2i+3rxl7UC9xU6hIkIvZrl1a3dX+5dK0dN4uuPv3nlpft9nPmp8juxj9RC9gXrHwxG/
# DATA OQso6iC3Ct7PVWSWv/ujwkue5302lVMkr/i83aEwDJ++Puth76NfrzZrhSdkZT6K90fh4JVbj95562/eeffdW4V02o2TV35+i67T
# DATA 8HCrcGscj/GP+v7R57sqe9TG1GgyoaHnl7/UG1VTDtC+wIvlsvF1dZbIHuK93Gkt/XwXY8E0UccqVP7raPCDr3FBHfFLcDAKr/8L
# DATA OTxUitNHYS96h+yifRxSwO0l5Nd9rGTv4s65a96rXnnZ5bt82mZpGvQVFddDGDI7Kr7zb6T7s1Nb80F5n7+ESvzSSzSFhpvyY6Yb
# DATA 7cSjdEyj8MdS6Dz5330FRYws4BV0XIINwB9KbE2kmELt3Cre2sUPg2i0Iw9SQgK/gmt4chKVsJ+AtxHvTG79/F7xfwyLvygXWx+X
# DATA br/yH4ofvXwr/0L8NwkxlfsZEvYGin/n1jujA5z2sXoSfubWLj+jBuI9bum5xOzqRMgtXFl2qOZPP8ZJXYppzfuRhw296p/1ceBw
# DATA vehph2zdVCaSKgawNydd9Aboj0q8+2FHvRNV52Psr97Z3c3laUoxnYajDqoiP17wcHrAZKe6ukvVzvM3yh011VUY02iiYqev7+l4
# DATA /rz8kfygb8Seb7mJDyXeeqdLxXJLPR6NDuJJMhqqveH2fTSd68X7dO9nn+/KlTdGB3IkyE7qfCUIiz2qAR99Vq99TjebWOzqSmNl
# DATA jfXyueyxftlVjec8mYTT0HLAhb9isi6dRjyycyB7xWIx8v0FHL3lSN4iOw9PSzB8YTJ/4Wm5PHdp75basyLXsvctT9ZPR+lsjOGK
# DATA ZhdWNFWi8B+f9vyYUiY9Be8Y3KHXFDx/dz4xy1vrxx9ZzfajH9GTOLV6Wsx0htvVh56zYsZZXqLhMRp11QFU015nwx0UMm4p0WSD
# DATA ujc+54eyxzoEZQ8/jZKvBPUNmu8bVjSWNeG/wtoSHBveUHG8fpx0nuB0Df6hykcPTo54+lSQ+XKH6yNOMqDg0CkLTI9M/5IKEjuw
# DATA qO9VtDzYMpjTMr1PLRLdEfoZXFJ65g8fNEuGYrqY9kPsv5Lmanq/PYrsKOKL4shSpkvpcQTbJZwc/ZiFBZPJEQvbxU/3btGLR2Fn
# DATA hgPlZiRH501T1a6+OctAKrWPlRXDvaq5Zde77d2ya5p5RPvME3QnSVoCIWxHh1PAlZ98/MHDn7z/7n/yfinf7j98495j/eWN/+H+
# DATA uwWvnADpYcLk1NHPvS6Hlr2CuqdDiTw1tygc5mujXFMDJdph6RMquB1VZV7mppm9ZGonnDNa8dT2LCuxRAW28/PcbfjvVpdrCbpL
# DATA eQqfiuLexUeT66Us1/dw2AvWZQl/1WhA6kdPC4tBF4uqSnDour96BU+bb/w2Y07Ly2maXexOkvHePVhcy8JN9RIN2ad7o4Tec1jE
# DATA zDcGSCaVUKjkiii5W9yjmYLcXRogYklVBE9qm1eHolsNvsNM0QM+fsYXZWDng/2oAGfBdDaJPpYtlHuPJzN18Fp/FOtzr1ouyLop
# DATA X9/NF6TVYlShaiMKfqrxTv72zYYrHeZcD7iyhW7WTbIl5sXsE5vavaTYF8qin6+PVvVjo0wyPZxOw07fjutHi6W27L9N89xfm+nq
# DATA ZF7ewN48vz/s/v/svftyW9eZL9h/8ym2HZ/egIQLb5JlKLCblpiYbVnikJSdNMWgQGKTRAwCCDYgiU2zy5dOJ2eSSiZdqampruru
# DATA kzrzALJixYpjO68gvcI8yXy3dV8bAJU43TOnc05bxN5rr/v61nf9fWdLlSvMGRAPjXxnf1ySX8InNy4wt5aQyZ0KppfgAEwj+u0h
# DATA unz0PPIA3dYTG3ZjyhKNTnh94Bo7yNzlSXiamtbXN9ffvX331q2ZKwdfgpQU+9Ks1xW1XN9BAIeySAB4E5VkG5NQhJRbSdi1tdER
# DATA afU36Y0sHRfDWL5WW96DDFAVphvGpHwvrI1R9A2x8NEvoBjyYvIh/YOf5tIJh2BT3EbJCDNYrib9qST8iwQM4WYfYhrOZJ3+QSBW
# DATA XdG35Mav33wzIbEzp9SgQmpthXUtuYOXdjuh1D0Jei/1UUt5kMD91B4CU+MxItuk3F9HKSy9PUA/brMjD7QOfZ+eH3ZHJ1knxTWC
# DATA jdZqITvQAv6tmaStFq5Yq5Vyp3n5/pOqEkcYxX6SfRNqv/n0fyuLV1av+vq/xcWl1f/S//0l/vetl+qTfFTf7/brwDokw9Px8aC/
# DATA svDyyy8TcAfnq0XjCxvG0MaAFl80VwyGmUp6qxy4thQblZC01esBWZiiFUQzxdVV9Qt9mtTfx+0cdYPqZxfxwUaWEvDF9YlsQdQ/
# DATA jyfjbk//IhlC/8p7xVpImA+tkGyPbH2kr58cH484GZ5+AOfNUV5S7yejHnSeiagaAjwjORBoDNlREhbkJzztfHuai1RuCJjvNZvW
# DATA IXcN4k+yf0pLpBeGmHa0qIyyH2ZiCsS5YQE0p3VT7d4dHo3anexdBD5QDYd90VcUTBPfXOhQVgIxKTeaI6a0kYGoYvIpwfjgkqrv
# DATA +PK3FDck8FAJS3lDQig6iKbkUJWWVX0sZAxJbSoaAHT4abIkw22MMTBmrGQpqlpJuvyq1s1b+ekJ+suULL6Shpk++9dnT5Jnnz97
# DATA 9OyPz54+/+j5z549hr+fPPsyef6P8Mfvn/0hef6TZ0+efwjPPk+ef/Ts6bMvocjXz/4AxfHFR8++eP7J81/AK/r6D/izkaAcgZw9
# DATA 90CuR+kOxz3WTpCpL/GPXHhAkmdbA5vzI9NpU+lLDot0IhmwHjzPncnJMFfvsj7aOVvt/KDbZf4EXc7wrm0uK2GNdTKdCgnHhO4k
# DATA Au/J+0g+hlrKrRkxF1gL6H3TGVGEf/BETGwEREvslrvgaJp/gBJkk6THItETazo4hh1QEiEUu9kflMq8LcrFcirOYvT1YW+CSDRB
# DATA M+im7LdiSg3QvECJyBRoFa+zrfOBMjShLwFzARKaOxIt8rcOO5ZE78yniPVbN22x/ubG1vqNnTtb33e7HIjZzjjs1tzvojy4fEtp
# DATA 4iPfBt/wYPHk1WgD5zQp5WDtJn06g/RSDjjblkVBpdXiqJ0SRDZUQa0UKLxLbzSM8mzP+VXdO1usXF06t96X37hXK1+WB3tny5Wr
# DATA KygH2U1bZOF/PvsCjv/v4JB/jATiMzjxXwIJ+Cp59ilRgmd/BJLwNbz8GgoiNXhUgWfw5EN49ih59hRLfAJ/P9VqbCKFrCjsIRxK
# DATA SU0CXFTaI7KF14c6vagys6ZSRDpPdykV76boMZo36nWkPTKvugI86vX2sFuHttK9+DwvXlkMpuH/ePYZkj6gco+Q+AFB5OHBSGFO
# DATA iGTC+J/iOySIP6XJ+BLnC34+++rZV0ASn2hdN4ippAd2tKWV1NFnLyXfbooOmoqX8ffyrPXB3jzF1XmKDWP7j7Gbj+btviHxfBc8
# DATA /+Xzj5Gs68UTHYGlwSbtC2uwqaO2fm9MGD30byCcwzj5hWwCx+Kj19A7PU6Vu9cae3Z1arZOWYC3dbWxpXzhhfy9JdorrB//SO7+
# DATA oL53uVyCw1g3Z6/W+ocqPL1Urr+RirI3UI9zhejG10dQpyNSJsPsnqU1FOxrtfScPYDNK/pkd3lP7SSYtfKMofvjbThHmzcPRX5U
# DATA zd5J6Ds8zM9/9ezLiqEA6rTTyX8EhR9hRVAMKMOzx0gDhD5A5Wqu//D857DDvsbtiTsXfv/SmlUGMoydZB7r0h6eZDVuewrxy25f
# DATA Nur0SZhxFmhC/gBHC5Y8oUF9LswO9Pj5z4HLsXssiigxNCCyoU3t+G2MzPGwLkbpLnT09bJOH64MBakuqwBnUGIqjb/IngVF8DDS
# DATA xpQVwK80gcW9DNsSn5P5A4rRv81mSKEP1UspnIeX0m94GM8/iazaV88/gTmhbYzX0me0t37O5zZ+f9HtdN15B9sYJuwJTyRWHWzZ
# DATA 5z9PuAQ+1DtBlpu6HVttkFJL48H7Wd9d32IDNpCLe7Xpv4Eq2FX6LD33/BOk7DCytc2NqjmMc2wIGVEpXdvcbG3e2dppriwuLd7r
# DATA b62/c3vtvbV311uba7fXb7Xubt1qShob4o4ftO9njRXEfeinzilMzZfQmdbOnbfXb5OxggbBrPjG7Z31rdtrt1p/+95Oa3v9xtb6
# DATA DhUR+bdGRVvH2cPSCnLvbv33+jtbd7d3Wptbd773/ebSvf47a1t/9+ba7dat9e+u3fh+69bG7bdb67fX3ry1frNJWLNkqOHVQsnV
# DATA 58JiK0S6etEgo3wj0LaKQaPLG1WGwlXAr6tXrqxcCZbo35l2GmLDW/P5z3iHwQ6GuvAlf+8uimlA9Z4dgkmdN88ohCPc1ZsJmcXl
# DATA Kdwg7Ci8EKHLyCR8ARvnK+j3E6Q5Xz7/pTCD8uaR0rVEGD/pr2XiKxkLfcNlNc7OQ2O5LjzNRYBWY3fP4c/R9B03e5MJ+0DD000z
# DATA ZJvu7cJXewRmR98Vknzl1toSY1vJsq0Ns2yUg4xzPxuNuiDTp6nRhTCKJKk+lOV2gJ7F3QMOLCD8Cu0zq2hosp+hAzFrQYhJQXVw
# DATA 0581dHoNZ+42t/MOWtE0Q8oV4I0M36SuxCP9Ju2a/vFSWDa4uT4nIgv3EuwcoDlPeMv/6tmvibLiI6S1SIo/Q1UEHAVgQLDSqir9
# DATA /BcOqXauY1oE7gM9lfnLw3mQEW9nYzSh55HJyHkvyU6Uw6QqDO/lhJjGr4iv+T12DrkH71L5SgaE/8Bv8QNANhPPERx44C/ggsOP
# DATA oDq8rXDCnpglic+7uHUU922emZer4Avoyy/43pBOBMPiG9hfAGHFVSfKuHOWAkGtjxqvLqLu6oJAxwIhXm/qptYoluJ0Yze9ubaz
# DATA 9uba9jreRuleuaa+tY0ypbezU9LZVZJA++i1p62rsuLqVfSihbXCbfoHWjkk3UQMnzADgjwaPjS8NC8ocJZAOj9PnI4b3kr6of7U
# DATA 4rIWPEiKtAgk0hJcf6IpzjHFJ9rvilbEOwX0WKrgJxiIk9mnYYvdSaBcN6cJQe2c59XANidjlFbGZrS0ZcVt3YbhWccXx8IKJeCm
# DATA ybKPoypZ5ec/s+Val5E8AwMrTW/hiSkcEhkPe12C/4HZpz/V0nAAFj6hDqvec8/W+CN1MZU9NSZ9xmrM81hjaNxEVVzJnzby6UrL
# DATA tR6L2Cj/qf64l5bYIbjf7HBh9Y/SBKiqrOHAcxpMurG5xhWgIPrd3mC/3dvYvH9VPfR6DYPTexg+VzMm3L1+rLoUTrzscIQql4Be
# DATA UTJiUoJymaZDbS9bsUwCDBapTfrAdJcuqYrYNoA+XnilyfkhhTEVt2mX1ESKhGJlkDnF8cuKiORHrBgDOeELUpo/jV4P9IJvgeuK
# DATA j3pMJPbnJN7ZFCJh/cQTS6tmXQjOsVczErskZAZe/IbGDsJU/Ar516LboYC6WfeA6pZNaaXbL0xo3c5COS6gp+0JyoLWxVVLnv2a
# DATA b97H1PWf0ovfy1g/l1X9Pa0EyS83UMLQ47q9vvPena23PX4pNsUqXcdAxiu/c3KuLEnxMvrOMuN4wCx0y77xPMZemOKcrqugJcOz
# DATA hAYTjMgqB18wg174EfnHNhYCr6Gzc4d6a61ghNUOvVqpNJO+kA7I2v9zQnI4i6dPtCHXdv10VDZaiiJO6kOSeZ8mb69/v/nu2q27
# DATA 60pPAg88Tx2SBHT+a1soYH0lxtBTfl0UDKLORlDDlGFEe/4VGdk+I2bra9ZKfESCuiVciW6WtTkoeP0+nUMoIVdXNRomd47bmCuv
# DATA mJ5OnWBPTIU//3cR+0hbylNrrRc99QYAX/9YC97Kox56ZhtOVUyFMaguTPWLdry3Rfh2XdstSRaZXJzGz4nE/UTpiAI6xvQYx/Q1
# DATA Dx0G9cuIVGuOLVrKWvlxe/nKVXs0ne4RRjM2lYdATYqUjZetZRcmS1g62o/bAfGQHRxP+u/jISM2utc+2e+0G8qiR7kYrLiDciXZ
# DATA T319OveoxjHKJarPGZe8P84e8l/aVsORqC0cCFypxnNXhPfBYBx69YrVrMfJSpjkDZlvJZ0tOjXjSNAeTHf0EE3W+AH8xBtsaCyJ
# DATA 22+twcxt331n21Bd1DIOHSv3HBEirEHjmsumM9TNuRQgtGmMkZysJ7TRH/MZ5Q0FB0Ff1myKxeHW7XFgNAT7EDvbp3w5TZL0Mvfw
# DATA Mjn8e71Ua3Kf0AhavDRm3it8i/TR2J1ydNzsZSIHccVIafliNHhArGDQd9uLocxqE3KEtrnuQlMJrEO7eki+r+UkKXmrU0b3vcGD
# DATA YkOJMgMQG4/djnI0hSuniNTXFg9D14WojZ//GG+QT4BqfWmRW0rK2KQZrMfsEGQFjm1F9UK2NTwNiAVucGXniI7lX/xeCofGvURF
# DATA /7RdWKResUZH00gMthqbogoCegX3vfEWr3Ecdg3dLsRLeJz5D5Wrd66fCG/jFNTcit6ypHbiXWtzHdwP6mKqFGDk8qGMrD2nEnI+
# DATA QJWWf6Lv9t/vY7S+hn2VL1IvuEjG/e2mv8Ws7UWqdrUY7grgI7UCfJf7ShOaNHXT8fkK57Ecnx4amcTo4yckG1pDKR7+bYI7wVfS
# DATA AZ6H1F1udT+kKjl8FXNHjEpdJphdot6I1kDxNFTRrlpeQphL98rleJXWcL0dUjbyWvRLugqUogB7sGuHjMi04T477ELPRuTCK1Xv
# DATA cfQntkpkX7lrmOA56ZKMQbrlrIT+pmhXTvnWIon97iGzBNZEzPOlPxuo49iVLCIpG+IoLQ0JIdzILicd4dFzeRpD1kn3HOqqPuB9
# DATA hJuDVEFbA84f6PMQ7rApjpe2QHUkH3h7d74D9X/LhSok+R+Bcv0WmGIQlZ//k6FirKoEYk6yMnBnII4iaxrQcaKBmkIy6+yKWEPn
# DATA FnRNIELt6aJ0g8hskt7ezwc9zKdmTZB8qeut44OFuS4J4MgHvfuUKShvjbJee9y9n7XGAztOChkBpyyZVMNQK4elr2puZQo//zNh
# DATA iI0DIDPxj9HCSjNLigy03pMw/uy3eO+w1PKI5vuxZUZUg1WHhohVeB3O7jBdXb+EukFaJxn/IySnxR122XR3rhZkB/SzyXjURiAJ
# DATA 3glKIwF8rcaSQRQhnH9jm0E0waM+hvhyHqVe+zQb5Qlmck3ah2PEMR/0KYEs+YleF7AWDkJntBXdkLbUxBxsDH1TN6b6rnbaPunZ
# DATA V6l5wc85LKRa+F3he3i9F25ig6xTT7Re3T8IhUsc8T2N6lelNfdcWgthxEBrZ5EukVZoRu2Bh6CsPoWCQEe98G2gT9fc+G0al5FH
# DATA 8cCdpQo9KW0kZ+dGE6JsDne2p5kc3F6Qd6o/s/K6kLN9RBztUzqdyNVqN3el8yNuA4/Jj8VR5EtUMzzWRh4xUDwuoLdsaWPx/TPS
# DATA ubHakmjxE0cR4XrCmMWK2UUFtEidvECOFK4sLqJYlyeXm3ZzLjiSg9xvsSucOpl8KxFUW8ZlEqChbr9Kzq56egXbC+T5+wyiNOh1
# DATA NGoTbacF/06d5YQdFVKQqSe1wz+iQvn5x6oD1UC25Oh7xU+oVsWF2pxfmVEqpCYvwm7upnrO0Z5mKKeMiltzSiGvibyhacz1ijCo
# DATA A5ofIf+IlZX5Z8O5dornQqkaLFqqeCKvB6Zp7UVfSH6Yc8LHNttklISOci3ktBpzRCeqbazZbfI3IRgLh80rVpbOcNQonDLtpayQ
# DATA qPXZclv2B6HKR7kZ+2Vc7FUlSFLhlviNP18XEYLDQc4h+bprqXtO2g3KvwR3A+F4ZyUVpGEFcvYM1oCYkLT6WK0dqv5RHLKtTWd0
# DATA gx0KM1dJWgimoNQ75zQpWKxAJ/VrGPGnZPpgo9Ej5aaahOzT41AbpRKCuptXH+45hACK+mQrrdouGMBfKAnYp8N8G9067uv45jFl
# DATA aKbU0Q67HFWmbJrhW2Kw6jAHS6pYH/okY6BthtGenNg6IXsmibRaXXON8argLNI5f4/F5wcBDtswc8fAapp67E6Ouidt8qEuZrCs
# DATA 7klxT0JUlYglcfr+fYFZR2zDdj+ZiHJGXbdEdF0vAUXQ7T5z7h5/ud34KD6M/MweXHHEFG47N3JJ/jGy10sOjxzXPd+zooesE6IB
# DATA AFbI/85tiHXTpn2lBb995+Z6a3tnbWddx8NsrG/TiRUiSvBAeMNKZ8y4SMleRFxnLA/nbXJTAadGSxxQPmUOpf3g2Ke1jco3X1px
# DATA YhIuc9LNEazajQpjVV8eNzDK91og8eiGxCrhRHr2GOmVAoXR0Xi2HSScOlbrRwffpBn462Rx8OqrrxqJWM+yHSC+lTGKhCAHZ/e7
# DATA g0mebLyz9t31SjLJOTEC+gM+yKx00f2x6P7gsAwRDdOqkZHukh9NBuN28kPYEnix00I+oLjwUQZTO8ko+rxLqEWYvasjUiyFZUyG
# DATA JtxcghGZBFS8k0fuhHvuGVXymVvS1g66k0mS9PwSoLpI6StYTOlZ0QJRuUogs2kf2l6732JgSdQrt4SbL/HQKjzLGPN/cNylNPCW
# DATA K6dgjghB6DRxSyvFgfywVJQtrpJe2GoFlh5MrgnlQaVDXuEY4i6wSM2DLuK00Zo+aI86Rp+Att9ilTCr1SnYRIYzrVzAePwzuWDY
# DATA Cp8/sHWUI8UeKSNvQlzaExA+P2HPGE9LRH4iRj3+iwKfQs/iK5OtkLAcCLkYUhzQYU72jEQ4/wBhsT6490oEGs72nnecS1i1iP16
# DATA +uxztmKjEgo4ajIkfRKZChFYUPCmCJLY0O5zYDLle9dLJQ8LRy/v3fHHvNQvl95o3Kvxn+WzpQoH+/HX8wxauX+yM9JHZL6ID5XN
# DATA TOH41N5qmYG62y0Ya/CF+Bu6V0Q4Kf53Lzg7fjXleQ2KbOaxZ8p1+o1w34JdQk5rbMAXj5kEaC5wuyX0aAA5flgiUDDHLb0GVxLG
# DATA Qe0u7iWXktXybmPVY9Ow4mBW8Ezwm6nj+414RaCY/Yi2sCy3xBvpkaHe6DPWJsnA0fdjmgXyOuvtkVL8TlMM2FI/5sPkeCF/Jor9
# DATA pxyQzhpftbMMFnTuHh/7jRSGK7DlfeBuw8g3KsuOX1Ser9lfVIIWjDXJ36dWIctnhXIP2D0USubUKdhE8M517eyf+q2Is+SUE2CC
# DATA gl2bO8LvGX8I7arpdMNrnwx/MDVOIS25+p/6B9efOTMpFxik3ddgKfyqfHRMXlBrMeZvS77Vbkc4DeqZngGrUDgkyw852KWxli7g
# DATA l+J4N3Cs9j+RDvEjjs306FNgwHmi4wl9ysW5FbC/lKDDOX74ZJvZK4Qqdg+P85Jt38KJsdMa8ERcUDNo5N1tNKndvpot/7TY73Sl
# DATA 8Fz3smCWg/n8N5gfngLt/foHCiz8NIjk+JpI0if034+fPRYe56JzORySV8UuJzsR3/Rm0/ScHPcCm7fsCCeSHfcfV2i2n/zWG9va
# DATA cYW7Tb4J5uZ/wJA+peDKR89/8fy/C/FW86NCGqJatz9yXAtUIFwDuk5/TDv2E6jpSchGfaFjXgTgpVkQNSYu9pubEjBogcsKo7Cy
# DATA rPTPXBWpnVcXX7uqZuXgmPcNtcP+dWx3u0fIavfIa4XgVPfCWflnZ8QFmyKqzX5KNx85I9IDawxFentxsZiinNe670IhSrwjnbi6
# DATA qOvGXhSWgJWRpLlftimfuKTN0Fn+qxWl67PYal6+kn32YaDHDEiXUmVq3ZbKDCBj5+fO8KljlUA6yrN1dPLdJDTJcllb/4k/Q1YM
# DATA naZrCHr0fnaal3YvST3SxJ79SS17OEZV8Hz2ZeXLZ6vfPeuFFqSx9kbgbja3cX2OiyNUHccD7XRPld77jE0j5IbK1j/0CGNlfiPi
# DATA 6xZ0XnsoK5KPqd5pIhz7c1oDOpCauVGpmjjsxheycYfyX+XY3aJdjVz/WnMuuDR/qlBKGYPanVXlr8x8OhVnpeUUD3wesXG7nwv8
# DATA +SKWH1pQDbZbaOMlrJboIk9xgdGdpVWyrb62g4vxjOHBOitptDm2p1Z857unjxstf7MnwZwA4KEwqMX4gBfNl+Nx9k2dC6Af4oqJ
# DATA 2HO1TpYN8Q9RVFmegoahwps9rSgqL9HiqB1+qRk8LHLFKfAP+KVykv+KzGp4uRMyRYKxUjBnv0VnHAoXNSHizz9RV7uNkWAxgxEn
# DATA mDjXpg5/U83KrjngezR2A1oRP1pSPAiKcQNQbFblS22WKLrtHXa7aK9kh4cZKQih8yWlOZxFruYZka542piK9T344/dqPMTnaR/W
# DATA wtU3ssWjouESaDWure4eD5CfO3HWYQgSFwpikJx6caylSPS+S9CluIcI4EwnF+HedQfGalOTtUCjZsahtKm9gauYijCNB5s2mySi
# DATA FBLvC4gdpCL5kiNScLOZaCeJVJOQmxiohwUjHJ47RbDc/RX1pRplsP+7yIDi5vVWVLJnqIhSWYy/ocXYXdyrjTRaET2pLmn8ooYq
# DATA Yy+H1RahIcGv8dGIgcTV3z8SOPROlx7DmmIyAMQEBx7lITnKtTsdegIMWXbYfT+NWief/XvhycXD/lPY/ciY/oRitWB9vuAoUKWh
# DATA SvgEPcWDQkeEAtCwHIFpfUgelL+wZaZPrIWRddiVCcRILvrLL1AbDoaldH/S7WEiDTIiWDafneNuLiQEcULQhDAguDp0caLkANrF
# DATA A1+PhoMem7jxxlS8glXfCPOhZn3cHwxMLDYozCvQhx4hBGcPg3egwj4lPtDxYwhXDBdiLRyhDfGP4zy7dCkW8OhzXyYBBd6hlrjU
# DATA EOFNgxKmqN9PX3lFxSbrLWrfMjGqa98fWtuBnbLMUnYXw4pJkt+L9VlSgUBZhrmy6xEnU/7MjZslxTjfFJY6nNkC1bvYdwtuQL3F
# DATA J4edDkPlFeUqvHqjhKF4oqasZXhHOIX/k90Qeu0K51ybHEdEHVXJjdvbO2u3b6y3dr6/uY7LitQMTggRMsbpHTDY/sFx1pn0slF6
# DATA 7msN+X+l/cGgN2PrCRVmTtiZT0Wfm82kqApNg8oFHbBmHuZDdKPYEvyyDiGfQm5Lbfyyc9nKPKEe4c947Womx8TWPmID3ueEU/cE
# DATA 2NKnEh7seE9Nv3wZ1paOxeUkvR7aRkKtqxM8ymYy7Uz7uNiMqv3XtTXYddEK6UHDynxDPGWEunh7uKevbGcTG/2ZxV/iF462DB/M
# DATA rSqbzXh+HWM8n8QxacjM/IXE6M9grqeQ7lnkfwYhZ1HsoNdmWcxpcSppgBnV39kEnfLEyovYGXqJgHDibMv0OXrsSCwKzNCKoght
# DATA 88a0+1tcmwhwxXW1wb8UqZiMg18prgctfwzMd8Ed7+36M3caGwnRm9jlf+4GUrjCMUm5Npapjp9CQtdUDhyhea/J2vBKYutGm7sk
# DATA zLPqr7ynXxoVYtMuYGWeivDdlg8ywdshunpgeLS/3MFid6GU8AaFBTeZ0DPSidF3FtTlH/mCLzY1d+/Jnab3M83vFPV77byq/149
# DATA r67qHyvw4tpr7f0954n6e4n95HRjcTLDqB5TYT7DwIhHycXuhydE/h+xY8RPEA9FuQIYPPWfBxESuwULgIywGZYdOnGmPSUayRJG
# DATA 72j1f8P3GyVegj03ReMke9DN9KIDOtEJSv8NH7NmjRRTRpXFGaLQwauh9Cwq2hee8KiwW3JqsZT8WXHv6m3jeRU9CufKF2umFp80
# DATA 4QpKV0Oi0M8gqKPQEmIB8ZKgGfPFt902Gf3x2vkO/3H1/O/EQf+eim2mbqGQ6wGA62Q8oT47Es6qwrL8gGk/6ise7FXwFL/l+Neg
# DATA eRPTGsAqm457kEjule6AHX2NN4rWZ5AjWMyQ04D7AGTnT+l6UNcHnSvRvxpM6mrVDvAJoYQKV9h0H31l7NxKeUQh7U58EECYG5yP
# DATA +5JmJOYwiI6EZkviL8/biYBJKIJTv8t9yLU5PfEKI2X+iM47aGUrvHLjWuzQ5IidnBUOVLJK8lD2ij4JfKVdY4OekYMAoFKU2F4r
# DATA rjK78GUEgHWeCfqaA2jIqUuYpS9szfYUs7XtpL57iTtmqC7wDJfMYIXqkl0pDL+0/NaD6COdfbXYkGDiJ0IMIDwRUsWMABwXG0j5
# DATA M3iWEfZ0EBdJMfOz7R8nVd3Bv5W8AY/5Hp6yAOIv9hiLGyLhBCESRL0O6D7pjouOpJg/Wi7I0PRT/KJHYp5YC6rDi7JQBudI4Fqw
# DATA gRpzx83Gtw5bqoNozTDIgztlWfrpgbH088/5SdMs8/5jTb0Yaq5wdzioOsYtnSbKdUifbUMv9B+3M/CEruOmhNlcHonS0eYq5pU3
# DATA m8P/ENsnu9TG9Ca3cI48HSjd60m7Dxx4J0G1h5U3Tpz2uRF0XcRk5vivciO3XcNjnPucHoMXQiZXu0Z+AQOBydsv4sRmMdr86CIY
# DATA 5n/BkysadwVYJky3a4s1F5TanQW2VouIsuv5Y/KyZQw19jSeQjKnzxqfKi2fYAWhM57FmMS49yAHt+1y57uZeVey42y75zC+qpYL
# DATA eKcjUDI52AsuBApxvgZv9j6JdSJmY+Zlc3RE+NneN2TgiADmA92hs3Qeo3zKAUBhwmdYfdbCQK4WkycVyFWSYBckVhcKvXeRxvgf
# DATA B2asb+DDsQ19IFR7Ln6KHAY/ao95bu4NB+BLNSbGtAgiKTzyXGYWB6tKGb57z4AnKV59/qDNIJpOh9DRrERiNn0AKh8hyAx9FkqQ
# DATA BTrwTXY4CDKdg3QGiEQgUbmciUtHg0FHhjv1eKpltV2P94qYq3Ajzhc6+r9q2GjxnuGwUVFut2k/9DK0FA8e9DFlY789zI8H49D4
# DATA bWM+p/cHvcmJum6MO9X4dIgqpnS/2++QuYw73bDzDaKhn9epkbhDE6bthULXmd6aT5EjfCFdXOJ62jZc8qMdcKkc7cmGt0VtjRz/
# DATA ce6SjWgYvCcm+kHqPLx5CI05yWWLSms00T9VU+53JIYryL/K1pWlMEn5l7oGWxPOAqqCoJQv5SjrZe08k5zVjYWZjpceuOzryepi
# DATA oGnUsnUfNu6oe6AdQuEMD+5nnEcSNjYr7qULvhvo9Mwzr52byDX6qaPXpM1yca9UvBlHmOnYMvnQiS5zdV/42eWktFgpJ5eS0mpS
# DATA FcEPnpeDiSZbSskOrpwZw+mHbQZDSMXTpWIGox1TlJ9M4Gm04LoqOdjO4/YRIZJKHbWRBe7cSD3mVmEoo0cTJ7OCzxshkLJUFnTV
# DATA 7IbZ67hQiJialsj6LHVdhrrKUEW1dD94XH6DXrzRaJ90rq5+0B6dXF2Fh3RPHHmgTGZ2FPKoBsk3+qKKhbUavPTXfzJkIOKSqdzN
# DATA hmue26n/SunR8cGo1h2YPFJ19urSv8K9JtdGSwDUjTenZqd002aghFLR9DdszEfCQOLSYuhuhy5sC57PzJnxONM+aPRHdTgaPDz1
# DATA flZZqB/ZDmqWe1vo6mY83Njp7TzYjQZNbG6vGnSwoGjU+Rwx4g44lme7gylDdUddN8jw7SK2TvPvCMbHUCFoKTackqjLld5cbSPN
# DATA ReEr+tc1i9nFIn2IdawS7W20pNcU3lPA0Ti9dPp2bh8aW6TmEWOGDvyDZVDO7CKTKMeknaODnn8D5j6kAXNKJnZafsv1ZAEd5M1S
# DATA 2Uk63bLgaMOb1q3XztTRMvm8i7/T7aur2qB/aI7b6oAgiRi212okQBm5SCj3dAd4rUTQPdHzbBS5uieRd/YUxiEb5EoYvS/gGMav
# DATA /2HV7FeZJT9jlXVEuYrAK9xBFcazyOVCO5S9w3w/QH/sil2369IGMEt0CiYm9qEulWrGxFDzYbffR3t0dEsJaTfT6hB2ueDnuLkK
# DATA BilxXrsx/AbVs715RqvfzBcXa6+xHwsPBQvj4fEzBXZsvymEVi4Vx/ba7iHqaVldgTIMEFcYMzyo2Ol1d/aNnpvQBx67fcWfh1o8
# DATA arkRcVifa8MUtlqO7KKL76TpR4b750dZzblzDtmXjem1kzHR0mh20BO8F8mIJ1kBfVdb40HLH3LhW3G/XOGWbC4Cxlpjd4Sa0uPk
# DATA Thx43OtIWW/LvntopD5TNhLSlKidoSLEvd0RT2DmLam/Mc9kFzTcWdngrQF3uXBYDen6eciUzhFfMdd2jXXAmdgL7UuvL9T7Hh1j
# DATA ew0GoyNKVGL2V42lMBfUZfpW13V3I4K6elkO3d79I3Kh48EhnxWDVnYMG6hfETd5JZQj8XMmphQOoxJwISEzlTroKJwRR0BQnpBL
# DATA 5SPg+1gJ4TKIpXBQlYCzCZk1tz3XO4Fi9r+gFomXKop65Rny9oX2NJilUZF/A5wuVYPv86qevy5jCYOkRu0urMhdbvZdbpWwlMX1
# DATA 1cWTsX20VTZ7zNr239nRuBF3dX1E3/EUwIcVcU4i45J6yzvFczdQEMa2AVh7Gfk2Fo3ApKerYgw1MZXUVGtMzDhS/7ObRnCxzLda
# DATA F4xE1a5SddGUBKbz2MG7vhi8byGmfFuFTca1plHUAvGAZ9iCbwCVIPUcOC6EvsCdC7A8on4WGi+o1yt57j2Bl8NMWH10zwliWJ//
# DATA AiPZVDJ5gzHLbywUJmPwkc1WhKbgOZY0LoRJapvSKbnLN+mnSSiMCNPAoN4qUo6T2rG5YJLDfbV/mmTtUa9LPJbQ4pzv6Kzdsaob
# DATA ENrjEGT49lgQHLtQefckg69OkDvOj9udwQMXb7YWwiy4fqP1/0iv0foMn1Hd5/+ULqNz7Dk9AHEaNYvg+YzWYx6jLiypDU0iLqTu
# DATA aaipAGG3rkYEdteFN4i5aTUC6AYjVtgHSXySB32QwXp+hofY1nC0BepDtz+mvuIe8fKH9SdMgAnFGy9qD1KJnVasXAcqLkUTZYxH
# DATA kYDc32k/QSuo+msnV9sv+dnFdoUe3wsjvQhBjxi6XYYhkhjK8l2cAvCgLkTXKTZ4indIiCRkF7Ufm8Kmglitf0ngCLne8RJUBLAY
# DATA QMzVDPBQXDekKKoTb52vLUycYviUKUAQbgTgE3cAPu/XiMJDOOxd1BOCKPTUEh6eiCWwGwkubCqW6M1vLFrGa65kTlqRUtqCreCa
# DATA Yryy6auf+DmG0aQ9oy7RyVMYTS+UP2RK7hDPo1w58U0hadcJ/IvzxsH99zk8/b2Kn/uaeTAPSJMeGaRcJ+mH7zHc72QPK5oTzMg0
# DATA 2NYI1TNhc2LZcF5Prl3CHDj0nymO4QY2ily+nz7/qcoB+ymPFR646WvJBQeNNxGUHJU7o+H2spKodBSNJEyZIRnqcBKw5AlbVBYH
# DATA VxcXzwsH7qF2QJ+USpRQvL0psUG9Kwl7UzQDB/xyxI84mlOjotJTFaeasCNeaMm1fgNqsp0m1Dad7ZpyKK4nUuH5NFcKmxNtqXvJ
# DATA ANLxvWRlAiX8dGB3m06qjJk0Tzlwxcwa5EVpWQIahihYRopGzJEP7aU6fk7+4q3gRIsVeFMaXn5dk2SQzpCbzxOkNQmm9zpVUimj
# DATA kbdHqGyknKmM5k6VWnXh7NeSdUoghswCfJYT6Dt5gvU6Amk9RMAOakQ4CvLoHtfiMOshvzXLu90+C3E+VBC0/ywSly9t+byqQvwv
# DATA ByVCqP/5/fM1L/Vn80+Ke/1bIcaS/mud/oHd5qRNdxJf2ScsXq177ixCgEoxJYf3xx6IkMW22DAFpNFgGAN3WKzS6nRzkn5LFra9
# DATA pdvUBEUw7RW3i5vZRrPX9oK4ecGK6YrYEISfnG1C0Cp/zw30QpYHTZO4UVGuSJngiv+XMEM4QZx6XugSKibzTx75DqS2FwYFt+LH
# DATA JrF9Eb/8C611oa628CyV5IfcAIPR+wxa7SoL5zef1KQK1PAZBKeoRlBKOupA3QHpQVpPC3z5raz3Cc0cwyo9LUzyVcgxVavmmitA
# DATA QMUHe9rMLQ+EL51zXvgyaPGd6UNbVfyG8WiV1GTUk6E1hX6mcaK+jsqSH1tA1By4UvYVfdOTlTtTTNC8Dtjsk8RSAc6e4ogqhXE1
# DATA 4pC88+VylvEWwGWoo6hf2+i4cZ2SUgSFg7WrxpQTpq7rAX9uQxuj0PkhneefWYEzkgDC04aSbtLpMbfQenv9+5Fj8D/jDT9hVTPm
# DATA tuUmQYy063E0A2cEFXTSFlgAmw2yqHbAB8rOZP9kpqENRVY8mADPTVkwbx1XgEaine6MMMhuyfz3brrRASbMrdiRvxtwZLiOPeL6
# DATA x6O2hRSwu3c+Jft1w73jUbLvbg5GHHYzhD8MABO5v2/e2SKI6GX4X+r6uVIFchNCF/o5nLMT7SwVvxLFkdVxkaq44AaMMJKm2hMx
# DATA ClBis5t/0v0poOwXugUtfxNBRyn2N/GQ2MN4qbkgDQvB04UYpZ7Qweyw9mGMQV3FvGFELEbvQ/x5VjqYbybLsyeu4RK/chzki/wx
# DATA XD+M82JgtqlwbKUYOWV4r2C74eOAXS5NcQAtvyjwlkeLIyCGYe9iX0xDNQzclV4UqTKKg/YN4VT+R/n/vijsqM7U4jK4Yc5t1sd+
# DATA gR4G2kz4q2e/riSCsRZVezrwTt8AdKD4LtNBd522ivD3jMg10J6VBeerRLXPiddnuYBr1/WqU948tr60ZFX4XtO7wj4RBKBLHqdj
# DATA /bllFwq2imLjGZPPdKXxAodxJqDpBY5//PJnmO+pO934rUzhVR1FxGgwBkaI/RbhkDVUFbvwgwOW4Q82uVqcGQkY8kI+OC+ue9di
# DATA RohGojCOzIp8WsywlGP6mxDPOnJYouCYMyOXd8n2XbPCY5opkj50kmmiHsGMqaDkXrRBG7EpUjuqs/RCkKjGNvhDOtFjJrLxTu9d
# DATA YIDKfocLpwbEbhmyzhXjpaH7o25nteLCCUHFMcUVmW/lywvO/dmlS/Cokly6pGs4D1OqV5zj6CBowdcl6OuwR37+x3CFMMuBf7Vw
# DATA v7msam64VFUWbcMDPFkl9URZP/P8ASccZ/S9vMbYZcfZw9LKcnlBJ0UgviuG1+d9AVt88872zne31rdbm2vb2+/d2bpJmn9uyIue
# DATA sArf3V7foiAK67bUL2++6b7ya/HABQ+te7ZRr6sfjTPVjfO/MdS7s9+4srqyXC+u/Ttbd27vtNZv32zdvPPO2gaG76fH4/Ewh7px
# DATA q5kVSTfXbq/fMsX0G7/K7btvtjbvvnlr44Yp7HBYk1EvLzmralYej9butQZKWW+9t3ETerb25q116N36d9bu3sKlAfZjkoUDeWd9
# DATA Z2vjhpnrduekS04m6gWuWHRll1fLQW3vrb/51p07b8uGaL21vnaTqo3uC9HUw0HFyEXZzJqFdo8ob7iQex62x+Ns1KcAvB/gxI+y
# DATA GsFTZ3jyyxQ116xdeiV1GTqVN1I+r1Av0BpZe8cjo9I9/GSyb8pLYr9WIwkIjKrssNc+yptU5ZTEtlT/5SYBrEINIbm6TK9s4oCf
# DATA CDEgBAikBTzBFPG5nynPPP6hpGV55QZAUmIkBf/q50rC3y+n90b3+oj7+vKF/P0IsFQrPK6je4+kiRKlqLlhJbuUDcmOQO34B9sY
# DATA haVzbDrD9ilatGFwaIao4d9o1cqzq6u1/aurYmVT06LwoDjSyPGgjmSFk7rppn2/7MLnyLvd94VhEA+t9o1sNN7MTvDk/PDBeHOy
# DATA D3T7bYGqh55Yr/EnvMFfPpIuu8O+i+vOXrCO0aFkXlSSndMh/xmsij2xn6HKTxwgCbxY5V58RJkFWCVokOUeIZQMQsZ+RJ7GHz97
# DATA Sspq1tsShNPTeMJT2ZmHL2vGpnnG++38Xt90qJmeCaIr7OmXYQ9vr9/6zvbO+tqt1ls7O5vb9CUs6WurqysLVNXajXegvrWdt+Bp
# DATA Wr/fHtV73f26lmTr7YOTrPog2x8NBuN04fZ3N25/r3V7Db55a22bviGD5Ih06jkZP1v7ExD7xfp9ZWn5OuxuOF/WeSLxDe04ILt1
# DATA Sm6EK4Ko4SJWswP4Z5Sm6QLsod2kup1Eejea9OtUWy0fHLyf7F1HmyHDn+ADoIjNV14pwf2e1FGOqPezcX3S7z7Uh/QlNgEdJul/
# DATA y5FAvPzKK/Lhy8kHCVxNw6S6/iOYGWplt7aHb195JbUaos6fJNXq7A6KrnsB/n/2MDtI6uLORWwZ+UjW8uOEyifVI4QFzU4GIFgc
# DATA Hl5PF2Aq9uxZxJVpUVrxkg9Eo7Vyo5Ln/Iw+as6SIgUHqRz+620HfDwapAYSBxEyGBFHvg2aleehy3XQqpp++R2gf5TUiyArkfUF
# DATA GU/iNPNTcgBBj49HKKfHfKTxPFQXlzQFVZBoUv/J+1g9uTAsDl69cqWSUFfcVOon2biN0HcwYvUduzqo8cF5gAttVBqg6heoXcbQ
# DATA wyQZq4/RLQJxi18CQZMEcCzE02AX0Z4Ti8vL8w5aFApoXXvkjR8ezJiBg2NoskSDV0bOB+3umLcAsWIlFQXbPckGk3FzeVE6hteh
# DATA HcPpZNQmdA3gM94hvCPWjcG10Gn3QES1lNJUiXbBxAtW1NSqAtZVWxDRXhtZ7xB9intUjhqKUcOCBmNFXbsnlo4CL4UCgNXxm/RE
# DATA Y/bArdU9RAEkm5KnkBBFoGReR1+Cg2OooDaE203r9k0twUnCri4m33bKeB5K324mSytLi68uz32UbFel8B7jnbVdNehhOs6Xsqqg
# DATA bsbqjfF9ERV+1j4UhlDlHq/i/95ch8snubG+tbPxnY0bazvr9LR26Q36FySF4F1aUU0S57ntrB82Ewz4N+FwgsGIps4yEioz1sOh
# DATA 0n7gPQgXQU2cmvK8V9tcf6eFw26NByA0bNHfJewECBblcq3TPcpyNQXUa2KL8Uu4z9GnQcB9WvISbjVyHkAib01n2amhJqhjxCon
# DATA H3B9765vbXzn+63vXVl8DUg9TBls8htvgTzkfAlSSvdkcmJlIMdvd25tSxQR/nl/qbUsATLtDuw53MRIDGpwaw3G6PJbwvtF6ANT
# DATA l2O0IDOBQDIYFP+2rswNsRJeG7UJ+PFuw0NZHcccdBAeQzgBNY0wvj76Ig36pVK6tPxqbRH+31KqOXtDzmAGSsuI3/GwVFuq6G5V
# DATA /S5jRvF2DrzlgwI/G+yEmtYHo/awxT0qwRdswwD+SRGNphY4sU5g5iajIuWHuWOcvcafIB0cZtmIttl+t98ewS4YjE6EQdf7Da8d
# DATA tXGLm3EzgzAw7YfoVOxABKJTBobQ/UTldLLRfmG7VJlcUM6Pj9JyYWtqCHmGt0KvdJh+d30HiCCexPpSbQkFprdgmhrJmZqtc3x2
# DATA Qy9tIznooZ8VSlbwf5j4ksSVcnnaTC4vLiIx7JLinLsARPh+CZhYZeQo7y7t4R5dXVycPlt8mTB4kSMZaklVZI472yJw2MLHBvpg
# DATA +tKHkczy3HHHdG8iOgy4RfNelg1LtWUTROQW5AV1yZudR15W80OC+P9DYoEPf8U5iVHAwQC/nRub5BeFfHvth8DGEkASEKYKN1ku
# DATA S9KXP0pCACSyP1dpX0KKi2aR33HWL2RXiN2tsi1IcSJKhEBbZMnogvIuOn9Bm+JmdQnPl7ABrfHBkHY/+ZsJv9HqDQZD9CTj0MFK
# DATA goxNCy1DeP068YSz9HrjXt5qdzqjLM/ZlyVFSaMxW2oBupqQLauFusrBwaBnIvH0gOIJa1wFhC7syN+RwTI3Ld/OYov0VjmkkFFc
# DATA reQs9sm58tsOnGEsA5iKifsJsRJf+rfr1461y5lSpXCGfiwS0V5sKBEYpxA232G624BrwXnqsIfBPKCo4UyxDq11to11CN0uCbN4
# DATA aC6SRsHUUF/0PukR7B+Kz3JgDlPOP0SPz6SB8+sokuLlJw/IKdbugApPZc7gAjXrb/j6mbMhVn5rjaDa/yblTg1JAEjJqVX+aNIm
# DATA ZfchCLDKHv8KvsGrxxDwcnJ2pgTX1eWl68m5dpqA4ngq+Zt/uJT84MzuyDm090apwU6z5TdeiVWEagTm0vlg0/xoIc0+8o7fQLg1
# DATA DCMC5+ba4pQEKiRdSTzsU62+e5RQZpQnmMDQySIkUbM/Fw6bj4W6Z60j0Z6Mjwej7vjUmn9iaXWvVldX2OxzmJrZ1YcitSQWPRcj
# DATA XBveCTB5C9aGUSft2qK/Y+xSdOwKigh/Q4rpnFQZtopidXX1+gIs0MKM1mPNOfXTPJjxFrZ9ZvbkOVU5YOtP8g/JD+r3ag+yXq9K
# DATA 2FCs+QJhq9fL+kdZ3cXpfkX1lC3oQJjPXP2J9MA5nqfDjHTLdTgt3b5VoJu39zEEggU36Kn1coyMGzk2vjIZdZPm6uIqv5TzoQdQ
# DATA t/b9yuK1RFlLzvSWOX9llP1okqG+YdSlc4Ezb84GQx56Kr7LZqNcTtx9chYSHppToHX6KssTkhNqy/LviqwMFBll5I17DOQWeNf3
# DATA Mz3sGVsGzrS3Zc78DhTsCX/xsRe2CB65q6FmV+o2/be+bKFZoeDr4ah7H167386YHly75ZnzgduuPslHdZi+UcYsRf14fNLj97Du
# DATA AwrmMZ9kyFK2CP8e9lFSh//UrA86ndYxSDkwqd+r3mDJuYp68OodNocBB5L3u4eHSbv3oH2aB19tIY7jKBtVNwe97sEpKiC7B2MJ
# DATA MKo+OM761YPRIM/liVON3sc/+Iek/hAnAJ346/Y5O+h1EUMEBLLW/qBzytqLRXNUjkbDgxarE1iEg3OwmHvvUaiY9h65a/oLjs40
# DATA Bo66SAxc/DjCKO7dq5XeeMkiKXQ1dbL+KYZfXo+fYO+843/qfOrlwOJ5XVhgo+fG5rtXW7fXd967s/U23mm6i63u8P7VVoa21Ty1
# DATA C9+4c/s7G99FwzK1nXZgd5LTabo/6nYYlS/rEzmCKlbhhTDG1lPMvk6MtF1FazCk7FdntutfPxujS0yN664dwVGBFSddpqoo7bfH
# DATA 6blUpYF/zlx/OixbldHAJ0v4gZvxisYr8oDyO7WN+5iyCvvfqSh/XTvsYg7PUhmK5ehpAy6rt+wXWQDdqgoFOHLMOGxs3r/a4ORq
# DATA HOagbElPOUsypa6WJC6Sf0B7W7PjmecCCj2IbBN0QJWOWDGzqNzmCAj1cjf8ds8DrBoMlbeo+p7Vr/aOiCSfLcVK48aTLch5m+QH
# DATA OaI55e3tqRGODKil/b8p31413+JejhR9iNxlu8cjcN9R/md6F2vSG99sd1F7e/Pgl9JYxTLfgYftzGNW4WPGdeNff0LtegqBEOfA
# DATA TmAsMntfTtTS0Z/RmVHRQpQy25kllaNKClxO0hbqFMJNyNmqZheLhjrIGXtKyUB4xqtyfp7OFl9tfVZBRPsTHaJbhNkXS4+h0xsW
# DATA pcfAU/NN+CDPRnJzWpWtQDvL918mlzQisUVOszz5dh2eNORJQjzPltIIkYwKwk7ET/4JaaXQEv/8xwJARRBVs1xoQZRso0epj/Wr
# DATA 6Xq5IHu2+jDqImjVyv6QJENafpCqgEMe9VeW0GlqgqrOi1tJ5UZKua1zP2Qo2nPvNrrIjSRGxjCJrgnic6cuukXy0/xgHAIty+Pg
# DATA Com4bnLJQj9N0wBlMqco9TCRucppIaUDN1r0ZPECemF/3CPyfY8C3e7Vapfv1ZQ8J6SX/KRIpzQeKQx8pJKLaUyDHLpmSXeUb1Z5
# DATA 2vHiEyQrIRmQ9OhD73LKE+cnHta+6AoRyM54FBwl3V/FDFjbOnQns2YTjwCGOwaUO65YD45syIScnRPkkOpHbsEe0rLLm5jjclfp
# DATA VJxLUD2HRVwMv1LXbNHXRw9a0ysIz6Qqj3hYY9r2uvJvJ4uRzMF+H8yHQe+ggvjMXuCs/970pzAGT12nMd6Ip2fXTCz66qKBbami
# DATA a57ymT2j1pf+UMMa1IZkR3S9TlO2pSGk0TlT94IjBKhPjAwQtB/jqQnCQw2rkSyiq4g1UHhyvuA4RUeYenGkVu3MuNZDL0l9YjGY
# DATA IMJMLUT2bbyx6I5iTgqTPcO2ekQGALIekXIUuKiP2NZEkIGE4KJu8hjJCnPf7Jp7GqdTdWyh6M6JrV446IonDQZSdNkKX50uaGn3
# DATA JbxCnOmKf1cqYEKE2yOiawW/hexjjf15ndtCj3raGsvaOh03HVD7jAXjhpeemyNRPJbJcbgPRXZM7NLrHh2PlWhQkeuqheqtpgTD
# DATA k/MePCcHPvyujj3AwAx2kSPAB1U4Gx+IY12d3wqwkkwFdmAwGQ8n41J7dDTBkAE7EDzwI5AAJA7Hkx+10aRvvkaAsyGMMmtxvWJl
# DATA RFWv+lNcCpauWK7KvgHYqn6Hy68/HGLG8Bm8mTlVaJX9ucsx80FDEUl3Fx1OXIg8GROtFNrJv8H2VGIcaTMfd2CcNVQUDkvlBb1A
# DATA vAdKJGcftjFCGrmoIHGrtVWSeqJLw99Q3Od9XczPKWOMR9hyWzQ00xDInzVxKw/HqKGJ2LvJHaXwk+FAU4d9VKyi4FOpdpFGpO0e
# DATA A0/KtVOOapQiHCGlf/wx2/CfPbmuRsZcn5M/04iyD9qjDuuHpMeqdfNOHXhYUDKAW37jct520+6QnHt/SP8lvQQVp1jA48EDezjK
# DATA s0/Xt0t/0UTwX0j5+CWlSZko779Odl+cLK2HlPsMqp8gEGEuDoH6l4MjwZUWqufsySvaLDIIrspSCHgdt6yNemmb/G6XhrHnb+Li
# DATA 7LK1xt9UMR/S0hVMaaXre3HB7vcJ3c0fk4fGPyJv9/yj6MCUpmDOrVzUoYKdGnYCpn1KN6w11/4UZT4wozbMzGu8Naw9zQo3FtHC
# DATA MbQPkE634FsewHJaPKNba1XKo/rh858S6u/HvoKjn7G2j6TFWkhLdGPNZSOAfZbcpOvM6vN8hzYRH/tKIt58NA1wDPl6TC14LzyP
# DATA VXQQayP/mp6d1bbJ6lQTd7/zc0QDKy1fqyCDulgOQpP8iHm7EQlNDtqDIz8ac72VZGUFBXGbiFm5vNR+/8H9N0r3OpfL92r2P1Cb
# DATA UBgZcJhfguvCDDduBjd6XjuCTTNEbgl9u2Suila5SvmkWXfoL6+s0zqa4rJk+dpl9GVSYFLLtZWV2tJlo5y3eJfYvSTe/w4htT+x
# DATA rhZnuML0sEZweHWMJzBnbTdpyYu3r3RffxScyOvJ7bUd2XO/xX2OKgHy3mIOAH4ployYrinbM9LZQ2B2HsC1UlX5nZhG9w9lCPFz
# DATA Wzwc9WEi9QXaxs/VEODhE1cR8kTDl1/o0ImDWBRpaoqyWn+L95y+LM0BEp4a/+zlkbN6G+3b54hBT1otdFPNLdAp0UJTA1GbT+yq
# DATA jrbe7efoK5pyzge4om0oBw2+4mr2C7KdFBmPxNY8h+HoJhuOZpiL1kn6wx3hWnxmG4v0l76dKSy6MdUgdJEMLPLjBapRy0TVFOyx
# DATA /y8blKZwMoUmAcfEw/6qTyhO7zEeXSr+FG9sDcfxAsDK1xOneoswaNuDSnvBQPWIT6gEYD+jHE6xyf0Zz2pGUyKAFhglhIYUEcyB
# DATA LZ+MBzh7fMcODg/TAkMzkULk+L4kTxG4QvtqFuArCm0kavgJ8iEY3vixjTn/GTm5RSIVPRihGLiwhLg4maUryaXpybd298pWrA+N
# DATA GS8HHGAjlLzmcwkQ1wYfozsaDRvRWMS/e4F+aK/kSHVKTXDDznIQcRnXagQduFpJ3s5O2YkcYwnI98dxbzST2E9jcbJhk+jUXcq4
# DATA StcCk3GL4ScCY21k65/CJvuUzAx6Jq8nxUjn8RPFyK46TSbPeTvnOJVvpI+pDXjfH5ekOWTakzU4P43pcHhsYPbsks9/hg6zHMZz
# DATA SsoQ6GKwi+I+KUxSDoG8HZdiQKPalK6R1nSISaqjXZrpyuLiIpvdH542NfISxfixlzuV9qEuCnDavMfkiA8tLFELdBaA9LcIAUH5
# DATA 23NAsH7KJ4EekvMtBWCm2hk7td9x9aurK+ppt78/mPQ78uIav7lkf+J7++tYxrjLf/fQ64ohs3aX7PjFeGgm7t/HsjMkhM5QXze0
# DATA zA7FdNp3nPdLbtZXhvQh85DT3ZeaMzr3a/Imohh1zv1g+SCT1h3TQnhuyXNeDb4pH7NOzB6qsxh/zqFG/bG/qaEUAi65ffZiX7WV
# DATA wDp+kRUr7FIkUtFkZ/qM0qc9Ya3Kn6W7pmsarWaX4lBiiZokBso/v5GTG2bFwYxO3ASndFqJut1LbMrznyVrmxsVZ32eIjoGo5o+
# DATA Sr43ap8a4IavJJGTBKUQbIMFTTr9FEbRFQqywM0ZQiMyqclfYInWej86B9Ne/EQHPUf6Hx6ta4tTe2s6CwXn6VhBzMOcG403fOHG
# DATA 0yPjVAsW4srsGKa/8OTXkmf/7CdbcnzHJK4Dd6o+jjUr25d7V0bSfPuIwCr3CrWKmdZA6Gut3Xxn47aL+zIfvTP5WyIMvgHHDnAe
# DATA PLzrYrztYuCc3uDoiHUSZ5ZvMuonGEIZZZqhwr49AxniYRXdwLHQyiLBv+AjKgqPrqTiY416wYFKdQ40bIQeUumk30PpMB8PhsOs
# DATA Q9oVbh5Tj/JfAQJToYuyyq8giJQdG0r4PKhm0uuedMVhuj+Q/p6l+eAQe7a0uHrtyqtXoUPH7VHHPDg/P58PIRrkC+XsxEMXLrAp
# DATA vGDWv8/Y84S4bZa0nmCs7P20vBfV71I4Z3PXiXeTwKIGcZLxz+4PepMTzBgg6JtVDoBm13p0pjegnIzqnzfqsMp1GEVdHhTU3Mkw
# DATA AC9vDfpNGzSysy+e6P0OgeNRWnnJQnsMB3R8fJqeO3iSDAY6+6PzaDf49cFxBqzlWTqGHYboy+mNd25Wt99av3WLlOCTUS+pHubb
# DATA FN3RqNfR77+HTDlO3VKd66CcG2QTgDkhX/dFUviJBZk2dc5QmONRl1CerzIHOhq3htmoO+jwWchtYMyQpgSolIixNMSAP8YuTDUB
# DATA sWxQiEWCEFDxraUB4BpLr9WQ5X/BTcaeHccnFN/RTK8sLZ/sc20K4g/meOfvcJh3d27gOpr9pXpoojYs9Ncpzc2zgMOjVjdHpftp
# DATA Ur2bvPLKmYOjd55UO87Dm2+eB4u5MmstlxfPy06EXl4w13xi5OA0Xqst15ar7d6w28/+hoEAGu1scbV9ZXF5JbvWOegcHF5tZ9mr
# DATA q1dWlw/aK9eypewK0JPX9tuda9euZa/uLx/uv/bawfLK8v7V9tWV/eUlNJXNe26LJlasMdb3ZFMS4w8cO/yLf3EkLZpWGMKLnwIt
# DATA P8lOYM9UhxRRxO8yOJJjbUTCIB3uF/72uib/UJyOXxxOC10Yr776Kr9C6oZ/LRYOqHibGGjh6kGPgG6r+Rz9GeJl86ftEguB3CKB
# DATA UAqm1CFxRBTVAYkSP/rX0biHYr7nuWu/ZwauGEKx+EuKsVVR7P6LwPks8mlTsRToGBW8Rkjha4sVDI09L0R0VryhLTiwcZydX78Q
# DATA 9knjvcXEBnqo+TuGdHP4r6fMK6ZRvN9810Y4Dpz19+K0IFyjcPcy19I8u3SJv91VfAztvcKwgUYsZiByBU6h9Pb3iuojZ3jIOYSc
# DATA 97FzF2M5ghVG7mMpemzjDMKLXfTTTz9JM4Rcl8apR3qYoRH7Zbn+zXiw73UVUiR8wMvlGiLMlUbN15WvVPawOy6NaoP331hsLJXL
# DATA tQOyiZfKXgl4VUS/HCpzZRaVWVqOMBbLLmMhNwTSHjzimDvKy62rCI5FIA211szdueeQ9pCdcFkf2Sg4K/y24FTw28ZybWmp9ppc
# DATA jQEX8d07N9ffvPtdHNjJpDfuol0dYUIWkauQnZdewwB07C2QjwYrFdWf9UlnOI2tiHPBwRm5gV3lDDGEu0cujNT/un6FYHwVmZEq
# DATA Tmqjjv81z8Qns87/2tYIq3GVyOvMqogyfnnV+FnAdIDkGQdqmawniZ05TP2Ja80NYt44/styYsY0JQyRopYwsuqsk9/ds9xBKD2H
# DATA dYojSYOdQnQk55aJ7MCkZoq31ovzsMJLNx0+WmtijGQvY6xM2RzAPKhtEY1ETitJ8A0Ir7nz0eConk+GuDqEpB/rcki50R5Vx3lQ
# DATA 3FesG0L2Cr4+GIwynaIh9jmuo1tqL87akDIU1zC2j/YCZZevPaW7gGF7rPflUApS+3ZPgbsEIyMovuIlGfdyPKtFF7wFZlREueht
# DATA Y6m2sgTEy5Cu2P5cmMZ2x8BWp+00xiRiz2pDhxhWgPzVOnXxu6NCRJGmk74XnLuL1jr7iFywwgcPHqgKY/gK2Me9SEyEr2SNBKJF
# DATA 90Fk1xVDvPowYpqW2jW+KOE+/3NkyTJ9nZ0nK0iUFW7LSE515CG9VFr4y6/aT5VFmY8iebJ4EoWHE4TOhk1H/IpJmaIL2jg80awj
# DATA bF2W7CcPT3kuHp6G3eX8W41EGUvSwYN+1rF6Su4UarHKcyoDxbHA5prvjnp5mGJoKgD+hcRCO2nomdPyJoUdi8uD+4bHHjD30w6v
# DATA U8EOAqTcRYhd3ocT+LOG/1ktlcteRFY0mbk6fFOlsHKE63DGawPcNl1LBpu7FHhtk7XfjkGszEU22CDmlXLMZDMMPI3YcLHYW1Bq
# DATA SwrRFnCc4dz7kw2w060xjilWmcfKhc27sLzYfswWE8vVYSeZ01k97HRHiMJTMnEi8jmpW1CKyRGIs8TpEPEs/u17Oy0n4wX+2Fq/
# DATA ucF/UZoHO1ED/q3yL6RlckqSMO4zNxkGlLu5sbV+Y0f9CpJZVGLZKPChyYoDv5wkNm4OJgV+gkq0TiuihWHnpAt6klHKAlPQSg8a
# DATA uFhp1xtyxIl0AJgZ0r0gAy1pG/rostrr/n2GcLztzkLoZsXm4qb5CN1sOqVpwMjEhavo43bPT0Ag3dVNK+M0TAk3RrRZj2YKKmfB
# DATA HIhrHyoFWsBqoDzd8vIluUkQc5XvuBHzl0Nbd5Q2SbrByEQ3Z+4CKx5AOuHm1WuELrwvkj/RcoC+UA5FZeq/gJes7yuns4epQNgo
# DATA 4EY0GPYAaBzlrijIoaZSq/vYHFOTqs2dOwsR2TDGz0/1U/ES7JzrQ+wkaA+4jDObhpwvFKMKqHRZ0RD97iwKyxeDStqlZ9CQRDUu
# DATA Lsmtwrrpopz7w4npsx29VRR2SCVN4rKXmsnUi7qQbQgSP1qXXdhB7EekdPmCMAWsZdaJxU3wwC85FuGPEovwJbkSfxiNfKbgQxo7
# DATA iiaJDjxU7sUnlKPB3nH7Gaw80Nv24Rj5yXavN3gQOuEpAOgYCbFhsga9DoqhD7xtzY2UHeVaiVrUHg3TWrChbXl1sweSBjhYfQev
# DATA OlZZ4BLxf2nXUZhMQaGdY6obSaRxO3cSbnKYj8bC3GcmOGIzNvm8cxbJ3BfbhAiN0RMEhJeaepLjZ/BPnTwnJpYkWHIG56ROB8Ce
# DATA A2uQdUq7pRNeaXRaxnBu+bk9mIwO7Ac3Mwy2IHpuPd16L5W04BTZJhlq36HmgIKSy7jauCxH57R/W7pH/IfZwfLb2rw4l6NBD3Og
# DATA pvvdfkd0XcSSDPKaLLT0Z/2d22s37m7vtLbu3CEaTm4MWhcBvTUuMqQO4cpxSClZCXXRqnolXuqWCxX3Ry46MzLxEuK3hD2gxmlD
# DATA AKhnCppcPuDqv5Xcwdi28XEG/zfK8J5QTi3DXrsPoqioBqTFk/Zpsp8hAmTWqSXr9zMQ2FWyTKmQSlKAfHu/2yOEEsmex3mw+LyT
# DATA YgvuDLIfIrUlcK/xQGhaF8OTFlTGUXYP4jX6U3MSqyz1Ui/mlDFuWKoxOowhvZuaqpziMmDouBIktJupDwmBLmmtpqoAUzpSfBPu
# DATA PfN0Zc+OZZqfBPDXy3tq/5CMAZLFznqLZZY7Wxvr23PWl9MxVX5gXPWSpxgbZT04tvcpAzUVNyegpt61xgM+UCq/uilDnHrwYTdv
# DATA zfWty9w7GeqkV7i26GOqHlBCzZwu/WUOIXcDru8ZU2mVFG50IKq77eohAlCfrSxj9LVbGwIgSF3O4yVi3+IrsKsWai9ci/AU0y+9
# DATA b61dxIQ+oAMx8o5GbsROIxB2Mn4XQq+4Fr7bfHzfEfsnyvVvwmaFtSCD4o32cK3Tkb9ujgaEALA56t7v9jJ0k9tzrlCPQzHcHnnd
# DATA h3V5hwnojH3RKH67kZxRnpT2sFybDIfZiDYfTh3Gd3QfQs1rmy2VdLw9pNY8EQgzTgSERudKhrvGBSjDRcDe8IUj/cJ/zGVDv6yr
# DATA JpJYWI1Y8UVSUVNXn3wALL+xMZ3PTwnsJmgqi9uoXrgNqJ+HOXPuYIdalLy4YNQ/OeRPTAUNzS0jgxw/ZQYHt8Bw0CDjAgr1YkNI
# DATA I9YvTE1qWcmiBUM7VwOvf+u3hWgLdy2n2SLiEqoQrDAfBWozt1OuxMPr9zqTGu5iqxq/nlq7f3AcyYaI8S1ONqRknuxrzz+RbJXs
# DATA aky+NW5Ygqg2ShdURJTn1DngVYgtOIBGAjuoBH1qZOZ4EQ/kI9h9GGnxqRUNorypAzDKp+ohzsDXIP/ZpFVzpt64baZWUHIOem1W
# DATA HEQ0FGTp4C+Vacn+1BJVSh3DWocqLsqVbpcgIoHANdZD3Czj9uiIM53yX7bK1SpaGzEITlpn+1qd1m0+/wnuuqnKakFalwoPdS+K
# DATA ORxLJyaqGijqX5NSSTNxcos7skgAMqTnlT8uz9A+Kb4a7+mH4xLf5C77qFfajWYUzprAO2lV6IGA3VDbjJ8g/XBB6TTnJu3Lzhex
# DATA y5Fp7QIEosOoDLytBDWFvmvEecOSfbbMZlRHlcu5p1ewgOWVZ+/USdbchO/8ifNMSZHT0gMX1bcdmYpSbC5e8j5kSZb8EHkGLIVF
# DATA bKs7dRKkhzjBstin1PJOGyD3ctBwHOS4UMlUEKH6e2H6IlRJUzO+TWUvLQQijtqjjQKY3GCzmnMS2bblYrw8S7kaOY24M5lxVnXt
# DATA xc/41HlDZ8/nH8K19VglMkPWmOPHviIMdn+i+EoQsk9XGiU3El4a/o+nz+ta2aRxaCa2ybuUxqUMrMM2ataOM0lli7uIVMj62iAb
# DATA vfy9m250yNNzqqWeMrPyc/yzTBb/IfsC7oqHniGtFc2WxwlsqFg+GGA2QhLedyNkbsqFh5tJ0eKmTefcxY9ePgWl0fFc3UCO95Dq
# DATA 5Qy6rcmbYM/hZFgjLbiQbbRQ515WluczJiuNROmaFE3mdRGKiH6bvIcaMmKLtONW2FUrt2cq1hWp9TN1WFWfO6iNWBcwpXC2c0TT
# DATA 7WTbuA932qON/uEAbzh0javJbwtfsUV26gzEUMlgW0KDcSXBfJ4g/9pwi4NxG5Vr0BHKlCsloHctk8xC1dLaPx3TjC3i0mGVNYwR
# DATA ceHK5WHyerK0uLx66dIy7QtqBh5dTS6p5zESgGMUHZf0xCT5Rdtg1slJPZa3D7OEQrjs3Ez8Ra2w55geEzticA4xEQzmHHlYOEE0
# DATA oHA+VUGfYSMvP6AMpmJd0mv0qD/pDfpH30zDqvKixvNhe5RnhW1LonUqlHA2FLhd2D4N8jspj0nHaZbrpHs0UjwZi1Hk1XMwtiSp
# DATA lrSEPn1Z+6SijwKuTouWs7msN8gKGjQwHQu/WFqE/0kfX3755TdxYhJOfMO6197gqHsAu4w2C0u/yYNRlyCWuv3xgDYOATYghMR9
# DATA 7DR0I6tBZQsOt0mCl33VqkNyQLSymSwu6Lyi6gwO4JSX8K/B/g+banjsKTj6IKWRduGMNv1DTNAgMi2e+jJTCVeD10zjsC+Xm8mS
# DATA i5ba5tTPrBGkKmokg7POy1dCcC2v2xONxzX8GqTU9j7IsZNxxqJqWqullA22HWS/NDvobp8Oaj881QQgijBO2DB3I42iHEsvujkL
# DATA yYox0Y8ZtS3REwaPZHOXp/RKb+J+jOBgPWFvpH7O2cxo4Paj161dnFR5zxT1wCJzAVXTBymhwFq3G47Up25bzDOI81m6xMrT2DTa
# DATA gpunvY0KSlNJcpYftIdIAWCrdaLSmDtlsnhRU7M1hdPg0e/2NRNvOLVh+xRB0zxKJL2MQIHZk+AmmF9cRIQU5FFzwUCJpJufqdVj
# DATA OgFn0hpU0fLVuLk/pR943R5Pxt0eZjx4vzXJ20eZWs3aIdqPvu3s0MvJ1dWi69dCp4LTcXjYPcBcX5ga730issBmnTDstXegbbof
# DATA lT/VrSzXAZ1X7lU4Gv5GMgdcYEOqzObw5QmcfwOGq/73rWT94UFvklNhTESNB2g4yu7jTCedCXurqLOfs1cVcqLqAmG3rIVIcmvs
# DATA csVZWboL0of7KRF3BvRrTN2MB8ewAUq0/taZIG+/v04WB0tLS2xKWRxcXYwkMmDDHbP2RVvPJP/WpePnbb+HSXEta1EbZMQuWmjk
# DATA s0py9cqVlasFuZyF3lAtxSmaC1fyAczYeDTp42p0CnJU84zWcGmyEjUUL2empdokI1NBWanvEPbHcSnyOq8d5qf9g5IqB5PYHyjQ
# DATA Tw0SBTeYdgQZnsa4Hkt/rLaNQ3vhb/Ykt5Bb0VpjvMbQ7QSFUDkoKD5RyteqeJxHsdI3aT9i5Wg6R7zvpv12Y3Odnmejkf9cuJ/u
# DATA CWFFoEm6jWYlgkcflZYwpFMVf7/b61nFaxo8VXu38nOSDGWSCQ8MimgDoeOLGADBT+EnXTjziqMnsdwK1+kfPPqwy3ALTka+Okq6
# DATA JC9jQPQ0VGubeFDqlPjcet3pto/6AzjqBzkDk6rC0BQfrqWrK9dWy7VORinS08n4sHoNI5+wKzmwj5zcN422iJX4LeqQA1XuQbs7
# DATA LikI/GWLfgitxHitG4NJjzmrQxB8mVVGYkE8nj0Go2/03jhZhmgaA78i5Nu4yTnh7tIb7T4JHXDp9E7pYFl3z3Xt7GAdESDqFOXe
# DATA USB11JdQWtIbHbVOvQyozSY/kJOivJ4xbMAapejesNGevVlpcx+grs3eGxa6/3CAuyZ+txXsLPtVsIbif9xvD/PjgX0oSEsK/Z/0
# DATA m27CBM6nwYWaBTTKBl4be6oM3zghHiZrieC3qG1x0n4f5EW+MBE4hnLAM+u2D/OG0a20HX40AXYJ6jrIukN0n5H6DgbHGSkL1dhq
# DATA yRbMHYE+vZ9lQ2aVIyvfa5/Cf4EMDyaUSoVHwoC5pGDGpBE2cTVgumqgSne3t1dhl2JhwubNL6EOl+mUg+2rOyPEQqP3il+RpX7b
# DATA 6Agcrd+zxHYjFl05TrVtktua9PvEAwXGs3/XkOYa3fwrVKUWqp+/duyEgqVkqWMpXYzoXj8pQijiQdie455RVHSwVmFShu5pWyH+
# DATA RLlFUjSzwEcPhY02bl0v2bpc0d6/mBMJVu/Zvi1MwS8IY0CBbEWtrN4cP5qm4E/NTERkAi0FWM5odsq0opPq8hkwxfjBrtJFwi6n
# DATA KeeHrlrcZcmneisZxS9OvihkC9xquL69qDdB4az+kfI7/HyO6TN6nGASLedwnKaOZJu1iKZzzgIezVVSYw2FGVu+JUjuaW5E5n5n
# DATA CGI6SVQoUEy6+THRwaS9nyO162VHbUrZjEE2bmVmO9OFxqxVHeFT8DKFP0lKE5YlryW3M8zLnT8gXx6iliDso4uHL29NufW1XZ4G
# DATA ypyGZVSLvS70Yv3XMGeNY5R/Gl1cy6ZznZ2hELDzK7KXCVwtJd0lSOkPZyDdxzV46hSRMgp9qZQ+8pLsodFRb7BfSi+lZW/Hoi4P
# DATA OSzMA9DDNSsFwqxKK+CQLJy3knqj3T7cDATlaRM5NV8IoWn/MXn+j+Qd8Qd0hngczuvT2KGZolLUWg0cNKw15/22RigqOJZQizSM
# DATA pL61TQGWordwwL+ZYubjHfH4+c+e/1SZCWOOL7THaFOQs7RLkL0JoAF5sniwWGoWpkrn6FmkfQpiNHYK9SbTrUOmyeA/y5+pXCHO
# DATA 0nJUHmUKwHWUaUgAScZVoxvFsQ+qqGPkVaLfOGeGeTqUpfDgCHq6FbyGypXuYJJjv6zHQMlQrXIanChiDZFjKJmabZ8Efh/XEfO7
# DATA OV3vuHBLMljxL+kyPGLDpKu06x5l+dgryyBfkdIFeYIUa3F19ZwECqxy+kH3bkKC01d0j2AxGQCTE+8Cef2SvUbR8v2pEFaNlftL
# DATA hL8Mtjs6CVqTQYGUFG9PyHh1eFd/OGoT6FfkcVUlijpnmVCtGs8PZyimjbs/6Xd6iMc4t2uk3auXZm/9OqpEeEoLZ/SfvWl5oibl
# DATA a847wuzsU5Vp+jEnWrNuKXThIF8CnFCXz3v2iFIQYDU/oWdqGSz8UQT8pIoeo1OaSSYvaQ8eu4lPnA7GN5g6obKVLDoMpwb/avEW
# DATA 9coxezx1qv51rhRzztz8SmdrgUFT+gZ4IfRXLiN7E+oMbIO8pkPJ+nauTxQrSR8HfBpxJF1MbGspptFVORkOHqDcN8hzjBtD1uqg
# DATA PWKzRD97YFXGQoLldJlsTvZ7wIIRy/PgeAAtKHFTmQ7b/dNEdC8YdVCzNDpcS5chly3Ed2R9MZECbVybsSCu3jATwb1iuUDYn0mU
# DATA jtUg5eFrins1RfU1SLNJf4rvPOouMM1TxiaDhm+BoFAm0nLB9JNuENur4K87ra2bd27f+n7yAf9SnLt+cPvOd+7cunXnPXdLjmPE
# DATA V6tNTZNe5mJfiWJ9yTot+0vWd5DOtwWSPkjPJbl0BJG/EUiSf1J4kBjMh73B6QlHkhZFQXvfnLRH75Pgn26pipP/58NfEyOiEtsb
# DATA n348a4pdgwN2ry+gSgJ7pEKSjcRnpR0tdprV6Uddk7JOsG1nN1VNsSOMuxoqHpwSdps70k/sgK+VcxlxQvjAJ1q8W0P/O76HaXI5
# DATA NrwQ3S6vtTuMB8QHxBwiyzTN6abNutWpkMlcUnLeCYhULP1X2GrsS0FNxoRP5FdFiw8769m/kOsZrjanmviYXdDCEGIs/D9gByBu
# DATA 9E+UdGPdLuo7u30/+xthm0j2MPGia2Duhd00oa8DgmR3Q2G/7O3FaoXrwE1PDrfV1+Sf94kVcDi9MSZjekLLe066R/3cCoOn+byM
# DATA tpDEDv1CeYY4d1ZHfUVqKxlwVZ+jJ9c9fH66iHC9lJSoziGlRaZkZHjt18SKYrWOM0Af0gkWv0QEubdutlqikgLQLQmlvqSslB+y
# DATA wkehVz4K20WUyydAwPOk2msHIEni6v5HKPgpcgnQuHxCY6kkxl+SUpxg5yjRCQaHEtSlhBA9pu2Es/AkUdnknj2thQ2mvBcN/rr+
# DATA BmWqp1Ip56R7ZHY0+yvimVB4guVwLP8npZX5ioDbf+bFH5AXLFQZVshAamFt2MknvC39WAbYnGE9o+wIxB2UH+KD5tOKVZCv7UEn
# DATA eujgYcLqY4VUkAwpxopsjULr8WhNYEWrBhQofvD3IrFcBomwEoHu1IiN1WE7zx8MRp3a+CEBOVrQYRWF8lVhYK6KzGJFhDn8A/G1
# DATA 3Lgvl7ixz08oIurToWGynGD4gEhSPVbQAzNdwm+I0b7shnAjRVcNs/haqEjxsjBmqInr9o+aYkIrO26oRJh93QqnEiI9A0gHdhZ0
# DATA PODf2bi1vo0zHDC7ZrjW5RKxjpDRnczU7pDZWCuz4V4rulFcJ2AHyLunRJNO/rL3lCDe7XeyhzPunOc/qyDV+XFiXNI12aLEGzFC
# DATA nqZ7dgJT2cO0PRnpQoGtOhYhEDM6xh3XHDh0pza1YLomT5lA0aD4tSXCKGuheaEX37McUjMZx+GQ4oI/8UQmmiok6E5PeBVNFQ5b
# DATA V4R6BWcd5vkRwQs/cng3symImSmot+wucmEeV7pO1V1ONTMz5mR1MW1Y0ELqPucA/D2fD5vdu2KeKJxQnI5/c3cRXmlzz4SAeHpq
# DATA uCPy7PYGZ5PDdwq8joiCHGWzevwbvp5pz/9TBGi6IYzMUTbXnpi+LyxEa29iggbm3Rz+BgmaiOwVbszj+MxJlxNs2LXg7qwHEC9w
# DATA NddEqJVTXd5trCy7N8vMMxzGZPH6R4+zLDDviElfASR00lmVWhsgGMcFlnue/R5fVt7psTrnOupm1IWH3BqiBe5cJ97V5uH+yBos
# DATA /674RBI1fUjaKRpaQh89UfkAnz0NeUbVyrfDGl+vs1FLMI2rl+rCRuM+pQAfl7eM5iB89rSC2iitu+Ovnj77nDX7LDU9iWrlws4i
# DATA IyTz8bs5+FHG45bdr4T4aYwnJ9smRA897Y+4EZzKT6XkH3QcqpPfJ2Rzf2MJHE9EgnkMffuM8mbhwDldkogQJImYWRKBUNnwge1X
# DATA 2s2o9g7YBAU+8PzHShYS2zupDTWfYuXlFB5G0Yo490Ib03AvrMohfDQ5teSwPSJn0SP6u7Y2OppgU5v0RmuC4MQ2Wy3gwVutsvUl
# DATA iuittnxSSgfDbKTCjA6OB6gXaQo+K2I0Ei+MysKBJMMYj9r9HBM6E0Qo8jhVYbfpG/tvBhCFXxRIoJKrt0fEVpPLSFUC1qs2NBmD
# DATA rxOwFf59xPDrTNxSSjOUH1f5KEmW9u7hqfXAIVkIExo8lOQPwXPpPHdtMjxS2X0Rkbg7rlqp4TExE2rVrUcKPL5qpaBGY5XlNUEN
# DATA iurUe6xcsWwfi5G48uiaeLqxoap0wJ6sgtfS+fhLNQ5+60zGGBFK9VoaUByz7iq7MqsYlTNEdJdVqype93pRARVQWVhAuSBNbcbI
# DATA jPZ29njx4jYsGMlprWh8v+LOnhD+auF7Xvji97KxODvY1L5g8ot8Sk0jcXDCIMjRUd5EpfrUscFOm9YxDk81q1FY0jrTVSdau6C8
# DATA OTdiLWumM3pKuxA+qxL+CnzYJqtaM6VN3eJM3FObJBjqwZ9eBwLKVk8YVcZsu6LEq3vWEHMvC+LMViTzj64AszwULwJ9J1i8waeU
# DATA dnbOZhVa7ovOEF4mVQX4+wKVMM12N0fhqP2BUr636eQpcmnMuQ2dT/ncz9dLl7cOury0OJMI0fVq9ptKiZySUkjSNeka+e3slbrQ
# DATA TGNKreK3aFozgqf47EtZ+gdL5wbtBX/VNEdiAEP5qilwv6CPLPBYE9Ws8Ua8PPbWZypIWexj9BCxDjFqj9LTlz3llPWZNqf56OXU
# DATA 1AZ2GTGjN9dur99qbWy+e7V1e33nvTtbbyvIJj/wOpZsXpBRhDga7JhotyzPkrKXA5wShicZppfLHVaapahSStA2pO8mfzALw9Ue
# DATA DsPDk8leacefoPeYQhqPL6LFTppFRDftlgYDz0v+Yk6vUpiOhjsPytzp11VJgjWfo8cW09MIt1ZQo58LJA5343fNX2/LqNbe75Gy
# DATA DpEl5sMEI+QxA38FpGDt1i0XK8wxaKo8iiQaMxKI/XpooM/IHd+HX9fHBaeM+2syQ0v/oxmRHHQBpxMa196MIpqehHNAdhAMjJJA
# DATA 4uimjbLDaG6C0DDfbKKrRSy35JzUwF1EZ+7kTJ7CjqAYECnFp6s/SKdvTlsCMtPLD1r4MuPIjJrBzJhany+mXGizC5xHERCY8Ikt
# DATA 4Hv4e3lQFmLrdXHOqbWKKD9U7MD0YcZEL+tOiYSHXJBoTBXiLEWAFLNjSlQxd9gXWURXarXS6+bQ2LglL1pyJeexSzCkmvRDPjG3
# DATA 4+wkYqYmtdyaXMgD3uul8jyDimkJrD1aiGc/dYhmH17s4vGUAfZZwRcteeHcyFMWtWiOp3fC1z/Y1iXmqJ1uXIQORBQFPo1RPihF
# DATA B9gmCcx2Ea6IVDffzqMn0pz2rRWcRtafVzy7laEz5jMT/eN+KlsxTEBpOkJydTlCwEQCbsU2kI2l7ZCMwH1+2tAqyawReA7B7BTd
# DATA 7Q8nYwdHhzyQGsb4imIoO+M2HL9HehnnKTlCzhDXKdSXYkKsfH5F22yawsrJr0Gl5tpBcx3Zqc3J6Z1vu/oix6xjWqheC88td8CB
# DATA UaeiVjdoMSrWEZR+zbDvI5bhjIlydanWWtDzFj+/EEnRquPGtN2jSpVmcQtWKq8oGVVJMXBzzxhroK+d3kMp3ZLS03oa0hD6IV/O
# DATA 6JbRr/tcWAUzhRAukyoS25oXnUFJKOn3WV/X9FNd1mrnBym1ptKGqJQckd6vxzNdoQAEA78ed8RD3l9bE61mbWztvfmE5cJrUVs5
# DATA pm4RPrlQrDTtZGq+l5O18Q+GmQ/nFhVRM/ZLqLhq+FKGti2FCdTiTTpdLF+kA8qyMmcfVBbuP3c3Zq6V09bMJdPEcw6dwcymienH
# DATA JotdrjkeVCfX0fyKlUttah8kc59Zg1kMm+S/yk8NMgH8XWNvsj7KD6VFK5dEi+hrq2WdMYktLgd16nxrLjppnRNhTnF1sMJ75gFp
# DATA xrDsL8ilkxKZh1F7uiM1cYSgH6VhReVadTab/sx0lYNkXYyh69Z7HQx35UpEEalym+LPUkgB3Mx6mvrG0tkZO4LJGTBLIjMf6bR3
# DATA Ta8B9bySOLn5rGLO83KgB5qV1w/EXsr5Q+UeZPtoBy8N/ZsDptNx0LQvj6JNz/bl8L5UFw29L83FQOiMo/blOJVgc3pMawqcgkVE
# DATA LbxCYy/sZuh20ckGKgw5qxvtD+x3kb0T3Wf2QzthYyWSJrF4v4QLP3vT/BnucreKdQTH28Swcc4VOqOaOfiV6y/GLSgfBys6Ylpy
# DATA pKab80PVKUhPCGAelysjSSunGUSoEKbemzcFn41rQN9NzeLE+cqnysGzLR0xyLtYljtoLJbQrjgPV1PGHMfYmrE89KUtJgaJywKW
# DATA e25mXKnOtf25SvmJZuSAntbhwOzz7Dcm2oFcnP9IsbIfo0vz0+kZVIJ0APo+nSXZp41gQ0vKs9hlG79JYh9E06Grr5BwNShjU8lw
# DATA S2EpJvA6xXML/e5L9qtyzMLRSLpDWBu0ntW6Qy0Fao0oEpwuED4Lc6RokgjHOEgjGpiFVNV7BTDlkqgUEzaFWZqKAsh8Zhyo5H22
# DATA Dt1HrRQHlU3DoOcarOCzYtUH+WtdwGbrJWJWtuOGpyBN2cTesG7o83DJxOulmGoJBZJya4HEaVUyW3pcWIB2W7SVWi0afquFm7TV
# DATA kglwoj7Zm8/O4RrCeSHqGqFxNaYx6eqM/9vzn8Lh/ZQjpwpcQ2fGEVFzQJmQt28i+89QJRZYGkGPbZ/m4+xk/WF3XFpyBlEy+Wcr
# DATA ydvZqfyFSQbkT52plnCe/nb7zu2bBOTm56z9VrJBqkxK2tbtH/QmHYWjSZnY8kbSJ9wWGn8yyn7IsFUcyUlB3ZNeL8EGat/w9NWS
# DATA Z/9u4r2f/5xBnwSER4edVVwcqJ9xvLxFlzkCzU1X+PxniFd4odX4q/9f/Q8O134Pr1o4PbXh6TfSBiKtXF1dpX/hf/6/i1dXVvTf
# DATA 9HxpaXFp9a+Sxb/EBEwwKAua/6v/Nf/38ssv4/kBoshOGCpcnMKzVbZH1k13EYh2lPWydo7QeYxKsFRbrr22XFtY2DnGuA+7ICX8
# DATA TcbHcD0QRKkEFRKwdPcIk9wcZ70hxS4eU2bw+xm+HUyOjheokJank50bm1VG5j7M2oh8R1w74iqYPqJxAZ8eAy8JvcswGgn9DTo1
# DATA 6Fs2IsiGDtyk+3iDInpjf6CdSA7su4FgwB9mBxNGk0E0RmRBGRl3AdHZZ91EAdlId2aN5xjuIrvT6V+I0DgxnQc/zP8Dzv+rV68s
# DATA +ed/eXHlv87/X+J/6STPhK9Ory8swEHIx8lZsjnq5iftG70uaXH4V3JOQXB0rEvp3wzpYf2AyqTl6/LtDx+M7WLIhTzI9tkSV9Yt
# DATA bN+4s0np9u5QaldCB//7rLTLqfJyOjkNlWPCjyHIGwgkCjypBPKoDHtBHJW8zxsS31BcADl8qGYPe3g46TPc0yib5Hg7lkaDB2VJ
# DATA DCh4rfAk+eu/xn9qkjfRwdewG6JIqRRKG3UnfgYCJkzQ2pg+7SMr9cEHifPidUqtfRM59XI5+D4/AFkgrwFdPULACqiE51Q9+eAD
# DATA hxWf65vLyZIalRQVxjB3ox0bnJXJ6ZTUhCzjaYm+TpqvR6ui32WY6fOFhTYisiR6xkE6vN9FEaTEu6tC6Y1UcmC1Bqjcfqn+g93F
# DATA 6mvt6uHe2bXzqv579by6qn+swItrr7X395wn6u+l5fNX6rVxlo9L2ArOP+YAsiYOc+8MDlVq4pdYM4zJgFIszI/V3H07WVkuIyY1
# DATA 7AxcNwEM3uiTvK7uKb5g4LsOHJpuG/MUXlcIrbBveC9N30l2eeWDjMIUunomPG219rC7gycuryGO4t1+90cTEPeSB3gPNuB403jP
# DATA k3NpvF5PtrJ8Am1T6s2kTRd2lUQxheNYUS5V2Bzt0VOV+w+zmeBwBoh/O8ruDw7kHj1MRt2j43Fe08umOwzb7CV9vtTTslphmnx/
# DATA KkWJlRAtSQ6O2/2jrHNdGfWJG9BZxByQDo7v4KFy2qoeLCfW3jQzCAtaMIWEz4/Th7SoYfWQ9yauWSVRp7ZhDi3+p9YfPChhpNnS
# DATA YnIpWbl6Bf577eoq3XPoEU1Ho5Hs1mo1PkAS5OmszQ6yUINeJzkatWE4LJaB5A8jHw4wGw9mxkbkzgmwTbAOhFWvET5rsLbIUqja
# DATA BpzSu427p32ggT4JzdxZZOTBurRPx6cqAX13JGxQbEHV33MRD2seeSUKZl/pKnjvnuGcn1doJc5k9qzJOz93llmINVxJNeQ4S2ey
# DATA ZHDnjXDZGkR4ESerh4Gua5sbllaw24bFfAetc4e9wWBEBJS3QmeNEogh6jylbV+ixdQfQncKKPwbyRmipLbRNtLAtALZeQIbCgoG
# DATA LamPw4bOy8l5xXKDRiJUgTPd7h0N4MAen8BI3tpG/yPaQ1OI7HcGow0mS1FyizDT/Q7pGm3KGzxUB+qg1+6e5NdtwHzoFj9F3GlY
# DATA BfZxMVWYps509/E4yAD2YABwFA4QtBCqql9K1pJO9/CQ8bjJWkO4y0By3ocdb8gqpg/LgYzhWVRbuJZcqifnjoVU+gZbl/8iRwy+
# DATA y3Ev4Au5AuQ90c2mfQ9YNyCdrz/nrWQ16pwXQ/+nnhyb9CvKj3U17NHoE2PPi8P4lHXyt+ByturRd7Sp7Tw8iTPud9qt3AFiH2ts
# DATA HqAcf50JLA0QaQUg3x4d3eeM6U3MN6Hmh+eFa0fwTjg3wIacuZsyMpMD5izRVDTBhCUl5nnfqHFV77Jm9I0as7tv1PJhD+W6WoqY
# DATA 6ckbb2AKutebyat4xkPLTac9HGPWcdyPJc0bE9pbezisk8qdh5jXFWMtH1WHR2m5xr3ZPCqXzqJmCxhEn+Eut2ljNvQ8wUVYu7m2
# DATA s/bm2vZ66+7WrQpI+A8byXJlRj07DCH/TrcHvHEDSE9rEYG/u51e5r1a4VdBfedIlfKD4+ykzSOH1ktF3SrX8gyxqTfbozZsKQbY
# DATA oG9haWF6U4rsPkCa5raEFBRT0sFuB24gAnxDTdvyTEnW2t6qisa4MII+B3JTHNSA4ekimen+PTM6yCIhK8LkLbHHlYYHolySZ9MI
# DATA sT1Pxmll++6b2ze2NjZ3Nu7cbu3ceXv9duvu3Y2bbvG1zU1xbKkEKTqmVLe1fhe6TJUaBWgNOYoSc1xwjrzcIqyr57cSTG99SlOq
# DATA DiAdM6CutYynsgiE+9nn+IgQPdHnRKOi/MTCQSKD2heUW9zgjASYKXGt8a+e/ZpscnG0UB/hqkZxd2ruHnbHN8hDJFmCa8kaqSBH
# DATA yliFEL9CDpd0nEos7fAJx6t9wEnxzswWqMR2Q0XJyefXF/4C+p+WOf1/VlXwdP3P0pWrq77+d2X51f/S//yl9L+bxEeZtVde4ZSX
# DATA CNWscG5JogjUJ46UlXVAAqPklWIFQkp5dVX9QkWQ+nuQL1DmAPR963X3ldkIfUlUkVGm/kLzn/5bJ5BRT8bZyRDlO65wMoIraZ/D
# DATA XlWt6BCEl/WCrpqjWAT2g10QyfubPPRZg3vYmQeOVqHPmt+337x158bbZZOPE1FnO5yMs4NYEJKEjTNyWnZHxu8njFpE7+f3Xmov
# DATA C6MSC9W2WxvbW+vfLdkI8A4kvMp7iwmdYhmOjDGxlG7cfnft1sZNuVUQN8XFRPOgkRkKTzWEbLGkYDhbpKmCCzyDp6XyeRSjfvHV
# DATA V8uzemR60noHb6s311ubWxvvru2sO4kU6GqSCTUJrK74Cay0g+mCE/jAK0//dfKn0RPZItHCTmIiy2WA3pKrAi1FT38QLsSMRVAZ
# DATA WHi71gJ3Wum02sbsdcWQz0r2194xhd01JVWPOaxUsoPICNRvHMTy4uo1Ct2+d4+ScdllMYh2MOqUDsqoD1vBR/ITuPSl5Vc5etT+
# DATA qjzPdHB0N3FTVFo8Q2y/LgrwlI6gREBx5aFjhJpMxvLyAcVIovTxAO3cSTKbpbNLl8Q5QTlcUQRQ6G91HpxcU53M9QskT4rPFlCe
# DATA tVtqrm6vvbu2cWvtTecYqwB3Dpq2W73Nb7azMSpwcrv9215UvF+bTitB5MGGD9XN4dDxmZCIUno8yEkhvz/qdgjKIe2jr23ZyRlB
# DATA bbBC1O8tPGWnbUx2gqca07b7M636F8u5lO6uVf+uXf17zIFg/mzVqntAv2Cjnqes2LvQpAvyQMHkm+2ZpOiw2ahTngCNWKohYmWL
# DATA kpOV+mG7wunJkAVCfn/zzha5sTMIh/Zftz2LrPb1n5hzh/phn2MOkCa8AOmjekV1wX0KVahb1ZAGdQzhTY0kN3u9oTKClSJ4Ak1m
# DATA sChuBZoDeIa/lW5O/VbIsur3jyYZ59HCH4ej9hExH7owXLm6VUJU59boJV7+QBsWX4TkuAN7qanGoiPxZbdNq/utnZ3Nbal5a/1/
# DATA u7uxtX4zdW4drbMdmW1dUVUDpd/cuvPmOpIxYLNYb6ESjoMwsTYZHw9GIpM2kvRNEKiBzBCUoC/+vbf27nprbXODbxoQLyhgIFpK
# DATA z4TA176H8LV6B7NiSnqxm36vCtLLg/aok3XwL3LzSuE81Rbh/y2l1+MlN0cDoNZ7iZ5VlJY8rSVudWLQsD0ee3ufVpQk9DX8+wZD
# DATA 3fUQbaCi84TmrEFFyAoW0Oi7Gv0Xy11DrSpI5Eo1JKo1Uq7nmdavHWZIOGbMkcCNA/mUgWLyA3HUT0n0hU2Juuh2r8Hd4B+shSPD
# DATA lmq4Nnhf2ZNk/3CMVPsAO8B6BVS7IpPXXESImkn//by5u4cvkAxzt0s8HHpLFhlV/f6gcwqTiZ9fbtJrMWVd7x6W8Onrq5coHxL+
# DATA p3zmTNr1SL9UxdCzc+5LbYgJbN+coMK2hvx5iZ6DMHyup5ncyZrkRcZZ0qU4vD0APpgrKtfGA9ZrETcHzJyZLvbt/OADpaml3y81
# DATA m+mALMtkqeNCNb2kXmn9wvosOvXWEBf0mXWrgBfnKpNEcnbQgzOoNh/tRxz7+UKJNnep3Hxdb2Zl7G7yshFlr7eH3Tobw+vaGF6+
# DATA DgMvSf/VU+W6iSMQ1XQ5MgCNFXRdNSsG8LDVIlO59S1UnzfXRqP2aa2b07+CSJGX31CGdfm3Jv/Ct9D5l9yPsJ5yrLt2k/AZlttd
# DATA 3HuDNeJz97ieXqZQ3ezu1sYNFZqiKhPtOhCccqmsVVawLr6+ytIlsQ+jBe+jse0fIZSl1k5hqa/YVZGTFXzGT6OaKbocKgmUIXhM
# DATA zM/DWcFYF2YaIBR/Gy+Yko95ui+YMl9t1Vy6jlSG/JdIZIAC+1lJ4mKMHCACjFw6QFc4FL+iHKyEJSqWoEIhQ9qwJQx6NO2y3Fz7
# DATA 7npr4x38b8hPkWitRP/aToaCfXt0elMFGpUYZAaTFau8mrQjaMhVFsEPBz0g0E5+DRXCx6/KAg2gVGIYdWg6LIwZq0Ap/UEauQ+a
# DATA NvvEOtLI/UulHDVqjGUvyUo4achehHEP0uOQLSxSebEswuK/z2XLnxbrzwWlbpNJNpZ6izaXyYe7RxBr2QGlE8eIz6qkISA36v79
# DATA st6Zu1jlngKexOL4X2KVPJygwNOeoU0GOakQnJGAQAMLOyrpgRhppTxf5yXXQbXKMK7V6hCkDxJ1MoF5teEYuRfFMSlFc0DPYUFp
# DATA g6VmEuTIRedC+ZJrV3HbqdzK0byt//Sdx4uOLO76tRs31re3W9+BE4vsLecIJTmdyQ7qCQ1yEWXq+X/be/fmtq4rT7T/5qc4luM5
# DATA AAWADz3swEE7FAXL7Egkh6TiuEEEBRIgiRgEEBxQEkNzKnamp9OVVFLTdf+4NVXdXX3vrfu34tixY8fOV6C+0ez12O99Dg4o2p3O
# DATA EIlF4Dz2c+21116P30pjPlyjYFlbtNeK9wU/7nZAx/4ETvRyTEj7+GaUHLXH5P0RUboiwYFOjRzMwP0MR3VK2AYniDmdqTUMKcYZ
# DATA EO1AKnaGF8J3aPHHVaNncWDdiweww+dzMvMQlKUbBSwHs84lBRk3R80wsbzxXe43wZhJ/JNgQcPJESRnSCnHzr/GZ/lShC/pFE/m
# DATA wFSgJMiNIQ/5r6ikvnKsLFAWbAUDJBKEzVmMUyUG4+z8XO4g1KGqk0S3YYWjwYHhbH5esuJQGBvnTQ1EspWi+XmavvPAYdkYOo1u
# DATA aBZMkC1nMTpMiaZLgo6h7+I3/DkvRR7ZlJhm9FbpnhvFNbPVfL9FCQynL0GxX0o9xCMIcX+8vv14E9QD6qzpa4Iga5cJFqeAEEsW
# DATA CiJG0oWUPSUNCy9fNcnCD6ii1FywNZD0TD0FrQ5qCuXyR/BkvYEDvrCl5YEGmXomtSkZNcqbDQjzkjXrzYquWw14pebwn5zDvbqx
# DATA /vbDtdWdwDCbo4uRbGdib5uAoqMvaIVytlP1VfmOMe7tyaQN3AtgSXzKQMz9WCa/tLNlG+MgC+EhsHsmb/rtPM8KVDMaBg60BSgZ
# DATA D3ri3aTQmNd1wiAXi95qVl3AcDB+2nIYQcgj4g9NK+ceMvwC3ilJH0CODKzO2dxLESelT2PKNHiLmAtIp4r2qsre3dtsOcD3GjFF
# DATA OkBiPceiQNkkyPsQlWb8AvGEZoqsSG2COkvyBVzbTa84zt/7rfn/c9TnlYcBZdt/l5dvv37bsf8u3772///W7L/bp4N9cfYegLEQ
# DATA glPI08b2PB6Oe4c9TK3cNnMckQueTsSA8hUKfJhZ6tnEsO7yFc6RK42xB/uDSV/+AFhN8Yb8qaKBr9SGDAf+y1iLf1B/DxSUfuz7
# DATA 3Mr29tqD9Uf19R2MfEBBBBIVjeMfF96qkrtHI9qdNG8W3/Jexxvztcr8d2LgY5VHYNHb77eTJLqPy5G2Gr3rqBQVYlyIIQ6G42Nw
# DATA RmKOlWrr483XPIYTa2QrH70d/W10Z2mZ/CrZKQsSRu8mu7uvvfXq7rPFxfLus6WD3WevHzRjZmGeFc9sekwdbbFqnbdHx4zAPNqw
# DATA R9AV3xhhxEWnKuVz2hIYPIfMBQjxEt2+fStonpi9g/Am9VAVUiE9VCHudQbtWO0nxUofEgezado6nVsB8fy1AMVZUcGaOAw8IqAP
# DATA f9vO23pQCQBNYF1g9b2D1ty4EssBw/6JS/BXdKxDee3AJRJyVGJubv0NDX5OXjpQUff7BSczuVgxi8+kN+zND+CbWDcxQH+NJ0U+
# DATA SoxVCwxHTK90RG/xa2iw3U/UxF/R6nd36VzeKb6Vq75LUD1nl5W2qka1vNSUZEypBuVAouUKqV/ek/PSl64qMC23F2laKrE8XMFv
# DATA OgLqrHVW/xe44yvlvxedrbT+W7l5U1xacK8V52nYIaHg7D1lAQ6phIwihsONdKkZUdCIJbeZCXixcpObBRLs8tlS484AI4Aredos
# DATA Tkcrb8ORfeedOLD8rsINiNcowO+sDydvA/6Ps1TBu4ZHohpyYLXAa7Av36h/UWF2B6PF5dvRPP0x7g4AcgxmY8lPqa2fmt13aHk5
# DATA eDDLN7+Y+7M9abs+Q0YXbkZLRXOxweNFu5uXoy2eTyhPLIbvOxIRLI4+6A/JM8VeDtJXpaICnoGxvh9P8VZ7d0sS5epWfWVnGsWW
# DATA 5Jkjjb7aN1PoK+CWlkpsipRebhY9NTbKkhBDs/8+11nia9C3Vv1HorvG7/V7nkr0HrzbGxyubThLNKV9jzfvr+zUW/ceb79naTrl
# DATA K6e9br/DfI9n25xb6ZWEUB3gkpQUkBgzHZMUaRKWi07BhxmZCFCfdCWYakA/lJKdMH3Y1zd2Wo9W1lceKNWR0hdmpJ832bW67vNs
# DATA fcti3LoG65kwhOEsFAPyF2avD8Gf0mwgopTxjA2cNmeyR1PBBAUzRpCUOpai79WQdeDNIvxaupsmnjhlsYAOm3dAcKENGh2VlkpL
# DATA y28oRyXb8wqrDVVoVMb9TWs638bGv3FJeiEdfC0609MqM09WSRDwbxhiAcI/ns9puEEs61ypd6iJlCMUG2uKv8g2zeLpGXcTUOJI
# DATA BmNRAJPGQsVNwTOpmJaUx4NeCHgnewxXNx5tbmw7atsAZ/FPd6zHpcgZqZ4vBtV9M1avxSGYzgYMFujrcBuzh0jfpN9zrilBEWcw
# DATA Y0nQ8oI9QhJ3bZa449BzIYOik3CVbbwtSZNW9hJ5g2yljWaoKstrlssJYoO5NTXUD7tcGBRCAUH3O34mXFaAngv4boMA6JuOuhfv
# DATA SXU3HiPwim/loTmVVTTlipAXLEEInwVJ6Nby5fiBFIA0IChzTx5MpiJpKRRtwNM+LTal1sCV20scwDFXWEauieOPummtpMHASDTu
# DATA oueMo9QtWhsYF5Jei4SW4wcb4jwHXiV8SqwJbrZUbCw1LedziR3XqMLhDzwVb4jnbsQ3DDr66ckQRQN6cNHMWNSRl7EjBXyyJEVW
# DATA 0q73+upVeF4ItFXVBHaVhmjFRVavxCZbgXvfi/BYWcCS5DESfpgp7ONX42JuxmIfDs2Ro2YuVUW9zYDCQj4GyigcVLEPoi7tVal8
# DATA wohGvFdbKuLgG2NtOmkxWckkNIVpZKg9XbAFmhxpzfhbV9OeX59GpSG0xDScapJQqaW1P6v0qPJWsN8+OrDIbM1W7byV6fIqZI/0
# DATA kKGzGTadKYU8ZjrVhwywGfzc8CuxTbMhjFLQvqICGuoMY4zKcaBnGuKNpvZUMpNDWfu7fMtVos7NuK0zKcrKSJuIeg2WnA+7qA9k
# DATA HXeFs4IU58J0wUnPLfIwaqPiJDiCyj0iFYyAOLEXg64W8845dSJ5VKgI4geSo0oYR+ILe/FxL0nQ38daTGcxdlaIcNxpcVCh0EVx
# DATA iVt21H0mK5Dpc+n5XudcrkNtd+CwFcL0qGEIACNpwUmIzxp4cNKnBX1G9Q/N1lklZXVzWIE6kun8O4RsVpuBUZj8kzrhr31jAKkG
# DATA T+diCnNYiGGuTroTvojHJDkF6CRFSLVbcg7OQ9oWerfhP92E4qhBDT2PzfwS4zsr6w/qIcauV5SsnNpM2eGcaz71WeLu8bADuHId
# DATA Lf9fmp1msVInpSWLs3NpjjEZzPGSUq2JCM1vBwlpqqQ7E5N2ReEsXhzix/LsmCJSpzc9fadM70tlNBwVRPVuqJAnNQe9/fzycKOQ
# DATA ckjq8yojouuARIV477FPAR4YOyfHo0S5vHUHCTgTtZP9Xo8U3xClByAltWWZkz6H2yJXgMwcxn8vjj0HhdBGimvgFfskQdKLEvQM
# DATA UZntf1BZyjSmUh830CzsZA+DcrA0b+5p1TuPA5mJIakpwx+/PZdFSYqPXKpD3G74o8JwwCWXp0b88RoVmjVw44Ii1I78Cp2Y/Uol
# DATA b1NnZ+s998Qvn86zsahMclKhSBeSBdYPijNkKLVMGToGZnJ0jr9dKMJubjWEyrE1d3Tt5VS6XC5lAQEVcW1x+DrAjlDmk4Q0QimO
# DATA NTqf23F70DsAKYQzvWkPw4bVvGDyNpmYCy/CwnyGU8+p4TCVqKkHCe5bjh+vTgjnSGJGQUVTZMpVybknsGNrS2qb6w5OjhHstCCJ
# DATA Rg9d08lEN0EXaEPx4WvXdQUFvekWwxUFRFaDfEImQJxZoCOj3+EFOossYlSaMp4pdYQpqxCmCQb05tI9jcJcdul6MKe/yVMlsw/a
# DATA ektpxGgn3Tp+hThAbw4ldYzBDT0RcjOXOetUESqTwbmqabKCM/LZGz3ack8GpOqfm31jD41t7snRxlWDqapjwLx1XvjrQAK3/P+O
# DATA e4eM73elLoDZ/n+3lm69fsfFf1lavnPt//dtfF59ZeEkGS/s9QYLEDQxOp0cDQe3IEpsYzQpCzbBOY0hdLQ90HCZHi6pBR0JWJyO
# DATA VyC707XHh+hvN6e8Aken5I0HmgxYudITT/6mQN6fwWnwpd0APfgYyFQgkWTAy2+6X6DpRTh36QRuQSiaTpeGVOxoOsafOF2/vSfY
# DATA no+EsMoAyFqV9hCftGK+TKstFaSsxhUKWJKnQpmepQJe2WIiW+JVAlqQgGVwN3cxxqv6LDzlVRkqoV/1bMmmDprj+40u1iDo3wIj
# DATA OWqPEY9kWeGR4BUTkkRcgD1Rp+2TR1rZZfuEm24PUOgNZuYbK+kNd8e17U7Ho+C6i+mVS4NTzkmmEylZnRhOg+0WJXvolU2YDUDi
# DATA Fw2mNGHT9YxRkXaffUOZVjPUatykmkoNx52t8d9SKOZOGedrrI7DYKrHYmXWYBWaJ5iixMmR4TTtfk+ISYleaG7QWcIRlRh4eWmw
# DATA FLqsYmllOMVLLWephcXEQqirlv6jlGRIRjvos858QfaGEUOo89LYCbFQzhP317cBZMV4xMfDycJiKU3v2TvsFMvZNzWU7Az8gd5q
# DATA qtO/VC1TIj9yWrecoq1TzVW4IKeCnpw5oCfn3y7oSQ5HQrpW0E0v2c7KTFQl7SoNJsHbt285Ha5pv2scqjcWi+nWE5WpKIVb0PxR
# DATA lsTJkDJ1F/Bfg6RAYfZEjAAwanu1ljiMOxs3pxS8j7VQyzncoWYTkr1EQgGfSJSKdcqgiRRLtTYOccRFLTqz6hONw+g0Wtcc7CbD
# DATA bDn4QNT49tbG+k6rvn5fJ+NDM+4TbKd4rXjutmjAVXptUjYyEOlaRpQg2h8uzwbnnKDDpMvjfQmOCmjzQjLDoPyC1U6q5tXoPrIM
# DATA iYmWsO9Xe388TJIIMxSoYG8VwjYZIuD5PvpWYuZPLuwnAMMPt+QrHGtLGATiOgXB7HVB8CVfzg7ho7eP93qHJ8OThONyOYo2YU9m
# DATA eEtqKM3BgAB5vIHPG9dqTI8U8B4+HDMkf8GIxS8Y5cw8Z2kfbB9SU4OcGNyNleOM5aZKNhPdqMC8hawsKvBYL3hJy2p0MxbWQRiV
# DATA wHa9Vr1gHur2hLlPOCbUU3/rVSamSyFfqUqAdQFo1pN07K4g61YL0+oje5ZKOPXE45SJwSprZJMmvP8WpAGw/O7FajnpT7QSMOkS
# DATA sKJopjZSa/Q6MqNxLWYCPcAFzSHYrGGGQUvq/D6Caauihk8HaPDDIitjfqhKLjWLTcrzeLQ/rvSGC/3hBPyoF3S4sAcHYzm5GINA
# DATA pAx1TZnZcVcIID0+R9mNWqBGlZeU50/V7gtq0tTrSkTwG2mFPPu3z6dTHxSef/9EtzH9w9Uz6ymeSveT7jE4qIXOsE4EecEDH5B4
# DATA BPLcqC6owHkKJIc6fOOwvAMTCTXw8AIBu26GoDrtdHBTdFYZEL9Uq0JplscDe2PQUxjNXOsL/tNpY8VV2aOM5heVFzhBhUCwsRC7
# DATA Ic8lSiM1A3dD/HTXpLhUaMwbLzXJEFaj2PH99giyiLWGJ5PRibw4Idyp2tIbi4ppcj+pW6AI1QNkpBblGH8Sf60zBVRt2NqAhmUO
# DATA pige4SmSMTLh6wnKvwyEkkyG9BPhUCQYCkK8nIPdhaFTDG9TSjyDvl/YasrOiPFOBhBPt50QcH/BTngUQ363k/2jyDgxQELIFz+/
# DATA +BhwkqKLr1989OJDzCIJSSc/fvELyAkZXXwsM0rGDtQ8uNC/PxCsIjrot7HHjOD0IWbyZamDX5bQTwjM9AlW+4eLzwG+iWpxElH6
# DATA dUGmEHC/GQLsyaAHGYtFhQY8VHTxmXj/z5je8p8AxNwvY7U9YIhRADGSMg43tNPuHqN5LOYLCGdl4k99GiqTeUSbXZ0MVQ++/wWm
# DATA Pv45Jt78CNCuxMiE832KG4GBLjozq6gR7bJAjJShkOifDBlEAYIs6ZY6DvcGkojkJSA0huMywbfkAHye1tTfRCbpXDyP3Ryh8kDh
# DATA Z5ktHMQX/4syQIvh+OTiuaytcKaW3HmRyeUzRPiChv0SM0U/B2D8ErXqk+jMW77nVbgI/T+vRGYaaga0F1T9K1EgvAzIYJDw9MVH
# DATA tjOuXlyCWWguhU4iwHAKhNGDKhbTNcuLBfEhZRxnrVBQCBh6fQ0elqefaw/2j+wTI482zG4Bhvc5Zo2FzNq/n46OlkLolgqt4frL
# DATA jKwmybhnmzuSHgyD1nAs7ACSYtMcBfWo1KHJ0Ea4UShapjpPvWZ3//+20t7+UXGglxoIpg4FaVWKZHcYzYrWfZlVOEG9p7MrOqzE
# DATA KEQTDSnQtR5WbHeQpRuHA4Ge5HAQxOUYXVkbcfmA34R7xWZTYoWw9YLilFpkDWRoLFQW8iUy8LbIC1FlweZcp6H9WVTW73ZHNULm
# DATA hq8axcpcJNrwEMqyAJF0+tdcKlC1bj0vJJK1OEzJLPyRtODpeCU/RAtWmLdYUXriZ9WM6SfVpaol8bk0nhk8halTaj5zKc6lBdnY
# DATA 0hIRDEOgxfNEklL4KJcHwzKqBkaYrkBdA4gw5EOYz5UuH4BrIu5Z7CECMwxil2uscMS4Occ3z3LNdkJv8KyTumb/WazU3/HipE3S
# DATA Xq2BhCZ5BJY5ExMfuagm82KFch3Abmqj4U+DmLe8YsFiV+kIiocv7NVWdFXmAQA1/tq0Hm1wpvmmPFJZd9HVL9476fVB+NHufvrt
# DATA GeHAbA2eCwg2HaJNV0xaalmnU3DfUtpDyb1hRR3rpAq7DNnGRPmBU+D5nOW+hRNp8Kii77mF8Jagm5ZmU8w8KC2nlZPJPk75AVwp
# DATA xK+999rxa52d19557dFr239Pvm1Br69G9Q1WNM3gmoWID5H0CAOHLIpCxbVG48guFTR6JGAYQazBMSlFFrR+VS5CiEo2gzmrkSK1
# DATA 8znfIwQbV1ItKM5lOZJRu4n0pTNZvjelucJ+l34xv5NaG2uk1FVjtOw6jOR55uJ72k5aY4LnFAVqFZjE9TRyJaiDeQtDFRwmS6e4
# DATA crlNB7Ry+acnPUyfq8ZbMks3qMksVzM+3YAAY7cQM/XJ0SzJYM6mRsXur4UwmgpbygEZbJ0YPCEQMe1TbiSR0O1XbuydkpHywMCF
# DATA lUKut0rZ3G/iW7LWoFV1nJfNxpiQsz5WptkcBy0zxS8yhWBsNypdbJr1JIAPGzKBOA6rslRXERNk4I1giU0zlqAjhnvUb+8LJgaA
# DATA SfF3vuN4++Xqe0rTzPxXJjhyYMxJl6qwkXleDQVNNV3VowUNstPQzFenurUaY+XwFVVIAMPEW2pTJHlPlZUipweUeFoM10lCm1Pl
# DATA Nslf5NB44wA96E1a3GjJwY2ppSHyJfdiaGZN+EBn3NCwIZ56EhRTS7ZQjs0oeoc8VdCr0fZkOBohStqhRKJN6FIlWokk88JEWr1E
# DATA tJmzy6JlSZzFIwStle5UYgSfoQn4/r2KN7fUaKVxQ7m305WcXPyQMlQAhnheUEa5QwHEJlNFPWuDXkePGzjA+ZuAudyN132/0xbq
# DATA aiDop3B3sRgO2A7sSqprl9yXrCqudCtytzwasTM//Oqo2+5j9Hb2LvUOPmZegUdOkrA7c74djwyJ3ABQ1xLfiunKqWtPSCs/zXyD
# DATA Dttk8gG8uPRtw9swtICNZSBXne7Uy4enf1GaVTgGsW4VwfVByfEVKPdI+/U1n7E+Q9VernySU1QmcdhWuSeW7vuhaZJzXxNrcyBH
# DATA HQPyMudPzjyp2Dvi3EbKcsGHOmmT5gzSv089TurcBC9+CbrGyNSMXnzx4hfRxe/hzImXOBdBcARQAVJYzoO2HlBdfYRa4y8vvgZt
# DATA JSiO/wQq469RXf4Jd+C3M81MimYiB/sO78GtfvsUMniQcubqdSrMOebn5dlCb9Fvc+BKqEvntlDjiw6m1gu/W345KXECsgiGolXb
# DATA Lm2y+bdUjcprB+04x43/wB2LvP1JUQhHy4KC3BonmDlIOitXVsaHJ8DONvFOQRo5Rd9rrZbYNlqtovEmmBhbbX6lECstP8H8gzqk
# DATA BmSS7A85EUAixBVpMUN9pZQjSOvZ7XdIy0lhWyQ+sVkWfpHVj2xsrPkirBs0x0k7O7LYWAU4leGIAj9lThi0PKPYhPY5TMByMu6b
# DATA Gr9g98qoOMBWZgxCuYxhMxD9dzrq1lTCMDQo1uQ7+AfeSvSpEn5VDOOk4KRq7NJkZnoHh6VkukdYHAAfIqcvsZs70h3eNKzftt8E
# DATA UrQ8RoXbyHNqyOE09S4fwldpuixZCq/jmKkASTYWLIL/rXH7e+iay8W73iPexuka6Gij/AoNVILtz8Rng8pq6pDmNurBVE01SEbU
# DATA +obuVjNrajn5osnTrN1Gqv3Nh6loOtDhdz7J4XfLAIBX1FkCfylTgFLya+ppiVUC5n0xaS20e7RaSAGtFjCVVisOuJ4Su0n1klSZ
# DATA OX7QPZ2elwPMCF0H/XUMbkbxxb/hVv4p7d45DUKWFRLsym9GAZMpq5xLZBjlHEWYVht29K9f/BYqgcLIoAqb/B+hdKi/EglKfM6t
# DATA gcRIWPXH+O6HaMlDGU7IBCjSlSLx2oeUaAl05f9o5AzHln0OtIu2LKwTEGjhtFmD8AxyGjBI8ZRSIhWW/joCuK4y/gsPqlcO/54d
# DATA /7W0eGfpjpv/e3l5+fXr+K//2PivLQ3zjok6umNC4CDtvhf/lbwpNifBLPd6E0jFJZ0cWNpL8sWA+ajxMntii/0Twkjxl48Iw+yL
# DATA f/HxYTOZkbGN4bhOjcWvdVsqsVvJcN4zpaaS5QXP8nIPACt6k1My4FYtyGc7xr0Q7y7GlZ8MwYEeoqfhIPO+9Gknj3ZTrRgbDkXS
# DATA 7losamQjK06+UV2+3VS40vvDMSCoahggDELXHq2U1s2AQ1D4qp61KYml+EkvZQKQmhlhGNdgq/5gbXtn673YxncykZ2o3MP+cK8Q
# DATA z0tsV8szWXqEBCqepXLDY8AS1OzgcVkfJJtErU5ggvOkzX0A9a9ubN33EzJDSZlQtGrOfEdMcpcPTJ0BjTun+gGXtCuNdLJX1wMD
# DATA GhRljYgQH3PXpJlNUobJiqaD7no9DWYUJ1fgp+0n3XLQHkpwHfAgAO3zEgs28LFgT5AnqIl2blj+7QHhdcFR5jxPH7XA/lIdzT4K
# DATA cG6IQe+nCCFlYL0iBUMgABRmSPr4qJm3yCZcslNYKJb0ShjG0qTpnY0NgK98D4l623aLojJk3C4fR20MMtxC250y+phrF+vhQUQ+
# DATA pKT3P0bbAHNvGYYiDnzdZ+19SbEyaR2xYQcQPGshKKJvOc5lyI7M6yHexmGG50bd6avEBgs1ng5Qh65+KoR1WnOsw5TkDay0h7Vk
# DATA FG+tKK9a06WgZCy4uHju8S98ORidYSj9e53EsF5YRoUUC4aMfyjaAQoDQckJpd64K8OZA3ns2+UDCBo+W1ou3b19HocdE6GkvCx8
# DATA dWN9Z2Vtvb4FmJ319Z0NeyNRhDyLEWUeGkAu/GJ4SE+nD/hiPIZPCdtNT8BCCsfDYNDecCHzwZB+XMWKTKlilpCScz8qFuUNZFYW
# DATA 1zLiLVKsHHp3nCFYJhAWA176NKCGCkXGERiEqvVRxlTkivEJwgMZRVYgt50gBj8uqaGKa5oxnI7hIKAQkXqQYg6gZ3PcuUX+fkSu
# DATA ZSpgPA6hyQX7yE6MKR7PcyE4G/QwYS8A+MNifnIeBBbUizag8g9bfsyUKU5scgDH2s+hko3Gw6nxxGajstAEeynRSBtkcJjHerir
# DATA KdGKQSdrGqmUfnipRFMNmN7WpiAdMM8OAJkkWV1PFa9RxnWAy5y6h0lF5kKNB6YS2IcgxLwsLHm3J4ViFlZi3pQphVDOFDPWlEaG
# DATA fO/hsvf80uLiYrGYDZ+YPUAb74otJJwrOeT9myM3cTEnyDsxu4YtBzYtV0MO0xUCATqEnbtSBhUxNzVZci71bEiGmZt7WH+wskqy
# DATA JaU53/6G97+8W6DEUGB7BwbqophqASlwV1Kyy+nMrjl2K38kJEDwyWiEh+UpjUhrKS2F1BbagLVTWzpruGlRYVEcdg1lTWvcFWIf
# DATA nBWka0RVuiNKp4lsD7yiL91rvADlHzYFoiA98N/xHVM2Xoz2AnMy7plZdWnXDgMOISNTXY4IZ6XAapnGPMKMlhIFhzdreBkzDMPw
# DATA 1ElLi5YDgcdFZcopSGswHR3kpFIV26FORT9RTuABtaXlUUW529XLHlC+4cPJZQ4mV30ocUPhD7S/jiXMGwuFfNZMn561joFhlQb8
# DATA FBgiUVQOjAGbnPWvV5xWhOF5tCzgO+hMa55aA1Rzr2Picem7xXyR6kEen8/37BIR6SYHdRSTuFnY6zNFxocxdhZlnqZMO3F4p40Z
# DATA Thr5TxmWn3fDz0cz4+nDP3nAmBo/HX5GeQXoNBEG3L7MUcLwDldaxnFh6uHCOXfmOFq85LHiUkeKvMeJnEeJqztGZB4OruCMMfv5
# DATA IsXvT5PHXM6TSP5TSAAlxESS0EcOzH/h6qa1I5e4KVhpmuAOvm/dTrKqxDFUZU6RK8+vFsKipIZXNlmjWpB81nVFMhVr64fUkuCq
# DATA m29Ka1ozlUvuc3BGWD6R/lCYfzRLvEBqerT2YGtlZ21jvbW98XhrtR5bgbbSO4nDj0YEcaOZuphb/TxdcufL5PYjSLNBsFCW0RJ3
# DATA Nyhc69H5SdssyBc9Sn+lloNrpwwALieV/u3R2vajlZ3Vd3wLIujWuX7Bl5G4aYORLlc0O4QIm3/23QslY+qhjpoHyQI1yHMiutqx
# DATA 9UXWjTrQljbNWFhHfkY3eslMjZ4iCC2jFISzlEdopVPtfZuepsw6KS8TncPA7UvVk3EcC1R2mVNXAyRuIyNyfat+P07HLc1zaHKR
# DATA cPKM2nZ964drahW+igJFEon9H81eZUKGkpYv2s0TiIMTQxDtjYdPE1Rej04mSWXOk2wagcil+dDCaXrpJEMa1umZqS9hwncFgpS9
# DATA SmphxAWZM48BmltCJgcioCXhI62mgXgYB03dk5zItjrjXoPXE7aUBSv5myBbzAXAuQLmfEklDVfEGOSakzPWda0H0Dz60TS3B24r
# DATA pnXOosiVR/fWHjzeeLxNU7KzsvWgvhPPliPQ6LtOFLgoA+E93uXk2kLBgYqIMUSvGgjRU54A2orEl/Dsd658ZE5AEBaiANc3ODne
# DATA U+oMtFgjH4kYGI0x2KD2NxWsiEQEH3XHgKOQIKYQIo7hosQoNtAYKbM1eBxhtm0lkmMLuO7cWon/JMoIyxJ4FdoIY1l5dkWjMmby
# DATA uQLCYIRMULaKkFUloPZkf2Q8BbO2B/kyB4catndTTJ84f+PagsmFFvFD0Cj+mjB0sGWYE5WV9APg/aUbnQFOCTWaEKCcXaQpAT97
# DATA BwddVM+sberSjyHgEsA6oza2sxKt4w4hxDmg4/bAcFeEHKFdgCsMMglHhnTWt9a+eMt7KiqeoYFIr2Ca+kAKpNbpgrkI75GO0GHc
# DATA RA/PmnrSFx30Y2YLjVdTeRgXcKZ8HlknoBwencWnS/VCnTDpnR94lnbMnwpIpXQA07Ue51cjQL8a7Qg+qSYEFhg5+Ui+KqcP9qsn
# DATA XWS94+SoNwLE2gHBHcmDVofxJz3LUmi3MEc1uGfoB0I7R06sL994EMjwDnEUbYjnbU2GSC0GKeQ0E+hFcQmk0bkUHE9l+2FjT8W1
# DATA /qjk7+GU9GkJ7Wvkp2VcGY4dW6Vqyysz2pfcohw5WyOCp4OMpngWFotZvC4oiDLDlNRdhOzCl/CuI8oLQO5PA8bnizbMjp/ZzMwq
# DATA QRRMl83oULpUoD+UHZVaZeZKtmOS8vgTA2QP8mnIG0XevqZv4kuIe7oXUsyTjnCG6665R0lJxJ/LrDB79xznor8w0CTVkrFsc1pB
# DATA XsrUxpVeIsqfQGbYAk5HKdOp07UMSQ9zf3P1Dz3eId1LUyqlWbjuLSE/zJz8ag3XV+PQldIGeiVUsRbDpHNECU2yAV/eaVu+9BI1
# DATA nM0844aGYrCI1UaJ4XKC2DOGhOu9hKo1w8kzHVkBU+vqB/kyeIjIzMd273nPCbZo+s4z1Z8klxeJ7mVJNSg+GbSftHv99h6BrMRp
# DATA +ugrOU6mq6mpXZg8kRoYc3C2uLQ3HPZN/3R1JMkoj6KXq9TPRlUc8JqO/zqWqpupb2UVq/1/Usn+PACSqk7R7c4pQ8IokOVliWkC
# DATA YA2ccxe3iOOh4HfDQW8fs3Lz8wTZdQSAlt5D31NFhEC0wstl5qVi+/nbp0PHs3+riwZefd9fMEUtbYz100BINnKF937GyoTSHLSS
# DATA IDR+Spescvx22Os+oxk2ckcWO9ZYoBIKI1O9unL/PeUjxLuqpcBW4eRaZ60jzLVwhzgHJrx217gkuVl/KI7T+fXVG5t1sobYaut8
# DATA enaN9mC1WLY2pUUUsJwlmQDqgy2cOBJJ064Qg/CpPokMgZViAWKzR/FmaXFRIU7sD/vDcaBY005skFxWW1UrGKxCoVsE2ignTOp8
# DATA ir6o5Y/mKzWecVPQklxJUpUKujB3aUPVNxEnFtL0gQZPzq4CN0Wj7QRCUQBdsTcRz7E6EKCowITYHYHGBzOXSmXfNPngLxYD1oZ+
# DATA 1RimIVRX06gSOHLJh6faWdjMAdqC7bX1BxK+FTX3St9nkiKruzYwjhEsV512H4xELH6CaRARJXGeOKwlqURSqzs5ak8MvQJMPZeI
# DATA MaNABaSSOARVGOoZJk+HZUkQOqOjtLW0ZTIcJIkK41p2OqcI1ZyqK4Cz0qp8jEQV0aoWQZzVAART3IulvEozYHWJQtnUodwOLjRE
# DATA ANpuuirDfYL8/MyzbHONtqsMujfJVgbCCa17WhVAy8YRm8wjtVhPtNBq7iFUHA2js90BrWbMzstj4p0nq7cWlxZ3B+dm1vHjoTiU
# DATA UnIl6myDu9WkpjwR5H9sjR0uSFDcc4Ii01e2hNn62JWXCgDkFt4RQccapyYg4ucZhAbfIFBAHjC7VCR3LnehO9lfwOcWNIGQig7I
# DATA gbpYNFPEKKrR38F1hbplT6GGP8ZgYsG7ajINMFQu50WzW1WinPIrITJNCbzSpXDOD2jkG7BjtHVKOckYZH3kt0xk1oUSkhalOz8v
# DATA Olmy+E3rMIO5kdrH0hvKZFyB7N0pHOydle3W/fpmff1+fX1H8jOpzckBGZ2WoZ5y0xtRg+Uw2nE4S/0MWMXqrDoDDLELN9zUUao4
# DATA XXqqqob2t87bKOQIO2n3GR2LtnPAhhTceyjOnOIA9yZ7LMldMhIjZPqrv2pn8IhYgoiOIVMZKVcSOAYIRt4eRMYg4j6slcaKT0Cr
# DATA m3gCPFBOUw0jD5E5DzDqUEwztRgp0EAp8WAYz46wrGF9sl/L//x0OObUN21AZhtyjfbd1JDcfGrAS8T2ksN/u9+iBrgRuUazimTB
# DATA Ub+Vh6KTR0mVqALtU0J8dXhvVnH6vHoGVFE1Y3N5nemgXHjivBhaP+fsDwaooR0L1vo/HuI2lURyQ95qdoy5BB2ok4KBXhQG9XJw
# DATA cVNWRwYpS9xcTBoaqwze3RY7arnIfWoeVKwGeX512pOuR4TB5oT8yUy+qwEPuVTPGOdNelCL7Q8/n4/nva1wxnIofRUeHzBk3C+Q
# DATA d+4cFG+mWwtQfzGX4XGr/mhDnN1Rq7C6sf722tajugO+YS/uquM6Tuvd3qPtNxwl6EFYDgp5h2O2Sg8po2ktZSW/Stsmp7nMhKBw
# DATA W6ReRvFbGsLlVc6dedhNaSMZ13NWZTROs4ZiOgCo8bxkOcXMxCrO8Hn+zClLIxgrq7LGWkILgEY656lYyMXjtrpQTI2r5RIDpOS3
# DATA HbLXgiyBhG1SuHEbDEK+kNsMjjroPbKI2d/I9VbFXqdpWKnGHlkyuJIJXEFgKQpBE7Xcch+Q+mJW7wdwVSFohxhomJtPw1sNrmWT
# DATA hcwyFFPWtytfzFCLNY5OOS5AcIpoEqjCeOpkQAdtL3aDDjM2egEHEnkGr2AkVWYvuaecbwKtDo6NOt3nKhyJMVWxNTs0bmZIhgmb
# DATA mw2ZCyPpwuSaoQSa6pVFBHSJnZxOp3LrNzhl1Uv7pRhjVb5tQyOlgXFoiTinNG57TblyuSLRl0QAM33+fVG9aNfDiiYTT156vcti
# DATA jDiAEMKOgryynjGVFlpeN11DKVuUGXWcNpcl5tRaobzZThJ2HJUEwWCBeODZF79hpMVv1OcgnuC+NA4kYhp0Nm2lTs7wT/Ziaj2P
# DATA nFx+GcVZJ9Z1zZbZttjmagV35FsVMv47Ml2ZRbMh+jt2Q0HIcWzwRNOJtcXwHWsc4BpFhEH8VdL7WTf62+junTu37s7ijV5f/6Eh
# DATA C2mnVPDk6IEiul8Yxz8OhIHXCkZoQLl5c7eS/bv4HcpokqWvg1iSyiMPMUk5bNYsh01zmhwHTXvzooxpRNcyH9jq4+2d1vbje9ur
# DATA W2ubGCK0VX+8Xee+gTqEihaMY3egLHovFw5Ddk8nBMaMZ+e4JEtmtx8vaqlYXvLTO/+nNdPkUC3SNIZz0QXtKlk2doaY0ECa5gEm
# DATA c6Ct1YmWCsNE7waMF2UMFx1IdKgde/u6Pn8U/PpyUdT5TpkpAXIpY+MjcnBjGrIhzQY3oOlAUNorwQqDyomkMaUn4oy8Xl/lhfxf
# DATA H69tuafltDZ4zgcwNZ08YB22vn/mrIX0WjBnYabApyW/+TNx1KqqNuPBK5BIyz4xpqCHBHO4nJ9n5FRLnVRI5pxj4XjOY3KwhMDR
# DATA HU9azGtbzFgTPzKZ2EXpJZINutac9IH3zAMuszn3X/a3hAYTUNPIxaM8BFxnMjkej2kgfkilIdEHsOH9pNWB93ix3N94d10s/Pv1
# DATA 1r2HG6s/qN8XoyV2OhDWsVTwnwfTMf6Yc+k8lNtT30/L7plCMT5d6LR6cnN33ws8mpnCj7ZB/TBvBMX0DHEzeQKiNGauZhqgYsnt
# DATA imqmkWKON9jL5AxMKz2UOZJOttwptJ/mSzSVx573F2TDy17dORbxN2HVuryVamZ7WJZV6xvKSvgq7MWU8TTpilkUX/qnb+Khzwgn
# DATA ktEwSRfis+nusN+H+iJyKKjM/ae3+YQsWldnS7x66+AlrZNXY0u0tv8rt335W+/8fOEsdk1hEil72u6ELNMXavSRC5wzplnU8mer
# DATA vLzt7RJ2hUxL2TeexyvoFDkt8aTpFDmb/Wp2u9jLmGtyGy38rHoZ6nc/pMI3IFj2MvtelgGOC1eGNSwn/+tpxsKZBjzFxGjAyb+E
# DATA 8exyZiSZKZBrcTIuZ+bduwr70GVz8l3bljJsS992wsJURmfmKyS6OhnbGkZH0NexfykonvRUKn4Ph19I7xBXS1lwqyvq+EPD7Txk
# DATA O/BPJAgGoXSk5BJbI6eU4bPTWiyBTeLpyCU54UoYlyKESTF3VWfGXEPPIZGWIcOGkckRdQyM2B6HSnuwfzQcT3fivL+2VV8FBAv0
# DATA Iak/2tx5T8dR9iQ8wAy2DMsqo6Q6CSlhdEaI/AgQVzRAWbGel2gz2krAaVfFyCjSUT64+UJhtjZ+ZBRKJGmEt8tY5XDgsN2WmvZq
# DATA lz11y0vr6MajlTVPVYl26/wIrqRJ7/UndE7qQ+x0TRRQYTxpefDkWUSrhpxRGeeLFjVjihh41D+FkZ85NqefXHUrMmdOoi+Imfs7
# DATA QR2t+o/Wtne2Y28pkuqGWU266oXYn6V36R1Y3fep3PT4XdExNeMu88SoPd4/6j3p8smWy0K322g42O++KRPQG+q0V6OTAQIndHWN
# DATA Pcga0x5wHEYXjCmUOGZvDMteO/lyfWkqGdWwGV2sjaJz6Wg8tpANkuBcAbZnQkcEirksspaLVIH7hBy0BXmEP7GcwfTz2V0vERxX
# DATA a/i+MRL65f0j8WIB3ytmYIBbqdzEI7x1aP19QFFfO5pMRtUFDfRevbVIoW6hh2Ga5TKojDVMcEiH5FuoS2a7LUCaMzt+14hOrIJn
# DATA laD5pAx+maMuBWcKMRXVJ9WoYbmDqKqKjuI9HiEukHj+IF5afr2yKP63VD2Dq+cYIuNq6onpwBtnDlgEiVvl8bCf5l7iljQ8PKTA
# DATA 5rO4M+5hOmIyUpalDmg4kvrDs/i4/awMpnd4aGnxmHSQz8rc3/hWfO5WQDGn+0fd/fexhIkYO+hqvProPkqXguqQp+K/B11AUrjB
# DATA 864HA0ZhAY2tQlZeoDJvFCuC+wwK49rfynBzTIk6rgzff2uxulQsVvYRmKFQdJ4Qtxg5QRQoJBpo+h1k8hzYrC8I3gZcSlxYWqZg
# DATA 1PGkNeqOe0PwpIuXF5P4/Dxtc4URb8jJEse4qcAecLSjr7aF+kwGuXtORDQt/jxTdLxuGm8Hbtv4sgyWYAgGlTrbUpuQ/dl640y9
# DATA IVpxrt6CJkH2HJgs7W/IXeACdNNc2SJNWWstJB1XJcXsy8WdFb0OGgZ2GXlmMQG6WF2uLC1VvitElFFv0I1zMAVl8ITRebBxv37v
# DATA 8QN4+FgMXw/ObZP9UW0xxlGU/CB+Y7H6BjK827dvVcV/xteFk84IqVhGxIX4jR4m9AmrhiLTquOhkinLEAZbXYB/9TUameoC64Et
# DATA 73UaM9kEGildkiQLsxy8dj6NJ5MwVZbClDgsuOr9b8b9zuFetn9xFcFUCj6lOCZsNwrAn5dA94oWZAV9OX8JmJ5Uj0BTo5apDE3V
# DATA ++fQoHamaxTk4czWbQYVUbltYuduZBMhi9qQcoz2jMnLq7zTjxMEFZJJfSsr48MTWK2beKcgoe9AYdBqidlrtYrGmxVB3602v1KI
# DATA VYQ70CyhLtcasdKnlzUMNIG0oHt/TFA+Ez70sCZD219Oxl3Fl8sn4z7f4dNAGYDJcQcDsUrt3cqfEo8qgl4YPgJPkmUOWkXmdZJ0
# DATA y8B39C8qiWQjF/NAboUhzIZmxsiUy0C+4mmIwq1togpMOsAY0qXpZG87EMUo0SNyYGrCXWuI7PHQPZZ97R3baUipqGdYJltVqHNk
# DATA QDHBHsIdBDFUux6LOwma9PFZ/ANPJxpxCn5VbDCFIKW4KBPotdY5OR4lhSDAOJZLGg78auCZ42+TT3YHiSCvVjvZ7/UYYppl+X5W
# DATA C7uxpfhFozs+TEo2MQPoCqavk2MuBk9fgZeTPJeaRqxa5LSgZGu7wBcTNVdue4pqLtSrjgVPD70Eip82xHxewO/KQkcvpTpNBjo1
# DATA ZS5wWWdQhwQAU629zIS7PCOjPhe82R0lQ99G483KkUu0ymBbGQ0y8ILdtsDFy1esOaQJYBL2QM85CvzLIMzMdkju7vZe6q5nq9VY
# DATA NKiEdZti+DIrVZYxkKDxiPG8GqB/FtLhkVhXTjgHhlo8u7tyUzQyJ7PC35tYdNrs5F2I2dXqDbjqiL5gusiuenZGNK0p1o7vgegr
# DATA Z+iUZhXT1wm5V1Jqe4hps/wog5tt8fwSa0dvzz5wkmeX8HuhhlOaKBqLzewKDREg7WxpkLv0m7+K2dLil9tVjWqUNk+yZNNSLhG2
# DATA sklOY24JUVc0rIVmo1YLm9RqwTpstbhFMMdJ73BwgsCKBfja7le21x7s1LcelSL9+53Hm2aiebpOfwpUQCniVCzzLXESO9W6Ft//
# DATA hWTvuUs7f5K4sH2aCFqtQy3alRM0LMMn3dG4e9B7luH/aUP1Wml6FahhrsSYgeaJo3CCGdFdtOd0qUa06OKfo4s/v/j5xacXf7j4
# DATA Svz7x+jFhy8+Eheei5+fv/gfF59GcP3FR+Kxi68vPrn44uLLF7958Y/iUbj/2+jiC7jzHF/+8uLzSnTx/4pnnoviPn/xEbz9/OIT
# DATA KP/Fh9ZzEfwfKv784uOL5+LJr178Cir/7+KRP158Ga1srpXF1a9FWVDT8zehXb948U9QkLj+sfj+G/HruWiB0+Dn2GBR/sVnF3/C
# DATA l7GAinvKJh3uyupqfXu79fbK2kMekH8TZX0tGvWp+PsFlJar31zpn/HlP4rnqdLILO7Fr3FE3tnZ2dwu63EpReLxr7EXvxBFfsXf
# DATA fy2u02sfigp/Ex695zB6kTlQznC8+JXswJ/Fzw/FUzBF/yIGjh6Dxn6hmm+N2YtfeWOGLuutt8VYtR5BbM89MBit/XBlp45D9/+l
# DATA TB52ULT7D/BTTvtXMALiIlDec+gvWVmwc9AIvGR0cvHu4qJo+v8ji5Ujjr+fi4aLHnsNlgZJ3XBsqEOiX1/87sWvxNwSDc5ClhE2
# DATA DwcNB/NP3KrfYX8/FV+X7kY/6N1LbZiODwi0K23p/E58+Qza+Qvx3OclvIvVfwmE+bn8/ZyHEQmwGoF+O6kusM9h91n7eNRHb0Cv
# DATA cUih3DSLWfxfVINolSDV3wPx2C3Dyj4Vo/kLrPhD8TCWJeaNX/2Sp+vLF78GSncLQBr9M/bk1xefiWL+iCPRPpkMzVaepzNlyQbR
# DATA hUpzaCE/XPyrKBmm6bngEp97jCOwUngyP0MKhJX4y4xlLb7+z+jiD2JOfo60/SXOxBfiqa8E+Xx+8Xu8Q3X/BtiZKOsLnF5JZYKr
# DATA /UoUKZoAd8U9QZQfVWDT+Jvrz1/eZ9IXMtDpN1vHovjcvX0b/4qP83d5+fbSXXmNr7++tHz3b6LFb2MATkD1Jqr8P3T+b9y4sdod
# DATA TygUuxuxkxJI4ZxXVhu/SbfYfRptSUucdPSiMAkM2u4d43lWaoPlbyqIdHnyGpyf5PdhModxRGDN6ff2Ir4Mhwv5yFgVpkVKdeVU
# DATA fRUsdATnizkqkKVjWSCdpUuWYatFF5NShCcaVnKLo8AgSfqFeTgYlBDklMNyD9q9PpzbmEnXYiGJfAo8UvC6nyM/lLxwsy4OAsB5
# DATA Bc/9/MV/Z24LrJp5JctjICzgxvE1PCh2RhLZLBnuc2S2ooqPoCjx1Be4tT+PXWR6Q+AWnS80Yu4J+CFCXyCRI6RGq0GXxGGtPZpA
# DATA b4YnE7hIFkeFan3HcHtBHHGyC+wPO1lZ5JwRCiBpVwjjSjozagpsjdq9ceFomEwYzkPfKlHyIHPqklqs/AHJ+0q+yfYW8Tb4pvWe
# DATA UIQQHlaNIousrhEFG4j5eJ6zXrVj7MGJbR/xEsXOPKKoSfwd7w52x7uL8VQVLR1YUPABIuEtWsqXQqSIUJgD4RHEaRYfheyB54XP
# DATA X/wDEAMImB/jK4JK/DzTIwNJAnrlQwAsLS7fjubxz9QG/7tPeywaMAWrxoMIIhsv+laWYidKcp+boqWQOX4JwmX0qHdPpfrb6rY7
# DATA 6AkVJUOXHcHUd396Au4x4BwOLrQnCWPWShRjsH0ADVUUAbSI0MUc4zfw4hRXSTWxdwoK/6KaaOsqBbMwH4if3Vn8LhrjBkPwc4Bv
# DATA 6JvRHaBJ5Y27t9HBBhmFqlb2akOUsr39UEabJFEHM1YhpmkvQUwC8BWaMG7+m2KZgJpITOTgZ93xUGY1oOASfp5WrEpYtRd3ht2E
# DATA 8A3MZRNLR8ipPYG1I37pxWf3JWewsYnK43HKIBmBxPgJsEWgIkc2/z2sBaAtOtE9z3bdvIryFR+AccBVHtgrChYX0mOGthDrngza
# DATA te09VzlXLz9PM8yVfQaGcxBI+HTOhKPux7BLGSMquIG48hyPQM+9s0kOTvmttIITSpEskfSJBEB8AIOgJT/wb9oifyYNXK9GME8S
# DATA hiGJ9oaTo2hrewUXbH31/vbKm2KD4hQ5x+AiiHePh52Tfg8xcwx2NTrZ6/f2AdHYIwJxS7Axix5C/IaZWaCkkXxd3JL0NGpDqhMy
# DATA /yZJVZYp+aV2ODYa90rNqSRzVf6bp4vQ+wZsB2Iavhayz0co7HwkdWOosAsJPS9+If0wwVwbHCi9WtCy3iEvAWesKp0uCDIFL5WR
# DATA KKuCj8EktybDViIeHHSSAlYok4PVKDnYUhNST0rCqAyGTwuSNionk/1iBX6JVhyPClN4F8p7X0Sod/sjjQIf8UOCH5zV/wlO61+R
# DATA evP5i39ElcSHL35rZ0EK7IEqiGR0Ol3gMixfabKX3lYvJ8bxdHbBlCUxRJygjoUYykgUHpLxcG4Ep4v/RUOHItPvsVGJI3shR1Gy
# DATA lyFkKVWPGOAPBQ1/iVqRP8Ze0wM+wSEvYOMFzw8YxgzouhBDjqz9I7HjVEbdY7If9Z5Awk74yQJKv6PzUZnuH1iKYT2hPJSy1gW4
# DATA bcGezJSn+OL/R2XXp7i5fmoJeiAA2vKsKRK6Yype/xMebtSoopxoyLOigxIhfWTJZ9RqP2o4YDax8QFBgBQD9DOx5nGQiDM4fW5P
# DATA hse9fa7LHThVjmULYfNH/mpF19yw06xZMhALsawkJWpuJAPZOIuVTXrpoaRet0dOP90oNPth9EmSz8tkSDLxKaEKQlIkPqCLdQL6
# DATA zhGs8RpG35HrPMIQH/Se1eLKpJ+U48BsIlzyMKkcdIDzF8xK4qd7MRqWBEvvto/drFlwjQ2XXseMJw76J8mREwYI9SWng/2CfEb0
# DATA YTAsGNHcw0T55NOkY5A7rUuIVOwbXUDuhhJj6lwxj1aweUnhuDs5GnZKjIPgIPCZKcrpASu6TGYiN06EcMU/FN699cbtwG3gZ9F/
# DATA iRaHi6+/nsVj769vm22uCl4gtvI/KGOHcfQDbrq2vqYYR4Q2AmkrQbZwV5ypHMwxU5VUIaQVdjXUkGISQ818lVgH7PSDw0Lc6AyS
# DATA 5u4gvondNLwz5Hx1+5iRGpJgKLdV8Y7y0euOj3sTCr0vnMGd1n5/eNI56LfBpD/qkdU7RsAAmjfyQlAPccIfevdwf0iv8Vtq6lJe
# DATA lSkgqJ2UcMJtRPeYkxwFGgdioJGIwuyNUaySh4yaQPJTTxvJtp+gO4oYUWBx/GPMP1T+DiqkggknpuWXuPhnIA5luCUqEtvFi38g
# DATA Af5LNPTi/vM7NoB8xQc6QYNlpT57TpZMeCR2kOFMuD/ZV4bnyS1S/AuS9KcXn4nKwGL1oTbA/QI3PGMxWPUzu7tMCJHFdqk0CNGt
# DATA /GTYGxQO4rP3z8F+/gS89MkVpWQNv8zuUUFYRcy9y7wGnM0NqQ0pqBRJtpNDEAwp4WwqBiuY7fyItRgBoEZi0HFsQENWbu6Wmze/
# DATA r69UTPDI5tlyCRKHYmnTxZc0lS0tGs3TjwRnQP/mmAMkqLXxTfx7M8ZYCKR62REzTSzOdj/R6KD2nqsL9x6XXxeetMcL/d6eTgW8
# DATA IC4vWHJh2kOGrCjzBCkuSlXflDN1EwNA4pvitZuxHwdih5EZeYdcbYfRN1FyQuro/NoTx0csullDlnITuBhRNxZbzNvc8tTESYYT
# DATA k3nWMINkpFs8rRE4zY1lqh+xELB0naIvQMI6j0p7/7hbbhDxNhsK8RSggrjA6bzGIVrBddDl4U9wTvwImd2fLGbHbSKxgBrrx5dr
# DATA jTY+kanRnmExKR6I1udP8Ij6ebSy+qiu1L0JGr3FZjbq7osDophE0pk86+5vY1Kbn54Mwb8xAp1JB30d9yekm0mOuv2+vE/6EyEI
# DATA tke0i2FHdIzk7i7Q0K74xEbk5A26eMO89hpce+01bqFBH5ScihvMf+PigqSFm7EMIrQTpMaNx4PeRMga941IiK2ubUjbebhtnpF3
# DATA BysHQpapccRXeQgiYpc97CIOl+badgfvtmG3CD6LvMlqDIfkiPbsQCCBEJKSo6F47vGjdvJ+bVFId7sDNfq1G4LR0ZjejG/sgpKI
# DATA N6q7t29fYoBw8eQaHjkwxqCIdSUGrd2HPjV2oCTx1sZgtS3k8E57XJsvi/9Fi7dKS3eqi4tV4FNW17cEYYl982fdzv1uv3263d2v
# DATA 3boLT22CUj6Bw0BtIvZYLH+NLJtNGt1u595pDRufqIF1xiIQGnOpqJhcATESS4IiWUao0jPlDAV0gPEXgG9C6r3JkYrVHEtJ1vBV
# DATA bRihHKZWWvxkvaHly0q7OgayUKY3K0wkYahAFTUGX7HTZq6LkR8FclNZ4/ybUqbl4MmazKzsP2lx/pMxDor7FiitRuHQEscdVQ24
# DATA 4cbsarvaFWldblcsfVe7ghqvth3JDW0yfWA9d+XRqeU0LVV106sxXdVnq9MgIaNq4wTarkhhUJTMp9B2xRShwwU74akkaJo9YVHT
# DATA LP/S3SDyrlqJeWHc1KYtvtJOGHIUZjBJA9qaXJwrBKvonxVTSIbXnS2Jvhr9oNsdoaVS4hdFcivGEzfk9B7s908A7TwCz4y94SRO
# DATA oj6gEfCBJKn4WdIb8aQvg0h5WVaNwbRWMwV7cqdMY3hFCwVFXvLWs7AuzWfsdJm0EfAwWSCUYWUTCbpGEuZJPwnkc2f5BfyUCLDN
# DATA 6AnKLtZdaHMI4ykos5B54esX/0DHxxf/kxwz8ICJxnk4YIqd2UkBRG7oosqG1Zhm8U3zFrSkmcONfIp3d9i9GrZuz9PaUoxcyvsa
# DATA rO8/IcASTODKKjISycTLT3pwXDH4gU45KBFIulF/eFhxXPbji381HFvEiFbFAcrwa0RIPp17tEtt1z1n3W5susSwwyK62Kytr5W0
# DATA Q4X4P5vbIWIXOlIzUqmlO10u/Z/oonhy8LR1eNIed75BL8Bs/7+l5Tt3l23/v6XFW0uL1/5/35L/304XbNvtca8PgA8JGFogbyjj
# DATA ED1++10hxWI2Xd6OSqR/7w0o6SxYIsaUYPo0ywXwYH8w6c/g75ccnUx66gWKl5nNA5B/A3aRVHChww5FeE3xmyO3v7B3nNj8HUe5
# DATA 23eyvS66gye1s/n5YSKTBIj99eFqa+UhusyvGgrfqX52W+TRaOxj4CP2CVk1X3wIp20dAfG5tLlhOIb497dwUbwipvXNKMBPD4TQ
# DATA 9RRwqi4+Bh8ZjCf4xYvfxFN9+MSYtYztUOYDkRCERz00UxqDvIm2Gwtdy0b6Zes1vFl52hYMWg72nduLeQA16c0JKKsH0KJiekKB
# DATA QCVLix7MvtH4HXqq/mxko9Xpwt7v9fsukKSuJcucZhvS6JSpFUzSjpOqnfbpI1s/DaZYtL5+hDp0IIcvVYCQIBNt4X4JS57YZoKW
# DATA PDCqkfnbLB97nM/a99dl7Bt394bDSUuy04IYthKryPYn4ngkFpmQaIZ9IcnUWOXiqX7LMNayBJCATga9SS1VQeO9iPiwWpWlKY/q
# DATA vRLa+8Lyw8hJgVx/LveK4/b4fdSs00uE+kJgGTFrHncQLU8MdxkdvH4y3BMLXHQasPlGw6fipf4wSWD4+r33u1JRKc5ik3F7kPRg
# DATA 28ODpat5FKP48mpH5gQwdaU0FRlOFC5CZ/cWzRCjJnWI0B6lKjQVYhHkqej0KCvr5KiOfhQ1md6DRrBIaa12B6l6Q7tEU3MIoHI8
# DATA KqKQGxHnzBV7YXuv3zW0jJvDZFJbOEnGC3u9wcL4OCofRF4zrGrSVHSICFU+gQOQoaYztJXoEW8sqJhSqAuyh6O+VIl5T1GTY1pL
# DATA Fcxzbs0TtRLSRqDQJGuV/jy8lVGQb5WJcworQKG825EbZCmioGXRNA5D6IrhE+dw/vX0qLd/VCOZqYI/SlIqMxOHidcJWRCzT5E0
# DATA xFspliZuym8Awmjv6YQTfPBUPIQ1FGLxwzYziAveDs4F2ls9OzTXaKyRz0mknKbvj4c3KujKl8B2QIlIThLIK05DblkoMurldmaU
# DATA GCgvxNv+PSRSsePT1xyN/An7SAme9qaUno1wvD9TLPDFVzyG0haihpcvlMUYWY8IonQfEpfsmZCFsYZEPTWlWxzh6HBt6Sj9MXaL
# DATA REt1ERw33cBiGgvl+OF3pNNL2uPjFvBf8KBgUkWis/fAYmgTZMhqsRgj1LQFtr4gdimz/hXBY2T5MpUcyBagcwMVhhSCK9FKBHKc
# DATA 4GASJXUMqKvoxwuqin7UYwd8g2V0XMjb/WG/zwBL5TLuxtg24u3lsmA/RHM1xIXUjE7cwx0G0oqMBPWc1lb290/G7X20XSyBtowW
# DATA js5GLjlVsxhMnSFXmvECTITxxrT148k2hkYTGyvOfcdivJ4edQcMNs/BY+1e39Bchhtjt940qWZwiZyrOI3k9bJFt3D2Qv65WLyf
# DATA Q/jrxzZtX3z6ZkT+SejT/EdpgU0VYZAf8A158WsoAsyk4BSNHpAWGK1aGYWiPV7mlsTYYbgGAKFO2XS+cYy2nEhkwXeZlmI4Q4gD
# DATA dk21aKsOMNf361u5wL+4GOpSUuGfjaVqU2FRyWvVpSaoXQFlP26SHtG8b7JMWSqzTAoW42IWm47ZfJroq53enl/8Dh3cgYp8y/gX
# DATA Sstf9Nz44gUx7Y6ADj4Elf5w/33vXAaO8AhhMuATpPi10Vrdqq/sRB/Qj637727J7+sbb288fLjxriWpEHq/EBvHJyOAwpH4JAdj
# DATA OL04jq2Ile+An6yt75jYJ9lYKD4eikwDoN9orT1Yd5W2P+ie7g2FeLQmW1ooZkOyzNSqMEKLMSps+J5+LIVpMsYMFGDitCkuFuCf
# DATA El8BYJVW/UcZmmlPFtSAZC9vYfAGMwMsJlZCDAo44j8MZ30znf99jWgIL/4BI26IV4a1UbFt9jCXk2H4mM2ekQF2EzY5mLUqo4Np
# DATA u8Bg3n9CtdqvUnVogQ5KiSL+S7MxUKKacvsQXBG/IRNApv5/afHO3du3XP3/64vX8f/fyufVV9TBGzKQj04nR8PBrbkbN2485NTt
# DATA kAmIqEQ6qVVgnXCqd0rjjhkOEA4O8hqMhyeHRygRKqk5t2HgqJ2AQUD9PG7vk6UAgF9QjwFbDt0EvS8gs2xBTHAyeUewxv5VwAsI
# DATA EVJ9B1erCVWbbnwAnmFZG7Cyk3Ff1FUZU+tkndzYEtyGjWNONYB4j1GLdnhAbOLgHcY8n6Ps5GhQZ3t9C139hSRn5EiYW324Bicm
# DATA nPM+TDCpXKSEEc+tbqzvCEGsvgVYWztbGw/xcVsMAWXqeNiP57brWz9cW63bZzAGqUOKUWrEucfrazutrY2NHS3bhJzF5jYfb0EK
# DATA D0hEmlJm+cmSqHln5UF9G0OkUIvB2V06w6cDVORgpBQlmWQYWsp6EXNqz1N+AZw5egMxlQxa2zuQd/YFOQ/EC8W5Rys/aj3ceNC6
# DATA 994OVmmEzSu1LaWQGg8PxVgnnB1nLGdaEBRgKCKafSnqPtHhMWJVbEL4ZHIU7YGJTawjMQ4jeiYpcXYPKZdKMTrBY3L7acRkKCPB
# DATA YY3R+Y0orgZKzVYPMj7iBVZG0ZHbTrBh5VFFDxdYPgoxm2d8gdUmRjpB1s6wC4eoT2Yxl42Q+gf9UJrCxijvsCsDoXmiRSk4Jjqp
# DATA D+fQolknHHk4YnY7vubmMdKNn93nwVZ9e9sWu50OU44UOa+oUpD9cnJuDoagFsMIUPinEDh/y2KsEdZWA5Z8APl8fTh5G8jBiSYz
# DATA CjiLcZTQP4cya+BfVKd2OyuA8S1aBCdqpCRAUkeQdIZySQwoebFOnvSGqIuTFTS49KZCL4CXBLMQS6qLaWiABwlCTaQ2BIADyatJ
# DATA ECyYD7UvFCy8p0K+TBRSAc1pBQzIzwpYE0TQWldlo4p+7xtGL5oN+SC4Ph23nxUWSzgVZbcvemSaRa/ICnEWakuNR9R+rSZKpRdx
# DATA GeMcglMahCjsPltcLO8+WzrYffb6gfjy3YMmp0zDZ4viDLq82JyzO8ETA+0uBK7ejBpncVvPI5YEMPrEROhB8Rv/njeLjfLy7apb
# DATA B2chXKEs86KguVDmPsxpyO+EfFqpFJe7kX9X1WE4Pi+wHePxOU9TG071Glwv0xeow/OMhWqfMNSZwvSwkt5UxfQ2hlc6kq247lCx
# DATA s56U9mLU73K0lR6w0RHCpLP3Jz8S8wDDLk8JulVDbNbrc1XPyg3ZBsA3PJPF8yYruiaqS9zMsagjkMsPNmku0lqUrv8eYLUSUxec
# DATA W7+Np3V5mcatgeNWbQbTNOohQHeUAi/35OS4oAptYIHNzLIFcyhM5RFFP9UoOmeoRtSixWrQ5cOdK84E1keTIlhelM9cp5eM+u3T
# DATA qI0RdW3IzRDdWIwYbOBGxfU/yCZZwyvQS2UrRFWDlPXm4RGo3EjWYKwgbxOS9c1oSd5YFUMPfKffHRRoXEMZPJB0tyeYUcN6lhPX
# DATA MfnjARurcNM6dcf7xN+WFhcD7xABUOPm8ZkFsxa3SYmxLRpLRl+m9BuSWVbDLNQptNtvjxJIcYKzJV6yqLJg1HMgyCE5oopIHnoK
# DATA RBhsCW5fRa8HEBF+DA3ZktRl1Csvmdu9v6WcC3a+3xekYMlDhpOlVBYLYiHGLxE++sNDZvrs6cB7LuRMhVRFgYyckqtgygs/J2Te
# DATA 6Mq1ATreKwQvUZwuJUcyttnSr7EMaKabUeH3B52wevXdrY31h+9JnaqlbK3/aPVhprLVQyhQohjwST9LZtVlrOp5CMqFxsMpwYo+
# DATA c6dKT16F4Ipk2KW6bCUYJb9ffYeCxwOAA/IZK4FuGiqCGJH9PqQwPui4flAGl9Kq1YMOx/X7dNlC6i7QAYjPVhDnMdFBoHw4Immn
# DATA EDdARqC8epPxAe7g8WvvlV87Lr/W2Xntneprj6qvbf99TK59lcNj2uNRjGiiVwKdQyBlFvyiqshLIlYRtfHJ5KD8BkSjQs+TWsxu
# DATA HlIG4TZJzyO/W4zGxJTWNdanTTS5qHJlc7O+ft8lxVQHKzXcoFGlllZdB/iU8Y8ZgppsQxJXXCmnIY+W8uygm8W8JYsTOIRJAuIe
# DATA HJmyKcxgYpR3TqJbeaxMLovUIcbBSeWEzAC/3ZHiBQK3LD7L/Cp7aExxlkZIKk2M3qG7m7b4XBFnt87hoFF5vL7yQzEMK/ce1uNU
# DATA Fizb4k/NNNPX1n1zFUi617/XEdM+n6PhWMKKYNCTPcvHggcwBBL6DQJmBj0X8Bt0nFAq26217a36g4IsRGJtpEax5BhFfQI4Gey3
# DATA 6aBhls9QH5ZiyzbKUeuTbvd9KdB475ft950ugnqqJsuB00bBfjpAo6kGnOweUzAwvqgwHGS/zZKgPeJfMCZP0OmtsIc8u7FMBxb1
# DATA RKMKj42F1NbhR0AApofA9ZvLYfCwdFaf0ZruoMMnGRhkyDZbGMdl+ACjBkSDqDnPoPTRD+rv4a2YPM/1OO91D3uDQUpB9+oP1tZz
# DATA FwXoBdQm2PIR0EOXDso3vEmeFkIu+J6+K6859MoDFTe26vdXVnfq9yOjDU3cg8UTDS4XsJ2KrL4Qxx/BoxKNaWWteb4rAaH8c6xl
# DATA 0KLTa4PymMjj96wKAHV8MnMv16IzWSNl7iwpzsh5WeXPQKo9FnMoC6HBU+UleegHrTJUhbkT5c3KYX+4V4jnpVKjUb17G/RF+JB6
# DATA KlhzIiQU7+1byxo6jKoE8ZMrz9AmIIiLrUrAdzxWZ5hZ8R068hhiPG7rAX5njDe4kZBZA4toGK83i8UrPyjDWOg9yJDGe92sIQlu
# DATA SKGEyZfanl5mi0rbdVL3q4xtiPE5Jr3BSXcuEOhipLBO5/852ad5OiK0VKTNCjBnOBcJbvfj3WS+8Fa1+wyMY7vJzeJbBYaEaTUN
# DATA 9JjmfFE8WIOHK/PF79hZq8FYU3lUrIZ1PpqzEvf5AOjkqSD1D5CvfMBS3gc6MPIDwFh66/3u6QewZYKSDGKWP0ja/ckHnQShA6Az
# DATA jaUm1ryWMspyidHDy03D4w1TdO/e2I3jYvBV0XBQiGAJxehva9HtamqAksNT6R13TXmCpLdgqBhEERmCNqNwRu1H9Cf8BreYuwf4
# DATA ArEB3ICcpp8jZmRNXC1JpBc60RtrkfYb+KN86qmukrEJNWUMCm/jUoVfeKt3XCy0TyZHYon/DFWJglAa1VqTiGtPEEB3/IGYyN5+
# DATA EWhsdxswacbx7pJRtrmpujXEXIcorHFD8Ky3dvcs4hTXt+urW/WdDzZXtrff3di6/wGme/mAt83WW2Lf/EA8cL++vrO28vCDlc01
# DATA urbyeOedja21v1+BtEhFt1CuTHWm2Pjx7nh30LwZx7N1YLpQ0dhNdreb82+JWqeJMh98pxiXUoWDrGbs7nVP/87opAkBlfZ7L7Zp
# DATA IKv8AsDyiNeb/FeUcbNSbs5XFxZg6JKF71ebN6v0rXnz+94Yfj+79c+W9nYbjcXyW835RlReEP9+v/zfpLXIe09Ceu0ftcftfQiw
# DATA RmAe9UusJ3wSFKTmRYiPmMQgtwkmpd/GxXRrOSIfR+vGK7Voafn1LJFVCXT3+bgYcc7OhKK+28mEkNwr0c5RVylsLdUdaSrBc4Sw
# DATA 2tGtogIwfCwP2lpqefITR2H5lTL3Tkg3DG8A5IhsLFyS38/5cNsHxN5JSzmitNhPpaAt8FtkBI+OTybgfRw9xFcQg74E7RwIdjTB
# DATA BoP3BDkJiJ/tCQHPR5P2oWF6Hw2THh+VdbQniTxb9UfrK6uQcmqrvrmxvbazsfUe5QWeTI7bgwWFelNWzXXtZ6nYaILOF5zfQJuq
# DATA OfmM4lv1h/WV7bqK9pRmPXZaKWjFUywTMYmdrnIopJKTPXCpXcAaF850xecL0jNogebiLeXW0ULXjdqZ66V/bjjBE05ZUjuLV/Zh
# DATA HwK1CDhwQEAK4KM+GXS4+pso0ZYgc7sot7zKBsIqCOTlfbgWB2J048eCCssrh5wXW0+BeY6Iz+lNw/GTvXcKysnDSJkBQti4m4yG
# DATA g6TrnUD5OslEy3fusicJHDHVXMP2Jx4Hq7h+4lITiCNvo5lAwSZRGduwyq0LqJeXoRixFLCPWAyjerQPUamlKbng1Cqe4K2ffUUc
# DATA Mn+y2xE8Xf4DfLJ96ERrju06O+P2AdhaegmWh6k1vYdGYkeXqamtJy/Tcc7rAH0BL3Qr7IuvMUOST5J4U02ZCVMgCo+KNShiy8W/
# DATA xbfE8JglT+nED+tb20JqUMq3MZ67JyeCdReO2yNAVOXyJOg5ZPLSKEmD0wK8BHS6dPv122/cunv7dbJkwFWxE2GRl2kLjx016WZU
# DATA WCwVxToo3I7KuDqoXB02a7nTVDMtNuFjV9CnGzXh4xRAYdb4cYAwLmfAzr1jrWLElZaourmGYXsHEhEyVbH8b6xeC5E/TDT5F69Z
# DATA Fw84lsHDyp4UM1EqKKWRnz9+vHafX0XxAr/mXFn/9XF9eye9XYm4NDLdUFoyYv5Y7DryFye5VVDA1Sneb+wAEXACmzNwt8Vv20Qm
# DATA +pyle8qvEH+8vr3ydr21ubLzTmy1KJ9dUz7sWTV9rz49ZoqS9GAZ0Kx0DbXHLhqWfj4dEMsgElVUCdVUriXTqEh9byw2HaUfBYui
# DATA Wc5MD67eKBJfX9ncbNFRCsXqEMYXeDrXIuoJw2eZ+iSlqLH6ZoRQgB7CVrn+WNdagyPEASB8nt29fS41Daxh8LskFQEIk0t5gAwA
# DATA WWYj9DToXW8tZxLRo7Xt7bX1B3IAeFcGLQVgvh639yuD7lMuTsH/liL2ui1J9+tKctQWkgdKY53eIYh+xYDvWDrdl4T4TkrXKlV/
# DATA 7qB4y4KApgrmwi16eQx4hgypLzERBNnFWCGDNyTgILgHYqi2njlwXkHUMXZkF5yEMQEL8ZNh/+S4C47ADctFUHlHNvB1UkXhN0je
# DATA RCX2DoLKlYKxBPBJZs6UxwkuSBkJQRPR9ctzwAYWk7d0pUDx3bhlY+VGXo2LQipZbhabhqZHLUMxe6cjOHjFe72BCfFIgHDMbIoa
# DATA 8LHqV8nu1S2IExD3gVWdz4W8F0wvA9gqGrIhzVD0pkXvXFXr0cbj9R2o+O2Ha6s7gWRoXLxjuMPZk3ovWWuI0u2tRSICGxXIIUG9
# DATA u+klrfJTpCVQT3kRVhD79FVJLgWfdnQRFLPS6yAcATtZVtGcO2veJ546ThguC4li1MTyz3Mf8BUAd7udFm+kuDF0To5HSUHao4up
# DATA qBYcsF2YgvkKSgJxxAfChlzFUYH4C+oNpFunRLdwsXAdQAof8DbpgWLCxLhVATAc/BKV76Hp3egaRVeE+oWOIBQRiy+ZowO3UMfh
# DATA NQrAO6Dq4aDMngm7A76GsLQ2HG9+rIsQ6erIi4WIAzZKHHzuTq2XOlJjC/hQGSXCjzBEkOzXFYZGXC4Phk/FF27NzCWNaaRSS5CH
# DATA AgRIERIs6OQnpywwGpKLoQECAFzAPOsDxzpVeU8FL8RN7U1JdxDT2e5EE8COoW212xZbNg630gGlipgq8UD6xpmRhsASNaVs+lIC
# DATA psTWpLoCjErHZWjp0QR7zRTM5DUecbEPdE25MUtc44bdWo6+V7MFoFp0e/G7dxVm+ZG2KbBulHCMd8cIsYP6IHDPj5vFvyC5SaZs
# DATA 8GUk5aOJGqmqislutXpixbZaogn9A7ItmxHL4mIlnezUI/qIo98wzzmqOhS5sC7fEd44R5hluvueUVj7SZfb7akmrGHJKo/fdeIT
# DATA dMg66Us7fpvRoF1zW+1a3DmfvOPt3pOhXQw9C0IAeGlThBMb/iNlN6enBGuVrQnDT1iEt76x01pbFwfxh+ANpquWaiIquRHz7wBM
# DATA h/eEHhZw6GKCkWpKcAMwz8PT48UU7hw404cyTskDJg4sUY7nA5AZI3YFnk7SPhDJaZH6WzdkSwxJnAFK7Os3RhwMlKKIi9Vhb/k2
# DATA pB+Bx/O5boXVHe6gpq62QgxVYf9watwwl/Dg81B80xPgNCx7FpiOLTdEtUgNX0RN1+jL4i91DeTpRM5W+pg4wii2aPldQ0IcciyA
# DATA IhxHJtfJAz4AFpdvbqDohhDXMaQrPEM8S6JMOw4IwxzFmJ108QAmAx7pgGfEH0Vl/a4ZSLAIisfXlxdT4lTgHY57wxprMn6SfTFq
# DATA gkJ36ltbjzd3LM6kmow9E6UQ7LiQoKqqHYAUbiYWMAlPdMVMasDdVecOtIcdgmomdgDGpwdIhpumAqYs4+KIg1Nozs+N7coPr2Ym
# DATA un/UHvjcE3XGSACI7EEmBFAYt/cJEyfIYeRN1JkajDMtmCtLrtu8Dw4C9x5vv+f5f56GAqnIe9jvZgUQL4+E+Nb7WddcgdTvYmgy
# DATA QqXcxz9pLp3pHTFcncmnk3yUzUXfImdDmg7izIqW1CY3686mQ1VVcLE8X0iUJePIIWT2w3G7082xt6dzeGQ4QU4luoZKCHP8qaNC
# DATA ohg+bXV6CeKWWVBLXkcghFC2E9kFVEikddweiOI6ZPNCYp3aj82VB/XWo7UHW+higt1Z27J4QuoagJ8pK4BufaP0z97kuXfO6YvH
# DATA UAeGYrhT4nP8vbeWsfcGX9YsEzdu9TPdq2tmkcNhELL+6R27xIZlF+DsWt/L2LVmmv/8O4ZyZHPlL9ooIKCOwuz1PFRN1mNMblUL
# DATA 21pfp0fFjEU0xsTVu9lrMhCx7eTXSKXYFFUKYTFmIhWyTq2MMG8ABmgAGJrQHIeWlB3WQor3FIihVm1RgeoGoy89aj8DJRjQADzg
# DATA qufwpXug/EGlXGp9DFIHu4oW+0osnUKmrO6Y64cLvU4sGa24BKKD2k8s7ZLl6BEitsIlsaoswpsimInj4tZOS0UQsbxU80Od5sLu
# DATA nmpnySmqBx4cx2U++ZSbZ7funu/yg6GorhlIOGWJWx12Ak1kMBQA1NrCAkyyJStcUkC48hPhTKz50puYsykXq1MOmP42lufsSEZ/
# DATA D8QA9CPM9NJEUOsyuAc6aikZ01bISaVFt8DW/rjL0U8okUxnlhSdh0goOuDPWC+Q24bdEPMtCJ+67XYBSwmzgIY6BjUZ1Un8LgYE
# DATA ktQIQ1w0cu3WzOHTO5eC+zam0BA1iuFj3xWLrmr0tfwqx0C3pRmSQ65E4n0pyffKzxEvJb6FNg8lhr0MTybHqECEq0obT4CtjdWH
# DATA a7pvfvpV2nGlqhJxbcAnNG5mzCb6Q3DBNJdp5eKaNJUL6nszvBM6stE8JX0JywSn4FAAA9TpDWrGm/frP1x//PAh3gG5QK4/yjel
# DATA foZEiNeXFhfDMnjGsl7deLT5sL6DO7+9tPPRg4aWkfKEzpQ+YxzV5SSc3oHJBMPkxAHyBBMwfYhkuLz4LkWQSwlWuN43Nuu83oMC
# DATA B3MmA9SjGcADyrHGLGvLiafPzFSrh7F/AgetFJAR1A3eXXQT12A+gBZpN7mfpK63148PvO7p3Fmcsguxh6aNSQ1rU4y9vYTR0e3D
# DATA CjShqVfSnaKRMQnBeYJKN6jRJzjA5+kIMSiiU4EG6Ol326KFAGe2Nx4+TSA5MWstAHoGKGDS7Z9WwtwyTR2SeuBPv5nLypIuuFnk
# DATA EbDEiOEypr6a6UZirSKGrWfvlBxaZNDmy2VTMwi1mF0ndhmtiPbu5OdxOhmPOfIQ3tFmwRlDRItpxQZ1yfPznPMybj8RnUc3h6p6
# DATA iV3L2blGNUm73fCD/kFW4ZqJh1wQNkPGokE5N81++/LcA8mm3FA5MjA/9KiN7MyYyLHVKvQGg24oKBevY5wowx2Qq7R0tHZtuIwD
# DATA ioDlJR+E3ALMcUFyYEBvBuSWoOjuImzrdjo426K2AmJKwdiQcGHcX79XzNSKBQV2mYcMKhai1tpGipbJHr/M3c0aZovqAo3yTzc8
# DATA l8/QZwDLKkXzrXCAq65q5hZz/Q/xfGltaEpLL30d/LM33WmhK3/JOInrWAp0NCmlHs0vr3VOUbtMY69hQ/Y0Xa6loXgpfeYlLe1Z
# DATA DUxt3DR0wUt1QDk20ayDO4+cbZdh56sK3CfW6+/Wt5yKXo02Bl2FqYuCxk+GoqPtPvDj5OTgoLffQ8cuiOuTMYoQogVaBxiVtjjA
# DATA HfUSBLXxQtFNoC6T4zG6gsKjlDAL1fw8jIndgulqgAuUgXJZrJbxCpfeTA0Bf3lkr2yEr5xnhpRyM5TuyvOVDkwhRbp0fdXadtef
# DATA lVlPuE+XUsSnSiLfjvo9TdXtqeTDDjClVDX8VJ39t6OaN7Xyfykq+Fwy7lUq5Kc4L0HAufXQTGr4TAK+KuW7oXe/jMbd1Vun7egv
# DATA 7XeWC5s8Q2fdGxwMQ5p5DivNggvXkUiEAJS7jORoRj033DdNCCHt+hSSK16J4hxbwdrz6SR8xYrzVthGb6g1icoOqznVcahp0ip2
# DATA HrJuh5gvq9WxNfauhG5gQPo1Y6TD+zdFqblZow0QgY2NHY7HsbiofoIFsb/buGftkyYOAQYxt9bW395ovS0WOJcHlF1MjScJFFBf
# DATA 39l6zywBCdtx4HKmifZ0mCSdw2FupvO/vT7tHAwG8emem7kiLv5NJ+6h3D4fv/gV5uX6EH5aHgwp5yKZErCWATORS/FMym0hAED7
# DATA yjIs3dGVq8KbGFFYg6jCPCE/UzXWSMusrsbvob32u2mqag0yoE2JSD8pT6NnekfDBDSIF6gFEkZCUu7Q9Hq4cDDPkaL14MYPZWIa
# DATA PU1n6ut5lRPbnMkCz1WIh3iF74UX8Pnu4IYKAUhvRyirtLExeR2KvqePQsF6izO5+siFCQekrfrK/ffiWZoy07HsEsczy8GeqUBN
# DATA jmaVr9T07F3S0ckEaQjUjmzKi7IBoUDdmXYyunT1r0b3SKsM9VGKXcTFP26fwnELMy61o0EXcONHlCVG51mqzE3Vzip65gGthelK
# DATA qmjkU5IMlLCLxaWzwW+IO/+zZsZWjjXIKleFXJ2QZ+7Tiy9f/DqinVS2mtLB5OO7+gSz1xaSVcnYugwrpgR4DHNj0zj4bbHlVHp2
# DATA lyssofC0z0TQjM3RerS2/WhlZ/Wd+GVmmRMrwST/68Xv/Gypn2GmVEin90tKIRhPmdSpx7U8Js9pop5jds0W8sJFp+p8qN5AthPf
# DATA 6Sc7FVFxavFu9hwn/4ORRsd12JyeTifbvyBsGbATjUBInJmjKNjq8xRx+RKGnUxt1DdqBH8VUdL46EEYMhBEGKGGvRPtnVKM6WjY
# DATA G0wq0aYYBAgkjjZR0bIw6E7gkB0olZUNEJ06LOH5RtQR7Q9HkNdMKTo7vfbhYJhMevugwpwMaX/Zl2nRL2WyT7HHt0wI+/xqUGM5
# DATA TDV9XZoXeeRPvs1cM+Fw6E0pV3h9Ck/7KpWxyaRlc1dJzx4to+KaJgUD8Lff296pP2ptrqz+ADKmSM8mcRDcfLwTZ/U0mDfVWAOr
# DATA uPNs2stg0CECcIz0r9/JqgnHf1rGVmObkglb+dQbVFhdSr3HA+cGvDmJ0C/nH5JLgoLjlFS8H/cSMQiHNviPp1JKfVrlgBn0nm0j
# DATA /mLBzHFZ2TmilIiHj3rP1gYlKwFmBV9CXkWvyvQACAzQmuCriamcAW0gWHt4xbkuLmI3GFA0eClqdzq83pOTkWgVRoKoF4uBdwC9
# DATA hU+nhTueTTJQtoKPEm0vYMw9t4WGhPOHFsJpRYtm3gFih8eiTFEMqzo986q1CAmRYNQ/lbFkYgmUEEPMeWtv2Dm1cTXwIXXiDNgj
# DATA uoNOS+IKFuCptIcITLEQrxKEZhkAMWRGTAmoGFBSBgqwIBZLCLGIaAtx3qofdgeHEylxgzEL+u36m+Lr+u0k1PunaJgmEQPLsIb8
# DATA CCcvjf7MwPhsojLhALR4RrgNeZDnQ6ZohBUA0bQ97rYYLQBbw71lfAQTlJggEsQ/9xCQGE8+WEMx3bKL+x5S3u3FWyBgSfNW/PbG
# DATA 1r21+/fr6/F5DhWvPF3IbKTgo/mgvkPetniH1MyQL5bkiDjbHq4btgyYZjRu7AsXDpHNUT+lI0hA8CnEC6DkptD+hVQ/26zWKC02
# DATA FE1WWKfM5tW29LCb2lCJzpjSHnqzKeGdFrJxwQk/EU6Hy99cBFn6mGL1iH5O3xYvP4xEcBzNO3trKJT8JWu33JEpCvZStB+IPM7Z
# DATA ss2N7ZdtWh85sqIwgwm1IIGjz7kbzUwS4/IIW1qFeVq8bWfcHiQH3XG5DpsbxQqy+o3fFpRR6SWCOfYmWjW3GH0PTi0F/QyqLG2Q
# DATA 3CsjZsb5NBAQafZw30HYT6ctxUx3DEOEhZIlIhyOz4TxQl8BFwjEO8G4eMYl2+o+6aF64fzbXrIhwsSWviRx4uJbaO9TPOVfJ1Uu
# DATA 37n7V0SUMGMBDAcdGvZN0Kbm1Bz/Dw1qyLY0SYy2YoXkJd2uZn6yX77U3pBK5CQWXpP3fwbyttW43xJhmzTt2Waugo7TZWrrcHDb
# DATA OhyA6e7tjcfr993DwTeqFrUa9F3y4FEKIFhOpm8p6Xtui30qS42k+3QJXZI7j8ZYdIYtIQ8CPJx1xjTvA08IP0BqFemYQ9Pke83D
# DATA UwoR0HhFQfUhCRvXw1iAzssha6d7H38WpoctM6bg9sbqD+omlZvlWR6j6HFjKp8mUgFFLjolqYYhzHV8qBosVgJd3zUdE1hRhX9a
# DATA B0NMFoQJVnvgD8/JNYGOWi2QYlqtWGY9HifoyCHWH36vrIwPTwDGcBPvqExbYCFtCRlov9UqGm9CfrJWm18paBdHdN7cRA04Aw3j
# DATA L3E+G44mC8plU1pugoWZO+3+0RCQjWsEcozioXaadJANECZdBp2KoShLJEx8VoaWNDO7IeMgMx8i5XnxzbT7/fZet59xH81s2VWA
# DATA N2h6Aag2zbjP6L0ZTzAuJTeCg1n5WfwDT0v9E4Sq4mbaPemxjXXRRZfcRjff+jM4i2+dUL4bciuhta1gqyFXCNCKTqogKqrYobA6
# DATA DmguzbyBb5F5A7+KAeNvODv8HWeCv+OoS3T0cL1EQSbOJADvu1Vx8BN+55HmXzyq2ZV41GlButkQrm7VuSrgFaGLRWxNXVaxgg6r
# DATA ctiyCzPXWEaJGn8CL+LPXkfPTQiVnvTSblHFub+5/lx/rj/Xn+vP9ef6c/25/lx/rj/Xn+vP9ef6c/25/lx/rj/Xn+vP9ef6c/25
# DATA /lx/rj/Xn+vP9ef6c/25/lx/rj/Xn+vP9cf9/G+gw/ZCAKAPAA==
# END_REMNACUST_HELPERS_V1
REMNACUST_INSTALLER_PAYLOAD_V1
if [[ $EUID == 0 ]]; then
    bash "$directory/installer.sh" "$@"
else
    sudo bash "$directory/installer.sh" "$@"
fi
