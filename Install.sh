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
HELPER_BUNDLE_SHA256='9893a241697a6c9726ec8caf3fb1acb8add6164cb3efce6d2953768fc6410268'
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
# DATA a40+CPA773t/+PdB9r9RwP8N7v/ugnaWt/9Bt/uD/f9vW//3M6wVEUx9dehiLglvUv4XSwclk8mSNI6qn45GVCON6ckPU7xH8L66
# DATA v3w9p/oWz+fTVH25/FkyU5/xoptxMlRfk/R3Lw58tVwkY10fOJijn0J/jScz+zuXDMb8hJPdvTO89aLIYVbynh8fn+2fYHJG6Zvp
# DATA 9/2T/RdHu3uvTs8GX+wfvtw/OR182fgGmu0fPaM23/fh02Bdq92jvS+OT+hGc3LV4gmx+XCj/Omk8ufccvDZq6Nnh/uD0y92gc3u
# DATA lOxbQEo/2Kh4zw8O908xHaWU3+AlzvMUVRW/2W6JvNO86DdHTbAvLy4Ziw3f0YYs3R45Vp9yskS3tGxv5cK3LS9noJyeuwLhzBp5
# DATA vQ648lSrY4SWAkcJ/u5YxzQhS0LznZYrRomekBhwznfLlMLfxU+GH7XHqlTxXuz+ZHCy+xWWlu+6RTToES44PGvmHuVOlkVlXGxV
# DATA 1xArc0dxCHCUnYoYEhmi5+qKkyFfblIlAtdl6uS2EqtTeVe2bU2O+FIDzKhWl+XK+yK9B69jddvytre2KF2Jak2p/5Q/3d60Tj/g
# DATA 9/Pa5oX9U+XjyqclFSO994yD3F8gzEug0sWZMF9/gDckxOo6D0nUxLDPgq6OLJc21SEayr0YJXxEbLGcwebFGuMYWsEIr5RexHpE
# DATA SQbowHqOXDmm3OA6RRXvvuoD6uymgUaV7qyVdNfOOjIMeCdNwkfH5vYreOsv4nqYpuOy6RR+tWaiS2UDqdCmE3SyRNixCYwfq1Xk
# DATA HRpiSlOZeWTF/5HfuG8xnumb+WQ5Rmm6iOfmjJLwWiw6MnXCbPS1Ku19OU8uU5XB82UPuW0tnkacvQNs+cEc4wNzO1MRhGqhSBwm
# DATA U3l4vr2Jp3qw/wsGCZ8XlVBGsMr40M4qQpHxbPds1y9JBUV7Y+DDvd29L/Z9Ww7QBlHfW8072gvYb6XymJP1r6bxmxnfG+LM0per
# DATA isx64LxYZOlKOUwElFl471q/kAsZjY4hYwXTEBQIlx/xcs7x8vBZmdmQ/wnzI6FPBbFDo/J2DkKLlCvndVmS8nCjtFE5b1xotkjF
# DATA oTS70wkt9wwAAgW6KRbTGwRvvQTcudvGzzBc1d5Vpk5yoKqnTII3yWQ52VFM3nDIBwtu5o+Wr+L/C8Y2nXbAimGYk7IcB3Oq6WDO
# DATA +FuHzpEaeYB0ButeAuKr+EGGzeJgYsaiK/B25Gc6hVCWmUCfDYd2SDgAV5Dnj4CXap0t0tQfY6aNSyV5WaevW+A6GeV5YF2ygMPj
# DATA DzB6q9nrbj0GV9LRyvgyY+ucG/asjzvHIiZxT7wtsRVLd2iLsKliFX8ThivpWh13dF0pvHqu3rp4cF+9mmbL2YyyUdWOUnCXKv/6
# DATA EpahUzO5+PaythgqR7tVoznI+qAhWWjRheNutRfumLHulOyxSk/RU1V5SvYbri0p3PpUIZdEUUc75RvS2P1g5uUKW1GliuemyikV
# DATA gE/lrKSNFSMRV8+cEN28gDWGn2a3fwkafuUvRen8S9Y4vwGVsyJHRx8hDh3sIlBUM2dF1lpY5GIVGomIMlJbZHPoHUDOJd4BD9MF
# DATA 9mCqx3wo3Cpn1oUbk5PK3DHDgjnZmZw7XCi46v4PfacR0oFi2B8IBxbKM7shW07c4R0dkAlA1e1AChMr4RF8jGlrHRfFrWDJIq4U
# DATA LwllwNaqUpZMyiY6cvAtrv42izA6Pa+rM/FpHV3kjM6WywGet8Vmj1w2JmmPq1V67DNADofX2/hOWRpyX11ZlESahF25SNi304uu
# DATA +MtWC0kKrFPkqhnEn7lFXkGg5kX86n4+4DpcEE8OQ/CjlIuo4T4oOSJGWM1HO1rgaEzcf555Vdvji8XXsB6n51UWpC+/tMUxteYj
# DATA K5WVevNy/yVC7tK7hdyVNsWVotaTvLqacYL3lQLurItO1xC/vm5vhWyAfZnzHDL1e4jMFI/WLxUk3650gJvIegU2gfJFVVljqVTt
# DATA DWo1pdEr+eIYUgrRwLCm/pk50i0riXv0449l5gqGbRzjbnX59TlEF3Tn+J2kTHN6PS122aIVtdaVfHtVBa6LoIrWPxnGUZTT+i2l
# DATA Omc3ypnxnO2Yr8B3jxFZBf0VbATbohNjGAeNyMFX4nsu0dw6721fFBiEjhFI22C9yecoR2oYUS7kKzL/7rriquuFjsJdgfT5WSIn
# DATA 8dlTWxt222IVyZBVTa5Wvi7ZB+jArX0O/8Hjy7Tv0+FPd5K09hmu88FxmfuuFFoOQFI5w0G5vvKGg2juj5B5++40sxWxp1RAObNM
# DATA sxDXMBs6BZPA4fl0wU5pvs1mkGRgG1gmiGFyBamKg0DF8mN5hQ3KA9IVWw9xtTOYA4ir2/wiZjlHBHdKIpK7L3Q58DMwG6XSr36x
# DATA JqV7tZfRPFGil7GHNUaelMw4NV155Jtv8j8/zgOB14yvkKjgsZQ/6YLCxRrhwkJ5/IZ89TQzblJhylI3dNwMtFm3I1rVLJ2VFZ+r
# DATA rOPu+jWHzaurmlafa5VqGsXzIpkSBiCk7Gp4D4mUdLmYLencgCHMygM0zO8o0r1ZQ7mFMkBOOD4kCvJereko5YNGBMxZMD+AX8qr
# DATA +hw2JHqr8keEUH3EiIW/42gLVR8EQbsNf4qO5WB2Py05vl+1EeRKF4tva07Hv5WJkaFVNo+zrMx4ww1MKjdWVCCoduq6orYIDRYU
# DATA umobLupD9tmDrjvq5UOtGnrJz9ljAuYnHIlizyEVRMHGNZm6cn1pF1v+TRFxRkzhjbyMyvME6PvNNv0XuXa9fqG6YfuFHuARqGB6
# DATA GaN33JZkVXzBrSdpSXPoSEGBQTSlp3H9co5yiZ1C7e29tM5brR3VyrQztyzoghXaQ/lEf6qhA4ELbLD+UtHshGJ3Yv84b5cKNDhF
# DATA JjkDRrtTUN/VPX25f3J6cHykBubKHjX2iT7G1Se9SiExjmao3wrMCi0Xc0adZc19kAnnYoLvDnqMEfcYVmi7ie2nikTwZm2qtKHO
# DATA MzlVQNcssEM4RIamrIqz6t81psjhJIiR9Xssmdj2rnZFYkKN8UZuq07zbsnttaauW/NYFxoWfLwtrXSgmbjYetsOb7+7VwA5rq/K
# DATA 3Z218crWbQ84ySq9gyFGda8Tsp/pYqepL3VXPE/KIa+4ANT6P9LFb7kLdM/a22/ZJHxq2zKArGf3s46K8xrBqW6EpNZqi7C/QGTH
# DATA gNkiSzHlszG8SnwLa/iTIm/L2FSdazQ9wvylG9m4zNG8bKCy7nijOPM3b+p1jnSZNmvqAD1SBJqTauriJN0vm8D3XP0lmhLYx52O
# DATA nO5TBq7pBhBnrbv3UGGclRPgpnFRSGdt/cVHo+Eynsbqshsvd+vqqs9BH6S+192gyk+6ngZ1BlCf+7MPAxacAeQSXC9BxYrn11xo
# DATA KwowIySygK75UinOp8SRDHbprVx1Q/Uwc71JkhLusKe+5DDQFQwAL+i6sFQjKqK5MDlMhkRqBeWL8mtdtn2C99ePE31vPSnEmGsU
# DATA EIehcmAqCQkpEz9jWH6UvNkp1cTA28QoSDLfsTZQZT1l/Y7OHF1z3MAp8shhQopvP+Y97cRpt932uqmp9q+23L2lE9JMn71XPRQX
# DATA 7RDaFNJEuyfGD4U3NdOTGmWmKafRW/pW29//ycEpbAn5BiJ8/8XLs6/v7imxsvLk+/7ulO5asoLfeH3TbDkcJ9kVbYMMZb3ZA+p+
# DATA 0askK+huNk9DsFLwMD6VD1nAlomXwBT4Sj9fBZdUYgcWf5A0vaLZ/y7M6H6GBJSijrsX8Cauh0K4L7og+l+XVRXWx8DJazpcXyDB
# DATA aZZHk3kit1eYe1Q+sjmJ9btCrn4T6dmpLGO2/6NxLj4U5d0D0kAWKpl2BZVgODmyNp8s5rG1mWxfg6t6rPVkCJHQhndedzy4dpoS
# DATA vaDD9WBaVn4vhQfSmaI1u3QAWgdUTw1jBKWq1rseKBiQr2Fwb2PC0qNbS/D30c2Rpj4MHl6Q1eYPlDZQ1Qw0IqlaBCHQkCVZW7ru
# DATA gKjR4+JXGefWu44xv9KJXfCASxYorZeaSpqQZaDpqgesr/IXSyNmkFgtrjxcCINp83+RMwb51NvvPv+/0eg0eyv5/43uH/L/v4t/
# DATA GxsbJzFWqPKz5YwurIkjqzIy53BLLesAnQKYEBpB4xCVjdFybN9Ne0+6P6Xrf0CS/nIo+oz+5VZ/RJ+r553svzw+PTg7PjmgTHc+
# DATA kCQlYNDfcHkVzmtJ+mScLhZg0j8xF9jqMjErP+WvbVrfx2plGae/gsf5vscpaGBFUOUfFNziwp1xmZv756oq4az+kh+Gfoee7zy+
# DATA cZGQauHzarGYZdtPnlyCLrIcoldcD3eSm8SdM1kD5qO6YDjuvIMXu59j/cHcOQjxI22f1zf7weaIk38q3rP93WeHB0eYA08xXBVo
# DATA maVZQtWU9K0JJvuv9Mcl51q5lWiwuexa8qX/uETBX1UIPd9qLs22dTMFBuywYDzAktxl3lKYTp4uKONi9aYXXcLHuteIXkNw+X0r
# DATA nKDTtDEKhA+5YORBxDc15uMOCq9W9MF0QWqo1SPfXcBwPnATjnPjatkC5AQW4Sy4zEwF0U9Wnj8ja9o08VbvUbTeeOT1DOn8kgJf
# DATA 5lqJGnciF1latYdv0Ht6DlOQYm0j975BLvZo0xLVqLNZ0LlexJWCrOhrl8sbnC4c5Z63I8/A3PkoW9HqvHJhLygAni+2fHlJRd9k
# DATA pISd0nngrVnSQS7eDOaexbucP4VkBJoOaJaS1YQj0ZXB1qz8YJylTO1kgWbiEoPfkyCLs1qu193rFOzBIHuNPT+j4oPoueEO8OwZ
# DATA vQcd+T/FDGX+PcKO4/HI7ax4BQvnxgn0Lj7kaQH2LgqKa6kKltbGwdR6PAmThIsaijl0N+OVz5WK7Rkb69ifoqztNTeAFq590a2f
# DATA a+E5N18u3Ggav6SO8BDayx+jElwlMT1gVTiX24daL9/60KojnJrhOreS6183SUrXJilMF+MEZesSHNXVD3f8et6Re8alLZXLgJie
# DATA aKegaQQRJdGAcg/ae2TukiHHx46lNdTmy2n5XApaYpE+nN5FlVPAxKkbBrMFXgAt0+UfMVKiPjIoOxNQ91v1qgG84mShqBGzRQSt
# DATA KQ+n/fhEHKF6WBJYY3iGDqo4yvScx8kkWbi5mVaGeX5sAMlaQV4St42s+hD5PthGnDuqbt7j+7b4klEnNCvNODJrpnObxOOIj0Lh
# DATA bQTw5ja/zzFfGQtrEQ5YaimTPqHy9UJ6JVVnMeDCirqQuZMipZaaZdHK5XOX83RJ9yeomcEQ9pV/6kV9d7aMDaYj5j3mL5B5+7ZG
# DATA tHeHicUfU+cuOM6K6N7dCw/LVulFrvEpZXVfx/FMgMPLD4CZqn1Dv1m6TH4TIWab9RVcOChWxGkNadnWktCYuUcVyO9sveDEDe/L
# DATA 5Nb9MQN8MD/hpdxHYFVVV10gJ0nYR2jfFptfOU79VGXH7XRoDcv6S3zde6TtNHQU0kWqER7UY31qIlp+qWJdoK45OQKA67r9IORR
# DATA DmxNimoAQ5O6d5czU7pd0XHDAhm00vu4eLepSqcL4Jxhbu+5DM8akg7zoc1+H4vTeWpiTOLch+lySpam44mUBo7eW7CxzfCWFsyH
# DATA jfG+ORCE96CUN/NafCodY0dyikaOPlx1dMLpByv2ym+c39U/2tGbfruoJOeJlpmCImA8uHmi7fXCkT2xO2A3I+uP53PX2zuEdq/v
# DATA DUe6ZkABF3/wEvTv+1q8jeB9RNkmRiTYlonicYw27VPgKT4V4a0qdjgDIqTUQald7+p6K6s7n1AdXr00lZzOxkv6yY7feFyQ0tIj
# DATA TvXHorClLA+rKWZNZNZhuhzz9XnohB/fKsU2WaxbHO5vVNrDRQWQ3wrsd7Z3RpvKQgxPdfVgujVdMdgcpZQq38a1/sFFeG2T6EMK
# DATA +rLswbgmX8W0oyzXNe2R1VrleVkBtl5XNuQDvmwlqd2yuOISVne10ReS2f/rOYd1kYbf4xgP1H9p9hot1/9b73V6f6j/+l35f7+U
# DATA qKrOBxTOIRd5sdNVbH9UWMBCZwZ3n783V7flXvdv1X8JdthLMLnfrPEGW75fqddi15/gg86ktspZLvY67OTLUFiJ0XzvGmm69x9k
# DATA psSkq+X0NfneFsATx8FkGAXbzhEFy9qrYI2MfISWIVKKIPXnHjni5wUVMlTIm0NVi+AS+FEGto9SfuTyZpqPiZJZ6eyWlk8NnqjC
# DATA LHwZyKqiP4bFLXxP88dNdlKs78LKZpWrNTnJkCsC0AkC57FQHj+HOd6nTr77L+9+ybW9VSHvf4A/v33/8/d//e6fhTI33/3m3d/j
# DATA Ffbv/gkLgetKHgJ/Zh30y11BLZd/2mfqzDM5n/qIMvN3D86Aao3LDKj0OBYg/80DM6DEadJO3wbnJUrrvtj2AyLSAAmUSYPnxJ/N
# DATA RUKBLAVdwck3CS1nuMCgHJir+iwhKDnRUwtxq+lBswQdb0gz54wP955yHIV/JmeE4M7xYXLAlmDTp8HpQplkamdBp3O7Jd7okCys
# DATA hvLDg2cB3/1fCq9cz52w/pv3f0MkhZXc4ROWf3//N1QT/v1/gsf/SOXn/xle+hc+MlhQQF+IxQKRjiGgJQDMTd0pywQUTKJuGwkn
# DATA mE/gw92DMP8XLDz/GyTyd38PVIOw/IbL4mNZeqAUqzA91rt/988wlZ/D979dCy+RDEBYNZEFgv08B/dFcUaYXHc2sgJLb/Uod5tv
# DATA YRPfbYI9snyz+RY7vKsB565d/qyUS8eaKRfG6J4gltXz9luGUhf+u1CD8TClFSvGhA3o4jxaAnUyyXrIxoRzvvcxWZY2N4KFgGX4
# DATA 1bt/ef93Bbv4F6VK0bmrNXeuPxIdfyzRsBJfzZ4/EW+mpy/cZAfGh06NGe0v3v0jfPnl+7/28Q9+ADKD2d3Lsx5/7MWF2FQBwNvS
# DATA iisAqFjg2k7oo4qEffCsYUv9nU977dc0Ub4dgn+Guf/83b/A//3iEWtNrJgudyH+TbBxSqaSNcaixFRP2g8F0dK3zNPP/wd779oc
# DATA R3YdCPozfkWSmnBWsgsFgGSz1UUWNWgS3Y1pEuAAoLpbIFxTqEoQJRaqypVVBCEKEbJlr8dh7die3Q+zEzE769j9uhFSW7LaklqK
# DATA 2F9A/oX5JXte930zqwCyWzMeaTxNVObN+zj33HPOPc+rxn4BB2BF2Gex0hudDpGir9CRWAkOA33OkDmcjE7hStRWn7Rnk4GQU57C
# DATA O/qUWF+xdMLtFPSRwBCcywKyFyPExBF/LoT4R6/+Cf7++1dfJQDhX1D5kZ9TFRDExN+8+jL5qD/9eHboB3CX6ymtNXCMK2XkyuwM
# DATA DtRkn19TBgeVTO3atRuXOi+CDLiAH1UgiYiASiBR4Sqwp91pKPY5BX2Q5GVNX+KrkBmXrPpW2qm1gh9FVvlfiSH+XDaJa6pIDZQE
# DATA NorPCJyZhHoFephwr24ohZruvi16HfhGVGZNrRLOtI+/pQSuHDAs+FYL5KF9JQsd0NqV5ITCiSAusYYDZz9eXrtGL52oGJmIlkqo
# DATA AisJHvqdEkS8eBh77tCYWW+Kh66pMC96JHEIQsmmi6AqsQVZtKQ6VI3/EQooiDEg0zjXVoSXSnyqtqDr0EXrG2cFnIWBgee8OJD6
# DATA oPqzUSHkgqSBtBK3/i4UYYC+2mfGoRUsm0FzlOIQH7nkz4+t3GS0qjnuAI7UKWty5M6FekG9W9BNKJVGVv0fadZ/Bgv5WxQfQL4L
# DATA RU949AWQlR8TH/rSAwmKr/DV67+yjiI+dK5GRG902sX+0Vlb4mQl0ZiNM/3I1dpa1SJZTHY/Xl+GRjG6ZwneX8BOMmkHIp+WBS7z
# DATA BNNJE+THtxxmT9YL8rmYndROONZdV2a12n27jBeUY/GrL6KLh3XjXv17kit+k2ClLSSZ8OC3r/7ZkhuQRhWOnXPBgH4RzR2dSs2K
# DATA jA9ZJTqa94t257AYDWZTcUZPGw1yj6K3mOiyKInlVzy0plMIUFiAlSdAJRVYXACDCw0JkYAdAC8RP39H6P+TJArYX6TRdakVFAsN
# DATA jbztC2RiWH8MjtJfYwU0Pk4XGpxGRJ21F+OO9jl2ooilJki1TsKr0yrijPp6NAmxPPhYpW2I+iGUQx6IhtPRHOFWtXXMyTWZaHju
# DATA VOtQD1RgEkbfXQwa7QvJ4evZwcEFDh8RGC2nIDX8OTKHV/+IB82ioJrmfoU3GjqWSoQpvdAwgyPqWJZnwlqYKacd7KndUXRfS/q5
# DATA /PbKfeYvYNX/yAz29f8Cf385Z6dNSidrynYWDeVUad0KPPWrChGz1ZwWV1F3tfl7/J9wW/FOBtv6F6yZ4UN7CW5Da7NlKEvvaUKU
# DATA mTm67FNsyjX5F+29Ng/9VnJvABJbv2uMoKjBLsiFjscSJnvbOEP0nFZaphf1MIu6g8HolHWAPuDqCpT6tn+gfVLFdXXt4Nyx5au5
# DATA mxOpHxHCkbeCXBRk5AXcmagq4z/Safslnq6yo6cENfSEaDkjLwX78tIXodmdYt0RPkFKGBX63XYhEjodGvVUnaHz+LYWned5r8bK
# DATA fXdHr169eg9nRHsD53zWGRCl78k9Rbzkh8q2MT3uoMZCotvYcdFQVzSeuDxBJ5+SWq8mH1EoC9DxV04K5ale1DIkS9EPK3K9GKki
# DATA eP0HqUK7TyHY32nZqZEqpQ6VpYt+kJ+HETiZgH/7DZUMph6pfer+iWqhokYSjtwCCqoygeUiCaJKWVGpfwiaiawdR1uBK8WE/ZjT
# DATA YsSNijRPfuF4d0ST9zsVqSmRWGlGzf3mdVIS1NLDweiQCyHw1afEA4YZ5IJppzxIXJRxtuYxTldWCZJjSadLcQETkVaJcZo1yIML
# DATA i2q/FzHNF1j4/u4vQZiBsVvqGHl2a65cRLkccpGjOEdAuYBw8s1W8GbfGyeKVmke6aSQApO1ipyxzfHDS4nPvs3w2mnnabXPkDaI
# DATA Ltaf0bGnv49a5K66raql8oNbbFmk6ly0sfINvWwZdBXwy9+ztjmCJJbGmTfJ9T/gLti0HfVLVmpea8s4/x+GDutnQT12mRUeFT2p
# DATA Zjw5il9CPVCqx4uxs0OflZFI1PoV3fk12uW3jQ7KIdcdTynLfcAp9WQEbjG3Tx8y6vSGzMVTI9KHiF2aIgW81++baUBpzyKKs5Nk
# DATA f9g4nGHWlpLui7y0H3VT8yGjr7AKMEHXsXr2KoVN3U5oyN6hJQlFhL3SmHSiwpkyomBWJPo+m+O9y8xo96yAG83GC7jfrV3S59Cp
# DATA ZvT78P9bW715Y82v/7568+bqH/z/viH/v71JZ1jwoYQLLdfAAkaG8T+FxDigNiGfwA3WBHsDnULJeTSbclvKKwJN0Ge8MygWL/3W
# DATA HY3P3ryoW/8pTF7/mnami0eSq1JvkwGK3Jx5xn2GbsxomaX5yDNaUWLakZqljn/NhvS3W0IODzLXZRkCo5xiYBUedrpFt0mXBrKW
# DATA yQYjaWOAVKulcsk2a1VetTMkPfSHXttAABiv3ZZo8J8ADVCxCsC9cXdAluyi8ip5qMkDy7yGDhqdyHrS63eeDkcgWHdZ5wGyM6Wd
# DATA mY6S4nh0qhGFiBwhCkmzM5kJB5ARxojtGz5myxO9qiejMWOnE5MoCRwJhFzjy77LqCI4rvqBv2kZ988GVxrSLyuzzPnQWESrgN4i
# DATA fybeI/+Mhjy31IlaGVdDmFu8J5zB/wOXhX9GDVswEJkA0U3FdWuLlvVR5YRUuiMTs+zOR4MJjxhllGwHeozrbzbrSvuYsY+iWwXr
# DATA s7/y3S7gOvbqd65zBc5Zp4qFG9i03aEEFrbXsBwIXZfPRjJTvK+NyFkz7sP1xMQ2SJ5jC0DsmgEfU0rzzrSx2958uH1/o8aZjqdt
# DATA fGd8ZrHhHyerI2CL5anp0alNvgbSgjfvEd1tc/i1CMb8Z7ql/hTgCFdSvnf+inxsfos6pN+hfRm3Ba6hvwbIBnfy37z+Mdvf8fb9
# DATA S/ZDJIP9r1//h9RNBNkWWMtVVaDtOFmk+ChtGnzEdKAcC9JMOP1zSnpV+Zn8EMGztkYFGp/DXQvVugINeEBXTE43oZ7Cb78ISHxe
# DATA TaNLBYAWXTgCfZkUyXXDKcaDewmyZ6hTsVxlc3hC2t6atI+nwpaqAogjRyNUqyuiUwiJC+RHGshVIAo+7T7Y+sTFJ6071U12Nj4K
# DATA m+i39zd3Kt7ubt/z+i/VuC5OIBHtiCr9FJHuVzZKso3cQsq4I2HF/Jh62Y/4VL33Hhs4Sg/PBRb2D4DvrNz5GS3pF8nrv2Cihi65
# DATA 1QuC40Te3/8k/rsKEPgRUDqyN6MC6VfowQuP2OWtZg1waxUECG+ULxOs36GdPDrj8eCs7VI7/gfjsugi77BTdUmhJs2SuiEkR4xQ
# DATA hzQq2NLA7ff5HB/U8fl2e+f+9taDz+Gs0i9Ar417e9s7+sHW9ofbDx5sfyrJVO1LqJwPaHZEp8OM6VgZa86Zt446aSL1pIREHNQT
# DATA 9YSpw4GD4SFBVhYv3ZGQJKsjJkrxMlMXpblfspcgufr8WtwNECuQAIuvE5Jebm7JEI5bLe1oXHsR0LsYVBHknJvPvDXLVQDgDA40
# DATA Fnv0+/BYiuZVhM67A5AunZElhkdfKcRf0dJ8oEDb7vfsJO5BdEGoV7OwiQ2LXA6YVS95T4aRvh1ImmhvHKMzJHcub4clh4akZ1aW
# DATA 1hXS97EVoa6kdTZPVDXNuKSSiaZwk5LrT4JFFpgOuiZrwAS0EZ8RR6KLroIdq5zZChP2ZgUTjk3LWslS0DW8CvqGZ3bnzmaqM+ep
# DATA TheQaP4jUMifkQRIroNqbPxcCYwhlmS2fGduHP4aCc5mkgbSYofFaBoETQBDHUKELRipZkOV67WXagqUexFIbEzRPxeR50AoIyrx
# DATA FVsjEmBMaEP4NTtQG7MJcRVy3f9HcjAkX0ISvSmWJBSZ6zzDOjrDyl8pZmlmuYue7KeoL9iVh9otVXIut4/hWqhucTqeFkmFy3Us
# DATA T21pDLDPAhmY3tFDuGdj3gu5d/NHZEVrrnANGn7CQUfKkx4vPu5NETpo4BTJ/ghg5ylWjCvfzAAKykqNv8dwWT4dTXr6N9wk5u/c
# DATA 35l4ij+zlSeuqYsYx1e4oyAO/Dl7wDOD+BFxhN8ktJEgiEjcEorqr/+KTE7/XH4B1UnGjMqiVsO5U6ye2qa6LA9xAf/601mOmV7x
# DATA z6NJ5+mJKaPiJBcq2wrJV6TypEED8UpRuWIoQLKdD5/XUCUrxbvtBDXP8jN5qruORaV1pjB5jEybpH9S+04zf4E7sp88mR68k30H
# DATA 8cCE2kCPEj2Dr6+1Gtf+VWqTUSyXnaOSuya9cpYglKIaDz26ii84YR0WCdDtOWQ0aTdx+khDWhoVVWdHg87TokVdVtgTpH/8R1VC
# DATA VoWQqbrKO+EA8spJtQufC8DHk9GLM1Z/8zycQ1pPnvWHvVba7fR6Z6nRu2jY1r5z54pVVrSxfJC5wOXuGL617wRtxcKJukb0aCJ5
# DATA VGRNTUNqfgH34WhI2dLUh0tuNiyUIGZDsw3D2D7I8mQLNPA3bacwNSv1Fzm2Y893rYJDbk4tQRmEGoc+Pu0PHZ93degEQxAoJ9mf
# DATA 1J4U1yj7/YTMt0+Kd7La/p/cBlyt3c6C1JGWNwSvR4oZ0j9wlmgDGHT86Drl3OO/bxwwxsUsSCCKETdctRxWh3ZCFr+2OeGhlSkG
# DATA kySgTwXnewgTBrI9nivdMQn4lpNR0Tp1MheYDN3m0pcpR6JyJ/hI/lY9vVQ9hdVw3OAqzO9xxEFW9kz4+4jDyZD4uwCUu6Dz9pL0
# DATA aNSVG+tNM39He1g0CGlwgCxZ9h+ee5dbgqPK50bV2kPcsasLFo42UTB1Puf5B2QqeLtEDvFzEiB+gbICCQlf0TXz5/zkC5Qmfke+
# DATA Cl+ARPG38PQ3xHQmOcZI5ExBbtuXGLrI4CWGQzVIoaTfvP6btDwZnS63iQl16omllgnkNGZJWjFslHBIAFtGn6SPJDwWCRM717WF
# DATA gpLlQX2fUDlKrEzr42h6dpf7MNYBZU/VmqygshjVAldl5mkIGj4oQIV/lZ9/iS06YY2Xp5jVeo/33nuvfABKxH5u7wjMXlXW7PVV
# DATA BIjeD6EeTRvWkV1bikNF3xOFiamBhs8p7Rjax0mQrJtqHKYQ3kx8IKkFS834oYT1UuLQKpkyTFGm+9znv5y0rvsG10jbayaENwL6
# DATA QGk9vLRiwlQ4rxgBmTkYp930ZBcl+SiTCAk//cloSDdihijcG6ZcjbuISEQlYQ4CJxTw4HMN+H0lwOOWkC+YpXtRxE4uM8okZM/I
# DATA B796kVpuBbSVpOUMtpXngvIaTsVU5TlwQ1wWk/Kso43JOXj6ovukcSNVG6iROqFGrveuzZEvv5XsHefAcYtporAOT1NnNj0eTfpw
# DATA 6vrPcwk8HOanOKnbIs5yNSG2e40xIet0NAprbhwp81R/WDYF0qRM+k8p/2rLPV60IZYWXQf28b7XLbrme4FE1o+Mlyaxv7x2wAlT
# DATA lRBcJlCz4KmlaBhRTTUqKTvOG1E6Y90FTE8vYZgm79u5m5jQbH85itrkz52OfLPvtD8gp3TsVh1StAnQrJCgS/5A/dCtg25lH03l
# DATA IHGSPWCY3wesX6YgVKMhkcckAEqqQHkEh8MLJjWdmBNUF/d260zhcEdpXYptqVkqioO+XngcBei8GLrTy0JwjUnLMQzTxDLLSd31
# DATA NxJjcg2bqrWKv1l6LTWu+CrZYB9kocl4NBBvMHoGG7BMdvCZuBc6iTlt3Yvyio9kPdyXAuFKLVFPrlm6FlSN97tkfJb8KO57ctzd
# DATA VWSSGhx4YxLpDMmv7QDOa7Xp7YFWGVE2PO3eX0HFVWo3pcRUrkwYnUwbZulj8FMrnYAaZ195/B6ORoOanStO/uZF7055FzThkIJb
# DATA CtqIKiTUEPFuJmp4+qxJbhwgz+Rj/KPGaGTb8lRosrbmuR/wax/PJzKFpl6MWXAhKy7OLVkDJ4nEUARo/GlydSrqyrghaP2hLwZ6
# DATA 0gzx/uBkoQxg5JyFPxGSsCxjN85OBmk4v1pFB1T2sTF9gYeBjdC0bnKU9VtkQc3ZCg+HyDoCay2CU+sNcnRRCVX2SpvmKu/r6I7S
# DATA PsmBV6oHaE0nGdX+jUxFfveHlCTUfsTOasApJvlpZzCwb5laiWekF/Zkqqk3pibf2ZjC8+yuNGfAM4I8pMaVUJ1GcutUquArrcU1
# DATA 1P8n3Ld+hRby138ldp5fOPcqfWfSY+GtjPR20ApVeW5uBTTO8w0L4+D/xviUGDA7oj4ZRCNTp1pV5hOtgkeNKZJbJbkQ7R6MZr2j
# DATA QYfSNKZPu3iuswV9ZH7O2YtImYkJcnTWq9+SLexnyd6D3ZJFAf6PJj2tiRaTzgJWI6OBV5i2MEjMFxoimHK+mOYdMkygoN/rDODL
# DATA N4PAj9jBAlW4f4aXbryV++tX3iN6Sq7dAOe8C+8eKjdzPc8sbi/jReLqF1zgYuvD6/8Xoq7+qmp1X4Qq6Z++/kt/1aSyp7NvnWj8
# DATA WdN0Qm8t//AvthEYPeKCWjdv3hCe9mLSOYsOYhMfFi7t33OG2uTGMtq3zXDz9oLMmQby9AIDcV66AGCzS2fcpxFQeDHQqps1nZMh
# DATA 6cb87fuvbEp4/TfJ+qPNurNZmHZC8lD8NPkMeg5cF0zmCXFdkA0sjjsT1p7OsdaKs0bM8kqE2JFnIsYy7JUthtST1cqq+UrRUj5D
# DATA 9dsrcdtqbSRwQ01oYYGN2QhkZgFN8g1j+WQ0QGDUtMXKMUqZ1TPTknxVxjS1gNVbexBGQbnk+cob05kFALvTxxNKFL6fwtr3Vw8u
# DATA NpdgNBvKuFf3eZlhX7KTbLfD4yEtM9drEoDpMuMKmFQt0CJuvEEuWPbDLw4cYFRPSvOU+WfwP5l8L3GlbKXltpG8+geiqn9FPiY/
# DATA RfPgL6g5B8uxWVxZFTFf4Ff0KT8XrvRTefgrnUCHQeLJU/CQ9JX4krcpVVAwQlhLQ8MVSDTndXhyLNAuBNH/S7F1f26Dhj2wKFuO
# DATA cUlkK6hFig473WezseW/wA/YhUJO3LKTJnFORV/+XgpHq9rQ6JFlF5E2KlC6NZGEzn6OlKZVaQWIijVt8SUF0MET+C86OTL6N41c
# DATA XVJm/ZyKfKGopH/yZagJ11f4MT7GBKtN+IMld8qJxwuRafGP7NzK4Foh/brsKypi2aUQOCl52/Brn6tXc2vPkcIRerKAb7Ji29gL
# DATA 4T7vjGwJF8rrdk4X/aPYGq60vL694C+6muHLDwWGqWcWCPu0Lshu17wt+dERsCPUNLbE9cShoFfiVFCKTYT8lVb5Uk/aYWEKM9No
# DATA qTvb6UMlVrC0La6KBVDQa2FlR/O0LdBWzM2kVq+6C9/DZqz992wz+5LlQnQWUU2XBmUmOaOlcxVSEI6pyq68wDaEg8ts361Oecur
# DATA mScAcr8ijZdq7A2C6awS9aRtHaajSV4c11TQqZ593Zdn6hVWAX+vdEg3u1S1mSa13Iu1Ane8S1odIr+eduS1lVWIkgovPkPzJVpV
# DATA Ob1zf9go8qnUA6ilUkmCtXlu4guy6WP2Cfq4Ga/+Ti/5BPGzNPPMPtTCMfvwN7ooIPq5sGNMqodzWGhQfptwZOV5Z7Iy6B+aDLAr
# DATA wFTTxV2V/299udIMk1O3/oQ9UX/G4SE6Tl37nPoaC7ikg6TxX+zbGwsWv6DYdltm+UI5IcF//4OdMIpgrPRzL1NUxiCROexT+YZU
# DATA SvMxRzJnEk57N59ggUBoI/BvloKGWGGn18bK50oItxKroTJ50P9B3mtrdNkXJKje0Go7rLcYZi2EAFaZvxVFdQUhnTUH+LJ6YC83
# DATA gk7n1VOKoHfVGjETi4WbB1YVRvQftgDldBwCVC/dPS8l2Ay0y80IjndeGdIkn5AHOnMDAdt4amsMErjqIAj/O1X8kS6X5uU+d0j5
# DATA PmQD1YWK2IHdUrqAe4ATYLagL/h/8X0sKBbiL0kV+BW6bKorwK8qncblSN9mD4vfSu7Ln7BEz36BJbB2imu9ODOnYB793tdU9CDa
# DATA xf51TiziWAI03DIPndrKpyMCWSetenyPZJ89J6MScwmZrazUpobTUFEpjdj76a7MwEVxx1LykBZrEutbqH4/R3Upl5evxHdR+ugP
# DATA Zdgs8IPivHk0Sz4LF4q90a7ApEz+iYMrePtDFiA+pHH08vMfOTsn87K9t2DG1nGRWnJaOAOQhm/L7REiQFPjdYozIAHajWmx+/Il
# DATA kV4v7z1CBKXvkA94Ldh6BYjlCqHYen+ORbCeWFJL/+jCAlzJru3YblWSGsZzwFLJlv9XViV793dKWkmxk6FW4KtFWPeXkk3XTWvD
# DATA ur6fU5wf5kD/rdEvR1YeW7D/RgkB9LljyseWYqk1O+jhBvemDISWhOm9oH6C+4kXZBc62l7E7kpDe3ncS6f35kZYkuIFpekvcy9R
# DATA B9MWnGrshNpAC+ucm4p1obJM/OiTpONfA4WuucHU4tvm2lMs9UDmJpl2hgksl4ughL5NyzW/WqdwCZWC4/Jnj+h6JuqdcCrjBG5G
# DATA 6lslwagrHG2XSvhEWiBnYdk8d8AkWbCneqJtPu1pdyzRgBeIgfzPsUyiQJm2cFzfI/Sn3qXgNpIZiXoTUvT673VcAxoXnOZae/kF
# DATA sTJbYam0mL6bqlQHIsXplyRc/bkbIGU0P9r2RZhcbW7BL1SL3Y0HH+7ubaw/aH+8t/dot/1oe2dvESnwSFtdkpdVfZ0bxe8vJcO5
# DATA pfbVFtNfE+/+qSLNRNKpk2RXrQyYgR8m5SZaE8CjDUhz/4YFLxXaEMMtY/RfVLVmCIBLe2UUKyxh7sGqs6rUzCFdXCsjU/D9z/RA
# DATA tq88+6P1QgmXfF3i+h02Z1g8kPvYd6wgSMgdg4Ljm/oy/XBne2uvvbF1v31/++H65hZeMW3rkbXyR+tbGw9MM/XGCL1o3+BC6VZ8
# DATA Fjz0gMiuqhhkhXV1qy1EXkl6HMFj1WrRoTFFLC4+baRZXmktarpxYQYy/OMP2o8ef/Bg854ChRqIwgPC4CM3VWKVE+7+kL21NFz2
# DATA XVUnKXiGpIglgf+08zxfjqR+0368Szo5VgRXI4hj2cSieCMNVak5m621OJ+CzQtbtuXYs123tCV5IaJZycWDJWi6xEQ1qSapS24G
# DATA zwhViQ4FBHxciwxXt8iPM7PwFuBcE0rvAhcWXtWAo9Nh3nMGjDkz2jcR94t6HAmzuqOfPsgsNJsT43xpAhE73gdLl6AB3+QhfBmh
# DATA Fc0KSnHubrWgWUCgHqosS6UbH2+NLvElZ5v2jg18JluuFX/dXHrzMeZv1NfBN1wBQI9fNklxeBRT58E+WVTpV0aoxN/H/DKl1VJw
# DATA /VfEkp3L1QwoRkCCEazA9PvaQ8MixV5+T2ZQVmyC9Hmuq3MC/vXaFsXXng9lJ5TFFv0F98N29VZim09ZAa4vkNwGJ0g+fdVCUWc2
# DATA HaV+YMCbWxjtfkt9FO1iLrIs01DbpD0/RepYrW0Rf0XS+pY6YcnALTXjS7u+Ba6NX7gl835xu6QOgw6b8y5PqXEnUNhKUmqL/mtZ
# DATA +lqO4QQYgTjd8j8k26IFsOXbA8N81vkEq78DTRUkb9UcemcfhmwO2mryUDnMroVXRSutS5hjKZU1hCQz/grOqSp1DbO7ecSFH8UQ
# DATA F84QsPCe6rIVDEKezaS2aclEPU8xGrp6DXbgOlG3MqAQNfQBEyPVmdehmiM7IFy7Jp96ZIsgYTut2YEJtRQrL3aP0bA6zk/wTI0n
# DATA /edA4OhnVupBH7HiwV+OS/bCvm2+8x073LTL0qbE8pPwJ2HKDt2RBHzq31Vxn7ol2/A7RpNXIg5IO1IpUrqH6ZmMXcqvMw7GIp9m
# DATA T0nJ4b5tvST3Yio5JCs+uaSMMK+jy4kLZdCL3TPLBAF7Gw9M6L7MsjrYwXzpX0cXWOuV1gLzj0Sk86jGh5QfuOplGdXLsxIJVH9G
# DATA 2gnP28UaQv3IluI1AuIyN3fsSt1qTpcTu+cqMJVBPSacz9+MStH9W8kDyh3BSVNnhRS255xBaZGMZ4ewouTxzoOEM/NxvR5JAcGZ
# DATA kADCk7woGovpfDi0BwtJTvIB14EZCgkQ5GWPwNL4VvlsTmKq0iobZaYM6dbLoz3sjYG32PTRxgjVF1lSlYli4+HW+qfr391os/YJ
# DATA QMf+yzGtDm2LGiRzcu8AZVhwRWWoLiuidEX67ws7s8mX1f5sYaMDzwK00JGKdIOX0hhIm25OJQVDn6L69YSRbzCaXTCvWCypmGZ5
# DATA utOS/GJRAqs/CulPnJabDw5Cfu31RowE3f10ggeJBTQT+xZW76AYWBOzW1Aak+O8PzGR1SIUc6qOF1NJiQOc+0zogAne1v2gZY/d
# DATA jNHiph8v61y7Tngi1YHm6MQsBme11NMJ0AQTuus57dnF2Tju1otPtoPt7TjluaG5XPZB4q+cuehFpnQVkXx3+LcTKRhrpjODcREJ
# DATA ycqdF4IfCvxOUsoFdlV4p71Wck9Xu8nRDlopxxVZ4cxtTkmItb/L/OQJ8Uhf35CtbJQ6TJ1F/rg1lCRZpb+xdHSZm2FHLMckeBNA
# DATA JM9wWJQrPke9ANFI+hZxthcwqPEWLm8PYtWsihhZFoQLYsPR73yso7a7+TIc0kluB3j38nGhfxzO+oOexMXD9YLUKugBUZH06Fpt
# DATA P13uSSpKARN7/XKX5G5HOtBrXHbLzdjrASjgtmXQikpvzMQ7vbOqgGxV0Fu8uZVDfY1U680wB6pJWd+AadT2MXd8/iLvzqadwwHF
# DATA 1W+m0fTx6GLI+QMIs/RIjTFgXkaFpNU+kN5/eczacCJQOBmkElhuiAIY6pQefzSbtm6srooCmcthWBPc1X9uuHUvLuKUZLulsFOS
# DATA Hf2avPoVGzOXVWTa6x9Hvd5M7OyXKu0Q56YWf7p/IjULet79Gg4i5cany5zQJZD2kGzZyaAleqM8uSPTJI6tOOBbMh6JQc5wxj7z
# DATA 3jJ2y/dlCb3Iovl1pT9Vpd6EDayj8OF+FsGmSLSBydu6MJNc0IJhMz4rDl0CSsg//83Z4OVY2+SEURzYjE2IUtcmYlOFQY/KYtE6
# DATA fE7xAa+IA/KcFMTy3YpO70GllYoGg1yV4Y2k8re5quKG0oV0mjnaFysTjpvyJbgwaG91YzTnDiJ5smQZksjI5PctItlRuN/GbEhe
# DATA eif9Aq9N7dEzr7vQjcoVHribupUNSxJgeZMwibHqan4nnLaZa05FMltbB8d2F8xMrmsz1bkSiBu+Zc53yz3REfGIfQZYHBKyD1jY
# DATA JiXt4oQlGJVWjOxozpBWzItz0pSHZgl7k/HYqyzTyrZ5dCAqBDjyFEWS0yl0h7BTlMsCLJWnZHt4lp/ZiZ8vSItNNmEr3k3DcZGU
# DATA DRJDqdTyKnTil+RihFzn3zuq+a//tJqLfJBOTg6onbbOzS4nDapVmWqAKy2fLCzq2R6UIHFSm1Po6k/mJTdvJHYdduXdJb5iWHxC
# DATA +6o6ZpFLHxhH9roIbXGTbdMUxNpG+kC2IXmE1C+4JgaGBips2+NOX7HIwPpCbM48rHOKNG7spHyaZ0Hw9D0s0Zm6PiUlzMq33dQs
# DATA E5mKKyj5YSgSrThM9n2LBMjp3vW/wb4xtSxS0VTs/VPRML9UIG96O1BPbBhIQBFxeOtx1rCiN+ALgKndEjMD2y3Og5vE4oddVXnl
# DATA u7vOaheBsoOs1iD63h9limpWJFPVtZRn6pE4DCErufao7IxX1IU6TgBCsSkq/olYpIQ/mlok7xz3FIRTZ3NAY+QvNuzZclfdNfBf
# DATA tKs360NLo24/gdbG9RV3xM0DSWFqi4PlQ/sULdaSu/fkzGDFFYvgVygH8/8Hvkopi9uTfJAD4fWYVWxxSuuijJCODO8m5Gq6jD46
# DATA 3cxP4nUeTaoo2k99REMy0yxLhSg6zlg2kdJEluxBbH3opBVxP9Pm9/LciNyTv1Kt8PIA67eLdss14EiBbs+zxGJZBhvdC3lOyI9L
# DATA gMr99M2Apfp6a+Caf86qxO2yJIoLaiMj8oWO/GgpD+Zm9LYsCRgx0oxuwOpO7KjfqAgVGRFI/0vd2X/YhXqxzLHSD6/k0+4KtVox
# DATA ESPUptPrjKeS8tKLJYnfDxfUNpSWZ3OUobpGm1TZoB81iz3ZwfxadhLpKntbcGT1gqtswGbT1EnlHbmBBvsdaoLSbF6KCaUrCgLe
# DATA Fmcbi+qWAoZmpCIt7fkkNyoXxUQey6t+Qc1V0FN70DkbzShmy+HkIa9Z8EAG/KaUtUcvJLgtS4tthYjlH8D3G/QnkGLryuqoKt2b
# DATA rK6qpGn5QmWV3jDLni7nV5bTxhy9ZjRPrbchsRSdXuYbnRknSJ6VLeRS9HbyUpFe0JsZ3E0eqkvJIo6Z7GtYl2Q+Dztj+w4yLw1o
# DATA posbcq1rUuwzOWkuog+S66LetgPPJzKmL3L0qM0QpTsgaBI1NpOxL3xZhfLbsLgrmsWpSP7oVJzSJF6fqm5VfI28pVY1ISeoxuUO
# DATA 8KCWrnTG/RXM973C2WhTtoXjGIwXKypv1hiznLBfu1U/uEHGrja/rXnviO99DBAfwLuXKrd1L+/0JCk7gfZkBIAYDfvdGirM165z
# DATA hqLTY0xGHjS4oz9vlld853qXNCUu6EdeWsry8y6VvgR2BZCLFVi3ojP9nXGFN+3fUCJsW7sWOBsAgOMfHY56Z24CajVT0oTVsB6t
# DATA lKVFaJWnPPfKBWC/Vk6MyFvGPTUaHt6q1vumpWBtv3gwguOzjg5GaNipU1xwRYp01r0YNQ1p21BJRpatn+pCUuw8rMrh/hhL7P6W
# DATA k7tgCPfvKGbyF6iJiwj23h4ID7LrYjfQDlelJuIk+ZwQBETfSR4WXiPXKmCM0CrBMlppkTx+vHm/4cuFUn2Y/K2ADvH4XQn9ubl6
# DATA M6siC4sjX3zRte1dWmbdAnndBQUswy6EbWzChQlloSNZDPJ8XLsujDKuOuVgTYln/a0Xks+R+0pZKrv5o1f/BH///auvxBSKqVY5
# DATA S0+sEnQYNPtrXYxF1Z9gs+UbmD+vWHLOfP36/24yDvzi9V9j6K9fLgZXl0Z0tCGnK5e7tDX2GxO8+sUY02LUOpOnhSlyh7+QvkrJ
# DATA 85bSUaee6pk+a7A9iv50dL70BLWSJiQo0rGaZRqZuO6+ugsNNsfawwiyYBdo+FlmZm6ZrY01zOqGIUfZJXW5n0lBHBRa0d+N9cnT
# DATA GaLPI3pTs+TbVrvdG3Xb7cz6soGegR35pJbqmaXo4DBCv4/WvrIMacOQqtRgW++V6d5aDdWYPhrphHCxAeGmiPke65RsvPWIy2wC
# DATA pwcxrmebF+PfGknFma5TFrMeE2qrpwQS2LKWOk2/i8bOVHeOl8PlE56Z6bssqfQCfZFvSna7rI1kZJZmVb3BXV1dZFMsaEs4k/IF
# DATA fApb4dnvVKjX03y5T+K5ScmL2Jp6hgWxGji1B6PTQKHSBD0g9pNHLrWlf7B1UcscijEcufk3a95BQ5Kr0Bj5IZOMyhT1MmTOZNgB
# DATA j5t0nlJTRZLOy3iJhacJD1JB7NQk7ZygffSHlToC9AnfMd01yG/eBPkhV0/5ZaLE5IHONmL/5hBn+m0n8w6LClARbA/2WTmp4zA0
# DATA RT5skmGTEot82FUZWKV11B1OBw4Lc2zCHr0trcRNGiNyAeOidLUUODZMJZOi3Pd2Ntb3VAnunfuf7vjluOtcDMwMw3eDonHUowHs
# DATA utDpaUpXAxzBFYBoNY0jfFHD/9TlyYPte5+0Nz5zxU6XW0bCQRlLSMLvzU7GhU345yKNUlHUk3xYoCd2p+j2+y3xp0Rz1HDaup4h
# DATA A4KNbZPrXLtN+NpuI76126nxQy36T4ezE9pw/LMzaOxufrS3sfOwnpjfHz9+ZHtp8XP+p8Yd6CqU19pwzSfXvv60pi4njqDDHNGW
# DATA S2q2OKpl1E/yMxZFI1I5i1+7Z0CFTzZe9KeWvdZLBZhzZzoPzT1xYCc8l5E8MS5TYXOv/sGIqvoyouXWwGUi6r43x2WPElPZiVAk
# DATA LQyGUf7u1ZeUZfKP/vC/C/7vpDP5wSHQjfHZ1zfGKvzv1s2b9C/8z/v3xo2b791Sz+T5e+/duvVHyeo3AYAZugvDkP+T7v+3rqzM
# DATA isnKYX+4kg+fJ+Mz4KPDG0tXr17dyTs9OO+EHnBHx7RAlOaDnLnp5l4k0+PJaPb0OBZABe0b0MuS8Dglx6vfaFdCKoMUqzdVT+Hq
# DATA Tvdn+QnXuGO4cKufyAXU36NiiZxN8CIGTRQrRUlbNZnowYDKqj9xTPW3fZ33njlzdTV1+ums3+M5CMFUc6CLJVB5uC0DY+kOYEGJ
# DATA tqfy7VdfLfV1BxYt93BdBlwMISA1nIyxsFK/By/smkfsekICgIQYGWf1Jdu9s7qeOcXVAh8qpr3+sNEvOtPpWS10kHNXkD5kJ9DE
# DATA Cm6Cbid9dFFnWXo0pPJuHc5XfqK+byauJCxTkq1vyL81XjbxKF45c5r+cDybqpcavFujnZxV5L5aFRUr6p1oV2VpHIvCb9rSvIb3
# DATA FbqpgdQyRnMHCpEnxVMAPxwHQPk6FneEMebCBwfW/cMfaLrOe7fx4NBxOeJQI9JvYXiXWcz6uG9m2G73h/1puy0zY+Xs6BkgQupk
# DATA bTHKZr4u61g7nKvj3C313ZWD5EvWeuskCudarWaC89D25pa8dwvec1V4/lNVhY96DHowegzPOgYGJG+OZlPrDAC8dd+q5zS+nlZL
# DATA pbggs4WZvV7o2vX3Gqvw/9ZwsVRBHNvgj2ZzLT1fZMY7+cloKrSuUDd6jk7gre0kXJp8d/fjZDob4srwMGCL1A4vGhw1aC/pL9pQ
# DATA 3kFd1X0F5XZ64X4leEiub58tfzianHYmvby3/GgyQm/DxGyn/Rb+wncGAucMO1PUZQEASbmAc3dCCxk7rAOK4rY5f/ax0ykqSF2C
# DATA inPxBMbyj0pqF+dzJ0qMCkZZcEEHzTGFe1phmyvix3Ttmg3HcyfTsN4MFxek7X66zsVefyBR8qhg/CCH6+uEaJr53K8p7TvakuGi
# DATA tBapfFTzD7T4+uLHRBcRLLwn1v2I3mYNaZvF13GPi5Av70k6ZRdQL5ZPT0+p5uayHpXzmZsRQ8g6pnrgITlQaESrCUZM1m5Y2Vvw
# DATA pH60sSfW1LVsARdZQJQQw3Ys7EH4oNWOUAcB2ML/aLLd0uTbSYcS2kDoymvhNV+tiSEom9jNeUYxt9q9a5K6cV0ZpCy7VJlZCnM/
# DATA S0dZcjfxv51nLfKJF4pwajZYgxguopOneYmHl7Blp7grzyTmP3whI5F2IGMJImrdqbIShnlY3exAGr+8npHG3bz+fj15d/U6/ucG
# DATA /ufmOTVTCHsnuR4f2jblAA1RH2Slux9Erc/bGELm5KjTH+S9JnGMRHnOmkVkduBaZCNqURtVPdlj5I1ZrCqA93uHCnwyzEljK4C5
# DATA jWZDdJg4gabd5NH27h5iBbka+hF9ODm43Z2MOb7IGGPCWu01iqQ/AkSfOgUd82I2wEPcmzbUjYXy8nld17EBPvsBjN6YTbsxVVZp
# DATA Z/1ixAWOubOGxPnX0u8h631ndbW5uupFG3BfjekP0BIRj9nSw0lb1St/04pOWM6XfNEpVIua37ph5pyZ+cpUYdLfs+yKw+f5BOTQ
# DATA Ap2Hiz+ddXoo042mHS7+iqlCOv0h2x20TzHe/BwWL7VdsRe2oCtx1Eo1IXeZCUB1NhhQcvraJN1fX/5eZ/kHq8vvt5cPXt6o37h1
# DATA Dt94Eb2l8imLvL1Rzsz6qD8l6b1n8vwnDAcPMSc5fEiRRlbN5/ZJZ0wCCt+JUEBZv7e3+d0NMjPAzQvuTug0lN7f3F3/4MHGfZLD
# DATA +idwn6THDzYfbu7x0/zFGG1J+HTjs0ebO/x0NGwfc/Uw04Wu52VgJ+4runiGmd1ciAyfDUenQ6UXSFRPS5yW4wSzM8I4PSqczpsu
# DATA rlnAjdvUgHOwrWZ1rwV+1p5OOkdH/a5qY2/ranKnxUPgH++vrr639v7719+9+d7N1fffX1O3FmpFM4g0mre6zSG5vCYyC8DdGd5g
# DATA C72J6Fz89Ixks8jK2oi907ZqxotIhyN+nmaN2XgMsrDJD6b60zeUre32zsYuUF/Yy/vrn+M/n25sfIL/Ptze2vsY//h8Y33HvqyU
# DATA bVQBo40m6KBNwydmWuwz1JngoaPsAQfBjJAL0EC26Vav3szztu5HZfOnz5LDvDvC1AS6oX0MJDU7Y9w+QnJfoeTBgY2t5jFNSGO3
# DATA MVD4g29vtT/efnAf+z8rEnUGbpPV7zkfV+RrPdFq6xscpkXPTw0dMQSKLeqaRnFNVtxtO6/I9/LJCBhoZ1gkGCNLB1YSi9ikopFs
# DATA vDjuzArymu92uezKCfxOeIBEDnjDueAiMt9t+YPqAwfQXPN9ZwTOhFOGwijycR6PqqKN0Y0qnLZ52GU+Z879SaHIFRtHPH8zf8t2
# DATA FGwZ6NipwZvbJo1OcjSbzmirhmiTKxJyujV6Jft6HUNVY8HDaVfg0OMCvZS4aBMINMkPYHNvg7w8hWs9T/Gkc5bAqEPmBZ0BZYBI
# DATA ijEK/Ip2dJ6SK+qSw4pfGrbVFE9pheKqxL2m7et4gTVyBp8HfpVy3RlDg+SxssZcB2K3vHZ9+cba3vUbzXffh//7XpBQI5WZPsDd
# DATA /ABjRmE8IeHOu11FOJoasOgxQSxsE+njsDPYRb5OiZFQXKWqmejUVSN+n2VByq/UMuOh/7VeCZBCydKZxjgXa5977c40DcS0ffV2
# DATA nRNK+7CzvrVq+fUpgYoZQZ6ldrWgmUVMW+geX5NWWbIMe/p8gOGgBLXR99lDoDju9EanGC5aWMsw3VyEfI9Rs9MdDZrWWRCRi7Su
# DATA kp6Itc+WM4P6DqQuKi5UVwHHGIRZM7NmLwf6+Rg2DvVONWspStNnFvhIPaGW9lK95kVhmropJtTcFOsTePrBLN59QSm8pfW+6oV9
# DATA /niVmV85JBJmWa3R1nMzakhX5WjV5jNQc0dQM3VPA19DMjebOc7x2yTbwG2fW+CvG9cXmfMjNVetj3VEVVtMlWge+JNE1UkupRhd
# DATA 0ilHiZeIpygwFQRbFZ/Z1igJUdjW7Nr1gyyp30mDU67VNrKs5QTVhveKeGQNyt1pqVNVTkD4c3957cDHk8prw9qt+q2beG+A4bJF
# DATA NsYOumY1rtL3dZLiGM1EiBGsMx7kTzvds4inrAAw3J6UuiC8o0jR2WF4fatrzqb966hal9zE0DYz7OU9Wc23knt6axIQigBZpqSi
# DATA VF5rSf4c1nB6nHP/J6S5IQ7cwYxY6BKFEoxcyOn+yJSonw96JGU6VzZzcEKy4lIOoqZqtYZf1mMMrIxzHWiiKPm4eVYOSZI3Ci5s
# DATA RVBohj6XKNWot5Qc3L9vE/Dp0qozXUfZ9zpVkblicyjdr90kMNuZvgE4/adDYkcvC4AsY4Kr2iicWqQF+7BQ/jJ9eKJMnFKVntsI
# DATA hRzPzDD60QERLTUtE4SkyE8bB611xn3n6q3IJDxXWt0aaZ8wyhCjLcjMvHJ4tqxwh2IzHJqAIpkOGusc5WgYM2YCO+uLMX3aDvna
# DATA Smor5K38GLwU2BbAwTbzGF6HVVz3EI+WircpSM9M8iLad8iygyW42ZaBsDQ8enR0VOSWmny1nqyxF4Tbqco2NhdW3+EeW0pzyD8p
# DATA u9Ifk3Cn33D3LmMjGTeeAYhecQrR/ZR+uVUanReE3PRFGBCBDY0Kh1L0YM2LxagqgV+cD1ROVrjMkSGadug2awPVw05CqQwTuHf3
# DATA R73UiydEF2PJxbovszkI41NDlVPGCeR8M1H5vO/P2FiSiyjGQ1NIY0FJ3XAOum6kF4yZD9GXtBabR3abYaHuLvgj8yupUguKp6Yt
# DATA ced8CELxM58VOgDBaVrd3I31UqZOUS6Qatm8R4bzW/1eCaYX73SDupA7KCq9czROiU6DXPqdfOPi37TMI6tcBi9lcU11WgVxmzyH
# DATA c4diUBOVJG429Bz7KUiPfUJn0/FsWlbPssyezN4wesqkDcA9OERbMvRzOEJvGuwtLSlU7gwOdG00eK4Mf7qtJNfgnMmFpPcjh2+V
# DATA xaue+Jk3+kfW9/aiyNF4eFaz3gIvwP6zRVSqsC64wSdoJzjDi4wDABVBVzS6xzChmkVkrakJOrXQV4LXz0/a2tvBlnytZg5HQvu7
# DATA 5W7DWXfvPd7da68/2mzvbX+ysYXEdUcVbiUfKDYPJ7ogo1IRt5yuHq7vfO+D9a32492Nna31h6R+UTrTTg+EJ+hBu/RYxSi1GB/v
# DATA 7tH67u6n2zv37e7UJzgnCzjaqUB+apaBEprmGTSXFWqqj4WoJ9Sf9p2uqUc7F6s88VeUCTCOvc0dMV+gq39BQcRGARZlXH0RJZb5
# DATA E8zrYdjzftr3JA37MoJoaOSfVks5ePMXberQCD7cfzZfDcyfc3tzo6Lzgv307Cq/hunDWl0xQd27LSSm+RHrbRf9H1hZ5upsqSxE
# DATA WNg3IqtiUzRGRSTnuHOGhtq6rdp1rS8R4MhDo+9UrtPqTgZ3C7yW+VZfDhVxd5dlPOtBXc3Jkv0PgmzSujNb/lI56NSlRTXSXWYL
# DATA 816LEhAoOQcaW/p7/aOjnHKe8Y3gNg06ApghLwGJ1+PG5GOvi9fLVOhYCOxTBXx4qP60Y2ua0eVaSbuVHdddhhuHqPy96wk6cJS6
# DATA flN3hFRmyt4B9wUKDGHIO1RPKpnnKO7OUOkelQ1FSDSDNT0vZdB2GmnDlvlEpDx7BBr9AU8IUalGa9PH3HOl1EO70pEICs3kpREy
# DATA zlE67PTO4CHcYCnAdLZ/VW3IVa72NFMpJrC50u1yrY4uiCf86ZzPUFEHbHtayPA8/ew8tadIyhvyChSywbVBoIumNvybQj6aJ3Nf
# DATA 82jYo0kOM3h6PNV2c5sjwn2dhedGskOWj8RsgxvF05uctUHo8QMy0vuwe/BcRwWyYZ7JYHh03Dh/HWFzBoQV18xOnek927WYjPnT
# DATA YzgkOLXvEKYn8AGyObIvnKHC2p/WPUTQQfl6MaDMmoxIH6iYF+0wqrAPSCkqG64eMBjpl6mNQ2kyZN/tixoRA7SBcpElIRMHt5UZ
# DATA O0IWy+m6SftYTWuNS20kpWP0UlfqbuVJUCXCAx9WQ5GDboSWubgZH+1bybrxTUL7Csi/gxGwW9ExJToxC3ugkyMxJi0ZdvuYE5uS
# DATA hieHIKD2Bmd8B2xEB3Lis98cxHEwq2uv4l7yuop5lR/le7Je1mZj7HMf8XuS4/kb63M+HRl4RIP7EdW1FcSUXw/XxEU2F5+66tqc
# DATA mcrOYy5z81m3uu0DGwK2opdNZEfxayfXVAz3SpikWoCc8YMouxRZOMIeLe4dYXCiDBUWx0OVcsPdj9evv3tr9/HDXfJr4TpfEgbR
# DATA KI478LI29tK8Hucvev2neDxJzZMQ8xhzkUj4/WSYsjmIJGDSx1s3t6eD0WEtvSakP8tcHsoUuSdcTMB0VVDo6gGyOpsz2o30c26m
# DATA 3NqcNvwQGxiu4+/FXEbXmZDOms1ftxML3KRXKmjoGTxG67uIXsKnQPLjYzrq0aFKo6Hol4pCD2OaSR5Ch9rUDwW/HWlukZ3oNyWj
# DATA uFephUZizcGiA9DVZRmvLiq4nTznAGgdAHtrDW7osUFISgvDw23fL6U7NJ1Zr8umA+LJMidni8V1x2ZyRmaC0ijw8AN1E1qWm1DV
# DATA 1yqqOxrQjZi2Rlpy9w6Ij95dXbXkBxWcbYDdTNb+24/+t3fRD5Dvm9qmGLnT6botElU7N7p1XtDpBe8iVmQquQ//m93trfuUi7r0
# DATA qsIE53I3Dv1UExmqYcFSJcmXqLdhL72GZeayCAAND9IwpjmFLloSDgXDZuWBtGv/EuJN/Toh33z853urN9+76cZ/rq2t3Xz3D/Gf
# DATA v9/4z+3TYTIagjA9pYxOvTx5OutMegnZK24nz/J8TFFOeMCAh1BKBfJLOTM+UM/hQGLzaCQo3fCkxpYVwilPOC2DjsuEozgcqR/9
# DATA sVTge/PI0ONB/sL8mE37A/1r2tGxnqbgjY4jzU/GSCqWlvbQxTBRNQ9RT8y57wha6dLO9vae0tRz5lTdbpnS6OncJNnS/Y0P1x8/
# DATA 2Gtvf7q1sdOWL9OV0XhqPkqXHm9tej0WRJR68m/ZAA2VBitbure9tbez/aD9aGcbMwm6vc2OTlfscneNnt8jbtFkhDPe3dzbuGwv
# DATA BQvs9x5sbmztXXoqgz6HBD5c/6yNHbQ/+HxvYxedIk2gjH6Jz0GEJhC29zY+I/im6f7jYX96sHTfkuaM0p9QX7RZtKdL63glbQ3z
# DATA 6elo8gzlg4Z4BPWwPMBEwXnpA3LMap2ALNMnA7a0W9qXYoMHS8gzW3BhxDp5Sxsv8u4uuh229JmU85hUIc4KzQpot0oru8QulTRN
# DATA 5FQtkHmW9jc5Ke7B0qcd5HUfnEUmBrBQW7rx4eZnCJ19A4kthATFOh48wcq1A6zUoR4BMz3EHX0ytIVizhfRYyDqFniCilaqtn79
# DATA 0SMcyRvoHu1skRoEkSkdpfsvzZfn7lwYH5K9e4/iE5F4XGnGZgszIWPku4aik1sNi6LKnJSp7BzhVuvi70j2kBA0pGbSRbczRh/W
# DATA Nsvc/LCiGCqPTv+1i3GpW4pgoBPdol1NNY1s9MdtpyXV++p3p7bdyYSU4M26/2KQU9qe1YTyp9OLftEmhOl2iqn7eEYFRekG5d/W
# DATA 7ISF64k060rI7+Yj7AfgN8yntqtR6phfUSjksTJdQRC2Fo2Z0IkOoOdMn2qh/I71dJ2T/oBcgfvjWxTFmDZTNvubzJ39cWqPeQQH
# DATA ge3yfZzbS6Lx58nLl0sJFcAW2RJ/0yUIpUZUUx2PRkruBJFyNEEfquW1VbiHoBX3jPBtPL0NX/W7J2P+NIfr0LKK/vr+DB6P4cYj
# DATA TZ7fqm50fq5mhL95Qv3+Ed39rw5GV2VEePqS4XCeFIgXyUta/bl535uMxnZ/Rxw7XLJG9bZ6ldAb/B8SFbVxXMCUQFubzAa5MsZZ
# DATA BiU8ROnwaMqxLxx+TB9w4rUcH9B+qNPporHqqcFbSYF/lJG/rNsidTuyPvSxeYcTPSi9XGfI3qtUTjeBvrk7lcinMyz4oojxIkdp
# DATA LydPiBCtnnC+4djE6QhKYXpU7hDI9O1OLWe5S/89ov+mQqis8bPwi4q2UpqpC5fF0/6wNzqtYQis/K29BdeJHvX0qmGW7I3cHYzQ
# DATA gZ+8BWFV9/IJiIZEMFCOxHjyRMhl0p3AdTqXMsoMlzfefmoa3UKuFvkGOHA5PLCoCoBta5SMTtFvj2XpPpqliS2jRhf4BNudFWcv
# DATA gPj1MfMbphdrGEINEkZnQl6qf/KkuGbOP/x48hL1MgQEuMACv0C9TuMhSJWbDza3NkoLD8ZAUxCwPaCnhBmSM3AuzETtYWFQzGnS
# DATA iqR5PIbLPB3ZhEt+CKDIxoK2dJUjgmkJ2VGnBR+MRJUZatjJPsuQvuZmLcPqAwn74lkUXy8W6CBTQXzdFgnvdnI06DwtFGu+DQTv
# DATA iRUIz/3CBud455j53IT5xLQ7Tnp0pfjXZjCmoHZfWXiImaBQMCCfvTmblSJqpN+m+MzzNH58ohtlDwpQutyIAiP8c+3dE56DIjZ2
# DATA KlYRUcQZCdPRaVcrcuiu8q6ypY2d/IiLu5MXleU/ddSr0+1tNOmQD5W6yTVOnuHtaYzK8RYNxd5SFJUKIlErbRAuLsdS0nqZ8o56
# DATA JkMe9u1lyMPReM0suum32u1JT5Ah4bTQgbymjUlHS2llBmfOCRwV7Asvxd/0d54pB5pJgUfTQhUxxAyKUg2N8otI7kSpId26xL3P
# DATA bCseK6vXTDlG9LnOvI7qNE3w1613373xbhUCKEcEvp1YfocwQ3SLost+4/S4D4Q0hWduEDE8KK3RyosOXOLUc0ab4LXETnhNyGsu
# DATA 8jXSsVoG/7RnsIYrlOQJbmg5/JrTnoIW/zhZHa1ev14Fn8dD9JZOHn/4aWLtl+rXjs7ggcJC7yf5tCO5SlQjnoZP/vFpY7e9ubuz
# DATA 8VFNfaXmSquxH5Ys2P8uXOMbrJOP+Nd93yWHW47WMiAjYx7eEblQow9udgpxwIsQ0IaDteteLceyPmoqTsw1UbthL/BNAZfUvMYA
# DATA IZkz3V9dfv/g5Vr93fMV4FZP0NrCfWWVFBghLjOhfO+z4YlAh225RYyQYrovfc69yFHmEtyjosriJ2OTj3eSVOaZ+bVhanCsOdtz
# DATA SnXKVXWj2J6Xf41J+xf4iszoBujxXD+mW6tMseHsi44l0Yy060LEF8ln7kwwnFzl6f8aVlC6irjjgIcQgpNvac/tnO6i79T1QPHq
# DATA XCeWUlySB2oNKornJ6PnuZPs4rIcSjLLNg0xqNCL0PTJP5hcAiiqFR9locESbfb8Dn9dV/7fxLjHMX5NX401mzb+B9zLImybKKiA
# DATA iT8LWdK/HA6sF+pwJc0r9H7Cnait9rSK4v/3xqT9d8S+7iL3ugD7jgNpHlO1DNvA4igfjhPo+cTn+Pd4mCeeYlmeOuz+EW2FGAdq
# DATA yCc7y0fryx82misH72SK8dcMA619p1k3v7LvZD5H9XeFZjkXRiFwKjmuj0mKOtBg+2sHXqohpE8sQpiPrrSEtuCdmynISWfMaZS4
# DATA m+sHKuC2jo5F9IV3+hdfzWE+GKFH+3QEExlNj8kjnhQnthc+0NyYIUForck6CFdx7ZsfIb8O47hW248wtgMLMiR+7VOxc83s0AKZ
# DATA msD7dDoiXjg8SzUrgv9mViJEstzYB3cu86VlCC+SVbglWOdwd4/TSsSkigf62hivXrezDo1ZcZmQ1xdIJ/Okq7D7ElDNlT7c8Gqy
# DATA stk3bH0uyBoenJLm0oVn5MEYjV4AufOLEiXR8+s7CErHdfErxAMLwrNIMllccl5wIw0yLlRHR6G7J25FoCwS2CDvDGfj9piKeXKS
# DATA R+XD6JxdfKdrUtulijiukRVIpqQ35QpoNMQexDqfaVHBtI8UQ5IZ0VdNBPP0+NxKvqHLJ1O2jWsTdE8uci6fJBJDkbHi5qAipofS
# DATA u7VMb42Bx7wFzlgicWs0/RCdMCJe1kEmDckRRPz+wdYnNRxH8/o5BDoAgQhZAAU9z3M7YwbJWDpm0UCGTgfqzSZmM+0Z6lmJsIHW
# DATA yODEOlPX4oYKH6qFo1HAgT0ljkBwOtGw+e7eZ1kWH9bvwpGh7m/uuDCNd8Kh0V5HtUAac3pKqMg7PyAqhStbs5+KcOV6RGTZhfeV
# DATA OK+9ObEdluOKoPXOKuU75bPKkefehJwDGxzwCB+IVz2hAaSmyfbWg8/9qibm99YHWIPEoU8V58bPNVpVDGVyGNP1yuHFb+jUEmfB
# DATA /wxHtaxa/i7dcesoJFHMXxQ7IunEFsMIj9hZCYu15F3j6Gwnta1Ee2PTbOHh79mYqDPWejOQjaKrRY/cTOG2PD1a/rbJQSnI1T3u
# DATA D3oTQRrBv0rOYliyzUFCcUymIEGbahiTWk/hTkHHZ8Ljkxss8G8nmQ7yDqonjXwjeGvnBZZBMswNp/2byiIrHKjuASDhYnDmbGsR
# DATA 2Ve9GMVRaWYNt/hdAET6woYifyVX7aMRysjqYl4I846MOcl1pCX9djZbtfDFAxBk/GSvpKWQvEollgVO/3ERo4Lm/sas4JRWcKdF
# DATA RslaDOHQxy+OcHKmHGJKHoErnAInVxEla7dufPumidjHzwJx36dlOLlxpz8pqLxwEct4a6V5l7w5dZUmZUhxbSFaSgYd7mIBTLTS
# DATA YrCVl6uGU8ior33lvEeYdcfJSRVkPdJpJnO3MCy7Yo0OsQxDm5beRkeWFv3pHHE7gw4Xw6YsOotghbUK34cJHglSkP2fRf8a/j1p
# DATA YwUrg69kL9fPq4ZlQX8AywBMFOepIllepq+5AKFkUzjlDP2oKXfQjw61NYmGkYwDrDSpJTIHyB6SL1nipWNssCph04g7ND9SIuHP
# DATA AFlTxyNLqSioF1UL8SDTiYamne5xW1JDWisi9Szu+WXgu8PdSe+VEA5xR8YlZ7ssbmxJ9znB2MG+STS2Wr91/Tz1p12NdrJs9Y23
# DATA 6W9hw1m50qXQVe52hQ39KfwhozJOkEiEAVPYmILfYGqN4jgNpTmts3NIHPfgUDUR1R4P+zqEJIj7VVslE1AxO72mrQPj/PWlYcll
# DATA uhKrFdbSRp05N2X9Fj2roTs8sKrCDp5Sk2Cd1OITVBOqIZ+n7umY3KBMPPhzv3mdUiztp577/mGnOH4yFN+dZDmfPRlSAh+HliIi
# DATA cjeooqM0pyifYBbRvJukGll1G1wXt0DNQBYp4chriQIW43bxVtPS/e2/21Tp9xyEoOQhZJFAp3xRHsrnpmt4xbSMG+F/VSNUZBT9
# DATA F+JrO54Nu9MZR/J2jzuTopXe/uMf3rlby1KvNzSxTPNijK6JNCp0j314rXCUnPJBk9e4c1NFl6kaNZNMRrQUsZP4p16mcfBOKhVe
# DATA opfDkv/RB862fUtSHv4r0mJw2hf8/e+c34v2jxMeTVDm6mDpJlzQHaw8QUoN9Ux3nNFzyW8ozwr/plmKJh6qyEE3JO6CmCauhszn
# DATA NJ2Ca8OgWJGXdFLkb0O6edp0qlpwquR9XciXE4NqhtMuA/up765PfmabKdH+miKFs6PTtvLUp0Qbukawni4/Rdcsfwb+TMkixyZ6
# DATA ogT898XghfIP18uhIMdl/C1xzWrO+O8yXneRhPPs4IhNS5uS8ye1VfkDVW7nGFh5UcNejlC0VsRXpuM+Oczh2zv0VpCr6WasI3hQ
# DATA swPEQF4Uq3Tw03fQFml/Tu/sz7AJ7Tt9uu/06GeD4/at5HqFclyvWd1enB6zeIdraoMrmCHuMzOear9kj9V4afJYmHESpqlh4txE
# DATA cxJmD+hwQaSXVMh6sZmEmjtpuoQ5b5PH68SdFs8DnlOwlq5AfDpBqE1olxRfpI0JLvN0YpSIbkt8nXGfPUGaX5/wOwU6+AzEeNN5
# DATA TLjVp9ZpHbVWBK1CudhPBAob9tGMnfC1MKEHxwSYxHCsvOe64zDOLJ5qFHPGc27ap9GBMIerCPpaOPaj1VQyGdkUfSOgY+jDJXpr
# DATA vfRUOkNMrAM3zD6nbqPLuppQKraTR+RaoKpg2JWHlX8E3zic5kHyYFvwZ7cQymmpcieK88Rd4zvhaCzGGXv6e24S6mvLNQN3z3Q4
# DATA z5Jq1bNAOCfOGhzVnL09Tg6uGg/F1YBUI5W0W8+SVNaRhqipDPTOc1BY7ZTJu8aG++giytYQK4dDw7JsKCSJUUm2AjNzgXBjHyEc
# DATA 97aZ0IgT0KRL0T5rsU7TyuNP3KNEMHPRXc9RciPIWbYOEU2TT/wF6c7vDW6lKGBvsS4TRnyCL95FF2QSpWhZCmcZB51LmSi2+Tba
# DATA aoVsoMPEcOShl6deZGtsobiO5XWoou9ORs8xs4DW/HI6E+sBeoT6l147iraOTjHq4jvm9GAtV8FpMRuaAc4VGW+WOYoXN5exmavW
# DATA 0PSneSlS6LERxXjOrcQODZXCZNLMth0H4hCBRElD3mJr8xwEs6xS1iLo6tId4ustTiMWRunlKJkCv1tRRfp6fSvZYBqqsEIISfyo
# DATA t49uKLO1k1q460uSqLi7gsNypBwFVVPe644ZISk3d+CjqQmvmlYrcYNmFzP6xzI7eZvnr9Bsn4nIzbKFMj55W8fhvrG9UwSO2lfu
# DATA mTJ1o+eQvzVuxHtkb+S7i2yOQyvCrfHdq3zdpZsqjRG0beZfS0s800p8QNK5V/yj9AJ+InN7C1FKHMEEs8o9sV2cVQtuBUBYBCH9
# DATA fa0FTljiZRPzwSpzFbskCntOaxEcZmivzEdlbdTg9arEYYXPkQadYSk3UuyqbnGhBVjZkopR8muDWQr9QEiXgYIhHZOXtr/ilUPM
# DATA XJPRuE9aP8zJ0ECNFiUqqtFPlcOs0bPr2qDHAIifQa/Sl+38Gnf5nOSDztmy46+5jP6aDczbmbJXTsNNXWe7YyYyCe09PM/ZBr0S
# DATA lW9lua+PxOv7sfvyZ60/NoUWUUeUNlLi9/CDTHJjKZA+DpyDYgq1Mq8g0xtJ/2oe6L2EUTMg0N8kZ4Ix/kn6H25hVYFscJhlNg8s
# DATA tAuwWrFqHsm2vOyPzxsYbbgU1tJ1SDo1ryc3V9+/ZS9Zy0xHqc6z8WSoc2s8GhWSX6NAPQcMlCwfVefXcOdlE9owt4APMKBqt7wc
# DATA A8pdDkn8pCI+tPadJoWI/lCC7bMght+E68CunychA4DuTXzpzZs3JLA0EVV2cnXSXe52oAtYrtfbMjS/6lBuNJUCbX7emfQ7tBu1
# DATA ucGtgCYyVYHLeeLOp4pnHaXdqVAdqrwilneuyVi5EtipcPpUuLJtcAlPkbrJCrqrl/4l2CEfKexLKrH4SJuyl2t1Mtmp+sj+kAZg
# DATA EeS4ybrKMf5dfZycGbZa3nY4lWzsYd1D6APBMXP0o75bdL5s7kwTcToKw1uLBgazA1Pc507oCIWSa8VMIwwW3ZFOOhPko+gjzvSD
# DATA uD3xBY1jTcQsX0FUHAOQuxyqf5jrPKrpBa4XRyAu4JDMG6tMeDwfQEMVcjrsB+QLGZzvvcHtmBdSfiLLMYigKjPB95lV0BA/iwqu
# DATA voiCiY4SXzgpM5Ee54OxY0J2nFCMLUPNXtqXXSlr/N61XUXTjz0Zfg35x5AYYOMAy65WZ/CCyZBhgRcX7eACOb6c3rLYwZGtKgHz
# DATA gvdgnuwCexwd0/IvcqTRUiFvaelfe2nbbCF1MOrqYH1Jn3bUHU4HbFKHl21xAlXj47M0dJbSTXWJj9AdVLcRn9B7Oxvre8oFdOf+
# DATA pzvz3EPRgHFLGTDcMATPndOM//v25XQday/q1Ikgw8S8CnK2ByDtU+OIdtD2eOXnCK/2xmem+Rm6bsXzEGBqA7QOOmCLq9faHBCh
# DATA gh8K13dHPY0aZS8ROVme0UXie9TBseKZiyaN1McQK01kvCtKXUlFsRlXxsxeww9tuQuuGjoghUEGFJ/Dn2oxy1eLS42ZO11r9TL+
# DATA T8r7tsrx6dIWtaUKy4OtZ7P0ntqwtxS88q+vF3FOu4AyXAyaWyPb1S9UgIdixm0TLPGsD8Q29G908uC069WXd7z1+3uchUArO0++
# DATA 99TtRDQ5+8HSRqHCXy8BMZXndpBFPQzo47qpsrC46dZH1p7v2mDnUff9QKp1I8YhO8af5iFPNQJV4EgVICtx4Q2BWA7IcmBGZlHG
# DATA +n2sLIG3G9BYmICZkFIvnHDrcuRZZkLqpbK4ymEt5VSq3emAKHO/UBnIlkGgI+Xi/CSrlnBmZb1L08scVFvvhe7IDdRtPsvPiprN
# DATA IWMcozSsM7LMDgw/XIZ7FVYrcQc3IUowg9o8XV3dm1C0yIgpQjA5ITXaUqR2iGQSLyncYJfEaVCKYHWjr9GvxsbW9sbWXj3Rv/Y2
# DATA Hj7a+1w/2Phsc3evqhpHOankA+DZRHkDgdxzjLJ2a+H8ZDrfuKpG41JQybyHyd5UXK/Nwus6DwXr6JkBmJNv5yatyPvwe8i4BEOi
# DATA aB8kZKALh5OlptLowM2DvAwkP3uvbDF6TpYaFoZ5+/wyhNQrl0401RG9wona2fd5fzQr2pHYg+i9yk5RQHrceCsNHNIhSlCGgweU
# DATA 9cAevMw2ZVm55Evli0N9O6/cNSkvp9g4xt0JC5ZYrueEk4t9lCjnJP7GmRYqxQK50vPG4tPVchPDOkt4w8SSSFDJGhLcyutJNCgH
# DATA KeJBYLGgbtwI//KUdgugq5UFY0RBWi85Gpkrn3t5pezINZMyKpyf8tzk4hbGHBnklvFj9B0E8vUTfm/xlDpOF34sfAT2hBjtNsKh
# DATA 3XaPVCDNvRTDa1MbBI3zRDOxs9q5Z6fpzgpeG+xtWmh77go67tFp2fjNGb3CU+HZ+j1cUNZjt9FBcMLCJiVwdBCWyFVvdjIWi2Dm
# DATA Q5/VlVoxeRk5ImyZD9UBvKw4xUmEbffxSLqBQPzw8NESPQK9hXul1xYCSk/aoDi4WFIsOQ6VldcWltSqrdBWsgh7ir40bwNNIYyk
# DATA iLURtjT7sK+6h+XvE5UrX2ClID1vwyNUeFGMK/nUzujlFHiiWk6XqvJE772KQZxH2SlzRCIdL5rwTtYPkiIl1FC6nFRoS2+ZKRXp
# DATA hNBLell8p/k75HFp3XLO1z9IwUbRP/2pNYjONnZQMe1lGbSyCVHJ5TH7m4XVn1YrP4Z7qf8pVmiKN+4PSaEffFA1QKCcKluoEyen
# DATA ajZx21jhJiqxpFJ5t/QWhCoJkj64fC6JIGWRZk7WLJRgm+VVhtIdEYm87PiRedm4Y1ej5KuAHXfKJcONQOWKJEHCGokmMWJVuCR/
# DATA Lh7i2kkcnFBNbya6+jBHPy4wGN713CMkJ8sNFAn3kBqxu7I7B8dFnb+rVArOUxfNVxm9FbVRRGmj0LvhCOQlcngYFJC9of+bCztJ
# DATA /7W/euAV93Ic5kk2opGI8azqDo3GO44yahz5GVNAVWOsRytNCpnKe1k8SbBv5MJ8+Uf9FxgFAzNe5k21sr48H/V7BRliVsg4OwFe
# DATA XSSd7mRUmAzxk6JRepv+Bm64atgL378vPTeEh2Xac6yDi5r3HHOel8IFOyrL020bviQDV9zkFcEkZvdx79F9zqGAEqXOplCLIbAw
# DATA QKWgOVLNjZUEA3vNbUwfOlIfGSYUnAeduLSUCZBPwZzjESeBF1J6+ARSl4W2qFVl3gCtGvBXYukHKN7GoUOiIKwkY81FKKty87x0
# DATA 8Sy7s2rDpQUlbGinhC5PzOtdsV3v43o8rqkiPV60vfEQfbM7ZhTlSIr1EM1KRF9K55W/yYKE++0hcWU9bT6Y/i5ULmJ+Ir0y2JSH
# DATA iCyg6i45/3x1edsH37vOswztecpX4AmJf2U3IW+T7Zo2Ac3WXSxQL1VKpP5LqP9Ijk6IOV9T7c+59T/XVq/fWn3Xq/+5ev29m3+o
# DATA //lN/M8vyql+F9OL1efs4g29iFbrlPLl+uf0ZHDBup315NFskj/C5B4lZTzzLjDoIlq680w/xqLJcLjvre+tP9j+qP1ofe9jxbyN
# DATA DtlYNVN9NtrAzDuD0VN2w0NvK9WHKjZ5XSpN2gUnH65vbX64sbtnKlKirye9Qivkg3V+eosfUVicqlF562ZYzxIrPVi9k+Vyc+sj
# DATA /Q28d1+oD2/djExOt7q/8YjA8O2l3T2YUXtr/SH5QjZ0rRYm4Uv/Zvvxztb6g0iDZat+mDQmMTnSFXv27Wzc29h8tKcbmJ4OO91n
# DATA s7F0sv3gfnt37/EHmHAnvXOlNyIkIwS6ewf/mww6w6etq/nw6t07mF2cEpQU+bR1lfL/wVOKk7orYQB3VvjnnbF6guK0cRK9szK+
# DATA e2eFukcn/837G1t7mx9ubuxwBEl3dDLuI4+ivE0qaRPlbLr53vmT7wFqfLzxWaTtESX8vnWT2+xtf7KxVdrqxnVutfHZ3sbW7ub2
# DATA 1i6ZLho4Kwr66BYF/ft9/qd4TrXTG9MXU3lMolbaeCHtT/NDOKr9I2Df6Tlgf3fQgTvlLgCbr2DmNqbVoYWKMmqHOeL8/HBzc8NV
# DATA 54UTdZeeTXr/8aMHm/cQEbFqePuTjc8d1X88C5ybAU7mjpDgdJPNqLnK0kBwcrjDs2ngSSFZ+KK5Jb0IqAWSzbWtbHOqtrqd1ipe
# DATA L72e7OTdGUUMlNZPD+C4ufXd9Qeb9wmKcFsiykrfKPAQifNSJXqZDEy10Mwp7IAJCCShIvxa+zYpANInTyhyiF5UTOzx1u76hxvt
# DATA 9d3djT0iwWnmJG62Cb1dHgsF+nj+ZrwGckLNKyqVo0q7oDM6Y+6Fd/0sSJiHIZaVbX35eyoxm/6z3aCD/v67lJytM5lGczbhCwTC
# DATA S47aaDTScw4Wm0ytLFqNNPqxN43ad5rAan84ngx/2Jm9+OFwNvgh0Iv9NZjWDwfjKf2RQaMnjca17DsyK6r2txkK+UcyCzfPdaYj
# DATA 2YrZ0VH/BaDvaY7VMOSObIhQdokdjSTEbPdGJDtfGO+cbRXcu5tcf/fGAkfg/vbD9c2tWLEhTcyox8YE6+KOaX9gt/iw93vDDvxU
# DATA Z79TdPt9+C2AKstPd5ETqqZnn1E7AZzUvuXlqvQhFckEASVs1nRr7Vy9ISwBVmdr8cujrxDY2NaQblXPoZFmWXZRwEdpNCr/gqS7
# DATA jhvTW8jmrpAcb3K6pwZg2vFosgBec74Cg9b/o2d3R3A8BWFpCmQTX6C5cMriLz7rHwIoC9IVoAL3xc3V1TksmwC0+/nDB5tbn7hO
# DATA lvHk69WJ0ucMZm/K+tY9EK+3d9xBa6OCfRHx4k4JAVmXXz5k1PGsMq18Vbr4RaD16c4muRqVLMHArWXBzXLBLChw782hSZPZ2t5r
# DATA w4cb92Aen194ImRkv3ze+oVnCP09frC+Q9ed0tTzbbZkMEUhr3waO1YhwqY9RtkZHG59tCWQ8Zp9xA+yoNKtOctxRWP7pPMsNwn/
# DATA TX0CSpz27rvOtM2f5ceKKJoZNSBrNCit1RrKLDgGQ3eGvG6cRClIya7SZqCY3Ob823N3m5S6xBBgLUuUu+zQ9wWOudltOvFSNZan
# DATA Cm/aR70Wjxjohs1CIn7JZWUGZJBIrQF9fELzU8U8KtXFaKbiWrB23JULlEqnpcrAK4MV9gkQBPALN5QfHMvDhishtzzoKEYzQr85
# DATA AxZmL8HrDza31oEE4cuYva5tFXyg4TKr9ALIbnnnJJJeWMfrcYsFCzCoDL8W8TKP3GA883xeaQWfrpF+58Hmw829sJiCzLasnELn
# DATA aJpP5q4uVnSBHK/NnPvDUd1bgv37BOMu2kPOQFyjUfVX+hd/pH/qbyqEK1r/vY/Xtz7auB/WcSgJKHVITNNDYl2u2TFZK2HgihYG
# DATA mm60omtBtcx8cYSuPu5L1fSDibNC3vA+ErulYWlBEmP315peOlJVmsGMgRdA6lzTnViQaiVViFJBGikmulYGwypFyyUlqbIKAhcR
# DATA pniLzeQuHJsa0JxIafK3wv4qittY42bzw2pK6PPF7Ilz0SO0GtpH2IW39SbCTvmcBXwzysVlT1DLpnTytZh6b9w5wzbIrTj7l6Xy
# DATA d4JSA11+dXWgRe71TNmkz4ebu7ubWx+Ft3tnupKDq6Xm7asaTTKQJxNO7+4mZtHFq9WwqPXD3wGLo4HsDAyqzrPoWaSBm/GdazzS
# DATA C8q+Ik+R/83hckoT4MDkPvxrp2CH5pPOgCrR4hj7ViZonSheUvtgeg+y2KKBin01a/K9nMs0f94ZpFlFflbTTeNw1DurU1f3RvSa
# DATA M7ZSeJTXrOFWkAFu+xaWjvxN1iKraOP0/bG9cpzjSQ0/5Fyw/NlbmMukgw4o2LHWfdmK7ri6evdsOO28iGqpgQ8DGC+usI7MMaIZ
# DATA I8VY5zST5AfOEV70bNqClwhdbDTAjktUk6zZp4IwdCryqQhXV9BKU3SP85OOcsAuWPlL2ISN9tX7Az/gzn3rHayFIKVEqNFpIeaK
# DATA fZnDQclKsKmVpdhR7uM70u07tspLTiliMIL+6W4Nw7gZYsI5esCGJwLrfo8CuNCgx47y2kefUv9hVCzBP+Ba4Rj72NmBq3A2xj9b
# DATA yaraUjP9y2hIY+Mpda03JhqxvOIw8rTBamid/lk9R2Q/6bzon8xOyuo52MUbvLoNAnDpSZvtVIeox6xpcK6BbIOpFF2o3ri1mh1k
# DATA 2SWIjR1MLIkFCXq8TVXZtCXaXCMBvr6h8JRjnxWiGgv6RWZIHzjBzoMepY9DdHNjoFlesUKAOHlONAiI7WtuDkG1QnjY6IL8hUNh
# DATA cN5QDSrrs5YvgxlESZ+8WF0lBbeah2CJ/PSJdzYnPczFAaQSBb58yfr983NnOkqwp1VaNi8yYGeLyvTcdRsIz72Nj7cf3N/YaWOm
# DATA z43P9ryZMOQwxKPmwdVVCqdUaoFnocxbjIoI1JurN+OvotTjZdo5HM2m2iZPv1asAc4bfaoTk5NLhKDpQprOnY1/+xgul/dBUv1o
# DATA Y9eIj04ymEKw08sRgJ5xQ/QwRJUYycs6plOjr/tE3UeGntmV0FYpOdmaYPrEm3QjXWg1KG7Dvj14sIlGxNCQrynoAROEUkORJ+ur
# DATA cosvgYQ1NVVTRI19Aiv4Q3ZucyHvNsGCHpznA6MOI59EZkZkvwx8IRBgTXUEjLRuHZE6ua2oBIvcTT3509loKr62mSYNwaEx8dm5
# DATA leivgi5JHl6bxCoqJYVZBFe0NXU+2XBd1sUgqGDF/Hl2UtVh9feXkON2NraQLthiXAx3ePvIj0vDHWABWzRV+mt+jPKf2Kdlm22Z
# DATA ykMTnUpBelKEw5VpIuarT7a2P91iyqokK3fyFr4V+6r7A4162nR6NuzaijBL19WK6LoW01F8Y+rvQHNBiiRcUkzhENVvVylt7HhY
# DATA FtkDpc0FtNmf7tiLdUJONj679+BrV3OL6gdDVUqU3aL85WXThcR/dTSYFcduDqMqdHEtEJ5u2VdF6b0LdNCyHUwLeo7bh2B7zQoK
# DATA EL+PfFgAN2qTq0VLakQgRWtjvhsp7lbkgFEd2PKiVUvrSOCbaaZqEGXBDVbmAR+c9LsCWnsyJViAp2806VDZcjoBlnOo5f5IYF/G
# DATA nLDoYdrA/9wERnKcSykrQUfdW92HSEQVXKHFW/woz1E5yt4pdmXNL6zwG489j30tZMKiGMWk23boABzKYtouIQ2GsjXsVwENEOLL
# DATA Y5YYWyWyXrfTmCAvooYEB+Bvz7SpM/hVmjStiQn04ipQOGl4j9SFYyW2k1fBYZFB8Wp8XF68WttBJnkX7pBW8vfpaEr6OQ7GxEyh
# DATA UtFNBoJboVWyTd433RvVBKPEx0RypUFjPBrXMg/hVVs3/MhhSY69ZgEy5uwg9196YEr5H3/3tXJAKfbNg6pC4dZksLiz9cuv7yIr
# DATA C5ceLSK+WKlxr+S4IIauOO65oKMii7b4bhJ6mDdLPc7iwt3ezkZoGvXPFCZ5p2UnK7wS2qD4Ethexa3IYhUvRB4Pj8pBBus/zxUb
# DATA UL/b01FNEl1i+BbgXi0rA2C1+xFt5pt4ZZVZgOKZRMzCaEd1NY3UhODW9aqz8u/VUVbfi8RFWIDm6viX5XlMFrBflRgXrUy4XgDE
# DATA MtOvZqXL4yWR0FDHd1rOVEpb9/pP8wIptUTFNIrjzvV3b9XK+/86HCuiOWTewNki9r8LOGCU7O1bdMq44m4P+UCoB/3hiI6g4xNh
# DATA fwE/s+Zcj9lFXBzKz6Gpk+rOvPIzZrj64/lzPJSQetu55ATuu5ja71bd9JTNdxCW/aEemwsVF34TAJmj05iN0YetRgPP/8hAdpl1
# DATA xgt8xwovDaC1r3nzF3PlKZnoN+7J8zZXH7AfSmhnOE+4HMEBuFrxXzW7UlNUTVAqNl3A6UEkZI9k60ucUreJeJRl9vy0voaywrgK
# DATA G+3FbqfAdHzbYwk+PHHdMV3avnthDGLmKpooWyfMSubGegOZbuydnnftklbRZ/0ha2VFq0WKWVJrGZsdvoa7TWi7u5wd1Tymwemh
# DATA n3uM8gz4w0WWuG8mvoi10P8kCPrR2kZqKIA4IKi5jyKGIW4gyl0D+2AJ2lbmfBCxmZWOQbvhrffjjc/ChVK7hQJDOGJgz6g+jRZb
# DATA 5KP+MHEmHBrZYga2iL2euqucPLW4kFHTnvkCTovIcHJ04x0PRmeYgyymgTRv4S6jo2cdCZhK30woGDaCwMvP11RlKleRZOtCuYvA
# DATA x2mDyI8XWRJGq3iuwTlW/qP+CGX574taF3GpaRDw8iifUDZE8SUpyf4cZzsfPN79PPQZcW71tmxrZw6qEqojOroYhGxtxHAaKakp
# DATA segnxfPuZBq85ccUJg0yi+v6za8eAGZ88ADrlKwtoqELUlE5V4tFqnsAXKzfWx8Em1Wdovsim3T5EiJtmAvl1K4N8iOMguw/PZ66
# DATA jLY4KxpIiYHWnDg1iIDBzl6kWbzuOCei6h+KFpjTHDTu3X/wQAowzIq8TekOrJQ5R7OhZBbRKCVdcAJHQJDO9DqgFYW6qUnqryoL
# DATA oTsDNDqTpzQj1MbJ3Lptysmof6HzR3tsPZjzegbvD9xRMPcLRt63nE5C/SjCnu6H+Edb6XrVW94TfE1/tSNKVDVizemABGNR6eML
# DATA Ls1Yd7pxW9Eb1ew6V1cvLWstKbV71vpg13hTjaGPGmBor04lv/v5rs4jTzRN/9p+tLW9t/v40aPzij3kgyGHp9Yld1fU/AEf1U+M
# DATA CYXqArCDJCpYiikcDoSUo71W7w0mKuai23tqYetNTDMc983YQPXK+t7m9hbrWnatkskLH7LIGZl7uEpPz9wTFF3N+t72w817bWVM
# DATA Bn7bfry1/t31zQfoTm77BH0jx23RIxccO952VszQn8HRsxEGm1m/2yWGI30UvS7tYyZOwXLOwk7d1jauySdrfvpTE9JadRzDXZ17
# DATA jHTyqFIGTbYsEipjx2wpZLGXwyc2bwnkbKOAdxrFnnRFuUU3/H1qK3O594kmGZxLhTLiWeKla/jULixMKKykC9GUg2xqMJ2pWa4k
# DATA KY9WpPi3FkrxOufQGzVey+qEfCn5OYr9fueFGBZUa+M9Iu8XDOH+YP3eJ48fUWLTqpB0LqsTCOtxFcAIkyyipQ7IHXqekfOV9W1g
# DATA iY6qBiadU3XNLrkjOLcDk6fHcxupuvmHJQCsIsamKIeuC2Ccn7o5SFoOAnUm3WO0CzTL9A/SAOZqZ/qp0Ei8BZ2CmaBWIdQlB903
# DATA rUuQLEaBSkEu9Wai1EOIcWV5SqpTZLjXWjnEjtPVvn1RD9URCiAEsoOgCG4tqh2Q1vPVA9IwyxbXEPCJTW1JxmCWOQXOJZnDGHw0
# DATA tBuXHI5o6yxSMUMjrEcLMGrAPt1E7jqnIfkkscUoeQQw86QuIV+uUjUcwuIPngrPxDbENBccXjlBt5rcOewWF6kn09GzHETI0aBX
# DATA T4b5qSQRrQuLsjN3qH2IkbYlU0KgZOoc2G0N7Yh5FoswGYd7+XOEqfWN+3KhWynDmPRhn+/ubTy0ZECFHs4QgCw1K3sZugARiCy3
# DATA Bi+aXrqhaP/VVTeyp2wnLTVOHKV1wEq0pUuDtdZaE9FmsqboaLOSntUD4csmZs0IJVOUuEkoE37OuN9M3uQonWe+75DiTwrP2FnG
# DATA 4aHp6ekph7AhEgLZimMqNoAXF4tjFobowZfwAv6WIyTyklSRQbHBxnYsBDHoCdhAnspP4W88cA4Isc3uW4Cg16vaFDnbKR9ufEB/
# DATA nNsxWBqbiDcrN14v8+G15Po8COovbGu78tdzds5OQ8jOndHETiwTHfWH/eK4jJ45elC5QVges/khIr8vfRHm2MWFngZNHOdAahGj
# DATA DFZpqkUoSjB0VPvoUlTi24z9sprMKW7Ar9RESE0CPURCiqUqIberK9D4+sfFJtDCqnSn1huCUMXgWrUnXdQZ6lkk8plvRC6jsaMX
# DATA ZZPrBv+CyolFES0YMw+VuJvvwwkZkq9cKc7aKklpHpr/1ItLWwClg3rJcXxzsZvJmUvHhGoJwapb9ElL4oacvD2ZfAGzHU3WE1Ip
# DATA D2doxeKmWVx2txZ7oDLQ21gQk9zDS3RMml5QoI9n9vMlfNyFg3qif/AmRET+KLRw8xYQ6KlZ6SWCN3nhW4Q016NG4668hHeGStrZ
# DATA U1O1btXnRW4cezvrW7vr9/ZMtJJKcB4ziJtLDUmlpbcn9+ogHbHqcxG+4SLm0kWE0cinFtsxIqLhLHO5Xv5iDKIsRUhaeBAU1nY2
# DATA XdK588UTz43q5A33pb2IemTeRaQ7m5AOq/VGMpTYiZ4r7oRjOnyvLr/N9mfKMIlVnbC99ieh4ghxcAbXUDV9fZ80592UsBkQshi4
# DATA 0xuCTEtNYK7an+HqirpcddIiOktVgkiVLsnGDkcMuICKQPrqadhryUYrWEuJk6UHnvSfUjCYe7TcT5dco3i4Lu4lq0b6C972zRl7
# DATA mjtynNpehDoXrRJARO0g+kYkK7VvQ/E5XmKeRmx0R6kn/gHwRen4McH7hrdK+cDD6vK1G7SMXK9pqmbQiIxL8m1EGLVm6mfdKxVH
# DATA A1M9j6/7dBH3ApO0KFA9PA8VtKgePTK0ZoK7jW5zAG9tUYWG5yJLiSzAJoE0wcW4ithm7m1/d2Pncwwp//DB5r29NKuiW3q5849X
# DATA uKxwJ8PNYVtnCcnSp13PiSoaycdzqWXlgr9J3igNrmiG49YOLudiC2WfjfCm+WX3VBSYkSUqj6hoI0xrUX9mpcKPbawj+PojqRnI
# DATA dc22EPpbIZe+l3IHEaWRYp8x3DX6nSR9mg/zCaEkfKjOiaf30Z6KTS2wad/FOcLIubolwyV52u8MONpanVbHDUcelsehaZeMeNTX
# DATA ReKctc7hIqHOaoJvKdbLUdOoGIuLh3ex+UMzCEkZgC5XscCto/6EgkyGWHBJWvj+EsrOT03La/h6m+J/abIr2gk28NoYDl3tfR04
# DATA yHihWzzcoqFbsfCRN0yDHSYwvss2QSey5Aq726raJdmCCw20ec6Go/RkwTcIjBL9liaLFV3FQsIWm5FjaC6bmLN2UuqpX4EyTs+2
# DATA Hibay950BbFw4UXiAKp8DDEpWz55HvPlddP5KZ2Bz1Rd2+JSCTBESZmFHVohusIM8M0Ma9SnenKoY2MZFQ0IEj9vBfYx44hYQ94e
# DATA O/AZjjzTnMtmGVLdVPJzWDcoP1dHK50A0RydUHwIxZyr5ADWRc02QVZm9cDocVQ4SleaNh2ORoOIK7yahFGL6UfsBcBT0zfuaECA
# DATA zjqysD4K0wFt7OokdWbPHIcdx+BmzoZR5URczOUyZlovqro24d+B9hqgElNcOyHoDG4T5yK94W9fMtCNqqQKmzBFzye1sq/yrXLP
# DATA qMA2xPkWccaWKOfcRJYse7U/KssiZe7/KgDqeS7qn0WMVXpS6jv/smIBOUq9FyAZnGEjoBj67hUN57LJhZ6dGzDj0gSrkfX8wCYT
# DATA VhN5dnDux3rYCHVpBFoMiS6kdozwgdg1I7KKuAq1XGxefPKsrYvgL0tZDCJ8i8rhl84AZaFv+weuS1t9sa90pF+F8FD3P9dvnPC/
# DATA 0glUokrsno/PJIuTA4zLgLoiaRRn7h71u+xG3O/Bh/2jfj4hU471U7JJqenX5iOJyd2Jkik+sbprtUI+nhlFZpEPlF6/tiC/9+gN
# DATA 838pxdjgJdZkpZzeTLPMlsUy6Sv1xrm5qxlFU2tdOL2WnXzSybGlxrFybJnY/mc5ShB+Xp/A/h/hsJVeAL4M67sJiZIoLAnifnbR
# DATA rJTTzgTuPBQAjvNeSYJ8GcLKuKFOqV86ATu9EX2iZ+J7vpoUXDdvuguQFB4mb91LWf01OwuQJCwEwsvFu5/mjcnTweiwll5Ls+y8
# DATA jpn/WoPOyWGvQ82afgW4uqrlwkuI6Wr9HCrDXBRjoTtPhbuUE+Ha1GhsYl2bSraNB0ZLzGNTpRX0yGBZok9HHTcfMc7LRheHLds3
# DATA wyGljtuPhlCJ788iyruo749jqNB6nCsRH5FFg89tbfhFHR3bjgXTehRUgbTlK6GLvdSSI6Pch0hgKjehqDgW8bwrE8/KkM+RviJr
# DATA MnKXgpQtdqlcilQEPLysccO6Vi22zWil97Noavbw63I/hEjzhW9WH21sbeysWwblr/Vyddn7h7HzWzPiVpkXWSFNrbgRe1CVYnpB
# DATA DwrVGYXpXCi+Il306oO+R6U3zcy5VFa1i3tIVaX00Z4E7UcbW/fd7LrG3lEiJV9EtROaNiIIS+tb0GtCelponQa/I6RQDNYsCJXb
# DATA 5GOuigwXz3PEWa9urEyGyLfVM/Sn5RHVwt7IGi70qNf29iXqyy8XZx58vp+OiViyh/A3yX1t75Zas3998GbsjDdX3jTxWouyMEEa
# DATA Y4mse3PQ3vvOoa/ma/z9G6oNXJWBB0bn6uEBrcRxmfp0uJxZsq1UoNTTAWsjDSGIsM/d+qMgL07IVeop/d1YnzydIbAf0ZualVa6
# DATA lW4yA08OZ8MesPEEyF9nkCCRVeyiIMI4mk0TghtqvrACA865aOhCyNgzZjRvd2SwWrq8bGdmQ81l65FWJJR9wdJmZRsrEwsAoQOQ
# DATA 0WrWyu8YessTdvtcbD4iASF76TLAWJiYAuJUj4YwusRngjYLT1CR52ULiRQfphRs8h39g18WhDBZtLw4vm7gxIPzzwc4VAqQswV9
# DATA JhMP3HbopVN90zgEwJsYe/HbKDFU/RYleaVlTpbN8bQGrrCWP53BZIrEwk4iilFQ1jXua1TAWXh4GsDJETldANQdaNVLgSBvosrU
# DATA 0M4/H84GZovByweOfN8xIOwlsyHczRCSiDLY9awAqloCE8dmEoWJMp7QD2O8sFGgCirjSR+OhJWamYdeJDdzFrCO1XmGrkjmkGAC
# DATA L1NqIUyF/sZLfzgfkIvxntvCTATFFK7zk2BCa0Dy9XHV5W1QGWdKulgFAvRJPViK21mdLrBsAF5cKT9Ru02qrnYbd6PdFj8FnBrI
# DATA t9Ma8RwA2B/9/v6H3InwSGkpG+Oztz3GKvzv1s2b9C/8z/n3+trajZs33lPP+Pna2nvvvftHyeo3AYAZZqmA4f/of87/+RXjXl5l
# DATA NdfV5lr9KoksV5v7L6/2e1ebV0lAnAKdgSN3tX6VamvA41d/9/pHr//y1Zev//zVL1796vWfv/7x6x+9+mny6svk1e/gr9++/jN4
# DATA Bk9efYV/vfri1W/hY0twwi7+L3j9y1c/g8Y/KvmqnsC/fwkj/Ob130CTV7/GVzAoNIUuf4Wjwf/9Cp7++vVPYBo/hn//Fj7kHqH5
# DATA b1//Nbz8+asvGzA8qcKuNl9eVZVfYBJ3rvRGlHCCSnXcffJkeAf/SAYgqbWePLmaD+E/d+8c553e3Tsn+bRDdZWKfIovSQtH7+kN
# DATA Hn58/Lyfn2ICJvhTaeLw8Wm/Nz1u9UA67ebL9KOubA7LBQiNeWvN9HU8nY6XkU88x0/vcS/Lu1htrT89W340GvS7Z94AIswtF5Nu
# DATA 8iQt8sHRk/R2wiD3H07PBrn3rH/y1HlCTnnN28no8Puw/fJqCMwPGx92inwZ5mI9wvQvyyyumachdCwk8Oa/njzvFzOSnqf54Wj0
# DATA LKEiOyAtPz3Gu80xMKTj0aBXEEudHoOE3QH2mhQnKIDzpQTrZCeoV4fnwN5OkrxToCFkOkLm2kh2p7PeGX07mvT6Q0zwJDlrQTBE
# DATA 0fwEU0/SrAnV7z5CnTmKSUfop5L8MPm3s34+TZ6PBiBC3lnhRnfIM2iSD3AZ/S6vDKZ7hL9XOgXgS7GCzxvF86f4jmRTbHsC3a/A
# DATA w3denAxoVLsn2qXiOM+nsf5wCxrdorjgZ2RRVJ/xVmCy/qDJ97EFXhDyyd07K9wQ/qCTgMcEixQSipAyCT+3SQX1DodlAF3SnJ71
# DATA x/ZsvoVsEBvtwgvcHcGDOysdPm04qvX9IV5QnOUYIyJ24+4K9DHsPAdZp99ZHnQOGSwPUf6Cx/2nHUE+HKGkv+3n+QTPMfVltSoA
# DATA f/p5odvtjjt4gBN57jdHFNRtdxAfT0eTZ7Q31HQF5iNAxQWziNnDTxV87khBKQOKMVqV8AumTGt39447sIVjlK116BygOPwNMt+w
# DATA Ad2v3b0zhmZ5gt/C8ThLjjvP4Y/Rc9QSY73CYzoAWICSXuNukLiKmDpqJPAtXL/J8Q4kejhtUzxiZ6MZbh1+rBRe6ujCqOO7d3r9
# DATA 52beTBoKHzMOZ9Opd2DcrfgAhFU1zGEO92fM7CuA9npBQ+Ro2INT7fS3yKatwFwRzxnaEbDLAwb69bvbk2Tch4nNxgAkIC1HMwDK
# DATA aDRAcF9HcN/rDLozMnweDUZ0i8g77EmeELVPepPOKVIc9CBECMN+aeRIeqOct7KXTzEvItxEQAae4dmCiaOFmVLkUMqk7ghE/T4q
# DATA 0xnqF8E/vd4VRLi7d47gSoCYOHZPFGCXDQrUHvNtA/s1Fa+gP2h4V+29MxVTPg2/WSfK/sedk/FtlPufd7pnOKHk//tlcqH5866p
# DATA Wa8gUcLzJLwcmL4Z9g/c/g/cfh63Z7S8BJN/yzz+cix+Pof/H4jBv2X+vhB7vxh3/0aYO2OkvXzN0P/7OUFE8OfzTqD0oyJXHHRd
# DATA sU1WC8KIxN0V/7SXjHJNxyxzdCShlrB2QCtSz8gWCQi6/QkxX1IEeoAg8JBIo1hwQWq5Qd6ZUNGAE2DagFmDOjFgWET/JO8lh7P+
# DATA YIorQPpY8JJhpo8L/ISkLTU/tQIcwXD0rpIHCl8gYHFgNBycNZLNqZLhulidHDk+Ag7YFmmsjXlciQKdHnIYUlPSFHFTlkkswLNe
# DATA FJQxKdnN82fJnwKuoFuYMlIc54Mx6bxwkknn6Ah3CQWSzlE+PdMr/Hw0mxgeLUsDSadIJrOhFjUP0a0qnzSSDSlphCDFdczGKK2g
# DATA nKmwEHG8IBkGGmCxhhEKSUAeCmzTGZxN+12SbmBt+WSKvgJPYQkd9ONQTnTYV/c47z4j1SmZiEh96kzmv/3o/yhkragtJv+iojsa
# DATA Qz8kT1p71kju4f4nZN+n3BqwsDNcufSFX+BUn+MQ+Qns1JHqlDS3cNY7faBFg7xOciDWS0FBmWE7NDOHMzGlzYZvoIWGSEIhCIJY
# DATA 47v3R6dDFvMQkOzD1gWMQd84b2qMp9ykQCEcpgqnHClcN2dEPx4VvLXovTghEf9Zno/Noe50uyj7D0Z4GLpdev4UO+pjLkZM8UTA
# DATA BO6B/RSNZGtE7Wa0a9A8n9CWISz1icJOxzjh41wRCUCfh0ht+lNeAnRtHxeA2AyQm9D8/2fvXZscOc47369SDllmtwhgUIV7N2e4
# DATA w5vENUlxOZQYGyJfFIBCozS4sQroHmg8EZRkW7shx9GGT8RxhCN2HRtxzntKFu0xJVIR6y/Q/RX8Sc7zf57MrKzCpdE93T23lEg2
# DATA UKjKyns++WTm/6daq26V0QMyFpHEEwrMZMWAJy+5gnyXYmw2QKWQEcG+v750MB4OslAJJbE+wdoPEcWK9wY6H9nDgCJJMC5G1Leo
# DATA 6krvwUkx/k2qlLL2Lz3N2W2w2WmGs6OZfGPG/mVs/Ssw9fNGE9n733vYnT4g8+VnAOV0uZaW6cojPPSQLJ7paFTuRjQXjqfJQTqm
# DATA oIePEO7DcZhQbTioHmKl5CiB6+fgOEz2yuVZOIuS/cPedESPyCWyy/YP0X8d+K3Zg1t+pdnw5BeEtX+I/ezU5Z+UT5JwdtClGni/
# DATA TGnrPwofSjDxhBpIPD8ERaC8wCZVsvWi8nQwoAQdVIIgGj8KD4YI5yHf0wd1hBtJmSp/7/6E2u5BMHvwSCpJKZ7MFvOS7AMr4QmM
# DATA NQ85iupd+s6K/H3Yj1Mahpf0M796MIoeHNJocTQp89bBg14EuPXhT6l1xoNlWbUvfZnmp2S0YFw9qNdnDw5nYhwcUE5Qn+n5FR9/
# DATA D6UEDvzZAy+lKU3fs/JvJaPReUzm+Zym9OrLqjSTsB8vUvWzfClRDKQ8yicSp2ajekhTqZTCmU2Z0n1YyMYDTGBUnlRME9O5k115
# DATA aEWTuqlJKjuvVqqDCuonbKFi13ga9W9j8fqzhysJ5eTbAUgVU0EcUMlgVOk/nM7CHs0GDyqNhk6NmgNS5RiQgZCWyR6MMQKpR/MX
# DATA uVIUrkkVKVzUFaZ472JMzWKZv/qQmjZqzEGtUKh8F9V9+VnXZSqaRxIP6q/3fsJTJB7GqVV+tm9dRFFOP9tfqcM8kz7wq9Xv5ipd
# DATA kyrdhtqF1+/v3o6zqouaW2lZFVdXtppORCH+JeuixF9FN6Cmeaiiyp+lEpdXOxFqduV0mNCXg+qjXHBkq3/2UEeu+shkiJULfrtK
# DATA YVNli38WHbDlRMPUI54fmfZ9lMT9wyPqhio1TlmumVSrcneFk2Se2dQZcDAthFJs/3aodQp1AL4Dlf/DrWWkU+dXgoYOVTKQ4hUd
# DATA 0Sj+0A64Va2aR6pepU6PPBr6pWFQGtZKM9WFl+fTGT0+9KX3k9dhfgUzWQIqgQ+N8W482wsqdby61Kw0jk9KjQq+7FOPXq2rmKo8
# DATA 2T8ckSVEVQJuV0RAfqUugRkepXKlWmvQo4fj8IFKg9/sDQ9VpLpTap9jSmiNIx3sFjlfutNSjaIWcMYjan77nKhRXIIGsjP/bn5z
# DATA Td5ML/FUrlOItWKA+Se5ZTxCBuukNVu94aN4fFRKj49MrWHm2qHVXlUFCRfz6SOZE5d4v4KM6KqpAEznB1WqyCVMmPbwpFf2mujT
# DATA TURkkLJDOreuFgcudpfT2D8/iaIJ12S/0ihUZb/aMN2KybZ1NfdRhb0Xkpctycu65GWwmpc614IqVYi14xDNJfIJ4n6BrQf8Rxpe
# DATA oIZW/vuI3SHn5kKxnW56uxfKyKW8+rdhAn9WND0OjKVyWGiWjyrwBj2ETAPfOIgfRP3Dn5XZB0PpPkSjLPso5UOwPSinkdEbumjT
# DATA LSCdHLIMQQ8RCp58VCGTZqo7x7LQCZsou3yvR/8xe9/Q9y7Gk/TAHyQe/bupf+MGyuF7FbIc6DWcVu5itVmTFWm9QQ1B7h7ER4sk
# DATA MoZkdrUXsjfUCqfSDpKsfSJVlTa/Vk0lzq8L7cLzvrTRijL4C1nTqGbVmu9eX6fVw9wh5aOwc2OyM5W675Xur2HHkl/kUWeYv4uy
# DATA DiX3cIeyTKIZzQr3aiWq51Qoe9USlSx1G1mMHlV6YdJ/aI0s1qjT5KG+WAvTRTLAYfFz7Ivt5qi815sdYPZf7g3jUX81mXxLBe7z
# DATA UmW8oEnpQ9tA4CsUEH63K09H8vAE2/tta6Cztk2tN58b1MnW6d8a/duEaVUoJ66fuQJgn12+uWww1M0Ag0AKvaGk+WAyH0qe7AWT
# DATA fU+nZVNJBKtW26OK8ZsW6zp1A5QsdBLmFk9ZA5KBZuDH0IpRHx8QInyV1iDXaqNt81XPHvxaVVyn9MTzXeooZabqcXT3kmsljM95
# DATA VIFvwVh7wXXWS7yJF3NWTUQ9tlTEfLtACwzWtkAOSzYVPsx1VmLu2f28p+rcljqgUsbjR33djNJqCzXpjk6GfCwTvdUBTcq4F9Ux
# DATA OqCkzJcmjTwSVmT7e87GrjS01ayaXyDdivZFrrG063bqqoe4q8wLOOotmR9zFD/cwdwozFGo56B5U9yLHtpZUpyP6eaom4eMuxUp
# DATA FJpeHllGlIl6dYdhQp71Qkw3aD64QyXJ1Q3PfAvwDTbdaoOwx5R8f+1VdzPQ8rH0ZtbArH5KaXCfHD0s+A2ogYRHRe+ImLZb6qYp
# DATA oEAmkUm+zrSbq5PKDU2zGxZsW92SVsbWgl1Q7MLFIFBBejIpxCMHvjXP8uvcU0pTyDK66Lzph+kwymfwT4Zxvx9NPss1oD8TEGE4
# DATA mT+i5vbQ+MEesOluz40wP8jeVz+n6dtZ2d7UsAtut3CyPIEb+hHWRqSUB+E4Hi0P3iQTa0rjcunTV96Lu3oP/fvTyfTTV0pj+sPh
# DATA 5ts85WWfxuF4lFrZFOxeH5Uv5WHBK1V0WhXsdf1OLze75SasJlHnNdfD/OjIMQ7UxCcLsWYP9+uMzh0MwGKVb2extFqfVQcaGF/V
# DATA DTm3Bs9UdvNPUo+deasLM9EN1aEyi0ejcjI9Od/KVjb1PJqZUtfdaD37CZ24af911UHP4cLj8Iqt4BH/pAuOushROEvJKlEf7Am0
# DATA XQN5YJ4PS/O+TMs4Lw4Qm9w4ulNlnG+ztR5VKAbRQ+7JpQM/8G+VfR4bLR+RZTSIzTBdzGeLOZ9sKGaWzKl4t38ZyzZrrFkccwvn
# DATA 0+ShHnbX2bJSo3VHZyr0o/80jvpxuGeZaE3q1vYfbnQ62J6GWhN9r/Iq5FuLsklWRyeuLHIaA9NdySa7zvD8dOP8s9Aoa5i52lmZ
# DATA n08ap0uD+2qeG13IGNPG6ub42C9fP4WsYbEhP0PcMVtWDIbN0/JgoH2MDctK0Q/esedSdvUMCuazNmNX60W9xvWC87CkrdyN8WG3
# DATA jLheeFTvZIWTm1AE4qZTU8388LB76ndOLncia+Y/3JFTVTLpnvGSZlpOov6iF/XL4ykXi3yl1rFuTYwD/17pewey6YM+hAO0m3AS
# DATA jzOXUTbOH/KiSLzmFx0NOeWj26I0w5JejCo6PMQ+5tJU5ofl8pWVOqtXYCtAzQ27ND+9b2YbxZsePcqtGOpdW9ghSH+8B+PRhNc+
# DATA sS/v4Natk5OTykmtMk2ObgXVavWW2uCFDURvTB/gxqpX9Zp1+oeXfVHjPdkASN/5oicdWfY94ef8AJ8HNATxnqlatdavd7Dx8c5r
# DATA LHvCu4Xe95ue3xnWguP2D4L6sV8d0n/bP/CbP8s9PAgGtUFNHkYU86uiKY2Q0ZMnsk0TeZrMcwqmI7W/jW/MNmNRxe0u8Qvvm8t2
# DATA 16nNT+aqveh8kO3oMXsAoj6vhS/NBjwrSzpVr15veLVO3Qsa1VGtGnh+u1auVVueX6/lM6bf7Hej6mqutmperV37sd9qjoLAL3ca
# DATA XuDT49X2Mf19D0E3qkE+qGgw8DmPebpwn9P/nXqjUW1E2cWyKfrayksRats/rgf+uFoO/DpeWe50ODIqIp4vteKSbwiCqhfU/WM/
# DATA qI183/ca7R8HnfbP3q/XOl7Np+oTtEd+tVWut34cNNv55LV7nSgMV4JsNShXOkM/qI7LzSr9c4yPdbpcq7eHvk+XGw3655g+FmLe
# DATA bXar9cG6mNc31lS1fZEq6gFOKD5UnuADVcMPeX5/oBrLoZ7aHnyn2Wh2a7hgvE/0CP/v0Bg0q1eCg+9EftSIWofKx3bwnUan2Wo1
# DATA DsXCOPhOd9Br9/AEu53p536zFvQPZXn/4NNX7kVH08j70bs0Xfg4HJLtWbrL28dS6grLaZTEeFZ3aTvdju6pgt2WZDJlXfqBWJNe
# DATA kHc6t8UQMLeb0UjNb74fUZuOw5IEXViaOyw6wmCclVqV+vFJqSWOMA5Y7ZTbZXq/1b9FM9V8iEVHuW3mqYJZfUD70PPjRO6uWc6q
# DATA FJOTb8D404uxk+jhBZYHsrUA8QAWzCJxWlUvZtx4cNEWN2LkvQLVjcZsLrWllaSdZ9wpz95KHWOz4TotlUerbf2naOqfvoLde9RJ
# DATA xL057ySf8AZI788hXObdvmO2QFY+X0TJ8h7vC5gme+m+da+5+W6ShMvKIJmO99Y/d3c0oketZ9Vevr+MlhB51M+ghVewHZBiy3NL
# DATA 71Xv01cO7AiOozFOeQvg7P1wtseBGio5Cyffj5YlbxCORqjc+95DCAfQfyUAEeTnPWX3JBJgX79LWb1nRepVaJ3tHxp+MXNc6KWL
# DATA 0ch73duTWFSGYYqX7dMldYWCkisHVgQOPBz9FE0DlvU/9B7hyHNvSLFSb7hIiHj8kZ1qPpwvyVZQ2of68VQe1z8cqrzIpT/dkP6S
# DATA xBu1ZHIUD5YakGWyBVts1qRlgEPiq5EMl3uYPO+boogghfvne5++8h3x/H76CgUN0aJoBBhsBXer0xl0I74dFoIcTk82hinG6IXD
# DATA nCzGe3F/P0vNB4txN0r2OMxPIS9Iv1Z0buYe7atNpHsiC4fARReD3vTpK/h6i5pzPDnUx1zkjMsrWewXCaL/o4/eq8iOyx/y8RD6
# DATA DhU47w1o8f0E4XxW8h4i4EcoDHk0tBuSPP32KGLdjU9fCTkbwgp2/0H7Jhnhm44vWhPFGJd6o7h3n9oUtp5+HI+j6WK+t7ePNo5I
# DATA JdExGRVZpCgcEObJflVZIVHB+oYuBcwm8HI7n6YTbGjeG0yQcJQNHmBBvTEEQ94+pki/pzRbKIx00R3HVJAlLzrmYrtDj/HHCtRn
# DATA 6O9bsjFrTxU1B0TTcZoK/RickHi+3Nun8Ce44ZGK6p8jej+RAxfhcfQZRbJCD74d9oZ7avMnv2hERnMaiqgd9y4UIXxFfH7ymXrj
# DATA n0kPGKf8d49voDfq537ymS4lyn/sjocC6L6EL9eXrJnJ91doVBkt+lGqopF1iPQrvc9skpvf1SL6KGFr6xuido8b7d4SuqDmmXzl
# DATA xztfp4p5T5JDHYx8xnmjR4c6qnvZ42vKhusL3qeTcxVZpT/vkB2UALmLjGqa2u4dIxagFN/21t5+4P2kUuHP/dK6O0xBkQWcIpkc
# DATA D+5ercRIpHNZhN4te8Zkq9mHvpj19Wby3AZ+le9vqG3v6/e4H8ozEhZvaU/VdnacCSWD4jiqcAt/JP/mq7dZ8MrX8emDrILzLaku
# DATA NvrJZIp5eHMRysNUhiYUFCICWbEBPn1l3U4+O1r8u0SMP0oEuBgk+Kw+yO+6J5Zv66oon7yx66gyQTI1Xst+2RbtAxWXTyEFOibb
# DATA Q2qbicKmmrMhP3UEVO3RX8m+mxzRZBCmj8dmvGfeSxcLtUy3lg316tAcqFhfs1Btsnqj6o7OH5irZoTmb6onlxto1Ke5FRtjfIv+
# DATA XuzupWm+K5qoJvs5k1kJmUN+XXLR+6u/olijQlD/Nd6jP9P3pidR8iZl3p7JYmoIKYu46VfmniYrCQnneo0TE3Rf9dCzGgQyNV/p
# DATA 6IJdNVi8ESJAdN3uNPOxyWoip2Xf+4u/8PZ01G7f1jFBpDggUwVMvt2+rZKC+otbZFmP3vxnHAVpbvxxX9Ly6qtSUMrYwcqhzn7+
# DATA kpk7+LYvd2TBSn6gd6xmI5JSPJIyxA0mEPltX91TGD4kLK6lHMMo5YGDSl6X6JrGyO0IbdGqFEiOKcetDTj3EL0IcVTVlDJZB7Kf
# DATA r3G4UVkce/u377DN+Okr75hDYWgmr+7B7Pv0FWl6lP7vyXeeA3Jzn0/fwba6vWD/VST4//yu8in9b/KWniVPp3N2tXrh3PNpxvKq
# DATA BMCHzSgAemj9e8h4upW/NXuXz+/693+wHtQR2uG53lgat8wAswOZ7mC2O5h93sFsdyD7hT6Q7eW2G6tz0M/0QW3jOeOfcycAR9bx
# DATA 7XszVt3DyBb3gTXRp7ez23lbMZ+Te7bOcz8vpxrPE26xHaUcf/E433mNetpiM9SLZIiGWaloy3qXtYInF8IRf8sfVC8uXkmT7k2R
# DATA ufKm5aSno6H82Hd+uLL2xWYq2QOFg//WM/yF08EZMLvDRXtA5Q49GCov2EPJfIlNxeb5megGpMOQT8TqGuWpDRc0LeTjyIsujWse
# DATA vLoe5iAU5uccD96lFE+TivfDWTThc74DPrtPD6nD/FxZPQpriFpHddKTbQgMfMLd9GawGiigidIN2FF5xyv4uLWOAJ8n5miTtUBG
# DATA 9hHOpRkZnr/EMWdUOJzuZjKE9+HCuHu9CS6z+pG8I6afFjOYDWnFgy3FP6ZsUk0HcPJQi+nDUlPNhszlKUsADBYJWRGLVTWEF/Ow
# DATA rQnBWW/OejvPesvXMKev4/R1Lmq2bTQQr0t35x62sFlyEHgNfJsQzjMKPE9P423bcIndfZ4tV5ez5Hj9g+0PLIqoLTn6Ghc2OiGx
# DATA Y9knoDNZeQH3xvuviU9UN8AJr0ehkCQ085zprrIr7BXj7R+VBm8i0lrYlHzeEIWL45D3GzXUZpJoxruPKtKz3+I4FqIqXghTHfBt
# DATA h4jqp0w8zQUTzVqleYXRFM8I/ay9NHzhNXG0qkjpe0ykzEOvTbnDzyIX4M13/IOg+tqtqbIKi/c01D2NLff4VXUTfcjuuiXRypKi
# DATA bHWdm2oVjB7MmsHcljwis4GfYEMiGdN7eU+wSqdaDcXopatmdkl6nviYXzSjcXouOXBLgsD8SeWWrNPaoWSX9A41c+WOZXCGmJBZ
# DATA HYAtTcVGozT7BaUKwi/GoHyfBkPqn8Vo1F5rq/1jjI0m3PLZUDQDbZyIHVnx7vb7Hp+JVWZBqofPzIb03sMailL1xETAjLQLyK+L
# DATA o5eNUjHEqcfBG7ELg942W4xG/OMCy7A0qMeJNv5/lEaivCMiNqL7E3djymKRqtciUrrOY8E25SiQWQLDgk1p9ESY18QppoWUpIl0
# DATA flrliu31EQT0rV4OY2A3Yr1MzjTu4KVIuDRefKvZHgCd4ewM5/MM54KB5CxnZzlvN4efAcXKj+lt3DhS0cwL+6o1ZGZzQbMRg4vR
# DATA eWNFxPvRnAp0ciTSdnnpRWGLTQcYt6ZKAjJTShQ9xKKRXPDPYruilILasvjasMb6c1rIWTd2inFNXGZGpBIWDPYpQW8xlOiyGPZ0
# DATA MMD2L8j0cV+QesPpCf3sUQnJcMl5XfGUcQFJS4rdMcZd9DPTAXcMnOeWfKX4rDg5+UFvHrI3826C4WpkRjqTIjtp77FTLuyRjQMh
# DATA zRPqsbKUYeQt85RBNkQzMjUcpbxdDJYOknhEtliqe7U+Fd6QejMuJU6mnPKhECYsKg43IplORzJ3EiNG+8umY7Ia50pdMIRVcN/T
# DATA SiFb0vlWuOSeeHtCUYbiqkQZ6zTeU/7HQRRRsvrxgKX9aHYHQw0Ch9jDiH0IVK3msgWDOcr0C5oifmET0PuYcT4ecwoRIFtWzKaF
# DATA Y5Cqok6Isei6i6VU6uUc9RmbRLck8qMoXZNAMStyVXhVUNVUdbJS2W95AlV4VLIRmiCPOkm0zohFkZa0HQlSXNiPcfZOBjqxU5WY
# DATA JNXej6D/0qdMJLuQbT8kH3begowJfuK+eFy1S5lhZ6jdY3mn2JN6Kq2lTgdxMubFkXVzW07Ux5Q3Mh8H63eGY6RkJhm1dWpBxnrO
# DATA Fr9T8V/L/ZQfXB3JFFDT8zAVW5h7J+99Le5JvSvDHtiUVshv40OmxnOfzWNMDcjwpZIOF/MY3UaYsE7XWClPsvqpdCjgS4nbmCwE
# DATA XFdTio2p/cvJ9ETqJ1oJNRH0kRBs1Ql+a8rhz7GvErktbZESNIMrgbtGHtvELrH8Cmj8VMrY0hCPDKQr4elCQsVN2Uc2EmWYpJCK
# DATA HAeksSMjXFGQzXXDPEWYLItqsmY+YcvKWna+2MwvoLX/6FHJMHTmR4D8JkuboPP/nf3y9Pen357+y+lXipHz1ek39P8vz37jnf4z
# DATA mDb0wxf0729W0Tn/i354TDc9xv0Mv/nm7NenX3n05bcGovM1BSqX+StAO784+3XJO/treo6ewW2g53xLb/oDY3z+ln4Qps4fTh+f
# DATA /UpH5k90y+8F1APYjmPpPAezGXTKOL5EHU6X/sxzotlH0ZTCSeKeNsEq3tsPZiMZn0fcI0bSN6TDeEa9xcjyRujOEauIsyjzGWRz
# DATA oelopMYneqmW+d0K1cFyogpPtRSH1snPb3QPctNgnXUlc314nazqmFth0mWXiw+MRG/a3P2efOcR/YoJOzyuqWF9qja3YjB1gJ0d
# DATA i+3qETtYe4/Y+kThlDIXIxu/yD04ZNIoyhmmQxpPOB9Zbj+dY6Za2K2s0ZwIwhxKiecrfJ3zq99mh+aalvW0MDvnJ8NxdpwlcB2W
# DATA gAbuXNIAeEmcmzc2+F/L2L/T0H/Rkf9mBn6pnqv5kDF4nr3WdR0wHisHGMWTf/Wa9K6CPOh145laSVSFR3mW4KUKfBNJ1qQqb0qe
# DATA ksD2kuFyPhxzKHLAhDNoVwSPKrJsIZI64hHjZRZYqYVK+hy5PVf+WTkmNwiPpxgVFGtGxxgvELgJD6f0oLYY1Lm6w8xeEGIRfD8w
# DATA I07Cydx2i/WmM8fYcYwdx9i5TsbOrqPKTtOcXa3kGzb5L2PxX4XB72g7jrbjaDuOtuNoO46242g7jrbjaDuOtuNoO46242g7jrbj
# DATA aDuOtuNoO46242g7jrbjaDuOtuNoO46242g7jrbjaDuOtvMs0XaCRnhZ2k5r0Bj0niPazura807MHc5dlXvYlenxu5rNnEJao17I
# DATA 9XqznefmRFF7oMBGONxI0etxoLUmy4D0ONRAgmGpDL/ezEN8apTha9BIrbpXD6oe6DZ+ozPy21UvaBaoPU2/0Wh3V0k59ZpX9zs/
# DATA 9jv1Yb19HASNsd/yveqP/WptWG8d1/x8FHpBv97trklEo13NEuEHHZOIWj6AoBP0G6vEHspYr94KhioXLXqOeWCFntO8BD2Ha6xF
# DATA z6HKn6PnNOrt8DL0nEY/GvgZPacZNP1W39Bzeu3uoN/J6DnNZsNvXz89R9XxMldjMy7UhKCjh9vcTescVTUeR0qd45NSmy2p3BpT
# DATA ozc83Jm0U3ybcnDbri0xMdRdOFpwNbgdO8RV3I6aaLaNsYoyPuSdHMOwPz05qHrwblQ9XZI5QA+369VXaLe7Mc1bsn6Sy/XCTbm1
# DATA MhnOCzCcww37AVZHK0VJWueplXXbLSGrrkYNbbqhZDWjbuJ3vitV9RmbKT650j7HRsxlnl2YKjF68gIrxFF2HGXHUXYcZcdRdhxl
# DATA x1F2HGXHUXYcZcdRdhxl5+Wi7MQDsd+w7oEa/9D+JnXnthox1cAlv5W4Lu4fPrIwPQ8l35AZtzkYnDoywbxKTwC/8+krr66+Q1Xq
# DATA Qz2gqJes3pjdog5o0F1s5x4qSNAHOMYlLZ9N+dGST+fotxajVPH+qzoDbx1K44NnKGuqUCYKZX0D/fD6thH/irLC2Mwmqbw4VZk/
# DATA mGdppt7x01fes07emWRQd6lSIBPdwjkfdwTdHUHf+Qh6/kCYO4vuzqKvnhrcqLf5LJxRL9TxXGuxxWnY88cCtKjMaaaWooRv434U
# DATA pjl0C5+IhrIlyEU80qTUnck5Ya2kwlvpCqdldz2DzklgfUaM5SzOpyRB6VVwoc5Ej6/LsouI35rDoGqX1ap+vbJdUQX5k1KDV8Lh
# DATA +sdMz9xc4e22kP+MOBwTvTi1snqzyrsxiFkaXT7nNd6tO0z3aT+1otAOixKHO9GhyX0s7rpJ0F11qRzW99XnzXfL8XpWueNPm+/k
# DATA PlfJzPaizfdJv83p509bROXloKmWcxc71FZzxxCzRcs9VxPgP7dlXbNf4K3nrk7PA+STzvNinhXENtmtb3oBsaq55iULzo3/+If/
# DATA YdJRjLiV/zOWKEWfMwpnmf6qWkrkPWnJAhIJsNGmLMUwgRI8a1FDrTSmWshQpnA2ozrJ+rrUMaP10SR2Mpfj/9BjnUP/SOvQslY1
# DATA L35okdkTqtzqsLjyedktMzv5rJtGdrDaOM5wWSXF5Iw+ekkX2BfMNYXutUAARdXWCxVRVlEvWkB/8783F5Cu9FI876IYqCKnuoA+
# DATA PplSG02oY/P0Kb9UmSDUJy0m8ETSkDSreO/SKA8jZzw9FkEKSgMLDkDY4CjibhUFJPuHVTlFWt1CldaTl4pJwY2Vi+kWLlosf/e/
# DATA NheL6mKkVEQOtDdNaDJiWs5ETYTlMk9zuqzpyrrK8smbhWhYfTEdRMF3QH349EQVUd6OZGl2Notz46B1OZ7DiH7yUrJTdGMFlfXL
# DATA F+7hfrO5pHQfL0X1SZiMPd7dlXVxJ7gmcJz+MbSwqWSOqGB4/QJ9XSTD/aQvUhoRq8dCZzqaAIIjJaBmA92IyR3xXDQ5sDvW/pmp
# DATA E09ePlkybqx0nmQE+n/+efcR6E0MslEiQ4KlAz5mu5rildxXljY3qXDE6uWhN17Q+DMKE+yTm0E+GRnt/ViMRzXAkIkEhoE0G5T4
# DATA k5dELrrPQ1P5+12byr3pYO51Ue1DlE7WrWGM71IWjaFlA82YHo08mBywInTY/2mI/TmqxqcorITt8Xgcj3DeADkFlQqy1D9fxKJW
# DATA AxVEFlaRAtSK0FfQVHLJuFQB5Y1A8WjaRqC5Itl954Op9j1qTSGefSif4DQRKiMG6Cl34rpglfDPk7CDXg5xFwfndq60S7jSnOfs
# DATA JfGcXZTX/UyoO+b2X27HdsucmwbSObZqkkV5xE6tjeTuZ1QF8jkSTTtPG9re93gdFO/VVnLlLO+1MqKbiN6rKVe3GXVscb5gElTx
# DATA fCOJzc6kkviORA3yZGocF5mTSVH7lEN4DCi3kfnLCrrkLVLBl0IWkILBzghJQlrUwl5Ta5Q+N9fJTE/zUlrgH8DTNTkCNFAA46Lb
# DATA Y6TALWVBDb5RmlkHRk4UZnUmKmoriXrsMyGLdS6lhXkPrG8PG3Ght3mcqw+ymU0yi7erQhN1kjV40S7UuYUcrrxMxqMdhDMfnfm4
# DATA s/lo1zW3DuvWYZ/QatxopF7POuz7wv20laIz4uHTIVXcBCWc9/6gevGxwdwyp/opw2urW1fWC7OFpGx5bNPaor28Ya/WbLq/4Ggv
# DATA LCVseirn/s35tDc9UXRTFt2sm54res+KXsGNK6e5UuBNVogpqlM/7nN9kIWm11/T8pWqWNS94JfLnlNhiatzppp0XlwExyFzzd+z
# DATA LSpPc++pU7dtKnGZ6VfvQBHnTQXjZa4BPb8IcSw0zZmEOkNPnypLdTqy3xLN9HgiM042wSM9kzIQSWo/ZrVqwaYChUbP4Lm3dEeC
# DATA vsUenj0lEMITAGOyq6c+gSUufY+sO/bFtcz7yikmEO7GAo164tZ0teCyeeN6p3FW17K9heB46j6KSrpQwuczwF8cK9mCA7IU0nSc
# DATA YwP+DwXx+/b0G/r3j6ePgeF77OEbY/m+Bevvm9OvAOVbpQP+79M/MfHvd+rux6dfewwK/O3pH87+r9Pfn3559gt69g8q0K8VQvDr
# DATA s1/iGv327dkXHn0BkVBAgCATIg7yHICFzA38k4MBPg9Wf67vHkQnZDvwJHoWQrpWQQDQq48HkI/oQrJLY0Co48Oq7F2F1Z12mXmg
# DATA uueu7rR0n72Y8WvQhDg8MjJ64j+J5ovZVgTgXUhdeP1Fis0u1J4dADBn7+te4qb5f6vFcn30P7awmLCS3Zqrb0We+a1oGc3iiKwN
# DATA ff/b6oIHlSEgtKfJFWMAWT2MkdCLOY//6owWNTFHAty1CK8eBUh9DRbBqc1P4gE6HYbBM8QZ2+WS6QNo6ER8dllMeRisqIXUufXm
# DATA 2MKwYOl/+TFVm0/03hNd0cSlSpY4M24wjYuPJitYwN2r5WZbZ6XhPS044O6JcZBAZyFcnYWg0YCXMgxeDifgjRkF12AT7GQSXNgi
# DATA uFmDQKpoMTuMGfDMtKrrQAJaqVbLXxuiqOFi7L64v/SOkrC/CBX0L81WHyBjmF9jY9RgflFiKZs+sTR/zK4nrLWxLGI6i3oY+Y0p
# DATA thMc0IzrrMxNCU5lHx1l4AD4Mq6A5emgjMrJ/SzVoYoHFVscnw3FcoCPjgl4Kg6KrYbkzxK6lPJaqiptZb7JIiFHlm802VfxPogA
# DATA kJMLsmnv3gJmSDJdHA29xYSKaS5n2PnFqcMIOoygwwheI0Zw52Fop0nSRQ3qG50jXGaKcJUzBEcVdFRBRxV0VEFHFXRUQUcVdFRB
# DATA RxV0VEFHFXRUQUcVdFRBRxV0VEFHFXRUQUcVdFRBRxV0VEFHFXRUQUcVdFRBRxV0VMFnhioYtaL+wL8kVdBvB1E9fI6ogsUV6J2Y
# DATA gnl4XqduwfNaVQPPa+Xztd+L6v3BGvpeM7Dpe/WMvtfsbMzbrGDGfrXtBX7L8/261255nUbZbwSeX/epvOhq0PLa7QKWr9XstLvt
# DATA dVi+XJR5H+ZqfOmFFvLQb5n4NvKAyWrU7LXWPB8EQfZ8rZohE9u7PV+TV6r8agRZfu32fL1hxb9m5feO72+0LeRjvda66Pv9pl3e
# DATA fhb/2o7xt+uLlC0/Xt/t8WbLTr4Ne9wx++URlfxm56Lvz+dedYfXXwQSKY1EQyKlL7Mgkb1W2G/5eUikecRAIoNqrdvo5CCRQbfe
# DATA ajYySGSv2q/2BwYSWe812+16Bokc+P1me3DtkMgJ+vNyen+ZrXPIEcrj6ArWHQLL1aFtLrYfzGu1RZgzfeRlNJvBtH7NHhaV4XYw
# DATA FWgX5e17KxT7Tm3l7EaszEVUL3ooLqKUoL5HZcnDXXOt0rSohp6dLeo2T+9qyeeNnrVin3zO0VoAOm7ZoaD2I0g6yin9MI4OIHq5
# DATA mdJo8qFUSO4W069YyKWt5cXOFFNkYg+uVBMxn4JdcopDcBRIR4F0FEhHgXQUSEeBdBRIR4F0FEhHgXQUSEeBfMkokKsQx3F4dBum
# DATA HvXqOGNGSb4lX/VJFmSCQi6+bysKoFW9Sk9TXXgHGyL3/P1XP33l3/+hwsTDu2t1BviZPQk/nMlhA7yRgtk34QQI5/98KeG8iRbP
# DATA x5fG4WQxCFmnX051yXlEas4zOfqGQ1WhIBeiB3QjH/4kcyCloS1HSMyd0XGn793p+3NO3685wuXO4ruz+E9yFn+jHue1ntEXRcQp
# DATA H0TOjnvLsPK60ed8+vIxN6HVKaMdZFRNFAZ8QFZZnXvj8b6iJOoWOmEHSCbop4Mw3Zq5YBQtW428kuQ4nsi6V1WpTvIqkNKbxH4b
# DATA /nUzT9EMynZVuWi8rUBM1O1rJvZBY13kAyvq7VzEq5XG5qib8d6Our6o6tFePzpKIpqqn5MCKyyTAvuaSUFzbfbX7Nz3gy2Zv1Gh
# DATA U7cS1GjpIJ5XdU5rxGUeIt2ZSGvWR9xzZh/mTfP1TYZeFePIeneZNXL7BhbZF/l8Ke4onUtXIk8KntFUiSwMvrm7FJRjrl/SugOs
# DATA X6FDo36EjEBlIGK+NxOzoR9j7sePQUOYJTVOwqUMPFKcPPanWljjaBHSiDOPIpYGV8IWn1MHR+YXjtYrUZA1MdpBwPPFO7BeGBWd
# DATA Ze0s63Ms64LR5KxqZ1XnrOrNbKVnSfkq3wpCk19G/OpH4O8ZtSOsYmdaR6wnA5d4yeg3Cbo4GsfpjCVovI8NXYWNd9bNieCZO4mY
# DATA zFry9J4NjErRDMv4CT2C+lO0qPMExxWxK3MfDf3vxEr6aDhN4p9NjeSNUvAPvTQcgK8TJWQUsQSTKZV0Ns0U0lmiiEWj1CwiCtMl
# DATA j7zD6TiCKA/PJsjuKwknQ6R4cC+N1jSwxjAhuLNKKbewiqDUwLFVYcOUIWfb9CMd9/cgzJPvALF1Qqn2gAeZdYjGJlpMQjZsqF5V
# DATA vDfiyRR1iJ7RmF1tCEyiB3M2JHlJBRmk+tFpCreV6mGVCSRVYMwvs0Ch64yJtWn7SxuMMJoe6RR+hBPNUm5SrXJzthgLslD/iDOx
# DATA IsNdEAmv0VKp5XOPn96XmpaNG3pTpMi/pqz/OoBUOydCK5Iy9JRxYR6fBQNuG9k7T7cl6kOR85JWES2VZBZG6tmYuzBJo6iCifxs
# DATA NysPdgBmxmk4N4Jh2XhEeUEVltIoE06lp0RZhl2uI+wv4aqMIzSJXaGXKXzjHJsHFMCcjMO4DxpsxXtryk0Sw59RJoMInDIYB+j8
# DATA Eis2KwQktqzO1X01cemGqrAXloK+WU8xTFJzRQaJpVzQIvtqcpZ/nn/MT7304lRuWlXlKZDqz7K+jIkFUnMzqL2S2X+i9/mGPDEK
# DATA lwodnjdVUuoJr/adAQ+hjOvpx2Ppf672DdimeOcDPXYgTbNo0otHV/sW3sP9tm5BegnN7kGv9n0NAVgMIrNniBoe25ITam35d91a
# DATA jK6NQfviza8cidZNrXaXDHYTqRd+InVR9OyzJSFs9vReB8O0mNlXTjBdo3R8Pr90lCMoiAYwuyHzusJb8LrPlo7y8yghuiNuwctt
# DATA LNdGeCa3KvliJhuVlclxNu0teUdQaM7mNJiFeSEmwNhqZeahPZoC2/qxotqKSVM6L8xKM29CwZOg7W8R0M3VWrJejqPzhaRRJ8fh
# DATA TIMcdiqDNSX6YRKxRz2nhp1GaapZhS+R6ZYRrrrh/SjJ4a3+6fQrUKfOvjj9RjGofs+Yqy/P/hvjqv7NO/sbYKZOf7sKt/pH0KoY
# DATA SAWO1Rdnf+ed/u7s16d/Ov3q7FcU6OOSd/qvdMsf6fsv8N07/daEBmrWZuDVL8C1ov86ptXzQLKlOozn4WygCsYS2CHjnmWIIGsr
# DATA 5pGgD9cE5MpV54Q5mbg0Juy04H5poMA8fbk0RR8n+2uFkUc9R8qerq0IqzewgRbtJEJn4QBWtgEqncBN06uKJXJ97CpIQvcL712L
# DATA rOIqZm58iyvc9cCqaNSbqU2/qKXYJDzth0veR0j1437kgFXnlduVc6reQDPgEphFCc6KsmI9juMNGLAtpy89st2hZaJWQawteHq9
# DATA H2L5R0nUjyN4o8EooD41SuDtypZTVL8YT8gcWkgOe+NFKv2ZmGFLoXr34lm0QrHapaZutmcKTe9p0at2SYTjVjkr4NJWgMZUXWLw
# DATA fyk8Tzc08F/5uL/TsL/rqH9Tg75UxnzqzSD/tBrLddCn8kn0htFoBuuEDA8gmE3ksgQnw+V8OMaKrCT9QIZaCL3jhMucPwAtjWyR
# DATA 1VHqMEEzepcM/PCYxslUZ0ci0ma89QBrssmCtRQp/uPYcIG2s6fU7gh4mCIsUUd8pksGYo79hsFcXByWQcB4Ih4LUjEhymj//Zx5
# DATA wfsA9SYKhQLil7CAAlBT9A/2VMDO02vki/kU8lA9JnU5wJQDTDnA1PUBps4bR3aay+xu6t6g1X4Zo/1qbHZHknIkKUeSciQpR5Jy
# DATA JClHknIkKUeSciQpR5JyJClHknIkKUeSciQpR5JyJClHknIkKUeSciQpR5JyJClHknIkKUeSciSpZ4Yk1azVm0HrkiSpwWDQ6Pee
# DATA I5JUfuV5J46UnSlB06u12p+X62W/3fb8Rr0cVAP663s+/VPvePQ1n0O9qN2tNVZ5UJ2WF4D6VPP8antc9gP6p66+FkBQlMnVXncd
# DATA CMrvSMCU/pgGbo0+qlnopVqjaRW94iAJlCgProrqYdSIViJab/le0KZkNzy/Foxr7bJfb6hvK/GMut3B2njWVutXteHVG41hs+q/
# DATA 79cDr972hw2tF2cxsBr1IFoX5GqNbdYppjX/x536uOoFjTL947fHAb2GiqWNz+WgTV9Wfyi8tN1u1oLelpdeBHUkLUSjjqSxWaij
# DATA brXlB/086mjA/7NRR/Q1HFRzqKOB3x90/Qx11OpSVoUGddQPe41OI0MdteuNqt+4dtQR7zAps+lhs4RUZPOzTx8joSf/pWZuTwZs
# DATA ppHMDLZBfnjkyt68A30o54RrGiecLL2tAoqssFcd8jzCyrY5eii6vyucSFsaQTEA7wLj9ZbHtg/eGyFEVgnavkBPTOjN6SkUbgul
# DATA 2lJFm8+fzclxJCFHEnIkIUcSciQhRxJyJCFHEnIkIUcSciQhRxJ66UlCA8UR4qNXlODSye3B9+TScNmX1UPAfsi4KaXmpzRki5Kv
# DATA Ls3VZUQ9srqs6UPvIFwmCA1epRw6Yj7QJxRDuXiSBxGp3+9R8PxzuvbndycQRYKxQO/j+5Zr7/t4Og9Hcr6P73o/nA8r7DfYG7x6
# DATA 8mr66lLdbHOGspMs7qi0OyqdPyptnWtyB6bdgenNUn7PwEFqnEkdZNU8XHohfs/Jm89Z+UTqM0rASISj3pTwM2TzRqPpyfazvuP4
# DATA AR8/niXT6UCfP4bOuGmoNP5iK8oiidIn0DanETFZIilzyhKkTx+3vOulixk61aivWnScGvIRWTYKbJTQgIfaCTm9UTzHIs6UJg8p
# DATA K2ELyKSXLMbdQ2jDxBM+j52aQ9UDOHuP+fzuJ3Dh5hRMEtZ0FwXttDed8hO9xQwy23KueZuC9puwIZKl7KPzeIjKkjaAyDpUABEk
# DATA l+okivqp7s4kvek8EXOZynE4HfX5rCtiTomlOTDLgaNUBvjtiKI8WrJQuMk2U3airMMy6TiVrlXROQ2YyI2mcySdLnWnJyMvHKVT
# DATA Phi8VSL8Hare3HTk2Da9NUqswmPB5i5bm5xd+uY41afoT1AX0T2zuM8I53vRj1c8VlTPevIeNqREkEePR3wyF2fj04r3Jqs1c931
# DATA NKAG1YEij1CR2rCPjUAcljmGqFT9w/l5ou6ccxznExpIjK4gtqPi/LuHozR4GTWdcMyvo4GOS0dJwvcWcylcbKuZqdPAohNvznvj
# DATA yihWFC5Ui59Bpp7hOKlRNL8v4Yl/hUMk03BkZ0lsznOHyfhyuuZviBA1so4a/4WFzdEIr1rZ/CNkPgpvAOe09E7XIGiesS1F8AhF
# DATA wYaol+kRXIOmuVFmZKNmotoeulmMedcgcX6Xu31jKyk1iZtTAn9xDnJngbgZhZtR5GcUxSrlphVuWrHz9GHj9OP6phX3kBUZDkei
# DATA o6cUz7w24E0gSsWRRpfZ8+XtHZ2HxdQPmA7LXMjoHNXLAEmrm7GemWuPbvmB/uLtffe8yNoPmgjnLmYUz/a6ONcbVpQ7uxJU2d/I
# DATA hJLRfIdYqtszxKv6njOpVqJmZ2YtT0jdEjVxetLPOa/kDpHUD5pYmguZXVtpnRfRYFtEN4JQZf6K0cpqac8vDVWaWpzmxY6MZuk7
# DATA 1LdQ6/COzFy85DXb3/VMvfXGZFKnXq2u7jmBf5pm+TSRjo4SdJT8lEZmYfot3Cy+kbsj/qp02GRmaiCnMavVxj3T1eGN0QNZM9FT
# DATA BiyDYVKPsApSZizPZfVlWsA2FVaZPC2rEJj0Z9MSiZ06fRBpFbQdKKcvju3t6DvO9t7uzXeG9gtpaF+UsvOUhVB5B3C2QXbVALUh
# DATA NCw6GGoPttELlSRsptA8VfnU50JWkP97xUyjgtDrVRONVqRy1/KMdhCvtfZRZxK2+BZBuHIaDkqGoMNW1iIdKgOrUE+xU1xKVu0W
# DATA f21Yu/NOEmPdBrsU2YtIl8Cojx/AhmHvv5znYtphnDd3aAKJWWC0btlFqWqKkKnok6qDDLyFS5k8eQOGpqWWR9VYLSa6drzvYc0K
# DATA MSf7rhBzkd01iyoUO16/MG1CNEb1soxikOI4GbZnW6tFLJ/KS084i7glwmj2O8aWj7VNpkz/5fjew0qQWqDT0+coL44a5hf2eMlk
# DATA ZFb9KI4KPokVCCyCbY4ovWxdvr402p0WOYgMtx44PBY76O9Pvzr9w+m3Zz8/fQzoz+nvz37NUB/Qg37ODJ8v6DfQhX6zCg9aefj0
# DATA m7NfAzf089M/nX1x+uXp7+jHXzGD6OuSR5++Ov26TE88RtAe3/Mt3UPvELTQRpgQhY63fElvoBsdUOjZt6h/BP0yXifm3kTRwpYl
# DATA WRDEJelo1e7UJDoCf1nLOcvCv6qvZnBPWLQ5R5mm3ngrQ+jNYSiqBpZkuOMIWda16hJumiS0rlyujybEGwKG05m58RN1YT1TaBBn
# DATA 3fQ78dx4gq+YJiRQY7YXxFdkEX1edo7QLiV25TShu56A1wECL88X3ciUvHjwY+yhHXuyE7zivT+lGjAxIEQqxGPovUPSA2sErOEB
# DATA syxUm11CfB7Jpo8E7sMx8xjFWcfGl8AaIRJbhAdtr5KbjZg17expoYO2J8FBg9xIf5GRXnOCLjnAvxyus5sa3K9lbN9paL/YyH79
# DATA A7tUy9UcyDa63lxruQ5QUJYyiGhRAOlqnOfwuGGzpt78p+O7MGnnQ06ME9EFCAJMzL8z3wRLYExbUVtC+S3jcEKpS026JbUmeMEM
# DATA jWfUhU3mO2GDYF/NcZAf+UAhDRLq7bJBP5blfr2whWBYTI4hRoYAlESSVQaJvBSgcska6afA/EwHgi7Gi6gievfmSHbMHo944FGr
# DATA ui80lBPqKLBnEG2QNxgkyDvtEHX0IEcPcvSga6QH7Tam7Ag1P9/mvWHj/TK2+5Oa7o4d5NhBjh3k2EGOHeTYQY4d5NhBjh3k2EGO
# DATA HeTYQY4d5NhBjh3k2EGOHeTYQY4d5NhBjh3k2EGOHeTYQY4d5NhBjh3k2EHPDDsoqg6qg+CS7CC/Xes1qs8RO2h13XknftCRSTLv
# DATA IsyzZvqNqD+obmLN3HmtFyew/wXsE0hCFNinxSINLG/g+4owlLu9Wa2fc7vF+aGwPbrHo9/Kfof+VunfTuMHdH3kd6p0rekFfp2u
# DATA NcutTjmoB8N65/0AwKJWe9iqj/1ao1xvDJvrYlIPNkVcAYxuHeUqUD3wERl6w7jse9VjQfRsycZo0O001yOSqivVk+LcCKrDZr36
# DATA PlJd7zSO69VxvVov16v0qYgg6oStbnNd0MHFaUBS5zUNSJqPRQOiZPRatTwNyG/V2vWOTQMKqvV2o5+jAQXtRq0ZZjSg7qBf7/cN
# DATA DahRa3XbUUYDGgx6g3bvumlAyihZ7/jQaS3YWmokwsa18nYrxKObMexk9xbBP2aitG5SpN1omOuW6pU6838C5v+srkc185HSxo3V
# DATA TYvtwgmhHA+T8hGmxuBZVPvRUclae7c/e0Fn9qD0nVq10Wp22e23X9ocUueCQekop7Ood1EqkbZ54T1cMamsFbnNi+NqKVx8wuWU
# DATA fhhHB/0wub+ZPZTlcMmO+mabo2D2Sh1i28mRhBxJyJGEHEnIkYQcSciRhBxJyJGEHEnIkYQcSeilJQkp0s/H1rGu7Dx3/hxXEcMj
# DATA 3CA55U15pOlC2BGAZgQ6T29cYZjPm9MxC6CvHPLm421YShK1qhAHVaYTdXxNC9LmD4pJG5WJnD5p4c44uzPOuaM27qizO+p8yaPO
# DATA G8UHr+cI9Dsxa13wWVp2QRZPz+qj0M+a3MZN6HGrwQVVh+qrkgxHKvd64/Mkms2zpsPKrhiR5vZabe6GLdLs+9W8THNji9Q1D36Q
# DATA dFG9F194TWxZo6Is92QC1/qh16bcmdoS0k1e7vmI+j6FF+J68tqtqRIJXPNEk7OLxhbvljdPovusFXnuYw1+kW0GjGHQsHxy/tlb
# DATA kpodhKrf1vUTVdZDlX1+Varfj8J0AdFoHKzthUkmUH1vLpJ81JNMp3O5QY41Q9YnPILYM/xRJzRmVbwf8eA2io6p0qADRKc6VmFz
# DATA M1ZwmmlihIeSKZmTFe8jXgAQ00geYL1FJexHw8kSBU0FEc9z8tWAaeWO7cs5Ui9Z4Iw3jlyHOGAPDUcznkM/kCw2qrNc+CnNzhbp
# DATA LBL9Q1bMDieLAQbiBHMpCRBcpH48GODKost66jHGaQqMsTvrbD0lQkBJmO8scP2inPN18tbOfLXMV2evvhT26kW1rZ+yZA+va2cL
# DATA sNu1re/SaMRGIxuQbMemmRQFcxTSLRrXNy3281zoXVyHrPVqvb5yaeu1mk6XlbfOFv21OSYWhbJ9IpBFuc5lotZs/izJpBGgJi8F
# DATA 0esq3huiG0SzJBGricIJTJRPICIkci8pBjfGjArBkasbzCiyumIt/Ew23JRsHjLq7tMbNDHkYhXnh1qIxag6GXf4y6V4kssZZww5
# DATA Y6jQpzpvnvPm5fvOjVbUUxY0ZB4wwMXT0Uh09ovAbtVOwjST8Kt47winm62kdfJ8OS2/WTLtRX3QuEWKbpp8vojEl/MkfO67sYE6
# DATA GxrvnEZQzQQcx3NBTctI6rGWC8dgwY38KFwc0aj5EQ3DmhZY4gDELJHlHoV3QIcRDgZwirGrJHN5mnH63QnG+7nwaxeKFhGNu1Ef
# DATA Imj9qJvQiCxUZB5CWQQQO5S2oqxl9M/kGQUHHFJVgB+UNQWVaZBq6wLKcfDXJOIsVeLTZAP0R1E3TCree7CfEE2qpJS5oQKB9UN0
# DATA MEAidEcivDZkYbx1Qob8MbVUC8Ulm4J6/TkVfDyAzts4wtpf3NsKIx+yqjVXnskcHhz2IpskfwIox3Qw8I5oyNJJlH2S3mhBmdoL
# DATA odjI9Rh49fAkXIpjSsdTlWGq3TqcfTwOUDAq5pQvqShww7/EKtyHStYQUpgJnyxQFddU5xxYY476w7wRr0sRiDZ6nVWqeaSRsQUy
# DATA 4cwHz4SqIThlWhaZMVNKfAwyCcs/xSP6uaT9UJyADLbTC5NkycqNdynPQvbbqYCEMC/wOM3xOQ5Zki/LpA+imFMlfmKlfgmX3NF0
# DATA 2rfc7fLWKTU0Gg0H0tbyRXg52Dfa8pJVH6mPef3CsG/E7aph32KXx9LAlX5hPAE4PupfA/T7DTDvlVyo2jpyDYzvTwoqpNfyJoZ7
# DATA v4emIX0MjWuyLScVYs7Vvo1PAX1iKIlYIZqFceLdh7c4XE3ddRLFX4ypjgWXmYZJ/wi+dRsv8z8VRuZbhrqADvOVd/r49J/Pvjj7
# DATA 9SpP5p/ovt+f/laQL3wXk19Ahfn29I/08UtmyTwueYYv8/j0D6dfAlfzGD+V9VOPPfr6pQ6KbqMX/uLslwouQ/E4+xuPGTO/BZsG
# DATA FBoHlXkOMI0Tzexa8cXNoikQ0GrknovA9Jt6viZ+jyPeto1BTkHDWLuX5YUzcpcZ+Ch6eihcTPpbKTN3+ZbszY4xk5vNmZ7hpikz
# DATA q+VyfYwZTqC56/sQEqe8Hg2K9/Wh/WyAXtjvO0/C5VWiZagNpGRjJyJgTjMNWGM8E0NBOLjM9qK6cqqM6YT6MZnxfGJPTB0yX/EU
# DATA RO7jBx7XC+8j3h4gbtsj7I9ct6lc2IfQaNdK3yizSTRnTXPs/aAxPF1hyGyreZvtlJU29LT4Mdui7+gxbkh/oiFd42QuNZK/HD7Z
# DATA mxvFr2EQ32kM33EIv+4RXOpiMdnZtsmn2GKuAylTTGhGljGaE1nMKTejUCFm4H5juQF4uiZUpKms1iIZhp8hwyrQE8dxwrgYFJbG
# DATA ylDKwxQXcWTcEIWxGioD6wUgMktYW+zblRCPZJsZpgn0sTsSj9tREvF5AMl2vdVN+dZp9IcUAn8/l0dyiPGfsySxbIY8ZiRKHCzG
# DATA wWIcLOYaYTHnjBm7IeHPtWxv1Dy/FKf6iYxzx4dxfBjHh3F8GMeHcXwYx4dxfBjHh3F8GMeHcXwYx4dxfBjHh3F8GMeHcXwYx4dx
# DATA fBjHh3F8GMeHcXwYx4dxfBjHh3F8mGeGD9Ns1bv16iX5MIPBIOgPniM+THHNeSc6jJ0ttarnN1rDWqt2HHTqP6Dv+Rzptlqten81
# DATA OxuB57erlKGt46De/AF9zz9HdbPdVVwWLkspKym4pXBYgpyuRL2TL+N6vRCRbtRpFQMMgtplA+xXO0GruRJgO7jaGNbq/tXGsC5V
# DATA 5+piaBcKleUV5KFVKBcMcEMpW4VyJTG0C+VKYmgXypXE0C6UmgR+dS3lggGe31KuJIZ2oVxJDO1CuZIY5gqlUb/alnLBAM9vKVcS
# DATA w1yhXEUMc4VyFTFsBFZb7uRL2a8VQlQXEpX7xcG/GdUKKK5mpx7W18LS1kHHGo2aBR2T8BODBLOMFB3qCj8taDxZAI12xwqg0bl4
# DATA ALkkdJpPmITdArgIz0xsNM0zE3PP4pmF9Wa9FuV5ZgP+n80zo6+daJDjmUXtftjtZzyzVrfZbDQNz6zf7PlhO+OZtXv1MLh2npny
# DATA eqgNDWYmJM54siXZQWF5L/QitZmftXmlcs2ifz7kIsfs+xEZsXFYkpgU9qKsCc52RPIiTz50te57fjTM9GX9Ljl9O02Oj6Ldlooa
# DATA uyxOW6EWV51tn4muI3m3cyAT+ZXVQ79mLRKre/0g74XR1ZX3WA7D/vSEF2Kw4lb1dJ2z8rbDDgueFZvZ3Ib9dHoSq3K7upmBZufp
# DATA OR4NK7cKdZIny4EDoTkQmgOhORCaA6E5EJoDoTkQmgOhORCaA6E5ENrLDUJ7qGp3TAV3W6HM8JkSXeIkqYs4uoeMkNtFdfM2dWxU
# DATA Z/ZQteLb1cP4NX7iMH711f2HuMi3HcaDvZN4QtYV2WHL2Xz6Ooz4jwDFGP+Yw9l/qFvQ7DaD1hgEslcPOvVOsxV0mrc4Svvf4z8q
# DATA Ct3bsAF/RLP3WiAdr79/2J8+lHcUX7HX3T98xLKZe92fVD+7c5vetX8okm+48F0O+lX/8FFExrrSgrPiIvw3DnBPxWOf7lbqo7MF
# DATA jXqq23sk0UPluK1+/uk0nuxxb0U5CD4cGsOr6kdZoN3bC0tdKo7w1W6JrMfMklepHcW3N1qzoxgFM4rtCnlbmgeVG71J0kYzR7yW
# DATA bXyZEeAAOdr9DFsJJv29Ubx/KHmU/51XpWnirrriO351P38DhmAVnzdxb0VOT1Nle6SRdebop1NWccoqq8oq5jCwU1dx6ioXVFfZ
# DATA KIp9DaorH0GOSyuAjKas98GaXUZ45ekKed0EnY5NAboqniBvOuDEnIOlUw9lPZL6nlOTXSHS+RaQrmnj6PwtMDo2X1D18QHzDxRF
# DATA AUan7slgdPqhFUZcU4J6ICbSZpYcj0lvw7t+3p2+qAGTBXrejayw+/FJNKJO9Jx7g6q6d0ImcOHe3dF1XL3RyrlEn1tq3V9qRoOM
# DATA RylZD1HfSO0ZeR0ysowsjpjvRakdJsntJtvDIjZeOl0kYPkOBKcC/W2xGqHhkPHpxGtBRuJEyfhQEpeeOnRvxGLonStqMcPaHVv/
# DATA h9JUo4IZ6UJhi8zOTWujriqB0U60uRdBMSQbS5zR6YzOVaMzsy6c1emszvRce/Kpaf3dY9QQR5Jd3ECOovobo9MAycZxL5laEngL
# DATA tlCV/l1IrWvSA91iVfvODIpZi1KDoYaUsJRcbzoeR0kv1mMgW65JhJUWbFzYWfuPUza7c0+8Vd0lfGYRdplgGDUAJWH/0mCKvRRr
# DATA 9LfUebdVE1W5Z1ET+ZMyTpXNoX/MDCBzhQ8+A50WcTgqfrLcIIKDOvJrbU/j8wUnSH3OW57WHaajtJ9aMezgNEVbAGtK7ou32YHa
# DATA OH+LDbhNd/WmIG5Qcznmm9/Mvm5+hisR7v4QH7ZYlzIwawtPXKi2SYJBYot5lyth7PmQBq2OdmZIB+qUDLuDPdayuqPy0s6LAg6I
# DATA d8OYdi7OYK5NyYJvD/7ji/+7aVJRjLbKWWWKKalKqiDJfCnGGNl3PDKByaMtSR6EaNpXht3V5/mid7ffhzQePS0soB4aG9V+nigy
# DATA PxnsFTzI5p+MjkxE0cRk2Kb0lor3RjjJqICTvkxK5ad3QITBS2pVGmQNJUgfO7lUvhZqzyWyt745e3N1UXIZ9rLY8JSQeTjS+XyX
# DATA eTI0SMxKkmt6Ys25FmITwDweRzaUbTZa8OyZ5pcLseiZgKQ8+t7deIy8GpC1lg4Bq2LTG5f8AF9n05RN9Ir3NuCLeE0/TnuLFAXE
# DATA Icmi5FXksmlvF83fzXmrWq7OVfT41PXO8UHn6VvY2xN6tX//hxpYSX3KEyweTMAzPwE+iOrWgvKOykKm+KnnU4F24LSQ9ZdeRHOQ
# DATA ivchddk09b4rFVuqLwhQzEni84oe3BuH3hv2HThDKO4SnkmrTV4V7wf0NeKKTOV/ZRX50lm8vYfIZfMnNNDSJIOCSHQeG3N2QA2/
# DATA LHpOGQsM2oFUv1CZZpKHsuKTSl8gd6OSwk8TKvQ4JoTy4AfQLsXJwJR1S0MTSDjRUKqSvIx+wxKKxI0z/SgWyVPwyI7jKbUQ9XAo
# DATA Pc+z0Xk0L9R5/JdFzCufevDWhSAZTPWXxjhUbK6AbANpw0imQ8h2Lx3FM8pPbhzctwB0xtObLuubao8gFFQxqosSK3dN3lE0l6Lj
# DATA LMRCYjodR7hwtIi448DT8UQmKtQvza+k+7j+we9NHpfARIpN1Tbdorg15idT6ZAla9Ebp4LQFKHkKE5odDtBKLoes4xtbBR+abqO
# DATA pp+olk+2IKs6453UNeG0IvXWx2pyR2HjifEUC7k8d0BPwdgJ6V5gsxYzN2+uyLKxba6YK5JZd6iBqQVeLSQs47eYipb5Ss1tyA1P
# DATA CqVyHuvpRXC5ZLMt53JxLpc1BAXnZXnxvSwbHSjPFFEhd1RgdaQc2awFbxTPccSZlVAYiQmKpRpN2AWTPcjnSThjnzaC4VnWKj+P
# DATA n2Qd/JBVST76cuc16kiL7U0ffc8dr2vLWT7rXL5cCEfSHRZxEitH0qX99qaoHfK25aSno6JUHjO/my1mz+WxBsxhPcdfOD1qJWYY
# DATA 3LnHNrmpIoAgh5OlWbX6wfQEOOSlqjuve3xhAe8UWVWve2/S/RF1pjCGYIRklvDrmITFY65wk/REZg9zbLTzeOmY9fdjRXTVbCrA
# DATA aEOyzcDHhXYZGV7d6YNohReVry3vxAzMZAckZceiN6dESrG/DEtONudyyjxum3L5j4yl/BcgJ89+44FIefq7069Pv1wlXBbu/FMG
# DATA vMT9Je/s53TtMf3329OvvbNfnf3i9Cs8gXsf4/Y/CAKTbv/29Hdn/x3wSo8+fEG3/VFudRzL58Bk81L2+yfqAKLp65FonpxzT1Dx
# DATA ZLe8ly5kwiob8plbKw9yA8aYwYMJewQmMo0aYMLKDQ5+MiwtDHnz/BaK5RsiAyaoDIewzJtw0uhvGmBZKJLro1fCDji2untV8ZiC
# DATA Lj8Vn1BV0DzxkaqSqIITeMSuFGjJuyWGYcr+GqB/lKNcWTAOarlrCV453vIu7NIjsVUMO7rE3WYfDjYNCDJ9lhjab8WDQdzDhnxs
# DATA W5YdN5FmgOtbJxGFQT8n4u5fIVruVAc3myX51vW0uJY7JcIBLt1Y/wRjvcZbXnyIf0k8NDc0vF/16L7T4H7hsf3GhnaplrlsyDCX
# DATA T63dXAfkMpdGTMnDfMKwrVQSgGDHs7kMhbMEXQ84dcOwG/PC3zzVpUZPHB1hgeU+VYNU5vFUj9UyN6bbMjKbEXgUU4XE8pcQ/lIo
# DATA /iW7Ii6RjYYJiGkDxX9EXT3OsGENRKEddex52+sKVlLVpHLOWJAFIY4lS6QgFOQhMgArn2l5FiVltuqoBBZj7mUPLTMBNyLKZTLY
# DATA NpoNjoHpGJiOgXktDMydB5idZjIXsIdvzrS/jGV/RYa9g2M6OKaDYzo4poNjOjimg2M6OKaDYzo4poNjOjimg2M6OKaDYzo4poNj
# DATA Ojimg2M6OKaDYzo4poNjOjimg2M6OKaDYzo45jMDxwyatYiZW5eEY3aiznMEx8ytPO9ExrRQb34joyzW8lSxViHDa/K75HgeWVZv
# DATA N6utNRkO7GYzGNbr43K97vntoaDOLPBYkUaWgcdqK9C3qhXXAlJtJa7V5qa4drvNdiNciWsQUFzbzauKa8eKa6u9Na4KZrc2rvVu
# DATA m3/Nx7XmV72A6u/VxLXWvpI60Oq1m6G/Etd69SrrQL11JXWg3wr7zdX6Wu9cZR1oNK+kDrSa7W6ruxLXRvvJ64AVHIVWb7aGzVr1
# DATA 2G/+oF3A41KH2mtcDmJHfamG2Em3bEHs6k3qNto7QOz6g0YeYleP6v1qBrFrtJqNVsNA7HrtXtTtZRC7WqfRbgXXDrHDHqqyrG7o
# DATA 0bVu8essWl2bbc7s/otx6YpO11q21NoUpyuHzOdUdvOlNrf5UvWcMAt0dVVG+Zr1NAMTBTXl6jRW6HDwqWHBSf5T498NFy6eUJ3y
# DATA 2kKGk8pQz9PpVK1ZR9m7HDFOVgzUIu7aIjCuvaK/YCNsziqBLbbpao1xfDnHl3N8OceXc3w5x5dzfDnHl3N8OceXc3w5x5dzfDnD
# DATA l2P1RoWSY58nJfp78pUP79HXW/pXAc2xsfnpK2+r4399cxISh/WYZMZMtl4Uj/Y4dCariX5mWvmU/je5O8dtEqz6QQHY1DeGw+hw
# DATA +zTh9vgEz5rAbxVD4WCsR1MeEQzuzOkguoP2mw/auwP2L/AB+4uqHz4zB+8zx9Z2NUQWeePTrBMaociygMDykL5v00J8uuf0n7MT
# DATA q+ep72SOyuvQRiyoEFyxMGJRx+EcVcS7CtDDYgiUq9SGUg7MSAt9uIA3hncweEcLQMG6EbPBQkv1G7oHNFnHOO29Q1enELnX6oci
# DATA E8WIBqWuQPV2qgWc5UQ5V3Ul3oDs5zPlOIfelQqBp1HnogczmVYolemi6uFWJaVCk4P32oZfsOr2vSmNdEN1Wl02v2rx7Q9CyC0a
# DATA mf4kOgkTHKhXgqIn4UiO5oeqgnojJIQ5CexAj8NEhCkk8vnz0POQRVJ/uJgjSeYQdFGjfDWOOpcNtWEiJcEUG+4gsAnDw5d+FBop
# DATA 9TBllQYlrBUynoZPq8fzLdF7F9SbC0QOvYiJmCWkoSsSBDBTKvwwUQCD6ShVPEZD0+FgkvveCXohji9O22+J5IfymjWZ+BKdWLdD
# DATA cTays5GLNnKhVjlZKidLdRnreKM1fm1yVd+PuQ2wkRAqoSetYEM5dt/SrrphTcSbgAOLc4chOLAekwg5B5XK7Xhg/ZjpncyFjHBb
# DATA r56HCK5VxZDdgRIsXicge42DiS+xSwgvPyfC+nkTYXMhi3BjfYQljirKfjHK1c1xZteYXXVRtfb4xbfEM7V/bjbnKcz6exbnYG2c
# DATA G5eNsnaY0Q3vr/e5nRPjLAATaeuSlddro23FWlUfHelGLs4bgchvLOJR3xrR0Fs8v1zk92UYltE9nPHRG17A1nMpA07m3otPiSh1
# DATA KEn+kB6KwOO66w2iE3Zps+N4bjyq0MFaIyR/lLBQnRn/J9GxZl4ZCbAfqX5dd4UAroXAomP/LBvkFe+/kqXQ53kP9YxWN0tmfx87
# DATA g0R1TTMyxZUtHSk3FkqRvJlND0zpaJohHLh4vmnK9gIb4fbo6oxwZ4SvOKpXrC1nhzs7fJtZ/ezIxqrBTjcD9oGhLdgq8MDt0Fhl
# DATA WuFxNtQpidJSpmLKQ40ROIVeJ/ZWYdRB4DOR7MTwqpyIaHMDAaKki1gwM3IYZJPm6qXpydlLuWFDAr+LSqFnETQ69x0/eRd+8oR9
# DATA qHhCvKmb7xR3skwh8GkLOVm7FS3nHyi2zz5BOcuNC2IkP96MkNT5KhDJuznPPVzaVGUApU0iFFMBmJpER5Rjxj/LflhBYtF/Bpg7
# DATA K/VZqpEp30i3TeYxTZhlBYLnyhXvzTBJlhBlnU7y7vEkZGYjW63zZKm8xCzKij2QiUQMPvPpRPvJ1eTBbqTZ6o9uItnqktkDKaP8
# DATA luSb/NUqinSBN/tywwzBODUzkSdihWZV+YLF/PbmYtaNQhWzcfpnSzKy14J7DF3Q76GLhZETCpM1IYtdr3KkFrJetABEKZqXXiTw
# DATA dDQ9GS1FEjphZWN0rhiLzFIPlTlv4EMHOTS94hMV4fak3Vgh5nqZC5bjR1tgxll/pVusoEeURHISgcVKQ86kr8TAuSQ1CSxrp/04
# DATA pFngmA3UQTRf0ni6QB7HynkV6pascGNmMs+LLjS6Zny01Czh0OD7ADNS9rmxBwwLhLEA1564bW5L6I2V66X74Hs798FUYed0i9B1
# DATA I2/C7O30/nKl/9VsGylWWDUiNM1GxjAax+mMta+997jHDNlLMAqTI8hKQ5lxkmpO/ck0kf5V2op0roMQiGS4Ba6kXa5P1bPfrf5g
# DATA 525VjV1kX0FeH0kN1UDVDzXB2jRJWfdGdznVxqLYofC28Ok4iOOgKBXfOj6awNUjE1FtYcKxwtLgMDqTWcJ69dTrSjFzPK6i7e2Q
# DATA sOeia33rQl2rlnWHYdJPwhM0EN6dMIoH1kK1cq7pO5T1EIXYFkqZA9l7sXdsewYzGi4sbfL0FvOKxy4/s5attgf0knCGPOcjoXo/
# DATA hfaQPVm5bk3hpUr0ZgHeT+ShffF9ihkCsxfRaB/30jwC86uzL06/PP3j6eOzX9Hnn4NnCWzlH+nPz8GxPPtCX1yHxfz29A/0/69O
# DATA vz77W8Zdnv01QzH/KEhMDvp3dOVXzM/8msmZ3tkvz/4GAM2zXzIdk8I+/cPZ31EQv6S/v6F3Ugi46ef0w+/pZ7rnn+klj0+/Ofu1
# DATA w2Q+F45SbEtDd6W6RVXzOOj0QHxRPIR1aXpQ4u9H2OwOL2oPyDoFajkO2XMVmimC8bmGHrxwvWHFe/vBbATzhTpTFBZirQyaTB14
# DATA Kz/zzRGNX9ISET9H0LR9qLrPuGmC5kqhXB9DkyuluQtbC3lNXXkAV4ibVLXjqbn9Hn/1INq1GEEk7CoBmnEqUYH3UHY2RjjzG4If
# DATA tIzmjp65S9ldAzmTV0l5tTweY6qL0EwFUN3TPOIjaj3UYz7W770fhelCLd9Sji0AhWK6AkqO+krje06ZM+TN41GkXNYJ+8vJQOov
# DATA Rqs4zd2q5GZLp9jWnhZRc7d0OKSmswuuwy7QrM3LmAMvxXLqjZkCV28J7GQIXMgOuDkzQOplIRds3Oaz1qaug8NZSD4nGm5qZhea
# DATA yBThm1qhOMucYzgxRorHaR+k4dzipWej/JcB+PTbkBniy9H4yvR+NO/B770rjjMb8S2LgSKXZsP/WOyEPvblQTUKCjUUX09C5JM1
# DATA OXuAF74pbtN+Wfnx0c7TlPeRebyHS2wR7VSkUQnJFX+UonXyRgl2W4VmGc2hNx1606E3rwW9udNYs9MU6CJG801OAS4zA7iqCYBD
# DATA bzr0pkNvOvSmQ2869KZDbzr0pkNvOvSmQ2869KZDbzr0pkNvOvSmQ2869KZDbzr0pkNvOvSmQ2869KZDbzr0pkNvOvTmM4PerDXq
# DATA /WZwWfRmc9AatJ8j9GZh8Xkn+CaFHtOw6PVEZqzDedlbCt2wk2VsUBcdKv4laOb5hZ3+IGqv5jKYgEFt6AeNz8ttr+F7ge/51Q7/
# DATA qTXK7bpH9nG5Uys3yq1O2Q+aXtAptwLPb9GXWr4wmu12oxPJO/JxDupBFmd6XxbnZpBFWciiVsVo1JrRKsqy1fH8RmvYbo/KfpWi
# DATA 1/q8Q5Ft1soB/dBsl32/XW6VG42yX+8Uaosf9SK/wDzsNsNBGKxjHtbXJaUuse+pGLcsCGPdSkq+jvfbvV53DZHRb3u1oP15u1mu
# DATA U0pqHa9KaWp7flD9vExlUatTCn2vgFYMo1a9uTZujXYrixsFbGVzx6oZ1Twt0q/36s1LkBq56WlSo7Rii9RIcel1diE15q6A1BhE
# DATA 7ahvkRrDZr/Vz0iNrX7QDy1So9/otWvXTmrE3vbyNpOGBlzLxyW2sXlIWzI2lBCpHPiFGXG9/V0P/5Kp4bG5kQWhx1triVF+ZXNy
# DATA R69/YMVv7VyCQ4SgsO3zr+JunoNo0/TQMsBzrlBV7hcDK4r7K4NCFvKkQXlC/9bk39xqVb1hsJGtxnfXEh7FWKQ0y5wvWy61FrDW
# DATA Ixw3ohrPrQzanlxfCyRTArv4dg6nUDQ8iy1MhhwH0nEgHQfScSAdB9JxIB0H0nEgHQfScSAdB9JxIB0HchCicd/2y8JTlE3HgD+S
# DATA NaORj/f0efeTSPkzGfe4p3CRuIAnJChU1Xew0W/PZyRjbyzsx1wgaq5qhSJXzg9GRGQhnqyO08tRe28WR71In0bEGTn4D7sojzwH
# DATA Mjt5406Hu9PhO58OLx7RcgfF3UHx7brbz8wB8nvxA2lCJRqfJkss+cdyyNIG35gjj5ZoKprMSA514tn7q6eecRSUe151dnqAUORk
# DATA ZhqOogvKZxtVS3E9chOnm6djuEbtc95OOXsX5WzeUcJVER8234f+Erf9mP5u0cymQXEu+MMP5ePzoJdt8uCCIpFvbBaJVLkpApFv
# DATA 4BTnAMe6MShlepDYLOOR5U5VBefBcTofXFaa8iwh4DmKB3KCeTpnCkTKQxNcUAjGG0RUj0YwiGjCMpWDx5wSTUR5Eu3My2bJmztm
# DATA ydtaE5TGZJ0hb4Qj6AqwVi9HlxoTXzBnrmUJh2VFvQG8y/Q0cooXSHheB+YcDc34Q02QrL9YTuYjsMlVZIxuBxfMlx9vzhdpUaqm
# DATA LPpsmWR1ZBImNCf1JjSn9dDPMBgU0q1YkIDMQAb/gUXDVSqaCKEMggQpc0To8wz9/fFSGzdPsY785x3ryIfTBWtY/HRxlOWHVpue
# DATA afXp6XiATSPANFAnMMP0Cg2CaUYKY9QnU4MGsx5l3Gg4XeDEW8X7GBMC1lZgpQSx645G4c+MUMcTqs9mXeEF8+fDLdqzulOVHKL5
# DATA tTfTlySHPkymx6gDlGaa3RxFBh3Lm+So0oSLHlQ47k68xQTJ1T0MBIIZiAos0wjK+5CK5sXlp9huPtqx3XClVsotFrKWFRnG0wXU
# DATA xxdQqhiJ8ZDwGVn4+0HF6vd1zwKl5Vi6UjbLbCHeUKoL9dfF/LhZKduXRaEhM7PdJNxNwneehLsZ9ws+4944mX6mJdt4H4vZ0SJU
# DATA Vt7Vcuc1atDFEtb7L5Fcs62uLVsprc2hciEc8bei/NnKvkipML0pdg7Jy5aTno6JOml854cr2yr1JH9VXc56jL9wanLj+yhH9gJ8
# DATA glkvrDjWp+pJE3jtX8ge4qPTPNw8o7p1z5Oc047Ctp7ZUiXVN2c4mA1UWwy1//iHv9dmBL9yGIiUnViQ3jwajXjqokATouj1fdif
# DATA qXckVlY4Z1pEHypsNGMZLsZdXVyhlwyX8+FYWbNssPLc4CiWn8XyYzEyTJshamZpfnm85xEiXUoauUS5lUSZ4JxRA9Qr0IIZytAV
# DATA J2GyoqmbL1CGGhnDkYlVL6GslhWMs9qc1baz1bZS39zaiVs7uYTFttE4vE7xXQY0DZSOPou5I695IT6nwfv0BeG3GQI45+fZay0r
# DATA SydiK7Jt2c9dy61pyFI/XX6H+l8++81XvL3e+DzQvX7UdGfmgllhkAMiRWS8nwfd28j4asXfvP6iNhTYkZVLu8TWPGyim10x8e1c
# DATA ZXTVxgv6/X2t/zufznNVYu+750XbBGKinV05J5urVrxrW6OtzFezYCa7UnmVS6p8xFs8TFNILUQUatid1+RMsIqz2p5sO9WyS9L/
# DATA xIKqmtHYrYzYWxLEE8KfxLZilFbWBdiq1D9Kzf4SND5j3L4vzlSj1MzI4ZNhPIqyfiKGWu0ce3USlrw1Kx3UmqNMvJnlgdUKJ0xc
# DATA 2bgiW9/I1C1UAb3TyusrVJ/pDbR2MLpUq++hVC3GdD+2B2fhsJ50L5xAO3hGCYhxTjFMZrzQy55joMjhrjwZRmLAZx0XUgahae7X
# DATA eGGLjI6Kp2B2SKERmk4XM+p6lH5wXlz6Fuf7y2I9WxAunqPzHMLmcP0DM7i+OvuF8K5Azvr29J8VmgtwLrC4vlwlcP0T3fYYgC5B
# DATA a53+qxUOfWLA1h/oHg3Z+ubs16f/Zihdp1/SjY/5Xb87++9M6MJJB+/0t6dfnf4rVZpw5IBbz4X9z8a9tXUDqMBkCrzrGP0E1zdj
# DATA xzCpNYU8OXVJrN5HPeNEVL9PWDdcli607HZJcUOP0NiHYRf9lMzWRQ2b6wzEzrsRZgjbYFuf0F0mQg61lTP9s57hpmlbhVK5PtaW
# DATA 0L4N/4m3ZFtvte78aUrFrW/MV7CrRGyFArbScAW1QCiJcXitc4rrytFaH4ZkdOJninWjWqpWqzxqUAZQF1XxPqQBxFg9TLDgSdcw
# DATA nGEtWO/8n4fdQ0RScNSpgVCguKIHNBDgbEGRoXVuddtspuQbz9OCZ52bAMfNcsP7VQ/vmpl18VH95XDm3eCIftUD+k7j+c7D+Y2M
# DATA 5lIbc0m3fXTPUhu6DkZWLuGM+EkVs91OJk26w1QtmvWxaNaFZR5iJ3GJEhoD6UONJqYkjGKwpCZ9/dpBGI/gr+yFYBUxWyifLIy2
# DATA ocnoMQ1weoE5nqQzJAkuUmohu9KyspBZMyCV91H8mdLEW9GHVOfgXqGLfKacT5uzf2OCFT6ewy6YEDULxQE77TMyS8yC1JwVpxTd
# DATA W5Lx9gCesrgfqpPskRiGUYp9iHE6xDpmCK9GT7grSFc8wAbE3jAahx7vfGcK14zHIofScigth9K6RpTWuWPQTlOdHc3nm5sFXGYS
# DATA cAVzAIfOcugsh85y6CyHznLoLIfOcugsh85y6CyHznLoLIfOcugsh85y6CyHznLoLIfOcugsh85y6CyHznLoLIfOcugsh85y6Kxn
# DATA Bp0V1OvVxqXRWfVBa9B6jtBZuVXnncBZnLEclw5nnKCZqn5OjqLpt/MZXut0Nud4tdapr4KcOgEjqVRQFlyqVW13Ot11cKmaBNKL
# DATA E5agUi9rWmypGseTD8y18zSpfqfWaq57vtHY6flOt9Psrnu+Xd/l+XbUbYV+MRPGQb3mBUGzTBW70eHqHYxrfqPsB77H18pyrez7
# DATA tbJfb5VbLc9v+3bQvGG0gOdq99v9zrocZFxYoea3Ol695lOFx6u96rBTLQRn8m4luM4lEFjchDQCS1qjhcCqNZvdVnAZBFY16kSh
# DATA hcAKKKBWhsAK+tV+PUNgBe2m3+xcPwKLZkJl+n2nSXsQ0FiZ91vlRhoZ8XSIHh+QM9wnbcMp41MnWAeQaNfKukC8xehhwWVijQEr
# DATA d4cFs9+Y4m1limcP6FG7OA9cN+fTXsI2ewlldRB+wjWLbc18IvILATJH9OyJjzLksifMMLhmxa6I4Vrr8dEVNe9h2ATtMs5jFR34
# DATA ja3pF38/J5/yL2oiOexXzG092fy8GafPec2GKdxmrJep4DvhuLZV3s3T+kJlXlcnF6NzJ5ccBcf5cpwvx/lynC/H+XKcL8f5cpwv
# DATA x/lynC/H+XKcr5eM84W6oE7IR/1Dm/o1x5IpZwRSd1vq+nSR9CJUEK5Vh/GAjUzVMO80qjB45kPACt5Okini+JayvNC8yOShPjo5
# DATA kj7ZvPZ2wZi25gRswpYwuSgJ/QvbGrkc9oU5ZgKh79RVfPoK2zVinnvvZEf/yY5epmv6gv3DR2yjP8xig62Wg3hC2aGoZiwjqnQf
# DATA jq3g30TnQ80VLtUSzjGOQzlDxaWOt3axR5nml/wiK35KUJe6GpyE+mBq7FPvBGcWlfVJv3EEqVpz7uPUTln/SL+8vs3u4DKk8snS
# DATA dTtL2f7DXGREjMrEQYs0qjfhNCDiIVb/4SNjzH/6igm8grjRW82FV6mvAoWNrlFrz45B3pIbdW7w2aNielVyTWXb2l44nesKb7dg
# DATA aDKH11NAbC9Lnu2JDd2bJyOa8v3VX8lXbAakr/t/8RfynR6lPP30lbcZ8fDK/sMNlrcyuqkrTOf32GLfk0J1EvdOTeFSagpOReHF
# DATA VlG4qLr9U1VXMA5YSZGI9VlK7vMQ1e3OB1qGm1PKB1kXkLaMNyfkLX12P1MekFjioW0P3uN2y9u8sCi08alcdoixYLW97KlbiKnW
# DATA IeSjsRsF7g2JSUkhUKveLm7/zIlNPAeHq/m/V0xOyItiXDU3oag1spaacFGVrE+SWJlu8YRZjWS7wZgxKllGB4SVy1JYwCcQMhsv
# DATA RMNhyX7qkhHQl8qoKg9XFIySqSjaW5oe0DgI2aKfDuYMV0oidqMzgUsBt9jQ93hhkPXGJ9ED9vEqZY1zOUYvxjl5E4Iz7pxxt5Nx
# DATA V1DKcZpZTjPrAlbdRtPxurS03hXBJqrYai6vnAhczTOyz00rNt6EyL3yLOjM1Ul/Te/E0Irj+jaopounDJfZWZYTWKeMHI3Yo80A
# DATA BKwV8+j2F3AxHaJPk08H6oKyqOVbSf6wW1zd9hO/FJRqn9GgqGO0QVJeOdXoXe/yJ66yeQSxucX0rdlDKwTggJENJ1OPt5JsAQ/X
# DATA xfAG97Bw5wooeKOYvPFhZVXn+dWRx5RH5KWUjbRO4mxhBM5m0mpKSsLsP4fH4T3pYpWaGQgr2g2KZqLygfXeTiZ5LTRRzQoBabFd
# DATA ckofiwZMiJ4JImm0VI5Q09yhcCUCXPT0CU538dDJmlOW+6/imeLCiEg28qI3XygK0yge4yJvNIJgFUTimHYB7a5UR6VQEbKpiG0m
# DATA Z1MLKa286xRzS73Cb1yHas5nas75svMvhoWaDTPORHUm6k4mqm2LOAPVGahbDc+nLfb6Qa6RTDDQzeNxBmW6J8ukLIBasiiAkjrv
# DATA bS2DCIFFHN/h7KLf0VT6Ux6rocvJaqHhEcULW84mS6MHuaOCK0fXxEZIUFQLIOgoBgE1Vmr3EetbovNY461TJ47XWKqyRwEVjD8p
# DATA OpCyZPSPmXFlrrD0BJDzEYejYid7bky3tJlVZDY+MPRHPuftSusO0yXaT62YjNg5gNERHaPcF2+zMNEitS95812Wjq1gHM3XLSFH
# DATA aXzEaX+LP22xXfNscNlJYBssima+yWzMlTF2V0tjvQSAXefGBQHsDx9tJrBLxgqBHZO4SDPSldN+qUnsH2PLKKU8WaSy3Ytr4IS1
# DATA U5WQLuZAIHPqFegYmzBCbKDwugsydJViatyreG/FLLC6YKFdbxynPHuUvS7YrsQUUd4EIte4tfLKsJAYgCCi1yWKz/bEaPtCDbpg
# DATA Bv/H3/5hcw7naqNkNEu6JpEI/8KvGvfiuUHe8y8ZfYm1b8moFi3V6Uyfup9TbUtYxxeHV+ex2Od3B3wonOYG4258tAD3Ubl+S7q7
# DATA E1SU0B9DMvZZwjfu828yYb+KHL1kXR2nu9XVD8KxVAVIWWdZJ7UFUxwo2Mo+X1G1hU71KJoDiSW7m8zTHmM80Hsx6GMJtKzQuiZQ
# DATA BkSDIOuPokO9JxWF2qBgGsjTr37/5UKVT1hnHHtKxeeLaBHp/HsPMzhM2mgCnSkxn4QxO3P4gjpuHgEA/ZY0SF6TkIqTZhWVA0bW
# DATA D3C0gPOTMnACFxIHNJengOmNQFGkoRKFdiVVz3TtF8zId7fUPTVISB4WVyi9eRIe07h5QmnQmfmROkowVALZoVTLhGyYqJ8qo4B6
# DATA ucmcwXEIC3aJzE+oIU9Mz6B61TH1GinPJWNIPFrLqhlcbh4rOfeI5r9ahRu231PN1493zdePmcBnLVfhfGPWutVyWBIdYT+4HBCh
# DATA hKRqyMBok6nXG8nzlH0VmWUYDQacw3Y/EHZTFq+mGRq7d+QeVZ3Rm4rVF6Oz/ansZi1kaN5IkD2LtpFgrkj2kF2rdxfqiR07W9Su
# DATA P+qIesMp9LNC+EupJHVBvBQLbzZGj0oisgl6/3j67dlfn351+m+n35z9Bty7s58DiUf//fb0t2e/FjTe706/PPvi9DH+nn5z+vjs
# DATA N6tEPTscZuX9nGl8ePbbs1/hqdOv6SLz9gS9R3//6NEtX539LT33p7NfAKeHGHST6KRs0Htfn/2S/v4GPzNx748Orfc8eGukptm8
# DATA eZly3o/RSieyLRjEhh8Z34wo38McI4uhD6UfthRkfQO/39fbSZKoF8+UzZUu0B9xax9PWax/K0nvTYmX1YAcTM/20iB3bpqjt1om
# DATA 14fSk6qTrSR+JFVJJE+KN6MnstYco5NroWXzjuqZOnRBWSETRrxtHE0Wjqe3Q5ldOVJPzHruy7nrgZdZ/GZdMiB07yb2PHdjH2fd
# DATA ElXX6YmC+mjCOeusCfqXDx2g0OLxGGd0ABOiwjYw4gvVvy0Y4GKjelqIvfMT4Rh7bpx/wnFeI/UuNby/JAswNzK0X8PIvtPAfpFx
# DATA /WaGdamSxRyw0HpPs+lcB0mvmFS9KCIu1ZDlJgsjYmoPiYj/yphYEiiWLM7KGqsoWRxH8+mMn4lSPtA+JXNpPpz2010weR8hD2UZ
# DATA qxgjyl54CHjjLiV/HGODyZSsMuzZkoE+qy70zjBdJACDhSwwSpnM/vySdtsnEdoPp2jJJSM6OEIChGOFSXW6MqThSHBfPTirNc/M
# DATA 0fAcDc/R8K6RhrfL6LHTXGVXY/dG7fbLmO1XYbU7Kp6j4jkqnqPiOSqeo+I5Kp6j4jkqnqPiOSqeo+I5Kp6j4jkqnqPiOSqeo+I5
# DATA Kp6j4jkqnqPiOSqeo+I5Kp6j4jkqnqPiPTNUvEYz6NZal6XiDQadqP8cUfGKK887gfFy1Ldax6LG1ao1Q33zW608N27Qa3dU3lAE
# DATA YxpZTRC1LIh6vZqVTSC0PTk8FXRy4bXqQa/WWymooOF7QRAMg1b12K/XPy83vY5f9msNrxPQn2q5jS/lTrCm5FbRfI2AQmtUh/Xm
# DATA 562W1/LLdaoHfv0c6pwJbAUTF7TWZkDbIvdR5K3KWWtkGVDLvfc79V7QrFVXolxrVj2/4X9eprTWqbaUW/64Uae4f14OOvrKpRPg
# DATA B5cA3XGr0KA7aWAW6K5Vr9Xq9R1Ad/1BMw+6C/udXj0D3bWajU6zYUB3/Vav2rVAdy2/5tdbNwC6Q5Mqb7c3PB5erFuLfLjvR9QL
# DATA xGFJAi4s5q2g4mq8YJYtl+WDVnbLipNK59CKI7Lg77fDWueBv9Cg6rHvrcqGk3pGLYGtTbpxq65G0pjleYScClvQdeu3ChSJdquY
# DATA tbU5YwY+vfpV3UaD26EWXJcp4tBuDu3m0G4O7ebQbg7t5tBuDu3m0G4O7ebQbg7t9pKh3WyYmySbD2zdFpBaH6fcXtn/nnzjJUfG
# DATA cink2XQejuR+tKhX3w/nwwrPJPf44v6rlAM4jkrvUU60GTRmFjO+fS/3jlvyjX5MuReZT9/Bdrw93w7lEzlMZgVSfGchGH525ciZ
# DATA JojJFNAc6XCHqN0h6nWHqAvHfNxxanec+qLHqbcI317XMWtpBWwHQ69dVlnNMeunKORxE9SFvjqerWoGvnp7R/tK0lY3uwk7MDIB
# DATA ePVU1jep7xmzIM9iGMcsQNdQ2Ab2/cuiE7ZY8FpUxd8sfCvjKaSYzbCGYsChasn/c6KrnzfxNRdMhP3mugi3rQgHu8eXB1VQ2jge
# DATA HE26ck4k1UOZbq/6nuNArMTQt2LYtiOYj95G3sObqkVFRjTo+cU9vMlWHg9jDPDC5EQfSH53AJVN9CF8DD/lgQ5tLyWzZFZinya1
# DATA 0hG8/qOlByVNVLIYvDwxisRbL3QuqXV8bpyaoQqxT0FQgDBzhjrA3hRGjwpJHwdn/gTX5CidY92dp1QswTRmi9gSAcBpcFZg5GXU
# DATA Pk6SebJ2c2iLAcBkQ++XTseR7ojeo9nLMWZIQwZgcPvuYXewShCinfU15wMaXpyDxQ4S6yzZ7Zass1tfcLv1olDYpy4PxAvm1kLw
# DATA qtE3ykkCMvUnZdFtxT/o8jFSmCJbGapPXVXoOVHguA5s6ooC0lWTU9eoSa2Hp+6mhFiof8hqm6bAItJvJEirGtZZtT1TkOY9PXoi
# DATA tEgFTqX5qWyLRZhn9Zc5SZfQw0aJxVjZZ6hg9CGNlKGEwKQm5Q0UhU5+h28wRklRgpvj/BGLvUqUI8piHeN3zUQt5jkgRVX0jOZx
# DATA UmJldo6NVmXPWWha8d7GB7BBiqDICsARjC3R/hALc9tjfQ/QFRVr3qYU9XXE39YSV32a3SI2lATOvRJP+UreEptlRdUJPcZ8ehRB
# DATA xariWUb1lJVFxx6DChT1ZVN09QtXY/wSCdjYfZKzNJ2luc7SzI1TzmPqPKbnGahPX5hSYpAqZcVkOh2zSh03iEyecjSSprJWJLGi
# DATA 6nlJnBUlGYygO4dmhPVppoKxZ8WT1TvVrngZ8WIUsHfYSlDqjtIm1XIjh4meb8bYTbiAwxE2MIhAtoOC7QIFE4vLNq023Wn83Ex3
# DATA 0V82369VOjlX1efNd2sZz7z58exjxLL8uyDHxT/wm5tRLrowBOXyw0lEncmMXYtlHFnUliHWN/yGd2SvZAT1Kl1QbsRPIkUgoykI
# DATA tsqNliWy27H3t0v1YoCvc4yXCBl7SFKsecipjpR7CBhbJ2E6FC1VbaHTpdEovQoOzo3k38cnU86/Po1Ts3zu1ar53Ku3rdy7xws1
# DATA SDb3tSqToFgKoPOc5ShFGlPuEr/wKAK+CJt1PXUIV4RKryC3cm3w4hnW2JxhVoOWPPs+9akUu3cSnsrOZAKT5VtQqHW1VsPKtzlM
# DATA KV4mY8MpnizmGHIgWjrKT6x4xGBYD9U8ml0pCp6ZhB1jR+PoGci75gXy7k1UgURkJbL1wVz2FapdLagWsq/EU2k2UY+kKFKap4pS
# DATA Koh90hqxH72fhCfYyquXBlhvNlsaeJI8s/vwC2bZ+5vzKxsNFMJvej/U1rXOpHeYUyHcCKD7hF54TDaHMdPJwr1PDW+k0E59Vh0e
# DATA T/tM8vOGWAf2PhKhYGZa4YpZPjGrMikN9JTrrMmLFn0V2WYPZheuacHmjMsGRsk44xjIG2g6D+/hqvK6TDy/TTWsr/Mq9GpN3jNE
# DATA FRXbAtmFQNMl5YgR240x8lzXpt7RIlZ8L+bGKu8Nm4285fxZRXi9KA6JDOM1iOeQmLU5Xv/v6eOzX5x+c/oVGFuPvdPfn/7u9PHp
# DATA v5x+xeitr1aBXf+Tfvrt6bdgbJ39N9ziCZLr9E+nf6Cfvj77+dmvSwiHwqSwvqHf/s07+xV+KtMdj+n3X/CbHp9+Q2/+6uwLxoMB
# DATA 2aUIYL+gr/9GAdJPjtn1PLhUMqgfusyxzQOSPiSN4QOlJqlxgcmiN2f1e+lQKMOiucAXjzH9i8figpR2CxfqAKfPwQGAQgk/BQ4j
# DATA b0Tl7Z49pZE/DUdbMV5vY2W8Hy5NTB3Hy/a1qA7ipkFea0rl+kheqhZmS0b3VLUcxRTPZFm8X2qjvvndXCW9SpgXXIYqJqKFLzvz
# DATA Ix0vB/TareiunOl1L8pABxkLIvn/2XvXJjeOM99zXutTlO1wdLcJgCjcQaqpQ1HXGV14SMraWUnLKACFRokACkIB3WzLipCsmTMz
# DATA MY7jjd2J2IiJszuxcV7sm33Bsa1jWbbkF/sF0F9hPsk+/+fJzMrCrdFXNsmUTRIoVGXlPZ98MvP/AyRVd1mGysEl5yXobbAXSGSE
# DATA GapgThHD83OIrwXvraijZ8fUu8n0WpxTKqULZK/jK+Nqe2axlT0ttNfxqXBoL2cOnL85oGlfp7MCXojVlsuyAC7CANho/D/h8H85
# DATA o79UzIVcsKBfV6xRXQQHbCH5gJpibShhzvv6lOW4BkL1ipMwn863J2prBG+BYJGQKBibN+mgOOWy4ITiVK6DjchgD9jXC38QNuAk
# DATA cL2F46CfU5YcDWhRZ4riCztcjDDWxlRDeA25k2KeOMLaFDA7RmAeUKDi8oBzito4XDPRME9ZzCB2j6yLSTQMtaOKl88QOpahYbbk
# DATA xGahF4sdYkBQjhLmKGGOEnZxlLANh5yN5kCbms6XOw04zSzgPCYBjhTmSGGOFOZIYY4U5khhjhTmSGGOFOZIYY4U5khhjhTmSGGO
# DATA FOZIYY4U5khhjhTmSGGOFOZIYY4U5khhjhTmSGGOFOZIYVeGFFZplTv886lIYfVutdt6hkhhC0vPG6HC7Hzxq17Zb/SqteYcbapG
# DATA vWMjXEabKjckh7iMpAwqrEgppCzfzyj1zJddybcLr5bJf/POTOjVpn+BoTdraeCVZiZwSVUauF+u2RCwTODNbqPV6s4HXqs2zz30
# DATA DOitIiw2gZT5tRT0Vm1kAgirQdAoLzQLetzz/cZ+pdovNTy/fgyBbHWdqJ8CQMaNTQPIpN1mAGTVoFnbAECWuQIAWbXT7hZTAFmt
# DATA XQ0bRQMga3fbpU5oAciqlXazeeEAMt1A18KnCn5VU8gy95vRUS8QVDehjWWD0LyxtB/XObXgyLQebWFRZskzmy4LFGrKAinZjodS
# DATA YcmasM8GUebNGY+CWAZ4jucvxpvkV8lOgEm1xCNZMh5JyZT5ZZYlC33VhReUbuq5FvXefmqXzEW/wfbcMi5as9nM0tCwyryaUpYp
# DATA t9xcWayxdrI3zvkejPvQYcgchsxhyByGzGHIHIbMYcgchsxhyByGzGHIHIbsBcOQoS5QKJ1+mAt5maizW8yx050/jcjsDpPdjz7J
# DATA waG6H+6yBZtDR3sXP+2iSt40FZpPl8E6Gm/vfB51t+Whnc910NRCYYIEw3ZYGJKFupNXr7ppB3+TVZ31wY1tid7OTXQFH289SI+x
# DATA dQQn9oU1x8E+Qv1+KUUc+1jzXqSfnqKkspIHTYzH26q3gj6xpJ8SMOxc2x2p3fvJz2DY3aT0IfCX6bedz/np3dFNPpNBcaIff8TX
# DATA KB5LU5NJsMn6mybDb0qtw4SeG31awyjP31D6zpT3CgmnT/4Y5WfvAQ5JZc9fjin6TPCg/IhiyT6x5W9+sfp1THprh1F/e5uSmkea
# DATA d66zaQvIm8oSigkl2dQLakic+gK7cXc+TyuMdVnibt9HGWdz8dIapGKJXJUcUmPBzudphqHoUJwRZWP0siLnsaQb0hldu6ZvLoym
# DATA ZJp8rmJ+Q+7EKTu6L8cRoYn1hzh19x9f/os60whsXnTN36EuhiKxEHze31kTNo5H2mHfw3FJXv5YDP2LtC58oeoITyZ1m1ysyuqB
# DATA m5naf1Pq2S5msLrqWTfkStVitkWNp0OREhZCH1cHbmV04ZV1Bm7a5tVTY5whPe4pLl+7u7BqfpoDc/3MuiZxDyqraXtQiUJUdJLM
# DATA HHBJtPgMStSn+ZDpU3UNNI/JWLGTiTQFexANabq4LFCspNFD4VwmOWaM05k4pc6E05d4/vUlTkqSuQq6E7yykvHXr8fJvItD8CBy
# DATA QHxVH5wO9vCqSTyIxzQzW8uUuYqiFc/OEe6LIM0samycN2pmmYjJKVkzXmaJSKo0r7Dd8otaGlgwm0ZOjF6mboGAp9STVOTDFnp/
# DATA RFZZTlxPomWPyBvLW1bz4hFmkYDrCeuhNx1PWOorUu8d0cg/FP2EWEl9GBH7NUIfxymPPkdH9DMNx5lQzoTa0ISa61+daJcT7bKG
# DATA 35XG11UQ83p1GoGplZWtMlJeb4oulN2UMPKMwhgN7aAXZ0YoQQjoAazg3YaIDYqONXUCmQsr+Fj4iJpj0I+6ULyB6DacDyIhNQzD
# DATA jsaMnZSfYiKqgA9KThvS6rklSloOnrIJPGUQS9Gx3r36vA6IMmY3mkjgy+fVd2O3j3Cz7/Cn1Xdqc0fxhfjzs4BOsXPvhCr5DRiO
# DATA q3Xy07LIsCzYq6fF8XlWlI5sGL/G8XSvlzaGTxn2zhIeGpc0HZLxyFpU6YZptOf9OGJtqzabh54+QQ+rccpicyOW74WxSXHYCyfn
# DATA QRk4Q/5VT5Z/r4XJI4+d7RZaANq4Cu5k0suSceIKT5hnaJsOB0H/EeWVlg/k8HDbtA9MN6MavXDIZcDibTgF4XWmYy2uS4PU+TAt
# DATA 0mZ4UjhDaX2+pa1a8u1VGuNl3x8zdaaRqX3KtqI6F4YrhQyxejQEy0LykqXpZDEhUfSuMJkUvL9hIEbY7g2jz6ahUVCkSkoTOrAS
# DATA Jj1MO3oB10Tk60RV3HPIzbSbOmleHlMHda8nOfkh1R1WQdRSzQZDajKJ0shViC1UhRo1SHiycNuPIAU5Z8qq3AtYdlEh//qhmmRy
# DATA tisNOSPq3c0Ow0+rBddO1oJfDfpsR6ipQmizaGAccIYk0xEmYJTAYNw6VHODtugsyk7ngscrNchdliMfK7Yb5Vo3DCGiiKkWWRRh
# DATA MgrbERNhRf1yfMh6hmYSPgwPziMH7bHvpBWwuD4L06FUwVZQucbmoqbg0rRrwF0bOntF6jHTsHYAKg9l1AEZ2DDVsYPC65FFiPqF
# DATA LGMVUBY+pEoNHch9bBVTe2yuLFTlOXJtpEE4v4bza2zo18jWNOfWcG6NU64JrXSBXJhGuaqyGforTHGq5sa78dRZGeu8G8xkXMmx
# DATA 543evMyB3d/q5KK+Zia9vKvBHjnNFT3r5VxKz0diZwh9i7tdMQ2CjtgFGYcE72qhn9lGMr3OttqesqP8IrqFD3lDP14hkVJPm55R
# DATA fzfz/LIc38QwMCbjnowXPnOHi4PgsdxRlHNy4YiP5q32nfAmGU6JVaYbR1U9baKqv5uolo6Nqt/YOKqy7QeR5U/HxU3fnsbOXDHx
# DATA qyyLnm9Fr7QmdmpV0Piz5FwAT//A27vO+xQHZGLLjWx+jAe3XhZphTQLcSzEroPppUydG9HgPpHjuNcliLQiG9+M1T7MpRUOHDGJ
# DATA aDLYsUztjML/35Jt2tYTVJqYdzFKGpCOTBkOAhreAdsZ0aNkoGEGpqhA6SxWAykVnVBNtoSSavb+WkhLDMlxP88wS96xRW/pgIcZ
# DATA C00UXpSc14l+8YsIQwq7V4bTBIL8ySHZvvEgSb2odsx6YX90zMLxXKmmi8e2XzVdBpb8lz1b9PhdfEhL/FSByVYuaZThxKo+YsNy
# DATA ib0YVrnFOpyOySYmk86mHf43hhd+A9pglkF49Gv8vUg7/NfZE+YR/mn2w+x33tHfHX09+3723dF/oSd/oE+KW8iMQxALJXAO2WMg
# DATA 4hNgFI++pBt+e/RP9NB3uO2H2e8pHP3k72Y/AJf4LWMQKUjHPHwWZhimeqUTC67wIJ4gR+mZnPJXcoejkRgsnGTozhJhsojuUikK
# DATA jQCGlSF4UE+qjZ5RFLZpNr4ObnhPb2OgAYDRag5taE0mdIFdNtxwoVQuDm2o6oi+DZwNTdzhXxbux/YVq8O9H3fVnpZzRxtyBDJg
# DATA wyjhyu6whpsV27ljDV9/POqjlwm0M2QQd6b9AOT1eMKaPQXvQ/T93Hel+7x48Qsb4+lZs/+J4jAdcE+ZyDYouFDiSaDXsoKhoGMW
# DATA gIbHV8HVVst8y3paOMPj0+Bwhm6kP8NIr7mFpxngXwxP4aUN7uc/tm80tJ9wZL+cgV2q5VweWMzCp9VyLgJOOJdKrACABKQ4f1Hb
# DATA Sqw+5zifoEBcmgoqB9qa3kSdoHh487VsK9YS3bCShuwVnc+3DYmExsuaxi6ZxG1eceTxWKPimB/HtaRDc+1hYqIfTsexFwwY/8ZD
# DATA fkhmQ9SOsDSesQkyFkD4GAeLEXgnhDdK7ahWa4VkPVBxvhsGCSLEtl17AleMGIns1RFKnaytq6JuTQ+lfjlaoaMVOlrhRdEKNxxq
# DATA NprabGoZX6aNfxoT/zwsfMcqdKxCxyp0rELHKnSsQscqdKxCxyp0rELHKnSsQscqdKxCxyp0rELHKnSsQscqdKxCxyp0rELHKnSs
# DATA QscqdKxCxyp0rMIrwyqs+pVKtX1KVmHY6fph/RliFc4tPJ+YVFj1vbJf3M83m5/59Xy57tWr9HevXC19Vml6Ja9W8sr1/WYzk0tt
# DATA v1Vud+cxdhRWbSnGrrJANpSTfgLwa2YBftWyP0fwqzTSspZjaynBL2yEQXsRnGjxARvVTPClcjMbfLO8MnSTzEzolWJ1TejVU4Vu
# DATA l0jD9yqV+n6lOaCuNV9p7leaG+e0vwgjrPte1a/3atXqXCjtarvVai9FUZ4cOyjtRmMHpQla2MFap9qod47FDgbdVreWwQ526O9O
# DATA ycIOdmrVetVgB1vtdqVVsbCDpWqlUb5w7KDZpgbh/72N5utruH1i33oLdpE2x+feZgZKNfV6M6TuJgpyEr+lAMOqWokrLdD6sLC4
# DATA 8II5t7ttNOoCyc67ydzzfNgBXk3+2GGydbpxDlW16YRMESM3G9StYN5QsbCB2cjamwv0iK6WvYrLvL2ymJJNWgm+T/5L/bFn3OuJ
# DATA g3PZmpvPkzVmy9oksz3hgIMOOOiAgw446ICDDjjogIMOOOiAgw446ICDDjj4ggEHbb6bJFu8GEJK46PiiP7OzxrFa6VijmaW6qcD
# DATA LsIdmbJpzNfrckiGD7qhkV3jX8Glaw8QcOj9f/+H1yziWycMR4WP6b8haGsU7q3d4isfb33IWup8jo4XahAI/ShBFHjKQxGWsMzh
# DATA G8TFax3iXqbjBa0EIe6Yp/CJ3/W2fZRNUueFyQR+5PCG9x+/+n8RmYW0b5dLxWtylcU90TUgSI0ycwgxd7b7uLPd7kz3836m+6Sk
# DATA sKtw1nvOxbYeE/YOmoZ5ouC9i2pva7sshYM91dPhz87RyIuggM0fZj9vBtiiJMBpCWBZf60+q/8OU7ukIshruqHRtXkNrsfA68T0
# DATA Q3LAZ7TvwgmJqsVSQL0gGhe8+9GE3U9a8F0qoAiXT0dyPFkVbub4fpBKGY0g2hh3+SxyKpozp3CzUM6PQpjKgZHbgU10+Uo3T+kU
# DATA rNWCnDHkjKF5Y2ihR3WiN0705jgz6mqI4dyV+spEi05s8Befxi2jiHPPaDdQM4z2hor8pTTUFD5yTMNCG+IWXdwsShJJAPwq3KMa
# DATA j8Mb8lm+Q3Ro4Ibs29otSzRTNgZ/PYDqDPxjqZKNzYNh34Wodjjc12a4L0oK9ElU0ifcalbDvtjtKLLQ/HH1vbw9l3uWB/zpWYB3
# DATA WXlxQu7K/TX8JJ2rQly5g1ZBpSu2lQBXHhzEItYUTyEYE0CORSArA7QULZGIGh6wF0pkmcQ8pHFtH17kX0CeZTzIqheJShHZfnE6
# DATA 3gUQhKHaEYhGfZcNZX3mVBqNmh0sF3ZeFIA2C29ik6QJNDmmpRwwNmBBmTOGHrAEoc/Gvzp1yd3buOTuyQFzsdJ10b0DWwQdYcBs
# DATA ACqOPaX+nTDpKxyxOo5iCWXRYSg+lvQRtW8qApmk3tZ8RngM1b4o7k374USBBcYqLskonpy9yDIpu7wyS3uTE5bZ++toZapfkjJ7
# DATA HwJEyMdWTBGyAVEsTaTXUbSg2Z4wsih3qRPHxbhL1ojhaXXDA9Gc0oPbRCThcacs7nBJHzD9jZkrptFx6bemyeHZSyubpmeguN7b
# DATA uLjeCwBu58UM6utTHlXSEy190xio19uDP/xReCjWfiuAgpbXiwfSsDA5GHJorFE39KigxqCFAZUDXhU74LvRY8HHMTQhLcx54bez
# DATA F1o2ZZdWaOkofMIye7C6zPR4rnpFUQ7EtbS8xB+BffgYBqgJJcIK7IsjhuWR22qcYG+cd5vLt8v4LuqEIEKGcU8sTxyb8kZTPjzH
# DATA 4glDoF3Ood9L4371S6S0aYm8FyrlOgwfE/WTIlzK+aBQDzDSnMTaEKG+2OPjXWgBhyJIKGBA1Wq4f+OZNQKA2c1DWZRoIwWlK/p3
# DATA 59BmFhNyqmK6XMLcmTAmL4KfzQrCOdqco23e0WZXKedjcz62Uy42rvTJXZDgtEzJZaaHERCVGzamcbE9RajBBZHnMp4svfcE9j5v
# DATA ssbyU4P3zfBMWP1+DOgsDcV0V9allBp3HOqstiGH7UB7ywy4i+cFatfedntwLOBOAkgBd+q7Bbhbio3z5bIGxxU3htzJbh64C/FB
# DATA GGNCQYZKMefVnANRPZB6D3UICz67epGxX9jW7h1gIZP3F9WLq718vs+PPAgfoyfqWE/RL2seq/Bjb9Hdh/YzleIaN+FKRJ02TbGb
# DATA liy1ybMLqbNddwc9CsX7lCzPYXhYsCWfla6zdAJwCB3Ens8tLRgrWJzesDaiaZIy3bHqTJ0FxQnTKx64KWjjjheHBvct4rFX7n6t
# DATA rs0vVtvOPAZcUoGVS0Wud1YLpz5qquGXak9uO1tToTetZNgpFK3CniML/7F0fUOKY1+miqyaPZqOAXqXhe04Yf1USyB7A4jcc2I8
# DATA pwg56kXC9jjoTiyE3Lv6Wv7o72c/HH119CtA5Ga/W0TH/dtS/Bt9+Yae+vroy6OvcNmjf76hi7/lv58AHEdXvps9OfoHg4T7dvaN
# DATA UkiHwtcI2qk0ZDtM3JU39dkyDzxTZ7y/DvYD7/VOJGexRPRe7Svh2W93HIXDDnUg/O0gHvc7xvqH53s6Et8pXAniOusfMl03hktb
# DATA KKLsNEgXKFTPg6fCx9TQOmsRcq9CQIO1Jjz+W3gSjiOXzghMp3DZHLnlRXNxMLkeRYfJBSmcmuurvn4cTO5OIJLgFwGU481XZDvS
# DATA vzQmiOsKozkajAPKbVZ05w6UkzwL2MwZonOTeZWZTmnDRk2mBtJBkeWiKwov8NHwhn6Xre29aUCNYhJS3/ZalDzKwfqhp+/c/cBL
# DATA RqEiZeD4O6VNqcJM2QaCa3GyAW1ueR1dbeIsbYNXBTu3PDEOPeeshwuyHjSW7tRGwwvhQrw8g+GC7IWNzIUTWguXZyxIJV2WGcZQ
# DATA uJoN7SIodlY2ADSHReJOOAKHikwZM1CbHOLZ/IpsaceDwRTdNRbw3sYMos0OC5YUSShf2qE94o9DdlCI9w8ZlqjN9jTSU5Hx9W40
# DATA 5lO0SbIx4Q4grUT5ZjVMjDJknyzCsfg51K9dmitHfMCBdwS9G39KI5rHyWtTBsbdScG7p+MtBxQULGzeCbxgt8hZAY0gM5oWTDJD
# DATA fkAXB9LBPcrkqC3eY077UNw1vJczHDJHByfk0boAIlNVgnLVMe8c884x7y6Qebfh6HWqg13rzPJLn2mch0f1tPMMB8BzADwHwHMA
# DATA PAfAcwA8B8BzADwHwHMAPAfAcwA8B8BzADwHwHMAPAfAcwA8B8BzADwHwHMAPAfAcwA8B8BzADwHwHMAvCsDwCv55U65dHoAXvmZ
# DATA AuAtW4HeiIJn8eJKKY5OTqOl+V6fUyitNjLZVak269VwjqxWKlEBVNaQ1axXN0/96kapVaqVT//qUu3Ury436q1K5/SvLpdP/epa
# DATA qVmu1E//6krxqZV1pf7UyrpaeWplXfOfWlln2nWzcZkZnmnXJ3v1WTM8065P9uqzZnimXZ/s1WduXMWnVtaZdn25ZZ1p15db1pl2
# DATA fbllbbfrUrV2mRlut+sTvvqsGW636xO++qwZbrfrE776zI2r+NTK2m7Xl1zWdru+5LK22/Ull7Xdrst+5VJNheapX33WDLfb9Qlf
# DATA fdYMt9v1CV995sZVfGplbbfrSy5ru11fclnb7fpSytp2PZSKXrle6lVrxf169S36mnU61Fu1aqW99LFKpc6PlWuLj1Xg6KifxBxT
# DATA ExALLu/XMkH6jXK5tBiTarHqlarVXqk4KFe9Yq9UnMuNVjWstupLkeyNU9HUyylNXfw5Fk29UQzCai1LU/ebZb9UzdDU5/jqoKm3
# DATA wma7m9LUq6VardIyNPWg2eoGxZSmXvGr7VLxwmnq7AzOt3iTvvF0ymK7xqKn3taGOKztZ+aB6GYpbtmym96oUecNmtieyUz0xd2O
# DATA NfhZ5TV8EGyzbRk1a1vGSqC7Fep61roUl3JaVs2yi64RfCyhF3TigxtN+hF/ip4qxS8K9KoBXGArlmBLC8Gtz8M0QE9tNdX712TZ
# DATA yvw6WrL7QK316hpmlgHUXtDU052bO1GQXd4uroat2yW1xh2+rK6xk5v96g6q7qDqDqruoOoOqu6g6g6q7qDqDqruoOoOqu6g6i8Y
# DATA VD21GJV2w/aOse8o1d490f5IhT9uCrGKu2y2lfuHjCsXUZH8IO6Eu4KuoIuyzRaNOr0mIhN52CC7pWq1VuWrmOWJbFqyq9noPDVW
# DATA iHP1GxqlBqQjYnBBTCDMttuQwKOBgo2kv9TkBfGkg5C5MPEF1ZzbRiGhoTrcLuZqlR0YRziosn39o4/Vfzd2f/Ij/DvmYD65vpej
# DATA crU47Vy23iKcHqoCu5/vB8Oo3w9ulHKj/pSm/cmNcg6ScTeqX3zEUeFprInLJxpPf3+6txcmMi6yAJl37/a7Nww2vh1G/W284dp8
# DATA 9vys4DeYJv9m9KpA619l+Z9Uh3cuFAlABHBoko8gND9+FAlU3i+UdJDonBVLBKOCCF5AU0+EDvmFqs5AE28Ceb4Jmcu6BomSECRb
# DATA FJCeMyHVkKWrr6wzpziDo+4KS/ZzM9GARNqcPC09nVbynZsYWeC4mtPIgdiHSgCUXGzJG46xDAQ/zmUFOpxOndOpO4lO3ZyYi1Os
# DATA c4p1SzR/VrMsroqSnTcao52yhlY2TkbK7nZW0m1vCmlcCDOt0m5TYIsheLNRO1JBY37HaqxarIpptPOSdFm01oIcnbmvV7p1F0MT
# DATA dS064uIN13JTP5dxWymmpeQr2MAxE+qBAQTqBss4eVbRn7BAvQSXQMvXkzFfT3VvQiwWWlNKbQ6ILc96knGeULaiOIfQxqekRDCu
# DATA NYeQj/zFXY5O+BgQNZH1Qk9lHqaRapVSH6f7NWUXsdxeqnSrhkad/vvGkPK0IQXFOuB9RKmY5sNCPVE5FLGORcH7OUbOhUfavSl0
# DATA i7X+mDJXCh5PGjIDreCBBYAqntpchiqcWhRkXEKhT3pu9LGMWYkQYQYV06vMWYJkXY7cVl285Ijq1bmxmNyYxCPFNuC6Eo9ZTQ7q
# DATA Z8l0hBEaW46h50x1rR12rP5/EjwSuAKsQrZnMPkaHapC1YNLcBAcphaVDEASe/iqvQchOzJ13BjsGlimGIOI7SGH61Y0WZdsfj/e
# DATA 9mlMmdbCYBhwnaN5g074O/CgeJZtr1UBmQaV1QsUGiqLdlGUsLA14pJjKbmgQ114ZMg2SlBOJ0Bk6DT8SU8wUkE5zbphQGeQtjJj
# DATA qjHVTptyKhuoz+nHh+z1nYesiTLY8y9wlo46zkB1BupJDFRnjr445uhKM/OKCyvbC/yLCLN+xk6VFkN/T3o8IMFWURZq+gjr9SgU
# DATA 1lWVX3621ESPAzpYWzkEN8dbZG69TB30fEvVx9Eym7waxblNXuqoWdDnb8vay+IxMWn97RhuKXnj4bCto6PUl269v3DKjD34ZPOs
# DATA EPK2nuUvnK45CJjeSKO1sl9VNmNPK09z/mhjjA225eLNyirT8sDM65iOLFvSMDhpsIc9qqcLBvOVNTCz5qjl4JvDV8zXhVenEWr+
# DATA ot62VIoFYtexhI+henGOIjIOyXQJWmR1K8DHXHvH6VdpCpoA3Cvfuj8Q4DflpqEhc3NjLd9AEZH3s7MWlgEH9X0UxqM+tdAPed0D
# DATA eZHOP1jNTBEXRSY5oxOeNRwnASquBr0Za3EeKc1RVqWno6smf8bYx+xBl6dipskMAzshZMbJWBLMUlRXpUp7TcTujsmIbE/WR+wO
# DATA rzd4CSz+Qx09dVFm0myBewGqEucRcvJgzKrZ8cGQpmz0UzSAHLqurEtjc0cme4uxeQFFih032Vnxp7Xi56uc8zM7P/OZDfiV04WL
# DATA 8zMbnvg8j8Ng1a4k5usy+Mt65Zd+eP3xSPbt8Co4mTJhPE20r/UYnnEajOn3rEsG4Ns4DsDsbww0Nkb/h9wNImJZgLG+IWUsm2nC
# DATA PFdYrbLjN+W4X80gVuvwMs3jj6vvRamz2cZ++zWM4sWU8Vq6SR2+MWJCGebbb0avHouYtoLJ5oG+aOJZOa5YqifgTPOqv4L+UVTl
# DATA AvaEUHulTFgfafO4hZ3WV1Le9HHRLW8aW97IkXZgA+oYqO+YiyN259io8UknyxmX7yZ2t72ELCa9TGNHdQMm9esalcwdxDjkNQvt
# DATA mX52AdVmrUA64H4wHdJ8CAsCySTLqDbp7wBOw2YXrxFYlCH07GOQmYGQll6m4N3G5f2I7B17kYwtofBxW61meLIeoY46dBU1Exs8
# DATA AgHYHCbYsMazDp6xiRHFaxXKUBoHkaI3gSUdjKSnnivP1IGiesd0E0kmYy33iEHyLHKR02KXPJrDMS3hMPEK2zyIiZlWnTgUfJSa
# DATA +XngRB2gklFmMDK0PVF4HzMKHc/Jft5mTRYwe5pEbXh5othCZs/+29HXsz8c/TOo1rM/Hf169v3sydFvPLCz6Yffz749+s0iPftf
# DATA Zj/M/kz3/ePs+6Pf0N2zP9DDf6F7vzr6dc6jTz/Qk7+b/XD0K1C0EbSQtL+iv7+dfcsc7S/pkX+nW0DS/qNHd4HX/WsK9lsK9gme
# DATA nv2WovVHfpKC+C39/T2w3EdfOrr21Z8QUicWD8I8yHKCyNLcKe6r2tRMAcLr8zIwr5bfVSNEoG3anCDB2DlFZtyoHypemKJdUe83
# DATA 1lB7ZoOlRutaivY9PER9UOjQ2Zn5Xto9XDY82yqRiyNmq1qVWDM9vsAVM5m/uxUGaXf9Kn3hytgKaaw/T1Q2hcvs6kiPZGprxcKk
# DATA 7gVlZW9QaOdOyr7Ti6FTHwBiTmPqUNuvlMHsdlJESe5NqNwW9oCLz5csFuqk9sP+TcS1x9ukyL5LbC9VkEhvqDennKT+rbZg0tb0
# DATA tNjXx0beYa/dsH7GYV3jrU82mr8YnttLHMnPcyDfaBw/0TB+KaO41EST9HS371NtKhcBqDZplO2hq5LHnbfy+HA552QnJaVhj6Uy
# DATA gklP0tDFRsieLNnK6jNNzwMh0457h5PeIC0way9koHNDIYsxFG9CpH4v9kx0Bbyrmcscm2HsSatZDucteLf5RxboToRMzIrOsoSl
# DATA elUElEziEVlbPUXBnQQtZJgcsBPrIU2VAWRTfrWjRPQpdJa24YxwfGnHl3Z86QvkS280pGw0X9nQ8L0c2/00pvs5WO4OJO1A0g4k
# DATA 7UDSDiTtQNIOJO1A0g4k7UDSDiTtQNIOJO1A0g4k7UDSDiTtQNIOJO1A0g4k7UDSDiTtQNIOJO1A0g4k7UDSVwYkXSmVg2r1lCDp
# DATA brlb7FafIZC0WXHeiB5t5wdcrNVqr1Ys7ZfLxbfo+y/m8zGsNpfgrRqe36j0qpXafgN4q0b2sbbfqXf8+ccGfqXqlejRcjHv171S
# DATA mT545Ua+UvHK9H/6rZ5veJWyB3iWny83+FoJt1e9ctMr+7gbl4te06s08iXffivvhMyyrcqdalArLmNbLakbVcSnvu+X5gFtrVrL
# DATA b7WXhVJZgPHZlLRyFhks4VoAr1pafctZknkYVOuthRiWSrWzx7Dkl9MYVsvnHMNm8xxi2KilMazXzjeG5Xrp7DEsc5O4oFKuUCM5
# DATA cwwr5dLFlXLVb5w9htVi9eJKudr0zyGG9cY5l/JJQHoyCGmQnoxnFkivWan65WYWpDePzeMrwTxIr9tphtUUpFcLqmG9YUB67Xqr
# DATA Q3N0A9JrknVcblw4SI+3f+bXWfeF8hyf7gvroUUWXcYl5Deysx6dCWxjwWVLeY9Nj9v5Uifc28mEPEfoezOkcT0KchL3eed3mV3f
# DATA suTNcL759XsVMk/WNl1TK2jznf25ZSvpCMbTG48ylrtxLOCIgfaFY2NY/oRLQJVlDmj2w1nhKS/YIp5P1aZsaaAwLK9EHcsry7dD
# DATA LbyigFiTzWrN8slE1Y3BLmGyiqvt5mroXlrCObtM1swiFmubSq5VjZSze33h8FQAtX7lNCotqJPNRx0E0EEAHQTQQQAdBNBBAB0E
# DATA 0EEAHQTQQQAdBNBBAF8wCCDqgpoo7rJ1mgtw6DMHCd9xjmXYijclP/h02K7Ulqjzv+zixzxqy00ORMQjdtXwpr5S3D4q5kq5Sq5G
# DATA fWTUne8h1W07O/pxc/dNfp2piNvDXAT+21B3e7vqCavX27k5XJtLAMjpESuNn3qPjJKPd2891m+QnoyuKDv3serO6D/Q6+w5xghH
# DATA x7Z3Ps/k5E0+BKxtRc7QnblUDXdvUYL4+CWMUZ63o/nxOTgkoSAnPxXmj4LmXklB8HbYnMtOQz/eUuf90FGktXKXRl2WkJVTxlQf
# DATA hYF3Tw4dIwkj6mAZc2cSNmGLF8i9H6m374jlv7xsjknJJN7b62dSkouonaMWSZI40I/w/RNTBAqoGO9yrdS2f9KGziOSu5Pby/z0
# DATA Jk0iqGLHNGSFlDHD9qEUGr+G3lZ8xW8Ub5TLxZt7hT26F8biz3HDbTbqt3FqIacClG3ouLyj7w4fj+IhBNuC/r1gMHoQZ58t+ovP
# DATA XisUa4gQJWRIRbS9h8D0F7kbSnrRkFc2cSd7oLblUzzaXhZinYpJCvCuZCYLJgLuuI0P13xmNsZdr8FFyonXv/y0cZPr4q41kUFJ
# DATA 58pFrMAJABJulJjr2hdqTsLK+BrBqKvD52ndv6mqxhe6DfAUeILtRlyEt+/sHkRDmlgV+FQ518vHk1/+Ul08CFuPoon9k/QWd3Ym
# DATA PRqnvdfHY67dciTdGqeRPs4iqQe//CXmg7fvUISCgyCi2R9nH/rpAcbJJZX5hK0oHlmNSPpHaSg3v+DZvp0nUkYS56x5sXh8XUSP
# DATA RIEH0odyirsVeiFN03TbpH7HTGWXdHV8Pi7q07Qu0+mhyMxjMuTtWLGkQFUpLAkSa/z0iAnKeo6z9hVp9RKM+NTMoVqnZeO0bJZp
# DATA 2WQPWjtRGydqs6mozUoB8osSu3kd6y48ukJtYhjasi1a+ObpCahdhsq4mAJ0+QE+eNsojuT6IBpOJ+FxOtb6WdM5mQtGclmphs9L
# DATA QsveEKUJXVonYa2P+VK0+bguFOMP0WVxfscsnEGlwwtoPVlp4uKkAOT+bMaY9SQrJ8yPbJbykrXkDU+BinxnNiO0ByfNCnNrmnR+
# DATA 0J9Tt17/Ln/zd/nZbMaDpRO9q7T5u0qZd/GD5RO9q7z5u8qZd/GDlRO9q7L5uyoLUuu3qid6V3Xzd1Uz7+IHayd6V23zd9Uy7+IH
# DATA 6yd6V33zd9UX9N9vNcy7tL6KacMr1dXt6etzIKauhwpBumglImu0ob7vkaCVcHSGpnLSgckIidkDsMk8SR9Aammc6fIkBD/nlXNe
# DATA lYejOiha4ZCFVD3sIOCgBSg8MCQwK2I0UC33n3roXxlmYMl+GW97qipFwxTmDVoRDIMgwhSr8eR6YBtImT/7YkIO2uqmTuunTm6m
# DATA 9HzOlE4KYn3qsqC8uSvd53URCE9LfvOcuZ22eOlSWOdKnCxrCPLJQ9NShYsCmfE1WNkrII76jIgFbihv7qU7B7VxJV5LPV+WEzuU
# DATA OzSZhoomVJKMoXVbKbQGYxa5gmOUjCE8TWYV2VfMP+W1FxFrHck0nrd2QYcR83Te1ZTDA6qgUuVGntBTIUV9esc+diIKFWgPbDKW
# DATA n6SXMyMHunxaDP3kuQizjzUj57RjL1My/elYSplq6YwlZywtM5YyXZVzM7/wbuaVRtbT11TXNZ+qc8Cy0ofwAAzpPt6MlGqsj8Zo
# DATA mpABnmtke1OaH7OreRwqDewFeW9qLkYB3FIGj9UUn+vQnGM5YzUsiqib+2hc1c2YRyQqXaOvjGEz7na9YD+OOrz6OYyjhF3iY62p
# DATA Ld1BCh5PE6YV3QrefRqivS6FJiLqCa+TylFiDL59iUvC+xcRyKHRAqeeZdpKqNFPJ2K4sYwcmN8dTYRDjAveu0pn2xtE7XE86rED
# DATA RuHjwqDNbnk8TzkA3Wp0X8s98am7J2BbY6jU4HWm3A8nYkYkqfRzP8ZGlglovrIBbxQw1NDq9jRAr+DdRmZS0NFopMDbCIJdcjc9
# DATA LGzjKqO3A7nLLnMPZyTQFw+ROxr9LunmVHkH9DZeGV+TvPcC2DXCLd6Ljeo8rrK5RSUBs1gKWGPnqdSlkk/iQTwexwdK31uqP6+S
# DATA 66Lhqu9JJg6xrzOetqEBwxh08V2lh3jTtAnD3UDTqagw8CnK8rr0vMHy/OwZwwLPAiCnTxYdT0FCWItigSpF+BiD1ISHsB6ZDLZh
# DATA SW0SkwY29RIxDen2Lk6ooymYcVCqA3CIggnAix6FDJ9HzaNsHEghMXmaLMs9VOU+SPQUmekQAzPWlOJRMp9IsaeOIwW9KvWcV64Q
# DATA H8lRyYXpvEcY0ebBJrOR1up189pxjGFupVd5nRM5u1BiSmFN5qV+ZX7lGV/ry2vpF2lWpvGd72t4uUQaTcrCEmYBN6LzfRsvmNzj
# DATA kjWVdYJOx+qE0VLO9628dIJ936sbZvaF16f9M/rin9/ZT4q4pLd14nic2HzLf5v9cPT3AFIe/TNzJ79iwuWXR7+Z/Q8QJWffzr5Z
# DATA BFz+GxMsgaf80pt9h38YZvnd7Nujv/cYffnl0T/Sn6+FcKkCphcx1vJ7Cvyb2Z81vZLBmHTbd6BcfnP0T/TbHx3C8urP2+7LTGsc
# DATA w0hiUxiLRvF0rzdhRo7ITKvhtR9NoK4hp4jNRGw61LYLmVIY9QKGt8qAzxZMIjM3YFBgFgZ8BnUtv/I+77igvjDqe5+SxchGlCNZ
# DATA pnM43QtcNsZyacFcHNCS62VizR91NRXkUfZmVFZz611VczG8nSfNkoxVFlJQa5iy14SaxMiRLDcorXMHWd5WW6v61DwO8wdB/1FK
# DATA aiKzGrwd4H9UsmDrtgMcN6JRdgx5NoXXCToYIQw0ahiGZORjAZ7q5SHPDRQFCefnRwsky2Nq3mqzZFlzelpEy2MS4XiWbow/yxiv
# DATA YZanHdpfCNfspQ3rFzOqbzSon2RMv4QhXerlkhwwA/pTbD8XQbhcklSP5qH0idlzgVomleQiljle5wyQ7VEb4yxSzMldFmXe+Kwe
# DATA HscCCpS+qYV1c45vwHEbZlB7m8AtM45uREklw2h/srsbW/28A5pjYw1YlA8SoQJ6HySpCSUjP1lu2OXdpZhFMAQETRgNeW3J0C5h
# DATA 7UTyAuUZRqHxQtZtCw2pfKudkMbIQURmw0Ev5FgEHpsmvMGuGzrapaNdOtrlBdIuNxliNprSbGQTX7Z5fxrr/szGvUNeOuSlQ146
# DATA 5KVDXjrkpUNeOuSlQ1465KVDXjrkpUNeOuSlQ1465KVDXjrkpUNeOuSlQ1465KVDXjrkpUNeOuSlQ1465OWVQV6WKpWgWjst8rIR
# DATA NlvdZwh5uWTl+aTwy0rJq9RqHuWb55eLfb9Y9fx68Z1KveHVG/1So+SVG3NcS7q3tYjDHPjNsleijK76+Qb93fSatXylmvf9fInC
# DATA r/7i3YpPYTeq/Vo57xfrXqPu+aV6vkq3VPJlen0zX6rmy/W5MqmG9VZnkQ9YpmjXP/OrxXy16JUavlecVMoNr7hfb7xVKWfDqLUb
# DATA nXppMYxGxatWip/lS8V6vkGRKlXyPuUFxaiKmOYb9WPImiZyCxw9vyGva0djzJbaXPw1joTX5qL1peaOBVSYiW+n2qhUKqeg5XH9
# DATA 1bQ8aQoWLa9Vq4ZlfwNaXq0TZmh5Yb1TbbZSWl61W4NtbWh55ValUUppeY16xffDC6flcbXPrzcM2Ls/55umosLZyy+sALRtkGGn
# DATA SaIXcW4qXxf9f/hDLfzmcWsIy42dVfA3K5bHU/hsyJ48eDLIXmURspcGcwLInnZArswjO6dVhiqMnap/tseoxHYaGwNmEFuxjUCP
# DATA 3WqBq7iafZfma87OqjXmxDE5YYh2Dj7n4HMOPufgcw4+5+BzDj7n4HMOPufgcw4+5+BzLxB8jtOG0wh5bfNQGl9ZN6AxgkhyiOWG
# DATA lvannqGPoTfo797a7i/wnVSKd3RH9goF8/gTmdZ85OHDzrV+tpJxzd8pfBpHQwrgY/oPfKibxrz8eEsfO0/jUpg8Rr5+vPXawol0
# DATA FcA1fNakqDtmh4IOVYOfNFvJKYS7g9VrDla7A9UvyIHqk+qFP92D1uyXTF1piziifkYLcy+OOzhb7LGf0ByzZZIEAlmjs/20z2c/
# DATA C2cU+e9z1mpfdpD8vFXbl5/LX6rfvsEx+dRPa/TDQxGoQ2lr2UlVOYzGzIOQopDEgxBCMHy0Vqoan4BX7jcmsohuYPZ8eXpyPAcZ
# DATA ZLI108bOc0bomcIDHHe7cEzrA82ie4jAparxK+YPn59ERHyhmsiB3CC1Tp6OWM3TOM1qnncGlTOolqjRpRXKCdY4wZrT2lEr7bWL
# DATA EbLhPl03A7KkRLuCNTB68STeGwejniUq/tR0084BYEnj8mtKhsYavU6oWSzGAAI5R8FiNfbrwXwQjDhzrDF/mfLtuagWf8jy3tI3
# DATA Um2EQgp6vgsQLn4Dtjq/aOiFjykfvWR47vLBLFr89jCZ9oOJqJcfquQdIKEj6sS7HvV3/f5FyBZPWVNporkzU9YAn2sN5/veqihP
# DATA Q+K744kIvR7naPg733cx/fFuOE5YigkrVcy3F1kYZhvlg4gM+OmIGmR4zmrU9bQTnbOgqTgD8GCFASIG9zlLRM+xJtNpmQSZdUzS
# DATA Q1oryBscGvNDehuDo0wBkLaiulkOShXlMTmw649qQoep+pQMaHLiKFkhLdUGYFHrSlm6VFAFYnEp7z4EvsOhx+CVYZsKSstPdRX1
# DATA gPI+ZxSyYtU7a0lTLDwdaq0knhGNp60WRPK5XJhJjGoS9xlfLOOAaByNpxDy8nSmGR0v5d4M5QVmsTtQuqmboR6fn+mHZVC4CYib
# DATA gCxMQLIWppuCuClIdgqycmLxtLU0Fa+DmRa9YMSw4QAzDFscOwmV7p6WgpwTi2TUjlaHVOijUCYzls7jxBaAxFjZPwA/aSq4kHmJ
# DATA R2mxU2rK1HdRKeyHS5QeN1Xb5NSObr3BS5tpvFuH6eyIucutadTvGC0+FRl2NC66jdXhUQtAr9HbstrPwCp8UhaWsoD0jyk821xh
# DATA FYEes2K4Z5PFWdm9QkO3lZQsBFy912whgFWqPr8sGyPUy607TM9qP/VyzD1savhhDR5jLDUbdR/blrFy5M7fThNUdZjhTf60+s52
# DATA Pxq0OKL4sPo+6phjbMqiO1+Xj+m91yVtt+Yw5drWlNV429TEiLLG0MyULjYDS7NXZ6RTyzkYd8z0lDc/yERV5WM2H+bAXLyT2nQH
# DATA srNAJrZTvr3iPRqYZMzH22QqlCPLt+5FzGrqhAwTotZaFi/BIE4m/UMFv8RPsBKNFDuv1QivKxpOZAgMRQ4TuySTXqz0RAOBnmvx
# DATA WAaKD43ULLVcnhZr97aSwvRgmSnrUB3UutwMrJ0gAz+kOXGffffRuE3TxTQLMUeljgEoLrujU7MceEqoW/hUbdGhnuwOrxKwbcx7
# DATA K2G2D+IWHqHeL5Q6TUXxKJFFM0UB47I4j+yyWskJ86u5Nr9Mk5MMex+Sn9Qu9kKTVfAm8D3ZPDIILsnIgvchjZk5j1XyIjLCDpX/
# DATA SUHEqDsXSpzsVhF3mObM07DBGLewcx5ZZTqeE2ZUfW1GqV5Msukt+HHEnI+GVq3iV1OFOKBYJuyICcZ9tXqqfTNwImAbXACtWlnp
# DATA 4mk2fob3b+8w9ReGWALEnnwh5wI4xn0et0NI6jK6gm96qm2yeoI2+Q5AdOjTqN3lKdF5gVyZ2mZfpuYm1DqVkdbKWxgkh1jc00Q4
# DATA eoRsfpEe5vwUWyQBxsuakT/NCuaXNq9h78RUxDRG9sNDdhOkdaxPv6QWjvLuisOPZrfUBNkTlxpryBDq4dlhpRdR1aKoWFtQB8aJ
# DATA nFjVUbJWxAUFGuE4ai/Nt+xALHvr7IHYXJFsuPVerHfBaeVpNsHU7jQ4RVRJKkq0zu/CcQyx58UBkbLERuEEaF4bJfbfBSTmzf4w
# DATA e+Ix1gv0rz8f/ZfZk9mfZ98uYsT+n9k3s+/ysz8BAHb0KwDI/gJc2NFXdP33s+/p79/S3z/Mfjf7wTv6WkJH0N8COvZk9qejX8++
# DATA O/qa/v0N3gQWGb2ZwnhCITzRYLI/z544mtgzQIEeysoP9vG0lUp9SoEehfGI+Y0MWOehndqeGIidGMrn7G3EQGO5pJUYLt+FPjoV
# DATA Vuc3UA8SiYQ8O4/XUsXehLnE7PbhocOJ2T4U1RFcNk0sWyAXixGLhtYa7uu6lupfFlliwwkOAZo+Fl9lpAvH58kTCyaCKOgFCQ2n
# DATA sGDJ0o27XYcT27TUzp0pdifot7HqGMoC2GEKqA4GvNOel0D6vE7idTGV8JgLx3J/ZpUDJN3BIOTJL8YSXkeMfhEyfcPrROFkCUbs
# DATA 2Eq32jrJtKWnxxA7NgWOI+ZG9/MY3TVP7MSD+guxKHJZA/o5j+cbL4acaDS/pMFcaqSdB+l2q6ffdC4CJWanVRzDagdHL6bnsPiQ
# DATA TShSYGKpCwuLRGuS/jYY7P1RIlQlTtokSB6pvSqIQDTEyTEc41NZshlKDAAjGar3wetSsKZOSnaSaiPDelvbBIBPxdhoB5sAa1sR
# DATA GQhL7IIpdBeiyTJ7QFkDDD6CHYDVq+QRBWbiEcE5zrWJ6lcfu7Sxh2w6GUdSZvGwHY6HieOIOY6Y44hdMEdso5FmwxMYGxrHl2bk
# DATA n873eA4mvqOJOZqYo4k5mpijiTmamKOJOZqYo4k5mpijiTmamKOJOZqYo4k5mpijiTmamKOJOZqYo4k5mpijiTmamKOJOZqYo4k5
# DATA mtjVoYm1q6VF0tWmNLFutxI2niGamL3sfFKMmF8te+Vm/bN8uZj3KX/q5bxfrfXzFWC1/M98v5yven6l5PnFklcv5ese7sIdfgMY
# DATA sGzWdbrNZr27QBgD4KtSbHolekel7lWa+SZdKHmNGoKselVgvDwfYTfxunIzG2y11ug0ukvAXOWiBeYqNasGzOUXs/WhValXwiUB
# DATA VCtWAGWL7NVYrBKVZWSwUv2kz1v5Ui7XvTLlQ6nqNfL0l+8PShWf8shD5hY5i1cnxC5FurNSrfaq9cYc6cw8sEA6q52CU8Ytw3DK
# DATA uJFZnDKqR/V6sAGnLOiWM5yybqlTb9csTlmz1q2nnLJOo11pVVJOWalRK9fqF84pG4WTYyllGF/0fRtgvixHWZndZIUGL49hSNtZ
# DATA JIGZkDXmLDPTrVR/6lXpT6nKTscMmktyVEJQEd7MqaZSZRxrJTPdnXt7qcK+QHbjzdk24nlag/DS6cpl4rdmCM/cpl1gDtnlkF0O
# DATA 2eWQXQ7Z5ZBdDtnlkF0O2eWQXQ7Z5ZBdLxiyS1kcFoerExwmu+8Gk16h249pYgOz7+MtHMai1P8MJs11dY3PR+GifKVpFgxVajVs
# DATA fX68dXtEE7zHcFGG/UPKjWsI+hrlSncqcmF8PKxr6Vyps1a8igRSFpBa+jBXoA5nQYMMQcqxm4APaeOAijmDJXp/jrLljh2f9Nix
# DATA O278vB43Pg1e6wocQ2b3nfZ3radsiYCViffSo8pL+FpX5fDyM3WG7yKAW9nj1udM2pqrDKdFbFmO1PQQucrpFAsCeUYRkFeqK5xd
# DATA vfKtN3iCz7pyWoeOqw+EQodKb04OwprqcxDQE634AKedw71pH/J9WnZuADnRuAs1/M50zBU0GA+09L06E8/v1hG4TbZ1RMYvb5vV
# DATA UdCUMMqeLhZJW6zFOYGfyOPNKWKZYKm1z2mDnh23BZyobIV4cYdssum4ZYQnX5CjnlYYzq5ydtUasTa7cjldF6frclKDag1u62L0
# DATA Xv5mGB+g+xfFgVawJxprkNxQA5t/+XJi50DX4hUItQNEX8tow/NEn65+MITeQqhkWIxbzNt+tLczRwIa8jpQCtpRQZhuSn/P4JAo
# DATA 0dQlQ09mELG8bbGAPpt6FtmSI8YR9nKmP66Qsxc/BIA+tmDLCFtcabDfPja++vm0X9UXUghXo7gsznaMsV3HjvKaCLOnhClNcFen
# DATA OjbIqGPiqh41UdXfM7iwtfH018RyjqCk1pfQWpXTRdTIuapblCRUqlsvy15TFU+1xmhr+aaXpHeJ9iUFNP4qZut1CeJsFCiL2WS1
# DATA b1v4SOnTK8RLgGZv9AFfh+vJbsDcoFkrJXwciYoLD3focbQL6rMp9ULQKk+me3she6ABjOCVCdVBxGNgLABVYlVpjMIc6BCAir6m
# DATA cQkDjX3jqt1BQIVM+Sn746looAcDheBgzzBioUAF4zSRkbwTdVk6ZSL6Q6zs7KmtvKGJj8jRQ5qIo7FEnSiVJGJZZXgaERkvGFGd
# DATA wwC3KdvpOTF2MyOYM3edubvS3F0wbZzF6yze1SbsFVE4vMPqe9As7mKQiYYsY7ac76T5sqkU4DgcRIzoyK1S3XtDmIILww0Lm+1N
# DATA ow5whunASKFRe+1MASDk4W3eBM5CExYEDs19NK4bpqn2PfFQ/wFzAjCejWMaOoKJHnPZDh9QA5/ChFJ2QLA3DjW+cnHIVPqHFFKH
# DATA hmqTHLiqFgZOlgaEuAx7jkLWhPOCCSo0RfimTW3XZMjwMW+PwjsiQA0o11fMCETiLd7n/U2Kwan5uSPN8MJGTgGFPA7H7Qj7HTMQ
# DATA VMlwLhgW7bOECpWXrOC9Cc4Wd6PsTWNoVw82F9/FABMQK+GueyeccD/LyYBpE0zm/G04uGYi6/HhBrBP1qXxtpajNP29TuSHmLVp
# DATA 9o7q+6EymRPNPQ0mwiNYf6SC7ic5pmMkhtqpjS4xk95DYOgpD2GCqY2WPLKMeUhqwdIOO1E7kBJU+Exk5UJNtzBn4WMa8/qH61L5
# DATA Hh8pNuYX40t0Om/zTk91SGQ6zsGTzArjA138PH1UpJwI8BNlvg6hxKfEPy1GGicpq1RZ8O6H4SOmhMAtyzwP5CXfqqqFVqzM8GXY
# DATA fyrcEKgtwkGsHcVBwpPaYG8YJ1GyQOZgQ+w4ne8HMXVMnJ9pF8St5sSkaPZp6zHoXDjRlptbNQa4t9mJfQFk6HdRffU+GGquAaqu
# DATA 6L/racoFUKLvZJzlaLNU3kKXvQBS9DvRhGdlY+q2IAQpUEjFrOGeUwQmLwAWfbcv70QHyalNGxdPszoXAIq+TR2QbvHopTpGX5eL
# DATA FN6iceec2cnP+/zN4uLQU5PExuL8KyA4s+9nT45+Nfv+6J9n33hHXwJRQ1+/ocvfHv1mkYzzb4y6+XeG2mTvnv2RKTke/fTV7Lez
# DATA b47+SYXyX8HFoWs/HP09nqBX/YZ++TO98I/e0T9kSDsWTMehcZ4BsjCD2Yx2rTCy4PkF0iMn21CFC9zlbusAUO4DZVHthawY/AgO
# DATA Z8EJTzQrkSGjPIiCIbjXX0/AeScMuvwWh7/JzDG5vV82/cYqjItD30jS0m6R606X52Hzt2LkMDfyVG/cO5z0BueJu+FNtjTt6aHG
# DATA d3hGAOQeb8XE7Q57c2yJnTvvBpPcuIU5Jtcz7bHGThE1Heb+pR+MB2ppKp18Rom4ohf2UIt+Otu2Mpeg0qJeDNM6Ml3g4F7A36yv
# DATA f6uNj7QdPS3szfqYO+KNG7RPMGhrsM3JxuoXwxd8OeP0eQ7TG43Smw/SFz9GS/UziTYD8uW1hYsg1Zj0CCE5mU+I3n+RbmJge6IX
# DATA DzQMxioTmenSgIbBLuhwQpmCbogUiWIst+PpWNgU6fiqEy5H2eklyCsOfjNujZriZ8bgwDjX9ehtxu2EbuxM+6HeEslLWPAqesko
# DATA bEdhkjPxT9nFytHaj8T1GlJnG3TDyWHGFajSwThdxkQzCrgticomyAFqHKDGAWrOH1Bz/MCx0ZxjE/v1cuzv05jfZ7W+HYzGwWgc
# DATA jMbBaByMxsFoHIzGwWgcjMbBaByMxsFoHIzGwWgcjMbBaByMxsFoHIzGwWgcjMbBaByMxsFoHIzGwWgcjMbBaK4OjKZcCcud08Jo
# DATA /G71mYLRmOXmk5JoyqWGV64Ue4yfKVU8v1J+q1wtZbOj3W0Uq4v8kwoloFyp/9wvlef5J5Vqu9JYxj/hUsoGU242vVKl9J/9Zskr
# DATA lYr0p+41/c/8asNreH695PlVn95V9krN8mclv5b3y1SGIOZU8n6NbsnTN7qpQjf59EDlP5ea9GjJK1MI5cZnPrzIFa9C95RrmXRV
# DATA wkazVlwExEiE8mTC532/MfArlC94Ua0IPM9cWtvNTjNoL0urQs9QKUZkfih2TaVYTdk1lWbRqsAV+XK4pDZ32mGt3T0FO4YrsmHH
# DATA cJuw2DGVUj2olo9lx7S6nW4tw46h+DTaLYsdU641OSBhx1An0QxCix1TrbbKlQtnx/SpFRwLj4HT6Iv0VkN5sTguKnWLjj127pXo
# DATA 38ZPbXO7zuZDGuTxSBqbN8Ob7WRv8bJYGNdVYcn6KVlYHpYqvZr8yYTmKYvGAGV4FDW9f4ZcI0U8l2IKE5aRV5U/xjUqyW7AuLL9
# DATA Ob61xqOCqFOG+fRH/astTLZeeUBcSavZoCyzWZedYy/NiJUBOaiNg9o4qI2D2jiojYPaOKiNg9o4qI2D2jiojYPavGBQG20Qammf
# DATA rZ1X1o1mDL/RvT6fulCP5dAHLu1aPZUyq1Lt3op077XLJvHOTbTzj7fupGpeOKxiybkMKYeVpgumr1lmjTn54M4Nu3PD1skXd3rY
# DATA nR4+7vTwSq3JCzlV/CpqLpTm0sDNyeKnqj9xDnrp0JrDmw/C8BGfcJQ2e0qtuXRsOT+1uTDsK1XulqySUIZo9UHl6L4A2Tl93liB
# DATA 20ZUqp0xtOc8miOF/cML0Jx7e4hDzRPpYROllA17uZsKVF+A+NwDdn2pNJIJonpzqhM0duShft25AN25e3KUGD5AMuVUkg1c4ELK
# DATA lbXn3sNZ68AI0KHlyQgHk4XMS+yFmo7Dc1afUx4YIx2fajJmlAHSw606IebULGUYuoBJpgexJOpTUXiRgIeE6txhfe6NCqm6Zmd8
# DATA qDM6RTUE/QNwCwchS8jjFixUkaHR7xe8d6KuaQ454B76i21RqagOEZWx16MfxyEWrPqH8iR3LwdBItHRRCGlVst1UFTe0djgzRXt
# DATA appUYIl9XwVArYOiKfWlB9/gWJ2Ih04mPdqlIWWVZIDOFX3cn7rJIU6+8zYDGk9YCoBG6nmJn7mR6l6I44DqFLdMWuUOGXeOl41/
# DATA xk8eO+Sks99T+91Z7M+dxX5SpORT1AHixXyzEL2eI/lGxPLnCo4C0fOhx3t510AkL1k+6MrLaVwEHzIVOTpvOKQtB3VaMqS1SUFP
# DATA m+7hWJWpDjLxY+EUJTxVmitI7GqQUlS7G0FsfHUsD4MGgC10Gtp42+tPB9EwntIU0dhEQ6rkMURsRmG/D2l3jKE9pbhO9tew4L3f
# DATA Erl9Mkyw6RpaSj0ySRXmgHk2+u12NN6EgcZ3cWJ0LN6DXURBUOyo8lKtscwuNvn4/EjI2xAOE2ipBwlLqEsL0RrPA0hYj9e9n93Q
# DATA Xubdb0oLSsi8THgpuuC9GycTbf+JuBCzf3SsbyKDpH2BvQTlG+qvYRtA2J66EarqLBsyH5PnXSTG6hmcreZsNXtkcM7WF9fZupo5
# DATA +TQlHN/lxUpdn5UAGx+9tqCUkNZjOMI+tNuk/aTOmxy7ERgwyU407TgseHdTMUCcwhGVNoP24TJkp0Fg6QeyT5N9B92o7SU03W8b
# DATA z0qLt5KlmoGiubihBiSnWBwfaeOXtT7EZBiMx5onxIdL8B54fZYYieqM4yLtUq1zo5LyJ+UnU54s/WMKRDRXOMeBHQk5HHlauZ/i
# DATA ft9KwVICpFk852oin1+WLQHq5dYdpqO0n3o55g4zdd9h9RkjZr+vl0Yj+ENjZc3N3052A7eq+GD1PXts9jAyiz+tvrPFdhprZI/F
# DATA StF3XpdUpfkg47H2FsoKtO3nw9CwxlW41ma0PJ/BuGOc8LzgL+54lYNWDsyBpHhnsGn9spTOVWg85Zy4bRIwH2PJyxEbbHcg4hiN
# DATA IWSKep+arbDX8kqTMycSo3nMzLQGKQ1jg7gTsh9/AnsWhp+24ASlZDsT4YA0Up0hCw1pI3vi/YIG3ILtX93Ql+qZbXJsaWSTYrJG
# DATA S5gB8Irlbm5E9IzldJ23ZU9UPGnlO2EJ3V9dQroaSyHdH7EPNltC1Iy5IxGPO7Av0Mrskf0jbtDAk7qurH6LHWjWQPC8rIKI1GoM
# DATA 9VFMOVC62MGorJSzl42dgqtfMHc3LZi7wbjPorJBf6AL5n7cZRjrkEY11kw9wCSPRtC97Nys4N3ejyPMjCnvjVs/Z7u+uVRG1L9g
# DATA ctZRs0RMD89cHnbEL6080r73hOXx16vLQ/fiUh5/TQbLQkc2bbenfVaTxSKgOkmoGoeerCqWHvVSvJKA89g0ZBS8t6h1HeaoCMkM
# DATA iaO+qBwPuBeLBwORfybjYiAsMfopQg6a9eKzF1SaoqtfTPc2LaZ701Zrvj97lUWsVW8WDj+ND9MeTItxFbwPI5rudqbU0e/JUpSR
# DATA T9arQqmFB6Y25VU7mAod78xlYUf76ndib2zaib0ajTu8Y2AIBxA1jqHVeHqieN2bDqJOHguFLDGuyoNHnYQNe0gLTWCZfxhoLnW6
# DATA zm/z9lDCprejkMh4UtsmoIUM99CZy2kxQacqraz9J9sYbfvPXJG8v/VerDccag1uMfnF4ualf4ZaBjRjQXboUlYLpxfDRHumPV4p
# DATA Cy3pxWEGhfZ/zf796OvZb49+DVYZMGb0+avZN7Pfz76nv3/LeLQ/egw7+3b2p6NfL4LR/pUxak9mf6Jnf+fRXxzg7NschTj7A31j
# DATA 9Bn974fZN+YlNkmNbvrz7Bt8Uhy134OKhvfLe3+Y/eXonx0V7RmAcpttDrzlNZ4caOyqIXNDvFjIqzmeGfE2qxAmnmYBABoKdwLL
# DATA yFAHIHAGdKAj0A0U0ZXq8XjCe8bwXFeWsIxTAJ6OteQ0KMujKYid7/Bptq+Pu4jLpqfNF8jFIdRotAj68V6K+OIdhvzyeQ739W6U
# DATA dtNvRBML33F+DDWY0urcBmpoLCM4Z4PDpx1fWufOT3tXMOBei4wL7OiieX+Pxh0zvcxpIyuJcRgKGQlDFslEd6f2tGJ+o0jjj6GS
# DATA EqadE+t85cimkuXIccieRSbM6mMCAyoiwWtgsJossNXW18vVRsxcK3tagLX10XeANTf+n/P4ryFspxj2X4jlvcsZ8s99xN9owD/B
# DATA eH/xw71UxGzSzSh/tZrPRXDbsgnnQZIzxEDHTKpbhwgpJ2cYx1N5lcR1IkCnZBBg4cssvXnSL7XCBC6tcIylSU40DdTpsQUVvU7U
# DATA NWw3Svahp0gmGzLbxspc4201OLJCBgX7JcL2I4xNCk3GdUy4V3xqmHcCCW0uSngPVTIRGhcvzYbJREwF5EtqOdxUFDPQsyZTCmEQ
# DATA DKddfB7bRoLyvMJPwDbN+DAfDx2yzSHbHLLtApFtG4wuG010NjGJL9GuP41Zf1ar3oHbHLjNgdscuM2B2xy4zYHbHLjNgdscuM2B
# DATA 2xy4zYHbHLjNgdscuM2B2xy4zYHbHLjNgdscuM2B2xy4zYHbHLjNgdscuO3KgNv8arldLp4W3Fbt1sLuMwRuy645n5TeRraqV640
# DATA PqtV8+Wa1yjn/XKpT/+USl6j6vlF+qXs+SX6VMuXyv1a06vWvGbRK9U/K1foqleuepXSW77f/CzfyJfrXsnPV+eyNGx2S53WHPTM
# DATA r1dq5coy6FlzseRKRa9SrPaq9dJ+ufYWfc2+wISVpbCVKAWlWtWr+3m/MchX6l6l4dWLeb9OXypepebVGvRl44j55YWYVX1A4uqf
# DATA 5ctUqHnkRe1dCgCx7ZfpQoYWxzs5sy8Lu/XaCsydqsDtaMwn7B5LpS+l6De/ziA5VjWoZVuACZYCgGHjydNFZK0nDzca2Wrf7fJ3
# DATA 3f+yHCqLv5YbVG8ojBNi47gZaWyctEgLGxdWG5VqNYuNo5sqpVoGGzcHkhNsXLPTTLFxlXatWq2n2LhOu93qpti4ZqfcLIYXjo1D
# DATA +zseG1fWRoGYBPqZFfw4JHPOv1j9qVehP2X6U6v+1A5ijhf39oCmEpMctgIjvt57rNhBX+2Y29OkarF4c96ZJ+6eXGP/IMerZCtW
# DATA xFQ0AK8afb7pUkGhYuWFVx5ng/H0foqMQWLmS9hVrV182suZZdqpTCrRH7+qTX72FUUTsrDaGZCd9mFTv1xawM8VV/PlTO7n7BxY
# DATA Y4ock0C2EhxHznHkHEfOceQcR85x5BxHznHkHEfOceQcR85x5F4wjpyyOLIdQDSk8Hdh7328JW2OEn5NvkMRhrOBTcyPtx4EY6jQ
# DATA 8iOe3IzmdY0vULV4A5vptv2da5Qb7UHhY/pveNs6Jf76B9ljePzwu8GkV+AZ+jaH8zO/UEUI6fG+JYfGU+VbSHGZbl+j5tJjK+4Q
# DATA tTtEvckhavtokztL7c5Sr9FLfrpnrOVocE6f9V1y0vqeORcodSSXVVYzh3rlwKoSZOGzxLCjD5QOs5zkDVllPz08OQoOMZmWw5PQ
# DATA WhlaJyc31kB+Q1SPW8KI6oBAhVcHpkNHR+B0jzfRPW4HyTRQsmn4tPpOdKmUtbj1Q/m4+l7qYDtxzBn9vnx8FhSQ07w4oQjindUi
# DATA iDpXRQSRjLLxYQc6RMFwP0hSBUScnKTmBQXxdsxuk+lohHPP2GiAw2jeWGQhE+A55DA7e8GoqYUFj1p1hKPDczo6PB52xoc5LwyS
# DATA Q24oZ9c9nEvDpUlUWvXv/BRDTU1WOtWwHcZTmJFp2bSnSY9qbsgiuTiDLkeoA5GrZjMnNSJgVcIuEQwDCqoH7h26iFSZWuk58PHw
# DATA KeoH/KUtzTw5kzp1moBnoGA+3Lhg7lFVz8OtcggNcEs5lA8256hERiG3Hm42uoEwSAYFR/0RGo7WDcU5QihWQTE8HLFtiAy31DRE
# DATA cABrWzK+Rf1ePGXp0bPru2aScmmldOrO7Z1NO7d3I+ycgYbHdGwpI9MEheZ82BU4iUe66XSj8QDipNORpwomHrMEG/8q6iUHlKhx
# DATA 3JLubhziK+uGTYc9MqqgbmDLeJylSDIxv7QSsQbJExbJg9VFYoZbKZMH4yDqi15KQGaNKRT6PoFxAvstlhzu0LQHRh6qpqFhjgPV
# DATA HJRmNWDCWmkmVZJIxd5EhKV/KGpvZy6YbPSvflu5v2lb+VDmpDRBjUZUhU3BoHbDcqapu2wRgmHNwzhPR6HqMUp4vMc0HzxabMxV
# DATA yKxENMOVSPiERa1RuvCcnrko5mL84modPw9yIvpx591y3q1NvFt2FXPeLefd2tiLtdIJdjHeLRbeMgC8wNuLYxHF076tK6tfu873
# DATA hSMNnu0BW3BqCd0UG0bUPmR9LeNtUsszjGYaYv89T1TVQul2e7Cj3F66YcqkFKUooZrnTVeWXjGunxLvrh2j50YvNojYQCrxtupB
# DATA wFte9UbecMRbrwv+agcZryChlseqXEdGtSzrJ1M3mpjpBxdcU74i9MLu6dzwfK89WO3H8gtVdiBQYFE4prsL1cz9C74sZWEZR6Fs
# DATA uqEgXtfyhXO9rGUmofwoCny4SKdKdl/Zpkt6SZp4JObZiMbDiWxIvy5BnNEAEiMFg5HV3mw1ywdjcb8KMRb9wIJKdJ/1GofaS5uT
# DATA GQPbcOwVCfaCSHZdYUu8YKRo9lDwDOQuracFjwstx4OfBWRh8co0SOhVJto6xutgTY2ioWCsECZZxEaCEAuKrKCGQ2OQdGwdSvMU
# DATA Yb4ACpT2KmIy3QO/lncKpGuYato61BKUrFeZyk5O2UI99Mx2Ab0nbsQ2jMbLIqufe8MzHWqc6elMz01MT2drPr+25krr8AqqVfOJ
# DATA DnO6YNEM61tm6JswOzlWoJCPQ1kmTLQVmj7Eskvc+V49deurL/nKf8s5nVsvUw8637D0sUCEa45wNeSEn3VmUS4Eff42L8I9f1xP
# DATA mmk7xmRB3nU4bIv5bfSvbr2/cNqPd/BRIS6Im1tP8RdOywbC4umxFW2PzcHBD4JDnr5Az9kYZnd4yU4mR0OzKAh/4h6FNDqU5UWZ
# DATA O4FGOAr2ee5S8O7xctZEW1DqHmWfoVbCZSzOODZ45te6AqyHk5WmaR0bVYL5yvT641EfoSbRY2xdl2VIqd6XDve4dOMpxZRRhdoP
# DATA +3tT6i5sWNm/HX199CvGkoEg9i1//hPQZYwN+x2IYvjl6OtFStn/bn78avbd7FugyP7CF3539PXsT7iU82Z/mD1hFNmv8B038OuO
# DATA /pH+AET2W3odQGbf0s9PGGX2HQXwPX47+pKC+Q6wsqMvPQrjCV34R1wEGs2xy54J6xBp46kX/CEsV65r7w0QSYPxI6zyBcMwB7cH
# DATA zUrHPHccBTL9wSBDM1QcleY1JOhleNMhB8ba5NOoz2xUatEB7+akiWUwEUhqiK361JmtpZYJTDqUgdJBy2xb0eowLhtdNlcqF0cu
# DATA 60RyDjMxd76mrnBFXaCXYdwzd1Klk5o4Pmd4Gc/zo4Q3IKA58M4wHVVHMNus1M6dYqY7m27EzwV9cSol7V7Ymco2kb6w4yH5wSBn
# DATA 7sU8Vnv1/Gp+EA1hawd9qtzYR3JTe3oZnSFW2DikgAWkEA3RBYsZqCwjaZN9g2/etGquNnGyTe1p4cvWRt7Ry5wFcG4WgOaWnXzg
# DATA fyEcRJc56J/3mL/RkH/CEf/CB3ypj5nE2/SyK9F8LoJblkmxF8ocPRGPFFO4vbib3bfH2TDpUSz3eN0EjS7CPk1jGTHiaBCMOOHy
# DATA WvRRcm6AaieoS1hq0cgk2a/JI67Ue8+IsyUbYss451Sl8Cg7pnidDPgAgoi77EAbBlQECWLpdXDgBy9/NIwP5HRER20uBTZqFHJR
# DATA 9+LpGOwvZlBFraiPrIJ1x6AVGo8YNwVjQTQQGM9lzhAokNMwXg6fchwzxzFzHLML5JhtONJsNOXZwD6+PBP/NBb+GQ18BzJzIDMH
# DATA MnMgMwcycyAzBzJzIDMHMnMgMwcycyAzBzJzIDMHMnMgMwcycyAzBzJzIDMHMnMgMwcycyAzBzJzIDMHMnMgsysDMis1KtV66bQg
# DATA s2436BafIZBZZsX5pByzGuVJsdKr1Rr75Wblrdo8gqwU1trdxZws+pSVlV61UefPZUDG1OcKZSx/bjQ8n3K4XCkO/EYxT/+qz77+
# DATA PAf1opzvdEvLoF6lxkIUSlWKQrH0mV8ver4PBJtX8osTH27jxnH4sHo1qLeXvqlaW8Ch+fUquGReuZRvVjy/VgEEza9SxvllJr9V
# DATA mse8rl2utZbTyiyIWh7TgQAC/VKjveYSkBnFJQWZUaQMyExwbGkLqJS79dLG+Vtb8qpSsZ6+quz7F/iqshDZ5FWlWv0CX1Ut2alq
# DATA FC/wVTVG0elUlc85A08EleMuTUPlpHe0oHKVUq3c6GShcvMIuaVQudAP651qCpWrdmpho2ygcu1aO2xbULkyvbdRu3ConOwuzMsy
# DATA gx7myjyD8PTqlLFdGmL+2c/MQ+HeDKkzj4LcIv2tsoz+Bv9nff8gVxP/pwp5EGwGeSvU17k19fQsDXR+gcQ273X5LHg2VclkwmFx
# DATA ixWur5+0GtSBdbJOr5PZYR67a7FUtRoMZ2XVGntuIc7ZadEFWoeOMecYc44x5xhzjjHnGHOOMecYc44x5xhzjjHnGHMvGGMOdSGa
# DATA 0Ax/HECLnSrYTYOd2731uZmTjJJdrifSS/H5ZVz9xGr50vB3b5lmH3W3f8SPqoa787ni0mnlIoihypkvRhyNuKsW4/LmF/LqzlTW
# DATA nnftgH4muDtcShF4zKWTJR373ry/8zO/es2vIjo6tFsSQGtK80UUqokZy82yAu0wDDsJeHf6GUDyRIYgMdpL3fBAOpCRnMoTsS+6
# DATA xCcYM8lBRuMU464268d4sWSVLD5t84RupyCLD9vbQW4/F1EhBNeUob2/87PtiJpG8ZVa8Ya/kyti0xe3eqw/7Q52b20Pbu36lUrx
# DATA lY+33qMqyUcsOVRkkDJ8OJ+6/ZjmrIPrteLOT0uVHZqBdVjParuU+3iriLv5Mf3M4Kd04+JNN9OaI1mOGrCdcKxV1YHzaJfjt43U
# DATA M2rwP778F2RschNXru0uK8zt6OVsIb7iV28UdW5yqDe/2Cl8GkdDepbBhRJp9fHakld2o2GU9JQoql/VhYnTsuJwEQDiB0OoTAgO
# DATA AM8z9HB7rsLkda3YsasFNR6uRyZbdiiSN7nAqSTyelZBz7+yzmTklofGk4bzOcZBMobUoWOtnKHFLXTImq2oK52Zd1Hg+jx0YfIY
# DATA /YwVRwn7vg5TP0QDLsIymEZ9EM0pRTiliPVKEdYxRacX4fQiTqwXsVKn9EJ0JO5OJ2kD4F1bWtNTRnYjKnEVZYwuQ8dejBWRcR+L
# DATA FTOnXI9LqW69vt90XuaCEXovNm+oBXMlXL9Cj14NuKxIP8HJcuYhGWHvbTXyHqekb4IxUUqvpEr6leIyKf2yLaVfLxVtLX2/ulpK
# DATA 3zJoEH2OOE1MaFbF1Sorp5+52co3O4gFtXyO2a1yUdsfq3X1KxzPSvX4O2scZm1JmAva+/oAI6WbDyLeUkaxMIPQcuhW+UXlTMqE
# DATA wqSB05QtN+34mM+ETDm9m45nPBTKBOSWdXmuQM7ntfcwbnKLt9+aXr2Yl8rBR48G2jF1E5k3Z39K8Z5puaykI0hPpjABzy4S4R34
# DATA 90TqRhkr2pK3lTOMxkyHJnSW3Z/p5NkMgvBH5hYlwEtVmLVnIDnDehoMN2AxB80gWKVBkxWdsalgi/yv5ZwwycDM/AEjoV6hYN+W
# DATA HoJsCNixfINnX9wia2G4eYmblxwzL8nYn25q4qYmx884nqrEHcZ4VHAdCWROP1W5e8NMRAR4wJpPpq1R6QUJi1xBcIo1x4wIVU6U
# DATA 0waBOC6NEJoWa5ifXMyhF7DNxsZ+C4/WNsCEr/mhCM+FQpiFqxTtmxJDFToxUxpmdFH2JJ9NEc09/m2aHNKYO2SmFyVQOoucghDJ
# DATA 9EgPtAyk5+4ieaQDHfXiSbw3DkY8VI9CGNJK3jcas/SYJDE77E0Cxiq/G49FWVeNdfNwU0EkW5afpFbMEQuHxh0Z+rYDhUHGNkHV
# DATA sYnvHqtTB0CRQx/utvDTBCvRC2y8KDzkIAyw1Bp8e+tiH3XYqlsb+XnjUVJgkAICEU4MQRgq/hMDem6zIJzCX2hN4lRZT1i2We09
# DATA VSwtdNnCJ7B67UDq75o03cYO+2EMcut8ssRMyHJjF1QVTUUms/Au3PvqzchXMtt6IPgqZINkAf8AYC8ij7XkNsu2wajJoRINJSlg
# DATA 3sF7G08TlR8q4Ijy4fZ+HHVYkppV2gBQkCylASpmYuwAUmsjPunGu1OWT+k51n8jNBHlAJdJmY4zFtQzwtVxV2Zh0KEbDOKONG4U
# DATA Hl82ZeXpw3Nxtwufui47rWEtZZjzRtMWWSjWc6w/x40w6MAC8sZch6Wy0tjF8GJ+pQcSOw06ZGkn1CbXJfE+0OAK7jXBIGIlEYQy
# DATA eSH1DBG0vai7o7SO6PnutN8/VLwVFVN24yRcUSXdgwypkJUFpU846MVKHZE6SOwEpSIe99AOpcDQx88jasUwff7saUcLc7b0xmrQ
# DATA znR+rk3nk7LCnrI6tL3nfz0s7AFGAg27ZKNK6vt6WtjVUZN+JiRVjyNIpPv+NcvrPKFiWYXs82aKzSuOL0WKKfcbq3mjUHkXGhlB
# DATA UiMSMWvivu0ODUe6E7v1HmuXCFeMpiqsTyyTJnof/Y573ohSyxm9BySzh7DLhUZG9Sa9V2YmsGlld3oMCy+CFNmhuul63F/VPMVe
# DATA hp2L6stTi2CZg3EtJgSuWENyXtAfhwXGMsSjMWp0EppmJgrOgZmuyjYbMuwHuIvs3Iy3lWxuiBbbWuhsafMUUnJqyqLk2sBdWGdb
# DATA sPWeNysvxZodhC0lfm1Tzf632Tezf88f/f3sB6aMfTv7fvY7povRp6O/O/py9sQmjB19jSuLgLP/G5dnv6WHv2FE2TcefXlCF7+l
# DATA y9+DTDb7rcf3/IEZZ/8k9x39RoHMnoCkRi/4mv79jQKZcXyeIE5H/wAGGvPOfjf7gX6g+//o2GbPii0rjRwNT4uv85KVIW9iHYjm
# DATA cKIuzpO3mIKboNUjjtTKP4DKIjPkxXsU77OXJxinXiWLhIjmsRZl9tZ8NBzOzLZp047ismlmSwrm4ohm4lNJFl6urs/fLjsIzN33
# DATA woRGoLYM2FxI54w2E/eS6PnDtSILf0wtcGCzjQrv3Llmtz1L7zydGZgawIvGENKZ9pnC0TrE3zhNodxzoJ5IBMXOuXP3A7pfNM1z
# DATA mlOh97sYiAnbP/uAF3t0sb/AM9uwZq62cRab3dOim22YFMc5c9bAaa0BjTU7nRHwQji1LtEAuIjxf6Ph/2Sj/yUO/lI/F3LCQp09
# DATA lRZ0EWSzhUQy3YyyKlmMFhhnsqzsUfVETb0hoKec99aDB3fv59TBUrUyzCXDe0bHZD/wyg4nAyM0nBIpTWmsylJ7HnSe6jF3U7yZ
# DATA qQoe5TWUwbIGAFIWtYE5S42ALOBsNA478I1kjQLbGMhxM0Vn4cHAGLaVecBWAThUYh4Kcorjn9BrUroZO1WSw4SPUqp7Wo5v5vhm
# DATA jm92oXyzzcaajSY+JzKQL9fiP43Bf272vsOeOeyZw5457JnDnjnsmcOeOeyZw5457JnDnjnsmcOeOeyZw5457JnDnjnsmcOeOeyZ
# DATA w5457JnDnjnsmcOeOeyZw5457NnVwZ41K81a7bTYs3K33m09Q9izhfXnjdBnnLkq85gSJrStSilzWMyvlbK5XhaWk2R7I5NxnUZY
# DATA Dbtz+KZyo1oVVNc8vqkiWWzFQ94t8RD2VRqP8vyhtVIajco8tm4ZL6xm8cL8ZsMwqDKEtJ9UOg2/Xl6sOY0KVZ1GT+qclbyg1mq2
# DATA g6X8tHXJKwkp7YKSV7JoXhsnjx46t+SVhfF1Qckrq6dPlDx66EzJK5dKV6KRlMuNi2sk5Zp/hkZSbhTP3Ejs5J17I8kk78SNBMk7
# DATA ayOxk3fujSSTvBM3EiTvrI2k6jeuRCOplisX10goFmdoJNV67cyNxE7euTeSTPJO3EiQvLM2Ejt5595IMsk7cSNB8k7XSGxga7Hh
# DATA VarV/UqtV25W9vOV2iDvN2tepbZfPg6guroRnIaGyZauoWGy0WzRMMutWqlRPQ0NsxgGXd+iYZZrYaNiaJitdrvTaVs0TL8qP18s
# DATA DVNt5pXZneXsUctuho/JE3Yy0W2nWpPX2Jdsm8iEivnr4j3zWxUWl8wavGRWaGCrjCyaZUJVC+ZrQ67x6ln2MT0LXL7ZML2bZpN7
# DATA 42CQWaM7LrnqmSXL84s36JX6hTxfvDv1Iq7aISkv8qWIxBWwEAiWGhZRn6raZZcLms0mPDAng3eyx2hJqthtuOB7XtwutJL76Wid
# DATA jtbpaJ2O1ulonY7W6WidjtbpaJ2O1ulonY7W6Wid50DrXERz7kUtBVDE6hxMTwXH1AwqunLdL1Ya1XrtZmbOoh7jw8N4TCMOyTCf
# DATA jnDlmo8nS5Wbio35ujrGDv2A4aTXPzScK0YkUkyoXr2B/f3bJcYivhm9KkjFd3DOXE4pj/rTxINgs6dexM+qKK16/rZXqv7UvC0V
# DATA 2pF5KeXBfsiozm2Kw8+wxr+zLCSbZWidM3WCME4QJiMIs3jo2KnDOHWY06vDrFRSvkjVGN1ZQw5C2guKi5UcsNGGd95YEjJXR8fs
# DATA MoCGMlQy6EMGMlbh4KvHgAT1k5luPskg2+BGWAoS9C2OIN9U1HcanOBqmqAZzsESVJ8RNguWjDAo6iR4238TvXocENEKziTFvmZS
# DATA Uz0+LaUTJEOsDfQA8IqKSbD97vHx1c+ZyJoLVkw3y/QNY6rtIG6nEEqE5Ehqt1DXNYrC46pLGkgKnkwvmajXj4t5bU2sV0L+TBeg
# DATA p0w8HqpCfuahf8tIf8ZCDE3vh56J6piwPLh5dIy8DmwDLtJgwHMAXp5hQRg112zTpIrVohlqgr2RNL3JeQc9qnxkHI73Qis0lbvd
# DATA LvW1rekYvg08R5OrcQiFpmiiBX6Uv1pmHgnLcrMSE1WpQzGQWQfTrmcF7048YLcYdX05JdYz7Bj9p1R0SU3mOvJEMFa6SKktk0Jm
# DATA BxSv6Zh9q0p8aANq4POmFOOYJ24isGIi4Gz+F8LmPynp5KooRdo7JdYjT96MeMQUtURej4ZI3JBVe6htDcK17JOnJy/5bKmrHacu
# DATA PbfH4yLAJ4sCmucNP1mmQ7oUgJIpO70lRiryMsDfG7DntYmw9A5W9Vx7x6tiWhtD44Ry34r8x7jKiAUHARIRjc9gImWuzM1NcJj3
# DATA 02m3xiu+9eDdd3Lenfv3c2oclvbCw4LScgfEUuZFIrQ4gkpooJVUWamRSsHIfkZJOm/QYDtu4NEEw/YaouJ96Qxkw9t6WORtKxKq
# DATA EusU3YYS6FDJo3LsOEGUsE4Iml84bEMRdBhS/JQea45qL1XXnl5mE3nWrCrrWjRntgM5JupacFasaR1tBVNkg1sdMAzFnyEwUpj9
# DATA on3PBvT4UEliqlgWvLuaU4OY8+qY7sgCrxtE/el4Hc3yngSDhatVPMsXyAK3+2tngzsbfKkNriqJ88Q7T3zGultpvF8d/Xau0xip
# DATA U5xz4Imn0HjgxVcTJdi4F/MgmRUf1y70efrZdAScYMH7OfaIHxpEC93RmbYhIjPAWGykjY2/nYnGbO9sLOSe6hZI88TXWy9rw+8+
# DATA jnlzw4Z+RaIA2DLjUH3By9eNlTiR3nsyxkcR5sar2uKsJ3tjHNMYTA27t/SGD2RM74LavOKWD2GyIZWixc1i07j1Ot55Xb9fBqP5
# DATA aChDVRlwxuLhN3VuvaY2J3INznkYVrrU98dUZoz9pKo26fCdaozIeTIY57TUNjh3wBQnPQm3o6K1Ih7vBkOqUx3bFjSRuZ1K4M/9
# DATA LlGwTTdjf1GJjkOId/Pigba8jo/Iz6PxZApFdZYSt+KgCpjNPK6tLCnPfco47pvIvD9iRRVzA1XycMIq6SMePCmD+n1d1RMrPtdV
# DATA QV1XlW4Fl3499vu+tvPSvBeTL+gMaNDXs5yU7aOVxBWpPenF036H26WYs0NYfth4jqmVqKtLARc8ti/JAu7HhwMOguxz8KwDiMNb
# DATA MvRg0X8at3jgVBLz0yGzEFVI64Dgw/hA6ZVr0zmY9HT0PxyznD3Ve4/FTcTZzest2m/MTmeyximYQHub0UtRZ8f34AdmpKY2LpBQ
# DATA gCzq23liBFL9EA52Gs7Dob63o1iP6drgusS8K65olZ5AxPPhVzfufeVZR8T0ekbKVeiF/ZHqz2TB0+qLWAafBso4A1UYhcEjlLD0
# DATA mKh7WLPshAO8wJ5hKbAChSLzQcbCoxXYUzNlx9jgc7P+ifoZDTZkiD9ftv0XX3zyxcfDrZf+6nn/j7I+7D9EhxENp4Cqjg7P/R1Y
# DATA u6xVKn+l1o3n/vWL1Wrpr4rpf39V9P16sfZXXvEyMmCKNkev/6sX878f//jH96ZCiGhTBxJ1eJxBpdhKeC9ynrEfaQXx7rzzNvUa
# DATA vMxJ7Tvud3gJnx4oUFgviVQK2bZ7fNhGf/+U7EP9OU5e4tELnX4/annq8l36qm8ZmweTaUv5Z/QVHMnCcKC/T8l0eemlD+/dvnv3
# DATA 9XvYQL21tfUSn7F5SW2w7Mq+anY2bdNkshPe6CZbO7ybESdDtsDgu0694nVQfa+3+xHNYLZuviRbrbtJAfkAN9/9w2F7Gw/lvC2a
# DATA rze2rB2oW+wUyiP0fJpbWzs72r9UCB9Hk21/5+ZL8/s+s1Hjc2QP1UP0BuodD4b85jSgsI3cynkfqcgsf/cnuZc8z/t8IqdIbvi8
# DATA 3SE3CB6/Ou1i76NfKzcquUdkZd6P9oZB/8bW/bff/Ju333lnK5dMOlF846Mtuk7Dw1ZuaxSN8I/6/skXOyp71MbUcDymoeeXv9Qb
# DATA VRMO0L7Ai+Wy8XV1lsge4t3MaS39fAdjwSRWxypU/uto8IOvcEEd8ktwMAqv/5EcHipEyf2gG75NdtEeDing9gLy6w5Wsndw59w1
# DATA 72WvuOzyLT5tszQN+oqK6wEMmW0V3/k30v3pqa35oLwvXkIlfuklmkLDTfmQ6Ubb0TAZ0Sj8UAqdJ/87N1DEyAJeQccl2AD8ocDW
# DATA RIIp1PZWfmsHP/TD4bY8SAmp+iVcw5PjsID9BLyNeHu89dHt/P8c5H9RzDcfFq7f+E/5T65tZV+I/8YBpnI/R8JeR/Fvb7093Mdp
# DATA H6sn4We2dvgZNRDvckvPJGZHJ0Ju4cqyTTV/8hAndSmmFe9nHjb0qn/Wx4HD9cLHbbJ1E5lIqhjA3hx30BugPyrw7odt9U5UnYfY
# DATA X729s5PJ04RiOgmGbVRFfjzn4fSAyU51dYeqnedvlDtqqqswpuFYxU5f39Xx/Kj4ifygb8Seb7mJDyVuvd2hYtlSj4fD/WgcDwdq
# DATA b7h9H03nutEe3fv5Fzty5fXhvhwJspM6XwmCfJdqwCef1ypf0M0mFju60lhZY718LnusX3ZU4zlLJuE0tBxw4a+YrEunEQ3tHEhf
# DATA sViMfH8OR285kltk5+FpCYYvjOcvPC4W5y7tbqk9K3Itfd/yZH0wTKYjDFc0u7CiqRKF//i050NKmfQUvGNwm16T8/yd+cQsb60P
# DATA P7Ga7Sc/oydxavW4mOkMt6sPPWfFjLO8QMNjOOyoA6imvU4H2yhk3FKgyQZ1b3zOD2WPdQjKHn4aJV+q1jZovq9b0VjWhH+CtSU4
# DATA NryB4ni9Frcf4XQN/qHKRw+OD3n6lJP5cpvrI04yoODQKQtMj0z/ggoSO7Co71W0PNgymNMyvU8tEt0U+hlcUnrmDx80S4Ziupj0
# DATA Auy/kuZqer9diuww5IviyFKmS+FBCNslGB++xsKC8fiQhe2ix7tb9OJh0J7iQLkZydF501S1o29OM5BK7aGyYrhXNbfseNe9Lbum
# DATA mUe0zzxGdxInBRDCtnU4OVx5/+GH995/752/9X4p3+7ce/32A/3l9f/pzjs5rxgD6WHC5NTRz90Oh5a+grqnA4k8NbcwGGRro1xT
# DATA AyXaYeFTKrhtVWWucdNMXzKxE84ZrXhqu5aVWKAC2/4ocxv+2+pwLUF3KU/hU17cu/hocr2Q5vouDnvBuizgrwoNSL3wcW4x6Hxe
# DATA VQkOXfdXN/C0+cZvM+a0vJym2fnOOB7t3obFtSzcRC/RkH26O4zpPQd5zHwjgGQSCYVKLo+S2+IezRTkztIAEUuqInhS27w6FN1q
# DATA 8B1mih7w8TO+KAM7G+wnOTgLJtNx+FC2UO4+GE/VwWv9UazP3XIxJ+umfH0nW5BWi1GFqo0o+KlG29nbNxuudJhzPeDKFrpZN8mW
# DATA mBexT2xi95JiXyiLfr4+WtWPjTLJ9GAyCdo9O66fLJbasv82zXN/baark3lZA3vz/P6487mfq4plwDY07M7hZFt9U3byjRPkrTXJ
# DATA lEgtZC/LAaQvMb92seWjP9c9ULRNxi5GY00RjQdSPjSMtcNs8XiSTbvW06+9/vP3PnjnnWNLjp6kWdKyJ9PyquriegMCDjtqBoCR
# DATA aFtVY54UoefWM+zC7fEee/Xv8i+q6OQ2nOV7GKjfaQ6QV0Y3pUnvvbAqxqpn2IRf+gTdBltMPcj/4NFERSLTYfO5je10MoP7Cio+
# DATA OU++8QRDWbOPgeH0Xud/IMRqAvqJGvGvv/aqx9POhNGgqqu1HdYF730M2oHH6B4Pu5eG8FK2PRqfghEZNXOGyH127r+OWdjWezH2
# DATA cac1sm186C2+3o3Gg7CzhTKiivbwIcyBh2S/7XpbDx+ixB4+3JJIS/FdUVfiGKfYB+FFuP028/+V6iX6dc7/Vyz6vvP/XcZ/P/nR
# DATA 9Wkyvt6KhtfJdPBGh5NePCy/9OMf/5iFO4RXi8UXWRjDGgNWfLFcEY9CDb3VG7juaTPK49lWv0/dwhqvIJYpahX9DXua9OdekMA3
# DATA qL9G0AcbW07A0/sTZQXRfO1NJ1HffOM5hPmW9Fd7ISk/jEMyGNv+yHn/5KQ3FhieuUDtLeO85NhPx32KvHSiOgl0jeeB1MfwOoon
# DATA E/mpZLuMnulAqkYIyu/bdl8H65qmP17rkIvIFAwb7VhRGYefhmopEHkjE9CEy02/94PR3jjohD+H8IF+8WJczBBF2SQjFzaUbdM0
# DATA KUk9R9LTLkmIvk09yjI+KFL9nAz+luOGJzx8h+W84UkoNohu8YaqrR0dnkwyRuw2VR4AbPjZlZmMvGOCgzETPZfioPVMV34qRMnD
# DATA 5HCA/TLbll3Jydya/Z+zb7zZH2ZPZn+ZfXv01dE/z35Ln7+Z/dk7+jv68MfZn7yjf5h9c/QlXfuDd/TV7NvZn+mWH2Z/otvxw1ez
# DATA 746+Pvqv9BM//Sd8veFhHgHLXmKghkcVHTn3WBjAqN+WL4myAXk++zC2LT9eOt3V/pLuKp9ISKaH5HNnOhgl+rdwiHXOh0HSjiKx
# DATA T7DlDGPtbklP1sQn08nx5JjVndSEd/AI3cfIzHIL6TSXTAuK/W4mRUvsh7kpJl5CU0tEK1vgWJo/wAxyl2ePq6aeCKndoxqwrSah
# DATA iOYw3t6RarGzep6KXFz6c7c/hRLNwmuwTXn+LeldMZYXGESmRauknG2fD93DGfojMi5ohpZNiZnyP+x2rBl9Jj/VtP7ea/a0/rW3
# DATA 771+58H79/42G+WFaXYmHfbbss8ttcHVs4yJX/LswjOSWLS8AlfghDNlZ6HspkNug/yjauCytqwcVMYtDu+UUmSDC6q8wuG9/cqN
# DATA 1Hn2SeZb/pPPi7ma/4X1+84rHxd2rqkLn3xeytXKmAfZr7a6hf8++46a//+gRv4rdBC/pxb/Z+oCvvdm/849wewv1CX8QD/+QDei
# DATA N3iSo2t05Uu69sSbfYs7vqbP3xo3NneF4ijsQw5lW2cCDVRmR+RDDB+69cJlZmWlmtLN+S5VwB9tYcdocuP6dfQ9Kl9NAGjq14NR
# DATA dJ3etfXJ8nwuVosL2fC/zn6Pro96uSfo/KhDlORRSilPuMuk9H+L39Ah/iNnxp+RX/R19v3se+oSvzG+bpqmsh844y3NbWX82b73
# DATA 8q7yQfPtO/j+/7P37s1tHVe+6Pmbn2LbyZ0NSAD41MNQYIeSaJtjPXhJyp4MxaBAYpNEDAIINiCJQ2PKiSeTnBtXUplK3bo1VTNz
# DATA Uvd+AEWJJooTO1/B+grnk9xej+5e/dgAqNiZc+9MzhmL2Lt3P1evXr0ev7Uya32gNy9gdV5Aw9D+M+jm03m7b1k8nQUvf/7yh8DW
# DATA zeKxjkBosFH7Qhps7KjU740Qowf/DS7napz0gonAsfiYNfR2j1Pl3vX6vqxOz9YZXeClrja2lK+8kL8XV3uN9eNvyb3vLu5fLpfU
# DATA Zly0e6/W/PuqenqpvPhWysreQD1OFYIbXw9AnY5Rmaxm9zytwcW+Vksn5AFsX+Eneyv7mpLUrJVnDN0fb93Z2kQ8GPlRtbST4Hew
# DATA mV/+4ss/ViwH0Lsdd/5TVfgpVKSKKc7w5TPgAcwfVOV6rv/w8lNFYV8AeQLlqt8/F7NKQIaxnUxjXd6HnazHLacQvuz0mFCnT8KM
# DATA vYAT8ge1tdSSJzio37Gwo3r88lMl5cgesyKKDQ2AbCi5Hb2NsTka1sU43YW2vlnW6cPloQDXJRXgDE6MpeEX2rNUEdiMSJi8AvCV
# DATA YbBAy4os4TmaP1Qx/LfRCDn0kX7JhfPwUPoVDePlJ5FV+/zlJ2pOkIzhWPot0tantG/j5xeeTjecd4qM1YQ9p4mEqgOSfflpQiXg
# DATA oaEEXm7sdmy11S21NOp/mPXc9S02YCt28bA2/bfiCrJKX6Snnn8CnF2NbH1rs2o34xwEwSMqpetbW82t+9u7jdWl5aWHve2Nu/fW
# DATA P1h/f6O5tX5v407zwfadBqexQen4cetRVl8F3Ide6uzC1H6pOtPcvf/exj00VuAgSBTfvLe7sX1v/U7zrz/Ybe5s3Nre2MUifP+t
# DATA YdHmSfaktArSu1v/w97u9oOd3ebW9v2/+U5j+WHv7vr2395cv9e8s/HO+q3vNO9s3nuvuXFv/eadjdsNxJpFQw2tFtxcfSkstkKo
# DATA q2cNMtxvGNpWC2h4eIPKkKUK9evqlSurV4Il+jfinZbZEGm+/ClRmKJgVRe8pO/dRbEN6N6TQzCq8+YZBUuEe4aYQFhcmSINKoqC
# DATA A1F1GYSEzxThfK76/Rx4zh9f/pyFQX7zVOtaIoIf91eY+ErWQl93RY3zSWgsN4WnuQjgauztO/I5mL7jZm80YR8aeLpphmzbvT31
# DATA 1T6C2eF3hSxfu7U22dhWEra1QZYNc3XHeZQNhx11p09TqwshFElUfWjLbR88izuHFFiA+BXGZ1bz0OQgAwdi0oKgkALq4IY/a+D0
# DATA Gs7cPWrnLljRjEBKFcCJrL5J3RsP9xu1a+bHa2HZ4OT6HTJZdS4pylE85zmR/C++/CVyVngEvBZY8W9BFaG2ghJAoNKqLv3yZw6r
# DATA do5jXATqAz7l+cvDeeAR72QjMKHnkcnIiZaYEnkz6QrDczlBofFzlGt+D50D6cE7VD7nAcE/6jf7AYCYCftIbXglX6gDDj5S1cFp
# DATA BRP23C5JfN7ZraO4b/PMPB8Fn6m+/IzODe5EMCw6gf0FYFFcd6IMlLMcXNR6oPHqAOquKaj4WHCJN0TdMBrFUpxv7KW313fXb67v
# DATA bMBplO6Xa/pbaZQpvZedoc6ukgTaR689Y13lFdevogetWisg0z/gygHrRmb4nAQQkNHgoZWlaUGVZKlY5+8Sp+NWtuJ+6D/Nddlc
# DATA PPAWKRgk8BJYf+QpzjaFJ8bvClfE2wX4mKugJxCIk8ndsE3uJKpcJ8cJAe2c59VANidrlNbGZrC0ZcVt3VPDE9sXxkIKJSVNo2Uf
# DATA RlUS5effs+Vah5A8AwMrTm/hjikcEhoPux2E/1Gzj3/qpaEALHiCHda9p56t00f6YCp7akz8jNSYk1hjYNwEVVzJnzb06UrLtS5d
# DATA seH+p/vjHlpsh6B+k8OF6B+mCdBVieGo5ziYdHNrnSqAi+g73f5Bq7u59eiqfuj1Wg3O0LD6XM8YS/fmse5SOPFM4QBVzgG9rGSE
# DATA pATlMk6HJi+pWMYLDBSpjXtK6C5d0hWRbQB8vOBI4/2DCmMsLnkX14SKhGJlkN3F8cMKmeQPSDGm7gmfodL8RfR4wBd0CtzQctQz
# DATA ZLGf4vVOcoiE9BPPhVZNHAjOttczEjskeAZe/YSGDqqp+AXIr0WnQwF3E+eA7pbktNztV2a0bmdVOSpgpu053AXFwVVLvvwlnbzP
# DATA sOs/wRe/57H+jlf197gSeH+5BTcMM657G7sf3N9+z5OXYlOs03X0ebz8O0fnyhIXL4PvLAmOhyRCN+WJ5wn2LBTneFwFLVmZJTSY
# DATA QERWOfiCBPTCj9A/tr4QeA2dTxzubbSCEVE79GrF0sT6Qj7Aa/9PCd7D6Xr63Bhypeuno7IxtyiUpD7GO++L5L2N7zTeX7/zYEPr
# DATA SdQDz1MHbwIm/7W8FJC+EmLoMb8uXAyizkaqhinDiPb8czSy/RaFrS9IK/EDvKiLyxXrZkmbAxev36dzXErQ1VWPhtid4zbm3lds
# DATA T6dOsHdNVX/+H3ztQ20pTa1YL3zqDUB9/SNz8dYe9apn0nCqYyqsQXVhql+0473Nl2/XtV3cZEHIhWn8HbK4H2sdUcDHiB/DmL6g
# DATA oatB/Txyq7XbFixlzfyktXLlqhxNu3MM0YwN7SFQ4yJl62Ur7MJoCUuHB3E7IGyyw5Nx70PYZChGd1unB+1WXVv0MBeDiDsoV5KD
# DATA 1NenU49qFKNcwvqccfH7k+wJ/WVsNRSJ2oSBqCPVeu7y5b3fH4VevWw161KyEmJ5A5JbUWcLTs0wErAH4xk9AJM1fKB+wgk2sJbE
# DATA nXfX1cztPLi7Y7kuaBkHjpV7jggR0qBRzWXbGezmXAoQJBprJEfrCRL6M9qjRFBqI5jDmkyxMNxFOQ6IhiAfYod8ypfTJEkvUw8v
# DATA o8O/10u9Jo8QjaBJS2PnvUKnSA+M3SlFx81eJnQQ14KUuV8M+49RFAz6Lr0YyqQ2QUdoKXUXmkrUOrSqR+j7Wk6Skrc6ZXDf6z8u
# DATA NpRoMwCK8dDtqERTuHKaSX0hZBg8Llht/PJHcIJ8orjWHwW7xaSMDZzBxZgdAq3AMVLUL5is1dOAWQCBaztHdCz/7PeSJTTqJSj6
# DATA p1FhkXpFjA6nEQVsPTbNFRj0Sp331lu8RnHYNXC7YC/hUeY/1K7euXnCso1T0EgrhmRR7URUK6UO6gd2MdUKMHT50EbWrlMJOh+A
# DATA Ssvf0Q96H/YgWt/AvvIXqRdcxOP+VsMnMUFeqGrXi+GuADzSK0Bnua80wUnTJx3tr3Aey/HpwZFxjD58gndDMZTi4d9DuBN4xR2g
# DATA eUjd5dbnQ6qTw1chd8Sw1CGG2UHuDWgNGE+DFe3p5UWEuXS/XI5XKYbrUUjZ3teiX+JRoBUF0IM9GTLC0wZ0dtRRPRuiCy9XvU/R
# DATA n9Aqsn3trmGD57hLPAbulrMS5psiqpzyrWCJvc4RiQRiIub50p8N0HHscRaRlAxxmJYGLyHUyB4lHaHRU3kcQ9ZO9x3uqj8gOgLi
# DATA QFXQdp/yB/oyhDtsjONFEqgO+QOPdufbUP8PH6jMkv9Bca7fKKFYXZVf/qPlYqSqVMwc78pKOlPXURBNAz6OPNBwSBKd3SvWwDkF
# DATA XRMIc3s8KN0gMsnSWwd5vwv51MQE8Zem3kV4sDDXIaEk8n73EWYKypvDrNsadR5lzVFfxkmBIOCURZNqGGrliPRVI61Mked/ygKx
# DATA dQAkIf4ZWFhxZlGRAdZ7vIx/+Rs4d+jW8hTn+5kwI+rB6k2DzCo8Dmd3GI+un6u61W0d7/g/AHZa3GFXTHfnaoEpoJeNR8MWAEkQ
# DATA JWiNhJJrDZYMoAjB/FvbDKAJHvcgxJfyKHVbZ9kwTyCTa9I6GgGOeb+HCWTRT/QGg7VQEDqhrZiGjKUm5mBj+Zs+MfV3tbPWaVce
# DATA pfYFPaewkGrhd4Xv1ev9kIgtss5iYvTq/kYoXOKI72lUv8qtuftSLIS9BgrKQl0irtCM2gMPQV59DAVRHfXCtxV/uu7Gb+O47H0U
# DATA Ntx5qtGT0npyPrGaEG1zuL8zzeTg9gK9U/2Z5deFku1TlGhf4O4Eqda4uWudH0obsE1+xI4ifwQ1wzNj5GEDxbMCfkuWNrq+/xZ1
# DATA bqS2RF783FFEuJ4wdrFidlEGLdI7L7hHslQWv6KIw5PKTTs5F5ybA59vsSMcO5l8I2FUW8JlYqChTq+Kzq5mehnbS93nHxGIUr/b
# DATA NqhNSE4L/pk6ywk7ekkBoR7VDv8ACuWXP9QdqAZ3S4q+1/KEbpVdqO3+5RnFQnryIuLmXmrmHOxplnPyqKg1pxTImiAb2sZcrwiL
# DATA OmDkEfSPWF2dfzacY6d4LrSqQfBSLRN5PbBNGy/6QvZDkhM8lmKTVRI6yrVQ0qrPEZ2oydiI2+hvgjAWjphXrCyd4ahROGXGS1kj
# DATA UZu95bbsD0KXj0oz8mX82qtL4E2FWqI3/nxd5BIcDnKOm6+7lqbnqN3A/EvqbEAc76ykgzREIGfXYg2wCcmoj/XageofrkPS2nSO
# DATA J9gRC3OVpAlgClq9M8FJgWIFOqlfqhH/Gk0fZDR6qt1Uk1B8ehZqo3RCUJd4zeae4xKAUZ9kpdXkAgH8hTcBuTvst1HScV/HiceW
# DATA wZnSWzvsclSZsmWHL67BusMULKljffCTjIC2CUZ7fCp1QnImkbWKrrnGeF1wFuucv8fs8wMAhy01cydK1LT1yE4OO6ct9KEuFrBE
# DATA 97i4d0PUlbAlcTr9vsKsA7Zhq5eMWTmjj1tkuq6XgGboss+Uu8dfbjc+ijYjPZODK46YArJzI5f4H3v3es2RkeO654ciekjsEAMA
# DATA sIr+d25DpJu27Wst+L37tzeaO7vruxsmHmZzYwd3LDNRhAeCE5Y7Y8eFSvYi5jpjeShvk5sKOLVa4oDzaXMo0oNjnzY2Kt98KeLE
# DATA OFzmtJMDWLUbFUaqvjxuYOTvzYXE4xscqwQT6dljuFcaFMZE40k7SDh1pNaPDr6BM/BXyVL/2rVr9kZsZlkGiG9nhCLByMHZo05/
# DATA nCebd9ff2agk45wSI4A/4ONMpIvujVj3pzbLANAwRY2EdJd8f9wftZLvKZKAgx0X8jHGhQ8zNbXjDKPPO4haBNm72nyLxbCM8cCG
# DATA m3MwIrGAirfz0J1w392j+n7mlpTaQXcy8SY9/w1QH6T4lVpM7lnRAmG5SnBnMz603VavScCSoFdusjRfoqFVaJYh5v/wpINp4IUr
# DATA J2OOMENoN4CkteKAfwgVZZOqxBdSrUC3B5trQntQmZBXtQ2BCgSredwBnDZc08etYdvqE8D2W6wSJrU6BpvwcKaVCwSPf0IXDKnw
# DATA +QNZRylS7Kk28iYopT1Xl89PyDPG0xKhn4hVj/+swKfQs/jyZGskLAdCLoYUp/gwJXsGJpx/BLBYHz38ZgQaTnrPO84lpFqEfr34
# DATA 8ndkxQYllJKo0ZD0SWQq+MICF2+MIIkN7REFJmO+d7NU/LBw9PzeHX/MS/1y6a36wxr9WT5frlCwH309z6C1+yc5I/0AzRfxoZKZ
# DATA KRyfpq2mHahLbsFYgy/Y39A9IsJJ8b97xdnxqynPa1AkM4+cKdfpNyJ9M3YJOq2RAZ89ZhLFc5W0WwKPBnWPH5QQFMxxS6+pIwni
# DATA oPaW9pNLyVp5r77miWlQcTArsCfozdTx/Yq9IuCa/RRJmJeb443MyEBv9FvSJvHAwfdjmgXyBuntgVP8u+EYiqR+RJvJ8UL+LSv2
# DATA X1BAOml8NWVZLOjc3T7yDRdWR2DT+8Alw8g3OsuOX5Sfr8svKkEL1prk06koJHxWMPeA7CFzMqdOxiZS71zXzt6Z3wo7S07ZATYo
# DATA 2LW5A/ye9YcwrppON7z20fCnpsYpZG6u/qf+xvVnzk7KBQYp+xoshV+Vj45JCyoWY/62+FvjdgTToJ+ZGRCFwiEJP+SASmMtXcAv
# DATA xfFuoFjtf0Qd4g8oNtPjT4EB57mJJ/Q5F+VWgP5igg5n+8GTHRKvAKrY3TzOS7J9syRGTmtKJqKCRkBD726rSe309Gz5u0W+M5Wq
# DATA 56aXBbMczOe/qvmhKTDer3/AwMJfB5EcXyBL+gT/+8Mvn7GMc9G5HAzQq2KPkp2wb3qjYXuOjnuBzZspwolkB/qjCi358W9D2ILi
# DATA CqmNvwnm5n+oIf0agyufvvzZy//OzFvPjw5piGrd/kRxLaoClhrAdfqHSLGfqJqeh2LUZybmhQFeGgVRY+xiv7XFAYMCXJYFhdUV
# DATA rX+mqlDtvLb0xlU9K4cnRDfYDvnXkd3tISKrPUSvFYRT3Q9n5Z+cERcQRVSb/QJPPnRGxAdiDEV6e3axmKKcN7rvwksUe0c6cXVR
# DATA 1439KCwBKSNRc78iOR+7pM3QWf6LiNL1RWw9L58znX0c6DED1qVVmUa3pTMD8NjpuTN87FgluB3l2QY4+W4hmmS5bKz/KJ+BKAZO
# DATA 0zUAPfowO8tLe5e4Hm5iX35Sy56MQBU8n31Z+/JJ9btnvTAXaai9HribzW1cn+PgCFXH8UA701Ot9z4n0wi6oZL1DzzCSJlfj/i6
# DATA BZ03Hsqa5UOqd5wIx/6c1hQfSO3c6FRNFHbjX7KBQumvcuxsMa5Grn+t3RdUmj7VKKWEQe3OqvZXJjkdi5PScooHPo3Yut3PBf58
# DATA EcsPLqgB2y208SJWS3SRp7jAmM7iKkmrr3RwsZ4xNFhnJa02R3pqxSnf3X3UaPnr3Ql2BygZCoJarA940Xw5Hmdf175Q/INdMQF7
# DATA rtbOsgH8wYoq4SloBSo42dOK5vIcLQ7a4dcawcMiV5wC/4Cfayf5z9GsBoc7IlMkECul5uw34IyD4aI2RPzlJ/polxgJQhiMOMHE
# DATA pTa9+Rt6VvbsBt/HsVvQivjW4uJBUIwbgCJFlT8as0TRae+I20W0kh0dZaggVJ0vac3hLHY1z4hMxdPGVKzvgR+/1+NBOc/4sBau
# DATA vr1bPC0aLoJWw9qa7tEA6bkTZx2GIFGhIAbJqRfGWopE77sMnYt7iADOdFIR6l2nb602NV4LMGpmFEqbSgKuQirCNB5s2mjgFaWQ
# DATA eV/g2oEqkj9SRAoQm4124kg1DrmJgXoIGOFw32mG5dJX1JdqmCn674AACsTrrShnz9ARpbwY38bF2Fvarw0NWhE+qS4b/KK6LiOX
# DATA Q7SFaEjq1+h4SEDi+u/vMxx6u4OP1ZpCMgDABFcyyhN0lGu12/hECWTZUefDNGqd/PLfCncubPafKOoHwfTHGKul1uczigLVGqqE
# DATA dtAL2Ci4RTAADcohmNbH6EH5M3ln+kQsDK/DHk8gRHLhX36B2qA/KKUH404XEmmgEUHYfHZPOjmzEMAJARNCH+HqwMUJkwMYFw94
# DATA PRz0u2TihhNTywqiviHkQ816QB8ETMw2KMgr0FM9AgjOLgTvqAp7mPjAxI8BXLE6EGvhCCXEP4zz/NKlWMCjL33ZBBRwhorrUp0v
# DATA bwaUMAX9fvrNb+rYZEOi8pSJcV15fhhtB3RKmKVkF8OK8Sa/H+szpwJRZQnmStbDTqb0mRs3i4pxOimEOpzEAt272HcLbkC9kJPD
# DATA Toeh8ppzFR69UcZQPFFT1jI8I5zC/4udEGbtCufcmByHyB11yc17O7vr925tNHe/s7UBywrcTO0QZGSE09snsP3Dk6w97mbDdOJr
# DATA Del/pYN+vzuD9JgLkyTszKfmz41GUlSF4UHlgg6ImVfzwbpRaEn9EpuQdiG1pQm/7By2PE+gR/gKj10j5NjY2qdkwPsd4tQ9V2Lp
# DATA Cw4Pdrynph++BGuL2+Jykt4IbSOh1tUJHiUzmXGmfVZsRjX+68Ya7LpohfygLjLfoEwZ4S4eDXfNke0QsdWfCfkSvnC0ZfBgblXZ
# DATA bMHzi5jg+TyOSYNm5s84Rn+GcD2Fdc9i/zMYOV3FDrstuos5LU5lDWpGzXeSoWOeWH4R20OvIRBOXGyZPkfPnBuLBjMUURShbd6a
# DATA dn8DaxMBrrihCfyPfCtG4+DnWuoByx8B812Q4j2qP3ensZ4gv4kd/hM3kMK9HOMtV2KZmvgpYHQN7cARmvcapA2vJFI32tjDyzyp
# DATA /sr75qVVITZkAZF5KiJ3Cx9khLcDdPXA8Ci/3IViD1Qplg0KC24RoyekE6vvLKjL3/IFX2wZ6d67d9rezzS/Y9Tv9UnV/L02qa6Z
# DATA H6vqxfU3Wgf7zhP99zL5yZnG4myGUD2mwnyGgRFPk4udD8+R/T8lx4gfAx6KdgWweOqfBhESewULAIKwHZYMnTg3nhL1ZBmid4z6
# DATA v+77jaIsQZ6brHFiGnQzvZiATnCCMn+rj0mzhoopq8qiDFHg4FXXehYd7aue0KigW7xroRT/WXHP6h3reRXdChPtizVTi4+acA2l
# DATA ayBR8GcQ1FFoCRFAvHjRjPniS7dNQn+8PtmlP65O/pYd9B/q2GbsFlxyPQBwk4wn1GdHwll1WJYfMO1HfcWDvQqewrcU/xo0b2Na
# DATA A1hl23EPEsk90h2woy/gRDH6DHQEixly6uo8UHfnX+PxoI8P3Fesf7WY1NWqDPAJoYQKV9h2H3xlZG6lPKKQdic+CCDMLc7HI04z
# DATA EnMYBEdCS5Lwy/N2QmASjOA073Ifcm1OT7zCSJk/gfMOWNkKj9y4Fjs0OUInZ4UDlURJGsp+0SeBr7RrbDAzchgAVLIS22vFVWYX
# DATA vowAsM4zQV9QAA06dbGw9JnUbE8xW0sn9b1L1DHLdZXMcMkOlrku2pXC8Evhtx5EH5nsq8WGBBs/EWIAwY7gKmYE4LjYQNqfwbOM
# DATA kKcDu0iymZ9s/zCp+gz+DecNeEbn8JQFYH+xZ1DcMgknCBEh6k1A92lnVLQl2fzRdEGGpu/iV90S88RaYB1elIU2OEcC1wICqs8d
# DATA NxsnHbJUB9GaYZAHdUpY+vGBtfTTz/lZ0yzz/jPDvQhqrpA6HFQd65aOE+U6pM+2oRf6j8sMPKHruC1hictjUSbaXMe8ErE58g+K
# DATA fUylEtMb3cIp8rSvda+nrZ6SwNsJqD1E3jh22qdGwHURkpnDv9qNXLqGxyT3OT0GL4RMrqmGfykBApK3X8SJTQja9OgiGOZ/wZ3L
# DATA GncNWMZCt2uLtQeUps4CW6tgouR6/gy9bAlDjTyNp7DM6bNGu8rcT6CC0BlPCCYx6T3IwS1d7nw3M+9Idpxt9x3BV9dyAe90AEpG
# DATA B3vGhYBLnK/Bm00nsU7EbMy0bI6OCD7b/5oMHBHAfMV3cC9NYpxPOwBoTPgMqs+aEMjVJPakA7lKHOwCzOpCofcu0hj948CM9Sx8
# DATA OLRhNoRuz8VP4c3gR+2RzE29oQB8rsbGmBZBJIVbnsrMkmB1KSt371vwJC2rzx+0GUTTmRA6nJVIzKYPQOUjBNmhz0IJEqADX2eH
# DATA gyDTOVhngEikblSuZOLy0WDQkeFO3Z56WaXr8X6RcBUS4nyho/9Zw0aLaYbCRlm53UJ66GZgKe4/7kHKxl5rkJ/0R6HxW2I+p4/6
# DATA 3fGpPm6sO9XobAAqpvSg02ujuYw6XZf5BsHQT+tUT9yhsdD2SqHrxG/tpyARvpIuLnE9besu+zEOuFgOabLukajUyNEfE5dtRMPg
# DATA vWuiH6ROw5uH0didXBZc2qCJ/rmacr8jMVxB+lUWR5bGJKVf+hhsjikLqA6C0r6Uw6ybtfKMc1bXF2Y6Xnrgsm8ma0uBptHcrXuK
# DATA cIedQ+MQqvZw/1FGeSQVYZPinrvgu4FOzzzzxsRGruFPE73GbZaLe6XjzSjCzMSW8YdOdJmr+4LPLielpUo5uZSU1pIqX/zU83Iw
# DATA 0WhLKcngypkxnH7YZjCElD1dKnYwxjFF+8kEnkYLrquSg+08ah0jIinXURsKcOd66gm3GkMZPJoomZX6vB4CKXNlQVctNcxex4VC
# DATA xNS0hNZnruuyqqusqqiWHgWPy2/hi7fqrdP21bWPWsPTq2vqIZ4Txx4ok50djTxqQPKtvqgisFaDl/76jwcERFyylbvZcO1zmfqv
# DATA lB6fHA5rnb7NI7VIXl3mV0hrfGw0GUDdenMacco0bQeKKBUNn2BjPhIWEhcXw3Q7dGFb8Hxmzq3HmfFBwz+qg2H/yZn3s0qX+qF0
# DATA UBPubaGrm/VwI6e3SUCNFk1sbq8acLDAaNT5HDHiDjjCs93BlMG6o64baPh2EVun+XcE4yOoELAUW0mJ1eVab67JyEhR8Ar/dc1i
# DATA slikD7GOVaK9jZb0moJzSkk0Ti+dvk3kppFXahoxZOiAP+gOSpldeBJ5m7RycNDzT8DchzQgScnGTvNvPp4E0EHeKJWdpNNNAUcb
# DATA nrRuvTJTR9Pm8y7+zrSvj2qL/mEkbtEBRhKxYq9oJEAZuUgo93QHeKNEMD0x82wVuaYnkXdyCuOQDXwkDD9kcAzr1/+kaumVZ8nP
# DATA WCW2KFUReIU7qMKwF6lcaIeSFOb7Afpj1+K6rMsYwMTVKZiY2IemVGoEE8vNB51eD+zRUZJi1m6n1WHsfMDPcXIVDJLjvPZi+A26
# DATA Z/vzjNa8mS8uVq6xHwuvChbGw8NnGuxYvimEVi4Vx/ZK9xD9tKyPQB6Guq4QZnhQsdPrzuwTPbehDzR2ecRPQi0etlyPOKzPRTCF
# DATA rZYjVHRxSpq+Zah/fpTVnJRzRL5sxK+djIlCo9kGT/BuJCMeZwX0XW2tBy19SIXvxP1yWVqSUoQaa43cEWpaj5M7ceBxryNtvS37
# DATA 7qGR+mzZSEhToilDR4h71BFPYOYtqU+Y50wFdXdWNok01FnOEladuz4JhdI54ivmItdYB5yJvRBden3B3ndxG8s16A+PMVGJpa8a
# DATA 3cJcUJfppG7q7kQu6vplOXR797fIhbYHhXxWLFrZiSKgXoXd5PWlHJifMzGlcBiVQAoJhanUQUehjDgMgvIcXSqfKrmPlBCugFgK
# DATA B1UJJJtQWHPbc70TMGb/M2wRZamiqFeaIY8ujKfBLI0K/xvgdOkafJ9X/fxNHksYJDVsddSKPKBm36dWEUuZXV9dPBnpo62z2UPW
# DATA tv9Ojsb1uKvrU/yOpkB9WGHnJDQu6bdEKZ67gYYwlgZg42Xk21gMApOZroo11MRUUlOtMTHjyOJXbhqBxbLfGl0wMFVZpe6iLamE
# DATA zhMH7/pi8L6FmPItHTYZ15pGUQvYA55gC74GVILUc+C4EPoCdS7A8oj6WRi8oG635Ln3BF4OM2H1wT0niGF9+TOIZNPJ5C3GLL0R
# DATA KEzW4MPEVoSm4DmW1C+ESSpN6Zjc5ev000QURoBpIFBvHSlHSe3IXDDO1Xl1cJZkrWG3gzIW8+Kczuis1RbV9RHtcaDu8K0RIzh2
# DATA VOWd00x9dQrScX7Savcfu3iztRBmwfUbXfyP9BpdnOEzavr8v6TL6Bw0ZwbATqN2ETyf0cWYx6gLSyqhSdiF1N0NNR0g7NZVj8Du
# DATA uvAGMTetegDdYK8VciOxT3K/p+5gXT/DQ4w0HG2B/tDtj62vuEe0/GH9CTFgRPGGg9qDVCKnFZHrQMelGKYM8SgckPvvxk9QBFV/
# DATA 4eRq+zk9uxhVmPG9MtILM/SIodsVGCKJoYTv4hSAB30guk6xwVM4Q0IkIVlUPraFbQWxWv+SwBF8vMMhqBlgMYCYqxmgobhuSFFU
# DATA JyKdLwQmTjF8yhQgCDcC8Lk7AF/2q0fhIRzxLuoJgRx6agkPT0Rc2O0NLmwqlujNbyxaxmuuZHdakVJawFZQTTFZ2fbVT/wcw2gy
# DATA nlGXcOdpjKZXyh8yJXeI51GunfimsLQbCP5FeePU+fc79fT3On7uC5LBPCBNfGSRcp2kH77HcK+dPakYSTBD02DLIFTPhM2JZcN5
# DATA M7l+CXLg4H+mOIZb2Ch0+X7x8ic6B+yvaazqgZu+Fl1wwHgTQcnRuTPqbi8riU5HUU/ClBmcoQ4mAUqekkVlqX91aWlSOHAPtUP1
# DATA SatEEcXbmxIJ6l1JyJuiETjglyN+xNGcGhWdnqo41YSMeMElN/oNVZN0mtBkOts15YhdT7jCyTRXCimJNvW5ZAHp6FwSmUARP12J
# DATA uw0nVcZMnqcduGJmDfSiFJaAumUKwkhRjznygb3UxM/xX0QKTrRYgTelleU3DEtWtzOQ5vMEeE0C6b3O9K2U0MhbQ1A2Ys5UQnPH
# DATA SkVdMPu1ZAMTiIGwoD7LEfQdPcG6bYa0HgBgBzbCEgV6dI9qcZj1UN6a5d0u90JcDmUE7a/kxuXftnxZVSP+l4MSIdT//P75Rpb6
# DATA yvyT4l7/IsSY039t4D+K2py06U7iK7nD4tW6+04wAlCK6Xt4b+SBCAmxRcIUoEaDYAzcYZFKq93J8fZbEtj2QrdpGApj2mtpF4hZ
# DATA otkbe0HcvCBiuiI2BJYnZ5sQjMrfcwO9kOXB8CRqlJUrXCY44v85zBCOEKeeFzqHivH8o0e+A6nthUGpU/GHNrF9kbz8M6N1wa42
# DATA YS+V+AefAP3hhwRa7SoL5zef1LgK0PBZBKeoRpBLOupA0wHuQbqYFvjyi6z3Cc4cwSq9KEzyVSgxVav2mCtAQIUH+8bMzQ9YLp1z
# DATA XugwaNKZ6UNbVfyGYWuV9GQsJgMxhX6mceS+jsqSHgsgagpcKfuKvunJyp0pRmheB2z2eSJUgLOnOKJKIVyNOCTvfLmcebwFcBl6
# DATA K5rXEh03rlPSiqBwsLJqSDlh67oRyOcS2hgunR/jfv6pCJzhBBCeNhR1k06PqYXmexvfiWyD/zve8HNSNUNuW2pSXSNlPY5m4Byh
# DATA gk5bDAsgxSDBtQM5kCmT/JOJh9Y1W/FgAjw3Zca8dVwB6olxurOXQXJLpr/30s22EsLcip37d11tGapjH6X+0bAlkAL29idTsl/X
# DATA 3TMebvadrf6Qwm4G6g8LwITu71v3txEiekX9L3X9XLECPglVF3q52menxlkqfiSyI6vjIlVxwQ0IYSRNjSdiFKBEipt/1vnJoOwX
# DATA OgWFvwmjoxT7m3hI7GG81FyQhoXg6cyMUu/SQeKw8WGMQV3FvGH4Wgzeh/DzvHQ430yWZ09c3WV+5TjIF/pjuH4Yk2JgtqlwbKUY
# DATA OyV4r4Dc4HEgLpemOICWXxV4y+PFERDDsHexL6ahGgbuSq+KVBnFQfuacCr/o/x/XxV21GRqcQXcMOc26WM/Aw8DYyb8xZe/rCSM
# DATA sRZVezrwTl8DdCD7LuNGd522ivD37JWrbzwrC/ZXCWufE69PuIAb1/WqU94+Fl+Ku6r63vC7wj4hBKDLHqdj/bllFwpIRYvxhMln
# DATA u1J/hc04E9D0Ats/fvgTzPdUSrd+K1NkVUcRMeyPlCBEfotqk9V1FXvqBwUsqz/I5CokM7xg8Av+YFJc954QRpBHwmUchBX+tFhg
# DATA Kcf0NyGedWSzRMExZ0Yu76HtuybCYxopsD5wkmmAHsGOqaDkfrRBidgUqR3UWWYh8KpGNvgj3NEjYrLxTu9fYIDafgcLpwdEbhm8
# DATA zhXrpWH6o09nveIsCamKY4orNN/ylxec+/NLl9SjSnLpkqlhEqZUrzjb0UHQUl+XVF8HXfTzP1FHCIkc8FcT6M0VVXMrpeqyYBvu
# DATA w84q6Sfa+pnnjynhOKHv5TXCLjvJnpRWV8oLJikCyl0xvD7vC0XiW/d3dt/Z3thpbq3v7Hxwf/s2av6pIS96QhR+sLOxjUEU4rQ0
# DATA L2/fdF/5tXjggkfinK0vLuof9XPdjcm3LfduH9SvrK2uLBbX/vb2/Xu7zY17t5u3799d34Tw/fRkNBrkqm4gNbsi6db6vY07tph5
# DATA 41e58+Bmc+vBzTubt2xhR8IaD7t5yVlVu/Kwtfau1+GW9e4Hm7dVz9Zv3tlQvdt4e/3BHVgaJX6Ms3Agdzd2tzdv2blutU876GSi
# DATA X8CKRVd2Za0c1PbBxs13799/jwmi+e7G+m2sNkoXrKlXGxUiF5mYjQjtblEiuFB6HrRGo2zYwwC878LED7MawlNnsPPLGDXXqF36
# DATA ZuoKdDpvJH9ewV6ANbJ212Oj3D34ZHxgy3Niv2Y9CRiMruyo2zrOG1jllMS2WP/lBgKsqhpCdnUZX0nmAJ8wM0AECOAFNMEY8XmQ
# DATA ac88+qFvy/zKDYDExEga/tXPlQS/X08fDh/2APf19Qv5+yFgqVF43AD3Hk4TxUpRe8JydikJyQ5A7fAH2RhZpHNsOoPWGVi01eDA
# DATA DFGDv8GqlWdX12oHV9fYyqanReNBUaSR40EdyQrHdeNJ+2HZhc/hd3sfssDAHlqtW9lwtJWdws753uPR1vhA8e33GKpe9US8hp/q
# DATA DfzykXTJHfZ9WHfygnWMDiX7opLsng3oz2BV5MT+FlR+7ACJ4MU69+JTzCxAKkGLLPcUoGQAMvYH6Gn8wy9foLKa9LYI4fQinvCU
# DATA KfPodSPYNM6J3iYPe7ZDjfScEV0VTb+uaHhn487bO7sb63ea7+7ubu3gl2pJ31hbW2UKf9zqjAjoBNlrSUe2dU6z/njUWFmykcgi
# DATA wABD5BWzuIugJXTBVWvbbnWVnCk0S+4OYT2T/piUTUIHOKOBrHsEToL66u4V1m+xVvwiNvhI12LFIu5oAlolPOLFyG7jE4PKoeiy
# DATA cwQiRjYlExliBqiS+SJYCw9PVAW1gaJfo72ztQRIGbBplpJvOWU8H4RvNZLl1eWlaytRBvNr9JYA94incKl1M/hEKfVpgjNVtfhA
# DATA JpKPcpM3nN5Y6zYr6bLWEbN8nV24Cv+7ufHO5r3k1sb27ubbm7fWdzfwae3SW/ivkgWCd6lIGq6q23GYLzQTDPhX4XCCwfBdXJgB
# DATA tKL6yUDfb7z053nerW1t3G3CsJujvhILtvHvEnRCiQ7lck1nQbcThQcffEnZy5sM39Hkl6XDFpoH4YYjprPs1FBjXCE8DJOPqL73
# DATA N7Y33/5O82+uLL2hxAs1ZYq2b72rJB7nSyWHdE7HpyLHMHy7e2eH4wTgz0fLzRV2gW+1Fc0BEQNrqJ321RSDU18JZADmFmRLOwEb
# DATA UVDoW6YKARITQMZ1RidJDmrDkZ4U1dse+A6oG04pXV65VltS/285NSexZVVqPKUViLd/UqotV0xzVb8rkAG4lauz4HEk3zl0QE/Q
# DATA 42Fr0KTelFRp0jdmw6be/g0jHEJ9ivGOh0UXFUWSPsVQcWBggywbIrEcdHqtoVrL/vCUD1JDNeCHoMmvXngttOj9BB75MTj+OTBe
# DATA YDiFMJcf67wrEpFTLXiVNjzi8v8gLRfcuqjreQYMv1s6St/Z2FUsDPbR4nJtGQSad9XU1JNzPUMTeHbLLGU9OeyCHwRIPur/IDEd
# DATA ihPlctHsrSwtARvroFKLmlfs81HpyvKKVkCW95b3gc7WlpaKZ0hwcXny39/hY1+KAJvgCeXLAPoKZ4kYyCvvZtmgVOPbGy2Dy1Zk
# DATA hmZeg48RPPsPiYD1/Jyyfb789IbWFlJM0qc6gTSuaSXKljEj/L9TthwwAqPwWiUdqnZTwF+c4K9k71B5B5wm1MHJ7gmXgNb5PG2O
# DATA DgdEjfPdb+Ec19XF0yyoCgFPJ6WUCwCAlCzhtl5St0WUE/T35QnwpBsPe6LoXr2+X1gujRzckeYMH6mfx05/UxsORk4EKVRS57pw
# DATA lKYpcYbk/HxBtDLudZ7UFx+1hotq3y8a68DicNxbxIWoAXOBthLUZTdBV9E/7HdvLJyrtiZaw6FYDk643U03yPaUd5tSvog0Nep6
# DATA IkX0yybcigq+Hgw7j9Rr91vd0TzBM6K2wv+uUhGQJFeSfu/GghgCXk3zpH90dIMtS4owFsf5cFFxxGFGM7J4Mjrt0vvWeNRHX0T7
# DATA SQZ7sYnwnWtLa8mi+k9NfNBuq5tvq63W4W+qt0gsqIIYX71Pt3lFinmvc6SuJN3HrbM8+GobYGiG2bC61VeXizO4lnQOR+wfWX18
# DATA kvWqh8N+nvMTp5pun7RIyXf/Pll8AhMAPkiLmiLw3O12IARSnU/Ng377jESzpRvm/fFwcNgkWYlOtGR1aSn33gPPnfYeWBP+VV9c
# DATA nEZ/2EWkP6pgMnGHoUbx8GGt9NZrj7Nut4poGYtlNRp1rPbOwHv8RvAJDBaOdPL1SL45HnbwP4tJQy0Ullf/X20WxYtIZ7O59f7V
# DATA 5r2N3Q/ub7+ntqiFEGl2Bo+uNjNQDeWpLHzr/r23N98BvRi2nbYVdaLNPD0YdtoEKpL1WgfdDKpYUy8wJNB5CskjgZ9VZBXN/gDB
# DATA +8+l5bKXjUCjX6O6a8dqq6gVRydWXVHaa43SCVdl4pbPXXMglK3yaNQny/CBC9iP42W2rM3mbnZ36n+7ot0NpNfYHIZxHoqwU0u8
# DATA OP3WTRvu53LnQgEMBh13m1uPrtYpNwR5aemr8AtK8oaZ9xiDmuFTjbMI2c08C7bqQYRMwH7OHREu/+CMTA5c+uVe+O2+F2/fH2hj
# DATA t/6erpOSIiK5s0qx0kB4TIIEO88/0I7mlJfkaQK0LSaP/N+Ub6/ab4GWI0WfgCJNXZbL4TtMX4fvYk1645tt7ZbkTYNfTmMV83wH
# DATA DgIzt1mFthnVDX/9GbWbKVSMOP/+OINQCjIej/XS4Z/RmdHOjpjxz5klDbHPBS4naRNUjCEREtj+7GJRTy3eYy8Qy5hmvMr754WO
# DATA mghc0Yz5WYr6BQE5z02EwUUyyJrsLEXovrBrvg4XitlAFE6rTApIWb77BVrUkMUW2fxp8mUdCaa5eQ7ZKOkyBWI8hT9/qv0ChBQP
# DATA gdgFXnPs5vNc5yP94uWPOH4eI+xneQC0RqMWGMR9qDLD18sFyf/0h1ELp6iVzLkIPCDMuLqAwx7NVwJWytakqpoUt5LyiZRSW5Mp
# DATA uXptzwtT9c4+kdDFMZYnzfogu1MXJZH8LD8chThx/Dg4QiKWZypZaGa2DWAiRgyyCfMwakheLh14AYAi3otHUPTxENn3Q/TTfVir
# DATA XX5Ya3dye8pUEjTzkMJ1qCE8gUsupbFLdmhZ4u5o01J52vaiHcQrwQDuZvShcwymufDzphlXGh3QLAHbg61k+quFAUHWoTVMzCZs
# DATA AfDWDjh3XPcQbNlQCDmfYMS07kcuUFtw2flNzO+io24kI/DTcg5B/Vwt4lL4lT5mi74+ftycXkG4J3V5COcfIdmbyr+VLEUSn/l9
# DATA sB8GvVMVxGf2Anv997Y/hS7E+jiNyUY0PXt2YsHVAPSNyxVT85TP5IyKL/2hhjVogiQ/GrNOU8jSMtLonOlzwbkE6E/sHSBoPyZT
# DATA YwSiHlY9WVKylByoejJZcHw6IkI9+4Hodmalyg2MvGbHgi9URJhaiNBtvLEoRZEkBbnqFFk9xehMtO49RwXe50RDlPZRp6l+zva/
# DATA kGXF8labcxqmU3dsoejMia1eOOiKdxsMbtFlYXmbftEiZzGYM3WEONMV/65UIISwtIdMV/juhuJjjdwRnNPCjHraGvPaOh23HdB0
# DATA RhfjupddkBzpPJHJ8RcKr+yAS93tHJ+M9NWgwsdVE9RbDY7lAR/GRfV8UVW+CN8tQg/Ar6zdyk77lN9BF85Gh4t0dVmktxwXzlMB
# DATA HeiPR4PxqNQaHo/B40nGsQQmFfafJG9i/lEbjnv2a8BnGKhRZk2qF5W95GSh/2QLy/KVcrHmXFS/S+U3ngwg4eEM2czuKlB9f+pK
# DATA zLTR4IpkugvWNBfhg8eEKwVmhK+xPY3rzW3mo7YaZw0UhYNSecEsENFACe/ZRy0I8AApKsg7JUglWUxMafW3Ku7Lvi5k0ZQxxgME
# DATA qC0cmm1I3T9r7BUTjtFEVpPp1h0ly5PhQFNHfNSiIofX63aBR6StLuHm8LFTjmqUIhIhZq/5ERlKvnx+Q4+MpD4n/Y+9yj5uDduk
# DATA H+Ie69btO73h1YKi551we+H9tpd2BvBN9Xv4X9RLYHF0ZT7pP5bD0ZAJpr49/Asngv4CzkcvEeV5rL0Z2hmg3APnEg8xdYOqfgw4
# DATA Kjk7OJhfThgcVVqonpOTV0QsPAiqSigEvI6LIAuztA16t4fD2PeJuDg5Vq3+7SrAuS9fAUR+U9+rX+x+n+DZ/EM0lP0DZciODkxr
# DATA CuYk5aIOFVBq2Ak17VO6IdZcW1ko430pHbbUzLxBpCFomhRudEULx9A6BD7dVN/SAFbS4hndXq9iGqiPX/4EQct+6Cs4ehlp+/C2
# DATA WAt5iWmssSKzV9/G40z0eb5NiziBaliVhF0VcBrUNqTjMRXoBLAfq2A3b4H8mp6f13bQ6lRjX4bJBMAMSivXKyCgLpUDz0o/4Ec2
# DATA wpEVQXtqyw9HVG8lWV2Fi7hkYiIVgab37z56q/Swfbn8sCb/UbUxh+EBh/C4VBcAdLsJKPB57VgRzQCkJTB/81wVrXIV0+GR7tBf
# DATA Xl6nDTDFZcnK9ctgUtax8Cu11dXa8mWrnBeyS+xcotcuI5WfiKPFzfBOQg9pBAdXR7ADc9J2o5a8mHy5++ajYEfeSO6t7zLN/QbT
# DATA VT/FzSkSVWuRDIWuKeQZ6eyREnYeq2OlquHpiUf3jngI8X1bPBz9YcL1BdrG3+khqIdeAvnnBn3xQpuO7frRQPkpymrzLZxz5rC0
# DATA G4hlavizm0f26j2waU8AQhO1WuC1k4uYedZCYwNRm0/sqI623unl4EKTEmStOqJlJJqJHXU1+wVgzUXGI7Y1z2E4uk2Goxnmog28
# DATA /QFFuBaf2cYi86VvZwqLbk41CF0EQJp/vEI1epmwmgIa+/+yQWmKJFNoEnBMPHBX+RzRH4FX/ZGLv4AT20QTvgIu3I3Eqd5LQ4wK
# DATA U43aSzibOg8rzKSfEAOmOOowHM/KDdOMhhS+mCuxfDzqw+zRGds/OkoLDM3ICkHi+yN6iqgjtKdnQX2FntnIDT8BOQS8s38oITN/
# DATA C4GZMUdrLwo6ho3G/rtOYrxKcml67gBIT21zJ+CY4XCAAdbDm9d8LgHs2uBDDEad+SMai/h3r9APUhLEq9NqglsSpDXia2fUCMbv
# DATA vpK8l52R9x24V6LvjxPVbSexl8bc/MMmS2DCyKhK1wKTUYvhJ4zCZ+/WP1FE9ms0M5iZvJEUAzXGdxQBUzn5xJU4lJMT7tfSx1Ti
# DATA dfZGJW4OhPZkXe2f+nQ0DzIwe3bJlz+tqU1KPspnqAxRXQyoKO6TQizlSLG3k1IMJ8mY0g1QhPG6TY3zbyNdXVpaIrP7k7OGCRzH
# DATA cAZyTsTSfqReAcyE9xj9IVULy9gC7gXF+psYwNXgvYct2ae0EyhtLPgmIgSeCFyQ76j6tbVV/bTTO+iPe21+cR3eyCxwsk7LL2Xd
# DATA MgQjHksEhPiMl5gd/S0bdR3gMawoLS/MCiF2++UFghjFsViRoGO/JF7s284BpTbimW/xxn+LCQE4M/NX0l3bNRN/uYeOpjHocY73
# DATA 8pc0spghzjNglFMTBFK+GoXl+Tf24P5psr61WXHW5wXEexFOz9Pkb4atMxuK9DlDk6OZ4scUiCTAdmZNDi1S4WS5MTgy7m12xA0O
# DATA 68iMKynwveV7jYXwFNczc3L/AdNyPw2pJTGBQLXky3/yIa8dFxj2pobZNSRUE5jr7paPJFvzcZk0Ai62Cnj3SnZtrt++u3nPjb6b
# DATA TzixKLoROcVClAUJDoK87EWoZ8Xhi93+8TFdrc6FiyVcswjICkSzgUYgOlei0JMqeLNCodUlDMKDR1hUPbqSsqsoqDf6OuEcJjCE
# DATA 1+NeF4TcfNQfDDLMS8vNQwIY+iuIgy30tNQol4wL0paATpOgmnG3c9phv89en/t7nub9I+jZ8tLa9SvXrqoOnagbtH0wmUzmw+lS
# DATA YpL22aCh82HW4CMt6z0iBEDEPbNLuphARMSjtLwfVVPBcuWNvaNUuLFzMGAdD8T4Z5wUuLHHGChVCm0hD2HwCbbQKIStmNcX1Sov
# DATA qlEs8oOCmtsZ4FjkzX6vIaE72gfsUNtrI0QBJvfjXEAnaoOOTs7SiYPqQZAssz+aRLtBrzE3r+rHSFEYYGClt+7eru68u3HnDury
# DATA xsNuUj3Kd9BJvb64CO7LXZAtYOqWF6kORD5F1aaaE3TZXUK9BRvCkKhzAiQZDSnL8FU6f4ej5iAbdvpt2gu5hCcJeUqADQKRrgP1
# DATA rk0IEqlhIEKV3m6NWhCIGyctE4ZfX75eu5a+MpGRgfrkFN3UG+mV5ZXTA6pNAy2oOd79Wxjmg91bsI6WvnQPrfO5wOCZ0tw8Czg4
# DATA bnZy0B2eJdUHyTe/ee6gGUySatt5ePvmJFjM1VlrubI0kWKsosmCuaYdwxun/kZtubZWbXUHnV72bQrzql+5em3ljezq9YN2u7W8
# DATA +sbhQXv16Kp6s3r96vXV9uHqlZXV1ZUrR4dXri0vZ63l1uq1N95YvX60fLB67fobq0cges67b4smlpXK4ntUjbMOW207+It+ESAN
# DATA aIgpkJqeKl5+mp0qmqkOMDCC3mVqS46MLhxiDahf8NvrGv+D4QZ+cbVb8MC4du0avQLuBn8tFQ6omEwswFP1sItwQ9V8jv4M4LD5
# DATA 86hE4MAJFqhKqSl1WBwyRb1BoswP/3UUh+FtxXNAlO9JgCsGsij+EiO2dKi2/yLwoYl82tAiBfh3BK8B2On6UiVRF5tJIa6Wlg2l
# DATA sEs2PvLh+4zFJxN1HxN18aGR7yiw3pG/XpCsmEZRl/I9iTMV+Bzvx3lBuEYh9ZLU0ji/dIm+3dNyDNJeofdzNCdu5Aicwunl95rr
# DATA g2R4REjOzvvYvouJHMEKg/SxHN22cQHh1Q766bufUhOrfR9CsbDMd5SBLe51Pv7teKDvizoyguWA18u10Ym6rw0bb2qXj+xJZ1Qa
# DATA 1vofvrVUXy6Xa4do2iuVvRLqVRH/crjMlVlcZnklIlisuIIFnxA6XSggeHsZjjTDEQzScmsj3E08v5on5EtIapV6wV6htwW7gt7W
# DATA V2rLy7U3+GgMpIh37t/euPngHRjY6bg76oB5EIJOl0CqYMpLry/Vr8NpCBqTOmlN9J+L4/ZgmlgRl4KDPXILuko4vaAXq6MnFvZ/
# DATA 0byqD/FMxKdVmNT6IvzXPmPXskX6VypVReMaTv1cVIS46141Pha7ifM6p3gTiz2bSPx2/SesNTUI6P30l/DFBLBYVHGYJYysOqkW
# DATA 9/aFVRtBUsUujoTcOoVwS859J5LxFY0UTq1Xl2FZlm44crTRptmbPY+xMoU4lPCgySIaUJlWkuAbdXnNnY/6x4v5eACrg3iGsS6H
# DATA nBvU6oswD1r6inWD2V7B14f9YWaAMmOfwzq6pfbjog0q8GANY3TkeftENH54FlDQuHhfDm9Bmm73NUZiMDKESyleklE3h71adMCL
# DATA 0PgizoVv68u1leuWb8WIc+FiXIYCv8n/07IZCn5Gr5r2InsHYSFkONM52ytOzUVrnb0DLljh48ePdYWxKHDoo8c+BcuSC/iq/HHy
# DATA VUCCW73bbFDwABU8JI9IAjkQ1TzccPjlV+3jgiPMcwQUnCaRRSUGK6rL7epXjDoLU9DAPxRovzRCAs3GkzOaiydnYXcJbLyeaD16
# DATA 2n/cy9qip2h81YtVnlPnxmZIKZw+GHbzEE95KtrfhW5fMkPKudPyFqW5JrOQ+4bGHsjQ0zaRU8EuwCk8GHfaTIdj9WcN/rNWKpe9
# DATA +I1o5jbNWadedmJ5GZ3xSpyuhmswIEuIBvpqkJLZsZWUqcgm2Uq8Uo4FpVxwtMy2U9RjMxEChu1PAwLzQEMl2r2BF5W4y4CnUbIe
# DATA 3/w5ahxAkM8BZahEeRlgn/z1B7tNB3oTfmxv3N6kvxBvUiJGwt8aCDIto3sBB2Seu6icqtztze2NW7v6V4CqWYnBYsJDC8+rfjlo
# DATA ui4YtIYxwPtYUx0DcJVpeoDBbhaAXCf8qcc8LsA0Fs80KNxCuSYXHb4eenK9ShYA4Qd3oUwA2rx3AWepIDmkvrPpeKho3HU0Jsqk
# DATA wSxAAtcJwvwQ7anQ4HMjQA+z748h1MMHrK14MLET4xXkpBkLjo9zSYCTheLgUg36HI3U7MzangRRrqGnzQza/aTHRSWpVbVupigh
# DATA WDqhHdHkftLb8uec4JKdN/+IvlcfR0PFnITslHsKIzVMFvWBEpmcZdb5H1tHIzhSW91u/7HvtcCd7XfbINA+9laXaig7d/QSVleW
# DATA 0LEwO6oGL9fubF4oiqvPKaDxNUDteDxzLr/8v4wbjZonRtSfYxbFxOHdVJ0qlPeSIGYP1fmpToCsXdorndJ2AB8kiM7inzv98fBQ
# DATA Pridge8k7kvxdPuDlJMUoaM658u4i82pnYAeYHrmm9QLXICm6RH9YZeAf4vZh7037EPe4VJ60Om1+c6HFuB+XuN55/5s3L23fuvB
# DATA zm5z+/593ItozjNCu+qtNRXjvYEqhyGlqC23Wer0K3Y6k5l0sT/MsOzI2FpObzGUUI9TRvTpZ6D57D/KSvwBVf+N5D64qkMWwNHJ
# DATA MMtsvvDqoNvq9TLGANUreto6Sw4yAHTK2rVkA1MLauh+rhBLYrxb66DTxYBjxvImVF6UJuiOp/Y+6tFBREOsjlGfd1wn12nGbdow
# DATA WqM/N0NKNJeYnmrdGGKPhBt2auIkdLNUQ4eVQKnaTn24L01JsZq6AgCYR3dloD37dHVfuiZHUgnEot91U3sr+5p+UNBQ4sXuRpME
# DATA l/vbmxs7c9aX4zbV/hBU9bJ3gxxm3RanBqbidgfU9LvmqE8bSmd7kjnI4PzyP+zkzbm+xaPNcfozeNncK1hb8A/SDxDeP0fXmhWK
# DATA CHPjp2QiSbwR44ao7rWqR5hNcnUFgqnc2iCeketyHi/jMRxfgT29UPvhWoS7GH8ZuhVURIw+4AMx9o6JyD4lxxh0cC6OpHY13fdo
# DATA +95lOwAI9zcVsULOUfh9qzVYb7f5r9vDPgb0bQ07j9SNHNxF9p0TzTs/bdIM9L0L6/I2k+Iz8qDRclM9OUdM19agrK5Rg2yIxAdT
# DATA B+6anSeq5nV1M+AUSC3MV1fyRFnA1wwYjcncos4aF28EFgF6QwcO9wv+sYcN/hJHTSTNiR4x80ldUcNUn3ykRDera53MzwlkEziV
# DATA xW1UL9yGqp8TU8+aO0WhgpMXF4z664Xyia2gbmQ5EN/iu8zC2hVo2OqohYMbFivb0ogWGBIlCG1xtGCo78V80OK3AKhTZy0BhCNz
# DATA iWV1szqw+gWd0zi8zbx3kmKKavx6aq3e4UkEmz3MkRmFt/YyZb78hLHzyeUObcyuSykbNEoXvFCW58+lKjPD0RR7meSwkZnjhfBe
# DATA J12cyYhIXoUBttQL/RBm4At1O5Gs1Uim3rilUMtB74fdFl0AIzdNkXFOK/blp+LmUGpb0bocBEZg5iZZApkExKGLh0AslK8d4yXx
# DATA L6l3EUVrQ4pph2yrcMVaxHWbz45IXbdViRa4da7wyPSiWMIRug2+cqui/jHJlTQSJ9ORcxcJMAPMvNLH5RlaBC1Xwzn9ZFSik9wV
# DATA H81Ku8EJLFkjFheuCj7g2HVsm8IhuR8uxoyR3Lh9pny+djlXTFkAY+IpyJLIioOg8bt6XDYsyb1liVFvVSrn7l6G9uNXnkHCAMK7
# DATA 6afoE+eZvkVOS1ZSVN9OZCpKsbl4zfuQbrLoj0MzIGDEY6Tu1IkRuuwMRtc+DeHktKHuvRQDFMcsLFSBFASc/J6FvghXMtyMTlOm
# DATA pYXgiqNptF6AehcQq90nEbItF8PfCCVZZDdiajUUnHVd+/E9PnXewOnp5cfq2HqmIdtFjl6EVPUnio4EkwgX8mT/FOaTZGn1fzR9
# DATA XtfKFpW5kUibVCmN3zKgDml1qJ1kT9jlXFERqgKnZbWdYUqDjvBz+LOMJrlBx8lra1lrxYjlcQYbKggxWztd3vcibG7KgQfEpHlx
# DATA Q/I5d/Gjh09BaXDA1CeQY0XXvZzBtw17YygZmAwx0oIDWYJ/OeeyNg2dE1upJ1rXpHkyrQtzRPBfIhqq84gFawdS2NMrt28rNhXp
# DATA 9bN1iKonDggT1KWEUrW3cwDHa2c7QIe7reFm76gPJxy4iNT4t4BLaqIhKVPX0GzUAl+bEpiHKgnkHlH3X4me1B+1QLmmOtIaqW5w
# DATA CdW7psWm1rU0D85GOGNLsHRQZQ18pV30UX6YvJksL62sXbq0gnSBzahHV5NL+nmMBcAYWcfFPUl04xhYmbVzVI/lraMswVAGcUTw
# DATA F7XCnkMqD+iIhS0CXHeAEH9SOEE4oHA+dUFfYENvF8UZbMWmpNfocW/c7feOv56GdeVFjeeD1jDPCtvmtE9YiJPMq9OFEnyp+zsq
# DATA j1HHaZfrtHM81DIZXaPQ7H44EjepJrcEvi1Z67RitgKsThOXs7FiCGS1Qtkb+cXykvof9/H111+/CROTEI496V67/ePOoaIyJBa6
# DATA /SaPhx1ETOj0Rn0kHIy/hIjQR9Bp1Y2spipbcKRNvHjJo1ZvkkPklY1kacFkTtF7sK92eQn+6h98r6GHR04zw49SHGlH7dGGv4kx
# DATA 0penxVNfZuhYDDoY/zXxOOjL5Uay7CXqGOL1hTSCWEUN7+Ck8wrzpEItb8qJhu0afq1uqa0DdY8djzK6qqa1WoqZLqHaIgPGgx5u
# DATA 1F64qxEPzOTnxG6kUdBC7kUnp0uyFkzMYwJhScyEqUdM3OUpvTJE3IsxHKgn7A3XT/mlCNxTPnpTUHFSJZop6oFgcwFXMxspwQAz
# DATA txvOrU+ftt/rd3own6VLpDyNTaO8uHna2+hFaSpLpnSIigMoUmtHb2PulPHiRVFlxRROQzt90DNCvJXUdMY+lxNxLyPIHnISTj+E
# DATA PuEOXepfW1qCgGeQUXMOaUa4kGb/Q0oEM59Wj/iE2pNiUEXLV6Pm/px+wHF7Mh51ugBg/GFznLeOM72atSOwH33LodDLydW1ouNX
# DATA gE2o3XF01DmE1B0JVIxMVolZp4Ri6W1oyfej9099KvNxgPuVehWOhr5hIOALEKTOwqa+PFX732Lb6f99I9l4ctgd51gY0mzBBhoM
# DATA s0cw00l7TF4Heu/nhFYAkqg+QMgFKJa6C7pccVYWz4L0yUGKzJ3weepTifHwRBFACddf7An07fmrZKm/vLxMppSl/tWlCC4xGe5I
# DATA tC8iPZuozJSO77eDLqToEdailrojdsBCw59VkqtXrqxeLc5cBfwGa5mVtiuyko/VjI2G4x6sRrsgGxfNaA2WJithQ/FydlqqDTQy
# DATA FZTl+o4UfZyUIq/z2lF+1jss6XJqEnt9jeFlMB/UCWbcFAZnMalH6I812Ti8V/1Nrp4CiG2QCr0zOkXAJZQ3Clyfahj7wS6hUejT
# DATA LaRHqBxM5wDf2ZBvN7c28Hk2HPrPWfrpnGLMNJikW2BWQrTTYWkZQpt08Q873a4oXjNYaAa5iZ7jzVAnIQUoD1XEGAgdBJcA13WK
# DATA POmik1YcPYnAZNnAf2DrKyoDEhwPfXUUd4lfxnBlcaiCTDxkVEzzJl63O63jXl9t9cOccMZ0YdUUba7lq6vX18o1zi+bjkdH1esQ
# DATA AQBdyZX4mKlboKMK8yrxWzQ+wbocJDwtifSmNmiBeCXELdzqj7skWR2piy+JysAsUMaTY7D6Ru+NkzQAp1GkQrNyGzU5J3pNeqvV
# DATA w0uHOnS6Z7ixxNlzwzg7iC2imDpGe7Y15gz2JbwtGUIHrVM3U9xmix7wTtGuj+DXK0bJujdotCuJFYn7EHRtkjYEWO+gD1QTP9sK
# DATA KEu+CtaQWE3eaw3yk77cFKglVf0f9xou/jHBY1OhRgGPkvArI0+VEU0M+41kPWEcA00Wp60P1X2RDkwAUMDMeiS6YbrHTkZU9P2x
# DATA EpdUXYdZZwDuM1zfYf8kQ2WhHlst2VZzByFbyYdZNiBRObLy3daZ+q9iw/0xIqPTSAj/DhXMgAEtmavFxtMD1bq7/f0K+XeyEDYv
# DATA XLTeXLZTDlSf6QwzCwPGx35FQv222WZ0Ob9niXQHZV05TLU0yW2Pez2UgQLj2b8ZhFIDVooJGAvVz184dkLGFBHqWER/Z93rJ0VI
# DATA HTQImf7XM4qyDlYURmXovrEVws8gDzA+ZDHaunW9JnW5rL1/NScSqN6zfc/OUi6trN4cP52m4E/tTETuBOYWIJzRZAaUop3qyhlq
# DATA iuGDPa2LVFSOU04PXbW4K5JP9Vayil+YfFbIFrjVUH37UW+Cwln9E8I1fzrH9Fk9TjCJwskXpqnNyeME03T2WSCjuUpqqKEQgP0b
# DATA DMya5vbK3GsP1DUdb1RwoRh38hPkg0nrIAdu182OW5iBETzt3cosOeOBRqLVIsAIwGGq/sRbGosseS25l0Fmzvwx+vIgt1SXfXDx
# DATA 8O9bU059Y5fHgZKkIYxqsdeFXqz/EkLQO0b5F9HFFTYdTg0LsF2fo72M0ecwhx4iRH48A7g2rsHTuwiVUeBLpfWRl5iGhsfd/kEp
# DATA vZSWPYoFXR5IWADr26Xc44EjNqMEB6nLS/qNcftwAYXL0yZyKvw3gmP+yaQyB2eIZ+G8vohtmikqRaPVgEGbDOtihKyCoxtqkYYR
# DATA 1bfSFCAUvYUD/tUUMx9RxLOXP335E20mjOZ1BxpDokBnaZchexOAA/Lu4sFi6VmYejsHzyLjUxDjsVO4N5puHTaNBv9Z/kzlCkqW
# DATA wlF5SGJ3Cf/SobGcW6OGJ4pjH9RhgSCrRL9x9gzJdHCXgo3DYKgCEBSUK53+OId+iceKk4Fa5SzYUZQJHPwVbM3SJ4Hex3XE9G5O
# DATA 1ztOOc4JKegXd1k9IsOkq7TDhOReWQK7iZQugP3XosXVtQleKKDK6RvdOwkRHVfzPYSHIyA4yqOn2OsfyWsULN+/ZsaqYeLU7vkt
# DATA PAq7KicDo6kwMBURohbVu8UnwxaC30QeV3XehwndCfWq0fxQwkEk3INxr90FXLK5XSNlr16bTfqLoBKhKS2c0X/ypuW5npQvCEac
# DATA xNkXOnHkM8qbIk4pcOFAXwKYUFfO+/IpIgpDNT/GZ3oZBA4fAN9hRc/AKc3mhmUU42cujrnTwTiB6R3KpCT4sNo18FeTSNQrR+Lx
# DATA 1Kn6l7kyxjhz8wsDvq4GjWjMkJKd+C8fRpIITUKVfo4CNoFSy9RdcK1EfZyS01Ai6UCeOqGYBlflZNB/DPe+fp5DgBKIVoetIZkl
# DATA etljURldEoTTZbI1PugqEQxFnscnfdWCvm5q02Grd5aw7gWiDmpCo0O1dAguUwC4gugLuMhIuFKwQKneChPBuSJcIORnHKUjGsS0
# DATA Og12r8borDpqNvFP9p0H3QVkbchkDnuhdcZ4V9RyqelH3SC0V4Ff95vbt+/fu/Od5CP6pSV38+De/bfv37lz/wOXJEcx5mvUprZJ
# DATA LxGhr0QRX5JOS35J+g7U+TbVTV/dnkt86DDAbj24Sf5Z4UFsMB90+2enFBGIdXIo35S77Glr+CFe/NNtXXHyPz/+JQoiOk+t9emH
# DATA vabFNbXBHvYYXIThP3R8qL3xiSxixU6zJpuYa1I2+TJlsjLdFDnCuKtB8X90axRnpI/TDK+1cxlKQvDAZ1pEraH/HZ3DOLkEOluI
# DATA 8pTXWm3CxaANYjeRME1T9ki7botYyAKRl5x3DKYSy+YRthr7ktFDIX8D+lXh4ivK+vKf0fUMVpuQo39ILmhhKCgU/h+KAgA/9cf6
# DATA diNOF/2dbN9P5oLgA5wMhL3o6urRpb00wa8DhiS7ocEZ9vdjtarjwM02+gISmn+GqLI24HB6Y8TGzISW953sTea5CGfG+bwMtpBE
# DATA hn7BfQYld1JHfY5qKx5w1eyj5zc8bGU8iGC99C0xni+6xlYU0TrMAH6IO5j9EgGgWJxstUQDOuMpqUr9EZNMfUwKH43i9jRsF9De
# DATA nisGnifVbitAE2FX9z+pgr8GKUE1zp/gWCqJ9ZdExHLoHOKWQ3AoQr5xCNEzJKfPKfWvTvr7ohY2mBItWhxi8w2msOdKKcXMU0vR
# DATA 5K8Ie0LjapXDsfyfiBL/OQIY/9SLP0AvWFVlWCEBCoW1QSefE1n6sQyKOMN6htmxuu7A/SE+aNqtUAX62h62o5tOPUxIfawjzpMB
# DATA xlihrZF5PWytsVrRqkXtiG/8/Ugsl0XkqkQg7AxyWXXQyvPH/WG7NnqCgGYCY6ei4XAqhGBT4Vms8GUO/gAgGjfuy2Vu5PMTXhHN
# DATA 7tBujW6odsAksR4R9EBCF8sbbLQvuxHVwNF1w3R9LVSkeEmVMtDEdXrHDTahlR03VGTMvm6FMgOgnkHdDmRSU9jgb2/e2diBGQ6E
# DATA XTtccbhErCNodEcztTtkMtbybLjHimkU1kmJA+jdU8JJR3/Zh/oi3um1syczzpyXP60A1/lRYl3SDdtC0PQYI0/TfZmPjGkYyZMQ
# DATA CzTooGMRUteMtnXHtRsO3KltLZB9wVMmYDQofC2uMNpaaF+Yxfcsh9hMRnE4qLigT7wrE04VMHSnJ7SKtgpHrCuCpVF7Xc3zU4TZ
# DATA fOrIbpYoUJgpqLfsLnJhWjY8TvVZjjWTMOYg8ts2RM4ZfZ5TAP6+L4fN7l2xTBROKEzHv7pUBEfa3DPBYHaeGu4YPbu9wUl2eLfA
# DATA 6wg5yHE2q8e/ouMZaf4fI4CrdRZkjrO5aGI6XQhkV29iggbmJQ6fQIImIrRCjXkSn93pvIOtuBacnYsBWJI6mmt8qdUpe/fqqyvu
# DATA yTJzD4cxWbT+0e3MC0wUMe5pgIR2OqtSQQDBOC6w3PPQe3xZidJjdc611e2oCze5GKIAOV1E2VXKcH8iDZZ/VnzCSTY+Ru0UDi3B
# DATA j57r9D5fvghlRt3Kt8Ia31wkoxZje1YvLbIYDXSKAT6ubBlNKfTliwpoo4zujr568eXvSLNPt6bnUa1c2FkQhHg+/n0OeZRwaZn6
# DATA 9SV+muBJuTMR0cNM+1NqBKby11zyDyYO1clzEYq5vxIXjud8g3mm+vZbzHkCA6e0IXyFwJuInSW+EGobvhL7tXYzqr1TYoIGH3j5
# DATA o5rNsIt8ANSGRk4RabZYhtG8Ii69IGFa6YVUOYiJybsWHbaH6Cx6jH/X1jkZ9Ra+MZogtWMbzaaSwZvNsvgSruhNnb+6lPYH2VCH
# DATA GR2e9EEv0mAARQBBRlkYlIV9BoUfDVu9HPIzIoYfyDhVFrfxG/k3IfxBGmUIJNC5UltDFKvRZaTKAetVCTFFIMSIoAR/HxMMMTG3
# DATA FNNt5CdV2kqcdLVzdCYeOCwLcPyChwyCHjznzlPXxoNjnawPsD87o6rI9AoJSkCrLh5pEOWqyCgJxirhNYENsurUe6xdsaSPxZBd
# DATA eUxNNN3QUJU7ICer4DV3Pv5Sj4PeOpMxAghBs5YWFMeuu06WSCpG7QwRpbJqVcfr3igqoAMqCwtoF6Spzdg7oyRnTxYvbsMeRFNb
# DATA MThtxZ09RYDEwve08MXvmbAoS87UvgAIfD6lpiE7OEEQ5PA4b4BSferYFKVN6xiFp9rVKCwp9nTVidYuKG/3DVvLGumMniIVqs+q
# DATA iL+iPmyhVa2RIlE3KbHm1CYRJ7b/59cB+JLVU0KVsWRXlH5tXwzRlpmzFc6AYSrATHA3pn7HYJnBp5RFblqzxCndJSlsy68esw1N
# DATA ZwoRVj3n4juf0m6br5euRBt0eXlp5tbHQ82uss4rmOqsuc760tvZa3uhmYaELsVvdRrysvSU57L4D5QWKZThV83IARZukRh8gdMD
# DATA fkRInV4ssUH58JLBis90aDBbpfAhwAZCrBzmeC17KiHxmTFi+aC+2NQmdBngWsMcwRooyQ93jmVsZTwSZkkWsSXaLeHPUfYSaWLW
# DATA TZ1PXQqwdHcppQgoY1KQpwIBUw6HUJPRUK510s/BZ0sD8MYXUQhxdhHBOZqcmfFNyV/M6VXyUV9350EbGf26Kkmw5nP0WIga9ZC0
# DATA ghp9JPo4yIzfNX+9hSkLEjaDigzwHOZD4kK8Lws6pVjB+p07LkKXY0bUWbzwQkr4G/L1wAKOoRO8k9BbTxxsF5gy6q/Npcn9j+bj
# DATA cGL6nU4YuGc7iig4PmUgawMEF6Ygg9FNG2WbMNQYF2G+2QQHh1hmszm5gbuIztzxnjxTFIGRF1yKdlevn04nTnnvsNNLD5rwMqN4
# DATA iJpFqphan385uBCxM4hGEfwWS2dNJW3Q9/ygzMzW6+KcUyuKaO9P6MD0YcYuPOJMiQRlXJBpTL06ies3F5ORHLqYO+yLLKJ7VxTJ
# DATA HXPV2KjJL5p8JOexQzDkmviDP7Gn4+wUNrYmvdyGXfADovVSeZ5Bxe7mgkYLIb2nDtHS4cUOHu8KLvcKvGjyC+dEnrKoRXM8vRP+
# DATA rV/adOi64HTjInwgcj33eYz2/CjawJIlkNiFaB5c3XyUh0+4OePRyuiIpLWueNYiy2fsZzbmxv2USTFMf2Y7grfZcoSB8b2zGSMg
# DATA CSjtsIzAaX3a0CrJrBF4brjkitzpDcYjB70G/X7q1uQJlz9yga073ob4Mi5TUlyaZa5TuC9GYohsUkVkNk1N5KS2xlJzUdBcW3Zq
# DATA c7x75yNX/8oxa5sWKrXCfUsdcPJtYFHRDVyMitiC3K8ZVnVAEJwxUa4GU6wFPm/S8wuxFKOwrU+jHl2qNEtaEBluomxUpxQA4p4x
# DATA 1kBLOr2HXLrJpaf1NOQh+IO/nNEtq9X2pbAK5FlANCRdJEaaF51BTmfm99kc1/hTH9aa8oNMM1N5Q/SWHLm934gngIELkBr4jbj7
# DATA G8j+xoYnmpWI1vvzXZYLj0VjW5hKIrRzVbHStJ1p5F7KYUQ/CNw9nFtQRM2gl1BxVfdvGcaiE+YVijfpdLF8kQ5oe8acfdA5YL/q
# DATA bsxcK6etmUtmmOccOoOZTaPQD00WOzpTFKZJTWLkFZFiaGofOKGVXYNZAlvnFDPf5mcWD0D9XSMfrh7cH0pLIoNDE/lrsyn2GEf0
# DATA loM6TdIjFxN0kfK0TXEwEEE180AjQzD0Z+hIiWl0w1g505Eaux/gj9KgojP9OcRmPrNdpdBUF9nnhnhvQtCuXPHZoSrj+Prhjybx
# DATA xVLIDtzsU4YVx/JHWVW+he2fQSJkAw1PF82W8X1pruPWpK2TR8lU9kY51sR4nIJFLCCStDjyQjbj5q+vECyqabTXl+8ikxtdCPnQ
# DATA yfrl63//nBPKrWIDgNa2IASZEsPNqGaOU/jGq52B2l7uCMxBWp9A+JhbLNFKRGP/qmJ+lDRQY3/5K+szjY6SnD0bHCNfTM/DEICK
# DATA G/4w66aS1gOtJ6cMjTGPoKzMMep8EE0uqr8C0qpTlnPL/cNStAVNJscmeO+W5KtyTGNbTzoDNcNgDah1BkaqNRoeILXO4UgiFxRN
# DATA EqKhLvjBJ4GaW1e9XwB2jB9WMO1LmOulKAzFFy7U/nhE2u5HcMum0JRpSNZUgwhhKb7KodfHBWxQXr5FbQurewqflEyGdcFDJ+GS
# DATA se1covNEMwZyufVAghaVzJaGFxZUu00kpWYTh99sApE2mzwBTuwY+QQtCMimEBQIsJsQ06c+TejQe/xfX/5Ebd5fU/xFgYPZzGgE
# DATA bE7xF0zIDOIMAR4IyCUEMNo5y0fZ6QYlQ5eDKL0PVIG9ryTvZWf8F0CV85/3d/gPRIv56537924jHBQ+Lcu4yE1UzWDqp07vsDtu
# DATA azQ+zOeU15Meoj/g+JNh9j0Cv6F4MAwNHXe7CTRQ+5qnr5Z8+W82avTlpwQdw1AeJnil4qLJ/JSibgVfpjgWN+nZy58C6tmFVuO/
# DATA /df//pP+TzGigy4IF4rT1AZnX0sbgG1xdW0N/1X/8/9durq6av7G58vLS8tr/y1Z+ktMwBjCYFTz/0nX//XXXwdeow4QMsDrAF0M
# DATA iNX59Ugv2QHoz2HWzVo5gJVRHPhybaX2xkptYWH3BDztZUFMlZmMTtRRiqCQHMaFUL6dY0grcpJ1BxgtdgIcFuBG1dv++PhkAQuZ
# DATA O1eye2urSljIR1kLsMbQ+A2R7LaPoFiGpyetR5nqXQbxH2BrbtdU37IhBsm3ldRxANIG4OX1+saB4FCeowi8/CQ7HBN+B+DfgdBN
# DATA WKQLgIc969QOWGy6O2s8J+rclp1O/0JM2YmiO/xe/h+w/69dvbLs7/+VpdX/2v9/if+l4zzjO0h6Y2FBbYR8lJwnW8NOftq61e2g
# DATA ToJ+JRMMO8JtXUq/PcCHi4dYJi3f4G+/93gki4HE9jg7ICtM2bSwc+v+FiY4u4/JNBGP+e+y0h4lJ8tx59Q1qr/vtZ3XAbpRye8c
# DATA OqFzmgWRK/w+r7NHeXEBuA2pavahh0fjHgHsDLNxDqdjadh/XOZUbDr1d/9x8ld/Bf/UOFOdg2ggG8LYlFSVtqou+Cx7MlATtD7C
# DATA T3sgdn70UeK8eBOz8d6GW025HHyfH6p7U15TfPUYIAJUJTSn+slHHznXlrm+uZws61FxURaicze+rE55cJxOcU0gXp+V8Ouk8Wa0
# DATA KvxdVjM9WVhoAQZGYmZc3aQfdeC6ViLqqmBCGZ2OVa8BKDZfW/zu3lL1jVb1aP/8+qRq/l6bVNfMj1X14vobrYN954n+e3ll8s3F
# DATA 2ijLRyVoBeYfsq6IiYNsJ/0jnQz2NVIEQvqVFArTYz1330pWV8qAAqwoA9aNIVo3e6jb0OcUHTDqu7baNJ0WZIa7oTExFd1wnvGp
# DATA lCTLa/9TuHiCm19C01ZrDTq7sOPyGiDXPeh1vj9WV+PkMZyDdbW9cbyTZMKNLy4m21k+Vm1jssOkhQd2Fa+tGjmvot1poDmk0TOd
# DATA bQ3yR8Bw+oA4Oswe9Q/5HD1Khp3jk1FeM8tmOqzI7DWzv/TTsl5hnHx/Ktl1L0FekhyetHrHWfuGNuiiNGDyNjmwCORRT0OlREFd
# DATA tZxQe8POoFrQgilERHSYPuBFddFDok1Ys0qid23dblr4T63Xf1yC2J7lpeRSsnr1ivrv9atreM6BNyxujXqyV6vVaANxWJ2zNrsg
# DATA QvW77eR42FLDoSvsYX+oRj7oQ/4TyEUMWIljJTapdUB0cIOpWFNrCyKFrq1PSZRbQD2tQwOtiPjRziKDDNZBOh3RUuMYWQyKLaj+
# DATA ey7mIeaRVqJg9rVeh2j3HOZ8UsGVOOfZE5M3mTjLzMxaHUk1kDhL57xk6swbwrLVkfECMlEXQgvXtzZFlFmnpRbzLlhmjrr9/hAZ
# DATA KJFCex1TNgHONybKXsbFNB+q7hRw+LeSc8ClbIGmvw5A7tkkUQSlCgYt6Y/DhiblZFIRLrDAhCpqT7e6x321YU9O1Uje3QHfE6Sh
# DATA KUz27f5wk9hSlN1WbF57yXmDh3pDHXZbndP8hoQoV92ip4D0q1aB/BtsFbapc9N92A48gH01ALUVDgEmTlW1eClZT9qdoyNCQEbb
# DATA AyLdKpbzoaJ4y1YhYVOu2BjsRU3CteTSYjJxrGPcN0W69Bca4eksB1qAF3wE8Hvkmw15DogTEPfXV3kqiUad/WL5/9SdI1m/5vxQ
# DATA V12OxuwYOS+O4FM26baCw1nUY85oW9sk3IkzznekVuoAio81SrOKWdXaY7U0iklryO7W8PgR5ahuAMK/nh+aF6od4BLVvlFiyLlL
# DATA lJGZ7JNkCXj7Y0gRUSKZ960aVfU+aZHfqpG4+1YtH3ThXldLAaU6eestSPr1ZiO5Bns8UJ8rKXYwgjzPQI8lIxsjvlZrMFhE8wQN
# DATA MV/UgjV/VB0cp+Ua9WbruFw6j/qEqkH0CGBwBwmzbuZJHYS12+u76zfXdzaaD7bvVNQN/0k9WanMqGeXQLvvdrpKNq4r1tNcAqjl
# DATA Trubea9W6VVQ3wS4Un54kp22aOSq9VJRt8q1PAM04K3WsKVIiiAN8Fu1tGp6U4ylPQSe5rYEHBSSgClqV9JABGoEm5b3mRKvtSRV
# DATA zWNc4DZfArnNzklK4OkAm+n8HQk6ICKBKELsLZHjSsMNUS7xs2mMWM6TdVjYeXBz59b25tbu5v17zd37723caz54sHnbLb6+tcVO
# DATA DZUgKcKU6rY3HqguY6VWWVwDiaJEEpfaR142B7Jr0FsOXxaf4pTqDYjbTHHXWkZTWQR7/OXv4BFiKIK/gcGh+LFAnkHj42eYzdki
# DATA OwQoFXEN+y++/CXaL+P4jD6mUA1jrvTcPemMbqFDQLKsjiUxUsbq47EyI/4mOtvhdirRbYd2OBztfUpDdm5JoBKjhoq+J09uLPwF
# DATA 9D9Nu/u/UlXwdP3P8pWra77+d3Xl2n/pf/5S+t8tlKPs2muPYMwEA2pWtW/xRhGoT5xbVtZWNzBMF8gWM+CUV9f0L1AE6b/7+QJi
# DATA tYPfU7dzoE1s4HGhiwwz/ReYSs3fJmWHfjLKTgdwv6MKx0N1JB1QyKOuFdxb4LBeMFVTBAMDLZD7GXr+onc2aXCP2vMAgGq8T/v7
# DATA 3s0792+9V7YZEAHns03pD9sQfc9prygHorDREmI6ooICXjq995IpCVRAKFTbaW7ubG+8U5KY2w4It840Cil0YjllrOG1lG7ee3/9
# DATA zuZtPlUAqcJFofLAaAl8TDcEYjGD3p8v4VSpAzxTT0vlSRQVfOnatfKsHtmeNO/CaXVzo7m1vfn++u6GA12PRxNPqE0ZdMVPGWSc
# DATA Cxccp3daefyvk7EKnzCJRAs7qWCEewW+RbcOXIqu+SBciBmLoHNeELnWAldK7rQmY/JNIpBdffc3/kCF3bUldY8ppJDzMfAI9G8Y
# DATA xMrS2nUM2334ENMfybIQQNkftkuHZdCHrcIj/qmk9OWVaxQ5KL8qzzMdFNmL0hSWZi8amRwLg/u4I3AjwJji0IlETyahJ/kQTnij
# DATA 9BHYZLYans3S+aVL7MihI04x+iOMKp4EO9dWp3OnXzxdTXy2FOdZv6Pn6t76++ubd9ZvOttYBzdTwKxs9R692clGoMDJZfv3vIho
# DATA vzYD5I/sQQI2muZg6PCMWUQpPennqJA/GHbaGMaf9sC1suyg9GMbpBD1e6ueksMupJeAXQ2Jsv2Z1v2LZblJ99arf9uq/h2gzts/
# DATA m7XqvuJfilAnKSn2LjTpHHVeMPmWPJMUArHri4jMbjAiDSgnkyg6pOkf0vnPTAYvEMj7W/e30YWZABiMY6r0whLtmz8hywn2Q+5j
# DATA Co7FWHHuo36FdanzVFWhT1XLGvQ2VG9qeHOT660qQyAfDE03bAaKAingHKhn8Fvr5vRvjeWpf39/nFHmIvhxNGwdo/BhCqsj17SK
# DATA GNbUGr6Ew1/xhqVXYTnuwF5r6LGYKGymtml1v7u7u7XDNW9v/O8PNrc3bqfOqWN0tkNL1hVdteL0W9v3b24AG1NiFuktdIpndZlY
# DATA H49O+kO+k9aT9Ka6UCs2g+Bt/vXvg/X3N5rrW5t00qjrBTqLR0uZmWDA0A8AMNRQMCmmuBd76d9U1e3lcWvYztrwF7rEpWo/1ZbU
# DATA /1tOb8RLbg37ilvvJ2ZW4bbkaS2B1FFAg/Zo7K0DXFG8oa/D37cIXKwLkeYVk5kxJw0qwBXQBQ2/q+F/odx10KqqG7lWDbFqDZXr
# DATA eWb0a0cZMI4Zc8QAz4p98kABbp68uespXn0VUYIuutWtUzfoB2nh0LClG671P9T2JKYfio9pHUIHSK8AalcQ8hpLAE8y7n2YN/b2
# DATA 4QWwYep2iYaDb9Eio6s/6LfP1GTC55cb+JpNWTc6RyV4+ubaJcxAA/8pnzuTdiPSL12x6tmE+lIbQMrQm2NQ2NZAPi/hc3UZnphp
# DATA Rte7BnrcUV5qLq7eHio5mCoq10Z90muhNKeEOTtd5Af70UdaU4u/X2s00j5altFSR4VqZkm90uaF+Cw69WKIC2bPulWoFxON3Z+c
# DATA H3bVHtTEh/QIY58slJC4S+XGm4aYtbG7QcuGnH2xNegskjF80RjDyzfUwEvcf/1Uu7nCCFg1XY4MwODE3NDNsgE8bLXIVC6+VdXn
# DATA jfXhsHVW6+T4L6MR5OW3tGGd/63xv+pb1fnX3I+gnnKsu7JJ9RmU21vaf4s04nP3eDG9jGGa2YPtzVs60EJXxtp1xXDKpbJRWal1
# DATA 8fVVQpdE/p4C2sWgiT8F8ECjnYJSn5NbJ8HD/5aeRjVTeDhUElUGAQkhIwrlYSJdmG0AcdMlQiume/J0X2rKfLVVY/kGcBn0X8Ir
# DATA gypwkJU4ysPeA/gCw4eO4isUhl3RDlYsEhXfoMJLBrchbxj4aNphubX+zkZz8y78N5Sn8Gqtr/613Qwu9q3h2W0dNlMigBFID6sz
# DATA GSJF4JCrdAU/6ncVg3YyGujwLXpV5rBwrRKDiDPbYRbMSAWKgPNp5DxoSPGJdKSR8xdLOWrUmMhe4pVwEj+9iuAeJCRBW1ik8uK7
# DATA CF3/fSmb/xSiPxXkum3uzliyIyQum4F0H+G1skNM4AzRflUGfkeX896jsqHMPahyX0P9QXH4L4pKHkZMEJVAsBb9HFUIzkjUhUYt
# DATA 7LBkBmJvK+X5Os/o8tUqAWdWqwN1+8CrTsbAmhIAj3pRDPhRNAf4XC0oElhqJ4G3XHQutN+9cauXDvgiK+6O+dN3tC/askD167du
# DATA bezsNN9WOxbEW8rKiPd0YjugJ7SoNZgbpYj5cIuKZW3TWau+V/w4a4OO/RHc6PWckPbxRpKftIbk/ZFQghjFgc5E1lvgfsKpn1Jk
# DATA wQ1iwebGjMNJcc45Fz6KAweU8B3b/GldjCyN7HtVAAc8WdC5XqAu2ylgOZjnKy/p6DLqhkRPxm953ARhpbEvohX1RycAh19Qj5vx
# DATA iu/ylQQ/skl15MTUoCbIRqAv+a+ZNKp6rhxADuwFg+MRfMl5ikulJuN8MtEnCA2o7qUt3UslNA1cGM4vXdKsWGMSyLsyZ6rUqXzM
# DATA p6BpuHSJlm8SuSyLqbPIdrJigus4T9FhSnVdE3QKY1e/4Z9JJQnIpsI0Y49K/96onsle8/smpYybvQXVean1EHchvPnBvZ0HW6Ae
# DATA MHfNUBMEeZIkUJgBwas4CHgYOxhT9lQsELf+VJJFGHxGyZDgaCDpmUYKWh3UFOrtj3C19gAHRFdHywMdknomcyiJFvXLPQiJ0y3b
# DATA w4qeOx14reHxnzmn+9b9e2/f2by1G5lmObsY9XeuzrYRKDq6ilYoSzY1X9ffiHlvjUYt4F4ASRFSBqKcpzrdoJufWMyDroSnwB2Z
# DATA fhn2czItqE90DBxoS1AzXvTUt3lp75JtEya5XA52sxkChs5xacdhBOFuiD/sO1nOkOGX8E1F+wByFGV9weVehjgpYRVTpuAtai0g
# DATA gSXaq2oHV9fYcoDf7aUU6QCpzDyLAuH3k/chKs34A+IJ+wWyIvUJ2qzoD3Bv7wfVccbUv5j/P0fIfuVhQNPtvysra9fWPPvvytp/
# DATA +f//xey/O2e9Q3X37oGxEIJTyNPG9TzuDzvHHUxm25JZZcgFz0Lfo3yFAh/m8nkyEtZdfsJZSbUx9uiwN+rqHwCpqL7QP03k9Fdq
# DATA Q4YL/6tYi9/b+A4oKHce3GxuPbipGH3z9v2765v30oX1nZ3Nd+7d3bi3i5EPKIhAaphh+t3SW3Vy99hLHo72L5ffCj7HF5catUvf
# DATA TIGP1e6CRe+w28rz5DZuRzpq7KljkgKoeSGG2OsPT8EZiTlWoa2PD195DSfWyFY++jp5M7myvEJ+leyUBSl6H+YPH/5vb33j4ZOl
# DATA perDJ8tHD59cO9pPmYUFVjzZ9ZQG2mTVOh+PnhmBebSwR9CT0BghYsgLlfJz2hIYOIXMBXBFqSRra6tR88TFBwhf0ghNJTXSQ5XS
# DATA TrvXSs15Uq51IVUrm6ad27kDHsB/lqA6J4LaEofAogH6CI/teXsPKgGgCWwLrL5X0Jqb1lI9YTg+9Qj+VQNrUyYxcImErICYDdn+
# DATA hQY/LxMYqKi73ZKXC1rtmKUn2hv28kfwl9o3KcA+DUdlvkoMTQ+EI2ZQO2KRhC3ssd1PtcR/otXv6vJEvym/NVd7r0D1nM9T26r2
# DATA 6tXlfU3GlNxNTyRarpD69Tu9Ll3tqgLLsrZEy1JL9eUKftMV0OYJc8a/yANfr/6tGmyt+ffV/cvq0aL/rHyJph1SuF18pCzAIZWQ
# DATA UUQ43GiXmgEFjThym0x5io1LbhZJacp3S4vOAowAnszTZ3U7Wn8bruy776aR7fdVuAHxHgWQmnv90duAZuNtVfCu4ZmoxxxYjZOD
# DATA GcvX6l9UuriD0dLKWnKJ/hFvewA3BauxHCYxtqUu7ju0shK9mM23vphtsTVq+T5DYgiXk+Wy3GxQvOwO89Voi9cT6lOb4dueRASb
# DATA owv6Q/JMcbeD9lWpmYBnYKwfpjO81T7Y1kR5a3tjfXcWxVb0naOIvlqXC+gr4pZWSGyGlP68VQzU2ChLQgzN4YfcZoWfwdiaG3+j
# DATA hit+37sZqERvwred3vHmfW+LFvTvwdbt9d2N5s0HO99xNJ36k7NO1m0z3+PVlmurvZIQ1gRckvISEuNUxyRDmoR7Y5OeYQ4cAlMn
# DATA XQnCzNtCBfngiqf93v3d5t31e+vvGNWR0RdOSfgt2bVNKR/wbPvKYdy2BadMHL7uIhQD8hfmC49BX9JqIIaWKOPCiy1I9igVTFAx
# DATA 4ylpqWM5+VYDWQe+LMOv5atF4olXFwvocHhHBBc6oNFRabmyvHLdOCq5nlfYbKxB0RiPt6jr/Bo7f/0V6UUnaT+3y6pz/dVJEAhf
# DATA CLEAof8mCxY8D+ua2Gzv2EXKyoidleIvsk1ZPZXxDwEjjkxhLAadX2xUPBQCk4q0pDzodWIgRdPn8Nb9u1v3dzy1bYSzhLe7aL77
# DATA clTdd8HmrTgEy7kHkwX6OjzG3CmyL+n3gm9KMMQZzVYRtbzgiJDEfZslnjhULmZQ9FJcOlnr0S1IZK7QL8hWurcfa8rxmuV6ojhq
# DATA fkt75odbL0wKoYCg+12Q513WFaHnEn67R+Dj+566F99pdTdeI/BJaOWhNdVN7OsdoR84ghDlp1eS0OrKq/EDLQBZeEvmnjyZTEXa
# DATA Uqj6gLd92mxGrYE7t5N74Gy+sIxcE+cfddNWSYOBkWjcRc8ZT6lbdg4wrqS4FQ3DxwX31H0OvEr4lthQ3Gy5vLe87zifa5y9vTpc
# DATA /sBT8XVV7vX0dUFH3x/3UTSggksyW01bP8aBlLBkRYuspF3vdM2nUF4JtHXTBXaVhmjFJVavpJKtwLtvJXitLGFN+hoJP2TS8PQb
# DATA aXluxuJeDuXMUTeX66rd/YjCQhcDZRROqjoHUZf2Da18wohGfNdYLuPki7mWTlpMVjoBSWkWGVpPF+yBJUfaM+HRte+ub0ij2hBa
# DATA YRouNEmIfO/6cqQ9qoIdHPaPLiw6P67TOh9ltr4a2SMDVODpDJvulJB3XTjVxwywU/i58CtxTbNhS0cJaF9RAQ1t1qNuEnoeqMye
# DATA +mLfeirJxEDO+a6/8pWoCxc81pkUdWOkTUS9BkvOxxnqA1nHXeOMEOWFOF1wmmmHPERrVJ0GRzB5J7SCERAnDlLQ1WLOMa9NJI8a
# DATA VUH8QHNUDXlJfOEgPe3kOfr7OJvpPMXBKhGOB60uKhS6qB5xz06yJ7oBnbCUynfaE70Prd2Bw1YI06OBIQCMpAU3Ib5r4MXJ3hbs
# DATA HTW8NDt3lYLdzWEF5kpmc68QslnjAoxC8k8aRLj3xQRSC4HORQpzWIkwV+fZiB/iNUkvATpJDRDyZFuvwSSmbaFv98LS+1AddWjP
# DATA ruP+/BLju+v33tmIMXa7o3Tj1GfKDOY9C6nPEXdP+23AlWtb+f+V2ek0VuqlM2RxdqHIMWYKc3xFqVZ0Vn8dJaSZku6FmLQvCk/j
# DATA xTF+rO+OBSJ1cdeLT8risdQG/UFJNe+HCgVSc9TbL6wPDwothxSWN9nwfAckqiT4jn0K8MLYHp8OcuPylvVycCZq5YedDim+K5ib
# DATA vjdqrOgs4HO4LXIDyMxh/g/SNHBQiB2kuAdec28SJL0YQU+Iymz/g8YKlrGQ+riDsrLxAQblYG3B2tOu94oDmakpaRjDH3+9MI2S
# DATA DB95pQFxv+EfE4YDLrm8NOqfoFOxVQM3LqjCnMiv0Y05bFTzNnN3dr7zb/y69DwHi8kiphWK9CBfZP2gukPG0opUYWBgJkfn+LVS
# DATA GU5zpyNUj6u5o2d/nkqX66UMEKAibiz1rwHsCGW9yEkjVOBYY3N5nbZ6nSOQQjjLl/Uw3HO6F03cpZMy4UPYmE9w6TktGKaRlHqQ
# DATA 6Lnl+fHaZGCeJCYqKkuRaa5GJoHAjr2tmGMu641PEey0pInGTt2+l4VshC7QQvERatdtAyV76JbjDUVEVkE+MRMgrizQkRh3fINe
# DATA RBYRjRbMZ0EbccoqxWmCwc+59kCjsDC9djuZs7/kpdKZ51y9pTZitPJsA/+EOMBgDTV1DMENPVdyM9d50aUiVCbBuepFsoI389MP
# DATA erTljnuk6l+4+MEem9u5F8caVwVTNdeAS8594f8fqOmO/99p55jx/b5SF8Dp/n+ry6vXrvj4L8srV/7L/+8v8b9vvLY4zoeLB53e
# DATA IgRNDM5GJ/3eKkSJ3R+MqopNcD5bCB1t9SxcZoBL6kBHAhan5xXI7nSt4fH/2967NzdyXfei+ZufojWyTgMzAPiYh2TIiMwhoRHj
# DATA GZIhOZIVEEGBQJOEBQIIGpgZmuItS0punLLLrpO6f9w6VUkq9546f49lyRpJlvwVyG909nrsZ+9uNDmU4uQQtoZAP/Zz7bXXXo/f
# DATA Qn+7OeUVODombzzQZMDKlZ548jcF8v4cToMv7QaYgI+BrA4SSQa8/Gb7BZpehHOXTt7lhaLpRjSkYkfTMf7E6frtPcH2kkgIKwyA
# DATA rFVpD/FJK+bLtNpSQcpqXKGAJXkqlKlsKuCVLSayJV4loAUJWAZ3cxdjvKrPwjNelaES+tWELdnUQXN8v9HFGgT9W2Akh+0x4pEs
# DATA KTwSvGJCkogLsCfqlG3ySCu7bJ9w0+0BCr3BzBJkJQji7ri23dl4FFx3Mb1yaXDKOcl0IiWrE8NpsN2iZA+9sgmzAUj8osGUJmy6
# DATA njEq0u7TMZRpNUOtxk2qqURn3Nka/y35Yu6Ucb7G6jgMpnosVmYNVqF5gilKnBwZTtPu94SYFOuF5gadxRxRiYGXlwZLocsqllaG
# DATA U7zUcpZaWEzChLpq6T9KCZlktIM+69wsyN4wYgh1Xho7IRbKeWJ1fRtAVoxHkng4WVgspdk9e4edYjnzooaSvQB/oLea6vQvVcuU
# DATA lo6c1i2naOtUcxUuyKmgJycO6Mnp9wt6ksORkK4VdNNLtrMyE1VJu0qDSfDOndtOh2va7xqH6o2FYrr1RGV1SuEWNH+U828ypCzN
# DATA BfzXIClQmD0RIwCM2l6tJQ7jzsbNKXnvYy3Ucg53qNmEZC8RX8AnEqVinTJoIsVSrY1DHHFRC06s+kTjMDqN1jUHu8kwWw4+EDW+
# DATA vbWxvtOqr6/Ka2zifYLthBT3p26LBlxlok3KRgYiXcuIEkT7w+XZ4JwTdBhHPN6X4KiANi8kMwzKL1jtpGpeDVaRZUhMtJh9v9qd
# DATA 8TCOA8xQoIK9VQjbZIiA5x30rcQ8llzYzwCGH27JVzjWljAIxHUKgtmLQPAlX84u4aO3j/Z6B9PhNOa4XI6ijdmTGd6SGkpzMCBA
# DATA Hm/g88a1GtMjBbz7D8cMyV8wYvELRjkXnrO0D7YPqalBTgzuxspxxnJTJZuJbpRn3nxWFhV4rBe8pGU1uhkLa9+PSmC7XqteMA91
# DATA e8Lcxx8TmlB/61UmpkshX6lKgHUBaNaTdOwuL+tWC9PqI3uWSjj1OMEpY4NV1sgmTXj/LUgDYPndi9Uy7U+0EjCOCFhRNFMbqTV6
# DATA HZnRuBYz2SDgguYQbNYwG6Mldf4YwbRVUcOnAzT4YZGVMT9UJZeahSblxDzsjCu94Xx/OAE/6nkdLpyAg7GcXIxBIFKGumbM7DgS
# DATA AkiPz1F2o+apUeVF5flTtfuCmjT1uhIRko20Qp6Tt09nUx8Unn//RLcx/cPVM+spnkn3k+gIHNR8Z1gngryQAB+QeATy3KguqMB5
# DATA CiSHOpLGYXkHJhJq4OEFAnbdDEF12u3ipuisMiB+qVaF0iyPB/bGoKcwmrnWF/yn28aKq7JHGc0vKi9wggqBYGMhdkNOUJRGagbu
# DATA hvjprklxqdC4abzUJENYjWLHO+0RZBFrDaeT0VRenBDuVG3xjQXFNLmf1C1QhOoBMtKwcow/ib/WmQKqNmxtQMMyB1MQjvAUyRiZ
# DATA 8HWK8i8DocSTIf1EOBQJhoIQL6dgd2HoFMPblBLPoO8XtpoyWWK8kwHEE7VjAu4v2AmPQsjvNu0cBsaJAZJnnv/i7FPASQrOvj3/
# DATA +PwjzLgJCTo/Pf8E8mcGZ5/K7JuhAzUPLvQfDASrCPb7bewxIzh9hFmPWerglyX0EwIzfYbV/uHsBcA3US1O0s5kXZApBNxvhgB7
# DATA MuhFXazQgIcKzr4Q7/8JU4H+E4CYJ8tYaQ8YYhRAjKSMww3ttqMjNI+FfAHhrEz8qc99ZTKPaLOrk6Hqwfe/wjTRv8AkpR8D2pUY
# DATA GX9uVHHDM9BFZ2YVNaJdFoiRMhQS/ZMhgyhAkCXdUsfh3kASkbwEhMZwXCb4lhyAF2lN/U1gks7Z89DNpyoPFMmMvIX98Ox/ULZs
# DATA MRyfnT2XtRVO1JI7LTK5fIEIX9CwX2JW7ecAjF+iVn0WnCSW72kVLkL/TyuBmbKbAe0FVf9KFAgvAzIYJIc9/9h2xtWLSzALzaXQ
# DATA SQQYToEwelDFYrpmJWJBkpAyjrOWLygEDL1JDR6Wp59rDzqH9omRRxtmtwDD+xwz7EIW8t/PRkdLIXRLhdZw/WVGVpNk3LPNHUkP
# DATA hkFrOBZ2AEmxaY6CelTq0GRoI9woFC1TXUK9Znf//7VSBH+pONBLDQRTh4K0KgWyO4xmReu+zCocr97T2RUdVmIUoomGFOhaDyu2
# DATA O8hojsOBQE9yOAjicoyurI2wvM9vwr1isymxQth6QXFKLbIGMjQWKgv5Ehl4W+SFqDKGc65T3/4sKutH0ahGyNzwVaNYmYtEGx58
# DATA WRYgkk7/mksFqtat54VEshaHKZmFP5IWPB2vlAzRghWWWKwoPfGzasb0k+pS1ZL4XBrPDJ7C1Cm1JHMpzqUF2djSEhEMQ6CFN4kk
# DATA pfBRLg+GZVQNjDBdgboGEGHIhzCfK13eB9dE3LPYQwRmGMQu11jhiHFzjm+e5ZrthN7gWSd1zf6zWKm/48VJm6S9Wj0JTfIILHMm
# DATA Jj5yUU3mxQrlOoDd1EbDnwUxb3nFgsWu0hUUD1/Yq63oqsw9AGr8tWk92ghxNZInHXyz7qKrX7g37fVB+NHufvrtC8KB2Ro8FxBs
# DATA NkSbrpi01LJOp+C+pbSHknvDijrWSRV2GbKNifI9p8DTOct9CyfS4FHFpOcWwluCblqaTTHzoLScVqaTDk75PlwphK+9/9rRa92d
# DATA 19557dFr239Dvm1er69G9Q1WNF3ANQsRHwLpEQYOWRSFimuNxpFdKmj0SMAwgli9Y1IKLGj9qlyEEJVsBnNWA0Vqp3NJjxBsXEm1
# DATA oDiX5UhG7SbSl85k+d6U5gr7XfrF/E5qbayRUleN0bLrMJLnmYvvaTtujQmeUxSoVWAS19PIlaAO5i0MVXCYLJ3iyuU2HdDK5b+b
# DATA 9jB9rhpvySzdoCazXM34dAM8jN1CzNQnR7MkgzmbGhW7vxbCaCpsKQdksHVi8IRAxLRPuZFEQrdfubF3S0bKAwMXVgq5iVXK5n4T
# DATA 35K1Bq2q47xsNsaEnE1iZZrNcdAyU/wiUwjGdqPSxaZZTzz4sD4TiOOwKkt1FTFeBt7wltg0Ywm6YrhH/XZHMDEATAp/8APH2y9X
# DATA 31OaZua/MsGRPWNOulSFjczzaihoqumqHi1okJ2GZr46063VGCuHr6hCPBgmiaU2Q5JPqLJS5HSPEk+L4TpJaHOm3Cb5ixyaxDhA
# DATA D3qTFjdacnBjammIkpJ70TezJnygM25o2BBPPfGKqSVbKMdmFBOHPFXQq8H2ZDgaIUragUSijelSJVgOJPPCRFq9WLSZs8uiZUmc
# DATA xQMErZXuVGIEn6EJePV+JTG31GilcUO5txtJTi5+SBnKA0N8U1BGuUsBxCZTRT1rg15Hjxs4wCU3AXO5G68n/U5bqKuBoJ/CvYWi
# DATA P2Dbsyuprl1yX7KquNKtyN3yaMROkuFXh1G7j9Hb2bvUO/iYeQUemcZ+d+Z8Ox4ZErkBoK4lvhXSlWPXnpBWfpr5Bh22yeQDeHHp
# DATA 20Ziw9ACNpaBXHW2Uy8fnv5FaVbhGMS6VQTXByXHN6DcI+3Xt3zG+gJVe7nySc5QmYR+W+WeWLof+KZJzn1NrM2BHHUMyMucPznz
# DATA pGLvinMbKcsFH+qmTZozSP8+8zipcxOc/xJ0jYGpGT376vyT4Oz3cObES5yLwDsCqAApLOVBW/eorj5GrfHXZ9+CthIUx38ElfG3
# DATA qC7/jDvw2wvNTIpmIgf79u/BrX77GDJ4kHLm6nUqzDlu3pRnC71Fv82BK74undpCTVJ0MLVe+N3yy0mJE5BFMBSt2nZpk82/pWpU
# DATA Xjtoxzlu/AfuWOTtT4pCOFoWFOTWOMbMQdJZubI8PpgCO9vEOwVp5BR9r7VaYttotYrGm2BibLX5lUKotPwE8w/qkBqQSdwZciKA
# DATA WIgr0mKG+kopR5DWM+p3SctJYVskPrFZFn6R1Y9sbKz5IqwbNMdJOzuy2FAFOJXhiAI/ZU4YtDyj2IT2OUzAMh33TY2ft3tlVBxg
# DATA KzMGoVzGsBmI/jseRTWVMAwNijX5Dv6Bt2J9qoRfFcM4KTipGrs0mZnewWEpme4RFgfAh8jpS+zmjnSHNw3rt+03gRQtj1H+NvKc
# DATA GnI4Tb3Lh/BVmi5LlsLrOGYqQJKNBQvgf2vc/hG65nLxrvdIYuN0DXS0UX6DBirB9i/EZ73KauqQ5jbqwVRNNUhG1PqG7lYza2o5
# DATA +aLJ06zdRqr9zYepaDrQ4Xc+yeF3ywCAV9RZAn8pU4BS8mvqaYlVAuZ9MWkttHu0WkgBrRYwlVYr9LieErtJ9ZJUmTl+Eh3PzssB
# DATA ZoTIQX8dg5tRePZvuJV/Trt3ToOQZYUEu/KbgcdkyirnEhlGOUcRptWGHf3b899CJVAYGVRhk/8SSof6K4GgxOfcGkiMhFV/iu9+
# DATA hJY8lOGETIAiXSkQr31EiZZAV/6PRs5wbNkLoF20ZWGdgEALp80ahGeQ04BBiseUEqmw+F8jgOsq47/woHrl8O/Z8V+LC3cX77r5
# DATA v5eWll6/jv/6j43/2tIw75ioIxoTAgdp9xPxX/GbYnMSzHKvN4FUXNLJgaW9OF8MWBI1XmZPbLF/gh8p/vIRYZh98c8+PuxCZmRs
# DATA oz+uU2Pxa92WSuxWMpz3TKmpZHnBs7zcA8CK3uSYDLhVC/LZjnEvhLsLYeVnQ3Cgh+hpOMh8IH3ayaPdVCuGhkORtLsWixrZyIqT
# DATA b1SX7jQVrnRnOAYEVQ0DhEHo2qOV0roZcAgKXzVhbYpDKX7SS5kApGZGGMY12Ko/WNve2Xo/tPGdTGQnKvegP9wrhDcltqvlmSw9
# DATA QjwVX6Ryw2PAEtTs4HFZHySbRK2OZ4LzpM19APWvbGytJhMyQ0mZULRqzpKOmOQu75k6Axp3TvUDLmlXGulkr657BtQryhoRIUnM
# DATA XZNmNkkZJiuaDbqb6Kk3ozi5Aj9tP4nKXnsowXXAgwC0z0vM28DHgj1BnqAm2rlh+bcHhNcFR5nTPH3UAvtLdTT7KMC5IQa9v0MI
# DATA KQPrFSkYAgGgMEPSx0fNvEU24ZKdwkKxpFf8MJYmTe9sbAB85ftI1Nu2WxSVIeN2+ThqY5DhFtrultHHXLtYD/cD8iElvf8R2gaY
# DATA e8swFHHgi561O5JiZdI6YsMOIHjWQlBE33Kcy5Admdd9vI3DDE+NutNXiQ0WajztoQ5d/UwI67TmWIcpyRtYaQ9rySjeWlGJak2X
# DATA gpKx4MLiaYJ/4cve6AxD6d/rxob1wjIqpFgwZPxD0Q5QGAhKjin1xj0ZzuzJY98u70PQ8MniUunendPQ75gIJeVl4Ssb6zvLa+v1
# DATA LcDsrK/vbNgbiSLkixhRbkIDyIVfDA/p6fQBX4zH8Clhu+kJmE/heBgM2hvOZz7o04+rWJEZVVwkpOQ0GRWL8gYyK4trGfEWKVYO
# DATA vTteIFjGExYDXvo0oIYKRcYRGISq9VHGVOSK8fHCAxlFViC3nSCGZFxSQxXXNGM4HcOBRyEi9SDFHEDP5rhzi5L7EbmWqYDx0Icm
# DATA 5+0jOzGmeDzP+eBs0MOEvQDgD4v58akXWFAvWo/K32/5MVOmOLHJHhzrZA6VbDQeTo0nNhuVhcbbS4lG2iCDw02sh7uaEq3odbKm
# DATA kUrpRyKVaKoBM7G1KUgHzLMDQCZxVtdTxWuUcR3gMqfuYVyRuVDDgakETkIQYl4Wlrzbk0IxCysxb8qUgi9nihlrSiNDvvdwOfH8
# DATA 4sLCQrGYDZ+YPUAb74ktxJ8r2ef9myM3cTEnyDsxu4YtBzYtV0MO0xUCATqEnbpSBhUxNzNZci71rE+GmZt7WH+wvEKyJaU53/6O
# DATA 97+8W6DEUGB7BwbqophqASlwV1Kyy+nMrjl2q+RISIDg6WiEh+UZjUhrKS2F1BbagLUzW3rRcNOiwqI4iAxlTWscCbEPzgrSNaIq
# DATA 3RGl00S2B14xKd1rvADlHzYDoiA98N/xHVM2Xoz2AnMy7plZdWnXDgMOISNTXY4IZ6XAapnGPMKMlhIFhzdreBkzDMPw1ElLi5YD
# DATA gcdFZcopSGswHR3kpFIV26FOxWSiHM8DakvLo4pyt6uXPaB8x4eTyxxMrvpQ4obC72t/HUuYNxYK+ayZPj1rXQPDKg34yTNEoqgc
# DATA GAM2Oetfrzit8MPzaFkg6aAzq3lqDVDNva6Jx6XvFvNFqnt5fD7fs0tEpJsc1FFM4mZhr88UGR/G2FmUeZoy68SROG1c4KSR/5Rh
# DATA +Xk3kvloLnj6SJ48YEyNnw4/o7wCdJrwA25f5ihheIcrLeO4MPNw4Zw7cxwtXvJYcakjRd7jRM6jxNUdIzIPB1dwxrj4+SLF70+T
# DATA x1zOk0j+U4gHJcREktBHDsx/4eqmtSOXuClYaZrgDr5vUTdeUeIYqjJnyJWnVwthUVLDK5usUS1IPotckUzF2iZDaklw1c03pTWt
# DATA mcol9zk4IyyfSH8ozD+aJV4gNT1ae7C1vLO2sd7a3ni8tVIPrUBb6Z3E4UcjgrjRTF3MrX6eLrnzZXL7EaTZIFgoy2iJuxsUrvXo
# DATA /KRtFuSLCUp/pZaDa6cMAC4nlf7t0dr2o+WdlXeSFkTQrXP9gi8jcdMGI12uaHYIETb/7LsXSsbUQx21BCQL1CDPiehqx9YXWTfq
# DATA QFvaNGNhHSUzutFLZmr0FEFoCaUgnKU8Qiudaldtepox66S8jHUOA7cv1YSM41igssucuRogcRsZketb9dUwHbc0z6HJRcLJM2rb
# DATA 9a1319QqfBUFijgQ+z+avcqEDCUtX7SbxxAHJ4Yg2BsPn8aovB5NJ3FlLiHZNDyRSzd9C6eZSCfp07DOzkx9CRO+KxCk7FVSCyMu
# DATA yJx5DNDcEjI5EAEtiSTSahqIh3HQ1D3JiWyrM+41eD1hS1mwkr8JssVcAJwrYC4pqaThihiDXHNyxrqu9QCaRz+a5vbAbcW0zlkU
# DATA ufzo/tqDxxuPt2lKdpa3HtR3wovlCDT6rhMFLshA+ATvcnJtoeBARYQYolf1hOgpTwBtReJLePY7VT4yUxCEhSjA9Q2mR3tKnYEW
# DATA a+QjAQOjMQYb1P6mghWRiOCjaAw4CjFiCiHiGC5KjGIDjZEyW4PHEWbbViI5toDrzq2V+E+ijLAsgVehjTCWVcKuaFTGTD5XQBiM
# DATA kAnKVhGyqgTUnnRGxlMwa3uQL3NwoGF7N8X0ifM3ri2YXGgRPwSN4q8xQwdbhjlRWUk/AN5futEZ4JRQowkBytlFmhLws7e/H6F6
# DATA Zm1Tl34EAZcA1hm0sZ2VYB13CCHOAR23B4a7IuQIjQCu0MskHBnSWd9a+5JY3jNR8QwNRHoFs9QHUiC1ThfMRXiPdIQO4yZ6eNbU
# DATA k0nRQT9mttB4NZWHcQEnyueRdQLK4dFZfLrURKgTJr1LBp6lHfNnAlIpHcBsrcfp1QjQrwY7gk+qCYEFRk4+kq/K6YP96kmErHcc
# DATA H/ZGgFg7ILgjedDqMv5kwrLk2y3MUfXuGfoB386RE+sraTzwZHiHOIo2xPO2JkOkFoMUcpoJ9KK4BNLoXAqOp7L9sLGn4lp/VPJ3
# DATA f0r6tIT2NfLTMq4Mx46tUrXllQval9yiHDlbI4Kng4ymeBYWi1m8ziuIMsOU1F2E7MKX8K4jyvNA7s8CxueLNsxOMrOZmVWCKJgu
# DATA m9GhdKlAfyg7KrXKzJVsxyTl8ScGyB7k05A3irx9Td/ElxD3dC+kmCcd4QzXXXOPkpJIci6zwuzdc5yL/sJAk1RLxrLNaQV5KVMb
# DATA V3qJKH8CmWELOB2lTKdO1zIkPcyTm2vy0JM4pCfSlEppFq4nllAyzJz8ag3XV+PQldIGesVXsRbDpHNECU2yHl/eWVu+9BI1nM0S
# DATA xg0NxWARq40Sw+V4sWcMCTfxEqrWDCfPdGQFTK2rH+TL4CEiMx/bvec9x9ui2TvPTH+SXF4kupcl1aBwOmg/aff67T0CWQnT9NFX
# DATA cpxMV1NTuzB5IjUw5OBscWlvOOyb/unqSJJRHkUvV6mfjao44DUd/3UsVTdT38oqVvv/pJL9qQckVZ2i291jhoRRIMtLEtMEwBo4
# DATA 5y5uEUdDwe+Gg14Hs3Lz8wTZdQiAlomHfqSK8IFo+ZfLhZeK7edvnw4dz/6tCA28+n5ywRS1tDHWTwMh2cgVifczViaU5qCVeKHx
# DATA U7pklZNsh73uM5phI3dksWONBSqhMDLVq8ur7ysfId5VLQW2CifXOmsdYa6FO8Q5MOG1I+OS5Gb9oThO59dXb2zWyRpiq63z6dk1
# DATA 2oPVYtnalBZRwHKWZAKoD7Zw4kgkTbtCDMKn+iQyBFaKBYjNHsWbxYUFhTjRGfaHY0+xpp3YILmstqpWMFiFQrfwtFFOmNT5FJOi
# DATA VnI0X6nxjJuCluRKkqpU0IW5Sxuqvok4sZCmDzR4cnYVuCkabScQigLoir2JeI7VgQBFBSbEaAQaH8xcKpV9s+SDP1sMWBv6VWOY
# DATA +lBdTaOK58glH55pZ2EzB2gLttfWH0j4VtTcK32fSYqs7trAOEawXHXbfTASsfgJpkFElMR54rCWuBJIre7ksD0x9Aow9VwixowC
# DATA FZBK4gBUYahnmDwdliVB6IyO0tbSlslwkCQqjGvZ7R4jVHOqrgDOSivyMRJVRKtaBHFWAxBMcS+U8irNgNUlCmVTh3I7uNAQAWi7
# DATA iVSG+xj5+UnCss012q4y6N4kW+kJJ7TuaVUALRtHbDKP1GI90UKruYdQcTQMTnYHtJoxOy+PSeI8Wb29sLiwOzg1s44fDcWhlJIr
# DATA UWcb3K0mNeWJIP8ja+xwQYLinhMUmb6yJczWx668VAAgt/COCDrWMDUBET/PIDT4BoEC8oDZpSK5c7nz0aQzj8/NawIhFR2QA3Wx
# DATA aKaIUVSjv4PrCnXLnkINf4zBxIJ31WQaYKhczotmt6pEOeVXQmSaEnilS+GcH9DIN2DHaOuUcpIxyPrIb5nILIIS4halOz8tOlmy
# DATA +E3rMIO5kdpH0hvKZFye7N0pHOyd5e3Wan2zvr5aX9+R/Exqc3JARqdlqKfc9EbUYNmPduzPUn8BrGJ1Vr0ADLELN9zUUao4XXqq
# DATA qob2t87bKOQIm7b7jI5F2zlgQwruPRRnTnGAe5M9luQuGYgRMv3VX7UzeAQsQQRHkKmMlCsxHAMEI28PAmMQcR/WSmPFJ6DVTTwB
# DATA 7iunqYaRh8icBxh1KKaZWowUaKCUcDAML46wrGF9sl/L//xsOObUN21AZhtyjfbd1JDcfGrAS8T2ksN/u9+iBrgRuUazimTBUb+V
# DATA h6KTR0mVqALtU0J8dXhvVnH6vHoCVFE1Y3N5nemgXHjitOhbP6fsDwaooV0L1vo/HuI2lURyQ95qdoy5BB2ok4KBXuQH9XJwcVNW
# DATA RwYpS9xcTBoaqgzeUYsdtVzkPjUPKlaDPL+67UmUIEJvc3z+ZCbf1YCHXGrCGJeYdK8WOzn8fD6+mdgKL1gOpa/C4wOGjCcL5J07
# DATA B8Wb6dY81F/MZXjcqj/aEGd31CqsbKy/vbb1qO6Ab9iLu+q4jtN6t/do+w1HCbrvl4N83uGYrTKBlNG0lrKSX6Vtk9NcZkJQuC1S
# DATA L6P4LQ3h8irnzjyIUtpIxvWcVRmN06yhmA4AajwvWU4xM7GKM3wJf+aUpeGNlVVZYy2hBUAjnfNUKOTicVtdKKbG1XKJHlJKth2y
# DATA 14IsgYRtUrhxGwxCSSG36R110HtkEXNyI9dbFXudpmGlGntkyeBKJnAFgaUoBE3Ucst9QOqLWb3vwVWFoB1ioH5uPgtv1buWTRZy
# DATA kaGYsb5d+eICtVjj6JTjAgSniCaeKoynpgM6aCdiN+gwY6MXcCBRwuDljaTK7CX3lPNNoNXBsVGn+1z5IzFmKrYuDo2bGZJhwuZm
# DATA Q+bCSLowuWYogaZ6ZREBXWI3p9Op3PoNTllNpP1SjLEq37ahkdLAOLREnFMat72mXLlckehLIoCZPv9JUb1o18OKJhNPXnq9y2KM
# DATA OAAfwo6CvLKeMZUWWl43XUMpW5QZdZw2lyXm1FqhvNmOY3YclQTBYIF44OmI3zDS4jfqcxBPsCONA7GYBp1NW6mTM/yTEzG1CY+c
# DATA XH4ZxYtOrOuaLbNtsc3VCu7Itypk/HdgujKLZkP0d+iGgpDj2OCJphNri+E71jjANYoIg/iruPfzKPjL4N7du7fvXcQbvb7+riEL
# DATA aadU8OTogSK6XxiHf+sJA68VjNCAcvPWbiX7d/EHlNEkS18HsSSVRwnEJOWwWbMcNs1pchw07c2LMqYRXct8YCuPt3da24/vb69s
# DATA rW1iiNBW/fF2nfsG6hAqWjCO3YGy6L1cOAzZPZ0QGDOeneOSLJndfryopWJ5KZne+T+tmSaHapGm0Z+LzmtXybKxM8SEBtI0DzCZ
# DATA A22tTrRUGCZ6N2C8KGO46ECiQ+3Y29f1+aPg15eLos53ykwJkEsZmyQiBzemIRvSbHADmg4Epb0SrDConEgaM3oizsjr9RVeyH/9
# DATA eG3LPS2ntSHhfABT080D1mHr+y+ctZBe8+YszBT4tOR380QctaqqzXjw8iTSsk+MKegh3hwup6cZOdVSJxWSOedYOAnnMTlYQuCI
# DATA xpMW89oWM9Y4GZlM7KL0EskGXWtO+sAnzAMuszlNvpzcEhpMQE0jF4/yEHCdyeR4PKaBeJdKQ6L3YMMnk1Z73uPFsrrx3rpY+Kv1
# DATA 1v2HGys/qa+K0RI7HQjrWCr4z4PpGH/MuXTuy+2p76dl90yhmCRd6LR6cnN33/M8mpnCj7ZB/TBvBMX0DHEX8gREacxczTRAxZLb
# DATA FdVMI8Ucb7CXyRmYVrovcySdbLlTaD/Nl2gqjz3vz8iGl726cyzi78KqdXkr1YXtYVlWre8oK+GrsBdTxtM4ErMovvSP38RDnxFO
# DATA JKNh4gjis+nusN+H+gJyKKjM/ae3+fgsWldnS7x66+AlrZNXY0u0tv8rt30lt96bNwsnoWsKk0jZs3YnZJlJoUYfucA5Y5ZFLX+2
# DATA ysvb3i5hV8i0lH3neby8TpGzEk+aTpEXs19d3C72Muaa3EaLZFa9DPV7MqQiaUCw7GX2vSwDHBeuDGtYTv7X04yFFxrwFBOjASf/
# DATA Esazy5mRZKZArsXJuJyZd+8q7EOXzcl3bVvKsC193wkLUxmdma+Q6Go6tjWMjqCvY/9SUDzpqVT8Hg6/kN4hrpay4FZX1PGHhtu5
# DATA z3aQPJEgGITSkZJLbI2cUobPjmuhBDYJZyOX5IQrYVwKHybF3FWdGXMNPYdEWoYMG0YmR9QxMGJ7HCrtQedwOJ7txLm6tlVfAQQL
# DATA 9CGpP9rceV/HUfYkPMAFbBmWVUZJdRJSwuiMEPkRIK5ogLJiPS/RZrSVgNOuipFRpKN8cPOFwmxt/NQolEjSCG+Xscr+wGG7LTXt
# DATA 1S576paX1tGNR8trCVUl2q3zI7iSJr3Xn9A5qQ+x0zVRQIXxpOXBk2cRrRpyRmWcL1rUjCli4NHkKYz8zLE5/fiqW5E5cxJ9Qczc
# DATA XwnqaNV/ura9sx0mliKpbpjVpKteiP1ZepfevtX9JJWbHr/LOqZmHDFPDNrjzmHvScQnWy4L3W6D4aATvSkT0BvqtFeD6QCBEyJd
# DATA Yw+yxrQHHIcRgTGFEsfsjWHZaydfri9NJaMadkEXa6PoXDqaBFvIBklwrgDbM6EjPMVcFlnLRarAfUIO2rw8wk8tZzD9fHbXSwTH
# DATA 1Rp+YIyEfrlzKF4s4HvFDAxwK5WbeIS3Dq2/9yjqa4eTyag6r4Heq7cXKNTN9zBMs1wGlbGGCfbpkJIW6pLZbguQ5sSO3zWiE6vg
# DATA WSVoPi6DX+YoouBMIaai+qQaNCx3EFVV0VG8hyPEBRLP74eLS69XFsT/FqsncPUUQ2RcTT0xHXjjxAGLIHGrPB7209xL3JKGBwcU
# DATA 2HwSdsc9TEdMRsqy1AENR1J/eBIetZ+VwfQODy0uHJEO8lmZ+xveDk/dCijmtHMYdT7AEiZi7KCr4cqjVZQuBdUhT8V/9yNAUrjB
# DATA 864HA0ZhHo2tQlaepzJvFCuC+wwK49pfynBzTIk6rgw/eGuhulgsVjoIzFAoOk+IW4ycIAoUEg00/S4yeQ5s1hcEbwMuJS4sLlEw
# DATA 6njSGkXj3hA86cKlhTg8PU3bXGHEG3KyxDFuJrAHHO3oq22hPpFB7gknIpqW5DxTdLxuGm8Hbtv4sgyWYAgGlTrbUpuQ/dl640S9
# DATA IVpxqt6CJkH2HJgs7W/IXeACdNNc2SJNWWstJB1XJcXsy8WdFRMdNAzsMvLMYgJ0sbpUWVys/FCIKKPeIApzMAVl8ITRebCxWr//
# DATA +AE8fCSGrwfntklnVFsIcRQlPwjfWKi+gQzvzp3bVfGf8XV+2h0hFcuIOB+/0cOEPmFVX2RadTxUMmUZwmCr8/CvvkYjU51nPbDl
# DATA vU5jJptAI6VLkmRhloPXTmfxZBKmylKYEocFV73/3bjfOdzL9i+uIphKIUkpjgnbjQJIzoune0ULsoK+nL4ETE+qR6CpUctUhqbq
# DATA /XNoULuzNQrycGbrNr2KqNw2sVM3somQRW1IOUZ7xuTlVd7pxzGCCsmkvpXl8cEUVusm3ilI6DtQGLRaYvZaraLxZkXQd6vNrxRC
# DATA FeEONEuoy7VGqPTpZQ0DTSAt6N4fEpTPhA89rMnQ9pfpOFJ8uTwd9/kOnwbKAEyOOxiIVWrvVv6UeFQR9MLwEXiSLHPQKjKvaRyV
# DATA ge/oX1QSyUYu5oHcCn2YDc2MkSmXgXzF0xCFW9tEFZh0gDGkS9PJ3nYgClGiR+TA1IS71hDZ46F7LPvaO7LTkFJRz7BMtqpQ58iA
# DATA YoI9+DsIYqh2PRZ3YjTp47P4B56ONeIU/KrYYApeSnFRJtBrrTs9GsUFL8A4lksaDvxq4Jnjb5NPRoNYkFerHXd6PYaYZlm+n9XC
# DATA KLQUv2h0x4dJySZmAF3B9HVyzMXg6SvwcpLnUtOIVQucFpRsbRf4YqLmym1PUc2FetWx4Omhl0Dxs4aYzwv4XVno6KVUp0lPp2bM
# DATA BS7rDOqQAGCqtZeZcJdnZNTngje7o2To22i8WTlyiVYZbCujQQZesNsWuHj5ijWHNAFM/B7oOUeBfxmEmdkOyd3d3kvd9cVqNRYN
# DATA KmHdphi+zEqVZQwkaDxCPK966J+FdHgk1JUTzoGhFs/urtwUjczJrPBPTCw6bXbzLsTsavUGXHVEXzBdZFd9cUY0qynWjp8A0VfO
# DATA 0CnNKqavE3KvpNT2ENNm+VF6N9vi6SXWjt6ek8BJCbtEshdqOKWJorHQzK7QEAHSzpYGuUu/+auYLS1+uV3VqEZp8yRLNi3lEmEr
# DATA m+Q05pYQdUXDWmg2arWwSa0WrMNWi1sEcxz3DgZTBFYswNd2v7K99mCnvvWoFOjf7zzeNBPN03X6U6ACSgGnYrnZEiexY61rSfq/
# DATA kOw9d2nnTxIXto9jQat1qEW7coKGZfgkGo2j/d6zDP9PG6rXStOrQA1zJcb0NE8chWPMiO6iPadLNaJFZ/8cnP3p/Bdnn5/94ewb
# DATA 8e+XwflH5x+LC8/Fzxfn//fZ5wFcP/9YPHb27dlnZ1+dfX3+m/N/FI/C/d8GZ1/Bnef48tdnLyrB2f8vnnkuintx/jG8/fzsMyj/
# DATA /CPruQD+DxW/OPv07Ll48pvzX0Hlfy8e+fLs62B5c60srn4ryoKanr8J7frk/J+gIHH9U/H9N+LXc9ECp8HPscGi/LMvzv6IL2MB
# DATA FfeUTTrc5ZWV+vZ26+3ltYc8IP8myvpWNOpz8fcrKC1Xv7nSP+HLX4rnqdLALO781zgi7+zsbG6X9biUAvH4t9iLT0SR3/D3X4vr
# DATA 9NpHosLf+EfvOYxeYA6UMxznv5Id+JP4+ZF4CqboX8TA0WPQ2K9U860xO/9VYszQZb31thir1iOI7bkPBqO1d5d36jh0/zNl8rCD
# DATA ot1/gJ9y2r+BERAXgfKeQ3/JyoKdg0bgJaOTC/cWFkTT/z9ZrBxx/P1cNFz0ONFgaZDUDceGOiT67dnvzn8l5pZo8CJkGWDzcNBw
# DATA MP/Irfod9vdz8XXxXvCT3v3Uhun4AE+70pbO78SXL6Cdn4jnXpTwLlb/NRDmC/n7OQ8jEmA1AP12XJ1nn8PoWfto1EdvwETjkEK5
# DATA aRaz+H+oBtEqQaq/B+KxW4aVfS5G8xOs+CPxMJYl5o1f/Zqn6+vzXwOluwUgjf4Je/Lrsy9EMV/iSLSnk6HZytN0pizZILpQaQ4t
# DATA 5IezfxUlwzQ9F1ziRYJxeFYKT+YXSIGwEn+ZsazF1/8enP1BzMkvkLa/xpn4Sjz1jSCfF2e/xztU92+AnYmyvsLplVQmuNqvRJGi
# DATA CXBX3BNE+XEFNo2/uP78+X0mfSEDHX+3dSyIz707d/Cv+Dh/l5buLN6T1/j664tL9/4iWPg+BmAKqjdR5f+h83/jxo2VaDyhUOwo
# DATA YCclkMI5r6w2fpNuMXoabElLnHT0ojAJDNruHeF5VmqD5W8qiHR58hqcn+T3YTyHcURgzen39gK+DIcL+chYFaZFSnXlWH0VLHQE
# DATA 54s5KpClY1kgnaVLlmGrRRfjUoAnGlZyi6PAII77hZtwMCghyCmH5e63e304tzGTroVCEvkceKTgdb9Afih54WZdHASA8wqe++L8
# DATA 75nbAqtmXsnyGAgLuHF8Cw+KnZFENkuGe4HMVlTxMRQlnvoKt/bnoYtMbwjcovOFRsg9AT9E6AskcoTUaDXokjistUcT6M1wOoGL
# DATA ZHFUqNZ3DbcXxBEnu0Bn2M3KIueMkAdJu0IYV9KZUVNga9TujQuHw3jCcB76VomSB5lTF9dC5Q9I3lfyTba3iLfBN633hCKE8LBq
# DATA FFlkdY0o2EDMx/Oc9aodYw9ObB3ESxQ784iiJvF3uDvYHe8uhDNVtHRgQcEHiIS3aClfCpEiQGEOhEcQp1l8FLIHnhdenP8DEAMI
# DATA mJ/iK4JKknmmRwaSBPQqCQGwuLB0J7iJf2Y2+N+TtMeiAVOwajyIILLxom9lKXaiJPfCFC2FzPFLEC6DR737KtXfVtTuoidUEA9d
# DATA dgRTH/3dFNxjwDkcXGinMWPWShRjsH0ADVUUAbSI0MUc4zfw4hRXSTWxdwwK/6KaaOsqBbMwHwif3V34IRrjBkPwc4Bv6JsRDdCk
# DATA 8sa9O+hgg4xCVSt7tSFK2d5+KKNN4qCLGasQ07QXIyYB+ApNGDf/TbFMQE0kJnLw82g8lFkNKLiEn6cVqxJW7YXdYRQTvoG5bELp
# DATA CDmzJ7B2xC+9+Oy+5Aw2NlF5EpzSS0YgMX4GbBGoyJHNfw9rAWiLTnTPs103r6J8xQdgHHCVe/aKgsWF9JihLcS6J4N2bXvPVc7V
# DATA y8/TBebKPgPDOQgkfDpnwlH3U9iljBEV3EBceY5HoOeJs0kOTvm9tIITSpEsEfeJBEB8AIOgJT/wb9oify4NXK8GME8ShiEO9oaT
# DATA w2BrexkXbH1ldXv5TbFBcYqcI3ARxLtHw+6030PMHINdjaZ7/V4HEI0TRCBuCTZm0YOP3zAz85Q0kq+LW5KeRm1IdULm3ziuyjIl
# DATA v9QOx0bjXqk5lWSuyn9L6CL0vgHbgZiGb4Xs8zEKOx9L3Rgq7HxCz/kn0g8TzLXegdKrBS3rXfIScMaq0o1AkCkkUhmJsir4GExy
# DATA azJsxeLBQTcuYIUyOViNkoMtNiH1pCSMymD4tCBpozKddIoV+CVacTQqzOBdKO99FaDe7UsaBT7i+wQ/OKv/E5zWvyH15vPzf0SV
# DATA xEfnv7WzIHn2QBVEMjqeLXAZlq802Utvq5cT43g6IzBlSQwRJ6hjPoQyYoWHZDycG8Hp7H/Q0KHI9HtsVOzIXshRlOxlCFlK1SMG
# DATA +CNBw1+jVuTLMNF0j0+wzwvYeCHhBwxjBnRdCCFHVudQ7DiVUXRE9qPeE0jYCT9ZQOl3dT4q0/0DSzGsJ5SHUtY6D7ct2JML5Sk+
# DATA +1+o7PocN9fPLUEPBEBbnjVFQndMxet/xMONGlWUEw15VnRQIqSPLPmMWp2MGvaYTWx8QBAgxQD9XKx5HCTiDE6f25PhUa/DdbkD
# DATA p8qxbCFs/shfreiaG3aaNUsGYiGWFadEzY1kIBtnsbJJLz2UNNHtkdNPNwrNfhh9kuTzMhmSTHxKqIKQFIkP6GKdgL5zBGu8htF3
# DATA 5DqPMMT7vWe1sDLpx+XQM5sIlzyMK/td4PwFs5Lw6V6IhiXB0qP2kZs1C66x4TLRMeOJ/f40PnTCAKG++HjQKchnRB8Gw4IRzT2M
# DATA lU8+TToGudO6hEjFvtEF5G4oMabOFfNoBZsXF46iyeGwW2IcBAeBz0xRTg9Y0WUyE7lxIoQryUPhvdtv3PHcBn4W/LdgYbjw+utZ
# DATA PHZ1fdtsc1XwArGV/0EZO4yjH3DTtfU1xTgCtBFIWwmyhXviTOVgjpmqpAohrbCroYYUkxhq5qvEOmCnHxwUwkZ3EDd3B+Et7Kbh
# DATA nSHnK+pjRmpIgqHcVsU7ykcvGh/1JhR6XziBO61Ofzjt7vfbYNIf9cjqHSJgAM0beSGohzjhD7170BnSa/yWmrqUV2UKCGonJZxw
# DATA GxEdcZIjT+NADDQSUZi9MYpV8pBRE0h+6mkj2fYTdEcRIwosjn+M+YfK30GFVDDhxKz8Emf/DMShDLdERWK7OP8HEuC/RkMv7j+/
# DATA YwPIN3ygEzRYVuqz52TJhEdCBxnOhPuTfWV4ntwixb8gSX9+9oWoDCxWH2kD3Ce44RmLwaqf2d1lQogstkulQYhu5WfD3qCwH558
# DATA cAr28yfgpU+uKCVr+GV2jwrCKmLuXeY14GxuSG1IQaVAsp0cgqBPCWdTMVjBbOdHrMUIADUSg45DAxqycmu33Lz1Y32lYoJHNk+W
# DATA SpA4FEubLb6kqWxp0Wiefig4A/o3hxwgQa0Nb+HfWyHGQiDVy46YaWJxtvuxRge191xdeOJx+XX+SXs83+/t6VTA8+LyvCUXpj1k
# DATA yIoyT5DiolT1LTlTtzAAJLwlXrsVJuNA7DAyI++Qq+0w+iZKjkkdnV974viIBbdqyFJuARcj6sZii3mbW56ZOMlwYjLPGmaQjHSL
# DATA pzUCp7mxTPUjFgKWrlP0eUhY51Fpd46icoOIt9lQiKcAFcQFzuY1DtEKroMuD3+Ec+LHyOz+aDE7bhOJBdTYZHy51mjjE5ka7Qss
# DATA JsUD0fr8GR5RXwTLK4/qSt0bo9FbbGajqCMOiGISSWfyLOpsY1Kbv5sOwb8xAJ1JF30dOxPSzcSHUb8v75P+RAiC7RHtYtgRHSO5
# DATA uws0tCs+oRE5eYMu3jCvvQbXXnuNW2jQByWn4gbz37A4L2nhViiDCO0EqWHj8aA3EbLGqhEJsRXZhrSdh9vmGXl3sLwvZJkaR3yV
# DATA hyAiRuxhF3C4NNe2O3ivDbuF91nkTVZjOCRHtGcHAgmEkBQfDsVzjx+14w9qC0K62x2o0a/dEIyOxvRWeGMXlES8Ud27c+cSA4SL
# DATA J9fwyIExBkWsKzFo7T70qbEDJYm3NgYrbSGHd9vj2s2y+F+wcLu0eLe6sFAFPmV1fUsQltg3fx51V6N++3g76tRu34OnNkEpH8Nh
# DATA oDYReyyWv0aWzSaNbtS9f1zDxsdqYJ2x8ITGXCoqJldAjMSSoEiWEar0TDlDAR1g/AXgm5B6b3KoYjXHUpI1fFUbRiiHqZUWP1lv
# DATA aPmy0q6OgSyU6c0KE4kZKlBFjcFX7LSZ62KUjAK5paxxyZtSpuXgyZrMrJx80uL80zEOivsWKK1G/tASxx1VDbjhxuxqu9oVaV1u
# DATA Vyx9V7uCGq+2HckNbTJ9YBPuyqNjy2laqupmV2O6ql+sToOEjKqNE2i7IoVBUTKfQtsVU4T2F+yEp5KgafaERU2z/Et3g8i7aiXm
# DATA hXFTm7b4Sjuhz1GYwSQNaGtyca4QrGLyrJhCMrzubEn01eAnUTRCS6XELwrkVownbsjpPej0p4B2HoBnxt5wEsZBH9AI+EASV5JZ
# DATA 0hvhpC+DSHlZVo3BtFYzBXtyp0xjeEULBUVe8tazsC7NZ+x0mbQR8DBZIJR+ZRMJukYS5kk/9uRzZ/kF/JQIsM3oCcou1l1osw/j
# DATA ySuzkHnh2/N/oOPj+X8nxww8YKJxHg6YYmd2UgCRG7qosmE1pll807wFLWnmcCOf4d3td6+GrTvhaW0pRi7lfQ3W958RYAkmcGUV
# DATA GYlk4uUnPTiuGPxApxyUCCRR0B8eVByX/fDsXw3HFjGiVXGAMvwaEZJP5x6NqO2656zbDU2XGHZYRBebtfW1knaoEP9ncztE7EJH
# DATA akYqtXSny8X/E10Up/tPWwfT9rj7HXoBZvv/LS7dvbdk+/8tLtxeXLj2//ue/P92IrBtt8e9PgA+xGBogbyhjEP0+O33hBSL2XR5
# DATA OyqR/r03oKSzYIkYU4Lp4ywXwP3OYNK/gL9ffDid9NQLFC9zMQ9A/g3YRVLBhQ47FOE1w2+O3P783nFi83cc5e7czfa6iAZPaic3
# DATA bw5jmSRA7K8PV1rLD9FlfsVQ+M70s9sij0ZjHwMfsc/Iqnn+EZy2dQTEC2lzw3AM8e9v4aJ4RUzrm4GHn+4Loesp4FSdfQo+MhhP
# DATA 8Mn5b8KZPnxizFrGdijzgUgIwsMemimNQd5E242FrmUj/bL1Gt6sPG0LBi0H++6dhTyAmvTmBJTVA2hRMT2hgKeSxYUEzL7R+B16
# DATA qv5sZKPV6cI+6PX7LpCkriXLnGYb0uiUqRVM0o6Tqp1O0ke2fhpMsWh9/Rh16EAOX6sAIUEm2sL9EpY8sc14LXlgVCPzt1k+9jif
# DATA te+/lrFvHO0Nh5OWZKcFMWwlVpF1JuJ4JBaZkGiGfSHJ1FjlklD9lmGsZQkgAU0HvUktVUGTeBHxYbUqS1Me1XsltPeV5YeRkwK5
# DATA /lzuFUft8QeoWaeXCPWFwDJC1jzuIFqeGO4yOnj9bLgnFrjoNGDzjYZPxUv9YRzD8PV7H0RSUSnOYpNxexD3YNvDg6WreRSj+PJq
# DATA R+YEMHWlNBUZThQuQmf3Fs0QoyZ1iNAepSo0FWIB5Kno9igr6+Swjn4UNZneg0awSGmtdgepekO7RFNzCKByPCqikBsB58wVe2F7
# DATA rx8ZWsbNYTypzU/j8fxebzA/PgrK+0GiGVY1aSo6RIQqT+EAZKjpDG0lesQbCyqkFOqC7OGoL1ViiaeoySGtpQrmObfmiVoJaSNQ
# DATA aJK1Sn8e3sooyLfKxDmDFaBQHnXlBlkKKGhZNI3DECIxfOIczr+eHvY6hzWSmSr4oySlMjNxmHidkAUx+xRJQ7yVYmnipvwGIIz2
# DATA nk44wftPxUNYQyEUP2wzg7iQ2MG5QHurZ4fmGo018jmJlNNM+uPhjQq68sWwHVAikmkMecVpyC0LRUa93M6MEj3l+Xjbv/tEKnZ8
# DATA +pajkT9jHynB096U0rMRjvcnigU++4bHUNpC1PDyhbIYI+sRQZTuQ+KSPROyMNaQqKdmdIsjHB2uLR2lP8VukWipLoLjphtYTGOh
# DATA HD+SHen24vb4qAX8FzwomFSR6Ow9sOjbBBmyWizGADVtnq3Pi13KrH9Z8BhZvkwlB7IF6NxAhSGF4EqwHIAcJziYREkdA+oq+vGC
# DATA qqIf9NgB32AZXRfytjPs9xlgqVzG3RjbRry9XBbsh2iuhriQmtGJe7jDQFqRkaCe49pypzMdtztou1gEbRktHJ2NXHKqZtGbOkOu
# DATA NOMFmAjjjVnrJyHbGBpNbKw49x2J8Xp6GA0YbJ6Dx9q9vqG59DfGbr1pUs3gEjlXcRrJ62WLbuHshfwLsXhfQPjrpzZtn33+ZkD+
# DATA SejT/KW0wKaKMMgP+Ia8+C0UAWZScIpGD0gLjFatjELRHi9zS2LsMFwDgFCnbDrfOUZbTiQy77tMSyGcIcQBu6ZatFUHmOvV+lYu
# DATA 8C8uhroUV/hnY7HaVFhU8lp1sQlqV0DZD5ukRzTvmyxTlsosk4LFuJiFpmM2nyX6aqe352e/Qwd3oKKkZfwrpeUvJtz4wnkx7Y6A
# DATA Dj4Elf6w80HiXAaO8AhhMuATpPi10VrZqi/vBB/Sj63V97bk9/WNtzcePtx4z5JUCL1fiI3j6QigcCQ+yf4YTi+OYyti5TvgJ2vr
# DATA Oyb2STYWShIPRaYB0G+01h6su0rbn0THe0MhHq3JlhaK2ZAsF2qVH6HFGBU2fM8+lsI0GWMGCjBx2hQXC/BPia8AsEqr/tMMzXRC
# DATA FtSAZC9vYUgMZgZYTKiEGBRwxH8YzvpmOv/7FtEQzv8BI26IV/q1UaFt9jCXk2H4uJg9IwPsxm9yMGtVRgfTdoHBvP+EarVfperQ
# DATA PB2UEkX452ZjoEQ15fYBuCJ+RyaATP3/4sLde3duu/r/1xeu4/+/l8+rr6iDN2QgHx1PDoeD23M3btx4yKnbIRMQUYl0UqvAOuFU
# DATA 75TGHTMcIBwc5DUYD6cHhygRKqk5t2HgsB2DQUD9PGp3yFIAwC+ox4Ath26C3heQWbYgJjievCNYY/8q4AWECKm+g6vVhKpNNz4A
# DATA z7CsDVjZdNwXdVXG1DpZJze2BLdh45hTDSDeY9SiHR4Qm9h7hzHP5yg7ORrU2V7fQld/IckZORLmVh6uwYkJ57wPE0wqFylhhHMr
# DATA G+s7QhCrbwHW1s7WxkN83BZDQJk6HvbDue361rtrK3X7DMYgdUgxSo0493h9bae1tbGxo2Ubn7PY3ObjLUjhAYlIU8osP1kUNe8s
# DATA P6hvY4gUajE4u0t3+HSAihyMlKIkkwxDS1kvQk7tecwvgDNHbyCmkkFre/vyTkeQ80C8UJx7tPzT1sONB6377+9glUbYvFLbUgqp
# DATA 8fBAjHXM2XHGcqYFQQGGIqLZl4LoiQ6PEatiE8In48NgD0xsYh2JcRjRM3GJs3tIuVSK0TEek9tPAyZDGQkOa4zOb0RxNVBqtnqQ
# DATA 8REvsDKKjtx2gg0rjyp6uMDyUYjZPOPzrDYx0gmydoZdOER9Mou5bITUP+iH0hQ2RnkHkQyE5okWpeCY6KQ+nEOLZp1w5OGIGXWT
# DATA mpvHSDfJ7D4Pturb27bY7XSYcqTIeUWVguyXk3NzMAS1GEaAwj8Fz/lbFmONsLYasOQDyOfrw8nbQA5ONJlRwEmIo4T+OZRZA/+i
# DATA OjXqLgPGt2gRnKiRkgBJHUHSGcolNqDkxTp50huiLk5W0ODSmwq9AF4SzEIsqQjT0AAPEoQaS20IAAeSV5MgWDAfal8oWHhPhXwZ
# DATA K6QCmtMKGJCfFbAmiKC1rspGFZO9bxi9aDbkg+D6dNR+Vlgo4VSU3b7okWkWE0VWiLNQW2o8ovZrNVEqvYjLGOcQnNIgRGH32cJC
# DATA effZ4v7us9f3xZcf7jc5ZRo+WxRn0KWF5pzdCZ4YaHfBc/VW0DgJ23oesSSA0ScmQg+K3/j3tFlslJfuVN06OAvhMmWZFwXN+TL3
# DATA YU5Dfsfn00qluNyN/LuqDsNJ8gLbMR6fS2hq/alevetl9gJ1eJ6xUO0ThjpTmB5W0puqmN5G/0pHshXXHSp21pPSXoz6EUdb6QEb
# DATA HSJMOnt/8iMhDzDs8pSgWzXEZr1JrpqwckO2AfANz2TxvMmKronqYjdzLOoI5PKDTZqLtBal678HWK3E1AXn1m/jaV1epnFr4LhV
# DATA m940jXoI0B2lwMs9nh4VVKENLLCZWbZgDoWZPKKYTDWKzhmqEbVgoep1+XDnijOB9dGkCJYX5TPX7cWjfvs4aGNEXRtyMwQ3FgIG
# DATA G7hRcf0PsknW8ApMpLIVoqpBynrzSBCo3EjWYKwgbxOS9a1gUd5YEUMPfKcfDQo0rr4MHki62xPMqGE9y4nrmPzxgI1VuGmdonGH
# DATA +NviwoLnHSIAatxNfGberMVtUmxsi8aS0Zcp/YZkllU/C3UKjfrtUQwpTnC2xEsWVRaMevYFOcSHVBHJQ0+BCL0twe2rmOgBRIQf
# DATA QUO2JHUZ9cpL5naf3FJOBTvv9AUpWPKQ4WQplcWCWIjxS4SP/vCAmT57OvCeCzlTIVWRJyOn5CqY8iKZEzJvdOXaAB3vFYKXKE6X
# DATA kiMZ28XSr7EMaKabUeH3+12/evW9rY31h+9LnaqlbK3/dOVhprI1gVCgRDHgk8ksmVWXsarnISgXGg+nBCv6zJ0qPXkVgiuSYZfq
# DATA spVglPx+9R0KHvcADshnrAS6aagIYkQ6fUhhvN91/aAMLqVVq/tdjutP0mULqbtAByA+W0Gcx0QHgfLhiKSdQtgAGYHy6k3G+7iD
# DATA h6+9X37tqPxad+e1d6qvPaq+tv03Ibn2VQ6OaI9HMaKJXgl0DoGUWfCLqiIviVBF1IbTyX75DYhGhZ7HtZDdPKQMwm2SnkfJbjEa
# DATA E1NaZKxPm2hyUeXy5mZ9fdUlxVQHKzXcoFGlllZdB/iU8Q8ZgppsQxJXXCmnIY+W8uygm8W8JYsTOIRJAuIeHJmyKcxgYpR3TqJb
# DATA JViZXBapQ4yDk8oJmQF+vyPFCwRuWXyW+VX20JjiLI2QVJoYvUN3N23xuSLObp3DQaPyeH35XTEMy/cf1sNUFizbkpyaWaavrVVz
# DATA FUi617/XEdM+n6PhWMKKYNCTPctHggcwBBL6DQJmBj3n8Rt0nFAq26217a36g4IsRGJtpEax5BhFfQKYDjptOmiY5TPUh6XYso1y
# DATA 1Po4ij6QAk3i/bL9vtNFUE/VZDlw2ijYT3toNNWAk91jCgbGFxWGg+y3WRK0R/wLxuQJOr0V9pBnN5bowKKeaFThsbGQ2rr8CAjA
# DATA 9BC4fnM5DB6WzuozWhMNunySgUGGbLOFcViGDzBqQDQImjcZlD74Sf19vBWS57ke573ooDcYpBR0v/5gbT13UYBeQG2CLR8BPXTp
# DATA oHzDm+RpIeSCH+m78ppDrzxQYWOrvrq8slNfDYw2NHEPFk80uFzAdiqy+kIcfwSPijWmlbXm+a4EhEqeYy2DFp1eG5THRB6/L6oA
# DATA UMcnM/dyLTiRNVLmzpLijJyXVf70pNpjMYeyEBo8VV6Sh37QKkNVmDtR3qwc9Id7hfCmVGo0qvfugL4IH1JPeWuOhYSSePv2koYO
# DATA oypB/OTKM7QJCOJiqxLwnQSrM8ys+A4deQwxHrd1D78zxhvcSMisgUU0jNebxeKVH5RhLPQeZEjjvShrSLwbki9h8qW2p5fZotJ2
# DATA ndT9KmMbYnyOSW8wjeY8gS5GCut0/p+TfZqnI0JLRdqsAHOGc5Hgdn+7G98svFWNnoFxbDe+VXyrwJAwraaBHtO8WRQP1uDhys3i
# DATA D+ys1WCsqTwqVv06H81Zift8CHTyVJD6h8hXPmQp70MdGPkhYCy99UF0/CFsmaAkg5jlD+N2f/JhN0boAOhMY7GJNa+ljLJcYvTw
# DATA UtPweMMU3bs3dsOw6H1VNBwUIlhCMfjLWnCnmhqg5PBUesddUwlBMrFgqBhEERmCNqNwQu1H9Cf8BreYu3v4ArEB3ICcpp8iZmRN
# DATA XC1JpBc60RtrkfYb+KN86qmukrEJNWUMCm/jUoVfeKt3VCy0p5NDscR/jqpEQSiNaq1JxLUnCCAafygmstcpAo3tbgMmzTjcXTTK
# DATA NjdVt4aQ6xCFNW4InvXW7p5FnOL6dn1lq77z4eby9vZ7G1urH2K6lw9522y9JfbND8UDq/X1nbXlhx8ub67RteXHO+9sbK39zTKk
# DATA RSq6hXJlqjPFxt/ujncHzVtheLEOzBYqGrvx7nbz5lui1lmizIc/KIalVOEgqxm7e9HxXxmdNCGg0n7vhTYNZJVfAFge8XqT/4oy
# DATA blXKzZvV+XkYunj+x9XmrSp9a976cWIMf5zd+meLe7uNxkL5rebNRlCeF//+uPx/SWtR4j0J6dU5bI/bHQiwRmAe9UusJ3wSFKTm
# DATA RYiPmIQgtwkmpd/GxXR7KSAfR+vGK7Vgcen1LJFVCXSrfFwMOGdnTFHf7XhCSO6VYOcwUgpbS3VHmkrwHCGsdnSrqAAMH8uDtpZa
# DATA nvzEUVh+pcy9E9INwxsAOSIbC5fk91M+3PYBsXfSUo4oLfZTKWgL/BYZwYOj6QS8j4OH+Api0JegnQPBjibYYPCeICcB8bM9IeD5
# DATA YNI+MEzvo2Hc46OyjvYkkWer/mh9eQVSTm3VNze213Y2tt6nvMCTyVF7MK9Qb8qqua79LBUbTdD5vPMbaFM1J59RfKv+sL68XVfR
# DATA ntKsx04rBa14CmUiJrHTVQ6EVDLdA5faeaxx/kRXfDovPYPmaS7eUm4dLXTdqJ24XvqnhhM84ZTFtZNwuQP7EKhFwIEDAlIAH/XJ
# DATA oMvV30KJtgSZ20W55RU2EFZBIC934FroidENHwsqLC8fcF5sPQXmOSI8pTcNx0/23ikoJw8jZQYIYeMoHg0HcZQ4gfJ1komW7t5j
# DATA TxI4Yqq5hu1PPA5Wcf3EpSYQR95GM4GCTaIytmGVWxdQLy9DMWIpYB+xGEb1aB+gUktTcsGpVTzBWz/7ijhk/mS3K3i6/Af4ZPvA
# DATA idYc23V2x+19sLX0YiwPU2smHhqJHV2mpraevEzHOa8D9AW80K2wL77GDEk+SeJNNWUmTIHIPyrWoIgtF/8W3xLDY5Y8oxPv1re2
# DATA hdSglG9jPHdPpoJ1F47aI0BU5fIk6Dlk8tIoSYPjArwEdLp45/U7b9y+d+d1smTAVbETYZGXaQuPHTXpVlBYKBXFOijcCcq4Oqhc
# DATA HTZrudNUMy02/mOX16cbNeHjFEBh1vhxgDAuZ8DOvWutYsSVlqi6uYZhewcSETJVsfxvrF4Lkd9PNPkXr1kXDziWwcPKnhQXolRQ
# DATA SiM/f/x4bZVfRfECv+ZcWX/9uL69k96uWFwamW4oLRkxfyR2HfmLk9wqKODqDO83doDwOIHNGbjb4rdtIhN9ztI95VeIP17fXn67
# DATA 3tpc3nkntFqUz64pH05YNZNefXrMFCXpwTKgWekaao9dNCz9fDoglkEkqqgSqqlcS6ZRkfreWGg6Sj8KFkWznJkeXL1RJL6+vLnZ
# DATA oqMUitU+jC/wdK4F1BOGzzL1SUpRY/XNCKEAPYStcv1bXWsNjhD7gPB5cu/OqdQ0sIYh2SWpCECYXMoDZADIMhuhp0Hvenspk4ge
# DATA rW1vr60/kAPAuzJoKQDz9ajdqQyip1ycgv8tBex1W5Lu15X4sC0kD5TGur0DEP2KHt+xdLovCfGdlK5Vqv7UQfGWBQFNFcyFW0zk
# DATA MeAZMqS+2EQQZBdjhQzekICD4B6Iodp65sB5BVHH2JFdcBLGBCyET4b96VEEjsANy0VQeUc28HVSReE3SN5EJfb2vcqVgrEE8Elm
# DATA zpTHCS5IGQlBE9H1K+GADSwmb+lKgZJ045aNlRt5NSwKqWSpWWwamh61DMXsHY/g4BXu9QYmxCMBwjGzKWrAx2qySnavbkGcgLgP
# DATA rOp0zue9YHoZwFbRkA1p+qI3LXrnqlqPNh6v70DFbz9cW9nxJEPj4h3DHc6e1HvJWn2Ubm8tEhHYqEAOCerdTS9plZ8iLYF6youw
# DATA gtinr0pyKfi0o4ugmJVeF+EI2Mmyiubci+Z94qnjhOGykCBETSz/PE0CvgLgbtRt8UaKG0N3ejSKC9IeXUxFteCA7cIMzFdQEogj
# DATA PhA25CoOCsRfUG8g3ToluoWLhesAUiQBb+MeKCZMjFsVAMPBL0H5Ppreja5RdIWvX+gIQhGx+JI5OnALdRyJRgF4B1Q9HJTZM2F3
# DATA wNcQltaG482PdeEjXR15MR9wwEaJg8/dqU2kjtTYAkmojBLhRxgiSPbrCkMjLJcHw6fiC7fmwiWNaaRSS5CHAgRIERIs6OQnxyww
# DATA GpKLoQECAFzAPOsDxzpWeU8FL8RN7U1JdxDT2e4GE8COoW01aostG4db6YBSRUyVeCB948xIQ2CJmlI2fSkBU2JrUl0eRqXjMrT0
# DATA aIK9Zgpm8hqPuNgHIlNuzBLXuGG3l4If1WwBqBbcWfjhPYVZfqhtCqwbJRzj3TFC7KA+CNzzw2bxz0hukikbkjKS8tFEjVRVxWS3
# DATA Wj2xYlst0YT+PtmWzYhlcbGSTnbqEX3E0W+Y5xxVHYpcWFfSEd44R5hluvueUVj7ScTtTqgmrGHJKo/fdeITdMg66Uu7yTajQbvm
# DATA ttq1uHM+ecfbvSdDuxh6FoQA8NKmCCc2/AfKbk5PCdYqW+OHn7AIb31jp7W2Lg7iD8EbTFct1URUciPk3x6YjsQTeljAoYsJRqop
# DATA wQ3APA/PjhdTuHPgTO/LOCUPmDiwRDkJH4DMGLEr8HSS9oFATovU37ohW2JIwgxQ4qR+Y8TBQCmKuFAd9pbuQPoReDyf65Zf3eEO
# DATA aupqK4RQFfYPp8YNc/EPPg/Fdz0BTsOyZ4Hp2HJDVIvU8EXUdI2+LMmlroE8ncjZSh8TRxjFFi2/a0iIQ44FUITjyOQ6ecAHwOLy
# DATA zQ0U3RDiOoZ0+WeIZ0mUaccBYZijGLNphAcwGfBIBzwj/igo63fNQIIFUDy+vrSQEqcC73DcG9ZYk/GT7ItRExS6U9/aery5Y3Em
# DATA 1WTsmSiFYMeFBFVV7QCkcDOxgEl4oitmUgPurjp3oD3sAFQzoQMwPjtA0t80FTBlGRdHHJxCc35qbFfJ8Gpmop3D9iDJPVFnjASA
# DATA yB5kQgCFcbtDmDheDiNvos7UYJxpwVxZct3mKjgI3H+8/X7C//PYF0hF3sPJblYA8fJQiG+9n0fmCqR+F32T4StlFf+kuXSmd8Rw
# DATA dSafTvJRNhd9i5wNaTqIMytaUpvcRXc2Haqqgovl+UKiLBlHDiGzH4zb3SjH3p7O4ZHheDmV6BoqIczxp44KiWL4tNXtxYhbZkEt
# DATA JToCIYSyncguoEIiraP2QBTXJZsXEuvMfmwuP6i3Hq092EIXE+zO2pbFE1LXAPxMWQF06zulf/Ymz71zzl48hjrQF8OdEp+T3Htr
# DATA GXuv92XNMnHjVj/TvbouLHI4DELWP7tjl9iw7AKcXetHGbvWheY//46hHNlc+Ys2CgioozB7PQ9Vk/UYk1vVwrbW1+lRMWMRjTFx
# DATA 9W72mvREbDv5NVIpNkWVQliMmUiFrFMrI8wbgAEaAIYmNMeBJWX7tZDiPQViqFVbVKC6wehLj9rPQAkGNAAPuOo5fOk+KH9QKZda
# DATA H4PUwa6ixb4SS6eQKSsac/1wodcNJaMVl0B0UPuJpV2yHD18xFa4JFaVRXgzBDNxXNzaaakIIpaXaslQpzm/u6faWXKK6p4Hx2GZ
# DATA Tz7l5snte6e7/KAvqusCJJyyxK0OO4EmMhgKAGptYQEm2ZIVLikgXPmJ8EKs+dKbmLMpF6szDpjJbSzP2ZGM/gkQA9CPMNNLE0Gt
# DATA y+Ae6KilZExbISeVFt0CW51xxNFPKJHMZpYUnYdIKDrgz1gvkNuG3RDzLYgkddvtApbiZwENdQxqMqqT+F30CCSpEYa4aOTarZnD
# DATA p3cuBfdtTKEhahT9x74rFl3V6Gv5VY6BbkvTJ4dcicT7UpLvlZ8jXkp8820eSgx7GZ5MjlGeCFeVNp4AWxsrD9d035LpV2nHlapK
# DATA xLUBn9CwmTGb6A/BBdNcppWLa9JULqjvTf9O6MhGNynpi18mOAaHAhigbm9QM95crb+7/vjhQ7wDcoFcf5RvSv30iRCvLy4s+GXw
# DATA jGW9svFo82F9B3d+e2nnowcNLSPlCZ0p/YJxVJeTcHr7JhP0kxMHyBNMwOwhkuHy4rsUQS4lWOF639is83r3ChzMmQxQj6YHDyjH
# DATA GrOsLdOEPjNTre7H/vEctFJARlA3eG/BTVyD+QBapN3kfpK63l4/SeD1hM6dxSm7EHto2pjUsDbD2NuLGR3dPqxAE5p6Jd0tGhmT
# DATA EJzHq3SDGpMEB/g8XSEGBXQq0AA9/agtWghwZnvj4dMYkhOz1gKgZ4ACJlH/uOLnlmnqkNQDf/rNXFaWdMHNIg+PJUYMlzH11Uw3
# DATA EmsVMWw9e6fk0CKDNl8um5pBqMXsOrHLaEW0d6dkHqfpeMyRh/CONgteMES0mFasV5d88ybnvAzbT0Tn0c2hql5i13J2rlFN0m43
# DATA /GDyIKtwzcRDLgibIWPRoJyaZr+OPPdAsik3VI4MzA8T1EZ2Zkzk2GoVeoNB5AvKxesYJ8pwB+QqLR2tXRsu44AiYHkpCUJuAea4
# DATA IDkwoLc8cotXdHcRtnU7HZxtUVsBMaVgbEi4MO6v3y9masW8ArvMQwYVC1FrbSNFy2SPX+buZg2zRXWeRiVPNzyXz9BnAMsqBTdb
# DATA /gBXXdWFW8z1P8TzpbWhKS299HVInr3pTgtd+UvGSVzHUqCjSSn1aH55rXOK2mUWe/Ubsmfpci0NxUvpMy9pac9qYGrjZqELXqoD
# DATA yrGJZh3ceeRsuww7X1XgPrFef6++5VT0arAxiBSmLgoaPxuKjrb7wI/j6f5+r9NDxy6I65MxihCiBVoHGJW2OMAd9mIEtUmEoptA
# DATA XSbHY3QFhUcpYRaq+XkYE7sF09UAFygD5bJYLeMVLr2ZGgL+8she2QhfOc8MKeVmKN2V5ysdmHyKdOn6qrXtrj8rsx5/ny6liE+V
# DATA RL4f9Xuaqjuhkvc7wJRS1fAzdfbfj2re1Mr/uajgc8m4V6mQn+G8BAHn1kMXUsNnEvBVKd8NvftlNO6u3jptR39pv7Nc2OQZOuve
# DATA YH/o08xzWGkWXLiORCIEoNxlxIcX1HPDfdOE4NOuzyC54pUozrEVrD2fTcJXrDhv+W30hlqTqOygmlMdh5omrWLnIYu6xHxZrY6t
# DATA sXcldAMD0q8ZI+3fvylKzc0abYAIbGzscDyOxUX1EyyI/dXGfWufNHEIMIi5tbb+9kbrbbHAuTyg7GJqPImngPr6ztb7ZglI2I4D
# DATA lzNNtKfDJOkcDnMXOv/b69POwWAQn+65mSvi7N904h7K7fPp+a8wL9dH8NPyYEg5F8mUgLUMmIlcimdSbgsBANpXlmHpjq5cFd7E
# DATA iMIaRBXmCfmZqbFGWmZ1NX737bU/TFNVa5ABbUpE+kl5Gj3TuxomoEG8QC0QPxKScoem1/2Fg3mOFK37N96ViWn0NJ2or6dVTmxz
# DATA Igs8VSEe4hW+51/Ap7uDGyoEIL0dvqzSxsaU6FDwI30U8tZbvJCrj1yYcEDaqi+vvh9epCkXOpZd4nhmOdgzFajJ0azylZqevUs6
# DATA OpkgDZ7akU0lomxAKFB3Zp2MLl39q8F90ipDfZRiF3Hxj9rHcNzCjEvtYBABbvyIssToPEuVuZnaWUXPPKA1P11JFY18SpKBEnax
# DATA uHQ2+B1x53/WzNjKsQZZ5aqQqxPyzH1+9vX5rwPaSWWrKR1MPr6rTzB7bSFZlYyty7BiSoBHPzc2jYPfF1tOpWd3ucIS8k/7hQia
# DATA sTlaj9a2Hy3vrLwTvswsc2IlmOR/PftdMlvqF5gpFdLp/ZJSCIYzJnXmcS2PyXOWqOeYXbOFPH/RqTofqteT7STp9JOdiqg4s3g3
# DATA e46T/8FIo+M6bM5Op5PtX+C3DNiJRiAkzsxR5G31aYq4fAnDTqY26js1gr+KKGl89CAMGQgiDFDD3g32jinGdDTsDSaVYFMMAgQS
# DATA B5uoaJkfRBM4ZHtKZWUDRKcOS3i+EXUEneEI8popRWe31z4YDONJrwMqzMmQ9peOTIt+KZN9ij2+ZULY51eDGsthpunr0rwoQf7k
# DATA 28w1Ew6H3pRyhden8LRvUhmbTFo2d5X0nKBlVFzTpGAA/vb72zv1R63N5ZWfQMYU6dkkDoKbj3fCrJ5686Yaa2AFd55NexkMukQA
# DATA jpH+9btZNeH4z8rYamxTMmErn3q9CqtLqfd44NyANycR+uX8Q3JJUHCckor3o14sBuHABv9JqJRSn1Y5YAa9Z9uIv1gwc1xWdg4p
# DATA JeLBo96ztUHJSoBZwZeQV9GrMj0AAgO0JvhqbCpnQBsI1h5eca6Li9gNBhQNXgra3S6v93g6Eq3CSBD1YtHzDqC38Om0cDdhk/SU
# DATA reCjRNsLGHPPbaEh4fyhBX9a0aKZd4DY4ZEoUxTDqs6EedVahIRIMOofy1gysQRKiCHmvLU37B7buBr4kDpxeuwR0aDbkriCBXgq
# DATA 7SECUyyEKwShWQZADJkRUwIqepSUngIsiMUSQiwi2kKYt+qH0eBgIiVuMGZBv11/U3xdvx37ev8UDdMkYmAZ1pAf4uSl0Z8ZGJ9N
# DATA VCYcgBbPCLchD/K8zxSNsAIgmrbHUYvRArA13FvGRzBBiQkiQfxzHwGJ8eSDNRTTLbu47yHl3Vm4DQKWNG+Fb29s3V9bXa2vh6c5
# DATA VLzydCGzkYKP5oP6Dnnb4h1SM0O+WJIjwmx7uG7YEmCa0bixL5w/RDZH/ZSOIAbBpxDOg5KbQvvnU/1ss1qjtNhQNFlhnTKbV9vS
# DATA gyi1oRKdMaU99GZTwjvNZ+OCE34inA6XvrsIsvQxxeoR/Zy+LVx+GIngOJr34q2hUPKXrN1yR6Yo2EvRvifyOGfLNje2X7ZpfeTI
# DATA isIMJtSCBI5Jzt1oZpIYl0fY0irM0+JtO+P2IN6PxuU6bG4UK8jqN35bUEalFwvm2Jto1dxC8CM4tRT0M6iytEFyr4yYGefTQECk
# DATA 2cN9B2E/nbYUM90xDBEWSpaIcDg+E8YLfQVcIBDvBOPiGZdsK3rSQ/XC6fe9ZH2EiS19SeLExTff7lA85X9Nqly6e++/EFHCjHkw
# DATA HHRo2HdBm5pTc/w/NKgh29IkMdqKFZKXdLua+cl+6VJ7QyqRk1h4Td7/GcjbVuN+T4Rt0nTCNnMVdJwuU1uHgzvW4QBMd29vPF5f
# DATA dQ8H36la1GrQD8mDRymAYDmZvqWk77kj9qksNZLu0yV0Se48GmPRHbaEPAjwcNYZ07wPPMH/AKlVpGMOTVPSax6eUoiAxisKqg9J
# DATA 2LjuxwJ0XvZZO937+LMwO2yZMQW3N1Z+Ujep3CzP8hhFjxtT+TSRCihy0SlJNQxhruNDVW+xEuj6numYwIoq/NPaH2KyIEyw2gN/
# DATA eE6uCXTUaoEU02qFMuvxOEZHDrH+8HtleXwwBRjDTbyjMm2BhbQlZKBOq1U03oT8ZK02v1LQLo7ovLmJGnAGGsZf4nw2HE3mlcum
# DATA tNx4CzN32s7hEJCNawRyjOKhdpp0kA0QJl0GnYqhKEskTHxWhpY0M7sh4yAzHyLlefHNtPv99l7Uz7iPZrbsKsAbNL0AVJtm3Gf0
# DATA 3ownGJeSG8HBrPws/oGnpf4JQlVxM42mPbaxLrjoktvo5lt/BmfxrSnluyG3ElrbCrYacoUAreikCqKiih0Kq+OA5tLMG/gWmTfw
# DATA qxgw/oazw99xJvg7jrpER/fXSxRk4kwC8L5bFQc/4Xceaf7Fo5pdSYI6LUg3G8LVrTpXBbwidLGIranLKlbQYVUOW3Zh5hrLKFHj
# DATA T+BF/Nnr6rnxodKTXtotqjj3F9ef68/15/pz/bn+XH+uP9ef68/15/pz/bn+XH+uP9ef68/15/pz/bn+XH+uP9ef68/15/pz/bn+
# DATA XH+uP9ef68/15/pz/bn+XH+uP9ef64/8/G9twJuJAHgPAA==
# END_REMNACUST_HELPERS_V1
REMNACUST_INSTALLER_PAYLOAD_V1
if [[ $EUID == 0 ]]; then
    bash "$directory/installer.sh" "$@"
else
    sudo bash "$directory/installer.sh" "$@"
fi
