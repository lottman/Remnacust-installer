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
HELPER_BUNDLE_SHA256='417f75ef492c9fde489bd7f8b3400b748e71546fea1fb35a651f1b4a0274e4f0'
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
# DATA H4sIAAAAAAAC/+y9a3MjyXUgqs/1K2oohQGMQDQA4kGwRY05bPYMrW6yTbJnNObQ2EJVgSw1gIKrALKpNiNsa/feG+GN61+w9xH3
# DATA D9he61rrteS/0P2P9rzyVSiQnJE1jl2rbQ0BVFbmyZMnzztPvjjcPzg6Pfje7/JfE/71Oh36C//cv61mu9Xuqd/k916/2/me3/ze
# DATA d/BvmS+CDIb83r/Pf58dvfb3nj8/ODn2Pzs4OjjZe+G/ev3pi8N9/wVThvdFnOVJOvO36v7A/6NgtgyyW7/dbHc9bz+d32bJ5dXC
# DATA r+7X6Df/JJ7OgpvgOvZ/dLVYzPOdJ08uk8XVctQI0+mTTD39sXdwHWe36Sz2k9yfx9k0WSziyF+kfgid+sEs8qMkX2TJaLmIfWg7
# DATA ChbJFB8mce6lY39xBS9OkjCe5bEfpeFyGs8WdR+a++FVMLtMZpd+ssDeZ+nCDyaT9CaOGp7ny79XWRxMR5PY886uYp/QMB7HWep/
# DATA Fs/iLJj4r5Yj6N5/IUNAR4E/zuK4ThBO4vFCDz9OMy9Px4ubIIsJ9HRxFWf+m2QW5T7AepNmb/K6n8/jMBknIQBz60dxnlzOeMrQ
# DATA yTKLvTBNARMwT8D2DSAN5hjDYNPpcpYsbv1kxj8EMCJ0OosX2K+fxxmgx1fjN3hCAlqOsPnTNF/4JQDOsyBcIDwMoY9PFVwewLUI
# DATA 3kDzm+DWv02XGc0+SqcIcX6leiJkxwQZddLw/U9vAerZIgvyRd3DF8tRyuMls0U8ixgPl0BbAXyPi+N5K+MBDpEqkDIJxQFMJr3M
# DATA gunmJnQ0RcARp0gCQHRBAq2wO7NMiBfsJFnk/hJwmAPivryKAfMxLlTwBnvFVzTi6vgIX81iIJQMCQyGEiDrSGbePIOpAQaOH5i0
# DATA vfgG1sVVsMCZe1e4fxCjFsat3cCbYAU+vyr4yS6ZJKGHqZ+MsUugp/yqVtdDwBzCOLnGl5dZiF1GQFQZENfMv4wXtHPoRe8GFgS+
# DATA Wq9iG2vV9fDwOiDSB9hChg47mQGd3ngEpywQbASEU3f3Zpbe6H6jFPvMsWfAL67Js/g6nuC+yPkVHOI+moJRFnG4YAoi5pR7vJlu
# DATA gGwXMbAkv9qq+UEOi76gvcwsLJ0502Eoq+0azASW20MIiecohnBzlYRX/iUgMSfwJ/ElgEOsLCeGKbysbi2dB30+oQ0ZJeNbZzyY
# DATA 6h7sZdg4ETLYEUxvDAgENEZAbrMIyQ3plWi1oikjYbR4yRQmfh0jE8yBpCLcWNB+EWezgBmo3io4qqxFHVcZvt96ih5uEqDNOfDG
# DATA CEcCfgoQTYHsr4NkEgC7pH3D3COyVib1klmYZvMU2BdugJfB7NZusEKr+L+rOMhg88M2ALR4MXSwzIJL+Dpi1GRxvpwscOIWZ4TO
# DATA PwdWDhOqFzii2dsAeYTr6bLIvM4LyN0Ckm79McyK1wnnOEqXi4YWB2vkAMsqxPEbWhJeywQGFBzTZCbxggAnXHMHQQjbIsdNgW0U
# DATA 20bShGF9nBBANomDnCVX7tlbc5FaXTW+gczSnMYRPrBeLHOIeAiR+RKoGTFJaIrNtGwwmBpyQw6eAKalFCzPIbLcP1smgGd6xkuH
# DATA ZINsuiC2ABIk3CRSzMRiR2MXEIXfbDmbCW4zhRmPtgW/AkyCOwdYzrANkCxQsizDkqXn6rrVYV28QJoBjni9EqR57q4um311TQUJ
# DATA DLx3H/C4y2d+Oolg6iKiQZ+ANUFZAO3vX0+kLBo5v+Jdws1BMAW5I1MArnQ6x3Z+nkxhqTL/Mg0mOWEEqCLJYaYAGbwNDMNAQqqS
# DATA RrTMQcH06gWrV/L9Ksg9JljcwMjm178ozFLtHXiNRsRVXILwR1FltDkhb2BCYYKSAF7KWfQDb0wWxMaQCyFzhR4s/qp2H2M9ZE1q
# DATA nKLuh50enLw89feOnvn7x0fPDs8Oj49OPa/Z8J8Bp51xx9Bs48zi8hss7GmJ1ey21Pwe3IDYm9aRN4Ad5yDu4wDg12Jnc5KA+J8E
# DATA NyLegvmc9mdBhfSUCom7FBY7j6cJomMZ4saaBvkbAT0GxZZYuw05MmM9InFx2oKC74jXgJijpyD3/YMAhpImrP5GEWxpWu3c3wCR
# DATA twGtNuSFON8g1G/gqoEKAGJog1jsCCVRlMAOX8L8UUlIs8tglvw8UAg/S/0NFojQBUPGSFLGwDgDQYfqWhTMSZXHL3OQHWoh8B0P
# DATA 5R0w9PyKeAQxIBYdSsAb0VwX7ALGWYIIM0e+MPPit6AV03vMQCw5RMABKmTHBgK4tcE3BCYPZNskQQaPryDw/GljFLBw2qCB7Vak
# DATA AWyEIMUzaIG/bAgi4kTABdE20yPKQludU9+eKDLyWBAMTHYeXIJwXsVxRARCChebHSCiWCyIcPJszN2ky0nESitqPRGw+XABJAtQ
# DATA KO0lga+TRGkLsDBjXAnSTYTUkMphf2ILsz6wCep+/DaMYZHjt3G4XIgNh7vaQ4YGGhSSj6hPLH5B5b4OWCnG9Xol80QiAJVksgS2
# DATA qDmF53CKKk02NTLYZhugKysJr1UfETXM+1k/RMGJugOoLmDwkFZOS4V21TWwFJSVOdgNk4msA2DoOi4SOu5P3OlIO3NrAsQR4hkO
# DATA Lh17SPbYqzIc0kyr8mwWoPIVi11F5p0yJgNSHaHPLF1eXgH/1xgVkczrDTLAB9Ntlo9jkdisxIohzfADXliS6VGuY+6efhgHIMMB
# DATA 1/NJcAusYm+Ok8oSXKYXpCUfpWB2AstQ6kP8doHEQfMlq0EWLuDxZshPCN/Q0TSZwTcgseuEpLM3joOFNp9Qtdcjw+4OrLENqc1o
# DATA fK3iewtYIBbsgqNgIeoFTRvka4aG6S3JHcVx/KoQq9CFPQl5IRF7T1ScSFlgiq3mxCIZp9QH9WvYsRIkDOkVGEoohxIQtbwsvnKE
# DATA GLZ9OEa7z1oHkKM5WQUBDJsTz6RJosoWkHSBdZ4TMzbyJfBgty7rbFYzxmFh0Jxk5kI9TeN4kfP4YQZPM1ZwWg3/lNW4fdCERJpv
# DATA WJrdBhvfDhtigY92NXA2eDx1eDs5MXg72puUtkGyQDF0PPpZTFwbuze7apbONkUtU50GFrM9XQTIsCL/UKHLvGyhkPchM+GEnoFN
# DATA mIRJMPFy1UOESgRrZQFuyfQSZByqz9Ig90dpBPsoXbVb9EC50tIZB4h93O7hEhU4MdmmiIQJWN9LMJVQZ43FAMzJdoN9QdZPME2h
# DATA nWWB4aSJnwpbUV2o9Tm9zXF9XySjLEBGtsHSUDixURpkb2qRIbLU07KUWiEJgdKXTmKh+GpQQ9TJ25FCwQwWBfiBrA1wt/BNcMmM
# DATA /WXwM0DBPjCpdKZde6xHCi8yKgAMQM09qznt7VGNlXeg8hnrVcxOlRmgARZ/GyByZVzc8kBmoE+zCAv8VbKh5WLgQIPQbUUO5StC
# DATA RBkQJD+MyYN4AGre8zYKUGwI0eBWS2HQtwCXECpsDGyKmhkwHEBmqF7yqm/A/I8nyNhnETCPnNaYUQOqKEg5hQNlHYqxhivAjb1q
# DATA gmRwW0MpzBNkhu1SBdhkeZ01ERw+mcQZ0yHbd6CnGhcht4M9ZLYs7zVgAAvzHvaJm1vocz8F1pDPU/aEMINxGEni9kgkJSiaTLyi
# DATA cTmLY+V0JNV9ESOGYbNOJkI6Y4bSzJSYc43AIrPWGowcWqnt1uGJMrkTNoFDzhfkKSHfaDqBZinadFpTcDwbC1DLYiZzteNUt5Xc
# DATA K25WQilPZLI5X2Zz7HmRpqxwywO0aY0bB52hyiOnKFe5TiwlE7AKFIHIZJPbBRn3pGdedjclQwuzeo7k+TbATVH3y9bR0wLfUh+0
# DATA UeaPkwnpUXkaohyPeLPKavJDcXcK2tm/GBe3FnutIxBegjYOM9zOgin7RbxJMnuDPHs50qhRuoDW/dd68cXpUfeUEB2hz36RTFH3
# DATA iIJFoLwkYpiSCcukMAYLFSylxU0czxjJng2D5bEH7OYOenl7lGGVaNyhIK3mK09qlnvodc1itQn8YLlIAWCZHlteqyM7w3k83H2Q
# DATA uNu0yPG0EzMPpnpW7Yb/aZADR3qljQ80FvfA+mOvrn9JsYKoRF0iYlSPlcqGfgSUMSse31fKF4poppAEzOA6ZfNEaW5MTwskP8/y
# DATA Q2DzabxQfhU1fvwW7ZsEtdQANAV0YJA/ejmbJNME+3D9xIqnrFp3YoKCeQK6Oq+H8n+hTWRsRTJL5Tv5Ty1wSPaxp1d6Yl/WjPyM
# DATA JFBQ0MGHfJEswCZgzdt0XpwfiOlZegMm8CU7vzNP1gT9vEHCgQDtKMZ9cR1MWCrnBqWjW9f6g+X9CkxKVInRtqkTWkTrZ+PVASo3
# DATA MQQwYTH8woq0tltthxGIuwlqRIGshArdEYQ36GeSMBH6EYBkKIyjoBEFvTC4+GhyTWF5igTD3BdDlFfBtfgpp2ysuborWA+TZQ7L
# DATA MGG7AuAiPq78oRR9QU4H/DCZML/Fdsb/icxYHEMWnaowDXoAbwkXnqL/vGgw4HbUJh25VpBbZQnrZCIXGMOemH/EsPS6EWWQtLla
# DATA aqe4A2Rh0TyZqj9d5ijkcGVsTMCGoAUaxVfBZFyX3U0/sa8hQTctewMRlDptY5obTR0QcZWMyIUBaKcNowx59oJx6MyjHvU04shM
# DATA HCgnF390Qj55Xq+rZM6CB95sYOxbYU1cGtA7k3uYZOFyino/avROeBspBDV08XnGDoUSc4F5o7fS909JQRQnqRvFfoqeFhIhraaH
# DATA hEVRBUA4Bt7yILsF8LYayEEwEobvv+agERvfJ7xVnyNq9kA+be4TwNeoPkKfL2gjHqXOsqHoBOIYoVwGzTbSYh41pPE4Zg8ADHc1
# DATA SyfpJYoPsCADCjEY/FhuH9ju/ng5Aek9IYqByV7KvpD2aPiA0tVqKaHz5eGrY4thLDKw+6HPCIxXDve0m/4zQMF0BK+3BoMe7iZP
# DATA +b/JxaqIQxFpjO4gRlHoIAGGRCmu5qCDw7yxiBu4HLLOUdYA0YBTlWggLBdZD0D0owQkR3EQB2O+Gs133SIcmrFfRWuP0c5sFJTU
# DATA LEyIVIQRlwhFIl6Uzai2gh5a3JosANmpl4eTIJnSTChAvxBBReLLN2kKgGDH2W6bVGQDsgYOP8cz5KpkMAIrR1XbVmhJF6nzNidu
# DATA mmRMY7BbK4JMmZnG5sqSeeXYhLXrNHyzX79QyST77DAzUkdWtpBtoiYlErmSOwoMCxQdP004moaIg22SLKflrHmWz8GsT5f5hHJd
# DATA PMtNBb9IjAdpOkYvvKTE3OvMeuq9ieM5rhZ6r3Gz8u/MWLTS56pJqPDMbj30kiiF5FpHXCKx0zGYlCmlWxhP3wQqmIyiewAQ/AUj
# DATA sFBDjr4BepRP7SmBcUkbBww1Ez9Y4+OCVqnyVLt+br2MnAKBg1BCBlLULJXPKH4MUu0lQdXBU1sA+6HAP+y++TxFZpcZN6AkGXB4
# DATA CVXbcYz6b9cms5dKkxMdWPKoSujN9t6vKKWiWxTdXtqqTkQrdF4S74pyedn0qhhD7GmFQC1qp4xWJWgVS+BlLPkZRnDteF5QIyWV
# DATA /Xko1kNA1K3lOiwlRUKzIMlLxGMDdMDuHwwtXmPuSYQZBZ43+lZjUAaYCVOWmQq8B2xJzJTPbQU3Xl+pwGLlkSdIoM8lW8E8QCNH
# DATA IRUXa2PN1tiAiYU11jNxTkorJeYPbC3TFq3lT1uN1kmMD32B0MbnGD2MBjSf5nmcq6BsYKJa1ss3IIPZ242Bct7YdXuXFUS35gEe
# DATA IIpQBsyWiKmu+AFBagsDMa4k34psyTosy2WQRROMoKO2jN7tK9wO6DAnR2AcFQ0PjsDP0oL9ZONNWZlGIbsJbtl7aHlVQM0HkyRB
# DATA 4mL5anUoKVOUhZXHACxzZWHxETulopp/aAm7qyC/JxgCmCGewzovhye8tWGRp4gL8QM5oqc4iu05JnJnO0iN4K8dgSUtRxu0l4BM
# DATA FNKaSSsnDzk787Rsd3Uepg7GscKTRMWieI5ZfbOFCly7TiJO8AHtesahG1J0nAQlRzEhruz2AICNyN+uIpbK6cLqwRSjHSgFtN+8
# DATA joYdmqQYJr5OJ8up5IHkixSzjvCZEx5U4tsK9868jeDyEskW46iJgtSgiCa/yJ3MJSWmBXJPuTdZlSLByFkkAICj6KQr/VckVdEb
# DATA xbDZESXimzIRdjFO2eTAcNCMTKuy5aOIOfy/mpHxOIbBklPwzMZDDmNLfBONNPJddQSU07Ml4RGoFyIEn8PSlEpA15VR4srVcotZ
# DATA jWfkVg48FhHfXSu+rADbFLYh0M0mZrgRNyv1VxUGK6ogTEuz2IhDYDEiCPf1WAUHN4lyME5AZpBeRcG1q9ucdFWW5guvajzG1tMS
# DATA uqzVJcknmCU6Y84rd74lb1mvCPxombFXS/XMnXkh8KV0ypF7ok/ylqp0OuIynPHJgvjfbI6Bd5OhJT1j3azuEw9nHQykJwh53A+Y
# DATA aHgbBxk7Tq0muWf5gJR6N2d5Q4QMxjthwlL72LnDjgUCH4Q+hlQwciDGnpK7ImxV2puFGYkdUt6pZ5Ta+7ylLJPtReDkA4ZCtJu1
# DATA Lr96+Xp7jFj/0etdV3FI0p1B7k5TjrSLlwa2UZ7OJJGDg8tqLLRj7MhBknvG06SVUqIYzLI1qXSimK+jZlR2V9IIA9T/RPFnnUpo
# DATA 1OKMrjVnL4/kR1gL49IZQmVnKZYBprQqlXNLxmCuXDbsgk3DMMhJX2KzD8PTGBNA4x1/Iy3JU95aK007KgeZZZ7eDNpW8+TpSKlq
# DATA vRFrLGs27khsHdqSvA6CZo5vkNcbNApAf/USLX/aKkwZjPMaK3iMLePvdRMkyxdUbBX2/Qe3KkHF/MgD0wp742XGPjZeaXbRag1G
# DATA VHDfsiEfpKeCNWmhhZIpOFhLEFDobl7C9vIVeqyvJRNPcuJ4e+oMTCHjKntWeD8Tj0IUG2/Ibc3j/FZmTrmNaklysrzFljxkkxYN
# DATA kGTmhcAoLW8qyHzQv7Rgt2aWB9TjjUq0HSccWPPWbIATR6G/MZm4oNDmlCpS/mpdaB0hVK5A+2SMbcu5mejAyhVLNxHdHCmU47C5
# DATA Y5eh5hGv3QVL8p/N4zjbXKSb+JcToXTqm8ImnQVIZmxdc3AsphQLxlNJbLgsXub6yjJMrmbOOCaGLsshsVudcEy7QBwcYqFa2zyS
# DATA UwSoixPfByKx3HIWWKiRo9vedg0kEpPAKWqfQvmmQZJ3gtDAu/Q2HOmAbuTGF1aYmE7EQQc1Wjko2zYIEEtiUtZcvpyyMk9NlEGh
# DATA M328BZ75ojnDUpBJirZPDHvGThrBbBNb5qnGIOeCKUjDupciscJzsGAjFczJjZRSEVQd+CXBOeHezBkI8tGiAQ6bHLP/MGEOlXF4
# DATA DzXKZCb7ipMF1bSYlRQnW/eidDlajJcTzs83vnhYmHRyzVgeB9ecYk8aQUDM8Xkhh0hrD1qsULaSlWSE5kXd33AQ5WQSe4vbOelr
# DATA KWeQAXHpVBogznAS8OZXsPuuka+iqEs5wxcXB/d5ErQxAjrzZpJOCk09MIKXCkpeovgtOrdJOhExz9lDDoDTYRY5+YKAYZaNVulK
# DATA 0V6AXC2W1QeZ47j9FgFl3nhGlqMwjpao0TKq0MOqB2BwlzPqmmQ4/gLjSaoeeeZJC0AaI7cfO5tiSd6zTvHQXDxv45BzV9gMPSTe
# DATA RJ9Vioy9waz8uClMKo3yOlJGGEfoLq9jDsBVmkmGtv8mvmXkMqtLTN+KtRKCJXmGTHXOmVk9/ZCX+BBUPpoDIHIfr+RoDR0qy9fr
# DATA X7EDHnpbvHyJqXpxUZhI8A1s9CWyguWMOKiops7JDWZYnuKQeKIt5dQ9WC4MPjATYFcMz4vTUyjUN4rJmHajJEg3I0z1wINasHqH
# DATA YyewNFthkrbjUjF7sbZwMA502XkpYzmMxyaYjVuTHWNp42G4RGsp93RYj0VfoIaydqHkToxt3yJ2aejSc9YSkzskn9iSa1pFkwyj
# DATA ebxY4iFXpVd6bLVS0ka11FHoQpiTSgjfQIv9uSTartH4eN6uN1ghlRx0o9i2Oz05jbZuh+GB1+VCHS0zPmDtTSG/iZfgiV0WarjW
# DATA s5RDopZuB28v6KAqB0tQibu1d1aBIuWQFGvPDsYpdU0nXNkuSo+oTjpkuXFy/LImqTs29JbFs27iqxlqgVfoQu0wuztlWKNmSEnY
# DATA KqpC5Lyco0uWswQkLkL71WwZjYXMmog+MShUVRdC8laQo2k5eahTFBHafAk8peGLAh/F5JS4uYpnKwEaZFLxZKxTClSQL0I+FnNS
# DATA EMkpczzO0tLUQADLdZJOEB08ueWEU9aQWS/SELP7xiKGTVZZEGZpntsdUbLCPfuAOcLaVVZaLzm97Fhg6cbhUzj0svZRqCN1njqm
# DATA D3ijs8oSXfAL+bLrk2W9YuqY2J00urL+gD0TL0QVELSRGwQY0ARyjChiOcPgAgWi0QkoqQBiPQGu+g1/z8Q1zmJ2WG5Yv5lQAR56
# DATA ymI7/QSpW/KEV9yHOuIyulU5KXyCgI+0Ua7dLOYDLlmshJ0JTDW8ciDk5JjEbiRKo1IIOIqkAgikOgIX4OwJPsqFuVJsb4OqzEdH
# DATA 7CRt26nk5CV4SpByyIb9bCvnezCviwzpoBR2j73KKjvbzh7V0Ux2v+ET2XukvpvIjKcYearO53LfHPQpwYKqCHCJiggn7XsrqRKY
# DATA QMaCR027fAZrUkPYlVSWJIKTCOSAOh+8ALY5TSVxpHwQFeMNFnIcB9kbuWgwyM1I88jhX11DI4I65dcy+aoSiUlvBAx4D402sJzQ
# DATA GmeL40ZNsJDh3KiZJDlyknhrwEcOIcywLvFV8XCQjeRGe9zMMwrDqdIE5HEtzYIwo1H20gKXkM5eqNQvVfIixXNDitvaxM2HTCQJ
# DATA DHM6AM4S8PQaUma8qMpGBBmIruiYLyWb0cKpvmv3Mgk3XYcecWDhmSTlkOWoEhEwZoRxJDoUkiilQfuVVApvWbg/91tdYp6tXnHs
# DATA p6hPoqP/RB+jJNMku9aCyhxUsVzAHL7SaR9goRF6gNq1az/XCr/Jt8uUD3AlXulJvFJFNBnNHOJC3SJgQzpZMMRhDbe4zvACetA2
# DATA lSNhYcUuk5k2Wg1lQifm5Cg/KzNhyGbT8I/w/Gj2hvilZ2Hjho6g5ZaXTztVGIBAlzBh8KMaLIAsppxFYycFiT9cWOWPoPovwZQ/
# DATA cPA7zSyMa1tbAckDxDVMkJsw0jCAgURUyBjLwCTB6XCGnpgR5K6fAg3hUx65bpqyeSj6HOEi5/HGNgVhUHg6c1LFDOSUHWCDHiw8
# DATA g+BbN7sBeWzuTM+vqlOhhaUCnljjncQVachjgEcJllMRuwSGpW0X1EjUGCifz7QRqcdJMKV96kOxoNiklH/tsXAqnbBktTN/KqRi
# DATA FTMsSNKiIwE0MuRIG+IQ93QqIyklOGPZU2jrq4iLzho1rm0lEt00tojy2MREUTI54RRxtlEC2eZl6TaWWF2buRWwaadURNAZVydi
# DATA WK3IR0Z9TGekUKNYqf+k4fN0h77VIekDZUUI+CiGk89rK2yW3C4TCYYM3ZlboWr71KdVrcqNV1PKVgnUaGdR9nW+hC12LQkr6+A3
# DATA /gQCllXTtMTtsk6Xp9l6pFKTTNfpZDolyz56U6cUCkAA4V8cACtk69Y24M0gr5OhJ8SE0bqQ6MlbCTo4yq1o5XsrCUjW3kmLu6mu
# DATA lCBJtZaQqjkYaiX7KD1Jl8ZADrdQKrNR2596bK0jedqRBpmsWPwgCgDa7QaZE8mM/QYmC4LOTekzDqY+UGHN5LgxjY9iLQfVV1PQ
# DATA amob2q+oUMI8gDFZJx3YGNejeTIaV0u7ThOxCCkvzD0PtBDwY7u8kl3CQ+10O8ZPLGRh1RlZPboTsx8E3U8BPJtfOeyqhQ6Kz62U
# DATA KFK1MaOPy4CRkVyq0i1Eb808XaqN45qWK7mosPnkxyEvABuqNU8rjRykFc8tOb3AsJiU6n3OGSCw2cfJzEWhexDFnFdFeg34iHvd
# DATA 5BhJ5550joWLaFvjxhlLrJDbGnQAE6LiBJZOQp5fLFPGh1p7TT8iLWW8kHWgEwRCni/BCk0J586RmUeh0LNQaM1oZULqDZpHEufW
# DATA TLyHZyIVnRLWBsZJhvkfyTTWhoMRaMJhoOu19KLOfLKGWTM2l1cE16TKh0sJ+ZleNXa3bOx6ki8B4My1ictAofvN8AV8trK7XGeL
# DATA dryZ/Yj40tsLnbNSJwI1JrKgNCJUGoQegKaJc1ndxyxnbWioL/KZ6bEjSWVY2AttrX/dOqLl/xnoSmRBprpuBVYOcsoVqsi/0QCd
# DATA XFzUXzxv0CDv3JyO2WBeo6iaEtj7nM9eOSn+KnfQDlsEIZdwKJyJAsHIaR8KSLQM8DSanSRindHbm4XALQNOSNb1O1ZT7sjTTuqw
# DATA xAcCFXoCmFR2/AOBaM8CS+DBIkLE2jVlKOM+0DiyjhejMkFRTKcMjp1mi/yZ96KbaFsmNzh7unBYMJZzwmzxcQEYa9cLE5dTZSWL
# DATA 4NbuQoeZrvnCR+QYySvHIJnYRI8QMWVwsLLjufwNJbuiVrynpJ00EMX5WXoDtIwFQ4HIVGoJvEIlkjS/WXMuyI12OPJUcafcUmVX
# DATA bURtNNTlqGhd6wfsC5YV4cIjNGa+5BAB6VoOUt19gC5hKaKCIQN1RIfPDiaEsdGtexrH0hdNlau9mb+BPjY0j0xUZoM1eztOoyNB
# DATA PAofJuSyS3ZZKFa3TGQVN8qEbKyY803BGFRtKL+LFY3VPqZxdsk0Y9ecIq62bqNyVjRn8Ko8qJm/OjtJ6ebQDSEaBIU9V2S91gLb
# DATA jINzPjA1VTfAbBncnIaLq1x6joFw+Pu2gofY4ohO+rHjhAKPYC0Aa47YEFhOIo88ZUa9wlBlki4p9Z41LFCVJ0uES07TFc8KrA2f
# DATA 2VPQxLoGJlRgvOJzSmJfFKqNyuE0Ld7j8RgTnApKstjTyHFKDKVcRcPkOJyORxYOjKOQp1PZ69Rmp2CBmH6ePb7ZrVgPOEtvg4nE
# DATA r1IrPY3PGhlYvAcPrhu9Qs8YayDg7saULqZWN4GWwj2bfFyPV5+yN+k7BWPw4OMS3SAY1LpUprpnqeXS2DDqyEQo6iyNgKVwFkvd
# DATA ZApS1eNgwhsRMZNpz5VdmgzHMWlIdHai1Wr4r2jsXBU9m7GHMM02VBJMQUHE3aS9rZQHX3YQxhXMVmk0p3qJegwj0aErFjae7LRl
# DATA birjmeR/lTAgYMI+tKHW5d/k1ITTzpRmsREusSPka87PHgibOLKqQ0xs57LuuG7ShyYYx8KClaLWwLqg6GSlXv1aV/IBy7dRoM5a
# DATA a1KuQXWboWqrjyt7q0nF4yJZkOOPz/BKsKqIkrqHXhdR/1SkmKe6FiQKB1EZqoJqpHZ92aHTkrF5L3u225QmZIqL1GUZ08mGKTtm
# DATA 0hyUk9STJcrVqWw6YEXFdxBp7JLLqYlOJXXcARQEcGTmAR9CNDBbSldAngt9LB6r7mWTCOs7aW6zyRVcHMPaYvguCa6hQFQoPC61
# DATA QPlRuJKywTkjnHY3b21ThISrJdyjhvDoMu11ZIFuKnVKEXOkmXVQnWglosi3tOFOkdnD7Fa5QDxoGovviUPhyYJ9a3KGCgP1qRgq
# DATA XOCUMoGoxANZsRTKrOrCZzPV84rmS7XSzTs83nU8C/jwIZUpX4rHnlvYlQ9ryGRSf4NWeUNStwuOEU40YI1Cl2eU+uCc6b1mtivz
# DATA UoRhH7WmflezjQrqKhb2AJjpvNuE9e3ZCqB8ImtteqitIqjSBW7aLrnzPV0hm2pDY+6iOrkbPXgER+eJB54p2asHKRwP0IKZIv5u
# DATA cV92JHgLHeJEx6eVfqoOQ62ZK8wBPYqpSUw2yaIYpLtkIyPGOpVsj1BqiKDIKvNNpztccmBjOMltX4uuoFXd0iPUbV7kPYIXrYb1
# DATA KaQfCZ3QlpjYJpK2f0xqPVbd+0mRWFT5PO1/keiILhcjlUVRJChTv0BavlTmsJKGvRXXtRTcZJ1LeVYYMD4kV3aO0HPfZLmjjVM7
# DATA 9SLBo4sgYDiJmjUVFbj0pANzxkz8K6i7MjlMkvg6NkkRtOewAHWWLwNOjGI1GSY5i50SnShUJ25qGwageJmZr1mn1W1TmCw1zOJc
# DATA KtsKWojNW18xkumoNUX/yngQqQN2fm6ci6laVtJFq2W62I3Kt9WwKVHh6UAFzlXVnLMtoxXbeVZCI5SAz+CjNHBc1EzI4tzBYlHm
# DATA LIg7BKt75OimeLI+fk8q6l4RLTDQBtbFyBISJml2SydAywq1cfSNS87B3KxMHs7Mrus6JHnRXGFdOjclpkxFANYIjGFTSBXSOotJ
# DATA B3JTQtdbHValI1PitWgQi8eGVFZj9KJIMsSpQ3tWUqNE+DyJIY1Qb5RETnPkj/xh6t4FBtAkgJAAnAe3U8o5Sk24QEZw6iZIyRTl
# DATA Q5VSdbecGC8spVApzh6v2DfrZHVVRFuzaeNcZS6i/HEre0M5V+t03McmnyKzpwqZqzzBPbXmsDOdyCqpNFXOY0tiuQFCrPM0V7WB
# DATA ayw4MMgAcNDxP060nEVlQ+sNKnnmuSgd6jhyrvghxVxLtq8EShC2mDwCEVclEAI1TM3ThyxdnGBde6HbuvGrt7f9l0EGq9VuNvuc
# DATA 7XOlS5tazj19ToIKm2VLHbsT49lKniFzGNMQE6oPKMakuelirF0yTjVrSR8BvqYV41Hs5i9qx7odv1TTpFJLrXbDP0r90yVoF9QQ
# DATA 1vqYKotV/Od8zQdrbYW6c+yMiKRill9V9iCVVVtSxRIOVVg6owG0prLJMIUhSkKdEq+GKAum3apKa4BEFLI4rvYBrX9XhxHQ42Oz
# DATA GFew56kc4FcHuPJkupwsglnMhXI4Y26lUpTjAFDlPNS5LPRJ0NTNayJWVjzvtqNHAATuHlDBjqJTSHFDRC056kyUW51foyg6abhg
# DATA wWPZD2W5keKjDzJqPcfarfAWsJapJeq9QkKknA+Rq5nY56fRNkpJ60udyxMcLGmTm0IJ4wy3L+dIqowx99CWqbHT2mrgHV8pzO9I
# DATA dOxDU2n8KeZaG61z/TUq3zZHT/Bu0hA9jRSijpUTI5zGYFUNZ+tW36Tj6XIaVvX7jCY4MWdRV4ulU/YfDSkjefpMJtlqVvn1Gp3o
# DATA oId8kZcVv1lXTFMLMDUPVu6Up9u5dqT0mOnDx6SNBUXqni5krQ/BByCjdPkuOVUa6KIW+hS3XF8khVpKgWFGbNexXX/uXaKv9sF2
# DATA ffGGZ128seaKFJVQZF1HFDmaN2d8KI+D9jV8W4LUhk6xIM3sjUhLLFOyEiNTmpJzD4fkMZfeM7Luhh8+Y8hmg2eKopgyuHb1i8JN
# DATA FnJkqjxHnbI/7PMbTvkPygnT5ypXC7aoxGszV33ogooW6OItpKHTuV87d0rtqUegAHlSB3kSrBC8/IVz0ZXjcMO5ojwFcpNCB8/B
# DATA kovkrFhgyq5l0pdc1mXdbCN+vMfcvcTsHGODiDL4SzUdAQV2dx4hAP0HUqUQC0fNkyzRx7ElfdVcUoSYRWA5qxRfiPDYEF5j5ckN
# DATA LTQE0CxoGlPR2UC+ZTMdslQUBujhMrCkmyJdLGH+SB6qxWyJ1RR1uqCnzxFI+q8yNnS+OL/gHtkrR5hXQNiG7H488GL86aw1ieq1
# DATA MPuNoOHseWJPlg9xzZVB4tJRyXgKUE8DmqnKdA4EvnPh0qJIQ56hodWkSm0ZMrpurbuVeHhlUDxITiYDMbxKVQhM9UVuTg2mVwam
# DATA ReqsS9pgriwm0M7bW76PD55E6q678RKLNXnFu+Qe3gvYkxzbqOtiKm9vK7m47twEQjdcb1BmpxFZkSClZjFeqHf1hvIwGfXlBS2t
# DATA UvD1TBCxl+Kfs3NuqSaUZG979pkPq1Q7CFT7DUs9LSjpeEpdEuLTkpwp0kflbjol/WlS6qJJInHQmR3yRPbXbejDAUxSX8rxAGR6
# DATA nx+cHPiHp/7Rsf/l3snJ3tHZV/7z4xMfHvivTo4/O9l7WffPjun7wU/PDo7O/FcHJy8Pz84OnvmffuXtvXr14nB/79MXB/6LvS/x
# DATA Xqif7h+8OvO//PzgyD/G7r88PD3wT8/28IXDI//Lk8Ozw6PPqMP941dfnRx+9vmZ9/nxi2cHJ3T91hMYnV70X+2dnB0enCIcXxw+
# DATA O7Bh8jf2TgHsDf/Lw7PPj1+faeC94+fQyVf+Tw6PntX9g0Pq6OCnr04OTk8BAOj78CVAfAAPD4/2X7x+BrDU/U+hh6PjM//FIcwM
# DATA mp0d1xE1qq3qHYGB/l8enOx/Dl/3Pj18cQj4wjvDnh+eHcEQhLs9hnz/9Yu9E+/V65NXx6cHKEwRhdAJIPzk8PQnPsxAEPvHr/d0
# DATA R4Bd6OPl3tH+AY5lzdmDZcLp+l8dv0ZpAfN+8cxBCiLqwH928Pxg/+zwi4M6toRhTl+/PBB8n55Bp97eixf+0cE+wLt38pV/enDy
# DATA xeE+4eHk4NXe4Qliaf/45AR7OT5CEuo1+OiBDqi9UPnuyC6OkHoOvkDaeH30ArFwcvDHr2GeSCG+SyHY995nJweEZIsevC8PAShc
# DATA OU0UPhNFnV6BB4YovgLyOvZfHj87fI5LIkSzf3z0xcFXp56NEcCxIde9T48RKZ8CIIcED0CAGMI1e7b3cu+zg1OLKnBMTy49rvun
# DATA rw72D/EDPAdahMV/wWg6OoW54rLCD9KJvwfriz0gYfIaeq9hEyDxHSmigbHxNxvYqhl7lSD9F8enSH3es72zPZ8ghr+fHmDrk4Mj
# DATA QBTtr739/dcnsNewBb4B0Jy+ht13eMSrgfOl7X148sxTG4xo9vne4YvXJ0Wiw5GPAYXYJRGftRLc4rRW93Dx/cPnMNT+57JsvrON
# DATA v/I/h6X49ACa7T374pC2oowDQB4KTmB21IPgESmv32ADEi//0NR3unJEyUityGF1+iQUNps4JGyObOjCLZynLU6IUSzazyTFghZ8
# DATA eImrKktuvHBePiDHCeYeKofxDVtBSzL3yLhh7Vh6Cm7U4SGsUzpJ+cwvHm56S7dB5B76TUd5OsEqCVQ0mpUPVLmT62RiwV7il3PM
# DATA XpWM7JwJM4dRXESYY+15oRCZTonAqg4g5t3CtkB+tJylNyh+ztdS7REGOPPvTJ06+Aql2BGoo9J/rsOPcjWR3Bw5t+9g4EradOOU
# DATA hNcEyEs6tJqDKE4leLfMC4eE6xJWyxdcTAozPK8oHKMzhSWkmiw890paVnJidS85X4xhXbts3T6tg5O5OYtwJqmEdcy4D8SXbPRS
# DATA dSpO6/UqdfSQTKI8GOPEEF799lRfLLqQIziUcWadvuBLZzBeqWqwT249UqbEGW4Vf3TrLVNP1EV+Rc4gUqpVET2ycTZCc3XlhI1Y
# DATA vPJwnpJvg51UquDReKmL2uJsxqhtAk5+hIikd1W5PGvulZxOkkm3oyyJxxh4C3TtKImtNH5cuGj+R1jc78e+/yN6PVWnMH+MJl6S
# DATA q+4JDnuBd/Qt086yJgvfuZXZSxblwefHaLpB/nhFvK5MkhWD3+TbZF7VPSpcW7VQGqvzNtPTN21dYSBKHdJSZidsH1g5NteVooX8
# DATA XylbT+37ibkf5SQ37GbsFfUlwOU6dck36tJpHD/O+JE77OnedDR1VVagTbk6vd1NtHywb8+p/2awyMYcUDRmxcT+j64Wi3m+8+TJ
# DATA zc1N43K2bKTZ5ROVCfTkx3SELydDwKlAg7VemDtSkISvJaeC/egSztIZlvTCC06COSY1wdx0foZVjzEMzEWLDCnfdnyPm9LTdzre
# DATA GkRxKW/3uvlkoaQjyxBdOoZv9ebsTFXxvtwLntmUB33EIxXqYCrHO2bMvU7sqlYVigN/Q13lRS4zPicXB1GuYeAYIzDx69jTUbBI
# DATA J4jzFTxcUP42t7zhUt5TCszRTU/alCPJSwqG2gmjeLGQrCdzXlddwPSUaEAfP9hShqUOsBaLzH1VQDqikTAVA+LSW8wsEU+2uSlB
# DATA 3e8XZzXKqkPbD7YmX79GEUisBsXV0BQ3NLrQhkmnsK52t24Eea5zG1z6RKJ3rpdkTQZ/EItT7yO6ARow4T24G773+3//k/wDG+Rw
# DATA /6AxjX6HYzThX6/Tob/wr/i31dlqqc/ye7/d6X/Pb34XCFiicgVD/jtd/+/7ewvn8nR9FMvzTuLpLMBYkJzQ5qPOXESU3aGTdLEA
# DATA 3ovZ3LN4IufAIpTTlO1GPnDq5Ya0y1kkNa6Il2xuNZqbGMZ8as66KC2ZL82lkhOswsiVHXKzZYMCFz/NWFy90ZWzUFQt55Kq9hKG
# DATA aDea2tsnp9Swf34fxkbVFJTBBV0GZPpIb2Zgme8fHKGi8ikobJiDnU7Ck7N9pX4TSlSZ+/DWlORTQHMQDWA2OS1fnj1/9eKpBEEo
# DATA KxIkPyDuyUzdgXmZiSv5DJNQNjkJRY+CZhvdJKGupqK7fBDTatFA9rxW82dAd3zFrC9Bc1iOGoDEJ5lakyejIHwDndfvbwULiQm9
# DATA DzWbUWHRkiY/PXtx+gSXaxPRIbEYPN9Dt2KScxdL8DPZyKGbe0ey392kd6vbjWajWVOoVgTWAPsqN/RFi7p/YJVfcEiOaSBG0+Xf
# DATA yf7HeykxgaoR/iz/t+H/7Wa333f5f6vZbnd/z/+/i39PPvZPllQSUBU3B6uSUyiINYG9R7Vkj/kCSl3/4yoAEzfHor/ouwrxeBcd
# DATA MADW+vETr4J+GT6XVXlKCckLf5z7u0pPrlaQVeyM80pNPQ6z2zlon8Um/LNp9s5/lSX5NNifcH0W/ubf2S8+AVP5CaixxI+GYNVj
# DATA 4bwnfzinpk9CetP0GI3g3Wq15u/+2H/n+fAPk3v5E/7jVnJDOjQ9oshdlQf+pMG9Stj5kwb3/kkDzJtkUa00KrXz5oX/ySd+s+b/
# DATA eNfv+59YXeO/IArmYHnskBus+sg5yEub88tKrcGQvLqsVd2eBXhxHZ4uMG1th1KEwSZoxLPrBnqYP907PRi+PnmBxTHe7vjt+j19
# DATA nIGlkS4XL/HSvnzHbzWHsF3B0ADxWHi0xY+cvu7qsHpg1sTTgGcLo1bXgVNr5DFafa8CNMAaYEBVK/xupYborLC7r+Lf1cwod/4O
# DATA sX+6if2p/lkcmjNyQxriqcqa1rjlHdjZC1AyDBLRrL6h1w6yLM2qlWfCLOVU3kSVyMVqDHgtI22dW9+eR0X17t3VqkhzVCB5/yoO
# DATA 31Cnkq+c8xD+uzvvyRNWTpTI4gB45J/+8QtTmQ+MeyowEXAuKR0FoRxnrpSja5tAZyrEymoLvJRmoD8dU8E9cmCCOY+1jBO8CIdK
# DATA O/PeJoFo6ss/xb7wdEyE99f6cqWWP01EZeFMK06DBrtcrrbRhVIastvMMC/Vm7ipGOmVdrPdaw5arXZzC8hnGGfBMJigXT/UOZVD
# DATA KiVf2bHWSWAhpObL6Y5faQ2aW1Ew2m4H461xu9Vrb7Wbna3tbr/Z3+o229u9cb/fam2H271wtD3airZbcTNsD7rBIAriZn9UMTSl
# DATA Ts6q3oG4zx2yrnTCqN8eR+O4H8XdJrwedKNB3AvDoNXebofb7d72OAx6o6A/6He2w+YIIOpuNeNBfyuMulG/4m6TSjgOut1+2BuN
# DATA BuO4E43DwaAdBVtRf7vVao1b/aA1iHqtaLyFk2mPt7e2uv02zGZ73A7aQdC1+rvgj3d1706xu5xvbd/FownLGJneH50eHzVyYg9A
# DATA vVX6ve5Xh3X/mpji4nYeY9kMf3d316+MkCwXFeBj141FylwFmOcONFZDIP3YAzAPb4Tkvf8cHsJWvgra3R4wL673WmWoeOxarREl
# DATA l3EOO/4qfosbSJVnVvfuxdGLGLTAXME6DxY44PlFXQXQgaLuakIiydjnhv4f/IGeDMOGE+JquhV8+NFeBjpqI8npr0BDD6QDKmkx
# DATA C7EH4AXy7NMl+ovgLf6gJuEQKAJ1XkA0Ql27AFCvCCUCR83wLfToVBmlWLwU04KpTQNLcuthSnFyDk0AG+eNRgOHqfv8nQHRDC+e
# DATA 5PGjgOOx+DXhpvzaU+/OWp0JqAYKawb3Dso/QpTzMBX/z//c/4h+blCEI/8SVP1q5S1s+9ZOBaYmQ1ETHpyxMbrF8jm7vmAezYWq
# DATA 9IOGULUHZkAFGXWvo/Bp0LhboMdpEGp6rDvice/Vq+Hpwf7JwZmmUwJuE7rBCWxetyqaVp1xwmSOjv3CUM9i/j25rlaCON+EETcv
# DATA w2mFVqfOs2qAZRMQ9YFgbbVrqlt6EWTiYg+slrPgslpo3WrX/fZ2zV0jwQ+mfwWL6rl0IlMpdIAv19U4VKyoWruomS1eWS7G24jN
# DATA Oy/Ib2ehrpnu57Ngnl+li6pilWrxGRe0s3G1wHLDiM6o8YM/W8bZ7Ulw83qGYa/qxunBi4P9M245pKDO85Pjl7ancsiyvyGdfUlZ
# DATA Ldyen+wqhWDDWQgukrhLQvwUdAh+vzEN5tUF8baGGVQhz9p2c7zLHGj3/LwSRNNkBktFFDDkb7jDKtooHcLqYA5drluVPLq4sBkD
# DATA bg8CsQHbrIqjgbZIXKXwa+uiVrP0EaM/VCsA6XgilxhjDDu8FZQb1cPgAx0GRt7iP3Kzg0yrJBHCDQuZLYbLJX/DhwgJfl5k6c+C
# DATA 2VCVVMafrjH0rBvDR/3wwsggQhUOUNapemGIbAZ/yNJJbL+Ns0suh7AtqVwcKI5LPKO8ill5wjO2ScCSCPbPyWyEkTjYSjZ9rJLA
# DATA eRjMME5Dd4Qk8STKLyxOHOO5ZmC6hFeH5/PbsiC7vu6FhQ7TDwhRm5xAiPLXiv9D88LTQpdKfhsK0U1BM7YG2rGaMBz4XCBidD11
# DATA KPEj6homQd8KEBOdVNYRISXGYe1EbvVUZw4/FfIz8JvTMfewhIqwhBAvapzdzxO4TSlT+EGLshXMHt/9Qds/PsHslU8xTBkhnxvO
# DATA 05zS94ggmYvU+Z1aEflqrF2tF37SMBRy8YkGBkQbUwt+0lMmxhOSTtSwplYDhovXhvGjj2CrEIuOhsECYWLpQd8uGqpIQTWs1dzl
# DATA k6EbmM4vPZmB6ccAfwzskWltoaeH1lUrGYIBtC8cKl3BVBLh+rrjr85caAs5AxInf8J9AH+KPeYUNI2xX9Rr1JY9x3qF8F2mf1G7
# DATA KL4IE7tX/vwHIbYfvFNDmHWqbFR+GP4Q/ltr/CwF7aZSr9TumBQ3fvCOiORu4z+szF5MKGQ6im18ensYWVyowGYQ+cBWENRawUNQ
# DATA shkLXLFSfEXvaFehhd4b/OonDeF/MBpqYeaJftAAq+8SlMA1lCFjUzWfWarYaW7rryXTlGYy1eKQZdPQU5FGILAvEWSLfxOHsx4/
# DATA SM0Y5F1yhDrWIMGLZcDT+NZYQRQ5Y62+ceet/2ahQjYSahdlstWRpjVrg1OKVnpTw/+c80+op7Pybf1WgIwp8ly0OWyXRBdGw1+l
# DATA fOrqolboxtByWVciFVEhP1CScaXj87DEx+TSd4nihEoRg0RNUHqhLw1dPkULSCB3BnEmcle0zAwHxx0qnKSunZw86R1r8ncu6y0V
# DATA BjVHjSAVn22FMgVC9WC93+Dha2X8QFYTrToyqbjjsv0jxEZ5a8h/9HrYIqd824nncxI9Z0lmhJ4NJSMFZo7AIAIunq7fxLozbdzh
# DATA udzyF6RBAVGmB5Yp1XM2cMn+uyCHhbE0LWrV0MF/8I2Lsp1b8httPMbewxxRZCQGVTTKi5ISPld2+CfpVgSLXylutrsCxd6VG+AF
# DATA ewxDtFXbAFc2bZBdXp+3ef8AtDGYDZdXi8qq1jq1XXMP6mi6NUl0sCHFU4b7ZkaZcEMs+cGVrIYYcITvIkKH7NAemhE3KqvC1Lgm
# DATA 0clTKj8TvIoQy1Ppjsq2DbZquIDUjKrqrRI/6yjUe8Od59OVzj968qfnwebP9zb/pLk5GF788AdPGpisSgYeS1nqxkLKOkrCw4uY
# DATA YbWw/KtF2WRGHMNwF+96nTs1IA2jVqG2fhC+scV4cEPjQAXqJLDLcCLeNhOikKCEQf0T9T7Suvm9kf/ZpFLWo/LnjPNG/BYWOz8F
# DATA gmYXFPB4+BXL9jwHbcP6vWjAWDbXGLqiLj9ZcV9AT1TTvPrk6+zr2ZNL2HRfr6BWsUxx+KreAJRz+lCHIfB/VmfSVYadXbCo4xJY
# DATA j/R/SuuC5xNneX5Rsu4aNmMOFBd9nSTASjwzI6pBkBzfzKplbvk6kwBMu+zpOT68KF0GDSaPhZRfAjA9bBR897xP+NGK5/2bTNaN
# DATA 39h0v5wxWPaNEZpEDen7Pyztkzz0T33EBxpDzo5xoELSf6rDJG7DqkbHeesCZ1whVVrU0xUxsKpGkkKnF6UxXwJNlezXuxKNh9m5
# DATA 9tkVbEirUyXslPTIF1G6XDSwMD7w/i+Qd9Dhaos7r7KSnCdsdWuEHWLI3XzlQ+momxZZdK9XHJmXxZW9Vtip6TqyrnQ0CUQUsVQA
# DATA 9qHxOBBYIll1HdZdDrvMgyyPq0UO10QvGfErCzkFkLSz9SH0vdJqCTln6nKhJ7mcME0cA4h8VTTZkpQao7RunQywMnXeWwVRoq+y
# DATA Yz8xKyINCqtWY4pvoq5JqEgncYN+kgdWZMUKjn7im9UnkpJQK1MVvdmYYobrZYxOgzVtJSyrI6rGr1+3SJZp9FYdG9Y+VXEZY4kW
# DATA K80Bq9FgWZoGOrt00OBtstjHVK5dv/UUtMmGFP2X7ALUoTBjl+PpVVzcf/v8nxgTkjF2PJwEt0g289vvNv+n0+62uoX8n3arufX7
# DATA /J/vJP/zoyfLPHsySmZP4tm1P79dXKWzLW9jY+Ml30jnczlaQyd8Ej+3DBpSCNVBETJqcN88S8M3WDsJ9mQDuvNUGdHskpie+o7J
# DATA 7OrzeDZFXqG+/izHW7T5c5pzSRMca5KMVFHSV/BVNcl0n/ltrj5i5QX1GZ2LngcPKSYK2gTwwwUyW+CCVeypOhwiDxwOUU+kq7WB
# DATA fQG0qJnV9DB458dUKqzYeYjGiPH13KbTALMmKXE1j4fInDzPi2Ksozufx5GKYINVi7lUN7UdZbUluWKJqg1AKY8tKxBBx/eAHXLg
# DATA F8R2FX+EHmu1nQvsSgW7ffU7XS1qxV1x7fRLpLOD6CI2T63WgzQBnrkK07nMDfUha2p8RTraaYnEdC/W94wVqVZ7fgeya8e/p3vy
# DATA sjhjNPBbXq05tjNPixdCrQ3SRF5lj+TKguggEpJrI4rjOX6Q1jUdM1J3oCXKPJfEJf4ZA4PvQCrQ6ACSmZ40OK/AHiQSrKAjSuZZ
# DATA 8tCeNqDPPKECIgIELeD5hWMtX6NrK7ZaMYD8M8J3fmGBVbI61FCWh0Ql/8LdYKQfKIfTRGZRZWdFaeXW5xXORrJnWXxiTdGZAenm
# DATA AH9VnOAUbc1jEM2LvFKA/fv+qeCCbrDHKl9y5pCTLXIuCIwZRcRY8qeSWR3F4STIrDIOo3iS3jRWXLkqK8TBJntBVhB5P6kTLit6
# DATA DenRTqkFwtu8UqQS5+ci8sZUXjpdzh+DOWdiFhlTB+so+F9jdt92Zoao7U1naLoc4ocIuxLFuKQMsEXkEeaoZ8N0vpC+3YkoOrab
# DATA XZyrzkoIfk3D4kQdr5+wLtC7QTSB0qrmlZCXVsROFTojGYydVea03JuboI/yhz9bJjEYRJKpWlOsmDL4onyVqV/YYKBobkzSIEKO
# DATA WTIa4BWPJsBIH0NnIDwZYL0Noyp7bSWfmOwSzhXEoBbuzd2jdBbLtMZSDJ9ayol4ec3AOQlgk/L05SGv1z4Ru5AB/fKCWlZIDL67
# DATA swnCBYGPw1BjfhGm2uBJNkRqNKQpcz339Z2iU4m8jMZaQ4aDDs3HjdDAk4KgVw2jJMMFrNRWoyj+x4/sS+KHHDykzlTCcr283/Mp
# DATA Fj3mfvnAJr8mR3OXVOy8iPmX+LsIlYsLG8/BTLLrlFbCPr11agk/Fb3EYU+ExMIOFBI9ywTZ8v05WG1K5qMpPVRSuYpaWV3fasqJ
# DATA zLut7ab0G4FpTgeFdrmO1zSFPYKqbxVhkvbU8uaKzuQXG/1Id2FxH2enMgTr9ihsIgLO3atEVFQzFPWSb7ohif0BDEUlAX5GDVI6
# DATA JqrG7zw+H5uZTKqhUAJWGrB31slyNiMPFlvRa1p9HgeTxZX9CzZZ4o5E8XREl/tUrqjVrax4SPQlUJWutzwsktm3AIJSEmZq/IeG
# DATA H2Vx8MbkjOPi5xNQEKttYdwBloX9AilW3CX7e0fHR4f7ey+GL/a+On59Njw6PhueHOw9+6qiGKUceB4uZ1g0q5ql6aJujr/ZfNNi
# DATA kWSHoTICtoe81LicpKOqfhH30ObHlZorBvkuqAbWcCD7qwpf4jwM5rF5E0k9q2x+Hb1rde7gzw8rnHbbYB+xjN5I8mF+O8Wj3NUa
# DATA X8C50A+AcfGP90iB2gNMU/CCpz1gdv4TTPMM3yzn+ROgArzmZJO9GBV4pMErvi0mXWP6BkGaplG820z7eJKBH+S7yDtQIIF5M0zf
# DATA 0NeaQ1jSEUcrinqQAVK1Q05GUaOq+kVFRzbRkYWGaQP/0wF78yp+e76zbYWvaR4Al/V6kUxEoRM6oQIgNlZtWQqm+J7Ax35wSQhT
# DATA dabp5hW6OcYUSqaaKGDsXVuKNNn0RN+4ELwexmqWRDtFdrsMk5ZL/DPpn8WDfBWtiZjX+VQBKK50JAlfw1Mxa163NJeVnXd49MXe
# DATA i8Nnw/3jl6+Ojw6OzmQ0y7uxSz6FKsELHJRucgYNq3Kh4TKNS8ndfUxEfx9Ir49O954fDJ8dvHpx/NXLNSBZfRZQjLVKo4DDZxTX
# DATA LuMENkiwsgQTSoAS+6LqMoKKaA5fNzJ1GBh5wPbdGfy3d/cnyAm+bqDwcfhBmeGiWISkffmV/SCKblEFaYzomr9Nur9z83o+q5R1
# DATA oC+ZXOEzXEGDf8X+qrULW5s1OFpRanFfeJawoF5w6WEfwtbPk5/H/o/9bf9jv9Vsd9QfG8Om83tX+cXBZ3v7XwHdHT0//Gx4dnwM
# DATA rP/ks4OK2ihqp2Ks2Sj1vAv0syQngFlmm99FybnEOz8yTo8j6r3QggFoGG96NgRRVdyTXwPyrjUyEhWVj3k1CyKCe3DQXhDC6wj7
# DATA 5OCzw9Ozk6+sNTWwNtAUAlVFfGqkwFR5rBq3D/h8M+atKMXHdiOZrlz7FZ2WZCmIl4hCc+yLsTjGSxNcZ1ugMClH1aQuLQ6Wx89F
# DATA fS419RlwShdj3yK973IUWAE+LWF2NU/x+/4+D2HupEpmggodqFmkacPfY8YdcS0nrBSTL6SkSTCTvpR3qO6jV4bV9bpkVvMFXugD
# DATA 4Oqn1hVP+SJFQ1X7NjyTj22prrZrk7lmjVRXAROZ9MeUxKrMMHg2SzepIMwcr8yN9W8A5yYhYqmycTc3OdsXPzNZEhC62lVR8TXe
# DATA OMvhI22i5XSeV/WrIN5nWAZnGORhkuySdcCvsgdqqOyzd7R6cqoFtoL1FfeDKuNWFY+pxbefWO7TspxI4z0qCEeHtO5WgFJJA85Q
# DATA xFZdB5lmsCQxL5PZWzL8KrVaicpounc2vstX1zPhFU/Qo1jp6rZZ5SOnx69P9g/WsU7DU/R6/3CXQrWgV4nmFETDRfx2UYXHKeoz
# DATA uxhc3dyWHuZ4QXpGqU7ni/RNLGVj6RNxGIziRWj1ZJVK5fxPv843Ku/untYvfghf69bA7Ir9mBxG/Dr0U/mk8P3cfGcGTduRRr/P
# DATA xl7j/ni0/Y2wWf2foae2Lm5ay2PrgASIPLc9X3kRKMvdrffVvR5vr2wXPMIl/Vt5oS9EnxIEiNWxzuHJc18hZyT6NW7LFSPF7Fc8
# DATA Wb7KEGoFJc4aRr22yzszzXS5EfZ1iOmSl2ycgtdjxfPxCHXReqx2sIZUKeEshe7Rz+6z7nQjZyXWdGa0RRnabLV7hkc1TuKIDfkb
# DATA omgyR0Vxt9fUvPGLIJe4wNqknxJSqWoIYUs0nmiOw79ox1Xtm6ujvMpiVVnMOhM7SIzeiuUTsOhZvy0fntCbLlfPysyXqvyuzFqL
# DATA 3We2PfNY3e/Tvf2fvH41fLV39nmlVgCvxPpeY29L+/AK2lapqaiG2szW86xW2JrdZFWg1Lh2Xl6BQkRjwkcWz99V6KTajr2wKnlv
# DATA R4WCGxQ05l95yYsu1AoOoHoxQhF/9f/Ah4H7/bs1O1Hc7jIS5/SomYMCDzpYgpVDlQ32zlIwd4gGDf9BxYxdvjs8w7uasPtrNhsu
# DATA VPkLlzfyNo7p0juA7efJvGrgq3NXaxSAIoWtxZj/0S6PcK7Qe/EY5UC0Aqw++dnBs+Gz1yeHR58N9072Pz/8oqgilPhRbC+R25hw
# DATA oswTw6XYw+9/ChzlQJU2WEUWMysszwksjnqqlQoUGrtks92rW5GVXga/mpvLUwlnzFQwY6laef//fvir93/74S8+/PX7X/rv/+n9
# DATA b97/y/tfvf8Vf/z1h/8IX/7rh198+Ato87/xg395/0v4+sv3v4a/f4l/P/w1J2AheSmPlBOlUvUaJcI+iYPZcj40xlrRoekEe1by
# DATA KtCvk/s6ywOtQ+bTpDfnhnJd9dd1Fjn8kRKYV2xgZCDKL9ewzI11BP3tLeAVxdrtiudVahyzRLFnj1rau48/ZjvXcq7tlHnH7grW
# DATA M+GSVsMoaRf3+iR46DierdjkXHdYmTOuGWFZOMsZ6XGYg89mt+WeptxD9ryZieAJl1I5V6p8afbn75q8nhJvXtHkVs49/ToppPHs
# DATA cQ7phzywNSvVI56RV0CPpJy5MzR1J2AnFXeHSQp60CX6rbyf6z244jhas1ecsIK9YZgSdv0yt463ShFmqWvOUvuKqEoI57556vlR
# DATA YOXw6PRs78WLg2cCHIXVF3gD1n3O3rqasobm4V0Bs4LOUXnn7ne+PZV8g/jPakYY9GrBIyYDYpamhN6xSVTquv42QSDsi8SPme33
# DATA /YO3eLoyWVB1o2wWTJ5INUSjjHBeDV2Ok0z4UheWud8eaWUIwAFkujr+xKuzggFsZnSzKL5WKHN/fYQz3wT4LNU3cdIfiArt7Aeh
# DATA QZVPcMGsUUB1dASrF37sYON+NzTHG58d4tUfxydfweYYvj49MBCWjUd3i2uUPRjQMJM/Qz8Nb0I9onK6SIYFyK7QCrBavm48dve4
# DATA BI7a45IzighmMTe6VXkA6Or77YeUzoBB+dbEZNA7myoVCvAW0nhWla/EAfG7AYzGRLN2dYtWzvc2/yTY/DmeADMfh43Ni3fNeqvd
# DATA v6vUJd8t004bpSBZAzxGaLw6Of4jWEKgGLwHxqwk5dvv+iVuYH5MoZ3yBAXJevid+YqdnCbUVWyc/ojVF4avzGn1QNSOtTq8lEWj
# DATA hu/ZUbuJg6i7hfxSHq9uSyFuLiUfrLRPZnTrGp67ruILDvtkwhJQVjNlbirKBFZXEd2u2AWe1b59hfc6UD9rRjhvalsUkzxwQMfp
# DATA XGdaN0hWqbekuTyUMXIhmgPHHIp9ux3TmtqOIe5EdjT5RlYzBCrsH6D0AHIMuFkR610F/P4D2QK1EjNdILHUJol0KmPd2ifr3lSr
# DATA 577I3+5/E4sDGq8AWlXiEMAkb6znk8p3IS4sviOLsaMwis4OXhFqS5/EaaBO03CRC688plEkoVUbTIC3NwnLRvaUeiZ6LMOdK78a
# DATA Hh0M0Bc5XKSc7Y60Wy34/Gv1+5wuKtr2LB4HdO8a2OwTvEZAFzPEXzJVGhWPEppjD+wQoetQGisBFTWxWbxcZMFkqCao+st5luek
# DATA f87FHbkWb3aA8XeJiXW0RC6eAg1qOGpWADq7HWqOb1GFwsoj4s47vyOTW9IN/VVrWjeZAZqGql3J+QybCyvJYl75aLcsQFBAS/ma
# DATA kf1Ni2YChsopZznvpQyQWO3G7SGKMqyzsmosLiDHBDeNcbPq5CsIZNzoLFEluRG/bDUxd9CSoDYaCmqjiwJ56HreFLDWDgf1W9oU
# DATA HylcOMENWzRoWtxZ8fj5yhqTGGmpm7IccO00XM6Y+oxC4OyTe0VunRUBm8puhmVKk0jd2sqqqBceVJUko9v1uxDPLjoxVjpezrVm
# DATA BSZarr+Mlskk4m/zJWelUsVn3YAydZEyZCRndJEijx090mpcGINyx/T+jeH6WEZ1/bkmU9bN/TVQlL62GnrlflYJRSpFVHXrc2VF
# DATA XJRaEOf3WQ8X3mr2lBxe3bX0ID6DX3bKRPJ81gJzMLtmSDC4CpxL2qtR7m1uo+S8coj1wdlHZ96WH8sPsJR68ekCw5Mh3bx4ePaV
# DATA 8uiXZIIBnxhKcNjXgFclu+cIozUg6eTrsxhvNZYUH0lWt/nFmji5FSPnODKPVwIMks9vC8xDUfvHQ8MOHw3QR7s2fI9djGfH+z+B
# DATA lfji+MXrlwePWRCljBsbGw9+nypSLh/XsjFk9mR62IQVVdyza0pi1u3TSY50VQZHqRQQ1UP14rnL+M0kv/bncF/2eQWt2qzeUZE/
# DATA qZRImAfiHQmdOF/clpAewCxzIyllkozVO1Uzr1pZUKNcnOmO6xZeypddg/ARw1C+1gXFRcU19Nul6aJrJC8F4UAj2nlgEuvhd9sx
# DATA THV/Rfo6zeRsvJLRjky/PyRIaTfXRQnsaF9FwViqFXxztYzj2FR/YOe+emv+vepL2bLrl+/Rm5xBypfRVuLqfhWNlDqWZIlrjkpX
# DATA vqkf0MS4T6vLlZddrRStppIEf6Wl3p/or1utUV9/G+ZVoFaXh61YyU4Kgbvrdn4Hiq/aPJYf4zF656rOqbTIb6jpfWOd87vTN8tO
# DATA mK00NLF5o54Wg0rlURDNiNSZJO9RUSO7sURLpCfPw5sGhyQ/hkNSM4ZDlOPDoRzjpqoNGR1q4QoOjb3scomhnFf0pBrFWoTtDofA
# DATA S4bDmvUmBj2HgbxSBUQieFhoFxSb3VfEruX2k8jyqK151z5DEl6liOTd88ccD7m4v1vOVNg0+VUB1dTbrVDBpyEWK1Tu3YwKR0tH
# DATA 9Ae7UkmODocnhnKZN1QihHRfoNHVLAl6iVeR39eBOG+9LNSlCkw8+RH92Aki/8/7v33/d+9/8+F/f/+r9/8N80L+FjNG3v/39795
# DATA /1858UPKZq4ejxFhWDUKZd0/PpUPP4lv6dOKZ/30FiY8PXiLB1Df/3/v/wXG/osPf/P+HwSGv4fBfw1/f+l/+I/w8b8RJH/vYz6K
# DATA //4f4Ze/xwSVD/8Hpaj8puG//78//AW2oF//M8AOzf4FfqKe4OuvP/w1zuv/pyyXX+PMnvrvf/XhL3Hg9//9w39+/48ffgF9/TNl
# DATA yKghP/y1DIipM/+J+voVfPrFh//zw199+MsPf9MAuvifsP7LVTyZk8ifLfB6WdIQv+P7H3tb7V6h/k+r32n9vv7Pd/EPC5RtkCdb
# DATA 0vE2dvyNcbMTbbeDfr+z1d/uxWO83WYcbrdH7c6gH7a2O512p9Ucj8Jmc7vX74/a0VYvGI2a/X7QbMdRvIH5jxvkNN5QF/VsyH2K
# DATA G+bmng2qpgg/bG1t97dVzuSGgaPTH7T64wioIRhFQTOMxr2taBQ3B/2gN2634K1B2O1uDbrRuNnv9Edbcb8Zt3rxKNjqjYOou6Fu
# DATA v6F+9VWnZSD0B1slAPTiuBVsBUEcjqLtUX+0HUTb/Tga9drtQdjqdUetKOoErVav1WphKasgane2gs44bIa97Wg7cgGw79org2G7
# DATA 2++WABH3R/1OJ2jDKNv90SAed4NeLxwE7XirE8KEo067uzUaj8ZREG4PtptRMAi3twaDoDPa6rQGowIQJQW/yoBpweq3ylASbXeb
# DATA rbjXHo1hUbb6nVEv6sW9rW5nqzPGS5aiZjButgFnW4MWIKI9BlzFUau1tdWPx2HoQsPsZziiKzbXQdLqllLHYAsoY9Dc6sRRrx10
# DATA u6M+km1rC9DU7gWtsL29Ne63e9ujXi+ItroxYKbT7nWiQb/fGoTRlgsJ3XM3FCG8BpLOoFuGkma3tQWzbzfb28FgOwy2wlbQizu9
# DATA Vq8PS9Idx4NBpwf4gf0DoIadeNSMwl48aHZguYCuSgDJ10Aw6JWSSBTGzXDUHnTH4TgIt7aDbgg7E2ihvz1qNvu9UasVj8Zht9eO
# DATA ms1gu7kNpBrCdh2N+v1BNyxsFFCVAQQ6LloOxdZ2Z7tfAkYwAtqIgR6221HY3QKWMOjAUONebysEWuw0Ycng1dFWL95udVvBNsLa
# DATA aw7G8VYYdAZREYzs56Ngto4qOq1OuwSGdtQdb41Go6DX7QF/gr4H43an3x6HwLE6nfF2N4z7Qb/ZHwzG4/FoEAzagz4ABTB1mu1e
# DATA 24WBbt8bg5ZzA3b0Gkjag15vUALJCJha3NwaN8fhKOwBHxkDs4Bd0Q9a/ai13QWwes3tfhi2+s1ud9zZ6g06/SAeA+W2up0wKIEk
# DATA B6tr3Zp0WttlxBnDEnfHvcFoK4r6/bA76AOXHHf63W4I26c16vcG41bQAg7S6iJrjcfbzWa4HXeCLWC4QWcNFMMQmNkkvVwDDVDa
# DATA oJRSW73ReDDuduNmEMUjpKPt7RHwzWgrbAa9UWcQt7pd4CGjqAmkOohBvnSavaA7GrXCIG41XXBI4R9KUmayuF23bzvdMgYSDaIW
# DATA MIawBf+D/dmBrdmJu51gHPe6sCRxKwLeOh60unE/CqOo3dqOB51ma3ur327Fg6gAizKN12zcQbfbK2NirShsDgLEdxSPASNxF8ij
# DATA 2+uOt0Mgztaoux0OgM+Pu81uGIadPjDSAVDqqNketEHguTBw9dIhyfN1uGiVUQnshk4X2NgghH0bh4MesPZWE3ZpB3ZGs9MJR92w
# DATA Px60Aa5m3G5uj7e2Y+DrW2Efb6Ir8lLb7Fon7DqwuqVMvY1CNoaBwwDYRtDeCmFfRAGwyn4vigdd2Lc9kO+dXicYbIGw6wHni9tR
# DATA BC+Fre56QIbmHss1qAGmUEayg2YraMbB9nYrGHU6rfY2cNtW1G3BD4PuKGwBRoBER9vAX1r9MAjHzV7YAxWkDfwdqfgekKIUTex1
# DATA JNPdKmNwrc6g2QV0xKMQ6LcXgRhut4LxFggbYByjHqBt0Gv2ADqQ1L0WMD6EOu60+u0m7KN7lsoUMFzHc7ea3TI1CbgHbI72uNXs
# DATA xEEnAKrpo2zrR9vb8F9QFGEB++MA1Ju43wqiznZ3MNqG5QzHgK9RMLoHpPk9whB1jm6pPIb/24q63W4/6MDO3g5gU8ECRTHsKyBm
# DATA YMTtEUDV7jZBcY1GzTCMuoM4CJoDoO+w54KzmKwVxp3tsi0dtQZ9IAqQtyBbR612F8gGtu5WHI1BLPWb4XgbNEggkHEnasfBaDCI
# DATA oOUWSORRr9nfKtDLcnwzvFwGWbSO0wI5lKlp462gtQVbthvCJgpaY+AjEWiyvVYIPL85HvdAoY8GABWo8qDQhQNQpcPtbgv2VbdZ
# DATA 1EnYSbQJa7FeJ+iCBl62GANYYlgMGCsMxiBzgi5wjPa42x4EwDzAcACstEchsPltYK1AwTGoaiAgx0AiUby9oW8+IGA2+GYnJEb6
# DATA es0X7xIVNtoN0ME2vDvve7//943sf6OA/xvc/90D7axo/4Nu93v7/9+2/u+nWCsimPnq0EUmCW9S/hdLByXT6ZI0jrqfjsdUI43p
# DATA yQ9TvEfwvrq/fD2n+hZn2SxVXy5/nszVZ7zoZpKM1Nck/e2LA18tF8lE1wcOMvRT6K/xdG5/55LBmJ9wsrd/hrdelDnMKt7z4+Oz
# DATA gxNMzqh8Pfu+f3Lw8mhv//Xp2fDzgxevDk5Oh1+0voZmB0fPqM33ffg0XNdq72j/8+MTutGcXLV4QiwbbVQ/mdb+lFsOP3199OzF
# DATA wfD08z1gs7sV+xaQyg82at7zwxcHp5iOUilu8ArneYqqit9st0TRaV72m6Mm2JcXV4zFhu9oQ5Zuj5yoTwVZoltatrdy4duWlzNQ
# DATA Qc9dgXBujbxeB1x5qtUxQkuJowR/d6xjmpAloflOyxWjRE9IDDjnu2VK4e/iJ8OP2mNVqXkv9346PNn7EkvL99wiGvQIFxyetQuP
# DATA CifLoioutqpriJW5ozgEOKpORQyJDNFzdcXJiC83qROB6zJ1cluJ1am8K9u2IUd8qQFmVKvLcuV9kd7DN7G6bXnHW1uUrkK1ptR/
# DATA qp/sbFqnH/D7eWPzwv6p9nHtk4qKkd57xkHuLxDmJVDp4kyYrz/EGxJidZ2HJGpi2GdBV0dWK5vqEA3lXowTPiK2WM5h82KNcQyt
# DATA YIRXSi9iPaIkB3RgPUeuHFNtcZ2imndf9QF1dtNAo0p3Niq6a2cdGQa8kybho2OZ/Qre+ou4HqXppGo6hV+tmehS2UAqtOkEnSwR
# DATA dm0C48dqFXmHhpjSVGUeWfN/7LfuW4xn+mY+WY5xmi7izJxREl6LRUdmTpiNvtalvS/nyWWqMnix7CG3bcSziLN3gC0/mGN8aG5n
# DATA KoNQLRSJw2QmD893NvFUD/Z/wSDh87ISyghWFR/aWUUoMp7tne35FamgaG8MfLi/t//5gW/LAdog6vtW+472AvZbqz3mZP3rWfx2
# DATA zveGOLP05aoisx44LxZZulIOEwFlFt671i/lQkajY8hYwSwEBcLlR7ycGV4ePq8yG/J/yPxI6FNB7NCovF2A0CLl2nlTlqQ62qhs
# DATA 1M5bF5otUnEoze50Qss9A4BAgW7KxfQGwdusAHfudfAzDFe3d5Wpkxyo6inT4G0yXU53FZM3HPLBgpvFo+Wr+P+csU2nHbBiGOak
# DATA LCdBRjUdzBl/69A5UiMPkM5h3StAfDU/yLFZHEzNWHQF3q78TKcQqjIT6LPl0A4JB+AK8vwR8FKts0Wa+hPMtHGppCjr9HULXCej
# DATA mgXWJQs4PP4Ao2+1+73tx+BKOloZX2ZsnXPDnvVx51jEJO6JdxW2YukObRE2dazib8JwFV2r446uK4VXz9VbFw/uq9ezfDmfUzaq
# DATA 2lEK7krtX1/CMnRqJhffXtaWQ+Vot2o0B1nfaEgWWnThuFvthTtmrDsle6zSU/RUVZ6S/YZrSwq3PlXIJVHU0U75hjR2P5hFucJW
# DATA VKXmualySgXgUzkraWPlSMTVMydENy9gjeGn+e2fg4Zf+3NROv+cNc6vQeWsydHRR4hDB7sIFNXMWZG1Fha5WIVGIqKM1BbZHHoH
# DATA kHOJd8DDdIE9mOox3xRulTPrwo3JSVXumGHBnOxczh0uFFxN/0e+0wjpQDHsbwgHFsozuyFfTt3hHR2QCUDV7UAKEyvhEXyMaWsd
# DATA F8WtYMkirhQvCWXA1upSlkzKJjpy8B2u/g6LMDo9r6sz8WkdXeSMzpbLAZ535WaPXDYmaY+rVXrsM0AOh9fb+E5ZGnJfXVWURJqE
# DATA XblI2LfTi674y1YLSQqsU+SqGcSfuUVRQaDmZfzqfj7gOlwQTw5D8KOUi6jhPqg4IkZYzUe7WuBoTNx/nnlV2+OLxdewHqfnVRak
# DATA L7+0xTG15iMrtZV683L/JULu0ruF3JU25ZWi1pO8uppxiveVAu6si07XEL++bm+FbIB9mfMcMvV7iMwUj9YvlSTfrnSAm8h6BTaB
# DATA 8kXVWWOp1e0NajWl0WvF4hhSCtHAsKb+mTnSLSuJe/Tjj2XmCoYdHONudfn1OUQXdOf4naRMc3o9LXbVohW11rVie1UFroegitY/
# DATA HcVRVND6LaW6YDfKmfGC7ViswHePEVkH/RVsBNuiE2MYB43IwVfhey7R3Drv71yUGISOEUjbYL3J5yhHahhRLuQrMv/euuKq64WO
# DATA wl2J9Pl5Iifx2VPbGPU6YhXJkHVNrla+LtkH6MBtfAb/wePLtO/T0c92k7TxKa7z4XGV+66VWg5AUgXDQbm+ioaDaO6PkHkH7jTz
# DATA FbGnVEA5s0yzENcwGzolk8Dh+XTBbiXbYTNIMrANLFPEMLmCVMVBoGL5sbrCBuUB6YpbD3G1M5gDiKvb4iLmBUcEd0oikrsvdTnw
# DATA MzAbpdKvfrEhpXu1l9E8UaKXsYc1Rp5UzDgNXXnk66+LPz/OA4HXjK+QqOCxUjzpgsLFGuHCQnn8lnz1NDNuUmPKUjd03Ay1Wbcr
# DATA WtU8nVcVn6ut4+76NYfNq6uaVp9rlWoWxVmZTAkDEFJ2NbyHREq6XMyXdG7AEGbtARrmdxTp3qyh3FIZICccHxIFRa/WbJzyQSMC
# DATA 5izIDuGX6qo+hw2J3ur8ESFUHzFi4e862kLdB0HQ6cCfsmM5mN1PS47v120EudLF4tua0/FvVWJkaJVlcZ5XGW+4gUnlxooKBNVu
# DATA U1fUFqHBgkJXbcNFfcg+e9B1R718U6uGXvIL9piA+UOORLHnkAqiYOOGTF25vrSLrfimiDgjpvBGXkbleQL0/XaH/otcu9m8UN2w
# DATA /UIP8AhUMLuM0TtuS7I6vuDWk7SkOXSkoMAgmtLTuH45R7nETqH29l5a563Wjmpl2plbFnTBCu2hfKI/NdCBwAU2WH+paXZCsTux
# DATA f5y3KyUanCKTggGj3Smo7+qevjg4OT08PlIDc2WPBvtEH+Pqk16lkBhHM9RvJWaFlosFo86y5r6RCedigu8OeowR9xhWaLuJ7aeK
# DATA RPBmbaq0oc4zOVVA1yywQzhEhqasirPq3zWmyOEkiJH1eyyZ2PaudkViQo3xRu6oTotuyZ21pq5b81gXGhZ8vKusdKCZuNh6Ow5v
# DATA v7tXADmur9rdnbXxqtZtDzjJOr2DIUZ1rxOyn9lit60vdVc8T8ohr7gA1Po/0sVvuQt0z9rbb9kkfGrbMoCsZ/ezjprzGsGpboSk
# DATA 1mqLsL9AZMeQ2SJLMeWzMbxKfAtr+JMib8vYVJ1rND3C/KUb2bjMUVY1UFl3vFGc+eu3zSZHukybNXWAHikCzUk1dXGS7pdN4Huu
# DATA /hJNCezjbldO9ykD13QDiLPW3XuoMM7KCXDTuCyks7b+4qPRcBnPYnXZjVe4dXXV56APUt/rblDlJ11PgzoDqM/92YcBS84Acgmu
# DATA V6Bixdk1F9qKAswIiSygG75UivMpcSSHXXorV91QPcxCb5KkhDvsqS85DHQFA8ALui4s1ZiKaC5MDpMhkUZJ+aLiWldtn+D99eNE
# DATA 31tPCjHmGgXEYagcmEpCQsrEzxiWHydvdysNMfA2MQqSZLvWBqqtp6zf0pmja44bOEUeOUxI8e3HvKedOJ2O2143NdX+1Za7t3RC
# DATA muuz96qH8qIdQptCmmj3xPih9KZmetKgzDTlNHpH3xoHBz89PIUtId9AhB+8fHX21d09JVZWnnzf35vRXUtW8Buvb5ovR5Mkv6Jt
# DATA kKOsN3tA3S96leQl3c2zNAQrBQ/jU/mQBWyZeAlMga/081VwSSV2YPEHSdMrm/1vw4zuZ0hAKeq4ewlv4noohPuyC6L/dVlVaX0M
# DATA nLymw/UFEpxmRTSZJ3J7hblH5SObk1i/K+TqN5GencoyZvs/GufiQ1HePSANZKGSaVdSCYaTIxvZdJHF1mayfQ2u6rHWkyFEQhve
# DATA ed3x4NppSvSCDteDaVn7nRQeSOeK1uzSAWgdUD01jBFU6lrveqBgQLGGwb2NCUuPbi3B30c3R5r6ZvDwgqw2f6C0gapmoBFJ1SII
# DATA gYYsydrSdQdEjZ6Uv8o4t951jPmVTuyCB1yyQGm91FTShCwDTVc9YH2Vv1gaMYPEanHt4UIYTJv/i5wxKKbefvf5/61Wt91fyf9v
# DATA 9X6f//9d/NvY2DiJsUKVny/ndGFNHFmVkTmHW2pZB+gUwITQCBqHqGyMlxP7btp70v0pXf8bJOkvR6LP6F9u9Uf0uXreycGr49PD
# DATA s+OTQ8p05wNJUgIG/Q2XV2HWSNInk3SxAJP+ibnAVpeJWfmpeG3T+j5WK8s4/ZU8LvY9SUEDK4Oq+KDkFhfujMvc3D9XVQln9Zfi
# DATA MPQ79Hzn8Y2LhFQLn1eLxTzfefLkEnSR5Qi94nq4k8Ik7pzJGjAf1QXDcecdvtz7DOsPFs5BiB9p57y5OQg2x5z8U/OeHew9e3F4
# DATA hDnwFMNVgZZ5midUTUnfmmCy/yp/WHGulVuJBpvLriVf+g8rFPxVhdCLrTJptqObKTBghwWTIZbkrvKWwnTydEEZF6s3vegSPta9
# DATA RvQagsvvW+EEnaaNUSB8yAUjDyO+qbEYd1B4taIPpgtSQ60e+e4ChvOBm3CcG1erFiAnsAhnwWVuKoj+cOX5M7KmTRNv9R5F641H
# DATA Xs+QZpcU+DLXSjS4E7nI0qo9fIPe03OYghRrG7v3DXKxR5uWqEadzYLO9SKuFGRFX7tc3uB04Sj3vB15BubOR9mKVue1C3tBAfBi
# DATA seXLSyr6JiMl7JQuAm/Nkg5y8WYw9yzeFfwpJCPQdECzlKwmHImuDLZm5QeTPGVqJws0F5cY/J4EeZw3Cr3uXadgDwb5G+z5GRUf
# DATA RM8Nd4Bnz+g96Mj/GWYo8+8RdhxPxm5n5StYOjdOoHfxIU9LsHdRUlxLVbC0Ng6m1uNJmCRcNFDMobsZr3yu1WzP2ETH/hRl7ay5
# DATA AbR07ctu/VwLz7n5cuFG0/gldYSH0F79GJXgOonpIavChdw+1Hr51oetJsKpGa5zK7n+dZOkdGOawnQxTlC1LsFRXf1o128WHbln
# DATA XNpSuQyI6Yl2CppGEFESDSj3oL1H5i4ZcnzsWlpDI1vOqudS0BKL9OH0LuqcAiZO3TCYL/ACaJku/4iREvWRQdmdgrq/1awbwGtO
# DATA FooaMV9E0JrycDqPT8QRqoclgTWGZ+igiqNcz3mSTJOFm5tpZZgXxwaQrBXkJXHbyKqPkO+DbcS5o+rmPb5viy8ZdUKz0owjs2Y6
# DATA t0k8ifgoFN5GAG/u8Psc85WxsBbhkKWWMukTKl8vpFdRdRYDLqyoC5k7KVJqqVkWrVw+d5mlS7o/Qc0MhrCv/FMv6ruzZWwwHTHv
# DATA sXiBzLt3DaK9O0ws/pg6d8FxVkT37l54WLVKL3KNTymr+yaO5wIcXn4AzFTtG/rN0mWKmwgx226u4MJBsSJOa0jLtpaExtw9qkB+
# DATA Z+sFJ254Xya37o8Z4IP5Ca/kPgKrqrrqAjlJwj5C+7bY4spx6qcqO26nQ2tY1l/i694jbaeho5AuU43woB7rU1PR8is16wJ1zckR
# DATA AFzXnQchjwpga1JUAxia1L27nJnS7cqOG5bIoJXeJ+W7TVU6XQDnDAt7z2V41pB0mA9t9vtYnM5TE2MS5z5KlzOyNB1PpDRw9N6S
# DATA jW2Gt7RgPmyM982BILwHpbyZ1+JT6Ri7klM0dvThuqMTzr6xYq/8xsVd/eNdvel3ykpynmiZKSgCxoObJ9pZLxzZE7sLdjOy/jjL
# DATA XG/vCNq9uTcc6ZoBJVz8wUvQv+9r8TaG9xFlmxiRYFsmiicx2rRPgaf4VIS3rtjhHIiQUgeldr2r662sbjalOrx6aWoFnY2X9Ie7
# DATA futxQUpLjzjVH8vClrI8rKaYNZFZh+lywtfnoRN+cqsU22SxbnG4v3FlHxcVQH4nsN/Z3hltKgsxPNXVg+nWdMVgC5RSqX0b1/o3
# DATA LsJrm0TfpKAvyx6Ma/JVTLvKcl3THlmtVZ6XFWDrdWVDPuDLVpLaLYsrLmF1Vxt9IZn9v55zWBdp+B2O8UD9l3a/teX6f5v9bv/3
# DATA 9V+/K//vFxJV1fmAwjnkIi92uortjwoLWOjM4O7z9xbqttzr/q37r8AOewUm99s13mDL9yv1Wuz6E3zQmdRWOcvFXofdYhkKKzGa
# DATA 710jTff+g8yUmHS1nL0h39sCeOIkmI6iYMc5omBZezWskVGM0DJEShGk/twjR/y8pEKGCnlzqGoRXAI/ysH2UcqPXN5M8zFRMiud
# DATA 3dLyqcETVZiFLwNZVfQnsLil72n+uMlOivVdWNmscrUmJxlyRQA6QeA8Fsrj5zDH+9TJ9//l/S+5trcq5P338OdfPvziw1++/yeh
# DATA zM33v3n/d3iF/ft/xELgupKHwJ9bB/0KV1DL5Z/2mTrzTM6nPqLM/N2DM6Ba4zIDKj2OBch/88AMKHGatNN3wXmF0rovdvyAiDRA
# DATA AmXS4DnxZ3ORUCBLQVdw8k1CyzkuMCgH5qo+SwhKTvTMQtxqetA8Qccb0sw548O9pxxH4Z/JGSG4c3yYHLAl2PRpcLpQJpnZWdBp
# DATA ZrfEGx2ShdVQfnjwLOD7/0vhleu5E9Z/8+GviKSwkjt8wvLvH/6KasJ/+E/w+B+o/Pw/wUv/zEcGSwroC7FYINIxBLQEgLmpO2WZ
# DATA gIJp1Osg4QTZFD7cPQjzf8HC879BIn//d0A1CMtvuCw+lqUHSrEK02O9+/f/BFP5BXz/67XwEskAhHUTWSDYzwtwX5RnhMl1Z2Mr
# DATA sPROj3K3+Q428d0m2CPLt5vvsMO7BnDuxuXPK4V0rLlyYYzvCWJZPe+8Yyh14b8LNRgPU1mxYkzYgC7OoyVQJ5Osh2xMOOd7H5Nl
# DATA aXMjWAhYhl+9/+cPf1Oyi/+2Uis7d7XmzvVHouMPJRpW4avZiyfizfT0hZvswPimU2NG+7fv/wG+/PLDX/r4Bz8AmcHs7uVZjz/2
# DATA 4kJsqgDgbWnlFQBULHBtJ/RRRcK+8axhS/2NT3vt1zRRvh2Cf4a5/+L9P8P//Q/23r27rey6E8zf/BRXcq9cXBUIkpJKZUNCVbMk
# DATA VhXbEqkmKVeVKQQDEpciLBBAcAFRNM21nDiZdFY8naRn/ujVs3p6snr+nbUqFTup2C77K0hfYT7JnP045+zzuBcgpSr3I+50ibj3
# DATA 3PM+e++zH7/9xQJrjaQYk7sg/ca+kUum5jX2RgmunngeItbSc6Lp+9et/UIdgBVmn8VKb3Q6BIq+gkdiJTgM+DnNzMFkdKquRB39
# DATA SWc2GTA5pS68Y06J+IqkEyqnZx8IDM5zWUD2YoQYOeIvmBD/9NU/qr//9tXXiZrhX2L6kV9gFhDYib959VXycX/6yezAD+Au11OK
# DATA MVCMKyJyZRLBAYvs02tEcNBgajdu3LrSeeHNAAP4acUmYRFQCyQ6XEWt6eE0FPuchD5A8rKmL/FVyIxLIr+VcWqt4EeRUf4XZIi/
# DATA 4EWinCqcAyVRC0VnRJ2ZBGtV9DChWt1QCt3dfSl6tX0jKrGmVgln2offnAKXDxgkfKsF8tC+loXaOHYtOYFwwhsXWUPbWY/zGzfw
# DATA pRMVwx0xUglmYEXBw7zTgogXDyP7rgoT603h0DX1zoseSWgCt2TT3aAa2AItWpwdqkb/MAXkjTFA0zjlVlQvtfhUbUE3oYviG2cE
# DATA hMJAk+e8aHN+UPPZqGBygdJAWrm3/iYUYRR9lWfGoRUkm6niIMXBfqSUPz8T2GQ4qjnuAI7UyWNy5M6FagG9W1BNKJVGRv0fsNd/
# DATA ogby1yA+KPkuFD3Voy8VWfkZ8qGvvCkB8VV99fovxFGEh87VCOmNgV3sH511OE6WgcbknulHrtZiVIugmOx+sr6sCsXonhC8v1Qr
# DATA SaRdEfm0LHCZOphOmkp+fMth9mi9QJ+L2UnthGLdTWZWUe67ZbygfBe/+jI6eDVuWKt/h3LFbxLItAUkUz347at/FnID0KjCsXMu
# DATA GNDPormjU6mJyPiQVYKjeb/odA+K0WA2ZWf0tNFA9yh8C0CXRUksv+ahNQMhgGEBAidAgwosLoCpCw0KkWp3qPli8fN3uP1/nkQn
# DATA 9pdpdFx6BMVCTQNv+xKYGOQfU0fpLyEDGh2nSzWOLYLO2otxB/scOVHEoAlSo5Pw8rSyOKO/Hk3CXR58rGEbon4I5TOviIZT0Rzh
# DATA Vpd1zMk17mh47nTpUA9UAAij7y6mCu0zyaHrWbt9icOHBMbIKUANfwHM4dU/wEETFNTQ3K/hRoPHUoswpRcaYnBIHctwJsTAbDrt
# DATA YE1lRdF1Lann6svL95k/U6P+B2Kwr/9X9fdXc1baQjqJLksUDe1UKW4FnvpVh4hJNafgKvquNn+N/yMsK9zJ1LL+GWlm6NBegdvg
# DATA 2KQMJfSeNkSZmKPLPtmmXON/wd4reeh3kvsDJbH1D60RFDTYBbrQUVvMZO9aZ4ieU8rI9KweJlF3MBidkg7Qn7i6nkpz228bn1R2
# DATA XV1rXzi2fN13eyLNI9xw6K3AFwVueQF3JszK+A942v4JTlfZ0dOCGnhCtJyWl4J1OfdFaHKnWHeETyUljArzbrtgCR0PjX6qz9BF
# DATA fFmL7ou8VyPlvrui169fvw89wrVR53zWHSCl7/E9hb3kh9q2MT3ugsaCo9vIcdFSVzCeuDzBgE9xrleLRxTKAnj8tZNCOdSLHgaj
# DATA FP2kAuvFShXB63+RKoz7FEz7Oy0JjVQpdWiULvyBfh5W4CQC/t03VDLYfKTy1P0j5kIFjaQ6cgsoqMoElssARJWyolL/EDATiRUH
# DATA W4ErxYT12NNixY0KmCc/cbzbosX9TllqSjhWmrbmfvMmKglq6cFgdECJEOjqU+IBQwxyQdgpbyYuyzhb8xinK6sE4Fhc6VJcwIRN
# DATA q8U4wxr4waVFtd+LmOYLLHR/94fAzMDaLU2MPLk1Vw6iXA65zFGcI6BcQjj5djN4k++NE0WrNY94UlCBSVpFQmxz/PBS5LNvM7x2
# DATA 2n1W7TNkDKKL1Wd17OnvIxe5q26rKqn94BYbFqo6Fy2sfUOvmgZdB/zS96RtjmwSoXGmRXL9D6gKMm1H/ZK1mlcsGeH/QeiweRbk
# DATA Y+dewVExnWrGwVH8FOqBUj2ejJ0c+gQiEav1K6rzc7Tzb7kdtEOu255WlvsTp9WTkXmLuX36M6NPb8hcPDUifgi7y1CkgPf6dRMN
# DATA KK2ZRXFykuwPGwczQG0pqb7IS+vRNzV/ZswVVk9MUHUsn72GsKlLQEPyDi0BFGH2im3iiQp7ShsFUJHw+2yO9y4xo92zQt1oNl6q
# DATA +93aFX0OnWxGvw//v7W1W2tB/Pfq7dur/+L/9y35/+1NusOCDqW60FIOLMXIIP6n4BgH0CbkE3WDtcHeik6B5DyaTaks4oqoIuAz
# DATA 3h0Ui6d+OxyNz948qVv/meq8+TXtThePJNep3iYDELkJecZ9Bm7MYJnF/vAzHFFiy6GapQ5/zYb4t5tCDg4y5WUZKkY5hcAqOOx4
# DATA i+6gLk3JWhYNhmFjFKnWQ6WUbWJUXrYzID34hxnbgCcwnrstMdN/omiAjlVQ3BtWR8mSh6C8Sh4Z8kAyr6WDVieynvT63WfDkRKs
# DATA D0nnoWRnhJ2ZjpLieHRqNgoSOdwoKM3OuCcUQIY7hm3f6mOyPOGrejIa0+50YhIZwBGnkHJ8ybuMToLjqh/om5Z1/2xQpiHzshJl
# DATA zp+NRbQK4C3yJ+w98s9gyHNTneiRUTaEucl7wh78P+qy8M+gYQsaQhMguKm4bm3RtD46nZCGO7Ixy25/zDTBEUNEyU6gx7j5Zr2u
# DATA tI9Z+yi4VZA++2vf7UJdx179znWugD4bqFh1A5t2ughgIb2G+UCYvHxyk9nkfR3YnDXrPlxPbGwD4xyLCSLXDPUxQpp3p43dzuaj
# DATA 7QcbNUI6nnbgnfWZhYJ/mKyOFFssh6YHpzb+WpEWuHmP8G6bq1+L7Jj/hLfUL9Q8qisp3Tt/hT42vwUd0u/AvgzLoq6hv1YzG9zJ
# DATA f/P6Z2R/h9v3P5EfIhrsf/3636cuEGSH55qvqjzbjpNFCo/Spt2PAAdKsSDNhOCfU9Sr8s/kJzA9a2uYoPGFumuBWpdnQz3AKybB
# DATA Tein6refBCTer6bVpaoJLQ7VEehzp1CuG04hHtwDyJ6BTkW4yubqCWp7a1w+DoXNWQVgjxyNQK2uiU7BJC6QH7EhV4HI+2n34db3
# DATA 3f1kdKemyM7Gx2ER8/bB5k7F293t+179pRrXxQkkbDukSl/ApvuV3JJkIxebMu5IWNE/ol7yEZ2q994jA0fp4bnEwP5O7XdS7vw9
# DATA DumXyes/I6IGLrnVA1LHCb2//5H9d/VEwEeK0qG9GRRIvwIPXvWIXN5qooE7q0qA8Fr5KoH8HcbJozseD846LrWjfyAuCy/yDjvV
# DATA lxQs0izJG4JyxAh0SKOCLA1Ufp/OcbsOz7c7Ow+2tx5+rs4q/lLba+P+3vaOebC1/dH2w4fbnzKYqryE8vlQxY7wdNg2HStjzTnz
# DATA 4qijJtJ0iklEu57oJ0Qd2s4ODwmytniZipgkiYqIKMXTTF2W5n5FXoLo6vNrdjeAXQEEmH2dgPRScSFDOG61uKJx7UVA72KzClNO
# DATA 2Hz2rR2ungBCcMC2yKPfn4+lKK6iqvxwoKRLp2WO4TFXCvZXFJoPEGg7/Z4EcQ+iC0K9mthNZFikdMCkesl73AzX7cykjfaGNrpD
# DATA dOfyVpgxNBieWVtaV1DfR1aEupbWyTxRVTSjlEo2msIFJTefBIMsAA66xmMAANqIz4gj0UVHQY5VTm+ZCXu9Uh2OdUuMZCmoWr0K
# DATA 6lbPZOXOYuoz56lOF5Bo/oOikH+PEiC6Duq24XMtMIa7JJPynb1x+GPEebadtDPNdliIpoGpCebQhBBBCdpUs6HGeu2lhgLlXgQS
# DATA GVPMz0XkOSWUIZX4mqwRiWJMYEP4NTlQW7MJchV03f8HdDBEX0IUvTGWJBSZ69TDOjjD8l8poDST3IVP9lPQF+zyQ+OWypjLnWN1
# DATA LdS3OBNPC6TC5TrCU5sLq7nPAhkY3+FDdc8G3Au+d9NHaEVrrlAOGnpCQUfakx4uPu5NUVXQgC6i/VFNO3Wxol3+ZqZmQVup4fdY
# DATA XZZPR5Oe+a1uEvNX7m9sPMWfSOWJa+pCxvE1rKgSB/6UPOCJQfwUOcJvElxIJYhw3BKI6q//Ak1O/1x+ATUgY1ZlUatB3zFWTy9T
# DATA nYcHewH++uNZDkiv8OfRpPvsxKZRccCFypaC8Yo0TpoqwF4pGisGAyQ7+fBFDVSynLxbAtQ8z8/4qak6FpXWnarOQ2TaJP2j2gfN
# DATA /CWsyH7ydNp+J/sA9oENtVE1cvQMvL7Ratz4V6kko5AuOwcld41rJZQgkKIajzy6Ci8IsA6SBJjyFDKadJrQfaAhLbMVdWVHg+6z
# DATA ooVVVtgTuH74R2dC1omQMbvKO2ED/MqB2lWf84SPJ6OXZ6T+pn44h7SePO8Pe630sNvrnaVW72LmtvbBvWsirWhjuZ25k0vV0fzW
# DATA PgjKsoUTdI3g0YTyKMuahobU/ATuw9EQ0dL0h0suGhZIELOhXYZhbB14eLwEZvI3pVOY7pX+Cx3boeb3RcIhF1OLtwzMGoU+PusP
# DATA HZ93feh4h8CknGR/VHta3ED0+wmab58W72S1/T+6q/Zq7W4WQEcKbwgaDyczxH/UWcIFoKmjRzcRc4/+vtWmHRezIClRDLnhqnBY
# DATA HUpAFj+3Oe5DgRQDIAngU0F4DyFgINnjKdMdkYDvOIiK4tRxX1Rn8DaXnqcUiUqVwCP+W9d0rmsKs+G4wVWA73FEQVayJ/R9xOFk
# DATA iPydJ5SqwPN2jno0rMqN9caev2M8LBq4aaCBLFn2H154l1ucR43nhtnaw70jswsWjjaRd+p8zvN3wFTgdgkc4hcoQPwSZAUUEr7G
# DATA a+Yv6MmXIE38Dn0VvlQSxV+rp79BpjPJIUYiJwpyV15i8CIDlxgK1UCFknnz+q/ScjA6k24TAHXqiVDLBHIasSSjGLZKOCCALatP
# DATA MkdSPWYJEyo3uYWClOVBfp9QOYqszOjjsHuyyn3VVhvRU40mK8gshrnAdZp5bAKbDxJQwV/l559ji05I4+UpZo3e47333itvAIHY
# DATA L+SKqN7rzJq9vo4AMevB1KMp5zqyakvxWTH3RGZiuqHhC4QdA/s4CpJ1m43DJsKbsQ8kliCpGT7ksF4EDq2SKUOIMlPnPv3lwLru
# DATA 272G2l7bIbgR4Ada6+HBijFTIVwxnGTiYAS76ckuWvLRJhEUfvqT0RBvxDSj6t4wpWzcRUQiKglz4HkCAU99biZ+XwvwsCToCyZ0
# DATA L5rY8WVGm4Rkj/zp1y9S4VaAS4lazmBZqS8gr0FXbFaethvispiUJ442gHNQ91n3ie1GsjZgIX1CrVzvXZsjX34n2TvOFcctpone
# DATA dXCaurPp8WjSV6eu/yLnwMNhfgqdusviLGUTIrvXGABZp6NRmHPjSJun+sOyLqAmZdJ/hvirLfd44YIILboJ7KN1rwu65nuBRMYP
# DATA jBc7sb+81ibAVC0ElwnUJHgaKVq1qLsalZQd540onRF3AVvTuWqmSet24QIT2uUv36KS/Lnd4W/2nfJtdEqHavUhBZsA9goIOuMH
# DATA moduHnSBPpryQSKQPcUwf6R2/TIGoVoNCT9GAZChAvmROhxeMKmtxJ6gOru3izMFzR2ldU62pXupKQ74esFx5EmnweCdngcCY0xa
# DATA jmEYO5YJJ3XX34iNyTUoqsfK/mbpjdS64muwwb6ShSbj0YC9wfCZWoBltIPP2L3QAeaUuhftFR9BPdznBOFaLVFPbghdC6jG+4do
# DATA fGZ8FPc9Ou7uajKJBdpem0g6Q/IrHcBprJLeto3KCNHwjHt/BRXX0G5aialdmSA6GRdM6GPgUwEnoNvZ1x6/B6PRoCax4vhvGvTu
# DATA lFbBEA5OuKVnG7YKCjVIvJuJbh4/a6Ibh5Jn8jH8UaNtJG15OjTZWPPcD+i1v88n3IWmGYwdcMEjLi6ErAGdBGLIAjT8tFidmrrS
# DATA 3uBt/ZEvBnrSDPL+4GSBDGDlnIU/YZKwzG03zk4Gadi/WkUFmPaxMX0Jh4GM0DhudJT1S2RBztkKD4fIOAJrLUyn0Rvk4KISquy1
# DATA Ns1V3tfBHaVzkiteqR+ANR1lVPkbmAr/7g8RJFQ+Imc1xSkm+Wl3MGCc5hv87WA0Gh90D5/L+kDz15nkNIuOucto/ay4Q65PNf3G
# DATA JvE7G2M8n2zbsBI4VMB0apQ61SnE11StO77WWlyl/X+pC9qvwKT++i/YMPRL5yJmLlmmLbjGoaJPlQLdnwvGANZ8upJB4PxfWScU
# DATA uy7O3QAtqJGuY3Ir+4nR2cNEA33Wog4S+8Fo1jsadBHXMX12CIQgW9Cp5hcEd4TaT0DUMTBZv0Xj2d8new93Swallno06RnVNduA
# DATA FjAzWZW93poLT4n9wswIYNQX07yLlgy4GfS6A/Xlm83AT8kjA3S+fwK3dLjG++PX7iamS66hAfq8q9490n7ppp9m/DXnPJnxOYcp
# DATA q5wPbBcxYsTA54/7/0S76BcEs4Mj/mRv7/EugIjAH8s4/l+gzQIBIqR2+wsPi0RvDjCb/gLdU35uojDKJ68EvAzGuuDyLra6oC35
# DATA krX7X1et7ZehBv+L13/udxstHEgqBT2DnzVDVs3Gph++HiCyQx5T/rHbt2+xCPBy0j2LNiJpNcni8vecpjapMLf2XduchrK1O7FV
# DATA upEJz06sAy6ZX1qvGbaFn+hh7G48/Gh3b2P9YQd3XOfx9s6elta4StkNOmORFmthp/W82wcyY4Lzyhu3PmtadvOG84la9B0uoqU0
# DATA 54xWdjQ80ujc57e92LHwWhCGGAxmhgwkzqYky2F33MeVAPnb7uC63WcXPoIAVocG0luLOV78FzKTvf6rZP3xZt05WQCpwhgrXySf
# DATA qSYDtxyLqsJuOa59PbY1MK96xZ7C2z0MYpHuH5n+2/mLVXphDbv/xDg4wqxrKOGvJXVlSkj0ddfjATxAd3fA0L67eqkB2P6rDxfp
# DATA Y5TKm2jV4rg7IYvMHA8QdgCLeXOgrObckSIGeKiVvBB8MiLySGMEpi+k++X1FV6Utrd6K3DgwAK/FXvJswNoor8pHYzRACajZqzg
# DATA jqHbjp7kWsbAs+buBTxpjFdydCqXvPgba44XEyArfTLB5AP7qRr7/mr7cn0JWpOzDGv1gIYZ1sUrSb4AQLi4ZOZ6YqvJdOX1ijmp
# DATA GqCQAGiB3GnZD79oO5NR3SkjZs2XM/6jxZCKG3oqvUEayau/Q9HjL9Bv7QtwOfglFqcAXHK10Z4KgEH6NX5Kz1lw/YIf/sqActGU
# DATA eFcu9RBtIPCSlinVs2DvaS0zG+6dxQjnjtgeC94Np+j/xXjdP5VTQ16diMBl3ZzJs0KwACD2s7HwiaIH5JbFJ27ZgV6dkyWcvudk
# DATA 9DrfPHh5ysT01qyCmhi89ZPvNEI/a00jUrGmvOGkaurUE/VfcJym7d+0d3VX60Ia5WZyfoGJA+E2ZX6SgqWZ7INycXwMoM1N9Qdp
# DATA AxBnkwbC3aIf2YVAha64ILuCRS1+DYvfRmTaFZZgrLDri8TVoq7ntDVHzCQjmvVNyF9OnZaFZK49/OdU0T+KjeFay687Jq1BMWdi
# DATA vHBUVBZBFR/xCqSeoTJsWajs3A5cBIaToDeqixW9KeuRhkmHTz/EjrWCqklgXIeOtdydQH4NR0fqb7DI8JXB5QrX4pSdk/KEMgOu
# DATA 0LnpvMOW9WlLoylBpXOcBqARWmlXFa2OlVdCoEh6WmlVlt1y0PxYpTO8D8XISurZsPcZDYh1u1GLgJnKjLH1uXIdehW2qdNTvYQy
# DATA eH6WyQ+mGhqcRjPvukH18jW81LJpN5pB36knHUEIjiZ5cVzTwfmm93VfRqtXWE/9tTLQF+R62iE623L1iXq641Xi6OBImm5HXgv0
# DATA NQRfX7yH9kvwPiEY/P6wUeRTzptSSznjDlk9XIAg9H0ClB782M87Cdnb8cI50xYFepZmnnkcSzjmcfrGJE8Ff0ByIExNc45YIFMp
# DATA cbtqj6y86E5WBv0Di5S9ogSFdPGQjv9qtCpGCCCI65+Tx/7fUxidwfMwvvm+onbv4a6Snv6zVNuQsPRLvHNJOexL7ayp/vvvJbAe
# DATA zrG2Y5ynoIMGInPQxzQ3KacwJS5rz6Q67Yf5BBKpqjI8/83SqUH23u11RsPBmb5YCABKMLoN+j/Oex2zXfZ5E1QvaLW/ijcYYou4
# DATA AUQ61BVNdXlDOmMO9stqWw43sp0uqrsU2d5VYwTEKrE32yJbLcRZiIlyKg4n1AzdPS8lu1nRLjdzAmhEuEkL0sMPDMINTraNaDE7
# DATA iOfVBIv53+kkuXhhti/3qULEReIF1JdEZAeyJFeh7jZOIO6CMTP/2fdFw5ixP0dV79fg2q6vNb+qDK7hI32XPNF+yxjBP6dbCvlP
# DATA l8y1k4Tw5Zk9BfPo976hou1oFfs3CYDJsZiaecu87dTRvm+RmXXUUfE14nX2nDFLzMpo3hcQ0JbTYPI9s7H3013ugbvFHYvyIxys
# DATA TUAitvqDHKxEKPZU73dWMZoPudks8BclfFHsJZ2FS8UompAJtKH93NkrcKMFFsC+9vHt5ePEOSvH/ZJerqrH4rhwzk0jnKkpDd+W
# DATA 221ZiMbC6xiPhWK9G/sn6/IlkV4v7z2GDYrfAR/wSpCVX20sVwiF0vtzPCfqiZBa+keXFuBKVm1Hup8yhJbnqKpB6f83sqB5OgkE
# DATA 98UY81DT8fUirPsrRh134b8Cg5M1LEVGHhuw/0YLAfi5o5+FkuzRYlfQ2xtUm3akEBKm9wLrCe4nXjByGJBwGf8UbNrLd1HavTd3
# DATA VkEpnrc0/mXvJfpgSsGpRs76DfBEmXNTERcq4QoFvpsGJyBQUgu9RnzZXDOyq/GY4wAc/d/l7TvBIAL/kUU2nGmBFSDV2pYrKFsc
# DATA x2vZousfbtbZyU9Wln5I3wtxD2i0PVSXOeOpx4w+rcDmV7/UgrlOKiUrZAIE8mfdwzOEpJjGrI3RNXYzg7ZKhht0Ojp+bSrqTA/H
# DATA JWAFpiWRTMlIiTSAxbnzf4rBVSuyvgVd98MOvvBuVHeBRnNoNdPx139rgufAyucUN+rsL1EOkBpsrdb2YyE4BR1q0r9CyfRPXSOa
# DATA VfkZI5tjJYwbROfZpv/bNB8qTurH4rponjzxYIw1olNDzJeOn4ttT+tZtqhOdZHgCWMHDE515FndO6sRzSPenHFrzr8nOLjp7Dub
# DATA agEBK/EwmOHRvinZljMFNFtPFznhesoEv3D38CSn+4gIbQgVRMQU52uIUMYlZN59QkM50hn7nEt1dDlk2rwSrRGWcLRGjKFSojWi
# DATA lm1B50RtbT/Y6Kzff7TReby+94mzDmYcePHQP67pi097sbvrf2XypPVIUqBE4dE5Fe4FFm3gq2vzTPHkb0j9czvl6o7wV7ZUqafX
# DATA 9YWtVLZA2allC66AyKdZxJjO5c91Yjr2rKeLq465C34wgWlIBj6SiaEXXsPRcTmuhCY7shDUqY59x/wMh9Kx5DqBRufpRzvbW3ud
# DATA ja0HnQfbj9Y3t0APJs32YuSP17c2Htpi+o29mYNhGc6bE2yvHnqTSHFHEDGvzsUc03w7c04DtODdJ/SgQys2m7p9aQB7ea21qM3c
# DATA nbP9dPfJh53HTz58uHlfT4VuCGM9w0hyF/e6KqJqf0iu92Ze9l17DNKTIVqLUCtx2n2RL0dwfE1Q1pJBOo3s1cjGEc4I0X3DBbVB
# DATA TErHLQLHkiJ1S/pQeZ51LeNTVU5WShY6cDULdAThtVB3fDwaR3zV6siZ5/pSgeKxTHqK3Fayiv67nn+ScZY6/lnA+EoHt+ho3eb8
# DATA 4ZqehcoUR9tSqlK5tA5ANzg6HeY9p8FY7IxU6Lhf1OPHJKs7Zr52Jg7CHEidK5OwGAFqL12BSn2bZOI8Qs2aFbTswl1q3mYBCX2k
# DATA QT1LFz5eGiIwS6gPrh35ftjkDALup7n05m3MX6hvgrO5xMq0X9ZJjq9hL5j2Pjrb4K8MtxJ9HwsD4lJLgRZVk3OKZdQ9wJBUjn0V
# DATA OEgPjPOeYBYenDyxUBEKy3VemGTwav/1OoInGae4shNKgpX5guohl6tWIj1oyI5o9HBUBjqIESHVYlt3Nh2lfhzqmztqyHpLI1xk
# DATA 7kAeli1o3JW8KBesWI9tkWgX5GGlntPccEv3+MqhA0FgzJduhuZf3i1J+2VQGjw1Smo9zfRuRTm6hf8VDhMtx/6sGAHHeNE/KH2D
# DATA I0XLd6sI06fkk2n/CGgqb/JWzaF38jBkc7atIQ+VzeyKfVW00jqjapRSWUtIMuvK5pyqUq9hWc1jyjPO/gxhD9UuvK+rbAWNYCAd
# DATA ar9b3FHPiRibrh6DdJZD6lY2KUgN/YmJkerMq1D3kbzLbtzgTz2yhTMh/ZllHGwthUTfh8fgnzLOT+BMjSf9F4rA4c+sNGAz4gyh
# DATA /nIC+hZ2e/b9sskXs1OG0heDw6NPQoQ4UxHji5jfVTAjpiQpdLvWIFIiDnA5tMwgutj0jNsu5dcZxf5jRJxn6yF0mY4Zknt1Zsjy
# DATA ik+uKCPMq+hq4kLZ7MVuwmWCgFzGtkWK4l5Wx9baL/0L8wJjvdZaoP8Rb0tq1YYX0APXSseterB+EVyk56g/8ZwGRRP6R7YUT0kV
# DATA l7mpYlfq1n26mti9oDEmLpzPX4xK0f07yUOEKiOM/lkBykRIH0h8okjGswM1ouTJzsOEgKApPSQjjhHwpprhSV4UjcW0UhRJDnnL
# DATA J/mA0g4OmQTw5iVn8VI4Ff5sDg5qaVK3MoswV+tZ4Ia9seItkj7KHaHrQocUbendeLS1/un6D0B3C/oxNXUU2hLTO+Gy6EYyB+pR
# DATA UYYFR1S21XlEiI5p/r60TzB/We0WHBZqe4b0hY5UpBq4lMamtOlCeOo59Cmq1wvkG7TNLgljG8OwNSzPVFoCZxslsOajrMTr3Kfl
# DATA 9oN2yK+92pCRgNe0wRNj6Anbse9AsjiEXLEQMQWi5h3n/YkF8mGhmJDhXk4ZgVFx7jOmAxYryNQDDhIUgQKOC+bxsknt4KBh9Ie9
# DATA /CWBYWSxedZDPZ0ommCRYjzfZ5kLmCxMHhyOxHaSsDhzkWAoyxhH7zt9MYNM8SrC8MrwtwNMEStmgGgpZxkngckL3h96+h1QiAVW
# DATA lXmnHCtGLunVpEA4o5SDqepP1ZnbnKIQK7/LfKyuOLCM7w+knTEMKhKJ/HGnEpRktf5G6OgyF9CRHXBQ8MYJ4bQWYQ7YeB/NAFgj
# DATA 6TsWkUWDphpu4fy2HUueWsTIMm+4AIoIQpLGBiToMF9Wh3SSSzyhXj4uzI+DWX/QYxgmdb1AtQo4klVgbN6o7afLPUY+52mi4Amq
# DATA Er2WUQd6g7K8ugkivAkKuG3ZbEWlN2Li3d5ZFf4PQynmHKqjY61qZBcoR0ThVH77kKoof5kfzqbdgwHCOG2m0WxF4KlNcFW4s0xL
# DATA jbHaebAy0D5NNlomlsekDUcCBZYI4xNYYoagdHFkxuRKlicm4D1MHmBzPTXUhGKOtzrlz2SoGKAso9m0dWt1lVXUlN9NfLhr/txw
# DATA E7ldxntUmnvJe1SisySvfkWOE8s6HP31z6LuyRbb5SuNo0nJVtjx+R9RkQMu0r9WRx2TPeF1kSmfkieBMMrsJhw6WI5WTlSPAvva
# DATA dA+HQzfIaSWhzry3DNXSjZzj/rJowgiuj+8oIsZrHcQb97PIfo2EhslMDOpgwqq2bbe9MDJs1gaRpSboKVuYhy9oYJF8WaAycSgk
# DATA RmG9OZe+GuednNAJVFxQ0snUNdlIojXoYZJYHIfPyD6kEVEouZOQg79bMWB3mGi0aNB68Vhiia0k09fMmqvgSjNHOSRwIV0AxOA+
# DATA Y2KSrNcBVRBBjeVhMKynzXZRRLACqd7GbIi+2Cf9Am51ndFzr7rQKurKNlRNXWDDMhys1wkLE1vX/TuhJCZEtiN5XsSpk07hmc38
# DATA Yrs6V0ByA48tcWi55CAivZHTBUlrzJXULuygDnlxqhS0iiMGbjmnSRHZ6Jw07Ydfwn25PfIdzowucB4diMoojriHQEF4Ct0mZMIe
# DATA HoDQyDKc2fP8TKZBuSQht7k1RKS2mcdF8Mg4+l9bDbRj0z+hLySwrH/nWA6++dNq9QwBuDIfUAni7GItc4FqTatu4FrLJwuLxi8F
# DATA CfmcRD8IuvDzeal+Ggk4cb76khKLazdUdmqFVGwmIsGx2lz5wDgC1WVoi+tihl1gYyCqK8nE5RHSScQPeDqA5MdjcNnqaxYZGIeQ
# DATA zdmHdQIMpsIOAOo8A4fvEI7ioM1yWZLQt3zZbQZfFsgon6gfbMgx6cNk3zeYKLnG0040yLmolrUjSg9yR5iyAvxcT3nTW4F6IueA
# DATA w0aRw4vHWUPE6Kkv1JzKkpAnQ5a4CC46ix927fRKqgWD8RyZZWezikaMWiLKFHWvUKaqGynPZudzGEJWcivTWOXX9H0/TgBCsSkq
# DATA /rFYpIU/7FoEhZlqCoBAsjlTY+UvsjtKuavu+h9ctqo3q8NIo249gVLJjQhyxM02A/pLcbC8aZ+ixUpS9Z6cGYy4YhD0CuRg+v+K
# DATA r2ICD3WLHeSK8HrMKjY4rRTSNlJHhnfhaZsuo492N/MhbS+iEOOsnDVHNCQzzTJgcFbBxnCwSmHdKdRBfOgAYrmfGe+AcqRwqskf
# DATA qdHHeRPrl4tWSxmRKQhI9LPEoFo2N6YWdOzgH1eYKvfTN5ssXddbm67556xK3C6DFF9QWRqRL0x8X0u7gDejt2WGI4d4YrwB6zux
# DATA ox3EKAG0caB6GquTf+hkilTaqq9X8unhCpZasXGBWKbb646nDADvRQzG74cLahtKkxU7ulqTsZhzzuGPmmBPErLFyE4sXYU2GE9M
# DATA KUOhLOfgfPMgf93T/ACMQ2Xdyd7WMpJ2w9V1QLFp6uTViVyAg+0WarHSbB66ktZzBR7Ti3OtRfViRhpaXC2G6EmBVswV6Iyg6nOL
# DATA qEgXk9ZERMWCSregps6gezaaYVCxI4SEbHJBWhKwylKpJHqXgiVdWmwZ+Ubxofp+A/9UXETcth0VrXsJN+lRDRtaKD/qG6Jfm7zc
# DATA ZUBy9pg2owknvAWJYe17cHMGji5ArMwWctZ6O2CQqNL0eqbI3SN9n1rE5ZW8OOuMoPeoO5bXp3l4/pnJUp5P+kdnGLrNpKi5iCqL
# DATA b7pm2dqet2lM1eWogJvhlu4qGRnpte2MZAJZhdLfcudrhjtrqJloV5wcg16dOgFtfIy0pCItqBNQ5TI29aCWrnTH/RVI3LNCaSVS
# DATA 8jKANmhfrGiwyjHAcFHEwKB/0Jjkf6xE5GkDzYgdelvz3iHL/kTN+EC9O9dJanp5t8fZlXBqT0ZqIkbD/mENdP1rNwn+7/QYsgoF
# DATA Be6Zz4W6zNedUOJ67BJl5kb/N23xehdz2CtWp2auiNyzRYC/vzKu3Gk8R0ruCWLVAjcONcHxjw5GvTM3k4zuKSrxamurN28nNxL8
# DATA R81Wee4iL+8X1CtAmyJvae/p1uDwVpXetyV51/aLhyN1fNbBdQsMWnUErqjIdURqI6thQkUh6PfQoveFyQhLbtkEQPP165+9+jUB
# DATA i3yJGV5f/Q7j0n8JSsTIncRbA+ZBvE9RIdUA+2OVhouyXRFilZLaJ3mYQRmd1hRjVKUSyIebFsmTJ5sPGr7oWKPMI+jJpugQtX/I
# DATA QVW3V29nVWRh8c0XH3RtexeHWRdTXnenQg0DH/vSXLewQUJ4JItBno9rN5lRxrW+nK+AMAN+62HGELSM1vPyav701T+qv//21dds
# DATA AoYkAAQjF6bujQET/NpkVdSJ5Mhc+wZm32tCzplvGvg/LCTOL1//JcAr+HkfYXQxe33I6crlLmOF/tYEr34xhuBndCOw2arRJ0HR
# DATA V1IIUPAGaMlTT2uOnzXIlIZ/OupqfAIKVRtsFalY9zKNdNxUX12FmTbHUEUbZMEqwGa1TMxcmOutIU9UQzOHkM4mb+ekQA6qSuHf
# DATA jfXJsxlsn8f4pibk21an0xsddjqZ+LIBPpdd/qSWmp6l4NgxAo+a1r42ahmblk65Jr0WtMuCGI361R8ejQxiaaxBdcsEkOU6JgFq
# DATA PcZNBpxeiXE9aRmNf2slFae7Tn77ekyore6SksCWjdRp6100Kqm6crgtLp9Qz2zdZelOFqgLvX6yu2VlOFcIF8PadARwh0x/BfoS
# DATA m49PZtOZusmeddQRH8yK/ou882wymo1r8Y/jndKl1HC6h7j5UtICTNWaAiKsEuVaqZOcI12wfvAJq2ziCJyuKtvg0cLdn2E3ilqY
# DATA 42r+1LseU9GhVlaihqLVDlVfu3E7sIGX+3ghspkHgD6knhWKTUxO2vZoN0CMtwE87KfGZfEfKF3UModGD0cuzHjNI23A5DThAAmE
# DATA iHRlsi5uMifG50yPm34L0Soj6be4vURQhoQaqWAvupMS4rwPvt2cgg0/oVu9Owb+TYvAP/iyz79sxCM/MABk8jc5DuJvmdgnzMcG
# DATA Qpw/935yNlutBdWJpGqzxVyMnXJWRQGamvxLki9ZgSD/Mj0eaVOPDofTgSOCOO4IHr+kax0R7hGwuFFBFy/UFqJzJGUHr6VK4oKz
# DATA XYci2537Oxvre8lP6MfOg0939N9b2x9tP3y4/WmdsjLbZuhuVzSOetiAbVWN6DTFqx204AqwOJrGEbyowX/q/OTh9v3vdzY+c68N
# DATA rrQTCZSmPYc3tN7sRMlrUjE1bwtqFVM9yYcFxCh0i8N+v8WexmAJHU5bNzMQINTCdtCptNPB3d/pwO7tdFLroV30nw1nJ7jg8Gd3
# DATA 0Njd/HhvY+dRPbG/P3nyWHoX0nP6p0YV1JNB9+Sg101udJoJOb32pzV9uXQEVZJopFxZk9cJc8f4fn5GV4nIrYrE590zxUVPNl72
# DATA p8JVwIc6ospqWsC9z6EduM+5JU8Mz3RA6au/s1cNc5k0947AWyfqdjrH1RSRLyVYGEOnQYDx7159hTDWf/Av//vv438n3cmPDxS5
# DATA Gp99c22sqv/duX0b/1X/8/69dev2e3f0M37+3nt37vxBsvptTMAM/PdVk/+Trv93rq3MisnKQX+4kg9fJOMzJQwMby1dv359J+/2
# DATA FJnB7ZEWiNiHwDsYXYEKnyKZHivB+9lxLKJRlW+oWpaYterrn/4NllQgbkAoe1P99Fk+RbUL/1S3/+NB/0D/BOaj/x4VS+heBfd3
# DATA VURzcLig6SIT05gi7vpPaFP/LbVA3jOnr66C1zyd9XvUB6bTug+oj1DMZdTtKX52OFADSowHASlNjEbC3JLVoFl9o0QdCNRWbIrT
# DATA 6KomxhC40e+pFy0RlkPOVih3cMyfjR5Zkg7Nvk5d5L1nnSmwv2La6w8b/aI7nZ7VQpdQdwTpI3J7TkS0oap20oeYEboQjIaY3rtL
# DATA eVhO9PfNxBXnuUu89A3+t0bDRtZIIycG1x+OZ1P90kzv1khboH1tPOjj9DtWyvPQKDiM3nS4eA2uuXjBV8LSGKxkIAmfFM/U9Kvj
# DATA oLZ8PRnmp6qNufMDDZv61R8/QhTUu3Bw8LgcUewfqkUh3tIOZn3ctz3sdPrD/rTT4Z6RTn/0XG2E1IFRsjYK0rKY4FfoqxPO0CgO
# DATA j5XgoF2Cz8lYYlBNLow21kbLgsm2ASfe/oI1OgVHIvylJm9yRn8eTbrPYDNEfWS9OXqinnXtHKCYO5pNxRlQ823q1jWn8fG0Whpz
# DATA Bq1dtvdmoGs332usqv+3BoMdQFg2lIEfzeZaerFIj3fyk9GUaV2hFUEUzENL202w4mR395NkOhvCyOAwQIlUxvsNjhq4lvgXLiit
# DATA YGOixML+GBNg8Eq7X/E+RGfPz5Y/Gk1Ou5Ne3lt+PBmBf21il1O+VX/BOzsDFzR3NgHfAhPEaZAu3A4tZCMTBxSkfHv+5LEzmDGo
# DATA ZQN7C/u+qxk80ZcFDrdwItcQRFnMC7gkjzH+WsRRr7Dn3o0bch6dDKN2Mdy9wGX30/WZ6uGk/2OGrQC99Ie5uoNPkKbZz+39sDvt
# DATA qlK+aznau6JgROKjmn+g2bsdPka6CNNCayKuZfg2a3DZLD6O+xBqPJwu73GaCHeiXi6fnp5CmNDJsmmV8rTYFsOZdTw8FA/JFYWG
# DATA bTWBEObaLQGnBCf14409NsKvZQs4hauNEu6wHbF7YH7A2ItbByawBf8xZLtlyLeDTxSazvCmLfY13eiRIWhT6u15tlQNJMC4L44l
# DATA 89ZNbccU5swyaybktOCKsuT9xP92npHRJ14gwuneKNIyUvffybO8xKeR2bIwyeqexDzmL2VbNC6TJEFEjYJVxuUQAd6F6zL7y6sZ
# DATA aNztm9+rJ++u3oT/3IL/3L7AYnrD3ktuxpuWFkBFQ/QHWenqBzAS8xYGN3Ny1O0P8l4TOUaifcXtIDIZ5xlZiFrUtFlP9mjzxgyd
# DATA FZP3e58V9ckwR7UzT8xdsDaDn82JKnqYPN7e3YNdgc61fgAsdE7d7k7GFFFnbXhC14Jv6kkNoS2O1EafZo4LSjEbwCHuTRv6xoJA
# DATA mV7VdSgAz36sWm/MpocxDVppZf1iBIS1O6XKGgy8UUt/CKz3ndXV5uqqF19DdTWmPwYDVjxK0TTHZXWt9E0r2mE+X/xFt9Alan7p
# DATA hu1zZvvLXVWd/qEwRw9f5BMlhxbgLl/88azbA5luNO2inrkF2D3d/pDMVcaLHm5+DosnDAO8dpLjhRZHBfYL32UmalZngwEiV9cm
# DATA 6f768g+7yz9eXf5eZ7l9fqt+686F+sYLsS+VT0nk7Y1yYtZH/SlK7z2bvyihefA25iRXH2Jsnc4iP50VnZPuGAUUuhOBgLJ+f2/z
# DATA BxtoK1E3L3V3Al+z9MHm7vqHDzceoBzWP1H3SXz8cPPR5h49zV+OwQQJTzc+e7y5Q09Hw84xZXq1VZjcq3bu2OvJJAWzvZs7I8Pn
# DATA w9HpUOsFEl0TWcagp3VoB5zpQV1smwRu3MECBIq4mtW9EvBZZzrpHh31D3UZuayryb0WNQF/fG919b21733v5ru337u9+r3vrelb
# DATA C5bCHkQKzRvd5hCdvBPuhdq7M7jBFmYRwZ3+2RnKZpGRdWD3Tju6GA0iHY7oeZo1ZuOxkoUtYJ+uz9xQtrY7Oxu7ivqqtXyw/jn8
# DATA 8+nGxvfh30fbW3ufwB+fb6zvyMtK2UIVqrXRBEISsPnEdotczboTOHSI+NAOegRcABuSFn8zetvPu6Yeg9MAnyUH+eEIsEJMQXkM
# DATA OCkM7bh9mMl9vSXbbblb7WPskNnd1i7iN7691flk++EDqP+sSPQZuIumyxd0XIGv9ViZbm5wgIifn1o6YgkUOWIYGoWf42pLoJ8f
# DATA 5pORYqDdYZFAVDgeWEb6kaSikWy8PO7OCowTOTyklAgn6ndCDSR8wBvOBRc28/stv1Fz4NRsrvkuVzzPuKcshdHk4yIeR4gLYwpV
# DATA hClQs8t0zlwQb94i1+Qe8dwU/SXb0XNLkw6V2n1z1+JaJUez6QyXagiGxSJBX22rV5LX69hWtYZD6HbFHnpSgHMbJaNUAk3yY7W4
# DATA d5W8PFXXeuriSfcsUa0OiRd0BwjJkhRjEPg17eg+Qw/mJYcVn1u21WQHe73Fm7wGhravwwXWyhl0HuhVSvn0LA3ix9oIdFMRu+W1
# DATA m8u31vZu3mq++z31fz8MEG5S7ulDWM0PIUpatcck3Hm3qwlH00wsONogC9sE+jjsDnaBryNSGYirmOEcfAFryO+zLMDgS4X1ENz2
# DATA zUgUKWTY3DTGuUj73Ot0p2kgpu3rt+uE8O7PnfhW5CjuI6KRbYGfpTIL4kwQ0xZEZNS4VJYsqzV9MYAAaJy10Y/IzaE47vZGpxAg
# DATA XYhh2GouQ77HoNk5HA2a4iywyIVaV8YLI+2z8MjQ3ympC5Mm1nWIPYQd12yvyVUDfz5RCwd6p5oYitb02QE+1k+wpByqV7wobFEX
# DATA VEX3TbM+nk8/fMu7L2iFN5fe17WQqyiNMvNzlkUCi6s12qZvVg3pqhxFzmE7a24LuqfuaaBrSOamF4A+fhdlG3XbpxLw69bNRfr8
# DATA WPfV6GMdUVWKqRy/pv5EUXWSc4ppl3TyUaIhwikKTAXBUsV7tjVKwi0sNbsyL6KQ+h00p3KttpVlhe9cR73XxCNrIJiuUKdqkE71
# DATA 5/7yWtvfJ5XXhrU79Tu34d6gmssWWRgJM0BqXK3v6ybFMZiJYEeQzphTuoUO1jyB4fKkWAXuO4yNnh2E17e64WzGLROzkPJNDGwz
# DATA w17e49F8J7lvliZRQpHaLFNUUWpnxyR/ocZwepxT/SeouUEO3AWIOvDrAgmGL+R4fyRK1M8HPZQynSubPTghWXEpB1JTPVrLL+sx
# DATA BlbGudqGKDJAPvXKIUn8Rs8LWRH0NgNXXZBq9FtE6/fv2zj5eGk10PNR9r2OCd6uSQ5l6pVFArOdrVtNTv/ZENnReaFmlnaCq9oo
# DATA nGxZBbnOIKCgOTxRJo7YwRdyQwHHsz2MftRGoqW7ZWPXNPnpQKO17rjvXL01mVTPtVa3htoniKuFIB00M68cnC3rvYMhPQ5NAJHM
# DATA xBp2j3IwjFkzgcQ5sqZPGcdhrKROzk2LCENDUcui9mCHeAyNw4RyAYSTOlo6TKtAPTPKi2DfQcvOfpuSwNRxLi2PHh0dFblQk6/W
# DATA kzXygnAr1fB/c+fqA6qxpTWH9BPxxP4QhTvzhqp3GRvKuHHMK3xFmL77Kf5ys087L3Bz4xdhHA0UtCocBKWCJDSLUVWcfnY+0CDJ
# DATA 6jKHhmhcobukDdQPuwliiybq3t0f9VIvDBU80xkceZ970w4jskOVU0aIjr6ZqLzfD2ZkLMlZFKOmMRK2QJRF6IPJh+3F/+ZDcIit
# DATA xfqR3aW50HcX+JH5GeKxBCII4JK4fT5QQvFznxU6EwLdFNW8H6ulTJ2iPS/1sGmNLOcX9V4LuhevdAOr4DsoKL1zME6xTgMjQZwE
# DATA AOzftEwta/SOcx5cU59W3rhN6sOFQzGwiMZUZFhJq0vG2E5yRZ1Nx7NpWZ7uMnsyecOYLqM2ANbgAGzJqp6DEXjTQG08SFu2FWlc
# DATA 0bXR4IU2/JmyDCdDIOYFo2FinIDGrasnPtZM/0h8LweF3tLDs5p4q3gB1J8tolJV41I3+ATsBGdwkXEmQAdeFo3DY9WhmiCyomu8
# DATA nVrgK0Hjpycd4+0gJV9RzOFIYH8X7jYEg33/ye5eZ/3xZmdv+/sbW0Bcd3RCevSBIvNwYhJNaxVxy6nq0frODz9c3+o82d3Y2Vp/
# DATA hOoXrTPt9pTwpGowLj0iia4R4+PVPV7f3f10e+eBrE5/An0Sk2OcCvinYRkgoRmegX1ZwaLmWLB6Qv8p73RN09oFW+WRv4JMANAJ
# DATA HaqI+AJe/QuMPbcKsCjj6rMosUyfAJKNZc/7ad+TNORlBLahlX9aLe2lTl90sEIr+FD92Xw1MH1O5e2NCs8L1CNGlNptAGN1xQR9
# DATA 7xabGPuHrLdT9H8scBXrZKksWFjYtyKrZlPYRkUA8Lh7BobaulTtutaXyOTwQ6vv1B7b+k6m7hZwLfOtvhRh5K4uyXjiQV33Scj+
# DATA IbSIqUzKX06GU3Vp0YVMldnCvFdQApxKQv0jS3+vf3SUI8of3QjuYqMjNWfAS5TE63FjdO1nZnueclfwWPDcp3ry1UP9pwzJakaH
# DATA K1D0tR3XHYYbvqrdzOsJOHCUepxjdbipbJe9A+4LFBA5kXcxwVsyzz/d7aHWPWobCpNomtb0opRBS1x3y5bpRKTUe5g0/EM9wY2K
# DATA 2eGb/s690Eo9sCsdsaDQTM6tkHEB0mG3d6YeqhssxiXP9q/rBblO6ddmGpkEimvdLiXPOVTiCX065zNQ1Cm2PS24eep+dpHKLqLy
# DATA hnKjE9mgZD2qiqYx/NvMWoYnU13zaNjjSa568Ox4auzmkiOq+zoJz41kBy0fiV0GNxSpNznrKKHHjwNJH6jVU89NMCkZ5okMhkfH
# DATA hYcwYUJnirDCmMmpM70vXYvRmD89VocEuvYB7vREfQBsDu0LZ6Cw9rt1HzbooHy8EIcoOsPSByjmWTsMKuw2KkV5wfUDmkb8ZZNV
# DATA IboKr7u8qCExABsoZT1jMtG+q83YEbJYTtct0Gk1rbUutREQ0+ilrtTdypOgSoQHOqyWIgfVMC1z92a8te8k69Y3CewrSv4djBS7
# DATA ZR1TYvB8yAMdHYkB62Z42AeQekTxTw6UgNobnNEdsBFtyAnrf/Mpjk+zvvZq7sWvq5hX+VG+z+MlbTaEzPdhf09yOH9jc86nIzsf
# DATA UUwI2OrGCpK2NU8Ix0RZbxfvuq7anpnKymMuc/NZt77tKzak2IoZNpIdza8ddLXY3ithknoAfMbbUXbJsnCEPQruHWFwrAxlFkdN
# DATA lXLD3U/Wb757Z/fJo130a6HEexwG0SiOu+plbewBGx/nL3v9Z3A8Uc2TIPMYU9ZW9fvpMCVzEErAqI8XN7dng9FBLb3BpD/LXB5K
# DATA FLnHXIyn6TpvoettYHWSM8pC5jkV025tThl6CAUs1/HXYi6j605QZ03mr7uJmG7UKxXY9Ew9Bus7i17Mp5TkR8d01MNDlUYRDK4E
# DATA XhDGY6M8BA61qY8gcDdSXJCd6DclrbhXqYVaIs3Bog3g1WUZri4aEwE95zhKvbWmbuixRlBKC1EFpO+X1h3aysTrsu4o8WSZ8ABj
# DATA wemxnpyhmaA8ED74QN+ElvkmVPW1Dk2PRqXDTltDLbl7B4RH766uCvlBR5jbyW4ma//fT//3d8EPkO6bxqYYudOZREoczDs3qHZe
# DATA rOsl7yIiIBbdh//N7vbWA0RfL72qEMG52o3DPDVEBlO+kFSJ8iXobchLryHMXIIAYPNKGgZgX1VFi8OhVLNZefzu2v8IYa5+4p5v
# DATA P/7zvbX3br/rxn+ura3dfu9f4j9/v/Gf26fDZDRUwvQUgcB6efJs1p30ErRX3E2e5/kYo5zggCkegrgQ6JdyZn2gXqgDCcWjkaB4
# DATA w+OkdyKEk58QtoSJy1RHcTjSP/pjTon55pGhx4P8pf0xm/YH5te0a2I9bX4oE0ean4yBVCwt7YGLYaKTkIKemCATcbbSpZ3t7T2t
# DATA qSesYFNuGdEXDcBKtvRg46P1Jw/3Otufbm3sdPjLdGU0ntqP0qUnW5tejQUSpR7/W9ZAQ6OnZUv3t7f2drYfdh7vbAMApVvb7Oh0
# DATA ReafbPT8GmGJJiPo8e7m3sZVaylIYL//cHNja+/KXRn0KSTw0fpnHaig8+Hnexu74BRpA2XMS3iuRGicws7exmc4v2m6/2TYn7aX
# DATA Hghpzir9ceuzNgvXdAlxc1vDfHo6mjwH+aDBHkE9SIgx0fO8RGmnWidKlumjAZvLLe1z9s/2EvDMlrowQuLKpY2X+eEuuB22zJnk
# DATA 85hUbZwV7JWi3RrJeIlcKrGbwKlaSuZZ2t8kGOj20qdd4HUfnkU6puZCL+nGR5ufwezs25nYgpnAWMf2U0glPYDcNPqRYqYHsKJP
# DATA h1IoJpiKHk2iKQEnqGileunXHz+GlryG7uPKFqndINylo3T/3H554faF9kOyd/9xvCMcj8vFyGxhO2SNfDfC5HEYVeYg7ZJzRCzp
# DATA HMoeHIIG1IyrOOyOwYe1QzI3PazITkyt439l7jp9S+Ed6ES3GFdTQyMb/XHHKYkJ+Pom+d+SG1ICN+v+y0GO2EOrCWYMwBf9ooMb
# DATA 5rBbTN3HM8zwizco/7YmcS7XEy52yCG/m4+hHjV/w3wqXY1Sx/wKQiG1lZmUnmppwZipKjEB9AQQqwdK70hP1z3pD9AVuD++g1GM
# DATA aTMls78FfO2PU9nmkToIZJfvQ9/OkcZfJOfnSwlmpGfZEn7jJQikRlBTHY9GWu5UIuVoAj5Uy2ur6h4CVtwz3G/j6V31Vf/wZEyf
# DATA 5uo6tKyjv340U4/H6sbDRV7cqS50caF7BL+pQ/3+Ed79rw9G17lF9fSc5uEiKWBfJOc4+gv7vjcZjWV9RxQ7XDJG/bZ6lKo29X9A
# DATA VPTCUUZhnNraZDbItTFOGJTgEKXDoynFvlD4MX5AeH05PMD10KfT3ca6pgYtJQb+YQ6KsmqL1K1IfOjv5h0CetB6ue6QvFcxv3Wi
# DATA 6qbqNH5Qd1jQRRHiRY7SXo6eEOG2ekow1bGO4xGkHZqCcgenzNzu9HCWD/G/R/jflAmVaD8Lv6goy8nIDtVl8bQ/7I1OaxACy38b
# DATA b8F1pEc9M2rVS/JGPhyMwIEfvQXVqO7nEyUaIsEAORLiyRMml8nhRF2nc85rTvPyxsuPRaNLSOlb32APXG0fCKqipm1rlIxOwW+P
# DATA ZOk+mKWRLYNGV/EJsjtrzl4o4tcH+DpANWtYQq0kjO4EvVT/6Glxw55/9ePpOehlcBLUBVbxC9DrNB4pqXLz4ebWRmmeztjUFDjZ
# DATA 3qSnuDMYanLunLHaQ+ygmNOkiKR5MlaXeTyyCSW54YlCGwvY0jVGBNEStKNOCzoYiU6s1ZAYsWWbvuaCpUG+jYR88QTFN4NVdJCo
# DATA ILzusIR3NzkadJ8VmjXfVQTvqQiEp3rVAudw55j53IT4xPRwnPTwSvGvbWNEQWVdWXiIiaBgMCCdvTmLlcLWSL+L8ZkXafz4RBdK
# DATA Nqpm6Wot8hzBn2vvnlAfNLGRCL4sorAzEqDgGVcrdOiu8q6S0sZOfjSj8PKEy+vQiF4db2+jSRd9qPRNrnHyHG5PY1COt7Ap8pbC
# DATA qFQlErXSBu7F5RiSsQfQd9SzwHxQtwfMB63RmEl0M2+N25PpIM2EU8IE8toyFsUYYWUGZ84JHBXkC8/pDs13nilHFeOUpraETtuJ
# DATA MJCUwb0DCBM1RBnpzEspjXI1iuzfXa2f228u0iDrs07jMBFVO3KgvJe8wzW/o27H6gA9NdnesaOcqFB2kfveusIFtZ7cqBoi8BxF
# DATA F2SvtWdHfzh1wlJtEfh15913b71btYO1JwVdr4TjpOo5+HWhtqJxetxXnCBVz9woaPWgNCczTUbg06ef074PXnPwh1cE3f4iXwMh
# DATA rmXqn85MjeEaolSpK2aufs0pj1GXf5isjlZv3qyanydDcPdOnnz0aSLWUdcrw0uoIZ3tU6i682mXwVZ0IeqGz7/gaWO3s7m7s/Fx
# DATA TX+l+4qjkQ9LBux/F47xDcbJQWB2IGgjhKsnZTz1J4F8TZxBQ7+MPWLtppcUtayOmg4/cy3fbjSN+qZQd9+8Jg4xyrNp7YOmIg3Z
# DATA B/ury99rn6/V373gA13nIWWVVB4mhbuFqQhmwxO+6JO9uIgRayY9dBS96FTiRFRj/TJ0z8tJATxTHUFCJAduNxvr5GExhUpa+jUk
# DATA lljgK7TZ26WIAwvZakUWcCtGLNoWh07iXmCOsQjmvtPBsHOVJ/UbGEHpKOJeCt7O4M35ltZc5h1g5apJtwv39DrxuyvyMaOuhbvA
# DATA yehF7jCwq3ITRs9tWhJRoYTRggD7H2AILTzKQusoOAjQO/h1UzubI5Mdx3grfjU2LNU6O1Ati7BYVE/yNNFnIfv4H4dbmoHGOYhZ
# DATA T3UB6+g1reID/60xVP8dMrX3gaddgtXGJ2keqxVWdMX4EHzHiSp96qvT71MzTz0tNj91VNiPcSnYElEDhtldPlpf/qjRXGm/k2kl
# DATA ds1yUsVb6/ZX9kHms1Z/VbCXc+conJxK1uvvJE0dsLH9tbaHawT0iQQL+9G1FtMWuOATBTnpjgmziaq52dbRvXXwYsIvvNO/+GgO
# DATA 8sEI3OenI9WR0fQY3e9RSyNd/hXNjVktmNZaiEN17zeBABHy6zCOG7X9CGNri5nRuRolswNzZ2qj/NPpCHnh8Cw1rEj9NxOoi2gm
# DATA kgd3LvPFYTAv4lG4GY7ncHeP03J4pg4++sYYrxm3Mw6zs+LCIY0vkE7mSVdh9SVTNVf6cGO50aQnr/PmXKDpPTglzaVL98ibY7Cw
# DATA qZm7uCxRYqOCsafB/bzOToxwYNXtniWZLBN392zpkgtpN+NCuZ70dvfErcgsswQ2yLvD2bgzxuS0hCipHSZd9YZ6Z1K+y3RaFERJ
# DATA 2qruQTEazNT0EjBBo8HGJ1IwTYsKpn2kGRL3CL9qwjRPjy8E0ofJTo7QHjcm4Atd5JTiiyWGIiMtUbsigAix5Fq2tsbAY948z5DG
# DATA c2s0/Qg8PiIu3QFsBwMSIb9/uPX9GrRjeP0cAh1MAQtZahZMPy8kPAfKWCZA0s4Mng5Q0k3sYsoeml6xsAGmz+DEOl034oaOVaqF
# DATA rWF0g+wShTs4lZi5+cHeZ1kWb9avwpGhHmzuuHMar4TisL2KaoE05tQE06UfIJWCka3Jpyxcue4XWXbpdUXOKxcntsJ8XGFqvbOK
# DATA 4Kp0VinM3euQc2CDAx7hA/HMLtgA523Z3nr4uZ+5xf7e+hDyrDj0qeLc+MCmVQlfJgcxxTIfXvgGTy1yFvjPcFTLquXv0hUXRyGJ
# DATA 7vxFd0cEu2yxHeERO4GObCTvGoWCOzi6HFoORbOFm78vd6KBx/V6wAuFV4se+rSq2/L0aPm7FvCSN9fhcX/Qm/Cm4f1XyVksS5Yc
# DATA JBTHuAscIaqbsTh+eu8UeHwm1D763Cr+7SD3AO/AfOnAN4K3EoSYG8kAiM44U5WFcTizuqcmUl0MzpxlLSLragajOSr2rOEmaAwm
# DATA Eb+Qs0hf8VX7aAQysr6YF8y8I21OchPWib+dxdYlfPFACTI+sixqKRjEqcQKQFgjlzEAGO5vTQBOHge3W2gBrcU2HDgUxjccnymH
# DATA mKL74Qrh7eQ6fGXtzq3v3rbwAPBZIO77tAw6N+72JwWmwC5i8LoCU55Beuoak2WIQXThtmS4HqpigZ0oMDjIpEyZ7TE+1de+EsgS
# DATA QPw4AFgBxJLBtMzd5MXk9zU6gJwPHRx6B7xmWvinc8QlXA8lbEfInkV2hRiF7zClHvGmQGcDEv1r8PekA1m67H5F47x5XtUsCfoD
# DATA NQy1E9lTq0iWl/FrSpLJ0A2nlA4ATHnO9sNDLTrRsJJxsCstjkXmTLK3yZeEeOmYIES2dmxxB/uHSiT4GWzW1HH/0ioKrEXn62xn
# DATA BtVo2j087jAOpRgRqmdhza8yvztUHddeOcPh3uF20bMvi5tg0n1CM2vvW1Sz1fqdmxep3+3qbcfD1t94i/4WFpyUK4cYJ0vVrpBX
# DATA Qar+4FZpT6BIBNFZUBgj7VTXGsVxGkpzRmfnkDiqwaFqLKo9GfZNvEoQZKyXijugA4R6TakDI7D80hjoMl2JKAX53kFnTkVJv4XP
# DATA auB7r1hVISO1dCdIJ7V4B3WHasDnsXo8JrcQ9gd+7jdvIp7TfurFChx0i+OnQ3YUSpbz2dMhogU5tBQ2IlUDKjrEVAX5BCBL88Mk
# DATA NZvVlIFxUQnQDGSRpJc0lujEQpAw3Gpapr79d5sa68/ZEIhUghYJiABg5SF/bqtWr4iWUSH4ry4Eioyi/5Ide8ez4eF0RmHDh8fd
# DATA SdFK7/7hT+69X8tSrzYwsUzzYgx+kNiqqh7q8EpBKzmCT6OLunNTBf+sGhZj2CQcCttJ/FPP3Wi/k3I6mejlsOR/+IGzbN9hfMV/
# DATA hVoMwpiB3/+L83vR+qHDownIXF3IEwUDugdpLlCpoZ+ZijN8zmCK/Kzwb5ql28TbKnzQLYm75E5jv0bic4ZOqWvDoFjhl3hS+G9L
# DATA uqnbeKpa6lTx+zqTLyfg1TZHLkiIoujHBqBT22aKtL+mSeHs6LSjwwIQ1cPksTbdpafgB+b3wO8pWuSwAxlSAvr7cvMF8g8l58GI
# DATA ymX4zUHUus/w7zJcd4GEU+/UEZuWFkVPUyyrwQo1kHRsWmlQw14OsyhGRFem4z5658Hbe/iWN1fThcfD+cBibdiBNChS6cCn74At
# DATA Un6O7+RnUATXHT/dd2r0oeeofCu5WaEcN2PWtxenxixe4Zpe4ApmCOtMjKfaCdpjNR4mHwkzDjqbbibOTQwnIfYAKChIelGFbAab
# DATA cVy7gwnGzHkb3WsnbreoH+o5RoaZnM2nE5i1Ca6S5ou4MMFlHk+MFtGlxNcd98npq/nNCb9TRQefKzHeVh4Tbs2pdUpHrRVBqVAu
# DATA 9lFH1YJ9PCOPfyNMmMYBbRMZjgBZNxWHQW1xXFMAqCcg3GfRhgAwlgV9Ixz7oXEauYYXxdwI8Bj68xK9tV65K90hoPioG2afcOLw
# DATA sq47lLLt5DG6FuiUGzK7svaPoBuHUzxAKpaCP7mFIICmBmpk54n3re+Eo7EYZxRW4LlJ6K+Fawasnq1wniVVJM+AeU6cMTiqObk8
# DATA DuBXjZqi1EO6kEYIN71ElXWkIGgqA73znC2sV8qCvJHhPjqIsjHEcu9gsyQbMkmircRLATBgSriRRwjavWs7NCK0m3QpWmctVmla
# DATA efyRe5QIZu52N31kIAY+y+IQYTfpxF+S7vze5q10C8glNjnJkE/Qxbs4VDKJVrQshb2MT51LmTCQ+i7YaplsgMPEcORtL0+9SNbY
# DATA QnMd4WCsQ/1ORi8AxsBofgk7RTwA/0X/0itDduvgFKMvvmPCImu5Ck7BbLAH0FdgvFnmKF5c4GTbV6Oh6U9LTOcmB+sI7bbQ+xov
# DATA FnLDUL+DTdQOlKjt904nmVQXx7pDcszokGIAaCTOTCvi4amLQq56TMiUsZ4cf5DO0e1xQHNoXbRI5s14bZ6XYpZVCny4xCZZCTuH
# DATA s+eK2NZmxFqwge9WdFrCXl/AK6ahHi1cJo6Y9TaTG7wttpORMPsMixX3mXD4HifgwPzRe4djOhWIRh44ihrqr7vVStww4cU8D2JY
# DATA Vt7i+SO0y2djkLNsIYwrb+kowDm2dprKYvnKNdP2dnBf8pfGjfGPrA1/d5nFcQhWuDS+j5evQHXB4WiDdmz/a2mJe1yJI0o6V89w
# DATA lF7CWWVubeGWYm803llxp5Zwz+oBt4JJWGRD+utaCzzB2NUn5ghW5q92xS3sec5F9jDN9sr8rWwsKzReDZVW+Gxx0B2WskTNM+uC
# DATA FS7AT5d0VJafDU1wneCmwA0FTTp2N2MEhnsP29omo3Ef2RygUDRArYbQTDX8qVHbGj2ZyQfcFhTjCWrluqQHbtzvdJIPumfLjtPo
# DATA MjiNNgCpNCXXoIYL1id9QhPuhHFhnufxA66R2sGz3OGIEQp8tAL+s9Yf29SSoKhKGylKA+oH2gXHnBJ+HHgoxbR6Za5Jtja8guh+
# DATA gAsVhNmoW8Vt9GgYw5+ohKISIu9lgwJLs3nTgqugRsum1SNelvP++KIB8ZVLYfZgh6Rj8Xpye/V7d+SQjeB2lBpkkadDgybyeFQw
# DATA okgByhbVULJ8VI0o4vZLEtoQTcGfMEXV7nioCtpnD0j8pCIitvZBE4Nif8LwAlmAWmAjidSqXyQhA1DV24ja27dvcShtwvr05Prk
# DATA cPmwq6pQw/VqW1bFrzuUG+y1ija/6E76XVyN2txwXrVNuKs8LxeJ258qnnWUHk6Z6mCuGTb/UxbKypGolQq7j6k6O3YvwSnS12ne
# DATA 7vqlfxN3yAcEaaWMPgC0KTtfq6PdUGeE9pu0ExbZHLdJYTpG6bvyODk9bLW85XBy98hm3UPoT4Jja+lHHcjwfEnujB1xKgoDeosG
# DATA hO8rprhPleARCiXXip5GGCz4RJ10J8BHwVGd6Adye+QLZo81YWf5WqriWE3yIYETHOQGOTa9xPXiSIkL0CTxxio7IvVHbUMdozrs
# DATA B+QLGJzvQkLliBciIpPwTsJZ5Z7A+0ykcITPSq6TrogC0E6JL5yU2WmP88HYsWM7njDWoKJ7z+XLlB01eu8a0KKAa0+H3wDiGhAD
# DATA KBzssuvVmGWqM2jdoMFFK7gEqplTWxY7OLxUJdO84D2YOrvAGkfbFE5OjjRaKuQtLf1rD6hOCqmD0aGBJ2DAuKPD4XRAdn31ssOe
# DATA qLp9eJaGHlumqElqEvqkmjLsmHp/Z2N9T/uh7jz4dGeejypYUe5oK4obC+H5lNr2f98Opa5372U9S2HKAIpYz5x0Q8R1ahzhCkq3
# DATA W3oO89XZ+MwWPwP/sTjyAoA5gInSmba4jq9DURk6AqNwHYj006hl+Arhm+UYNhxkpA+OiK4umthSH+K8DJHxrih1LRXFelwZuHsD
# DATA PpRyl7pqmKgYmjJF8SkGqxYzv7UouZq907VWr+KEpV2Aq7yvrmzWW6owf0g9m1C+GuviUvDKv75exkPuEhp5tqpujaS/YaiFD8WM
# DATA uzZi43lfEdvQydJB/unUqy/vcOv31zgLJ63sPPkuXHcT1uTsB0MbhVYHMwTYqdS3dhZ1c8CP6zavxOL2Y3+z9nz/Cokc7zujVOtG
# DATA rFd4jD/N2zzVG6hij1RNZOVeeMNJLJ/I8smM9KKM9fu7smS+3ajKwkbthJR6YYixq5Fn7gmql8qCO4e1lMBjD6cDpMz9QmOuLSuB
# DATA DpWL82FlhXAmcP7S9CoHVeq9wCe6AbrN5/lZUZMcMsYxSmNLI8PsquaHy+peBflZ3MZtnJTqQW2erq7udSiaVsWmXZicoBptKZIt
# DATA hbHTS1JVyCRADQRF1jf6Gv5qbGxtb2zt1RPza2/j0eO9z82Djc82d/eq8o+Uk0o6AJ5hlhZQkXsKlDa+NYTIZhDWdf4dl4Iy1iDA
# DATA 2+ngYsnC6wYMg3T0xADsyecHAT6TAGmtwKT4PSA3qSZB4g/AIvAe4uDqVNoiqHiAGYFitfdKStdzoHRIRqZV9fMxYq2UQ9KmifQy
# DATA SBpH5Bf90azoROIiotctCZ+A6t14KTM5qFrkgBFneyAig2y8zGQljF/8pWNZdl4tCcAgi1UWsEH3dStB43SsN56V2p0y7eAV+9B6
# DATA ekFiGOF1jydhsY8S7ZdF3zijBlVcIM16jmh0plsuAK8zhDcE8AQyjjaYQBdQT6LxSECH24GdBKtxwQ3KoQMXOA0CAGSE8WnnFIhN
# DATA GeY9oC0ZtGcxtML+aadVSiJijaABrI4PT+DsT18r4tcWRxNyqvBhACJzjxuj00EniY57YgMZ8pzNvU1jhrR+I81E4me5R7Pp9kq9
# DATA tru3KbbtRRzHCwUs5xi6U8OmaOf8tSP6YP8wtuSJIdC08Jx5PgtZtGmvUDs4s2GRkpVxjgDS197sZMyWzcxfT1K7GgXrVeShsCS5
# DATA w7yJWEjwz9IXP4LdEIhR3g4XIlSgf3FVE8bSgcCyDQwqjCGM8QGrzJm3sMRZbU0XyBuyi/6tRE6a3jAM7is3bClutG+CUMPfR7pZ
# DATA PsDKC8G8BY/Q9UV3XMmnEh7NSc2FWbiulJ8L33u5nggB20lQhaIpDRr3HY9fSbyITqJ1UilTq94y0T7UbYHL+TI7otN3wDXTuoh0
# DATA MD9QUYihVP2paMRAt7Urur3MjVYWQUK5PCbnvTBv1+rcj5c1WY3nv7JVofBdVZu6rfsdgUxd8cL9IZo5gg+qGghUdmXT5oQw6txd
# DATA VDaWwAtTbWlI95ZZ0FBRg9IRpVFGEaksCNABNAMBvlmebSrdYZHNy5IQ6ZfciTIrKd2EZEgwpY63Ap8rMgVYQhzoY8W+cEh+X7xj
# DATA IPE1nCharycmCzUFpi7QGNyA3QPJ59SN4QnXEAuRX6jbByd6gL6rVJXOU6LNV6S9FWVaRJWlt3fDuTCU3BPCeI3sDb0C3bljZLb9
# DATA 1baX5M2JZUBJC1tCNrZqKrR2gPiW0e3wz5harnrHepTXovtUXkvjWMu+6Q/yJhz1X0KAkurxMi2qAOR5Mer3CjRPraDJeqI4f6HI
# DATA 7WRU2EwBk6JRqkz4Fi74utlLqx+u3DeYD2HwdGymixo9HSOnh64DFZXhtUtzIIOjxQ2BkZ1EwkPcp3af4C1APjVAF7XYBmYGqPVT
# DATA R7q4tR1BzLW9LZpDh0o1y4SC82AwZYNz5CrTzGcW6thFHZ5zgOJE8lJaIZ+EmgTigp5Vgj4Y5YbP8ISGA4OlHErFitVKQtdchPZq
# DATA 99grp1mTlVUbfMUsQUGJ8l2OquwpCVyv7Xo8KK0C2zBa3nrWvtmdNrrlUGr2NprIBBDsfHeHo7Iuss2DGV2UBby9zV6ZoZ2OuL9a
# DATA b2Ww81EVy+a6NF4o2pFyzWi2gIWihPzQTe1t0x1Pe0FCvhfgULFNUT4tu/h5e0cmXwqYiqligcS+nMt3Xv5XWL9vKPfr3Pyva6s3
# DATA 76z6+V9Xb753+1/yv34b//OTsurfxfRy+VkP4WZeRLO1cvp683N6Mrhk3tZ68ng2yR8D3kpJGtf8ULHdIpq69cw8hqTZ6szcX99b
# DATA f7j9cefx+t4nmiVb3ba18abmbHQUi+4ORs/IKRF8z3QdOtnoTc40KhOOPlrf2vxoY3fPZiQFz1d8BTbZh+v09A49wiBBnaP0zu0w
# DATA nymk5BC1ox13c+tj8416777QH965HemcKfVg4zFOw3eXdvdUjzpb64/QM7RhUuAQZVz6N9tPdrbWH0YKLIv8cVwYxeNIVeTnuLNx
# DATA f2Pz8Z4pYGs66B4+n425ku2HDzq7e08+BHtaeu9ab4SbDDfQ+/fgv8mgO3zWup4Pr79/DwDfETOmyKet6wjJqJ5i1Nj7HBRxb4V+
# DATA 3hvrJyBGW5fZeyvj9++tYPUQ8rD5YGNrb/OjzY0diqc5HJ2M+0D6EUpL42ghjNbt9y6e/lBtjU82PouUPUIM9ju3qcze9vc3tkpL
# DATA 3bpJpTY+29vY2t3c3tpFk0oDeoUhMIdFgf/+iP4pXjzDf6cvp/wYBai08ZLLn+YH6qj2jxRXTC/U7j8cdNVdcldNNl297C3MKFUL
# DATA HXPVCWH7fMi+uXB91VB9rOYyvUkfPHn8cPM+bETIGt/5/sbnjgEhDszngvJx32EmCAG0GTWjCc0D4fUdnE0DvxIGRozCfXrxYAvg
# DATA /3UEACBLVzWJNMaCL4z8QS6e7uSHM4yf4Lz3oWtIMI+bWz9Yf7j5AGdR3YGQsuI3enqQxHnolR64hM0Wmzm5NgATgjEu1a+17+LF
# DATA P336FOOo8EVFx55s7a5/tNFZ393d2EMSnGYOlrYk9DI9GojfcUhtuNwRxuk1ja6pkTAMyDbAYbzrA1NBHHgMKG99+YcaK8/82Wng
# DATA Qf/eu4iX151MozBa8AIm4ZxiWBqN9IJC5yZTAWzWSKMfe92ofdBUrPYn48nwJ93Zy58MZ4OfKHqxv6a69ZPBeIp/ZKrQ00bjRvYB
# DATA 9wqzPW6GsvMR98KFHs9MXF8xOzrqv1Tb9zSHBCV887VEKLvCikYwSju9EYqkl953zrLy3ns/ufnurQWOwIPtR+ubW7FEUIaYYY2N
# DATA CeRFHuP6qNWiw97vDbvqpz773eKw31e/eaLKIAMvc0J19+QZlZh8nPuYhqsRXSrwHdWWkKzpztqFfoO7RLE6qb0vj0WDyYaylnTr
# DATA FBuNNMuyy058lEaD0i/AQXa8t94CwL7e5HBBMjU11E47Hk0W2NeE3mC39X/vgPswHerC3Z0qsgkvwOg4JfEXnvUP1FQWeGMHxe3L
# DATA 26urc1g2TtDu548ebm5933U5jePhV2PXz2lMLsr61n0lXm/vuI3WRgV5ZsJ9GDEaSYdf3mTU364S6b8KwX+R2fp0ZxNdoEqGYOet
# DATA JeZNOKQW6Lby5rOJndna3uuoDzfuq358fumOoKn+6qkEFu6hqu/Jw/UdvO6UZgPokAWDKArGKGDbsaQdkvZYFWZwuM3R5rDOG/KI
# DATA t7Mg07E9y3G1YOek+zy3ORhsygjEsnv3Xafb9s/yY4UUzbYakDVsFMcqmrIDjs2h20MaN3SidErRntKhSbFw8/Tbc8OblDrW4MQK
# DATA C5Q77NCDRh1zu9p44jlrMHVVvekc9VrUYqDJtQOJeGmXZX7gRiLpH8zxCc1OFf2oVO6CeYpyAcsoNHdSKl2fKsPQ7K6QJ4A3gJ9L
# DATA o/zgCD8dyoTd8mZHM5oR+PPZaSH2Erz+cHNrXZEgeBmz03VEDg5sLhPZMJTslndPIojPJnqRSiyYE0ODLgviZR+5oYn2+bxsFz5d
# DATA Q/3Ow81Hm3thfgvubVmGi+7RNJ/MHV0sDwb6m9s+94ejujcE+fsEolA6QwKFrmGr5ivziz4yP803FcIVjv/+J+tbH288CFNrlITX
# DATA OiSm6W1ik67bMVVrYeCaEQaabuymazkVxrv4hq4+7kvV9IOIs9684X0kdkuDbI8oxu6vNT2EWJ0tw7YBF0Cs3NCdWMhuJVWIUkFs
# DATA KSa6VoYGa0XLFSWpsqQOlxGmaIlt5y4dqRvQnEhq+rfC/iryDYl2s/lBRiX0+XJWvbnbIzTGySPszrd4E2GndM4Cvhnl4rwmoGXT
# DATA OvlaTL037p5BGeBWhIUmVP5OiG6gy69O2LTIvZ4oG9f5aHN3d3Pr4/B273SXEclaut++qtFCozydEOK+C1OjwcFT3Sxo/eB3wOKw
# DATA IYlHwSjYWs/CBVwQfkq7iS8Qi4afAv+bw+W0JsCZkwfqX4mKr4pPugNMDgxt7AtwboPdz0BHAHaChlAwUJGPZo2/53OZ5i+6gzSr
# DATA gMy11TQA77GOVd0f4WsC0cWoMK9Yw03qo7jtWxg68DceC4+iA9332/YypI4nNfiQ4Hnps7fQl0kX3EqgYqP7koruuLp692w47b6M
# DATA aqkVH1bTeHmFdaSPEc0YKsa6pxlDQThHeNGzKQUvFrrIaAAVl6gmSbOPOXrwVORTFq6ugZWmODzOT7rajbsg5S/uJii0r9+3/ThD
# DATA 9613sBaaKS1CjU4LNlfscx/aJSOBogI42lHuwzvU7Tu2yit2KWIwUvXj3Vo14+LlhH30Jls94bnu9zCwDAx65G5vPP0RCBFihHH+
# DATA A64VtrEPlbVdhbM1/kklqy6LxcwvqyGNtafVtV6bYMTy8vXw0wapoQ0it34Om/2k+7J/MjspS7Eh82l4qTR4wrkmY7bTFYIes2am
# DATA c20V/HVq3qzeurOatbPsCsRGhlYzzCLOHi1TFcA5x96bTQCvb+l9SpHgeqNaC/pleogfOKHfgx6C6cF2cyPCSV4RgUQEJRQNJSL7
# DATA mouoqEeoHjYOlfwFTUHQ4FA3yuMTw+fG7EZJn75cXUUFt+4H7xL+6RPvbA5YzuUnSMMmnp+Tfv/iwumOFuxxlMLmhQbsbFGZnqru
# DATA KMJzf+OT7YcPNnY6gHu68dme1xOaOQjtqHnz6iqFU8x+Qb3Q5i3aijCpt1dvx19Fqcd52j0YzabGJo+/VkQDF40+pu7J0SWCt+lC
# DATA ms6djX/7RF0uHyhJ9eONXSs+OtA4Be9ODzEBHM4A2RrNoSgvm1hTs33dJ/o+MvTMrrhttZKTrAm2TrhJN9KFRgPitlq3hw83wYgY
# DATA GvINBW0TQSg1FHmyvs6Aea5IWNNQNU3UyNWugj9kF5ILebcJEvTUeW5bdRi6+hEzQvtl4AsBE9bUR8BK6+KI1NFtRcNNUjX15I9n
# DATA oyl70GaGNASHxoal5wL2sIIuMSqxJLGaSnGuHN4rxpo6n2y4rupsENRzRfx5dlJVYfX3V5Djdja2gC5IMS62d2j50I/LzLuaC7VE
# DATA U62/pscg/7F9mpdZylTeNjEIElyTJhyuTBMxX31/a/vTLaKsWrJyOy/2W7Gvq2+brWdMp2fDQ6kIE7quVkTXtZiO4ltTfweaC1Qk
# DATA wZBiCoeofrtKaSOjaklkD5Q2l9Bmf7ojB+uEmmx8dv/hN67mZtUPhKiUKLtZ+UvDxguJ/+poMCuOXUSnqu3iWiA83bKvijJrF+ig
# DATA eTmIFvQctw/e7TXh6s9+H/mwUNyog64WLc4EARStA+g/nG+vyNWO6qolL1q1tA4EvplmOi1UFtxguR/qg5P+IU+t7EzJLoDTN5p0
# DATA MZM8ngDhHCrcH3HalwEhFzxMG/Cf24qRHOecXYy3o6mt7s9IRBVcocVb/CjPUTny2ml2JfoXJl2OR7DHvmYyIShGMTnsOHRAHcpi
# DATA 2ikhDZayNeSrgAYw8aU2S4ytHJ9vypmdwC+ihgRnwt+eadPgGVaaNEXHePbiKlB10uAeaXL5ckwnjYLCuIJ84vC4PJ+4sYNM8kN1
# DATA hxRQ+NPRFPVzFIQJuKmcZI8bUrdCkUWP3zfdG9UEAsTHSHK5QGM8Gtcyb8Prsm5QkcOSHHvNAmTMWUGqv/TAlPI/+u4b5YCcf50a
# DATA 1bnbRWcg37b45afc4ZGFQ4/mdV8s+7uXBZ43hkkC77mggyILl/j9JPQwb5Z6nMWFu72djdA06p8pgLzHYScrNBJcoPgQyF5FpdBi
# DATA Fc8NH486ypUM1n+Razagf3emoxrDfkKwldp7taxsAqvdj3Ax38Qrq8wCFMcjsQPDFTW5RVIbels3o87Kv9dHWX/PEhfuAjBXx78s
# DATA R0NZwH5VYlwUuMBeAMQy0a9mpcvjFTehpY7vtJyulJbu9Z/lBVBqjoppFMfdm+/eqZXX/004VkSRaN7A2SL2v0s4YJSs7Vt0yrjm
# DATA Lg/6QOgH/eEIj6DjEyG/UD+z5lyP2UVcHMrPoU1d6/a88jNiuObj+X084FB66Vxyou67gGh4p25ryuY7CPP6YI3NhfI9v8kE2aPT
# DATA mI3Bh62GDc//yM7sMumMF/iOFF5mgta+4cVfzJWnpKPfuifP2xx9wH4QaM9ynnA4vAfU1Yr+qslA4aiaoFRsuoTTA0vIHsk2lzit
# DATA bmPxKMtk/4y+BtFgXIWN8WKXyJ+Ob3sM2MMT1x3TpfTdC2MQM1fRhCClqlfcN9IbcHdj70y/a1e0ij7vD0kry1otVMyiWsva7OC1
# DATA utuEtrur2VHtY2wcH/oIZoge4DcXGeK+7fgi1kL/kyDox2gbsSBPRBtnzX0UMQxRAVbu2rkPhmBsZc4HEZtZaRu4Gt54P9n4LBwo
# DATA llsoMIQiBvas6tNqsVk+6g8Tp8OhkS1mYIvY67G6ys5jiUsZNWXPF3BaBIaTgxvveDA6A+yxmAbSvlV3GRM960jAmAhogsGwkQ28
# DATA /GJN5+lyFUlSF0pVBD5OG0h+vMiSMFrFcw3OIQ8i1odblv6+rHURhpoGAS+P8wliKrIvSQkWdpztfPhk9/PQZ8S51UvZViIGVQnV
# DATA ER1dbIakNmI4jSQY5Vj0k+LF4WQavKXHGCatZBbX9ZtePVQ748OHkLVlbRENXQBB5VwtFsl1ouZF/N76MFisasDyyyzS1ROqdFRf
# DATA EGG8NsiPIAqy/+x46jLa4qxoACVWtObEycikGOzsZZrFU8ETAFX/gLXABHPQuP/g4UNORzEr8g7CHQggnKPZkAE7zJbiKggGUm2Q
# DATA 7vSm2lYWK1F10nxVmZveaaDRnTzDHoE2jvt22EFkR/MLnD86Y/FgzuuZet92WwFIFYi8bzmVhPpRmHu8H8IfHa3r1W9pTeA1/tWJ
# DATA KFF1izWnAhSMWaUPLyhRZd2pxi2Fb3Sxm5TwvjTTOCOJ98T41KrRolpDHxaA0F4DrL/7+a5B1UeaZn5tP97a3tt98vjxRcUa0sHg
# DATA w1M7RHdX0PwpPmqeWBMKZkkgB0lQsBRTdThgphzttX5vd6JmLqa8pxYWb2Ka4bhvxgaoV9b3Nre3SNeyKxJIL3zIImdk7uEqPT1z
# DATA T1B0NOt7248273e0MVnx286TrfUfrG8+BHdy6RP0rRy3RY9ccOxo2Ukxg38GR09uGCgmfndKDEfmKHpVymPGTsF8zsJK3dJyr/En
# DATA az7sqQ1prTqO4arOPUYGk6mUQaMtC4XK2DFbClns1fYTmbd45qRRwDuNbE+6pt2iG/46dbS53PvEkAzCUkGcOyFeuoZP48JChEKA
# DATA LkShBsnUYCvTvVxJUmqtSOFvI5TCdc6hN7q9lqgEfSnpOYj9fuUFGxZ0aes9wu8XDOH+cP3+9588RkDTqpB0SjIUCOtxFcAIwBXB
# DATA UqfIHXieofOV+DawREdVA5Puqb5ml9wRnNuBxenx3Eaqbv5hagKR0tnmIjH5Cqzz02GuJC1nA3Unh8dgF2iW6R+4gOqrRPqp0Ei8
# DATA BZ2C7aBRIdQZ2u3b1iUwilGgUuBLve0o1hDuuDKckmqIDPday4fYcbralxf1UB2hJwSnrB2kBK5FtQNcer56gAtm2eIaAjqxqZRk
# DATA 7M6yp8C5JFMYg78NZeGSwxEtnUUyeZgN69ECiBqQpxvJXfc0JJ8otlglD0/MPKmLyZerVA2bEPzBU+HZ2IaY5oLCKyfgVpM7h11w
# DATA kXoyHT3PlQg5GvTqyTA/ZWjQOrMoidyh1yFG2pZsIoKSrlNgt2jaEfMEi7BIw738Bcyp+MZ9udCtlOYY9WGf7+5tPBIyoN4eThNq
# DATA s9QEehm4AOEUCbcGL5qeq8Fo/9VVN7KnbCWFGie+pU3ASrSkS4ON1toQ0Waypulos5Ke1QPhSxKzZoSSaUrcxC0Tfk57v5m8yVG6
# DATA yHzfIc2f9D4jZxmHh6anp6cUwgabUJGt+E6FAurF5eKYmSF684v7Qv3NR4jlJc5uA2KD3O2QTmLQ42lT8lR+qv6GA+dMIZTZfQsz
# DATA 6NWqF4XPdkqHGx7gHxcyBsvsJuTN2o3XQz68kdycN4PmC2lt1/56zspJGEJy7owCO5FMdNQf9ovjMnrm6EH5BiE8ZvMD2Py+9IU7
# DATA RyY9ehYUcZwDsUSMMoiUWYtQlKDpqPbRpajIt2n382gyJ6kBvdIdQTWJqiESUsw5GqlcXU+Nr39crAMtSMZ3Kt7gDFU0blR7XEWd
# DATA Zj2LRD7TjchlNDJ6kRe5bvdfkEeyKKJpZ+ZtJarmR+qEDNFXrnTPSpUkFw/Nf/rFlS2AXEG95Di+udhN5MylY0y1mGDVBX0ykrgl
# DATA J29PJl/AbIed9YRUxOEMrVhUNIvL7mKwbY0rL3dBTHIPL9ExaXpBgT6O7OdL+LAK7XpiftAiRET+6GzB4i0g0GOx0ksELfLCtwgu
# DATA blqNxl15gHeWSkr01FSPW9d5mRvH3s761u76/T0braRxw2MGcXupQam09PbkXh24IlJ9LsI33I25dBlhNPKpYDtWRLScZS7Xy1+O
# DATA lSiLEZJiHwRpxp1FZ5R0unjCudGVvOG6dBZRj8y7iBzOJqjDar2RDMV2oheaO0GbDt+r82+7/Jk2TEI2Jyhv/Ekw5UF8OoNrqO6+
# DATA uU/a825T1wxws9h5xzc4My3dgblqf5pXV9SlbJiC6CxVCSJVuiS5Oxwx4BIqAq6rZ+beSDZGwVpKnIQeeNJ/hsFg7tFyP11yjeLh
# DATA uKiWrHrTX/K2b8/Ys9yR4/TywqxTsiqeiKgdxNyIeKTyNhTv4xX6acVGt5V64h8AX5SOHxO4b3ij5A+8XV0+drstI9dr7KptNCLj
# DATA onwbEUZFT33UvVJxNDDVU/umTnfjXqKTggLVw/NQQYvq0SODY8Z5l9ttzsSLJarQ8FxmKJEBSBKIHVyMq7Bt5v72DzZ2PoeQ8o8e
# DATA bt7fS7MqumWGO/94hcMKVzJcHLJ1lpAsc9pNnzBPEX88l1pWDvjb5I1c4JphOG5O43IuthD6bIQ3zU+3p6PArCxReURZG2FLs/oz
# DATA KxV+pLEO59dvSfeAr2vSQugvBV/6zvkOwkojzT5je9fqd5L0WT7MJ7gl1Yf6nHh6H+Op2DQCm/FdnCOMXOhbsrokT/vdAUVb69Pq
# DATA uOHww/I4NOOSEY/6ukycs9E5XCbUWXfwLcV6OWoaHWNx+fAuMn8YBsGQAeByFQvcOupPMMhkCHmMuITvL6Ht/Fi0PBOwtyj+lxZd
# DATA UQJswLUxbLra+zpwkPFCt6i5RUO3YuEjbwiDHQIYv082QSey5Bq52+rcJdmCAw20ec6Cg/Qk5jcIjGL9liGLFVXFQsIW65FjaC7r
# DATA mDN2VOrpX4EyzvS2HgLtZW86gli48CJxAFU+hgDKlk9exHx5XTg/rTPwmaprW1wqmQxWUmZhhSJEl5kBvJkVYLcxnQMdG8moYEDg
# DATA +HkR2EeMI2INeXvswGc4/MxwLskyOKsp43OIG5SP1dFKJ4pojk4wPgRjzjU4gLioSRNkJaoHRI+DwpGrMrQJstJFXOF1J6xazDwi
# DATA LwDqmrlxRwMCDOrIwvoogAPa2DUgdXbNHIcdx+Bmz4ZV5URczPkyZksvqrq24d+B9lrNSkxx7YSg03TbOBeuDX77koEpVCVVSMIU
# DATA PZ9YSl7lW+WeUYFtiPAWocdClHNuIkvCXu23SrJImfu/DoB6kbP6ZxFjlemU/s6/rIhJjlLvBUgGIWwEFMPcvaLhXJJcmN65ATMu
# DATA TRCFxPO2JBOiCD9rX/ixHnJDXXkDLbaJLqV2jPCB2DUjMoq4CrVcbF6886Sti+xfkrJoiuAtKIfPnQbKQt/2265LW32xr0ykX4Xw
# DATA UPc/N2+c8L/SDlRuldg9H54xipMzGVeZ6grQKELuHvUPyY2431Mf9o/6+QRNOeIno0np7tfmbxKL3QmSKTwR1bVaIR/PrCKzyAda
# DATA r19bkN979Ib4P6dibNAQazxSgjczLLMlWCZ+pd84N3fdoyi01qXhtST4pIOxpdsRGFs2tv95DhKEj+sT2P8jHLbSC8CXYX03IVYS
# DATA hSlB3M8ui0o57U7UnQcDwKHfK0mAl8GsjAoaSP3SDkh4I/zE9MT3fLUQXLdvuwNgCA+LW3fOo78hUYAYsFARXkrJ/SxvTJ4NRge1
# DATA 9EaaZRd1QP5rDbonB70uFmv6GeDqOpcLDSGmq/UxVIY5K8ZCd54KdyknwrVptrGNdW1q2TYeGM0xj00NK+iRwTKgT0cdN39jXJS1
# DATA zg5b0jfDIaWO24+ZoRLfn0WUd1HfH8dQYfQ41yI+IosGn0tt+GUdHTuOBVM8CrJASvmK6WIvFXJklPsgCUz5JhQVxyKed2XiWdnm
# DATA c6SvyJis3KVnSopdGksRc2uHlzUqWDeqxY5trfR+FoVmD78u90OIFF/4ZvXxxtbGzrowKH+jl6ur3j+snV/0iEplXmQFFxVxI7JR
# DATA DTG9oAeFrgzDdC4VX5EuevUB36PSm2bmXCqrysU9pKogfYwnQefxxtYDF13X2jtKpOTLqHZC00Zkw+L4FvSa4JoWGqfd3xFSyAZr
# DATA EoTKbfIxV0WaF89zxBmvKaxNhsC39TPwp6UW9cDeyBrO9KjX8dYl6svPF2dqfL6fjo1Ykk34i+S+lqulx+xfH7weO+3NlTdtvNai
# DATA LIw3jbVE1r0+GO9959BX8zX6/g3VBq7KwJtG5+rhTVqJ4zLW6XA5O2SpVEDo6YC1oYZQibAv3PyjSl6coKvUM/y7sT55NoPJfoxv
# DATA agJWupVuEgNPDmbDnmLjiSJ/3UECRFaziwIJ42g2TXDeQPMFGRigz0XDJEKGmgHRvNPlxmrp8rJEZgPNZeuxUSSUfUHSZmUZgcSi
# DATA JqGrZsaoWSu/o9lbnpDb52L9YQkI2MshTRgJE1O1capbgzm6wme8bRbuoCbPy2ITaT6MEGz8Hf4DXxa4YbJoenF43YCOB+efDnCo
# DATA FEBnC/yMOx647eBLJ/umdQhQb2LsxS+jxVD9m5XklZY5HjbF09p5VWP545nqTJGI3YlEMTqVdbP3zVaAXnj7NJgnR+R0J6DuzFa9
# DATA dBL4TVSZGtr558+znbPF5sufHP6+a6ewl8yG6m4GMwlbBqqeFYqqlsyJYzOJzok2nuAPa7yQW6BqVsaTvjoSApqZml4EmzkLWMfq
# DATA PENXBDkk6MB5iiWYqeDfcOkP+6PkYrjntgCJoJiq6/wk6NCaIvnmuJr0NqCMsyldRIIAc1LbS3E7q1MFpA2AiyviE3U6qOrqdGA1
# DATA Oh32U4CuKfl2WkOeoybsD35//wPuhPtIaykb47O33caq+t+d27fxX/U/59+ba2u3bt96Tz+j52tr77337h8kq9/GBMwApUI1/wf/
# DATA c/7Pzxh3fp3UXNeba/XrKLJcb+6fX+/3rjevo4A4VXRGHbnr9euYW0M9fvU3r3/6+s9fffX6T1/98tWvXv/p65+9/umrL5JXXyWv
# DATA fqf++u3rP1HP1JNXX8Nfr7589Vv1sRCcoIr/W73+p1d/rwr/tOSreqL+/XPVwm9e/5Uq8urX8Eo1qoqqKn8Fran/+5V6+uvXP1fd
# DATA +Jn696/Vh1SjKv7b13+pXv7i1VcN1Tyqwq43z6/rzC+qE/eu9UYIOIGpOt5/+nR4D/5IBkpSaz19ej0fqv+8f+847/bev3eST7uY
# DATA V6nIp/AStXD4Ht/A4YfHL/r5KQAwqT+1Jg4en/Z70+NWT0mnh/ky/qhrm8NyoYTGvLVm6zqeTsfLwCdewKf3qZblXci21p+eLT8e
# DATA DfqHZ14DLMwtF5PD5Gla5IOjp+ndhKbcfzg9G+Tes/7JM+cJOuU17yajgx+p5edXQ8X8oPBBt8iXVV/EI4B/WSZxzT4NZ0dsAq//
# DATA 68mLfjFD6XmaH4xGzxNMsqOk5WfHcLc5VgzpeDToFchSp8dKwu4q9poUJyCA06UE8mQnoFdXzxV7O0nybgGGkOkImGsj2Z3Oemf4
# DATA 7WjS6w8B4Ikxa5VgCKL5CUBPYq9xq7//GHTmICYdgZ9K8pPk3876+TR5MRooEfLeChW6h55Bk3wAw+gf0shUd4/g90q3UPulWIHn
# DATA jeLFM3iHsimUPVHVr6iH77w8GWCrsiZcpeI4z6ex+mAJGodFccnP0KKoP6OlALD+oMiPoARcEPLJ+/dWqKD6A08CHBNIUohbBJVJ
# DATA 8LkkFVi7OiwDVSX26Xl/LHvzHWCDUGhXvYDV4X1wb6VLpw1aFd8fwAXFGY41IkI17qqoOobdF0rW6XeXB90DmpZHIH+px/1nXd58
# DATA 0EJJfdsv8gmcY6xLlCrU/unnhSm3O+7CAU74uV8ctqApuwP78XQ0eY5rg0VXVH94UmHAJGL24FM9P/c4oZSdijFYleALokxr7+8d
# DATA d9USjkG2NqFzaourv5XMN2yo6tfevzdWxfIEvlXH4yw57r5Qf4xegJYY8hUe4wGABJT4GlYDxVXYqaNG8v+z965LjhzXueirlEOW
# DATA 2K0BMEDh3s0Z7uFN4jZJcXMoMRwifxSAQqM0AAqsAroHGk8EJdnW2SHH0Q6fiKM4jjjbsX+c/5QsbtOUREXYL9D9Cn6Ss761MrOy
# DATA CpdG93T33FIi2UChKisvK3N9uTLz++hZmn7zxjtC9NTb5uhiy3iBpsPDOuCluy69dXb31UF0nOVbhoa0aBm9xXxe6DD5pnidwKp+
# DATA TS+k+TOYfVVFF1LBQmQ8HVCvzqW3S6PdprzCzqW211S7uiCV7t/9QeLNIsrYYkaVREPLcEGVEsdjVLeP6n4jGPcXvPA5HMc8iwgD
# DATA 2Unu8WjvDZLgBCMOdhCihqm9jHF4gziUphyEc/Ai0kyEMPACfYsyjhVmpshhyqR+TFA/QjBdav0i9mfKexsGd/fVIU0JYImzfI8i
# DATA 67KrAtFjmW0g3UzxitKjG+/qts9lJZNPwzP3eGT/TjCZHQL3Hwf9JTLk/fu/ehfKv7SazvVtDEroT8qXk9PPXuu8vfP253l7MctL
# DATA OPkr9vGXc/Hne/jnyMFfsX/fyb1fzLvfiHMXi7SLbxz6s9ODeMA/33fSSB+nofag97TblLAgvZG9u/afdpGBa4KsmPFQHbWkspNZ
# DATA cXhGNZGqgn6UsPPlQGChIrh6GNJoF5xyWG4cBgmLBkzIaZNljUvsgKkQ0SQceL1FNJ6jBBgfUyky5fSHKR5htKXzp0uAN2Qeva/x
# DATA QFoEBAIH4ul4WfHemWsM14c6OTw+Ko7cFkess+VxDQWCATwMhyk5i2iUMsMC9PU0ZcYk734YPvA+I1vBtjC9SDEKxzOOeSGTXjAc
# DATA opUASIJhOF+aEv51vEgyH62KRkgn9ZLF1EDNHrZVhUnFe0tJGqFKUY7FDGgFOFNbIWw8ZQxDN0CsIQZIouEhxT3BeDmP+oxuqGxh
# DATA MsdegSMqQoB9HHoTHdLqj8L+Aw6d8hIRh09zmfnPz/+fVJUV0WLeX5T24xmlw3jSarOK9wba3+P1febWoIItUXKVFp5AVo/xinBC
# DATA LTXUiXLklvp6ENFYNA5LjAOhlwKgLHU7zXJOfWLOjU3P0B2mRjw+gqAMa3b3zfhkKjAPFSl72PpkMdgbV8ia2KnckgKEU1apl2OE
# DATA 64di6KM4labF7sWEIf6DMJxlnTro94H9xzE6Q7/P14+QUAQuRlA8cWWS90A6acV7P+b7FtxqdHuYcJOhLk2PQqIzZHgU6kGCzOc9
# DATA jDbRXIpASdvdhWpsQcbNZq56q+6V4UMCiyjiCSVmqmLIk5dcQ75DOTYboFLQiGDf30AGGA8HWaiFkkifYB0EyGLFex2Dj+xhQJMk
# DATA 8IshjS3KXOk9OCnGv4lJKbR/6WnObs5mpxnOjjD5xsD+ZbD+FUD9PGgivP/dR734IcGXn0Iop8dWWqYrj/HQI0I88Xhc7oU0F47i
# DATA 5CCdUNKjx0j30SRIyBoOqodYKTlKEPo5OA6SvXJ5FszCZP+wH4/pEblEuGz/EOPXQa09e3i7Vmk1PfkFae0fYj87Dfkn5ZMkmB30
# DATA yAIflKlsg8fBI0kmmlIHieaHUBEoL7BJlbBeWI6HQyrQQcX3w8nj4GCEdB7xPQOojnAnKZPx9x9Mqe8e+LOHj8VIStF0tpiXZB9Y
# DATA CU/A1zziLKp36Tsr8vfRIErJDS/pZ371cBw+PCRvcTQt89bBg34IcevDn1DvjIbLsupf+jLNTwm0wK8eNBqzh4czAQcHVBM0Znq1
# DATA Sg1/D6UFDmqzh15KU5qBZ9XfSkVj8JjO8zVN5dWXVWsmwSBapOpn+VKiHEh7lE8kT61m9ZCmUimlM4tZpfuwUI0HmMCoOqmYLqZr
# DATA J7vyyMomDVPTVHZerZiDSurHjFCxazwNB3eweP3po5WCcvHtBMTEVBIH1DLwKoNH8Szo02zwoNJs6tKoOSAZx5AAQlomPBjBA6lH
# DATA 8xfZKArXxEQKF7XBFO9dTKhbLPNXH1HXhsUc1AuNyneR7cvP2papaR5LPmi83vsxT5HYjVOv/HTfuoimjD/dX7Fhnkkf1KrVb+eM
# DATA rkVGt8G68Pr93ftxZrqw3ErbMlxtbHVdiEL+S9ZFyb/Krk9d81BllT+LEZdXBxHqduV0lNCXg+rjXHKE1T99pDNXfWwqxKqFWqdK
# DATA aZOxRT8NDxg5kZt6zPMj07+PkmhweETDUKXOJct1k2pV7q5wkcwzmwYDTqaNVIr93061QakOoe9A7f9oaxvp0tUqflOnKhVI+QqP
# DATA yIs/shNuV6vmkapXadAjj0e10sgvjeqlmRrCy/N4Ro+PajL6yeswvwJMloRK0IeGv5vM9vxKA68utSrN45NSs4Iv+zSiVxsqp6pO
# DATA 9g/HhITIJBB2RQbkVxoSWMOjVK5U60169HASPFRlqLX6o0OVqV5M/XNCBa1zpv3dMleT4bRUp6z5XPHIWq1zTtYoL34T1Zl/N7+5
# DATA Lm+ml3iq1inFejHB/JPcMx6jgnXRWu3+6HE0OSqlx0fGalhz7dDqr8pAgsU8fixz4hLvVxCPrroKhOlqfpUMuYQJ0x6e9MpeC2O6
# DATA yYg4KTulc2216Lg4XE6+f34ShlO25FqlWTDlWrVphhVTbess93GFoxdSl22py4bUpb9al7rW/CoZxFo/RHOJfIF4XGD0gP9Ix/OV
# DATA a+W/jzkccm4tFPvpprd7gXguFdW/Awj8aRF6HBikcljolo8riAY9Ak0D3ziMHoaDw5+WOQZD5T5EpyzX0MqH0PagmkZFbxiizbCA
# DATA cnLK4oIeIRU8+bhCkCbWg2NZ1AlbaLv8qEf/MXvfMPYuJtP0oDZMPPp30/jGHZTT9yqEHOg1XFYeYjWsyZq00aSOIHcPo6NFEhog
# DATA mV3tBxwNtdKpdPwk658oVaXDr1VTifNtoVN4viZ9tKIAf6FqmtXMrPnu9TatHuYBKZ+FnTuTXak0fK8Mf007l/wijwbD/F1UdWi5
# DATA Rzu0ZRLOaFa4Vy+RnVOj7FVL1LI0bGQ5elzpB8ngkeVZLK/TYldftMJ0kQxxWPwcfLEdjsp7vdkBZv/l/igaD1aLybdUED4vVSYL
# DATA mpQ+sgECX6GE8LttPF2pwxNs77fRQHdtn1oPn5s0yDbo3zr92wK0KrQT22euAThml+8uG4C6cTBIpDAaSpkPpvOR1MmeP933dFk2
# DATA tYS/itoeV0zctGjrNAxQsTBImFs8hQakAo3jh2uF18cHpIhYpeXk2h30bb7q2c6vXcV1Kk8038VGqTLViKOHl1wvYfmcxxXEFgza
# DATA 86/TLvEmXsxZhYjat1QEvl2gB/preyCnJZsKH+UGK4F79jjvKZvbYgOqZOw/GutmlFZfqMtwdDLiY5kYrQ5oUsajqM7RARVlvjRl
# DATA ZE9Yke3vOYxdaWrUrLqfL8OKjkWuQdoNu3TVQ9xV5gUc9ZYsjjmOHu0ANwpzFBo5aN4U9cNHdpUU52O6O+ruIX63Io1C08sjC0SZ
# DATA rFd3cBPyrBdgukHzwR2MJGcbnvnm4xsw3WqHsH1Kfrz2qrsBtHwuvZnlmNVPKTn36dGjQtyAOkhwVIyOCLTdYpumgXyZRCZ5m+m0
# DATA VieVG7pmLyhgW92TVnxrARcUh3ABBCpJTyaFeOSgZs2zag0eKaUrZBVdDN4MgnQU5iv4x6NoMAinn+Y60F+IEGEwnT+m7vbIxMEe
# DATA MnS350aYH2Tva5zT9e2q7Gzq2IWwWzBdniAM/RhrI9LKw2ASjZcHbxDEiskvlz555d2op/fQvxdP409eKU3oD6eb7/NUlwPyw9E4
# DATA tarJ390eVSzlUSEqVQxaFfC6fqeXm91yF1aTqPO662HeO3KOfTXxyVKs2+5+HejcAQAWTb6T5dLqfZYNNOFf1Q25sAbPVHaLT9KI
# DATA nUWrCzPRDeZQmUXjcTmJT85H2QpTz8OZaXU9jDaynzCIm/7fUAP0HCE8Tq/YCx7zT7rhaIgcB7OUUIn6YE+gbQtkxzwfleYDmZZx
# DATA XRwgNzk/upMxzrdhrccVykH4iEdyGcAParfLNfaNVozIAg2CGeLFfLaY88mGYmXJnIp3+5exbLMGzeKYWzCPk0fa7a7DsmLReqAz
# DATA Bv34v0zCQRTsWRCtRcPa/qONQQc70lBvYexVUYV8b1GYZNU7sbHIaQxMd6WabJvh+enG+WehU9Yxc7WrMj+fNEGXJo/VPDe6EBjT
# DATA YHVzfuyXr59C1rHYkJ8h7lgtK4Bh87TcH+oYY9NCKfrBu/ZcyjZPvwCfNYxdtYtGne2C67CkUe7G/HBYRkIv7NW7WePkJhS+hOnU
# DATA VDPvHnYv/c7F5UFkzfyHB3IyJVPuGS9ppuUkHCz64aA8iblZ5Cv1jnVrYpz4d0vfPZBNH/QhGKLfBNNokoWMMj9/yIsi0ZpfdDbk
# DATA lI/ui9INS3oxqhjwEHzMranghxXylZU6a1RgFKDmhj2anz4ws43iTY8f51YM9a4t7BCkP97DyXjKa5/Yl3dw+/bJyUnlpF6Jk6Pb
# DATA frVava02eGED0evxQ9xY9apeq0H/8LIvLN6TDYD0nS96MpBl3xN+rubj85BcEO+Zqlfrg0YXGx/vvsq0J7xb6L1ay6t1R3X/uPN9
# DATA v3Fcq47ov53v11o/zT089If1YV0eRhbzq6IpecjwyQvZoYk8Tea5BPFY7W/jG7PNWGS4vSV+4X1z2e46tfnJXLUXnQ+yHT1mD0A4
# DATA 4LXwpdmAZ1VJt+o1Gk2v3m14frM6rld9r9apl+vVtldr1PMVM2gNemF1tVbbda/eqf+o1m6Nfb9W7jY9v0aPVzvH9PddJN2s+vmk
# DATA wuGwxnXM04UHXP5vNZrNajPMLpZN09dXXopUO7Xjhl+bVMt+rYFXlrtdzozKiFcTq7jkG3y/6vmN2nHNr49rtZrX7PzI73Z++l6j
# DATA 3vXqNTIfvzOuVdvlRvtHfquTL16n3w2DYCXJdpNqpTuq+dVJuVWlf47xsUGX643OqFajy80m/XNMHws577V61cZwXc4bGy1VbV8k
# DATA Qz3ACcVHKhJ8oCz8kOf3B6qzHOqp7cG3Ws1Wr44LJvpEj/D/Dg2gWb3iH3wrrIXNsH2oYmwH32p2W+1281AQxsG3esN+p48nOOxM
# DATA Pw9adX9wKMv7B5+8cj88ikPvh+/QdOGjYETYs3SPt4+lNBSW0zCJ8Kwe0na6HcNTBbstCTJlQ/qBoEnPzwedOwIEzO3GG6n5zfdC
# DATA 6tNRUJKkC0tzh8VAGMBZqV1pHJ+U2hII44TVTrldpvdb41s0U82nWAyU2zBPNczqAzqGnvcTubtmOVQpkJNvgP/pR9hJ9OgCywPZ
# DATA WoBEAAuwSIJW1YuBGw8h2uJGjHxUoLoRzOZKW1op2nngTkX2VmyMYcN1IpXHq339J+jqn7yC3Xs0SET9Oe8kn/IGSO8vQVzm3blr
# DATA tkBWPluEyfI+7wuIk71037rX3HwvSYJlZZjEk731z90bj+lR61m1l++vwiVIHvUz6OEVbAek3PLc0rvlffLKgZ3BSTjBKW8ROHsv
# DATA mO1xokaVnImTH4TLkjcMxmMY9773CMQB9F9JQAj5eU/ZfckEtK/foareszJ1C1xn+4dGv5h1XOili/HYe83bk1xURkGKl+3TJXWF
# DATA kpIrB1YGDjwc/RROA6b1P/Qe48hzf0S5Um+4SIp4/LFdaj6cL8VWorSP9OOpPK5/OFR1kSt/uqH8Jck3rGR6FA2XWiDLVAu22Kwp
# DATA yxCHxFczGSz3MHneN00Rggr3L/c+eeVbEvn95BVKGqRF4RhisBXcrU5n0I34dlhIchSfbExTwOiF05wuJnvRYD8rzfuLSS9M9jjN
# DATA T0AvSL9WdG3mHh2oTaR7QguHxIUXg970ySv4epu6czQ91Mdc5IzLK1nuFwmy/8MP363Ijssf8PEQ+g4WOO91cPH9GOl8WvIeIeHH
# DATA aAx5NLA7kjz91jhk3o1PXgm4GoIKdv+B+yYZ45vOL3oT5RiX+uOo/4D6FLaefhRNwngx39vbRx9HppLwmEBFlilKBwrzhF9VVUhW
# DATA sL6hWwGzCbzcrqd4ig3Ne8MpCo62wQNMqDcBYchbx5TpdxVnC6WRLnqTiBqy5IXH3Gx36TH+WAH7DP19UzZm7amm5oRoOk5ToR9B
# DATA JySaL/f2Kf0pbnissvqXyN6P5cBFcBx+Spms0INvBf3Rntr8yS8aE2hOAyG149GFMoSvyM+PP1Vv/AsZAaOU/+7xDfRG/dyPP9Wt
# DATA RPWP3fFgAN2X9OX6kjkz+f4KeZXxYhCmKhvZgEi/0vvMJrn5PU2ijxa2tr4ha/e50+4twQtqnskbP975GhnmfSkODTDyGeeNHh/q
# DATA rO5lj69pG7YXvE8X5yqqSn/eoTqoAHIXgWqa2u4dIxdQKb7jrb39wPtxpcKfB6V1d5iGIgScopicDx5ercJIpnNVhNEte8ZUq9mH
# DATA vpgN9Gby3AZ+Ve+vq23v6/e4H8ozkhZvaU/VdnacCSVAcRxWuIc/ln/z5m0WvPI2Hj/MDJxvSXWz0U+mUszDm5tQHqY2NKmgEZHI
# DATA Cgb45JV1O/nsbPHvkjH+KBngZpDkM3uQ3/VILN/WmSifvLFtVEGQjI3Xwi/bsn2g8vIJqEAnhD3E2kwWNlnOhvrUGVDWo78Svpse
# DATA 0WQQ0MdjGO+Z99LFgpXp3rLBrg7NgYr1lgWzyexG2Y6uH8BV46H5mxrJ5Qby+jS3YjDGt+jvxeFeuuY7wolqqp8rmZmQOeXXpBa9
# DATA v/kbyjUMgsavyR79id+NT8LkDaq8PVPF1BFSJnHTr8w9TSgJBWe7xokJuq966FkdApWaNzq6YJsGkzeCBIiu24NmPjeZJXJZ9r3v
# DATA fMfb01m7c0fnBJnihIwJmHq7c0cVBfaLW2RZj978F5wF6W78cV/KcuuWNJQCO1g51NXPXzK4g2/7ckeWrNQHRsdq5pEU45G0IW4w
# DATA ichv++qegvuQtNhKOYdhyo6DWl636JrOyP0IfdEyChTHtOPWDpx7iF6EPCozpUrWieznLQ43KsSxt3/nLmPGT1552xwKQze5tQfY
# DATA 98kr0vWo/N+V7zwH5O4+j9/Gtro9f/8WCvzvv6t8Qv+bvqlnyXE851CrF8y9Gs1YbkkCfNiMEqCH1r+HwNPt/K3Zu2r8rv/4jfWg
# DATA ztAOz/Un0rllBpgdyHQHs93B7PMOZrsD2S/0gWwvt91YnYN+pg9qm8gZ/5w7ATi2jm/fnzHrHjxbNICsiT69nd3O24r5nNyzdZ77
# DATA eTnVeB5xix0o5fxLxPnuqzTSFruhXiRDNsxKRUfWu6wVPLkQjPlb/qB6cfFKunQ/RuXKm5bTvs6GimPf/cHK2hfDVMIDhYP/1jP8
# DATA hcvBFTC7y017QO0OPhhqL+ChZL7EpmLz/Ex4A9JRwCditUV5asMFTQv5OPKiR37NQ1TXwxyE0vyM88G7lKI4qXg/mIVTPuc75LP7
# DATA 9JA6zM/G6lFaI1gd2aQn2xBY8Al305uh1UAJTRVvwI7MO14hxq15BPg8MWeb0AKB7COcSzM0PH+FY84wOJzuZmUI74OFCfd6U1xm
# DATA 9iN5R0Q/LWaADWnFA5biH1OGVPEQQR7qMQMgNdVtCC7HTAEwXCSEIharbAgv5mFbk4JDbw69nYfe8hbm+HUcv85FYdtGgHhdvDv3
# DATA sYXNooPAaxDbBHGeYeB5ehxv29wldvd5Nl1dDsnx+gfjDyyKqC05+ho3NgYhwbEcE9CVrKKAe5P9VyUmqjvglNej0EiSmnnODFfZ
# DATA FY6K8faPSpM3EWkubCo+b4jCxUnA+42aajNJOOPdRxUZ2W9zHgtZlSiEMQd82yGj+imTT3PBZLNeaV1hNiUyQj/rKA1feFUCrSpT
# DATA +h6TKfPQqzEP+FnmfLz5bu3Ar756O1aosHhPU93T3HJPrapuog/ZXbclW1lRFFbXtalWwejBrBvMbcojgg38BAOJZELv5T3Bqpxq
# DATA NRTeS5tmdklGnuiYXzQjPz2XGrgtSWD+pGpL1mntVLJLeoeauXLXApwBJmTWAGBTUzFolG6/oFKB+MUAyvfIGdL4LKBRR62t/g8f
# DATA G0655zNQNI42SgRHVrx7g4HHZ2IVLEi1+8wwpPcu1lAUqycmAsbTLkC/LoFeBqUCxGnEwRuxC4PeNluMx/zjAsuw5NSjRIP/H6ah
# DATA MO8IiY3w/kS9iKpYqOo1iZS2eSzYppwFgiUAFgylMRJhXhOlmBZSkaYy+GmWK8brYxDoW6McfGAvZL5MrjQe4KVJuDVefNRsO0AH
# DATA nB1wPg84FwCSQ84OOW+Hw88AY+VH9DbuHKlw5gUD1Rsy2FzgbIRzMTxvzIj4IJxTg06PhNouT70o2mLxEH4rVhSQGVOi8CEWQXIh
# DATA PovtitIKasviq6M6889pImfd2SnHdQmZGZJKIBjsUwLfYiDZZTLseDjE9i/Q9PFYkHqj+IR+9qiFxF1yXVc8BS5AaUm5O4bfxTgT
# DATA D3lg4Dq36CslZsXFyTu9ecDRzHsJ3NXYeDpTIrto73JQLugTxgGR5gmNWFnJ4HnLPGWQDdEsmRqMU94uBqSDIh4RFkv1qDagxhvR
# DATA aMatxMWUUz6UwpRJxRFGJOh0JHMnATE6XhZPCDXOFbtgAFTwwNNMIVvK+Waw5JF4e0HRhhKqRBvrMt5X8cdhGFKxBtGQqf1odgeg
# DATA BoJD7GHEPgQyq7lswWAdZfoFXRG/MAT0PmI5H491CpEgIyvWpkVgkExRF8Qgut5iKUa9nMOesUl0SyE/DNM1BRRYkTPhVUJVY+qE
# DATA UjlueQJWeBjZGF2QvU4SrgOxaNKSxpFQigsGEc7eiaMTnKrIJMl6PwT/y4AqkXAhYz8UHzhvQWCCn3ggEVcdUmaxM1j3RN4peFJP
# DATA pTXV6TBKJrw4sm5uy4X6iOpG5uPQ+p3hGCnBJMO2Tj3IoOds8TuV+LXcT/XB5khQQE3Pg1SwMI9O3nua3JNGVxZ7YCitJL9NDJk6
# DATA zwOGx5gaEPCllg4W8wjDRpAwT9dEMU8y+6kMKNCXkrAxIQRcV1OKjaX9q2l8IvaJXkJdBGMkCFt1gd+MOf059lWitqUvUoFmCCXw
# DATA 0Mi+TXCJFVdA56dWxpaGaGxEuhKeLiTU3FR9hJGowqSE1OQ4II0dGcEKg2xuGOYpwnRZZJM18wmbVtbC+YKZX0C0//hxyWjozI8g
# DATA 8pssbQWd/+/sF6e/P/3m9H+ffqk0cr48/RP9/4uzX3un/wJNG/rhc/r316vSOf+TfviKbvoK97P4zZ/OfnX6pUdffmtEdL6mROUy
# DATA f4XQzs/PflXyzv6WnqNncBvUc76hN/2BZXz+nn4QTZ0/nH519kudmT/TLb8XoR6I7TgtnedgNoNBGceXaMDp0Z95jjT7KIwpnSTq
# DATA awhW8d56OBuLfx7ziBjK2JCOohmNFmMrGqEHR6wizsIsZpDNheLxWPkneqmm+d0qqoPlRJWe6ilOWic/v9EjyE0L66xrmeuT18lM
# DATA x9wKSJddLj4wFr5pc/e78p09+hUr7LBfU249Vptb4UydwM6OzXb1EjtYew8ZfaJxSlmIkcEvag8BmTQMc8B0RP6E65Hp9tM5ZqqF
# DATA 3cpamhNJmEMp0XxFX+d889sc0FzTs56WzM75xXA6Ow4JXAcS0II7lwQAL0lw88ac/7X4/p1c/0U9/804fjHP1XrINHievd51HWI8
# DATA Vg2wFE/+1WvKuyrkQa+bzNRKomo8qrMEL1XCN6FUTarqpuQpCmwvGS3nowmnIgdMuIJ2leBRTZYtRNJAPGZ5mQVWasGSPkdtz1V8
# DATA Vo7JDYPjGF5Bac3oHOMFIm7C7pQe1IhBnas7zPCCKBYh9gMYcRJM53ZYrB/PnMaO09hxGjvXqbGzq1fZaZqzK0q+Ych/GcR/FYDf
# DATA qe04tR2ntuPUdpzajlPbcWo7Tm3Hqe04tR2ntuPUdpzajlPbcWo7Tm3Hqe04tR2ntuPUdpzajlPbcWo7Tm3Hqe04tR2ntuPUdp4l
# DATA tR2/GVxWbac9bA77z5Hazura806aO1y7qvawK9Pjd7VaOYa0ZqNQ641WJ6+bE4adoRI2wuFGyl6fE623mAakz6n6kgxTZdQarbyI
# DATA T50qfI00UrvhNfyqB3WbWrM7rnWqnt8qqPa0as1mp7eqlNOoe41a90e1bmPU6Bz7fnNSa9e86o9q1fqo0T6u1/JZ6PuDRq+3phDN
# DATA TjUrRM3vmkLU8wn4XX/QXFXsoYr1Gm1/pGrRUs8xD6yo57QuoZ7DFmup55Dx59Rzmo1OcBn1nOYgHNYy9ZyW36q1B0Y9p9/pDQfd
# DATA TD2n1WrWOtevnqNsvMxmbPxCXRR0tLvN3bQuUFVnP1LqHp+UOoykcmtMzf7ocGelneLbVIDbDm0JxFB34WjB1cjt2Cmuyu2oiWbH
# DATA gFW08SHv5BgFg/jkoOohulH1dEvmBHq4X6++QofdDTRvy/pJrtYLN+XWysSdF8RwDjfsB1j1VkolaV2kVtZtt6Sshhrl2nRHySyj
# DATA YfJ3fihVjRmbVXxyrX0ORsxVnt2YqjB68gIU4lR2nMqOU9lxKjtOZcep7DiVHaey41R2nMqOU9lxKjsvl8pONBT8hnUPWPwj+5vY
# DATA zh3lMZXjkt9KbIv7h48tmZ5HUm+ojDucDE4dmWRu0ROQ3/nklVur71BGfagdinrJ6o3ZLeqABt3FOPdQiQS9j2Nc0vMZyo+XfDpH
# DATA v7WYpYr31+oMvHUojQ+eoa3JoEwWyvoG+uG1bR7/iqrCYGZTVF6cqswfzrMy0+j4ySvvWifvTDFouFQlkIlu4ZyPO4LujqDvfAQ9
# DATA fyDMnUV3Z9FXTw1u5Nt8Fs6oF2w811tschqO/DEBLYw5zdhSFPFtNAiDNCfdwieiwWwJ5SL2NCkNZ3JOWDOp8Fa6wmnZXc+gcxGY
# DATA nxG+nMn5FCUovQoh1Jnw8fWYdhH5W3MYVO2yWuWvV9gVJsifFBu8Ig7XP2Z85uYKb7cF/WfI6ZjsRalV1ZtZ3g0gZmp0+ZzneLfu
# DATA MMOn/dQKQzsQJQ53YkCT+5jcdROhuxpSOa3vqc+b75bj9cxyx58238ljrqKZ7Yeb75Nxm8vPn7aQystBU03nLjjUZnOHi9nC5Z6z
# DATA BMTPbVrX7BdE63mo0/MA+aTrvFhnBbJNDuubUUBQNVtesuDa+M/f/A9TjmLGrfqfMUUpxpxxMMv4V9VSIu9JSxagSABGi5mKYQom
# DATA eOaiBltpRFbIokzBbEY2yfy6NDCj99EkdjqX4//gY52D/0jz0DJXNS9+aJLZEzJudVhcxbzsnpmdfNZdIztYbQJnuKyKYmpGH72k
# DATA CxwLZkuhey0hgCJr64WaKDPUizbQ3/2vzQ2kjV6a5x00Axlyqhvoo5OY+mhCA5unT/mlCoLQmLSYIhJJLmlW8d4hLw+QM4mPhZCC
# DATA ysCEAyA2OAp5WEUDyf5h1U6hZrdQrfXkrWJKcGPtYoaFizbLP/zPzc2ihhhpFaED7ccJTUZMz5mqibBc5mlOjzldmVdZPnmzAB1r
# DATA INBBGHyHNIbHJ6qJ8jiSqdkZFuf8oHU5mgNEP3kr2SW6sYbKxuULj3C/3txSeoyXpvo4SCYe7+7KhrgTXBNxnMExuLCpZY6oYXj9
# DATA AmNdKO5+OhAqjZDZY8EzHU4hgiMtoGYDvZCVO6K5cHJgd6z9M6tOPHn7ZMW4sdZ5Eg/0f//L7h7oDTjZMBGXYPGATxhXU76SBwpp
# DATA c5cKxsxeHniTBfmfcZBgn9wM9MmoaO9HAh6VgyGIBA0D6TZo8SdviVx2n4eu8o+7dpX78XDu9WD2AVonG9bg43tURRNw2YAzpk+e
# DATA B5MDZoQOBj8JsD9HWXyKxkoYj0eTaIzzBqgpsFQQUv9sEQlbDVgQmVhFGlAzQl9BV8kV41INlAeBEtG0QaC5ItV99/1Yxx41pxDP
# DATA PlRMME5ElREOOuZBXDesIv55Eu2gl4PcxYlzu1DaJUJpLnL2kkTOLqrX/UywO+b2X26X7ZY5NznSObZqEqI84qDWRuXuZ5QF8jki
# DATA TTuPG9re93gdKt6rveTKtbzX0ohuUvReLbm6zbBjS/AFk6CKVzOU2BxMKknsSNggT2ITuMiCTEq1TwWEJxDlNjR/WUOXvEUq8qWg
# DATA BaRksDNCipAWubDXWI3i52abzPg0L8UF/j4iXdMjiAaKwLjw9hgqcItZUAvfKM6sA0MnClidkYraTKIex0wIsc6ltTDvAfr2sBEX
# DATA fJvHOXuQzWxSWbxdFZyo06zDC3ehri3UcOVlAo92Eg4+Ovi4M3y0bc2tw7p12CdEjRtB6vWsw74nup82U3SmePh0lCpuQiWc9/7A
# DATA vPjYYG6ZU/2UyWurW1fWC7OFpGx5bNPaor28Ya/WbLq/EGgvLCVseioX/s3FtDc9UQxTFsOsm54rRs+KUcGNK6e5VuBNVsgpzGkQ
# DATA DdgeZKHptVc1faVqFnUv9Mtlz6loiatzplrpvLgIjkPmWn/PRlSe1r2nQd3GVBIy06/eQUWcNxVMlrkO9PxKiGOhac5KqDOM9KlC
# DATA qvHYfks40/5EZpwMwUM9kzIiktR/zGrVgqECpUbP4Lk39UCCscV2z54iCOEJgIHs6qmPgcRl7JF1x4GElnlfOeUExN1YoFFP3I5X
# DATA Gy6bN64PGme2lu0thI6nHqOopQstfL4G+IuDki1xQKZCiic5bcD/oUT8vjn9E/37x9OvIMP3lYdvLMv3DbT+/nT6JUT5VtUB/9fp
# DATA n1nx73fq7q9Ov/ZYKPC3p384+z9Pf3/6xdnP6dk/qES/VhKCX5/9Atfot2/OPvfoCxQJRQgQyoTIgzwHwULWDfyzEwN8HlB/buwe
# DATA hieEHXgSPQtAXatEADCqT4agj+iBskvLgNDAh1XZe0pWN+6x5oEannt60NJj9mLGr0EX4vQIZPQlfhLOF7OtEoD3QHXhDRYpNrtQ
# DATA f3YCgDm8r0eJm9b/W22W61P/Y4TFCivZrTl7K+qZ3w6X4SwKCW3o+99SFzywDEFCO06uWAaQ2cNYEnoxZ/+vzmhRF3NKgLs24dVL
# DATA AdJYg0Vw6vPTaIhBh8XgWcQZ2+WS+CE4dEI+uyxQHoAVVkiDW3+OLQwLpv6XH1O1+UTvPdGGJiFVQuKscYNpXHQ0XZEF3N0sN2Od
# DATA lY73tMQBdy+MEwl0COHqEIKWBrwUMHg5goA3BgquARPsBAkujAhuFhCIiRarw8CAZ6ZXXYckoFVqtfy1IYtaXIzDFw+W3lESDBaB
# DATA Ev1Ls9UH0Bjm19hYajC/KLGUTZ9Ymj/m0BPW2pgWMZ2FfXh+A8V2Egc0fp2ZuanAqeyjowocQr6MDbAcD8swTh5nyYYqHlhscXw2
# DATA EOSAGB0r4Kk8KG01FH+W0KWU11JVayv4JouEnFm+0VRfxXs/hICcXJBNe/cXgCFJvDgaeYspNdNczrDzi1MnI+hkBJ2M4DXKCO7s
# DATA hnaaJF0UUN/oHOEyU4SrnCE4VUGnKuhUBZ2qoFMVdKqCTlXQqQo6VUGnKuhUBZ2qoFMVdKqCTlXQqQo6VUGnKuhUBZ2qoFMVdKqC
# DATA TlXQqQo6VUGnKuhUBZ2q4DOjKhi2w8GwdklVwVrHDxvBc6QqWFyB3klTMC+e121Y4nntqhHPa+frddAPG4PhGvW9lm+r7zUy9b1W
# DATA d2PdZg0zqVU7nl9re7Vaw+u0vW6zXGv6Xq1Ro/aiq37b63QKsnztVrfT66yT5ctlmfdhruaXXmhJHtbaJr/NvMBkNWz122ue930/
# DATA e75ezSQTO7s9X5dXqvpq+ll97fZ8o2nlv27V947vb3YsycdGvX3R99dadnvXsvzXd8y/bS/Stvx4Y7fHW227+LbY447VL4+o4re6
# DATA F31/vvaqO7z+IiKR0km0SKSMZZZIZL8dDNq1vEikecSIRPrVeq/ZzYlE+r1Gu9XMRCL71UF1MDQikY1+q9NpZCKRw9qg1Rleu0jk
# DATA FON5OX2wzNY55AjlcXgF6w6+FerQmIvxg3mtRoQ56CMvo9kMpvVr9rCoCreTqYC7KI/vrVTsOzXK2U2xMpdRveihdBGlBfU9qkoe
# DATA 7VprlZalaujZ1aJu8/Sulnzd6Fkr9snnAq0FQcctOxTUfgQpRzmlHybhAUgvN6s0mnooFYq7BfoVG7m0tb04mGKaTPDgipkIfPJ3
# DATA qSlOwalAOhVIpwLpVCCdCqRTgXQqkE4F0qlAOhVIpwLpVCBfMhXIVRHHSXB0B1CPRnWcMaMi35av+iQLKkFJLr5nMwqgV92ip8kW
# DATA 3saGyL3a/q1PXvmP31RY8fDeWp4BfmZP0g9mctgAb6Rk9k06PtL59y8knTfQ4/n40iSYLoYB8/TLqS45j0jdeSZH33CoKhDJhfAh
# DATA 3ciHPwkOpOTacgqJuTM67vS9O31/zun7NUe43Fl8dxb/Sc7ib+TjvNYz+sKIGPNB5Oy4t7iV1ww/59Onj7kJrk7xdqBRNVkY8gFZ
# DATA hTr3JpN9pZKoe+iUAyAZoZ9Owgxr5oJhtGw380ySk2gq615VxTrJq0CKbxL7bfjXzXqKxinbpnLRfFuJmKzb10zu/ea6zPtW1ju5
# DATA jFcrzc1ZN/7ezrq+qOxobxAeJSFN1c8pgZWWKYF9zZSgtbb663bt1/wtlb+RoVP3Eli0DBDPKzun5XFZD5HuTKQ36yPuOdiHedN8
# DATA fZehV0U4st5bZp3cvoFJ9oU+X5o7TOcylMiTIs9oTCJLg2/uLUXKMTcuad4B5q/QqdE4QiBQAUTM92YCGwYR5n78GDiEmVLjJFiK
# DATA 45HmZN+famKNo0VAHmcehkwNrogtPqMBjuAXjtYrUpA1OdqBwPPFO7Be8IoOWTtkfQ6yLoAmh6odqs6h6s3aSs8S81W+FwSmvgz5
# DATA 1Q+hv2fYjrCKnXEdMZ8MQuIlw98k0sXhJEpnTEHjfWTUVRi8M29OiMjcScjKrCVP79mAVwpnWMZP6BHYTxFR5xUcV8iuzH3k+t+O
# DATA FPXRKE6in8aG8kYx+AdeGgyhrxMmBIqYgsm0SjqLM4Z0pihi0ig1iwiDdMmedxRPQpDy8GyCcF9JdDKEigf3krcmxxoBQvBglVJt
# DATA YRVBsYFjq8KGKUMO2wxCnfd3QcyTHwCxdUKx9kAPMhsQDSZaTAMGNmRXFe/1aBrDhugZLbOrgcA0fDhnIMlLKqggNY7GKcJWaoRV
# DATA EEhMYMIvs4RC14GJtWX7K1sYYRwf6RJ+iBPN0m5iVrk5W4QFWbB/RBlZkdFdEAqv8VKx5fOInz4QS8v8ht4UKfSvKfO/DkHVzoXQ
# DATA jKQsespyYR6fBYPcNqp3nm4r1AdC5yW9Ilwqyix46tmEhzApo7CCCf1sL2sPDgBm4DSYG8KwzB9RXZDBUhllwqn4lKjKsMt1jP0l
# DATA bMo4QpPYBr1MERvn3DykBOYEDqMB1GAr3psxd0m4P8NMBhI4BRiHGPwSKzcrCkiMrM7lfTV56QWqsRcWg75ZTzGapOaKOImlXNAk
# DATA +2pyln+ef8xPvfTiVG5aVeUpkBrPsrGMFQvEcjNRe0Wz/0TvqxnliXGwVNLheaiS0kh4te/02YWyXM8gmsj4c7VvwDbFu+9r34Ey
# DATA zcJpPxpf7Vt4D/dbugfpJTR7BL3a9zVFwGIYmj1D1PEYS06pt+XfdXsxvjYN2hdvfuWUaN3UanfKYDeReuEnUheVnn22KITNnt7r
# DATA 0DAtVvaVK5iuYTo+X790nFNQEA5gDkPmeYW3yOs+WzzKzyOF6I5yC15uY7kG4RndqtSLmWxUVibH2bS35B2BoTmb02AW5gWYAGOr
# DATA lZmH9mkKbPPHCmsrJk3pvDArzaIJhUiCxt9CoJuzWkIvx+H5RNKwyUkw00IOO7XBmhb9IAk5op5jw07DNNVahS8RdMsUrnrBgzDJ
# DATA yVv98+mXUJ06+/z0T0qD6vcsc/XF2f/BclX/5p39HWSmTn+7Km71T1CrYkEq6Fh9fvYP3unvzn51+ufTL89+SYl+VfJO/5Vu+SN9
# DATA /zm+e6ffmNSgmrVZ8Orn0LWi/zpNq+dByZZsGM8j2EAGxhTYAcs9i4sgtBWxJxggNAG6cjU4YU4mIY0pBy14XBoqYZ6BXIoxxsn+
# DATA WtHIo5Ej5UjXVgmr17GBFv0kxGDhBKxsACqDwE2rVxVb5Pq0q0AJPSi8d61kFZuYufFNNrjrEasirzdTm35hpdgkHA+CJe8jJPt4
# DATA EDrBqvPa7cp1ql5HN+AWmIUJzooyYz2O4w1ZYFtOX3qE3cFlolZBrC14er0fZPlHSTiIQkSjoVFAY2qYINqVLaeocTGaEhxaSA17
# DATA k0Uq45nAsKWoevejWbiiYrWLpW7GM4Wu97TUq3YphNOtcijg0ihAy1Rdwvm/FJGnG3L8V+73d3L7u3r9m3L6Yoz50hsn/7Q6y3Wo
# DATA T+WL6I3C8QzohIAHJJhN5rICJ6PlfDTBiqwU/UBcLYjeccJlzh8gLY1qkdVRGjChZvQOAfzgmPxkqqsjEWoz3nqANdlkwVyKlP9J
# DATA ZHSBtmtPqd0RiDCFWKIO+UyXOGLO/QZnLiEOCxCwPBH7glQgRBn9f5CDF7wPUG+iUFJA/BImUIDUFP2DPRXAeXqNfDGPQQ/VZ6Uu
# DATA JzDlBKacwNT1CUyd50d2msvsDnVvELVfBrRfDWZ3SlJOScopSTklKack5ZSknJKUU5JySlJOScopSTklKack5ZSknJKUU5JySlJO
# DATA ScopSTklKack5ZSknJKUU5JySlJOScopSTklqWdGSapVb7T89iWVpIbDYXPQf46UpPIrzzvpSNmV4re8ervzWblRrnU6Xq3ZKPtV
# DATA n/7WvBr90+h69DVfQ/2w06s3V/Wgum3Ph+pT3atVO5Nyzad/GuprQQiKKrna760Tgqp1JWEqf0SOW0sf1S3ppXqzZTW90kESUaK8
# DATA cFXYCMJmuJLRRrvm+R0qdtOr1f1JvVOuNZrq20o+w15vuDaf9VX7qja9RrM5alVr79Uavtfo1EZNzRdnaWA1G364LslVi201KKf1
# DATA 2o+6jUnV85tl+qfWmfj0GmqWDj6X/Q59Wf2h8NJOp1X3+1teehGpI+khWupIOpslddSrtmv+IC91NOT/2VJH9DUYVnNSR8PaYNir
# DATA ZVJH7R5VVWCkjgZBv9ltZlJHnUazWmteu9QR7zApM/SwtYRUZvOzzxo8oSf/pW5uTwZsTSOZGWwT+WHPlb15B/WhXBCuZYJwsvS2
# DATA KlBkpb0akGcPK9vm6KHwwa7iRBpp+MUEvAv46y2PbXfeG0WIrBa0Y4GeQOjN5Sk0bhut2lZNm6+fzcVxSkJOScgpCTklIack5JSE
# DATA nJKQUxJySkJOScgpCTkloZdeSWiodIT46BUVuHRyZ/hduTRaDmT1EGI/BG5KqfkpDRhR8tWluboMaURWl7X60NtIlxWEhreoho5Y
# DATA H+hjyqFcPMkLEanf71Py/HO69ud3piBFAlig9/F9y7X3fRTPg7Gc7+O73gvmowrHDfaGt05upbeW6mZbZyg7yeKOSruj0vmj0ta5
# DATA Jndg2h2Y3kzl9wwcpMaZ1GFm5sHSC/B7jt58zswnYs9oAUMRDrsp4WfQ5o3H8cn2s76T6CEfP54lcTzU54/BM246KvlfbEVZJGH6
# DATA BNzm5BGTJYoypypB+fRxy3teuphhUA0HqkdHqVE+ImSjhI0ScniwTtDpjaM5FnFimjykzIQtQib9ZDHpHYIbJpryeezUHKoeIth7
# DATA zOd3P0YIN8dgkjCnuzBop/045if6ixlotuVc8zYG7TeAIZKl7KPz2EVlRRuCZB0sgEiSW3UahoNUD2dS3nSeCFymdhzF4wGfdUXO
# DATA qbA0B2Y6cLTKEL8dUZbHSyYKN9Vm2k6YdZgmHafSNSs6lwETuXE8R9HpUi8+GXvBOI35YPBWivC3yby568ixbXprmFiNx4TNPUab
# DATA XF365ijVp+hPYIsYnpncZ4zzvRjHKx4zqmcjeR8bUkLQo0djPpmLs/FpxXuD2ZrZdj0tUANzoMwjVZQ2GGAjEKdljiEqVv9gfh6p
# DATA O9cc5/mEHInhFcR2VJx/93CUBi+jrhNM+HXk6Lh1FCV8fzGXxsW2mpk6DSw88ea8N66MI6XCBbP4KWjqWRwnNYzmDyQ9ia9wigQN
# DATA x3aVROY8d5BMLsdr/roQUaPqqPNfmNgcnfCqmc0/ROWj8YYITsvodA2E5pm2pRAeoSkYiHoZH8E1cJobZkYGNVPV9zDMwuddA8X5
# DATA PR72DVZSbBI3xwT+4hzkzhJxMwo3o8jPKIom5aYVblqx8/Rh4/Tj+qYV91EVmRyOZEdPKZ55bsCbkCiVQBpd5siXt3d0niymfsAM
# DATA WOZCps5RvYwgaXWzrGcW2qNbvq+/eHvfPi+z9oMmw7mLmYpnZ12eG00ry91dFVQ53sgKJeP5DrlUt2cSr+p7DlKtZM2uzHpeIXVL
# DATA 1iToST/nopI7ZFI/aHJpLmS4ttI+L6P+toxuFEKV+Su8ldXTnl81VOlqUZonOzKcpW/T2EK9wzsyc/GS1+p82zN2600IUqdevaHu
# DATA OUF8mmb5NJEOjxIMlPyUlszC9Ft0s/hGHo74q+Jhk5mpETmNmK026puhDm8MH8qaiZ4yYBkMk3qkVaAyY3ouayzTBLapaJXJ07IK
# DATA gUl/Ni2R3KnTB6FmQdtB5fTFwd5Ofcdh7+3RfAe0X0igfVGVnadMhMo7gLMNsqsA1BahYdLBQEewDV+oFGGzCs1TpU99LmgF+b9X
# DATA rGlUIHq9akWjFarctXpGO5DXWvuoMwpbfAtBXBkHw5JR0GGUtUhHCmAV7BQ7xaVl1W7xV0f1u28nEdZtsEuRo4h0CRr10UNgGI7+
# DATA y3kuVjuM8nCHJpCYBYbrll0Uq6YQmQo/qTrIwFu4FOTJAxialloRVYNaTHbtfN/HmhVyTviukHOh3TWLKpQ7Xr8wfUI4RvWyjNIg
# DATA xXEybM+2VouYPpWXnnAWcUuG0e13zC0fa5vGrP7L+b2PlSC1QKenz2GeHDXIL+zxksnYrPpRHpX4JFYgsAi2OaP0snX1+tJwd1rK
# DATA QQTc+tDhsbSD/vH0y9M/nH5z9rPTryD6c/r7s1+xqA/Ug37GGj6f029QF/r1qnjQysOnfzr7FeSGfnb657PPT784/R39+EvWIPq6
# DATA 5NGnL0+/LtMTXyFpj+/5hu6hd4i00EYxIUodb/mC3kA3OkGhZx9R/xD8ZbxOzKOJUgtblmRBEJdkoFW7U5PwCPrLms5ZFv6VvRrn
# DATA njBpc05lmkbjrRpCb4wCYTWwKMOdjpCFrtWQcNNKQuva5frUhHhDwCiemRs/VhfWawoNo2yYfjuam0jwFasJiagx4wWJFVmKPi+7
# DATA jtAuLXblakL3PBFehxB4eb7ohablJYIfYQ/txJOd4BXvvZgsYGqEEKkRj8H3DkoPrBEwhwdgWaA2uwT4PJZNHwnChxPWY5RgHYMv
# DATA EWsESWxRPGi7SW4GMWv62dOSDtpeBCca5Dz9RTy91gm6pIN/OUJnN+Xcr8W37+TaL+bZr9+xi1mu1kC20fXmest1CAVlJQOJFiWQ
# DATA ruZ5jogbNmvqzX86vwtTdj7kxHIiugGhABPx76xvgiUwVltRW0L5LZNgSqVLTbmltCZ5kRmazGgIm853kg0CvprjID/qgVIaJjTa
# DATA ZU4/kuV+vbCFZJhMjkWMjAJQEkpVGUnkpQgqlyxPH0PmJx6KdDFeRIbo3Z+j2BFHPKKhR73qgaihnNBAgT2D6IO8wSBB3emAqFMP
# DATA cupBTj3oGtWDdvMpO4qan495bxi8Xwa7Pyl0d9pBTjvIaQc57SCnHeS0g5x2kNMOctpBTjvIaQc57SCnHeS0g5x2kNMOctpBTjvI
# DATA aQc57SCnHeS0g5x2kNMOctpBTjvIaQc57aBnRjsorA6rQ/+S2kG1Tr3frD5H2kGr68476QcdmSLzLsK81sygGQ6G1U1aM3df7UcJ
# DATA 8L8I+/hSECXs02aSBqY3qNWUwlDu9la1cc7tls4Ppe3RPR79Vq516W+V/u02v0/Xx7Vula61PL/WoGutcrtb9hv+qNF9z4dgUbsz
# DATA ajcmtXqz3GiOWuty0vA3ZVwJGN0+yhlQw68hM/SGSbnmVY9FomdLNYbDXre1XiKpumKelOemXx21GtX3UOpGt3ncqE4a1Ua5UaVP
# DATA RQmibtDutdYl7V9cDUhsXqsBSfex1ICoGP12Pa8GVGvXO42urQbkVxud5iCnBuR3mvVWkKkB9YaDxmBg1ICa9XavE2ZqQMNhf9jp
# DATA X7cakAIl6wMfuqwFrKU8ETaulbejEI9uhtvJ7i0K/5iJ0rpJkQ6jYa5balQarP/js/7P6npUK58pDW6sYVqwCxeEajxIykeYGkPP
# DATA ojoIj0rW2rv92fO7s4elb9WrzXarx2G//dLmlLoXTEpnOZ2F/YuqEmnMi+jhCqSyVuQ2L46rpXCJCZdT+mESHgyC5MFm7aGshkt2
# DATA 1jdjjgLsFRti7OSUhJySkFMSckpCTknIKQk5JSGnJOSUhJySkFMSckpCL62SkFL6+cg61pWd586f4yrK8IhukJzypjrS6kLYEYBu
# DATA BHWe/qTCYj5vxBMmQF855M3H27CUJGxVAQ6qxFN1fE0T0uYPikkflYmcPmnhzji7M865ozbuqLM76nzJo84byQev5wj02xFzXfBZ
# DATA Wg5BFk/P6qPQzxrdxk3wcSvnAtMhe1WU4SjlXn9yHkWzedYMWNkVQ9LcWcvN3bRJmmu1ap6mubmF6pqdHyhd1OjFF14VLGtYlOWe
# DATA jOBaP/RqzIOpTSHd4uWeD2nsU/JCbCev3o4VSeCaJ1pcXeRbvNvePAkfMFfkuY81+UU2DJgA0DB9cv7Z21KaHYiq39L2CZP1YLLP
# DATA L0v1e2GQLkAajYO1/SDJCKrvz4WSj0aSOJ7LDXKsGbQ+wRHInhGPOiGfVfF+yM5tHB6T0WAAxKA6UWlzN1biNHFiiIeSmOBkxfuQ
# DATA FwAEGskDzLeoiP3InSzR0NQQ0TxHXw0xrdyxfTlH6iULnPHGkesAB+zB4Wj8OfgDCbGRzXLjpzQ7W6SzUPgPmTE7mC6GcMQJ5lKS
# DATA IHSRBtFwiCuLHvOpR/DTlBjL7qzDeoqEgIow35ng+kU55+vorR18teCrw6svBV69KLf1U6bs4XXtbAF2O7f1PfJGDBoZQDKOTTMq
# DATA CtZRSLdwXN802c9zwXdxHbTWq3Z95dTWazmdLktvnS36azgmiEJhnxDKomxzGak1w58lQRoR1OSlIHpdxXtdeINoliRkNWEwBUT5
# DATA GCRCQveSwrmxzKgoOLK5AUYR6oo08TNhuJgwD4G6B/QGrRhyMcP5gSZiMaxOJhz+cjGe5GrGgSEHhgpjqovmuWhefuzciKKeMqEh
# DATA 6wFDuDgej4VnvyjYrfpJkGYUfhXvbdHpZpS0jp4vx+U3S+J+OIAat1DRxclni1BiOU+iz30vMqLORo13Th5UawJOorlITYsn9ZjL
# DATA hXOw4E5+FCyOyGt+SG5YqwWWOAGBJbLco+QdMGAEwyGCYhwqyUKexk+/M4W/n4t+7UKpRYSTXjgACdog7CXkkUUVmV0okwBih9JW
# DATA KWvx/hk9o8gBB2QKiIMyp6CCBqlGF2COQ7wmkWCpIp8mDDAYh70gqXjvAj8hm2SkVLmBEgIbBBhgIInQGwvx2oiJ8dYRGfLH1GIt
# DATA lJBsCtXrz6jhoyF43iYh1v6i/lYx8hGzWrPxTOeI4HAU2RT5Y4hyxMOhd0QuSxdR9kl64wVVaj8AYyPbMeTVg5NgKYEpnU/VhqkO
# DATA 63D1sR+gZFTOqV5SYeBGfIlZuA8VrSGoMBM+WaAM15hzTlhjDvthvRGvRxkIN0adVanZ04hvAU0464NnRNUgnDI9i2BMTIWPoEzC
# DATA 9E/RmH4u6TgUFyAT2+kHSbJk5sZ7VGcBx+1UQqIwL+JxWsfnOGBKvqyS3g8jLpXEiRX7JUJyR3E8sMLt8taYOhp5w6H0tXwTXk7s
# DATA G315yayPNMa8dmGxb+TtqsW+BZdH0sEVf2E0hXB8OLgG0e/XoXmv6ELV1pFr0Pj+uMBCei1vYnHvd9E1ZIwhvybbclJRzLnat/Ep
# DATA oI+NSiJWiGZBlHgPEC0OVkt3nYriL8ZUxxKXiYNkcITYui0v8/8qGZlvWNQF6jBfeqdfnf7L2ednv1rVk/lnuu/3p78VyRe+i5Vf
# DATA oArzzekf6eMXrCXzVckz+jJfnf7h9AvI1XyFn8r6qa88+vqFTopuoxf+/OwXSlyG8nH2dx5rzPwW2jRQoXGiMs+BTONUa3atxOJm
# DATA YQwJaOW550Iw/Yaer0nc44i3bcPJKdEw5u5leuFMucs4PsqedoWL6WCrysw9viV7s9OYyc3mzMhw0yozq+1yfRozXEBz1/dAJE51
# DATA PR4W7xuA+9kIemG/7zwJllcpLUN9ICWMnQiBOc00gMZ4JoaGcOIy25vqylVlzCA0iAjG84k9gToEX/EUSO6jhx7bhfchbw+QsO0R
# DATA 9keu21Qu2ofgaNdM32izaThnTnPs/SAfnq5oyGyzvM04ZaUPPS39mG3Zd+oxzqU/kUvXcjKX8uQvR0z25rz4NTjxnXz4ji78uj24
# DATA 2GKx2Nm2yafYY65DUqZY0ExZxnBOZDmn2gwDJTGD8BvTDSDSNaUmTWW1FsUw+hniViE9cRwlLBeDxtKyMlTyIMVFHBk3isJYDRXH
# DATA egERmSXQFsd2JcUj2WaGaQJ97I0l4naUhHweQKpdb3VTsXXy/qBC4O/n6pEcwv9zlSQWZsjLjISJE4txYjFOLOYaxWLO8Rm7ScKf
# DATA i2xvFJ5fSqf6icC504dx+jBOH8bpwzh9GKcP4/RhnD6M04dx+jBOH8bpwzh9GKcP4/RhnD6M04dx+jBOH8bpwzh9GKcP4/RhnD6M
# DATA 04dx+jBOH8bpwzwz+jCtdqPXqF5SH2Y4HPqD4XOkD1Ncc95JHcaulnrVqzXbo3q7fux3G9+n7/ka6bXb7cZgtTqbvlfrVKlC28d+
# DATA o/V9+p5/jmyz01O6LNyW0lbScEvRYfFzvBKNbr6NG41CRnpht11M0Pfrl01wUO367dZKgh3/anNYb9SuNocNMZ2ry6HdKNSWV1CH
# DATA VqNcMMENrWw1ypXk0G6UK8mh3ShXkkO7UeqS+NX1lAsmeH5PuZIc2o1yJTm0G+VKcphrlGbjanvKBRM8v6dcSQ5zjXIVOcw1ylXk
# DATA sOlbfbmbb+VavZCiupCo2i86/1ZYL0hxtbqNoLFWLG2d6FizWbdExyT9xEiCWSBFp7qin+Y3nyyBZqdrJdDsXjyBXBG6rScswm4J
# DATA XETPTDCa1jMTuGfpmQWNVqMe5vXMhvw/W8+MvnbDYU7PLOwMgt4g0zNr91qtZsvomQ1a/VrQyfTMOv1G4F+7npmKeqgNDWYmJMF4
# DATA wpIcoLCiF3qR2szPOrxSuWbRP59yUcfseyGB2CgoSU4Ke1HWJGcHInmRJ5+6Wvc9Pxtm+rJ+l5y+nSbHR+FuS0XNXRanrVSLq852
# DATA zETbSD7s7MtEfmX1sFa3FonVvTU/H4XR5sp7LEfBID7hhRisuFU9bXNW3XY5YMGzYjOb27CfTk9iVW1XN2ug2XV6TkTDqq2CTfJk
# DATA 2XdCaE4IzQmhOSE0J4TmhNCcEJoTQnNCaE4IzQmhOSG0l1sI7ZGy7oga7o6SMsNnKnSJi6Qu4ugeKkJuF9bNOzSwkc3swbSiO9XD
# DATA 6FV+4jC6dWv/ES7ybYfRcO8kmhK6Ihy2nM3j1wDiP4QoxuRHnM7+I92DZndYaI2FQPYafrfRbbX9bus2Z2n/u/xHZaF3BxjwhzR7
# DATA r/sy8Nb2DwfxI3lH8RV7vf3Dx0ybudf7cfXTu3foXfuHQvmGC9/mpG/VDh+HBNYVF5yVF9F/4wT3VD726W7FPjpbkNdTw95jyR6M
# DATA 4476+SdxNN3j0YpqEPpw6Ay31I+yQLu3F5R61BzBrV6J0GOG5FVpx9GdjWh2HKFhxpFtkHeke1C70ZukbDRzxGsZ48uMAAfI0e9n
# DATA 2EowHeyNo/1DqaP877wqTRN3NRTfrVX38zfABav8vIF7K3J6moztsZasM0c/HbOKY1ZZZVYxh4Edu4pjV7kgu8pGUuxrYF35EHRc
# DATA mgFkHDPfB3N2GeKVp0vkdRPqdAwF6KpEgrx4yIU5R5ZOPZSNSOp7jk12RZGuZgnStWw5utoWMTqGLzB9fMD8A01REKNT92RidPqh
# DATA FY24liT1UCDSZi059klvIbp+3p01YQMmBHrejcyw+9FJOKZB9Jx7/aq6d0oQuHDv7tJ1bN7o5dyiz61q3V9pjQbxRymhh3BgqPYM
# DATA vQ6BLEOLI/C9SLXDSnK70fYwiY2XxosEWr5DkVMB/7agRnA4ZPp0ErUgkDhVND5UxKWnDt0bshh65wpbzKh+1+b/oTLVqWHGulEY
# DATA kdm1aW3UVS0w3klt7kVgDMl8iQOdDnSugs4MXTjU6VBnei6efGpcf/dZaogzySFuSI7C/A3oNIJkk6ifxBYF3oIRquK/C6h3TftQ
# DATA t1jlvjNOMetRyhlqkRKmkuvHk0mY9CPtAxm5JiFWWrBxYWfuPy7Z7O59iVb1loiZhdhlAjdqBJRE+5ecKfZSrOHfUufdViGqCs/C
# DATA EvmTAqcKc+gfMwBkrvDBZ0inhZyOyp8sNwjhoM78WuxpYr7QCVKf88jTusMMlPZTK8AOQVP0BWhNyX3RNhyowfmbDOA23dWPobhB
# DATA 3eWYb34j+7r5GTYi3P0BPmxBl+KYNcKTEKoNSeAktsC7XAtjz4d0aHW0M5N0oEHJaHdwxFpWd1Rd2nVRkAPi3TCmn0swmK0pWfDt
# DATA /n9+/n+1TCmK2VY1q6CYoqokA0nmSwFjhO/YM0GTRyNJdkI07SsDdw14vujdGwxAjUdPixZQH52NrJ8niqyfDO0VPMjwT7wjK6Jo
# DATA xWRgU3pLxXs9mGaqgNOBTErlp7ehCIOX1KvkZI1KkD52cql6LVjPJaq3sbl6c7YotQy8LBieCjIPxrqe77GeDDmJWUlqTU+sudYC
# DATA bAKYR5PQFmWbjRc8e6b55UIQPSsgqYi+dy+aoK6GhNbSEcSqGHrjUs3H11mcMkSveG9BfBGvGURpf5GigTglWZS8ilo2/e2i9bu5
# DATA blXP1bWKEZ+G3jk+6Dp9E3t7Aq/+H7+pQytpQHWCxYMp9MxPIB9EtrWguqO2kCl+6tWoQbsIWsj6Sz+kOUjF+4CGbJp63xPDFvOF
# DATA AhTrJPF5RQ/hjUPvdfsOnCGUcAnPpNUmr4r3ffoasiFT+1+ZIV+6irePELlq/pgcLU0yKIlE17GBs0Pq+GXhc8q0wMAdSPYFY5pJ
# DATA HcqKTypjgdwNI0WcJlDS45gQyoPvg7sUJwNT5i0NTCLBVItSleRl9BuWUCRvXOlHkVCeQo/sOIqph6iHAxl5no3Bo3WhweO/LSJe
# DATA +dTOWzeCVDDZL/k4GDYbIGMgDYxkOoRq99JxNKP65M7BYwuEznh602N+Ux0RBIMqvLowsfLQ5B2Fc2k6rkIsJKbxJMSFo0XIAwee
# DATA jqYyUaFxaX4lw8f1O7832C9BEykypm2GRQlrzE9iGZClajEapyKhKUTJYZSQdztBKtqOmcY2Mgy/NF1H109UzycsyKzOeCcNTTit
# DATA SKP1sZrcUdp4YhJjIZfnDhgpWHZChhdg1mLl5uGKLBvbcMVckcq6Sx1MLfBqImHx3wIVLfhK3W3EHU8apXKe1tOLEHLJZlsu5OJC
# DATA LmsUFFyU5cWPsmwMoDxTigq5owKrnnJsay1442iOI87MhMKSmFCxVN6EQzDZg3yehCv2aUswPMtc5efpJ1kHP2RVko++3H2VBtJi
# DATA f9NH33PH6zpyls86ly8XgrEMh0U5iZUj6dJ/+zGsQ962nPZ1VhTLYxZ3s8nsuT3WCHNYz/EXLo9aiRn5d+8zJjcmAhHkYLo0q1bf
# DATA j08gh7xUtvOaxxcWiE4RqnrNe4PuD2kwBRgCCMmQ8GuYhEUTNrhpeiKzhzk22nm8dMz8+5FSdNXaVBCjDQibQR8X3GUEvHrxw3BF
# DATA LypvLW9HLJjJAUiqjkV/ToWUZn8ZlpxsncuY9bhtlct/YlnK/w3JybNfe1CkPP3d6denX6wqXBbu/HMmeIn7S97Zz+jaV/Tfb06/
# DATA 9s5+efbz0y/xBO79Crf/QSQw6fZvTn939t8hXunRh8/ptj/KrU7H8jmAbF7Kcf9EHUA0Yz0KzZNzHgkqnuyW99KFTFhlQz7r1sqD
# DATA 3IHhM9iZcERgKtOoISas3OEQJ8PSwog3z29RsXxdaMBEKsNJWOYhnHT6mxawLDTJ9alXAgccW8O9MjxWQZefik8oEzRPfKhMEiY4
# DATA RUTsSgUtebfEKEg5XgPpHxUoVwjGiVru2oJXLm95D7j0SLCK0Y4u8bA5QIBNCwSZMUuA9pvRcBj1sSEf25Zlx02oNcD1rdOQ0qCf
# DATA Ewn3ryha7mSDm2FJvnc9LV3LnQrhBC6dr38CX6/lLS/u4l+SCM0Nufer9u47OfcL+/Ybc+1ilrlqyGQun1q/uQ6Ry1wZMSUP8gXD
# DATA tlIpAJKdzObiCmcJhh7o1I2CXsQLf/NUtxo9cXSEBZYHZAapzOPJjtUyN6bb4pmNBx5HZJBY/hKFvxSMf8muEpeoRqMJiGkD5X9M
# DATA Qz3OsGENREk76tzzttcVWUllSeUcWJAFIc4lU6QgFdQhKgArn2l5FiZlRnXUAosJj7KHFkzAjchymQDbRtjgNDCdBqbTwLwWDcyd
# DATA HcxOM5kL4OGbg/aXQfZXBOydOKYTx3TimE4c04ljOnFMJ47pxDGdOKYTx3TimE4c04ljOnFMJ47pxDGdOKYTx3TimE4c04ljOnFM
# DATA J47pxDGdOKYTx3TimE4c85kRx/Rb9ZA1ty4pjtkNu8+ROGZu5XknZUxL6q3WzFQW63lVsXahwuvyu9R4XrKs0WlV22sqHLKbLX/U
# DATA aEzKjYZX64xE6swSHiuqkWXCY/UV0beqldeCpNpKXqutTXnt9VqdZrCSV9+nvHZaV5XXrpXXdmdrXpWY3dq8Nnod/jWf13qt6vlk
# DATA v1eT13rnSmyg3e+0gtpKXhvVq7SBRvtKbGDQDgatVXttdK/SBpqtK7GBdqvTa/dW8trsPLkNWMlRao1We9SqV49rre93CvK4NKD2
# DATA m5cTsaOxVIvYybBsidg1WjRsdHYQsRsMm3kRu0bYGFQzEbtmu9VsN42IXb/TD3v9TMSu3m122v61i9hhD1VZVje0d21Y+nWWWl2H
# DATA MWd2/8V06YpB13q21NqSoCunzOdUdoultrbFUvWcMEt0dVVGxZr1NAMTBTXl6jZX1OEQU8OCk/ynzr8bXbhoSjbldUQZToyhkVen
# DATA U1azTmXvcopxsmKgFnHXNoEJ7RXjBRvF5qwW2IJNVy3G6cs5fTmnL+f05Zy+nNOXc/pyTl/O6cs5fTmnL+f05Zy+nNGXY/ZGJSXH
# DATA MU8q9HflKx/eo6+39a8iNMdg85NX3lLH/wbmJCQO67GSGWuy9cNovMeps7Ka8GemlU/of9N7c9wmyaoflACb+sbiMDrdAU24PT7B
# DATA sybx28VUOBnr0ZQ9gpE7czyI7qD95oP27oD9C3zA/qLsh8/MwfsssLWdDZFJ3vg065Q8FCELECyP6Ps2LsSne07/OTuxeh77Thao
# DATA vA5uxAILwRUTIxZ5HM5hRbynBHqYDIFqlfpQyokZaqEPFojG8A4G72gBUbBeyNpggcX6Dd4DmqzDT3tv09UYJPea/VBooliiQbEr
# DATA kN3GmsBZTpSzqSvyBlQ/nynHOfSeGASehs2FD2cyrVAs00XWw61MSoUuh+i1LX7BrNv3Y/J0I3VaXTa/avLt9wPQLRqa/iQ8CRIc
# DATA qFeEoifBWI7mB8pAvTEKwjoJHECPgkSIKSTz+fPQ84BJUn+wmKNI5hB0kaN8NY+6lo1qw1RaglVseIDAJgwPXwZhYKjUg5RZGhSx
# DATA VsDyNHxaPZpvyd47UL25QOYwipiMWUQa2pBAgJlS4weJEjCIx6nSYzRqOpxM8sA7wSjE+cVp+y2Z/EBes6YSX6IT63YqDiM7jFzE
# DATA yAWrcrRUjpbqMuh4Ixq/Nrqq70XcBxgkBIroSTPYUI09sLirbpgT8SbEgSW4wyI4QI9JiJoDS+V2eWD9mBmdzIVM4bZRPU8iuF4V
# DATA ILuDSrBEnSDZawJMfIlDQnj5ORnWz5sMmwtZhpvrMyx5VFmuFbNc3ZxnDo3ZpgvT2uMX35bI1P651ZxXYdbfszz7a/PcvGyWdcCM
# DATA bnhvfcztnBxnCZhMW5esul6bbSvXynx0ppu5PG8URH59EY0HlkfDaPH86iK/J25YvHsw46M3vICt51JGOJlHLz4lotihpPgjeiiE
# DATA Htc9bxiecEibA8dzE1EFD9YaIvmjhInqjP+fhsda88pQgP1Qjet6KITgWgBZdOyfZUBe8f6akMKA5z00MlrDLMH+AXYGCeua1siU
# DATA ULYMpNxZqETyZoYemNLRNEN04KL5pinbCwzCbe/qQLgD4SuB6hW05XC4w+HbYPWzQxurnJ3uBhwDQ1+wWeAht0O+yvTC48zVKYrS
# DATA UsZiyq7GEJyCrxN7q+B1kPhMKDvhXlUQEX1uKIIo6SISmRk5DLKJc/XS6snZS7ljgwK/B6PQswjyzgOnn7yLfvKUY6h4QqKpm++U
# DATA cLJMIfBpi3KyDitawT+o2D77CspZbVxQRvKjzRKSul5FRPJeLnKPkDaZDERpkxDNVBBMTcIjqjETn+U4rEhi0X+GmDsr9lmyyJRv
# DATA pNum84gmzLICwXPlivdGkCRLkLLG03x4PAlYs5FR6zxZqigxk7JiD2QiGUPMPJ7qOLmaPNidNFv90V0kW10yeyDFy28pvqlfzaJI
# DATA F3izL3fMABqnZibyRFqhmSlfsJnf2tzMulOoZjZB/2xJRvZa8IihG/pdDLEAOYFosiaE2PUqR2pJ1gsXgDBF89KLJJ6O45PxUiih
# DATA E2Y2xuAKX2SWeqjNeQMfBsiRGRWfqAm3F+3GGjE3ylywHT/cImacjVe6x4r0iKJITkJosZLLmQ4UGTi3pFYCy/rpIApoFjhhgDoM
# DATA 50vypwvUcaSCV4HuyUpuzEzmedGFvGumj5aaJRxyvg8xI+WYG0fAsEAYieDaE/fNbQW9sXa99Bh8f+cxmAx2TreIum7oTVl7O32w
# DATA XBl/tbaNNCtQjRBNM8gYhZMonTH3tfcuj5gBRwnGQXIEWmkwM05TrVN/EicyvkpfkcF1GEAiGWGBK+mX60v17A+r3995WFW+i/AV
# DATA 6PVR1EA5qkGgFaxNl5R1bwyXsQaLgkMRbeHTcSDHQVMqfevoaIpQj0xENcJEYIWpwQE6k1nCfPU06kozcz6uou/tULDnYmh980JD
# DATA q6Z1BzAZJMEJOgjvThhHQ2uhWgXX9B0KPYQBtoVS5YD2XvCOjWcwo+HG0pCnv5hXPA75mbVstT2gnwQz1DkfCdX7KXSE7MnadWsJ
# DATA L9WiNyvg/UQR2hc/pphJYPZD8vZRP81LYH559vnpF6d/PP3q7Jf0+WfQs4Rs5R/pz8+gY3n2ub64Thbzm9M/0P+/PP367O9Z7vLs
# DATA b1kU848iiclJ/46u/JL1M79m5Uzv7BdnfwcBzbNfsDompX36h7N/oCR+QX9/Te+kFHDTz+iH39PPdM+/0Eu+Ov3T2a+cTOZzESjF
# DATA tjQMV2pYVJbHSacHEotiF9aj6UGJvx9hszuiqH1I1imhluOAI1eBmSKYmGvgIQrXH1W8tx7OxoAvNJiisZBrBWgyduCt+plvjMl/
# DATA SU9E/pyCph1D1WPGTStorjTK9WloslGau7C1kNfUVQRwRXGTTDuKze33+asH0q7FGCRhVymgGaWSFUQPZWdjiDO/AfSDluHcqWfu
# DATA 0nbXoJzJq6S8Wh5NMNVFasYA1PA0D/mIWh92zMf6vffCIF2o5VuqsQVEoVhdAS1HY6WJPaesM+TNo3GoQtYJx8sJIA0W41U5zd1M
# DATA cjPSKfa1p6WouVs5nKSmwwXXgQu01uZl4MBLsZx6Y1Dg6pHATkDgQjjg5mCA2GWhFmy5zWetT12HDmeh+FxohKlZu9Bkpii+qRmK
# DATA s8o5RhBjrPQ47YM0XFu89GyY/zIBPv02VIbEcrR8ZfognPcR995VjjPz+BZioMylmfufCE4YYF8eWKPAUEP59SRFPlmTwwO88E15
# DATA iwdlFcdHP09T3kfm8R4uwSI6qEheCcWVeJRS6+SNEhy2CswympPedNKbTnrzWqQ3d/I1O02BLgKab3IKcJkZwFVNAJz0ppPedNKb
# DATA TnrTSW866U0nvemkN530ppPedNKbTnrTSW866U0nvemkN530ppPedNKbTnrTSW866U0nvemkN530ppPedNKbTnrzmZHerDcbg5Z/
# DATA WenN1rA97DxH0puFxeedxDcp9YjcotcXmrEu12V/KeqG3axi/YbwUPEvfiuvX9gdDMPOai1DE9Cvj2p+87Nyx2vWPL/m1apd/lNv
# DATA ljsNj/BxuVsvN8vtbrnmtzy/W277Xq1NX+r5xmh1Os1uKO/I59lv+Fme6X1Znlt+lmVRFrUMo1lvhatSlu2uV2u2R53OuFyrUvba
# DATA n3Ups6162acfWp1yrdYpt8vNZrnW6BaspRb2w1pB87DXCoaBv07zsLGuKA3JfV/luG2JMDasouRtfNDp93trFBlrHa/udz7rtMoN
# DATA Kkm961WpTB2v5lc/K1Nb1BtUwppXkFYMwnajtTZvzU47yxslbFVz17KMal4tstboN1qXUGrkrqeVGqUXW0qNlJd+dxelxtwVKDX6
# DATA YSccWEqNQWvQHmRKje2BPwgspcZas9+pX7tSI/a2l7dBGnK4VoxLsLF5SCMZW5QQpRzWCjPiRufbHv4lqOEx3MiS0P7WWmKUXxlO
# DATA 7hj19638rZ1LcIogFLZj/lXczXMQDU0PLQCeC4Wqdr+YsKKEvzJRyEKdNKlO6N+6/JtbrWo0jWxku/nttQqPAhapzDLny5ZLrQWs
# DATA 9RKOG6UazzUGjSfXW4FUim83387pFJqGZ7GFyZDTgXQ6kE4H0ulAOh1IpwPpdCCdDqTTgXQ6kE4H0ulAOh3IYYDOfadWFj1F2XQM
# DATA 8UdCM1ry8b4+734Sqngmyz3uKblIXMATkhRM9W1s9NursSRjfyLaj7lE1FzVSkWunJ+MkMiCPFkdp5ej9t4sCvuhPo2IM3KIH/bQ
# DATA HnkdyOzkjTsd7k6H73w6vHhEyx0UdwfFt/NuPzMHyO9HD6ULlcg/TZdY8o/kkKUtfGOOPFqkqegyYznUiWcfrJ56xlFQHnnV2ekh
# DATA UpGTmWkwDi9In21YLSX0yF2cbo4nCI3a57wdc/YuzNm8o4RNER8234fxErf9iP5u4cwmpzgX+cMP5OPzwJdt6uCCJJGvbyaJVLUp
# DATA BJGv4xTnEMe64ZQyPkhslvEIuZOp4Dw4TudDl5WmPEsQeI6joZxgjuesApGya0IICsl4w5DsaAxARBOWWA4ec0m0IsqTcGdetkre
# DATA 2LFK3tKcoOSTdYW8HozBK8BcvZxd6kx8wZy5liUcphX1hogu09OoKV4g4XkdNOfINeMPdUFCf5GczEdi06uoGN0PLlgvP9pcL9Kj
# DATA lKUsBoxMMhuZBgnNSb0pzWk9jDMsDArqVixIgGYgE/8BomGTCqeiUAZCgpR1ROjzDOP98VKDm6doI/91Rxv5IF4wh8VPFkdZfWi2
# DATA 6Zlmn44nQ2wagUwDDQIzTK/QIVjNSMkYDQhqkDPrU8WNR/ECJ94q3keYEDC3AjMlCK47Ggc/NUQdT8g+mw2FF6yfD7Zwz+pBVWqI
# DATA 5tfeTF+SGvogiY9hA1Rmmt0chUY6ljfJkdEEiz5YOO5NvcUUxdUjDAiCWRAVskxjMO+DKpoXl59iv/lwx37DRq2YWyzJWmZkmMQL
# DATA sI8vwFQxFvCQ8BlZxPuhijUY6JEFTMuRDKUMy2wi3kDMhcbrYn3cLJXty8LQkMFsNwl3k/CdJ+Fuxv2Cz7g3Tqafaco23sdidrSI
# DATA Kivvarn7KnXoYgvr/ZcortlW15GtlNbmULkQjPlbkf5sZV+kGEw/xs4hedly2tc5USeN7/5gZVulnuSvsstZj/EXLk3Ov49zyl4Q
# DATA n2CtF2YcG5B50gRexxeyh/joNLubZ5S37nmic9qR2NYzW6rEfHPAwWyg2gLU/vM3/6hhBL9y5AuVnSBIbx6Oxzx1UUITwuj1PeDP
# DATA 1DsSlBXMWS1iABY2mrGMFpOebq7AS0bL+Wii0CwDVp4bHEXysyA/JiPDtBmkZhbnl8d7HkHSpaiRS1RbSZgRzhk2QL0CLTJDmXTF
# DATA SZCscOrmG5RFjQxwZMWql5BWy0rGoTaH2nZGbSv25tZO3NrJJRDbRnB4neS7LNA0VDz6TOaOuuaF+BwH79MnhN8GBHDOz7PXWlaW
# DATA TgQrMrYc5K7l1jRkqZ8uv03jL5/95iveXn9yntC9ftQMZ+aCWWGQAyJFyfhaXujeloyvVmqb11/UhgI7s3Jpl9yah012sysmv92r
# DATA zK7aeEG/v6f5f+fxPGcSe98+L9smEZPt7Mo51Vy18l3fmm0FX82CmexK5VUuMfmQt3iYrpBaElGwsLuvyplglWe1PdkOqmWXZPyJ
# DATA RKpqRr5bgdjbksQTij8JtmIprWwIsFmpf5ia/SXofAbcvifBVMPUzJLDJ6NoHGbjRAS22jn26iRMeWtWOqg3hxl5M9MDqxVOQFzZ
# DATA uCJb3wjqFkxA77TyBkqqz4wGmjsYQ6o19lCpFhO6H9uDs3SYT7ofTMEdPKMCRDinGCQzXujlyDGkyBGuPBmFAuCzgQslA9E0j2u8
# DATA sEWgo+IpMTuU0BBNp4sZDT2KPzhPLn2b6/1lQc+WCBfP0XkOYetw/YY1uL48+7noXUE565vTf1HSXBDnghbXF6sKXP9Mt30FgS6R
# DATA 1jr9Vysd+sQCW3+ge7TI1p/OfnX6b0al6/QLuvErftfvzv47K3ThpIN3+tvTL0//lYwmGDvBrecC/zO4t7ZuQCowiSHvOsE4wfZm
# DATA cAwrtaagJ6chidn7aGScCuv3CfOGy9KFpt0uKd3QI3T2UdDDOCWzdWHDZpsB2XkvxAxhm9jWx3SXyZCT2spB/2xkuGm1rUKrXJ/W
# DATA lqh9G/0n3pJtvdW68ycpNbe+MW9gVymxFYiwlRZXUAuEUhgnr3VOc125tNYHAYFO/Ey5blZL1WqVvQZVAA1RFe8DciAG9bCCBU+6
# DATA RsEMa8F65/886B0ikyJHnRoRCjRX+JAcAc4WFDW0zjW3zTAl33melnjWuQVwulnOvV+1e9eaWRf36i9HMO8GPfpVO/Sd/PnO7vxG
# DATA vLlYY67odozuWepD16GRlSs4S/ykSrPdLiZNuoNULZoNsGjWAzIPsJO4RAWNIOlDnSaiIowjaElNB/q1wyAaI17ZD6BVxNpC+WLB
# DATA 2wamoifk4PQCczRNZygSQqTUQ3ZVy8pSZs6AVN5H+WeVJt6KPiKbQ3iFLvKZcj5tzvGNKVb4eA67YIWoWSAB2HjAklkCC1JzVpxK
# DATA dH9J4O0hImXRIFAn2UMBhmGKfYhROsI6ZoCoRl90V1CuaIgNiP1ROAk83vnOKlwz9kVOSstJaTkprWuU0jrXB+001dkRPt/cLOAy
# DATA k4ArmAM46SwnneWks5x0lpPOctJZTjrLSWc56SwnneWks5x0lpPOctJZTjrLSWc56SwnneWks5x0lpPOctJZTjrLSWc56SwnneWk
# DATA s5x01jMjneU3GtXmpaWzGsP2sP0cSWflVp13Es7iiuW8dLniRJqpWsvRUbRqnXyF17vdzTVerXcbq0JOXZ8lqVRSlrhUu9rpdnvr
# DATA xKXqkkg/SpiCSr2sZWlL1TmffGCuk1eTGnTr7da655vNnZ7v9rqt3rrnO41dnu+EvXZQK1bCxG/UPd9vlcmwm102b39SrzXLNb/m
# DATA 8bWyXCvXavVyrdEut9terVOzk+YNowV5rs6gM+iuq0GWCytYfrvrNeo1Mni82quOutVCcqbuVpLrXkICi7uQlsCS3mhJYNVbrV7b
# DATA v4wEVjXshoElgeVTQu1MAssfVAeNTALL77Rqre71S2DRTKhMv+80afd98pX5uFXO04jH0yl6fEDO6D5pDKfApy6wTiDRoZV1iXiL
# DATA 8aNCyMTyASt3BwXYb6B4R0Hx7AHttYvzwHVzPh0l7HCUUFYHESdcs9jWyhcivxAgc0TPnvgoIJc9YdzgmhW7ogzX2oiPNtR8hGGT
# DATA aJcJHqvsIG5sTb/4+zn1lH9RC8XhuGJu68nm542fPuc1G6Zwm2W9jIHvJMe1zXg3T+sLxrzOJhfjcyeXnAWn8+V0vpzOl9P5cjpf
# DATA TufL6Xw5nS+n8+V0vpzOl9P5esl0vmAL6oR8ODi0Vb/mWDLlikDp7oitx4ukH8JA2KoOoyGDTNUx7zarADzzEcQK3kqSGHl8UyEv
# DATA dC+CPDRGJ0cyJpvX3imAaWtOwBC2hMlFSdS/sK2R22FfNMdMIvSdhopPXmFcI/Dcezs7+k84epmuGQv2Dx8zRn+U5QZbLYfRlKpD
# DATA qZoxjajifTi2kn8Dgw91V4RUSzjHOAnkDBW3Ot7awx5lml/yi6z8KUJdGmpwEur92OBT7wRnFhX6pN84g2TWXPs4tVPWP9Ivr23D
# DATA HdyG1D5Zue5kJdt/lMuMkFGZPGiSRvUmnAZEPgT1Hz42YP6TV0ziFeSN3mou3KKxCipsdI16e3YM8rbcqGuDzx4Vy6uKa4xta3/h
# DATA cq5rvN2SockcXk8JMV6WOtsTDN2fJ2Oa8v3N38hXbAakr/vf+Y58p0epTj955S2WeHhl/9EG5K1ANw2F6fw+I/Y9aVRHce/YFC7F
# DATA puBYFF5sFoWLsts/VXYFE4CVEglZn8XkPg9gbnff1zTcXFI+yLoAtWW0uSBv6rP7GfOA5BIPbXvwPvdb3uaFRaGNT+WqQ8CC1fey
# DATA p24jp5qHkI/GbiS4N0pMigqBevV2cvtnjmziOThczf+9YuWEPCnGVesmFLlG1qomXJQl6+MkUtAtmrJWI2E3gBnDkmV4QJi5LAUC
# DATA PgGR2WQhHA5LjlOXDIG+GKMyHjYUeMlUGO0tTg9wHASM6OPhnMWVkpDD6KzApQS3GOh7vDDIfOPT8CHHeBWzxrk6Ri/GOXmTggN3
# DATA DtztBO4KTDmOM8txZl0A1W2EjtfFpfWOEDaRYau5vAoisJlnyj43zdh4EyT3KrKgK1cX/VW9E0MzjuvbwJoukTJc5mBZjmCdKnI8
# DATA 5og2CyBgrZi923cQYjrEmCafDtQFhajlW0n+cFhc3fbjWskv1T8lp6hztIFSXgXV6F3v8Cc22bwEsbnFjK3ZQysKwD5LNpzEHm8l
# DATA 2SI83BDgDd3Dwp0rQsEbyeRNDCszneeXRx5THqGXUhhpHcXZwhCczaTXlBSF2X8NjoP7MsQqNjMorOgwKLqJqgfmezuZ5rnQhDUr
# DATA gEiLHZJT/FjkMEF6JhJJ46UKhJruDoYrIeCip09wuotdJ3NOWeG/imeaCx6RMPKiP18oFaZxNMFF3mgEwiqQxLHaBbi7Up2VgiFk
# DATA UxEbJmdTC2mtfOgUc0u9wm9Ch2rOZyznfNr5FwOhZm7GQVQHUXeCqDYWcQDVAdStwPNpk72+n+skUzi6eTTJRJnuyzIpE6CWLBVA
# DATA KZ33lqZBBMEiju9wddHv6CqDmH01eDmZLTQ4onxhy9l0afggd2Rw5eya3IgSFFkBCB0FEFBnpX4fMr8lBo810Tp14ngNUpU9CjAw
# DATA /qTUgRSS0T9m4MpcYeoJSM6HnI7Kney5McPSZq0is/GBRX/kcx5XWneYIdF+agUyYucAvCMGRrkv2oYw0SN1LHnzXRaPrcg4mq9b
# DATA Ug7T6IjL/iZ/2oJd89rgspPABixKzXwTbMy1MXZXS2e9hAC7ro0LCrA/erxZgV0qVhTYMYkLtUa6CtovtRL7R9gySiVPFqls92IL
# DATA nDJ3qiLSxRwIypx6BTrCJowAGyi83oKArmJMjfoV782ICVYXTLTrTaKUZ4+y1wXblVhFlDeByDXurbwyLEoMkCCi1yVKn+2Jpe0L
# DATA FnTBCv7Pv//D5hrOWaNUNFO6JqEQ/yKuGvWjuZG8518y9SXmviVQLVyq8Uyfup+TtSXM44vDq/NI8Pm9IR8Kp7nBpBcdLaD7qEK/
# DATA JT3ciVSUqD8GBPaZwjca8G8yYb+KGr2krU7S3Wz1/WAipgAq66zqxFowxQGDrezzFVZb8FSPwzkksWR3k3naYxkPjF4s9LGEtKyo
# DATA dU3BDIgOQeiPskOjJzWF2qBgOsjTN7//diHjE60zzj2V4rNFuAh1/b2LGRwmbTSBzpiYT4KIgzl8QR03DyEA/aZ0SF6TEMNJM0Pl
# DATA hFH1Qxwt4PqkCpwihMQJzeUpyPSGUFEkV4lGuxLTM0P7BSvynS22p5yE1GFxhdKbJ8Ex+c0TKoOuzA/VUYKRIsgOxCwTwjDhIFWg
# DATA gEa56ZyF45AWcInMT6gjT83IoEbVCY0aKc8lI1A8WsuqmbjcPFJ07iHNfzULN7DfU63Xj3at149Ygc9arsL5xqx3q+WwJDzCfnA5
# DATA IEIFSZXLgLfJ2OsN5XnKsYoMGYbDIdewPQ4EvZTJq2mGxuEduUeZM0ZTQX0RBtufyG7WQoXmQYLsWbRBgrki1UO4Vu8u1BM7Drao
# DATA XX80EPVHMfizAsRLqSV1Q7wUC2+2jB61RGgr6P3T6Tdnf3v65em/nf7p7NfQvTv7GSTx6L/fnP727Fcijfe70y/OPj/9Cn9P/3T6
# DATA 1dmvVxX17HRYK+9nrMaHZ785+yWeOv2aLrLenkjv0d8/enTLl2d/T8/9+eznkNNDDnpJeFI20ntfn/2C/v4aP7Pi3h+dtN7zEK0R
# DATA S7P15mXK+SBCL53KtmAoNvzQxGaE+R5wjBDDAEw/jBRkfQO/P9DbSZKwH80U5koXGI+4t09iJuvfqqT3huTL6kBOTM+O0qB2blpH
# DATA b7VNrk9KT0wnW0n8UExJKE+KN2MkstYcw5NrUcvmHdUzdeiCqkImjHjbJJwunJ7eDm125ZJ6Aut5LOehB1FmiZv1CEDo0U3wPA9j
# DATA H2XDEplrfKJEfbTCOfOsifQvHzpAo0WTCc7oQEyIGtuIEV/I/rbIABc71dOS2Du/EE5jz/n5J/TzWlLvUu79JVmAuRHXfg2efSfH
# DATA fhG/fjNuXUyyWAOWtN7T7DrXoaRXLKpeFJGQasB0kwWPmNouEflf8YklEcWSxVlZYxUmi+NwHs/4mTDlA+0xwaX5KB6ku8jkfYg6
# DATA lGWsYo6oehEh4I27VPxJhA0mMaEy7NkSR5+ZC70zSBcJhMECJhilSuZ4fkmH7ZMQ/YdLtOSWER4cUQJEYIWV6rQxpMFY5L76CFZr
# DATA PTOnhufU8Jwa3jWq4e3iPXaaq+wKdm8Ut18Gtl8FaneqeE4Vz6niOVU8p4rnVPGcKp5TxXOqeE4Vz6niOVU8p4rnVPGcKp5TxXOq
# DATA eE4Vz6niOVU8p4rnVPGcKp5TxXOqeE4Vz6niOVW8Z0YVr9nye/X2ZVXxhsNuOHiOVPGKK887CePlVN/qXUs1rl6tG9W3Wrud140b
# DATA 9jtdVTeUwYg8q0miniXRaFSztvFFbU8OT/ndXHrtht+v91caym/WPN/3R367elxrND4rt7xurVyrN72uT3+q5Q6+lLv+mpZbleZr
# DATA +pRaszpqtD5rt712rdwgO6g1zlGdM4mtyMT57bUV0LGU+yjzlnHWm1kF1HPv/Vaj77fq1ZUs11tVr9asfVamsjbIWsrt2qTZoLx/
# DATA Vva7+sqlC1DzLyF0x71CC91JB7OE7tqNer3R2EHobjBs5YXugkG338iE7tqtZrfVNEJ3g3a/2rOE7tq1eq3RvgGhO3Sp8na84bF7
# DATA sW4t6sN9L6RRIApKknBhMW9FKq7OC2bZclk+aYVbVoJUuoZWApGFeL+d1roI/IWcqsextyoDJ/WMWgJbW3QTVl3NpIHleQk5lbZI
# DATA 163fKlBUtFuVWVtbM8bx6dWv6jY1uB2s4LqgiJN2c9JuTtrNSbs5aTcn7eak3Zy0m5N2c9JuTtrNSbu9ZNJutpibFJsPbN0RIbUB
# DATA Trm9sv9d+cZLjizLpSTP4nkwlvvRo269F8xHFZ5J7vHF/VtUAziOSu9RQbQZOGYWM759L/eO2/KNfkx5FJnHb2M73l7NTuVjOUxm
# DATA JVJ8ZyEZfnblyJlWEJMpoDnS4Q5Ru0PU6w5RF475uOPU7jj1RY9TbyG+va5j1tILGAeDr11WWc0x66dI5HETqgsDdTxbWQa+entH
# DATA +4rSVne7KQcwMgJ49VQ2NqnvmWZBXothEjEBXVPJNnDsXxadsMWC16Iqtc3Et+JPQcVs3BqaAYeqpf7Pya5+3uTXXDAZrrXWZbhj
# DATA ZdjfPb/sVKHSxvngbNKVczKpHsp4e9X3nA7ESg5rVg47dgbz2duo9/CG6lGhIQ16fuUe3mCUx26MBbwwOdEHkt8ZgmUTYwgfw0/Z
# DATA 0aHvpQRLZiWOaVIvHSPqP156YNKEkUXQyxNQJNF6UecSq+Nz49QNVYoDSoISBMwZ6QT7MUCPSkkfB2f9CbbkMJ1j3Z2nVEzBNGFE
# DATA bJEA4DQ4MzDyMuoAJ8k8Wbs5tMkAANkw+qXxJNQD0bs0eznGDGnEAhjcv/vYHawKhGxnY835Ag0vzsFiJxLrkOx2JOtw6wuOWy8q
# DATA CvvU6YF4wdxaCF4FfeMcJSCr/qRMuq30D3p8jBRQZKuG6lNnFXpOGDiuQzZ1hQHpqpVT17BJrRdP3Y0JsWB/qGpbTYFJpF9PUFbl
# DATA 1pm1PWOQ5j09eiK0SEWcSuunMhYLMc8aLHOULoGHjRKLicJnMDD6kIYKKCExsaQ8QFHSyW/zDQaUFCm4Oc8fMtmrZDmkKtY5fsdM
# DATA 1CKeA1JWhc9oHiUlZmbn3GhW9hxC04z3tnwAA1IkRSgARzC2ZPsDLMxtz/V9iK6oXPM2pXCgM/6Wprga0OwWufn/2XvXJjeOM9/T
# DATA r/UpynY42G0BIApA4SKqqUNR1xldeEja2rOWVlEACo0SARSEArrZlhUhW2fOzMQ41hG7E7ERJ87uxMZuxL7ZFxrbOpZlS/Niv0D3
# DATA V5hPss//eTKzsnBroG9skimbJFCoysp7Pvlk5v9HSeDcK/CUr+AdYbOsqDqhx5gm+xFUrEqeZVQnrCw69BhUoKgvq6KrX7gY4+dI
# DATA wMbuk5yl6SzNZZZmbpxyHlPnMT3NQH3ywpQSg1QpK06SZMgqddwgMnnKwUCaylKRxJKq5wVxVhRkMILuHJoR1qeZCsaeFU9W71S7
# DATA 4mXE7Shgb7CVoNQdpU2q5UYOEz3fmLGbcAGHA2xgEIFsBwXbBAomFpdtWq260/i5me6iv6y+X6t0cq6qz6vv1jKeefPj+mPEsvzb
# DATA kuPiv+TXV6NcdGEIyuX9UUSdyZhdi0UcWdSWIdY3/MDbt1cyKrUyXVBuxA8iRSCjKQi2yg2OCmS3Y+9vm+pFD1+nGC8RMvaQpFjz
# DATA kFMdKfcQMLYOw7QvWqraQqdLg0F6ERycK8m/h4cJ51+XxqlxPveq5Xzu1ZpW7j3ghRokm/talUlQLAXQecpylCKNKXeJX3gQAV+E
# DATA zbqeOoQrQqUXkFu5Nrh9hgWrM8xq0JJnb1KfSrF7Y8JT2bFMYLJ8q8zVumojsPJtClOKl8nYcIpHsymGHIiWDvITKx4xGNZDNY9m
# DATA V4qCZyZhB9jROLgGeVffIu/uogpMRFYiWx/MZd9ctatWynPZV+CpNJuo+1IUKc1TRSkVxD5pjdiP3p2Eh9jKq5cGWG82Wxo4T57Z
# DATA ffiWWfbu6vzKRgOF8Esehdq61pn0BnMqhBsBdJ/QCw/I5jBmOlm4j6jhDRTaqcuqw8OkyyQ/r491YO++CAUz0wpXzPKJWZVJaaCn
# DATA XGdNXrToi8g2ezDbuqZVVmdcNjBKxhnHQN5A03n4AFeV12Xk+U2qYV2dV6FXrfOeIaqo2BbILgSaLilHjNhujJHnupZ4+7NY8b2Y
# DATA G6u8N2w28pbz64rwelYcEhnGqxdPITFrc7z+7+NvTn5z/N3x12BsfeMd//H498ffHP/3468ZvfX1IrDrf6ef/vX4ezC2Tv4Bt3iC
# DATA 5Dr+t+O/0E/fnvz65J8KCIfCpLC+o9/+7J38PX4q0h3f0O+/4Td9c/wdvfnrky8YDwZklyKA/Ya+/pkCpJ8cs+tpcKlkUD90mUOb
# DATA ByR9SBrDB0pNUuMCJ7POlNXvpUOhDIumAl88wPQvHooLUtotXKg9nD4HBwAKJfwUOIy8EZW3e3aURn4SDtZivF7Hyng3PDIxdRwv
# DATA 29eiOoirBnktKZXLI3mpWpgtGT1Q1XIQUzwnR/P3S23UN7+dq6QXCfOCy1DFRLTwZWd+pOPlgF6bFd2FM70eRBnoIGNBTABJ1V2W
# DATA oXJwyXkpehvsBRIZYYYqmFPE8Pwc4WvJeyvu6tkx9W4yvRbnlErpAtnr9Mq42p5ZbGVPCu11eioc2suZAxdvDmja19msgOditeWq
# DATA LIDLMAA2Gv+3HP6vZvSXirmQCxb065o1qsvggC0kH1BTrA2lzHlfn7IC10CoXnES5tP59lRtjeAtECwSEocT8yYdFKdcFpxQnMp1
# DATA sBEZ7CH7euEPwgacFK63aBIOCsqSowEt7s5QfFGXixHG2oRqCK8hdzPME0dYmwJmxwjMAwpUXB5wTlEbh2smHhUpixnE7pF1MY1H
# DATA kXZU8fIZQscyNMyWgtgs9GKxQwwIylHCHCXMUcIujxK24ZCz0RxoU9P5aqcBZ5kFXMQkwJHCHCnMkcIcKcyRwhwpzJHCHCnMkcIc
# DATA KcyRwhwpzJHCHCnMkcIcKcyRwhwpzJHCHCnMkcIcKcyRwhwpzJHCHCnMkcIcKezakMJq7WqXfz4TKazRC3rtp4gUtrD0vBEqzM4X
# DATA P/CqfrMf1FtztKk69Y7NaBltqtqUHOIykjKosSKlkLJ8P6fUM192Fd8uvHou/807c6EHLf8SQ2/Vs8BrrVzgkqoscL9atyFgucBb
# DATA vWa73ZsPvB60Ljz0HOitJiw2gZT59Qz0FjRzAURBGDarC82CHvd8v3lQCwaVpuc3TiGQra4TjTMAyLixaQCZtNscgCwIW/UNAGS5
# DATA KwCQBd1Or5wByOqdIGqWDYCs0+tUupEFIAtqnVbr0gFkuoGuhU+V/EBTyHL3m9FRLxAEm9DG8kFo3ljWj+ucWnBkWo+2sSiz5JlN
# DATA lwVKdWWBVGzHQ6W0ZE3YZ4Mo9+acR0EsAzzH8xfjTfIDshNgUi3xSFaMR1IyZX6ZZclCX7DwgsotPdei3tvP7JK56DfZnlvGRWu1
# DATA WnkaGlaZV1PKcuVWmCuLNdZO/sY534NxHzoMmcOQOQyZw5A5DJnDkDkMmcOQOQyZw5A5DJnDkD1nGDLUBQqlO4gKES8TdffKBXa6
# DATA 86cxmd1RuveLjwpwqB5Ee2zBFtDR3sNPe6iSt0yF5tNlsI4mO7ufxb0deWj3Mx00tVCYIOGoE5VGZKHuFtWrbtnB32JVZ31wY0ei
# DATA t3sLXcGHNx5mx9i6ghP73JrjYB+hfr+UIo59rHkv0k9PUVJZyYMmxpMd1VtBn1jSTwkYdV/cG6vd++lPYdjdovQh8Jfpt93P+Om9
# DATA 8S0+k0Fxoh9/yNcoHktTk0uwyfpbJsNvSa3DhJ4bfVbDKM/fUPrOlPcKCadP/hjlZ+8hDknlz19OKPpM8KD8iBPJPrHlb32++nVM
# DATA eutE8WBnh5JaRJp3b7JpC8ibyhKKCSXZ1AtqSJz6Ertxdz/LKox1WeJu30cZZ3PxshqkYolclRxSY8HuZ1mGoehQnDFlY/yyIuex
# DATA pBvSGb/4or65NJ6RafKZivlLcidO2dF9BY4ITaw/wKm7f//in9WZRmDz4hf9XepiKBILwRf93TVh43ikHfZ9HJfk5Y/F0D/P6sLn
# DATA qo7wZFK3ycWqrB64lav9t6Se7WEGq6uedUOhEpTzLWoyG4mUsBD6uDpwK6MLr6wzcLM2r56a4AzpaU9x+drdhVXzsxyY62fWNYn7
# DATA UFnN2oNKFKKik2TmgEuixWdQ4gHNh0yfqmugeUzGit1cpCnYw3hE08VlgWIljR6K5jLJMWOczsQZdSacvsSzry+xLUnmOuhO8MpK
# DATA zl+/HifzLg7Bg8gB8VV9cDrcx6umyTCZ0MxsLVPmOopWPD1HuC+DNLOosXHRqJllIiZnZM14uSUiqdK8wnbbL2tpYMFsGjkxepm6
# DATA BQKeUk8ykQ9b6P0RWWUFcT2Jlj0ibyxvWc1LxphFAq4nrIf+bDJlqa9YvXdMI/9I9BMSJfVhROzXCH2cpjz6DB3RzzUcZ0I5E2pD
# DATA E2quf3WiXU60yxp+Vxpf10HM69VZDKZWXrbKSHm9KbpQdlPCyDOOEjS0w36SG6EEIaAHsJJ3ByI2KDrW1AllLqzgY9Ejao7hIO5B
# DATA 8Qai23A+iITUKIq6GjO2LT/FRFQBH5ScNqTVC0uUtBw8ZRN4yjCRomO9e/V5HRBlwm40kcCXz6vvxm4f4Wbf5U+r79TmjuIL8een
# DATA AZ1i596WKvlNGI6rdfKzssixLNirp8XxeVaUjWwYvybJbL+fNYZPGPbOEh4alzQbkfHIWlTZhmm054MkZm2rDpuHnj5BD6txxmJz
# DATA Y5bvhbFJcdiPphdBGThH/gXb5d9rUfrIY2e7hRaANq6CO5n0smScuMJT5hnapsNhOHhEeaXlAzk83DYbANPNqEYvGnEZsHgbTkF4
# DATA 3dlEi+vSIHUxTIusGW4LZ6isz7esVUu+vUpjvOz7Y6bOLDa1T9lWVOeiaKWQIVaPRmBZSF6yNJ0sJqSK3hWl05L3twzEiDr9Ufzp
# DATA LDIKilRJaUIHVsK0j2lHP+SaiHydqop7AbmZdVPb5uUpdVD3epKTH1DdYRVELdVsMKQmkyiNXIXYQlWoUYOEJwu38whSkHOmrMq9
# DATA kGUXFfJvEKlJJme70pAzot69/DD8pFpwfbsW/Go4YDtCTRUim0UD44AzJJ2NMQGjBIaT9pGaG3REZ1F2Opc8XqlB7rIc+USx3SjX
# DATA elEEEUVMtciiiNJx1ImZCCvql5Mj1jM0k/BRdHgROWiPfdtWwPL6LMyGUgVbQeWamIuagkvTriF3bejsFanHTMM6Iag8lFGHZGDD
# DATA VMcOCq9PFiHqF7KMVUBZ+JAqNXQgD7BVTO2xubZQlWfItZEF4fwazq+xoV8jX9OcW8O5Nc64JrTSBXJpGuWqyuborzDFqZob78YT
# DATA Z2Ws824wk3Elx543evMyB3Z/q5OL+pqZ9PKuBnvkNFf0rJdzKTsfiZ0h9C3p9cQ0CLtiF+QcEryrhX5mG8n0Ojtqe8qu8ovoFj7i
# DATA Df14hURKPW16Rv3dzPOrcnwTw8CEjHsyXvjMHS4Ow8dyR1nOyUVjPpq32nfCm2Q4JVaZbhxV9bSJqv5uolo5Nap+c+OoyrYfRJY/
# DATA nRY3fXsWO3PFxK+2LHq+Fb3KmtipVUHjz5JzATz9A2/vJu9THJKJLTey+TEZ3n5ZpBWyLMSxELsOZpdydW5Mg/tUjuPelCCyimx8
# DATA M1b7MJdWOHDEJKLJYNcytXMK//+JbNOOnqDSxLyHUdKAdGTKcBjS8A7YzpgeJQMNMzBFBcpmsRpIqeiEarIllFSz99dCWmJITgZF
# DATA hlnyji16Sxc8zERoovCiFLxu/MtfxhhS2L0ymqUQ5E+PyPZNhmnmRbVj1o8G41MWjudKNVs8tv2q2TKw5L/s2aLH7+FDVuJnCky2
# DATA ckmjjKZW9REblkvs+bDKLdbhbEI2MZl0Nu3wvzG88GvQBvMMwpPf4u9F2uF/Pf6KeYR/Of7++A/eyX8++fL4u+NvT/4LPfk9fVLc
# DATA QmYcglgogXPIHgMRvwJG8eQLuuH3J/9ID32L274//iOFo5/8w/H3wCV+wxhECtIxD5+GGYapXtnEgis8iCfIUXqmoPyV3OFoJAYL
# DATA Jxm6s0SYLKJ7VIpCI4BhZQge1JNqo2ccRx2aja+DG97X2xhoAGC0mkMbWpMJXWBXDTdcKJXLQxuqOqJvA2dDE3f4l4X7sX3F6nAf
# DATA JD21p+XC0YYcgRzYME65sjus4WbFduFYw9cfjwfoZULtDBkm3dkgBHk9mbJmT8n7AH0/913ZPi9e/MLGeHrW7H+iOMyG3FOmsg0K
# DATA LpRkGuq1rHAk6JgFoOHpVXC11TLfsp4UzvD0NDicoRvpzzHSa27hWQb458NTeGWD+8WP7RsN7VuO7FczsEu1nMsDi1n4pFrOZcAJ
# DATA 51KJFQCQgBTnL+5YidXnHOcTFIpLU0HlQFvTm6hTFA9vvpZtxVqiG1bSiL2i8/m2IZHQeFmz2KXTpMMrjjwea1Qc8+O4lnRprj1K
# DATA TfSj2STxwiHj33jIj8hsiDsxlsZzNkHOAoge42AxAu9G8EapHdVqrZCsByrOd6MwRYTYtutM4YoRI5G9OkKpk7V1VdTt2ZHUL0cr
# DATA dLRCRyu8LFrhhkPNRlObTS3jq7Txz2LiX4SF71iFjlXoWIWOVehYhY5V6FiFjlXoWIWOVehYhY5V6FiFjlXoWIWOVehYhY5V6FiF
# DATA jlXoWIWOVehYhY5V6FiFjlXoWIWOVXhtWIWBX6sFnTOyCqNuz48aTxGrcG7heWtSYeB7Vb98UGy1PvUbxWrDawT0d78aVD6ttbyK
# DATA V6941cZBq5XLpY7frnZ68xg7Cqu+FGNXWyAbykk/Afi18gC/oOrPEfxqzays5dhaRvCLmlHYWQQnWnzAZpALvlJt5YNvVVeGbpKZ
# DATA C71WDtaEHpwpdLtEmr5XqzUOaq0hda3FWuug1to4p/1FGGHD9wK/0a8HwVwonaDTbneWoii3xw5Ku9HYQWmCFnaw3g2aje6p2MGw
# DATA 1+7Vc9jBLv3drVjYwW49aAQGO9judGrtmoUdrAS1ZvXSsYNmmxqE//c3mq+v4faJfest2EXaHJ97mxko1dTrzYi6mzgsSPyWAgwD
# DATA tRJXWaD1YWFx4QVzbnfbaNQFkp93k7nn+bADvLr8scNk63TjHAq06YRMESM3H9TtcN5QsbCB+cjamwv0iK6WvcrLvL2ymJJPWgW+
# DATA T/5L/bFn3OuJg3PZWpjPkzVmy9oksz3hgIMOOOiAgw446ICDDjjogIMOOOiAgw446ICDDjj4nAEHbb6bJFu8GEJK46PiiP7uT5vl
# DATA FyvlAs0s1U+HXIS7MmXTmK/X5ZAMH3RDI3uRfwWXrjNEwJH3//1vXquMb90oGpc+pP9GoK1RuLf3yq98eOMD1lLnc3S8UINA6EcJ
# DATA osRTHoqwhGUO3yAuXvsI9zIdL2ynCHHXPIVP/K637aNskjovSqfwI0cvef/+m/8XkVlI+061Un5RrrK4J7oGBKlRZg4h5s52n3a2
# DATA 253pftbPdG9LCrsOZ73nXGzrMWHvoGmYJ0reu6j2trbLUjjYEz0d/vQcjbwMCtj8YfaLZoAtSgKclQCW99fqs/rvMLVLKoK8phcZ
# DATA XZvX4HoMvW5CP6SHfEb7HpyQqFosBdQP40nJexBP2f2kBd+lAopw+Wwsx5NV4eaO74eZlNEYoo1Jj88iZ6I5cwo3C+X8KIKpHBq5
# DATA HdhEV69084ROwVotyBlDzhiaN4YWelQneuNEb04zo66HGM49qa9MtOgmBn/xSdI2ijj3jXYDNcN4f6TIX0pDTeEjJzQsdCBu0cPN
# DATA oiSRhsCvwj2q8Ti8IZ/lO0SHBm7Iga3dskQzZWPw10OozsA/linZ2DwY9l2IaofDfW2G+6KkQJ9EJX3KrWY17IvdjiILzR9X38vb
# DATA c7lnecifngZ4l5UXW3JXHqzhJ+lcFeLKXbQKKl2xrQS48vAwEbGmZAbBmBByLAJZGaKlaIlE1PCQvVAiyyTmIY1rB/Ai/xLyLJNh
# DATA Xr1IVIrI9kuy8S6EIAzVjlA06ntsKOszp9Jo1OxgubDzogC0WXgTmyRLoMkxLeWAsQELypwx9IAlCH0+/tWZS+7+xiV3Xw6Yi5Wu
# DATA i+4d2CLoCENmA1Bx7Cv175RJX9GY1XEUSyiPDkPxsaSPqH1TEcgk9Y7mM8JjqPZFcW86iKYKLDBRcUnHyfT8RZZL2dWVWdabbFlm
# DATA 76+jlal+ScrsfQgQIR/bCUXIBkSxNJFeR9GCZvvCyKLcpU4cF5MeWSOGp9WLDkVzSg9uU5GEx52yuMMlfcj0N2aumEbHpd+epUfn
# DATA L618mp6C4npv4+J6LwS4nRczqK/PeFRpX7T0TWOgXm8f/vBH0ZFY++0QClpePxlKw8LkYMShsUbdyKOCmoAWBlQOeFXsgO/FjwUf
# DATA x9CErDDnhd/OX2j5lF1ZoWWj8JZl9nB1menxXPWKohyIa1l5iT8C+/AxDFATSoUVOBBHDMsjd9Q4wd447w6Xb4/xXdQJQYQM455Y
# DATA njg25Y1nfHiOxRNGQLtcQL+Xxf36l0hl0xJ5L1LKdRg+puonRbiU80GRHmCkOYm1IUJ9icfHu9ACjkSQUMCAqtVw/8YzawQAs5uH
# DATA sjjVRgpKV/TvLqDNLCbkTMV0tYS5c2FMngc/mxWEc7Q5R9u8o82uUs7H5nxsZ1xsXOmTuyTBaZmSy0wPIyAqN2xM42J7glCDSyLP
# DATA 5TxZeu8J7H3eZI3lpybvm+GZsPr9FNBZForprqxLGTXuNNRZfUMO26H2lhlwF88L1K69nc7wVMCdBJAB7tR3C3C3FBvny2UNjitv
# DATA DLmT3TxwF+KDMMaEggyVYs6rOQeieiDzHuoQFnx2jTJjv7Ct3TvEQibvL2qUV3v5fJ8feRg9Rk/UtZ6iX9Y8VuPH3qK7j+xnauU1
# DATA bsKViDptmmI3LVlq06cXUme77g77FIr3CVmeo+ioZEs+K11n6QTgEDpMPJ9bWjhRsDi9YW1M0yRlumPVmToLihOmVzxwU9DGHS8O
# DATA De5bxGOv3P1aXZtfrLadeQy4pAKrVspc76wWTn3UTMMv1Z7cTr6mQm9aybBTKFqFvUAW/mPp+kYUx4FMFVk1ezybAPQuC9tJyvqp
# DATA lkD2BhC5Z8R4zhBy1ItEnUnYm1oIuXf1teLJ3x1/f/Lrk98AInf8h0V03L8sxb/Rl6/pqS9Pvjj5NS579M/XdPH3/PdXAMfRlW+P
# DATA vzr5e4OE++b4a6WQDoWvMbRTach2mLhrb+qzZR56ps54fxMehN7r3VjOYonovdpXwrPf3iSORl3qQPjbYTIZdI31D8/3bCy+U7gS
# DATA xHU2OGK6bgKXtlBE2WmQLVCongdPRY+poXXXIuRehYAGa014/LfwJBxHLpsRmE7hqjlyy4vm8mByfYoOkwsyODXXV339NJjc3VAk
# DATA wS8DKMebr8h2pH9pTBDXFUZzNBgHlNus6C4cKCd5FrKZM0LnJvMqM53Sho2aTA2lgyLLRVcUXuCj4Q39Llvb+7OQGsU0or7ttTh9
# DATA VID1Q0/fvfczLx1HipSB4++UNqUKM2MbCK7F6Qa0ueV1dLWJs7QNXhfs3PLEOPScsx4uyXrQWLozGw3PhQvx6gyGS7IXNjIXtrQW
# DATA rs5YkEq6LDOMoXA9G9plUOysbABoDovE3WgMDhWZMmagNjnEs/kV2dJJhsMZumss4L2NGUSHHRYsKZJSvnQie8SfROygEO8fMixV
# DATA m+1ppKci4+u9eMKnaNN0Y8IdQFqp8s1qmBhlyAFZhBPxc6hfezRXjvmAA+8Iejf5hEY0j5PXoQxMetOSd1/HWw4oKFjYvBN4wW6R
# DATA swIaQWY0LZhkhvyALg6kg/uUyXFHvMec9pG4a3gvZzRijg5OyKN1AUSmqgTlqmPeOeadY95dIvNuw9HrTAe71pnlVz7TuAiP6lnn
# DATA GQ6A5wB4DoDnAHgOgOcAeA6A5wB4DoDnAHgOgOcAeA6A5wB4DoDnAHgOgOcAeA6A5wB4DoDnAHgOgOcAeA6A5wB4DoDnAHjXBoBX
# DATA 8avdauXsALzqUwXAW7YCvREFz+LFVTIcnZxGy/K9MadQGjRz2VULWo0gmiOrVSpUALU1ZDXr1a0zv7pZaVfq1bO/ulI/86urzUa7
# DATA 1j37q6vVM7+6XmlVa42zv7pWfmJlXWs8sbIOak+srOv+EyvrXLtuNa8yw3PtertXnzfDc+16u1efN8Nz7Xq7V5+7cZWfWFnn2vXV
# DATA lnWuXV9tWefa9dWWtd2uK0H9KjPcbtdbvvq8GW636y1ffd4Mt9v1lq8+d+MqP7Gyttv1FZe13a6vuKztdn3FZW2366pfu1JToXXm
# DATA V583w+12veWrz5vhdrve8tXnblzlJ1bWdru+4rK22/UVl7Xdrq+krG3XQ6XsVRuVflAvHzSCt+hr3unQaNeDWmfpY7Vagx+r1hcf
# DATA q8HR0djGHFMTEAsu79dzQfrNarWyGJOgHHiVIOhXysNq4JX7lfJcbrSDKGg3liLZm2eiqVczmrr4cyyaerMcRkE9T1P3W1W/EuRo
# DATA 6nN8ddDU21Gr08to6kGlXq+1DU09bLV7YTmjqdf8oFMpXzpNnZ3BxTZv0jeeTlls11j0zNvaFIe1/cw8EN0sxS1bdtMbNRq8QRPb
# DATA M5mJvrjbsQ4/q7yGD4Jtti2jbm3LWAl0t0Jdz1qX4lJOy8Asu+gawccS+mE3OXypRT/iT9lTpfh5iV41hAtsxRJsZSG49XmYBeip
# DATA raZ6/5osW5lfx0t2H6i1Xl3DzDKA2guaeboLcycK8svb5dWwdbuk1rjDl9U1dnKzX91B1R1U3UHVHVTdQdUdVN1B1R1U3UHVHVTd
# DATA QdUdVP05g6pnFqPSbtjZNfYdpdq7L9ofmfDHLSFWcZfNtvLgiHHlIipSHCbdaE/QFXRRttmiUWfXRGSiCBtkrxIE9YCvYpYnsmnp
# DATA nmaj89RYIc7Vb2iUGpCOiMEFMYUw215TAo+HCjaS/VKXFyTTLkLmwsQXVHNuG6WUhupop1yo13ZhHOGgys7NX3yo/ntp78c/xL8T
# DATA Duajm/sFKleL085l6y3C6aEqsPfZQTiKB4PwpUphPJjRtD99qVqAZNxLwee/4KjwNNbE5SONp38w29+PUhkXWYDMu3/n3ZcMNr4T
# DATA xYMdvOHF+ez5aclvMk3+zfhVgda/yvI/mQ7vXCgSgAjg0CQfQWh+/DgWqLxfqugg0TkrlghGBRG8gKaeCB3yC1WdgSbeFPJ8UzKX
# DATA dQ0SJSFItiggPWdCpiFLV19ZZ05xBse9FZbsZ2aiAYm0OXlaejqr5Lu3MLLAcTWnkQOxD5UAKLnYkjccYxkIflTIC3Q4nTqnU7eN
# DATA Tt2cmItTrHOKdUs0f1azLK6Lkp03nqCdsoZWPk5Gyu5OXtJtfwZpXAgzrdJuU2CLEXizcSdWQWN+x2qsWqyKabTzknR5tNaCHJ25
# DATA r1+5fQ9DE3UtOuLiDddyUz+XcVsppmXkK9jACRPqgQEE6gbLOEVW0Z+yQL0El0LL15MxX091b0EsFlpTSm0OiC3PepJxnlC2ojhH
# DATA 0ManpMQwrjWHkI/8JT2OTvQYEDWR9UJPZR6mkWqVUh+n+zVlF7HcXqZ0q4ZGnf4HxpDytCEFxTrgfUSpmObDQj1RORSzjkXJ+zlG
# DATA zoVHOv0ZdIu1/pgyV0oeTxpyA63ggQWAKp7aQo4qnFkUZFxCoU96bvSxjFmJEWEGFdOrzFmCdF2O3FFdvOSI6tW5sZjcmCZjxTbg
# DATA upJMWE0O6mfpbIwRGluOoedMda0Tda3+fxo+ErgCrEK2ZzD5Gh+pQtWDS3gYHmUWlQxAEnv4qr2HETsyddwY7BpaphiDiO0hh+tW
# DATA PF2XbH4/3vZJQpnWxmAYcp2jeYNO+DvwoHiWba9VAZkGldcLFBoqi3ZRlLCwNeaSYym5sEtdeGzINkpQTidAZOg0/ElPMDJBOc26
# DATA YUBnmLUyY6ox1U6bciobqM8ZJEfs9Z2HrIky2LMvcJaNOs5AdQbqNgaqM0efH3N0pZl5zYWV7QX+RYTZIGenSouhv6d9HpBgqygL
# DATA NXuE9XoUCuu6yi8/XWqipwEdrK0cgpvjLTK3X6YOer6l6uNouU1ezfLcJi911Cwc8Ldl7WXxmJi0/k4Ct5S88WjU0dFR6ku33184
# DATA ZcYefLJ5Vgh5W8/yF07XHARMb6TRWtmvKpuxr5WnOX+0McYG23LxZmWVaXlg5nXMxpYtaRicNNjDHtXTBYP5yhuYeXPUcvDN4Svm
# DATA 68Krsxg1f1FvWyrFArHrVMLHSL24QBGZRGS6hG2yuhXgY6694/SrNAVNAO5Xbz8YCvCbctPQkLm5sZZvqIjIB/lZC8uAg/o+jpLx
# DATA gFroB7zugbzI5h+sZqaIiyKTnNMJzxuO0xAVV4PejLU4j5TmKKvS09FVkz9j7GP2oMtTMdNkhoGdEDLjZCwJZimqq1KlvSZi9yZk
# DATA RHam6yN2l9cbvBQW/5GOnrooM2m2wL0QVYnzCDl5OGHV7ORwRFM2+ikeQg5dV9alsbkrk73F2DyHIsWOm+ys+LNa8fNVzvmZnZ/5
# DATA 3Ab8yunC5fmZDU98nsdhsGrXEvN1FfxlvfJLP7z+eCz7dngVnEyZKJml2td6Cs84C8b0e9YlA/BtngZg9jcGGhuj/wPuBhGxPMBY
# DATA 35Axls00YZ4rrFbZ8Zty3K9mEKt1eJnm8cfV96LU2Wxjv/0aRvFiyngt3aQO3xgxoQzznTfjV09FTFvB5PNAXzTxrJ1WLMEWnGle
# DATA 9VfQP4qqXMCeEGqvlAnrI20et7DT+krGmz4tutVNY8sbObIObEgdA/Udc3HE7hwbNT7t5jnj8t3E7o6XksWkl2nsqG7ApH5do5K5
# DATA g5hEvGahPdNPL6DarBVIBzwIZyOaD2FBIJ3mGdUm/V3Aadjs4jUCizKEnn0CMjMQ0tLLlLw7uHwQk71jL5KxJRQ97qjVDE/WI9RR
# DATA h56iZmKDRygAm6MUG9Z41sEzNjGieK1CGUqTMFb0JrCkw7H01HPlmTlQVO+YbSLJZazlHjFInkUuclbskkdzOKYlHCZeYZsHMTHT
# DATA qptEgo9SMz8PnKhDVDLKDEaGdqYK72NGodM52c/arMkCZs/SuAMvT5xYyOzj/3by5fGfTv4JVOvjv5z89vi7469OfueBnU0//PH4
# DATA m5PfLdKz//n4++O/0n3/cPzdye/o7uM/0cP/Rvf++uS3BY8+fU9P/uH4+5PfgKKNoIWk/Wv6+5vjb5ij/QU98q90C0jaf/boLvC6
# DATA f0vBfkPBfoWnj39P0fozP0lB/J7+/g5Y7pMvHF37+k8IqRNLhlERZDlBZGnuFPdVHWqmAOENeBmYV8vvqREi1DZtQZBg7JwiM248
# DATA iBQvTNGuqPebaKg9s8Eyo3UtRfs+HqI+KHLo7Nx8L+serhqebZXI5RGzVa1KrZkeX+CKmc7f3Y7CrLt+lb5wZWxHNNZfJCqbwmV2
# DATA daxHMrW1YmFS95yysjcotAsnZd/tJ9CpDwExpzF1pO1XymB2OymiJPcmVG4Le8DF50sWC3VSB9HgFuLa521SZN+ltpcqTKU31JtT
# DATA tql/qy2YrDU9Kfb1qZF32Gs3rJ9zWNd46+1G8+fDc3uFI/lFDuQbjeNbDeNXMopLTTRJz3b7PtGmchmAapNG2R66KnnceSuPD5dz
# DATA QXZSUhr2WSojnPYlDT1shOzLkq2sPtP0PBQy7aR/NO0PswKz9kKGOjcUshhD8SZE6vcSz0RXwLuaucyxGSWetJrlcN6Sd4d/ZIHu
# DATA VMjErOgsS1iqV0VA6TQZk7XVVxTcadhGhskBO7EeslQZQDblVydORZ9CZ2kHzgjHl3Z8aceXvkS+9EZDykbzlQ0N36ux3c9iul+A
# DATA 5e5A0g4k7UDSDiTtQNIOJO1A0g4k7UDSDiTtQNIOJO1A0g4k7UDSDiTtQNIOJO1A0g4k7UDSDiTtQNIOJO1A0g4k7UDSDiR9bUDS
# DATA tUo1DIIzgqR71V65FzxFIGmz4rwRPdrOD7hYg6BfL1cOqtXyW/T9l/P5GAWtJXirpuc3a/2gVj9oAm/VzD/W8buNrj//2NCvBV6F
# DATA Hq2Wi37Dq1Tpg1dtFms1r0r/p98axaZXq3qAZ/nFapOvVXB74FVbXtXH3bhc9lperVms+PZbeSdknm1V7QZhvbyMbbWkbgSIT+PA
# DATA r8wD2tr1tt/uLAultgDjsylp1TwyWMK1AF71rPpW8yTzKAwa7YUYVir188ew4lezGAbVC45hq3UBMWzWsxg26hcbw2qjcv4YVrlJ
# DATA XFIp16iRnDuGtWrl8ko58Jvnj2FQDi6vlIOWfwExbDQvuJS3AenJIKRBejKeWSC9Vi3wq608SG8em8dXwnmQXq/bioIMpFcPg6jR
# DATA NCC9TqPdpTm6Aem1yDquNi8dpMfbP4vrrPtSdY5P97n10CKLLucS8pv5WY/OBLax4LKlvMemx51ipRvt7+ZCniP0vRnRuB6HBYn7
# DATA vPO7yq5vWfJmON/8+r0KmSdrm66plbT5zv7cqpV0BOPpjUc5y904FnDEQPvCsTGsuOUSUG2ZA5r9cFZ4ygu2iOdTtSlfGigMyyvR
# DATA wPLK8u1QC68oIdZks1qzfDJRdWOwS5is4qDTWg3dy0q4YJfJmlnEYm1TybWqkXJ2ry8cngqg1q+cRmUFtd181EEAHQTQQQAdBNBB
# DATA AB0E0EEAHQTQQQAdBNBBAB0E8DmDAKIuqIniHlunhRCHPguQ8J0UWIatfEvyg0+H7Ultibv/0x5+LKK23OJARDxiTw1v6ivF7Rfl
# DATA QqVQK9Spj4x78z2kum13Vz9u7r7FrzMVcWdUiMF/G+lub089YfV6u7dGa3MJADk9YmXxU++RUfLx3u3H+g3Sk9EVZec+Vt0Z/Qd6
# DATA nT3HGOPo2M7uZ7mcvMWHgLWtyBm6O5eq0d5tShAfv4QxyvN2ND8+B4cklOTkp8L8UdDcKykI3i6bc/lp6Ic31Hk/dBRZrdyjUZcl
# DATA ZOWUMdVHYeDdl0PHSMKYOljG3JmETdniBXLvh+rtu2L5Ly+bU1IyTfb3B7mUFGJq56hFkiQO9Bf4/pEpAgVUTPa4VmrbP+1A5xHJ
# DATA 3S3s5356kyYRVLETGrIiyphR50gKjV9Dbyu/4jfLL1Wr5Vv7pX26F8biz3HDHTbqd3BqoaAClG3ouLyr744ej5MRBNvCwf1wOH6Y
# DATA 5J8t+4vPvlgq1xEhSsiIimhnH4HpL3I3lPTiEa9s4k72QO3Ip2S8syzEBhWTFOA9yUwWTATccQcfXvSZ2Zj0vCYXKSde//KT5i2u
# DATA i3vWRAYlXaiWsQInAEi4URKua5+rOQkr42sEo64On2V1/5aqGp/rNsBT4Cm2G3ER3rm7dxiPaGJV4lPlXC8fT3/1K3XxMGo/iqf2
# DATA T9Jb3N2d9mmc9l6fTLh2y5F0a5xG+jiLpB786leYD965SxEKD8OYZn+cfeinhxgnl1TmLVtRMrYakfSP0lBufc6zfTtPpIwkznnz
# DATA YvH4uogeiQIPpA/lFHc78iKapum2Sf2Omcou6er4fFw8oGldrtNDkZnHZMjbtWJJgapSWBIk1vjpEROU9Rxn7SvS6iUY8amZQ7VO
# DATA y8Zp2SzTsskftHaiNk7UZlNRm5UC5JcldvM61l14dIXaxCiyZVu08M2TE1C7CpVxMQXo8kN88HZQHOnNYTyaTaPTdKz1s6ZzMheM
# DATA 5LJSDZ+XhJa9IUoTurJOwlof86Vo83FdKMYfocvi/E5YOINKhxfQ+rLSxMVJAcj9+Ywx60lWTpgf2SzlJWvJG54ClfnOfEZoD06W
# DATA FebWLOn8oD+nbr3+Xf7m7/Lz2YwHK1u9q7L5uyq5d/GD1a3eVd38XdXcu/jB2lbvqm3+rtqC1PrtYKt3BZu/K8i9ix+sb/Wu+ubv
# DATA qufexQ82tnpXY/N3NRb03283zbu0voppwyvV1e3p6zMgpq6HCkG6aCUia7Shvu+RoJVwdIamctKByQiJ2QOwyTxJH0JqaZLr8iQE
# DATA v+BVC17Aw1EDFK1oxEKqHnYQcNACFB4aEpgVMRqolvtPPfSvDDOwZL+Mtz1TlaJhCvMGrQiGQRBhitW4vR7YBlLmT7+YkIO2uqnT
# DATA +qmTmyk9mzOlbUGsT1wWlDd3Zfu8LgPhaclvXjC30xYvXQrrXImTZQ1BPnloWqpwUSAzvgYrew3EUZ8SscAN5c29bOegNq7Ea6nn
# DATA y3Jih3KHJtNQ0YRKkjG07iiF1nDCIldwjJIxhKfJrCL7ivmnvPYiYq1jmcbz1i7oMGKezruaCnhAFVSm3MgTeiqkeEDvOMBORKEC
# DATA 7YNNxvKT9HJm5ECXT4uhb5+LMPtYM3JOO/YqJdOfjKWUq5bOWHLG0jJjKddVOTfzc+9mXmlkPXlNdV3zqTqHLCt9BA/AiO7jzUiZ
# DATA xvp4gqYJGeC5RrY/o/kxu5onkdLAXpD3puZiFMAtZfBETfG5Ds05lnNWw6KIurmPxlXdjHlEotI1+soYNpNezwsPkrjLq5+jJE7Z
# DATA JT7RmtrSHWTg8SxhWtGt5D2gIdrrUWgiop7yOqkcJcbgO5C4pLx/EYEcGS1w6llm7ZQa/WwqhhvLyIH53dVEOMS45L2rdLa9YdyZ
# DATA JOM+O2AUPi4KO+yWx/OUA9CtRve13BOfuXtCtjVGSg1eZ8qDaCpmRJpJPw8SbGSZguYrG/DGIUMNrW5PA/RK3h1kJgUdj8cKvI0g
# DATA 2CV3y8PCNq4yejuUu+wy93BGAn3xCLmj0e+Sbk6Vd0hv45XxNcl7L4RdI9zi/cSozuMqm1tUEjCLpYA1dp5KXSr5NBkmk0lyqPS9
# DATA pfrzKrkuGq76nmTiCPs6k1kHGjCMQRffVXaIN0ubMNwNNJ2KCgOfoiyvS88bLM/PnjEs8CwAcgZk0fEUJIK1KBaoUoRPMEhNeQjr
# DATA k8lgG5bUJjFpYFMvFdOQbu/hhDqaghkHpToAhyiYALzoUcTwedQ8ysahFBKTp8my3EdVHoBET5GZjTAwY00pGafziRR76jRS0KtS
# DATA z3nlCvGRHJVcmM17hBFtHmxyG2mtXreoHccY5lZ6ldc5kfMLJaYU1mRe5lfmV57ztb68ln6RZmUa38W+hpdLpNFkLCxhFnAjuti3
# DATA 8YLJfS5ZU1mn6HSsThgt5WLfyksn2Pe9umHmX3hzNjinL/7Znf1kiEt6WzdJJqnNt/yX4+9P/g5AypN/Yu7kr5lw+cXJ747/O4iS
# DATA x98cf70IuPwXJlgCT/mFd/wt/mGY5bfH35z8ncfoyy9O/oH+fCmESxUwvYixlt9R4F8f/1XTKxmMSbd9C8rl1yf/SL/92SEsr/+8
# DATA 7YHMtCYJjCQ2hbFolMz2+1Nm5IjMtBpeB/EU6hpyithMxGYjbbuQKYVRL2R4qwz4bMGkMnMDBgVmYchnUNfyKx/wjgvqC+OB9wlZ
# DATA jGxEOZJlNofTvcBVYyyXFszlAS25XqbW/FFXU0Ee5W9GZTW33lM1F8PbRdIsyVhlIQW1hil7TahJjB3JcoPSunCQ5R21tWpAzeOo
# DATA eBgOHmWkJjKrwdsB/kclC7ZuJ8RxIxplJ5BnU3idsIsRwkCjRlFERj4W4KleHvHcQFGQcH5+vECyPKXmrTZLljWnJ0W0PCURjmfp
# DATA xvjzjPEaZnnWof25cM1e2bB+OaP6RoP6NmP6FQzpUi+X5IAZ0J9g+7kMwuWSpHo0D6VPzJ4L1TKpJBexLPA6Z4hsjzsYZ5FiTu6y
# DATA KPPGZ/XwJBFQoPRNbaybc3xDjtsoh9rbBG6Zc3QjSioZRvuT3d3Y6ucd0hwba8CifJAKFdD7WZqZUDLyk+WGXd49ilkMQ0DQhPGI
# DATA 15YM7RLWTiwvUJ5hFBovZN2x0JDKt9qNaIwcxmQ2HPYjjkXosWnCG+x6kaNdOtqlo11eIu1ykyFmoynNRjbxVZv3Z7Huz23cO+Sl
# DATA Q1465KVDXjrkpUNeOuSlQ1465KVDXjrkpUNeOuSlQ1465KVDXjrkpUNeOuSlQ1465KVDXjrkpUNeOuSlQ1465KVDXl4b5GWlVguD
# DATA +lmRl82o1e49RcjLJSvP28IvaxWvVq97lG+eXy0P/HLg+Y3yO7VG02s0B5Vmxas257iWdG97EYc59FtVr0IZHfjFJv3d8lr1Yi0o
# DATA +n6xQuEHv3y35lPYzWBQrxb9csNrNjy/0igGdEutWKXXt4qVoFhtzJVJEDXa3UU+YJWi3fjUD8rFoOxVmr5XntaqTa980Gi+Vavm
# DATA w6h3mt1GZTGMZs0LauVPi5Vyo9ikSFVqRZ/ygmIUIKbFZuMUsqaJ3AJHz2/K6zrxBLOlDhd/nSPhdbhofam5EwEV5uLbDZq1Wu0M
# DATA tDyuv5qWJ03BouW160FU9Teg5dW7UY6WFzW6Qaud0fKCXh22taHlVdu1ZiWj5TUbNd+PLp2Wx9W+uN4wYO/+nG+aigpnLz+3AtC2
# DATA QY6dJolexLmpfF30/+EPtfBbp60hLDd2VsHfrFieTuGzIXvy4HaQvdoiZC8LZgvInnZArswjO6dVhiqMnap/tseownYaGwNmEFux
# DATA jUCP3WqBq7yafZfla8HOqjXmxCk5YYh2Dj7n4HMOPufgcw4+5+BzDj7n4HMOPufgcw4+5+BzzxF8jtOG0whFbfNQGl9ZN6Axgkhy
# DATA iOWGlvannqGPoTcY7N3eGSzwnVSKd3VH9goF8/gjmdb8wsOH3RcH+UrGNX+39EkSjyiAD+k/8KFuGfPywxv62HkWl9L0MfL1wxuv
# DATA LZxIVwG8iM+aFHXX7FDQoWrwk2YrOYVwd7B6zcFqd6D6OTlQva1e+JM9aM1+ycyVtogjGuS0MPeTpIuzxR77Cc0xWyZJIJA1OttP
# DATA +nz203BGkf++YK32ZQfJL1q1ffm5/KX67Rsck8/8tEY/PBKBOpS2lp1UlcNozDyMKAppMowgBMNHa6Wq8Ql45X5jIovoBubPl2cn
# DATA xwuQQSZbM2vsPGeEnik8wEmvB8e0PtAsuocIXKoav2L+8Pk2IuIL1UQO5IaZdfJkxGqexGlW87wzqJxBtUSNLqtQTrDGCdac1Y5a
# DATA aa9djpAN9+m6GZAlJdoVrIHRT6bJ/iQc9y1R8Semm3YBAEsal19TMjTW6LWlZrEYAwjkAgWL1divB/NhOObMscb8Zcq3F6Ja/AHL
# DATA e0vfSLURCino+S5BuPgN2Or8opEXPaZ89NLRhcsHs2jx26N0Nginol5+pJJ3iISOqRPvedTfDQaXIVs8Y02lqebOzFgDfK41XOx7
# DATA A1GehsR31xMRej3O0fB3se9i+uO9aJKyFBNWqphvL7IwzDYqhjEZ8LMxNcjogtWoG1knOmdBU3GG4MEKA0QM7guWiJ5jTWbTMgky
# DATA 75ikh7RWkDc8MuaH9DYGR5kBIG1FdbMclCnKY3Jg1x/VhI4y9SkZ0OTEUbpCWqoDwKLWlbJ0qaAKxOJS3gMIfEcjj8Erow4VlJaf
# DATA 6inqAeV9wShkJap31pKmWHg60lpJPCOazNptiORzuTCTGNUkGTC+WMYB0TiazCDk5elMMzpeyr0ZyQvMYneodFM3Qz0+O9MPy6Bw
# DATA ExA3AVmYgOQtTDcFcVOQ/BRk5cTiSWtpKl4HMy364ZhhwyFmGLY4dhop3T0tBTknFsmoHa0OqdBHkUxmLJ3HqS0AibFycAh+0kxw
# DATA IfMSj9JiZ9SUqe+iUjiIlig9bqq2yakd336DlzazeLePstkRc5fbs3jQNVp8KjLsaFx0G6vDoxaAXqO3ZbWfgVX4pCwsZQHpHzN4
# DATA trnCKgJ9ZsVwzyaLs7J7hYZuKyl5CLh6r9lCAKtUfX5ZNkaol1t3mJ7VfurlhHvYzPDDGjzGWGo26j62LRPlyJ2/nSao6jDDm/xp
# DATA 9Z2dQTxsc0TxYfV91DEn2JRFd74uH7N7b0rabs9hyrWtKavxtqmJEWWNoZkrXWwGlmavzkhnlnM46ZrpKW9+kImqysd8PsyBuXgn
# DATA tekOZGeBTGxnfHvNezQ0yZiPt8lUKEdWb9+PmdXUjRgmRK21Kl6CYZJOB0cKfomfYCUaKXZeqxFeVzyayhAYiRwmdkmm/UTpiYYC
# DATA PdfisQwUHxmpWWq5PC3W7m0lhenBMlPWoTqodbUZWN8iAz+gOfGAfffxpEPTxSwLMUeljgEoLrujU7MceEqoW/hEbdGhnuwurxKw
# DATA bcx7K2G2D5M2HqHeL5I6TUXxKJVFM0UB47K4iOyyWsmW+dVam1+myUmGvQ/JT2oX+5HJKngT+J58HhkEl2RkyfuAxsyCxyp5MRlh
# DATA R8r/pCBi1J0LJU52q4g7THPmadhgjFvUvYisMh3PlhnVWJtRqheTbHoLfhwx5+ORVav41VQhDimWKTtiwslArZ5q3wycCNgGF0Kr
# DATA Vla6eJqNn+H92z/K/IURlgCxJ1/IuQCOcZ/H7RCSuoyu4JueaJsMtmiT7wBEhz6N2l2REl0UyJWpbfZlam5CrVMZaa28RWF6hMU9
# DATA TYSjR8jmF+lhzk+xRVJgvKwZ+ZOsYH5l8xr2TkJFTGPkIDpiN0FWxwb0S2bhKO+uOPxodktNkD1xmbGGDKEenh1WehFVLYqKtQV1
# DATA YJzISVQdJWtFXFCgEU7iztJ8yw/EsrfOHojNFcmG2+8lehecVp5mE0ztToNTRJWkokTr/C6dxhB7VhwQGUtsHE2B5rVRYv+XgMS8
# DATA 4z8df+Ux1gv0r7+e/Jfjr47/evzNIkbs/zn++vjb4vFfAAA7+Q0AZP8GXNjJr+n6H4+/o79/T39/f/yH4++9ky8ldAT9DaBjXx3/
# DATA 5eS3x9+efEn//g5vAouM3kxhfEUhfKXBZH89/srRxJ4CCvRIVn6wj6ejVOozCvQ4SsbMb2TAOg/t1PbEQOwmUD5nbyMGGsslrcRw
# DATA +S700ZmwOr+BepBYJOTZebyWKvYmzCVmt4+OHE7M9qGojuCqaWL5ArlcjFg8stZwX9e1VP+yyBIbTXEI0PSx+CojXTS5SJ5YOBVE
# DATA QT9MaTiFBUuWbtLrOZzYpqV24Uyxu+Ggg1XHSBbAjjJAdTjknfa8BDLgdRKvh6mEx1w4lvszqxwg6Q6HEU9+MZbwOmL8y4jpG143
# DATA jqZLMGKnVrrV1kmuLT05htipKXAcMTe6X8TornliWw/qz8WiyFUN6Bc8nm+8GLLVaH5Fg7nUSDsPsu1WT77pXAZKzE6rOIbVDo5+
# DATA Qs9h8SGfUKTAxFIXFhaJ1iT9bTDYB+NUqEqctGmYPlJ7VRCBeISTYzjGp7JkM5QYAEYyVB+A16VgTd2M7CTVRob1jrYJAJ9KsNEO
# DATA NgHWtmIyEJbYBTPoLsTTZfaAsgYYfAQ7AKtX6SMKzMQjhnOcaxPVrwF2aWMP2Ww6iaXMklEnmoxSxxFzHDHHEbtkjthGI82GJzA2
# DATA NI6vzMg/m+/xAkx8RxNzNDFHE3M0MUcTczQxRxNzNDFHE3M0MUcTczQxRxNzNDFHE3M0MUcTczQxRxNzNDFHE3M0MUcTczQxRxNz
# DATA NDFHE3M0setDE+sElUXS1aY0sV6vFjWfIpqYvey8LUbMD6petdX4tFgtF33Kn0a16Af1QbEGrJb/qe9Xi4Hn1yqeX654jUqx4eEu
# DATA 3OE3gQHLZ12312o1eguEMQC+auWWV6F31BperVVs0YWK16wjyMALgPHyfITdwuuqrXywQb3ZbfaWgLmqZQvMVWkFBszll/P1oV1r
# DATA 1KIlAQQ1K4CqRfZqLlaJ2jIyWKWx7fNWvlSrDa9K+VAJvGaR/vL9YaXmUx55yNwyZ/HqhNilSHfWgqAfNJpzpDPzwALprH4GThm3
# DATA DMMp40ZmccqoHjUa4QacsrBXzXHKepVuo1O3OGWteq+Rccq6zU6tXcs4ZZVmvVpvXDqnbBxNT6WUYXzR922A+bIcZVV2k5WavDyG
# DATA IW13kQRmQtaYs9xMtxb8xAvoTyVgp2MOzSU5KiGoCG/mVFOpMo61ipnuzr29UmNfILvx5mwb8TytQXjpdBVy8VszhOdu0y4wh+xy
# DATA yC6H7HLILofscsguh+xyyC6H7HLILofscsiu5wzZpSwOi8PVDY/SvXfDab/UGyQ0sYHZ9+ENHMai1P8UJs1NdY3PR+GifKVpFgxV
# DATA ajVsfX54486YJniP4aKMBkeUGy8i6BcpV3ozkQvj42E9S+dKnbXiVSSQsoDU0oe5QnU4CxpkCFKO3YR8SBsHVMwZLNH7c5Qtd+x4
# DATA 22PH7rjxs3rc+Cx4rWtwDJndd9rftZ6yJQJWJt5Ljyov4Wtdl8PLT9UZvssAbuWPW18waWuuMpwVsWU5UrND5CqnMywI5BlFQF6p
# DATA rnB29au33+AJPuvKaR06rj4QCh0pvTk5CGuqz2FIT7STQ5x2jvZnA8j3adm5IeREkx7U8LuzCVfQcDLU0vfqTDy/W0fgDtnWMRm/
# DATA vG1WR0FTwih7elgkbbMW5xR+Io83p4hlgqXWAacNenbcFnCish3hxV2yyWaTthGefE6OelphOLvK2VVrxNrsyuV0XZyuy7YG1Rrc
# DATA 1uXovfztKDlE9y+KA+1wXzTWILmhBjb/6uXELoCuxSsQageIvpbThueJPl392Qh6C5GSYTFuMW/n0f7uHAloxOtAGWhHBWG6Kf09
# DATA h0OiRFOXDD2ZYczytuUS+mzqWWRLjhhH2MuZ/bhCzl78EAD62IItY2xxpcF+59T46uezflVfyCBczfKyONsxxnYdO8prIsyeEqY0
# DATA wV2d6dggo06Jq3rURFV/z+HC1sbTXxPLOYKSWl9Ca1VOF1Ej56puUZJQqW6/LHtNVTzVGqOt5Ztdkt4lPpAU0PirmK03JYjzUaAs
# DATA ZpPVvm3hI6VPrxAvIZq90Qd8Ha4nuwFzg2atlOhxLCouPNyhx9EuqE9n1AtBqzyd7e9H7IEGMIJXJlQHkUyAsQBUiVWlMQpzoCMA
# DATA KgaaxiUMNPaNq3YHARUy5Wfsj6eigR4MFILDfcOIhQIVjNNURvJu3GPplKnoD7Gys6e28kYmPiJHD2kijsYSdaJMkohlleFpRGS8
# DATA cEx1DgPcpmynZ8TYzY1gztx15u5Kc3fBtHEWr7N4V5uw10Th8C6r70GzuIdBJh6xjNlyvpPmy2ZSgJNoGDOio7BKde8NYQouDDcs
# DATA bLY/i7vAGWYDI4VG7bU7A4CQh7d5EzgPTVgQODT30bhumKba98RD/c+YE4DxbJLQ0BFO9ZjLdviQGvgMJpSyA8L9SaTxlYtDptI/
# DATA pJC6NFSb5MBVtTBwsjQgxGXYcxSxJpwXTlGhKcK3bGq7JkNGj3l7FN4RA2pAub5iRiASb8kB729SDE7Nzx1rhhc2cgoo5HE06cTY
# DATA 75iDoEqGc8GwaJ8lVKi8ZCXvTXC2uBtlbxpDu/qwufguBpiAWAl33TvRlPtZTgZMm3A652/DwTUTWY8PN4B9si6Nd7QcpenvdSI/
# DATA wKxNs3dU3w+VyYJo7mkwER7B+iMV9CAtMB0jNdRObXSJmfQeAkNPeQQTTG205JFlwkNSG5Z21I07oZSgwmciKxdquoU5ix7TmDc4
# DATA WpfK9/hIsTG/GF+i03mHd3qqQyKzSQGeZFYYH+ri5+mjIuXEgJ8o83UEJT4l/mkx0jhJeaXKkvcgih4xJQRuWeZ5IC/5VlUttGJl
# DATA ji/D/lPhhkBtEQ5i7SgOU57UhvujJI3TBTIHG2Kn6Xw/TKhj4vzMuiBuNVuTotmnrcegC+FEW25u1Rjg3mYn9iWQod9F9dX7YKi5
# DATA hqi6ov+upymXQIm+m3OWo81SeQtd9hJI0e/EU56VTajbghCkQCEVs4Z7ThGYvARY9L2BvBMdJKc2a1w8zepeAij6DnVAusWjl+oa
# DATA fV0uUniLJt0LZic/6/M3i4tDT01TG4vzXwHBOf7u+KuT3xx/d/JPx197J18AUUNfv6bL35z8bpGM8y+MuvlXhtrk7z7+M1NyPPrp
# DATA 18e/P/765B9VKP8zuDh07fuTv8MT9Krf0S9/pRf+2Tv5+xxpx4LpODTOU0AWZjCb0a4VRhY8v0B6FGQbqnCBe9xtHQLKfagsqv2I
# DATA FYMfweEsOOGpZiUyZJQHUTAE9wfrCTjvRGGP3+LwN7k5Jrf3q6bfWIVxeegbSVrWLXLd6fE8bP5WjBzmRp7qTfpH0/7wInE3vMmW
# DATA pj191PguzwiA3OOtmLjdYW9OLbEL591gkpu0McfkeqY91tgpoqbD3L8MwslQLU1lk884FVf0wh5q0U9n21bmElRa1IthWkemCxzc
# DATA C/ib9fVvtfGRtaMnhb1ZH3NHvHGD9haDtgbbbDdWPx++4KsZpy9ymN5olN58kL78MVqqn0m0GZCvri1cBqnGpEcIyel8QvT+i2wT
# DATA A9sT/WSoYTBWmchMlwY0DHZhlxPKFHRDpEgVY7mTzCbCpsjGV51wOcpOL0FecfCbcWvUFD83BofGua5HbzNup3RjdzaI9JZIXsKC
# DATA V9FLx1EnjtKCiX/GLlaO1kEsrteIOtuwF02Pcq5AlQ7G6TImmlHAHUlUPkEOUOMANQ5Qc/GAmtMHjo3mHJvYr1djf5/F/D6v9e1g
# DATA NA5G42A0DkbjYDQORuNgNA5G42A0DkbjYDQORuNgNA5G42A0DkbjYDQORuNgNA5G42A0DkbjYDQORuNgNA5G42A0DkZzfWA01VpU
# DATA 7Z4VRuP3gqcKRmOWm7cl0VQrTa9aK/cZP1OpeX6t+lY1qOSzo9NrloNF/kmNElCtNX7uV6rz/JNa0Kk1l/FPuJTywVRbLa9Sq/xH
# DATA v1XxKpUy/Wl4Lf9TP2h6Tc9vVDw/8OldVa/Sqn5a8etFv0plCGJOrejX6ZYifaObanSTTw/U/mOlRY9WvCqFUG1+6sOLXPNqdE+1
# DATA nktXLWq26uVFQIxEqEgmfNH3m0O/RvmCF9XLwPPMpbXT6rbCzrK0KvQMlWJM5odi19TKQcauqbXKVgWuyZejJbW524nqnd4Z2DFc
# DATA kQ07htuExY6pVRphUD2VHdPudXv1HDuG4tPstC12TLXe4oCEHUOdRCuMLHZMELSrtUtnxwyoFZwKj4HT6PPsVkN5sTguKnWLjj12
# DATA 7lXo3+ZPbHO7weZDFuTpSBqbN8Ob7WRv8bJYGNdVacn6KVlYHpYqvbr8yYXmKYvGAGV4FDW9f45cI0U8l2IKE5aRF8gf4xqVZDdh
# DATA XNn+HN9a41FBNCjDfPqj/tUWJluvPCCupNVsUJb5rMvPsZdmxMqAHNTGQW0c1MZBbRzUxkFtHNTGQW0c1MZBbRzUxkFtnjOojTYI
# DATA tbTPjd1X1o1mDL/RvT6fulCPFdAHLu1aPZUyq1Lt3Y5177XHJvHuLbTzD2/czdS8cFjFknMZUQ4rTRdMX/PMGnPywZ0bdueGrZMv
# DATA 7vSwOz182unhlVqTl3Kq+FXUXCjNZYGbk8VPVH/iAvTSoTWHNx9G0SM+4Sht9oxac9nYcnFqc1E0UKrcbVkloQzR6oPK0X0JsnP6
# DATA vLECt42pVLsTaM95NEeKBkeXoDn39giHmqfSw6ZKKRv2ci8TqL4E8bmH7PpSaSQTRPXmVCdo7ChC/bp7Cbpz9+UoMXyAZMqpJBu4
# DATA wKWUK2vPvYez1qERoEPLkxEOJguZl9gLNZtEF6w+pzwwRjo+02TMKQNkh1t1QsypWcowdAHTXA9iSdRnovAiAQ8J1bnD+twblTJ1
# DATA ze7kSGd0hmoIB4fgFg4jlpDHLVioIkNjMCh578Q90xwKwD0MFtuiUlEdISoTr08/TiIsWA2O5EnuXg7DVKKjiUJKrZbroKi8o7HB
# DATA myva1TSpwBL7gQqAWgdFU+pLH77BiToRD51MerRHQ8oqyQCdK/q4P3WTI5x8520GNJ6wFACN1PMSP3Mj1f0IxwHVKW6ZtModMu6c
# DATA Lhv/lJ88dshJZ79n9ruz2J85i31bpOQT1AHixXyzEL2eI/lGzPLnCo4C0fORx3t510Akr1g+6NrLaVwGHzITObpoOKQtB3VWMqS1
# DATA SUFPm+7jWJWpDjLxY+EUJTxVmStI7GqQUlS7G0FsfHUiD4MGgC10Gtp4xxvMhvEomdEU0dhEI6rkCURsxtFgAGl3jKF9pbhO9teo
# DATA 5L3fFrl9Mkyw6RpaSn0ySRXmgHk2+u12NN6EgcZ3cWJ0LN6DXURBUOyo8lKtscwuNvn4/EjE2xCOUmiphylLqEsL0RrPQ0hYT9a9
# DATA n93QXu7db0oLSsm8THkpuuS9m6RTbf+JuBCzf3SsbyGDpH2BvQTlG+qvYRtA2J66EarqLBsyH5NnXSTG6hmcreZsNXtkcM7W59fZ
# DATA upo5+SQlHN/lxUpdn5UAGx+9tqCUkNZjOMIBtNuk/WTOmwK7ERgwyU407TgsefcyMUCcwhGVNoP24TJkp0Fo6QeyT5N9B72446U0
# DATA 3e8Yz0qbt5JlmoGiubihBiSnWBwfWeOXtT7EZBROJponxIdL8B54fZYYieqM4yLtUq1zo5LyJ+UnU54s/WMGRDRXOMeBHYk4HHla
# DATA uZ+SwcBKwVICpFk852oin1+WLQHq5dYdpqO0n3o54Q4zc99h9Rkj5mCgl0Zj+EMTZc3N3052A7eq5HD1Pfts9jAyiz+tvrPNdhpr
# DATA ZE/EStF33pRUZfkg47H2FsoKtO3nw9CwxlW41ma0PJ/hpGuc8LzgL+54lYNWDsyBpHhnsGn9spTOVWgy45y4YxIwH2PJyzEbbHch
# DATA 4hhPIGSKep+ZrbDXikqTsyASo0XMzLQGKQ1jw6QbsR9/CnsWhp+24ASlZDsT4YA0Up0RCw1pI3vq/ZIG3JLtX93Ql+qZbXJsaeST
# DATA YrJGS5gB8Irlbm5E9IzldJ23ZbcqnqzybVlCD1aXkK7GUkgPxuyDzZcQNWPuSMTjDuwLtDL7ZP+IGzT0pK4rq99iB5o1EDwvqyAi
# DATA tZpAfRRTDpQudjAqK+X8ZWOn4PoXzL1NC+ZeOBmwqGw4GOqCeZD0GMY6olGNNVMPMcmjEXQ/PzcreXcOkhgzY8p749Yv2K5vLpUx
# DATA 9S+YnHXVLBHTw3OXhx3xKyuPrO/dsjz+ZnV56F5cyuNvyGBZ6Mhmnc5swGqyWARUJwlV49CTVcXSo16KVxJwHpuGjJL3FrWuowIV
# DATA IZkhSTwQleMh92LJcCjyz2RcDIUlRj/FyEGzXnz+gspSdP2L6f6mxXR/1m7P92evsoi16s2i0SfJUdaDaTGukvdBTNPd7ow6+n1Z
# DATA ijLyyXpVKLPwwNSmvOqEM6Hjnbss7Ghf/07sjU07sVfjSZd3DIzgAKLGMbIaT18Ur/uzYdwtYqGQJcZVefCok7JhD2mhKSzzD0LN
# DATA pc7W+W3eHkrY9HYUEhlPatsEtJDhHjp3OS0m6Eyllbf/ZBujbf+ZK5L3t99L9IZDrcEtJr9Y3Lz0z1DLkGYsyA5dymrh9HKYaE+1
# DATA xytjoaX9JMqh0P6P4389+fL49ye/BasMGDP6/Ovjr4//ePwd/f17xqP92WPY2TfHfzn57SIY7b8yRu2r47/Qs3/w6C8O8PibAoV4
# DATA /Cf6xugz+t/3x1+bl9gkNbrpr8df45PiqP0RVDS8X977/fG/nfyTo6I9BVBus82Bt7wm00ONXTVkbogXC3m1wDMj3mYVwcTTLABA
# DATA Q+FOYBkZ6gAEzoAOdAy6gSK6Uj2eTHnPGJ7ryRKWcQrA07GWnAZleTQFsfMdPs329XEXcdX0tPkCuTyEGo0W4SDZzxBfvMOQXz7P
# DATA 4b7Zi7Nu+o14auE7Lo6hBlNandtADU1kBOdscPi000vrwvlp7woG3GuTcYEdXTTv79O4Y6aXBW1kpQkOQyEjYcgimeju1J5WzG8U
# DATA afwxVFKirHNina8C2VSyHDmJ2LPIhFl9TGBIRSR4DQxW0wW22vp6udqImWtlTwqwtj76DrDmxv8LHv81hO0Mw/5zsbx3NUP+hY/4
# DATA Gw34W4z3lz/cS0XMJ92M8ter+VwGty2fcB4kOUMMdMykun2EkApyhnEyk1dJXKcCdEqHIRa+zNKbJ/1SO0rh0oomWJrkRNNAnR1b
# DATA UNHrxj3DdqNkH3mKZLIhs22izDXeVoMjK2RQsF8i6jzC2KTQZFzHhHvFp4Z5J5DQ5uKU91ClU6Fx8dJslE7FVEC+ZJbDLUUxAz1r
# DATA OqMQhuFo1sPniW0kKM8r/ARs00yOisnIIdscss0h2y4R2bbB6LLRRGcTk/gK7fqzmPXnteoduM2B2xy4zYHbHLjNgdscuM2B2xy4
# DATA zYHbHLjNgdscuM2B2xy4zYHbHLjNgdscuM2B2xy4zYHbHLjNgdscuM2B2xy4zYHbrg24zQ+qnWr5rOC2oFePek8RuC2/5rwtvY1s
# DATA Va9aa35aD4rVutesFv1qZUD/VCpeM/D8Mv1S9fwKfaoXK9VBveUFda9V9iqNT6s1uupVA69Wecv3W58Wm8Vqw6v4xWAuS6NWr9Jt
# DATA z0HP/EatXq0tg561FkuuUvZq5aAfNCoH1fpb9DX/AhNWnsJWoRRU6oHX8It+c1isNbxa02uUi36DvtS8Wt2rN+nLxhHzqwsxC3xA
# DATA 4hqfFqtUqEXkRf1dCgCxHVTpQo4Wxzs58y+Leo36CsydqsCdeMIn7B5Lpa9k6De/wSA5VjWo51uACZYCgGHjydNlZK0nDzeb+Wrf
# DATA 6/F33f+yHCqLv1abVG8ojC2xcdyMNDZOWqSFjYuCZi0I8tg4uqlWqeewcXMgOcHGtbqtDBtX69SDoJFh47qdTruXYeNa3WqrHF06
# DATA Ng7t73RsXFUbBWIS6GdW8OOQzDn/YvATr0Z/qvSnHvzEDmKOF/f2kKYS0wK2AiO+3nus2EFf7Zjb06SgXL4178wTd0+heXBY4FWy
# DATA FStiKhqAV40/23SpoFSz8sKrTvLBeHo/Rc4gMfMl7KrWLj7t5cwz7VQmVeiPH2iTn31F8ZQsrE4OZKd92NQvVxbwc+XVfDmT+wU7
# DATA B9aYIqckkK0Ex5FzHDnHkXMcOceRcxw5x5FzHDnHkXMcOceRcxy554wjpyyOfAcQjyj8Pdh7H96QNkcJf1G+QxGGs4FNzA9vPAwn
# DATA UKHlRzy5Gc3rRb5A1eINbKbb8XdfpNzoDEsf0n+jO9Yp8dd/lj+Gxw+/G077JZ6h73A4P/VLAULIjvctOTSeKd9Cist0+xo1lx1b
# DATA cYeo3SHqTQ5R20eb3Flqd5Z6jV7ykz1jLUeDC/qs75KT1vfNuUCpI4W8spo51CsHVpUgC58lhh19qHSY5SRvxCr72eHJcXiEybQc
# DATA noTWysg6ObmxBvIbonrcFkZUFwQqvDo0HTo6Aqd7vInucSdMZ6GSTcOn1XeiS6Wsxa0fyMfV91IH200Szuj35ePToICc5cWWIoh3
# DATA V4sg6lwVEUQyyiZHXegQhaODMM0UEHFykpoXFMQ7CbtNZuMxzj1jowEOo3kTkYVMgeeQw+zsBaOmFpU8atUxjg7P6ejweNidHBW8
# DATA KEyPuKGcX/dwLg1XJlFp1b+LUww1NVnpVMN2mMxgRmZl05mlfaq5EYvk4gy6HKEORa6azZzMiIBVCbtEMAwoqD64d+giMmVqpefA
# DATA x8NnqB/wl7Y18+Rc6tRZAp6Cgvlg44K5T1W9CLfKETTALeVQPthcoBIZR9x6uNnoBsIgGRQc9UdoOFo3FOcIoVgFxfBozLYhMtxS
# DATA 0xDBAaxtyfgWD/rJjKVHz6/vmkvKlZXSmTu3dzbt3N6NsXMGGh6ziaWMTBMUmvNhV+A0Geum04snQ4iTzsaeKphkwhJs/KuolxxS
# DATA oiZJW7q7SYSvrBs2G/XJqIK6gS3jcZ4iycX8ykrEGiS3LJKHq4vEDLdSJg8nYTwQvZSQzBpTKPR9CuME9lsiOdylaQ+MPFRNQ8Oc
# DATA hKo5KM1qwIS10kymJJGJvYkIy+BI1N7OXTD56F//tvJg07bygcxJaYIaj6kKm4JB7YblTFN32SIEw5qHcZ6OQtVjnPJ4j2k+eLTY
# DATA mKuQWalohiuR8CmLWqN04Tk9d1HMxfj51Tp+FuRE9OPOu+W8W5t4t+wq5rxbzru1sRdrpRPscrxbLLxlAHiht58kIoqnfVvXVr92
# DATA ne8LRxo82wO24NQSuik2jKh9yPpaztuklmcYzTTC/nueqKqF0p3OcFe5vXTDlEkpSlFCNc+briy7Ylw/Fd5dO0HPjV5sGLOBVOFt
# DATA 1cOQt7zqjbzRmLdel/zVDjJeQUItT1S5jo1qWd5Ppm40MdMPLrimfEXohd3Tfcnzvc5wtR/LLwXsQKDA4mhCd5eC3P0LvixlYRlH
# DATA oWy6oSBe1/KFc72sZSah/CgKfLhIp0p2X9mmS3ZJmngs5tmYxsOpbEi/KUGc0wASIwWDkdXebDXLhxNxvwoxFv3Agkr0gPUaR9pL
# DATA W5AZA9tw7BUJ98NYdl1hS7xgpGj2UPIM5C6rpyWPC63Ag58FZGHxyixI6FWm2jrG62BNjeORYKwQJlnERoIQC4qsoIZDY5B0bB9J
# DATA 8xRhvhAKlPYqYjrbB7+Wdwpka5hq2jrSEpSsV5nJTs7YQj3yzHYBvSduzDaMxssiq595wzMbapzp6UzPTUxPZ2s+u7bmSuvwGqpV
# DATA 84kOc7pg0QwbWGbomzA7OVagkE8iWSZMtRWaPcSyS9z5Xj916+sv+cp/yzmd2y9TDzrfsPSxQIRrjnA15YSfdWZRLoQD/jYvwj1/
# DATA XE+aaSfBZEHedTTqiPlt9K9uv79w2o938FEhLoibW0/xF07LBsLi2bEVbY/NwcEPwyOevkDP2Rhmd3nJTiZHI7MoCH/iPoU0PpLl
# DATA RZk7gUY4Dg947lLy7vNy1lRbUOoeZZ+hVsJlLM44Nnjm17pCrIeTlaZpHRtVgvnK9Prj8QChpvFjbF2XZUip3lcO97hy4ynDlFGF
# DATA OogG+zPqLmxY2b+cfHnyG8aSgSD2DX/+C9BljA37A4hi+OXky0VK2f9qfvz18bfH3wBF9m984Q8nXx7/BZcK3vGfjr9iFNlv8B03
# DATA 8OtO/oH+AET2e3odQGbf0M9fMcrsWwrgO/x28gUF8y1gZSdfeBTGV3ThH3ARaDTHLnsqrEOkjade8IewXLmuvS+BSBpOHmGVLxxF
# DATA Bbg9aFY64bnjOJTpDwYZmqHiqDSvIUEvw5uNODDWJp/FA2ajUosOeTcnTSzDqUBSI2zVp85sLbVMYNKRDJQOWmbbilaHcdXosrlS
# DATA uTxyWTeWc5ipufM1dYUr6gK9DOOeuZMqndTEyQXDy3ieH6e8AQHNgXeG6ag6gtlmpXbhFDPd2fRifi4ciFMp7fSj7ky2iQyEHQ/J
# DATA DwY5cy/msdqr5wfFYTyCrR0OqHJjH8kt7elldIZYYZOIAhaQQjxCFyxmoLKMpE0ODL5506q52sTJN7UnhS9bG3lHL3MWwIVZAJpb
# DATA tv3A/1w4iK5y0L/oMX+jIX/LEf/SB3ypj7nE2/Sya9F8LoNblkuxF8kcPRWPFFO4vaSX37fH2TDtUyz3ed0EjS7GPk1jGTHiaBiO
# DATA OeHyWvRRcm6AaieoS1hq0cgk2a/JI67Ue8+Is6UbYss451Sl8Cg7ZnidDPgAgoi77FAbBlQEKWLpdXHgBy9/NEoO5XREV20uBTZq
# DATA HHFR95PZBOwvZlDF7XiArIJ1x6AVGo8YNwVjQTQQGM9lzhAokNMoWQ6fchwzxzFzHLNL5JhtONJsNOXZwD6+OhP/LBb+OQ18BzJz
# DATA IDMHMnMgMwcycyAzBzJzIDMHMnMgMwcycyAzBzJzIDMHMnMgMwcycyAzBzJzIDMHMnMgMwcycyAzBzJzIDMHMnMgs2sDMqs0a0Gj
# DATA claQWa8X9spPEcgst+K8LcesTnlSrvXr9eZBtVV7qz6PIKtE9U5vMSfLPmVlrR80G/y5CsiY+lyjjOXPzabnUw5Xa+Wh3ywX6V/1
# DATA 2def56BelPPdXmUZ1KvSXIhCJaAolCuf+o2y5/tAsHkVvzz14TZunoYPawRho7P0TUF9AYfmNwJwybxqpdiqeX69BgiaH1DG+VUm
# DATA v9Vap7yuU623l9PKLIhaEdOBEAL9UqO91hKQGcUlA5lRpAzITHBsWQuoVXuNysb5W1/yqkq5kb2q6vuX+KqqENnkVZV64xJfFVTs
# DATA VDXLl/iqOqPodKqqF5yBW0HluEvTUDnpHS2oXK1Srza7eajcPEJuKVQu8qNGN8igckG3HjWrBirXqXeijgWVq9J7m/VLh8rJ7sKi
# DATA LDPoYa7KMwhPr04Z26Up5p/9zDwU7s2IOvM4LCzS32rL6G/wfzYODgt18X+qkIfhZpC3UmOdW1NPz7JA5xdIbPNel8+CZ1OVTC4c
# DATA FrdY4fr6cbtJHVg37/Tazg7z2F2LparVYDgrq9bYcwtxzk+LLtE6dIw5x5hzjDnHmHOMOceYc4w5x5hzjDnHmHOMOceYe84Yc6gL
# DATA 8ZRm+JMQWuxUwW4Z7Nze7c/MnGSc7nE9kV6Kzy/j6kdWy5eGv3fbNPu4t/NDflQ13N3PFJdOKxdBDFXOfDHiaMxdtRiXtz6XV3dn
# DATA sva8Zwf0U8Hd4VKGwGMunSzp2PcW/d2f+sGLfoDo6NBuSwDtGc0XUagmZiw3ywq0oyjqpuDd6WcAyRMZgtRoL/WiQ+lAxnIqT8S+
# DATA 6BKfYMwlBxmNU4x72qyf4MWSVbL4tMMTut2SLD7s7ISFg0JMhRC+qAztg92f7sTUNMqv1Msv+buFMjZ9cavH+tPecO/2zvD2nl+r
# DATA lV/58MZ7VCX5iCWHigxShg/nU2+Q0Jx1eLNe3v1JpbZLM7Au61ntVAof3ijjbn5MPzP8Cd24eNOtrOZIlqMG7KQca1V14Dza4/jt
# DATA IPWMGvz3L/4ZGZvewpUX95YV5k78cr4QX/GDl8o6NznUW5/vlj5J4hE9y+BCibT6+OKSV/biUZz2lSiqH+jCxGlZcbgIAPFnI6hM
# DATA CA4AzzP0cGeuwhR1rdi1qwU1Hq5HJlt2KZK3uMCpJIp6VkHPv7LOZOSWh8aThfMZxkEyhtShY62cocUtdMiaragrnZl3UeD6PHRp
# DATA +hj9jBVHCfuBDlM/RAMuwjKYRn0QzSlFOKWI9UoR1jFFpxfh9CK21otYqVN6KToS92bTrAHwri2t6SkjuxGVuI4yRlehYy/Gisi4
# DATA T8SKmVOux6VMt17fbzovc8EIvZdbL6kFcyVcv0KPXg24rEg/xcly5iEZYe8dNfKepqRvgjFRyq5kSvq18jIp/aotpd+olG0tfT9Y
# DATA LaVvGTSIPkecJiY0q+JqlZfTz91s5ZsdxIJaPsfsdrWs7Y/Vuvo1jmctOP3OOodZXxLmgva+PsBI6eaDiLeVUSzMILQculV+UTmT
# DATA MaEwaeA05ctNOz7mMyFXTu9m4xkPhTIBuW1dniuQi3ntfYyb3OLtt2ZXL+elcvDRo4F2Qt1E7s35nzK8Z1YuK+kI0pMpTMDTi0R4
# DATA B/49kbpRxoq25G3lDKMx06UJnWX35zp5NoMg/JG7RQnwUhVm7RlIzrCeBsMNWMxBMwhWadDkRWdsKtgi/2s5J0wyMDd/wEioVyjY
# DATA t6WHIBsCdirf4OkXt8hbGG5e4uYlp8xLcvanm5q4qcnpM44nKnGHMR4VXEcCmTPIVO7eMBMRAR6w5pNpa1R6YcoiVxCcYs0xI0JV
# DATA EOW0YSiOSyOEpsUa5icXc+gFbLOxsd/Co7UNMOFrfiDCc5EQZuEqRfumxFCFTs2UhhldlD3ppzNEc59/m6VHNOaOmOlFCZTOoqAg
# DATA RDI90gMtA+m5u0gf6UDH/WSa7E/CMQ/V4wiGtJL3jScsPSZJzA9705Cxyu8mE1HWVWPdPNxUEMmW5SepFXPEwqFxR4a+7VBhkLFN
# DATA UHVs4rvH6tQhUOTQh7sj/DTBSvRDGy8KDzkIAyy1Bt/eutjHXbbq1kZ+3niUFBikgECEU0MQhor/1ICeOywIp/AXWpM4U9YTlm1e
# DATA e08VSxtdtvAJrF47lPq7Jk13sMN+lIDcOp8sMRPy3NgFVUVTkcksvAf3vnoz8pXMtj4IvgrZIFnAPwDYi8hjLbnDsm0wagqoRCNJ
# DATA Cph38N4ms1Tlhwo4pny4c5DEXZakZpU2ABQkS2mASpgYO4TU2phPuvHulOVTeo713wpNRDnAZVKm44wF9ZxwddKTWRh06IbDpCuN
# DATA G4XHl01ZefrwXNLrwaeuy05rWEsZFrzxrE0WivUc689xIwy7sIC8Cddhqaw0djG8mF/pgcROgw5Z2im1yXVJfAA0uIJ7TTGIWEkE
# DATA oUxeSD1DDG0v6u4orWN6vjcbDI4Ub0XFlN04KVdUSfcwRypkZUHpEw77iVJHpA4SO0GpiCd9tEMpMPTx84haMUyfPXva0cKcLb2x
# DATA GrQznZ9p03lbVtgTVoe29/yvh4U9xEigYZdsVEl9X08Luz5q0k+FpOppBIls379meV0kVCyvkH3RTLF5xfGlSDHlfmM1bxQq70Ij
# DATA I0hqRCpmTTKw3aHRWHdit99j7RLhitFUhfWJZdJE76Pfcc8bcWY5o/eAZPYIdrnQyKjeZPfKzAQ2rexOT2DhxZAiO1I33UwGq5qn
# DATA 2Muwc1F9eWoRLnMwrsWEwBVrSM4L+uOwwFiGeDxBjU4j08xEwTk001XZZkOG/RB3kZ2b87aSzQ3RYlsLnS1tnkJKTs1YlFwbuAvr
# DATA bAu23rNm5WVYs8OorcSvbarZ/3L89fG/Fk/+7vh7pox9c/zd8R+YLkafTv7zyRfHX9mEsZMvcWURcPZ/4vLx7+nhrxlR9rVHX76i
# DATA i9/Q5e9AJjv+vcf3/IkZZ/8o9538ToHMvgJJjV7wJf37OwUy4/h8hTid/D0YaMw7+8Px9/QD3f9nxzZ7WmxZaeRoeFp8nZesDHkT
# DATA 60A0hxN1cZ68JRTcFK0ecaRW/jOoLDJDXrxHyQF7ecJJ5lWySIhoHmtRZm/NR8PhzGybNusorppmtqRgLo9oJj6VdOHl6vr87bKD
# DATA wNx9P0ppBOrIgM2FdMFoM3EviZ4/XCuy8MfUAgc226jwLpxrdsez9M6zmYGpAbxoDCGd2YApHO0j/I3TFMo9B+qJRFDsnLv3fkb3
# DATA i6Z5QXMq9H4XAzFh++cA8GKPLg4WeGYb1szVNs5is3tSdLMNk+I4Z84aOKs1oLFmZzMCngun1hUaAJcx/m80/G83+l/h4C/1cyEn
# DATA LNTZE2lBl0E2W0gk080oq9LFaIFxJsvKHlVP1NSXBPRU8N56+PDeg4I6WKpWhrlkeM/ohOwHXtnhZGCEhlMioylNVFlqz4POUz3m
# DATA boo3M1XBo7yGMljeAEDK4g4wZ5kRkAecjSdRF76RvFFgGwMFbqboLDwYGKOOMg/YKgCHSsxDQU5x/FN6TUY3Y6dKepTyUUp1T9vx
# DATA zRzfzPHNLpVvttlYs9HEZysD+Wot/rMY/Bdm7zvsmcOeOeyZw5457JnDnjnsmcOeOeyZw5457JnDnjnsmcOeOeyZw5457JnDnjns
# DATA mcOeOeyZw5457JnDnjnsmcOeOeyZw55dH+xZq9aq18+KPav2Gr32U4Q9W1h/3gh9xpmrMo8pYULbqlVyh8X8eiWf61VhOUm2N3MZ
# DATA 121GQdSbwzdVm0EgqK55fFNNstiKh7xb4iHsqywe1flDa5UsGrV5bN0yXljd4oX5raZhUOUIaT+udZt+o7pYc5o1qjrNvtQ5K3lh
# DATA vd3qhEv5aeuSVxFS2iUlr2LRvDZOHj10YcmrCuPrkpJXVU9vlTx66FzJq1Yq16KRVKvNy2sk1bp/jkZSbZbP3Ujs5F14I8klb+tG
# DATA guSdt5HYybvwRpJL3taNBMk7byMJ/Oa1aCRBtXZ5jYRicY5GEjTq524kdvIuvJHkkrd1I0HyzttI7ORdeCPJJW/rRoLkna2R2MDW
# DATA ctOrBcFBrd6vtmoHxVp9WPRbda9WP6ieBlBd3QjOQsNkS9fQMNlotmiY1Xa90gzOQsMsR2HPt2iY1XrUrBkaZrvT6XY7Fg3TD+Tn
# DATA y6Vhqs28MruznD1q2c3wMXnCTia67VRr8Rr7km0TuVAxf128Z36rwuKSWZOXzEpNbJWRRbNcqGrBfG3IdV49yz+mZ4HLNxtmd9Ns
# DATA cn8SDnNrdKclVz2zZHl+8Qa9Ur+Q54t3Z17EVTsk5UW+FJG4AhYCwVLDIupTVbv8ckGr1YIHZjt4J3uMlqSK3YYLvufF7UIruZ+O
# DATA 1ulonY7W6WidjtbpaJ2O1ulonY7W6WidjtbpaJ2O1nkBtM5FNOd+3FYARazOwfRUcEzNoKIrN/1yrRk06rdycxb1GB8exmMacUiG
# DATA +WyMKy/6eLJSu6XYmK+rY+zQDxhN+4Mjw7liRCLFhOrVG9jfv1NhLOKb8auCVHwH58zllPJ4MEs9CDZ76kX8rIrSqufveJXgJ+Zt
# DATA mdCOzEspDw4iRnXuUBx+ijX+3WUh2SxD65ypE4RxgjA5QZjFQ8dOHcapw5xdHWalkvJlqsbozhpyENJeUFys5ICNNrzzxpKQuT46
# DATA ZlcBNJShkkEfMpCxCgdfPQUkqJ/MdfNpDtkGN8JSkKBvcQT5prK+0+AEV9MEzXAOlqD6jLBZsGSMQVEnwdv52/jV04CIVnAmKfY1
# DATA k5rg9LRUtkiGWBvoAeAVFZNg593T46ufM5E1F6yYbpbpG8ZU20HcTiGUCMmRzG6hrmscR6dVlyyQDDyZXTJRb5wW8/qaWK+E/Jku
# DATA QE+ZeDxUhfzUQ/+Wkf6MhRiZ3g89E9UxYXlw8+gaeR3YBlyk4ZDnALw8w4Iwaq7ZoUkVq0Uz1AR7I2l6U/AO+1T5yDic7EdWaCp3
# DATA ez3qa9uzCXwbeI4mV5MICk3xVAv8KH+1zDxSluVmJSaqUkdiILMOpl3PSt7dZMhuMer6CkqsZ9Q1+k+Z6JKazHXliXCidJEyWyaD
# DATA zA4pXrMJ+1aV+NAG1MBnTSnGMU/cRGDFRMDZ/M+Fzb8t6eS6KEXaOyXWI0/ejHnEFLVEXo+GSNyIVXuobQ2jteyTJycv+XSpq52m
# DATA Lj23x+MywCeLApoXDT9ZpkO6FICSKzu9JUYq8jLA3xuw57WJsPQOVvVce8erYlobQ2NLuW9F/mNcZcyCgwCJiMZnOJUyV+bmJjjM
# DATA B9m0W+MV33r47jsF7+6DBwU1Dkt74WFBabkDYinzIhFaHEMlNNRKqqzUSKVgZD/jNJs3aLAdN/B4imF7DVHxgXQGsuFtPSzyjhUJ
# DATA VYl1iu5ACXSk5FE5dpwgSlg3As0vGnWgCDqKKH5Kj7VAtZeqa18vs4k8a16VdS2aM9+BnBJ1LTgr1rSOtoIpssGtDhhG4s8QGCnM
# DATA ftG+ZwN6cqQkMVUsS949zalBzHl1THdkodcL48Fsso5meV+CwcLVKp7lc2SB2/21s8GdDb7UBleVxHninSc+Z92tNN6vj34712mM
# DATA 1BnOOfTEU2g88OKriVNs3Et4kMyLj2sX+jz9bDYGTrDk/Rx7xI8MooXu6M46EJEZYiw20sbG385EY7Z3NhZyz3QLpHni6+2XteH3
# DATA AMe8uWFDvyJVAGyZcai+4OWbxkqcSu89neCjCHPjVR1x1pO9MUloDKaG3V96w89kTO+B2rzilg9gsiGVosXNYtO49SbeeVO/Xwaj
# DATA +WgoQ1UZcMbi4Td1b7+mNidyDS54GFZ61PcnVGaM/aSqNu3ynWqMKHgyGBe01DY4d8AUp30Jt6uitSIe74YjqlNd2xY0kbmTSeDP
# DATA /S5RsE03Y39RiU4iiHfz4oG2vE6PyM/jyXQGRXWWErfioAqYzTyurSwpz33KJBmYyLw/ZkUVcwNV8mjKKuljHjwpgwYDXdVTKz43
# DATA VUHdVJVuBZd+Pfb7gbbzsrwXky/sDmnQ17OcjO2jlcQVqT3tJ7NBl9ulmLMjWH7YeI6plairSwGXPLYvyQIeJEdDDoLsc/CsQ4jD
# DATA WzL0YNF/krR54FQS87MRsxBVSOuA4KPkUOmVa9M5nPZ19D+YsJw91XuPxU3E2c3rLdpvzE5nssYpmFB7m9FLUWfH9+AHZqRmNi6Q
# DATA UIAs6tt5YgRS/QgOdhrOo5G+t6tYj9na4LrEvCuuaJWeUMTz4Vc37n3lWUfE9HpGxlXoR4Ox6s9kwdPqi1gGnwbKJAdVGEfhI5Sw
# DATA 9Jioe1iz7EZDvMCeYSmwAoUi80HGwqMV2FMzZcfY4HOz/on6GQ83ZIg/W7b9559/9PmHoxsv/OBZ/4+yPhp8jA4jHs0AVR0fXfg7
# DATA sHZZr9V+oNaN5/71y0FQ+UE5++8HZd9vlOs/8MpXkQEztDl6/Q+ez/9+9KMf3Z8JIaJDHUjc5XEGleJGynuRi4z9yCqId/edt6nX
# DATA 4GVOat/JoMtL+PRAicJ6QaRSyLbd58M2+vsnZB/qz0n6Ao9e6PQHcdtTl+/RV33LxDyYztrKP6Ov4EgWhgP9fUamywsvfHD/zr17
# DATA r9/HBuobN268wGdsXlAbLHuyr5qdTTs0mexGL/XSG7u8mxEnQ26AwXeTesWboPre7AximsHcuPWCbLXupSXkA9x8D45GnR08VPBu
# DATA 0Hy9ecPagXqDnUJFhF7McuvG7q72L5Wix/F0x9+99cL8vs981Pgc2cfqIXoD9Y6HI35zFlDUQW4VvF+oyCx/90eFFzzP+2wqp0he
# DATA 8nm7Q2EYPn511sPeR79ebdYKj8jKfBDvj8LBSzcevP3m3779zjs3Cum0Gycv/eIGXafh4Ubhxjge4x/1/aPPd1X2qI2p0WRCQ8+v
# DATA fqU3qqYcoH2BF8tl4+vqLJE9xHu501r6+S7GgmmijlWo/NfR4Adf4YI64pfgYBRe/0M5PFSK0wdhL3qb7KJ9HFLA7SXk112sZO/i
# DATA zrlr3steednl23zaZmka9BUV10MYMjsqvvNvpPuzU1vzQXmfv4BK/MILNIWGm/JjphvtxKN0TKPwx1LoPPnffQlFjCzgFXRcgg3A
# DATA H0psTaSYQu3cKN7YxQ+DaLQjD1JCAr+Ca3hyEpWwn4C3Ee9MbvziTvF/DIu/LBdbH5duvvQfih+9eCP/Qvw3CTGV+zkS9jqKf+fG
# DATA 26MDnPaxehJ+5sYuP6MG4j1u6bnE7OpEyC1cWXao5k8/xkldimnN+6mHDb3qn/Vx4HC96HGHbN1UJpIqBrA3J130BuiPSrz7YUe9
# DATA E1XnY+yv3tndzeVpSjGdhqMOqiI/XvBwesBkp7q6S9XO8zfKHTXVVRjTaKJip6/v6Xj+ovyR/KBvxJ5vuYkPJd54u0vFckM9Ho0O
# DATA 4kkyGqq94fZ9NJ3rxft072ef78qV10cHciTITup8JQiLPaoBH31Wr31ON5tY7OpKY2WN9fK57LF+2VWN5zyZhNPQcsCFv2KyLp1G
# DATA PLJzIHvFYjHy/QUcveVI3iA7D09LMHxhMn/hcbk8d2nvhtqzItey9y1P1s9G6WyM4YpmF1Y0VaLwH5/2/JhSJj0F7xjcodcUPH93
# DATA PjHLW+vHH1nN9qOf0pM4tXpazHSG29WHnrNixlleouExGnXVAVTTXmfDHRQybinRZIO6Nz7nh7LHOgRlDz+Nkq8E9Q2a7+tWNJY1
# DATA 4R9jbQmODW+oOF6vJZ1HOF2Df6jy0YOTI54+FWS+3OH6iJMMKDh0ygLTI9O/pILEDizqexUtD7YM5rRM71OLRLeEfgaXlJ75wwfN
# DATA kqGYLqb9EPuvpLma3m+PIjuK+KI4spTpUnoYwXYJJ0evsbBgMjliYbv48d4NevEo7MxwoNyM5Oi8aara1TdnGUil9rGyYrhXNbfs
# DATA eje9G3ZNM49on3mC7iRJSyCE7ehwCrjy/scf3H//vXf+k/cr+Xb3/ut3Huovr/8Pd98peOUESA8TJqeOfu51ObTsFdQ9HUrkqblF
# DATA 4TBfG+WaGijRDkufUMHtqCrzIjfN7CVTO+Gc0YqntmdZiSUqsJ1f5G7Dfze6XEvQXcpT+FQU9y4+mlwvZbm+h8NesC5L+KtGA1I/
# DATA elxYDLpYVFWCQ9f91Ut42nzjtxlzWl5O0+xid5KM9+7A4loWbqqXaMg+3Rsl9J7DIma+MUAyqYRCJVdEyd3gHs0U5O7SABFLqiJ4
# DATA Utu8OhTdavAdZooe8PEzvigDOx/sRwU4C6azSfSxbKHceziZqYPX+qNYn3vVckHWTfn6br4grRajClUbUfBTjXfyt282XOkw53rA
# DATA lS10s26SLTEvZp/Y1O4lxb5QFv18fbSqHxtlkunhdBp2+nZcP1ostWX/bZrn/tpMVyfz8gb25vn9YfczvxCIZcA2NOzO0XRHfVN2
# DATA 8ktb5K01yZRILWQvywFkLzG/9rDlYzDXPVC0TcYuRmNNEU2GUj40jHWifPF4kk171tOvvf7z9372zjunlhw9SbOkZU9m5RXo4noD
# DATA Ag67agaAkWhHVWOeFKHn1jPs0p3JPnv17/EvqujkNpzl+zhUv9McoKiMbkqT3nthVYxVz7AJv/QJug22mHqQ/8GjqYpErsPmcxs7
# DATA 2WQG95VUfAqefOMJhrJmHwPD6b3O/0CI1QT0YzXi33ztVY+nnSmjQVVXazusS977GLRDj9E9HnYvjeCl7Hg0PoVjMmrmDJEH7Nx/
# DATA HbOwG+8l2Med1ciO8aG3+Xovngyj7g2UEVW0jz+GOfAx2W973o2PP0aJffzxDYm0FN81dSVOcIp9GF2G228z/1+1XKlmvyn/H7yC
# DATA zv93Ff/9+Ic3Z+nkZjse3STTwRsfTfvJqPrCj370IxbuEF4tFl9kYQxrDFjxxXJFMo409FZv4LqvzSiPZ1uDwf/P3rsvt3Wd+YLn
# DATA bz7FttvTG5AA8CpZhgK7aYmx2daFQ1J2pykGBRKbJGIQQLABSWwaXXbc6eRMXMl0V2pqqqv69EmdeQBFsdqKYzuvIL3CPMl8t3Vf
# DATA GwAVO32mTuectoi911739a3v+vuALEzRCqKZ4uqa+oU+Tervk1aOukH1s4P4YENLCfjy+kS2IOqfJ+NRp6t/kQyhf+XdYi0kzIdW
# DATA SLaGtj7S10+OToacDE8/gPPmKC+p9+NhFzrPRFQNAZ6RHAg0huwoCQvyY552vj3NRSo3BMz3uk3rkLsG8Sc5OKMl0gtDTDtaVIbZ
# DATA jzIxBeLcsACa07qpdu8NjoetdvY+Ah+ohsO+6CsKpolvLnQoK4GYlBvNEVPayEBUMfmUYHxwSdV3fPlbihsSeKiEpbwhIRQdRFNy
# DATA qErLqj4WMgakNhUNADr8NFiS4TZGGBgzUrIUVa0kXX5V6+TN/OwU/WVKFl9Jw0yf/+vzp8nzL54/fv7H589efPLiF8+fwN9Pn3+V
# DATA vPgH+OP3z/+QvPjZ86cvPoZnXyQvPnn+7PlXUOSb53+A4vjik+dfvvj0xS/hFX39B/xZT1COQM6eeyDXo3SH4x5rp8jUl/hHLjwg
# DATA ybPNvs35kem0ofQlR0U6kQxYD57n9vh0kKt3WQ/tnM1WftjpMH+CLmd41zZWlLDGOpl2hYRjQncSgff0QyQfAy3l1oyYC6wF9L7h
# DATA jCjCP3giJjYCoiV2y11wNM0/RAmyQdJjkeiJNR2ewA4oiRCK3ez1S2XeFuViORVnMfr6qDtGJJqgGXRT9lsxpfpoXqBEZAq0itfZ
# DATA 1vlAGZrQV4C5AAnNHYkW+ZtHbUuid+ZTxPrtm7ZYf3Nze+PG7t3tH7hdDsRsZxx2a+53UR5cvqU08ZFvg294sHjyarSBc5qUcrB2
# DATA 4x6dQXopB5xty6Kg0mpx1E4JIhuqoFYLFN6lt+pGebbv/Kruny9Vri5PrPflt+7Xypflwf75SuXqKspBdtMWWfgfz7+E4//vcMh/
# DATA ggTiczjxXwEJ+Dp5/luiBM//CCThG3j5DRREavC4As/gycfw7HHy/BmW+BT+fqbV2EQKWVHYRTiUkpoEuKi0R2QTrw91elFlZk2l
# DATA iHSe7lIq3kvRYzSvLy4i7ZF51RXgUV9sDTqL0Fa6H5/npStLwTT8n88/R9IHVO4xEj8giDw8GCnMCZFMGP8zfIcE8ec0GV/hfMHP
# DATA 518//xpI4lOt6wYxlfTAjra0kjr67OXkew3RQVPxMv5embU+2JtnuDrPsGFs/wl28/G83Tcknu+CF7968RMk63rxREdgabBJ+8Ia
# DATA bOqord8bEUYP/RsI5zBOfiGbwLH46DX0To9T5d61+r5dnZqtMxbgbV1tbClfeiF/b4n2CuvHP5J7P1zcv1wuwWFcNGev1vz7Kjy9
# DATA VF58KxVlb6Ae5wrRja+HoE7HpEyG2T1PayjY12rphD2AzSv6ZG9lX+0kmLXyjKH74607R5s3D0V+VM3eSeg7PMwv/un5VxVDAdRp
# DATA p5P/GAo/xoqgGFCG50+QBgh9gMrVXP/hxWeww77B7Yk7F37/yppVBjKMnWQe6/I+nmQ1bnsK8ctOTzbq9EmYcRZoQv4ARwuWPKFB
# DATA fSHMDvT4xWfA5dg9FkWUGBoQ2dCmdvw2RuZ4WBejdBc6+npZpw9XhoJUl1WAMygxlcZfZM+CIngYaWPKCuBXmsDiXoZtic/J/AHF
# DATA 6N9GI6TQR+qlFM7DS+k3PIwXn0ZW7esXn8Kc0DbGa+lz2luf8bmN3190O1133sE2hgl7yhOJVQdb9sVnCZfAh3onyHJTt2OrDVJq
# DATA adT/MOu561tswAZycb82/TdQBbtKn6Xnnn+KlB1Gtr61WTWHcY4NISMqpetbW82tu9u7jdWl5aX7ve2N23fWP1h/f6O5tX5n41bz
# DATA 3vathqSxIe74YetBVl9F3Ide6pzC1HwJnWnu3n1v4w4ZK2gQzIpv3tnd2L6zfqv51x/sNnc2bmxv7FIRkX9rVLR5kj0qrSL37tZ/
# DATA v7e7fW9nt7m1ffdvftBYvt+7vb79t2+v32ne2nhn/cYPmrc277zX3Liz/vatjZsNwpolQw2vFkquPhcWWyHS1YsGGeUbgbZVDBpd
# DATA 3qgyFK4Cfl29cmX1SrBE/8a00xAb3povfsE7DHYw1IUv+Xt3UUwDqvfsEEzqvHlGIRzhnt5MyCyuTOEGYUfhhQhdRibhS9g4X0O/
# DATA nyLN+erFr4QZlDePla4lwvhJfy0TX8lY6Osuq3E+CY3luvA0FwFajb19hz9H03fc7E0m7EMNTzfNkG26twdf7ROYHX1XSPKVW2tT
# DATA jG0ly7Y2yLJhDjLOg2w47IBMn6ZGF8IokqT6UJbbPnoWdw45sIDwK7TPrKKhyUGGDsSsBSEmBdXBDX/W0Ok1nLk73M5ttKJphpQr
# DATA wBsZvkldiUf6Tdo1/eOVsGxwc31BRBbuJdg5QHOe8pb/p+e/JsqKj5DWIin+HFURcBSAAcFKq6r0i186pNq5jmkRuA/0VOYvD+dB
# DATA RryTjdCEnkcmI+e9JDtRDpOqMLyXE2Iavya+5vfYOeQevEvlaxkQ/gO/xQ8A2Uw8R3Dggb+ACw4/gurwtsIJe2qWJD7v4tZR3Ld5
# DATA Zl6ugi+hL7/ke0M6EQyLb2B/AYQVV50o485ZDgS1Hmq8Ooi6qwsCHQuEeL2pG1qjWIrTjb305vru+tvrOxt4G6X75Zr61jbKlN7L
# DATA zkhnV0kC7aPXnrauyoqrV9GLFtYKt+kfaOWQdBMxfMoMCPJo+NDw0rygwFkC6fwicTpueCvph/pTi8ta8CAp0iKQSEtw/YmmOMcU
# DATA n2i/K1oR7xTQY6mCn2AgTmafhm12J4FynZwmBLVznlcD25yMUVoZm9HSlhW3dQeGZx1fHAsrlICbJss+jqpklZ//zJZrHUbyDAys
# DATA NL2FJ6ZwSGQ87HYI/gdmn/5US8MBWPiEOqx6zz1b54/UxVT21Jj0GasxJ7HG0LiJqriSP23k05WWa10WsVH+U/1xLy2xQ3C/2eHC
# DATA 6h+lCVBVWcOB5zSYdHNrnStAQfSdbv+g1d3cenBVPfR6DYPTexg+VzMm3L1+rLoUTrzscIQql4BeUTJiUoJymaZDbS9bsUwCDBap
# DATA jXvAdJcuqYrYNoA+XnilyfkhhTEVt2mX1ESKhGJlkDnF8cuKiOQnrBgDOeFLUpo/i14P9IJvgeuKj3pCJPYzEu9sCpGwfuKppVWz
# DATA LgTn2KsZiV0SMgMvf0NjB2Eq/gn516LboYC6WfeA6pZNaaXbL01o3c5COS6gp+0pyoLWxVVLnv+ab94n1PWf04vfy1i/kFX9Pa0E
# DATA yS83UMLQ47qzsfvB3e33PH4pNsUqXUdfxiu/c3KuLEnxMvrOMuN4yCx0077xPMZemOKcrqugJcOzhAYTjMgqB18wg174EfnH1hcC
# DATA r6HziUO9tVYwwmqHXq1UmklfSAdk7f85ITmcxdOn2pBru346KhstRREn9THJvM+S9zZ+0Hh//da9DaUngQeepw5JAjr/tS0UsL4S
# DATA Y+gpvy4KBlFnI6hhyjCiPf+ajGyfE7P1DWslPiFB3RKuRDfL2hwUvH6fziGUkKurGg2TO8dtzJVXTE+nTrAnpsKf/4eIfaQt5am1
# DATA 1oueegOAr3+qBW/lUQ89sw2nKqbCGFQXpvpFO97bIny7ru2WJItMLk7jF0TifqZ0RAEdY3qMY/qGhw6D+lVEqjXHFi1lzfyktXLl
# DATA qj2aducYoxkbykOgJkXKxsvWsguTJSwdHsTtgHjIDk/GvQ/xkBEb3W2dHrRbdWXRo1wMVtxBuZIcpL4+nXtU4xjlEtXnjEven2SP
# DATA +C9tq+FI1CYOBK5U47krwnu/Pwq9esVq1uVkJUzyBsy3ks4WnZpxJGgPpjt6gCZr/AB+4g02MJbEnXfXYeZ27t3eMVQXtYwDx8o9
# DATA R4QIa9C45rLpDHVzLgUIbRpjJCfrCW30J3xGeUPBQdCXNZticbiL9jgwGoJ9iJ3tU76cJkl6mXt4mRz+vV6qNXlAaARNXhoz7xW+
# DATA RXpo7E45Om72MpGDuGKktHwx7D8kVjDou+3FUGa1CTlC21x3oakE1qFVPSLf13KSlLzVKaP7Xv9hsaFEmQGIjcduRzmawpVTROob
# DATA i4eh60LUxi9+ijfIp0C1vrLILSVlbNAMLsbsEGQFjm1F9UK2NTwNiAVucGXniI7lX/xeCofGvURF/7RdWKResUZH00gMthqbogoC
# DATA egX3vfEWr3Ecdg3dLsRLeJT5D5Wrd66fCG/jFNTcit6ypHbiXWtzHdwP6mKqFGDk8qGMrF2nEnI+QJWWf6Lv9T7sYbS+hn2VL1Iv
# DATA uEjG/b2Gv8Ws7UWqdrUY7grgI7UCfJf7ShOaNHXT8fkK57Ecnx4amcTo4yckG1pDKR7+HYI7wVfSAZ6H1F1udT+kKjl8FXNHDEsd
# DATA Jpgdot6I1kDxNFTRnlpeQphL98vleJXWcL0dUjbyWvRLugqUogB7sGeHjMi04T476kDPhuTCK1Xvc/QntkpkX7lrmOA56ZKMQbrl
# DATA rIT+pmhXTvnWIom9zhGzBNZEzPOlPxuo49iTLCIpG+IoLQ0JIdzIHicd4dFzeRpD1k73HeqqPuB9hJuDVEHbfc4f6PMQ7rApjpe2
# DATA QHUoH3h7d74D9f/IhSok+R+Acv0OmGIQlV/8o6FirKoEYk6yMnBnII4iaxrQcaKBmkIy6+yKWAPnFnRNIELt6aJ0g8hskt46yPtd
# DATA zKdmTZB8qetdxAcLc10SwJH3uw8oU1DeHGbd1qjzIGuO+nacFDICTlkyqYahVg5LX9XcyhR+/hfCEBsHQGbin6CFlWaWFBlovSdh
# DATA /Pnv8N5hqeUxzfcTy4yoBqsODRGr8Dqc3WG6un4FdYO0TjL+J0hOizvssunuXC3IDuhl49GwhUASvBOURgL4Wo0lgyhCOP/GNoNo
# DATA gsc9DPHlPErd1lk2zBPM5Jq0jkaIY97vUQJZ8hO9LmAtHITOaCu6IW2piTnYGPqmbkz1Xe2sddq1r1Lzgp9zWEi18LvC9/B6P9zE
# DATA BllnMdF6df8gFC5xxPc0ql+V1txzaS2EEQOtnUW6RFqhGbUHHoKy+hQKAh31wreBPl1z47dpXEYexQN3nir0pLSenE+MJkTZHO7u
# DATA TDM5uL0g71R/ZuV1IWf7mDjaZ3Q6kavVbu5K50fcBh6Tn4qjyFeoZniijTxioHhSQG/Z0sbi++ekc2O1JdHip44iwvWEMYsVs4sK
# DATA aJE6eYEcKVxZXESxLk8uN+3mXHAkB7nfYlc4dTL5i0RQbRmXSYCGOr0qObvq6RVsL5DnHzCIUr/b1qhNtJ0W/Dt1lhN2VEhBpp7U
# DATA Dv+ACuUXP1EdqAayJUffK35CtSou1Ob8yoxSITV5EXZzL9VzjvY0QzllVNyaUwp5TeQNTWOuV4RBHdD8CPlHrK7OPxvOtVM8F0rV
# DATA YNFSxRN5PTBNay/6QvLDnBM+ttkmoyR0lGshp1WfIzpRbWPNbpO/CcFYOGxesbJ0hqNG4ZRpL2WFRK3PltuyPwhVPsrN2C/jYq8q
# DATA QZIKt8Rv/Pm6iBAcDnIOydddS91z0m5Q/iW4GwjHOyupIA0rkLNrsAbEhKTVx2rtUPWP4pBtbTqnG+xImLlK0kQwBaXemdCkYLEC
# DATA ndSvYcS/JdMHG40eKzfVJGSfnoTaKJUQ1N28+nDPIQRQ1CdbadV2wQD+QknAPh3m2+jWcV/HN48pQzOljnbY5agyZcsM3xKDVYc5
# DATA WFLF+tAnGQNtM4z2+NTWCdkzSaTV6pprjFcFZ5HO+XssPj8IcNiCmTsBVtPUY3dy2DltkQ91MYNldU+KexKiqkQsidP370vMOmIb
# DATA tnrJWJQz6rolout6CSiCbveZc/f4y+3GR/Fh5Gf24IojpnDbuZFL8o+RvV5xeOS47vm+FT1knRANALBK/nduQ6ybNu0rLfiduzc3
# DATA mju767sbOh5mc2OHTqwQUYIHwhtWOmPGRUr2IuI6Y3k4b5ObCjg1WuKA8ilzKO0Hxz6tbVS++dKKE5NwmdNOjmDVblQYq/ryuIFR
# DATA vtcCiUc3JFYJJ9Kzx0ivFCiMjsaz7SDh1LFaPzr4Bs3AXyZL/ddff91IxHqW7QDx7YxRJAQ5OHvQ6Y/zZPP2+jsblWScc2IE9Ad8
# DATA mFnponsj0f3BYRkgGqZVIyPdJT8e90et5EewJfBip4V8SHHhwwymdpxR9HmHUIswe1dbpFgKyxgPTLi5BCMyCah4J4/cCffdM6rk
# DATA M7ekrR10J5Mk6fklQHWR0lewmNKzogWicpVAZtM+tN1Wr8nAkqhXbgo3X+KhVXiWMeb/8KRDaeAtV07BHBGC0G7gllaKA/lhqSib
# DATA XCW9sNUKLD2YXBPKg0qHvMIxxF1gkZqHHcRpozV92Bq2jT4Bbb/FKmFWq1OwiQxnWrmA8fhncsGwFT5/YOsoR4o9VkbehLi0pyB8
# DATA fsqeMZ6WiPxEjHr8lwU+hZ7FVyZbIWE5EHIxpDigw5zsGYlw/hHCYn10/7UINJztPe84l7BqEfv17PkXbMVGJRRw1GRI+jQyFSKw
# DATA oOBNESSxoT3gwGTK966XSh4Wjl7eu+OPealfLr1Vv1/jP8vnyxUO9uOv5xm0cv9kZ6RPyHwRHyqbmcLxqb3VNAN1t1sw1uAL8Td0
# DATA r4hwUvzvXnJ2/GrK8xoU2cxjz5Tr9BvhvgW7hJzW2IAvHjMJ0Fzgdkvo0QBy/KBEoGCOW3oNriSMg9pb2k8uJWvlvfqax6ZhxcGs
# DATA 4JngN1PH9xvxikAx+zFtYVluiTfSI0O90eesTZKBo+/HNAvkddbbI6X4d00xYEv9lA+T44X8uSj2n3FAOmt81c4yWNC5e3zsN1IY
# DATA rsCm94G7DSPfqCw7flF5vm5/UQlaMNYkf59ahSyfFco9YPdQKJlTp2ATwTvXtbN35rcizpJTToAJCnZt7gi/Z/whtKum0w2vfTL8
# DATA wdQ4hbTk6n/qH1x/5sykXGCQdl+DpfCr8tExeUGtxZi/LflWux3hNKhnegasQuGQLD/kYJfGWrqAX4rj3cCx2v9IOsRPODbTo0+B
# DATA Aeepjif0KRfnVsD+UoIO5/jhkx1mrxCq2D08zku2fQsnxk5rwBNxQc2gkXe30aR2emq2/NNiv9OVwnPdy4JZDubzv8H88BRo79c/
# DATA UGDhb4NIjm+IJH1K//3J8yfC41x0LgcD8qrY42Qn4pveaJiek+NeYPOWHeFEsuP+4wrN9pPfemNbO65wt8k3wdz8dxjSbym48vGL
# DATA X774r0K81fyokIao1u2PHNcCFQjXgK7TP6Ed+ynU9DRko77UMS8C8NIoiBoTF/utLQkYtMBlhVFYXVH6Z66K1M5rS29cVbNyeML7
# DATA htph/zq2u90nZLX75LVCcKr74az8szPigk0R1WY/o5uPnBHpgTWGIr29uFhMUc5r3XehECXekU5cXdR1Yz8KS8DKSNLcr9iUT1zS
# DATA Zugs/9WK0vVZbDUvX8s++zjQYwakS6kytW5LZQaQsfNzZ/jUsUogHeXZBjr5bhGaZLmsrf/EnyErhk7TNQQ9+jA7y0t7l6QeaWLf
# DATA /qSWPRqhKng++7Ly5bPV7571QgvSWHs9cDeb27g+x8URqo7jgXa6p0rvfc6mEXJDZesfeoSxMr8e8XULOq89lBXJx1TvNBGO/Tmt
# DATA AR1IzdyoVE0cduML2bhD+a9y7G7Rrkauf605F1yaP1UopYxB7c6q8ldmPp2Ks9Jyigc+j9i43c8F/nwRyw8tqAbbLbTxElZLdJGn
# DATA uMDoztIq2VZf28HFeMbwYJ2VNNoc21MrvvPd08eNlr/bk2BOAPBQGNRifMCL5svxOPuuzgXQD3HFROy5WjvLBviHKKosT0HDUOHN
# DATA nlYUlZdocdQOv9IIHha54hT4B/xKOcl/TWY1vNwJmSLBWCmYs9+hMw6Fi5oQ8RefqqvdxkiwmMGIE0yca1OHv6FmZc8c8H0auwGt
# DATA iB8tKR4ExbgBKDar8pU2SxTd9g67XbRXsqOjjBSE0PmS0hzOIlfzjEhXPG1Mxfoe/PF7NR7i87QPa+HqG9nicdFwCbQa11Z3jwfI
# DATA z5046zAEiQsFMUhOvTjWUiR63yXoUtxDBHCmk4tw7zp9Y7WpyVqgUTPjUNrU3sBVTEWYxoNNGw0SUQqJ9wXEDlKRfMURKbjZTLST
# DATA RKpJyE0M1MOCEQ7PnSJY7v6K+lINM9j/HWRAcfN6KyrZM1REqSzGX9Fi7C3t14YarYieVJc1flFdlbGXw2qL0JDg1+h4yEDi6u8f
# DATA Cxx6u0OPYU0xGQBiggOP8ogc5VrtNj0Bhiw76nyYRq2Tz/+t8OTiYf857H5kTH9GsVqwPl9yFKjSUCV8gp7hQaEjQgFoWI7AtD4m
# DATA D8pf2jLTp9bCyDrsyQRiJBf95ReoDfqDUnow7nQxkQYZESybz+5JJxcSgjghaELoE1wdujhRcgDt4oGvh4N+l03ceGMqXsGqb4j5
# DATA ULMe7g8GJhYbFOYV6EGPEIKzi8E7UGGPEh/o+DGEK4YLsRaO0Ib4x3GeX7oUC3j0uS+TgALvUEtcqovwpkEJU9Tvp6+9pmKT9Ra1
# DATA b5kY1bXvD63twE5ZZim7i2HFJMnvx/osqUCgLMNc2fWIkyl/5sbNkmKcbwpLHc5sgepd7LsFN6De4pPDToeh8opyFV69UcJQPFFT
# DATA 1jK8I5zC/5PdEHrtCudcmxyHRB1Vyc07O7vrd25sNHd/sLWBy4rUDE4IETLG6e0z2P7hSdYed7NhOvG1hvy/0kG/352x9YQKMyfs
# DATA zKeiz41GUlSFpkHlgg5YMw/zIbpRbAl+WYeQTyG3pTZ+2blsZZ5Qj/AtXruayTGxtY/ZgPcF4dQ9Bbb0mYQHO95T0y9fhrWlY3E5
# DATA Sa+HtpFQ6+oEj7KZTDvTPik2o2r/dW0Ndl20QnpQtzLfEE8ZoS7eHu7qK9vZxEZ/ZvGX+IWjLcMHc6vKZjOe38QYz6dxTBoyM38p
# DATA MfozmOsppHsW+Z9ByFkUO+y2WBZzWpxKGmBG9Xc2Qac8sfIidoZeISCcONsyfY6eOBKLAjO0oihC27wx7f4O1yYCXHFdbfCvRCom
# DATA 4+DXiutByx8D811wx3u7/tydxnpC9CZ2+U/cQApXOCYp18Yy1fFTSOgayoEjNO81WBteSWzdaGOPhHlW/ZX39UujQmzYBazMUxG+
# DATA 2/JBJng7RFcPDI/2l7tY7B6UEt6gsOAWE3pGOjH6zoK6/CNf8MWW5u49udP0fqb5naJ+r02q+u+1SXVN/1iFF9feaB3sO0/U38vs
# DATA J6cbi5MZRvWYCvMZBkY8Ti52Pzwl8v+YHSN+hngoyhXA4Kl/FkRI7BUsADLCZlh26MS59pSoJ8sYvaPV/3Xfb5R4CfbcFI2T7EE3
# DATA 04sO6EQnKP03fMyaNVJMGVUWZ4hCB6+60rOoaF94wqPCbsmpxVLyZ8W9q3eM51X0KEyUL9ZMLT5pwhWUroZEoZ9BUEehJcQC4iVB
# DATA M+aLb7ttMvrjtcku/3F18rfioH9fxTZTt1DI9QDAdTKeUJ8dCWdVYVl+wLQf9RUP9ip4it9y/GvQvIlpDWCVTcc9SCT3SnfAjr7B
# DATA G0XrM8gRLGbIqcN9ALLzb+l6UNcHnSvRvxpM6mrVDvAJoYQKV9h0H31l7NxKeUQh7U58EECYG5yPB5JmJOYwiI6EZkviL8/biYBJ
# DATA KIJTv8t9yLU5PfEKI2X+iM47aGUrvHLjWuzQ5IidnBUOVLJK8lD2iz4JfKVdY4OekcMAoFKU2F4rrjK78GUEgHWeCfqGA2jIqUuY
# DATA pS9tzfYUs7XtpL53iTtmqC7wDJfMYIXqkl0pDL+0/NaD6COdfbXYkGDiJ0IMIDwRUsWMABwXG0j5M3iWEfZ0EBdJMfOz7R8nVd3B
# DATA v5O8AU/4Hp6yAOIv9gSLGyLhBCESRL0O6D7tjIqOpJg/mi7I0PRT/LJHYp5YC6rDi7JQBudI4Fqwgepzx83Gtw5bqoNozTDIgztl
# DATA WfrpgbH088/5SdMs8/4TTb0Yaq5wdzioOsYtnSbKdUifbUMv9B+3M/CEruOmhNlcHonS0eYq5pU3m8P/ENsnu9TG9Ca3cI487Svd
# DATA 62mrBxx4O0G1h5U3Tpz2uRF0XcRk5vivciO3XcNjnPucHoMXQiZXu0Z+AQOBydsv4sRmMdr86CIY5n/GkysadwVYJky3a4s1F5Ta
# DATA nQW2VouIsuv5E/KyZQw19jSeQjKnzxqfKi2fYAWhM57FmMS49yAHt+1y57uZeVey42y77zC+qpYLeKcjUDI52AsuBApxvgZv9j6J
# DATA dSJmY+Zlc3RE+Nn+d2TgiADmA92hszSJUT7lAKAw4TOsPmtiIFeTyZMK5CpJsAsSqwuF3rtIY/yPAzPWM/Dh2IY+EKo9Fz9FDoMf
# DATA tcc8N/eGA/ClGhNjWgSRFB55LjOLg1WlDN+9b8CTFK8+f9BmEE2nQ+hoViIxmz4AlY8QZIY+CyXIAh34LjscBJnOQToDRCKQqFzO
# DATA xKWjwaAjw516PNWy2q7H+0XMVbgR5wsd/V81bLR4z3DYqCi3W7QfuhlaivsPe5iysdca5Cf9UWj8tjGf0wf97vhUXTfGnWp0NkAV
# DATA U3rQ6bXJXMadrtv5BtHQz+tUT9yhCdP2UqHrTG/Np8gRvpQuLnE9besu+dEOuFSO9mTd26K2Ro7/mLhkIxoG74mJfpA6D28eQmNO
# DATA ctmi0hpN9E/VlPsdieEK8q+ydWUpTFL+pa7B5pizgKogKOVLOcy6WSvPJGd1fWGm46UHLvtmsrYUaBq1bN2DjTvsHGqHUDjD/QcZ
# DATA 55GEjc2Ke+mC7wY6PfPMGxMTuUY/dfSatFku7pWKN+MIMx1bJh860WWu7gs/u5yUlirl5FJSWkuqIvjB83Iw0WRLKdnBlTNjOP2w
# DATA zWAIqXi6VMxgtGOK8pMJPI0WXFclB9t51DomRFKpoza0wJ3rqcfcKgxl9GjiZFbweT0EUpbKgq6a3TB7HRcKEVPTElmfpa7LUFcZ
# DATA qqiWHgSPy2/Ri7fqrdP21bWPWsPTq2vwkO6JYw+UycyOQh7VIPlGX1SxsFaDl/76jwcMRFwylbvZcM1zO/VfKT0+ORzWOn2TR2qR
# DATA vbr0r3CvybXRFAB1482p2SndtBkooVQ0/A0b85EwkLi0GLrboQvbguczc248zrQPGv1RHQz7j868n1UW6oe2g5rl3ha6uhkPN3Z6
# DATA mwS70aCJze1Vgw4WFI06nyNG3AHH8mx3MGWo7qjrBhm+XcTWaf4dwfgYKgQtxYZTEnW50purbaS5KHxF/7pmMbtYpA+xjlWivY2W
# DATA 9JrCewo4GqeXTt8m9qGxRWoeMWbowD9YBuXMLjKJckxaOTro+Tdg7kMaMKdkYqflt1xPFtBB3iiVnaTTTQuONrxp3XrtTB1Nk8+7
# DATA +DvdvrqqDfqH5ritDgiSiGF7rUYClJGLhHJPd4DXSgTdEz3PRpGrexJ5Z09hHLJBroThhwKOYfz6H1XNfpVZ8jNWWUeUqwi8wh1U
# DATA YTyLXC60Q9k7zPcD9Meu2HW7Lm0As0SnYGJiH+pSqWZMDDUfdHo9tEdHt5SQdjOtDmGXC36Om6tgkBLntRfDb1A9259ntPrNfHGx
# DATA 9hr7sfBQsDAeHj9TYMf2m0Jo5VJxbK/tHqKeltUVKMMAcYUxw4OKnV53Zt/ouQl94LHbV/wk1OJRy/WIw/pcG6aw1XJkF118J00/
# DATA Mtw/P8pqzp1zxL5sTK+djImWRrONnuDdSEY8yQrou9oaD1r+kAvfivvlCrdkcxEw1hq7I9SUHid34sDjXkfKelv23UMj9ZmykZCm
# DATA RO0MFSHu7Y54AjNvSf2NeS67oO7OyiZvDbjLhcOqS9cnIVM6R3zFXNs11gFnYi+0L72+UO+7dIztNegPjylRidlfNZbCXFCX6Vtd
# DATA 192JCOrqZTl0e/ePyIWOB4d8Vgxa2QlsoF5F3OSVUI7Ez5mYUjiMSsCFhMxU6qCjcEYcAUF5Si6Vj4HvYyWEyyCWwkFVAs4mZNbc
# DATA 9lzvBIrZ/5JaJF6qKOqVZ8jbF9rTYJZGRf4NcLpUDb7Pq3r+powlDJIatjqwIve42fe5VcJSFtdXF0/G9tFW2ewxa9t/ZUfjetzV
# DATA 9TF9x1MAH1bEOYmMS+ot7xTP3UBBGNsGYO1l5NtYNAKTnq6KMdTEVFJTrTEx48jit24awcUy32pdMBJVu0rVRVMSmM4TB+/6YvC+
# DATA hZjyLRU2GdeaRlELxAOeYQu+A1SC1HPguBD6AncuwPKI+llovKBut+S59wReDjNh9dE9J4hhffFLjGRTyeQNxiy/sVCYjMFHNlsR
# DATA moLnWFK/ECapbUqn5C7fpZ8moTAiTAODeqtIOU5qx+aCcQ731cFZkrWG3Q7xWEKLc76js1bbqq5PaI8DkOFbI0Fw7EDlndMMvjpF
# DATA 7jg/abX7D1282VoIs+D6jS7+R3qNLs7wGdV9/p/SZXSOPacHIE6jZhE8n9HFmMeoC0tqQ5OIC6l7GmoqQNitqx6B3XXhDWJuWvUA
# DATA usGIFfZBEp/kfg9ksK6f4SG2NRxtgfrQ7Y+pr7hHvPxh/QkTYELxxovag1RipxUr14GKS9FEGeNRJCD337WfoBVU/Y2Tq+1X/Oxi
# DATA u0KP76WRXoSgRwzdLsMQSQxl+S5OAXhQF6LrFBs8xTskRBKyi9qPTWFTQazWPydwhFzveAkqAlgMIOZqBngorhtSFNWJt843FiZO
# DATA MXzKFCAINwLwqTsAn/erR+EhHPYu6glBFHpqCQ9PxBLYjQQXNhVL9OY3Fi3jNVcyJ61IKW3BVnBNMV7Z9NVP/BzDaNKeUZfo5CmM
# DATA ppfKHzIld4jnUa6c+KaQtOsE/sV54+D++wKe/l7Fz33DPJgHpEmPDFKuk/TD9xjutbNHFc0JZmQabGmE6pmwObFsOG8m1y5hDhz6
# DATA zxTHcAMbRS7fz178XOWA/S2PFR646WvJBQeNNxGUHJU7o+72spKodBT1JEyZIRnqcBKw5ClbVJb6V5eWJoUD91A7oE9KJUoo3t6U
# DATA 2KDelYS9KRqBA3454kcczalRUempilNN2BEvtORavwE12U4TapvOdk05EtcTqXAyzZXC5kSb6l4ygHR8L1mZQAk/HdjdhpMqYybN
# DATA Uw5cMbMGeVFaloC6IQqWkaIec+RDe6mOn5O/eCs40WIF3pSGl9/QJBmkM+Tm8wRpTYLpvc6UVMpo5K0hKhspZyqjuVOlVl04+7Vk
# DATA gxKIIbMAn+UE+k6eYN22QFoPELCDGhGOgjy6R7U4zHrIb83ybrfPQpwPFQTtb0Xi8qUtn1dViP/loEQI9T+/f77mpb41/6S4178V
# DATA YizpvzboH9htTtp0J/GVfcLi1brnziIEqBRTcnhv5IEIWWyLDVNAGg2GMXCHxSqtdicn6bdkYdtbuk1NUATTXnG7uJltNHttL4ib
# DATA F6yYrogNQfjJ2SYErfL33EAvZHnQNIkbFeWKlAmu+H8JM4QTxKnnhS6hYjL/5JHvQGp7YVBwK/7EJLYv4pd/qbUu1NUmnqWS/JAb
# DATA oD/8kEGrXWXh/OaTmlSBGj6D4BTVCEpJRx2oOyA9SBfTAl9+K+t9QjPHsErPCpN8FXJM1aq55goQUPHBvjZzywPhS+ecF74Mmnxn
# DATA +tBWFb9hPFolNRmLycCaQj/TOFFfR2XJjy0gag5cKfuKvunJyp0pJmheB2z2aWKpAGdPcUSVwrgacUje+XI5y3gL4DLUUdSvbXTc
# DATA uE5JKYLCwdpVY8oJU9f1gD+3oY1R6PyYzvMvrMAZSQDhaUNJN+n0mFtovrfxg8gx+B/xhp+yqhlz23KTIEba9TiagXOCCjptCSyA
# DATA zQZZVDvgA2Vnsn8y09C6IiseTIDnpiyYt44rQD3RTndGGGS3ZP57L91sAxPmVuzI33U4MlzHPnH9o2HLQgrY259MyX5dd+94lOw7
# DATA W/0hh90M4A8DwETu71t3twkiegX+l7p+rlSB3ITQhV4O5+xUO0vFr0RxZHVcpCouuAEjjKSp9kSMApTY7OafdH8KKPuFbkHL30TQ
# DATA UYr9TTwk9jBeai5Iw0LwdCFGqSd0MDusfRhjUFcxbxgRi9H7EH+elw7nm8ny7Imru8SvHAf5In8M1w9jUgzMNhWOrRQjpwzvFWw3
# DATA fBywy6UpDqDllwXe8mhxBMQw7F3si2mohoG70ssiVUZx0L4jnMr/KP/fl4Ud1ZlaXAY3zLnN+tgv0cNAmwn/6fmvK4lgrEXVng68
# DATA 03cAHSi+y3TQXaetIvw9I3L1tWdlwfkqUe1z4vVZLuDadb3qlDePrS8tWRW+1/SusE8EAeiSx+lYf27ZhYKtoth4xuQzXam/xGGc
# DATA CWh6geMfv/wZ5nvqTjd+K1N4VUcRMeyPgBFiv0U4ZHVVxR784IBl+INNrhZnRgKGvJAPJsV171nMCNFIFMaRWZFPixmWckx/E+JZ
# DATA Rw5LFBxzZuTyHtm+a1Z4TCNF0odOMg3UI5gxFZTcjzZoIzZFakd1ll4IEtXYBn9EJ3rERDbe6f0LDFDZ73Dh1IDYLUPWuWK8NHR/
# DATA 1O2sVlw4Iag4prgi8618ecG5P790CR5VkkuXdA2TMKV6xTmODoIWfF2Cvg665Od/AlcIsxz4VxP3m8uq5oZLVWXRNtzHk1VST5T1
# DATA M88fcsJxRt/La4xddpI9Kq2ulBd0UgTiu2J4fd4XsMW37u7svrO9sdPcWt/Z+eDu9k3S/HNDXvSEVfjezsY2BVFYt6V+efNt95Vf
# DATA iwcueGTds/XFRfWjfq66MfkrQ73bB/Ura6sri8W1f3/77p3d5sadm82bd2+vb2L4fnoyGg1yqBu3mlmRdGv9zsYtU0y/8avcufd2
# DATA c+ve27c2b5jCDoc1HnbzkrOqZuXxaO1dq6OU9e4HmzehZ+tv39qA3m18f/3eLVwaYD/GWTiQ2xu725s3zFy32qcdcjJRL3DFoiu7
# DATA slYOavtg4+137959TzZE892N9ZtUbXRfiKYeDipGLspm1iy0e0R5w4Xc86A1GmXDHgXg/RAnfpjVCJ46w5Nfpqi5Ru3Sa6nL0Km8
# DATA kfJ5hXqB1sjabY+MSvfwk/GBKS+J/Zr1JCAwqrKjbus4b1CVUxLbUv2XGwSwCjWE5OoyvbKJA34ixIAQIJAW8ARTxOdBpjzz+IeS
# DATA luWVGwBJiZEU/KufKwl/v5reH97vIe7rqxfy9yPAUq3wuI7uPZImSpSi5oaV7FI2JDsCteMfbGMUls6x6QxaZ2jRhsGhGaKGf6NV
# DATA K8+urtUOrq6JlU1Ni8KD4kgjx4M6khVO6qab9sOyC58j7/Y+FIZBPLRaN7LhaCs7xZPzo4ejrfEB0O33BKoeemK9xp/wBn/5SLrs
# DATA Dvs+rjt7wTpGh5J5UUl2zwb8Z7Aq9sR+jio/cYAk8GKVe/ExZRZglaBBlnuMUDIIGfsJeRr/5PkzUlaz3pYgnJ7FE57Kzjx6VTM2
# DATA jXPeb5P7PdOhRnouiK6wp1+FPbyzcev7O7sb67ea7+7ubu3Ql7Ckb6ytrS5QVes3bkN967vvwtN08UFruNjtHCxqSXaxdXiaVR9m
# DATA B8N+f5Tah4JkMDTGgADWLrlhqoiEhitRzQ7hn2GapguwEfaS6k4SaWI47i1SbbW8f/hhsn8dDX+MYYIPgKw1XnutBJd0sojCwGIv
# DATA Gy2Oe51H+qS9wnacoyT933I85a++9pp8+GryUQL3yyCpbvwYhket7NX28e1rr6VWQ9T506Rand1BUVgvwP/PHmWHyaL4ZBFvRY6O
# DATA tfwkofJJ9RixPbPTPkgHR0fX0wWYin17FnF6m5QbvOSjyWjV2rDkeTCjo5mzLkiGQbSG/3prio+H/dTg2iDMBcPayLdBs/I89JsO
# DATA WlXTL78DCI+SehGkFrK+IAtInPD9lrw40G3jMQrbMUdn3NTVpWVNBhWumdR/+iFWT34IS/3Xr1ypJNQVNx/6aTZqIX4djFh9x/4K
# DATA anwnrRxupWGpj/pbIFkZ4weTeKs+Rt8GBB9+BaRFkqKxEE+DXUS7PyytrMw7aNEKoInssTd+eDBjBg5PoMkSDV5ZKh+2OiPeAsRP
# DATA lVQoa+c0649HjZUl6RjeaXYgppMWmyAygFm4TaBFrOAC2t5udUHOtDTLVIn2o8RbUnTNqgJWOFs4z14bWfcIHYO7VI4aipG0ggZj
# DATA RV3jJZaOoieFXLzV8Zv0RAPvwNXTOUIpIpuSbJBgQaBkvogOAYcnUEFtAFeUVtCbWoKThF1dSr7nlPHcjL7XSJZXl5deX5n7KNn+
# DATA RuFlxDtrp2ogwHSwLqVGQQWL1RvjwCJ6+Kx1JFydSiBexf+9vfHO5p3kxsb27ub3N2+s727Q09qlt+hfYPeDd2lFNUns446zfthM
# DATA MODfhMMJBiPqNsvSp2xRjwZKhYGePHAR1MQzKc+7ta2N200cdnPUB85/m/4uYSdAOiiXa+3OcZarKaBeE2+LX8KljI4JgtDTlJdw
# DATA q5EHABJ5azrLTg01gQ4jfjf5iOt7f2N78/s/aP7NlaU3gNTDlMEmv/EuCDXOlyBqdE7Hp1Yacfx299aOhALhnw+WmysS5dJqw57D
# DATA TYzEoAa3Vn+EfrslvF+EPjB1OUEzMBMIJINB8e/pytw4KWGYUSWAH+/VPajUUczLBjEuhBNQ0wjj66FDUb9XKqXLK6/XluD/Laea
# DATA PTfkDGagtIIgHI9KteWK7lbV7zKmBW/lwCA+LHCWwU6oaX04bA2a3KMSfMGGiGzYVESjoaVGrBM4svGwSINh7hhnr/EnSAcHWTak
# DATA bXbQ6bWGsAv6w1PhsvV+w2tHbdziZtz0Howu+zF6Bjs4f+hZgXFwP1OJmWzIXtguVSYXlLjjk7Rc2JoaQp7hrdAtHaXvbOwCEcST
# DATA uLhcW0ap512YpnpyrmZrgs9u6KWtJ4dddJZC8Qj+D7NXksxRLk+byZWlJSSGHdJ+cxeACD8oXVleUZaK8t7yPu7RtaWl6bPFlwkj
# DATA EDninRY3RXC4uyNSgy1BbKIjpS9CGPEqzx2fSvcmosOAWzTvZtmgVFsxkUBuQV5Ql7zZyeBlNT8mnP4/JBaC8NecWBilFIzS272x
# DATA Rc5NyLfXfgRsLKEcAWGqcJPlsmRu+aOg+iOR/UzlbgkpLto2/p1TdyG7QuxulQ06ihNRIgQaFEtGoZN30IML2hRfqUt4voQNaI4O
# DATA B7T7yWlM+I1mt98foDsYx/9VEmRsmmjewevXCQqcpZwbdfNmq90eZnnODikpShr12VIL0NWEDFJNVDj2D/tdE06nBxTPOuNqEXRh
# DATA R4iODJa5afl2Flukt8oRxX3iaiXnsU8myvk68GixrFgqsO1nxEp85d+u3zgmK2dKldYY+rFERHupruRYnELYfEfpXh2uBeepwx4G
# DATA 84CihjPFOj7W2TbWIXS7JMzikblI6gVTQ33R+6RL2H0oN8uBOUo5iRA9PpcGJtdRJMXLTx6QZ6vdARVjypzBBWrW3/D1M2dDrMHW
# DATA aj21/03enBqSAJCSU6v88bhFGusjEGCVUf01fINXjyHg5eT8XAmuayvL15OJ9nyA4ngq+Zu/v5T88NzuyATae6tUZ8/X8luvxSpC
# DATA NQJz6XywaX60kGYfecf4H24Nw4jAubm2NCULCklXEtT6TOvgHieU3uQpZiF0UgFJ6OtnwmHzsVD3rHUkWuPRSX/YGZ1Z808sre7V
# DATA 2toq226OUjO7+lCklsSi52KIa8M7ASZvwdow6qRdW/J3jF2Kjl1BEeFvSLuckyrDVlGsra1dX4AFWpjReqw5p36aBzPewrbPzZ6c
# DATA UJV9NuEkf5/8cPF+7WHW7VYJ4InVVyBsdbtZ7zhbdMG2X1M9ZTM4EOZzV38iPXCO59kgIwXxIpyWTs8q0MlbBxjHwIIb9NR6OULG
# DATA jbwTXxsPO0ljbWmNX8r50ANYtPb96tK1RJk8zvWWmbw2zH48zlDfMOzQucCZN2dDzFuyLS4n7q44D8kMzSBQNn1x5QlJBbUV+XdV
# DATA 1gGKDDNyoD0B4gqc6oeZHuSMDQIn2Nsg534HCnaAv9TYC1vgjtzMULMrY5v+W1820RJQ8PVg2HkAr91vZ0wPrtTKzPnATbY4zoeL
# DATA MH3DjBmIxZPRaZffwyr3Kf7GfJIhA9kkyHrYNcki/KdmfdBuN09ApoFJ/ZvqDZaTq6i6rt5lCxbwG3mvc3SUtLoPW2d58NU2Qi8O
# DATA s2F1q9/tHJ6hurFzOJKYoOrDk6xXPRz281yeONXoXfvDv08WH+EEoN/9on2qDrsdhP0A8at50G+fsa5iyRyM4+HgsMnKAxbYYNcv
# DATA 5d57FCGmvUdemv6CgzKNXaMuErsWP3wwivv3a6W3XrEICF1E7ax3hhGT1+Pn1Tvd+J9FPuNyPPF0LiywnXJz6/2rzTsbux/c3X4P
# DATA bzDdxWZn8OBqM0NzaJ7ahW/cvfP9zXfQFkxtp23YneQnmh4MO20G0st6RHygijV4IWyw9RQTphPbbFfR7A8oYdW57a3Xy0boxVLj
# DATA umvHcFRgxUlzqSpKe61ROpGqNFbPuesCh2WrMhr4ZBk/cJNU0XiF+1euorY9HrNMYf/bFeVia0dKzOEMKkOxfDNtjGT1ll0ZC9BW
# DATA VaEA+o3ZhM2tB1frnA+NIxOU+ecZJzambNOSd0VSBmgHafYV87w2oQeRbYI+o9IRK8wVVdkctKBe7oXf7nsYU/2BcvBU37Oy1d4R
# DATA kXyxpVhp3HiyBTnVkvwg3zGnvL09NSiRwaG0/zfl26vmW9zLkaKPkJdsdXkE7jtK2UzvYk1645vt4Wlvbx78chqrWOY7cIqdecwq
# DATA fMy4bvzrT6hdTyEQ4hyYBwwfZofJsVo6+jM6MyrAh7JcO7Ok0kpJgctJ2kQNQrgJOcHU7GLR6AQ5Y88ofwfPeFXOz7PZwqqtvSoI
# DATA Qn+qo2qLYPZiGS10RsKijBZ4ar4Lt+HZ4GtOq7IVaGf5LsfkRUYktsjPlSffrsOTfTy5h+fZUhEh+FBBpIi4tj8lHRQaz1/8VDCj
# DATA CFVqltcrCI4tdAL14Xk1XS8XJLxWH0a9+qxa2YWRJEbLdVEVcMij/soSMU1NUNWkuJVUbqSU25r4UT7Rnnu30UVuJDEphnlvTdyd
# DATA O3XRLZKf5YejEBtZHgdXSMTbkksWulaaBij5OAWWh7nHVRoKKR14vqLziReDC/vjPpHv+xSbdr9Wu3y/pqQ3Ib3k2kQapNFQwdYj
# DATA lVxKY/ri0JtKuqPcqcrTjhefIFkJSVqkRx86hFNqNz9XsHYfVyA+dpKi4Cjp/ipmwNrWoQeYNZt4BDBCMaDccTV6cGRDJuR8QihB
# DATA qh+5hVRIyy5vYr7GHaVBcS5B9RwWcSn8Sl2zRV8fP2xOryA8k6o8QliNaNvryr+XLEWS/fp9MB8GvYMK4jN7gbP+e9OfwrA5dZ3G
# DATA eCOenj0zsehei+a05Yquecpn9oxaX/pDDWtQG5J9x/U6TdmWhpBG50zdC44QoD4xMkDQfoynJtQNNax6soSOIdZA4clkwfFjjjD1
# DATA 4vus2plxrYeOjfrEov9/hJlaiOzbeGPRHcWcFOZnhm31mNT9ZCsiVShwUZ+wZYlQ/gh0Rd3kMZIVpqvZM/c0Tqfq2ELRnRNbvXDQ
# DATA FU8aDKToshVxOl3Q0s5KeIU40xX/rlTAhAi3R0TXilcL2ccau+A6t4Ue9bQ1lrV1Om46oPYZC8Z1L6M2B494LJPjIx+K7JiLpds5
# DATA Phkp0aAi11UT1VsNiV8nVz14Tu56+N0i9gBjKdghjjAaVOFsdChudIv8VrCQZCqwA/3xaDAelVrD4zF6+dux24HXgMQMcQSd/KgN
# DATA xz3zNWKSDWCUWZPrFZsiKnbVn+JAsHzF8i72zb1W9btcfuPRAJN8z+DNzKlCG+xnLsfMBw1FJN1ddC9xUe1kTLRSaBX/DttTuWyk
# DATA zXzUhnHWUFE4KJUX9ALxHiiRnH3UwqBm5KKCXKvWVkkWE10a/obiPu/rwnROGWM8KJbboqGZhkD+rIkneDhGjSbEvkzuKIWfDAea
# DATA OuyjYhUFUkq1izQibXUZK1KunXJUoxThCClj40/ZYv/86XU1Mub6nJSXRpR92Bq2WT8kPVatm3fqwMOCkrnbcvWW87aXdgbkyvsj
# DATA +i/pJag4he+d9B/aw1F+fLq+PfqLJoL/QsrHLymzyVj5+rWzB+JSaT2kdGVQ/RixA3Nx/9O/HOgHrrRQPWdPXtFmkUFwVZZCwOu4
# DATA ZVvUS9vgd3s0jH1/ExcnhK3V/6qKKYyWr2AWKl3fywt2v0/obv4J+WP8A/J2Lz6JDkxpCubcykUdKtipYSdg2qd0w1pz7T1R5gMz
# DATA bMHMvMFbw9rTrHBjES0cQ+sQ6XQTvuUBrKTFM7q9XqXUpx+/+DkB9f7EV3D0Mtb2kbRYC2mJbqyxYgSwz5ObdJ1ZfZ7v0CbiUV9J
# DATA xHePpgGOIV+PqYXIheexiu5gLeRf0/Pz2g5ZnWri3DeZIIBXaeVaBRnUpXIQTeQHuduNSDRx0B4c+eGI660kq6soiNtEzEq/pfb7
# DATA Dx+8Vbrfvly+X7P/gdqEwsiAw5QQXBcmpXGTrtHz2jFsmgFyS+jJJXNVtMpVSgHNukN/eWWdNtAUlyUr1y6j55LCf1qpra7Wli8b
# DATA 5bzFu8TuJfH1dwip/Yl1tTjDFaaHNYKDqyM8gTlru0lLXrx9pfv6o+BEXk/urO/Knvsd7nNUCZCvFnMA8EuxZMR0Tdmekc4eAbPz
# DATA EK6VqkrJxDS6dyRDiJ/b4uGoDxOpL9A2fqGGAA+fuoqQpxpx/EKHTtzBouBQU5TV+lu85/RlaQ6Q8NT4ZzePnNU7aN+eIGw8abXQ
# DATA KTW3cKJEC00NRG0+sas62nqnl6NnaMppGuCKttEXNF6Kq9kvSFBSZDwSW/MchqObbDiaYS7aIOkPd4Rr8ZltLNJf+namsOjmVIPQ
# DATA RZKmyI+XqEYtE1VTsMf+/2xQmsLJFJoEHBMPe6c+pdC6J3h0qfgzvLE1gsZLYCFfT5zqLcKgbQ8qUwVjyyOkoBKA/SRwOMUmXWc8
# DATA ERlNiWBQYEwQGlJEMAe2fDzq4+zxHds/OkoLDM1ECpHj+4o8ReAK7alZgK8oGpGo4afIh2BE4k9smPjPyaUtElzoIf/E8IAloMVJ
# DATA Bl1JLk3Pl7W3X7Yie2jMeDngAOuh5DWfS4C4Nviw2tEA1ojGIv7dS/RD+yBHqlNqght2YoKIg7hWI+hY00ryXnbGLuMYOUC+P44z
# DATA o5nEXhoLbQ2bRBfuUsZVuhaYjFsMPxHkaSNb/xw22W/JzKBn8npSDE4eP1EMxqozW/Kct3KOSvlO+pjaGPW9UUmaQ6Y9WYfzU5+O
# DATA YMcGZs8u+eIX6B7LQTtnpAyBLga7KO6TwiTlCMjbSSmGDapN6RocTQeUpDq2pZGuLi0tsdn90VlDgyVRRB/7tFNpH52iAFrNe0xu
# DATA 99DCMrVAZwFIf5NAC5R3PYf/6qd8EughudpSuGWqXa9T+x1Xv7a2qp52egf9ca8tL67xm0v2J75vv45cjDv4d468rhgya3fJjlaM
# DATA B2Li/n0iO0MC5gz1dQPJ7MBLp33HVb/kJmplFB4yDzndfaUxo3O/Jm8iCivndA2WxzFp3TGTg+eEPOfV4JvyMVHE7KE6i/FtDjXq
# DATA ff1dDaUQI8ntsxfpqq0E1vGLrFhhlyJxiSah0ueU8ewpa1W+le6armmAmT2KOonlVpKIJ//8Rk5umMgGkzBxE5yFaTXqZC+RKC9+
# DATA kaxvbVac9XmGgBYMRPo4+Zth68xgLXwtuZckBIWQFiw00emnMAqIUJC4bc6AGZFJTcoBS7TW+9E5mPbiJzrEOdL/8GhdW5raW9NZ
# DATA KDhPxwoiHObcaLzhCzeeHhlnR7BAUmZHLP2ZJ7+WPP9nPz+S4zsmURy4U/VxrFkJuty7MpKZ2wfxVelSqFVMjgZCX3P95u3NOy5U
# DATA y3z0zqRciTD4Bs86QHXwIKqLIbKLsW66/eNj1kmcW77JqJ9g1GOUaQYKrvYcZIhHVXQDx0KrS4TYgo+oKDy6koqPNeoF+yo7OWW7
# DATA x9fjXhelw3zUHwyyNmlXuHnMFsp/BaBJhS7KKiWCgEi2bfTfSVDNuNs57YjDdK8v/T1P8/4R9mx5ae3aldevQodOWsO2eTCZTOYD
# DATA dQb5Qjk78dCFC2wIL5j1HjBcPIFkmyVdTDAy9kFa3o/qdyl4s7HnRLdJGFGdOMn4Zw/63fEpgvwLYGaVw53ZtR6d6Q2OJgPx5/VF
# DATA WOVFGMWiPCiouZ1huF3e7PcaNs5j+0A80XttwrOjTPCSOPYEDujo5CydOBCQjN85+6NJtBv8+vAkA9byPB3BDkPA5PTG7ZvVnXc3
# DATA bt0iJfh42E2qR/kORXfUFxfR77+LTDlO3fIi10FpMsgmAHNCvu5LpPATCzJt6pzRK0fDDgEzX2UOdDhqDrJhp9/ms5DbWJYhTQmA
# DATA JBEWaYDhfQw3mGoCYtmgEHkEUZviW0tjttWX36ghy/+Sm4w9O05OKb6jkV5ZXjk94NoUKh/M8e7f4jDv7d7AdTT7S/XQRG1YgK1T
# DATA mptnAQfHzU6OSvezpHovee21cwf6bpJU287Dm29PgsVcnbWWK0uTshOPlxfMNZ8YOTj1N2ortZVqqzvo9LK/4rD/eitbWmtdWVpZ
# DATA za61D9uHR1dbWfb62pW1lcPW6rVsObsC9OSNg1b72rVr2esHK0cHb7xxuLK6cnC1dXX1YGUZTWXzntuiiRVrjPU92ZTE+APHDv/i
# DATA Xxw3i6YVRt3ip0DLT7NT2DPVAUUU8bsMjuRIG5EwSIf7hb+9rsk/FKfjF4fTQhfG66+/zq+QuuFfS4UDKt4mBg24etglbNpqPkd/
# DATA BnjZ/Gm7xAINt0gglIIpdUgcEUV1QKLEj/51NO6hmO957trvmYErRj0s/pIialXMuv8icD6LfNpQLAU6RgWvEQX42lIFA2EnhSDM
# DATA ije0BQc2jrPz65fCPmmItpjYQA81f8cobA7/9Yx5xTQK0Zvv2aDEgbP+fpwWhGsU7l7mWhrnly7xt3uKj6G9Vxg2UI/FDESuwCmU
# DATA 3v5eUX3kDI847Y/zPnbuYixHsMLIfSxHj22cQXi5i3766SdphnDq0jj1SI8yNGK/Kte/GQ/2fVGFFAkf8Gq5hnhypWHjTeUrlT3q
# DATA jErDWv/Dt5bqy+Vy7ZBs4qWyVwJeFdEvh8pcmUVlllcijMWKy1jIDYG0B484pnvy0uEqgmMRSEOtNXM38RzSHrETLusj6wVnhd8W
# DATA nAp+W1+pLS/X3pCrMeAi3rl7c+Pte+/gwE7H3VEH7eoICrKEXIXsvPQahptjb4F81FmpqP5cHLcH09iKOBccnJEb2FVO6kIoe+TC
# DATA SP1f1K8Qeq8iM1LFSa0v4n/NM/HJXOR/bWuE1bjKvXVuVURJurxq/MRdOkDynAO1TKKSxE72pf7EteYGMdUb/2U5MWNmEQZEUUsY
# DATA WXXWye/tW+4glFHDOsWRPL9OITqSc8tEdmBSI8Vb6+V5WOGlGw4frTUxRrKXMVambA5gHtS2iEYip5Uk+AaE19z5qH+8mI8HuDoE
# DATA fh/rcki50R61iPOguK9YN4TsFXx92B9mOqtC7HNcR7fUfpy1IWUormFsH+0Hyi5fe0p3AYP0WO/LoRSk9u2+gnIJRkbAe8VLMurm
# DATA eFaLLngLuqiIctHb+nJtdRmIlyFdsf25MI3tjkGrTttpjEDEntWGDjGsAPmrtRfF744KEUWaTvpecu4uWuvsI3LBCh8+fKgqjOEr
# DATA YB/3IzERvpI1EogW3QeRXVcM6OqDhmlaatf4soR78m0ktjJ9nZ3aKshtFW7LSBp05CG97Ff4y6/az25FyYoiqa14EoWHEzzOuk1H
# DATA /IpJmaIL2qg70UQhbF2WhCWPznguHp2F3eWUWfVEGUvS/sNe1rZ6Su4UarHKcyoDxbHA5prvDbt5mBVoKmb9hcRCO8/nudPyFoUd
# DATA i8uD+4bHHjD30w6vU8EuAqTcQ0Bd3odj+LOG/1krlcteRFY0/7g6fFOlsHKE63DGa8PZNlxLBpu7FFRtg7XfjkGszEU22SDmlXLM
# DATA ZDMMPPXYcLHYu1BqWwrRFnCc4dz7kw2w060xjilWmcfKhc27ILzYfswWE0uvYeeF04k47AxFiMJTMnEi8jmpW1CKyRF2s8QZDPEs
# DATA /vUHu00nSQX+2N64ucl/UWYGO7cC/q1SJqRlckqSMO5zN38FlLu5ub1xY1f9CvJPVGIJJPChSWQDv5y8M27aJAV+QsJoE644lOOa
# DATA XmodN19erlLj1mN+WmhjjZ4J25lcanLzqNVD/8+XyZdnec9eKGeeshNfwMXSd7TS2aJUFGUUrSEaSXkIB4RyFRTkzFKptH1gh6lJ
# DATA tObOlYTgXRgg5qd2qXgJVSbal9BJyB1cUef2BpwsFIekq/RI0fjuzqzjyVRFJWnSM2jOkxoXl+RWYd10Uc714ASEuco8nXLZ+Gj/
# DATA il2+/ygu31+Rx+bH0QBTivGiDYEcYKLju5QX5ykB39trw9nOK0nraITXdqvb7T/0fZ2ks/1uG1n5h97qcg1lR0FRourKdpIVnB2o
# DATA ob4w92QHawOfcxj0K4j183DmXD7/v7XzHcyToHbOMYvWxJFgjmwseYRyMpZDuKPhBsjapb3SKR8H9FzEmE75udMfDw/tBzcz9Lim
# DATA c2k93f4glXS+FN4imSVvU3NwEshvVM08M9M5LUBT94j/MEsgv63Zx7M37Hcxd2F60Om1ReAl83c/r8m8S382bt9Zv3FvZ7e5ffcu
# DATA nUWyZWqBBHpr7OQkE3HlOKSUTAUmn7t6Ja6qlh8F90cIlhmZuArwWwpAVuO044DVM4VGLB9w9X+R3MUAl9FJBv83zPC8K8v2oNvq
# DATA AT8q8oG0eNo6Sw4yhIHL2rVk40FGma45yZ1USCUpSrZ10OkSTIFkveL8NeTywdItnH0yIiAbSAg/o76cuA7GKHgJtnmN/tRcotGs
# DATA 2zohhTRGiEXhgZ2aYpics2HouBLEuZupD8+lLmmtpqoAU7FRkAPuPfN0dd8OaIgk3YthZqim9lb21f4hRgPYi92NJjMud7c3N3bm
# DATA rC+nY6qcQbjqZU86HmZdOLYPKHMsFTcnoKbeNUd9PlAqL7KdrRvvL//DTt6c61u62hxXYZ1ZSnqFa4uOZuoBJcLLya9oheNI3ajL
# DATA +8ZeUiWpmw5Eda9VPULM2fPVFQzBdGvDKGipy3m8TNdwfAX21ELth2sRnmL6pfettYuY0Ad0IEbeKWX3Z+wVRGERxfgLrpr/Dh/f
# DATA 22IEQeb+bdissBZkVbjRGqy32/LXzWGfwoC3hp0HIPWjr8y+c6N596dJL0mut2Fd3mECOmNfNIpvqifnlBqhNSiDqDbIhrT5cOrQ
# DATA ybvzCGpeB8lAkgW3KLN7yWNlEWQ+IDQ6xyncNS5KES4C9oYvHOkX/mMuG/plXTWRhKBqxEInVUUNXX3yEbBuRtE8mZ8S2E3QVBa3
# DATA Ub1wG1A/D3Pm3MEOtSh5ccGok2LIn5gK6pqXQ/YtfsoMGGaB9rBOGkaUsESRmEZU4JhS0FKVRwuGyu46Xv/WbwvWEu5azqxDxCWW
# DATA /9zPtjS/Z54Exer3OnkS7mKrGr+eWqt3eBLJYoZO7k4ClGSehEsvPpUsc+xvSAZ21zdZrDmlCwqU5TllRy+HOk+xl3OdGpk5XgQF
# DATA cBKryziUS2WASPdMPcQZ+AakE5u0as7UG7fN1ApUxmG3xQJgRNK0crMr/bL9qSU5lNqGtS4H4VSU49guQUQC0Sush7hZRq3hMWco
# DATA 5L9svYtVtDZkJIx0kZXsi7Ru8xlRueumKqsFaV0qPNK9KOZwLN2GiNxQ1L8mpZJG4uQEdmSRAGlEzyt/XJ6hRVB8Nd7Tj0Ylvsld
# DATA 9lGvtBvSJJw1IfjRqtADQbygtjmIWvrhIlNpzk3al50vYpcjYtoFCEmDQ7N5Wwl0An1Xj/OGJftsmc2ojiqXc0+vAILKK8/oofMq
# DATA uYma+RPnmZIip6X1LKpvJzIVpdhcvOJ9yJIsOSPxDFg5dWJb3amT4vrFE47FPgX85rQBci9HDsaRTgtVIAVhar8Xpi9ClTQ149tU
# DATA 9tJCIOKoPVovwMoMNqs5J5FtWy4GzbKUZJHTSEnIiXFWde3Hz/jUeUOPrxcfw7X1ROUuQtaYg0i+JiBmf6L4ShCyT1ca5TMRXhr+
# DATA j6fP61rZYLk3EtvuVUrjUgbWYVs2aieZZK/EXUSqQH1tkKFO/t5LN9vk7jXVXEfJGPk5/lkms9+AHYL2xE3HkNaKZsvjBDZUEB72
# DATA MQEZCe97ETI35cLDzaRoccOmc+7iRy+fgtLofapuIMeFQPVyBt3W5E0AqHAyrJEWXMg2ZKBzLyvz0zmTlXqidE2KJvO6CEVE5y3e
# DATA Q3UZsUXacSvsqZXbNxXritT6mTqsqicOdBvWBUwpnO0cITXb2Q7uw93WcLN31McbDv1javLbAllrkrEqAzFUklaW0GpUSTCFH8i/
# DATA NuZaf9RC5Rp0hJJjSgnoXdMg2qtamgdnI5qxJVw6rLKGjuIuZrE8TN5MlpdW1i5dWqF9Qc3Ao6vJJfU8RgJwjKLjkp6YvJ4Yjp21
# DATA c1KP5a2jLKE4DjsdC39RK+w5ZsTDjhiwM8wGgYkHHhVOEA0onE9V0GfYyNUHKIOpWJf0Gj3ujbv93vF307CqvKjxfNAa5llh25Ig
# DATA mQolnBIBbhdOhQ3yOymPScdpluu0czxUPBmLUWTaPxxZklRTWkLHnqx1WtFHAVenScvZWNEbZBU18piTgV8sL8H/pI+vvvrq2zgx
# DATA CWe/YN1rt3/cOYRdRpuFpd/k4bBDOCud3qhPG4eitjGO/AF2GrqR1aCyBYfbJMHLvmrVITkkWtlIlhZ0KkF1Bvtwykv4V//gRw01
# DATA PHYXGn6U0kg7cEYb/iEmfACZFk99makci8FrpnHYl8uNZNmFTGxxtlfWCFIVNZLBWeflKyG4ljfticbjGn4NUmrrAOTY8ShjUTWt
# DATA 1VJKANkKEt6ZHXSvRwe1F55qQhFELBdsmLuRRqFOpRednIVkxZjoxwzdlOgJg0eyuctTeqU3cS9GcLCesDdSP6dpZUhg+9Gb1i5O
# DATA qrxninpgkbmAqumDlFB0ndsNR+pTty2mFsP5LF1i5WlsGm3BzdPeRgWlqSQ5yw9bA6QAsNXaUWnMnTJZvCgWtTWF0zCS7/U0E284
# DATA NZXb3qVE0ssIHpA9CW5O6aUlhElAHjUXIIRIhumZWj2mE3AmrUEVLV+Nm/tT+oHX7cl41Oki7PmHzXHeOs7UataO0H70PWeHXk6u
# DATA rhVdvxZEDZyOo6POISb8wWxYHxKRBTbrlLFvvQNt0/2o/KluZbkO6Lxyr8LR8DcCH36BDamSGcOXp3D+DSKm+t9fJBuPDrvjnApj
# DATA 7lk8QINh9gBnOmmP2etAnf2cMU6QE1UXCLsZLUTy2WKXK87K0l2QPjpIibgzqld96mbU6b2XlqwzobOMLy8vsyllqX91KYJmzoY7
# DATA Zu2Ltp7J96tLx8/bQRfzYFrWohbIiB200MhnleTqlSurVwvStwq9oVqKs7IWruRDmLHRcNzD1WgXpKXlGa3h0mQlaihezkxLtUFG
# DATA poKyUt8R7I+TUuR1XjvKz3qHJVUOJrHXV8h/GikGbjDtpjA4i3E9lv5YbRuH9sLf7E5qwTcOUkvvTE4RKITKQUHxibI8VsXtNAqY
# DATA vEX7EStH0zmC/jbst5tbG/Q8Gw7958L9dE4pYBxN0i00KxFG8rC0jHFdqviHnW7XKl7TCIraxY2fk2Qok0ygQFBEGwgd3KcADXoK
# DATA P+liGlccPYmF5LRB/+DRh12GW3A89NVR0iV5GUOjpqFa28TDU6Zcx9brdqd13OvDUT/MGZ1QFYam+HAtX129tlautTPKipyOR0fV
# DATA axj+gF3JgX3kfJ5ptEWsxG9R+x2rcg9bnVFJ4WCvWPRDaCUGbdzoj7vMWR11MBP4CfP9CfF49hiMvtF746QaoWm0suQavo2bnBPz
# DATA Kr3R6pHQAZdO94wOlnX3XNfODtYRAaJOoa5thVRFfQmlJb3RUevUzYDabPEDOSnK9RF9h61Riu4NG+3am5U29yHq2uy9YUF8D/q4
# DATA a+J3W8HOsl8Fa8ikJu+1BvlJ3z4UpCWF/o97DRc1nUH1uVCjgEbZ6EsjT5XhGyfEw2Q9ERAHtS1OWx+CvMgXJqJHUNpnZt0o93kn
# DATA 41304zGwS1DXYdYZoPuM1HfYP8lIWajGVku2Ye4I+eXDLBswqxxZ+W7rDP4LZLg/pnwKPBJGzSQFMyLH28TVIGqqgSrd3f5+hf07
# DATA hQmbF2ReHS7TKQfgU3dGiIWG8BS/Ikv9ttkWTEq/Z4ntDiq6cpxq2yS3Pe71iAcKjGf/pnGNNcQx5Q8vVD9/49gJBVDFUsdSzgjR
# DATA vX5aBFPCgzDKz33fKCo6WKswKUP3ta0Qf6LcIllZWeCjh8JGG7euV2xdrmjvX86JBKv3bN8WsNiXFGiskHaiVlZvjh9PU/CnZiYi
# DATA MoGWAixnNDtvUtFJdfkMmGL8YE/pImGX05TzQ1ct7rLkU72VjOIXJ18UsgVuNVzfftSboHBW/0gg75/NMX1GjxNMouXki9PUlpST
# DATA FtF0zlnAo7lKaqyhMG3DXwicc5obkbnXHoCYThIVChTjTn5CdDBpHeRI7brZcYvytqKnvVuZ2c50oTFrtYgYCniZwp8kpQnLkteS
# DATA Oxkm580fki8PUcsuZeeu+fLWlFtf2+VpoMxpWEa12OtCL9Z/DRNXOEb5Z9HFtWw619kZClH7viZ7mWBWUuZNwpX9eAbcdVyDp04R
# DATA KaPQl0rpIy/JHhoed/sHpfRSWvZ2LOrykMNCMPAurlkpEGYVtrhDsnDeSuqNdvtwYcjL0yZyatIAgtT9Y/LiH8g74g/oDPEknNdn
# DATA sUMzRaWotRo4aFhrTv5rjVBUcCyhFmkYSX1rmwIsRW/hgH8zxczHO+LJi1+8+LkyE8YcX2iP0aYgZ2mXIHsTQAPyZPFgsdQsTJXO
# DATA 0bNI+xTEaOwU6k2mW4dMk8F/lj9TuUKcpeWoPMwUiuMw03HBkpGnRjeKYx9UoYfIq0S/cc4M83QoS+HBEQhlC0YYlSud/jjHflmP
# DATA gZKhWuUsOFHEGiLHUDI12z4J/D6uI+Z3c7receGmpLHhX9JleMSGSVdp1znO8pFXlpF+IqULkoUo1uLq2oQECqxy+kH3bkLC1FZ0
# DATA j7DxGAWPs28Cef2KvUbR8v1bIawaMPNXiIEXbHd0ErQmg6KpKOiW4LEW4d3io2GLkH8ij6sqW8yEZUK1ajw/nKaUNu7BuNfuIijb
# DATA 3K6Rdq9emb31F1ElwlNaOKP/7E3LUzUp33DyAWZnn6l0s08425J1S6ELB/kS4IS6fN7zx4RDjtX8jJ6pZbBACBH1jyp6gk5pJqO0
# DATA YJ8/cbMfOB2MbzB1QmUrWXQYTg3+1eQt6pVj9njqVP3rXHmmnLn5J52yAQZNGO7wQuivXEb2JtRpmPo5MdiMLmsn/EOxkvRxwKcR
# DATA R9LB7JaWYhpdlZNB/yHKff08xwAlZK0OW0M2S/Syh1ZlLCRYTpfJ1vigCywYsTwPT/rQghI3lemw1TtLRPeCUQc1S6PDtXQYd9WC
# DATA fUbWF9HUaePajAVx9YaZCO4VywXC/kyidKwGKRlXQ9yrKTqrTppN+lN851F3gbleMjYZ1H0LBMXUkpYLpp90g9heBX/dbW7fvHvn
# DATA 1g+Sj/iX4tz1gzt3v3/31q27H7hbchQjvlptapr00pf6ShTrS9Zp2V+yvoN0vk2Q9EF6LsmlI7Dc9UCS/JPCg8RgPuj2z045IpDq
# DATA lFC+KbLsaWv4IQn+6baqOPl/P/41MSIqu7Xx6cezptg1OGD3e4KsItgnKj7USHxW7sFip1mdg9A1Kessu3aKQ9UUO8K4q8Hxfyw1
# DATA Wnekj+6Or5VzGXFC+MAnWrxbQ/87vodpchm9uBDiKq+12gwKwgfEHCLLNM05Z826LVIhk76g5LwTJJlYDqCw1diXAp2KWV/Ir4oW
# DATA H3bW838h1zNcbcab/wm7oIWhoFj4v8MOQPDYnynpxrpd1Hd2+34KKAI4kBRC4kVXRwD2vTShrwOCZHdDAUDs78dqhevAzVEMt9U3
# DATA 5J/3qRVwOL0xJmN6Qsv7Ts43/dwKZ6b5vIy2kMQO/UJ5hjh3Vkd9TWorGXBVn6On1z2QbrqIcL2UlBjPMl8TK4rVOs4AfUgnWPwS
# DATA EenautlqiUIGp1sSSn1Fqek+ZoWPgrB7HLaLUHdPgYDnSbXbCpBSxNX9j1Dwt8glQOPyCY2lkhh/ScpzgJ2jbAcYHEp4dxJC9IS2
# DATA 09ecMFylCn9WCxtMeS8aEGb9DcpUz6RSTkz12Oxo9lfEM6FAxcrhWP4vyi3xNaE3/8KLPyAvWKgyrJDRlMLasJNPeVv6sQywOcN6
# DATA htkxiDsoP8QHzacVqyBf28N29NDBw4TVxyriPBlQjBXZGoXW49Eaw4pWDTJI/ODvR2K5DBxZJYLfp2HbqoNWnj/sD9u10SNCc7Pw
# DATA gyoK6qfC6DwVmcWKCHP4B4LsuHFfLnFjn59QRNSnQ2PlOKHaAZGkeqygB2a6hN8Qo33ZjahGiq4aZvG1UJHipWLLUBPX6R03xIRW
# DATA dtxQiTD7uhXOJ0J6BpAO7FTIeMC/v3lrYwdnOGB2zXCtyyViHSGjO5mp3SGzsVZmw71WdKO4TsAOkHdPiSad/GXvK0G802tnj2bc
# DATA OS9+UUGq89PEuKRrskXo+zFCnqb7dhZD2cO0PRmxQCEuOhYhEDPaxh3XHDh0pza1YM4WT5lA0aD4tSXCKGuheaEX37McUjMZx+GQ
# DATA 4oI/8UQmmiok6E5PeBVNFQ5bVwR9A2cd5vkxYYw+dng3symImSmot+wucmEyR7pO1V1ONTMz5qR2MG1YmarUfc4B+Ps+Hza7d8U8
# DATA UTihOB3/zd1FeKXNPROC5Oep4Y7Js9sbnE0Obxd4HREFOc5m9fg3fD3Tnv/HCNpsXRiZ42yuPTF9X1iwtt7EBA3Muzn8DRI0Edkr
# DATA 3JjH8ZmTLifYsGvB3bkYADLB1VwToVYl+t6rr664N8vMMxzGZPH6R4+zLDDviHFPASS001mVWhsgGMcFlnue/R5fVt7psTrnOupm
# DATA 1IWH3BqihfC6SLyrzcP9kTVY/l3xqWRr+Zi0UzS0hD56qpKCPX8W8oyqle+FNb65yEYtATatXloUNhr3KQX4uLxlNBHZ82cV1EZp
# DATA 3R1/9ez5F6zZZ6npaVQrF3YWGSGZj3+fgx9lUF7Z/UqIn8Z4csZdQvTQ0/6YG8Gp/K2U/IOOQ3WSfIRs7m8sgeOpSDBPoG+fU/Ic
# DATA HDjnTBERgiQRM0siECobPrD9SrsZ1d4Bm6DAB178tGbychMdQLWh5lOs5HzCwyhaEedeaGMa7oVVOQQIKqeWHLaH5Cx6TH/X1iWF
# DATA /Ra90ZogOLGNZhN48GazbH2JInpTZb0vpf1BNlRhRocnfdSLNASkEYHaiBdGZWFfEPFHw1Yvx6yuhBOIPE5V2G36xv6bUQQx+ToG
# DATA EqgMy60hsdXkMlKVgPWqDTHFCMyEoIR/HzMGMxO3lHKN5CdVPkqSqrlzdGY9cEgWYgUGDwUBPnguneeujQfHKsUnwpJ2RlUrPzRm
# DATA Z0GtuvVIIUhXrTy0aKyyvCaoQVGdeo+VK5btYzEUVx5dE083NlSVDtiTVfBaOh9/qcbBb53JGCFMoV5LA4pj1l2lWGUVo3KGiO6y
# DATA alXF614vKqACKgsLKBekqc0YmdHezh4vXtyGuYimtqJx2oo7e0ogjIXveeGL38vG4hRBU/uCCPj5lJqG4uCEQZDD47yBSvWpY4Od
# DATA Nq1jHJ5qVqOwpHWmq060dkF5c27EWtZIZ/SUdiF8ViX8FfiwRVa1RkqbusnpeKc2SVi0/T+9DkSVrJ4yqozZdkXZF/etIeZeKrSZ
# DATA rUj6D10BQr0XLwJ9J4CcwaeUe3LOZhVk5svOEF4mVYX6+RKVMM12N0fhqP2BUtKn6eQpcmnMuQ2dT/ncz9dLl7cOury8NJMI0fVq
# DATA 9pvKi5qqrN/OTuO3s1fqQjONeXWK36JpzQie4rMvZekfLG2lgMdfNc2RGOBHvmoK3C/oI8YM9aKaNd6Il8za+kwFKYt9jB4igCFG
# DATA 7VGO6rKnnLI+0+Y0H8KYmtrELiNwbJjjXEE2+YHXsYzTgowixNFgx0S7ZXmWlL1EwJQ1WBKNO6w0S1GllKBtSN9N/mAWFqc9HMaI
# DATA JpO90o4/Re8xBTccX0SLnTSLiG7aTY0InJf8xZxepTAddXcelLnTr6uSBGs+R48tpqcebq2gRj8hQBzuxu+av96WUQ0TzqOyDpEl
# DATA 5sMEI+QxA38FpGD91i0XK8wxaKpkaiQaMxKI/XpgoM/IHd/HYNbHBaeM+2vSw0r/o2lRHHQBpxMa3NqMIpqjgBPBtREMjDLB4eim
# DATA jbLNaG6C0DDfbKKrRSzB3JzUwF1EZ+7kTJ7BjqAYECnFp6vXT6dvTlsCMtPLD5r4MuPIjJrBzJhany+mXGizC5xHERCY8IlN4Hv4
# DATA e3lQFmLrdXHOqbWKKD9U7MD0YcZEL+tOiYSHXJBoTBXiLEWAFLNjSlQxd9gXWURXarVybObQ2KgpL5pyJeexSzCkmvRDPjG34+xM
# DATA QqYmtdyaXMgD3uul8jyDimkJrD1aCC4+dYhmH17s4vGUAfZZwRdNeeHcyFMWtWiOp3fC1z/Y1iXmqJ1uXIQORBQFPo1RPihFB9gm
# DATA Ccx2Ea6IVDffzqMn0pz2rRWcRtafVzy7laEz5jMT/eN+KlsxzEJnOkJydTlCwEQCbsY2kA1t7ZCMwH1+2tAqyawReA7B7BTd6Q3G
# DATA IwdHhzyQ6sb4imIoO+PWHb9HehnnKTlCzhDXKdSXYkKspF5F22yawsrJ1k6l5tpBcx3Zqc3J6Z1vu/oix6xjWqheC88td8DJLkJF
# DATA rW7QYlSsIyj9mmHfRyzDGRPl6lKttaDnTX5+IZKiVcf1abtHlSrN4hasfD5RMqqSG+DmnjHWQF87vYdSuimlp/U0pCH0Q76c0S2j
# DATA X/e5sApmfCBcJlUktjUvOoOSVc7vs76u6ae6rNXOD/LqTKUNUSk5Ir1fj6e7QQEIBn497oiHvL+2JlrN2tja+/MJy4XXorZyTN0i
# DATA fHKhWGnaydR8L2ds4h8MMx/OLSqiZuyXUHFV96UMbVsKsyjFm3S6WL5IB5RlZc4+qFS833Y3Zq6V09bMJdPEcw6dwcymienHJotd
# DATA rjkeVCdJ0fyKlVBpah8kfZdZg1kMW+eUEhDnZwaZAP6usTdZD+WH0pKVS6JJ9LXZtM6YxBaXgzp10iUXnXSRs+FNcXWwwnvmAWnG
# DATA sOwvyaWTshmHUXu6IzVxhKAfpUFFJVx0Npv+zHSVg2RdjKHr1nsdDHflSkQRqRIc4s9SSAHc9Fqa+sZyWhk7gskZMEsiMx/p3FcN
# DATA rwH1vJI4CbqsYs7zcqAHmpXcC8ReykhD5R5mB2gHLw38mwOm03HQtC+Pok3P9uXwvlQXDb0vzcVA6LSD9uU4lWBzjjxrCpyCRUQt
# DATA kg078sJuhm4XnWygwpCzutFe334X2TvRfWY/tLO2VSK50or3S7jwszfNt3CXu1VsIDjeFoaNc8LAGdXMwa9cfzluQfk4OKJFkIop
# DATA YNPmZuCUulXbLKuU0yYNFP7Pf2P83Mm5VdK9ozPrs+m5MwIgeE1JZ8l0aT2gC5LjNkZm4zQk9kE0G676CrdsnXL1lMw9GZbio60z
# DATA fDbR47pkvyrHdNv1pDOAGUa7Sa0z0Py/1oXhVuvAlrfQJoomiRBsF/yAocAgoKreLwCopg8rlKonzM9TFDrks2FwPh6wXeAB6iM4
# DATA nGga+jjXYIUdFQu95KlzAWudl4dTWQ3rnmosZeNq3aLNk3DJxN/BRlSKZnmUcuuBrGFVMltuWFiAdpu0lZpNGn6ziZu02ZQJcOL9
# DATA 2I9rwYLZCoGcEG+LcJjq09gzdcb/24ufw+H9LcfMFDgFzowgoeaAvlAGcWT8GKTCgski0Kmds3yUnW486oxKy84gSu/jrqDeV5L3
# DATA sjP5C+Hl5c+7O/IHIfz89c7dOzcJwouelu1Y1k1SYlG6rk7vsDtuKwRFysGV15MeIXbQ+JNh9iMGLOIYPgrnHXe7CTZQ+46nr5Y8
# DATA /zcT6fviM4b7EfgVHXBUcRGAfsGR0hZd5tgjN1Hdi18gUt2FVuO//Of/Cv8HR/Wgi9cvnMXa4Ow7aQMRO66urdG/8D//36Wrq6v6
# DATA b3q+vLy0vPZfkqU/xwSMMbgHmv9fdP1fffVVPI1AYtmYr8KOKcxXZQ1kHWcHAU2HWTdr5QjBxtHty7WV2hsrtYWF3ROMH7ALUgLQ
# DATA ZHQClw1BXUpwGgEUd44xWcpJ1h1QDNwJ0iAEUYW3/fHxyQIV0nJZsntjq8oIz0dZCxHUyJCO8fmmj6ikxqcnrQcZ9C7DqBa0W7dr
# DATA 0LdsSKH/bbiXD/A+RhTAXl87IxzaNw3BST/KDseMSoKofsiWMsLqAqJ8z7rXAiKU7s4azwncbHan0z8T2XJiAw9/lP8HnP/Xr15Z
# DATA 9s//ytLqf57/P8f/0nGeCZeeXl9YgIOQj5LzZGvYyU9bN7od0gbwr2RCwVR0rEvpXw3o4eIhlUnL1+XbHz0c2cWQp3mYHbBFp6xb
# DATA 2Llxd4vStt2lFKGEMv13WWmPU67ldHLqKleB74ue1xGQEjhcCQhRmdqCeBx5n9fFT764AMoLUM0+9vBo3GPYoGE2zvF2LA37D8uS
# DATA YE4lNO8/TP7yL/GfmuTfc3Aa7IYo4iaF0kZthp9ljwYwQesj+rSHjNlHHyXOizcpx/BN5PvL5eD7/BAki7wGdPUYgQ+gEp5T9eSj
# DATA jxzGfq5vLifLalRSVNjM3I2aq3N2H6dTUhMyoGcl+jppvBmtin6XYaYnCwstRPZI9IyDrPmggwJNiXdXhdLkqCSzag1QSfrK4g/3
# DATA lqpvtKpH++fXJlX999qkuqZ/rMKLa2+0DvadJ+rv5ZXJa4u1UZaPStgKzj/mkrEmDnO49I9UittXWMOISWVSLMyP1dx9L1ldKSO2
# DATA MewMXDcBnt3skfSv7im+YOC7NhyaTgvz3V1XSJ+wbyR7+tSdZJdXvqwomqHLYMLTVmsNOrt44vIa4vHd63V+PAbhMXmI92AdjjeN
# DATA d5JMpPHFxWQ7y8fQNqVwTFp0YVdJsFN4gBXlmoPN0R49UznkMCsGDqePOKrD7EH/UO7Ro2TYOT4Z5TW9bLrDsM1e0edLPS2rFabJ
# DATA 96dS3AAToiXJ4Umrd5y1ryvjMHEDOhuVA/bAcQI8VE5/1IXlxNobZgZhQQumkHDecfqQFtWtHvLexDWrJOrU1s2hxf/Uev2HJYxY
# DATA Wl5KLiWrV6/Af69dXaN7Dj1r6WjUk71arcYHSIIFnbXZRRaq320nx8MWDIeFvMP+EEY+6GNWF8ywjAiQY2CbYB0I81wjRdZgbZGl
# DATA ULX1OTV0C3dP61ADRhIqtrPIyIN1aJ+OeKlpjMIGxRZU/T0X8bDmkVeiYPaV5oP37jnO+aRCK3Eus2dN3mTiLLMQa7iSashxls5l
# DATA yeDOG+Ky1YnwIt5SFwMm17c2rdi5TgsW8zZaeY66/f6QCChvhfY6JaJC9HJK/71Mi6k/hO4UUPi3knNE22yhjr2O8PTZJIENBQWD
# DATA ltTHYUOTcjKpWO60SIQqcKZb3eM+HNiTUxjJuzvox0J7aAqR/X5/uMlkKUpuEa641ybNpU15g4fqQB12W53T/LoNvA7d4qeIXwyr
# DATA wL4SpgrT1LnuPh4HGcA+DACOwiGC30FVi5eS9aTdOTpiXGfS+hN+L5CcD2HHG7KKaahyIGN4FtUWriWXFpOJY2mTvsHW5b/IoM93
# DATA Oe4FfCFXgLwnutmw7wHrBqTz9W3eSlajznkx9H/qybFJv6L8WFfdHo0+Mfa8OIxPWScRCy5nqx59R5vaJuFJnHG/027lDhD7WOPk
# DATA sZQrrj2GpQEirYDIW8PjB5x5u4F5C9T88Lxw7QgCCecG2JBzd1NGZrLPnCVmERhj4osS87xv1biq91nP+laN2d23avmgi3JdLUXs
# DATA 7eSttzCV2ZuN5HU844GCGbjYwQizV+N+LGnemFDDWoPBIinweYj5omKs5aPq4Dgt17g3W8fl0nnUmgmD6DFs4g5tzLqeJ7gIazfX
# DATA d9ffXt/ZaN7bvlUBCf9RPVmpzKhnl6HIb3e6wBvXgfQ0lxBAutPuZt6rVX4V1DdBqpQfnmSnLR45tF4q6la5lmeIcbzVGrZgSzFQ
# DATA A30LSwvTm1KE8CHSNLclpKCY2gx2O3ADEQAVatqWZ0qy1vZWVTTGhaPzOZCb4ugEDE8HyUzn75jRQRYJWREmb4k9rjQ8EOWSPJtG
# DATA iO15Ms4PO/fe3rmxvbm1u3n3TnP37nsbd5r37m3edIuvb22Jg0QlSPUwpbrtjXvQZarUqFNryFGUmOOCc+TlqGDNP7+VoGzrU5pS
# DATA dQDpmAF1rWU8lUVgzs+/wEeEDIm+Cxpd42cWng6Z576kHNUGryLA3ojroP/p+a/JwhdHnfSRkmoUv6Xm7lFndIM8DZJluJaskQoC
# DATA oYxVCPFr5LhHx6nE0g6fcLza+5xc7dxsgUpsN1SUnDy5vvBn0P80zen/VlXB0/U/y1eurvn639WV1/9T//Pn0v9uER9l1l55F1N+
# DATA G1SzwrkliSJQnzhSVtYGCYySIIpNCSnl1TX1CxVB6u9+vkAI9OhD1e0cKCMU+iSoIsNM/YXGRP23TkSinoyy0wHKd1zheAhX0gGH
# DATA T6pa0bEEL+sFXTVHQwh8BLuykRcxeXqzBveoPQ+sqUIxNb/vvH3r7o33yiavI6KXtjmpYxsxBSSZF2d2tKyYjANPWKeIAs/vvRRR
# DATA FtYhFqrtNDd3tjfeKdlI4g60uMqfiomBYplyjGmylG7eeX/91uZNuVUQf8PF1vIgdhlSTTWEbLFA+Z8v0VTBBZ7B01J5EsU6X3r9
# DATA 9fKsHpmeNG/jbfX2RnNre/P99d0NB5CfriaZUJMI6YqfCEk7Ki44DvS88vRfJw8XPZEtEi3sJLixHBDoLTk+0FJ09QfhQsxYBJXJ
# DATA g7drLXDLlE6rbczeOwwdrGR/7TFT2F1TUvWYwxMly4SMQP3GQawsrV2jEOD79ympk10WgzH7w3bpsIz6sFV8JD+BS19eeZ2jEO2v
# DATA yvNMB0cJEzdFpcXPxE75RYGC0hGUCCg+OXSzUJPJmFA+MBVJlD6unJ2DR2azdH7pkrg6qOhViiQJI5Qnwck11amM8BdPwhOfLaA8
# DATA 67fUXN1Zf39989b6284xVoHSHHxrt3qH3+xkI1Tg5Hb7d7zoar82nZ6AyIMNQ6mbw6HjMyERpfSkn5NC/mDYaRMkQNpDn82yk3uA
# DATA 2mCFqN9beMrOv5g0A081pv/2Z1r1L5a7J91br/5tq/p3iKVv/mzWqvtAv2CjTlJW7F1o0iWCvWDyzfZMUnT8qy8S3rxGvtRQo7JF
# DATA yWVL/bDd4/RkyAIhv791d5vcoRnMQftB235KVvv6T8zdQv2wzzEH2lLcufRRvaK64D6FKtStakiDOobwpkaSm73eUBnBE1GYuyYz
# DATA WBS3As0BPMPfSjenfiuEUvX7x+OM8zHhj6Nh65iYD10YrlzdKiFzc2v0Ei9/oA1LL0Ny3IG90lBj0RHdstum1f3u7u7WjtS8vfG/
# DATA 39vc3riZOreO1tkOzbauqKqB0m9t3317A8kYsFmst1CJq0GYWB+PTvpDkUnrSfo2CNRAZgiSzhf/Plh/f6O5vrXJNw2IF+R4Hi2l
# DATA Z0JgUD9AGFS9g1kxJb3YS/+mCtLLw9awnbXxL3IaS+E81Zbg/y2n1+Mlt4Z9oNb7iZ5VlJY8rSVudWLQsD0ee+uAVpQk9HX8+wZD
# DATA pnUxar2i803mrEFF6AMW0Oi7Gv0Xy11DrSpI5Eo1JKo1Uq7nmdavHWVIOGbMkcBWA/mUgSKIvjh8pyT6wqZEXXSrW+du8A/WwpFh
# DATA SzVc63+o7EmyfzjWpnWIHWC9AqpdkclrLCHUybj3Yd7Y28cXSIa52yUeDr0li4yq/qDfPoPJxM8vN+i1mLKud45K+PTNtUuUVwf/
# DATA Uz53Ju16pF+qYujZhPtSG2Ai1LfHqLCtIX9eoucgDE/0NJNzWoN80jjbthSHt4fAB3NF5dqoz3ot4uaAmTPTxZ6iH32kNLX0+5VG
# DATA I+2TZZksdVyoppfUK61fWJ9Fp94a4oI+s24V8GKiMhIk54ddOINq89F+xLFPFkq0uUvlxpt6Mytjd4OXjSj7YmvQWWRj+KI2hpev
# DATA w8BL0n/1VDmC4ghENV2ODEBjzlxXzYoBPGy1yFRufQvV54314bB1Vuvk9K8gG+Tlt5RhXf6tyb/wLXT+FfcjrKcc667dJHyG5faW
# DATA 9t9ijfjcPV5ML1PIZ3Zve/OGCnFQlYl2HQhOuVTWKitYF19fZemS2CPSgonRGOmPERJRa6ew1Nfs+Mig95/z06hmii6HSgJlCGYR
# DATA 87xwdinWhZkGCA3exp2lJFae7gumzFdbNZavI5Uh/yUSGaDAQVaS+AojB4gAI5cO0BUO6a4oBythiYolqFDIkDZsCYMeTbsst9bf
# DATA 2Whu3sb/hvwUidZK9K/tZijYt4ZnN1XASonBSjDprcrPSDuChlxlEfyo3wUC7eRpUKFg/KosIeZKJYbRa6bDwpixCpRg9NPIfdCw
# DATA 2SfWkUbuXyrlqFFjLHtJVsJJZ/UyjHuQZoVsYZHKi2URFv99Llv+tFh/Lih1m4yksRROtLlMXtV9gurKDiktNUYOVgXOnpyyew/K
# DATA emfuYZX7CsAQi+N/iVXy8GYCv32GyOjnpEJwRgICDSzssKQHYqSV8nydF8z8apXhQKvVAUgfJOpkAhdqw/pxL4pD1YrmgJ7DgtIG
# DATA S80kyJGLzoXyTNeO57aLupXrd0f/6buiFx1Z3PXrN25s7Ow0vw8nFtlbzjVJcjqTHdQTGgQcyvhSRHykRSBZ23zXwvdAj7M26tgf
# DATA oESv5oS1j9eT/KQ1ZO+PhNPeAAU6s3L5IvWz3N458RdKEAsm42ccmkoy6blQVOJaD8x37PCndWtkaeTcQwEa8GRBZbDBukynkORQ
# DATA 9rK8pOKvuBs2JjR9K+NmOCyFoxGtqD86QZD/gnrcPF4iy1cS+sikCrInpoY1YY4FJeS/opPDqrlywD2oFwK0x1Ao5yktFUzG+WSi
# DATA bhAeUN1LxrqX2jA3KDCcX7qkSLHCN7BlZcm/qRIU6U9R03DpEi/fJCIsW1NnUPLsihn64zwlhynoutrQKY4dfuM/k0oSbJuK7Blz
# DATA VfpyIzyzey3vm5wIb/YRhPtS6SFuY6j0vTs797ZQPaBlzVAThNmfbNAxDahXcdD0KLoupuypGHhx9am9LcLwLE7xhFcDc888UtTq
# DATA kKZQHX8C4TUXOOLUOloe7JCtZ9KXktWiermHQWOqZXNZ8XOnA680PPoz53TfuHvn+7c2b+xGptmeXYqLO4e7bYSKji7sFc79zc3X
# DATA 1TfWvLdGoxZSL4S3CHcGYbenKomim3XZmgdViUyBOzL1MuznZFrYm9UxdKAtYc0k6MG3eWnvkmkTJ7lcDk6zHgIFl0lpx2GEoHOY
# DATA Puw7uduI4JfoTUX5AEqcYX3BpV56c3IaLtmZFm2BtcC0nGSvqh1cXRPLAX23l3KkAyZo8ywKnJWAvQ9JaSYfME3YL+AVuU/YZkV9
# DATA QGd7P6hO8sD+2fz/JYb0Ww8Dmm7/XVlZe33Ns/+urP2n//+fzf67c9Y7BNm7h8ZCDE5hTxvX87g/7Bx3KEVvy86Vwy54BtCf+Cti
# DATA +ChD0aORZd2VJ5JrVRljjw57o676gfCM8IX6qWOLv1UbMgr8L2Mtfm/jB6ig3Ln3dnPr3ttA6Js3795e37yTLqzv7Gy+c+f2xp1d
# DATA inwgRgQT3gzTH5beqrO7x15yf7R/ufxW8Dm9uNSoXXotRTpWu40WvcNuK8+Tm3Qc+aoxt45OdfD/tffuzY1d151o/uanOGpFc4Bu
# DATA AHz0QzJkRGaTUItxN8kh2ZYVEEGBBEjCAgEYB+huusUpS55MnLLLrkndP25NVZLKvbfu321ZsmXJkr8C+Y1mr8d+73NwwKYUx6NO
# DATA LAIH++zn2muvvR6/JeaFGOJgOD4FZyTmWKm2Pj58zWs4sUa28tHb0d9Ed5dXyK+SnbIg8fB+sr//2luv7j9bWirvP1s+2n/2+lEz
# DATA ZhbmWfHMrsc00Bar1vl4dMwIzKMNewQ98Y0RRpR1qlI+py2BQVjIXIBQIdGdO7eD5on5Bwhv0ghVJRXSQxXiXmfQjtV5Uqz0IQEt
# DATA m6at27kVXs8fC1CdFWOsicPAtQH68I/tvL0HlQDQBLYFVt+7aM2NK7GcMByfeAR/xcA6lB8NXCIh1yHmeNaf0ODn5DcDFXW/X3Ay
# DATA XIsds/RMesPe+gA+iX0TA4TUeFLkq8RY9cBwxPRqRxQQv4UG2/1ES/wRrX73ls/lL8W3crV3BarnLKXSVtWolpebkowpZZ2cSLRc
# DATA IfXL3+S69KWrCizLnSValkosL1fwna6AOvuZNf5FHvhq+e/EYCut/1Zu3hKPFt1nxZs07ZCYbv6RsgCHVEJGEcPhRrrUjChoxJLb
# DATA zESu2LjJzQKJWvluqfFLgBHAkzx9Frej1bfhyr73ThzYftfhBsR7FGBcNoeTtwFHxtmq4F3DM1ENObAqJwc1lq/Vv6gwv4PR0sqd
# DATA 6Cb9MX4dAHQVrMayn5pZl5rfd2hlJXgxy7e+mEOyPWm7PkPGEG5Fy0Vzs0Hxoj3Mq9EWryfUJzbD9xyJCDZHH/SH5Jlibwfpq1JR
# DATA Ac/AWN+PZ3irvbsjiXJtp766N4tiS/LOkUZf7Vsp9BVwS0slNkVKL7eKnhobZUmIoTl8n9ss8TMYW6v+QzFc4/vmfU8leh/e7Q2O
# DATA N7acLZrSv8fb66t79db9x7vvWZpO+cpZr9vvMN/j1TbXVnolIfAHuCQlBSTGTMckRZqEDKNTuWFmHwJmJ10JQtbrQilZ7tKnfXNr
# DATA r/VodXP1gVIdKX1hRhpzk12r5z7P1j9ZjFu3YJUJQ+HNQzEgf2EW9BCMJq0GokwZZWwArgWTPZoKJqiYEYek1LEcfbeGrAN/LMK3
# DATA 5Xtp4olTFwvocHgHBBc6oNFRabm0vPKGclSyPa+w2VCDRmM83rSu88/Y+TeuSC8y9fxzvawyg2GVBAH/B0MsQBjB8wUNW4d1nesc
# DATA 9thFyjWJnTXFX2SbZvVUxj0ElDiSwVgUUKGxUfFQ8EwqpiXl8aAXgvHJnsO1rUfbW7uO2jbAWfzbHetxKXJGqueLQXXfnM1rcQiW
# DATA swGTBfo6PMbsKdI/0vcF15SgiDOY+SJoecERIYm7Nks8cahcyKDoJO5kG29L0qSVBUP+QLbSRjPUlOU1y/UEkcbclhrqi10vTAqh
# DATA gKD7nZe93qwrQM8FfLdBQOZNR92Lv0l1N14j8Ilv5aE1lU005Y6QDyxBCMuCJHR75Wr8QApAGliSuSdPJlORtBSKPuBtnzabUmvg
# DATA zu0lDnyZKywj18T5R920VtJgYCQad9FzxlHqFq0DjCtJb0UC1XHBhrjPgVcJ3xJrgpstFxvLTcv5XCLRNapw+QNPxRui3I34hkFH
# DATA P54OUTSggktm5puOfIwDKWDJkhRZSbve66tXobwQaKuqC+wqDdGKS6xeiU22Ar99N8JrZQFrktdI+GKmQo9fjYu5GYt9OTRnjrq5
# DATA XBXtNgMKC1kMlFE4qeIcRF3aq1L5hBGN+FttuYiTb8y16aTFZCWTmRRmkaH2dMEeaHKkPeMfXU17fX0alYbQEtNwqknCyGIvL0fS
# DATA o8rbwX7/6MIis/5arfNRpuurkD3SQxjOZth0p4Rs8oZTfcgAm8HPDb8S2zTrt3QUgfYVFdDQZjXoJiHngco0xBtN7alkJhmyznf5
# DATA lqtEXZjzWGdSlI2RNhH1Giw5H3dRH8g67gpnlyguhOmCk2db5GG0RtVJcASVw0IqGAFx4iAGXS3mL3PaRPKoUBXEDyRHlaCQxBcO
# DATA 4tNekqC/j7WZnsc4WCHC8aDFRYVCF8Uj7tlJ95lsQKZhpfK9zrnch9ruwGErhOlRwxAARtKCmxDfNfDipG8L+o7qX5qtu0rK7uaw
# DATA AnUl03lcCNmsNgejMPknDcLf+8YEUguezsUU5rASw1yddCf8EK9JcgnQSWqEkCc7cg3OQ9oWerfhl25CddShhl7HZn6J8Z3VzQf1
# DATA EGPXO0o2Tn2mLGPOM5/6LHH3dNgBXLmOlv+vzE6zWKmTGpHF2YU0x5gM5nhFqdborHw7SEgzJd25mLQrCmfx4hA/lnfHFJE6vevp
# DATA J2X6WCqj4aggmndDhTypOejt59eHB4WUQ1LLq8x6rgMSVeK9xz4FeGHsTE9HiXJ56w4ScCZqJ4e9Him+IUoPQEpqKzK3eQ63RW4A
# DATA mTnM/0Ecew4KoYMU98Ar9k2CpBcl6BmiMtv/oLGUZUylPu6gWdn0AINysDZv7WnXO8WBzMSU1JThj99eyKIkxUeuNCDuN/xRYTjg
# DATA kstLI/54nQqtGrhxQRXqRH6Fbsx+o5K3qbuz9Z5745el8xwsKiOZVCjSg2SR9YPiDhlKUVKGgYGZHJ3j7xSKcJpbHaF6bM0dPXs5
# DATA lS7XS9kkQEVcWxq+DrAjlEEjIY1QimONzgt22h70jkAK4Yxh2sOwYXUvmARMJnjCh7Axn+HSc4oxTElp6kGC55bjx6sTizmSmFFR
# DATA 0RSZcjVy7gns2NuSOua6g+kpgp0WJNHoqWs6Gc0m6AJtKD587bpuoKAP3WK4oYDIapBPyASIKwt0ZIw7vEHnkUWMRlPmM6WNMGUV
# DATA wjTB8OBcu6dRWMiuXU/m7Dd5qWQWO1tvKY0Y7aRbx48QB+itoaSOMbihJ0Ju5jrnXSpCZTI4VzVNVnBmPvugR1vudECq/oX5D/bQ
# DATA 3OZeHG1cNZiqugbctO4Lfxm44pb/32nvmPH9rtUFMNv/7/by7dfvuvgvyyt3v/X/+yb+vfrK4jQZLx70BosQNDE6m5wMB7chSmxr
# DATA NCkLNsG5cSF0tD3QcJkeLqkFHQlYnI5XILvTtcfH6G+3oLwCR2fkjQeaDNi50hNPfqdA3p/AbfCl3QA9+BjIeyCRZMDLb7ZfoOlF
# DATA uHDlRGBBKJpOl6ZUnGg6xp84Xb99INiej4SwxgDIWpX2EEtaMV+m1ZYqUlbjCgUsyVuhTPZSAa9ssZAt8SoBLUjAMvg1dzXGq/ou
# DATA PONVGSqhX/VsyaYOmuP7jSHWIOjfAiM5aY8Rj2RF4ZHgExOSRDyAM1Gnf5NXWjlk+4abbg9Q6A1mHh0rhQ4Px7Xtzsaj4LaL6Y1L
# DATA g1PORaYbKVmdGE6D7RYle+qVTZgNQOIbTaY0YdPzjFmRdp9DQ5lWM9Rq3KWaSjHGg63x31Io5k4Z52usjsNgqsdiZ9ZgF5o3mKLE
# DATA yZHhNO1+T4hJid5obtBZwhGVGHh5ZbAUeqxiaWU4xUttZ6mFxTRFqKuW/qOUskhGO+i7zs2CHA0jhtDgpbETYqGcEuubuwCyYhTx
# DATA 8XCysFhKs0f2DjvFchZHDSU7B3+gt5rq9i9Vy5QQjpzWLado61ZzHS7IqaAnzx3Qk/NvFvQkhyMhPSvorpdsZ2UmqpJ2lQaT4J07
# DATA t50B17TfNU7VG0vFdOuJynuUwi1o/Sjb3mRIGZ8L+F+DpEBh9kTMADBqe7eWOIw7GzenFPwdW6Gec7hDzSYke4uEAj6RKBXrlEET
# DATA KZZqbRziiIta9NxqT3QOo9NoX3Owmwyz5eAD0eLbO1ube6365rp8xibeJ9hP8Vrx3O3RgJv0+qRsZCDStYwoQbQ/XJ0NLjhBh0mX
# DATA 5/sKHBXQ5oVkhkH5Bauf1Myr0TqyDImJlrDvV/twPEySCDMUqGBvFcI2GSLg+SH6VmIGSa7sRwDDDz/JVzjWljAIxHMKgjnoguBL
# DATA vpwdwkdvnx70jqfDacJxuRxFm7AnM7wlNZTmZECAPP6A5Y1nNaZHCngPX44Zkr9gxOIXjHrmXrO0f9g/pKYGOTG4ByvHGctDlWwm
# DATA ulOBdQtZWVTgsd7wkpbV7GZsrKMwKoHteq1GwTzUHQlzn3BMqKf+1rtMLJdCvlKNAOsC0Kwn6dhdQdatNqY1RvYslXDqiccpE4NV
# DATA 1sgmTXj/LUgDYPndi90y7U+0EjDpErCi6KY2Umv0OjKjcStmOj7ABc0h2GxgvkJL6vwegmmrqoZPB2jwwyorYy5UJZeapSZljTw5
# DATA HFd6w8X+cAJ+1Is6XNiDg7GcXIxJIFKGtmas7LgrBJAe36PsTi1Sp8rLyvOnao8FNWnqdSUi+J20Qp79n89nUx9Unv/8RLcx/cXV
# DATA M+slnkn3k+4pOKiF7rBOBHnBAx+QeATy3qgeqMB5CiSHNnzjsPwFFhJa4OkFAnbdDEF12ungoejsMiB+qVaF2iyPB/bGoFIYzVzr
# DATA C/7TaWPDVTmijO4XlRc4QYVAsLEQuyFrJkojNQN3Q3x196R4VGjcNF5qkiGsRrHjh+0RZBFrDaeT0VQ+nBDuVG35jSXFNHmcNCxQ
# DATA hOoJMhKVcow/ib/WnQKaNmxtQMMyB1MUj/AWyRiZ8HGK8i8DoSSTIX1FOBQJhoIQL+dgd2HoFMPblBLPoO8X9ppyPWK8kwHE020n
# DATA BNxfsBMexZDfbXp4Ehk3BkgvefnTi48BJym6+Oryo8sPMSclpLD8+PJnkGEyuvhY5qeMHah5cKF/fyBYRXTUb+OIGcHpQ8wLzFIH
# DATA vyyhnxCY6RNs9ncXnwF8E7XipLX024JMIeB+MwTYk0Gv28EGDXio6OL34v0/YbLMfwIQc7+OtfaAIUYBxEjKONzRTrt7iuaxmB8g
# DATA nJWJP/VpqE7mEW12dTJUPfj+55hI+aeYxvMjQLsSMxPOHip+CEx00VlZRY1olwVipAyFRP9kyCAKEGRJP6nrcG8giUg+AkJjOC4T
# DATA fEtOwGdpXf1VZJLOxYvYzTgqLxR+ztrCUXzxvyiftJiOTy5eyNYKz9WWOy8yufweEb6gYz/HvNMvABi/RL36JHrubd/zKjyE8Z9X
# DATA IjOpNQPaC6r+hagQXgZkMEifevmR7YyrN5dgFppLoZMIMJwCYfSgisV0zfJiQXxIGcdZKxQUAoZeX4OH9ely7cHhiX1j5NmG1S3A
# DATA 9L7AHLSQp/u3s9HRUgjdUqE1XH+ZkdUlGfdsc0fSg2HQGs6FHUBSbJqzoIpKHZoMbYQfCkXLVOep1+zh/99WEt0/KA70UhPB1KEg
# DATA rUqRHA6jWdG+L7MKJ6j3dE5Fh5UYlWiiIQW61sOK4w5yfuN0INCTnA6CuByjK2sjLh/xm/BbsdmUWCFsvaA4pRZZAxkaC5WF/IgM
# DATA vC3yQlQ5tTnXaeh8Fo31u91RjZC54aNGsTI3iTY8hLIsQCSd/raQClSte88biWQtDlMyK38kLXg6XskP0YId5m1WlJ64rFoxXVI9
# DATA qloSn0vjmcFTmDql5jOX4kJakI0tLRHBMARafJNIUgof5fJgWEbVwAjTFahnABGGfAjzudLjI3BNxDOLPURghUHsco0Vjhi34Pjm
# DATA Wa7ZTugN3nVS9+w/i536G96cdEjauzWQ0CSPwLJgYuIjF9VkXqxQrgM4TW00/FkQ85ZXLFjsKh1B8fCBvdqKrso8AKDGH5tW0Qbn
# DATA rW/KK5X1K7r6xQfTXh+EH+3up9+eEw7M1uC5gGCzIdp0w6Sllm06FfctpT3U3BtW1LVOqrDLkG1M1B+4BZ4vWO5buJAGjyr6nlsI
# DATA bwm6aWk2xcyD0nJamU4OccmP4Ekhfu29105f6+y99s5rj17b/TvybQt6fTWqb7CiaQ7XLER8iKRHGDhkURQq7jWaR3apoNkjAcMI
# DATA Yg3OSSmyoPWrchNCVLIZzFmNFKmdL/geIdi5kupBcSHLkYz6TaQvncnyvSnNFfa79I35ndTaWDOlnhqzZbdhJM8zN9/TdtIaEzyn
# DATA qFCrwCSup5ErQV3MWxiq4DBZusWVy226oJXLP572MH2umm/JLN2gJrNezfh0BwKM3ULM1DdHsyaDOZsaFXu8FsJoKmwpB2SwdWLw
# DATA hEDEtE+5kURC91+5sXdKRsoDAxdWCrneLmVzv4lvyVqDVtVxXjY7Y0LO+liZZncctMwUv8gUgrHdqHS1adaTAD5syATiOKzKWl1F
# DATA TJCBN4I1Ns1Ygo6Y7lG/fSiYGAAmxX/91463X66xp3TNzH9lgiMH5px0qQobmdfVUNBU01U9WtAgOw2tfHWmW6sxVw5fUZUEMEy8
# DATA rTZDkvdUWSlyekCJp8VwnSS0OVNuk/xFTo03DzCC3qTFnZYc3FhamiJfci+GVtaED3TmDQ0botSToJhasoVy7EbRu+Spil6NdifD
# DATA 0QhR0o4lEm1CjyrRaiSZFybS6iWiz5xdFi1L4i4eIWitdKcSM/gMTcDr9yve2lKnlcYN5d5OV3Jy8UXKUAEY4puCMsodCiA2mSrq
# DATA WRv0OnrcwAXOPwTM7W687vudtlBXA0E/hXtLxXDAduBUUkO74rlkNXGtR5F75NGMPffDr0667T5Gb2efUu9gMfMJFJkmYXfmfCce
# DATA GRK5A6CuJb4V05Mz156QVn+a+QYdtsnkA3hx6ceGd2BoARvrQK4626mXL0//ojSrcA1i3SqC64OS40tQ7pH26yu+Y/0eVXu58knO
# DATA UJnEYVvlgdi674eWSa59TezNgZx1DMjLXD+58qRi74h7GynLBR/qpC2aM0n/PvM6qXMTXP4cdI2RqRm9+PzyZ9HFb+HOiY84F0Fw
# DATA BlABUljJg7YeUF19hFrjLy6+Am0lKI7/CCrjr1Bd/gkP4NdzrUyKZiIH+w6fwa1++wwyeJBy5vp1Ksw5bt6Udwt9RL/NgSuhIZ3b
# DATA Qo0vOphaL/xs+eWkxAnIKhiKVh27dMjmP1I1Kq8dtONcN/4DTyzy9idFIVwtCwpya5xg5iDprFxZHR9PgZ1t4y8FaeQUY6+1WuLY
# DATA aLWKxptgYmy1+ZVCrLT8BPMP6pAakElyOOREAIkQV6TFDPWVUo4grWe33yEtJ4VtkfjEZln4RlY/srGx5ouwbtAcJ+3syGJjFeBU
# DATA hisKfJU5YdDyjGIT2ucwAct03Dc1fsHhlVFxgL3MmIRyGcNmIPrvbNStqYRhaFCsyXfwD7yV6FslfKsYxknBSdXcpcnM9A5OS8l0
# DATA j7A4ABYipy9xmjvSHf5oWL9tvwmkaHmNCveR19SQw2npXT6Er9JyWbIUPsc5UwGSbCxYAv9b4+fvomsuV+96j3gHp2ugo4PySzRQ
# DATA CbY/F58NKqtpQJrbqIKpmmqQjKj3DT2sZtbScvJFk6dZp41U+5uFqWq60OFnvsnhZ8sAgE/UXQK/KVOAUvJr6mmJXQLmfbFoLbR7
# DATA tFpIAa0WMJVWKw64nhK7SfWSVJk5vt89m52XA8wIXQf9dQxuRvHFv+FR/imd3jkNQpYVEuzKb0YBkymrnEtkGOUcRZhWG070ry5/
# DATA DY1AZWRQhUP+D1A7tF+JBCW+4N5AYiRs+mN890O05KEMJ2QCFOlKkXjtQ0q0BLryfzRyhmPPPgPaRVsWtgkItHDbrEF4BjkNGKR4
# DATA RimRCst/GQFc1xn/hRfVa4d/z47/Wl66u3zXzf+9srLy+rfxX/+x8V87GuYdE3V0x4TAQdp9L/4reVMcToJZHvQmkIpLOjmwtJfk
# DATA iwHzUeNl9sQW+yeEkeKvHhGG2Rf/7OPD5jIjYx/DcZ0ai1/rtlRit5LhvGdKTSXLC57l5R4AVvQmZ2TArVqQz3aMeyHeX4orPxqC
# DATA Az1ET8NF5n3p004e7aZaMTYciqTdtVjUyEZWnHyjunKnqXClD4djQFDVMEAYhK49WimtmwGHoPBVPWtTEkvxk17KBCA1M8IwrsFO
# DATA /cHG7t7Oe7GN72QiO1G9x/3hQSG+KbFdLc9k6RESaHiexg2PAUtQs4PHZXuQbBK1OoEFzpM29wG0v7a1s+4nZIaaMqFo1Zr5jpjk
# DATA Lh9YOgMad0GNAx5pVxrpZK+eByY0KMoaESE+5q5JM9ukDJMNzQbd9UYazChOrsBP20+65aA9lOA6oCAA7fMWC3bwsWBPkCeoiXZu
# DATA 2P7tAeF1wVXmPM8YtcD+UgPNvgpwbohB78cIIWVgvSIFQyAAVGZI+ljUzFtkEy7ZKSwUS3olDGNp0vTe1hbAV76HRL1ru0VRHTJu
# DATA l6+jNgYZHqHtThl9zLWL9fAoIh9S0vufom2AubcMQxEXvu6z9qGkWJm0jtiwAwietREU0bcc5zJkR+bzEG/jMMNzo+30XWKDhRql
# DATA A9Shm58JYZ3WHesyJXkDK+1hLxnVWzvKa9Z0KSgZGy4unnv8C18ORmcYSv9eJzGsF5ZRIcWCIeMfinaAwkBQckKpN+7JcOZAHvt2
# DATA +QiChp8vr5Tu3TmPw46JUFNeFr62tbm3urFZ3wHMzvrm3pZ9kChCnseIchM6QC78YnpIT6cv+GI+hk8J200vwGIKx8Ng0N5wMbNg
# DATA SD+uYkVmNDFPSMm5HxWL8gYyK4trGfEWKVYOfTrOESwTCIsBL32aUEOFIuMIDELV+ihjKXLF+AThgYwqK5DbThCDH5fUUNU1zRhO
# DATA x3AQUIhIPUgxB9CzOe/cI/88ItcyFTAeh9DkgmNkJ8YUj+eFEJwNepiwFwD8YTE/OQ8CC+pNG1D5hy0/ZsoUJzY5gGPt51DJRuPh
# DATA 1HjisFFZaIKjlGikDTI43MR2eKgp0YpBJ2uaqZRxeKlEUw2Y3tGmIB0wzw4AmSRZQ08Vr1HGdYDLnLaHSUXmQo0HphLYhyDEvCws
# DATA ebcnhWIWVmLelCmFUM4UM9aUZoZ87+GxV355aWmpWMyGT8yeoK13xRESzpUc8v7NkZu4mBPknZhdw5YDm5arIYfpCoEAHcLOXSmD
# DATA qliYmSw5l3o2JMMsLDysP1hdI9mS0pzvfs3nX94jUGIosL0DA3VRTLWAFHgoKdnldGbXHKeVPxMSIHg6GuFleUYn0npKWyG1hzZg
# DATA 7cyezhtuWlRYFMddQ1nTGneF2Ad3BekaUZXuiNJpItsDr+hL9xovQPmHzYAoSA/8d3zHlI0Xo73AnIxnZlZb2rXDgEPIyFSXI8JZ
# DATA KbBapjGPMKOlRMHhzRpexgzDMDx10tKi5UDgcVGZcgrSGkxHBzmpVMV2qFPRT5QTKKCOtDyqKPe4etkLytd8ObnKxeS6LyVuKPyR
# DATA 9texhHljo5DPmunTs9ExMKzSgJ8CUySqyoExYJOz/vaK04swPI+WBXwHnVndU3uAWu51TDwu/WsxX6R6kMfn8z27QkS6yUEdxSQe
# DATA Fvb+TJHxYY6dTZmnK7NuHN5tY46bRv5bhuXn3fDz0cx5+/BvHjCnxleHn1FeAbpNhAG3r3KVMLzDlZZxXJh5uXDunTmuFi95rbjS
# DATA lSLvdSLnVeL6rhGZl4NruGPMf79I8fvT5LGQ8yaS/xYSQAkxkST0lQPzX7i6ae3IJX4UrDRNcAfft24nWVPiGKoyZ8iV59cLYVFS
# DATA 0yu7rFEtSD7ruiKZirX1Q2pJcNXdN6U1rZnKJfc5OCMsn0h/KMw/miVeIDU92niws7q3sbXZ2t16vLNWj61AW+mdxOFHI4K40Uxd
# DATA rK0uT4/c9TK5/QjSbBAslGW0xNMNKtd6dC5pmwX5oUfpr9RycO2UCcDtpNK/PdrYfbS6t/aOb0EE3Tq3L/gyEjcdMNLlilaHEGHz
# DATA r777oGQsPbRR8yBZoAV5T0RXO7a+yLZRB9rSphkL68jP6EYvmanRUwShFZSCcJXyCK10q1236WnGqpPyMtE5DNyxVD0Zx7FAZdc5
# DATA czdA4jYyItd36utxOm5pnkuTi4STZ9Z26zs/2FC78FUUKJJInP9o9ioTMpS0fNFpnkAcnJiC6GA8fJqg8no0nSSVBU+yaQQil26G
# DATA Nk7TSycZ0rDOzkx9BRO+KxCknFVSCyMeyJx5DNDcEjI5EAFtCR9pNQ3Ew7ho6pHkRLbVGfcavJ+wpyxYye8E2WJuAM4VsOBLKmm4
# DATA IsYk15ycsa5rPYDm0ZemeTxwXzGtcxZFrj66v/Hg8dbjXVqSvdWdB/W9eL4cgcbYdaLAJRkI7/EuJ9cWCg5URYwhetVAiJ7yBNBW
# DATA JH6Ed79z5SMzBUFYiALc3mB6eqDUGWixRj4SMTAaY7BB628qWBGJCD7qjgFHIUFMIUQcw02JUWygMVJma/A4wmzbSiTHHnDbubUS
# DATA /0mUEZYl8Dq0Eca28uyKRmPM5HMFhMEMmaBsFSGrSkDtyeHIKAWrdgD5MgfHGrZ3WyyfuH/j3oLFhR5xIegUf0wYOtgyzInGSroA
# DATA eH/pTmeAU0KLJgQoZxdpSsDP3tFRF9UzG9u69lMIuASwzqiN/axEm3hCCHEO6Lg9MNwVIUdoF+AKg0zCkSGd/a21L972nomKZ2gg
# DATA 0huYpT6QAql1u2AuwmekI3QYP6KHZ02V9EUHXczsofFqKg/jCp4rn0fWCSiHR2fz6Vq9UCdMeucHnqVd82cCUikdwGytx/n1CNCv
# DATA RnuCT6oFgQ1GTj6Sr8rlg/PqSRdZ7zg56Y0AsXZAcEfyotVh/EnPshQ6LcxZDZ4ZukDo5MiJ9eUbDwIZ3iGOog3xvK3JEKnFIIWc
# DATA ZgK9Ka6ANLqQguOpbD9s7Km41h+V/D2ckj4toX2N/LSMJ8OxY6tUfXllTvuSW5UjZ2tE8HSQ0RTPwmIxi9cFBVFmmJK6i5Bd+Are
# DATA dUR5Acj9WcD4/NCG2fEzm5lZJYiC6bEZHUqPCvSHsqNSr8xcyXZMUh5/YoDsQT4NeaPI29f0TXwJcU+PQop50hHOcN01zygpifhr
# DATA mRVm797jXPQXBpqkVjK2bU4ryEuZ2rjRK0T5E8gMW8DpKmU6dbqWIelh7h+u/qXHu6R7aUqlNAvPvS3kh5mTX63h+mpculL6QK+E
# DATA GtZimHSOKKFJNuDLO+vIl16ihrOZZ9zQUAwWsdooMVxPEHvGkHC9l1C1Zjh5piMrYGpdXZAfg4eIzHxsj57PnGCPZp88M/1JcnmR
# DATA 6FGWVIfi6aD9pN3rtw8IZCVO00dfy3UyXU1N/cLkidTBmIOzxaOD4bBv+qerK0lGfRS9XKVxNqrigtd0/NexVt1N/VNWtdr/J5Xs
# DATA zwMgqeoW3e6cMSSMAllekZgmANbAOXfxiDgdCn43HPQOMSs3lyfIrhMAtPQKfVdVEQLRCm+XubeK7edv3w4dz/6dLhp49e/+hilq
# DATA aWOsSwMh2cgV3vsZOxNqc9BKgtD4KUOy6vH7Ye/7jG7YyB1Z7FhjgUoojEz16ur6e8pHiE9VS4Gtwsm1zlpHmGvhDnEOTHjtrvFI
# DATA crP+UFyn8+urt7brZA2x1db59Owa7cHqsextSo8oYDlLMgHUB1s4cSSSpt0gBuFTexIZAhvFCsRhj+LN8tKSQpw4HPaH40C1pp3Y
# DATA ILmsvqpeMFiFQrcI9FEumNT5FH1Ry5/NV2q84qagJbmSpCoVdGGe0oaqbyJuLKTpAw2eXF0FbopG2wmEogC6Ym8iyrE6EKCowITY
# DATA HYHGBzOXSmXfLPngzxYD1oZ+1RimIVRX06gSuHLJwjPtLGzmAG3B7sbmAwnfipp7pe8zSZHVXVsYxwiWq067D0YiFj/BNIiIkrhO
# DATA HNaSVCKp1Z2ctCeGXgGWnmvEmFGgAlJJHIMqDPUMk6fDsiQIndFR2lraMhkOkkSFcS07nTOEak7VFcBdaU0WI1FF9KpFEGc1AMEU
# DATA v8VSXqUVsIZEoWzqUm4HFxoiAB03XZXhPkF+/tyzbHOLtqsMujfJXgbCCa3ftCqAto0jNplXarGfaKPV3EuouBpGz/cHtJsxOy/P
# DATA iXefrN5eWl7aH5ybWcdPh+JSSsmVaLANHlaTuvJEkP+pNXe4IUFxzwmKTF/ZEmbrY1deqgCQW/hEBB1rnJqAiMszCA2+QaCAPGF2
# DATA rUjuXO9id3K4iOUWNYGQig7IgYZYNFPEKKrRn8F1hYZlL6GGP8ZgYsG7ajINMDQu10WzW1WjXPJrITJNCbzTpXDOBTTyDdgx2jql
# DATA nGQMsj3yWyYy60INSYvSnZ8XnSxZ/KZ1mcHcSO1T6Q1lMq5A9u4UDvbO6m5rvb5d31yvb+5Jfia1OTkgo9My1FNueiNqsBxGOw5n
# DATA qZ8Dq1jdVeeAIXbhhps6ShWXSy9V1dD+1vkYhRxh03af0bHoOAdsSMG9h+LOKS5wb7LHkjwlIzFDpr/6q3YGj4gliOgUMpWRciWB
# DATA a4Bg5O1BZEwinsNaaaz4BPS6iTfAI+U01TDyEJnrALMO1TRTq5ECDdQSD4bx/AjLGtYn+7X85WfDMae+aQMy25BrdO6mhuTmUwNe
# DATA IbaXHP7b/RZ1wI3INbpVJAuO+q48FJ08SqpGFWifEuKrw3uzqtP31edAFVUzNpf3mQ7KhRLnxdD+OWd/MEAN7Viw1v/xELepJJIb
# DATA 8lazY8wl6ECdFAz0ojCol4OLm7I7MkhZ4uZi0tBYZfDutthRy0XuU+ugYjXI86vTnnQ9Igx2J+RPZvJdDXjItXrGOG/Rg1psf/r5
# DATA fnzTOwrnrIfSV+H1AUPG/Qr55M5B8Wa6tQD1F3MZHnfqj7bE3R21Cmtbm29v7DyqO+Ab9uauOq7jtN/tM9p+w1GCHoXloJB3OGar
# DATA 9JAymtZWVvKrtG1ymstMCAq3R+plFL+lIVw+5dyZx92UPpJxPWdTRuc0ayimA4Aa5SXLKWYmVnGmz/NnTtkawVhZlTXWEloANNK5
# DATA T8VCLh631YNialwt1xggJb/vkL0WZAkkbJPCjZ/BIOQLuc3grIPeI4uY/YNcH1XsdZqGlWqckSWDK5nAFQSWohA0UcstzwGpL2b1
# DATA fgBXFYJ2iIGGufksvNXgXjZZyDxTMWN/u/LFHK1Y8+jU4wIEp4gmgSaMUtMBXbS92A26zNjoBRxI5Bm8gpFUmaPkkXK+CbQ6ODbq
# DATA dJ+rcCTGTMXW/NC4mSEZJmxuNmQuzKQLk2uGEmiqVxYR0CV2cjqdyqPf4JRVL+2XYoxV+bYNjZQGxqEl4pzSuO015crlikRfEgHM
# DATA 9Pn3RfWi3Q4rmkw8een1Lqsx4gBCCDsK8soqYyottLxuuoZStigz6jhtLUvMqbVCebudJOw4KgmCwQLxwnMovsNMi++oz0E8wUNp
# DATA HEjEMuhs2kqdnOGf7MXUeh45ufwyivMurOuaLbNtsc3VCu7Itytk/HdkujKLbkP0d+yGgpDj2OCJphPriOFfrHmAZxQRBvFXSe8n
# DATA 3ehvont3796+N483en3zB4YspJ1SwZOjB4rofmEc/30gDLxWMEIDys1b+5Xs78W/powmWfo6iCWpPPIQk5TDZs1y2DSXyXHQtA8v
# DATA yphGdC3zga093t1r7T6+v7u2s7GNIUI79ce7dR4bqEOoasE49gfKovdy4TBk93RCYMx4do5LsmR2u3hRS8XykZ/e+T+tmSaHapGW
# DATA MZyLLmhXybKxM8SEBtI0LzCZE23tTrRUGCZ6N2C8KGO46EKiQ+3Y29f1+aPg15eLos53y0wJkEuZGx+RgzvTkB1pNrgDTQeC0t4J
# DATA VhhUTiSNGSMRd+TN+hpv5P/6eGPHvS2n9cFzPoCl6eQB67D1/XNnLaTXgjkLMwU+LfndfC6uWlXVZ7x4BRJp2TfGFPSQYA6X8/OM
# DATA nGqpiwrJnHNsHM95TE6WEDi640mLeW2LGWviRyYTuyi9RLJB15qTPvGeecBlNuf+y/6R0GACahq5eJSHgOtMJufjMU3ED6g2JPoA
# DATA NryftDrwHm+W9a13N8XGX6+37j/cWvt+fV3MljjpQFjHWsF/HkzH+GXBpfNQbk/9e1p2zxSK8elCp9WTh7v7XqBoZgo/OgZ1YT4I
# DATA iukZ4ubyBERpzNzNNEHFkjsU1U0jxRwfsFfJGZhWeyhzJN1seVBoP82XaCqPPe/PyIaXvbtzbOKvw6p1dSvV3PawLKvW15SV8FU4
# DATA iynjadIVqyg+9M/exEufEU4ko2GSLsRn06/Dfh/ai8ihoLLwn97mE7JoXZ8t8fqtg1e0Tl6PLdE6/q/d9uUfvTdvFp7HrilMImXP
# DATA Op2QZfpCjb5ygXPGLIta/myVV7e9XcGukGkp+9rzeAWdImclnjSdIuezX81vF3sZc01uo4WfVS9D/e6HVPgGBMteZv+WZYDjypVh
# DATA DevJ/3qasXCuCU8xMRpw8i9hPLuaGUlmCuRWnIzLmXn3rsM+dNWcfN/aljJsS990wsJURmfmKyS6mo5tDaMj6OvYvxQUTyqVit/D
# DATA 4RfSO8TVUhbc5oo6/tBwOw/ZDvwbCYJBKB0pucTWyCll+OysFktgk3g2cklOuBLGpQhhUixc150x19RzSKRlyLBhZHJEHQMjtueh
# DATA 0h4cngzHs5041zd26muAYIE+JPVH23vv6TjKnoQHmMOWYVlllFQnISWMwQiRHwHiigYoK7bzEn1GWwk47aoYGUU6ygc3XyjMztYP
# DATA jUqJJI3wdhmrHA4ctvtS017tcqRufWkD3Xq0uuGpKtFunR/BlTTpvf6E7kl9iJ2uiQoqjCctL568imjVkCsq43zRomYsEQOP+rcw
# DATA 8jPH7vST6+5F5spJ9AWxcn8rqKNV/+HG7t5u7G1FUt0wq0lXvRD7s/QuvSNr+D6Vmx6/qzqmZtxlnhi1x4cnvSddvtlyXeh2Gw0H
# DATA h903ZQJ6Q532ajQdIHBCV7fYg6wx7QHHYXTBmEKJYw7GsO21ky+3l6aSUR2b08XaqDqXjsZjC9kgCc4TYHsmdESgmqsia7lIFXhO
# DATA yElblFf4qeUMpstnD71EcFyt4fvGTOiXD0/EiwV8r5iBAW6lchNF+OjQ+vuAor52MpmMqosa6L16e4lC3UKFYZnlNqiMNUxwSIfk
# DATA W6hLZr8tQJrndvyuEZ1YBc8qQfNJGfwyR10KzhRiKqpPqlHDcgdRTRUdxXs8QlwgUf4oXl55vbIk/m+5+hyenmOIjKupJ6YDbzx3
# DATA wCJI3CqPh/009xK3puHxMQU2P4874x6mIyYjZVnqgIYjqT98Hp+2n5XB9A6FlpdOSQf5rMzjjW/H524DFHN6eNI9fB9rmIi5g6HG
# DATA a4/WUboUVIc8Ff971AUkhRu87noyYBYW0dgqZOVFqvNGsSK4z6Awrv2NDDfHlKjjyvD9t5aqy8Vi5RCBGQpFp4T4iZETRIVCooGu
# DATA 30Umz4HN+oHgbcClxIPlFQpGHU9ao+64NwRPunhlKYnPz9MOV5jxhlwscY2bCewBVzv6aFuon8sgd8+JiJbFX2eKjtdd4+PA7Rs/
# DATA lsESDMGgUmdbahOyP1tvPFdviF6cq7egS5A9BxZL+xvyELgC3TVXtkhT1lobScdVSTH7anFnRW+AhoFdRp5ZTIAeVlcqy8uV7wgR
# DATA ZdQbdOMcTEEZPGF2Hmyt1+8/fgCFT8X09eDeNjkc1ZZinEXJD+I3lqpvIMO7c+d2VfzP+Lg47YyQimVEXIjf6GlCn7BqKDKtOh4q
# DATA mbIMYbDVRfivfkYzU11kPbDlvU5zJrtAM6VrkmRh1oPPzmfxZBKmylKYEpcFV73/9bjfOdzL9i+uIphKwacUx4TtRgH46xIYXtGC
# DATA rKAP5y8B05PqEWhq1DKVoal6/xwa1M5sjYK8nNm6zaAiKrdN7NyNbCJkURtSjtGeMXl5lU/6cYKgQjKpb2V1fDyF3bqNvxQk9B0o
# DATA DFotsXqtVtF4syLou9XmVwqxinAHmiXU5VojVvr0soaBJpAWdO+PCcpnwpce1mRo+8t03FV8uTwd9/kXvg2UAZgcTzAQq9TZrfwp
# DATA 8aoi6IXhI/AmWeagVWRe06RbBr6jv1FNJBu5mAfyKAxhNjQzZqZcBvIVpSEKt7aNKjDpAGNIl6aTve1AFKNEj8iBqQl3rSmy50OP
# DATA WI61d2qnIaWqnmGdbFWhwZEBxQR7CA8QxFDteix+SdCkj2XxD5RONOIUfKvYYApBSnFRJtBrrTM9HSWFIMA41ksaDvxo4Jnjd5NP
# DATA dgeJIK9WOzns9RhimmX5flYPu7Gl+EWjOxYmJZtYAXQF08/JMReDp6/By0neS00jVi1yelCytV3gi4maK7c/RbUW6lXHgqenXgLF
# DATA z5pivi/gZ2Who5dSnSYDg5qxFritM6hDAoCp3l5lwV2ekdGeC97szpKhb6P5ZuXIFXplsK2MDhl4wW5f4OHVG9Yc0gQwCXug55wF
# DATA /mYQZmY/JHd3Ry911/O1amwaVMK6XTF8mZUqy5hI0HjEeF8N0D8L6VAk1o0TzoGhFs8erjwUjczJrPD3FhadNjt5N2J2s/oArjqi
# DATA L5guspuenxHN6op14nsg+soZOqVbxfR9Qu6VlNoeYtosP8rgYVs8v8Le0cezD5zk2SX8UajplCaKxlIzu0FDBEi7WxrkLv3mr2O1
# DATA tPjlDlWjGqWtk6zZtJRLhK1sktOYW0LUFR1rodmo1cIutVqwD1st7hGscdI7HkwRWLEAH9v9yu7Gg736zqNSpL+/83jbTDRPz+lP
# DATA gSooRZyK5WZL3MTOtK7F938h2Xvhys6fJC7sniWCVuvQinblBA3L8El3NO4e9Z5l+H/aUL1Wml4FapgrMWage+IqnGBGdBftOV2q
# DATA ET26+Ofo4k+XP7349OJ3F1+K//4huvzw8iPx4IX4+tnl/7j4NILnlx+JYhdfXXxy8fnFF5e/uvxHURR+/3V08Tn88gJf/uLis0p0
# DATA 8f+KMi9EdZ9dfgRvv7j4BOq//NAqF8H/Q8OfXXx88UKU/PLyF9D4fxdF/nDxRbS6vVEWT78SdUFLL96Efv3s8p+gIvH8Y/H5V+Lb
# DATA C9EDp8MvsMOi/ovfX/wRX8YKKu4tm3S4q2tr9d3d1turGw95Qv5N1PWV6NSn4u/nUFuucXOjf8KX/yDKU6ORWd3lL3FG3tnb294t
# DATA 63kpRaL4VziKn4kqv+TPvxTP6bUPRYO/Cs/eC5i9yJwoZzoufyEH8Cfx9UNRCpboX8TEUTHo7Oeq+9acXf7CmzN0WW+9Leaq9Qhi
# DATA e+6DwWjjB6t7dZy6/y9l8XCAot+/g69y2b+EGRAPgfJewHjJyoKDg07gI2OQS/eWlkTX/x9ZrZxx/P5CdFyM2OuwNEjqjmNHHRL9
# DATA 6uI3l78Qa0s0OA9ZRtg9nDSczD9yr36D4/1UfFy+F32/dz+1Yzo+INCvtK3zG/Hh99DPn4lyn5XwV2z+CyDMz+T3FzyNSIDVCPTb
# DATA SXWRfQ67z9qnoz56A3qdQwrlrlnM4v+iFkSvBKn+FojH7hk29qmYzZ9hwx+KwliXWDd+9Qteri8ufwmU7laANPonHMkvL34vqvkD
# DATA zkR7OhmavTxPZ8qSDaILlebQQn64+FdRMyzTC8ElPvMYR2Cn8GL+HikQduLPM7a1+Pg/o4vfiTX5KdL2F7gSn4tSXwry+ezit/gL
# DATA tf0rYGeirs9xeSWVCa72C1Gl6AL8Kn4TRPlRBQ6Nv/r235/fv0lfyEBnX28bS+LfvTt38K/45/xdWbmzfE8+4+evL6/c+6to6ZuY
# DATA gCmo3kST/4eu/40bN9a64wmFYncjdlICKZzzymrjN+kWu0+jHWmJk45eFCaBQdu9U7zPSm2w/E4VkS5PPoP7k/w8TBYwjgisOf3e
# DATA QcSP4XIhi4xVZVqkVE/O1EfBQkdwv1igClk6lhXSXbpkGbZa9DApRXijYSW3uAoMkqRfuAkXgxKCnHJY7lG714d7GzPpWiwkkU+B
# DATA Rwpe91Pkh5IXbtfFRQA4r+C5n13+d+a2wKqZV7I8BsICHhxfQUFxMpLIZslwnyGzFU18BFWJUp/j0f4idpHpDYFbDL7QiHkk4IcI
# DATA Y4FEjpAarQZDEpe19mgCoxlOJ/CQLI4K1fqu4faCOOJkFzgcdrKyyDkzFEDSrhDGlXRm1BTYGrV748LJMJkwnIf+qUTJg8ylS2qx
# DATA 8gck7yv5JttbxNvgm9Z7QhFCeFk1qiyyukZUbCDm433OetWOsQcntkPESxQn84iiJvF7vD/YH+8vxTNVtHRhQcEHiISPaClfCpEi
# DATA QmEOhEcQp1l8FLIH3hc+u/wHIAYQMD/GVwSV+HmmRwaSBIzKhwBYXlq5E93EPzM7/O8+7bFowBSsOg8iiOy8GFtZip0oyX1mipZC
# DATA 5vg5CJfRo959lepvp9vuoCdUlAxddgRL3/3xFNxjwDkcXGinCWPWShRjsH0ADVUUAbSI0MUa4yfw4hRPSTVxcAYK/6JaaOspBbMw
# DATA H4if3V36DhrjBkPwc4BP6JvRHaBJ5Y17d9DBBhmFalaOakvUsrv7UEabJFEHM1YhpmkvQUwC8BWaMG7+m2KbgJpILOTgJ93xUGY1
# DATA oOASLk87ViWsOog7w25C+AbmtomlI+TMkcDeEd/05rPHkjPY2ETl8ThlkIxAYvwE2CJQkSOb/xb2AtAW3eheZLtuXkf9ig/APOAu
# DATA D5wVBYsL6TlDW4j1mwzate0917lWL79Oc6yVfQeGexBI+HTPhKvux3BKGTMquIF48gKvQC+8u0kOTvmN9IITSpEskfSJBEB8AIOg
# DATA JT/wdzoifyINXK9GsE4ShiGJDoaTk2hndxU3bH1tfXf1TXFAcYqcU3ARxF9Ph51pv4eYOQa7Gk0P+r1DQDT2iED8JNiYRQ8hfsPM
# DATA LFDTSL4ufpL0NGpDqhMy/yZJVdYp+aV2ODY690rNaSRzV/6bp4vQ5wYcB2IZvhKyz0co7HwkdWOosAsJPZc/k36YYK4NTpTeLWhZ
# DATA 75CXgDNXlU4XBJmCl8pI1FXBYrDIrcmwlYiCg05SwAZlcrAaJQdbbkLqSUkYlcHwaUHSRmU6OSxW4JvoxemoMIN3obz3eYR6tz/Q
# DATA LPAVPyT4wV39n+C2/iWpN19c/iOqJD68/LWdBSlwBqogktHZbIHLsHylyV76WL2aGMfL2QVTlsQQcYI6FmOoI1F4SEbh3AhOF/+L
# DATA pg5Fpt9ipxJH9kKOomQvQ8hSqh4xwR8KGv4CtSJ/iL2uB3yCQ17AxgueHzDMGdB1IYYcWYcn4sSpjLqnZD/qPYGEnfCVBZR+R+ej
# DATA Mt0/sBbDekJ5KGWri/CzBXsyV57ii/8flV2f4uH6qSXogQBoy7OmSOjOqXj9j3i5UbOKcqIhz4oBSoT0kSWfUa/9qOGA2cTGBwQB
# DATA UkzQT8Sex0kizuCMuT0ZnvYOuS134lQ9li2EzR/5mxVDc8NOs1bJQCzEupKUqLmRDGTjLFY26aWHknrDHjnjdKPQ7MLokyTLy2RI
# DATA MvEpoQpCUiS+oIt9AvrOEezxGkbfkes8whAf9Z7V4sqkn5TjwGoiXPIwqRx1gPMXzEbipwcxGpYES++2T92sWfCMDZfewIwSR/1p
# DATA cuKEAUJ7ydngsCDLiDEMhgUjmnuYKJ98WnQMcqd9CZGKfWMIyN1QYkxdK+bRCjYvKZx2JyfDTolxEBwEPjNFORWwostkJnLjRghP
# DATA /Evhvdtv3An8DPws+i/R0nDp9dezeOz65q7Z56rgBeIo/50ydhhXP+CmG5sbinFEaCOQthJkC/fEncrBHDNVSRVCWmFXQw0pJjHU
# DATA zFeJdcBJPzguxI3OIGnuD+JbOEzDO0OuV7ePGakhCYZyWxXvKB+97vi0N6HQ+8Jz+KV12B9OO0f9Npj0Rz2yescIGEDrRl4IqhAn
# DATA /KF3jw+H9Bq/pZYu5VWZAoL6SQkn3E50TznJUaBzIAYaiSjM0RjVKnnIaAkkP1XaSLb9BN1RxIwCi+MvY/6i8ndQJRVMODErv8TF
# DATA PwNxKMMtUZE4Li7/gQT4L9DQi+fPb9gA8iVf6AQNlpX67AVZMqFI7CDDmXB/cqwMz5NbpPgXJOlPL34vGgOL1YfaAPczPPCMzWC1
# DATA z+zuKiFEFtul2iBEt/KjYW9QOIqfv38O9vMn4KVPrigla/pldo8Kwipi7l3mNeBsbkhtSEGlSLKdHIJgSAlnUzFYwWznR2zFCAA1
# DATA EoOOYwMasnJrv9y89T39pGKCRzafr5QgcSjWNlt8SVPZ0qbRPP1EcAb0b445QIJ6G9/Cv7dijIVAqpcDMdPE4mr3E40Oap+5unKv
# DATA uPy4+KQ9Xuz3DnQq4EXxeNGSC9MKGbKizBOkuCg1fUuu1C0MAIlvidduxX4ciB1GZuQdcrUdxthEzQmpo/NrTxwfsehWDVnKLeBi
# DATA RN1YbTFvd8szEycZTkzmXcMMkpFu8bRH4DY3lql+xEbA2nWKvgAJ6zwq7cPTbrlBxNtsKMRTgAriCmfzGodoBddBl4c/wj3xI2R2
# DATA f7SYHfeJxALqrB9frjXaWCJToz3HZlI8EK3Pn+AV9bNode1RXal7EzR6i8Ns1D0UF0SxiKQzedY93MWkNj+eDsG/MQKdSQd9HQ8n
# DATA pJtJTrr9vvyd9CdCEGyP6BTDgegYyf19oKF98S82Iidv0MMb5rPX4Nlrr3EPDfqg5FTcYf4bFxclLdyKZRChnSA1bjwe9CZC1lg3
# DATA IiF2urYhbe/hrnlH3h+sHglZpsYRX+UhiIhd9rCLOFyaW9sfvNuG0yJYFnmT1RkOyRH92YNAAiEkJSdDUe7xo3byfm1JSHf7AzX7
# DATA tRuC0dGc3opv7IOSiA+qe3fuXGGCcPPkmh45McakiH0lJq3dhzE19qAm8dbWYK0t5PBOe1y7WRb/Fy3dLi3frS4tVYFPWUPfEYQl
# DATA zs2fdDvr3X77bLd7WLt9D0ptg1I+gctAbSLOWKx/gyybTZrdbuf+WQ07n6iJdeYiEBpzpaiYXAExEkuCIllGqNIz5QwFdIDxF4Bv
# DATA Quq9yYmK1RxLSdbwVW0YoRymVlp8Zb2h5ctKpzoGslCmNytMJGGoQBU1Bh9x0Gaui5EfBXJLWeP8H6VMy8GTNZlZ2S9pcf7pGCfF
# DATA fQuUVqNwaInjjqom3HBjdrVd7Yq0Lrcrlr6rXUGNV9uO5IY+mT6wnrvy6MxympaqutnNmK7q87VpkJDRtHEDbVekMChq5ltou2KK
# DATA 0OGKnfBUEjTNkbCoadZ/5WEQeVetxLwwb+rQFh/pJAw5CjOYpAFtTS7OFYJV9O+KKSTD+86WRF+Nvt/tjtBSKfGLInkU440bcnoP
# DATA DvtTQDuPwDPjYDiJk6gPaAR8IUkqfpb0RjzpyyBS3pZVYzKt3UzBnjwo0xhe0UJBkbe8VRb2pVnGTpdJBwFPkwVCGVY2kaBrJGGe
# DATA 9JNAPneWX8BPiQDbjJGg7GL9Cn0OYTwFZRYyL3x1+Q90fbz8n+SYgRdMNM7DBVOczE4KIHJDF002rM40i2+aP0FPmjncyGd4d4fd
# DATA q+Ho9jytLcXIlbyvwfr+IwIswQSurCIjkUy8/KQH1xWDH+iUgxKBpBv1h8cVx2U/vvhXw7FFzGhVXKAMv0aE5NO5R7vUdz1y1u3G
# DATA pksMOyyii83G5kZJO1SI/2dzO0TswkBqRiq1dKfL5f8TXRSnR09bx9P2uPM1egFm+/8tr9y9t2L7/y0v3V5e+tb/7xvy/9vrgm27
# DATA Pe71AfAhAUML5A1lHKLHb78rpFjMpsvHUYn0770BJZ0FS8SYEkyfZbkAHh0OJv05/P2Sk+mkp16geJn5PAD5O2AXSQUXOuxQhNcM
# DATA vzly+wt7x4nD33GUu3M32+uiO3hSe37z5jCRSQLE+fpwrbX6EF3m1wyF70w/ux3yaDTOMfAR+4Ssmpcfwm1bR0B8Jm1uGI4h/vtr
# DATA eCheEcv6ZhTgp0dC6HoKOFUXH4OPDMYT/OzyV/FMHz4xZy3jOJT5QCQE4UkPzZTGJG+j7cZC17KRftl6DW9WnrYFg5aTfffOUh5A
# DATA TXpzAsrqAfSomJ5QINDI8pIHs290fo9K1Z+NbLQ6Xdn7vX7fBZLUrWSZ02xDGt0ytYJJ2nFStdM+fWTrp8EUi9bXj1CHDuTwhQoQ
# DATA EmSiLdwvYckTx0zQkgdGNTJ/m/XjiPNZ+/6yjH3j7sFwOGlJdloQ01ZiFdnhRFyPxCYTEs2wLySZGqtcPNVvGeZa1gAS0HTQm9RS
# DATA FTTei4gPq1VZmvKo3Wuhvc8tP4ycFMjt53KvOG2P30fNOr1EqC8ElhGz5nEP0fLEdJfRwetHwwOxwcWgAZtvNHwqXuoPkwSmr997
# DATA vysVleIuNhm3B0kPjj28WLqaRzGLL692ZE4AS1dKU5HhQuEmdE5v0Q0xa1KHCP1RqkJTIRZBnopOj7KyTk7q6EdRk+k9aAaLlNZq
# DATA f5CqN7RrNDWHACrHsyIquRFxzlxxFrYP+l1Dy7g9TCa1xWkyXjzoDRbHp1H5KPK6YTWTpqJDRKjyFC5AhprO0FaiR7yxoWJKoS7I
# DATA Hq76UiXmlaIux7SXKpjn3Fon6iWkjUChSbYq/Xn4KKMg3yoT5wxWgEJ5tyMPyFJEQcuiaxyG0BXTJ+7h/O3pSe/wpEYyUwW/lKRU
# DATA ZiYOE68TsiBmnyJpiI9SrE38KD8BCKN9phNO8NFTUQhbKMTii21mEA+8E5wrtI96dmiu0Vwjn5NIOU3fHw9/qKArXwLHASUimSaQ
# DATA V5ym3LJQZLTL/cyoMVBfiLf9e0ikYsenrzga+RP2kRI87U0pPRvheH+iWOCLL3kOpS1ETS8/KIs5sooIonQLiUf2SsjKWEOiSs0Y
# DATA Fkc4OlxbOkp/jMMi0VI9BMdNN7CY5kI5fvgD6fSS9vi0BfwXPCiYVJHo7DOwGDoEGbJabMYINW2Boy+IXcqsf1XwGFm/TCUHsgXo
# DATA 3ECFIYXgSrQagRwnOJhESR0D6ir68YKqoh/12AHfYBkdF/L2cNjvM8BSuYynMfaNeHu5LNgP0VwNcSE1oxO/4QkDaUVGgnrOaquH
# DATA h9Nx+xBtF8ugLaONo7ORS07VLAZTZ8idZrwAC2G8MWv/eLKNodHEzop736mYr6cn3QGDzXPwWLvXNzSX4c7YvTdNqhlcIucuTiN5
# DATA vW3RLZy9kH8qNu9nEP76sU3bF5++GZF/Evo0/0FaYFNFGOQH/IN8+BVUAWZScIpGD0gLjFbtjELRni/zSGLsMNwDgFCnbDpfO0Zb
# DATA TiSy4LtMSzHcIcQFu6Z6tFMHmOv1+k4u8C+uhoaUVPhrY7naVFhU8ll1uQlqV0DZj5ukRzR/N1mmrJVZJgWLcTVLTcdsPkv01U5v
# DATA Ly5+gw7uQEW+ZfxzpeUvem588aJYdkdABx+CSn94+L53LwNHeIQwGfANUnzbaq3t1Ff3og/oy876uzvy8+bW21sPH269a0kqhN4v
# DATA xMbxdARQOBKf5GgMtxfHsRWx8h3wk43NPRP7JBsLxcdDkWkA9ButjQebrtL2+92zg6EQjzZkTwvFbEiWuXoVRmgxZoUN37OvpbBM
# DATA xpyBAkzcNsXDAvynxE8AWKVV/2GGZtqTBTUg2ctbGLzJzACLiZUQgwKO+B+Gs76Zzv++QjSEy3/AiBvilWFtVGybPcztZBg+5rNn
# DATA ZIDdhE0OZqvK6GDaLjCY959QrfaLVB1aYIBSooj/3GwMlKim3D4GV8SvyQSQqf9fXrp7785tV///+tK38f/fyL9XX1EXb8hAPjqb
# DATA nAwHtxdu3LjxkFO3QyYgohLppFaBfcKp3imNO2Y4QDg4yGswHk6PT1AiVFJzbsPASTsBg4D6eto+JEsBAL+gHgOOHPoR9L6AzLID
# DATA McHJ5B3BGvvXAS8gREj1GVytJtRsuvEBeIZlbcDGpuO+aKsypt7JNrmzJfgZDo4F1QHiPUYr2uEBsYmDvzDm+QJlJ0eDOtvrW+jq
# DATA LyQ5I0fCwtrDDbgx4Zr3YYFJ5SIljHhhbWtzTwhi9R3A2trb2XqIxW0xBJSp42E/Xtit7/xgY61u38EYpA4pRqkRFx5vbuy1dra2
# DATA 9rRsE3IWW9h+vAMpPCARaUqd5SfLouW91Qf1XQyRQi0GZ3fpDJ8OUJGDkVKUZJJhaCnrRcypPc/4BXDm6A3EUjJobe9I/nIoyHkg
# DATA XiguPFr9Yevh1oPW/ff2sEkjbF6pbSmF1Hh4LOY64ew4Y7nSgqAAQxHR7EtR94kOjxG7YhvCJ5OT6ABMbGIfiXkYUZmkxNk9pFwq
# DATA xegEr8ntpxGToYwEhz1G9zeiuBooNVs9yPiID1gZRVduO8GGlUcVPVxg+yjEbF7xRVabGOkEWTvDLhyiPZnFXHZC6h90oTSFjVHf
# DATA cVcGQvNCi1pwTnRSH86hRatOOPJwxex2fM3NY6QbP7vPg5367q4tdjsDphwpcl1RpSDH5eTcHAxBLYYRoPCfQuD+LauxZlhbDVjy
# DATA AeTzzeHkbSAHJ5rMqOB5jLOE/jmUWQP/ojq121kFjG/RI7hRIyUBkjqCpDOUS2JAyYt98qQ3RF2cbKDBtTcVegG8JJiF2FJdTEMD
# DATA PEgQaiK1IQAcSF5NgmDBfKh9oWDjPRXyZaKQCmhNK2BAflbAliCC1noqO1X0R98wRtFsyILg+nTaflZYKuFSlN2x6JlpFr0qK8RZ
# DATA qC81nlH7tZqolV7EbYxrCE5pEKKw/2xpqbz/bPlo/9nrR+LDd46anDINyxbFHXRlqblgD4IXBvpdCDy9FTWex229jlgTwOgTE6GC
# DATA 4jv+PW8WG+WVO1W3Dc5CuEpZ5kVFC6HMfZjTkN8J+bRSLS53I/+uqsNwfF5gO8ZjOU9TG071Gtwvszeow/OMjWrfMNSdwvSwkt5U
# DATA xfQ+hnc6kq147lCxs5+U9mLU73K0lZ6w0QnCpLP3JxeJeYLhlKcE3aojNuv1uapn5YZsA+Abnsni+ZAVQxPNJW7mWNQRyO0HhzRX
# DATA aW1K138PsFqJqQvOrd/G27p8TPPWwHmrNoNpGvUUoDtKgbd7Mj0tqEobWGEzs27BHAozeUTRTzWKzhmqE7VoqRp0+XDXijOB9dGk
# DATA CJYX5TPX6SWjfvssamNEXRtyM0Q3liIGG7hRcf0PsknW8Ar0UtkKUdUgZX14eAQqD5INmCvI24RkfStalj+siakHvtPvDgo0r6EM
# DATA Hki6uxPMqGGV5cR1TP54wcYm3LRO3fEh8bflpaXAO0QA1LmbWGbRbMXtUmIci8aW0Y8p/YZkltUwC3Uq7fbbowRSnOBqiZcsqiwY
# DATA 7RwJckhOqCGSh54CEQZ7gsdX0RsBRISfQkd2JHUZ7cpH5nHvHynngp0f9gUpWPKQ4WQplcWCWIjxS4SP/vCYmT57OvCZCzlTIVVR
# DATA ICOn5CqY8sLPCZk3unJjgI73CsFLVKdryZGMbb70aywDmulmVPj9USesXn13Z2vz4XtSp2opW+s/XHuYqWz1EAqUKAZ80s+SWXUZ
# DATA qyoPQbnQebglWNFn7lLpxasQXJEMu1SPrQSj5Perf6Hg8QDggCxjJdBNQ0UQM3LYhxTGRx3XD8rgUlq1etThuH6fLltI3QW6APHd
# DATA CuI8JjoIlC9HJO0U4gbICJRXbzI+whM8fu298mun5dc6e6+9U33tUfW13b+LybWvcnxKZzyKEU30SqB7CKTMgm/UFHlJxCqiNp5O
# DATA jspvQDQqjDypxezmIWUQ7pP0PPKHxWhMTGldY3/aRJOLKle3t+ub6y4ppjpYqekGjSr1tOo6wKfMf8wQ1GQbkrjiSjkNebSUZwf9
# DATA WMxbs7iBQ5gkIO7BlSmbwgwmRnnnJLqVx8rktkidYpycVE7IDPCbnSneIPCTxWeZX2VPjSnO0gxJpYkxOnR30xafa+Ls1j0cNCqP
# DATA N1d/IKZh9f7DepzKgmVf/KWZZfraWTd3gaR7/X0TMe3zORqOJawIBj3Zq3wqeABDIKHfIGBmULmA36DjhFLZbW3s7tQfFGQlEmsj
# DATA NYolxyzqG8B0cNimi4ZZP0N9WIot2yhHvU+63felQOO9X7bfd4YI6qmarAduGwW7dIBGUw042SOmYGB8UWE4yHGbNUF/xH/BmDxB
# DATA p7fCAfLsxgpdWFSJRhWKjYXU1uEiIABTIXD95noYPCyd1Wf0pjvo8E0GJhmyzRbGcRn+AaMGRIOoeZNB6aPv19/Dn2LyPNfzfNA9
# DATA 7g0GKRXdrz/Y2MxdFaAXUJ/gyEdAD107KN/wR/K0EHLBd/Wv8plDrzxRcWOnvr66tldfj4w+NPEMFiUaXC9gOxVZfSGuP4JHJRrT
# DATA ytrz/KsEhPLvsZZBi26vDcpjIq/f8yoA1PXJzL1ci57LFilzZ0lxRs7LKr8GUu2xmENZCA2eKh/JSz9olaEpzJ0of6wc94cHhfim
# DATA VGo0qvfugL4IC6lSwZYTIaF4b99e0dBh1CSIn9x4hjYBQVxsVQK+47E6w8yK79CVxxDj8VgP8DtjvsGNhMwaWEXDeL1ZLF77RRnm
# DATA Qp9BhjTe62ZNSfBACiVMvtLx9DJHVNqpk3peZRxDjM8x6Q2m3YVAoIuRwjqd/+dkn+btiNBSkTYrwJzhXiS43d/vJzcLb1W7z8A4
# DATA tp/cKr5VYEiYVtNAj2neLIqCNShcuVn8aztrNRhrKo+K1bDOR3NW4j4fAJ08FaT+AfKVD1jK+0AHRn4AGEtvvd89+wCOTFCSQczy
# DATA B0m7P/mgkyB0AAymsdzEljdSZlluMSq80jQ83jBF9/6N/TguBl8VHQeFCNZQjP6mFt2ppgYoOTyV3nH3lCdIehuGqkEUkSFoMwrP
# DATA qf+I/oSf4Cfm7gG+QGwADyCn6+eIGVkTT0sS6YVu9MZepPMG/iifemqrZBxCTRmDwse4VOEX3uqdFgvt6eREbPGfoCpREEqjWmsS
# DATA cR0IAuiOPxAL2TssAo3t7wImzTjeXzbqNg9Vt4WY2xCVNW4InvXW/oFFnOL5bn1tp773wfbq7u67WzvrH2C6lw/42Gy9Jc7ND0SB
# DATA 9frm3sbqww9Wtzfo2erjvXe2djb+bhXSIhXdSrkxNZhi4+/3x/uD5q04nm8As4WKxn6yv9u8+ZZodZYo88FfF+NSqnCQ1Y39g+7Z
# DATA 3xqDNCGg0r4fxDYNZNVfAFge8XqT/4o6blXKzZvVxUWYumTxe9XmrSp9at76njeH38vu/bPlg/1GY6n8VvNmIyoviv9+r/zfpLXI
# DATA e09Ceh2etMftQwiwRmAe9U3sJywJClLzIcRHTGKQ2wST0m/jZrq9EpGPo/XDK7VoeeX1LJFVCXTrfF2MOGdnQlHf7WRCSO6VaO+k
# DATA qxS2luqONJXgOUJY7ehWUQEYPpYHbS21vPmJq7D8SJl7J6QbhjcAckR2Fh7Jz+d8ue0DYu+kpRxRWuynUtAW+B0ygken0wl4H0cP
# DATA 8RXEoC9BPweCHU2ww+A9QU4C4mt7QsDz0aR9bJjeR8Okx1dlHe1JIs9O/dHm6hqknNqpb2/tbuxt7bxHeYEnk9P2YFGh3pRVd137
# DATA WSo2mqDzRec70KbqTj6j+E79YX11t66iPaVZj51WClrxFMtETOKkqxwLqWR6AC61i9ji4nPd8Pmi9AxapLV4S7l1tNB1o/bc9dI/
# DATA N5zgCacsqT2PVw/hHAK1CDhwQEAK4KM+GXS4+Vso0ZYgc7uot7zGBsIqCOTlQ3gWB2J048eCCsurx5wXWy+BeY+Iz+lNw/GTvXcK
# DATA ysnDSJkBQti4m4yGg6Tr3UD5OclEK3fvsScJXDHVWsPxJ4qDVVyXuNIC4szbaCZQsUlUxjGscusC6uVVKEZsBRwjVsOoHu1jVGpp
# DATA Si44rYoSfPSzr4hD5k/2O4Kny/8An2wfO9GaY7vNzrh9BLaWXoL1YWpNr9BInOgyNbVV8ioD57wOMBbwQrfCvvgZMyRZksSbaspK
# DATA mAJReFasSRFHLv4tviWmx6x5xiB+UN/ZFVKDUr6N8d49mQrWXThtjwBRleuToOeQyUujJA3OCvAS0OnyndfvvHH73p3XyZIBT8VJ
# DATA hFVepS88d9SlW1FhqVQU+6BwJyrj7qB6ddis5U5TzbTYhK9dQZ9u1ISPUwCFWePHAcK4nQE79661ixFXWqLq5pqG3T1IRMhUxfK/
# DATA sXstRP4w0eTfvGZbPOFYB08re1LMRamglEZ+/vjxxjq/iuIFfsy5s/7r4/ruXnq/EvFoZLqhtGTE/Kk4deQ3TnKroICrM7zf2AEi
# DATA 4AS2YOBui++2iUyMOUv3lF8h/nhzd/Xtemt7de+d2OpRPrumLOxZNX2vPj1nipL0ZBnQrPQMtccuGpYunw6IZRCJqqqEairXkmk0
# DATA pD43lpqO0o+CRdEsZ6YHV28Uia+vbm+36CqFYnUI4ws8nWsRjYThs0x9klLUWGMzQihAD2GrXP9et1qDK8QRIHw+v3fnXGoaWMPg
# DATA D0kqAhAml/IAGQCyzEaoNOhdb69kEtGjjd3djc0HcgL4VAYtBWC+nrYPK4PuU65Owf+WIva6LUn360py0haSB0pjnd4xiH7FgO9Y
# DATA Ot2XhPhOStcqNX/uoHjLioCmCubGLXp5DHiFDKkvMREE2cVYIYM3JOAguAdiqLZeOXBeQdQxdmQXnIQxAQvxk2F/etoFR+CG5SKo
# DATA vCMb+DqpovATJG+iGntHQeVKwdgCWJKZM+VxggdSRkLQRHT98hywgcXkrV0pUHw3btlZeZBX46KQSlaaxaah6VHbUKze2QguXvFB
# DATA b2BCPBIgHDObogZ8rPpNsnt1C+IExO/Aqs4XQt4LppcBHBUN2ZFmKHrTonduqvVo6/HmHjT89sONtb1AMjSu3jHc4epJvZdsNUTp
# DATA 9tEiEYGNBuSUoN7d9JJW+SnSEqinvAg7iH36qiSXgk87ugiKVel1EI6AnSyraM6dN+8TLx0nDJeVRDFqYvnruQ/4CoC73U6LD1I8
# DATA GDrT01FSkPboYiqqBQdsF2ZgvoKSQFzxgbAhV3FUIP6CegPp1inRLVwsXAeQwge8TXqgmDAxblUADAe/ROX7aHo3hkbRFaFxoSMI
# DATA RcTiS+bswE+o4/A6BeAd0PRwUGbPhP0BP0NYWhuONz/WRYh0deTFYsQBGyUOPneX1ksdqbEFfKiMEuFHGCJI9usKQyMulwfDp+ID
# DATA 92bumsY0U6k1yEsBAqQICRZ08pMzFhgNycXQAAEALmCe9YFjnam8p4IX4qH2pqQ7iOlsd6IJYMfQsdptiyMbp1vpgFJFTJV4IP3g
# DATA zEhDYImaUjZ9KQFTYmtSWwFGpeMytPRogr1mCmbyGc+4OAe6ptyYJa5xx26vRN+t2QJQLbqz9J17CrP8RNsUWDdKOMb7Y4TYQX0Q
# DATA uOfHzeKfkdwkUzb4MpLy0USNVFXFZLdaPbFjWy3Rhf4R2ZbNiGXxsJJOdqqIvuLoN8x7jmoORS5sy3eEN+4RZp3uuWdU1n7S5X57
# DATA qglrWrLq43ed+AQdsk760o7fZzRo19xeuxZ3zifveLv3ZGgXQ8+CEABe2hThxIb/SNnNqZRgrbI3YfgJi/A2t/ZaG5viIv4QvMF0
# DATA 01JNRDU3Yv4egOnwSuhpAYcuJhippgQ3APM+PDteTOHOgTN9KOOUvGDixBLleD4AmTFi1+DpJO0DkVwWqb91Q7bElMQZoMS+fmPE
# DATA wUApirhYXfZW7kD6ESiez3UrrO5wJzV1txViaArHh0vjhrmEJ5+n4uteAKdj2avAdGy5IapNavgiarpGXxZ/q2sgTydyttLHxBFG
# DATA tUXL7xoS4pBjAVThODK5Th7wD8Di8q0NVN0Q4jqGdIVXiFdJ1GnHAWGYo5izaRcvYDLgkS54RvxRVNbvmoEES6B4fH1lKSVOBd7h
# DATA uDdssSbjJ9kXoyYodK++s/N4e8/iTKrLODJRC8GOCwmqqvoBSOFmYgGT8MRQzKQGPFx170B72DGoZmIHYHx2gGS4aypgyjIujjg4
# DATA hdb83Diu/PBqZqKHJ+2Bzz1RZ4wEgMgeZEIAhXH7kDBxghxG/og6U4NxpgVzZcl12+vgIHD/8e57nv/nWSiQiryH/WFWAPHyRIhv
# DATA vZ90zR1I4y6GFiNUyzr+SXPpTB+I4epMPp3ko2xu+hY5G9JyEGdWtKQOuXlPNh2qqoKL5f1CoiwZVw4hsx+P251ujrM9ncMjwwly
# DATA KjE0VEKY808DFRLF8Gmr00sQt8yCWvIGAiGEsp/ILqBBIq3T9kBU1yGbFxLrzHFsrz6otx5tPNhBFxMczsaOxRNS9wB8TdkB9NPX
# DATA Sv/sTZ775Jy9eQx1YCiGOyU+xz97axlnb/BlzTLx4FZf07265hY5HAYh2589sCscWHYFzqn13YxTa671z39iKEc2V/6igwIC6ijM
# DATA Xq9D1WQ9xuJWtbCt9XV6VsxYRGNOXL2bvScDEdtOfo1Uik1RpRAWYyZSIevUygjzBmCABoChCc1xbEnZYS2keE+BGGrVFlWofmD0
# DATA pUftZ6AEAxqAAq56Dl+6D8ofVMqltscgdXCqaLGvxNIpZMrqjrl9eNDrxJLRikcgOqjzxNIuWY4eIWIrXBGryiK8GYKZuC7u7LVU
# DATA BBHLSzU/1Gkh7O6pTpaconqg4Dgu882n3Hx++975PhcMRXXNQcIpW9wasBNoIoOhAKDWFhZgkS1Z4YoCwrXfCOdizVc+xJxDuVid
# DATA ccH0j7E8d0cy+nsgBqAfYaaXJoJaj8E90FFLyZi2Qk4qLboVtg7HXY5+QolkNrOk6DxEQtEBf8Z+gdw27IaYb0P41G33C1hKmAU0
# DATA 1DWoyahO4nsxIJCkRhjippF7t2ZOnz65FNy3sYSGqFEMX/uuWXRVs6/lVzkHui/NkBxyLRLvS0m+136PeCnxLXR4KDHsZXgyOUYF
# DATA IlxV2ngCbG2sPdzQY/PTr9KJK1WViGsDPqFxM2M10R+CK6a1TKsX96SpXFCfm+GT0JGNblLSl7BMcAYOBTBBnd6gZry5Xv/B5uOH
# DATA D/EXkAvk/qN8U+prSIR4fXlpKSyDZ2zrta1H2w/re3jy21s7Hz1oaBkpT+hM6XPGUV1NwukdmUwwTE4cIE8wAbOnSIbLi89SBLmS
# DATA YIX7fWu7zvs9KHAwZzJAPZoBPKAce8yytkw9fWamWj2M/RO4aKWAjKBu8N6Sm7gG8wG0SLvJ4yR1vb1/fOB1T+fO4pRdiT01bUxq
# DATA WJth7O0ljI5uX1agC029k+4WjYxJCM4TVLpBiz7BAT5PR4hBEd0KNEBPv9sWPQQ4s4Px8GkCyYlZawHQM0ABk27/rBLmlmnqkNQL
# DATA f/qPuaws6YKbRR4BS4yYLmPpq5luJNYuYth69k7JoUUGbb7cNjWDUIvZbeKQ0Ypon05+HqfpeMyRh/CONgvOGSJaTKs2qEu+eZNz
# DATA XsbtJ2Lw6OZQVS+xazk716guabcbLuhfZBWumSjkgrAZMhZNyrlp9juU9x5INuWGypGB+aFHbWRnxkSOrVahNxh0Q0G5+BzjRBnu
# DATA gFylpaO1a8NlHFAELC/5IOQWYI4LkgMTeisgtwRFdxdhW/fTwdkWrRUQUwrmhoQL4/fN+8VMrVhQYJd5yKBhIWptbKVomez5yzzd
# DATA rGm2qC7QKf92w2v5DH0GsK5SdLMVDnDVTc3dY27/Id4vrQNNaemlr4N/96ZfWujKXzJu4jqWAh1NSqlX86trnVPULrPYa9iQPUuX
# DATA a2koXkqfeUVLe1YHUzs3C13wSgNQjk206uDOI1fbZdj5mgL3ic36u/Udp6FXo61BV2HqoqDxo6EYaLsP/DiZHh31Dnvo2AVxfTJG
# DATA EUK0QOsAs9IWF7iTXoKgNl4ougnUZXI8RldQeJQSZqGan4cxsVswXQ1wgTJQLovVMj7h2pupIeAvj+yVjfCV886QUm+G0l15vtKF
# DATA KaRIl66vWtvu+rMy6wmP6UqK+FRJ5JtRv6epuj2VfNgBppSqhp+ps/9mVPOmVv7PRQWfS8a9ToX8DOclCDi3Cs2lhs8k4OtSvht6
# DATA 96to3F29ddqJ/tJ+Z7mwyTN01r3B0TCkmeew0iy4cB2JRAhAuetITubUc8PvpgkhpF2fQXLFa1GcYy9Yez6bhK9Zcd4K2+gNtSZR
# DATA 2XE1pzoONU1axc5T1u0Q82W1OvbGPpXQDQxIv2bMdPj8pig1N2u0ASKwtbXH8TgWF9UlWBD726371jlp4hBgEHNrY/PtrdbbYoNz
# DATA fUDZxdR4kkAF9c29nffMGpCwHQcuZ5noTIdF0jkcFua6/9v7087BYBCfHrmZK+Li33TiHsrt8/HlLzAv14fw1fJgSLkXyZSAtQyY
# DATA iVyKZ1JuCwEA+leWYemOrlxV3sSIwhpEFeYJ+ZmpsUZaZnU1fg6dtd9JU1VrkAFtSkT6SSmNnukdDRPQIF6gNkgYCUm5Q9Pr4crB
# DATA PEeK1qMbP5CJafQyPVcfz6uc2Oa5rPBchXiIV/i38AY+3x/cUCEA6f0IZZU2DiZvQNF39VUo2G5xLlcfuTHhgrRTX11/L56nK3Nd
# DATA y65wPbMc7JkK1OJoVvlKTa/eFR2dTJCGQOvIprwoGxAK1C+zbkZXbv7V6D5plaE9SrGLuPin7TO4bmHGpXY06AJu/IiyxOg8S5WF
# DATA mdpZRc88obUwXUkVjSwlyUAJu1hdOhv8mrjzP2tmbOVYg6xyVcjVCXnmPr344vKXEZ2ksteUDiYf39U3mIO2kKxKxtFlWDElwGOY
# DATA G5vGwW+KLafSs7tdYQuFl30ugmZsjtajjd1Hq3tr78Qvs8qcWAkW+V8vfuNnS/09ZkqFdHo/pxSC8YxFnXldy2PynCXqOWbXbCEv
# DATA XHWqzofaDWQ78Z1+slMRFWdW72bPcfI/GGl0XIfN2el0sv0LwpYBO9EIhMSZOYqCvT5PEZevYNjJ1EZ9rUbwVxElja8ehCEDQYQR
# DATA atg70cEZxZiOhr3BpBJti0mAQOJoGxUti4PuBC7ZgVpZ2QDRqcMS3m9EG9HhcAR5zZSis9NrHw+GyaR3CCrMyZDOl0OZFv1KJvsU
# DATA e3zLhLDPrwY1tsNM09eVeZFH/uTbzC0TDoc+lHKF16fwtC9TGZtMWrZwnfTs0TIqrmlRMAB/973dvfqj1vbq2vchY4r0bBIXwe3H
# DATA e3HWSIN5U409sIYnz7a9DQYdIgDHSP/63ayWcP5nZWw1jimZsJVvvUGF1ZXUezxxbsCbkwj9av4huSQouE5JxftpLxGTcGyD/3gq
# DATA pdTSKgfMoPdsF/EXC2aOy8reCaVEPH7Ue7YxKFkJMCv4EvIqelWmB0BggNYEX01M5QxoA8HawzvOdXERp8GAosFLUbvT4f2eTEei
# DATA VxgJol4sBt4B9Ba+nRbuejbJQN0KPkr0vYAx99wXmhLOH1oIpxUtmnkHiB2eijpFNazq9Myr1iYkRIJR/0zGkoktUEIMMeetg2Hn
# DATA zMbVwELqxhmwR3QHnZbEFSxAqbRCBKZYiNcIQrMMgBgyI6YEVAwoKQMVWBCLJYRYRLSFOG/TD7uD44mUuMGYBeN2/U3xdf12Ehr9
# DATA UzRMk4iBdVhTfoKLl0Z/ZmB8NlGZcABaPCPchjzI8yFTNMIKgGjaHndbjBaAveHRMj6CCUpMEAniP/cRkBhvPthCMd2yi+ceUt6d
# DATA pdsgYEnzVvz21s79jfX1+mZ8nkPFK28XMhsp+Gg+qO+Rty3+QmpmyBdLckScbQ/XHVsBTDOaN/aFC4fI5mif0hEkIPgU4kVQclNo
# DATA /2Kqn21Wb5QWG6omK6xTZ/N6e3rcTe2oRGdM6Q+92ZTwTovZuOCEnwi3w5WvL4IsfU6xeUQ/p09LV59GIjiO5p2/NxRK/pKtW+7I
# DATA FAV7JdoPRB7n7Nn21u7Ldq2PHFlRmMGEWpDA0efcjWYmiXF9hC2twjwt3rY3bg+So+64XIfDjWIFWf3GbwvKqPQSwRx7E62aW4q+
# DATA C7eWgi6DKksbJPfaiJlxPg0ERFo9PHcQ9tPpSzHTHcMQYaFmiQiH8zNhvNBXwAUC8U4wLp5xyXa6T3qoXjj/prdsiDCxpy9JnLj5
# DATA FtuHFE/5l0mVK3fv/QURJaxYAMNBh4Z9HbSpOTXH/0OHGrIvTRKjrVgh+Uj3q5mf7FeudDakEjmJhd+S938G8rbVuN8QYZs07dlm
# DATA roOO02Vq63Jwx7ocgOnu7a3Hm+vu5eBrVYtaHfoOefAoBRBsJ9O3lPQ9d8Q5laVG0mO6gi7JXUdjLjrDlpAHAR7OumOavwNPCBcg
# DATA tYp0zKFl8r3moZRCBDReUVB9SMLG8zAWoPNyyNrp/o5fC7PDlhlTcHdr7ft1k8rN+iyPUfS4MZVPE6mAIhedklTDEOY6FqoGq5VA
# DATA 1/dMxwRWVOGf1tEQkwVhgtUe+MNzck2go1YLpJhWK5ZZj8cJOnKI/YefK6vj4ynAGG7jLyrTFlhIW0IGOmy1isabkJ+s1eZXCtrF
# DATA EZ03t1EDzkDD+E3cz4ajyaJy2ZSWm2Bl5kl7eDIEZOMagRyjeKidJh1kA4RJl0GnYirKEgkTy8rQkmbmMGQcZGYhUp4X30z7vd8+
# DATA 6PYzfkczW3YT4A2aXgGqTTN+Z/TejBKMS8md4GBWLot/oLTUP0GoKh6m3WmPbaxLLrrkLrr51p/BXXxnSvluyK2E9raCrYZcIUAr
# DATA OqmCaKhih8LqOKCFNPMGvkXmDfwoJow/4erwZ1wJ/oyzLtHRw+0SBZk4kwC87zbFwU/4mWeav/GsZjfiUacF6WZDuLpN52qAd4Su
# DATA FrE1dV3FCjqsymnLrszcYxk1avwJfIhfex29NiFUetJLu1UVF/7q23/f/vv237f/vv337b9v/33779t/3/67rn//G+z3teIAeA8A
# END_REMNACUST_HELPERS_V1
REMNACUST_INSTALLER_PAYLOAD_V1
if [[ $EUID == 0 ]]; then
    bash "$directory/installer.sh" "$@"
else
    sudo bash "$directory/installer.sh" "$@"
fi
