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
HELPER_BUNDLE_SHA256='db4344a16bc82c18eb55f2694c791d7def39bb28fa1609a9c4550e3b117632dc'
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
Перед действиями CLI: apt update -y и apt upgrade -y (кроме проверки выпуска и фонового обновления панели).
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
import json,sys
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
for value in [directory,panel,sys.argv[3] or s.get('nodeDomain',''),s.get('apiPort') or s.get('nodePort') or s.get('port') or sys.argv[4] or env.get('NODE_PORT',''),s.get('proxy',sys.argv[5]),tls.get('method',sys.argv[6]),tls.get('certificate',sys.argv[7]),tls.get('key',sys.argv[8]),', '.join(s.get('composeFiles',[])),', '.join(subscriptions)]:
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
            completion_row 'Пароль:' 'От 24 символов: A–Z, a–z и цифры'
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
# DATA H4sIAAAAAAAC/+y9a3MjyXUgqs/1K2oohQHMgGi8QbBFjTls9gwtNtkm2TMac2hsoapAlhpAwSiAbKrNCNvavfdGeOP6F+x9xP0D
# DATA ste61not6S90/6M9r3wVCiR7ZI1j12pbQwCVlXny5MnzzpOHB3v7R6f73/t9/qvDv267TX/hn/u3UW82ml31m/ze7XXa3/Pr3/sO
# DATA /i2zRTCHIb/37/Pf50ev/N3nz/dPjv3P94/2T3YP/ZevPjs82PMPmTK8L+N5lqRTv1X1+/6fBNNlML/1m/Vmx/P20tntPLm8Wvjl
# DATA vQr95p/Ek2lwE1zH/g+vFotZtv3kyWWyuFoOa2E6eTJXT3/k7V/H89t0GvtJ5s/i+SRZLOLIX6R+CJ36wTTyoyRbzJPhchH70HYY
# DATA LJIJPkzizEtH/uIKXhwnYTzNYj9Kw+Ukni6qPjT3w6tgeplML/1kgb1P04UfjMfpTRzVPM+Xfy/ncTAZjmPPO7uKfULDaBTPU//z
# DATA eBrPg7H/cjmE7v1DGQI6CvzRPI6rBOE4Hi308KN07mXpaHETzGMCPV1cxXP/dTKNMh9gvUnnr7Oqn83iMBklIQBz60dxllxOecrQ
# DATA yXIee2GaAiZgnoDtG0AazDGGwSaT5TRZ3PrJlH8IYETodBovsF8/i+eAHl+NX+MJCWgZwuZP0mzhFwA4mwfhAuFhCH18quDyAK5F
# DATA 8Bqa3wS3/m26nNPso3SCEGdXqidCdkyQUSc13//sFqCeLuZBtqh6+GIxSnm8ZLqIpxHj4RJoK4DvcX48b2U8wCFSBVImoTiAyaSX
# DATA 82CyuQkdTRBwxCmSABBdkEAr7M4sE+IFO0kWmb8EHGaAuK+uYsB8jAsVvMZe8RWNuCo+wlfnMRDKHAkMhhIgq0hm3mwOUwMMHD8w
# DATA aXvxDayLq2CBM/eucP8gRi2MW7uBN8EKfH5Z8DO/ZJKEHiZ+MsIugZ6yq0pVDwFzCOPkGl9ezkPsMgKimgNxTf3LeEE7h170bmBB
# DATA 4Kv1KraxVl0PD68DIn2ALWTosJMp0OmNR3DKAsFGQDh1d6+n6Y3uN0qxzwx7BvzimjyLr+Mx7ouMX8Eh7qMpGGURhwumIGJOmceb
# DATA 6QbIdhEDS/LLjYofZLDoC9rLzMLSqTMdhrLcrMBMYLk9hJB4jmIIN1dJeOVfAhIzAn8cXwI4xMoyYpjCy6rW0nnQ5xPakFEyunXG
# DATA g6nuwl6GjRMhgx3C9EaAQEBjBOQ2jZDckF6JVkuaMhJGi5dMYOLXMTLBDEgqwo0F7RfxfBowA9VbBUeVtajiKsP3W0/Rw00CtDkD
# DATA 3hjhSMBPAaIJkP11kIwDYJe0b5h7RNbKpF4yDdP5LAX2hRvgRTC9tRus0Cr+7yoO5rD5YRsAWrwYOljOg0v4OmTUzONsOV7gxC3O
# DATA CJ1/AawcJlTNcUSztwHyCNfTZZFZlReQuwUk3fojmBWvE85xmC4XNS0O1sgBllWI49e0JLyWCQwoOKbJjOMFAU645g6CELZFhpsC
# DATA 2yi2jaQJw/o4IYBsHAcZS67Ms7fmIrW6qn2AzNKcxhE+sF4sc4h4CJHZEqgZMUlois20bDCYGjJDDp4ApqUULM8Bsty/WCaAZ3rG
# DATA S4dkg2w6J7YAEiTcJFLMxGJHIxcQhd/5cjoV3M4VZjzaFvwKMAnuHGA5wzZAskDJsgxLlp6r61aFdfECaQY44vVKkOa5u6ps9tU1
# DATA FSQw8N59wOMun/rpOIKpi4gGfQLWBGUBtL9/PZGyaOTsincJNwfBFGSOTAG40skM2/lZMoGlmvuXaTDOCCNAFUkGMwXI4G1gGAYS
# DATA UpU0omUOCqaXh6xeyferIPOYYHEDI5tf/6IwS7V34DUaEVdxCcIfRZXR5oS8gQmFCUoCeClj0Q+8MVkQG0MuhMwVerD4q9p9jPWQ
# DATA NalRirofdrp/8uLU3z165u8dHz07ODs4Pjr1vHrNfwacdsodQ7ONM4vLb7CwpyVWs2up+T24AbE3rSNvADvOQNzHAcCvxc7mOAHx
# DATA Pw5uRLwFsxntz5wK6SkVEncpLHYWTxJExzLEjTUJstcCegyKLbF2G3JkxnpE4uK0BQXfEa8BMUdPQe77+wEMJU1Y/Y0i2NK02pm/
# DATA ASJvA1ptyAtxtkGo38BVAxUAxNAGsdghSqIogR2+hPmjkpDOL4Np8rNAIfws9TdYIEIXDBkjSRkDozkIOlTXomBGqjx+mYHsUAuB
# DATA 73go74ChZ1fEI4gBsehQAt6I5qpgFzDOEkSYOfKFqRe/Aa2Y3mMGYskhAg5QITs2EMCtDb4hMHkg28YJMnh8BYHnTxvDgIXTBg1s
# DATA tyINYCMEKT6HFvjLhiAiTgRcEG1TPaIstNU59e2JIiOPBcHAZGfBJQjnVRxHRCCkcLHZASKKxYIIJ8/G3E26HEestKLWEwGbDxdA
# DATA sgCF0l4S+DpOlLYACzPClSDdREgNqRz2J7Yw6wOboOrHb8IYFjl+E4fLhdhwuKs9ZGigQSH5iPrE4hdU7uuAlWJcr5cyTyQCUEnG
# DATA S2CLmlN4Dqco02RTI4NttgG6spLwWvURUcO8n/VDFJyoO4DqAgYPaeW0VGhXXQNLQVmZgd0wHss6AIau4zyh4/7EnY60M7MmQBwh
# DATA nuLg0rGHZI+9KsMhnWtVns0CVL5isavIvFPGZECqI/Q5T5eXV8D/NUZFJPN6gwzwwXSbZqNYJDYrsWJIM/yAF5ZkepTrmLunH0YB
# DATA yHDA9Wwc3AKr2J3hpOYJLtMhaclHKZidwDKU+hC/WSBx0HzJapCFC3i8KfITwjd0NEmm8A1I7Doh6eyN4mChzSdU7fXIsLsDa2xD
# DATA alMaX6v43gIWiAW74ChYiHpB0wb5OkfD9JbkjuI4flmIVejCnoS8kIi9JypOpCwwxVYzYpGMU+qD+jXsWAkShvQKDCWUQwmIWl4W
# DATA XzlCDNs+GKHdZ60DyNGMrIIAhs2IZ9IkUWULSLrAOs+IGRv5EniwW5dVNqsZ47AwaE4yc6GeJnG8yHj8cA5P56zgNGr+Katxe6AJ
# DATA iTTfsDS7DTa+HTbEAh/tauBs8Hji8HZyYvB2tDcpbYNkgWLoePjTmLg2dm921TSdbopapjoNLGZ7ugiQYUX+gUKXedlCIe9DZsIJ
# DATA PQObMAmTYOxlqocIlQjWygLckuklyDhUn6VB5g/TCPZRumq36IEypaUzDhD7uN3DJSpwYrJNEAljsL6XYCqhzhqLAZiR7Qb7gqyf
# DATA YJJCO8sCw0kTPxW2orpQ63N6m+H6HibDeYCMbIOloXBiozTI3tQiQ2Spp2UptUISAqUvHcdC8eWggqiTtyOFgiksCvADWRvgbuHr
# DATA 4JIZ+4vgp4CCPWBS6VS79liPFF5kVAAYgJp7VnPa28MKK+9A5VPWq5idKjNAAyz+NkDkyri45YHMQJ9mERb4q2RDy8XAgQah24oc
# DATA ylaEiDIgSH4YkwfxANS8623koNgQosGtlsKgbwAuIVTYGNgUNTNgOIDMUL3klV+D+R+PkbFPI2AeGa0xowZUUZByCgfKOhRjDVeA
# DATA G3vlBMngtoJSmCfIDNulCrDJsiprIjh8Mo7nTIds34GealyE3A72kNmyvNeAASzMe9gnbm6hz70UWEM2S9kTwgzGYSSJ2yORlKBo
# DATA PPbyxuU0jpXTkVT3RYwYhs06HgvpjBhKM1NizhUCi8xaazByaKW2W4cnyuRO2AQOOVuQp4R8o+kYmqVo02lNwfFsLEAti5nM1Y5T
# DATA 3ZYyL79ZCaU8kfHmbDmfYc+LNGWFWx6gTWvcOOgMVR45RbnKdWIpmYBVoAhEJpvcLsi4Jz3zsrspGVqY1XMkzzcBboqqX7SOnhb4
# DATA lvqgjTJ/lIxJj8rSEOV4xJtVVpMfirtT0M7+xTi/tdhrHYHwErRxmOF2GkzYL+KNk+lr5NnLoUaN0gW07r/Wiy9Oj6qnhOgQffaL
# DATA ZIK6RxQsAuUlEcOUTFgmhRFYqGApLW7ieMpI9mwYLI89YDdz0MvbowirROMOBWk1X3lS55mHXtd5rDaBHywXKQAs02PLa3VkZziP
# DATA h7sPEneb5jmedmJmwUTPqlnzPwsy4EgvtfGBxuIuWH/s1fUvKVYQFahLRIzqsVLZ0I+AMmbF4/tS+UIRzRSSgBlcp2yeKM2N6WmB
# DATA 5OdZfghsPokXyq+ixo/foH2ToJYagKaADgzyRy+n42SSYB+un1jxlFXrTkxQME9AV+f1UP4vtImMrUhmqXwn/6kFDsk+9vRKT+zL
# DATA mpKfkQQKCjr4kC2SBdgErHmbzvPzAzE9TW/ABL5k5/fckzVBP2+QcCBAO4pxX1wHY5bKmUHp8Na1/mB5vwaTElVitG2qhBbR+tl4
# DATA dYDKTAwBTFgMv7Aire1W22EE4m6MGlEgK6FCdwThDfqZJEyEfgQgGQrjKGhEQc8NLj6aTFNYliLBMPfFEOVVcC1+ygkba67uCtbD
# DATA eJnBMozZrgC4iI8rfyhFX5DTAT9MxsxvsZ3xfyIzFseQRacqTIMewFvChafoP8sbDLgdtUlHrhXkVvOEdTKRC4xhT8w/Ylh63Ygy
# DATA SNpcLbVT3AEyt2ieTNWfLDMUcrgyNiZgQ9ACDeOrYDyqyu6mn9jXkKCblr2BCEqVtjHNjaYOiLhKhuTCALTThlGGPHvBOHTmUY96
# DATA GnFkJg6Uk4k/OiGfPK/XVTJjwQNv1jD2rbAmLg3onck9TObhcoJ6P2r0TngbKQQ1dPF5xg6FEnOBeaO30vdPSUEUJ6kbxX6KnhYS
# DATA IY26h4RFUQVAOAbesmB+C+C1ashBMBKG77/ioBEb3ye8VZ8janZBPm3uEcDXqD5Cn4e0EY9SZ9lQdAJxDFEug2YbaTGPGtJoFLMH
# DATA AIa7mqbj9BLFB1iQAYUYDH4stw9sd3+0HIP0HhPFwGQvZV9IezR8QOlqNJTQ+erg5bHFMBZzsPuhzwiMVw73NOv+M0DBZAivN/r9
# DATA Lu4mT/m/ycWqiEMRaYzuIEZR6CABhkQpruagg8O8sYgbuByyylHWANGAU5VoICwXWQ9A9MMEJEd+EAdjvhrNd90iHJqxX0Vrj9HO
# DATA bBSU1HmYEKkIIy4QikS8KJtRbQU9NL81WQCyUy8Lx0EyoZlQgH4hgorEl2/SFADBjrPdNqnIBmQNHH6Op8hVyWAEVo6qtq3Qki5S
# DATA 5W1O3DSZM43Bbi0JMmVmGpsrS+YVYxPWrl3zzX79UiWT7LHDzEgdWdlctomalEjkUuYoMCxQdPw04WgaIg62SbKcFLPmaTYDsz5d
# DATA ZmPKdfEsNxX8IjEepOkYvfCSEnOvM+up9zqOZ7ha6L3Gzcq/M2PRSp+rJqHCM7310EuiFJJrHXGJxE7HYNJcKd3CeHomUMFkFN0D
# DATA gOAvGIKFGnL0DdCjfGpPCYxL2jhgqJn4wRofF7RKlafa9XPrZeQUCByEEjKQoqapfEbxY5BqLwmqDp7aAtgPBf5h981mKTK7uXED
# DATA SpIBh5dQtR3FqP92bDJ7oTQ50YElj6qA3mzv/YpSKrpF3u2lrepEtELnJfGuKJeXTa+KMcSeVgjUoraLaFWCVrEEXkaSn2EE17bn
# DATA BRVSUtmfh2I9BETdWq7DQlIkNAuSvEQ8NkAH7P7B0OI15p5EmFHgecNvNQZlgJkwZZGpwHvAlsRM+dxWcOP1lAosVh55ggT6TLIV
# DATA zAM0chRScbE21myNDZhYWGE9E+ektFJi/sDW5tqitfxpq9E6ifGhLxDa+Byjh9GA5tMsizMVlA1MVMt6+QZkMHu7MVDOG7tq77Kc
# DATA 6NY8wANEEcqA2RIxVRU/IEhtYSDGleRbkS1ZhWW5DObRGCPoqC2jd/sKtwM6zMkRGEd5w4Mj8NM0Zz/ZeFNWplHIboJb9h5aXhVQ
# DATA 88EkSZC4WL5aHUrKFGVhZTEAy1xZWHzETqmo4h9Ywu4qyO4JhgBmiOewzsvhCW9tWOQp4kL8QI7oyY9ie46J3NkOUiP4a0dgScvR
# DATA Bu0lIBOFtGbSyslDzs48LdtdnYepg3Gs8CRRsSieYVbfdKEC166TiBN8QLuecuiGFB0nQclRTIgruz0AYEPyt6uIpXK6sHowwWgH
# DATA SgHtN6+iYYcmKYaJr9PxciJ5INkixawjfOaEB5X4tsK9U28juLxEssU4aqIgNSiiyS8yJ3NJiWmB3FPuTValSDByFgkA4Cg66Ur/
# DATA JUlV9IYxbHZEifimTIRdjFM2OTAcNCXTqmj5KGIO/69mZDyOYbDkFDyz8ZDD2BLfRCONfFcdAeV0bUl4BOqFCMHnsDSFEtB1ZRS4
# DATA crXcYlbjGbmVAY9FxHfWii8rwDaBbQh0s4kZbsTNCv1VucHyKgjT0jQ24hBYjAjCPT1WzsFNohyME5AZpFdRcO3qNiNdlaX5wisb
# DATA j7H1tIAuK1VJ8gmmic6Y84qdb8kb1isCP1rO2auleubOvBD4UjrhyD3RJ3lLVTodcRnO+GRB/G82x8C7maMlPWXdrOoTD2cdDKQn
# DATA CHncD5hoeBsHc3acWk0yz/IBKfVuxvKGCBmMd8KEpfaxc4cdCwQ+CH0MqWDkQIw9JXdF2Kq0NwszEjukvFPPKLX3eUtZJtuLwMkH
# DATA DIVoN2tdftXi9fYYsf6j17uq4pCkO4PcnaQcaRcvDWyjLJ1KIgcHl9VYaMfYkYMk84ynSSulRDGYZWtS6UQxX0fNqOyupBEGqP+J
# DATA 4s86ldCoxRlda85eHsmPsBbGpTOEys5SLAJMaVUq55aMwUy5bNgFm4ZhkJG+xGYfhqcxJoDGO/5GWpKnvLVWmnZUDDLLPL0ZtK3m
# DATA ydOhUtW6Q9ZY1mzcodg6tCV5HQTNHN8grzdoFID+8iVa/rRVmDIY5xVW8Bhbxt/rJkgWL6jYKuz7D25Vgor5kQemFfZGyzn72Hil
# DATA 2UWrNRhRwX3LhnyQnnLWpIUWSqbgYC1BQKG7WQHby1bosbqWTDzJiePtqTMwhYzL7Fnh/Uw8ClFsvCG3FY/zW5k5ZTaqJcnJ8hZb
# DATA 8pBNWjRAkqkXAqO0vKkg80H/0oLdmlkWUI83KtF2lHBgzVuzAU4chf7GZOKCQptRqkjxq1WhdYRQuQLtkzG2LedmogMrVyzdRHQz
# DATA pFCOw2aOXYaaR7x2FyzJfzaL4/nmIt3Ev5wIpVPfFDbpLEAyZeuag2MxpVgwngpiw0XxMtdXNsfkauaMI2LoshwSu9UJx7QLxMEh
# DATA Fqq1zSM5RYC6OPF9IBLLLWeBhRo5uu1t10AiMQmcovYpFG8aJHknCA28S2/DoQ7oRm58YYWJ6UQcdFCjlYOybYMAsSQmZc1lywkr
# DATA 89REGRQ608db4JkvmjMsBZmkaPvEsGfspBHMNrFlnmoMci6YgDSseikSKzwHCzZSwZzMSCkVQdWBXxKcY+7NnIEgHy0a4LDJMfsP
# DATA E+ZQGYf3UKNMprKvOFlQTYtZSX6yVS9Kl8PFaDnm/Hzji4eFScfXjOVRcM0p9qQRBMQcn+dyiLT2oMUKZStZSUZoXlT9DQdRTiax
# DATA t7idkb6WcgYZEJdOpQHiDMcBb34Fu+8a+SqKupQzfHF+cJ8nQRsjoDNvJukk19QDI3ipoOQlit+gc5ukExHzjD3kADgdZpGTLwgY
# DATA Ztlola4Q7TnI1WJZfZA5jttvEVDmjWdkOQrjaIkaLaMKPax6AAZ3OaWuSYbjLzCepOqRZ560AKQxcvuxsymW5D3rFA/NxfM2Djh3
# DATA hc3QA+JN9FmlyNgbzMqPm8Ck0iirImWEcYTu8irmAFylc8nQ9l/Ht4xcZnWJ6VuxVkKwJM+Qqc45M6unH7ICH4LKR3MARO7jFRyt
# DATA oUNl2Xr9K3bAQ2+Lly0xVS/OCxMJvoGNvkRWsJwSBxXV1Dm5wQzLUxwST7SlnLoHy4XBB2YC7IrheXF6CoX6hjEZ026UBOlmiKke
# DATA eFALVu9g5ASWpitM0nZcKmYv1hYOxoEuOy9lJIfx2ASzcWuyYyxtPAyXaC1lng7rsegL1FDWLpTciZHtW8QuDV16zlpicofkE1ty
# DATA TatokmE0ixdLPOSq9EqPrVZK2igXOgpdCDNSCeEbaLE/k0TbNRofz9v1BiukkoNuGNt2pyen0dbtMDzwulyoo2XGB6y9KeQ38RI8
# DATA sctCDdd6mnJI1NLt4O0FHVTlYAkqcbf2zspRpBySYu3ZwTilrumEK9tF6RHVSYcsN06OX1QkdceG3rJ41k18NUMt8HJdqB1md6cM
# DATA a9QMKQlbRVWInJczdMlyloDERWi/mi2jsTC3JqJPDApVVYWQvBXkaFpOHuoURYQ2XwJPafiiwEcxOSVuruLpSoAGmVQ8HumUAhXk
# DATA i5CPxZwURHLKHI+ztDQ1EMBynaRjRAdPbjnmlDVk1os0xOy+kYhhk1UWhPM0y+yOKFnhnn3AHGHtKiutl5xediywcOPwKRx6Wfso
# DATA 1JE6Tx3TB7zRWWWJLvi5fNn1ybJePnVM7E4aXVl/wJ6JF6IKCNrIDQIMaAI5RhSxnGJwgQLR6ASUVACxngBXvZq/a+IaZzE7LDes
# DATA 30yoAA89zWM7/QSpW/KEV9yHOuIyvFU5KXyCgI+0Ua7dNOYDLvNYCTsTmKp5xUDIyTGJ3UiURqUQcBRJBRBIdQQuwNkTfJQLc6XY
# DATA 3gZVmY+O2EnatlPJyUvwlCDlkA372VbO92BeFxnSQSHsHnuVVXa2nT2qo5nsfsMnsvdIfTeRGU8x8lSdz+W+OehTgAVVEeASFRFO
# DATA 2vdWUiUwgYwFj5p28QzWpIawK6koSQQnEcgBdT54AWxzkkriSPEgKsYbLOQ4DrI3ctFgkJuR5pHDv7yGRgR1yq9l8lUlEpPeCBjw
# DATA HhptYDmhNc4Wx42aYC7DuVYxSXLkJPHWgI8cQphhVeKr4uEgG8mN9riZZxSGU6UJyONamAVhRqPspQUuIZ29UKlfquRFiueGFLe1
# DATA iZsPmUgSGOZ0AJwF4Ok1pMx4UZWNCDIQXdExX0o2o4VTfVfuZRJuug494sDCM0nKIctRJSJgzAjjSHQoJFFKg/YrqRTeonB/5jc6
# DATA xDwb3fzYT1GfREf/iT5GSabJ/FoLKnNQxXIBc/hKp32AhUboAWrXrv1MK/wm326ufIAr8UpP4pUqoslo5hAX6hYBG9LJgiEOK7jF
# DATA dYYX0IO2qRwJCyt2mUy10WooEzoxJ0f5WZEJQzabhn+I50fnr4lfehY2bugIWmZ5+bRThQEIdAkTBj+qwALIYspZNHZSkPjDhVX+
# DATA CKr/Ekz4Awe/07mFcW1rKyB5gLiCCXJjRhoGMJCIchljczBJcDqcoSdmBLnrJ0BD+JRHrpqmbB6KPke4yHi8kU1BGBSeTJ1UMQM5
# DATA ZQfYoAcLzyD41s1uQB6bOdPzy+pUaG6pgCdWeCdxRRryGOBRguVExC6BYWnbOTUSNQbK5zNtROpxEkxhn/pQLCg2KeVfeyycCics
# DATA We3Mn3KpWPkMC5K06EgAjQw50oY4xD2dykhKCc5Y9hTa+iriorNGjWtbiUQ3jS2iPDYxUZRMTjhFnG2UQLZ5UbqNJVbXZm4FbNop
# DATA FRF0xtWJGFYr8pFRH9MZKdQoVuo/afg83aFvdUj6QFERAj6K4eTz2gqbJbeLRIIhQ3fmVqjaPvVpVaty49WUslUANdpZlH2dLWGL
# DATA XUvCyjr4jT+BgGXVNC1wu6zT5Wm2HqnUJNN1OplOybKP3lQphQIQQPgXB8AK2bq1DXgzyOtk6AkxYbQuJHryVoIOjnIrWvnuSgKS
# DATA tXfS/G6qKiVIUq0lpGoOhlrJPkpP0qUxkMMtlMps1PanHlvrSJ52pEEmKxY/iAKAdqtG5kQyZb+ByYKgc1P6jIOpD5RbMzluTOOj
# DATA WMtA9dUUtJrahvYrKpQwD2BM1kkHNsb1aJ6MxtXSrtNELELKC3PPAy0E/Ngur2SX8FA73Y7xEwtZWHVGVo/uxOwHQfdTAM9mVw67
# DATA aqCD4gsrJYpUbczo4zJgZCQXqnQL0Vvnni7VxnFNy5WcV9h88uOQF4AN1YqnlUYO0ornlpxeYFiMC/U+5wwQ2OyjZOqi0D2IYs6r
# DATA Ir0GfMS9anKMpHNPOsfCRbStceOMJFbIbQ06gAlRcQJLJyHPL5Yp40Ot3bofkZYyWsg60AkCIc8XYIWmhHPnyMyjUOhZKLRmtDIh
# DATA 9QbNI4kzaybewzORik4JawOjZI75H8kk1oaDEWjCYaDrtfSiznyyhlkxNpeXB9ekyodLCfmZXjV2WzZ2PcmXAHBm2sRloND9ZvgC
# DATA PlvZXa6zRTvezH5EfOnthc5ZqROBGhNZUBoRKg1CD0DTxLms7mOWszY01Bf5zPTYkaQyLOyFtta/ah3R8v8CdCWyIFNdtwIrBznl
# DATA ClXk32iATi4u6i+e16+Rd25Gx2wwr1FUTQnsfcFnr5wUf5U7aIctgpBLOOTORIFg5LQPBSRaBngazU4Ssc7o7U5D4JYBJyTr+h2r
# DATA KXfkaSd1WOIDgQo9AUwqO/6BQLRngSXwYBEhYu2aMpRxH2gcWceLUZmgKKZTBsdOs0X+zHvRTbQtkhucPZ07LBjLOWG2+LgAjLXr
# DATA hYnLqbKCRXBrd6HDTNd84SNyjOSVY5BMbKJHiJgyOFjZ8Vz+hpJdUSveVdJOGoji/Cy9AVrGgqFAZCq1BF6hEkma36w5F+RGOxx5
# DATA qrhTZqmyqzaiNhqqclS0qvUD9gXLinDhERozW3KIgHQtB6nuPkCXsBRRwZCBOqLDZwcTwtjw1j2NY+mLpsrV7tTfQB8bmkcmKrPB
# DATA mr0dp9GRIB6FDxNy2SW7LBSrWyayihtlTDZWzPmmYAyqNpTfxYrGah+TeH7JNGPXnCKutm6jclY0Z/CqPKipvzo7Senm0A0hGgSF
# DATA PVdkvdYC24yDcz4wNVU3wGwZ3JyGi6tceo6BcPj7toSH2OKITvqx44QCj2AtAGuO2BBYjiOPPGVGvcJQZZIuKfWeNSxQlcdLhEtO
# DATA 0+XPCqwNn9lT0MS6BiZUYLz8c0piX+SqjcrhNC3e49EIE5xySrLY08hxCgylTEXD5DicjkfmDoyjkKdT2evUZqdggZh+nj2+2a1Y
# DATA D3ie3gZjiV+lVnoanzUysHgPHlw3eoWeMdZAwN2NKV1MrW4CLYV7Nvm4Hq8+ZW/SdwrG4MHHJbpBMKh1qUx1z1LLpbFh1JGJUFRZ
# DATA GgFL4SyWqskUpKrHwZg3ImJmrj1XdmkyHMekIdHZiUaj5r+ksTNV9GzKHsJ0vqGSYHIKIu4m7W2lPPiigzCuYLZKoznVS9RjGIkO
# DATA XbGw8WSnLTNTGc8k/6uEAQET9qENtS7/JqcmnHamNIuNcIkdIV9zfvZA2MSRVR1ibDuXdcdVkz40xjgWFqwUtQbWBUUnK/Xq16qS
# DATA D1i+jQJ11lqTcg2q2xRVW31c2VtNKh7lyYIcf3yGV4JVeZRUPfS6iPqnIsU81bUgUTiIylDlVCO164sOnRaMzXvZs92mNCFTXKQq
# DATA y5iON0zZMZPmoJyknixRpk5l0wErKr6DSGOXXEZNdCqp4w6gIIAjM/f5EKKB2VK6AvJc6GPxWHVvPo6wvpPmNptcwcUxrC2G75Lg
# DATA GgpEhcLjUguUH4UrKRucM8Jpd/PWNkVIuFrCPWoIjy7TXkcW6KZSpxQxR5pZB9WJViKKfEsb7hSZPUxvlQvEg6ax+J44FJ4s2Lcm
# DATA Z6gwUJ+KocIFTikTiEo8kBVLocyyLnw2VT2vaL5UK928w+Ndx9OADx9SmfKleOy5hV35sIJMJvU3aJU3JHU75xjhRAPWKHR5RqkP
# DATA zpnea2a7Mi9FGPZRa+p3Ndsop65iYQ+Amc67jVnfnq4Ayiey1qaH2iqCKl3gpu2SO9/TFbKpNjTmLqqTu9GDR3B0nnjgmZK9epDc
# DATA 8QAtmCni7xb3ZUeCt9AhTnR8Wumn6jDUmrnCHNCjmJrEZJMsikG6SzYyYqxTyfYIpYYIiqwy33S6wyUHNoaTzPa16Apa5ZYeoWrz
# DATA Iu8RvGg1rE8h/UjohLbE2DaRtP1jUuux6t6P88Siyudp/4tER3S5GKksiiJBmfo50vKlMoeVNOytuK6l4CbrXMqzwoDxIbmic4Se
# DATA +ybLHW2c2qkXCR5dBAHDSdSsqajApScdmDNm4l9B3ZXJYZzE17FJiqA9hwWo59ky4MQoVpNhktPYKdGJQnXsprZhAIqXmfmadVrd
# DATA NoXJUsMszqWyraCF2LzVFSOZjlpT9K+IB5E6YOfnxpmYqkUlXbRapovdqHxbDZsSFZ4OVOBcVc052zJasZ2nBTRCCfgMPkoDx0XN
# DATA hCzOHSwWZc6CuEOwukeOboon6+P3pKLu5tECA21gXYx5QsIknd/SCdCiQm0cfeOSczA3K5OHM7Orug5JljdXWJfOTIkpUxGANQJj
# DATA 2ORShbTOYtKB3JTQ9VaHVenIlHjNG8TisSGV1Ri9KJIMcerQnpXUKBE+T2JIQ9QbJZHTHPkjf5i6d4EBNAkgJABnwe2Eco5SEy6Q
# DATA EZy6CVIyRflQpVTdLSfGC0vJVYqzx8v3zTpZVRXR1mzaOFeZiyh/3MreUM7VKh33scknz+ypQuYqT3BPrTnsTCeySipNmfPYklhu
# DATA gBDrPM1UbeAKCw4MMgAcdPyPEy2nUdHQeoNKnnkmSoc6jpwpfkgx14LtK4EShC0mj0DEVQmEQA1T8/QhSxcnWNde6LZq/OrNLf9F
# DATA MIfVatbrPc72udKlTS3nnj4nQYXN5ksduxPj2UqeIXMY0xATqg8oxqS56WKkXTJONWtJHwG+phXjYezmL2rHuh2/VNOkUkuNZs0/
# DATA Sv3TJWgX1BDW+pgqi5X853zNB2ttubpz7IyIpGKWX1b2IJVVW1LFEg5VWDqjAbSisskwhSFKQp0Sr4YoCqbdqkprgEQUsjiu9gGt
# DATA f1eHEdDjY7MYV7BnqRzgVwe4smSyHC+CacyFcjhjbqVSlOMAUOU81Lks9EnQ1M1rIlZWPO+2o0cABO4eUMGOvFNIcUNELTnqTJRb
# DATA nV+jKDppuGDBY9kPZbmR4qMPMmo9x9qt8Bawlokl6r1cQqScD5Grmdjnp9E2TEnrS53LExwsaZObQgmjOW5fzpFUGWPuoS1TY6fR
# DATA quEdXynM70h07ANTafwp5lobrXP9NSrfNkdP8G7SED2NFKKOlRMjnMZgVQ1n61bfpOPpchpW9fs5TXBszqKuFkun7D8aUkby9JlM
# DATA stWs8usVOtFBD/kiLyt+s66YphZgah6s3ClPt3PtSOEx04ePSRsLitQ9XchaH4IPQEbp8l1yqjTQRS30KW65vkgKtRQCw4zYrmO7
# DATA /ty7RF/tg+364g3PunhjzRUpKqHIuo4ocjRvzvhQHgfta/i2BKkNnXxBmulrkZZYpmQlRqY0JeceDsljLrxnZN0NP3zGkM0GzxRF
# DATA MWVw7eoXuZss5MhUcY46ZX/Y5zec8h+UE6bPVa4WbFGJ12au+tAFFS3QxVtIQ6dzv3bulNpTj0AB8qQ28iRYIXj5S+eiK8fhhnNF
# DATA eQrkJoUOnoMlF8lZscCUXZtLX3JZl3WzjfjxHnP3ErNzjA0iyuAv1XQEFNjdeYQA9B9IlUIsHDVL5ok+ji3pq+aSIsQsAstZpfhC
# DATA hMeG8BorT25ooSGAZkHTmIjOBvJtPtUhS0VhgB4uA0u6KdLFEuaP5KFaTJdYTVGnC3r6HIGk/ypjQ+eL8wvukb1ihHk5hG3I7scD
# DATA L8afzlqTqF4Ls98IGs6eJ/Zk+RDXXBkkLh2VjKcA9TSgc1WZzoHAdy5cWuRpyDM0tJpUqS1DRtetdbcSD68MigfJyWQghlepCoGp
# DATA vsjNqcH0isC0SJ11SRvMlcUE2nlzy/fxwZNI3XU3WmKxJi9/l9zDewF7kmMbVV1M5c1tKRPXnZtA6IbrDcrsNCIrEqTULMYL9a7e
# DATA UB4mo74c0tIqBV/PBBF7Kf45O+eWakJJ9rZnn/mwSrWDQLXfsNTTnJKOp9QlIT4tyJkifVTuplPSnyalLpokEged2SFPZH+dmj4c
# DATA wCT1lRwPQKb3xf7Jvn9w6h8d+1/tnpzsHp197T8/PvHhgf/y5Pjzk90XVf/smL7v/+Rs/+jMf7l/8uLg7Gz/mf/Z197uy5eHB3u7
# DATA nx3u+4e7X+G9UD/Z23955n/1xf6Rf4zdf3Vwuu+fnu3iCwdH/lcnB2cHR59Th3vHL78+Ofj8izPvi+PDZ/sndP3WExidXvRf7p6c
# DATA HeyfIhxfHjzbt2HyN3ZPAewN/6uDsy+OX51p4L3j59DJ1/6PD46eVf39A+po/ycvT/ZPTwEA6PvgBUC8Dw8PjvYOXz0DWKr+Z9DD
# DATA 0fGZf3gAM4NmZ8dVRI1qq3pHYKD/F/sne1/A193PDg4PAF94Z9jzg7MjGIJwt8uQ77063D3xXr46eXl8uo/CFFEInQDCTw5Of+zD
# DATA DASxf/pqV3cE2IU+Xuwe7e3jWNacPVgmnK7/9fErlBYw78NnDlIQUfv+s/3n+3tnB1/uV7ElDHP66sW+4Pv0DDr1dg8P/aP9PYB3
# DATA 9+Rr/3T/5MuDPcLDyf7L3YMTxNLe8ckJ9nJ8hCTUrfHRAx1QO1T57sgujpB69r9E2nh1dIhYONn/01cwT6QQ36UQ7Hv385N9QrJF
# DATA D95XBwAUrpwmCp+JokqvwANDFF8DeR37L46fHTzHJRGi2Ts++nL/61PPxgjg2JDr7mfHiJTPAJADggcgQAzhmj3bfbH7+f6pRRU4
# DATA pieXHlf905f7ewf4AZ4DLcLiHzKajk5hrris8IN04u/C+mIPSJi8ht4r2ARIfEeKaGBs/M0GtmzGXiVI//D4FKnPe7Z7tusTxPD3
# DATA s31sfbJ/BIii/bW7t/fqBPYatsA3AJrTV7D7Do54NXC+tL0PTp55aoMRzT7fPTh8dZInOhz5GFCIXRLxWSvBLU4rVQ8X3z94DkPt
# DATA fSHL5jvb+Gv/C1iKz/ah2e6zLw9oK8o4AOSB4ARmRz0IHpHyejU2IPHyD019pytHlIzUihxWp09CYbOxQ8LmyIYu3MJ52uKEGMai
# DATA /YxTLGjBh5e4qrLkxgvn5QNynGDuoXIY37AVtCRzj4wb1o6lp+BGHR7COqXjlM/84uGmN3QbROah33SYpWOskkBFo1n5QJU7uU7G
# DATA FuwFfjnH7FXJyM6ZMHMYxUWEOdae5QqR6ZQIrOoAYt4tbAvkR8tZeIPiF3wt1S5hgDP/ztSpg69Rih2BOir9Zzr8KFcTyc2RM/sO
# DATA Bq6kTTdOSXhNgLykQ6sZiOJUgnfLLHdIuCphtWzBxaQww/OKwjE6U1hCqsnCc6+kZSUnVveS88UY1rXL1u3TOjiZmbMIZ5JKWMWM
# DATA +0B8yUYvVafitF6vUkcPyCTKghFODOHVb0/0xaILOYJDGWfW6Qu+dAbjlaoG+/jWI2VKnOFW8Ue33jL1RF1kV+QMIqVaFdEjG2cj
# DATA NFdXjtmIxSsPZyn5NthJpQoejZa6qC3OZoTaJuDkh4hIeleVy7PmXsroJJl0O5wn8QgDb4GuHSWxldqPchfN/xCL+/3I939Ir6fq
# DATA FOaP0MRLMtU9wWEv8La+ZdpZ1mThO7cye8miOPj8GE03yB6viFeVSbJi8Jt8m7lXdo8KV1YtlNrqvM309E1bVxiIUoe0lNkJ2wdW
# DATA js11pWgh/1fK1lP7fmLuRznJDbsZeXl9CXC5Tl3yjbp0GsePM37kDnu6Nx1NXZUVaFOuTm93Ey0f7Ntz6r8ZLLIxBxSNWTGx/8Or
# DATA xWKWbT95cnNzU7ucLmvp/PKJygR68iM6wpeRIeBUoMFaL8wdKUjC15JTwX50Cc/TKZb0wgtOghkmNcHcdH6GVY8xDMxFiwwp33Z8
# DATA j5vS03c63hpEcSlv97r5ZKGkI8sQXTqGb/Xm7ExV8b7YCz63KQ/6iIcq1MFUjnfMmHud2FWtKhQH/oa6yotcZnxOLg6iTMPAMUZg
# DATA 4texp6NgkU4Q5yt4uKD8bWZ5w6W8pxSYo5uetClHkpcUDLUThvFiIVlP5ryuuoDpKdGAPn7QUoalDrDmi8x9nUM6opEwFQPi0lvM
# DATA LBFPtrkpQd3vF88rlFWHth9sTb5+jSKQWA2Kq6Epbmh0oQ2TTmFd7W7dCPJc5za49IlE71wvyZoM/iAWp95HdAM0YMJ7cDd87w//
# DATA /if5BzbIwd5+bRL9Hseow79uu01/4V/+b6PdaqjP8nuv2e59z69/FwhYonIFQ/47Xf/v+7sL5/J0fRTL807iyTTAWJCc0OajzlxE
# DATA lN2h43SxAN6L2dzTeCznwCKU05TtRj5w6uWGtMtpJDWuiJdstmr1TQxjPjVnXZSWzJfmUskJVmHkyg652bJGgYufzFlcvdaVs1BU
# DATA LWeSqvYChmjW6trbJ6fUsH9+H8ZG1RSUwQVdBmT6SG+mYJnv7R+hovIZKGyYg52Ow5OzPaV+E0pUmfvw1pTkU0BzEA1gNjktX509
# DATA f3n4VIIglBUJkh8Q92Sq7sC8nIsr+QyTUDY5CUWPgmYb3SShrqaiu3wQ02rRQPa8UvNnQLd9xawvQXNYDmuAxCdztSZPhkH4Gjqv
# DATA 3t8KFhITeh9qNqXCogVNfnJ2ePoEl2sT0SGxGDzfQ7diknMXS/Az2cihm3tHst/dpHfLW7V6rV5RqFYEVgP7KjP0RYu6t2+VX3BI
# DATA jmkgRtPl38n+x3spMYGqFv40+7fh/816p9dz+X+j3mx2/sD/v4t/Tz72T5ZUElAVNwerklMoiDWBvUe1ZI/5Akpd/+MqABM3w6K/
# DATA 6LsK8XgXHTAA1vrxE6+Efhk+l1V6SgnJC3+U+TtKTy6XkFVsj7JSRT0O57cz0D7zTfhn0+yt/3KeZJNgb8z1Wfibf2e/+ARM5Seg
# DATA xhI/GoBVj4XznvzxjJo+CelN02M0hHfL5Yq/8yP/refDP0zu5U/4j1vJDenQ9Igid2Ue+NMa9yph509r3PunNTBvkkW5VCtVzusX
# DATA /qef+vWK/6Mdv+d/anWN/4IomIHlsU1usPIj5yAvbc4uS5UaQ/LyslJ2exbgxXV4usC0tW1KEQaboBZPr2voYf5s93R/8OrkEItj
# DATA vNn2m9V7+jgDSyNdLl7gpX3Ztt+oD2C7gqEB4jH3qMWPnL7uqrB6YNbEk4BnC6OW14FTqWUxWn0vAzTAamBAlUv8bqmC6Cyxu6/k
# DATA 31XMKHf+NrF/uon9qf5ZHJpTckMa4inLmla45R3Y2QtQMgwS0ay+odf25/N0Xi49E2Ypp/LGqkQuVmPAaxlp69z69jxKqnfvrlJG
# DATA mqMCyXtXcfiaOpV85YyH8N/eeU+esHKiRBYHwCP/9E8PTWU+MO6pwETAuaR0FIRynLlSjq5tAp2pECurLfBSOgf96ZgK7pEDE8x5
# DATA rGWc4EU4VNqZ9zYJRFNf/in2hadjIry/1pcrtfxJIioLZ1pxGjTY5XK1jS6UUpPdZoZ5od7ETcVILzXrzW6932g06y0gn0E8DwbB
# DATA GO36gc6pHFAp+dK2tU4CCyE1W062/VKjX29FwXCrGYxao2aj22w16+3WVqdX77U69eZWd9TrNRpb4VY3HG4NW9FWI66HzX4n6EdB
# DATA XO8NS4am1MlZ1TsQ97lD1qV2GPWao2gU96K4U4fXg07Uj7thGDSaW81wq9ndGoVBdxj0+r32VlgfAkSdVj3u91ph1Il6JXeblMJR
# DATA 0On0wu5w2B/F7WgU9vvNKGhFva1GozFq9IJGP+o2olELJ9McbbVanV4TZrM1agbNIOhY/V3wx7uqd6fYXca3tu/g0YRljEzvT06P
# DATA j2oZsQeg3jL9XvXLg6p/TUxxcTuLsWyGv7Oz45eGSJaLEvCx69oiZa4CzHMbGqshkH7sAZiH10Ly3n8BD2ErXwXNTheYF9d7LTNU
# DATA PHalUouSyziDHX8Vv8ENpMozq3v34ugwBi0wU7DOggUOeH5RVQF0oKi7ipBIMvK5of9Hf6Qnw7DhhLiabgkffrQ7Bx21lmT0V6Ch
# DATA B9IBlbSYhtgD8AJ59tkS/UXwFn9Qk3AIFIE6zyEaoa5cAKhXhBKBo2L4Fnp0yoxSLF6KacHUpoYlufUwhTg5hyaAjfNarYbDVH3+
# DATA zoBohhePs/hRwPFY/JpwU37tqXdnrc4YVAOFNYN7B+UfIcp5mJL/l3/pf0Q/1yjCkX0Fqn659Aa2fWO7BFOToagJD87YGN5i+Zwd
# DATA XzCP5kJZ+kFDqNwFM6CEjLrbVvg0aNzJ0eMkCDU9Vh3xuPvy5eB0f+9k/0zTKQG3Cd3gBDavGyVNq844YTJDx35uqGcx/55cl0tB
# DATA nG3CiJuX4aREq1PlWdXAsgmI+kCwNpoV1S29CDJxsQtWy1lwWc61bjSrfnOr4q6R4AfTv4JF+Vw6kankOsCXq2ocKlZUrlxUzBYv
# DATA LRejLcTmnRdkt9NQ10z3s2kwy67SRVmxSrX4jAva2bhaYLlhRGdY+8FfLOP57Ulw82qKYa/yxun+4f7eGbccUFDn+cnxC9tTOWDZ
# DATA X5POvqKsFm7PT3aUQrDhLAQXSdwhIX4KOgS/X5sEs/KCeFvNDKqQZ227Gd5lDrR7fl4KokkyhaUiChjwN9xhJW2UDmB1MIcu060K
# DATA Hl1c2IwBtweBWINtVsbRQFskrpL7tXFRqVj6iNEfyiWAdDSWS4wxhh3eCsqN6mHwgQ4DI2/xH7nZQaaVkgjhhoWcLwbLJX/DhwgJ
# DATA fl7M058G04EqqYw/XWPoWTeGj/rhhZFBhCocoKhT9cIA2Qz+ME/Hsf02zi65HMC2pHJxoDgu8YzyKmblCc/YJgFLItg/J9MhRuJg
# DATA K9n0sUoC52EwxTgN3RGSxOMou7A4cYznmoHpEl4dns9vy4Ls+LoXFjpMPyBEbXICIcpfS/4n5oWnuS6V/DYUopuCZmwNtG01YTjw
# DATA uUDE6HrqUOJH1DVMgr7lICY6Ka0jQkqMw9qJ3Oqpzhx+KuRn4DenY+5hCSVhCSFe1Di9nydwm0Km8IMGZSuYPb7zg6Z/fILZK59h
# DATA mDJCPjeYpRml7xFBMhep8juVPPLVWDtaL/y0Zijk4lMNDIg2phb8pKdMjCcknahmTa0CDBevDeNHH8FWIRYdDYIFwsTSg75d1FSR
# DATA gnJYqbjLJ0PXMJ1fejID048B/hjYI9PaQk8PratWMgQDaF84VLqCqSTC9XXHX5250BZyBiRO/oT7AP7ke8woaBpjv6jXqC17jvUK
# DATA 4btM/6JykX8RJnav/PkPQmw/eKuGMOtU2ih9En4C/63UfpqCdlOqlip3TIobP3hLRHK38R9WZi8mFDIdxTY+uz2ILC6UYzOIfGAr
# DATA CGol5yEo2Iw5rljKv6J3tKvQQu81fvXTmvA/GA21MPNEP6iB1XcJSuAaypCxqZrPNFXsNLP114JpSjOZan7IomnoqUgjENiXCLLF
# DATA v4nDWY8fpGYM8i45Qh1rkODFIuBpfGusIIqcsVbfuPPWf7NQIRsJtYsi2epI04q1wSlFK72p4H/O+SfU01n5tn7LQcYUeS7aHLZL
# DATA oguj4a9SPnV1Ucl1Y2i5qCuRiqiQ7yvJuNLxeVjgY3Lpu0BxQqWIQaImKL3Ql4Yun7wFJJA7gzgTuctbZoaD4w4VTlLVTk6e9LY1
# DATA +TuX9RYKg4qjRpCKz7ZCkQKherDer/HwlSJ+IKuJVh2ZVNxx0f4RYqO8NeQ/ej1skVO87cTzOY6esyQzQs+GkpECM0dgEAEXT9dv
# DATA Yt2ZNu7wXG7xC9IghyjTA8uU8jkbuGT/XZDDwliaFrVq6OA/+MZF0c4t+I02HmPvYY4oMhKDKhrleUkJn0vb/JN0K4LFL+U3212O
# DATA Yu+KDfCcPYYh2rJtgCubNphfXp83ef8AtDGYDZdXi9Kq1jqxXXMP6mi6NUl0sCHFU4b7ZkqZcAMs+cGVrAYYcITvIkIH7NAemBE3
# DATA SqvC1Lgm0clTKD8TvIoQy1Ppjoq2DbaquYBUjKrqrRI/6yjUe82d59OVzj968ufnwebPdjf/rL7ZH1x88oMnNUxWJQOPpSx1YyFl
# DATA HSXh4UXMsFpY/tW8bDIjjmC4i7fd9p0akIZRq1BZPwjf2GI8uKFxoAJ1EthFOBFvmwlRSFDCoP6Jeh9p3fxey/5iXCrqUflzRlkt
# DATA fgOLnZ0CQbMLCng8/Iple56DtmH9njdgLJtrBF1Rl5+uuC+gJ6ppXn7yzfyb6ZNL2HTfrKBWsUxx+KreAJRz+lCFIfB/VmfS1Rw7
# DATA u2BRxyWwHun/lNY5zyfO8vyiYN01bMYcyC/6OkmAlXimRlSDIDm+mZaL3PJVJgGYdtHTc3x4UbgMGkweCym/AGB6WMv57nmf8KMV
# DATA z/uHTNaN39h0v5wyWPaNEZpEDen7nxT2SR76pz7iA40hZ8c4UCHpP9VhErdhWaPjvHGBMy6RKi3q6YoYWFUjSaHTi1KbLYGmCvbr
# DATA XYHGw+xc++xyNqTVqRJ2SnpkiyhdLmpYGB94/5fIO+hwtcWdV1lJxhO2ujXCDjHkbr7ioXTUTYssutcrjszL4speK+zUdB1ZVzia
# DATA BCLyWMoB+9B4HAgskKy6DusOh11mwTyLy3kOV0cvGfErCzk5kLSz9SH0vdRqCTlnqnKhJ7mcME0cA4h8VTTZkpQao7RunQywMnXe
# DATA WzlRoq+yYz8xKyI1CquWY4pvoq5JqEjHcY1+kgdWZMUKjn7qm9UnkpJQK1MVvVmbYIbrZYxOgzVtJSyrI6rGr1+1SJZp9FYdG9Y+
# DATA VXEZY4kWK80Bq9FgWZoaOrt00OBNstjDVK4dv/EUtMmaFP2X7ALUoTBjl+PpZVzcf/v8nxgTkjF2PBgHt0g2s9vvNv+n3ew0Orn8
# DATA n2aj3vpD/s93kv/50ZNlNn8yTKZP4um1P7tdXKXTlrexsfGCb6TzuRytoRM+iZ9ZBg0phOqgCBk1uG+epeFrrJ0Ee7IG3XmqjOj8
# DATA kpie+o7J7OrzaDpBXqG+/jTDW7T5c5pxSRMca5wMVVHSl/BVNZnrPrPbTH3EygvqMzoXPQ8eUkwUtAnghwtktsAFy9hTeTBAHjgY
# DATA oJ5IV2sD+wJoUTOr6GHwzo+JVFix8xCNEePruU0mAWZNUuJqFg+QOXmeF8VYR3c2iyMVwQarFnOpbirbympLMsUSVRuAUh5bViCC
# DATA ju8BO+TAL4jtMv4IPVYq2xfYlQp2++p3ulrUirvi2umXSGcH0UVsnlqtB2kMPHMVpnOZG+pD1tT4inS00xKJ6V6s7xkrUq32/BZk
# DATA 17Z/T/fkZXHGqOG3rFxxbGeeFi+EWhukiazMHsmVBdFBJCTXWhTHM/wgrSs6ZqTuQEuUeS6JS/wzBgbfglSg0QEkMz1pcF6CPUgk
# DATA WEJHlMyz4KE9bUCfeUIFRAQIWsDzC8davkbXVmy1YgD5Z4Tv/MICq2B1qKEsD4lK/oW7wUg/UA6niUyj0vaK0sqtz0ucjWTPMv/E
# DATA mqIzA9LNAf6yOMEp2prFIJoXWSkH+/f9U8EF3WCPVb7kzCEnW2RcEBgzioixZE8lszqKw3Ewt8o4DONxelNbceWqrBAHm+wFWUHk
# DATA /aROuCzpNaRH24UWCG/zUp5KnJ/zyBtReel0OXsM5pyJWWRMHayj4H+N2X3bmRmitjedoeliiB8i7FIU45IywBaRR5ijPh+ks4X0
# DATA 7U5E0bHd7OJcdVZA8Gsa5ifqeP2EdYHeDaIJlFY1r4S8tCJ2ytAZyWDsrDSj5d7cBH2UP/zFMonBIJJM1YpixZTBF2WrTP3CBgNF
# DATA c22cBhFyzILRAK94NAFG+hg6A+HJAOttGJXZayv5xGSXcK4gBrVwb+4cpdNYpjWSYvjUUk7Ey2sGznEAm5SnLw95vfaI2IUM6JdD
# DATA alkiMfj2ziYIFwQ+DkON+UWYao0nWROpUZOmzPXc17fzTiXyMhprDRkOOjQfN0INTwqCXjWIkjkuYKmyGkXxP35kXxI/5OAhdaYS
# DATA lqvF/Z5PsOgx98sHNvk1OZq7pGLnecy/wN9FqFxc2HgOppJdp7QS9umtU0v4qeglDnsiJOZ2oJDo2VyQLd+fg9WmZD6a0gMllcuo
# DATA lVX1raacyLzT2KpLvxGY5nRQaIfreE1S2COo+pYRJmlPLW+u6Ex+vtEPdRcW93F2KkOwbo/CJiLg3L1KREU1Q1Ev+dANSewPYMgr
# DATA CfAzapDSMVE1fufx+djMeFwOhRKw0oC9s06W0yl5sNiKXtPqizgYL67sX7DJEnckiqcjutyndEWtbmXFQ6IvgapwveVhnsy+BRCU
# DATA kjBV4z80/HAeB69NzjgufjYGBbHcFMYdYFnYL5FixV2yt3t0fHSwt3s4ONz9+vjV2eDo+Gxwsr/77OuSYpRy4HmwnGLRrPI8TRdV
# DATA c/zN5psWiyQ7DJURsD3kpdrlOB2W9Yu4hzY/LlVcMch3QdWwhgPZX2X4EmdhMIvNm0jq89LmN9HbRvsO/nxS4rTbGvuIZfRakg2y
# DATA 2wke5S5X+ALOhX4AjIt/vEcKVB5gmoIXPO0Bs/OfYJpn+Ho5y54AFeA1J5vsxSjBIw1e/m0x6WqT1wjSJI3inXraw5MM/CDbQd6B
# DATA AgnMm0H6mr5WHMKSjjhakdeDDJCqHXIyihqV1S8qOrKJjiw0TGv4nzbYm1fxm/PtLSt8TfMAuKzX82QiCp3QCRUAsbFqy1IwxXcF
# DATA PvaDS0KYqjNNN6/QzTGmUDLVRAFj79pSpMmmJ/rGheD1MFazJNopstthmLRc4p9J/8wf5CtpTcS8zqcKQHGlI0n4Gp6KWfO6pbms
# DATA 7LyDoy93Dw+eDfaOX7w8Pto/OpPRLO/GDvkUygQvcFC6yRk0rNKFhss0LiR39zER/X0gvTo63X2+P3i2//Lw+OsXa0Cy+syhGGuV
# DATA RgGHzyiuXcQJbJBgZQkmlAAF9kXZZQQl0Ry+qc3VYWDkAVt3Z/Df7t2fISf4pobCx+EHRYaLYhGS9uWX9oIoukUVpDaka/426f7O
# DATA zevZtFTUgb5kcoXPcAUN/hX7K1cubG3W4GhFqcV94VnCgnrBpYd9CFs/S34W+z/yt/yP/Ua92VZ/bAybzu9d5cP9z3f3vga6O3p+
# DATA 8Png7PgYWP/J5/sltVHUTsVYs1HqeRfoZ0lGALPMNr+LknOJd37MOT2OqPdCCwagYbzp2RBEWXFPfg3Iu1Kbk6gofcyrmRMR3IOD
# DATA 9pwQXkfYJ/ufH5yenXxtramBtYamEKgq4lMjBabMY1W4fcDnmzFvRSk+thvJdOXar+i0JEtBvEQUmmNfjMUxXpjgOtsCuUk5qiZ1
# DATA aXGwLH4u6nOhqc+AU7oY+xbpfZejwArwaQmzq3mK3/f3eAhzJ1UyFVToQM0iTWv+LjPuiGs5YaWYbCElTYKp9KW8Q1UfvTKsrlcl
# DATA s5ov8EIfAFc/ta54yhYpGqrat+GZfGxLdbVdm8w1K6S6CpjIpD+mJFZlhsGzabpJBWFmeGVurH8DODcJEUuVjbu5ydm++JnJkoDQ
# DATA 1a7yiq/xxlkOH2kTLSezrKxfBfE+xTI4gyALk2SHrAN+lT1QA2WfvaXVk1MtsBWsr7gfVBm3snhMLb79xHKfFuVEGu9RTjg6pHW3
# DATA ApRKGnCGIrbqOsg0gyWJeZlM35DhV6pUClRG072z8V2+up4Jr3iCHsVKV7fNKh85PX51sre/jnUanqLX+5MdCtWCXiWaUxANFvGb
# DATA RRkep6jP7GBwdXNLepjhBelzSnU6X6SvYykbS5+Iw2AUL0KrZ14qlc7//Jtso/T27mn14hP4WrUGZlfsx+Qw4tehn9Knue/n5jsz
# DATA aNqONPp9NvYa98ej7W+Ezer/DD21VXHTWh5bByRA5Lnt+cryQFnubr2v7vV4e0W74BEu6d/JC30h+pQgQKyOdQ5PnvsKOSPRr3Fb
# DATA rhgpZr/iyfJVhlDJKXHWMOq1Hd6Z6VyXG2Ffh5guWcHGyXk9Vjwfj1AXrcdqB2tIlRLOUuge/ew+6043clZiTWdGW5ShzVa7Z3hU
# DATA 4ySOWJO/IYomc1QUd3tFzRu/CHKJC6xN+ikglbKGELZE7YnmOPyLdlxVPlwd5VUWq8pi1nOxg8ToLVk+AYue9dvy4Qm96XL1eZH5
# DATA UpbflVlrsfu5bc88Vvf7bHfvx69eDl7unn1RquTAK7C+19jb0j68grZlaiqqoTaz9TzLJbZmN1kVKDSunZdXoBDRmPCRxfO3JTqp
# DATA tm0vrEre21ah4BoFjflXXvK8C7WEA6hejFDEX/0/8mHgXu9uzU4Ut7uMxDk9auagwIMOlmDlUGWDvbUUzG2iQcN/UDFjl+82z/Cu
# DATA Iuz+ms2GC1X+wuWNvI1juvQOYPtZMisb+Krc1RoFIE9hazHmf7TDI5wr9F48RjkQrQCrT36+/2zw7NXJwdHng92TvS8OvsyrCAV+
# DATA FNtL5DYmnCjzxHAp9vD7nwFH2VelDVaRxcwKy3MCi6OeKoUChcYu2Gz36lZkpRfBr+bm8lTCGTMVzFgql979v+//5t0v3v/V+799
# DATA 90v/3T+/+82737771btf8cdfv/+P8OW/vv/5+7+CNv8bP/jtu1/C11+++zX8/Wv8+/5vOQELyUt5pJwolarXKBH2cRxMl7OBMdby
# DATA Dk0n2LOSV4F+nczXWR5oHTKfJr05M5Trqr+us8jhj5TAvGIDIwNRfrmaZW6sI+hvbwGvKNZuVzyvQuOYJYo9e9TS3n78Mdu5lnNt
# DATA u8g7dpezngmXtBpGSbu41yfBQ8fxdMUm57rDypxxzQjLwllOSY/DHHw2uy33NOUesufNTARPuBTKuULlS7M/f8fk9RR48/Imt3Lu
# DATA 6ddJIY2nj3NIP+SBrVipHvGUvAJ6JOXMnaKpOwY7Kb87TFLQgy7Rb+X9XO/BFcfRmr3ihBXsDcOUsOMXuXW8VYowS11xltpXRFVA
# DATA OPfNU8+PAisHR6dnu4eH+88EOAqrL/AGrPucvVU1ZQ3Nw7sCZgWdo/LO3W9/eyr5gPjPakYY9GrBIyYDYpamhN6xcVTouv42QSDs
# DATA i8SPme33/f03eLoyWVB1o/k0GD+RaohGGeG8GrocJxnzpS4sc7890ooQgAPIdHX8iVdnBQPYzOhmUXytUOb++ghnvgnwWapv4qQ/
# DATA EBXa2Q9Cgyqf4IJZo4Dq6AhWL/zYwcb9bmiONz47wKs/jk++hs0xeHW6byAsGo/uFtcoezCgYSZ/hn4a3oR6ROV0kQwLkF2hFWC1
# DATA fN147O5xCRyVxyVn5BHMYm54q/IA0NX3uw8pnQGD8q2JyaB3NlUqFOAtpPG0LF+JA+J3AxiNiWbt6hYtne9u/lmw+TM8AWY+Dmqb
# DATA F2/r1Uazd1eqSr7bXDttlIJkDfAYofHy5PhPYAmBYvAeGLOSlG+/4xe4gfkxhXaKExQk6+H35it2cppQV7Fx+kNWXxi+IqfVA1E7
# DATA 1urwUhaNGr5nR+0mDqLu5PJLebyqLYW4uZR8sNI+mdGta3juuoovOOwzF5aAspopc1NRJrC6kuh2+S7wrPbtS7zXgfpZM8J5Xdui
# DATA mOSBAzpO5yrTukGySr0lzeWhjJEL0Rw45pDv2+2Y1tR2DHEnsqPJN7KaIVBi/wClB5BjwM2KWO8q4PcfyBaoFJjpAomlNkmkUxnr
# DATA 1j5Z96ZaPfdF/nb/m1gc0HgF0KoShwAmeWM9n1S+C3Fh8R1ZjG2FUXR28IpQW/okTgN1moaLXHjFMY08Ca3aYAK8vUlYNrKn1DPR
# DATA YxnuXPnV8OhggL7IwSLlbHek3XLO51+p3ud0UdG2Z/EooHvXwGYf4zUCupgh/jJXpVHxKKE59sAOEboOpbYSUFETm8bLxTwYD9QE
# DATA VX8Zz/Kc9M+ZuCPX4s0OMP4+MbGOlsjFk6NBDUfFCkDPbwea41tUobDyiLjz9u/J5JZ0Q3/VmtZNpoCmgWpXcD7D5sJKsphXPtop
# DATA ChDk0FK8ZmR/06KZgKFyylnOeykDJFa7cXuIogzrrKwaiwvIMcFNY9ysOvlyAhk3OktUSW7EL6065g5aEtRGQ05tdFEgD13PmwLW
# DATA 2uGgfkub/COFCye4YYsGTYvbKx4/X1ljEiMtdFMWA66dhsspU59RCJx9cq/IrbIiYFPZzaBIaRKpW1lZFfXCg6qSZHS7fhfi2Xkn
# DATA xkrHy5nWrMBEy/SX4TIZR/xttuSsVKr4rBtQpi5ShozkjC5S5LGjR1qNC2NQ7pjePxiuj2VU159rMmXd3F8DReFrq6FX7meVUKRS
# DATA RFm3PldWxEWhBXF+n/Vw4a1mT8nh1R1LD+Iz+EWnTCTPZy0w+9NrhgSDq8C5pL0a5d7mNkrOSwdYH5x9dOZt+bH4AEuhF58uMDwZ
# DATA 0M2LB2dfK49+QSYY8ImBBId9DXhZsnuOMFoDkk6+PovxVmNJ8ZFkdZtfrImTWzFyjiPzeAXAIPn8rsA8FLV/PDTs8NEAfbRjw/fY
# DATA xXh2vPdjWIkvjw9fvdh/zIIoZdzY2Hjw+1SRcvG4lo0hsyfTwyasqOSeXVMSs2qfTnKkqzI4CqWAqB6qF89dxg+T/Nqfw33Z5xW0
# DATA arN6R0X2pFQgYR6IdyR04nxxW0B6ALPMjaSUSTJW75TNvCpFQY1icaY7rlp4KV52DcJHDEPxWucUFxXX0G8XpouukbwUhAONaPuB
# DATA SayH323HMFX9FenrNJOz8UpGOzL9/pAgpd1c5yWwo33lBWOhVvDhahnHsan+wPZ99db8e9WXomXXL9+jNzmDFC+jrcRV/TIaKVUs
# DATA yRJXHJWueFM/oIlxn1aXKy+7WilaTQUJ/kpLvT/RX7dao77+LswrR60uD1uxkp0UAnfXbf8eFF+1eSw/xmP0zlWdU2mRH6jpfbDO
# DATA +d3pm0UnzFYamti8UU/zQaXiKIhmROpMkveoqJHdWKIl0pPn4U2DA5IfgwGpGYMByvHBQI5xU9WGOR1q4QoOtd355RJDOS/pSTmK
# DATA tQjbGQyAlwwGFetNDHoOAnmlDIhE8LDQLig2Oy+JXcvtJ5HlUVvzrn2GJLxKEck75485HnJxf7ecqbBp8qsCqqm3U6KCTwMsVqjc
# DATA u3MqHC0d0R/sSiU5OhyeGMplVlOJENJ9jkZXsyToJV5Ffl8H4rz1slCXKjDx5Ef0YyeI/D/vfvHu79/95v3//u5X7/4b5oX8AjNG
# DATA 3v33d79591858UPKZq4ejxFhWDYKZdU/PpUPP45v6dOKZ/30FiY82X+DB1Df/X/vfgtj/9X7v3v3jwLDP8Dgv4a/v/Tf/0f4+N8I
# DATA kn/wMR/Ff/dP8Ms/YILK+/+DUlR+U/Pf/d/v/wpb0K//GWCHZr+Fn6gn+Prr93+L8/r/Kcvl1zizp/67X73/axz43X9//5/f/dP7
# DATA n0Nf/0IZMmrI938rA2LqzH+ivn4Fn37+/v98/zfv//r939WALv4nrP9yFY9nJPKnC7xeljTE7/j+x26r2c3V/2n02o0/1P/5Lv5h
# DATA gbIN8mRLOt7Gtr8RbLWCsD7aakbDUdiOe81ub2s0HHWDaKsVdeN63Gk0wl486o9GQbNf3+pGQRhBs6DXqze2uv0NzH/cIKfxhrqo
# DATA Z0PuU9wwN/dsUDVF+KHV2uptqZzJDQNHu9dv9EYRUEMwjIJ6GI26rWgY1/u9oDtqNuCtftjptPqdaFTvtXvDVtyrx41uPAxa3VEQ
# DATA dTbU7TfUr77qtAiEXr9VAEA3jhtBKwjicBhtDXvDLcBAL46G3WazHza6nWEjitpBo9FtNBpYyiqImu1W0B6F9bC7FW1FLgD2XXtF
# DATA MGx1ep0CIOLesNduB00YZas37MejTtDthv2gGbfaIUw4ajc7rSGsD6zCVn+rHgX9cKvV7wftYavd6A9zQBQU/CoCptGDPViEkmir
# DATA U2/E3eZwBIvS6rWHXSCJbqvTbrVHeMlSVA9G9SbgrNVvACKaI8BVHDUarRZQTBi60DD7GQzpis11kDQ6hdTRbwFl9Outdhx1m0Gn
# DATA M+zV29FWowVoanaDRtjcao2AdLeGXSDcVicGzLSb3XbU7/Ua/TBquZDQPXcDEcJrIGn3O0UoqXcaLZh9s97cCvpbYdAKG0E3bncb
# DATA 3R4sSWcU9/vtLuCnOWwCqLChhvUo7Mb9ehuWC+iqAJBsDQT9biGJRGFcD4fNfmcUjoKwtRV0QtiVQAu9rWG93usOG40YtnKn24zq
# DATA 9WCrvgWkGtZ7veGw1+t3wtxGAVUZQKDjosVQ4B1azQIwYEGawSjegufDRtzsYx23YdBt1mHHjFr1fmOr1Wq0RxFsI1ixMAoasJ0B
# DATA AWG33o2a9a08GPOfDYPpOqpoN9pFMDSjzqg1HMKwnW5Yr/cB+6Nmu9cchY36qN0ebXXCuBf06r0+cK/RsB/0m/3eVnurBStWb3ab
# DATA Lgx0+94ItJwbsKPXQNKEVSyiz06r2QMC3er2us1evdPpRc1oq98cRb1hY9jcajYao/ao02z0R/1+NNwKO/VOewhbGTY00HBjVABJ
# DATA BlbXujVpN7aKiDOGJe6Muv1hK4p6vbDT7wGXHLV7nU4I26cx7HX7o0bQAA7S6CBrjUdb9Xq4FbeDFjDcoL0GikEIzGycXq6BBiit
# DATA X0ipje4QxEanE9eDKB4C3ntbW0Pgm1ErrAfdYbsfNzod4CHDqA6k2o8Be+16N+gMh40wiBt1FxxS+AeSlJksbtft23anaIGiftQA
# DATA xhA24H+wP9uwNdtxpw0U3O3AgsWNCJZi1G904l4URlGzsRX32yDgWr1mI+5HOViUabxm43aarSIYYCX6wwDwPGrAQPBvC5DTQtyH
# DATA bdhNMexdYLFR1AdOG0VbcTzqjjp9EAmj/rDTr+dg4OqlA5Ln63DRKKIS2A3tDrCxfhgCAYb9LrD2Rj3earRhZ9Tb7XDYCXujfrPb
# DATA GdVj2Kmj1lYMfL0V9vAmujwvtc2udcKuDatbyNSbKGRjGDgMuq0waLbCbr8dBbDJet0o7ndg33ZBvre77aDfAmHXBc4XNyNETtjo
# DATA rAdkYO6xXIMaYApFJNuvN4J6HGxtNYJhu91obgG3bUSdBvzQ7wzDBmAESHS4Bfyl0QuDcFTvhl1QQZrA35GK7wEpStHEXksyrSIG
# DATA 12j36x1ARzwMgX67EYjhZiMYtUDYhM3GsAto6wM/BehAUncbwPgQ6rjd6DXrsI/uWSpTwHAdz23VO0VqEnAP2BzNUaPejoN2AFTT
# DATA Q9nWi7a24L914LLtqDcKQL2Je40gam91+sMtWM5wBPgaBsN7QJrdIwxR5+gUymP4v1YEm6kXtGFnbwUxqEzDrSjudDtAzK1R1BwC
# DATA VM1OPWp1oyHstQj2VBDU+0DfYdcFZzFeK4zbW90ittLo94AoQN6CbB02mh0gmzAMga+PQCz16uFoC+QhEMioHTXjYAjcH1q2QCIP
# DATA u/VeK0cvy9HN4HIZzKN1nBbIoUhNG7VAusKW7YSwiYLGqLMFKk8QdBsh8Pz6CNhIuBX1AapmuwEKXdgHVTrc6jRgX3XqeZ2EnUSb
# DATA sBb36ASggRctRh+WGBYDxgqDEcicoAMcowmCrx8A82h1A8BKcxgCm98C1goUHIOq1osaIyCRKFY6gSfAbPDNTkiM9PWaL94lKqw1
# DATA a40+0Ped970//Psg+98o4P8G9393QTvL2/+g2/3B/v+3rf/7GdaKCKa+OnQxl4Q3Kf+LpYOSyWRJGkfVT0cjqpHG9OSHKd4jeF/d
# DATA X76eU32L5/Npqr5c/iyZqc940c04GaqvSfq7Fwe+Wi6Ssa4PHMzRT6G/xpOZ/Z1LBmN+wsnu3hneelHkMCt5z4+Pz/ZPMDmj9M30
# DATA +/7J/ouj3b1Xp2eDL/YPX+6fnA6+bHwDzfaPnlGb7/vwabCu1e7R3hfHJ3SjOblq8YTYfLhR/nRS+XNuOfjs1dGzw/3B6Re7wGZ3
# DATA SvYtIKUfbFS85weH+6eYjlLKb/AS53mKqorfbLdE3mle9JujJtiXF5eMxYbvaEOWbo8cq085WaJbWra3cuHblpczUE7PXYFwZo28
# DATA XgdcearVMUJLgaMEf3esY5qQJaH5TssVo0RPSAw457tlSuHv4ifDj9pjVap4L3Z/MjjZ/QpLy3fdIhr0CBccnjVzj3Iny6IyLraq
# DATA a4iVuaM4BDjKTkUMiQzRc3XFyZAvN6kSgesydXJbidWpvCvbtiZHfKkBZlSry3LlfZHeg9exum1521tblK5EtabUf8qfbm9apx/w
# DATA +3lt88L+qfJx5dOSipHee8ZB7i8Q5iVQ6eJMmK8/wBsSYnWdhyRqYthnQVdHlkub6hAN5V6MEj4itljOYPNijXEMrWCEV0ovYj2i
# DATA JAN0YD1HrhxTbnCdoop3X/UBdXbTQKNKd9ZKumtnHRkGvJMm4aNjc/sVvPUXcT1M03HZdAq/WjPRpbKBVGjTCTpZIuzYBMaP1Sry
# DATA Dg0xpanMPLLi/8hv3LcYz/TNfLIcozRdxHNzRkl4LRYdmTphNvpalfa+nCeXqcrg+bKH3LYWTyPO3gG2/GCO8YG5nakIQrVQJA6T
# DATA qTw8397EUz3Y/wWDhM+LSigjWGV8aGcVoch4tnu265ekgqK9MfDh3u7eF/u+LQdog6jvreYd7QXst1J5zMn6V9P4zYzvDXFm6ctV
# DATA RWY9cF4ssnSlHCYCyiy8d61fyIWMRseQsYJpCAqEy494Oed4efiszGzI/4T5kdCngtihUXk7B6FFypXzuixJebhR2qicNy40W6Ti
# DATA UJrd6YSWewYAgQLdFIvpDYK3XgLu3G3jZxiuau8qUyc5UNVTJsGbZLKc7CgmbzjkgwU380fLV/H/BWObTjtgxTDMSVmOgznVdDBn
# DATA /K1D50iNPEA6g3UvAfFV/CDDZnEwMWPRFXg78jOdQijLTKDPhkM7JByAK8jzR8BLtc4WaeqPMdPGpZK8rNPXLXCdjPI8sC5ZwOHx
# DATA Bxi91ex1tx6DK+loZXyZsXXODXvWx51jEZO4J96W2IqlO7RF2FSxir8Jw5V0rY47uq4UXj1Xb108uK9eTbPlbEbZqGpHKbhLlX99
# DATA CcvQqZlcfHtZWwyVo92q0RxkfdCQLLTownG32gt3zFh3SvZYpafoqao8JfsN15YUbn2qkEuiqKOd8g1p7H4w83KFrahSxXNT5ZQK
# DATA wKdyVtLGipGIq2dOiG5ewBrDT7PbvwQNv/KXonT+JWuc34DKWZGjo48Qhw52ESiqmbMiay0scrEKjUREGaktsjn0DiDnEu+Ah+kC
# DATA ezDVYz4UbpUz68KNyUll7phhwZzsTM4dLhRcdf+HvtMI6UAx7A+EAwvlmd2QLSfu8I4OyASg6nYghYmV8Ag+xrS1joviVrBkEVeK
# DATA l4QyYGtVKUsmZRMdOfgWV3+bRRidntfVmfi0ji5yRmfL5QDP22KzRy4bk7TH1So99hkgh8PrbXynLA25r64sSiJNwq5cJOzb6UVX
# DATA /GWrhSQF1ily1Qziz9wiryBQ8yJ+dT8fcB0uiCeHIfhRykXUcB+UHBEjrOajHS1wNCbuP8+8qu3xxeJrWI/T8yoL0pdf2uKYWvOR
# DATA lcpKvXm5/xIhd+ndQu5Km+JKUetJXl3NOMH7SgF31kWna4hfX7e3QjbAvsx5Dpn6PURmikfrlwqSb1c6wE1kvQKbQPmiqqyxVKr2
# DATA BrWa0uiVfHEMKYVoYFhT/8wc6ZaVxD368ccycwXDNo5xt7r8+hyiC7pz/E5Spjm9nha7bNGKWutKvr2qAtdFUEXrnwzjKMpp/ZZS
# DATA nbMb5cx4znbMV+C7x4isgv4KNoJt0YkxjING5OAr8T2XaG6d97YvCgxCxwikbbDe5HOUIzWMKBfyFZl/d11x1fVCR+GuQPr8LJGT
# DATA +OyprQ27bbGKZMiqJlcrX5fsA3Tg1j6H/+DxZdr36fCnO0la+wzX+eC4zH1XCi0HIKmc4aBcX3nDQTT3R8i8fXea2YrYUyqgnFmm
# DATA WYhrmA2dgkng8Hy6YKc032YzSDKwDSwTxDC5glTFQaBi+bG8wgblAemKrYe42hnMAcTVbX4Rs5wjgjslEcndF7oc+BmYjVLpV79Y
# DATA k9K92stonijRy9jDGiNPSmacmq488s03+Z8f54HAa8ZXSFTwWMqfdEHhYo1wYaE8fkO+epoZN6kwZakbOm4G2qzbEa1qls7Kis9V
# DATA 1nF3/ZrD5tVVTavPtUo1jeJ5kUwJAxBSdjW8h0RKulzMlnRuwBBm5QEa5ncU6d6sodxCGSAnHB8SBXmv1nSU8kEjAuYsmB/AL+VV
# DATA fQ4bEr1V+SNCqD5ixMLfcbSFqg+CoN2GP0XHcjC7n5Yc36/aCHKli8W3Nafj38rEyNAqm8dZVma84QYmlRsrKhBUO3VdUVuEBgsK
# DATA XbUNF/Uh++xB1x318qFWDb3k5+wxAfMTjkSx55AKomDjmkxdub60iy3/pog4I6bwRl5G5XkC9P1mm/6LXLtev1DdsP1CD/AIVDC9
# DATA jNE7bkuyKr7g1pO0pDl0pKDAIJrS07h+OUe5xE6h9vZeWuet1o5qZdqZWxZ0wQrtoXyiP9XQgcAFNlh/qWh2QrE7sX+ct0sFGpwi
# DATA k5wBo90pqO/qnr7cPzk9OD5SA3Nljxr7RB/j6pNepZAYRzPUbwVmhZaLOaPOsuY+yIRzMcF3Bz3GiHsMK7TdxPZTRSJ4szZV2lDn
# DATA mZwqoGsW2CEcIkNTVsVZ9e8aU+RwEsTI+j2WTGx7V7siMaHGeCO3Vad5t+T2WlPXrXmsCw0LPt6WVjrQTFxsvW2Ht9/dK4Ac11fl
# DATA 7s7aeGXrtgecZJXewRCjutcJ2c90sdPUl7orniflkFdcAGr9H+nit9wFumft7bdsEj61bRlA1rP7WUfFeY3gVDdCUmu1RdhfILJj
# DATA wGyRpZjy2RheJb6FNfxJkbdlbKrONZoeYf7SjWxc5mheNlBZd7xRnPmbN/U6R7pMmzV1gB4pAs1JNXVxku6XTeB7rv4STQns405H
# DATA TvcpA9d0A4iz1t17qDDOyglw07gopLO2/uKj0XAZT2N12Y2Xu3V11eegD1Lf625Q5SddT4M6A6jP/dmHAQvOAHIJrpegYsXzay60
# DATA FQWYERJZQNd8qRTnU+JIBrv0Vq66oXqYud4kSQl32FNfchjoCgaAF3RdWKoRFdFcmBwmQyK1gvJF+bUu2z7B++vHib63nhRizDUK
# DATA iMNQOTCVhISUiZ8xLD9K3uyUamLgbWIUJJnvWBuosp6yfkdnjq45buAUeeQwIcW3H/OeduK022573dRU+1db7t7SCWmmz96rHoqL
# DATA dghtCmmi3RPjh8KbmulJjTLTlNPoLX2r7e//5OAUtoR8AxG+/+Ll2dd395RYWXnyfX93SnctWcFvvL5pthyOk+yKtkGGst7sAXW/
# DATA 6FWSFXQ3m6chWCl4GJ/Khyxgy8RLYAp8pZ+vgksqsQOLP0iaXtHsfxdmdD9DAkpRx90LeBPXQyHcF10Q/a/LqgrrY+DkNR2uL5Dg
# DATA NMujyTyR2yvMPSof2ZzE+l0hV7+J9OxUljHb/9E4Fx+K8u4BaSALlUy7gkownBxZm08W89jaTLavwVU91noyhEhowzuvOx5cO02J
# DATA XtDhejAtK7+XwgPpTNGaXToArQOqp4YxglJV610PFAzI1zC4tzFh6dGtJfj76OZIUx8GDy/IavMHShuoagYakVQtghBoyJKsLV13
# DATA QNTocfGrjHPrXceYX+nELnjAJQuU1ktNJU3IMtB01QPWV/mLpREzSKwWVx4uhMG0+b/IGYN86u13n//faHSavZX8/0b3D/n/38W/
# DATA jY2NkxgrVPnZckYX1sSRVRmZc7illnWATgFMCI2gcYjKxmg5tu+mvSfdn9L1PyBJfzkUfUb/cqs/os/V8072Xx6fHpwdnxxQpjsf
# DATA SJISMOhvuLwK57UkfTJOFwsw6Z+YC2x1mZiVn/LXNq3vY7WyjNNfweN83+MUNLAiqPIPCm5x4c64zM39c1WVcFZ/yQ9Dv0PPdx7f
# DATA uEhItfB5tVjMsu0nTy5BF1kO0SuuhzvJTeLOmawB81FdMBx33sGL3c+x/mDuHIT4kbbP65v9YHPEyT8V79n+7rPDgyPMgacYrgq0
# DATA zNIsoWpK+tYEk/1X+uOSc63cSjTYXHYt+dJ/XKLgryqEnm81l2bbupkCA3ZYMB5gSe4ybylMJ08XlHGxetOLLuFj3WtEryG4/L4V
# DATA TtBp2hgFwodcMPIg4psa83EHhVcr+mC6IDXU6pHvLmA4H7gJx7lxtWwBcgKLcBZcZqaC6Ccrz5+RNW2aeKv3KFpvPPJ6hnR+SYEv
# DATA c61EjTuRiyyt2sM36D09hylIsbaRe98gF3u0aYlq1Nks6Fwv4kpBVvS1y+UNTheOcs/bkWdg7nyUrWh1XrmwFxQAzxdbvrykom8y
# DATA UsJO6Tzw1izpIBdvBnPP4l3On0IyAk0HNEvJasKR6Mpga1Z+MM5SpnayQDNxicHvSZDFWS3X6+51CvZgkL3Gnp9R8UH03HAHePaM
# DATA 3oOO/J9ihjL/HmHH8Xjkdla8goVz4wR6Fx/ytAB7FwXFtVQFS2vjYGo9noRJwkUNxRy6m/HK50rF9oyNdexPUdb2mhtAC9e+6NbP
# DATA tfCcmy8XbjSNX1JHeAjt5Y9RCa6SmB6wKpzL7UOtl299aNURTs1wnVvJ9a+bJKVrkxSmi3GCsnUJjurqhzt+Pe/IPePSlsplQExP
# DATA tFPQNIKIkmhAuQftPTJ3yZDjY8fSGmrz5bR8LgUtsUgfTu+iyilg4tQNg9kCL4CW6fKPGClRHxmUnQmo+6161QBecbJQ1IjZIoLW
# DATA lIfTfnwijlA9LAmsMTxDB1UcZXrO42SSLNzcTCvDPD82gGStIC+J20ZWfYh8H2wjzh1VN+/xfVt8yagTmpVmHJk107lN4nHER6Hw
# DATA NgJ4c5vf55ivjIW1CAcstZRJn1D5eiG9kqqzGHBhRV3I3EmRUkvNsmjl8rnLebqk+xPUzGAI+8o/9aK+O1vGBtMR8x7zF8i8fVsj
# DATA 2rvDxOKPqXMXHGdFdO/uhYdlq/Qi1/iUsrqv43gmwOHlB8BM1b6h3yxdJr+JELPN+gouHBQr4rSGtGxrSWjM3KMK5He2XnDihvdl
# DATA cuv+mAE+mJ/wUu4jsKqqqy6QkyTsI7Rvi82vHKd+qrLjdjq0hmX9Jb7uPdJ2GjoK6SLVCA/qsT41ES2/VLEuUNecHAHAdd1+EPIo
# DATA B7YmRTWAoUndu8uZKd2u6LhhgQxa6X1cvNtUpdMFcM4wt/dchmcNSYf50Ga/j8XpPDUxJnHuw3Q5JUvT8URKA0fvLdjYZnhLC+bD
# DATA xnjfHAjCe1DKm3ktPpWOsSM5RSNHH646OuH0gxV75TfO7+of7ehNv11UkvNEy0xBETAe3DzR9nrhyJ7YHbCbkfXH87nr7R1Cu9f3
# DATA hiNdM6CAiz94Cfr3fS3eRvA+omwTIxJsy0TxOEab9inwFJ+K8FYVO5wBEVLqoNSud3W9ldWdT6gOr16aSk5n4yX9ZMdvPC5IaekR
# DATA p/pjUdhSlofVFLMmMuswXY75+jx0wo9vlWKbLNYtDvc3Ku3hogLIbwX2O9s7o01lIYanunow3ZquGGyOUkqVb+Na/+AivLZJ9CEF
# DATA fVn2YFyTr2LaUZbrmvbIaq3yvKwAW68rG/IBX7aS1G5ZXHEJq7va6AvJ7P/1nMO6SMPvcYwH6r80e42W6/+t9zq9P9R//a78v19K
# DATA VFXnAwrnkIu82Okqtj8qLGChM4O7z9+bq9tyr/u36r8EO+wlmNxv1niDLd+v1Gux60/wQWdSW+UsF3sddvJlKKzEaL53jTTd+w8y
# DATA U2LS1XL6mnxvC+CJ42AyjIJt54iCZe1VsEZGPkLLEClFkPpzjxzx84IKGSrkzaGqRXAJ/CgD20cpP3J5M83HRMmsdHZLy6cGT1Rh
# DATA Fr4MZFXRH8PiFr6n+eMmOynWd2Fls8rVmpxkyBUB6ASB81goj5/DHO9TJ9/9l3e/5NreqpD3P8Cf377/+fu/fvfPQpmb737z7u/x
# DATA Cvt3/4SFwHUlD4E/sw765a6glss/7TN15pmcT31Emfm7B2dAtcZlBlR6HAuQ/+aBGVDiNGmnb4PzEqV1X2z7ARFpgATKpMFz4s/m
# DATA IqFAloKu4OSbhJYzXGBQDsxVfZYQlJzoqYW41fSgWYKON6SZc8aHe085jsI/kzNCcOf4MDlgS7Dp0+B0oUwytbOg07ndEm90SBZW
# DATA Q/nhwbOA7/4vhVeu505Y/837vyGSwkru8AnLv7//G6oJ//4/weN/pPLz/wwv/QsfGSwooC/EYoFIxxDQEgDmpu6UZQIKJlG3jYQT
# DATA zCfw4e5BmP8LFp7/DRL5u78HqkFYfsNl8bEsPVCKVZge692/+2eYys/h+9+uhZdIBiCsmsgCwX6eg/uiOCNMrjsbWYGlt3qUu823
# DATA sInvNsEeWb7ZfIsd3tWAc9cuf1bKpWPNlAtjdE8Qy+p5+y1DqQv/XajBeJjSihVjwgZ0cR4tgTqZZD1kY8I53/uYLEubG8FCwDL8
# DATA 6t2/vP+7gl38i1Kl6NzVmjvXH4mOP5ZoWImvZs+fiDfT0xdusgPjQ6fGjPYX7/4Rvvzy/V/7+Ac/AJnB7O7lWY8/9uJCbKoA4G1p
# DATA xRUAVCxwbSf0UUXCPnjWsKX+zqe99muaKN8OwT/D3H/+7l/g/37xiLUmVkyXuxD/Jtg4JVPJGmNRYqon7YeCaOlb5unn/4O9d22O
# DATA I7sOBP0ZvyJJTTgr2YUCQLLZ6iKLGjSJ7sY0CXAAUN0tEK4pVCWIEgtV5coqghCFCNmy1+OwdmzP7ofZiZiddex+3QipLVltSS1F
# DATA 7C8g/8L8kj2v+76ZVQDZrRmPNJ4mKvPmfZx77jnnnudVY7+AA7Ai7LNY6Y1Oh0jRV+hIrASHgT5nyBxORqdwJWqrT9qzyUDIKU/h
# DATA HX1KrK9YOuF2CvpIYAjOZQHZixFi4og/F0L8o1f/BH///auvEoDwL6j8yM+pCghi4m9efZl81J9+PDv0A7jL9ZTWGjjGlTJyZXYG
# DATA B2qyz68pg4NKpnbt2o1LnRdBBlzAjyqQRERAJZCocBXY0+40FPucgj5I8rKmL/FVyIxLVn0r7dRawY8iq/yvxBB/LpvENVWkBkoC
# DATA G8VnBM5MQr0CPUy4VzeUQk133xa9DnwjKrOmVgln2sffUgJXDhgWfKsF8tC+koUOaO1KckLhRBCXWMOBsx8vr12jl05UjExESyVU
# DATA gZUED/1OCSJePIw9d2jMrDfFQ9dUmBc9kjgEoWTTRVCV2IIsWlIdqsb/CAUUxBiQaZxrK8JLJT5VW9B16KL1jbMCzsLAwHNeHEh9
# DATA UP3ZqBByQdJAWolbfxeKMEBf7TPj0AqWzaA5SnGIj1zy58dWbjJa1Rx3AEfqlDU5cudCvaDeLegmlEojq/6PNOs/g4X8LYoPIN+F
# DATA oic8+gLIyo+JD33pgQTFV/jq9V9ZRxEfOlcjojc67WL/6KwtcbKSaMzGmX7kam2tapEsJrsfry9DoxjdswTvL2AnmbQDkU/LApd5
# DATA gumkCfLjWw6zJ+sF+VzMTmonHOuuK7Na7b5dxgvKsfjVF9HFw7pxr/49yRW/SbDSFpJMePDbV/9syQ1IowrHzrlgQL+I5o5OpWZF
# DATA xoesEh3N+0W7c1iMBrOpOKOnjQa5R9FbTHRZlMTyKx5a0ykEKCzAyhOgkgosLoDBhYaESMAOgJeIn78j9P9JEgXsL9LoutQKioWG
# DATA Rt72BTIxrD8GR+mvsQIaH6cLDU4jos7ai3FH+xw7UcRSE6RaJ+HVaRVxRn09moRYHnys0jZE/RDKIQ9Ew+lojnCr2jrm5JpMNDx3
# DATA qnWoByowCaPvLgaN9oXk8PXs4OACh48IjJZTkBr+HJnDq3/Eg2ZRUE1zv8IbDR1LJcKUXmiYwRF1LMszYS3MlNMO9tTuKLqvJf1c
# DATA fnvlPvMXsOp/ZAb7+n+Bv7+cs9MmpZM1ZTuLhnKqtG4FnvpVhYjZak6Lq6i72vw9/k+4rXgng239C9bM8KG9BLehtdkylKX3NCHK
# DATA zBxd9ik25Zr8i/Zem4d+K7k3AImt3zVGUNRgF+RCx2MJk71tnCF6Tist04t6mEXdwWB0yjpAH3B1BUp92z/QPqniurp2cO7Y8tXc
# DATA zYnUjwjhyFtBLgoy8gLuTFSV8R/ptP0ST1fZ0VOCGnpCtJyRl4J9eemL0OxOse4InyAljAr9brsQCZ0OjXqqztB5fFuLzvO8V2Pl
# DATA vrujV69evYczor2Bcz7rDIjS9+SeIl7yQ2XbmB53UGMh0W3suGioKxpPXJ6gk09JrVeTjyiUBej4KyeF8lQvahmSpeiHFblejFQR
# DATA vP6DVKHdpxDs77Ts1EiVUofK0kU/yM/DCJxMwL/9hkoGU4/UPnX/RLVQUSMJR24BBVWZwHKRBFGlrKjUPwTNRNaOo63AlWLCfsxp
# DATA MeJGRZonv3C8O6LJ+52K1JRIrDSj5n7zOikJaunhYHTIhRD46lPiAcMMcsG0Ux4kLso4W/MYpyurBMmxpNOluICJSKvEOM0a5MGF
# DATA RbXfi5jmCyx8f/eXIMzA2C11jDy7NVcuolwOuchRnCOgXEA4+WYreLPvjRNFqzSPdFJIgclaRc7Y5vjhpcRn32Z47bTztNpnSBtE
# DATA F+vP6NjT30ctclfdVtVS+cEttixSdS7aWPmGXrYMugr45e9Z2xxBEkvjzJvk+h9wF2zajvolKzWvtWWc/w9Dh/WzoB67zAqPip5U
# DATA M54cxS+hHijV48XY2aHPykgkav2K7vwa7fLbRgflkOuOp5TlPuCUejICt5jbpw8ZdXpD5uKpEelDxC5NkQLe6/fNNKC0ZxHF2Umy
# DATA P2wczjBrS0n3RV7aj7qp+ZDRV1gFmKDrWD17lcKmbic0ZO/QkoQiwl5pTDpR4UwZUTArEn2fzfHeZWa0e1bAjWbjBdzv1i7pc+hU
# DATA M/p9+P+trd68sebXf1+9eXP1D/5/35D/396kMyz4UMKFlmtgASPD+J9CYhxQm5BP4AZrgr2BTqHkPJpNuS3lFYEm6DPeGRSLl37r
# DATA jsZnb17Urf8UJq9/TTvTxSPJVam3yQBFbs484z5DN2a0zNJ85BmtKDHtSM1Sx79mQ/rbLSGHB5nrsgyBUU4xsAoPO92i26RLA1nL
# DATA ZIORtDFAqtVSuWSbtSqv2hmSHvpDr20gAIzXbks0+E+ABqhYBeDeuDsgS3ZReZU81OSBZV5DB41OZD3p9TtPhyMQrLus8wDZmdLO
# DATA TEdJcTw61YhCRI4QhaTZmcyEA8gIY8T2DR+z5Yle1ZPRmLHTiUmUBI4EQq7xZd9lVBEcV/3A37SM+2eDKw3pl5VZ5nxoLKJVQG+R
# DATA PxPvkX9GQ55b6kStjKshzC3eE87g/4HLwj+jhi0YiEyA6KbiurVFy/qockIq3ZGJWXbno8GER4wySrYDPcb1N5t1pX3M2EfRrYL1
# DATA 2V/5bhdwHXv1O9e5AuesU8XCDWza7lACC9trWA6ErstnI5kp3tdG5KwZ9+F6YmIbJM+xBSB2zYCPKaV5Z9rYbW8+3L6/UeNMx9M2
# DATA vjM+s9jwj5PVEbDF8tT06NQmXwNpwZv3iO62OfxaBGP+M91SfwpwhCsp3zt/RT42v0Ud0u/QvozbAtfQXwNkgzv5b17/mO3vePv+
# DATA JfshksH+16//Q+omgmwLrOWqKtB2nCxSfJQ2DT5iOlCOBWkmnP45Jb2q/Ex+iOBZW6MCjc/hroVqXYEGPKArJqebUE/ht18EJD6v
# DATA ptGlAkCLLhyBvkyK5LrhFOPBvQTZM9SpWK6yOTwhbW9N2sdTYUtVAcSRoxGq1RXRKYTEBfIjDeQqEAWfdh9sfeLik9ad6iY7Gx+F
# DATA TfTb+5s7FW93t+95/ZdqXBcnkIh2RJV+ikj3Kxsl2UZuIWXckbBifky97Ed8qt57jw0cpYfnAgv7B8B3Vu78jJb0i+T1XzBRQ5fc
# DATA 6gXBcSLv738S/10FCPwIKB3Zm1GB9Cv04IVH7PJWswa4tQoChDfKlwnW79BOHp3xeHDWdqkd/4NxWXSRd9ipuqRQk2ZJ3RCSI0ao
# DATA QxoVbGng9vt8jg/q+Hy7vXN/e+vB53BW6Reg18a9ve0d/WBr+8PtBw+2P5VkqvYlVM4HNDui02HGdKyMNefMW0edNJF6UkIiDuqJ
# DATA esLU4cDB8JAgK4uX7khIktURE6V4mamL0twv2UuQXH1+Le4GiBVIgMXXCUkvN7dkCMetlnY0rr0I6F0Mqghyzs1n3prlKgBwBgca
# DATA iz36fXgsRfMqQufdAUiXzsgSw6OvFOKvaGk+UKBt93t2EvcguiDUq1nYxIZFLgfMqpe8J8NI3w4kTbQ3jtEZkjuXt8OSQ0PSMytL
# DATA 6wrp+9iKUFfSOpsnqppmXFLJRFO4Scn1J8EiC0wHXZM1YALaiM+II9FFV8GOVc5shQl7s4IJx6ZlrWQp6BpeBX3DM7tzZzPVmfNU
# DATA pwtINP8RKOTPSAIk10E1Nn6uBMYQSzJbvjM3Dn+NBGczSQNpscNiNA2CJoChDiHCFoxUs6HK9dpLNQXKvQgkNqbon4vIcyCUEZX4
# DATA iq0RCTAmtCH8mh2ojdmEuAq57v8jORiSLyGJ3hRLEorMdZ5hHZ1h5a8UszSz3EVP9lPUF+zKQ+2WKjmX28dwLVS3OB1Pi6TC5TqW
# DATA p7Y0BthngQxM7+gh3LMx74Xcu/kjsqI1V7gGDT/hoCPlSY8XH/emCB00cIpkfwSw8xQrxpVvZgAFZaXG32O4LJ+OJj39G24S83fu
# DATA 70w8xZ/ZyhPX1EWM4yvcURAH/pw94JlB/Ig4wm8S2kgQRCRuCUX1139FJqd/Lr+A6iRjRmVRq+HcKVZPbVNdloe4gH/96SzHTK/4
# DATA 59Gk8/TElFFxkguVbYXkK1J50qCBeKWoXDEUINnOh89rqJKV4t12gppn+Zk81V3HotI6U5g8RqZN0j+pfaeZv8Ad2U+eTA/eyb6D
# DATA eGBCbaBHiZ7B19dajWv/KrXJKJbLzlHJXZNeOUsQSlGNhx5dxRecsA6LBOj2HDKatJs4faQhLY2KqrOjQedp0aIuK+wJ0j/+oyoh
# DATA q0LIVF3lnXAAeeWk2oXPBeDjyejFGau/eR7OIa0nz/rDXivtdnq9s9ToXTRsa9+5c8UqK9pYPshc4HJ3DN/ad4K2YuFEXSN6NJE8
# DATA KrKmpiE1v4D7cDSkbGnqwyU3GxZKELOh2YZhbB9kebIFGvibtlOYmpX6ixzbsee7VsEhN6eWoAxCjUMfn/aHjs+7OnSCIQiUk+xP
# DATA ak+Ka5T9fkLm2yfFO1lt/09uA67WbmdB6kjLG4LXI8UM6R84S7QBDDp+dJ1y7vHfNw4Y42IWJBDFiBuuWg6rQzshi1/bnPDQyhSD
# DATA SRLQp4LzPYQJA9kez5XumAR8y8moaJ06mQtMhm5z6cuUI1G5E3wkf6ueXqqewmo4bnAV5vc44iAreyb8fcThZEj8XQDKXdB5e0l6
# DATA NOrKjfWmmb+jPSwahDQ4QJYs+w/PvcstwVHlc6Nq7SHu2NUFC0ebKJg6n/P8AzIVvF0ih/g5CRC/QFmBhISv6Jr5c37yBUoTvyNf
# DATA hS9AovhbePobYjqTHGMkcqYgt+1LDF1k8BLDoRqkUNJvXv9NWp6MTpfbxIQ69cRSywRyGrMkrRg2SjgkgC2jT9JHEh6LhImd69pC
# DATA QcnyoL5PqBwlVqb1cTQ9u8t9GOuAsqdqTVZQWYxqgasy8zQEDR8UoMK/ys+/xBadsMbLU8xqvcd7771XPgAlYj+3dwRmrypr9voq
# DATA AkTvh1CPpg3ryK4txaGi74nCxNRAw+eUdgzt4yRI1k01DlMIbyY+kNSCpWb8UMJ6KXFolUwZpijTfe7zX05a132Da6TtNRPCGwF9
# DATA oLQeXloxYSqcV4yAzByM0256souSfJRJhISf/mQ0pBsxQxTuDVOuxl1EJKKSMAeBEwp48LkG/L4S4HFLyBfM0r0oYieXGWUSsmfk
# DATA g1+9SC23AtpK0nIG28pzQXkNp2Kq8hy4IS6LSXnW0cbkHDx90X3SuJGqDdRInVAj13vX5siX30r2jnPguMU0UViHp6kzmx6PJn04
# DATA df3nuQQeDvNTnNRtEWe5mhDbvcaYkHU6GoU1N46Ueao/LJsCaVIm/aeUf7XlHi/aEEuLrgP7eN/rFl3zvUAi60fGS5PYX1474ISp
# DATA SgguE6hZ8NRSNIyophqVlB3njSidse4CpqeXMEyT9+3cTUxotr8cRW3y505Hvtl32h+QUzp2qw4p2gRoVkjQJX+gfujWQbeyj6Zy
# DATA kDjJHjDM7wPWL1MQqtGQyGMSACVVoDyCw+EFk5pOzAmqi3u7daZwuKO0LsW21CwVxUFfLzyOAnReDN3pZSG4xqTlGIZpYpnlpO76
# DATA G4kxuYZN1VrF3yy9lhpXfJVssA+y0GQ8Gog3GD2DDVgmO/hM3AudxJy27kV5xUeyHu5LgXCllqgn1yxdC6rG+10yPkt+FPc9Oe7u
# DATA KjJJDQ68MYl0huTXdgDntdr09kCrjCgbnnbvr6DiKrWbUmIqVyaMTqYNs/Qx+KmVTkCNs688fg9Ho0HNzhUnf/Oid6e8C5pwSMEt
# DATA BW1EFRJqiHg3EzU8fdYkNw6QZ/Ix/lFjNLJteSo0WVvz3A/4tY/nE5lCUy/GLLiQFRfnlqyBk0RiKAI0/jS5OhV1ZdwQtP7QFwM9
# DATA aYZ4f3CyUAYwcs7CnwhJWJaxG2cngzScX62iAyr72Ji+wMPARmhaNznK+i2yoOZshYdDZB2BtRbBqfUGObqohCp7pU1zlfd1dEdp
# DATA n+TAK9UDtKaTjGr/RqYiv/tDShJqP2JnNeAUk/y0MxjYt0ytxDPSC3sy1dQbU5PvbEzheXZXmjPgGUEeUuNKqE4juXUqVfCV1uIa
# DATA 6v8T7lu/Qgv5678SO88vnHuVvjPpsfBWRno7aIWqPDe3Ahrn+YaFcfB/Y3xKDJgdUZ8MopGpU60q84lWwaPGFMmtklyIdg9Gs97R
# DATA oENpGtOnXTzX2YI+Mj/n7EWkzMQEOTrr1W/JFvazZO/BbsmiAP9Hk57WRItJZwGrkdHAK0xbGCTmCw0RTDlfTPMOGSZQ0O91BvDl
# DATA m0HgR+xggSrcP8NLN97K/fUr7xE9JddugHPehXcPlZu5nmcWt5fxInH1Cy5wsfXh9f8LUVd/VbW6L0KV9E9f/6W/alLZ09m3TjT+
# DATA rGk6obeWf/gX2wiMHnFBrZs3bwhPezHpnEUHsYkPC5f27zlDbXJjGe3bZrh5e0HmTAN5eoGBOC9dALDZpTPu0wgovBho1c2azsmQ
# DATA dGP+9v1XNiW8/ptk/dFm3dksTDsheSh+mnwGPQeuCybzhLguyAYWx50Ja0/nWGvFWSNmeSVC7MgzEWMZ9soWQ+rJamXVfKVoKZ+h
# DATA +u2VuG21NhK4oSa0sMDGbAQys4Am+YaxfDIaIDBq2mLlGKXM6plpSb4qY5pawOqtPQijoFzyfOWN6cwCgN3p4wklCt9PYe37qwcX
# DATA m0swmg1l3Kv7vMywL9lJttvh8ZCWmes1CcB0mXEFTKoWaBE33iAXLPvhFwcOMKonpXnK/DP4n0y+l7hSttJy20he/QNR1b8iH5Of
# DATA onnwF9Scg+XYLK6sipgv8Cv6lJ8LV/qpPPyVTqDDIPHkKXhI+kp8yduUKigYIayloeEKJJrzOjw5FmgXguj/pdi6P7dBwx5YlC3H
# DATA uCSyFdQiRYed7rPZ2PJf4AfsQiEnbtlJkzinoi9/L4WjVW1o9Miyi0gbFSjdmkhCZz9HStOqtAJExZq2+JIC6OAJ/BedHBn9m0au
# DATA Limzfk5FvlBU0j/5MtSE6yv8GB9jgtUm/MGSO+XE44XItPhHdm5lcK2Qfl32FRWx7FIInJS8bfi1z9WrubXnSOEIPVnAN1mxbeyF
# DATA cJ93RraEC+V1O6eL/lFsDVdaXt9e8BddzfDlhwLD1DMLhH1aF2S3a96W/OgI2BFqGlvieuJQ0CtxKijFJkL+Sqt8qSftsDCFmWm0
# DATA 1J3t9KESK1jaFlfFAijotbCyo3naFmgr5mZSq1fdhe9hM9b+e7aZfclyITqLqKZLgzKTnNHSuQopCMdUZVdeYBvCwWW271anvOXV
# DATA zBMAuV+Rxks19gbBdFaJetK2DtPRJC+OayroVM++7ssz9QqrgL9XOqSbXaraTJNa7sVagTveJa0OkV9PO/LayipESYUXn6H5Eq2q
# DATA nN65P2wU+VTqAdRSqSTB2jw38QXZ9DH7BH3cjFd/p5d8gvhZmnlmH2rhmH34G10UEP1c2DEm1cM5LDQov004svK8M1kZ9A9NBtgV
# DATA YKrp4q7K/7e+XGmGyalbf8KeqD/j8BAdp659Tn2NBVzSQdL4L/btjQWLX1Bsuy2zfKGckOC//8FOGEUwVvq5lykqY5DIHPapfEMq
# DATA pfmYI5kzCae9m0+wQCC0Efg3S0FDrLDTa2PlcyWEW4nVUJk86P8g77U1uuwLElRvaLUd1lsMsxZCAKvM34qiuoKQzpoDfFk9sJcb
# DATA Qafz6ilF0LtqjZiJxcLNA6sKI/oPW4ByOg4BqpfunpcSbAba5WYExzuvDGmST8gDnbmBgG08tTUGCVx1EIT/nSr+SJdL83KfO6R8
# DATA H7KB6kJF7MBuKV3APcAJMFvQF/y/+D4WFAvxl6QK/ApdNtUV4FeVTuNypG+zh8VvJfflT1iiZ7/AElg7xbVenJlTMI9+72sqehDt
# DATA Yv86JxZxLAEabpmHTm3l0xGBrJNWPb5Hss+ek1GJuYTMVlZqU8NpqKiURuz9dFdm4KK4Yyl5SIs1ifUtVL+fo7qUy8tX4rsoffSH
# DATA MmwW+EFx3jyaJZ+FC8XeaFdgUib/xMEVvP0hCxAf0jh6+fmPnJ2TedneWzBj67hILTktnAFIw7fl9ggRoKnxOsUZkADtxrTYffmS
# DATA SK+X9x4hgtJ3yAe8Fmy9AsRyhVBsvT/HIlhPLKmlf3RhAa5k13ZstypJDeM5YKlky/8rq5K9+zslraTYyVAr8NUirPtLyabrprVh
# DATA Xd/PKc4Pc6D/1uiXIyuPLdh/o4QA+twx5WNLsdSaHfRwg3tTBkJLwvReUD/B/cQLsgsdbS9id6WhvTzupdN7cyMsSfGC0vSXuZeo
# DATA g2kLTjV2Qm2ghXXOTcW6UFkmfvRJ0vGvgULX3GBq8W1z7SmWeiBzk0w7wwSWy0VQQt+m5ZpfrVO4hErBcfmzR3Q9E/VOOJVxAjcj
# DATA 9a2SYNQVjrZLJXwiLZCzsGyeO2CSLNhTPdE2n/a0O5ZowAvEQP7nWCZRoExbOK7vEfpT71JwG8mMRL0JKXr99zquAY0LTnOtvfyC
# DATA WJmtsFRaTN9NVaoDkeL0SxKu/twNkDKaH237IkyuNrfgF6rF7saDD3f3NtYftD/e23u02360vbO3iBR4pK0uycuqvs6N4veXkuHc
# DATA Uvtqi+mviXf/VJFmIunUSbKrVgbMwA+TchOtCeDRBqS5f8OClwptiOGWMfovqlozBMClvTKKFZYw92DVWVVq5pAurpWRKfj+Z3og
# DATA 21ee/dF6oYRLvi5x/Q6bMyweyH3sO1YQJOSOQcHxTX2ZfrizvbXX3ti6376//XB9cwuvmLb1yFr5o/WtjQemmXpjhF60b3ChdCs+
# DATA Cx56QGRXVQyywrq61RYiryQ9juCxarXo0JgiFhefNtIsr7QWNd24MAMZ/vEH7UePP3iweU+BQg1E4QFh8JGbKrHKCXd/yN5aGi77
# DATA rqqTFDxDUsSSwH/aeZ4vR1K/aT/eJZ0cK4KrEcSxbGJRvJGGqtSczdZanE/B5oUt23Ls2a5b2pK8ENGs5OLBEjRdYqKaVJPUJTeD
# DATA Z4SqRIcCAj6uRYarW+THmVl4C3CuCaV3gQsLr2rA0ekw7zkDxpwZ7ZuI+0U9joRZ3dFPH2QWms2Jcb40gYgd74OlS9CAb/IQvozQ
# DATA imYFpTh3t1rQLCBQD1WWpdKNj7dGl/iSs017xwY+ky3Xir9uLr35GPM36uvgG64AoMcvm6Q4PIqp82CfLKr0KyNU4u9jfpnSaim4
# DATA /itiyc7lagYUIyDBCFZg+n3toWGRYi+/JzMoKzZB+jzX1TkB/3pti+Jrz4eyE8pii/6C+2G7eiuxzaesANcXSG6DEySfvmqhqDOb
# DATA jlI/MODNLYx2v6U+inYxF1mWaaht0p6fInWs1raIvyJpfUudsGTglprxpV3fAtfGL9ySeb+4XVKHQYfNeZen1LgTKGwlKbVF/7Us
# DATA fS3HcAKMQJxu+R+SbdEC2PLtgWE+63yC1d+BpgqSt2oOvbMPQzYHbTV5qBxm18KropXWJcyxlMoaQpIZfwXnVJW6htndPOLCj2KI
# DATA C2cIWHhPddkKBiHPZlLbtGSinqcYDV29BjtwnahbGVCIGvqAiZHqzOtQzZEdEK5dk089skWQsJ3W7MCEWoqVF7vHaFgd5yd4psaT
# DATA /nMgcPQzK/Wgj1jx4C/HJXth3zbf+Y4dbtplaVNi+Un4kzBlh+5IAj7176q4T92Sbfgdo8krEQekHakUKd3D9EzGLuXXGQdjkU+z
# DATA p6TkcN+2XpJ7MZUckhWfXFJGmNfR5cSFMujF7pllgoC9jQcmdF9mWR3sYL70r6MLrPVKa4H5RyLSeVTjQ8oPXPWyjOrlWYkEqj8j
# DATA 7YTn7WINoX5kS/EaAXGZmzt2pW41p8uJ3XMVmMqgHhPO529Gpej+reQB5Y7gpKmzQgrbc86gtEjGs0NYUfJ450HCmfm4Xo+kgOBM
# DATA SADhSV4UjcV0Phzag4UkJ/mA68AMhQQI8rJHYGl8q3w2JzFVaZWNMlOGdOvl0R72xsBbbPpoY4TqiyypykSx8XBr/dP17260WfsE
# DATA oGP/5ZhWh7ZFDZI5uXeAMiy4ojJUlxVRuiL994Wd2eTLan+2sNGBZwFa6EhFusFLaQykTTenkoKhT1H9esLINxjNLphXLJZUTLM8
# DATA 3WlJfrEogdUfhfQnTsvNBwchv/Z6I0aC7n46wYPEApqJfQurd1AMrInZLSiNyXHen5jIahGKOVXHi6mkxAHOfSZ0wARv637Qssdu
# DATA xmhx04+Xda5dJzyR6kBzdGIWg7Na6ukEaIIJ3fWc9uzibBx368Un28H2dpzy3NBcLvsg8VfOXPQiU7qKSL47/NuJFIw105nBuIiE
# DATA ZOXOC8EPBX4nKeUCuyq8014ruaer3eRoB62U44qscOY2pyTE2t9lfvKEeKSvb8hWNkodps4if9waSpKs0t9YOrrMzbAjlmMSvAkg
# DATA kmc4LMoVn6NegGgkfYs42wsY1HgLl7cHsWpWRYwsC8IFseHodz7WUdvdfBkO6SS3A7x7+bjQPw5n/UFP4uLhekFqFfSAqEh6dK22
# DATA ny73JBWlgIm9frlLcrcjHeg1LrvlZuz1ABRw2zJoRaU3ZuKd3llVQLYq6C3e3Mqhvkaq9WaYA9WkrG/ANGr7mDs+f5F3Z9PO4YDi
# DATA 6jfTaPp4dDHk/AGEWXqkxhgwL6NC0mofSO+/PGZtOBEonAxSCSw3RAEMdUqPP5pNWzdWV0WBzOUwrAnu6j833LoXF3FKst1S2CnJ
# DATA jn5NXv2KjZnLKjLt9Y+jXm8mdvZLlXaIc1OLP90/kZoFPe9+DQeRcuPTZU7oEkh7SLbsZNASvVGe3JFpEsdWHPAtGY/EIGc4Y595
# DATA bxm75fuyhF5k0fy60p+qUm/CBtZR+HA/i2BTJNrA5G1dmEkuaMGwGZ8Vhy4BJeSf/+Zs8HKsbXLCKA5sxiZEqWsTsanCoEdlsWgd
# DATA Pqf4gFfEAXlOCmL5bkWn96DSSkWDQa7K8EZS+dtcVXFD6UI6zRzti5UJx035ElwYtLe6MZpzB5E8WbIMSWRk8vsWkewo3G9jNiQv
# DATA vZN+gdem9uiZ113oRuUKD9xN3cqGJQmwvEmYxFh1Nb8TTtvMNacima2tg2O7C2Ym17WZ6lwJxA3fMue75Z7oiHjEPgMsDgnZByxs
# DATA k5J2ccISjEorRnY0Z0gr5sU5acpDs4S9yXjsVZZpZds8OhAVAhx5iiLJ6RS6Q9gpymUBlspTsj08y8/sxM8XpMUmm7AV76bhuEjK
# DATA BomhVGp5FTrxS3IxQq7z7x3V/Nd/Ws1FPkgnJwfUTlvnZpeTBtWqTDXAlZZPFhb1bA9KkDipzSl09Sfzkps3ErsOu/LuEl8xLD6h
# DATA fVUds8ilD4wje12EtrjJtmkKYm0jfSDbkDxC6hdcEwNDAxW27XGnr1hkYH0hNmce1jlFGjd2Uj7NsyB4+h6W6Exdn5ISZuXbbmqW
# DATA iUzFFZT8MBSJVhwm+75FAuR07/rfYN+YWhapaCr2/qlomF8qkDe9HagnNgwkoIg4vPU4a1jRG/AFwNRuiZmB7RbnwU1i8cOuqrzy
# DATA 3V1ntYtA2UFWaxB9748yRTUrkqnqWsoz9UgchpCVXHtUdsYr6kIdJwCh2BQV/0QsUsIfTS2Sd457CsKpszmgMfIXG/ZsuavuGvgv
# DATA 2tWb9aGlUbefQGvj+oo74uaBpDC1xcHyoX2KFmvJ3XtyZrDiikXwK5SD+f8DX6WUxe1JPsiB8HrMKrY4pXVRRkhHhncTcjVdRh+d
# DATA buYn8TqPJlUU7ac+oiGZaZalQhQdZyybSGkiS/Ygtj500oq4n2nze3luRO7JX6lWeHmA9dtFu+UacKRAt+dZYrEsg43uhTwn5Mcl
# DATA QOV++mbAUn29NXDNP2dV4nZZEsUFtZER+UJHfrSUB3MzeluWBIwYaUY3YHUndtRvVISKjAik/6Xu7D/sQr1Y5ljph1fyaXeFWq2Y
# DATA iBFq0+l1xlNJeenFksTvhwtqG0rLsznKUF2jTaps0I+axZ7sYH4tO4l0lb0tOLJ6wVU2YLNp6qTyjtxAg/0ONUFpNi/FhNIVBQFv
# DATA i7ONRXVLAUMzUpGW9nySG5WLYiKP5VW/oOYq6Kk96JyNZhSz5XDykNcseCADflPK2qMXEtyWpcW2QsTyD+D7DfoTSLF1ZXVUle5N
# DATA VldV0rR8obJKb5hlT5fzK8tpY45eM5qn1tuQWIpOL/ONzowTJM/KFnIpejt5qUgv6M0M7iYP1aVkEcdM9jWsSzKfh52xfQeZlwY0
# DATA 08UNudY1KfaZnDQX0QfJdVFv24HnExnTFzl61GaI0h0QNIkam8nYF76sQvltWNwVzeJUJH90Kk5pEq9PVbcqvkbeUquakBNU43IH
# DATA eFBLVzrj/grm+17hbLQp28JxDMaLFZU3a4xZTtiv3aof3CBjV5vf1rx3xPc+BogP4N1Lldu6l3d6kpSdQHsyAkCMhv1uDRXma9c5
# DATA Q9HpMSYjDxrc0Z83yyu+c71LmhIX9CMvLWX5eZdKXwK7AsjFCqxb0Zn+zrjCm/ZvKBG2rV0LnA0AwPGPDke9MzcBtZopacJqWI9W
# DATA ytIitMpTnnvlArBfKydG5C3jnhoND29V633TUrC2XzwYwfFZRwcjNOzUKS64IkU6616Mmoa0bagkI8vWT3UhKXYeVuVwf4wldn/L
# DATA yV0whPt3FDP5C9TERQR7bw+EB9l1sRtoh6tSE3GSfE4IAqLvJA8Lr5FrFTBGaJVgGa20SB4/3rzf8OVCqT5M/lZAh3j8roT+3Fy9
# DATA mVWRhcWRL77o2vYuLbNugbzuggKWYRfCNjbhwoSy0JEsBnk+rl0XRhlXnXKwpsSz/tYLyefIfaUsld380at/gr///tVXYgrFVKuc
# DATA pSdWCToMmv21Lsai6k+w2fINzJ9XLDlnvn79fzcZB37x+q8x9NcvF4OrSyM62pDTlctd2hr7jQle/WKMaTFqncnTwhS5w19IX6Xk
# DATA eUvpqFNP9UyfNdgeRX86Ol96glpJExIU6VjNMo1MXHdf3YUGm2PtYQRZsAs0/CwzM7fM1sYaZnXDkKPskrrcz6QgDgqt6O/G+uTp
# DATA DNHnEb2pWfJtq93ujbrtdmZ92UDPwI58Ukv1zFJ0cBih30drX1mGtGFIVWqwrffKdG+thmpMH410QrjYgHBTxHyPdUo23nrEZTaB
# DATA 04MY17PNi/FvjaTiTNcpi1mPCbXVUwIJbFlLnabfRWNnqjvHy+HyCc/M9F2WVHqBvsg3Jbtd1kYyMkuzqt7grq4usikWtCWcSfkC
# DATA PoWt8Ox3KtTrab7cJ/HcpORFbE09w4JYDZzag9FpoFBpgh4Q+8kjl9rSP9i6qGUOxRiO3PybNe+gIclVaIz8kElGZYp6GTJnMuyA
# DATA x006T6mpIknnZbzEwtOEB6kgdmqSdk7QPvrDSh0B+oTvmO4a5DdvgvyQq6f8MlFi8kBnG7F/c4gz/baTeYdFBagItgf7rJzUcRia
# DATA Ih82ybBJiUU+7KoMrNI66g6nA4eFOTZhj96WVuImjRG5gHFRuloKHBumkklR7ns7G+t7qgT3zv1Pd/xy3HUuBmaG4btB0Tjq0QB2
# DATA Xej0NKWrAY7gCkC0msYRvqjhf+ry5MH2vU/aG5+5YqfLLSPhoIwlJOH3Zifjwib8c5FGqSjqST4s0BO7U3T7/Zb4U6I5ajhtXc+Q
# DATA AcHGtsl1rt0mfG23Ed/a7dT4oRb9p8PZCW04/tkZNHY3P9rb2HlYT8zvjx8/sr20+Dn/U+MOdBXKa2245pNrX39aU5cTR9BhjmjL
# DATA JTVbHNUy6if5GYuiEamcxa/dM6DCJxsv+lPLXuulAsy5M52H5p44sBOey0ieGJepsLlX/2BEVX0Z0XJr4DIRdd+b47JHiansRCiS
# DATA FgbDKH/36kvKMvlHf/jfBf930pn84BDoxvjs6xtjFf536+ZN+hf+5/1748bN926pZ/L8vfdu3fqjZPWbAMAM3YVhyP9J9/9bV1Zm
# DATA xWTlsD9cyYfPk/EZ8NHhjaWrV6/u5J0enHdCD7ijY1ogSvNBztx0cy+S6fFkNHt6HAuggvYN6GVJeJyS49VvtCshlUGK1Zuqp3B1
# DATA p/uz/IRr3DFcuNVP5ALq71GxRM4meBGDJoqVoqStmkz0YEBl1Z84pvrbvs57z5y5upo6/XTW7/EchGCqOdDFEqg83JaBsXQHsKBE
# DATA 21P59quvlvq6A4uWe7guAy6GEJAaTsZYWKnfgxd2zSN2PSEBQEKMjLP6ku3eWV3PnOJqgQ8V015/2OgXnen0rBY6yLkrSB+yE2hi
# DATA BTdBt5M+uqizLD0aUnm3DucrP1HfNxNXEpYpydY35N8aL5t4FK+cOU1/OJ5N1UsN3q3RTs4qcl+tiooV9U60q7I0jkXhN21pXsP7
# DATA Ct3UQGoZo7kDhciT4imAH44DoHwdizvCGHPhgwPr/uEPNF3nvdt4cOi4HHGoEem3MLzLLGZ93DczbLf7w/603ZaZsXJ29AwQIXWy
# DATA thhlM1+XdawdztVx7pb67spB8iVrvXUShXOtVjPBeWh7c0veuwXvuSo8/6mqwkc9Bj0YPYZnHQMDkjdHs6l1BgDeum/VcxpfT6ul
# DATA UlyQ2cLMXi907fp7jVX4f2u4WKogjm3wR7O5lp4vMuOd/GQ0FVpXqBs9Ryfw1nYSLk2+u/txMp0NcWV4GLBFaocXDY4atJf0F20o
# DATA 76Cu6r6Ccju9cL8SPCTXt8+WPxxNTjuTXt5bfjQZobdhYrbTfgt/4TsDgXOGnSnqsgCApFzAuTuhhYwd1gFFcducP/vY6RQVpC5B
# DATA xbl4AmP5RyW1i/O5EyVGBaMsuKCD5pjCPa2wzRXxY7p2zYbjuZNpWG+GiwvSdj9d52KvP5AoeVQwfpDD9XVCNM187teU9h1tyXBR
# DATA WotUPqr5B1p8ffFjoosIFt4T635Eb7OGtM3i67jHRciX9ySdsguoF8unp6dUc3NZj8r5zM2IIWQdUz3wkBwoNKLVBCMmazes7C14
# DATA Uj/a2BNr6lq2gIssIEqIYTsW9iB80GpHqIMAbOF/NNluafLtpEMJbSB05bXwmq/WxBCUTezmPKOYW+3eNUnduK4MUpZdqswshbmf
# DATA paMsuZv4386zFvnEC0U4NRusQQwX0cnTvMTDS9iyU9yVZxLzH76QkUg7kLEEEbXuVFkJwzysbnYgjV9ez0jjbl5/v568u3od/3MD
# DATA /3PznJophL2TXI8PbZtygIaoD7LS3Q+i1udtDCFzctTpD/JekzhGojxnzSIyO3AtshG1qI2qnuwx8sYsVhXA+71DBT4Z5qSxFcDc
# DATA RrMhOkycQNNu8mh7dw+xglwN/Yg+nBzc7k7GHF9kjDFhrfYaRdIfAaJPnYKOeTEb4CHuTRvqxkJ5+byu69gAn/0ARm/Mpt2YKqu0
# DATA s34x4gLH3FlD4vxr6feQ9b6zutpcXfWiDbivxvQHaImIx2zp4aSt6pW/aUUnLOdLvugUqkXNb90wc87MfGWqMOnvWXbF4fN8AnJo
# DATA gc7DxZ/OOj2U6UbTDhd/xVQhnf6Q7Q7apxhvfg6Ll9qu2Atb0JU4aqWakLvMBKA6GwwoOX1tku6vL3+vs/yD1eX328sHL2/Ub9w6
# DATA h2+8iN5S+ZRF3t4oZ2Z91J+S9N4zef4ThoOHmJMcPqRII6vmc/ukMyYBhe9EKKCs39vb/O4GmRng5gV3J3QaSu9v7q5/8GDjPslh
# DATA /RO4T9LjB5sPN/f4af5ijLYkfLrx2aPNHX46GraPuXqY6ULX8zKwE/cVXTzDzG4uRIbPhqPTodILJKqnJU7LcYLZGWGcHhVO500X
# DATA 1yzgxm1qwDnYVrO61wI/a08nnaOjfle1sbd1NbnT4iHwj/dXV99be//96+/efO/m6vvvr6lbC7WiGUQazVvd5pBcXhOZBeDuDG+w
# DATA hd5EdC5+ekayWWRlbcTeaVs140WkwxE/T7PGbDwGWdjkB1P96RvK1nZ7Z2MXqC/s5f31z/GfTzc2PsF/H25v7X2Mf3y+sb5jX1bK
# DATA NqqA0UYTdNCm4RMzLfYZ6kzw0FH2gINgRsgFaCDbdKtXb+Z5W/ejsvnTZ8lh3h1hagLd0D4GkpqdMW4fIbmvUPLgwMZW85gmpLHb
# DATA GCj8wbe32h9vP7iP/Z8ViToDt8nq95yPK/K1nmi19Q0O06Lnp4aOGALFFnVNo7gmK+62nVfke/lkBAy0MywSjJGlAyuJRWxS0Ug2
# DATA Xhx3ZgV5zXe7XHblBH4nPEAiB7zhXHARme+2/EH1gQNorvm+MwJnwilDYRT5OI9HVdHG6EYVTts87DKfM+f+pFDkio0jnr+Zv2U7
# DATA CrYMdOzU4M1tk0YnOZpNZ7RVQ7TJFQk53Rq9kn29jqGqseDhtCtw6HGBXkpctAkEmuQHsLm3QV6ewrWep3jSOUtg1CHzgs6AMkAk
# DATA xRgFfkU7Ok/JFXXJYcUvDdtqiqe0QnFV4l7T9nW8wBo5g88Dv0q57oyhQfJYWWOuA7FbXru+fGNt7/qN5rvvw/99L0iokcpMH+Bu
# DATA foAxozCekHDn3a4iHE0NWPSYIBa2ifRx2BnsIl+nxEgorlLVTHTqqhG/z7Ig5VdqmfHQ/1qvBEihZOlMY5yLtc+9dmeaBmLavnq7
# DATA zgmlfdhZ31q1/PqUQMWMIM9Su1rQzCKmLXSPr0mrLFmGPX0+wHBQgtro++whUBx3eqNTDBctrGWYbi5Cvseo2emOBk3rLIjIRVpX
# DATA SU/E2mfLmUF9B1IXFReqq4BjDMKsmVmzlwP9fAwbh3qnmrUUpekzC3yknlBLe6le86IwTd0UE2puivUJPP1gFu++oBTe0npf9cI+
# DATA f7zKzK8cEgmzrNZo67kZNaSrcrRq8xmouSOombqnga8hmZvNHOf4bZJt4LbPLfDXjeuLzPmRmqvWxzqiqi2mSjQP/Emi6iSXUowu
# DATA 6ZSjxEvEUxSYCoKtis9sa5SEKGxrdu36QZbU76TBKddqG1nWcoJqw3tFPLIG5e601KkqJyD8ub+8duDjSeW1Ye1W/dZNvDfAcNki
# DATA G2MHXbMaV+n7OklxjGYixAjWGQ/yp53uWcRTVgAYbk9KXRDeUaTo7DC8vtU1Z9P+dVStS25iaJsZ9vKerOZbyT29NQkIRYAsU1JR
# DATA Kq+1JH8Oazg9zrn/E9LcEAfuYEYsdIlCCUYu5HR/ZErUzwc9kjKdK5s5OCFZcSkHUVO1WsMv6zEGVsa5DjRRlHzcPCuHJMkbBRe2
# DATA Iig0Q59LlGrUW0oO7t+3Cfh0adWZrqPse52qyFyxOZTu124SmO1M3wCc/tMhsaOXBUCWMcFVbRROLdKCfVgof5k+PFEmTqlKz22E
# DATA Qo5nZhj96ICIlpqWCUJS5KeNg9Y6475z9VZkEp4rrW6NtE8YZYjRFmRmXjk8W1a4Q7EZDk1AkUwHjXWOcjSMGTOBnfXFmD5th3xt
# DATA JbUV8lZ+DF4KbAvgYJt5DK/DKq57iEdLxdsUpGcmeRHtO2TZwRLcbMtAWBoePTo6KnJLTb5aT9bYC8LtVGUbmwur73CPLaU55J+U
# DATA XemPSbjTb7h7l7GRjBvPAESvOIXofkq/3CqNzgtCbvoiDIjAhkaFQyl6sObFYlSVwC/OByonK1zmyBBNO3SbtYHqYSehVIYJ3Lv7
# DATA o17qxROii7HkYt2X2RyE8amhyinjBHK+mah83vdnbCzJRRTjoSmksaCkbjgHXTfSC8bMh+hLWovNI7vNsFB3F/yR+ZVUqQXFU9OW
# DATA uHM+BKH4mc8KHYDgNK1u7sZ6KVOnKBdItWzeI8P5rX6vBNOLd7pBXcgdFJXeORqnRKdBLv1OvnHxb1rmkVUug5eyuKY6rYK4TZ7D
# DATA uUMxqIlKEjcbeo79FKTHPqGz6Xg2LatnWWZPZm8YPWXSBuAeHKItGfo5HKE3DfaWlhQqdwYHujYaPFeGP91WkmtwzuRC0vuRw7fK
# DATA 4lVP/Mwb/SPre3tR5Gg8PKtZb4EXYP/ZIipVWBfc4BO0E5zhRcYBgIqgKxrdY5hQzSKy1tQEnVroK8Hr5ydt7e1gS75WM4cjof3d
# DATA crfhrLv3Hu/utdcfbbb3tj/Z2ELiuqMKt5IPFJuHE12QUamIW05XD9d3vvfB+lb78e7Gztb6Q1K/KJ1ppwfCE/SgXXqsYpRajI93
# DATA 92h9d/fT7Z37dnfqE5yTBRztVCA/NctACU3zDJrLCjXVx0LUE+pP+07X1KOdi1We+CvKBBjH3uaOmC/Q1b+gIGKjAIsyrr6IEsv8
# DATA Ceb1MOx5P+17koZ9GUE0NPJPq6UcvPmLNnVoBB/uP5uvBubPub25UdF5wX56dpVfw/Rhra6YoO7dFhLT/Ij1tov+D6wsc3W2VBYi
# DATA LOwbkVWxKRqjIpJz3DlDQ23dVu261pcIcOSh0Xcq12l1J4O7BV7LfKsvh4q4u8synvWgruZkyf4HQTZp3Zktf6kcdOrSohrpLrOF
# DATA ea9FCQiUnAONLf29/tFRTjnP+EZwmwYdAcyQl4DE63Fj8rHXxetlKnQsBPapAj48VH/asTXN6HKtpN3Kjusuw41DVP7e9QQdOEpd
# DATA v6k7QiozZe+A+wIFhjDkHaonlcxzFHdnqHSPyoYiJJrBmp6XMmg7jbRhy3wiUp49Ao3+gCeEqFSjtelj7rlS6qFd6UgEhWby0ggZ
# DATA 5ygddnpn8BBusBRgOtu/qjbkKld7mqkUE9hc6Xa5VkcXxBP+dM5nqKgDtj0tZHiefnae2lMk5Q15BQrZ4Nog0EVTG/5NIR/Nk7mv
# DATA eTTs0SSHGTw9nmq7uc0R4b7OwnMj2SHLR2K2wY3i6U3O2iD0+AEZ6X3YPXiuowLZMM9kMDw6bpy/jrA5A8KKa2anzvSe7VpMxvzp
# DATA MRwSnNp3CNMT+ADZHNkXzlBh7U/rHiLooHy9GFBmTUakD1TMi3YYVdgHpBSVDVcPGIz0y9TGoTQZsu/2RY2IAdpAuciSkImD28qM
# DATA HSGL5XTdpH2sprXGpTaS0jF6qSt1t/IkqBLhgQ+rochBN0LLXNyMj/atZN34JqF9BeTfwQjYreiYEp2YhT3QyZEYk5YMu33MiU1J
# DATA w5NDEFB7gzO+AzaiAznx2W8O4jiY1bVXcS95XcW8yo/yPVkva7Mx9rmP+D3J8fyN9Tmfjgw8osH9iOraCmLKr4dr4iKbi09ddW3O
# DATA TGXnMZe5+axb3faBDQFb0csmsqP4tZNrKoZ7JUxSLUDO+EGUXYosHGGPFveOMDhRhgqL46FKueHux+vX3721+/jhLvm1cJ0vCYNo
# DATA FMcdeFkbe2lej/MXvf5TPJ6k5kmIeYy5SCT8fjJM2RxEEjDp462b29PB6LCWXhPSn2UuD2WK3BMuJmC6Kih09QBZnc0Z7Ub6OTdT
# DATA bm1OG36IDQzX8fdiLqPrTEhnzeav24kFbtIrFTT0DB6j9V1EL+FTIPnxMR316FCl0VD0S0WhhzHNJA+hQ23qh4LfjjS3yE70m5JR
# DATA 3KvUQiOx5mDRAejqsoxXFxXcTp5zALQOgL21Bjf02CAkpYXh4bbvl9Idms6s12XTAfFkmZOzxeK6YzM5IzNBaRR4+IG6CS3LTajq
# DATA axXVHQ3oRkxbIy25ewfER++urlrygwrONsBuJmv/7Uf/27voB8j3TW1TjNzpdN0WiaqdG906L+j0gncRKzKV3If/ze721n3KRV16
# DATA VWGCc7kbh36qiQzVsGCpkuRL1Nuwl17DMnNZBICGB2kY05xCFy0Jh4Jhs/JA2rV/CfGmfp2Qbz7+873Vm+/ddOM/19bWbr77h/jP
# DATA 32/85/bpMBkNQZieUkanXp48nXUmvYTsFbeTZ3k+pignPGDAQyilAvmlnBkfqOdwILF5NBKUbnhSY8sK4ZQnnJZBx2XCURyO1I/+
# DATA WCrwvXlk6PEgf2F+zKb9gf417ehYT1PwRseR5idjJBVLS3voYpiomoeoJ+bcdwStdGlne3tPaeo5c6put0xp9HRukmzp/saH648f
# DATA 7LW3P93a2GnLl+nKaDw1H6VLj7c2vR4LIko9+bdsgIZKg5Ut3dve2tvZftB+tLONmQTd3mZHpyt2ubtGz+8Rt2gywhnvbu5tXLaX
# DATA ggX2ew82N7b2Lj2VQZ9DAh+uf9bGDtoffL63sYtOkSZQRr/E5yBCEwjbexufEXzTdP/xsD89WLpvSXNG6U+oL9os2tOldbyStob5
# DATA 9HQ0eYbyQUM8gnpYHmCi4Lz0ATlmtU5AlumTAVvaLe1LscGDJeSZLbgwYp28pY0XeXcX3Q5b+kzKeUyqEGeFZgW0W6WVXWKXSpom
# DATA cqoWyDxL+5ucFPdg6dMO8roPziITA1ioLd34cPMzhM6+gcQWQoJiHQ+eYOXaAVbqUI+AmR7ijj4Z2kIx54voMRB1CzxBRStVW7/+
# DATA 6BGO5A10j3a2SA2CyJSO0v2X5stzdy6MD8nevUfxiUg8rjRjs4WZkDHyXUPRya2GRVFlTspUdo5wq3XxdyR7SAgaUjPpotsZow9r
# DATA m2VuflhRDJVHp//axbjULUUw0Ilu0a6mmkY2+uO205LqffW7U9vuZEJK8GbdfzHIKW3PakL50+lFv2gTwnQ7xdR9PKOConSD8m9r
# DATA dsLC9USadSXkd/MR9gPwG+ZT29UodcyvKBTyWJmuIAhbi8ZM6EQH0HOmT7VQfsd6us5Jf0CuwP3xLYpiTJspm/1N5s7+OLXHPIKD
# DATA wHb5Ps7tJdH48+Tly6WECmCLbIm/6RKEUiOqqY5HIyV3gkg5mqAP1fLaKtxD0Ip7Rvg2nt6Gr/rdkzF/msN1aFlFf31/Bo/HcOOR
# DATA Js9vVTc6P1czwt88oX7/iO7+VwejqzIiPH3JcDhPCsSL5CWt/ty8701GY7u/I44dLlmjelu9SugN/g+Jito4LmBKoK1NZoNcGeMs
# DATA gxIeonR4NOXYFw4/pg848VqOD2g/1Ol00Vj11OCtpMA/yshf1m2Ruh1ZH/rYvMOJHpRerjNk71Uqp5tA39ydSuTTGRZ8UcR4kaO0
# DATA l5MnRIhWTzjfcGzidASlMD0qdwhk+nanlrPcpf8e0X9TIVTW+Fn4RUVbKc3UhcviaX/YG53WMARW/tbegutEj3p61TBL9kbuDkbo
# DATA wE/egrCqe/kEREMiGChHYjx5IuQy6U7gOp1LGWWGyxtvPzWNbiFXi3wDHLgcHlhUBcC2NUpGp+i3x7J0H83SxJZRowt8gu3OirMX
# DATA QPz6mPkN04s1DKEGCaMzIS/VP3lSXDPnH348eYl6GQICXGCBX6Bep/EQpMrNB5tbG6WFB2OgKQjYHtBTwgzJGTgXZqL2sDAo5jRp
# DATA RdI8HsNlno5swiU/BFBkY0FbusoRwbSE7KjTgg9GosoMNexkn2VIX3OzlmH1gYR98SyKrxcLdJCpIL5ui4R3OzkadJ4WijXfBoL3
# DATA xAqE535hg3O8c8x8bsJ8YtodJz26UvxrMxhTULuvLDzETFAoGJDP3pzNShE10m9TfOZ5Gj8+0Y2yBwUoXW5EgRH+ufbuCc9BERs7
# DATA FauIKOKMhOnotKsVOXRXeVfZ0sZOfsTF3cmLyvKfOurV6fY2mnTIh0rd5Bonz/D2NEbleIuGYm8pikoFkaiVNggXl2Mpab1MeUc9
# DATA kyEP+/Yy5OFovGYW3fRb7fakJ8iQcFroQF7TxqSjpbQygzPnBI4K9oWX4m/6O8+UA82kwKNpoYoYYgZFqYZG+UUkd6LUkG5d4t5n
# DATA thWPldVrphwj+lxnXkd1mib469a77954twoBlCMC304sv0OYIbpF0WW/cXrcB0KawjM3iBgelNZo5UUHLnHqOaNN8FpiJ7wm5DUX
# DATA +RrpWC2Df9ozWMMVSvIEN7Qcfs1pT0GLf5ysjlavX6+Cz+Mheksnjz/8NLH2S/VrR2fwQGGh95N82pFcJaoRT8Mn//i0sdve3N3Z
# DATA +KimvlJzpdXYD0sW7H8XrvEN1slH/Ou+75LDLUdrGZCRMQ/viFyo0Qc3O4U44EUIaMPB2nWvlmNZHzUVJ+aaqN2wF/imgEtqXmOA
# DATA kMyZ7q8uv3/wcq3+7vkKcKsnaG3hvrJKCowQl5lQvvfZ8ESgw7bcIkZIMd2XPude5ChzCe5RUWXxk7HJxztJKvPM/NowNTjWnO05
# DATA pTrlqrpRbM/Lv8ak/Qt8RWZ0A/R4rh/TrVWm2HD2RceSaEbadSHii+QzdyYYTq7y9H8NKyhdRdxxwEMIwcm3tOd2TnfRd+p6oHh1
# DATA rhNLKS7JA7UGFcXzk9Hz3El2cVkOJZllm4YYVOhFaPrkH0wuARTVio+y0GCJNnt+h7+uK/9vYtzjGL+mr8aaTRv/A+5lEbZNFFTA
# DATA xJ+FLOlfDgfWC3W4kuYVej/hTtRWe1pF8f97Y9L+O2Jfd5F7XYB9x4E0j6lahm1gcZQPxwn0fOJz/Hs8zBNPsSxPHXb/iLZCjAM1
# DATA 5JOd5aP15Q8bzZWDdzLF+GuGgda+06ybX9l3Mp+j+rtCs5wLoxA4lRzXxyRFHWiw/bUDL9UQ0icWIcxHV1pCW/DOzRTkpDPmNErc
# DATA zfUDFXBbR8ci+sI7/Yuv5jAfjNCjfTqCiYymx+QRT4oT2wsfaG7MkCC01mQdhKu49s2PkF+HcVyr7UcY24EFGRK/9qnYuWZ2aIFM
# DATA TeB9Oh0RLxyepZoVwX8zKxEiWW7sgzuX+dIyhBfJKtwSrHO4u8dpJWJSxQN9bYxXr9tZh8asuEzI6wukk3nSVdh9CajmSh9ueDVZ
# DATA 2ewbtj4XZA0PTklz6cIz8mCMRi+A3PlFiZLo+fUdBKXjuvgV4oEF4VkkmSwuOS+4kQYZF6qjo9DdE7ciUBYJbJB3hrNxe0zFPDnJ
# DATA o/JhdM4uvtM1qe1SRRzXyAokU9KbcgU0GmIPYp3PtKhg2keKIcmM6Ksmgnl6fG4l39DlkynbxrUJuicXOZdPEomhyFhxc1AR00Pp
# DATA 3Vqmt8bAY94CZyyRuDWafohOGBEv6yCThuQIIn7/YOuTGo6jef0cAh2AQIQsgIKe57mdMYNkLB2zaCBDpwP1ZhOzmfYM9axE2EBr
# DATA ZHBinalrcUOFD9XC0SjgwJ4SRyA4nWjYfHfvsyyLD+t34chQ9zd3XJjGO+HQaK+jWiCNOT0lVOSdHxCVwpWt2U9FuHI9IrLswvtK
# DATA nNfenNgOy3FF0HpnlfKd8lnlyHNvQs6BDQ54hA/Eq57QAFLTZHvrwed+VRPze+sDrEHi0KeKc+PnGq0qhjI5jOl65fDiN3RqibPg
# DATA f4ajWlYtf5fuuHUUkijmL4odkXRii2GER+yshMVa8q5xdLaT2laivbFptvDw92xM1BlrvRnIRtHVokdupnBbnh4tf9vkoBTk6h73
# DATA B72JII3gXyVnMSzZ5iChOCZTkKBNNYxJradwp6DjM+HxyQ0W+LeTTAd5B9WTRr4RvLXzAssgGeaG0/5NZZEVDlT3AJBwMThztrWI
# DATA 7KtejOKoNLOGW/wuACJ9YUORv5Kr9tEIZWR1MS+EeUfGnOQ60pJ+O5utWvjiAQgyfrJX0lJIXqUSywKn/7iIUUFzf2NWcEoruNMi
# DATA o2QthnDo4xdHODlTDjElj8AVToGTq4iStVs3vn3TROzjZ4G479MynNy4058UVF64iGW8tdK8S96cukqTMqS4thAtJYMOd7EAJlpp
# DATA MdjKy1XDKWTU175y3iPMuuPkpAqyHuk0k7lbGJZdsUaHWIahTUtvoyNLi/50jridQYeLYVMWnUWwwlqF78MEjwQpyP7Pon8N/560
# DATA sYKVwVeyl+vnVcOyoD+AZQAmivNUkSwv09dcgFCyKZxyhn7UlDvoR4famkTDSMYBVprUEpkDZA/Jlyzx0jE2WJWwacQdmh8pkfBn
# DATA gKyp45GlVBTUi6qFeJDpREPTTve4LakhrRWRehb3/DLw3eHupPdKCIe4I+OSs10WN7ak+5xg7GDfJBpbrd+6fp76065GO1m2+sbb
# DATA 9Lew4axc6VLoKne7wob+FP6QURknSCTCgClsTMFvMLVGcZyG0pzW2TkkjntwqJqIao+HfR1CEsT9qq2SCaiYnV7T1oFx/vrSsOQy
# DATA XYnVCmtpo86cm7J+i57V0B0eWFVhB0+pSbBOavEJqgnVkM9T93RMblAmHvy537xOKZb2U899/7BTHD8Ziu9OspzPngwpgY9DSxER
# DATA uRtU0VGaU5RPMIto3k1Sjay6Da6LW6BmIIuUcOS1RAGLcbt4q2np/vbfbar0ew5CUPIQskigU74oD+Vz0zW8YlrGjfC/qhEqMor+
# DATA C/G1Hc+G3emMI3m7x51J0Upv//EP79ytZanXG5pYpnkxRtdEGhW6xz68VjhKTvmgyWvcuamiy1SNmkkmI1qK2En8Uy/TOHgnlQov
# DATA 0cthyf/oA2fbviUpD/8VaTE47Qv+/nfO70X7xwmPJihzdbB0Ey7oDlaeIKWGeqY7zui55DeUZ4V/0yxFEw9V5KAbEndBTBNXQ+Zz
# DATA mk7BtWFQrMhLOinytyHdPG06VS04VfK+LuTLiUE1w2mXgf3Ud9cnP7PNlGh/TZHC2dFpW3nqU6INXSNYT5efomuWPwN/pmSRYxM9
# DATA UQL++2LwQvmH6+VQkOMy/pa4ZjVn/HcZr7tIwnl2cMSmpU3J+ZPaqvyBKrdzDKy8qGEvRyhaK+Ir03GfHObw7R16K8jVdDPWETyo
# DATA 2QFiIC+KVTr46Ttoi7Q/p3f2Z9iE9p0+3Xd69LPBcftWcr1COa7XrG4vTo9ZvMM1tcEVzBD3mRlPtV+yx2q8NHkszDgJ09QwcW6i
# DATA OQmzB3S4INJLKmS92ExCzZ00XcKct8njdeJOi+cBzylYS1cgPp0g1Ca0S4ov0sYEl3k6MUpEtyW+zrjPniDNr0/4nQIdfAZivOk8
# DATA JtzqU+u0jlorglahXOwnAoUN+2jGTvhamNCDYwJMYjhW3nPdcRhnFk81ijnjOTft0+hAmMNVBH0tHPvRaiqZjGyKvhHQMfThEr21
# DATA XnoqnSEm1oEbZp9Tt9FlXU0oFdvJI3ItUFUw7MrDyj+CbxxO8yB5sC34s1sI5bRUuRPFeeKu8Z1wNBbjjD39PTcJ9bXlmoG7Zzqc
# DATA Z0m16lkgnBNnDY5qzt4eJwdXjYfiakCqkUrarWdJKutIQ9RUBnrnOSisdsrkXWPDfXQRZWuIlcOhYVk2FJLEqCRbgZm5QLixjxCO
# DATA e9tMaMQJaNKlaJ+1WKdp5fEn7lEimLnorucouRHkLFuHiKbJJ/6CdOf3BrdSFLC3WJcJIz7BF++iCzKJUrQshbOMg86lTBTbfBtt
# DATA tUI20GFiOPLQy1MvsjW2UFzH8jpU0Xcno+eYWUBrfjmdifUAPUL9S68dRVtHpxh18R1zerCWq+C0mA3NAOeKjDfLHMWLm8vYzFVr
# DATA aPrTvBQp9NiIYjznVmKHhkphMmlm244DcYhAoqQhb7G1eQ6CWVYpaxF0dekO8fUWpxELo/RylEyB362oIn29vpVsMA1VWCGEJH7U
# DATA 20c3lNnaSS3c9SVJVNxdwWE5Uo6CqinvdceMkJSbO/DR1IRXTauVuEGzixn9Y5mdvM3zV2i2z0TkZtlCGZ+8reNw39jeKQJH7Sv3
# DATA TJm60XPI3xo34j2yN/LdRTbHoRXh1vjuVb7u0k2VxgjaNvOvpSWeaSU+IOncK/5RegE/kbm9hSgljmCCWeWe2C7OqgW3AiAsgpD+
# DATA vtYCJyzxson5YJW5il0ShT2ntQgOM7RX5qOyNmrwelXisMLnSIPOsJQbKXZVt7jQAqxsScUo+bXBLIV+IKTLQMGQjslL21/xyiFm
# DATA rslo3CetH+ZkaKBGixIV1einymHW6Nl1bdBjAMTPoFfpy3Z+jbt8TvJB52zZ8ddcRn/NBubtTNkrp+GmrrPdMROZhPYenudsg16J
# DATA yrey3NdH4vX92H35s9Yfm0KLqCNKGynxe/hBJrmxFEgfB85BMYVamVeQ6Y2kfzUP9F7CqBkQ6G+SM8EY/yT9D7ewqkA2OMwymwcW
# DATA 2gVYrVg1j2RbXvbH5w2MNlwKa+k6JJ2a15Obq+/fspesZaajVOfZeDLUuTUejQrJr1GgngMGSpaPqvNruPOyCW2YW8AHGFC1W16O
# DATA AeUuhyR+UhEfWvtOk0JEfyjB9lkQw2/CdWDXz5OQAUD3Jr705s0bEliaiCo7uTrpLnc70AUs1+ttGZpfdSg3mkqBNj/vTPod2o3a
# DATA 3OBWQBOZqsDlPHHnU8WzjtLuVKgOVV4RyzvXZKxcCexUOH0qXNk2uISnSN1kBd3VS/8S7JCPFPYllVh8pE3Zy7U6mexUfWR/SAOw
# DATA CHLcZF3lGP+uPk7ODFstbzucSjb2sO4h9IHgmDn6Ud8tOl82d6aJOB2F4a1FA4PZgSnucyd0hELJtWKmEQaL7kgnnQnyUfQRZ/pB
# DATA 3J74gsaxJmKWryAqjgHIXQ7VP8x1HtX0AteLIxAXcEjmjVUmPJ4PoKEKOR32A/KFDM733uB2zAspP5HlGERQlZng+8wqaIifRQVX
# DATA X0TBREeJL5yUmUiP88HYMSE7TijGlqFmL+3LrpQ1fu/arqLpx54Mv4b8Y0gMsHGAZVerM3jBZMiwwIuLdnCBHF9Ob1ns4MhWlYB5
# DATA wXswT3aBPY6OafkXOdJoqZC3tPSvvbRttpA6GHV1sL6kTzvqDqcDNqnDy7Y4garx8VkaOkvpprrER+gOqtuIT+i9nY31PeUCunP/
# DATA 05157qFowLilDBhuGILnzmnG/337crqOtRd16kSQYWJeBTnbA5D2qXFEO2h7vPJzhFd74zPT/Axdt+J5CDC1AVoHHbDF1WttDohQ
# DATA wQ+F67ujnkaNspeInCzP6CLxPergWPHMRZNG6mOIlSYy3hWlrqSi2IwrY2av4Ye23AVXDR2QwiADis/hT7WY5avFpcbMna61ehn/
# DATA J+V9W+X4dGmL2lKF5cHWs1l6T23YWwpe+dfXizinXUAZLgbNrZHt6hcqwEMx47YJlnjWB2Ib+jc6eXDa9erLO976/T3OQqCVnSff
# DATA e+p2Ipqc/WBpo1Dhr5eAmMpzO8iiHgb0cd1UWVjcdOsja893bbDzqPt+INW6EeOQHeNP85CnGoEqcKQKkJW48IZALAdkOTAjsyhj
# DATA /T5WlsDbDWgsTMBMSKkXTrh1OfIsMyH1Ullc5bCWcirV7nRAlLlfqAxkyyDQkXJxfpJVSzizst6l6WUOqq33QnfkBuo2n+VnRc3m
# DATA kDGOURrWGVlmB4YfLsO9CquVuIObECWYQW2erq7uTShaZMQUIZickBptKVI7RDKJlxRusEviNChFsLrR1+hXY2Nre2Nrr57oX3sb
# DATA Dx/tfa4fbHy2ubtXVY2jnFTyAfBsoryBQO45Rlm7tXB+Mp1vXFWjcSmoZN7DZG8qrtdm4XWdh4J19MwAzMm3c5NW5H34PWRcgiFR
# DATA tA8SMtCFw8lSU2l04OZBXgaSn71Xthg9J0sNC8O8fX4ZQuqVSyea6ohe4UTt7Pu8P5oV7UjsQfReZacoID1uvJUGDukQJSjDwQPK
# DATA emAPXmabsqxc8qXyxaG+nVfumpSXU2wc4+6EBUss13PCycU+SpRzEn/jTAuVYoFc6Xlj8elquYlhnSW8YWJJJKhkDQlu5fUkGpSD
# DATA FPEgsFhQN26Ef3lKuwXQ1cqCMaIgrZccjcyVz728UnbkmkkZFc5PeW5ycQtjjgxyy/gx+g4C+foJv7d4Sh2nCz8WPgJ7Qox2G+HQ
# DATA brtHKpDmXorhtakNgsZ5opnYWe3cs9N0ZwWvDfY2LbQ9dwUd9+i0bPzmjF7hqfBs/R4uKOux2+ggOGFhkxI4OghL5Ko3OxmLRTDz
# DATA oc/qSq2YvIwcEbbMh+oAXlac4iTCtvt4JN1AIH54+GiJHoHewr3SawsBpSdtUBxcLCmWHIfKymsLS2rVVmgrWYQ9RV+at4GmEEZS
# DATA xNoIW5p92Ffdw/L3icqVL7BSkJ634REqvCjGlXxqZ/RyCjxRLadLVXmi917FIM6j7JQ5IpGOF014J+sHSZESaihdTiq0pbfMlIp0
# DATA QuglvSy+0/wd8ri0bjnn6x+kYKPon/7UGkRnGzuomPayDFrZhKjk8pj9zcLqT6uVH8O91P8UKzTFG/eHpNAPPqgaIFBOlS3UiZNT
# DATA NZu4baxwE5VYUqm8W3oLQpUESR9cPpdEkLJIMydrFkqwzfIqQ+mOiERedvzIvGzcsatR8lXAjjvlkuFGoHJFkiBhjUSTGLEqXJI/
# DATA Fw9x7SQOTqimNxNdfZijHxcYDO967hGSk+UGioR7SI3YXdmdg+Oizt9VKgXnqYvmq4zeitooorRR6N1wBPISOTwMCsje0P/NhZ2k
# DATA /9pfPfCKezkO8yQb0UjEeFZ1h0bjHUcZNY78jCmgqjHWo5UmhUzlvSyeJNg3cmG+/KP+C4yCgRkv86ZaWV+ej/q9ggwxK2ScnQCv
# DATA LpJOdzIqTIb4SdEovU1/AzdcNeyF79+XnhvCwzLtOdbBRc17jjnPS+GCHZXl6bYNX5KBK27yimASs/u49+g+51BAiVJnU6jFEFgY
# DATA oFLQHKnmxkqCgb3mNqYPHamPDBMKzoNOXFrKBMinYM7xiJPACyk9fAKpy0Jb1Koyb4BWDfgrsfQDFG/j0CFREFaSseYilFW5eV66
# DATA eJbdWbXh0oISNrRTQpcn5vWu2K73cT0e11SRHi/a3niIvtkdM4pyJMV6iGYloi+l88rfZEHC/faQuLKeNh9MfxcqFzE/kV4ZbMpD
# DATA RBZQdZecf766vO2D713nWYb2POUr8ITEv7KbkLfJdk2bgGbrLhaolyolUv8l1H8kRyfEnK+p9ufc+p9rq9dvrb7r1f9cvf7ezT/U
# DATA //wm/ucX5VS/i+nF6nN28YZeRKt1Svly/XN6Mrhg3c568mg2yR9hco+SMp55Fxh0ES3deaYfY9FkONz31vfWH2x/1H60vvexYt5G
# DATA h2ysmqk+G21g5p3B6Cm74aG3lepDFZu8LpUm7YKTD9e3Nj/c2N0zFSnR15NeoRXywTo/vcWPKCxO1ai8dTOsZ4mVHqzeyXK5ufWR
# DATA /gbeuy/Uh7duRianW93feERg+PbS7h7MqL21/pB8IRu6VguT8KV/s/14Z2v9QaTBslU/TBqTmBzpij37djbubWw+2tMNTE+Hne6z
# DATA 2Vg62X5wv7279/gDTLiT3rnSGxGSEQLdvYP/TQad4dPW1Xx49e4dzC5OCUqKfNq6Svn/4CnFSd2VMIA7K/zzzlg9QXHaOIneWRnf
# DATA vbNC3aOT/+b9ja29zQ83N3Y4gqQ7Ohn3kUdR3iaVtIlyNt187/zJ9wA1Pt74LNL2iBJ+37rJbfa2P9nYKm114zq32vhsb2Nrd3N7
# DATA a5dMFw2cFQV9dIuC/v0+/1M8p9rpjemLqTwmUSttvJD2p/khHNX+EbDv9BywvzvowJ1yF4DNVzBzG9Pq0EJFGbXDHHF+fri5ueGq
# DATA 88KJukvPJr3/+NGDzXuIiFg1vP3JxueO6j+eBc7NACdzR0hwuslm1FxlaSA4Odzh2TTwpJAsfNHckl4E1ALJ5tpWtjlVW91OaxWv
# DATA l15PdvLujCIGSuunB3Dc3Pru+oPN+wRFuC0RZaVvFHiIxHmpEr1MBqZaaOYUdsAEBJJQEX6tfZsUAOmTJxQ5RC8qJvZ4a3f9w432
# DATA +u7uxh6R4DRzEjfbhN4uj4UCfTx/M14DOaHmFZXKUaVd0BmdMffCu34WJMzDEMvKtr78PZWYTf/ZbtBBf/9dSs7WmUyjOZvwBQLh
# DATA JUdtNBrpOQeLTaZWFq1GGv3Ym0btO01gtT8cT4Y/7Mxe/HA4G/wQ6MX+Gkzrh4PxlP7IoNGTRuNa9h2ZFVX72wyF/COZhZvnOtOR
# DATA bMXs6Kj/AtD3NMdqGHJHNkQou8SORhJitnsjkp0vjHfOtgru3U2uv3tjgSNwf/vh+uZWrNiQJmbUY2OCdXHHtD+wW3zY+71hB36q
# DATA s98puv0+/BZAleWnu8gJVdOzz6idAE5q3/JyVfqQimSCgBI2a7q1dq7eEJYAq7O1+OXRVwhsbGtIt6rn0EizLLso4KM0GpV/QdJd
# DATA x43pLWRzV0iONzndUwMw7Xg0WQCvOV+BQev/0bO7IziegrA0BbKJL9BcOGXxF5/1DwGUBekKUIH74ubq6hyWTQDa/fzhg82tT1wn
# DATA y3jy9epE6XMGszdlfeseiNfbO+6gtVHBvoh4caeEgKzLLx8y6nhWmVa+Kl38ItD6dGeTXI1KlmDg1rLgZrlgFhS49+bQpMlsbe+1
# DATA 4cONezCPzy88ETKyXz5v/cIzhP4eP1jfoetOaer5NlsymKKQVz6NHasQYdMeo+wMDrc+2hLIeM0+4gdZUOnWnOW4orF90nmWm4T/
# DATA pj4BJU57911n2ubP8mNFFM2MGpA1GpTWag1lFhyDoTtDXjdOohSkZFdpM1BMbnP+7bm7TUpdYgiwliXKXXbo+wLH3Ow2nXipGstT
# DATA hTfto16LRwx0w2YhEb/ksjIDMkik1oA+PqH5qWIelepiNFNxLVg77soFSqXTUmXglcEK+wQIAviFG8oPjuVhw5WQWx50FKMZod+c
# DATA AQuzl+D1B5tb60CC8GXMXte2Cj7QcJlVegFkt7xzEkkvrOP1uMWCBRhUhl+LeJlHbjCeeT6vtIJP10i/82Dz4eZeWExBZltWTqFz
# DATA NM0nc1cXK7pAjtdmzv3hqO4twf59gnEX7SFnIK7RqPor/Ys/0j/1NxXCFa3/3sfrWx9t3A/rOJQElDokpukhsS7X7JislTBwRQsD
# DATA TTda0bWgWma+OEJXH/elavrBxFkhb3gfid3SsLQgibH7a00vHakqzWDGwAsgda7pTixItZIqRKkgjRQTXSuDYZWi5ZKSVFkFgYsI
# DATA U7zFZnIXjk0NaE6kNPlbYX8VxW2scbP5YTUl9Pli9sS56BFaDe0j7MLbehNhp3zOAr4Z5eKyJ6hlUzr5Wky9N+6cYRvkVpz9y1L5
# DATA O0GpgS6/ujrQIvd6pmzS58PN3d3NrY/C270zXcnB1VLz9lWNJhnIkwmnd3cTs+ji1WpY1Prh74DF0UB2BgZV51n0LNLAzfjONR7p
# DATA BWVfkafI/+ZwOaUJcGByH/61U7BD80lnQJVocYx9KxO0ThQvqX0wvQdZbNFAxb6aNflezmWaP+8M0qwiP6vppnE46p3Vqat7I3rN
# DATA GVspPMpr1nAryAC3fQtLR/4ma5FVtHH6/theOc7xpIYfci5Y/uwtzGXSQQcU7FjrvmxFd1xdvXs2nHZeRLXUwIcBjBdXWEfmGNGM
# DATA kWKsc5pJ8gPnCC96Nm3BS4QuNhpgxyWqSdbsU0EYOhX5VISrK2ilKbrH+UlHOWAXrPwlbMJG++r9gR9w5771DtZCkFIi1Oi0EHPF
# DATA vszhoGQl2NTKUuwo9/Ed6fYdW+UlpxQxGEH/dLeGYdwMMeEcPWDDE4F1v0cBXGjQY0d57aNPqf8wKpbgH3CtcIx97OzAVTgb45+t
# DATA ZFVtqZn+ZTSksfGUutYbE41YXnEYedpgNbRO/6yeI7KfdF70T2YnZfUc7OINXt0GAbj0pM12qkPUY9Y0ONdAtsFUii5Ub9xazQ6y
# DATA 7BLExg4mlsSCBD3epqps2hJtrpEAX99QeMqxzwpRjQX9IjOkD5xg50GP0schurkx0CyvWCFAnDwnGgTE9jU3h6BaITxsdEH+wqEw
# DATA OG+oBpX1WcuXwQyipE9erK6SglvNQ7BEfvrEO5uTHubiAFKJAl++ZP3++bkzHSXY0yotmxcZsLNFZXruug2E597Gx9sP7m/stDHT
# DATA 58Zne95MGHIY4lHz4OoqhVMqtcCzUOYtRkUE6s3Vm/FXUerxMu0cjmZTbZOnXyvWAOeNPtWJycklQtB0IU3nzsa/fQyXy/sgqX60
# DATA sWvERycZTCHY6eUIQM+4IXoYokqM5GUd06nR132i7iNDz+xKaKuUnGxNMH3iTbqRLrQaFLdh3x482EQjYmjI1xT0gAlCqaHIk/VV
# DATA ucWXQMKamqoposY+gRX8ITu3uZB3m2BBD87zgVGHkU8iMyOyXwa+EAiwpjoCRlq3jkid3FZUgkXupp786Ww0FV/bTJOG4NCY+Ozc
# DATA SvRXQZckD69NYhWVksIsgivamjqfbLgu62IQVLBi/jw7qeqw+vtLyHE7G1tIF2wxLoY7vH3kx6XhDrCALZoq/TU/RvlP7NOyzbZM
# DATA 5aGJTqUgPSnC4co0EfPVJ1vbn24xZVWSlTt5C9+KfdX9gUY9bTo9G3ZtRZil62pFdF2L6Si+MfV3oLkgRRIuKaZwiOq3q5Q2djws
# DATA i+yB0uYC2uxPd+zFOiEnG5/de/C1q7lF9YOhKiXKblH+8rLpQuK/OhrMimM3h1EVurgWCE+37Kui9N4FOmjZDqYFPcftQ7C9ZgUF
# DATA iN9HPiyAG7XJ1aIlNSKQorUx340UdytywKgObHnRqqV1JPDNNFM1iLLgBivzgA9O+l0BrT2ZEizA0zeadKhsOZ0AyznUcn8ksC9j
# DATA Tlj0MG3gf24CIznOpZSVoKPure5DJKIKrtDiLX6U56gcZe8Uu7LmF1b4jceex74WMmFRjGLSbTt0AA5lMW2XkAZD2Rr2q4AGCPHl
# DATA MUuMrRJZr9tpTJAXUUOCA/C3Z9rUGfwqTZrWxAR6cRUonDS8R+rCsRLbyavgsMigeDU+Li9ere0gk7wLd0gr+ft0NCX9HAdjYqZQ
# DATA qegmA8Gt0CrZJu+b7o1qglHiYyK50qAxHo1rmYfwqq0bfuSwJMdeswAZc3aQ+y89MKX8j7/7WjmgFPvmQVWhcGsyWNzZ+uXXd5GV
# DATA hUuPFhFfrNS4V3JcEENXHPdc0FGRRVt8Nwk9zJulHmdx4W5vZyM0jfpnCpO807KTFV4JbVB8CWyv4lZksYoXIo+HR+Ugg/Wf54oN
# DATA qN/t6agmiS4xfAtwr5aVAbDa/Yg28028ssosQPFMImZhtKO6mkZqQnDretVZ+ffqKKvvReIiLEBzdfzL8jwmC9ivSoyLViZcLwBi
# DATA melXs9Ll8ZJIaKjjOy1nKqWte/2neYGUWqJiGsVx5/q7t2rl/X8djhXRHDJv4GwR+98FHDBK9vYtOmVccbeHfCDUg/5wREfQ8Ymw
# DATA v4CfWXOux+wiLg7l59DUSXVnXvkZM1z98fw5HkpIve1ccgL3XUztd6tuesrmOwjL/lCPzYWKC78JgMzRaczG6MNWo4Hnf2Qgu8w6
# DATA 4wW+Y4WXBtDa17z5i7nylEz0G/fkeZurD9gPJbQznCdcjuAAXK34r5pdqSmqJigVmy7g9CASskey9SVOqdtEPMoye35aX0NZYVyF
# DATA jfZit1NgOr7tsQQfnrjumC5t370wBjFzFU2UrRNmJXNjvYFMN/ZOz7t2Savos/6QtbKi1SLFLKm1jM0OX8PdJrTdXc6Oah7T4PTQ
# DATA zz1GeQb84SJL3DcTX8Ra6H8SBP1obSM1FEAcENTcRxHDEDcQ5a6BfbAEbStzPojYzErHoN3w1vvxxmfhQqndQoEhHDGwZ1SfRost
# DATA 8lF/mDgTDo1sMQNbxF5P3VVOnlpcyKhpz3wBp0VkODm68Y4HozPMQRbTQJq3cJfR0bOOBEylbyYUDBtB4OXna6oylatIsnWh3EXg
# DATA 47RB5MeLLAmjVTzX4Bwr/1F/hLL890Wti7jUNAh4eZRPKBui+JKUZH+Os50PHu9+HvqMOLd6W7a1MwdVCdURHV0MQrY2YjiNlNSU
# DATA WPST4nl3Mg3e8mMKkwaZxXX95lcPADM+eIB1StYW0dAFqaicq8Ui1T0ALtbvrQ+CzapO0X2RTbp8CZE2zIVyatcG+RFGQfafHk9d
# DATA RlucFQ2kxEBrTpwaRMBgZy/SLF53nBNR9Q9FC8xpDhr37j94IAUYZkXepnQHVsqco9lQMotolJIuOIEjIEhneh3QikLd1CT1V5WF
# DATA 0J0BGp3JU5oRauNkbt025WTUv9D5oz22Hsx5PYP3B+4omPsFI+9bTiehfhRhT/dD/KOtdL3qLe8Jvqa/2hElqhqx5nRAgrGo9PEF
# DATA l2asO924reiNanadq6uXlrWWlNo9a32wa7ypxtBHDTC0V6eS3/18V+eRJ5qmf20/2tre23386NF5xR7ywZDDU+uSuytq/oCP6ifG
# DATA hEJ1AdhBEhUsxRQOB0LK0V6r9wYTFXPR7T21sPUmphmO+2ZsoHplfW9ze4t1LbtWyeSFD1nkjMw9XKWnZ+4Jiq5mfW/74ea9tjIm
# DATA A79tP95a/+765gN0J7d9gr6R47bokQuOHW87K2boz+Do2QiDzazf7RLDkT6KXpf2MROnYDlnYaduaxvX5JM1P/2pCWmtOo7hrs49
# DATA Rjp5VCmDJlsWCZWxY7YUstjL4RObtwRytlHAO41iT7qi3KIb/j61lbnc+0STDM6lQhnxLPHSNXxqFxYmFFbShWjKQTY1mM7ULFeS
# DATA lEcrUvxbC6V4nXPojRqvZXVCvpT8HMV+v/NCDAuqtfEekfcLhnB/sH7vk8ePKLFpVUg6l9UJhPW4CmCESRbRUgfkDj3PyPnK+jaw
# DATA REdVA5POqbpml9wRnNuBydPjuY1U3fzDEgBWEWNTlEPXBTDOT90cJC0HgTqT7jHaBZpl+gdpAHO1M/1UaCTegk7BTFCrEOqSg+6b
# DATA 1iVIFqNApSCXejNR6iHEuLI8JdUpMtxrrRxix+lq376oh+oIBRAC2UFQBLcW1Q5I6/nqAWmYZYtrCPjEprYkYzDLnALnksxhDD4a
# DATA 2o1LDke0dRapmKER1qMFGDVgn24id53TkHyS2GKUPAKYeVKXkC9XqRoOYfEHT4VnYhtimgsOr5ygW03uHHaLi9ST6ehZDiLkaNCr
# DATA J8P8VJKI1oVF2Zk71D7ESNuSKSFQMnUO7LaGdsQ8i0WYjMO9/DnC1PrGfbnQrZRhTPqwz3f3Nh5aMqBCD2cIQJaalb0MXYAIRJZb
# DATA gxdNL91QtP/qqhvZU7aTlhonjtI6YCXa0qXBWmutiWgzWVN0tFlJz+qB8GUTs2aEkilK3CSUCT9n3G8mb3KUzjPfd0jxJ4Vn7Czj
# DATA 8ND09PSUQ9gQCYFsxTEVG8CLi8UxC0P04Et4AX/LERJ5SarIoNhgYzsWghj0BGwgT+Wn8DceOAeE2Gb3LUDQ61VtipztlA83PqA/
# DATA zu0YLI1NxJuVG6+X+fBacn0eBPUXtrVd+es5O2enIWTnzmhiJ5aJjvrDfnFcRs8cPajcICyP2fwQkd+Xvghz7OJCT4MmjnMgtYhR
# DATA Bqs01SIUJRg6qn10KSrxbcZ+WU3mFDfgV2oipCaBHiIhxVKVkNvVFWh8/eNiE2hhVbpT6w1BqGJwrdqTLuoM9SwS+cw3IpfR2NGL
# DATA ssl1g39B5cSiiBaMmYdK3M334YQMyVeuFGdtlaQ0D81/6sWlLYDSQb3kOL652M3kzKVjQrWEYNUt+qQlcUNO3p5MvoDZjibrCamU
# DATA hzO0YnHTLC67W4s9UBnobSyISe7hJTomTS8o0Mcz+/kSPu7CQT3RP3gTIiJ/FFq4eQsI9NSs9BLBm7zwLUKa61GjcVdewjtDJe3s
# DATA qalat+rzIjeOvZ31rd31e3smWkklOI8ZxM2lhqTS0tuTe3WQjlj1uQjfcBFz6SLCaORTi+0YEdFwlrlcL38xBlGWIiQtPAgKazub
# DATA Lunc+eKJ50Z18ob70l5EPTLvItKdTUiH1XojGUrsRM8Vd8IxHb5Xl99m+zNlmMSqTthe+5NQcYQ4OINrqJq+vk+a825K2AwIWQzc
# DATA 6Q1BpqUmMFftz3B1RV2uOmkRnaUqQaRKl2RjhyMGXEBFIH31NOy1ZKMVrKXEydIDT/pPKRjMPVrup0uuUTxcF/eSVSP9BW/75ow9
# DATA zR05Tm0vQp2LVgkgonYQfSOSldq3ofgcLzFPIza6o9QT/wD4onT8mOB9w1ulfOBhdfnaDVpGrtc0VTNoRMYl+TYijFoz9bPulYqj
# DATA gamex9d9uoh7gUlaFKgenocKWlSPHhlaM8HdRrc5gLe2qELDc5GlRBZgk0Ca4GJcRWwz97a/u7HzOYaUf/hg895emlXRLb3c+ccr
# DATA XFa4k+HmsK2zhGTp067nRBWN5OO51LJywd8kb5QGVzTDcWsHl3OxhbLPRnjT/LJ7KgrMyBKVR1S0Eaa1qD+zUuHHNtYRfP2R1Azk
# DATA umZbCP2tkEvfS7mDiNJIsc8Y7hr9TpI+zYf5hFASPlTnxNP7aE/FphbYtO/iHGHkXN2S4ZI87XcGHG2tTqvjhiMPy+PQtEtGPOrr
# DATA InHOWudwkVBnNcG3FOvlqGlUjMXFw7vY/KEZhKQMQJerWODWUX9CQSZDLLgkLXx/CWXnp6blNXy9TfG/NNkV7QQbeG0Mh672vg4c
# DATA ZLzQLR5u0dCtWPjIG6bBDhMY32WboBNZcoXdbVXtkmzBhQbaPGfDUXqy4BsERol+S5PFiq5iIWGLzcgxNJdNzFk7KfXUr0AZp2db
# DATA DxPtZW+6gli48CJxAFU+hpiULZ88j/nyuun8lM7AZ6qubXGpBBiipMzCDq0QXWEG+GaGNepTPTnUsbGMigYEiZ+3AvuYcUSsIW+P
# DATA HfgMR55pzmWzDKluKvk5rBuUn6ujlU6AaI5OKD6EYs5VcgDromabICuzemD0OCocpStNmw5Ho0HEFV5NwqjF9CP2AuCp6Rt3NCBA
# DATA Zx1ZWB+F6YA2dnWSOrNnjsOOY3AzZ8OociIu5nIZM60XVV2b8O9Aew1QiSmunRB0BreJc5He8LcvGehGVVKFTZii55Na2Vf5Vrln
# DATA VGAb4nyLOGNLlHNuIkuWvdoflWWRMvd/FQD1PBf1zyLGKj0p9Z1/WbGAHKXeC5AMzrARUAx994qGc9nkQs/ODZhxaYLVyHp+YJMJ
# DATA q4k8Ozj3Yz1shLo0Ai2GRBdSO0b4QOyaEVlFXIVaLjYvPnnW1kXwl6UsBhG+ReXwS2eAstC3/QPXpa2+2Fc60q9CeKj7n+s3Tvhf
# DATA 6QQqUSV2z8dnksXJAcZlQF2RNIozd4/6XXYj7vfgw/5RP5+QKcf6Kdmk1PRr85HE5O5EyRSfWN21WiEfz4wis8gHSq9fW5Dfe/SG
# DATA +b+UYmzwEmuyUk5vpllmy2KZ9JV649zc1YyiqbUunF7LTj7p5NhS41g5tkxs/7McJQg/r09g/49w2EovAF+G9d2EREkUlgRxP7to
# DATA VsppZwJ3HgoAx3mvJEG+DGFl3FCn1C+dgJ3eiD7RM/E9X00Krps33QVICg+Tt+6lrP6anQVIEhYC4eXi3U/zxuTpYHRYS6+lWXZe
# DATA x8x/rUHn5LDXoWZNvwJcXdVy4SXEdLV+DpVhLoqx0J2nwl3KiXBtajQ2sa5NJdvGA6Ml5rGp0gp6ZLAs0aejjpuPGOdlo4vDlu2b
# DATA 4ZBSx+1HQ6jE92cR5V3U98cxVGg9zpWIj8iiwee2Nvyijo5tx4JpPQqqQNryldDFXmrJkVHuQyQwlZtQVByLeN6ViWdlyOdIX5E1
# DATA GblLQcoWu1QuRSoCHl7WuGFdqxbbZrTS+1k0NXv4dbkfQqT5wjerjza2NnbWLYPy13q5uuz9w9j5rRlxq8yLrJCmVtyIPahKMb2g
# DATA B4XqjMJ0LhRfkS569UHfo9KbZuZcKqvaxT2kqlL6aE+C9qONrftudl1j7yiRki+i2glNGxGEpfUt6DUhPS20ToPfEVIoBmsWhMpt
# DATA 8jFXRYaL5znirFc3ViZD5NvqGfrT8ohqYW9kDRd61Gt7+xL15ZeLMw8+30/HRCzZQ/ib5L62d0ut2b8+eDN2xpsrb5p4rUVZmCCN
# DATA sUTWvTlo733n0FfzNf7+DdUGrsrAA6Nz9fCAVuK4TH06XM4s2VYqUOrpgLWRhhBE2Odu/VGQFyfkKvWU/m6sT57OENiP6E3NSivd
# DATA SjeZgSeHs2EP2HgC5K8zSJDIKnZREGEczaYJwQ01X1iBAedcNHQhZOwZM5q3OzJYLV1etjOzoeay9UgrEsq+YGmzso2ViQWA0AHI
# DATA aDVr5XcMveUJu30uNh+RgJC9dBlgLExMAXGqR0MYXeIzQZuFJ6jI87KFRIoPUwo2+Y7+wS8LQpgsWl4cXzdw4sH55wMcKgXI2YI+
# DATA k4kHbjv00qm+aRwC4E2MvfhtlBiqfouSvNIyJ8vmeFoDV1jLn85gMkViYScRxSgo6xr3NSrgLDw8DeDkiJwuAOoOtOqlQJA3UWVq
# DATA aOefD2cDs8Xg5QNHvu8YEPaS2RDuZghJRBnselYAVS2BiWMzicJEGU/ohzFe2ChQBZXxpA9HwkrNzEMvkps5C1jH6jxDVyRzSDCB
# DATA lym1EKZCf+OlP5wPyMV4z21hJoJiCtf5STChNSD5+rjq8jaojDMlXawCAfqkHizF7axOF1g2AC+ulJ+o3SZVV7uNu9Fui58CTg3k
# DATA 22mNeA4A7I9+f/9D7kR4pLSUjfHZ2x5jFf536+ZN+hf+5/x7fW3txs0b76ln/Hxt7b333v2jZPWbAMAMs1TA8H/0P+f//IpxL6+y
# DATA mutqc61+lUSWq839l1f7vavNqyQgToHOwJG7Wr9KtTXg8au/e/2j13/56svXf/7qF69+9frPX//49Y9e/TR59WXy6nfw129f/xk8
# DATA gyevvsK/Xn3x6rfwsSU4YRf/F7z+5aufQeMflXxVT+Dfv4QRfvP6b6DJq1/jKxgUmkKXv8LR4P9+BU9//fonMI0fw79/Cx9yj9D8
# DATA t6//Gl7+/NWXDRieVGFXmy+vqsovMIk7V3ojSjhBpTruPnkyvIN/JAOQ1FpPnlzNh/Cfu3eO807v7p2TfNqhukpFPsWXpIWj9/QG
# DATA Dz8+ft7PTzEBE/ypNHH4+LTfmx63eiCddvNl+lFXNoflAoTGvLVm+jqeTsfLyCee46f3uJflXay21p+eLT8aDfrdM28AEeaWi0k3
# DATA eZIW+eDoSXo7YZD7D6dng9x71j956jwhp7zm7WR0+H3Yfnk1BOaHjQ87Rb4Mc7EeYfqXZRbXzNMQOhYSePNfT573ixlJz9P8cDR6
# DATA llCRHZCWnx7j3eYYGNLxaNAriKVOj0HC7gB7TYoTFMD5UoJ1shPUq8NzYG8nSd4p0BAyHSFzbSS701nvjL4dTXr9ISZ4kpy1IBii
# DATA aH6CqSdp1oTqdx+hzhzFpCP0U0l+mPzbWT+fJs9HAxAh76xwozvkGTTJB7iMfpdXBtM9wt8rnQLwpVjB543i+VN8R7Iptj2B7lfg
# DATA 4TsvTgY0qt0T7VJxnOfTWH+4BY1uUVzwM7Ioqs94KzBZf9Dk+9gCLwj55O6dFW4If9BJwGOCRQoJRUiZhJ/bpIJ6h8MygC5pTs/6
# DATA Y3s230I2iI124QXujuDBnZUOnzYc1fr+EC8oznKMERG7cXcF+hh2noOs0+8sDzqHDJaHKH/B4/7TjiAfjlDS3/bzfILnmPqyWhWA
# DATA P/280O12xx08wIk895sjCuq2O4iPp6PJM9obaroC8xGg4oJZxOzhpwo+d6SglAHFGK1K+AVTprW7e8cd2MIxytY6dA5QHP4GmW/Y
# DATA gO7X7t4ZQ7M8wW/heJwlx53n8MfoOWqJsV7hMR0ALEBJr3E3SFxFTB01EvgWrt/keAcSPZy2KR6xs9EMtw4/VgovdXRh1PHdO73+
# DATA czNvJg2FjxmHs+nUOzDuVnwAwqoa5jCH+zNm9hVAe72gIXI07MGpdvpbZNNWYK6I5wztCNjlAQP9+t3tSTLuw8RmYwASkJajGQBl
# DATA NBoguK8juO91Bt0ZGT6PBiO6ReQd9iRPiNonvUnnFCkOehAihGG/NHIkvVHOW9nLp5gXEW4iIAPP8GzBxNHCTClyKGVSdwSifh+V
# DATA 6Qz1i+CfXu8KItzdO0dwJUBMHLsnCrDLBgVqj/m2gf2ailfQHzS8q/bemYopn4bfrBNl/+POyfg2yv3PO90znFDy//0yudD8edfU
# DATA rFeQKOF5El4OTN8M+wdu/wduP4/bM1pegsm/ZR5/ORY/n8P/D8Tg3zJ/X4i9X4y7fyPMnTHSXr5m6P/9nCAi+PN5J1D6UZErDrqu
# DATA 2CarBWFE4u6Kf9pLRrmmY5Y5OpJQS1g7oBWpZ2SLBATd/oSYLykCPUAQeEikUSy4ILXcIO9MqGjACTBtwKxBnRgwLKJ/kveSw1l/
# DATA MMUVIH0seMkw08cFfkLSlpqfWgGOYDh6V8kDhS8QsDgwGg7OGsnmVMlwXaxOjhwfAQdsizTWxjyuRIFODzkMqSlpirgpyyQW4Fkv
# DATA CsqYlOzm+bPkTwFX0C1MGSmO88GYdF44yaRzdIS7hAJJ5yifnukVfj6aTQyPlqWBpFMkk9lQi5qH6FaVTxrJhpQ0QpDiOmZjlFZQ
# DATA zlRYiDhekAwDDbBYwwiFJCAPBbbpDM6m/S5JN7C2fDJFX4GnsIQO+nEoJzrsq3ucd5+R6pRMRKQ+dSbz3370fxSyVtQWk39R0R2N
# DATA oR+SJ609ayT3cP8Tsu9Tbg1Y2BmuXPrCL3Cqz3GI/AR26kh1SppbOOudPtCiQV4nORDrpaCgzLAdmpnDmZjSZsM30EJDJKEQBEGs
# DATA 8d37o9Mhi3kISPZh6wLGoG+cNzXGU25SoBAOU4VTjhSumzOiH48K3lr0XpyQiP8sz8fmUHe6XZT9ByM8DN0uPX+KHfUxFyOmeCJg
# DATA AvfAfopGsjWidjPaNWieT2jLEJb6RGGnY5zwca6IBKDPQ6Q2/SkvAbq2jwtAbAbITWj+/7P3rk2OHOed71cphyyzWwQwqMK9mzPc
# DATA 4U3imqS4HEqMDZEvCkChURrcWAV0DzSeCEqyrd2Q42jDJ+I4whG7jo045z0li/aYEqmI9Rfo/gr+JOf5P09mVlbh0uie7p5bSiQb
# DATA KFRl5T2ffDLz/1OtVbfK6AEZi0jiCQVmsmLAk5dcQb5LMTYboFLIiGDfX186GA8HWaiEklifYO2HiGLFewOdj+xhQJEkGBcj6ltU
# DATA daX34KQY/yZVSln7l57m7DbY7DTD2dFMvjFj/zK2/hWY+nmjiez97z3sTh+Q+fIzgHK6XEvLdOURHnpIFs90NCp3I5oLx9PkIB1T
# DATA 0MNHCPfhOEyoNhxUD7FScpTA9XNwHCZ75fIsnEXJ/mFvOqJH5BLZZfuH6L8O/NbswS2/0mx48gvC2j/Efnbq8k/KJ0k4O+hSDbxf
# DATA prT1H4UPJZh4Qg0knh+CIlBeYJMq2XpReToYUIIOKkEQjR+FB0OE85Dv6YM6wo2kTJW/d39CbfcgmD14JJWkFE9mi3lJ9oGV8ATG
# DATA moccRfUufWdF/j7sxykNw0v6mV89GEUPDmm0OJqUeevgQS8C3Prwp9Q648GyrNqXvkzzUzJaMK4e1OuzB4czMQ4OKCeoz/T8io+/
# DATA h1ICB/7sgZfSlKbvWfm3ktHoPCbzfE5TevVlVZpJ2I8XqfpZvpQoBlIe5ROJU7NRPaSpVErhzKZM6T4sZOMBJjAqTyqmiencya48
# DATA tKJJ3dQklZ1XK9VBBfUTtlCxazyN+rexeP3Zw5WEcvLtAKSKqSAOqGQwqvQfTmdhj2aDB5VGQ6dGzQGpcgzIQEjLZA/GGIHUo/mL
# DATA XCkK16SKFC7qClO8dzGmZrHMX31ITRs15qBWKFS+i+q+/KzrMhXNI4kH9dd7P+EpEg/j1Co/27cuoiinn+2v1GGeSR/41ep3c5Wu
# DATA SZVuQ+3C6/d3b8dZ1UXNrbSsiqsrW00nohD/knVR4q+iG1DTPFRR5c9SicurnQg1u3I6TOjLQfVRLjiy1T97qCNXfWQyxMoFv12l
# DATA sKmyxT+LDthyomHqEc+PTPs+SuL+4RF1Q5UapyzXTKpVubvCSTLPbOoMOJgWQim2fzvUOoU6AN+Byv/h1jLSqfMrQUOHKhlI8YqO
# DATA aBR/aAfcqlbNI1WvUqdHHg390jAoDWulmerCy/PpjB4f+tL7yeswv4KZLAGVwIfGeDee7QWVOl5dalYaxyelRgVf9qlHr9ZVTFWe
# DATA 7B+OyBKiKgG3KyIgv1KXwAyPUrlSrTXo0cNx+EClwW/2hocqUt0ptc8xJbTGkQ52i5wv3WmpRlELOOMRNb99TtQoLkED2Zl/N7+5
# DATA Jm+ml3gq1ynEWjHA/JPcMh4hg3XSmq3e8FE8Piqlx0em1jBz7dBqr6qChIv59JHMiUu8X0FGdNVUAKbzgypV5BImTHt40it7TfTp
# DATA JiIySNkhnVtXiwMXu8tp7J+fRNGEa7JfaRSqsl9tmG7FZNu6mvuowt4LycuW5GVd8jJYzUuda0GVKsTacYjmEvkEcb/A1gP+Iw0v
# DATA UEMr/33E7pBzc6HYTje93Qtl5FJe/dswgT8rmh4HxlI5LDTLRxV4gx5CpoFvHMQPov7hz8rsg6F0H6JRln2U8iHYHpTTyOgNXbTp
# DATA FpBODlmGoIcIBU8+qpBJM9WdY1nohE2UXb7Xo/+YvW/oexfjSXrgDxKP/t3Uv3ED5fC9ClkO9BpOK3ex2qzJirTeoIYgdw/io0US
# DATA GUMyu9oL2RtqhVNpB0nWPpGqSptfq6YS59eFduF5X9poRRn8haxpVLNqzXevr9PqYe6Q8lHYuTHZmUrd90r317BjyS/yqDPM30VZ
# DATA h5J7uENZJtGMZoV7tRLVcyqUvWqJSpa6jSxGjyq9MOk/tEYWa9Rp8lBfrIXpIhngsPg59sV2c1Te680OMPsv94bxqL+aTL6lAvd5
# DATA qTJe0KT0oW0g8BUKCL/blacjeXiC7f22NdBZ26bWm88N6mTr9G+N/m3CtCqUE9fPXAGwzy7fXDYY6maAQSCF3lDSfDCZDyVP9oLJ
# DATA vqfTsqkkglWr7VHF+E2LdZ26AUoWOglzi6esAclAM/BjaMWojw8IEb5Ka5BrtdG2+apnD36tKq5TeuL5LnWUMlP1OLp7ybUSxuc8
# DATA qsC3YKy94DrrJd7EizmrJqIeWypivl2gBQZrWyCHJZsKH+Y6KzH37H7eU3VuSx1QKePxo75uRmm1hZp0RydDPpaJ3uqAJmXci+oY
# DATA HVBS5kuTRh4JK7L9PWdjVxraalbNL5BuRfsi11jadTt11UPcVeYFHPWWzI85ih/uYG4U5ijUc9C8Ke5FD+0sKc7HdHPUzUPG3YoU
# DATA Ck0vjywjykS9usMwIc96IaYbNB/coZLk6oZnvgX4BptutUHYY0q+v/aquxlo+Vh6M2tgVj+lNLhPjh4W/AbUQMKjondETNstddMU
# DATA UCCTyCRfZ9rN1UnlhqbZDQu2rW5JK2NrwS4oduFiEKggPZkU4pED35pn+XXuKaUpZBlddN70w3QY5TP4J8O4348mn+Ua0J8JiDCc
# DATA zB9Rc3to/GAP2HS350aYH2Tvq5/T9O2sbG9q2AW3WzhZnsAN/QhrI1LKg3Acj5YHb5KJNaVxufTpK+/FXb2H/v3pZPrpK6Ux/eFw
# DATA 822e8rJP43A8Sq1sCnavj8qX8rDglSo6rQr2un6nl5vdchNWk6jzmuthfnTkGAdq4pOFWLOH+3VG5w4GYLHKt7NYWq3PqgMNjK/q
# DATA hpxbg2cqu/knqcfOvNWFmeiG6lCZxaNROZmenG9lK5t6Hs1MqetutJ79hE7ctP+66qDncOFxeMVW8Ih/0gVHXeQonKVklagP9gTa
# DATA roE8MM+HpXlfpmWcFweITW4c3akyzrfZWo8qFIPoIffk0oEf+LfKPo+Nlo/IMhrEZpgu5rPFnE82FDNL5lS827+MZZs11iyOuYXz
# DATA afJQD7vrbFmp0bqjMxX60X8aR/043LNMtCZ1a/sPNzodbE9DrYm+V3kV8q1F2SSroxNXFjmNgemuZJNdZ3h+unH+WWiUNcxc7azM
# DATA zyeN06XBfTXPjS5kjGljdXN87Jevn0LWsNiQnyHumC0rBsPmaXkw0D7GhmWl6Afv2HMpu3oGBfNZm7Gr9aJe43rBeVjSVu7G+LBb
# DATA RlwvPKp3ssLJTSgCcdOpqWZ+eNg99TsnlzuRNfMf7sipKpl0z3hJMy0nUX/Ri/rl8ZSLRb5S61i3JsaBf6/0vQPZ9EEfwgHaTTiJ
# DATA x5nLKBvnD3lRJF7zi46GnPLRbVGaYUkvRhUdHmIfc2kq88Ny+cpKndUrsBWg5oZdmp/eN7ON4k2PHuVWDPWuLewQpD/eg/Fowmuf
# DATA 2Jd3cOvWyclJ5aRWmSZHt4JqtXpLbfDCBqI3pg9wY9Wres06/cPLvqjxnmwApO980ZOOLPue8HN+gM8DGoJ4z1StWuvXO9j4eOc1
# DATA lj3h3ULv+03P7wxrwXH7B0H92K8O6b/tH/jNn+UeHgSD2qAmDyOK+VXRlEbI6MkT2aaJPE3mOQXTkdrfxjdmm7Go4naX+IX3zWW7
# DATA 69TmJ3PVXnQ+yHb0mD0AUZ/XwpdmA56VJZ2qV683vFqn7gWN6qhWDTy/XSvXqi3Pr9fyGdNv9rtRdTVXWzWv1q792G81R0HglzsN
# DATA L/Dp8Wr7mP6+h6Ab1SAfVDQY+JzHPF24z+n/Tr3RqDai7GLZFH1t5aUIte0f1wN/XC0Hfh2vLHc6HBkVEc+XWnHJNwRB1Qvq/rEf
# DATA 1Ea+73uN9o+DTvtn79drHa/mU/UJ2iO/2irXWz8Omu188tq9ThSGK0G2GpQrnaEfVMflZpX+OcbHOl2u1dtD36fLjQb9c0wfCzHv
# DATA NrvV+mBdzOsba6ravkgV9QAnFB8qT/CBquGHPL8/UI3lUE9tD77TbDS7NVww3id6hP93aAya1SvBwXciP2pErUPlYzv4TqPTbLUa
# DATA h2JhHHynO+i1e3iC3c70c79ZC/qHsrx/8Okr96KjaeT96F2aLnwcDsn2LN3l7WMpdYXlNEpiPKu7tJ1uR/dUwW5LMpmyLv1ArEkv
# DATA yDud22IImNvNaKTmN9+PqE3HYUmCLizNHRYdYTDOSq1K/fik1BJHGAesdsrtMr3f6t+imWo+xKKj3DbzVMGsPqB96PlxInfXLGdV
# DATA isnJN2D86cXYSfTwAssD2VqAeAALZpE4raoXM248uGiLGzHyXoHqRmM2l9rSStLOM+6UZ2+ljrHZcJ2WyqPVtv5TNPVPX8HuPeok
# DATA 4t6cd5JPeAOk9+cQLvNu3zFbICufL6JkeY/3BUyTvXTfutfcfDdJwmVlkEzHe+ufuzsa0aPWs2ov319GS4g86mfQwivYDkix5bml
# DATA 96r36SsHdgTH0RinvAVw9n442+NADZWchZPvR8uSNwhHI1Tufe8hhAPovxKACPLznrJ7Egmwr9+lrN6zIvUqtM72Dw2/mDku9NLF
# DATA aOS97u1JLCrDMMXL9umSukJByZUDKwIHHo5+iqYBy/ofeo9w5Lk3pFipN1wkRDz+yE41H86XZCso7UP9eCqP6x8OVV7k0p9uSH9J
# DATA 4o1aMjmKB0sNyDLZgi02a9IywCHx1UiGyz1MnvdNUUSQwv3zvU9f+Y54fj99hYKGaFE0Agy2grvV6Qy6Ed8OC0EOpycbwxRj9MJh
# DATA Thbjvbi/n6Xmg8W4GyV7HOankBekXys6N3OP9tUm0j2RhUPgootBb/r0FXy9Rc05nhzqYy5yxuWVLPaLBNH/0UfvVWTH5Q/5eAh9
# DATA hwqc9wa0+H6CcD4reQ8R8CMUhjwa2g1Jnn57FLHuxqevhJwNYQW7/6B9k4zwTccXrYlijEu9Udy7T20KW08/jsfRdDHf29tHG0ek
# DATA kuiYjIosUhQOCPNkv6qskKhgfUOXAmYTeLmdT9MJNjTvDSZIOMoGD7Cg3hiCIW8fU6TfU5otFEa66I5jKsiSFx1zsd2hx/hjBeoz
# DATA 9Pct2Zi1p4qaA6LpOE2FfgxOSDxf7u1T+BPc8EhF9c8RvZ/IgYvwOPqMIlmhB98Oe8M9tfmTXzQiozkNRdSOexeKEL4iPj/5TL3x
# DATA z6QHjFP+u8c30Bv1cz/5TJcS5T92x0MBdF/Cl+tL1szk+ys0qowW/ShV0cg6RPqV3mc2yc3vahF9lLC19Q1Ru8eNdm8JXVDzTL7y
# DATA 452vU8W8J8mhDkY+47zRo0Md1b3s8TVlw/UF79PJuYqs0p93yA5KgNxFRjVNbfeOEQtQim97a28/8H5SqfDnfmndHaagyAJOkUyO
# DATA B3evVmIk0rksQu+WPWOy1exDX8z6ejN5bgO/yvc31Lb39XvcD+UZCYu3tKdqOzvOhJJBcRxVuIU/kn/z1dsseOXr+PRBVsH5llQX
# DATA G/1kMsU8vLkI5WEqQxMKChGBrNgAn76ybiefHS3+XSLGHyUCXAwSfFYf5HfdE8u3dVWUT97YdVSZIJkar2W/bIv2gYrLp5ACHZPt
# DATA IbXNRGFTzdmQnzoCqvbor2TfTY5oMgjTx2Mz3jPvpYuFWqZby4Z6dWgOVKyvWag2Wb1RdUfnD8xVM0LzN9WTyw006tPcio0xvkV/
# DATA L3b30jTfFU1Uk/2cyayEzCG/Lrno/dVfUaxRIaj/Gu/Rn+l705MoeZMyb89kMTWElEXc9CtzT5OVhIRzvcaJCbqveuhZDQKZmq90
# DATA dMGuGizeCBEgum53mvnYZDWR07Lv/cVfeHs6ardv65ggUhyQqQIm327fVklB/cUtsqxHb/4zjoI0N/64L2l59VUpKGXsYOVQZz9/
# DATA ycwdfNuXO7JgJT/QO1azEUkpHkkZ4gYTiPy2r+4pDB8SFtdSjmGU8sBBJa9LdE1j5HaEtmhVCiTHlOPWBpx7iF6EOKpqSpmsA9nP
# DATA 1zjcqCyOvf3bd9hm/PSVd8yhMDSTV/dg9n36ijQ9Sv/35DvPAbm5z6fvYFvdXrD/KhL8f35X+ZT+N3lLz5Kn0zm7Wr1w7vk0Y3lV
# DATA AuDDZhQAPbT+PWQ83crfmr3L53f9+z9YD+oI7fBcbyyNW2aA2YFMdzDbHcw+72C2O5D9Qh/I9nLbjdU56Gf6oLbxnPHPuROAI+v4
# DATA 9r0Zq+5hZIv7wJro09vZ7bytmM/JPVvnuZ+XU43nCbfYjlKOv3ic77xGPW2xGepFMkTDrFS0Zb3LWsGTC+GIv+UPqhcXr6RJ96bI
# DATA XHnTctLT0VB+7Ds/XFn7YjOV7IHCwX/rGf7C6eAMmN3hoj2gcoceDJUX7KFkvsSmYvP8THQD0mHIJ2J1jfLUhguaFvJx5EWXxjUP
# DATA Xl0PcxAK83OOB+9SiqdJxfvhLJrwOd8Bn92nh9Rhfq6sHoU1RK2jOunJNgQGPuFuejNYDRTQROkG7Ki84xV83FpHgM8Tc7TJWiAj
# DATA +wjn0owMz1/imDMqHE53MxnC+3Bh3L3eBJdZ/UjeEdNPixnMhrTiwZbiH1M2qaYDOHmoxfRhqalmQ+bylCUABouErIjFqhrCi3nY
# DATA 1oTgrDdnvZ1nveVrmNPXcfo6FzXbNhqI16W7cw9b2Cw5CLwGvk0I5xkFnqen8bZtuMTuPs+Wq8tZcrz+wfYHFkXUlhx9jQsbnZDY
# DATA sewT0JmsvIB74/3XxCeqG+CE16NQSBKaec50V9kV9orx9o9KgzcRaS1sSj5viMLFccj7jRpqM0k0491HFenZb3EcC1EVL4SpDvi2
# DATA Q0T1Uyae5oKJZq3SvMJoimeEftZeGr7wmjhaVaT0PSZS5qHXptzhZ5EL8OY7/kFQfe3WVFmFxXsa6p7Glnv8qrqJPmR33ZJoZUlR
# DATA trrOTbUKRg9mzWBuSx6R2cBPsCGRjOm9vCdYpVOthmL00lUzuyQ9T3zML5rROD2XHLglQWD+pHJL1mntULJLeoeauXLHMjhDTMis
# DATA DsCWpmKjUZr9glIF4RdjUL5PgyH1z2I0aq+11f4xxkYTbvlsKJqBNk7Ejqx4d/t9j8/EKrMg1cNnZkN672ENRal6YiJgRtoF5NfF
# DATA 0ctGqRji1OPgjdiFQW+bLUYj/nGBZVga1ONEG/8/SiNR3hERG9H9ibsxZbFI1WsRKV3nsWCbchTILIFhwaY0eiLMa+IU00JK0kQ6
# DATA P61yxfb6CAL6Vi+HMbAbsV4mZxp38FIkXBovvtVsD4DOcHaG83mGc8FAcpazs5y3m8PPgGLlx/Q2bhypaOaFfdUaMrO5oNmIwcXo
# DATA vLEi4v1oTgU6ORJpu7z0orDFpgOMW1MlAZkpJYoeYtFILvhnsV1RSkFtWXxtWGP9OS3krBs7xbgmLjMjUgkLBvuUoLcYSnRZDHs6
# DATA GGD7F2T6uC9IveH0hH72qIRkuOS8rnjKuICkJcXuGOMu+pnpgDsGznNLvlJ8Vpyc/KA3D9mbeTfBcDUyI51JkZ2099gpF/bIxoGQ
# DATA 5gn1WFnKMPKWecogG6IZmRqOUt4uBksHSTwiWyzVvVqfCm9IvRmXEidTTvlQCBMWFYcbkUynI5k7iRGj/WXTMVmNc6UuGMIquO9p
# DATA pZAt6XwrXHJPvD2hKENxVaKMdRrvKf/jIIooWf14wNJ+NLuDoQaBQ+xhxD4EqlZz2YLBHGX6BU0Rv7AJ6H3MOB+POYUIkC0rZtPC
# DATA MUhVUSfEWHTdxVIq9XKO+oxNolsS+VGUrkmgmBW5KrwqqGqqOlmp7Lc8gSo8KtkITZBHnSRaZ8SiSEvajgQpLuzHOHsnA53YqUpM
# DATA kmrvR9B/6VMmkl3Ith+SDztvQcYEP3FfPK7apcywM9TusbxT7Ek9ldZSp4M4GfPiyLq5LSfqY8obmY+D9TvDMVIyk4zaOrUgYz1n
# DATA i9+p+K/lfsoPro5kCqjpeZiKLcy9k/e+Fvek3pVhD2xKK+S38SFT47nP5jGmBmT4UkmHi3mMbiNMWKdrrJQnWf1UOhTwpcRtTBYC
# DATA rqspxcbU/uVkeiL1E62Emgj6SAi26gS/NeXw59hXidyWtkgJmsGVwF0jj21il1h+BTR+KmVsaYhHBtKV8HQhoeKm7CMbiTJMUkhF
# DATA jgPS2JERrijI5rphniJMlkU1WTOfsGVlLTtfbOYX0Np/9KhkGDrzI0B+k6VN0Pn/zn55+vvTb0//5fQrxcj56vQb+v+XZ7/xTv8Z
# DATA TBv64Qv69zer6Jz/RT88ppse436G33xz9uvTrzz68lsD0fmaApXL/BWgnV+c/brknf01PUfP4DbQc76lN/2BMT5/Sz8IU+cPp4/P
# DATA fqUj8ye65fcC6gFsx7F0noPZDDplHF+iDqdLf+Y50eyjaErhJHFPm2AV7+0Hs5GMzyPuESPpG9JhPKPeYmR5I3TniFXEWZT5DLK5
# DATA 0HQ0UuMTvVTL/G6F6mA5UYWnWopD6+TnN7oHuWmwzrqSuT68TlZ1zK0w6bLLxQdGojdt7n5PvvOIfsWEHR7X1LA+VZtbMZg6wM6O
# DATA xXb1iB2svUdsfaJwSpmLkY1f5B4cMmkU5QzTIY0nnI8st5/OMVMt7FbWaE4EYQ6lxPMVvs751W+zQ3NNy3pamJ3zk+E4O84SuA5L
# DATA QAN3LmkAvCTOzRsb/K9l7N9p6L/oyH8zA79Uz9V8yBg8z17rug4Yj5UDjOLJv3pNeldBHvS68UytJKrCozxL8FIFvokka1KVNyVP
# DATA SWB7yXA5H445FDlgwhm0K4JHFVm2EEkd8YjxMgus1EIlfY7cniv/rByTG4THU4wKijWjY4wXCNyEh1N6UFsM6lzdYWYvCLEIvh+Y
# DATA ESfhZG67xXrTmWPsOMaOY+xcJ2Nn11Flp2nOrlbyDZv8l7H4r8Lgd7QdR9txtB1H23G0HUfbcbQdR9txtB1H23G0HUfbcbQdR9tx
# DATA tB1H23G0HUfbcbQdR9txtB1H23G0HUfbcbQdR9txtB1H23mWaDtBI7wsbac1aAx6zxFtZ3XteSfmDueuyj3syvT4Xc1mTiGtUS/k
# DATA er3ZznNzoqg9UGAjHG6k6PU40FqTZUB6HGogwbBUhl9v5iE+NcrwNWikVt2rB1UPdBu/0Rn57aoXNAvUnqbfaLS7q6Sces2r+50f
# DATA +536sN4+DoLG2G/5XvXHfrU2rLeOa34+Cr2gX+921ySi0a5mifCDjklELR9A0An6jVViD2WsV28FQ5WLFj3HPLBCz2legp7DNdai
# DATA 51Dlz9FzGvV2eBl6TqMfDfyMntMMmn6rb+g5vXZ30O9k9Jxms+G3r5+eo+p4mauxGRdqQtDRw23upnWOqhqPI6XO8UmpzZZUbo2p
# DATA 0Rse7kzaKb5NObht15aYGOouHC24GtyOHeIqbkdNNNvGWEUZH/JOjmHYn54cVD14N6qeLskcoIfb9eortNvdmOYtWT/J5Xrhptxa
# DATA mQznBRjO4Yb9AKujlaIkrfPUyrrtlpBVV6OGNt1QsppRN/E735Wq+ozNFJ9caZ9jI+Yyzy5MlRg9eYEV4ig7jrLjKDuOsuMoO46y
# DATA 4yg7jrLjKDuOsuMoO46y83JRduKB2G9Y90CNf2h/k7pzW42YauCS30pcF/cPH1mYnoeSb8iM2xwMTh2ZYF6lJ4Df+fSVV1ffoSr1
# DATA oR5Q1EtWb8xuUQc06C62cw8VJOgDHOOSls+m/GjJp3P0W4tRqnj/VZ2Btw6l8cEzlDVVKBOFsr6Bfnh924h/RVlhbGaTVF6cqswf
# DATA zLM0U+/46SvvWSfvTDKou1QpkIlu4ZyPO4LujqDvfAQ9fyDMnUV3Z9FXTw1u1Nt8Fs6oF+p4rrXY4jTs+WMBWlTmNFNLUcK3cT8K
# DATA 0xy6hU9EQ9kS5CIeaVLqzuScsFZS4a10hdOyu55B5ySwPiPGchbnU5Kg9Cq4UGeix9dl2UXEb81hULXLalW/XtmuqIL8SanBK+Fw
# DATA /WOmZ26u8HZbyH9GHI6JXpxaWb1Z5d0YxCyNLp/zGu/WHab7tJ9aUWiHRYnDnejQ5D4Wd90k6K66VA7r++rz5rvleD2r3PGnzXdy
# DATA n6tkZnvR5vuk3+b086ctovJy0FTLuYsdaqu5Y4jZouWeqwnwn9uyrtkv8NZzV6fnAfJJ53kxzwpim+zWN72AWNVc85IF58Z//MP/
# DATA MOkoRtzK/xlLlKLPGYWzTH9VLSXynrRkAYkE2GhTlmKYQAmetaihVhpTLWQoUzibUZ1kfV3qmNH6aBI7mcvxf+ixzqF/pHVoWaua
# DATA Fz+0yOwJVW51WFz5vOyWmZ181k0jO1htHGe4rJJickYfvaQL7AvmmkL3WiCAomrrhYooq6gXLaC/+d+bC0hXeimed1EMVJFTXUAf
# DATA n0ypjSbUsXn6lF+qTBDqkxYTeCJpSJpVvHdplIeRM54eiyAFpYEFByBscBRxt4oCkv3DqpwirW6hSuvJS8Wk4MbKxXQLFy2Wv/tf
# DATA m4tFdTFSKiIH2psmNBkxLWeiJsJymac5XdZ0ZV1l+eTNQjSsvpgOouA7oD58eqKKKG9HsjQ7m8W5cdC6HM9hRD95KdkpurGCyvrl
# DATA C/dwv9lcUrqPl6L6JEzGHu/uyrq4E1wTOE7/GFrYVDJHVDC8foG+LpLhftIXKY2I1WOhMx1NAMGRElCzgW7E5I54Lpoc2B1r/8zU
# DATA iScvnywZN1Y6TzIC/T//vPsI9CYG2SiRIcHSAR+zXU3xSu4rS5ubVDhi9fLQGy9o/BmFCfbJzSCfjIz2fizGoxpgyEQCw0CaDUr8
# DATA yUsiF93noan8/a5N5d50MPe6qPYhSifr1jDGdymLxtCygWZMj0YeTA5YETrs/zTE/hxV41MUVsL2eDyORzhvgJyCSgVZ6p8vYlGr
# DATA gQoiC6tIAWpF6CtoKrlkXKqA8kageDRtI9Bckey+88FU+x61phDPPpRPcJoIlRED9JQ7cV2wSvjnSdhBL4e4i4NzO1faJVxpznP2
# DATA knjOLsrrfibUHXP7L7dju2XOTQPpHFs1yaI8YqfWRnL3M6oC+RyJpp2nDW3ve7wOivdqK7lylvdaGdFNRO/VlKvbjDq2OF8wCap4
# DATA vpHEZmdSSXxHogZ5MjWOi8zJpKh9yiE8BpTbyPxlBV3yFqngSyELSMFgZ4QkIS1qYa+pNUqfm+tkpqd5KS3wD+DpmhwBGiiAcdHt
# DATA MVLglrKgBt8ozawDIycKszoTFbWVRD32mZDFOpfSwrwH1reHjbjQ2zzO1QfZzCaZxdtVoYk6yRq8aBfq3EIOV14m49EOwpmPznzc
# DATA 2Xy065pbh3XrsE9oNW40Uq9nHfZ94X7aStEZ8fDpkCpughLOe39QvfjYYG6ZU/2U4bXVrSvrhdlCUrY8tmlt0V7esFdrNt1fcLQX
# DATA lhI2PZVz/+Z82pueKLopi27WTc8VvWdFr+DGldNcKfAmK8QU1akf97k+yELT669p+UpVLOpe8Mtlz6mwxNU5U006Ly6C45C55u/Z
# DATA FpWnuffUqds2lbjM9Kt3oIjzpoLxMteAnl+EOBaa5kxCnaGnT5WlOh3Zb4lmejyRGSeb4JGeSRmIJLUfs1q1YFOBQqNn8NxbuiNB
# DATA 32IPz54SCOEJgDHZ1VOfwBKXvkfWHfviWuZ95RQTCHdjgUY9cWu6WnDZvHG90zira9neQnA8dR9FJV0o4fMZ4C+OlWzBAVkKaTrO
# DATA sQH/h4L4fXv6Df37x9PHwPA99vCNsXzfgvX3zelXgPKt0gH/9+mfmPj3O3X349OvPQYF/vb0D2f/1+nvT788+wU9+wcV6NcKIfj1
# DATA 2S9xjX779uwLj76ASCggQJAJEQd5DsBC5gb+ycEAnwerP9d3D6ITsh14Ej0LIV2rIADo1ccDyEd0IdmlMSDU8WFV9q7C6k67zDxQ
# DATA 3XNXd1q6z17M+DVoQhweGRk98Z9E88VsKwLwLqQuvP4ixWYXas8OAJiz93UvcdP8v9ViuT76H1tYTFjJbs3VtyLP/Fa0jGZxRNaG
# DATA vv9tdcGDyhAQ2tPkijGArB7GSOjFnMd/dUaLmpgjAe5ahFePAqS+Bovg1OYn8QCdDsPgGeKM7XLJ9AE0dCI+uyymPAxW1ELq3Hpz
# DATA bGFYsPS//JiqzSd674muaOJSJUucGTeYxsVHkxUs4O7VcrOts9LwnhYccPfEOEigsxCuzkLQaMBLGQYvhxPwxoyCa7AJdjIJLmwR
# DATA 3KxBIFW0mB3GDHhmWtV1IAGtVKvlrw1R1HAxdl/cX3pHSdhfhAr6l2arD5AxzK+xMWowvyixlE2fWJo/ZtcT1tpYFjGdRT2M/MYU
# DATA 2wkOaMZ1VuamBKeyj44ycAB8GVfA8nRQRuXkfpbqUMWDii2Oz4ZiOcBHxwQ8FQfFVkPyZwldSnktVZW2Mt9kkZAjyzea7Kt4H0QA
# DATA yMkF2bR3bwEzJJkujobeYkLFNJcz7Pzi1GEEHUbQYQSvESO48zC00yTpogb1jc4RLjNFuMoZgqMKOqqgowo6qqCjCjqqoKMKOqqg
# DATA owo6qqCjCjqqoKMKOqqgowo6qqCjCjqqoKMKOqqgowo6qqCjCjqqoKMKOqqgowo6quAzQxWMWlF/4F+SKui3g6gePkdUweIK9E5M
# DATA wTw8r1O34HmtqoHntfL52u9F9f5gDX2vGdj0vXpG32t2NuZtVjBjv9r2Ar/l+X7da7e8TqPsNwLPr/tUXnQ1aHntdgHL12p22t32
# DATA OixfLsq8D3M1vvRCC3not0x8G3nAZDVq9lprng+CIHu+Vs2Qie3dnq/JK1V+NYIsv3Z7vt6w4l+z8nvH9zfaFvKxXmtd9P1+0y5v
# DATA P4t/bcf42/VFypYfr+/2eLNlJ9+GPe6Y/fKISn6zc9H353OvusPrLwKJlEaiIZHSl1mQyF4r7Lf8PCTSPGIgkUG11m10cpDIoFtv
# DATA NRsZJLJX7Vf7AwOJrPea7XY9g0QO/H6zPbh2SOQE/Xk5vb/M1jnkCOVxdAXrDoHl6tA2F9sP5rXaIsyZPvIyms1gWr9mD4vKcDuY
# DATA CrSL8va9FYp9p7ZydiNW5iKqFz0UF1FKUN+jsuThrrlWaVpUQ8/OFnWbp3e15PNGz1qxTz7naC0AHbfsUFD7ESQd5ZR+GEcHEL3c
# DATA TGk0+VAqJHeL6Vcs5NLW8mJniikysQdXqomYT8EuOcUhOAqko0A6CqSjQDoKpKNAOgqko0A6CqSjQDoKpKNAvmQUyFWI4zg8ug1T
# DATA j3p1nDGjJN+Sr/okCzJBIRfftxUF0KpepaepLryDDZF7/v6rn77y7/9QYeLh3bU6A/zMnoQfzuSwAd5IweybcAKE83++lHDeRIvn
# DATA 40vjcLIYhKzTL6e65DwiNeeZHH3DoapQkAvRA7qRD3+SOZDS0JYjJObO6LjT9+70/Tmn79cc4XJn8d1Z/Cc5i79Rj/Naz+iLIuKU
# DATA DyJnx71lWHnd6HM+ffmYm9DqlNEOMqomCgM+IKuszr3xeF9REnULnbADJBP000GYbs1cMIqWrUZeSXIcT2Tdq6pUJ3kVSOlNYr8N
# DATA /7qZp2gGZbuqXDTeViAm6vY1E/ugsS7ygRX1di7i1Upjc9TNeG9HXV9U9WivHx0lEU3Vz0mBFZZJgX3NpKC5Nvtrdu77wZbM36jQ
# DATA qVsJarR0EM+rOqc14jIPke5MpDXrI+45sw/zpvn6JkOvinFkvbvMGrl9A4vsi3y+FHeUzqUrkScFz2iqRBYG39xdCsox1y9p3QHW
# DATA r9ChUT9CRqAyEDHfm4nZ0I8x9+PHoCHMkhon4VIGHilOHvtTLaxxtAhpxJlHEUuDK2GLz6mDI/MLR+uVKMiaGO0g4PniHVgvjIrO
# DATA snaW9TmWdcFocla1s6pzVvVmttKzpHyVbwWhyS8jfvUj8PeM2hFWsTOtI9aTgUu8ZPSbBF0cjeN0xhI03seGrsLGO+vmRPDMnURM
# DATA Zi15es8GRqVohmX8hB5B/Sla1HmC44rYlbmPhv53YiV9NJwm8c+mRvJGKfiHXhoOwNeJEjKKWILJlEo6m2YK6SxRxKJRahYRhemS
# DATA R97hdBxBlIdnE2T3lYSTIVI8uJdGaxpYY5gQ3FmllFtYRVBq4NiqsGHKkLNt+pGO+3sQ5sl3gNg6oVR7wIPMOkRjEy0mIRs2VK8q
# DATA 3hvxZIo6RM9ozK42BCbRgzkbkrykggxS/eg0hdtK9bDKBJIqMOaXWaDQdcbE2rT9pQ1GGE2PdAo/wolmKTepVrk5W4wFWah/xJlY
# DATA keEuiITXaKnU8rnHT+9LTcvGDb0pUuRfU9Z/HUCqnROhFUkZesq4MI/PggG3jeydp9sS9aHIeUmriJZKMgsj9WzMXZikUVTBRH62
# DATA m5UHOwAz4zScG8GwbDyivKAKS2mUCafSU6Iswy7XEfaXcFXGEZrErtDLFL5xjs0DCmBOxmHcBw224r015SaJ4c8ok0EEThmMA3R+
# DATA iRWbFQISW1bn6r6auHRDVdgLS0HfrKcYJqm5IoPEUi5okX01Ocs/zz/mp156cSo3raryFEj1Z1lfxsQCqbkZ1F7J7D/R+3xDnhiF
# DATA S4UOz5sqKfWEV/vOgIdQxvX047H0P1f7BmxTvPOBHjuQplk06cWjq30L7+F+W7cgvYRm96BX+76GACwGkdkzRA2PbckJtbb8u24t
# DATA RtfGoH3x5leOROumVrtLBruJ1As/kbooevbZkhA2e3qvg2FazOwrJ5iuUTo+n186yhEURAOY3ZB5XeEteN1nS0f5eZQQ3RG34OU2
# DATA lmsjPJNblXwxk43KyuQ4m/aWvCMoNGdzGszCvBATYGy1MvPQHk2Bbf1YUW3FpCmdF2almTeh4EnQ9rcI6OZqLVkvx9H5QtKok+Nw
# DATA pkEOO5XBmhL9MInYo55Tw06jNNWswpfIdMsIV93wfpTk8Fb/dPoVqFNnX5x+oxhUv2fM1Zdn/41xVf/mnf0NMFOnv12FW/0jaFUM
# DATA pALH6ouzv/NOf3f269M/nX519isK9HHJO/1XuuWP9P0X+O6dfmtCAzVrM/DqF+Ba0X8d0+p5INlSHcbzcDZQBWMJ7JBxzzJEkLUV
# DATA 80jQh2sCcuWqc8KcTFwaE3ZacL80UGCevlyaoo+T/bXCyKOeI2VP11aE1RvYQIt2EqGzcAAr2wCVTuCm6VXFErk+dhUkofuF965F
# DATA VnEVMze+xRXuemBVNOrN1KZf1FJsEp72wyXvI6T6cT9ywKrzyu3KOVVvoBlwCcyiBGdFWbEex/EGDNiW05ce2e7QMlGrINYWPL3e
# DATA D7H8oyTqxxG80WAUUJ8aJfB2Zcspql+MJ2QOLSSHvfEilf5MzLClUL178SxaoVjtUlM32zOFpve06FW7JMJxq5wVcGkrQGOqLjH4
# DATA vxSepxsa+K983N9p2N911L+pQV8qYz71ZpB/Wo3lOuhT+SR6w2g0g3VChgcQzCZyWYKT4XI+HGNFVpJ+IEMthN5xwmXOH4CWRrbI
# DATA 6ih1mKAZvUsGfnhM42SqsyMRaTPeeoA12WTBWooU/3FsuEDb2VNqdwQ8TBGWqCM+0yUDMcd+w2AuLg7LIGA8EY8FqZgQZbT/fs68
# DATA 4H2AehOFQgHxS1hAAagp+gd7KmDn6TXyxXwKeagek7ocYMoBphxg6voAU+eNIzvNZXY3dW/Qar+M0X41NrsjSTmSlCNJOZKUI0k5
# DATA kpQjSTmSlCNJOZKUI0k5kpQjSTmSlCNJOZKUI0k5kpQjSTmSlCNJOZKUI0k5kpQjSTmSlCNJOZLUM0OSatbqzaB1SZLUYDBo9HvP
# DATA EUkqv/K8E0fKzpSg6dVa7c/L9bLfbnt+o14OqgH99T2f/ql3PPqaz6Fe1O7WGqs8qE7LC0B9qnl+tT0u+wH9U1dfCyAoyuRqr7sO
# DATA BOV3JGBKf0wDt0Yf1Sz0Uq3RtIpecZAESpQHV0X1MGpEKxGtt3wvaFOyG55fC8a1dtmvN9S3lXhG3e5gbTxrq/Wr2vDqjcawWfXf
# DATA 9+uBV2/7w4bWi7MYWI16EK0LcrXGNusU05r/4059XPWCRpn+8dvjgF5DxdLG53LQpi+rPxRe2m43a0Fvy0svgjqSFqJRR9LYLNRR
# DATA t9ryg34edTTg/9moI/oaDqo51NHA7w+6foY6anUpq0KDOuqHvUankaGO2vVG1W9cO+qId5iU2fSwWUIqsvnZp4+R0JP/UjO3JwM2
# DATA 00hmBtsgPzxyZW/egT6Uc8I1jRNOlt5WAUVW2KsOeR5hZdscPRTd3xVOpC2NoBiAd4Hxestj2wfvjRAiqwRtX6AnJvTm9BQKt4VS
# DATA bamizefP5uQ4kpAjCTmSkCMJOZKQIwk5kpAjCTmSkCMJOZKQIwm99CShgeII8dErSnDp5Pbge3JpuOzL6iFgP2TclFLzUxqyRclX
# DATA l+bqMqIeWV3W9KF3EC4ThAavUg4dMR/oE4qhXDzJg4jU7/coeP45XfvzuxOIIsFYoPfxfcu19308nYcjOd/Hd70fzocV9hvsDV49
# DATA eTV9dalutjlD2UkWd1TaHZXOH5W2zjW5A9PuwPRmKb9n4CA1zqQOsmoeLr0Qv+fkzeesfCL1GSVgJMJRb0r4GbJ5o9H0ZPtZ33H8
# DATA gI8fz5LpdKDPH0Nn3DRUGn+xFWWRROkTaJvTiJgskZQ5ZQnSp49b3vXSxQydatRXLTpODfmILBsFNkpowEPthJzeKJ5jEWdKk4eU
# DATA lbAFZNJLFuPuIbRh4gmfx07NoeoBnL3HfH73E7hwcwomCWu6i4J22ptO+YneYgaZbTnXvE1B+03YEMlS9tF5PERlSRtAZB0qgAiS
# DATA S3USRf1Ud2eS3nSeiLlM5Ticjvp81hUxp8TSHJjlwFEqA/x2RFEeLVko3GSbKTtR1mGZdJxK16ronAZM5EbTOZJOl7rTk5EXjtIp
# DATA HwzeKhH+DlVvbjpybJveGiVW4bFgc5etTc4ufXOc6lP0J6iL6J5Z3GeE873oxyseK6pnPXkPG1IiyKPHIz6Zi7PxacV7k9Waue56
# DATA GlCD6kCRR6hIbdjHRiAOyxxDVKr+4fw8UXfOOY7zCQ0kRlcQ21Fx/t3DURq8jJpOOObX0UDHpaMk4XuLuRQuttXM1Glg0Yk3571x
# DATA ZRQrCheqxc8gU89wnNQomt+X8MS/wiGSaTiysyQ257nDZHw5XfM3RIgaWUeN/8LC5miEV61s/hEyH4U3gHNaeqdrEDTP2JYieISi
# DATA YEPUy/QIrkHT3CgzslEzUW0P3SzGvGuQOL/L3b6xlZSaxM0pgb84B7mzQNyMws0o8jOKYpVy0wo3rdh5+rBx+nF904p7yIoMhyPR
# DATA 0VOKZ14b8CYQpeJIo8vs+fL2js7DYuoHTIdlLmR0juplgKTVzVjPzLVHt/xAf/H2vnteZO0HTYRzFzOKZ3tdnOsNK8qdXQmq7G9k
# DATA QslovkMs1e0Z4lV9z5lUK1GzM7OWJ6RuiZo4PennnFdyh0jqB00szYXMrq20zotosC2iG0GoMn/FaGW1tOeXhipNLU7zYkdGs/Qd
# DATA 6luodXhHZi5e8prt73qm3npjMqlTr1ZX95zAP02zfJpIR0cJOkp+SiOzMP0WbhbfyN0Rf1U6bDIzNZDTmNVq457p6vDG6IGsmegp
# DATA A5bBMKlHWAUpM5bnsvoyLWCbCqtMnpZVCEz6s2mJxE6dPoi0CtoOlNMXx/Z29B1ne2/35jtD+4U0tC9K2XnKQqi8AzjbILtqgNoQ
# DATA GhYdDLUH2+iFShI2U2ieqnzqcyEryP+9YqZRQej1qolGK1K5a3lGO4jXWvuoMwlbfIsgXDkNByVD0GEra5EOlYFVqKfYKS4lq3aL
# DATA vzas3XknibFug12K7EWkS2DUxw9gw7D3X85zMe0wzps7NIHELDBat+yiVDVFyFT0SdVBBt7CpUyevAFD01LLo2qsFhNdO973sGaF
# DATA mJN9V4i5yO6aRRWKHa9fmDYhGqN6WUYxSHGcDNuzrdUilk/lpSecRdwSYTT7HWPLx9omU6b/cnzvYSVILdDp6XOUF0cN8wt7vGQy
# DATA Mqt+FEcFn8QKBBbBNkeUXrYuX18a7U6LHESGWw8cHosd9PenX53+4fTbs5+fPgb05/T3Z79mqA/oQT9nhs8X9BvoQr9ZhQetPHz6
# DATA zdmvgRv6+emfzr44/fL0d/Tjr5hB9HXJo09fnX5dpiceI2iP7/mW7qF3CFpoI0yIQsdbvqQ30I0OKPTsW9Q/gn4ZrxNzb6JoYcuS
# DATA LAjiknS0andqEh2Bv6zlnGXhX9VXM7gnLNqco0xTb7yVIfTmMBRVA0sy3HGELOtadQk3TRJaVy7XRxPiDQHD6czc+Im6sJ4pNIiz
# DATA bvqdeG48wVdMExKoMdsL4iuyiD4vO0dolxK7cprQXU/A6wCBl+eLbmRKXjz4MfbQjj3ZCV7x3p9SDZgYECIV4jH03iHpgTUC1vCA
# DATA WRaqzS4hPo9k00cC9+GYeYzirGPjS2CNEIktwoO2V8nNRsyadva00EHbk+CgQW6kv8hIrzlBlxzgXw7X2U0N7tcytu80tF9sZL/+
# DATA gV2q5WoOZBtdb661XAcoKEsZRLQogHQ1znN43LBZU2/+0/FdmLTzISfGiegCBAEm5t+Zb4IlMKatqC2h/JZxOKHUpSbdkloTvGCG
# DATA xjPqwibznbBBsK/mOMiPfKCQBgn1dtmgH8tyv17YQjAsJscQI0MASiLJKoNEXgpQuWSN9FNgfqYDQRfjRVQRvXtzJDtmj0c88KhV
# DATA 3Rcaygl1FNgziDbIGwwS5J12iDp6kKMHOXrQNdKDdhtTdoSan2/z3rDxfhnb/UlNd8cOcuwgxw5y7CDHDnLsIMcOcuwgxw5y7CDH
# DATA DnLsIMcOcuwgxw5y7CDHDnLsIMcOcuwgxw5y7CDHDnLsIMcOcuwgxw5y7KBnhh0UVQfVQXBJdpDfrvUa1eeIHbS67rwTP+jIJJl3
# DATA EeZZM/1G1B9UN7Fm7rzWixPY/wL2CSQhCuzTYpEGljfwfUUYyt3erNbPud3i/FDYHt3j0W9lv0N/q/Rvp/EDuj7yO1W61vQCv07X
# DATA muVWpxzUg2G9834AYFGrPWzVx36tUa43hs11MakHmyKuAEa3jnIVqB74iAy9YVz2veqxIHq2ZGM06Haa6xFJ1ZXqSXFuBNVhs159
# DATA H6mudxrH9eq4Xq2X61X6VEQQdcJWt7ku6ODiNCCp85oGJM3HogFRMnqtWp4G5Ldq7XrHpgEF1Xq70c/RgIJ2o9YMMxpQd9Cv9/uG
# DATA BtSotbrtKKMBDQa9Qbt33TQgZZSsd3zotBZsLTUSYeNaebsV4tHNGHaye4vgHzNRWjcp0m40zHVL9Uqd+T8B839W16Oa+Uhp48bq
# DATA psV24YRQjodJ+QhTY/Asqv3oqGStvdufvaAze1D6Tq3aaDW77PbbL20OqXPBoHSU01nUuyiVSNu88B6umFTWitzmxXG1FC4+4XJK
# DATA P4yjg36Y3N/MHspyuGRHfbPNUTB7pQ6x7eRIQo4k5EhCjiTkSEKOJORIQo4k5EhCjiTkSEKOJPTSkoQU6edj61hXdp47f46riOER
# DATA bpCc8qY80nQh7AhAMwKdpzeuMMznzemYBdBXDnnz8TYsJYlaVYiDKtOJOr6mBWnzB8WkjcpETp+0cGec3Rnn3FEbd9TZHXW+5FHn
# DATA jeKD13ME+p2YtS74LC27IIunZ/VR6GdNbuMm9LjV4IKqQ/VVSYYjlXu98XkSzeZZ02FlV4xIc3utNnfDFmn2/WpeprmxReqaBz9I
# DATA uqjeiy+8JrasUVGWezKBa/3Qa1PuTG0J6SYv93xEfZ/CC3E9ee3WVIkErnmiydlFY4t3y5sn0X3Wijz3sQa/yDYDxjBoWD45/+wt
# DATA Sc0OQtVv6/qJKuuhyj6/KtXvR2G6gGg0Dtb2wiQTqL43F0k+6kmm07ncIMeaIesTHkHsGf6oExqzKt6PeHAbRcdUadABolMdq7C5
# DATA GSs4zTQxwkPJlMzJivcRLwCIaSQPsN6iEvaj4WSJgqaCiOc5+WrAtHLH9uUcqZcscMYbR65DHLCHhqMZz6EfSBYb1Vku/JRmZ4t0
# DATA Fon+IStmh5PFAANxgrmUBAguUj8eDHBl0WU99RjjNAXG2J11tp4SIaAkzHcWuH5Rzvk6eWtnvlrmq7NXXwp79aLa1k9ZsofXtbMF
# DATA 2O3a1ndpNGKjkQ1ItmPTTIqCOQrpFo3rmxb7eS70Lq5D1nq1Xl+5tPVaTafLyltni/7aHBOLQtk+EciiXOcyUWs2f5Zk0ghQk5eC
# DATA 6HUV7w3RDaJZkojVROEEJsonEBESuZcUgxtjRoXgyNUNZhRZXbEWfiYbbko2Dxl19+kNmhhysYrzQy3EYlSdjDv85VI8yeWMM4ac
# DATA MVToU503z3nz8n3nRivqKQsaMg8Y4OLpaCQ6+0Vgt2onYZpJ+FW8d4TTzVbSOnm+nJbfLJn2oj5o3CJFN00+X0Tiy3kSPvfd2ECd
# DATA DY13TiOoZgKO47mgpmUk9VjLhWOw4EZ+FC6OaNT8iIZhTQsscQBilshyj8I7oMMIBwM4xdhVkrk8zTj97gTj/Vz4tQtFi4jG3agP
# DATA EbR+1E1oRBYqMg+hLAKIHUpbUdYy+mfyjIIDDqkqwA/KmoLKNEi1dQHlOPhrEnGWKvFpsgH6o6gbJhXvPdhPiCZVUsrcUIHA+iE6
# DATA GCARuiMRXhuyMN46IUP+mFqqheKSTUG9/pwKPh5A520cYe0v7m2FkQ9Z1Zorz2QODw57kU2SPwGUYzoYeEc0ZOkkyj5Jb7SgTO2F
# DATA UGzkegy8engSLsUxpeOpyjDVbh3OPh4HKBgVc8qXVBS44V9iFe5DJWsIKcyETxaoimuqcw6sMUf9Yd6I16UIRBu9zirVPNLI2AKZ
# DATA cOaDZ0LVEJwyLYvMmCklPgaZhOWf4hH9XNJ+KE5ABtvphUmyZOXGu5RnIfvtVEBCmBd4nOb4HIcsyZdl0gdRzKkSP7FSv4RL7mg6
# DATA 7VvudnnrlBoajYYDaWv5Irwc7Bttecmqj9THvH5h2DfidtWwb7HLY2ngSr8wngAcH/WvAfr9Bpj3Si5UbR25Bsb3JwUV0mt5E8O9
# DATA 30PTkD6GxjXZlpMKMedq38angD4xlESsEM3COPHuw1scrqbuOoniL8ZUx4LLTMOkfwTfuo2X+Z8KI/MtQ11Ah/nKO318+s9nX5z9
# DATA epUn80903+9PfyvIF76LyS+gwnx7+kf6+CWzZB6XPMOXeXz6h9Mvgat5jJ/K+qnHHn39UgdFt9ELf3H2SwWXoXic/Y3HjJnfgk0D
# DATA Co2DyjwHmMaJZnat+OJm0RQIaDVyz0Vg+k09XxO/xxFv28Ygp6BhrN3L8sIZucsMfBQ9PRQuJv2tlJm7fEv2ZseYyc3mTM9w05SZ
# DATA 1XK5PsYMJ9Dc9X0IiVNejwbF+/rQfjZAL+z3nSfh8irRMtQGUrKxExEwp5kGrDGeiaEgHFxme1FdOVXGdEL9mMx4PrEnpg6Zr3gK
# DATA IvfxA4/rhfcRbw8Qt+0R9keu21Qu7ENotGulb5TZJJqzpjn2ftAYnq4wZLbVvM12ykobelr8mG3Rd/QYN6Q/0ZCucTKXGslfDp/s
# DATA zY3i1zCI7zSG7ziEX/cILnWxmOxs2+RTbDHXgZQpJjQjyxjNiSzmlJtRqBAzcL+x3AA8XRMq0lRWa5EMw8+QYRXoieM4YVwMCktj
# DATA ZSjlYYqLODJuiMJYDZWB9QIQmSWsLfbtSohHss0M0wT62B2Jx+0oifg8gGS73uqmfOs0+kMKgb+fyyM5xPjPWZJYNkMeMxIlDhbj
# DATA YDEOFnONsJhzxozdkPDnWrY3ap5filP9RMa548M4Pozjwzg+jOPDOD6M48M4Pozjwzg+jOPDOD6M48M4Pozjwzg+jOPDOD6M48M4
# DATA Pozjwzg+jOPDOD6M48M4Pozjwzg+zDPDh2m26t169ZJ8mMFgEPQHzxEfprjmvBMdxs6WWtXzG61hrVU7Djr1H9D3fI50W61Wvb+a
# DATA nY3A89tVytDWcVBv/oC+55+jutnuKi4Ll6WUlRTcUjgsQU5Xot7Jl3G9XohIN+q0igEGQe2yAfarnaDVXAmwHVxtDGt1/2pjWJeq
# DATA c3UxtAuFyvIK8tAqlAsGuKGUrUK5khjahXIlMbQL5UpiaBdKTQK/upZywQDPbylXEkO7UK4khnahXEkMc4XSqF9tS7lggOe3lCuJ
# DATA Ya5QriKGuUK5ihg2Aqstd/Kl7NcKIaoLicr94uDfjGoFFFezUw/ra2Fp66BjjUbNgo5J+IlBgllGig51hZ8WNJ4sgEa7YwXQ6Fw8
# DATA gFwSOs0nTMJuAVyEZyY2muaZibln8czCerNei/I8swH/z+aZ0ddONMjxzKJ2P+z2M55Zq9tsNpqGZ9Zv9vywnfHM2r16GFw7z0x5
# DATA PdSGBjMTEmc82ZLsoLC8F3qR2szP2rxSuWbRPx9ykWP2/YiM2DgsSUwKe1HWBGc7InmRJx+6Wvc9Pxpm+rJ+l5y+nSbHR9FuS0WN
# DATA XRanrVCLq862z0TXkbzbOZCJ/MrqoV+zFonVvX6Q98Lo6sp7LIdhf3rCCzFYcat6us5ZedthhwXPis1sbsN+Oj2JVbld3cxAs/P0
# DATA HI+GlVuFOsmT5cCB0BwIzYHQHAjNgdAcCM2B0BwIzYHQHAjNgdAcCO3lBqE9VLU7poK7rVBm+EyJLnGS1EUc3UNGyO2iunmbOjaq
# DATA M3uoWvHt6mH8Gj9xGL/66v5DXOTbDuPB3kk8IeuK7LDlbD59HUb8R4BijH/M4ew/1C1odptBawwC2asHnXqn2Qo6zVscpf3v8R8V
# DATA he5t2IA/otl7LZCO198/7E8fyjuKr9jr7h8+YtnMve5Pqp/duU3v2j8UyTdc+C4H/ap/+CgiY11pwVlxEf4bB7in4rFPdyv10dmC
# DATA Rj3V7T2S6KFy3FY//3QaT/a4t6IcBB8OjeFV9aMs0O7thaUuFUf4ardE1mNmyavUjuLbG63ZUYyCGcV2hbwtzYPKjd4kaaOZI17L
# DATA Nr7MCHCAHO1+hq0Ek/7eKN4/lDzK/86r0jRxV13xHb+6n78BQ7CKz5u4tyKnp6myPdLIOnP00ymrOGWVVWUVcxjYqas4dZULqqts
# DATA FMW+BtWVjyDHpRVARlPW+2DNLiO88nSFvG6CTsemAF0VT5A3HXBizsHSqYeyHkl9z6nJrhDpfAtI17RxdP4WGB2bL6j6+ID5B4qi
# DATA AKNT92QwOv3QCiOuKUE9EBNpM0uOx6S34V0/705f1IDJAj3vRlbY/fgkGlEnes69QVXdOyETuHDv7ug6rt5o5Vyizy217i81o0HG
# DATA o5Ssh6hvpPaMvA4ZWUYWR8z3otQOk+R2k+1hERsvnS4SsHwHglOB/rZYjdBwyPh04rUgI3GiZHwoiUtPHbo3YjH0zhW1mGHtjq3/
# DATA Q2mqUcGMdKGwRWbnprVRV5XAaCfa3IugGJKNJc7odEbnqtGZWRfO6nRWZ3quPfnUtP7uMWqII8kubiBHUf2N0WmAZOO4l0wtCbwF
# DATA W6hK/y6k1jXpgW6xqn1nBsWsRanBUENKWEquNx2Po6QX6zGQLdckwkoLNi7srP3HKZvduSfequ4SPrMIu0wwjBqAkrB/aTDFXoo1
# DATA +lvqvNuqiarcs6iJ/EkZp8rm0D9mBpC5wgefgU6LOBwVP1luEMFBHfm1tqfx+YITpD7nLU/rDtNR2k+tGHZwmqItgDUl98Xb7EBt
# DATA nL/FBtymu3pTEDeouRzzzW9mXzc/w5UId3+ID1usSxmYtYUnLlTbJMEgscW8y5Uw9nxIg1ZHOzOkA3VKht3BHmtZ3VF5aedFAQfE
# DATA u2FMOxdnMNemZMG3B//xxf/dNKkoRlvlrDLFlFQlVZBkvhRjjOw7HpnA5NGWJA9CNO0rw+7q83zRu9vvQxqPnhYWUA+NjWo/TxSZ
# DATA nwz2Ch5k809GRyaiaGIybFN6S8V7I5xkVMBJXyal8tM7IMLgJbUqDbKGEqSPnVwqXwu15xLZW9+cvbm6KLkMe1lseErIPBzpfL7L
# DATA PBkaJGYlyTU9seZcC7EJYB6PIxvKNhstePZM88uFWPRMQFIefe9uPEZeDchaS4eAVbHpjUt+gK+zacomesV7G/BFvKYfp71FigLi
# DATA kGRR8ipy2bS3i+bv5rxVLVfnKnp86nrn+KDz9C3s7Qm92r//Qw2spD7lCRYPJuCZnwAfRHVrQXlHZSFT/NTzqUA7cFrI+ksvojlI
# DATA xfuQumyaet+Vii3VFwQo5iTxeUUP7o1D7w37DpwhFHcJz6TVJq+K9wP6GnFFpvK/sop86Sze3kPksvkTGmhpkkFBJDqPjTk7oIZf
# DATA Fj2njAUG7UCqX6hMM8lDWfFJpS+Qu1FJ4acJFXocE0J58ANol+JkYMq6paEJJJxoKFVJXka/YQlF4saZfhSL5Cl4ZMfxlFqIejiU
# DATA nufZ6DyaF+o8/ssi5pVPPXjrQpAMpvpLYxwqNldAtoG0YSTTIWS7l47iGeUnNw7uWwA64+lNl/VNtUcQCqoY1UWJlbsm7yiaS9Fx
# DATA FmIhMZ2OI1w4WkTcceDpeCITFeqX5lfSfVz/4Pcmj0tgIsWmaptuUdwa85OpdMiSteiNU0FoilByFCc0up0gFF2PWcY2Ngq/NF1H
# DATA 009UyydbkFWd8U7qmnBakXrrYzW5o7DxxHiKhVyeO6CnYOyEdC+wWYuZmzdXZNnYNlfMFcmsO9TA1AKvFhKW8VtMRct8peY25IYn
# DATA hVI5j/X0IrhcstmWc7k4l8sagoLzsrz4XpaNDpRniqiQOyqwOlKObNaCN4rnOOLMSiiMxATFUo0m7ILJHuTzJJyxTxvB8CxrlZ/H
# DATA T7IOfsiqJB99ufMadaTF9qaPvueO17XlLJ91Ll8uhCPpDos4iZUj6dJ+e1PUDnnbctLTUVEqj5nfzRaz5/JYA+awnuMvnB61EjMM
# DATA 7txjm9xUEUCQw8nSrFr9YHoCHPJS1Z3XPb6wgHeKrKrXvTfp/og6UxhDMEIyS/h1TMLiMVe4SXois4c5Ntp5vHTM+vuxIrpqNhVg
# DATA tCHZZuDjQruMDK/u9EG0wovK15Z3YgZmsgOSsmPRm1MipdhfhiUnm3M5ZR63Tbn8R8ZS/guQk2e/8UCkPP3d6denX64SLgt3/ikD
# DATA XuL+knf2c7r2mP777enX3tmvzn5x+hWewL2PcfsfBIFJt397+ruz/w54pUcfvqDb/ii3Oo7lc2CyeSn7/RN1ANH09Ug0T865J6h4
# DATA slveSxcyYZUN+cytlQe5AWPM4MGEPQITmUYNMGHlBgc/GZYWhrx5fgvF8g2RARNUhkNY5k04afQ3DbAsFMn10SthBxxb3b2qeExB
# DATA l5+KT6gqaJ74SFVJVMEJPGJXCrTk3RLDMGV/DdA/ylGuLBgHtdy1BK8cb3kXdumR2CqGHV3ibrMPB5sGBJk+Swztt+LBIO5hQz62
# DATA LcuOm0gzwPWtk4jCoJ8TcfevEC13qoObzZJ863paXMudEuEAl26sf4KxXuMtLz7EvyQemhsa3q96dN9pcL/w2H5jQ7tUy1w2ZJjL
# DATA p9ZurgNymUsjpuRhPmHYVioJQLDj2VyGwlmCrgecumHYjXnhb57qUqMnjo6wwHKfqkEq83iqx2qZG9NtGZnNCDyKqUJi+UsIfykU
# DATA /5JdEZfIRsMExLSB4j+irh5n2LAGotCOOva87XUFK6lqUjlnLMiCEMeSJVIQCvIQGYCVz7Q8i5IyW3VUAosx97KHlpmAGxHlMhls
# DATA G80Gx8B0DEzHwLwWBubOA8xOM5kL2MM3Z9pfxrK/IsPewTEdHNPBMR0c08ExHRzTwTEdHNPBMR0c08ExHRzTwTEdHNPBMR0c08Ex
# DATA HRzTwTEdHNPBMR0c08ExHRzTwTEdHNPBMR0c85mBYwbNWsTMrUvCMTtR5zmCY+ZWnnciY1qoN7+RURZreapYq5DhNfldcjyPLKu3
# DATA m9XWmgwHdrMZDOv1cble9/z2UFBnFnisSCPLwGO1Fehb1YprAam2Etdqc1Ncu91muxGuxDUIKK7t5lXFtWPFtdXeGlcFs1sb13q3
# DATA zb/m41rzq15A9fdq4lprX0kdaPXazdBfiWu9epV1oN66kjrQb4X95mp9rXeusg40mldSB1rNdrfVXYlro/3kdcAKjkKrN1vDZq16
# DATA 7Dd/0C7gcalD7TUuB7GjvlRD7KRbtiB29SZ1G+0dIHb9QSMPsatH9X41g9g1Ws1Gq2Egdr12L+r2MohdrdNot4Jrh9hhD1VZVjf0
# DATA 6Fq3+HUWra7NNmd2/8W4dEWnay1bam2K05VD5nMqu/lSm9t8qXpOmAW6uiqjfM16moGJgppydRordDj41LDgJP+p8e+GCxdPqE55
# DATA bSHDSWWo5+l0qtaso+xdjhgnKwZqEXdtERjXXtFfsBE2Z5XAFtt0tcY4vpzjyzm+nOPLOb6c48s5vpzjyzm+nOPLOb6c48s5vpzh
# DATA y7F6o0LJsc+TEv09+cqH9+jrLf2rgObY2Pz0lbfV8b++OQmJw3pMMmMmWy+KR3scOpPVRD8zrXxK/5vcneM2CVb9oABs6hvDYXS4
# DATA fZpwe3yCZ03gt4qhcDDWoymPCAZ35nQQ3UH7zQft3QH7F/iA/UXVD5+Zg/eZY2u7GiKLvPFp1gmNUGRZQGB5SN+3aSE+3XP6z9mJ
# DATA 1fPUdzJH5XVoIxZUCK5YGLGo43COKuJdBehhMQTKVWpDKQdmpIU+XMAbwzsYvKMFoGDdiNlgoaX6Dd0DmqxjnPbeoatTiNxr9UOR
# DATA iWJEg1JXoHo71QLOcqKcq7oSb0D285lynEPvSoXA06hz0YOZTCuUynRR9XCrklKhycF7bcMvWHX73pRGuqE6rS6bX7X49gch5BaN
# DATA TH8SnYQJDtQrQdGTcCRH80NVQb0REsKcBHagx2EiwhQS+fx56HnIIqk/XMyRJHMIuqhRvhpHncuG2jCRkmCKDXcQ2ITh4Us/Co2U
# DATA epiySoMS1goZT8On1eP5lui9C+rNBSKHXsREzBLS0BUJApgpFX6YKIDBdJQqHqOh6XAwyX3vBL0Qxxen7bdE8kN5zZpMfIlOrNuh
# DATA OBvZ2chFG7lQq5wslZOluox1vNEavza5qu/H3AbYSAiV0JNWsKEcu29pV92wJuJNwIHFucMQHFiPSYScg0rldjywfsz0TuZCRrit
# DATA V89DBNeqYsjuQAkWrxOQvcbBxJfYJYSXnxNh/byJsLmQRbixPsISRxVlvxjl6uY4s2vMrrqoWnv84lvimdo/N5vzFGb9PYtzsDbO
# DATA jctGWTvM6Ib31/vczolxFoCJtHXJyuu10bZiraqPjnQjF+eNQOQ3FvGob41o6C2eXy7y+zIMy+gezvjoDS9g67mUASdz78WnRJQ6
# DATA lCR/SA9F4HHd9QbRCbu02XE8Nx5V6GCtEZI/Sliozoz/k+hYM6+MBNiPVL+uu0IA10Jg0bF/lg3yivdfyVLo87yHekarmyWzv4+d
# DATA QaK6phmZ4sqWjpQbC6VI3symB6Z0NM0QDlw83zRle4GNcHt0dUa4M8JXHNUr1pazw50dvs2sfnZkY9Vgp5sB+8DQFmwVeOB2aKwy
# DATA rfA4G+qURGkpUzHlocYInEKvE3urMOog8JlIdmJ4VU5EtLmBAFHSRSyYGTkMsklz9dL05Oyl3LAhgd9FpdCzCBqd+46fvAs/ecI+
# DATA VDwh3tTNd4o7WaYQ+LSFnKzdipbzDxTbZ5+gnOXGBTGSH29GSOp8FYjk3ZznHi5tqjKA0iYRiqkATE2iI8ox459lP6wgseg/A8yd
# DATA lfos1ciUb6TbJvOYJsyyAsFz5Yr3ZpgkS4iyTid593gSMrORrdZ5slReYhZlxR7IRCIGn/l0ov3kavJgN9Js9Uc3kWx1yeyBlFF+
# DATA S/JN/moVRbrAm325YYZgnJqZyBOxQrOqfMFifntzMetGoYrZOP2zJRnZa8E9hi7o99DFwsgJhcmakMWuVzlSC1kvWgCiFM1LLxJ4
# DATA OpqejJYiCZ2wsjE6V4xFZqmHypw38KGDHJpe8YmKcHvSbqwQc73MBcvxoy0w46y/0i1W0CNKIjmJwGKlIWfSV2LgXJKaBJa1034c
# DATA 0ixwzAbqIJovaTxdII9j5bwKdUtWuDEzmedFFxpdMz5aapZwaPB9gBkp+9zYA4YFwliAa0/cNrcl9MbK9dJ98L2d+2CqsHO6Rei6
# DATA kTdh9nZ6f7nS/2q2jRQrrBoRmmYjYxiN43TG2tfee9xjhuwlGIXJEWSlocw4STWn/mSaSP8qbUU610EIRDLcAlfSLten6tnvVn+w
# DATA c7eqxi6yryCvj6SGaqDqh5pgbZqkrHuju5xqY1HsUHhb+HQcxHFQlIpvHR9N4OqRiai2MOFYYWlwGJ3JLGG9eup1pZg5HlfR9nZI
# DATA 2HPRtb51oa5Vy7rDMOkn4QkaCO9OGMUDa6FaOdf0Hcp6iEJsC6XMgey92Du2PYMZDReWNnl6i3nFY5efWctW2wN6SThDnvORUL2f
# DATA QnvInqxct6bwUiV6swDvJ/LQvvg+xQyB2YtotI97aR6B+dXZF6dfnv7x9PHZr+jzz8GzBLbyj/Tn5+BYnn2hL67DYn57+gf6/1en
# DATA X5/9LeMuz/6aoZh/FCQmB/07uvIr5md+zeRM7+yXZ38DgObZL5mOSWGf/uHs7yiIX9Lf39A7KQTc9HP64ff0M93zz/SSx6ffnP3a
# DATA YTKfC0cptqWhu1Ldoqp5HHR6IL4oHsK6ND0o8fcjbHaHF7UHZJ0CtRyH7LkKzRTB+FxDD1643rDivf1gNoL5Qp0pCguxVgZNpg68
# DATA lZ/55ojGL2mJiJ8jaNo+VN1n3DRBc6VQro+hyZXS3IWthbymrjyAK8RNqtrx1Nx+j796EO1ajCASdpUAzTiVqMB7KDsbI5z5DcEP
# DATA WkZzR8/cpeyugZzJq6S8Wh6PMdVFaKYCqO5pHvERtR7qMR/r996PwnShlm8pxxaAQjFdASVHfaXxPafMGfLm8ShSLuuE/eVkIPUX
# DATA o1Wc5m5VcrOlU2xrT4uouVs6HFLT2QXXYRdo1uZlzIGXYjn1xkyBq7cEdjIELmQH3JwZIPWykAs2bvNZa1PXweEsJJ8TDTc1swtN
# DATA ZIrwTa1QnGXOMZwYI8XjtA/ScG7x0rNR/ssAfPptyAzx5Wh8ZXo/mvfg994Vx5mN+JbFQJFLs+F/LHZCH/vyoBoFhRqKrych8sma
# DATA nD3AC98Ut2m/rPz4aOdpyvvIPN7DJbaIdirSqITkij9K0Tp5owS7rUKzjObQmw696dCb14Le3Gms2WkKdBGj+SanAJeZAVzVBMCh
# DATA Nx1606E3HXrToTcdetOhNx1606E3HXrToTcdetOhNx1606E3HXrToTcdetOhNx1606E3HXrToTcdetOhNx1606E3HXrzmUFv1hr1
# DATA fjO4LHqzOWgN2s8RerOw+LwTfJNCj2lY9HoiM9bhvOwthW7YyTI2qIsOFf8SNPP8wk5/ELVXcxlMwKA29IPG5+W21/C9wPf8aof/
# DATA 1Brldt0j+7jcqZUb5Van7AdNL+iUW4Hnt+hLLV8YzXa70YnkHfk4B/UgizO9L4tzM8iiLGRRq2I0as1oFWXZ6nh+ozVst0dlv0rR
# DATA a33eocg2a+WAfmi2y77fLrfKjUbZr3cKtcWPepFfYB52m+EgDNYxD+vrklKX2PdUjFsWhLFuJSVfx/vtXq+7hsjot71a0P683SzX
# DATA KSW1jlelNLU9P6h+XqayqNUphb5XQCuGUaveXBu3RruVxY0CtrK5Y9WMap4W6dd79eYlSI3c9DSpUVqxRWqkuPQ6u5Aac1dAagyi
# DATA dtS3SI1hs9/qZ6TGVj/ohxap0W/02rVrJzVib3t5m0lDA67l4xLb2DykLRkbSohUDvzCjLje/q6Hf8nU8NjcyILQ4621xCi/sjm5
# DATA o9c/sOK3di7BIUJQ2Pb5V3E3z0G0aXpoGeA5V6gq94uBFcX9lUEhC3nSoDyhf2vyb261qt4w2MhW47trCY9iLFKaZc6XLZdaC1jr
# DATA EY4bUY3nVgZtT66vBZIpgV18O4dTKBqexRYmQ44D6TiQjgPpOJCOA+k4kI4D6TiQjgPpOJCOA+k4kI4DOQjRuG/7ZeEpyqZjwB/J
# DATA mtHIx3v6vPtJpPyZjHvcU7hIXMATEhSq6jvY6LfnM5KxNxb2Yy4QNVe1QpEr5wcjIrIQT1bH6eWovTeLo16kTyPijBz8h12UR54D
# DATA mZ28cafD3enwnU+HF49ouYPi7qD4dt3tZ+YA+b34gTShEo1PkyWW/GM5ZGmDb8yRR0s0FU1mJIc68ez91VPPOArKPa86Oz1AKHIy
# DATA Mw1H0QXls42qpbgeuYnTzdMxXKP2OW+nnL2LcjbvKOGqiA+b70N/idt+TH+3aGbToDgX/OGH8vF50Ms2eXBBkcg3NotEqtwUgcg3
# DATA cIpzgGPdGJQyPUhslvHIcqeqgvPgOJ0PLitNeZYQ8BzFAznBPJ0zBSLloQkuKATjDSKqRyMYRDRhmcrBY06JJqI8iXbmZbPkzR2z
# DATA 5G2tCUpjss6QN8IRdAVYq5ejS42JL5gz17KEw7Ki3gDeZXoaOcULJDyvA3OOhmb8oSZI1l8sJ/MR2OQqMka3gwvmy48354u0KFVT
# DATA Fn22TLI6MgkTmpN6E5rTeuhnGAwK6VYsSEBmIIP/wKLhKhVNhFAGQYKUOSL0eYb+/nipjZunWEf+84515MPpgjUsfro4yvJDq03P
# DATA tPr0dDzAphFgGqgTmGF6hQbBNCOFMeqTqUGDWY8ybjScLnDireJ9jAkBayuwUoLYdUej8GdGqOMJ1WezrvCC+fPhFu1Z3alKDtH8
# DATA 2pvpS5JDHybTY9QBSjPNbo4ig47lTXJUacJFDyocdyfeYoLk6h4GAsEMRAWWaQTlfUhF8+LyU2w3H+3YbrhSK+UWC1nLigzj6QLq
# DATA 4wsoVYzEeEj4jCz8/aBi9fu6Z4HScixdKZtlthBvKNWF+utiftyslO3LotCQmdluEu4m4TtPwt2M+wWfcW+cTD/Tkm28j8XsaBEq
# DATA K+9qufMaNehiCev9l0iu2VbXlq2U1uZQuRCO+FtR/mxlX6RUmN4UO4fkZctJT8dEnTS+88OVbZV6kr+qLmc9xl84NbnxfZQjewE+
# DATA wawXVhzrU/WkCbz2L2QP8dFpHm6eUd2650nOaUdhW89sqZLqmzMczAaqLYbaf/zD32szgl85DETKTixIbx6NRjx1UaAJUfT6PuzP
# DATA 1DsSKyucMy2iDxU2mrEMF+OuLq7QS4bL+XCsrFk2WHlucBTLz2L5sRgZps0QNbM0vzze8wiRLiWNXKLcSqJMcM6oAeoVaMEMZeiK
# DATA kzBZ0dTNFyhDjYzhyMSql1BWywrGWW3OatvZalupb27txK2dXMJi22gcXqf4LgOaBkpHn8Xckde8EJ/T4H36gvDbDAGc8/PstZaV
# DATA pROxFdm27Oeu5dY0ZKmfLr9D/S+f/eYr3l5vfB7oXj9qujNzwawwyAGRIjLez4PubWR8teJvXn9RGwrsyMqlXWJrHjbRza6Y+Hau
# DATA Mrpq4wX9/r7W/51P57kqsffd86JtAjHRzq6ck81VK961rdFW5qtZMJNdqbzKJVU+4i0epimkFiIKNezOa3ImWMVZbU+2nWrZJel/
# DATA YkFVzWjsVkbsLQniCeFPYlsxSivrAmxV6h+lZn8JGp8xbt8XZ6pRambk8MkwHkVZPxFDrXaOvToJS96alQ5qzVEm3szywGqFEyau
# DATA bFyRrW9k6haqgN5p5fUVqs/0Blo7GF2q1fdQqhZjuh/bg7NwWE+6F06gHTyjBMQ4pxgmM17oZc8xUORwV54MIzHgs44LKYPQNPdr
# DATA vLBFRkfFUzA7pNAITaeLGXU9Sj84Ly59i/P9ZbGeLQgXz9F5DmFzuP6BGVxfnf1CeFcgZ317+s8KzQU4F1hcX64SuP6JbnsMQJeg
# DATA tU7/1QqHPjFg6w90j4ZsfXP269N/M5Su0y/pxsf8rt+d/XcmdOGkg3f629OvTv+VKk04csCt58L+Z+Pe2roBVGAyBd51jH6C65ux
# DATA Y5jUmkKenLokVu+jnnEiqt8nrBsuSxdadrukuKFHaOzDsIt+SmbroobNdQZi590IM4RtsK1P6C4TIYfaypn+Wc9w07StQqlcH2tL
# DATA aN+G/8Rbsq23Wnf+NKXi1jfmK9hVIrZCAVtpuIJaIJTEOLzWOcV15WitD0MyOvEzxbpRLVWrVR41KAOoi6p4H9IAYqweJljwpGsY
# DATA zrAWrHf+z8PuISIpOOrUQChQXNEDGghwtqDI0Dq3um02U/KN52nBs85NgONmueH9qod3zcy6+Kj+cjjzbnBEv+oBfafxfOfh/EZG
# DATA c6mNuaTbPrpnqQ1dByMrl3BG/KSK2W4nkybdYaoWzfpYNOvCMg+xk7hECY2B9KFGE1MSRjFYUpO+fu0gjEfwV/ZCsIqYLZRPFkbb
# DATA 0GT0mAY4vcAcT9IZkgQXKbWQXWlZWcisGZDK+yj+TGnirehDqnNwr9BFPlPOp83ZvzHBCh/PYRdMiJqF4oCd9hmZJWZBas6KU4ru
# DATA Lcl4ewBPWdwP1Un2SAzDKMU+xDgdYh0zhFejJ9wVpCseYANibxiNQ493vjOFa8ZjkUNpOZSWQ2ldI0rr3DFop6nOjubzzc0CLjMJ
# DATA uII5gENnOXSWQ2c5dJZDZzl0lkNnOXSWQ2c5dJZDZzl0lkNnOXSWQ2c5dJZDZzl0lkNnOXSWQ2c5dJZDZzl0lkNnOXSWQ2c5dNYz
# DATA g84K6vVq49LorPqgNWg9R+is3KrzTuAszliOS4czTtBMVT8nR9H02/kMr3U6m3O8WuvUV0FOnYCRVCooCy7VqrY7ne46uFRNAunF
# DATA CUtQqZc1LbZUjePJB+baeZpUv1NrNdc932js9Hyn22l21z3fru/yfDvqtkK/mAnjoF7zgqBZpord6HD1DsY1v1H2A9/ja2W5Vvb9
# DATA Wtmvt8qtlue3fTto3jBawHO1++1+Z10OMi6sUPNbHa9e86nC49VeddipFoIzebcSXOcSCCxuQhqBJa3RQmDVms1uK7gMAqsadaLQ
# DATA QmAFFFArQ2AF/Wq/niGwgnbTb3auH4FFM6Ey/b7TpD0IaKzM+61yI42MeDpEjw/IGe6TtuGU8akTrANItGtlXSDeYvSw4DKxxoCV
# DATA u8OC2W9M8bYyxbMH9KhdnAeum/NpL2GbvYSyOgg/4ZrFtmY+EfmFAJkjevbERxly2RNmGFyzYlfEcK31+OiKmvcwbIJ2Geexig78
# DATA xtb0i7+fk0/5FzWRHPYr5raebH7ejNPnvGbDFG4z1stU8J1wXNsq7+ZpfaEyr6uTi9G5k0uOguN8Oc6X43w5zpfjfDnOl+N8Oc6X
# DATA 43w5zpfjfDnO10vG+UJdUCfko/6hTf2aY8mUMwKpuy11fbpIehEqCNeqw3jARqZqmHcaVRg88yFgBW8nyRRxfEtZXmheZPJQH50c
# DATA SZ9sXnu7YExbcwI2YUuYXJSE/oVtjVwO+8IcM4HQd+oqPn2F7Roxz713sqP/ZEcv0zV9wf7hI7bRH2axwVbLQTyh7FBUM5YRVboP
# DATA x1bwb6LzoeYKl2oJ5xjHoZyh4lLHW7vYo0zzS36RFT8lqEtdDU5CfTA19ql3gjOLyvqk3ziCVK0593Fqp6x/pF9e32Z3cBlS+WTp
# DATA up2lbP9hLjIiRmXioEUa1ZtwGhDxEKv/8JEx5j99xQReQdzorebCq9RXgcJG16i1Z8cgb8mNOjf47FExvSq5prJtbS+cznWFt1sw
# DATA NJnD6ykgtpclz/bEhu7NkxFN+f7qr+QrNgPS1/2/+Av5To9Snn76ytuMeHhl/+EGy1sZ3dQVpvN7bLHvSaE6iXunpnApNQWnovBi
# DATA qyhcVN3+qaorGAespEjE+iwl93mI6nbnAy3DzSnlg6wLSFvGmxPylj67nykPSCzx0LYH73G75W1eWBTa+FQuO8RYsNpe9tQtxFTr
# DATA EPLR2I0C94bEpKQQqFVvF7d/5sQmnoPD1fzfKyYn5EUxrpqbUNQaWUtNuKhK1idJrEy3eMKsRrLdYMwYlSyjA8LKZSks4BMImY0X
# DATA ouGwZD91yQjoS2VUlYcrCkbJVBTtLU0PaByEbNFPB3OGKyURu9GZwKWAW2zoe7wwyHrjk+gB+3iVssa5HKMX45y8CcEZd86428m4
# DATA KyjlOM0sp5l1Aatuo+l4XVpa74pgE1VsNZdXTgSu5hnZ56YVG29C5F55FnTm6qS/pndiaMVxfRtU08VThsvsLMsJrFNGjkbs0WYA
# DATA AtaKeXT7C7iYDtGnyacDdUFZ1PKtJH/YLa5u+4lfCkq1z2hQ1DHaICmvnGr0rnf5E1fZPILY3GL61uyhFQJwwMiGk6nHW0m2gIfr
# DATA YniDe1i4cwUUvFFM3viwsqrz/OrIY8oj8lLKRloncbYwAmczaTUlJWH2n8Pj8J50sUrNDIQV7QZFM1H5wHpvJ5O8FpqoZoWAtNgu
# DATA OaWPRQMmRM8EkTRaKkeoae5QuBIBLnr6BKe7eOhkzSnL/VfxTHFhRCQbedGbLxSFaRSPcZE3GkGwCiJxTLuAdleqo1KoCNlUxDaT
# DATA s6mFlFbedYq5pV7hN65DNeczNed82fkXw0LNhhlnojoTdScT1bZFnIHqDNSthufTFnv9INdIJhjo5vE4gzLdk2VSFkAtWRRASZ33
# DATA tpZBhMAiju9wdtHvaCr9KY/V0OVktdDwiOKFLWeTpdGD3FHBlaNrYiMkKKoFEHQUg4AaK7X7iPUt0Xms8dapE8drLFXZo4AKxp8U
# DATA HUhZMvrHzLgyV1h6Asj5iMNRsZM9N6Zb2swqMhsfGPojn/N2pXWH6RLtp1ZMRuwcwOiIjlHui7dZmGiR2pe8+S5Lx1YwjubrlpCj
# DATA ND7itL/Fn7bYrnk2uOwksA0WRTPfZDbmyhi7q6WxXgLArnPjggD2h482E9glY4XAjklcpBnpymm/1CT2j7FllFKeLFLZ7sU1cMLa
# DATA qUpIF3MgkDn1CnSMTRghNlB43QUZukoxNe5VvLdiFlhdsNCuN45Tnj3KXhdsV2KKKG8CkWvcWnllWEgMQBDR6xLFZ3titH2hBl0w
# DATA g//jb/+wOYdztVEymiVdk0iEf+FXjXvx3CDv+ZeMvsTat2RUi5bqdKZP3c+ptiWs44vDq/NY7PO7Az4UTnODcTc+WoD7qFy/Jd3d
# DATA CSpK6I8hGfss4Rv3+TeZsF9Fjl6yro7T3erqB+FYqgKkrLOsk9qCKQ4UbGWfr6jaQqd6FM2BxJLdTeZpjzEe6L0Y9LEEWlZoXRMo
# DATA A6JBkPVH0aHek4pCbVAwDeTpV7//cqHKJ6wzjj2l4vNFtIh0/r2HGRwmbTSBzpSYT8KYnTl8QR03jwCAfksaJK9JSMVJs4rKASPr
# DATA BzhawPlJGTiBC4kDmstTwPRGoCjSUIlCu5KqZ7r2C2bku1vqnhokJA+LK5TePAmPadw8oTTozPxIHSUYKoHsUKplQjZM1E+VUUC9
# DATA 3GTO4DiEBbtE5ifUkCemZ1C96ph6jZTnkjEkHq1l1QwuN4+VnHtE81+twg3b76nm68e75uvHTOCzlqtwvjFr3Wo5LImOsB9cDohQ
# DATA QlI1ZGC0ydTrjeR5yr6KzDKMBgPOYbsfCLspi1fTDI3dO3KPqs7oTcXqi9HZ/lR2sxYyNG8kyJ5F20gwVyR7yK7Vuwv1xI6dLWrX
# DATA H3VEveEU+lkh/KVUkrogXoqFNxujRyUR2QS9fzz99uyvT786/bfTb85+A+7d2c+BxKP/fnv627NfCxrvd6dfnn1x+hh/T785fXz2
# DATA m1Winh0Os/J+zjQ+PPvt2a/w1OnXdJF5e4Leo79/9OiWr87+lp7709kvgNNDDLpJdFI26L2vz35Jf3+Dn5m490eH1nsevDVS02ze
# DATA vEw578dopRPZFgxiw4+Mb0aU72GOkcXQh9IPWwqyvoHf7+vtJEnUi2fK5koX6I+4tY+nLNa/laT3psTLakAOpmd7aZA7N83RWy2T
# DATA 60PpSdXJVhI/kqokkifFm9ETWWuO0cm10LJ5R/VMHbqgrJAJI942jiYLx9PbocyuHKknZj335dz1wMssfrMuGRC6dxN7nruxj7Nu
# DATA iarr9ERBfTThnHXWBP3Lhw5QaPF4jDM6gAlRYRsY8YXq3xYMcLFRPS3E3vmJcIw9N84/4TivkXqXGt5fkgWYGxnar2Fk32lgv8i4
# DATA fjPDulTJYg5YaL2n2XSug6RXTKpeFBGXashyk4URMbWHRMR/ZUwsCRRLFmdljVWULI6j+XTGz0QpH2ifkrk0H0776S6YvI+Qh7KM
# DATA VYwRZS88BLxxl5I/jrHBZEpWGfZsyUCfVRd6Z5guEoDBQhYYpUxmf35Ju+2TCO2HU7TkkhEdHCEBwrHCpDpdGdJwJLivHpzVmmfm
# DATA aHiOhudoeNdIw9tl9NhprrKrsXujdvtlzParsNodFc9R8RwVz1HxHBXPUfEcFc9R8RwVz1HxHBXPUfEcFc9R8RwVz1HxHBXPUfEc
# DATA Fc9R8RwVz1HxHBXPUfEcFc9R8RwVz1HxnhkqXqMZdGuty1LxBoNO1H+OqHjFleedwHg56lutY1HjatWaob75rVaeGzfotTsqbyiC
# DATA MY2sJohaFkS9Xs3KJhDanhyeCjq58Fr1oFfrrRRU0PC9IAiGQat67Nfrn5ebXscv+7WG1wnoT7XcxpdyJ1hTcqtovkZAoTWqw3rz
# DATA 81bLa/nlOtUDv34Odc4EtoKJC1prM6Btkfso8lblrDWyDKjl3vudei9o1qorUa41q57f8D8vU1rrVFvKLX/cqFPcPy8HHX3l0gnw
# DATA g0uA7rhVaNCdNDALdNeq12r1+g6gu/6gmQfdhf1Or56B7lrNRqfZMKC7fqtX7Vqgu5Zf8+utGwDdoUmVt9sbHg8v1q1FPtz3I+oF
# DATA 4rAkARcW81ZQcTVeMMuWy/JBK7tlxUmlc2jFEVnw99thrfPAX2hQ9dj3VmXDST2jlsDWJt24VVcjaczyPEJOhS3ouvVbBYpEu1XM
# DATA 2tqcMQOfXv2qbqPB7VALrssUcWg3h3ZzaDeHdnNoN4d2c2g3h3ZzaDeHdnNoN4d2e8nQbjbMTZLNB7ZuC0itj1Nur+x/T77xkiNj
# DATA uRTybDoPR3I/WtSr74fzYYVnknt8cf9VygEcR6X3KCfaDBozixnfvpd7xy35Rj+m3IvMp+9gO96eb4fyiRwmswIpvrMQDD+7cuRM
# DATA E8RkCmiOdLhD1O4Q9bpD1IVjPu44tTtOfdHj1FuEb6/rmLW0AraDodcuq6zmmPVTFPK4CepCXx3PVjUDX729o30laaub3YQdGJkA
# DATA vHoq65vU94xZkGcxjGMWoGsobAP7/mXRCVsseC2q4m8WvpXxFFLMZlhDMeBQteT/OdHVz5v4mgsmwn5zXYTbVoSD3ePLgyoobRwP
# DATA jiZdOSeS6qFMt1d9z3EgVmLoWzFs2xHMR28j7+FN1aIiIxr0/OIe3mQrj4cxBnhhcqIPJL87gMom+hA+hp/yQIe2l5JZMiuxT5Na
# DATA 6Qhe/9HSg5ImKlkMXp4YReKtFzqX1Do+N07NUIXYpyAoQJg5Qx1gbwqjR4Wkj4Mzf4JrcpTOse7OUyqWYBqzRWyJAOA0OCsw8jJq
# DATA HyfJPFm7ObTFAGCyofdLp+NId0Tv0ezlGDOkIQMwuH33sDtYJQjRzvqa8wENL87BYgeJdZbsdkvW2a0vuN16USjsU5cH4gVzayF4
# DATA 1egb5SQBmfqTsui24h90+RgpTJGtDNWnrir0nChwXAc2dUUB6arJqWvUpNbDU3dTQizUP2S1TVNgEek3EqRVDeus2p4pSPOeHj0R
# DATA WqQCp9L8VLbFIsyz+sucpEvoYaPEYqzsM1Qw+pBGylBCYFKT8gaKQie/wzcYo6Qowc1x/ojFXiXKEWWxjvG7ZqIW8xyQoip6RvM4
# DATA KbEyO8dGq7LnLDSteG/jA9ggRVBkBeAIxpZof4iFue2xvgfoioo1b1OK+jrib2uJqz7NbhEbSgLnXomnfCVvic2youqEHmM+PYqg
# DATA YlXxLKN6ysqiY49BBYr6sim6+oWrMX6JBGzsPslZms7SXGdp5sYp5zF1HtPzDNSnL0wpMUiVsmIynY5ZpY4bRCZPORpJU1krklhR
# DATA 9bwkzoqSDEbQnUMzwvo0U8HYs+LJ6p1qV7yMeDEK2DtsJSh1R2mTarmRw0TPN2PsJlzA4QgbGEQg20HBdoGCicVlm1ab7jR+bqa7
# DATA 6C+b79cqnZyr6vPmu7WMZ978ePYxYln+XZDj4h/4zc0oF10YgnL54SSizmTGrsUyjixqyxDrG37DO7JXMoJ6lS4oN+InkSKQ0RQE
# DATA W+VGyxLZ7dj726V6McDXOcZLhIw9JCnWPORUR8o9BIytkzAdipaqttDp0miUXgUH50by7+OTKedfn8apWT73atV87tXbVu7d44Ua
# DATA JJv7WpVJUCwF0HnOcpQijSl3iV94FAFfhM26njqEK0KlV5BbuTZ48QxrbM4wq0FLnn2f+lSK3TsJT2VnMoHJ8i0o1Lpaq2Hl2xym
# DATA FC+TseEUTxZzDDkQLR3lJ1Y8YjCsh2oeza4UBc9Mwo6xo3H0DORd8wJ59yaqQCKyEtn6YC77CtWuFlQL2VfiqTSbqEdSFCnNU0Up
# DATA FcQ+aY3Yj95PwhNs5dVLA6w3my0NPEme2X34BbPs/c35lY0GCuE3vR9q61pn0jvMqRBuBNB9Qi88JpvDmOlk4d6nhjdSaKc+qw6P
# DATA p30m+XlDrAN7H4lQMDOtcMUsn5hVmZQGesp11uRFi76KbLMHswvXtGBzxmUDo2SccQzkDTSdh/dwVXldJp7fphrW13kVerUm7xmi
# DATA ioptgexCoOmScsSI7cYYea5rU+9oESu+F3NjlfeGzUbecv6sIrxeFIdEhvEaxHNIzNocr//39PHZL06/Of0KjK3H3unvT393+vj0
# DATA X06/YvTWV6vArv9JP/329Fswts7+G27xBMl1+qfTP9BPX5/9/OzXJYRDYVJY39Bv/+ad/Qo/lemOx/T7L/hNj0+/oTd/dfYF48GA
# DATA 7FIEsF/Q13+jAOknx+x6HlwqGdQPXebY5gFJH5LG8IFSk9S4wGTRm7P6vXQolGHRXOCLx5j+xWNxQUq7hQt1gNPn4ABAoYSfAoeR
# DATA N6Lyds+e0sifhqOtGK+3sTLeD5cmpo7jZftaVAdx0yCvNaVyfSQvVQuzJaN7qlqOYopnsizeL7VR3/xurpJeJcwLLkMVE9HCl535
# DATA kY6XA3rtVnRXzvS6F2Wgg4wFkfz/7L1rkxvHme85r/UpynY4utsEQBTuINXUoajrjC48JGXtrKRlFIBCo0QABaGAbrZlRUjWzJmZ
# DATA GMfxxu5EbMTE2Z3YOC/2zb7g2NaxLFvyi/0C6K8wn2Sf//NkZmXh1ugrm2TKJgkUqrLynk8+mfn/AZKquyxD5eCS8xL0NtgLJDLC
# DATA DFUwp4jh+TnE14L3VtTRs2Pq3WR6Lc4pldIFstfxlXG1PbPYyp4W2uv4VDi0lzMHzt8c0LSv01kBL8Rqy2VZABdhAGw0/p9w+L+c
# DATA 0V8q5kIuWNCvK9aoLoIDtpB8QE2xNpQw5319ynJcA6F6xUmYT+fbE7U1grdAsEhIFIzNm3RQnHJZcEJxKtfBRmSwB+zrhT8IG3AS
# DATA uN7CcdDPKUuOBrSoM0XxhR0uRhhrY6ohvIbcSTFPHGFtCpgdIzAPKFBxecA5RW0crplomKcsZhC7R9bFJBqG2lHFy2cIHcvQMFty
# DATA YrPQi8UOMSAoRwlzlDBHCbs4StiGQ85Gc6BNTefLnQacZhZwHpMARwpzpDBHCnOkMEcKc6QwRwpzpDBHCnOkMEcKc6QwRwpzpDBH
# DATA CnOkMEcKc6QwRwpzpDBHCnOkMEcKc6QwRwpzpDBHCnOksCtDCqu0yh3++VSksHq32m09Q6SwhaXnjVBhdr74Va/sN3rVWnOONlWj
# DATA 3rERLqNNlRuSQ1xGUgYVVqQUUpbvZ5R65suu5NuFV8vkv3lnJvRq07/A0Ju1NPBKMxO4pCoN3C/XbAhYJvBmt9FqdecDr1Wb5x56
# DATA BvRWERabQMr8Wgp6qzYyAYTVIGiUF5oFPe75fmO/Uu2XGp5fP4ZAtrpO1E8BIOPGpgFk0m4zALJq0KxtACDLXAGArNppd4spgKzW
# DATA roaNogGQtbvtUie0AGTVSrvZvHAAmW6ga+FTBb+qKWSZ+83oqBcIqpvQxrJBaN5Y2o/rnFpwZFqPtrAos+SZTZcFCjVlgZRsx0Op
# DATA sGRN2GeDKPPmjEdBLAM8x/MX403yq2QnwKRa4pEsGY+kZMr8MsuShb7qwgtKN/Vci3pvP7VL5qLfYHtuGRet2WxmaWhYZV5NKcuU
# DATA W26uLNZYO9kb53wPxn3oMGQOQ+YwZA5D5jBkDkPmMGQOQ+YwZA5D5jBkDkP2gmHIUBcolE4/zIW8TNTZLebY6c6fRmR2h8nuR5/k
# DATA 4FDdD3fZgs2ho72Ln3ZRJW+aCs2ny2Adjbd3Po+62/LQzuc6aGqhMEGCYTssDMlC3cmrV920g7/Jqs764Ma2RG/nJrqCj7cepMfY
# DATA OoIT+8Ka42AfoX6/lCKOfax5L9JPT1FSWcmDJsbjbdVbQZ9Y0k8JGHau7Y7U7v3kZzDsblL6EPjL9NvO5/z07ugmn8mgONGPP+Jr
# DATA FI+lqckk2GT9TZPhN6XWYULPjT6tYZTnbyh9Z8p7hYTTJ3+M8rP3AIeksucvxxR9JnhQfkSxZJ/Y8je/WP06Jr21w6i/vU1JzSPN
# DATA O9fZtAXkTWUJxYSSbOoFNSROfYHduDufpxXGuixxt++jjLO5eGkNUrFErkoOqbFg5/M0w1B0KM6IsjF6WZHzWNIN6YyuXdM3F0ZT
# DATA Mk0+VzG/IXfilB3dl+OI0MT6Q5y6+48v/0WdaQQ2L7rm71AXQ5FYCD7v76wJG8cj7bDv4bgkL38shv5FWhe+UHWEJ5O6TS5WZfXA
# DATA zUztvyn1bBczWF31rBtypWox26LG06FICQuhj6sDtzK68Mo6Azdt8+qpMc6QHvcUl6/dXVg1P82BuX5mXZO4B5XVtD2oRCEqOklm
# DATA DrgkWnwGJerTfMj0qboGmsdkrNjJRJqCPYiGNF1cFihW0uihcC6THDPG6UycUmfC6Us8//oSJyXJXAXdCV5Zyfjr1+Nk3sUheBA5
# DATA IL6qD04He3jVJB7EY5qZrWXKXEXRimfnCPdFkGYWNTbOGzWzTMTklKwZL7NEJFWaV9hu+UUtDSyYTSMnRi9Tt0DAU+pJKvJhC70/
# DATA IqssJ64n0bJH5I3lLat58QizSMD1hPXQm44nLPUVqfeOaOQfin5CrKQ+jIj9GqGP45RHn6Mj+pmG40woZ0JtaELN9a9OtMuJdlnD
# DATA 70rj6yqIeb06jcDUyspWGSmvN0UXym5KGHlGYYyGdtCLMyOUIAT0AFbwbkPEBkXHmjqBzIUVfCx8RM0x6EddKN5AdBvOB5GQGoZh
# DATA R2PGTspPMRFVwAclpw1p9dwSJS0HT9kEnjKIpehY7159XgdEGbMbTSTw5fPqu7HbR7jZd/jT6ju1uaP4Qvz5WUCn2Ll3QpX8BgzH
# DATA 1Tr5aVlkWBbs1dPi+DwrSkc2jF/jeLrXSxvDpwx7ZwkPjUuaDsl4ZC2qdMM02vN+HLG2VZvNQ0+foIfVOGWxuRHL98LYpDjshZPz
# DATA oAycIf+qJ8u/18LkkcfOdgstAG1cBXcy6WXJOHGFJ8wztE2Hg6D/iPJKywdyeLht2gemm1GNXjjkMmDxNpyC8DrTsRbXpUHqfJgW
# DATA aTM8KZyhtD7f0lYt+fYqjfGy74+ZOtPI1D5lW1GdC8OVQoZYPRqCZSF5ydJ0spiQKHpXmEwK3t8wECNs94bRZ9PQKChSJaUJHVgJ
# DATA kx6mHb2AayLydaIq7jnkZtpNnTQvj6mDuteTnPyQ6g6rIGqpZoMhNZlEaeQqxBaqQo0aJDxZuO1HkIKcM2VV7gUsu6iQf/1QTTI5
# DATA 25WGnBH17maH4afVgmsna8GvBn22I9RUIbRZNDAOOEOS6QgTMEpgMG4dqrlBW3QWZadzweOVGuQuy5GPFduNcq0bhhBRxFSLLIow
# DATA GYXtiImwon45PmQ9QzMJH4YH55GD9th30gpYXJ+F6VCqYCuoXGNzUVNwado14K4Nnb0i9ZhpWDsAlYcy6oAMbJjq2EHh9cgiRP1C
# DATA lrEKKAsfUqWGDuQ+toqpPTZXFqryHLk20iCcX8P5NTb0a2RrmnNrOLfGKdeEVrpALkyjXFXZDP0VpjhVc+PdeOqsjHXeDWYyruTY
# DATA 80ZvXubA7m91clFfM5Ne3tVgj5zmip71ci6l5yOxM4S+xd2umAZBR+yCjEOCd7XQz2wjmV5nW21P2VF+Ed3Ch7yhH6+QSKmnTc+o
# DATA v5t5flmOb2IYGJNxT8YLn7nDxUHwWO4oyjm5cMRH81b7TniTDKfEKtONo6qeNlHV301US8dG1W9sHFXZ9oPI8qfj4qZvT2Nnrpj4
# DATA VZZFz7eiV1oTO7UqaPxZci6Ap3/g7V3nfYoDMrHlRjY/xoNbL4u0QpqFOBZi18H0UqbOjWhwn8hx3OsSRFqRjW/Gah/m0goHjphE
# DATA NBnsWKZ2RuH/b8k2besJKk3MuxglDUhHpgwHAQ3vgO2M6FEy0DADU1SgdBargZSKTqgmW0JJNXt/LaQlhuS4n2eYJe/Yord0wMOM
# DATA hSYKL0rO60S/+EWEIYXdK8NpAkH+5JBs33iQpF5UO2a9sD86ZuF4rlTTxWPbr5ouA0v+y54tevwuPqQlfqrAZCuXNMpwYlUfsWG5
# DATA xF4Mq9xiHU7HZBOTSWfTDv8bwwu/AW0wyyA8+jX+XqQd/uvsCfMI/zT7YfY77+jvjr6efT/77ui/0JM/0CfFLWTGIYiFEjiH7DEQ
# DATA 8Qkwikdf0g2/Pfoneug73PbD7PcUjn7yd7MfgEv8ljGIFKRjHj4LMwxTvdKJBVd4EE+Qo/RMTvkrucPRSAwWTjJ0Z4kwWUR3qRSF
# DATA RgDDyhA8qCfVRs8oCts0G18HN7yntzHQAMBoNYc2tCYTusAuG264UCoXhzZUdUTfBs6GJu7wLwv3Y/uK1eHej7tqT8u5ow05Ahmw
# DATA YZRwZXdYw82K7dyxhq8/HvXRywTaGTKIO9N+APJ6PGHNnoL3Ifp+7rvSfV68+IWN8fSs2f9EcZgOuKdMZBsUXCjxJNBrWcFQ0DEL
# DATA QMPjq+Bqq2W+ZT0tnOHxaXA4QzfSn2Gk19zC0wzwL4an8NIG9/Mf2zca2k84sl/OwC7Vci4PLGbh02o5FwEnnEslVgBAAlKcv6ht
# DATA JVafc5xPUCAuTQWVA21Nb6JOUDy8+Vq2FWuJblhJQ/aKzufbhkRC42VNY5dM4javOPJ4rFFxzI/jWtKhufYwMdEPp+PYCwaMf+Mh
# DATA PySzIWpHWBrP2AQZCyB8jIPFCLwTwhuldlSrtUKyHqg43w2DBBFi2649gStGjET26gilTtbWVVG3podSvxyt0NEKHa3womiFGw41
# DATA G01tNrWML9PGP42Jfx4WvmMVOlahYxU6VqFjFTpWoWMVOlahYxU6VqFjFTpWoWMVOlahYxU6VqFjFTpWoWMVOlahYxU6VqFjFTpW
# DATA oWMVOlahYxU6VuGVYRVW/Uql2j4lqzDsdP2w/gyxCucWnk9MKqz6Xtkv7uebzc/8er5c9+pV+rtXrpY+qzS9klcreeX6frOZyaW2
# DATA 3yq3u/MYOwqrthRjV1kgG8pJPwH4NbMAv2rZnyP4VRppWcuxtZTgFzbCoL0ITrT4gI1qJvhSuZkNvlleGbpJZib0SrG6JvTqqUK3
# DATA S6The5VKfb/SHFDXmq809yvNjXPaX4QR1n2v6td7tWp1LpR2td1qtZeiKE+OHZR2o7GD0gQt7GCtU23UO8diB4Nuq1vLYAc79Hen
# DATA ZGEHO7VqvWqwg612u9KqWNjBUrXSKF84dtBsU4Pw/95G8/U13D6xb70Fu0ib43NvMwOlmnq9GVJ3EwU5id9SgGFVrcSVFmh9WFhc
# DATA eMGc2902GnWBZOfdZO55PuwAryZ/7DDZOt04h6radEKmiJGbDepWMG+oWNjAbGTtzQV6RFfLXsVl3l5ZTMkmrQTfJ/+l/tgz7vXE
# DATA wblszc3nyRqzZW2S2Z5wwEEHHHTAQQccdMBBBxx0wEEHHHTAQQccdMBBBxx8wYCDNt9Nki1eDCGl8VFxRH/nZ43itVIxRzNL9dMB
# DATA F+GOTNk05ut1OSTDB93QyK7xr+DStQcIOPT+v//DaxbxrROGo8LH9N8QtDUK99Zu8ZWPtz5kLXU+R8cLNQiEfpQgCjzloQhLWObw
# DATA DeLitQ5xL9PxglaCEHfMU/jE73rbPsomqfPCZAI/cnjD+49f/b+IzELat8ul4jW5yuKe6BoQpEaZOYSYO9t93Nlud6b7eT/TfVJS
# DATA 2FU46z3nYluPCXsHTcM8UfDeRbW3tV2WwsGe6unwZ+do5EVQwOYPs583A2xREuC0BLCsv1af1X+HqV1SEeQ13dDo2rwG12PgdWL6
# DATA ITngM9p34YRE1WIpoF4QjQve/WjC7ict+C4VUITLpyM5nqwKN3N8P0iljEYQbYy7fBY5Fc2ZU7hZKOdHIUzlwMjtwCa6fKWbp3QK
# DATA 1mpBzhhyxtC8MbTQozrRGyd6c5wZdTXEcO5KfWWiRSc2+ItP45ZRxLlntBuoGUZ7Q0X+UhpqCh85pmGhDXGLLm4WJYkkAH4V7lGN
# DATA x+EN+SzfITo0cEP2be2WJZopG4O/HkB1Bv6xVMnG5sGw70JUOxzuazPcFyUF+iQq6RNuNathX+x2FFlo/rj6Xt6eyz3LA/70LMC7
# DATA rLw4IXfl/hp+ks5VIa7cQaug0hXbSoArDw5iEWuKpxCMCSDHIpCVAVqKlkhEDQ/YCyWyTGIe0ri2Dy/yLyDPMh5k1YtEpYhsvzgd
# DATA 7wIIwlDtCESjvsuGsj5zKo1GzQ6WCzsvCkCbhTexSdIEmhzTUg4YG7CgzBlDD1iC0GfjX5265O5tXHL35IC5WOm66N6BLYKOMGA2
# DATA ABXHnlL/Tpj0FY5YHUexhLLoMBQfS/qI2jcVgUxSb2s+IzyGal8U96b9cKLAAmMVl2QUT85eZJmUXV6Zpb3JCcvs/XW0MtUvSZm9
# DATA DwEi5GMrpgjZgCiWJtLrKFrQbE8YWZS71InjYtwla8TwtLrhgWhO6cFtIpLwuFMWd7ikD5j+xswV0+i49FvT5PDspZVN0zNQXO9t
# DATA XFzvBQC382IG9fUpjyrpiZa+aQzU6+3BH/4oPBRrvxVAQcvrxQNpWJgcDDk01qgbelRQY9DCgMoBr4od8N3oseDjGJqQFua88NvZ
# DATA Cy2bsksrtHQUPmGZPVhdZno8V72iKAfiWlpe4o/APnwMA9SEEmEF9sURw/LIbTVOsDfOu83l22V8F3VCECHDuCeWJ45NeaMpH55j
# DATA 8YQh0C7n0O+lcb/6JVLatETeC5VyHYaPifpJES7lfFCoBxhpTmJtiFBf7PHxLrSAQxEkFDCgajXcv/HMGgHA7OahLEq0kYLSFf27
# DATA c2gziwk5VTFdLmHuTBiTF8HPZgXhHG3O0TbvaLOrlPOxOR/bKRcbV/rkLkhwWqbkMtPDCIjKDRvTuNieItTggshzGU+W3nsCe583
# DATA WWP5qcH7ZngmrH4/BnSWhmK6K+tSSo07DnVW25DDdqC9ZQbcxfMCtWtvuz04FnAnAaSAO/XdAtwtxcb5clmD44obQ+5kNw/chfgg
# DATA jDGhIEOlmPNqzoGoHki9hzqEBZ9dvcjYL2xr9w6wkMn7i+rF1V4+3+dHHoSP0RN1rKfolzWPVfixt+juQ/uZSnGNm3Alok6bpthN
# DATA S5ba5NmF1Nmuu4MeheJ9SpbnMDws2JLPStdZOgE4hA5iz+eWFowVLE5vWBvRNEmZ7lh1ps6C4oTpFQ/cFLRxx4tDg/sW8dgrd79W
# DATA 1+YXq21nHgMuqcDKpSLXO6uFUx811fBLtSe3na2p0JtWMuwUilZhz5GF/1i6viHFsS9TRVbNHk3HAL3LwnacsH6qJZC9AUTuOTGe
# DATA U4Qc9SJhexx0JxZC7l19LX/097Mfjr46+hUgcrPfLaLj/m0p/o2+fENPfX305dFXuOzRP9/Qxd/y308AjqMr382eHP2DQcJ9O/tG
# DATA KaRD4WsE7VQash0m7sqb+myZB56pM95fB/uB93onkrNYInqv9pXw7Lc7jsJhhzoQ/nYQj/sdY/3D8z0die8UrgRxnfUPma4bw6Ut
# DATA FFF2GqQLFKrnwVPhY2ponbUIuVchoMFaEx7/LTwJx5FLZwSmU7hsjtzyork4mFyPosPkghROzfVVXz8OJncnEEnwiwDK8eYrsh3p
# DATA XxoTxHWF0RwNxgHlNiu6cwfKSZ4FbOYM0bnJvMpMp7RhoyZTA+mgyHLRFYUX+Gh4Q7/L1vbeNKBGMQmpb3stSh7lYP3Q03fufuAl
# DATA o1CRMnD8ndKmVGGmbAPBtTjZgDa3vI6uNnGWtsGrgp1bnhiHnnPWwwVZDxpLd2qj4YVwIV6ewXBB9sJG5sIJrYXLMxakki7LDGMo
# DATA XM2GdhEUOysbAJrDInEnHIFDRaaMGahNDvFsfkW2tOPBYIruGgt4b2MG0WaHBUuKJJQv7dAe8cchOyjE+4cMS9Rmexrpqcj4ejca
# DATA 8ynaJNmYcAeQVqJ8sxomRhmyTxbhWPwc6tcuzZUjPuDAO4LejT+lEc3j5LUpA+PupODd0/GWAwoKFjbvBF6wW+SsgEaQGU0LJpkh
# DATA P6CLA+ngHmVy1BbvMad9KO4a3ssZDpmjgxPyaF0AkakqQbnqmHeOeeeYdxfIvNtw9DrVwa51ZvmlzzTOw6N62nmGA+A5AJ4D4DkA
# DATA ngPgOQCeA+A5AJ4D4DkAngPgOQCeA+A5AJ4D4DkAngPgOQCeA+A5AJ4D4DkAngPgOQCeA+A5AJ4D4DkA3pUB4JX8cqdcOj0Ar/xM
# DATA AfCWrUBvRMGzeHGlFEcnp9HSfK/PKZRWG5nsqlSb9Wo4R1YrlagAKmvIatarm6d+daPUKtXKp391qXbqV5cb9Valc/pXl8unfnWt
# DATA 1CxX6qd/daX41Mq6Un9qZV2tPLWyrvlPrawz7brZuMwMz7Trk736rBmeadcne/VZMzzTrk/26jM3ruJTK+tMu77css6068st60y7
# DATA vtyyttt1qVq7zAy32/UJX33WDLfb9QlffdYMt9v1CV995sZVfGplbbfrSy5ru11fclnb7fqSy9pu12W/cqmmQvPUrz5rhtvt+oSv
# DATA PmuG2+36hK8+c+MqPrWyttv1JZe13a4vuaztdn0pZW27HkpFr1wv9aq14n69+hZ9zTod6q1atdJe+lilUufHyrXFxypwdNRPYo6p
# DATA CYgFl/drmSD9RrlcWoxJtVj1StVqr1QclKtesVcqzuVGqxpWW/WlSPbGqWjq5ZSmLv4ci6beKAZhtZalqfvNsl+qZmjqc3x10NRb
# DATA YbPdTWnq1VKtVmkZmnrQbHWDYkpTr/jVdql44TR1dgbnW7xJ33g6ZbFdY9FTb2tDHNb2M/NAdLMUt2zZTW/UqPMGTWzPZCb64m7H
# DATA Gvys8ho+CLbZtoyatS1jJdDdCnU9a12KSzktq2bZRdcIPpbQCzrxwY0m/Yg/RU+V4hcFetUALrAVS7ClheDW52EaoKe2mur9a7Js
# DATA ZX4dLdl9oNZ6dQ0zywBqL2jq6c7NnSjILm8XV8PW7ZJa4w5fVtfYyc1+dQdVd1B1B1V3UHUHVXdQdQdVd1B1B1V3UHUHVXdQ9RcM
# DATA qp5ajEq7YXvH2HeUau+eaH+kwh83hVjFXTbbyv1DxpWLqEh+EHfCXUFX0EXZZotGnV4TkYk8bJDdUrVaq/JVzPJENi3Z1Wx0nhor
# DATA xLn6DY1SA9IRMbggJhBm221I4NFAwUbSX2rygnjSQchcmPiCas5to5DQUB1uF3O1yg6MIxxU2b7+0cfqvxu7P/kR/h1zMJ9c38tR
# DATA uVqcdi5bbxFOD1WB3c/3g2HU7wc3SrlRf0rT/uRGOQfJuBvVLz7iqPA01sTlE42nvz/d2wsTGRdZgMy7d/vdGwYb3w6j/jbecG0+
# DATA e35W8BtMk38zelWg9a+y/E+qwzsXigQgAjg0yUcQmh8/igQq7xdKOkh0zoolglFBBC+gqSdCh/xCVWegiTeBPN+EzGVdg0RJCJIt
# DATA CkjPmZBqyNLVV9aZU5zBUXeFJfu5mWhAIm1OnpaeTiv5zk2MLHBczWnkQOxDJQBKLrbkDcdYBoIf57ICHU6nzunUnUSnbk7MxSnW
# DATA OcW6JZo/q1kWV0XJzhuN0U5ZQysbJyNldzsr6bY3hTQuhJlWabcpsMUQvNmoHamgMb9jNVYtVsU02nlJuixaa0GOztzXK926i6GJ
# DATA uhYdcfGGa7mpn8u4rRTTUvIVbOCYCfXAAAJ1g2WcPKvoT1igXoJLoOXryZivp7o3IRYLrSmlNgfElmc9yThPKFtRnENo41NSIhjX
# DATA mkPIR/7iLkcnfAyImsh6oacyD9NItUqpj9P9mrKLWG4vVbpVQ6NO/31jSHnakIJiHfA+olRM82GhnqgciljHouD9HCPnwiPt3hS6
# DATA xVp/TJkrBY8nDZmBVvDAAkAVT20uQxVOLQoyLqHQJz03+ljGrESIMIOK6VXmLEGyLkduqy5eckT16txYTG5M4pFiG3BdicesJgf1
# DATA s2Q6wgiNLcfQc6a61g47Vv8/CR4JXAFWIdszmHyNDlWh6sElOAgOU4tKBiCJPXzV3oOQHZk6bgx2DSxTjEHE9pDDdSuarEs2vx9v
# DATA +zSmTGthMAy4ztG8QSf8HXhQPMu216qATIPK6gUKDZVFuyhKWNgaccmxlFzQoS48MmQbJSinEyAydBr+pCcYqaCcZt0woDNIW5kx
# DATA 1Zhqp005lQ3U5/TjQ/b6zkPWRBns+Rc4S0cdZ6A6A/UkBqozR18cc3SlmXnFhZXtBf5FhFk/Y6dKi6G/Jz0ekGCrKAs1fYT1ehQK
# DATA 66rKLz9baqLHAR2srRyCm+MtMrdepg56vqXq42iZTV6N4twmL3XULOjzt2XtZfGYmLT+dgy3lLzxcNjW0VHqS7feXzhlxh58snlW
# DATA CHlbz/IXTtccBExvpNFa2a8qm7Gnlac5f7QxxgbbcvFmZZVpeWDmdUxHli1pGJw02MMe1dMFg/nKGphZc9Ry8M3hK+brwqvTCDV/
# DATA UW9bKsUCsetYwsdQvThHERmHZLoELbK6FeBjrr3j9Ks0BU0A7pVv3R8I8Jty09CQubmxlm+giMj72VkLy4CD+j4K41GfWuiHvO6B
# DATA vEjnH6xmpoiLIpOc0QnPGo6TABVXg96MtTiPlOYoq9LT0VWTP2PsY/agy1Mx02SGgZ0QMuNkLAlmKaqrUqW9JmJ3x2REtifrI3aH
# DATA 1xu8BBb/oY6euigzabbAvQBVifMIOXkwZtXs+GBIUzb6KRpADl1X1qWxuSOTvcXYvIAixY6b7Kz401rx81XO+Zmdn/nMBvzK6cLF
# DATA +ZkNT3yex2GwalcS83UZ/GW98ks/vP54JPt2eBWcTJkwniba13oMzzgNxvR71iUD8G0cB2D2NwYaG6P/Q+4GEbEswFjfkDKWzTRh
# DATA niusVtnxm3Lcr2YQq3V4mebxx9X3otTZbGO//RpG8WLKeC3dpA7fGDGhDPPtN6NXj0VMW8Fk80BfNPGsHFcs1RNwpnnVX0H/KKpy
# DATA AXtCqL1SJqyPtHncwk7rKylv+rjoljeNLW/kSDuwAXUM1HfMxRG7c2zU+KST5YzLdxO7215CFpNeprGjugGT+nWNSuYOYhzymoX2
# DATA TD+7gGqzViAdcD+YDmk+hAWBZJJlVJv0dwCnYbOL1wgsyhB69jHIzEBISy9T8G7j8n5E9o69SMaWUPi4rVYzPFmPUEcduoqaiQ0e
# DATA gQBsDhNsWONZB8/YxIjitQplKI2DSNGbwJIORtJTz5Vn6kBRvWO6iSSTsZZ7xCB5FrnIabFLHs3hmJZwmHiFbR7ExEyrThwKPkrN
# DATA /Dxwog5QySgzGBnanii8jxmFjudkP2+zJguYPU2iNrw8UWwhs2f/7ejr2R+O/hlU69mfjn49+3725Og3HtjZ9MPvZ98e/WaRnv0v
# DATA sx9mf6b7/nH2/dFv6O7ZH+jhv9C9Xx39OufRpx/oyd/Nfjj6FSjaCFpI2l/R39/OvmWO9pf0yL/TLSBp/9Gju8Dr/jUF+y0F+wRP
# DATA z35L0fojP0lB/Jb+/h5Y7qMvHV376k8IqROLB2EeZDlBZGnuFPdVbWqmAOH1eRmYV8vvqhEi0DZtTpBg7JwiM27UDxUvTNGuqPcb
# DATA a6g9s8FSo3UtRfseHqI+KHTo7Mx8L+0eLhuebZXIxRGzVa1KrJkeX+CKmczf3QqDtLt+lb5wZWyFNNafJyqbwmV2daRHMrW1YmFS
# DATA 94KysjcotHMnZd/pxdCpDwAxpzF1qO1XymB2OymiJPcmVG4Le8DF50sWC3VS+2H/JuLa421SZN8ltpcqSKQ31JtTTlL/VlswaWt6
# DATA WuzrYyPvsNduWD/jsK7x1icbzV8Mz+0ljuTnOZBvNI6faBi/lFFcaqJJerrb96k2lYsAVJs0yvbQVcnjzlt5fLicc7KTktKwx1IZ
# DATA waQnaehiI2RPlmxl9Zmm54GQace9w0lvkBaYtRcy0LmhkMUYijchUr8Xeya6At7VzGWOzTD2pNUsh/MWvNv8Iwt0J0ImZkVnWcJS
# DATA vSoCSibxiKytnqLgToIWMkwO2In1kKbKALIpv9pRIvoUOkvbcEY4vrTjSzu+9AXypTcaUjaar2xo+F6O7X4a0/0cLHcHknYgaQeS
# DATA diBpB5J2IGkHknYgaQeSdiBpB5J2IGkHknYgaQeSdiBpB5J2IGkHknYgaQeSdiBpB5J2IGkHknYgaQeSdiDpKwOSrpTKQbV6SpB0
# DATA t9wtdqvPEEjarDhvRI+28wMu1mq1VyuW9svl4lv0/Rfz+RhWm0vwVg3Pb1R61UptvwG8VSP7WNvv1Dv+/GMDv1L1SvRouZj3616p
# DATA TB+8ciNfqXhl+j/9Vs83vErZAzzLz5cbfK2E26teuemVfdyNy0Wv6VUa+ZJvv5V3QmbZVuVONagVl7GtltSNKuJT3/dL84C2Vq3l
# DATA t9rLQqkswPhsSlo5iwyWcC2AVy2tvuUsyTwMqvXWQgxLpdrZY1jyy2kMq+VzjmGzeQ4xbNTSGNZr5xvDcr109hiWuUlcUClXqJGc
# DATA OYaVcuniSrnqN84ew2qxenGlXG365xDDeuOcS/kkID0ZhDRIT8YzC6TXrFT9cjML0pvH5vGVYB6k1+00w2oK0qsF1bDeMCC9dr3V
# DATA oTm6Aek1yTouNy4cpMfbP/PrrPtCeY5P94X10CKLLuMS8hvZWY/OBLax4LKlvMemx+18qRPu7WRCniP0vRnSuB4FOYn7vPO7zK5v
# DATA WfJmON/8+r0KmSdrm66pFbT5zv7cspV0BOPpjUcZy904FnDEQPvCsTEsf8IloMoyBzT74azwlBdsEc+nalO2NFAYlleijuWV5duh
# DATA Fl5RQKzJZrVm+WSi6sZglzBZxdV2czV0Ly3hnF0ma2YRi7VNJdeqRsrZvb5weCqAWr9yGpUW1Mnmow4C6CCADgLoIIAOAugggA4C
# DATA 6CCADgLoIIAOAugggC8YBBB1QU0Ud9k6zQU49JmDhO84xzJsxZuSH3w6bFdqS9T5X3bxYx615SYHIuIRu2p4U18pbh8Vc6VcJVej
# DATA PjLqzveQ6radHf24ufsmv85UxO1hLgL/bai7vV31hNXr7dwcrs0lAOT0iJXGT71HRsnHu7ce6zdIT0ZXlJ37WHVn9B/odfYcY4Sj
# DATA Y9s7n2dy8iYfAta2Imfozlyqhru3KEF8/BLGKM/b0fz4HBySUJCTnwrzR0Fzr6QgeDtszmWnoR9vqfN+6CjSWrlLoy5LyMopY6qP
# DATA wsC7J4eOkYQRdbCMuTMJm7DFC+Tej9Tbd8TyX142x6RkEu/t9TMpyUXUzlGLJEkc6Ef4/okpAgVUjHe5VmrbP2lD5xHJ3cntZX56
# DATA kyYRVLFjGrJCyphh+1AKjV9Dbyu+4jeKN8rl4s29wh7dC2Px57jhNhv12zi1kFMByjZ0XN7Rd4ePR/EQgm1B/14wGD2Is88W/cVn
# DATA rxWKNUSIEjKkItreQ2D6i9wNJb1oyCubuJM9UNvyKR5tLwuxTsUkBXhXMpMFEwF33MaHaz4zG+Ou1+Ai5cTrX37auMl1cdeayKCk
# DATA c+UiVuAEAAk3Ssx17Qs1J2FlfI1g1NXh87Tu31RV4wvdBngKPMF2Iy7C23d2D6IhTawKfKqc6+XjyS9/qS4ehK1H0cT+SXqLOzuT
# DATA Ho3T3uvjMdduOZJujdNIH2eR1INf/hLzwdt3KELBQRDR7I+zD/30AOPkksp8wlYUj6xGJP2jNJSbX/Bs384TKSOJc9a8WDy+LqJH
# DATA osAD6UM5xd0KvZCmabptUr9jprJLujo+Hxf1aVqX6fRQZOYxGfJ2rFhSoKoUlgSJNX56xARlPcdZ+4q0eglGfGrmUK3TsnFaNsu0
# DATA bLIHrZ2ojRO12VTUZqUA+UWJ3byOdRceXaE2MQxt2RYtfPP0BNQuQ2VcTAG6/AAfvG0UR3J9EA2nk/A4HWv9rOmczAUjuaxUw+cl
# DATA oWVviNKELq2TsNbHfCnafFwXivGH6LI4v2MWzqDS4QW0nqw0cXFSAHJ/NmPMepKVE+ZHNkt5yVryhqdARb4zmxHag5Nmhbk1TTo/
# DATA 6M+pW69/l7/5u/xsNuPB0oneVdr8XaXMu/jB8oneVd78XeXMu/jByoneVdn8XZUFqfVb1RO9q7r5u6qZd/GDtRO9q7b5u2qZd/GD
# DATA 9RO9q775u+oL+u+3GuZdWl/FtOGV6ur29PU5EFPXQ4UgXbQSkTXaUN/3SNBKODpDUznpwGSExOwB2GSepA8gtTTOdHkSgp/zyjmv
# DATA ysNRHRStcMhCqh52EHDQAhQeGBKYFTEaqJb7Tz30rwwzsGS/jLc9VZWiYQrzBq0IhkEQYYrVeHI9sA2kzJ99MSEHbXVTp/VTJzdT
# DATA ej5nSicFsT51WVDe3JXu87oIhKclv3nO3E5bvHQprHMlTpY1BPnkoWmpwkWBzPgarOwVEEd9RsQCN5Q399Kdg9q4Eq+lni/LiR3K
# DATA HZpMQ0UTKknG0LqtFFqDMYtcwTFKxhCeJrOK7Cvmn/Lai4i1jmQaz1u7oMOIeTrvasrhAVVQqXIjT+ipkKI+vWMfOxGFCrQHNhnL
# DATA T9LLmZEDXT4thn7yXITZx5qRc9qxlymZ/nQspUy1dMaSM5aWGUuZrsq5mV94N/NKI+vpa6rrmk/VOWBZ6UN4AIZ0H29GSjXWR2M0
# DATA TcgAzzWyvSnNj9nVPA6VBvaCvDc1F6MAbimDx2qKz3VozrGcsRoWRdTNfTSu6mbMIxKVrtFXxrAZd7tesB9HHV79HMZRwi7xsdbU
# DATA lu4gBY+nCdOKbgXvPg3RXpdCExH1hNdJ5SgxBt++xCXh/YsI5NBogVPPMm0l1OinEzHcWEYOzO+OJsIhxgXvXaWz7Q2i9jge9dgB
# DATA o/BxYdBmtzyepxyAbjW6r+We+NTdE7CtMVRq8DpT7ocTMSOSVPq5H2MjywQ0X9mANwoYamh1exqgV/BuIzMp6Gg0UuBtBMEuuZse
# DATA FrZxldHbgdxll7mHMxLoi4fIHY1+l3RzqrwDehuvjK9J3nsB7BrhFu/FRnUeV9ncopKAWSwFrLHzVOpSySfxIB6P4wOl7y3Vn1fJ
# DATA ddFw1fckE4fY1xlP29CAYQy6+K7SQ7xp2oThbqDpVFQY+BRleV163mB5fvaMYYFnAZDTJ4uOpyAhrEWxQJUifIxBasJDWI9MBtuw
# DATA pDaJSQObeomYhnR7FyfU0RTMOCjVAThEwQTgRY9Chs+j5lE2DqSQmDxNluUeqnIfJHqKzHSIgRlrSvEomU+k2FPHkYJelXrOK1eI
# DATA j+So5MJ03iOMaPNgk9lIa/W6ee04xjC30qu8zomcXSgxpbAm81K/Mr/yjK/15bX0izQr0/jO9zW8XCKNJmVhCbOAG9H5vo0XTO5x
# DATA yZrKOkGnY3XCaCnn+1ZeOsG+79UNM/vC69P+GX3xz+/sJ0Vc0ts6cTxObL7lv81+OPp7ACmP/pm5k18x4fLLo9/M/geIkrNvZ98s
# DATA Ai7/jQmWwFN+6c2+wz8Ms/xu9u3R33uMvvzy6B/pz9dCuFQB04sYa/k9Bf7N7M+aXslgTLrtO1Auvzn6J/rtjw5hefXnbfdlpjWO
# DATA YSSxKYxFo3i615swI0dkptXw2o8mUNeQU8RmIjYdatuFTCmMegHDW2XAZwsmkZkbMCgwCwM+g7qWX3mfd1xQXxj1vU/JYmQjypEs
# DATA 0zmc7gUuG2O5tGAuDmjJ9TKx5o+6mgryKHszKqu59a6quRjezpNmScYqCymoNUzZa0JNYuRIlhuU1rmDLG+rrVV9ah6H+YOg/ygl
# DATA NZFZDd4O8D8qWbB12wGOG9EoO4Y8m8LrBB2MEAYaNQxDMvKxAE/18pDnBoqChPPzowWS5TE1b7VZsqw5PS2i5TGJcDxLN8afZYzX
# DATA MMvTDu0vhGv20ob1ixnVNxrUTzKmX8KQLvVySQ6YAf0ptp+LIFwuSapH81D6xOy5QC2TSnIRyxyvcwbI9qiNcRYp5uQuizJvfFYP
# DATA j2MBBUrf1MK6Occ34LgNM6i9TeCWGUc3oqSSYbQ/2d2NrX7eAc2xsQYsygeJUAG9D5LUhJKRnyw37PLuUswiGAKCJoyGvLZkaJew
# DATA diJ5gfIMo9B4Ieu2hYZUvtVOSGPkICKz4aAXciwCj00T3mDXDR3t0tEuHe3yAmmXmwwxG01pNrKJL9u8P411f2bj3iEvHfLSIS8d
# DATA 8tIhLx3y0iEvHfLSIS8d8tIhLx3y0iEvHfLSIS8d8tIhLx3y0iEvHfLSIS8d8tIhLx3y0iEvHfLSIS8d8vLKIC9LlUpQrZ0WedkI
# DATA m63uM4S8XLLyfFL4ZaXkVWo1j/LN88vFvl+sen69+E6l3vDqjX6pUfLKjTmuJd3bWsRhDvxm2StRRlf9fIP+bnrNWr5Szft+vkTh
# DATA V3/xbsWnsBvVfq2c94t1r1H3/FI9X6VbKvkyvb6ZL1Xz5fpcmVTDequzyAcsU7Trn/nVYr5a9EoN3ytOKuWGV9yvN96qlLNh1NqN
# DATA Tr20GEaj4lUrxc/ypWI936BIlSp5n/KCYlRFTPON+jFkTRO5BY6e35DXtaMxZkttLv4aR8Jrc9H6UnPHAirMxLdTbVQqlVPQ8rj+
# DATA alqeNAWLlteqVcOyvwEtr9YJM7S8sN6pNlspLa/arcG2NrS8cqvSKKW0vEa94vvhhdPyuNrn1xsG7N2f801TUeHs5RdWANo2yLDT
# DATA JNGLODeVr4v+P/yhFn7zuDWE5cbOKvibFcvjKXw2ZE8ePBlkr7II2UuDOQFkTzsgV+aRndMqQxXGTtU/22NUYjuNjQEziK3YRqDH
# DATA brXAVVzNvkvzNWdn1Rpz4picMEQ7B59z8DkHn3PwOQefc/A5B59z8DkHn3PwOQefc/C5Fwg+x2nDaYS8tnkoja+sG9AYQSQ5xHJD
# DATA S/tTz9DH0Bv0d29t9xf4TirFO7oje4WCefyJTGs+8vBh51o/W8m45u8UPo2jIQXwMf0HPtRNY15+vKWPnadxKUweI18/3npt4US6
# DATA CuAaPmtS1B2zQ0GHqsFPmq3kFMLdweo1B6vdgeoX5ED1SfXCn+5Ba/ZLpq60RRxRP6OFuRfHHZwt9thPaI7ZMkkCgazR2X7a57Of
# DATA hTOK/Pc5a7UvO0h+3qrty8/lL9Vv3+CYfOqnNfrhoQjUobS17KSqHEZj5kFIUUjiQQghGD5aK1WNT8Ar9xsTWUQ3MHu+PD05noMM
# DATA MtmaaWPnOSP0TOEBjrtdOKb1gWbRPUTgUtX4FfOHz08iIr5QTeRAbpBaJ09HrOZpnGY1zzuDyhlUS9To0grlBGucYM1p7aiV9trF
# DATA CNlwn66bAVlSol3BGhi9eBLvjYNRzxIVf2q6aecAsKRx+TUlQ2ONXifULBZjAIGco2CxGvv1YD4IRpw51pi/TPn2XFSLP2R5b+kb
# DATA qTZCIQU93wUIF78BW51fNPTCx5SPXjI8d/lgFi1+e5hM+8FE1MsPVfIOkNARdeJdj/q7fv8iZIunrKk00dyZKWuAz7WG831vVZSn
# DATA IfHd8USEXo9zNPyd77uY/ng3HCcsxYSVKubbiywMs43yQUQG/HREDTI8ZzXqetqJzlnQVJwBeLDCABGD+5wloudYk+m0TILMOibp
# DATA Ia0V5A0OjfkhvY3BUaYASFtR3SwHpYrymBzY9Uc1ocNUfUoGNDlxlKyQlmoDsKh1pSxdKqgCsbiUdx8C3+HQY/DKsE0FpeWnuop6
# DATA QHmfMwpZseqdtaQpFp4OtVYSz4jG01YLIvlcLswkRjWJ+4wvlnFANI7GUwh5eTrTjI6Xcm+G8gKz2B0o3dTNUI/Pz/TDMijcBMRN
# DATA QBYmIFkL001B3BQkOwVZObF42lqaitfBTIteMGLYcIAZhi2OnYRKd09LQc6JRTJqR6tDKvRRKJMZS+dxYgtAYqzsH4CfNBVcyLzE
# DATA o7TYKTVl6ruoFPbDJUqPm6ptcmpHt97gpc003q3DdHbE3OXWNOp3jBafigw7GhfdxurwqAWg1+htWe1nYBU+KQtLWUD6xxSeba6w
# DATA ikCPWTHcs8nirOxeoaHbSkoWAq7ea7YQwCpVn1+WjRHq5dYdpme1n3o55h42NfywBo8xlpqNuo9ty1g5cudvpwmqOszwJn9afWe7
# DATA Hw1aHFF8WH0fdcwxNmXRna/Lx/Te65K2W3OYcm1rymq8bWpiRFljaGZKF5uBpdmrM9Kp5RyMO2Z6ypsfZKKq8jGbD3NgLt5JbboD
# DATA 2VkgE9sp317xHg1MMubjbTIVypHlW/ciZjV1QoYJUWsti5dgECeT/qGCX+InWIlGip3XaoTXFQ0nMgSGIoeJXZJJL1Z6ooFAz7V4
# DATA LAPFh0ZqllouT4u1e1tJYXqwzJR1qA5qXW4G1k6QgR/SnLjPvvto3KbpYpqFmKNSxwAUl93RqVkOPCXULXyqtuhQT3aHVwnYNua9
# DATA lTDbB3ELj1DvF0qdpqJ4lMiimaKAcVmcR3ZZreSE+dVcm1+myUmGvQ/JT2oXe6HJKngT+J5sHhkEl2RkwfuQxsycxyp5ERlhh8r/
# DATA pCBi1J0LJU52q4g7THPmadhgjFvYOY+sMh3PCTOqvjajVC8m2fQW/DhizkdDq1bxq6lCHFAsE3bEBOO+Wj3Vvhk4EbANLoBWrax0
# DATA 8TQbP8P7t3eY+gtDLAFiT76QcwEc4z6P2yEkdRldwTc91TZZPUGbfAcgOvRp1O7ylOi8QK5MbbMvU3MTap3KSGvlLQySQyzuaSIc
# DATA PUI2v0gPc36KLZIA42XNyJ9mBfNLm9ewd2IqYhoj++EhuwnSOtanX1ILR3l3xeFHs1tqguyJS401ZAj18Oyw0ouoalFUrC2oA+NE
# DATA TqzqKFkr4oICjXActZfmW3Yglr119kBsrkg23Hov1rvgtPI0m2BqdxqcIqokFSVa53fhOIbY8+KASFlio3ACNK+NEvvvAhLzZn+Y
# DATA PfEY6wX615+P/svsyezPs28XMWL/z+yb2Xf52Z8AADv6FQBkfwEu7Ogruv772ff092/p7x9mv5v94B19LaEj6G8BHXsy+9PRr2ff
# DATA HX1N//4GbwKLjN5MYTyhEJ5oMNmfZ08cTewZoEAPZeUH+3jaSqU+pUCPwnjE/EYGrPPQTm1PDMRODOVz9jZioLFc0koMl+9CH50K
# DATA q/MbqAeJREKencdrqWJvwlxidvvw0OHEbB+K6ggumyaWLZCLxYhFQ2sN93VdS/Uviyyx4QSHAE0fi68y0oXj8+SJBRNBFPSChIZT
# DATA WLBk6cbdrsOJbVpq584UuxP021h1DGUB7DAFVAcD3mnPSyB9XifxuphKeMyFY7k/s8oBku5gEPLkF2MJryNGvwiZvuF1onCyBCN2
# DATA bKVbbZ1k2tLTY4gdmwLHEXOj+3mM7ponduJB/YVYFLmsAf2cx/ONF0NONJpf0mAuNdLOg3S71dNvOheBErPTKo5htYOjF9NzWHzI
# DATA JhQpMLHUhYVFojVJfxsM9v4oEaoSJ20SJI/UXhVEIBri5BiO8aks2QwlBoCRDNX74HUpWFMnJTtJtZFhva1tAsCnYmy0g02Ata2I
# DATA DIQldsEUugvRZJk9oKwBBh/BDsDqVfKIAjPxiOAc59pE9auPXdrYQzadjCMps3jYDsfDxHHEHEfMccQumCO20Uiz4QmMDY3jSzPy
# DATA T+d7PAcT39HEHE3M0cQcTczRxBxNzNHEHE3M0cQcTczRxBxNzNHEHE3M0cQcTczRxBxNzNHEHE3M0cQcTczRxBxNzNHEHE3M0cQc
# DATA Tezq0MTa1dIi6WpTmli3WwkbzxBNzF52PilGzK+WvXKz/lm+XMz7lD/1ct6v1vr5CrBa/me+X85XPb9S8vxiyauX8nUPd+EOvwEM
# DATA WDbrOt1ms95dIIwB8FUpNr0SvaNS9yrNfJMulLxGDUFWvSowXp6PsJt4XbmZDbZaa3Qa3SVgrnLRAnOVmlUD5vKL2frQqtQr4ZIA
# DATA qhUrgLJF9mosVonKMjJYqX7S5618KZfrXpnyoVT1Gnn6y/cHpYpPeeQhc4ucxasTYpci3VmpVnvVemOOdGYeWCCd1U7BKeOWYThl
# DATA 3MgsThnVo3o92IBTFnTLGU5Zt9Spt2sWp6xZ69ZTTlmn0a60KimnrNSolWv1C+eUjcLJsZQyjC/6vg0wX5ajrMxuskKDl8cwpO0s
# DATA ksBMyBpzlpnpVqo/9ar0p1Rlp2MGzSU5KiGoCG/mVFOpMo61kpnuzr29VGFfILvx5mwb8TytQXjpdOUy8VszhGdu0y4wh+xyyC6H
# DATA 7HLILofscsguh+xyyC6H7HLILofscsiuFwzZpSwOi8PVCQ6T3XeDSa/Q7cc0sYHZ9/EWDmNR6n8Gk+a6usbno3BRvtI0C4YqtRq2
# DATA Pj/euj2iCd5juCjD/iHlxjUEfY1ypTsVuTA+Hta1dK7UWSteRQIpC0gtfZgrUIezoEGGIOXYTcCHtHFAxZzBEr0/R9lyx45PeuzY
# DATA HTd+Xo8bnwavdQWOIbP7Tvu71lO2RMDKxHvpUeUlfK2rcnj5mTrDdxHArexx63Mmbc1VhtMitixHanqIXOV0igWBPKMIyCvVFc6u
# DATA XvnWGzzBZ105rUPH1QdCoUOlNycHYU31OQjoiVZ8gNPO4d60D/k+LTs3gJxo3IUafmc65goajAda+l6died36wjcJts6IuOXt83q
# DATA KGhKGGVPF4ukLdbinMBP5PHmFLFMsNTa57RBz47bAk5UtkK8uEM22XTcMsKTL8hRTysMZ1c5u2qNWJtduZyui9N1OalBtQa3dTF6
# DATA L38zjA/Q/YviQCvYE401SG6ogc2/fDmxc6Br8QqE2gGir2W04XmiT1c/GEJvIVQyLMYt5m0/2tuZIwENeR0oBe2oIEw3pb9ncEiU
# DATA aOqSoScziFjetlhAn009i2zJEeMIeznTH1fI2YsfAkAfW7BlhC2uNNhvHxtf/Xzar+oLKYSrUVwWZzvG2K5jR3lNhNlTwpQmuKtT
# DATA HRtk1DFxVY+aqOrvGVzY2nj6a2I5R1BS60torcrpImrkXNUtShIq1a2XZa+piqdaY7S1fNNL0rtE+5ICGn8Vs/W6BHE2CpTFbLLa
# DATA ty18pPTpFeIlQLM3+oCvw/VkN2Bu0KyVEj6ORMWFhzv0ONoF9dmUeiFolSfTvb2QPdAARvDKhOog4jEwFoAqsao0RmEOdAhARV/T
# DATA uISBxr5x1e4goEKm/JT98VQ00IOBQnCwZxixUKCCcZrISN6JuiydMhH9IVZ29tRW3tDER+ToIU3E0ViiTpRKErGsMjyNiIwXjKjO
# DATA YYDblO30nBi7mRHMmbvO3F1p7i6YNs7idRbvahP2iigc3mH1PWgWdzHIREOWMVvOd9J82VQKcBwOIkZ05Fap7r0hTMGF4YaFzfam
# DATA UQc4w3RgpNCovXamABDy8DZvAmehCQsCh+Y+GtcN01T7nnio/4A5ARjPxjENHcFEj7lshw+ogU9hQik7INgbhxpfuThkKv1DCqlD
# DATA Q7VJDlxVCwMnSwNCXIY9RyFrwnnBBBWaInzTprZrMmT4mLdH4R0RoAaU6ytmBCLxFu/z/ibF4NT83JFmeGEjp4BCHofjdoT9jhkI
# DATA qmQ4FwyL9llChcpLVvDeBGeLu1H2pjG0qwebi+9igAmIlXDXvRNOuJ/lZMC0CSZz/jYcXDOR9fhwA9gn69J4W8tRmv5eJ/JDzNo0
# DATA e0f1/VCZzInmngYT4RGsP1JB95Mc0zESQ+3URpeYSe8hMPSUhzDB1EZLHlnGPCS1YGmHnagdSAkqfCaycqGmW5iz8DGNef3Ddal8
# DATA j48UG/OL8SU6nbd5p6c6JDId5+BJZoXxgS5+nj4qUk4E+IkyX4dQ4lPinxYjjZOUVaosePfD8BFTQuCWZZ4H8pJvVdVCK1Zm+DLs
# DATA PxVuCNQW4SDWjuIg4UltsDeMkyhZIHOwIXaczveDmDomzs+0C+JWc2JSNPu09Rh0Lpxoy82tGgPc2+zEvgAy9LuovnofDDXXAFVX
# DATA 9N/1NOUCKNF3Ms5ytFkqb6HLXgAp+p1owrOyMXVbEIIUKKRi1nDPKQKTFwCLvtuXd6KD5NSmjYunWZ0LAEXfpg5It3j0Uh2jr8tF
# DATA Cm/RuHPO7OTnff5mcXHoqUliY3H+FRCc2fezJ0e/mn1/9M+zb7yjL4Gooa/f0OVvj36zSMb5N0bd/DtDbbJ3z/7IlByPfvpq9tvZ
# DATA N0f/pEL5r+Di0LUfjv4eT9CrfkO//Jle+Efv6B8ypB0LpuPQOM8AWZjBbEa7VhhZ8PwC6ZGTbajCBe5yt3UAKPeBsqj2QlYMfgSH
# DATA s+CEJ5qVyJBRHkTBENzrryfgvBMGXX6Lw99k5pjc3i+bfmMVxsWhbyRpabfIdafL87D5WzFymBt5qjfuHU56g/PE3fAmW5r29FDj
# DATA OzwjAHKPt2Lidoe9ObbEzp13g0lu3MIck+uZ9lhjp4iaDnP/0g/GA7U0lU4+o0Rc0Qt7qEU/nW1bmUtQaVEvhmkdmS5wcC/gb9bX
# DATA v9XGR9qOnhb2Zn3MHfHGDdonGLQ12OZkY/WL4Qu+nHH6PIfpjUbpzQfpix+jpfqZRJsB+fLawkWQakx6hJCczCdE779INzGwPdGL
# DATA BxoGY5WJzHRpQMNgF3Q4oUxBN0SKRDGW2/F0LGyKdHzVCZej7PQS5BUHvxm3Rk3xM2NwYJzrevQ243ZCN3am/VBvieQlLHgVvWQU
# DATA tqMwyZn4p+xi5WjtR+J6DamzDbrh5DDjClTpYJwuY6IZBdyWRGUT5AA1DlDjADXnD6g5fuDYaM6xif16Ofb3aczvs1rfDkbjYDQO
# DATA RuNgNA5G42A0DkbjYDQORuNgNA5G42A0DkbjYDQORuNgNA5G42A0DkbjYDQORuNgNA5G42A0DkbjYDQORuNgNFcHRlOuhOXOaWE0
# DATA frf6TMFozHLzSUk05VLDK1eKPcbPlCqeXym/Va6WstnR7jaK1UX+SYUSUK7Uf+6XyvP8k0q1XWks459wKWWDKTebXqlS+s9+s+SV
# DATA SkX6U/ea/md+teE1PL9e8vyqT+8qe6Vm+bOSX8v7ZSpDEHMqeb9Gt+TpG91UoZt8eqDyn0tNerTklSmEcuMzH17kilehe8q1TLoq
# DATA YaNZKy4CYiRCeTLh877fGPgVyhe8qFYEnmcure1mpxm0l6VVoWeoFCMyPxS7plKspuyaSrNoVeCKfDlcUps77bDW7p6CHcMV2bBj
# DATA uE1Y7JhKqR5Uy8eyY1rdTreWYcdQfBrtlsWOKdeaHJCwY6iTaAahxY6pVlvlyoWzY/rUCo6Fx8Bp9EV6q6G8WBwXlbpFxx4790r0
# DATA b+OntrldZ/MhDfJ4JI3Nm+HNdrK3eFksjOuqsGT9lCwsD0uVXk3+ZELzlEVjgDI8ipreP0OukSKeSzGFCcvIq8of4xqVZDdgXNn+
# DATA HN9a41FB1CnDfPqj/tUWJluvPCCupNVsUJbZrMvOsZdmxMqAHNTGQW0c1MZBbRzUxkFtHNTGQW0c1MZBbRzUxkFtXjCojTYItbTP
# DATA 1s4r60Yzht/oXp9PXajHcugDl3atnkqZVal2b0W699plk3jnJtr5x1t3UjUvHFax5FyGlMNK0wXT1yyzxpx8cOeG3blh6+SLOz3s
# DATA Tg8fd3p4pdbkhZwqfhU1F0pzaeDmZPFT1Z84B710aM3hzQdh+IhPOEqbPaXWXDq2nJ/aXBj2lSp3S1ZJKEO0+qBydF+A7Jw+b6zA
# DATA bSMq1c4Y2nMezZHC/uEFaM69PcSh5on0sIlSyoa93E0Fqi9AfO4Bu75UGskEUb051QkaO/JQv+5cgO7cPTlKDB8gmXIqyQYucCHl
# DATA ytpz7+GsdWAE6NDyZISDyULmJfZCTcfhOavPKQ+MkY5PNRkzygDp4VadEHNqljIMXcAk04NYEvWpKLxIwENCde6wPvdGhVRdszM+
# DATA 1BmdohqC/gG4hYOQJeRxCxaqyNDo9wveO1HXNIcccA/9xbaoVFSHiMrY69GP4xALVv1DeZK7l4MgkehoopBSq+U6KCrvaGzw5op2
# DATA NU0qsMS+rwKg1kHRlPrSg29wrE7EQyeTHu3SkLJKMkDnij7uT93kECffeZsBjScsBUAj9bzEz9xIdS/EcUB1ilsmrXKHjDvHy8Y/
# DATA 4yePHXLS2e+p/e4s9ufOYj8pUvIp6gDxYr5ZiF7PkXwjYvlzBUeB6PnQ4728ayCSlywfdOXlNC6CD5mKHJ03HNKWgzotGdLapKCn
# DATA TfdwrMpUB5n4sXCKEp4qzRUkdjVIKardjSA2vjqWh0EDwBY6DW287fWng2gYT2mKaGyiIVXyGCI2o7Dfh7Q7xtCeUlwn+2tY8N5v
# DATA idw+GSbYdA0tpR6ZpApzwDwb/XY7Gm/CQOO7ODE6Fu/BLqIgKHZUeanWWGYXm3x8fiTkbQiHCbTUg4Ql1KWFaI3nASSsx+vez25o
# DATA L/PuN6UFJWReJrwUXfDejZOJtv9EXIjZPzrWN5FB0r7AXoLyDfXXsA0gbE/dCFV1lg2Zj8nzLhJj9QzOVnO2mj0yOGfri+tsXc2c
# DATA fJoSju/yYqWuz0qAjY9eW1BKSOsxHGEf2m3SflLnTY7dCAyYZCeadhwWvLupGCBO4YhKm0H7cBmy0yCw9APZp8m+g27U9hKa7reN
# DATA Z6XFW8lSzUDRXNxQA5JTLI6PtPHLWh9iMgzGY80T4sMleA+8PkuMRHXGcZF2qda5UUn5k/KTKU+W/jEFIpornOPAjoQcjjyt3E9x
# DATA v2+lYCkB0iyeczWRzy/LlgD1cusO01HaT70cc4eZuu+w+owRs9/XS6MR/KGxsubmbye7gVtVfLD6nj02exiZxZ9W39liO401ssdi
# DATA peg7r0uq0nyQ8Vh7C2UF2vbzYWhY4ypcazNans9g3DFOeF7wF3e8ykErB+ZAUrwz2LR+WUrnKjSeck7cNgmYj7Hk5YgNtjsQcYzG
# DATA EDJFvU/NVthreaXJmROJ0TxmZlqDlIaxQdwJ2Y8/gT0Lw09bcIJSsp2JcEAaqc6QhYa0kT3xfkEDbsH2r27oS/XMNjm2NLJJMVmj
# DATA JcwAeMVyNzciesZyus7bsicqnrTynbCE7q8uIV2NpZDuj9gHmy0hasbckYjHHdgXaGX2yP4RN2jgSV1XVr/FDjRrIHheVkFEajWG
# DATA +iimHChd7GBUVsrZy8ZOwdUvmLubFszdYNxnUdmgP9AFcz/uMox1SKMaa6YeYJJHI+hedm5W8G7vxxFmxpT3xq2fs13fXCoj6l8w
# DATA OeuoWSKmh2cuDzvil1Yead97wvL469XloXtxKY+/JoNloSObttvTPqvJYhFQnSRUjUNPVhVLj3opXknAeWwaMgreW9S6DnNUhGSG
# DATA xFFfVI4H3IvFg4HIP5NxMRCWGP0UIQfNevHZCypN0dUvpnubFtO9aas135+9yiLWqjcLh5/Gh2kPpsW4Ct6HEU13O1Pq6PdkKcrI
# DATA J+tVodTCA1Ob8qodTIWOd+aysKN99TuxNzbtxF6Nxh3eMTCEA4gax9BqPD1RvO5NB1Enj4VClhhX5cGjTsKGPaSFJrDMPww0lzpd
# DATA 57d5eyhh09tRSGQ8qW0T0EKGe+jM5bSYoFOVVtb+k22Mtv1nrkje33ov1hsOtQa3mPxicfPSP0MtA5qxIDt0KauF04thoj3THq+U
# DATA hZb04jCDQvu/Zv9+9PXst0e/BqsMGDP6/NXsm9nvZ9/T379lPNofPYadfTv709GvF8Fo/8oYtSezP9Gzv/PoLw5w9m2OQpz9gb4x
# DATA +oz+98PsG/MSm6RGN/159g0+KY7a70FFw/vlvT/M/nL0z46K9gxAuc02B97yGk8ONHbVkLkhXizk1RzPjHibVQgTT7MAAA2FO4Fl
# DATA ZKgDEDgDOtAR6AaK6Er1eDzhPWN4ritLWMYpAE/HWnIalOXRFMTOd/g029fHXcRl09PmC+TiEGo0WgT9eC9FfPEOQ375PIf7ejdK
# DATA u+k3oomF7zg/hhpMaXVuAzU0lhGcs8Hh044vrXPnp70rGHCvRcYFdnTRvL9H446ZXua0kZXEOAyFjIQhi2Siu1N7WjG/UaTxx1BJ
# DATA CdPOiXW+cmRTyXLkOGTPIhNm9TGBARWR4DUwWE0W2Grr6+VqI2aulT0twNr66DvAmhv/z3n81xC2Uwz7L8Ty3uUM+ec+4m804J9g
# DATA vL/44V4qYjbpZpS/Ws3nIrht2YTzIMkZYqBjJtWtQ4SUkzOM46m8SuI6EaBTMgiw8GWW3jzpl1phApdWOMbSJCeaBur02IKKXifq
# DATA GrYbJfvQUySTDZltY2Wu8bYaHFkhg4L9EmH7EcYmhSbjOibcKz41zDuBhDYXJbyHKpkIjYuXZsNkIqYC8iW1HG4qihnoWZMphTAI
# DATA htMuPo9tI0F5XuEnYJtmfJiPhw7Z5pBtDtl2gci2DUaXjSY6m5jEl2jXn8asP6tV78BtDtzmwG0O3ObAbQ7c5sBtDtzmwG0O3ObA
# DATA bQ7c5sBtDtzmwG0O3ObAbQ7c5sBtDtzmwG0O3ObAbQ7c5sBtDtzmwG0O3HZlwG1+tdwuF08Lbqt2a2H3GQK3ZdecT0pvI1vVK1ca
# DATA n9Wq+XLNa5TzfrnUp39KJa9R9fwi/VL2/BJ9quVL5X6t6VVrXrPoleqflSt01StXvUrpLd9vfpZv5Mt1r+Tnq3NZGja7pU5rDnrm
# DATA 1yu1cmUZ9Ky5WHKlolcpVnvVemm/XHuLvmZfYMLKUthKlIJSrerV/bzfGOQrda/S8OrFvF+nLxWvUvNqDfqyccT88kLMqj4gcfXP
# DATA 8mUq1DzyovYuBYDY9st0IUOL452c2ZeF3XptBeZOVeB2NOYTdo+l0pdS9JtfZ5AcqxrUsi3ABEsBwLDx5OkistaThxuNbLXvdvm7
# DATA 7n9ZDpXFX8sNqjcUxgmxcdyMNDZOWqSFjQurjUq1msXG0U2VUi2DjZsDyQk2rtlppti4SrtWrdZTbFyn3W51U2xcs1NuFsMLx8ah
# DATA /R2PjStro0BMAv3MCn4ckjnnX6z+1KvQnzL9qVV/agcxx4t7e0BTiUkOW4ERX+89Vuygr3bM7WlStVi8Oe/ME3dPrrF/kONVshUr
# DATA YioagFeNPt90qaBQsfLCK4+zwXh6P0XGIDHzJeyq1i4+7eXMMu1UJpXoj1/VJj/7iqIJWVjtDMhO+7CpXy4t4OeKq/lyJvdzdg6s
# DATA MUWOSSBbCY4j5zhyjiPnOHKOI+c4co4j5zhyjiPnOHKOI+c4ci8YR05ZHNkOIBpS+Luw9z7ekjZHCb8m36EIw9nAJubHWw+CMVRo
# DATA +RFPbkbzusYXqFq8gc102/7ONcqN9qDwMf03vG2dEn/9g+wxPH743WDSK/AMfZvD+ZlfqCKE9HjfkkPjqfItpLhMt69Rc+mxFXeI
# DATA 2h2i3uQQtX20yZ2ldmep1+glP90z1nI0OKfP+i45aX3PnAuUOpLLKquZQ71yYFUJsvBZYtjRB0qHWU7yhqyynx6eHAWHmEzL4Ulo
# DATA rQytk5MbayC/IarHLWFEdUCgwqsD06GjI3C6x5voHreDZBoo2TR8Wn0nulTKWtz6oXxcfS91sJ045ox+Xz4+CwrIaV6cUATxzmoR
# DATA RJ2rIoJIRtn4sAMdomC4HySpAiJOTlLzgoJ4O2a3yXQ0wrlnbDTAYTRvLLKQCfAccpidvWDU1MKCR606wtHhOR0dHg8748OcFwbJ
# DATA ITeUs+sezqXh0iQqrfp3foqhpiYrnWrYDuMpzMi0bNrTpEc1N2SRXJxBlyPUgchVs5mTGhGwKmGXCIYBBdUD9w5dRKpMrfQc+Hj4
# DATA FPUD/tKWZp6cSZ06TcAzUDAfblww96iq5+FWOYQGuKUcygebc1Qio5BbDzcb3UAYJIOCo/4IDUfrhuIcIRSroBgejtg2RIZbahoi
# DATA OIC1LRnfon4vnrL06Nn1XTNJubRSOnXn9s6mndu7EXbOQMNjOraUkWmCQnM+7AqcxCPddLrReABx0unIUwUTj1mCjX8V9ZIDStQ4
# DATA bkl3Nw7xlXXDpsMeGVVQN7BlPM5SJJmYX1qJWIPkCYvkweoiMcOtlMmDcRD1RS8lILPGFAp9n8A4gf0WSw53aNoDIw9V09Awx4Fq
# DATA DkqzGjBhrTSTKkmkYm8iwtI/FLW3MxdMNvpXv63c37StfChzUpqgRiOqwqZgULthOdPUXbYIwbDmYZyno1D1GCU83mOaDx4tNuYq
# DATA ZFYimuFKJHzCotYoXXhOz1wUczF+cbWOnwc5Ef24824579Ym3i27ijnvlvNubezFWukEuxjvFgtvGQBe4O3FsYjiad/WldWvXef7
# DATA wpEGz/aALTi1hG6KDSNqH7K+lvE2qeUZRjMNsf+eJ6pqoXS7PdhRbi/dMGVSilKUUM3zpitLrxjXT4l3147Rc6MXG0RsIJV4W/Ug
# DATA 4C2veiNvOOKt1wV/tYOMV5BQy2NVriOjWpb1k6kbTcz0gwuuKV8RemH3dG54vtcerPZj+YUqOxAosCgc092Faub+BV+WsrCMo1A2
# DATA 3VAQr2v5wrle1jKTUH4UBT5cpFMlu69s0yW9JE08EvNsROPhRDakX5cgzmgAiZGCwchqb7aa5YOxuF+FGIt+YEElus96jUPtpc3J
# DATA jIFtOPaKBHtBJLuusCVeMFI0eyh4BnKX1tOCx4WW48HPArKweGUaJPQqE20d43WwpkbRUDBWCJMsYiNBiAVFVlDDoTFIOrYOpXmK
# DATA MF8ABUp7FTGZ7oFfyzsF0jVMNW0daglK1qtMZSenbKEeema7gN4TN2IbRuNlkdXPveGZDjXO9HSm5yamp7M1n19bc6V1eAXVqvlE
# DATA hzldsGiG9S0z9E2YnRwrUMjHoSwTJtoKTR9i2SXufK+euvXVl3zlv+Wczq2XqQedb1j6WCDCNUe4GnLCzzqzKBeCPn+bF+GeP64n
# DATA zbQdY7Ig7zoctsX8NvpXt95fOO3HO/ioEBfEza2n+AunZQNh8fTYirbH5uDgB8EhT1+g52wMszu8ZCeTo6FZFIQ/cY9CGh3K8qLM
# DATA nUAjHAX7PHcpePd4OWuiLSh1j7LPUCvhMhZnHBs882tdAdbDyUrTtI6NKsF8ZXr98aiPUJPoMbauyzKkVO9Lh3tcuvGUYsqoQu2H
# DATA /b0pdRc2rOzfjr4++hVjyUAQ+5Y//wnoMsaG/Q5EMfxy9PUipex/Nz9+Nftu9i1QZH/hC787+nr2J1zKebM/zJ4wiuxX+I4b+HVH
# DATA /0h/ACL7Lb0OILNv6ecnjDL7jgL4Hr8dfUnBfAdY2dGXHoXxhC78Iy4CjebYZc+EdYi08dQL/hCWK9e19waIpMH4EVb5gmGYg9uD
# DATA ZqVjnjuOApn+YJChGSqOSvMaEvQyvOmQA2Nt8mnUZzYqteiAd3PSxDKYCCQ1xFZ96szWUssEJh3KQOmgZbataHUYl40umyuViyOX
# DATA dSI5h5mYO19TV7iiLtDLMO6ZO6nSSU0cnzO8jOf5UcIbENAceGeYjqojmG1WaudOMdOdTTfi54K+OJWSdi/sTGWbSF/Y8ZD8YJAz
# DATA 92Ieq716fjU/iIawtYM+VW7sI7mpPb2MzhArbBxSwAJSiIbogsUMVJaRtMm+wTdvWjVXmzjZpva08GVrI+/oZc4CODcLQHPLTj7w
# DATA vxAOossc9M97zN9oyD/hiH/hA77Ux0zibXrZlWg+F8Ety6TYC2WOnohHiincXtzN7tvjbJj0KJZ7vG6CRhdhn6axjBhxNAhGnHB5
# DATA LfooOTdAtRPUJSy1aGSS7NfkEVfqvWfE2ZINsWWcc6pSeJQdU7xOBnwAQcRddqANAyqCBLH0Ojjwg5c/GsYHcjqiozaXAhs1Crmo
# DATA e/F0DPYXM6iiVtRHVsG6Y9AKjUeMm4KxIBoIjOcyZwgUyGkYL4dPOY6Z45g5jtkFcsw2HGk2mvJsYB9fnol/Ggv/jAa+A5k5kJkD
# DATA mTmQmQOZOZCZA5k5kJkDmTmQmQOZOZCZA5k5kJkDmTmQmQOZOZCZA5k5kJkDmTmQmQOZOZCZA5k5kJkDmTmQ2ZUBmZUalWq9dFqQ
# DATA WbcbdIvPEMgss+J8Uo5ZjfKkWOnVao39crPyVm0eQVYKa+3uYk4WfcrKSq/aqPPnMiBj6nOFMpY/NxqeTzlcrhQHfqOYp3/VZ19/
# DATA noN6Uc53uqVlUK9SYyEKpSpFoVj6zK8XPd8Hgs0r+cWJD7dx4zh8WL0a1NtL31StLeDQ/HoVXDKvXMo3K55fqwCC5lcp4/wyk98q
# DATA zWNe1y7XWstpZRZELY/pQACBfqnRXnMJyIzikoLMKFIGZCY4trQFVMrdemnj/K0teVWpWE9fVfb9C3xVWYhs8qpSrX6Br6qW7FQ1
# DATA ihf4qhqj6HSqyuecgSeCynGXpqFy0jtaULlKqVZudLJQuXmE3FKoXOiH9U41hcpVO7WwUTZQuXatHbYtqFyZ3tuoXThUTnYX5mWZ
# DATA QQ9zZZ5BeHp1ytguDTH/7GfmoXBvhtSZR0Fukf5WWUZ/g/+zvn+Qq4n/U4U8CDaDvBXq69yaenqWBjq/QGKb97p8FjybqmQy4bC4
# DATA xQrX109aDerAOlmn18nsMI/dtViqWg2Gs7JqjT23EOfstOgCrUPHmHOMOceYc4w5x5hzjDnHmHOMOceYc4w5x5hzjLkXjDGHuhBN
# DATA aIY/DqDFThXspsHO7d763MxJRsku1xPppfj8Mq5+YrV8afi7t0yzj7rbP+JHVcPd+Vxx6bRyEcRQ5cwXI45G3FWLcXnzC3l1Zypr
# DATA z7t2QD8T3B0upQg85tLJko59b97f+ZlfveZXER0d2i0JoDWl+SIK1cSM5WZZgXYYhp0EvDv9DCB5IkOQGO2lbnggHchITuWJ2Bdd
# DATA 4hOMmeQgo3GKcVeb9WO8WLJKFp+2eUK3U5DFh+3tILefi6gQgmvK0N7f+dl2RE2j+EqteMPfyRWx6YtbPdafdge7t7YHt3b9SqX4
# DATA ysdb71GV5COWHCoySBk+nE/dfkxz1sH1WnHnp6XKDs3AOqxntV3KfbxVxN38mH5m8FO6cfGmm2nNkSxHDdhOONaq6sB5tMvx20bq
# DATA GTX4H1/+CzI2uYkr13aXFeZ29HK2EF/xqzeKOjc51Jtf7BQ+jaMhPcvgQom0+nhtySu70TBKekoU1a/qwsRpWXG4CADxgyFUJgQH
# DATA gOcZerg9V2Hyulbs2NWCGg/XI5MtOxTJm1zgVBJ5Paug519ZZzJyy0PjScP5HOMgGUPq0LFWztDiFjpkzVbUlc7MuyhwfR66MHmM
# DATA fsaKo4R9X4epH6IBF2EZTKM+iOaUIpxSxHqlCOuYotOLcHoRJ9aLWKlTeiE6Enenk7QB8K4trekpI7sRlbiKMkaXoWMvxorIuI/F
# DATA iplTrselVLde3286L3PBCL0XmzfUgrkSrl+hR68GXFakn+BkOfOQjLD3thp5j1PSN8GYKKVXUiX9SnGZlH7ZltKvl4q2lr5fXS2l
# DATA bxk0iD5HnCYmNKviapWV08/cbOWbHcSCWj7H7Fa5qO2P1br6FY5npXr8nTUOs7YkzAXtfX2AkdLNBxFvKaNYmEFoOXSr/KJyJmVC
# DATA YdLAacqWm3Z8zGdCppzeTcczHgplAnLLujxXIOfz2nsYN7nF229Nr17MS+Xgo0cD7Zi6icybsz+leM+0XFbSEaQnU5iAZxeJ8A78
# DATA eyJ1o4wVbcnbyhlGY6ZDEzrL7s908mwGQfgjc4sS4KUqzNozkJxhPQ2GG7CYg2YQrNKgyYrO2FSwRf7Xck6YZGBm/oCRUK9QsG9L
# DATA D0E2BOxYvsGzL26RtTDcvMTNS46Zl2TsTzc1cVOT42ccT1XiDmM8KriOBDKnn6rcvWEmIgI8YM0n09ao9IKERa4gOMWaY0aEKifK
# DATA aYNAHJdGCE2LNcxPLubQC9hmY2O/hUdrG2DC1/xQhOdCIczCVYr2TYmhCp2YKQ0zuih7ks+miOYe/zZNDmnMHTLTixIonUVOQYhk
# DATA eqQHWgbSc3eRPNKBjnrxJN4bByMeqkchDGkl7xuNWXpMkpgd9iYBY5XfjceirKvGunm4qSCSLctPUivmiIVD444MfduBwiBjm6Dq
# DATA 2MR3j9WpA6DIoQ93W/hpgpXoBTZeFB5yEAZYag2+vXWxjzps1a2N/LzxKCkwSAGBCCeGIAwV/4kBPbdZEE7hL7QmcaqsJyzbrPae
# DATA KpYWumzhE1i9diD1d02abmOH/TAGuXU+WWImZLmxC6qKpiKTWXgX7n31ZuQrmW09EHwVskGygH8AsBeRx1pym2XbYNTkUImGkhQw
# DATA 7+C9jaeJyg8VcET5cHs/jjosSc0qbQAoSJbSABUzMXYAqbURn3Tj3SnLp/Qc678RmohygMukTMcZC+oZ4eq4K7Mw6NANBnFHGjcK
# DATA jy+bsvL04bm424VPXZed1rCWMsx5o2mLLBTrOdaf40YYdGABeWOuw1JZaexieDG/0gOJnQYdsrQTapPrkngfaHAF95pgELGSCEKZ
# DATA vJB6hgjaXtTdUVpH9Hx32u8fKt6Kiim7cRKuqJLuQYZUyMqC0icc9GKljkgdJHaCUhGPe2iHUmDo4+cRtWKYPn/2tKOFOVt6YzVo
# DATA Zzo/16bzSVlhT1kd2t7zvx4W9gAjgYZdslEl9X09LezqqEk/E5KqxxEk0n3/muV1nlCxrEL2eTPF5hXHlyLFlPuN1bxRqLwLjYwg
# DATA qRGJmDVx33aHhiPdid16j7VLhCtGUxXWJ5ZJE72Pfsc9b0Sp5YzeA5LZQ9jlQiOjepPeKzMT2LSyOz2GhRdBiuxQ3XQ97q9qnmIv
# DATA w85F9eWpRbDMwbgWEwJXrCE5L+iPwwJjGeLRGDU6CU0zEwXnwExXZZsNGfYD3EV2bsbbSjY3RIttLXS2tHkKKTk1ZVFybeAurLMt
# DATA 2HrPm5WXYs0OwpYSv7apZv/b7JvZv+eP/n72A1PGvp19P/sd08Xo09HfHX05e2ITxo6+xpVFwNn/jcuz39LD3zCi7BuPvjyhi9/S
# DATA 5e9BJpv91uN7/sCMs3+S+45+o0BmT0BSoxd8Tf/+RoHMOD5PEKejfwADjXlnv5v9QD/Q/X90bLNnxZaVRo6Gp8XXecnKkDexDkRz
# DATA OFEX58lbTMFN0OoRR2rlH0BlkRny4j2K99nLE4xTr5JFQkTzWIsye2s+Gg5nZtu0aUdx2TSzJQVzcUQz8akkCy9X1+dvlx0E5u57
# DATA YUIjUFsGbC6kc0abiXtJ9PzhWpGFP6YWOLDZRoV37lyz256ld57ODEwN4EVjCOlM+0zhaB3ib5ymUO45UE8kgmLn3Ln7Ad0vmuY5
# DATA zanQ+10MxITtn33Aiz262F/gmW1YM1fbOIvN7mnRzTZMiuOcOWvgtNaAxpqdzgh4IZxal2gAXMT4v9Hwf7LR/xIHf6mfCzlhoc6e
# DATA Sgu6CLLZQiKZbkZZlSxGC4wzWVb2qHqipt4Q0FPOe+vBg7v3c+pgqVoZ5pLhPaNjsh94ZYeTgREaTomUpjRWZak9DzpP9Zi7Kd7M
# DATA VAWP8hrKYFkDACmL2sCcpUZAFnA2Gocd+EayRoFtDOS4maKz8GBgDNvKPGCrABwqMQ8FOcXxT+g1Kd2MnSrJYcJHKdU9Lcc3c3wz
# DATA xze7UL7ZZmPNRhOfExnIl2vxn8bgPzd732HPHPbMYc8c9sxhzxz2zGHPHPbMYc8c9sxhzxz2zGHPHPbMYc8c9sxhzxz2zGHPHPbM
# DATA Yc8c9sxhzxz2zGHPHPbMYc8c9uzqYM+alWatdlrsWblb77aeIezZwvrzRugzzlyVeUwJE9pWpZQ5LObXStlcLwvLSbK9kcm4TiOs
# DATA ht05fFO5Ua0Kqmse31SRLLbiIe+WeAj7Ko1Hef7QWimNRmUeW7eMF1azeGF+s2EYVBlC2k8qnYZfLy/WnEaFqk6jJ3XOSl5QazXb
# DATA wVJ+2rrklYSUdkHJK1k0r42TRw+dW/LKwvi6oOSV1dMnSh49dKbklUulK9FIyuXGxTWScs0/QyMpN4pnbiR28s69kWSSd+JGguSd
# DATA tZHYyTv3RpJJ3okbCZJ31kZS9RtXopFUy5WLayQUizM0kmq9duZGYifv3BtJJnknbiRI3lkbiZ28c28kmeSduJEgeadrJDawtdjw
# DATA KtXqfqXWKzcr+/lKbZD3mzWvUtsvHwdQXd0ITkPDZEvX0DDZaLZomOVWrdSonoaGWQyDrm/RMMu1sFExNMxWu93ptC0apl+Vny+W
# DATA hqk288rsznL2qGU3w8fkCTuZ6LZTrclr7Eu2TWRCxfx18Z75rQqLS2YNXjIrNLBVRhbNMqGqBfO1Idd49Sz7mJ4FLt9smN5Ns8m9
# DATA cTDIrNEdl1z1zJLl+cUb9Er9Qp4v3p16EVftkJQX+VJE4gpYCARLDYuoT1XtsssFzWYTHpiTwTvZY7QkVew2XPA9L24XWsn9dLRO
# DATA R+t0tE5H63S0TkfrdLROR+t0tE5H63S0TkfrdLTOc6B1LqI596KWAihidQ6mp4JjagYVXbnuFyuNar12MzNnUY/x4WE8phGHZJhP
# DATA R7hyzceTpcpNxcZ8XR1jh37AcNLrHxrOFSMSKSZUr97A/v7tEmMR34xeFaTiOzhnLqeUR/1p4kGw2VMv4mdVlFY9f9srVX9q3pYK
# DATA 7ci8lPJgP2RU5zbF4WdY499ZFpLNMrTOmTpBGCcIkxGEWTx07NRhnDrM6dVhViopX6RqjO6sIQch7QXFxUoO2GjDO28sCZmro2N2
# DATA GUBDGSoZ9CEDGatw8NVjQIL6yUw3n2SQbXAjLAUJ+hZHkG8q6jsNTnA1TdAM52AJqs8ImwVLRhgUdRK87b+JXj0OiGgFZ5JiXzOp
# DATA qR6fltIJkiHWBnoAeEXFJNh+9/j46udMZM0FK6abZfqGMdV2ELdTCCVCciS1W6jrGkXhcdUlDSQFT6aXTNTrx8W8tibWKyF/pgvQ
# DATA UyYeD1UhP/PQv2WkP2Mhhqb3Q89EdUxYHtw8OkZeB7YBF2kw4DkAL8+wIIyaa7ZpUsVq0Qw1wd5Imt7kvIMeVT4yDsd7oRWayt1u
# DATA l/ra1nQM3waeo8nVOIRCUzTRAj/KXy0zj4RluVmJiarUoRjIrINp17OCdycesFuMur6cEusZdoz+Uyq6pCZzHXkiGCtdpNSWSSGz
# DATA A4rXdMy+VSU+tAE18HlTinHMEzcRWDERcDb/C2Hzn5R0clWUIu2dEuuRJ29GPGKKWiKvR0MkbsiqPdS2BuFa9snTk5d8ttTVjlOX
# DATA ntvjcRHgk0UBzfOGnyzTIV0KQMmUnd4SIxV5GeDvDdjz2kRYegereq6941UxrY2hcUK5b0X+Y1xlxIKDAImIxmcwkTJX5uYmOMz7
# DATA 6bRb4xXfevDuOznvzv37OTUOS3vhYUFpuQNiKfMiEVocQSU00EqqrNRIpWBkP6MknTdosB038GiCYXsNUfG+dAay4W09LPK2FQlV
# DATA iXWKbkMJdKjkUTl2nCBKWCcEzS8ctqEIOgwpfkqPNUe1l6prTy+ziTxrVpV1LZoz24EcE3UtOCvWtI62gimywa0OGIbizxAYKcx+
# DATA 0b5nA3p8qCQxVSwL3l3NqUHMeXVMd2SB1w2i/nS8jmZ5T4LBwtUqnuULZIHb/bWzwZ0NvtQGV5XEeeKdJz5j3a003q+OfjvXaYzU
# DATA Kc458MRTaDzw4quJEmzci3mQzIqPaxf6PP1sOgJOsOD9HHvEDw2ihe7oTNsQkRlgLDbSxsbfzkRjtnc2FnJPdQukeeLrrZe14Xcf
# DATA x7y5YUO/IlEAbJlxqL7g5evGSpxI7z0Z46MIc+NVbXHWk70xjmkMpobdW3rDBzKmd0FtXnHLhzDZkErR4maxadx6He+8rt8vg9F8
# DATA NJShqgw4Y/Hwmzq3XlObE7kG5zwMK13q+2MqM8Z+UlWbdPhONUbkPBmMc1pqG5w7YIqTnoTbUdFaEY93gyHVqY5tC5rI3E4l8Od+
# DATA lyjYppuxv6hExyHEu3nxQFtex0fk59F4MoWiOkuJW3FQBcxmHtdWlpTnPmUc901k3h+xooq5gSp5OGGV9BEPnpRB/b6u6okVn+uq
# DATA oK6rSreCS78e+31f23lp3ovJF3QGNOjrWU7K9tFK4orUnvTiab/D7VLM2SEsP2w8x9RK1NWlgAse25dkAffjwwEHQfY5eNYBxOEt
# DATA GXqw6D+NWzxwKon56ZBZiCqkdUDwYXyg9Mq16RxMejr6H45Zzp7qvcfiJuLs5vUW7TdmpzNZ4xRMoL3N6KWos+N78AMzUlMbF0go
# DATA QBb17TwxAql+CAc7DefhUN/bUazHdG1wXWLeFVe0Sk8g4vnwqxv3vvKsI2J6PSPlKvTC/kj1Z7LgafVFLINPA2WcgSqMwuARSlh6
# DATA TNQ9rFl2wgFeYM+wFFiBQpH5IGPh0QrsqZmyY2zwuVn/RP2MBhsyxJ8v2/6LLz754uPh1kt/9bz/R1kf9h+iw4iGU0BVR4fn/g6s
# DATA XdYqlb9S68Zz//rFarX0V8X0v78q+n69WPsrr3gZGTBFm6PX/9WL+d+Pf/zje1MhRLSpA4k6PM6gUmwlvBc5z9iPtIJ4d955m3oN
# DATA Xuak9h33O7yETw8UKKyXRCqFbNs9Pmyjv39K9qH+HCcv8eiFTr8ftTx1+S591beMzYPJtKX8M/oKjmRhONDfp2S6vPTSh/du3737
# DATA +j1soN7a2nqJz9i8pDZYdmVfNTubtmky2QlvdJOtHd7NiJMhW2DwXade8Tqovtfb/YhmMFs3X5Kt1t2kgHyAm+/+4bC9jYdy3hbN
# DATA 1xtb1g7ULXYK5RF6Ps2trZ0d7V8qhI+jyba/c/Ol+X2f2ajxObKH6iF6A/WOB0N+cxpQ2EZu5byPVGSWv/uT3Eue530+kVMkN3ze
# DATA 7pAbBI9fnXax99GvlRuV3COyMu9He8Ogf2Pr/ttv/s3b77yzlUsmnSi+8dEWXafhYSu3NYpG+Ed9/+SLHZU9amNqOB7T0PPLX+qN
# DATA qgkHaF/gxXLZ+Lo6S2QP8W7mtJZ+voOxYBKrYxUq/3U0+MFXuKAO+SU4GIXX/0gODxWi5H7QDd8mu2gPhxRwewH5dQcr2Tu4c+6a
# DATA 97JXXHb5Fp+2WZoGfUXF9QCGzLaK7/wb6f701NZ8UN4XL6ESv/QSTaHhpnzIdKPtaJiMaBR+KIXOk/+dGyhiZAGvoOMSbAD+UGBr
# DATA IsEUansrv7WDH/rhcFsepIRU/RKu4clxWMB+At5GvD3e+uh2/n8O8r8o5psPC9dv/Kf8J9e2si/Ef+MAU7mfI2Gvo/i3t94e7uO0
# DATA j9WT8DNbO/yMGoh3uaVnErOjEyG3cGXZppo/eYiTuhTTivczDxt61T/r48DheuHjNtm6iUwkVQxgb4476A3QHxV498O2eieqzkPs
# DATA r97e2cnkaUIxnQTDNqoiP57zcHrAZKe6ukPVzvM3yh011VUY03CsYqev7+p4flT8RH7QN2LPt9zEhxK33u5QsWypx8PhfjSOhwO1
# DATA N9y+j6Zz3WiP7v38ix258vpwX44E2UmdrwRBvks14JPPa5Uv6GYTix1daayssV4+lz3WLzuq8Zwlk3AaWg648FdM1qXTiIZ2DqSv
# DATA WCxGvj+Ho7ccyS2y8/C0BMMXxvMXHheLc5d2t9SeFbmWvm95sj4YJtMRhiuaXVjRVInCf3za8yGlTHoK3jG4Ta/Jef7OfGKWt9aH
# DATA n1jN9pOf0ZM4tXpczHSG29WHnrNixlleoOExHHbUAVTTXqeDbRQybinQZIO6Nz7nh7LHOgRlDz+Nki9Vaxs039etaCxrwj/B2hIc
# DATA G95Acbxei9uPcLoG/1DlowfHhzx9ysl8uc31EScZUHDolAWmR6Z/QQWJHVjU9ypaHmwZzGmZ3qcWiW4K/QwuKT3zhw+aJUMxXUx6
# DATA AfZfSXM1vd8uRXYY8kVxZCnTpfAghO0SjA9fY2HBeHzIwnbR490tevEwaE9xoNyM5Oi8aara0TenGUil9lBZMdyrmlt2vOvell3T
# DATA zCPaZx6jO4mTAghh2zqcHK68//DDe++/987fer+Ub3fuvX77gf7y+v90552cV4yB9DBhcuro526HQ0tfQd3TgUSemlsYDLK1Ua6p
# DATA gRLtsPApFdy2qjLXuGmmL5nYCeeMVjy1XctKLFCBbX+UuQ3/bXW4lqC7lKfwKS/uXXw0uV5Ic30Xh71gXRbwV4UGpF74OLcYdD6v
# DATA qgSHrvurG3jafOO3GXNaXk7T7HxnHI92b8PiWhZuopdoyD7dHcb0noM8Zr4RQDKJhEIll0fJbXGPZgpyZ2mAiCVVETypbV4dim41
# DATA +A4zRQ/4+BlflIGdDfaTHJwFk+k4fChbKHcfjKfq4LX+KNbnbrmYk3VTvr6TLUirxahC1UYU/FSj7eztmw1XOsy5HnBlC92sm2RL
# DATA zIvYJzaxe0mxL5RFP18frerHRplkejCZBO2eHddPFktt2X+b5rm/NtPVybysgb15fn/c+dzPVcUyYBsadudwsq2+KTv5xgny1ppk
# DATA SqQWspflANKXmF+72PLRn+seKNomYxejsaaIxgMpHxrG2mG2eDzJpl3r6dde//l7H7zzzrElR0/SLGnZk2l5VXVxvQEBhx01A8BI
# DATA tK2qMU+K0HPrGXbh9niPvfp3+RdVdHIbzvI9DNTvNAfIK6Ob0qT3XlgVY9UzbMIvfYJugy2mHuR/8GiiIpHpsPncxnY6mcF9BRWf
# DATA nCffeIKhrNnHwHB6r/M/EGI1Af1EjfjXX3vV42lnwmhQ1dXaDuuC9z4G7cBjdI+H3UtDeCnbHo1PwYiMmjlD5D4791/HLGzrvRj7
# DATA uNMa2TY+9BZf70bjQdjZQhlRRXv4EObAQ7Lfdr2thw9RYg8fbkmkpfiuqCtxjFPsg/Ai3H6b+f9K9RL9Ouf/KxZ93/n/LuO/n/zo
# DATA +jQZX29Fw+tkOnijw0kvHpZf+vGPf8zCHcKrxeKLLIxhjQErvliuiEehht7qDVz3tBnl8Wyr36duYY1XEMsUtYr+hj1N+nMvSOAb
# DATA 1F8j6IONLSfg6f2JsoJovvamk6hvvvEcwnxL+qu9kJQfxiEZjG1/5Lx/ctIbCwzPXKD2lnFecuyn4z5FXjpRnQS6xvNA6mN4HcWT
# DATA ifxUsl1Gz3QgVSME5fdtu6+DdU3TH691yEVkCoaNdqyojMNPQ7UUiLyRCWjC5abf+8Fobxx0wp9D+EC/eDEuZoiibJKRCxvKtmma
# DATA lKSeI+lplyRE36YeZRkfFKl+TgZ/y3HDEx6+w3Le8CQUG0S3eEPV1o4OTyYZI3abKg8ANvzsykxG3jHBwZiJnktx0HqmKz8VouRh
# DATA cjjAfplty67kZG7N/s/ZN97sD7Mns7/Mvj366uifZ7+lz9/M/uwd/R19+OPsT97RP8y+OfqSrv3BO/pq9u3sz3TLD7M/0e344avZ
# DATA d0dfH/1X+omf/hO+3vAwj4BlLzFQw6OKjpx7LAxg1G/Ll0TZgDyffRjblh8vne5qf0l3lU8kJNND8rkzHYwS/Vs4xDrnwyBpR5HY
# DATA J9hyhrF2t6Qna+KT6eR4cszqTmrCO3iE7mNkZrmFdJpLpgXFfjeToiX2w9wUEy+hqSWilS1wLM0fYAa5y7PHVVNPhNTuUQ3YVpNQ
# DATA RHMYb+9ItdhZPU9FLi79udufQolm4TXYpjz/lvSuGMsLDCLTolVSzrbPh+7hDP0RGRc0Q8umxEz5H3Y71ow+k59qWn/vNXta/9rb
# DATA 916/8+D9e3+bjfLCNDuTDvtt2eeW2uDqWcbEL3l24RlJLFpegStwwpmys1B20yG3Qf5RNXBZW1YOKuMWh3dKKbLBBVVe4fDefuVG
# DATA 6jz7JPMt/8nnxVzN/8L6feeVjws719SFTz4v5WplzIPsV1vdwn+ffUfN/39QI/8VOojfU4v/M3UB33uzf+eeYPYX6hJ+oB9/oBvR
# DATA GzzJ0TW68iVde+LNvsUdX9Pnb40bm7tCcRT2IYeyrTOBBiqzI/Ihhg/deuEys7JSTenmfJcq4I+2sGM0uXH9Ovoela8mADT168Eo
# DATA uk7v2vpkeT4Xq8WFbPhfZ79H10e93BN0ftQhSvIopZQn3GVS+r/Fb+gQ/5Ez48/IL/o6+372PXWJ3xhfN01T2Q+c8ZbmtjL+bN97
# DATA eVf5oPn2HXz//9l79+a2jitf9PzNT7Ht5M4GJAB86mEosENJtM2xHrwkZU+GYlAgsUkiBgEEG5DEoTHlxJNJzo0rqUylbt2aqpk5
# DATA qXs/gKJEE8WJna9gfYXzSW6vR3evfmwAVOzMuXcm54xF7N27n6tXr16P31qZtT7QmxewOi+gYWj/GXTz6bzdtyyezoKXP3/5Q2Dr
# DATA ZvFYRyA02Kh9IQ02dlTq90aI0YP/BpdzNU56wUTgWHzMGnq7x6ly73p9X1anZ+uMLvBSVxtbyldeyN+Lq73G+vG35N53F/cvl0tq
# DATA My7avVdr/n1VPb1UXnwrZWVvoB6nCsGNrwegTseoTFaze57W4GJfq6UT8gC2r/CTvZV9TUlq1sozhu6Pt+5sbSIejPyoWtpJ8DvY
# DATA zC9/8eUfK5YD6N2OO/+pKvwUKlLFFGf48hnwAOYPqnI91394+amisC+APIFy1e+fi1klIMPYTqaxLu/DTtbjllMIX3Z6TKjTJ2HG
# DATA XsAJ+YPaWmrJExzU71jYUT1++amScmSPWRHFhgZANpTcjt7G2BwN62Kc7kJb3yzr9OHyUIDrkgpwBifG0vAL7VmqCGxGJExeAfjK
# DATA MFigZUWW8BzNH6oY/ttohBz6SL/kwnl4KP2KhvHyk8iqff7yEzUnSMZwLP0WaetT2rfx8wtPpxvOO0XGasKe00RC1QHJvvw0oRLw
# DATA 0FACLzd2O7ba6pZaGvU/zHru+hYbsBW7eFib/ltxBVmlL9JTzz8Bzq5Gtr61WbWbcQ6C4BGV0vWtrebW/e3dxurS8tLD3vbG3Xvr
# DATA H6y/v9HcWr+3caf5YPtOg9PYoHT8uPUoq68C7kMvdXZhar9UnWnu3n9v4x4aK3AQJIpv3tvd2L63fqf51x/sNnc2bm1v7GIRvv/W
# DATA sGjzJHtSWgXp3a3/YW93+8HObnNr+/7ffKex/LB3d337b2+u32ve2Xhn/dZ3mnc2773X3Li3fvPOxu0GYs2ioYZWC26uvhQWWyHU
# DATA 1bMGGe43DG2rBTQ8vEFlyFKF+nX1ypXVK8ES/RvxTstsiDRf/pQoTFGwqgte0vfuotgGdO/JIRjVefOMgiXCPUNMICyuTJEGFUXB
# DATA gai6DELCZ4pwPlf9fg48548vf87CIL95qnUtEcGP+ytMfCVroa+7osb5JDSWm8LTXARwNfb2HfkcTN9xszeasA8NPN00Q7bt3p76
# DATA ah/B7PC7Qpav3VqbbGwrCdvaIMuGubrjPMqGw46606ep1YUQiiSqPrTltg+exZ1DCixA/ArjM6t5aHKQgQMxaUFQSAF1cMOfNXB6
# DATA DWfuHrVzF6xoRiClCuBEVt+k7o2H+43aNfPjtbBscHL9DpmsOpcU5Sie85xI/hdf/hI5KzwCXgus+LegilBbQQkgUGlVl375M4dV
# DATA O8cxLgL1AZ/y/OXhPPCId7IRmNDzyGTkREtMibyZdIXhuZyg0Pg5yjW/h86B9OAdKp/zgOAf9Zv9AEDMhH2kNrySL9QBBx+p6uC0
# DATA ggl7bpckPu/s1lHct3lmno+Cz1RffkbnBnciGBadwP4CsCiuO1EGylkOLmo90Hh1AHXXFFR8LLjEG6JuGI1iKc439tLb67vrN9d3
# DATA NuA0SvfLNf2tNMqU3svOUGdXSQLto9eesa7yiutX0YNWrRWQ6R9w5YB1IzN8TgIIyGjw0MrStKBKslSs83eJ03ErW3E/9J/mumwu
# DATA HniLFAwSeAmsP/IUZ5vCE+N3hSvi7QJ8zFXQEwjEyeRu2CZ3ElWuk+OEgHbO82ogm5M1SmtjM1jasuK27qnhie0LYyGFkpKm0bIP
# DATA oyqJ8vPv2XKtQ0iegYEVp7dwxxQOCY2H3Q7C/6jZxz/10lAAFjzBDuveU8/W6SN9MJU9NSZ+RmrMSawxMG6CKq7kTxv6dKXlWpeu
# DATA 2HD/0/1xDy22Q1C/yeFC9A/TBOiqxHDUcxxMurm1ThXARfSdbv+g1d3cenRVP/R6rQZnaFh9rmeMpXvzWHcpnHimcIAq54BeVjJC
# DATA UoJyGadDk5dULOMFBorUxj0ldJcu6YrINgA+XnCk8f5BhTEWl7yLa0JFQrEyyO7i+GGFTPIHpBhT94TPUGn+Ino84As6BW5oOeoZ
# DATA sthP8XonOURC+onnQqsmDgRn2+sZiR0SPAOvfkJDB9VU/ALk16LToYC7iXNAd0tyWu72KzNat7OqHBUw0/Yc7oLi4KolX/6STt5n
# DATA 2PWf4Ivf81h/x6v6e1wJvL/cghuGGde9jd0P7m+/58lLsSnW6Tr6PF7+naNzZYmLl8F3lgTHQxKhm/LE8wR7FopzPK6ClqzMEhpM
# DATA ICKrHHxBAnrhR+gfW18IvIbOJw73NlrBiKgderViaWJ9IR/gtf+nBO/hdD19bgy50vXTUdmYWxRKUh/jnfdF8t7Gdxrvr995sKH1
# DATA JOqB56mDNwGT/1peCkhfCTH0mF8XLgZRZyNVw5RhRHv+ORrZfovC1heklfgBXtTF5Yp1s6TNgYvX79M5LiXo6qpHQ+zOcRtz7yu2
# DATA p1Mn2Lumqj//D772obaUplasFz71BqC+/pG5eGuPetUzaTjVMRXWoLow1S/a8d7my7fr2i5usiDkwjT+Dlncj7WOKOBjxI9hTF/Q
# DATA 0NWgfh651dptC5ayZn7SWrlyVY6m3TmGaMaG9hCocZGy9bIVdmG0hKXDg7gdEDbZ4cm49yFsMhSju63Tg3arri16mItBxB2UK8lB
# DATA 6uvTqUc1ilEuYX3OuPj9SfaE/jK2GopEbcJA1JFqPXf58t7vj0KvXraadSlZCbG8AcmtqLMFp2YYCdiD8YwegMkaPlA/4QQbWEvi
# DATA zrvrauZ2HtzdsVwXtIwDx8o9R4QIadCo5rLtDHZzLgUIEo01kqP1BAn9Ge1RIii1EcxhTaZYGO6iHAdEQ5APsUM+5ctpkqSXqYeX
# DATA 0eHf66Vek0eIRtCkpbHzXqFTpAfG7pSi42YvEzqIa0HK3C+G/ccoCgZ9l14MZVKboCO0lLoLTSVqHVrVI/R9LSdJyVudMrjv9R8X
# DATA G0q0GQDFeOh2VKIpXDnNpL4QMgweF6w2fvkjOEE+UVzrj4LdYlLGBs7gYswOgVbgGCnqF0zW6mnALIDAtZ0jOpZ/9nvJEhr1EhT9
# DATA 06iwSL0iRofTiAK2HpvmCgx6pc576y1eozjsGrhdsJfwKPMfalfv3Dxh2cYpaKQVQ7KodiKqlVIH9QO7mGoFGLp8aCNr16kEnQ9A
# DATA peXv6Ae9D3sQrW9gX/mL1Asu4nF/q+GTmCAvVLXrxXBXAB7pFaCz3Fea4KTpk472VziP5fj04Mg4Rh8+wbuhGErx8O8h3Am84g7Q
# DATA PKTucuvzIdXJ4auQO2JY6hDD7CD3BrQGjKfBivb08iLCXLpfLserFMP1KKRs72vRL/Eo0IoC6MGeDBnhaQM6O+qong3RhZer3qfo
# DATA T2gV2b5217DBc9wlHgN3y1kJ800RVU75VrDEXueIRAIxEfN86c8G6Dj2OItISoY4TEuDlxBqZI+SjtDoqTyOIWun+w531R8QHQFx
# DATA oCpou0/5A30Zwh02xvEiCVSH/IFHu/NtqP+HD1Rmyf+gONdvlFCsrsov/9FyMVJVKmaOd2UlnanrKIimAR9HHmg4JInO7hVr4JyC
# DATA rgmEuT0elG4QmWTprYO834V8amKC+EtT7yI8WJjrkFASeb/7CDMF5c1h1m2NOo+y5qgv46RAEHDKokk1DLVyRPqqkVamyPM/ZYHY
# DATA OgCSEP8MLKw4s6jIAOs9Xsa//A2cO3RreYrz/UyYEfVg9aZBZhUeh7M7jEfXz1Xd6raOd/wfADst7rArprtztcAU0MvGo2ELgCSI
# DATA ErRGQsm1BksGUIRg/q1tBtAEj3sQ4kt5lLqts2yYJ5DJNWkdjQDHvN/DBLLoJ3qDwVooCJ3QVkxDxlITc7Cx/E2fmPq72lnrtCuP
# DATA UvuCnlNYSLXwu8L36vV+SMQWWWcxMXp1fyMULnHE9zSqX+XW3H0pFsJeAwVloS4RV2hG7YGHIK8+hoKojnrh24o/XXfjt3Fc9j4K
# DATA G+481ehJaT05n1hNiLY53N+ZZnJwe4Heqf7M8utCyfYpSrQvcHeCVGvc3LXOD6UN2CY/YkeRP4Ka4Zkx8rCB4lkBvyVLG13ff4s6
# DATA N1JbIi9+7igiXE8Yu1gxuyiDFumdF9wjWSqLX1HE4Unlpp2cC87Ngc+32BGOnUy+kTCqLeEyMdBQp1dFZ1czvYztpe7zjwhEqd9t
# DATA G9QmJKcF/0yd5YQdvaSAUI9qh38AhfLLH+oOVIO7JUXfa3lCt8ou1Hb/8oxiIT15EXFzLzVzDvY0yzl5VNSaUwpkTZANbWOuV4RF
# DATA HTDyCPpHrK7OPxvOsVM8F1rVIHiplom8HtimjRd9IfshyQkeS7HJKgkd5VooadXniE7UZGzEbfQ3QRgLR8wrVpbOcNQonDLjpayR
# DATA qM3eclv2B6HLR6UZ+TJ+7dUl8KZCLdEbf74ucgkOBznHzdddS9Nz1G5g/iV1NiCOd1bSQRoikLNrsQbYhGTUx3rtQPUP1yFpbTrH
# DATA E+yIhblK0gQwBa3emeCkQLECndQv1Yh/jaYPMho91W6qSSg+PQu1UTohqEu8ZnPPcQnAqE+y0mpygQD+wpuA3B322yjpuK/jxGPL
# DATA 4EzprR12OapM2bLDF9dg3WEKltSxPvhJRkDbBKM9PpU6ITmTyFpF11xjvC44i3XO32P2+QGAw5aauRMlatp6ZCeHndMW+lAXC1ii
# DATA e1zcuyHqStiSOJ1+X2HWAduw1UvGrJzRxy0yXddLQDN02WfK3eMvtxsfRZuRnsnBFUdMAdm5kUv8j717vebIyHHd80MRPSR2iAEA
# DATA WEX/O7ch0k3b9rUW/N792xvNnd313Q0TD7O5sYM7lpkowgPBCcudseNCJXsRc52xPJS3yU0FnFotccD5tDkU6cGxTxsblW++FHFi
# DATA HC5z2skBrNqNCiNVXx43MPL35kLi8Q2OVYKJ9Owx3CsNCmOi8aQdJJw6UutHB9/AGfirZKl/7do1eyM2sywDxLczQpFg5ODsUac/
# DATA zpPNu+vvbFSScU6JEcAf8HEm0kX3Rqz7U5tlAGiYokZCuku+P+6PWsn3FEnAwY4L+RjjwoeZmtpxhtHnHUQtguxdbb7FYljGeGDD
# DATA zTkYkVhAxdt56E647+5RfT9zS0rtoDuZeJOe/waoD1L8Si0m96xogbBcJbizGR/abqvXJGBJ0Cs3WZov0dAqNMsQ83940sE08MKV
# DATA kzFHmCG0G0DSWnHAP4SKsklV4gupVqDbg801oT2oTMir2oZABYLVPO4AThuu6ePWsG31CWD7LVYJk1odg014ONPKBYLHP6ELhlT4
# DATA /IGsoxQp9lQbeROU0p6ry+cn5BnjaYnQT8Sqx39W4FPoWXx5sjUSlgMhF0OKU3yYkj0DE84/Alisjx5+MwINJ73nHecSUi1Cv158
# DATA +TuyYoMSSknUaEj6JDIVfGGBizdGkMSG9ogCkzHfu1kqflg4en7vjj/mpX659Fb9YY3+LJ8vVyjYj76eZ9Da/ZOckX6A5ov4UMnM
# DATA FI5P01bTDtQlt2CswRfsb+geEeGk+N+94uz41ZTnNSiSmUfOlOv0G5G+GbsEndbIgM8eM4niuUraLYFHg7rHD0oICua4pdfUkQRx
# DATA UHtL+8mlZK28V1/zxDSoOJgV2BP0Zur4fsVeEXDNfookzMvN8UZmZKA3+i1pk3jg4PsxzQJ5g/T2wCn+3XAMRVI/os3keCH/lhX7
# DATA LyggnTS+mrIsFnTubh/5hgurI7DpfeCSYeQbnWXHL8rP1+UXlaAFa03y6VQUEj4rmHtA9pA5mVMnYxOpd65rZ+/Mb4WdJafsABsU
# DATA 7NrcAX7P+kMYV02nG177aPhTU+MUMjdX/1N/4/ozZyflAoOUfQ2Wwq/KR8ekBRWLMX9b/K1xO4Jp0M/MDIhC4ZCEH3JApbGWLuCX
# DATA 4ng3UKz2P6IO8QcUm+nxp8CA89zEE/qci3IrQH8xQYez/eDJDolXAFXsbh7nJdm+WRIjpzUlE1FBI6Chd7fVpHZ6erb83SLfmUrV
# DATA c9PLglkO5vNf1fzQFBjv1z9gYOGvg0iOL5AlfYL//eGXz1jGuehcDgboVbFHyU7YN73RsD1Hx73A5s0U4USyA/1RhZb8+LchbEFx
# DATA hdTG3wRz8z/UkH6NwZVPX/7s5X9n5q3nR4c0RLVuf6K4FlUBSw3gOv1DpNhPVE3PQzHqMxPzwgAvjYKoMXax39rigEEBLsuCwuqK
# DATA 1j9TVah2Xlt646qelcMTohtsh/zryO72EJHVHqLXCsKp7oez8k/OiAuIIqrNfoEnHzoj4gMxhiK9PbtYTFHOG9134SWKvSOduLqo
# DATA 68Z+FJaAlJGouV+RnI9d0mboLP9FROn6Irael8+Zzj4O9JgB69KqTKPb0pkBeOz03Bk+dqwS3I7ybAOcfLcQTbJcNtZ/lM9AFAOn
# DATA 6RqAHn2YneWlvUtcDzexLz+pZU9GoAqez76sffmk+t2zXpiLNNReD9zN5jauz3FwhKrjeKCd6anWe5+TaQTdUMn6Bx5hpMyvR3zd
# DATA gs4bD2XN8iHVO06EY39Oa4oPpHZudKomCrvxL9lAofRXOXa2GFcj17/W7gsqTZ9qlFLCoHZnVfsrk5yOxUlpOcUDn0Zs3e7nAn++
# DATA iOUHF9SA7RbaeBGrJbrIU1xgTGdxlaTVVzq4WM8YGqyzklabIz214pTv7j5qtPz17gS7A5QMBUEt1ge8aL4cj7Ova18o/sGumIA9
# DATA V2tn2QD+YEWV8BS0AhWc7GlFc3mOFgft8GuN4GGRK06Bf8DPtZP852hWg8MdkSkSiJVSc/YbcMbBcFEbIv7yE320S4wEIQxGnGDi
# DATA Upve/A09K3t2g+/j2C1oRXxrcfEgKMYNQJGiyh+NWaLotHfE7SJayY6OMlQQqs6XtOZwFruaZ0Sm4mljKtb3wI/f6/GgnGd8WAtX
# DATA 394tnhYNF0GrYW1N92iA9NyJsw5DkKhQEIPk1AtjLUWi912GzsU9RABnOqkI9a7Tt1abGq8FGDUzCqVNJQFXIRVhGg82bTTwilLI
# DATA vC9w7UAVyR8pIgWIzUY7caQah9zEQD0EjHC47zTDcukr6ks1zBT9d0AABeL1VpSzZ+iIUl6Mb+Ni7C3t14YGrQifVJcNflFdl5HL
# DATA IdpCNCT1a3Q8JCBx/ff3GQ693cHHak0hGQBggisZ5Qk6yrXabXyiBLLsqPNhGrVOfvlvhTsXNvtPFPWDYPpjjNVS6/MZRYFqDVVC
# DATA O+gFbBTcIhiABuUQTOtj9KD8mbwzfSIWhtdhjycQIrnwL79AbdAflNKDcacLiTTQiCBsPrsnnZxZCOCEgAmhj3B14OKEyQGMiwe8
# DATA Hg76XTJxw4mpZQVR3xDyoWY9oA8CJmYbFOQV6KkeAQRnF4J3VIU9THxg4scArlgdiLVwhBLiH8Z5fulSLODRl75sAgo4Q8V1qc6X
# DATA NwNKmIJ+P/3mN3VssiFRecrEuK48P4y2AzolzFKyi2HFeJPfj/WZU4GosgRzJethJ1P6zI2bRcU4nRRCHU5ige5d7LsFN6BeyMlh
# DATA p8NQec25Co/eKGMonqgpaxmeEU7h/8VOCLN2hXNuTI5D5I665Oa9nd31e7c2mrvf2dqAZQVupnYIMjLC6e0T2P7hSdYed7NhOvG1
# DATA hvS/0kG/351BesyFSRJ25lPz50YjKarC8KByQQfEzKv5YN0otKR+iU1Iu5Da0oRfdg5bnifQI3yFx64Rcmxs7VMy4P0OceqeK7H0
# DATA BYcHO95T0w9fgrXFbXE5SW+EtpFQ6+oEj5KZzDjTPis2oxr/dWMNdl20Qn5QF5lvUKaMcBePhrvmyHaI2OrPhHwJXzjaMngwt6ps
# DATA tuD5RUzwfB7HpEEz82ccoz9DuJ7Cumex/xmMnK5ih90W3cWcFqeyBjWj5jvJ0DFPLL+I7aHXEAgnLrZMn6Nnzo1FgxmKKIrQNm9N
# DATA u7+BtYkAV9zQBP5HvhWjcfBzLfWA5Y+A+S5I8R7Vn7vTWE+Q38QO/4kbSOFejvGWK7FMTfwUMLqGduAIzXsN0oZXEqkbbezhZZ5U
# DATA f+V989KqEBuygMg8FZG7hQ8ywtsBunpgeJRf7kKxB6oUywaFBbeI0RPSidV3FtTlb/mCL7aMdO/dO23vZ5rfMer3+qRq/l6bVNfM
# DATA j1X14vobrYN954n+e5n85ExjcTZDqB5TYT7DwIinycXOh+fI/p+SY8SPAQ9FuwJYPPVPgwiJvYIFAEHYDkuGTpwbT4l6sgzRO0b9
# DATA X/f9RlGWIM9N1jgxDbqZXkxAJzhBmb/Vx6RZQ8WUVWVRhihw8KprPYuO9lVPaFTQLd61UIr/rLhn9Y71vIpuhYn2xZqpxUdNuIbS
# DATA NZAo+DMI6ii0hAggXrxoxnzxpdsmoT9en+zSH1cnf8sO+g91bDN2Cy65HgC4ScYT6rMj4aw6LMsPmPajvuLBXgVP4VuKfw2atzGt
# DATA Aayy7bgHieQe6Q7Y0Rdwohh9BjqCxQw5dXUeqLvzr/F40McH7ivWv1pM6mpVBviEUEKFK2y7D74yMrdSHlFIuxMfBBDmFufjEacZ
# DATA iTkMgiOhJUn45Xk7ITAJRnCad7kPuTanJ15hpMyfwHkHrGyFR25cix2aHKGTs8KBSqIkDWW/6JPAV9o1NpgZOQwAKlmJ7bXiKrML
# DATA X0YAWOeZoC8ogAadulhY+kxqtqeYraWT+t4l6pjlukpmuGQHy1wX7Uph+KXwWw+ij0z21WJDgo2fCDGAYEdwFTMCcFxsIO3P4FlG
# DATA yNOBXSTZzE+2f5hUfQb/hvMGPKNzeMoCsL/YMyhumYQThIgQ9Sag+7QzKtqSbP5ouiBD03fxq26JeWItsA4vykIbnCOBawEB1eeO
# DATA m42TDlmqg2jNMMiDOiUs/fjAWvrp5/ysaZZ5/5nhXgQ1V0gdDqqOdUvHiXId0mfb0Av9x2UGntB13JawxOWxKBNtrmNeidgc+QfF
# DATA PqZSiemNbuEUedrXutfTVk9J4O0E1B4ibxw77VMj4LoIyczhX+1GLl3DY5L7nB6DF0Im11TDv5QAAcnbL+LEJgRtenQRDPO/4M5l
# DATA jbsGLGOh27XF2gNKU2eBrVUwUXI9f4ZetoShRp7GU1jm9FmjXWXuJ1BB6IwnBJOY9B7k4JYud76bmXckO862+47gq2u5gHc6ACWj
# DATA gz3jQsAlztfgzaaTWCdiNmZaNkdHBJ/tf00GjghgvuI7uJcmMc6nHQA0JnwG1WdNCORqEnvSgVwlDnYBZnWh0HsXaYz+cWDGehY+
# DATA HNowG0K35+Kn8Gbwo/ZI5qbeUAA+V2NjTIsgksItT2VmSbC6lJW79y14kpbV5w/aDKLpTAgdzkokZtMHoPIRguzQZ6EECdCBr7PD
# DATA QZDpHKwzQCRSNypXMnH5aDDoyHCnbk+9rNL1eL9IuAoJcb7Q0f+sYaPFNENho6zcbiE9dDOwFPcf9yBlY681yE/6o9D4LTGf00f9
# DATA 7vhUHzfWnWp0NgAVU3rQ6bXRXEadrst8g2Dop3WqJ+7QWGh7pdB14rf2U5AIX0kXl7ietnWX/RgHXCyHNFn3SFRq5OiPics2omHw
# DATA 3jXRD1Kn4c3DaOxOLgsubdBE/1xNud+RGK4g/SqLI0tjktIvfQw2x5QFVAdBaV/KYdbNWnnGOavrCzMdLz1w2TeTtaVA02ju1j1F
# DATA uMPOoXEIVXu4/yijPJKKsElxz13w3UCnZ555Y2Ij1/CniV7jNsvFvdLxZhRhZmLL+EMnuszVfcFnl5PSUqWcXEpKa0mVL37qeTmY
# DATA aLSllGRw5cwYTj9sMxhCyp4uFTsY45ii/WQCT6MF11XJwXYetY4RkZTrqA0FuHM99YRbjaEMHk2UzEp9Xg+BlLmyoKuWGmav40Ih
# DATA YmpaQusz13VZ1VVWVVRLj4LH5bfwxVv11mn76tpHreHp1TX1EM+JYw+Uyc6ORh41IPlWX1QRWKvBS3/9xwMCIi7Zyt1suPa5TP1X
# DATA So9PDoe1Tt/mkVokry7zK6Q1PjaaDKBuvTmNOGWatgNFlIqGT7AxHwkLiYuLYbodurAteD4z59bjzPig4R/VwbD/5Mz7WaVL/VA6
# DATA qAn3ttDVzXq4kdPbJKBGiyY2t1cNOFhgNOp8jhhxBxzh2e5gymDdUdcNNHy7iK3T/DuC8RFUCFiKraTE6nKtN9dkZKQoeIX/umYx
# DATA WSzSh1jHKtHeRkt6TcE5pSQap5dO3yZy08grNY0YMnTAH3QHpcwuPIm8TVo5OOj5J2DuQxqQpGRjp/k3H08C6CBvlMpO0ummgKMN
# DATA T1q3Xpmpo2nzeRd/Z9rXR7VF/zASt+gAI4lYsVc0EqCMXCSUe7oDvFEimJ6YebaKXNOTyDs5hXHIBj4Shh8yOIb1639StfTKs+Rn
# DATA rBJblKoIvMIdVGHYi1QutENJCvP9AP2xa3Fd1mUMYOLqFExM7ENTKjWCieXmg06vB/boKEkxa7fT6jB2PuDnOLkKBslxXnsx/Abd
# DATA s/15RmvezBcXK9fYj4VXBQvj4eEzDXYs3xRCK5eKY3ule4h+WtZHIA9DXVcIMzyo2Ol1Z/aJntvQBxq7POInoRYPW65HHNbnIpjC
# DATA VssRKro4JU3fMtQ/P8pqTso5Il824tdOxkSh0WyDJ3g3khGPswL6rrbWg5Y+pMJ34n65LC1JKUKNtUbuCDWtx8mdOPC415G23pZ9
# DATA 99BIfbZsJKQp0ZShI8Q96ognMPOW1CfMc6aCujsrm0Qa6ixnCavOXZ+EQukc8RVzkWusA87EXoguvb5g77u4jeUa9IfHmKjE0leN
# DATA bmEuqMt0Ujd1dyIXdf2yHLq9+1vkQtuDQj4rFq3sRBFQr8Ju8vpSDszPmZhSOIxKIIWEwlTqoKNQRhwGQXmOLpVPldxHSghXQCyF
# DATA g6oEkk0orLntud4JGLP/GbaIslRR1CvNkEcXxtNglkaF/w1wunQNvs+rfv4mjyUMkhq2OmpFHlCz71OriKXMrq8unoz00dbZ7CFr
# DATA 238nR+N63NX1KX5HU6A+rLBzEhqX9FuiFM/dQEMYSwOw8TLybSwGgclMV8UaamIqqanWmJhxZPErN43AYtlvjS4YmKqsUnfRllRC
# DATA 54mDd30xeN9CTPmWDpuMa02jqAXsAU+wBV8DKkHqOXBcCH2BOhdgeUT9LAxeULdb8tx7Ai+HmbD64J4TxLC+/BlEsulk8hZjlt4I
# DATA FCZr8GFiK0JT8BxL6hfCJJWmdEzu8nX6aSIKI8A0EKi3jpSjpHZkLhjn6rw6OEuy1rDbQRmLeXFOZ3TWaovq+oj2OFB3+NaIERw7
# DATA qvLOaaa+OgXpOD9ptfuPXbzZWgiz4PqNLv5Heo0uzvAZNX3+X9JldA6aMwNgp1G7CJ7P6GLMY9SFJZXQJOxC6u6Gmg4QduuqR2B3
# DATA XXiDmJtWPYBusNcKuZHYJ7nfU3ewrp/hIUYajrZAf+j2x9ZX3CNa/rD+hBgwonjDQe1BKpHTish1oONSDFOGeBQOyP134ycogqq/
# DATA cHK1/ZyeXYwqzPheGemFGXrE0O0KDJHEUMJ3cQrAgz4QXafY4CmcISGSkCwqH9vCtoJYrX9J4Ag+3uEQ1AywGEDM1QzQUFw3pCiq
# DATA E5HOFwITpxg+ZQoQhBsB+NwdgC/71aPwEI54F/WEQA49tYSHJyIu7PYGFzYVS/TmNxYt4zVXsjutSCktYCuoppisbPvqJ36OYTQZ
# DATA z6hLuPM0RtMr5Q+ZkjvE8yjXTnxTWNoNBP+ivHHq/Pudevp7HT/3BclgHpAmPrJIuU7SD99juNfOnlSMJJihabBlEKpnwubEsuG8
# DATA mVy/BDlw8D9THMMtbBS6fL94+ROdA/bXNFb1wE1fiy44YLyJoOTo3Bl1t5eVRKejqCdhygzOUAeTACVPyaKy1L+6tDQpHLiH2qH6
# DATA pFWiiOLtTYkE9a4k5E3RCBzwyxE/4mhOjYpOT1WcakJGvOCSG/2Gqkk6TWgyne2acsSuJ1zhZJorhZREm/pcsoB0dC6JTKCIn67E
# DATA 3YaTKmMmz9MOXDGzBnpRCktA3TIFYaSoxxz5wF5q4uf4LyIFJ1qswJvSyvIbhiWr2xlI83kCvCaB9F5n+lZKaOStISgbMWcqoblj
# DATA paIumP1asoEJxEBYUJ/lCPqOnmDdNkNaDwCwAxthiQI9uke1OMx6KG/N8m6XeyEuhzKC9ldy4/JvW76sqhH/y0GJEOp/fv98I0t9
# DATA Zf5Jca9/EWLM6b828B9FbU7adCfxldxh8WrdfScYASjF9D28N/JAhITYImEKUKNBMAbusEil1e7kePstCWx7ods0DIUx7bW0C8Qs
# DATA 0eyNvSBuXhAxXREbAsuTs00IRuXvuYFeyPJgeBI1ysoVLhMc8f8cZghHiFPPC51DxXj+0SPfgdT2wqDUqfhDm9i+SF7+mdG6YFeb
# DATA sJdK/INPgP7wQwKtdpWF85tPalwFaPgsglNUI8glHXWg6QD3IF1MC3z5Rdb7BGeOYJVeFCb5KpSYqlV7zBUgoMKDfWPm5gcsl845
# DATA L3QYNOnM9KGtKn7DsLVKejIWk4GYQj/TOHJfR2VJjwUQNQWulH1F3/Rk5c4UIzSvAzb7PBEqwNlTHFGlEK5GHJJ3vlzOPN4CuAy9
# DATA Fc1riY4b1ylpRVA4WFk1pJywdd0I5HMJbQyXzo9xP/9UBM5wAghPG4q6SafH1ELzvY3vRLbB/x1v+DmpmiG3LTWprpGyHkczcI5Q
# DATA QacthgWQYpDg2oEcyJRJ/snEQ+uarXgwAZ6bMmPeOq4A9cQ43dnLILkl09976WZbCWFuxc79u662DNWxj1L/aNgSSAF7+5Mp2a/r
# DATA 7hkPN/vOVn9IYTcD9YcFYEL396372wgRvaL+l7p+rlgBn4SqC71c7bNT4ywVPxLZkdVxkaq44AaEMJKmxhMxClAixc0/6/xkUPYL
# DATA nYLC34TRUYr9TTwk9jBeai5Iw0LwdGZGqXfpIHHY+DDGoK5i3jB8LQbvQ/h5XjqcbybLsyeu7jK/chzkC/0xXD+MSTEw21Q4tlKM
# DATA nRK8V0Bu8DgQl0tTHEDLrwq85fHiCIhh2LvYF9NQDQN3pVdFqozioH1NOJX/Uf6/rwo7ajK1uAJumHOb9LGfgYeBMRP+4stfVhLG
# DATA WIuqPR14p68BOpB9l3Gju05bRfh79srVN56VBfurhLXPidcnXMCN63rVKW8fiy/FXVV9b/hdYZ8QAtBlj9Ox/tyyCwWkosV4wuSz
# DATA Xam/wmacCWh6ge0fP/wJ5nsqpVu/lSmyqqOIGPZHShAiv0W1yeq6ij31gwKW1R9kchWSGV4w+AV/MCmue08II8gj4TIOwgp/Wiyw
# DATA lGP6mxDPOrJZouCYMyOX99D2XRPhMY0UWB84yTRAj2DHVFByP9qgRGyK1A7qLLMQeFUjG/wR7ugRMdl4p/cvMEBtv4OF0wMitwxe
# DATA 54r10jD90aezXnGWhFTFMcUVmm/5ywvO/fmlS+pRJbl0ydQwCVOqV5zt6CBoqa9Lqq+DLvr5n6gjhEQO+KsJ9OaKqrmVUnVZsA33
# DATA YWeV9BNt/czzx5RwnND38hphl51kT0qrK+UFkxQB5a4YXp/3hSLxrfs7u+9sb+w0t9Z3dj64v30bNf/UkBc9IQo/2NnYxiAKcVqa
# DATA l7dvuq/8WjxwwSNxztYXF/WP+rnuxuTblnu3D+pX1lZXFotrf3v7/r3d5sa9283b9++ub0L4fnoyGg1yVTeQml2RdGv93sYdW8y8
# DATA 8avceXCzufXg5p3NW7awI2GNh9285KyqXXnYWnvX63DLeveDzduqZ+s372yo3m28vf7gDiyNEj/GWTiQuxu725u37Fy32qcddDLR
# DATA L2DFoiu7slYOavtg4+a79++/xwTRfHdj/TZWG6UL1tSrjQqRi0zMRoR2tygRXCg9D1qjUTbsYQDed2Hih1kN4akz2PlljJpr1C59
# DATA M3UFOp03kj+vYC/AGlm767FR7h58Mj6w5TmxX7OeBAxGV3bUbR3nDaxySmJbrP9yAwFWVQ0hu7qMryRzgE+YGSACBPACmmCM+DzI
# DATA tGce/dC3ZX7lBkBiYiQN/+rnSoLfr6cPhw97gPv6+oX8/RCw1Cg8boB7D6eJYqWoPWE5u5SEZAegdviDbIws0jk2nUHrDCzaanBg
# DATA hqjB32DVyrOra7WDq2tsZdPTovGgKNLI8aCOZIXjuvGk/bDswufwu70PWWBgD63WrWw42spOYed87/Foa3yg+PZ7DFWveiJew0/1
# DATA Bn75SLrkDvs+rDt5wTpGh5J9UUl2zwb0Z7AqcmJ/Cyo/doBE8GKde/EpZhYglaBFlnsKUDIAGfsD9DT+4ZcvUFlNeluEcHoRT3jK
# DATA lHn0uhFsGudEb5OHPduhRnrOiK6Kpl9XNLyzceftnd2N9TvNd3d3t3bwS7Wkb6ytrTKFP251RgR0guy1pCPbOqdZfzxqrCzZSGQR
# DATA YIAh8opZ3EXQErrgqrVtt7pKzhSaJXeHsJ5Jf0zKJqEDnNFA1j0CJ0F9dfcK67dYK34RG3yka7FiEXc0Aa0SHvFiZLfxiUHlUHTZ
# DATA OQIRI5uSiQwxA1TJfBGshYcnqoLaQNGv0d7ZWgKkDNg0S8m3nDKeD8K3Gsny6vLStZUog/k1ekuAe8RTuNS6GXyilPo0wZmqWnwg
# DATA E8lHuckbTm+sdZuVdFnriFm+zi5chf/d3Hhn815ya2N7d/PtzVvruxv4tHbpLfxXyQLBu1QkDVfV7TjMF5oJBvyrcDjBYPguLswA
# DATA WlH9ZKDvN1768zzv1rY27jZh2M1RX4kF2/h3CTqhRIdyuaazoNuJwoMPvqTs5U2G72jyy9JhC82DcMMR01l2aqgxrhAehslHVN/7
# DATA G9ubb3+n+TdXlt5Q4oWaMkXbt95VEo/zpZJDOqfjU5FjGL7dvbPDcQLw56Pl5gq7wLfaiuaAiIE11E77aorBqa8EMgBzC7KlnYCN
# DATA KCj0LVOFAIkJIOM6o5MkB7XhSE+K6m0PfAfUDaeULq9cqy2p/7ecmpPYsio1ntIKxNs/KdWWK6a5qt8VyADcytVZ8DiS7xw6oCfo
# DATA 8bA1aFJvSqo06RuzYVNv/4YRDqE+xXjHw6KLiiJJn2KoODCwQZYNkVgOOr3WUK1lf3jKB6mhGvBD0ORXL7wWWvR+Ao/8GBz/HBgv
# DATA MJxCmMuPdd4VicipFrxKGx5x+X+QlgtuXdT1PAOG3y0dpe9s7CoWBvtocbm2DALNu2pq6sm5nqEJPLtllrKeHHbBDwIkH/V/kJgO
# DATA xYlyuWj2VpaWgI11UKlFzSv2+ah0ZXlFKyDLe8v7QGdrS0vFMyS4uDz57+/wsS9FgE3whPJlAH2Fs0QM5JV3s2xQqvHtjZbBZSsy
# DATA QzOvwccInv2HRMB6fk7ZPl9+ekNrCykm6VOdQBrXtBJly5gR/t8pWw4YgVF4rZIOVbsp4C9O8Feyd6i8A04T6uBk94RLQOt8njZH
# DATA hwOixvnut3CO6+riaRZUhYCnk1LKBQBASpZwWy+p2yLKCfr78gR40o2HPVF0r17fLyyXRg7uSHOGj9TPY6e/qQ0HIyeCFCqpc104
# DATA StOUOENyfr4gWhn3Ok/qi49aw0W17xeNdWBxOO4t4kLUgLlAWwnqspugq+gf9rs3Fs5VWxOt4VAsByfc7qYbZHvKu00pX0SaGnU9
# DATA kSL6ZRNuRQVfD4adR+q1+63uaJ7gGVFb4X9XqQhIkitJv3djQQwBr6Z50j86usGWJUUYi+N8uKg44jCjGVk8GZ126X1rPOqjL6L9
# DATA JIO92ET4zrWltWRR/acmPmi31c231Vbr8DfVWyQWVEGMr96n27wixbzXOVJXku7j1lkefLUNMDTDbFjd6qvLxRlcSzqHI/aPrD4+
# DATA yXrVw2E/z/mJU023T1qk5Lt/nyw+gQkAH6RFTRF47nY7EAKpzqfmQb99RqLZ0g3z/ng4OGySrEQnWrK6tJR774HnTnsPrAn/qi8u
# DATA TqM/7CLSH1UwmbjDUKN4+LBWeuu1x1m3W0W0jMWyGo06Vntn4D1+I/gEBgtHOvl6JN8cDzv4n8WkoRYKy6v/rzaL4kWks9ncev9q
# DATA 897G7gf3t99TW9RCiDQ7g0dXmxmohvJUFr51/97bm++AXgzbTtuKOtFmnh4MO20CFcl6rYNuBlWsqRcYEug8heSRwM8qsopmf4Dg
# DATA /efSctnLRqDRr1HdtWO1VdSKoxOrrijttUbphKsyccvnrjkQylZ5NOqTZfjABezH8TJb1mZzN7s79b9d0e4G0mtsDsM4D0XYqSVe
# DATA nH7rpg33c7lzoQAGg467za1HV+uUG4K8tPRV+AUlecPMe4xBzfCpxlmE7GaeBVv1IEImYD/njgiXf3BGJgcu/XIv/Hbfi7fvD7Sx
# DATA W39P10lJEZHcWaVYaSA8JkGCnecfaEdzykvyNAHaFpNH/m/Kt1ftt0DLkaJPQJGmLsvl8B2mr8N3sSa98c22dkvypsEvp7GKeb4D
# DATA B4GZ26xC24zqhr/+jNrNFCpGnH9/nEEoBRmPx3rp8M/ozGhnR8z458yShtjnApeTtAkqxpAICWx/drGopxbvsReIZUwzXuX980JH
# DATA TQSuaMb8LEX9goCc5ybC4CIZZE12liJ0X9g1X4cLxWwgCqdVJgWkLN/9Ai1qyGKLbP40+bKOBNPcPIdslHSZAjGewp8/1X4BQoqH
# DATA QOwCrzl283mu85F+8fJHHD+PEfazPABao1ELDOI+VJnh6+WC5H/6w6iFU9RK5lwEHhBmXF3AYY/mKwErZWtSVU2KW0n5REqprcmU
# DATA XL2254WpemefSOjiGMuTZn2Q3amLkkh+lh+OQpw4fhwcIRHLM5UsNDPbBjARIwbZhHkYNSQvlw68AEAR78UjKPp4iOz7IfrpPqzV
# DATA Lj+stTu5PWUqCZp5SOE61BCewCWX0tglO7QscXe0aak8bXvRDuKVYAB3M/rQOQbTXPh504wrjQ5oloDtwVYy/dXCgCDr0BomZhO2
# DATA AHhrB5w7rnsItmwohJxPMGJa9yMXqC247Pwm5nfRUTeSEfhpOYegfq4WcSn8Sh+zRV8fP25OryDck7o8hPOPkOxN5d9KliKJz/w+
# DATA 2A+D3qkK4jN7gb3+e9ufQhdifZzGZCOanj07seBqAPrG5YqpecpnckbFl/5Qwxo0QZIfjVmnKWRpGWl0zvS54FwC9Cf2DhC0H5Op
# DATA MQJRD6ueLClZSg5UPZksOD4dEaGe/UB0O7NS5QZGXrNjwRcqIkwtROg23liUokiSglx1iqyeYnQmWveeowLvc6IhSvuo01Q/Z/tf
# DATA yLJieavNOQ3TqTu2UHTmxFYvHHTFuw0Gt+iysLxNv2iRsxjMmTpCnOmKf1cqEEJY2kOmK3x3Q/GxRu4IzmlhRj1tjXltnY7bDmg6
# DATA o4tx3csuSI50nsjk+AuFV3bApe52jk9G+mpQ4eOqCeqtBsfygA/jonq+qCpfhO8WoQfgV9ZuZad9yu+gC2ejw0W6uizSW44L56mA
# DATA DvTHo8F4VGoNj8fg8STjWAKTCvtPkjcx/6gNxz37NeAzDNQosybVi8pecrLQf7KFZflKuVhzLqrfpfIbTwaQ8HCGbGZ3Fai+P3Ul
# DATA ZtpocEUy3QVrmovwwWPClQIzwtfYnsb15jbzUVuNswaKwkGpvGAWiGighPfsoxYEeIAUFeSdEqSSLCamtPpbFfdlXxeyaMoY4wEC
# DATA 1BYOzTak7p819ooJx2giq8l0646S5clwoKkjPmpRkcPrdbvAI9JWl3Bz+NgpRzVKEYkQs9f8iAwlXz6/oUdGUp+T/sdeZR+3hm3S
# DATA D3GPdev2nd7wakHR8064vfB+20s7A/im+j38L+olsDi6Mp/0H8vhaMgEU98e/oUTQX8B56OXiPI81t4M7QxQ7oFziYeYukFVPwYc
# DATA lZwdHMwvJwyOKi1Uz8nJKyIWHgRVJRQCXsdFkIVZ2ga928Nh7PtEXJwcq1b/dhXg3JevACK/qe/VL3a/T/Bs/iEayv6BMmRHB6Y1
# DATA BXOSclGHCig17ISa9indEGuurSyU8b6UDltqZt4g0hA0TQo3uqKFY2gdAp9uqm9pACtp8Yxur1cxDdTHL3+CoGU/9BUcvYy0fXhb
# DATA rIW8xDTWWJHZq2/jcSb6PN+mRZxANaxKwq4KOA1qG9LxmAp0AtiPVbCbt0B+Tc/PaztodaqxL8NkAmAGpZXrFRBQl8qBZ6Uf8CMb
# DATA 4ciKoD215YcjqreSrK7CRVwyMZGKQNP7dx+9VXrYvlx+WJP/qNqYw/CAQ3hcqgsAut0EFPi8dqyIZgDSEpi/ea6KVrmK6fBId+gv
# DATA L6/TBpjismTl+mUwKetY+JXa6mpt+bJVzgvZJXYu0WuXkcpPxNHiZngnoYc0goOrI9iBOWm7UUteTL7cffNRsCNvJPfWd5nmfoPp
# DATA qp/i5hSJqrVIhkLXFPKMdPZICTuP1bFS1fD0xKN7RzyE+L4tHo7+MOH6Am3j7/QQ1EMvgfxzg754oU3Hdv1ooPwUZbX5Fs45c1ja
# DATA DcQyNfzZzSN79R7YtCcAoYlaLfDayUXMPGuhsYGozSd2VEdb7/RycKFJCbJWHdEyEs3Ejrqa/QKw5iLjEdua5zAc3SbD0Qxz0Qbe
# DATA /oAiXIvPbGOR+dK3M4VFN6cahC4CIM0/XqEavUxYTQGN/X/ZoDRFkik0CTgmHrirfI7oj8Cr/sjFX8CJbaIJXwEX7kbiVO+lIUaF
# DATA qUbtJZxNnYcVZtJPiAFTHHUYjmflhmlGQwpfzJVYPh71YfbojO0fHaUFhmZkhSDx/RE9RdQR2tOzoL5Cz2zkhp+AHALe2T+UkJm/
# DATA hcDMmKO1FwUdw0Zj/10nMV4luTQ9dwCkp7a5E3DMcDjAAOvhzWs+lwB2bfAhBqPO/BGNRfy7V+gHKQni1Wk1wS0J0hrxtTNqBON3
# DATA X0ney87I+w7cK9H3x4nqtpPYS2Nu/mGTJTBhZFSla4HJqMXwE0bhs3frnygi+zWaGcxM3kiKgRrjO4qAqZx84kocyskJ92vpYyrx
# DATA OnujEjcHQnuyrvZPfTqaBxmYPbvky5/W1CYlH+UzVIaoLgZUFPdJIZZypNjbSSmGk2RM6QYownjdpsb5t5GuLi0tkdn9yVnDBI5j
# DATA OAM5J2JpP1KvAGbCe4z+kKqFZWwB94Ji/U0M4Grw3sOW7FPaCZQ2FnwTEQJPBC7Id1T92tqqftrpHfTHvTa/uA5vZBY4Wafll7Ju
# DATA GYIRjyUCQnzGS8yO/paNug7wGFaUlhdmhRC7/fICQYziWKxI0LFfEi/2beeAUhvxzLd447/FhACcmfkr6a7tmom/3ENH0xj0OMd7
# DATA +UsaWcwQ5xkwyqkJAilfjcLy/Bt7cP80Wd/arDjr8wLivQin52nyN8PWmQ1F+pyhydFM8WMKRBJgO7MmhxapcLLcGBwZ9zY74gaH
# DATA dWTGlRT43vK9xkJ4iuuZObn/gGm5n4bUkphAoFry5T/5kNeOCwx7U8PsGhKqCcx1d8tHkq35uEwaARdbBbx7Jbs212/f3bznRt/N
# DATA J5xYFN2InGIhyoIEB0Fe9iLUs+LwxW7/+JiuVufCxRKuWQRkBaLZQCMQnStR6EkVvFmh0OoSBuHBIyyqHl1J2VUU1Bt9nXAOExjC
# DATA 63GvC0JuPuoPBhnmpeXmIQEM/RXEwRZ6WmqUS8YFaUtAp0lQzbjbOe2w32evz/09T/P+EfRseWnt+pVrV1WHTtQN2j6YTCbz4XQp
# DATA MUn7bNDQ+TBr8JGW9R4RAiDintklXUwgIuJRWt6PqqlgufLG3lEq3Ng5GLCOB2L8M04K3NhjDJQqhbaQhzD4BFtoFMJWzOuLapUX
# DATA 1SgW+UFBze0McCzyZr/XkNAd7QN2qO21EaIAk/txLqATtUFHJ2fpxEH1IEiW2R9Not2g15ibV/VjpCgMMLDSW3dvV3fe3bhzB3V5
# DATA 42E3qR7lO+ikXl9cBPflLsgWMHXLi1QHIp+ialPNCbrsLqHegg1hSNQ5AZKMhpRl+Cqdv8NRc5ANO/027YVcwpOEPCXABoFI14F6
# DATA 1yYEidQwEKFKb7dGLQjEjZOWCcOvL1+vXUtfmcjIQH1yim7qjfTK8srpAdWmgRbUHO/+LQzzwe4tWEdLX7qH1vlcYPBMaW6eBRwc
# DATA Nzs56A7PkuqD5JvfPHfQDCZJte08vH1zEizm6qy1XFmaSDFW0WTBXNOO4Y1Tf6O2XFurtrqDTi/7NoV51a9cvbbyRnb1+kG73Vpe
# DATA fePwoL16dFW9Wb1+9fpq+3D1ysrq6sqVo8Mr15aXs9Zya/XaG2+sXj9aPli9dv2N1SMQPefdt0UTy0pl8T2qxlmHrbYd/EW/CJAG
# DATA NMQUSE1PFS8/zU4VzVQHGBhB7zK1JUdGFw6xBtQv+O11jf/BcAO/uNoteGBcu3aNXgF3g7+WCgdUTCYW4Kl62EW4oWo+R38GcNj8
# DATA eVQicOAEC1Sl1JQ6LA6Zot4gUeaH/zqKw/C24jkgyvckwBUDWRR/iRFbOlTbfxH40EQ+bWiRAvw7gtcA7HR9qZKoi82kEFdLy4ZS
# DATA 2CUbH/nwfcbik4m6j4m6+NDIdxRY78hfL0hWTKOoS/mexJkKfI7347wgXKOQeklqaZxfukTf7mk5Bmmv0Ps5mhM3cgRO4fTye831
# DATA QTI8IiRn531s38VEjmCFQfpYjm7buIDwagf99N1PqYnVvg+hWFjmO8rAFvc6H/92PND3RR0ZwXLA6+Xa6ETd14aNN7XLR/akMyoN
# DATA a/0P31qqL5fLtUM07ZXKXgn1qoh/OVzmyiwus7wSESxWXMGCTwidLhQQvL0MR5rhCAZpubUR7iaeX80T8iUktUq9YK/Q24JdQW/r
# DATA K7Xl5dobfDQGUsQ7929v3HzwDgzsdNwddcA8CEGnSyBVMOWl15fq1+E0BI1JnbQm+s/FcXswTayIS8HBHrkFXSWcXtCL1dETC/u/
# DATA aF7Vh3gm4tMqTGp9Ef5rn7Fr2SL9K5WqonENp34uKkLcda8aH4vdxHmdU7yJxZ5NJH67/hPWmhoE9H76S/hiAlgsqjjMEkZWnVSL
# DATA e/vCqo0gqWIXR0JunUK4Jee+E8n4ikYKp9ary7AsSzccOdpo0+zNnsdYmUIcSnjQZBENqEwrSfCNurzmzkf948V8PIDVQTzDWJdD
# DATA zg1q9UWYBy19xbrBbK/g68P+MDNAmbHPYR3dUvtx0QYVeLCGMTryvH0iGj88CyhoXLwvh7cgTbf7GiMxGBnCpRQvyaibw14tOuBF
# DATA aHwR58K39eXaynXLt2LEuXAxLkOB3+T/adkMBT+jV017kb2DsBAynOmc7RWn5qK1zt4BF6zw8ePHusJYFDj00WOfgmXJBXxV/jj5
# DATA KiDBrd5tNih4gAoekkckgRyIah5uOPzyq/ZxwRHmOQIKTpPIohKDFdXldvUrRp2FKWjgHwq0XxohgWbjyRnNxZOzsLsENl5PtB49
# DATA 7T/uZW3RUzS+6sUqz6lzYzOkFE4fDLt5iKc8Fe3vQrcvmSHl3Gl5i9Jck1nIfUNjD2ToaZvIqWAX4BQejDttpsOx+rMG/1krlcte
# DATA /EY0c5vmrFMvO7G8jM54JU5XwzUYkCVEA301SMns2ErKVGSTbCVeKceCUi44WmbbKeqxmQgBw/anAYF5oKES7d7Ai0rcZcDTKFmP
# DATA b/4cNQ4gyOeAMlSivAywT/76g92mA70JP7Y3bm/SX4g3KREj4W8NBJmW0b2AAzLPXVROVe725vbGrV39K0DVrMRgMeGhhedVvxw0
# DATA XRcMWsMY4H2sqY4BuMo0PcBgNwtArhP+1GMeF2Aai2caFG6hXJOLDl8PPbleJQuA8IO7UCYAbd67gLNUkBxS39l0PFQ07joaE2XS
# DATA YBYggesEYX6I9lRo8LkRoIfZ98cQ6uED1lY8mNiJ8Qpy0owFx8e5JMDJQnFwqQZ9jkZqdmZtT4Io19DTZgbtftLjopLUqlo3U5QQ
# DATA LJ3QjmhyP+lt+XNOcMnOm39E36uPo6FiTkJ2yj2FkRomi/pAiUzOMuv8j62jERyprW63/9j3WuDO9rttEGgfe6tLNZSdO3oJqytL
# DATA 6FiYHVWDl2t3Ni8UxdXnFND4GqB2PJ45l1/+X8aNRs0TI+rPMYti4vBuqk4VyntJELOH6vxUJ0DWLu2VTmk7gA8SRGfxz53+eHgo
# DATA H9zOwHcS96V4uv1BykmK0FGd82XcxebUTkAPMD3zTeoFLkDT9Ij+sEvAv8Xsw94b9iHvcCk96PTafOdDC3A/r/G8c3827t5bv/Vg
# DATA Z7e5ff8+7kU05xmhXfXWmorx3kCVw5BS1JbbLHX6FTudyUy62B9mWHZkbC2ntxhKqMcpI/r0M9B89h9lJf6Aqv9Gch9c1SEL4Ohk
# DATA mGU2X3h10G31ehljgOoVPW2dJQcZADpl7VqygakFNXQ/V4glMd6tddDpYsAxY3kTKi9KE3THU3sf9eggoiFWx6jPO66T6zTjNm0Y
# DATA rdGfmyElmktMT7VuDLFHwg07NXESulmqocNKoFRtpz7cl6akWE1dAQDMo7sy0J59urovXZMjqQRi0e+6qb2VfU0/KGgo8WJ3o0mC
# DATA y/3tzY2dOevLcZtqfwiqetm7QQ6zbotTA1NxuwNq+l1z1KcNpbM9yRxkcH75H3by5lzf4tHmOP0ZvGzuFawt+AfpBwjvn6NrzQpF
# DATA hLnxUzKRJN6IcUNU91rVI8wmuboCwVRubRDPyHU5j5fxGI6vwJ5eqP1wLcJdjL8M3QoqIkYf8IEYe8dEZJ+SYww6OBdHUrua7nu0
# DATA fe+yHQCE+5uKWCHnKPy+1Rqst9v81+1hHwP6toadR+pGDu4i+86J5p2fNmkG+t6FdXmbSfEZedBouamenCOma2tQVteoQTZE4oOp
# DATA A3fNzhNV87q6GXAKpBbmqyt5oizgawaMxmRuUWeNizcCiwC9oQOH+wX/2MMGf4mjJpLmRI+Y+aSuqGGqTz5SopvVtU7m5wSyCZzK
# DATA 4jaqF25D1c+JqWfNnaJQwcmLC0b99UL5xFZQN7IciG/xXWZh7Qo0bHXUwsENi5VtaUQLDIkShLY4WjDU92I+aPFbANSps5YAwpG5
# DATA xLK6WR1Y/YLOaRzeZt47STFFNX49tVbv8CSCzR7myIzCW3uZMl9+wtj55HKHNmbXpZQNGqULXijL8+dSlZnhaIq9THLYyMzxQniv
# DATA ky7OZEQkr8IAW+qFfggz8IW6nUjWaiRTb9xSqOWg98Nuiy6AkZumyDinFfvyU3FzKLWtaF0OAiMwc5MsgUwC4tDFQyAWyteO8ZL4
# DATA l9S7iKK1IcW0Q7ZVuGIt4rrNZ0ekrtuqRAvcOld4ZHpRLOEI3QZfuVVR/5jkShqJk+nIuYsEmAFmXunj8gwtgpar4Zx+MirRSe6K
# DATA j2al3eAElqwRiwtXBR9w7Dq2TeGQ3A8XY8ZIbtw+Uz5fu5wrpiyAMfEUZElkxUHQ+F09LhuW5N6yxKi3KpVzdy9D+/ErzyBhAOHd
# DATA 9FP0ifNM3yKnJSspqm8nMhWl2Fy85n1IN1n0x6EZEDDiMVJ36sQIXXYGo2ufhnBy2lD3XooBimMWFqpACgJOfs9CX4QrGW5GpynT
# DATA 0kJwxdE0Wi9AvQuI1e6TCNmWi+FvhJIsshsxtRoKzrqu/fgenzpv4PT08mN1bD3TkO0iRy9CqvoTRUeCSYQLebJ/CvNJsrT6P5o+
# DATA r2tli8rcSKRNqpTGbxlQh7Q61E6yJ+xyrqgIVYHTstrOMKVBR/g5/FlGk9yg4+S1tay1YsTyOIMNFYSYrZ0u73sRNjflwANi0ry4
# DATA Ifmcu/jRw6egNDhg6hPIsaLrXs7g24a9MZQMTIYYacGBLMG/nHNZm4bOia3UE61r0jyZ1oU5IvgvEQ3VecSCtQMp7OmV27cVm4r0
# DATA +tk6RNUTB4QJ6lJCqdrbOYDjtbMdoMPd1nCzd9SHEw5cRGr8W8AlNdGQlKlraDZqga9NCcxDlQRyj6j7r0RP6o9aoFxTHWmNVDe4
# DATA hOpd02JT61qaB2cjnLElWDqosga+0i76KD9M3kyWl1bWLl1aQbrAZtSjq8kl/TzGAmCMrOPiniS6cQyszNo5qsfy1lGWYCiDOCL4
# DATA i1phzyGVB3TEwhYBrjtAiD8pnCAcUDifuqAvsKG3i+IMtmJT0mv0uDfu9nvHX0/DuvKixvNBa5hnhW1z2icsxEnm1elCCb7U/R2V
# DATA x6jjtMt12jkeapmMrlFodj8ciZtUk1sC35asdVoxWwFWp4nL2VgxBLJaoeyN/GJ5Sf2P+/j666/fhIlJCMeedK/d/nHnUFEZEgvd
# DATA fpPHww4iJnR6oz4SDsZfQkToI+i06kZWU5UtONImXrzkUas3ySHyykaytGAyp+g92Fe7vAR/9Q++19DDI6eZ4UcpjrSj9mjD38QY
# DATA 6cvT4qkvM3QsBh2M/5p4HPTlciNZ9hJ1DPH6QhpBrKKGd3DSeYV5UqGWN+VEw3YNv1a31NaBuseORxldVdNaLcVMl1BtkQHjQQ83
# DATA ai/c1YgHZvJzYjfSKGgh96KT0yVZCybmMYGwJGbC1CMm7vKUXhki7sUYDtQT9obrp/xSBO4pH70pqDipEs0U9UCwuYCrmY2UYICZ
# DATA 2w3n1qdP2+/1Oz2Yz9IlUp7GplFe3DztbfSiNJUlUzpExQEUqbWjtzF3ynjxoqiyYgqnoZ0+6Bkh3kpqOmOfy4m4lxFkDzkJpx9C
# DATA n3CHLvWvLS1BwDPIqDmHNCNcSLP/ISWCmU+rR3xC7UkxqKLlq1Fzf04/4Lg9GY86XQAw/rA5zlvHmV7N2hHYj77lUOjl5Opa0fEr
# DATA wCbU7jg66hxC6o4EKkYmq8SsU0Kx9Da05PvR+6c+lfk4wP1KvQpHQ98wEPAFCFJnYVNfnqr9b7Ht9P++kWw8OeyOcywMabZgAw2G
# DATA 2SOY6aQ9Jq8DvfdzQisASVQfIOQCFEvdBV2uOCuLZ0H65CBF5k74PPWpxHh4ogighOsv9gT69vxVstRfXl4mU8pS/+pSBJeYDHck
# DATA 2heRnk1UZkrH99tBF1L0CGtRS90RO2Ch4c8qydUrV1avFmeuAn6DtcxK2xVZycdqxkbDcQ9Wo12QjYtmtAZLk5WwoXg5Oy3VBhqZ
# DATA CspyfUeKPk5Kkdd57Sg/6x2WdDk1ib2+xvAymA/qBDNuCoOzmNQj9MeabBzeq/4mV08BxDZIhd4ZnSLgEsobBa5PNYz9YJfQKPTp
# DATA FtIjVA6mc4DvbMi3m1sb+DwbDv3nLP10TjFmGkzSLTArIdrpsLQMoU26+IedblcUrxksNIPcRM/xZqiTkAKUhypiDIQOgkuA6zpF
# DATA nnTRSSuOnkRgsmzgP7D1FZUBCY6HvjqKu8QvY7iyOFRBJh4yKqZ5E6/bndZxr6+2+mFOOGO6sGqKNtfy1dXra+Ua55dNx6Oj6nWI
# DATA AICu5Ep8zNQt0FGFeZX4LRqfYF0OEp6WRHpTG7RAvBLiFm71x12SrI7UxZdEZWAWKOPJMVh9o/fGSRqA0yhSoVm5jZqcE70mvdXq
# DATA 4aVDHTrdM9xY4uy5YZwdxBZRTB2jPdsacwb7Et6WDKGD1qmbKW6zRQ94p2jXR/DrFaNk3Rs02pXEisR9CLo2SRsCrHfQB6qJn20F
# DATA lCVfBWtIrCbvtQb5SV9uCtSSqv6Pew0X/5jgsalQo4BHSfiVkafKiCaG/UaynjCOgSaL09aH6r5IByYAKGBmPRLdMN1jJyMq+v5Y
# DATA iUuqrsOsMwD3Ga7vsH+SobJQj62WbKu5g5Ct5MMsG5CoHFn5butM/Vex4f4YkdFpJIR/hwpmwICWzNVi4+mBat3d/n6F/DtZCJsX
# DATA LlpvLtspB6rPdIaZhQHjY78ioX7bbDO6nN+zRLqDsq4cplqa5LbHvR7KQIHx7N8MQqkBK8UEjIXq5y8cOyFjigh1LKK/s+71kyKk
# DATA DhqETP/rGUVZBysKozJ039gK4WeQBxgfshht3bpek7pc1t6/mhMJVO/ZvmdnKZdWVm+On05T8Kd2JiJ3AnMLEM5oMgNK0U515Qw1
# DATA xfDBntZFKirHKaeHrlrcFcmneitZxS9MPitkC9xqqL79qDdB4az+CeGaP51j+qweJ5hE4eQL09Tm5HGCaTr7LJDRXCU11FAIwP4N
# DATA BmZNc3tl7rUH6pqONyq4UIw7+QnywaR1kAO362bHLczACJ72bmWWnPFAI9FqEWAE4DBVf+ItjUWWvJbcyyAzZ/4YfXmQW6rLPrh4
# DATA +PetKae+scvjQEnSEEa12OtCL9Z/CSHoHaP8i+jiCpsOp4YF2K7P0V7G6HOYQw8RIj+eAVwb1+DpXYTKKPCl0vrIS0xDw+Nu/6CU
# DATA XkrLHsWCLg8kLID17VLu8cARm1GCg9TlJf3GuH24gMLlaRM5Ff4bwTH/ZFKZgzPEs3BeX8Q2zRSVotFqwKBNhnUxQlbB0Q21SMOI
# DATA 6ltpChCK3sIB/2qKmY8o4tnLn778iTYTRvO6A40hUaCztMuQvQnAAXl38WCx9CxMvZ2DZ5HxKYjx2CncG023DptGg/8sf6ZyBSVL
# DATA 4ag8JLG7hH/p0FjOrVHDE8WxD+qwQJBVot84e4ZkOrhLwcZhMFQBCArKlU5/nEO/xGPFyUCtchbsKMoEDv4Ktmbpk0Dv4zpiejen
# DATA 6x2nHOeEFPSLu6wekWHSVdphQnKvLIHdREoXwP5r0eLq2gQvFFDl9I3unYSIjqv5HsLDERAc5dFT7PWP5DUKlu9fM2PVMHFq9/wW
# DATA HoVdlZOB0VQYmIoIUYvq3eKTYQvBbyKPqzrvw4TuhHrVaH4o4SAS7sG41+4CLtncrpGyV6/NJv1FUInQlBbO6D950/JcT8oXBCNO
# DATA 4uwLnTjyGeVNEacUuHCgLwFMqCvnffkUEYWhmh/jM70MAocPgO+womfglGZzwzKK8TMXx9zpYJzA9A5lUhJ8WO0a+KtJJOqVI/F4
# DATA 6lT9y1wZY5y5+YUBX1eDRjRmSMlO/JcPI0mEJqFKP0cBm0CpZeouuFaiPk7JaSiRdCBPnVBMg6tyMug/hntfP88hQAlEq8PWkMwS
# DATA veyxqIwuCcLpMtkaH3SVCIYiz+OTvmpBXze16bDVO0tY9wJRBzWh0aFaOgSXKQBcQfQFXGQkXClYoFRvhYngXBEuEPIzjtIRDWJa
# DATA nQa7V2N0Vh01m/gn+86D7gKyNmQyh73QOmO8K2q51PSjbhDaq8Cv+83t2/fv3flO8hH90pK7eXDv/tv379y5/4FLkqMY8zVqU9uk
# DATA l4jQV6KIL0mnJb8kfQfqfJvqpq9uzyU+dBhgtx7cJP+s8CA2mA+6/bNTigjEOjmUb8pd9rQ1/BAv/um2rjj5nx//EgURnafW+vTD
# DATA XtPimtpgD3sMLsLwHzo+1N74RBaxYqdZk03MNSmbfJkyWZluihxh3NWg+D+6NYoz0sdphtfauQwlIXjgMy2i1tD/js5hnFwCnS1E
# DATA ecprrTbhYtAGsZtImKYpe6Rdt0UsZIHIS847BlOJZfMIW419yeihkL8B/apw8RVlffnP6HoGq03I0T8kF7QwFBQK/w9FAYCf+mN9
# DATA uxGni/5Otu8nc0HwAU4Gwl50dfXo0l6a4NcBQ5Ld0OAM+/uxWtVx4GYbfQEJzT9DVFkbcDi9MWJjZkLL+072JvNchDPjfF4GW0gi
# DATA Q7/gPoOSO6mjPke1FQ+4avbR8xsetjIeRLBe+pYYzxddYyuKaB1mAD/EHcx+iQBQLE62WqIBnfGUVKX+iEmmPiaFj0Zxexq2C2hv
# DATA zxUDz5NqtxWgibCr+59UwV+DlKAa509wLJXE+ksiYjl0DnHLITgUId84hOgZktPnlPpXJ/19UQsbTIkWLQ6x+QZT2HOllGLmqaVo
# DATA 8leEPaFxtcrhWP5PRIn/HAGMf+rFH6AXrKoyrJAAhcLaoJPPiSz9WAZFnGE9w+xYXXfg/hAfNO1WqAJ9bQ/b0U2nHiakPtYR58kA
# DATA Y6zQ1si8HrbWWK1o1aJ2xDf+fiSWyyJyVSIQdga5rDpo5fnj/rBdGz1BQDOBsVPRcDgVQrCp8CxW+DIHfwAQjRv35TI38vkJr4hm
# DATA d2i3RjdUO2CSWI8IeiChi+UNNtqX3Yhq4Oi6Ybq+FipSvKRKGWjiOr3jBpvQyo4bKjJmX7dCmQFQz6BuBzKpKWzwtzfvbOzADAfC
# DATA rh2uOFwi1hE0uqOZ2h0yGWt5NtxjxTQK66TEAfTuKeGko7/sQ30R7/Ta2ZMZZ87Ln1aA6/wosS7phm0haHqMkafpvsxHxjSM5EmI
# DATA BRp00LEIqWtG27rj2g0H7tS2Fsi+4CkTMBoUvhZXGG0ttC/M4nuWQ2wmozgcVFzQJ96VCacKGLrTE1pFW4Uj1hXB0qi9rub5KcJs
# DATA PnVkN0sUKMwU1Ft2F7kwLRsep/osx5pJGHMQ+W0bIueMPs8pAH/fl8Nm965YJgonFKbjX10qgiNt7plgMDtPDXeMnt3e4CQ7vFvg
# DATA dYQc5Dib1eNf0fGMNP+PEcDVOgsyx9lcNDGdLgSyqzcxQQPzEodPIEETEVqhxjyJz+503sFWXAvOzsUALEkdzTW+1OqUvXv11RX3
# DATA ZJm5h8OYLFr/6HbmBSaKGPc0QEI7nVWpIIBgHBdY7nnoPb6sROmxOufa6nbUhZtcDFGAnC6i7CpluD+RBss/Kz7hJBsfo3YKh5bg
# DATA R891ep8vX4Qyo27lW2GNby6SUYuxPauXFlmMBjrFAB9XtoymFPryRQW0UUZ3R1+9+PJ3pNmnW9PzqFYu7CwIQjwf/z6HPEq4tEz9
# DATA +hI/TfCk3JmI6GGm/Sk1AlP5ay75BxOH6uS5CMXcX4kLx3O+wTxTffst5jyBgVPaEL5C4E3EzhJfCLUNX4n9WrsZ1d4pMUGDD7z8
# DATA Uc1m2EU+AGpDI6eINFssw2heEZdekDCt9EKqHMTE5F2LDttDdBY9xr9r65yMegvfGE2Q2rGNZlPJ4M1mWXwJV/Smzl9dSvuDbKjD
# DATA jA5P+qAXaTCAIoAgoywMysI+g8KPhq1eDvkZEcMPZJwqi9v4jfybEP4gjTIEEuhcqa0hitXoMlLlgPWqhJgiEGJEUIK/jwmGmJhb
# DATA iuk28pMqbSVOuto5OhMPHJYFOH7BQwZBD55z56lr48GxTtYH2J+dUVVkeoUEJaBVF480iHJVZJQEY5XwmsAGWXXqPdauWNLHYsiu
# DATA PKYmmm5oqModkJNV8Jo7H3+px0FvnckYAYSgWUsLimPXXSdLJBWjdoaIUlm1quN1bxQV0AGVhQW0C9LUZuydUZKzJ4sXt2EPoqmt
# DATA GJy24s6eIkBi4Xta+OL3TFiUJWdqXwAEPp9S05AdnCAIcnicN0CpPnVsitKmdYzCU+1qFJYUe7rqRGsXlLf7hq1ljXRGT5EK1WdV
# DATA xF9RH7bQqtZIkaiblFhzapOIE9v/8+sAfMnqKaHKWLIrSr+2L4Zoy8zZCmfAMBVgJrgbU79jsMzgU8oiN61Z4pTukhS25VeP2Yam
# DATA M4UIq55z8Z1PabfN10tXog26vLw0c+vjoWZXWecVTHXWXGd96e3stb3QTENCl+K3Og15WXrKc1n8B0qLFMrwq2bkAAu3SAy+wOkB
# DATA PyKkTi+W2KB8eMlgxWc6NJitUvgQYAMhVg5zvJY9lZD4zBixfFBfbGoTugxwrWGOYA2U5Ic7xzK2Mh4JsySL2BLtlvDnKHuJNDHr
# DATA ps6nLgVYuruUUgSUMSnIU4GAKYdDqMloKNc66efgs6UBeOOLKIQ4u4jgHE3OzPim5C/m9Cr5qK+786CNjH5dlSRY8zl6LESNekha
# DATA QY0+En0cZMbvmr/ewpQFCZtBRQZ4DvMhcSHelwWdUqxg/c4dF6HLMSPqLF54ISX8Dfl6YAHH0AneSeitJw62C0wZ9dfm0uT+R/Nx
# DATA ODH9TicM3LMdRRQcnzKQtQGCC1OQweimjbJNGGqMizDfbIKDQyyz2ZzcwF1EZ+54T54pisDICy5Fu6vXT6cTp7x32OmlB014mVE8
# DATA RM0iVUytz78cXIjYGUSjCH6LpbOmkjboe35QZmbrdXHOqRVFtPcndGD6MGMXHnGmRIIyLsg0pl6dxPWbi8lIDl3MHfZFFtG9K4rk
# DATA jrlqbNTkF00+kvPYIRhyTfzBn9jTcXYKG1uTXm7DLvgB0XqpPM+gYndzQaOFkN5Th2jp8GIHj3cFl3sFXjT5hXMiT1nUojme3gn/
# DATA 1i9tOnRdcLpxET4QuZ77PEZ7fhRtYMkSSOxCNA+ubj7KwyfcnPFoZXRE0lpXPGuR5TP2Mxtz437KpBimP7MdwdtsOcLA+N7ZjBGQ
# DATA BJR2WEbgtD5taJVk1gg8N1xyRe70BuORg16Dfj91a/KEyx+5wNYdb0N8GZcpKS7NMtcp3BcjMUQ2qSIym6YmclJbY6m5KGiuLTu1
# DATA Od6985Grf+WYtU0LlVrhvqUOOPk2sKjoBi5GRWxB7tcMqzogCM6YKFeDKdYCnzfp+YVYilHY1qdRjy5VmiUtiAw3UTaqUwoAcc8Y
# DATA a6Alnd5DLt3k0tN6GvIQ/MFfzuiW1Wr7UlgF8iwgGpIuEiPNi84gpzPz+2yOa/ypD2tN+UGmmam8IXpLjtzeb8QTwMAFSA38Rtz9
# DATA DWR/Y8MTzUpE6/35LsuFx6KxLUwlEdq5qlhp2s40ci/lMKIfBO4ezi0oombQS6i4qvu3DGPRCfMKxZt0uli+SAe0PWPOPugcsF91
# DATA N2auldPWzCUzzHMOncHMplHohyaLHZ0pCtOkJjHyikgxNLUPnNDKrsEsga1ziplv8zOLB6D+rpEPVw/uD6UlkcGhify12RR7jCN6
# DATA y0GdJumRiwm6SHnapjgYiKCaeaCRIRj6M3SkxDS6Yayc6UiN3Q/wR2lQ0Zn+HGIzn9muUmiqi+xzQ7w3IWhXrvjsUJVxfP3wR5P4
# DATA YilkB272KcOKY/mjrCrfwvbPIBGygYani2bL+L4013Fr0tbJo2Qqe6Mca2I8TsEiFhBJWhx5IZtx89dXCBbVNNrry3eRyY0uhHzo
# DATA ZP3y9b9/zgnlVrEBQGtbEIJMieFmVDPHKXzj1c5AbS93BOYgrU8gfMwtlmglorF/VTE/Shqosb/8lfWZRkdJzp4NjpEvpudhCEDF
# DATA DX+YdVNJ64HWk1OGxphHUFbmGHU+iCYX1V8BadUpy7nl/mEp2oImk2MTvHdL8lU5prGtJ52BmmGwBtQ6AyPVGg0PkFrncCSRC4om
# DATA CdFQF/zgk0DNraveLwA7xg8rmPYlzPVSFIbiCxdqfzwibfcjuGVTaMo0JGuqQYSwFF/l0OvjAjYoL9+itoXVPYVPSibDuuChk3DJ
# DATA 2HYu0XmiGQO53HogQYtKZkvDCwuq3SaSUrOJw282gUibTZ4AJ3aMfIIWBGRTCAoE2E2I6VOfJnToPf6vL3+iNu+vKf6iwMFsZjQC
# DATA Nqf4CyZkBnGGAA8E5BICGO2c5aPsdIOSoctBlN4HqsDeV5L3sjP+C6DK+c/7O/wHosX89c79e7cRDgqflmVc5CaqZjD1U6d32B23
# DATA NRof5nPK60kP0R9w/Mkw+x6B31A8GIaGjrvdBBqofc3TV0u+/DcbNfryU4KOYSgPE7xScdFkfkpRt4IvUxyLm/Ts5U8B9exCq/Hf
# DATA /ut//0n/pxjRQReEC8VpaoOzr6UNwLa4uraG/6r/+f8uXV1dNX/j8+XlpeW1/5Ys/SUmYAxhMKr5/6Tr//rrrwOvUQcIGeB1gC4G
# DATA xOr8eqSX7AD05zDrZq0cwMooDny5tlJ7Y6W2sLB7Ap72siCmykxGJ+ooRVBIDuNCKN/OMaQVOcm6A4wWOwEOC3Cj6m1/fHyygIXM
# DATA nSvZvbVVJSzko6wFWGNo/IZIdttHUCzD05PWo0z1LoP4D7A1t2uqb9kQg+TbSuo4AGkD8PJ6feNAcCjPUQRefpIdjgm/A/DvQOgm
# DATA LNIFwMOedWoHLDbdnTWeE3Vuy06nfyGm7ETRHX4v/w/Y/9euXln29//K0up/7f+/xP/ScZ7xHSS9sbCgNkI+Ss6TrWEnP23d6nZQ
# DATA J0G/kgmGHeG2LqXfHuDDxUMsk5Zv8LffezySxUBie5wdkBWmbFrYuXV/CxOc3cdkmojH/HdZaY+Sk+W4c+oa1d/32s7rAN2o5HcO
# DATA ndA5zYLIFX6f19mjvLgA3IZUNfvQw6NxjwB2htk4h9OxNOw/LnMqNp36u/84+au/gn9qnKnOQTSQDWFsSqpKW1UXfJY9GagJWh/h
# DATA pz0QOz/6KHFevInZeG/DraZcDr7PD9W9Ka8pvnoMEAGqEppT/eSjj5xry1zfXE6W9ai4KAvRuRtfVqc8OE6nuCYQr89K+HXSeDNa
# DATA Ff4uq5meLCy0AAMjMTOubtKPOnBdKxF1VTChjE7HqtcAFJuvLX53b6n6Rqt6tH9+fVI1f69Nqmvmx6p6cf2N1sG+80T/vbwy+eZi
# DATA bZTloxK0AvMPWVfExEG2k/6RTgb7GikCIf1KCoXpsZ67byWrK2VAAVaUAevGEK2bPdRt6HOKDhj1XVttmk4LMsPd0JiYim44z/hU
# DATA SpLltf8pXDzBzS+haau1Bp1d2HF5DZDrHvQ63x+rq3HyGM7ButreON5JMuHGFxeT7Swfq7Yx2WHSwgO7itdWjZxX0e400BzS6JnO
# DATA tgb5I2A4fUAcHWaP+od8jh4lw87xySivmWUzHVZk9prZX/ppWa8wTr4/ley6lyAvSQ5PWr3jrH1DG3RRGjB5mxxYBPKop6FSoqCu
# DATA Wk6ovWFnUC1owRQiIjpMH/Ciuugh0SasWSXRu7ZuNy38p9brPy5BbM/yUnIpWb16Rf33+tU1POfAGxa3Rj3Zq9VqtIE4rM5Zm10Q
# DATA ofrddnI8bKnh0BX2sD9UIx/0If8J5CIGrMSxEpvUOiA6uMFUrKm1BZFC19anJMotoJ7WoYFWRPxoZ5FBBusgnY5oqXGMLAbFFlT/
# DATA PRfzEPNIK1Ew+1qvQ7R7DnM+qeBKnPPsicmbTJxlZmatjqQaSJylc14ydeYNYdnqyHgBmagLoYXrW5siyqzTUot5FywzR91+f4gM
# DATA lEihvY4pmwDnGxNlL+Nimg9Vdwo4/FvJOeBStkDTXwcg92ySKIJSBYOW9MdhQ5NyMqkIF1hgQhW1p1vd477asCenaiTv7oDvCdLQ
# DATA FCb7dn+4SWwpym4rNq+95LzBQ72hDrutzml+Q0KUq27RU0D6VatA/g22CtvUuek+bAcewL4agNoKhwATp6pavJSsJ+3O0REhIKPt
# DATA AZFuFcv5UFG8ZauQsClXbAz2oibhWnJpMZk41jHumyJd+guN8HSWAy3ACz4C+D3yzYY8B8QJiPvrqzyVRKPOfrH8f+rOkaxfc36o
# DATA qy5HY3aMnBdH8CmbdFvB4SzqMWe0rW0S7sQZ5ztSK3UAxccapVnFrGrtsVoaxaQ1ZHdrePyIclQ3AOFfzw/NC9UOcIlq3ygx5Nwl
# DATA yshM9kmyBLz9MaSIKJHM+1aNqnqftMhv1UjcfauWD7pwr6ulgFKdvPUWJP16s5Fcgz0eqM+VFDsYQZ5noMeSkY0RX6s1GCyieYKG
# DATA mC9qwZo/qg6O03KNerN1XC6dR31C1SB6BDC4g4RZN/OkDsLa7fXd9ZvrOxvNB9t3KuqG/6SerFRm1LNLoN13O10lG9cV62kuAdRy
# DATA p93NvFer9CqobwJcKT88yU5bNHLVeqmoW+VangEa8FZr2FIkRZAG+K1aWjW9KcbSHgJPc1sCDgpJwBS1K2kgAjWCTcv7TInXWpKq
# DATA 5jEucJsvgdxm5yQl8HSAzXT+jgQdEJFAFCH2lshxpeGGKJf42TRGLOfJOizsPLi5c2t7c2t38/695u799zbuNR882LztFl/f2mKn
# DATA hkqQFGFKddsbD1SXsVKrLK6BRFEiiUvtIy+bA9k16C2HL4tPcUr1BsRtprhrLaOpLII9/vJ38AgxFMHfwOBQ/Fggz6Dx8TPM5myR
# DATA HQKUiriG/Rdf/hLtl3F8Rh9TqIYxV3runnRGt9AhIFlWx5IYKWP18ViZEX8Tne1wO5XotkM7HI72PqUhO7ckUIlRQ0Xfkyc3Fv4C
# DATA +p+m3f1fqSp4uv5n+crVNV//u7py7b/0P38p/e8WylF27bVHMGaCATWr2rd4owjUJ84tK2urGximC2SLGXDKq2v6FyiC9N/9fAGx
# DATA 2sHvqds50CY28LjQRYaZ/gtMpeZvk7JDPxllpwO431GF46E6kg4o5FHXCu4tcFgvmKopgoGBFsj9DD1/0TubNLhH7XkAQDXep/19
# DATA 7+ad+7feK9sMiIDz2ab0h22Ivue0V5QDUdhoCTEdUUEBL53ee8mUBCogFKrtNDd3tjfeKUnMbQeEW2cahRQ6sZwy1vBaSjfvvb9+
# DATA Z/M2nyqAVOGiUHlgtAQ+phsCsZhB78+XcKrUAZ6pp6XyJIoKvnTtWnlWj2xPmnfhtLq50dza3nx/fXfDga7Ho4kn1KYMuuKnDDLO
# DATA hQuO0zutPP7XyViFT5hEooWdVDDCvQLfolsHLkXXfBAuxIxF0DkviFxrgSsld1qTMfkmEciuvvsbf6DC7tqSuscUUsj5GHgE+jcM
# DATA YmVp7TqG7T58iOmPZFkIoOwP26XDMujDVuER/1RS+vLKNYoclF+V55kOiuxFaQpLsxeNTI6FwX3cEbgRYExx6ESiJ5PQk3wIJ7xR
# DATA +ghsMlsNz2bp/NIlduTQEacY/RFGFU+CnWur07nTL56uJj5bivOs39FzdW/9/fXNO+s3nW2sg5spYFa2eo/e7GQjUODksv17XkS0
# DATA X5sB8kf2IAEbTXMwdHjGLKKUnvRzVMgfDDttDONPe+BaWXZQ+rENUoj6vVVPyWEX0kvAroZE2f5M6/7Fstyke+vVv21V/w5Q5+2f
# DATA zVp1X/EvRaiTlBR7F5p0jjovmHxLnkkKgdj1RURmNxiRBpSTSRQd0vQP6fxnJoMXCOT9rfvb6MJMAAzGMVV6YYn2zZ+Q5QT7Ifcx
# DATA BcdirDj3Ub/CutR5qqrQp6plDXobqjc1vLnJ9VaVIZAPhqYbNgNFgRRwDtQz+K11c/q3xvLUv78/zihzEfw4GraOUfgwhdWRa1pF
# DATA DGtqDV/C4a94w9KrsBx3YK819FhMFDZT27S6393d3drhmrc3/vcHm9sbt1Pn1DE626El64quWnH6re37NzeAjSkxi/QWOsWzukys
# DATA j0cn/SHfSetJelNdqBWbQfA2//r3wfr7G831rU06adT1Ap3Fo6XMTDBg6AcAGGoomBRT3Iu99G+q6vbyuDVsZ234C13iUrWfakvq
# DATA /y2nN+Ilt4Z9xa33EzOrcFvytJZA6iigQXs09tYBrije0Nfh71sELtaFSPOKycyYkwYV4Arogobf1fC/UO46aFXVjVyrhli1hsr1
# DATA PDP6taMMGMeMOWKAZ8U+eaAAN0/e3PUUr76KKEEX3erWqRv0g7RwaNjSDdf6H2p7EtMPxce0DqEDpFcAtSsIeY0lgCcZ9z7MG3v7
# DATA 8ALYMHW7RMPBt2iR0dUf9NtnajLh88sNfM2mrBudoxI8fXPtEmaggf+Uz51JuxHpl65Y9WxCfakNIGXozTEobGsgn5fwuboMT8w0
# DATA o+tdAz3uKC81F1dvD5UcTBWVa6M+6bVQmlPCnJ0u8oP96COtqcXfrzUaaR8ty2ipo0I1s6ReafNCfBadejHEBbNn3SrUi4nG7k/O
# DATA D7tqD2riQ3qEsU8WSkjcpXLjTUPM2tjdoGVDzr7YGnQWyRi+aIzh5Rtq4CXuv36q3VxhBKyaLkcGYHBibuhm2QAetlpkKhffqurz
# DATA xvpw2DqrdXL8l9EI8vJb2rDO/9b4X/Wt6vxr7kdQTznWXdmk+gzK7S3tv0Ua8bl7vJhexjDN7MH25i0daKErY+26YjjlUtmorNS6
# DATA +PoqoUsif08B7WLQxJ8CeKDRTkGpz8mtk+Dhf0tPo5opPBwqiSqDgISQEYXyMJEuzDaAuOkSoRXTPXm6LzVlvtqqsXwDuAz6L+GV
# DATA QRU4yEoc5WHvAXyB4UNH8RUKw65oBysWiYpvUOElg9uQNwx8NO2w3Fp/Z6O5eRf+G8pTeLXWV//abgYX+9bw7LYOmykRwAikh9WZ
# DATA DJEicMhVuoIf9buKQTsZDXT4Fr0qc1i4VolBxJntMAtmpAJFwPk0ch40pPhEOtLI+YulHDVqTGQv8Uo4iZ9eRXAPEpKgLSxSefFd
# DATA hK7/vpTNfwrRnwpy3TZ3ZyzZERKXzUC6j/Ba2SEmcIZovyoDv6PLee9R2VDmHlS5r6H+oDj8F0UlDyMmiEogWIt+jioEZyTqQqMW
# DATA dlgyA7G3lfJ8nWd0+WqVgDOr1YG6feBVJ2NgTQmAR70oBvwomgN8rhYUCSy1k8BbLjoX2u/euNVLB3yRFXfH/Ok72hdtWaD69Vu3
# DATA NnZ2mm+rHQviLWVlxHs6sR3QE1rUGsyNUsR8uEXFsrbprFXfK36ctUHH/ghu9HpOSPt4I8lPWkPy/kgoQYziQGci6y1wP+HUTymy
# DATA 4AaxYHNjxuGkOOecCx/FgQNK+I5t/rQuRpZG9r0qgAOeLOhcL1CX7RSwHMzzlZd0dBl1Q6In47c8boKw0tgX0Yr6oxOAwy+ox814
# DATA xXf5SoIf2aQ6cmJqUBNkI9CX/NdMGlU9Vw4gB/aCwfEIvuQ8xaVSk3E+megThAZU99KW7qUSmgYuDOeXLmlWrDEJ5F2ZM1XqVD7m
# DATA U9A0XLpEyzeJXJbF1FlkO1kxwXWcp+gwpbquCTqFsavf8M+kkgRkU2GasUelf29Uz2Sv+X2TUsbN3oLqvNR6iLsQ3vzg3s6DLVAP
# DATA mLtmqAmCPEkSKMyA4FUcBDyMHYwpeyoWiFt/KskiDD6jZEhwNJD0TCMFrQ5qCvX2R7hae4ADoquj5YEOST2TOZREi/rlHoTE6Zbt
# DATA YUXPnQ681vD4z5zTfev+vbfvbN7ajUyznF2M+jtXZ9sIFB1dRSuUJZuar+tvxLy3RqMWcC+ApAgpA1HOU51u0M1PLOZBV8JT4I5M
# DATA vwz7OZkW1Cc6Bg60JagZL3rq27y0d8m2CZNcLge72QwBQ+e4tOMwgnA3xB/2nSxnyPBL+KaifQA5irK+4HIvQ5yUsIopU/AWtRaQ
# DATA wBLtVbWDq2tsOcDv9lKKdIBUZp5FgfD7yfsQlWb8AfGE/QJZkfoEbVb0B7i394PqOGPqX8z/nyNkv/IwoOn235WVtWtrnv13Ze2/
# DATA /P//YvbfnbPeobp798BYCMEp5Gnjeh73h53jDiazbcmsMuSCZ6HvUb5CgQ9z+TwZCesuP+GspNoYe3TYG3X1D4BUVF/onyZy+iu1
# DATA IcOF/1Wsxe9tfAcUlDsPbja3HtxUjL55+/7d9c176cL6zs7mO/fubtzbxcgHFEQgNcww/W7prTq5e+wlD0f7l8tvBZ/ji0uN2qVv
# DATA psDHanfBonfYbeV5chu3Ix019tQxSQHUvBBD7PWHp+CMxByr0NbHh6+8hhNrZCsffZ28mVxZXiG/SnbKghS9D/OHD/+3t77x8MnS
# DATA UvXhk+Wjh0+uHe2nzMICK57sekoDbbJqnY9Hz4zAPFrYI+hJaIwQMeSFSvk5bQkMnELmAriiVJK1tdWoeeLiA4QvaYSmkhrpoUpp
# DATA p91rpeY8Kde6kKqVTdPO7dwBD+A/S1CdE0FtiUNg0QB9hMf2vL0HlQDQBLYFVt8raM1Na6meMByfegT/qoG1KZMYuERCVkDMhmz/
# DATA QoOflwkMVNTdbsnLBa12zNIT7Q17+SP4S+2bFGCfhqMyXyWGpgfCETOoHbFIwhb22O6nWuI/0ep3dXmi35Tfmqu9V6B6zuepbVV7
# DATA 9eryviZjSu6mJxItV0j9+p1el652VYFlWVuiZaml+nIFv+kKaPOEOeNf5IGvV/9WDbbW/Pvq/mX1aNF/Vr5E0w4p3C4+UhbgkErI
# DATA KCIcbrRLzYCCRhy5TaY8xcYlN4ukNOW7pUVnAUYAT+bps7odrb8NV/bdd9PI9vsq3IB4jwJIzb3+6G1As/G2KnjX8EzUYw6sxsnB
# DATA jOVr9S8qXdzBaGllLblE/4i3PYCbgtVYDpMY21IX9x1aWYlezOZbX8y22Bq1fJ8hMYTLyXJZbjYoXnaH+Wq0xesJ9anN8G1PIoLN
# DATA 0QX9IXmmuNtB+6rUTMAzMNYP0xneah9sa6K8tb2xvjuLYiv6zlFEX63LBfQVcUsrJDZDSn/eKgZqbJQlIYbm8ENus8LPYGzNjb9R
# DATA wxW/790MVKI34dtO73jzvrdFC/r3YOv2+u5G8+aDne84mk79yVkn67aZ7/Fqy7XVXkkIawIuSXkJiXGqY5IhTcK9sUnPMAcOgamT
# DATA rgRh5m2hgnxwxdN+7/5u8+76vfV3jOrI6AunJPyW7NqmlA94tn3lMG7bglMmDl93EYoB+QvzhcegL2k1EENLlHHhxRYke5QKJqiY
# DATA 8ZS01LGcfKuBrANfluHX8tUi8cSriwV0OLwjggsd0OiotFxZXrluHJVczytsNtagaIzHW9R1fo2dv/6K9KKTtJ/bZdW5/uokCIQv
# DATA hFiA0H+TBQueh3VNbLZ37CJlZcTOSvEX2aasnsr4h4ARR6YwFoPOLzYqHgqBSUVaUh70OjGQoulzeOv+3a37O57aNsJZwttdNN99
# DATA Oaruu2DzVhyC5dyDyQJ9HR5j7hTZl/R7wTclGOKMZquIWl5wREjivs0STxwqFzMoeikunaz16BYkMlfoF2Qr3duPNeV4zXI9URw1
# DATA v6U988OtFyaFUEDQ/S7I8y7ritBzCb/dI/DxfU/di++0uhuvEfgktPLQmuom9vWO0A8cQYjy0ytJaHXl1fiBFoAsvCVzT55MpiJt
# DATA KVR9wNs+bTaj1sCd28k9cDZfWEauifOPummrpMHASDTuoueMp9QtOwcYV1Lciobh44J76j4HXiV8S2wobrZc3lved5zPNc7eXh0u
# DATA f+Cp+Loq93r6uqCj74/7KBpQwSWZraatH+NASliyokVW0q53uuZTKK8E2rrpArtKQ7TiEqtXUslW4N23ErxWlrAmfY2EHzJpePqN
# DATA tDw3Y3Evh3LmqJvLddXufkRhoYuBMgonVZ2DqEv7hlY+YUQjvmssl3HyxVxLJy0mK52ApDSLDK2nC/bAkiPtmfDo2nfXN6RRbQit
# DATA MA0XmiREvnd9OdIeVcEODvtHFxadH9dpnY8yW1+N7JEBKvB0hk13Ssi7LpzqYwbYKfxc+JW4ptmwpaMEtK+ogIY261E3CT0PVGZP
# DATA fbFvPZVkYiDnfNdf+UrUhQse60yKujHSJqJegyXn4wz1gazjrnFGiPJCnC44zbRDHqI1qk6DI5i8E1rBCIgTBynoajHnmNcmkkeN
# DATA qiB+oDmqhrwkvnCQnnbyHP19nM10nuJglQjHg1YXFQpdVI+4ZyfZE92ATlhK5Tvtid6H1u7AYSuE6dHAEABG0oKbEN818OJkbwv2
# DATA jhpemp27SsHu5rACcyWzuVcI2axxAUYh+ScNItz7YgKphUDnIoU5rESYq/NsxA/xmqSXAJ2kBgh5sq3XYBLTttC3e2HpfaiOOrRn
# DATA 13F/fonx3fV772zEGLvdUbpx6jNlBvOehdTniLun/TbgyrWt/P/K7HQaK/XSGbI4u1DkGDOFOb6iVCs6q7+OEtJMSfdCTNoXhafx
# DATA 4hg/1nfHApG6uOvFJ2XxWGqD/qCkmvdDhQKpOertF9aHB4WWQwrLm2x4vgMSVRJ8xz4FeGFsj08HuXF5y3o5OBO18sNOhxTfFcxN
# DATA 3xs1VnQW8DncFrkBZOYw/wdpGjgoxA5S3AOvuTcJkl6MoCdEZbb/QWMFy1hIfdxBWdn4AINysLZg7WnXe8WBzNSUNIzhj79emEZJ
# DATA ho+80oC43/CPCcMBl1xeGvVP0KnYqoEbF1RhTuTX6MYcNqp5m7k7O9/5N35dep6DxWQR0wpFepAvsn5Q3SFjaUWqMDAwk6Nz/Fqp
# DATA DKe50xGqx9Xc0bM/T6XL9VIGCFARN5b61wB2hLJe5KQRKnCssbm8Tlu9zhFIIZzly3oY7jndiybu0kmZ8CFszCe49JwWDNNISj1I
# DATA 9Nzy/HhtMjBPEhMVlaXINFcjk0Bgx95WzDGX9canCHZa0kRjp27fy0I2QhdoofgIteu2gZI9dMvxhiIiqyCfmAkQVxboSIw7vkEv
# DATA IouIRgvms6CNOGWV4jTB4Odce6BRWJheu53M2V/yUunMc67eUhsxWnm2gX9CHGCwhpo6huCGniu5meu86FIRKpPgXPUiWcGb+ekH
# DATA Pdpyxz1S9S9c/GCPze3ci2ONq4KpmmvAJee+8P8P1HTH/++0c8z4fl+pC+B0/7/V5dVrV3z8l+WVK//l//eX+N83Xlsc58PFg05v
# DATA EYImBmejk35vFaLE7g9GVcUmOJ8thI62ehYuM8AldaAjAYvT8wpkd7rW8Pj/be/dmxu5rnvR/M1P0RpZp4EZAHzMQzJkROaQ0Ijx
# DATA DMmQHMkKiKBAoEnCAgEEDcwMTfGWJSU3Ttll10ndP26dqiSVe0+dv8eyZI0kS/4K5Dc6ez32s3c3mhxKcXIIW0OgH/u59tprr8dv
# DATA ob/dnPIKHB2TNx5oMmDlSk88+ZsCeX8Op8GXdgNMwMdAVgeJJANefrP9Ak0vwrlLJ+/yQtF0IxpSsaPpGH/idP32nmB7SSSEFQZA
# DATA 1qq0h/ikFfNlWm2pIGU1rlDAkjwVylQ2FfDKFhPZEq8S0IIELIO7uYsxXtVn4RmvylAJ/WrClmzqoDm+3+hiDYL+LTCSw/YY8UiW
# DATA FB4JXjEhScQF2BN1yjZ5pJVdtk+46fYAhd5gZgmyEgRxd1zb7mw8Cq67mF65NDjlnGQ6kZLVieE02G5Rsode2YTZACR+0WBKEzZd
# DATA zxgVaffpGMq0mqFW4ybVVKIz7myN/5Z8MXfKOF9jdRwGUz0WK7MGq9A8wRQlTo4Mp2n3e0JMivVCc4POYo6oxMDLS4Ol0GUVSyvD
# DATA KV5qOUstLCZhQl219B+lhEwy2kGfdW4WZG8YMYQ6L42dEAvlPLG6vg0gK8YjSTycLCyW0uyevcNOsZx5UUPJXoA/0FtNdfqXqmVK
# DATA S0dO65ZTtHWquQoX5FTQkxMH9OT0+wU9yeFISNcKuukl21mZiaqkXaXBJHjnzm2nwzXtd41D9cZCMd16orI6pXALmj/K+TcZUpbm
# DATA Av5rkBQozJ6IEQBGba/WEodxZ+PmlLz3sRZqOYc71GxCspeIL+ATiVKxThk0kWKp1sYhjrioBSdWfaJxGJ1G65qD3WSYLQcfiBrf
# DATA 3tpY32nV11flNTbxPsF2Qor7U7dFA64y0SZlIwORrmVECaL94fJscM4JOowjHu9LcFRAmxeSGQblF6x2UjWvBqvIMiQmWsy+X+3O
# DATA eBjHAWYoUMHeKoRtMkTA8w76VmIeSy7sZwDDD7fkKxxrSxgE4joFwexFIPiSL2eX8NHbR3u9g+lwGnNcLkfRxuzJDG9JDaU5GBAg
# DATA jzfweeNajemRAt79h2OG5C8YsfgFo5wLz1naB9uH1NQgJwZ3Y+U4Y7mpks1EN8ozbz4riwo81gte0rIa3YyFte9HJbBdr1UvmIe6
# DATA PWHu448JTai/9SoT06WQr1QlwLoANOtJOnaXl3WrhWn1kT1LJZx6nOCUscEqa2STJrz/FqQBsPzuxWqZ9idaCRhHBKwomqmN1Bq9
# DATA jsxoXIuZbBBwQXMINmuYjdGSOn+MYNqqqOHTARr8sMjKmB+qkkvNQpNyYh52xpXecL4/nIAf9bwOF07AwVhOLsYgEClDXTNmdhwJ
# DATA AaTH5yi7UfPUqPKi8vyp2n1BTZp6XYkIyUZaIc/J26ezqQ8Kz79/otuY/uHqmfUUz6T7SXQEDmq+M6wTQV5IgA9IPAJ5blQXVOA8
# DATA BZJDHUnjsLwDEwk18PACAbtuhqA67XZxU3RWGRC/VKtCaZbHA3tj0FMYzVzrC/7TbWPFVdmjjOYXlRc4QYVAsLEQuyEnKEojNQN3
# DATA Q/x016S4VGjcNF5qkiGsRrHjnfYIsoi1htPJaCovTgh3qrb4xoJimtxP6hYoQvUAGWlYOcafxF/rTAFVG7Y2oGGZgykIR3iKZIxM
# DATA +DpF+ZeBUOLJkH4iHIoEQ0GIl1OwuzB0iuFtSoln0PcLW02ZLDHeyQDiidoxAfcX7IRHIeR3m3YOA+PEAMkzz39x9ingJAVn355/
# DATA fP4RZtyEBJ2fnn8C+TODs09l9s3QgZoHF/oPBoJVBPv9NvaYEZw+wqzHLHXwyxL6CYGZPsNq/3D2AuCbqBYnaWeyLsgUAu43Q4A9
# DATA GfSiLlZowEMFZ1+I9/+EqUD/CUDMk2WstAcMMQogRlLG4YZ229ERmsdCvoBwVib+1Oe+MplHtNnVyVD14PtfYZroX2CS0o8B7UqM
# DATA jD83qrjhGeiiM7OKGtEuC8RIGQqJ/smQQRQgyJJuqeNwbyCJSF4CQmM4LhN8Sw7Ai7Sm/iYwSefseejmU5UHimRG3sJ+ePY/KFu2
# DATA GI7Pzp7L2gonasmdFplcvkCEL2jYLzGr9nMAxi9Rqz4LThLL97QKF6H/p5XATNnNgPaCqn8lCoSXARkMksOef2w74+rFJZiF5lLo
# DATA JAIMp0AYPahiMV2zErEgSUgZx1nLFxQCht6kBg/L08+1B51D+8TIow2zW4DhfY4ZdiEL+e9no6OlELqlQmu4/jIjq0ky7tnmjqQH
# DATA w6A1HAs7gKTYNEdBPSp1aDK0EW4UipapLqFes7v//1opgr9UHOilBoKpQ0FalQLZHUazonVfZhWOV+/p7IoOKzEK0URDCnSthxXb
# DATA HWQ0x+FAoCc5HARxOUZX1kZY3uc34V6x2ZRYIWy9oDilFlkDGRoLlYV8iQy8LfJCVBnDOdepb38WlfWjaFQjZG74qlGszEWiDQ++
# DATA LAsQSad/zaUCVevW80IiWYvDlMzCH0kLno5XSoZowQpLLFaUnvhZNWP6SXWpakl8Lo1nBk9h6pRakrkU59KCbGxpiQiGIdDCm0SS
# DATA UvgolwfDMqoGRpiuQF0DiDDkQ5jPlS7vg2si7lnsIQIzDGKXa6xwxLg5xzfPcs12Qm/wrJO6Zv9ZrNTf8eKkTdJerZ6EJnkEljkT
# DATA Ex+5qCbzYoVyHcBuaqPhz4KYt7xiwWJX6QqKhy/s1VZ0VeYeADX+2rQebYS4GsmTDr5Zd9HVL9yb9vog/Gh3P/32BeHAbA2eCwg2
# DATA G6JNV0xaalmnU3DfUtpDyb1hRR3rpAq7DNnGRPmeU+DpnOW+hRNp8Khi0nML4S1BNy3Npph5UFpOK9NJB6d8H64Uwtfef+3ote7O
# DATA a++89ui17b8h3zav11ej+gYrmi7gmoWID4H0CAOHLIpCxbVG48guFTR6JGAYQazeMSkFFrR+VS5CiEo2gzmrgSK107mkRwg2rqRa
# DATA UJzLciSjdhPpS2eyfG9Kc4X9Lv1ifie1NtZIqavGaNl1GMnzzMX3tB23xgTPKQrUKjCJ62nkSlAH8xaGKjhMlk5x5XKbDmjl8t9N
# DATA e5g+V423ZJZuUJNZrmZ8ugEexm4hZuqTo1mSwZxNjYrdXwthNBW2lAMy2DoxeEIgYtqn3Egioduv3Ni7JSPlgYELK4XcxCplc7+J
# DATA b8lag1bVcV42G2NCziaxMs3mOGiZKX6RKQRju1HpYtOsJx58WJ8JxHFYlaW6ihgvA294S2yasQRdMdyjfrsjmBgAJoU/+IHj7Zer
# DATA 7ylNM/NfmeDInjEnXarCRuZ5NRQ01XRVjxY0yE5DM1+d6dZqjJXDV1QhHgyTxFKbIcknVFkpcrpHiafFcJ0ktDlTbpP8RQ5NYhyg
# DATA B71JixstObgxtTREScm96JtZEz7QGTc0bIinnnjF1JItlGMziolDniro1WB7MhyNECXtQCLRxnSpEiwHknlhIq1eLNrM2WXRsiTO
# DATA 4gGC1kp3KjGCz9AEvHq/kphbarTSuKHc240kJxc/pAzlgSG+KSij3KUAYpOpop61Qa+jxw0c4JKbgLncjdeTfqct1NVA0E/h3kLR
# DATA H7Dt2ZVU1y65L1lVXOlW5G55NGInyfCrw6jdx+jt7F3qHXzMvAKPTGO/O3O+HY8MidwAUNcS3wrpyrFrT0grP818gw7bZPIBvLj0
# DATA bSOxYWgBG8tArjrbqZcPT/+iNKtwDGLdKoLrg5LjG1DukfbrWz5jfYGqvVz5JGeoTEK/rXJPLN0PfNMk574m1uZAjjoG5GXOn5x5
# DATA UrF3xbmNlOWCD3XTJs0ZpH+feZzUuQnOfwm6xsDUjJ59df5JcPZ7OHPiJc5F4B0BVIAUlvKgrXtUVx+j1vjrs29BWwmK4z+Cyvhb
# DATA VJd/xh347YVmJkUzkYN9+/fgVr99DBk8SDlz9ToV5hw3b8qzhd6i3+bAFV+XTm2hJik6mFov/G755aTECcgiGIpWbbu0yebfUjUq
# DATA rx204xw3/gN3LPL2J0UhHC0LCnJrHGPmIOmsXFkeH0yBnW3inYI0coq+11otsW20WkXjTTAxttr8SiFUWn6C+Qd1SA3IJO4MORFA
# DATA LMQVaTFDfaWUI0jrGfW7pOWksC0Sn9gsC7/I6kc2NtZ8EdYNmuOknR1ZbKgCnMpwRIGfMicMWp5RbEL7HCZgmY77psbP270yKg6w
# DATA lRmDUC5j2AxE/x2PoppKGIYGxZp8B//AW7E+VcKvimGcFJxUjV2azEzv4LCUTPcIiwPgQ+T0JXZzR7rDm4b12/abQIqWxyh/G3lO
# DATA DTmcpt7lQ/gqTZclS+F1HDMVIMnGggXwvzVu/whdc7l413sksXG6BjraKL9BA5Vg+xfis15lNXVIcxv1YKqmGiQjan1Dd6uZNbWc
# DATA fNHkadZuI9X+5sNUNB3o8Duf5PC7ZQDAK+osgb+UKUAp+TX1tMQqAfO+mLQW2j1aLaSAVguYSqsVelxPid2kekmqzBw/iY5n5+UA
# DATA M0LkoL+Owc0oPPs33Mo/p907p0HIskKCXfnNwGMyZZVziQyjnKMI02rDjv7t+W+hEiiMDKqwyX8JpUP9lUBQ4nNuDSRGwqo/xXc/
# DATA QkseynBCJkCRrhSI1z6iREugK/9HI2c4tuwF0C7asrBOQKCF02YNwjPIacAgxWNKiVRY/K8RwHWV8V94UL1y+Pfs+K/FhbuLd938
# DATA 30tLS69fx3/9x8Z/bWmYd0zUEY0JgYO0+4n4r/hNsTkJZrnXm0AqLunkwNJenC8GLIkaL7Mnttg/wY8Uf/mIMMy++GcfH3YhMzK2
# DATA 0R/XqbH4tW5LJXYrGc57ptRUsrzgWV7uAWBFb3JMBtyqBflsx7gXwt2FsPKzITjQQ/Q0HGQ+kD7t5NFuqhVDw6FI2l2LRY1sZMXJ
# DATA N6pLd5oKV7ozHAOCqoYBwiB07dFKad0MOASFr5qwNsWhFD/ppUwAUjMjDOMabNUfrG3vbL0f2vhOJrITlXvQH+4VwpsS29XyTJYe
# DATA IZ6KL1K54TFgCWp28LisD5JNolbHM8F50uY+gPpXNrZWkwmZoaRMKFo1Z0lHTHKX90ydAY07p/oBl7QrjXSyV9c9A+oVZY2IkCTm
# DATA rkkzm6QMkxXNBt1N9NSbUZxcgZ+2n0Rlrz2U4DrgQQDa5yXmbeBjwZ4gT1AT7dyw/NsDwuuCo8xpnj5qgf2lOpp9FODcEIPe3yGE
# DATA lIH1ihQMgQBQmCHp46Nm3iKbcMlOYaFY0it+GEuTpnc2NgC+8n0k6m3bLYrKkHG7fBy1MchwC213y+hjrl2sh/sB+ZCS3v8IbQPM
# DATA vWUYijjwRc/aHUmxMmkdsWEHEDxrISiibznOZciOzOs+3sZhhqdG3emrxAYLNZ72UIeufiaEdVpzrMOU5A2stIe1ZBRvrahEtaZL
# DATA QclYcGHxNMG/8GVvdIah9O91Y8N6YRkVUiwYMv6haAcoDAQlx5R6454MZ/bksW+X9yFo+GRxqXTvzmnod0yEkvKy8JWN9Z3ltfX6
# DATA FmB21td3NuyNRBHyRYwoN6EB5MIvhof0dPqAL8Zj+JSw3fQEzKdwPAwG7Q3nMx/06cdVrMiMKi4SUnKajIpFeQOZlcW1jHiLFCuH
# DATA 3h0vECzjCYsBL30aUEOFIuMIDELV+ihjKnLF+HjhgYwiK5DbThBDMi6poYprmjGcjuHAoxCRepBiDqBnc9y5Rcn9iFzLVMB46EOT
# DATA 8/aRnRhTPJ7nfHA26GHCXgDwh8X8+NQLLKgXrUfl77f8mClTnNhkD451ModKNhoPp8YTm43KQuPtpUQjbZDB4SbWw11NiVb0OlnT
# DATA SKX0I5FKNNWAmdjaFKQD5tkBIJM4q+up4jXKuA5wmVP3MK7IXKjhwFQCJyEIMS8LS97tSaGYhZWYN2VKwZczxYw1pZEh33u4nHh+
# DATA cWFhoVjMhk/MHqCN98QW4s+V7PP+zZGbuJgT5J2YXcOWA5uWqyGH6QqBAB3CTl0pg4qYm5ksOZd61ifDzM09rD9YXiHZktKcb3/H
# DATA +1/eLVBiKLC9AwN1UUy1gBS4KynZ5XRm1xy7VXIkJEDwdDTCw/KMRqS1lJZCagttwNqZLb1ouGlRYVEcRIaypjWOhNgHZwXpGlGV
# DATA 7ojSaSLbA6+YlO41XoDyD5sBUZAe+O/4jikbL0Z7gTkZ98ysurRrhwGHkJGpLkeEs1JgtUxjHmFGS4mCw5s1vIwZhmF46qSlRcuB
# DATA wOOiMuUUpDWYjg5yUqmK7VCnYjJRjucBtaXlUUW529XLHlC+48PJZQ4mV30ocUPh97W/jiXMGwuFfNZMn561roFhlQb85BkiUVQO
# DATA jAGbnPWvV5xW+OF5tCyQdNCZ1Ty1BqjmXtfE49J3i/ki1b08Pp/v2SUi0k0O6igmcbOw12eKjA9j7CzKPE2ZdeJInDYucNLIf8qw
# DATA /LwbyXw0Fzx9JE8eMKbGT4efUV4BOk34Abcvc5QwvMOVlnFcmHm4cM6dOY4WL3msuNSRIu9xIudR4uqOEZmHgys4Y1z8fJHi96fJ
# DATA Yy7nSST/KcSDEmIiSegjB+a/cHXT2pFL3BSsNE1wB9+3qBuvKHEMVZkz5MrTq4WwKKnhlU3WqBYkn0WuSKZibZMhtSS46uab0prW
# DATA TOWS+xycEZZPpD8U5h/NEi+Qmh6tPdha3lnbWG9tbzzeWqmHVqCt9E7i8KMRQdxopi7mVj9Pl9z5Mrn9CNJsECyUZbTE3Q0K13p0
# DATA ftI2C/LFBKW/UsvBtVMGAJeTSv/2aG370fLOyjtJCyLo1rl+wZeRuGmDkS5XNDuECJt/9t0LJWPqoY5aApIFapDnRHS1Y+uLrBt1
# DATA oC1tmrGwjpIZ3eglMzV6iiC0hFIQzlIeoZVOtas2Pc2YdVJexjqHgduXakLGcSxQ2WXOXA2QuI2MyPWt+mqYjlua59DkIuHkGbXt
# DATA +ta7a2oVvooCRRyI/R/NXmVChpKWL9rNY4iDE0MQ7I2HT2NUXo+mk7gyl5BsGp7IpZu+hdNMpJP0aVhnZ6a+hAnfFQhS9iqphREX
# DATA ZM48BmhuCZkciICWRBJpNQ3Ewzho6p7kRLbVGfcavJ6wpSxYyd8E2WIuAM4VMJeUVNJwRYxBrjk5Y13XegDNox9Nc3vgtmJa5yyK
# DATA XH50f+3B443H2zQlO8tbD+o74cVyBBp914kCF2QgfIJ3Obm2UHCgIkIM0at6QvSUJ4C2IvElPPudKh+ZKQjCQhTg+gbToz2lzkCL
# DATA NfKRgIHRGIMNan9TwYpIRPBRNAYchRgxhRBxDBclRrGBxkiZrcHjCLNtK5EcW8B159ZK/CdRRliWwKvQRhjLKmFXNCpjJp8rIAxG
# DATA yARlqwhZVQJqTzoj4ymYtT3Ilzk40LC9m2L6xPkb1xZMLrSIH4JG8deYoYMtw5yorKQfAO8v3egMcEqo0YQA5ewiTQn42dvfj1A9
# DATA s7apSz+CgEsA6wza2M5KsI47hBDngI7bA8NdEXKERgBX6GUSjgzprG+tfUks75moeIYGIr2CWeoDKZBapwvmIrxHOkKHcRM9PGvq
# DATA yaTooB8zW2i8msrDuIAT5fPIOgHl8OgsPl1qItQJk94lA8/SjvkzAamUDmC21uP0agToV4MdwSfVhMACIycfyVfl9MF+9SRC1juO
# DATA D3sjQKwdENyRPGh1GX8yYVny7RbmqHr3DP2Ab+fIifWVNB54MrxDHEUb4nlbkyFSi0EKOc0EelFcAml0LgXHU9l+2NhTca0/Kvm7
# DATA PyV9WkL7GvlpGVeGY8dWqdryygXtS25RjpytEcHTQUZTPAuLxSxe5xVEmWFK6i5CduFLeNcR5Xkg92cB4/NFG2YnmdnMzCpBFEyX
# DATA zehQulSgP5QdlVpl5kq2Y5Ly+BMDZA/yacgbRd6+pm/iS4h7uhdSzJOOcIbrrrlHSUkkOZdZYfbuOc5Ff2GgSaolY9nmtIK8lKmN
# DATA K71ElD+BzLAFnI5SplOnaxmSHubJzTV56Ekc0hNpSqU0C9cTSygZZk5+tYbrq3HoSmkDveKrWIth0jmihCZZjy/vrC1feokazmYJ
# DATA 44aGYrCI1UaJ4XK82DOGhJt4CVVrhpNnOrICptbVD/Jl8BCRmY/t3vOe423R7J1npj9JLi8S3cuSalA4HbSftHv99h6BrIRp+ugr
# DATA OU6mq6mpXZg8kRoYcnC2uLQ3HPZN/3R1JMkoj6KXq9TPRlUc8JqO/zqWqpupb2UVq/1/Usn+1AOSqk7R7e4xQ8IokOUliWkCYA2c
# DATA cxe3iKOh4HfDQa+DWbn5eYLsOgRAy8RDP1JF+EC0/MvlwkvF9vO3T4eOZ/9WhAZefT+5YIpa2hjrp4GQbOSKxPsZKxNKc9BKvND4
# DATA KV2yykm2w173Gc2wkTuy2LHGApVQGJnq1eXV95WPEO+qlgJbhZNrnbWOMNfCHeIcmPDakXFJcrP+UByn8+urNzbrZA2x1db59Owa
# DATA 7cFqsWxtSosoYDlLMgHUB1s4cSSSpl0hBuFTfRIZAivFAsRmj+LN4sKCQpzoDPvDsadY005skFxWW1UrGKxCoVt42ignTOp8iklR
# DATA Kzmar9R4xk1BS3IlSVUq6MLcpQ1V30ScWEjTBxo8ObsK3BSNthMIRQF0xd5EPMfqQICiAhNiNAKND2Yulcq+WfLBny0GrA39qjFM
# DATA faiuplHFc+SSD8+0s7CZA7QF22vrDyR8K2rulb7PJEVWd21gHCNYrrrtPhiJWPwE0yAiSuI8cVhLXAmkVndy2J4YegWYei4RY0aB
# DATA CkglcQCqMNQzTJ4Oy5IgdEZHaWtpy2Q4SBIVxrXsdo8RqjlVVwBnpRX5GIkqolUtgjirAQimuBdKeZVmwOoShbKpQ7kdXGiIALTd
# DATA RCrDfYz8/CRh2eYabVcZdG+SrfSEE1r3tCqAlo0jNplHarGeaKHV3EOoOBoGJ7sDWs2YnZfHJHGerN5eWFzYHZyaWcePhuJQSsmV
# DATA qLMN7laTmvJEkP+RNXa4IEFxzwmKTF/ZEmbrY1deKgCQW3hHBB1rmJqAiJ9nEBp8g0ABecDsUpHcudz5aNKZx+fmNYGQig7IgbpY
# DATA NFPEKKrR38F1hbplT6GGP8ZgYsG7ajINMFQu50WzW1WinPIrITJNCbzSpXDOD2jkG7BjtHVKOckYZH3kt0xkFkEJcYvSnZ8WnSxZ
# DATA /KZ1mMHcSO0j6Q1lMi5P9u4UDvbO8nZrtb5ZX1+tr+9Ifia1OTkgo9My1FNueiNqsOxHO/Znqb8AVrE6q14AhtiFG27qKFWcLj1V
# DATA VUP7W+dtFHKETdt9Rsei7RywIQX3HoozpzjAvckeS3KXDMQImf7qr9oZPAKWIIIjyFRGypUYjgGCkbcHgTGIuA9rpbHiE9DqJp4A
# DATA 95XTVMPIQ2TOA4w6FNNMLUYKNFBKOBiGF0dY1rA+2a/lf342HHPqmzYgsw25RvtuakhuPjXgJWJ7yeG/3W9RA9yIXKNZRbLgqN/K
# DATA Q9HJo6RKVIH2KSG+Orw3qzh9Xj0Bqqiasbm8znRQLjxxWvStn1P2BwPU0K4Fa/0fD3GbSiK5IW81O8Zcgg7UScFAL/KDejm4uCmr
# DATA I4OUJW4uJg0NVQbvqMWOWi5yn5oHFatBnl/d9iRKEKG3OT5/MpPvasBDLjVhjEtMuleLnRx+Ph/fTGyFFyyH0lfh8QFDxpMF8s6d
# DATA g+LNdGse6i/mMjxu1R9tiLM7ahVWNtbfXtt6VHfAN+zFXXVcx2m923u0/YajBN33y0E+73DMVplAymhaS1nJr9K2yWkuMyEo3Bap
# DATA l1H8loZweZVzZx5EKW0k43rOqozGadZQTAcANZ6XLKeYmVjFGb6EP3PK0vDGyqqssZbQAqCRznkqFHLxuK0uFFPjarlEDykl2w7Z
# DATA a0GWQMI2Kdy4DQahpJDb9I466D2yiDm5keutir1O07BSjT2yZHAlE7iCwFIUgiZqueU+IPXFrN734KpC0A4xUD83n4W36l3LJgu5
# DATA yFDMWN+ufHGBWqxxdMpxAYJTRBNPFcZT0wEdtBOxG3SYsdELOJAoYfDyRlJl9pJ7yvkm0Org2KjTfa78kRgzFVsXh8bNDMkwYXOz
# DATA IXNhJF2YXDOUQFO9soiALrGb0+lUbv0Gp6wm0n4pxliVb9vQSGlgHFoizimN215TrlyuSPQlEcBMn/+kqF6062FFk4knL73eZTFG
# DATA HIAPYUdBXlnPmEoLLa+brqGULcqMOk6byxJzaq1Q3mzHMTuOSoJgsEA88HTEbxhp8Rv1OYgn2JHGgVhMg86mrdTJGf7JiZjahEdO
# DATA Lr+M4kUn1nXNltm22OZqBXfkWxUy/jswXZlFsyH6O3RDQchxbPBE04m1xfAdaxzgGkWEQfxV3Pt5FPxlcO/u3dv3LuKNXl9/15CF
# DATA tFMqeHL0QBHdL4zDv/WEgdcKRmhAuXlrt5L9u/gDymiSpa+DWJLKowRiknLYrFkOm+Y0OQ6a9uZFGdOIrmU+sJXH2zut7cf3t1e2
# DATA 1jYxRGir/ni7zn0DdQgVLRjH7kBZ9F4uHIbsnk4IjBnPznFJlsxuP17UUrG8lEzv/J/WTJNDtUjT6M9F57WrZNnYGWJCA2maB5jM
# DATA gbZWJ1oqDBO9GzBelDFcdCDRoXbs7ev6/FHw68tFUec7ZaYEyKWMTRKRgxvTkA1pNrgBTQeC0l4JVhhUTiSNGT0RZ+T1+gov5L9+
# DATA vLblnpbT2pBwPoCp6eYB67D1/RfOWkiveXMWZgp8WvK7eSKOWlXVZjx4eRJp2SfGFPQQbw6X09OMnGqpkwrJnHMsnITzmBwsIXBE
# DATA 40mLeW2LGWucjEwmdlF6iWSDrjUnfeAT5gGX2ZwmX05uCQ0moKaRi0d5CLjOZHI8HtNAvEulIdF7sOGTSas97/FiWd14b10s/NV6
# DATA 6/7DjZWf1FfFaImdDoR1LBX858F0jD/mXDr35fbU99Oye6ZQTJIudFo9ubm773kezUzhR9ugfpg3gmJ6hrgLeQKiNGauZhqgYsnt
# DATA imqmkWKON9jL5AxMK92XOZJOttwptJ/mSzSVx573Z2TDy17dORbxd2HVuryV6sL2sCyr1neUlfBV2Isp42kciVkUX/rHb+Khzwgn
# DATA ktEwcQTx2XR32O9DfQE5FFTm/tPbfHwWrauzJV69dfCS1smrsSVa2/+V276SW+/Nm4WT0DWFSaTsWbsTssykUKOPXOCcMcuilj9b
# DATA 5eVtb5ewK2Rayr7zPF5ep8hZiSdNp8iL2a8ubhd7GXNNbqNFMqtehvo9GVKRNCBY9jL7XpYBjgtXhjUsJ//racbCCw14ionRgJN/
# DATA CePZ5cxIMlMg1+JkXM7Mu3cV9qHL5uS7ti1l2Ja+74SFqYzOzFdIdDUd2xpGR9DXsX8pKJ70VCp+D4dfSO8QV0tZcKsr6vhDw+3c
# DATA ZztInkgQDELpSMkltkZOKcNnx7VQApuEs5FLcsKVMC6FD5Ni7qrOjLmGnkMiLUOGDSOTI+oYGLE9DpX2oHM4HM924lxd26qvAIIF
# DATA +pDUH23uvK/jKHsSHuACtgzLKqOkOgkpYXRGiPwIEFc0QFmxnpdoM9pKwGlXxcgo0lE+uPlCYbY2fmoUSiRphLfLWGV/4LDdlpr2
# DATA apc9dctL6+jGo+W1hKoS7db5EVxJk97rT+ic1IfY6ZoooMJ40vLgybOIVg05ozLOFy1qxhQx8GjyFEZ+5ticfnzVrcicOYm+IGbu
# DATA rwR1tOo/Xdve2Q4TS5FUN8xq0lUvxP4svUtv3+p+kspNj99lHVMzjpgnBu1x57D3JOKTLZeFbrfBcNCJ3pQJ6A112qvBdIDACZGu
# DATA sQdZY9oDjsOIwJhCiWP2xrDstZMv15emklENu6CLtVF0Lh1Ngi1kgyQ4V4DtmdARnmIui6zlIlXgPiEHbV4e4aeWM5h+PrvrJYLj
# DATA ag0/MEZCv9w5FC8W8L1iBga4lcpNPMJbh9bfexT1tcPJZFSd10Dv1dsLFOrmeximWS6DyljDBPt0SEkLdclstwVIc2LH7xrRiVXw
# DATA rBI0H5fBL3MUUXCmEFNRfVINGpY7iKqq6CjewxHiAonn98PFpdcrC+J/i9UTuHqKITKupp6YDrxx4oBFkLhVHg/7ae4lbknDgwMK
# DATA bD4Ju+MepiMmI2VZ6oCGI6k/PAmP2s/KYHqHhxYXjkgH+azM/Q1vh6duBRRz2jmMOh9gCRMxdtDVcOXRKkqXguqQp+K/+xEgKdzg
# DATA edeDAaMwj8ZWISvPU5k3ihXBfQaFce0vZbg5pkQdV4YfvLVQXSwWKx0EZigUnSfELUZOEAUKiQaafheZPAc26wuCtwGXEhcWlygY
# DATA dTxpjaJxbwiedOHSQhyenqZtrjDiDTlZ4hg3E9gDjnb01bZQn8gg94QTEU1Lcp4pOl43jbcDt218WQZLMASDSp1tqU3I/my9caLe
# DATA EK04VW9BkyB7DkyW9jfkLnABummubJGmrLUWko6rkmL25eLOiokOGgZ2GXlmMQG6WF2qLC5WfihElFFvEIU5mIIyeMLoPNhYrd9/
# DATA /AAePhLD14Nz26Qzqi2EOIqSH4RvLFTfQIZ3587tqvjP+Do/7Y6QimVEnI/f6GFCn7CqLzKtOh4qmbIMYbDVefhXX6ORqc6zHtjy
# DATA Xqcxk02gkdIlSbIwy8Frp7N4MglTZSlMicOCq97/btzvHO5l+xdXEUylkKQUx4TtRgEk58XTvaIFWUFfTl8CpifVI9DUqGUqQ1P1
# DATA /jk0qN3ZGgV5OLN1m15FVG6b2Kkb2UTIojakHKM9Y/LyKu/04xhBhWRS38ry+GAKq3UT7xQk9B0oDFotMXutVtF4syLou9XmVwqh
# DATA inAHmiXU5VojVPr0soaBJpAWdO8PCcpnwoce1mRo+8t0HCm+XJ6O+3yHTwNlACbHHQzEKrV3K39KPKoIemH4CDxJljloFZnXNI7K
# DATA wHf0LyqJZCMX80BuhT7MhmbGyJTLQL7iaYjCrW2iCkw6wBjSpelkbzsQhSjRI3JgasJda4js8dA9ln3tHdlpSKmoZ1gmW1Woc2RA
# DATA McEe/B0EMVS7Hos7MZr08Vn8A0/HGnEKflVsMAUvpbgoE+i11p0ejeKCF2AcyyUNB3418Mzxt8kno0EsyKvVjju9HkNMsyzfz2ph
# DATA FFqKXzS648OkZBMzgK5g+jo55mLw9BV4OclzqWnEqgVOC0q2tgt8MVFz5banqOZCvepY8PTQS6D4WUPM5wX8rix09FKq06SnUzPm
# DATA Apd1BnVIADDV2stMuMszMupzwZvdUTL0bTTerBy5RKsMtpXRIAMv2G0LXLx8xZpDmgAmfg/0nKPAvwzCzGyH5O5u76Xu+mK1GosG
# DATA lbBuUwxfZqXKMgYSNB4hnlc99M9COjwS6soJ58BQi2d3V26KRuZkVvgnJhadNrt5F2J2tXoDrjqiL5gusqu+OCOa1RRrx0+A6Ctn
# DATA 6JRmFdPXCblXUmp7iGmz/Ci9m23x9BJrR2/PSeCkhF0i2Qs1nNJE0VhoZldoiABpZ0uD3KXf/FXMlha/3K5qVKO0eZIlm5ZyibCV
# DATA TXIac0uIuqJhLTQbtVrYpFYL1mGrxS2COY57B4MpAisW4Gu7X9lee7BT33pUCvTvdx5vmonm6Tr9KVABpYBTsdxsiZPYsda1JP1f
# DATA SPaeu7TzJ4kL28exoNU61KJdOUHDMnwSjcbRfu9Zhv+nDdVrpelVoIa5EmN6mieOwjFmRHfRntOlGtGis38Ozv50/ouzz8/+cPaN
# DATA +PfL4Pyj84/Fhefi54vz//vs8wCun38sHjv79uyzs6/Ovj7/zfk/ikfh/m+Ds6/gznN8+euzF5Xg7P8XzzwXxb04/xjefn72GZR/
# DATA /pH1XAD/h4pfnH169lw8+c35r6DyvxePfHn2dbC8uVYWV78VZUFNz9+Edn1y/k9QkLj+qfj+G/HruWiB0+Dn2GBR/tkXZ3/El7GA
# DATA invKJh3u8spKfXu79fby2kMekH8TZX0rGvW5+PsVlJar31zpn/DlL8XzVGlgFnf+axyRd3Z2NrfLelxKgXj8W+zFJ6LIb/j7r8V1
# DATA eu0jUeFv/KP3HEYvMAfKGY7zX8kO/En8/Eg8BVP0L2Lg6DFo7Feq+daYnf8qMWbost56W4xV6xHE9twHg9Hau8s7dRy6/5kyedhB
# DATA 0e4/wE857d/ACIiLQHnPob9kZcHOQSPwktHJhXsLC6Lp/58sVo44/n4uGi56nGiwNEjqhmNDHRL99ux3578Sc0s0eBGyDLB5OGg4
# DATA mH/kVv0O+/u5+Lp4L/hJ735qw3R8gKddaUvnd+LLF9DOT8RzL0p4F6v/Ggjzhfz9nIcRCbAagH47rs6zz2H0rH006qM3YKJxSKHc
# DATA NItZ/D9Ug2iVINXfA/HYLcPKPhej+QlW/JF4GMsS88avfs3T9fX5r4HS3QKQRv+EPfn12ReimC9xJNrTydBs5Wk6U5ZsEF2oNIcW
# DATA 8sPZv4qSYZqeCy7xIsE4PCuFJ/MLpEBYib/MWNbi638Pzv4g5uQXSNtf40x8JZ76RpDPi7Pf4x2q+zfAzkRZX+H0SioTXO1XokjR
# DATA BLgr7gmi/LgCm8ZfXH/+/D6TvpCBjr/bOhbE596dO/hXfJy/S0t3Fu/Ja3z99cWle38RLHwfAzAF1Zuo8v/Q+b9x48ZKNJ5QKHYU
# DATA sJMSSOGcV1Ybv0m3GD0NtqQlTjp6UZgEBm33jvA8K7XB8jcVRLo8eQ3OT/L7MJ7DOCKw5vR7ewFfhsOFfGSsCtMipbpyrL4KFjqC
# DATA 88UcFcjSsSyQztIly7DVootxKcATDSu5xVFgEMf9wk04GJQQ5JTDcvfbvT6c25hJ10IhiXwOPFLwul8gP5S8cLMuDgLAeQXPfXH+
# DATA 98xtgVUzr2R5DIQF3Di+hQfFzkgimyXDvUBmK6r4GIoST32FW/vz0EWmNwRu0flCI+SegB8i9AUSOUJqtBp0SRzW2qMJ9GY4ncBF
# DATA sjgqVOu7htsL4oiTXaAz7GZlkXNGyIOkXSGMK+nMqCmwNWr3xoXDYTxhOA99q0TJg8ypi2uh8gck7yv5JttbxNvgm9Z7QhFCeFg1
# DATA iiyyukYUbCDm43nOetWOsQcntg7iJYqdeURRk/g73B3sjncXwpkqWjqwoOADRMJbtJQvhUgRoDAHwiOI0yw+CtkDzwsvzv8BiAEE
# DATA zE/xFUElyTzTIwNJAnqVhABYXFi6E9zEPzMb/O9J2mPRgClYNR5EENl40beyFDtRknthipZC5vglCJfBo959lepvK2p30RMqiIcu
# DATA O4Kpj/5uCu4x4BwOLrTTmDFrJYox2D6AhiqKAFpE6GKO8Rt4cYqrpJrYOwaFf1FNtHWVglmYD4TP7i78EI1xgyH4OcA39M2IBmhS
# DATA eePeHXSwQUahqpW92hClbG8/lNEmcdDFjFWIadqLEZMAfIUmjJv/plgmoCYSEzn4eTQeyqwGFFzCz9OKVQmr9sLuMIoJ38BcNqF0
# DATA hJzZE1g74pdefHZfcgYbm6g8CU7pJSOQGD8DtghU5Mjmv4e1ALRFJ7rn2a6bV1G+4gMwDrjKPXtFweJCeszQFmLdk0G7tr3nKufq
# DATA 5efpAnNln4HhHAQSPp0z4aj7KexSxogKbiCuPMcj0PPE2SQHp/xeWsEJpUiWiPtEAiA+gEHQkh/4N22RP5cGrlcDmCcJwxAHe8PJ
# DATA YbC1vYwLtr6yur38ptigOEXOEbgI4t2jYXfa7yFmjsGuRtO9fq8DiMYJIhC3BBuz6MHHb5iZeUoaydfFLUlPozakOiHzbxxXZZmS
# DATA X2qHY6Nxr9ScSjJX5b8ldBF634DtQEzDt0L2+RiFnY+lbgwVdj6h5/wT6YcJ5lrvQOnVgpb1LnkJOGNV6UYgyBQSqYxEWRV8DCa5
# DATA NRm2YvHgoBsXsEKZHKxGycEWm5B6UhJGZTB8WpC0UZlOOsUK/BKtOBoVZvAulPe+ClDv9iWNAh/xfYIfnNX/CU7r35B68/n5P6JK
# DATA 4qPz39pZkDx7oAoiGR3PFrgMy1ea7KW31cuJcTydEZiyJIaIE9QxH0IZscJDMh7OjeB09j9o6FBk+j02KnZkL+QoSvYyhCyl6hED
# DATA /JGg4a9RK/JlmGi6xyfY5wVsvJDwA4YxA7ouhJAjq3ModpzKKDoi+1HvCSTshJ8soPS7Oh+V6f6BpRjWE8pDKWudh9sW7MmF8hSf
# DATA /S9Udn2Om+vnlqAHAqAtz5oioTum4vU/4uFGjSrKiYY8KzooEdJHlnxGrU5GDXvMJjY+IAiQYoB+LtY8DhJxBqfP7cnwqNfhutyB
# DATA U+VYthA2f+SvVnTNDTvNmiUDsRDLilOi5kYykI2zWNmklx5Kmuj2yOmnG4VmP4w+SfJ5mQxJJj4lVEFIisQHdLFOQN85gjVew+g7
# DATA cp1HGOL93rNaWJn043LomU2ESx7Glf0ucP6CWUn4dC9Ew5Jg6VH7yM2aBdfYcJnomPHEfn8aHzphgFBffDzoFOQzog+DYcGI5h7G
# DATA yiefJh2D3GldQqRi3+gCcjeUGFPninm0gs2LC0fR5HDYLTEOgoPAZ6Yopwes6DKZidw4EcKV5KHw3u037nhuAz8L/luwMFx4/fUs
# DATA Hru6vm22uSp4gdjK/6CMHcbRD7jp2vqaYhwB2gikrQTZwj1xpnIwx0xVUoWQVtjVUEOKSQw181ViHbDTDw4KYaM7iJu7g/AWdtPw
# DATA zpDzFfUxIzUkwVBuq+Id5aMXjY96Ewq9L5zAnVanP5x29/ttMOmPemT1DhEwgOaNvBDUQ5zwh9496AzpNX5LTV3KqzIFBLWTEk64
# DATA jYiOOMmRp3EgBhqJKMzeGMUqecioCSQ/9bSRbPsJuqOIEQUWxz/G/EPl76BCKphwYlZ+ibN/BuJQhluiIrFdnP8DCfBfo6EX95/f
# DATA sQHkGz7QCRosK/XZc7JkwiOhgwxnwv3JvjI8T26R4l+QpD8/+0JUBharj7QB7hPc8IzFYNXP7O4yIUQW26XSIES38rNhb1DYD08+
# DATA OAX7+RPw0idXlJI1/DK7RwVhFTH3LvMacDY3pDakoFIg2U4OQdCnhLOpGKxgtvMj1mIEgBqJQcehAQ1ZubVbbt76sb5SMcEjmydL
# DATA JUgciqXNFl/SVLa0aDRPPxScAf2bQw6QoNaGt/DvrRBjIZDqZUfMNLE42/1Yo4Pae64uPPG4/Dr/pD2e7/f2dCrgeXF53pIL0x4y
# DATA ZEWZJ0hxUar6lpypWxgAEt4Sr90Kk3EgdhiZkXfI1XYYfRMlx6SOzq89cXzEgls1ZCm3gIsRdWOxxbzNLc9MnGQ4MZlnDTNIRrrF
# DATA 0xqB09xYpvoRCwFL1yn6PCSs86i0O0dRuUHE22woxFOACuICZ/Mah2gF10GXhz/COfFjZHZ/tJgdt4nEAmpsMr5ca7TxiUyN9gUW
# DATA k+KBaH3+DI+oL4LllUd1pe6N0egtNrNR1BEHRDGJpDN5FnW2ManN302H4N8YgM6ki76OnQnpZuLDqN+X90l/IgTB9oh2MeyIjpHc
# DATA 3QUa2hWf0IicvEEXb5jXXoNrr73GLTTog5JTcYP5b1icl7RwK5RBhHaC1LDxeNCbCFlj1YiE2IpsQ9rOw23zjLw7WN4XskyNI77K
# DATA QxARI/awCzhcmmvbHbzXht3C+yzyJqsxHJIj2rMDgQRCSIoPh+K5x4/a8Qe1BSHd7Q7U6NduCEZHY3orvLELSiLeqO7duXOJAcLF
# DATA k2t45MAYgyLWlRi0dh/61NiBksRbG4OVtpDDu+1x7WZZ/C9YuF1avFtdWKgCn7K6viUIS+ybP4+6q1G/fbwddWq378FTm6CUj+Ew
# DATA UJuIPRbLXyPLZpNGN+reP65h42M1sM5YeEJjLhUVkysgRmJJUCTLCFV6ppyhgA4w/gLwTUi9NzlUsZpjKckavqoNI5TD1EqLn6w3
# DATA tHxZaVfHQBbK9GaFicQMFaiixuArdtrMdTFKRoHcUta45E0p03LwZE1mVk4+aXH+6RgHxX0LlFYjf2iJ446qBtxwY3a1Xe2KtC63
# DATA K5a+q11BjVfbjuSGNpk+sAl35dGx5TQtVXWzqzFd1S9Wp0FCRtXGCbRdkcKgKJlPoe2KKUL7C3bCU0nQNHvCoqZZ/qW7QeRdtRLz
# DATA wripTVt8pZ3Q5yjMYJIGtDW5OFcIVjF5VkwhGV53tiT6avCTKBqhpVLiFwVyK8YTN+T0HnT6U0A7D8AzY284CeOgD2gEfCCJK8ks
# DATA 6Y1w0pdBpLwsq8ZgWquZgj25U6YxvKKFgiIveetZWJfmM3a6TNoIeJgsEEq/sokEXSMJ86Qfe/K5s/wCfkoE2Gb0BGUX6y602Yfx
# DATA 5JVZyLzw7fk/0PHx/L+TYwYeMNE4DwdMsTM7KYDIDV1U2bAa0yy+ad6CljRzuJHP8O72u1fD1p3wtLYUI5fyvgbr+88IsAQTuLKK
# DATA jEQy8fKTHhxXDH6gUw5KBJIo6A8PKo7Lfnj2r4ZjixjRqjhAGX6NCMmnc49G1Hbdc9bthqZLDDssoovN2vpaSTtUiP+zuR0idqEj
# DATA NSOVWrrT5eL/iS6K0/2nrYNpe9z9Dr0As/3/Fpfu3luy/f8WF24vLlz7/31P/n87Edi22+NeHwAfYjC0QN5QxiF6/PZ7QorFbLq8
# DATA HZVI/94bUNJZsESMKcH0cZYL4H5nMOlfwN8vPpxOeuoFipe5mAcg/wbsIqngQocdivCa4TdHbn9+7zix+TuOcnfuZntdRIMntZOb
# DATA N4exTBIg9teHK63lh+gyv2IofGf62W2RR6Oxj4GP2Gdk1Tz/CE7bOgLihbS5YTiG+Pe3cFG8Iqb1zcDDT/eF0PUUcKrOPgUfGYwn
# DATA +OT8N+FMHz4xZi1jO5T5QCQE4WEPzZTGIG+i7cZC17KRftl6DW9WnrYFg5aDfffOQh5ATXpzAsrqAbSomJ5QwFPJ4kICZt9o/A49
# DATA VX82stHqdGEf9Pp9F0hS15JlTrMNaXTK1AomacdJ1U4n6SNbPw2mWLS+fow6dCCHr1WAkCATbeF+CUue2Ga8ljwwqpH52ywfe5zP
# DATA 2vdfy9g3jvaGw0lLstOCGLYSq8g6E3E8EotMSDTDvpBkaqxySah+yzDWsgSQgKaD3qSWqqBJvIj4sFqVpSmP6r0S2vvK8sPISYFc
# DATA fy73iqP2+APUrNNLhPpCYBkhax53EC1PDHcZHbx+NtwTC1x0GrD5RsOn4qX+MI5h+Pq9DyKpqBRnscm4PYh7sO3hwdLVPIpRfHm1
# DATA I3MCmLpSmooMJwoXobN7i2aIUZM6RGiPUhWaCrEA8lR0e5SVdXJYRz+KmkzvQSNYpLRWu4NUvaFdoqk5BFA5HhVRyI2Ac+aKvbC9
# DATA 148MLePmMJ7U5qfxeH6vN5gfHwXl/SDRDKuaNBUdIkKVp3AAMtR0hrYSPeKNBRVSCnVB9nDUlyqxxFPU5JDWUgXznFvzRK2EtBEo
# DATA NMlapT8Pb2UU5Ftl4pzBClAoj7pygywFFLQsmsZhCJEYPnEO519PD3udwxrJTBX8UZJSmZk4TLxOyIKYfYqkId5KsTRxU34DEEZ7
# DATA Tyec4P2n4iGsoRCKH7aZQVxI7OBcoL3Vs0NzjcYa+ZxEymkm/fHwRgVd+WLYDigRyTSGvOI05JaFIqNebmdGiZ7yfLzt330iFTs+
# DATA fcvRyJ+xj5TgaW9K6dkIx/sTxQKffcNjKG0hanj5QlmMkfWIIEr3IXHJnglZGGtI1FMzusURjg7Xlo7Sn2K3SLRUF8Fx0w0sprFQ
# DATA jh/JjnR7cXt81AL+Cx4UTKpIdPYeWPRtggxZLRZjgJo2z9bnxS5l1r8seIwsX6aSA9kCdG6gwpBCcCVYDkCOExxMoqSOAXUV/XhB
# DATA VdEPeuyAb7CMrgt52xn2+wywVC7jboxtI95eLgv2QzRXQ1xIzejEPdxhIK3ISFDPcW2505mO2x20XSyCtowWjs5GLjlVs+hNnSFX
# DATA mvECTITxxqz1k5BtDI0mNlac+47EeD09jAYMNs/BY+1e39Bc+htjt940qWZwiZyrOI3k9bJFt3D2Qv6FWLwvIPz1U5u2zz5/MyD/
# DATA JPRp/lJaYFNFGOQHfENe/BaKADMpOEWjB6QFRqtWRqFoj5e5JTF2GK4BQKhTNp3vHKMtJxKZ912mpRDOEOKAXVMt2qoDzPVqfSsX
# DATA +BcXQ12KK/yzsVhtKiwqea262AS1K6Dsh03SI5r3TZYpS2WWScFiXMxC0zGbzxJ9tdPb87PfoYM7UFHSMv6V0vIXE2584byYdkdA
# DATA Bx+CSn/Y+SBxLgNHeIQwGfAJUvzaaK1s1Zd3gg/px9bqe1vy+/rG2xsPH268Z0kqhN4vxMbxdARQOBKfZH8MpxfHsRWx8h3wk7X1
# DATA HRP7JBsLJYmHItMA6Ddaaw/WXaXtT6LjvaEQj9ZkSwvFbEiWC7XKj9BijAobvmcfS2GajDEDBZg4bYqLBfinxFcAWKVV/2mGZjoh
# DATA C2pAspe3MCQGMwMsJlRCDAo44j8MZ30znf99i2gI5/+AETfEK/3aqNA2e5jLyTB8XMyekQF24zc5mLUqo4Npu8Bg3n9CtdqvUnVo
# DATA ng5KiSL8c7MxUKKacvsAXBG/IxNApv5/ceHuvTu3Xf3/6wvX8f/fy+fVV9TBGzKQj44nh8PB7bkbN2485NTtkAmIqEQ6qVVgnXCq
# DATA d0rjjhkOEA4O8hqMh9ODQ5QIldSc2zBw2I7BIKB+HrU7ZCkA4BfUY8CWQzdB7wvILFsQExxP3hGssX8V8AJChFTfwdVqQtWmGx+A
# DATA Z1jWBqxsOu6Luipjap2skxtbgtuwccypBhDvMWrRDg+ITey9w5jnc5SdHA3qbK9voau/kOSMHAlzKw/X4MSEc96HCSaVi5QwwrmV
# DATA jfUdIYjVtwBra2dr4yE+boshoEwdD/vh3HZ96921lbp9BmOQOqQYpUace7y+ttPa2tjY0bKNz1lsbvPxFqTwgESkKWWWnyyKmneW
# DATA H9S3MUQKtRic3aU7fDpARQ5GSlGSSYahpawXIaf2POYXwJmjNxBTyaC1vX15pyPIeSBeKM49Wv5p6+HGg9b993ewSiNsXqltKYXU
# DATA eHggxjrm7DhjOdOCoABDEdHsS0H0RIfHiFWxCeGT8WGwByY2sY7EOIzombjE2T2kXCrF6BiPye2nAZOhjASHNUbnN6K4Gig1Wz3I
# DATA +IgXWBlFR247wYaVRxU9XGD5KMRsnvF5VpsY6QRZO8MuHKI+mcVcNkLqH/RDaQobo7yDSAZC80SLUnBMdFIfzqFFs0448nDEjLpJ
# DATA zc1jpJtkdp8HW/XtbVvsdjpMOVLkvKJKQfbLybk5GIJaDCNA4Z+C5/wti7FGWFsNWPIB5PP14eRtIAcnmswo4CTEUUL/HMqsgX9R
# DATA nRp1lwHjW7QITtRISYCkjiDpDOUSG1DyYp086Q1RFycraHDpTYVeAC8JZiGWVIRpaIAHCUKNpTYEgAPJq0kQLJgPtS8ULLynQr6M
# DATA FVIBzWkFDMjPClgTRNBaV2WjisneN4xeNBvyQXB9Omo/KyyUcCrKbl/0yDSLiSIrxFmoLTUeUfu1miiVXsRljHMITmkQorD7bGGh
# DATA vPtscX/32ev74ssP95ucMg2fLYoz6NJCc87uBE8MtLvguXoraJyEbT2PWBLA6BMToQfFb/x72iw2ykt3qm4dnIVwmbLMi4LmfJn7
# DATA MKchv+PzaaVSXO5G/l1Vh+EkeYHtGI/PJTS1/lSv3vUye4E6PM9YqPYJQ50pTA8r6U1VTG+jf6Uj2YrrDhU760lpL0b9iKOt9ICN
# DATA DhEmnb0/+ZGQBxh2eUrQrRpis94kV01YuSHbAPiGZ7J43mRF10R1sZs5FnUEcvnBJs1FWovS9d8DrFZi6oJz67fxtC4v07g1cNyq
# DATA TW+aRj0E6I5S4OUeT48KqtAGFtjMLFswh8JMHlFMphpF5wzViFqwUPW6fLhzxZnA+mhSBMuL8pnr9uJRv30ctDGirg25GYIbCwGD
# DATA DdyouP4H2SRreAUmUtkKUdUgZb15JAhUbiRrMFaQtwnJ+lawKG+siKEHvtOPBgUaV18GDyTd7Qlm1LCe5cR1TP54wMYq3LRO0bhD
# DATA /G1xYcHzDhEANe4mPjNv1uI2KTa2RWPJ6MuUfkMyy6qfhTqFRv32KIYUJzhb4iWLKgtGPfuCHOJDqojkoadAhN6W4PZVTPQAIsKP
# DATA oCFbkrqMeuUlc7tPbimngp13+oIULHnIcLKUymJBLMT4JcJHf3jATJ89HXjPhZypkKrIk5FTchVMeZHMCZk3unJtgI73CsFLFKdL
# DATA yZGM7WLp11gGNNPNqPD7/a5fvfre1sb6w/elTtVSttZ/uvIwU9maQChQohjwyWSWzKrLWNXzEJQLjYdTghV95k6VnrwKwRXJsEt1
# DATA 2UowSn6/+g4Fj3sAB+QzVgLdNFQEMSKdPqQw3u+6flAGl9Kq1f0ux/Un6bKF1F2gAxCfrSDOY6KDQPlwRNJOIWyAjEB59SbjfdzB
# DATA w9feL792VH6tu/PaO9XXHlVf2/6bkFz7KgdHtMejGNFErwQ6h0DKLPhFVZGXRKgiasPpZL/8BkSjQs/jWshuHlIG4TZJz6NktxiN
# DATA iSktMtanTTS5qHJ5c7O+vuqSYqqDlRpu0KhSS6uuA3zK+IcMQU22IYkrrpTTkEdLeXbQzWLeksUJHMIkAXEPjkzZFGYwMco7J9Gt
# DATA EqxMLovUIcbBSeWEzAC/35HiBQK3LD7L/Cp7aExxlkZIKk2M3qG7m7b4XBFnt87hoFF5vL78rhiG5fsP62EqC5ZtSU7NLNPX1qq5
# DATA CiTd69/riGmfz9FwLGFFMOjJnuUjwQMYAgn9BgEzg57z+A06TiiV7dba9lb9QUEWIrE2UqNYcoyiPgFMB502HTTM8hnqw1Js2UY5
# DATA an0cRR9IgSbxftl+3+kiqKdqshw4bRTspz00mmrAye4xBQPjiwrDQfbbLAnaI/4FY/IEnd4Ke8izG0t0YFFPNKrw2FhIbV1+BARg
# DATA eghcv7kcBg9LZ/UZrYkGXT7JwCBDttnCOCzDBxg1IBoEzZsMSh/8pP4+3grJ81yP81500BsMUgq6X3+wtp67KEAvoDbBlo+AHrp0
# DATA UL7hTfK0EHLBj/Rdec2hVx6osLFVX11e2amvBkYbmrgHiycaXC5gOxVZfSGOP4JHxRrTylrzfFcCQiXPsZZBi06vDcpjIo/fF1UA
# DATA qOOTmXu5FpzIGilzZ0lxRs7LKn96Uu2xmENZCA2eKi/JQz9olaEqzJ0ob1YO+sO9QnhTKjUa1Xt3QF+ED6mnvDXHQkJJvH17SUOH
# DATA UZUgfnLlGdoEBHGxVQn4ToLVGWZWfIeOPIYYj9u6h98Z4w1uJGTWwCIaxuvNYvHKD8owFnoPMqTxXpQ1JN4NyZcw+VLb08tsUWm7
# DATA Tup+lbENMT7HpDeYRnOeQBcjhXU6/8/JPs3TEaGlIm1WgDnDuUhwu7/djW8W3qpGz8A4thvfKr5VYEiYVtNAj2neLIoHa/Bw5Wbx
# DATA B3bWajDWVB4Vq36dj+asxH0+BDp5Kkj9Q+QrH7KU96EOjPwQMJbe+iA6/hC2TFCSQczyh3G7P/mwGyN0AHSmsdjEmtdSRlkuMXp4
# DATA qWl4vGGK7t0bu2FY9L4qGg4KESyhGPxlLbhTTQ1QcngqveOuqYQgmVgwVAyiiAxBm1E4ofYj+hN+g1vM3T18gdgAbkBO008RM7Im
# DATA rpYk0gud6I21SPsN/FE+9VRXydiEmjIGhbdxqcIvvNU7Khba08mhWOI/R1WiIJRGtdYk4toTBBCNPxQT2esUgcZ2twGTZhzuLhpl
# DATA m5uqW0PIdYjCGjcEz3prd88iTnF9u76yVd/5cHN5e/u9ja3VDzHdy4e8bbbeEvvmh+KB1fr6ztryww+XN9fo2vLjnXc2ttb+ZhnS
# DATA IhXdQrky1Zli4293x7uD5q0wvFgHZgsVjd14d7t58y1R6yxR5sMfFMNSqnCQ1Yzdvej4r4xOmhBQab/3QpsGssovACyPeL3Jf0UZ
# DATA tyrl5s3q/DwMXTz/42rzVpW+NW/9ODGGP85u/bPFvd1GY6H8VvNmIyjPi39/XP6/pLUo8Z6E9OoctsftDgRYIzCP+iXWEz4JClLz
# DATA IsRHTEKQ2wST0m/jYrq9FJCPo3XjlVqwuPR6lsiqBLpVPi4GnLMzpqjvdjwhJPdKsHMYKYWtpbojTSV4jhBWO7pVVACGj+VBW0st
# DATA T37iKCy/UubeCemG4Q2AHJGNhUvy+ykfbvuA2DtpKUeUFvupFLQFfouM4MHRdALex8FDfAUx6EvQzoFgRxNsMHhPkJOA+NmeEPB8
# DATA MGkfGKb30TDu8VFZR3uSyLNVf7S+vAIpp7bqmxvbazsbW+9TXuDJ5Kg9mFeoN2XVXNd+loqNJuh83vkNtKmak88ovlV/WF/erqto
# DATA T2nWY6eVglY8hTIRk9jpKgdCKpnugUvtPNY4f6IrPp2XnkHzNBdvKbeOFrpu1E5cL/1TwwmecMri2km43IF9CNQi4MABASmAj/pk
# DATA 0OXqb6FEW4LM7aLc8gobCKsgkJc7cC30xOiGjwUVlpcPOC+2ngLzHBGe0puG4yd77xSUk4eRMgOEsHEUj4aDOEqcQPk6yURLd++x
# DATA JwkcMdVcw/YnHgeruH7iUhOII2+jmUDBJlEZ27DKrQuol5ehGLEUsI9YDKN6tA9QqaUpueDUKp7grZ99RRwyf7LbFTxd/gN8sn3g
# DATA RGuO7Tq74/Y+2Fp6MZaHqTUTD43Eji5TU1tPXqbjnNcB+gJe6FbYF19jhiSfJPGmmjITpkDkHxVrUMSWi3+Lb4nhMUue0Yl361vb
# DATA QmpQyrcxnrsnU8G6C0ftESCqcnkS9BwyeWmUpMFxAV4COl288/qdN27fu/M6WTLgqtiJsMjLtIXHjpp0KygslIpiHRTuBGVcHVSu
# DATA Dpu13GmqmRYb/7HL69ONmvBxCqAwa/w4QBiXM2Dn3rVWMeJKS1TdXMOwvQOJCJmqWP43Vq+FyO8nmvyL16yLBxzL4GFlT4oLUSoo
# DATA pZGfP368tsqvoniBX3OurL9+XN/eSW9XLC6NTDeUloyYPxK7jvzFSW4VFHB1hvcbO0B4nMDmDNxt8ds2kYk+Z+me8ivEH69vL79d
# DATA b20u77wTWi3KZ9eUDyesmkmvPj1mipL0YBnQrHQNtccuGpZ+Ph0QyyASVVQJ1VSuJdOoSH1vLDQdpR8Fi6JZzkwPrt4oEl9f3txs
# DATA 0VEKxWofxhd4OtcC6gnDZ5n6JKWosfpmhFCAHsJWuf6trrUGR4h9QPg8uXfnVGoaWMOQ7JJUBCBMLuUBMgBkmY3Q06B3vb2USUSP
# DATA 1ra319YfyAHgXRm0FID5etTuVAbRUy5Owf+WAva6LUn360p82BaSB0pj3d4BiH5Fj+9YOt2XhPhOStcqVX/qoHjLgoCmCubCLSby
# DATA GPAMGVJfbCIIsouxQgZvSMBBcA/EUG09c+C8gqhj7MguOAljAhbCJ8P+9CgCR+CG5SKovCMb+DqpovAbJG+iEnv7XuVKwVgC+CQz
# DATA Z8rjBBekjISgiej6lXDABhaTt3SlQEm6ccvGyo28GhaFVLLULDYNTY9ahmL2jkdw8Ar3egMT4pEA4ZjZFDXgYzVZJbtXtyBOQNwH
# DATA VnU65/NeML0MYKtoyIY0fdGbFr1zVa1HG4/Xd6Ditx+urex4kqFx8Y7hDmdP6r1krT5Kt7cWiQhsVCCHBPXuppe0yk+RlkA95UVY
# DATA QezTVyW5FHza0UVQzEqvi3AE7GRZRXPuRfM+8dRxwnBZSBCiJpZ/niYBXwFwN+q2eCPFjaE7PRrFBWmPLqaiWnDAdmEG5isoCcQR
# DATA HwgbchUHBeIvqDeQbp0S3cLFwnUAKZKAt3EPFBMmxq0KgOHgl6B8H03vRtcousLXL3QEoYhYfMkcHbiFOo5EowC8A6oeDsrsmbA7
# DATA 4GsIS2vD8ebHuvCRro68mA84YKPEwefu1CZSR2psgSRURonwIwwRJPt1haERlsuD4VPxhVtz4ZLGNFKpJchDAQKkCAkWdPKTYxYY
# DATA DcnF0AABAC5gnvWBYx2rvKeCF+Km9qakO4jpbHeDCWDH0LYatcWWjcOtdECpIqZKPJC+cWakIbBETSmbvpSAKbE1qS4Po9JxGVp6
# DATA NMFeMwUzeY1HXOwDkSk3Zolr3LDbS8GParYAVAvuLPzwnsIsP9Q2BdaNEo7x7hghdlAfBO75YbP4ZyQ3yZQNSRlJ+WiiRqqqYrJb
# DATA rZ5Ysa2WaEJ/n2zLZsSyuFhJJzv1iD7i6DfMc46qDkUurCvpCG+cI8wy3X3PKKz9JOJ2J1QT1rBklcfvOvEJOmSd9KXdZJvRoF1z
# DATA W+1a3DmfvOPt3pOhXQw9C0IAeGlThBMb/gNlN6enBGuVrfHDT1iEt76x01pbFwfxh+ANpquWaiIquRHybw9MR+IJPSzg0MUEI9WU
# DATA 4AZgnodnx4sp3DlwpvdlnJIHTBxYopyED0BmjNgVeDpJ+0Agp0Xqb92QLTEkYQYocVK/MeJgoBRFXKgOe0t3IP0IPJ7Pdcuv7nAH
# DATA NXW1FUKoCvuHU+OGufgHn4fiu54Ap2HZs8B0bLkhqkVq+CJqukZfluRS10CeTuRspY+JI4xii5bfNSTEIccCKMJxZHKdPOADYHH5
# DATA 5gaKbghxHUO6/DPEsyTKtOOAMMxRjNk0wgOYDHikA54RfxSU9btmIMECKB5fX1pIiVOBdzjuDWusyfhJ9sWoCQrdqW9tPd7csTiT
# DATA ajL2TJRCsONCgqqqdgBSuJlYwCQ80RUzqQF3V5070B52AKqZ0AEYnx0g6W+aCpiyjIsjDk6hOT81tqtkeDUz0c5he5DknqgzRgJA
# DATA ZA8yIYDCuN0hTBwvh5E3UWdqMM60YK4suW5zFRwE7j/efj/h/3nsC6Qi7+FkNyuAeHkoxLfezyNzBVK/i77J8JWyin/SXDrTO2K4
# DATA OpNPJ/kom4u+Rc6GNB3EmRUtqU3uojubDlVVwcXyfCFRlowjh5DZD8btbpRjb0/n8MhwvJxKdA2VEOb4U0eFRDF82ur2YsQts6CW
# DATA Eh2BEELZTmQXUCGR1lF7IIrrks0LiXVmPzaXH9Rbj9YebKGLCXZnbcviCalrAH6mrAC69Z3SP3uT5945Zy8eQx3oi+FOic9J7r21
# DATA jL3X+7Jmmbhxq5/pXl0XFjkcBiHrn92xS2xYdgHOrvWjjF3rQvOff8dQjmyu/EUbBQTUUZi9noeqyXqMya1qYVvr6/SomLGIxpi4
# DATA ejd7TXoitp38GqkUm6JKISzGTKRC1qmVEeYNwAANAEMTmuPAkrL9WkjxngIx1KotKlDdYPSlR+1noAQDGoAHXPUcvnQflD+olEut
# DATA j0HqYFfRYl+JpVPIlBWNuX640OuGktGKSyA6qP3E0i5Zjh4+YitcEqvKIrwZgpk4Lm7ttFQEEctLtWSo05zf3VPtLDlFdc+D47DM
# DATA J59y8+T2vdNdftAX1XUBEk5Z4laHnUATGQwFALW2sACTbMkKlxQQrvxEeCHWfOlNzNmUi9UZB8zkNpbn7EhG/wSIAehHmOmliaDW
# DATA ZXAPdNRSMqatkJNKi26Brc444ugnlEhmM0uKzkMkFB3wZ6wXyG3Dboj5FkSSuu12AUvxs4CGOgY1GdVJ/C56BJLUCENcNHLt1szh
# DATA 0zuXgvs2ptAQNYr+Y98Vi65q9LX8KsdAt6Xpk0OuROJ9Kcn3ys8RLyW++TYPJYa9DE8mxyhPhKtKG0+ArY2Vh2u6b8n0q7TjSlUl
# DATA 4tqAT2jYzJhN9Ifggmku08rFNWkqF9T3pn8ndGSjm5T0xS8THINDAQxQtzeoGW+u1t9df/zwId4BuUCuP8o3pX76RIjXFxcW/DJ4
# DATA xrJe2Xi0+bC+gzu/vbTz0YOGlpHyhM6UfsE4qstJOL19kwn6yYkD5AkmYPYQyXB58V2KIJcSrHC9b2zWeb17BQ7mTAaoR9ODB5Rj
# DATA jVnWlmlCn5mpVvdj/3gOWikgI6gbvLfgJq7BfAAt0m5yP0ldb6+fJPB6QufO4pRdiD00bUxqWJth7O3FjI5uH1agCU29ku4WjYxJ
# DATA CM7jVbpBjUmCA3yerhCDAjoVaICeftQWLQQ4s73x8GkMyYlZawHQM0ABk6h/XPFzyzR1SOqBP/1mLitLuuBmkYfHEiOGy5j6aqYb
# DATA ibWKGLaevVNyaJFBmy+XTc0g1GJ2ndhltCLau1Myj9N0PObIQ3hHmwUvGCJaTCvWq0u+eZNzXobtJ6Lz6OZQVS+xazk716gmabcb
# DATA fjB5kFW4ZuIhF4TNkLFoUE5Ns19Hnnsg2ZQbKkcG5ocJaiM7MyZybLUKvcEg8gXl4nWME2W4A3KVlo7Wrg2XcUARsLyUBCG3AHNc
# DATA kBwY0FseucUrursI27qdDs62qK2AmFIwNiRcGPfX7xcztWJegV3mIYOKhai1tpGiZbLHL3N3s4bZojpPo5KnG57LZ+gzgGWVgpst
# DATA f4CrrurCLeb6H+L50trQlJZe+jokz950p4Wu/CXjJK5jKdDRpJR6NL+81jlF7TKLvfoN2bN0uZaG4qX0mZe0tGc1MLVxs9AFL9UB
# DATA 5dhEsw7uPHK2XYadrypwn1ivv1ffcip6NdgYRApTFwWNnw1FR9t94MfxdH+/1+mhYxfE9ckYRQjRAq0DjEpbHOAOezGC2iRC0U2g
# DATA LpPjMbqCwqOUMAvV/DyMid2C6WqAC5SBclmslvEKl95MDQF/eWSvbISvnGeGlHIzlO7K85UOTD5FunR91dp215+VWY+/T5dSxKdK
# DATA It+P+j1N1Z1QyfsdYEqpaviZOvvvRzVvauX/XFTwuWTcq1TIz3BegoBz66ELqeEzCfiqlO+G3v0yGndXb522o7+031kubPIMnXVv
# DATA sD/0aeY5rDQLLlxHIhECUO4y4sML6rnhvmlC8GnXZ5Bc8UoU59gK1p7PJuErVpy3/DZ6Q61JVHZQzamOQ02TVrHzkEVdYr6sVsfW
# DATA 2LsSuoEB6deMkfbv3xSl5maNNkAENjZ2OB7H4qL6CRbE/mrjvrVPmjgEGMTcWlt/e6P1tljgXB5QdjE1nsRTQH19Z+t9swQkbMeB
# DATA y5km2tNhknQOh7kLnf/t9WnnYDCIT/fczBVx9m86cQ/l9vn0/FeYl+sj+Gl5MKSci2RKwFoGzEQuxTMpt4UAAO0ry7B0R1euCm9i
# DATA RGENogrzhPzM1FgjLbO6Gr/79tofpqmqNciANiUi/aQ8jZ7pXQ0T0CBeoBaIHwlJuUPT6/7CwTxHitb9G+/KxDR6mk7U19MqJ7Y5
# DATA kQWeqhAP8Qrf8y/g093BDRUCkN4OX1ZpY2NKdCj4kT4KeestXsjVRy5MOCBt1ZdX3w8v0pQLHcsucTyzHOyZCtTkaFb5Sk3P3iUd
# DATA nUyQBk/tyKYSUTYgFKg7s05Gl67+1eA+aZWhPkqxi7j4R+1jOG5hxqV2MIgAN35EWWJ0nqXK3EztrKJnHtCan66kikY+JclACbtY
# DATA XDob/I648z9rZmzlWIOsclXI1Ql55j4/+/r81wHtpLLVlA4mH9/VJ5i9tpCsSsbWZVgxJcCjnxubxsHviy2n0rO7XGEJ+af9QgTN
# DATA 2BytR2vbj5Z3Vt4JX2aWObESTPK/nv0umS31C8yUCun0fkkpBMMZkzrzuJbH5DlL1HPMrtlCnr/oVJ0P1evJdpJ0+slORVScWbyb
# DATA PcfJ/2Ck0XEdNmen08n2L/BbBuxEIxASZ+Yo8rb6NEVcvoRhJ1Mb9Z0awV9FlDQ+ehCGDAQRBqhh7wZ7xxRjOhr2BpNKsCkGAQKJ
# DATA g01UtMwPogkcsj2lsrIBolOHJTzfiDqCznAEec2UorPbax8MhvGk1wEV5mRI+0tHpkW/lMk+xR7fMiHs86tBjeUw0/R1aV6UIH/y
# DATA beaaCYdDb0q5wutTeNo3qYxNJi2bu0p6TtAyKq5pUjAAf/v97Z36o9bm8spPIGOK9GwSB8HNxzthVk+9eVONNbCCO8+mvQwGXSIA
# DATA x0j/+t2smnD8Z2VsNbYpmbCVT71ehdWl1Hs8cG7Am5MI/XL+IbkkKDhOScX7US8Wg3Bgg/8kVEqpT6scMIPes23EXyyYOS4rO4eU
# DATA EvHgUe/Z2qBkJcCs4EvIq+hVmR4AgQFaE3w1NpUzoA0Eaw+vONfFRewGA4oGLwXtbpfXezwdiVZhJIh6seh5B9Bb+HRauJuwSXrK
# DATA VvBRou0FjLnnttCQcP7Qgj+taNHMO0Ds8EiUKYphVWfCvGotQkIkGPWPZSyZWAIlxBBz3tobdo9tXA18SJ04PfaIaNBtSVzBAjyV
# DATA 9hCBKRbCFYLQLAMghsyIKQEVPUpKTwEWxGIJIRYRbSHMW/XDaHAwkRI3GLOg366/Kb6u3459vX+KhmkSMbAMa8gPcfLS6M8MjM8m
# DATA KhMOQItnhNuQB3neZ4pGWAEQTdvjqMVoAdga7i3jI5igxASRIP65j4DEePLBGorpll3c95Dy7izcBgFLmrfCtze27q+trtbXw9Mc
# DATA Kl55upDZSMFH80F9h7xt8Q6pmSFfLMkRYbY9XDdsCTDNaNzYF84fIpujfkpHEIPgUwjnQclNof3zqX62Wa1RWmwomqywTpnNq23p
# DATA QZTaUInOmNIeerMp4Z3ms3HBCT8RTodL310EWfqYYvWIfk7fFi4/jERwHM178dZQKPlL1m65I1MU7KVo3xN5nLNlmxvbL9u0PnJk
# DATA RWEGE2pBAsck5240M0mMyyNsaRXmafG2nXF7EO9H43IdNjeKFWT1G78tKKPSiwVz7E20am4h+BGcWgr6GVRZ2iC5V0bMjPNpICDS
# DATA 7OG+g7CfTluKme4YhggLJUtEOByfCeOFvgIuEIh3gnHxjEu2FT3poXrh9Ptesj7CxJa+JHHi4ptvdyie8r8mVS7dvfdfiChhxjwY
# DATA Djo07LugTc2pOf4fGtSQbWmSGG3FCslLul3N/GS/dKm9IZXISSy8Ju//DORtq3G/J8I2aTphm7kKOk6Xqa3DwR3rcACmu7c3Hq+v
# DATA uoeD71QtajXoh+TBoxRAsJxM31LS99wR+1SWGkn36RK6JHcejbHoDltCHgR4OOuMad4HnuB/gNQq0jGHpinpNQ9PKURA4xUF1Yck
# DATA bFz3YwE6L/usne59/FmYHbbMmILbGys/qZtUbpZneYyix42pfJpIBRS56JSkGoYw1/GhqrdYCXR9z3RMYEUV/mntDzFZECZY7YE/
# DATA PCfXBDpqtUCKabVCmfV4HKMjh1h/+L2yPD6YAozhJt5RmbbAQtoSMlCn1Soab0J+slabXyloF0d03txEDTgDDeMvcT4bjibzymVT
# DATA Wm68hZk7bedwCMjGNQI5RvFQO006yAYIky6DTsVQlCUSJj4rQ0uamd2QcZCZD5HyvPhm2v1+ey/qZ9xHM1t2FeANml4Aqk0z7jN6
# DATA b8YTjEvJjeBgVn4W/8DTUv8Eoaq4mUbTHttYF1x0yW10860/g7P41pTy3ZBbCa1tBVsNuUKAVnRSBVFRxQ6F1XFAc2nmDXyLzBv4
# DATA VQwYf8PZ4e84E/wdR12io/vrJQoycSYBeN+tioOf8DuPNP/iUc2uJEGdFqSbDeHqVp2rAl4RuljE1tRlFSvosCqHLbswc41llKjx
# DATA J/Ai/ux19dz4UOlJL+0WVZz7i+vP9ef6c/25/lx/rj/Xn+vP9ef6c/25/lx/rj/Xn+vP9ef6c/25/lx/rj/Xn+vP9ef6c/25/lx/
# DATA rj/Xn+vP9ef6c/25/lx/rj/Xn+vP9Ud+/jeN7IzaAHgPAA==
# END_REMNACUST_HELPERS_V1
REMNACUST_INSTALLER_PAYLOAD_V1
if [[ $EUID == 0 ]]; then
    bash "$directory/installer.sh" "$@"
else
    sudo bash "$directory/installer.sh" "$@"
fi
