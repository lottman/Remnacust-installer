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
HELPER_BUNDLE_SHA256='378f7f8c628d19ae745500f4c56f8ad38bd14fd41d45fe236fed96ee75a47d20'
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
# DATA H4sIAAAAAAAC/+y9a3MjyXUgqs/1K2oohQGMQDTeINmixhw2e4ZWN9km2TMac2hsoapAlhpAwVUA2VSbEba1e++N8Mb1L9j7iPsH
# DATA bK91rfVa8l/o/kd7XvkqFEjOyBrHrtW2hgAqK/PkyZPnnSdfHO4fHJ0efO93+a8J//rdLv2Ff+7fVrPdavfVb/J7f9Drfs9vfu87
# DATA +LfMF0EGQ37v3+e/z45e+3vPnx+cHPufHRwdnOy98F+9/vTF4b7/ginD+yLO8iSd+Z26v+3/UTBbBtmt3262e563n85vs+TyauFX
# DATA 92v0m38ST2fBTXAd+z+6Wizm+c6TJ5fJ4mo5aoTp9Emmnv7YO7iOs9t0FvtJ7s/jbJosFnHkL1I/hE79YBb5UZIvsmS0XMQ+tB0F
# DATA i2SKD5M499Kxv7iCFydJGM/y2I/ScDmNZ4u6D8398CqYXSazSz9ZYO+zdOEHk0l6E0cNz/Pl36ssDqajSex5Z1exT2gYj+Ms9T+L
# DATA Z3EWTPxXyxF077+QIaCjwB9ncVwnCCfxeKGHH6eZl6fjxU2QxQR6uriKM/9NMotyH2C9SbM3ed3P53GYjJMQgLn1ozhPLmc8Zehk
# DATA mcVemKaACZgnYPsGkAZzjGGw6XQ5Sxa3fjLjHwIYETqdxQvs18/jDNDjq/EbPCEBLUfY/GmaL/wSAOdZEC4QHobQx6cKLg/gWgRv
# DATA oPlNcOvfpsuMZh+lU4Q4v1I9EbJjgow6afj+p7cA9WyRBfmi7uGL5Sjl8ZLZIp5FjIdLoK0AvsfF8byV8QCHSBVImYTiACaTXmbB
# DATA dHMTOpoi4IhTJAEguiCBVtidWSbEC3aSLHJ/CTjMAXFfXsWA+RgXKniDveIrGnF1fISvZjEQSoYEBkMJkHUkM2+ewdQAA8cPTNpe
# DATA fAPr4ipY4My9K9w/iFEL49Zu4E2wAp9fFfxkl0yS0MPUT8bYJdBTflWr6yFgDmGcXOPLyyzELiMgqgyIa+ZfxgvaOfSidwMLAl+t
# DATA V7GNtep6eHgdEOkDbCFDh53MgE5vPIJTFgg2AsKpu3szS290v1GKfebYM+AX1+RZfB1PcF/k/AoOcR9NwSiLOFwwBRFzyj3eTDdA
# DATA tosYWJJfbdX8IIdFX9BeZhaWzpzpMJTVdg1mAsvtIYTEcxRDuLlKwiv/EpCYE/iT+BLAIVaWE8MUXla3ls6DPp/QhoyS8a0zHkx1
# DATA D/YybJwIGewIpjcGBAIaIyC3WYTkhvRKtFrRlJEwWrxkChO/jpEJ5kBSEW4saL+Is1nADFRvFRxV1qKOqwzfbz1FDzcJ0OYceGOE
# DATA IwE/BYimQPbXQTIJgF3SvmHuEVkrk3rJLEyzeQrsCzfAy2B2azdYoVX831UcZLD5YRsAWrwYOlhmwSV8HTFqsjhfThY4cYszQuef
# DATA AyuHCdULHNHsbYA8wvV0WWRe5wXkbgFJt/4YZsXrhHMcpctFQ4uDNXKAZRXi+A0tCa9lAgMKjmkyk3hBgBOuuYMghG2R46bANopt
# DATA I2nCsD5OCCCbxEHOkiv37K25SK2uGt9AZmlO4wgfWC+WOUQ8hMh8CdSMmCQ0xWZaNhhMDbkhB08A01IKlucQWe6fLRPAMz3jpUOy
# DATA QTZdEFsACRJuEilmYrGjsQuIwm+2nM0Et5nCjEfbgl8BJsGdAyxn2AZIFihZlmHJ0nN13eqwLl4gzQBHvF4J0jx3V5fNvrqmggQG
# DATA 3rsPeNzlMz+dRDB1EdGgT8CaoCyA9vevJ1IWjZxf8S7h5iCYgtyRKQBXOp1jOz9PprBUmX+ZBpOcMAJUkeQwU4AM3gaGYSAhVUkj
# DATA WuagYHr1gtUr+X4V5B4TLG5gZPPrXxRmqfYOvEYj4iouQfijqDLanJA3MKEwQUkAL+Us+oE3JgtiY8iFkLlCDxZ/VbuPsR6yJjVO
# DATA UffDTg9OXp76e0fP/P3jo2eHZ4fHR6ee12z4z4DTzrhjaLZxZnH5DRb2tMRqdh01vwc3IPamdeQNYMc5iPs4APi12NmcJCD+J8GN
# DATA iLdgPqf9WVAhPaVC4i6Fxc7jaYLoWIa4saZB/kZAj0GxJdZuQ47MWI9IXJy2oOA74jUg5ugpyH3/IIChpAmrv1EEW5pWO/c3QORt
# DATA QKsNeSHONwj1G7hqoAKAGNogFjtCSRQlsMOXMH9UEtLsMpglPw8Uws9Sf4MFInTBkDGSlDEwzkDQoboWBXNS5fHLHGSHWgh8x0N5
# DATA Bww9vyIeQQyIRYcS8EY01wW7gHGWIMLMkS/MvPgtaMX0HjMQSw4RcIAK2bGBAG5t8A2ByQPZNkmQweMrCDx/2hgFLJw2aGC7FWkA
# DATA GyFI8Qxa4C8bgog4EXBBtM30iLLQVufUtyeKjDwWBAOTnQeXIJxXcRwRgZDCxWYHiCgWCyKcPBtzN+lyErHSilpPBGw+XADJAhRK
# DATA e0ng6yRR2gIszBhXgnQTITWkctif2MKsD2yCuh+/DWNY5PhtHC4XYsPhrvaQoYEGheQj6hOLX1C5rwNWinG9Xsk8kQhAJZksgS1q
# DATA TuE5nKJKk02NDLbZBujKSsJr1UdEDfN+1g9RcKLuAKoLGDykldNSoV11DSwFZWUOdsNkIusAGLqOi4SO+xN3OtLO3JoAcYR4hoNL
# DATA xx6SPfaqDIc006o8mwWofMViV5F5p4zJgFRH6DNLl5dXwP81RkUk83qDDPDBdJvl41gkNiuxYkgz/IAXlmR6lOuYu6cfxgHIcMD1
# DATA fBLcAqvYm+OksgSX6QVpyUcpmJ3AMpT6EL9dIHHQfMlqkIULeLwZ8hPCN3Q0TWbwDUjsOiHp7I3jYKHNJ1Tt9ciwuwNrbENqMxpf
# DATA q/jeAhaIBbvgKFiIekHTBvmaoWF6S3JHcRy/KsQqdGFPQl5IxN4TFSdSFphiqzmxSMYp9UH9GnasBAlDegWGEsqhBEQtL4uvHCGG
# DATA bR+O0e6z1gHkaE5WQQDD5sQzaZKosgUkXWCd58SMjXwJPNityzqb1YxxWBg0J5m5UE/TOF7kPH6YwdOMFZxWwz9lNW4fNCGR5huW
# DATA ZrfBxrfDhljgo10NnA0eTx3eTk4M3o72JqVtkCxQDB2PfhYT18buza6apbNNUctUp4HFbE8XATKsyD9U6DIvWyjkfchMOKFnYBMm
# DATA YRJMvFz1EKESwVpZgFsyvQQZh+qzNMj9URrBPkpX7RY9UK60dMYBYh+3e7hEBU5MtikiYQLW9xJMJdRZYzEAc7LdYF+Q9RNMU2hn
# DATA WWA4aeKnwlZUF2p9Tm9zXN8XySgLkJFtsDQUTmyUBtmbWmSILPW0LKVWSEKg9KWTWCi+GtQQdfJ2pFAwg0UBfiBrA9wtfBNcMmN/
# DATA GfwMULAPTCqdadce65HCi4wKAANQc89qTnt7VGPlHah8xnoVs1NlBmiAxd8GiFwZF7c8kBno0yzCAn+VbGi5GDjQIHRbkUP5ihBR
# DATA BgTJD2PyIB6Amve8jQIUG0I0uNVSGPQtwCWEChsDm6JmBgwHkBmql7zqGzD/4wky9lkEzCOnNWbUgCoKUk7hQFmHYqzhCnBjr5og
# DATA GdzWUArzBJlhu1QBNlleZ00Eh08mccZ0yPYd6KnGRcjtYA+ZLct7DRjAwryHfeLmFvrcT4E15POUPSHMYBxGkrg9EkkJiiYTr2hc
# DATA zuJYOR1JdV/EiGHYrJOJkM6YoTQzJeZcI7DIrLUGI4dWart1eKJM7oRN4JDzBXlKyDeaTqBZijad1hQcz8YC1LKYyVztONVtJfeK
# DATA m5VQyhOZbM6X2Rx7XqQpK9zyAG1a48ZBZ6jyyCnKVa4TS8kErAJFIDLZ5HZBxj3pmZfdTcnQwqyeI3m+DXBT1P2ydfS0wLfUB22U
# DATA +eNkQnpUnoYoxyPerLKa/FDcnYJ29i/Gxa3FXusIhJegjcMMt7Ngyn4Rb5LM3iDPXo40apQuoHX/tV58cXrUPSVER+izXyRT1D2i
# DATA YBEoL4kYpmTCMimMwUIFS2lxE8czRrJnw2B57AG7uYNe3h5lWCUadyhIq/nKk5rlHnpds1htAj9YLlIAWKbHltfqyM5wHg93HyTu
# DATA Ni1yPO3EzIOpnlW74X8a5MCRXmnjA43FPbD+2KvrX1KsICpRl4gY1WOlsqEfAWXMisf3lfKFIpopJAEzuE7ZPFGaG9PTAsnPs/wQ
# DATA 2HwaL5RfRY0fv0X7JkEtNQBNAR0Y5I9ezibJNME+XD+x4imr1p2YoGCegK7O66H8X2gTGVuRzFL5Tv5TCxySfezplZ7YlzUjPyMJ
# DATA FBR08CFfJAuwCVjzNp0X5wdiepbegAl8yc7vzJM1QT9vkHAgQDuKcV9cBxOWyrlB6ejWtf5geb8CkxJVYrRt6oQW0frZeHWAyk0M
# DATA AUxYDL+wIq3tVtthBOJughpRICuhQncE4Q36mSRMhH4EIBkK4yhoREEvDC4+mlxTWJ4iwTD3xRDlVXAtfsopG2uu7grWw2SZwzJM
# DATA 2K4AuIiPK38oRV+Q0wE/TCbMb7Gd8X8iMxbHkEWnKkyDHsBbwoWn6D8vGgy4HbVJR64V5FZZwjqZyAXGsCfmHzEsvW5EGSRtrpba
# DATA Ke4AWVg0T6bqT5c5CjlcGRsTsCFogUbxVTAZ12V300/sa0jQTcveQASlTtuY5kZTB0RcJSNyYQDaacMoQ569YBw686hHPY04MhMH
# DATA ysnFH52QT57X6yqZs+CBNxsY+1ZYE5cG9M7kHiZZuJyi3o8avRPeRgpBDV18nrFDocRcYN7orfT9U1IQxUnqRrGfoqeFREir6SFh
# DATA UVQBEI6BtzzIbgG8TgM5CEbC8P3XHDRi4/uEt+pzRM0eyKfNfQL4GtVH6PMFbcSj1Fk2FJ1AHCOUy6DZRlrMo4Y0HsfsAYDhrmbp
# DATA JL1E8QEWZEAhBoMfy+0D290fLycgvSdEMTDZS9kX0h4NH1C6Wi0ldL48fHVsMYxFBnY/9BmB8crhnnbTfwYomI7g9db2dh93k6f8
# DATA 3+RiVcShiDRGdxCjKHSQAEOiFFdz0MFh3ljEDVwOWecoa4BowKlKNBCWi6wHIPpRApKjOIiDMV+N5rtuEQ7N2K+itcdoZzYKSmoW
# DATA JkQqwohLhCIRL8pmVFtBDy1uTRaA7NTLw0mQTGkmFKBfiKAi8eWbNAVAsONst00qsgFZA4ef4xlyVTIYgZWjqm0rtKSL1HmbEzdN
# DATA MqYx2K0VQabMTGNzZcm8cmzC2nUbvtmvX6hkkn12mBmpIytbyDZRkxKJXMkdBYYFio6fJhxNQ8TBNkmW03LWPMvnYNany3xCuS6e
# DATA 5aaCXyTGgzQdoxdeUmLudWY99d7E8RxXC73XuFn5d2YsWulz1SRUeGa3HnpJlEJyrSMukdjpGEzKlNItjGdgAhVMRtE9AAj+ghFY
# DATA qCFH3wA9yqf2lMC4pI0DhpqJH6zxcUGrVHmqXT+3XkZOgcBBKCEDKWqWymcUPwap9pKg6uCpLYD9UOAfdt98niKzy4wbUJIMOLyE
# DATA qu04Rv23Z5PZS6XJiQ4seVQl9GZ771eUUtEtim4vbVUnohU6L4l3Rbm8bHpVjCH2tEKgFrVbRqsStIol8DKW/AwjuHY8L6iRksr+
# DATA PBTrISDq1nIdlpIioVmQ5CXisQE6YPcPhhavMfckwowCzxt9qzEoA8yEKctMBd4DtiRmyue2ghtvoFRgsfLIEyTQ55KtYB6gkaOQ
# DATA iou1sWZrbMDEwhrrmTgnpZUS8we2lmmL1vKnrUbrJMaHvkBo43OMHkYDmk/zPM5VUDYwUS3r5RuQweztxkA5b+y6vcsKolvzAA8Q
# DATA RSgDZkvEVFf8gCC1hYEYV5JvRbZkHZblMsiiCUbQUVtG7/YVbgd0mJMjMI6KhgdH4GdpwX6y8aasTKOQ3QS37D20vCqg5oNJkiBx
# DATA sXy1OpSUKcrCymMAlrmysPiInVJRzT+0hN1VkN8TDAHMEM9hnZfDE97asMhTxIX4gRzRUxzF9hwTubMdpEbw147AkpajDdpLQCYK
# DATA ac2klZOHnJ15Wra7Og9TB+NY4UmiYlE8x6y+2UIFrl0nESf4gHY949ANKTpOgpKjmBBXdnsAwEbkb1cRS+V0YfVgitEOlALab15H
# DATA ww5NUgwTX6eT5VTyQPJFillH+MwJDyrxbYV7Z95GcHmJZItx1ERBalBEk1/kTuaSEtMCuafcm6xKkWDkLBIAwFF00pX+K5Kq6I1i
# DATA 2OyIEvFNmQi7GKdscmA4aEamVdnyUcQc/l/NyHgcw2DJKXhm4yGHsSW+iUYa+a46Asrp25LwCNQLEYLPYWlKJaDryihx5Wq5xazG
# DATA M3IrBx6LiO+tFV9WgG0K2xDoZhMz3IiblfqrCoMVVRCmpVlsxCGwGBGE+3qsgoObRDkYJyAzSK+i4NrVbU66KkvzhVc1HmPraQld
# DATA 1uqS5BPMEp0x55U735K3rFcEfrTM2KuleubOvBD4UjrlyD3RJ3lLVTodcRnO+GRB/G82x8C7ydCSnrFuVveJh7MOBtIThDzuB0w0
# DATA vI2DjB2nVpPcs3xASr2bs7whQgbjnTBhqX3s3GHHAoEPQh9DKhg5EGNPyV0RtirtzcKMxA4p79QzSu193lKWyfYicPIBQyHazVqX
# DATA X718vT1GrP/o9a6rOCTpziB3pylH2sVLA9soT2eSyMHBZTUW2jF25CDJPeNp0kopUQxm2ZpUOlHM11EzKrsraYQB6n+i+LNOJTRq
# DATA cUbXmrOXR/IjrIVx6QyhsrMUywBTWpXKuSVjMFcuG3bBpmEY5KQvsdmH4WmMCaDxjr+RluQpb62Vph2Vg8wyT28Gbat58nSkVLX+
# DATA iDWWNRt3JLYObUleB0EzxzfI6w0aBaC/eomWP20VpgzGeY0VPMaW8fe6CZLlCyq2Cvv+g1uVoGJ+5IFphb3xMmMfG680u2i1BiMq
# DATA uG/ZkA/SU8GatNBCyRQcrCUIKHQ3L2F7+Qo91teSiSc5cbw9dQamkHGVPSu8n4lHIYqNN+S25nF+KzOn3Ea1JDlZ3mJLHrJJiwZI
# DATA MvNCYJSWNxVkPuhfWrBbM8sD6vFGJdqOEw6seWs2wImj0N+YTFxQaHNKFSl/tS60jhAqV6B9Msa25dxMdGDliqWbiG6OFMpx2Nyx
# DATA y1DziNfugiX5z+ZxnG0u0k38y4lQOvVNYZPOAiQztq45OBZTigXjqSQ2XBYvc31lGSZXM2ccE0OX5ZDYrU44pl0gDg6xUK1tHskp
# DATA AtTFie8DkVhuOQss1MjRbW+7BhKJSeAUtU+hfNMgyTtBaOBdehuOdEA3cuMLK0xMJ+KggxqtHJRtGwSIJTEpay5fTlmZpybKoNCZ
# DATA Pt4Cz3zRnGEpyCRF2yeGPWMnjWC2iS3zVGOQc8EUpGHdS5FY4TlYsJEK5uRGSqkIqg78kuCccG/mDAT5aNEAh02O2X+YMIfKOLyH
# DATA GmUyk33FyYJqWsxKipOte1G6HC3Gywnn5xtfPCxMOrlmLI+Da06xJ40gIOb4vJBDpLUHLVYoW8lKMkLzou5vOIhyMom9xe2c9LWU
# DATA M8iAuHQqDRBnOAl48yvYfdfIV1HUpZzhi4uD+zwJ2hgBnXkzSSeFph4YwUsFJS9R/Bad2ySdiJjn7CEHwOkwi5x8QcAwy0ardKVo
# DATA L0CuFsvqg8xx3H6LgDJvPCPLURhHS9RoGVXoYdUDMLjLGXVNMhx/gfEkVY8886QFII2R24+dTbEk71mneGgunrdxyLkrbIYeEm+i
# DATA zypFxt5gVn7cFCaVRnkdKSOMI3SX1zEH4CrNJEPbfxPfMnKZ1SWmb8VaCcGSPEOmOufMrJ5+yEt8CCofzQEQuY9XcrSGDpXl6/Wv
# DATA 2AEPvS1evsRUvbgoTCT4Bjb6ElnBckYcVFRT5+QGMyxPcUg80ZZy6h4sFwYfmAmwK4bnxekpFOobxWRMu1ESpJsRpnrgQS1YvcOx
# DATA E1iarTBJ23GpmL1YWzgYB7rsvJSxHMZjE8zGrcmOsbTxMFyitZR7OqzHoi9QQ1m7UHInxrZvEbs0dOk5a4nJHZJPbMk1raJJhtE8
# DATA XizxkKvSKz22Wilpo1rqKHQhzEklhG+gxf5cEm3XaHw8b9cbrJBKDrpRbNudnpxGW7fD8MDrcqGOlhkfsPamkN/ES/DELgs1XOtZ
# DATA yiFRS7eDtxd0UJWDJajE3do7q0CRckiKtWcH45S6phOubBelR1QnHbLcODl+WZPUHRt6y+JZN/HVDLXAK3ShdpjdnTKsUTOkJGwV
# DATA VSFyXs7RJctZAhIXof1qtozGQmZNRJ8YFKqqCyF5K8jRtJw81CmKCG2+BJ7S8EWBj2JyStxcxbOVAA0yqXgy1ikFKsgXIR+LOSmI
# DATA 5JQ5HmdpaWoggOU6SSeIDp7ccsIpa8isF2mI2X1jEcMmqywIszTP7Y4oWeGefcAcYe0qK62XnF52LLB04/ApHHpZ+yjUkTpPHdMH
# DATA vNFZZYku+IV82fXJsl4xdUzsThpdWX/AnokXogoI2sgNAgxoAjlGFLGcYXCBAtHoBJRUALGeAFeDhr9n4hpnMTssN6zfTKgADz1l
# DATA sZ1+gtQtecIr7kMdcRndqpwUPkHAR9oo124W8wGXLFbCzgSmGl45EHJyTGI3EqVRKQQcRVIBBFIdgQtw9gQf5cJcKba3QVXmoyN2
# DATA krbtVHLyEjwlSDlkw362lfM9mNdFhnRQCrvHXmWVnW1nj+poJrvf8InsPVLfTWTGU4w8VedzuW8O+pRgQVUEuERFhJP2vZVUCUwg
# DATA Y8Gjpl0+gzWpIexKKksSwUkEckCdD14A25ymkjhSPoiK8QYLOY6D7I1cNBjkZqR55PCvrqERQZ3ya5l8VYnEpDcCBryHRhtYTmiN
# DATA s8VxoyZYyHBu1EySHDlJvDXgI4cQZliX+Kp4OMhGcqM9buYZheFUaQLyuJZmQZjRKHtpgUtIZy9U6pcqeZHiuSHFbW3i5kMmkgSG
# DATA OR0AZwl4eg0pM15UZSOCDERXdMyXks1o4VTftXuZhJuuQ484sPBMknLIclSJCBgzwjgSHQpJlNKg/Uoqhbcs3J/7rR4xz1a/OPZT
# DATA 1CfR0X+ij1GSaZJda0FlDqpYLmAOX+m0D7DQCD1A7dq1n2uF3+TbZcoHuBKv9CReqSKajGYOcaFuEbAhnSwY4rCGW1xneAE9aJvK
# DATA kbCwYpfJTButhjKhE3NylJ+VmTBks2n4R3h+NHtD/NKzsHFDR9Byy8unnSoMQKBLmDD4UQ0WQBZTzqKxk4LEHy6s8kdQ/Zdgyh84
# DATA +J1mFsa1ra2A5AHiGibITRhpGMBAIipkjGVgkuB0OENPzAhy10+BhvApj1w3Tdk8FH2OcJHzeGObgjAoPJ05qWIGcsoOsEEPFp5B
# DATA 8K2b3YA8Nnem51fVqdDCUgFPrPFO4oo05DHAowTLqYhdAsPStgtqJGoMlM9n2ojU4ySY0j71oVhQbFLKv/ZYOJVOWLLamT8VUrGK
# DATA GRYkadGRABoZcqQNcYh7OpWRlBKcsewptPVVxEVnjRrXthKJbhpbRHlsYqIomZxwijjbKIFs87J0G0usrs3cCti0Uyoi6IyrEzGs
# DATA VuQjoz6mM1KoUazUf9LwebpD3+qQ9IGyIgR8FMPJ57UVNktul4kEQ4buzK1QtX3q06pW5carKWWrBGq0syj7Ol/CFruWhJV18Bt/
# DATA AgHLqmla4nZZp8vTbD1SqUmm63QynZJlH72pUwoFIIDwLw6AFbJ1axvwZpDXydATYsJoXUj05K0EHRzlVrTyvZUEJGvvpMXdVFdK
# DATA kKRaS0jVHAy1kn2UnqRLYyCHWyiV2ajtTz221pE87UiDTFYsfhAFAO1Wg8yJZMZ+A5MFQeem9BkHUx+osGZy3JjGR7GWg+qrKWg1
# DATA tQ3tV1QoYR7AmKyTDmyM69E8GY2rpV2niViElBfmngdaCPixXV7JLuGhdrod4ycWsrDqjKwe3YnZD4LupwCeza8cdtVCB8XnVkoU
# DATA qdqY0cdlwMhILlXpFqK3Zp4u1cZxTcuVXFTYfPLjkBeADdWap5VGDtKK55acXmBYTEr1PucMENjs42TmotA9iGLOqyK9BnzEvW5y
# DATA jKRzTzrHwkW0rXHjjCVWyG0NOoAJUXECSychzy+WKeNDrf2mH5GWMl7IOtAJAiHPl2CFpoRz58jMo1DoWSi0ZrQyIfUGzSOJc2sm
# DATA 3sMzkYpOCWsD4yTD/I9kGmvDwQg04TDQ9Vp6UWc+WcOsGZvLK4JrUuXDpYT8TK8aux0bu57kSwA4c23iMlDofjN8AZ+t7C7X2aId
# DATA b2Y/Ir709kLnrNSJQI2JLCiNCJUGoQegaeJcVvcxy1kbGuqLfGZ67EhSGRb2QlvrX7eOaPl/BroSWZCprluBlYOccoUq8m80QCcX
# DATA F/UXz9tukHduTsdsMK9RVE0J7H3OZ6+cFH+VO2iHLYKQSzgUzkSBYOS0DwUkWgZ4Gs1OErHO6O3NQuCWASck6/odqyl35GkndVji
# DATA A4EKPQFMKjv+gUC0Z4El8GARIWLtmjKUcR9oHFnHi1GZoCimUwbHTrNF/sx70U20LZMbnD1dOCwYyzlhtvi4AIy164WJy6mykkVw
# DATA a3ehw0zXfOEjcozklWOQTGyiR4iYMjhY2fFc/oaSXVEr3lPSThqI4vwsvQFaxoKhQGQqtQReoRJJmt+sORfkRjsceaq4U26psqs2
# DATA ojYa6nJUtK71A/YFy4pw4REaM19yiIB0LQep7j5Al7AUUcGQgTqiw2cHE8LY6NY9jWPpi6bK1d7M30AfG5pHJiqzwZq9HafRkSAe
# DATA hQ8TctkluywUq1smsoobZUI2Vsz5pmAMqjaU38WKxmof0zi7ZJqxa04RV1u3UTkrmjN4VR7UzF+dnaR0c+iGEA2Cwp4rsl5rgW3G
# DATA wTkfmJqqG2C2DG5Ow8VVLj3HQDj8fVvBQ2xxRCf92HFCgUewFoA1R2wILCeRR54yo15hqDJJl5R6zxoWqMqTJcIlp+mKZwXWhs/s
# DATA KWhiXQMTKjBe8TklsS8K1UblcJoW7/F4jAlOBSVZ7GnkOCWGUq6iYXIcTscjCwfGUcjTqex1arNTsEBMP88e3+xWrAecpbfBROJX
# DATA qZWexmeNDCzegwfXjV6hZ4w1EHB3Y0oXU6ubQEvhnk0+rserT9mb9J2CMXjwcYluEAxqXSpT3bPUcmlsGHVkIhR1lkbAUjiLpW4y
# DATA BanqcTDhjYiYybTnyi5NhuOYNCQ6O9FqNfxXNHauip7N2EOYZhsqCaagIOJu0t5WyoMvOwjjCmarNJpTvUQ9hpHo0BULG0922jI3
# DATA lfFM8r9KGBAwYR/aUOvyb3JqwmlnSrPYCJfYEfI152cPhE0cWdUhJrZzWXdcN+lDE4xjYcFKUWtgXVB0slKvfq0r+YDl2yhQZ601
# DATA Kdegus1QtdXHlb3VpOJxkSzI8cdneCVYVURJ3UOvi6h/KlLMU10LEoWDqAxVQTVSu77s0GnJ2LyXPdttShMyxUXqsozpZMOUHTNp
# DATA DspJ6skS5epUNh2wouI7iDR2yeXURKeSOu4ACgI4MvOADyEamC2lKyDPhT4Wj1X3skmE9Z00t9nkCi6OYW0xfJcE11AgKhQel1qg
# DATA /ChcSdngnBFOu5u3tilCwtUS7lFDeHSZ9jqyQDeVOqWIOdLMOqhOtBJR5FvacKfI7GF2q1wgHjSNxffEofBkwb41OUOFgfpUDBUu
# DATA cEqZQFTigaxYCmVWdeGzmep5RfOlWunmHR7vOp4FfPiQypQvxWPPLezKhzVkMqm/Qau8IanbBccIJxqwRqHLM0p9cM70XjPblXkp
# DATA wrCPWlO/q9lGBXUVC3sAzHTebcL69mwFUD6RtTY91FYRVOkCN22X3PmerpBNtaExd1Gd3I0ePIKj88QDz5Ts1YMUjgdowUwRf7e4
# DATA LzsSvIUOcaLj00o/VYeh1swV5oAexdQkJptkUQzSXbKREWOdSrZHKDVEUGSV+abTHS45sDGc5LavRVfQqnb0CHWbF3mP4EWrYX0K
# DATA 6UdCJ7QlJraJpO0fk1qPVfd+UiQWVT5P+18kOqLLxUhlURQJytQvkJYvlTmspGFvxXUtBTdZ51KeFQaMD8mVnSP03DdZ7mjj1E69
# DATA SPDoIggYTqJmTUUFLj3pwJwxE/8K6q5MDpMkvo5NUgTtOSxAneXLgBOjWE2GSc5ip0QnCtWJm9qGASheZuZr1ml12xQmSw2zOJfK
# DATA toIWYvPWV4xkOmpN0b8yHkTqgJ2fG+diqpaVdNFqmS52o/JtNWxKVHg6UIFzVTXnbMtoxXaeldAIJeAz+CgNHBc1E7I4d7BYlDkL
# DATA 4g7B6h45uimerI/fk4q6V0QLDLSBdTGyhIRJmt3SCdCyQm0cfeOSczA3K5OHM7Prug5JXjRXWJfOTYkpUxGANQJj2BRShbTOYtKB
# DATA 3JTQ9VaHVenIlHgtGsTisSGV1Ri9KJIMcerQnpXUKBE+T2JII9QbJZHTHPkjf5i6d4EBNAkgJADnwe2Uco5SEy6QEZy6CVIyRflQ
# DATA pVTdLSfGC0spVIqzxyv2zTpZXRXR1mzaOFeZiyh/3MreUM7VOh33scmnyOypQuYqT3BPrTnsTCeySipNlfPYklhugBDrPM1VbeAa
# DATA Cw4MMgAcdPyPEy1nUdnQeoNKnnkuSoc6jpwrfkgx15LtK4EShC0mj0DEVQmEQA1T8/QhSxcnWNde6LZu/OrtLf9lkMFqtZvNAWf7
# DATA XOnSppZzT5+ToMJm2VLH7sR4tpJnyBzGNMSE6gOKMWluuhhrl4xTzVrSR4CvacV4FLv5i9qxbscv1TSp1FKr3fCPUv90CdoFNYS1
# DATA PqbKYhX/OV/zwVpboe4cOyMiqZjlV5U9SGXVllSxhEMVls5oAK2pbDJMYYiSUKfEqyHKgmm3qtIaIBGFLI6rfUDr39VhBPT42CzG
# DATA Fex5Kgf41QGuPJkuJ4tgFnOhHM6YW6kU5TgAVDkPdS4LfRI0dfOaiJUVz7vt6BEAgbsHVLCj6BRS3BBRS446E+VW59coik4aLljw
# DATA WPZDWW6k+OiDjFrPsXYrvAWsZWqJeq+QECnnQ+RqJvb5abSNUtL6UufyBAdL2uSmUMI4w+3LOZIqY8w9tGVq7LQ6DbzjK4X5HYmO
# DATA fWgqjT/FXGujda6/RuXb5ugJ3k0aoqeRQtSxcmKE0xisquFs3eqbdDxdTsOqfp/RBCfmLOpqsXTK/qMhZSRPn8kkW80qv16jEx30
# DATA kC/ysuI364ppagGm5sHKnfJ0O9eOlB4zffiYtLGgSN3Thaz1IfgAZJQu3yWnSgNd1EKf4pbri6RQSykwzIjtOrbrz71L9NU+2K4v
# DATA 3vCsizfWXJGiEoqs64giR/PmjA/lcdC+hm9LkNrQKRakmb0RaYllSlZiZEpTcu7hkDzm0ntG1t3ww2cM2WzwTFEUUwbXrn5RuMlC
# DATA jkyV56hT9od9fsMp/0E5Yfpc5WrBFpV4beaqD11Q0QJdvIU0dDr3a+dOqT31CBQgT+oiT4IVgpe/cC66chxuOFeUp0BuUujgOVhy
# DATA kZwVC0zZtUz6ksu6rJttxI/3mLuXmJ1jbBBRBn+ppiOgwO7OIwSg/0CqFGLhqHmSJfo4tqSvmkuKELMILGeV4gsRHhvCa6w8uaGF
# DATA hgCaBU1jKjobyLdspkOWisIAPVwGlnRTpIslzB/JQ7WYLbGaok4X9PQ5Akn/VcaGzhfnF9wje+UI8woI25DdjwdejD+dtSZRvRZm
# DATA vxE0nD1P7MnyIa65MkhcOioZTwHqaUAzVZnOgcB3LlxaFGnIMzS0mlSpLUNG1611txIPrwyKB8nJZCCGV6kKgam+yM2pwfTKwLRI
# DATA nXVJG8yVxQTaeXvL9/HBk0jddTdeYrEmr3iX3MN7AXuSYxt1XUzl7W0lF9edm0DohusNyuw0IisSpNQsxgv1rt5QHiajvrygpVUK
# DATA vp4JIvZS/HN2zi3VhJLsbc8+82GVageBar9hqacFJR1PqUtCfFqSM0X6qNxNp6Q/TUpdNEkkDjqzQ57I/noNfTiASepLOR6ATO/z
# DATA g5MD//DUPzr2v9w7Odk7OvvKf3584sMD/9XJ8Wcney/r/tkxfT/46dnB0Zn/6uDk5eHZ2cEz/9OvvL1Xr14c7u99+uLAf7H3Jd4L
# DATA 9dP9g1dn/pefHxz5x9j9l4enB/7p2R6+cHjkf3lyeHZ49Bl1uH/86quTw88+P/M+P37x7OCErt96AqPTi/6rvZOzw4NThOOLw2cH
# DATA Nkz+xt4pgL3hf3l49vnx6zMNvHf8HDr5yv/J4dGzun9wSB0d/PTVycHpKQAAfR++BIgP4OHh0f6L188Alrr/KfRwdHzmvziEmUGz
# DATA s+M6oka1Vb0jMND/y4OT/c/h696nhy8OAV94Z9jzw7MjGIJwt8eQ779+sXfivXp98ur49ACFKaIQOgGEnxye/sSHGQhi//j1nu4I
# DATA sAt9vNw72j/Asaw5e7BMOF3/q+PXKC1g3i+eOUhBRB34zw6eH+yfHX5xUMeWMMzp65cHgu/TM+jU23vxwj862Ad4906+8k8PTr44
# DATA 3Cc8nBy82js8QSztH5+cYC/HR0hC/QYfPdABtRcq3x3ZxRFSz8EXSBuvj14gFk4O/vg1zBMpxHcpBPve++zkgJBs0YP35SEAhSun
# DATA icJnoqjTK/DAEMVXQF7H/svjZ4fPcUmEaPaPj744+OrUszECODbkuvfpMSLlUwDkkOABCBBDuGbP9l7ufXZwalEFjunJpcd1//TV
# DATA wf4hfoDnQIuw+C8YTUenMFdcVvhBOvH3YH2xByRMXkPvNWwCJL4jRTQwNv5mA1s1Y68SpP/i+BSpz3u2d7bnE8Tw99MDbH1ycASI
# DATA ov21t7//+gT2GrbANwCa09ew+w6PeDVwvrS9D0+eeWqDEc0+3zt88fqkSHQ48jGgELsk4rNWgluc1uoeLr5/+ByG2v9cls13tvFX
# DATA /uewFJ8eQLO9Z18c0laUcQDIQ8EJzI56EDwi5Q0abEDi5R+a+k5XjigZqRU5rE6fhMJmE4eEzZENXbiF87TFCTGKRfuZpFjQgg8v
# DATA cVVlyY0XzssH5DjB3EPlML5hK2hJ5h4ZN6wdS0/BjTo8hHVKJymf+cXDTW/pNojcQ7/pKE8nWCWBikaz8oEqd3KdTCzYS/xyjtmr
# DATA kpGdM2HmMIqLCHOsPS8UItMpEVjVAcS8W9gWyI+Ws/QGxc/5Wqo9wgBn/p2pUwdfoRQ7AnVU+s91+FGuJpKbI+f2HQxcSZtunJLw
# DATA mgB5SYdWcxDFqQTvlnnhkHBdwmr5gotJYYbnFYVjdKawhFSThedeSctKTqzuJeeLMaxrl63bp3VwMjdnEc4klbCOGfeB+JKNXqpO
# DATA xWm9XqWOHpJJlAdjnBjCq9+e6otFF3IEhzLOrNMXfOkMxitVDfbJrUfKlDjDreKPbr1l6om6yK/IGURKtSqiRzbORmiurpywEYtX
# DATA Hs5T8m2wk0oVPBovdVFbnM0YtU3AyY8QkfSuKpdnzb2S00ky6XaUJfEYA2+Brh0lsZXGjwsXzf8Ii/v92Pd/RK+n6hTmj9HES3LV
# DATA PcFhL/COvmXaWdZk4Tu3MnvJojz4/BhNN8gfr4jXlUmyYvCbfJvMq7pHhWurFkpjdd5mevqmrSsMRKlDWsrshO0DK8fmulK0kP8r
# DATA ZeupfT8x96Oc5IbdjL2ivgS4XKcu+UZdOo3jxxk/coc93ZuOpq7KCrQpV6e3u4mWD/btOfXfDBbZmAOKxqyY2P/R1WIxz3eePLm5
# DATA uWlczpaNNLt8ojKBnvyYjvDlZAg4FWiw1gtzRwqS8LXkVLAfXcJZOsOSXnjBSTDHpCaYm87PsOoxhoG5aJEh5duO73FTevpOx1uD
# DATA KC7l7V43nyyUdGQZokvH8K3enJ2pKt6Xe8Ezm/Kgj3ikQh1M5XjHjLnXiV3VqkJx4G+oq7zIZcbn5OIgyjUMHGMEJn4dezoKFukE
# DATA cb6ChwvK3+aWN1zKe0qBObrpSZtyJHlJwVA7YRQvFpL1ZM7rqguYnhIN6OMHHWVY6gBrscjcVwWkIxoJUzEgLr3FzBLxZJubEtT9
# DATA fnFWo6w6tP1ga/L1axSBxGpQXA1NcUOjC22YdArranfrRpDnOrfBpU8keud6SdZk8AexOPU+ohugARPeg7vhe7//9z/JP7BBDvcP
# DATA GtPodzhGE/71u136C/+Kf1vdTkt9lt8H7e7ge37zu0DAEpUrGPLf6fp/399bOJen66NYnncST2cBxoLkhDYfdeYiouwOnaSLBfBe
# DATA zOaexRM5BxahnKZsN/KBUy83pF3OIqlxRbxks9NobmIY86k566K0ZL40l0pOsAojV3bIzZYNClz8NGNx9UZXzkJRtZxLqtpLGKLd
# DATA aGpvn5xSw/75fRgbVVNQBhd0GZDpI72ZgWW+f3CEisqnoLBhDnY6CU/O9pX6TShRZe7DW1OSTwHNQTSA2eS0fHn2/NWLpxIEoaxI
# DATA kPyAuCczdQfmZSau5DNMQtnkJBQ9CpptdJOEupqK7vJBTKtFA9nzWs2fAd3xFbO+BM1hOWoAEp9kak2ejILwDXRev78VLCQm9D7U
# DATA bEaFRUua/PTsxekTXK5NRIfEYvB8D92KSc5dLMHPZCOHbu4dyX53k96tbjWajWZNoVoRWAPsq9zQFy3q/oFVfsEhOaaBGE2Xfyf7
# DATA H++lxASqRviz/N+G/7ebvcHA5f+tZrvd+z3//y7+PfnYP1lSSUBV3BysSk6hINYE9h7Vkj3mCyh1/Y+rAEzcHIv+ou8qxONddMAA
# DATA WOvHT7wK+mX4XFblKSUkL/xx7u8qPblaQVaxM84rNfU4zG7noH0Wm/DPptk7/1WW5NNgf8L1Wfibf2e/+ARM5SegxhI/GoJVj4Xz
# DATA nvzhnJo+CelN02M0gner1Zq/+2P/nefDP0zu5U/4j1vJDenQ9Igid1Ue+JMG9yph508a3PsnDTBvkkW10qjUzpsX/ief+M2a/+Nd
# DATA f+B/YnWN/4IomIPlsUNusOoj5yAvbc4vK7UGQ/LqslZ1exbgxXV4usC0tR1KEQaboBHPrhvoYf507/Rg+PrkBRbHeLvjt+v39HEG
# DATA lka6XLzES/vyHb/VHMJ2BUMDxGPhUYcfOX3d1WH1wKyJpwHPFkatrgOn1shjtPpeBWiANcCAqlb43UoN0Vlhd1/Fv6uZUe78HWL/
# DATA dBP7U/2zODRn5IY0xFOVNa1xyzuwsxegZBgkoll9Q68dZFmaVSvPhFnKqbyJKpGL1RjwWkbaOre+PY+K6t27q1WR5qhA8v5VHL6h
# DATA TiVfOech/Hd33pMnrJwokcUB8Mg//eMXpjIfGPdUYCLgXFI6CkI5zlwpR9c2gc5UiJXVFngpzUB/OqaCe+TABHMeaxkneBEOlXbm
# DATA vU0C0dSXf4p94emYCO+v9eVKLX+aiMrCmVacBg12uVxtowulNGS3mWFeqjdxUzHSK+1mu9/cbrXazQ6QzzDOgmEwQbt+qHMqh1RK
# DATA vrJjrZPAQkjNl9Mdv9LabnaiYLTVDsadcbvVb3fazW5nqzdoDjq9ZnurPx4MWq2tcKsfjrZGnWirFTfD9nYv2I6CuDkYVQxNqZOz
# DATA qncg7nOHrCvdMBq0x9E4HkRxrwmvB71oO+6HYdBqb7XDrXZ/axwG/VEw2B50t8LmCCDqdZrx9qATRr1oUHG3SSUcB73eIOyPRtvj
# DATA uBuNw+3tdhR0osFWq9UatwZBazvqt6JxByfTHm91Or1BG2azNW4H7SDoWf1d8Me7unen2F3Ot7bv4tGEZYxM749Oj48aObEHoN4q
# DATA /V73q8O6f01McXE7j7Fshr+7u+tXRkiWiwrwsevGImWuAsxzBxqrIZB+7AGYhzdC8t5/Dg9hK18F7V4fmBfXe60yVDx2rdaIkss4
# DATA hx1/Fb/FDaTKM6t79+LoRQxaYK5gnQcLHPD8oq4C6EBRdzUhkWTsc0P/D/5AT4ZhwwlxNd0KPvxoLwMdtZHk9FegoQfSAZW0mIXY
# DATA A/ACefbpEv1F8BZ/UJNwCBSBOi8gGqGuXQCoV4QSgaNm+BZ6dKqMUixeimnB1KaBJbn1MKU4OYcmgI3zRqOBw9R9/s6AaIYXT/L4
# DATA UcDxWPyacFN+7al3Z63OBFQDhTWDewflHyHKeZiK/+d/7n9EPzcowpF/Cap+tfIWtn1rpwJTk6GoCQ/O2BjdYvmcXV8wj+ZCVfpB
# DATA Q6jaBzOggoy631X4NGjcLdDjNAg1PdYd8bj36tXw9GD/5OBM0ykBtwnd4AQ2r1sVTavOOGEyR8d+YahnMf+eXFcrQZxvwoibl+G0
# DATA QqtT51k1wLIJiPpAsLbaNdUtvQgycbEHVstZcFkttG616357q+aukeAH07+CRfVcOpGpFDrAl+tqHCpWVK1d1MwWrywX4y3E5p0X
# DATA 5LezUNdM9/NZMM+v0kVVsUq1+IwL2tm4WmC5YURn1PjBny3j7PYkuHk9w7BXdeP04MXB/hm3HFJQ5/nJ8UvbUzlk2d+Qzr6krBZu
# DATA z092lUKw4SwEF0ncJSF+CjoEv9+YBvPqgnhbwwyqkGdtuzneZQ60e35eCaJpMoOlIgoY8jfcYRVtlA5hdTCHLtetSh5dXNiMAbcH
# DATA gdiAbVbF0UBbJK5S+LV1UatZ+ojRH6oVgHQ8kUuMMYYd3grKjeph8IEOAyNv8R+52UGmVZII4YaFzBbD5ZK/4UOEBD8vsvRnwWyo
# DATA SirjT9cYetaN4aN+eGFkEKEKByjrVL0wRDaDP2TpJLbfxtkll0PYllQuDhTHJZ5RXsWsPOEZ2yRgSQT752Q2wkgcbCWbPlZJ4DwM
# DATA ZhinoTtCkngS5RcWJ47xXDMwXcKrw/P5bVmQXV/3wkKH6QeEqE1OIET5a8X/oXnhaaFLJb8NheimoBlbA+1YTRgOfC4QMbqeOpT4
# DATA EXUNk6BvBYiJTirriJAS47B2Ird6qjOHnwr5GfjN6Zh7WEJFWEKIFzXO7ucJ3KaUKfygRdkKZo/v/qDtH59g9sqnGKaMkM8N52lO
# DATA 6XtEkMxF6vxOrYh8Ndau1gs/aRgKufhEAwOijakFP+kpE+MJSSdqWFOrAcPFa8P40UewVYhFR8NggTCx9KBvFw1VpKAa1mru8snQ
# DATA DUznl57MwPRjgD8G9si0ttDTQ+uqlQzBANoXDpWuYCqJcH3d8VdnLrSFnAGJkz/hPoA/xR5zCprG2C/qNWrLnmO9Qvgu07+oXRRf
# DATA hIndK3/+gxDbD96pIcw6VTYqPwx/CP+tNX6WgnZTqVdqd0yKGz94R0Ryt/EfVmYvJhQyHcU2Pr09jCwuVGAziHxgKwhqreAhKNmM
# DATA Ba5YKb6id7Sr0ELvDX71k4bwPxgNtTDzRD9ogNV3CUrgGsqQsamazyxV7DS39deSaUozmWpxyLJp6KlIIxDYlwiyxb+Jw1mPH6Rm
# DATA DPIuOUIda5DgxTLgaXxrrCCKnLFW37jz1n+zUCEbCbWLMtnqSNOatcEpRSu9qeF/zvkn1NNZ+bZ+K0DGFHku2hy2S6ILo+GvUj51
# DATA dVErdGNouawrkYqokB8oybjS8XlY4mNy6btEcUKliEGiJii90JeGLp+iBSSQO4M4E7krWmaGg+MOFU5S105OnvSONfk7l/WWCoOa
# DATA o0aQis+2QpkCoXqw3m/w8LUyfiCriVYdmVTccdn+EWKjvDXkP3o9bJFTvu3E8zmJnrMkM0LPhpKRAjNHYBABF0/Xb2LdmTbu8Fxu
# DATA +QvSoIAo0wPLlOo5G7hk/12Qw8JYmha1aujgP/jGRdnOLfmNNh5j72GOKDISgyoa5UVJCZ8rO/yTdCuCxa8UN9tdgWLvyg3wgj2G
# DATA IdqqbYArmzbILq/P27x/ANoYzIbLq0VlVWud2q65B3U03ZokOtiQ4inDfTOjTLghlvzgSlZDDDjCdxGhQ3ZoD82IG5VVYWpck+jk
# DATA KZWfCV5FiOWpdEdl2wZbNVxAakZV9VaJn3UU6r3hzvPpSucfPfnT82Dz53ubf9Lc3B5e/PAHTxqYrEoGHktZ6sZCyjpKwsOLmGG1
# DATA sPyrRdlkRhzDcBfv+t07NSANo1ahtn4QvrHFeHBD40AF6iSwy3Ai3jYTopCghEH9E/U+0rr5vZH/2aRS1qPy54zzRvwWFjs/BYJm
# DATA FxTwePgVy/Y8B23D+r1owFg21xi6oi4/WXFfQE9U07z65Ovs69mTS9h0X6+gVrFMcfiq3gCUc/pQhyHwf1Zn0lWGnV2wqOMSWI/0
# DATA f0rrgucTZ3l+UbLuGjZjDhQXfZ0kwEo8MyOqQZAc38yqZW75OpMATLvs6Tk+vChdBg0mj4WUXwIwPWwUfPe8T/jRiuf9m0zWjd/Y
# DATA dL+cMVj2jRGaRA3p+z8s7ZM89E99xAcaQ86OcaBC0n+qwyRuw6pGx3nrAmdcIVVa1NMVMbCqRpJCpxelMV8CTZXs17sSjYfZufbZ
# DATA FWxIq1Ml7JT0yBdRulw0sDA+8P4vkHfQ4WqLO6+ykpwnbHVrhB1iyN185UPpqJsWWXSvVxyZl8WVvVbYqek6sq50NAlEFLFUAPah
# DATA 8TgQWCJZdR3WXQ67zIMsj6tFDtdELxnxKws5BZC0s/Uh9L3Sagk5Z+pyoSe5nDBNHAOIfFU02ZKUGqO0bp0MsDJ13lsFUaKvsmM/
# DATA MSsiDQqrVmOKb6KuSahIJ3GDfpIHVmTFCo5+4pvVJ5KSUCtTFb3ZmGKG62WMToM1bSUsqyOqxq9ft0iWafRWHRvWPlVxGWOJFivN
# DATA AavRYFmaBjq7dNDgbbLYx1SuXb/1FLTJhhT9l+wC1KEwY5fj6VVc3H/7/J8YE5IxdjycBLdINvPb7zb/p9vutXqF/J92q9n5ff7P
# DATA d5L/+dGTZZ49GSWzJ/Hs2p/fLq7SWcfb2Nh4yTfS+VyO1tAJn8TPLYOGFEJ1UISMGtw3z9LwDdZOgj3ZgO48VUY0uySmp75jMrv6
# DATA PJ5NkVeorz/L8RZt/pzmXNIEx5okI1WU9BV8VU0y3Wd+m6uPWHlBfUbnoufBQ4qJgjYB/HCBzBa4YBV7qg6HyAOHQ9QT6WptYF8A
# DATA LWpmNT0M3vkxlQordh6iMWJ8PbfpNMCsSUpczeMhMifP86IY6+jO53GkIthg1WIu1U1tR1ltSa5YomoDUMpjywpE0PE9YIcc+AWx
# DATA XcUfocdabecCu1LBbl/9TleLWnFXXDv9EunsILqIzVOr9SBNgGeuwnQuc0N9yJoaX5GOdloiMd2L9T1jRarVnt+B7Nrx7+mevCzO
# DATA GA38lldrju3M0+KFUGuDNJFX2SO5siA6iITk2ojieI4fpHVNx4zUHWiJMs8lcYl/xsDgO5AKNDqAZKYnDc4rsAeJBCvoiJJ5ljy0
# DATA pw3oM0+ogIgAQQt4fuFYy9fo2oqtVgwg/4zwnV9YYJWsDjWU5SFRyb9wNxjpB8rhNJFZVNlZUVq59XmFs5HsWRafWFN0ZkC6OcBf
# DATA FSc4RVvzGETzIq8UYP++fyq4oBvsscqXnDnkZIucCwJjRhExlvypZFZHcTgJMquMwyiepDeNFVeuygpxsMlekBVE3k/qhMuKXkN6
# DATA tFNqgfA2rxSpxPm5iLwxlZdOl/PHYM6ZmEXG1ME6Cv7XmN23nZkhanvTGZouh/ghwq5EMS4pA2wReYQ56tkwnS+kb3ciio7tZhfn
# DATA qrMSgl/TsDhRx+snrAv0bhBNoLSqeSXkpRWxU4XOSAZjZ5U5LffmJuij/OHPlkkMBpFkqtYUK6YMvihfZeoXNhgomhuTNIiQY5aM
# DATA BnjFowkw0sfQGQhPBlhvw6jKXlvJJya7hHMFMaiFe3P3KJ3FMq2xFMOnlnIiXl4zcE4C2KQ8fXnI67VPxC5kQL+8oJYVEoPv7myC
# DATA cEHg4zDUmF+EqTZ4kg2RGg1pylzPfX2n6FQiL6Ox1pDhoEPzcSM08KQg6FXDKMlwASu11SiK//Ej+5L4IQcPqTOVsFwv7/d8ikWP
# DATA uV8+sMmvydHcJRU7L2L+Jf4uQuXiwsZzMJPsOqWVsE9vnVrCT0UvcdgTIbGwA4VEzzJBtnx/DlabkvloSg+VVK6iVlbXt5pyIvNu
# DATA a6sp/UZgmtNBoV2u4zVNYY+g6ltFmKQ9tby5ojP5xUY/0l1Y3MfZqQzBuj0Km4iAc/cqERXVDEW95JtuSGJ/AENRSYCfUYOUjomq
# DATA 8TuPz8dmJpNqKJSAlQbsnXWynM3Ig8VW9JpWn8fBZHFl/4JNlrgjUTwd0eU+lStqdSsrHhJ9CVSl6y0Pi2T2LYCglISZGv+h4UdZ
# DATA HLwxOeO4+PkEFMRqWxh3gGVhv0CKFXfJ/t7R8dHh/t6L4Yu9r45fnw2Pjs+GJwd7z76qKEYpB56HyxkWzapmabqom+NvNt+0WCTZ
# DATA YaiMgO0hLzUuJ+moql/EPbT5caXmikG+C6qBNRzI/qrClzgPg3ls3kRSzyqbX0fvWt07+PPDCqfdNthHLKM3knyY307xKHe1xhdw
# DATA LvQDYFz84z1SoPYA0xS84GkPmJ3/BNM8wzfLef4EqACvOdlkL0YFHmnwim+LSdeYvkGQpmkU7zbTAZ5k4Af5LvIOFEhg3gzTN/S1
# DATA 5hCWdMTRiqIeZIBU7ZCTUdSoqn5R0ZFNdGShYdrA/3TB3ryK357vbFnha5oHwGW9XiQTUeiETqgAiI1VW5aCKb4n8LEfXBLCVJ1p
# DATA unmFbo4xhZKpJgoYe9eWIk02PdE3LgSvh7GaJdFOkd0uw6TlEv9M+mfxIF9FayLmdT5VAIorHUnC1/BUzJrXLc1lZecdHn2x9+Lw
# DATA 2XD/+OWr46ODozMZzfJu7JJPoUrwAgelm5xBw6pcaLhM41Jydx8T0d8H0uuj073nB8NnB69eHH/1cg1IVp8FFGOt0ijg8BnFtcs4
# DATA gQ0SrCzBhBKgxL6ouoygIprD141MHQZGHrB1dwb/7d/9CXKCrxsofBx+UGa4KBYhaV9+ZT+IoltUQRojuuZvk+7v3LyezyplHehL
# DATA Jlf4DFfQ4F+xv2rtwtZmDY5WlFrcF54lLKgXXHrYh7D18+Tnsf9jf8v/2G812131x8aw6fzeVX5x8Nne/ldAd0fPDz8bnh0fA+s/
# DATA +eygojaK2qkYazZKPe8C/SzJCWCW2eZ3UXIu8c6PjNPjiHovtGAAGsabng1BVBX35NeAvGuNjERF5WNezYKI4B4ctBeE8DrCPjn4
# DATA 7PD07OQra00NrA00hUBVEZ8aKTBVHqvG7QM+34x5K0rxsd1IpivXfkWnJVkK4iWi0Bz7YiyO8dIE19kWKEzKUTWpS4uD5fFzUZ9L
# DATA TX0GnNLF2LdI77scBVaAT0uYXc1T/L6/z0OYO6mSmaBCB2oWadrw95hxR1zLCSvF5AspaRLMpC/lHar76JVhdb0umdV8gRf6ALj6
# DATA qXXFU75I0VDVvg3P5GNbqqvt2mSuWSPVVcBEJv0xJbEqMwyezdJNKggzxytzY/0bwLlJiFiqbNzNTc72xc9MlgSErnZVVHyNN85y
# DATA +EibaDmd51X9Koj3GZbBGQZ5mCS7ZB3wq+yBGir77B2tnpxqga1gfcX9oMq4VcVjavHtJ5b7tCwn0niPCsLRIa27FaBU0oAzFLFV
# DATA 10GmGSxJzMtk9pYMv0qtVqIymu6dje/y1fVMeMUT9ChWurptVvnI6fHrk/2DdazT8BS93j/cpVAt6FWiOQXRcBG/XVThcYr6zC4G
# DATA Vze3pIc5XpCeUarT+SJ9E0vZWPpEHAajeBFaPVmlUjn/06/zjcq7u6f1ix/C17o1MLtiPyaHEb8O/VQ+KXw/N9+ZQdN2pNHvs7HX
# DATA uD8ebX8jbFb/Z+iprYub1vLYOiABIs9tz1deBMpyd+t9da/H2yvbBY9wSf9WXugL0acEAWJ1rHN48txXyBmJfo3bcsVIMfsVT5av
# DATA MoRaQYmzhlGv7fLOTDNdboR9HWK65CUbp+D1WPF8PEJdtB6rHawhVUo4S6F79LP7rDvdyFmJNZ0ZbVGGNlvtnuFRjZM4YkP+hiia
# DATA zFFR3O01NW/8IsglLrA26aeEVKoaQtgSjSea4/Av2nFV++bqKK+yWFUWs87EDhKjt2L5BCx61m/Lhyf0psvVszLzpSq/K7PWYveZ
# DATA bc88Vvf7dG//J69fDV/tnX1eqRXAK7G+19jb0j68grZVaiqqoTaz9TyrFbZmN1kVKDWunZdXoBDRmPCRxfN3FTqptmMvrEre21Gh
# DATA 4AYFjflXXvKiC7WCA6hejFDEX/0/8GHgweBuzU4Ut7uMxDk9auagwIMOlmDlUGWDvbMUzB2iQcN/UDFjl+8Oz/CuJuz+ms2GC1X+
# DATA wuWNvI1juvQOYPt5Mq8a+Orc1RoFoEhhazHmf7TLI5wr9F48RjkQrQCrT3528Gz47PXJ4dFnw72T/c8PvyiqCCV+FNtL5DYmnCjz
# DATA xHAp9vD7nwJHOVClDVaRxcwKy3MCi6OeaqUChcYu2Wz36lZkpZfBr+bm8lTCGTMVzFiqVt7/vx/+6v3ffviLD3/9/pf++396/5v3
# DATA //L+V+9/xR9//eE/wpf/+uEXH/4C2vxv/OBf3v8Svv7y/a/h71/i3w9/zQlYSF7KI+VEqVS9RomwT+JgtpwPjbFWdGg6wZ6VvAr0
# DATA 6+S+zvJA65D5NOnNuaFcV/11nUUOf6QE5hUbGBmI8ss1LHNjHUF/ewt4RbF2u+J5lRrHLFHs2aOW9u7jj9nOtZxrO2XesbuC9Uy4
# DATA pNUwStrFvT4JHjqOZys2OdcdVuaMa0ZYFs5yRnoc5uCz2W25pyn3kD1vZiJ4wqVUzpUqX5r9+bsmr6fEm1c0uZVzT79OCmk8e5xD
# DATA +iEPbM1K9Yhn5BXQIyln7gxN3QnYScXdYZKCHnSJfivv53oPrjiO1uwVJ6xgbximhF2/zK3jrVKEWeqas9S+IqoSwrlvnnp+FFg5
# DATA PDo923vx4uCZAEdh9QXegHWfs7eupqyheXhXwKygc1Teufudb08l3yD+s5oRBr1a8IjJgJilKaF3bBKVuq6/TRAI+yLxY2b7ff/g
# DATA LZ6uTBZU3SibBZMnUg3RKCOcV0OX4yQTvtSFZe63R1oZAnAAma6OP/HqrGAAmxndLIqvFcrcXx/hzDcBPkv1TZz0B6JCO/tBaFDl
# DATA E1wwaxRQHR3B6oUfO9i43w3N8cZnh3j1x/HJV7A5hq9PDwyEZePR3eIaZQ8GNMzkz9BPw5tQj6icLpJhAbIrtAKslq8bj909LoGj
# DATA 9rjkjCKCWcyNblUeALr6fvshpTNgUL41MRn0zqZKhQK8hTSeVeUrcUD8bgCjMdGsXd2ilfO9zT8JNn+OJ8DMx2Fj8+Jds95qD+4q
# DATA dcl3y7TTRilI1gCPERqvTo7/CJYQKAbvgTErSfn2u36JG5gfU2inPEFBsh5+Z75iJ6cJdRUbpz9i9YXhK3NaPRC1Y60OL2XRqOF7
# DATA dtRu4iDqbiG/lMer21KIm0vJByvtkxnduobnrqv4gsM+mbAElNVMmZuKMoHVVUS3K3aBZ7VvX+G9DtTPmhHOm9oWxSQPHNBxOteZ
# DATA 1g2SVeotaS4PZYxciObAMYdi327HtKa2Y4g7kR1NvpHVDIEK+wcoPYAcA25WxHpXAb//QLZArcRMF0gstUkincpYt/bJujfV6rkv
# DATA 8rf738TigMYrgFaVOAQwyRvr+aTyXYgLi+/IYuwojKKzg1eE2tIncRqo0zRc5MIrj2kUSWjVBhPg7U3CspE9pZ6JHstw58qvhkcH
# DATA A/RFDhcpZ7sj7VYLPv9a/T6ni4q2PYvHAd27Bjb7BK8R0MUM8ZdMlUbFo4Tm2AM7ROg6lMZKQEVNbBYvF1kwGaoJqv5ynuU56Z9z
# DATA cUeuxZsdYPxdYmIdLZGLp0CDGo6aFYDOboea41tUobDyiLjzzu/I5JZ0Q3/VmtZNZoCmoWpXcj7D5sJKsphXPtotCxAU0FK+ZmR/
# DATA 06KZgKFyylnOeykDJFa7cXuIogzrrKwaiwvIMcFNY9ysOvkKAhk3OktUSW7EL50m5g5aEtRGQ0FtdFEgD13PmwLW2uGgfkub4iOF
# DATA Cye4YYsGTYs7Kx4/X1ljEiMtdVOWA66dhssZU59RCJx9cq/IrbMiYFPZzbBMaRKpW1tZFfXCg6qSZHS7fhfi2UUnxkrHy7nWrMBE
# DATA y/WX0TKZRPxtvuSsVKr4rBtQpi5ShozkjC5S5LGjR1qNC2NQ7pjevzFcH8uorj/XZMq6ub8GitLXVkOv3M8qoUiliKpufa6siItS
# DATA C+L8PuvhwlvNnpLDq7uWHsRn8MtOmUiez1pgDmbXDAkGV4FzSXs1yr3NbZScVw6xPjj76Mzb8mP5AZZSLz5dYHgypJsXD8++Uh79
# DATA kkww4BNDCQ77GvCqZPccYbQGJJ18fRbjrcaS4iPJ6ja/WBMnt2LkHEfm8UqAQfL5bYF5KGr/eGjY4aMB+mjXhu+xi/HseP8nsBJf
# DATA HL94/fLgMQuilHFjY+PB71NFyuXjWjaGzJ5MD5uwoop7dk1JzLp9OsmRrsrgKJUConqoXjx3Gb+Z5Nf+HO7LPq+gVZvVOyryJ5US
# DATA CfNAvCOhE+eL2xLSA5hlbiSlTJKxeqdq5lUrC2qUizPdcd3CS/myaxA+YhjK17qguKi4hn67NF10jeSlIBxoRDsPTGI9/G47hqnu
# DATA r0hfp5mcjVcy2pHp94cEKe3muiiBHe2rKBhLtYJvrpZxHJvqD+zcV2/Nv1d9KVt2/fI9epMzSPky2kpc3a+ikVLHkixxzVHpyjf1
# DATA A5oY92l1ufKyq5Wi1VSS4K+01PsT/XWrNerrb8O8CtTq8rAVK9lJIXB33c7vQPFVm8fyYzxG71zVOZUW+Q01vW+sc353+mbZCbOV
# DATA hiY2b9TTYlCpPAqiGZE6k+Q9KmpkN5ZoifTkeXjT4JDkx3BIasZwiHJ8OJRj3FS1IaNDLVzBobGXXS4xlPOKnlSjWIuw3eEQeMlw
# DATA WLPexKDnMJBXqoBIBA8L7YJis/uK2LXcfhJZHrU179pnSMKrFJG8e/6Y4yEX93fLmQqbJr8qoJp6uxUq+DTEYoXKvZtR4WjpiP5g
# DATA VyrJ0eHwxFAu84ZKhJDuCzS6miVBL/Eq8vs6EOetl4W6VIGJJz+iHztB5P95/7fv/+79bz787+9/9f6/YV7I32LGyPv//v437/8r
# DATA J35I2czV4zEiDKtGoaz7x6fy4SfxLX1a8ayf3sKEpwdv8QDq+//v/b/A2H/x4W/e/4PA8Pcw+K/h7y/9D/8RPv43guTvfcxH8d//
# DATA I/zy95ig8uH/oBSV3zT89//3h7/AFvTrfwbYodm/wE/UE3z99Ye/xnn9/5Tl8muc2VP//a8+/CUO/P6/f/jP7//xwy+gr3+mDBk1
# DATA 5Ie/lgExdeY/UV+/gk+/+PB/fvirD3/54W8aQBf/E9Z/uYoncxL5swVeL0sa4nd8/2O/0+4X6v+0Bt3W7+v/fBf/sEDZBnmyJR1v
# DATA Y8ffGDe70VY7GAy6ncFWPx7j7TbjcKs9ane3B2Frq9ttd1vN8ShsNrf6g8GoHXX6wWjUHAyCZjuO4g3Mf9wgp/GGuqhnQ+5T3DA3
# DATA 92xQNUX4odPZGmypnMkNA0d3sN0ajCOghmAUBc0wGvc70Shubg+C/rjdgre2w16vs92Lxs1BdzDqxINm3OrHo6DTHwdRb0PdfkP9
# DATA 6qtOy0AYbHdKAOjHcSvoBEEcjqKt0WC0FURbgzga9dvt7bDV741aUdQNWq1+q9XCUlZB1O52gu44bIb9rWgrcgGw79org2GrN+iV
# DATA ABEPRoNuN2jDKFuD0XY87gX9frgdtONON4QJR912rzMaj8ZREG5tbzWjYDvc6mxvB91Rp9vaHhWAKCn4VQZMC1a/VYaSaKvXbMX9
# DATA 9mgMi9IZdEf9qB/3O71upzvGS5aiZjButgFnne0WIKI9BlzFUavV6QzicRi60DD7GY7ois11kLR6pdSx3QHK2G52unHUbwe93miA
# DATA ZNvqAJra/aAVtrc640G7vzXq94Oo04sBM912vxttDwat7TDquJDQPXdDEcJrIOlu98pQ0uy1OjD7drO9FWxvhUEnbAX9uNtv9Qew
# DATA JL1xvL3d7QN+YP8AqGE3HjWjsB9vN7uwXEBXJYDkayDY7peSSBTGzXDU3u6Nw3EQdraCXgg7E2hhsDVqNgf9UasVj8Zhr9+Oms1g
# DATA q7kFpBrCdh2NBoPtXljYKKAqAwh0XLQcis42YKJ0v7Z6o14vCFrjrU63P8I7sfqt8XYbCLbXGbRh/zT7ANi43wfagO0T9br9Zqe/
# DATA HUVxsz8aFcHIfj4KZuuootvqtktgaEe9cWc0GgX9Xh/40zZgf9zuDtrjEDhWtzve6oXxIBg0B9vb4/F4tB1st7cHW92tDqxYs91v
# DATA uzDQ7Xtj0HJuwI5eA0l7G6ZTAskImFrc7Iyb43AU9oGPjIFZwK4YBK1B1NrqAViAjEEYtgbNXm/cBTx0B0E8Bspt9bphUAJJDlbX
# DATA ujXptrbKiDOGJe6N+9ujThQNBmFvewBcctwd9HohbJ/WaNDfHreCFnAQWDtgrfF4q9kMt+Ju0AGGG3TXQDEMgZlN0ss10AClbZdS
# DATA aqs/Gm+Pe724GUTxCPA+2NoaAd+MOmEz6I+623Gr1wMeMoqaQKrbMciXbrMf9EajVhjEraYLDin8Q0nKTBa36/Ztt1fGQKLtqAWM
# DATA IWzB/2B/dmFrduNeNxjH/R4sSdyKgLeOt1u9eBCFUdRubcXb3WZrCyi5FW9HBViUabxm4273O2USBggA+GJ7uzUKxrAOYS8YR8hO
# DATA gEC3+kArzVFra6s36m71gYb67a3WOOgMOv3eOGq22612gUi4eumQ5Pk6XLTKqAR2Q7cH426HYa8Th9uwdzutZrzV6sLOaHa74agX
# DATA DmAjw8DNuN3cGne2YuDrnXCAN9EVealtdq0Tdl1Y3VKm3kYhG8PAYdDvhEG7E8K+iAJglYN+FG/3YN/2Qb53+91guwPCrg+cL25H
# DATA EbwUtnrrARmaeyzXoAZwXkay281W0IyDra1WMOp2W+0t4LYtWCT4Ybs3CluAESDR0Rbwl9YgDMJxsx/2QQVpA39HKr4HpChFE3sd
# DATA yfQ6ZQyu1d1u9gAd8SgE+u1HIIbbrWDcAWEDjGPUB7Rt95t9gA4kdb8FjA+hjrutQbsJ++iepTIFDNfx3E6zV0bEwD1gc7THrWY3
# DATA DroBUM0AZdsg2tqC/4KiCAs4GAeg3sSDVhB1t3rboy1YznAM+BoFo3tAmt8jDFHn6JXKY/i/TtTr9QZBF3b2VhCDyjTaiuJevwfE
# DATA DIy4PQKo2r0mKK7RqBmGUW87DoLmNtB32HfBWUzWCmPYlWVspbU9AKIAeQuyddRq94BswjDsxNEYxNKgGY63QIMEAhl3o3YcjLa3
# DATA I2jZAYk86jcHnQK9LMc3w8tlkEXrOC2QQ5maNu4ErQ5s2V4ImwgEcm8LVJ4g6LdC4PnN8bgPCn20DVCBKg8KXbgNqnS41WvBvuo1
# DATA izoJO4k2YS3W6wQ90MDLFmMblhgWA8YKgzHInKAHHKM97rW3A2AeYDgAVtqjENj8FrBWoOAYVDUQkGMgkSje2tA3HxAwG3yzExIj
# DATA fb3mi3eJChvtRrsJHODO+97v/30j+98o4P8G93/3QTsr2v+g2/3e/v+3rf/7KdaKCGa+OnSRScKblP/F0kHJdLokjaPup+Mx1Uhj
# DATA evLDFO8RvK/uL1/Pqb7FWTZL1ZfLnydz9RkvupkkI/U1SX/74sBXy0Uy0fWBgwz9FPprPJ3b37lkMOYnnOztn+GtF2UOs4r3/Pj4
# DATA 7OAEkzMqX8++758cvDza2399ejb8/ODFq4OT0+EXra+h2cHRM2rzfR8+Dde12jva//z4hG40J1ctnhDLRhvVT6a1P+WWw09fHz17
# DATA cTA8/XwP2Oxuxb4FpPKDjZr3/PDFwSmmo1SKG7zCeZ6iquI32y1RdJqX/eaoCfblxRVjseE72pCl2yMn6lNBluiWlu2tXPi25eUM
# DATA VNBzVyCcWyOv1wFXnmp1jNBS4ijB3x3rmCZkSWi+03LFKNETEgPO+W6ZUvi7+Mnwo/ZYVWrey72fDk/2vsTS8n23iAY9wgWHZ+3C
# DATA o8LJsqiKi63qGmJl7igOAY6qUxFDIkP0XF1xMuLLTepE4LpMndxWYnUq78q2bcgRX2qAGdXqslx5X6T38E2sblve8dYWpatQrSn1
# DATA n+onO5vW6Qf8ft7YvLB/qn1c+6SiYqT3nnGQ+wuEeQlUujgT5usP8YaEWF3nIYmaGPZZ0NWR1cqmOkRDuRfjhI+ILZZz2LxYYxxD
# DATA KxjhldKLWI8oyQEdWM+RK8dUW1ynqObdV31And000KjSnY2K7tpZR4YB76RJ+OhYZr+Ct/4irkdpOqmaTuFXaya6VDaQCm06QSdL
# DATA hF2bwPixWkXeoSGmNFWZR9b8H/ut+xbjmb6ZT5ZjnKaLODNnlITXYtGRmRNmo691ae/LeXKZqgxeLHvIbRvxLOLsHWDLD+YYH5rb
# DATA mcogVAtF4jCZycPznU081YP9XzBI+LyshDKCVcWHdlYRioxne2d7fkUqKNobAx/u7+1/fuDbcoA2iPread/RXsB+a7XHnKx/PYvf
# DATA zvneEGeWvlxVZNYD58UiS1fKYSKgzMJ71/qlXMhodAwZK5iFoEC4/IiXM8PLw+dVZkP+D5kfCX0qiB0albcLEFqkXDtvypJURxuV
# DATA jdp560KzRSoOpdmdTmi5ZwAQKNBNuZjeIHibFeDO/S5+huHq9q4ydZIDVT1lGrxNpsvprmLyhkM+WHCzeLR8Ff+fM7bptANWDMOc
# DATA lOUkyKimgznjbx06R2rkAdI5rHsFiK/mBzk2i4OpGYuuwNuVn+kUQlVmAn22HNoh4QBcQZ4/Al6qdbZIU3+CmTYulRRlnb5ugetk
# DATA VLPAumQBh8cfYPROe9DfegyupKOV8WXG1jk37Fkfd45FTOKeeFdhK5bu0BZhU8cq/iYMV9G1Ou7oulJ49Vy9dfHgvno9y5fzOWWj
# DATA qh2l4K7U/vUlLEOnZnLx7WVtOVSOdqtGc5D1jYZkoUUXjrvVXrhjxrpTsscqPUVPVeUp2W+4tqRw61OFXBJFHe2Ub0hj94NZlCts
# DATA RVVqnpsqp1QAPpWzkjZWjkRcPXNCdPMC1hh+mt/+OWj4tT8XpfPPWeP8GlTOmhwdfYQ4dLCLQFHNnBVZa2GRi1VoJCLKSG2RzaF3
# DATA ADmXeAc8TBfYg6ke803hVjmzLtyYnFTljhkWzMnO5dzhQsHV9H/kO42QDhTD/oZwYKE8sxvy5dQd3tEBmQBU3Q6kMLESHsHHmLbW
# DATA cVHcCpYs4krxklAGbK0uZcmkbKIjB9/h6u+wCKPT87o6E5/W0UXO6Gy5HOB5V272yGVjkva4WqXHPgPkcHi9je+UpSH31VVFSaRJ
# DATA 2JWLhH07veiKv2y1kKTAOkWumkH8mVsUFQRqXsav7ucDrsMF8eQwBD9KuYga7oOKI2KE1Xy0qwWOxsT955lXtT2+WHwN63F6XmVB
# DATA +vJLWxxTaz6yUlupNy/3XyLkLr1byF1pU14paj3Jq6sZp3hfKeDOuuh0DfHr6/ZWyAbYlznPIVO/h8hM8Wj9Ukny7UoHuImsV2AT
# DATA KF9UnTWWWt3eoFZTGr1WLI4hpRANDGvqn5kj3bKSuEc//lhmrmDYwTHuVpdfn0N0QXeO30nKNKfX02JXLVpRa10rtldV4PoIqmj9
# DATA 01EcRQWt31KqC3ajnBkv2I7FCnz3GJF10F/BRrAtOjGGcdCIHHwVvucSza3zwc5FiUHoGIG0DdabfI5ypIYR5UK+IvPvryuuul7o
# DATA KNyVSJ+fJ3ISnz21jVG/K1aRDFnX5Grl65J9gA7cxmfwHzy+TPs+Hf1sN0kbn+I6Hx5Xue9aqeUAJFUwHJTrq2g4iOb+CJl34E4z
# DATA XxF7SgWUM8s0C3ENs6FTMgkcnk8X7FayHTaDJAPbwDJFDJMrSFUcBCqWH6srbFAekK7YeYirncEcQFzdFhcxLzgiuFMSkdx9qcuB
# DATA n4HZKJV+9YsNKd2rvYzmiRK9jD2sMfKkYsZp6MojX39d/PlxHgi8ZnyFRAWPleJJFxQu1ggXFsrjt+Srp5lxkxpTlrqh42aozbpd
# DATA 0arm6byq+FxtHXfXrzlsXl3VtPpcq1SzKM7KZEoYgJCyq+E9JFLS5WK+pHMDhjBrD9Awv6NI92YN5ZbKADnh+JAoKHq1ZuOUDxoR
# DATA MGdBdgi/VFf1OWxI9Fbnjwih+ogRC3/X0RbqPgiCbhf+lB3Lwex+WnJ8v24jyJUuFt/WnI5/qxIjQ6ssi/O8ynjDDUwqN1ZUIKh2
# DATA m7qitggNFhS6ahsu6kP22YOuO+rlm1o19JJfsMcEzB9yJIo9h1QQBRs3ZOrK9aVdbMU3RcQZMYU38jIqzxOg77c79F/k2s3mheqG
# DATA 7Rd6gEeggtlljN5xW5LV8QW3nqQlzaEjBQUG0ZSexvXLOcoldgq1t/fSOm+1dlQr087csqALVmgP5RP9qYEOBC6wwfpLTbMTit2J
# DATA /eO8XSnR4BSZFAwY7U5BfVf39MXByenh8ZEamCt7NNgn+hhXn/QqhcQ4mqF+KzErtFwsGHWWNfeNTDgXE3x30GOMuMewQttNbD9V
# DATA JII3a1OlDXWeyakCumaBHcIhMjRlVZxV/64xRQ4nQYys32PJxLZ3tSsSE2qMN3JHdVp0S+6sNXXdmse60LDg411lpQPNxMXW23F4
# DATA +929AshxfdXu7qyNV7Vue8BJ1ukdDDGqe52Q/cwWu219qbvieVIOecUFoNb/kS5+y12ge9befssm4VPblgFkPbufddSc1whOdSMk
# DATA tVZbhP0FIjuGzBZZiimfjeFV4ltYw58UeVvGpupco+kR5i/dyMZljrKqgcq6443izF+/bTY50mXarKkD9EgRaE6qqYuTdL9sAt9z
# DATA 9ZdoSmAf93pyuk8ZuKYbQJy17t5DhXFWToCbxmUhnbX1Fx+Nhst4FqvLbrzCraurPgd9kPped4MqP+l6GtQZQH3uzz4MWHIGkEtw
# DATA vQIVK86uudBWFGBGSGQB3fClUpxPiSM57NJbueqG6mEWepMkJdxhT33JYaArGABe0HVhqcZURHNhcpgMiTRKyhcV17pq+wTvrx8n
# DATA +t56Uogx1yggDkPlwFQSElImfsaw/Dh5u1tpiIG3iVGQJNu1NlBtPWX9ls4cXXPcwCnyyGFCim8/5j3txOl23fa6qan2r7bcvaUT
# DATA 0lyfvVc9lBftENoU0kS7J8YPpTc105MGZaYpp9E7+tY4OPjp4SlsCfkGIvzg5auzr+7uKbGy8uT7/t6M7lqygt94fdN8OZok+RVt
# DATA gxxlvdkD6n7RqyQv6W6epSFYKXgYn8qHLGDLxEtgCnyln6+CSyqxA4s/SJpe2ex/G2Z0P0MCSlHH3Ut4E9dDIdyXXRD9r8uqSutj
# DATA 4OQ1Ha4vkOA0K6LJPJHbK8w9Kh/ZnMT6XSFXv4n07FSWMdv/0TgXH4ry7gFpIAuVTLuSSjCcHNnIposstjaT7WtwVY+1ngwhEtrw
# DATA zuuOB9dOU6IXdLgeTMva76TwQDpXtGaXDkDrgOqpYYygUtd61wMFA4o1DO5tTFh6dGsJ/j66OdLUN4OHF2S1+QOlDVQ1A41IqhZB
# DATA CDRkSdaWrjsgavSk/FXGufWuY8yvdGIXPOCSBUrrpaaSJmQZaLrqAeur/MXSiBkkVotrDxfCYNr8X+SMQTH19rvP/2+1eu3BSv5/
# DATA q//7/P/v4t/GxsZJjBWq/Hw5pwtr4siqjMw53FLLOkCnACaERtA4RGVjvJzYd9Pek+5P6frfIEl/ORJ9Rv9yqz+iz9XzTg5eHZ8e
# DATA nh2fHFKmOx9IkhIw6G+4vAqzRpI+maSLBZj0T8wFtrpMzMpPxWub1vexWlnG6a/kcbHvSQoaWBlUxQclt7hwZ1zm5v65qko4q78U
# DATA h6Hfoec7j29cJKRa+LxaLOb5zpMnl6CLLEfoFdfDnRQmcedM1oD5qC4Yjjvv8OXeZ1h/sHAOQvxIO+fNze1gc8zJPzXv2cHesxeH
# DATA R5gDTzFcFWiZp3lC1ZT0rQkm+6/yhxXnWrmVaLC57Frypf+wQsFfVQi92CqTZju6mQIDdlgwGWJJ7ipvKUwnTxeUcbF604su4WPd
# DATA a0SvIbj8vhVO0GnaGAXCh1ww8jDimxqLcQeFVyv6YLogNdTqke8uYDgfuAnHuXG1agFyAotwFlzmpoLoD1eePyNr2jTxVu9RtN54
# DATA 5PUMaXZJgS9zrUSDO5GLLK3awzfoPT2HKUixtrF73yAXe7RpiWrU2SzoXC/iSkFW9LXL5Q1OF45yz9uRZ2DufJStaHVeu7AXFAAv
# DATA Flu+vKSibzJSwk7pIvDWLOkgF28Gc8/iXcGfQjICTQc0S8lqwpHoymBrVn4wyVOmdrJAc3GJwe9JkMd5o9Dr3nUK9mCQv8Gen1Hx
# DATA QfTccAd49ozeg478n2GGMv8eYcfxZOx2Vr6CpXPjBHoXH/K0BHsXJcW1VAVLa+Ngaj2ehEnCRQPFHLqb8crnWs32jE107E9R1s6a
# DATA G0BL177s1s+18JybLxduNI1fUkd4CO3Vj1EJrpOYHrIqXMjtQ62Xb33oNBFOzXCdW8n1r5skpRvTFKaLcYKqdQmO6upHu36z6Mg9
# DATA 49KWymVATE+0U9A0goiSaEC5B+09MnfJkONj19IaGtlyVj2XgpZYpA+nd1HnFDBx6obBfIEXQMt0+UeMlKiPDMruFNT9TrNuAK85
# DATA WShqxHwRQWvKw+k+PhFHqB6WBNYYnqGDKo5yPedJMk0Wbm6mlWFeHBtAslaQl8RtI6s+Qr4PthHnjqqb9/i+Lb5k1AnNSjOOzJrp
# DATA 3CbxJOKjUHgbAby5w+9zzFfGwlqEQ5ZayqRPqHy9kF5F1VkMuLCiLmTupEippWZZtHL53GWWLun+BDUzGMK+8k+9qO/OlrHBdMS8
# DATA x+IFMu/eNYj27jCx+GPq3AXHWRHdu3vhYdUqvcg1PqWs7ps4ngtwePkBMFO1b+g3S5cpbiLEbLu5ggsHxYo4rSEt21oSGnP3qAL5
# DATA na0XnLjhfZncuj9mgA/mJ7yS+wisquqqC+QkCfsI7dtiiyvHqZ+q7LidDq1hWX+Jr3uPtJ2GjkK6TDXCg3qsT01Fy6/UrAvUNSdH
# DATA AHBddx6EPCqArUlRDWBoUvfucmZKtys7blgig1Z6n5TvNlXpdAGcMyzsPZfhWUPSYT602e9jcTpPTYxJnPsoXc7I0nQ8kdLA0XtL
# DATA NrYZ3tKC+bAx3jcHgvAelPJmXotPpWPsSk7R2NGH645OOPvGir3yGxd39Y939abfKSvJeaJlpqAIGA9unmhnvXBkT+wu2M3I+uMs
# DATA c729I2j35t5wpGsGlHDxBy9B/76vxdsY3keUbWJEgm2ZKJ7EaNM+BZ7iUxHeumKHcyBCSh2U2vWurreyutmU6vDqpakVdDZe0h/u
# DATA +q3HBSktPeJUfywLW8rysJpi1kRmHabLCV+fh074ya1SbJPFusXh/saVfVxUAPmdwH5ne2e0qSzE8FRXD6Zb0xWDLVBKpfZtXOvf
# DATA uAivbRJ9k4K+LHswrslXMe0qy3VNe2S1VnleVoCt15UN+YAvW0lqtyyuuITVXW30hWT2/3rOYV2k4Xc4xgP1X9qDVsf1/zYHvcHv
# DATA 679+V/7fLySqqvMBhXPIRV7sdBXbHxUWsNCZwd3n7y3UbbnX/Vv3X4Ed9gpM7rdrvMGW71fqtdj1J/igM6mtcpaLvQ67xTIUVmI0
# DATA 37tGmu79B5kpMelqOXtDvrcF8MRJMB1FwY5zRMGy9mpYI6MYoWWIlCJI/blHjvh5SYUMFfLmUNUiuAR+lIPto5QfubyZ5mOiZFY6
# DATA u6XlU4MnqjALXwayquhPYHFL39P8cZOdFOu7sLJZ5WpNTjLkigB0gsB5LJTHz2GO96mT7//L+19ybW9VyPvv4c+/fPjFh798/09C
# DATA mZvvf/P+7/AK+/f/iIXAdSUPgT+3DvoVrqCWyz/tM3XmmZxPfUSZ+bsHZ0C1xmUGVHocC5D/5oEZUOI0aafvgvMKpXVf7PgBEWmA
# DATA BMqkwXPiz+YioUCWgq7g5JuElnNcYFAOzFV9lhCUnOiZhbjV9KB5go43pJlzxod7TzmOwj+TM0Jw5/gwOWBLsOnT4HShTDKzs6DT
# DATA zG6JNzokC6uh/PDgWcD3/5fCK9dzJ6z/5sNfEUlhJXf4hOXfP/wV1YT/8J/g8T9Q+fl/gpf+mY8MlhTQF2KxQKRjCGgJAHNTd8oy
# DATA AQXTqN9FwgmyKXy4exDm/4KF53+DRP7+74BqEJbfcFl8LEsPlGIVpsd69+//CabyC/j+12vhJZIBCOsmskCwnxfgvijPCJPrzsZW
# DATA YOmdHuVu8x1s4rtNsEeWbzffYYd3DeDcjcufVwrpWHPlwhjfE8Syet55x1Dqwn8XajAeprJixZiwAV2cR0ugTiZZD9mYcM73PibL
# DATA 0uZGsBCwDL96/88f/qZkF/9tpVZ27mrNneuPRMcfSjSswlezF0/Em+npCzfZgfFNp8aM9m/f/wN8+eWHv/TxD34AMoPZ3cuzHn/s
# DATA xYXYVAHA29LKKwCoWODaTuijioR941nDlvobn/bar2mifDsE/wxz/8X7f/4f7L17d1zXdSeYv/EpLuleuXWpQgEgKUouqqSGSEhC
# DATA GwTYAGhJBivVBdQFUVahqlK3iiAMYy0nTiadFU8n6Zk/es2snp6snn9nLUWxE8e27K9AfoX5JHP245yzz+PeKoCU3I+40yLq3nPP
# DATA ++y9z378tvp/Xy6w1kiKMbkL0m/sG7lkal5jb5Tg6onnIWItvSCafnDT2i/UAVhh9lms9EZnQ6DoK3gkVoLDgJ/TzBxORmfqStTR
# DATA n3RmkwGTU+rCW+aUiK9IOqFyevaBwOA8lwVkL0aIkSP+nAnxT17+o/r7b19+nagZ/gWmH/k5ZgGBnfibl79MPu5PP5kd+gHc5XpK
# DATA MQaKcUVErkwiOGCRA3qNCA4aTO3WrTvXOi+8GWAAP6nYJCwCaoFEh6uoNT2ahmKfk9AHSF7W9CW+CplxSeS3Mk6tFfwoMsr/ggzx
# DATA 57xIlFOFc6AkaqHojKgzk2Ctih4mVKsbSqG7eyBFr7ZvRCXW1CrhTAfwm1Pg8gGDhG+1QB460LJQG8euJScQTnjjImtoO+txcesW
# DATA vnSiYrgjRirBDKwoeJh3WhDx4mFk31VhYr0pHLqm3nnRIwlN4JZsuhtUA1ugRYuzQ9XoH6aAvDEGaBqn3IrqpRafqi3oJnRRfOOM
# DATA gFAYaPKcF23OD2o+GxVMLlAaSCv31t+EIoyir/LMOLSCZDNVHKQ42I+U8uenApsMRzXHHcCROnlMjty5UC2gdwuqCaXSyKj/I/b6
# DATA T9RA/hrEByXfhaKnevSVIis/RT70S29KQHxVX736C3EU4aFzNUJ6Y2AX+8fnHY6TZaAxuWf6kau1GNUiKCZ7n6wvq0IxuicE76/U
# DATA ShJpV0Q+LQtcpg6mk6aSH99wmD1aL9DnYnZaO6VYd5OZVZR7t4wXlO/il19FB6/GDWv171Gu+E0CmbaAZKoHv335z0JuABpVOHbO
# DATA BQP6WTR3dCo1ERkfskpwNO8Xne5hMRrMpuyMnjYa6B6FbwHosiiJ5dc8tGYgBDAsQOAEaFCBxQUwdaFBIVLtDjVfLH7+Drf/z5Lo
# DATA xP4ijY5Lj6BYqGngbV8BE4P8Y+oo/SVkQKPjdKXGsUXQWXsx7mCfIyeKGDRBanQSXp5WFmf016NJuMuDjzVsQ9QPoXzmFdFwKpoj
# DATA 3Oqyjjm5xh0Nz50uHeqBCgBh9N3FVKEDJjl0PWu3r3D4kMAYOQWo4c+BObz8BzhogoIamvs13GjwWGoRpvRCQwwOqWMZzoQYmE2n
# DATA HayprCi6riX1XH95+T7zZ2rU/0AM9tX/ov7+5ZyVtpBOossSRUM7VYpbgad+1SFiUs0puIq+q81f4/8Eywp3MrWsf0aaGTq01+A2
# DATA ODYpQwm9pw1RJubosk+2Kdf4X7D3Sh76neTBQEls/SNrBAUNdoEudNQWM9n71hmi55QyMj2rh0nUHQxGZ6QD9CeurqfS3PbbxieV
# DATA XVfX2peOLV/33Z5I8wg3HHor8EWBW17AnQmzMv4DnrZ/gtNVdvS0oAaeEC2n5aVgXS58EZrcKdYd4VNJCaPCvNspWELHQ6Of6jN0
# DATA GV/Wovs879VIue+u6M2bNx9Aj3Bt1DmfdQdI6Xt8T2Ev+aG2bUxPuqCx4Og2cly01BWMJy5PMOBTnOvV4hGFsgAef+2kUA71oofB
# DATA KEU/rsB6sVJF8PpfpArjPgXT/lZLQiNVSh0apQt/oJ+HFTiJgL/7mkoGm49Unrp/xFyooJFUR24BBVWZwHIVgKhSVlTqHwJmIrHi
# DATA YCtwpZiwHntarLhRAfPkJ453W7S43ylLTQnHStPWPGjeRiVBLT0cjA4pEQJdfUo8YIhBLgg75c3EVRlnax7jdGWVAByLK12KC5iw
# DATA abUYZ1gDP7iyqPZ7EdN8gYXu7/4QmBlYu6WJkSe35spBlMshVzmKcwSUKwgn324Gb/K9caJoteYRTwoqMEmrSIhtjh9einz2TYbX
# DATA TrvPqn2GjEF0sfqsjj39feQid9VtVSW1H9xiw0JV56KFtW/oddOg64Bf+p60zZFNIjTOtEiu/wFVQabtqF+yVvOKJSP8PwgdNs+C
# DATA fOzcKzgqplPNODiKn0I9UKrHk7GTQ59AJGK1fkV1fo52/i23g3bIddvTynJ/4rR6MjJvMbdPf2b06Q2Zi6dGxA9hdxmKFPBev26i
# DATA AaU1syhOTpL9YeNwBqgtJdUXeWk9+qbmz4y5wuqJCaqO5bPXEDZ1CWhI3qElgCLMXrFNPFFhT2mjACoSfp/N8d4lZrR3XqgbzcYL
# DATA db9bu6bPoZPN6Pfh/7e29vbaqh//vXr37uq/+P99S/5/+5PusKBDqS60lANLMTKI/yk4xgG0CflE3WBtsLeiUyA5j2ZTKou4IqoI
# DATA +Ix3B8Xiqd+ORuPz10/q1n+mOm9+TbvTxSPJdaq3yQBEbkKecZ+BGzNYZrE//AxHlNhyqGapw1+zIf7tppCDg0x5WYaKUU4hsAoO
# DATA O96iO6hLU7KWRYNh2BhFqvVQKWWbGJWX7QxID/5hxjbgCYznbkvM9J8qGqBjFRT3htVRsuQRKK+SR4Y8kMxr6aDViawnvX732XCk
# DATA BOsj0nko2RlhZ6ajpDgZnZmNgkQONwpKszPuCQWQ4Y5h27f6mCxP+KqejMa0O52YRAZwxCmkHF/yLqOT4LjqB/qmZd0/G5RpyLys
# DATA RJnzZ2MRrQJ4i/wJe4/8Mxjy3FQnemSUDWFu8p6wB/+Puiz8M2jYgobQBAhuKq5bWzStj04npOGObMyy2x8zTXDEEFGyE+gxbr9e
# DATA ryvtY9Y+Cm4VpM/+2ne7UNexl79znSugzwYqVt3App0uAlhIr2E+ECYvn9xkNnlfBzZnzboP1xMb28A4x2KCyDVDfYyQ5t1pY6+z
# DATA +Wjn4UaNkI6nHXhnfWah4B8mqyPFFsuh6cGpjb9WpAVu3iO82+bq1yI75v/AW+qXah7VlZTunb9CH5vfgg7pd2BfhmVR19Bfq5kN
# DATA 7uS/efVTsr/D7fufyA8RDfa/fvUfUhcIssNzzVdVnm3HySKFR2nT7keAA6VYkGZC8M8p6lX5Z/JjmJ61NUzQ+FzdtUCty7OhHuAV
# DATA k+Am9FP1208CEu9X0+pS1YQWR+oI9LlTKNcNpxAP7gFkz0CnIlxlc/UEtb01Lh+HwuasArBHjkegVtdEp2ASF8iP2JCrQOT9tLe1
# DATA /T13PxndqSmyu/FxWMS8fbi5W/F2b+eBV3+pxnVxAgnbDqnSl7DpfiW3JNnIxaaMOxJW9I+ol3xEp+qdd8jAUXp4rjCwv1P7nZQ7
# DATA f49D+kXy6s+IqIFLbvWA1HFC7+9/ZP9dPRHwkaJ0aG8GBdKvwINXPSKXt5po4N6qEiC8Vn6ZQP4O4+TRHY8H5x2X2tE/EJeFF3mH
# DATA nepLChZpluQNQTliBDqkUUGWBip/QOe4XYfnO53dhzvbW5+rs4q/1PbaeLC/s2sebO98tLO1tfMpg6nKSyifD1XsGE+HbdOxMtac
# DATA My+OOmoiTaeYRLTriX5C1KHt7PCQIGuLl6mISZKoiIhSPM3UVWnuL8lLEF19fs3uBrArgACzrxOQXiouZAjHrRZXNK69COhdbFZh
# DATA ygmbz761w9UTQAgO2BZ59PvzsRTFVVSVHw2UdOm0zDE85krB/opC8wECbaffkyDuQXRBqFcTu4kMi5QOmFQveY+b4bqdmbTR3tBG
# DATA d4juXN4KM4YGwzNrS+sK6vvIilDX0jqZJ6qKZpRSyUZTuKDk5pNgkAXAQdd4DABAG/EZcSS66CjIscrpLTNhr1eqw7FuiZEsBVWr
# DATA V0Hd6pms3FlMfeY81ekCEs1/VBTy71ECRNdB3TZ8rgXGcJdkUr6zNw5/jDjPtpN2ptkOC9E0MDXBHJoQIihBm2o21FivvdRQoNyL
# DATA QCJjivm5iDynhDKkEl+TNSJRjAlsCL8mB2prNkGugq77/4AOhuhLiKI3xpKEInOdelgHZ1j+KwWUZpK78MlBCvqCPX5o3FIZc7lz
# DATA oq6F+hZn4mmBVLhcR3hqc2E191kgA+M7fKju2YB7wfdu+gitaM0VykFDTyjoSHvSw8XHvSmqChrQRbQ/qmmnLla0y9/M1CxoKzX8
# DATA HqvL8tlo0jO/1U1i/sr9jY2n+BOpPHFNXcg4voYVVeLAn5IHPDGInyBH+E2CC6kEEY5bAlH91V+gyemfyy+gBmTMqixqNeg7xurp
# DATA Zarz8GAvwF9/PMsB6RX+PJ50n53aNCoOuFDZUjBekcZJUwXYK0VjxWCAZCcfPq+BSpaTd0uAmi/yc35qqo5FpXWnqvMQmTZJ/6j2
# DATA QTN/AStykDydtt/KPoB9YENtVI0cPQOvb7Uat/5VKskopMvOQcld41oJJQikqMYjj67CCwKsgyQBpjyFjCadJnQfaEjLbEVd2fGg
# DATA +6xoYZUV9gSuH/7RmZB1ImTMrvJW2AC/cqB21ec84ePJ6MU5qb+pH84hrSdf9Ie9VnrU7fXOU6t3MXNb++C9GyKtaGO5nbmTS9XR
# DATA /NY+CMqyhRN0jeDRhPIoy5qGhtT8BO7D0RDR0vSHSy4aFkgQs6FdhmFsHXh4vARm8jelU5julf4LHduh5vdFwiEXU4u3DMwahT4+
# DATA 6w8dn3d96HiHwKScZn9Ue1rcQvT7CZpvnxZvZbWDP7qv9mrtfhZARwpvCBoPJzPEf9RZwgWgqaNHtxFzj/6+06YdF7MgKVEMueGq
# DATA cFgdSkAWP7c57kOBFAMgCeBTQXgPIWAg2eMp0x2RgO84iIri1HFfVGfwNpdepBSJSpXAI/5b13Shawqz4bjBVYDvcUxBVrIn9H3E
# DATA 4WSI/J0nlKrA83aBejSsyo31xp6/ZTwsGrhpoIEsWfYfXnqXW5xHjeeG2drDvSOzCxaONpF36nzO83fAVOB2CRzi5yhA/AJkBRQS
# DATA vsZr5s/pyVcgTfwOfRW+UhLFX6unv0GmM8khRiInCnJfXmLwIgOXGArVQIWSefPqr9JyMDqTbhMAdeqJUMsEchqxJKMYtko4IIAt
# DATA q08yR1I9ZgkTKje5hYKU5UF+n1A5iqzM6OOwe7LKA9VWG9FTjSYryCyGucB1mnlsApsPElDBX+Xnn2OLTknj5Slmjd7jnXfeKW8A
# DATA gdgv5Yqo3uvMmr2+jgAx68HUoynnOrJqS/FZMfdEZmK6oeFzhB0D+zgKknWbjcMmwpuxDySWIKkZPuSwXgQOrZIpQ4gyU+cB/eXA
# DATA uh7YvYbaXtshuBHgB1rr4cGKMVMhXDGcZOJgBLvpyS5a8tEmERR++pPREG/ENKPq3jClbNxFRCIqCXPgeQIBT31uJv5AC/CwJOgL
# DATA JnQvmtjxZUabhGSP/OnXL1LhVoBLiVrOYFmpLyCvQVdsVp62G+KymJQnjjaAc1D3WfeJ7UayNmAhfUKtXO9dmyNffifZP8kVxy2m
# DATA id51cJq6s+nJaNJXp67/POfAw2F+Bp26z+IsZRMiu9cYAFmno1GYc+NYm6f6w7IuoCZl0n+G+Kst93jhgggtugnso3WvC7rme4FE
# DATA xg+MFztxsLzWJsBULQSXCdQkeBopWrWouxqVlB3njSidEXcBW9OFaqZJ63bpAhPa5S/fopL8ud3hbw6c8m10Sodq9SEFmwD2Cgg6
# DATA 4weah24edIE+mvJBIpA9xTB/qHb9MgahWg0JP0YBkKEC+ZE6HF4wqa3EnqA6u7eLMwXNHad1Trale6kpDvh6wXHkSafB4J2eBwJj
# DATA TFqOYRg7lgknddffiI3JNSiqx8r+Zumt1Lria7DBvpKFJuPRgL3B8JlagGW0g8/YvdAB5pS6F+0VH0E9POAE4VotUU9uCV0LqMb7
# DATA R2h8ZnwU9z067u5pMokF2l6bSDpD8isdwGmskt62jcoI0fCMe38FFdfQblqJqV2ZIDoZF0zoY+BTASeg2znQHr+Ho9GgJrHi+G8a
# DATA 9N6UVsEQDk64pWcbtgoKNUi8m4luHj9rohuHkmfyMfxRo20kbXk6NNlY89wP6LW/zyfchaYZjB1wwSMuLoWsAZ0EYsgCNPy0WJ2a
# DATA utLe4G39kS8GetIM8v7gZIEMYOWchT9hkrDMbTfOTwdp2L9aRQWY9rExfQGHgYzQOG50lPVLZEHO2QoPh8g4AmstTKfRG+TgohKq
# DATA 7LU2zVXe18EdpXOaK16pH4A1HWVU+RuYCv/uDxEkVD4iZzXFKSb5WXcwYJzmW/ztYDQaH3aPvpD1geavM8lpFh1zl9H6WXGHXJ9q
# DATA +o1N4nc+xng+2bZhJXCogOnUKHWqU4ivqVp3fKO1uEr7/1IXtF+BSf3VX7Bh6BfORcxcskxbcI1DRZ8qBbo/F4wBrPl0JYPA+b+y
# DATA Tih2XZy7AVpQI13H5Fb2E6Ozh4kG+qxFHST2g9GsdzzoIq5j+uwICEG2oFPNzwnuCLWfgKhjYLJ+i8azv0/2t/ZKBqWWejTpGdU1
# DATA 24AWMDNZlb3emgtPif3CzAhg1BfTvIuWDLgZ9LoD9eXrzcBPyCMDdL5/Ard0uMb749fuJqZLrqEB+ryn3j3Sfummn2b8Nec8mfE5
# DATA hymrnA9sFzFixMDnj/v/RLvolwSzgyP+ZH//8R6AiMAfyzj+n6PNAgEipHb7Sw+LRG8OMJv+HN1TfmaiMMonrwS8DMa64PIutrqg
# DATA LfmKtftfV63tV6EG/8tXf+53Gy0cSCoFPYOfNUNWzcamH74eILJDHlP+sbt377AI8GLSPY82Imk1yeLy95ymNqkwt/aubU5D2dqd
# DATA 2CrdyIRnJ9YBl8wvrdcM28JP9DD2NrY+2tvfWN/q4I7rPN7Z3dfSGlcpu0FnLNJiLey0nnf7QGZMcF5549ZnTctu3nA+UYu+y0W0
# DATA lOac0cqOhkcanfv8thc7Fl4LwhCDwcyQgcTZlGQ57I77uBIgf9sdXLf77NJHEMDq0EB6ZzHHi/9CZrJXf5WsP96sOycLIFUYY+XL
# DATA 5DPVZOCWY1FV2C3Hta/HtgbmVa/YU3i7h0Es0v1j0387f7FKL61h958YB0eYdQ0l/LWkrkwJib7ueTyAB+juDhjau6tXGoDtv/pw
# DATA kT5GqbyJVi1OuhOyyMzxAGEHsJg3B8pqzh0pYoCHWskLwScjIo80RmD6QrpfXl/hRWl7q7cCBw4s8Fuxlzw7gCb6m9LBGA1gMmrG
# DATA Cu4Yuu3oSa5lDDxr7l7Ak8Z4JUencsmLv7HmeDEBstInE0w+cJCqsR+stq/Wl6A1OcuwVg9pmGFdvJLkCwCEi0tmrie2mkxXXq+Y
# DATA k6oBCgmAFsidloPwi7YzGdWdMmLWfDnjP1kMqbihp9IbpJG8/DsUPf4C/da+BJeDX2BxCsAlVxvtqQAYpF/jp/ScBdcv+eGvDCgX
# DATA TYl35VIP0QYCL2mZUj0L9p7WMrPh3lmMcO6I7bHg3XCK/l+M1/1TOTXk1YkIXNbNmTwrBAsAYj8bC58oekBuWXzilh3o1TlZwul7
# DATA Tkav882Dl6dMTG/NKqiJwVs/+U4j9LPWNCIVa8obTqqmTj1R/wXHadr+TXtXd7UupFFuJheXmDgQblPmJylYmskBKBfHJwDa3FR/
# DATA kDYAcTZpINwt+pFdClToiguyK1jU4tew+G1Epl1hCcYKu75IXC3qek5bc8RMMqJZ34T8xdRpWUjm2sN/ThX949gYbrT8umPSGhRz
# DATA JsYLR0VlEVTxEa9A6hkqw5aFys7twGVgOAl6o7pY0ZuyHmmYdPj0Q+xYK6iaBMZ16FjL3Qnk13B8rP4GiwxfGVyucCNO2TkpTygz
# DATA 4ApdmM47bFmftjSaElQ6x2kAGqGVdlXR6lh5JQSKpKeVVmXZLQfNj1U6wwdQjKykng37gNGAWLcbtQiYqcwYW58r16FXYZs6PdUL
# DATA KIPnZ5n8YKqhwWk0864bVC9fw0stm3ajGfSdetIRhOB4khcnNR2cb3pf92W0eoX11F8rA31BrqcdorMtV5+opzteJY4OjqTpduS1
# DATA QF9D8PXFe2i/BO8TgsHvDxtFPuW8KbWUM+6Q1cMFCELfJ0DpwY/9vJOQvR0vnDNtUaBnaeaZx7GEYx6nb0zyVPAHJAfC1DTniAUy
# DATA lRK3q/bIyvPuZGXQP7RI2StKUEgXD+n4r0arYoQAgrj+GXns/z2F0Rk8D+Ob7ytq97f2lPT0n6XahoSlX+CdS8phX2lnTfXf/yCB
# DATA 9XCOtR3jIgUdNBCZwz6muUk5hSlxWXsm1Wk/yieQSFWV4flvlk4NsvdurzMaDs71xUIAUILRbdD/Ud7rmO1ywJugekGr/VW8wRBb
# DATA xA0g0qGuaKrLG9IZc7BfVttyuJHtdFndpcj2rhojIFaJvdkW2WohzkJMlFNxOKFm6O55KdnNina5mRNAI8JNWpAefmAQbnCybUSL
# DATA 2UE8ryZYzP9OJ8nFC7N9eUAVIi4SL6C+JCI7kCW5CnW3cQJxF4yZ+c++LxrGjP05qnq/Btd2fa35VWVwDR/p++SJ9lvGCP4Z3VLI
# DATA f7pkrp0khC/O7SmYR78PDBVtR6s4uE0ATI7F1Mxb5m2njvZ9i8yso46KrxGvs+eMWWJWRvO+gIC2nAaT75mNfZDucQ/cLe5YlB/h
# DATA YG0CErHVH+ZgJUKxp3q/s4rRfMjNZoG/KOGLYi/pLFwpRtGETKAN7WfOXoEbLbAA9rWPby8fJ85ZOe6X9HJVPRbHhXNuGuFMTWn4
# DATA ttxuy0I0Fl7HeCwU693YP1mXL4n0ennvMWxQ/A74gFeCrPxqY7lCKJQ+mOM5UU+E1NI/vrIAV7Jqu9L9lCG0PEdVDUr/v5IFzdNJ
# DATA ILgvxpiHmo6vF2Hdv2TUcRf+KzA4WcNSZOSxAftvtBCAnzv6WSjJHi12Bb29QbVpRwohYXovsJ7gfuIFI4cBCVfxT8GmvXwXpd17
# DATA fWcVlOJ5S+Nf9l6iD6YUnGrkrN8AT5Q5NxVxoRKuUOC7aXACAiW10GvEl801I7sajzkOwNH/vSn7DnRj3kYztbLSo1rDcg0Fi+ts
# DATA rVNcOv7gZl2dfGRLkVRD+g6I662R9VA15oyjHjPwtAL7Xn3hxXGdUUpWwtOloMym+143o2hQYlCKRqjpAW1/vLn9WWd7/dFG55P1
# DATA vU+yMAIjsk0dao8oXZFybkWD/Fn36PxKM6kNTJ3p0bgE4iC0nEY1XOKhEWqpQ3Xu2LUmZ16EZYCYrTjLNgzbj3z40rvU3Qc2wdHd
# DATA zEpe/a2J3wNDo1PcaNS/QlFEKtG1Zt0Px+AseKjM/yUKx38qvRkqFtPRSBoboGPEjNtr55nO/9u0bipG74cKu2CjvChgKzaSXUOI
# DATA djq8L7btrePboirfRWI7jJkyIESRZ3WPxEQUo3ixx207/xrjwLqza2+qzxxW4kFEw6MDU7ItZwr2np4u8hH2dB1+4e7RaU7XJRF5
# DATA EeqviGfPV2ChYOpxfGL4yxR4t0wQyMj9lwKtVrqST49WsPwKFGn0VlZXq7481ukKrUahgfe8MHxBaBnwC9YyNGMgwSK9oNEWYMpM
# DATA +LsU/jdEXsbgneHobGiwaKSuwL3ai/dGJ9CiCCuc1cwvZXVKi2A0mlEB5HIfboSktLnd9p+stt/MWKH3x+kFdv6yeUEVXjYnozSG
# DATA M0OfgnBmZA0athQzyKJgIziLDkA4dw5neOdCiKy12+/efzq8gjryvwTqCvIJpMShnCWJPOWQb0TzOqgXzKWITFb20Vsv3rbETWlv
# DATA yswf6k5LSNwHNKuRLa/mMLpOtdg+Lj8KRC4ZM6lES0wt24IOi9reebjRWX+gWP/j9f1PHMJmxoGKBv3jhlZ0tBfTVf1XnmWtN5YX
# DATA SLwsOmzGVVihz8vq2jzXG/Ivpv41Y+vE10T8FZUlw/rCVipb4J0gWnCPNLNHEVM+Vz6vk03aMs90cVMRd8EPHjINyUBnMin2QrUb
# DATA BirE70DkNyIu5lTHgeNuAlzO8dxwAgsv0o92d7b3OxvbDzsPdx6tb26D3lu66YiRP17f3tiyxfQbq4kDRxI4bw64hnroTSLFGQJC
# DATA hjoXc1xx2plzGqAFT3+gBx16rbBri080sZc3Wov6yLhzdpDuPfmw8/jJh1ubD/RU6IYwtjtEjgivN2URlAdDCrUx83Lg2l+RngyR
# DATA lqMW8qz7PF+O4HabIMwlcWcK9mpk4wjno+i+4YLaAC5vxi0Cw5PX6Zb0mfQ8aVvGh7KcrJQsdOBa2g5viT4j1x0fj8YR39Q6irpz
# DATA fSfB0FB2HYlcY7KK/ruevlISLXX0tQkiKh1ao6N1m/OHa3oWKk8d7WqpCvXKOj/doJJc8p7TYCxWTipw3S/q8WOS1R2zfjsTB2EO
# DATA hNa1SViMALWXrkGlvk0ycRGhZs0KWnbpLjVvs4CEPtIgvqULHy8NEdcl1AfXjny9bDIWAe/VXHr9NuYv1DfB2VxiZdov6yTH07HX
# DATA W/sAnevwV4Zbib6Phf1xqaXAaqLJOcUu6x5gCDrHugvcs4fGWVcwCy99BLFQEfrOdfL2ISe7XkfwJOMEW3ZCSbAyX1A95GLZSqTH
# DATA HPkNGL07lYEOYgRYtdjWnU1HqR93/vqOWbLe0og2mSuUh2ULGvdEL6oNK9ZjWyS6DXlYaaQEN9zSPb52qFAQCPeVm5H9F/fLroMa
# DATA lcXTWabWs1TvVpSjW/hf4SDVcvxNFCPgmE76B6VvcJxq+W5UYbqkXN3tj4Gm8iZv1Rx6Jw9DNmfbGvJQ2cye2FdFK60zik4plbWE
# DATA JLOuq86pKo0SkNU8RrBB7b8U9lDtwge6ylbQCAbOorWrxR31ggaw6eoxSEMNUreySUFq6E9MjFRnXoW6j+RNeusWf+qRLZwJGb8g
# DATA 495r6fFsMDg6AX+0cX4KZ2o86T9XBA5/ZqUB2hHnJ/WXE8C7cJiDH4dBvtedMlTOGPwlfRIiQpqKGE/I/K6CFTIlyfWxaw2gJeIA
# DATA l0NLLKIJTs+57VJ+nRHWB0bAevYiQpPqmCG5V2dOUVDxyTVlhHkVXU9cKJu92E24TBCQy9i2yHDcy+pYevulf2FeYKw3Wgv0P+Jd
# DATA Ta3acCJ64FrluVUPxjOCg/YF6k88J2HRhP6RLcVT0MVlbqrYlbp1n64ndi9okI0L5/MXo1J0/06yhdCElJNjVoAyEdKFEp8okvHs
# DATA UI0oebK7lRDwO6WDZYRBAtpVMzzJi6KxmFaKkCOe5SCADijN6JBJAG9eCg4phU/iz+bgHpeq18s8QLhazwQw7I0Vb5H0Ue4IXRc6
# DATA oGnPjo1H2+ufrn8fdLegH1NTR6FsMb0TLotuJHOgXRVlWHBEZVudR4RouObvK8cA8JfVYQBhobbnOLPQkYpUA5fS2JQ2XchePYc+
# DATA RfV6gXyDttkVYatjmNWG5ZlKS+CrowTWfJSVRJn4tNx+0A75tVcbMhKIkjD4gQw1Yzv2HUgOiRBLFhIK/TfUCe9PLHAXC8WEBPli
# DATA yoirinOfMx2w2GCmHnCIoogzcFQyj5dNKhcH/aY/7OUvCPwmi82zHurZRNEEiwzlxTrI3N9ksvXgrySWm4TBmov8RFkFGa3D6YsZ
# DATA ZIpXEYZTh78dIJpYMQM8TTkKOelTXvD+0NPvgMAssKrMO+VYMVJRryYFvhqlHExVf6rO3OYUhVj5XeZj88WBpHz/P22INChoJPLH
# DATA nchQktX6G6Gjy1wAV3a4Q8EbJ4TT2IQ5n+N9NANgjaTvSEgWDZpquIXz23YsWXIRI8u84QLoMQhBHBtQsKN8WR3SSS7xw3r5uDA/
# DATA Dmf9QY9h19T1AtUq4Dhagal7q3aQLvc40wFPEwVLUZUYpYA60FuU1dlNCONNUMBty2YrKr0RE+/2zqvwvhg6NefQPB1bWSO7QDkC
# DATA EqfuPIDUZPmL/Gg27R4OELZtM41mJ4PIDIKnw51lWmqM1c6DlYH2abLRMrE8Jm04EiiwRBgf4BIzBKWHJDMmV7I8MQAXYbIQm9ut
# DATA oSYUczrWKV8uQ0MBZRnNpq07q6usoqZ8juLDPfPnhpu48Sre4tLcS97iEo0pefkr8kRa1vATr34aDUewWE6/1Li5lFyJAx3+ERU5
# DATA EBLxa3XUMbkbXheZ8il5EgijzGbEocLl2QmI6lEgb5vu4XDoBjmtJNSZ95ahWrqRc5xvFk0Qw/XxHUXEdK6DeON+FtmvkVBQmXlF
# DATA HUxY1bbtthc2is3aoNHUBDlmC/PwBQ0ski8LFDYOfcaoy9fn0tfjvJNTOoGKC0o6mbomG0m0Bj1MCo3j8BnZhzQigo5wEvDwdysG
# DATA 3BITCxcNWi8eSyyRnWT6mllzFVxp5iiHBA6sC3ga3GeMt5b1OqAKIijRPAyG8bXZbYoINijV25gNMfbitF/Ara4z+sKrLrSKurIN
# DATA VVMXWNAM/+x1wsJC13X/TilpEZHtSF4ncepkEEhmMz3Zrs4VkFygAUscWi45iEhv5HRB0hpzJbULO6hDXpwqBa3iiIFbzmlSRDI7
# DATA J03H3ZRwX26PYgWyhX3eozKKI+4hMBieQrcJmaCLByA0sgxf+EV+LtMeXZGQ21w6ApnBzOMi+IOM9qGtBtqx6Z/Q8RhY1r93LAff
# DATA /Gm1eoYATJ0PqARtd7HVuUC1plU3cKPlk4VF4xWDBJxOYi8EWfnZvNRejQS8ol9+hcAk2ktZe5BD6kUTgeRYba59YByB6iq0xXUx
# DATA wy6wMRDVlWTi8gipn26c7R/oGdsZd/uaRQbGIWRz9mGdAMKpsAN4PM/A4amjSBy0WW1LEniXL7vN2M0CGeUP9oOLGYNimBz4BhMl
# DATA 13jaiQY5F9WydkTpQe4IU1aAX+gpb3orUE/kHHCYOHJ48ThriJhc9YWaU1kS8uLIEpfBRWfxw669yEm1YDDdI7PsbFbRiFFLRJmi
# DATA 7hXKVHUj5dlsnA5DyEpuZTo3wQ19348TgFBsiop/LBZp4Q+7FkFdp5oC4J9sztRY+YvsjlLuqrv+B1et6vXqMNKoW0+gVHIjAB1x
# DATA s80JPKQ4WN60T9FiJal6T84MRlwxCHoFcjD9f8VX0ZVa3WIHuSK8HrOKDU4rhbSN1JHhXTjqpsvoo93NfAjry2hKAVbOmiMakplm
# DATA WSIAVsHGcO9K0zhQ7JD40AHAcz8z3gHlmQGoJn+kRh/nTaxfLlotZUCnQEDRzxKDatncmFrQsYN/XGOq3E9fb7J0XW9suuafsypx
# DATA uyyFwILK0oh8YeJ5W9oFvBm9LXP6AcAPwBuwvhM72kGMEkAbB6qnsTr5h06eSqWt+hojgbDUio0DxjLdXnc85YQPXoRw/H64oLah
# DATA NDm5o6s1Gco5xyT+qAn2JCGajOzE0lVog/HElDLU2XIOzjcP8tc9yw/BOFTWnexNLSNpN1xdBxSbpk4ercgFONhuoRYrzeahqWk9
# DATA V+AxvTjXWlQvZqShxdViiJYWaMVcgc4Iqj63iIp0MWlNRFQsqHQLauoMuuejGYIIOEJIyCYXpCUBqyyVSqJ3KVjSpcWWkW8UH6rv
# DATA N/BPxUXEbdtR0bqXcJMO2bChhfIhvybaPRvULkqBI+0xbUYTzHgLEsut4cFLGvjJAKE2W8hZ682Av6JK0+uZIneP9H1qEZdX8uKs
# DATA M2Lmo+5YXp/m5e/IdKrc5/mkf3yOUA1MipqLqLL4pmuWre15m8ZUXY4KuBlu6a6SkZFe285IJpBVKP0td75huLOGlop2xckp6tWp
# DATA E07Hx0hLKtIAOwFVLmNTD2rpSnfcX4FEXSuURiYlLwNog/bFiganHQPsHkUMDPqHjUn+x0pEnjbQjNihtzXvHbLsT9SMD9S7C52U
# DATA qpd3e5xNDaf2dKQmYjTsH9VA1792m+A+z04gi1hQ4D3zuVCX+boTsMZxhxvwD/m/aYvX2xmoMhSrUzNXEnVbtjKu3Gk8R0ruCWLV
# DATA AjcONcHxjw5HvXM3c5TuKSrxamurt+8mtxL8R81Wea4yL88f1CtA2iJvdYQytQaHt6r0gS3Ju7ZfbI3U8VkH1y0waNURqKYitxmp
# DATA jayGCRWFoN9Di96XJgM0uWUT4NTXr3768tcEJPQVZnR++TsEgfgFKBEjdxJvDZgH8T5FhVQD7I9VGi7KbkcIdUpqn+RhxnR0WlOM
# DATA UZVKIP91WiRPnmw+bPiiY40yDaEnGwSGY/tHHFR1d/VuVkUWFt988UHXdvZwmHUx5XV3KtQw8LEvzXULGySER7IY5Pm4dpsZZVzr
# DATA y/lJCKDjtx5GFEFJaT0vr+ZPXv6j+vtvX37NJmBI+kGwkWGq7hgKyK9NFlWdOJLMta9h9r0h5Jz5poH/3UJg/eLVXwKWiZ/nFUYX
# DATA s9eHnK5c7jJW6G9N8OoXYwh+RjcCm50efRIUfSWFAAVvgJY89bTm+FmDTGn4p6OuxiegULXBVpGKdS/TSMdN9dVVmGlzDFW0QRas
# DATA AmxWy8TMhbneGvJENTRzCOFu8vROCuSgqhT+3VifPJvB9nmMb2pCvm11Or3RUaeTiS8b4HPZ5U9qqelZCo4dI/CoaR1oo5axaekU
# DATA i9JrQbssiNGoX/3h8cggFMcaVLdMAFWvY9Kv1mPcZMDplRjXk5bR+LdWUnG6i/IKX0r9WC52Wq6sVklgy0bqtPUuGpVUXTncFpdP
# DATA qWe27rL0RgvUhV4/2f2yMpwbiIthbToCuEOmvwJ9ic3Hp7PpTN1kzzvqiA9mRf953nk2Gc3GtfjH8U7pUmo43SPcfClpAaZqTQEB
# DATA WolyrdRJxpMuWD/4hFU2cQxOV5Vt8Gjh7s84NkUtzGk3f+pdj6noUCsrUUPRaoeqr924HdjAy328ENlMI0AfUs8KxSamzImviXUD
# DATA xHgbwMN+alwW/4HSRS1zaPRw5KYVqHmkDZicJhwggRCRrkzOx03mxPic6XHT7SE6bSTdHreXCMqQUCMV7EV3UsLr9cG3m1Mu4id0
# DATA q3fHwL9pEfgHX/b5l4145AcGcFD+JsdB/C0TeYX5F0GI8+feT8Zoq7UoVZHUjLaYC1pVzqooQFOTf0nyJSsQ5F+mwyRt6vHRcDpw
# DATA RBDHHcHjl3StI8I9AhY3KujihdpCdI4sZscAOZcqiQvOdh2K7HQe7G6s7yc/ph+7Dz/d1X9v73y0s7W182mdsrDbZuhuVzSOe9iA
# DATA bVWN6CzFqx204AqwOJrGMbyowX/q/GRr58H3OhufudcGV9qJBErTnsMbWm92quQ1qZiatwW1iqme5MMCYhS6xVG/32JPY7CEDqet
# DATA 2xkIEGphO+hU2ung7u90YPd2Oqn10C76z4azU1xw+LM7aOxtfry/sfuontjfnzx5LL0L6Tn9U6MK6smge3rY6ya3Os2EnF7705q+
# DATA XDqCKkk0Uq6syeuEuWN8Lz+nq0TkVkXi89654qKnGy/6U+Eq4EMdUWUGqfABh3bgPueWPDE80wGlL//OXjXMZdLcOwJvnajb6RxX
# DATA U0S6leh7Am/qd4AwpajZH/zL//77/N9pd/KjQ0W+xuffXBur6n/37t7Ff9X/vH/v3Ln7zj39jJ+/8869e3+QrH4bEzADf37V5P+k
# DATA 6/+dGyuzYrJy2B+u5MPnyfhcCQfDO0s3b97czbs9RXZwe6QFQmIiEA9GW6ACqEimJ0oQf3YSi3BU5RuqliVmtfo6qH+DZRWIHRDO
# DATA 3lQ/fZZPUQ3DPwGfbtA/1D+BGem/R8USulvBfV4V0RwdLmy6yMQ0poi9/hPa1H9LrZD3zOmrq/A1T2f9HvWB6bbuA+onFLMZdXuK
# DATA vx0N1IAS41FAShSjoTC3ZjVoVuco0QcCtxXb4jTaqokxBHL0e+pFS4TpkPMVyiEcA2ijSZakg7OvY6enMs8csMNi2usPG/2iO506
# DATA MJWsB3JHkD4iN+hERB+qaid9iCGhC8JoqCQIJa1RHqZT/X0zccV77hIvfYP/rdGwkVXSyInh9Yfj2VS/NNO7PdIWaV87D/o5/Y6V
# DATA 9Dw0ChajNx0uXoNrL174lfA0BqsZSManxTM1/eo4qC1fT4b5mWpj7vxAw6Z+9ccPEbf5PhwcPC7HFAuIalKIv7SDWR/3bQ87nf6w
# DATA P+10uGek4x99oTZC6sAqWZsFaV1MMCz01QlvaBRHJ0qQ0C7CF2Q8MSgnl0Y7a6NnwYTbgBNvf8EanYFjEf5Skzc5pz+PJ91nsBmi
# DATA PrPeHD1Rz7p2DlDsHc2m4gyo+TZ165rT+HhaLY1Bg9Yv23sz0LXb7zRW1f9bg8EOIEwbysCPZnMtvVykx7v56WjKtK7QiiEK7qGl
# DATA 7SZYcbK390kynQ1hZHAYoEQq4/8Gxw1cS/wLF5RWsDFRYmJ/jAlweKXdr3gfovPnZ8sfjSZn3Ukv7y0/nozA3zaxyynfqr/gnZ2B
# DATA S5o7m4BzgQniNGiXbocWspmJAwpSvz1/8tgZDBnUuoH9hX3h1Qye6ssDh184kWwIri7mBVyUxxiPLeKqV9iT79YtOY9OhmG7GO5e
# DATA 4LIH6fpM9XDS/xHDWICe+sNc3cknSNPs5/a+2J0C6rDvao72ryg4kfio5h9o9naHj5EuwrTQmohrGr7NGlw2i4/jAYQeD6fL+5wm
# DATA xp2oF8tnZ2cQNnS6bFqlPE22xXBmHY8PxUNyRaFhW00gpLl2R8ArwUn9eGOfjfJr2QJO4mqjhDtsV+wemB8w/uLWgQlswX8M2W4Z
# DATA 8u3gFYWmNLx5i31NN3xkCNq0eneebVUDCzAOjGPZvHNb2zWFebPMugk5bbiiLHk/8b+dZ3T0iReIcLo3irSM1H148iwv8XFktixM
# DATA tLonMQ/6K9kajQslSRBRI2GVsdk9TrJGb395NQONu3v7u/Xk7dXb8J878J+7l1hMb9j3ktvxpqVFUNEQ/UF2NRzqqoXBzZwcd/uD
# DATA vNdEjpFo33E7iEzGfUYWohY1ddaTfdq8McNnxeT93mdFfTLMUQ3NE3MfrM/gd3Oqih4lj3f29mFXoLOtHxALnVO3u9MxRdhZm57Q
# DATA veCbelJDqItjtdGnmeOSUswGcIh704a+sSBwpld1HQrAsx+p1huz6VFMo1ZaWb8YAWHtTqmyBgNx1NIfAOt9a3W1ubrqxdtQXY3p
# DATA j8CgFY9aNM1xWV0rfdOKdpjPF3/RLXSJml+6Yfuc2f5yV1WnfyDM08Pn+UTJoQW4zxd/POv2QKYbTbuod24Blk+3PyTzlfGqh5uf
# DATA w+IJ0wCvneSIocVRgQXDd5mJmtXZYIBI1rVJerC+/IPu8o9Wl7/bWW5f3KnfuXepvvFC7kvlUxJ5e6OcmPVxf4rSe8/mL0toHryN
# DATA OcnVhxhrt6TjdmZF57Q7RgGF7kQgoKw/2N/8/gbaTtTNS92dwPcsfbi5t/7h1sZDlMP6p+o+iY+3Nh9t7tPT/MUYTJLwdOOzx5u7
# DATA 9HQ07JxQpmdbhcm9bOeOvaBMUkDbu7kzMiQ4fNYLJLomspRBT+vQDjjXg/rYNgncuIMFCCRxNat7JeCzznTSPT7uH+kycllXk/da
# DATA 1AT88d3V1XfWvvvd22/ffefu6ne/u6ZvLVgKexApNG90m0N0+k64F2rvzuAGW5hFBPf6Z+com0VG1oHdO+3oYjSIdDii52nWmI3H
# DATA Sha2AH66PnND2d7p7G7sKeqr1vLh+ufwz6cbG9+Dfx/tbO9/An98vrG+Ky8rZQtVqNZGEwhRwOYT2y1yPetO4NAhAkQ76BFwAWxI
# DATA egCY0dt+3jf1GNwG+Cw5zI9GgB1iCspjwAmiaMcdwEwe6C3Zbsvdah9jh8zutnYSv/Gd7c4nO1sPof7zItFn4D6aMp/TcQW+1mPl
# DATA urnBAUJ+fmbpiCVQ5JhhaBR+jqstgX9+kE9GioF2h0UCUeJ4YBn5R5KKRrLx4qQ7KzBu5OiIUiScqt8JNZDwAW84F1zYzO+3/EbN
# DATA gVOzuea7YPE8456yFEaTj8t4XCEujClUEbZAzS7TOXNBvXmL3JB7xHNb9JdsV88tTTpUavfNfYtzlRzPpjNcqiEYGosEfbetXkle
# DATA r2Nb1RoSodsVe+hJAc5ulIxWCTTJj9Ti3lfy8lRd66mLp93zRLU6JF7QHSBES1KMQeDXtKP7DD2alxxWfGHZVpMd7vUWb/IaGNq+
# DATA DhdYK2fQeaBXKeXTtDSIH2uj0G1F7JbXbi/fWdu/faf59nfV//0gQLxJuadbsJofQtS0ao9JuPNuTxOOpplYcLxBFrYJ9HHYHewB
# DATA X0fkMhBXQTXaAN/AGvL7LAsw+VJhTQQ3fjMSRQoZRjeNcS7SPvc63WkaiGkH+u06Ib77cye+FTnK+4hwZFvgZ6nMgjoTxLQFERo1
# DATA LpUly2pNnw8gIBpnbfRDcnsoTrq90RkETBdiGLaaq5DvMWh2jkaDpjgLLHKh1pXxw0j7LDw09HdK6sK0PXUdcg9hyDXba3LdwJ9P
# DATA 1MKB3qkmhqI1fXaAj/UTLCmH6hUvClvUBVnRfdOsj+czyFfn3he0wptLH+hayHWURumIyVB7JNC4WqNt+mbVkK7KUeQct7PmtqB7
# DATA 6p4GuoZkbroB6OO7KNuo2z6VgF93bi/S58e6r0Yf64iqUkzleDb1J4qqk5xTzLukk48SDRFOUWAqCJYq3rPtURJuYanZlXlRhdTv
# DATA oDuVa7WtLCt86TrqvSYeWQPBdYU6VYN2qj8Pltfa/j6pvDas3avfuwv3BtVctsjCSNgBUuNqfV83KU7ATAQ7gnTGnE4xdLjmCQyX
# DATA J8UqcN9hrPTsMLy+1Q1nM26amIWYb2Jgmxn28h6P5jvJA7M0iRKK1GaZoopSOz8m+XM1hrOTnOo/Rc0NcuAuQNaBnxdIMHwhx/sj
# DATA UaJ+PuihlOlc2ezBCcmKSzmQmurRWn5ZjzGwMs7VNkSRAfOpVw5J4jd6XsiKoLcZuO6CVKPfInq/f9/GycdLq4Gij7LvdcygeENy
# DATA KFOvLBKY7WzdanL6z4bIji4KNbO0E1zVRuFkzyrIlQYBBs3hiTJxxBK+lBsKOJ7tYfSjNhIt3S0by6bJTwcarXXHfefqrcmkeq61
# DATA ujXUPkGcLQTtoJl55fB8We8dDPFxaAKIZCb2sHucg2HMmgkk7pE1fcq4DmMldXLuWoQYGopaFrUHO8RjaBwmtAsgndTR0mFbBeqZ
# DATA UV4E+w5adg7alBSmjnNpefTo+LjIhZp8tZ6skReEW6mGA5w7Vx9QjS2tOaSfiC/2hyjcmTdUvcvYUMaNY2DhK8L4PUjxl5t93nmB
# DATA mxu/CONqoKBV4SBIFSSlWYyq4vSz84EGTVaXOTRE4wrdJ22gfthNEGs0Uffu/qiXemGp4KnOYMkH3Jt2GKEdqpwyQnj0zUTl/X44
# DATA I2NJzqIYNY2RsQWiLkIf+KT4meRVM+AgW4v1I7tPc6HvLvDDWVGQKbAEIgrgkrh9PlRC8Rc+K3QmBLopqnk/VkuZOkV7Yuph0xpZ
# DATA zi/qvRF0L17pBlbBd1BQeudgnGKdBkaGOAkB2L9pmVrWaB4XPLimPq28cZvUh0uHYmARjbHIMJNWl4yxnuSaOpuOZ1PEvCvOTxEr
# DATA bq6GcTcnbxjTZdQGwBocgi1Z1XM4Am8aqI0Hacu2Io0rujYaPNeGP1OW4WUI1LxgdEyMG9A4dvXEx57pH4vv5aDQe3p4XhNvFS+A
# DATA +rNFVKpqXOoGn4Cd4BwuMs4E6EDMonF0ojpUE0RWdI23Uwt8JWj89KRjvB2k5CuKORwJ7O/C3YZgsR882dvvrD/e7OzvfG9jG4jr
# DATA LoDNH8G6gEWCzMOJSTSvVcQtp6pH67s/+HB9u/Nkb2MXUk6jBo91pt2eEp5UDcalR6TDNmJ8vLrH63t7n+7sPpTV6U+gT2JyjFMB
# DATA /zQsAyQ0wzOwLytY1BwLVk/oP+Wdrmlau2SrPPJXkAkASqFDFRFfwKt/gbHoVgEWZVx9FiWW6RNAtrHs+SDte5KGvIzANrTyT6ul
# DATA vdbpiw5WaAUfqj+brwamz6m8vVHheYF6xIhSuw1grK6YoO/dYhNj/5D1YsZVC+BWJ0tlwcLCgRVZNZvCNioCgsfdczDU1qVq17W+
# DATA RCaHH1p9p/bg1ncydbeAa5lv9aWII3d1ScYTD+q6T0L2D6FGTGVS/nIynqpLiy5kqswW5r2CEuBUEgogWfp7/ePjHFH/6EZwHxsd
# DATA qTkDXqIkXo8bo6s/M9uLlLuCx4LnPtWTrx7qP2WIVjM63MssiGN1h+GGs2q383oCDhylHuhYHW4q22XvgPsCBURS5F1M+JbM81d3
# DATA e6h1j9qGwiSapjW9LGXQEufdsmU6ESn1HiYN/1BPcKM+wvSa/s691Eo9sCsds6DQTC6skHEJ0mG3d64eqhssxinPDm7qBblJ6dhm
# DATA GqkEimvdLiXTOVLiCX065zNQ1Cm2PS24eep+dpnKLqLyBr0CmWxQ8h5VRdMY/m2mLcOTqa55NOzxJFc9eHYyNXZzyRHVfZ2E50ay
# DATA i5aPxC6DG5rUm5x3lNDjx4WkD9XqqecmuJQM80QGw6PjwkWYsKFzRVhhzOTUmT6QrsVozJ+eqEMCXfsAd3qiPgA2h/aFc1BY+916
# DATA ABt0UD5eiEsUnWHpAxTzrB0GFXYblaK84PoBTSP+ssmrEG2F111e1JAYgA2UsqAxmWjf12bsCFksp+sW+LSa1lqX2gioafRSV+pu
# DATA 5UlQJcIDHVZLkYNqmJa5ezPe2neSdeubBPYVJf8ORordso4pMfg+5IGOjsSAfTM86gNoPaL6J4dKQO0NzukO2Ig25IT5v/4Ux6dZ
# DATA X3s19+LXVcyr/Cg/4PGSNhtC6Puwvyc5nL+xOefTkZ2PKEYEbHVjBUnbmieEY6IsuIt3XVdtz0xl5TGXufmsW9/2FRtSbMUMG8mO
# DATA 5tcO2lps75UwST0APuPtKLtkWTjCHgX3jjA4VoYyi6OmSrnh3ifrt9++t/fk0R76tVAiPg6DaBQnXfWyNvaAjk/yF73+MzieqOZJ
# DATA kHmMKYur+v10mJI5CCVg1MeLm9uzweiwlt5i0p9lLg8litxjLsbTdJO30M02sDrJGWUh85yKabc2pww9hAKW6/hrMZfRdSeosybz
# DATA 1/1ETDfqlQpseqYeg/WdRS/mU0ryo2M66uGhSqOIBtcCMwjjs1EeAofa1EcUuB8pLshO9JuSVtyr1EItkeZg0Qbw6rIMVxeNkYCe
# DATA cxy13lpTN/RYIyilhSgD0vdL6w5tZeJ1WXeUeLJM+ICxYPVYT87RTFAeGB98oG9Cy3wTqvpah6pHo9Rhp62hlty9A8Kjt1dXhfyg
# DATA I87tZDeTtf/vJ//b2+AHSPdNY1OM3OlMYiUO7p0bZDsv9vWKdxERIIvuw/9mb2f7IaKxl15ViOBc78ZhnhoigylgSKpE+RL0NuSl
# DATA 1xBmLkEAsHklDQPQr6qixeFQqtmsPJ537X+EsFc/kc+3H//5zto7d9924z/X1tbuvvMv8Z+/3/jPnbNhMhoqYXqKwGC9PHk26056
# DATA Cdor7idf5PkYo5zggCkegjgR6Jdybn2gnqsDCcWjkaB4w+MkeCKEk58Q1oSJy1RHcTjSP/pjTpH5+pGhJ4P8hf0xm/YH5te0a2I9
# DATA bb4oE0ean46BVCwt7YOLYaKTkoKemCAUcbbSpd2dnX2tqSfsYFNuGdEYDeBKtvRw46P1J1v7nZ1Ptzd2O/xlujIaT+1H6dKT7U2v
# DATA xgKJUo//LWugodHUsqUHO9v7uztbnce7OwBI6dY2Oz5bkfkoGz2/RliiyQh6vLe5v3HdWgoS2B9sbW5s71+7K4M+hQQ+Wv+sAxV0
# DATA Pvx8f2MPnCJtoIx5Cc+VCI1T2Nnf+AznN00Pngz70/bSQyHNWaU/bn3WZuGaLiGObmuYT89Gky9APmiwR1APEmRM9DwvURqq1qmS
# DATA ZfpowOZySwecDbS9BDyzpS6MkMhyaeNFfrQHboctcyb5PCZVG2cFe6Vot0Y2XiKXSuwmcKqWknmWDjYJFrq99GkXeN2H55GOqbnQ
# DATA S7rx0eZnMDsHdia2YSYw1rH9FFJLDyBXjX6kmOkhrOjToRSKCbaiR5NoSsAJKlqpXvr1x4+hJa+hB7iyRWo3CHfpOD24sF9eun2h
# DATA /ZDsP3gc7wjH43IxMlvYDlkj360wmRxGlTnIu+QcEUtCh7IHh6ABNeMqjrpj8GHtkMxNDyuyFVPr+F+Zy07fUngHOtEtxtXU0MhG
# DATA f9xxSmJCvr5JBrjkhpTAzbr/YpAjFtFqghkE8EW/6OCGOeoWU/fxDDP+4g3Kv61J3Mv1hIsdccjv5mOoR83fMJ9KV6PUMb+CUEht
# DATA ZSbFp1paMGaqSkwAPQHG6oHSO9LTdU/7A3QF7o/vYRRj2kzJ7G8BYPvjVLZ5rA4C2eX70LcLpPGXycXFUoIZ6lm2hN94CQKpEdRU
# DATA J6ORljuVSDmagA/V8tqquoeAFfcc99t4el991T86HdOnuboOLevorx/O1OOxuvFwkef3qgtdXuoewW/qUL9/jHf/m4PRTW5RPb2g
# DATA ebhMCtgXyQWO/tK+701GY1nfMcUOl4xRv60epapN/R8QFb1wlGEYp7Y2mQ1ybYwTBiU4ROnweEqxLxR+jB8Qfl8OD3A99Ol0t7Gu
# DATA qUFLiYF/mJOirNoidSsSH/q7eZeAHrRerjsk71XMd52ouqk6jSfUHRZ0UYR4keO0l6MnRLitnhJsdazjeARph6ag3MEpM7c7PZzl
# DATA I/zvMf43ZUIl2s/CLyrKcnKyI3VZPOsPe6OzGoTA8t/GW3Ad6VHPjFr1kryRjwYjcOBHb0E1qgf5RImGSDBAjoR48oTJZXI0Udfp
# DATA nPOc07y89vJj0egSUjrX19gD19sHgqqoadseJaMz8NsjWboPZmlky6DRVXyC7M6asxeK+PUBzg5QzhqWUCsJoztBL9U/elrcsudf
# DATA /Xh6AXoZnAR1gVX8AvQ6jUdKqtzc2tzeKM3bGZuaAifbm/QUdwZDT86dM1Z7iB0Uc5oUkTRPxuoyj0c2oaQ3PFFoYwFbusaIIFqC
# DATA dtRpQQcj0Ym2GhIztmzT11zwNMi/kZAvnqD4ZrCKDhIVhNcdlvDuJ8eD7rNCs+b7iuA9FYHwVK9a4BzuHDOfmxCfmB6Nkx5eKf61
# DATA bYwoqKwrCw8xERQMBqSzN2exUtga6bsYn3mZxo9PdKFko2qWrtcizxH8ufb2KfVBExuJ6MsiCjsjASqecbVCh+4q7yopbezmxzMK
# DATA L0+4vA6N6NXx9jaadNGHSt/kGqdfwO1pDMrxFjZF3lIYlapEolbawL24HEM29gD7jnsWqA/q9oD6oDUaM4lu5q1xezIdpJlwSphA
# DATA XlvGohojrMzg3DmBo4J84Tn9ofnOM+WoYpzi1JbQaTwRFpIyuncAYaKGKCOdeSmmUa5Gkf3d1fqF/eYyDbJA67QOE1G1IwfKe8lb
# DATA XPNb6nasDtBTk/0dO8qJC2UXue+ta1xQ68mtqiECz1F0QfZae3b0h1MnLNUWgV/33n77zttVO1h7UtD1SjhOqp6DXxdqKxpnJ33F
# DATA CVL1zI2CVg9KczTTZAQ+ffo57fvgNQd/eEXQ7S/yNRDiWqb+6czUGG4gSpW6Yubq15zyGHX5h8nqaPX27ar5eTIEd+/kyUefJmId
# DATA db0yvIQa0tk/hao7n3YZbEUXom74/AueNvY6m3u7Gx/X9Fe6rzga+bBkwP534RhfY5wcBGYHgjZCuHpSBlR/EsjXxBk09MvYI9Zu
# DATA e0lSy+qo6fAz1/LtRtOobwp1981r4hCjPJvWPmgq0pB9cLC6/N32xVr97Us+0HUeUlZJ5WFSuFuYmmA2POWLPtmLixixZtJDR9GL
# DATA TiVORDXWr0L3vBwVwDPVESSEcuB2s7FOJhZTqKSlX0OiiQW+Qpu9XYo4sJCtVmQFt2LEom1x6CTuBeYYi2DwOx0MO1d5Ur+BEZSO
# DATA Iu6l4O0M3pxvaM1lHgJWrpr0u3BPrxO/uyYfM+pauAucjp7nDgO7LjdhNN2mJREVShgtCLD/AYbQwqMstI6CgwC9g1+3tbM5Mtlx
# DATA jLfiV2PDUq2zA9WyCItF9SRPE30Wso//cbilGWicg5j1VBewjl7TKj7w3xpD9d8hU3sfeNoVWG18kuaxWmFFV4wPwXecqNKnvjr9
# DATA ATXz1NNi81NHhf0Yl4ItETVgmN3l4/XljxrNlfZbmVZi1ywnVby1bn9lH2Q+a/VXBXs5d47Cyalkvf5O0tQBGztYa3u4RkCfSLCw
# DATA H91oMW2BCz5RkNPumDCbqJrbbR3dWwcvJvzCO/2Lj+YwH4zAfX46Uh0ZTU/Q/R61NNLlX9HcmNWCaa2FOFT3fhMIECG/DuO4VTuI
# DATA MLa2mBmdu1EyOzB3pjbKP52OkBcOz1PDitR/M4G6iGYieXDnMl8cBvMiHoWb8XgOd/c4LYdn6uCjb4zxmnE74zA7Ky4c0vgC6WSe
# DATA dBVWXzJVc6UPN5YbTXryOm/OBZreg1PSXLpyj7w5BgubmrnLqxIlNioYexrcz+vsxAgHVt3uWZLJMnF3z5auuJB2My6U+0lvd0/c
# DATA iswyS2CDvDucjTtjTFZLiJLaYdJVb6h3JgW8TK9FQZSkreoeFqPBTE0vARM0Gmx8IgXTtKhg2seaIXGP8KsmTPP05FIgfZhs5Qjt
# DATA cWsCvtBFTim/WGIoMtIStSsCiBBLrmVraww85s3zDGk9t0fTj8DjI+LSHcB2MCAR8vut7e/VoB3D6+cQ6GAKWMhSs2D6eSnhOVDG
# DATA MgGSdmbwdICSbmIXU/bQ9IqFDTB9BifW6boRN3SsUi1sDaMbZJco3MGpxMzN9/c/y7J4s34Vjgz1cHPXndN4JRSH7VVUC6QxpyaY
# DATA Lv0AqRSMbE0+ZeHKdb/IsiuvK3JeuTixFebjClPrnVUEV6WzSmHuXoecAxsc8AgfiGd6wQY4j8vO9tbnfiYX+3v7Q8i74tCninPj
# DATA A5tWJYCZHMYUy3x44Rs8tchZ4D/DUS2rlr9LV1wchSS68xfdHRHsssV2hEfsBDqykbxrFAru4OhyaDkUzRZu/oHciQYe1+sBLxRe
# DATA LXro06puy9Pj5Xct4CVvrqOT/qA34U3D+6+Ss1iWLDlIKI5xFzhCVDdjcfz03inw+EyoffS5VfzbQe4B3oH504FvBG8lCDE3kgEQ
# DATA nXGmKgvjcGZ1X02kuhicO8taRNbVDEZzVOxZw03YGEwifiFnkb7iq/bxCGRkfTEvmHlH2pzkJqwTfzuLrUv44oESZHxkWdRSMIhT
# DATA iRWAsEauYgAw3N+aAJw8Dm630AJai204cCiMbzg+Uw4xRffDFcLbyXX4ytq9O+/etfAA8Fkg7vu0DDo37vYnBabELmLwugJTnkF6
# DATA 6hqTZYhBdOG2ZLgeqmKBnSgwOMikTJnuMT7V174SyBJA/DgAWAHEksG0zN1kxuT3NTqEnA8dHHoHvGZa+KdzxCVcDyVwR8ieRXaF
# DATA GIXvMKUe8aZAZwMS/Wvw96QDWbvsfkXjvHle1SwJ+gM1DLUT2VOrSJaX8WtKmsnQDWeUDgBMec72w0MtOtGwknGwKy2OReZMsrfJ
# DATA l4R46ZggRPZ2bHEX+4dKJPgZbNbUcf/SKgqsRefvbGcG1WjaPTrpMA6lGBGqZ2HNrzO/u1Qd1145w+He4XbRsy+Lm2DSA0Izax9Y
# DATA VLPV+r3bl6nf7eptx8PW33iL/gYWnJQrRxgnS9WukFdBqv7gVmlPoEgE0VlQGCPtVNcaxUkaSnNGZ+eQOKrBoWosqj0Z9k28ShBk
# DATA rJeKO6ADhHpNqQMjsPzSGOgyXYkoBfnfQWdORUm/hc9q4HuvWFUhI7V0J0gntXgHdYdqwOexejwmdxD2B34eNG8jntNB6sUKHHaL
# DATA k6dDdhRKlvPZ0yGiBTm0FDYiVQMqOsRUBfkEIEvzoyQ1m9WUgXFRCdAMZJEkmDSW6MRCkDDcalqmvoO3mxrrz9kQiFSCFgmIAGDl
# DATA IX9uq1aviJZRIfivLgSKjKL/gh17x7Ph0XRGYcNHJ91J0Urv/+GP33u/lqVebWBimebFGPwgsVVVPdThlYJWcgSfRhd156YK/lk1
# DATA LMawSTgUtpP4p5670X4r5XQy0cthyf/wA2fZvsP4iv8KtRiEMQO//53ze9H6ocOjCchcXcgTBQN6D9JcoFJDPzMVZ/icwRT5WeHf
# DATA NEu3ibdV+KBbEnfFncZ+jcTnDJ1S14ZBscIv8aTw35Z0U7fxVLXUqeL3dSZfTsCrbY5ckBBF0Y8NQKe2zRRpf02TwtnxWUeHBSCq
# DATA h8lrbbpLT8EPzO+B31O0yGEHMqQE9PfV5gvkH0rOgxGVy/Cbg6h1n+HfZbjuAgmn3qkjNi0tip6mWFaDFWog6di00qCGvRxmUYyI
# DATA rkwnffTOg7fv4VveXE0XHg/nA4u1YQfSoEilA5++BbZI+Tm+k59BEVx3/PTAqdGHnqPyreR2hXLcjFnfXpwas3iFa3qBK5ghrDMx
# DATA nmonaI/VeJh8JMw46Gy6mTg3MZyE2AOgoCDpRRWyGWzGce0OJhgz5x10r5243aJ+qOcYGWZyOJ9NYNYmuEqaL+LCBJd5PDFaRJcS
# DATA X3fcJ6ev5jcn/E4VHfxCifG28phwa06tUzpqrQhKhXKxjzqqFuzjGXn8G2HCNA5om8hwBMi6qTgMaovjmgJAPQHhPos2BICxLOgb
# DATA 4dgPjdPINbwo5kaAx9Cfl+it9dpd6Q4BxUfdMPuEE4eXdd2hlG0nj9G1QKfckNmWtX8E3Tic4gFSsRT8yS0EATQ1UCM7T7xvfScc
# DATA jcU4o7ACz01Cfy1cM2D1bIXzLKkieQbMc+KMwVHNyeVxAL9q1BSlHtKFNEK46SWqrCMFQVMZ6J3nbGG9UhbkjQz30UGUjSGWeweb
# DATA JdmQSRJtJV4KgAFTwo08QtDufduhEaHdpEvROmuxStPK44/co0Qwc7e76SMDMfBZFocIu0kn/op05/c2b6VbQC6xyUmGfIIu3sWR
# DATA kkm0omUp7GV86lzKhIHU98FWy2QDHCaGI297eepFssYWmusIB2Md6nc6eg4wBkbzS9gp4gH4L/qXXhmyWwenGH3xHRMWWctVcApm
# DATA gz2AvgLjzTJH8eICJ9u+Gg1Nf1piOjc5WEdot4Xe13ixkBuG+h1sonaoRG2/dzrJpLo41h2SY0aHFANAI3FmWhEPT10UctdjQqaM
# DATA 9eT4g3SObo8DmkProkUyb8Zr87wUs6xS4MMlNslK2DmcPVfEtjYj1oINfLei0xL2+gJeMQ31aOEyccSst5nc4G2xnYyE2WdYrLjP
# DATA hMP3OAEH5o/ePxrTqUA08sBR1FB/3a1W4oYJL+Z5EMOy8hbPH6FdPhuDnGULYVx5S0cBzrG101QWy1eumba3g/uSvzRujH9kbfi7
# DATA qyyOQ7DCpfF9vHwFqgsORxu0Y/tfS0vc40ocUdK5eobj9ArOKnNrC7cUe6Pxzoo7tYR7Vg+4FUzCIhvSX9da4AnGrj4xR7Ayf7Vr
# DATA bmHPcy6yh2m2V+ZvZWNZofFqqLTCZ4uD7rCUJWqeWRescAF+uqSjsvxsaILrBDcFbiho0rG7GSMw3HvY1jYZjfvI5gCFogFqNYRm
# DATA quFPjdrW6MlMPuC2oBhPUCvXJT1w436nk3zQPV92nEaXwWm0AUilKbkGNVywPukTmnAnjAvzPI8fcI3UDp7lDkeMUOCjFfCftf7Y
# DATA ppYERVXaSFEaUD/QLjjmlPDjwEMpptUrc02yteEVRPcDXKggzEbdKu6iR8MY/kQlFJUQeS8bFFiazZsWXAU1WjatHvOyXPTHlw2I
# DATA r1wKswc7JB2L15O7q9+9J4dsBLfj1CCLPB0aNJHHo4IRRQpQtqiGkuXjakQRt1+S0IZoCv6EKap2z0NV0D57QOInFRGxtQ+aGBT7
# DATA Y4YXyALUAhtJpFb9MgkZgKreRtTevXuHQ2kT1qcnNydHy0ddVYUarlfbsip+06HcYK9VtPl5d9Lv4mrU5obzqm3CXeV5uUzc/lTx
# DATA rOP0aMpUB3PNsPmfslBWjkStVNh9TNXZsXsJTpG+TvN21y/9m7hDPiBIK2X0AaBN2cVaHe2GOiO036SdsMjmuEsK0zFK35XHyelh
# DATA q+Uth5O7RzbrHkJ/EhxbSz/qQIbnS3Jn7IhTURjQWzQgfF8xxQOqBI9QKLlW9DTCYMEn6rQ7AT4KjupEP5DbI18we6wJO8vXUhUn
# DATA apKPCJzgMDfIsekVrhfHSlyAJok3VtkRqT9qG+oY1WE/IF/A4HwXEipHvBARmYR3Es4q9wTeZyKFI3xWcp10RRSAdkp84aTMTnuS
# DATA D8aOHdvxhLEGFd17Ll+m7KjRe9eAFgVcezr8BhDXgBhA4WCX3azGLFOdQesGDS5awRVQzZzastjB4aUqmeYF78HU2QXWONqmcHJy
# DATA pNFSIW9p6V97QHVSSB2Mjgw8AQPGHR8NpwOy66uXHfZE1e3DszT02DJFTVKT0CfVlGHH1Ae7G+v72g919+Gnu/N8VMGKck9bUdxY
# DATA CM+n1Lb/+3Yodb17r+pZClMGUMR65qQbIq5T4xhXULrd0nOYr87GZ7b4OfiPxZEXAMwBTJTOtMV1fB2KytARGIXrQKSfRi3D1wjf
# DATA LMew4SAjfXBEdHXRxJb6EOdliIx3RalrqSjW48rA3VvwoZS71FXDRMXQlCmKTzFYtZj5rUXJ1eydrrV6HScs7QJc5X11bbPeUoX5
# DATA Q+rZhPLVWBeXglf+9fUqHnJX0MizVXV7JP0NQy18KGbctxEbX/QVsQ2dLB3kn069+vIOt35/jbNw0srOk+/CdT9hTc5BMLRRaHUw
# DATA Q4CdSn1rZ1E3B/y4bvNKLG4/9jdrz/evkMjxvjNKtW7EeoXH+NO8zVO9gSr2SNVEVu6F15zE8oksn8xIL8pYv78rS+bbjaosbNRO
# DATA SKkXhhi7HnnmnqB6qSy4c1hLCTz2aDpAytwvNObashLoULk4H1ZWCGcC5y9Nr3NQpd4LfKIboNv8Ij8vapJDxjhGaWxpZJhd1fxw
# DATA Wd2rID+L27iNk1I9qM3T1dW9DkXTqti0C5NTVKMtRbKlMHZ6SaoKmQSogaDI+kZfw1+Nje2dje39emJ+7W88erz/uXmw8dnm3n5V
# DATA /pFyUkkHwDPM0gIqck+B0sa3hhDZDMK6zr/jUlDGGgR4Ox1cLFl43YBhkI6eGIA9+fwgwGcSIK0VmBS/B+Qm1SRI/AFYBN5DHFyd
# DATA SlsEFQ8wI1Cs9l5J6XoOlA7JyLSqfj5GrJVySNo0kV4GSeOI/Lw/mhWdSFxE9Lol4RNQvRsvZSYHVYscMOJsD0RkkI2XmayE8Yu/
# DATA dCzLzqslARhkscoCNui+biVonI71xrNSu1OmHbxiH1pPL0gMI7zu8SQs9lGi/bLoG2fUoIoLpFnPEY3OdMsF4HWG8JoAnkDG0QYT
# DATA 6ALqSTQeCehwO7CTYDUuuEE5dOACp0EAgIwwPu2CArEpw7wHtCWD9iyGVtg/7bRKSUSsETSA1fHhCZz96WtF/NriaEJOFT4MQGTu
# DATA cWN0Ougk0XFPbCBDXrC5t2nMkNZvpJlI/Cz3aDbdXqnXdvc2xba9jON4oYDlHEN3atgU7Zy/dkQf7B/GljwxBJoWnjPPZyGLNu0V
# DATA agdnNixSsjLOEUD62pudjtmymfnrSWpXo2C9jjwUliR3mNcRCwn+WfriR7AbAjHK2+FChAr0L65qwlg6EFi2gUGFMYQxPmCVOfMW
# DATA ljirrekCeUN20b+VyEnTG4bBfeWGLcWN9k0QavgHSDfLB1h5IZi34BG6vuiOK/lUwqM5qbkwC9e18nPhey/XEyFgOwmqUDSlQeO+
# DATA 4/EriRfRSbROKmVq1Vsm2oe6LXA5X2ZHdPoOuGZaF5EO5gcqCjGUqj8VjRjotnZFt5e50coiSCiXx+S8F+btWp378bImq/H8V7Yq
# DATA FL6ralO3db8jkKkrXrg/RDNH8EFVA4HKrmzanBBGnbuLysYSeGGqLQ3p3jILGipqUDqiNMooIpUFATqAZiDAN8uzTaW7LLJ5WRIi
# DATA /ZI7UWYlpZuQDAmm1PFW4HNFpgBLiAN9rNgXDsnvi3cMJL6GE0Xr9cRkoabA1AUagxuweyD5nLoxPOEaYiHyC3X74EQP0HeVqtJ5
# DATA SrT5irQ3okyLqLL09m44F4aSe0IYr5G9plegO3eMzHaw2vaSvDmxDChpYUvIxlZNhdYOEN8yuh3+GVPLVe9Yj/JadJ/Ka2kca9k3
# DATA /UHehOP+CwhQUj1epkUVgDzPR/1egeapFTRZTxTnLxS5nYwKmylgUjRKlQnfwgVfN3tl9cO1+wbzIQyejs10UaOnY+T00HWgojK8
# DATA dmkOZHC0uCEwspNIeIj71B4QvAXIpwboohbbwMwAtX7qWBe3tiOIuba3RXPoUKlmmVBwHgymbHCOXGWa+cxCHbuow3MOUJxIXkkr
# DATA 5JNQk0Bc0LNK0Aej3PAZntBwYLCUQ6lYsVpJ6JqL0F7tHnvtNGuysmqDr5glKChRvstRlT0lgeu1XY8HpVVgG0bLW8/a17vTRrcc
# DATA Ss3eRhOZAIKd7+5wVNZFtnkwo4uygDe32SsztNMR91frjQx2Pqpi2VyXxgtFO1KuGc0WsFCUkB+6qb1puuNpL0jI9wIcKrYpyqdl
# DATA Fz9v78jkSwFTMVUskNiXc/nOy/8K6/cN5X6dm/91bfX2vVU//+vq7Xfu/kv+12/jf35SVv27mF4tP+sR3MyLaLZWTl9vfk5PB1fM
# DATA 21pPHs8m+WPAWylJ45ofKbZbRFO3npvHkDRbnZkH6/vrWzsfdx6v73+iWbLVbVsbb2rORkex6O5g9IycEsH3TNehk43e5kyjMuHo
# DATA o/XtzY829vZtRlLwfMVXYJPdWqen9+gRBgnqHKX37ob5TCElh6gd7bib2x+bb9R794X+8N7dSOdMqYcbj3Ea3l3a21c96myvP0LP
# DATA 0IZJgUOUcenf7DzZ3V7fihRYFvnjuDCKx5GqyM9xd+PBxubjfVPA1nTYPfpiNuZKdrYedvb2n3wI9rT0vRu9EW4y3EDvvwf/TQbd
# DATA 4bPWzXx48/33APAdMWOKfNq6iZCM6ilGjb3PQRHvrdDP98b6CYjR1mX2vZXx+++tYPUQ8rD5cGN7f/OjzY1diqc5Gp2O+0D6EUpL
# DATA 42ghjNbddy6f/kBtjU82PouUPUYM9nt3qcz+zvc2tktL3blNpTY+29/Y3tvc2d5Dk0oDeoUhMEdFgf/+kP4pnj/Df6cvpvwYBai0
# DATA 8YLLn+WH6qj2jxVXTC/V7j8adNVdck9NNl297C3MKFULHXPVCWH7fMi+uXB91VB9rOYyvUkfPnm8tfkANiJkje98b+Nzx4AQB+Zz
# DATA Qfm47zAThADajJrRhOaB8PoOz6eBXwkDI0bhPr14sAXw/zoCAJClq5pEGmPBF0b+MBdPd/OjGcZPcN770DUkmMfN7e+vb20+xFlU
# DATA dyCkrPiNnh4kcR56pQcuYbPFZk6uDcCEYIxL9WvtXbz4p0+fYhwVvqjo2JPtvfWPNjrre3sb+0iC08zB0paEXqZHA/E7DqkNlzvC
# DATA OL2h0TU1EoYB2QY4jLd9YCqIA48B5a0v/0Bj5Zk/Ow086N99G/HyupNpFEYLXsAkXFAMS6ORXlLo3GQqgM0aafRjrxu1D5qK1f54
# DATA PBn+uDt78ePhbPBjRS8O1lS3fjwYT/GPTBV62mjcyj7gXmG2x81Qdj7mXrjQ45mJ6ytmx8f9F2r7nuWQoIRvvpYIZddY0QhGaac3
# DATA QpH0yvvOWVbee+8nt9++s8AReLjzaH1zO5YIyhAzrLExgbzIY1wftVp02Pu9YVf91Ge/Wxz1++o3T1QZZOBVTqjunjyjEpOPcx/T
# DATA cDWiSwW+o9oSkjXdW7vUb3CXKFYntfflsWgw2VDWkm6dYqORZll21YmP0mhQ+gU4yI731hsA2NebHC5IpqaG2mkno8kC+5rQG+y2
# DATA /u8dcB+mQ124u1NFNuEFGB2nJP7Cs/6hmsoCb+yguH1xd3V1DsvGCdr7/NHW5vb3XJfTOB5+NXb9nMbkoqxvP1Di9c6u22htVJBn
# DATA JtyHEaORdPjlTUb97SqR/qsQ/BeZrU93N9EFqmQIdt5aYt6EQ2qBbiuvP5vYme2d/Y76cOOB6sfnV+4Imuqvn0pg4R6q+p5sre/i
# DATA dac0G0CHLBhEUTBGAduOJe2QtMeqMIPDbY42h3Xekke8nQWZju1ZjqsFO6fdL3Kbg8GmjEAsu7ffdrpt/yw/VkjRbKsBWcNGcayi
# DATA KTvg2By6PaRxQydKpxTtKR2aFAs3T789N7xJqWMNTqywQLnDDj1o1DG3q40nnrMGU1fVm85xr0UtBppcO5CIl3ZZ5gduJJL+wRyf
# DATA 0OxU0Y9K5S6YpygXsIxCcyel0vWpMgzN7gp5AngD+Lk0yg+O8NOhTNgtb3Y0oxmBP5+dFmIvwesPN7fXFQmClzE7XUfk4MDmMpEN
# DATA Q8luefc0gvhsohepxII5MTTosiBe9pEbmmifz8t24dM11O9sbT7a3A/zW3BvyzJcdI+n+WTu6GJ5MNDf3Pa5PxzVvSHI36cQhdIZ
# DATA Eih0DVs1X5lf9JH5ab6pEK5w/A8+Wd/+eONhmFqjJLzWITFNbxObdN2OqVoLAzeMMNB0Yzddy6kw3sU3dPVxX6qmH0Sc9eYN7yOx
# DATA Wxpke0Qx9mCt6SHE6mwZtg24AGLlhu7EQnYrqUKUCmJLMdG1MjRYK1quKUmVJXW4ijBFS2w7d+VI3YDmRFLTvxH2V5FvSLSbzQ8y
# DATA KqHPV7Pqzd0eoTFOHmF3vsWbCDulcxbwzSgX5zUBLZvWyddi6r1x9xzKALciLDSh8ndCdANdfnXCpkXu9UTZuM5Hm3t7m9sfh7d7
# DATA p7uMSNbS/fZVjRYa5emEEPddmBoNDp7qZkHrB78DFocNSTwKRsHWehYu4ILwU9pNfIFYNPwU+N8cLqc1Ac6cPFT/SlR8VXzSHWBy
# DATA YGjjQIBzG+x+BjoCsBM0hIKBinw0a/w9n8s0f94dpFkFZK6tpgF4j3Ws6sEIXxOILkaFecUablIfxW3fwNCBv/FYeBQd6L7ftpch
# DATA dTypwYcEz0ufvYG+TLrgVgIVG92XVHTH1dV758Np90VUS634sJrGqyusI32MaMZQMdY9yxgKwjnCi55NKXix0EVGA6i4RDVJmn3M
# DATA 0YOnIp+ycHUDrDTF0Ul+2tVu3AUpf3E3QaED/b7txxm6b72DtdBMaRFqdFawueKA+9AuGQkUFcDRjnIf3qFu37FVXrNLEYORqh/v
# DATA 1qoZFy8n7KM32eoJz3W/h4FlYNAjd3vj6Y9AiBAjjPMfcK2wjQOorO0qnK3xTypZdVksZn5ZDWmsPa2u9doEI5aXr4efNkgNbRC5
# DATA 9XPY7KfdF/3T2WlZig2ZT8NLpcETzjUZs52uEPSYNTOda6vgr1PzZvXOvdWsnWXXIDYytJphFnH2aJmqAM459t5sAnh9R+9TigTX
# DATA G9Va0K/SQ/zACf0e9BBMD7abGxFO8ooIJCIooWgoEdnXXERFPUL1sHGk5C9oCoIGh7pRHp8YPjdmN0r69MXqKiq4dT94l/BPn3hn
# DATA c8Byrj5BGjbx4oL0+5eXTne0YI+jFDYvNGBni8r0VHVHEZ4HG5/sbD3c2O0A7unGZ/teT2jmILSj5s2rqxROMfsF9UKbt2grwqTe
# DATA Xb0bfxWlHhdp93A0mxqbPP5aEQ1cNvqYuidHlwjepgtpOnc3/u0Tdbl8qCTVjzf2rPjoQOMUvDs9xARwOANkazSHorxsYk3N9nWf
# DATA 6PvI0DO74rbVSk6yJtg64SbdSBcaDYjbat22tjbBiBga8g0FbRNBKDUUebK+zoB5oUhY01A1TdTI1a6CP2SXkgt5twkS9NR5blt1
# DATA GLr6ETNC+2XgCwET1tRHwErr4ojU0W1Fw01SNfXkj2ejKXvQZoY0BIfGhqXnAvawgi4xKrEksZpKca4c3ivGmjqfbLiu6mwQ1HNF
# DATA /Hl2WlVh9ffXkON2N7aBLkgxLrZ3aPnQj8vMu5oLtURTrb+mxyD/sX2al1nKVN42MQgSXJMmHK5MEzFffW9759NtoqxasnI7L/Zb
# DATA caCrb5utZ0yn58MjqQgTuq5WRNe1mI7iW1N/B5oLVCTBkGIKh6h+u0ppI6NqSWQPlDZX0GZ/uisH64SabHz2YOsbV3Oz6gdCVEqU
# DATA 3az8pWHjhcR/dTyYFScuolPVdnEtEJ5u2VdFmbULdNC8HEQLeo7bB+/2mnD1Z7+PfFgobtRBV4sWZ4IAitYB9B/Ot1fkakd11ZIX
# DATA rVpaBwLfTDOdFioLbrDcD/XBaf+Ip1Z2pmQXwOkbTbqYSR5PgHAOFe6POO3LgJALHqYN+M9dxUhOcs4uxtvR1Fb3ZySiCq7Q4i1+
# DATA lOeoHHntNLsS/QuTLscj2GNfM5kQFKOYHHUcOqAOZTHtlJAGS9ka8lVAA5j4UpslxlaOzzflzE7gF1FDgjPhb860afAMK02aomM8
# DATA e3EVqDppcI80uXw5ppNGQWFcQT5xeFyeT9zYQSb5kbpDCij86WiK+jkKwgTcVE6yxw2pW6HIosfvm+6NagIB4mMkuVygMR6Na5m3
# DATA 4XVZN6jIYUmOvWYBMuasINVfemBK+R99941yQM6/To3q3O2iM5BvW/zyU+7wyMKhR/O6L5b93csCzxvDJIH3XNBBkYVL/H4Sepg3
# DATA Sz3O4sLd/u5GaBr1zxRA3uOwkxUaCS5QfAhkr6JSaLGK54aPRx3lSgbrP881G9C/O9NRjWE/IdhK7b1aVjaB1e5HuJiv45VVZgGK
# DATA 45HYgeGKmtwiqQ29rZtRZ+Xf66Osv2eJC3cBmKvjX5ajoSxgvyoxLgpcYC8AYpnoV7PS5fGam9BSx7daTldKS/f6z/ICKDVHxTSK
# DATA k+7tt+/Vyuv/Jhwrokg0r+FsEfvfFRwwStb2DTpl3HCXB30g9IP+cIRH0PGJkF+on1lzrsfsIi4O5efQpq51e175GTFc8/H8Ph5y
# DATA KL10LjlV911ANLxXtzVl8x2EeX2wxuZC+Z5fZ4Ls0WnMxuDDVsOG539kZ3aZdMYLfEcKLzNBa9/w4i/mylPS0W/dk+dNjj5gPwi0
# DATA ZzlPOBzeA+pqRX/VZKBwVE1QKjZdwemBJWSPZJtLnFa3sXiUZbJ/Rl+DaDCuwsZ4sUvkT8e3PQbs4YnrjulS+u6FMYiZq2hCkFLV
# DATA K+4b6Q24u7F3pt+1a1pFv+gPSSvLWi1UzKJay9rs4LW624S2u+vZUe1jbBwf+ghmiB7gNxcZ4oHt+CLWQv+TIOjHaBuxIE9EG2fN
# DATA fRQxDFEBVu7auQ+GYGxlzgcRm1lpG7ga3ng/2fgsHCiWWygwhCIG9q3q02qxWT7qDxOnw6GRLWZgi9jrsbrKzmOJKxk1Zc8XcFoE
# DATA hpODG+94MDoH7LGYBtK+VXcZEz3rSMCYCGiCwbCRDbz8fE3n6XIVSVIXSlUEPk4bSH68yJIwWsVzDc4hDyLWh1uW/r6qdRGGmgYB
# DATA L4/zCWIqsi9JCRZ2nO18+GTv89BnxLnVS9lWIgZVCdURHV1shqQ2YjiNJBjlWPTT4vnRZBq8pccYJq1kFtf1m15tqZ3x4RZkbVlb
# DATA REMXQFA5V4tFcp2oeRG/tz8MFqsasPwqi3T9hCod1RdEGK8N8mOIguw/O5m6jLY4LxpAiRWtOXUyMikGO3uRZvFU8ARA1T9kLTDB
# DATA HDQePNza4nQUsyLvINyBAMI5ng0ZsMNsKa6CYCDVBulOb6ttZbESVSfNV5W56Z0GGt3JM+wRaOO4b0cdRHY0v8D5ozMWD+a8nqn3
# DATA bbcVgFSByPuWU0moH4W5x/sh/NHRul79ltYEXuNfnYgSVbdYcypAwZhV+vCCElXWnWrcUvhGF7tNCe9LM40zknhPjE+tGi2qNfRh
# DATA AQjtNcD6e5/vGVR9pGnm187j7Z39vSePH19WrCEdDD48tSN0dwXNn+Kj5ok1oWCWBHKQBAVLMVWHA2bK0V7r93YnauZiyntqYfEm
# DATA phmO+2ZsgHplfX9zZ5t0LXsigfTChyxyRuYertLTM/cERUezvr/zaPNBRxuTFb/tPNle//765ha4k0ufoG/luC165IJjR8tOihn8
# DATA Mzh6csNAMfG7U2I4MkfRq1IeM3YK5nMWVuqWlnuNP1nzYU9tSGvVcQxXde4xMphMpQwabVkoVMaO2VLIYq+3n8i8xTMnjQLeaWR7
# DATA 0g3tFt3w16mjzeXeJ4ZkEJYK4twJ8dI1fBoXFiIUAnQhCjVIpgZbme7lSpJSa0UKfxuhFK5zDr3R7bVEJehLSc9B7PcrL9iwoEtb
# DATA 7xF+v2AI94frD7735DECmlaFpFOSoUBYj6sARgCuCJY6Re7A8wydr8S3gSU6qhqYdM/0NbvkjuDcDixOj+c2UnXzD1MTiJTONheJ
# DATA yVdgnZ+OciVpORuoOzk6AbtAs0z/wAVUXyXST4VG4g3oFGwHjQqhztBu37YugVGMApUCX+ptR7GGcMeV4ZRUQ2S411o+xI7T1YG8
# DATA qIfqCD0hOGXtICVwLaod4NLz1QNcMMsW1xDQiU2lJGN3lj0FziWZwhj8bSgLlxyOaOksksnDbFiPFkDUgDzdSO66ZyH5RLHFKnl4
# DATA YuZJXUy+XKVq2ITgD54Kz8Y2xDQXFF45Abea3DnsgovUk+noi1yJkKNBr54M8zOGBq0zi5LIHXodYqRtySYiKOk6BXaLph0xT7AI
# DATA izTcy5/DnIpv3JcL3UppjlEf9vne/sYjIQPq7eE0oTZLTaCXgQsQTpFwa/Ci6bkajPZfXXUje8pWUqhx4lvaBKxES7o02GitDRFt
# DATA JmuajjYr6Vk9EL4kMWtGKJmmxE3cMuHntPebyescpcvM9x3S/EnvM3KWcXhoenZ2RiFssAkV2YrvVCigXlwtjpkZoje/uC/U33yE
# DATA WF7i7DYgNsjdDukkBj2eNiVP5WfqbzhwzhRCmb03MINerXpR+GyndLjhAf5xKWOwzG5C3qzdeD3kw1vJ7XkzaL6Q1nbtr+esnIQh
# DATA JOfOKLATyUTH/WG/OCmjZ44elG8QwmM2P4TN70tfuHNk0qNnQRHHORBLxCiDSJm1CEUJmo5qH12Kinybdj+PJnOSGtAr3RFUk6ga
# DATA IiHFnKORytX11Pj6x8U60IJkfGfiDc5QReNGtcdV1GnWs0jkM92IXEYjoxd5ket2/wV5JIsimnZm3laian6oTsgQfeVK96xUSXLx
# DATA 0PynX1zbAsgV1EuO4+uL3UTOXDrGVIsJVl3QJyOJW3Ly5mTyBcx22FlPSEUcztCKRUWzuOwuBtvWuPJyF8Qk9/ASHZOmFxTo48h+
# DATA voQPq9CuJ+YHLUJE5I/OFizeAgI9Fiu9RNAiL3yL4OKm1WjclQd4Z6mkRE9N9bh1nVe5cezvrm/vrT/Yt9FKGjc8ZhC3lxqUSktv
# DATA T+7VgSsi1ecifMPdmEtXEUYjnwq2Y0VEy1nmcr38xViJshghKfZBkGbcWXRGSaeLJ5wbXclrrktnEfXIvIvI0WyCOqzWa8lQbCd6
# DATA rrkTtOnwvTr/tsufacMkZHOC8safBFMexKczuIbq7pv7pD3vNnXNADeLnXd8gzPT0h2Yq/aneXVFXcqGKYjOUpUgUqVLkrvDEQOu
# DATA oCLgunpm7o1kYxSspcRJ6IEn/WcYDOYeLffTJdcoHo6LasmqN/0Vb/v2jD3LHTlOLy/MOiWr4omI2kHMjYhHKm9D8T5eo59WbHRb
# DATA qSf+AfBF6fgxgfuGN0r+wNvV5WO32zJyvcau2kYjMi7KtxFhVPTUR90rFUcDUz21b+p0N+4VOikoUD08DxW0qB49MjhmnHe53eZM
# DATA vFiiCg3PVYYSGYAkgdjBxbgK22Ye7Hx/Y/dzCCn/aGvzwX6aVdEtM9z5xyscVriS4eKQrbOEZJnTbvqEeYr447nUsnLA3yZv5AI3
# DATA DMNxcxqXc7GF0GcjvGl+uj0dBWZlicojytoIW5rVn1mp8CONdTi/fku6B3xdkxZCfyn40nfBdxBWGmn2Gdu7Vr+TpM/yYT7BLak+
# DATA 1OfE0/sYT8WmEdiM7+IcYeRS35LVJXna7w4o2lqfVscNhx+Wx6EZl4x41NdV4pyNzuEqoc66g28o1stR0+gYi6uHd5H5wzAIhgwA
# DATA l6tY4NZxf4JBJkPIY8QlfH8JbefHouWZgL1F8b+06IoSYAOujWHT1d7XgYOMF7pFzS0auhULH3lNGOwQwPh9sgk6kSU3yN1W5y7J
# DATA FhxooM1zFhykJzG/QWAU67cMWayoKhYStliPHENzWcecsaNST/8KlHGmt/UQaC973RHEwoUXiQOo8jEEULZ88jzmy+vC+Wmdgc9U
# DATA XdviUslksJIyCysUIbrMDODNrAC7jekc6NhIRgUDAsfPi8A+YhwRa8ibYwc+w+FnhnNJlsFZTRmfQ9ygfKyOVjpRRHN0ivEhGHOu
# DATA wQHERU2aICtRPSB6HBSOXJWhTZCVLuIKrzth1WLmEXkBUNfMjTsaEGBQRxbWRwEc0MaeAamza+Y47DgGN3s2rCon4mLOlzFbelHV
# DATA tQ3/DrTXalZiimsnBJ2m28a5cG3w25cMTKEqqUISpuj5xFLyKt8q94wKbEOEtwg9FqKccxNZEvZqv1WSRcrc/3UA1POc1T+LGKtM
# DATA p/R3/mVFTHKUei9AMghhI6AY5u4VDeeS5ML0zg2YcWmCKCSetyWZEEX4WfvSj/WQG+raG2ixTXQltWOED8SuGZFRxFWo5WLz4p0n
# DATA bV1k/5KURVMEb0E5fOE0UBb6dtB2Xdrqi31lIv0qhIe6/7l544T/lXagcqvE7vnwjFGcnMm4zlRXgEYRcveof0RuxP2e+rB/3M8n
# DATA aMoRPxlNSne/Nn+TWOxOkEzhiaiu1Qr5eGYVmUU+0Hr92oL83qM3xP85FWODhljjkRK8mWGZLcEy8Sv9xrm56x5FobWuDK8lwScd
# DATA jC3djsDYsrH9X+QgQfi4PoH9P8JhK70AfBnWdxNiJVGYEsT97KqolNPuRN15MAAc+r2SBHgZzMqooIHUL+2AhDfCT0xPfM9XC8F1
# DATA 9647AIbwsLh1Fzz6WxIFiAELFeGllNzP8sbk2WB0WEtvpVl2WQfkv9age3rY62Kxpp8Brq5zudAQYrpaH0NlmLNiLHTnqXCXciJc
# DATA m2Yb21jXppZt44HRHPPY1LCCHhksA/p01HHzN8ZlWevssCV9MxxS6rj9mBkq8f1ZRHkX9f1xDBVGj3Mj4iOyaPC51IZf1dGx41gw
# DATA xaMgC6SUr5gu9lIhR0a5D5LAlG9CUXEs4nlXJp6VbT5H+oqMycpdeqak2KWxFDG3dnhZo4J1o1rs2NZK72dRaPbw63I/hEjxhW9W
# DATA H29sb+yuC4PyN3q5uu79w9r5RY+oVOZFVnBRETciG9UQ0wt6UOjKMEznSvEV6aJXH/A9Kr1pZs6lsqpc3EOqCtLHeBJ0Hm9sP3TR
# DATA da29o0RKvopqJzRtRDYsjm9BrwmuaaFx2v0dIYVssCZBqNwmH3NVpHnxPEec8ZrC2mQIfFs/A39aalEP7LWs4UyPeh1vXaK+/Hxx
# DATA psbn++nYiCXZhL9I7mu5WnrM/vXB67HT3lx508ZrLcrCeNNYS2Td64Px3ncOfTVfo+9fU23gqgy8aXSuHt6klTguY50Ol7NDlkoF
# DATA hJ4OWBtqCJUI+9zNP6rkxQm6Sj3Dvxvrk2czmOzH+KYmYKVb6SYx8ORwNuwpNp4o8tcdJEBkNbsokDCOZtME5w00X5CBAfpcNEwi
# DATA ZKgZEM07XW6sli4vS2Q20Fy2HhtFQtkXJG1WlhFILGoSumpmjJq18juaveUJuX0u1h+WgIC9HNGEkTAxVRunujWYo2t8xttm4Q5q
# DATA 8rwsNpHmwwjBxt/hP/BlgRsmi6YXh9cN6Hhw/ukAh0oBdLbAz7jjgdsOvnSyb1qHAPUmxl78MloM1b9ZSV5pmeNhUzytnVc1lj+e
# DATA qc4UididSBSjU1k3e99sBeiFt0+DeXJETncC6s5s1Usngd9ElamhnX/+PNs5W2y+/Mnh77t2CnvJbKjuZjCTsGWg6lmhqGrJnDg2
# DATA k+icaOMJ/rDGC7kFqmZlPOmrIyGgmanpRbCZs4B1rM4zdEWQQ4IOXKRYgpkK/g2X/rA/Si6Ge24LkAiKqbrOT4IOrSmSb46rSW8D
# DATA yjib0kUkCDAntb0Ut7M6VUDaALi4Ij5Rp4Oqrk4HVqPTYT8F6JqSb6c15Dlqwv7g9/c/4E64j7SWsjE+f9NtrKr/3bt7F/9V/3P+
# DATA vb22dufunXf0M3q+tvbOO2//QbL6bUzADFAqVPN/8D/n//yMcRc3Sc11s7lWv4kiy83mwcXNfu9m8yYKiFNFZ9SRu1m/ibk11OOX
# DATA f/PqJ6/+/OUvX/3py1+8/NWrP33101c/efll8vKXycvfqb9+++pP1DP15OXX8NfLr17+Vn0sBCeo4v9Wr//p5d+rwj8p+aqeqH//
# DATA XLXwm1d/pYq8/DW8Uo2qoqrKX0Fr6v9+pZ7++tXPVDd+qv79a/Uh1aiK//bVX6qXP3/5y4ZqHlVhN5sXN3XmF9WJ9270Rgg4gak6
# DATA 3n/6dPge/JEMlKTWevr0Zj5U/3n/vZO823v/vdN82sW8SkU+hZeohcP3+AYOPzx+3s/PAIBJ/ak1cfD4rN+bnrR6Sjo9ypfxR13b
# DATA HJYLJTTmrTVb18l0Ol4GPvEcPn1AtSzvQba1/vR8+fFo0D869xpgYW65mBwlT9MiHxw/Te8nNOX+w+n5IPee9U+fOU/QKa95Pxkd
# DATA /lAtP78aKuYHhQ+7Rb6s+iIeAfzLMolr9mk4O2ITeP1fT573ixlKz9P8cDT6IsEkO0pafnYCd5sTxZBORoNegSx1eqIk7K5ir0lx
# DATA CgI4XUogT3YCenX1XLG30yTvFmAImY6AuTaSvemsd47fjia9/hAAnhizVgmGIJqfAvQk9hq3+vuPQWcOYtIx+KkkP07+7ayfT5Pn
# DATA o4ESId9boULvoWfQJB/AMPpHNDLV3WP4vdIt1H4pVuB5o3j+DN6hbAplT1X1K+rhWy9OB9iqrAlXqTjJ82msPliCxlFRXPEztCjq
# DATA z2gpAKw/KPJDKAEXhHzy/nsrVFD9gScBjgkkKcQtgsqk/5+9d11y5LjORV+lHLLMbhHAoAr3bs5oD28St0mKm0OJ4RD1owAUGqUB
# DATA UGAV0D2t8URQkm2dHXIc7fCJOI7jiLMd+8f5T8niNq0LFWG/QPcr+EnO+tbKzMoqXBrd090zw0mJZAOFqqy8rMz15crM78Pj9lDB
# DATA qVNnmVCSnKeH8dzOzTfgBnHTA/oBraPs4LU7ofQ2vNV6vo8JSqE4+SIikim2CqUxC48J68RhdRL2pVreA/6iy/FRqIwPb9iQ3veO
# DATA oxT9mNOy7srIfuIoM/c9mIfowJ66Xr4dJmju/RD2eJKkD7lt+NY7lB9VqSiwQMwhHtX185oSlMqrYo5VJTwhI5N/76NxSE04B7Y2
# DATA R+fIxOkzYb5ZjZL37702p9siD89S9zj1xuExfUiOESWGXuGYOwAEKPlntAbDVVhqUvPoWZp+88Y7QvTU2xboYqfJEk2Hh3XAS3dd
# DATA euv83mvD+DjPtwwNWdky+svFotRhik3xOoFV/Zp+RPNnMPuqii6lgoXIZDakXl1Ib5dGu0N5hZ1Lba+pdnVBKj24973Um8eUseWc
# DATA KomGltGSKiVJJqjuANX9RjgZLHnhczRJeBYRhbKT3OPR3hum4QlGHOwgRA1Texnj8IZJJE05jBbgRaSZCGHgJfoWZRwrzEyRw5RJ
# DATA g4SgfoxgutT6ZezPlPcODO7eayOaEsAS58UeRdZlVwWixzLbQLq54hWlRzfe021fyEoun4Zn7vPI/hfhdH4I3H8cDk6RIe/f/9W7
# DATA VP6l1XSu72BQQn9Svpycfv5a5+2dt7/I24tZXsHJX7OPv5qLv9jDv0AO/pr9+07u/XLe/Vacu1ikXXzj0J+fHsQD/sW+k0b6JIu0
# DATA B72v3aaEBemN7N21/7SLDFwT5sVMRuqoJZWdzIrDM6qJVBUM4pSdLwcCSxXB1cOQRrvgjMNykyhMWTRgSk6bLGtSYQdMhYin0dDr
# DATA L+PJAiXA+JhJkSmn38/wCKMtnT9dArwh9+gDjQeyMiAQOJDMJqc1752FxnADqJPD46PiyG1xxDpfHtdQIBzCw3CYkrOIRqkyLEBf
# DATA zzJmTPIeRNFD71OyFWwL04sU42gy55gXMumFoxFaCYAkHEWLU1PCv0qWae6jVdEI6WReupwZqNnHtqoorXlvKUkjVCnKsZwDrQBn
# DATA aiuEjWeMYegGiDUkAEk0PGS4J5ycLuIBoxsqW5QusFfgiIoQYh+H3kSHtAbjaPCQQ6e8RMTh00Jm/vOz/ydTZUW0mPcXZYNkTukw
# DATA nrTarOa9gfb3eH2fuTWoYKcouUoLTyCrx3hFNKWWGulEOXJLfT2MaSyaRBXGgdBLAVCWup3lOac+seDGpmfoDlMjHh9BUIY1v/dm
# DATA cjITmIeKlD1sA7IY7I0rZU3sVG7JAMIpq9TLMcINIjH0cZJJ02L3YsoQ/2EUzfNOHQ4GwP6TBJ1hMODrR0goBhcjKJ64Msl7IJ2s
# DATA 5r2f8H1LbjW6PUq5yVCXpkch0TkyPI70IEHm8x5Gm3ghRaCk7e5CNbYk42YzV71V98roEYFFFPGEEjNVMeLJS6Eh36Ecmw1QGWhE
# DATA sO9vKAOMh4Ms1EJprE+wDkNksea9jsFH9jCgSVL4xYjGFmWu9B6cFOPfxKQU2r/yNGc3Z7PTDGdHmHxrYP8qWP8aoH4RNBHe/9bj
# DATA fvKI4MtPIJTTZyut0pUneOgxIZ5kMqn2I5oLx0l6kE0p6fETpPt4GqZkDQf1Q6yUHKUI/Rwch+letToP51G6fzhIJvSIXCJctn+I
# DATA 8evA78wf3fFr7ZYnvyCt/UPsZ6ch/6R6kobzgz5Z4MMqlW34JHwsycQz6iDx4hAqAtUlNqkS1ouqyWhEBTqoBUE0fRIejJHOY75n
# DATA CNUR7iRVMv7Bwxn13YNg/uiJGEklns2Xi4rsA6vgCfiax5xF9S59Z03+Ph7GGbnhU/qZXz2aRI8OyVsczaq8dfBgEEHc+vDH1Dvj
# DATA 0WlV9S99meanBFrgVw+azfmjw7mAgwOqCRozPb/m4++htMCBP3/kZTSlGXpW/a1UNAaP2aJY01RefVm1ZhoO42WmfpYvFcqBtEf1
# DATA RPLUbtUPaSqVUTrzhFW6D0vVeIAJjKqTmuliunbyK4+tbNIwNctk59WKOaikfsgIFbvGs2h4F4vXP3q8UlAuvp2AmJhK4oBaBl5l
# DATA +DiZhwOaDR7UWi1dGjUHJOMYEUDIqoQHY3gg9WjxIhtF6ZqYSOmiNpjyvcspdYvT4tXH1LVhMQeNUqPyXWT78rO2ZWqaJ5IPGq/3
# DATA fshTJHbj1Ct/tG9dRFMmP9pfsWGeSR/49fo3C0bXJqPbYF14/f7u/Tg3XVhurWMZrja2hi5EKf8V66LkX2U3oK55qLLKn8WIq6uD
# DATA CHW7ajZO6ctB/UkhOcLqP3qsM1d/YirEqgW/W6e0ydjin0QHjJzITT3h+ZHp30dpPDw8omGo1uCSFbpJvS5317hI5plNgwEn00Eq
# DATA 5f5vp9qkVEfQd6D2f7y1jXTp/FrQ0qlKBVK+oiPy4o/thDv1unmk7tWa9MiTsV8ZB5VxozJXQ3h1kczp8bEvo5+8DvMrwGRJqAJ9
# DATA aPi76XwvqDXx6kq71jo+qbRq+LJPI3q9qXKq6mT/cEJIiEwCYVdkQH6lIYE1PCrVWr3RokcPp+EjVQa/PRgfqkz1E+qfUypogzMd
# DATA 7JY5X4bTSoOyFnDFI2t+94KsUV6CFqqz+G5+c0PeTC/xVK1Tio1ygsUnuWc8QQXrorU7g/GTeHpUyY6PjNWw5tqh1V+VgYTLRfJE
# DATA 5sQV3q8gHl11FQjT+UGdDLmCCdMenvSqXhtjusmIOCk7pQtttey4OFxOvn9xEkUztmS/1iqZsl9vmWHFVNs6y31S4+iF1GVH6rIp
# DATA dRms1qWutaBOBrHWD9FcolggHhcYPeA/0vEC5Vr57xMOh1xYC+V+uuntXiieS0X17wIC/6gMPQ4MUjksdcsnNUSDHoOmgW8cxY+i
# DATA 4eFPqhyDoXIfolNWfbTyIbQ9qKZR0RuGaDMsoJycsrigx0gFTz6pEaRJ9OBYFXXCNtquOOrRf8zeN4y9y+ksO/BHqUf/bhrfuINy
# DATA +l6NkAO9hsvKQ6yGNXmTNlvUEeTuUXy0TCMDJPOrg5CjoVY6tW6Q5v0Tpap1+bVqKnGxLXRLz/vSR2sK8JeqplXPzZrvXm/T6mEe
# DATA kIpZ2Lkz2ZVKw/fK8Neyc8kv8mgwLN5FVYeWe7xDW6bRnGaFe40K2Tk1yl69Qi1Lw0aeoye1QZgOH1uexfI6bXb1ZSvMlukIh8Uv
# DATA wBfb4ai815sfYPZfHYzjyXC1mHxLDeHzSm26pEnpYxsg8BVKCL/bxtOTOjzB9n4bDfTW9qn18LlFg2yT/m3Qv21Aq1I7sX0WGoBj
# DATA dsXusgGoGweDREqjoZT5YLYYS53sBbN9T5dlU0sEq6jtSc3ETcu2TsMAFQuDhLnFU2hAKtA4frhWeH18QIqIVVpOrtNF3+arnu38
# DATA OnVcp/LEi11slCpTjTh6eCn0EpbPeVJDbMGgveAm7RJv4sWcVYiofUtN4NslemCwtgdyWrKp8HFhsBK4Z4/znrK5LTagSsb+o7lu
# DATA Rmn1hYYMRydjPpaJ0eqAJmU8iuocHVBRFqemjOwJa7L9vYCxay2NmlX3C2RY0bHINUi7aZeufoi7qryAo96SxzEn8eMd4EZpjkIj
# DATA B82b4kH02K6S8nxMd0fdPcTv1qRRaHp5ZIEok/X6Dm5CnvVCTDdoPriDkRRswzPfAnwDplvtELZPKY7XXn03gFbMpTe3HLP6KSPn
# DATA Pjt6XIobUAcJj8rREYG2W2zTNFAgk8i0aDPd9uqkckPX7IclbKt70opvLeGC8hAugEAl6cmkEI8c+NY8y2/ySCldIa/ocvBmGGbj
# DATA qFjBPxzHw2E0+1GhA/2ZCBGGs8UT6m6PTRzsEUN3e26E+UH+vuYFXd+uyu6mjl0Ku4Wz0xOEoZ9gbURaeRRO48npwRsEsRLyy5VP
# DATA Xnk37us99O8ls+STVypT+sPpFvs81eWQ/HA8yaxqCna3RxVLeVyKSpWDViW8rt/pFWa33IXVJOqi7npY9I6c40BNfPIUG7a7Xwc6
# DATA dwCAZZPv5rm0ep9lAy34V3VDIazBM5Xd4pM0YufR6tJMdIM51ObxZFJNk5OLUbbC1ItoblpdD6PN/CcM4qb/N9UAvUAIj9Mr94In
# DATA /JNuOBoiJ+E8I1SiPtgTaNsC2TEvxpXFUKZlXBcHyE3Bj+5kjIttWOtJjXIQPeaRXAbwA/9O1WffaMWILNAgmCFZLubLBZ9sKFeW
# DATA zKl4t38VyzZr0CyOuYWLJH2s3e46LCsWrQc6Y9BP/ss0GsbhngXR2jSs7T/eGHSwIw2NNsZeFVUo9haFSVa9ExuLnMbAdFeqybYZ
# DATA np9unH+WOmUDM1e7KovzSRN0afFYzXOjS4ExDVY358d++fopZAOLDcUZ4o7VsgIYNk/Lg5GOMbYslKIfvGfPpWzzDErwWcPYVbto
# DATA NtguuA4rGuVuzA+HZST0wl69lzdOYUIRSJhOTTWL7mH30u9cXB5E1sx/eCAnUzLlnvOSZlZNo+FyEA2r04SbRb5S71i3JsaJf6vy
# DATA rQPZ9EEfwhH6TTiLp3nIKPfzh7woEq/5RWdDTvnovijdsKIXo8oBD8HH3JoKflghX1mps0YFRgFqbtin+elDM9so3/TkSWHFUO/a
# DATA wg5B+uM9mk5mvPaJfXkHd+6cnJzUThq1JD26E9Tr9Ttqgxc2EL2ePMKNda/utZv0Dy/7wuI92QBI3/miJwNZ/j3l5/wAn0fkgnjP
# DATA VKPeGDZ72Ph47zWmPeHdQu/5bc/vjRvBcfe7QfPYr4/pv93v+u2fFB4eBaPGqCEPI4vFVdGMPGT09IXs0kSeJvNcgmSi9rfxjflm
# DATA LDLc/il+4X1z+e46tfnJXLUXnQ/yHT1mD0A05LXwU7MBz6qSXt1rNlteo9f0glZ90qgHnt9tVBv1juc3G8WKGbaH/ai+Wqudhtfo
# DATA Nn7gd9qTIPCrvZYX+PR4vXtMf99F0q16UEwqGo18rmOeLjzk8n+j2WrVW1F+sWqavrHyUqTa9Y+bgT+tVwO/iVdWez3OjMqI54tV
# DATA XPENQVD3gqZ/7AeNie/7Xqv7g6DX/cl7zUbPa/hkPkF34tc71WbnB0G7Wyxed9CLwnAlyU6LaqU39oP6tNqu0z/H+Niky41md+z7
# DATA dLnVon+O6WMp5/12v94crct5c6Olqu2LZKgHOKH4WEWCD5SFH/L8/kB1lkM9tT34RrvV7jdwwUSf6BH+36EBNKtXgoNvRH7UijqH
# DATA KsZ28I1Wr93ptA4FYRx8oz8adAd4gsPO9POw3QiGh7K8f/DJKw+ioyTyvv8OTRc+CseEPSv3eftYRkNhNYvSGM/qIW2n2zE81bDb
# DATA kiBTPqQfCJr0gmLQuStAwNxuvJGa33wnoj4dhxVJurQ0d1gOhAGcVTq15vFJpSOBME5Y7ZTbZXq/Nb5FM9ViiuVAuQ3zVMOsPqBj
# DATA 6EU/UbhrXkCVAjn5BvifQYydRI8vsTyQrwVIBLAEiyRoVb8cuPEQoi1vxChGBeobwWyhtJWVol0E7lRkb8XGGDbcJFJ5strXf4yu
# DATA /skr2L1Hg0Q8WPBO8hlvgPT+HMRl3t17Zgtk7dNllJ4+4H0BSbqX7Vv3mpvvp2l4WhulyXRv/XP3JxN61HpW7eX7y+gUJI/6GfTw
# DATA GrYDUm55bum96n3yyoGdwWk0xSlvETh7L5zvcaJGlZyJkx9GpxVvFE4mMO597zGIA+i/koAQ8vOesgeSCWhfv0NVvWdl6lVwne0f
# DATA Gv1i1nGhly4nE+/b3p7kojYOM7xsny6pK5SUXDmwMnDg4eincBowrf+h9wRHngdjypV6w2VSxONP7FLz4XwpthKlfawfz+Rx/cOh
# DATA qotC+bMN5a9IvmEls6N4dKoFsky1YIvNmrKMcEh8NZPh6R4mz/umKSJQ4f753ievfEMiv5+8QkmDtCiaQAy2hrvV6Qy6Ed8OS0mO
# DATA k5ONaQoYvXSas+V0Lx7u56V5fzntR+kep/kJ6AXp15quzcKjQ7WJdE9o4ZC48GLQmz55BV/vUHeOZ4f6mIuccXklz/0yRfa//+G7
# DATA Ndlx+T0+HkLfwQLnvQ4uvh8inR9VvMdI+AkaQx4N7Y4kT781iZh345NXQq6GsIbdf+C+SSf4pvOL3kQ5xqXBJB48pD6FracfxdMo
# DATA WS729vbRx5GpNDomUJFnitKBwjzhV1UVkhWsb+hWwGwCL7frKZlhQ/PeaIaCo23wABPqTUEY8tYxZfpdxdlCaWTL/jSmhqx40TE3
# DATA 2z16jD/WwD5Df9+UjVl7qqk5IZqO01ToB9AJiRene/uU/gw3PFFZ/XNk74dy4CI8jn5EmazRg2+Fg/Ge2vzJL5oQaM5CIbXj0YUy
# DATA hK/Izw9/pN74ZzICxhn/3eMb6I36uR/+SLcS1T92x4MBdF/Sl+unzJnJ99fIq0yWwyhT2cgHRPqV3mc2yS3uaxJ9tLC19Q1Ze8Cd
# DATA du8UvKDmmaLx453fJsN8IMWhAUY+47zRk0Od1b388TVtw/aC9+niXEdV6c87VAcVQO4iUE1T271j5AIqxXe9tbcfeD+s1fjzsLLu
# DATA DtNQhIAzFJPzwcOrVRjJdKGKMLrlz5hqNfvQl/Oh3kxe2MCv6v11te19/R73Q3lG0uIt7Znazo4zoQQojqMa9/An8m/RvM2CV9HG
# DATA k0e5gfMtmW42+slUinl4cxPKw9SGJhU0IhJZwQCfvLJuJ5+dLf5dMsYfJQPcDJJ8bg/yux6J5ds6E+WTN7aNKgiSs/Fa+GVbtg9U
# DATA Xj4BFeiUsIdYm8nCJsvZUJ86A8p69FfCd7MjmgwC+ngM4z3zXrpYsjLdWzbY1aE5ULHesmA2ud0o29H1A7hqPDR/UyO53EBen+ZW
# DATA DMb4Fv29PNxL13xHOFFN9XMlMxMyp/xtqUXvr/+acg2DoPFrukd/kneTkyh9gypvz1QxdYSMSdz0KwtPE0pCwdmucWKC7qsfelaH
# DATA QKUWjY4u2KbB5I0gAaLr9qBZzE1uiVyWfe8v/sLb01m7e1fnBJnihIwJmHq7e1cVBfaLW2RZj978Z5wF6W78cV/K8uqr0lAK7GDl
# DATA UFc/f8nhDr7tyx15slIfGB3ruUdSjEfShrjBJCK/7at7Su5D0mIr5RxGGTsOanndoms6I/cj9EXLKFAc045bO3DhIXoR8qjMlCpZ
# DATA J7JftDjcqBDH3v7de4wZP3nlbXMoDN3k1T3Avk9eka5H5f+WfOc5IHf3RfI2ttXtBfuvosD//pvaJ/S/2Zt6lpwkCw61euHC82nG
# DATA 8qokwIfNKAF6aP17CDzdKd6av8vnd/3HP1oP6gzt8NxgKp1bZoD5gUx3MNsdzL7oYLY7kP21PpDtFbYbq3PQz/VBbRM5458LJwAn
# DATA 1vHtB3Nm3YNni4eQNdGnt/PbeVsxn5N7vs5zvyinGi8ibrEDpZx/iTjfe41G2nI31ItkyIZZqejKepe1gicXwgl/Kx5ULy9eSZce
# DATA JKhcedPpbKCzoeLY9763svbFMJXwQOngv/UMf+FycAXM73HTHlC7gw+G2gt4KF2cYlOxeX4uvAHZOOQTsdqiPLXhgqaFfBx52Se/
# DATA 5iGq62EOQml+yvngXUpxkta8782jGZ/zHfHZfXpIHeZnY/UorTGsjmzSk20ILPiEu+nN0GqghGaKN2BH5h2vFOPWPAJ8npizTWiB
# DATA QPYRzqUZGp6/xDFnGBxOd7MyhPfB0oR7vRkuM/uRvCOmn5ZzwIas5gFL8Y8ZQ6pkhCAP9ZghkJrqNgSXE6YAGC1TQhHLVTaEr+dh
# DATA W5OCQ28OvV2E3ooW5vh1HL/OZWHbRoB4U7w7D7CFzaKDwGsQ2wRxnmHgeXYcb9vcJXb3eTZdXQHJ8foH4w8siqgtOfoaNzYGIcGx
# DATA HBPQlayigHvT/dckJqo74IzXo9BIkpp5zgxX+RWOivH2j1qLNxFpLmwqPm+IwsVpyPuNWmozSTTn3Uc1GdnvcB5LWZUohDEHfNsh
# DATA o/opk09zwWSzUWtfYzYlMkI/6ygNX3hNAq0qU/oekynz0GsJD/h55gK8+Z5/ENRfu5MoVFi+p6XuaW25x6+rm+hDftcdyVZeFIXV
# DATA dW2qVTB6MO8GC5vyiGADP8FAIp3Se3lPsCqnWg2F99KmmV+SkSc+5hfNyU8vpAbuSBKYP6naknVaO5X8kt6hZq7cswBniAmZNQDY
# DATA 1FQMGqXbL6lUIH4xgPI9coY0Pgto1FFrq//Dx0Yz7vkMFI2jjVPBkTXv/nDo8ZlYBQsy7T5zDOm9izUUxeqJiYDxtEvQr0ugl0Gp
# DATA AHEacfBG7MKgt82Xkwn/uMQyLDn1ONXg//tZJMw7QmIjvD9xP6YqFqp6TSKlbR4LthlngWAJgAVDaYxEmNfEGaaFVKSZDH6a5Yrx
# DATA +gQE+tYoBx/Yj5gvkyuNB3hpEm6Nrz9qth2gA84OOF8EnEsAySFnh5y3w+HngLHyI3obd45MOPPCoeoNOWwucTbCuRieN2ZEfBgt
# DATA qEFnR0JtV6ReFG2xZAS/lSgKyJwpUfgQyyC5FJ/FdkVpBbVl8bVxg/nnNJGz7uyU44aEzAxJJRAM9imBbzGU7DIZdjIaYfsXaPp4
# DATA LMi8cXJCP3vUQuIuua5rngIXoLSk3B3D72KcSUY8MHCdW/SVErPi4hSd3iLkaOb9FO5qYjydKZFdtHc5KBcOCOOASPOERqy8ZPC8
# DATA VZ4yyIZolkwNJxlvFwPSQRGPCItlelQbUuONaTTjVuJiyikfSmHGpOIIIxJ0OpK5k4AYHS9LpoQaF4pdMAQqeOhpppAt5XwzPOWR
# DATA eHtB0YYSqkQb6zI+UPHHURRRsYbxiKn9aHYHoAaCQ+xhxD4EMquFbMFgHWX6BV0RvzAE9D5iOR+PdQqRICMr1qZFYJBMURfEILr+
# DATA 8lSM+nQBe8Ym0S2F/DDK1hRQYEXBhFcJVY2pE0rluOUJWOFhZBN0QfY6abQOxKJJKxpHQikuHMY4eyeOTnCqIpMk6/0Q/C9DqkTC
# DATA hYz9UHzgvCWBCX7ioURcdUiZxc5g3VN5p+BJPZXWVKejOJ3y4si6uS0X6iOqG5mPQ+t3jmOkBJMM2zr1IIOe88XvTOLXcj/VB5sj
# DATA QQE1PQ8zwcI8OnnvaXJPGl1Z7IGhtJL8NjFk6jwPGR5jakDAl1o6XC5iDBthyjxdU8U8yeynMqBAX0rCxoQQcF1NKTaW9i9nyYnY
# DATA J3oJdRGMkSBs1QV+M+H0F9hXidqWvkgFmiOUwEMj+zbBJVZcAZ2fWhlbGuKJEelKebqQUnNT9RFGogqTElKT44A0dmSEKwyyhWGY
# DATA pwiz0zKbrJlP2LSyFs4XzPw1RPtPnlSMhs7iCCK/6amtoPP/nf/87LdnX53977MvlEbOF2d/pP9/fv4r7+xfoGlDP3xG//5qVTrn
# DATA f9IPX9JNX+J+Fr/54/kvz77w6MuvjYjO7yhRucxfIbTzs/NfVrzzv6Hn6BncBvWcr+hNv2cZn7+jH0RT5/dnX57/QmfmT3TLb0Wo
# DATA B2I7TkvnBZjNYFDG8SUacPr0Z1EgzT6KEkonjQcagtW8tx7NJ+KfJzwiRjI2ZON4TqPFxIpG6MERq4jzKI8Z5HOhZDJR/oleqml+
# DATA t4rqYDlRpad6ipPWKc5v9Ahy28I661rm5uR1ctMxtwLS5ZfLD0yEb9rc/a58Z49+zQo77NeUW0/U5lY4Uyews2OzXb/EDtbeI0af
# DATA aJxKHmJk8IvaQ0Ami6ICMB2TP+F6ZLr9bIGZamm3spbmRBLmUEq8WNHXudj8Ngc01/SsZyWzc3ExnM6OQwI3gQS04M4VAcBLEty8
# DATA Ned/I75/J9d/Wc9/O45fzHO1HnINnuevd92EGI9VAyzFU3z1mvKuCnnQ66ZztZKoGo/qLMVLlfBNJFWTqbqpeIoC20vHp4vxlFOR
# DATA AyZcQbtK8KgmyxciaSCesLzMEiu1YElfoLYXKj4rx+RG4XECr6C0ZnSO8QIRN2F3Sg9qxKDO1R3meEEUixD7AYw4CWcLOyw2SOZO
# DATA Y8dp7DiNnZvU2NnVq+w0zdkVJd8y5L8K4r8OwO/UdpzajlPbcWo7Tm3Hqe04tR2ntuPUdpzajlPbcWo7Tm3Hqe04tR2ntuPUdpza
# DATA jlPbcWo7Tm3Hqe04tR2ntuPUdpzajlPbcWo7z5PaTtAKr6q20xm1RoMXSG1nde15J80drl1Ve9iV6fG72u0CQ1qrWar1Zrtb1M2J
# DATA ou5ICRvhcCNlb8CJNtpMAzLgVANJhqky/Ga7KOLToApfI43UaXrNoO5B3cZv9SZ+t+4F7ZJqT9tvtbr9VaWcZsNr+r0f+L3muNk9
# DATA DoLW1O/4Xv0Hfr0xbnaOG34xC4Ng2Oz31xSi1a3nhfCDnilEo5hA0AuGrVXFHqpYr9kJxqoWLfUc88CKek77Cuo5bLGWeg4Zf0E9
# DATA p9XshldRz2kNo5Gfq+e0g7bfGRr1nEG3Pxr2cvWcdrvld29ePUfZeJXN2PiFhijoaHdbuGldoKrBfqTSOz6pdBlJFdaYWoPx4c5K
# DATA O+W3qQC3HdoSiKHuwtGC65HbsVNcldtRE82uAato40PeyTEOh8nJQd1DdKPu6ZYsCPRwv159hQ67G2jekfWTQq2XbiqslYk7L4nh
# DATA HG7YD7DqrZRK0rpIrazbbklZDTXKtemOkltG0+Tv4lCqGjM2q/gUWvsCjFioPLsxVWH05AUoxKnsOJUdp7LjVHacyo5T2XEqO05l
# DATA x6nsOJUdp7LjVHZeLpWdeCT4DesesPjH9jexnbvKYyrHJb9V2Bb3D59YMj2Ppd5QGXc5GZw6Msm8Sk9AfueTV15dfYcy6kPtUNRL
# DATA Vm/Mb1EHNOguxrmHSiTofRzjkp7PUH5yyqdz9FvLWap5f6XOwFuH0vjgGdqaDMpkoapvoB++vc3jX1NVGMxsisqLU7XFo0VeZhod
# DATA P3nlXevknSkGDZeqBDLRLZ3zcUfQ3RH0nY+gFw+EubPo7iz66qnBjXybz8MZ9ZKNF3qLTU7DkT8moIUxZzlbiiK+jYdRmBWkW/hE
# DATA NJgtoVzEniaj4UzOCWsmFd5KVzotu+sZdC4C8zPClzM5n6IEpVchhDoXPr4+0y4if2sOg6pdVqv89Qq7wgT5k2KDV8Th+secz9xc
# DATA 4e22oP+MOB2TvTizqnozy7sBxEyNLp+LHO/WHWb4tJ9aYWgHosThTgxoch+Tu24idFdDKqf1HfV5891yvJ5Z7vjT5jt5zFU0s4No
# DATA 830ybnP5+dMWUnk5aKrp3AWH2mzucDFbuNwLloD4uU3rmv+CaD0PdXoeIJ90nZfrrES2yWF9MwoIqmbLS5dcG//5j//DlKOccav+
# DATA 50xRijFnEs5z/lW1lMh70tIlKBKA0RKmYpiBCZ65qMFWGpMVsihTOJ+TTTK/Lg3M6H00iZ0t5Pg/+FgX4D/SPLTMVc2LH5pk9oSM
# DATA Wx0WVzEvu2fmJ59118gPVpvAGS6ropia0Ucv6QLHgtlS6F5LCKDM2nqpJsoN9bIN9Lf/a3MDaaOX5nkHzUCGnOkG+ugkoT6a0sDm
# DATA 6VN+mYIgNCYtZ4hEkkua17x3yMsD5EyTYyGkoDIw4QCIDY4iHlbRQLJ/WLVTpNktVGs9fauYEtxau5hh4bLN8vf/c3OzqCFGWkXo
# DATA QAdJSpMR03NmaiIsl3ma02dOV+ZVlk/ePETHGgp0EAbfEY3hyYlqoiKOZGp2hsUFP2hdjhcA0U/fSnaJbq2h8nH50iPcrza3lB7j
# DATA pak+DtOpx7u78iHuBNdEHGd4DC5sapkjahhev8BYF4m7nw2FSiNi9ljwTEcziOBIC6jZQD9i5Y54IZwc2B1r/8yqE0/fPnkxbq11
# DATA nsYD/d//srsHegNONkrFJVg84FPG1ZSv9KFC2tylwgmzl4fedEn+ZxKm2Cc3B30yKtr7gYBH5WAIIkHDQLoNWvzpW6KQ3Rehq/zD
# DATA rl3lQTJaeH2YfYjWyYc1+Pg+VdEUXDbgjBmQ58HkgBmhw+GPQ+zPURafobFSxuPxNJ7gvAFqCiwVhNQ/XcbCVgMWRCZWkQbUjNDX
# DATA 0FUKxbhSAxVBoEQ0bRBorkh133s/0bFHzSnEsw8VE0xSUWWEg054ENcNq4h/nkY76OUgd3Hi3C6UdoVQmoucvSSRs8vqdT8X7I6F
# DATA /ZfbZbtlzk2OdIGtmoQojziotVG5+zllgXyBSNMu4oa29z3ehIr3ai+5di3vtTSimxS9V0uubjPs2BJ8wSSo5vmGEpuDSRWJHQkb
# DATA 5EliAhd5kEmp9qmA8BSi3IbmL2/oirfMRL4UtICUDHZGSBGyMhf2GqtR/Nxskzmf5pW4wN9HpGt2BNFAERgX3h5DBW4xC2rhG8WZ
# DATA dWDoRAGrc1JRm0nU45gJIdaFtBbmPUDfHjbigm/zuGAPsplNKou3q4ITdZZ3eOEu1LWFGq69TODRTsLBRwcfd4aPtq25dVi3DvuU
# DATA qHEjSL2Zddj3RPfTZorOFQ+fjVLFbaiE894fmBcfGywsc6qfcnltdevKemG+kJQvj21aW7SXN+zVmk33lwLtpaWETU8Vwr+FmPam
# DATA J8phynKYddNz5ehZOSq4ceW00Aq8yQo5hTkN4yHbgyw0ffs1TV+pmkXdC/1y2XMqWuLqnKlWOi8vguOQudbfsxGVp3XvaVC3MZWE
# DATA zPSrd1AR500F09NCB3pxJcSx0LRgJdQ5RvpMIdVkYr8lmmt/IjNOhuCRnkkZEUnqP2a1aslQgVKjZ/Dcm3ogwdhiu2dPEYTwBMBA
# DATA dvXUx0DiMvbIuuNQQsu8r5xyAuJuLNCoJ+4kqw2XzxvXB41zW8v3FkLHU49R1NKlFr5YA/zrg5ItcUCmQkqmBW3A/6FE/L46+yP9
# DATA +4ezLyHD96WHbyzL9xW0/v549gVE+VbVAf/X2Z9Y8e836u4vz37nsVDgr89+f/5/nv327PPzn9Gzv1eJ/k5JCP7u/Oe4Rr99df6Z
# DATA R1+gSChCgFAmRB7kOQgWsm7gn5wY4IuA+gtj9yg6IezAk+h5COpaJQKAUX06An1EH5RdWgaEBj6syt5XsrpJnzUP1PDc14OWHrOX
# DATA c34NuhCnRyBjIPGTaLGcb5UAvA+qC2+4zLDZhfqzEwAs4H09Sty2/t9qs9yc+h8jLFZYyW8t2FtZz/xOdBrN44jQhr7/LXXBA8sQ
# DATA JLST9JplAJk9jCWhlwv2/+qMFnUxpwS4axNevxQgjTVYBKc+P4tHGHRYDJ5FnLFdLk0egUMn4rPLAuUBWGGFNLgNFtjCsGTqf/kx
# DATA U5tP9N4TbWgSUiUkzho3mMbFR7MVWcDdzXIz1lnpeM9KHHD3wjiRQIcQrg8haGnAKwGDlyMIeGug4AYwwU6Q4NKI4HYBgZhouToM
# DATA DHhuetVNSAJapVbLXxuyqMXFOHzx8NQ7SsPhMlSif1m++gAaw+IaG0sNFhclTmXTJ5bmjzn0hLU2pkXM5tEAnt9AsZ3EAY1fZ2Zu
# DATA KnAm++ioAkeQL2MDrCajKoyTx1myoZoHFlscnw0FOSBGxwp4Kg9KWw3Fn6d0KeO1VNXaCr7JIiFnlm801Vfz3o8gICcXZNPegyVg
# DATA SJosj8beckbNtJAz7PzizMkIOhlBJyN4gzKCO7uhnSZJlwXUtzpHuMoU4TpnCE5V0KkKOlVBpyroVAWdqqBTFXSqgk5V0KkKOlVB
# DATA pyroVAWdqqBTFXSqgk5V0KkKOlVBpyroVAWdqqBTFXSqgk5V0KkKOlVBpyr43KgKRp1oOPKvqCrod4OoGb5AqoLlFeidNAWL4nm9
# DATA piWe16kb8bxOsV6Hg6g5HK1R32sHtvpeM1ffa/c21m3eMFO/3vUCv+P5ftPrdrxeq+q3As9v+tRedDXoeN1uSZav0+51+911snyF
# DATA LPM+zNX80gstyUO/Y/LbKgpM1qP2oLPm+SAI8ucb9Vwysbvb8w15paqvVpDX127PN1tW/htWfe/4/lbXknxsNjqXfb/fttvbz/Pf
# DATA 2DH/tr1I2/Ljzd0eb3fs4ttijztWvzyiit/uXfb9xdqr7/D6y4hESifRIpEyllkikYNOOOz4RZFI84gRiQzqjX6rVxCJDPrNTruV
# DATA i0QO6sP6cGREIpuDdrfbzEUiR/6w3R3duEjkDON5NXt4mq9zyBHK4+ga1h0CK9ShMRfjB/NajQgL0EdeRrMZTOvX7GFRFW4nUwN3
# DATA URHfW6nYd2qUs5tiZSGjetFD6SJKC+p7VJU83rXWam1L1dCzq0Xd5uldLcW60bNW7JMvBFpLgo5bdiio/QhSjmpGP0yjA5BeblZp
# DATA NPVQKRV3C/QrN3Jla3txMMU0meDBFTMR+BTsUlOcglOBdCqQTgXSqUA6FUinAulUIJ0KpFOBdCqQTgXSqUC+ZCqQqyKO0/DoLqAe
# DATA jeo4Y0ZFviNf9UkWVIKSXHzPZhRAr3qVniZbeBsbIvf8/Vc/eeU//rHGiof31/IM8DN7kn44l8MGeCMls2/SCZDOv38u6byBHs/H
# DATA l6bhbDkKmadfTnXJeUTqznM5+oZDVaFILkSP6EY+/ElwICPXVlBILJzRcafv3en7C07frznC5c7iu7P4T3MWfyMf542e0RdGxIQP
# DATA IufHvcWtfNvwcz57+pjb4OoUbwcaVZOFER+QVahzbzrdVyqJuofOOACSE/rpJMywZi4YRstOq8gkOY1nsu5VV6yTvAqk+Cax34Z/
# DATA 3aynaJyybSqXzbeViMm6fc3kPmity3xgZb1byHi91tqcdePv7azri8qO9obRURrRVP2CElhpmRLY10wJ2murv2HXvh9sqfyNDJ26
# DATA l8CiZYB4Udk5LY/Leoh0Zyq9WR9xL8A+zJsW67sMvSrGkfX+ad7J7RuYZF/o86W5o2whQ4k8KfKMxiTyNPjm/qlIORbGJc07wPwV
# DATA OjUaRwgEKoCI+d5cYMMwxtyPHwOHMFNqnISn4nikOdn3Z5pY42gZksdZRBFTgytii09pgCP4haP1ihRkTY52IPD8+h1YL3lFh6wd
# DATA sr4AWZdAk0PVDlUXUPVmbaXnifmq2AtCU1+G/Or70N8zbEdYxc65jphPBiHxiuFvEuniaBpnc6ag8T4y6ioM3pk3J0Jk7iRiZdaK
# DATA p/dswCtFcyzjp/QI7KeMqIsKjitkV+Y+cv1vx4r6aJyk8U8SQ3mjGPxDLwtH0NeJUgJFTMFkWiWbJzlDOlMUMWmUmkVEYXbKnnec
# DATA TCOQ8vBsgnBfRXQyhIoH95K3JscaA0LwYJVRbWEVQbGBY6vChilDAdsMI533d0HMUxwAsXVCsfZADzIfEA0mWs5CBjZkVzXv9XiW
# DATA wIboGS2zq4HALHq0YCDJSyqoIDWOJhnCVmqEVRBITGDKL7OEQteBibVl+0tbGGGSHOkSfogTzdJuYlaFOVuMBVmwf8Q5WZHRXRAK
# DATA r8mpYsvnET97KJaW+w29KVLoXzPmfx2Bqp0LoRlJWfSU5cI8PgsGuW1U7yLbVqgPhM5LekV0qiiz4KnnUx7CpIzCCib0s/28PTgA
# DATA mIPTcGEIw3J/RHVBBktllAmn4lOiKsMu1wn2l7Ap4whNahv0aYbYOOfmESWwIHAYD6EGW/PeTLhLwv0ZZjKQwCnAOMLgl1q5WVFA
# DATA YmR1Ie+ryUs/VI29tBj0zXqK0SQ1V8RJnMoFTbKvJmfF5/nH4tRLL04VplV1ngKp8Swfy1ixQCw3F7VXNPtP9T7fKE9MwlMlHV6E
# DATA KhmNhNf7zoBdKMv1DOOpjD/X+wZsU7z3vvYdKNM8mg3iyfW+hfdwv6V7kF5Cs0fQ631fSwQsRpHZM0Qdj7HkjHpb8V13lpMb06D9
# DATA +s2vnBKtm1rtThnsJlJf+4nUZaVnny8KYbOn9yY0TMuVfe0KpmuYji/WL50UFBSEA5jDkEVe4S3yus8Xj/KLSCG6o9yCV9hYrkF4
# DATA Trcq9WImG7WVyXE+7a14R2Bozuc0mIV5ISbA2Gpl5qEDmgLb/LHC2opJU7YozUrzaEIpkqDxtxDoFqyW0MtxdDGRNGxyGs61kMNO
# DATA bbCmRT9II46oF9iwsyjLtFbhSwTdcoWrfvgwSgvyVv989gVUp84/O/uj0qD6LctcfX7+f7Bc1b95538LmamzX6+KW/0T1KpYkAo6
# DATA Vp+d/7139pvzX5796eyL819Qol9WvLN/pVv+QN9/hu/e2VcmNahmbRa8+hl0rei/TtPqRVCyJRvG8wg2kIExBXbIcs/iIghtxewJ
# DATA hghNgK5cDU6Yk0lIY8ZBCx6XRkqYZyiXEoxxsr9WNPJo5Mg40rVVwup1bKBFP4kwWDgBKxuAyiBw2+pV5Ra5Oe0qUEIPS+9dK1nF
# DATA JmZufJMN7mbEqsjrzdWmX1gpNgknw/CU9xGSfTyMnGDVRe127TpVr6MbcAvMoxRnRZmxHsfxRiywLacvPcLu4DJRqyDWFjy93g+y
# DATA /KM0GsYRotHQKKAxNUoR7cqXU9S4GM8IDi2lhr3pMpPxTGDYqah6D+J5tKJitYulbsYzpa73rNSrdimE061yKODKKEDLVF3B+b8U
# DATA kadbcvzX7vd3cvu7ev3bcvpijMXSGyf/rDrLTahPFYvojaPJHOiEgAckmE3m8gKn49PFeIoVWSn6gbhaEL3jhMuCP0BaGtUiq6M0
# DATA YELN6B0C+OEx+clMV0cq1Ga89QBrsumSuRQp/9PY6AJt155SuyMQYYqwRB3xmS5xxJz7Dc5cQhwWIGB5IvYFmUCIKvr/sAAveB+g
# DATA 3kShpID4JUygAKkp+gd7KoDz9Br5cpGAHmrASl1OYMoJTDmBqZsTmLrIj+w0l9kd6t4iar8KaL8ezO6UpJySlFOSckpSTknKKUk5
# DATA JSmnJOWUpJySlFOSckpSTknKKUk5JSmnJOWUpJySlFOSckpSTknKKUk5JSmnJOWUpJySlFOSckpSz42SVLvRbAedKypJjUaj1nDw
# DATA AilJFVeed9KRsislaHuNTvfTarPqd7ue32pWg3pAf33Pp3+aPY++FmtoEHX7jdaqHlSv4wVQfWp4fr07rfoB/dNUX0tCUFTJ9UF/
# DATA nRCU35OEqfwxOW4tfdSwpJcarbbV9EoHSUSJisJVUTOMWtFKRpsd3wu6VOyW5zeCaaNb9Zst9W0ln1G/P1qbz8aqfdVbXrPVGrfr
# DATA /nt+M/CaXX/c0nxxlgZWqxlE65Jctdh2k3La8H/Qa07rXtCq0j9+dxrQa6hZuvhcDbr0ZfWH0ku73XYjGGx56WWkjqSHaKkj6WyW
# DATA 1FG/3vGDYVHqaMT/s6WO6Gs4qhekjkb+cNT3c6mjTp+qKjRSR8Nw0Oq1cqmjbrNV91s3LnXEO0yqDD1sLSGV2eLs04cn9OS/1M3t
# DATA yYCtaSQzg20iP+y58jfvoD5UCMK1TRBOlt5WBYqstFcD8uxhZdscPRQ93FWcSCONoJyAdwl/veWx7c57owiR1YJ2LNATCL25PKXG
# DATA 7aBVO6ppi/WzuThOScgpCTklIack5JSEnJKQUxJySkJOScgpCTklIack9NIrCY2UjhAfvaICV07ujr4ll8anQ1k9hNgPgZtKZn7K
# DATA QkaUfPXUXD2NaERWl7X60NtIlxWERq9SDR2xPtDHlEO5eFIUIlK/P6Dk+eds7c/vzECKBLBA7+P7Ttfe91GyCCdyvo/vei9cjGsc
# DATA N9gbvXryavbqqbrZ1hnKT7K4o9LuqHTxqLR1rskdmHYHpjdT+T0HB6lxJnWUm3l46oX4vUBvvmDmE7FntIChCIfdVPAzaPMmk+Rk
# DATA +1nfafyIjx/P0yQZ6fPH4Bk3HZX8L7aiLNMoewpuc/KI6SmKsqAqQfn0ccv7XracY1CNhqpHx5lRPiJko4SNUnJ4sE7Q6U3iBRZx
# DATA Epo8ZMyELUImg3Q57R+CGyae8XnszByqHiHYe8zndz9GCLfAYJIyp7swaGeDJOEnBss5aLblXPM2Bu03gCHSU9lH57GLyos2Ask6
# DATA WACRJLfqLIqGmR7OpLzZIhW4TO04TiZDPuuKnFNhaQ7MdOBolRF+O6IsT06ZKNxUm2k7YdZhmnScStes6FwGTOQmyQJFp0v95GTi
# DATA hZMs4YPBWynC3ybz5q4jx7bprVFqNR4TNvcZbXJ16ZvjTJ+iP4EtYnhmcp8JzvdiHK95zKiej+QDbEiJQI8eT/hkLs7GZzXvDWZr
# DATA Ztv1tEANzIEyj1RR2nCIjUCcljmGqFj9w8VFpO5cc5znE3IkhlcQ21Fx/t3DURq8jLpOOOXXkaPj1lGU8IPlQhoX22rm6jSw8MSb
# DATA 8964MomVChfM4iegqWdxnMwwmj+U9CS+wikSNJzYVRKb89xhOr0ar/nrQkSNqqPOf2lic3TC62Y2/xCVj8YbITgto9MNEJrn2pZC
# DATA eISmYCDq5XwEN8BpbpgZGdTMVN/DMAufdwMU5/d52DdYSbFJ3B4T+NfnIHeeiJtRuBlFcUZRNik3rXDTip2nDxunHzc3rXiAqsjl
# DATA cCQ7ekrx3HMD3oZEqQTS6DJHvry9o4tkMfUDZsAyF3J1jvpVBEnrm2U989Ae3fJd/cXb++ZFmbUfNBkuXMxVPLvr8txsWVnu7aqg
# DATA yvFGViiZLHbIpbo9l3hV3wuQaiVrdmU2igqpW7ImQU/6uRCV3CGT+kGTS3Mhx7W1zkUZDbZldKMQqsxf4a2snvbiqqFKV4uzItmR
# DATA 4Sx9m8YW6h3ekZmLV7x295uesVtvSpA68xpNdc8J4tM0y6eJdHSUYqDkp7RkFqbfopvFN/JwxF8VD5vMTI3IacxstfHADHV4Y/RI
# DATA 1kz0lAHLYJjUI60SlRnTc1ljmSawzUSrTJ6WVQhM+vNpieROnT6INAvaDiqnXx/s7dR3HPbeHs13QPtrCbQvq7LzjIlQeQdwvkF2
# DATA FYDaIjRMOhjqCLbhC5UibFaheab0qS8ErSD/95o1jUpEr9etaLRClbtWz2gH8lprH3VOYYtvEYgrk3BUMQo6jLKW2VgBrJKdYqe4
# DATA tKzaLf7auHHv7TTGug12KXIUkS5Boz5+BAzD0X85z8Vqh3ER7tAEErPAaN2yi2LVFCJT4SdVBxl4C5eCPEUAQ9NSK6JqUIvJrp3v
# DATA B1izQs4J35VyLrS7ZlGFcsfrF6ZPCMeoXpZRGqQ4Tobt2dZqEdOn8tITziJuyTC6/Y655WNts4TVfzm/D7ASpBbo9PQ5KpKjhsWF
# DATA PV4ymZhVP8qjEp/ECgQWwTZnlF62rl5fGu5OSzmIgNsAOjyWdtA/nH1x9vuzr85/evYlRH/Ofnv+Sxb1gXrQT1nD5zP6DepCv1oV
# DATA D1p5+OyP57+E3NBPz/50/tnZ52e/oR9/wRpEv6t49OmLs99V6YkvkbTH93xF99A7RFpoo5gQpY63fE5voBudoNDzj6i/D/4yXifm
# DATA 0USphZ1WZEEQl2SgVbtT0+gI+suazlkW/pW9GueeMmlzQWWaRuOtGkJvjENhNbAow52OkIWu1ZBw20pC69rl5tSEeEPAOJmbGz9W
# DATA F9ZrCo3ifJh+O16YSPA1qwmJqDHjBYkVWYo+L7uO0C4tdu1qQvc9EV6HEHh1sexHpuUlgh9jD+3Uk53gNe+9hCxgZoQQqRGPwfcO
# DATA Sg+sETCHB2BZqDa7hPg8kU0fKcKHU9ZjlGAdgy8RawRJbFk8aLtJbgYxa/rZs5IO2l4EJxrkPP1lPL3WCbqig385Qme35dxvxLfv
# DATA 5Nov59lv3rGLWa7WQL7R9fZ6y00IBeUlA4kWJZCt5nmBiBs2a+rNfzq/S1N2PuTEciK6AaEAE/PvrG+CJTBWW1FbQvkt03BGpctM
# DATA uaW0JnmRGZrOaQibLXaSDQK+WuAgP+qBUhqlNNrlTj+W5X69sIVkmEyORYyMAlAaSVUZSeRTEVSuWJ4+gcxPMhLpYryIDNF7sECx
# DATA Y454xCOPetVDUUM5oYECewbRB3mDQYq60wFRpx7k1IOcetANqgft5lN2FDW/GPPeMni/CnZ/WujutIOcdpDTDnLaQU47yGkHOe0g
# DATA px3ktIOcdpDTDnLaQU47yGkHOe0gpx3ktIOcdpDTDnLaQU47yGkHOe0gpx3ktIOcdpDTDnLaQc+NdlBUH9VHwRW1g/xuY9Cqv0Da
# DATA QavrzjvpBx2ZIvMuwqLWzLAVDUf1TVoz914bxCnwvwj7BFIQJezTYZIGpjfwfaUwVLi9XW9ecLul80Npe3SPR79V/R79rdO/vdZ3
# DATA 6frE79XpWtsL/CZda1c7vWrQDMbN3nsBBIs63XGnOfUbrWqzNW6vy0kz2JRxJWB056hgQM3AR2boDdOq79WPRaJnSzVGo36vvV4i
# DATA qb5inpTnVlAft5v191DqZq913KxPm/VmtVmnT2UJol7Y6bfXJR1cXg1IbF6rAUn3sdSAqBiDTqOoBuR3Gt1mz1YDCurNbmtYUAMK
# DATA uq1GO8zVgPqjYXM4NGpArUan341yNaDRaDDqDm5aDUiBkvWBD13WEtZSnggb16rbUYhHN8Pt5PeWhX/MRGndpEiH0TDXrTRrTdb/
# DATA CVj/Z3U9ql3MlAY31jAt2IULQjUeptUjTI2hZ1EfRkcVa+3d/uwFvfmjyjca9Van3eew335lc0q9Syals5zNo8FlVYk05kX0cAVS
# DATA WStymxfH1VK4xISrGf0wjQ6GYfpws/ZQXsMVO+ubMUcJ9ooNMXZySkJOScgpCTklIack5JSEnJKQUxJySkJOScgpCTkloZdWSUgp
# DATA /XxkHevKz3MXz3GVZXhEN0hOeVMdaXUh7AhAN4I6z2BaYzGfN5IpE6CvHPLm421YShK2qhAHVZKZOr6mCWmLB8Wkj8pETp+0cGec
# DATA 3RnnwlEbd9TZHXW+4lHnjeSDN3ME+u2YuS74LC2HIMunZ/VR6OeNbuM2+LiVc4HpkL0qynCUcm8wvYii2TxrBqz8iiFp7q7l5m7Z
# DATA JM2+Xy/SNLe2UF2z8wOlixq9+MJrgmUNi7LckxNc64deS3gwtSmk27zc8yGNfUpeiO3ktTuJIglc80Sbq4t8i3fHW6TRQ+aKvPCx
# DATA Fr/IhgFTABqmTy4+e0dKswNR9VvaPmGyHkz2xWWpfi8KsyVIo3GwdhCmOUH1g4VQ8tFIkiQLuUGONYPWJzwC2TPiUSfks2re99m5
# DATA TaJjMhoMgBhUpypt7sZKnCZJDfFQmhCcrHkf8gKAQCN5gPkWFbEfuZNTNDQ1RLwo0FdDTKtwbF/OkXrpEme8ceQ6xAF7cDgafw7+
# DATA QEJsZLPc+BnNzpbZPBL+Q2bMDmfLERxxirmUJAhdpGE8GuHKss986jH8NCXGsjvrsJ4iIaAiLHYmuP66nPN19NYOvlrw1eHVlwKv
# DATA Xpbb+hlT9vC6dr4Au53b+j55IwaNDCAZx2Y5FQXrKGRbOK5vm+znheC7uAla61W7vnZq67WcTlelt84X/TUcE0ShsE8EZVG2uZzU
# DATA muHPKUEaEdTkpSB6Xc17XXiDaJYkZDVROANE+RgkQkL3ksG5scyoKDiyuQFGEeqKNfEzYbiEMA+Buof0Bq0YcjnD+Z4mYjGsTiYc
# DATA /nIxnhRqxoEhB4ZKY6qL5rloXnHs3IiinjGhIesBQ7g4mUyEZ78s2K36SZjlFH41723R6WaUtI6er8DlN0+TQTSEGrdQ0SXpp8tI
# DATA YjlPo899PzaizkaNd0EeVGsCTuOFSE2LJ/WYy4VzsOROfhQuj8hrfkhuWKsFVjgBgSWy3KPkHTBghKMRgmIcKslDnsZPvzODv1+I
# DATA fu1SqUVE0340BAnaMOqn5JFFFZldKJMAYofSVilr8f45PaPIAYdkCoiDMqegggaZRhdgjkO8JpVgqSKfJgwwnET9MK157wI/IZtk
# DATA pFS5oRICG4YYYCCJ0J8I8dqYifHWERnyx8xiLZSQbAbV60+p4eMReN6mEdb+4sFWMfIxs1qz8cwWiOBwFNkU+WOIciSjkXdELksX
# DATA UfZJepMlVeogBGMj2zHk1cOT8FQCUzqfqg0zHdbh6mM/QMmonFO9ZMLAjfgSs3AfKlpDUGGmfLJAGa4x54KwxgL2w3ojXp8yEG2M
# DATA OqtSs6cR3wKacNYHz4mqQThlehbBmIQKH0OZhOmf4gn9XNFxKC5ALrYzCNP0lJkb71OdhRy3UwmJwryIx2kdn+OQKfnySno/irlU
# DATA EidW7JcIyR0lydAKt8tbE+po5A1H0teKTXg1sW/05VNmfaQx5tuXFvtG3q5b7FtweSwdXPEXxjMIx0fDGxD9fh2a94ouVG0duQGN
# DATA 749LLKQ38iYW934XXUPGGPJrsi0nE8Wc630bnwL62KgkYoVoHsap9xDR4nC1dDepKP71mOpY4jJJmA6PEFu35WX+XyUj8xWLukAd
# DATA 5gvv7Muzfzn/7PyXq3oy/0z3/fbs1yL5wnex8gtUYb46+wN9/Jy1ZL6seEZf5suz3599DrmaL/FTVT/1pUdfP9dJ0W30wp+d/1yJ
# DATA y1A+zv/WY42ZX0ObBio0TlTmBZBpnGnNrpVY3DxKIAGtPPdCCKbf0PM1iXsc8bZtODklGsbcvUwvnCt3GcdH2dOucDkbblWZuc+3
# DATA 5G92GjOF2ZwZGW5bZWa1XW5OY4YLaO76DojEqa4no/J9Q3A/G0Ev7PddpOHpdUrLUB/ICGOnQmBOMw2gMZ6JoSGcuMz2prp2VRkz
# DATA CA1jgvF8Yk+gDsFXPAWS+/iRx3bhfcjbAyRse4T9kes2lYv2ITjaNdM32mwWLZjTHHs/yIdnKxoy2yxvM05Z6UPPSj9mW/adeoxz
# DATA 6U/l0rWczJU8+csRk709L34DTnwnH76jC79pDy62WC52vm3yGfaYm5CUKRc0V5YxnBN5zqk2o1BJzCD8xnQDiHTNqEkzWa1FMYx+
# DATA hrhVSE8cxynLxaCxtKwMlTzMcBFHxo2iMFZDxbFeQkTmFGiLY7uS4pFsM8M0gT72JxJxO0ojPg8g1a63uqnYOnl/UCHw9wv1SA7h
# DATA /7lKUgszFGVGotSJxTixGCcWc4NiMRf4jN0k4S9EtrcKz6+kU/1U4Nzpwzh9GKcP4/RhnD6M04dx+jBOH8bpwzh9GKcP4/RhnD6M
# DATA 04dx+jBOH8bpwzh9GKcP4/RhnD6M04dx+jBOH8bpwzh9GKcP4/Rhnht9mHan2W/Wr6gPMxqNguHoBdKHKa8576QOY1dLo+75rc64
# DATA 0WkcB73md+l7sUb6nU6nOVytzlbg+d06VWjnOGi2v0vfi8+RbXb7SpeF21LaShruVHRYggKvRLNXbONms5SRftTrlBMMgsZVExzW
# DATA e0GnvZJgN7jeHDaa/vXmsCmmc305tBuF2vIa6tBqlEsmuKGVrUa5lhzajXItObQb5VpyaDdKQxK/vp5yyQQv7inXkkO7Ua4lh3aj
# DATA XEsOC43Sal5vT7lkghf3lGvJYaFRriOHhUa5jhy2Aqsv94qt7DdKKaoLqar9svNvR42SFFe71wyba8XS1omOtVoNS3RM0k+NJJgF
# DATA UnSqK/ppQevpEmh1e1YCrd7lEygUodd+yiLslsBl9MwEo2k9M4F7lp5Z2Gw3G1FRz2zE/7P1zOhrLxoV9Myi7jDsD3M9s06/3W61
# DATA jZ7ZsD3ww26uZ9YdNMPgxvXMVNRDbWgwMyEJxhOW5ACFFb3Qi9Rmftbllco1i/7FlMs6Zt+JCMTGYUVyUtqLsiY5OxDJizzF1NW6
# DATA 78XZMNOX9bvk9O00OT6Kdlsqau2yOG2lWl51tmMm2kaKYedAJvIrq4d+w1okVvf6QTEKo82V91iOw2FywgsxWHGre9rmrLrtccCC
# DATA Z8VmNrdhP52exKrarm/WQLPr9IKIhlVbJZvkyXLghNCcEJoTQnNCaE4IzQmhOSE0J4TmhNCcEJoTQnNCaC+3ENpjZd0xNdxdJWWG
# DATA z1ToChdJXcTRPVSE3C6sm3dpYCOb2YNpxXfrh/Fr/MRh/Oqr+49xkW87jEd7J/GM0BXhsNP5Ivk2QPyHEMWY/oDT2X+se9D8Lgut
# DATA sRDIXjPoNXvtTtBr3+Es7X+L/6gs9O8CA36fZu+NQAZef/9wmDyWd5RfsdffP3zCtJl7/R/Wf3TvLr1r/1Ao33Dhm5z0q/7hk4jA
# DATA uuKCs/Ii+m+c4J7Kxz7drdhH50vyemrYeyLZg3HcVT//OIlnezxaUQ1CHw6d4VX1oyzQ7u2FlT41R/hqv0LoMUfyqrST+O5GNDuJ
# DATA 0TCT2DbIu9I9qN3oTVI2mjnitYzxZUaAA+To93NsJZgN9ybx/qHUUfF3XpWmibsaiu/59f3iDXDBKj9v4N6anJ4mY3uiJevM0U/H
# DATA rOKYVVaZVcxhYMeu4thVLsmuspEU+wZYVz4EHZdmAJkkzPfBnF2GeOXZEnndhjodQwG6KpEgLxlxYS6QpVMP5SOS+l5gk11RpPMt
# DATA Qbq2LUfnbxGjY/gC08cHzD/QFCUxOnVPLkanH1rRiGtLUo8EIm3WkmOf9Bai6xfd6QsbMCHQi25kht2PTqIJDaIX3BvU1b0zgsCl
# DATA e3eXrmPzRi/nFn1hVev+Ums0iD/KCD1EQ0O1Z+h1CGQZWhyB72WqHVaS2422h0lsvCxZptDyHYmcCvi3BTWCwyHXp5OoBYHEmaLx
# DATA oSKeeurQvSGLoXeusMWMG/ds/h8qU4MaZqIbhRGZXZvWRl3VApOd1Oa+DowhuS9xoNOBzlXQmaMLhzod6swuxJPPjOvvAUsNcSY5
# DATA xA3JUZi/AZ1GkGwaD9LEosBbMkJV/Hch9a7ZAOoWq9x3xinmPUo5Qy1SwlRyg2Q6jdJBrH0gI9c0wkoLNi7szP3HJZvfeyDRqv4p
# DATA YmYRdpnAjRoBJdH+JWeKvRRr+LfUebdViKrCs7BE/qTAqcIc+sccAJkrfPAZ0mkRp6PyJ8sNQjioM78We5qYL3SC1Oci8rTuMAOl
# DATA /dQKsEPQFH0BWlNyX7wNB2pw/iYDuE13DRIoblB3Oeab38i/bn6GjQh3f4APW9ClOGaN8CSEakMSOIkt8K7QwtjzIR1aHe3MJR1o
# DATA UDLaHRyxltUdVZd2XZTkgHg3jOnnEgxma0qXfHvwn5/9X21TinK2Vc0qKKaoKslA0sWpgDHCd+yZoMmjkSQ7IZr2VYG7hjxf9O4P
# DATA h6DGo6dFC2iAzkbWzxNF1k+G9goeZPgn3pEVUbRiMrApvaXmvR7OclXA2VAmpfLT21CEwUsadXKyRiVIHzu5Ur2WrOcK1dvcXL0F
# DATA W5RaBl4WDE8FWYQTXc/3WU+GnMS8IrWmJ9ZcayE2ASziaWSLss0nS5490/xyKYieFZBURN+7H09RVyNCa9kYYlUMvXHJD/B1nmQM
# DATA 0WveWxBfxGuGcTZYZmggTkkWJa+jlk1/u2z9bq5b1XN1rWLEp6F3gQ+6Tt/E3p7Qa/zHPzaglTSkOsHiwQx65ieQDyLbWlLdUVvI
# DATA FD/zfGrQHoIWsv4yiGgOUvM+oCGbpt73xbDFfKEAxTpJfF7RQ3jj0HvdvgNnCCVcwjNptcmr5n2XvkZsyNT+12bIV67i7SNEoZo/
# DATA JkdLkwxKItV1bODsiDp+Vficci0wcAeSfcGY5lKHsuKTyVggd8NIEacJlfQ4JoTy4PvgLsXJwIx5S0OTSDjTolQVeRn9hiUUyRtX
# DATA +lEslKfQIzuOE+oh6uFQRp7nY/BoX2rw+G/LmFc+tfPWjSAVTPZLPg6GzQbIGEgDI5kOodq9bBLPqT65c/DYAqEznt70md9URwTB
# DATA oAqvLkysPDR5R9FCmo6rEAuJWTKNcOFoGfHAgafjmUxUaFxaXMvwcfPO7w32S9BEio1pm2FRwhqLk0QGZKlajMaZSGgKUXIUp+Td
# DATA TpCKtmOmsY0Nwy9N19H1U9XzCQsyqzPeSUMTTivSaH2sJneUNp6YJljI5bkDRgqWnZDhBZi1XLlFuCLLxjZcMVeksu5RB1MLvJpI
# DATA WPy3QEULvlJ3G3PHk0apXaT19HUIueSzLRdycSGXNQoKLsry9Y+ybAygPFeKCoWjAquecmJrLXiTeIEjzsyEwpKYULFU3oRDMPmD
# DATA fJ6EK/ZZSzA8z1zlF+knWQc/ZFWSj77ce40G0nJ/00ffC8frunKWzzqXLxfCiQyHZTmJlSPp0n8HCaxD3nY6G+isKJbHPO5mk9lz
# DATA e6wR5rCe4y9cHrUSMw7uPWBMbkwEIsjh7NSsWn03OYEc8qmynW97fGGJ6BShqm97b9D9EQ2mAEMAITkS/jYmYfGUDW6WncjsYYGN
# DATA dh4vHTP/fqwUXbU2FcRoQ8Jm0McFdxkBr37yKFrRiypay9sxC2ZyAJKqYzlYUCGl2V+GJSdb5zJhPW5b5fKfWJbyf0Ny8vxXHhQp
# DATA z35z9ruzz1cVLkt3/ikXvMT9Fe/8p3TtS/rvV2e/885/cf6zsy/wBO79Erf/XiQw6favzn5z/t8hXunRh8/otj/IrU7H8gWAbF7G
# DATA cf9UHUA0Yz0KzZNzHglqnuyW97KlTFhlQz7r1sqD3IHhM9iZcERgJtOoESas3OEQJ8PSwpg3z29RsXxdaMBEKsNJWBYhnHT62xaw
# DATA LDXJzalXAgccW8O9MjxWQZefyk8oEzRPfKhMEiY4Q0TsWgUtebfEOMw4XgPpHxUoVwjGiVru2oLXLm95H7j0SLCK0Y6u8LA5RIBN
# DATA CwSZMUuA9pvxaBQPsCEf25Zlx02kNcD1rbOI0qCfUwn3ryha7mSDm2FJsXc9K13LnQrhBC6dr38KX6/lLS/v4l+SCM0tuffr9u47
# DATA OfdL+/Zbc+1iloVqyGUun1m/uQmRy0IZMSUPiwXDtlIpAJKdzhfiCucphh7o1I3DfswLf4tMtxo9cXSEBZaHZAaZzOPJjtUyN6bb
# DATA 4pmNB57EZJBY/hKFvwyMf+muEpeoRqMJiGkD5X9CQz3OsGENREk76tzzttcVWUllSdUCWJAFIc4lU6QgFdQhKgArn1l1HqVVRnXU
# DATA Asspj7KHFkzAjchylQDbRtjgNDCdBqbTwLwRDcydHcxOM5lL4OHbg/ZXQfbXBOydOKYTx3TimE4c04ljOnFMJ47pxDGdOKYTx3Ti
# DATA mE4c04ljOnFMJ47pxDGdOKYTx3TimE4c04ljOnFMJ47pxDGdOKYTx3TimE4c87kRxwzajYg1t64ojtmLei+QOGZh5XknZUxL6s1v
# DATA 5SqLjaKqWKdU4Q35XWq8KFnW7LbrnTUVDtnNdjBuNqfVZtPzu2OROrOEx8pqZLnwWGNF9K1u5bUkqbaS13p7U177/Xa3Fa7kNQgo
# DATA r932deW1Z+W1092aVyVmtzavzX6Xfy3mteHXvYDs93ry2uheiw10Bt126K/ktVm/Thtodq7FBoadcNhetddm7zptoNW+FhvotLv9
# DATA Tn8lr63u09uAlRyl1mx3xu1G/dhvf7dbkselAXXQupqIHY2lWsROhmVLxK7ZpmGju4OI3XDUKorYNaPmsJ6L2LU67VanZUTsBt1B
# DATA 1B/kInaNXqvbCW5cxA57qKqyuqG9a9PSr7PU6rqMOfP7L6dLVw66NvKl1rYEXTllPqeyWyy1vS2WqueEeaKrqzIq1qynGZgoqClX
# DATA r7WiDoeYGhac5D8N/t3owsUzsimvK8pwYgzNojqdspp1KntXU4yTFQO1iLu2CUxorxwv2Cg2Z7XAFmy6ajFOX87pyzl9Oacv5/Tl
# DATA nL6c05dz+nJOX87pyzl9Oacv5/TljL4cszcqKTmOeVKhvyVf+fAefb2jfxWhOQabn7zyljr+NzQnIXFYj5XMWJNtEMWTPU6dldWE
# DATA PzOrfUL/m91f4DZJVv2gBNjUNxaH0ekOacLt8QmeNYnfKafCyViPZuwRjNyZ40F0B+03H7R3B+y/xgfsL8t++NwcvM8DW9vZEJnk
# DATA jU+zzshDEbIAwfKYvm/jQny25/RfsBOrF7Hv5IHKm+BGLLEQXDMxYpnH4QJWxPtKoIfJEKhWqQ9lnJihFvpgiWgM72DwjpYQBetH
# DATA rA0WWqzf4D2gyTr8tPc2XU1Acq/ZD4UmiiUaFLsC2W2iCZzlRDmbuiJvQPXzmXKcQ++LQeBp2Fz0aC7TCsUyXWY93MqkVOpyiF7b
# DATA 4hfMuv0gIU83VqfVZfOrJt9+PwTdoqHpT6OTMMWBekUoehJO5Gh+qAzUm6AgrJPAAfQ4TIWYQjJfPA+9CJkk9XvLBYpkDkGXOcpX
# DATA 86hr2ag2zKQlWMWGBwhswvDwZRiFhko9zJilQRFrhSxPw6fV48WW7L0D1ZtLZA6jiMmYRaShDQkEmBk1fpgqAYNkkik9RqOmw8mk
# DATA D70TjEKcX5y235LJD+Q1ayrxJTqxbqfiMLLDyGWMXLIqR0vlaKmugo43ovEbo6v6Tsx9gEFCqIieNIMN1dhDi7vqljkRb0McWII7
# DATA LIID9JhGqDmwVG6XB9aPmdHJXMgVbpv1iySCG3UBsjuoBEvUCZK9JsDElzgkhJdfkGH9vMmwuZBnuLU+w5JHlWW/nOX65jxzaMw2
# DATA XZjWHr/4jkSm9i+s5qIKs/6e5zlYm+fWVbOsA2Z0w3vrY24X5DhPwGTaumTV9dpsW7lW5qMz3SrkeaMg8uvLeDK0PBpGixdXF/k9
# DATA ccPi3cM5H73hBWw9lzLCyTx68SkRxQ4lxR/TQxH0uO57o+iEQ9ocOF6YiCp4sNYQyR+lTFRn/P8sOtaaV4YC7PtqXNdDIQTXQsii
# DATA Y/8sA/Ka91eEFIY876GR0RpmCfYPsTNIWNe0RqaEsmUg5c5CJZI3M/TAlI6mGaIDFy82Tdm+xiDc9q4OhDsQvhKoXkFbDoc7HL4N
# DATA Vj8/tLHK2eluwDEw9AWbBR5yO+SrTC88zl2doiit5Cym7GoMwSn4OrG3Cl4Hic+FshPuVQUR0edGIoiSLWORmZHDIJs4V6+snpy/
# DATA lDs2KPD7MAo9iyDvPHT6ybvoJ884hoonJJq6+U4JJ8sUAp+2KCfrsKIV/IOK7fOvoJzXxiVlJD/aLCGp61VEJO8XIvcIaZPJQJQ2
# DATA jdBMJcHUNDqiGjPxWY7DiiQW/WeEubNinyWLzPhGum22iGnCLCsQPFeueW+EaXoKUtZkVgyPpyFrNjJqXaSnKkrMpKzYA5lKxhAz
# DATA T2Y6Tq4mD3YnzVd/dBfJV5fMHkjx8luKb+pXsyjSBd7syx0zhMapmYk8lVZobsqXbOa3Njez7hSqmU3QP1+Skb0WPGLohn4XQyxA
# DATA TiiarCkhdr3KkVmS9cIFIEzRvPQiiWeT5GRyKpTQKTMbY3CFLzJLPdTmvIEPA+TYjIpP1YTbi3ZrjVgYZS7Zjh9uETPOxyvdY0V6
# DATA RFEkpxG0WMnlzIaKDJxbUiuB5f10GIc0C5wyQB1Fi1Pyp0vUcayCV6HuyUpuzEzmedGFvGuuj5aZJRxyvo8wI+WYG0fAsEAYi+Da
# DATA U/fNbQW9tXa98hj8YOcxmAx2QbeIum7kzVh7O3t4ujL+am0baVagGiGaZpAxjqZxNmfua+9dHjFDjhJMwvQItNJgZpxlWqf+JEll
# DATA fJW+IoPrKIREMsIC19Iv15fq+R9Wv7vzsKp8F+Er0OujqKFyVMNQK1ibLinr3hguEw0WBYci2sKn40COg6ZU+tbx0QyhHpmIaoSJ
# DATA wApTgwN0pvOU+epp1JVm5nxcR9/boWAvxND65qWGVk3rDmAyTMMTdBDenTCJR9ZCtQqu6TsUeohCbAulygHtveAdG89gRsONpSHP
# DATA YLmoeRzyM2vZanvAIA3nqHM+Eqr3U+gI2dO169YSXqlFb1fA+6kitF//mGIugTmIyNvHg6wogfnF+Wdnn5/94ezL81/Q559CzxKy
# DATA lX+gPz+FjuX5Z/riOlnMr85+T///4ux353/Hcpfnf8OimH8QSUxO+jd05Resn/k7Vs70zn9+/rcQ0Dz/OatjUtpnvz//e0ri5/T3
# DATA V/ROSgE3/ZR++C39TPf8C73ky7M/nv/SyWS+EIFSbEvDcKWGRWV5nHR2ILEodmF9mh5U+PsRNrsjijqAZJ0SajkOOXIVmimCibmG
# DATA HqJwg3HNe+vRfAL4QoMpGgu5VoAmZwfeqp/5xoT8l/RE5M8paNoxVD1m3LaC5kqj3JyGJhuluQtbC3lNXUUAVxQ3ybTjxNz+gL96
# DATA IO1aTkASdp0CmnEmWUH0UHY2RjjzG0I/6DRaOPXMXdruBpQzeZWUV8vjKaa6SM0YgBqeFhEfURvAjvlYv/deFGZLtXxLNbaEKBSr
# DATA K6DlaKw0seeMdYa8RTyJVMg65Xg5AaThcrIqp7mbSW5GOuW+9qwUNXcrh5PUdLjgJnCB1tq8Chx4KZZTbw0KXD8S2AkIXAoH3B4M
# DATA ELss1YItt/m89amb0OEsFZ8LjTA1axeazJTFNzVDcV45xwhiTJQep32QhmuLl54N818uwKffhsqQWI6Wr8weRosB4t67ynHmHt9C
# DATA DJS5LHf/U8EJQ+zLA2sUGGoov56kyCdrCniAF74pb8mwquL46OdZxvvIPN7DJVhEBxXJK6G4Eo9Sap28UYLDVqFZRnPSm05600lv
# DATA 3oj05k6+Zqcp0GVA821OAa4yA7iuCYCT3nTSm05600lvOulNJ73ppDed9KaT3nTSm05600lvOulNJ73ppDed9KaT3nTSm05600lv
# DATA OulNJ73ppDed9KaT3nTSm05600lvPjfSm41Wc9gOriq92R51Rt0XSHqztPi8k/gmpR6TW/QGQjPW47ocnIq6YS+v2KApPFT8S9Au
# DATA 6hf2hqOou1rL0AQMGmM/aH1a7Xot3wt8z6/3+E+jVe02PcLH1V6j2qp2elU/aHtBr9oJPL9DXxrFxmh3u61eJO8o5jloBnme6X15
# DATA nttBnmVRFrUMo9VoR6tSlp2e57c64253UvXrlL3Opz3KbLtRDeiHdrfq+91qp9pqVf1mr2QtfjSI/JLmYb8djsJgneZhc11RmpL7
# DATA gcpxxxJhbFpFKdr4sDsY9NcoMvpdrxF0P+22q00qSaPn1alMXc8P6p9WqS0aTSqh75WkFcOo02yvzVur28nzRglb1dyzLKNeVIv0
# DATA m4Nm+wpKjdz1tFKj9GJLqZHyMujtotRYuAKlxiDqRkNLqTFsDzvDXKmxMwyGoaXU6LcG3caNKzVib3t1G6Qhh2vFuAQbm4c0krFF
# DATA CVHKkV+aETe73/TwL0ENj+FGnoT2t9YSo/zKcHLHqH9g5W/tXIJTBKGwHfOv426eg2hoemgB8EIoVLX75YQVJfyVi0KW6qRFdUL/
# DATA NuTfwmpVs2VkIzutb65VeBSwSGWWOV++XGotYK2XcNwo1XihMWg8ud4KpFICu/l2TqfUNDyLLU2GnA6k04F0OpBOB9LpQDodSKcD
# DATA 6XQgnQ6k04F0OpBOB9LpQI5CdO67flX0FGXTMcQfCc1oyccH+rz7SaTimSz3uKfkInEBT0hSMNW3sdFvz2dJxsFUtB8Liai5qpWK
# DATA XLk4GSGRBXmyOk4vR+29eRwNIn0aEWfkED/soz2KOpD5yRt3OtydDt/5dHj5iJY7KO4Oim/n3X5uDpA/iB9JF6qQf5qdYsk/lkOW
# DATA tvCNOfJokaaiy0zkUCeefbh66hlHQXnkVWenR0hFTmZm4SS6JH22YbWU0CN3cbo5mSI0ap/zdszZuzBn844SNkV82Hwfxkvc9gP6
# DATA u4Uzm5ziQuQPP5CPLwJftqmDS5JEvr6ZJFLVphBEvo5TnCMc64ZTyvkgsVnGI+ROpoLz4DidD11WmvKcgsBzEo/kBHOyYBWIjF0T
# DATA QlBIxhtFZEcTACKasCRy8JhLohVRnoY786pV8saOVfKW5gQln6wr5PVwAl4B5url7FJn4gvmzLUs4TCtqDdCdJmeRk3xAgnP66A5
# DATA R64Zf6gLEvqL5WQ+EptdR8XofnDJevnB5nqRHqUsZTlkZJLbyCxMaU7qzWhO62GcYWFQULdiQQI0A7n4DxANm1Q0E4UyEBJkrCNC
# DATA n+cY749PNbh5hjbyX3e0kQ+SJXNY/Hh5lNeHZpuea/bpZDrCphHINNAgMMf0Ch2C1YyUjNGQoAY5swFV3GScLHHireZ9hAkBcysw
# DATA U4LguqNJ+BND1PGU7LP5UHjJ+vlgC/esHlSlhmh+7c31JamhD9LkGDZAZabZzVFkpGN5kxwZTbgcgIXj/sxbzlBcPcKAIJgFUSHL
# DATA NAHzPqiieXH5GfabD3fsN2zUirnFkqxlRoZpsgT7+BJMFRMBDymfkUW8H6pYw6EeWcC0HMtQyrDMJuINxVxovC7Xx+1S2b4sDA05
# DATA zHaTcDcJ33kS7mbcX/MZ98bJ9HNN2cb7WMyOFlFl5V0t916jDl1uYb3/EsU12+q6spXS2hwqF8IJfyvTn63sixSDGSTYOSQvO50N
# DATA dE7USeN731vZVqkn+avsctZj/IVLU/Dvk4KyF8QnWOuFGceGZJ40gdfxhfwhPjrN7uY55a17keicdiS29cyWKjHfAnAwG6i2ALX/
# DATA /Md/0DCCXzkOhMpOEKS3iCYTnroooQlh9PoO8GfmHQnKChesFjEECxvNWMbLaV83V+il49PFeKrQLANWnhscxfKzID8mI8O0GaRm
# DATA FueXx3seQdKlqJErVFtplBPOGTZAvQItMkO5dMVJmK5w6hYblEWNDHBkxaqXkFbLSsahNofadkZtK/bm1k7c2skVENtGcHiT5Lss
# DATA 0DRSPPpM5o665oX4AgfvsyeE3wYEcM7Ps9daVpZOBCsythwWrhXWNGSpny6/TeMvn/3mK97eYHqR0L1+1Axn5oJZYZADImXJeL8o
# DATA dG9Lxtdr/ub1F7WhwM6sXNolt+Zhk938islv7zqzqzZe0O/vaf7fRbIomMTeNy/KtknEZDu/ckE11618N7ZmW8FXs2Amu1J5lUtM
# DATA PuItHqYrZJZEFCzs3mtyJljlWW1PtoNq+SUZf2KRqpqT71Yg9o4k8ZTiT4KtWEorHwJsVurvZ2Z/CTqfAbfvSTDVMDWz5PDJOJ5E
# DATA +TgRg612gb06KVPempUO6s1RTt7M9MBqhRMQVzauyNY3grolE9A7rbyhkuozo4HmDsaQao09VKrllO7H9uA8HeaTHoQzcAfPqQAx
# DATA zimG6ZwXejlyDClyhCtPxpEA+HzgQslANM3jGi9sEeioeUrMDiU0RNPZck5Dj+IPLpJL3+F6f1nQsyXCxXN0nkPYOlz/yBpcX5z/
# DATA TPSuoJz11dm/KGkuiHNBi+vzVQWuf6bbvoRAl0hrnf2rlQ59YoGt39M9WmTrj+e/PPs3o9J19jnd+CW/6zfn/50VunDSwTv79dkX
# DATA Z/9KRhNOnODWC4H/GdxbWzcgFZgmkHedYpxgezM4hpVaM9CT05DE7H00Ms6E9fuEecNl6ULTbleUbugROvs47GOcktm6sGGzzYDs
# DATA vB9hhrBNbOtjustkyEltFaB/PjLcttpWqVVuTmtL1L6N/hNvybbeat3544yaW99YNLDrlNgKRdhKiyuoBUIpjJPXuqC5rl1a64OQ
# DATA QCd+ply36pV6vc5egyqAhqia9wE5EIN6WMGCJ13jcI61YL3zfxH2D5FJkaPOjAgFmit6RI4AZwvKGloXmttmmFLsPM9KPOvCAjjd
# DATA LOfer9u9a82sy3v1lyOYd4se/bod+k7+fGd3fiveXKyxUHQ7Rvc89aGb0MgqFJwlfjKl2W4XkybdYaYWzYZYNOsDmYfYSVyhgsaQ
# DATA 9KFOE1MRJjG0pGZD/dpRGE8QrxyE0CpibaFiseBtQ1PRU3JweoE5nmVzFAkhUuohu6pl5SkzZ0Am76P8s0oTb0Ufk80hvEIX+Uw5
# DATA nzbn+MYMK3w8h12yQtQ8lABsMmTJLIEFmTkrTiV6cErg7REiZfEwVCfZIwGGUYZ9iHE2xjpmiKjGQHRXUK54hA2Ig3E0DT3e+c4q
# DATA XHP2RU5Ky0lpOSmtG5TSutAH7TTV2RE+394s4CqTgGuYAzjpLCed5aSznHSWk85y0llOOstJZznpLCed5aSznHSWk85y0llOOstJ
# DATA ZznpLCed5aSznHSWk85y0llOOstJZznpLCed5aSznHTWcyOdFTSb9daVpbOao86o8wJJZxVWnXcSzuKK5bz0uOJEmqnuF+go2n63
# DATA WOGNXm9zjdcbveaqkFMvYEkqlZQlLtWpd3u9/jpxqYYkMohTpqBSL2tb2lINzicfmOsW1aSGvUanve75Vmun53v9Xru/7vluc5fn
# DATA u1G/E/rlSpgGzYYXBO0qGXarx+YdTBt+q+oHvsfXqnKt6vuNqt/sVDsdz+/6dtK8YbQkz9Uddoe9dTXIcmEly+/0vGbDJ4PHq736
# DATA uFcvJWfqbiW53hUksLgLaQks6Y2WBFaj3e53gqtIYNWjXhRaElgBJdTJJbCCYX3YzCWwgm7bb/duXgKLZkJV+n2nSXsQkK8sxq0K
# DATA nkY8nk7R4wNyRvdJYzgFPnWBdQKpDq2sS8RbTh6XQiaWD1i5OyzBfgPFuwqK5w9or12eB66b8+koYZejhLI6iDjhmsW2drEQxYUA
# DATA mSN69sRHAbn8CeMG16zYlWW41kZ8tKEWIwybRLtM8FhlB3Fja/rF3y+op+KL2igOxxULW082P2/89AWv2TCF2yzrZQx8Jzmubca7
# DATA eVpfMuZ1NrmcXDi55Cw4nS+n8+V0vpzOl9P5cjpfTufL6Xw5nS+n8+V0vpzO10um8wVbUCfko+Ghrfq1wJIpVwRKd1dsPVmmgwgG
# DATA wlZ1GI8YZKqOea9VB+BZjCFW8FaaJsjjmwp5oXsR5KExOj2SMdm89m4JTFtzAoawFUwuKqL+hW2N3A77ojlmEqHvNFR88grjGoHn
# DATA 3tv50X/C0afZmrFg//AJY/THeW6w1XIUz6g6lKoZ04gq3odjK/k3MPhQd0VItYJzjNNQzlBxq+OtfexRpvklv8jKnyLUpaEGJ6He
# DATA Tww+9U5wZlGhT/qNM0hmzbWPUztV/SP98u1tuIPbkNonL9fdvGT7jwuZETIqkwdN0qjehNOAyIeg/sMnBsx/8opJvIa80VvNhVdp
# DATA rIIKG12j3p4fg7wjN+ra4LNH5fKq4hpj29pfuJzrGm+3ZGgyh9dTQoyXpc72BEMPFumEpnx//dfyFZsB6ev+X/yFfKdHqU4/eeUt
# DATA lnh4Zf/xBuStQDcNhdniASP2PWlUR3Hv2BSuxKbgWBS+3iwKl2W3f6bsCiYAKyUSsj6LyX0Rwtzuva9puLmkfJB1CWrLeHNB3tRn
# DATA 93PmAcklHtr24APut7zNC4tCG58qVIeABavv5U/dQU41DyEfjd1IcG+UmBQVAvXq7eT2zx3ZxAtwuJr/e83KCUVSjOvWTShzjaxV
# DATA TbgsS9bHaaygWzxjrUbCbgAzhiXL8IAwc1kGBHwCIrPpUjgcTjlOXTEE+mKMynjYUOAlM2G0tzg9wHEQMqJPRgsWV0ojDqOzApcS
# DATA 3GKg7/HCIPONz6JHHONVzBoX6hh9Pc7JmxQcuHPgbidwV2LKcZxZjjPrEqhuI3S8KS6td4SwiQxbzeVVEIHNPFf2uW3GxtsguVeR
# DATA BV25uuiv6Z0YmnFc3wbWdImU4TIHywoE61SRkwlHtFkAAWvF7N3+AiGmQ4xp8ulAXVCIWr5V5A+HxdVtP/QrQaXxI3KKOkcbKOVV
# DATA UI3e9Q5/YpMtShCbW8zYmj+0ogAcsGTDSeLxVpItwsNNAd7QPSzduSIUvJFM3sSwctN5cXnkMeUReimFkdZRnC0Nwdlcek1FUZj9
# DATA 1/A4fCBDrGIzg8KKDoOim6h6YL63k1mRC01Ys0KItNghOcWPRQ4TpGcikTQ5VYFQ093BcCUEXPT0CU53setkzikr/FfzTHPBIxJG
# DATA Xg4WS6XCNImnuMgbjUBYBZI4VrsAd1ems1IyhHwqYsPkfGohrVUMnWJuqVf4TehQzfmM5VxMO//1QKi5m3EQ1UHUnSCqjUUcQHUA
# DATA dSvwfNZkr+8XOskMjm4RT3NRpgeyTMoEqBVLBVBK572laRBBsIjjO1xd9Du6yjBhXw1eTmYLDY8oX9hyNjs1fJA7Mrhydk1uRAmK
# DATA rACEjgIIqLNSv4+Y3xKDx5ponTpxvAapyh4FGBh/UupACsnoH3NwZa4w9QQk5yNOR+VO9tyYYWmzVpHZ+MCiP/K5iCutO8yQaD+1
# DATA AhmxcwDeEQOj3BdvQ5jokTqWvPkui8dWZBzN1y0pR1l8xGV/kz9twa5FbXDZSWADFqVmvgk2FtoYu6uls15BgF3XxiUF2B8/2azA
# DATA LhUrCuyYxEVaI10F7U+1EvtH2DJKJU+XmWz3YgucMXeqItLFHAjKnHoFOsYmjBAbKLz+koCuYkyNBzXvzZgJVpdMtOtN44xnj7LX
# DATA BduVWEWUN4HINe6tvDIsSgyQIKLXpUqf7aml7UsWdMkK/s+/+/3mGi5Yo1Q0U7qmkRD/Iq4aD+KFkbznX3L1Jea+JVAtXKrJXJ+6
# DATA X5C1pczji8Ori1jw+f0RHwqnucG0Hx8tofuoQr8VPdyJVJSoP4YE9pnCNx7ybzJhv44avaKtTrPdbPX9cCqmACrrvOrEWjDFAYOt
# DATA 7PMVVlvwVE+iBSSxZHeTedpjGQ+MXiz0cQppWVHrmoEZEB2C0B9lh0ZPagq1QcF0kGdvfv/tUsYnWmeceyrFp8toGen6exczOEza
# DATA aAKdMzGfhDEHc/iCOm4eQQD6TemQvCYhhpPlhsoJo+pHOFrA9UkVOEMIiRNayFOQ6Y2gokiuEo12LaZnhvZLVuQ7W2xPOQmpw/IK
# DATA pbdIw2PymydUBl2ZH6qjBGNFkB2KWaaEYaJhpkABjXKzBQvHIS3gEpmfUEeemZFBjapTGjUynkvGoHi0llVzcblFrOjcI5r/ahZu
# DATA YL9nWq8f7VqvH7ECn7VchfONee9Wy2FpdIT94HJAhAqSKZcBb5Oz1xvK84xjFTkyjEYjrmF7HAj7GZNX0wyNwztyjzJnjKaC+mIM
# DATA tj+W3aylCi2CBNmzaIMEc0Wqh3Ct3l2oJ3YcbFG7/mggGowT8GeFiJdSS+qGeCkW3mwZPWqJyFbQ+6ezr87/5uyLs387++P5r6B7
# DATA d/5TSOLRf786+/X5L0Ua7zdnn59/dvYl/p798ezL81+tKurZ6bBW3k9ZjQ/PfnX+Czx19ju6yHp7Ir1Hf//g0S1fnP8dPfen859B
# DATA Tg856KfRSdVI7/3u/Of091f4mRX3/uCk9V6EaI1Ymq03L1POhzF66Uy2BUOx4fsmNiPM94BjhBiGYPphpCDrG/j9od5OkkaDeK4w
# DATA V7bEeMS9fZowWf9WJb03JF9WB3JienaUBrVz2zp6q21yc1J6Yjr5SuKHYkpCeVK+GSORteYYndyIWjbvqJ6rQxdUFTJhxNum0Wzp
# DATA 9PR2aLNrl9QTWM9jOQ89iDJL3KxPAEKPboLneRj7KB+WyFyTEyXqoxXOmWdNpH/50AEaLZ5OcUYHYkLU2EaM+FL2t0UGuNypnpXE
# DATA 3sWFcBp7zs8/pZ/XknpXcu8vyQLMrbj2G/DsOzn2y/j123HrYpLlGrCk9Z5l17kJJb1yUfWiiIRUQ6abLHnEzHaJyP+KT6yIKJYs
# DATA zsoaqzBZHEeLZM7PRBkfaE8ILi3GyTDbRSbvQ9ShLGOVc0TViwgBb9yl4k9jbDBJCJVhz5Y4+txc6J1htkwhDBYywShVMsfzKzps
# DATA n0boP1yiU24Z4cERJUAEVlipThtDFk5E7muAYLXWM3NqeE4Nz6nh3aAa3i7eY6e5yq5g91Zx+1Vg+3WgdqeK51TxnCqeU8VzqnhO
# DATA Fc+p4jlVPKeK51TxnCqeU8VzqnhOFc+p4jlVPKeK51TxnCqeU8VzqnhOFc+p4jlVPKeK51TxnCqeU8V7blTxWu2g3+hcVRVvNOpF
# DATA wxdIFa+88ryTMF5B9a3Rs1TjGvWGUX3zO52ibtxo0O2puqEMxuRZTRKNPIlms563TSBqe3J4KugV0us0g0FjsNJQQcv3giAYB536
# DATA sd9sflptez2/6jdaXi+gP/VqF1+qvWBNy61K87UCSq1VHzfbn3Y6XsevNskO/OYFqnMmsRWZuKCztgK6lnIfZd4yzkYrr4BG4b3f
# DATA aA6CdqO+kuVGu+75Lf/TKpW1SdZS7fjTVpPy/mk16OkrVy6AH1xB6I57hRa6kw5mCd11mo1Gs7mD0N1w1C4K3YXD3qCZC9112q1e
# DATA u2WE7oadQb1vCd11/Ibf7NyC0B26VHU73vDYvVi3lvXhvhPRKBCHFUm4tJi3IhXX4AWzfLmsmLTCLStBKl1DK4HIUrzfTmtdBP5S
# DATA TtXj2FudgZN6Ri2BrS26CauuZtLA8qKEnEpbpOvWbxUoK9qtyqytrRnj+PTqV32bGtwOVnBTUMRJuzlpNyft5qTdnLSbk3Zz0m5O
# DATA 2s1JuzlpNyft5qTdXjJpN1vMTYrNB7buipDaEKfcXtn/lnzjJUeW5VKSZ8kinMj96FGvvhcuxjWeSe7xxf1XqQZwHJXeo4Joc3DM
# DATA LOd8+17hHXfkG/2Y8SiySN7Gdrw9307lYzlMZiVSfmcpGX525ciZVhCTKaA50uEOUbtD1OsOUZeO+bjj1O449WWPU28hvr2pY9bS
# DATA CxgHg69dVlnNMetnSORxG6oLQ3U8W1kGvnp7R/uK0lZ3uxkHMHICePVUPjap77lmQVGLYRozAV1LyTZw7F8WnbDFgteiav5m4lvx
# DATA p6BiNm4NzYBD1VL/F2RXP2/yay6YDPvtdRnuWhkOds8vO1WotHE+OJt05YJMqody3l71vaADsZJD38ph185gMXsb9R7eUD0qMqRB
# DATA L67cwxuM8tiNsYAXJif6QPI7I7BsYgzhY/gZOzr0vYxgybzCMU3qpRNE/SenHpg0YWQx9PIEFEm0XtS5xOr43Dh1Q5XikJKgBAFz
# DATA xjrBQQLQo1LSx8FZf4ItOcoWWHfnKRVTME0ZEVskADgNzgyM/z97b9vkxnHle/q1PkXNTDjYbQIgCkDhgVRTl6L1NCPJvCRt7V1L
# DATA qygAhUaJAApCAd1sy4qQrTt3ZmIc64jdidiIG3d3YmM3Yt/sC409upZlS/Niv0D3V5hPsud/TmZWFp4a6Cc2yZRNEihUZeVznjyZ
# DATA +f/xMmoXJ8k8Wbu5Y4sBwGRD75cmw0h3RO/S7OUAM6Q+AzC4fXewO1glCNHO+prTAQ0vzsFiB4l1lux6S9bZrS+43botFPaZywPx
# DATA grm1ELxo9A1ykoBM/UlZdFvxD9p8jBSmyFqG6jNXFXpOFDguA5u6oIB00eTUJWpSy+GpmykhztU/ZLVNU2AR6dcnSKsa1lm1PVOQ
# DATA 5j09eiI0SwVOpfmpbItFmGd1j3KSLqGHjRKzobLPUMHoQxopQwmBSU3KGygKnfwm32CMknkJbo7zQxZ7lShHlMU6xu+YiVrMc0CK
# DATA qugZTeNJgZXZOTZalT1noWnFexsfwAYpgiIrAEcw1kT7ARbm1sf6EaArKta8TSnq6oi/oSWuujS7RWwoCZx7BZ7yFbwjbJYVVSf0
# DATA GNNkP4KKVcmzjOqElUWHHoMKFPVlVXT1Cxdj/BIJ2Nh9krM0naW5zNLMjVPOY+o8pqcZqM9emFJikCplxUmSDFmljhtEJk85GEhT
# DATA WSqSWFL1vCDOioIMRtCdQzPC+jRTwdiz4snqnWpXvIy4HQXsTbYSlLqjtEm13MhhoucbM3YTLuBwgA0MIpDtoGCbQMHE4rJNq1V3
# DATA Gj830130l9X3a5VOzlX1efXdWsYzb35cf4xYln9bclz82359NcpFF4agXH4yiqgzGbNrsYgji9oyxPqGH3j79kpGpVamC8qN+EGk
# DATA CGQ0BcFWucFRgex27P1tU73o4esU4yVCxh6SFGsecqoj5R4CxtZhmPZFS1Vb6HRpMEgvgoNzJfn3+DDh/OvSODXO5161nM+9WtPK
# DATA vUe8UINkc1+rMgmKpQA6T1mOUqQx5S7xCw8i4IuwWddTh3BFqPQCcivXBrfPsGB1hlkNWvLsLepTKXZvTngqO5YJTJZvlblaV20E
# DATA Vr5NYUrxMhkbTvFoNsWQA9HSQX5ixSMGw3qo5tHsSlHwzCTsADsaB9cg7+pb5N19VIGJyEpk64O57JurdtVKeS77CjyVZhN1X4oi
# DATA pXmqKKWC2CetEfvRu5PwEFt59dIA681mSwPnyTO7D98yy95bnV/ZaKAQfsmTUFvXOpPeZE6FcCOA7hN64QHZHMZMJwv3CTW8gUI7
# DATA dVl1eJh0meTn9bEO7D0UoWBmWuGKWT4xqzIpDfSU66zJixZ9EdlmD2Zb17TK6ozLBkbJOOMYyBtoOg8f4aryuow8v0k1rKvzKvSq
# DATA dd4zRBUV2wLZhUDTJeWIEduNMfJc1xJvfxYrvhdzY5X3hs1G3nJ+XRFeL4pDIsN49eIpJGZtjtf/ffzNya+Pvzv+Goytb7zjfz3+
# DATA 3fE3x//9+GtGb329COz63+mnfzn+Hoytk7/HLZ4guY7/7fhP9NO3J786+ccCwqEwKazv6Lc/eid/h5+KdMc39Puv+U3fHH9Hb/76
# DATA 5AvGgwHZpQhgv6avf6QA6SfH7HoeXCoZ1A9d5tDmAUkfksbwgVKT1LjAyawzZfV76VAow6KpwBcPMP2Lh+KClHYLF2oPp8/BAYBC
# DATA CT8FDiNvROXtnh2lkZ+Eg7UYrzewMt4Nj0xMHcfL9rWoDuKqQV5LSuXySF6qFmZLRo9UtRzEFM/J0fz9Uhv1ze/kKulFwrzgMlQx
# DATA ES182Zkf6Xg5oNdmRXfhTK9HUQY6yFgQE0BSdZdlqBxccl6K3gZ7gURGmKEK5hQxPD9H+Fry3o67enZMvZtMr8U5pVK6QPY6vTKu
# DATA tmcWW9mzQnudngqH9nLmwMWbA5r2dTYr4KVYbbkqC+AyDICNxv8th/+rGf2lYi7kggX9umaN6jI4YAvJB9QUa0Mpc97Xp6zANRCq
# DATA V5yE+XS+M1VbI3gLBIuExOHEvEkHxSmXBScUp3IdbEQGe8y+XviDsAEnhestmoSDgrLkaECLuzMUX9TlYoSxNqEawmvI3QzzxBHW
# DATA poDZMQLzgAIVlwecU9TG4ZqJR0XKYgaxe2RdTONRpB1VvHyG0LEMDbOlIDYLvVjsEAOCcpQwRwlzlLDLo4RtOORsNAfa1HS+2mnA
# DATA WWYBFzEJcKQwRwpzpDBHCnOkMEcKc6QwRwpzpDBHCnOkMEcKc6QwRwpzpDBHCnOkMEcKc6QwRwpzpDBHCnOkMEcKc6QwRwpzpDBH
# DATA Crs2pLBau9rln89ECmv0gl77OSKFLSw9b4QKs/PFD7yq3+wH9dYcbapOvWMzWkabqjYlh7iMpAxqrEgppCzfzyn1zJddxbcLr57L
# DATA f/POXOhBy7/E0Fv1LPBaKxe4pCoL3K/WbQhYLvBWr9lu9+YDrwetCw89B3qrCYtNIGV+PQO9Bc1cAFEQhs3qQrOgxz3fbx7UgkGl
# DATA 6fmNUwhkq+tE4wwAMm5sGkAm7TYHIAvCVn0DAFnuCgBkQbfTK2cAsnoniJplAyDr9DqVbmQByIJap9W6dACZbqBr4VMlP9AUstz9
# DATA ZnTUCwTBJrSxfBCaN5b14zqnFhyZ1qNtLMoseWbTZYFSXVkgFdvxUCktWRP22SDKvTnnURDLAM/x/MV4k/yA7ASYVEs8khXjkZRM
# DATA mV9mWbLQFyy8oHJHz7Wo9/Yzu2Qu+k2255Zx0VqtVp6GhlXm1ZSyXLkV5spijbWTv3HO92Dchw5D5jBkDkPmMGQOQ+YwZA5D5jBk
# DATA DkPmMGQOQ+YwZC8Zhgx1gULpDqJCxMtE3b1ygZ3u/GlMZneU7v38owIcqgfRHluwBXS0D/DTHqrkHVOh+XQZrKPJzu5ncW9HHtr9
# DATA TAdNLRQmSDjqRKURWai7RfWqO3bwd1jVWR/c2JHo7d5BV/DhjcfZMbau4MQ+t+Y42Eeo3y+liGMfa96L9NNTlFRW8qCJ8WRH9VbQ
# DATA J5b0UwJG3Zt7Y7V7P/0RDLs7lD4E/ir9tvsZP703vsNnMihO9ONf8DWKx9LU5BJssv6OyfA7UuswoedGn9UwyvM3lb4z5b1CwumT
# DATA P0b52XuMQ1L585cTij4TPCg/4kSyT2z5O5+vfh2T3jpRPNjZoaQWkebdW2zaAvKmsoRiQkk29YIaEqe+xG7c3c+yCmNdlrjb91HG
# DATA 2Vy8rAapWCJXJYfUWLD7WZZhKDoUZ0zZGL+qyHks6YZ0xjdv6ptL4xmZJp+pmN+WO3HKju4rcERoYv0BTt39+xf/pM40ApsX3/R3
# DATA qYuhSCwEX/R314SN45F22A9xXJKXPxZD/zyrC5+rOsKTSd0mF6uyeuBOrvbfkXq2hxmsrnrWDYVKUM63qMlsJFLCQujj6sCtjC68
# DATA ts7Azdq8emqCM6SnPcXla3cXVs3PcmCun1nXJB5CZTVrDypRiIpOkpkDLokWn0GJBzQfMn2qroHmMRkrdnORpmAP4xFNF5cFipU0
# DATA eiiayyTHjHE6E2fUmXD6Ei++vsS2JJnroDvBKys5f/16nMx7OAQPIgfEV/XB6XAfr5omw2RCM7O1TJnrKFrx/BzhvgzSzKLGxkWj
# DATA ZpaJmJyRNePlloikSvMK212/rKWBBbNp5MToZeoWCHhKPclEPmyh9ydklRXE9SRa9oi8sbxlNS8ZYxYJuJ6wHvqzyZSlvmL13jGN
# DATA /CPRT0iU1IcRsV8j9HGa8ugLdEQ/13CcCeVMqA1NqLn+1Yl2OdEua/hdaXxdBzGv12cxmFp52Soj5fWW6ELZTQkjzzhK0NAO+0lu
# DATA hBKEgB7ASt49iNig6FhTJ5S5sIKPRU+oOYaDuAfFG4huw/kgElKjKOpqzNi2/BQTUQV8UHLakFYvLFHScvCUTeApw0SKjvXu1ed1
# DATA QJQJu9FEAl8+r74bu32Em32fP62+U5s7ii/En58HdIqde1uq5DdhOK7Wyc/KIseyYK+eFsfnWVE2smH8miSz/X7WGD5h2DtLeGhc
# DATA 0mxExiNrUWUbptGeD5KYta06bB56+gQ9rMYZi82NWb4XxibFYT+aXgRl4Bz5F2yXfz+O0iceO9sttAC0cRXcyaSXJePEFZ4yz9A2
# DATA HQ7DwRPKKy0fyOHhttkAmG5GNXrRiMuAxdtwCsLrziZaXJcGqYthWmTNcFs4Q2V9vmWtWvLtdRrjZd8fM3Vmsal9yraiOhdFK4UM
# DATA sXo0AstC8pKl6WQxIVX0riidlry/YSBG1OmP4k9nkVFQpEpKEzqwEqZ9TDv6IddE5OtUVdwLyM2sm9o2L0+pg7rXk5z8gOoOqyBq
# DATA qWaDITWZRGnkKsQWqkKNGiQ8WbidJ5CCnDNlVe6FLLuokH+DSE0yOduVhpwR9e7lh+Fn1YLr27Xg18MB2xFqqhDZLBoYB5wh6WyM
# DATA CRglMJy0j9TcoCM6i7LTueTxSg1yl+XIJ4rtRrnWiyKIKGKqRRZFlI6jTsxEWFG/nByxnqGZhI+iw4vIQXvs27YCltdnYTaUKtgK
# DATA KtfEXNQUXJp2DblrQ2evSD1mGtYJQeWhjDokAxumOnZQeH2yCFG/kGWsAsrCh1SpoQN5gK1iao/NtYWqvECujSwI59dwfo0N/Rr5
# DATA mubcGs6tccY1oZUukEvTKFdVNkd/hSlO1dx4N545K2Odd4OZjCs59rzRm5c5sPtbnVzU18ykl3c12COnuaJnvZxL2flI7Ayhb0mv
# DATA J6ZB2BW7IOeQ4F0t9DPbSKbX2VHbU3aVX0S38BFv6McrJFLqadMz6u9mnl+V45sYBiZk3JPxwmfucHEYPpU7ynJOLhrz0bzVvhPe
# DATA JMMpscp046iqp01U9XcT1cqpUfWbG0dVtv0gsvzptLjp27PYmSsmfrVl0fOt6FXWxE6tChp/lpwL4OkfeHu3eJ/ikExsuZHNj8nw
# DATA 7qsirZBlIY6F2HUwu5Src2Ma3KdyHPeWBJFVZOObsdqHubTCgSMmEU0Gu5apnVP4/09km3b0BJUm5j2MkgakI1OGw5CGd8B2xvQo
# DATA GWiYgSkqUDaL1UBKRSdUky2hpJq9vxbSEkNyMigyzJJ3bNFbuuBhJkIThRel4HXjX/wixpDC7pXRLIUgf3pEtm8yTDMvqh2zfjQY
# DATA n7JwPFeq2eKx7VfNloEl/2XPFj3+AB+yEj9TYLKVSxplNLWqj9iwXGIvh1VusQ5nE7KJyaSzaYf/jeGFX4M2mGcQnvwGfy/SDv/r
# DATA 8VfMI/zT8ffHv/dO/vPJl8ffHX978l/oye/pk+IWMuMQxEIJnEP2GIj4FTCKJ1/QDb87+Qd66Fvc9v3xv1I4+snfH38PXOI3jEGk
# DATA IB3z8HmYYZjqlU0suMKDeIIcpWcKyl/JHY5GYrBwkqE7S4TJInpApSg0AhhWhuBBPak2esZx1KHZ+Dq44UO9jYEGAEarObShNZnQ
# DATA BXbVcMOFUrk8tKGqI/o2cDY0cYd/Wbgf21esDvdR0lN7Wi4cbcgRyIEN45Qru8MablZsF441fOPpeIBeJtTOkGHSnQ1CkNeTKWv2
# DATA lLwP0Pdz35Xt8+LFL2yMp2fN/ieKw2zIPWUq26DgQkmmoV7LCkeCjlkAGp5eBVdbLfMt61nhDE9Pg8MZupH+HCO95haeZYB/OTyF
# DATA Vza4X/zYvtHQvuXIfjUDu1TLuTywmIXPquVcBpxwLpVYAQAJSHH+4o6VWH3OcT5Bobg0FVQOtDW9iTpF8fDma9lWrCW6YSWN2Cs6
# DATA n28bEgmNlzWLXTpNOrziyOOxRsUxP45rSZfm2qPURD+aTRIvHDL+jYf8iMyGuBNjaTxnE+QsgOgpDhYj8G4Eb5TaUa3WCsl6oOJ8
# DATA LwpTRIhtu84UrhgxEtmrI5Q6WVtXRd2eHUn9crRCRyt0tMLLohVuONRsNLXZ1DK+Shv/LCb+RVj4jlXoWIWOVehYhY5V6FiFjlXo
# DATA WIWOVehYhY5V6FiFjlXoWIWOVehYhY5V6FiFjlXoWIWOVehYhY5V6FiFjlXoWIWOVehYhdeGVRj4tVrQOSOrMOr2/KjxHLEK5xae
# DATA tyYVBr5X9csHxVbrU79RrDa8RkB/96tB5dNay6t49YpXbRy0Wrlc6vjtaqc3j7GjsOpLMXa1BbKhnPQTgF8rD/ALqv4cwa/WzMpa
# DATA jq1lBL+oGYWdRXCixQdsBrngK9VWPvhWdWXoJpm50GvlYE3owZlCt0uk6Xu1WuOg1hpS11qstQ5qrY1z2l+EETZ8L/Ab/XoQzIXS
# DATA CTrtdmcpinJ77KC0G40dlCZoYQfr3aDZ6J6KHQx77V49hx3s0t/dioUd7NaDRmCwg+1Op9auWdjBSlBrVi8dO2i2qUH4f3+j+foa
# DATA bp/Yt96CXaTN8bm3mYFSTb3eiqi7icOCxG8pwDBQK3GVBVofFhYXXjDndreNRl0g+Xk3mXueDzvAq8sfO0y2TjfOoUCbTsgUMXLz
# DATA Qd0N5w0VCxuYj6y9uUCP6GrZq7zM2yuLKfmkVeD75L/UH3vGvZ44OJethfk8WWO2rE0y2xMOOOiAgw446ICDDjjogIMOOOiAgw44
# DATA 6ICDDjjogIMvGXDQ5rtJssWLIaQ0PiqO6O/+qFm+WSkXaGapfjrkItyVKZvGfL0hh2T4oBsa2U3+FVy6zhABR97/9795rTK+daNo
# DATA XPqQ/huBtkbh3t0rv/bhjQ9YS53P0fFCDQKhHyWIEk95KMISljl8g7h47SPcy3S8sJ0ixF3zFD7xu96xj7JJ6rwoncKPHN32/v3X
# DATA /y8is5D2nWqlfFOusrgnugYEqVFmDiHmznafdrbbnel+0c90b0sKuw5nvedcbOsxYe+iaZgnSt57qPa2tstSONgzPR3+/ByNvAwK
# DATA 2Pxh9otmgC1KApyVAJb31+qz+u8ytUsqgrymFxldmx/D9Rh63YR+SA/5jPYDOCFRtVgKqB/Gk5L3KJ6y+0kLvksFFOHy2ViOJ6vC
# DATA zR3fDzMpozFEG5Men0XORHPmFG4WyvlJBFM5NHI7sImuXunmGZ2CtVqQM4acMTRvDC30qE70xonenGZGXQ8xnAdSX5lo0U0M/uKT
# DATA pG0UcR4a7QZqhvH+SJG/lIaawkdOaFjoQNyih5tFSSINgV+Fe1TjcXhDPst3iA4N3JADW7tliWbKxuCvx1CdgX8sU7KxeTDsuxDV
# DATA Dof72gz3RUmBPolK+pRbzWrYF7sdRRaaP66+l7fncs/ymD89D/AuKy+25K48WsNP0rkqxJX7aBVUumJbCXDl8WEiYk3JDIIxIeRY
# DATA BLIyREvREomo4SF7oUSWScxDGtcO4EX+BeRZJsO8epGoFJHtl2TjXQhBGKodoWjU99hQ1mdOpdGo2cFyYedFAWiz8CY2SZZAk2Na
# DATA ygFjAxaUOWPoAUsQ+nz8qzOX3MONS+6hHDAXK10X3buwRdARhswGoOLYV+rfKZO+ojGr4yiWUB4dhuJjSR9R+6YikEnqPc1nhMdQ
# DATA 7Yvi3nQQTRVYYKLiko6T6fmLLJeyqyuzrDfZssx+so5WpvolKbOfQIAI+dhOKEI2IIqlifQ6ihY02xdGFuUudeK4mPTIGjE8rV50
# DATA KJpTenCbiiQ87pTFHS7pQ6a/MXPFNDou/fYsPTp/aeXT9BwU1/sbF9f7IcDtvJhBfX3Go0r7oqVvGgP1evvwhz+JjsTab4dQ0PL6
# DATA yVAaFiYHIw6NNepGHhXUBLQwoHLAq2IHfC9+Kvg4hiZkhTkv/Hb+Qsun7MoKLRuFtyyzx6vLTI/nqlcU5UBcy8pL/BHYh49hgJpQ
# DATA KqzAgThiWB65o8YJ9sZ597h8e4zvok4IImQY98TyxLEpbzzjw3MsnjAC2uUC+r0s7te/RCqblsj7kVKuw/AxVT8pwqWcD4r0ACPN
# DATA SawNEepLPD7ehRZwJIKEAgZUrYb7N55ZIwCY3TyUxak2UlC6on93AW1mMSFnKqarJcydC2PyMvjZrCCco8052uYdbXaVcj4252M7
# DATA 42LjSp/cJQlOy5RcZnoYAVG5YWMaF9szhBpcEnku58nSe09g7/Mmayw/NXnfDM+E1e+ngM6yUEx3ZV3KqHGnoc7qG3LYDrW3zIC7
# DATA eF6gdu3tdIanAu4kgAxwp75bgLul2DhfLmtwXHljyJ3s5oG7EB+EMSYUZKgUc17NORDVA5n3UIew4LNrlBn7hW3t3iEWMnl/UaO8
# DATA 2svn+/zI4+gpeqKu9RT9suaxGj/2Nt19ZD9TK69xE65E1GnTFLtpyVKbPr+QOtt1d9inULxPyPIcRUclW/JZ6TpLJwCH0GHi+dzS
# DATA womCxekNa2OaJinTHavO1FlQnDC94oGbgjbueHFocN8iHnvl7tfq2vxite3MY8AlFVi1UuZ6Z7Vw6qNmGn6p9uR28jUVetNKhp1C
# DATA 0SrsBbLwn0rXN6I4DmSqyKrZ49kEoHdZ2E5S1k+1BLI3gMi9IMZzhpCjXiTqTMLe1ELIvaevFU/+9vj7k1+d/BoQuePfL6Lj/nkp
# DATA /o2+fE1PfXnyxcmvcNmjf76mi7/jv78COI6ufHv81cnfGSTcN8dfK4V0KHyNoZ1KQ7bDxF17U58t89Azdcb76/Ag9N7oxnIWS0Tv
# DATA 1b4Snv32JnE06lIHwt8Ok8mga6x/eL5nY/GdwpUgrrPBEdN1E7i0hSLKToNsgUL1PHgqekoNrbsWIfc6BDRYa8Ljv4Un4Thy2YzA
# DATA dApXzZFbXjSXB5PrU3SYXJDBqbm+6uunweTuhyIJfhlAOd58RbYj/UtjgriuMJqjwTig3GZFd+FAOcmzkM2cETo3mVeZ6ZQ2bNRk
# DATA aigdFFkuuqLwAh8Nb+h32dren4XUKKYR9W0/jtMnBVg/9PT9Bz/10nGkSBk4/k5pU6owM7aB4FqcbkCbW15HV5s4S9vgdcHOLU+M
# DATA Q8856+GSrAeNpTuz0fBSuBCvzmC4JHthI3NhS2vh6owFqaTLMsMYCtezoV0Gxc7KBoDmsEjcjcbgUJEpYwZqk0M8m1+RLZ1kOJyh
# DATA u8YC3juYQXTYYcGSIinlSyeyR/xJxA4K8f4hw1K12Z5Geioyvt6LJ3yKNk03JtwBpJUq36yGiVGGHJBFOBE/h/q1R3PlmA848I6g
# DATA 95JPaETzOHkdysCkNy15D3W85YCCgoXNO4EX7BY5K6ARZEbTgklmyA/o4kA6uE+ZHHfEe8xpH4m7hvdyRiPm6OCEPFoXQGSqSlCu
# DATA OuadY9455t0lMu82HL3OdLBrnVl+5TONi/ConnWe4QB4DoDnAHgOgOcAeA6A5wB4DoDnAHgOgOcAeA6A5wB4DoDnAHgOgOcAeA6A
# DATA 5wB4DoDnAHgOgOcAeA6A5wB4DoDnAHgOgHdtAHgVv9qtVs4OwKs+VwC8ZSvQG1HwLF5cJcPRyWm0LN8bcwqlQTOXXbWg1QiiObJa
# DATA pUIFUFtDVrNe3Trzq5uVdqVePfurK/Uzv7rabLRr3bO/ulo986vrlVa11jj7q2vlZ1bWtcYzK+ug9szKuu4/s7LOtetW8yozPNeu
# DATA t3v1eTM81663e/V5MzzXrrd79bkbV/mZlXWuXV9tWefa9dWWda5dX21Z2+26EtSvMsPtdr3lq8+b4Xa73vLV581wu11v+epzN67y
# DATA Mytru11fcVnb7fqKy9pu11dc1na7rvq1KzUVWmd+9Xkz3G7XW776vBlut+stX33uxlV+ZmVtt+srLmu7XV9xWdvt+krK2nY9VMpe
# DATA tVHpB/XyQSN4m77mnQ6Ndj2odZY+Vqs1+LFqffGxGhwdjW3MMTUBseDyfj0XpN+sViuLMQnKgVcJgn6lPKwGXrlfKc/lRjuIgnZj
# DATA KZK9eSaaejWjqYs/x6KpN8thFNTzNHW/VfUrQY6mPsdXB029HbU6vYymHlTq9Vrb0NTDVrsXljOaes0POpXypdPU2RlcbPMmfePp
# DATA lMV2jUXPvK1NcVjbz8wD0c1S3LJlN71Ro8EbNLE9k5noi7sd6/Czymv4INhm2zLq1raMlUB3K9T1rHUpLuW0DMyyi64RfCyhH3aT
# DATA w9st+hF/yp4qxc9L9KohXGArlmArC8Gtz8MsQE9tNdX712TZyvw6XrL7QK316hpmlgHUXtDM012YO1GQX94ur4at2yW1xh2+rK6x
# DATA k5v96g6q7qDqDqruoOoOqu6g6g6q7qDqDqruoOoOqu6g6i8ZVD2zGJV2w86use8o1d5D0f7IhD/uCLGKu2y2lQdHjCsXUZHiMOlG
# DATA e4KuoIuyzRaNOrsmIhNF2CB7lSCoB3wVszyRTUv3NBudp8YKca5+Q6PUgHREDC6IKYTZ9poSeDxUsJHsl7q8IJl2ETIXJr6gmnPb
# DATA KKU0VEc75UK9tgvjCAdVdm79/EP13+29v/oL/DvhYD66tV+gcrU47Vy23iKcHqoCe58dhKN4MAhvVwrjwYym/entagGScbeDz3/O
# DATA UeFprInLRxpP/2i2vx+lMi6yAJn38N57tw02vhPFgx284eZ89vyo5DeZJv9W/LpA619n+Z9Mh3cuFAlABHBoko8gND9+HAtU3i9V
# DATA dJDonBVLBKOCCF5AU0+EDvmFqs5AE28Keb4pmcu6BomSECRbFJCeMyHTkKWrr60zpziD494KS/YzM9GARNqcPC09nVXy3TsYWeC4
# DATA mtPIgdiHSgCUXGzJG46xDAR/WcgLdDidOqdTt41O3ZyYi1Osc4p1SzR/VrMsrouSnTeeoJ2yhlY+TkbK7l5e0m1/BmlcCDOt0m5T
# DATA YIsReLNxJ1ZBY37HaqxarIpptPOSdHm01oIcnbmvX7n7AEMTdS064uIN13JTP5NxWymmZeQr2MAJE+qBAQTqBss4RVbRn7JAvQSX
# DATA QsvXkzFfT3XvQCwWWlNKbQ6ILc96knGeULaiOEfQxqekxDCuNYeQj/wlPY5O9BQQNZH1Qk9lHqaRapVSH6f7x8ouYrm9TOlWDY06
# DATA /Y+MIeVpQwqKdcD7iFIxzYeFeqJyKGYdi5L3M4ycC490+jPoFmv9MWWulDyeNOQGWsEDCwBVPLWFHFU4syjIuIRCn/Tc6GMZsxIj
# DATA wgwqpleZswTpuhy5p7p4yRHVq3NjMbkxTcaKbcB1JZmwmhzUz9LZGCM0thxDz5nqWifqWv3/NHwicAVYhWzPYPI1PlKFqgeX8DA8
# DATA yiwqGYAk9vBVe48jdmTquDHYNbRMMQYR20MO1614ui7Z/H687ZOEMq2NwTDkOkfzBp3wd+FB8SzbXqsCMg0qrxcoNFQW7aIoYWFr
# DATA zCXHUnJhl7rw2JBtlKCcToDI0Gn4k55gZIJymnXDgM4wa2XGVGOqnTblVDZQnzNIjtjrOw9ZE2WwF1/gLBt1nIHqDNRtDFRnjr48
# DATA 5uhKM/OaCyvbC/yLCLNBzk6VFkN/T/s8IMFWURZq9gjr9SgU1nWVX36+1ERPAzpYWzkEN8dbZO6+Sh30fEvVx9Fym7ya5blNXuqo
# DATA WTjgb8vay+IxMWn9nQRuKXnj0aijo6PUl+7+ZOGUGXvwyeZZIeRtPctfOF1zEDC9kUZrZb+ubMa+Vp7m/NHGGBtsy8WblVWm5YGZ
# DATA 1zEbW7akYXDSYA97VE8XDOYrb2DmzVHLwTeHr5ivC6/PYtT8Rb1tqRQLxK5TCR8j9eICRWQSkekStsnqVoCPufaO06/SFDQBuF+9
# DATA +2gowG/KTUND5ubGWr6hIiIf5GctLAMO6vs4SsYDaqEf8LoH8iKbf7CamSIuikxyTic8bzhOQ1RcDXoz1uI8UpqjrEpPR1dN/oyx
# DATA j9mDLk/FTJMZBnZCyIyTsSSYpaiuSpX2mog9mJAR2Zmuj9h9Xm/wUlj8Rzp66qLMpNkC90JUJc4j5OThhFWzk8MRTdnop3gIOXRd
# DATA WZfG5r5M9hZj8xKKFDtusrPiz2rFz1c552d2fuZzG/ArpwuX52c2PPF5HofBql1LzNdV8Jf1yi/98MbTsezb4VVwMmWiZJZqX+sp
# DATA POMsGNPvWZcMwLd5GoDZ3xhobIz+D7gbRMTyAGN9Q8ZYNtOEea6wWmXHb8pxv5pBrNbhZZrHH1ffi1Jns4399msYxYsp47V0kzp8
# DATA Y8SEMsx33opfPxUxbQWTzwN90cSzdlqxBFtwpnnVX0H/KKpyAXtCqL1SJqyPtHncwk7rKxlv+rToVjeNLW/kyDqwIXUM1HfMxRG7
# DATA c2zU+LSb54zLdxO7e15KFpNeprGjugGT+g2NSuYOYhLxmoX2TD+/gGqzViAd8CCcjWg+hAWBdJpnVJv0dwGnYbOL1wgsyhB69gnI
# DATA zEBISy9T8u7h8kFM9o69SMaWUPS0o1YzPFmPUEcdeoqaiQ0eoQBsjlJsWONZB8/YxIjitQplKE3CWNGbwJIOx9JTz5Vn5kBRvWO2
# DATA iSSXsZZ7xCB5FrnIWbFLHs3hmJZwmHiFbR7ExEyrbhIJPkrN/Dxwog5RySgzGBnamSq8jxmFTudkv2izJguYPUvjDrw8cWIhs4//
# DATA 28mXx384+UdQrY//dPKb4++Ovzr5rQd2Nv3wr8ffnPx2kZ79T8ffH/+Z7vv74+9Ofkt3H/+BHv43uvdXJ78pePTpe3ry98ffn/wa
# DATA FG0ELSTtX9Hf3xx/wxztL+iRf6FbQNL+o0d3gdf9Gwr2Gwr2Kzx9/DuK1h/5SQrid/T3d8Byn3zh6NrXf0JInVgyjIogywkiS3On
# DATA uK/qUDMFCG/Ay8C8Wv5AjRChtmkLggRj5xSZceNBpHhhinZFvd9EQ+2ZDZYZrWsp2g/xEPVBkUNn5+Z7Wfdw1fBsq0Quj5italVq
# DATA zfT4AlfMdP7udhRm3fXr9IUrYzuisf4iUdkULrOrYz2Sqa0VC5O6l5SVvUGhXTgp+34/gU59CIg5jakjbb9SBrPbSREluTehclvY
# DATA Ay4+X7JYqJM6iAZ3ENc+b5Mi+y61vVRhKr2h3pyyTf1bbcFkrelZsa9PjbzDXrth/ZzDusZbbzeavxye2yscyS9yIN9oHN9qGL+S
# DATA UVxqokl6ttv3mTaVywBUmzTK9tBVyePOW3l8uJwLspOS0rDPUhnhtC9p6GEjZF+WbGX1mabnoZBpJ/2jaX+YFZi1FzLUuaGQxRiK
# DATA NyFSv594JroC3tXMZY7NKPGk1SyH85a8e/wjC3SnQiZmRWdZwlK9KgJKp8mYrK2+ouBOwzYyTA7YifWQpcoAsim/OnEq+hQ6Sztw
# DATA Rji+tONLO770JfKlNxpSNpqvbGj4Xo3tfhbT/QIsdweSdiBpB5J2IGkHknYgaQeSdiBpB5J2IGkHknYgaQeSdiBpB5J2IGkHknYg
# DATA aQeSdiBpB5J2IGkHknYgaQeSdiBpB5J2IOlrA5KuVaphEJwRJN2r9sq94DkCSZsV543o0XZ+wMUaBP16uXJQrZbfpu+/mM/HKGgt
# DATA wVs1Pb9Z6we1+kETeKtm/rGO3210/fnHhn4t8Cr0aLVc9BtepUofvGqzWKt5Vfo//dYoNr1a1QM8yy9Wm3ytgtsDr9ryqj7uxuWy
# DATA 1/JqzWLFt9/KOyHzbKtqNwjr5WVsqyV1I0B8Ggd+ZR7Q1q63/XZnWSi1BRifTUmr5pHBEq4F8Kpn1beaJ5lHYdBoL8SwUqmfP4YV
# DATA v5rFMKhecAxbrQuIYbOexbBRv9gYVhuV88ewyk3ikkq5Ro3k3DGsVSuXV8qB3zx/DINycHmlHLT8C4hho3nBpbwNSE8GIQ3Sk/HM
# DATA Aum1aoFfbeVBevPYPL4SzoP0et1WFGQgvXoYRI2mAel1Gu0uzdENSK9F1nG1eekgPd7+WVxn3Zeqc3y6z62HFll0OZeQ38zPenQm
# DATA sI0Fly3lPTY97hQr3Wh/NxfyHKHvrYjG9TgsSNznnd9Vdn3LkjfD+ebX71XIPFnbdE2tpM139udWraQjGE9vPMpZ7saxgCMG2heO
# DATA jWHFLZeAassc0OyHs8JTXrBFPJ+qTfnSQGFYXokGlleWb4daeEUJsSab1Zrlk4mqG4NdwmQVB53WauheVsIFu0zWzCIWa5tKrlWN
# DATA lLN7feHwVAC1fuU0Kiuo7eajDgLoIIAOAugggA4C6CCADgLoIIAOAugggA4C6CCALxkEEHVBTRT32DothDj0WYCE76TAMmzlO5If
# DATA fDpsT2pL3P2f9vBjEbXlDgci4hF7anhTXyluPy8XKoVaoU59ZNyb7yHVbbu7+nFz9x1+namIO6NCDP7bSHd7e+oJq9fbvTNam0sA
# DATA yOkRK4ufeo+Mkk/37j7Vb5CejK4oO/ep6s7oP9Dr7DnGGEfHdnY/y+XkHT4ErG1FztDduVSN9u5Sgvj4JYxRnrej+fE5OCShJCc/
# DATA FeaPguZeSUHwdtmcy09DP7yhzvuho8hq5R6NuiwhK6eMqT4KA++hHDpGEsbUwTLmziRsyhYvkHt/od6+K5b/8rI5JSXTZH9/kEtJ
# DATA IaZ2jlokSeJAf47vH5kiUEDFZI9rpbb90w50HpHc3cJ+7qe3aBJBFTuhISuijBl1jqTQ+DX0tvJrfrN8u1ot39kv7dO9MBZ/hhvu
# DATA sVG/g1MLBRWgbEPH5V19d/R0nIwg2BYOHobD8eMk/2zZX3z2ZqlcR4QoISMqop19BKa/yN1Q0otHvLKJO9kDtSOfkvHOshAbVExS
# DATA gA8kM1kwEXDHHXy46TOzMel5TS5STrz+5YfNO1wX96yJDEq6UC1jBU4AkHCjJFzXPldzElbG1whGXR0+y+r+HVU1PtdtgKfAU2w3
# DATA 4iK8d3/vMB7RxKrEp8q5Xj6d/vKX6uJh1H4ST+2fpLe4vzvt0zjtvTGZcO2WI+nWOI30cRZJPfjlLzEfvHefIhQehjHN/jj70E8P
# DATA MU4uqcxbtqJkbDUi6R+lodz5nGf7dp5IGUmc8+bF4vF1ET0SBR5IH8op7nbkRTRN022T+h0zlV3S1fH5uHhA07pcp4ciM4/JkLdr
# DATA xZICVaWwJEis8dMjJijrOc7a16TVSzDiUzOHap2WjdOyWaZlkz9o7URtnKjNpqI2KwXIL0vs5g2su/DoCrWJUWTLtmjhm2cnoHYV
# DATA KuNiCtDlx/jg7aA40lvDeDSbRqfpWOtnTedkLhjJZaUaPi8JLXtDlCZ0ZZ2EtT7mS9Hm47pQjD9Cl8X5nbBwBpUOL6D1ZaWJi5MC
# DATA kPvzGWPWk6ycMD+yWcpL1pI3PAUq8535jNAenCwrzK1Z0vlBf07dev27/M3f5eezGQ9WtnpXZfN3VXLv4gerW72ruvm7qrl38YO1
# DATA rd5V2/xdtQWp9bvBVu8KNn9XkHsXP1jf6l31zd9Vz72LH2xs9a7G5u9qLOi/322ad2l9FdOGV6qr29PXF0BMXQ8VgnTRSkTWaEN9
# DATA 3xNBK+HoDE3lpAOTERKzB2CTeZI+hNTSJNflSQh+wasWvICHowYoWtGIhVQ97CDgoAUoPDQkMCtiNFAt95966F8ZZmDJfhlve6Yq
# DATA RcMU5g1aEQyDIMIUq3F7PbANpMyffzEhB211U6f1Uyc3U3oxZ0rbglifuSwob+7K9nldBsLTkt+8YG6nLV66FNa5EifLGoJ88tC0
# DATA VOGiQGZ8DVb2GoijPidigRvKm3vZzkFtXInXUs+X5cQO5Q5NpqGiCZUkY2jdUwqt4YRFruAYJWMIT5NZRfYV80957UXEWscyjeet
# DATA XdBhxDyddzUV8IAqqEy5kSf0VEjxgN5xgJ2IQgXaB5uM5Sfp5czIgS6fFkPfPhdh9rFm5Jx27FVKpj8bSylXLZ2x5IylZcZSrqty
# DATA buaX3s280sh69prquuZTdQ5ZVvoIHoAR3cebkTKN9fEETRMywHONbH9G82N2NU8ipYG9IO9NzcUogFvK4Ima4nMdmnMs56yGRRF1
# DATA cx+Nq7oZ84hEpWv0lTFsJr2eFx4kcZdXP0dJnLJLfKI1taU7yMDjWcK0olvJe0RDtNej0EREPeV1UjlKjMF3IHFJef8iAjkyWuDU
# DATA s8zaKTX62VQMN5aRA/O7q4lwiHHJe0/pbHvDuDNJxn12wCh8XBR22C2P5ykHoFuN7mu5Jz5z94Rsa4yUGrzOlEfRVMyINJN+HiTY
# DATA yDIFzVc24I1Dhhpa3Z4G6JW8e8hMCjoejxV4G0GwS+6Oh4VtXGX0dih32WXu4YwE+uIRckej3yXdnCrvkN7GK+Nrkvd+CLtGuMX7
# DATA iVGdx1U2t6gkYBZLAWvsPJW6VPJpMkwmk+RQ6XtL9edVcl00XPU9ycQR9nUmsw40YBiDLr6r7BBvljZhuBtoOhUVBj5FWV6XnjdZ
# DATA np89Y1jgWQDkDMii4ylIBGtRLFClCJ9gkJryENYnk8E2LKlNYtLApl4qpiHd3sMJdTQFMw5KdQAOUTABeNGTiOHzqHmUjUMpJCZP
# DATA k2W5j6o8AImeIjMbYWDGmlIyTucTKfbUaaSg16We88oV4iM5Krkwm/cII9o82OQ20lq9blE7jjHMrfQqr3Mi5xdKTCmsybzMr8yv
# DATA POdrfXkt/SLNyjS+i30NL5dIo8lYWMIs4EZ0sW/jBZOHXLKmsk7R6VidMFrKxb6Vl06w73t1w8y/8NZscE5f/Is7+8kQl/S2bpJM
# DATA Uptv+c/H35/8LYCUJ//I3MlfMeHyi5PfHv93ECWPvzn+ehFw+c9MsASe8gvv+Fv8wzDLb4+/Oflbj9GXX5z8Pf35UgiXKmB6EWMt
# DATA v6PAvz7+s6ZXMhiTbvsWlMuvT/6BfvujQ1he/3nbI5lpTRIYSWwKY9Eome33p8zIEZlpNbwO4inUNeQUsZmIzUbadiFTCqNeyPBW
# DATA GfDZgkll5gYMCszCkM+gruVXPuIdF9QXxgPvE7IY2YhyJMtsDqd7gavGWC4tmMsDWnK9TK35o66mgjzK34zKam59oGouhreLpFmS
# DATA scpCCmoNU/aaUJMYO5LlBqV14SDLe2pr1YCax1HxMBw8yUhNZFaDtwP8j0oWbN1OiONGNMpOIM+m8DphFyOEgUaNooiMfCzAU708
# DATA 4rmBoiDh/Px4gWR5Ss1bbZYsa07Pimh5SiIcz9KN8ecZ4zXM8qxD+0vhmr2yYf1yRvWNBvVtxvQrGNKlXi7JATOgP8P2cxmEyyVJ
# DATA 9WgeSp+YPReqZVJJLmJZ4HXOENkedzDOIsWc3GVR5o3P6uFJIqBA6ZvaWDfn+IYct1EOtbcJ3DLn6EaUVDKM9ie7u7HVzzukOTbW
# DATA gEX5IBUqoPfTNDOhZOQnyw27vHsUsxiGgKAJ4xGvLRnaJaydWF6gPMMoNF7IumehIZVvtRvRGDmMyWw47Ecci9Bj04Q32PUiR7t0
# DATA tEtHu7xE2uUmQ8xGU5qNbOKrNu/PYt2f27h3yEuHvHTIS4e8dMhLh7x0yEuHvHTIS4e8dMhLh7x0yEuHvHTIS4e8dMhLh7x0yEuH
# DATA vHTIS4e8dMhLh7x0yEuHvHTIS4e8vDbIy0qtFgb1syIvm1Gr3XuOkJdLVp63hV/WKl6tXvco3zy/Wh745cDzG+V3a42m12gOKs2K
# DATA V23OcS3p3vYiDnPot6pehTI68ItN+rvlterFWlD0/WKFwg9+8V7Np7CbwaBeLfrlhtdseH6lUQzollqxSq9vFStBsdqYK5MgarS7
# DATA i3zAKkW78akflItB2as0fa88rVWbXvmg0Xy7Vs2HUe80u43KYhjNmhfUyp8WK+VGsUmRqtSKPuUFxShATIvNxilkTRO5BY6e35TX
# DATA deIJZksdLv46R8LrcNH6UnMnAirMxbcbNGu12hloeVx/NS1PmoJFy2vXg6jqb0DLq3ejHC0vanSDVjuj5QW9OmxrQ8urtmvNSkbL
# DATA azZqvh9dOi2Pq31xvWHA3v053zQVFc5efm4FoG2DHDtNEr2Ic1P5uuj/wx9q4XdOW0NYbuysgr9ZsTydwmdD9uTB7SB7tUXIXhbM
# DATA FpA97YBcmUd2TqsMVRg7Vf9sj1GF7TQ2BswgtmIbgR671QJXeTX7LsvXgp1Va8yJU3LCEO0cfM7B5xx8zsHnHHzOweccfM7B5xx8
# DATA zsHnHHzOwedeIvgcpw2nEYra5qE0vrZuQGMEkeQQyw0t7U89Qx9DbzDYu7szWOA7qRTv6o7sNQrm6Ucyrfm5hw+7Nwf5SsY1f7f0
# DATA SRKPKIAP6T/woe4Y8/LDG/rYeRaX0vQp8vXDGz9eOJGuAriJz5oUdd/sUNChavCTZis5hXB3sHrNwWp3oPolOVC9rV74sz1ozX7J
# DATA zJW2iCMa5LQw95Oki7PFHvsJzTFbJkkgkDU628/6fPbzcEaR/75grfZlB8kvWrV9+bn8pfrtGxyTz/y0Rj88EoE6lLaWnVSVw2jM
# DATA PI4oCmkyjCAEw0drparxCXjlfmMii+gG5s+XZyfHC5BBJlsza+w8Z4SeKTzASa8Hx7Q+0Cy6hwhcqhq/Yv7w+TYi4gvVRA7khpl1
# DATA 8mzEap7FaVbzvDOonEG1RI0uq1BOsMYJ1pzVjlppr12OkA336boZkCUl2hWsgdFPpsn+JBz3LVHxZ6abdgEASxqXf6xkaKzRa0vN
# DATA YjEGEMgFCharsV8P5sNwzJljjfnLlG8vRLX4A5b3lr6RaiMUUtDzXYJw8Zuw1flFIy96SvnopaMLlw9m0eJ3RulsEE5FvfxIJe8Q
# DATA CR1TJ97zqL8bDC5DtnjGmkpTzZ2ZsQb4XGu42PcGojwNie+uJyL0epyj4e9i38X0xwfRJGUpJqxUMd9eZGGYbVQMYzLgZ2NqkNEF
# DATA q1E3sk50zoKm4gzBgxUGiBjcFywRPceazKZlEmTeMUkPaa0gb3hkzA/pbQyOMgNA2orqZjkoU5TH5MCuP6oJHWXqUzKgyYmjdIW0
# DATA VAeARa0rZelSQRWIxaW8RxD4jkYeg1dGHSooLT/VU9QDyvuCUchKVO+sJU2x8HSktZJ4RjSZtdsQyedyYSYxqkkyYHyxjAOicTSZ
# DATA QcjL05lmdLyUezOSF5jF7lDppm6Genxxph+WQeEmIG4CsjAByVuYbgripiD5KcjKicWz1tJUvA5mWvTDMcOGQ8wwbHHsNFK6e1oK
# DATA ck4sklE7Wh1SoY8imcxYOo9TWwASY+XgEPykmeBC5iUepcXOqClT30WlcBAtUXrcVG2TUzu++yYvbWbxbh9lsyPmLrdn8aBrtPhU
# DATA ZNjRuOg2VodHLQC9Rm/Laj8Dq/BJWVjKAtI/ZvBsc4VVBPrMiuGeTRZnZfcKDd1WUvIQcPVes4UAVqn6/KpsjFAvt+4wPav91KsJ
# DATA 97CZ4Yc1eIyx1GzUfWxbJsqRO387TVDVYYa3+NPqOzuDeNjmiOLD6vuoY06wKYvufEM+ZvfekrTdncOUa1tTVuNtUxMjyhpDM1e6
# DATA 2AwszV6dkc4s53DSNdNT3vwgE1WVj/l8mANz8U5q0x3IzgKZ2M749pr3ZGiSMR9vk6lQjqzefRgzq6kbMUyIWmtVvATDJJ0OjhT8
# DATA Ej/BSjRS7LxWI7yueDSVITASOUzskkz7idITDQV6rsVjGSg+MlKz1HJ5Wqzd20oK04NlpqxDdVDrajOwvkUGfkBz4gH77uNJh6aL
# DATA WRZijkodA1BcdkenZjnwlFC38InaokM92X1eJWDbmPdWwmwfJm08Qr1fJHWaiuJJKotmigLGZXER2WW1ki3zq7U2v0yTkwz7CSQ/
# DATA qV3sRyar4E3ge/J5ZBBckpEl7wMaMwseq+TFZIQdKf+TgohRdy6UONmtIu4wzZmnYYMxblH3IrLKdDxbZlRjbUapXkyy6W34ccSc
# DATA j0dWreJXU4U4pFim7IgJJwO1eqp9M3AiYBtcCK1aWeniaTZ+hvdv/yjzF0ZYAsSefCHnAjjGfR63Q0jqMrqCb3qmbTLYok2+CxAd
# DATA +jRqd0VKdFEgV6a22ZepuQm1TmWktfIWhekRFvc0EY4eIZtfpIc5P8UWSYHxsmbkz7KC+ZXNa9i7CRUxjZGD6IjdBFkdG9AvmYWj
# DATA vLvi8KPZLTVB9sRlxhoyhHp4dljpRVS1KCrWFtSBcSInUXWUrBVxQYFGOIk7S/MtPxDL3jp7IDZXJBvuvp/oXXBaeZpNMLU7DU4R
# DATA VZKKEq3zu3QaQ+xFcUBkLLFxNAWa10aJ/V8CEvOO/3D8lcdYL9C//nzyX46/Ov7z8TeLGLH/5/jr42+Lx38CAOzk1wCQ/RtwYSe/
# DATA ouv/evwd/f07+vv7498ff++dfCmhI+hvAB376vhPJ785/vbkS/r3t3gTWGT0ZgrjKwrhKw0m+/PxV44m9hxQoEey8oN9PB2lUp9R
# DATA oMdRMmZ+IwPWeWinticGYjeB8jl7GzHQWC5pJYbLd6GPzoTV+Q3Ug8QiIc/O47VUsbdgLjG7fXTkcGK2D0V1BFdNE8sXyOVixOKR
# DATA tYb7hq6l+pdFlthoikOApo/FVxnposlF8sTCqSAK+mFKwyksWLJ0k17P4cQ2LbULZ4rdDwcdrDpGsgB2lAGqwyHvtOclkAGvk3g9
# DATA TCU85sKx3J9Z5QBJdziMePKLsYTXEeNfREzf8LpxNF2CETu10q22TnJt6dkxxE5NgeOIudH9IkZ3zRPbelB/KRZFrmpAv+DxfOPF
# DATA kK1G8ysazKVG2nmQbbd69k3nMlBidlrFMax2cPQTeg6LD/mEIgUmlrqwsEi0JunvgME+GKdCVeKkTcP0idqrggjEI5wcwzE+lSWb
# DATA ocQAMJKh+gC8LgVr6mZkJ6k2Mqx3tE0A+FSCjXawCbC2FZOBsMQumEF3IZ4usweUNcDgI9gBWL1Kn1BgJh4xnONcm6h+DbBLG3vI
# DATA ZtNJLGWWjDrRZJQ6jpjjiDmO2CVzxDYaaTY8gbGhcXxlRv7ZfI8XYOI7mpijiTmamKOJOZqYo4k5mpijiTmamKOJOZqYo4k5mpij
# DATA iTmamKOJOZqYo4k5mpijiTmamKOJOZqYo4k5mpijiTmamKOJXR+aWCeoLJKuNqWJ9Xq1qPkc0cTsZedtMWJ+UPWqrcanxWq56FP+
# DATA NKpFP6gPijVgtfxPfb9aDDy/VvH8csVrVIoND3fhDr8JDFg+67q9VqvRWyCMAfBVK7e8Cr2j1vBqrWKLLlS8Zh1BBl4AjJfnI+wW
# DATA Xldt5YMN6s1us7cEzFUtW2CuSiswYC6/nK8P7VqjFi0JIKhZAVQtsldzsUrUlpHBKo1tn7fypVpteFXKh0rgNYv0l+8PKzWf8shD
# DATA 5pY5i1cnxC5FurMWBP2g0ZwjnZkHFkhn9TNwyrhlGE4ZNzKLU0b1qNEIN+CUhb1qjlPWq3QbnbrFKWvVe42MU9ZtdmrtWsYpqzTr
# DATA 1Xrj0jll42h6KqUM44u+bwPMl+Uoq7KbrNTk5TEMabuLJDATssac5Wa6teCHXkB/KgE7HXNoLslRCUFFeDOnmkqVcaxVzHR37u2V
# DATA GvsC2Y03Z9uI52kNwkunq5CL35ohPHebdoE5ZJdDdjlkl0N2OWSXQ3Y5ZJdDdjlkl0N2OWSXQ3a9ZMguZXFYHK5ueJTuvRdO+6Xe
# DATA IKGJDcy+D2/gMBal/kcwaW6pa3w+ChflK02zYKhSq2Hr88Mb98Y0wXsKF2U0OKLcuImgb1Ku9GYiF8bHw3qWzpU6a8WrSCBlAaml
# DATA D3OF6nAWNMgQpBy7CfmQNg6omDNYovfnKFvu2PG2x47dceMX9bjxWfBa1+AYMrvvtL9rPWVLBKxMvJceVV7C17ouh5efqzN8lwHc
# DATA yh+3vmDS1lxlOCtiy3KkZofIVU5nWBDIM4qAvFJd4ezqV+++yRN81pXTOnRcfSAUOlJ6c3IQ1lSfw5CeaCeHOO0c7c8GkO/TsnND
# DATA yIkmPajhd2cTrqDhZKil79WZeH63jsA9sq1jMn5526yOgqaEUfb0sEjaZi3OKfxEHm9OEcsES60DThv07Lgt4ERlO8KLu2STzSZt
# DATA Izz5khz1tMJwdpWzq9aItdmVy+m6OF2XbQ2qNbity9F7+ZtRcojuXxQH2uG+aKxBckMNbP7Vy4ldAF2LVyDUDhB9LacNzxN9uvrT
# DATA EfQWIiXDYtxi3s6T/d05EtCI14Ey0I4KwnRT+nsOh0SJpi4ZejLDmOVtyyX02dSzyJYcMY6wlzP7cYWcvfghAPSxBVvG2OJKg/3O
# DATA qfHVz2f9qr6QQbia5WVxtmOM7Tp2lNdEmD0lTGmCuzrTsUFGnRJX9aiJqv6ew4Wtjae/JpZzBCW1voTWqpwuokbOVd2iJKFS3X1V
# DATA 9pqqeKo1RlvLN7skvUt8ICmg8VcxW29JEOejQFnMJqt928JHSp9eIV5CNHujD/gGXE92A+YGzVop0dNYVFx4uEOPo11Qn86oF4JW
# DATA eTrb34/YAw1gBK9MqA4imQBjAagSq0pjFOZARwBUDDSNSxho7BtX7Q4CKmTKz9gfT0UDPRgoBIf7hhELBSoYp6mM5N24x9IpU9Ef
# DATA YmVnT23ljUx8RI4e0kQcjSXqRJkkEcsqw9OIyHjhmOocBrhN2U4viLGbG8GcuevM3ZXm7oJp4yxeZ/GuNmGvicLhfVbfg2ZxD4NM
# DATA PGIZs+V8J82XzaQAJ9EwZkRHYZXq3pvCFFwYbljYbH8Wd4EzzAZGCo3aa3cGACEPb/MmcB6asCBwaO6jcd0wTbXviYf6nzInAOPZ
# DATA JKGhI5zqMZft8CE18BlMKGUHhPuTSOMrF4dMpX9IIXVpqDbJgatqYeBkaUCIy7DnKGJNOC+cokJThO/Y1HZNhoye8vYovCMG1IBy
# DATA fcWMQCTekgPe36QYnJqfO9YML2zkFFDI02jSibHfMQdBlQzngmHRPkuoUHnJSt5b4GxxN8reNIZ29WFz8V0MMAGxEu66d6Mp97Oc
# DATA DJg24XTO34aDayayHh9uAPtkXRrvaTlK09/rRH6AWZtm76i+HyqTBdHc02AiPIL1RyroQVpgOkZqqJ3a6BIz6X0Ehp7yCCaY2mjJ
# DATA I8uEh6Q2LO2oG3dCKUGFz0RWLtR0C3MWPaUxb3C0LpXv85FiY34xvkSn8x7v9FSHRGaTAjzJrDA+1MXP00dFyokBP1Hm6whKfEr8
# DATA 02KkcZLySpUl71EUPWFKCNyyzPNAXvKtqlpoxcocX4b9p8INgdoiHMTaURymPKkN90dJGqcLZA42xE7T+X6cUMfE+Zl1QdxqtiZF
# DATA s09bj0EXwom23NyqMcC9zU7sSyBDv4fqq/fBUHMNUXVF/11PUy6BEn0/5yxHm6XyFrrsJZCi342nPCubULcFIUiBQipmDfecIjB5
# DATA CbDoBwN5JzpITm3WuHia1b0EUPQ96oB0i0cv1TX6ulyk8BZNuhfMTn7R528WF4eemqY2Fue/AoJz/N3xVye/Pv7u5B+Pv/ZOvgCi
# DATA hr5+TZe/OfntIhnnnxl18y8MtcnfffxHpuR49NOvjn93/PXJP6hQ/mdwceja9yd/iyfoVb+lX/5ML/yjd/J3OdKOBdNxaJzngCzM
# DATA YDajXSuMLHh+gfQoyDZU4QL3uNs6BJT7UFlU+xErBj+Bw1lwwlPNSmTIKA+iYAjuD9YTcN6Nwh6/xeFvcnNMbu9XTb+xCuPy0DeS
# DATA tKxb5LrT43nY/K0YOcyNPNWb9I+m/eFF4m54ky1Ne/qo8V2eEQC5x1sxcbvD3pxaYhfOu8EkN2ljjsn1THussVNETYe5fxmEk6Fa
# DATA msomn3EqruiFPdSin862rcwlqLSoF8O0jkwXOLgX8Dfr699q4yNrR88Ke7M+5o544wbtLQZtDbbZbqx+OXzBVzNOX+QwvdEovfkg
# DATA ffljtFQ/k2gzIF9dW7gMUo1JjxCS0/mE6P0X2SYGtif6yVDDYKwykZkuDWgY7MIuJ5Qp6IZIkSrGcieZTYRNkY2vOuFylJ1egrzi
# DATA 4Dfj1qgpfm4MDo1zXY/eZtxO6cbubBDpLZG8hAWvopeOo04cpQUT/4xdrBytg1hcrxF1tmEvmh7lXIEqHYzTZUw0o4A7kqh8ghyg
# DATA xgFqHKDm4gE1pw8cG805NrFfr8b+Pov5fV7r28FoHIzGwWgcjMbBaByMxsFoHIzGwWgcjMbBaByMxsFoHIzGwWgcjMbBaByMxsFo
# DATA HIzGwWgcjMbBaByMxsFoHIzGwWgcjOb6wGiqtajaPSuMxu8FzxWMxiw3b0uiqVaaXrVW7jN+plLz/Fr17WpQyWdHp9csB4v8kxol
# DATA oFpr/MyvVOf5J7WgU2su459wKeWDqbZaXqVW+Y9+q+JVKmX60/Ba/qd+0PSant+oeH7g07uqXqVV/bTi14t+lcoQxJxa0a/TLUX6
# DATA RjfV6CafHqj9x0qLHq14VQqh2vzUhxe55tXonmo9l65a1GzVy4uAGIlQkUz4ou83h36N8gUvqpeB55lLa6fVbYWdZWlV6BkqxZjM
# DATA D8WuqZWDjF1Ta5WtClyTL0dLanO3E9U7vTOwY7giG3YMtwmLHVOrNMKgeio7pt3r9uo5dgzFp9lpW+yYar3FAQk7hjqJVhhZ7Jgg
# DATA aFdrl86OGVArOBUeA6fR59mthvJicVxU6hYde+zcq9C/zR/a5naDzYcsyNORNDZvhjfbyd7iZbEwrqvSkvVTsrA8LFV6dfmTC81T
# DATA Fo0ByvAoanr/HLlGinguxRQmLCMvkD/GNSrJbsK4sv05vrXGo4JoUIb59Ef9qy1Mtl55QFxJq9mgLPNZl59jL82IlQE5qI2D2jio
# DATA jYPaOKiNg9o4qI2D2jiojYPaOKiNg9q8ZFAbbRBqaZ8bu6+tG80YfqN7fT51oR4roA9c2rV6KmVWpdq7G+vea49N4t07aOcf3rif
# DATA qXnhsIol5zKiHFaaLpi+5pk15uSDOzfszg1bJ1/c6WF3evi008MrtSYv5VTx66i5UJrLAjcni5+p/sQF6KVDaw5vPoyiJ3zCUdrs
# DATA GbXmsrHl4tTmomigVLnbskpCGaLVB5Wj+xJk5/R5YwVuG1OpdifQnvNojhQNji5Bc+6dEQ41T6WHTZVSNuzlXiZQfQnic4/Z9aXS
# DATA SCaI6s2pTtDYUYT6dfcSdOceylFi+ADJlFNJNnCBSylX1p57H2etQyNAh5YnIxxMFjIvsRdqNokuWH1OeWCMdHymyZhTBsgOt+qE
# DATA mFOzlGHoAqa5HsSSqM9E4UUCHhKqc4f1uTcqZeqa3cmRzugM1RAODsEtHEYsIY9bsFBFhsZgUPLejXumORSAexgstkWlojpCVCZe
# DATA n36cRFiwGhzJk9y9HIapREcThZRaLddBUXlHY4M3V7SraVKBJfYDFQC1Doqm1Jc+fIMTdSIeOpn0aI+GlFWSATpX9HF/6iZHOPnO
# DATA 2wxoPGEpABqp5yV+5kaqhxGOA6pT3DJplTtk3DldNv45P3nskJPOfs/sd2exv3AW+7ZIyWeoA8SL+WYhej1H8s2Y5c8VHAWi5yOP
# DATA 9/KugUhesXzQtZfTuAw+ZCZydNFwSFsO6qxkSGuTgp42PcSxKlMdZOLHwilKeKoyV5DY1SClqHY3gtj4+kQeBg0AW+g0tPGeN5gN
# DATA 41EyoymisYlGVMkTiNiMo8EA0u4YQ/tKcZ3sr1HJ+0lb5PbJMMGma2gp9ckkVZgD5tnot9vReAsGGt/FidGxeB92EQVBsaPKS7XG
# DATA MrvY5OPzIxFvQzhKoaUepiyhLi1EazwPIWE9Wfd+dkN7uXe/JS0oJfMy5aXokvdekk61/SfiQsz+0bG+gwyS9gX2EpRvqL+GbQBh
# DATA e+pGqKqzbMh8TF50kRirZ3C2mrPV7JHBOVtfXmfraubks5RwfI8XK3V9VgJsfPTaglJCWo/hCAfQbpP2kzlvCuxGYMAkO9G047Dk
# DATA PcjEAHEKR1TaDNqHy5CdBqGlH8g+TfYd9OKOl9J0v2M8K23eSpZpBorm4oYakJxicXxkjV/W+hCTUTiZaJ4QHy7Be+D1WWIkqjOO
# DATA i7RLtc6NSsqflJ9MebL0jxkQ0VzhHAd2JOJw5GnlfkoGAysFSwmQZvGcq4l8flW2BKiXW3eYjtJ+6tWEO8zMfYfVZ4yYg4FeGo3h
# DATA D02UNTd/O9kN3KqSw9X37LPZw8gs/rT6zjbbaayRPRErRd95S1KV5YOMx9pbKCvQtp8PQ8MaV+Fam9HyfIaTrnHC84K/uONVDlo5
# DATA MAeS4p3BpvXLUjpXocmMc+KeScB8jCUvx2yw3YeIYzyBkCnqfWa2wl4rKk3OgkiMFjEz0xqkNIwNk27Efvwp7FkYftqCE5SS7UyE
# DATA A9JIdUYsNKSN7Kn3CxpwS7Z/dUNfqme2ybGlkU+KyRotYQbAK5a7uRHRM5bTdd6W3ap4ssq3ZQk9Wl1CuhpLIT0asw82X0LUjLkj
# DATA EY87sC/QyuyT/SNu0NCTuq6sfosdaNZA8LysgojUagL1UUw5ULrYwaislPOXjZ2C618wDzYtmAfhZMCisuFgqAvmUdJjGOuIRjXW
# DATA TD3EJI9G0P383Kzk3TtIYsyMKe+NW79gu765VMbUv2By1lWzREwPz10edsSvrDyyvnfL8vjr1eWhe3Epj78mg2WhI5t1OrMBq8li
# DATA EVCdJFSNQ09WFUuPeileScB5bBoySt7b1LqOClSEZIYk8UBUjofciyXDocg/k3ExFJYY/RQjB8168fkLKkvR9S+mh5sW08NZuz3f
# DATA n73OItaqN4tGnyRHWQ+mxbhK3gcxTXe7M+ro92Upysgn61WhzMIDU5vyqhPOhI537rKwo339O7E3N+3EXo8nXd4xMIIDiBrHyGo8
# DATA fVG87s+GcbeIhUKWGFflwaNOyoY9pIWmsMw/CDWXOlvnt3l7KGHT21FIZDypbRPQQoZ76NzltJigM5VW3v6TbYy2/WeuSN7ffT/R
# DATA Gw61BreY/GJx89I/Qy1DmrEgO3Qpq4XTy2GiPdcer4yFlvaTKIdC+z+O/+Xky+PfnfwGrDJgzOjzr46/Pv7X4+/o798xHu2PHsPO
# DATA vjn+08lvFsFo/5Uxal8d/4me/b1Hf3GAx98UKMTjP9A3Rp/R/74//tq8xCap0U1/Pv4anxRH7V9BRcP75b3fH//byT86KtpzAOU2
# DATA 2xx4y2syPdTYVUPmhnixkFcLPDPibVYRTDzNAgA0FO4ElpGhDkDgDOhAx6AbKKIr1ePJlPeM4bmeLGEZpwA8HWvJaVCWR1MQO9/h
# DATA 02xfH3cRV01Pmy+Qy0Oo0WgRDpL9DPHFOwz55fMc7lu9OOum34ynFr7j4hhqMKXVuQ3U0ERGcM4Gh087vbQunJ/2nmDAvTYZF9jR
# DATA RfP+Po07ZnpZ0EZWmuAwFDIShiySie5O7WnF/EaRxp9CJSXKOifW+SqQTSXLkZOIPYtMmNXHBIZURILXwGA1XWCrra+Xq42YuVb2
# DATA rABr66PvAGtu/L/g8V9D2M4w7L8Uy3tXM+Rf+Ii/0YC/xXh/+cO9VMR80s0of72az2Vw2/IJ50GSM8RAx0yq20cIqSBnGCczeZXE
# DATA dSpAp3QYYuHLLL150i+1oxQurWiCpUlONA3U2bEFFb1u3DNsN0r2kadIJhsy2ybKXONtNTiyQgYF+yWizhOMTQpNxnVMuFd8aph3
# DATA AgltLk55D1U6FRoXL81G6VRMBeRLZjncURQz0LOmMwphGI5mPXye2EaC8rzCT8A2zeSomIwcss0h2xyy7RKRbRuMLhtNdDYxia/Q
# DATA rj+LWX9eq96B2xy4zYHbHLjNgdscuM2B2xy4zYHbHLjNgdscuM2B2xy4zYHbHLjNgdscuM2B2xy4zYHbHLjNgdscuM2B2xy4zYHb
# DATA HLjt2oDb/KDaqZbPCm4LevWo9xyB2/JrztvS28hW9aq15qf1oFite81q0a9WBvRPpeI1A88v0y9Vz6/Qp3qxUh3UW15Q91plr9L4
# DATA tFqjq1418GqVt32/9WmxWaw2vIpfDOayNGr1Kt32HPTMb9Tq1doy6FlrseQqZa9WDvpBo3JQrb9NX/MvMGHlKWwVSkGlHngNv+g3
# DATA h8Vaw6s1vUa56DfoS82r1b16k75sHDG/uhCzwAckrvFpsUqFWkRe1N+jABDbQZUu5GhxvJMz/7Ko16ivwNypCtyJJ3zC7qlU+kqG
# DATA fvMbDJJjVYN6vgWYYCkAGDaePF1G1nrycLOZr/a9Hn/X/S/LobL4a7VJ9YbC2BIbx81IY+OkRVrYuCho1oIgj42jm2qVeg4bNweS
# DATA E2xcq9vKsHG1Tj0IGhk2rtvptHsZNq7VrbbK0aVj49D+TsfGVbVRICaBfmYFPw7JnPMvBj/0avSnSn/qwQ/tIOZ4ce8MaSoxLWAr
# DATA MOLrvc+KHfTVjrk9TQrK5Tvzzjxx9xSaB4cFXiVbsSKmogF41fizTZcKSjUrL7zqJB+Mp/dT5AwSM1/Crmrt4tNezjzTTmVShf74
# DATA gTb52VcUT8nC6uRAdtqHTf1yZQE/V17NlzO5X7BzYI0pckoC2UpwHDnHkXMcOceRcxw5x5FzHDnHkXMcOceRcxw5x5F7yThyyuLI
# DATA dwDxiMLfg7334Q1pc5Twm/IdijCcDWxifnjjcTiBCi0/4snNaF43+QJVizexmW7H371JudEZlj6k/0b3rFPib/w0fwyPH34vnPZL
# DATA PEPf4XB+5JcChJAd71tyaDxTvoUUl+n2NWouO7biDlG7Q9SbHKK2jza5s9TuLPUaveRne8ZajgYX9FnfJSetH5pzgVJHCnllNXOo
# DATA Vw6sKkEWPksMO/pQ6TDLSd6IVfazw5Pj8AiTaTk8Ca2VkXVycmMN5DdF9bgtjKguCFR4dWg6dHQETvd4E93jTpjOQiWbhk+r70SX
# DATA SlmLWz+Qj6vvpQ62mySc0T+Rj8+DAnKWF1uKIN5fLYKoc1VEEMkomxx1oUMUjg7CNFNAxMlJal5QEO8k7DaZjcc494yNBjiM5k1E
# DATA FjIFnkMOs7MXjJpaVPKoVcc4Ojyno8PjYXdyVPCiMD3ihnJ+3cO5NFyZRKVV/y5OMdTUZKVTDdthMoMZmZVNZ5b2qeZGLJKLM+hy
# DATA hDoUuWo2czIjAlYl7BLBMKCg+uDeoYvIlKmVngMfD5+hfsBf2tbMk3OpU2cJeA4K5oONC+YhVfUi3CpH0AC3lEP5YHOBSmQccevh
# DATA ZqMbCINkUHDUH6HhaN1QnCOEYhUUw6Mx24bIcEtNQwQHsLYl41s86Cczlh49v75rLilXVkpn7tze3bRzey/GzhloeMwmljIyTVBo
# DATA zoddgdNkrJtOL54MIU46G3uqYJIJS7Dxr6JeckiJmiRt6e4mEb6ybths1CejCuoGtozHeYokF/MrKxFrkNyySB6vLhIz3EqZPJ6E
# DATA 8UD0UkIya0yh0PcpjBPYb4nkcJemPTDyUDUNDXMSquagNKsBE9ZKM5mSRCb2JiIsgyNRezt3weSjf/3byqNN28oHMielCWo8pips
# DATA Cga1G5YzTd1lixAMax7GeToKVY9xyuM9pvng0WJjrkJmpaIZrkTCpyxqjdKF5/TcRTEX45dX6/hFkBPRjzvvlvNubeLdsquY8245
# DATA 79bGXqyVTrDL8W6x8JYB4IXefpKIKJ72bV1b/dp1vi8cafBsD9iCU0voptgwovYh62s5b5NanmE00wj773miqhZKdzrDXeX20g1T
# DATA JqUoRQnVPG+6suyKcf1UeHftBD03erFhzAZShbdVD0Pe8qo38kZj3npd8lc7yHgFCbU8UeU6NqpleT+ZutHETD+44JryFaEXdk/3
# DATA tud7neFqP5ZfCtiBQIHF0YTuLgW5+xd8WcrCMo5C2XRDQbyh5QvnelnLTEL5URT4cJFOley+sk2X7JI08VjMszGNh1PZkH5Lgjin
# DATA ASRGCgYjq73ZapaPJ+J+FWIs+oEFlegB6zWOtJe2IDMGtuHYKxLuh7HsusKWeMFI0eyh5BnIXVZPSx4XWoEHPwvIwuKVWZDQq0y1
# DATA dYzXwZoaxyPBWCFMsoiNBCEWFFlBDYfGIOnYPpLmKcJ8IRQo7VXEdLYPfi3vFMjWMNW0daQlKFmvMpOdnLGFeuSZ7QJ6T9yYbRiN
# DATA l0VWv/CGZzbUONPTmZ6bmJ7O1nxxbc2V1uE1VKvmEx3mdMGiGTawzNC3YHZyrEAhn0SyTJhqKzR7iGWXuPO9furW11/ylf+Wczp3
# DATA X6UedL5h6WOBCNcc4WrKCT/rzKJcCAf8bV6Ee/64njTTToLJgrzraNQR89voX939ycJpP97BR4W4IG5uPcVfOC0bCItnx1a0PTYH
# DATA Bz8Mj3j6Aj1nY5jd5yU7mRyNzKIg/In7FNL4SJYXZe4EGuE4POC5S8l7yMtZU21BqXuUfYZaCZexOOPY4Jlf6wqxHk5WmqZ1bFQJ
# DATA 5ivTG0/HA4Saxk+xdV2WIaV6Xznc48qNpwxTRhXqIBrsz6i7sGFl/3zy5cmvGUsGgtg3/PlPQJcxNuz3IIrhl5MvFyll/6v58VfH
# DATA 3x5/AxTZv/GF3598efwnXCp4x384/opRZL/Gd9zArzv5e/oDENnv6HUAmX1DP3/FKLNvKYDv8NvJFxTMt4CVnXzhURhf0YW/x0Wg
# DATA 0Ry77LmwDpE2nnrBH8Jy5br23gaRNJw8wSpfOIoKcHvQrHTCc8dxKNMfDDI0Q8VRaV5Dgl6GNxtxYKxNPosHzEalFh3ybk6aWIZT
# DATA gaRG2KpPndlaapnApCMZKB20zLYVrQ7jqtFlc6VyeeSybiznMFNz54/VFa6oC/QyjHvmTqp0UhMnFwwv43l+nPIGBDQH3hmmo+oI
# DATA ZpuV2oVTzHRn04v5uXAgTqW004+6M9kmMhB2PCQ/GOTMvZjHaq+eHxSH8Qi2djigyo19JHe0p5fRGWKFTSIKWEAK8QhdsJiByjKS
# DATA Njkw+OZNq+ZqEyff1J4Vvmxt5B29zFkAF2YBaG7Z9gP/S+EguspB/6LH/I2G/C1H/Esf8KU+5hJv08uuRfO5DG5ZLsVeJHP0VDxS
# DATA TOH2kl5+3x5nw7RPsdzndRM0uhj7NI1lxIijYTjmhMtr0UfJuQGqnaAuYalFI5NkvyaPuFLvPSPOlm6ILeOcU5XCo+yY4XUy4AMI
# DATA Iu6yQ20YUBGkiKXXxYEfvPzJKDmU0xFdtbkU2KhxxEXdT2YTsL+YQRW34wGyCtYdg1ZoPGLcFIwF0UBgPJc5Q6BATqNkOXzKccwc
# DATA x8xxzC6RY7bhSLPRlGcD+/jqTPyzWPjnNPAdyMyBzBzIzIHMHMjMgcwcyMyBzBzIzIHMHMjMgcwcyMyBzBzIzIHMHMjMgcwcyMyB
# DATA zBzIzIHMHMjMgcwcyMyBzBzIzIHMrg3IrNKsBY3KWUFmvV7YKz9HILPcivO2HLM65Um51q/XmwfVVu3t+jyCrBLVO73FnCz7lJW1
# DATA ftBs8OcqIGPqc40ylj83m55POVytlYd+s1ykf9VnX3+eg3pRznd7lWVQr0pzIQqVgKJQrnzqN8qe7wPB5lX88tSH27h5Gj6sEYSN
# DATA ztI3BfUFHJrfCMAl86qVYqvm+fUaIGh+QBnnV5n8Vmud8rpOtd5eTiuzIGpFTAdCCPRLjfZaS0BmFJcMZEaRMiAzwbFlLaBW7TUq
# DATA G+dvfcmrKuVG9qqq71/iq6pCZJNXVeqNS3xVULFT1Sxf4qvqjKLTqapecAZuBZXjLk1D5aR3tKBytUq92uzmoXLzCLmlULnIjxrd
# DATA IIPKBd161KwaqFyn3ok6FlSuSu9t1i8dKie7C4uyzKCHuSrPIDy9OmVsl6aYf/Yz81C4tyLqzOOwsEh/qy2jv8H/2Tg4LNTF/6lC
# DATA HoabQd5KjXVuTT09ywKdXyCxzXtdPgueTVUyuXBY3GKF6+uv2k3qwLp5p9d2dpjH7losVa0Gw1lZtcaeW4hzflp0idahY8w5xpxj
# DATA zDnGnGPMOcacY8w5xpxjzDnGnGPMOcbcS8aYQ12IpzTDn4TQYqcKdsdg5/bufmbmJON0j+uJ9FJ8fhlXP7JavjT8vbum2ce9nb/g
# DATA R1XD3f1Mcem0chHEUOXMFyOOxtxVi3F553N5dXcma897dkA/EtwdLmUIPObSyZKOfW/R3/2RH9z0A0RHh3ZXAmjPaL6IQjUxY7lZ
# DATA VqAdRVE3Be9OPwNInsgQpEZ7qRcdSgcyllN5IvZFl/gEYy45yGicYtzTZv0EL5asksWnHZ7Q7ZZk8WFnJywcFGIqhPCmMrQPdn+0
# DATA E1PTKL9WL9/2dwtlbPriVo/1p73h3t2d4d09v1Yrv/bhjfepSvIRSw4VGaQMH86n3iChOevwVr28+8NKbZdmYF3Ws9qpFD68Ucbd
# DATA /Jh+ZvhDunHxpjtZzZEsRw3YSTnWqurAebTH8dtB6hk1+O9f/BMyNr2DKzf3lhXmTvxqvhBf84PbZZ2bHOqdz3dLnyTxiJ5lcKFE
# DATA Wn28ueSVvXgUp30liuoHujBxWlYcLgJA/OkIKhOCA8DzDD3cmaswRV0rdu1qQY2H65HJll2K5B0ucCqJop5V0POvrTMZueWh8WTh
# DATA fIZxkIwhdehYK2docQsdsmYr6kpn5l0UuD4PXZo+RT9jxVHCfqTD1A/RgIuwDKZRH0RzShFOKWK9UoR1TNHpRTi9iK31IlbqlF6K
# DATA jsSD2TRrALxrS2t6yshuRCWuo4zRVejYi7EiMu4TsWLmlOtxKdOt1/ebzstcMELv5dZttWCuhOtX6NGrAZcV6ac4Wc48JCPsvaNG
# DATA 3tOU9E0wJkrZlUxJv1ZeJqVftaX0G5WyraXvB6ul9C2DBtHniNPEhGZVXK3ycvq5m618s4NYUMvnmN2tlrX9sVpXv8bxrAWn31nn
# DATA MOtLwlzQ3tcHGCndfBDxrjKKhRmElkO3yi8qZzImFCYNnKZ8uWnHx3wm5MrpvWw846FQJiB3rctzBXIxr32IcZNbvP3W7OrlvFQO
# DATA Pno00E6om8i9Of9ThvfMymUlHUF6MoUJeH6RCO/CvydSN8pY0Za8rZxhNGa6NKGz7P5cJ89mEIQ/crcoAV6qwqw9A8kZ1tNguAGL
# DATA OWgGwSoNmrzojE0FW+R/LeeESQbm5g8YCfUKBfu29BBkQ8BO5Rs8/+IWeQvDzUvcvOSUeUnO/nRTEzc1OX3G8Uwl7jDGo4LrSCBz
# DATA BpnK3ZtmIiLAA9Z8Mm2NSi9MWeQKglOsOWZEqAqinDYMxXFphNC0WMP85GIOvYBtNjb2W3i0tgEmfM0PRHguEsIsXKVo35QYqtCp
# DATA mdIwo4uyJ/10hmju82+z9IjG3BEzvSiB0lkUFIRIpkd6oGUgPXcX6RMd6LifTJP9STjmoXocwZBW8r7xhKXHJIn5YW8aMlb5vWQi
# DATA yrpqrJuHmwoi2bL8JLVijlg4NO7I0LcdKgwytgmqjk1891idOgSKHPpw94SfJliJfmjjReEhB2GApdbg21sX+7jLVt3ayM8bj5IC
# DATA gxQQiHBqCMJQ8Z8a0HOHBeEU/kJrEmfKesKyzWvvqWJpo8sWPoHVa4dSf9ek6R522I8SkFvnkyVmQp4bu6CqaCoymYUP4N5Xb0a+
# DATA ktnWB8FXIRskC/gHAHsReawld1i2DUZNAZVoJEkB8w7e22SWqvxQAceUD/cOkrjLktSs0gaAgmQpDVAJE2OHkFob80k33p2yfErP
# DATA sf4boYkoB7hMynScsaCeE65OejILgw7dcJh0pXGj8PiyKStPH55Lej341HXZaQ1rKcOCN561yUKxnmP9OW6EYRcWkDfhOiyVlcYu
# DATA hhfzKz2Q2GnQIUs7pTa5LomPgAZXcK8pBhEriSCUyQupZ4ih7UXdHaV1TM/3ZoPBkeKtqJiyGyfliirpHuZIhawsKH3CYT9R6ojU
# DATA QWInKBXxpI92KAWGPn4eUSuG6YtnTztamLOlN1aDdqbzC206b8sKe8bq0Pae//WwsMcYCTTsko0qqe/raWHXR036uZBUPY0gke37
# DATA 1yyvi4SK5RWyL5opNq84vhQpptxvrOaNQuVdaGQESY1IxaxJBrY7NBrrTuzu+6xdIlwxmqqwPrFMmuh99DvueTPOLGf0HpDMHsEu
# DATA FxoZ1ZvsXpmZwKaV3ekJLLwYUmRH6qZbyWBV8xR7GXYuqi9PLcJlDsa1mBC4Yg3JeUF/HBYYyxCPJ6jRaWSamSg4h2a6KttsyLAf
# DATA 4i6yc3PeVrK5IVpsa6Gzpc1TSMmpGYuSawN3YZ1twdZ70ay8DGt2GLWV+LVNNftfjr8+/pfiyd8ef8+UsW+Ovzv+PdPF6NPJfz75
# DATA 4vgrmzB28iWuLALO/k9cPv4dPfw1I8q+9ujLV3TxG7r8Hchkx7/z+J4/MOPsH+S+k98qkNlXIKnRC76kf3+rQGYcn68Qp5O/AwON
# DATA eWe/P/6efqD7/+jYZs+LLSuNHA1Pi6/zkpUhb2IdiOZwoi7Ok7eEgpui1SOO1Mp/CpVFZsiL9yg5YC9POMm8ShYJEc1jLcrs7flo
# DATA OJyZbdNmHcVV08yWFMzlEc3Ep5IuvFxdn79ddhCYux9GKY1AHRmwuZAuGG0m7iXR84drRRb+mFrgwGYbFd6Fc83ueZbeeTYzMDWA
# DATA F40hpDMbMIWjfYS/cZpCuedAPZEIip1z/8FP6X7RNC9oToXe72IgJmz/HABe7NHFwQLPbMOaudrGWWx2z4putmFSHOfMWQNntQY0
# DATA 1uxsRsBL4dS6QgPgMsb/jYb/7Ub/Kxz8pX4u5ISFOnsmLegyyGYLiWS6GWVVuhgtMM5kWdmj6omaeltATwXv7cePHzwqqIOlamWY
# DATA S4b3jE7IfuCVHU4GRmg4JTKa0kSVpfY86DzVY+6meDNTFTzKayiD5Q0ApCzuAHOWGQF5wNl4EnXhG8kbBbYxUOBmis7Cg4Ex6ijz
# DATA gK0CcKjEPBTkFMc/pddkdDN2qqRHKR+lVPe0Hd/M8c0c3+xS+WabjTUbTXy2MpCv1uI/i8F/Yfa+w5457JnDnjnsmcOeOeyZw545
# DATA 7JnDnjnsmcOeOeyZw5457JnDnjnsmcOeOeyZw5457JnDnjnsmcOeOeyZw5457JnDnjns2fXBnrVqrXr9rNizaq/Raz9H2LOF9eeN
# DATA 0GecuSrzmBImtK1aJXdYzK9X8rleFZaTZHszl3HdZhREvTl8U7UZBILqmsc31SSLrXjIuyUewr7K4lGdP7RWyaJRm8fWLeOF1S1e
# DATA mN9qGgZVjpD2V7Vu029UF2tOs0ZVp9mXOmclL6y3W51wKT9tXfIqQkq7pORVLJrXxsmjhy4seVVhfF1S8qrq6a2SRw+dK3nVSuVa
# DATA NJJqtXl5jaRa98/RSKrN8rkbiZ28C28kueRt3UiQvPM2Ejt5F95IcsnbupEgeedtJIHfvBaNJKjWLq+RUCzO0UiCRv3cjcRO3oU3
# DATA klzytm4kSN55G4mdvAtvJLnkbd1IkLyzNRIb2FpuerUgOKjV+9VW7aBYqw+Lfqvu1eoH1dMAqqsbwVlomGzpGhomG80WDbParlea
# DATA wVlomOUo7PkWDbNaj5o1Q8NsdzrdbseiYfqB/Hy5NEy1mVdmd5azRy27GT4mT9jJRLedai1eY1+ybSIXKuavi/fMb1VYXDJr8pJZ
# DATA qYmtMrJolgtVLZivDbnOq2f5x/QscPlmw+xumk3uT8Jhbo3utOSqZ5Yszy/eoFfqF/J88e7Mi7hqh6S8yJciElfAQiBYalhEfapq
# DATA l18uaLVa8MBsB+9kj9GSVLHbcMH3vLhdaCX309E6Ha3T0TodrdPROh2t09E6Ha3T0TodrdPROh2t09E6L4DWuYjm3I/bCqCI1TmY
# DATA ngqOqRlUdOWWX641g0b9Tm7Ooh7jw8N4TCMOyTCfjXHlpo8nK7U7io35hjrGDv2A0bQ/ODKcK0YkUkyoXr2J/f07FcYivhW/LkjF
# DATA d3HOXE4pjwez1INgs6dexM+qKK16/p5XCX5o3pYJ7ci8lPLgIGJU5w7F4UdY499dFpLNMrTOmTpBGCcIkxOEWTx07NRhnDrM2dVh
# DATA ViopX6ZqjO6sIQch7QXFxUoO2GjDO28sCZnro2N2FUBDGSoZ9CEDGatw8NVTQIL6yVw3n+aQbXAjLAUJ+hZHkG8q6zsNTnA1TdAM
# DATA 52AJqs8ImwVLxhgUdRK8nb+JXz8NiGgFZ5JiXzOpCU5PS2WLZIi1gR4AXlExCXbeOz2++jkTWXPBiulmmb5hTLUdxO0UQomQHMns
# DATA Fuq6xnF0WnXJAsnAk9klE/XGaTGvr4n1Ssif6QL0lInHQ1XIzz30bxnpz1iIken90DNRHROWBzePrpHXgW3ARRoOeQ7AyzMsCKPm
# DATA mh2aVLFaNENNsDeSpjcF77BPlY+Mw8l+ZIWmcrfXo762PZvAt4HnaHI1iaDQFE+1wI/yV8vMI2VZblZioip1JAYy62Da9azk3U+G
# DATA 7Bajrq+gxHpGXaP/lIkuqclcV54IJ0oXKbNlMsjskOI1m7BvVYkPbUANfNGUYhzzxE0EVkwEnM3/Utj825JOrotSpL1TYj3y5K2Y
# DATA R0xRS+T1aIjEjVi1h9rWMFrLPnl28pLPl7raaerSc3s8LgN8siigedHwk2U6pEsBKLmy01tipCIvA/y9CXtemwhL72BVz7V3vC6m
# DATA tTE0tpT7VuQ/xlXGLDgIkIhofIZTKXNlbm6Cw3yUTbs1XvHtx++9W/DuP3pUUOOwtBceFpSWOyCWMi8SocUxVEJDraTKSo1UCkb2
# DATA M06zeYMG23EDj6cYttcQFR9JZyAb3tbDIu9ZkVCVWKfoHpRAR0oelWPHCaKEdSPQ/KJRB4qgo4jip/RYC1R7qbr29TKbyLPmVVnX
# DATA ojnzHcgpUdeCs2JN62grmCIb3OqAYST+DIGRwuwX7Xs2oCdHShJTxbLkPdCcGsScV8d0RxZ6vTAezCbraJYPJRgsXK3iWb5EFrjd
# DATA Xzsb3NngS21wVUmcJ9554nPW3Urj/frot3Odxkid4ZxDTzyFxgMvvpo4xca9hAfJvPi4dqHP089mY+AES97PsEf8yCBa6I7urAMR
# DATA mSHGYiNtbPztTDRme2djIfdMt0CaJ77efVUbfo9wzJsbNvQrUgXAlhmH6gtevWWsxKn03tMJPoowN17VEWc92RuThMZgatj9pTf8
# DATA VMb0HqjNK275ACYbUila3Cw2jVtv4Z239PtlMJqPhjJUlQFnLB5+U/fuj9XmRK7BBQ/DSo/6/oTKjLGfVNWmXb5TjREFTwbjgpba
# DATA BucOmOK0L+F2VbRWxOO9cER1qmvbgiYy9zIJ/LnfJQq26WbsLyrRSQTxbl480JbX6RH5WTyZzqCozlLiVhxUAbOZx7WVJeW5T5kk
# DATA AxOZn4xZUcXcQJU8mrJK+pgHT8qgwUBX9dSKzy1VULdUpVvBpV+P/X6k7bws78XkC7tDGvT1LCdj+2glcUVqT/vJbNDldinm7AiW
# DATA HzaeY2ol6upSwCWP7UuygAfJ0ZCDIPscPOsQ4vCWDD1Y9J8kbR44lcT8bMQsRBXSOiD4KDlUeuXadA6nfR39DyYsZ0/13mNxE3F2
# DATA 83qL9huz05mscQom1N5m9FLU2fE9+IEZqZmNCyQUIIv6dp4YgVQ/goOdhvNopO/tKtZjtja4LjHviStapScU8Xz41Y17X3nWETG9
# DATA npFxFfrRYKz6M1nwtPoilsGngTLJQRXGUfgEJSw9Juoe1iy70RAvsGdYCqxAoch8kLHwaAX21EzZMTb43Kx/on7Gww0Z4i+Wbf/5
# DATA 5x99/uHoxis/eNH/o6yPBh+jw4hHM0BVx0cX/g6sXdZrtR+odeO5f/1yEFR+UM7++0HZ9xvl+g+88lVkwAxtjl7/g5fzv7/8y798
# DATA OBNCRIc6kLjL4wwqxY2U9yIXGfuRVRDv/rvvUK/By5zUvpNBl5fw6YEShfWKSKWQbbvPh23090/IPtSfk/QVHr3Q6Q/itqcuP6Cv
# DATA +paJeTCdtZV/Rl/BkSwMB/r7jEyXV1754OG9Bw/eeIgN1Ddu3HiFz9i8ojZY9mRfNTubdmgy2Y1u99Ibu7ybESdDboDBd4t6xVug
# DATA +t7qDGKawdy484pste6lJeQD3HyPjkadHTxU8G7QfL15w9qBeoOdQkWEXsxy68burvYvlaKn8XTH373zyvy+z3zU+BzZx+ohegP1
# DATA jocjfnMWUNRBbhW8n6vILH/3R4VXPM/7bCqnSG77vN2hMAyfvj7rYe+jX682a4UnZGU+ivdH4eD2jUfvvPU377z77o1COu3Gye2f
# DATA 36DrNDzcKNwYx2P8o75/9Pmuyh61MTWaTGjo+eUv9UbVlAO0L/BiuWx8XZ0lsod4L3daSz/fxVgwTdSxCpX/Ohr84GtcUEf8EhyM
# DATA wuv/Qg4PleL0UdiL3iG7aB+HFHB7Cfl1HyvZu7hz7pr3qldedvkun7ZZmgZ9RcX1EIbMjorv/Bvp/uzU1nxQ3uevoBK/8gpNoeGm
# DATA /JjpRjvxKB3TKPyxFDpP/ndvo4iRBbyCjkuwAfhDia2JFFOonRvFG7v4YRCNduRBSkjgV3ANT06iEvYT8DbincmNn98r/o9h8Rfl
# DATA Yuvj0q3b/6H40c0b+Rfiv0mIqdzPkLA3UPw7N94ZHeC0j9WT8DM3dvkZNRDvcUvPJWZXJ0Ju4cqyQzV/+jFO6lJMa96PPGzoVf+s
# DATA jwOH60VPO2TrpjKRVDGAvTnpojdAf1Ti3Q876p2oOh9jf/XO7m4uT1OK6TQcdVAV+fGCh9MDJjvV1V2qdp6/Ue6oqa7CmEYTFTt9
# DATA fU/H8+flj+QHfSP2fMtNfCjxxjtdKpYb6vFodBBPktFQ7Q2376PpXC/ep3s/+3xXrrwxOpAjQXZS5ytBWOxRDfjos3rtc7rZxGJX
# DATA Vxora6yXz2WP9cuuajznySSchpYDLvwVk3XpNOKRnQPZKxaLke8v4OgtR/IG2Xl4WoLhC5P5C0/L5blLezfUnhW5lr1vebJ+Okpn
# DATA YwxXNLuwoqkShf/4tOfHlDLpKXjH4A69puD5u/OJWd5aP/7IarYf/YiexKnV02KmM9yuPvScFTPO8hINj9Goqw6gmvY6G+6gkHFL
# DATA iSYb1L3xOT+UPdYhKHv4aZR8Jahv0HzfsKKxrAn/FdaW4Njwhorj9eOk8wSna/APVT56cHLE06eCzJc7XB9xkgEFh05ZYHpk+pdU
# DATA kNiBRX2vouXBlsGclul9apHojtDP4JLSM3/4oFkyFNPFtB9i/5U0V9P77VFkRxFfFEeWMl1KjyPYLuHk6McsLJhMjljYLn66d4Ne
# DATA PAo7MxwoNyM5Om+aqnb1zVkGUql9rKwY7lXNLbveLe+GXdPMI9pnnqA7SdISCGE7OpwCrvzk4w8e/uT9d/+T90v5dv/hG/ce6y9v
# DATA /A/33y145QRIDxMmp45+7nU5tOwV1D0dSuSpuUXhMF8b5ZoaKNEOS59Qwe2oKnOTm2b2kqmdcM5oxVPbs6zEEhXYzs9zt+G/G12u
# DATA Jegu5Sl8Kop7Fx9NrpeyXN/DYS9YlyX8VaMBqR89LSwGXSyqKsGh6/7qNp423/htxpyWl9M0u9idJOO9e7C4loWb6iUask/3Rgm9
# DATA 57CImW8MkEwqoVDJFVFyN7hHMwW5uzRAxJKqCJ7UNq8ORbcafIeZogd8/IwvysDOB/tRAc6C6WwSfSxbKPceT2bq4LX+KNbnXrVc
# DATA kHVTvr6bL0irxahC1UYU/FTjnfztmw1XOsy5HnBlC92sm2RLzIvZJza1e0mxL5RFP18frerHRplkejidhp2+HdePFktt2X+b5rm/
# DATA NtPVyby8gb15fn/Y/cwvBGIZsA0Nu3M03VHflJ18e4u8tSaZEqmF7GU5gOwl5tcetnwM5roHirbJ2MVorCmiyVDKh4axTpQvHk+y
# DATA ac96+sdv/Oz9n7777qklR0/SLGnZk1l5Bbq43oSAw66aAWAk2lHVmCdF6Ln1DLt0b7LPXv0H/IsqOrkNZ/k+DtXvNAcoKqOb0qT3
# DATA XlgVY9UzbMIvfYJugy2mHuR/8GiqIpHrsPncxk42mfn/2Xv75bauK1+w/+ZTHDu+fQAJAD8ly1BgNy0xMduyxCEpO2mKQYHEIYkY
# DATA BBAcQBKbRpcddzq5E1cy6UpNTXVVd9/UnQeQFStWHNt5BekV5klmfe3vfQBQidM9czv3tkWcs8/+XHvttdZe67ewXE36U0n4FykY
# DATA Is0+xDScyQb9g0CsuqJvyYm/ePPNhNTOnFKDCqu1Dda15A4e2q2EUvck6L3UQyvlYQLnU2sAQo0niOyQcX8DtbD0dh/9uA1FHmob
# DATA +gE9P+oMT7N2imsEhNZsojjQBPmtkaTNJq5Ys5lyp3n5/pOaEocYxX6afRNmv/nsf6sgEF5d9ux/aBX8L/vfX+J/33ppcZwPFw86
# DATA vUUQHZLB2eik31tdePnllwm4g/PV4uULX4zhHQPe+OJ1RX+QqaS3yoFrW4lRCWlb3S6whSlWQbymuLqmfqFPk/r7pJWjbVD97CA+
# DATA 2NAyAr64PZFvEPXPk/Go09W/SIfQv/JusRUS5kMbJFtD2x7p2ydHJ0NOhqcfwH5zjJfU+/GwC51nJqqGAM9IDwQeQ/coCSvyY552
# DATA Pj3NQSonBMz3us3rULoG9Sc5OKMl0gtDQjveqAyzH2ZyFYhzwwpoTuum2r07OB622tm7CHygGg77oo8omCY+udChrARqUm4sR8xp
# DATA IwNRxeRTgvHBJVXf8eFvGW5I4aESlvGGlFB0EE3JoSotq/pYyRiQ2VQsAOjw02BNhtsYYWDMSOlSVLXSdPlVrZM387NT9JcpWXIl
# DATA DTN99q/PniTPPn/26Nkfnz19/tHznz97DH8/efZl8vwf4Y/fP/tD8vynz548/xCefZ48/+jZ02dfQpGvn/0BiuOLj5598fzj57+A
# DATA V/T1H/BnPUE9AiV77oEcj9IdjnusnaJQX+IfuciApM82+7bkR1enDWUvOSqyiWQgevA8t8eng1y9y3p4z9ls5YedDssn6HKGZ21j
# DATA RSlrbJNpV0g5JnQnUXhP30f2MdBabs2ouSBaQO8bzogi8oOnYmIjoFpit9wFx6v5B6hBNkh7LFI9sabDE6CAkiih2M1ev1RmsigX
# DATA 66k4i9HXR90xItEEzaCbst+KKdXH6wVKRKZAq3idbZsPlKEJfQmEC9DQ3JFolb951LY0emc+Ra3fvmmr9Tc3tzdu7N7Z/r7b5UDN
# DATA dsZht+Z+F5XB5VtKEx/5NviGB4s7r0YEnNOklIO1G/doD9JL2eB8tywGKm0WR+uUILKhCWq1wOBdeqNujGf7zq/q/vlS5eryxHpf
# DATA fuNerXxZHuyfr1SurqIeZDdtsYX/+ewL2P6/g03+Y2QQn8GO/xJYwFfJs0+JEzz7I7CEr+Hl11AQucGjCjyDJx/Cs0fJs6dY4mP4
# DATA +6k2YxMrZENhF+FQSmoS4KDSHpFNPD7U7kWTmTWVotJ5tkupeC9Fj9G8vriIvEfmVVeAW32xNegsQlvpfnyel64sBdPwfzz7DFkf
# DATA cLlHyPyAIfLwYKQwJ8QyYfxP8R0yxJ/RZHyJ8wU/n3317CtgiU+0rRvUVLIDO9bSSurYs5eTbzfEBk3Fy/h7Zdb6YG+e4uo8xYax
# DATA /cfYzUfzdt+weD4Lnv/y+Y+RrevFExuBZcEm6wtbsKmjtn1vRBg99G+gnMM4+YUQgXPjo9fQ2z1OlXvX6vt2dWq2zliBt221saV8
# DATA 4YX8vaXaK6wff0vu/WBx/3K5BJtx0ey9WvMfqvD0UnnxjVSMvYF5nCtEN74egjodkzEZZvc8raFiX6ulE/YANq/ok72VfUVJMGvl
# DATA GUP3x1t3tjYTD0V+VA3tJPQdbubnv3r2ZcVwALXbaec/gsKPsCIoBpzh2WPkAcIfoHI11394/glQ2NdInki58PuX1qwykGFsJ/NY
# DATA l/dxJ6tx21OIX3Z6QqjTJ2HGXqAJ+QNsLVjyhAb1uQg70OPnn4CUY/dYDFFy0YDIhja347cxNsfDuhinu9DW18s6fbgyFOS6bAKc
# DATA wYmpNP6i+ywogpuRCFNWAL/SDBZpGcgSn9P1BxSjfxuNkEMfqZdSOA8Ppd/wMJ5/HFm1r55/DHNCZIzH0mdEW5/wvo2fX3Q6XXfe
# DATA ARnDhD3hicSqA5J9/knCJfChpgRZbup2bLVBSy2N+u9nPXd9iy+wgV3cq03/DVzBrtIX6bnnHyNnh5Gtb21WzWacgyBkRKV0fWur
# DATA uXVne7exurS8dK+3vfHO7fX31t/daG6t39641by7fashaWxIOn7Qup/VVxH3oZc6uzA1X0Jnmrt33t64TZcVNAgWxTdv725s316/
# DATA 1fzb93abOxs3tjd2qYjovzUq2jzJHpZWUXp367/X292+u7Pb3Nq+873vN5bv9d5Z3/67N9dvN29tfHf9xvebtzZvv93cuL3+5q2N
# DATA mw3CmqWLGl4t1Fx9KSy2QmSrFwsy6jcCbasENDq80WQoUgX8unrlyuqVYIn+nXmnYTZMms9/zhQGFAx14Uv+3l0U04DqPTsEkzlv
# DATA nlGIRLiniQmFxZUp0iBQFB6I0GUUEr4AwvkK+v0Eec6Xz38pwqC8eaRsLRHBT/prXfGVzA193RU1zifhZbkuPM1FgFZjb9+Rz/Hq
# DATA O37tTVfYhxqebtpFtuneHny1T2B29F0hy1durU25bCtZd2uDLBvmoOPcz4bDDuj0aWpsIYwiSaYPdXPbR8/iziEHFhB+hfaZVTw0
# DATA OcjQgZitICSkoDm44c8aOr2GM3eb23kHb9G0QMoV4IkM36SuxiP9Juua/vFSWDY4uT4nJgvnElAO8JwnTPK/evZr4qz4CHktsuLP
# DATA 0BQBWwEEEKy0qko//4XDqp3jmBaB+0BPZf7ycB5kxDvZCK/Q88hk5ExLQomymVSF4bmckND4Fck1v8fOofTgHSpfyYDwH/gtfgAo
# DATA ZuI+gg0P8gUccPgRVIenFU7YE7Mk8XkXt47ivs0z83IUfAF9+QWfG9KJYFh8AvsLIKK46kQZKWc5UNR6aPHqIOquLgh8LFDiNVE3
# DATA tEWxFOcbe+nN9d31N9d3NvA0SvfLNfWtfSlTejs7I5tdJQmsj157+nZVVly9ih60sFZIpn+glUPWTczwCQsgKKPhQyNL84KCZAms
# DATA 8/PE6biRraQf6k+tLmvFg7RIi0EiL8H1J57ibFN8ov2uaEW8XUCPpQp+goE4mb0bttmdBMp1cpoQtM55Xg1852QupdVlM960ZcVt
# DATA 3YbhWdsXx8IGJZCm6WYfR1Wyys+/Z8u1DiN5BhesNL2FO6ZwSHR52O0Q/A/MPv2ploYDsPAJdVj1nnu2zh+pg6nsmTHpMzZjTmKN
# DATA 4eUmmuJK/rSRT1darnVZxUb9T/XHPbTkHoL7zQ4XVv8oTYCqyhoOPKfBpJtb61wBKqLf7fYPWt3NrftX1UOv1zA4TcPwuZoxke71
# DATA Y9WlcOKFwhGqXAJ6xciISQnKZZoORV62YZkUGCxSG/dA6C5dUhXx3QD6eOGRJvuHDMZU3OZdUhMZEoqNQWYXxw8rYpIfsWEM9IQv
# DATA yGj+NHo80As+Ba4rOeoxsdhPSL2zOUTC9oknllXNOhCcba9mJHZIyAy8+AmNHYSp+BXKr0WnQwF3s84B1S2b00q3X5jRup2FclxA
# DATA T9sT1AWtg6uWPPs1n7yPqes/oxe/l7F+Lqv6e1oJ0l9uoIahx3V7Y/e9O9tve/JSbIpVuo6+jFd+5+RcWZLiZfSdZcHxkEXopn3i
# DATA eYK9CMU5HVdBS0ZmCS9MMCKrHHzBAnrhR+QfW18IvIbOJw731lbBiKgderVSaWZ9IR+Qtf/nhPRwVk+f6Itc2/XTMdloLYokqQ9J
# DATA 532avL3x/ca767fubig7CTzwPHVIE9D5r22lgO2VGENP+XVRMYg6G0ENU4YR7flXdMn2GQlbX7NV4iNS1C3lSmyzbM1Bxev36RxK
# DATA Cbm6qtEwu3Pcxlx9xfR06gR7air8+b+L2kfWUp5aa73oqTcA+PonWvFWHvXQM/viVMVUmAvVhal+0Y73tijfrmu7pcmikIvT+Dmx
# DATA uJ8qG1HAx5gf45i+5qHDoH4Z0WrNtsWbsmZ+0lq5ctUeTbtzjNGMDeUhUJMiZeNla90L001YOjyI3wPiJjs8Gffex01GYnS3dXrQ
# DATA btXVjR7lYrDiDsqV5CD17encoxrHKJeoPmdc8v4ke8h/6bsajkRt4kDgSDWeu6K89/uj0KtXbs26nKyEWd6A5Vay2aJTM44E74Pp
# DATA jB7glTV+AD/xBBuYm8Sdt9Zh5nbuvrNjuC5aGQfOLfccESJsQeOay6Yz1M25DCBENOaSnG5PiNAf8x5lgoKNoA9rvorF4S7a48Bo
# DATA CPYhdsinfDlNkvQy9/AyOfx7vVRrcp/QCJq8NGbeK3yK9PCyO+XouNnLRA7iSpDS+sWw/4BEwaDvthdDmc0m5AhtS92FVyWwDq3q
# DATA Efm+lpOk5K1OGd33+g+KL0rUNQCJ8djtqERTuHKKSX1tyTB0XIjZ+PlP8AT5GLjWlxa7paSMDZrBxdg9BN0Cx0hRvRCyhqcBs0AC
# DATA V/cc0bH8i99LkdC4l2jon0aFReYVa3Q0jSRgq7EpriCgV3DeG2/xGsdh19DtQryER5n/ULl65/qJyDZOQS2taJIlsxNTrS11cD+o
# DATA i6kygJHLh7pk7TqVkPMBmrT8HX23934Po/U17Kt8kXrBRTLubzd8ErPIi0ztajHcFcBHagX4LPeNJjRp6qTj/RXOYzk+PTQyidHH
# DATA T0g3tIZSPPzbBHeCr6QDPA+pu9zqfEhVcvgq5o4YljrMMDvEvRGtgeJpqKI9tbyEMJful8vxKq3hehRSNvpa9Es6CpShAHuwZ4eM
# DATA yLQhnR11oGdDcuGVqvc5+hNbJbav3DVM8Jx0ScYg3XJWQn9TRJVTvrVYYq9zxCKBNRHzfOnPBto49iSLSMoXcZSWhpQQbmSPk47w
# DATA 6Lk8jSFrp/sOd1UfMB0hcZApaLvP+QN9GcIdNsXxEglUh/KBR7vzbaj/Ww5UYcn/CJzrtyAUg6r8/J8MF2NTJTBz0pVBOgN1FEXT
# DATA gI8TD9QckkVnV8UaOKegewUi3J4OSjeIzGbprYO838V8atYEyZe63kV8sDDXIQESeb97nzIF5c1h1m2NOvez5qhvx0mhIOCUpSvV
# DATA MNTKEemrWlqZIs//XARi4wDIQvxjvGGlmSVDBt7ekzL+7Ld47rDW8ojm+7F1jagGqzYNMavwOJzdYTq6fgl1g7ZOOv5HyE6LO+yK
# DATA 6e5cLQgF9LLxaNhCIAmmBGWRALlWY8kgihDOv7mbQTTB4x6G+HIepW7rLBvmCWZyTVpHI8Qx7/cogSz5iV4XsBYOQme0Fd2QvqmJ
# DATA OdgY/qZOTPVd7ax12rWPUvOCn3NYSLXwu8L38Ho/JGKDrLOYaLu6vxEKlzjiexq1r0pr7r60FsKogRZlkS2RVmhG7YGHoKw+hYJA
# DATA R73wbeBP19z4bRqX0Udxw52nCj0prSfnE2MJUXcOd3amXTm4vSDvVH9m5XWhZPuIJNqntDtRqtVu7srmR9IGbpOfiKPIl2hmeKwv
# DATA eeSC4nEBv+WbNlbfPyObG5stiRc/cQwRrieMWazYvaiAFqmdF+iRIpXFVRTr8ORy007OBUdzkPMtdoRTJ5NvJYJqy7hMAjTU6VXJ
# DATA 2VVPr2B7gT5/n0GU+t22Rm0iclrwz9RZTthRJQWFejI7/CMalJ//WHWgGuiWHH2v5AnVqrhQm/0rM0qF1ORFxM29VM853qcZzimj
# DATA 4tacUihromxoGnO9IgzqgJZHyD9idXX+2XCOneK5UKYGi5cqmcjrgWlae9EXsh+WnPCxLTYZI6FjXAslrfoc0YmKjLW4Tf4mBGPh
# DATA iHnFxtIZjhqFU6a9lBUStd5bbsv+IFT5qDRjv4yrvaoEaSrcEr/x5+siSnA4yDk0X3ctdc/JukH5l+BsIBzvrKSCNKxAzq7BGpAr
# DATA JG0+VmuHpn9Uh+zbpnM6wY5EmKskTQRTUOadCU0KFiuwSf0aRvwpXX3wpdEj5aaahOLT49AapRKCusSrN/ccSgBFffItrSIXDOAv
# DATA 1ATs3WG+jZKO+zpOPKYMzZTa2mGXo8aULTN8Sw1WHeZgSRXrQ59kDLTNMNrjU9smZM8ksVara+5lvCo4i3XO32Px+UGAwxbM3AmI
# DATA mqYeu5PDzmmLfKiLBSyre1Lc0xBVJXKTOJ1+X2DWEduw1UvGYpxRxy0xXddLQDF0u8+cu8dfbjc+ijcjP7MHVxwxhWTnRi7JP0b3
# DATA esmRkeO253tW9JC1QzQAwCr537kNsW3atK+s4Lfv3Nxo7uyu727oeJjNjR3ascJECR4IT1jpjBkXGdmLmOuM5eG8TW4q4NRYiQPO
# DATA p65DiR6c+2l9R+VfX1pxYhIuc9rJEazajQpjU18ev2CU77VC4vENiVXCifTuY6RXChRGR+PZ9yDh1LFZPzr4Bs3AXydL/VdffdVo
# DATA xHqW7QDx7YxRJAQ5OLvf6Y/zZPOd9e9uVJJxzokR0B/wQWali+6NxPYHm2WAaJhWjYx0l/xo3B+1kh8CSeDBTgv5gOLChxlM7Tij
# DATA 6PMOoRZh9q62aLEUljEemHBzCUZkFlDxdh65E+67e1TpZ25J2zroTiZp0vNrgOogpa9gMaVnRQtE5SqBzqZ9aLutXpOBJdGu3BRp
# DATA vsRDq/AsY8z/4UmH0sBbrpyCOSIMod1AklaGA/lhmSibXCW9sM0KrD2YXBPKg0qHvMI2RCqwWM2DDuK00Zo+aA3bxp6Ad7/FJmE2
# DATA q1OwiQxnWrlA8PhncsGwDT5/4NtRjhR7pC55E5LSnoDy+TF7xnhWIvITMebxXxT4FHo3vjLZCgnLgZCLIcUBH+Zkz8iE8w8QFuuD
# DATA e69EoOFs73nHuYRNi9ivp88+51tsNEKBRE0XSR9HpkIUFlS8KYIkNrT7HJhM+d71UsnDwtHLe3f8MS/1y6U36vdq/Gf5fLnCwX78
# DATA 9TyDVu6f7Iz0EV1fxIfK10zh+BRtNc1AXXILxhp8If6G7hERTor/3QvOjl9Ned4LRb7msWfKdfqNSN+CXUJOa3yBLx4zCfBckHZL
# DATA 6NEAevygRKBgjlt6DY4kjIPaW9pPLiVr5b36miemYcXBrOCe4DdTx/cb8YpANfsRkbAst8Qb6ZGh3egztibJwNH3Y9oN5HW22yOn
# DATA +J3mGEBSP+HN5HghfyaG/acckM4WX0VZBgs6d7eP/UYKwxHY9D5wyTDyjcqy4xeV5+v2F5WgBXOb5NOpVcjyWaHcA3YPhZM5dQo2
# DATA EbxzXTt7Z34r4iw5ZQeYoGD3zh3h94w/hHbVdLrhtU8XfzA1TiGtufqf+hvXnzkzKRcYpN3XYCn8qnx0TF5QazHmb0u+1W5HOA3q
# DATA mZ4Bq1A4JMsPOaDSWEsX8EtxvBs4VvufyIb4EcdmevwpuMB5ouMJfc7FuRWwv5Sgw9l++GSHxSuEKnY3j/OS775FEmOnNZCJuKAW
# DATA 0Mi721hSOz01W/5usd/pSuG57mXBLAfz+W8wPzwF2vv1DxRY+GkQyfE1saSP6b8/fvZYZJyLzuVgQF4Ve5zsRHzTGw3Tc3LcC+68
# DATA hSKcSHakP67QkJ/81oRtUVwhtck3wdz8DxjSpxRc+ej5L57/d2Hean5USEPU6vZHjmuBCkRqQNfpHxPFfgw1PQnFqC90zIsAvDQK
# DATA osbExX5rSwIGLXBZERRWV5T9masis/Pa0mtX1awcnjDdUDvsX8f3bvcIWe0eea0QnOp+OCv/7Iy4gCii1uyndPKRMyI9sMZQZLcX
# DATA F4spxnlt+y5UosQ70omri7pu7EdhCdgYSZb7FZvziUvaDJvlv1pRur6IreblK6GzDwM7ZsC6lClT27ZUZgAZOz93hk8dqwTaUZ5t
# DATA oJPvFqFJlsv69p/kMxTF0Gm6hqBH72dneWnvktQjTezbn9SyhyM0Bc93v6x8+Wzzu3d7oRVprL0euJvNfbk+x8ERmo7jgXa6p8ru
# DATA fc5XI+SGyrd/6BHGxvx6xNct6Lz2UFYsH1O900Q4989pDfhAauZGpWrisBtfyUYK5b/KsbNFuxq5/rVmX3Bp/lShlDIGtTuryl+Z
# DATA 5XQqzkbLKR74PGLjdj8X+PNFbn5oQTXYbuEdL2G1RBd5iguM7iytkn3razu4GM8YHqyzksaaY3tqxSnf3X3caPmb3QlmB4AMhUEt
# DATA xge8aL4cj7Nval8A/xBXTMSeq7WzbIB/iKHK8hQ0AhWe7GlFcXmJFkfr8EuN4GGRK06Bf8AvlZP8V3Sthoc7IVMkGCsFc/ZbdMah
# DATA cFETIv78Y3W02xgJljAYcYKJS21q8zfUrOyZDb5PYzegFfGtJcWDoBg3AMUWVb7U1xJFp70jbhfRSnZ0lJGBEDpfUpbDWexqnhHp
# DATA iqeNqdjegz9+r8ZDcp72YS1cfaNbPCoaLoFW49rq7vEA+bkTZx2GIHGhIAbJqRfHWopE77sMXYp7iADOdHIR7l2nb25tarIWeKmZ
# DATA cShtahNwFVMRpvFg00aDVJRC5n0BtYNMJF9yRAoSm4l2kkg1CbmJgXpYMMLhvlMMy6WvqC/VMAP676AAisTrrahkz1ARpbIYf0OL
# DATA sbe0XxtqtCJ6Ul3W+EV1VcZeDqstQkOCX6PjIQOJq79/JHDo7Q49hjXFZACICQ4yykNylGu12/QEBLLsqPN+Gr2dfPbvhTsXN/vP
# DATA gPpRMP0pxWrB+nzBUaDKQpXwDnqKG4W2CAWgYTkC0/qQPCh/YetMH1sLI+uwJxOIkVz0l1+gNugPSunBuNPFRBp0iWDd+eyedHJh
# DATA IYgTglcIfYKrQxcnSg6gXTzw9XDQ7/IVN56YSlaw6htiPtSsh/TBwMRyB4V5BXrQI4Tg7GLwDlTYo8QHOn4M4YrhQKyFI7Qh/nGc
# DATA 55cuxQIefenLJKDAM9RSl+qivGlQwhTt++krr6jYZE2i9ikT47r2+aGtHdgp61rK7mJYMWny+7E+SyoQKMswV3Y94mTKn7lxs2QY
# DATA 55PCMoezWKB6F/tuwQ2ot+TksNNhqLziXIVHb5QxFE/UlLUMzwin8H+yE0KvXeGc6yvHIXFHVXLz9s7u+u0bG83d729t4LIiN4Md
# DATA QoyMcXr7DLZ/eJK1x91smE58qyH/r3TQ73dnkJ5wYZaEnflU/LnRSIqq0DyoXNABa+ZhPsQ2ii3BL2sT8i7kthThl53DVuYJ7Qh/
# DATA xmNXCzkmtvYRX+B9Tjh1T0AsfSrhwY731PTDl2FtaVtcTtLr4d1IaHV1gkf5mkw70z4uvkbV/uv6Nth10Qr5Qd3KfEMyZYS7eDTc
# DATA 1Ue2Q8TGfmbJl/iFYy3DB3ObymYLnl/HBM8ncUwaumb+QmL0ZwjXU1j3LPY/g5GzKnbYbbEu5rQ4lTXAjOrvbIZOeWLlRWwPvURA
# DATA OHGxZfocPXY0FgVmaEVRhHfz5mr3t7g2EeCK64rAvxStmC4Hv1JSD978MTDfBSneo/pzdxrrCfGb2OE/cQMpXOWYtFwby1THTyGj
# DATA aygHjvB6r8HW8Epi20Ybe6TMs+mvvK9fGhNiwy5gZZ6KyN2WDzLB2yG6enDxaH+5i8XuQimRDQoLbjGjZ6QTY+8sqMvf8gVfbGnp
# DATA 3tM7Te9nXr9T1O+1SVX/vTaprukfq/Di2mutg33nifp7mf3kdGNxNsOoHlNhPsPAiEfJxc6HJ8T+H7FjxE8RD0W5Ahg89U+CCIm9
# DATA ggVAQdgMyw6dONeeEvVkGaN3tPm/7vuNkizBnpticRIadDO96IBOdILSf8PHbFkjw5QxZXGGKHTwqis7i4r2hSc8KuyW7FosJX9W
# DATA 3LN6x3heRbfCRPlizbTikyVcQelqSBT6GQR1FN6EWEC8pGjGfPFtt01Gf7w22eU/rk7+Thz076nYZuoWKrkeALhOxhPasyPhrCos
# DATA yw+Y9qO+4sFeBU/xW45/DZo3Ma0BrLLpuAeJ5B7pDtjR13iiaHsGOYLFLnLqcB6A7vwpHQ/q+KB9JfZXg0ldrdoBPiGUUOEKm+6j
# DATA r4ydWymPGKTdiQ8CCHOD83Ff0ozEHAbRkdCQJP7yvJ0ImIQiOPW73Idcm9MTrzBS5o/ovIO3bIVHbtyKHV45YidnhQOVrJI8lP2i
# DATA TwJfafeyQc/IYQBQKUZsrxXXmF34MgLAOs8Efc0BNOTUJcLSF7Zle8q1te2kvneJO2a4LsgMl8xghevSvVIYfmn5rQfRRzr7avFF
# DATA gomfCDGAcEdIFTMCcFxsIOXP4N2MsKeDuEjKNT/f/eOkqjP4t5I34DGfw1MWQPzFHmNxwyScIESCqNcB3aedUdGWlOuPpgsyNH0X
# DATA v+iWmCfWgurwoizUhXMkcC0goPrccbNx0uGb6iBaMwzy4E5ZN/30wNz088/5WdOs6/3Hmnsx1FwhdTioOsYtnSbKdUiffYde6D9u
# DATA Z+AJXcdNCUNcHovS0eYq5pWJzZF/SOwTKrUxvcktnCNP+8r2etrqgQTeTtDsYeWNE6d9bgRdFzGZOf6r3Mht1/CY5D6nx+CFkMkV
# DATA 1cgvECAweftFnNgsQZsfXQTD/C+4c8XirgDLROh272LNAaWos+Cu1WKi7Hr+mLxsGUONPY2nsMzps8a7SusnWEHojGcJJjHpPcjB
# DATA bbvc+W5m3pHsONvuO4KvquUC3ukIlEwO9oILgUqcb8GbTSexTsTumHnZHBsRfrb/DV1wRADzge/QXprEOJ9yAFCY8BlWnzUxkKvJ
# DATA 7EkFcpUk2AWZ1YVC712kMf7HgRnrGfhwbENvCNWei58im8GP2mOZm3vDAfhSjYkxLYJICrc8l5klwapSRu7eN+BJSlafP2gziKbT
# DATA IXQ0K5GYTR+AykcIMkOfhRJkgQ58kx0OgkznYJ0BIhFoVK5k4vLRYNCR4U7dnmpZbdfj/SLhKiTE+UJH/1cNGy2mGQ4bFeN2i+ih
# DATA m+FNcf9BD1M29lqD/KQ/Ci+/bczn9H6/Oz5Vx41xpxqdDdDElB50em26LuNO1+18g3jRz+tUT9yhidD2QqHrzG/NpygRvpAtLnE9
# DATA besu+9EOuFSOaLLukahtkeM/Ji7biIbBe2qiH6TOw5uH0ZidXLa4tEYT/VMt5X5HYriC/KtsHVkKk5R/qWOwOeYsoCoISvlSDrNu
# DATA 1sozyVldX5jpeOmBy76erC0FlkatW/eAcIedQ+0QCnu4fz/jPJJA2Gy4ly74bqDTM8+8NjGRa/RTR69Jm+XiXql4M44w07Fl8qET
# DATA XebavvCzy0lpqVJOLiWltaQqih88LwcTTXcpJTu4cmYMpx+2GQwhFU+XihmMdkxRfjKBp9GC66rkYDuPWseESCp11IYWuHM99YRb
# DATA haGMHk2czAo+r4dAylJZ0FVDDbPXcaEQMTUt0e2z1HUZ6ipDFdXS/eBx+Q168Ua9ddq+uvZBa3h6dQ0e0jlx7IEymdlRyKMaJN/Y
# DATA iyoW1mrw0l//8YCBiEumcjcbrnlup/4rpccnh8Nap2/ySC2yV5f+FdKaHBtNAVA33pxanNJNm4ESSkXDJ9iYj4SBxKXF0N0OXdgW
# DATA PJ+Zc+Nxpn3Q6I/qYNh/eOb9rLJSP7Qd1Cz3ttDVzXi4sdPbJKBGgyY2t1cNOlhQNOp8jhhxBxzLs93BlKG6o64bdPHtIrZO8+8I
# DATA xsdQIXhTbCQlMZcru7kiIy1F4Sv6170Ws4tF+hDrWCXa22hJryk8p0CicXrp9G1ibxpbpeYRY4YO/IN1UM7sIpMo26SVo4OefwLm
# DATA PqQBS0omdlp+y/FkAR3kjVLZSTrdtOBow5PWrdfO1NE0+byLv9Ptq6PaoH9oidvqgCCJGLHXaiRAGblIKPd0B3htRNA90fNsDLm6
# DATA J5F39hTGIRvkSBi+L+AYxq//YdXQq8ySn7HK2qJcReAV7qAK417kcuE9lE1hvh+gP3Ylrtt16QswS3UKJib2oS6VasHEcPNBp9fD
# DATA ++goSQlrN9PqMHY54Oc4uQoGKXFeezH8BtWz/XlGq9/MFxdrr7EfCw8FC+Ph8TMFdmy/KYRWLhXH9truIeppWR2BMgxQVxgzPKjY
# DATA 6XVn9omem9AHHrt9xE9CKx61XI84rM9FMIWtliNUdHFKmr5luH9+lNWclHPEvmzMr52MiZZFs42e4N1IRjzJCui72hoPWv6QC9+K
# DATA ++WKtGRLETDWGrsj1JQdJ3fiwONeR+r2tuy7h0bqM2UjIU2JogwVIe5RRzyBmbekPmGeCxXU3VnZZNKAs1wkrLp0fRIKpXPEV8xF
# DATA rrEOOBN7Ibr0+kK979I2ttegPzymRCWGvmqshbmgLtNJXdfdiSjq6mU5dHv3t8iFtgeHfFYMWtkJEFCvIm7ySilH5udMTCkcRiWQ
# DATA QkJhKnXQUTgjjoCgPCGXykcg97ERwhUQS+GgKoFkEwprbnuudwLF7H9BLZIsVRT1yjPk0YX2NJhlUZF/A5wuVYPv86qevy5jCYOk
# DATA hq0OrMhdbvZdbpWwlMX11cWTsX20VTZ7zNr239nRuB53dX1E3/EUwIcVcU6iyyX1linFczdQEMb2BbD2MvLvWDQCk56uirmoiZmk
# DATA pt7GxC5HFv/sVyO4WOZbbQtGpmpXqbpoSoLQeeLgXV8M3rcQU76lwibjVtMoaoF4wDNswTeASpB6DhwXQl/gzgVYHlE/C40X1O2W
# DATA PPeewMthJqw+uucEMazPf4GRbCqZvMGY5TcWCpO58BFiK0JT8BxL6hfCJLWv0im5yzfpp0kojAjTwKDeKlKOk9rxdcE4h/Pq4CzJ
# DATA WsNuh2Qs4cU5n9FZq21V1ye0xwHo8K2RIDh2oPLOaQZfnaJ0nJ+02v0HLt5sLYRZcP1GF/8jvUYXZ/iM6j7/p3QZnYPm9ADEadQs
# DATA guczuhjzGHVhSW1oEnEhdXdDTQUIu3XVI7C7LrxBzE2rHkA3GLXC3kjik9zvgQ7W9TM8xEjDsRaoD93+mPqKe8TLH9afMAMmFG88
# DATA qD1IJXZasXIdqLgUzZQxHkUCcn+n/QStoOqvnVxtv+RnF6MKPb4XRnoRhh656HYFhkhiKMt3cQrAgzoQXafY4CmeISGSkF3UfmwK
# DATA mwpitf4lgSPkeMdDUDHAYgAx1zLAQ3HdkKKoTkw6X1uYOMXwKVOAINwIwCfuAHzZrx6Fh3DEu6gnBHHoqSU8PBFLYTcaXNhULNGb
# DATA 31i0jNdcyey0IqO0BVvBNcVkZdNXP/FzDKNJe0Zdop2nMJpeKH/IlNwhnke5cuKbwtKuE/gX542D8+9zePp7FT/3NctgHpAmPTJI
# DATA uU7SD99juNfOHla0JJjR1WBLI1TPhM2JZcN5Pbl2CXPg0H+mOIYb2Chy+X76/GcqB+ynPFZ44KavJRccvLyJoOSo3Bl1t5eVRKWj
# DATA qCdhygzJUIeTgCVP+UZlqX91aWlSOHAPtQP6pEyihOLtTYkN6l1J2JuiETjglyN+xNGcGhWVnqo41YQd8UJLru0bUJPtNKHIdLZr
# DATA ypG4nkiFk2muFLYk2lTnkgGk43PJygRK+Okg7jacVBkzeZ5y4Ipda5AXpXUTUDdMwbqkqMcc+fC+VMfPyV9MCk60WIE3pZHlNzRL
# DATA Bu0Mpfk8QV6TYHqvM6WVMhp5a4jGRsqZymjuVKlVF85+LdmgBGIoLMBnOYG+kydYty2Q1gME7KBGRKIgj+5RLQ6zHspbs7zb7b0Q
# DATA l0MFQfvPonH52pYvqyrE/3JQIoT6n98/X8tSfzb/pLjXvxViLOm/NugfoDYnbbqT+MreYfFq3X1nMQI0iik9vDfyQIQsscWGKSCL
# DATA BsMYuMNik1a7k5P2W7Kw7S3bpmYogmmvpF0kZhvNXt8XxK8XrJiuyB2CyJOzrxC0yd9zA73QzYPmSdyoGFekTHDE/0uYIZwgTj0v
# DATA dAkVk/knj3wHUtsLg4JT8ccmsX2RvPwLbXWhrjZxL5Xkh5wA/eH7DFrtGgvnvz6pSRVo4TMITlGLoJR0zIG6A9KDdDEt8OW3st4n
# DATA NHMMq/S0MMlXocRUrZpjrgABFR/s62tueSBy6ZzzwodBk89MH9qq4jeMW6ukJmMxGVhT6GcaJ+7rmCz5sQVEzYErZd/QNz1ZuTPF
# DATA BM3rgM0+SSwT4OwpjphSGFcjDsk7Xy5nGW8BXIbaivq1jY4btykpQ1A4WLtqTDlh6roeyOc2tDEqnR/Sfv65FTgjCSA8ayjZJp0e
# DATA cwvNtze+H9kG/zPe8BM2NWNuW24S1Ei7HscycE5QQactgQWwxSCLawdyoFAm+yczD60rtuLBBHhuyoJ567gC1BPtdGeUQXZL5r/3
# DATA 0s02CGFuxY7+XYctw3Xsk9Q/GrYspIC9/cmU7Nd194xHzb6z1R9y2M0A/jAATOT+vnVnmyCiV+B/qevnShXISQhd6OWwz061s1T8
# DATA SBRHVsdFquKCGzDCSJpqT8QoQIktbv5J56eAsl/oFLT8TQQdpdjfxENiD+Ol5oI0LARPF2aUekoHi8PahzEGdRXzhhG1GL0P8ed5
# DATA 6XC+mSzPnri6y/zKcZAv8sdw/TAmxcBsU+HYSjF2yvBeAbnh40BcLk1xAC2/KPCWx4sjIIZh72JfTEM1DNyVXhSpMoqD9g3hVP5H
# DATA +f++KOyoztTiCrhhzm22x36BHgb6mvBXz35dSQRjLWr2dOCdvgHoQPFdpo3uOm0V4e8ZlauvPSsL9leJap8Tr89yAdeu61WnvHls
# DATA fWnpqvC95neFfSIIQJc9Tsf6c8suFJCKEuMZk890pf4Cm3EmoOkFtn/88GeY76mUbvxWpsiqjiFi2B+BIMR+i7DJ6qqKPfjBAcvw
# DATA B1+5WpIZKRjyQj6YFNe9ZwkjxCNRGUdhRT4tFljKMftNiGcd2SxRcMyZkct7dPdds8JjGimyPnSSaaAdwYypoOR+tEEbsSlSO5qz
# DATA 9EKQqsZ38Ee0o0fMZOOd3r/AANX9HS6cGhC7Zcg6V4yXhu6POp3VioskBBXHDFd0fStfXnDuzy9dgkeV5NIlXcMkTKlecbajg6AF
# DATA X5egr4Mu+fmfwBHCIgf+1UR6c0XV3EipqizeDfdxZ5XUE3X7mecPOOE4o+/lNcYuO8kellZXygs6KQLJXTG8Pu8LIPGtOzu7393e
# DATA 2Glure/svHdn+yZZ/rkhL3rCKnx3Z2Obgiis01K/vPmm+8qvxQMXPLLO2friovpRP1fdmPyN4d7tg/qVtdWVxeLav7N95/Zuc+P2
# DATA zebNO++sb2L4fnoyGg1yqBtJzaxIurV+e+OWKabf+FXu3H2zuXX3zVubN0xhR8IaD7t5yVlVs/K4tfau1VHLeuu9zZvQs/U3b21A
# DATA 7za+s373Fi4NiB/jLBzIOxu725s3zFy32qcdcjJRL3DFoiu7slYOantv48237tx5Wwii+dbG+k2qNkoXYqmHjYqRi0LMWoR2tygT
# DATA XCg9D1qjUTbsUQDeD3Dih1mN4Kkz3Pllippr1C69kroCncobKZ9XqBd4G1l7x2Oj0j38ZHxgyktiv2Y9CRiMquyo2zrOG1TllMS2
# DATA VP/lBgGsQg0hu7pMr2zmgJ8IMyAECOQFPMEU8XmQKc88/qG0ZXnlBkBSYiQF/+rnSsLfL6f3hvd6iPv68oX8/QiwVBs8rqN7j6SJ
# DATA EqOoOWElu5QNyY5A7fgH3zGKSOfc6QxaZ3ijDYPDa4ga/o23Wnl2da12cHVNbtnUtCg8KI40cjyoI1nhpG46ad8vu/A58m7vfREY
# DATA xEOrdSMbjrayU9w5P3ww2hofAN9+W6DqoSfWa/wJb/CXj6TL7rDv4rqzF6xz6VAyLyrJ7tmA/wxWxZ7Yz9DkJw6QBF6sci8+oswC
# DATA bBI0yHKPEEoGIWM/Ik/jHz97SsZqttsShNPTeMJTocyjl7Vg0zhnepvc65kONdJzQXQFmn4ZaHhn49Z3dnY31m8139rd3dqhL2FJ
# DATA X1tbW12gqtZvvAP1re++BU/Txfut4WK3c7CoNdnF1uFpVn2QHQz7/VG6cPu7m7e/17y9Dt+8tb5D39CF5JBs6jldfjYPxqD2y+33
# DATA leWV60DdsL+s/UTqG97jgO7WLrkRrgiihotYzQ7hn2GapgtAQ3tJdSeJ9G447i1SbbW8f/h+sn8d7wwZ/gQfAEdsvPJKCc73ZBH1
# DATA iMVeNloc9zoP9SZ9ia+AjpL0v+XIIF5+5RX58OXkgwSOpkFS3fgRzAy1slfbx7evvJJaDVHnT5NqdXYHxda9AP8/e5gdJovizkVi
# DATA GflI1vKThMon1WOEBc1O+6BYHB1dTxdgKvbtWcSVaVJa8ZIPRKOtcsOS5/yMPmrOkiIHB60c/uuRAz4e9lMDiYMIGYyII98Gzcrz
# DATA 0OU6aFVNv/wO0D9K6kWQlcj6gi5P4jzzU3IAQY+PR6inx3ykcT9Ul5Y1B1WQaFL/6ftYPbkwLPVfvXKlklBX3FTqp9mohdB3MGL1
# DATA Hbs6qPHBfoADbVjqo+kXuF3G0MOkGauP0S0CcYtfAkWTFHAsxNNgF9GeE0srK/MOWgwKeLv2yBs/PJgxA4cn0GSJBq8uOR+0OiMm
# DATA ARLFSioKtnOa9cejxsqSdAyPQzuG08moTegaIGe8Q3hHbBuDY6Hd6oKKahmlqRLtgokHrJipVQVsq7Ygor02su4R+hR3qRw1FOOG
# DATA BQ3Girr3nlg6CrwUKgBWx2/SE43ZA6dW5wgVkGxKnkJCFIGS+SL6EhyeQAW1AZxu2rZvagl2EnZ1Kfm2U8bzUPp2I1leXV56dWXu
# DATA rWS7KoXnGFPWTtWgh+k4X8qqgrYZqzfG90VM+FnrSARClXu8iv97cwMOn+TGxvbu5nc2b6zvbtDT2qU36F/QFIJ3aUU1SZLnjrN+
# DATA 2Eww4N+EwwkGI5Y665JQXWM9HCjrB56DcBDUxKkpz7u1rY13mjjs5qgPSsM2/V3CToBiUS7X2p3jLFdTQL0msRi/hPMcfRoE3Kcp
# DATA L+FUI+cBZPLWdJadGmqCOkaicvIB1/fuxvbmd77f/N6VpdeA1cOUAZHfeAv0IedL0FI6p+NTKwM5frt7a0eiiPDP+8vNFQmQabWB
# DATA 5pCIkRnU4NTqj9Dlt4Tni/AH5i4neIPMDALZYFD827oyN8RKZG20JuDHe3UPZXUUc9BBeAyRBNQ0wvh66IvU75VK6fLKq7Ul+H/L
# DATA qZbsDTuDGSitIH7Hw1JtuaK7VfW7jBnFWznIlg8K/GywE2paHwxbgyb3qARf8B0GyE+KaTS0wol1gjA3HhYZP8wZ49Aaf4J8cJBl
# DATA QyKzg06vNQQq6A9PRUDX9IbHjiLc4mbczCAMTPshOhU7EIHolIEhdD9VOZ1stF8glyqzC8r58VFaLmxNDSHP8FTolo7S727sAhPE
# DATA nbi4XFtGhektmKZ6cq5ma4LPbuilrSeHXfSzQs0K/g8TX5K6Ui5Pm8mVpSVkhh0ynHMXgAnfL4EQqy45ynvL+0ija0tL02eLDxMG
# DATA L3I0Q62pis5xZ0cUDlv52EQfTF/7MJpZnjvumO5JRJsBSTTvZtmgVFsxQURuQV5Ql73ZeeRlNT8kiP8/JBb48FeckxgVHAzw272x
# DATA RX5RKLfXfghiLAEkAWOqcJPlsiR9+aMkBEAm+4lK+xJyXLwW+R1n/UJxhcTdKt8FKUlEqRB4F1kytqC8g85f0Ka4WV3C/SViQHN0
# DATA OCDqJ38zkTea3X5/gJ5kHDpYSVCwaeLNEB6/TjzhLLveqJs3W+32MMtz9mVJUdOoz9ZagK8mdJfVRFtl/7DfNZF4ekDxhDWuAUIX
# DATA dvTvyGBZmpZvZ4lFmlSOKGQUVys5j30yUX7bgTOMdQGmYuJ+SqLEl/7p+rVz2+VMqTI4Qz+WiGkv1ZUKjFMIxHeU7tXhWHCeOuJh
# DATA MA+oajhTrENrHbKxNqHbJREWj8xBUi+YGuqLppMuwf6h+iwb5ijl/EP0+FwamFxHlRQPP3lATrF2B1R4KksGF6hZf8PHz5wNsfFb
# DATA WwQV/ZuUOzVkAaAlp1b543GLjN1HoMCq+/hX8A0ePYaBl5Pzc6W4rq0sX08m2mkCiuOu5G/+4VLyg3O7IxNo741SnZ1my2+8EqsI
# DATA zQgspfPGpvnRSpq95R2/gZA0jCAC++ba0pQEKqRdSTzsU22+e5RQZpQnmMDQySIkUbOfiITN20Kds9aWaI1HJ/1hZ3RmzT+JtLpX
# DATA a2urfO1zlJrZ1ZsitTQWPRdDXBumBJi8BYtg1E67tuRTjF2Ktl1BEZFvyDCdkynDNlGsra1dX4AFWpjReqw5p36aBzPewrbPDU1O
# DATA qMo+3/4k/5D8YPFe7UHW7VYJG4otX6BsdbtZ7zhbdHG6X1E95Rt0YMznrv1EeuBsz7NBRrblRdgtnZ5VoJO3DjAEghU36Kn1coSC
# DATA Gzk2vjIedpLG2tIav5T9oQewaNH96tK1RN2WnGuSmbwyzH40ztDeMOzQvsCZN3uDIQ89E99lQyiXE5dOzkPGQ3MKvE4fZXlCekJt
# DATA Rf5dlZWBIsOMvHFPgN2C7Pp+poc9g2RgT3skc+53oIAm/MXHXtgqeOSshppdrdv03/qyidcKBV8Php378Nr9dsb04NqtzJwPJLvF
# DATA cT5chOkbZixSLJ6MTrv8Hta9T8E85pMMRcom4d8DHSWL8J+a9UG73TwBLQcm9XvVG6w5V9EOXr3D12EggeS9ztFR0uo+aJ3lwVfb
# DATA iOM4zIbVrX63c3iGBsjO4UgCjKoPTrJe9XDYz3N54lSj6fgH/5AsPsQJQCf+RXufHXY7iCECClnzoN8+Y+vFktkqx8PBYZPNCazC
# DATA wT5Yyr33qFRMe4/SNf0FW2eaAEddJAEuvh1hFPfu1UpvvGSxFDqa2lnvDMMvr8d3sLff8T+LvOtlw+J+XVjgS8/NrXevNm9v7L53
# DATA Z/ttPNN0F5udwf2rzQzvVvPULnzjzu3vbH4XL5ap7bQN1ElOp+nBsNNmVL6sR+wIqliDFyIYW08x+zoJ0nYVzf6Asl+d265/vWyE
# DATA LjE1rrt2DFsFVpxsmaqitNcapROpSgP/nLv+dFi2KqOBT5bxAzfjFY1X9AHld2pf7mPKKux/u6L8de2wizk8S2UolqOnDbis3rJf
# DATA ZAF0qyoU4Mix4LC5df9qnZOrcZiDukt6ylmSKXW1JHGR/APa25odzzwXUOhBhEzQAVU6YsXMonGbIyDUy73w230PsKo/UN6i6ns2
# DATA v9oUEUk+W4qVRsITEuS8TfKDHNGc8jZ5aoQjA2pp/2/Kt1fNt0jLkaIPUbpsdXkE7jvK/0zvYk1645vtLmqTNw9+OY1VLPMdeNjO
# DATA 3GYV3mZcN/71J9SupxAYcQ7iBMYis/flWC0d/RmdGRUtRCmznVlSOaqkwOUkbaJNISRCzlY1u1g01EH22FNKBsIzXpX983S2+mrb
# DATA swoi2p/oEN0izL5Yegyd3rAoPQbumm/CB3k2kpvTqpACUZbvv0wuacRii5xmefLtOjxtyNOEeJ4toxEiGRWEnYif/BOySuFN/POf
# DATA CAAVQVTNcqEFVbKFHqU+1q/m6+WC7Nnqw6iLoFUr+0OSDmn5QaoCDnvUX1lKp6kJqpoUt5LKiZRyWxM/ZCjac+80usiJJJeMYRJd
# DATA E8TnTl2URPKz/HAUAi3L4+AIibhucslCP03TAGUypyj1MJG5ymkhpQM3WvRk8QJ6gT7uEfu+R4Fu92q1y/dqSp8T1kt+UmRTGg0V
# DATA Bj5yyaU0ZkEOXbOkO8o3qzxte/EOkpWQDEh69KF3OeWJ8xMPa190hQhkZzwKtpLurxIGLLIO3cms2cQtgOGOAeeOG9aDLRsKIecT
# DATA ghxS/cgt2ENadnkTc1zuKJuKcwiq57CIS+FX6pgt+vr4QXN6BeGeVOURD2tEZK8r/3ayFMkc7PfBfBj0DiqIz+wF9vrvTX8KY/DU
# DATA cRqTjXh69szEoq8uXrAtV3TNUz6zZ9T60h9qWIMiSHZE1+s0hSwNI43OmToXHCVAfWJ0gKD9mExNEB5qWPVkCV1FrIHCk8mC4xQd
# DATA EerFkVq1M+NYD70k9Y7FYIKIMLUQodt4Y1GKYkkKkz0DWT2iCwC6PSLjKEhRH/FdE0EGEoKLOsljLCvMfbNnzmmcTtWxhaIzJ7Z6
# DATA 4aArnjYYaNFlK3x1uqKl3ZfwCHGmK/5dqUAIEWmPmK4V/BaKjzX253VOCz3qaWssa+t03HRA0RkrxnUvPTdHongik+NwH6rsmNil
# DATA 2zk+GSnVoCLHVRPNWw0JhifnPXhODnz43SL2AAMz2EWOAB9U4Wx0KI51i/xWgJVkKrAD/fFoMB6VWsPjMYYM2IHggR+BBCBxOJ78
# DATA qA3HPfM1ApwNYJRZk+uVW0Y09ao/xaVg+YrlquxfAFvV73L5jYcDzBg+QzYzuwpvZT9xJWbeaKgi6e6iw4kLkSdjopXCe/JvsD2V
# DATA GEfazEdtGGcNDYWDUnlBLxDTQIn07KMWRkijFBUkbrVIJVlMdGn4G4r7sq+L+TlljPEIW26LhmYaAv2zJm7l4Rg1NBF7N7mjFHky
# DATA HGjqiI9KVBR8KtUu8oi01WXgSTl2ylGLUkQipPSPP+E7/GdPrquRsdTn5M80quyD1rDN9iHpsWrdvFMbHhaULsAtv3HZb3tpZ0DO
# DATA vT+k/5JdgopTLOBJ/4E9HOXZp+vbo79oIvgv5Hz8ktKkjJX3Xzu7L06W1kPKfQbVjxGIMBeHQP3LwZHgSgvNc/bkFRGLDIKrsgwC
# DATA Xset20a9tA1+t0fD2PeJuDi7bK3+N1XMh7R8BVNa6fpeXLH7fUJn84/JQ+MfUbZ7/lF0YMpSMCcpF3WogFLDTsC0T+mGteban6LM
# DATA G2bYgpl5jUnDomk2uLGKFo6hdYh8ugnf8gBW0uIZ3V6vUh7VD5//jFB/f+wbOHoZW/tIW6yFvEQ31lgxCthnyU06zqw+z7dpE/Gx
# DATA ryTizUfTANuQj8fUgvfC/VhFB7EWyq/p+Xlth26dauLuN5kgGlhp5VoFBdSlchCa5EfM241IaHLQHmz54YjrrSSrq6iI20zMyuWl
# DATA 6P0H998o3WtfLt+r2f9AbcJhZMBhfgmuCzPcuBnc6HntGIhmgNIS+nbJXBWtcpXySbPt0F9eWacNvIrLkpVrl9GXSYFJrdRWV2vL
# DATA l41x3pJdYueSeP87jNT+xDpanOGK0MMWwcHVEe7AnK3dZCUvJl/pvv4o2JHXk9vru0Jzv0U6R5MAeW+xBAC/lEhGQtcU8ox09giE
# DATA nQdwrFRVfifm0b0jGUJ83xYPR32YSH2BtfFzNQR4+MQ1hDzR8OUX2nTiIBZFmppirNbf4jmnD0uzgUSmxj+7eWSv3sb77Qli0JNV
# DATA C91Ucwt0SqzQ1ED0zid2VEdb7/Ry9BVNOecDHNE2lIMGX3Et+wXZToouj+SueY6Lo5t8cTTjumiDtD+kCPfGZ/Zlkf7Sv2cKi25O
# DATA vRC6SAYW+fEC1ahlomoKaOz/yxdKUySZwisB54qH/VWfUJzeY9y6VPwpntgajuMFgJWvJ071FmPQdw8q7QUD1SM+oVKA/YxyOMUm
# DATA 92c8qxlNiQBaYJQQXqSIYg5i+XjUx9njM7Z/dJQWXDQTK0SJ70vyFIEjtKdmAb6i0Ebihh+jHILhjT+2Mec/Iye3SKSiByMUAxeW
# DATA EBcns3QluTQ9+dbeftmK9aEx4+GAA6yHmtd8LgHi2uBjdEejYSMWi/h3L9AP7ZUcqU6ZCW7YWQ4iLuPajKADVyvJ29kZO5FjLAH5
# DATA /jjujWYSe2ksTjZsEp26SxlX6d7AZNxi+InAWBvd+mdAZJ/SNYOeyetJMdJ5fEcxsqtOk8lz3so5TuUb6WNqA973RiVpDoX2ZB32
# DATA T306HB5fMHv3ks9/jg6zHMZzRsYQ6GJARXGfFGYpR8DeTkoxoFF9la6R1nSISaqjXRrp6tLSEl+7PzxraOQlivFjL3cq7UNdFOC0
# DATA eY/JER9aWKYWaC8A628SAoLyt+eAYP2UdwI9JOdbCsBMtTN2ar/j6tfWVtXTTu+gP+615cU1fnPJ/sT39texjHGX/86R1xXDZu0u
# DATA 2fGL8dBMpN/HQhkSQme4rxtaZodiOu07zvslN+srQ/rQ9ZDT3ZcaMzr3a/Imohh1zv1g+SCT1R3TQnhuyXMeDf5VPmadmD1UZzH+
# DATA nEON+mN/U0MpBFxy++zFvupbAmv7RVassEuRSEWTnekzSp/2hK0qf5bumq5ptJo9ikOJJWqSGCh//0Z2bpgVBzM6cROc0mk16nYv
# DATA sSnPf56sb21WnPV5iugYjGr6KPnesHVmgBu+kkROEpRCsA0WNOn0XRhFVyjIAjdnCI3opCZ/gaVaa3p0Nqa9+IkOeo70P9xa15am
# DATA 9tZ0FgrO07GCmIc5CY0JvpDw9Mg41YKFuDI7hukvPPm15Nk/+8mWHN8xietAStXbsWZl+3LPykiabx8RWOVeoVYx0xoofc31m+9s
# DATA 3nZxX+bjdyZ/S0TAN+DYAc6Dh3ddjLddDJzT7R8fs03i3PJNRvsEQyijTjNQ2LfnoEM8rKIbOBZaXSL4F3xEReHRlVR8rNEu2Fep
# DATA zoGHDdFDKh33uqgd5qP+YJC1ybrCzWPqUf4rQGAqdFFW+RUEkbJtQwlPgmrG3c5pRxyme33p73ma94+wZ8tLa9euvHoVOnTSGrbN
# DATA g8lkMh9CNOgXytmJhy5SYENkwax3n7HnCXHbLOligrGy99PyftS+S+GcjT0n3k0Ci+okScY/u9/vjk8xY4Cgb1Y5AJpd69GZ3oBy
# DATA Mqp/Xl+EVV6EUSzKg4Ka2xkG4OXNfq9hg0a2D8QTvdcmcDxKKy9ZaE9gg45OztKJgyfJYKCzP5pEu8GvD08yEC3P0xFQGKIvpzfe
# DATA uVndeWvj1i0ygo+H3aR6lO9QdEd9cRH9/rsolOPULS9yHZRzg+4EYE7I132JDH5yg0xEnTMU5mjYIZTnqyyBDkfNQTbs9Nu8F3Ib
# DATA GDPkKQEqJWIsDTDgj7ELU81ArDsoxCJBCKg4aWkAuPryazUU+V+QyNiz4+SU4jsa6ZXlldMDrk1B/MEc7/4dDvPu7g1cR0Nfqocm
# DATA asNCf53S3DwLODhudnI0up8l1bvJK6+cOzh6k6Tadh7efHMSLObqrLVcWZqUnQi9vGCuecfIxqm/VluprVRb3UGnl/0NAwHUW9nS
# DATA WuvK0spqdq192D48utrKslfXrqytHLZWr2XL2RXgJ68dtNrXrl3LXj1YOTp47bXDldWVg6utq6sHK8t4VTbvvi2aWLmNsb6nOyW5
# DATA /IFth3/xL46kxasVhvDip8DLT7NToJnqgCKK+F0GW3KkL5EwSIf7hb+9rsk/FKfjF4fdQgfGq6++yq+Qu+FfS4UDKiYTAy1cPewS
# DATA 0G01n6M/Azxs/jQqsRDILRYIpWBKHRZHTFFtkCjzo38di3uo5nueu/Z7FuCKIRSLv6QYWxXF7r8InM8inzaUSIGOUcFrhBS+tlTB
# DATA 0NhJIaKzkg1txYEvx9n59QsRnzTeW0xtoIdavmNIN0f+esqyYhrF+833bITjwFl/P84LwjUKqZellsb5pUv87Z6SY4j2CsMG6rGY
# DATA gcgROIXT298rro+S4RHnEHLex/ZdTOQIVhilj+Xoto0LCC920E/f/aTNEHJdGuce6VGGl9gvy/FvxoN9X1QhRSIHvFyuIcJcadh4
# DATA XflKZQ87o9Kw1n//jaX6crlcO6Q78VLZKwGviviXw2WuzOIyyysRwWLFFSzkhEDeg1scc0d5uXUVw7EYpOHWWribeA5pD9kJl+2R
# DATA 9YK9wm8LdgW/ra/Ulpdrr8nRGEgR371zc+PNu9/FgZ2Ou6MO3qsjTMgSShVCeek1DEDH3gL7qLNRUf25OG4PpokVcSk42CM3sKuc
# DATA IYZw98iFkfq/qF8hGF9FZqSKk1pfxP+aZ+KTucj/2rcRVuMqkde5VRFl/PKq8bOA6QDJcw7UMllPEjtzmPoT15obxLxx/JflxIxp
# DATA ShgiRS1hZNXZJr+3b7mDUHoOaxdHkgY7hWhLzq0T2YFJjRRPrReXYUWWbjhytLbEGM1exliZQhwgPCiyiEYip5Uk+AaU19z5qH+8
# DATA mI8HuDqEpB/rcsi58T5qEedBSV+xbgjbK/j6sD/MdIqG2Oe4jm6p/bhoQ8ZQXMMYHe0Hxi7fekpnAcP2WO/LoRak6HZfgbsEIyMo
# DATA vuIlGXVz3KtFB7wFZlTEuehtfbm2ugzMy7CuGH0uTBO7Y2Cr0yiNMYnYs9rwIYYVIH+19qL43VEh4kjTWd8Lzt1Fa529RS5Y4YMH
# DATA D1SFMXwF7ON+JCbCN7JGAtGidBChumKIVx9GTPNSu8YXZdyTP0eWLNPX2XmygkRZIVlGcqqjDOml0sJfftV+qizKfBTJk8WTKDKc
# DATA IHTWbT7iV0zGFF3QxuGJZh3h22XJfvLwjOfi4VnYXc6/VU/UZUnaf9DL2lZPyZ1CLVZ5TmOgOBbYUvPdYTcPUwxNBcC/kFpoJw09
# DATA d1reorBjcXlw3/DYA+F+2uZ1KthFgJS7CLHLdDiGP2v4n7VSuexFZEWTmavNN1ULK0ekDme8NsBtw73J4OsuBV7bYOu3cyFW5iKb
# DATA fCHmlXKuyWZc8NRjw8Vib0GpbSlEJOA4w7nnJ1/ATr+Nca5i1fVYubB5F5YX24/dxcRyddhJ5nRWDzvdEaLwlEyciHxO5hbUYnIE
# DATA 4ixxOkTci3/73m7TyXiBP7Y3bm7yX5TmwU7UgH+r/AtpmZySJIz73E2GAeVubm5v3NhVv4JkFpVYNgp8aLLiwC8niY2bg0mBn5Ay
# DATA 2oQjDvW4ppenx02+l6s8u/WYnxbesUb3hO1MLjW5Sdnqof/niyTfs7xnL5SAT90TX8DF0ne00qmnVBRlFK0hGkl5CBuEEh8UJOBS
# DATA ebl9YIepGbnmTryEcF4YIObnial42Vkm2pfQye4dHFHnNgFOFopD0lWupWh8d2fW9mSuojI+6Rk0+0mNi0tyq7BuuignjnACwlxj
# DATA ns7fbHy0f8ku338Ul+8vyWPzw2iAKcV4EUGgBJjo+C7lxXlKUPj22nDq9ErSOhrhsd3qdvsPfF8n6Wy/20ZR/oG3ulxD2TFQlKi6
# DATA sp2xBWcHaqgvzD3ZwdrA5xwG/RJi/TyYOZfP/i/tfAfzJDiec8yiNXGkmKMYSx6hnNnlEM5oOAGydmmvdMrbAT0XMaZTfu70x8ND
# DATA +8HNDD2uaV9aT7ffSyU3MIW3SJrKd6g52AnkN6pmnoXpnBagqXvEf5glkN/W7OPeG/a7mAgxPej02qLw0vV3P6/JvEt/Nt65vX7j
# DATA 7s5uc/vOHdqLdJepFRLorbknJ52IK8chpXRVYJLDq1fiqmr5UXB/hGGZkYmrAL+lAGQ1TjsOWD1T+MTyAVf/reQOBriMTjL4v2GG
# DATA +13dbA+6rR7Io6IfSIunrbPkIEMYuKxdSzbuZ5Q2mzPmSYVUkqJkWwedLsEUSAotToZDLh+s3cLep0sEFAMJ4WfUlx3XwRgFL1s3
# DATA r9Gfmpg0msJbp6iQxgixKNywU/MVk3M2DB1XgiR3M/XhvtQlrdVUFWBeNwpyQNozT1f37YCGSAa/GGaGampvZV/RDwkaIF7sbjRZ
# DATA cLmzvbmxM2d9OW1T5QzCVS972vEw68K2vU9paKm42QE19a456vOGUkmW7dTfeH75H3by5lzf0tHmuArrNFXSK1xbdDRTDyirXk5+
# DATA RSscR+pGXd4z9yVV0rppQ1T3WtUjRKE9X13BEEy3NoyClrqcx8t0DMdXYE8t1H64FuEupl+abi0qYkYf8IEYe6f835+wVxCFRRTj
# DATA L7hm/tu8fd+RSxAU7t8EYoW1oFuFG63Berstf90c9ikMeGvYuQ9aP/rK7Dsnmnd+mlyV5Hob1uVtJuAz9kGj5KZ6ck7JElqDMqhq
# DATA g2xIxIdTh07enYdQ8zpoBpJ5uEVp4kueKIuw8wGj0QlT4axxUYpwEbA3fOBIv/Afc9jQL+uoiWQXVSMWPqkqaujqkw9AdDOG5sn8
# DATA nMBugqayuI3qhduA+nmYM+cOKNTi5MUFo06KoXxiKqhrWQ7Ft/guM2CYBdbDOlkYUcMSQ2IaMYFjfkLLVB4tGBq763j8W78tWEs4
# DATA aznXDjGXWDJ1P//S/J55EhSr3+t0SkjFVjV+PbVW7/AkkhINndydlCjJPCmYnn8sKevY35Au2F3fZLnNKV1QoSzPqTt6Cdl5ir0E
# DATA 7tTIzPEiKICTpV3GoVwqA0S6p+ohzsDXoJ3YrFVLpt64baFWoDIOuy1WACOappXoXdmX7U8tzaHUNqJ1OQinooTJdgliEoheYT1E
# DATA Yhm1hsec7pD/su0uVtHakJEw0kU2si/Sus13icpdN1VZLUjrUuGR7kWxhGPZNkTlhqL+MSmVNBInwbCjiwRII3pe+ePyDCuCkqvx
# DATA nH44KvFJ7oqPeqXdkCaRrAnBj1aFHgjiBbXNQdTSDxeZSktu0r5QvqhdjoppFyAkDQ7NZrIS6AT6rh6XDUv23jLEqLYql3N3rwCC
# DATA yivv0kNnWnKzPvMnzjOlRU7LEVpU305kKkqxuXjJ+5A1WXJG4hmwsuzESN2pk+L6xROO1T4F/Oa0AXovRw7GkU4LTSAFYWq/F6Ev
# DATA wpU0N+PTVGhpIVBxFI3WC7AyA2I1+yRCtuVi0CzLSBbZjZTRnARnVdd+fI9PnTf0+Hr+IRxbj1U2IxSNOYjkKwJi9ieKjwRh+3Sk
# DATA UYYTkaXh/3j6vK6VDZZ7I7HvvUppXMvAOuybjdpJJvkskYrIFKiPDbqok7/30s02uXtNva6j9Iz8HP8s07XfgB2C9sRNx7DWihbL
# DATA 4ww2NBAe9jElGSnvexE2N+XAQ2JSvLhh8zl38aOHT0Fp9D5VJ5DjQqB6OYNva/YmAFQ4GdZICw5kGzLQOZfV9dM5s5V6omxNiifz
# DATA ughHROctpqG6jNhi7UgKe2rl9k3FuiK1fqYOq+qJA92GdYFQCns7R0jNdraDdLjbGm72jvp4wqF/TE1+WyBrTbqsykANlTSWJbw1
# DATA qiSY1A/0XxtzrT9qoXENOkLpMqUE9K5pEO1VLc2DsxHN2BIuHVZZQ0dxF7NYHiavJ8tLK2uXLq0QXVAz8Ohqckk9j7EAHKPYuKQn
# DATA JtMnhmNn7ZzMY3nrKEsojsNO0MJf1Ap7jjnysCMG7AyzQWDigYeFE0QDCudTFfQFNnL1Ac5gKtYlvUaPe+Nuv3f8zTSsKi9qPB+0
# DATA hnlW2LZkW6ZCCadEgNOF82qD/k7GY7JxmuU67RwPlUzGahRd7R+OLE2qKS2hY0/WOq3orYCr06TlbKxoAllFizzmZOAXy0vwP+nj
# DATA yy+//CZOTMLZL9j22u0fdw6ByohYWPtNHgw7hLPS6Y36RDgUtY1x5Pex09CNrAaVLTjSJile9lGrNskh8cpGsrSgkwuqPdiHXV7C
# DATA v/oHP2yo4bG70PCDlEbagT3a8Dcx4QPItHjmy0xlXQxeM4/DvlxuJMsuZGKL87+yRZCqqJEOzjYv3wjBtbxuTzRu1/Br0FJbB6DH
# DATA jkcZq6pprZZSSshWkALPUNDdHm3UXrirCUUQsVywYe5GGoU6lV50claSlWCiHzN0U6InDB4JcZen9EoTcS/GcLCesDdSPyduZUhg
# DATA +9HrFhUnVaaZoh5YbC7ganojJRRd53bD0frUaYvJxnA+S5fYeBqbRltx86y3UUVpKkvO8sPWADkAkFo7qo25UyaLF8WitqZwGkby
# DATA 3Z4W4o2kJgnrPU4kvYzgAdmT4GaZXlpCmASUUXMBQojknJ5p1WM+AXvSGlTR8tW4uT+lH3jcnoxHnS7Cnr/fHOet40ytZu0I74++
# DATA 7VDo5eTqWtHxa0HUwO44OuocYsIfzI/1PjFZELNOGfvW29A234/qn+pUluOA9iv3KhwNfyPw4RcgSJXeGL48hf1vEDHV/76VbDw8
# DATA 7I5zKozZaHEDDYbZfZzppD1mrwO193PGOEFJVB0g7Ga0EMlwi12uOCtLZ0H68CAl5s6oXvWpxKgTfi8tWXtC5x1fXl7mq5Sl/tWl
# DATA CJo5X9yxaF9EeiYDsC4d328HXcyMad0WtUBH7OANjXxWSa5eubJ6tSChq/AbqqU4T2vhSj6AGRsNxz1cjXZBolqe0RouTVaihuLl
# DATA zLRUG3TJVFBW6jsC+jgpRV7ntaP8rHdYUuVgEnt9hfynkWLgBNNuCoOzmNRj2Y8V2Ti8F/5md1ILvnGQWnZncopAJVQ2CqpPlPex
# DATA Km6nUcDkLaJHrByvzhH0t2G/3dzaoOfZcOg/F+mnc0oB43gl3cJrJcJIHpaWMa5LFX+/0+1axWsaQVG7uPFz0gxlkgkUCIroC0IH
# DATA 9ylAg54iT7qYxhXHTmIhOW3QP7j1gcqQBMdD3xwlXZKXMTRqGqpFJh6eMmU/tl63O63jXh+2+mHO6ISqMDTFm2v56uq1tXKtnVGe
# DATA 5HQ8Oqpew/AH7EoO4iNn+EyjLWIlfova71iVe9DqjEoKB3vF4h/CKzFo40Z/3GXJ6qiDucFPWO5PSMazx2Dsjd4bJ9UITaOVN9fI
# DATA bdzknJhX6Y1Wj5QOOHS6Z7SxrLPnunZ2sLYIMHUKdW0rpCrqS6gtaUJHq1M3A26zxQ9kpyjXR/QdtkYptjdstGsTKxH3IdrabNqw
# DATA IL4HfaSa+NlWQFn2q2ANmdXkvdYgP+nbm4KspND/ca/hoqYzqD4XahTwKBt9aeSZMvzLCfEwWU8ExEGRxWnrfdAX+cBE9AhKBM2i
# DATA G2VD72RMRT8ag7gEdR1mnQG6z0h9h/2TjIyFamy1ZBvmjpBf3s+yAYvKkZXvts7gv8CG+2PKp8AjYdRMMjAjcrzNXA2iphqost3t
# DATA 71fYv1OEsHlB5tXmMp1yAD51Z4RZaAhP8SuyzG+bbcGk9HuW2O6gYivHqbav5LbHvR7JQMHl2b9rXGMNcUwZxQvNz18794QCqGKZ
# DATA YylnhNhePy6CKeFBGOPnvn8pKjZYqzAZQ/f1XSH+RL1F8rSywkcPRYw2bl0v2bZcsd6/mBMJVu/dfVvAYl9QoLFC2onesnpz/Gia
# DATA gT81MxHRCbQWYDmj2XmTinaqK2fAFOMHe8oWCVROU84PXbO4K5JP9VYyhl+cfDHIFrjVcH37UW+Cwln9I4G8fzLH9Bk7TjCJlpMv
# DATA TlNbUk5aTNPZZ4GM5hqpsYbCtA3fEjjnNDcqc689ADWdNCpUKMad/IT4YNI6yJHbdbPjFuVtRU97tzJDznSgsWi1iBgKeJjCn6Sl
# DATA iciS15LbGSbnzR+QLw9xyy7l6675+taUU1/fy9NAWdKwLtVirwu9WP81TFzhXMo/jS6udadznZ2hELXvK7ovE8xKyrxJuLIfzoC7
# DATA jlvw1C4iYxT6Uil75CWhoeFxt39QSi+lZY9i0ZaHEhaCgXdxzUqBMquwxR2WhfNWUm+024cLQ16eNpFTkwYQpO4fk+f/SN4Rf0Bn
# DATA iMfhvD6NbZopJkVt1cBBw1pz8l9rhGKCYw21yMJI5lv7KsAy9BYO+DdTrvmYIh4///nzn6lrwpjjC9EYEQU5S7sM2ZsAGpCniweL
# DATA pWZhqnaOnkXapyDGY6dwb7q6ddg0XfjP8mcqV0iytByVh5lCcRxmOi5YMvLU6ERx7gdV6CHKKtFvnD3DMh3qUrhxBELZghFG40qn
# DATA P86xX9Zj4GRoVjkLdhSJhigxlEzNtk8Cv4/biPndnK53XLgpaWz4l3QZHvHFpGu06xxn+cgry0g/kdIFyUKUaHF1bUIKBVY5faN7
# DATA JyFhaiu+R9h4jILH2TeBvX7JXqN48/2pMFYNmPlLxMALyB2dBK3JoGgqCroleKxFeLf4cNgi5J/I46rKFjNhnVCtGs8Ppyklwj0Y
# DATA 99pdBGWb2zXS7tVLs0l/EU0iPKWFM/rP3rQ8UZPyNScfYHH2qUo3+5izLVmnFLpwkC8BTqgr5z17RDjkWM1P6ZlaBguEEFH/qKLH
# DATA 6JRmMkoL9vljN/uB08E4gakdKqRk8WHYNfhXk0nUK8fi8dSp+te58kw5c/MrnbIBBk0Y7vBC+K8cRjYR6jRM/ZwEbEaXtRP+oVpJ
# DATA 9jiQ00gi6WB2S8swja7KyaD/APW+fp5jgBKKVoetIV9L9LIHVmWsJFhOl8nW+KALIhiJPA9O+tCCUjfV1WGrd5aI7QWjDmqWRYdr
# DATA 6TDuqgX7jKIvoqkT4dqCBUn1RpgIzhXLBcL+TKJ0rAYpGVdD3KspOqtOlk36U3zn0XaBuV4yvjKo+zcQFFNLVi6YfrINYnsV/HWn
# DATA uX3zzu1b308+4F9KctcPbt/5zp1bt+6855LkKMZ8tdnUNOmlL/WNKNaXbNOyv2R7B9l8m6Dpg/ZckkNHYLnrgSb5J4UHyYX5oNs/
# DATA O+WIQKpTQvmm6LKnreH7pPin26ri5P/58NckiKjs1sanH/eaEtdgg93rCbKKYJ+o+FCj8Vm5B4udZnUOQvdKWWfZtVMcqqbYEcZd
# DATA DY7/Y63ROiN9dHd8rZzLSBLCBz7TYmoN/e/4HKbJZfTiQoirvNZqMygIbxCziayrac45a9ZtkQqZ9AUl550gycRyAIWtxr4U6FTM
# DATA +kJ+VbT4QFnP/oVcz3C1GW/+x+yCFoaCYuH/ARSA4LE/VdqNdbqo7+z2/RRQBHAgKYTEi66OAOx7aUJfBwzJ7oYCgNjfj9UKx4Gb
# DATA oxhOq6/JP+9jK+BwemPMxvSElvednG/6uRXOTPN5Ge9CEjv0C/UZktzZHPUVma1kwFW9j55c90C66SDC9VJaYjzLfE1uUazWcQbo
# DATA Q9rB4peISNfWyVZLFDI4nZJQ6ktKTfchG3wUhN2jsF2EunsCDDxPqt1WgJQiru5/hIKfopQAjcsnNJZKYvwlKc8Bdo6yHWBwKOHd
# DATA SQjRYyKnrzhhuEoV/rQWNpgyLRoQZv0N6lRPpVJOTPXIUDT7K+KeUKBi5XAs/yfllviK0Jt/7sUfkBcsVBlWyGhKYW3YySdMln4s
# DATA AxBnWM8wOwZ1B/WH+KB5t2IV5Gt72I5uOniYsPlYRZwnA4qxortG4fW4tcawolWDDBLf+PuRWC4DR1aJ4Pdp2LbqoJXnD/rDdm30
# DATA kNDcLPygioL6qTA6T0VmsSLKHP6BIDtu3JfL3NjnJ1QR9e7QWDlOqHbAJKkeK+iBhS6RN+TSvuxGVCNHVw2z+lpoSPFSsWVoiev0
# DATA jhtyhVZ23FCJMfu2Fc4nQnYG0A7sVMi4wb+zeWtjB2c4EHbNcK3DJXI7QpfudE3tDpkva2U23GNFN4rrBOIAefeUaNLJX/aeUsQ7
# DATA vXb2cMaZ8/znFeQ6P0mMS7pmW4S+H2PkabpvZzEUGibyZMQChbjo3AiBmtE27rhmw6E7takFc7Z4xgSKBsWvLRVG3RaaF3rxvZtD
# DATA aibjOBwyXPAnnspEU4UM3ekJr6KpwhHriqBvYK/DPD8ijNFHjuxmiIKEmYJ6y+4iFyZzpONUneVUMwtjTmoH04aVqUqd5xyAv+/L
# DATA YbN7VywThROK0/FvLhXhkTb3TAiSn2eGOybPbm9wNjt8p8DriDjIcTarx7/h45lo/p8iaLN1EWSOs7loYjpdWLC23sQEDcxLHD6B
# DATA BE1EaIUb8yQ+s9NlBxtxLTg7FwNAJjiaa6LUqkTfe/XVFfdkmbmHw5gsXv/odpYFZooY9xRAQjudValFAME4LrDc89B7fFmZ0mN1
# DATA zrXVzagLN7k1RAvhdZFkV1uG+yNbsPyz4mPJ1vIhWadoaAl99EQlBXv2NJQZVSvfDmt8fZEvtQTYtHppUcRopFMK8HFly2gismdP
# DATA K2iN0rY7/urps8/Zss9a05OoVS7sLApCMh+/m0MeZVBeoX6lxE8TPDnjLiF66Gl/xI3gVH4qJf+g41CdJB+hmPsbS+F4IhrMY+jb
# DATA Z5Q8BwfOOVNEhSBNxMySKITqDh/EfmXdjFrvQExQ4APPf1IzebmJD6DZUMspVnI+kWEUr4hLL0SYRnphUw4BgsquJYftITmLHtPf
# DATA tXVJYb9Fb7QlCHZso9kEGbzZLFtfooreVFnvS2l/kA1VmNHhSR/tIg0BaUSgNpKF0VjYF0T80bDVyzGrK+EEooxTFXGbvrH/ZhRB
# DATA TL6OgQQqw3JrSGI1uYxUJWC9akNMMQIzISjh38eMwczMLaVcI/lJlbeSpGruHJ1ZDxyWhViBwUNBgA+eS+e5a+PBsUrxibCknVHV
# DATA yg+N2VnQqm49UgjSVSsPLV5WWV4T1KCYTr3HyhXL9rEYiiuPromnGxuqSgfsySp4LZ2Pv1Tj4LfOZIwQplCvpQHFMeuuUqyyiVE5
# DATA Q0SprFpV8brXiwqogMrCAsoFaWozRme0ydmTxYvbMAfR1FY0TltxZ08JhLHwPS988XshLE4RNLUviICfT6lpKA5OGAQ5PM4baFSf
# DATA OjagtGkd4/BUsxqFJa09XXWitQvKm30jt2WNdEZPiQrhsyrhr8CHLbpVa6RE1E1Oxzu1ScKi7f/pdSCqZPWUUWUM2RVlX9y3hph7
# DATA qdBmtiLpP3QFCPVevAj0nQByBp9S7sk5m1WQmS86Q3iYVBXq5wtUwjzbJY7CUfsDpaRP09lT5NCYkwydT3nfz9dLV7YOury8NJMJ
# DATA 0fFq6E3lRU1V1m+H0vjt7JW60ExjXp3it3i1ZhRP8dmXsvQPlrZSwOOvmpZIDPAjHzUF7hf0EWOGelHNGm/ES2ZtfaaClOV+jB4i
# DATA gCFG7VGO6rJnnLI+09dpPoQxNbWJXUbg2DDHuYJs8gOvYxmnBRlFmKPBjol2y/IsKXuJgClrsCQad0Rp1qJKKUHbkL2b/MEsLE57
# DATA OIwRTVf2yjr+BL3HFNxwfBEtcdIsIrppNzUicF7yF3N6lSJ01N15UNedfl2VJFjzOXpsCT31kLSCGv2EAHG4G79r/npbl2qYcB6N
# DATA dYgsMR8mGCGPGfgrYAXrt265WGHOhaZKpkaqMSOB2K8HBvqM3PF9DGa9XXDKuL8mPaz0P5oWxUEXcDqhwa3NKKI5CjgRXBvBwCgT
# DATA HI5u2ijbjOYmCA3zzSa6WsQSzM3JDdxFdOZO9uQZUATFgEgp3l29fjqdOG0NyEwvP2jiy4wjM2oGM2Nqfb6aciFiFziPIiAwkROb
# DATA IPfw9/KgLMzW6+KcU2sVUX6o2IHpw4ypXtaZEgkPuSDTmKrEWYYAKWbHlKhi7rAvsoiu1mrl2MyhsVFTXjTlSM5jh2DINemHfGJO
# DATA x9mZhExNark1u5AHTOul8jyDilkJLBotBBefOkRDhxc7eDxjgL1X8EVTXjgn8pRFLZrj6Z3w7Q/27RJL1E43LsIHIoYCn8coH5Si
# DATA DWyzBBa7CFdEqpuP8uiJNKd9awWnke3nFe/eyvAZ85mJ/nE/FVIMs9CZjpBeXY4wMNGAmzECsqGtHZYRuM9PG1olmTUCzyGYnaI7
# DATA vcF45ODokAdS3Vy+ohrKzrh1x++RXsZlSo6QM8x1CvelmBArqVcRmU0zWDnZ2qnUXBQ015ad2pzs3vnI1Vc5Zm3TQvNauG+5A052
# DATA ESpqdYMWo2JtQenXjPt9xDKcMVGuLdVaC3re5OcXYinadFyfRj2qVGmWtGDl84myUZXcAIl7xlgDe+30HkrpppSe1tOQh9AP+XJG
# DATA t4x93ZfCKpjxgXCZVJEYaV50BiWrnN9nfVzTT3VYK8oP8upM5Q1RLTmivV+Pp7tBBQgGfj3uiIeyv75NtJq1sbX351OWC49Ffcsx
# DATA lUR450Kx0rSdqeVeztjEPxhmPpxbNETNoJfQcFX3tQx9txRmUYo36XSxfJEOqJuVOfugUvH+ubsxc62ctmYumWaec9gMZjZNQj82
# DATA WexyzfGgOkmKlleshEpT+yDpu8wazBLYOqeUgDg/M8gE8HeNvcl6qD+UlqxcEk3ir82mtccktrgc1KmTLrnopIucDW+Kq4MV3jMP
# DATA SDOGZX9BLp2UzTiM2tMdqYkjBP0oDSoq4aJDbPoz01UOknUxhq5b73Uw3JUrEUOkSnCIP0shB3DTa2nuG8tpZe4RTM6AWRqZ+Ujn
# DATA vmp4DajnlcRJ0GUVc56XAzvQrOReoPZSRhoq9yA7wHvw0sA/OWA6HQdN+/AoInq+Xw7PS3XQ0PvSXAKETjtoH45TGTbnyLOmwClY
# DATA xNQi2bAjL+xm6HTRyQYqDDmrG+317XcR2onSmf3QztpWieRKK6aXcOFnE82f4Sx3q9hAcLwtDBvnhIEzqplDXrn+YtKC8nFwVIsg
# DATA FVMgps0twClzq76zrFJOmzQw+D/7jfFzJ+dWSfeOzqxPp+fOCIDgNSedpdOl9YAvSI7bGJuN85DYB9FsuOorJNk65eopmXMyLMVb
# DATA W2f4bKLHdcl+VY7ZtutJZwAzjPcmtc5Ay//aFoak1gGSt9AmiiaJEGwX/ICh4EJAVb1fAFBNH1YoVU+Yn6codMgXw2B/3Od7gfto
# DATA j+Bwomno41yDFXZUrPSSp84Fbuu8PJzq1rDumcZSvlytW7x5Ei6Z+DvYiErRLI9Sbj3QNaxKZusNCwvQbpNIqdmk4TebSKTNpkyA
# DATA E+/HflwLFsxWCOSEeFuEw1SfJp6pPf5vz38Gm/dTjpkpcAqcGUFCzQF/oQziKPgxSIUFk0WgUztn+Sg73XjYGZWWnUGU3kWqoN5X
# DATA krezM/kL4eXlzzs78gch/Pztzp3bNwnCi56W7VjWTTJiUbquTu+wO24rBEXKwZXXkx4hdtD4k2H2QwYs4hg+Cucdd7sJNlD7hqev
# DATA ljz7dxPp+/wThvsR+BUdcFRxEYB+zpHSFl/m2CM3Ud3znyNS3YVW46/+//U/2F0HXTwxYfvUBmffSBsIsnF1bY3+hf/5/y5dXV3V
# DATA f9Pz5eWl5bW/Spb+EhMwxngcaP6v/tf838svv4wbCLgi37+rSGGKzFWJ/tgs2UEM0mHWzVo5oqZxQPpybaX22kptYWH3BF3+7YKU
# DATA szMZncD5QOiUEk9GmMKdY8xvcpJ1BxS2doJsA3FP4W1/fHyyQIW0KpXs3tiqMijzUdZC0DO6+8aQetNHSWmfnLTuZ9C7DANR8Kq5
# DATA XYO+ZUOK1m/DUXqARygC9/X62n/g0D4cCAH6YXY4ZiARBOJDSZJBURcQmHvWURTwjXR31nhO4DCyO53+hTiNE853+MP8P2D/v3r1
# DATA yrK//1eWVv9r//8l/peO80wE6/T6wgJshHyUnCdbw05+2rrR7ZACz7+SCcU/0bYupX8zoIeLh1QmLV+Xb3/4YGQXQzHkQXbAlzBl
# DATA 3cLOjTtblGntDmX1JGDov89Ke5wlLaedU1fpBXz38byOGJIglEoMh0quFoTQyPu8Lq7txQVQxIdq9rGHR+MeI/0Ms3GOp2Np2H9Q
# DATA lpxwKgd5/0Hy13+N/9QkZZ4DrWA3REEyKZQ2li78LHs4gAlaH9GnPZSlPvggcV68TmmBb6KoXi4H3+eHoAzkNeCrx4hVAJXwnKon
# DATA H3zgyOJzfXM5WVajkqIiGeZuoFudE/I4nZKaUGY8K9HXSeP1aFX0uwwzPVlYaCEYR6JnHNTD+x3UQUpMXRXKbKPywqo1QLvmS4s/
# DATA 2FuqvtaqHu2fX5tU9d9rk+qa/rEKL6691jrYd56ov5dXJq8s1kZZPiphKzj/mP7FmjhMu9I/UllpX2KjIOaBSbEwP1Zz9+1kdaWM
# DATA cMRAGbhughW72SOFXZ1TfMDAd23YNJ0Wpqi7rsA5gW4k4flUSrLLK/dT1KbQyy/haau1Bp1d3HF5DSH07vY6PxqDvpc8wHOwDtub
# DATA xjtJJtL44mKyneVjaJuyLiYtOrCrpIspCL+K8qbB5ohGz1TaN0xkgcPpI/TpMLvfP5Rz9CgZdo5PRnlNL5vuMJDZS3p/qadltcI0
# DATA +f5UiudeQrwkOTxp9Y6z9nV1n0vSgE4g5eAzsGs/D5UzFnVhObH2hplBWNCCKSRodpw+5EV1q4dMm7hmlUTt2rrZtPifWq//oIRB
# DATA RstLyaVk9eoV+O+1q2t0zqEzLG2NerJXq9V4A0l8n7M2uyhC9bvt5HjYguGwXgaqP4x80MdELJgUGUEbxyA2wToQTLkGd6zB2qJI
# DATA oWrrczbnFlJP61BjPBKQtbPIKIN1iE5HvNQ0RhGDYguq/p6LeVjzyCtRMPvKWMG0e45zPqnQSpzL7FmTN5k4yyzMGo6kGkqcpXNZ
# DATA MjjzhrhsdWK8CJHUxRjH9a1NK9yt04LFfAcvZo66/f6QGCiTQnudckch4Dhl7F6mxdQfQncKOPwbyTkCZLbQLF5HRPlskgBBQcGg
# DATA JfVx2NCknEwqlgcsMqEK7OlW97gPG/bkFEby1g66nhANTWGy3+kPN5ktRdktIgz32mRstDlv8FBtqMNuq3OaX7ex0qFb/BQhh2EV
# DATA 2L3BVGGaOtfdx+0gA9iHAcBWOES8Oqhq8VKynrQ7R0cMxUyGeoLcBZbzPlC8YauYOSoHNoZ7UZFwLbm0mEycyzHpG5Au/0V38HyW
# DATA Iy3gCzkC5D3xzYZ9DlgnIO2vP+epZDXq7BfD/6fuHJv1K86PddXt0egdY8+LI/iUdd6v4HC26tFntKltEu7EGec7USt3gMTHGud7
# DATA pfRu7TEsDTBphR3eGh7f52TZDUw1oOaH54VrR9xG2Dcghpy7RBmZyT5Llgj8P8ZcFSWWed+ocVXvsmn0jRqLu2/U8kEX9bpainDZ
# DATA yRtvYPax1xvJq7jHA5swSLGDESacRnosadmYgL5ag8Ei2dx5iPmiEqzlo+rgOC3XuDdbx+XSefQCEgbRY6TDHSLMup4nOAhrN9d3
# DATA 199c39lo3t2+VQEN/2E9WanMqGeX0cPf6XRBNq4D62kuIeZzp93NvFer/Cqob4JcKT88yU5bPHJovVTUrXItzxCWeKs1bAFJMbYC
# DATA fQtLC9ObUlDvIfI0tyXkoJiNDKgdpIEI5gk1beszJVlrm1QVj3ER5HwJ5Kb4JoHA00E20/l7FnRQREJRhNlbYo8rDTdEuSTPpjFi
# DATA e56Mv8LO3Td3bmxvbu1u3rnd3L3z9sbt5t27mzfd4utbW+LTUAmyM0ypbnvjLnSZKjUW0BpKFCWWuGAfeWkl2FjPbyWO2vqUplRt
# DATA QNpmwF1rGU9lEf7ys8/xEYE5oruBBsT4qQWBQzdqX1BaaQMxEcBlxM3Gv3r2a7qUiwNF+uBGNQq5UnP3sDO6Qc4ByTIcS9ZIBTRQ
# DATA xiqM+BXytaPtVGJth3c4Hu19zod2bkigEqOGitKTJ9cX/gL2n6bZ/X9WU/B0+8/ylatrvv13deXV/7L//KXsv1skR5m1Vw7BlJIG
# DATA zaywb0mjCMwnjpaVtUEDo7yFcg2EnPLqmvqFhiD1dz9fINB4dHvqdg7UvRG6Eagiw0z9hfd/+m+dO0Q9GWWnA9TvuMLxEI6kA454
# DATA VLWiLwge1gu6ag5gEMQH9j4jx19yzmYL7lF7HiRSBTxqft9+89adG2+XTSpGBBxtcx7GNsIASP4tTsZoXTwydDvBkyJwO7/3sjpZ
# DATA 8IRYqLbT3NzZ3vhuyQb/dtDAVcpTzOUTS25jbhNL6ebtd9dvbd6UUwUhM1w4LA8Vl1HQVEMoFgv6/vkSTRUc4Bk8LZUnUXjypVdf
# DATA Lc/qkelJ8x08rd7caG5tb767vrvhYOjT0SQTanIXXfFzF2nfwgXH551Xnv7rpM6iJ0Ii0cJOThrLZ4Dekq8CLUVXfxAuxIxFUMk3
# DATA mFxrgSeldFqRMTvcMNqv0v21k0thd01J1WOOKJTEEDIC9RsHsbK0do2idu/dozxMdlmMn+wP26XDMtrDVvGR/AQpfXnlVQ4ctL8q
# DATA zzMdHNhL0hSVFtcQO0sXxfZJR1AjoJDi0DNCTSbDOPlYUqRR+lBwdtocmc3S+aVL4p2gAk4p+CMMKp4EO9dUp5K4XzxvTny2gPOs
# DATA 31JzdXv93fXNW+tvOttYxTZzvKzd6m1+s5ON0ICT2+3f9gKi/dp0RgFiDzZypG4Oh47PhEWU0pN+Tgb5g2GnTVH8aQ/dLMtOugBq
# DATA gw2ifm/hKfvrYp4L3NWYsdufadW/WLqddG+9+net6t8j/L35s1mr7gP/AkKdpGzYu9CkS9B5weQb8kxS9NWrLxJEvAar1OigQqLk
# DATA ZaV+2B5tejJkgVDe37qzTR7MjL+gXZdt1yKrff0npluhftj7mGNjKVRc+qheUV1wnkIV6lQ1rEFtQ3hTI83NXm+ojBCFKDJdsxks
# DATA iqRAcwDP8LeyzanfClRU/f7ROOMUSvjjaNg6JuFDF4YjV7dKYNrcGr3Ewx94w9KLsBx3YC811Fh0ELZQ27S639rd3dqRmrc3/re7
# DATA m9sbN1Pn1NE226Eh64qqGjj91vadNzeQjYGYxXYLlWsalIn18eikPxSdtJ6kb4JCDWyGUOR89e+99Xc3mutbm3zSgHpBvuLRUnom
# DATA BLn0PUQu1RTMhinpxV76vSpoLw9aw3bWxr/IzyuF/VRbgv+3nF6Pl9wa9oFb7yd6VlFb8qyWSOokoGF7PPbWAa0oaejr+PcNRjnr
# DATA YqB5RaeIzNmCimgFrKDRdzX6L5a7hlZV0MiVaUhMa2RczzNtXzvKkHHMmCNBmgb2KQNF3Hvx0U5J9QWiRFt0q1vnbvAPtsLRxZZq
# DATA uNZ/X90nCf1weEzrEDvAdgU0u6KQ11hCdJJx7/28sbePL5ANc7dLPBx6SzcyqvqDfvsMJhM/v9yg13KVdb1zVMKnr69dolQ4+J/y
# DATA uTNp1yP9UhVDzybcl9oAc5e+OUaDbQ3l8xI9B2V4oqeZ/Mka5EbGCbKlOLw9BDmYKyrXRn22a5E0B8KcmS527vzgA2Wppd8vNRpp
# DATA n26W6aaOC9X0knql9Qvrs+jUW0Nc0HvWrQJeTFQSgeT8sAt7UBEf0SOOfbJQIuIulRuva2JWl90NXjbi7IutQWeRL8MX9WV4+ToM
# DATA vCT9V0+V7yaOQEzT5cgANEzMddWsXICHrRZdlVvfQvV5Y304bJ3VOjn9K2AEefkNdbEu/9bkX/gWOv+S+xHWU451124SPsNye0v7
# DATA b7BFfO4eL6aXKUozu7u9eUNFJajKxLoODKdcKmuTFayLb6+ybEnsxGghu2hY80eIYqitU1jqK/ZVZJz6z/hp1DJFh0MlgTKEjIip
# DATA WTghFNvCTAME4G5DxVLeKc/2BVPmm60ay9eRy5D/EqkMUOAgK0lIhNEDRIGRQwf4CkdhV5SDlYhExRpUqGRIG7aGQY+mHZZb69/d
# DATA aG6+g/8N5SlSrZXqX9vNULFvDc9uqhiTEuOLYJ5alVKRKIKGXGUV/KjfBQbtpFZQ0Vv8qixR4cokhgFnpsMimLEJlJDv08h50LDF
# DATA J7aRRs5fKuWYUWMie0lWwslA9SKCe5AZhe7CIpUX6yKs/vtStvxpif5cUOo2SURjWZeIuEwq1H1C18oOKZM0BvtVBYGe/Kh798ua
# DATA Mvewyn2FOYjF8b8kKnkQMYGrPaNa9HMyITgjAYUGFnZY0gMx2kp5vs4LzH21ygie1eoAtA9SdTJB+LSR+LgXxdFlRXNAz2FBicBS
# DATA Mwmy5aJzoZzJta+47VVupefd0X/63uNFWxapfv3GjY2dneZ3YMeieMvpIUlPZ7aDdkIDWkNJWoqYj7QILGubz1r4Hvhx1kYb+33U
# DATA 6NWcsPXxepKftIbs/ZFwphrgQGdW+l3kfpanOufqQg1iwSTpjKNJSfI7Fz1KvOFB+I5t/rRujSyN7HsoQAOeLKikM1iX6RSyHEo4
# DATA lpdUyBR3w4Zxpm9l3IxgpaAvohX1RyeIy19Qj5t6S3T5SkIfmew+9sTUsCZMi6CU/Jd0Plc1Vw4eB/VCsPEYveQ8paWCyTifTNQJ
# DATA wgOqe/lT91IbmQYVhvNLlxQrVpAEtq4sKTNVTiH9KVoaLl3i5ZtElGVr6gywnV0xo3Wcp+QwBV1XBJ3i2OE3/jOpJAHZVIRmzFHp
# DATA 643wzO61vG9y7rrZWxDOS2WHeAejm+/e3rm7heYBrWuGliBM2GTjhGkMvIoDgEcBcTFjT8UggqtPbbIII6o4KxMeDSw980jRqkOW
# DATA QrX9CTfXHOAILetYebBDtp1JH0pWi+rlHsZ5qZbNYcXPnQ681PD4z5zTfePO7e/c2ryxG5lme3YplO0czrYRGjq6QCucrpubr6tv
# DATA rHlvjUYt5F6ISBFSBsGtpyrvoZso2ZoHVYlMgTsy9TLs52RapJrVMXSgLWHNpOjBt3lp75JpEye5XA52sx4CxYNJacdhhNBumD/s
# DATA O+nWiOGX6E1F+QBKaGD9/23v3Zvbuq480f6bn+JYjucAEgA+RMkOHLRDkbDMjkRySCqJG0RQIAGSiEEAwQEkMTKnYmd6Ol1JJTVd
# DATA 949bU9Xd1ffeun8rjp04dux8BeobzV6P/d7n4ICi3emM1R0TONhnP9dee+31+K0Fm3sp4qTMWUyZBm8RawGZNNFeVTm8u8qWA3yv
# DATA EVOkA+RUcywKlEiAvA9RacYvEE9opsiK1CdosyRfwL3d9Krj1K1fm/8/h31eexhQtv13ZWX19VXH/ruy+o3//9dm/907HxyJu/cA
# DATA jIUQnEKeNrbn8XDcO+lhVt22md6GXPA0Bj/KVyjwYVKhpxPDustPOD2qNMYeHw0mffkFEBXFG/KrCge+VhsyXPivYi3+Xv1dUFDu
# DATA PbrX2nl0TzD61sb2w7XNrXhhbW9v8/7Ww/rWPkY+oCACOWrG8Y8Kb1XJ3aMRHUyat4pvea/jDzdrlZvfioGPVR6CRe+o306SaAO3
# DATA Ix01+tRR2QnEvBBDHAzHZ+CMxBwr1dbHh695DSfWyFY+ejv62+jO8gr5VbJTFuQKPkgODl5769WDp0tL5YOny8cHT18/bsbMwjwr
# DATA ntn1mAbaYtU6H4+OGYF5tGGPoCe+McIIjE5Vyue0JTBuCpkLEN0jWl29HTRPzD9AeJNGqCqpkB6qEPc6g3aszpNipQ85Y9k0bd3O
# DATA rYh4/liA6qywYE0cBhQN0Id/bOftPagEgCawLbD63kFrblyJ5YTh+MQj+CsG1qGUZuASCekJMS2z/oQGPyclGaio+/2Ck5Ra7Jil
# DATA p9Ib9tb78EnsmxhQn8aTIl8lxqoHhiOmVzsCd/gtNNjuJ1rij2j1u7t8IX8pvpWrvStQPScWlbaqRrW83JRkTFnm5ESi5QqpX/4m
# DATA 16UvXVVgWVaXaFkqsbxcwXe6AuqEZdb4F3nga+W/F4OttP5buXlLPFp0nxVv0rRDLrn5R8oCHFIJGUUMhxvpUjOioBFLbjNzr2Lj
# DATA JjcL5Fblu6WGHAFGAE/y9Fncjtbehiv7/jtxYPtdhxsQ71FAXtkaTt4G6Bdnq4J3Dc9ENeTAqpwc1Fi+Uv+iwvwORksrq9FN+mP8
# DATA OgC0KViNZT+bsi41v+/QykrwYpZvfTHtY3vSdn2GjCHcipaL5maD4kV7mFejLV5PqE9shu86EhFsjj7oD8kzxd4O0lelogKegbG+
# DATA F8/wVvvBriTK9d362v4sii3JO0cafbVvpdBXwC0tldgUKb3cKnpqbJQlIYbm6D1us8TPYGyt+g/FcI3vW/c8leg9eLc3ONncdrZo
# DATA Sv8e7Wys7ddb9x7tvWtpOuUr571uv8N8j1fbXFvplYRYHeCSlBSQGDMdkxRpEpiLzr6GyXgIS510JYgyrwulJKZLn/at7f3Ww7Wt
# DATA tftKdaT0hRmZx012rXPbezxb/2Qxbt2CVSaMXjcPxYD8hYnLQ8iXtBoIDGWUsTGzFkz2aCqYoGIGCZJSx3L0nRqyDvyxCN+W76aJ
# DATA J05dLKDD4R0QXOiARkel5dLyyhvKUcn2vMJmQw0ajfF407rOP2Pn37givchs8c/0ssqkg1USBPwfDLEAkf8uFjTSHNZ1odPOYxcp
# DATA PSR21hR/kW2a1VMZ9xBQ4kgGY1HYgsZGxUPBM6mYlpRHg14IeSd7Dte3H+5s7zlq2wBn8W93rMelyBmpni8G1X1zNq/FIVjOBkwW
# DATA 6OvwGLOnSP9I3xdcU4IizmCyiqDlBUeEJO7aLPHEoXIhg6KTa5NtvC1Jk1biCvkD2UobzVBTltcs1xMEB3Nbaqgvdr0wKYQCgu53
# DATA XsJ5s64APRfw3QZhjzcddS/+JtXdeI3AJ76Vh9ZUNtGUO0I+sAQhLAuS0O2Vq/EDKQBpLEjmnjyZTEXSUij6gLd92mxKrYE7t5c4
# DATA iGOusIxcE+cfddNaSYOBkWjcRc8ZR6lbtA4wriS9FYktxwUb4j4HXiV8S6wJbrZcbCw3LedzCR7XqMLlDzwVb4hyN+IbBh39ZDpE
# DATA 0YAKLpnJajryMQ6kgCVLUmQl7Xqvr16F8kKgraousKs0RCsusXolNtkK/PadCK+VBaxJXiPhi5m9PH41LuZmLPbl0Jw56uZyVbTb
# DATA DCgsZDFQRuGkinMQdWmvSuUTRjTib7XlIk6+MdemkxaTlcw/UphFhtrTBXugyZH2jH90Ne319WlUGkJLTMOpJgkj8by8HEmPKm8H
# DATA +/2jC4tM1Gu1zkeZrq9C9kgPFDibYdOdEhLAG071IQNsBj83/Eps06zf0nEE2ldUQEOb1aCbhJwHKtMQbzS1p5KZF8g63+VbrhJ1
# DATA Yc5jnUlRNkbaRNRrsOR80kV9IOu4K5wQorgQpgvOd22Rh9EaVSfBEVTaCalgBMSJwxh0tZhyzGkTyaNCVRA/kBxV4jgSXziMz3pJ
# DATA gv4+1mZ6FuNghQjHgxYXFQpdFI+4Z6fdp7IBmTmVyvc6F3IfarsDh60QpkcNQwAYSQtuQnzXwIuTvi3oO6p/abbuKim7m8MK1JVM
# DATA p14hZLPaHIzC5J80CH/vGxNILXg6F1OYw0oMc3XSnfBDvCbJJUAnqRFCnuzKNbgIaVvo3YZfugnVUYcaeh2b+SXGd9a27tdDjF3v
# DATA KNk49ZkSgznPfOqzxN2zYQdw5Tpa/r8yO81ipU42QxZnF9IcYzKY4xWlWqOz8u0gIc2UdOdi0q4onMWLQ/xY3h1TROr0rqeflOlj
# DATA qYyGo4Jo3g0V8qTmoLefXx8eFFIOSS2vkuG5DkhUifce+xTghbEzPRslyuWtO0jAmaidHPV6pPiGKD0AKamtyHTkOdwWuQFk5jD/
# DATA h3HsOSiEDlLcA6/YNwmSXpSgZ4jKbP+DxlKWMZX6uINmZdNDDMrB2ry1p13vFAcyE1NSU4Y/fnshi5IUH7nSgLjf8EeF4YBLLi+N
# DATA +ON1KrRq4MYFVagT+RW6MfuNSt6m7s7We+6NX5bOc7CoJGJSoUgPkkXWD4o7ZCirSBkGBmZydI5fLRThNLc6QvXYmjt69nIqXa6X
# DATA EkCAiri2NHwdYEco6UVCGqEUxxqdyuusPegdgxTCSb60h2HD6l4wb5fMyYQPYWM+xaXnrGCYRdLUgwTPLcePV+cCcyQxo6KiKTLl
# DATA auTCE9ixtyV1zHUH0zMEOy1IotFT13SSkE3QBdpQfPjadd1AQR+6xXBDAZHVIJ+QCRBXFujIGHd4g84jixiNpsxnShthyiqEaYIR
# DATA vbl2T6OwkF27nszZb/JSycRztt5SGjHaSbeOHyEO0FtDSR1jcENPhNzMdc67VITKZHCuapqs4Mx89kGPttzpgFT9C/Mf7KG5zb04
# DATA 2rhqMFV1Dbhp3Rf+OqDALf+/s94J4/tdqwtgtv/f7eXbr99x8V+WV+584//3dfx79ZXFaTJePOwNFiFoYnQ+OR0ObkOU2PZoUhZs
# DATA gtPZQuhoe6DhMj1cUgs6ErA4Ha9Adqdrj0/Q325BeQWOzskbDzQZsHOlJ578ToG8P4Xb4Eu7AXrwMZCqQCLJgJffbL9A04tw4cq5
# DATA u4JQNJ0uTak40XSMP3G6fvtQsD0fCWGdAZC1Ku0BlrRivkyrLVWkrMYVCliSt0KZn6UCXtliIVviVQJakIBl8GvuaoxX9V14xqsy
# DATA VEK/6tmSTR00x/cbQ6xB0L8FRnLaHiMeyYrCI8EnJiSJeABnos7YJq+0csj2DTfdHqDQG8zUN1bWGx6Oa9udjUfBbRfTG5cGp5yL
# DATA TDdSsjoxnAbbLUr21CubMBuAxDeaTGnCpucZsyLtPkeGMq1mqNW4SzWVFYwHW+O/pVDMnTLO11gdh8FUj8TOrMEuNG8wRYmTI8Np
# DATA 2v2eEJMSvdHcoLOEIyox8PLKYCn0WMXSynCKl9rOUguLmYVQVy39RynLkIx20HedmwU5GkYMocFLYyfEQjklNrb2AGTFKOLj4WRh
# DATA sZRmj+wddorlxIsaSnYO/kBvNdXtX6qWKYcbOa1bTtHWreY6XJBTQU+eOaAnF18v6EkOR0J6VtBdL9nOykxUJe0qDSbB1dXbzoBr
# DATA 2u8ap+qNpWK69USlKkrhFrR+lCBvMqQkzQX8r0FSoDB7LGYAGLW9W0scxp2Nm1MK/o6tUM853KFmE5K9RUIBn0iUinXKoIkUS7U2
# DATA DnHERS16ZrUnOofRabSvOdhNhtly8IFo8e3d7a39Vn1rQz5jE+9j7CdkuL9wezTgJr0+KRsZiHQtI0oQ7Q9XZ4MLTtBh0uX5vgJH
# DATA BbR5IZlhUH7B6ic182q0gSxDYqIl7PvVPhoPkyTCDAUq2FuFsE2GCHh+hL6VmPSRK/sxwPDDT/IVjrUlDALxnIJgDrsg+JIvZ4fw
# DATA 0dtnh72T6XCacFwuR9Em7MkMb0kNpTkZECCPP2B541mN6ZEC3sOXY4bkLxix+AWjnrnXLO0f9g+pqUFODO7BynHG8lAlm4nuVGDd
# DATA QlYWFXisN7ykZTW7GRvrOIxKYLteq1EwD3VHwtwnHBPqqb/1LhPLpZCvVCPAugA063E6dleQdauNaY2RPUslnHriccrEYJU1skkT
# DATA 3n8L0gBYfvdit0z7E60ETLoErCi6qY3UGr2OzGjciplBD3BBcwg2m5hi0JI6v4tg2qqq4ZMBGvywysqYC1XJpWapSYkeT4/Gld5w
# DATA sT+cgB/1og4X9uBgLCcXYxKIlKGtGSs77goBpMf3KLtTi9Sp8rLy/KnaY0FNmnpdiQh+J62QZ//ni9nUB5XnPz/RbUx/cfXMeoln
# DATA 0v2kewYOaqE7rBNBXvDAByQegbw3qgcqcJ4CyaEN3zgsf4GFhBZ4eoGAXTdDUJ12OngoOrsMiF+qVaE2y+OBvTGoFEYz1/qC/3Ta
# DATA 2HBVjiij+0XlBU5QIRBsLMRuSHSJ0kjNwN0QX909KR4VGjeNl5pkCKtR7PhRewRZxFrD6WQ0lQ8nhDtVW35jSTFNHicNCxSheoKM
# DATA 3KIc40/ir3WngKYNWxvQsMzBFMUjvEUyRiZ8nKL8y0AoyWRIXxEORYKhIMTLBdhdGDrF8DalxDPo+4W9pvSMGO9kAPF02wkB9xfs
# DATA hEcx5HebHp1Gxo0BMkK++NnlR4CTFF1++eLDFx9gGknIOvnRi59DUsjo8iOZUjJ2oObBhf69gWAV0XG/jSNmBKcPMJUvSx38soR+
# DATA QmCmj7HZ319+CvBN1IqTidJvCzKFgPvNEGBPBr1uBxs04KGiyz+I9/+M+S3/CUDM/TrW2wOGGAUQIynjcEc77e4ZmsdifoBwVib+
# DATA 1CehOplHtNnVyVD14PufYe7jn2HmzQ8B7UrMTDjhp/ghMNFFZ2UVNaJdFoiRMhQS/ZMhgyhAkCX9pK7DvYEkIvkICI3huEzwLTkB
# DATA n6Z19deRSTqXz2M3Sai8UPhpZgvH8eX/ohTQYjo+vnwuWys8U1vuosjk8gdE+IKO/QJTRT8HYPwS9erj6Jm3fS+q8BDGf1GJzDzU
# DATA DGgvqPqXokJ4GZDBIOPpiw9tZ1y9uQSz0FwKnUSA4RQIowdVLKZrlhcL4kPKOM5aoaAQMPT6GjysT5drD45O7RsjzzasbgGm9zmm
# DATA jYXU2r+bjY6WQuiWCq3h+suMrC7JuGebO5IeDIPWcC7sAJJi05wFVVTq0GRoI/xQKFqmOk+9Zg///7by3v5RcaCXmgimDgVpVYrk
# DATA cBjNivZ9mVU4Qb2ncyo6rMSoRBMNKdC1HlYcd5CmG6cDgZ7kdBDE5RhdWRtx+ZjfhN+KzabECmHrBcUptcgayNBYqCzkR2TgbZEX
# DATA okqDzblOQ+ezaKzf7Y5qhMwNHzWKlblJtOEhlGUBIun0t4VUoGrde95IJGtxmJJZ+UNpwdPxSn6IFuwwb7Oi9MRl1YrpkupR1ZL4
# DATA XBrPDJ7C1Ck1n7kUF9KCbGxpiQiGIdDim0SSUvgolwfDMqoGRpiuQD0DiDDkQ5jPlR4fg2sinlnsIQIrDGKXa6xwxLgFxzfPcs12
# DATA Qm/wrpO6Z/9Z7NTf8uakQ9LerYGEJnkElgUTEx+5qCbzYoVyHcBpaqPhz4KYt7xiwWJX6QiKhw/s1VZ0VeYBADX+2LSKNjjVfFNe
# DATA qaxf0dUvPpz2+iD8aHc//faccGC2Bs8FBJsN0aYbJi21bNOpuG8p7aHm3rCirnVShV2GbGOi/sAt8GLBct/ChTR4VNH33EJ4S9BN
# DATA S7MpZh6UltPKdHKES34MTwrxa+++dvZaZ/+1d157+Nre35NvW9Drq1F9gxVNc7hmIeJDJD3CwCGLolBxr9E8sksFzR4JGEYQa3BO
# DATA SpEFrV+VmxCiks1gzmqkSO1iwfcIwc6VVA+KC1mOZNRvIn3pTJbvTWmusN+lb8zvpNbGmin11Jgtuw0jeZ65+Z60k9aY4DlFhVoF
# DATA JnE9jVwJ6mLewlAFh8nSLa5cbtMFrVz+ybSH6XPVfEtm6QY1mfVqxqc7EGDsFmKmvjmaNRnM2dSo2OO1EEZTYUs5IIOtE4PHBCKm
# DATA fcqNJBK6/8qNvVMyUh4YuLBSyPV2KZv7TXxL1hq0qo7zstkZE3LWx8o0u+OgZab4RaYQjO1GpatNs54E8GFDJhDHYVXW6ipiggy8
# DATA EayxacYSdMR0j/rtI8HEADAp/ta3HG+/XGNP6ZqZ/8oERw7MOelSFTYyr6uhoKmmq3q0oEF2Glr56ky3VmOuHL6iKglgmHhbbYYk
# DATA 76myUuT0gBJPi+E6SWhzptwm+YucGm8eYAS9SYs7LTm4sbQ0Rb7kXgytrAkf6MwbGjZEqcdBMbVkC+XYjaJ3yVMVvRrtTYajEaKk
# DATA nUgk2oQeVaK1SDIvTKTVS0SfObssWpbEXTxC0FrpTiVm8CmagDfuVby1pU4rjRvKvZ2u5OTii5ShAjDENwVllDsUQGwyVdSzNuh1
# DATA 9LiBC5x/CJjb3Xjd9zttoa4Ggn4Kd5eK4YDtwKmkhnbFc8lq4lqPIvfIoxl75odfnXbbfYzezj6l3sFi5hMoMk3C7sz5TjwyJHIH
# DATA QF1LfCumJ+euPSGt/jTzDTpsk8kH8OLSjw3vwNACNtaBXHW2Uy9fnv5FaVbhGsS6VQTXByXHF6DcI+3Xl3zH+gOq9nLlk5yhMonD
# DATA tspDsXXfCy2TXPua2JsDOesYkJe5fnLlScXeEfc2UpYLPtRJWzRnkv595nVS5yZ48QvQNUamZvTysxc/jy5/B3dOfMS5CIIzgAqQ
# DATA wkoetPWA6upD1Bp/fvklaCtBcfwnUBl/ieryj3kAv5lrZVI0EznYd/gMbvXb55DBg5Qz169TYc5x86a8W+gj+m0OXAkN6cIWanzR
# DATA wdR64WfLLyclTkBWwVC06tilQzb/kapRee2gHee68R94YpG3PykK4WpZUJBb4wQzB0ln5cra+GQK7GwHfylII6cYe63VEsdGq1U0
# DATA 3gQTY6vNrxRipeUnmH9Qh9SATJKjIScCSIS4Ii1mqK+UcgRpPbv9Dmk5KWyLxCc2y8I3svqRjY01X4R1g+Y4aWdHFhurAKcyXFHg
# DATA q8wJg5ZnFJvQPocJWKbjvqnxCw6vjIoD7GXGJJTLGDYD0X/no25NJQxDg2JNvoN/4K1E3yrhW8UwTgpOquYuTWamd3BaSqZ7hMUB
# DATA sBA5fYnT3JHu8EfD+m37TSBFy2tUuI+8poYcTkvv8iF8lZbLkqXwOc6ZCpBkY8ES+N8aP38HXXO5etd7xDs4XQMdHZRfoIFKsP25
# DATA +GxQWU0D0txGFUzVVINkRL1v6GE1s5aWky+aPM06baTa3yxMVdOFDj/zTQ4/WwYAfKLuEvhNmQKUkl9TT0vsEjDvi0Vrod2j1UIK
# DATA aLWAqbRaccD1lNhNqpekyszxve757LwcYEboOuivY3Azii//DY/yT+j0zmkQsqyQYFd+MwqYTFnlXCLDKOcowrTacKJ/+eI30AhU
# DATA RgZVOOT/CLVD+5VIUOJz7g0kRsKmP8J3P0BLHspwQiZAka4Uidc+oERLoCv/RyNnOPbsU6BdtGVhm4BAC7fNGoRnkNOAQYrnlBKp
# DATA sPzXEcB1nfFfeFG9dvj37Piv5aU7y3fc/N8rKyuvfxP/9R8b/7WrYd4xUUd3TAgcpN334r+SN8XhJJjlYW8CqbikkwNLe0m+GDAf
# DATA NV5mT2yxf0IYKf7qEWGYffEvPj5sLjMy9jEc16mx+LVuSyV2KxnOe6bUVLK84Fle7gFgRW9yTgbcqgX5bMe4F+KDpbjy4yE40EP0
# DATA NFxk3pM+7eTRbqoVY8OhSNpdi0WNbGTFyTeqK6tNhSt9NBwDgqqGAcIgdO3RSmndDDgEha/qWZuSWIqf9FImAKmZEYZxDXbr9zf3
# DATA 9nffjW18JxPZieo96Q8PC/FNie1qeSZLj5BAw/M0bngMWIKaHTwu24Nkk6jVCSxwnrS596H99e3dDT8hM9SUCUWr1sx3xCR3+cDS
# DATA GdC4C2oc8Ei70kgne/U8MKFBUdaICPExd02a2SFlmGxoNuiuN9JgRnFyBX7SftwtB+2hBNcBBQFon7dYsIOPBHuCPEFNtHPD9m8P
# DATA CK8LrjIXecaoBfaXGmj2VYBzQwx6P0EIKQPrFSkYAgGgMkPSx6Jm3iKbcMlOYaFY0ithGEuTpve3twG+8l0k6j3bLYrqkHG7fB21
# DATA McjwCG13yuhjrl2sh8cR+ZCS3v8MbQPMvWUYirjwdZ+2jyTFyqR1xIYdQPCsjaCIvuU4lyE7Mp+HeBuHGV4YbafvEhss1CgdoA7d
# DATA /EwI67TuWJcpyRtYaQ97yaje2lFes6ZLQcnYcHHxwuNf+HIwOsNQ+vc6iWG9sIwKKRYMGf9QtAMUBoKSE0q9cVeGMwfy2LfLxxA0
# DATA /Gx5pXR39SIOOyZCTXlZ+Pr21v7a5lZ9FzA761v72/ZBogh5HiPKTegAufCL6SE9nb7gi/kYPiFsN70AiykcD4NBe8PFzIIh/biK
# DATA FZnRxDwhJRd+VCzKG8isLK5lxFukWDn06ThHsEwgLAa89GlCDRWKjCMwCFXro4ylyBXjE4QHMqqsQG47QQx+XFJDVdc0Yzgdw0FA
# DATA ISL1IMUcQM/mvHOP/POIXMtUwHgcQpMLjpGdGFM8nhdCcDboYcJeAPCHxfzkIggsqDdtQOUftvyYKVOc2OQAjrWfQyUbjYdT44nD
# DATA RmWhCY5SopE2yOBwE9vhoaZEKwadrGmmUsbhpRJNNWB6R5uCdMA8OwBkkmQNPVW8RhnXAS5z2h4mFZkLNR6YSmAfghDzsrDk3Z4U
# DATA illYiXlTphRCOVPMWFOaGfK9h8de+eWlpaViMRs+MXuCtn8gjpBwruSQ92+O3MTFnCDvxOwathzYtFwNOUxXCAToEHbhShlUxcLM
# DATA ZMm51LMhGWZh4UH9/to6yZaU5nzvKz7/8h6BEkOB7R0YqItiqgWkwENJyS6nM7vmOK38mZAAwdPRCC/LMzqR1lPaCqk9tAFrZ/Z0
# DATA 3nDTosKiOOkayprWuCvEPrgrSNeIqnRHlE4T2R54RV+613gByj9sBkRBeuC/4zumbLwY7QXmZDwzs9rSrh0GHEJGprocEc5KgdUy
# DATA jXmEGS0lCg5v1vAyZhiG4amTlhYtBwKPi8qUU5DWYDo6yEmlKrZDnYp+opxAAXWk5VFFucfVy15QvuLLyVUuJtd9KXFD4Y+1v44l
# DATA zBsbhXzWTJ+ezY6BYZUG/BSYIlFVDowBm5z1t1ecXoThebQs4DvozOqe2gPUcq9j4nHpX4v5ItWDPD6f79kVItJNDuooJvGwsPdn
# DATA iowPc+xsyjxdmXXj8G4bc9w08t8yLD/vhp+PZs7bh3/zgDk1vjr8jPIK0G0iDLh9lauE4R2utIzjwszLhXPvzHG1eMlrxZWuFHmv
# DATA EzmvEtd3jci8HFzDHWP++0WK358mj4WcN5H8t5AASoiJJKGvHJj/wtVNa0cu8aNgpWmCO/i+dTvJuhLHUJU5Q668uF4Ii5KaXtll
# DATA jWpB8lnXFclUrK0fUkuCq+6+Ka1pzVQuuc/BGWH5RPpDYf7RLPECqenh5v3dtf3N7a3W3vaj3fV6bAXaSu8kDj8aEcSNZupibXV5
# DATA euSul8ntR5Bmg2ChLKMlnm5Qudajc0nbLMgPPUp/pZaDa6dMAG4nlf7t4ebew7X99Xd8CyLo1rl9wZeRuOmAkS5XtDqECJt/9d0H
# DATA JWPpoY2aB8kCLch7IrrasfVFto060JY2zVhYR35GN3rJTI2eIgitoBSEq5RHaKVb7YZNTzNWnZSXic5h4I6l6sk4jgUqu86ZuwES
# DATA t5ERub5b34jTcUvzXJpcJJw8s7ZX3/3+ptqFr6JAkUTi/EezV5mQoaTli07zBOLgxBREh+PhkwSV16PpJKkseJJNIxC5dDO0cZpe
# DATA OsmQhnV2ZuormPBdgSDlrJJaGPFA5sxjgOaWkMmBCGhL+EiraSAexkVTjyQnsq3OuNfg/YQ9ZcFKfifIFnMDcK6ABV9SScMVMSa5
# DATA 5uSMdV3rATSPvjTN44H7immdsyhy7eG9zfuPth/t0ZLsr+3er+/H8+UINMauEwUuyUB4j3c5ubZQcKAqYgzRqwZC9JQngLYi8SO8
# DATA +10oH5kpCMJCFOD2BtOzQ6XOQIs18pGIgdEYgw1af1PBikhE8FF3DDgKCWIKIeIYbkqMYgONkTJbg8cRZttWIjn2gNvOrZX4T6KM
# DATA sCyB16GNMLaVZ1c0GmMmnysgDGbIBGWrCFlVAmpPjkZGKVi1Q8iXOTjRsL07YvnE/Rv3Fiwu9IgLQaf4Y8LQwZZhTjRW0gXA+0t3
# DATA OgOcElo0IUA5u0hTAn72jo+7qJ7Z3NG1n0HAJYB1Rm3sZyXawhNCiHNAx+2B4a4IOUK7AFcYZBKODOnsb6198bb3TFQ8QwOR3sAs
# DATA 9YEUSK3bBXMRPiMdocP4ET08a6qkLzroYmYPjVdTeRhX8Ez5PLJOQDk8OptP1+qFOmHSOz/wLO2aPxOQSukAZms9Lq5HgH412hd8
# DATA Ui0IbDBy8pF8VS4fnFePu8h6x8lpbwSItQOCO5IXrQ7jT3qWpdBpYc5q8MzQBUInR06sL994EMjwDnEUbYjnbU2GSC0GKeQ0E+hN
# DATA cQWk0YUUHE9l+2FjT8W1/qjk7+GU9GkJ7Wvkp2U8GY4dW6Xqyytz2pfcqhw5WyOCp4OMpngWFotZvC4oiDLDlNRdhOzCV/CuI8oL
# DATA QO7PAsbnhzbMjp/ZzMwqQRRMj83oUHpUoD+UHZV6ZeZKtmOS8vgTA2QP8mnIG0XevqZv4kuIe3oUUsyTjnCG6655RklJxF/LrDB7
# DATA 9x7nor8w0CS1krFtc1pBXsrUxo1eIcqfQGbYAk5XKdOp07UMSQ9z/3D1Lz3eJd1LUyqlWXjubSE/zJz8ag3XV+PSldIHeiXUsBbD
# DATA pHNECU2yAV/eWUe+9BI1nM0844aGYrCI1UaJ4XqC2DOGhOu9hKo1w8kzHVkBU+vqgvwYPERk5mN79HzmBHs0++SZ6U+Sy4tEj7Kk
# DATA OhRPB+3H7V6/fUggK3GaPvparpPpamrqFyZPpA7GHJwtHh0Oh33TP11dSTLqo+jlKo2zURUXvKbjv4616m7qn7Kq1f4/qWR/EQBJ
# DATA VbfoduecIWEUyPKKxDQBsAbOuYtHxNlQ8LvhoHeEWbm5PEF2nQKgpVfoO6qKEIhWeLvMvVVsP3/7duh49u920cCrf/c3TFFLG2Nd
# DATA GgjJRq7w3s/YmVCbg1YShMZPGZJVj98Pe99ndMNG7shixxoLVEJhZKpX1zbeVT5CfKpaCmwVTq511jrCXAt3iHNgwmt3jUeSm/WH
# DATA 4jqdX1+9vVMna4itts6nZ9doD1aPZW9TekQBy1mSCaA+2MKJI5E07QYxCJ/ak8gQ2ChWIA57FG+Wl5YU4sTRsD8cB6o17cQGyWX1
# DATA VfWCwSoUukWgj3LBpM6n6Ita/my+UuMVNwUtyZUkVamgC/OUNlR9E3FjIU0faPDk6ipwUzTaTiAUBdAVexNRjtWBAEUFJsTuCDQ+
# DATA mLlUKvtmyQd/sRiwNvSrxjANobqaRpXAlUsWnmlnYTMHaAv2NrfuS/hW1NwrfZ9Jiqzu2sY4RrBcddp9MBKx+AmmQUSUxHXisJak
# DATA Ekmt7uS0PTH0CrD0XCPGjAIVkEriBFRhqGeYPBmWJUHojI7S1tKWyXCQJCqMa9npnCNUc6quAO5K67IYiSqiVy2COKsBCKb4LZby
# DATA Kq2ANSQKZVOXcju40BAB6Ljpqgz3CfLzZ55lm1u0XWXQvUn2MhBOaP2mVQG0bRyxybxSi/1EG63mXkLF1TB6djCg3YzZeXlOvPtk
# DATA 9fbS8tLB4MLMOn42FJdSSq5Eg23wsJrUlceC/M+sucMNCYp7TlBk+sqWMFsfu/JSBYDcwici6Fjj1AREXJ5BaPANAgXkCbNrRXLn
# DATA ehe7k6NFLLeoCYRUdEAONMSimSJGUY3+DK4rNCx7CTX8MQYTC95Vk2mAoXG5Lprdqhrlkl8LkWlK4J0uhXMuoJFvwI7R1inlJGOQ
# DATA 7ZHfMpFZF2pIWpTu/KLoZMniN63LDOZGap9JbyiTcQWyd6dwsHfW9lob9Z361kZ9a1/yM6nNyQEZnZahnnLTG1GD5TDacThL/RxY
# DATA xequOgcMsQs33NRRqrhceqmqhva3zsco5AibtvuMjkXHOWBDCu49FHdOcYF7kz2W5CkZiRky/dVftTN4RCxBRGeQqYyUKwlcAwQj
# DATA bw8iYxLxHNZKY8UnoNdNvAEeK6ephpGHyFwHmHWopplajRRooJZ4MIznR1jWsD7Zr+UvPxuOOfVNG5DZhlyjczc1JDefGvAKsb3k
# DATA 8N/ut6gDbkSu0a0iWXDUd+Wh6ORRUjWqQPuUEF8d3ptVnb6vPgOqqJqxubzPdFAulLgohvbPBfuDAWpox4K1/o+HuE0lkdyQt5od
# DATA Yy5BB+qkYKAXhUG9HFzclN2RQcoSNxeThsYqg3e3xY5aLnKfWgcVq0GeX532pOsRYbA7IX8yk+9qwEOu1TPGeYse1GL708/345ve
# DATA UThnPZS+Cq8PGDLuV8gndw6KN9OtBai/mMvwuFt/uC3u7qhVWN/eentz92HdAd+wN3fVcR2n/W6f0fYbjhL0OCwHhbzDMVulh5TR
# DATA tLaykl+lbZPTXGZCULg9Ui+j+C0N4fIp58486ab0kYzrOZsyOqdZQzEdANQoL1lOMTOxijN9nj9zytYIxsqqrLGW0AKgkc59KhZy
# DATA 8bitHhRT42q5xgAp+X2H7LUgSyBhmxRu/AwGIV/IbQZnHfQeWcTsH+T6qGKv0zSsVOOMLBlcyQSuILAUhaCJWm55Dkh9Mav3A7iq
# DATA ELRDDDTMzWfhrQb3sslC5pmKGfvblS/maMWaR6ceFyA4RTQJNGGUmg7oou3FbtBlxkYv4EAiz+AVjKTKHCWPlPNNoNXBsVGn+1yF
# DATA IzFmKrbmh8bNDMkwYXOzIXNhJl2YXDOUQFO9soiALrGT0+lUHv0Gp6x6ab8UY6zKt21opDQwDi0R55TGba8pVy5XJPqSCGCmz78v
# DATA qhftdljRZOLJS693WY0RBxBC2FGQV1YZU2mh5XXTNZSyRZlRx2lrWWJOrRXKO+0kYcdRSRAMFogXniPxHWZafEd9DuIJHknjQCKW
# DATA QWfTVurkDP9kL6bW88jJ5ZdRnHdhXddsmW2Lba5WcEe+XSHjvyPTlVl0G6K/YzcUhBzHBo81nVhHDP9izQM8o4gwiL9Kej/tRn8b
# DATA 3b1z5/bdebzR61vfN2Qh7ZQKnhw9UET3C+P4R4Ew8FrBCA0oN28dVLK/F79FGU2y9HUQS1J56CEmKYfNmuWwaS6T46BpH16UMY3o
# DATA WuYDW3+0t9/ae3Rvb313cwdDhHbrj/bqPDZQh1DVgnEcDJRF7+XCYcju6YTAmPHsHJdkyex28aKWiuUjP73zf1ozTQ7VIi1jOBdd
# DATA 0K6SZWNniAkNpGleYDIn2tqdaKkwTPRuwHhRxnDRhUSH2rG3r+vzR8GvLxdFne+WmRIglzI3PiIHd6YhO9JscAeaDgSlvROsMKic
# DATA SBozRiLuyFv1dd7I//XR5q57W07rg+d8AEvTyQPWYev7585aSK8FcxZmCnxa8rv5TFy1qqrPePEKJNKyb4wp6CHBHC4XFxk51VIX
# DATA FZI559g4nvOYnCwhcHTHkxbz2hYz1sSPTCZ2UXqJZIOuNSd94j3zgMtsLvyX/SOhwQTUNHLxKA8B15lMzscjmojvU21I9AFseD9p
# DATA deA93iwb2z/YEht/o96692B7/Xv1DTFb4qQDYR1rBf95MB3jlwWXzkO5PfXvadk9UyjGpwudVk8e7u57gaKZKfzoGNSF+SAopmeI
# DATA m8sTEKUxczfTBBVL7lBUN40Uc3zAXiVnYFrtocyRdLPlQaH9NF+iqTz2vL8gG1727s6xib8Kq9bVrVRz28OyrFpfUVbCV+Espoyn
# DATA SVesovjQP38TL31GOJGMhkm6EJ9Nvw77fWgvIoeCysJ/eptPyKJ1fbbE67cOXtE6eT22ROv4v3bbl3/03rxZeBa7pjCJlD3rdEKW
# DATA 6Qs1+soFzhmzLGr5s1Ve3fZ2BbtCpqXsK8/jFXSKnJV40nSKnM9+Nb9d7GXMNbmNFn5WvQz1ux9S4RsQLHuZ/VuWAY4rV4Y1rCf/
# DATA 62nGwrkmPMXEaMDJv4Tx7GpmJJkpkFtxMi5n5t27DvvQVXPyfWNbyrAtfd0JC1MZnZmvkOhqOrY1jI6gr2P/UlA8qVQqfg+HX0jv
# DATA EFdLWXCbK+r4Q8PtPGQ78G8kCAahdKTkElsjp5Th0/NaLIFN4tnIJTnhShiXIoRJsXBdd8ZcU88hkZYhw4aRyRF1DIzYnodKe3B0
# DATA OhzPduLc2NytrwOCBfqQ1B/u7L+r4yh7Eh5gDluGZZVRUp2ElDAGI0R+BIgrGqCs2M5L9BltJeC0q2JkFOkoH9x8oTC72z80KiWS
# DATA NMLbZaxyOHDY7ktNe7XLkbr1pQ10++HapqeqRLt1fgRX0qT3+hO6J/UhdromKqgwnrS8ePIqolVDrqiM80WLmrFEDDzq38LIzxy7
# DATA 00+uuxeZKyfRF8TK/Z2gjlb9h5t7+3uxtxVJdcOsJl31QuzP0rv0jq3h+1Ruevyu6ZiacZd5YtQeH532Hnf5Zst1odttNBwcdd+U
# DATA CegNddqr0XSAwAld3WIPssa0BxyH0QVjCiWOORzDttdOvtxemkpGdWxOF2uj6lw6Go8tZIMkOE+A7ZnQEYFqroqs5SJV4DkhJ21R
# DATA XuGnljOYLp899BLBcbWG7xkzoV8+OhUvFvC9YgYGuJXKTRTho0Pr7wOK+trpZDKqLmqg9+rtJQp1CxWGZZbboDLWMMEhHZJvoS6Z
# DATA /bYAaZ7Z8btGdGIVPKsEzSdl8MscdSk4U4ipqD6pRg3LHUQ1VXQU7/EIcYFE+eN4eeX1ypL4v+XqM3h6gSEyrqaemA688cwBiyBx
# DATA qzwe9tPcS9yahicnFNj8LO6Me5iOmIyUZakDGo6k/vBZfNZ+WgbTOxRaXjojHeTTMo83vh1fuA1QzOnRaffoPaxhIuYOhhqvP9xA
# DATA 6VJQHfJU/O9xF5AUbvC668mAWVhEY6uQlRepzhvFiuA+g8K49rcy3BxToo4rw/feWqouF4uVIwRmKBSdEuInRk4QFQqJBrp+B5k8
# DATA BzbrB4K3AZcSD5ZXKBh1PGmNuuPeEDzp4pWlJL64SDtcYcYbcrHENW4msAdc7eijbaF+JoPcPSciWhZ/nSk6XneNjwO3b/xYBksw
# DATA BINKnW2pTcj+bL3xTL0henGh3oIuQfYcWCztb8hD4Ap011zZIk1Za20kHVclxeyrxZ0VvQEaBnYZeWYxAXpYXaksL1e+LUSUUW/Q
# DATA jXMwBWXwhNm5v71Rv/foPhQ+E9PXg3vb5GhUW4pxFiU/iN9Yqr6BDG919XZV/M/4uDjtjJCKZURciN/oaUKfsGooMq06HiqZsgxh
# DATA sNVF+K9+RjNTXWQ9sOW9TnMmu0AzpWuSZGHWg88uZvFkEqbKUpgSlwVXvf/VuN853Mv2L64imErBpxTHhO1GAfjrEhhe0YKsoA8X
# DATA LwHTk+oRaGrUMpWhqXr/HBrUzmyNgryc2brNoCIqt03swo1sImRRG1KO0Z4xeXmVT/pxgqBCMqlvZW18MoXduoO/FCT0HSgMWi2x
# DATA eq1W0XizIui71eZXCrGKcAeaJdTlWiNW+vSyhoEmkBZ0748JymfClx7WZGj7y3TcVXy5PB33+Re+DZQBmBxPMBCr1Nmt/CnxqiLo
# DATA heEj8CZZ5qBVZF7TpFsGvqO/UU0kG7mYB/IoDGE2NDNmplwG8hWlIQq3toMqMOkAY0iXppO97UAUo0SPyIGpCXetKbLnQ49YjrV3
# DATA ZqchpaqeYp1sVaHBkQHFBHsIDxDEUO16LH5J0KSPZfEPlE404hR8q9hgCkFKcVEm0GutMz0bJYUgwDjWSxoO/GjgmeN3k092B4kg
# DATA r1Y7Oer1GGKaZfl+Vg+7saX4RaM7FiYlm1gBdAXTz8kxF4Onr8HLSd5LTSNWLXJ6ULK1XeCLiZortz9FtRbqVceCp6deAsXPmmK+
# DATA L+BnZaGjl1KdJgODmrEWuK0zqEMCgKneXmXBXZ6R0Z4L3uzOkqFvo/lm5cgVemWwrYwOGXjBbl/g4dUb1hzSBDAJe6DnnAX+ZhBm
# DATA Zj8kd3dHL3XX87VqbBpUwrpdMXyZlSrLmEjQeMR4Xw3QPwvpUCTWjRPOgaEWzx6uPBSNzMms8PcWFp02O3k3Ynaz+gCuOqIvmC6y
# DATA m56fEc3qinXieyD6yhk6pVvF9H1C7pWU2h5i2iw/yuBhW7y4wt7Rx7MPnOTZJfxRqOmUJorGUjO7QUMESLtbGuQu/eavY7W0+OUO
# DATA VaMapa2TrNm0lEuErWyS05hbQtQVHWuh2ajVwi61WrAPWy3uEaxx0jsZTBFYsQAf2/3K3ub9/fruw1Kkv7/zaMdMNE/P6U+BKihF
# DATA nIrlZkvcxM61rsX3fyHZe+HKzp8kLuydJ4JW69CKduUEDcvwcXc07h73nmb4f9pQvVaaXgVqmCsxZqB74iqcYEZ0F+05XaoRPbr8
# DATA 5+jyzy9+dvnJ5e8vvxD//WP04oMXH4oHz8XXT1/8j8tPInj+4kNR7PLLy48vP7v8/MWvX/yjKAq//ya6/Ax+eY4vf375aSW6/H9F
# DATA meeiuk9ffAhvP7/8GOp/8YFVLoL/h4Y/vfzo8rko+cWLX0Lj/10U+ePl59HazmZZPP1S1AUtPX8T+vXzF/8EFYnnH4nPvxbfnose
# DATA OB1+jh0W9V/+4fJP+DJWUHFv2aTDXVtfr+/ttd5e23zAE/Jvoq4vRac+EX8/g9pyjZsb/TO+/EdRnhqNzOpe/Apn5J39/Z29sp6X
# DATA UiSKf4mj+Lmo8gv+/CvxnF77QDT46/DsPYfZi8yJcqbjxS/lAP4svn4gSsES/YuYOCoGnf1Mdd+asxe/9OYMXdZbb4u5aj2E2J57
# DATA YDDa/P7afh2n7v9LWTwcoOj37+GrXPYvYAbEQ6C85zBesrLg4KAT+MgY5NLdpSXR9f9HVitnHL8/Fx0XI/Y6LA2SuuPYUYdEv7z8
# DATA 7YtfirUlGpyHLCPsHk4aTuafuFe/xfF+Ij4u342+17uX2jEdHxDoV9rW+a348Afo589FuU9L+Cs2/zkQ5qfy+3OeRiTAagT67aS6
# DATA yD6H3afts1EfvQG9ziGFctcsZvF/UQuiV4JUfwfEY/cMG/tEzObPseEPRGGsS6wbv/o5L9fnL34FlO5WgDT6ZxzJry7/IKr5I85E
# DATA ezoZmr28SGfKkg2iC5Xm0EJ+uPxXUTMs03PBJT71GEdgp/Bi/gEpEHbiLzK2tfj4P6PL34s1+RnS9ue4Ep+JUl8I8vn08nf4C7X9
# DATA a2Bnoq7PcHkllQmu9ktRpegC/Cp+E0T5YQUOjb/55t9f3r9JX8hA519tG0vi393VVfwr/jl/V1ZWl+/KZ/z89eWVu38TLX0dEzAF
# DATA 1Zto8v/Q9b9x48Z6dzyhUOxuxE5KIIVzXllt/CbdYvdJtCstcdLRi8IkMGi7d4b3WakNlt+pItLlyWdwf5Kfh8kCxhGBNaffO4z4
# DATA MVwuZJGxqkyLlOrJufooWOgI7hcLVCFLx7JCukuXLMNWix4mpQhvNKzkFleBQZL0CzfhYlBCkFMOyz1u9/pwb2MmXYuFJPIJ8EjB
# DATA 636G/FDywp26uAgA5xU899MX/525LbBq5pUsj4GwgAfHl1BQnIwkslky3KfIbEUTH0JVotRneLQ/j11kekPgFoMvNGIeCfghwlgg
# DATA kSOkRqvBkMRlrT2awGiG0wk8JIujQrW+Y7i9II442QWOhp2sLHLODAWQtCuEcSWdGTUFtkbt3rhwOkwmDOehfypR8iBz6ZJarPwB
# DATA yftKvsn2FvE2+Kb1HlOEEF5WjSqLrK4RFRuI+Xifs161Y+zBie0I8RLFyTyiqEn8Hh8MDsYHS/FMFS1dWFDwASLhI1rKl0KkiFCY
# DATA A+ERxGkWH4XsgfeFT1/8AxADCJgf4SuCSvw80yMDSQJG5UMALC+trEY38c/MDv+7T3ssGjAFq86DCCI7L8ZWlmInSnKfmqKlkDl+
# DATA AcJl9LB3T6X62+22O+gJFSVDlx3B0nd/MgX3GHAOBxfaacKYtRLFGGwfQEMVRQAtInSxxvgJvDjFU1JNHJ6Dwr+oFtp6SsEszAfi
# DATA p3eWvo3GuMEQ/BzgE/pmdAdoUnnj7io62CCjUM3KUW2LWvb2HshokyTqYMYqxDTtJYhJAL5CE8bNf1NsE1ATiYUc/LQ7HsqsBhRc
# DATA wuVpx6qEVYdxZ9hNCN/A3DaxdIScORLYO+Kb3nz2WHIGG5uoPB6nDJIRSIwfA1sEKnJk89/BXgDaohvd82zXzeuoX/EBmAfc5YGz
# DATA omBxIT1naAuxfpNBu7a95zrX6uXXaY61su/AcA8CCZ/umXDV/QhOKWNGBTcQT57jFei5dzfJwSm/ll5wQimSJZI+kQCID2AQtOQH
# DATA /k5H5E+lgevVCNZJwjAk0eFwchrt7q3hhq2vb+ytvSkOKE6RcwYugvjr2bAz7fcQM8dgV6PpYb93BIjGHhGInwQbs+ghxG+YmQVq
# DATA GsnXxU+SnkZtSHVC5t8kqco6Jb/UDsdG516pOY1k7sp/83QR+tyA40Asw5dC9vkQhZ0PpW4MFXYhoefFz6UfJphrgxOldwta1jvk
# DATA JeDMVaXTBUGm4KUyEnVVsBgscmsybCWi4KCTFLBBmRysRsnBlpuQelISRmUwfFKQtFGZTo6KFfgmenE2KszgXSjvfRah3u2PNAt8
# DATA xQ8JfnBX/ye4rX9B6s3nL/4RVRIfvPiNnQUpcAaqIJLR+WyBy7B8pcle+li9mhjHy9kFU5bEEHGCOhZjqCNReEhG4dwITpf/i6YO
# DATA RabfYacSR/ZCjqJkL0PIUqoeMcEfCBr+HLUif4y9rgd8gkNewMYLnh8wzBnQdSGGHFlHp+LEqYy6Z2Q/6j2GhJ3wlQWUfkfnozLd
# DATA P7AWw3pCeShlq4vwswV7Mlee4sv/H5Vdn+Dh+okl6IEAaMuzpkjozql4/U94uVGzinKiIc+KAUqE9JEln1Gv/ajhgNnExgcEAVJM
# DATA 0E/FnsdJIs7gjLk9GZ71jrgtd+JUPZYthM0f+ZsVQ3PDTrNWyUAsxLqSlKi5kQxk4yxWNumlh5J6wx4543Sj0OzC6JMky8tkSDLx
# DATA KaEKQlIkvqCLfQL6zhHs8RpG35HrPMIQH/ee1uLKpJ+U48BqIlzyMKkcd4DzF8xG4ieHMRqWBEvvts/crFnwjA2X3sCMEsf9aXLq
# DATA hAFCe8n54Kggy4gxDIYFI5p7mCiffFp0DHKnfQmRin1jCMjdUGJMXSvm0Qo2LymcdSenw06JcRAcBD4zRTkVsKLLZCZy40YIT/xL
# DATA 4d3bb6wGfgZ+Fv2XaGm49PrrWTx2Y2vP7HNV8AJxlP9eGTuMqx9w082tTcU4IrQRSFsJsoW74k7lYI6ZqqQKIa2wq6GGFJMYauar
# DATA xDrgpB+cFOJGZ5A0DwbxLRym4Z0h16vbx4zUkARDua2Kd5SPXnd81ptQ6H3hGfzSOuoPp53jfhtM+qMeWb1jBAygdSMvBFWIE/7Q
# DATA uydHQ3qN31JLl/KqTAFB/aSEE24numec5CjQORADjUQU5miMapU8ZLQEkp8qbSTbfozuKGJGgcXxlzF/Ufk7qJIKJpyYlV/i8p+B
# DATA OJThlqhIHBcv/oEE+M/R0Ivnz2/ZAPIFX+gEDZaV+uw5WTKhSOwgw5lwf3KsDM+TW6T4FyTpTy7/IBoDi9UH2gD3czzwjM1gtc/s
# DATA 7iohRBbbpdogRLfy42FvUDiOn713Afbzx+ClT64oJWv6ZXaPCsIqYu5d5jXgbG5IbUhBpUiynRyCYEgJZ1MxWMFs50dsxQgANRKD
# DATA jmMDGrJy66DcvPVd/aRigkc2n62UIHEo1jZbfElT2dKm0Tz9VHAG9G+OOUCCehvfwr+3YoyFQKqXAzHTxOJq9xONDmqfubpyr7j8
# DATA uPi4PV7s9w51KuBF8XjRkgvTChmyoswTpLgoNX1LrtQtDACJb4nXbsV+HIgdRmbkHXK1HcbYRM0JqaPza08cH7HoVg1Zyi3gYkTd
# DATA WG0xb3fLMxMnGU5M5l3DDJKRbvG0R+A2N5apfsRGwNp1ir4ACes8Ku2js265QcTbbCjEU4AK4gpn8xqHaAXXQZeHP8E98UNkdn+y
# DATA mB33icQC6qwfX6412lgiU6M9x2ZSPBCtzx/jFfXTaG39YV2pexM0eovDbNQ9EhdEsYikM3naPdrDpDY/mQ7BvzECnUkHfR2PJqSb
# DATA SU67/b78nfQnQhBsj+gUw4HoGMmDA6ChA/EvNiInb9DDG+az1+DZa69xDw36oORU3GH+GxcXJS3cimUQoZ0gNW48GvQmQtbYMCIh
# DATA dru2IW3/wZ55Rz4YrB0LWabGEV/lIYiIXfawizhcmls7GPygDadFsCzyJqszHJIj+rMPgQRCSEpOh6Lco4ft5L3akpDuDgZq9ms3
# DATA BKOjOb0V3zgAJREfVHdXV68wQbh5ck2PnBhjUsS+EpPW7sOYGvtQk3hre7DeFnJ4pz2u3SyL/4uWbpeW71SXlqrAp6yh7wrCEufm
# DATA T7udjW6/fb7XPardvguldkApn8BloDYRZyzWv0mWzSbNbrdz77yGnU/UxDpzEQiNuVJUTK6AGIklQZEsI1TpmXKGAjrA+AvANyH1
# DATA 3uRUxWqOpSRr+Ko2jFAOUystvrLe0PJlpVMdA1ko05sVJpIwVKCKGoOPOGgz18XIjwK5paxx/o9SpuXgyZrMrOyXtDj/dIyT4r4F
# DATA SqtROLTEcUdVE264MbvarnZFWpfbFUvf1a6gxqttR3JDn0wfWM9deXRuOU1LVd3sZkxX9fnaNEjIaNq4gbYrUhgUNfMttF0xRehw
# DATA xU54Kgma5khY1DTrv/IwiLyrVmJemDd1aIuPdBKGHIUZTNKAtiYX5wrBKvp3xRSS4X1nS6KvRt/rdkdoqZT4RZE8ivHGDTm9B0f9
# DATA KaCdR+CZcTicxEnUBzQCvpAkFT9LeiOe9GUQKW/LqjGZ1m6mYE8elGkMr2ihoMhb3ioL+9IsY6fLpIOAp8kCoQwrm0jQNZIwT/pJ
# DATA IJ87yy/gp0SAbcZIUHaxfoU+hzCegjILmRe+fPEPdH188T/JMQMvmGichwumOJmdFEDkhi6abFidaRbfNH+CnjRzuJHP8O4Ou1fD
# DATA 0e15WluKkSt5X4P1/ccEWIIJXFlFRiKZePlxD64rBj/QKQclAkk36g9PKo7Lfnz5r4Zji5jRqrhAGX6NCMmnc492qe965KzbjU2X
# DATA GHZYRBebza3NknaoEP/P5naI2IWB1IxUaulOl8v/J7ooTo+ftE6m7XHnK/QCzPb/W165c3fF9v9bXrq9vPSN/9/X5P+33wXbdnvc
# DATA 6wPgQwKGFsgbyjhEj97+gZBiMZsuH0cl0r/3BpR0FiwRY0owfZ7lAnh8NJj05/D3S06nk556geJl5vMA5O+AXSQVXOiwQxFeM/zm
# DATA yO0v7B0nDn/HUW71TrbXRXfwuPbs5s1hIpMEiPP1wXpr7QG6zK8bCt+Zfna75NFonGPgI/YxWTVffAC3bR0B8am0uWE4hvjvb+Ch
# DATA eEUs65tRgJ8eC6HrCeBUXX4EPjIYT/DzF7+OZ/rwiTlrGcehzAciIQhPe2imNCZ5B203FrqWjfTL1mt4s/KkLRi0nOw7q0t5ADXp
# DATA zQkoqwfQo2J6QoFAI8tLHsy+0fl9KlV/OrLR6nRl7/X6fRdIUreSZU6zDWl0y9QKJmnHSdVO+/SRrZ8GUyxaXz9EHTqQw+cqQEiQ
# DATA ibZwv4QlTxwzQUseGNXI/G3WjyPOZ+376zL2jbuHw+GkJdlpQUxbiVVkRxNxPRKbTEg0w76QZGqscvFUv2WYa1kDSEDTQW9SS1XQ
# DATA eC8iPqxWZWnKo3avhfY+s/wwclIgt5/LveKsPX4PNev0EqG+EFhGzJrHfUTLE9NdRgevHw8PxQYXgwZsvtHwiXipP0wSmL5+772u
# DATA VFSKu9hk3B4kPTj28GLpah7FLL682pE5ASxdKU1FhguFm9A5vUU3xKxJHSL0R6kKTYVYBHkqOj3Kyjo5raMfRU2m96AZLFJaq4NB
# DATA qt7QrtHUHAKoHM+KqORGxDlzxVnYPux3DS3jzjCZ1BanyXjxsDdYHJ9F5ePI64bVTJqKDhGhylO4ABlqOkNbiR7xxoaKKYW6IHu4
# DATA 6kuVmFeKuhzTXqpgnnNrnaiXkDYChSbZqvTn4aOMgnyrTJwzWAEK5d2OPCBLEQUti65xGEJXTJ+4h/O3J6e9o9MayUwV/FKSUpmZ
# DATA OEy8TsiCmH2KpCE+SrE28aP8BCCM9plOOMHHT0QhbKEQiy+2mUE88E5wrtA+6tmhuUZzjXxOIuU0fX88/KGCrnwJHAeUiGSaQF5x
# DATA mnLLQpHRLvczo8ZAfSHe9u8hkYodn77kaOSP2UdK8LQ3pfRshOP9mWKBL7/gOZS2EDW9/KAs5sgqIojSLSQe2SshK2MNiSo1Y1gc
# DATA 4ehwbeko/REOi0RL9RAcN93AYpoL5fjhD6TTS9rjsxbwX/CgYFJForPPwGLoEGTIarEZI9S0BY6+IHYps/41wWNk/TKVHMgWoHMD
# DATA FYYUgivRWgRynOBgEiV1DKir6McLqop+1GMHfINldFzI26Nhv88AS+UynsbYN+Lt5bJgP0RzNcSF1IxO/IYnDKQVGQnqOa+tHR1N
# DATA x+0jtF0sg7aMNo7ORi45VbMYTJ0hd5rxAiyE8cas/ePJNoZGEzsr7n1nYr6enHYHDDbPwWPtXt/QXIY7Y/feNKlmcImcuziN5PW2
# DATA Rbdw9kL+mdi8n0L460c2bV9+8mZE/kno0/xHaYFNFWGQH/AP8uGXUAWYScEpGj0gLTBatTMKRXu+zCOJscNwDwBCnbLpfOUYbTmR
# DATA yILvMi3FcIcQF+ya6tFuHWCuN+q7ucC/uBoaUlLhr43lalNhUcln1eUmqF0BZT9ukh7R/N1kmbJWZpkULMbVLDUds/ks0Vc7vT2/
# DATA /C06uAMV+Zbxz5SWv+i58cWLYtkdAR18CCr94dF73r0MHOERwmTAN0jxbbu1vltf24/epy+7Gz/YlZ+3tt/efvBg+weWpELo/UJs
# DATA HE9HAIUj8UmOx3B7cRxbESvfAT/Z3No3sU+ysVB8PBSZBkC/0dq8v+Uqbb/XPT8cCvFoU/a0UMyGZJmrV2GEFmNW2PA9+1oKy2TM
# DATA GSjAxG1TPCzAf0r8BIBVWvUfZmimPVlQA5K9vIXBm8wMsJhYCTEo4Ij/YTjrm+n870tEQ3jxDxhxQ7wyrI2KbbOHuZ0Mw8d89owM
# DATA sJuwycFsVRkdTNsFBvP+E6rVfpmqQwsMUEoU8V+ajYES1ZTbJ+CK+BWZADL1/8tLd+6u3nb1/68vfRP//7X8e/UVdfGGDOSj88np
# DATA cHB74caNGw84dTtkAiIqkU5qFdgnnOqd0rhjhgOEg4O8BuPh9OQUJUIlNec2DJy2EzAIqK9n7SOyFADwC+ox4MihH0HvC8gsuxAT
# DATA nEzeEayxfx3wAkKEVJ/B1WpCzaYbH4BnWNYGbGw67ou2KmPqnWyTO1uCn+HgWFAdIN5jtKIdHhCbOPgLY54vUHZyNKizvb6Frv5C
# DATA kjNyJCysP9iEGxOueR8WmFQuUsKIF9a3t/aFIFbfBayt/d3tB1jcFkNAmToe9uOFvfru9zfX6/YdjEHqkGKUGnHh0dbmfmt3e3tf
# DATA yzYhZ7GFnUe7kMIDEpGm1Fl+vCxa3l+7X9/DECnUYnB2l87wyQAVORgpRUkmGYaWsl7EnNrznF8AZ47eQCwlg9b2juUvR4KcB+KF
# DATA 4sLDtR+2Hmzfb917dx+bNMLmldqWUkiNhydirhPOjjOWKy0ICjAUEc2+FHUf6/AYsSt2IHwyOY0OwcQm9pGYhxGVSUqc3UPKpVKM
# DATA TvCa3H4SMRnKSHDYY3R/I4qrgVKz1YOMj/iAlVF05bYTbFh5VNHDBbaPQszmFV9ktYmRTpC1M+zCIdqTWcxlJ6T+QRdKU9gY9Z10
# DATA ZSA0L7SoBedEJ/XhHFq06oQjD1fMbsfX3DxCuvGz+9zfre/t2WK3M2DKkSLXFVUKclxOzs3BENRiGAEK/ykE7t+yGmuGtdWAJR9A
# DATA Pt8aTt4GcnCiyYwKnsU4S+ifQ5k18C+qU7udNcD4Fj2CGzVSEiCpI0g6Q7kkBpS82CePe0PUxckGGlx7U6EXwEuCWYgt1cU0NMCD
# DATA BKEmUhsCwIHk1SQIFsyH2hcKNt4TIV8mCqmA1rQCBuSnBWwJImitp7JTRX/0DWMUzYYsCK5PZ+2nhaUSLkXZHYuemWbRq7JCnIX6
# DATA UuMZtV+riVrpRdzGuIbglAYhCgdPl5bKB0+Xjw+evn4sPnz7uMkp07BsUdxBV5aaC/YgeGGg34XA01tR41nc1uuINQGMPjERKii+
# DATA 49+LZrFRXlmtum1wFsI1yjIvKloIZe7DnIb8TsinlWpxuRv5d1UdhuPzAtsxHst5mtpwqtfgfpm9QR2eZ2xU+4ah7hSmh5X0piqm
# DATA 9zG805FsxXOHip39pLQXo36Xo630hI1OESadvT+5SMwTDKc8JehWHbFZr89VPSs3ZBsA3/BMFs+HrBiaaC5xM8eijkBuPzikuUpr
# DATA U7r+e4DVSkxdcG79Nt7W5WOatwbOW7UZTNOopwDdUQq83ZPpWUFV2sAKm5l1C+ZQmMkjin6qUXTOUJ2oRUvVoMuHu1acCayPJkWw
# DATA vCifuU4vGfXb51EbI+rakJshurEUMdjAjYrrf5BNsoZXoJfKVoiqBinrw8MjUHmQbMJcQd4mJOtb0bL8YV1MPfCdfndQoHkNZfBA
# DATA 0t2bYEYNqywnrmPyxws2NuGmdeqOj4i/LS8tBd4hAqDO3cQyi2YrbpcS41g0tox+TOk3JLOshlmoU2m33x4lkOIEV0u8ZFFlwWjn
# DATA WJBDckoNkTz0BIgw2BM8voreCCAi/Aw6siupy2hXPjKPe/9IuRDs/KgvSMGShwwnS6ksFsRCjF8ifPSHJ8z02dOBz1zImQqpigIZ
# DATA OSVXwZQXfk7IvNGVmwN0vFcIXqI6XUuOZGzzpV9jGdBMN6PC7487YfXqD3a3tx68K3WqlrK1/sP1B5nKVg+hQIliwCf9LJlVl7Gq
# DATA 8hCUC52HW4IVfeYulV68CsEVybBL9dhKMEp+v/oXCh4PAA7IMlYC3TRUBDEjR31IYXzccf2gDC6lVavHHY7r9+myhdRdoAsQ360g
# DATA zmOig0D5ckTSTiFugIxAefUm42M8wePX3i2/dlZ+rbP/2jvV1x5WX9v7+5hc+yonZ3TGoxjRRK8EuodAyiz4Rk2Rl0SsImrj6eS4
# DATA /AZEo8LIk1rMbh5SBuE+Sc8jf1iMxsSU1jX2p000uahybWenvrXhkmKqg5WabtCoUk+rrgN8yvzHDEFNtiGJK66U05BHS3l20I/F
# DATA vDWLGziESQLiHlyZsinMYGKUd06iW3msTG6L1CnGyUnlhMwAv96Z4g0CP1l8lvlV9tSY4izNkFSaGKNDdzdt8bkmzm7dw0Gj8mhr
# DATA 7ftiGtbuPajHqSxY9sVfmlmmr90NcxdIutfftxDTPp+j4VjCimDQk73KZ4IHMAQS+g0CZgaVC/gNOk4olb3W5t5u/X5BViKxNlKj
# DATA WHLMor4BTAdHbbpomPUz1Iel2LKNctT7pNt9Two03vtl+31niKCeqsl64LZRsEsHaDTVgJM9YgoGxhcVhoMct1kT9Ef8F4zJE3R6
# DATA Kxwiz26s0IVFlWhUodhYSG0dLgICMBUC12+uh8HD0ll9Rm+6gw7fZGCSIdtsYRyX4R8wakA0iJo3GZQ++l79XfwpJs9zPc+H3ZPe
# DATA YJBS0b36/c2t3FUBegH1CY58BPTQtYPyDX8kTwshF3xH/yqfOfTKExU3dusba+v79Y3I6EMTz2BRosH1ArZTkdUX4vojeFSiMa2s
# DATA Pc+/SkAo/x5rGbTo9tqgPCby+j2vAkBdn8zcy7XomWyRMneWFGfkvKzyayDVHos5lIXQ4Knykbz0g1YZmsLcifLHykl/eFiIb0ql
# DATA RqN6dxX0RVhIlQq2nAgJxXv79oqGDqMmQfzkxjO0CQjiYqsS8B2P1RlmVnyHrjyGGI/HeoDfGfMNbiRk1sAqGsbrzWLx2i/KMBf6
# DATA DDKk8V43a0qCB1IoYfKVjqeXOaLSTp3U8yrjGGJ8jklvMO0uBAJdjBTW6fw/J/s0b0eEloq0WQHmDPciwe1+dJDcLLxV7T4F49hB
# DATA cqv4VoEhYVpNAz2mebMoCtagcOVm8Vt21mow1lQeFqthnY/mrMR93gc6eSJI/X3kK++zlPe+Dox8HzCW3nqve/4+HJmgJIOY5feT
# DATA dn/yfidB6AAYTGO5iS1vpsyy3GJUeKVpeLxhiu6DGwdxXAy+KjoOChGsoRj9bS1araYGKDk8ld5x95QnSHobhqpBFJEhaDMKz6j/
# DATA iP6En+An5u4BvkBsAA8gp+sXiBlZE09LEumFbvTGXqTzBv4on3pqq2QcQk0Zg8LHuFThF97qnRUL7enkVGzxn6IqURBKo1prEnEd
# DATA CgLojt8XC9k7KgKNHewBJs04Plg26jYPVbeFmNsQlTVuCJ711sGhRZzi+V59fbe+//7O2t7eD7Z3N97HdC/v87HZekucm++LAhv1
# DATA rf3NtQfvr+1s0rO1R/vvbO9u/v0apEUqupVyY2owxcaPDsYHg+atOJ5vALOFisZBcrDXvPmWaHWWKPP+t4pxKVU4yOrGwWH3/O+M
# DATA QZoQUGnfD2ObBrLqLwAsj3i9yX9FHbcq5ebN6uIiTF2y+N1q81aVPjVvfdebw+9m9/7p8uFBo7FUfqt5sxGVF8V/v1v+b9Ja5L0n
# DATA Ib2OTtvj9hEEWCMwj/om9hOWBAWp+RDiIyYxyG2CSem3cTPdXonIx9H64ZVatLzyepbIqgS6Db4uRpyzM6Go73YyIST3SrR/2lUK
# DATA W0t1R5pK8BwhrHZ0q6gADB/Lg7aWWt78xFVYfqTMvRPSDcMbADkiOwuP5OcLvtz2AbF30lKOKC32UyloC/wuGcGjs+kEvI+jB/gK
# DATA YtCXoJ8DwY4m2GHwniAnAfG1PSHg+WjSPjFM76Nh0uOrso72JJFnt/5wa20dUk7t1ne29zb3t3ffpbzAk8lZe7CoUG/Kqruu/SwV
# DATA G03Q+aLzHWhTdSefUXy3/qC+tldX0Z7SrMdOKwWteIplIiZx0lVOhFQyPQSX2kVscfGZbvhiUXoGLdJavKXcOlroulF75nrpXxhO
# DATA 8IRTltSexWtHcA6BWgQcOCAgBfBRHw863PwtlGhLkLld1FteZwNhFQTy8hE8iwMxuvEjQYXltRPOi62XwLxHxBf0puH4yd47BeXk
# DATA YaTMACFs3E1Gw0HS9W6g/JxkopU7d9mTBK6Yaq3h+BPFwSquS1xpAXHmbTQTqNgkKuMYVrl1AfXyKhQjtgKOEathVI/2CSq1NCUX
# DATA nFZFCT762VfEIfPHBx3B0+V/gE+2T5xozbHdZmfcPgZbSy/B+jC1pldoJE50mZraKnmVgXNeBxgLeKFbYV/8jBmSLEniTTVlJUyB
# DATA KDwr1qSIIxf/Ft8S02PWPGMQ36/v7gmpQSnfxnjvnkwF6y6ctUeAqMr1SdBzyOSlUZIG5wV4Ceh0efX11Tdu3119nSwZ8FScRFjl
# DATA VfrCc0dduhUVlkpFsQ8Kq1EZdwfVq8NmLXeaaqbFJnztCvp0oyZ8nAIozBo/DhDG7QzYuXesXYy40hJVN9c07O1DIkKmKpb/jd1r
# DATA IfKHiSb/5jXb4gnHOnha2ZNiLkoFpTTy80ePNjf4VRQv8GPOnfVfH9X39tP7lYhHI9MNpSUj5s/EqSO/cZJbBQVcneH9xg4QASew
# DATA BQN3W3y3TWRizFm6p/wK8Udbe2tv11s7a/vvxFaP8tk1ZWHPqul79ek5U5SkJ8uAZqVnqD120bB0+XRALINIVFUlVFO5lkyjIfW5
# DATA sdR0lH4ULIpmOTM9uHqjSHx9bWenRVcpFKtDGF/g6VyLaCQMn2Xqk5SixhqbEUIBeghb5foj3WoNrhDHgPD57O7qhdQ0sIbBH5JU
# DATA BCBMLuUBMgBkmY1QadC73l7JJKKHm3t7m1v35QTwqQxaCsB8PWsfVQbdJ1ydgv8tRex1W5Lu15XktC0kD5TGOr0TEP2KAd+xdLov
# DATA CfGdlK5Vav7CQfGWFQFNFcyNW/TyGPAKGVJfYiIIsouxQgZvSMBBcA/EUG29cuC8gqhj7MguOAljAhbix8P+9KwLjsANy0VQeUc2
# DATA 8HVSReEnSN5ENfaOg8qVgrEFsCQzZ8rjBA+kjISgiej65TlgA4vJW7tSoPhu3LKz8iCvxkUhlaw0i01D06O2oVi98xFcvOLD3sCE
# DATA eCRAOGY2RQ34WPWbZPfqFsQJiN+BVV0shLwXTC8DOCoasiPNUPSmRe/cVOvh9qOtfWj47Qeb6/uBZGhcvWO4w9WTei/ZaojS7aNF
# DATA IgIbDcgpQb276SWt8lOkJVBPeRF2EPv0VUkuBZ92dBEUq9LrIBwBO1lW0Zw7b94nXjpOGC4riWLUxPLXCx/wFQB3u50WH6R4MHSm
# DATA Z6OkIO3RxVRUCw7YLszAfAUlgbjiA2FDruKoQPwF9QbSrVOiW7hYuA4ghQ94m/RAMWFi3KoAGA5+icr30PRuDI2iK0LjQkcQiojF
# DATA l8zZgZ9Qx+F1CsA7oOnhoMyeCQcDfoawtDYcb36sixDp6siLxYgDNkocfO4urZc6UmML+FAZJcKPMESQ7NcVhkZcLg+GT8QH7s3c
# DATA NY1pplJrkJcCBEgREizo5CfnLDAakouhAQIAXMA86wPHOld5TwUvxEPtTUl3ENPZ7kQTwI6hY7XbFkc2TrfSAaWKmCrxQPrBmZGG
# DATA wBI1pWz6UgKmxNaktgKMSsdlaOnRBHvNFMzkM55xcQ50TbkxS1zjjt1eib5TswWgWrS69O27CrP8VNsUWDdKOMYHY4TYQX0QuOfH
# DATA zeJfkNwkUzb4MpLy0USNVFXFZLdaPbFjWy3Rhf4x2ZbNiGXxsJJOdqqIvuLoN8x7jmoORS5sy3eEN+4RZp3uuWdU1n7c5X57qglr
# DATA WrLq43ed+AQdsk760o7fZzRo19xeuxZ3zifveLv3ZGgXQ8+CEABe2hThxIb/SNnNqZRgrbI3YfgJi/C2tvdbm1viIv4AvMF001JN
# DATA RDU3Yv4egOnwSuhpAYcuJhippgQ3APM+PDteTOHOgTN9KOOUvGDixBLleD4AmTFi1+DpJO0DkVwWqb91Q7bElMQZoMS+fmPEwUAp
# DATA irhYXfZWViH9CBTP57oVVne4k5q62woxNIXjw6Vxw1zCk89T8VUvgNOx7FVgOrbcENUmNXwRNV2jL4u/1TWQpxM5W+lj4gij2qLl
# DATA dw0JccixAKpwHJlcJw/4B2Bx+dYGqm4IcR1DusIrxKsk6rTjgDDMUczZtIsXMBnwSBc8I/4oKut3zUCCJVA8vr6ylBKnAu9w3Bu2
# DATA WJPxk+yLURMUul/f3X20s29xJtVlHJmohWDHhQRVVf0ApHAzsYBJeGIoZlIDHq66d6A97ARUM7EDMD47QDLcNRUwZRkXRxycQmt+
# DATA YRxXfng1M9Gj0/bA556oM0YCQGQPMiGAwrh9RJg4QQ4jf0SdqcE404K5suS6nQ1wELj3aO9dz//zPBRIRd7D/jArgHh5KsS33k+7
# DATA 5g6kcRdDixGqZQP/pLl0pg/EcHUmn07yUTY3fYucDWk5iDMrWlKH3Lwnmw5VVcHF8n4hUZaMK4eQ2U/G7U43x9mezuGR4QQ5lRga
# DATA KiHM+aeBColi+KTV6SWIW2ZBLXkDgRBC2U9kF9AgkdZZeyCq65DNC4l15jh21u7XWw837++iiwkOZ3PX4gmpewC+puwA+ukrpX/2
# DATA Js99cs7ePIY6MBTDnRKf45+9tYyzN/iyZpl4cKuv6V5dc4scDoOQ7c8e2BUOLLsC59T6TsapNdf65z8xlCObK3/RQQEBdRRmr9eh
# DATA arIeY3GrWtjW+jo9K2YsojEnrt7N3pOBiG0nv0YqxaaoUgiLMROpkHVqZYR5AzBAA8DQhOY4saTssBZSvKdADLVqiypUPzD60sP2
# DATA U1CCAQ1AAVc9hy/dA+UPKuVS22OQOjhVtNhXYukUMmV1x9w+POh1YsloxSMQHdR5YmmXLEePELEVrohVZRHeDMFMXBd391sqgojl
# DATA pZof6rQQdvdUJ0tOUT1QcByX+eZTbj67fffigAuGorrmIOGULW4N2Ak0kcFQAFBrCwuwyJascEUB4dpvhHOx5isfYs6hXKzOuGD6
# DATA x1ieuyMZ/T0QA9CPMNNLE0Gtx+Ae6KilZExbISeVFt0KW0fjLkc/oUQym1lSdB4ioeiAP2O/QG4bdkPMtyF86rb7BSwlzAIa6hrU
# DATA ZFQn8b0YEEhSIwxx08i9WzOnT59cCu7bWEJD1CiGr33XLLqq2dfyq5wD3ZdmSA65Fon3pSTfa79HvJT4Fjo8lBj2MjyZHKMCEa4q
# DATA bTwBtjbWH2zqsfnpV+nElapKxLUBn9C4mbGa6A/BFdNaptWLe9JULqjPzfBJ6MhGNynpS1gmOAeHApigTm9QM97cqH9/69GDB/gL
# DATA yAVy/1G+KfU1JEK8vry0FJbBM7b1+vbDnQf1fTz57a2djx40tIyUJ3Sm9DnjqK4m4fSOTSYYJicOkCeYgNlTJMPlxWcpglxJsML9
# DATA vr1T5/0eFDiYMxmgHs0AHlCOPWZZW6aePjNTrR7G/glctFJARlA3eHfJTVyD+QBapN3kcZK63t4/PvC6p3NnccquxJ6aNiY1rM0w
# DATA 9vYSRke3LyvQhabeSXeKRsYkBOcJKt2gRZ/gAJ+nI8SgiG4FGqCn322LHgKc2eF4+CSB5MSstQDoGaCASbd/XglzyzR1SOqFP/3H
# DATA XFaWdMHNIo+AJUZMl7H01Uw3EmsXMWw9e6fk0CKDNl9um5pBqMXsNnHIaEW0Tyc/j9N0PObIQ3hHmwXnDBEtplUb1CXfvMk5L+P2
# DATA YzF4dHOoqpfYtZyda1SXtNsNF/QvsgrXTBRyQdgMGYsm5cI0+x3Jew8km3JD5cjA/MCjNrIzYyLHVqvQGwy6oaBcfI5xogx3QK7S
# DATA 0tHateEyDigClpd8EHILMMcFyYEJvRWQW4Kiu4uwrfvp4GyL1gqIKQVzQ8KF8fvWvWKmViwosMs8ZNCwELU2t1O0TPb8ZZ5u1jRb
# DATA VBfolH+74bV8ij4DWFcputkKB7jqpubuMbf/AO+X1oGmtPTS18G/e9MvLXTlLxk3cR1LgY4mpdSr+dW1zilql1nsNWzInqXLtTQU
# DATA L6XPvKKlPauDqZ2bhS54pQEoxyZadXDnkavtMux8TYH7xFb9B/Vdp6FXo+1BV2HqoqDx46EYaLsP/DiZHh/3jnro2AVxfTJGEUK0
# DATA QOsAs9IWF7jTXoKgNl4ougnUZXI8RldQeJQSZqGan4cxsVswXQ1wgTJQLovVMj7h2pupIeAvj+yVjfCV886QUm+G0l15vtKFKaRI
# DATA l66vWtvu+rMy6wmP6UqK+FRJ5OtRv6epuj2VfNgBppSqhp+ps/96VPOmVv4vRQWfS8a9ToX8DOclCDi3Cs2lhs8k4OtSvht696to
# DATA 3F29ddqJ/tJ+Z7mwyTN01r3B8TCkmeew0iy4cB2JRAhAuetITufUc8PvpgkhpF2fQXLFa1GcYy9Yez6bhK9Zcd4K2+gNtSZR2Uk1
# DATA pzoONU1axc5T1u0Q82W1OvbGPpXQDQxIv2bMdPj8pig1N2u0ASKwvb3P8TgWF9UlWBD7u+171jlp4hBgEHNrc+vt7dbbYoNzfUDZ
# DATA xdR4kkAF9a393XfNGpCwHQcuZ5noTIdF0jkcFua6/9v7087BYBCfHrmZK+Ly33TiHsrt89GLX2Jerg/gq+XBkHIvkikBaxkwE7kU
# DATA z6TcFgIA9K8sw9IdXbmqvIkRhTWIKswT8jNTY420zOpq/Bw6a7+dpqrWIAPalIj0k1IaPdM7GiagQbxAbZAwEpJyh6bXw5WDeY4U
# DATA rcc3vi8T0+hleqY+XlQ5sc0zWeGFCvEQr/Bv4Q18cTC4oUIA0vsRyiptHEzegKLv6KtQsN3iXK4+cmPCBWm3vrbxbjxPV+a6ll3h
# DATA emY52DMVqMXRrPKVml69Kzo6mSANgdaRTXlRNiAUqF9m3Yyu3Pyr0T3SKkN7lGIXcfHP2udw3cKMS+1o0AXc+BFlidF5lioLM7Wz
# DATA ip55QmthupIqGllKkoESdrG6dDb4FXHnf9bM2MqxBlnlqpCrE/LMfXL5+YtfRXSSyl5TOph8fFffYA7bQrIqGUeXYcWUAI9hbmwa
# DATA B78utpxKz+52hS0UXva5CJqxOVoPN/ceru2vvxO/zCpzYiVY5H+9/K2fLfUPmCkV0un9glIIxjMWdeZ1LY/Jc5ao55hds4W8cNWp
# DATA Oh9qN5DtxHf6yU5FVJxZvZs9x8n/YKTRcR02Z6fTyfYvCFsG7EQjEBJn5igK9voiRVy+gmEnUxv1lRrBX0WUNL56EIYMBBFGqGHv
# DATA RIfnFGM6GvYGk0q0IyYBAomjHVS0LA66E7hkB2plZQNEpw5LeL8RbURHwxHkNVOKzk6vfTIYJpPeEagwJ0M6X45kWvQrmexT7PEt
# DATA E8I+vxrU2A4zTV9X5kUe+ZNvM7dMOBz6UMoVXp/C075IZWwyadnCddKzR8uouKZFwQD8vXf39usPWztr69+DjCnSs0lcBHce7cdZ
# DATA Iw3mTTX2wDqePDv2Nhh0iAAcI/3rd7JawvmflbHVOKZkwla+9QYVVldS7/HEuQFvTiL0q/mH5JKg4DolFe9nvURMwokN/uOplFJL
# DATA qxwwg97TPcRfLJg5Liv7p5QS8eRh7+nmoGQlwKzgS8ir6FWZHgCBAVoTfDUxlTOgDQRrD+8418VFnAYDigYvRe1Oh/d7Mh2JXmEk
# DATA iHqxGHgH0Fv4dlq449kkA3Ur+CjR9wLG3HNfaEo4f2ghnFa0aOYdIHZ4JuoU1bCq0zOvWpuQEAlG/XMZSya2QAkxxJy3DoedcxtX
# DATA AwupG2fAHtEddFoSV7AApdIKEZhiIV4nCM0yAGLIjJgSUDGgpAxUYEEslhBiEdEW4rxNP+gOTiZS4gZjFozb9TfF1/XbSWj0T9Aw
# DATA TSIG1mFN+SkuXhr9mYHx2URlwgFo8YxwG/Igz4dM0QgrAKJpe9xtMVoA9oZHy/gIJigxQSSI/9xDQGK8+WALxXTLLp57SHmrS7dB
# DATA wJLmrfjt7d17mxsb9a34IoeKV94uZDZS8NG8X98nb1v8hdTMkC+W5Ig42x6uO7YCmGY0b+wLFw6RzdE+pSNIQPApxIug5KbQ/sVU
# DATA P9us3igtNlRNVlinzub19vSkm9pRic6Y0h96synhnRazccEJPxFuhytfXQRZ+pxi84h+Tp+Wrj6NRHAczTt/byiU/CVbt9yRKQr2
# DATA SrQfiDzO2bOd7b2X7VofObKiMIMJtSCBo8+5G81MEuP6CFtahXlavG1/3B4kx91xuQ6HG8UKsvqN3xaUUeklgjn2Jlo1txR9B24t
# DATA BV0GVZY2SO61ETPjfBoIiLR6eO4g7KfTl2KmO4YhwkLNEhEO52fCeKGvgAsE4p1gXDzjku12H/dQvXDxdW/ZEGFiT1+SOHHzLbaP
# DATA KJ7yr5MqV+7c/SsiSlixAIaDDg37KmhTc2qO/4cONWRfmiRGW7FC8pHuVzM/2a9c6WxIJXISC78h7/8M5G2rcb8mwjZp2rPNXAcd
# DATA p8vU1uVg1bocgOnu7e1HWxvu5eArVYtaHfo2efAoBRBsJ9O3lPQ9q+KcylIj6TFdQZfkrqMxF51hS8iDAA9n3THN34EnhAuQWkU6
# DATA 5tAy+V7zUEohAhqvKKg+JGHjeRgL0Hk5ZO10f8evhdlhy4wpuLe9/r26SeVmfZbHKHrcmMqniVRAkYtOSaphCHMdC1WD1Uqg67um
# DATA YwIrqvBP63iIyYIwwWoP/OE5uSbQUasFUkyrFcusx+MEHTnE/sPPlbXxyRRgDHfwF5VpCyykLSEDHbVaReNNyE/WavMrBe3iiM6b
# DATA O6gBZ6Bh/CbuZ8PRZFG5bErLTbAy86Q9Oh0CsnGNQI5RPNROkw6yAcKky6BTMRVliYSJZWVoSTNzGDIOMrMQKc+Lb6b93m8fdvsZ
# DATA v6OZLbsJ8AZNrwDVphm/M3pvRgnGpeROcDArl8U/UFrqnyBUFQ/T7rTHNtYlF11yD91860/hLr47pXw35FZCe1vBVkOuEKAVnVRB
# DATA NFSxQ2F1HNBCmnkD3yLzBn4UE8afcHX4M64Ef8ZZl+jo4XaJgkycSQDed5vi4Cf8zDPN33hWsxvxqNOCdLMhXN2mczXAO0JXi9ia
# DATA uq5iBR1W5bRlV2busYwaNf4EPsSvvY5emxAqPeml3aqKC3/zzb9v/n3z75t/3/z75t91//vf3ZajdwB4DwA=
# END_REMNACUST_HELPERS_V1
REMNACUST_INSTALLER_PAYLOAD_V1
if [[ $EUID == 0 ]]; then
    bash "$directory/installer.sh" "$@"
else
    sudo bash "$directory/installer.sh" "$@"
fi
