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
HELPER_BUNDLE_SHA256='e577baa02bd58edc9d1eda21a5bdaefb50372fed6d1c13a9b5525b92e0ab964b'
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
# DATA asgPfyUDYurMf6K+fgWf/vLD//nhLz78+Ye/bgBd/E9Y/+UqnsxJ5M+WeL0saYjf8/2P/U67n6v/0xp0W7+r//N9/MMCZRvkyZZ0
# DATA vI0dfyPaGrVbna2gG0TN5lY3jEZb41G81YvboyDaDgdRd9DrNVv9XmswHnSC7a1w1BuP+qNxFA6ao268gfmPG+Q03lAX9WzIfYob
# DATA 5uaeDaqmCD90OluDLZUzuWHg6A62YYQIqCEYRUEzjMb9TjSKm9uDoD9GCAfbYa/X2e5F4+agOxh14kEzbvXjUdDpj4Oot6Fuv6F+
# DATA 9VWnZSAMtjslAPTjuBV0giAOR4CTwWgriLYGcTTqt9vbIcx/1IqibtBq9VutFpayCqJ2txN0x2Ez7G9FW5ELgH3XXhkMW71BrwSI
# DATA eDAadLtBG0bZGoy243Ev6PfD7aAdd7qA7zjqtnud0RiwH4Rb21vNKNgOtzrb20F31Om2tkc5IEoKfpUB0xrAHixDSbQFSx/326Mx
# DATA LEpn0B31o37c7/S6ne4YL1mKmsG42QacdbZbgIj2GHAVR61WpzOIx2HoQsPsZziiKzbXQdLqlVLHdgcoY7vZ6cZRvx30eqNBsxtt
# DATA tTqApnY/aIXtrc540O5vjfr9IOr0YsBMt93vRtuDQWs7jDouJHTP3VCE8BpIutu9MpQ0e60OzL7dbG/hXgg6YSvox91+qz+AJemN
# DATA 4+3tbh/w0x61AdSwG4+aUdiPt5tdWC6gqxJAsjUQbPdLSSQK42Y4am/3xuE4CGHn9sLmVh9oYbA1ajYH/VGrFY/GYa/fhg0dbDW3
# DATA gFTD5mAwGg0G270wt1FAVQYQ6LhoORSw43rdEjCCTjMc9IJuF+DoNdujATCMqL0VDYIoGHeCETzrbDe3261w0BoAYnrtKIrifmsQ
# DATA DwC1gwIYi1+Mgtk6qui2uu0SGNpRb9wZjUZBv9cPm81twP643R20x2GrOe52x1u9MB4Eg+Zge3s8Ho+2g+329mCru9WBFWu2+20X
# DATA Brp9bwxazg3Y0WsgaW9v9/slkISjQb8TtDvIDgb9YDAIO7AoW9EYsL7db3daW1HYgj+9Tr+7HQbjdtjv94GMW6Mt2FRhtwSSDKyu
# DATA dWvSbW2VEWcMS9wb97dHnSgCEHrbA+CSY2TgIWyfFsC4PW4FAMSo1UPWGo+3ms1wK+7iYkbBOiiGITCzSXq5BhqgtO1SSm2BlNge
# DATA 93pxM4himCgw/q0R8M2oEzaD/qi7Hbd6PeAho6gJpLodb/UH3WY/6I1GrTCIW00XHFL4h5KUmSxv1+3bbq+MgUTbUQsYQ9iC/8H+
# DATA 7ALOu3GvG4zjfm/Q7MWtCHjreLvViwdRGEXt1la83W22tjqDdivejnKwKNN4zcbd7nfKJExzawB8sb3dGgVjWIewF4wjZCdAoFv9
# DATA zjaI09bWVm/U3eqPgDzaW61x0Bl0+r1x1Gy3W+3AhYGrlw5Jnq/DRauMSmA3dHsw7nYY9jpxuN0H1t5qxlutLuyMZrcLAj4cjLfb
# DATA MHAzbje3xp2tGPh6JxzgTXR5XmqbXeuEXRdWt5Spt1HIxjBwGPQ7IeyfsL/djQJglYN+FG/3YN/2Qb53+91guwPCrg+cL0ZGshWH
# DATA rd56QIbmHss1qAGcl5HsdrMVNONga6sVjLrdFvCzEEijB+vS2u6NwhZgBEh0tAX8BbhaEI6b/bAPKkgb+DtS8T0gRSma2OtIptcp
# DATA Y3Ct7nazB+iIRyHQbz8CMdxuAXsFYRO2W8A4gv52v9kH6EBS91vA+BDquNsatJuwj+5ZKlPAcB3P7TR7ZUQM3AM2R3vcanZjUBqB
# DATA agYo2wbR1hb8twlcthsNxgFw+HjQCqLuVm97tAXLGY4BX6NgdA9I83uEIeocvVJ5DP/XiXq93iDows7eCmJQmUZbUdzr94CYO+Oo
# DATA PQKo2r1m1OlHo2YYRr3tOAia20DfYd8FZzlZK4xhV5axldb2AIgC5C3I1lGr3QOyCcOwEyPnB8kTjrdAgwQCGXejdhyMtrdBbd7u
# DATA gEQe9ZuDTo5eVuOb4eUqWETrOC2QQ5maBvK21YEt2wthEwWtcW8LVJ4g6LdC4PnN8bg/DrdAl+/E7W4LFLpwG1TpcKvXgn3Va+Z1
# DATA EnYSbcJarNcJeqCBly0GiDaQPT0YC2QcyJygBxyjDbJ/OwDm0ekHgJX2KAQ2vwWsFSg4BlVtELXGQCJRvLWhbz4gYDb4ZickRvp6
# DATA zRfvEhU22o12q7Xh3Xk/+N2/b2X/GwX83+D+7z5oZ3n7H3S739n//7b1fz/DWhHBzFeHLhaS8Cblf7F0UDKdrkjjqPvpeEw10pie
# DATA /DDFewTvq/vL13Oqb/FiMUvVl8tfJHP1GS+6mSQj9TVJf/PiwFerZTLR9YGDBfop9Nd4Ore/c8lgzE842ds/w1svyhxmFe/58fHZ
# DATA wQkmZ1S+mf3QPzl4ebS3//r0bPjFwYtXByenwy9b30Czg6Nn1OaHPnwarmu1d7T/xfEJ3WhOrlo8IbYYbVQ/ndb+mFsOP3t99OzF
# DATA wfD0iz1gs7sV+xaQyo82at7zwxcHp5iOUslv8ArneYqqit9st0TeaV72m6Mm2JcXV4zFhu9oQ5Zuj5yoTzlZoltatrdy4duWlzNQ
# DATA Ts8tQDi3Rl6vAxaeanWM0FLiKMHfHeuYJmRJaL7TsmCU6AmJAed8t0wp/F38ZPhRe6wqNe/l3s+GJ3tfYWn5vltEgx7hgsOzdu5R
# DATA 7mRZVMXFVnUNsTJ3FIcAR9WpiCGRIXqurjgZ8eUmdSJwXaZObiuxOpV3Zds25IgvNcCManVZrrwv0nv4Jla3Le94a4vSVajWlPpP
# DATA 9dOdTev0A34/b2xe2D/VPq59WlEx0nvPOMj9BcK8BCpdnAnz9Yd4Q0KsrvOQRE0M+yzp6shqZVMdoqHci3HCR8SWqzlsXqwxjqEV
# DATA jPBK6UWsR5RkgA6s58iVY6otrlNU8+6rPqDObhpoVOnORkV37awjw4B30iR8dGxhv4K3/iKuR2k6qZpO4VdrJrpUNpAKbTpBJ0uE
# DATA XZvA+LFaRd6hIaY0VZlH1vyf+K37FuOZvplPlmOcpst4Yc4oCa/FoiMzJ8xGX+vS3pfz5DJVGTxf9pDbNuJZxNk7wJYfzDE+NLcz
# DATA lUGoForEYTKTh+c7m3iqB/u/YJDweVkJZQSrig/trCIUGc/2zvb8ilRQtDcGPtzf2//iwLflAG0Q9b3TvqO9gP3Wao85Wf96Fr+d
# DATA 870hzix9uarIrAfOi0WWrpTDRECZhfeu9Uu5kNHoGDJWMAtBgXD5ES/nAi8Pn1eZDfmfMD8S+lQQOzQqb+cgtEi5dt6UJamONiob
# DATA tfPWhWaLVBxKszud0HLPACBQoJtyMb1B8DYrwJ37XfwMw9XtXWXqJAeqeso0eJtMV9NdxeQNh3yw4Gb+aHkR/18wtum0A1YMw5yU
# DATA 1SRYUE0Hc8bfOnSO1MgDpHNY9woQX80PMmwWB1MzFl2Btys/0ymEqswE+mw5tEPCAbiCPH8EvFTrbJmm/gQzbVwqycs6fd0C18mo
# DATA LgLrkgUcHn+A0TvtQX/rMbiSjgrjy4ytc27Ysz7uHIuYxD3xrsJWLN2hLcKmjlX8TRiuomt13NF1pfDquXrr4sF99XqWreZzykZV
# DATA O0rBXan960tYhk7N5OK7y9pyqBztVo3mIOtbDclCiy4cd6u9cMeMdadkj1V6ip6qylOy33BtSeHWpwq5JIo62infkMbuBzMvV9iK
# DATA qtQ8N1VOqQB8KqeQNlaORFw9c0J08wLWGH6a3/4paPi1PxWl809Z4/wGVM6aHB19hDh0sItAUc2cgqy1sMjFKjQSEWWktsjm0DuA
# DATA nEu8Ax6mC+zBVI/5tnCrnFkXbkxOqnLHDAvmZGdy7nCp4Gr6P/adRkgHimF/SziwUJ7ZDdlq6g7v6IBMAKpuB1KYWAmP4GNMW+u4
# DATA KG4FSxZxpXhJKAO2VpeyZFI20ZGD73D1d1iE0el5XZ2JT+voImd0tlwO8LwrN3vksjFJeyxW6bHPADkcXm/jO2VpyH11VVESaRJ2
# DATA 5SJh304vuuIvWy0kKbBOkatmEH/mFnkFgZqX8av7+YDrcEE8OQzBj1Iuoob7oOKIGGE1H+1qgaMxcf955qK2xxeLr2E9Ts9FFqQv
# DATA v7TFMbXmIyu1Qr15uf8SIXfp3UJuoU15paj1JK+uZpzifaWAO+ui0zXEr6/bK5ANsC9znkOmfg+RmeLR+qWS5NtCB7iJrFdgEyhf
# DATA VJ01llrd3qBWUxq9li+OIaUQDQxr6p+ZI92ykrhHP/5YZq5g2MEx7orLr88huqA7x+8kZZrT62mxqxatqLWu5durKnB9BFW0/uko
# DATA jqKc1m8p1Tm7Uc6M52zHfAW+e4zIOuivYCPYFp0YwzhoRA6+Ct9ziebW+WDnosQgdIxA2gbrTT5HOVLDiHIhX5H599cVV10vdBTu
# DATA SqTPLxI5ic+e2sao3xWrSIasa3K18nXJPkAHbuNz+A8eX6Z9n45+vpukjc9wnQ+Pq9x3rdRyAJLKGQ7K9ZU3HERzf4TMO3CnmRXE
# DATA nlIB5cwyzUJcw2zolEwCh+fTBbuVxQ6bQZKBbWCZIobJFaQqDgIVy4/VAhuUB6Qrdh7iamcwBxBXt/lFzHKOCO6URCR3X+py4Gdg
# DATA NkqlX/1iQ0r3ai+jeaJEL2MPa4w8qZhxGrryyDff5H9+nAcCrxkvkKjgsZI/6YLCxRrhwkJ5/JZ89TQzblJjylI3dNwMtVm3K1rV
# DATA PJ1XFZ+rrePu+jWHzaurmorPtUo1i+JFmUwJAxBSdjW8h0RKulrOV3RuwBBm7QEa5ncU6d6sodxSGSAnHB8SBXmv1myc8kEjAuYs
# DATA WBzCL9WiPocNid7q/BEhVB8xYuHvOtpC3QdB0O3Cn7JjOZjdT0uO79dtBLnSxeLbmtPxb1ViZGiVLeIsqzLecAOTyo0VFQiq3aau
# DATA qC1CgwWFrtqGi/qQffag6456+bZWDb3k5+wxAfMTjkSx55AKomDjhkxdub60iy3/pog4I6bwRl5G5XkC9P12h/6LXLvZvFDdsP1C
# DATA D/AIVDC7jNE7bkuyOr7g1pO0pDl0pKDAIJrS07h+OUe5xE6h9vZeWuet1o5qZdqZWxZ0wQrtoXyiPzXQgcAFNlh/qWl2QrE7sX+c
# DATA tyslGpwik5wBo90pqO/qnr48ODk9PD5SA3Nljwb7RB/j6pNepZAYRzPUbyVmhZaLOaPOsua+lQnnYoLvDnqMEfcYVmi7ie2nikTw
# DATA Zm2qtKHOMzlVQNcssEM4RIamrIqz6t83psjhJIiR9Xssmdj2rnZFYkKN8UbuqE7zbsmdtaauW/NYFxoWfLyrFDrQTFxsvR2Ht9/d
# DATA K4Ac11ft7s7aeFXrtgecZJ3ewRCjutcJ2c9sudvWl7orniflkAsuALX+j3TxW+4C3bP29ls2CZ/atgwg69n9rKPmvEZwqhshqbXa
# DATA IuwvENkxZLbIUkz5bAyvEt/CGv6kyNsyNlXnGk2PMH/pRjYuc7SoGqisO94ozvzN22aTI12mzZo6QI8Ugeakmro4SffLJvA9V3+J
# DATA pgT2ca8np/uUgWu6AcRZ6+49VBincALcNC4L6aytv/hoNFzGs1hdduPlbl0t+hz0Qep73Q2q/KTraVBnAPW5P/swYMkZQC7B9QpU
# DATA rHhxzYW2ogAzQiIL6IYvleJ8ShzJYJfeylU3VA8z15skKeEOe+pLDgNdwQDwgq4LSzWmIppLk8NkSKRRUr4ov9ZV2yd4f/040ffW
# DATA k0KMuUYBcRgqB6aSkJAy8TOG5cfJ291KQwy8TYyCJItdawPV1lPWb+jM0TXHDZwijxwmpPj2Y97TTpxu122vm5pq/2rL3Vs6Ic30
# DATA 2XvVQ3nRDqFNIU20e2L8UHpTMz1pUGaachq9o2+Ng4OfHZ7ClpBvIMIPXr46+/runhIrhSc/9PdmdNeSFfzG65vmq9Ekya5oG2Qo
# DATA 680eUPeLXiVZSXfzRRqClYKH8al8yBK2TLwCpsBX+vkquKQSO7D4g6Tplc3+N2FG9zMkoBR13L2EN3E9FMJ92QXR/7qsqrQ+Bk5e
# DATA 0+H6AglOszyazBO5vcLco/KRzUms3xVy9ZtIz05lGbP9H41z8aEo7x6QBrJQybQrqQTDyZGNxXS5iK3NZPsaXNVjrSdDiIQ2vPO6
# DATA 48G105ToBR2uB9Oy9lspPJDOFa3ZpQPQOqB6ahgjqNS13vVAwYB8DYN7GxOWHt1agr+Pbo409e3g4QUpNn+gtIGqZqARSdUiCIGG
# DATA LMna0nUHRI2elL/KOLfedYz5Qid2wQMuWaC0XmoqaUKWgaarHrC+yl8sjZhBYrW49nAhDKbN/0XOGORTb7///P9Wq9ceFPL/W/3f
# DATA 5f9/H/82NjZOYqxQ5WerOV1YE0dWZWTO4ZZa1gE6BTAhNILGISob49XEvpv2nnR/Stf/Fkn6q5HoM/qXW/0Rfa6ed3Lw6vj08Oz4
# DATA 5JAy3flAkpSAQX/D5VW4aCTpk0m6XIJJ/8RcYKvLxBR+yl/btL6PYmUZp7+Sx/m+JyloYGVQ5R+U3OLCnXGZm/vnqirhFH/JD0O/
# DATA Q893Ht+4SEi18Hm1XM6znSdPLkEXWY3QK66HO8lN4s6ZrAHzUV0wHHfe4cu9z7H+YO4chPiRds6bm9vB5piTf2res4O9Zy8OjzAH
# DATA nmK4KtAyT7OEqinpWxNM9l/l9yvOtXKFaLC57FrypX+/QsFfVQg932ohzXZ0MwUG7LBgMsSS3FXeUphOni4p46J404su4WPda0Sv
# DATA Ibj8vhVO0GnaGAXCh1ww8jDimxrzcQeFVyv6YLogNdTqke8uYDgfuAnHuXG1agFyAotwFlxmpoLoJ4Xnz8iaNk284j2K1huPvJ4h
# DATA XVxS4MtcK9HgTuQiS6v28A16T89hClKsbezeN8jFHm1aohp1Ngs614tYKMiKvna5vMHpwlHueTvyDMydj7IVrc5rF/aCAuD5YsuX
# DATA l1T0TUZK2CmdB96aJR3k4s1g7lm8y/lTSEag6YBmKVlNOBJdGWzNyg8mWcrUThZoJi4x+D0Jsjhr5Hrdu07BHgyyN9jzMyo+iJ4b
# DATA 7gDPntF70JH/c8xQ5t8j7DiejN3OylewdG6cQO/iQ56WYO+ipLiWqmBpbRxMrceTMEm4bKCYQ3czXvlcq9mesYmO/SnK2llzA2jp
# DATA 2pfd+rkWnnPz5cKNpvFL6ggPob36MSrBdRLTQ1aFc7l9qPXyrQ+dJsKpGa5zK7n+dZOkdGOawnQxTlC1LsFRXf1412/mHblnXNpS
# DATA uQyI6Yl2CppGEFESDSj3oL1H5i4ZcnzsWlpDY7GaVc+loCUW6cPpXdQ5BUycumEwX+IF0DJd/hEjJeojg7I7BXW/06wbwGtOFooa
# DATA MVtG0JrycLqPT8QRqoclgTWGZ+igiqNMz3mSTJOlm5tpZZjnxwaQrBXkJXHbyKqPkO+DbcS5o+rmPb5viy8ZdUKz0owjs2Y6t0k8
# DATA ifgoFN5GAG/u8Psc85WxsBbhkKWWMukTKl8vpFdRdRYDLqyoC5k7KVJqqVkWFS6fu1ykK7o/Qc0MhrCv/FMv6ruzZWwwHTHvMX+B
# DATA zLt3DaK9O0ws/pg6d8FxVkT37l54WLVKL3KNTymr+yaO5wIcXn4AzFTtG/rN0mXymwgx224WcOGgWBGnNaRlW0tCY+YeVSC/s/WC
# DATA Eze8L5Nb98cM8MH8hFdyH4FVVV11gZwkYR+hfVtsfuU49VOVHbfToTUs6y/xde+RttPQUUiXqUZ4UI/1qalo+ZWadYG65uQIAK7r
# DATA zoOQRzmwNSmqAQxN6t5dzkzpdmXHDUtkUKH3SfluU5VOl8A5w9zecxmeNSQd5kOb/T4Wp/PUxJjEuY/S1YwsTccTKQ0cvbdkY5vh
# DATA LS2YDxvjfXMgCO9BKW/mtfhUOsau5BSNHX247uiEs2+t2Cu/cX5X/2RXb/qdspKcJ1pmCoqA8eDmiXbWC0f2xO6C3YysP14sXG/v
# DATA CNq9uTcc6ZoBJVz8wUvQf+hr8TaG9xFlmxiRYFsmiicx2rRPgaf4VIS3rtjhHIiQUgeldr2r6xVWdzGlOrx6aWo5nY2X9JNdv/W4
# DATA IKWlR5zqj2VhS1keVlPMmsisw3Q14evz0Ak/uVWKbbJctzjc37iyj4sKIL8T2O9s74w2lYUYnurqwXRrumKwOUqp1L6La/1bF+G1
# DATA TaJvU9CXZQ/GNfkqpl1lua5pj6zWKs/LCrD1urIhH/BlK0ntlsUVl7C6q42+kMz+X885rIs0/BbHeKD+S3vQ6rj+3+agN/hd/dfv
# DATA y//7pURVdT6gcA65yIudrmL7o8ICFjozuPv8vbm6Lfe6f+v+K7DDXoHJ/XaNN9jy/Uq9Frv+BB90JrVVznKx12E3X4bCSozme9dI
# DATA 073/IDMlJl2tZm/I97YEnjgJpqMo2HGOKFjWXg1rZOQjtAyRUgSpP/fIET8vqZChQt4cqloGl8CPMrB9lPIjlzfTfEyUzEpnt7R8
# DATA avBEFWbhy0CKiv4EFrf0Pc0fN9lJsb4LK5tVrtbkJEOuCEAnCJzHQnn8HOZ4nzr5/r+8/yXX9laFvP8O/vzLh7/88Ofv/1Eoc/P9
# DATA r9//LV5h//4fsBC4ruQh8GfWQb/cFdRy+ad9ps48k/Opjygzf/fgDKjWuMyASo9jAfJfPzADSpwm7fRdcF6htO6LHT8gIg2QQJk0
# DATA eE782VwkFMhS0BWcfJPQao4LDMqBuarPEoKSEz2zEFdMD5on6HhDmjlnfLj3lOMo/DM5IwR3jg+TA7YEmz4NThfKJDM7Czpd2C3x
# DATA RodkaTWUHx48C/j+/1J45XruhPVff/gLIims5A6fsPz7h7+gmvAf/hM8/nsqP/+P8NI/8ZHBkgL6QiwWiHQMAS0BYG7qTlkmoGAa
# DATA 9btIOMFiCh/uHoT5v2Dh+V8jkb//W6AahOXXXBYfy9IDpViF6bHe/ft/hKn8JXz/q7XwEskAhHUTWSDYz3NwX5RnhMl1Z2MrsPRO
# DATA j3K3+Q428d0m2COrt5vvsMO7BnDuxuUvKrl0rLlyYYzvCWJZPe+8Yyh14b8LNRgPUylYMSZsQBfn0RKok0nWQzYmnPO9j8mytLkR
# DATA LAQsw6/e/9OHvy7ZxX9TqZWdu1pz5/oj0fH7Eg2r8NXs+RPxZnr6wk12YHzbqTGj/Zv3fw9ffvnhz338gx+AzGB29/Ksxx97cSE2
# DATA VQDwtrTyCgAqFri2E/qoImHfetawpf7ap732P9h72+62sutMMJ/5K67kXrm4KgAiJZWqDBWqmiWxqhhLpIakXFWmEAxIXIpwgQCC
# DATA C4iiaa7lxMmks+LpJD3zodfM6unJmvk6a1UqduLYLvsvSH9hfsmc/XLO2eflXoCUqtzTiTtdIu4997yfvffZL8/+GgdK2SHosRr7
# DATA T1/+Rv2/L5dYayTFmNwF6Tf2jVwyNa+xN0pw9cTzELGWnhNN379u7RfqANxk9lnc7I9PR0DRb+KRuBkcBvycZuZgOj5VV6Ku/qQ7
# DATA nw6ZnFIX3jKnRHxF0gmV07MPBAbnuSwgezlCjBzx50yIf/Lyn9Tff/fy60TN8C8w/cjPMQsI7MTfvPxl8vFg9sn8wA/gLtdTijFQ
# DATA jCsicmUSwQGL7NNrRHDQYGo3bty+0nnhzQAD+EnFJmERUAskOlxFrenhLBT7nIQ+QPKyli/xVciMKyK/lXFqreBHkVH+V2SIP+dF
# DATA opwqnAMlUQtFZ0SdmQRrVfQwoVrdUArd3X0penV8IyqxpnYJZ9qH35wClw8YJHyrBfLQvpaFOjh2LTmBcMIbF1lDx1mP8xs38KUT
# DATA FcMdMVIJZmBFwcO804KIFw8j+64KE+tN4dC19M6LHkloArdky92gGtgCLVqcHapG/zAF5I0xRNM45VZUL7X4VG1BN6GL4htnBITC
# DATA QJPnvOhwflDz2bhgcoHSQFq5t/42FGEUfZVnxqEVJJup4iDFwX6klD8/FdhkOKoF7gCO1MljcuTOpWoBvVtQTSiVRkb9n7DXf6oG
# DATA 8jcgPij5LhQ91aOvFFn5KfKhX3pTAuKr+urVX4qjCA+dqxHSGwO7ODg663KcLAONyT0ziFytxaiWQTHZ/WS9oQrF6J4QvL9SK0mk
# DATA XRH5tCxwmTqYTltKfnzDYfZovUCfi/lJ7YRi3U1mVlHu3TJeUL6LX34VHbwaN6zVf0C54jcJZNoCkqke/Pblvwi5AWhU4dg5lwzo
# DATA Z9Hc0anURGR8yCrB0XxQdHsHxXg4n7EzetpsonsUvgWgy6Ikll/z0JqBEMCwAIEToEEFlhfA1IUGhUi1O9R8sfj5O9z+P0uiE/uL
# DATA NDouPYJiqaaBt30FTAzyj6mj9FeQAY2O06UaxxZBZ+3FuIN9jpwoYtAEqdFJeHlaWZzRX4+n4S4PPtawDVE/hPKZV0TDqWiBcKvL
# DATA OubkGnc0PHe6dKgHKgCE0XcXU4X2meTQ9azTucThQwJj5BSghj8H5vDyH+GgCQpqaO7XcKPBY6lFmNILDTE4pI5lOBNiYDaddrCm
# DATA sqLoupbUc/Xl5fvMn6tR/yMx2Ff/k/r7lwtW2kI6iS5LFA3tVCluBZ76VYeISTWn4Cr6rrZ4jf8zLCvcydSy/jlpZujQXoHb4Nik
# DATA DCX0njZEmZijyz7Zplzjf8HeK3nod5L7QyWxDQ6tERQ02AW60FFbzGTvWWeIvlPKyPSsHiZRdzgcn5IO0J+4up5Kc9vvGJ9Udl1d
# DATA 61w4tnzdd3sizSPccOitwBcFbnkJdybMyviPeNr+GU5X2dHTghp4QrSdlleCdTn3RWhyp1h3hE8lJYwL8267YAkdD41+qs/QRXxZ
# DATA i97zvF8j5b67otevX78PPcK1Ued83hsipe/zPYW95EfatjE77oHGgqPbyHHRUlcwnrg8wYBPca5Xi0cUygJ4/LWTQjnUix4GoxT9
# DATA uALrxUoVwet/kyqM+xRM+1ttCY1UKXVolC78gX4eVuAkAv7uayoZbD5Seer+CXOhgkZSHbklFFRlAstlAKJKWVGpfwiYicSKg63A
# DATA lWLCeuxpseJGBcyTnzjebdHifqcsNSUcK01bc791C5UEtfRgOD6gRAh09SnxgCEGuSTslDcTl2Wc7UWM05VVAnAsrnQlLmDCptVi
# DATA nGEN/ODSotrvRUzzBRa6v/tDYGZg7ZYmRp7cmisHUS6HXOYoLhBQLiGcfLsZvMn3xomi1ZpHPCmowCStIiG2OX54KfLZNxleO+s9
# DATA q/YZMgbR5eqzOvb095GL3FW3VZXUfnDLDQtVncsW1r6hV02DrgN+6XvSNkc2idA40yK5/gdUBZm2o37JWs0rlozw/yB02DwL8rFz
# DATA r+ComE614uAofgr1QKkeT8ZODn0CkYjV+hXV+Tna+bfcDtoh121PK8v9idPqyci8xdw+/ZnRpzdkLp4aET+E3WUoUsB7/bqJBpTW
# DATA zKI4OUkORs2DOaC2lFRf5KX16JuaPzPmCqsnJqg6ls9eQ9jUJaAheYeWAIowe8U28USFPaWNAqhI+H22wHuXmNHuWaFuNBsv1P1u
# DATA 7Yo+h042o9+H/x+Ef6/6+d9W79y+82/+f9+S/9/etDcq6FCqCy3lwFKMDOJ/Co5xAG1CPlU3WBvsregUSM7j+YzKIq6IKgI+471h
# DATA sXzqt8Px5Oz1k7oNnqnOm1+z3mz5SHKd6m06BJGbkGfcZ+DGDJZZ7A8/wxElthyqWerw13yEf7sp5OAgU16WkWKUMwisgsOOt+gu
# DATA 6tKUrGXRYBg2RpFqPVRK2SZG5WU7A9KDf5ixDXkC47nbEjP9J4oG6FgFxb1hdZQseQjKq+SRIQ8k81o6aHUi60l/0Hs2GivB+pB0
# DATA Hkp2RtiZ2TgpjsenZqMgkcONgtLsnHtCAWS4Y9j2rT4myxO+qifjCe1OJyaRARxxCinHl7zL6CQ4rvqBvmlb988mZRoyLytR5vzZ
# DATA WEarAN4if8reI/8Chjw31YkeGWVDWJi8J+zB/60uC/8CGragITQBgpuK69YWTeuj0wlpuCMbs+z2x0wTHDFElOwGeoxbr9frSvuY
# DATA tY+CWwXps7/23S7Udezl71znCuizgYpVN7BZt4cAFtJrmA+EycsnN5lN3teFzVmz7sP1xMY2MM6xmCByzVAfI6R5b9bc7W4+2n6w
# DATA USOk41kX3lmfWSj4h8nqWLHFcmh6cGrjrxVpgZv3GO+2ufq1zI753/CW+qWaR3UlpXvnr9DH5regQ/od2JdhWdQ19NdqZoM7+W9e
# DATA /ZTs73D7/mfyQ0SD/a9f/cfUBYLs8lzzVZVn23GySOFR2rL7EeBAKRaklRD8c4p6Vf6Z/BimZ20NEzQ+V3ctUOvybKgHeMUkuAn9
# DATA VP32k4DE+9WyulQ1ocWhOgID7hTKdaMZxIN7ANlz0KkIV9lcPUFtb43Lx6GwOasA7JGjMajVNdEpmMQF8iM25CoQeT/tPtz6nruf
# DATA jO7UFNnZ+DgsYt4+2NypeLu7fd+rv1TjujyBhG2HVOlL2HS/kluSbORiU8YdCSv6R9RLPqJT9c47ZOAoPTyXGNjfq/1Oyp1/wCH9
# DATA Inn150TUwCW3ekDqOKH39z+x/66eCPhIUTq0N4MC6VfgwasekctbTTRwd1UJEF4rv0wgf4dx8uhNJsOzrkvt6B+Iy8KLvMNO9SUF
# DATA i7RK8oagHDEGHdK4IEsDld+nc9ypw/Pt7s6D7a2Hn6uzir/U9tq4v7e9Yx5sbX+0/fDh9qcMpiovoXw+VLEjPB22TcfKWHPOvDjq
# DATA qIk0nWIS0akn+glRh46zw0OCrC1epiImSaIiIkrxNFOXpbm/JC9BdPX5NbsbwK4AAsy+TkB6qbiQIRy3WlzRuPYioHexWYUpJ2w+
# DATA +9YOV08AIThgW+TR78/HShRXUVV+OFTSpdMyx/CYKwX7KwrNBwi03UFfgrgH0QWhXk3sJjIsUjpgUr3kfW6G63Zm0kZ7Qxu9Ebpz
# DATA eSvMGBoMz6wtrTdR30dWhLqW1sk8UVU0o5RKNprCBSU3nwSDLAAOusZjAADaiM+II9FFR0GOVU5vmQl7vVIdjnVLjGQlqFq9CupW
# DATA z2TlzmLqM+epTpeQaP6TopD/gBIgug7qtuFzLTCGuyST8p29cfhjxHm2nbQzzXZYiKaBqQnm0IQQQQnaVPORxnrtp4YC5V4EEhlT
# DATA zM9l5DkllCGV+JqsEYliTGBD+DU5UFuzCXIVdN3/R3QwRF9CFL0xliQUmevUwzo4w/JfKaA0k9yFT/ZT0Bfs8kPjlsqYy91jdS3U
# DATA tzgTTwukwuU6wlObC6u5zwIZGN/hQ3XPBtwLvnfTR2hFa92kHDT0hIKOtCc9XHzcm6KqoAldRPujmnbqYkW7/M1czYK2UsPvibos
# DATA n46nffNb3SQWr9zf2niKP5XKE9fUhYzja1hRJQ78GXnAE4P4CXKE3yS4kEoQ4bglENVf/SWanP6l/AJqQMasyqJWg75jrJ5epjoP
# DATA D/YC/PUn8xyQXuHPo2nv2YlNo+KAC5UtBeMVaZw0VYC9UjRWDAZIdvPR8xqoZDl5twSo+SI/46em6lhUWm+mOg+RadP0j2sftPIX
# DATA sCL7ydNZ563sA9gHNtRG1cjRM/D6Rrt549+lkoxCuuwclNw1rpVQgkCKaj7y6Cq8IMA6SBJgylPIaNJtQfeBhrTNVtSVHQ17z4o2
# DATA VllhT+D64R+dCVknQsbsKm+FDfArB2pXfW5Sw6uLLajAASVaCT+QqBv/W+gcjwZIW6/BfNSXzipHOjAPHTjwUwfsQhxthglGwJVA
# DATA Qy4i56hBHQ0Kfy/pUPDFiHDAZBgeGLo43PFgMOqneDkQ7zUYHJSAWyj9LknC7n2LtgOYuRTTglpNQHz1zChF3vhWmu3f6vhPVjtX
# DATA HjtHWEAE0TmN5aJ1TjVdtKbj1Jcc6bvxlFdWpMBZRrQ9Sl/+V+Yg4MT+M+S/LLL+ClQCihCRYPuLRPcioStf3Atx69lg9MJJVkT7
# DATA DYclNzG+4F08mY5fnJERh06Tw2rqyRdq4dvpYa/fP0ut9tBQiNoH710TyXGbjU7mkgiqjqhE7YOgLNvpQWMOXcVbFd+YDCdkFaWd
# DATA 05HaN2MEYacPV1xMN5CD5yNLTEYxasLDY0JiSMimdG3UvdJ/YXgG1Py+SJvlIsPx7oBZowBeXJOW10NL52BSTrI/rj0tbmAOhyk6
# DATA ITwt3spq+398T1Hc2r0sAEAVPj00Hk7Jif8ojoALQFNHj24hciT9fbtDdDNmB1UXCpTpVoXb9UjCCmmqpRMyIjUVeEcA9QGeQYRa
# DATA EsJeklcJ5WskRvYdBxdUHDDui+oMko70PKV4aqoEHvHfuqZzXVOY08kNEQSUmiMKFZQ9oe8jblMjlFJ5QqkK5BrnqA3GqlzEAuz5
# DATA W8ZPqImbBhrIkob/8MJT0eA8alRC+JGFe0fmyCwcnTjv1MXy09+DaAQ6EpBzfo5i8C9A4kVR92tUlvycnnwFMvHv0OPmK0WV/kY9
# DATA /Q2KTtMcIn1yoiD35FUcqRZcxSngCNWi5s2rv07LIRVN0liAhaonQrkY3DZIsDLmDctAgI23rVbUHEn1mO9JULnJkCV2P+V1CrJU
# DATA hSp+FMgMG8fuySr3VVsdxAA2+tggPx5mtG9yWlBsApsP0qjBX+XnnyPkTkhv65kXjPbunXfeKW8A0wlcyBVRvdf5YfsDHcdk1oOp
# DATA R0vOdWTVVuKzYrQdLIrphkbPETwPvDzwOlS3OWVsOsc5e/JiCRIj4EMOTkf426qbUQi0Z+rcp78ccOJ9u9fQZmE7BPda/EDr7jxh
# DATA jZkKoePhJBMHI/BYTwLX8rs27KEIP5iOR6jXoRlVt98Z5ZQvInJ9SbAOzxNcU9TnZuL39TUUlgQ9GoUGURM7vpJrw6bskT/9+kUq
# DATA nGNwKVHyCJaV+gK3DuiKzS3VcQO1lruriKMNEDPUfdbgY7uR3CNYSJ9Qezv1lD+RL7+T7B3niuMWs0TvOjhNvfnseDwdqFM3eJ5z
# DATA +OwoP4VO3eNLGeXEIuvtBGCFZ+NxmDnmSBtZB6OyLqA+cDp4hijCbfd44YIIW5AJT6V1rwu65vsyRcYPjBc7sd9Y6xDsr77KlV0L
# DATA 6fpk7oKqRd3V6H3PcUGK0hlxo7U1natmWrRuFy68pl3+8i1aLqPzN/tO+Q6GVkC1+pCCZQt7BQSdUTDNQ4P4S/TDYuimfJAIKlIx
# DATA zB+qXd/AUGqr5+PHKAAy4CU/UofDC4m2ldgTVOcgDXGmoLmjtM4p43QvNcUBj0U4jjzpNBjUTPFAYIxJ23FvwI5lItTC9Zpjl4ga
# DATA FNVjZa/J9EZqA0o0ZOZAyULTyXjIPo34TC1AA7055uwk68DLSg2iju2IYHfuc5p7rVyrJzeExhAMPINDdKFglB/3Pbqf72oyiQU6
# DATA XptIOkPyK8MYaKyS3naM4hMxHU2QSgUV1wCFWhWvHfIgxh4XTGgV4VMBiqHb2dd+6wfj8bAmEQ/5bxr07oxWwRAOThunZxu2Cgo1
# DATA SLxbiW4eP2uhM5KSZ/IJ/FGjbSQt0jrA3tik3Q/otb/Pp9yFlhmMHXDBIy4uhKwBnQRiyAI0/LSIs5q60t7gbf2RLwZ60gzy/uBk
# DATA gQxg5ZylP2GS0OC2m2cnwzTsX62iAkxe2py9gMNArhQ4bnT39ktkQebkCj+dyDgCnwOYTqM3yMHRKjQ8aZ2wa4Kqg1NV9yRXvFI/
# DATA AJ8QlFHlb2Aq/HswQqhb+YhcLhWnmOanveGQ0cZv8LfD8Xhy0Dv8QtYH+uvuNKdZdIy2RndtxR1y4KvpNzYV5dkEo1Jl24aVwKEC
# DATA plOjBMBOIb6magvItfbyhpn/Q13QfC2QvIiZS5ZpC65xqK5WpUCD7UKKgE8KXckA/uGvrSuVXRfnboB+AJGuY4o2+4mxPMFEA33W
# DATA og4S++F43j8a9hCdNH12CIQgW9I17OcE2oU6fMCFMmBvv0UT8D8kew93Swallno87RsDDFsylzCWWsOT3ppLT4n9wswIZFooZnkP
# DATA 7XFwM+j3hurL15uBn5BfEVgu/hRu6XCN98evnaZMl1xzGfR5V717pKMrTD/N+GvOeTLjcw5TVjkf2C4iHYmBLx73/47W/S8JLApH
# DATA /Mne3uNdgMKBPxo4/p+j5Q1hTqSN5ksPUUdvDjD+/xydrH5mYonKJ68Egg/GuuTyLre6oC35im1UX1et7VehHerLV3/hdxvtdEgq
# DATA BT2DnzVDVs3Gph++HiCyQx5TFr07d26zCPBi2juLNiJpNcni8veCpjapMLf2rm1OAzLbndgu3chkphDrgEvml9Zrhm3hJ3oYuxsP
# DATA P9rd21h/2MUd1328vbOnpTWuUnaDzlikxVrYaT3v9oHM++G88satz5qW3bzhfKIWfYeLaCnNOaOVHQ2PNLqo+m0vdyy8FoQ5EUPy
# DATA IY+OsynJ/t2bDHAlQP62O7hu99mFj4OB1aF16/Zy7kP/lYy9r/46WX+8WXdOFgADMVLQl8lnqsnAucxiA7FzmeslEtsaMCNVewpv
# DATA 9zCIZU1E1H87f7FKL6x7wj8zmpNwTjCU8NeSujIlJPq66/EAHqC7O2Bo765eagC2/+rDZfoYpfIm5ro47k3JIrPAj4ndGGM+SSir
# DATA OXekiBsJ1Eq+ND4ZEdnQMY7YF9L98voKL0rbW70VOHBggfeVveTZAbTQVkoHYzyEyagZXw7HXcOOnuRaRnK0ThtL+IMZ3/roVK54
# DATA UWTWqURMgKz0yRRTaOynauz7q53L9SVoTc4yrNUDGmZYF68kebQA4eKSmRtPoCbTldcr5qRqgEICoAVyp2U//KLjTEZ1p4yYtVjO
# DATA +M8WCS1u6Kn0aWomL/8eRY+/RO/LL8E2/QssTmHk5DCm/W0ASfdr/JSes+D6JT/8lYGWoynxrlzqIdpA4CUtU6pnwd7T2mY23DuL
# DATA Ec4dsT0Wgh5O0f+DUed/JqeGfJMRR84665N/kGABQOznE+HZRw/IuZBPXMMBEF6Q656+h8T1g2kNr8Wr43fAV5nimQqZCELdzlET
# DATA g7d+igBAAHOtaUQq1pI3nFRNnXqi/gvu/7T9W/au7mpdSKPcSs4vMP0l3KbMT1KwtJJ9UC5OjgF6vKX+IG0AosXSQLhb9CO7ENjm
# DATA FRdkV7Coxa9h8duITB7EEowVdn2RuFrU9VwPF4iZZESzvgn5i5nTspDMdZzKgioGR7ExXGv7dcekNSjmTIwXVI3KIqjiI16B1DNU
# DATA hi0LlZ3bgYvAcBL0RnWxojdlPdJg//Dph9ixdlA1CYzr0LG2uxPIr+HoSP0NFhm+Mrhc4VqcsnNqqVBmwBU6N5132LI+bWk0sa10
# DATA 8dQwSkIr7aqi1bHySggsVE8rrcqyWw6aH6t0hvehGFlJPRv2PmNasW43ahEwU5lxhgiuXAcQhm3qJGsvoAyenwb5wVQD3NNoFl03
# DATA qF6+hpdaNu1GMxhS9aQrCMHRNC+OaxpiwvS+7sto9Qrrqb9WBsCFHKi7RGfbrj5RT3e8ShwdHEnT7chrgSGIKQSW76H9Er0NEU14
# DATA MGoW+Yyz/9RSzhtFVg8X5gp9nyKuipQ9FRzU8MI51xYF44zomsexhGMep29MCmDwaiU32NQ054gFMiEYt6v2yM3nvenN4eDA4r3f
# DATA VIJCunxg0v9ltCpGCCCg9p9R3Mk/UDCoQaUpddfbe7irpKf/ItU2JCz9Au9cUg77Srscq//+RwkPiXOs7Rjn5IvZYkdM0DiR7yVx
# DATA WXsm1Wk/zKeQDliV4flvlU4Nsnfth8kXCwGjCka34eBHeb9rtss+b4LqBa32V/EGQ2wRN4BI6ntTU13ekM6Yg/2y2pHDjWyni+ou
# DATA RbZ31RgBd03szY7IuQzRQmKinIrDCTVDd89LyW5WtMvN/wEaEW7SQk3xA4PTxF68RnGpdxDPqwl59L8z3r1wYbYv96nCjucWDDUg
# DATA O5AluQp1t3HCyZeM/Povvi8aRj7+Bap6v4YADX2t+VVliBgf6Xvkiea623IUQMlcO6k0X5zZU7CIfu8bKtqJVrF/i2DEHIupmbfM
# DATA 205d7fsWmVlHHRVfI15nzxmzxKyM5n0BZG45DaaQNBt7P93lHrhb3LEoP8LB2jQ6Yqs/yMFKhGJP9X5nFaP5kJvNAn9RQsnFXtJZ
# DATA uFSkrQn8QRvaz5y9AjdaYAEcMRLfXj7aobNy3C/p5ap6LI4LZ441wpma0vBtud2WhWgsvI5RhSjWuxGssi5fEun38/5j2KD4HfAB
# DATA rwRZ+dXGcoVQKL2/wHOingipZXB0aQGuZNV2pPspA8F5jqo6tcL/TBY0TyeBENWIlBBqOr5ehnX/krHzXRC7wOBkDUuRkccG7L/R
# DATA QgB+7uhnoSR7tNgV9PYG1aYdKYSE6b3AeoL7iRdSHwZmXMY/BZv2sraUdu/1nVVQiuctjX/Ze4k+mFJwqpGzfhM8URbcVMSFSrhC
# DATA ge+mQbsIlNRCrxFfNteM7Go8FjgAR//3puw70I1FG83UykqPag3LFRQsrrO1TtTq+IObdXWy6q1EEmbpOyCut8aHRNWYM456zMDT
# DATA Dux79aUXx3VGKVkJT5eCMpvue92MoknpbSkaoaYHtPXx5tZn3a31RxvdT9Z3P8nCCIzINnWoPWLNRcq5FQ3zZ73Ds0vNpDYwdWeH
# DATA kxKgjtByGtVwiYdGqKUO1bljV5qcRXHCQcSV4iwYceVHPnzpXeruAZtgjAJmJa/+zkShgqHRKW406l+hKCKV6Fqz7odjcC5HVOb/
# DATA EoXjP5PeDBWL6WgkjQ3QMWLG7bWLTOf/bVo3FaP3A95dyFxeFLAVG8muKUQ7HaQa2/bW8W1Zle8ysR3GTBkQosizukdiIopRvNjj
# DATA tl18jXGSE7Brb6rPHFbiAZ3Do31TsiNnCvaeni7yEc5CZRQx4MXaKJQyPfZN3LtBUXQNQuVGVi4WD2Cqeqi5rArexdqV4HIznx3e
# DATA xFpvQkXN/s3V1Uj9Dtm2bZR6mg8kShu25TAs0k3bWMCiC5DW3YM5Su8IGbZ26917T0eXUGxF4kzRu4wSqXLWKPK5QgoUjTBVL5je
# DATA 0YGr7KN3HWJtFtHlmpkkAUN7iJ6YVcviLDaUb5zmBwxzbGj89oON7vp9ReIfr+99ssCXAdsMLIWh8s3Zw/ARd8wGBEU5t9sY7IXy
# DATA LsR3ijtrUDYWtMk0SQTyLhSK6mQItBQrXV4/z13wIzZMQzK6lOw4/VDXgd7hccGTjPXiNkR17Ds2fiAtjrncieY6Tz/a2d7a625s
# DATA Peg+2H60vrkFykbpGyFG/nh9a+OhLabfWPUHWO/hmuvgcqiH3iRScBeAayjiuMD/oZM5tBVa8C5tetChqwD7E/gkBXt5rb2sY4I7
# DATA Z/vp7pMPu4+ffPhw876eCt0QBtSGoBOhTFkWtrY/ovgGMy/7rtELVf0jJHuo+jntPc8bEchvE/m2IgTVYK9GNo7w+IjuGy6orY7y
# DATA OtImHD15h2lLRzXPfbFtHNfKSU/JQgf+fJ1QNPfv3rrjk/Ek4hBYR4qy0GENtLtlMmBEdswq+u+6V0r2X+pdaXNLVHoRRkfrNucP
# DATA 1/Qs1Fg5Kq1SvdWlFS26wfHpKO87DcYClKTWzP2iHj8mWd2xpXYycRAWoG9dmYTFCFBn5QpU6tskE+cRataqoGUX7lLzNgtI6CON
# DATA /1u68PHSEOZaQn1w7cjBxuZxEchgrZXXb2PxQn0TnM0lVqb9sk5yEBO7GnX20aMJf2W4lej7WKwVl1oJVNWanFPAqO4Bxv1ygLGA
# DATA THtgPCQFs/AyTxALFfHGXCdvH/Js6ncFTzKeh2UnlAQr8wXVQ35t7US6KZGx1ig7qQx0EMNuqsW23nw2Tv1g39f3hpH1loYRyTSj
# DATA PCxb0PiEeaFEWLEe2zIhRcjDSt3TueG27vGV4zOC6KOv3GTuv7hXdnPSUBieoii17nx6t6Ic3cb/ihtP2zHyK0bAgXT0D0rf4K3S
# DATA 9n1XQvijfDobHAFN5U3erjn0Th6GbMG2NeShspldsa+Kdlpn6JJSKmsJSWb9BZ1TVeqaLat5jDiF2mkk7KHahfd1le2gEYxWRBND
# DATA mzvqeWpj09VjkNpxpG5lk4LU0J+YGKnOvAp1H8mF78YN/tQjWzgT0mlcBhvX0qP5cHh4DE5Ak/wEztRkOniuCBz+zEqjYiMeJ+ov
# DATA J2pyad9y3/mdHF67ZYCeMeRM+iQEkzQVMYiL+V2F5WJKkr9Zz1qdSsQBLofmLwQinJ1x26X8OiOABQw79JT0BOHTNUNyr86c3aDi
# DATA kyvKCIsqupq4UDZ7sZtwmSAgl7Fj4bi4l9UBzPZL/8K8xFivtZfof8SllVq1MRz0wDWFcqseAmgEfOoL1J94npmiCf0jW4lnr4vL
# DATA 3FSxK3XrPl1N7F7SChYXzhcvRqXo/p3kIeLBUTqPeQFQK5BplPhEkUzmB2pEyZOdhwlhxlMmWYZ1I4xeNcPTvCiay2mlKFz/WQ4C
# DATA 6JAylI6YBPDmJY/8Uswa/mwBZHIpZGGZ2Z2r9TI8jfoTxVskfZQ7QteFXj/anL7xaGv90/XvgyIV9GNq6ih+KKZ3wmXRjWQOKqyi
# DATA DEuOqGyr84gQSNf8fWnHa/6y2vc6LNTxvBWWOlKRauBSGpvSlov2q+fQp6heL5Bv0Da7JOJ1DO7asDxTaQnydZTAmo+yEtd+n5bb
# DATA Dzohv/ZqQ0YCrukGtI3xPWzHvgN5JRHXxuLwoNFcnfDB1KIlsVBM8HsvZgxzqTj3GdMBC8hk6gEvFArzAe8Q87hhssA4kCODUT9/
# DATA QYgjWWye9VBPp4omWDgez8Fcpg0nO5mHOSQBtCT20EK4HUpIyBAJTl/MIFO8ijASO/ztoH/EihnMakpvyPmi8oL3h55+B3ljiVVl
# DATA 3inHiuFhejUp2tAo5WCqBjN15jZnKMTK7zIfEC2O3uM7XekAPAM9RSJ/3HMHJVmtvxE6usxFzWQvJxS8cUI4A06YLjreRzMA1kj6
# DATA 3ltk0aCphls4v+3E8iwXMbLMGy7Ae4K4r4lBYjrMG+qQTnMJ2tTPJ4X5cTAfDPuMdaWuF6hWAW+9CiDTG7X9tNHnJAk8TRShQlWi
# DATA azjqQG9QQmg3l4w3QQG3LZutqPRGTLzXP6sCWWK8ypzjoXRAW43sAuWwM5z1cx+ymuUv8sP5rHcwRKyszTSa2Azc4QkTDHeWaak5
# DATA UTsPVgbap8lGy0RjQtpwJFBgiTCOlyVmCMosSaZOrqQxNagCYZ4RmxauqSYU00HWKdUu4/EAZRnPZ+3bq6usoqZUkOLDXfPnhpvz
# DATA 8TIuutJJk1x0JQRO8vJX5P7R0DH/r34a9QG3ADq/1GCllJeJvcv/CRU54If+a3XUMS8cXheZ8il5EgijTITE8ZnliQ2I6lH0ZIfu
# DATA 4XDohjmtJNSZ9xtQLd3IObgyi+aW4fr4jiIC6dZBvHE/i+zXSPydTNqiDiasasd224vVw2ZtpF5qIsuypXn4kgYWyZcF9BXHm2Ko
# DATA 2+tz6atx3ukJnUDFBSWdTF2TjSRawz7mk8Zx+IzsQxoRxes7uXv4u5sGURBzEhdNWi8eSywHnmT6mllzFVxp5iiHBPimizIZ3GdM
# DATA 4Jf1OqAKItC8PAzGTrWJcWI+GFRvcz5Ch/eTQQG3uu74i/YiqHhXtqFq6gKAlzF3vU5YLN667t8J5Tsish1JCSVOnfS8z2ySKNvV
# DATA hQKSG91tiUPbJQcR6Y2cLkhaY66kdmEXdcjLU6WgVRwxcMsFTYrwUeek6WCHEu7L7ZGDdra0o3FURnHEPURjwlPoNiFze/EAhEaW
# DATA MeO+yM9kxqRLEnKbhkeEw5t5XAb0jSEWtNVARyH+M3p7Asv6D47l4Js/rVbPECBY8wGVSNkuoDUXqNa06gautX2ysGyQWJC708kJ
# DATA hsgWP1uUFayZgCvqy68QDUK7hmq3XcjaaMI+HKvNlQ+MI1Bdhra4nmbYBTYGorqSTFweIfUzlbP9own65O6kN9AsMjAOIZuzD+uE
# DATA ykyFHZTZRQYOTx1F4qBNiFuS+7t82W2ybxbIKPWwH9HJgf+jZN83mCi5xtNONMm5qJZ1IkoPckeYsQL8XE95y1uBeiLngGNzkcOL
# DATA x1lTBEKqL9ScypKQUkeWuAguOssfdu26S6oFA6QdmWVns4pGjFoiyhR1r1CmqhspzybydBhCVnIr04Dw1/R9P04AQrEpKv6xWKSF
# DATA P+xaBOqaagrQVrIFU2PlL7I7Srmr7vofXLaq16vDSKNuPYFSyQ27csTNDmdNkOJgedM+RYuVpOo9OTMYccUg6BXIwfT/FV9Fr2N1
# DATA ix3mivB6zCo2OK0U0jZSR4Z3MYBbLqOPdjfzcYMvojjurJw1RzQkM60y9HVWwcbAxkqx8ylgQ3zooI65nxnvgHI4dqrJH6nRx3kT
# DATA 65eLVkvJ0yn6SvSzxKBaNjemFnTs4B9XmCr309ebLF3XG5uuxeesStwuw21fUlkakS9MEGVbu4C3ordlxnyHoG28Aes7saMdxFxU
# DATA aONA9TRWJ//QeVeptFVfYywGlrppgy+xTK/fm8wYZd8LyyxNJbaMtqE0r7mjqzXJzTk9Jf6oCfYkcXGM7MTSVWiD8cSUMqjPcg7O
# DATA Nw/y1+X4iLLuZG9qGUm74eo6oNgsdZIXRS7AwXYLtVhptgjCSuu5Ao/p5bnWsnoxIw0trxZDiKpAK+YKdEZQ9blFVKSLSWsiomJJ
# DATA pVtQU3fYOxvPMXLbEUJCNrkkLQlYZalUEr1LwZKuLLeMfKP4UH2/gX8qLiJu246K1r2Em0zKhg0tlUr5NSHG2aB2XorWZ49pK5rV
# DATA w1uQWEIDD9PPYP4FsKDZUs5abwZxE1WaXs8UuXuk71PLuLySF2edYQof9Sby+rQoaUKms+w+z6eDozOMj2dS1FpGlcU3XbNsHc/b
# DATA NKbqclTArXBL95SMjPTadkYygaxC6W+58zXDnTWeT7QrTiJHr06dqzo+RlpSkUHYCahyGZt6UEtv9iaDm5Ad6Sbl7kjJywDaoH1x
# DATA UyOCTgDrjCIGhoOD5jT/EyUiz5poRuzS25r3Dln2J2rGh+rduc4E1M97fU5hhVN7MlYTMR4NDmug61+7RRiLp8eQuiko8J75XKjL
# DATA fN0JWOO4w034h/zftMXr7QxUGYrVqZkrIvdstinHVsaVO43nSMk9Qaxa4MahJjj+0cG4f+am69E9RSVebW311p3kRoL/qNkqTxDl
# DATA JVeDegUyVuStTvlKrcHhrSq9b0vyrh0UD8fq+KyD6xYYtOqIDlKRUIrURlbDhIpC0O+hRe9Lkzya3LIJ5efrVz99+WtCb/kKk0G/
# DATA /B1G3v8ClIiRO4m3BsyDeJ+iQqoJ9scqDRelFCNYMCW1T/Mw2To6rSnGqEolkDo7LZInTzYfNH3RsUbpXdCTDTLtYvuHHFR1Z/VO
# DATA VkUWlt988UHXtndxmHUx5XV3KtQw8LEvzfUKGySER7IY5vmkdosZZVzry0khCBXhtx4wD+H3aD0vr+ZPXv6T+vvvXn7NJmDItEBY
# DATA fWGW7xj0wq9N6kqdrY/Mta9h9r0m5JzFpoH/1eIO/eLVXwGAhJ9cE0YXs9eHnK5c7jJW6G9N8BoUEwDHQjcCm9gefRIUfSWFAAVv
# DATA gJY89bTm+FmTTGn4p6OuxiegULXBVpGKdS/TSMdN9dVVmGlzDFW0QZasAmxWDWLmwlxvDXmiGpo5xM02yVGnBXJQVQr/bq5Pn81h
# DATA +zzGNzUh37a73f74sNvNxJdN8Lns8Se11PQsBceOMXjUtPe1UcvYtHReO+m1oF0WxGjUr8HoaGxgYWMNqlsmxfEDbF37MW4y4PRK
# DATA jOtLy2j8WyupON1FeYUvpX4sFzstV1arJLCGkTptvctGJVVXDrfFxgn1zNZdllNmibrQ6ye7V1aGE7JwMaxNRwB3yfRXoC+x+fhk
# DATA Ppurm+xZVx3x4bwYPM+7z6bj+aQW/zjeKV1KDad3iJsvJS3ATK0pwO4qUa6dOhlQ0iXrB5+wyiaOwOmqsg0eLdz9GW+kqIWJxBZP
# DATA vesxFR1qZSVqKFrtUPW1G7cDG7gxwAuRTe8A9CH1rFBsYsqc+JpYN0CMtwE87KfGZfEfKF3UModGj8YulnvNI23A5DThAAmEiHRl
# DATA RjRuMifG50yPm+MMIUEjOc64vURQhoQaqWAvupMS02wAvt2c5w4/oVu9Owb+TYvAP/iyz79sxCM/MChv8jc5DuJvmT0pTHoHQpw/
# DATA 934GPFuthQaK5MOzxVykoHJWRQGamvxLki9ZgSD/MgchaVOPDkezoSOCOO4IHr+kax0R7jGwuHFBFy/UFqJzJKVgr6VK4oKzXYci
# DATA 2937Oxvre8mP6cfOg0939N9b2x9tP3y4/WmdUl/bZuhuVzSP+tiAbVWN6DTFqx204AqwOJrmEbyowX/q/OTh9v3vdTc+c68NrrQT
# DATA CZSmPYc3tP78RMlrUjG1aAtqFVM9yUcFxCj0isPBoM2exmAJHc3atzIQINTCdtGptNvF3d/twu7tdlProV0Mno3mJ7jg8Gdv2Nzd
# DATA /HhvY+dRPbG/P3nyWHoX0nP6p0YV1JNh7+Sg30tudFsJOb0OZjV9uXQEVZJopFxZk9cJc8f4Xn5GV4nIrYrE590zxUVPNl4MZsJV
# DATA wAN0zqkyg+5zn0M7cJ9zS54YnumA0pd/b68a5jJp7h2Bt07U7XSBqynCi0rIMwHN9DsAY1LU7A/+7X+/x/+d9KY/OlA0aHL2zbWx
# DATA qv53984d/Ff9z/v39u0779zVz/j5O+/cvfsHyeq3MQFzcMpXTf4rXf/vXLs5L6Y3Dwajm/noeTI5Uxx+dHvl+vXrO3mvr2gHbo+0
# DATA QDBBRNPBkAnU4hTJ7FhJ08+OY2GKqnxT1bLC/FLf6fRvMI8CxQLq15/pp8/yGepS+CfgsQ0HB/oncBT997hYQZ8puJSrIpotw61L
# DATA F5maxhTF1n9Cm/pvqdrxnjl9dbW25ul80Kc+MPHVfUAlg+IY415fManDoRpQYtwCSBNi1Azm6qsGzToZJb9A9LXiPZyAWDUxgWiM
# DATA QV+9aItYG/KgQmGCA/lsSMiK9FL2FeX0VGboAp5WzPqDUXNQ9Gazs1ro5+mOIH1EvsyJCCFU1U4HEAhCUv54hInRe5TB5kR/30pc
# DATA GZ27xEvf5H9rNGzkdzRy4lqD0WQ+0y/N9G6NtVnZV7GDkk2/Y007D40ivuhNl4vX4O6Kt3YlAU3A9AXi7UnxTE2/Og5qy9eTUX6q
# DATA 2lg4P9CwqV/98UNEvL0HBwePyxEF9KGuE4Io7WDWJwPbw253MBrMul3uGSnqx1+ojZA62EjW8ECqExPRCn11YhSaxeGxkga0n+85
# DATA WUAMVMmFUbHaEFiwwzbhxNtfsEan4B2Ev9TkTc/oz6Np7xlshqjjqzdHT9Sznp0DlF3H85k4A2q+Td265jQ+nnZbA8mgCcv23gx0
# DATA 7dY7zVX1/9ZgsEOItYYy8KPVWksvlunxTn4ynjGtK7R2hyJ0aGl7CVac7O5+kszmIxgZHAYokcogvuFRE9cS/8IFpRVsTpWsN5hg
# DATA 6hBeafcr3ofowflZ46Px9LQ37ef9xuPpGJxmE7uc8q36C97ZGbigubOpC5eYIE4gdeF2aCnDlzigILrb8yePnQGCQdUZGFHYoV3N
# DATA 4Im+AXAMhROOhrDUYl7Az3iCQdUiOPomu+PduCHn0cnNahfD3Qtcdj9dn6seTgc/YiwKUDZ/mKuL9RRpmv3cXvp6M4B49f3F0YhV
# DATA ipjJH9X8A80u6/Ax0kWYFloTcdfCt1mTy2bxcdyH+OHRrLHHCTbciXrROD09hdifk4ZplTLc2BbDmXXcNhQPyRWFhm01hbjk2m2B
# DATA kQQn9eONPbasr2VLeHqrjRLusB2xe2B+wIKLWwcmsA3/MWS7bci3AzoU2sPw+iz2NV3TkSFo++idRQZSjQ7AYC6OefL2LW2cFDbK
# DATA MhMlZAPhirLk/cT/dpHl0CdeIMLp3ijSMlaX2umzvMRRkdmysLPqnsTc4C9lMDR+kCRBRC19VRZj9zjJGr395dUMNO7Ore/Wk7dX
# DATA b8F/bsN/7lwQhi1v2PeSW/GmpVlP0RD9QVa6+gE2xKKFwc2cHPUGw7zfQo6RaAdwO4hMBm9GFqIWtVfWkz3avDHrZcXk/d5nRX0y
# DATA ylGXzBNzD0zI4DxzoooeJo+3d/dgV6DHrB/VCp1Tt7uTCYXJWcOcUKDgm3pSQ7yKI7XRZ5njV1LMh3CI+7OmvrEg+qVXdR0KwLMf
# DATA qdab89lhTC1WWtmgGANh7c2osiajadTSHwDrfWt1tbW66gXNUF3N2Y/AKhUPPTTNcVldK33TjnaYzxd/0St0iZpfumn7nNn+cldV
# DATA p38gbMyj5/lUyaEF+MAXfzLv9UGmG896qDxuAyBPbzAiG5RxjYebn8PiCZgAr53kTaHFUQHowneZqZrV+XCI6Ypq03R/vfGDXuNH
# DATA q43vdhud89v123cv1Dde3HypfEoib3+cE7M+GsxQeu/bzE8JzYO3Mae5+hAD5lZ08M286J70Jiig0J0IBJT1+3ub399AA4i6eam7
# DATA EziQpQ82d9c/fLjxAOWwwYm6T+Ljh5uPNvfoaf5iAnZFeLrx2ePNHXo6HnWPKUeurcJkrbVzx65MJp2a7d3CGRl9MRqfjrReINE1
# DATA kbkLelqHdsBDHnTAtkngxl0sQEiHq1ndKwGfdWfT3tHR4FCXkcu6mrzXpibgj++urr6z9t3v3nr7zjt3Vr/73TV9a8FS2INIoUWj
# DATA 2xyh53bCvVB7dw432MIsIvjIPztD2Swysi7s3llXF6NBpKMxPU+z5nwyUbKwReHT9ZkbytZ2d2djV1FftZYP1j+Hfz7d2Pge/Pto
# DATA e2vvE/jj8431HXlZKVuoQrU2nkKcATaf2G6R/1hvCocOYRw6QY+AC2BD0oxvRm/7ec/UY8AX4LPkID8cAwCIKSiPAafWoR23DzO5
# DATA r7dkpyN3q32MHTK72xo7/Ma3t7qfbD98APWfFYk+A/fQHvmcjivwtT5ryM0NDtDu81NLRyyBIu8KQ6Pwc1xtid7zg3w6Vgy0NyoS
# DATA CPXGA8vwPZJUNJONF8e9eYHBH4eHlDDiRP1OqIGED3jTueDCZn6/7TdqDpyazbUgNQPNM+4pS2E0+biIBwfiwphCFbEH1GyDzpmL
# DATA zM1b5JrcI57vob9kO3puadKhUrtv7lmwquRoPpvjUo3AWlgk6IBt9Uryeh3bqtYaCN2u2ENPCvBYozSeSqBJfqQW956Sl2fqWk9d
# DATA POmdJarVEfGC3hBxVpJiAgK/ph29Z+iWvOKw4nPLtlrsNa+3eIvXwND2dbjAWjmDzgO9SikToaVB/Fhbdm4pYtdYu9W4vbZ363br
# DATA 7e+q//tBAFuTck8fwmp+CKHPqj0m4c67XU04WmZiwXsGWdgm0MdRb7gLfB3hx0Bcxdzw4OBXQ36fZQGwXipMguCLb0aiSCFj4aYx
# DATA zkXa5363N0sDMW1fv10n2HZ/7sS3IrvzAGGKbAv8LJX5I+eCmLYhzKLGpbKkodb0+RCimnHWxj8k34XiuNcfn0LUcyGGYau5DPme
# DATA gGbncDxsibPAIhdqXRkEjLTPws1Cf6ekLkw3Wddx8xBLXLO9Jv8L/PlELRzonWpiKFrTZwf4WD/BknKoXvGisEVdpBTdN836eD6D
# DATA TF/ufUErvLn0vq6F/D9plI6YDLVHooWrNdqmb1YN6aXHsdma7ay5LeieuqeBriGZmzMA+vguyjbqtk8l4NftW8v0+bHuq9HHOqKq
# DATA FFM5KE39iaLqNOfk3C7p5KNEQ4RTFJgKgqWK92xrnIRbWGp2ZUZJIfU7EE3lWm0rywqHuK56r4lH1kSEXKFO1cib6s/9xlrH3yeV
# DATA 14a1u/W7d+DeoJrLllkYiR1Aalyt7+slxTGYiWBHkM6YE9GFXtM8geHypFgF7jsMeJ4fhNe3uuFsxtcS87fyTQxsM6N+3ufRfCe5
# DATA b5YmUUKR2iwzVFFqD8Ykf67GcHqcU/0nqLlBDtwD3Dlw1gIJhi/keH8kSjTIh32UMp0rmz04IVlxKQdSUz1ayy/rMQZWxrk6higy
# DATA 6j31yiFJ/EbPC1kR9DYD/1uQavRbhOD379s4+XhpNXjyUfa9jrnnrkkOZeqVRQKzna1bTc7g2QjZ0XmhZpZ2gqvaKJzs9AX5wyBK
# DATA oDk8USaOgMAXckMBx7M9jH7UQaKlu2UD0jT56UKjtd5k4Fy9NZlUz7VWt4baJwiWhcgbNDPfPDhr6L2DcToOTQCRzAQQ9o5yMIxZ
# DATA M4EEL7KmTxmcYaykTrZSC/NCQ1HLovZgl3gMjcPEZwEukzpaOvaqQD0zyotg30HLzn6HMrvUcS4tjx4fHRW5UJOv1pM18oJwK9WY
# DATA fgvn6gOqsa01h/QTQcL+EIU784aqdxkbyrhxICt8RUC9+yn+cvN2Oy9wc+MXYXAMFLQqHESagswyy1FVnH52PtDIx+oyh4ZoXKF7
# DATA pA3UD3sJAoYm6t49GPdTL7YU3M0Z8Xife9MJw6xDlVNGMI2+mai83w/mZCzJWRSjpjG8tUDoROiDySTuBfXmI/ByrcX6kd2judB3
# DATA F/jhrCjIFFgCYQFwSdw+Hyih+AufFToTAt0U1bwfq6VMnaLdKfWwaY0s5xf1Xgu6F690A6vgOygovXMwTrFOA8M7HFR/9m9qUMsa
# DATA kuOcB9fSp5U3bov6cOFQDCyigRIZK9LqkjFgk/xL57PJfFaW4bzMnkzeMKbLqA2ANTgAW7Kq52AM3jRQGw/Slm1HGld0bTx8rg1/
# DATA pixjxBAyecEQl+j8r8Ho6okPIDM4Et/LQaEL9OisJt4qXgD1Z8uoVNW41A0+ATvBGVxknAnQ0ZRF8/BYdagmiKzoGm+nNvhK0Pjp
# DATA Sdd4O0jJVxRzOBLY34W7DWFb33+yu9ddf7zZ3dv+3sYWENcdQIw/hHUBiwSZhxOToluriNtOVY/Wd37w4fpW98nuxg4k60UNHutM
# DATA e30lPKkajEuPSCRsxPh4dY/Xd3c/3d55IKvTn0CfxOQYpwL+aVgGSGiGZ2BfbmJRcyxYPaH/lHe6lmntgq3yyF9BJgA8hC5VRHwB
# DATA r/4FBpRbBViUcQ1YlGjQJwBPY9nzfjrwJA15GYFtaOWfdlu7ntMXXazQCj5Uf7ZYDUyfU3l7o8LzAvWIEaV2G8BYXTFB37vFJsb+
# DATA IevFDKMWha1OlsqChYV9K7JqNoVtVET1TnpnYKitS9Wua32JTA4/tPpO7Yat72TqbgHXMt/qS2FD7uqSjCce1HWfhOwf4oWYyqT8
# DATA paEU9aVFFzJVZkvzXkEJcCoJyo8s/f3B0VGO0H10I7iHjY7VnAEvURKvx43RX5+Z7XnKXcFjwXOf6slXD/WfMs6qFR3uRRYEo7rD
# DATA cGNSte94PQEHjlI3cqwON5XtsnfAfYECwiHyHmZtSxY5nbs91LpHbUNhEk3Tml6UMmgJ1m7ZMp2IlHoPk4Z/qCe4UR9hjkx/515o
# DATA pR7YlY5YUGgl51bIuADpsNc/Uw/VDRaDjef71/WCXKecanMNNwLFtW6XMuIcKvGEPl3wGSjqFNueFdw8dT+7SGUXUXmDXoFMNigD
# DATA j6qiZQz/fnZeOC5Y1yIa9niaqx48O54Zu7nkiOq+TsJzM9lBy0dil8GNL+pPz7pK6PGDO9IHavXUcxMhSoZ5IoPh0XExH0zsz5ki
# DATA rDBmcupM70vXYjTmz47VIYGufYA7PVEfAJtD+8IZKKz9bt2HDTosHy8EF4rOsPQBinnWDoMKu4NKUV5w/YCmEX/ZDFQImcLrLi9q
# DATA SAzABkqpzJhMdO5pM3aELJbTdYteWk1rrUttBJk0eqkrdbfyJKgS4YEOq6XIQTVMy9y9GW/tO8m69U0C+4qSf4djxW5Zx5QYkB7y
# DATA QEdHYgCwGR0OAHkeofmTAyWg9odndAdsRhtyYvVff4rj06yvvZp78esq5lV+lO/zeEmbDXHwA9jf0xzO38Sc89nYzkcU6AG2urGC
# DATA pB3NE8IxUSrb5buuq7ZnprLymMvcYtatb/uKDSm2YoaNZEfzawcyLbb3SpikHgCf8U6UXbIsHGGPgntHGBwrQ5nFUVOl3HD3k/Vb
# DATA b9/dffJoF/1aKJseh0E0i+OeelmbeGjFx/mL/uAZHE9U8yTIPCaUilX9fjpKyRyEEjDq48XN7dlwfFBLbzDpzzKXhxJF7jMX42m6
# DATA zlvoegdYneSMspB5TsW0W5tThh5CAct1/LVYyOh6U9RZk/nrXiKmG/VKBTY9V4/B+s6iF/MpJfnRMR338VClUViCKyEShEHWKA+B
# DATA Q23qwwLcixQXZCf6TUkr7lVqqZZIc7BsA3h1acDVRQMdoOcch56319QNPdYISmkhVID0/dK6Q1uZeF3WHSWeNAjkLxZxHuvJGZoJ
# DATA yqPbgw/0TajBN6Gqr3W8eTTUHHbaGmrJ3TsgPHp7dVXIDzps3E52K1n7f3/yv7wNfoB03zQ2xcidzmRH4gjdhZGyiwJYL3kXEVGu
# DATA 6D78R7vbWw8QUr30qkIE52o3DvPUEBnM40JSJcqXoLchL72mMHMJAoDNK2kY0HpVFW0Oh1LNZuVBuWv/PcSu+tl4vv34z3du3Vnz
# DATA 4j/X1tbu3P63+M/fb/zn9ukoGY+UMD1DdK9+njyb96b9BO0V95Iv8nyCUU5wwBQPQbAH9Es5sz5Qz9WBhOLRSFC84XEmOxHCyU8I
# DATA MMLEZaqjOBrrH4MJ57l8/cjQ42H+wv6YzwZD82vWM7GeNumTiSPNTyZAKlZW9sDFMNGZRUFPTDiIOFvpys729p7W1BMAsCnXQEhF
# DATA g5qSrTzY+Gj9ycO97vanWxs7Xf4yvTmezOxH6cqTrU2vxgKJUp//LWugqSHRspX721t7O9sPu493tgFV0q1tfnR6UyaVbPb9GmGJ
# DATA pmPo8e7m3sZVaylIYL//cHNja+/KXRkOKCTw0fpnXaig++Hnexu74BRpA2XMS3iuRGicwu7exmc4v2m6/2Q0mHVWHghpzir9ceuz
# DATA NgvXdAXBcNujfHY6nn4B8kGTPYL6kOViqud5hXJJtU+ULDNAAzaXW9nnlJ6dFeCZbXVhhGyUKxsv8sNdcDtsmzPJ5zGp2jg3sVeK
# DATA dmt44hVyqcRuAqdqK5lnZX+TsJ07K5/2gNd9eBbpmJoLvaQbH21+BrOzb2diC2YCYx07TyE/9BASzuhHipkewIo+HUmhmLAn+jSJ
# DATA pgScoKKd6qVff/wYWvIauo8rW6R2g3CXjtL9c/vlhdsX2g/J3v3H8Y5wPC4XI7OF7ZA18t0IM8JhVJkDn0vOEbFMcih7cAgaUDOu
# DATA 4rA3AR/WLsnc9LAi5TC1jv+VCen0LYV3oBPdYlxNDY1sDiZdpyRm1RuYjH4rbkgJ3KwHL4Y5AgqtJpgGAF8Mii5umMNeMXMfzzFt
# DATA L96g/NuaBK9cT7jYIYf8bj6GetT8jfKZdDVKHfMrCIXUVmbydKqlBWOmqsQE0BPqqx4ovSM9Xe9kMERX4MHkLkYxpq2UzP4WxXUw
# DATA SWWbR+ogkF1+AH07Rxp/kZyfrySYZp5lS/iNlyCQGkFNdTwea7lTiZTjKfhQNdZW1T0ErLhnuN8ms3vqq8HhyYQ+zdV1qKGjv344
# DATA V48n6sbDRZ7frS50caF7BL+pQ4PBEd79rw/H17lF9fSc5uEiKWBfJOc4+gv7vj8dT2R9RxQ7XDJG/bZ6lKo29X9AVPTCUZpgnNra
# DATA dD7MtTFOGJTgEKWjoxnFvlD4MX5AIHw5PMD10KfT3ca6piYtJQb+YWKJsmqL1K1IfOjv5h0CetB6ud6IvFcxaXWi6qbqNChQb1TQ
# DATA RRHiRY7Sfo6eEOG2ekrY07GO4xGkHZqCcgenzNzu9HAah/jfI/xvyoRKtJ+FX1SU5Qxjh+qyeDoY9cenNQiB5b+Nt+A60qO+GbXq
# DATA JXkjHw7H4MCP3oJqVPfzqRINkWCAHAnx5AmTy+Rwqq7TOScrp3l57eXHotElpJysr7EHrrYPBFVR07Y1Tsan4LdHsvQAzNLIlkGj
# DATA q/gE2Z01Zy8U8RsAJh1AlTUtoVYSRm+KXqp//LS4Yc+/+vH0HPQyOAnqAqv4Beh1mo+UVLn5cHNrozT5ZmxqCpxsb9JT3BmMH7lw
# DATA zljtIXZQzGlSRNI8majLPB7ZhDLX8EShjQVs6RojgmgJ2lFnBR2MRGfLakrg17JNX3MR0CCJRkK+eILim8EqOkhUEF53WcK7lxwN
# DATA e88KzZrvKYL3VATCU71qgXO4c8x9bkJ8YnY4Sfp4pfj3tjGioLKuLDzERFAwGJDO3oLFSmFrpO9ifOZFGj8+0YWSjapZulqLPEfw
# DATA 59rbJ9QHTWwkLC+LKOyMBNB2xtUKHbqrvKuktLGTH80pvDzh8jo0ol/H29t42kMfKn2Ta558AbenCSjH29gUeUthVKoSidppE/di
# DATA IwZP7KHuHfUt2h7U7aHtQWs0ZhLdzFvj9mQ6SDPhlDCBvLaMhSZGWJnhmXMCxwX5wnMOQ/OdZ8pRxThPqS2hc3EitiOlZe8CwkQN
# DATA UUa6i/JEo1yNIvu7q/Vz+81FGqRy1rkZpqJqRw6U95K3uOa31O1YHaCnJoU7dpSzD8ouct/bV7ig1pMbVUMEnqPoguy19uwYjGZO
# DATA WKotAr/uvv327berdrD2pKDrlXCcVD0Hvy7UVjRPjweKE6TqmRsFrR6UJlqmyQh8+vRz2vfBaw7+8Iqg21/kayDEtUz9052rMVxD
# DATA lCp1xczVrwXlMeryD5PV8eqtW1Xz82QE7t7Jk48+TcQ66npleAk1pFN4ClV3Pusx2IouRN3w+Rc8be52N3d3Nj6u6a90X3E08mHJ
# DATA gP3vwjG+xjg5CMwOBG2EcPWkNKb+JJCviTNo6JexR6zd8jKdltVR0+FnruXbjaZR3xTq7pvXxCFGeTatfdBSpCH7YH+18d3O+Vr9
# DATA 7Qs+0HUeUlZJ5WFSuFuYX2A+OuGLPtmLixixZtJDR9GLTiVORDXWL0P3vEQTwDPVESSYceB284nOCBZTqKSlX0O2iCW+Qpu9XYo4
# DATA sJCtVqT2tmLEsm1x6CTuBeYYywDpOx0MO1d5Ur+BEZSOIu6l4O0M3pxvaM1lMgFWrpocunBPrxO/uyIfM+pauAucjJ/nDgO7Kjdh
# DATA SNyWJREVShgtCLD/AYbQwqMstI6CgwC9g1+3tLM5MtlJjLfiVxPDUq2zA9WyDItF9SRPE30Wso//frilGWicg5j1VBewrl7TKj7w
# DATA 3xpD9d8hU3sfeNolWG18khaxWmFFV4wPwXecqNKnvjr9PjXz1NNi81NHhf0Yl4ItETVgmL3G0Xrjo2brZuetTCuxa5aTKt5at7+y
# DATA DzKftfqrgr1cOEfh5FSyXn8naeqAje2vdTxcI6BPJFjYj661mbbABZ8oyElvQphNVM2tjo7urYMXE37hnf7lR3OQD8fgPj8bq46M
# DATA Z8fofo9aGunyr2huzGrBtNZCHKp7vwkEiJBfh3HcqO1HGFtHzIxOwCiZHZg7Uxvln87GyAtHZ6lhReq/mUBdRDORPLgLmS8Og3kR
# DATA j8JNW7yAu3uclsMzdfDRN8Z4zbidcZidFRcOaXyBdLJIugqrL5mqhdKHG8uNJj15nTfnAk3vwSlprVy6R94cg4VNzdzFZYkSGxWM
# DATA PQ3u53V2YoQDq273LMlkmbi7ZyuXXEi7GZdK4KS3uyduRWaZJbBh3hvNJ90JZpwlREntMOmqN9Q7k8dd5siiIErSVvUOivFwrqaX
# DATA gAmaTTY+kYJpVlQw7SPNkLhH+FULpnl2fCGQPkzKcYT2uDEFX+gip7xdLDEUGWmJOhUBRIgl17a1NYce8+Z5htycW+PZR+DxEXHp
# DATA DmA7GJAI+f3Dre/VoB3D6xcQ6GAKWMhSs2D6eSHhOVDGMgGSdmbwdICSbmoXU/bQ9IqFDTB9BifW6boRN3SsUi1sDaMbZJco3MGp
# DATA xMzN9/c+y7J4s34Vjgz1YHPHndN4JRSH7VVUC6QxpyaYLv0AqRSMbE0+ZeHKdb/IskuvK3JeuTixFebjClPrnVUEV6WzSmHuXoec
# DATA Axsc8AgfiKdrwQY4Gcv21sPP/XQs9vfWh5A8xaFPFefGBzatyuIyPYgplvnwwjd4apGzwH9G41pWLX+Xrrg4Ckl05y+7OyLYZcvt
# DATA CI/YCXRkI3nXKBTcwdHl0HIomi3d/H25Ew08rtcDXii8WvTRp1XdlmdHjXct4CVvrsPjwbA/5U3D+6+Ss1iWLDlIKI5xFzhCVDdj
# DATA cfz03inw+EypffS5VfzbQe4B3oFJ0IFvBG8lCDE3kgEQnXGmKgvjcGZ1T02kuhicOctaRNbVDEZzVOxZ0826GEwifiFnkb7iq/bR
# DATA GGRkfTEvmHlH2pzmJqwTfzuLrUv44oESZHxkWdRSMIhTiRWAsEYuYwAw3N+aAJw8Dm630AJai204cCiMbzg+Uw4xRffDm4S3k+vw
# DATA lbW7t9+9Y+EB4LNA3PdpGXRu0htMC8xrXcTgdQWmPIP01DUmywiD6MJtyXA9VMUSO1FgcJBJmdLVY3yqr30lkCWA+HEAsAKIJYNp
# DATA mbsZicnva3wAOR+6OPQueM208U/niEu4HsrCjpA9y+wKMQrfYUo94k2BzgYk+tfg72kXUm/Z/YrGefO8qlkS9IdqGGonsqdWkTQa
# DATA +DVlvmTohlNKBwCmPGf74aEWnWhayTjYlRbHInMm2dvkK0K8dEwQIgU7triD/UMlEvwMNmvquH9pFQXWopNwdjKDajTrHR53GYdS
# DATA jAjVs7DmV5nfHaqOa6+c4XDvcLvo2ZfFTTDpPqGZdfYtqtlq/e6ti9TvdvW242Hrb7xFfwMLTsqVQ4yTpWpvkldBqv7gVmlPoEgE
# DATA 0VlQGCPtVNeaxXEaSnNGZ+eQOKrBoWosqj0ZDUy8ShBkrJeKO6ADhPotqQMjsPzSGOgyXYkoBUncQWdORUm/hc9q4HuvWFUhI7V0
# DATA J0gntXwHdYdqwOexejwmtxH2B37ut24hntN+6sUKHPSK46cjdhRKGvn86QjRghxaChuRqgEVHWKqgnwCkKX5YZKazWrKwLioBGgG
# DATA skgmSxpLdGIhSBhuNW1T3/7bLY3152wIRCpBiwREALDykD+3VatXRMuoEPxXFwJFRjF4wY69k/nocDansOHD4960aKf3/vDH771f
# DATA y1KvNjCxzPJiAn6Q2KqqHurwSkErOYJPo4u6c1MF/6waFmPYJBwK20n8U8/d6LyVcjqZ6OWw5H/4gbNs32F8xX+HWgzCmIHf/6Pz
# DATA e9n6ocPjKchcPcgTBQN6D9JcoFJDPzMVZ/icwRT5WeHfNEu3ibdV+KBbEne5naaPkZJdJOxwzVAsdYEYFkCy0BdXPYBjc0jekB4O
# DATA mc2Hq99z9lv1Z+Pt5tpac9V7cqupAwEvJJQWzwgI6aSVoAf7qx2oXndZvFjrMLy1ohdplAidTkEsniJ+ox+VgO50mylynZomwvOj
# DATA 064OSEA8EZMW20wPPbVAPtyZFgyB28uQ5OjGGYFMD++9RJZUN79bl6QSNJE6jjPRR2hfVtvy2zDd5c81dK2eVjh/hyZdsD+ly/QL
# DATA ZERKYIRRpw34zYHmenbh3waoBIDN0TwqMjQrLYreuFhWAzpqsG21oGYeuLc8wlE/f5G0gzmm7XA8QDdGKPKeXJSWiyOI04nFcOvR
# DATA yEj3BZ++BUZbZ03FpjRFcHPip/tOjT5GH5VvcxfjVgQzcH3Nc2rM4hWumSUvlxpgtYlDV3uLezzZAy8kqc+BsdPNxNmuYbnERwEu
# DATA BnkU6trNYDMGAHDA01iK2UY/5KnbLeqHeo4hdCZjtT6IsEp6v+PCBFoPPOD6LiNF495kQN5xrW/uljBTDOMLdd+xlcduAYbsOKWj
# DATA Zp2gVHiB8OFZ1YJ9PKfQCCN1mcYBlhQ5s0CjNxWH0X9xAFhA8ifE4GfRhgBZl29E5hbhxxBqiB9eFHN1wmPoz0v0en/lrvRGAHek
# DATA ruIDAtRDrYbuUMpGpsfog6Fzk8jc0tqRhK5mTvEA0lnekMh/BpFGNT9hL5P3rZOJo9qZZBR/4fmT6K+FDwusnq1wkclZZBmBeU6c
# DATA MTg6TLk8DjJajZqiHE26kIZSN71E3X6kIKh0AwX9gi2sV8qi4ZGHQ3QQZWOIJSnCZkmIZpJEW4mXAvDSFFuVRwjavWc7NCZYoHQl
# DATA WmctVmlaefyRe5RIsO52N31kxAo+y+IQYTfpxF+S7vze5q10C8glNsnbkE+QhqI4VIKJ1kithL2MT51LmTDi/B4YtZlsgGfJaOxt
# DATA L08PS2brQnMd4YmtYyJPxs8B78GoyAlkRjwAR09fOyBjm+vgPaQ1BBMCbWu7mmDBbLAH0FdgvFnmaKhchGnbV6PKGsxKfAxMstox
# DATA Grih9zVeLOSGoSIMm6gdqJuI3zudjVPdsOsOyTGjQ4oB6Jo4M+2IK6wuWk/yEWauytiggD9IOev2OKA5tC5aJPNmvLbInTPLKgU+
# DATA XGKT1YW96NnFR2xrM2It2MB3N3X+xv5A4FCmocIxXCYOLfY2kxvlLraTkTAHjB8Wdy5x+B5nKsFE23uHEzoVCNseeNQa6q+71U7c
# DATA eOrlXDRioF/e4vkjtMtng7WzbCkwMG/pKBI8tnaaymL5yjXTjgng5+UvjQuGEFkb/u4yi+MQrHBpfGc4X9PsoujRBu3a/tfSEj/C
# DATA Eo+ddKFC5ii9hFfPwtrCLcVue7yz4t4/4Z7VA24Hk7DMhvTXtRa4zLFPVMxjrsyx74pb2HMxjOxhmu2bi7eyMUHReDWmXOGzxWFv
# DATA VMoSNc+sC1a4BD9d0eFrfto4wXWCmwI3FDTpGCiNtRzuPWyUnI4nA2RzANfRBP0jYljV8KeGt2v2Zcoj8O9QjCeoleuSrspxB91p
# DATA PuydNRzv2gZ41zYB0jUlH6qmi2oonWcT7oTx9V7kGgU+pNoTttwzi6EcfFgH/rM2mNgcnBDfmjZTlAbUDzSgTkgSGEwCV66Y+rPM
# DATA h8vWhlcQ3Q/wNWOt1x10/ZjAn6iJohIiQWiTInCzRdOCq6BGyzboI16W88HkogmBqCthmmWHpGPxenJn9bt35ZCN4HaUGgiWpyMD
# DATA u/J4XDD0SgHKFtVQ0jiqhl5x+yUJbQg74U+Yomp3PfgJ7dwIJH5aETpc+6CF0cM/ZhyGLIB3sCFXatUvkpABqOpt6PGdO7c55jhh
# DATA w0NyfXrYOOypKtRwvdoaqvh1h3KDYVvR5ue96aCHq1FbGPestgl3leflInH7U8WzjtLDGVMdTMrDfhKUrrNyJGqlwu5jTtOu3Utw
# DATA ivR1mre7funfxB3yAdFsKcM0AG3KztfqaGDVqbP9Ju2ERTbHHVKYTlD6rjxOTg/bbW85nCRHsln3EPqT4BilBlFPOzxfkjtjR5yK
# DATA wsjnogk4B4op7lMleIRCybWipxEGC85jJ70p8FHw6Cf6gdwe+YLZYy3YWb6WqjhWk3xIKA4HuYHYTS9xvThS4gI0SbyxyuBK/VHb
# DATA UAfzjgYB+QIG5/vaUDnihQhdJdy4cFa5J/A+E7ku4bOS66QrogAGVuILJ2UG7eN8OHEM/o7LkLX/6N5z+TJlR43eu5bGKDLd09E3
# DATA AE0HxAAKB7vsejW4m+oMWjdocNEKLgH/5tSWxQ4OL1XJNC95D6bOLrHG0TaFN5gjjZYKeSsr/95D9JNC6nB8aHAcGFnv6HA0G5ID
# DATA hHrZZZdd3T48S0PXNlPUZH8JnXdNGfbgvb+zsb6nHXZ3Hny6s8iZF6wod7UVxQ0a8Zxvbfu/b89b1w36si64MGWA2axnTvpr4jo1
# DATA j3AFpX8yPYf56m58ZoufgaNdHKICUC/ATulMW1zH16XwFR2qUrieVvpp1JJ9hTjXcrAfjsbSB0eEoRctbGkAAXGGyHhXlLqWimI9
# DATA roxwvgEfSrlLXTVM+BBNmaL4FKxWi5nf2pSFzt7p2qtX8VbTvtJVbmpXNuutVJg/pJ5NKF+NdXEleOVfXy/jSngJjTxbVbfG0jEz
# DATA 1MKHYsY9G9ryxUAR29Ab1YFI6tarL+9w6/fXOAsnrew8+b5u9xLW5OwHQxuHVgczBNip1LdOFvV1wI/rNgHH8vZjf7P2fScLCbHv
# DATA e35U60as+3yMPy3aPNUbqGKPVE1k5V54zUksn8jyyYz0ooz1+7uyZL7d8NPChjeFlHppLLarkWfuCaqXyqJgR7WUUHYPZ0OkzINC
# DATA g9M1lECHysXF+LtCOBOAiGl6lYMq9V7gPN4E3eYX+VlRkxwyxjFKg3Ajw+yp5kcNda+CRDZu4zagDHzYFunq6l6HovlnbH6K6Qmq
# DATA 0VYiaWUYZL4kp4fMltRE9Gh9o6/hr+bG1vbG1l49Mb/2Nh493vvcPNj4bHN3rypRSzmppAPgGWZpARW5p4hy41tD0HUGil4nKnIp
# DATA KIMyAg6gjsKWLLxuUENIR08MwJ58fhAAWQk02wrwjt8DxJVqEiT+AFUD7yEOAFGlLYKKB+AaKFZ7r6R0vQBziGRkWlU/cSXWSsk2
# DATA bT5NL9Wm8dh+PhjPi24kgCR63ZI4E6jejZcyk4OqRY6scbYHQlfIxstMVsL4xV86lmXn1YpAVrKgbgEbdF+3EzROx3rjWandKdMO
# DATA XrEPracXZNAR4Ql4Epb7KNF+WfSNM2pQxQXSrOeIRme67SIVO0N4TaRTIONogwl0AfUkGrgFdLgT2EmwGhcFohxjcYnTIJBSxhjI
# DATA d04R61irj0gmoxst2FjYP+25StlWrBE0wB/ycRyc/elrRfza4rBLThU+XkJk7nFjdLvoJNF1T2wgQ56zubdlzJDWb6SVSKAx92i2
# DATA 3F6p13b3tsS2vYgDnqGA5RxDd2rYFO2cv05EH+wfxrY8MYQuF54zz2chizbtFeoEZzYsUrIyzhFA+tqfn0zYspn560lqV6NgvYo8
# DATA FJYkd5jXEQsJJ1sGLURALgIxytvhQoQK9C+uasJYOhCBt4nRlzEoNj5glckFl5Y4q63pAqJEdtG/lchJ0xuGUZDlhi0F2PZNEGr4
# DATA +0g3ywdYeSFYtOARur7sjiv5VOLIOTnMMF3ZlRKZ4XsvKRbFOTiZvFA0pUHjvuPxK4kXYVy0TiplatVvEO1D3Ra4nDfYEZ2+A66Z
# DATA 1kW4g/mBikKMORvMRCMG465T0e0GN1pZBAllY0LOe2GCs9WFHzc0WY0nCrNVofBdVZu6rfsdgZRm8cKDEZo5gg+qGghUdmXT5sR6
# DATA 6iRnVDaW6QxzkungmrZZ0FBRg9IR5ZtGEaksWtJBfgMBvlWelivdYZHNSycR6ZfciTJ9K92EZOw0fikEPldkCkCXONrHin3hkPy+
# DATA eMdAApE44cZeT0y6borgXaIxDDRzDiSfUzeGJ1xDLER+oW4fnOgB+q5SVbpIibZYkfZGlGkRVZbe3k3nwlByTwjjNbLX9Ap0544h
# DATA 7DB676g0lgElLWwJ2diqqdDaAeJbRrfDP2Nqueod61FeC4NUeS2Ng1L7pj9IMHE0eAEBSqrHDVpUgVz0fDzoF2ieuokm66ni/IUi
# DATA t9NxYVMqTItmqTLhW7jg62YvrX64ct9gPoTB07GZLmv0dIycHgwRVFQGbC/NgYwiFzcERnYSCQ9xn9p9wgEB+dQggtRiG5gZoNZP
# DATA Heni1nYEwen2tmgOHSrVLBMKzoMB3w3OkatMM59ZTGgXnnnBAYoTyUtphXwSajKtC3pWiY5hlBs+wxMaDgyWcigVK1YrCV1rGdqr
# DATA 3WOvnI9OVlZt8BWzBAUlHHo5/LSnJHC9tuvxoLQKEMhoeetZ+3p32uiWQ6nZ22giZUKw890djsq6yDYPZnRZFvDmNntlKns64v5q
# DATA vZHBLoafLJvr0nihaEfKNaPZEhaKEvJDN7U3TXc87QUJ+V6AQ8U2Rfm07OLn7R2ZpSpgKqaKJTIgc9Ljf335X9GbDbblN5T7d2H+
# DATA 37XVW3dX3/by/67eeufOv+X//Tb+5yfl1b+L2eXy8x6CwqGIZuuFpOnqe/NzdjK8ZN7eevJ4Ps0fA95OSRrf/FBJE0U0de+ZeQxJ
# DATA 0xUpuL++t/5w++Pu4/W9T7SkYVX21nSdmrPRVZJHbzh+Rr6W4FKn69DJZm9xplmZcPbR+tbmRxu7ezYjLTj04iswNT9cp6d36RHG
# DATA PuoctXfvhPlsISWLqB3N05tbH5tv1Hv3hf7w7p1I50ypBxuPcRreXdndUz3qbq0/QofXpkmBRAR/5Y+2n+xsrT+MFGiI/IFcGKX+
# DATA SFXkvrmzcX9j8/GeKWBrOugdfjGfcCXbDx90d/eefAhmwvS9a/0xbjLcQO+/B/9Nhr3Rs/b1fHT9/fcA8B8xg4p81r6OkJzqKQbD
# DATA vc+xHu/dpJ/vTfQTuB1YT+D3bk7ef+8mVg+RHJsPNrb2Nj/a3NihMKHD8clkABwNodQ0jhrCqN155+LpD9TW+GTjs0jZI8Tgv3uH
# DATA yuxtf29jq7TU7VtUauOzvY2t3c3trV20FDWhVxjZc1gU+O8P6Z/i+TP8d/Zixo9RLkybL7j8aX6gjurgSDH79ELt/sNhT12Rd9Vk
# DATA 043SXi6NrrjQoWTdELbRh2xcCNdYDdXI2jvTm/TBk8cPN+/DRvyj3e2t7vc2PnfsInFgRheUkfsOM0EIsK2odVAoVAiv8eBsFrjL
# DATA MDBmFO7VC3NbAv+xKwAgWWisSaQ5ludh5A9y8XQnP5xjWAitU8TjJZjHza3vrz/cfICzqK52SFnxGz09SOI89FIPM8NmC86cXCsA
# DATA dcEYp+rX2ruoz0ifPsXwMHxR0bEnW7vrH21013d3N/aQBKeZg6UuCb1Mjwe3ijikOtxZCeP2mkZX1QAfBmQdUD7e9oHJILw9BpS4
# DATA 3viBxko0f3abeNC/+zbiJfamsyiMGryASTin0JxmM72giMDpTADbNdPox143ah+0FKv98WQ6+nFv/uLHo/nwx4pe7K+pbv14OJnh
# DATA H5kq9LTZvJF9wL3CbJ+b4ZXgiHvhQs9nJlyxmB8dDV6o7XuaQ4IavtBbIpRdYUUjGLXd/hgl7UvvO2dZee+9n9x6+/YSR+DB9qP1
# DATA za1YIjBDzLDG5hTyYk9wfdRq0WEf9Ec99VOf/V5xOBio3zxRZZCRlzmhunvyjEpMRs59TcPVQDUV+J5qS0jWdHftQr/BXaJYnTRK
# DATA lIfYwWRDWUu6dYqVZppl2WUnPkqjQZcZ4GA7TmlvIMGC3uRw7zM1NdVOOx5Pl9jXBEpht/X/3xMuwHQ8U8LSTJFNeAG21BmJv/Bs
# DATA cKCmskBFBOijX9xZXV3AsnGCdj9/9HBz63uuJ208H0J17oIFjclFWd+6r8Tr7R230dq4IIdTuOYjRieZJsqbjLoRVmZ6qMrgsMxs
# DATA fbqziZ5dJUOw89YW8yb8bAv0xnn92cTObG3vddWHG/dVPz6/dEfQA+HqqSSW7qGq78nD9R287pRmg+iSYYYoCoZeYNuxpC2S9ljN
# DATA bHC4zdHmaNUb8oh3siDTtT3LcW1n96T3RW5zcNiUIQjR9/bbTrftn+XHCimabTUga9gojlU0ZQccm0O3hzRu6ETplKKZqEuTYtMN
# DATA 0G/Pu3Ba6i+EEysMa+6wQ8cgdcztauOJ56zR1FX1pnvUb1OLgYLaDiTifF6W+YMbiaT/MMcntKZV9KNSZw1WN8oFLYPr3Emp9Oiq
# DATA jK6zu0KeAN4Afi6V8oMj3I8oE3rbmx3NaMbgpminhdhL8PrDza11RYLgZcz82BU5WLC5TGRDUbJb3juJIH6boEwqsWROFA26LYiX
# DATA feRGXNrni7Kd+HQN9TsPNx9t7oX5Tbi3ZRlOekezfLpwdLE8KOhGb/s8GI3r3hDk7xMIrumOCBS8hq2ar8wv+sj8NN9UCFc4/vuf
# DATA rG99vPEgTK1SEjXskJiWt4lNunbHAq+FgWtGGGi5IamuQVjYJOMbuvq4r1TTDyLOevOG95HYLQ2yfaIYu7/W8oBvdbYU2wZcALFy
# DATA Q3dikciVVCFKBbGlmOhaGfGsFS1XlKTKknpcRpiiJbadu3QAckBzmMmQk8QbZH8V+aZEu9ni2KkS+nw5Y+XC7RHaGOURdudbvImw
# DATA UzpnAd+McnFeE9CyaZ18Labem/TOoAxwK4J4Eyp/J/I40OVXJ+xa5l5PlI3rfLS5u7u59XF4u3e6y0Brbd1vX9VoEV+eTinjgou+
# DATA M82PBgDZnepmQesHvwMWhw1JmA361uhZuICbhIHSruILhNjhp8D/FnA5rQlw5uSB+ldmRVDFp70hJoeGNhCFnbtlcjcwfhNguBBi
# DATA e6+Yketpjb/nc5nmz3vDNKtAArbVNAHGso5V3R/ja8IGxmA3r1jTTeqkuO0bGDrwNx4Lj6IL3ffb9jLkTqY1+JBQh+mzN9CXaQ+8
# DATA ZaBio/uSiu64unr3bDTrvYhqqRUfVtN4eYV1pI8RzRgqxnqnGSNcOEd42bMpBS8WushoABWXqCZJs485mvBU5DMWrq6BlaY4PM5P
# DATA eto7vSDlL+4mKLSv33f88En3rXewlpopLUKNTws2V+xzHzolI4GiAg/bUe7DO9TtO7bKK3YpYjBS9ePdWjXjwgCFffQmWz3huR70
# DATA MV4ODHoURWACGBDfEUKfcf4DrhW2sQ+VdVyFszX+SSWrLovFzC+rIY21p9W1XptgxPLyNfHTJqmhDdC4fg6b/aT3YnAyPylLsSLz
# DATA qXipVHjCuSZjttMVgh6zZqZzbRXckGrerN6+u5p1suwKxEZGjDN6JM4eLVMVbjtDCphNAK9v631KAe56o1oL+mV6iB84Ee3DPmIE
# DATA wnYL87Q48VGEkBSNkCL7mgsUqUeoHjYPlfwFTUEs5Eg3yuMTw+fG7EZJn75YXUUFt+4H7xL+6RPvbAEG0OUnSKNBnp+Tfv/iwumO
# DATA FuxxlMLmhQbsbFmZnqruKsJzf+OT7YcPNna6AOe68dme1xOaOYhYqXnz6iqFU0zqQb3Q5i3aijCpd1bvxF9Fqcd52jsYz2fGJo+/
# DATA booGLpoDTN2Uo0sEb9OlNJ07G//DE3W5fKAk1Y83dq346CD+FLw7PSAI8KMDwG40h6K8bEJonTRD9om+j4w8sytuW63kJGuCrRNu
# DATA 0s10qdGAuK3W7eHDTTAihoZ8Q0E7RBBKDUWerK8zoJ4rEtYyVE0TNfIgrOAP2YXkQt5tggQ9dZ47Vh2GHozEjNB+GfhCwIS19BGw
# DATA 0ro4InV0W9EomlRNPfmT+XjGjsGZIQ3BobHR9rlAc6ygSwy2LEmsplKZSRgFe8VYUxeTDdcDnw2Ceq6IP89Pqiqs/v4KctzOxhbQ
# DATA BSnGxfYOLR/6cZl5V3Ohlmim9df0GOQ/tk/zMkuZytsmBhiDa9KEw5VpIuar721tf7pFlFVLVm7nxX4r9nX1HbP1jOn0bHQoFWFC
# DATA 19WO6LqW01F8a+rvQHOBiiQYUkzhENVvVyltZLAwieyB0uYS2uxPd+RgnQiajc/uP/zG1dys+oHImxJlNyt/adh4IfFfHQ3nxbEL
# DATA VFW1XVwLhKdb9lVRZu0CHTQvB9GCvuP2wbu9JiIY2O8jHxWKG3XR1aLNCS6AonUB1IjzLRa52lE9teRFu5bWgcC30kxnu8qCGyz3
# DATA Q31wMjjkqZWdKdkFcPrG0970LCHrp3QOFe6POO0NAP4FD9Mm/OeOYiTH+Qs2tNC6mNrq/oxEVMEVWrzlj/IClSOvnWZXon9h0u14
# DATA YH7sayYTgmIU08OuQwfUoSxm3RLSYClbU74KaAATX2qzxNjKsAOmnNkJ/CJqSHAm/M2ZNg1MY6VJU3SMZy+uAlUnDe6RJpczh6rS
# DATA KCg6LcgnD4/L88kbO8g0P1R3SIHwPxvPUD9HsaUAB8sJBLkhdSsUyQH5fcu9UU0h7n2CJJcLNCfjSS3zNrwu68ZKOSzJsdcsQcac
# DATA FaT6Sw9MKf+j775RDgiJ6wc5M50CjfVTwdsw37r45WcS4pGFQ+d6W1GfQHiJAnNpKalwo42B+UUjLuigyMIlfj8JPcxbpR5nceFu
# DATA b2cjNI36ZwqQ/HHYyU0aCS5QfAhkr6JSaLFSXw7HpzoiuIihcMh0BLPB81yzAf27OxvXGM0UYsjU3qtlZRNY7X6Ei/k6XlllFqA4
# DATA zIodGK6oSZmS2ojiuhl1Vv69Psr6e5a4cBeAuTr+ZTnIyxL2qxLjooA79gIgGkS/WpUuj1fchJY6vtV2ulJauj94lhdAqTkqplkc
# DATA 9269fbdWXv834VgRBdh5DWeL2P8u4YBRsrZv0Cnjmrs86AOhHwxGYzyCjk+E/EL9zFoLPWaXcXEoP4c2La/b88rPiOGajxf38YAR
# DATA AqRzyYm67wJQ4926rSlb7CDM64M1tpbK9/06E2SPTnM+AR+2Gja8+CM7sw3SGS/xHSm8zAStfcOLv5wrT0lHv3VPnjc5+oD9IH6g
# DATA 5TzhcHgPqKsV/VWT8c9RNUGp2HQJpweWkD2SbS5xWt3G4lGWyf4ZfQ2C3LgKG+PFLgFNHd/2GF6JJ647pkvpuxfGIGauogmxV1Wv
# DATA uG+kN+Duxt6ZfteuaBX9YjAirSxrtVAxi2ota7OD1+puE9rurmZHtY+x8Q4nZ3fgIxAUwW8uMsR92/FlrIX+J0HQj9E2YkGeiA7O
# DATA mvsoYhiiAqzctXMfDMHYypwPIjaz0jZwNbzxfrLxWThQLLdUYAhFDOxZ1afVYrN8NBglTodDI1vMwBax12N1lZ3HEpcyasqeL+G0
# DATA CAwnBzfeyXB8BpBqMQ2kfavuMiZ61pGAMb/RFINhIxu48XxNpx9zFUlSF0pVBD5OG0h+vMiSMFrFcw3OIb0j1odblv6+rHURhpoG
# DATA AS+P8ylCRbIvSQnEd5ztfPhk9/PQZ8S51UvZVgIhVQnVER1dbIakNmI0i+RN5Vj0k+L54XQWvKXHGCatZBbX9ZtePVQ748OHkIxm
# DATA bRkNXYCs5VwtlknhouZF/N76MFisahz2yyzS1fPEdFVfEDi9NsyPIApy8Ox45jLa4qxoAiVWtObESTSlGOz8RZrFM9wTrtbggLXA
# DATA BHPQvP/g4UPOsjEv8i7CHQh8n6P5iHFIzJbiKgjdUm2Q3uyW2lYWAlJ10nxVlkjTdkgXbfamz7BHoI3jvh12EbDS/ALnj+5EPFjw
# DATA eq7ed9xWACkGIu/bTiWhfhTmHu+H8EdX63r1W1oTeI1/dSNKVN1izakABWNW6cMLyr9Zd6pxS+EbXewWpqhbLU2gzgDpfTE+tWq0
# DATA qNbQhwUgtNfkC9j9fNckC0CaZn5tP97a3tt98vjxRcUa0sHgw1M7RHdX0PwpPmqeWBMKJn8gB0lQsBQzdThgphzttX5vd6JmLqa8
# DATA pxYWb2Ka4bhvxgaoV9b3Nre3SNeyK/JiL33IImdk4eEqPT0LT1B0NOt7248273e1MVnx2+6TrfXvr28+BHdy6RP0rRy3ZY9ccOxo
# DATA 2Ukxg38GR09uGCgmfndLDEfmKHpVymPGTsF8zsJK3dJyr/Enaz6aqw1prTqO4aouPEYGaqqUQaMtC4XK2DFbCVns1fYTmbd45qRR
# DATA wDuNbE+6pt2im/46dbW53PvEkAzCUkH4PiFeuoZP48JChEKALkQRFMnUYCvTvbyZpNRakcLfRiiF65xDb3R7bVEJ+lLScxD7/coL
# DATA Nizo0tZ7hN8vGcL94fr97z15jDitVSHplDspENbjKoAxYEaCpU6RO/A8Q+cr8W1giY6qBqa9U33NLrkjOLcDi9PjuY1U3fzDjAsi
# DATA U7VNsWLSMFjnp8NcSVrOBupND4/BLtAq0z9wAdVXifRToZF4AzoF20GjQqgzYt23rUtgFKNApcCXettRrCHccWU4JdUQGe61lg+x
# DATA 43S1Ly/qoTpCTwhOWSfIdFyLage49GL1ABfMsuU1BHRiUynJ2J1lT4FzSaYwBn8bysIlhyNaOoskKDEb1qMFEDUgTzeSu95pSD5R
# DATA bLFKHp6YRVIXky9XqRo2IfiDp8KzsQ0xzQWFV07BrSZ3DrvgIvVkNv4iVyLkeNivJ6P8lBFP68yiJHKHXocYaVux+RVKuk6B3aJp
# DATA R8wTLMICKPfz5zCn4hv35VK3Uppj1Id9vru38UjIgHp7OE2ozVIT6GXgAoRTJNwavGh6rgaj/VdX3ciespUUapz4ljYBK9GSLg02
# DATA WmtDRFvJmqajrUp6Vg+EL0nMWhFKpilxC7dM+Dnt/VbyOkfpIvN9hzR/0vuMnGUcHpqenp5SCBtsQkW24jsVCqgXl4tjZobozS/u
# DATA C/U3HyGWlzhpD4gNcrdDloxhn6dNyVP5qfobDpwzhVBm9w3MoFerXhQ+2ykdbniAf1zIGCyzm5A3azdeD/nwRnJr0QyaL6S1Xfvr
# DATA OSsnYQjJuTMK7EQy0dFgNCiOy+iZowflG4TwmM0PYPP70hfuHJnL6VlQxHEOxBIxyiAygS1DUYKmo9pHl6Ii36bdz6PJnFwN9Ep3
# DATA BNUkqoZISDGnnqRydT01vv5xuQ60IcfgqXiDM1TRuFHtcRV1mvUsEvlMNyKX0cjoRV7kut1/QXrMoohm01m0laiaH6oTMkJfudI9
# DATA K1WSXDw0/+kXV7YAcgX1kuP4+mI3kTOXjjHVYoJVF/TJSOKWnLw5mXwJsx121hNSEYcztGJR0Swuu4vBdjRcvtwFMck9vETHpOkl
# DATA Bfo4sp8v4cMqdOqJ+UGLEBH5o7MFi7eEQI/FSi8RtMhL3yK4uGk1GnflAd5ZKinRU1M9bl3nZW4cezvrW7vr9/dstJKGQ48ZxO2l
# DATA BqXS0tuTe3Xgikj1uQzfcDfmymWE0cingu1YEdFyloVcL38xUaIsRkiKfRBkT3cWncHf6eIJ50ZX8prr0l1GPbLoInI4n6IOq/1a
# DATA MhTbiZ5r7gRtOnyvzr/t8mfaMAlJqqC88SfBTA7x6Qyuobr75j5pz7vNyDPEzWLnHd/gzLR1Bxaq/WleXVGXknwKorNSJYhU6ZLk
# DATA 7nDEgEuoCLiuvpl7I9kYBWspcRJ64OngGQaDuUfL/XTFNYqH46JasupNf8nbvj1jz3JHjtPLC7NOObh4IqJ2EHMj4pHK21C8j1fo
# DATA pxUb3VbqiX8AfFE6fkzgvuGNkj/wdnX52O22jFyvsau20YiMi/JtRBgVPfVR90rF0cBUT+2bOt2Ne4lOCgpUD89DBS2qR48Mjhnn
# DATA XW63BRMvlqhCw3OZoUQGIEkgdnA5rsK2mfvb39/Y+RxCyj96uHl/L82q6JYZ7uLjFQ4rXMlwccjWWUKyzGk3fcL0S/zxQmpZOeBv
# DATA kzdygWuG4bipmsu52FLosxHetDiLoI4Cs7JE5RFlbYQtzerPrFT4kcY6nF+/Jd0Dvq5JC6G/FHzpO+c7CCuNNPuM7V2r30nSZ/ko
# DATA n+KWVB/qc+LpfYynYssIbMZ3cYEwcqFvyeqSPBv0hhRtrU+r44bDD8vj0IxLRjzq6zJxzkbncJlQZ93BNxTr5ahpdIzF5cO7yPxh
# DATA GARDBoDLVSxw62gwxSCTEaRn4hK+v4S282PR8gTH3qL4X1p0RQmwAdfGsOlq7+vAQcYL3aLmlg3dioWPvCYMdghg/D7ZBJ3Ikmvk
# DATA bqtzl2RLDjTQ5jkLDtKTmN8gMIr1W4YsVlQVCwlbrkeOobmsY87YUamnfwXKONPbegi0l73uCGLhwsvEAVT5GAIoWz59HvPldeH8
# DATA tM7AZ6qubXGlZDJYSZmFFYoQXWYG8GZegN3GdA50bCSjggGB4+dFYB8xjog15M2xA5/h8DPDuSTL4GStjM8hblA+Vkc7nSqiOT7B
# DATA +BCMOdfgAOKiJk2QlageED0OCkeuytAmSLYXcYXXnbBqMfOIvACoa+bGHQ0IMKgjS+ujAA5oY9eA1Nk1cxx2HIObPRtWlRNxMefL
# DATA mC29rOrahn8H2ms1KzHFtROCTtNt41y4NvjtSwamUJVUIQlT9HxiKXmVb5d7RgW2IcJbhB4LUc65iawIe7XfKskiZe7/OgDqec7q
# DATA n2WMVaZT+jv/siImOUq9lyAZhLARUAxz94qGc0lyYXrnBsy4NEEUEs87kkyIIvysc+HHesgNdeUNtNwmupTaMcIHYteMyCjiKtRy
# DATA sXn5zpO2LrJ/ScqiKYK3oBw+dxooC33b77gubfXlvjKRfhXCQ93/3Lxxwv9KO1C5VWL3fHjGKE7OZFxlqitAowi5ezw4JDfiQV99
# DATA ODga5FM05YifjCalu19bvEksdidIpvBEVNduh3w8s4rMIh9qvX5tSX7v0Rvi/5yKsUlDrPFICd7MsMy2YJn4lX7j3Nx1j6LQWpeG
# DATA 15Lgkw7Glm5HYGzZ2P4vcpAgfFyfwP4f4bCVXgC+DOu7CbGSKEwJ4n52WVTKWW+q7jwYAA79vpkEeBnMyqiggdQv7YCEN8JPTE98
# DATA z1cLwXXnjjsAhvCwuHXnPPobEgWIAQsV4aVM48/y5vTZcHxQS2+kWXZRB+S/9rB3ctDvYbGWnwGurnO50BBiulofQ2WUs2IsdOep
# DATA cJdyIlxbZhvbWNeWlm3jgdEc89jSsIIeGSwD+nTUcYs3xkVZ6+ywJX0zHFLquP2YGSrx/VlGeRf1/XEMFUaPcy3iI7Js8LnUhl/W
# DATA 0bHrWDDFoyALpJSvmC72UyFHRrkPksCUb0JRcSzieVcmnpVtPkf6iozJyl16pqTYpbEUMWV4eFmjgnWjWuza1krvZ1Fo9vDrcj+E
# DATA SPGlb1Yfb2xt7KwLg/I3erm66v3D2vlFj6hU5kVWcFERNyIb1RDTS3pQ6MowTOdS8RXpslcf8D0qvWlmzqWyqlzcQ6oK0sd4EnQf
# DATA b2w9cNF1rb2jREq+jGonNG1ENiyOb0mvCa5pqXHa/R0hhWywJkGo3CYfc1WkefE8R5zxmsLaZAh8Wz8Df1pqUQ/stazhTI/6XW9d
# DATA or78fHGmxhf76diIJdmEv0jua7laesz+9cHrsdPeQnnTxmsty8J401hLZN3rg/Hedw59NV+j719TbeCqDLxpdK4e3qSVOC5jnQ6X
# DATA s0OWSgWEng5YG2oIlQj73M0/quTFKbpKPcO/m+vTZ3OY7Mf4piZgpdvpJjHw5GA+6is2nijy1xsmQGQ1uyiQMI7nswTnDTRfkIEB
# DATA +lw0TSJkqBkQzbs9bqyWNhoSmQ00l+3HRpFQ9gVJm5VlBBKLmoSemhmjZq38jmavMSW3z+X6wxIQsJdDmjASJmZq41S3BnN0hc94
# DATA 2yzdQU2eG2ITaT6MEGz8Hf4DXxa4YbJoenF43YSOB+efDnCoFEBnC/yMOx647eBLJ/umdQhQb2LsxS+jxVD9m5XklZY5HjbF09p5
# DATA VWP5k7nqTJGI3YlEMTqVdbP3zVaAXnj7NJgnR+R0J6DuzFa9dBL4TVSZGtr5F8+znbPl5sufHP6+Z6ewn8xH6m4GMwlbBqqeF4qq
# DATA lsyJYzOJzok2nuAPa7yQW6BqVibTgToSApqZml4GmzkLWMfqIkNXBDkk6MB5iiWYqeDfcOkP+6PkYrjntgGJoJip6/w06NCaIvnm
# DATA uJr0NqCMsyldRIIAc1I7K3E7q1MFpA2AiyviE3W7qOrqdmE1ul32U4CuKfl2VkOeoybsD35//wPuhPtIaymbk7M33caq+t/dO3fw
# DATA X/U/599ba2u379x+Rz+j52tr77zz9h8kq9/GBMwBpUI1/wf/Ov/nZ4w7v05qruuttfp1FFmut/bPrw/611vXUUCcKTqjjtz1+nXM
# DATA raEev/zbVz959Rcvf/nqz17+4uWvXv3Zq5+++snLL5OXv0xe/k799dtXf6qeqScvv4a/Xn718rfqYyE4QRX/p3r9zy//QRX+SclX
# DATA 9UT9+xeqhd+8+mtV5OWv4ZVqVBVVVf4KWlP/9yv19Nevfqa68VP179+oD6lGVfy3r/5Kvfz5y182VfOoCrveOr+uM7+oTrx3rT9G
# DATA wAlM1fH+06ej9+CPZKgktfbTp9fzkfrP++8d573++++d5LMe5lUq8hm8RC0cvsc3cPjh8fNBfgoATOpPrYmDx6eD/uy43VfS6WHe
# DATA wB91bXNoFEpozNtrtq7j2WzSAD7xHD69T7U0diHb2mB21ng8Hg4Oz7wGWJhrFNPD5Gla5MOjp+m9hKbcfzg7G+bes8HJM+cJOuW1
# DATA 7iXjgx+q5edXI8X8oPBBr8gbqi/iEcC/NEhcs0/D2RGbwOv/evJ8UMxRep7lB+PxFwkm2VHS8rNjuNscK4Z0PB72C2Sps2MlYfcU
# DATA e02KExDA6VICebIT0Kur54q9nSR5rwBDyGwMzLWZ7M7m/f+PvbddcuS4rkVfpRyyxG4NgAEK390zwzP8knhMUjSHEsMh8kcBKDRK
# DATA A6DAKqB7oPFEUJJt3RNyXJ3wjbiK64h7HOfH/U/J4jEPJVER9gt0v4Kf5O61d2ZWVuGj0T3dPTOclEg2UKjKyo+duVfuzFxryc/G
# DATA ySCaguBJcdYSMAQ0n4B6knPNpn7vfcTMAZOG2Kfi/a3314sonHvH8Zgg5J3bctMd3hmUhGMUI+pLySi7Q3y/HaRkL+ltXK+kx0f4
# DATA jbEp7p1Q8rfp4q1HkzG/1U6JWykdheF8XXpogko/TS/4GK8o6sekKUDWv3LLT3AHJghhcu/ObbmRPnBPQDeBSCGbCAeT8Lg9VHDq
# DATA 1FnGlCTn6WE0s3PzLbhB3PSAfkDrKDu4czuQ3oa3Ws/3MEHJFSdbREQy+VahNKbBMWGdKCiPg55Uy7vAX3Q5OgqU8eENG9L7wXGY
# DATA oB9zWtZdKdlPFKbmvgezAB3YU9eLt8MEzb0fwB5P4uQhtw3fepvyoyoVBRaIOcCjun7uKEGprCpmWFXCEzIy1e59OAqoCWfA1ubo
# DATA HJk4fSbMN61Q8rV7d2Z0W+jhWeoeS28UHNOH+BhRYugVjrgDQICSf0ZrMFyFpcYVj56l6TdvvCNET71tji62jBdoOjysA16669Jb
# DATA Z/fuDKLjLN8yNKRFy+gt5vNCh8k3xWsEVvVreiHNn8Hsqyq6kAoWIuPpgHp1Lr1dGu025RV2LrW9ptrVBal0/94PEm8WUcYWM6ok
# DATA GlqGC6qUOB6jun1U9+vBuL/ghc/hOOZZRBjITnKPR3tvkAQnGHGwgxA1TO1ljMMbxKE05SCcgxeRZiKEgRfoW5RxrDAzRQ5TJvVj
# DATA gvoRgulS6xexP1Pe2zC4e3eGNCWAJc7yPYqsy64KRI9ltoF0M8UrSo9uvKfbPpeVTD4Nz9znkf07wWR2CNx/HPSXyJD37//mXSj/
# DATA 0mo617cxKKE/KV9OTj97rfP2ztuf5+3FLC/h5K/Yx1/OxZ/v4V8gB3/F/n0n934x734jzl0s0i6+cejPTw/iAf9830kjfZyG2oPe
# DATA 125TwoL0Rvbu2n/aRQauCbJixkN11JLKTmbF4RnVRKoK+lHCzpcDgYWK4OphSKNdcMphuXEYJCwaMCGnTZY1LrEDpkJEk3Dg9RbR
# DATA eI4SYHxMpciU0x+meITRls6fLgHekHn0vsYDaREQCByIp+NlxXt7rjFcH+rk8PioOHJbHLHOlsc1FAgG8DAcpuQsolHKDAvQ19OU
# DATA GZO8B2H40PuUbAXbwvQixSgczzjmhUx6wXCIVgIgCYbhfGlK+DfxIsl8tCoaIZ3USxZTAzV72FYVJhXvTSVphCpFORYzoBXgTG2F
# DATA sPGUMQzdALGGGCCJhocU9wTj5TzqM7qhsoXJHHsFjqgIAfZx6E10SKs/CvsPOXTKS0QcPs1l5j8/+39SVVZEi3l/UdqPZ5QO40mr
# DATA zSre62h/j9f3mVuDCrZEyVVaeAJZPcYrwgm11FAnypFb6utBRGPROCwxDoReCoCy1O00yzn1iTk3Nj1Dd5ga8fgIgjKs2b034pOp
# DATA wDxUpOxh65PFYG9cIWtip3JLChBOWaVejhGuH4qhj+JUmha7FxOG+A/DcJZ16qDfB/Yfx+gM/T5fP0JCEbgYQfHElUneA+mkFe+9
# DATA mO9bcKvR7WHCTYa6ND0Kic6Q4VGoBwkyn3cx2kRzKQIlbXcXqrEFGTebueqtuleGjwgsoognlJipiiFPXnIN+Tbl2GyASkEjgn1/
# DATA AxlgPBxkoRZKIn2CdRAgixXvNQw+socBTZLAL4Y0tihzpffgpBj/Jial0P6lpzm7OZudZjg7wuQbA/uXwfpXAPXzoInw/ncf9+JH
# DATA BF9+CqGcHltpma48wUOPCfHE43G5F9JcOIqTg3RCSY+eIN3HkyAhazioHmKl5ChB6OfgOEj2yuVZMAuT/cN+PKZH5BLhsv1DjF8H
# DATA tfbs0e1apdX05BektX+I/ew05J+UT5JgdtAjC3xYprINngSPJZloSh0kmh9CRaC8wCZVwnphOR4OqUAHFd8PJ0+CgxHSecz3DKA6
# DATA wp2kTMbffzilvnvgzx49ESMpRdPZYl6SfWAlPAFf85izqN6l76zI38eDKCU3vKSf+dXDcfjokLzF0bTMWwcP+iHErQ9/Qr0zGi7L
# DATA qn/pyzQ/JdACv3rQaMweHc4EHBxQTdCY6dUqNfw9lBY4qM0eeSlNaQaeVX8rFY3BYzrP1zSVV19WrZkEg2iRqp/lS4lyIO1RPpE8
# DATA tZrVQ5pKpZTOLGaV7sNCNR5gAqPqpGK6mK6d7MpjK5s0TE1T2Xm1Yg4qqR8zQsWu8TQc3MXi9SePVwrKxbcTEBNTSRxQy8CrDB7H
# DATA s6BPs8GDSrOpS6PmgGQcQwIIaZnwYAQPpB7NX2SjKFwTEylc1AZTvHcxoW6xzF99TF0bFnNQLzQq30W2Lz9rW6ameSL5oPF678c8
# DATA RWI3Tr3yk33rIpoy/mR/xYZ5Jn1Qq1a/nTO6FhndBuvC6/d378eZ6cJyK23LcLWx1XUhCvkvWRcl/yq7PnXNQ5VV/ixGXF4dRKjb
# DATA ldNRQl8Oqk9yyRFW/+Sxzlz1iakQqxZqnSqlTcYW/TQ8YOREbuoJz49M/z5KosHhEQ1DlTqXLNdNqlW5u8JFMs9sGgw4mTZSKfZ/
# DATA O9UGpTqEvgO1/+OtbaRLV6v4TZ2qVCDlKzwiL/7YTrhdrZpHql6lQY88GdVKI780qpdmaggvz+MZPT6qyegnr8P8CjBZEipBHxr+
# DATA bjLb8ysNvLrUqjSPT0rNCr7s04hebaicqjrZPxwTEiKTQNgVGZBfaUhgDY9SuVKtN+nRw0nwSJWh1uqPDlWmejH1zwkVtM6Z9nfL
# DATA XE2G01KdsuZzxSNrtc45WaO8+E1UZ/7d/Oa6vJle4qlapxTrxQTzT3LPeIIK1kVrtfujJ9HkqJQeHxmrYc21Q6u/KgMJFvP4icyJ
# DATA S7xfQTy66ioQpqv5VTLkEiZMe3jSK3stjOkmI+Kk7JTOtdWi4+JwOfn++UkYTtmSa5VmwZRr1aYZVky1rbPcJxWOXkhdtqUuG1KX
# DATA /mpd6lrzq2QQa/0QzSXyBeJxgdED/iMdz1eulf8+4XDIubVQ7Keb3u4F4rlUVP8uIPAnRehxYJDKYaFbPqkgGvQYNA184zB6FA4O
# DATA f1rmGAyV+xCdslxDKx9C24NqGhW9YYg2wwLKySmLC3qMVPDkkwpBmlgPjmVRJ2yh7fKjHv3H7H3D2LuYTNOD2jDx6N9N4xt3UE7f
# DATA qxByoNdwWXmI1bAma9JGkzqC3D2MjhZJaIBkdrUfcDTUSqfS8ZOsf6JUlQ6/Vk0lzreFTuH5mvTRigL8happVjOz5rvX27R6mAek
# DATA fBZ27kx2pdLwvTL8Ne1c8os8Ggzzd1HVoeUe79CWSTijWeFevUR2To2yVy1Ry9KwkeXoSaUfJIPHlmexvE6LXX3RCtNFMsRh8XPw
# DATA xXY4Ku/1ZgeY/Zf7o2g8WC0m31JB+LxUmSxoUvrYBgh8hRLC77bxdKUOT7C930YD3bV9aj18btIg26B/6/RvC9Cq0E5sn7kG4Jhd
# DATA vrtsAOrGwSCRwmgoZT6YzkdSJ3v+dN/TZdnUEv4qantSMXHToq3TMEDFwiBhbvEUGpAKNI4frhVeHx+QImKVlpNrd9C3+apnO792
# DATA FdepPNF8FxulylQjjh5ecr2E5XOeVBBbMGjPv067xJt4MWcVImrfUhH4doEe6K/tgZyWbCp8nBusBO7Z47ynbG6LDaiSsf9orJtR
# DATA Wn2hLsPRyYiPZWK0OqBJGY+iOkcHVJT50pSRPWFFtr/nMHalqVGz6n6+DCs6FrkGaTfs0lUPcVeZF3DUW7I45jh6vAPcKMxRaOSg
# DATA eVPUDx/bVVKcj+nuqLuH+N2KNApNL48sEGWyXt3BTcizXoDpBs0HdzCSnG145puPb8B0qx3C9in58dqr7gbQ8rn0ZpZjVj+l5Nyn
# DATA R48LcQPqIMFRMToi0HaLbZoG8mUSmeRtptNanVRu6Jq9oIBtdU9a8a0FXFAcwgUQqCQ9mRTikYOaNc+qNXiklK6QVXQxeDMI0lGY
# DATA r+Afj6LBIJx+kutAfyFChMF0/oS622MTB3vE0N2eG2F+kL2vcU7Xt6uys6ljF8JuwXR5gjD0E6yNSCsPg0k0Xh68ThArJr9c+viV
# DATA d6Ke3kP/bjyNP36lNKE/nG6+z1NdDsgPR+PUqiZ/d3tUsZTHhahUMWhVwOv6nV5udstdWE2izuuuh3nvyDn21cQnS7Fuu/t1oHMH
# DATA AFg0+U6WS6v3WTbQhH9VN+TCGjxT2S0+SSN2Fq0uzEQ3mENlFo3H5SQ+OR9lK0w9D2em1fUw2sh+wiBu+n9DDdBzhPA4vWIveMI/
# DATA 6YajIXIczFJCJeqDPYG2LZAd83xUmg9kWsZ1cYDc5PzoTsY434a1nlQoB+FjHsllAD+o3S7X2DdaMSILNAhmiBfz2WLOJxuKlSVz
# DATA Kt7tX8ayzRo0i2NuwTxOHmu3uw7LikXrgc4Y9JP/MgkHUbBnQbQWDWv7jzcGHexIQ72FsVdFFfK9RWGSVe/ExiKnMTDdlWqybYbn
# DATA pxvnn4VOWcfM1a7K/HzSBF2aPFbz3OhCYEyD1c35sV++fgpZx2JDfoa4Y7WsAIbN03J/qGOMTQul6Afv2XMp2zz9AnzWMHbVLhp1
# DATA tguuw5JGuRvzw2EZCb2wV+9mjZObUPgSplNTzbx72L30OxeXB5E18x8eyMmUTLlnvKSZlpNwsOiHg/Ik5maRr9Q71q2JceLfLX33
# DATA QDZ90IdgiH4TTKNJFjLK/PwhL4pEa37R2ZBTProvSjcs6cWoYsBD8DG3poIfVshXVuqsUYFRgJob9mh++tDMNoo3PXmSWzHUu7aw
# DATA Q5D+eI8m4ymvfWJf3sHt2ycnJ5WTeiVOjm771Wr1ttrghQ1Er8WPcGPVq3qtBv3Dy76weE82ANJ3vujJQJZ9T/i5mo/PQ3JBvGeq
# DATA Xq0PGl1sfLx3h2lPeLfQu7WWV+uO6v5x5/t+47hWHdF/O9+vtX6ae3joD+vDujyMLOZXRVPykOHTF7JDE3mazHMJ4rHa38Y3Zpux
# DATA yHB7S/zC++ay3XVq85O5ai86H2Q7eswegHDAa+FLswHPqpJu1Ws0ml692/D8ZnVcr/perVMv16ttr9ao5ytm0Br0wupqrbbrXr1T
# DATA /1Gt3Rr7fq3cbXp+jR6vdo7p7ztIuln180mFw2GN65inCw+5/N9qNJvVZphdLJumr6+8FKl2ascNvzaplv1aA68sd7ucGZURryZW
# DATA cck3+H7V8xu145pfH9dqNa/Z+ZHf7fz03Ua969VrZD5+Z1yrtsuN9o/8VidfvE6/GwbBSpLtJtVKd1Tzq5Nyq0r/HONjgy7XG51R
# DATA rUaXm03655g+FnLea/WqjeG6nDc2WqravkiGeoATio9VJPhAWfghz+8PVGc51FPbg2+1mq1eHRdM9Ike4f8dGkCzesU/+FZYC5th
# DATA +1DF2A6+1ey22u3moSCMg2/1hv1OH09w2Jl+HrTq/uBQlvcPPn7lQXgUh94P36bpwofBiLBn6T5vH0tpKCynYRLhWT2k7XQ7hqcK
# DATA dlsSZMqG9ANBk56fDzp3BAiY2403UvOb74XUp6OgJEkXluYOi4EwgLNSu9I4Pim1JRDGCaudcrtM77fGt2immk+xGCi3YZ5qmNUH
# DATA dAw97ydyd81yqFIgJ98A/9OPsJPo8QWWB7K1AIkAFmCRBK2qFwM3HkK0xY0Y+ahAdSOYzZW2tFK088Cdiuyt2BjDhutEKk9W+/pP
# DATA 0NU/fgW792iQiPpz3kk+5Q2Q3l+CuMy7e89sgax8ugiT5QPeFxAne+m+da+5+X6SBMvKMIkne+ufuz8e06PWs2ov31+FS5A86mfQ
# DATA wyvYDki55bmld8v7+JUDO4OTcIJT3iJw9m4w2+NEjSo5Eyc/DJclbxiMxzDufe8xiAPov5KAEPLznrIHkgloX79NVb1nZeoWuM72
# DATA D41+Meu40EsX47H3qrcnuaiMghQv26dL6golJVcOrAwceDj6KZwGTOt/6D3Bkef+iHKl3nCRFPH4E7vUfDhfiq1EaR/rx1N5XP9w
# DATA qOoiV/50Q/lLkm9YyfQoGi61QJapFmyxWVOWIQ6Jr2YyWO5h8rxvmiIEFe5f7n38yrck8vvxK5Q0SIvCMcRgK7hbnc6gG/HtsJDk
# DATA KD7ZmKaA0QunOV1M9qLBflaa9xaTXpjscZofg16Qfq3o2sw9OlCbSPeEFg6JCy8GvenjV/D1NnXnaHqoj7nIGZdXstwvEmT/hx+8
# DATA U5Edlz/g4yH0HSxw3mvg4vsx0vmk5D1Gwk/QGPJoYHckefrNcci8Gx+/EnA1BBXs/gP3TTLGN51f9CbKMS71x1H/IfUpbD39MJqE
# DATA 8WK+t7ePPo5MJeExgYosU5QOFOYJv6qqkKxgfUO3AmYTeLldT/EUG5r3hlMUHG2DB5hQbwLCkDePKdPvKM4WSiNd9CYRNWTJC4+5
# DATA 2e7RY/yxAvYZ+vuGbMzaU03NCdF0nKZCP4JOSDRf7u1T+lPc8ERl9S+RvR/LgYvgOPyEMlmhB98M+qM9tfmTXzQm0JwGQmrHowtl
# DATA CF+Rnx9/ot74FzICRin/3eMb6I36uR9/oluJ6h+748EAui/py/Ulc2by/RXyKuPFIExVNrIBkX6l95lNcvP7mkQfLWxtfUPWHnCn
# DATA 3VuCF9Q8kzd+vPNVMswHUhwaYOQzzhs9OdRZ3cseX9M2bC94ny7OVVSV/rxDdVAB5C4C1TS13TtGLqBSfNdbe/uB9+NKhT8PSuvu
# DATA MA1FCDhFMTkfPLxahZFM56oIo1v2jKlWsw99MRvozeS5Dfyq3l9T297X73E/lGckLd7Snqrt7DgTSoDiOKxwD38i/+bN2yx45W08
# DATA fpQZON+S6majn0ylmIc3N6E8TG1oUkEjIpEVDPDxK+t28tnZ4t8lY/xRMsDNIMln9iC/65FYvq0zUT55Y9uogiAZG6+FX7Zl+0Dl
# DATA 5WNQgU4Ie4i1mSxsspwN9akzoKxHfyV8Nz2iySCgj8cw3jPvpYsFK9O9ZYNdHZoDFestC2aT2Y2yHV0/gKvGQ/M3NZLLDeT1aW7F
# DATA YIxv0d+Lw710zbeFE9VUP1cyMyFzyq9KLXp/+7eUaxgEjV+TPfoTvxOfhMnrVHl7poqpI6RM4qZfmXuaUBIKznaNExN0X/XQszoE
# DATA KjVvdHTBNg0mbwQJEF23B818bjJL5LLse9/5jrens3b3rs4JMsUJGRMw9Xb3rioK7Be3yLIevfkvOAvS3fjjvpTl1i1pKAV2sHKo
# DATA q5+/ZHAH3/bljixZqQ+MjtXMIynGI2lD3GASkd/21T0F9yFpsZVyDsOUHQe1vG7RNZ2R+xH6omUUKI5px60dOPcQvQh5VGZKlawT
# DATA 2c9bHG5UiGNv/+49xowfv/KWORSGbnJrD7Dv41ek61H5vyvfeQ7I3X0ev4VtdXv+/i0U+N9/V/mY/jd9Q8+S43jOoVYvmHs1mrHc
# DATA kgT4sBklQA+tfw+Bp9v5W7N31fhd//Eb60GdoR2e60+kc8sMMDuQ6Q5mu4PZ5x3Mdgeyv9EHsr3cdmN1Dvq5PqhtImf8c+4E4Ng6
# DATA vv1gxqx78GzRALIm+vR2djtvK+Zzcs/Xee4X5VTjecQtdqCU8y8R53t3aKQtdkO9SIZsmJWKjqx3WSt4ciEY87f8QfXi4pV06X6M
# DATA ypU3Lad9nQ0Vx773g5W1L4aphAcKB/+tZ/gLl4MrYHaPm/aA2h18MNRewEPJfIlNxeb5mfAGpKOAT8Rqi/LUhguaFvJx5EWP/JqH
# DATA qK6HOQil+Snng3cpRXFS8X4wC6d8znfIZ/fpIXWYn43Vo7RGsDqySU+2IbDgE+6mN0OrgRKaKt6AHZl3vEKMW/MI8HlizjahBQLZ
# DATA RziXZmh4/grHnGFwON3NyhDe+wsT7vWmuMzsR/KOiH5azAAb0ooHLMU/pgyp4iGCPNRjBkBqqtsQXI6ZAmC4SAhFLFbZEL6Zh21N
# DATA Cg69OfR2HnrLW5jj13H8OheFbRsB4nXx7jzAFjaLDgKvQWwTxHmGgefZcbxtc5fY3efZdHU5JMfrH4w/sCiituToa9zYGIQEx3JM
# DATA QFeyigLuTfbvSExUd8Apr0ehkSQ185wZrrIrHBXj7R+VJm8i0lzYVHzeEIWLk4D3GzXVZpJwxruPKjKy3+Y8FrIqUQhjDvi2Q0b1
# DATA Uyaf5oLJZr3SusJsSmSEftZRGr5wRwKtKlP6HpMp89CdmAf8LHM+3nyvduBX79yOFSos3tNU9zS33FOrqpvoQ3bXbclWVhSF1XVt
# DATA qlUwejDrBnOb8ohgAz/BQCKZ0Ht5T7Aqp1oNhffSppldkpEnOuYXzchPz6UGbksSmD+p2pJ1WjuV7JLeoWau3LMAZ4AJmTUA2NRU
# DATA DBql2y+oVCB+MYDyXXKGND4LaNRRa6v/w8eGU+75DBSNo40SwZEV7/5g4PGZWAULUu0+MwzpvYM1FMXqiYmA8bQL0K9LoJdBqQBx
# DATA GnHwRuzCoLfNFuMx/7jAMiw59SjR4P+HaSjMO0JiI7w/US+iKhaqek0ipW0eC7YpZ4FgCYAFQ2mMRJjXRCmmhVSkqQx+muWK8foY
# DATA BPrWKAcf2AuZL5MrjQd4aRJujW8+arYdoAPODjifB5wLAMkhZ4ect8Ph54Cx8kN6G3eOVDjzgoHqDRlsLnA2wrkYnjdmRHwYzqlB
# DATA p0dCbZenXhRtsXgIvxUrCsiMKVH4EIsguRCfxXZFaQW1ZfHOqM78c5rIWXd2ynFdQmaGpBIIBvuUwLcYSHaZDDseDrH9CzR9PBak
# DATA 3ig+oZ89aiFxl1zXFU+BC1BaUu6O4XcxzsRDHhi4zi36SolZcXHyTm8ecDTzfgJ3NTaezpTILto7HJQL+oRxQKR5QiNWVjJ43jJP
# DATA GWRDNEumBuOUt4sB6aCIR4TFUj2qDajxRjSacStxMeWUD6UwZVJxhBEJOh3J3ElAjI6XxRNCjXPFLhgAFTz0NFPIlnK+ESx5JN5e
# DATA ULShhCrRxrqMD1T8cRiGVKxBNGRqP5rdAaiB4BB7GLEPgcxqLlswWEeZfkFXxC8MAb0PWc7HY51CJMjIirVpERgkU9QFMYiut1iK
# DATA US/nsGdsEt1SyA/CdE0BBVbkTHiVUNWYOqFUjluegBUeRjZGF2Svk4TrQCyatKRxJJTigkGEs3fi6ASnKjJJst4PwP8yoEokXMjY
# DATA D8UHzlsQmOAnHkrEVYeUWewM1j2Rdwqe1FNpTXU6jJIJL46sm9tyoT6kupH5OLR+ZzhGSjDJsK1TDzLoOVv8TiV+LfdTfbA5EhRQ
# DATA 0/MgFSzMo5P3rib3pNGVxR4YSivJbxNDps7zkOExpgYEfKmlg8U8wrARJMzTNVHMk8x+KgMK9KUkbEwIAdfVlGJjaf9qGp+IfaKX
# DATA UBfBGAnCVl3gN2JOf459laht6YtUoBlCCTw0sm8TXGLFFdD5qZWxpSEaG5GuhKcLCTU3VR9hJKowKSE1OQ5IY0dGsMIgmxuGeYow
# DATA XRbZZM18wqaVtXC+YOZvINp/8qRkNHTmRxD5TZa2gs7/d/aL09+ffn36v06/UBo5X5z+if7/+dmvvdN/haYN/fAZ/fvrVemc/0E/
# DATA fEk3fYn7WfzmT2e/Ov3Coy+/NSI6X1Gicpm/Qmjn52e/Knlnf0fP0TO4Deo5X9Ob/sAyPv9AP4imzh9Ovzz7pc7Mn+mW34tQD8R2
# DATA nJbOCzCbwaCM40s04PTozzxHmn0UxpROEvU1BKt4bz6ajcU/j3lEDGVsSEfRjEaLsRWN0IMjVhFnYRYzyOZC8Xis/BO9VNP8bhXV
# DATA wXKiSk/1FCetk5/f6BHkpoV11rXM9cnrZKZjbgWkyy4XHxgL37S5+x35zh79ihV22K8ptx6rza1wpk5gZ8dmu3qJHay9h4w+0Til
# DATA LMTI4Be1h4BMGoY5YDoif8L1yHT76Rwz1cJuZS3NiSTMoZRovqKvc775bQ5orulZz0pm5/xiOJ0dhwSuAwlowZ1LAoCXJLh5Y87/
# DATA Wnz/Tq7/op7/Zhy/mOdqPWQaPM9f77oOMR6rBliKJ//qNeVdFfKg101maiVRNR7VWYKXKuGbUKomVXVT8hQFtpeMlvPRhFORAyZc
# DATA QbtK8KgmyxYiaSAes7zMAiu1YEmfo7bnKj4rx+SGwXEMr6C0ZnSO8QIRN2F3Sg9qxKDO1R1meEEUixD7AYw4CaZzOyzWj2dOY8dp
# DATA 7DiNnevU2NnVq+w0zdkVJd8w5L8M4r8KwO/UdpzajlPbcWo7Tm3Hqe04tR2ntuPUdpzajlPbcWo7Tm3Hqe04tR2ntuPUdpzajlPb
# DATA cWo7Tm3Hqe04tR2ntuPUdpzajlPbcWo7z5Pajt8MLqu20x42h/0XSG1nde15J80drl1Ve9iV6fG7Wq0cQ1qzUaj1RquT180Jw85Q
# DATA CRvhcCNlr8+J1ltMA9LnVH1Jhqkyao1WXsSnThW+Rhqp3fAaftWDuk2t2R3XOlXPbxVUe1q1ZrPTW1XKadS9Rq37o1q3MWp0jn2/
# DATA Oam1a171R7VqfdRoH9dr+Sz0/UGj11tTiGanmhWi5ndNIer5BPyuP2iuKvZQxXqNtj9StWip55gHVtRzWpdQz2GLtdRzyPhz6jnN
# DATA Rie4jHpOcxAOa5l6Tstv1doDo57T7/SGg26mntNqNWud61fPUTZeZjM2fqEuCjra3eZuWheoqrMfKXWPT0odRlK5NaZmf3S4s9JO
# DATA 8W0qwG2HtgRiqLtwtOBq5HbsFFfldtREs2PAKtr4kHdyjIJBfHJQ9RDdqHq6JXMCPdyvV1+hw+4Gmrdl/SRX64Wbcmtl4s4LYjiH
# DATA G/YDrHorpZK0LlIr67ZbUlZDjXJtuqNkltEw+Ts/lKrGjM0qPrnWPgcj5irPbkxVGD15AQpxKjtOZcep7DiVHaey41R2nMqOU9lx
# DATA KjtOZcep7DiVnZdLZScaCn7Dugcs/rH9TWznrvKYynHJbyW2xf3DJ5ZMz2OpN1TGXU4Gp45MMrfoCcjvfPzKrdV3KKM+1A5FvWT1
# DATA xuwWdUCD7mKce6hEgt7DMS7p+Qzlx0s+naPfWsxSxfsbdQbeOpTGB8/Q1mRQJgtlfQP98Oo2j39FVWEwsykqL05V5o/mWZlpdPz4
# DATA lXesk3emGDRcqhLIRLdwzscdQXdH0Hc+gp4/EObOoruz6KunBjfybT4PZ9QLNp7rLTY5DUf+mIAWxpxmbCmK+DYahEGak27hE9Fg
# DATA toRyEXualIYzOSesmVR4K13htOyuZ9C5CMzPCF/O5HyKEpRehRDqTPj4eky7iPytOQyqdlmt8tcr7AoT5E+KDV4Rh+sfMz5zc4W3
# DATA 24L+M+R0TPai1KrqzSzvBhAzNbp8znO8W3eY4dN+aoWhHYgShzsxoMl9TO66idBdDamc1vfU5813y/F6ZrnjT5vv5DFX0cz2w833
# DATA ybjN5edPW0jl5aCppnMXHGqzucPFbOFyz1kC4uc2rWv2C6L1PNTpeYB80nVerLMC2SaH9c0oIKiaLS9ZcG3852/+uylHMeNW/c+Y
# DATA ohRjzjiYZfyraimR96QlC1AkAKPFTMUwBRM8c1GDrTQiK2RRpmA2I5tkfl0amNH7aBI7ncvxf/CxzsF/pHlomauaFz80yewJGbc6
# DATA LK5iXnbPzE4+666RHaw2gTNcVkUxNaOPXtIFjgWzpdC9lhBAkbX1Qk2UGepFG+jv/+fmBtJGL83zNpqBDDnVDfThSUx9NKGBzdOn
# DATA /FIFQWhMWkwRiSSXNKt4b5OXB8iZxMdCSEFlYMIBEBschTysooFk/7Bqp1CzW6jWevpWMSW4sXYxw8JFm+Uf/8fmZlFDjLSK0IH2
# DATA 44QmI6bnTNVEWC7zNKfHnK7MqyyfvFmAjjUQ6CAMvkMaw+MT1UR5HMnU7AyLc37QuhzNAaKfvpXsEt1YQ2Xj8oVHuF9vbik9xktT
# DATA fRQkE493d2VD3AmuiTjO4Bhc2NQyR9QwvH6BsS4Udz8dCJVGyOyx4JkOpxDBkRZQs4FeyMod0Vw4ObA71v6ZVSeevn2yYtxY6zyN
# DATA B/q//3V3D/Q6nGyYiEuweMAnjKspX8lDhbS5SwVjZi8PvMmC/M84SLBPbgb6ZFS09yMBj8rBEESChoF0G7T407dELrsvQlf5p127
# DATA yoN4OPd6MPsArZMNa/DxPaqiCbhswBnTJ8+DyQEzQgeDnwTYn6MsPkVjJYzHo0k0xnkD1BRYKgipf7qIhK0GLIhMrCINqBmhr6Cr
# DATA 5IpxqQbKg0CJaNog0FyR6r73Xqxjj5pTiGcfKiYYJ6LKCAcd8yCuG1YR/zyNdtDLQe7ixLldKO0SoTQXOXtJImcX1et+Ltgdc/sv
# DATA t8t2y5ybHOkcWzUJUR5xUGujcvdzygL5ApGmnccNbe97vA4V79VecuVa3mtpRDcpeq+WXN1m2LEl+IJJUMWrGUpsDiaVJHYkbJAn
# DATA sQlcZEEmpdqnAsITiHIbmr+soUveIhX5UtACUjLYGSFFSItc2GusRvFzs01mfJqX4gJ/D5Gu6RFEA0VgXHh7DBW4xSyohW8UZ9aB
# DATA oRMFrM5IRW0mUY9jJoRY59JamPcAfXvYiAu+zeOcPchmNqks3q4KTtRp1uGFu1DXFmq48jKBRzsJBx8dfNwZPtq25tZh3TrsU6LG
# DATA jSD1etZh3xXdT5spOlM8fDZKFTehEs57f2BefGwwt8ypfsrktdWtK+uF2UJStjy2aW3RXt6wV2s23V8ItBeWEjY9lQv/5mLam54o
# DATA himLYdZNzxWjZ8Wo4MaV01wr8CYr5BTmNIgGbA+y0PTqHU1fqZpF3Qv9ctlzKlri6pypVjovLoLjkLnW37MRlad172lQtzGVhMz0
# DATA q3dQEedNBZNlrgO9uBLiWGiasxLqDCN9qpBqPLbfEs60P5EZJ0PwUM+kjIgk9R+zWrVgqECp0TN47g09kGBssd2zpwhCeAJgILt6
# DATA 6iMgcRl7ZN1xIKFl3ldOOQFxNxZo1BO349WGy+aN64PGma1lewuh46nHKGrpQgufrwH+zUHJljggUyHFk5w24H9XIn5fn/6J/v3j
# DATA 6ZeQ4fvSwzeW5fsaWn9/Ov0Conyr6oD/8/TPrPj3O3X3l6dfeSwU+NvTP5z9n6e/P/387Of07B9Uol8pCcGvzn6Ba/Tb12efefQF
# DATA ioQiBAhlQuRBnoNgIesG/tmJAb4IqD83dg/DE8IOPImeBaCuVSIAGNUnQ9BH9EDZpWVAaODDqux9Jasb91jzQA3PPT1o6TF7MePX
# DATA oAtxegQy+hI/CeeL2VYJwPuguvAGixSbXag/OwHAHN7Xo8RN6/+tNsv1qf8xwmKFlezWnL0V9cxvh8twFoWENvT9b6oLHliGIKEd
# DATA J1csA8jsYSwJvZiz/1dntKiLOSXAXZvw6qUAaazBIjj1+Wk0xKDDYvAs4oztckn8CBw6IZ9dFigPwAorpMGtP8cWhgVT/8uPqdp8
# DATA oveeaEOTkCohcda4wTQuOpquyALubpabsc5Kx3tW4oC7F8aJBDqEcHUIQUsDXgoYvBxBwBsDBdeACXaCBBdGBDcLCMREi9VhYMBz
# DATA 06uuQxLQKrVa/tqQRS0uxuGLh0vvKAkGi0CJ/qXZ6gNoDPNrbCw1mF+UWMqmTyzNH3PoCWttTIuYzsI+PL+BYjuJAxq/zszcVOBU
# DATA 9tFRBQ4hX8YGWI6HZRgnj7NkQxUPLLY4PhsIckCMjhXwVB6UthqKP0voUsprqaq1FXyTRULOLN9oqq/ivRdCQE4uyKa9BwvAkCRe
# DATA HI28xZSaaS5n2PnFqZMRdDKCTkbwGmUEd3ZDO02SLgqob3SOcJkpwlXOEJyqoFMVdKqCTlXQqQo6VUGnKuhUBZ2qoFMVdKqCTlXQ
# DATA qQo6VUGnKuhUBZ2qoFMVdKqCTlXQqQo6VUGnKuhUBZ2qoFMVdKqCTlXwuVEVDNvhYFi7pKpgreOHjeAFUhUsrkDvpCmYF8/rNizx
# DATA vHbViOe18/U66IeNwXCN+l7Lt9X3Gpn6Xqu7sW6zhpnUqh3Pr7W9Wq3hddpet1muNX2v1qhRe9FVv+11OgVZvnar2+l11sny5bLM
# DATA +zBX80svtCQPa22T32ZeYLIatvrtNc/7vp89X69mkomd3Z6vyytVfTX9rL52e77RtPJft+p7x/c3O5bkY6Pevuj7ay27vWtZ/us7
# DATA 5t+2F2lbfryx2+Ottl18W+xxx+qXR1TxW92Lvj9fe9UdXn8RkUjpJFokUsYySySy3w4G7VpeJNI8YkQi/Wq91+zmRCL9XqPdamYi
# DATA kf3qoDoYGpHIRr/V6TQykchhbdDqDK9dJHKK8bycPlxm6xxyhPI4vIJ1B98KdWjMxfjBvFYjwhz0kZfRbAbT+jV7WFSF28lUwF2U
# DATA x/dWKvadGuXspliZy6he9FC6iNKC+h5VJY93rbVKy1I19OxqUbd5eldLvm70rBX75HOB1oKg45YdCmo/gpSjnNIPk/AApJebVRpN
# DATA PZQKxd0C/YqNXNraXhxMMU0meHDFTAQ++bvUFKfgVCCdCqRTgXQqkE4F0qlAOhVIpwLpVCCdCqRTgXQqkC+ZCuSqiOMkOLoLqEej
# DATA Os6YUZFvy1d9kgWVoCQX37UZBdCrbtHTZAtvYUPkXm3/1sev/MdvKqx4eH8tzwA/syfpBzM5bIA3UjL7Jh0f6fz755LO6+jxfHxp
# DATA EkwXw4B5+uVUl5xHpO48k6NvOFQViORC+Ihu5MOfBAdScm05hcTcGR13+t6dvj/n9P2aI1zuLL47i/80Z/E38nFe6xl9YUSM+SBy
# DATA dtxb3Mqrhp/z2dPH3ARXp3g70KiaLAz5gKxCnXuTyb5SSdQ9dMoBkIzQTydhhjVzwTBatpt5JslJNJV1r6pineRVIMU3if02/Otm
# DATA PUXjlG1TuWi+rURM1u1rJvd+c13mfSvrnVzGq5Xm5qwbf29nXV9UdrQ3CI+SkKbq55TASsuUwL5mStBaW/11u/Zr/pbK38jQqXsJ
# DATA LFoGiBeVndPyuKyHSHcm0pv1Efcc7MO8ab6+y9CrIhxZ7y2zTm7fwCT7Qp8vzR2mcxlK5EmRZzQmkaXBN/eWIuWYG5c07wDzV+jU
# DATA aBwhEKgAIuZ7M4ENgwhzP34MHMJMqXESLMXxSHOy7081scbRIiCPMw9DpgZXxBaf0gBH8AtH6xUpyJoc7UDg+c07sF7wig5ZO2R9
# DATA DrIugCaHqh2qzqHqzdpKzxPzVb4XBKa+DPnVD6G/Z9iOsIqdcR0xnwxC4iXD3yTSxeEkSmdMQeN9aNRVGLwzb06IyNxJyMqsJU/v
# DATA 2YBXCmdYxk/oEdhPEVHnFRxXyK7MfeT634oU9dEoTqKfxobyRjH4B14aDKGvEyYEipiCybRKOoszhnSmKGLSKDWLCIN0yZ53FE9C
# DATA kPLwbIJwX0l0MoSKB/eStybHGgFC8GCVUm1hFUGxgWOrwoYpQw7bDEKd93dAzJMfALF1QrH2QA8yGxANJlpMAwY2ZFcV77VoGsOG
# DATA 6Bkts6uBwDR8NGcgyUsqqCA1jsYpwlZqhFUQSExgwi+zhELXgYm1ZfsrWxhhHB/pEn6AE83SbmJWuTlbhAVZsH9EGVmR0V0QCq/x
# DATA UrHl84ifPhRLy/yG3hQp9K8p878OQdXOhdCMpCx6ynJhHp8Fg9w2qneebivU+0LnJb0iXCrKLHjq2YSHMCmjsIIJ/Wwvaw8OAGbg
# DATA NJgbwrDMH1FdkMFSGWXCqfiUqMqwy3WM/SVsyjhCk9gGvUwRG+fcPKIE5gQOowHUYCveGzF3Sbg/w0wGEjgFGIcY/BIrNysKSIys
# DATA zuV9NXnpBaqxFxaDvllPMZqk5oo4iaVc0CT7anKWf55/zE+99OJUblpV5SmQGs+ysYwVC8RyM1F7RbP/VO+rGeWJcbBU0uF5qJLS
# DATA SHi17/TZhbJczyCayPhztW/ANsV772nfgTLNwmk/Gl/tW3gP95u6B+klNHsEvdr3NUXAYhiaPUPU8RhLTqm35d91ezG+Ng3ab978
# DATA yinRuqnV7pTBbiL1jZ9IXVR69vmiEDZ7eq9Dw7RY2VeuYLqG6fh8/dJxTkFBOIA5DJnnFd4ir/t88Si/iBSiO8oteLmN5RqEZ3Sr
# DATA Ui9mslFZmRxn096SdwSG5mxOg1mYF2ACjK1WZh7apymwzR8rrK2YNKXzwqw0iyYUIgkafwuBbs5qCb0ch+cTScMmJ8FMCzns1AZr
# DATA WvT9JOSIeo4NOw3TVGsVvkTQLVO46gUPwyQnb/Uvp19Aderss9M/KQ2q37PM1edn/wfLVf1v7+zvITN1+ttVcat/hloVC1JBx+qz
# DATA s3/0Tn939qvTP59+cfZLSvTLknf6b3TLH+n7z/HdO/3apAbVrM2CVz+HrhX912lavQhKtmTDeB7BBjIwpsAOWO5ZXAShrYg9wQCh
# DATA CdCVq8EJczIJaUw5aMHj0lAJ8wzkUowxTvbXikYejRwpR7q2Sli9hg206CchBgsnYGUDUBkEblq9qtgi16ddBUroQeG9ayWr2MTM
# DATA jW+wwV2PWBV5vZna9AsrxSbheBAseR8h2cfD0AlWndduV65T9Rq6AbfALExwVpQZ63Ecb8gC23L60iPsDi4TtQpibcHT6/0gyz9K
# DATA wkEUIhoNjQIaU8ME0a5sOUWNi9GU4NBCatibLFIZzwSGLUXVux/NwhUVq10sdTOeKXS9Z6VetUshnG6VQwGXRgFapuoSzv+liDzd
# DATA kOO/cr+/k9vf1evflNMXY8yX3jj5Z9VZrkN9Kl9EbxSOZ0AnBDwgwWwylxU4GS3nowlWZKXoB+JqQfSOEy5z/gBpaVSLrI7SgAk1
# DATA o7cJ4AfH5CdTXR2JUJvx1gOsySYL5lKk/E8iowu0XXtK7Y5AhCnEEnXIZ7rEEXPuNzhzCXFYgIDlidgXpAIhyuj/gxy84H2AehOF
# DATA kgLilzCBAqSm6B/sqQDO02vki3kMeqg+K3U5gSknMOUEpq5PYOo8P7LTXGZ3qHuDqP0yoP1qMLtTknJKUk5JyilJOSUppyTllKSc
# DATA kpRTknJKUk5JyilJOSUppyTllKSckpRTknJKUk5JyilJOSUppyTllKSckpRTknJKUk5JyilJPTdKUq16o+W3L6kkNRwOm4P+C6Qk
# DATA lV953klHyq4Uv+XV251Py41yrdPxas1G2a/69Lfm1eifRtejr/ka6oedXr25qgfVbXs+VJ/qXq3amZRrPv3TUF8LQlBUydV+b50Q
# DATA VK0rCVP5I3LcWvqobkkv1Zstq+mVDpKIEuWFq8JGEDbDlYw22jXP71Cxm16t7k/qnXKt0VTfVvIZ9nrDtfmsr9pXtek1ms1Rq1p7
# DATA t9bwvUanNmpqvjhLA6vZ8MN1Sa5abKtBOa3XftRtTKqe3yzTP7XOxKfXULN08Lnsd+jL6g+Fl3Y6rbrf3/LSi0gdSQ/RUkfS2Syp
# DATA o161XfMHeamjIf/Pljqir8GwmpM6GtYGw14tkzpq96iqAiN1NAj6zW4zkzrqNJrVWvPapY54h0mZoYetJaQym5991uAJPfkvdXN7
# DATA MmBrGsnMYJvID3uu7M07qA/lgnAtE4STpbdVgSIr7dWAPHtY2TZHD4UPdxUn0kjDLybgXcBfb3lsu/PeKEJktaAdC/QEQm8uT6Fx
# DATA 22jVtmrafP1sLo5TEnJKQk5JyCkJOSUhpyTklISckpBTEnJKQk5JyCkJvfRKQkOlI8RHr6jApZO7w+/KpdFyIKuHEPshcFNKzU9p
# DATA wIiSry7N1WVII7K6rNWH3kK6rCA0vEU1dMT6QB9RDuXiSV6ISP3+gJLnn9O1P789BSkSwAK9j+9brr3vw3gejOV8H9/1bjAfVThu
# DATA sDe8dXIrvbVUN9s6Q9lJFndU2h2Vzh+Vts41uQPT7sD0Ziq/5+AgNc6kDjMzD5ZegN9z9OZzZj4Re0YLGIpw2E0JP4M2bzyOT7af
# DATA 9Z1Ej/j48SyJ46E+fwyecdNRyf9iK8oiCdOn4DYnj5gsUZQ5VQnKp49b3vfSxQyDajhQPTpKjfIRIRslbJSQw4N1gk5vHM2xiBPT
# DATA 5CFlJmwRMukni0nvENww0ZTPY6fmUPUQwd5jPr/7EUK4OQaThDndhUE77ccxP9FfzECzLeeatzFovw4MkSxlH53HLior2hAk62AB
# DATA RJLcqtMwHKR6OJPypvNE4DK14ygeD/isK3JOhaU5MNOBo1WG+O2IsjxeMlG4qTbTdsKswzTpOJWuWdG5DJjIjeM5ik6XevHJ2AvG
# DATA acwHg7dShL9F5s1dR45t01vDxGo8JmzuMdrk6tI3R6k+RX8CW8TwzOQ+Y5zvxThe8ZhRPRvJ+9iQEoIePRrzyVycjU8r3uvM1sy2
# DATA 62mBGpgDZR6porTBABuBOC1zDFGx+gfz80jdueY4zyfkSAyvILaj4vy7h6M0eBl1nWDCryNHx62jKOH7i7k0LrbVzNRpYOGJN+e9
# DATA cWUcKRUumMVPQVPP4jipYTR/KOlJfIVTJGg4tqskMue5g2RyOV7z14SIGlVHnf/CxObohFfNbP4BKh+NN0RwWkanayA0z7QthfAI
# DATA TcFA1Mv4CK6B09wwMzKomaq+h2EWPu8aKM7v87BvsJJik7g5JvBvzkHuLBE3o3AzivyMomhSblrhphU7Tx82Tj+ub1rxAFWRyeFI
# DATA dvSU4rnnBrwJiVIJpNFljnx5e0fnyWLqB8yAZS5k6hzVywiSVjfLemahPbrl+/qLt/ft8zJrP2gynLuYqXh21uW50bSy3N1VQZXj
# DATA jaxQMp7vkEt1eybxqr7nINVK1uzKrOcVUrdkTYKe9HMuKrlDJvWDJpfmQoZrK+3zMupvy+hGIVSZv8JbWT3txVVDla4WpXmyI8NZ
# DATA +haNLdQ7vCMzFy95rc63PWO33oQgderVG+qeE8SnaZZPE+nwKMFAyU9pySxMv0U3i2/k4Yi/Kh42mZkakdOI2Wqjvhnq8MbwkayZ
# DATA 6CkDlsEwqUdaBSozpueyxjJNYJuKVpk8LasQmPRn0xLJnTp9EGoWtB1UTr852Nup7zjsvT2a74D2NxJoX1Rl5xkTofIO4GyD7CoA
# DATA tUVomHQw0BFswxcqRdisQvNM6VNfCFpB/u8VaxoViF6vWtFohSp3rZ7RDuS11j7qjMIW30IQV8bBsGQUdBhlLdKRAlgFO8VOcWlZ
# DATA tVv8zqh+760kwroNdilyFJEuQaM+egQMw9F/Oc/FaodRHu7QBBKzwHDdsoti1RQiU+EnVQcZeAuXgjx5AEPTUiuialCLya6d7wdY
# DATA s0LOCd8Vci60u2ZRhXLH6xemTwjHqF6WURqkOE6G7dnWahHTp/LSE84ibskwuv2OueVjbdOY1X85vw+wEqQW6PT0OcyTowb5hT1e
# DATA MhmbVT/KoxKfxAoEFsE2Z5Retq5eXxruTks5iIBbHzo8lnbQP51+cfqH06/Pfnb6JUR/Tn9/9isW9YF60M9Yw+cz+g3qQr9eFQ9a
# DATA efj0T2e/gtzQz07/fPbZ6eenv6Mff8kaRF+VPPr0xelXZXriSyTt8T1f0z30DpEW2igmRKnjLZ/TG+hGJyj0/CPqH4K/jNeJeTRR
# DATA amHLkiwI4pIMtGp3ahIeQX9Z0znLwr+yV+PcEyZtzqlM02i8VUPo9VEgrAYWZbjTEbLQtRoSblpJaF27XJ+aEG8IGMUzc+NH6sJ6
# DATA TaFhlA3Tb0VzEwm+YjUhETVmvCCxIkvR52XXEdqlxa5cTei+J8LrEAIvzxe90LS8RPAj7KGdeLITvOK9G5MFTI0QIjXiMfjeQemB
# DATA NQLm8AAsC9RmlwCfx7LpI0H4cMJ6jBKsY/AlYo0giS2KB203yc0gZk0/e1bSQduL4ESDnKe/iKfXOkGXdPAvR+jsppz7tfj2nVz7
# DATA xTz79Tt2McvVGsg2ut5cb7kOoaCsZCDRogTS1TzPEXHDZk29+U/nd2HKzoecWE5ENyAUYCL+nfVNsATGaitqSyi/ZRJMqXSpKbeU
# DATA 1iQvMkOTGQ1h0/lOskHAV3Mc5Ec9UErDhEa7zOlHstyvF7aQDJPJsYiRUQBKQqkqI4m8FEHlkuXpY8j8xEORLsaLyBC9B3MUO+KI
# DATA RzT0qFc9FDWUExoosGcQfZA3GCSoOx0QdepBTj3IqQddo3rQbj5lR1Hz8zHvDYP3y2D3p4XuTjvIaQc57SCnHeS0g5x2kNMOctpB
# DATA TjvIaQc57SCnHeS0g5x2kNMOctpBTjvIaQc57SCnHeS0g5x2kNMOctpBTjvIaQc57SCnHfTcaAeF1WF16F9SO6jWqfeb1RdIO2h1
# DATA 3Xkn/aAjU2TeRZjXmhk0w8Gwuklr5t6dfpQA/4uwjy8FUcI+bSZpYHqDWk0pDOVub1Ub59xu6fxQ2h7d49Fv5VqX/lbp327z+3R9
# DATA XOtW6VrL82sNutYqt7tlv+GPGt13fQgWtTujdmNSqzfLjeaotS4nDX9TxpWA0e2jnAE1/BoyQ2+YlGte9VgkerZUYzjsdVvrJZKq
# DATA K+ZJeW761VGrUX0XpW50m8eN6qRRbZQbVfpUlCDqBu1ea13S/sXVgMTmtRqQdB9LDYiK0W/X82pAtXa90+jaakB+tdFpDnJqQH6n
# DATA WW8FmRpQbzhoDAZGDahZb/c6YaYGNBz2h53+dasBKVCyPvChy1rAWsoTYeNaeTsK8ehmuJ3s3qLwj5korZsU6TAa5rqlRqXB+j8+
# DATA 6/+srke18pnS4MYapgW7cEGoxoOkfISpMfQsqoPwqGStvdufPb87e1T6Vr3abLd6HPbbL21OqXvBpHSW01nYv6gqkca8iB6uQCpr
# DATA RW7z4rhaCpeYcDmlHybhwSBIHm7WHspquGRnfTPmKMBesSHGTk5JyCkJOSUhpyTklISckpBTEnJKQk5JyCkJOSUhpyT00ioJKaWf
# DATA D61jXdl57vw5rqIMj+gGySlvqiOtLoQdAehGUOfpTyos5vN6PGEC9JVD3ny8DUtJwlYV4KBKPFXH1zQhbf6gmPRRmcjpkxbujLM7
# DATA 45w7auOOOrujzpc86ryRfPB6jkC/FTHXBZ+l5RBk8fSsPgr9vNFt3AQft3IuMB2yV0UZjlLu9SfnUTSbZ82AlV0xJM2dtdzcTZuk
# DATA uVar5mmam1uortn5gdJFjV584Y5gWcOiLPdkBNf6oTsxD6Y2hXSLl3s+oLFPyQuxndy5HSuSwDVPtLi6yLd4t715Ej5krshzH2vy
# DATA i2wYMAGgYfrk/LO3pTQ7EFW/qe0TJuvBZF9clup3wyBdgDQaB2v7QZIRVD+YCyUfjSRxPJcb5FgzaH2CI5A9Ix51Qj6r4v2Qnds4
# DATA PCajwQCIQXWi0uZurMRp4sQQDyUxwcmK9wEvAAg0kgeYb1ER+5E7WaKhqSGieY6+GmJauWP7co7USxY4440j1wEO2IPD0fhz8AcS
# DATA YiOb5cZPaXa2SGeh8B8yY3YwXQzhiBPMpSRB6CINouEQVxY95lOP4KcpMZbdWYf1FAkBFWG+M8H1N+Wcr6O3dvDVgq8Or74UePWi
# DATA 3NbPmLKH17WzBdjt3Nb3yRsxaGQAyTg2zagoWEch3cJxfdNkPy8E38V10Fqv2vWVU1uv5XS6LL11tuiv4ZggCoV9QiiLss1lpNYM
# DATA f5YEaURQk5eC6HUV7zXhDaJZkpDVhMEUEOUjkAgJ3UsK58Yyo6LgyOYGGEWoK9LEz4ThYsI8BOoe0hu0YsjFDOcHmojFsDqZcPjL
# DATA xXiSqxkHhhwYKoypLprnonn5sXMjinrGhIasBwzh4ng8Fp79omC36idBmlH4Vby3RKebUdI6er4cl98sifvhAGrcQkUXJ58uQonl
# DATA PI0+9/3IiDobNd45eVCtCTiJ5iI1LZ7UYy4XzsGCO/lRsDgir/kBuWGtFljiBASWyHKPknfAgBEMhwiKcagkC3kaP/32FP5+Lvq1
# DATA C6UWEU564QAkaIOwl5BHFlVkdqFMAogdSlulrMX7Z/SMIgcckCkgDsqcggoapBpdgDkO8ZpEgqWKfJowwGAc9oKk4r0D/IRskpFS
# DATA 5QZKCGwQYICBJEJvLMRrIybGW0dkyB9Ti7VQQrIpVK8/pYaPhuB5m4RY+4v6W8XIR8xqzcYznSOCw1FkU+SPIMoRD4feEbksXUTZ
# DATA J+mNF1Sp/QCMjWzHkFcPToKlBKZ0PlUbpjqsw9XHfoCSUTmnekmFgRvxJWbhPlS0hqDCTPhkgTJcY845YY057If1RrweZSDcGHVW
# DATA pWZPI74FNOGsD54RVYNwyvQsgjExFT6CMgnTP0Vj+rmk41BcgExspx8kyZKZG+9TnQUct1MJicK8iMdpHZ/jgCn5skp6L4y4VBIn
# DATA VuyXCMkdxfHACrfLW2PqaOQNh9LX8k14ObFv9OUlsz7SGPPqhcW+kberFvsWXB5JB1f8hdEUwvHh4BpEv1+D5r2iC1VbR65B4/uj
# DATA AgvptbyJxb3fQdeQMYb8mmzLSUUx52rfxqeAPjIqiVghmgVR4j1EtDhYLd11Kop/M6Y6lrhMHCSDI8TWbXmZ/1fJyHzNoi5Qh/nC
# DATA O/3y9F/PPjv71aqezL/Qfb8//a1IvvBdrPwCVZivT/9IHz9nLZkvS57Rl/ny9A+nn0Ou5kv8VNZPfenR1891UnQbvfDnZ79Q4jKU
# DATA j7O/91hj5rfQpoEKjROVeQFkGqdas2slFjcLY0hAK889F4Lp1/V8TeIeR7xtG05OiYYxdy/TC2fKXcbxUfa0K1xMB1tVZu7zLdmb
# DATA ncZMbjZnRoabVplZbZfr05jhApq7vgcicarr8bB43wDcz0bQC/t950mwvEppGeoDKWHsRAjMaaYBNMYzMTSEE5fZ3lRXripjBqFB
# DATA RDCeT+wJ1CH4iqdAch898tguvA94e4CEbY+wP3LdpnLRPgRHu2b6RptNwzlzmmPvB/nwdEVDZpvlbcYpK33oWenHbMu+U49xLv2p
# DATA XLqWk7mUJ385YrI358WvwYnv5MN3dOHX7cHFFovFzrZNPsMecx2SMsWCZsoyhnMiyznVZhgoiRmE35huAJGuKTVpKqu1KIbRzxC3
# DATA CumJ4yhhuRg0lpaVoZIHKS7iyLhRFMZqqDjWC4jILIG2OLYrKR7JNjNME+hjbywRt6Mk5PMAUu16q5uKrZP3BxUCfz9Xj+QQ/p+r
# DATA JLEwQ15mJEycWIwTi3FiMdcoFnOOz9hNEv5cZHuj8PxSOtVPBc6dPozTh3H6ME4fxunDOH0Ypw/j9GGcPozTh3H6ME4fxunDOH0Y
# DATA pw/j9GGcPozTh3H6ME4fxunDOH0Ypw/j9GGcPozTh3H6ME4f5rnRh2m1G71G9ZL6MMPh0B8MXyB9mOKa807qMHa11Kterdke1dv1
# DATA Y7/b+D59z9dIr91uNwar1dn0vVqnShXaPvYbre/T9/xzZJudntJl4baUtpKGW4oOi5/jlWh0823caBQy0gu77WKCvl+/bIKDatdv
# DATA t1YS7PhXm8N6o3a1OWyI6VxdDu1Goba8gjq0GuWCCW5oZatRriSHdqNcSQ7tRrmSHNqNUpfEr66nXDDB83vKleTQbpQryaHdKFeS
# DATA w1yjNBtX21MumOD5PeVKcphrlKvIYa5RriKHTd/qy918K9fqhRTVhUTVftH5t8J6QYqr1W0EjbViaetEx5rNuiU6JuknRhLMAik6
# DATA 1RX9NL/5dAk0O10rgWb34gnkitBtPWURdkvgInpmgtG0npnAPUvPLGi0GvUwr2c25P/Zemb0tRsOc3pmYWcQ9AaZnlm712o1W0bP
# DATA bNDq14JOpmfW6TcC/9r1zFTUQ21oMDMhCcYTluQAhRW90IvUZn7W4ZXKNYv++ZSLOmbfCwnERkFJclLYi7ImOTsQyYs8+dTVuu/5
# DATA 2TDTl/W75PTtNDk+CndbKmrusjhtpVpcdbZjJtpG8mFnXybyK6uHtbq1SKzurfn5KIw2V95jOQoG8QkvxGDFreppm7PqtssBC54V
# DATA m9nchv10ehKraru6WQPNrtNzIhpWbRVskifLvhNCc0JoTgjNCaE5ITQnhOaE0JwQmhNCc0JoTgjNCaG93EJoj5V1R9Rwd5WUGT5T
# DATA oUtcJHURR/dQEXK7sG7epYGNbGYPphXdrR5Gd/iJw+jWrf3HuMi3HUbDvZNoSuiKcNhyNo9fBYj/AKIYkx9xOvuPdQ+a3WWhNRYC
# DATA 2Wv43Ua31fa7rducpf3v8h+Vhd5dYMAf0uy97svAW9s/HMSP5R3FV+z19g+fMG3mXu/H1U/u3aV37R8K5RsufJuTvlU7fBISWFdc
# DATA cFZeRP+NE9xT+dinuxX76GxBXk8Ne08kezCOu+rnn8TRdI9HK6pB6MOhM9xSP8oC7d5eUOpRcwS3eiVCjxmSV6UdR3c3otlxhIYZ
# DATA R7ZB3pXuQe1Gb5Ky0cwRr2WMLzMCHCBHv59hK8F0sDeO9g+ljvK/86o0TdzVUHyvVt3P3wAXrPLzOu6tyOlpMrYnWrLOHP10zCqO
# DATA WWWVWcUcBnbsKo5d5YLsKhtJsa+BdeUD0HFpBpBxzHwfzNlliFeeLZHXTajTMRSgqxIJ8uIhF+YcWTr1UDYiqe85NtkVRbqaJUjX
# DATA suXoalvE6Bi+wPTxAfMPNEVBjE7dk4nR6YdWNOJaktQjgUibteTYJ72J6Pp5d9aEDZgQ6Hk3MsPuhyfhmAbRc+71q+reKUHgwr27
# DATA S9exeaOXc4u+sKp1f6U1GsQfpYQewoGh2jP0OgSyDC2OwPci1Q4rye1G28MkNl4aLxJo+Q5FTgX824IaweGQ6dNJ1IJA4lTR+FAR
# DATA l546dG/IYuidK2wxo/o9m/+HylSnhhnrRmFEZtemtVFXtcB4J7W5bwJjSOZLHOh0oHMVdGbowqFOhzrTc/HkM+P6e8BSQ5xJDnFD
# DATA chTmb0CnESSbRP0ktijwFoxQFf9dQL1r2oe6xSr3nXGKWY9SzlCLlDCVXD+eTMKkH2kfyMg1CbHSgo0LO3P/cclm9x5ItKq3RMws
# DATA xC4TuFEjoCTav+RMsZdiDf+WOu+2ClFVeBaWyJ8UOFWYQ/+YASBzhQ8+Qzot5HRU/mS5QQgHdebXYk8T84VOkPqcR57WHWagtJ9a
# DATA AXYImqIvQGtK7ou24UANzt9gALfprn4MxQ3qLsd88+vZ183PsBHh7vfxYQu6FMesEZ6EUG1IAiexBd7lWhh7PqRDq6OdmaQDDUpG
# DATA u4Mj1rK6o+rSrouCHBDvhjH9XILBbE3Jgm/3//Oz/6tlSlHMtqpZBcUUVSUZSDJfChgjfMeeCZo8GkmyE6JpXxm4a8DzRe/+YABq
# DATA PHpatID66Gxk/TxRZP1kaK/gQYZ/4h1ZEUUrJgOb0lsq3mvBNFMFnA5kUio/vQVFGLykXiUna1SC9LGTS9VrwXouUb2NzdWbs0Wp
# DATA ZeBlwfBUkHkw1vV8n/VkyEnMSlJremLNtRZgE8A8moS2KNtsvODZM80vF4LoWQFJRfS9+9EEdTUktJaOIFbF0BuXaj6+zuKUIXrF
# DATA exPii3jNIEr7ixQNxCnJouRV1LLpbxet3811q3qurlWM+DT0zvFB1+kb2NsTePX/+E0dWkkDqhMsHkyhZ34C+SCyrQXVHbWFTPFT
# DATA r0YN2kXQQtZf+iHNQSre+zRk09T7vhi2mC8UoFgnic8reghvHHqv2XfgDKGES3gmrTZ5Vbzv09eQDZna/8oM+dJVvH2EyFXzR+Ro
# DATA aZJBSSS6jg2cHVLHLwufU6YFBu5Asi8Y00zqUFZ8UhkL5G4YKeI0gZIex4RQHnwP3KU4GZgyb2lgEgmmWpSqJC+j37CEInnjSj+K
# DATA hPIUemTHUUw9RD0cyMjzfAwerQsNHn+9iHjlUztv3QhSwWS/5ONg2GyAjIE0MJLpEKrdS8fRjOqTOwePLRA64+lNj/lNdUQQDKrw
# DATA 6sLEykOTdxTOpem4CrGQmMaTEBeOFiEPHHg6mspEhcal+ZUMH9fv/F5nvwRNpMiYthkWJawxP4llQJaqxWicioSmECWHUULe7QSp
# DATA aDtmGtvIMPzSdB1dP1E9n7AgszrjnTQ04bQijdbHanJHaeOJSYyFXJ47YKRg2QkZXoBZi5WbhyuybGzDFXNFKusedTC1wKuJhMV/
# DATA C1S04Ct1txF3PGmUynlaT9+EkEs223IhFxdyWaOg4KIs3/woy8YAynOlqJA7KrDqKce21oI3juY44sxMKCyJCRVL5U04BJM9yOdJ
# DATA uGKftQTD88xVfp5+knXwQ1Yl+ejLvTs0kBb7mz76njte15GzfNa5fLkQjGU4LMpJrBxJl/7bj2Ed8rbltK+zolges7ibTWbP7bFG
# DATA mMN6jr9wedRKzMi/94AxuTERiCAH06VZtfp+fAI55KWynVc9vrBAdIpQ1ave63R/SIMpwBBASIaEX8UkLJqwwU3TE5k9zLHRzuOl
# DATA Y+bfj5Siq9amghhtQNgM+rjgLiPg1YsfhSt6UXlreStiwUwOQFJ1LPpzKqQ0+8uw5GTrXMasx22rXP4zy1L+L0hOnv3agyLl6e9O
# DATA vzr9fFXhsnDnnzPBS9xf8s5+Rte+pP9+ffqVd/bLs5+ffoEncO+XuP0PIoFJt399+ruz/wbxSo8+fEa3/VFudTqWLwBk81KO+yfq
# DATA AKIZ61FonpzzSFDxZLe8ly5kwiob8lm3Vh7kDgyfwc6EIwJTmUYNMWHlDoc4GZYWRrx5fouK5WtCAyZSGU7CMg/hpNPftIBloUmu
# DATA T70SOODYGu6V4bEKuvxUfEKZoHniA2WSMMEpImJXKmjJuyVGQcrxGkj/qEC5QjBO1HLXFrxyecv7wKVHglWMdnSJh80BAmxaIMiM
# DATA WQK034iGw6iPDfnYtiw7bkKtAa5vnYaUBv2cSLh/RdFyJxvcDEvyvetZ6VruVAgncOl8/VP4ei1veXEX/5JEaG7IvV+1d9/JuV/Y
# DATA t9+YaxezzFVDJnP5zPrNdYhc5sqIKXmQLxi2lUoBkOxkNhdXOEsw9ECnbhT0Il74m6e61eiJoyMssDwkM0hlHk92rJa5Md0Wz2w8
# DATA 8Dgig8Tylyj8pWD8S3aVuEQ1Gk1ATBso/2Ma6nGGDWsgStpR5563va7ISipLKufAgiwIcS6ZIgWpoA5RAVj5TMuzMCkzqqMWWEx4
# DATA lD20YAJuRJbLBNg2wgangek0MJ0G5rVoYO7sYHaayVwAD98ctL8Msr8iYO/EMZ04phPHdOKYThzTiWM6cUwnjunEMZ04phPHdOKY
# DATA ThzTiWM6cUwnjunEMZ04phPHdOKYThzTiWM6cUwnjunEMZ04phPHdOKYz404pt+qh6y5dUlxzG7YfYHEMXMrzzspY1pSb7VmprJY
# DATA z6uKtQsVXpffpcbzkmWNTqvaXlPhkN1s+aNGY1JuNLxaZyRSZ5bwWFGNLBMeq6+IvlWtvBYk1VbyWm1tymuv1+o0g5W8+j7ltdO6
# DATA qrx2rby2O1vzqsTs1ua10evwr/m81mtVzyf7vZq81jtXYgPtfqcV1Fby2qhepQ002ldiA4N2MGit2muje5U20GxdiQ20W51eu7eS
# DATA 12bn6W3ASo5Sa7Tao1a9elxrfb9TkMelAbXfvJyIHY2lWsROhmVLxK7RomGjs4OI3WDYzIvYNcLGoJqJ2DXbrWa7aUTs+p1+2Otn
# DATA Inb1brPT9q9dxA57qMqyuqG9a8PSr7PU6jqMObP7L6ZLVwy61rOl1pYEXTllPqeyWyy1tS2WqueEWaKrqzIq1qynGZgoqClXt7mi
# DATA DoeYGhac5D91/t3owkVTsimvI8pwYgyNvDqdspp1KnuXU4yTFQO1iLu2CUxorxgv2Cg2Z7XAFmy6ajFOX87pyzl9Oacv5/TlnL6c
# DATA 05dz+nJOX87pyzl9Oacv5/TljL4cszcqKTmOeVKhvytf+fAefb2tfxWhOQabH7/ypjr+NzAnIXFYj5XMWJOtH0bjPU6dldWEPzOt
# DATA fEz/m96f4zZJVv2gBNjUNxaH0ekOaMLt8QmeNYnfLqbCyViPpuwRjNyZ40F0B+03H7R3B+y/wQfsL8p++NwcvM8CW9vZEJnkjU+z
# DATA TslDEbIAwfKIvm/jQny25/RfsBOr57HvZIHK6+BGLLAQXDExYpHH4RxWxPtKoIfJEKhWqQ+lnJihFnp/gWgM72DwjhYQBeuFrA0W
# DATA WKzf4D2gyTr8tPcWXY1Bcq/ZD4UmiiUaFLsC2W2sCZzlRDmbuiJvQPXzmXKcQ++JQeBp2Fz4aCbTCsUyXWQ93MqkVOhyiF7b4hfM
# DATA uv0gJk83UqfVZfOrJt9+LwDdoqHpT8KTIMGBekUoehKM5Wh+oAzUG6MgrJPAAfQoSISYQjKfPw89D5gk9QeLOYpkDkEXOcpX86hr
# DATA 2ag2TKUlWMWGBwhswvDwZRAGhko9SJmlQRFrBSxPw6fVo/mW7L0N1ZsLZA6jiMmYRaShDQkEmCk1fpAoAYN4nCo9RqOmw8kkD70T
# DATA jEKcX5y235LJ9+U1ayrxJTqxbqfiMLLDyEWMXLAqR0vlaKkug443ovFro6v6XsR9gEFCoIieNIMN1dhDi7vqhjkRb0IcWII7LIID
# DATA 9JiEqDmwVG6XB9aPmdHJXMgUbhvV8ySC61UBsjuoBEvUCZK9JsDElzgkhJefk2H9vMmwuZBluLk+w5JHleVaMcvVzXnm0JhtujCt
# DATA PX7xbYlM7Z9bzXkVZv09y7O/Ns/Ny2ZZB8zohnfXx9zOyXGWgMm0dcmq67XZtnKtzEdnupnL80ZB5NcW0XhgeTSMFi+uLvK74obF
# DATA uwczPnrDC9h6LmWEk3n04lMiih1Kij+ih0Locd33huEJh7Q5cDw3EVXwYK0hkj9KmKjO+P9peKw1rwwF2A/VuK6HQgiuBZBFx/5Z
# DATA BuQV728IKQx43kMjozXMEuwfYGeQsK5pjUwJZctAyp2FSiRvZuiBKR1NM0QHLppvmrJ9g0G47V0dCHcgfCVQvYK2HA53OHwbrH5+
# DATA aGOVs9PdgGNg6As2CzzkdshXmV54nLk6RVFaylhM2dUYglPwdWJvFbwOEp8JZSfcqwoios8NRRAlXUQiMyOHQTZxrl5aPTl7KXds
# DATA UOD3YBR6FkHeeeD0k3fRT55yDBVPSDR1850STpYpBD5tUU7WYUUr+AcV2+dfQTmrjQvKSH64WUJS16uISN7PRe4R0iaTgShtEqKZ
# DATA CoKpSXhENWbisxyHFUks+s8Qc2fFPksWmfKNdNt0HtGEWVYgeK5c8V4PkmQJUtZ4mg+PJwFrNjJqnSdLFSVmUlbsgUwkY4iZx1Md
# DATA J1eTB7uTZqs/uotkq0tmD6R4+S3FN/WrWRTpAm/25Y4ZQOPUzESeSis0M+ULNvObm5tZdwrVzCbony3JyF4LHjF0Q7+DIRYgJxBN
# DATA 1oQQu17lSC3JeuECEKZoXnqRxNNxfDJeCiV0wszGGFzhi8xSD7U5b+DDADkyo+JTNeH2ot1YI+ZGmQu24wdbxIyz8Ur3WJEeURTJ
# DATA SQgtVnI504EiA+eW1EpgWT8dRAHNAicMUIfhfEn+dIE6jlTwKtA9WcmNmck8L7qQd8300VKzhEPO9xFmpBxz4wgYFggjEVx76r65
# DATA raA31q6XHoMf7DwGk8HO6RZR1w29KWtvpw+XK+Ov1raRZgWqEaJpBhmjcBKlM+a+9t7hETPgKME4SI5AKw1mxmmqdepP4kTGV+kr
# DATA MrgOA0gkIyxwJf1yfame/2H1+zsPq8p3Eb4CvT6KGihHNQi0grXpkrLujeEy1mBRcCiiLXw6DuQ4aEqlbx0dTRHqkYmoRpgIrDA1
# DATA OEBnMkuYr55GXWlmzsdV9L0dCvZCDK1vXGho1bTuACaDJDhBB+HdCeNoaC1Uq+CavkOhhzDAtlCqHNDeC96x8QxmNNxYGvL0F/OK
# DATA xyE/s5attgf0k2CGOucjoXo/hY6QPV27bi3hpVr0ZgW8nypC+82PKWYSmP2QvH3UT/MSmF+cfXb6+ekfT788+yV9/hn0LCFb+Uf6
# DATA 8zPoWJ59pi+uk8X8+vQP9P8vTr86+weWuzz7OxbF/KNIYnLSv6Mrv2T9zK9YOdM7+8XZ30NA8+wXrI5JaZ/+4ewfKYlf0N9f0zsp
# DATA Bdz0M/rh9/Qz3fOv9JIvT/909isnk/lCBEqxLQ3DlRoWleVx0umBxKLYhfVoelDi70fY7I4oah+SdUqo5TjgyFVgpggm5hp4iML1
# DATA RxXvzUezMeALDaZoLORaAZqMHXirfubrY/Jf0hORP6egacdQ9Zhx0wqaK41yfRqabJTmLmwt5DV1FQFcUdwk045ic/sD/uqBtGsx
# DATA BknYVQpoRqlkBdFD2dkY4sxvAP2gZTh36pm7tN01KGfyKimvlkcTTHWRmjEANTzNQz6i1ocd87F+790wSBdq+ZZqbAFRKFZXQMvR
# DATA WGlizynrDHnzaByqkHXC8XICSIPFeFVOczeT3Ix0in3tWSlq7lYOJ6npcMF14AKttXkZOPBSLKfeGBS4eiSwExC4EA64ORggdlmo
# DATA BVtu83nrU9ehw1koPhcaYWrWLjSZKYpvaobirHKOEcQYKz1O+yAN1xYvPRvmv0yAT78NlSGxHC1fmT4M533EvXeV48w8voUYKHNp
# DATA 5v4nghMG2JcH1igw1FB+PUmRT9bk8AAvfFPe4kFZxfHRz9OU95F5vIdLsIgOKpJXQnElHqXUOnmjBIetArOM5qQ3nfSmk968FunN
# DATA nXzNTlOgi4Dmm5wCXGYGcFUTACe96aQ3nfSmk9500ptOetNJbzrpTSe96aQ3nfSmk9500ptOetNJbzrpTSe96aQ3nfSmk9500ptO
# DATA etNJbzrpTSe96aQ3nfSmk958bqQ3683GoOVfVnqzNWwPOy+Q9GZh8Xkn8U1KPSK36PWFZqzLddlfirphN6tYvyE8VPyL38rrF3YH
# DATA w7CzWsvQBPTro5rf/LTc8Zo1z695tWqX/9Sb5U7DI3xc7tbLzXK7W675Lc/vltu+V2vTl3q+MVqdTrMbyjvyefYbfpZnel+W55af
# DATA ZVmURS3DaNZb4aqUZbvr1ZrtUaczLteqlL32p13KbKte9umHVqdcq3XK7XKzWa41ugVrqYX9sFbQPOy1gmHgr9M8bKwrSkNy31c5
# DATA blsijA2rKHkbH3T6/d4aRcZax6v7nU87rXKDSlLvelUqU8er+dVPy9QW9QaVsOYVpBWDsN1orc1bs9PO8kYJW9XctSyjmleLrDX6
# DATA jdYllBq562mlRunFllIj5aXf3UWpMXcFSo1+2AkHllJj0Bq0B5lSY3vgDwJLqbHW7Hfq167UiL3t5W2QhhyuFeMSbGwe0kjGFiVE
# DATA KYe1woy40fm2h38JangMN7IktL+1lhjlV4aTO0b9fSt/a+cSnCIIhe2YfxV38xxEQ9NDC4DnQqGq3S8mrCjhr0wUslAnTaoT+rcu
# DATA /+ZWqxpNIxvZbn57rcKjgEUqs8z5suVSawFrvYTjRqnGc41B48n1ViCV4tvNt3M6habhWWxhMuR0IJ0OpNOBdDqQTgfS6UA6HUin
# DATA A+l0IJ0OpNOBdDqQTgdyGKBz362VRU9RNh1D/JHQjJZ8fKDPu5+EKp7Jco97Si4SF/CEJAVTfQsb/fZqLMnYn4j2Yy4RNVe1UpEr
# DATA 5ycjJLIgT1bH6eWovTeLwn6oTyPijBzihz20R14HMjt5406Hu9PhO58OLx7RcgfF3UHx7bzbz80B8gfRI+lCJfJP0yWW/CM5ZGkL
# DATA 35gjjxZpKrrMWA514tmHq6eecRSUR151dnqIVORkZhqMwwvSZxtWSwk9chenm+MJQqP2OW/HnL0LczbvKGFTxIfN92G8xG0/or9b
# DATA OLPJKc5F/vB9+fgi8GWbOrggSeRrm0kiVW0KQeRrOMU5xLFuOKWMDxKbZTxC7mQqOA+O0/nQZaUpzxIEnuNoKCeY4zmrQKTsmhCC
# DATA QjLeMCQ7GgMQ0YQlloPHXBKtiPI03JmXrZLXd6ySNzUnKPlkXSGvBWPwCjBXL2eXOhNfMGeuZQmHaUW9IaLL9DRqihdIeF4HzTly
# DATA zfhDXZDQXyQn85HY9CoqRveDC9bLjzbXi/QoZSmLASOTzEamQUJzUm9Kc1oP4wwLg4K6FQsSoBnIxH+AaNikwqkolIGQIGUdEfo8
# DATA w3h/vNTg5hnayH/d0UbejxfMYfGTxVFWH5pteqbZp+PJEJtGINNAg8AM0yt0CFYzUjJGA4Ia5Mz6VHHjUbzAibeK9yEmBMytwEwJ
# DATA guuOxsFPDVHHU7LPZkPhBevn/S3cs3pQlRqi+bU305ekht5P4mPYAJWZZjdHoZGO5U1yZDTBog8WjvtTbzFFcfUIA4JgFkSFLNMY
# DATA zPugiubF5WfYbz7Ysd+wUSvmFkuylhkZJvEC7OMLMFWMBTwkfEYW8X6oYg0GemQB03IkQynDMpuINxBzofG6WB83S2X7sjA0ZDDb
# DATA TcLdJHznSbibcX/DZ9wbJ9PPNWUb72MxO1pElZV3tdy7Qx262MJ6/yWKa7bVdWQrpbU5VC4EY/5WpD9b2RcpBtOPsXNIXrac9nVO
# DATA 1Enjez9Y2VapJ/mr7HLWY/yFS5Pz7+OcshfEJ1jrhRnHBmSeNIHX8YXsIT46ze7mOeWte5HonHYktvXMliox3xxwMBuotgC1//zN
# DATA P2kYwa8c+UJlJwjSm4fjMU9dlNCEMHp9D/gz9Y4EZQVzVosYgIWNZiyjxaSnmyvwktFyPpooNMuAlecGR5H8LMiPycgwbQapmcX5
# DATA 5fGeR5B0KWrkEtVWEmaEc4YNUK9Ai8xQJl1xEiQrnLr5BmVRIwMcWbHqJaTVspJxqM2htp1R24q9ubUTt3ZyCcS2ERxeJ/kuCzQN
# DATA FY8+k7mjrnkhPsfB++wJ4bcBAZzz8+y1lpWlE8GKjC0HuWu5NQ1Z6qfLb9H4y2e/+Yq315+cJ3SvHzXDmblgVhjkgEhRMr6WF7q3
# DATA JeOrldrm9Re1ocDOrFzaJbfmYZPd7IrJb/cqs6s2XtDv72r+33k8z5nE3rfPy7ZJxGQ7u3JONVetfNe3ZlvBV7NgJrtSeZVLTD7k
# DATA LR6mK6SWRBQs7N4dOROs8qy2J9tBteySjD+RSFXNyHcrEHtbknhK8SfBViyllQ0BNiv1D1OzvwSdz4DbdyWYapiaWXL4ZBSNw2yc
# DATA iMBWO8denYQpb81KB/XmMCNvZnpgtcIJiCsbV2TrG0HdggnonVbeQEn1mdFAcwdjSLXGHirVYkL3Y3twlg7zSfeDKbiDZ1SACOcU
# DATA g2TGC70cOYYUOcKVJ6NQAHw2cKFkIJrmcY0Xtgh0VDwlZocSGqLpdDGjoUfxB+fJpW9zvb8s6NkS4eI5Os8hbB2u37AG1xdnPxe9
# DATA KyhnfX36r0qaC+Jc0OL6fFWB61/oti8h0CXSWqf/ZqVDn1hg6w90jxbZ+tPZr07/t1HpOv2cbvyS3/W7s//GCl046eCd/vb0i9N/
# DATA I6MJxk5w64XA/wzura0bkApMYsi7TjBOsL0ZHMNKrSnoyWlIYvY+Ghmnwvp9wrzhsnShabdLSjf0CJ19FPQwTslsXdiw2WZAdt4L
# DATA MUPYJrb1Ed1lMuSktnLQPxsZblptq9Aq16e1JWrfRv+Jt2Rbb7Xu/ElKza1vzBvYVUpsBSJspcUV1AKhFMbJa53TXFcurfV+QKAT
# DATA P1Oum9VStVplr0EVQENUxXufHIhBPaxgwZOuUTDDWrDe+T8PeofIpMhRp0aEAs0VPiJHgLMFRQ2tc81tM0zJd55nJZ51bgGcbpZz
# DATA 71ft3rVm1sW9+ssRzLtBj37VDn0nf76zO78Rby7WmCu6HaN7nvrQdWhk5QrOEj+p0my3i0mT7iBVi2YDLJr1gMwD7CQuUUEjSPpQ
# DATA p4moCOMIWlLTgX7tMIjGiFf2A2gVsbZQvljwtoGp6Ak5OL3AHE3TGYqEECn1kF3VsrKUmTMglfdR/lmlibeij8jmEF6hi3ymnE+b
# DATA c3xjihU+nsMuWCFqFkgANh6wZJbAgtScFacSPVgSeHuESFk0CNRJ9lCAYZhiH2KUjrCOGSCq0RfdFZQrGmIDYn8UTgKPd76zCteM
# DATA fZGT0nJSWk5K6xqltM71QTtNdXaEzzc3C7jMJOAK5gBOOstJZznpLCed5aSznHSWk85y0llOOstJZznpLCed5aSznHSWk85y0llO
# DATA OstJZznpLCed5aSznHSWk85y0llOOstJZznpLCed9dxIZ/mNRrV5aemsxrA9bL9A0lm5VeedhLO4YjkvXa44kWaq1nJ0FK1aJ1/h
# DATA 9W53c41X693GqpBT12dJKpWUJS7Vrna63d46cam6JNKPEqagUi9rWdpSdc4nH5jr5NWkBt16u7Xu+WZzp+e7vW6rt+75TmOX5zth
# DATA rx3UipUw8Rt1z/dbZTLsZpfN25/Ua81yza95fK0s18q1Wr1ca7TL7bZX69TspHnDaEGeqzPoDLrrapDlwgqW3+56jXqNDB6v9qqj
# DATA brWQnKm7leS6l5DA4i6kJbCkN1oSWPVWq9f2LyOBVQ27YWBJYPmUUDuTwPIH1UEjk8DyO61aq3v9Elg0EyrT7ztN2n2ffGU+bpXz
# DATA NOLxdIoeH5Azuk8awynwqQusE0h0aGVdIt5i/LgQMrF8wMrdQQH2GyjeUVA8e0B77eI8cN2cT0cJOxwllNVBxAnXLLa18oXILwTI
# DATA HNGzJz4KyGVPGDe4ZsWuKMO1NuKjDTUfYdgk2mWCxyo7iBtb0y/+fk495V/UQnE4rpjberL5eeOnz3nNhincZlkvY+A7yXFtM97N
# DATA 0/qCMa+zycX43MklZ8HpfDmdL6fz5XS+nM6X0/lyOl9O58vpfDmdL6fz5XS+XjKdL9iCOiEfDg5t1a85lky5IlC6u2Lr8SLphzAQ
# DATA tqrDaMggU3XMe80qAM98BLGCN5MkRh7fUMgL3YsgD43RyZGMyea1dwtg2poTMIQtYXJREvUvbGvkdtgXzTGTCH2noeLjVxjXCDz3
# DATA 3sqO/hOOXqZrxoL9wyeM0R9nucFWy2E0pepQqmZMI6p4H46t5F/H4EPdFSHVEs4xTgI5Q8Wtjrf2sEeZ5pf8Iit/ilCXhhqchHov
# DATA NvjUO8GZRYU+6TfOIJk11z5O7ZT1j/TLq9twB7chtU9WrrtZyfYf5zIjZFQmD5qkUb0JpwGRD0H9h08MmP/4FZN4BXmjt5oLt2is
# DATA ggobXaPenh2DvC036trgs0fF8qriGmPb2l+4nOsab7dkaDKH11NCjJelzvYEQ/fnyZimfH/7t/IVmwHp6/53viPf6VGq049feZMl
# DATA Hl7Zf7wBeSvQTUNhOn/AiH1PGtVR3Ds2hUuxKTgWhW82i8JF2e2fKbuCCcBKiYSsz2Jynwcwt3vvaRpuLikfZF2A2jLaXJA39Nn9
# DATA jHlAcomHtj34gPstb/PCotDGp3LVIWDB6nvZU7eRU81DyEdjNxLcGyUmRYVAvXo7uf1zRzbxAhyu5v9esXJCnhTjqnUTilwja1UT
# DATA LsqS9VESKegWTVmrkbAbwIxhyTI8IMxclgIBn4DIbLIQDoclx6lLhkBfjFEZDxsKvGQqjPYWpwc4DgJG9PFwzuJKSchhdFbgUoJb
# DATA DPQ9XhhkvvFp+IhjvIpZ41wdo2/GOXmTggN3DtztBO4KTDmOM8txZl0A1W2EjtfFpfW2EDaRYau5vAoisJlnyj43zdh4EyT3KrKg
# DATA K1cX/Y7eiaEZx/VtYE2XSBkuc7AsR7BOFTkec0SbBRCwVsze7TsIMR1iTJNPB+qCQtTyrSR/OCyubvtxreSX6p+QU9Q52kApr4Jq
# DATA 9K63+RObbF6C2NxixtbsoRUFYJ8lG05ij7eSbBEebgjwhu5h4c4VoeCNZPImhpWZzovLI48pj9BLKYy0juJsYQjOZtJrSorC7L8G
# DATA x8EDGWIVmxkUVnQYFN1E1QPzvZ1M81xowpoVQKTFDskpfixymCA9E4mk8VIFQk13B8OVEHDR0yc43cWukzmnrPBfxTPNBY9IGHnR
# DATA ny+UCtM4muAibzQCYRVI4ljtAtxdqc5KwRCyqYgNk7OphbRWPnSKuaVe4TehQzXnM5ZzPu38NwOhZm7GQVQHUXeCqDYWcQDVAdSt
# DATA wPNZk72+l+skUzi6eTTJRJkeyDIpE6CWLBVAKZ33pqZBBMEiju9wddHv6CqDmH01eDmZLTQ4onxhy9l0afggd2Rw5eya3IgSFFkB
# DATA CB0FEFBnpX4fMr8lBo810Tp14ngNUpU9CjAw/qTUgRSS0T9m4MpcYeoJSM6HnI7Kney5McPSZq0is/GBRX/kcx5XWneYIdF+agUy
# DATA YucAvCMGRrkv2oYw0SN1LHnzXRaPrcg4mq9bUg7T6IjL/gZ/2oJd89rgspPABixKzXwTbMy1MXZXS2e9hAC7ro0LCrA/frJZgV0q
# DATA VhTYMYkLtUa6CtovtRL7h9gySiVPFqls92ILnDJ3qiLSxRwIypx6BTrCJowAGyi83oKArmJMjfoV742ICVYXTLTrTaKUZ4+y1wXb
# DATA lVhFlDeByDXurbwyLEoMkCCi1yVKn+2ppe0LFnTBCv7Pf/jD5hrOWaNUNFO6JqEQ/yKuGvWjuZG8518y9SXmviVQLVyq8Uyfup+T
# DATA tSXM44vDq/NI8Pn9IR8Kp7nBpBcdLaD7qEK/JT3ciVSUqD8GBPaZwjca8G8yYb+KGr2krU7S3Wz1vWAipgAq66zqxFowxQGDrezz
# DATA FVZb8FSPwzkksWR3k3naYxkPjF4s9LGEtKyodU3BDIgOQeiPskOjJzWF2qBgOsizN7+/vpDxidYZ555K8ekiXIS6/t7BDA6TNppA
# DATA Z0zMJ0HEwRy+oI6bhxCAfkM6JK9JiOGkmaFywqj6IY4WcH1SBU4RQuKE5vIUZHpDqCiSq0SjXYnpmaH9ghX59hbbU05C6rC4QunN
# DATA k+CY/OYJlUFX5gfqKMFIEWQHYpYJYZhwkCpQQKPcdM7CcUgLuETmJ9SRp2ZkUKPqhEaNlOeSESgerWXVTFxuHik695Dmv5qFG9jv
# DATA mdbrh7vW64eswGctV+F8Y9a71XJYEh5hP7gcEKGCpMplwNtk7PWG8jzlWEWGDMPhkGvYHgeCXsrk1TRD4/CO3KPMGaOpoL4Ig+1P
# DATA ZDdroULzIEH2LNogwVyR6iFcq3cX6okdB1vUrj8aiPqjGPxZAeKl1JK6IV6KhTdbRo9aIrQV9P759Ouzvzv94vR/n/7p7NfQvTv7
# DATA GSTx6L9fn/727Fcijfe708/PPjv9En9P/3T65dmvVxX17HRYK+9nrMaHZ78++yWeOv2KLrLenkjv0d8/enTLF2f/QM/9+eznkNND
# DATA DnpJeFI20ntfnf2C/v4aP7Pi3h+dtN6LEK0RS7P15mXK+TBCL53KtmAoNvzQxGaE+R5wjBDDAEw/jBRkfQO/P9TbSZKwH80U5koX
# DATA GI+4t09iJuvfqqT3uuTL6kBOTM+O0qB2blpHb7VNrk9KT0wnW0n8QExJKE+KN2MkstYcw5NrUcvmHdUzdeiCqkImjHjbJJwunJ7e
# DATA Dm125ZJ6Aut5LOehB1FmiZv1CEDo0U3wPA9jH2bDEplrfKJEfbTCOfOsifQvHzpAo0WTCc7oQEyIGtuIEV/I/rbIABc71bOS2Du/
# DATA EE5jz/n5p/TzWlLvUu79JVmAuRHXfg2efSfHfhG/fjNuXUyyWAOWtN6z7DrXoaRXLKpeFJGQasB0kwWPmNouEflf8YklEcWSxVlZ
# DATA YxUmi+NwHs/4mTDlA+0xwaX5KB6ku8jkfYA6lGWsYo6oehEh4I27VPxJhA0mMaEy7NkSR5+ZC70zSBcJhMECJhilSuZ4fkmH7ZMQ
# DATA /YdLtOSWER4cUQJEYIWV6rQxpMFY5L76CFZrPTOnhufU8Jwa3jWq4e3iPXaaq+wKdm8Ut18Gtl8FaneqeE4Vz6niOVU8p4rnVPGc
# DATA Kp5TxXOqeE4Vz6niOVU8p4rnVPGcKp5TxXOqeE4Vz6niOVU8p4rnVPGcKp5TxXOqeE4Vz6niOVW850YVr9nye/X2ZVXxhsNuOHiB
# DATA VPGKK887CePlVN/qXUs1rl6tG9W3Wrud140b9jtdVTeUwYg8q0miniXRaFSztvFFbU8OT/ndXHrtht+v91caym/WPN/3R367elxr
# DATA ND4tt7xurVyrN72uT3+q5Q6+lLv+mpZbleZr+pRaszpqtD5tt712rdwgO6g1zlGdM4mtyMT57bUV0LGU+yjzlnHWm1kF1HPv/Vaj
# DATA 77fq1ZUs11tVr9asfVqmsjbIWsrt2qTZoLx/Wva7+sqlC1DzLyF0x71CC91JB7OE7tqNer3R2EHobjBs5YXugkG338iE7tqtZrfV
# DATA NEJ3g3a/2rOE7tq1eq3RvgGhO3Sp8na84bF7sW4t6sN9L6RRIApKknBhMW9FKq7OC2bZclk+aYVbVoJUuoZWApGFeL+d1roI/IWc
# DATA qsextyoDJ/WMWgJbW3QTVl3NpIHleQk5lbZI163fKlBUtFuVWVtbM8bx6dWv6jY1uB2s4LqgiJN2c9JuTtrNSbs5aTcn7eak3Zy0
# DATA m5N2c9JuTtrNSbu9ZNJutpibFJsPbN0VIbUBTrm9sv9d+cZLjizLpSTP4nkwlvvRo269G8xHFZ5J7vHF/VtUAziOSu9RQbQZOGYW
# DATA M759L/eO2/KNfkx5FJnHb2E73l7NTuUjOUxmJVJ8ZyEZfnblyJlWEJMpoDnS4Q5Ru0PU6w5RF475uOPU7jj1RY9TbyG+va5j1tIL
# DATA GAeDr11WWc0x62dI5HETqgsDdTxbWQa+entH+4rSVne7KQcwMgJ49VQ2NqnvmWZBXothEjEBXVPJNnDs//9n7217HDmufE+/1qfI
# DATA mYHRVRbJZpJMPqhVrdtq62lGkvt2t629a2mFJJkspppkUkyyqsuyANm6c2cGY6yB3QEWuLi7g8UusG/2hcYeXcuypXmxX6DqK8wn
# DATA 2fM/JyIykk9F1nN3h+zuJpOZkfEcJ05E/H+y6IQtFrwWVfJXC9/KeAopZjOsoRhwqFry/5To6udNfM0FE2G/vizCTSvClc3jy4Mq
# DATA KG0cD44mXTklkuqhTLdXfc9xIBZi6FsxbNoRzEdvJe/hvmpRkRENenZxD/fZyuNhjAFemJzoA8nv9KCyiT6Ej+GnPNCh7aVklowL
# DATA 7NOkVjqA139w5EFJE5UsBi9PjCLx1gudS2odnxunZqhC7FIQFCDMnL4OsJPA6FEh6ePgzJ/gmhylU6y785SKJZiGbBFbIgA4Dc4K
# DATA jLyM2sVJMk/Wbu7YYgAw2dD7pckw0h3RuzR7OcAMqc8ADG7fHewOVglCtLO+5nRAw/NzsNhBYp0lu96SdXbrc263bguFvXZ5IF4w
# DATA txaCF42+QU4SkKk/KYtuK/5Bm4+RwhRZy1C9dlWhZ0SB4zKwqQsKSBdNTl2iJrUcnrqZEuJc/UNW2zQFFpF+fYK0qmGdVdszBWne
# DATA 06MnQrNU4FSan8q2WIR5VvcoJ+kSetgoMRsq+wwVjD6kkTKUEJjUpLyBotDJb/INxiiZl+DmOD9ksVeJckRZrGP8jpmoxTwHpKiK
# DATA ntE0nhRYmZ1jo1XZcxaaVry38QFskCIosgJwBGNNtB9gYW59rB8BuqJizduUoq6O+Bta4qpLs1vEhpLAuVfgKV/BO8JmWVF1Qo8x
# DATA TfYjqFiVPMuoTlhZdOgxqEBRX1ZFV79wMcYvkICN3Sc5S9NZmssszdw45TymzmN6moF6/cKUEoNUKStOkmTIKnXcIDJ5ysFAmspS
# DATA kcSSqucFcVYUZDCC7hyaEdanmQrGnhVPVu9Uu+JlxO0oYG+ylaDUHaVNquVGDhM935ixm3ABhwNsYBCBbAcF2wQKJhaXbVqtutP4
# DATA uZnuor+svl+rdHKuqs+r79Yynnnz4+ZjxLL825Lj4r/i11ejXHRhCMrlJ6OIOpMxuxaLOLKoLUOsb/iBt2+vZFRqZbqg3IgfRIpA
# DATA RlMQbJUbHBXIbsfe3zbVix6+TjFeImTsIUmx5iGnOlLuIWBsHYZpX7RUtYVOlwaD9CI4OFeSf48PE86/Lo1T43zuVcv53Ks1rdx7
# DATA xAs1SDb3tSqToFgKoPOU5ShFGlPuEr/wIAK+CJt1PXUIV4RKLyC3cm1w+wwLVmeY1aAlz96iPpVi9+aEp7JjmcBk+VaZq3XVRmDl
# DATA 2xSmFC+TseEUj2ZTDDkQLR3kJ1Y8YjCsh2oeza4UBc9Mwg6wo3FwA/KuvkXe3UcVmIisRLY+mMu+uWpXrZTnsq/AU2k2UfelKFKa
# DATA p4pSKoh90hqxH707CQ+xlVcvDbDebLY0cJ48s/vwLbPsvdX5lY0GCuGXPAm1da0z6U3mVAg3Aug+oRcekM1hzHSycJ9QwxsotFOX
# DATA VYeHSZdJfl4f68DeQxEKZqYVrpjlE7Mqk9JAT7nOmrxo0ReRbfZgtnVNq6zOuGxglIwzjoG8gabz8BGuKq/LyPObVMO6Oq9Cr1rn
# DATA PUNUUbEtkF0INF1Sjhix3Rgjz3Ut8fZnseJ7MTdWeW/YbOQt5zcV4fW8OCQyjFcvnkJi1uZ4/d/H35z8+vi746/B2PrGO/7X498d
# DATA f3P834+/ZvTW14vArv+dfvqX4+/B2Dr5e9ziCZLr+N+O/0Q/fXvyq5N/LCAcCpPC+o5++6N38nf4qUh3fEO//5rf9M3xd/Tmr0++
# DATA YDwYkF2KAPZr+vpHCpB+csyuZ8GlkkH90GUObR6Q9CFpDB8oNUmNC5zMOlNWv5cOhTIsmgp88QDTv3goLkhpt3Ch9nD6HBwAKJTw
# DATA U+Aw8kZU3u7ZURr5SThYi/F6Ayvj3fDIxNRxvGxfi+ogrhrktaRULo/kpWphtmT0SFXLQUzxnBzN3y+1Ud/8Tq6SXiTMCy5DFRPR
# DATA wped+ZGOlwN6bVZ0F870ehRloIOMBTEBJFV3WYbKwSXnpehtsBdIZIQZqmBOEcPzc4SvJe/tuKtnx9S7yfRanFMqpQtkr9Mr42p7
# DATA ZrGVXRfa6/RUOLSXMwcu3hzQtK+zWQEvxGrLVVkAl2EAbDT+bzn8X83oLxVzIRcs6NcNa1SXwQFbSD6gplgbSpnzvj5lBa6BUL3i
# DATA JMyn852p2hrBWyBYJCQOJ+ZNOihOuSw4oTiV62AjMthj9vXCH4QNOClcb9EkHBSUJUcDWtydofiiLhcjjLUJ1RBeQ+5mmCeOsDYF
# DATA zI4RmAcUqLg84JyiNg7XTDwqUhYziN0j62IajyLtqOLlM4SOZWiYLQWxWejFYocYEJSjhDlKmKOEXR4lbMMhZ6M50Kam89VOA84y
# DATA C7iISYAjhTlSmCOFOVKYI4U5UpgjhTlSmCOFOVKYI4U5UpgjhTlSmCOFOVKYI4U5UpgjhTlSmCOFOVKYI4U5UpgjhTlSmCOFOVLY
# DATA jSGF1drVLv98JlJYoxf02s8QKWxh6XkjVJidL37gVf1mP6i35mhTdeodm9Ey2lS1KTnEZSRlUGNFSiFl+X5OqWe+7Cq+XXj1XP6b
# DATA d+ZCD1r+JYbeqmeB11q5wCVVWeB+tW5DwHKBt3rNdrs3H3g9aF146DnQW01YbAIp8+sZ6C1o5gKIgjBsVheaBT3u+X7zoBYMKk3P
# DATA b5xCIFtdJxpnAJBxY9MAMmm3OQBZELbqGwDIclcAIAu6nV45A5DVO0HULBsAWafXqXQjC0AW1Dqt1qUDyHQDXQufKvmBppDl7jej
# DATA o14gCDahjeWD0LyxrB/XObXgyLQebWNRZskzmy4LlOrKAqnYjodKacmasM8GUe7NOY+CWAZ4jucvxpvkB2QnwKRa4pGsGI+kZMr8
# DATA MsuShb5g4QWVO3quRb23n9klc9Fvsj23jIvWarXyNDSsMq+mlOXKrTBXFmusnfyNc74H4z50GDKHIXMYMochcxgyhyFzGDKHIXMY
# DATA MochcxgyhyF7wTBkqAsUSncQFSJeJurulQvsdOdPYzK7o3Tv5x8V4FA9iPbYgi2go32An/ZQJe+YCs2ny2AdTXZ2P4t7O/LQ7mc6
# DATA aGqhMEHCUScqjchC3S2qV92xg7/Dqs764MaORG/3DrqCD289zo6xdQUn9rk1x8E+Qv1+KUUc+1jzXqSfnqKkspIHTYwnO6q3gj6x
# DATA pJ8SMOq+vDdWu/fTH8Gwu0PpQ+Cv0m+7n/HTe+M7fCaD4kQ//gVfo3gsTU0uwSbr75gMvyO1DhN6bvRZDaM8f1PpO1PeKyScPvlj
# DATA lJ+9xzgklT9/OaHoM8GD8iNOJPvElr/z+erXMemtE8WDnR1KahFp3r3Npi0gbypLKCaUZFMvqCFx6kvsxt39LKsw1mWJu30fZZzN
# DATA xctqkIolclVySI0Fu59lGYaiQ3HGlI3xq4qcx5JuSGf88sv65tJ4RqbJZyrmr8idOGVH9xU4IjSx/gCn7v79i39SZxqBzYtf9nep
# DATA i6FILARf9HfXhI3jkXbYD3Fckpc/FkP/PKsLn6s6wpNJ3SYXq7J64E6u9t+ReraHGayuetYNhUpQzreoyWwkUsJC6OPqwK2MLry2
# DATA zsDN2rx6aoIzpKc9xeVrdxdWzc9yYK6fWdckHkJlNWsPKlGIik6SmQMuiRafQYkHNB8yfaqugeYxGSt2c5GmYA/jEU0XlwWKlTR6
# DATA KJrLJMeMcToTZ9SZcPoSz7++xLYkmZugO8ErKzl//XqczHs4BA8iB8RX9cHpcB+vmibDZEIzs7VMmZsoWvHsHOG+DNLMosbGRaNm
# DATA lomYnJE14+WWiKRK8wrbXb+spYEFs2nkxOhl6hYIeEo9yUQ+bKH3J2SVFcT1JFr2iLyxvGU1LxljFgm4nrAe+rPJlKW+YvXeMY38
# DATA I9FPSJTUhxGxXyP0cZry6HN0RD/XcJwJ5UyoDU2ouf7ViXY50S5r+F1pfN0EMa/XZzGYWnnZKiPl9ZboQtlNCSPPOErQ0A77SW6E
# DATA EoSAHsBK3j2I2KDoWFMnlLmwgo9FT6g5hoO4B8UbiG7D+SASUqMo6mrM2Lb8FBNRBXxQctqQVi8sUdJy8JRN4CnDRIqO9e7V53VA
# DATA lAm70UQCXz6vvhu7fYSbfZ8/rb5TmzuKL8SfnwV0ip17W6rkN2E4rtbJz8oix7Jgr54Wx+dZUTayYfyaJLP9ftYYPmHYO0t4aFzS
# DATA bETGI2tRZRum0Z4Pkpi1rTpsHnr6BD2sxhmLzY1ZvhfGJsVhP5peBGXgHPkXbJd/P47SJx472y20ALRxFdzJpJcl48QVnjLP0DYd
# DATA DsPBE8orLR/I4eG22QCYbkY1etGIy4DF23AKwuvOJlpclwapi2FaZM1wWzhDZX2+Za1a8u11GuNl3x8zdWaxqX3KtqI6F0UrhQyx
# DATA ejQCy0LykqXpZDEhVfSuKJ2WvL9hIEbU6Y/iT2eRUVCkSkoTOrASpn1MO/oh10Tk61RV3AvIzayb2jYvT6mDuteTnPyA6g6rIGqp
# DATA ZoMhNZlEaeQqxBaqQo0aJDxZuJ0nkIKcM2VV7oUsu6iQf4NITTI525WGnBH17uWH4etqwfXtWvDr4YDtCDVViGwWDYwDzpB0NsYE
# DATA jBIYTtpHam7QEZ1F2elc8nilBrnLcuQTxXajXOtFEUQUMdUiiyJKx1EnZiKsqF9OjljP0EzCR9HhReSgPfZtWwHL67MwG0oVbAWV
# DATA a2IuagouTbuG3LWhs1ekHjMN64Sg8lBGHZKBDVMdOyi8PlmEqF/IMlYBZeFDqtTQgTzAVjG1x+bGQlWeI9dGFoTzazi/xoZ+jXxN
# DATA c24N59Y445rQShfIpWmUqyqbo7/CFKdqbrwb187KWOfdYCbjSo49b/TmZQ7s/lYnF/U1M+nlXQ32yGmu6Fkv51J2PhI7Q+hb0uuJ
# DATA aRB2xS7IOSR4Vwv9zDaS6XV21PaUXeUX0S18xBv68QqJlHra9Iz6u5nnV+X4JoaBCRn3ZLzwmTtcHIZP5Y6ynJOLxnw0b7XvhDfJ
# DATA cEqsMt04quppE1X93US1cmpU/ebGUZVtP4gsfzotbvr2LHbmiolfbVn0fCt6lTWxU6uCxp8l5wJ4+gfe3m3epzgkE1tuZPNjMrz7
# DATA qkgrZFmIYyF2Hcwu5ercmAb3qRzHvS1BZBXZ+Gas9mEurXDgiElEk8GuZWrnFP7/E9mmHT1BpYl5D6OkAenIlOEwpOEdsJ0xPUoG
# DATA GmZgigqUzWI1kFLRCdVkSyipZu+vhbTEkJwMigyz5B1b9JYueJiJ0EThRSl43fgXv4gxpLB7ZTRLIcifHpHtmwzTzItqx6wfDcan
# DATA LBzPlWq2eGz7VbNlYMl/2bNFjz/Ah6zEzxSYbOWSRhlNreojNiyX2IthlVusw9mEbGIy6Wza4X9jeOHXoA3mGYQnv8Hfi7TD/3r8
# DATA FfMI/3T8/fHvvZP/fPLl8XfH3578F3rye/qkuIXMOASxUALnkD0GIn4FjOLJF3TD707+gR76Frd9f/yvFI5+8vfH3wOX+A1jEClI
# DATA xzx8FmYYpnplEwuu8CCeIEfpmYLyV3KHo5EYLJxk6M4SYbKIHlApCo0AhpUheFBPqo2ecRx1aDa+Dm74UG9joAGA0WoObWhNJnSB
# DATA XTXccKFULg9tqOqIvg2cDU3c4V8W7sf2FavDfZT01J6WC0cbcgRyYMM45crusIabFduFYw3feDoeoJcJtTNkmHRngxDk9WTKmj0l
# DATA 7wP0/dx3Zfu8ePELG+PpWbP/ieIwG3JPmco2KLhQkmmo17LCkaBjFoCGp1fB1VbLfMu6Lpzh6WlwOEM30p9jpNfcwrMM8C+Gp/DK
# DATA BveLH9s3Gtq3HNmvZmCXajmXBxaz8LpazmXACedSiRUAkIAU5y/uWInV5xznExSKS1NB5UBb05uoUxQPb76WbcVaohtW0oi9ovP5
# DATA tiGR0HhZs9il06TDK448HmtUHPPjuJZ0aa49Sk30o9kk8cIh4994yI/IbIg7MZbGczZBzgKInuJgMQLvRvBGqR3Vaq2QrAcqzvei
# DATA MEWE2LbrTOGKESORvTpCqZO1dVXU7dmR1C9HK3S0QkcrvCxa4YZDzUZTm00t46u08c9i4l+Ehe9YhY5V6FiFjlXoWIWOVehYhY5V
# DATA 6FiFjlXoWIWOVehYhY5V6FiFjlXoWIWOVehYhY5V6FiFjlXoWIWOVehYhY5V6FiFjlV4Y1iFgV+rBZ0zsgqjbs+PGs8Qq3Bu4Xlr
# DATA UmHge1W/fFBstT71G8Vqw2sE9He/GlQ+rbW8ileveNXGQauVy6WO3652evMYOwqrvhRjV1sgG8pJPwH4tfIAv6DqzxH8as2srOXY
# DATA Wkbwi5pR2FkEJ1p8wGaQC75SbeWDb1VXhm6SmQu9Vg7WhB6cKXS7RJq+V6s1DmqtIXWtxVrroNbaOKf9RRhhw/cCv9GvB8FcKJ2g
# DATA 0253lqIot8cOSrvR2EFpghZ2sN4Nmo3uqdjBsNfu1XPYwS793a1Y2MFuPWgEBjvY7nRq7ZqFHawEtWb10rGDZpsahP/3N5qvr+H2
# DATA iX3rLdhF2hyfe5sZKNXU662Iups4LEj8lgIMA7USV1mg9WFhceEFc25322jUBZKfd5O55/mwA7y6/LHDZOt04xwKtOmETBEjNx/U
# DATA 3XDeULGwgfnI2psL9Iiulr3Ky7y9spiST1oFvk/+S/2xZ9zriYNz2VqYz5M1ZsvaJLM94YCDDjjogIMOOOiAgw446ICDDjjogIMO
# DATA OOiAgw44+IIBB22+myRbvBhCSuOj4oj+7o+a5Zcr5QLNLNVPh1yEuzJl05ivN+SQDB90QyN7mX8Fl64zRMCR9//9b16rjG/dKBqX
# DATA PqT/RqCtUbh398qvfXjrA9ZS53N0vFCDQOhHCaLEUx6KsIRlDt8gLl77CPcyHS9spwhx1zyFT/yud+yjbJI6L0qn8CNHr3j//uv/
# DATA F5FZSPtOtVJ+Wa6yuCe6BgSpUWYOIebOdp92ttud6X7ez3RvSwq7CWe951xs6zFh76JpmCdK3nuo9ra2y1I42LWeDn92jkZeBgVs
# DATA /jD7RTPAFiUBzkoAy/tr9Vn9d5naJRVBXtOLjK7Nj+F6DL1uQj+kh3xG+wGckKhaLAXUD+NJyXsUT9n9pAXfpQKKcPlsLMeTVeHm
# DATA ju+HmZTRGKKNSY/PImeiOXMKNwvl/CSCqRwauR3YRFevdHNNp2CtFuSMIWcMzRtDCz2qE71xojenmVE3QwzngdRXJlp0E4O/+CRp
# DATA G0Wch0a7gZphvD9S5C+loabwkRMaFjoQt+jhZlGSSEPgV+Ee1Xgc3pDP8h2iQwM35MDWblmimbIx+OsxVGfgH8uUbGweDPsuRLXD
# DATA 4b42w31RUqBPopI+5VazGvbFbkeRheaPq+/l7bncszzmT88CvMvKiy25K4/W8JN0rgpx5T5aBZWu2FYCXHl8mIhYUzKDYEwIORaB
# DATA rAzRUrREImp4yF4okWUS85DGtQN4kX8BeZbJMK9eJCpFZPsl2XgXQhCGakcoGvU9NpT1mVNpNGp2sFzYeVEA2iy8iU2SJdDkmJZy
# DATA wNiABWXOGHrAEoQ+H//qzCX3cOOSeygHzMVK10X3LmwRdIQhswGoOPaV+nfKpK9ozOo4iiWUR4eh+FjSR9S+qQhkknpP8xnhMVT7
# DATA org3HURTBRaYqLik42R6/iLLpezqyizrTbYss5+so5WpfknK7CcQIEI+thOKkA2IYmkivY6iBc32hZFFuUudOC4mPbJGDE+rFx2K
# DATA 5pQe3KYiCY87ZXGHS/qQ6W/MXDGNjku/PUuPzl9a+TQ9A8X1/sbF9X4IcDsvZlBfn/Go0r5o6ZvGQL3ePvzhT6IjsfbbIRS0vH4y
# DATA lIaFycGIQ2ONupFHBTUBLQyoHPCq2AHfi58KPo6hCVlhzgu/nb/Q8im7skLLRuEty+zx6jLT47nqFUU5ENey8hJ/BPbhYxigJpQK
# DATA K3AgjhiWR+6ocYK9cd49Lt8e47uoE4IIGcY9sTxxbMobz/jwHIsnjIB2uYB+L4v7zS+RyqYl8n6klOswfEzVT4pwKeeDIj3ASHMS
# DATA a0OE+hKPj3ehBRyJIKGAAVWr4f6NZ9YIAGY3D2Vxqo0UlK7o311Am1lMyJmK6WoJc+fCmLwIfjYrCOdoc462eUebXaWcj8352M64
# DATA 2LjSJ3dJgtMyJZeZHkZAVG7YmMbFdo1Qg0siz+U8WXrvCex93mSN5acm75vhmbD6/RTQWRaK6a6sSxk17jTUWX1DDtuh9pYZcBfP
# DATA C9SuvZ3O8FTAnQSQAe7UdwtwtxQb58tlDY4rbwy5k908cBfigzDGhIIMlWLOqzkHonog8x7qEBZ8do0yY7+wrd07xEIm7y9qlFd7
# DATA +XyfH3kcPUVP1LWeol/WPFbjx96mu4/sZ2rlNW7ClYg6bZpiNy1ZatNnF1Jnu+4O+xSK9wlZnqPoqGRLPitdZ+kE4BA6TDyfW1o4
# DATA UbA4vWFtTNMkZbpj1Zk6C4oTplc8cFPQxh0vDg3uW8Rjr9z9Wl2bX6y2nXkMuKQCq1bKXO+sFk591EzDL9We3E6+pkJvWsmwUyha
# DATA hb1AFv5T6fpGFMeBTBVZNXs8mwD0LgvbScr6qZZA9gYQuefEeM4QctSLRJ1J2JtaCLn39LXiyd8ef3/yq5NfAyJ3/PtFdNw/L8W/
# DATA 0Zev6akvT744+RUue/TP13Txd/z3VwDH0ZVvj786+TuDhPvm+GulkA6FrzG0U2nIdpi4G2/qs2UeeqbOeH8dHoTeG91YzmKJ6L3a
# DATA V8Kz394kjkZd6kD422EyGXSN9Q/P92wsvlO4EsR1Njhium4Cl7ZQRNlpkC1QqJ4HT0VPqaF11yLkXoeABmtNePy38CQcRy6bEZhO
# DATA 4ao5csuL5vJgcn2KDpMLMjg111d9/TSY3P1QJMEvAyjHm6/IdqR/aUwQ1xVGczQYB5TbrOguHCgneRaymTNC5ybzKjOd0oaNmkwN
# DATA pYMiy0VXFF7go+EN/S5b2/uzkBrFNKK+7cdx+qQA64eevv/gp146jhQpA8ffKW1KFWbGNhBci9MNaHPL6+hqE2dpG7wp2LnliXHo
# DATA OWc9XJL1oLF0ZzYaXggX4tUZDJdkL2xkLmxpLVydsSCVdFlmGEPhZja0y6DYWdkA0BwWibvRGBwqMmXMQG1yiGfzK7KlkwyHM3TX
# DATA WMB7BzOIDjssWFIkpXzpRPaIP4nYQSHeP2RYqjbb00hPRcbXe/GET9Gm6caEO4C0UuWb1TAxypADsggn4udQv/ZorhzzAQfeEfRe
# DATA 8gmNaB4nr0MZmPSmJe+hjrccUFCwsHkn8ILdImcFNILMaFowyQz5AV0cSAf3KZPjjniPOe0jcdfwXs5oxBwdnJBH6wKITFUJylXH
# DATA vHPMO8e8u0Tm3Yaj15kOdq0zy698pnERHtWzzjMcAM8B8BwAzwHwHADPAfAcAM8B8BwAzwHwHADPAfAcAM8B8BwAzwHwHADPAfAc
# DATA AM8B8BwAzwHwHADPAfAcAM8B8BwAzwHwbgwAr+JXu9XK2QF41WcKgLdsBXojCp7Fi6tkODo5jZble2NOoTRo5rKrFrQaQTRHVqtU
# DATA qABqa8hq1qtbZ351s9Ku1Ktnf3WlfuZXV5uNdq179ldXq2d+db3SqtYaZ391rXxtZV1rXFtZB7VrK+u6f21lnWvXreZVZniuXW/3
# DATA 6vNmeK5db/fq82Z4rl1v9+pzN67ytZV1rl1fbVnn2vXVlnWuXV9tWdvtuhLUrzLD7Xa95avPm+F2u97y1efNcLtdb/nqczeu8rWV
# DATA td2ur7is7XZ9xWVtt+srLmu7XVf92pWaCq0zv/q8GW636y1ffd4Mt9v1lq8+d+MqX1tZ2+36isvabtdXXNZ2u76SsrZdD5WyV21U
# DATA +kG9fNAI3qaveadDo10Pap2lj9VqDX6sWl98rAZHR2Mbc0xNQCy4vF/PBek3q9XKYkyCcuBVgqBfKQ+rgVfuV8pzudEOoqDdWIpk
# DATA b56Jpl7NaOriz7Fo6s1yGAX1PE3db1X9SpCjqc/x1UFTb0etTi+jqQeVer3WNjT1sNXuheWMpl7zg06lfOk0dXYGF9u8Sd94OmWx
# DATA XWPRM29rUxzW9jPzQHSzFLds2U1v1GjwBk1sz2Qm+uJuxzr8rPIaPgi22baMurUtYyXQ3Qp1PWtdiks5LQOz7KJrBB9L6Ifd5PCV
# DATA Fv2IP2VPleLnJXrVEC6wFUuwlYXg1udhFqCntprq/WuybGV+HS/ZfaDWenUNM8sAai9o5ukuzJ0oyC9vl1fD1u2SWuMOX1bX2MnN
# DATA fnUHVXdQdQdVd1B1B1V3UHUHVXdQdQdVd1B1B1V3UPUXDKqeWYxKu2Fn19h3lGrvoWh/ZMIfd4RYxV0228qDI8aVi6hIcZh0oz1B
# DATA V9BF2WaLRp1dE5GJImyQvUoQ1AO+ilmeyKale5qNzlNjhThXv6FRakA6IgYXxBTCbHtNCTweKthI9ktdXpBMuwiZCxNfUM25bZRS
# DATA GqqjnXKhXtuFcYSDKju3f/6h+u+Vvb/6C/w74WA+ur1foHK1OO1ctt4inB6qAnufHYSjeDAIX6kUxoMZTfvTV6oFSMa9Enz+c44K
# DATA T2NNXD7SePpHs/39KJVxkQXIvIf33nvFYOM7UTzYwRtens+eH5X8JtPk34pfF2j96yz/k+nwzoUiAYgADk3yEYTmx49jgcr7pYoO
# DATA Ep2zYolgVBDBC2jqidAhv1DVGWjiTSHPNyVzWdcgURKCZIsC0nMmZBqydPW1deYUZ3DcW2HJfmYmGpBIm5OnpaezSr57ByMLHFdz
# DATA GjkQ+1AJgJKLLXnDMZaB4C8LeYEOp1PndOq20ambE3NxinVOsW6J5s9qlsVNUbLzxhO0U9bQysfJSNndy0u67c8gjQthplXabQps
# DATA MQJvNu7EKmjM71iNVYtVMY12XpIuj9ZakKMz9/Urdx9gaKKuRUdcvOFabupnMm4rxbSMfAUbOGFCPTCAQN1gGafIKvpTFqiX4FJo
# DATA +Xoy5uup7h2IxUJrSqnNAbHlWU8yzhPKVhTnCNr4lJQYxrXmEPKRv6TH0YmeAqImsl7oqczDNFKtUurjdP9Y2UUst5cp3aqhUaf/
# DATA kTGkPG1IQbEOeB9RKqb5sFBPVA7FrGNR8n6GkXPhkU5/Bt1irT+mzJWSx5OG3EAreGABoIqntpCjCmcWBRmXUOiTnht9LGNWYkSY
# DATA QcX0KnOWIF2XI/dUFy85onp1biwmN6bJWLENuK4kE1aTg/pZOhtjhMaWY+g5U13rRF2r/5+GTwSuAKuQ7RlMvsZHqlD14BIehkeZ
# DATA RSUDkMQevmrvccSOTB03BruGlinGIGJ7yOG6FU/XJZvfj7d9klCmtTEYhlznaN6gE/4uPCieZdtrVUCmQeX1AoWGyqJdFCUsbI25
# DATA 5FhKLuxSFx4bso0SlNMJEBk6DX/SE4xMUE6zbhjQGWatzJhqTLXTppzKBupzBskRe33nIWuiDPb8C5xlo44zUJ2Buo2B6szRF8cc
# DATA XWlm3nBhZXuBfxFhNsjZqdJi6O9pnwck2CrKQs0eYb0ehcK6qfLLz5aa6GlAB2srh+DmeIvM3Vepg55vqfo4Wm6TV7M8t8lLHTUL
# DATA B/xtWXtZPCYmrb+TwC0lbzwadXR0lPrS3Z8snDJjDz7ZPCuEvK1n+Qunaw4CpjfSaK3s15XN2NfK05w/2hhjg225eLOyyrQ8MPM6
# DATA ZmPLljQMThrsYY/q6YLBfOUNzLw5ajn45vAV83Xh9VmMmr+oty2VYoHYdSrhY6ReXKCITCIyXcI2Wd0K8DHX3nH6VZqCJgD3q3cf
# DATA DQX4TblpaMjc3FjLN1RE5IP8rIVlwEF9H0fJeEAt9ANe90BeZPMPVjNTxEWRSc7phOcNx2mIiqtBb8ZanEdKc5RV6enoqsmfMfYx
# DATA e9DlqZhpMsPATgiZcTKWBLMU1VWp0l4TsQcTMiI70/URu8/rDV4Ki/9IR09dlJk0W+BeiKrEeYScPJywanZyOKIpG/0UDyGHrivr
# DATA 0tjcl8neYmxeQJFix012VvxZrfj5Kuf8zM7PfG4DfuV04fL8zIYnPs/jMFi1G4n5ugr+sl75pR/eeDqWfTu8Ck6mTJTMUu1rPYVn
# DATA nAVj+j3rkgH4Nk8DMPsbA42N0f8Bd4OIWB5grG/IGMtmmjDPFVar7PhNOe5XM4jVOrxM8/jj6ntR6my2sd9+DaN4MWW8lm5Sh2+M
# DATA mFCG+c5b8eunIqatYPJ5oC+aeNZOK5ZgC840r/or6B9FVS5gTwi1V8qE9ZE2j1vYaX0l402fFt3qprHljRxZBzakjoH6jrk4YneO
# DATA jRqfdvOccfluYnfPS8li0ss0dlQ3YFK/oVHJ3EFMIl6z0J7pZxdQbdYKpAMehLMRzYewIJBO84xqk/4u4DRsdvEagUUZQs8+AZkZ
# DATA CGnpZUrePVw+iMnesRfJ2BKKnnbUaoYn6xHqqENPUTOxwSMUgM1Rig1rPOvgGZsYUbxWoQylSRgrehNY0uFYeuq58swcKKp3zDaR
# DATA 5DLWco8YJM8iFzkrdsmjORzTEg4Tr7DNg5iYadVNIsFHqZmfB07UISoZZQYjQztThfcxo9DpnOznbdZkAbNnadyBlydOLGT28X87
# DATA +fL4Dyf/CKr18Z9OfnP83fFXJ7/1wM6mH/71+JuT3y7Ss//p+PvjP9N9f3/83clv6e7jP9DD/0b3/urkNwWPPn1PT/7++PuTX4Oi
# DATA jaCFpP0r+vub42+Yo/0FPfIvdAtI2n/06C7wun9DwX5DwX6Fp49/R9H6Iz9JQfyO/v4OWO6TLxxd++ZPCKkTS4ZREWQ5QWRp7hT3
# DATA VR1qpgDhDXgZmFfLH6gRItQ2bUGQYOycIjNuPIgUL0zRrqj3m2ioPbPBMqN1LUX7IR6iPihy6OzcfC/rHq4anm2VyOURs1WtSq2Z
# DATA Hl/gipnO392Owqy7fp2+cGVsRzTWXyQqm8JldnWsRzK1tWJhUveCsrI3KLQLJ2Xf7yfQqQ8BMacxdaTtV8pgdjspoiT3JlRuC3vA
# DATA xedLFgt1UgfR4A7i2udtUmTfpbaXKkylN9SbU7apf6stmKw1XRf7+tTIO+y1G9bPOaxrvPV2o/mL4bm9wpH8IgfyjcbxrYbxKxnF
# DATA pSaapGe7fa+1qVwGoNqkUbaHrkoed97K48PlXJCdlJSGfZbKCKd9SUMPGyH7smQrq880PQ+FTDvpH037w6zArL2Qoc4NhSzGULwJ
# DATA kfr9xDPRFfCuZi5zbEaJJ61mOZy35N3jH1mgOxUyMSs6yxKW6lURUDpNxmRt9RUFdxq2kWFywE6shyxVBpBN+dWJU9Gn0FnagTPC
# DATA 8aUdX9rxpS+RL73RkLLRfGVDw/dqbPezmO4XYLk7kLQDSTuQtANJO5C0A0k7kLQDSTuQtANJO5C0A0k7kLQDSTuQtANJO5C0A0k7
# DATA kLQDSTuQtANJO5C0A0k7kLQDSTuQtANJ3xiQdK1SDYPgjCDpXrVX7gXPEEjarDhvRI+28wMu1iDo18uVg2q1/DZ9/8V8PkZBawne
# DATA qun5zVo/qNUPmsBbNfOPdfxuo+vPPzb0a4FXoUer5aLf8CpV+uBVm8VazavS/+m3RrHp1aoe4Fl+sdrkaxXcHnjVllf1cTcul72W
# DATA V2sWK779Vt4JmWdbVbtBWC8vY1stqRsB4tM48CvzgLZ2ve23O8tCqS3A+GxKWjWPDJZwLYBXPau+1TzJPAqDRnshhpVK/fwxrPjV
# DATA LIZB9YJj2GpdQAyb9SyGjfrFxrDaqJw/hlVuEpdUyjVqJOeOYa1aubxSDvzm+WMYlIPLK+Wg5V9ADBvNCy7lbUB6MghpkJ6MZxZI
# DATA r1UL/GorD9Kbx+bxlXAepNfrtqIgA+nVwyBqNA1Ir9Nod2mObkB6LbKOq81LB+nx9s/iOuu+VJ3j031uPbTIosu5hPxmftajM4Ft
# DATA LLhsKe+x6XGnWOlG+7u5kOcIfW9FNK7HYUHiPu/8rrLrW5a8Gc43v36vQubJ2qZraiVtvrM/t2olHcF4euNRznI3jgUcMdC+cGwM
# DATA K265BFRb5oBmP5wVnvKCLeL5VG3KlwYKw/JKNLC8snw71MIrSog12azWLJ9MVN0Y7BImqzjotFZD97ISLthlsmYWsVjbVHKtaqSc
# DATA 3esLh6cCqPUrp1FZQW03H3UQQAcBdBBABwF0EEAHAXQQQAcBdBBABwF0EEAHAXzBIICoC2qiuMfWaSHEoc8CJHwnBZZhK9+R/ODT
# DATA YXtSW+Lu/7SHH4uoLXc4EBGP2FPDm/pKcft5uVAp1Ap16iPj3nwPqW7b3dWPm7vv8OtMRdwZFWLw30a629tTT1i93u6d0dpcAkBO
# DATA j1hZ/NR7ZJR8unf3qX6D9GR0Rdm5T1V3Rv+BXmfPMcY4Oraz+1kuJ+/wIWBtK3KG7s6larR3lxLExy9hjPK8Hc2Pz8EhCSU5+akw
# DATA fxQ090oKgrfL5lx+GvrhLXXeDx1FViv3aNRlCVk5ZUz1URh4D+XQMZIwpg6WMXcmYVO2eIHc+wv19l2x/JeXzSkpmSb7+4NcSgox
# DATA tXPUIkkSB/pzfP/IFIECKiZ7XCu17Z92oPOI5O4W9nM/vUWTCKrYCQ1ZEWXMqHMkhcavobeVX/Ob5Veq1fKd/dI+3Qtj8We44R4b
# DATA 9Ts4tVBQAco2dFze1XdHT8fJCIJt4eBhOBw/TvLPlv3FZ18uleuIECVkREW0s4/A9Be5G0p68YhXNnEne6B25FMy3lkWYoOKSQrw
# DATA gWQmCyYC7riDDy/7zGxMel6Ti5QTr3/5YfMO18U9ayKDki5Uy1iBEwAk3CgJ17XP1ZyElfE1glFXh8+yun9HVY3PdRvgKfAU2424
# DATA CO/d3zuMRzSxKvGpcq6XT6e//KW6eBi1n8RT+yfpLe7vTvs0TntvTCZcu+VIujVOI32cRVIPfvlLzAfv3acIhYdhTLM/zj7000OM
# DATA k0sq85atKBlbjUj6R2kodz7n2b6dJ1JGEue8ebF4fF1Ej0SBB9KHcoq7HXkRTdN026R+x0xll3R1fD4uHtC0LtfpocjMYzLk7Vqx
# DATA pEBVKSwJEmv89IgJynqOs/Y1afUSjPjUzKFap2XjtGyWadnkD1o7URsnarOpqM1KAfLLErt5A+suPLpCbWIU2bItWvjm+gTUrkJl
# DATA XEwBuvwYH7wdFEd6exiPZtPoNB1r/azpnMwFI7msVMPnJaFlb4jShK6sk7DWx3wp2nxcF4rxR+iyOL8TFs6g0uEFtL6sNHFxUgBy
# DATA fz5jzHqSlRPmRzZLecla8oanQGW+M58R2oOTZYW5NUs6P+jPqVuvf5e/+bv8fDbjwcpW76ps/q5K7l38YHWrd1U3f1c19y5+sLbV
# DATA u2qbv6u2ILV+N9jqXcHm7wpy7+IH61u9q775u+q5d/GDja3e1dj8XY0F/fe7TfMura9i2vBKdXV7+vociKnroUKQLlqJyBptqO97
# DATA ImglHJ2hqZx0YDJCYvYAbDJP0oeQWprkujwJwS941YIX8HDUAEUrGrGQqocdBBy0AIWHhgRmRYwGquX+Uw/9K8MMLNkv423PVKVo
# DATA mMK8QSuCYRBEmGI1bq8HtoGU+bMvJuSgrW7qtH7q5GZKz+dMaVsQ67XLgvLmrmyf12UgPC35zQvmdtripUthnStxsqwhyCcPTUsV
# DATA LgpkxtdgZW+AOOozIha4oby5l+0c1MaVeC31fFlO7FDu0GQaKppQSTKG1j2l0BpOWOQKjlEyhvA0mVVkXzH/lNdeRKx1LNN43toF
# DATA HUbM03lXUwEPqILKlBt5Qk+FFA/oHQfYiShUoH2wyVh+kl7OjBzo8mkx9O1zEWYfa0bOacdepWT69VhKuWrpjCVnLC0zlnJdlXMz
# DATA v/Bu5pVG1vVrquuaT9U5ZFnpI3gARnQfb0bKNNbHEzRNyADPNbL9Gc2P2dU8iZQG9oK8NzUXowBuKYMnaorPdWjOsZyzGhZF1M19
# DATA NK7qZswjEpWu0VfGsJn0el54kMRdXv0cJXHKLvGJ1tSW7iADj2cJ04puJe8RDdFej0ITEfWU10nlKDEG34HEJeX9iwjkyGiBU88y
# DATA a6fU6GdTMdxYRg7M764mwiHGJe89pbPtDePOJBn32QGj8HFR2GG3PJ6nHIBuNbqv5Z74zN0Tsq0xUmrwOlMeRVMxI9JM+nmQYCPL
# DATA FDRf2YA3DhlqaHV7GqBX8u4hMynoeDxW4G0EwS65Ox4WtnGV0duh3GWXuYczEuiLR8gdjX6XdHOqvEN6G6+Mr0ne+yHsGuEW7ydG
# DATA dR5X2dyikoBZLAWssfNU6lLJp8kwmUySQ6XvLdWfV8l10XDV9yQTR9jXmcw60IBhDLr4rrJDvFnahOFuoOlUVBj4FGV5XXreZHl+
# DATA 9oxhgWcBkDMgi46nIBGsRbFAlSJ8gkFqykNYn0wG27CkNolJA5t6qZiGdHsPJ9TRFMw4KNUBOETBBOBFTyKGz6PmUTYOpZCYPE2W
# DATA 5T6q8gAkeorMbISBGWtKyTidT6TYU6eRgl6Xes4rV4iP5KjkwmzeI4xo82CT20hr9bpF7TjGMLfSq7zOiZxfKDGlsCbzMr8yv/Kc
# DATA r/XltfSLNCvT+C72NbxcIo0mY2EJs4Ab0cW+jRdMHnLJmso6RadjdcJoKRf7Vl46wb7v1Q0z/8Lbs8E5ffHP7+wnQ1zS27pJMklt
# DATA vuU/H39/8rcAUp78I3Mnf8WEyy9Ofnv830GUPP7m+OtFwOU/M8ESeMovvONv8Q/DLL89/ubkbz1GX35x8vf050shXKqA6UWMtfyO
# DATA Av/6+M+aXslgTLrtW1Auvz75B/rtjw5hefPnbY9kpjVJYCSxKYxFo2S2358yI0dkptXwOoinUNeQU8RmIjYbaduFTCmMeiHDW2XA
# DATA ZwsmlZkbMCgwC0M+g7qWX/mId1xQXxgPvE/IYmQjypEsszmc7gWuGmO5tGAuD2jJ9TK15o+6mgryKH8zKqu59YGquRjeLpJmScYq
# DATA CymoNUzZa0JNYuxIlhuU1oWDLO+prVUDah5HxcNw8CQjNZFZDd4O8D8qWbB1OyGOG9EoO4E8m8LrhF2MEAYaNYoiMvKxAE/18ojn
# DATA BoqChPPz4wWS5Sk1b7VZsqw5XRfR8pREOJ6lG+PPM8ZrmOVZh/YXwjV7ZcP65YzqGw3q24zpVzCkS71ckgNmQL/G9nMZhMslSfVo
# DATA HkqfmD0XqmVSSS5iWeB1zhDZHncwziLFnNxlUeaNz+rhSSKgQOmb2lg35/iGHLdRDrW3Cdwy5+hGlFQyjPYnu7ux1c87pDk21oBF
# DATA +SAVKqD30zQzoWTkJ8sNu7x7FLMYhoCgCeMRry0Z2iWsnVheoDzDKDReyLpnoSGVb7Ub0Rg5jMlsOOxHHIvQY9OEN9j1Ike7dLRL
# DATA R7u8RNrlJkPMRlOajWziqzbvz2Ldn9u4d8hLh7x0yEuHvHTIS4e8dMhLh7x0yEuHvHTIS4e8dMhLh7x0yEuHvHTIS4e8dMhLh7x0
# DATA yEuHvHTIS4e8dMhLh7x0yEuHvLwxyMtKrRYG9bMiL5tRq917hpCXS1aet4Vf1iperV73KN88v1oe+OXA8xvld2uNptdoDirNildt
# DATA znEt6d72Ig5z6LeqXoUyOvCLTfq75bXqxVpQ9P1ihcIPfvFezaewm8GgXi365YbXbHh+pVEM6JZasUqvbxUrQbHamCuTIGq0u4t8
# DATA wCpFu/GpH5SLQdmrNH2vPK1Vm175oNF8u1bNh1HvNLuNymIYzZoX1MqfFivlRrFJkarUij7lBcUoQEyLzcYpZE0TuQWOnt+U13Xi
# DATA CWZLHS7+OkfC63DR+lJzJwIqzMW3GzRrtdoZaHlcfzUtT5qCRctr14Oo6m9Ay6t3oxwtL2p0g1Y7o+UFvTpsa0PLq7ZrzUpGy2s2
# DATA ar4fXTotj6t9cb1hwN79Od80FRXOXn5uBaBtgxw7TRK9iHNT+bro/8MfauF3TltDWG7srIK/WbE8ncJnQ/bkwe0ge7VFyF4WzBaQ
# DATA Pe2AXJlHdk6rDFUYO1X/bI9Rhe00NgbMILZiG4Eeu9UCV3k1+y7L14KdVWvMiVNywhDtHHzOweccfM7B5xx8zsHnHHzOweccfM7B
# DATA 5xx8zsHnXiD4HKcNpxGK2uahNL62bkBjBJHkEMsNLe1PPUMfQ28w2Lu7M1jgO6kU7+qO7DUK5ulHMq35uYcPuy8P8pWMa/5u6ZMk
# DATA HlEAH9J/4EPdMeblh7f0sfMsLqXpU+Trh7d+vHAiXQXwMj5rUtR9s0NBh6rBT5qt5BTC3cHqNQer3YHqF+RA9bZ64dd70Jr9kpkr
# DATA bRFHNMhpYe4nSRdniz32E5pjtkySQCBrdLav+3z2s3BGkf++YK32ZQfJL1q1ffm5/KX67Rsck8/8tEY/PBKBOpS2lp1UlcNozDyO
# DATA KAppMowgBMNHa6Wq8Ql45X5jIovoBubPl2cnxwuQQSZbM2vsPGeEnik8wEmvB8e0PtAsuocIXKoav2L+8Pk2IuIL1UQO5IaZdXI9
# DATA YjXXcZrVPO8MKmdQLVGjyyqUE6xxgjVntaNW2muXI2TDfbpuBmRJiXYFa2D0k2myPwnHfUtU/Np00y4AYEnj8o+VDI01em2pWSzG
# DATA AAK5QMFiNfbrwXwYjjlzrDF/mfLthagWf8Dy3tI3Um2EQgp6vksQLn4Ttjq/aORFTykfvXR04fLBLFr8ziidDcKpqJcfqeQdIqFj
# DATA 6sR7HvV3g8FlyBbPWFNpqrkzM9YAn2sNF/veQJSnIfHd9USEXo9zNPxd7LuY/vggmqQsxYSVKubbiywMs42KYUwG/GxMDTK6YDXq
# DATA RtaJzlnQVJwheLDCABGD+4IloudYk9m0TILMOybpIa0V5A2PjPkhvY3BUWYASFtR3SwHZYrymBzY9Uc1oaNMfUoGNDlxlK6QluoA
# DATA sKh1pSxdKqgCsbiU9wgC39HIY/DKqEMFpeWneop6QHlfMApZieqdtaQpFp6OtFYSz4gms3YbIvlcLswkRjVJBowvlnFANI4mMwh5
# DATA eTrTjI6Xcm9G8gKz2B0q3dTNUI/Pz/TDMijcBMRNQBYmIHkL001B3BQkPwVZObG4bi1NxetgpkU/HDNsOMQMwxbHTiOlu6elIOfE
# DATA Ihm1o9UhFfooksmMpfM4tQUgMVYODsFPmgkuZF7iUVrsjJoy9V1UCgfREqXHTdU2ObXju2/y0mYW7/ZRNjti7nJ7Fg+6RotPRYYd
# DATA jYtuY3V41ALQa/S2rPYzsAqflIWlLCD9YwbPNldYRaDPrBju2WRxVnav0NBtJSUPAVfvNVsIYJWqz6/Kxgj1cusO07PaT72acA+b
# DATA GX5Yg8cYS81G3ce2ZaIcufO30wRVHWZ4iz+tvrMziIdtjig+rL6POuYEm7LozjfkY3bvbUnb3TlMubY1ZTXeNjUxoqwxNHOli83A
# DATA 0uzVGenMcg4nXTM95c0PMlFV+ZjPhzkwF++kNt2B7CyQie2Mb695T4YmGfPxNpkK5cjq3Ycxs5q6EcOEqLVWxUswTNLp4EjBL/ET
# DATA rEQjxc5rNcLrikdTGQIjkcPELsm0nyg90VCg51o8loHiIyM1Sy2Xp8Xava2kMD1YZso6VAe1rjYD61tk4Ac0Jx6w7z6edGi6mGUh
# DATA 5qjUMQDFZXd0apYDTwl1C5+oLTrUk93nVQK2jXlvJcz2YdLGI9T7RVKnqSiepLJopihgXBYXkV1WK9kyv1pr88s0Ocmwn0Dyk9rF
# DATA fmSyCt4EviefRwbBJRlZ8j6gMbPgsUpeTEbYkfI/KYgYdedCiZPdKuIO05x5GjYY4xZ1LyKrTMezZUY11maU6sUkm96GH0fM+Xhk
# DATA 1Sp+NVWIQ4plyo6YcDJQq6faNwMnArbBhdCqlZUunmbjZ3j/9o8yf2GEJUDsyRdyLoBj3OdxO4SkLqMr+KZrbZPBFm3yXYDo0KdR
# DATA uytSoosCuTK1zb5MzU2odSojrZW3KEyPsLiniXD0CNn8Ij3M+Sm2SAqMlzUjv84K5lc2r2HvJlTENEYOoiN2E2R1bEC/ZBaO8u6K
# DATA w49mt9QE2ROXGWvIEOrh2WGlF1HVoqhYW1AHxomcRNVRslbEBQUa4STuLM23/EAse+vsgdhckWy4+36id8Fp5Wk2wdTuNDhFVEkq
# DATA SrTO79JpDLHnxQGRscTG0RRoXhsl9n8JSMw7/sPxVx5jvUD/+vPJfzn+6vjPx98sYsT+n+Ovj78tHv8JALCTXwNA9m/AhZ38iq7/
# DATA 6/F39Pfv6O/vj39//L138qWEjqC/AXTsq+M/nfzm+NuTL+nf3+JNYJHRmymMryiErzSY7M/HXzma2DNAgR7Jyg/28XSUSn1GgR5H
# DATA yZj5jQxY56Gd2p4YiN0EyufsbcRAY7mklRgu34U+OhNW5zdQDxKLhDw7j9dSxd6CucTs9tGRw4nZPhTVEVw1TSxfIJeLEYtH1hru
# DATA G7qW6l8WWWKjKQ4Bmj4WX2WkiyYXyRMLp4Io6IcpDaewYMnSTXo9hxPbtNQunCl2Pxx0sOoYyQLYUQaoDoe8056XQAa8TuL1MJXw
# DATA mAvHcn9mlQMk3eEw4skvxhJeR4x/ETF9w+vG0XQJRuzUSrfaOsm1petjiJ2aAscRc6P7RYzumie29aD+QiyKXNWAfsHj+caLIVuN
# DATA 5lc0mEuNtPMg2251/U3nMlBidlrFMax2cPQTeg6LD/mEIgUmlrqwsEi0JunvgME+GKdCVeKkTcP0idqrggjEI5wcwzE+lSWbocQA
# DATA MJKh+gC8LgVr6mZkJ6k2Mqx3tE0A+FSCjXawCbC2FZOBsMQumEF3IZ4usweUNcDgI9gBWL1Kn1BgJh4xnONcm6h+DbBLG3vIZtNJ
# DATA LGWWjDrRZJQ6jpjjiDmO2CVzxDYaaTY8gbGhcXxlRv7ZfI8XYOI7mpijiTmamKOJOZqYo4k5mpijiTmamKOJOZqYo4k5mpijiTma
# DATA mKOJOZqYo4k5mpijiTmamKOJOZqYo4k5mpijiTmamKOJ3RyaWCeoLJKuNqWJ9Xq1qPkM0cTsZedtMWJ+UPWqrcanxWq56FP+NKpF
# DATA P6gPijVgtfxPfb9aDDy/VvH8csVrVIoND3fhDr8JDFg+67q9VqvRWyCMAfBVK7e8Cr2j1vBqrWKLLlS8Zh1BBl4AjJfnI+wWXldt
# DATA 5YMN6s1us7cEzFUtW2CuSiswYC6/nK8P7VqjFi0JIKhZAVQtsldzsUrUlpHBKo1tn7fypVpteFXKh0rgNYv0l+8PKzWf8shD5pY5
# DATA i1cnxC5FurMWBP2g0ZwjnZkHFkhn9TNwyrhlGE4ZNzKLU0b1qNEIN+CUhb1qjlPWq3QbnbrFKWvVe42MU9ZtdmrtWsYpqzTr1Xrj
# DATA 0jll42h6KqUM44u+bwPMl+Uoq7KbrNTk5TEMabuLJDATssac5Wa6teCHXkB/KgE7HXNoLslRCUFFeDOnmkqVcaxVzHR37u2VGvsC
# DATA 2Y03Z9uI52kNwkunq5CL35ohPHebdoE5ZJdDdjlkl0N2OWSXQ3Y5ZJdDdjlkl0N2OWSXQ3a9YMguZXFYHK5ueJTuvRdO+6XeIKGJ
# DATA Dcy+D2/hMBal/kcwaW6ra3w+ChflK02zYKhSq2Hr88Nb98Y0wXsKF2U0OKLceBlBv0y50puJXBgfD+tZOlfqrBWvIoGUBaSWPswV
# DATA qsNZ0CBDkHLsJuRD2jigYs5gid6fo2y5Y8fbHjt2x42f1+PGZ8Fr3YBjyOy+0/6u9ZQtEbAy8V56VHkJX+umHF5+ps7wXQZwK3/c
# DATA +oJJW3OV4ayILcuRmh0iVzmdYUEgzygC8kp1hbOrX737Jk/wWVdO69Bx9YFQ6EjpzclBWFN9DkN6op0c4rRztD8bQL5Py84NISea
# DATA 9KCG351NuIKGk6GWvldn4vndOgL3yLaOyfjlbbM6CpoSRtnTwyJpm7U4p/ATebw5RSwTLLUOOG3Qs+O2gBOV7Qgv7pJNNpu0jfDk
# DATA C3LU0wrD2VXOrloj1mZXLqfr4nRdtjWo1uC2Lkfv5W9GySG6f1EcaIf7orEGyQ01sPlXLyd2AXQtXoFQO0D0tZw2PE/06epPR9Bb
# DATA iJQMi3GLeTtP9nfnSEAjXgfKQDsqCNNN6e85HBIlmrpk6MkMY5a3LZfQZ1PPIltyxDjCXs7sxxVy9uKHANDHFmwZY4srDfY7p8ZX
# DATA P5/1q/pCBuFqlpfF2Y4xtuvYUV4TYfaUMKUJ7upMxwYZdUpc1aMmqvp7Dhe2Np7+mljOEZTU+hJaq3K6iBo5V3WLkoRKdfdV2Wuq
# DATA 4qnWGG0t3+yS9C7xgaSAxl/FbL0tQZyPAmUxm6z2bQsfKX16hXgJ0eyNPuAbcD3ZDZgbNGulRE9jUXHh4Q49jnZBfTqjXgha5els
# DATA fz9iDzSAEbwyoTqIZAKMBaBKrCqNUZgDHQFQMdA0LmGgsW9ctTsIqJApP2N/PBUN9GCgEBzuG0YsFKhgnKYyknfjHkunTEV/iJWd
# DATA PbWVNzLxETl6SBNxNJaoE2WSRCyrDE8jIuOFY6pzGOA2ZTs9J8ZubgRz5q4zd1eauwumjbN4ncW72oS9IQqH91l9D5rFPQwy8Yhl
# DATA zJbznTRfNpMCnETDmBEdhVWqe28KU3BhuGFhs/1Z3AXOMBsYKTRqr90ZAIQ8vM2bwHlowoLAobmPxnXDNNW+Jx7qf8qcAIxnk4SG
# DATA jnCqx1y2w4fUwGcwoZQdEO5PIo2vXBwylf4hhdSlodokB66qhYGTpQEhLsOeo4g14bxwigpNEb5jU9s1GTJ6ytuj8I4YUAPK9RUz
# DATA ApF4Sw54f5NicGp+7lgzvLCRU0AhT6NJJ8Z+xxwEVTKcC4ZF+yyhQuUlK3lvgbPF3Sh70xja1YfNxXcxwATESrjr3o2m3M9yMmDa
# DATA hNM5fxsOrpnIeny4AeyTdWm8p+UoTX+vE/kBZm2avaP6fqhMFkRzT4OJ8AjWH6mgB2mB6RipoXZqo0vMpPcRGHrKI5hgaqMljywT
# DATA HpLasLSjbtwJpQQVPhNZuVDTLcxZ9JTGvMHRulS+z0eKjfnF+BKdznu801MdEplNCvAks8L4UBc/Tx8VKScG/ESZryMo8SnxT4uR
# DATA xknKK1WWvEdR9IQpIXDLMs8Decm3qmqhFStzfBn2nwo3BGqLcBBrR3GY8qQ23B8laZwukDnYEDtN5/txQh0T52fWBXGr2ZoUzT5t
# DATA PQZdCCfacnOrxgD3NjuxL4EM/R6qr94HQ801RNUV/Xc9TbkESvT9nLMcbZbKW+iyl0CKfjee8qxsQt0WhCAFCqmYNdxzisDkJcCi
# DATA HwzkneggObVZ4+JpVvcSQNH3qAPSLR69VNfo63KRwls06V4wO/l5n79ZXBx6apraWJz/CgjO8XfHX538+vi7k388/to7+QKIGvr6
# DATA NV3+5uS3i2Scf2bUzb8w1CZ/9/EfmZLj0U+/Ov7d8dcn/6BC+Z/BxaFr35/8LZ6gV/2WfvkzvfCP3snf5Ug7FkzHoXGeAbIwg9mM
# DATA dq0wsuD5BdKjINtQhQvc427rEFDuQ2VR7UesGPwEDmfBCU81K5EhozyIgiG4P1hPwHk3Cnv8Foe/yc0xub1fNf3GKozLQ99I0rJu
# DATA ketOj+dh87di5DA38lRv0j+a9ocXibvhTbY07emjxnd5RgDkHm/FxO0Oe3NqiV047waT3KSNOSbXM+2xxk4RNR3m/mUQToZqaSqb
# DATA fMapuKIX9lCLfjrbtjKXoNKiXgzTOjJd4OBewN+sr3+rjY+sHV0X9mZ9zB3xxg3aWwzaGmyz3Vj9YviCr2acvshheqNRevNB+vLH
# DATA aKl+JtFmQL66tnAZpBqTHiEkp/MJ0fsvsk0MbE/0k6GGwVhlIjNdGtAw2IVdTihT0A2RIlWM5U4ymwibIhtfdcLlKDu9BHnFwW/G
# DATA rVFT/NwYHBrnuh69zbid0o3d2SDSWyJ5CQteRS8dR504Sgsm/hm7WDlaB7G4XiPqbMNeND3KuQJVOhiny5hoRgF3JFH5BDlAjQPU
# DATA OEDNxQNqTh84NppzbGK/Xo39fRbz+7zWt4PROBiNg9E4GI2D0TgYjYPROBiNg9E4GI2D0TgYjYPROBiNg9E4GI2D0TgYjYPROBiN
# DATA g9E4GI2D0TgYjYPROBiNg9E4GM3NgdFUa1G1e1YYjd8LnikYjVlu3pZEU600vWqt3Gf8TKXm+bXq29Wgks+OTq9ZDhb5JzVKQLXW
# DATA +Jlfqc7zT2pBp9Zcxj/hUsoHU221vEqt8h/9VsWrVMr0p+G1/E/9oOk1Pb9R8fzAp3dVvUqr+mnFrxf9KpUhiDm1ol+nW4r0jW6q
# DATA 0U0+PVD7j5UWPVrxqhRCtfmpDy9yzavRPdV6Ll21qNmqlxcBMRKhIpnwRd9vDv0a5QteVC8DzzOX1k6r2wo7y9Kq0DNUijGZH4pd
# DATA UysHGbum1ipbFbgmX46W1OZuJ6p3emdgx3BFNuwYbhMWO6ZWaYRB9VR2TLvX7dVz7BiKT7PTttgx1XqLAxJ2DHUSrTCy2DFB0K7W
# DATA Lp0dM6BWcCo8Bk6jz7NbDeXF4rio1C069ti5V6F/mz+0ze0Gmw9ZkKcjaWzeDG+2k73Fy2JhXFelJeunZGF5WKr06vInF5qnLBoD
# DATA lOFR1PT+OXKNFPFciilMWEZeIH+Ma1SS3YRxZftzfGuNRwXRoAzz6Y/6V1uYbL3ygLiSVrNBWeazLj/HXpoRKwNyUBsHtXFQGwe1
# DATA cVAbB7VxUBsHtXFQGwe1cVAbB7V5waA22iDU0j63dl9bN5ox/Eb3+nzqQj1WQB+4tGv1VMqsSrV3N9a91x6bxLt30M4/vHU/U/PC
# DATA YRVLzmVEOaw0XTB9zTNrzMkHd27YnRu2Tr6408Pu9PBpp4dXak1eyqni11FzoTSXBW5OFl+r/sQF6KVDaw5vPoyiJ3zCUdrsGbXm
# DATA srHl4tTmomigVLnbskpCGaLVB5Wj+xJk5/R5YwVuG1OpdifQnvNojhQNji5Bc+6dEQ41T6WHTZVSNuzlXiZQfQnic4/Z9aXSSCaI
# DATA 6s2pTtDYUYT6dfcSdOceylFi+ADJlFNJNnCBSylX1p57H2etQyNAh5YnIxxMFjIvsRdqNokuWH1OeWCMdHymyZhTBsgOt+qEmFOz
# DATA lGHoAqa5HsSSqM9E4UUCHhKqc4f1uTcqZeqa3cmRzugM1RAODsEtHEYsIY9bsFBFhsZgUPLejXumORSAexgstkWlojpCVCZen36c
# DATA RFiwGhzJk9y9HIapREcThZRaLddBUXlHY4M3V7SraVKBJfYDFQC1Doqm1Jc+fIMTdSIeOpn0aI+GlFWSATpX9HF/6iZHOPnO2wxo
# DATA PGEpABqp5yV+5kaqhxGOA6pT3DJplTtk3DldNv4ZP3nskJPOfs/sd2exP3cW+7ZIyWvUAeLFfLMQvZ4j+WbM8ucKjgLR85HHe3nX
# DATA QCSvWD7oxstpXAYfMhM5umg4pC0HdVYypLVJQU+bHuJYlakOMvFj4RQlPFWZK0jsapBSVLsbQWx8fSIPgwaALXQa2njPG8yG8SiZ
# DATA 0RTR2EQjquQJRGzG0WAAaXeMoX2luE7216jk/aQtcvtkmGDTNbSU+mSSKswB82z02+1ovAUDje/ixOhYvA+7iIKg2FHlpVpjmV1s
# DATA 8vH5kYi3IRyl0FIPU5ZQlxaiNZ6HkLCerHs/u6G93LvfkhaUknmZ8lJ0yXsvSafa/hNxIWb/6FjfQQZJ+wJ7Cco31F/DNoCwPXUj
# DATA VNVZNmQ+Js+7SIzVMzhbzdlq9sjgnK0vrrN1NXPyOiUc3+PFSl2flQAbH722oJSQ1mM4wgG026T9ZM6bArsRGDDJTjTtOCx5DzIx
# DATA QJzCEZU2g/bhMmSnQWjpB7JPk30HvbjjpTTd7xjPSpu3kmWagaK5uKEGJKdYHB9Z45e1PsRkFE4mmifEh0vwHnh9lhiJ6ozjIu1S
# DATA rXOjkvIn5SdTniz9YwZENFc4x4EdiTgceVq5n5LBwErBUgKkWTznaiKfX5UtAerl1h2mo7SfejXhDjNz32H1GSPmYKCXRmP4QxNl
# DATA zc3fTnYDt6rkcPU9+2z2MDKLP62+s812GmtkT8RK0XfellRl+SDjsfYWygq07efD0LDGVbjWZrQ8n+Gka5zwvOAv7niVg1YOzIGk
# DATA eGewaf2ylM5VaDLjnLhnEjAfY8nLMRts9yHiGE8gZIp6n5mtsNeKSpOzIBKjRczMtAYpDWPDpBuxH38KexaGn7bgBKVkOxPhgDRS
# DATA nRELDWkje+r9ggbcku1f3dCX6pltcmxp5JNiskZLmAHwiuVubkT0jOV0nbdltyqerPJtWUKPVpeQrsZSSI/G7IPNlxA1Y+5IxOMO
# DATA 7Au0Mvtk/4gbNPSkriur32IHmjUQPC+rICK1mkB9FFMOlC52MCor5fxlY6fg5hfMg00L5kE4GbCobDgY6oJ5lPQYxjqiUY01Uw8x
# DATA yaMRdD8/Nyt59w6SGDNjynvj1i/Yrm8ulTH1L5icddUsEdPDc5eHHfErK4+s792yPP56dXnoXlzK46/JYFnoyGadzmzAarJYBFQn
# DATA CVXj0JNVxdKjXopXEnAem4aMkvc2ta6jAhUhmSFJPBCV4yH3YslwKPLPZFwMhSVGP8XIQbNefP6CylJ084vp4abF9HDWbs/3Z6+z
# DATA iLXqzaLRJ8lR1oNpMa6S90FM093ujDr6fVmKMvLJelUos/DA1Ka86oQzoeOduyzsaN/8TuzNTTux1+NJl3cMjOAAosYxshpPXxSv
# DATA +7Nh3C1ioZAlxlV58KiTsmEPaaEpLPMPQs2lztb5bd4eStj0dhQSGU9q2wS0kOEeOnc5LSboTKWVt/9kG6Nt/5krkvd330/0hkOt
# DATA wS0mv1jcvPTPUMuQZizIDl3KauH0cphoz7THK2Ohpf0kyqHQ/o/jfzn58vh3J78BqwwYM/r8q+Ovj//1+Dv6+3eMR/ujx7Czb47/
# DATA dPKbRTDaf2WM2lfHf6Jnf+/RXxzg8TcFCvH4D/SN0Wf0v++PvzYvsUlqdNOfj7/GJ8VR+1dQ0fB+ee/3x/928o+OivYMQLnNNgfe
# DATA 8ppMDzV21ZC5IV4s5NUCz4x4m1UEE0+zAAANhTuBZWSoAxA4AzrQMegGiuhK9Xgy5T1jeK4nS1jGKQBPx1pyGpTl0RTEznf4NNvX
# DATA x13EVdPT5gvk8hBqNFqEg2Q/Q3zxDkN++TyH+3YvzrrpN+Ophe+4OIYaTGl1bgM1NJERnLPB4dNOL60L56e9Jxhwr03GBXZ00by/
# DATA T+OOmV4WtJGVJjgMhYyEIYtkortTe1oxv1Gk8adQSYmyzol1vgpkU8ly5CRizyITZvUxgSEVkeA1MFhNF9hq6+vlaiNmrpVdF2Bt
# DATA ffQdYM2N/xc8/msI2xmG/Rdiee9qhvwLH/E3GvC3GO8vf7iXiphPuhnlb1bzuQxuWz7hPEhyhhjomEl1+wghFeQM42Qmr5K4TgXo
# DATA lA5DLHyZpTdP+qV2lMKlFU2wNMmJpoE6O7agoteNe4btRsk+8hTJZENm20SZa7ytBkdWyKBgv0TUeYKxSaHJuI4J94pPDfNOIKHN
# DATA xSnvoUqnQuPipdkonYqpgHzJLIc7imIGetZ0RiEMw9Gsh88T20hQnlf4CdimmRwVk5FDtjlkm0O2XSKybYPRZaOJziYm8RXa9Wcx
# DATA 689r1TtwmwO3OXCbA7c5cJsDtzlwmwO3OXCbA7c5cJsDtzlwmwO3OXCbA7c5cJsDtzlwmwO3OXCbA7c5cJsDtzlwmwO3OXCbA7fd
# DATA GHCbH1Q71fJZwW1Brx71niFwW37NeVt6G9mqXrXW/LQeFKt1r1kt+tXKgP6pVLxm4Pll+qXq+RX6VC9WqoN6ywvqXqvsVRqfVmt0
# DATA 1asGXq3ytu+3Pi02i9WGV/GLwVyWRq1epdueg575jVq9WlsGPWstllyl7NXKQT9oVA6q9bfpa/4FJqw8ha1CKajUA6/hF/3msFhr
# DATA eLWm1ygX/QZ9qXm1uldv0peNI+ZXF2IW+IDENT4tVqlQi8iL+nsUAGI7qNKFHC2Od3LmXxb1GvUVmDtVgTvxhE/YPZVKX8nQb36D
# DATA QXKsalDPtwATLAUAw8aTp8vIWk8ebjbz1b7X4++6/2U5VBZ/rTap3lAYW2LjuBlpbJy0SAsbFwXNWhDksXF0U61Sz2Hj5kBygo1r
# DATA dVsZNq7WqQdBI8PGdTuddi/DxrW61VY5unRsHNrf6di4qjYKxCTQz6zgxyGZc/7F4Idejf5U6U89+KEdxBwv7p0hTSWmBWwFRny9
# DATA 91mxg77aMbenSUG5fGfemSfunkLz4LDAq2QrVsRUNACvGn+26VJBqWblhVed5IPx9H6KnEFi5kvYVa1dfNrLmWfaqUyq0B8/0CY/
# DATA +4riKVlYnRzITvuwqV+uLODnyqv5cib3C3YOrDFFTkkgWwmOI+c4co4j5zhyjiPnOHKOI+c4co4j5zhyjiPnOHIvGEdOWRz5DiAe
# DATA Ufh7sPc+vCVtjhL+snyHIgxnA5uYH956HE6gQsuPeHIzmtfLfIGqxZvYTLfj775MudEZlj6k/0b3rFPib/w0fwyPH34vnPZLPEPf
# DATA 4XB+5JcChJAd71tyaDxTvoUUl+n2NWouO7biDlG7Q9SbHKK2jza5s9TuLPUaveTrPWMtR4ML+qzvkpPWD825QKkjhbyymjnUKwdW
# DATA lSALnyWGHX2odJjlJG/EKvvZ4clxeITJtByehNbKyDo5ubEG8puietwWRlQXBCq8OjQdOjoCp3u8ie5xJ0xnoZJNw6fVd6JLpazF
# DATA rR/Ix9X3UgfbTRLO6J/Ix2dBATnLiy1FEO+vFkHUuSoiiGSUTY660CEKRwdhmikg4uQkNS8oiHcSdpvMxmOce8ZGAxxG8yYiC5kC
# DATA zyGH2dkLRk0tKnnUqmMcHZ7T0eHxsDs5KnhRmB5xQzm/7uFcGq5MotKqfxenGGpqstKphu0wmcGMzMqmM0v7VHMjFsnFGXQ5Qh2K
# DATA XDWbOZkRAasSdolgGFBQfXDv0EVkytRKz4GPh89QP+AvbWvmybnUqbMEPAMF88HGBfOQqnoRbpUjaIBbyqF8sLlAJTKOuPVws9EN
# DATA hEEyKDjqj9BwtG4ozhFCsQqK4dGYbUNkuKWmIYIDWNuS8S0e9JMZS4+eX981l5QrK6Uzd27vbtq5vRdj5ww0PGYTSxmZJig058Ou
# DATA wGky1k2nF0+GECedjT1VMMmEJdj4V1EvOaRETZK2dHeTCF9ZN2w26pNRBXUDW8bjPEWSi/mVlYg1SG5ZJI9XF4kZbqVMHk/CeCB6
# DATA KSGZNaZQ6PsUxgnst0RyuEvTHhh5qJqGhjkJVXNQmtWACWulmUxJIhN7ExGWwZGovZ27YPLRv/lt5dGmbeUDmZPSBDUeUxU2BYPa
# DATA DcuZpu6yRQiGNQ/jPB2Fqsc45fEe03zwaLExVyGzUtEMVyLhUxa1RunCc3ruopiL8Yurdfw8yInox513y3m3NvFu2VXMebecd2tj
# DATA L9ZKJ9jleLdYeMsA8EJvP0lEFE/7tm6sfu063xeONHi2B2zBqSV0U2wYUfuQ9bWct0ktzzCaaYT99zxRVQulO53hrnJ76YYpk1KU
# DATA ooRqnjddWXbFuH4qvLt2gp4bvdgwZgOpwtuqhyFvedUbeaMxb70u+asdZLyChFqeqHIdG9WyvJ9M3Whiph9ccE35itALu6f7iud7
# DATA neFqP5ZfCtiBQIHF0YTuLgW5+xd8WcrCMo5C2XRDQbyh5QvnelnLTEL5URT4cJFOley+sk2X7JI08VjMszGNh1PZkH5bgjinASRG
# DATA CgYjq73ZapaPJ+J+FWIs+oEFlegB6zWOtJe2IDMGtuHYKxLuh7HsusKWeMFI0eyh5BnIXVZPSx4XWoEHPwvIwuKVWZDQq0y1dYzX
# DATA wZoaxyPBWCFMsoiNBCEWFFlBDYfGIOnYPpLmKcJ8IRQo7VXEdLYPfi3vFMjWMNW0daQlKFmvMpOdnLGFeuSZ7QJ6T9yYbRiNl0VW
# DATA P/eGZzbUONPTmZ6bmJ7O1nx+bc2V1uENVKvmEx3mdMGiGTawzNC3YHZyrEAhn0SyTJhqKzR7iGWXuPO9eerWN1/ylf+Wczp3X6Ue
# DATA dL5h6WOBCNcc4WrKCT/rzKJcCAf8bV6Ee/64njTTToLJgrzraNQR89voX939ycJpP97BR4W4IG5uPcVfOC0bCItnx1a0PTYHBz8M
# DATA j3j6Aj1nY5jd5yU7mRyNzKIg/In7FNL4SJYXZe4EGuE4POC5S8l7yMtZU21BqXuUfYZaCZexOOPY4Jlf6wqxHk5WmqZ1bFQJ5ivT
# DATA G0/HA4Saxk+xdV2WIaV6Xznc48qNpwxTRhXqIBrsz6i7sGFl/3zy5cmvGUsGgtg3/PlPQJcxNuz3IIrhl5MvFyll/6v58VfH3x5/
# DATA AxTZv/GF3598efwnXCp4x384/opRZL/Gd9zArzv5e/oDENnv6HUAmX1DP3/FKLNvKYDv8NvJFxTMt4CVnXzhURhf0YW/x0Wg0Ry7
# DATA 7JmwDpE2nnrBH8Jy5br2vgIiaTh5glW+cBQV4PagWemE547jUKY/GGRohoqj0ryGBL0MbzbiwFibfBYPmI1KLTrk3Zw0sQynAkmN
# DATA sFWfOrO11DKBSUcyUDpomW0rWh3GVaPL5krl8shl3VjOYabmzh+rK1xRF+hlGPfMnVTppCZOLhhexvP8OOUNCGgOvDNMR9URzDYr
# DATA tQunmOnOphfzc+FAnEpppx91Z7JNZCDseEh+MMiZezGP1V49PygO4xFs7XBAlRv7SO5oTy+jM8QKm0QUsIAU4hG6YDEDlWUkbXJg
# DATA 8M2bVs3VJk6+qV0Xvmxt5B29zFkAF2YBaG7Z9gP/C+EguspB/6LH/I2G/C1H/Esf8KU+5hJv08tuRPO5DG5ZLsVeJHP0VDxSTOH2
# DATA kl5+3x5nw7RPsdzndRM0uhj7NI1lxIijYTjmhMtr0UfJuQGqnaAuYalFI5NkvyaPuFLvPSPOlm6ILeOcU5XCo+yY4XUy4AMIIu6y
# DATA Q20YUBGkiKXXxYEfvPzJKDmU0xFdtbkU2KhxxEXdT2YTsL+YQRW34wGyCtYdg1ZoPGLcFIwF0UBgPJc5Q6BATqNkOXzKccwcx8xx
# DATA zC6RY7bhSLPRlGcD+/jqTPyzWPjnNPAdyMyBzBzIzIHMHMjMgcwcyMyBzBzIzIHMHMjMgcwcyMyBzBzIzIHMHMjMgcwcyMyBzBzI
# DATA zIHMHMjMgcwcyMyBzBzIzIHMbgzIrNKsBY3KWUFmvV7YKz9DILPcivO2HLM65Um51q/XmwfVVu3t+jyCrBLVO73FnCz7lJW1ftBs
# DATA 8OcqIGPqc40ylj83m55POVytlYd+s1ykf9VnX3+eg3pRznd7lWVQr0pzIQqVgKJQrnzqN8qe7wPB5lX88tSH27h5Gj6sEYSNztI3
# DATA BfUFHJrfCMAl86qVYqvm+fUaIGh+QBnnV5n8Vmud8rpOtd5eTiuzIGpFTAdCCPRLjfZaS0BmFJcMZEaRMiAzwbFlLaBW7TUqG+dv
# DATA fcmrKuVG9qqq71/iq6pCZJNXVeqNS3xVULFT1Sxf4qvqjKLTqapecAZuBZXjLk1D5aR3tKBytUq92uzmoXLzCLmlULnIjxrdIIPK
# DATA Bd161KwaqFyn3ok6FlSuSu9t1i8dKie7C4uyzKCHuSrPIDy9OmVsl6aYf/Yz81C4tyLqzOOwsEh/qy2jv8H/2Tg4LNTF/6lCHoab
# DATA Qd5KjXVuTT09ywKdXyCxzXtdPgueTVUyuXBY3GKF6+uv2k3qwLp5p9d2dpjH7losVa0Gw1lZtcaeW4hzflp0idahY8w5xpxjzDnG
# DATA nGPMOcacY8w5xpxjzDnGnGPMOcbcC8aYQ12IpzTDn4TQYqcKdsdg5/bufmbmJON0j+uJ9FJ8fhlXP7JavjT8vbum2ce9nb/gR1XD
# DATA 3f1Mcem0chHEUOXMFyOOxtxVi3F553N5dXcma897dkA/EtwdLmUIPObSyZKOfW/R3/2RH7zsB4iODu2uBNCe0XwRhWpixnKzrEA7
# DATA iqJuCt6dfgaQPJEhSI32Ui86lA5kLKfyROyLLvEJxlxykNE4xbinzfoJXixZJYtPOzyh2y3J4sPOTlg4KMRUCOHLytA+2P3RTkxN
# DATA o/xavfyKv1soY9MXt3qsP+0N9+7uDO/u+bVa+bUPb71PVZKPWHKoyCBl+HA+9QYJzVmHt+vl3R9Wars0A+uyntVOpfDhrTLu5sf0
# DATA M8Mf0o2LN93Jao5kOWrATsqxVlUHzqM9jt8OUs+owX//4p+QsekdXHl5b1lh7sSv5gvxNT94paxzk0O98/lu6ZMkHtGzDC6USKuP
# DATA Ly95ZS8exWlfiaL6gS5MnJYVh4sAEH86gsqE4ADwPEMPd+YqTFHXil27WlDj4XpksmWXInmHC5xKoqhnFfT8a+tMRm55aDxZOJ9h
# DATA HCRjSB061soZWtxCh6zZirrSmXkXBa7PQ5emT9HPWHGUsB/pMPVDNOAiLINp1AfRnFKEU4pYrxRhHVN0ehFOL2JrvYiVOqWXoiPx
# DATA YDbNGgDv2tKanjKyG1GJmyhjdBU69mKsiIz7RKyYOeV6XMp06/X9pvMyF4zQe7n1ilowV8L1K/To1YDLivRTnCxnHpIR9t5RI+9p
# DATA SvomGBOl7EqmpF8rL5PSr9pS+o1K2dbS94PVUvqWQYPoc8RpYkKzKq5WeTn93M1WvtlBLKjlc8zuVsva/litq1/jeNaC0++sc5j1
# DATA JWEuaO/rA4yUbj6IeFcZxcIMQsuhW+UXlTMZEwqTBk5Tvty042M+E3Ll9F42nvFQKBOQu9bluQK5mNc+xLjJLd5+a3b1cl4qBx89
# DATA Gmgn1E3k3pz/KcN7ZuWyko4gPZnCBDy7SIR34d8TqRtlrGhL3lbOMBozXZrQWXZ/rpNnMwjCH7lblAAvVWHWnoHkDOtpMNyAxRw0
# DATA g2CVBk1edMamgi3yv5ZzwiQDc/MHjIR6hYJ9W3oIsiFgp/INnn1xi7yF4eYlbl5yyrwkZ3+6qYmbmpw+47hWiTuM8ajgOhLInEGm
# DATA cvemmYgI8IA1n0xbo9ILUxa5guAUa44ZEaqCKKcNQ3FcGiE0LdYwP7mYQy9gm42N/RYerW2ACV/zAxGei4QwC1cp2jclhip0aqY0
# DATA zOii7Ek/nSGa+/zbLD2iMXfETC9KoHQWBQUhkumRHmgZSM/dRfpEBzruJ9NkfxKOeageRzCklbxvPGHpMUliftibhoxVfi+ZiLKu
# DATA Guvm4aaCSLYsP0mtmCMWDo07MvRthwqDjG2CqmMT3z1Wpw6BIoc+3D3hpwlWoh/aeFF4yEEYYKk1+PbWxT7uslW3NvLzxqOkwCAF
# DATA BCKcGoIwVPynBvTcYUE4hb/QmsSZsp6wbPPae6pY2uiyhU9g9dqh1N81abqHHfajBOTW+WSJmZDnxi6oKpqKTGbhA7j31ZuRr2S2
# DATA 9UHwVcgGyQL+AcBeRB5ryR2WbYNRU0AlGklSwLyD9zaZpSo/VMAx5cO9gyTusiQ1q7QBoCBZSgNUwsTYIaTWxnzSjXenLJ/Sc6z/
# DATA RmgiygEukzIdZyyo54Srk57MwqBDNxwmXWncKDy+bMrK04fnkl4PPnVddlrDWsqw4I1nbbJQrOdYf44bYdiFBeRNuA5LZaWxi+HF
# DATA /EoPJHYadMjSTqlNrkviI6DBFdxrikHESiIIZfJC6hliaHtRd0dpHdPzvdlgcKR4Kyqm7MZJuaJKuoc5UiErC0qfcNhPlDoidZDY
# DATA CUpFPOmjHUqBoY+fR9SKYfr82dOOFuZs6Y3VoJ3p/Fybztuywq5ZHdre878eFvYYI4GGXbJRJfV9PS3s5qhJPxOSqqcRJLJ9/5rl
# DATA dZFQsbxC9kUzxeYVx5cixZT7jdW8Uai8C42MIKkRqZg1ycB2h0Zj3YndfZ+1S4QrRlMV1ieWSRO9j37HPW/GmeWM3gOS2SPY5UIj
# DATA o3qT3SszE9i0sjs9gYUXQ4rsSN10Oxmsap5iL8PORfXlqUW4zMG4FhMCV6whOS/oj8MCYxni8QQ1Oo1MMxMF59BMV2WbDRn2Q9xF
# DATA dm7O20o2N0SLbS10trR5Cik5NWNRcm3gLqyzLdh6z5uVl2HNDqO2Er+2qWb/y/HXx/9SPPnb4++ZMvbN8XfHv2e6GH06+c8nXxx/
# DATA ZRPGTr7ElUXA2f+Jy8e/o4e/ZkTZ1x59+YoufkOXvwOZ7Ph3Ht/zB2ac/YPcd/JbBTL7CiQ1esGX9O9vFciM4/MV4nTyd2CgMe/s
# DATA 98ff0w90/x8d2+xZsWWlkaPhafF1XrIy5E2sA9EcTtTFefKWUHBTtHrEkVr5T6GyyAx58R4lB+zlCSeZV8kiIaJ5rEWZvT0fDYcz
# DATA s23arKO4aprZkoK5PKKZ+FTShZer6/O3yw4Cc/fDKKURqCMDNhfSBaPNxL0kev5wrcjCH1MLHNhso8K7cK7ZPc/SO89mBqYG8KIx
# DATA hHRmA6ZwtI/wN05TKPccqCcSQbFz7j/4Kd0vmuYFzanQ+10MxITtnwPAiz26OFjgmW1YM1fbOIvN7rroZhsmxXHOnDVwVmtAY83O
# DATA ZgS8EE6tKzQALmP832j43270v8LBX+rnQk5YqLNraUGXQTZbSCTTzSir0sVogXEmy8oeVU/U1FcE9FTw3n78+MGjgjpYqlaGuWR4
# DATA z+iE7Ade2eFkYISGUyKjKU1UWWrPg85TPeZuijczVcGjvIYyWN4AQMriDjBnmRGQB5yNJ1EXvpG8UWAbAwVupugsPBgYo44yD9gq
# DATA AIdKzENBTnH8U3pNRjdjp0p6lPJRSnVP2/HNHN/M8c0ulW+22Viz0cRnKwP5ai3+sxj8F2bvO+yZw5457JnDnjnsmcOeOeyZw545
# DATA 7JnDnjnsmcOeOeyZw5457JnDnjnsmcOeOeyZw5457JnDnjnsmcOeOeyZw5457JnDnt0c7Fmr1qrXz4o9q/YavfYzhD1bWH/eCH3G
# DATA masyjylhQtuqVXKHxfx6JZ/rVWE5SbY3cxnXbUZB1JvDN1WbQSCornl8U02y2IqHvFviIeyrLB7V+UNrlSwatXls3TJeWN3ihfmt
# DATA pmFQ5Qhpf1XrNv1GdbHmNGtUdZp9qXNW8sJ6u9UJl/LT1iWvIqS0S0pexaJ5bZw8eujCklcVxtclJa+qnt4qefTQuZJXrVRuRCOp
# DATA VpuX10iqdf8cjaTaLJ+7kdjJu/BGkkve1o0EyTtvI7GTd+GNJJe8rRsJknfeRhL4zRvRSIJq7fIaCcXiHI0kaNTP3Ujs5F14I8kl
# DATA b+tGguSdt5HYybvwRpJL3taNBMk7WyOxga3lplcLgoNavV9t1Q6Ktfqw6LfqXq1+UD0NoLq6EZyFhsmWrqFhstFs0TCr7XqlGZyF
# DATA hlmOwp5v0TCr9ahZMzTMdqfT7XYsGqYfyM+XS8NUm3lldmc5e9Sym+Fj8oSdTHTbqdbiNfYl2yZyoWL+unjP/FaFxSWzJi+ZlZrY
# DATA KiOLZrlQ1YL52pDrvHqWf0zPApdvNszuptnk/iQc5tboTkuuembJ8vziDXqlfiHPF+/OvIirdkjKi3wpInEFLASCpYZF1Keqdvnl
# DATA glarBQ/MdvBO9hgtSRW7DRd8z4vbhVZyPx2t09E6Ha3T0TodrdPROh2t09E6Ha3T0TodrdPROh2t8wJonYtozv24rQCKWJ2D6ang
# DATA mJpBRVdu++VaM2jU7+TmLOoxPjyMxzTikAzz2RhXXvbxZKV2R7Ex31DH2KEfMJr2B0eGc8WIRIoJ1as3sb9/p8JYxLfi1wWp+C7O
# DATA mcsp5fFglnoQbPbUi/hZFaVVz9/zKsEPzdsyoR2Zl1IeHESM6tyhOPwIa/y7y0KyWYbWOVMnCOMEYXKCMIuHjp06jFOHObs6zEol
# DATA 5ctUjdGdNeQgpL2guFjJARtteOeNJSFzc3TMrgJoKEMlgz5kIGMVDr56CkhQP5nr5tMcsg1uhKUgQd/iCPJNZX2nwQmupgma4Rws
# DATA QfUZYbNgyRiDok6Ct/M38eunARGt4ExS7GsmNcHpaalskQyxNtADwCsqJsHOe6fHVz9nImsuWDHdLNM3jKm2g7idQigRkiOZ3UJd
# DATA 1ziOTqsuWSAZeDK7ZKLeOC3m9TWxXgn5M12AnjLxeKgK+ZmH/i0j/RkLMTK9H3omqmPC8uDm0TXyOrANuEjDIc8BeHmGBWHUXLND
# DATA kypWi2aoCfZG0vSm4B32qfKRcTjZj6zQVO72etTXtmcT+DbwHE2uJhEUmuKpFvhR/mqZeaQsy81KTFSljsRAZh1Mu56VvPvJkN1i
# DATA 1PUVlFjPqGv0nzLRJTWZ68oT4UTpImW2TAaZHVK8ZhP2rSrxoQ2ogc+bUoxjnriJwIqJgLP5Xwibf1vSyU1RirR3SqxHnrwV84gp
# DATA aom8Hg2RuBGr9lDbGkZr2SfXJy/5bKmrnaYuPbfH4zLAJ4sCmhcNP1mmQ7oUgJIrO70lRiryMsDfm7DntYmw9A5W9Vx7x+tiWhtD
# DATA Y0u5b0X+Y1xlzIKDAImIxmc4lTJX5uYmOMxH2bRb4xXffvzeuwXv/qNHBTUOS3vhYUFpuQNiKfMiEVocQyU01EqqrNRIpWBkP+M0
# DATA mzdosB038HiKYXsNUfGRdAay4W09LPKeFQlViXWK7kEJdKTkUTl2nCBKWDcCzS8adaAIOooofkqPtUC1l6prXy+ziTxrXpV1LZoz
# DATA 34GcEnUtOCvWtI62gimywa0OGEbizxAYKcx+0b5nA3pypCQxVSxL3gPNqUHMeXVMd2Sh1wvjwWyyjmb5UILBwtUqnuULZIHb/bWz
# DATA wZ0NvtQGV5XEeeKdJz5n3a003m+OfjvXaYzUGc459MRTaDzw4quJU2zcS3iQzIuPaxf6PP1sNgZOsOT9DHvEjwyihe7ozjoQkRli
# DATA LDbSxsbfzkRjtnc2FnLPdAukeeLr3Ve14fcIx7y5YUO/IlUAbJlxqL7g1dvGSpxK7z2d4KMIc+NVHXHWk70xSWgMpobdX3rDT2VM
# DATA 74HavOKWD2CyIZWixc1i07j1Nt55W79fBqP5aChDVRlwxuLhN3Xv/lhtTuQaXPAwrPSo70+ozBj7SVVt2uU71RhR8GQwLmipbXDu
# DATA gClO+xJuV0VrRTzeC0dUp7q2LWgicy+TwJ/7XaJgm27G/qISnUQQ7+bFA215nR6Rn8WT6QyK6iwlbsVBFTCbeVxbWVKe+5RJMjCR
# DATA +cmYFVXMDVTJoymrpI958KQMGgx0VU+t+NxWBXVbVboVXPr12O9H2s7L8l5MvrA7pEFfz3Iyto9WElek9rSfzAZdbpdizo5g+WHj
# DATA OaZWoq4uBVzy2L4kC3iQHA05CLLPwbMOIQ5vydCDRf9J0uaBU0nMz0bMQlQhrQOCj5JDpVeuTedw2tfR/2DCcvZU7z0WNxFnN6+3
# DATA aL8xO53JGqdgQu1tRi9FnR3fgx+YkZrZuEBCAbKob+eJEUj1IzjYaTiPRvrermI9ZmuD6xLznriiVXpCEc+HX92495VnHRHT6xkZ
# DATA V6EfDcaqP5MFT6svYhl8GiiTHFRhHIVPUMLSY6LuYc2yGw3xAnuGpcAKFIrMBxkLj1ZgT82UHWODz836J+pnPNyQIf582faff/7R
# DATA 5x+Obr30g+f9P8r6aPAxOox4NANUdXx04e/A2mW9VvuBWjee+9cvB0HlB+Xsvx+Ufb9Rrv/AK19FBszQ5uj1P3gx//vLv/zLhzMh
# DATA RHSoA4m7PM6gUtxKeS9ykbEfWQXx7r/7DvUavMxJ7TsZdHkJnx4oUVgviVQK2bb7fNhGf/+E7EP9OUlf4tELnf4gbnvq8gP6qm+Z
# DATA mAfTWVv5Z/QVHMnCcKC/z8h0eemlDx7ee/DgjYfYQH3r1q2X+IzNS2qDZU/2VbOzaYcmk93olV56a5d3M+JkyC0w+G5Tr3gbVN/b
# DATA nUFMM5hbd16Srda9tIR8gJvv0dGos4OHCt4tmq83b1k7UG+xU6iI0ItZbt3a3dX+pVL0NJ7u+Lt3Xprf95mPGp8j+1g9RG+g3vFw
# DATA xG/OAoo6yK2C93MVmeXv/qjwkud5n03lFMkrPm93KAzDp6/Petj76NerzVrhCVmZj+L9UTh45dajd976m3feffdWIZ124+SVn9+i
# DATA 6zQ83CrcGsdj/KO+f/T5rsoetTE1mkxo6PnlL/VG1ZQDtC/wYrlsfF2dJbKHeC93Wks/38VYME3UsQqV/zoa/OBrXFBH/BIcjMLr
# DATA /0IOD5Xi9FHYi94hu2gfhxRwewn5dR8r2bu4c+6a96pXXnb5Lp+2WZoGfUXF9RCGzI6K7/wb6f7s1NZ8UN7nL6ESv/QSTaHhpvyY
# DATA 6UY78Sgd0yj8sRQ6T/53X0ERIwt4BR2XYAPwhxJbEymmUDu3ird28cMgGu3Ig5SQwK/gGp6cRCXsJ+BtxDuTWz+/V/wfw+IvysXW
# DATA x6Xbr/yH4kcv38q/EP9NQkzlfoaEvYHi37n1zugAp32snoSfubXLz6iBeI9bei4xuzoRcgtXlh2q+dOPcVKXYlrzfuRhQ6/6Z30c
# DATA OFwvetohWzeViaSKAezNSRe9AfqjEu9+2FHvRNX5GPurd3Z3c3maUkyn4aiDqsiPFzycHjDZqa7uUrXz/I1yR011FcY0mqjY6et7
# DATA Op4/L38kP+gbsedbbuJDibfe6VKx3FKPR6ODeJKMhmpvuH0fTed68T7d+9nnu3LljdGBHAmykzpfCcJij2rAR5/Va5/TzSYWu7rS
# DATA WFljvXwue6xfdlXjOU8m4TS0HHDhr5isS6cRj+wcyF6xWIx8fwFHbzmSt8jOw9MSDF+YzF94Wi7PXdq7pfasyLXsfcuT9dNROhtj
# DATA uKLZhRVNlSj8x6c9P6aUSU/BOwZ36DUFz9+dT8zy1vrxR1az/ehH9CROrZ4WM53hdvWh56yYcZaXaHiMRl11ANW019lwB4WMW0o0
# DATA 2aDujc/5oeyxDkHZw0+j5CtBfYPm+4YVjWVN+K+wtgTHhjdUHK8fJ50nOF2Df6jy0YOTI54+FWS+3OH6iJMMKDh0ygLTI9O/pILE
# DATA DizqexUtD7YM5rRM71OLRHeEfgaXlJ75wwfNkqGYLqb9EPuvpLma3m+PIjuK+KI4spTpUnocwXYJJ0c/ZmHBZHLEwnbx071b9OJR
# DATA 2JnhQLkZydF501S1q2/OMpBK7WNlxXCvam7Z9W57t+yaZh7RPvME3UmSlkAI29HhFHDlJx9/8PAn77/7n7xfyrf7D9+491h/eeN/
# DATA uP9uwSsnQHqYMDl19HOvy6Flr6Du6VAiT80tCof52ijX1ECJdlj6hApuR1WZl7lpZi+Z2gnnjFY8tT3LSixRge38PHcb/rvV5VqC
# DATA 7lKewqeiuHfx0eR6Kcv1PRz2gnVZwl81GpD60dPCYtDFoqoSHLrur17B0+Ybv82Y0/JymmYXu5NkvHcPFteycFO9REP26d4oofcc
# DATA FjHzjQGSSSUUKrkiSu4W92imIHeXBohYUhXBk9rm1aHoVoPvMFP0gI+f8UUZ2PlgPyrAWTCdTaKPZQvl3uPJTB281h/F+tyrlguy
# DATA bsrXd/MFabUYVajaiIKfaryTv32z4UqHOdcDrmyhm3WTbIl5MfvEpnYvKfaFsujn66NV/dgok0wPp9Ow07fj+tH/z97bL7dxXfmi
# DATA 8zefou34TAMSAH5KlqHAHlpiYo5liZek7GQoBgUSTRIxCCBoQBKHxpQdTyY5N67kZip169ZUzcxJnfsAsmLFimM7ryC9wn2Su772
# DATA 924AVOLM3HvGMxHR3bt374+1115r7bV+K5y12H/zjvny1EGXyDxXwJ5/vO+1z5crV1gyIBka5c7eqCRXIifXLzC2lpLJjQqGl+AA
# DATA zEf00yN0+eh67AGarQc2bMaUKRqe8vzANnaYudOT8DA1rLdvbrx7++6tWzNnDt4ELSn2ppmvK2q6voMADmXRAHAnKgkZk1KEnFtp
# DATA 2LX14TFZ9bfoiUwdF8NYvmZLnoMOUBWhG/qkfC8swih6h0T46BtQDGUxeZH+4Ku5NMJh2BS3UTLKDJarSXsqCV+RgiHS7ENMw5ls
# DATA 0B8EYtUVfUt2/MWbbyakduaUGlRYrW2wriV3cNNuJZS6J0HvpR5aKQ8T2J9aAxBqPEFkh4z7G6iFpbf76MdtKPJQ29AP6P5RZ3ia
# DATA tVOcIyC0ZhPFgSbIb40kbTZxxprNlBvN0/ef1JQ4xCj20+ybMPvNZ/9bBYHw6rJn/0Or4H/Z//4S/33rpcVxPlw86PQWQXRIBmej
# DATA k35vdeHll18m4A7OV4uHL3wwhmcMeOKLxxX9QaaS3ioHrm0lRiWkbXW7wBamWAXxmOLqmrpCnyb1+6SVo21QXXYQH2xoGQFf3J7I
# DATA J4j68mQ86nT1FekQ+irvFlshYTy0QbI1tO2Rvn1ydDLkZHj6Bqw3x3hJrR8Pu9B4ZqKqC3CP9EDgMXSOkrAiP+Zh593TbKSyQ8B4
# DATA r9u8DqVrUH+SgzOaIj0xJLTjicow+2EmR4E4NqyA5jRv6rt3B8fDVjt7F4EP1IfDtugtCoaJdy50KCuBmpQbyxFz2khHVDF5lWB8
# DATA cErVe7z5W4YbUniohGW8ISUUHURTcqhKy6o+VjIGZDYVCwA6/DRYk+FvjDAwZqR0Kapaabr8qNbJm/nZKfrLlCy5krqZPvvXZ0+S
# DATA Z58/e/Tsj8+ePv/o+c+fPYbfT559mTz/R/jx+2d/SJ7/9NmT5x/Cvc+T5x89e/rsSyjy9bM/QHF88NGzL55//PwX8Ije/gNe1hPU
# DATA I1Cy5xbI9ijN4bjH2ikK9SW+yEUGJH222bclPzo6bSh7yVGRTSQD0YPHuT0+HeTqWdbDc85mKz/sdFg+QZcz3GsbK0pZY5tMu0LK
# DATA MaE7icJ7+j6yj4HWcmtGzQXRAlrfcHoUkR88FRM/AqolNsudcDyaf4AaZIO0xyLVE2s6PAEKKIkSis3s9UtlJotysZ6Koxh9fNQd
# DATA IxJN8Bl0U/a/Ykr18XiBEpEp0CqeZ9vmA2VoQF8C4QI0NLcnWuVvHrUtjd4ZT1Hrt2/aav3Nze2NG7t3tr/vNjlQs51+2F9z34vK
# DATA 4PIupYmPvBu8w53FlVcjAs5pUMrB3I17tAbpoSxwPlsWA5U2i6N1ShDZ0AS1WmDwLr1RN8azfeequn++VLm6PLGel9+4Vytflhv7
# DATA 5yuVq6uoB9mfttjC/3z2BSz/38Ei/zEyiM9gxX8JLOCr5NmnxAme/RFYwtfw8GsoiNzgUQXuwZ0P4d6j5NlTLPEx/H6qzdjECtlQ
# DATA 2EU4lJIaBNiotEdkE7cPtXrRZGYNpah0nu1SKt5L0WM0ry8uIu+RcdUV4FJfbA06i/CtdD8+zktXloJh+D+efYasD7jcI2R+wBC5
# DATA e9BTGBNimdD/p/gMGeLPaDC+xPGCy2dfPfsKWOITbesGNZXswI61tJI69uzl5NsNsUFT8TJer8yaH2zNU5ydp/hh/P5jbOajeZtv
# DATA WDzvBc9/+fzHyNb15ImNwLJgk/WFLdjUUNu+NyKMHvobKOfQT34gROCc+Og59FaPU+Xetfq+XZ0arTNW4G1bbWwqX3gif2+p9grr
# DATA x1+Sez9Y3L9cLsFiXDRrr9b8hyrcvVRefCMVY29gHucK0Y2vh6BOx2RMhtE9T2uo2Ndq6YQ9gM0jemVvZV9REoxaeUbX/f7WnaXN
# DATA xEORH1VDOwm9h4v5+a+efVkxHECtdlr5j6DwI6wIigFnePYYeYDwB6hcjfUfnn8CFPY1kidSLlz/0hpVBjKMrWTu6/I+rmTVb3sI
# DATA 8c1OTwh1+iDMWAs0IH+ApQVTnlCnPhdhB1r8/BOQcuwWiyFKDhoQ2dDmdvw0xua4WxfjdBda+npap3dXuoJcl02AMzgxlcYrOs+C
# DATA IrgYiTBlBvAtzWCRloEs8T4df0Ax+ttohBz6SD2Uwnm4Kf2Gu/H848isffX8YxgTImPclj4j2vqE1218/6Ld6brzDMgYBuwJDyRW
# DATA HZDs808SLoE3NSXIdFOzY7MNWmpp1H8/67nzW3yADeziXm36NXAFu0pfpOeWf4ycHXq2vrVZNYtxDoKQHpXS9a2t5tad7d3G6tLy
# DATA 0r3e9sY7t9ffW393o7m1fnvjVvPu9q2GpLEh6fhB635WX0Xch17qrMLUvAmNae7eeXvjNh1WUCdYFN+8vbuxfXv9VvNv39tt7mzc
# DATA 2N7YpSKi/9aoaPMke1haRendrf9eb3f77s5uc2v7zve+31i+13tnffvv3ly/3by18d31G99v3tq8/XZz4/b6m7c2bjYIa5YOani2
# DATA UHP1pbDYDJGtXizIqN8ItK0S0GjzRpOhSBVwdfXKldUrwRT9O/NOw2yYNJ//nCkMKBjqwof8vjsp5gOq9ewQTOa8eXohEuGeJiYU
# DATA FlemSINAUbghQpNRSPgCCOcraPcT5DlfPv+lCIPy5JGytUQEP2mvdcRXMif0dVfUOJ+Eh+W68DQXAZqNvX1HPsej7/ixNx1hH2p4
# DATA umkH2aZ5e/DWPoHZ0XuFLF+5tTblsK1kna0NsmyYg45zPxsOO6DTp6mxhTCKJJk+1MltHz2LO4ccWED4FdpnVvHQ5CBDB2K2gpCQ
# DATA gubghj9q6PQajtxt/s47eIqmBVKuAHdkeCd1NR5pN1nX9MVLYdlg5/qcmCzsS0A5wHOeMMn/6tmvibPiLeS1yIo/Q1MELAUQQLDS
# DATA qir9/BcOq3a2Y5oEbgPdlfHLw3GQHu9kIzxCzyODkTMtCSXKYlIVhvtyQkLjVyTX/B4bh9KDt6l8JR3CP3AtfgAoZuI6ggUP8gVs
# DATA cPgSVIe7FQ7YEzMl8XEXt47its0z8rIVfAFt+QXvG9KIoFu8A/sTIKK4akQZKWc5UNR6aPHqIOquLgh8LFDiNVE3tEWxFOcbe+nN
# DATA 9d31N9d3NnA3SvfLNfWufShTejs7I5tdJQmsj9739OmqzLh6FN1oYa6QTP9AM4esm5jhExZAUEbDm0aW5gkFyRJY5+eJ03AjW0k7
# DATA 1E+tLmvFg7RIi0EiL8H5J57iLFO8o/2uaEa8VUC3pQq+g4E4mb0attmdBMp1choQtM55Xg185mQOpdVhM560ZcXfug3ds5Yv9oUN
# DATA SiBN08k+9qpklZ9/zZZrHUbyDA5YaXgLV0xhl+jwsNsh+B8YffqppoYDsPAONVi1nlu2zi+pjansmTHpNTZjTmIfw8NNNMWV/GEj
# DATA n660XOuyio36n2qPu2nJOQS3mx0urPZRmgBVldUduE+dSTe31rkCVES/2+0ftLqbW/evqpteq6FzmobhdTViIt3r26pJ4cALhSNU
# DATA uQT0ipERkxKUyzQcirxswzIpMFikNu6B0F26pCriswH08cItTdYPGYypuM27pCYyJBQbg8wqjm9WxCQ/YsMY6AlfkNH8aXR7oAe8
# DATA C1xXctRjYrGfkHpnc4iE7RNPLKuatSE4y16NSGyTkBF48R0aGwhD8SuUX4t2hwLuZu0Dqlk2p5VmvzCjdRsL5biAHrYnqAtaG1ct
# DATA efZr3nkfU9N/Rg9+L339XGb19zQTpL/cQA1D9+v2xu57d7bf9uSl2BCrdB196a9c5+RcWZLiZfSdZcHxkEXopr3jeYK9CMU5bVfB
# DATA l4zMEh6YYERWOXiDBfTCl8g/tr4QeA2dTxzura2CEVE79Gql0sz6Qj4gc//PCenhrJ4+0Qe5tuunY7LRWhRJUh+Szvs0eXvj+413
# DATA 12/d3VB2ErjheeqQJqDzX9tKAdsrMYae8uuiYhB1NoIapnQj2vKv6JDtMxK2vmarxEekqFvKldhm2ZqDitfv0zmUEnJ1Vb1hdue4
# DATA jbn6imnp1AH21FT4+b+L2kfWUh5aa77ortcBePsnWvFWHvXQMvvgVMVUmAPVhal+0Y73tijfrmu7pcmikIvD+DmxuJ8qG1HAx5gf
# DATA Y5++5q5Dp34Z0WrNssWTsmZ+0lq5ctXuTbtzjNGMDeUhUJMiZeNla50L00lYOjyInwPiIjs8Gffex0VGYnS3dXrQbtXViR7lYrDi
# DATA DsqV5CD17encohrHKJeoPqdf8vwke8i/9FkNR6I2sSOwpRrPXVHe+/1R6NUrp2ZdTlbCLG/AcivZbNGpGXuC58G0Rw/wyBpfgEvc
# DATA wQbmJHHnrXUYuZ277+wYrotWxoFzyj1HhAhb0LjmsmkMNXMuAwgRjTkkp9MTIvTHvEaZoGAh6M2aj2Kxu4t2PzAagn2IHfIpX06T
# DATA JL3MLbxMDv9eK9Wc3Cc0giZPjRn3Cu8iPTzsTjk6bvY0kYO4EqS0fjHsPyBRMGi77cVQZrMJOULbUnfhUQnMQ6t6RL6v5SQpebNT
# DATA Rve9/oPigxJ1DEBiPDY7KtEUzpxiUl9bMgxtF2I2fv4T3EE+Bq71pcVuKSljg0ZwMXYOQafAMVJUD4Ss4W7ALJDA1TlHtC//4rdS
# DATA JDRuJRr6p1FhkXnF6h0NIwnYqm+KKwjoFez3xlu8xnHYNXS7EC/hUebfVK7eub4jso1TUEsrmmTJ7MRUa0sd3A5qYqoMYOTyoQ5Z
# DATA u04l5HyAJi1/Rd/tvd/DaH0N+ypvpF5wkfT72w2fxCzyIlO7mgx3BvCWmgHey32jCQ2a2ul4fYXjWI4PD/VMYvTxFdINra4Ud/82
# DATA wZ3gI2kAj0PqTrfaH1KVHL6KuSOGpQ4zzA5xb0RroHgaqmhPTS8hzKX75XK8Squ7HoWUjb4WfZO2AmUowBbs2SEjMmxIZ0cdaNmQ
# DATA XHil6n2O/sSvEttX7homeE6aJH2QZjkzod8posop71ossdc5YpHAGoh53vRHA20ce5JFJOWDOEpLQ0oIf2SPk45w77k89SFrp/sO
# DATA d1UvMB0hcZApaLvP+QN9GcLtNsXxEglUh/KCR7vzLaj/WzZUYcn/CJzrtyAUg6r8/J8MF2NTJTBz0pVBOgN1FEXTgI8TD9QckkVn
# DATA V8UaOLugewQi3J42SjeIzGbprYO838V8atYAyZu63kW8sTDXJgESeb97nzIF5c1h1m2NOvez5qhvx0mhIOCUpSPVMNTKEemrWlqZ
# DATA Is//XARi4wDIQvxjPGGlkSVDBp7ekzL+7Le477DW8ojG+7F1jKg6qxYNMatwO5zdYNq6fgl1g7ZOOv5HyE6LG+yK6e5YLQgF9LLx
# DATA aNhCIAmmBGWRALlWY8kgihCOvzmbQTTB4x6G+HIepW7rLBvmCWZyTVpHI8Qx7/cogSz5iV4XsBYOQme0Ff0hfVITc7Ax/E3tmOq9
# DATA 2lnrtGtvpeYB3+ewkGrhe4XP4fF+SMQGWWcx0XZ1fyEUTnHE9zRqX5WvuevSmgijBlqURbZEmqEZtQcegjL7FAoCDfXCt4E/XXPj
# DATA t6lfRh/FBXeeKvSktJ6cT4wlRJ053NmZduTgtoK8U/2RlceFku0jkmif0upEqVa7uSubH0kbuEx+Io4iX6KZ4bE+5JEDiscF/JZP
# DATA 2lh9/4xsbmy2JF78xDFEuJ4wZrJi56ICWqRWXqBHilQWV1GszZPLTds5FxzNQfa32BZOjUy+lQiqLeMyCdBQp1clZ1c9vILtBfr8
# DATA fQZR6nfbGrWJyGnB31NnOWFHlRQU6sns8I9oUH7+Y9WAaqBbcvS9kifUV8WF2qxfGVEqpAYvIm7upXrM8TzNcE7pFX/NKYWyJsqG
# DATA 5mOuV4RBHdDyCPlHrK7OPxrOtlM8FsrUYPFSJRN5LTCf1l70heyHJSe8bYtNxkjoGNdCSas+R3SiImMtbpO/CcFYOGJesbF0hqNG
# DATA 4ZBpL2WFRK3XlvtlvxOqfFSasR/G1V5VgjQV/hI/8cfrIkpw2Mk5NF93LnXLybpB+ZdgbyAc76ykgjSsQM6uwRqQIyRtPlZzh6Z/
# DATA VIfs06Zz2sGORJirJE0EU1DmnQkNChYrsEn9Gnr8KR198KHRI+WmmoTi0+PQGqUSgrrEqxf3HEoARX3yKa0iFwzgL9QE7NVh3o2S
# DATA jvs4TjymDI2UWtphk6PGlC3TfUsNVg3mYEkV60OvZAy0zTDa41PbJmSPJLFWq2nuYbwqOIt1zt9i8flBgMMWjNwJiJqmHruRw85p
# DATA i3yoiwUsq3lS3NMQVSVykjidfl9g1BHbsNVLxmKcUdstMV3XS0AxdLvNnLvHn243PooXI9+zO1ccMYVk50YuyR+je73kyMhx2/M9
# DATA K3rIWiEaAGCV/O/cD7Ft2nxfWcFv37m50dzZXd/d0PEwmxs7tGKFiRI8EO6w0hjTLzKyFzHXGdPDeZvcVMCpsRIHnE8dhxI9OOfT
# DATA +ozKP7604sQkXOa0kyNYtRsVxqa+PH7AKO9rhcTjGxKrhAPpncdIqxQojI7Gs89BwqFjs3608w0agb9Olvqvvvqq0Yj1KNsB4tsZ
# DATA o0gIcnB2v9Mf58nmO+vf3agk45wTI6A/4IPMShfdG4ntDxbLANEwrRoZ6S750bg/aiU/BJLAjZ0m8gHFhQ8zGNpxRtHnHUItwuxd
# DATA bdFiKSxjPDDh5hKMyCyg4q08cifcd9eo0s/ckrZ10B1M0qTn1wDVRkpvwWRKy4omiMpVAp1N+9B2W70mA0uiXbkp0nyJu1bhUcaY
# DATA /8OTDqWBt1w5BXNEGEK7gSStDAdyYZkom1wlPbDNCqw9mFwTyoNKh7zCMkQqsFjNgw7itNGcPmgN28aegGe/xSZhNqtTsIl0Z1q5
# DATA QPD4Z3LBsA0+f+DTUY4Ue6QOeROS0p6A8vkxe8Z4ViLyEzHm8V8U+BR6J74y2AoJy4GQiyHFAR/mZM/IhPMPEBbrg3uvRKDhbO95
# DATA x7mETYvYrqfPPudTbDRCgURNB0kfR4ZCFBZUvCmCJNa1+xyYTPne9VTJzcLey3O3/zEv9culN+r3avyzfL5c4WA/fnueTiv3T3ZG
# DATA +oiOL+Jd5WOmsH+Ktpqmoy65BX0N3hB/Q3eLCAfFf+8FR8evpjzvgSIf89gj5Tr9RqRvwS4hpzU+wBePmQR4Lki7JfRoAD1+UCJQ
# DATA MMctvQZbEsZB7S3tJ5eStfJefc0T07DiYFRwTfCTqf37jXhFoJr9iEhYplvijXTP0G70GVuTpOPo+zHtBPI62+2RU/xOcwwgqZ/w
# DATA YnK8kD8Tw/5TDkhni6+iLIMFnbvLx34ihWELbHovuGQYeUdl2fGLyv11+41K8AVzmuTTqVXI8lmh3AN2C4WTOXUKNhE8c107e2f+
# DATA V8RZcsoKMEHB7pk7wu8Zfwjtquk0w/s+HfzB0DiFtObqv+ovXH/kzKBcoJN2W4Op8Kvy0TF5Qq3JmP9b8q52O8JhUPf0CFiFwi5Z
# DATA fsgBlca+dAG/FMe7gWO1/4lsiB9xbKbHn4IDnCc6ntDnXJxbAdtLCTqc5Yd3dli8Qqhid/E4D/nsWyQxdloDmYgLagGNvLuNJbXT
# DATA U6Plrxb7ma4U7utWFoxyMJ7/BuPDQ6C9X/9AgYWfBpEcXxNL+pj+/fGzxyLjXHQsBwPyqtjjZCfim95omJaT415w5i0U4USyI/1x
# DATA hYb85FoTtkVxhdQm7wRj8z+gS59ScOWj5794/t+FeavxUSENUavbHzmuBSoQqQFdp39MFPsx1PQkFKO+0DEvAvDSKIgaExf7rS0J
# DATA GLTAZUVQWF1R9meuiszOa0uvXVWjcnjCdEPfYf86Pne7R8hq98hrheBU98NR+WenxwVEEbVmP6Wdj5wR6YbVhyK7vbhYTDHOa9t3
# DATA oRIl3pFOXF3UdWM/CkvAxkiy3K/YnE9c0mbYLP/VitL1RWw1Ll8JnX0Y2DED1qVMmdq2pTIDSN/5vtN9algl0I7ybAOdfLcITbJc
# DATA 1qf/JJ+hKIZO0zUEPXo/O8tLe5ekHvnEvv1KLXs4QlPwfOfLypfPNr97pxdakcba64G72dyH63NsHKHpOB5op1uq7N7nfDRCbqh8
# DATA +oceYWzMr0d83YLGaw9lxfIx1TsNhHP+nNaAD6RmbFSqJg678ZVspFD+VY7tLdrVyPWvNeuCS/OrCqWUMajdUVX+yiynU3E2Wk7x
# DATA wOceG7f7ucCfL3LyQxOqwXYLz3gJqyU6yVNcYHRjaZbsU1/bwcV4xnBnnZk01hzbUytO+e7q44+Wv9mVYFYAyFAY1GJ8wIvGy/E4
# DATA +6bWBfAPccVE7LlaO8sG+EMMVZanoBGocGdPK4rLS7Q4WodfagQ3i1xxCvwDfqmc5L+iYzXc3AmZIsFYKRiz36IzDoWLmhDx5x+r
# DATA rd3GSLCEwYgTTFxqU4u/oUZlzyzwfeq7Aa2ILy0pHgTFuAEotqjypT6WKNrtHXG7iFayo6OMDITQ+JKyHM5iV/P0SFc8rU/F9h68
# DATA +L3qD8l52oe1cPaNbvGoqLsEWo1zq5vHHeT7Tpx1GILEhYIYJKde7GspEr3vMnQp7iECOMPJRbh1nb45tanJXOChZsahtKlNwFVM
# DATA RZjGg00bDVJRCpn3BdQOMpF8yREpSGwm2kki1STkJgbqYcEIh+tOMSyXvqK+VMMM6L+DAigSrzejkj1DRZTKZPwNTcbe0n5tqNGK
# DATA 6E51WeMX1VUZezqsbxEaElyNjocMJK5+/0jg0Nsdug1ziskAEBMcZJSH5CjXarfpDghk2VHn/TR6Ovns3wtXLi72nwH1o2D6U4rV
# DATA gvn5gqNAlYUq4RX0FBcKLREKQMNyBKb1IXlQ/sLWmT62JkbmYU8GECO56JdfoDboD0rpwbjTxUQadIhgnfnsnnRyYSGIE4JHCH2C
# DATA q0MXJ0oOoF088PFw0O/yETfumEpWsOobYj7UrIf0wcDEcgaFeQV60CKE4Oxi8A5U2KPEBzp+DOGKYUOshT20If6xn+eXLsUCHn3p
# DATA yySgwD3UUpfqorxpUMIU7fvpK6+o2GRNovYuE+O69v6hrR3YKOtYym5iWDFp8vuxNksqECjLMFd2PeJkyq+5cbNkGOedwjKHs1ig
# DATA Whd7b8ENqLfk5LDRYai84lyFW2+UMRQP1JS5DPcIp/B/sh1Cz13hmOsjxyFxR1Vy8/bO7vrtGxvN3e9vbeC0IjeDFUKMjHF6+wy2
# DATA f3iStcfdbJhOfKsh/1c66Pe7M0hPuDBLws54Kv7caCRFVWgeVC5ogDXyMB5iG8UvwZW1CHkV8rcU4ZedzVbGCe0If8ZtVws5Jrb2
# DATA ER/gfU44dU9ALH0q4cGO99T0zZdhbWlZXE7S6+HZSGh1dYJH+ZhMO9M+Lj5G1f7r+jTYddEK+UHdynxDMmWEu3g03NVbtkPExn5m
# DATA yZf4hmMtwxtzm8pmC55fxwTPJ3FMGjpm/kJi9GcI11NY9yz2P4ORsyp22G2xLuZ8cSprgBHV79kMnfLEyoPYGnqJgHDiYsv0MXrs
# DATA aCwKzNCKogjP5s3R7m9xbiLAFdcVgX8pWjEdDn6lpB48+WNgvgtSvEf15+4w1hPiN7HNf+IGUrjKMWm5Npapjp9CRtdQDhzh8V6D
# DATA reGVxLaNNvZImWfTX3lfPzQmxIZdwMo8FZG7LR9kgrdDdPXg4NF+cxeL3YVSIhsUFtxiRs9IJ8beWVCXv+QL3tjS0r2nd5rWzzx+
# DATA p6jfa5Oq/r02qa7pi1V4cO211sG+c0f9XmY/Of2xOJthVI+pMJ9hYMSj5GL7wxNi/4/YMeKniIeiXAEMnvonQYTEXsEEoCBsumWH
# DATA TpxrT4l6sozRO9r8X/f9RkmWYM9NsTgJDbqZXnRAJzpB6d/wMlvWyDBlTFmcIQodvOrKzqKifeEO9wqbJasWS8nPirtX7xjPq+hS
# DATA mChfrJlWfLKEKyhdDYlCl0FQR+FJiAXES4pmzBffdttk9Mdrk13+cXXyd+Kgf0/FNlOzUMn1AMB1Mp7Qnh0JZ1VhWX7AtB/1FQ/2
# DATA KriL73L8a/B5E9MawCqbhnuQSO6W7oAdfY07irZnkCNY7CCnDvsB6M6f0vagtg9aV2J/NZjU1aod4BNCCRXOsGk++srYuZXyiEHa
# DATA HfgggDA3OB/3Jc1IzGEQHQkNSeKV5+1EwCQUwamf5T7k2pyeeIWRMn9E5x08ZSvccuNW7PDIERs5KxyoZJXkruwXvRL4SruHDXpE
# DATA DgOASjFie19xjdmFDyMArPMM0NccQENOXSIsfWFbtqccW9tO6nuXuGGG64LMcMl0VrgunSuF4ZeW33oQfaSzrxYfJJj4iRADCFeE
# DATA VDEjAMfFBlL+DN7JCHs6iIukHPPz2T8OqtqDfyt5Ax7zPjxlAsRf7DEWN0zCCUIkiHod0H3aGRUtSTn+aLogQ9NX8YsuiXliLagO
# DATA L8pCHThHAtcCAqrPHTcbJx0+qQ6iNcMgD26UddJPN8xJP1/Oz5pmHe8/1tyLoeYKqcNB1TFu6TRQrkP67DP0Qv9xOwNP6DpuShji
# DATA 8liUjjZXMa9MbI78Q2KfUKmN6U1u4Rx52le219NWDyTwdoJmDytvnDjt80fQdRGTmeNf5UZuu4bHJPc5PQYvhEyuqEauQIDA5O0X
# DATA cWKzBG2+dREM87/gyhWLuwIsE6HbPYs1G5SizoKzVouJsuv5Y/KyZQw19jSewjKnjxqvKq2fYAWhM54lmMSk9yAHt+1y57uZeVuy
# DATA 42y77wi+qpYLeKcjUDI52AsuBCpxvgVvNp3EGhE7Y+Zpc2xE+Nr+N3TAEQHMB75Da2kS43zKAUBhwmdYfdbEQK4msycVyFWSYBdk
# DATA VhcKvXeRxviPAzPWM/Dh+A29INT3XPwUWQx+1B7L3NwaDsCXakyMaRFEUrjkucwsCVaVMnL3vgFPUrL6/EGbQTSdDqGjUYnEbPoA
# DATA VD5CkOn6LJQgC3Tgm2xwEGQ6B+sMEIlAo3IlE5ePBp2OdHfq8lTTarse7xcJVyEhzhc6+r9q2GgxzXDYqBi3W0QP3QxPivsPepiy
# DATA sdca5Cf9UXj4bWM+p/f73fGp2m6MO9XobIAmpvSg02vTcRk3um7nG8SDfp6neuJ2TYS2FwpdZ35rXkWJ8IVscYnraVt32Y92wKVy
# DATA RJN1j0Rtixz/mLhsIxoG76mJfpA6d28eRmNWctni0hpN9E+1lPsNieEK8lXZ2rIUJilfqW2wOeYsoCoISvlSDrNu1sozyVldX5jp
# DATA eOmBy76erC0FlkatW/eAcIedQ+0QCmu4fz/jPJJA2Gy4lyb4bqDTM8+8NjGRa3Spo9fkm+XiVql4M44w07Fl8qITXebavvC1y0lp
# DATA qVJOLiWltaQqih/cLwcDTWcpJTu4cmYMpx+2GXQhFU+XiumMdkxRfjKBp9GC66rkYDuPWseESCp11IYWuHM99YRbhaGMHk2czApe
# DATA r4dAylJZ0FRDDbPncaEQMTUt0emz1HUZ6ipDFdXS/eB2+Q168Ea9ddq+uvZBa3h6dQ1u0j5x7IEymdFRyKMaJN/YiyoW1mrw0J//
# DATA 8YCBiEumcjcbrrlvp/4rpccnh8Nap2/ySC2yV5e+CmlNto2mAKgbb04tTulPm44SSkXDJ9iYj4SBxKXJ0M0OXdgWPJ+Zc+Nxpn3Q
# DATA 6Ed1MOw/PPMuq6zUD20HNcu9LXR1Mx5u7PQ2CajRoInN7VWDDhYUjTqfI0bcAcfybHcwZajuqOsGHXy7iK3T/DuC/jFUCJ4UG0lJ
# DATA zOXKbq7ISEtR+Ij+usdidrFIG2INq0RbGy3pfQr3KZBonFY6bZvYi8ZWqbnHmKEDf7AOypldZBBlmbRydNDzd8DchzRgScnETsu1
# DATA bE8W0EHeKJWdpNNNC4423Gndeu1MHU2Tz7v4Pf19tVUb9A8tcVsNECQRI/ZaHwlQRi4Syj3dAV4bEXRL9DgbQ65uSeSZPYRxyAbZ
# DATA EobvCziG8et/WDX0KqPkZ6yylihXEXiFO6jCuBa5XHgOZVOY7wfo912J63Zd+gDMUp2CgYm9qEulWjAx3HzQ6fXwPDpKUsLazbA6
# DATA jF02+Dl2roJOSpzXXgy/QbVsf57e6ifzxcXac+zHwkPBwnh4fE2BHdtPCqGVS8WxvbZ7iLpbVlugdAPUFcYMDyp2Wt2ZvaPnJvSB
# DATA +25v8ZPQikdfrkcc1ucimMKvliNUdHFKmr5kuH1+lNWclHPEvmzMr52MiZZFs42e4N1IRjzJCui72hoPWn6RC9+K++WKtGRLEdDX
# DATA Grsj1JQdJ3fiwONeR+r0tuy7h0bqM2UjIU2JogwVIe5RRzyBmTelPmGeCxXU3VHZZNKAvVwkrLo0fRIKpXPEV8xFrrEGOAN7Ibr0
# DATA 2kKt79IytuegPzymRCWGvmqshbmgLtNJXdfdiSjq6mE5dHv3l8iFlgeHfFYMWtkJEFCvIm7ySilH5ucMTCnsRiWQQkJhKnXQUTgj
# DATA joCgPCGXykcg97ERwhUQS2GnKoFkEwpr7vdc7wSK2f+CvkiyVFHUK4+QRxfa02CWRUX+Bjhdqgbf51Xdf136EgZJDVsdmJG7/Nl3
# DATA +auEpSyury6ejO2jrbLZY9a2/86OxvW4q+sjeo+HAF6siHMSHS6pp0wpnruBgjC2D4C1l5F/xqIRmPRwVcxBTcwkNfU0JnY4svhn
# DATA PxrByTLvalswMlW7StVEUxKEzhMH7/pi8L6FmPItFTYZt5pGUQvEA55hC74BVILUc+C4EPoCNy7A8oj6WWi8oG635Ln3BF4OM2H1
# DATA 0T0niGF9/guMZFPJ5A3GLD+xUJjMgY8QWxGagudYUr8QJql9lE7JXb5JP01CYUSYBgb1VpFynNSOjwvGOexXB2dJ1hp2OyRjCS/O
# DATA eY/OWm2ruj6hPQ5Ah2+NBMGxA5V3TjN46xSl4/yk1e4/cPFmayHMgus3uvgf6TW6OMNnVLf5P6XL6Bw0pzsgTqNmEjyf0cWYx6gL
# DATA S2pDk4gLqbsaaipA2K2rHoHddeENYm5a9QC6wagV9kISn+R+D3Swrp/hIUYajrVAvei2x9RX3CKe/rD+hBkwoXjjRu1BKrHTipXr
# DATA QMWlaKaM8SgSkPs77SdoBVV/7eRq+yXfuxhV6P69MNKLMPTIQbcrMEQSQ1m+i1MAHtSG6DrFBndxDwmRhOyi9m1T2FQQq/UvCRwh
# DATA 2ztugooBFgOIuZYB7orrhhRFdWLS+drCxCmGT5kCBOFGAD5xO+DLfvUoPIQj3kU9IYhDTy3h4YlYCrvR4MJPxRK9+R+LlvE+VzIr
# DATA rcgobcFWcE0xWdm01U/8HMNo0p5Rl2jlKYymF8ofMiV3iOdRrpz4prC06wT+xXnjYP/7HO7+XsXPfc0ymAekSbcMUq6T9MP3GO61
# DATA s4cVLQlmdDTY0gjVM2FzYtlwXk+uXcIcOPTPFMdwAxtFLt9Pn/9M5YD9lPsKN9z0teSCg4c3EZQclTuj7raykqh0FPUkTJkhGepw
# DATA ELDkKZ+oLPWvLi1NCjvuoXZAm5RJlFC8vSGxQb0rCXtTNAIH/HLEjziaU6Oi0lMVp5qwI15oyrV9A2qynSYUmc52TTkS1xOpcDLN
# DATA lcKWRJtqXzKAdLwvWZlACT8dxN2GkypjJs9TDlyxYw3yorROAuqGKViHFPWYIx+el+r4OfnFpOBEixV4UxpZfkOzZNDOUJrPE+Q1
# DATA Cab3OlNaKaORt4ZobKScqYzmTpVadeHo15INSiCGwgK8lhPoO3mCddsCaT1AwA76iEgU5NE9qsVh1kN5a5Z3u70W4nKoIGj/WTQu
# DATA X9vyZVWF+F8OSoRQ//P752tZ6s/mnxT3+rdCjCX91wb9AWpz0qY7ia/sFRav1l13FiNAo5jSw3sjD0TIEltsmAKyaDCMgdstNmm1
# DATA OzlpvyUL296ybWqGIpj2StpFYrbR7PV5Qfx4wYrpipwhiDw5+whBm/w9N9ALnTxonsQfFeOKlAm2+H8JM4QTxKnnhS6hYjL+5JHv
# DATA QGp7YVCwK/7YJLYvkpd/oa0u1NQmrqWSXMgO0B++z6DVrrFw/uOTmlSBFj6D4BS1CEpJxxyoGyAtSBfTAl9+K+t9QiPHsEpPC5N8
# DATA FUpM1arZ5goQUPHGvj7mlhsil845LrwZNHnP9KGtKv6HcWmV1GAsJgNrCP1M48R9HZMl37aAqDlwpewb+qYnK3eGmKB5HbDZJ4ll
# DATA Apw9xBFTCuNqxCF558vlLP0tgMtQS1E/ttFx4zYlZQgKO2tXjSknTF3XA/nchjZGpfNDWs8/twJnJAGEZw0l26TTYv5C8+2N70eW
# DATA wf+Mf/gJm5oxty1/EtRIux7HMnBOUEGnLYEFsMUgi2sHcqBQJvsnMw+tK7biwQR4bsqCeeu4AtQT7XRnlEF2S+bfe+lmG4Qwt2JH
# DATA /67DkuE69knqHw1bFlLA3v5kSvbrurvHo2bf2eoPOexmAD8MABO5v2/d2SaI6BX4L3X9XKkC2QmhCb0c1tmpdpaKb4niyOq4SFVc
# DATA cANGGElT7YkYBSixxc0/af8UUPYL7YKWv4mgoxT7m3hI7GG81FyQhoXg6cKMUk/pYHFY+zDGoK5i3jCiFqP3IV6elw7nG8ny7IGr
# DATA u8yvHAf5In8M1w9jUgzMNhWOrRRjpwzvFZAb3g7E5dIUB9DyiwJvebw4AmIYti72xjRUw8Bd6UWRKqM4aN8QTuV/lP/vi8KO6kwt
# DATA roAb5txme+wX6GGgjwl/9ezXlUQw1qJmTwfe6RuADhTfZVrortNWEf6eUbn62rOyYH2VqPY58fosF3Dtul51ypvb1puWrgrva35X
# DATA 2CaCAHTZ43SsP7fsQgGpKDGeMflMU+ovsBhnAppeYPnHN3+G+Z5K6cZvZYqs6hgihv0RCELstwiLrK6q2IMLDliGH3zkaklmpGDI
# DATA A3lhUlz3niWMEI9EZRyFFXm1WGApx+w3IZ51ZLFEwTFnRi7v0dl3zQqPaaTI+tBJpoF2BNOngpL70Q/aiE2R2tGcpSeCVDU+gz+i
# DATA FT1iJhtv9P4FOqjO73DiVIfYLUPmuWK8NHR71O6sZlwkIag4Zrii41t584Jjf37pEtyqJJcu6RomYUr1irMcHQQteLsEbR10yc//
# DATA BLYQFjnwVxPpzRVVcyOlqrJ4NtzHlVVSd9TpZ54/4ITjjL6X1xi77CR7WFpdKS/opAgkd8Xw+rw3gMS37uzsfnd7Y6e5tb6z896d
# DATA 7Ztk+ecPedETVuG7OxvbFERh7Zb64c033Ud+LR644JG1z9YXF9VF/Vw1Y/I3hnu3D+pX1lZXFotr/872ndu7zY3bN5s377yzvonh
# DATA ++nJaDTIoW4kNTMj6db67Y1bpph+4le5c/fN5tbdN29t3jCFHQlrPOzmJWdWzczj0tq7Vkct6633Nm9Cy9bfvLUBrdv4zvrdWzg1
# DATA IH6Ms7Aj72zsbm/eMGPdap92yMlEPcAZi87sylo5qO29jTffunPnbSGI5lsb6zep2ihdiKUeFipGLgoxaxHaXaJMcKH0PGiNRtmw
# DATA RwF4P8CBH2Y1gqfOcOWXKWquUbv0SuoKdCpvpLxeoVbgaWTtHY+NSvPwlfGBKS+J/Zr1JGAwqrKjbus4b1CVUxLbUv2XGwSwCjWE
# DATA 7OoyPbKZA74izIAQIJAX8ABTxOdBpjzz+EJpy/LIDYCkxEgK/tXPlYTXL6f3hvd6iPv68oX8/QiwVBs8rqN7j6SJEqOo2WElu5QN
# DATA yY5A7fiDzxhFpHPOdAatMzzRhs7hMUQNf+OpVp5dXasdXF2TUzY1LAoPiiONHA/qSFY4qZt22vfLLnyOPNt7XwQG8dBq3ciGo63s
# DATA FFfODx+MtsYHwLffFqh6aIn1GC/hCV75SLrsDvsuzjt7wTqHDiXzoJLsng34ZzAr9sB+hiY/cYAk8GKVe/ERZRZgk6BBlnuEUDII
# DATA GfsReRr/+NlTMlaz3ZYgnJ7GE54KZR69rAWbxjnT2+RezzSokZ4LoivQ9MtAwzsbt76zs7uxfqv51u7u1g69CVP62tra6gJVtX7j
# DATA HahvffctuJsu3m8NF7udg0WtyS62Dk+z6oPsYNjvj9KF29/dvP295u11eOet9R16hw4kh2RTz+nws3kwBrVfTr+vLK9cB+qG9WWt
# DATA J1Lf8BwHdLd2yY1wRRA1nMRqdgh/hmmaLgAN7SXVnSTSuuG4t0i11fL+4fvJ/nU8M2T4E7wBHLHxyisl2N+TRdQjFnvZaHHc6zzU
# DATA i/QlPgI6StL/liODePmVV+TFl5MPEtiaBkl140cwMvSVvdo+Pn3lldT6EDX+NKlWZzdQbN0L8P/Zw+wwWRR3LhLLyEeylp8kVD6p
# DATA HiMsaHbaB8Xi6Oh6ugBDsW+PIs5Mk9KKl3wgGm2VG5Y852f0UXOmFDk4aOXwr0cOeHvYTw0kDiJkMCKOvBt8Vu6HLtfBV9Xwy3WA
# DATA /lFSD4KsRNYbdHgS55mfkgMIenw8Qj095iON66G6tKw5qIJEk/pP38fqyYVhqf/qlSuVhJriplI/zUYthL6DHqv32NVB9Q/WA2xo
# DATA w1IfTb/A7TKGHibNWL2MbhGIW/wSKJqkgGMhHga7iPacWFpZmbfTYlDA07VHXv/hxowRODyBT5ao8+qQ80GrM2ISIFGspKJgO6dZ
# DATA fzxqrCxJw3A7tGM4nYzahK4BcsY7hHfEtjHYFtqtLqiollGaKtEumLjBiplaVcC2agsi2vtG1j1Cn+IulaMPxbhhwQdjRd1zTywd
# DATA BV4KFQCr4TfpjsbsgV2rc4QKSDYlTyEhikDJfBF9CQ5PoILaAHY3bds3tQQrCZu6lHzbKeN5KH27kSyvLi+9ujL3UrJdlcJ9jClr
# DATA p2rQw3ScL2VVQduM1Rrj+yIm/Kx1JAKhyj1exf/e3IDNJ7mxsb27+Z3NG+u7G3S3dukN+guaQvAsrahPkuS548wffibo8G/C7gSd
# DATA EUuddUiojrEeDpT1A/dB2Ahq4tSU593a1sY7Tex2c9QHpWGbfpewEaBYlMu1duc4y9UQUKtJLMY3YT9HnwYB92nKQ9jVyHkAmbw1
# DATA nGWnhpqgjpGonHzA9b27sb35ne83v3dl6TVg9TBkQOQ33gJ9yHkTtJTO6fjUykCO7+7e2pEoIvx5f7m5IgEyrTbQHBIxMoMa7Fr9
# DATA Ebr8lnB/Ef7A3OUET5CZQSAbDIp/W1fmhliJrI3WBHx5r+6hrI5iDjoIjyGSgBpG6F8PfZH6vVIpXV55tbYE/7ecasnesDMYgdIK
# DATA 4nc8LNWWK7pZVb/JmFG8lYNs+aDAzwYboYb1wbA1aHKLSvAGn2GA/KSYRkMrnFgnCHPjYZHxw+wxDq3xK8gHB1k2JDI76PRaQ6CC
# DATA /vBUBHRNb7jtKMIt/oybGYSBaT9Ep2IHIhCdMjCE7qcqp5ON9gvkUmV2QTk/PkrLhV9TXcgz3BW6paP0uxu7wARxJS4u15ZRYXoL
# DATA hqmenKvRmuC9G3pq68lhF/2sULOC/2HiS1JXyuVpI7mytITMsEOGc24CMOH7JRBi1SFHeW95H2l0bWlp+mjxZsLgRY5mqDVV0Tnu
# DATA 7IjCYSsfm+iD6WsfRjPLc8cd092JaDEgiebdLBuUaismiMgtyBPqsjc7j7zM5ocE8f+HxAIf/opzEqOCgwF+uze2yC8K5fbaD0GM
# DATA JYAkYEwV/mS5LElf/igJAZDJfqLSvoQcF49FfsdZv1BcIXG3ymdBShJRKgSeRZaMLSjvoPMXfFPcrC7h+hIxoDk6HBD1k7+ZyBvN
# DATA br8/QE8yDh2sJCjYNPFkCLdfJ55wll1v1M2brXZ7mOU5+7KkqGnUZ2stwFcTOstqoq2yf9jvmkg83aF4whrXAKELO/p3pLMsTcu7
# DATA s8QiTSpHFDKKs5Wcx16ZKL/twBnGOgBTMXE/JVHiS393/do57XKGVBmcoR1LxLSX6koFxiEE4jtK9+qwLTh3HfEwGAdUNZwh1qG1
# DATA DtlYi9BtkgiLR2YjqRcMDbVF00mXYP9QfZYFc5Ry/iG6fS4fmFxHlRQ3P7lBTrF2A1R4KksGF6hZv8Pbz5wfYuO3tggq+jcpd2rI
# DATA AkBLTq3yx+MWGbuPQIFV5/Gv4BPcegwDLyfn50pxXVtZvp5MtNMEFMdVye/8w6XkB+d2QybwvTdKdXaaLb/xSqwiNCOwlM4Lm8ZH
# DATA K2n2knf8BkLSMIIIrJtrS1MSqJB2JfGwT7X57lFCmVGeYAJDJ4uQRM1+IhI2Lwu1z1pLojUenfSHndGZNf4k0upWra2t8rHPUWpG
# DATA Vy+K1NJY9FgMcW6YEmDwFiyCUSvt2pJPMXYpWnYFRUS+IcN0TqYM20SxtrZ2fQEmaGHG12Ofc+qncTD9Lfz2uaHJCVXZ59Of5B+S
# DATA Hyzeqz3Iut0qYUOx5QuUrW436x1niy5O9yuqpXyCDoz53LWfSAuc5Xk2yMi2vAirpdOzCnTy1gGGQLDiBi21Ho5QcCPHxlfGw07S
# DATA WFta44eyPnQHFi26X126lqjTknNNMpNXhtmPxhnaG4YdWhc48mZtMOShZ+K7bAjlcuLSyXnIeGhMgdfprSxPSE+orcjfVZkZKDLM
# DATA yBv3BNgtyK7vZ7rbM0gG1rRHMud+Awpowp98bIWtgkf2aqjZ1bpN+603m3isUPD2YNi5D4/dd2cMD87dyszxQLJbHOfDRRi+YcYi
# DATA xeLJ6LTLz2He+xTMY17JUKRsEv490FGyCP/UrBfa7eYJaDkwqN+r3mDNuYp28OodPg4DCSTvdY6Oklb3QessD97aRhzHYTasbvW7
# DATA ncMzNEB2DkcSYFR9cJL1qofDfp7LHacaTcc/+Idk8SEOADrxL9rr7LDbQQwRUMiaB/32GVsvlsxSOR4ODptsTmAVDtbBUu49R6Vi
# DATA 2nOUrukXLJ1pAhw1kQS4+HKEXty7Vyu98ZLFUmhrame9Mwy/vB5fwd56x38WedXLgsX1urDAh56bW+9ebd7e2H3vzvbbuKfpJjY7
# DATA g/tXmxmereapXfjGndvf2fwuHizTt9M2UCc5naYHw06bUfmyHrEjqGINHohgbN3F7OskSNtVNPsDyn51brv+9bIRusTUuO7aMSwV
# DATA mHGyZaqK0l5rlE6kKg38c+7602HZqvQGXlnGF9yMV9Rf0QeU36l9uI8pq7D97Yry17XDLubwLJWuWI6eNuCyesp+kQXQrapQgCPH
# DATA gsPm1v2rdU6uxmEO6izpKWdJptTVksRF8g9ob2t2PPNcQKEFETJBB1RpiBUzi8ZtjoBQD/fCd/c9wKr+QHmLqvfZ/GpTRCT5bClW
# DATA GglPSJDzNskFOaI55W3y1AhHBtTS/m/Ku1fNu0jLkaIPUbpsdbkH7jPK/0zPYp/0+jfbXdQmb+78chqrWMY78LCducwqvMy4bvz1
# DATA J9SuhxAYcQ7iBMYis/flWE0d/YyOjIoWopTZziipHFVS4HKSNtGmEBIhZ6uaXSwa6iBr7CklA+ERr8r6eTpbfbXtWQUR7U90iG4R
# DATA Zl8sPYZOb1iUHgNXzTfhgzwbyc35qpACUZbvv0wuacRii5xmefDtOjxtyNOEeJwtoxEiGRWEnYif/BOySuFJ/POfCAAVQVTNcqEF
# DATA VbKFHqU+1q/m6+WC7NnqxaiLoFUr+0OSDmn5QaoCDnvUb1lKp6kJqpoUfyWVHSnlb038kKFoy73d6CI7khwyhkl0TRCfO3RREsnP
# DATA 8sNRCLQst4MtJOK6ySUL/TTNByiTOUWph4nMVU4LKR240aInixfQC/Rxj9j3PQp0u1erXb5XU/qcsF7ykyKb0mioMPCRSy6lMQty
# DATA 6JolzVG+WeVpy4tXkMyEZEDSvQ+9yylPnJ94WPuiK0QgO+NRsJR0e5UwYJF16E5mjSYuAQx3DDh33LAeLNlQCDmfEOSQakduwR7S
# DATA tMuTmONyR9lUnE1Q3YdJXArfUtts0dvHD5rTKwjXpCqPeFgjIntd+beTpUjmYL8N5sWgdVBBfGQvsNZ/b9pTGIOnttOYbMTDs2cG
# DATA Fn118YBtuaJrnvKaPaLWm35XwxoUQbIjup6nKWRpGGl0zNS+4CgB6hWjAwTfj8nUBOGhulVPltBVxOoo3JksOE7REaFeHKnVd2Zs
# DATA 66GXpF6xGEwQEaYWInQb/1iUoliSwmTPQFaP6ACATo/IOApS1Ed81kSQgYTgonbyGMsKc9/smX0ah1M1bKFoz4nNXtjpiqcNBlp0
# DATA 2Qpfna5oafcl3EKc4Yq/VyoQQkTaI6ZrBb+F4mON/Xmd3UL3etocy9w6DTcNUHTGinHdS8/NkSieyOQ43IcqOyZ26XaOT0ZKNajI
# DATA dtVE81ZDguHJeQ/ukwMfvreILcDADHaRI8AHVTgbHYpj3SI/FWAlGQpsQH88GoxHpdbweIwhA3YgeOBHIAFIHI4nF7XhuGfeRoCz
# DATA AfQya3K9csqIpl71U1wKlq9Yrsr+AbBV/S6X33g4wIzhM2Qzs6rwVPYTV2LmhYYqkm4uOpy4EHnSJ5opPCf/Br+nEuPIN/NRG/pZ
# DATA Q0PhoFRe0BPENFAiPfuohRHSKEUFiVstUkkWE10afkNxX/Z1MT+n9DEeYcvfoq6ZD4H+WRO38rCPGpqIvZvcXoo8GXY0dcRHJSoK
# DATA PpX6LvKItNVl4EnZdspRi1JEIqT0jz/hM/xnT66rnrHU5+TPNKrsg9awzfYhabH6unmmFjxMKB2AW37jst720s6AnHt/SP+SXYKK
# DATA UyzgSf+B3R3l2afr26NfNBD8CzkfP6Q0KWPl/dfO7ouTpXWTcp9B9WMEIszFIVBfOTgSXGmhec4evCJikU5wVZZBwGu4ddqop7bB
# DATA z/aoG/s+ERdnl63V/6aK+ZCWr2BKK13fiyt2v09ob/4xeWj8I8p2zz+KdkxZCuYk5aIGFVBq2AgY9inNsOZc+1OUecEMWzAyrzFp
# DATA WDTNBjdW0cI+tA6RTzfhXe7ASlo8otvrVcqj+uHznxHq7499A0cvY2sfaYu1kJfojzVWjAL2WXKTtjOrzfMt2kR87CuJePPRMMAy
# DATA 5O0xteC9cD1W0UGshfJren5e26FTp5q4+00miAZWWrlWQQF1qRyEJvkR8/ZHJDQ5+B4s+eGI660kq6uoiNtMzMrlpej9B/ffKN1r
# DATA Xy7fq9l/oDbhMNLhML8E14UZbtwMbnS/dgxEM0BpCX27ZKyKZrlK+aTZduhPr8zTBh7FZcnKtcvoy6TApFZqq6u15cvGOG/JLrF9
# DATA Sbz/HUZqv2JtLU53Rehhi+Dg6ghXYM7WbrKSF5OvNF+/FKzI68nt9V2hud8inaNJgLy3WAKAKyWSkdA1hTwjjT0CYecBbCtVld+J
# DATA eXTvSLoQX7fF3VEvJlJfYG38XHUBbj5xDSFPNHz5hRadOIhFkaamGKv1u7jP6c3SLCCRqfFnN4+s1dt4vj1BDHqyaqGbam6BTokV
# DATA mj4QPfOJbdXRr3d6OfqKppzzAbZoG8pBg6+4lv2CbCdFh0dy1jzHwdFNPjiacVy0QdofUoR74jP7sEi/6Z8zhUU3px4IXSQDi1y8
# DATA QDVqmqiaAhr7//KB0hRJpvBIwDniYX/VJxSn9xiXLhV/iju2huN4AWDl64lTvcUY9NmDSnvBQPWIT6gUYD+jHA6xyf0Zz2pGQyKA
# DATA FhglhAcpopiDWD4e9XH0eI/tHx2lBQfNxApR4vuSPEVgC+2pUYC3KLSRuOHHKIdgeOOPbcz5z8jJLRKp6MEIxcCFJcTFySxdSS5N
# DATA T761t1+2Yn2oz7g5YAfroeY1n0uAuDb4GN3RaNiIxSL+3gu0Q3slR6pTZoIbdpaDiMu4NiPowNVK8nZ2xk7kGEtAvj+Oe6MZxF4a
# DATA i5MNP4lO3aWMq3RPYDL+YviKwFgb3fpnQGSf0jGDHsnrSTHSeXxFMbKrTpPJY97KOU7lG2ljagPe90Yl+RwK7ck6rJ/6dDg8PmD2
# DATA ziWf/xwdZjmM54yMIdDEgIriPinMUo6AvZ2UYkCj+ihdI63pEJNUR7s00tWlpSU+dn941tDISxTjx17uVNqHuijAafNukyM+fGGZ
# DATA vkBrAVh/kxAQlL89BwTru7wS6CY531IAZqqdsVP7GVe/traq7nZ6B/1xry0PrvGTS/Yrvre/jmWMu/x3jrymGDZrN8mOX4yHZiL9
# DATA PhbKkBA6w33d0DI7FNP5vuO8X3KzvjKkDx0POc19qTGjcb8mbyKKUefcD5YPMlndMS2E55Y859bgH+Vj1onZXXUm48/Z1ag/9jfV
# DATA lULAJbfNXuyrPiWwll9kxgqbFIlUNNmZPqP0aU/YqvJnaa5pmkar2aM4lFiiJomB8tdvZOWGWXEwoxN/glM6rUbd7iU25fnPk/Wt
# DATA zYozP08RHYNRTR8l3xu2zgxww1eSyEmCUgi2wYImnb4Ko+gKBVng5gyhEZ3U5C+wVGtNj87CtCc/0UHPkfaHS+va0tTWmsZCwXka
# DATA VhDzMCehMcEXEp7uGadasBBXZscw/YUHv5Y8+2c/2ZLjOyZxHUipejnWrGxf7l4ZSfPtIwKr3Cv0Vcy0Bkpfc/3mO5u3XdyX+fid
# DATA yd8SEfANOHaA8+DhXRfjbRcD53T7x8dskzi3fJPRPsEQyqjTDBT27TnoEA+r6AaOhVaXCP4Fb1FRuHUlFR9rtAv2Vapz4GFD9JBK
# DATA x70uaof5qD8YZG2yrvDnMfUo/woQmApdlFV+BUGkbNtQwpOgmnG3c9oRh+leX9p7nub9I2zZ8tLatSuvXoUGnbSGbXNjMpnMhxAN
# DATA +oVyduKuixTYEFkw691n7HlC3DZTuphgrOz9tLwfte9SOGdjz4l3k8CiOkmS8dfu97vjU8wYIOibVQ6AZtd6dKY3oJyM6p/XF2GW
# DATA F6EXi3KjoOZ2hgF4ebPfa9igke0D8UTvtQkcj9LKSxbaE1igo5OzdOLgSTIY6OyXJtFm8OPDkwxEy/N0BBSG6MvpjXduVnfe2rh1
# DATA i4zg42E3qR7lOxTdUV9cRL//LgrlOHTLi1wH5dygMwEYE/J1XyKDn5wgE1HnDIU5GnYI5fkqS6DDUXOQDTv9Nq+F3AbGDHlKgEqJ
# DATA GEsDDPhj7MJUMxDrDAqxSBACKk5aGgCuvvxaDUX+FyQy9uw4OaX4jkZ6ZXnl9IBrUxB/MMa7f4fdvLt7A+fR0JdqoYnasNBfp3xu
# DATA ngkcHDc7ORrdz5Lq3eSVV84dHL1JUm07N2++OQkmc3XWXK4sTcpOhF5eMNa8YmTh1F+rrdRWqq3uoNPL/oaBAOqtbGmtdWVpZTW7
# DATA 1j5sHx5dbWXZq2tX1lYOW6vXsuXsCvCT1w5a7WvXrmWvHqwcHbz22uHK6srB1dbV1YOVZTwqm3fdFg2snMZY79OZkhz+wLLDX3zF
# DATA kbR4tMIQXnwXePlpdgo0Ux1QRBE/y2BJjvQhEgbpcLvw2mua/KE4Hb84rBbaMF599VV+hNwNfy0VdqiYTAy0cPWwS0C31XyO9gxw
# DATA s/nTqMRCILdYIJSCIXVYHDFFtUCizI/+Ohb3UM33PHft5yzAFUMoFr9JMbYqit1/EDifRV5tKJECHaOCxwgpfG2pgqGxk0JEZyUb
# DATA 2ooDH46z8+sXIj5pvLeY2kA3tXzHkG6O/PWUZcU0iveb79kIx4Gz/n6cF4RzFFIvSy2N80uX+N09JccQ7RWGDdRjMQORLXAKp7ff
# DATA V1wfJcMjziHkPI+tu5jIEcwwSh/L0WUbFxBebKOfvvpJmyHkujTOPdKjDA+xX5bt3/QH276oQopEDni5XEOEudKw8brylcoedkal
# DATA Ya3//htL9eVyuXZIZ+KlslcCHhXxL4fLXJnFZZZXIoLFiitYyA6BvAeXOOaO8nLrKoZjMUjDrbVwN/Ec0h6yEy7bI+sFa4WfFqwK
# DATA flpfqS0v116TrTGQIr575+bGm3e/ix07HXdHHTxXR5iQJZQqhPLSaxiAjq0F9lFno6L6uThuD6aJFXEpOFgjN7CpnCGGcPfIhZHa
# DATA v6gfIRhfRUakioNaX8R/zT3xyVzkv/ZphPVxlcjr3KqIMn551fhZwHSA5DkHapmsJ4mdOUz9xLnmD2LeOP5lOTFjmhKGSFFTGJl1
# DATA tsnv7VvuIJSew1rFkaTBTiFaknPrRHZgUiPFXevFZViRpRuOHK0tMUazlz5WphAHCA+KLKKRyGklCd4B5TV3XuofL+bjAc4OIenH
# DATA mhxybjyPWsRxUNJXrBnC9grePuwPM52iIfY6zqNbaj8u2pAxFOcwRkf7gbHLt57SXsCwPdbzcqgFKbrdV+AuQc8Iiq94SkbdHNdq
# DATA 0QZvgRkVcS56Wl+urS4D8zKsK0afC9PE7hjY6jRKY0wi9qw2fIhhBchfrb0ofndUiDjSdNb3gmN30VpnL5ELVvjgwQNVYQxfAdu4
# DATA H4mJ8I2skUC0KB1EqK4Y4tWHEdO81K7xRRn35M+RJcu0dXaerCBRVkiWkZzqKEN6qbTwyq/aT5VFmY8iebJ4EEWGE4TOus1H/IrJ
# DATA mKIL2jg80awjfLos2U8envFYPDwLm8v5t+qJOixJ+w96WdtqKblTqMkqz2kMFMcCW2q+O+zmYYqhqQD4F1IL7aSh586XtyjsWFwe
# DATA 3Cfc90C4n7Z4nQp2ESDlLkLsMh2O4WcN/1krlcteRFY0mblafFO1sHJE6nD6awPcNtyTDD7uUuC1DbZ+OwdiZS6yyQdiXinnmGzG
# DATA AU891l0s9haU2pZCRAKOM5y7f/IB7PTTGOcoVh2PlQs/78Ly4vdjZzGxXB12kjmd1cNOd4QoPCUTJyKvk7kFtZgcgThLnA4R1+Lf
# DATA vrfbdDJe4MX2xs1N/kVpHuxEDfhb5V9Iy+SUJGHc524yDCh3c3N748auugqSWVRi2SjwpsmKA1dOEhs3B5MCPyFltAlbHOpxTS9P
# DATA j5t8L1d5dusxPy08Y42uCduZXGpyk7LVQ//PF0m+Z3nPXigBnzonvoCLpe9opVNPqSjKKFpDNJLyEBYIJT4oSMCl8nL7wA5TM3LN
# DATA nXgJ4bwwQMzPE1PxsrNMtC+hk9072KLObQKcLBSHpKtcS9H47s6s5clcRWV80iNo1pPqF5fkr8K86aKcOMIJCHONeTp/s/HR/iW7
# DATA fP9RXL6/JI/ND6MBphTjRQSBEmCi47uUF+cpQeHbc8Op0ytJ62iE23ar2+0/8H2dpLH9bhtF+Qfe7HINZcdAUaLqynbGFhwdqKG+
# DATA MPdgB3MDr3MY9EuI9fNg5lg++7+08x2Mk+B4zjGK1sCRYo5iLHmEcmaXQ9ijYQfI2qW90ikvB/RcxJhOudzpj4eH9o2bGXpc07q0
# DATA 7m6/l0puYApvkTSV79DnYCWQ36gaeRamc5qApm4R/zBTINfW6OPaG/a7mAgxPej02qLw0vF3P6/JuEt7Nt65vX7j7s5uc/vOHVqL
# DATA dJapFRJorTknJ52IK8cupXRUYJLDq0fiqmr5UXB7hGGZnomrAD+lAGTVTzsOWN1T+MTyAlf/reQOBriMTjL43zDD9a5OtgfdVg/k
# DATA UdEP5IunrbPkIEMYuKxdSzbuZ5Q2mzPmSYVUkqJkWwedLsEUSAotToZDLh+s3cLap0MEFAMJ4WfUlxXXwRgFL1s3z9Gfmpg0msJb
# DATA p6iQjxFiUbhgp+YrJuds6DrOBEnuZujDdalLWrOpKsC8bhTkgLRn7q7u2wENkQx+McwM9am9lX1FPyRogHixu9FkweXO9ubGzpz1
# DATA 5bRMlTMIV73sacfDrAvL9j6loaXiZgXU1LPmqM8LSiVZtlN/4/7lv9jJm3O9S1ub4yqs01RJq3Bu0dFM3aCsejn5Fa1wHKkbdXnP
# DATA nJdUSeumBVHda1WPEIX2fHUFQzDd2jAKWupybi/TNhyfgT01UfvhXISrmK403VpUxIw+4AMx9k75vz9hryAKiyjGX3DN/Ld5+b4j
# DATA hyAo3L8JxApzQacKN1qD9XZbft0c9ikMeGvYuQ9aP/rK7Ds7mrd/mlyV5Hob1uUtJuAz9kaj5KZ6ck7JElqDMqhqg2xIxIdDh07e
# DATA nYdQ8zpoBpJ5uEVp4kueKIuw8wGj0QlTYa9xUYpwErA1vOFIu/CP2WzoytpqItlFVY+FT6qKGrr65AMQ3YyheTI/J7A/QUNZ/I3q
# DATA hb8B9XM3Z44dUKjFyYsLRp0UQ/nEVFDXshyKb/FVZsAwC6yHdbIwooYlhsQ0YgLH/ISWqTxaMDR213H7t64tWEvYaznXDjGXWDJ1
# DATA P//S/J55EhSrn+t0SkjFVjV+PbVW7/AkkhINndydlCjJPCmYnn8sKevY35AO2F3fZDnNKV1QoSzPqTt6Cdl5iL0E7vSRmf1FUAAn
# DATA S7v0Q7lUBoh0T9VNHIGvQTuxWauWTL1+20KtQGUcdlusAEY0TSvRu7Iv269amkOpbUTrchBORQmT7RLEJBC9wrqJxDJqDY853SH/
# DATA su0uVtHakJEw0kU2si/SvM13iMpNN1VZX5CvS4VHuhXFEo5l2xCVG4r626RU0kicBMOOLhIgjehx5ZfLM6wISq7GffrhqMQ7uSs+
# DATA 6pl2Q5pEsiYEP5oVuiGIF/RtDqKWdrjIVFpyk+8L5Yva5aiYdgFC0uDQbCYrgU6g9+px2bBkry1DjGqpcjl39QogqDzyDj10piU3
# DATA 6zO/4txTWuS0HKFF9e1EhqIUG4uXvBdZkyVnJB4BK8tOjNSdOimuXzzhWO1TwG/ON0Dv5cjBONJpoQmkIEzt9yL0RbiS5ma8mwot
# DATA LQQqjqLRegFWZkCsZp1EyLZcDJplGckiq5EympPgrOraj6/xqeOGHl/PP4Rt67HKZoSiMQeRfEVAzP5A8ZYgbJ+2NMpwIrI0/I+H
# DATA z2ta2WC5NxL73KuUxrUMrMM+2aidZJLPEqmITIF626CDOvm9l262yd1r6nEdpWfk+/izTMd+A3YI2hM3HcNaK1osjzPY0EB42MeU
# DATA ZKS870XY3JQND4lJ8eKGzefcyY9uPgWl0ftU7UCOC4Fq5Qy+rdmbAFDhYFg9LdiQbchAZ19Wx0/nzFbqibI1KZ7M8yIcEZ23mIbq
# DATA 0mOLtSMp7KmZ2zcV64rU/Jk6rKonDnQb1gVCKaztHCE129kO0uFua7jZO+rjDof+MTW5tkDWmnRYlYEaKmksS3hqVEkwqR/ovzbm
# DATA Wn/UQuMaNITSZUoJaF3TINqrWpoHZyMasSWcOqyyho7iLmax3ExeT5aXVtYuXVohuqDPwK2rySV1P8YCsI9i45KWmEyfGI6dtXMy
# DATA j+WtoyyhOA47QQu/UStsOebIw4YYsDPMBoGJBx4WDhB1KBxPVdAX2MjVBziDqViX9D563Bt3+73jb+bDqvKij+eD1jDPCr8t2Zap
# DATA UMIpEWB34bzaoL+T8ZhsnGa6TjvHQyWTsRpFR/uHI0uTasqX0LEna51W9FLA2WnSdDZWNIGsokUeczLwg+Ul+E/a+PLLL7+JA5Nw
# DATA 9gu2vXb7x51DoDIiFtZ+kwfDDuGsdHqjPhEORW1jHPl9bDQ0I6tBZQuOtEmKl73VqkVySLyykSwt6OSCag32YZWX8Ff/4IcN1T12
# DATA Fxp+kFJPO7BGG/4iJnwAGRbPfJmprIvBY+Zx2JbLjWTZhUxscf5XtghSFTXSwdnm5RshuJbX7YHG5Rq+DVpq6wD02PEoY1U1rdVS
# DATA SgnZClLgGQq626OF2gtXNaEIIpYLfpibkUahTqUVnZyVZCWY6NsM3ZToAYNbQtzlKa3SRNyLMRysJ2yN1M+JWxkS2L71ukXFSZVp
# DATA pqgFFpsLuJpeSAlF17nNcLQ+tdtisjEcz9IlNp7GhtFW3DzrbVRRmsqSs/ywNUAOAKTWjmpj7pDJ5EWxqK0hnIaRfLenhXgjqUnC
# DATA eo8TSSsjeED2ILhZppeWECYBZdRcgBAiOadnWvWYT8CatDpVNH01/tyf0g7cbk/Go04XYc/fb47z1nGmZrN2hOdH33Yo9HJyda1o
# DATA +7UgamB1HB11DjHhD+bHep+YLIhZp4x96y1om+9H9U+1K8t2QOuVWxX2ht8R+PALEKRKbwxvnsL6N4iY6r9vJRsPD7vjnApjNlpc
# DATA QINhdh9HOmmP2etArf2cMU5QElUbCLsZLUQy3GKTK87M0l6QPjxIibkzqld9KjHqhN9LS9aa0HnHl5eX+ShlqX91KYJmzgd3LNoX
# DATA kZ7JAKxLx9fbQRczY1qnRS3QETt4QiOvVZKrV66sXi1I6Cr8hmopztNaOJMPYMRGw3EPZ6NdkKiWR7SGU5OV6EPxcmZYqg06ZCoo
# DATA K/UdAX2clCKP89pRftY7LKlyMIi9vkL+00gxsINpN4XBWUzqsezHimwc3gu/2Z3Ugm8cpJbdmZwiUAmVhYLqE+V9rIrbaRQweYvo
# DATA ESvHo3ME/W3YTze3Nuh+Nhz690X66ZxSwDgeSbfwWIkwkoelZYzrUsXf73S7VvGaRlDULm58nzRDGWQCBYIi+oDQwX0K0KCnyJMu
# DATA pnHFsZNYSE4b9AeXPlAZkuB46JujpEnyMIZGTV21yMTDU6bsx9bjdqd13OvDUj/MGZ1QFYZP8eJavrp6ba1ca2eUJzkdj46q1zD8
# DATA AZuSg/jIGT7T6BexEv+L2u9YlXvQ6oxKCgd7xeIfwisxaONGf9xlyeqog7nBT1juT0jGs/tg7I3eEyfVCA2jlTfXyG38yTkxr9Ib
# DATA rR4pHbDpdM9oYVl7z3Xt7GAtEWDqFOraVkhV1JZQW9KEjlanbgbcZotvyEpRro/oO2z1Umxv+NGuTaxE3Idoa7Npw4L4HvSRauJ7
# DATA WwFl2Y+COWRWk/dag/ykby8KspJC+8e9houazqD6XKhRwKNs9KWRZ8rwDyfEw2Q9ERAHRRanrfdBX+QNE9EjKBE0i26UDb2TMRX9
# DATA aAziEtR1mHUG6D4j9R32TzIyFqq+1ZJtGDtCfnk/ywYsKkdmvts6g3+BDffHlE+Be8KomWRgRuR4m7kaRE3VUWW729+vsH+nCGHz
# DATA gsyrxWUa5QB86sYIs9AQnuJXZJnfNtuCSem3LLHdQcVWjkNtH8ltj3s9koGCw7N/17jGGuKYMooXmp+/ds4JBVDFMsdSzgixvX5c
# DATA BFPCnTDGz33/UFRssFZhMobu67NCvES9RfK0ssJHN0WMNm5dL9m2XLHev5gTCVbvnX1bwGJfUKCxQtqJnrJ6Y/xomoE/NSMR0Qm0
# DATA FmA5o9l5k4pWqitnwBDjC3vKFglUTkPON12zuCuST/VWMoZfHHwxyBa41XB9+1FvgsJR/SOBvH8yx/AZO04wiJaTLw5TW1JOWkzT
# DATA WWeBjOYaqbGGwrQN3xI45zQ3KnOvPQA1nTQqVCjGnfyE+GDSOsiR23Wz4xblbUVPe7cyQ860obFotYgYCriZwk/S0kRkyWvJ7QyT
# DATA 8+YPyJeHuGWX8nXXfH1ryq6vz+WpoyxpWIdqsceFXqz/GiaucA7ln0Yn1zrTuc7OUIja9xWdlwlmJWXeJFzZD2fAXccteGoVkTEK
# DATA famUPfKS0NDwuNs/KKWX0rJHsWjLQwkLwcC7OGelQJlV2OIOy8JxK6kn2u3DhSEvTxvIqUkDCFL3j8nzfyTviD+gM8TjcFyfxhbN
# DATA FJOitmpgp2GuOfmv1UMxwbGGWmRhJPOtfRRgGXoLO/ybKcd8TBGPn//8+c/UMWHM8YVojIiCnKVdhuwNAHXI08WDyVKjMFU7R88i
# DATA 7VMQ47FTuDcd3Tpsmg78Z/kzlSskWVqOysNMoTgOMx0XLBl5arSjOOeDKvQQZZXoO86aYZkOdSlcOAKhbMEIo3Gl0x/n2C7rNnAy
# DATA NKucBSuKREOUGEqmZtsngZ/HbcT8bE7XOy7clDQ2fCVNhlt8MOka7TrHWT7yyjLST6R0QbIQJVpcXZuQQoFVTl/o3k5ImNqK7xE2
# DATA HqPgcfZNYK9fstconnx/KoxVA2b+EjHwAnJHJ0FrMCiaioJuCR5rEZ4tPhy2CPkncruqssVMWCdUs8bjw2lKiXAPxr12F0HZ5naN
# DATA tFv10mzSX0STCA9p4Yj+szcsT9SgfM3JB1icfarSzT7mbEvWLoUuHORLgAPqynnPHhEOOVbzU7qnpsECIUTUP6roMTqlmYzSgn3+
# DATA 2M1+4DQwTmBqhQopWXwYVg3+ajKJeuVYPJ46VP86V54pZ2x+pVM2QKcJwx0eCP+VzcgmQp2GqZ+TgM3osnbCP1QryR4HchpJJB3M
# DATA bmkZptFVORn0H6De189zDFBC0eqwNeRjiV72wKqMlQTL6TLZGh90QQQjkefBSR++oNRNdXTY6p0lYnvBqIOaZdHhWjqMu2rBPqPo
# DATA i2jqRLi2YEFSvREmgn3FcoGwX5MoHeuDlIyrIe7VFJ1VJ8sm/RTfebRdYK6XjI8M6v4JBMXUkpULhp9sg/i9Cl7daW7fvHP71veT
# DATA D/hKSe76xu0737lz69ad91ySHMWYrzabmk966Ut9I4r1Jtu07DfZ3kE23yZo+qA9l2TTEVjueqBJ/knhQXJgPuj2z045IpDqlFC+
# DATA KbrsaWv4Pin+6baqOPl/Pvw1CSIqu7Xx6ce1psQ1WGD3eoKsItgnKj7UaHxW7sFip1mdg9A9UtZZdu0Uh+pT7AjjzgbH/7HWaO2R
# DATA Pro7PlbOZSQJ4Q2faTG1hv53vA/T4DJ6cSHEVV5rtRkUhBeIWUTW0TTnnDXztkiFTPqCkvNMkGRiOYDCr8beFOhUzPpCflU0+UBZ
# DATA z/6FXM9wthlv/sfsghaGgmLh/wEUgOCxP1XajbW7qPfs7/spoAjgQFIIiRddHQHY99KE3g4Ykt0MBQCxvx+rFbYDN0cx7FZfk3/e
# DATA x1bA4fSPMRvTA1red3K+6ftWODON52U8C0ns0C/UZ0hyZ3PUV2S2kg5X9Tp6ct0D6aaNCOdLaYnxLPM1OUWxvo4jQC/SCha/RES6
# DATA tna2WqKQwWmXhFJfUmq6D9ngoyDsHoXfRai7J8DA86TabQVIKeLq/kco+ClKCfBxeYX6UkmMvyTlOcDGUbYDDA4lvDsJIXpM5PQV
# DATA JwxXqcKf1sIPpkyLBoRZv4M61VOplBNTPTIUzf6KuCYUqFg57Mv/SbklviL05p978QfkBQtVhhUymlJYGzbyCZOlH8sAxBnWM8yO
# DATA Qd1B/SHeaV6tWAX52h62o4sObiZsPlYR58mAYqzorFF4PS6tMcxo1SCDxBf+fiSWy8CRVSL4fRq2rTpo5fmD/rBdGz0kNDcLP6ii
# DATA oH4qjM5TkVGsiDKHPxBkx437cpkb+/yEKqJeHRorxwnVDpgk1WMFPbDQJfKGHNqX3Yhq5Ojqw6y+FhpSvFRsGVriOr3jhhyhlR03
# DATA VGLMvm2F84mQnQG0AzsVMi7w72ze2tjBEQ6EXdNda3OJnI7QoTsdU7td5sNaGQ13W9EfxXkCcYC8e0o06OQve08p4p1eO3s4Y895
# DATA /vMKcp2fJMYlXbMtQt+PMfI03bezGAoNE3kyYoFCXHROhEDNaBt3XLPg0J3a1II5WzxjAkWD4tuWCqNOC80DPfneySF9JuM4HDJc
# DATA 8CueykRDhQzdaQnPoqnCEeuKoG9grcM4PyKM0UeO7GaIgoSZgnrL7iQXJnOk7VTt5VQzC2NOagfzDStTldrPOQB/35fDZreuWCYK
# DATA BxSH499cKsItbe6RECQ/zwx3TJ7dXudsdvhOgdcRcZDjbFaLf8PbM9H8P0XQZusiyBxnc9HEdLqwYG29gQk+MC9x+AQSfCJCK/wx
# DATA T+IzK11WsBHXgr1zMQBkgq25JkqtSvS9V19dcXeWmWs4jMni+Y8uZ5lgpohxTwEktNNZlVoEEPTjAtM9D73Hp5UpPVbnXEvd9Lpw
# DATA kVtdtBBeF0l2tWW4P7IFy98rPpZsLR+SdYq6ltBLT1RSsGdPQ5lRfeXbYY2vL/KhlgCbVi8tihiNdEoBPq5sGU1E9uxpBa1R2nbH
# DATA bz199jlb9llrehK1yoWNRUFIxuN3c8ijDMor1K+U+GmCJ2fcJUQPPeyP+CM4lJ9KyT/oOFQnyUco5v7GUjieiAbzGNr2GSXPwY5z
# DATA zhRRIUgTMaMkCqE6wwexX1k3o9Y7EBMU+MDzn9RMXm7iA2g21HKKlZxPZBjFK+LSCxGmkV7YlEOAoLJqyWF7SM6ix/S7ti4p7Lfo
# DATA ibYEwYptNJsggzebZetNVNGbKut9Ke0PsqEKMzo86aNdpCEgjQjURrIwGgv7gog/GrZ6OWZ1JZxAlHGqIm7TO/ZvRhHE5OsYSKAy
# DATA LLeGJFaTy0hVAtarNsQUIzATghL+PmYMZmZuKeUayU+qvJQkVXPn6My64bAsxAoMbgoCfHBfGs9NGw+OVYpPhCXtjKpWfmjMzoJW
# DATA deuWQpCuWnlo8bDK8pqgD4rp1LutXLFsH4uhuPLomni48UNVaYA9WAWPpfHxh6of/NQZjBHCFOq5NKA4Zt5VilU2MSpniCiVVasq
# DATA Xvd6UQEVUFlYQLkgTf2M0RltcvZk8eJvmI1o6lc0TltxY08JhLHwOU988XMhLE4RNLUtiICfT6lpKA5OGAQ5PM4baFSf2jegtGkN
# DATA 4/BUMxuFJa01XXWitQvKm3Ujp2WNdEZLiQrhtSrhr8CLLTpVa6RE1E1Oxzv1k4RF2//T60BUyeopo8oYsivKvrhvdTH3UqHN/Iqk
# DATA /9AVINR78STQewLIGbxKuSfn/KyCzHzREcLNpKpQP1+gEubZLnEU9trvKCV9ms6eIpvGnGTovMrrfr5WurJ10OTlpZlMiLZXQ28q
# DATA L2qqsn47lMZPZ8/UhUYa8+oUP8WjNaN4is++lKU/WNpKAY9XNS2RGOBH3moK3C/oJcYM9aKaNd6Il8zaek0FKcv5GN1EAEOM2qMc
# DATA 1WXPOGW9po/TfAhj+tQmNhmBY8Mc5wqyyQ+8jmWcFmQUYY4GOybaLMuzpOwlAqaswZJo3BGlWYsqpQRtQ/Zu8gezsDjt7jBGNB3Z
# DATA K+v4E/QeU3DD8Um0xEkzieim3dSIwHnJn8zpVYrQUXfHQR13+nVVkmDO52ixJfTUQ9IKavQTAsThbvym+fNtHaphwnk01iGyxHyY
# DATA YIQ8ZuCvgBWs37rlYoU5B5oqmRqpxowEYj8eGOgzcsf3MZj1csEh4/aa9LDS/mhaFAddwGmEBrc2vYjmKOBEcG0EA6NMcNi7ab1s
# DATA M5qbIDTMN5roahFLMDcnN3An0Rk7WZNnQBEUAyKleHX1+ul04rQ1IDO8fKOJDzOOzKgZzIyp9flqyoWIXeA8ioDARE5sgtzD78uN
# DATA sjBbr4lzDq1VRPmhYgOmdzOmell7SiQ85IJMY6oSZxkCpJgdU6KKud2+yCS6WquVYzOHj42a8qApW3Ie2wRDrkkX8orZHWdnEjI1
# DATA qenW7EJuMK2XyvN0KmYlsGi0EFx8ahcNHV5s4/GMAfZawQdNeeDsyFMmtWiMpzfCtz/Yp0ssUTvNuAgfiBgKfB6jfFCKFrDNEljs
# DATA IlwRqW4+yqM78jntWys4jWw/r3jnVobPmNdM9I/7qpBimIXONIT06nKEgYkG3IwRkA1t7bCMwH1+WtcqyaweeA7B7BTd6Q3GIwdH
# DATA hzyQ6ubwFdVQdsatO36P9DAuU3KEnGGuU7gvxYRYSb2KyGyawcrJ1k6l5qKguZbs1M/J6p2PXH2VY9YyLTSvheuWG+BkF6GiVjNo
# DATA MirWEpR2zTjfRyzDGQPl2lKtuaD7Tb5/IZaiTcf1adSjSpVmSQtWPp8oG1XJDZC4Z/Q1sNdOb6GUbkrpaS0NeQhdyJszmmXs674U
# DATA VsGMD4TLpIrESPOiIyhZ5fw26+2aLtVmrSg/yKszlTdEteSI9n49nu4GFSDo+PW4Ix7K/vo00fqsja29P5+yXLgt6lOOqSTCKxeK
# DATA laatTC33csYmvmCY+XBs0RA1g15Cw1Xd1zL02VKYRSn+SaeJ5Ys0QJ2szNkGlYr3z92MmXPlfGvmlGnmOYfNYOanSejHTxa7XHM8
# DATA qE6SouUVK6HS1DZI+i4zB7MEts4pJSDOzwwyAfyusTdZD/WH0pKVS6JJ/LXZtNaYxBaXgzp10iUXnXSRs+FNcXWwwnvmAWnGsOwv
# DATA yKWTshmHUXu6ITVxhKCL0qCiEi46xKZfM03lIFkXY+i69VwHw125EjFEqgSHeFkKOYCbXktz31hOK3OOYHIGzNLIzEs691XD+4C6
# DATA X0mcBF1WMed+ObADzUruBWovZaShcg+yAzwHLw38nQOG03HQtDePIqLn8+Vwv1QbDT0vzSVA6LSD9uY4lWFzjjxrCJyCRUwtkg07
# DATA 8sD+DO0uOtlAhSFn9Ud7fftZhHaidGbftLO2VSK50orpJZz42UTzZ9jL3So2EBxvC8PGOWHgjGrmkFeuv5i0oHwcHNUiSMUUiGlz
# DATA C3DK3KrPLKuU0yYNDP7PfmP83Mm5VdK9ozPr0+m5MwIgeM1JZ+l0aT3gC5LjNsZm4zwk9kI0G656C0m2Trl6SmafDEvx0tYZPpvo
# DATA cV2yH5Vjtu160hnACOO5Sa0z0PK/toUhqXWA5C20iaJBIgTbBT9gKDgQUFXvFwBU04sVStUT5ucpCh3yxTBYH/f5XOA+2iM4nGga
# DATA +jjXYIUdFSu95KlzgdM6Lw+nOjWse6axlA9X6xZvnoRTJv4ONqJSNMujlFsPdA2rktl6w8ICfLdJpNRsUvebTSTSZlMGwIn3Yz+u
# DATA BQtmKwRyQrwtwmGqTxPP1Br/t+c/g8X7KcfMFDgFzowgoc8Bf6EM4ij4MUiFBZNFoFM7Z/koO9142BmVlp1OlN5FqqDWV5K3szP5
# DATA hfDy8vPOjvwghJ+/3blz+yZBeNHdsh3LuklGLErX1ekddsdthaBIObjyetIjxA7qfzLMfsiARRzDR+G84243wQ/UvuHhqyXP/t1E
# DATA +j7/hOF+BH5FBxxVXASgn3OktMWXOfbITVT3/OeIVHeh2fir/3/9B6vroIs7Jiyf2uDsG/kGgmxcXVujv/Cf/3fp6uqq/k33l5eX
# DATA ltf+Kln6SwzAGONx4PN/9b/mfy+//DIuIOCKfP6uIoUpMlcl+mOzZAcxSIdZN2vliJrGAenLtZXaayu1hYXdE3T5twtSzs5kdAL7
# DATA A6FTSjwZYQp3jjG/yUnWHVDY2gmyDcQ9haf98fHJAhXSqlSye2OryqDMR1kLQc/o7BtD6k0bJaV9ctK6n0HrMgxEwaPmdg3alg0p
# DATA Wr8NW+kBbqEI3Nfra/+BQ3tzIAToh9nhmIFEEIgPJUkGRV1AYO5ZW1HAN9LdWf05gc3IbnT6F+I0Tjjf4Q/z/4D1/+rVK8v++l9Z
# DATA Wv2v9f+X+C8d55kI1un1hQVYCPkoOU+2hp38tHWj2yEFnq+SCcU/0bIupX8zoJuLh1QmLV+Xd3/4YGQXQzHkQXbAhzBl/YWdG3e2
# DATA KNPaHcrqScDQf5+V9jhLWk4rp67SC/ju43kdMSRBKJUYDpVcLQihked5XVzbiwugiA/V7GMLj8Y9RvoZZuMcd8fSsP+gLDnhVA7y
# DATA /oPkr/8a/9QkZZ4DrWB/iIJkUihtLF34WvZwAAO0PqJXeyhLffBB4jx4ndIC30RRvVwO3s8PQRnIa8BXjxGrACrhMVV3PvjAkcXn
# DATA eudysqx6JUVFMszdQLc6J+RxGiU1ocx4VqK3k8br0arougwjPVlYaCEYR6JHHNTD+x3UQUpMXRXKbKPywqo5QLvmS4s/2Fuqvtaq
# DATA Hu2fX5tU9e+1SXVNX6zCg2uvtQ72nTvq9/LK5JXF2ijLRyX8Co4/pn+xBg7TrvSPVFbal9goiHlgUizMt9XYfTtZXSkjHDFQBs6b
# DATA YMVu9khhV/sUbzDwXhsWTaeFKequK3BOoBtJeD6Vkuzyyv0UtSn08kt42GqtQWcXV1xeQwi9u73Oj8ag7yUPcB+sw/Km/k6SiXx8
# DATA cTHZzvIxfJuyLiYt2rCrpIspCL+K8qbBzxGNnqm0b5jIArvTR+jTYXa/fyj76FEy7ByfjPKanjbdYCCzl/T6UnfLaoZp8P2hFM+9
# DATA hHhJcnjS6h1n7evqPJekAZ1AysFnYNd+7ipnLOrCdGLtDTOCMKEFQ0jQ7Dh8yIvqVguZNnHOKolatXWzaPGfWq//oIRBRstLyaVk
# DATA 9eoV+Pfa1TXa59AZlpZGPdmr1Wq8gCS+z5mbXRSh+t12cjxsQXdYLwPVH3o+6GMiFkyKjKCNYxCbYB4IplyDO9ZgblGkULX1OZtz
# DATA C6mndagxHgnI2plklME6RKcjnmrqo4hBsQlVv+diHtY48kwUjL4yVjDtnuOYTyo0E+cyetbgTSbONAuzhi2phhJn6VymDPa8IU5b
# DATA nRgvQiR1McZxfWvTCnfrtGAy38GDmaNuvz8kBsqk0F6n3FEIOE4Zu5dpMvWL0JwCDv9Gco4AmS00i9cRUT6bJEBQUDD4kno5/NCk
# DATA nEwqlgcsMqEKrOlW97gPC/bkFHry1g66nhANTWGy3+kPN5ktRdktIgz32mRstDlvcFMtqMNuq3OaX7ex0qFZfBchh2EW2L3BVGE+
# DATA da6bj8tBOrAPHYClcIh4dVDV4qVkPWl3jo4YipkM9QS5CyznfaB4w1Yxc1QObAzXoiLhWnJpMZk4h2PSNiBd/kVn8LyXIy3gA9kC
# DATA 5DnxzYa9D1g7IK2vP+euZH3UWS+G/09dOTbrV5wf66rbvdErxh4XR/Ap67xfweZs1aP3aFPbJFyJM/Z3olZuAImPNc73Sund2mOY
# DATA GmDSCju8NTy+z8myG5hqQI0PjwvXjriNsG5ADDl3iTIykn2WLBH4f4y5Kkos875R46reZdPoGzUWd9+o5YMu6nW1FOGykzfewOxj
# DATA rzeSV3GNBzZhkGIHI0w4jfRY0rIxAX21BoNFsrlzF/NFJVjLS9XBcVqucWu2jsul8+gBJHSix0iHO0SYdT1OsBHWbq7vrr+5vrPR
# DATA vLt9qwIa/sN6slKZUc8uo4e/0+mCbFwH1tNcQsznTrubeY9W+VFQ3wS5Un54kp22uOfw9VJRs8q1PENY4q3WsAUkxdgK9C5MLQxv
# DATA SkG9h8jT3C8hB8VsZEDtIA1EME/o07Y+U5K5tklV8RgXQc6XQG6KbxIIPB1kM52/Z0EHRSQURZi9JXa/0nBBlEtybxojtsfJ+Cvs
# DATA 3H1z58b25tbu5p3bzd07b2/cbt69u3nTLb6+tSU+DZUgO8OU6rY37kKTqVJjAa2hRFFiiQvWkZdWgo31/FTiqK1XaUjVAqRlBty1
# DATA lvFQFuEvP/scbxGYI7obaECMn1oQOHSi9gWllTYQEwFcRtxs/Ktnv6ZDuThQpA9uVKOQKzV2DzujG+QckCzDtmT1VEADpa/CiF8h
# DATA XztaTiXWdniF49be53xo54YEKjFqqCg9eXJ94S9g/2ma1f9nNQVPt/8sX7m65tt/V1de/S/7z1/K/rtFcpSZe+UQTClp0MwK65Y0
# DATA isB84mhZWRs0MMpbKMdAyCmvrqkrNASp3/18gUDj0e2p2zlQ50boRqCKDDP1C8//9G+dO0TdGWWnA9TvuMLxELakA454VLWiLwhu
# DATA 1gu6ag5gEMQH9j4jx19yzmYL7lF7HiRSBTxqrm+/eevOjbfLJhUjAo62OQ9jG2EAJP8WJ2O0Dh4Zup3gSRG4nZ97WZ0seEIsVNtp
# DATA bu5sb3y3ZIN/O2jgKuUp5vKJJbcxp4mldPP2u+u3Nm/KroKQGS4cloeKyyho6kMoFgv6/vkSDRVs4BncLZUnUXjypVdfLc9qkWlJ
# DATA 8x3crd7caG5tb767vrvhYOjT1iQDanIXXfFzF2nfwgXH551nnv51UmfRHSGRaGEnJ43lM0BPyVeBpqKrXwgnYsYkqOQbTK61wJNS
# DATA Gq3ImB1uGO1X6f7ayaWwuaakajFHFEpiCOmBusZOrCytXaOo3Xv3KA+TXRbjJ/vDdumwjPawVbwllyClL6+8yoGD9lvleYaDA3tJ
# DATA mqLS4hpiZ+mi2D5pCGoEFFIcekaowWQYJx9LijRKHwrOTpsjo1k6v3RJvBNUwCkFf4RBxZNg5ZrqVBL3i+fNiY8WcJ71W2qsbq+/
# DATA u755a/1NZxmr2GaOl7W/epuf7GQjNODk9vdvewHRfm06owCxBxs5Un8Ou473hEWU0pN+Tgb5g2GnTVH8aQ/dLMtOugD6BhtE/dbC
# DATA XfbXxTwXuKoxY7c/0qp9sXQ76d569e9a1b9H+Hvzs1mr7gP/AkKdpGzYu9CgS9B5weAb8kxS9NWrLxJEvAar1OigQqLkZaUubI82
# DATA PRgyQSjvb93ZJg9mxl/Qrsu2a5H1ff0T061QO+x1zLGxFCoubVSPqC7YT6EKtasa1qCWITypkeZmzzdURohCFJmu2QwWRVKgMYB7
# DATA eK1sc+pagYqq6x+NM06hhBdHw9YxCR+6MGy5+qsEps1fo4e4+QNvWHoRluN27KWG6osOwhZqm1b3W7u7WztS8/bG/3Z3c3vjZurs
# DATA OtpmOzRkXVFVA6ff2r7z5gayMRCz2G6hck2DMrE+Hp30h6KT1pP0TVCogc0Qipyv/r23/u5Gc31rk3caUC/IVzxaSo+EIJe+h8il
# DATA moLZMCWt2Eu/VwXt5UFr2M7a+Iv8vFJYT7Ul+L/l9Hq85NawD9x6P9GjitqSZ7VEUicBDb/HfW8d0IyShr6Ov28wylkXA80rOkVk
# DATA zhZURCtgBY3eq9G/WO4aWlVBI1emITGtkXE9z7R97ShDxjFjjARpGtindBRx78VHOyXVF4gSbdGtbp2bwRdshaODLfXhWv99dZ4k
# DATA 9MPhMa1DbADbFdDsikJeYwnRSca99/PG3j4+QDbMzS5xd+gpncio6g/67TMYTHz9coMey1HW9c5RCe++vnaJUuHgP+VzZ9CuR9ql
# DATA KoaWTbgttQHmLn1zjAbbGsrnJboPyvBEDzP5kzXIjYwTZEtxeHoIcjBXVK6N+mzXImkOhDkzXOzc+cEHylJL1y81GmmfTpbppI4L
# DATA 1fSUeqX1A+u16NBbXVzQa9atAh5MVBKB5PywC2tQER/RI/Z9slAi4i6VG69rYlaH3Q2eNuLsi61BZ5EPwxf1YXj5OnS8JO1Xd5Xv
# DATA JvZATNPlSAc0TMx19Vk5AA+/WnRUbr0L1eeN9eGwdVbr5PRXwAjy8hvqYF3+1uQvvAuNf8l9Cespx5prfxJew3J7S/tvsEV87hYv
# DATA ppcpSjO7u715Q0UlqMrEug4Mp1wqa5MVzItvr7JsSezEaCG7aFjzR4hiqK1TWOor9lVknPrP+G7UMkWbQyWBMoSMiKlZOCEU28LM
# DATA BwjA3YaKpbxTnu0Lhsw3WzWWryOXIf8lUhmgwEFWkpAIoweIAiObDvAVjsKuKAcrEYmKNahQyZBv2BoG3Zq2WW6tf3ejufkO/hvK
# DATA U6RaK9W/tpuhYt8ant1UMSYlxhfBPLUqpSJRBHW5yir4Ub8LDNpJraCit/hRWaLClUkMA85Mg0UwYxMoId+nkf2gYYtPbCON7L9U
# DATA yjGjxkT2ksyEk4HqRQT3IDMKnYVFKi/WRVj996Vs+WmJ/lxQ6jZJRGNZl4i4TCrUfULXyg4pkzQG+1UFgZ78qHv3y5oy97DKfYU5
# DATA iMXxXxKVPIiYwNWeUS36OZkQnJ6AQgMTOyzpjhhtpTxf4wXmvlplBM9qdQDaB6k6mSB82kh83Iri6LKiMaD7MKFEYKkZBFly0bFQ
# DATA zuTaV9z2KrfS8+7on773eNGSRapfv3FjY2en+R1YsSjecnpI0tOZ7aCd0IDWUJKWIuYjXwSWtc17LbwP/Dhro439Pmr0akzY+ng9
# DATA yU9aQ/b+SDhTDXCgMyv9LnI/y1Odc3WhBrFgknTG0aQk+Z2LHiXe8CB8xxZ/Wrd6lkbWPRSgDk8WVNIZrMs0ClkOJRzLSypkipth
# DATA wzjTu9JvRrBS0BfRivqjE8TlL6jHTb0lunwloZdMdh97YGpYE6ZFUEr+SzqfqxorB4+DWiHYeIxecp7SVMFgnE8magfhDtW9/Kl7
# DATA qY1MgwrD+aVLihUrSAJbV5aUmSqnkH4VLQ2XLvH0TSLKsjV0BtjOrpjROs5TcpiCpiuCTrHvcI1/JpUkIJuK0IzZKn29Ee7ZrZbn
# DATA Tc5dN3sJwn6p7BDvYHTz3ds7d7fQPKB1zdAShAmbbJwwjYH3/7b37s1tXVeeaP/NT3Esx3MACQAfomQHDtqhSFhmRyI5JJXEDSIo
# DATA kABJxCCA4ACSGJlTsTM9na6kkpqu+8etqeru6ntv3b8Vx04cO3a+AvWNZq/Hfu9zcEDR7nTG6o4JHOyzn2uvvfZ6/FbJAsDDgLiQ
# DATA sqekEcHlqyZZ+BFVlJUJjgaSnmmkoNVBTaHc/oibqw9wgJa1tDzQIVPPpA4lo0X5YwPivGTL+rCi51YHXqk5/CfndK9vb739YHN9
# DATA PzDN5uxiKNszcbZNQNHRF7RC6bqp+ap8x5j39mTSBu4FiBQ+ZSDceizzHtqJko15kJXwFNgjkz/6/bzIilQzOgYOtAWoGS964t2k
# DATA 0Lip24RJLha93ayGgPFgXNpyGEG0G+IPTSvdGjL8Av5Skj6AHBpYXbC5lyJOypzFlGnwFrEWkEkT7VWVw7urbDnA9xoxRTpATjXH
# DATA okCJBMj7EJVm/ALxhGaKrEh9gjZL8gXc202vOk7d+rX5/3PY57WHAWXbf1dWVl9fdey/K6vf+P9/bfbfvfPBkbh7D8BYCMEp5Glj
# DATA ex4Px72THmbVbZvpbcgFT2Pwo3yFAh8mFXo6May7/ITTo0pj7PHRYNKXXwBRUbwhv6pw4Gu1IcOF/yrW4u/V3wUF5d6je62dR/cE
# DATA o29tbD9c29yKF9b29jbvbz2sb+1j5AMKIpCjZhz/qPBWldw9GtHBpHmr+Jb3Ov5ws1a5+a0Y+FjlIVj0jvrtJIk2cDvSUaNPHZWd
# DATA QMwLMcTBcHwGzkjMsVJtfXz4mtdwYo1s5aO3o7+N7iyvkF8lO2VBruCD5ODgtbdePXi6tFQ+eLp8fPD09eNmzCzMs+KZXY9poC1W
# DATA rfPx6JgRmEcb9gh64hsjjMDoVKV8TlsC46aQuQDRPaLV1dtB88T8A4Q3aYSqkgrpoQpxrzNox+o8KVb6kDOWTdPW7dyKiOePBajO
# DATA CgvWxGFA0QB9+Md23t6DSgBoAtsCq+8dtObGlVhOGI5PPIK/YmAdSmkGLpGQnhDTMutPaPBzUpKBirrfLzhJqcWOWXoqvWFvvQ+f
# DATA xL6JAfVpPCnyVWKsemA4Ynq1I3CH30KD7X6iJf6IVr+7yxfyl+Jbudq7AtVzYlFpq2pUy8tNScaUZU5OJFqukPrlb3Jd+tJVBZZl
# DATA dYmWpRLLyxV8pyugTlhmjX+RB75W/nsx2Errv5Wbt8SjRfdZ8SZNO+SSm3+kLMAhlZBRxHC4kS41IwoaseQ2M/cqNm5ys0BuVb5b
# DATA asgRYATwJE+fxe1o7W24su+/Ewe233W4AfEeBeSVreHkbYB+cbYqeNfwTFRDDqzKyUGN5Sv1LyrM72C0tLIa3aQ/xq8DQJuC1Vj2
# DATA synrUvP7Dq2sBC9m+dYX0z62J23XZ8gYwq1ouWhuNihetId5Ndri9YT6xGb4riMRwebog/6QPFPs7SB9VSoq4BkY63vxDG+1H+xK
# DATA olzfra/tz6LYkrxzpNFX+1YKfQXc0lKJTZHSy62ip8ZGWRJiaI7e4zZL/AzG1qr/UAzX+L51z1OJ3oN3e4OTzW1ni6b079HOxtp+
# DATA vXXv0d67lqZTvnLe6/Y7zPd4tc21lV5JiNUBLklJAYkx0zFJkSaBuejsa5iMh7DUSVeCKPO6UEpiuvRp39rebz1c21q7r1RHSl+Y
# DATA kXncZNc6t73Hs/VPFuPWLVhlwuh181AMyF+YuDyEfEmrgcBQRhkbM2vBZI+mggkqZpAgKXUsR9+pIevAH4vwbflumnji1MUCOhze
# DATA AcGFDmh0VFouLa+8oRyVbM8rbDbUoNEYjzet6/wzdv6NK9KLzBb/TC+rTDpYJUHA/8EQCxD572JBI81hXRc67Tx2kdJDYmdN8RfZ
# DATA plk9lXEPASWOZDAWhS1obFQ8FDyTimlJeTTohZB3sudwffvhzvaeo7YNcBb/dsd6XIqcker5YlDdN2fzWhyC5WzAZIG+Do8xe4r0
# DATA j/R9wTUlKOIMJqsIWl5wREjirs0STxwqFzIoOrk22cbbkjRpJa6QP5CttNEMNWV5zXI9QXAwt6WG+mLXC5NCKCDofuclnDfrCtBz
# DATA Ad9tEPZ401H34m9S3Y3XCHziW3loTWUTTbkj5ANLEMKyIAndXrkaP5ACkMaCZO7Jk8lUJC2Fog9426fNptQauHN7iYM45grLyDVx
# DATA /lE3rZU0GBiJxl30nHGUukXrAONK0luR2HJcsCHuc+BVwrfEmuBmy8XGctNyPpfgcY0qXP7AU/GGKHcjvmHQ0U+mQxQNqOCSmaym
# DATA Ix/jQApYsiRFVtKu9/rqVSgvBNqq6gK7SkO04hKrV2KTrcBv34nwWlnAmuQ1Er6Y2cvjV+NibsZiXw7NmaNuLldFu82AwkIWA2UU
# DATA Tqo4B1GX9qpUPmFEI/5WWy7i5BtzbTppMVnJ/COFWWSoPV2wB5ocac/4R1fTXl+fRqUhtMQ0nGqSMBLPy8uR9KjydrDfP7qwyES9
# DATA Vut8lOn6KmSP9ECBsxk23SkhAbzhVB8ywGbwc8OvxDbN+i0dR6B9RQU0tFkNuknIeaAyDfFGU3sqmXmBrPNdvuUqURfmPNaZFGVj
# DATA pE1EvQZLzidd1AeyjrvCCSGKC2G64HzXFnkYrVF1EhxBpZ2QCkZAnDiMQVeLKcecNpE8KlQF8QPJUSWOI/GFw/islyTo72Ntpmcx
# DATA DlaIcDxocVGh0EXxiHt22n0qG5CZU6l8r3Mh96G2O3DYCmF61DAEgJG04CbEdw28OOnbgr6j+pdm666Ssrs5rEBdyXTqFUI2q83B
# DATA KEz+SYPw974xgdSCp3MxhTmsxDBXJ90JP8RrklwCdJIaIeTJrlyDi5C2hd5t+KWbUB11qKHXsZlfYnxnbet+PcTY9Y6SjVOfKTGY
# DATA 88ynPkvcPRt2AFeuo+X/K7PTLFbqZDNkcXYhzTEmgzleUao1OivfDhLSTEl3LibtisJZvDjEj+XdMUWkTu96+kmZPpbKaDgqiObd
# DATA UCFPag56+/n14UEh5ZDU8ioZnuuARJV477FPAV4YO9OzUaJc3rqDBJyJ2slRr0eKb4jSA5CS2opMR57DbZEbQGYO838Yx56DQugg
# DATA xT3win2TIOlFCXqGqMz2P2gsZRlTqY87aFY2PcSgHKzNW3va9U5xIDMxJTVl+OO3F7IoSfGRKw2I+w1/VBgOuOTy0og/XqdCqwZu
# DATA XFCFOpFfoRuz36jkberubL3n3vhl6TwHi0oiJhWK9CBZZP2guEOGsoqUYWBgJkfn+NVCEU5zqyNUj625o2cvp9LleikBBKiIa0vD
# DATA 1wF2hJJeJKQRSnGs0am8ztqD3jFIIZzkS3sYNqzuBfN2yZxM+BA25lNces4KhlkkTT1I8Nxy/Hh1LjBHEjMqKpoiU65GLjyBHXtb
# DATA UsdcdzA9Q7DTgiQaPXVNJwnZBF2gDcWHr13XDRT0oVsMNxQQWQ3yCZkAcWWBjoxxhzfoPLKI0WjKfKa0EaasQpgmGNGba/c0CgvZ
# DATA tevJnP0mL5VMPGfrLaURo5106/gR4gC9NZTUMQY39ETIzVznvEtFqEwG56qmyQrOzGcf9GjLnQ5I1b8w/8Eemtvci6ONqwZTVdeA
# DATA m9Z94a8DCtzy/zvrnTC+37W6AGb7/91evv36HRf/ZXnlzjf+f1/Hv1dfWZwm48XD3mARgiZG55PT4eA2RIltjyZlwSY4nS2EjrYH
# DATA Gi7TwyW1oCMBi9PxCmR3uvb4BP3tFpRX4OicvPFAkwE7V3riye8UyPtTuA2+tBugBx8DqQokkgx4+c32CzS9CBeunLsrCEXT6dKU
# DATA ihNNx/gTp+u3DwXb85EQ1hkAWavSHmBJK+bLtNpSRcpqXKGAJXkrlPlZKuCVLRayJV4loAUJWAa/5q7GeFXfhWe8KkMl9KueLdnU
# DATA QXN8vzHEGgT9W2Akp+0x4pGsKDwSfGJCkogHcCbqjG3ySiuHbN9w0+0BCr3BTH1jZb3h4bi23dl4FNx2Mb1xaXDKuch0IyWrE8Np
# DATA sN2iZE+9sgmzAUh8o8mUJmx6njEr0u5zZCjTaoZajbtUU1nBeLA1/lsKxdwp43yN1XEYTPVI7Mwa7ELzBlOUODkynKbd7wkxKdEb
# DATA zQ06SziiEgMvrwyWQo9VLK0Mp3ip7Sy1sJhZCHXV0n+UsgzJaAd917lZkKNhxBAavDR2QiyUU2Jjaw9AVowiPh5OFhZLafbI3mGn
# DATA WE68qKFk5+AP9FZT3f6laplyuJHTuuUUbd1qrsMFORX05JkDenLx9YKe5HAkpGcF3fWS7azMRFXSrtJgElxdve0MuKb9rnGq3lgq
# DATA pltPVKqiFG5B60cJ8iZDStJcwP8aJAUKs8diBoBR27u1xGHc2bg5peDv2Ar1nMMdajYh2VskFPCJRKlYpwyaSLFUa+MQR1zUomdW
# DATA e6JzGJ1G+5qD3WSYLQcfiBbf3t3e2m/VtzbkMzbxPsZ+Qob7C7dHA27S65OykYFI1zKiBNH+cHU2uOAEHSZdnu8rcFRAmxeSGQbl
# DATA F6x+UjOvRhvIMiQmWsK+X+2j8TBJIsxQoIK9VQjbZIiA50foW4lJH7myHwMMP/wkX+FYW8IgEM8pCOawC4Iv+XJ2CB+9fXbYO5kO
# DATA pwnH5XIUbcKezPCW1FCakwEB8vgDljee1ZgeKeA9fDlmSP6CEYtfMOqZe83S/mH/kJoa5MTgHqwcZywPVbKZ6E4F1i1kZVGBx3rD
# DATA S1pWs5uxsY7DqAS267UaBfNQdyTMfcIxoZ76W+8ysVwK+Uo1AqwLQLMep2N3BVm32pjWGNmzVMKpJx6nTAxWWSObNOH9tyANgOV3
# DATA L3bLtD/RSsCkS8CKopvaSK3R68iMxq2YGfQAFzSHYLOJKQYtqfO7CKatqho+GaDBD6usjLlQlVxqlpqU6PH0aFzpDRf7wwn4US/q
# DATA cGEPDsZycjEmgUgZ2pqxsuOuEEB6fI+yO7VInSovK8+fqj0W1KSp15WI4HfSCnn2f76YTX1Qef7zE93G9BdXz6yXeCbdT7pn4KAW
# DATA usM6EeQFD3xA4hHIe6N6oALnKZAc2vCNw/IXWEhogacXCNh1MwTVaaeDh6Kzy4D4pVoVarM8Htgbg0phNHOtL/hPp40NV+WIMrpf
# DATA VF7gBBUCwcZC7IZElyiN1AzcDfHV3ZPiUaFx03ipSYawGsWOH7VHkEWsNZxORlP5cEK4U7XlN5YU0+Rx0rBAEaonyMgtyjH+JP5a
# DATA dwpo2rC1AQ3LHExRPMJbJGNkwscpyr8MhJJMhvQV4VAkGApCvFyA3YWhUwxvU0o8g75f2GtKz4jxTgYQT7edEHB/wU54FEN+t+nR
# DATA aWTcGCAj5IufXX4EOEnR5ZcvPnzxAaaRhKyTH734OSSFjC4/kiklYwdqHlzo3xsIVhEd99s4YkZw+gBT+bLUwS9L6CcEZvoYm/39
# DATA 5acA30StOJko/bYgUwi43wwB9mTQ63awQQMeKrr8g3j/z5jf8p8AxNyvY709YIhRADGSMg53tNPunqF5LOYHCGdl4k99EqqTeUSb
# DATA XZ0MVQ++/xnmPv4ZZt78ENCuxMyEE36KHwITXXRWVlEj2mWBGClDIdE/GTKIAgRZ0k/qOtwbSCKSj4DQGI7LBN+SE/BpWld/HZmk
# DATA c/k8dpOEyguFn2a2cBxf/i9KAS2m4+PL57K1wjO15S6KTC5/QIQv6NgvMFX0cwDGL1GvPo6eedv3ogoPYfwXlcjMQ82A9oKqfykq
# DATA hJcBGQwynr740HbG1ZtLMAvNpdBJBBhOgTB6UMViumZ5sSA+pIzjrBUKCgFDr6/Bw/p0ufbg6NS+MfJsw+oWYHqfY9pYSK39u9no
# DATA aCmEbqnQGq6/zMjqkox7trkj6cEwaA3nwg4gKTbNWVBFpQ5NhjbCD4WiZarz1Gv28P9vK+/tHxUHeqmJYOpQkFalSA6H0axo35dZ
# DATA hRPUezqnosNKjEo00ZACXethxXEHabpxOhDoSU4HQVyO0ZW1EZeP+U34rdhsSqwQtl5QnFKLrIEMjYXKQn5EBt4WeSGqNNic6zR0
# DATA PovG+t3uqEbI3PBRo1iZm0QbHkJZFiCSTn9bSAWq1r3njUSyFocpmZU/lBY8Ha/kh2jBDvM2K0pPXFatmC6pHlUtic+l8czgKUyd
# DATA UvOZS3EhLcjGlpaIYBgCLb5JJCmFj3J5MCyjamCE6QrUM4AIQz6E+Vzp8TG4JuKZxR4isMIgdrnGCkeMW3B88yzXbCf0Bu86qXv2
# DATA n8VO/S1vTjok7d0aSGiSR2BZMDHxkYtqMi9WKNcBnKY2Gv4siHnLKxYsdpWOoHj4wF5tRVdlHgBQ449Nq2iDU8035ZXK+hVd/eLD
# DATA aa8Pwo9299NvzwkHZmvwXECw2RBtumHSUss2nYr7ltIeau4NK+paJ1XYZcg2JuoP3AIvFiz3LVxIg0cVfc8thLcE3bQ0m2LmQWk5
# DATA rUwnR7jkx/CkEL/27mtnr3X2X3vntYev7f09+bYFvb4a1TdY0TSHaxYiPkTSIwwcsigKFfcazSO7VNDskYBhBLEG56QUWdD6VbkJ
# DATA ISrZDOasRorULhZ8jxDsXEn1oLiQ5UhG/SbSl85k+d6U5gr7XfrG/E5qbayZUk+N2bLbMJLnmZvvSTtpjQmeU1SoVWAS19PIlaAu
# DATA 5i0MVXCYLN3iyuU2XdDK5Z9Me5g+V823ZJZuUJNZr2Z8ugMBxm4hZuqbo1mTwZxNjYo9XgthNBW2lAMy2DoxeEwgYtqn3Egiofuv
# DATA 3Ng7JSPlgYELK4Vcb5eyud/Et2StQavqOC+bnTEhZ32sTLM7Dlpmil9kCsHYblS62jTrSQAfNmQCcRxWZa2uIibIwBvBGptmLEFH
# DATA TPeo3z4STAwAk+Jvfcvx9ss19pSumfmvTHDkwJyTLlVhI/O6GgqaarqqRwsaZKehla/OdGs15srhK6qSAIaJt9VmSPKeKitFTg8o
# DATA 8bQYrpOENmfKbZK/yKnx5gFG0Ju0uNOSgxtLS1PkS+7F0Mqa8IHOvKFhQ5R6HBRTS7ZQjt0oepc8VdGr0d5kOBohStqJRKJN6FEl
# DATA Wosk88JEWr1E9Jmzy6JlSdzFIwStle5UYgafogl4417FW1vqtNK4odzb6UpOLr5IGSoAQ3xTUEa5QwHEJlNFPWuDXkePG7jA+YeA
# DATA ud2N132/0xbqaiDop3B3qRgO2A6cSmpoVzyXrCau9ShyjzyasWd++NVpt93H6O3sU+odLGY+gSLTJOzOnO/EI0MidwDUtcS3Ynpy
# DATA 7toT0upPM9+gwzaZfAAvLv3Y8A4MLWBjHchVZzv18uXpX5RmFa5BrFtFcH1QcnwByj3Sfn3Jd6w/oGovVz7JGSqTOGyrPBRb973Q
# DATA Msm1r4m9OZCzjgF5mesnV55U7B1xbyNlueBDnbRFcybp32deJ3Vughe/AF1jZGpGLz978fPo8ndw58RHnIsgOAOoACms5EFbD6iu
# DATA PkSt8eeXX4K2EhTHfwKV8ZeoLv+YB/CbuVYmRTORg32Hz+BWv30OGTxIOXP9OhXmHDdvyruFPqLf5sCV0JAubKHGFx1MrRd+tvxy
# DATA UuIEZBUMRauOXTpk8x+pGpXXDtpxrhv/gScWefuTohCulgUFuTVOMHOQdFaurI1PpsDOdvCXgjRyirHXWi1xbLRaReNNMDG22vxK
# DATA IVZafoL5B3VIDcgkORpyIoBEiCvSYob6SilHkNaz2++QlpPCtkh8YrMsfCOrH9nYWPNFWDdojpN2dmSxsQpwKsMVBb7KnDBoeUax
# DATA Ce1zmIBlOu6bGr/g8MqoOMBeZkxCuYxhMxD9dz7q1lTCMDQo1uQ7+AfeSvStEr5VDOOk4KRq7tJkZnoHp6VkukdYHAALkdOXOM0d
# DATA 6Q5/NKzftt8EUrS8RoX7yGtqyOG09C4fwldpuSxZCp/jnKkASTYWLIH/rfHzd9A1l6t3vUe8g9M10NFB+QUaqATbn4vPBpXVNCDN
# DATA bVTBVE01SEbU+4YeVjNraTn5osnTrNNGqv3NwlQ1XejwM9/k8LNlAMAn6i6B35QpQCn5NfW0xC4B875YtBbaPVotpIBWC5hKqxUH
# DATA XE+J3aR6SarMHN/rns/OywFmhK6D/joGN6P48t/wKP+ETu+cBiHLCgl25TejgMmUVc4lMoxyjiJMqw0n+pcvfgONQGVkUIVD/o9Q
# DATA O7RfiQQlPufeQGIkbPojfPcDtOShDCdkAhTpSpF47QNKtAS68n80coZjzz4F2kVbFrYJCLRw26xBeAY5DRikeE4pkQrLfx0BXNcZ
# DATA /4UX1WuHf8+O/1peurN8x83/vbKy8vo38V//sfFfuxrmHRN1dMeEwEHafS/+K3lTHE6CWR72JpCKSzo5sLSX5IsB81HjZfbEFvsn
# DATA hJHirx4RhtkX/+Ljw+YyI2Mfw3GdGotf67ZUYreS4bxnSk0lywue5eUeAFb0JudkwK1akM92jHshPliKKz8eggM9RE/DReY96dNO
# DATA Hu2mWjE2HIqk3bVY1MhGVpx8o7qy2lS40kfDMSCoahggDELXHq2U1s2AQ1D4qp61KYml+EkvZQKQmhlhGNdgt35/c29/993Yxncy
# DATA kZ2o3pP+8LAQ35TYrpZnsvQICTQ8T+OGx4AlqNnB47I9SDaJWp3AAudJm3sf2l/f3t3wEzJDTZlQtGrNfEdMcpcPLJ0BjbugxgGP
# DATA tCuNdLJXzwMTGhRljYgQH3PXpJkdUobJhmaD7nojDWYUJ1fgJ+3H3XLQHkpwHVAQgPZ5iwU7+EiwJ8gT1EQ7N2z/9oDwuuAqc5Fn
# DATA jFpgf6mBZl8FODfEoPcThJAysF6RgiEQACozJH0sauYtsgmX7BQWiiW9EoaxNGl6f3sb4CvfRaLes92iqA4Zt8vXURuDDI/QdqeM
# DATA PubaxXp4HJEPKen9z9A2wNxbhqGIC1/3aftIUqxMWkds2AEEz9oIiuhbjnMZsiPzeYi3cZjhhdF2+i6xwUKN0gHq0M3PhLBO6451
# DATA mZK8gZX2sJeM6q0d5TVruhSUjA0XFy88/oUvB6MzDKV/r5MY1gvLqJBiwZDxD0U7QGEgKDmh1Bt3ZThzII99u3wMQcPPlldKd1cv
# DATA 4rBjItSUl4Wvb2/tr21u1XcBs7O+tb9tHySKkOcxotyEDpALv5ge0tPpC76Yj+ETwnbTC7CYwvEwGLQ3XMwsGNKPq1iRGU3ME1Jy
# DATA 4UfForyBzMriWka8RYqVQ5+OcwTLBMJiwEufJtRQocg4AoNQtT7KWIpcMT5BeCCjygrkthPE4MclNVR1TTOG0zEcBBQiUg9SzAH0
# DATA bM4798g/j8i1TAWMxyE0ueAY2YkxxeN5IQRngx4m7AUAf1jMTy6CwIJ60wZU/mHLj5kyxYlNDuBY+zlUstF4ODWeOGxUFprgKCUa
# DATA aYMMDjexHR5qSrRi0MmaZiplHF4q0VQDpne0KUgHzLMDQCZJ1tBTxWuUcR3gMqftYVKRuVDjgakE9iEIMS8LS97tSaGYhZWYN2VK
# DATA IZQzxYw1pZkh33t47JVfXlpaKhaz4ROzJ2j7B+IICedKDnn/5shNXMwJ8k7MrmHLgU3L1ZDDdIVAgA5hF66UQVUszEyWnEs9G5Jh
# DATA FhYe1O+vrZNsSWnO977i8y/vESgxFNjegYG6KKZaQAo8lJTscjqza47Typ8JCRA8HY3wsjyjE2k9pa2Q2kMbsHZmT+cNNy0qLIqT
# DATA rqGsaY27QuyDu4J0jahKd0TpNJHtgVf0pXuNF6D8w2ZAFKQH/ju+Y8rGi9FeYE7GMzOrLe3aYcAhZGSqyxHhrBRYLdOYR5jRUqLg
# DATA 8GYNL2OGYRieOmlp0XIg8LioTDkFaQ2mo4OcVKpiO9Sp6CfKCRRQR1oeVZR7XL3sBeUrvpxc5WJy3ZcSNxT+WPvrWMK8sVHIZ830
# DATA 6dnsGBhWacBPgSkSVeXAGLDJWX97xelFGJ5HywK+g86s7qk9QC33OiYel/61mC9SPcjj8/meXSEi3eSgjmISDwt7f6bI+DDHzqbM
# DATA 05VZNw7vtjHHTSP/LcPy8274+WjmvH34Nw+YU+Orw88orwDdJsKA21e5Shje4UrLOC7MvFw4984cV4uXvFZc6UqR9zqR8ypxfdeI
# DATA zMvBNdwx5r9fpPj9afJYyHkTyX8LCaCEmEgS+sqB+S9c3bR25BI/ClaaJriD71u3k6wrcQxVmTPkyovrhbAoqemVXdaoFiSfdV2R
# DATA TMXa+iG1JLjq7pvSmtZM5ZL7HJwRlk+kPxTmH80SL5CaHm7e313b39zeau1tP9pdr8dWoK30TuLwoxFB3GimLtZWl6dH7nqZ3H4E
# DATA aTYIFsoyWuLpBpVrPTqXtM2C/NCj9FdqObh2ygTgdlLp3x5u7j1c219/x7cggm6d2xd8GYmbDhjpckWrQ4iw+VfffVAylh7aqHmQ
# DATA LNCCvCeiqx1bX2TbqANtadOMhXXkZ3Sjl8zU6CmC0ApKQbhKeYRWutVu2PQ0Y9VJeZnoHAbuWKqejONYoLLrnLkbIHEbGZHru/WN
# DATA OB23NM+lyUXCyTNre/Xd72+qXfgqChRJJM5/NHuVCRlKWr7oNE8gDk5MQXQ4Hj5JUHk9mk6SyoIn2TQCkUs3Qxun6aWTDGlYZ2em
# DATA voIJ3xUIUs4qqYURD2TOPAZobgmZHIiAtoSPtJoG4mFcNPVIciLb6ox7Dd5P2FMWrOR3gmwxNwDnCljwJZU0XBFjkmtOzljXtR5A
# DATA 8+hL0zweuK+Y1jmLItce3tu8/2j70R4tyf7a7v36fjxfjkBj7DpR4JIMhPd4l5NrCwUHqiLGEL1qIERPeQJoKxI/wrvfhfKRmYIg
# DATA LEQBbm8wPTtU6gy0WCMfiRgYjTHYoPU3FayIRAQfdceAo5AgphAijuGmxCg20BgpszV4HGG2bSWSYw+47dxaif8kygjLEngd2ghj
# DATA W3l2RaMxZvK5AsJghkxQtoqQVSWg9uRoZJSCVTuEfJmDEw3buyOWT9y/cW/B4kKPuBB0ij8mDB1sGeZEYyVdALy/dKczwCmhRRMC
# DATA lLOLNCXgZ+/4uIvqmc0dXfsZBFwCWGfUxn5Woi08IYQ4B3TcHhjuipAjtAtwhUEm4ciQzv7W2hdve89ExTM0EOkNzFIfSIHUul0w
# DATA F+Ez0hE6jB/Rw7OmSvqigy5m9tB4NZWHcQXPlM8j6wSUw6Oz+XStXqgTJr3zA8/SrvkzAamUDmC21uPiegToV6N9wSfVgsAGIycf
# DATA yVfl8sF59biLrHecnPZGgFg7ILgjedHqMP6kZ1kKnRbmrAbPDF0gdHLkxPryjQeBDO8QR9GGeN7WZIjUYpBCTjOB3hRXQBpdSMHx
# DATA VLYfNvZUXOuPSv4eTkmfltC+Rn5axpPh2LFVqr68Mqd9ya3KkbM1Ing6yGiKZ2GxmMXrgoIoM0xJ3UXILnwF7zqivADk/ixgfH5o
# DATA w+z4mc3MrBJEwfTYjA6lRwX6Q9lRqVdmrmQ7JimPPzFA9iCfhrxR5O1r+ia+hLinRyHFPOkIZ7jummeUlET8tcwKs3fvcS76CwNN
# DATA UisZ2zanFeSlTG3c6BWi/Alkhi3gdJUynTpdy5D0MPcPV//S413SvTSlUpqF594W8sPMya/WcH01Ll0pfaBXQg1rMUw6R5TQJBvw
# DATA 5Z115EsvUcPZzDNuaCgGi1htlBiuJ4g9Y0i43kuoWjOcPNORFTC1ri7Ij8FDRGY+tkfPZ06wR7NPnpn+JLm8SPQoS6pD8XTQftzu
# DATA 9duHBLISp+mjr+U6ma6mpn5h8kTqYMzB2eLR4XDYN/3T1ZUkoz6KXq7SOBtVccFrOv7rWKvupv4pq1rt/5NK9hcBkFR1i253zhkS
# DATA RoEsr0hMEwBr4Jy7eEScDQW/Gw56R5iVm8sTZNcpAFp6hb6jqgiBaIW3y9xbxfbzt2+Hjmf/bhcNvPp3f8MUtbQx1qWBkGzkCu/9
# DATA jJ0JtTloJUFo/JQhWfX4/bD3fUY3bOSOLHassUAlFEamenVt413lI8SnqqXAVuHkWmetI8y1cIc4Bya8dtd4JLlZfyiu0/n11ds7
# DATA dbKG2GrrfHp2jfZg9Vj2NqVHFLCcJZkA6oMtnDgSSdNuEIPwqT2JDIGNYgXisEfxZnlpSSFOHA37w3GgWtNObJBcVl9VLxisQqFb
# DATA BPooF0zqfIq+qOXP5is1XnFT0JJcSVKVCrowT2lD1TcRNxbS9IEGT66uAjdFo+0EQlEAXbE3EeVYHQhQVGBC7I5A44OZS6Wyb5Z8
# DATA 8BeLAWtDv2oM0xCqq2lUCVy5ZOGZdhY2c4C2YG9z676Eb0XNvdL3maTI6q5tjGMEy1Wn3QcjEYufYBpERElcJw5rSSqR1OpOTtsT
# DATA Q68AS881YswoUAGpJE5AFYZ6hsmTYVkShM7oKG0tbZkMB0miwriWnc45QjWn6grgrrQui5GoInrVIoizGoBgit9iKa/SClhDolA2
# DATA dSm3gwsNEYCOm67KcJ8gP3/mWba5RdtVBt2bZC8D4YTWb1oVQNvGEZvMK7XYT7TRau4lVFwNo2cHA9rNmJ2X58S7T1ZvLy0vHQwu
# DATA zKzjZ0NxKaXkSjTYBg+rSV15LMj/zJo73JCguOcERaavbAmz9bErL1UAyC18IoKONU5NQMTlGYQG3yBQQJ4wu1Ykd653sTs5WsRy
# DATA i5pASEUH5EBDLJopYhTV6M/gukLDspdQwx9jMLHgXTWZBhgal+ui2a2qUS75tRCZpgTe6VI45wIa+QbsGG2dUk4yBtke+S0TmXWh
# DATA hqRF6c4vik6WLH7TusxgbqT2mfSGMhlXIHt3Cgd7Z22vtVHfqW9t1Lf2JT+T2pwckNFpGeopN70RNVgOox2Hs9TPgVWs7qpzwBC7
# DATA cMNNHaWKy6WXqmpof+t8jEKOsGm7z+hYdJwDNqTg3kNx5xQXuDfZY0mekpGYIdNf/VU7g0fEEkR0BpnKSLmSwDVAMPL2IDImEc9h
# DATA rTRWfAJ63cQb4LFymmoYeYjMdYBZh2qaqdVIgQZqiQfDeH6EZQ3rk/1a/vKz4ZhT37QBmW3INTp3U0Ny86kBrxDbSw7/7X6LOuBG
# DATA 5BrdKpIFR31XHopOHiVVowq0Twnx1eG9WdXp++ozoIqqGZvL+0wH5UKJi2Jo/1ywPxighnYsWOv/eIjbVBLJDXmr2THmEnSgTgoG
# DATA elEY1MvBxU3ZHRmkLHFzMWlorDJ4d1vsqOUi96l1ULEa5PnVaU+6HhEGuxPyJzP5rgY85Fo9Y5y36EEttj/9fD++6R2Fc9ZD6avw
# DATA +oAh436FfHLnoHgz3VqA+ou5DI+79Yfb4u6OWoX17a23N3cf1h3wDXtzVx3Xcdrv9hltv+EoQY/DclDIOxyzVXpIGU1rKyv5Vdo2
# DATA Oc1lJgSF2yP1Morf0hAun3LuzJNuSh/JuJ6zKaNzmjUU0wFAjfKS5RQzE6s40+f5M6dsjWCsrMoaawktABrp3KdiIReP2+pBMTWu
# DATA lmsMkJLfd8heC7IEErZJ4cbPYBDyhdxmcNZB75FFzP5Bro8q9jpNw0o1zsiSwZVM4AoCS1EImqjllueA1Bezej+AqwpBO8RAw9x8
# DATA Ft5qcC+bLGSeqZixv135Yo5WrHl06nEBglNEk0ATRqnpgC7aXuwGXWZs9AIOJPIMXsFIqsxR8kg53wRaHRwbdbrPVTgSY6Zia35o
# DATA 3MyQDBM2NxsyF2bShck1Qwk01SuLCOgSOzmdTuXRb3DKqpf2SzHGqnzbhkZKA+PQEnFOadz2mnLlckWiL4kAZvr8+6J60W6HFU0m
# DATA nrz0epfVGHEAIYQdBXlllTGVFlpeN11DKVuUGXWctpYl5tRaobzTThJ2HJUEwWCBeOE5Et9hpsV31OcgnuCRNA4kYhl0Nm2lTs7w
# DATA T/Ziaj2PnFx+GcV5F9Z1zZbZttjmagV35NsVMv47Ml2ZRbch+jt2Q0HIcWzwWNOJdcTwL9Y8wDOKCIP4q6T30270t9HdO3du353H
# DATA G72+9X1DFtJOqeDJ0QNFdL8wjn8UCAOvFYzQgHLz1kEl+3vxW5TRJEtfB7EklYceYpJy2KxZDpvmMjkOmvbhRRnTiK5lPrD1R3v7
# DATA rb1H9/bWdzd3MERot/5or85jA3UIVS0Yx8FAWfReLhyG7J5OCIwZz85xSZbMbhcvaqlYPvLTO/+nNdPkUC3SMoZz0QXtKlk2doaY
# DATA 0ECa5gUmc6Kt3YmWCsNE7waMF2UMF11IdKgde/u6Pn8U/PpyUdT5bpkpAXIpc+MjcnBnGrIjzQZ3oOlAUNo7wQqDyomkMWMk4o68
# DATA VV/njfxfH23uurfltD54zgewNJ08YB22vn/urIX0WjBnYabApyW/m8/EVauq+owXr0AiLfvGmIIeEszhcnGRkVMtdVEhmXOOjeM5
# DATA j8nJEgJHdzxpMa9tMWNN/MhkYhell0g26Fpz0ifeMw+4zObCf9k/EhpMQE0jF4/yEHCdyeR8PKKJ+D7VhkQfwIb3k1YH3uPNsrH9
# DATA gy2x8TfqrXsPtte/V98QsyVOOhDWsVbwnwfTMX5ZcOk8lNtT/56W3TOFYny60Gn15OHuvhcompnCj45BXZgPgmJ6hri5PAFRGjN3
# DATA M01QseQORXXTSDHHB+xVcgam1R7KHEk3Wx4U2k/zJZrKY8/7C7LhZe/uHJv4q7BqXd1KNbc9LMuq9RVlJXwVzmLKeJp0xSqKD/3z
# DATA N/HSZ4QTyWiYpAvx2fTrsN+H9iJyKKgs/Ke3+YQsWtdnS7x+6+AVrZPXY0u0jv9rt335R+/Nm4VnsWsKk0jZs04nZJm+UKOvXOCc
# DATA Mcuilj9b5dVtb1ewK2Rayr7yPF5Bp8hZiSdNp8j57Ffz28VexlyT22jhZ9XLUL/7IRW+AcGyl9m/ZRnguHJlWMN68r+eZiyca8JT
# DATA TIwGnPxLGM+uZkaSmQK5FSfjcmbeveuwD101J983tqUM29LXnbAwldGZ+QqJrqZjW8PoCPo69i8FxZNKpeL3cPiF9A5xtZQFt7mi
# DATA jj803M5DtgP/RoJgEEpHSi6xNXJKGT49r8US2CSejVySE66EcSlCmBQL13VnzDX1HBJpGTJsGJkcUcfAiO15qLQHR6fD8Wwnzo3N
# DATA 3fo6IFigD0n94c7+uzqOsifhAeawZVhWGSXVSUgJYzBC5EeAuKIByortvESf0VYCTrsqRkaRjvLBzRcKs7v9Q6NSIkkjvF3GKocD
# DATA h+2+1LRXuxypW1/aQLcfrm16qkq0W+dHcCVNeq8/oXtSH2Kna6KCCuNJy4snryJaNeSKyjhftKgZS8TAo/4tjPzMsTv95Lp7kbly
# DATA En1BrNzfCepo1X+4ube/F3tbkVQ3zGrSVS/E/iy9S+/YGr5P5abH75qOqRl3mSdG7fHRae9xl2+2XBe63UbDwVH3TZmA3lCnvRpN
# DATA Bwic0NUt9iBrTHvAcRhdMKZQ4pjDMWx77eTL7aWpZFTH5nSxNqrOpaPx2EI2SILzBNieCR0RqOaqyFouUgWeE3LSFuUVfmo5g+ny
# DATA 2UMvERxXa/ieMRP65aNT8WIB3ytmYIBbqdxEET46tP4+oKivnU4mo+qiBnqv3l6iULdQYVhmuQ0qYw0THNIh+RbqktlvC5DmmR2/
# DATA a0QnVsGzStB8Uga/zFGXgjOFmIrqk2rUsNxBVFNFR/EejxAXSJQ/jpdXXq8sif9brj6DpxcYIuNq6onpwBvPHLAIErfK42E/zb3E
# DATA rWl4ckKBzc/izriH6YjJSFmWOqDhSOoPn8Vn7adlML1DoeWlM9JBPi3zeOPb8YXbAMWcHp12j97DGiZi7mCo8frDDZQuBdUhT8X/
# DATA HncBSeEGr7ueDJiFRTS2Cll5keq8UawI7jMojGt/K8PNMSXquDJ8762l6nKxWDlCYIZC0SkhfmLkBFGhkGig63eQyXNgs34geBtw
# DATA KfFgeYWCUceT1qg77g3Bky5eWUrii4u0wxVmvCEXS1zjZgJ7wNWOPtoW6mcyyN1zIqJl8deZouN11/g4cPvGj2WwBEMwqNTZltqE
# DATA 7M/WG8/UG6IXF+ot6BJkz4HF0v6GPASuQHfNlS3SlLXWRtJxVVLMvlrcWdEboGFgl5FnFhOgh9WVyvJy5dtCRBn1Bt04B1NQBk+Y
# DATA nfvbG/V7j+5D4TMxfT24t02ORrWlGGdR8oP4jaXqG8jwVldvV8X/jI+L084IqVhGxIX4jZ4m9AmrhiLTquOhkinLEAZbXYT/6mc0
# DATA M9VF1gNb3us0Z7ILNFO6JkkWZj347GIWTyZhqiyFKXFZcNX7X437ncO9bP/iKoKpFHxKcUzYbhSAvy6B4RUtyAr6cPESMD2pHoGm
# DATA Ri1TGZqq98+hQe3M1ijIy5mt2wwqonLbxC7cyCZCFrUh5RjtGZOXV/mkHycIKiST+lbWxidT2K07+EtBQt+BwqDVEqvXahWNNyuC
# DATA vlttfqUQqwh3oFlCXa41YqVPL2sYaAJpQff+mKB8JnzpYU2Gtr9Mx13Fl8vTcZ9/4dtAGYDJ8QQDsUqd3cqfEq8qgl4YPgJvkmUO
# DATA WkXmNU26ZeA7+hvVRLKRi3kgj8IQZkMzY2bKZSBfURqicGs7qAKTDjCGdGk62dsORDFK9IgcmJpw15oiez70iOVYe2d2GlKq6inW
# DATA yVYVGhwZUEywh/AAQQzVrsfilwRN+lgW/0DpRCNOwbeKDaYQpBQXZQK91jrTs1FSCAKMY72k4cCPBp45fjf5ZHeQCPJqtZOjXo8h
# DATA plmW72f1sBtbil80umNhUrKJFUBXMP2cHHMxePoavJzkvdQ0YtUipwclW9sFvpiouXL7U1RroV51LHh66iVQ/Kwp5vsCflYWOnop
# DATA 1WkyMKgZa4HbOoM6JACY6u1VFtzlGRntueDN7iwZ+jaab1aOXKFXBtvK6JCBF+z2BR5evWHNIU0Ak7AHes5Z4G8GYWb2Q3J3d/RS
# DATA dz1fq8amQSWs2xXDl1mpsoyJBI1HjPfVAP2zkA5FYt044RwYavHs4cpD0ciczAp/b2HRabOTdyNmN6sP4Koj+oLpIrvp+RnRrK5Y
# DATA J74Hoq+coVO6VUzfJ+ReSantIabN8qMMHrbFiyvsHX08+8BJnl3CH4WaTmmiaCw1sxs0RIC0u6VB7tJv/jpWS4tf7lA1qlHaOsma
# DATA TUu5RNjKJjmNuSVEXdGxFpqNWi3sUqsF+7DV4h7BGie9k8EUgRUL8LHdr+xt3t+v7z4sRfr7O492zETz9Jz+FKiCUsSpWG62xE3s
# DATA XOtafP8Xkr0Xruz8SeLC3nkiaLUOrWhXTtCwDB93R+Puce9phv+nDdVrpelVoIa5EmMGuieuwglmRHfRntOlGtGjy3+OLv/84meX
# DATA n1z+/vIL8d8/Ri8+ePGhePBcfP30xf+4/CSC5y8+FMUuv7z8+PKzy89f/PrFP4qi8PtvosvP4Jfn+PLnl59Wosv/V5R5Lqr79MWH
# DATA 8Pbzy4+h/hcfWOUi+H9o+NPLjy6fi5JfvPglNP7fRZE/Xn4ere1slsXTL0Vd0NLzN6FfP3/xT1CReP6R+Pxr8e256IHT4efYYVH/
# DATA 5R8u/4QvYwUV95ZNOty19fX63l7r7bXNBzwh/ybq+lJ06hPx9zOoLde4udE/48t/FOWp0cis7sWvcEbe2d/f2SvreSlFoviXOIqf
# DATA iyq/4M+/Es/ptQ9Eg78Oz95zmL3InChnOl78Ug7gz+LrB6IULNG/iImjYtDZz1T3rTl78UtvztBlvfW2mKvWQ4jtuQcGo83vr+3X
# DATA cer+v5TFwwGKfv8evspl/wJmQDwEynsO4yUrCw4OOoGPjEEu3V1aEl3/f2S1csbx+3PRcTFir8PSIKk7jh11SPTLy9+++KVYW6LB
# DATA ecgywu7hpOFk/ol79Vsc7yfi4/Ld6Hu9e6kd0/EBgX6lbZ3fig9/gH7+XJT7tIS/YvOfA2F+Kr8/52lEAqxGoN9Oqovsc9h92j4b
# DATA 9dEb0OscUih3zWIW/xe1IHolSPV3QDx2z7CxT8Rs/hwb/kAUxrrEuvGrn/Nyff7iV0DpbgVIo3/Gkfzq8g+imj/iTLSnk6HZy4t0
# DATA pizZILpQaQ4t5IfLfxU1wzI9F1ziU49xBHYKL+YfkAJhJ/4iY1uLj/8zuvy9WJOfIW1/jivxmSj1hSCfTy9/h79Q278Gdibq+gyX
# DATA V1KZ4Gq/FFWKLsCv4jdBlB9W4ND4m2/+/eX9m/SFDHT+1baxJP7dXV3Fv+Kf83dlZXX5rnzGz19fXrn7N9HS1zEBU1C9iSb/D13/
# DATA GzdurHfHEwrF7kbspARSOOeV1cZv0i12n0S70hInHb0oTAKDtntneJ+V2mD5nSoiXZ58Bvcn+XmYLGAcEVhz+r3DiB/D5UIWGavK
# DATA tEipnpyrj4KFjuB+sUAVsnQsK6S7dMkybLXoYVKK8EbDSm5xFRgkSb9wEy4GJQQ55bDc43avD/c2ZtK1WEginwCPFLzuZ8gPJS/c
# DATA qYuLAHBewXM/ffHfmdsCq2ZeyfIYCAt4cHwJBcXJSCKbJcN9isxWNPEhVCVKfYZH+/PYRaY3BG4x+EIj5pGAHyKMBRI5Qmq0GgxJ
# DATA XNbaowmMZjidwEOyOCpU6zuG2wviiJNd4GjYycoi58xQAEm7QhhX0plRU2Br1O6NC6fDZMJwHvqnEiUPMpcuqcXKH5C8r+SbbG8R
# DATA b4NvWu8xRQjhZdWossjqGlGxgZiP9znrVTvGHpzYjhAvUZzMI4qaxO/xweBgfLAUz1TR0oUFBR8gEj6ipXwpRIoIhTkQHkGcZvFR
# DATA yB54X/j0xT8AMYCA+RG+IqjEzzM9MpAkYFQ+BMDy0spqdBP/zOzwv/u0x6IBU7DqPIggsvNibGUpdqIk96kpWgqZ4xcgXEYPe/dU
# DATA qr/dbruDnlBRMnTZESx99ydTcI8B53BwoZ0mjFkrUYzB9gE0VFEE0CJCF2uMn8CLUzwl1cThOSj8i2qhracUzMJ8IH56Z+nbaIwb
# DATA DMHPAT6hb0Z3gCaVN+6uooMNMgrVrBzVtqhlb++BjDZJog5mrEJM016CmATgKzRh3Pw3xTYBNZFYyMFPu+OhzGpAwSVcnnasSlh1
# DATA GHeG3YTwDcxtE0tHyJkjgb0jvunNZ48lZ7CxicrjccogGYHE+DGwRaAiRzb/HewFoC260T3Pdt28jvoVH4B5wF0eOCsKFhfSc4a2
# DATA EOs3GbRr23uuc61efp3mWCv7Dgz3IJDw6Z4JV92P4JQyZlRwA/HkOV6Bnnt3kxyc8mvpBSeUIlki6RMJgPgABkFLfuDvdET+VBq4
# DATA Xo1gnSQMQxIdDien0e7eGm7Y+vrG3tqb4oDiFDln4CKIv54NO9N+DzFzDHY1mh72e0eAaOwRgfhJsDGLHkL8hplZoKaRfF38JOlp
# DATA 1IZUJ2T+TZKqrFPyS+1wbHTulZrTSOau/DdPF6HPDTgOxDJ8KWSfD1HY+VDqxlBhFxJ6Xvxc+mGCuTY4UXq3oGW9Q14CzlxVOl0Q
# DATA ZApeKiNRVwWLwSK3JsNWIgoOOkkBG5TJwWqUHGy5CaknJWFUBsMnBUkblenkqFiBb6IXZ6PCDN6F8t5nEerd/kizwFf8kOAHd/V/
# DATA gtv6F6TefP7iH1El8cGL39hZkAJnoAoiGZ3PFrgMy1ea7KWP1auJcbycXTBlSQwRJ6hjMYY6EoWHZBTOjeB0+b9o6lBk+h12KnFk
# DATA L+QoSvYyhCyl6hET/IGg4c9RK/LH2Ot6wCc45AVsvOD5AcOcAV0XYsiRdXQqTpzKqHtG9qPeY0jYCV9ZQOl3dD4q0/0DazGsJ5SH
# DATA Ura6CD9bsCdz5Sm+/P9R2fUJHq6fWIIeCIC2PGuKhO6citf/hJcbNasoJxryrBigREgfWfIZ9dqPGg6YTWx8QBAgxQT9VOx5nCTi
# DATA DM6Y25PhWe+I23InTtVj2ULY/JG/WTE0N+w0a5UMxEKsK0mJmhvJQDbOYmWTXnooqTfskTNONwrNLow+SbK8TIYkE58SqiAkReIL
# DATA utgnoO8cwR6vYfQduc4jDPFx72ktrkz6STkOrCbCJQ+TynEHOH/BbCR+chijYUmw9G77zM2aBc/YcOkNzChx3J8mp04YILSXnA+O
# DATA CrKMGMNgWDCiuYeJ8smnRccgd9qXEKnYN4aA3A0lxtS1Yh6tYPOSwll3cjrslBgHwUHgM1OUUwErukxmIjduhPDEvxTevf3GauBn
# DATA 4GfRf4mWhkuvv57FYze29sw+VwUvEEf575Wxw7j6ATfd3NpUjCNCG4G0lSBbuCvuVA7mmKlKqhDSCrsaakgxiaFmvkqsA076wUkh
# DATA bnQGSfNgEN/CYRreGXK9un3MSA1JMJTbqnhH+eh1x2e9CYXeF57BL62j/nDaOe63waQ/6pHVO0bAAFo38kJQhTjhD717cjSk1/gt
# DATA tXQpr8oUENRPSjjhdqJ7xkmOAp0DMdBIRGGOxqhWyUNGSyD5qdJGsu3H6I4iZhRYHH8Z8xeVv4MqqWDCiVn5JS7/GYhDGW6JisRx
# DATA 8eIfSID/HA29eP78lg0gX/CFTtBgWanPnpMlE4rEDjKcCfcnx8rwPLlFin9Bkv7k8g+iMbBYfaANcD/HA8/YDFb7zO6uEkJksV2q
# DATA DUJ0Kz8e9gaF4/jZexdgP38MXvrkilKypl9m96ggrCLm3mVeA87mhtSGFFSKJNvJIQiGlHA2FYMVzHZ+xFaMAFAjMeg4NqAhK7cO
# DATA ys1b39VPKiZ4ZPPZSgkSh2Jts8WXNJUtbRrN008FZ0D/5pgDJKi38S38eyvGWAikejkQM00srnY/0eig9pmrK/eKy4+Lj9vjxX7v
# DATA UKcCXhSPFy25MK2QISvKPEGKi1LTt+RK3cIAkPiWeO1W7MeB2GFkRt4hV9thjE3UnJA6Or/2xPERi27VkKXcAi5G1I3VFvN2tzwz
# DATA cZLhxGTeNcwgGekWT3sEbnNjmepHbASsXafoC5CwzqPSPjrrlhtEvM2GQjwFqCCucDavcYhWcB10efgT3BM/RGb3J4vZcZ9ILKDO
# DATA +vHlWqONJTI12nNsJsUD0fr8MV5RP43W1h/Wlbo3QaO3OMxG3SNxQRSLSDqTp92jPUxq85PpEPwbI9CZdNDX8WhCupnktNvvy99J
# DATA fyIEwfaITjEciI6RPDgAGjoQ/2IjcvIGPbxhPnsNnr32GvfQoA9KTsUd5r9xcVHSwq1YBhHaCVLjxqNBbyJkjQ0jEmK3axvS9h/s
# DATA mXfkg8HasZBlahzxVR6CiNhlD7uIw6W5tYPBD9pwWgTLIm+yOsMhOaI/+xBIIISk5HQoyj162E7eqy0J6e5goGa/dkMwOprTW/GN
# DATA A1AS8UF1d3X1ChOEmyfX9MiJMSZF7Csxae0+jKmxDzWJt7YH620hh3fa49rNsvi/aOl2aflOdWmpCnzKGvquICxxbv6029no9tvn
# DATA e92j2u27UGoHlPIJXAZqE3HGYv2bZNls0ux2O/fOa9j5RE2sMxeB0JgrRcXkCoiRWBIUyTJClZ4pZyigA4y/AHwTUu9NTlWs5lhK
# DATA soavasMI5TC10uIr6w0tX1Y61TGQhTK9WWEiCUMFqqgx+IiDNnNdjPwokFvKGuf/KGVaDp6syczKfkmL80/HOCnuW6C0GoVDSxx3
# DATA VDXhhhuzq+1qV6R1uV2x9F3tCmq82nYkN/TJ9IH13JVH55bTtFTVzW7GdFWfr02DhIymjRtouyKFQVEz30LbFVOEDlfshKeSoGmO
# DATA hEVNs/4rD4PIu2ol5oV5U4e2+EgnYchRmMEkDWhrcnGuEKyif1dMIRned7Yk+mr0vW53hJZKiV8UyaMYb9yQ03tw1J8C2nkEnhmH
# DATA w0mcRH1AI+ALSVLxs6Q34klfBpHytqwak2ntZgr25EGZxvCKFgqKvOWtsrAvzTJ2ukw6CHiaLBDKsLKJBF0jCfOknwTyubP8An5K
# DATA BNhmjARlF+tX6HMI4ykos5B54csX/0DXxxf/kxwz8IKJxnm4YIqT2UkBRG7oosmG1Zlm8U3zJ+hJM4cb+Qzv7rB7NRzdnqe1pRi5
# DATA kvc1WN9/TIAlmMCVVWQkkomXH/fgumLwA51yUCKQdKP+8KTiuOzHl/9qOLaIGa2KC5Th14iQfDr3aJf6rkfOut3YdIlhh0V0sdnc
# DATA 2ixphwrx/2xuh4hdGEjNSKWW7nS5/H+ii+L0+EnrZNoed75CL8Bs/7/llTt3V2z/v+Wl28tL3/j/fU3+f/tdsG23x70+AD4kYGiB
# DATA vKGMQ/To7R8IKRaz6fJxVCL9e29ASWfBEjGmBNPnWS6Ax0eDSX8Of7/kdDrpqRcoXmY+D0D+DthFUsGFDjsU4TXDb47c/sLeceLw
# DATA dxzlVu9ke110B49rz27eHCYySYA4Xx+st9YeoMv8uqHwnelnt0sejcY5Bj5iH5NV88UHcNvWERCfSpsbhmOI//4GHopXxLK+GQX4
# DATA 6bEQup4ATtXlR+Ajg/EEP3/x63imD5+Ys5ZxHMp8IBKC8LSHZkpjknfQdmOha9lIv2y9hjcrT9qCQcvJvrO6lAdQk96cgLJ6AD0q
# DATA picUCDSyvOTB7Bud36dS9acjG61OV/Zer993gSR1K1nmNNuQRrdMrWCSdpxU7bRPH9n6aTDFovX1Q9ShAzl8rgKEBJloC/dLWPLE
# DATA MRO05IFRjczfZv044nzWvr8uY9+4ezgcTlqSnRbEtJVYRXY0EdcjscmERDPsC0mmxioXT/VbhrmWNYAENB30JrVUBY33IuLDalWW
# DATA pjxq91po7zPLDyMnBXL7udwrztrj91CzTi8R6guBZcSsedxHtDwx3WV08Prx8FBscDFowOYbDZ+Il/rDJIHp6/fe60pFpbiLTcbt
# DATA QdKDYw8vlq7mUcziy6sdmRPA0pXSVGS4ULgJndNbdEPMmtQhQn+UqtBUiEWQp6LTo6ysk9M6+lHUZHoPmsEipbU6GKTqDe0aTc0h
# DATA gMrxrIhKbkScM1eche3DftfQMu4Mk0ltcZqMFw97g8XxWVQ+jrxuWM2kqegQEao8hQuQoaYztJXoEW9sqJhSqAuyh6u+VIl5pajL
# DATA Me2lCuY5t9aJeglpI1Bokq1Kfx4+yijIt8rEOYMVoFDe7cgDshRR0LLoGochdMX0iXs4f3ty2js6rZHMVMEvJSmVmYnDxOuELIjZ
# DATA p0ga4qMUaxM/yk8Awmif6YQTfPxEFMIWCrH4YpsZxAPvBOcK7aOeHZprNNfI5yRSTtP3x8MfKujKl8BxQIlIpgnkFacptywUGe1y
# DATA PzNqDNQX4m3/HhKp2PHpS45G/ph9pARPe1NKz0Y43p8pFvjyC55DaQtR08sPymKOrCKCKN1C4pG9ErIy1pCoUjOGxRGODteWjtIf
# DATA 4bBItFQPwXHTDSymuVCOH/5AOr2kPT5rAf8FDwomVSQ6+wwshg5BhqwWmzFCTVvg6AtilzLrXxM8RtYvU8mBbAE6N1BhSCG4Eq1F
# DATA IMcJDiZRUseAuop+vKCq6Ec9dsA3WEbHhbw9Gvb7DLBULuNpjH0j3l4uC/ZDNFdDXEjN6MRveMJAWpGRoJ7z2trR0XTcPkLbxTJo
# DATA y2jj6GzkklM1i8HUGXKnGS/AQhhvzNo/nmxjaDSxs+Ledybm68lpd8Bg8xw81u71Dc1luDN2702TagaXyLmL00heb1t0C2cv5J+J
# DATA zfsphL9+ZNP25SdvRuSfhD7Nf5QW2FQRBvkB/yAffglVgJkUnKLRA9ICo1U7o1C058s8khg7DPcAINQpm85XjtGWE4ks+C7TUgx3
# DATA CHHBrqke7dYB5nqjvpsL/IuroSElFf7aWK42FRaVfFZdboLaFVD24ybpEc3fTZYpa2WWScFiXM1S0zGbzxJ9tdPb88vfooM7UJFv
# DATA Gf9MafmLnhtfvCiW3RHQwYeg0h8evefdy8ARHiFMBnyDFN+2W+u79bX96H36srvxg135eWv77e0HD7Z/YEkqhN4vxMbxdARQOBKf
# DATA 5HgMtxfHsRWx8h3wk82tfRP7JBsLxcdDkWkA9ButzftbrtL2e93zw6EQjzZlTwvFbEiWuXoVRmgxZoUN37OvpbBMxpyBAkzcNsXD
# DATA AvynxE8AWKVV/2GGZtqTBTUg2ctbGLzJzACLiZUQgwKO+B+Gs76Zzv++RDSEF/+AETfEK8PaqNg2e5jbyTB8zGfPyAC7CZsczFaV
# DATA 0cG0XWAw7z+hWu2XqTq0wAClRBH/pdkYKFFNuX0CrohfkQkgU/+/vHTn7uptV///+tI38f9fy79XX1EXb8hAPjqfnA4Htxdu3Ljx
# DATA gFO3QyYgohLppFaBfcKp3imNO2Y4QDg4yGswHk5PTlEiVFJzbsPAaTsBg4D6etY+IksBAL+gHgOOHPoR9L6AzLILMcHJ5B3BGvvX
# DATA AS8gREj1GVytJtRsuvEBeIZlbcDGpuO+aKsypt7JNrmzJfgZDo4F1QHiPUYr2uEBsYmDvzDm+QJlJ0eDOtvrW+jqLyQ5I0fCwvqD
# DATA Tbgx4Zr3YYFJ5SIljHhhfXtrXwhi9V3A2trf3X6AxW0xBJSp42E/Xtir735/c71u38EYpA4pRqkRFx5tbe63dre397VsE3IWW9h5
# DATA tAspPCARaUqd5cfLouX9tfv1PQyRQi0GZ3fpDJ8MUJGDkVKUZJJhaCnrRcypPc/5BXDm6A3EUjJobe9Y/nIkyHkgXiguPFz7YevB
# DATA 9v3WvXf3sUkjbF6pbSmF1Hh4IuY64ew4Y7nSgqAAQxHR7EtR97EOjxG7YgfCJ5PT6BBMbGIfiXkYUZmkxNk9pFwqxegEr8ntJxGT
# DATA oYwEhz1G9zeiuBooNVs9yPiID1gZRVduO8GGlUcVPVxg+yjEbF7xRVabGOkEWTvDLhyiPZnFXHZC6h90oTSFjVHfSVcGQvNCi1pw
# DATA TnRSH86hRatOOPJwxex2fM3NI6QbP7vP/d363p4tdjsDphwpcl1RpSDH5eTcHAxBLYYRoPCfQuD+LauxZlhbDVjyAeTzreHkbSAH
# DATA J5rMqOBZjLOE/jmUWQP/ojq121kDjG/RI7hRIyUBkjqCpDOUS2JAyYt98rg3RF2cbKDBtTcVegG8JJiF2FJdTEMDPEgQaiK1IQAc
# DATA SF5NgmDBfKh9oWDjPRHyZaKQCmhNK2BAflrAliCC1noqO1X0R98wRtFsyILg+nTWflpYKuFSlN2x6JlpFr0qK8RZqC81nlH7tZqo
# DATA lV7EbYxrCE5pEKJw8HRpqXzwdPn44Onrx+LDt4+bnDINyxbFHXRlqblgD4IXBvpdCDy9FTWexW29jlgTwOgTE6GC4jv+vWgWG+WV
# DATA 1arbBmchXKMs86KihVDmPsxpyO+EfFqpFpe7kX9X1WE4Pi+wHeOxnKepDad6De6X2RvU4XnGRrVvGOpOYXpYSW+qYnofwzsdyVY8
# DATA d6jY2U9KezHqdznaSk/Y6BRh0tn7k4vEPMFwylOCbtURm/X6XNWzckO2AfANz2TxfMiKoYnmEjdzLOoI5PaDQ5qrtDal678HWK3E
# DATA 1AXn1m/jbV0+pnlr4LxVm8E0jXoK0B2lwNs9mZ4VVKUNrLCZWbdgDoWZPKLopxpF5wzViVq0VA26fLhrxZnA+mhSBMuL8pnr9JJR
# DATA v30etTGirg25GaIbSxGDDdyouP4H2SRreAV6qWyFqGqQsj48PAKVB8kmzBXkbUKyvhUtyx/WxdQD3+l3BwWa11AGDyTdvQlm1LDK
# DATA cuI6Jn+8YGMTblqn7viI+Nvy0lLgHSIA6txNLLNotuJ2KTGORWPL6MeUfkMyy2qYhTqVdvvtUQIpTnC1xEsWVRaMdo4FOSSn1BDJ
# DATA Q0+ACIM9weOr6I0AIsLPoCO7krqMduUj87j3j5QLwc6P+oIULHnIcLKUymJBLMT4JcJHf3jCTJ89HfjMhZypkKookJFTchVMeeHn
# DATA hMwbXbk5QMd7heAlqtO15EjGNl/6NZYBzXQzKvz+uBNWr/5gd3vrwbtSp2opW+s/XH+QqWz1EAqUKAZ80s+SWXUZqyoPQbnQebgl
# DATA WNFn7lLpxasQXJEMu1SPrQSj5Perf6Hg8QDggCxjJdBNQ0UQM3LUhxTGxx3XD8rgUlq1etzhuH6fLltI3QW6APHdCuI8JjoIlC9H
# DATA JO0U4gbICJRXbzI+xhM8fu3d8mtn5dc6+6+9U33tYfW1vb+PybWvcnJGZzyKEU30SqB7CKTMgm/UFHlJxCqiNp5OjstvQDQqjDyp
# DATA xezmIWUQ7pP0PPKHxWhMTGldY3/aRJOLKtd2dupbGy4ppjpYqekGjSr1tOo6wKfMf8wQ1GQbkrjiSjkNebSUZwf9WMxbs7iBQ5gk
# DATA IO7BlSmbwgwmRnnnJLqVx8rktkidYpycVE7IDPDrnSneIPCTxWeZX2VPjSnO0gxJpYkxOnR30xafa+Ls1j0cNCqPtta+L6Zh7d6D
# DATA epzKgmVf/KWZZfra3TB3gaR7/X0LMe3zORqOJawIBj3Zq3wmeABDIKHfIGBmULmA36DjhFLZa23u7dbvF2QlEmsjNYolxyzqG8B0
# DATA cNSmi4ZZP0N9WIot2yhHvU+63fekQOO9X7bfd4YI6qmarAduGwW7dIBGUw042SOmYGB8UWE4yHGbNUF/xH/BmDxBp7fCIfLsxgpd
# DATA WFSJRhWKjYXU1uEiIABTIXD95noYPCyd1Wf0pjvo8E0GJhmyzRbGcRn+AaMGRIOoeZNB6aPv1d/Fn2LyPNfzfNg96Q0GKRXdq9/f
# DATA 3MpdFaAXUJ/gyEdAD107KN/wR/K0EHLBd/Sv8plDrzxRcWO3vrG2vl/fiIw+NPEMFiUaXC9gOxVZfSGuP4JHJRrTytrz/KsEhPLv
# DATA sZZBi26vDcpjIq/f8yoA1PXJzL1ci57JFilzZ0lxRs7LKr8GUu2xmENZCA2eKh/JSz9olaEpzJ0of6yc9IeHhfimVGo0qndXQV+E
# DATA hVSpYMuJkFC8t2+vaOgwahLET248Q5uAIC62KgHf8VidYWbFd+jKY4jxeKwH+J0x3+BGQmYNrKJhvN4sFq/9ogxzoc8gQxrvdbOm
# DATA JHgghRImX+l4epkjKu3UST2vMo4hxueY9AbT7kIg0MVIYZ3O/3OyT/N2RGipSJsVYM5wLxLc7kcHyc3CW9XuUzCOHSS3im8VGBKm
# DATA 1TTQY5o3i6JgDQpXbha/ZWetBmNN5WGxGtb5aM5K3Od9oJMngtTfR77yPkt57+vAyPcBY+mt97rn78ORCUoyiFl+P2n3J+93EoQO
# DATA gME0lpvY8mbKLMstRoVXmobHG6boPrhxEMfF4Kui46AQwRqK0d/WotVqaoCSw1PpHXdPeYKkt2GoGkQRGYI2o/CM+o/oT/gJfmLu
# DATA HuALxAbwAHK6foGYkTXxtCSRXuhGb+xFOm/gj/Kpp7ZKxiHUlDEofIxLFX7hrd5ZsdCeTk7FFv8pqhIFoTSqtSYR16EggO74fbGQ
# DATA vaMi0NjBHmDSjOODZaNu81B1W4i5DVFZ44bgWW8dHFrEKZ7v1dd36/vv76zt7f1ge3fjfUz38j4fm623xLn5viiwUd/a31x78P7a
# DATA ziY9W3u0/8727ubfr0FapKJbKTemBlNs/OhgfDBo3orj+QYwW6hoHCQHe82bb4lWZ4ky73+rGJdShYOsbhwcds//zhikCQGV9v0w
# DATA tmkgq/4CwPKI15v8V9Rxq1Ju3qwuLsLUJYvfrTZvVelT89Z3vTn8bnbvny4fHjQaS+W3mjcbUXlR/Pe75f8mrUXeexLS6+i0PW4f
# DATA QYA1AvOob2I/YUlQkJoPIT5iEoPcJpiUfhs30+2ViHwcrR9eqUXLK69niaxKoNvg62LEOTsTivpuJxNCcq9E+6ddpbC1VHekqQTP
# DATA EcJqR7eKCsDwsTxoa6nlzU9cheVHytw7Id0wvAGQI7Kz8Eh+vuDLbR8Qeyct5YjSYj+VgrbA75IRPDqbTsD7OHqAryAGfQn6ORDs
# DATA aIIdBu8JchIQX9sTAp6PJu0Tw/Q+GiY9virraE8SeXbrD7fW1iHl1G59Z3tvc397913KCzyZnLUHiwr1pqy669rPUrHRBJ0vOt+B
# DATA NlV38hnFd+sP6mt7dRXtKc167LRS0IqnWCZiEidd5URIJdNDcKldxBYXn+mGLxalZ9AircVbyq2jha4btWeul/6F4QRPOGVJ7Vm8
# DATA dgTnEKhFwIEDAlIAH/XxoMPN30KJtgSZ20W95XU2EFZBIC8fwbM4EKMbPxJUWF474bzYegnMe0R8QW8ajp/svVNQTh5GygwQwsbd
# DATA ZDQcJF3vBsrPSSZauXOXPUngiqnWGo4/URys4rrElRYQZ95GM4GKTaIyjmGVWxdQL69CMWIr4BixGkb1aJ+gUktTcsFpVZTgo599
# DATA RRwyf3zQETxd/gf4ZPvEidYc2212xu1jsLX0EqwPU2t6hUbiRJepqa2SVxk453WAsYAXuhX2xc+YIcmSJN5UU1bCFIjCs2JNijhy
# DATA 8W/xLTE9Zs0zBvH9+u6ekBqU8m2M9+7JVLDuwll7BIiqXJ8EPYdMXholaXBegJeATpdXX1994/bd1dfJkgFPxUmEVV6lLzx31KVb
# DATA UWGpVBT7oLAalXF3UL06bNZyp6lmWmzC166gTzdqwscpgMKs8eMAYdzOgJ17x9rFiCstUXVzTcPePiQiZKpi+d/YvRYif5ho8m9e
# DATA sy2ecKyDp5U9KeaiVFBKIz9/9Ghzg19F8QI/5txZ//VRfW8/vV+JeDQy3VBaMmL+TJw68hsnuVVQwNUZ3m/sABFwAlswcLfFd9tE
# DATA JsacpXvKrxB/tLW39na9tbO2/05s9SifXVMW9qyavlefnjNFSXqyDGhWeobaYxcNS5dPB8QyiERVVUI1lWvJNBpSnxtLTUfpR8Gi
# DATA aJYz04OrN4rE19d2dlp0lUKxOoTxBZ7OtYhGwvBZpj5JKWqssRkhFKCHsFWuP9Kt1uAKcQwIn8/url5ITQNrGPwhSUUAwuRSHiAD
# DATA QJbZCJUGvevtlUwieri5t7e5dV9OAJ/KoKUAzNez9lFl0H3C1Sn431LEXrcl6X5dSU7bQvJAaazTOwHRrxjwHUun+5IQ30npWqXm
# DATA LxwUb1kR0FTB3LhFL48Br5Ah9SUmgiC7GCtk8IYEHAT3QAzV1isHziuIOsaO7IKTMCZgIX487E/PuuAI3LBcBJV3ZANfJ1UUfoLk
# DATA TVRj7zioXCkYWwBLMnOmPE7wQMpICJqIrl+eAzawmLy1KwWK78YtOysP8mpcFFLJSrPYNDQ9ahuK1TsfwcUrPuwNTIhHAoRjZlPU
# DATA gI9Vv0l2r25BnID4HVjVxULIe8H0MoCjoiE70gxFb1r0zk21Hm4/2tqHht9+sLm+H0iGxtU7hjtcPan3kq2GKN0+WiQisNGAnBLU
# DATA u5te0io/RVoC9ZQXYQexT1+V5FLwaUcXQbEqvQ7CEbCTZRXNufPmfeKl44ThspIoRk0sf73wAV8BcLfbafFBigdDZ3o2SgrSHl1M
# DATA RbXggO3CDMxXUBKIKz4QNuQqjgrEX1BvIN06JbqFi4XrAFL4gLdJDxQTJsatCoDh4JeofA9N78bQKLoiNC50BKGIWHzJnB34CXUc
# DATA XqcAvAOaHg7K7JlwMOBnCEtrw/Hmx7oIka6OvFiMOGCjxMHn7tJ6qSM1toAPlVEi/AhDBMl+XWFoxOXyYPhEfODezF3TmGYqtQZ5
# DATA KUCAFCHBgk5+cs4CoyG5GBogAMAFzLM+cKxzlfdU8EI81N6UdAcxne1ONAHsGDpWu21xZON0Kx1QqoipEg+kH5wZaQgsUVPKpi8l
# DATA YEpsTWorwKh0XIaWHk2w10zBTD7jGRfnQNeUG7PENe7Y7ZXoOzVbAKpFq0vfvqswy0+1TYF1o4RjfDBGiB3UB4F7ftws/gXJTTJl
# DATA gy8jKR9N1EhVVUx2q9UTO7bVEl3oH5Nt2YxYFg8r6WSniugrjn7DvOeo5lDkwrZ8R3jjHmHW6Z57RmXtx13ut6easKYlqz5+14lP
# DATA 0CHrpC/t+H1Gg3bN7bVrced88o63e0+GdjH0LAgB4KVNEU5s+I+U3ZxKCdYqexOGn7AIb2t7v7W5JS7iD8AbTDct1URUcyPm7wGY
# DATA Dq+EnhZw6GKCkWpKcAMw78Oz48UU7hw404cyTskLJk4sUY7nA5AZI3YNnk7SPhDJZZH6WzdkS0xJnAFK7Os3RhwMlKKIi9Vlb2UV
# DATA 0o9A8XyuW2F1hzupqbutEENTOD5cGjfMJTz5PBVf9QI4HcteBaZjyw1RbVLDF1HTNfqy+FtdA3k6kbOVPiaOMKotWn7XkBCHHAug
# DATA CseRyXXygH8AFpdvbaDqhhDXMaQrvEK8SqJOOw4IwxzFnE27eAGTAY90wTPij6KyftcMJFgCxePrK0spcSrwDse9YYs1GT/Jvhg1
# DATA QaH79d3dRzv7FmdSXcaRiVoIdlxIUFXVD0AKNxMLmIQnhmImNeDhqnsH2sNOQDUTOwDjswMkw11TAVOWcXHEwSm05hfGceWHVzMT
# DATA PTptD3zuiTpjJABE9iATAiiM20eEiRPkMPJH1JkajDMtmCtLrtvZAAeBe4/23vX8P89DgVTkPewPswKIl6dCfOv9tGvuQBp3MbQY
# DATA oVo28E+aS2f6QAxXZ/LpJB9lc9O3yNmQloM4s6IldcjNe7LpUFUVXCzvFxJlybhyCJn9ZNzudHOc7ekcHhlOkFOJoaESwpx/GqiQ
# DATA KIZPWp1egrhlFtSSNxAIIZT9RHYBDRJpnbUHoroO2byQWGeOY2ftfr31cPP+LrqY4HA2dy2ekLoH4GvKDqCfvlL6Z2/y3Cfn7M1j
# DATA qANDMdwp8Tn+2VvLOHuDL2uWiQe3+pru1TW3yOEwCNn+7IFd4cCyK3BOre9knFpzrX/+E0M5srnyFx0UEFBHYfZ6Haom6zEWt6qF
# DATA ba2v07NixiIac+Lq3ew9GYjYdvJrpFJsiiqFsBgzkQpZp1ZGmDcAAzQADE1ojhNLyg5rIcV7CsRQq7aoQvUDoy89bD8FJRjQABRw
# DATA 1XP40j1Q/qBSLrU9BqmDU0WLfSWWTiFTVnfM7cODXieWjFY8AtFBnSeWdsly9AgRW+GKWFUW4c0QzMR1cXe/pSKIWF6q+aFOC2F3
# DATA T3Wy5BTVAwXHcZlvPuXms9t3Lw64YCiqaw4STtni1oCdQBMZDAUAtbawAItsyQpXFBCu/UY4F2u+8iHmHMrF6owLpn+M5bk7ktHf
# DATA AzEA/QgzvTQR1HoM7oGOWkrGtBVyUmnRrbB1NO5y9BNKJLOZJUXnIRKKDvgz9gvktmE3xHwbwqduu1/AUsIsoKGuQU1GdRLfiwGB
# DATA JDXCEDeN3Ls1c/r0yaXgvo0lNESNYvjad82iq5p9Lb/KOdB9aYbkkGuReF9K8r32e8RLiW+hw0OJYS/Dk8kxKhDhqtLGE2BrY/3B
# DATA ph6bn36VTlypqkRcG/AJjZsZq4n+EFwxrWVavbgnTeWC+twMn4SObHSTkr6EZYJzcCiACer0BjXjzY3697cePXiAv4BcIPcf5ZtS
# DATA X0MixOvLS0thGTxjW69vP9x5UN/Hk9/e2vnoQUPLSHlCZ0qfM47qahJO79hkgmFy4gB5ggmYPUUyXF58liLIlQQr3O/bO3Xe70GB
# DATA gzmTAerRDOAB5dhjlrVl6ukzM9XqYeyfwEUrBWQEdYN3l9zENZgPoEXaTR4nqevt/eMDr3s6dxan7ErsqWljUsPaDGNvL2F0dPuy
# DATA Al1o6p10p2hkTEJwnqDSDVr0CQ7weTpCDIroVqABevrdtughwJkdjodPEkhOzFoLgJ4BCph0++eVMLdMU4ekXvjTf8xlZUkX3Czy
# DATA CFhixHQZS1/NdCOxdhHD1rN3Sg4tMmjz5bapGYRazG4Th4xWRPt08vM4TcdjjjyEd7RZcM4Q0WJatUFd8s2bnPMybj8Wg0c3h6p6
# DATA iV3L2blGdUm73XBB/yKrcM1EIReEzZCxaFIuTLPfkbz3QLIpN1SODMwPPGojOzMmcmy1Cr3BoBsKysXnGCfKcAfkKi0drV0bLuOA
# DATA ImB5yQchtwBzXJAcmNBbAbklKLq7CNu6nw7OtmitgJhSMDckXBi/b90rZmrFggK7zEMGDQtRa3M7Rctkz1/m6WZNs0V1gU75txte
# DATA y6foM4B1laKbrXCAq25q7h5z+w/wfmkdaEpLL30d/Ls3/dJCV/6ScRPXsRToaFJKvZpfXeuconaZxV7DhuxZulxLQ/FS+swrWtqz
# DATA OpjauVnoglcagHJsolUHdx652i7DztcUuE9s1X9Q33UaejXaHnQVpi4KGj8eioG2+8CPk+nxce+oh45dENcnYxQhRAu0DjArbXGB
# DATA O+0lCGrjhaKbQF0mx2N0BYVHKWEWqvl5GBO7BdPVABcoA+WyWC3jE669mRoC/vLIXtkIXznvDCn1ZijdlecrXZhCinTp+qq17a4/
# DATA K7Oe8JiupIhPlUS+HvV7mqrbU8mHHWBKqWr4mTr7r0c1b2rl/1JU8Llk3OtUyM9wXoKAc6vQXGr4TAK+LuW7oXe/isbd1Vunnegv
# DATA 7XeWC5s8Q2fdGxwPQ5p5DivNggvXkUiEAJS7juR0Tj03/G6aEELa9RkkV7wWxTn2grXns0n4mhXnrbCN3lBrEpWdVHOq41DTpFXs
# DATA PGXdDjFfVqtjb+xTCd3AgPRrxkyHz2+KUnOzRhsgAtvb+xyPY3FRXYIFsb/bvmedkyYOAQYxtza33t5uvS02ONcHlF1MjScJVFDf
# DATA 2t9916wBCdtx4HKWic50WCSdw2Fhrvu/vT/tHAwG8emRm7kiLv9NJ+6h3D4fvfgl5uX6AL5aHgwp9yKZErCWATORS/FMym0hAED/
# DATA yjIs3dGVq8qbGFFYg6jCPCE/MzXWSMusrsbPobP222mqag0yoE2JSD8ppdEzvaNhAhrEC9QGCSMhKXdoej1cOZjnSNF6fOP7MjGN
# DATA XqZn6uNFlRPbPJMVXqgQD/EK/xbewBcHgxsqBCC9H6Gs0sbB5A0o+o6+CgXbLc7l6iM3JlyQdutrG+/G83RlrmvZFa5nloM9U4Fa
# DATA HM0qX6np1buio5MJ0hBoHdmUF2UDQoH6ZdbN6MrNvxrdI60ytEcpdhEX/6x9DtctzLjUjgZdwI0fUZYYnWepsjBTO6vomSe0FqYr
# DATA qaKRpSQZKGEXq0tng18Rd/5nzYytHGuQVa4KuTohz9wnl5+/+FVEJ6nsNaWDycd39Q3msC0kq5JxdBlWTAnwGObGpnHw62LLqfTs
# DATA blfYQuFln4ugGZuj9XBz7+Ha/vo78cusMidWgkX+18vf+tlS/4CZUiGd3i8ohWA8Y1FnXtfymDxniXqO2TVbyAtXnarzoXYD2U58
# DATA p5/sVETFmdW72XOc/A9GGh3XYXN2Op1s/4KwZcBONAIhcWaOomCvL1LE5SsYdjK1UV+pEfxVREnjqwdhyEAQYYQa9k50eE4xpqNh
# DATA bzCpRDtiEiCQONpBRcvioDuBS3agVlY2QHTqsIT3G9FGdDQcQV4zpejs9Nong2Ey6R2BCnMypPPlSKZFv5LJPsUe3zIh7POrQY3t
# DATA MNP0dWVe5JE/+TZzy4TDoQ+lXOH1KTzti1TGJpOWLVwnPXu0jIprWhQMwN97d2+//rC1s7b+PciYIj2bxEVw59F+nDXSYN5UYw+s
# DATA 48mzY2+DQYcIwDHSv34nqyWc/1kZW41jSiZs5VtvUGF1JfUeT5wb8OYkQr+af0guCQquU1LxftZLxCSc2OA/nkoptbTKATPoPd1D
# DATA /MWCmeOysn9KKRFPHvaebg5KVgLMCr6EvIpelekBEBigNcFXE1M5A9pAsPbwjnNdXMRpMKBo8FLU7nR4vyfTkegVRoKoF4uBdwC9
# DATA hW+nhTueTTJQt4KPEn0vYMw994WmhPOHFsJpRYtm3gFih2eiTlENqzo986q1CQmRYNQ/l7FkYguUEEPMeetw2Dm3cTWwkLpxBuwR
# DATA 3UGnJXEFC1AqrRCBKRbidYLQLAMghsyIKQEVA0rKQAUWxGIJIRYRbSHO2/SD7uBkIiVuMGbBuF1/U3xdv52ERv8EDdMkYmAd1pSf
# DATA 4uKl0Z8ZGJ9NVCYcgBbPCLchD/J8yBSNsAIgmrbH3RajBWBveLSMj2CCEhNEgvjPPQQkxpsPtlBMt+ziuYeUt7p0GwQsad6K397e
# DATA vbe5sVHfii9yqHjl7UJmIwUfzfv1ffK2xV9IzQz5YkmOiLPt4bpjK4BpRvPGvnDhENkc7VM6ggQEn0K8CEpuCu1fTPWzzeqN0mJD
# DATA 1WSFdepsXm9PT7qpHZXojCn9oTebEt5pMRsXnPAT4Xa48tVFkKXPKTaP6Of0aenq00gEx9G88/eGQslfsnXLHZmiYK9E+4HI45w9
# DATA 29nee9mu9ZEjKwozmFALEjj6nLvRzCQxro+wpVWYp8Xb9sftQXLcHZfrcLhRrCCr3/htQRmVXiKYY2+iVXNL0Xfg1lLQZVBlaYPk
# DATA XhsxM86ngYBIq4fnDsJ+On0pZrpjGCIs1CwR4XB+JowX+gq4QCDeCcbFMy7ZbvdxD9ULF1/3lg0RJvb0JYkTN99i+4jiKf86qXLl
# DATA zt2/IqKEFQtgOOjQsK+CNjWn5vh/6FBD9qVJYrQVKyQf6X4185P9ypXOhlQiJ7HwG/L+z0Dethr3ayJsk6Y928x10HG6TG1dDlat
# DATA ywGY7t7efrS14V4OvlK1qNWhb5MHj1IAwXYyfUtJ37MqzqksNZIe0xV0Se46GnPRGbaEPAjwcNYd0/wdeEK4AKlVpGMOLZPvNQ+l
# DATA FCKg8YqC6kMSNp6HsQCdl0PWTvd3/FqYHbbMmIJ72+vfq5tUbtZneYyix42pfJpIBRS56JSkGoYw17FQNVitBLq+azomsKIK/7SO
# DATA h5gsCBOs9sAfnpNrAh21WiDFtFqxzHo8TtCRQ+w//FxZG59MAcZwB39RmbbAQtoSMtBRq1U03oT8ZK02v1LQLo7ovLmDGnAGGsZv
# DATA 4n42HE0WlcumtNwEKzNP2qPTISAb1wjkGMVD7TTpIBsgTLoMOhVTUZZImFhWhpY0M4ch4yAzC5HyvPhm2u/99mG3n/E7mtmymwBv
# DATA 0PQKUG2a8Tuj92aUYFxK7gQHs3JZ/AOlpf4JQlXxMO1Oe2xjXXLRJffQzbf+FO7iu1PKd0NuJbS3FWw15AoBWtFJFURDFTsUVscB
# DATA LaSZN/AtMm/gRzFh/AlXhz/jSvBnnHWJjh5ulyjIxJkE4H23KQ5+ws880/yNZzW7EY86LUg3G8LVbTpXA7wjdLWIranrKlbQYVVO
# DATA W3Zl5h7LqFHjT+BD/Nrr6LUJodKTXtqtqrjwN9/8++bfN/+++fdV/PvfH/6jxwB4DwA=
# END_REMNACUST_HELPERS_V1
REMNACUST_INSTALLER_PAYLOAD_V1
if [[ $EUID == 0 ]]; then
    bash "$directory/installer.sh" "$@"
else
    sudo bash "$directory/installer.sh" "$@"
fi
