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
HELPER_BUNDLE_SHA256='df827044fd7775eeafa12dabf9bc8070119dd22569842b01619a9c1e4edebe91'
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
# DATA H4sIAAAAAAAC/+y9a3MjyXUgqs/1K2oohQHMgGgAxINgixpz2OwZWmyyTbJnNObQ3EJVgSw1gIJRANlUmxG2tXvvjfDG9S/Y+4j7
# DATA B2Svda31WtJf6P5He175qiqQ7JE1jl2rbQ0BVFbmyZMnzztPHuzv7h2e7H3v9/mvCf96nQ79hX/u31az3Wr31G/ye6/f7XzPb37v
# DATA O/i3zBbBHIb83r/Pf58fvvJ3nj/fOz7yP9873DveOfBfvvrsYH/XP2DK8L6M51mSTv2Nuj/w/ySYLoP5rd9utruet5vObufJ5dXC
# DATA r+7W6Df/OJ5Mg5vgOvZ/eLVYzLKtJ08uk8XVctgI08mTuXr6I2/vOp7fptPYTzJ/Fs8nyWIRR/4i9UPo1A+mkR8l2WKeDJeL2Ie2
# DATA w2CRTPBhEmdeOvIXV/DiOAnjaRb7URouJ/F0UfehuR9eBdPLZHrpJwvsfZou/GA8Tm/iqOF5vvx7OY+DyXAce97pVewTGkajeJ76
# DATA n8fTeB6M/ZfLIXTvH8gQ0FHgj+ZxXCcIx/FooYcfpXMvS0eLm2AeE+jp4iqe+6+TaZT5AOtNOn+d1f1sFofJKAkBmFs/irPkcspT
# DATA hk6W89gL0xQwAfMEbN8A0mCOMQw2mSynyeLWT6b8QwAjQqfTeIH9+lk8B/T4avwGT0hAyxA2f5JmC78EwNk8CBcID0Po41MFlwdw
# DATA LYLX0PwmuPVv0+WcZh+lE4Q4u1I9EbJjgow6afj+Z7cA9XQxD7JF3cMXy1HK4yXTRTyNGA+XQFsBfI/z43mF8QCHSBVImYTiACaT
# DATA Xs6Dyfo6dDRBwBGnSAJAdEECrbA7s0yIF+wkWWT+EnCYAeK+uooB8zEuVPAae8VXNOLq+AhfncdAKHMkMBhKgKwjmXmzOUwNMHD0
# DATA wKTtxTewLq6CBc7cu8L9gxi1MG7tBt4EBfj8quBnfskkCT1M/GSEXQI9ZVe1uh4C5hDGyTW+vJyH2GUERDUH4pr6l/GCdg696N3A
# DATA gsBX61VsY626Hh5eB0T6AFvI0GEnU6DTG4/glAWCjYBw6u5eT9Mb3W+UYp8Z9gz4xTV5Fl/HY9wXGb+CQ9xHUzDKIg4XTEHEnDKP
# DATA N9MNkO0iBpbkV1s1P8hg0Re0l5mFpVNnOgxltV2DmcByewgh8RzFEG6ukvDKvwQkZgT+OL4EcIiVZcQwhZfVraXzoM8ntCGjZHTr
# DATA jAdT3YG9DBsnQgY7hOmNAIGAxgjIbRohuSG9Eq1WNGUkjBYvmcDEr2NkghmQVIQbC9ov4vk0YAaqtwqOKmtRx1WG77eeooebBGhz
# DATA BrwxwpGAnwJEEyD76yAZB8Auad8w94islUm9ZBqm81kK7As3wItgems3KNAq/u8qDuaw+WEbAFq8GDpYzoNL+Dpk1MzjbDle4MQt
# DATA zgidfwGsHCZUz3FEs7cB8gjX02WRWZ0XkLsFJN36I5gVrxPOcZguFw0tDlbIAZZViOPXtCS8lgkMKDimyYzjBQFOuOYOghC2RYab
# DATA Atsoto2kCcP6OCGAbBwHGUuuzLO35iK1ump8gMzSnMYRPrBeLHOIeAiR2RKoGTFJaIrNtGwwmBoyQw6eAKalFCzPPrLcv1gmgGd6
# DATA xkuHZINsOie2ABIk3CRSzMRiRyMXEIXf+XI6FdzOFWY82hb8CjAJ7hxgOcU2QLJAybIMS5aexXWrw7p4gTQDHPF6JUjz3F1dNntx
# DATA TQUJDLx3H/C4y6d+Oo5g6iKiQZ+ANUFZAO3vX0+kLBo5u+Jdws1BMAWZI1MArnQyw3Z+lkxgqeb+ZRqMM8IIUEWSwUwBMngbGIaB
# DATA hFQljWiZg4Lp5QGrV/L9Ksg8JljcwMjmV78ozFLtHXiNRsRVXILwR1FltDkhb2BCYYKSAF7KWPQDb0wWxMaQCyFzhR4s/qp2H2M9
# DATA ZE1qlKLuh53uHb848XcOn/m7R4fP9k/3jw5PPK/Z8J8Bp51yx9Bs7dTi8mss7GmJ1ew21Pwe3IDYm9aR14AdZyDu4wDg12JnfZyA
# DATA +B8HNyLegtmM9mdOhfSUCom7FBY7iycJomMZ4saaBNlrAT0GxZZYuw05MmM9InFx2oKC74jXgJijpyD3/b0AhpImrP5GEWxpWu3M
# DATA XwORtwat1uSFOFsj1K/hqoEKAGJojVjsECVRlMAOX8L8UUlI55fBNPlZoBB+mvprLBChC4aMkaSMgdEcBB2qa1EwI1Uev8xAdqiF
# DATA wHc8lHfA0LMr4hHEgFh0KAFvRHNdsAsYZwkizBz5wtSL34BWTO8xA7HkEAEHqJAdGwjg1gZfE5g8kG3jBBk8voLA86e1YcDCaY0G
# DATA tluRBrAWghSfQwv8ZU0QEScCLoi2qR5RFtrqnPr2RJGRx4JgYLKz4BKEcxHHEREIKVxsdoCIYrEgwsmzMXeTLscRK62o9UTA5sMF
# DATA kCxAobSXBL6OE6UtwMKMcCVINxFSQyqH/YktzPrAJqj78ZswhkWO38ThciE2HO5qDxkaaFBIPqI+sfgFlfs6YKUY1+ulzBOJAFSS
# DATA 8RLYouYUnsMpqjTZ1Mhgm22ArqwkvFZ9RNQw72f9EAUn6g6guoDBQ1o5LRXaVdfAUlBWZmA3jMeyDoCh6zhP6Lg/cacj7cysCRBH
# DATA iKc4uHTsIdljr8pwSOdalWezAJWvWOwqMu+UMRmQ6gh9ztPl5RXwf41REcm83iADfDDdptkoFonNSqwY0gw/4IUlmR7lOubu6YdR
# DATA ADIccD0bB7fAKnZmOKl5gst0QFryYQpmJ7AMpT7EbxZIHDRfshpk4QIeb4r8hPANHU2SKXwDErtOSDp7ozhYaPMJVXs9MuzuwBrb
# DATA kNqUxtcqvreABWLBLjgKFqJe0LRBvs7RML0luaM4jl8VYhW6sCchLyRi74mKEykLTLHVjFgk45T6oH4NO1aChCG9AkMJ5VACopaX
# DATA xVeOEMO290do91nrAHI0I6sggGEz4pk0SVTZApIusM4zYsZGvgQe7NZlnc1qxjgsDJqTzFyop0kcLzIeP5zD0zkrOK2Gf8Jq3C5o
# DATA QiLN1yzNbo2Nb4cNscBHuxo4GzyeOLydnBi8He1NStsgWaAYOhr+NCaujd2bXTVNp+uilqlOA4vZniwCZFiRv6/QZV62UMj7kJlw
# DATA Qs/AJkzCJBh7meohQiWCtbIAt2R6CTIO1WdpkPnDNIJ9lBbtFj1QprR0xgFiH7d7uEQFTky2CSJhDNb3Ekwl1FljMQAzst1gX5D1
# DATA E0xSaGdZYDhp4qfCVlQXan1ObjNc34NkOA+Qka2xNBRObJQG2ZtaZIgs9bQspVZIQqD0peNYKL4a1BB18nakUDCFRQF+IGsD3C18
# DATA HVwyY38R/BRQsAtMKp1q1x7rkcKLjAoAA1Bzz2pOe3tYY+UdqHzKehWzU2UGaIDF3waILIyLWx7IDPRpFmGBXyQbWi4GDjQI3Vbk
# DATA UFYQIsqAIPlhTB7EA1DzjreWg2JNiAa3WgqDvgG4hFBhY2BT1MyA4QAyQ/WSV30N5n88RsY+jYB5ZLTGjBpQRUHKKRwo61CMNVwB
# DATA buxVEySD2xpKYZ4gM2yXKsAmy+qsieDwyTieMx2yfQd6qnERcjvYQ2bL8l4DBrAw72GfuLmFPndTYA3ZLGVPCDMYh5Ekbo9EUoKi
# DATA 8djLG5fTOFZOR1LdFzFiGDbreCykM2IozUyJOdcILDJrrcHIoZXabh2eKJM7YRM45GxBnhLyjaZjaJaiTac1BcezsQC1LGYyVztO
# DATA dVvJvPxmJZTyRMbrs+V8hj0v0pQVbnmANq1x46AzVHnkFOUq14mlZAJWgSIQmWxyuyDjnvTMy+6mZGhhVs+RPN8EuCnqftk6elrg
# DATA W+qDNsr8UTImPSpLQ5TjEW9WWU1+KO5OQTv7F+P81mKvdQTCS9DGYYbbaTBhv4g3TqavkWcvhxo1ShfQuv9KL744PeqeEqJD9Nkv
# DATA kgnqHlGwCJSXRAxTMmGZFEZgoYKltLiJ4ykj2bNhsDz2gN3MQS9vjzKsEo07FKTVfOVJnWceel3nsdoEfrBcpACwTI8tr+LIznAe
# DATA D3cfJO42zXM87cTMgomeVbvhfxZkwJFeauMDjcUdsP7Yq+tfUqwgKlGXiBjVY6WyoR8BZUzB4/tS+UIRzRSSgBlcp2yeKM2N6WmB
# DATA 5OdZfghsPokXyq+ixo/foH2ToJYagKaADgzyRy+n42SSYB+un1jxlKJ1JyYomCegq/N6KP8X2kTGViSzVL6T/9QCh2Qfe3qlJ/Zl
# DATA TcnPSAIFBR18yBbJAmwC1rxN5/n5gZiepjdgAl+y83vuyZqgnzdIOBCgHcW4L66DMUvlzKB0eOtaf7C8X4NJiSox2jZ1Qoto/Wy8
# DATA OkBlJoYAJiyGX1iR1nar7TACcTdGjSiQlVChO4LwBv1MEiZCPwKQDIVxFDSioOcGFx9NpiksS5FgmPtiiPIquBY/5YSNNVd3Beth
# DATA vMxgGcZsVwBcxMeVP5SiL8jpgB8mY+a32M74P5EZi2PIolMVpkEP4C3hwlP0n+UNBtyO2qQj1wpyq3nCOpnIBcawJ+YfMSy9bkQZ
# DATA JG2ultop7gCZWzRPpupPlhkKOVwZGxOwIWiBhvFVMB7VZXfTT+xrSNBNy95ABKVO25jmRlMHRFwlQ3JhANppwyhDnr1gHDrzqEc9
# DATA jTgyEwfKycQfnZBPntfrKpmx4IE3Gxj7VlgTlwb0zuQeJvNwOUG9HzV6J7yNFIIauvg8Y4dCibnAvNFb6fsnpCCKk9SNYj9FTwuJ
# DATA kFbTQ8KiqAIgHANvWTC/BfA2GshBMBKG77/ioBEb38e8VZ8janZAPq3vEsDXqD5Cnwe0EQ9TZ9lQdAJxDFEug2YbaTGPGtJoFLMH
# DATA AIa7mqbj9BLFB1iQAYUYDH4stw9sd3+0HIP0HhPFwGQvZV9IezR8QOlqtZTQ+Wr/5ZHFMBZzsPuhzwiMVw73tJv+M0DBZAivtwaD
# DATA Hu4mT/m/ycWqiEMRaYzuIEZR6CABhkQpruagg8O8sYgbuByyzlHWANGAU5VoICwXWQ9A9MMEJEd+EAdjvhrNd90iHJqxX0Vrj9HO
# DATA bBSU1HmYEKkIIy4RikS8KJtRbQU9NL81WQCyUy8Lx0EyoZlQgH4hgorEl2/SFADBjrPdNqnIBmQNHH6Op8hVyWAEVo6qtq3Qki5S
# DATA 521O3DSZM43Bbq0IMmVmGpuFJfPKsQlr12n4Zr9+qZJJdtlhZqSOrGwu20RNSiRyJXMUGBYoOn6acDQNEQfbJFlOylnzNJuBWZ8u
# DATA szHluniWmwp+kRgP0nSMXnhJibnXmfXUex3HM1wt9F7jZuXfmbFopc9Vk1Dhmd566CVRCsm1jrhEYqdjMGmulG5hPH0TqGAyiu4B
# DATA QPAXDMFCDTn6BuhRPrWnBMYlbRww1Ez8YIWPC1qlylPt+rn1MnIKBA5CCRlIUdNUPqP4MUi1lwRVB09tAeyHAv+w+2azFJnd3LgB
# DATA JcmAw0uo2o5i1H+7Npm9UJqc6MCSR1VCb7b3vqCUim6Rd3tpqzoRrdB5SbwryuVl06tiDLGnFQK1qJ0yWpWgVSyBl5HkZxjBteV5
# DATA QY2UVPbnoVgPAVG3luuwlBQJzYIkLxGPDdABu38wtHiNuScRZhR43vBbjUEZYCZMWWYq8B6wJTFTPrcV3Hh9pQKLlUeeIIE+k2wF
# DATA 8wCNHIVUXKy1FVtjDSYW1ljPxDkprZSYP7C1ubZoLX9aMVonMT70BUIbn2P0MBrQfJplcaaCsoGJalkv34AMZm83Bsp5Y9ftXZYT
# DATA 3ZoHeIAoQhkwWyKmuuIHBKktDMS4knwrsiXrsCyXwTwaYwQdtWX0bl/hdkCHOTkC4yhveHAEfprm7Ccbb8rKNArZTXDL3kPLqwJq
# DATA PpgkCRIXy1erQ0mZoiysLAZgmSsLi4/YKRXV/H1L2F0F2T3BEMAM8RzWeTk84a0MizxFXIgfyBE9+VFszzGRO9tBagR/5QgsaTna
# DATA oL0EZKKQ1kxaOXnI2ZmnZbur8zB1MI4VniQqFsUzzOqbLlTg2nUScYIPaNdTDt2QouMkKDmKCXFltwcAbEj+dhWxVE4XVg8mGO1A
# DATA KaD95nU07NAkxTDxdTpeTiQPJFukmHWEz5zwoBLfVrh36q0Fl5dIthhHTRSkBkU0+UXmZC4pMS2Qe8q9yaoUCUbOIgEAHEUnLfRf
# DATA kVRFbxjDZkeUiG/KRNjFOGWTA8NBUzKtypaPIubw/2pGxuMYBktOwTMbDzmMLfFNNNLId9URUE7PloSHoF6IEHwOS1MqAV1XRokr
# DATA V8stZjWekVsZ8FhEfHel+LICbBPYhkA365jhRtys1F+VGyyvgjAtTWMjDoHFiCDc1WPlHNwkysE4AZlBehUF165uM9JVWZovvKrx
# DATA GFtPS+iyVpckn2Ca6Iw5r9z5lrxhvSLwo+WcvVqqZ+7MC4EvpROO3BN9krdUpdMRl+GMTxbE/2ZzDLybOVrSU9bN6j7xcNbBQHqC
# DATA kMf9gImGt3EwZ8ep1STzLB+QUu9mLG+IkMF4J0xYah87d9ixQOCD0MeQCkYOxNhTcleErUp7szAjsUPKO/WMUnuft5Rlsr0InHzA
# DATA UIh2s9LlVy9fb48R6z96vesqDkm6M8jdScqRdvHSwDbK0qkkcnBwWY2FdowdOUgyz3iatFJKFINZtiaVThTzVdSMym4hjTBA/U8U
# DATA f9aphEYtzuhac/bySH6EtTAunSFUdpZiGWBKq1I5t2QMZsplwy7YNAyDjPQlNvswPI0xATTe8TfSkjzlrbXStKNykFnm6c2gbTVP
# DATA ng6VqtYbssayYuMOxdahLcnrIGjm+AZ5vUGjAPRXL9Hyp63ClME4r7GCx9gy/l43QbJ8QcVWYd9/cKsSVMyPPDCtsDdaztnHxivN
# DATA LlqtwYgK7ls25IP0lLMmLbRQMgUHawkCCt3NStheVqDH+koy8SQnjrenzsAUMq6yZ4X3M/EoRLHxhtzWPM5vZeaU2aiWJCfLW2zJ
# DATA QzZp0QBJpl4IjNLypoLMB/1LC3ZrZllAPd6oRNtRwoE1b8UGOHYU+huTiQsKbUapIuWv1oXWEULlCrRPxti2nJuJDqxcsXQT0c2Q
# DATA QjkOmzl2GWoe8cpdsCT/2SyO5+uLdB3/ciKUTn1T2KSzAMmUrWsOjsWUYsF4KokNl8XLXF/ZHJOrmTOOiKHLckjsVicc0y4QB4dY
# DATA qNY2j+QUAerixPeBSCy3nAUWauTotrddA4nEJHCK2qdQvmmQ5J0gNPAuvQ2HOqAbufGFAhPTiTjooEYrB2XbGgFiSUzKmsuWE1bm
# DATA qYkyKHSmj7fAM180Z1gKMknR9olhz9hJI5htYss81RjkXDABaVj3UiRWeA4WbKSCOZmRUiqCqgO/JDjH3Js5A0E+WjTAYZNj9h8m
# DATA zKEyDu+hRplMZV9xsqCaFrOS/GTrXpQuh4vRcsz5+cYXDwuTjq8Zy6PgmlPsSSMIiDk+z+UQae1BixXKVrKSjNC8qPtrDqKcTGJv
# DATA cTsjfS3lDDIgLp1KA8QZjgPe/Ap23zXyVRR1KWf44vzgPk+CNkZAZ95M0kmuqQdG8FJByUsUv0HnNkknIuYZe8gBcDrMIidfEDDM
# DATA stEqXSnac5CrxbL6IHMct98ioMwbz8hyFMbREjVaRhV6WPUADO5ySl2TDMdfYDxJ1SPPPGkBSGPk9mNnUyzJe9YpHpqL563tc+4K
# DATA m6H7xJvos0qRsTeYlR83gUmlUVZHygjjCN3ldcwBuErnkqHtv45vGbnM6hLTt2KthGBJniFTnXNmiqcfshIfgspHcwBE7uOVHK2h
# DATA Q2XZav0rdsBDb4uXLTFVL84LEwm+gY2+RFawnBIHFdXUObnBDMtTHBJPtKWcugfLhcEHZgLsiuF5cXoKhfqGMRnTbpQE6WaIqR54
# DATA UAtWb3/kBJamBSZpOy4VsxdrCwfjQJedlzKSw3hsgtm4NdkxljYehku0ljJPh/VY9AVqKGsXSu7EyPYtYpeGLj1nLTG5Q/KJLbmm
# DATA VTTJMJrFiyUeclV6pcdWKyVtVEsdhS6EGamE8A202J9Jou0KjY/n7XqDFVLJQTeMbbvTk9Noq3YYHnhdLtTRMuMD1t4U8pt4CZ7Y
# DATA ZaGGaz1NOSRq6Xbw9oIOqnKwBJW4W3tn5ShSDkmx9uxgnFLXdMKV7aL0iOqkQ5Ybx0cvapK6Y0NvWTyrJl7MUAu8XBdqh9ndKcMa
# DATA NUNKwlZRFSLn5QxdspwlIHER2q9my2gszK2J6BODQlV1ISSvgBxNy8lDnaKI0OZL4CkNXxT4KCanxM1VPC0EaJBJxeORTilQQb4I
# DATA +VjMSUEkp8zxOEtLUwMBLNdJOkZ08OSWY05ZQ2a9SEPM7huJGDZZZUE4T7PM7oiSFe7ZB8wRVq6y0nrJ6WXHAks3Dp/CoZe1j0Id
# DATA qfPUMX3AG51VluiCn8uXXZ0s6+VTx8TupNGV9QfsmXghqoCgjdwgwIAmkGNEEcspBhcoEI1OQEkFEOsJcNVv+DsmrnEas8NyzfrN
# DATA hArw0NM8ttNPkLolT7jgPtQRl+GtyknhEwR8pI1y7aYxH3CZx0rYmcBUwysHQk6OSexGojQqhYCjSCqAQKojcAHOnuCjXJgrxfY2
# DATA qMp8dMRO0radSk5egqcEKYds2M9WON+DeV1kSAelsHvsVVbZ2Xb2qI5msvsNn8jeI/XdRGY8xchTdT6X++agTwkWVEWAS1REOGnf
# DATA K6RKYAIZCx417fIZrEgNYVdSWZIITiKQA+p88ALY5iSVxJHyQVSMN1jIcRxkb+SiwSA3I80jh391BY0I6pRfy+SrSiQmvREw4D00
# DATA 2sByQmucLY4bNcFchnOjZpLkyEnirQAfOYQww7rEV8XDQTaSG+1xM88oDKdKE5DHtTQLwoxG2UsLXEI6e6FSv1TJixTPDSluaxM3
# DATA HzKRJDDM6QA4S8DTa0iZ8aIqGxFkILqiY76UbEYLp/qu3csk3HQdesSBhWeSlEOWo0pEwJgRxpHoUEiilAbtV1IpvGXh/sxvdYl5
# DATA tnr5sZ+iPomO/mN9jJJMk/m1FlTmoIrlAubwlU77AAuN0APUrl37mVb4Tb7dXPkAC/FKT+KVKqLJaOYQF+oWARvSyYIhDmu4xXWG
# DATA F9CDtqkcCQsrdplMtdFqKBM6MSdH+VmZCUM2m4Z/iOdH56+JX3oWNm7oCFpmefm0U4UBCHQJEwY/qsECyGLKWTR2UpD4w4VV/giq
# DATA /xJM+AMHv9O5hXFtaysgeYC4hglyY0YaBjCQiHIZY3MwSXA6nKEnZgS56ydAQ/iUR66bpmweij5HuMh4vJFNQRgUnkydVDEDOWUH
# DATA 2KAHC88g+NbNbkAemznT86vqVGhuqYAn1ngncUUa8hjgUYLlRMQugWFp2zk1EjUGyuczbUTqcRJMaZ/6UCwoNinlX3ssnEonLFnt
# DATA zJ9yqVj5DAuStOhIAI0MOdKaOMQ9ncpISgnOWPYU2voq4qKzRo1rW4lEN40tojw2MVGUTE44RZxtlEC2eVm6jSVWV2ZuBWzaKRUR
# DATA dMbiRAyrFfnIqI/pjBRqFIX6Txo+T3foWx2SPlBWhICPYjj5vLbCZsntMpFgyNCduRWqtk99WtWq3Hg1pWyVQI12FmVfZ0vYYteS
# DATA sLIKfuNPIGBZNU1L3C6rdHmarUcqNcl0nU6mU7Lsozd1SqEABBD+xQFQIFu3tgFvBnmdDD0hJozWhURPXiHo4Ci3opXvFBKQrL2T
# DATA 5ndTXSlBkmotIVVzMNRK9lF6ki6NgRxuoVRmo7Y/9dhaR/K0Iw0yWbH4QRQAtJsNMieSKfsNTBYEnZvSZxxMfaDcmslxYxofxVoG
# DATA qq+moGJqG9qvqFDCPIAxWScd2BjXo3kyGldLu04TsQgpL8w9D7QQ8GO7vJJdwkPtdDvGTyxkYdUZKR7didkPgu6nAJ7Nrhx21UIH
# DATA xRdWShSp2pjRx2XAyEguVekWorfOPV2qjeOalis5r7D55MchLwAbqjVPK40cpBXPLTm9wLAYl+p9zhkgsNlHydRFoXsQxZxXRXoN
# DATA +Ih73eQYSeeedI6Fi2hb48YZSayQ2xp0ABOi4gSWTkKeXyxTxodae00/Ii1ltJB1oBMEQp4vwApNCefOkZlHodCzUGjNqDAh9QbN
# DATA I4kzaybewzORik4JawOjZI75H8kk1oaDEWjCYaDrlfSiznyyhlkzNpeXB9ekyodLCfmZXjV2N2zsepIvAeDMtInLQKH7zfAFfFbY
# DATA Xa6zRTvezH5EfOnthc5ZqROBGhNZUBoRKg1CD0DTxLkU9zHLWRsa6ot8ZnrsSFIZFvZCW+tft45o+X8BuhJZkKmuW4GVg5xyhSry
# DATA bzRAJxcX9RfPGzTIOzejYzaY1yiqpgT2vuCzV06Kv8odtMMWQcglHHJnokAwctqHAhItAzyNZieJWGf0dqYhcMuAE5J1/Y5iyh15
# DATA 2kkdlvhAoEJPAJPKjn8gEO1ZYAk8WESIWLumDGXcBxpH1vFiVCYoiumUwbHTbJE/8150E23L5AZnT+cOC8ZyTpgtPi4AY+16YeJy
# DATA qqxkEdzaXegw0zVf+IgcI7lwDJKJTfQIEVMGB4Udz+VvKNkVteIdJe2kgSjOz9IboGUsGApEplJL4BUqkaT5zYpzQW60w5Gnijtl
# DATA lipbtBG10VCXo6J1rR+wL1hWhAuP0JjZkkMEpGs5SHX3AbqEpYgKhgzUER0+O5gQxoa37mkcS180Va52pv4a+tjQPDJRmTXW7O04
# DATA jY4E8Sh8mJDLLtlloVjdMpFV3ChjsrFizjcFY1C1ofwuVjSKfUzi+SXTjF1zirjaqo3KWdGcwavyoKZ+cXaS0s2hG0I0CAp7rsh6
# DATA rQW2GQfnfGBqqm6A2TK4OQ0XV7n0HAPh8PdtBQ+xxRGd9GPHCQUewVoA1hyxIbAcRx55yox6haHKJF1S6j1rWKAqj5cIl5ymy58V
# DATA WBk+s6egiXUFTKjAePnnlMS+yFUblcNpWrzHoxEmOOWUZLGnkeOUGEqZiobJcTgdj8wdGEchT6eyV6nNTsECMf08e3yzW7Ee8Dy9
# DATA DcYSv0qt9DQ+a2Rg8R48uG70Cj1jrIGAuxtTupha3QRaCves83E9Xn3K3qTvFIzBg49LdINgUOtSmeqepZZLY8OoIxOhqLM0ApbC
# DATA WSx1kylIVY+DMW9ExMxce67s0mQ4jklDorMTrVbDf0ljZ6ro2ZQ9hOl8TSXB5BRE3E3a20p58GUHYVzBbJVGc6qXqMcwEh26YmHj
# DATA yU5bZqYynkn+VwkDAibsQxtqXf5NTk047UxpFhvhEjtCvub87IGwiSOrOsTYdi7rjusmfWiMcSwsWClqDawLik5W6tWvdSUfsHwb
# DATA BeqstSblGlS3Kaq2+riyV0wqHuXJghx/fIZXglV5lNQ99LqI+qcixTzVlSBROIjKUOVUI7Xryw6dlozNe9mz3aY0IVNcpC7LmI7X
# DATA TNkxk+agnKSeLFGmTmXTASsqvoNIY5dcRk10KqnjDqAggCMz9/gQooHZUroC8lzoY/FYdW8+jrC+k+Y261zBxTGsLYbvkuAKCkSF
# DATA wuNSC5QfhSspG5wzwml389Y2RUi4WsI9agiPLtNeRRboplKnFDFHmlkH1YlWIop8S2vuFJk9TG+VC8SDprH4njgUnizYtyZnqDBQ
# DATA n4qhwgVOKROISjyQFUuhzKoufDZVPRc0X6qVbt7h8a7jacCHD6lM+VI89tzCrnxYQyaT+mu0ymuSup1zjHCiAWsUujyj1AfnTO8V
# DATA sy3MSxGGfdSa+i1mG+XUVSzsATDTebcx69vTAqB8ImtleqitIqjSBW7aLrnzPV0hm2pDY+6iOrkbPXgER+eJB54p2asHyR0P0IKZ
# DATA Iv5ucV92JHgLHeJEx6eVfqoOQ62YK8wBPYqpSUw2yaIYpLtkIyPGOpVsj1BqiKDIKvNNpztccmBjOMlsX4uuoFXd0CPUbV7kPYIX
# DATA FcP6FNKPhE5oS4xtE0nbPya1Hqvu/ThPLKp8nva/SHREl4uRyqIoEpSpnyMtXypzWEnDXsF1LQU3WedSnhUGjA/JlZ0j9Nw3We5o
# DATA 49ROvUjw6CIIGE6iZk1FBS496cCcMRP/CuquTA7jJL6OTVIE7TksQD3PlgEnRrGaDJOcxk6JThSqYze1DQNQvMzM16zT6rYpTJYa
# DATA ZnEulW0FLcTmrReMZDpqTdG/Mh5E6oCdnxtnYqqWlXTRapkudqPybTVsSlR4OlCBc1U152zLqGA7T0tohBLwGXyUBo6LmglZnDtY
# DATA LMqcBXGHYHWPHN0UT9bH70lF3cmjBQZaw7oY84SESTq/pROgZYXaOPrGJedgblYmD2dm13UdkixvrrAunZkSU6YiAGsExrDJpQpp
# DATA ncWkA7kpoautDqvSkSnxmjeIxWNDKqsxelEkGeLUoT0rqVEifJ7EkIaoN0oipznyR/4wde8CA2gSQEgAzoLbCeUcpSZcICM4dROk
# DATA ZIryoUqpultOjBeWkqsUZ4+X75t1sroqoq3ZtHGuMhdR/rjC3lDO1Tod97HJJ8/sqUJmkSe4p9YcdqYTWSWVpsp5bEksN0CIdZ5m
# DATA qjZwjQUHBhkADjr+x4mW06hsaL1BJc88E6VDHUfOFD+kmGvJ9pVACcIWk0cg4qoEQqCGqXn6kKWLE6xrL3RbN3719qb/IpjDarWb
# DATA zT5n+1zp0qaWc0+fk6DCZvOljt2J8Wwlz5A5jGmICdUHFGPS3HQx0i4Zp5q1pI8AX9OK8TB28xe1Y92OX6ppUqmlVrvhH6b+yRK0
# DATA C2oIa31ElcUq/nO+5oO1tlzdOXZGRFIxy68qe5DKqi2pYgmHKiyd0QBaU9lkmMIQJaFOiVdDlAXTblWlNUAiClkcV/uAVr+rwwjo
# DATA 8bFZjCvYs1QO8KsDXFkyWY4XwTTmQjmcMVeoFOU4AFQ5D3UuC30SNHXzmoiVgufddvQIgMDdAyrYkXcKKW6IqCVHnYlyq/NrFEUn
# DATA DRcseCz7oSw3Unz0QUat51i7Fd4C1jKxRL2XS4iU8yFyNRP7/DTahilpfalzeYKDJW1yUyhhNMftyzmSKmPMPbRlauy0Nhp4x1cK
# DATA 8zsUHXvfVBp/irnWRutcfY3Kt83RE7ybNERPI4Woo3BihNMYrKrhbN3qm3Q8XU7Dqn4/pwmOzVnUYrF0yv6jIWUkT5/JJFvNKr9e
# DATA oxMd9JAv8rLiN6uKaWoBpubByp3ydDvXjpQeM334mLSxoEjd04Ws9SH4AGSULt8lp0oDXdRCn+KW64ukUEspMMyI7Tq2q8+9S/TV
# DATA PtiuL97wrIs3VlyRohKKrOuIIkfz5owP5XHQvoZvS5Da0MkXpJm+FmmJZUoKMTKlKTn3cEgec+k9I6tu+OEzhmw2eKYoiimDa1e/
# DATA yN1kIUemynPUKfvDPr/hlP+gnDB9rrJYsEUlXpu56kMXVLRAF28hDZ3O/dq5U2pPPQIFyJM6yJNgheDlL52LrhyHG84V5SmQmxQ6
# DATA eA6WXCRnxQJTdm0ufcllXdbNNuLHe8zdS8zOMTaIKIO/VNMRUGB35xEC0H8gVQqxcNQsmSf6OLakr5pLihCzCCxnleILER4bwmus
# DATA PLmhhYYAmgVNYyI6G8i3+VSHLBWFAXq4DCzppkgXS5g/kodqMV1iNUWdLujpcwSS/quMDZ0vzi+4R/bKEeblELYmux8PvBh/OmtN
# DATA onotzH4jaDh7ntiT5UNccWWQuHRUMp4C1NOAzlVlOgcC37lwaZGnIc/QUDGpUluGjK5b624lHl4ZFA+Sk8lADK9SFQJTfZGbU4Pp
# DATA lYFpkTrrkjaYhcUE2nlzy/fxwZNI3XU3WmKxJi9/l9zDewF7kmMbdV1M5c1tJRPXnZtA6IbrDcrsNCIrEqTULMYL9a7eUB4mo74c
# DATA 0NIqBV/PBBF7Kf45O+eWakJJ9rZnn/mwSrWDQLXfsNTTnJKOp9QlIT4tyZkifVTuplPSnyalLpokEged2SFPZH/dhj4cwCT1lRwP
# DATA QKb3xd7xnr9/4h8e+V/tHB/vHJ5+7T8/Ovbhgf/y+Ojz450Xdf/0iL7v/eR07/DUf7l3/GL/9HTvmf/Z197Oy5cH+7s7nx3s+Qc7
# DATA X+G9UD/Z3Xt56n/1xd6hf4Tdf7V/suefnO7gC/uH/lfH+6f7h59Th7tHL78+3v/8i1Pvi6ODZ3vHdP3WExidXvRf7hyf7u+dIBxf
# DATA 7j/bs2Hy13ZOAOw1/6v90y+OXp1q4L2j59DJ1/6P9w+f1f29fepo7ycvj/dOTgAA6Hv/BUC8Bw/3D3cPXj0DWOr+Z9DD4dGpf7AP
# DATA M4Nmp0d1RI1qq3pHYKD/F3vHu1/A153P9g/2AV94Z9jz/dNDGIJwt8OQ77462Dn2Xr46fnl0sofCFFEInQDCj/dPfuzDDASxf/pq
# DATA R3cE2IU+Xuwc7u7hWNacPVgmnK7/9dErlBYw74NnDlIQUXv+s73ne7un+1/u1bElDHPy6sWe4PvkFDr1dg4O/MO9XYB35/hr/2Tv
# DATA +Mv9XcLD8d7Lnf1jxNLu0fEx9nJ0iCTUa/DRAx1QO1D57sguDpF69r5E2nh1eIBYON7701cwT6QQ36UQ7Hvn8+M9QrJFD95X+wAU
# DATA rpwmCp+Jok6vwANDFF8DeR35L46e7T/HJRGi2T06/HLv6xPPxgjg2JDrzmdHiJTPAJB9ggcgQAzhmj3bebHz+d6JRRU4pieXHtf9
# DATA k5d7u/v4AZ4DLcLiHzCaDk9grris8IN04u/A+mIPSJi8ht4r2ARIfIeKaGBs/M0GtmrGLhKkf3B0gtTnPds53fEJYvj72R62Pt47
# DATA BETR/trZ3X11DHsNW+AbAM3JK9h9+4e8Gjhf2t77x888tcGIZp/v7B+8Os4THY58BCjELon4rJXgFie1uoeL7+8/h6F2v5Bl851t
# DATA /LX/BSzFZ3vQbOfZl/u0FWUcAHJfcAKzox4Ej0h5/QYbkHj5h6a+k8IRJSO1IofV6ZNQ2GzskLA5sqELt3CetjghhrFoP+MUC1rw
# DATA 4SWuqiy58cJ5+YAcJ5h7qBzGN2wFLcncI+OGtWPpKbhRh4ewTuk45TO/eLjpDd0GkXnoNx1m6RirJFDRaFY+UOVOrpOxBXuJX84x
# DATA e1UysnMmzBxGcRFhjrVnuUJkOiUCqzqAmHcL2wL50XKW3qD4BV9LtUMY4My/U3Xq4GuUYoegjkr/mQ4/ytVEcnPkzL6DgStp041T
# DATA El4TIC/p0GoGojiV4N0yyx0SrktYLVtwMSnM8LyicIzOFJaQarLw3CtpWcmJ1b3kfDGGde2ydfu0Dk5m5izCqaQS1jHjPhBfstFL
# DATA 1ak4rder1NF9MomyYIQTQ3j12xN9sehCjuBQxpl1+oIvncF4parBPr71SJkSZ7hV/NGtt0w9URfZFTmDSKlWRfTIxlkLzdWVYzZi
# DATA 8crDWUq+DXZSqYJHo6UuaouzGaG2CTj5ISKS3lXl8qy5VzI6SSbdDudJPMLAW6BrR0lspfGj3EXzP8Tifj/y/R/S66k6hfkjNPGS
# DATA THVPcNgLvKVvmXaWNVn4zq3MXrIoDz4/RtMNsscr4nVlkhQMfpNvM/eq7lHhWtFCaRTnbaanb9q6wkCUOqSlzE7YPrBybK4rRQv5
# DATA v1K2ntr3E3M/yklu2M3Iy+tLgMtV6pJv1KWTOH6c8SN32NO96WjqqqxAm3J1erubaPlg355T/81gkY05oGjMion9H14tFrNs68mT
# DATA m5ubxuV02Ujnl09UJtCTH9ERvowMAacCDdZ6Ye5IQRK+lpwK9qNLeJ5OsaQXXnASzDCpCeam8zOseoxhYC5aZEj5tuN73JSevtPx
# DATA 1iCKS3m7180nCyUdWYbo0jF8qzdnZ6qK9+Ve8LlNedBHPFShDqZyvGPG3OvErmpVoTjw19RVXuQy43NycRBlGgaOMQITv449HQWL
# DATA dII4X8HDBeVvM8sbLuU9pcAc3fSkTTmSvKRgqJ0wjBcLyXoy53XVBUxPiQb08YMNZVjqAGu+yNzXOaQjGglTMSAuvcXMEvFkm5sS
# DATA 1P1+8bxGWXVo+8HW5OvXKAKJ1aC4GprihkYXWjPpFNbV7taNIM91boNLn0j0zvWSrMngD2Jx6n1EN0ADJrwHd8P3/vDvf5J/YIPs
# DATA 7+41JtHvcYwm/Ot1OvQX/uX/tjobLfVZfu+3O/3v+c3vAgFLVK5gyH+n6/99f2fhXJ6uj2J53nE8mQYYC5IT2nzUmYuIsjt0nC4W
# DATA wHsxm3saj+UcWIRymrLdyAdOvdyQdjmNpMYV8ZL1jUZzHcOYT81ZF6Ul86W5VHKCVRi5skNutmxQ4OIncxZXr3XlLBRVy5mkqr2A
# DATA IdqNpvb2ySk17J/fh7FRNQVlcEGXAZk+0pspWOa7e4eoqHwGChvmYKfj8Ph0V6nfhBJV5j68NSX5FNAcRAOYTU7LV6fPXx48lSAI
# DATA ZUWC5AfEPZmqOzAv5+JKPsUklHVOQtGjoNlGN0moq6noLh/EtFo0kD2v1PwZ0C1fMetL0ByWwwYg8clcrcmTYRC+hs7r97eChcSE
# DATA 3oeaTamwaEmTn5wenDzB5VpHdEgsBs/30K2Y5NzFEvxMNnLo5t6R7HfX6d3qZqPZaNYUqhWBNcC+ygx90aLu7lnlFxySYxqI0XT5
# DATA d7L/8V5KTKBqhD/N/m34f7vZ7fdd/t9qttvdP/D/7+Lfk4/94yWVBFTFzcGq5BQKYk1g71Et2SO+gFLX/7gKwMTNsOgv+q5CPN5F
# DATA BwyAtX78xKugX4bPZVWeUkLywh9l/rbSk6sVZBVbo6xSU4/D+e0MtM98E/7ZNHvrv5wn2STYHXN9Fv7m39kvPgFT+QmoscSPLsCq
# DATA x8J5T/54Rk2fhPSm6TEawrvVas3f/pH/1vPhHyb38if8x63khnRoekiRuyoP/GmDe5Ww86cN7v3TBpg3yaJaaVRqZ81z/9NP/WbN
# DATA /9G23/c/tbrGf0EUzMDy2CI3WPWRc5CX1meXlVqDIXl5Wau6PQvw4jo8WWDa2halCINN0Iin1w30MH+2c7J38er4AItjvNny2/V7
# DATA +jgFSyNdLl7gpX3Zlt9qXsB2BUMDxGPu0QY/cvq6q8PqgVkTTwKeLYxaXQVOrZHFaPW9DNAAa4ABVa3wu5UaorPC7r6Kf1czo9z5
# DATA W8T+6Sb2p/pncWhOyQ1piKcqa1rjlndgZy9AyTBIRLP6hl7bm8/TebXyTJilnMobqxK5WI0Br2WkrXPr2/OoqN69u1oVaY4KJO9e
# DATA xeFr6lTylTMewn975z15wsqJElkcAI/8kz89MJX5wLinAhMB55LSURDKceZKObq2CXSmQqystsBL6Rz0pyMquEcOTDDnsZZxghfh
# DATA UGln3tskEE19+afYF56OifD+Wl+u1PIniagsnGnFadBgl8vVNrpQSkN2mxnmhXoTNxUjvdJutnvNQavVbm4A+VzE8+AiGKNdf6Fz
# DATA Ki+olHxly1ongYWQmi0nW36lNWhuRMFwsx2MNkbtVq+90W52Nja7/WZ/o9tsb/ZG/X6rtRlu9sLh5nAj2mzFzbA96AaDKIib/WHF
# DATA 0JQ6Oat6B+I+c8i60gmjfnsUjeJ+FHeb8HrQjQZxLwyDVnuzHW62e5ujMOgNg/6g39kMm0OAqLvRjAf9jTDqRv2Ku00q4Sjodvth
# DATA bzgcjOJONAoHg3YUbET9zVarNWr1g9Yg6rWi0QZOpj3a3Njo9tswm81RO2gHQdfq75w/3tW9O8XuMr61fRuPJixjZHp/cnJ02MiI
# DATA PQD1Vun3ul+9qPvXxBQXt7MYy2b429vbfmWIZLmoAB+7bixS5irAPLegsRoC6ccegHl4IyTv/RfwELbyVdDu9oB5cb3XKkPFY9dq
# DATA jSi5jDPY8VfxG9xAqjyzuncvjg5i0AIzBessWOCAZ+d1FUAHirqrCYkkI58b+n/0R3oyDBtOiKvpVvDhRztz0FEbSUZ/BRp6IB1Q
# DATA SYtpiD0AL5Bnny3RXwRv8Qc1CYdAEaizHKIR6to5gHpFKBE4aoZvoUenyijF4qWYFkxtGliSWw9TipMzaALYOGs0GjhM3efvDIhm
# DATA ePE4ix8FHI/Frwk35deeenfW6oxBNVBYM7h3UP4RopyHqfh/+Zf+R/RzgyIc2Veg6lcrb2Dbt7YqMDUZiprw4IyN4S2Wz9n2BfNo
# DATA LlSlHzSEqj0wAyrIqHsdhU+Dxu0cPU6CUNNj3RGPOy9fXpzs7R7vnWo6JeDWoRucwPp1q6Jp1RknTGbo2M8N9Szm35PraiWIs3UY
# DATA cf0ynFRodeo8qwZYNgFRHwjWVrumuqUXQSYudsBqOQ0uq7nWrXbdb2/W3DUS/GD6V7ConkknMpVcB/hyXY1DxYqqtfOa2eKV5WK0
# DATA idi884Lsdhrqmul+Ng1m2VW6qCpWqRafcUE7G1cLLDeM6AwbP/iLZTy/PQ5uXk0x7FVdO9k72Ns95ZYXFNR5fnz0wvZUXrDsb0hn
# DATA X1FWC7fnJ9tKIVhzFoKLJG6TED8BHYLfb0yCWXVBvK1hBlXIs7bdDO8yB9o9O6sE0SSZwlIRBVzwN9xhFW2UXsDqYA5dpluVPDo/
# DATA txkDbg8CsQHbrIqjgbZIXCX3a+u8VrP0EaM/VCsA6WgslxhjDDu8FZQb1cPgAx0GRt7iP3Kzg0yrJBHCDQs5X1wsl/wNHyIk+Hkx
# DATA T38aTC9USWX86RpDz7oxfNQPz40MIlThAGWdqhcukM3gD/N0HNtv4+ySywvYllQuDhTHJZ5RLmJWnvCMbRKwJIL9czIdYiQOtpJN
# DATA H0USOAuDKcZp6I6QJB5H2bnFiWM81wxMl/Dq8Hx+WxZk29e9sNBh+gEhapMTCFH+WvE/MS88zXWp5LehEN0UNGNroC2rCcOBzwUi
# DATA RtdThxI/oq5hEvQtBzHRSWUVEVJiHNZO5FZPdebwUyE/A785HXMPS6gISwjxosbp/TyB25QyhR+0KFvB7PHtH7T9o2PMXvkMw5QR
# DATA 8rmLWZpR+h4RJHOROr9TyyNfjbWt9cJPG4ZCzj/VwIBoY2rBT3rKxHhC0oka1tRqwHDx2jB+9BFsFWLR0UWwQJhYetC384YqUlAN
# DATA azV3+WToBqbzS09mYPoxwB8De2RaW+jpoXXVSoZgAO0Lh0oLmEoiXF93/OLMhbaQMyBx8ifcB/An32NGQdMY+0W9Rm3ZM6xXCN9l
# DATA +ue18/yLMLF75c9/EGL7wVs1hFmnylrlk/AT+G+t8dMUtJtKvVK7Y1Jc+8FbIpK7tf9QmL2YUMh0FNv47HY/srhQjs0g8oGtIKi1
# DATA nIegZDPmuGIl/4re0a5CC703+NVPG8L/YDTUwswT/aABVt8lKIErKEPGpmo+01Sx08zWX0umKc1kqvkhy6ahpyKNQGBfIsgW/yYO
# DATA Zz1+kJoxyLvkCHWsQYIXy4Cn8a2xgihyxiq+ceet/mahQjYSahdlstWRpjVrg1OKVnpTw/+c8U+op7Pybf2Wg4wp8ky0OWyXROdG
# DATA wy9SPnV1Xst1Y2i5rCuRiqiQ7ynJWOj4LCzxMbn0XaI4oVLEIFETlF7oS0OXT94CEsidQZyJ3OUtM8PBcYcKJ6lrJydPesua/J3L
# DATA ekuFQc1RI0jFZ1uhTIFQPVjvN3j4Whk/kNVEq45MKu64bP8IsVHeGvIfvR62yCnfduL5HEfPWZIZoWdDyUiBmSMwiIDzp6s3se5M
# DATA G3d4Lrf8BWmQQ5TpgWVK9YwNXLL/zslhYSxNi1o1dPAffOO8bOeW/EYbj7H3MEcUGYlBFY3yvKSEz5Ut/km6FcHiV/Kb7S5HsXfl
# DATA BnjOHsMQbdU2wJVNG8wvr8/avH8A2hjMhsurRaWotU5s19yDOppuTRIdbEjxlOG+mVIm3AWW/OBKVhcYcITvIkIv2KF9YUZcqxSF
# DATA qXFNopOnVH4meBUhlqfSHZVtG2zVcAGpGVXVKxI/6yjUe8Od59NC5x89+fOzYP1nO+t/1lwfXJx/8oMnDUxWJQOPpSx1YyFlFSXh
# DATA 4UXMsFpY/tW8bDIjjmC487e9zp0akIZRq1BbPQjf2GI8uKFxoAJ1EthlOBFvmwlRSFDCoP6Jeh9p3fzeyP5iXCnrUflzRlkjfgOL
# DATA nZ0AQbMLCng8/Iple56DtmH9njdgLJtrBF1Rl58W3BfQE9U0rz75Zv7N9MklbLpvCqhVLFMcvqo3AOWMPtRhCPyf1Zl0NcfOzlnU
# DATA cQmsR/o/pXXO84mzPDsvWXcNmzEH8ou+ShJgJZ6pEdUgSI5uptUyt3ydSQCmXfb0DB+ely6DBpPHQsovAZgeNnK+e94n/Kjgef+Q
# DATA ybrxG5vul1MGy74xQpOoIX3/k9I+yUP/1Ed8oDHk7BgHKiT9pzpM4jasanSctc5xxhVSpUU9LYiBohpJCp1elMZsCTRVsl/vSjQe
# DATA ZufaZ5ezIa1OlbBT0iNbROly0cDC+MD7v0TeQYerLe5cZCUZT9jq1gg7xJC7+cqH0lE3LbLoXq84Mi+LK3ulsFPTdWRd6WgSiMhj
# DATA KQfsQ+NxILBEsuo6rNscdpkF8yyu5jlcE71kxK8s5ORA0s7Wh9D3Uqsl5Jypy4We5HLCNHEMIPJV0WRLUmqM0rp1MkBh6ry3cqJE
# DATA X2XHfmJWRBoUVq3GFN9EXZNQkY7jBv0kD6zIihUc/dQ3q08kJaFWpip6szHBDNfLGJ0GK9pKWFZHVI1fv26RLNPorTo2rH2q4jLG
# DATA Ei1WmgNWo8GyNA10dumgwZtksYupXNt+6ylokw0p+i/ZBahDYcYux9OruLj/9vk/MSYkY+z4YhzcItnMbr/b/J9Ou9vq5vJ/2q3m
# DATA xh/yf76T/M+Pniyz+ZNhMn0ST6/92e3iKp1ueGtray/4Rjqfy9EaOuGT+Jll0JBCqA6KkFGD++ZZGr7G2kmwJxvQnafKiM4viemp
# DATA 75jMrj6PphPkFerrTzO8RZs/pxmXNMGxxslQFSV9CV9Vk7nuM7vN1EesvKA+o3PR8+AhxURBmwB+uEBmC1ywij1VLy6QB15coJ5I
# DATA V2sD+wJoUTOr6WHwzo+JVFix8xCNEePruU0mAWZNUuJqFl8gc/I8L4qxju5sFkcqgg1WLeZS3dS2lNWWZIolqjYApTy2rEAEHd8D
# DATA dsiBXxDbVfwReqzVts6xKxXs9tXvdLWoFXfFtdMvkc4OoovYPLVaDdIYeGYRpjOZG+pD1tT4inS00xKJ6Z6v7hkrUhV7fguya8u/
# DATA p3vysjhjNPBbVq05tjNPixdCrQ3SRFZlj2RhQXQQCcm1EcXxDD9I65qOGak70BJlnkviEv+MgcG3IBVodADJTE8anFVgDxIJVtAR
# DATA JfMseWhPG9BnnlABEQGCFvDs3LGWr9G1FVutGED+GeE7O7fAKlkdaijLQ6KSf+FuMNIPlMNpItOoslVQWrn1WYWzkexZ5p9YU3Rm
# DATA QLo5wF8VJzhFW7MYRPMiq+Rg/75/IrigG+yxypecOeRki4wLAmNGETGW7KlkVkdxOA7mVhmHYTxObxoFV67KCnGwyV6QAiLvJ3XC
# DATA ZUWvIT3aKrVAeJtX8lTi/JxH3ojKS6fL2WMw50zMImPqYBUF/2vM7tvOzBC1vekMTZdD/BBhV6IYl5QBtog8whz1+UU6W0jf7kQU
# DATA HdvNzs9UZyUEv6JhfqKO109YF+jdIJpAaVXzSshLK2KnCp2RDMbOKjNa7vV10Ef5w18skxgMIslUrSlWTBl8UVZk6uc2GCiaG+M0
# DATA iJBjlowGeMWjCTDSx9AZCE8GWG/DqMpeW8knJruEcwUxqIV7c/swncYyrZEUw6eWciJeXjNwjgPYpDx9ecjrtUvELmRAvxxQywqJ
# DATA wbd3NkG4IPBxGGrML8JUGzzJhkiNhjRlrue+vpV3KpGX0VhryHDQofm4ERp4UhD0qosomeMCVmrFKIr/8SP7kvghBw+pM5WwXC/v
# DATA 92yCRY+5Xz6wya/J0dwlFTvPY/4F/i5C5fzcxnMwlew6pZWwT2+VWsJPRS9x2BMhMbcDhURP54Js+f4crDYl89GUvlBSuYpaWV3f
# DATA asqJzNutzab0G4FpTgeFtrmO1ySFPYKqbxVhkvbU8uaKzuTnG/1Qd2FxH2enMgSr9ihsIgLO3atEVFQzFPWSD92QxP4AhrySAD+j
# DATA BikdE1Xjdx6fj82Mx9VQKAErDdg763g5nZIHi63oFa2+iIPx4sr+BZsscUeieDqky30qV9TqVlY8JPoSqErXWx7myexbAEEpCVM1
# DATA /kPDD+dx8NrkjOPiZ2NQEKttYdwBloX9EilW3CW7O4dHh/u7OwcXBztfH706vTg8Or043tt59nVFMUo58HyxnGLRrOo8TRd1c/zN
# DATA 5psWiyQ7DJURsD3kpcblOB1W9Yu4h9Y/rtRcMch3QTWwhgPZX1X4EmdhMIvNm0jq88r6N9HbVucO/nxS4bTbBvuIZfRGkl1ktxM8
# DATA yl2t8QWcC/0AGBf/eI8UqD3ANAUveNoDZuc/wTTP8PVylj0BKsBrTtbZi1GBRxq8/Nti0jUmrxGkSRrF2820jycZ+EG2jbwDBRKY
# DATA Nxfpa/pacwhLOuJoRV4PMkCqdsjJKGpUVb+o6Mg6OrLQMG3gfzpgb17Fb862Nq3wNc0D4LJez5OJKHRCJ1QAxMaqLUvBFN8R+NgP
# DATA Lglhqs403bxCN8eYQslUEwWMvWtLkSabnugbF4LXw1jNkminyG6bYdJyiX8m/TN/kK+iNRHzOp8qAMWVjiTha3gqZsXrluZS2Hn7
# DATA h1/uHOw/u9g9evHy6HDv8FRGs7wb2+RTqBK8wEHpJmfQsCrnGi7TuJTc3cdE9PeB9OrwZOf53sWzvZcHR1+/WAGS1WcOxVirNAo4
# DATA fEZx7TJOYIMEK0swoQQosS+qLiOoiObwTWOuDgMjD9i8O4X/9u7+DDnBNw0UPg4/KDNcFIuQtC+/shtE0S2qII0hXfO3Tvd3rl/P
# DATA ppWyDvQlkwU+wxU0+Ffsr1o7t7VZg6OCUov7wrOEBfWCSw/7ELZ+lvws9n/kb/of+61mu6P+2Bg2nd+7ygd7n+/sfg10d/h8//OL
# DATA 06MjYP3Hn+9V1EZROxVjzUap512gnyUZAcwy2/wuSs4l3vkx5/Q4ot5zLRiAhvGmZ0MQVcU9+TUg71pjTqKi8jGvZk5EcA8O2nNC
# DATA eBVhH+99vn9yevy1taYG1gaaQqCqiE+NFJgqj1Xj9gGfb8a8FaX42G4k05Vrv6LTkiwF8RJRaI59MRbHeGGC62wL5CblqJrUpcXB
# DATA svi5qM+lpj4DTuli7Fuk912OAivApyXMruYpft/f5SHMnVTJVFChAzWLNG34O8y4I67lhJVisoWUNAmm0pfyDtV99Mqwul6XzGq+
# DATA wAt9AFz91LriKVukaKhq34Zn8rEt1dV2bTLXrJHqKmAik/6YkliVGQbPpuk6FYSZ4ZW5sf4N4FwnRCxVNu76Omf74mcmSwJCV7vK
# DATA K77GG2c5fKRNtJzMsqp+FcT7FMvgXARZmCTbZB3wq+yBulD22VtaPTnVAlvB+or7QZVxq4rH1OLbTyz3aVlOpPEe5YSjQ1p3BaBU
# DATA 0oAzFLFV10GmGSxJzMtk+oYMv0qtVqIymu6dje/y1dVMuOAJehQrLW6bIh85OXp1vLu3inUanqLX+5NtCtWCXiWaUxBdLOI3iyo8
# DATA TlGf2cbg6vqm9DDDC9LnlOp0tkhfx1I2lj4Rh8EoXoRWz7xSqZz9+TfZWuXt3dP6+SfwtW4NzK7Yj8lhxK9DP5VPc9/PzHdm0LQd
# DATA afT7bOwV7o9H298Im9X/KXpq6+KmtTy2DkiAyDPb85XlgbLc3Xpf3evx9sp2wSNc0r+TF/pc9ClBgFgdqxyePPcCOSPRr3BbFowU
# DATA s1/xZHmRIdRySpw1jHptm3dmOtflRtjXIaZLVrJxcl6PgufjEeqi9VjtYA2pUsJZCt2jn91n3elGzkqs6MxoizK02Wr3DI9qnMQR
# DATA G/I3RNFkjoribq+peeMXQS5xgZVJPyWkUtUQwpZoPNEch3/Rjqvah6ujvMpiVVnMei52kBi9FcsnYNGzfls+PKE3Xa4+LzNfqvK7
# DATA Mmstdj+37ZnH6n6f7ez++NXLi5c7p19UajnwSqzvFfa2tA+voG2VmopqqM1sPc9qha3ZdVYFSo1r5+UCFCIaEz6yePa2QifVtuyF
# DATA Vcl7WyoU3KCgMf/KS553oVZwANWLEYr4q/9HPgzc79+t2InidpeROKdHzRwUeNDBEqwcqmywt5aCuUU0aPgPKmbs8t3iGd7VhN1f
# DATA s9lwrspfuLyRt3FMl94BbD9LZlUDX527WqEA5ClsJcb8j7Z5hDOF3vPHKAeiFWD1yc/3nl08e3W8f/j5xc7x7hf7X+ZVhBI/iu0l
# DATA chsTTpR5YrgUe/j9z4Cj7KnSBkVkMbPC8pzA4qinWqlAobFLNtu9uhVZ6WXwq7m5PJVwxkwFM5aqlXf/7/u/efeL93/1/m/f/dJ/
# DATA 98/vfvPut+9+9e5X/PHX7/8jfPmv73/+/q+gzf/GD3777pfw9Zfvfg1//xr/vv9bTsBC8lIeKSdKpeo1SoR9HAfT5ezCGGt5h6YT
# DATA 7CnkVaBfJ/N1lgdah8ynSW/ODOW66q/rLHL4IyUwF2xgZCDKL9ewzI1VBP3tLeCCYu12xfMqNY5ZotizRy3t7ccfs51rOde2yrxj
# DATA dznrmXBJq2GUtPN7fRI8dBxPCzY51x1W5oxrRlgWznJKehzm4LPZbbmnKfeQPW9mInjCpVTOlSpfmv352yavp8Sblze5lXNPv04K
# DATA aTx9nEP6IQ9szUr1iKfkFdAjKWfuFE3dMdhJ+d1hkoIedIl+K+/nag+uOI5W7BUnrGBvGKaEbb/MreMVKcIsdc1Zal8RVQnh3DdP
# DATA PT8KrOwfnpzuHBzsPRPgKKy+wBuw7nP21tWUNTQP7wqYFXSOyjt3v/XtqeQD4j/FjDDo1YJHTAbELE0JvWPjqNR1/W2CQNgXiR8z
# DATA 2+/7e2/wdGWyoOpG82kwfiLVEI0ywnk1dDlOMuZLXVjmfnuklSEAB5Dp6vgTr04BA9jM6GZRfK1Q5v76CGe+CfBZqm/ipD8QFdrZ
# DATA D0KDKp/gnFmjgOroCFYv/NjBxv1uaI43PtvHqz+Ojr+GzXHx6mTPQFg2Ht0trlH2YEDDTP4U/TS8CfWIyukiGRYgu0IrwGr5uvHY
# DATA 3eMSOGqPS87II5jF3PBW5QGgq+93H1I6AwblWxOTQe9sqlQowFtI42lVvhIHxO8GMBoTzdriFq2c7az/WbD+MzwBZj5eNNbP3zbr
# DATA rXb/rlKXfLe5dtooBcka4DFC4+Xx0Z/AEgLF4D0wZiUp337bL3ED82MK7ZQnKEjWw+/NV+zkNKGuYuP0h6y+MHxlTqsHonas1eGl
# DATA LBo1fM+O2k0cRN3O5ZfyeHVbCnFzKflgpX0yo1vV8Mx1FZ9z2GcuLAFlNVPmuqJMYHUV0e3yXeBZ7duXeK8D9bNihLOmtkUxyQMH
# DATA dJzOdaZ1g2SVekuay0MZI+eiOXDMId+32zGtqe0Y4k5kR5NvpJghUGH/AKUHkGPAzYpY7Srg9x/IFqiVmOkCiaU2SaRTGevWPln1
# DATA plo990X+dv+bWBzQeAXQqhKHACZ5Yz2fVL4LcWHxHVmMLYVRdHbwilBb+iROA3WahotceOUxjTwJFW0wAd7eJCwb2VPqmeixDHem
# DATA /Gp4dDBAX+TFIuVsd6Tdas7nX6vf53RR0bZn8Sige9fAZh/jNQK6mCH+MlelUfEooTn2wA4Rug6lUQioqIlN4+ViHowv1ARVfxnP
# DATA 8oz0z5m4I1fizQ4w/j4xsYqWyMWTo0ENR80KQM9vLzTHt6hCYeURceet35PJLemGftGa1k2mgKYL1a7kfIbNhZVkMa98tF0WIMih
# DATA pXzNyP6mRTMBQ+WUs5z3UgZIrHbj9hBFGdZZWTUWF5BjguvGuCk6+XICGTc6S1RJbsQvG03MHbQkqI2GnNrookAeup43Bay1w0H9
# DATA ljb5RwoXTnDDFg2aFrcKHj9fWWMSIy11U5YDrp2GyylTn1EInH1yr8itsyJgU9nNRZnSJFK3VlgV9cKDqpJkdLt+F+LZeSdGoePl
# DATA TGtWYKJl+stwmYwj/jZbclYqVXzWDShTFylDRnJGFyny2NEjrcaFMSh3TO8fDNfHMqrrzzWZsm7ur4Gi9LVi6JX7KRKKVIqo6tZn
# DATA yoo4L7Ugzu6zHs69YvaUHF7dtvQgPoNfdspE8nxWArM3vWZIMLgKnEvaq1HubW6j5Kyyj/XB2Udn3pYfyw+wlHrx6QLD4wu6eXH/
# DATA 9Gvl0S/JBAM+cSHBYV8DXpXsnkOM1oCkk6/PYrzVWFJ8JFnd5hcr4uRWjJzjyDxeCTBIPr8rMA9F7R8PDTt8NEAfbdvwPXYxnh3t
# DATA /hhW4sujg1cv9h6zIEoZNzY2Hvw+UaRcPq5lY8jsyfSwCSuquGfXlMSs26eTHOmqDI5SKSCqh+rFc5fxwyS/9udwX/Z5Ba3aFO+o
# DATA yJ5USiTMA/GOhE6cL25LSA9glrmRlDJJxuqdqplXrSyoUS7OdMd1Cy/ly65B+IhhKF/rnOKi4hr67dJ00RWSl4JwoBFtPTCJ1fC7
# DATA 7Rimul+Qvk4zORuvZLQj0+8PCVLazXVeAjvaV14wlmoFH66WcRyb6g9s3Vdvzb9XfSlbdv3yPXqTM0j5MtpKXN2vopFSx5Iscc1R
# DATA 6co39QOaGPdpdVl42dVK0WoqSfBXWur9if661Qr19XdhXjlqdXlYwUp2UgjcXbf1e1B81eax/BiP0TuLOqfSIj9Q0/tgnfO70zfL
# DATA TpgVGprYvFFP80Gl8iiIZkTqTJL3qKiR3ViiJdKT5+FNgxckPy4uSM24uEA5fnEhx7ipasOcDrVwBYfGzvxyiaGcl/SkGsVahG1f
# DATA XAAvubioWW9i0PMikFeqgEgEDwvtgmKz/ZLYtdx+ElketRXv2mdIwqsUkbx99pjjIef3d8uZCusmvyqgmnrbFSr4dIHFCpV7d06F
# DATA o6Uj+oNdqSRHh8MTQ7nMGioRQrrP0WgxS4Je4lXk93UgzlstC3WpAhNPfkQ/doLI//PuF+/+/t1v3v/v73717r9hXsgvMGPk3X9/
# DATA 95t3/5UTP6RsZvF4jAjDqlEo6/7RiXz4cXxLnwqe9ZNbmPBk7w0eQH33/737LYz9V+//7t0/Cgz/AIP/Gv7+0n//H+HjfyNI/sHH
# DATA fBT/3T/BL/+ACSrv/w9KUflNw3/3f7//K2xBv/5ngB2a/RZ+op7g66/f/y3O6/+nLJdf48ye+u9+9f6vceB3//39f373T+9/Dn39
# DATA C2XIqCHf/60MiKkz/4n6+hV8+vn7//P937z/6/d/1wC6+J+w/stVPJ6RyJ8u8HpZ0hC/4/sfexvtXq7+T6vfaf2h/s938Q8LlK2R
# DATA J1vS8da2/LVRv7MRDVtREA1aw1EYxr14M+h2hv3BcNCPht2gF3U73WEwGvSanWG32Q43+xtRJwriuDMIwmgN8x/XyGm8pi7qWZP7
# DATA FNfMzT1rVE0RftjY2OxvqpzJNQNHpz9o9UcRUEMwjIJmGI16AFfcHPSD3qjdgrcGYbe7MehGo2a/0x9uxP1m3OrFw2CjNwqi7pq6
# DATA /Yb61VedloHQH2yUANCL41awEQRxOIw2h/3hZhBt9uNo2Gu3B2Gr1wUcRZ2g1eq1Wi0sZRVE7c5G0BmFzbC3GW1GLgD2XXtlMGx2
# DATA +90SIOL+sN/pBG0YZbM/HMQjwH8vHATteKMTwoSjTru7MRwNR1EQbg42m1EwCDc3BoOgM9zotAbDHBAlBb/KgGn1YQ+WoSTa7DZb
# DATA ca89HMGibPQ7w17Ui3sb3c5GZ4SXLEXNYNRsA842Bi1ARHsEuIqjVmtjox8DLbnQMPu5GNIVm6sgaXVLqWOwAZQxaG504qjXDrrd
# DATA Yb/ZiTZbG4Cmdi9ohe3NjVG/3dsc9npBtNGNATOddq8TDfr91iCMNlxI6J67CxHCKyDpDLplKGl2Wxsw+3azvRkMNsNgI2wFvbjT
# DATA a/X6sCTdUTwYdHqAn/awDaCGnXjYjMJePGh2YLmArkoAyVZAMOiVkkgUxs1w2B50R+EoCDdgs4bNzR7QQn9z2Gz2e8NWK4aN3O21
# DATA o2Yz2GxuAqmGzX5/OOz3B90wt1FAVQYQ6LhoORR4h1a7BAxYkHYwijfh+bAVtwdYx20Y9NpN2DGjjeagtbmx0eqMIthGsGJhFLRg
# DATA OwMCwl6zF7Wbm3kw5j8bBtNVVNFpdcpgaEfd0cZwCMN2e2GzOQDsj9qdfnsUtpqjTme02Q3jftBv9geD0Wg0HASD9qC/2dncgBVr
# DATA tnttFwa6fW8EWs4N2NErIGnDKpbRZ3ej3QcC3ez1e+1+s9vtR+1oc9AeRf1ha9jebLdao86o224NRoNBNNwMu01gsbCVYUMDDbdG
# DATA JZBkYHWtWpNOa7OMOGNY4u6oNxhuRFG/H3YHfeCSo06/2w1h+7SG/d5g1ApawEFaXWSt8Wiz2Qw3406wAQw36KyA4iIEZjZOL1dA
# DATA A5Q2KKXUVm84Goy63bgZRPEQ8N7f3BwC34w2wmbQG3YGcavbBR4yjJpAqoMYsNdp9oLucNgKg7jVdMEhhf9CkjKTxe2qfdvpli1Q
# DATA NIhawBjCFvwP9mcHtmYn7naAgntdWLC4FcFSjAatbtyPwihqtzbjQacJRNxvt+JBlINFmcYrNm63vVEGA6zEYBgAnkctGAj+bQJy
# DATA NhD3YQd2Uwx7F1hsFA2A00bRZhyPeqPuAETCaDDsDpo5GLh66QXJ81W4aJVRCeyGThfY2CAMgQDDQQ9Ye6sZb7Y6sDOanU447Ib9
# DATA 0aDd646aMezU0cZmDHx9I+zjTXR5XmqbXauEXQdWt5Spt1HIxjBwGPQ2wqC9EfYGoFrAJuv3onjQhX3bA/ne6XWCwQYIux5wvrgd
# DATA IXLCVnc1IBfmHssVqAGmUEayg2YraMbB5mYrGHY6rfYmcNtW1G3BD4PuMGwBRoBEh5vAX1r9MAhHzV7YAxWkDfwdqfgekKIUTeyV
# DATA JLNRxuBanUGzC+iIhyHQby8CMdxuBaMNEDZhuzXsAdpALesBdCCpey1gfAh13Gn1203YR/cslSlguIrnbjS7ZWoScA/YHO1Rq9mJ
# DATA g04AVNNH2daPNjfhv03gsp2oPwpAvYn7rSDqbHYHw01YznAE+BoGw3tAmt0jDFHn6JbKY/i/jQg2Uz/owM7eDGJQmYabUdztdYGY
# DATA N0ZRewhQtbvNaKMXDWGvRbCngqA5APoOey44i/FKYdzZ7JWxldagD0QB8hZk67DV7gLZhGEIfH0EYqnfDEebIA+BQEadqB0HQ+D+
# DATA 0HIDJPKw1+xv5OhlObq5uFwG82gVpwVyKFPTRhsgXWHLdkPYREFr1N0ElScIeq0QeH5zBGwk3IwGAFW70wKFLhyAKh1udluwr7rN
# DATA vE7CTqJ1WIt7dALQwMsWYwBLDIsBY4XBCGRO0AWO0QbBNwiAeWz0AsBKexgCm98E1goUHIOq1o9aIyCRKFY6gSfArPHNTkiM9PWa
# DATA L94lKmy0G23kiHfe9/7w74Psf6OA/xvc/90D7Sxv/4Nu9wf7/9+2/u9nWCsimPrq0MVcEt6k/C+WDkomkyVpHHU/HY2oRhrTkx+m
# DATA eI/gfXV/+XpO9S2ez6ep+nL5s2SmPuNFN+NkqL4m6e9eHPhquUjGuj5wMEc/hf4aT2b2dy4ZjPkJxzu7p3jrRZnDrOI9Pzo63TvG
# DATA 5IzKN9Pv+8d7Lw53dl+dnF58sXfwcu/45OLL1jfQbO/wGbX5vg+fLla12jnc/eLomG40J1ctnhCbD9eqn05qf84tLz57dfjsYO/i
# DATA 5IsdYLPbFfsWkMoP1mre8/2DvRNMR6nkN3iF8zxFVcVvtlsi7zQv+81RE+zLiyvGYsN3tCFLt0eO1aecLNEtLdtbufBty8sZKKfn
# DATA FiCcWSOv1gELT7U6RmgpcZTg7451TBOyJDTfaVkwSvSExIBzvlumFP4ufjL8qD1WlZr3YucnF8c7X2Fp+Z5bRIMe4YLDs3buUe5k
# DATA WVTFxVZ1DbEydxSHAEfVqYghkSF6rq44GfLlJnUicF2mTm4rsTqVd2XbNuSILzXAjGp1Wa68L9L74nWsblve8lYWpatQrSn1n+qn
# DATA W+vW6Qf8ftZYP7d/qn1c+7SiYqT3nnGQ+wuEeQlUujgT5utf4A0JsbrOQxI1MeyzoKsjq5V1dYiGci9GCR8RWyxnsHmxxjiGVjDC
# DATA K6UXsR5RkgE6sJ4jV46ptrhOUc27r/qAOrtpoFGlOxsV3bWzjgwD3kmT8NGxuf0K3vqLuB6m6bhqOoVfrZnoUtlAKrTpBJ0sEbZt
# DATA AuPHahV5h4aY0lRlHlnzf+S37luMZ/pmPlmOUZou4rk5oyS8FouOTJ0wG32tS3tfzpPLVGXwfNlDbtuIpxFn7wBbfjDHeN/czlQG
# DATA oVooEofJVB6eba3jqR7s/5xBwudlJZQRrCo+tLOKUGQ82znd8StSQdHeGPhwd2f3iz3flgO0QdT3jfYd7QXst1Z7zMn6V9P4zYzv
# DATA DXFm6ctVRWY9cF4ssnSlHCYCyiy8d61fyIWMRseQsYJpCAqEy494Oed4efisymzI/4T5kdCngtihUXk7B6FFyrWzpixJdbhWWaud
# DATA tc41W6TiUJrd6YSWewYAgQLdlIvpNYK3WQHu3OvgZxiubu8qUyc5UNVTJsGbZLKcbCsmbzjkgwU380fLi/j/grFNpx2wYhjmpCzH
# DATA wZxqOpgz/tahc6RGHiCdwbpXgPhqfpBhsziYmLHoCrxt+ZlOIVRlJtBny6EdEg7AFeT5I+ClWmeLNPXHmGnjUkle1unrFrhORnUe
# DATA WJcs4PD4A4y+0e73Nh+DK+moML7M2Drnhj3r486xiEncE28rbMXSHdoibOpYxd+E4Sq6VscdXVcKr56pt84f3FevptlyNqNsVLWj
# DATA FNyV2r++hGXo1EzOv72sLYfK0W7VaA6yPmhIFlp04bhb7YU7Zqw7JXus0lP0VFWekv2Ga0sKtz5VyCVR1NFO+YY0dj+YebnCVlSl
# DATA 5rmpckoF4FM5hbSxciTi6pkTouvnsMbw0+z2L0HDr/2lKJ1/yRrnN6By1uTo6CPEoYNdBIpq5hRkrYVFLlahkYgoI7VFNofeAeRc
# DATA 4h3wMF1gD6Z6zIfCrXJmXbgxOanKHTMsmJOdybnDhYKr6f/QdxohHSiG/YFwYKE8sxuy5cQd3tEBmQBU3Q6kMLESHsHHmLZWcVHc
# DATA CpYs4krxklAGbK0uZcmkbKIjB9/i6m+xCKPT87o6E5/W0UXO6Gy5HOB5W272yGVjkvZYrNJjnwFyOLzexnfK0pD76qqiJNIk7MpF
# DATA wr6dXnTFX7ZaSFJgnSJXzSD+zC3yCgI1L+NX9/MB1+GCeHIYgh+lXEQN90HFETHCaj7a1gJHY+L+88xFbY8vFl/BepyeiyxIX35p
# DATA i2NqzUdWaoV683L/JULu0ruF3EKb8kpRq0leXc04wftKAXfWRacriF9ft1cgG2Bf5jyHTP0eIjPFo/VLJcm3hQ5wE1mvwCZQvqg6
# DATA ayy1ur1BraY0ei1fHENKIRoYVtQ/M0e6ZSVxj378scxcwbCFY9wVl1+fQ3RBd47fSco0p9fTYlctWlFrXcu3V1XgegiqaP2TYRxF
# DATA Oa3fUqpzdqOcGc/ZjvkKfPcYkXXQX8FGsC06MYZx0IgcfBW+5xLNrbP+1nmJQegYgbQNVpt8jnKkhhHlQr4i8++tKq66Wugo3JVI
# DATA n58lchKfPbWNYa8jVpEMWdfkauXrkn2ADtzG5/AfPL5M+z4d/nQ7SRuf4TrvH1W571qp5QAklTMclOsrbziI5v4ImbfnTjMriD2l
# DATA AsqZZZqFuIbZ0CmZBA7Ppwu2K/MtNoMkA9vAMkEMkytIVRwEKpYfqwU2KA9IV9x4iKudwhxAXN3mFzHLOSK4UxKR3H2py4Gfgdko
# DATA lX71iw0p3au9jOaJEr2MPawx8qRixmnoyiPffJP/+XEeCLxmvECigsdK/qQLChdrhHML5fEb8tXTzLhJjSlL3dBxc6HNum3Rqmbp
# DATA rKr4XG0Vd9evOWxeXdVUfK5VqmkUz8tkShiAkLKr4T0kUtLlYrakcwOGMGsP0DC/o0j3ZgXllsoAOeH4kCjIe7Wmo5QPGhEwp8F8
# DATA H36pFvU5bEj0VuePCKH6iBELf9vRFuo+CIJOB/6UHcvB7H5acny/biPIlS4W39acjn+rEiNDq2weZ1mV8YYbmFRurKhAUG03dUVt
# DATA ERosKHTVNlzUh+yzB1131MuHWjX0kp+zxwTMTzgSxZ5DKoiCjRsydeX60i62/Jsi4oyYwht5GZVnCdD3my36L3LtZvNcdcP2Cz3A
# DATA I1DB9DJG77gtyer4gltP0pLm0JGCAoNoSk/j+uUc5RI7hdrbe2mVt1o7qpVpZ25Z0AUrtIfyif7UQAcCF9hg/aWm2QnF7sT+cd6u
# DATA lGhwikxyBox2p6C+q3v6cu/4ZP/oUA3MlT0a7BN9jKtPepVCYhzNUL+VmBVaLuaMOsua+yATzsUE3x30GCPuMazQdhPbTxWJ4M3a
# DATA VGlDnWdyqoCuWGCHcIgMTVkVZ9W/a0yRw0kQI+v3WDKx7V3tisSEGuON3FKd5t2SWytNXbfmsS40LPh4Wyl0oJm42HpbDm+/u1cA
# DATA Oa6v2t2dtfGq1m0POMk6vYMhRnWvE7Kf6WK7rS91VzxPyiEXXABq/R/p4rfcBbpn7e23bBI+tW0ZQNaz+1lHzXmN4FQ3QlJrtUXY
# DATA XyCy44LZIksx5bMxvEp8Cyv4kyJvy9hUnWs0PcL8pRvZuMzRvGqgsu54ozjzN2+aTY50mTYr6gA9UgSak2rq4iTdL5vA91z9JZoS
# DATA 2MfdrpzuUwau6QYQZ62791BhnMIJcNO4LKSzsv7io9FwGU9jddmNl7t1tehz0Aep73U3qPKTrqdBnQHU5/7sw4AlZwC5BNdLULHi
# DATA +TUX2ooCzAiJLKAbvlSK8ylxJINdeitX3VA9zFxvkqSEO+ypLzkMdAUDwAu6LizViIpoLkwOkyGRRkn5ovxaV22f4P3140TfW00K
# DATA MeYaBcRhqByYSkJCysTPGJYfJW+2Kw0x8NYxCpLMt60NVFtNWb+jM0fXHDdwijxymJDi2495TztxOh23vW5qqv2rLXdv6YQ002fv
# DATA VQ/lRTuENoU00e6J8UPpTc30pEGZacpp9Ja+Nfb2frJ/AltCvoEI33vx8vTru3tKrBSefN/fmdJdS1bwG69vmi2H4yS7om2Qoaw3
# DATA e0DdL3qVZCXdzeZpCFYKHsan8iEL2DLxEpgCX+nnq+CSSuzA4g+Splc2+9+FGd3PkIBS1HH3Et7E9VAI92UXRP/rsqrS+hg4eU2H
# DATA qwskOM3yaDJP5PYKc4/KRzYnsX5XyNVvIj07lWXM9n80zsWHorx7QBrIQiXTrqQSDCdHNuaTxTy2NpPta3BVj5WeDCES2vDO644H
# DATA 105Tohd0uB5My9rvpfBAOlO0ZpcOQOuA6qlhjKBS13rXAwUD8jUM7m1MWHp0awn+Pro50tSHwcMLUmz+QGkDVc1AI5KqRRACDVmS
# DATA taXrDogaPS5/lXFuvesY84VO7IIHXLJAab3UVNKELANNVz1gfZW/WBoxg8Rqce3hQhhMm/+LnDHIp95+9/n/rVa33S/k/7d6f8j/
# DATA /y7+ra2tHcdYocrPljO6sCaOrMrInMMttawDdApgQmgEjUNUNkbLsX037T3p/pSu/wFJ+suh6DP6l1v9EX2unne89/LoZP/06Hif
# DATA Mt35QJKUgEF/w+VVOG8k6ZNxuliASf/EXGCry8QUfspf27S6j2JlGae/ksf5vscpaGBlUOUflNziwp1xmZv756oq4RR/yQ9Dv0PP
# DATA dx7fuEhItfB5tVjMsq0nTy5BF1kO0SuuhzvOTeLOmawB81FdMBx33v6Lnc+x/mDuHIT4kbbOmuuDYH3EyT8179nezrOD/UPMgacY
# DATA rgq0zNIsoWpK+tYEk/1X+eOKc61cIRpsLruWfOk/rlDwVxVCz7eaS7Mt3UyBATssGF9gSe4qbylMJ08XlHFRvOlFl/Cx7jWi1xBc
# DATA ft8KJ+g0bYwC4UMuGLkf8U2N+biDwqsVfTBdkBpq9ch3FzCcD9yE49y4WrUAOYZFOA0uM1NB9JPC82dkTZsmXvEeReuNR17PkM4v
# DATA KfBlrpVocCdykaVVe/gGvadnMAUp1jZy7xvkYo82LVGNOpsFnelFLBRkRV+7XN7gdOEo97wdeQbmzkfZilbntXN7QQHwfLHly0sq
# DATA +iYjJeyUzgNvzZIOcvFmMPcs3uX8KSQj0HRAs5SsJhyJrgy2ZuUH4yxlaicLNBOXGPyeBFmcNXK97lynYA8G2Wvs+RkVH0TPDXeA
# DATA Z8/oPejI/ylmKPPvEXYcj0duZ+UrWDo3TqB38SFPS7B3XlJcS1WwtDYOptbjSZgkXDRQzKG7Ga98rtVsz9hYx/4UZW2tuAG0dO3L
# DATA bv1cCc+Z+XLuRtP4JXWEh9Be/RiV4DqJ6QtWhXO5faj18q0PG02EUzNc51Zy/es6SenGJIXpYpygal2Co7r64bbfzDtyT7m0pXIZ
# DATA ENMT7RQ0jSCiJBpQ7kF7j8xdMuT42La0hsZ8Oa2eSUFLLNKH0zuvcwqYOHXDYLbAC6BluvwjRkrURwZlewLq/kazbgCvOVkoasRs
# DATA EUFrysPpPD4RR6gelgTWGJ6hgyqOMj3ncTJJFm5uppVhnh8bQLJWkJfEbSOrPkS+D7YR546qm/f4vi2+ZNQJzUozjsya6dwm8Tji
# DATA o1B4GwG8ucXvc8xXxsJahBcstZRJn1D5eiG9iqqzGHBhRV3I3EmRUkvNsqhw+dzlPF3S/QlqZjCEfeWfelHfnS1jg+mIeY/5C2Te
# DATA vm0Q7d1hYvHH1LkLjrMiunf3wsOqVXqRa3xKWd3XcTwT4PDyA2Cmat/Qb5Yuk99EiNl2s4ALB8WKOK0hLdtaEhoz96gC+Z2tF5y4
# DATA 4X2Z3Lo/ZoAP5ie8lPsIrKrqqgvkJAn7CO3bYvMrx6mfquy4nQ6tYVl9ia97j7Sdho5Cukw1woN6rE9NRMuv1KwL1DUnRwBwXbce
# DATA hDzKga1JUQ1gaFL37nJmSrcrO25YIoMKvY/Ld5uqdLoAzhnm9p7L8Kwh6TAf2uz3sTidpybGJM59mC6nZGk6nkhp4Oi9JRvbDG9p
# DATA wXzYGO+bA0F4D0p5M6/Ep9IxtiWnaOTow3VHJ5x+sGKv/Mb5Xf2jbb3pt8pKch5rmSkoAsaDmyfaWi0c2RO7DXYzsv54Pne9vUNo
# DATA 9/recKRrBpRw8QcvQf++r8XbCN5HlK1jRIJtmSgex2jTPgWe4lMR3rpihzMgQkodlNr1rq5XWN35hOrw6qWp5XQ2XtJPtv3W44KU
# DATA lh5xoj+WhS1leVhNMWsisw7T5Zivz0Mn/PhWKbbJYtXicH+jyi4uKoD8VmC/s70z2lQWYniqqwfTremKweYopVL7Nq71Dy7Ca5tE
# DATA H1LQl2UPxjX5KqZtZbmuaI+s1irPywqw9bqyIR/wZStJ7ZbFFZewuquNvpDM/l/POayLNPwex3ig/ku739pw/b/Nfrf/h/qv35X/
# DATA 90uJqup8QOEccpEXO13F9keFBSx0ZnD3+XtzdVvudf/W/Zdgh70Ek/vNCm+w5fuVei12/Qk+6Exqq5zlYq/Ddr4MhZUYzfeukaZ7
# DATA /0FmSky6Wk5fk+9tATxxHEyGUbDlHFGwrL0a1sjIR2gZIqUIUn/ukSN+XlIhQ4W8OVS1CC6BH2Vg+yjlRy5vpvmYKJmVzm5p+dTg
# DATA iSrMwpeBFBX9MSxu6XuaP66zk2J1F1Y2q1ytyUmGXBGAThA4j4Xy+DnM8T518t1/efdLru2tCnn/A/z57fufv//rd/8slLn+7jfv
# DATA /h6vsH/3T1gIXFfyEPgz66Bf7gpqufzTPlNnnsn51EeUmb97cAZUa1xmQKXHsQD5bx6YASVOk3b6NjirUFr3+ZYfEJEGSKBMGjwn
# DATA /mwuEgpkKegKTr5JaDnDBQblwFzVZwlByYmeWogrpgfNEnS8Ic2cMT7ce8pxFP6ZnBGCO8eHyQFbgk2fBqcLZZKpnQWdzu2WeKND
# DATA srAayg8PngV8938pvHI9d8L6b97/DZEUVnKHT1j+/f3fUE349/8JHv8jlZ//Z3jpX/jIYEkBfSEWC0Q6hoCWADA3dacsE1AwiXod
# DATA JJxgPoEPdw/C/F+w8PxvkMjf/T1QDcLyGy6Lj2XpgVKswvRY7/7dP8NUfg7f/3YlvEQyAGHdRBYI9rMc3OflGWFy3dnICiy91aPc
# DATA rb+FTXy3DvbI8s36W+zwrgGcu3H5s0ouHWumXBije4JYVs9bbxlKXfjvXA3Gw1QKVowJG9DFebQE6mSS9ZCNCed872OyLG1uBAsB
# DATA y/Crd//y/u9KdvEvKrWyc1cr7lx/JDr+WKJhFb6aPX8i3kxPX7jJDowPnRoz2l+8+0f48sv3f+3jH/wAZAazu5dnPf7YiwuxqQKA
# DATA t6WVVwBQscCVndBHFQn74FnDlvo7n/bar2mifDsE/wxz//m7f4H/+8Uj1ppYMV3uQvybYPsf7L1tcxvZlSbYn/krUvJEJ1IFgqSk
# DATA UrkgQR6WxKrilERqSMpVZYqNAYGkCAsE0EhAFC0zwt3u3p6O9k53z+6H2YmYne3Y/boRdrXdrrZddsT+AukvzC/Z83bfbyZASlWe
# DATA 6bGnp0Rk3rzv95xzz8tz2CVT8Rpzo0RXTzoPEWvpS6bp+1eN/QIOwIqwz2KlNzodIkVfoSOxEhwG+pxn5nAyOoUrUVt90p5NBkJO
# DATA uQvv6FNifcXSCZdTs48Ehua5LCB7MUJMHPHnQoh/9Oqf4O+/f/VVAjP8C0o/8nPKAoI78Tevvkw+6k8/nh36AdzlekprDBzjSohc
# DATA mY3gQEX2+TUhOCgwtWvXblzqvMhmwAH8qGKTiAioBBIVrgJr2p2GYp+T0AdJXtb0Jb4KmXHJym+lnVor+FFklP+VGOLPZZE4p4rk
# DATA QElgofiMwJlJqFaghwnX6oZSqO7u26LXgW9EZdbUKuFM+/hbUuDKAcOEb7VAHtpXstABjV1JTiicyMYl1nDgrMfLa9fopRMVIx3R
# DATA UgllYCXBQ79TgogXD2P3HQoz603x0DXVzoseSWyCtmTT3aAK2IIsWpIdqsb/CAWUjTEg0zjnVoSXSnyqtqDr0EXrG2cEjMLAk+e8
# DATA OJD8oPqzUSHkgqSBtHJv/V0owgB9tc+MQytYNoPiKMXhfuSUPz+2sMloVHPcARypU8bkyJ0L1YJ6t6CaUCqNjPo/Uq//DAbytyg+
# DATA gHwXip7w6AsgKz8mPvSlNyUovsJXr//KOor40LkaEb3RsIv9o7O2xMkK0Ji9Z/qRq7U1qkVQTHY/Xl+GQjG6ZwneX8BKMmkHIp+W
# DATA BS5zB9NJE+THtxxmT9YL8rmYndROONZdZ2a1yn27jBeU7+JXX0QHD+PGtfr3JFf8JsFMW0gy4cFvX/2zJTcgjSocO+eCAf0imjs6
# DATA lZoVGR+ySnQ07xftzmExGsym4oyeNhrkHkVvEeiyKInlVzy0piEEKCzAwglQoAKLC2BwoSEhEnYHzJeIn7+j7f+TJDqxv0ij41Ij
# DATA KBZqGnnbF8jEMP8YHKW/xgxofJwu1Di1iDprL8Yd7XPsRBGDJki1TsLL0yrijPp6NAl3efCxgm2I+iGUzzwQDaeiOcKtKuuYk2vS
# DATA 0fDcqdKhHqhAEEbfXQwK7QvJ4evZwcEFDh8RGC2nIDX8OTKHV/+IB82ioJrmfoU3GjqWSoQpvdAwgyPqWIYzYQ3MpNMO1tSuKLqu
# DATA JfVcfnnlPvMXMOp/ZAb7+n+Bv7+cs9IG0snqso2ioZwqrVuBp35VIWK2mtPiKuquNn+N/xMuK97JYFn/gjUzfGgvwW1obLYMZek9
# DATA TYgyM0eXfYpNuSb/or3X5qHfSu4NQGLrd40RFDXYBbnQcVvCZG8bZ4ieU0rL9KIeZlF3MBidsg7Qn7i6mkp92z/QPqniurp2cO7Y
# DATA 8lXfzYnUj2jDkbeCXBSk5QXcmSgr4z/Safslnq6yo6cENfSEaDktLwXr8tIXodmdYt0RPkFKGBX63XYhEjodGvVUnaHz+LIWned5
# DATA r8bKfXdFr169eg97RGsD53zWGRCl78k9Rbzkh8q2MT3uoMZCotvYcdFQVzSeuDxBg09JrleDRxTKAnT8lZNCOdSLGoagFP2wAuvF
# DATA SBXB6z9IFdp9Cqf9nZYNjVQpdSiULvpBfh5G4GQC/u03VDKYfKT2qfsnyoWKGkk4cgsoqMoElosARJWyolL/EDQTWSuOtgJXignr
# DATA MafFiBsVME9+4ni3RYP7nYrUlEisNG/N/eZ1UhLU0sPB6JATIfDVp8QDhhnkgrBT3kxclHG25jFOV1YJwLGk0qW4gImbVolxmjXI
# DATA gwuLar8XMc0XWPj+7g9BmIGxW+oYeXZrrhxEuRxykaM4R0C5gHDyzWbwZt8bJ4pWaR7ppJACk7WKjNjm+OGlxGffZnjttPO02mdI
# DATA G0QXq8/o2NPfRy5yV91WVVL5wS02LFJ1LlpY+YZeNg26Cvjl71nbHNkklsaZF8n1P+Aq2LQd9UtWal5ryRj/D0OH9bMgH7v0Co+K
# DATA 7lQzDo7ip1APlOrxZOzs0GchEolav6I6P0e7/La3g3LIddtTynJ/4pR6MjJvMbdPf2bU6Q2Zi6dGpA9xd2mKFPBev26mAaU1iyjO
# DATA TpL9YeNwhqgtJdUXeWk96qbmz4y+wqqJCaqO5bNXEDZ1G9CQvUNLAEWEvVKbdKLCnvJGQVQk+j6b473LzGj3rIAbzcYLuN+tXdLn
# DATA 0Mlm9Pvw/1tbvXljzc//vnrz5uof/P++If+/vUlnWPChhAst58ACRobxP4XEOKA2IZ/ADdYEewOdQsl5NJtyWcIVgSLoM94ZFIun
# DATA fuuOxmdvntSt/xQ6r39NO9PFI8lVqrfJAEVuRp5xn6EbM1pmqT/yjEaUmHKkZqnjX7Mh/e2mkMODzHlZhsAopxhYhYedbtFt0qWB
# DATA rGXQYAQ2Bki1GiqnbLNG5WU7Q9JDf+ixDWQC47nbEj39J0ADVKwCcG9cHZAlu6i8Sh5q8sAyr6GDRieynvT6nafDEQjWXdZ5gOxM
# DATA sDPTUVIcj071RiEiRxuFpNmZ9IQDyGjHiO0bPmbLE72qJ6Mx704nJlEAHGkKOceXfZdRSXBc9QN/0zLunw3ONKRfVqLM+bOxiFYB
# DATA vUX+TLxH/hkNeW6qEzUyzoYwN3lP2IP/By4L/4watqAhMgGim4rr1hZN66PSCSm4IxOz7PZHTxMeMUKUbAd6jOtv1utK+5ixj6Jb
# DATA Beuzv/LdLuA69up3rnMF9llDxcINbNruEICF7TUsB0Ln5bM3mUne18bNWTPuw/XExDYIzrE1QeyaAR8TpHln2thtbz7cvr9RY6Tj
# DATA aRvfGZ9ZLPjHyeoI2GI5ND06tcnXQFrw5j2iu20OvxbZMf+Zbqk/hXmEKynfO39FPja/RR3S79C+jMsC19Bfw8wGd/LfvP4x29/x
# DATA 9v1L9kMkg/2vX/+H1AWCbMtcy1VVZttxskjxUdo0+xHhQDkWpJkw/HNKelX5mfwQp2dtjRI0Poe7Fqp1ZTbgAV0xGW5CPYXffhKQ
# DATA eL+aRpcKE1p04Qj0pVMk1w2nGA/uAWTPUKdiucrm8IS0vTUpH4fClqwCuEeORqhWV0SnEBIXyI/UkKtAlP20+2DrE3c/ad2pLrKz
# DATA 8VFYRL+9v7lT8XZ3+55Xf6nGdXECiduOqNJPcdP9yt6SbCO3NmXckbCif0y97Ed8qt57jw0cpYfnAgP7B9jvrNz5GQ3pF8nrv2Ci
# DATA hi651QOC40Te3/8k/rtqIvAjoHRkb0YF0q/QgxcesctbzWrg1ioIEF4rXyaYv0M7eXTG48FZ26V2/A/GZdFF3mGn6pJCRZoleUNI
# DATA jhihDmlUsKWBy+/zOT6o4/Pt9s797a0Hn8NZpV+wvTbu7W3v6Adb2x9uP3iw/amAqdqXUDkfUOyITodp07Ey1pwzbx110kTqTgmJ
# DATA OKgn6glThwNnh4cEWVm8dEVCkqyKmCjF00xdlOZ+yV6C5Orza3E3wF2BBFh8nZD0cnFLhnDcamlF49qLgN7FZhWnnLH5zFszXDUB
# DATA jOBAbbFHvz8fS1FcRai8OwDp0mlZYnj0lUL8FS3NBwq07X7PBnEPogtCvZq1m9iwyOmAWfWS96QZqduZSRPtjW10huTO5a2wYGgI
# DATA PLOytK6Qvo+tCHUlrbN5oqpoximVTDSFC0quPwkGWSAcdE3GgAC0EZ8RR6KLjoIdq5zeChP2egUdjnXLGslSUDW8CuqGZ3blzmKq
# DATA M+epTheQaP4jUMifkQRIroOqbfxcCYzhLsls+c7cOPwx0jybTpqZFjssRtPg1ARzqEOIsARvqtlQYb32Uk2Bci8CiY0p+uci8hwI
# DATA ZUQlvmJrRAKMCW0Iv2YHamM2Ia5Crvv/SA6G5EtIojfFkoQic517WEdnWPkrRZRmlrvoyX6K+oJdeajdUgVzuX0M10J1i9PxtEgq
# DATA XK5jeWpLYZj7LJCB6R09hHs24l7IvZs/Iitac4Vz0PATDjpSnvR48XFvilBBA7tI9keYdu5iRbvyzQxmQVmp8fcYLsuno0lP/4ab
# DATA xPyV+zsTT/FntvLENXUR4/gKVxTEgT9nD3hmED8ijvCbhBYSBBGJW0JR/fVfkcnpn8svoBpkzKgsajXsO8XqqWWqy/BwL+BffzrL
# DATA EekV/zyadJ6emDQqDrhQ2VIIXpHCSYMC4pWisGIoQLKdD5/XUCUrybttgJpn+Zk81VXHotI6U+g8RqZN0j+pfaeZv8AV2U+eTA/e
# DATA yb6D+8CE2kCNEj2Dr6+1Gtf+VWqTUUyXnaOSuya1MkoQSlGNhx5dxRcMWIdJAnR5DhlN2k3sPtKQlt6KqrKjQedp0aIqK+wJUj/+
# DATA ozIhq0TIlF3lnbABeeVA7cLnMuHjyejFGau/uR/OIa0nz/rDXivtdnq9s9ToXfTc1r5z54qVVrSxfJC5k8vV8fzWvhOUFQsn6hrR
# DATA o4nkUZE1NQ2p+Qnch6MhoaWpD5dcNCyUIGZDswzD2DrI8GQJ9ORv2k5hqlfqL3Jsx5rvWgmHXEwt2TI4axz6+LQ/dHze1aGTHYKT
# DATA cpL9Se1JcY3Q7ydkvn1SvJPV9v/kNuzV2u0sgI60vCF4PJLMkP6Bs0QLwFPHj64T5h7/feOAd1zMggSiGHHDVcthdWgDsvi5zWkf
# DATA WkgxCJKAPhWM9xACBrI9njPdMQn4loOoaJ066Qt0hm5z6cuUI1G5Enwkf6uaXqqawmw4bnAV4nsccZCV3RP+PuJwMiT+LhPKVdB5
# DATA e0l6NKrKjfWmnr+jPSwatGmwgSxZ9h+ee5dbmkeF50bZ2sO9Y2cXLBxtouzU+ZznH5Cp4O0SOcTPSYD4BcoKJCR8RdfMn/OTL1Ca
# DATA +B35KnwBEsXfwtPfENOZ5BgjkTMFuW1fYugig5cYDtUghZJ+8/pv0nIwOp1uEwF16omllgnkNGZJWjFslHBIAFtGn6SPJDwWCRMr
# DATA 17mFgpTlQX6fUDlKrEzr46h7dpX70NYBoadqTVaQWYxygas089QENR8koMK/ys+/xBadsMbLU8xqvcd7771X3gABsZ/bKwK9V5k1
# DATA e30VAaLXQ6hH057ryKotxWdF3xOFiamGhs8Jdgzt4yRI1k02DpMIbyY+kFSCpWb8UMJ6CTi0SqYMIcp0nfv8lwPrum/2Gml7TYfw
# DATA RkAfKK2HBysmTIVxxWiSmYMx7KYnuyjJR5lESPjpT0ZDuhHzjMK9YcrZuIuIRFQS5iDzhAIefK4nfl8J8Lgk5Atm6V4UsZPLjDIJ
# DATA 2T3yp1+9SC23AlpK0nIGy8p9QXkNu2Ky8hy4IS6LSXnW0UZwDu6+6D6p3UjWBiqkTqiR671rc+TLbyV7xzlw3GKaqF2Hp6kzmx6P
# DATA Jn04df3nuQQeDvNT7NRtEWc5mxDbvcYIyDodjcKcG0fKPNUflnWBNCmT/lPCX225x4sWxNKi68A+Xve6Rdd8L5DI+JHxUif2l9cO
# DATA GDBVCcFlAjULnlqKhhZVV6OSsuO8EaUz1l3A1PQSmmnyup27wIRm+cu3qE3+3O7IN/tO+QNySsdq1SFFmwD1Cgm64Afqh24edAt9
# DATA NJWDxCB7wDC/D7t+mYJQjYZEHpMAKFCB8ggOhxdMaioxJ6gu7u3WmcLmjtK6JNtSvVQUB3298DjKpPNg6E4vA8ExJi3HMEwdyywn
# DATA ddffSIzJNSyqxir+Zum11LjiK7DBPshCk/FoIN5g9AwWYJns4DNxL3SAOW3di/KKj6Ae7kuCcKWWqCfXLF0Lqsb7XTI+Cz6K+54c
# DATA d3cVmaQCB16bRDpD8ms7gPNYbXp7oFVGhIan3fsrqLiCdlNKTOXKhNHJtGCWPgY/teAEVDv7yuP3cDQa1GysOPmbB7075VXQhEMS
# DATA bqnZxq1CQg0R72aimqfPmuTGAfJMPsY/aryNbFueCk3W1jz3A37t7/OJdKGpB2MGXMiIi3NL1sBOIjEUARp/GqxORV15b8i2/tAX
# DATA Az1phnh/cLJQBjByzsKfCElYlrYbZyeDNOxfraICSvvYmL7Aw8BGaBo3Ocr6JbIg52yFh0NkHIG1FqdT6w1ydFEJVfZKm+Yq7+vo
# DATA jtI+yYFXqgdoTScZ1f6NTEV+94cEEmo/Ymc14BST/LQzGNi3TK3EM9ILezLV1BuTk+9sTOF5dlWaM+AZQR5S40yoTiG5dSpV8JXW
# DATA 4hrq/xPuW79CC/nrvxI7zy+ce5W+M+m28FZGejsohao8F1sBjfN8w8I4+L8xPiVmmh1Rnwyika5TrirziVbBo8YUya2SXIh2D0az
# DATA 3tGgQzCN6dMunutsQR+ZnzN6ESkzESBHo179lmxhP0v2HuyWDAr2/2jS05poMeksYDUyGni10xaeEvOFnhGEnC+meYcMEyjo9zoD
# DATA +PLNZuBH7GCBKtw/w0s33sr98SvvEd0l126Afd6Fdw+Vm7nuZxa3l/EgcfQLDnCx8eH1/wtRV39VNbovQpX0T1//pT9qUtnT2bdO
# DATA NP6saTqhl5Z/+BfbyBw94oRaN2/eEJ72YtI5izZiEx8WLu3fc5ra5MLS2rdNc/PWgsyZZubpBQbivHQngM0unXGfWkDhxcxW3Yzp
# DATA nAxJN+Yv339lU8Lrv0nWH23WncVC2AnBofhp8hnUHLguGOQJcV2QBSyOOxPWns6x1oqzRszySoTYkWcixjKslS2GVJNVysr5StFS
# DATA PkP1yytx2yptJHBDTWhggY3ZCGRmAE3yDWP5ZDTAyahpi5VjlDKjZ6YleFXGNLWA1Vt7EEancsnzlTemM2sC7EofTwgofD+Fse+v
# DATA HlysL0Fr9izjWt3nYYZ1yUqy3Q6Ph5TMXK9JmEyXGVfMSdUALeLGC+ROy374xYEzGdWd0jxl/hn8TwbvJa6UrbTcNpJX/0BU9a/I
# DATA x+SnaB78BRXnYDk2iyurIuIFfkWf8nPhSj+Vh7/SADo8JZ48BQ9JX4kveZlSNQtGCGvp2XAFEs15HZ4cC7QLp+j/pdi6P7enhj2w
# DATA CC3HuCSyFdQiRYed7rPZ2PJf4AfsQiEnbtmBSZyT0Ze/l8TRKjc0emTZSaSNCpRuTSShs58jwbQqrQBRsaYtvqQwdfAE/otOjrz9
# DATA m0auLkmzfk5JvlBU0j/5MtSE6yv8GB8jwGoT/mDJnTDxeCDSLf6RnVsIrhXSr8u+oiKWnQqBQcnbhl/7XL2aW3uOFI7QkwV8kxXb
# DATA xl4I93mnZUu4UF63c6roH8XGcKXl1e0Ff9HVDF9+KHOYemaBsE7rguxWzcuSHx0BO0JNY0tcTxwKeiVOBSXZRMhfaZQvdacdFqZ2
# DATA ZhpNdWc7fShgBUvb4qpYYAt6JSx0NE/bAmXF3Exq9aq78D0sxtp/zzazLygXorOIarr0VGaCGS2Vq5CCsE2VduUFlqE9uMz23WrI
# DATA Wx7NPAGQ6xVpvFRjbzaYRpWoJ23rMB1N8uK4poJOde/rvjxTr7AK+GulQ7rZparNNKnlXqzVdMerpNHh5tfdjry2UIUIVHjxHpov
# DATA 0arK8M79YaPIp5IPoJZKJgnW5rnAF2TTR/QJ+rgZz/5OL/kE8bM088w+VMIx+/A3Oikg+rmwY0yqm3NYaJB+m/bIyvPOZGXQPzQI
# DATA sCvAVNPFXZX/b3250gyToVt/wp6oP+PwEB2nrn1OfY0FXNJB0vgv9u2NBYtfUGy7LbN8oZyQ4L//wQaMojlW+rmXKSpjkMgc9il9
# DATA Qyqp+ZgjmTMJp72bTzBBIJSR+W+WTg2xwk6vjZnPlRBuAauhMnnQ/0Hea+vtsi+boHpBq+2w3mCYtdAGsNL8rSiqKxvSGXOwX1YP
# DATA 7OFGttN5dZci27tqjIjEYu3NAysLI/oPWxPlVBxOqB66e15KdjPQLhcRHO+80qQBn5AHGrmBJtt4ausdJPOqgyD871TyR7pcmpf7
# DATA XCHhfcgCqgsVsQO7pFQB9wAnwGxBX/D/4vtYUCzEX5Iq8Ct02VRXgF9VOo3Lkb7NHha/FezLn7BEz36BJXPtJNd6cWZOwTz6va+p
# DATA 6EG0iv3rDCziWAL0vGXedmorn47IzDqw6vE1knX2nIxKzCVktrKgTQ2noaRSemPvp7vSA3eLO5aShzRYA6xvbfX7OapLOb185X4X
# DATA pY/+UJrNAj8oxs2jXvJZuFDsjXYFJmXyT5y9grc/ZAHiQxrfXj7+kbNy0i/bewt6bB0XySWnhTOY0vBtuT1CBGgqvE5xBiRAuzEt
# DATA dl2+JNLr5b1HuEHpO+QDXgm2XsHGcoVQLL0/xyJYTyyppX90YQGuZNV2bLcqgYbxHLAU2PL/yqpk7/5OoJUUOxlqBb5ahHV/KWi6
# DATA LqwN6/p+TnF+iIH+W6Nfjow8NmD/jRIC6HPHlI8lxVJrVtDbG1ybMhBaEqb3guoJ7idekF3oaHsRuys17eG4l3bvzY2wJMXLlqa/
# DATA zL1EHUxbcKqxE2oDLaxzbirWhcoy8aNPko5/DRS65gZTiy+ba0+x1AOZCzLtNBNYLhfZEvo2Ldf8ap3CJVQKjsuf3aLrmahXwsmM
# DATA E7gZqW+VBKOucLRcCvCJtEDOwLJ57oBJsmBN9UTbfNrT7liiAS8QA/mfY0iiQJm2sF3fI/Sn3qXgNpIZiXoTUvT673VcAxoXnOJa
# DATA e/kFsTJbYam0mL6bqmQHIsXplyRc/bkbIGU0P9r2RTu52tyCX6gSuxsPPtzd21h/0P54b+/RbvvR9s7eIlLgkba6JC+r6jo3it9f
# DATA CsK5pfbVFtNfE+/+qSLNRNKpkmRXjQyYgR8m5QKtycSjDUhz/4Y1Xyq0Iba3jNF/UdWaIQAu7ZVWrLCEuQerzqpS04d0ca2MdMH3
# DATA P9MN2b7y7I/WCyVc8nWJ63fYnGHxQK5j37GCICF3DAqOb+rL9MOd7a299sbW/fb97Yfrm1t4xbStR9bIH61vbTwwxdQbI/SifYMT
# DATA pVvxWfDQm0R2VcUgK8yrW20h8lLSYwseq1aDDo0pYnHxaSP18kprUdONO2cgwz/+oP3o8QcPNu+pqVANUXhAGHzkQiVWOeHuD9lb
# DATA S8/LvqvqJAXPkBSxJPCfdp7nyxHoN+3Hu6TBsSJ7NbJxLJtYdN9IQZVqzmZrLcZTsHlhy7Yce7brlrYkL0Q0K7l4MARNl5ioJtUk
# DATA dclF8IxQlWhTQMDHtUhzdYv8OD0LbwHONaH0LnBh4VU1ODod5j2nwZgzo30Tcb+oxzdhVnf00weZtc3mxDhfmkDEjvfB0iVowDd5
# DATA CF9GaEWzglKcu0st2ywgUA8VylLpwsdLo0t8ydmmtWMDn0HLteKvm0tv3sb8hfo6+IYrAOj2yzopDo9i6jzYJ4sq/cpoK/H3Mb9M
# DATA KbUUXP8VsWTnctUDihGQYAQrMP2+9tCwSLGH78kMyopNkDrPdXZO2H+9tkXxtedD2QllsUV/wfWwXb2V2OZTVoDrCySXwQ6ST1+1
# DATA UNSZTUepHxjw5hZGu95SH0U7mYsMyxTUNmnPT5EqVmNbxF+RtL6lTljScEv1+NKub4Fr4xduyrxf3C7Jw6DD5rzLU2rcCdRuJSm1
# DATA Rf+1LH0tx3ACjECcbvkfkm3RAtjy7YEhnnU+wezvQFNlk7dqDr2zD0M2Z9tq8lDZzK61r4pWWpcwx1IqawhJZvwVnFNV6hpmV/OI
# DATA Ez+KIS7sIezCe6rKVtAIeTaT2qYlHfU8xajp6jHYgetE3comhaihPzExUp15Fao+sgPCtWvyqUe2aCZspzU7MKGWYubF7jEaVsf5
# DATA CZ6p8aT/HAgc/cxKPegjVjz4y3HJXti3zXe+Y4ebdhlsSgyfhD8JITt0RRLwqX9XxX3qkmzD7xhNXok4IOVIpUhwD9MzabuUX2cc
# DATA jEU+zZ6SksN923pI7sVUMCQrPrmkjDCvosuJC2WzF7tnlgkC9jIemNB96WV1sIP50r+OLjDWK60F+h+JSOdWjQ8pP3DVy9Kqh7MS
# DATA CVR/RtoJz9vFakL9yJbiOQLiMjdX7Erdqk+XE7vnKjCVQT0mnM9fjErR/VvJA8KOYNDUWSGJ7RkzKC2S8ewQRpQ83nmQMDIf5+sR
# DATA CAhGQoIZnuRF0VhM58OhPZhIcpIPOA/MUEiAbF72CCyNb5XP5gBTlWbZKDNlSLUejvawNwbeYtNHe0eousiSqkwUGw+31j9d/+5G
# DATA m7VPMHXsvxzT6tCyqEYyB3sHKMOCIyrb6jIigivSf1/YmU2+rPZnCwsdeBaghY5UpBq8lMamtOliKqk59Cmqn08Y+QZvswviisVA
# DATA xTTL05WW4ItFCaz+KKQ/cVpuPjgI+bVXGzESdPfTAA8SC2g69i3M3kExsCZmtyAYk+O8PzGR1SIUM1THi6lA4gDnPhM6YIK3dT1o
# DATA 2WM3Y7S46cfLGmvXCU+kPNAcnZjF5lkN9XQCNMGE7npOe3ZyNo679eKT7WB7O055bmgup32Q+CunL3qQKV1FBO8O/3YiBWPFNDIY
# DATA J5EQVO68kP2hpt8BpVxgVYV32mMl93S1mhztoJVynJEVztzmlIRY+7vMB0+IR/r6hmxlo9Rh6izyx62hJMkq/Y2lo8tchB2xHJPg
# DATA TRMiOMNhUq54H/UARCPpW8TZXsBTjbdweXsQy2ZVxMiybLggNhz9zsc6arubL8MhneR2gHcvHxf6x+GsP+hJXDxcL0itgh4QFaBH
# DATA 12r76XJPoChlmtjrl6skdzvSgV7jtFsuYq83QQG3LZutqPTGTLzTO6sKyFYJvcWbWznU10i13gwxUA1kfQO6UdtH7Pj8Rd6dTTuH
# DATA A4qr30yj8PHoYsj4AbSzdEuNMey8jBJJq3Ugvf/ymLXhRKCwM0glMN0QBTDUCR5/NJu2bqyuigKZ02FYHdzVf264eS8u4pRku6Ww
# DATA U5Id/Zq8+hUbM5dVZNrrH0e93kzs7JcKdoixqcWf7p9IzYKed7+Gg0jY+HSZE7oE0h6SLRsMWqI3ysEdmSZxbMUB35LxSAxynmes
# DATA M+8tY7V8X5bQiyyKryv1qSz1JmxgHYUP97PIbopEGxjc1oWZ5IIWDJvxWXHoElBC/vlvzgYvx9omJ7zFgc3YhCh1bSI2VRj0KC0W
# DATA jcPnFB/wiDggz4Eglu9WNLwHpVYqGjzlKg1vBMrf5qqKG0oVUmnmaF8sJBwX8iW4MGhvdWM05woiOFkyDAEyMvi+RQQdhettzIbk
# DATA pXfSL/Da1B4986oL3ahc4YGrqVtoWAKA5XXCAGPVVf9OGLaZc05FkK2tg2O7C2YG69p0da4E4oZvmfPdck90RDxinwEWh4Tswy5s
# DATA k5J2ccIStEojRnY0p0kr5sU5acpDs4S9SXvsVZZpZds8OhAVAhx5iiLJ6RS6TdgQ5TIAS+UpaA/P8jMb+PmCtNigCVvxbnoeF4Fs
# DATA kBhKpZZXoRO/JBcj5Dr/3lHNf/2n1VzkAzg5OaA2bJ2LLicFqlWZqoErLZ8sLOrZHqQgcaDNKXT1J/PAzRuJnYddeXeJrxgmn9C+
# DATA qo5Z5NIHxpG9LkJbXLBt6oJY20gfyDYkj5D6CdfEwNBAhW173OkrFhlYX4jNmYd1hkjjwg7k0zwLgqfvYYnO5PUpSWFWvuwmZ5nI
# DATA VJxByQ9DkWjFYbLvWyRATveu/w32jallkYymYu+fiob5pZryprcC9cSeAwkoIg5vPc4aVvQGfAFzapdEZGC7xHlwk1j8sKssr3x3
# DATA 16h2kVl2NqvViL73R5mi6hXJVHUt5Zl8JA5DyEquPQqd8Yq6UMcJQCg2RcU/EYuU8Eddi+DOcU1BOHU2Z2qM/MWGPVvuqrsG/otW
# DATA 9WZ1aGnUrSfQ2ri+4o64eSAQprY4WN60T9FiJbl6T84MRlwxCH6FcjD/f+CrBFncnuSDHAivx6xig1NaF2WEdGR4F5Cr6TL6aHcz
# DATA H8TrPAqqKNpPfURDMtMsg0IUHWcMTaQUyJI9iK0PHVgR9zNtfi/HRuSa/JFqhZc3sX65aLWcA44U6HY/SyyWZXOjayHPCflxialy
# DATA P32zyVJ1vbXpmn/OqsTtMhDFBbWREflCR360lAdzM3pbFgBGjDSjG7C6EzvqN0pCRUYE0v9SdfYfdqJeTHOs9MMr+bS7QqVWTMQI
# DATA len0OuOpQF56sSTx++GC2obS9GyOMlTnaJMsG/SjZrEnO5hfy04iXWVvax5ZveAqG7DYNHWgvCM30GC9Q01Qms2DmFC6oiDgbXG2
# DATA sahuKWBoRirS0p5PcqNyUUzksbzqF9RcBTW1B52z0YxithxOHvKaBQ9kwG9KWXv0QoLLsrTYUohY/gF8v0F/Aim2rqyOqtK9yeqs
# DATA SpqWL5RW6Q1R9nQ6vzJMG3P0mlGcWm9BYhCdHvKNRsYJwLOyhVyK3g4uFekFvZ7B3eShupQs4pjJvoZ1AfN52Bnbd5B5MKCZTm7I
# DATA ua5Jsc/kpLmIPkiui3rZDjyfyJi+yNGjNsMt3QFBk6ix6Yx94csqlN+GxV3RLE5F8ke74qQm8epUeaviY+QltbIJOUE1LneAB7V0
# DATA pTPuryDe9wqj0aZsC8c2eF+sKNysMaKcsF+7lT+4QcauNr+tee+I730MMz6Ady8VtnUv7/QElJ2m9mQEEzEa9rs1VJivXWeEotNj
# DATA BCMPCtzRnzfLM75zvkvqEif0Iy8tZfl5l1JfAruCmYslWLeiM/2VcYU37d9QImxbqxY4G8AExz86HPXOXABq1VPShNUwH62kpcXZ
# DATA Koc899IFYL0WJkbkLe891Roe3qrS+6ak7Np+8WAEx2cdHYzQsFOnuOAKiHTWvRg1DWnbUElGlq2f6kRS7Dys0uH+GFPs/pbBXTCE
# DATA +3cUM/kL1MRFBHtvDYQH2XmxG2iHq1ITMUg+A4KA6DvJw8Rr5FoFjBFKJZhGKy2Sx4837zd8uVCyD5O/FdAhbr8roT83V29mVWRh
# DATA 8c0XH3Rte5eGWbemvO5OBQzDToRtbMKFCWWhI1kM8nxcuy6MMq465WBNiWf9rReSz5H7Slkqq/mjV/8Ef//9q6/EFIpQq4zSE8sE
# DATA HQbN/lonY1H5J9hs+QbmzyuWnDNfv/6/G8SBX7z+awz99dPF4OjSiI425HTlcpe2xn5jgle/GCMsRq0zeVqYJHf4C+mrpDxvKR11
# DATA 6qme6bMG26PoT0fnS09QK2lCgiIVq16mkY7r6qur0NPmWHt4gyxYBRp+lpmZW2ZrYw2zquGZI3RJne5nUhAHhVL0d2N98nSG2+cR
# DATA valZ8m2r3e6Nuu12Zn3ZQM/AjnxSS3XPUnRwGKHfR2tfWYa0YUhlarCt98p0b42GckwfjTQgXKxBuCki3mOdwMZbjzjNJnB6EON6
# DATA tnkx/q2RVJzuOmkx6zGhtrpLIIEta6nT1Lto7Ex15Xg5XD7hnpm6y0ClF6iLfFOy22VlBJFZilXVBnd1dZFNMaEt7ZmUL+BTWArP
# DATA fqdCvZ7my30Szw0kL+7W1DMsiNXAyT0Y7QYKlSboAXc/eeRSWfoHSxe1zKEYw5GLv1nzDhqSXLWNkR8yyaiEqJcmcybDzvS4oPME
# DATA TRUBnZf2EmufJtxIBbFTnbQxQfvoDyt5BOgTvmO6Y5DfvAjyQ66e8stEickDjTZi/+YQZ/ptg3mHSQUoCbY391k5qeMwNEU+bJJh
# DATA kxKLfNhZGVilddQdTgcOC3Nswh69Lc3ETRojcgHjpHS1FDg2dCWTpNz3djbW91QK7p37n+746bjrnAzMNMN3g6Jx1KMG7LzQ6WlK
# DATA VwNswRWAaDSNI3xRw//U5cmD7XuftDc+c8VOl1tGwkF5l5CE35udjAub8M/dNEpFUU/yYYGe2J2i2++3xJ8SzVHDaet6hgwIFrZN
# DATA rnPtNu3Xdhv3W7udGj/Uov90ODuhBcc/O4PG7uZHexs7D+uJ+f3x40e2lxY/539qXIHOQnmtDdd8cu3rT2vqcuIIOswRbbmkZouj
# DATA Wkb9JD9jUTQilbP4tXsGVPhk40V/atlrPSjAnCvTODT3xIGd9rm05IlxmQqbe/UPRlTVlxEttwYuE1H3vTkuewRMZQOhCCwMhlH+
# DATA 7tWXhDL5R3/43wX/d9KZ/OAQ6Mb47OtrYxX+d+vmTfoX/uf9e+PGzfduqWfy/L33bt36o2T1m5iAGboLQ5P/k67/t66szIrJymF/
# DATA uJIPnyfjM+CjwxtLV69e3ck7PTjvtD3gjo6wQATzQc7cdHMvkunxZDR7ehwLoILyDahlSXickuPVb7QrIZVBitWbqqdwdaf7s/yE
# DATA a9wxXLjVT+QC6u9RsUTOJngRgyKKlaKkrYpMdGNAZdWf2Kb6277Oe8+cvrqaOv101u9xH4Rgqj7QxRKoPNyWgbF0BzCgRNtT+far
# DATA r5b6ugODlnu4TgMuhhCQGk7GmFip34MXds4jdj0hAUBCjIyz+pLt3lmdz5ziaoEPFdNef9joF53p9KwWOsi5I0gfshNoYgU3QbWT
# DATA Prqosyw9GlJ6tw7jlZ+o75uJKwlLl2TpG/JvjYdNPIpHzpymPxzPpuqlnt6t0U7OKnJfrYqKFfVOtKsyNI5F4TdtKV7D+wrd1EBq
# DATA GaO5A4XIk+IpTD8cB9jydUzuCG3MnR9sWNcPf6DpOu/dxoNDx+WIQ41Iv4XhXWYw6+O+6WG73R/2p+229IyVs6NnsBFSB7XFKJv5
# DATA uqxj7bCvjnO35HdXDpIvWeutQRTOtVrNBOeh7c1Nee8mvOes8Pynygof9Rj05ugxPOuYOSB5czSbWmcA5lvXrWpO4+NptRTEBZkt
# DATA TO/1QNeuv9dYhf+3hoOlDOJYBn80m2vp+SI93slPRlOhdYW60XN0Ai9tJ+HU5Lu7HyfT2RBHhocBS6R2eNHgqEFrSX/RgvIK6qzu
# DATA Kyi30wv3K9mH5Pr22fKHo8lpZ9LLe8uPJiP0NkzMctpv4S98Z2bgnOfOJHVZYIIkXcC526GFjB3WAUVx25w/+9hpiApSl6DiXDyB
# DATA Mf2jktrF+dyJEqOEUda8oIPmmMI9rbDNFfFjunbNnsdzB2lYL4a7F6TsfrrOyV5/IFHyqGD8IIfr64RomvnczyntO9qS4aI0F6l8
# DATA VPMPtPj64sdEF3FaeE2s+xG9zRpSNouP4x4nIV/eEzhld6JeLJ+enlLOzWXdKuOZmxbDmXVM9cBDcqDQuK0mGDFZu2Ght+BJ/Whj
# DATA T6ypa9kCLrKwUcIdtmPtHpwftNrR1sEJbOF/NNluafLtwKGENhC68lr7mq/WxBCUTezmPKOYm+3eNUnduK4MUpZdqswshdjPUlGW
# DATA 3E38b+dZi3zihSKc6g3mIIaL6ORpXuLhJWzZSe7KPYn5D1/ISKQdyFiCiFp3qqyEIQ6riw6k95dXM9K4m9ffryfvrl7H/9zA/9w8
# DATA p2Jqw95Jrsebtk05QEPUB1np6gdR6/MWhjZzctTpD/JekzhGojxnzSAyO3AtshC1qI2qnuzx5o1ZrCom7/c+K/DJMCeNrUzMbTQb
# DATA osPECRTtJo+2d/dwV5CroR/Rh52D293JmOOLjDEmzNVeo0j6I9joUyehY17MBniIe9OGurEQLp9XdR0L4LMfQOuN2bQbU2WVVtYv
# DATA RpzgmCtrSJx/Lf0est53Vlebq6tetAHX1Zj+AC0R8Zgt3ZyUVbXyN61oh+V8yRedQpWo+aUbps+Z6a90FTr9PcuuOHyeT0AOLdB5
# DATA uPjTWaeHMt1o2uHkrwgV0ukP2e6gfYrx5ueweMntirWwBV2JoxbUhNxlJjCrs8GAwOlrk3R/ffl7neUfrC6/314+eHmjfuPWOXzj
# DATA RfSWyqcs8vZGOTPro/6UpPeewflPeB68jTnJ4UOKNLJyPrdPOmMSUPhOhALK+r29ze9ukJkBbl5wd0KnofT+5u76Bw827pMc1j+B
# DATA +yQ9frD5cHOPn+YvxmhLwqcbnz3a3OGno2H7mLOHmSp0Pi8zd+K+opNnmN7NnZHhs+HodKj0AomqaYlhOU4QnRHa6VHidF50cc0C
# DATA btymAozBtprVvRL4WXs66Rwd9buqjL2sq8mdFjeBf7y/uvre2vvvX3/35ns3V99/f03dWqgU9SBSaN7oNofk8ppIL2DvzvAGW+hF
# DATA ROfip2ckm0VG1sbdO22rYjyIdDji52nWmI3HIAsbfDBVn76hbG23dzZ2gfrCWt5f/xz/+XRj4xP89+H21t7H+MfnG+s79mWlbKEK
# DATA aG00QQdtaj4x3WKfoc4EDx2hBxwEPUIuQA3Zpls9etPP27oeheZPnyWHeXeE0AS6oH0MBJqdd9w+zuS+2pIHB/ZuNY+pQ3p3GwOF
# DATA 3/j2Vvvj7Qf3sf6zIlFn4DZZ/Z7zcUW+1hOttr7BISx6fmroiCFQbFHXNIpzsuJq27gi38snI2CgnWGRYIwsHVgBFrFJRSPZeHHc
# DATA mRXkNd/tctqVE/idcAOJHPCGc8HFzXy35TeqDxzM5prvOyPzTHvKUBhFPs7jUVW0MLpQhdM2N7vM58y5P6ktcsXeI56/mb9kO2pu
# DATA edKxUrNvbhsYneRoNp3RUg3RJlck5HRr9Er29Tq2VY0FD7tdsYceF+ilxEmbQKBJfgCLexvk5Slc67mLJ52zBFodMi/oDAgBIinG
# DATA KPAr2tF5Sq6oSw4rfmnYVlM8pdUWVynuNW1fxwuskTP4PPCrlPPOGBokj5U15joQu+W168s31vau32i++z783/cCQI1UevoAV/MD
# DATA jBmF9oSEO+92FeFo6olFjwliYZtIH4edwS7ydQJGQnGVsmaiU1eN+H2WBZBfqWXGQ/9rPRIghYLSmcY4F2ufe+3ONA3EtH31dp0B
# DATA pf25s761cvn1CUDFtCDPUjtb0Mwipi10j69JqSxZhjV9PsBwUJq10ffZQ6A47vRGpxguWljDMNVchHyPUbPTHQ2a1lkQkYu0rgJP
# DATA xNpny5lBfQdSFyUXqquAYwzCrJles5cD/XwMC4d6p5o1FKXpMwN8pJ5QSXuoXvGiMEVdiAnVN8X6ZD79YBbvvqAU3lJ6X9XCPn88
# DATA yszPHBIJs6zWaOu+GTWkq3K0cvOZWXNbUD11TwNfQzIXzRz7+G2SbeC2zyXw143ri/T5keqr1sc6oqotpko0D/xJouokl1SMLumU
# DATA o8RDxFMUmAqCpYr3bGuUhFvY1uza+YMsqd+BwSnXahtZ1nKCasN7RTyyBmF3WupUhQkIf+4vrx34+6Ty2rB2q37rJt4boLlskYWx
# DATA g65Zjav0fZ2kOEYzEe4I1hkP8qed7lnEU1YmMFyelKqgfUeRorPD8PpW15xN+9dRti65iaFtZtjLezKabyX39NIkIBTBZpmSilJ5
# DATA rSX5cxjD6XHO9Z+Q5oY4cAcRsdAlCiUYuZDT/ZEpUT8f9EjKdK5s5uCEZMWlHERN1WgNv6zHGFgZ5zrQRFHwuLlXDkmSN2pe2Iqg
# DATA thn6XKJUo94SOLh/36bJp0urRrqOsu91yiJzxeZQul67SGC2M3XD5PSfDokdvSxgZnknuKqNwslFWrAPC+GX6cMTZeIEVXpubyjk
# DATA eKaH0Y8OiGipbpkgJEV+2thorTPuO1dvRSbhudLq1kj7hFGGGG1BZuaVw7NltXcoNsOhCSiS6aCxzlGOhjFjJrBRX4zp03bI11ZS
# DATA WyFv4WPwUGBZYA+2mcfwOKzkuod4tFS8TUF6ZpIX0b5Dlh1Mwc22DJxLw6NHR0dFbqnJV+vJGntBuJUqtLG5c/UdrrGlNIf8k9CV
# DATA /piEO/2Gq3cZG8m4cQQgesUQovsp/XKzNDovaHPTF2FABBY0KhyC6MGcF4tRVZp+cT5QmKxwmSNDNK3QbdYGqoedhKAME7h390e9
# DATA 1IsnRBdjwWLdl94chPGpocopYwA530xU3u/7MzaW5CKKcdMU0lgQqBv2QeeN9IIx8yH6ktZi/chu81youwv+yPxMqlSC4qlpSdw+
# DATA H4JQ/Mxnhc6EYDetau7GailTpygXSDVsXiPD+a16rwTdi1e6QVXIHRSV3jkap0SnQS79Dt64+Dctc8sKy+ClDK6pTqts3Cb34dyh
# DATA GFREgcTNhp5jPwXpsU/obDqeTcvyWZbZk9kbRneZtAG4BodoS4Z6DkfoTYO1pSWJyp3Gga6NBs+V4U+XFXANxkwuBN6PHL4Vilc9
# DATA 8ZE3+kfW9/agyNF4eFaz3gIvwPqzRVSqMC64wSdoJzjDi4wzASqCrmh0j6FDNYvIWl2T7dRCXwkePz9pa28HW/K1ijkcCe3vlrsN
# DATA o+7ee7y7115/tNne2/5kYwuJ645K3Eo+UGweTnRCRqUibjlVPVzf+d4H61vtx7sbO1vrD0n9onSmnR4IT1CDdumxklFqMT5e3aP1
# DATA 3d1Pt3fu29WpT7BP1uRopwL5qVkGSmiaZ1BfVqioPhainlB/2ne6pm7tXKzyxF9RJsA49jZXxHyBrv4FBREbBViUcfVFlFjmTxDX
# DATA w7Dn/bTvSRr2ZQS3oZF/Wi3l4M1ftKlCI/hw/dl8NTB/zuXNjYrOC9bTs7P8GqYPY3XFBHXvtjYx9Y9Yb7vo/8BCmauzpbIQYWHf
# DATA iKyKTVEbFZGc484ZGmrrtmrXtb5EJkceGn2ncp1WdzK4W+C1zLf6cqiIu7os41kP6qpPlux/EKBJ68ps+Uth0KlLiyqkq8wW5r0W
# DATA JaCpZAw0tvT3+kdHOWGe8Y3gNjU6gjlDXgISr8eNycdeJ6+XrtCxkLlP1eTDQ/WnHVvTjA7XAu1Wdlx3GG4covL3rifowFHq+k3V
# DATA 0aYyXfYOuC9QYAhD3qF8Usk8R3G3h0r3qGwoQqJ5WtPzUgZtw0gbtswnIuXe46TRH/CENirlaG36O/dcKfXQrnQkgkIzeWmEjHOU
# DATA Dju9M3gIN1gKMJ3tX1ULcpWzPc0UxAQWV7pdztXRBfGEP53zGSrqgG1PC2meu5+dp3YXSXlDXoFCNjg3CFTR1IZ/k8hH82Suax4N
# DATA ezTJoQdPj6fabm5zRLivs/DcSHbI8pGYZXCjeHqTszYIPX5ARnofVg+e66hANswzGQyPjhvnryNszoCw4pjZqTO9Z7sWkzF/egyH
# DATA BLv2HdrpCXyAbI7sC2eosPa7dQ836KB8vBhQZnVGpA9UzIt2GFXYB6QUlQVXD3ga6ZfJjUMwGbLu9kWNiAHaQDnJkpCJg9vKjB0h
# DATA i+V03cA+VtNa41IbgXSMXupK3a08CapEeODDaihyUI3QMndvxlv7VrJufJPQvgLy72AE7FZ0TIkGZmEPdHIkRtCSYbePmNgEGp4c
# DATA goDaG5zxHbARbciJz37zKY5Ps7r2Ku4lr6uYV/lRvifjZW02xj73cX9Pcjx/Y33OpyMzH9Hgftzq2gpi0q+HY+Ikm4t3XVVtzkxl
# DATA 5TGXufmsW932gQ0BW9HDJrKj+LWDNRXbeyVMUg1AzvhBlF2KLBxhjxb3jjA4UYYKi+OmSrnh7sfr19+9tfv44S75tXCeLwmDaBTH
# DATA HXhZG3swr8f5i17/KR5PUvMkxDzGnCQSfj8ZpmwOIgmY9PHWze3pYHRYS68J6c8yl4cyRe4JF5Npuipb6OoBsjqbM9qF9HMuptza
# DATA nDL8EAsYruOvxVxG15mQzprNX7cTa7pJr1RQ0zN4jNZ3Eb2ET4Hkx8d01KNDlUZD0S8VhR7GNJM8hA61qR8KfjtS3CI70W9KWnGv
# DATA Ugu1xJqDRRugq8syXl1UcDt5zsGkdWDaW2twQ481QlJaGB5u+34p3aGpzHpd1h0QT5YZnC0W1x3ryRmZCUqjwMMP1E1oWW5CVV+r
# DATA qO5oQDfutDXSkrt3QHz07uqqJT+o4Gwz2c1k7b/96H97F/0A+b6pbYqRO53O2yJRtXOjW+cFnV7wLmJFppL78L/Z3d66T1jUpVcV
# DATA JjiXu3Hop5rIUA4LlipJvkS9DXvpNSwzl0UAqHmQhhHmFKpoSTgUNJuVB9Ku/UuIN/XzhHzz8Z/vrd5876Yb/7m2tnbz3T/Ef/5+
# DATA 4z+3T4fJaAjC9JQQnXp58nTWmfQSslfcTp7l+ZiinPCAAQ8hSAXySzkzPlDP4UBi8WgkKN3wJMeWFcIpTxiWQcdlwlEcjtSP/lgy
# DATA 8L15ZOjxIH9hfsym/YH+Ne3oWE+T8EbHkeYnYyQVS0t76GKYqJyHqCdm7DuarXRpZ3t7T2nqGTlVl1smGD2NTZIt3d/4cP3xg732
# DATA 9qdbGztt+TJdGY2n5qN06fHWpldjQUSpJ/+WNdBQMFjZ0r3trb2d7QftRzvbiCTo1jY7Ol2x0901en6NuESTEfZ4d3Nv47K1FCyw
# DATA 33uwubG1d+muDPocEvhw/bM2VtD+4PO9jV10ijSBMvolPgcRmqawvbfxGc1vmu4/HvanB0v3LWnOKP1p64s2i9Z0aR2vpK1hPj0d
# DATA TZ6hfNAQj6AepgeYqHle+oAcs1onIMv0yYAt5Zb2JdngwRLyzBZcGDFP3tLGi7y7i26HLX0m5TwmVRtnhXoFtFvByi6xSyV1EzlV
# DATA C2Sepf1NBsU9WPq0g7zug7NIx2Au1JJufLj5Gc7OvpmJLZwJinU8eIKZaweYqUM9AmZ6iCv6ZGgLxYwX0eNJ1CXwBBWtVC39+qNH
# DATA 2JLX0D1a2SI1G0S6dJTuvzRfnrt94f2Q7N17FO+IxONKMTZbmA4ZI981FJ3cbFgUVeZAprJzhJuti78j2UNC0JCaSRXdzhh9WNss
# DATA c/PDimSo3Dr9107GpW4psgOd6BbtaqppZKM/bjslKd9Xvzu17U4mpARv1v0Xg5xge1YTwk+nF/2iTRum2ymm7uMZJRSlG5R/W7MB
# DATA C9cTKdaVkN/NR1gPzN8wn9quRqljfkWhkNvKdAZBWFo0ZkIlOoCekT7VQPkd6+k6J/0BuQL3x7coijFtpmz2N8id/XFqt3kEB4Ht
# DATA 8n3s20ui8efJy5dLCSXAFtkSf9MlCKVGVFMdj0ZK7gSRcjRBH6rltVW4h6AV94z223h6G77qd0/G/GkO16FlFf31/Rk8HsONR4o8
# DATA v1Vd6Pxc9Qh/c4f6/SO6+18djK5Ki/D0Jc/DeVLgvkhe0ujPzfveZDS26zvi2OGSMaq31aOE2uD/kKioheMEpjS1tclskCtjnGVQ
# DATA wkOUDo+mHPvC4cf0AQOv5fiA1kOdTncbq5oavJQU+EeI/GXVFqlbkfWhv5t3GOhB6eU6Q/ZepXS6CdTN1Skgn86w4Isixoscpb2c
# DATA PCHCbfWE8YZjHacjKInpUblDU6Zvd2o4y1367xH9NxVCZbWfhV9UlJXUTF24LJ72h73RaQ1DYOVv7S24TvSop0cNvWRv5O5ghA78
# DATA 5C0Io7qXT0A0JIKBciTGkydCLpPuBK7TuaRR5nl54+WnotEl5GyRb7AHLrcPLKoC07Y1Skan6LfHsnQfzdLEllGjC3yC7c6KsxdA
# DATA /PqI/IbwYg1DqEHC6EzIS/VPnhTXzPmHH09eol6GJgEusMAvUK/TeAhS5eaDza2N0sSDsakpaLK9SU9pZwhm4Nw5E7WHtYNiTpNW
# DATA JM3jMVzm6cgmnPJDJopsLGhLVxgRTEvIjjot+GAkKs1Qwwb7LNv0NRe1DLMPJOyLZ1F8PVigg0wF8XVbJLzbydGg87RQrPk2ELwn
# DATA ViA81wsLnOOdY+ZzE+YT0+446dGV4l+bxpiC2nVl4SFmgkLBgHz25ixWilsj/TbFZ56n8eMTXSi7UZily7Uoc4R/rr17wn1QxMaG
# DATA YhURRZyREI5Ou1qRQ3eVd5UtbezkR5zcnbyoLP+po16dbm+jSYd8qNRNrnHyDG9PY1SOt6gp9paiqFQQiVppg/bicgyS1kPKO+oZ
# DATA hDys20PIw9Z4zCy66bfa7Ul3kGfCKaEDeU0ZA0dLsDKDM+cEjgr2hZfkb/o7z5QDxSTBoymhkhgigqJkQyN8EcFOlBzSrUvc+8yy
# DATA 4rGyas2UY0Sf88zrqE5TBH/devfdG+9WbQDliMC3E8vvEHqIblF02W+cHveBkKbwzA0ihgelOVp50IFLnHrO2yZ4LbETXhHymot8
# DATA jXSslsE/7RmM4QqBPMENLYdfc8pT0OIfJ6uj1evXq+bn8RC9pZPHH36aWOul6rWjM7ihMNH7ST7tCFaJKsTd8Mk/Pm3stjd3dzY+
# DATA qqmvVF9pNPbDkgH734VjfINx8hH/uu+75HDL0VpmysiYh3dETtToTzc7hTjTizOgDQdr171cjmV11FScmGuidsNe4JsCLql5jSeE
# DATA ZM50f3X5/YOXa/V3z1eAWz1BawvXlVVSYJxx6Qnhvc+GJzI7bMstYoQU4b70OfciR5lLcI2KKoufjE0+3klS6Wfm54apwbFmtOeU
# DATA 8pSr7EaxNS//GkH7F/iKzOhm0uNYP6ZaK02x4eyLtiXRjLTqQsQXwTN3Ohh2rvL0fw0jKB1F3HHA2xCyJ9/SmtuY7qLv1PlA8epc
# DATA J5ZSXJIHag0qiucno+e5A3ZxWQ4lyLJNQwwq9CLUffIPJpcAimrFR1losESbPb/DX9eV/zcx7nGMX9NXY82mjf8B17II2yYKKtPE
# DATA n4Us6V8OB9YDdbiS5hV6PeFO1FZrWkXx/3tj0v47Yl93kXtdgH3HJ2keU7UM28DiCA/HCfR84nP8e9zME0+xLE8ddv+IlkKMAzXk
# DATA k53lo/XlDxvNlYN3MsX4a4aB1r7TrJtf2Xcyn6P6q0K9nDtH4eRUclx/JynqQI3trx14UENIn1iEMB9daQltwTs3U5CTzphhlLia
# DATA 6wcq4LaOjkX0hXf6Fx/NYT4YoUf7dAQdGU2PySOeFCe2Fz7Q3JghQWitQR2Eq7j2zY+QX4dxXKvtRxjbgTUzJH7tU7JzzezQApma
# DATA wPt0OiJeODxLNSuC/2YWECJZbuyDO5f50jCEF8ko3BSsc7i7x2klYlLFA31tjFeP2xmH3llxmZDHF0gn86SrsPqSqZorfbjh1WRl
# DATA s2/Y+lyQNTw4Jc2lC/fIm2M0esHMnV+UKImeX99BUDqui18hHlgQnkWSyeKS84ILaTbjQnl01Hb3xK3ILIsENsg7w9m4PaZkngzy
# DATA qHwYnbOL73ROajtVEcc1sgLJpPQmrIBGQ+xBrPOZFhVM+0gxJOkRfdXEaZ4en1vgGzp9MqFtXJuge3KRc/okkRiKjBU3BxUxPQTv
# DATA 1jK1NQYe85Z5xhSJW6Pph+iEEfGyDpA0BCOI+P2DrU9q2I7m9XMIdDAFImTBLOh+ntuIGSRj6ZhFMzN0OlBvNjGLafdQ90qEDbRG
# DATA BifW6boWN1T4UC1sjQIO7C5xBIJTiZ6b7+59lmXxZv0qHBnq/uaOO6fxSjg02quoFkhjTk0JJXnnB0SlcGRr9lMRrlyPiCy78LoS
# DATA 57UXJ7bCclxxar2zSninfFY58tzrkHNggwMe4QPxrCfUgOQ02d568Lmf1cT83voAc5A49Kni3PhYo1XJUCaHMV2vHF78hk4tcRb8
# DATA z3BUy6rl79IVt45CEt35i+6OCJzYYjvCI3YWYLGWvGscne1A20q0NxbNFm7+nr0TNWKt1wNZKLpa9MjNFG7L06PlbxsMStlc3eP+
# DATA oDeRTSP7r5KzGJZsc5BQHJMuSNCmasZA66m9U9DxmXD75AYL/NsB00HeQfmkkW8Eb21cYGkkQ2w47d9UFlnhzOoeTCRcDM6cZS0i
# DATA 66oHozgq9azhJr8LJpG+sGeRv5Kr9tEIZWR1MS+EeUfanOQ60pJ+O4utSvjiAQgyPtgraSkEV6nEssDwHxcxKmjub8wKTmoFt1tk
# DATA lKzFNhz6+MU3nJwph5iSR+AKQ+DkKqJk7daNb980Efv4WSDu+7QMOzfu9CcFpRcuYoi3Fsy74ObUFUzKkOLawm0pCDpcxQI70YLF
# DATA YCsvZw2nkFFf+8q4R4i642BSBahHGmYydxPDsivW6BDTMLRp6G10ZGnRn84RtxF0OBk2oegssiusUfg+TPBINgXZ/1n0r+HfkzZm
# DATA sDL7lezl+nlVsyzoD2AYsBPFeapIlpfpa05AKGgKp4zQj5pyZ/vRobY60TCScbArDbRE5kyyt8mXLPHSMTZYmbCpxR3qHymR8Gew
# DATA WVPHI0upKKgWlQvxINNAQ9NO97gt0JDWiEg9i2t+mfnd4eqk9soZDveOtEvOdlnc2JLuM8DYwb4BGlut37p+nvrdrt52Mmz1jbfo
# DATA b2HBWbnSpdBVrnaFDf0p/CGt8p4gkQgDprAwBb9B1xrFcRpKc1pn55A4rsGhaiKqPR72dQhJEPerlko6oGJ2ek1bB8b49aVhyWW6
# DATA EqsU5tJGnTkXZf0WPauhOzywqsIOnlKdYJ3U4h1UHaohn6fq6ZjcICQe/LnfvE4QS/up575/2CmOnwzFdydZzmdPhgTg49BS3Ihc
# DATA DaroCOYU5RNEEc27Sao3qy6D4+ISqBnIIikceSzRicW4XbzVtHR9++82FfyesyEIPIQsEuiUL8pD+dxUDa+YlnEh/K8qhIqMov9C
# DATA fG3Hs2F3OuNI3u5xZ1K00tt//MM7d2tZ6tWGJpZpXozRNZFaheqxDq8UtpITHjR5jTs3VXSZqlExQTKioYidxD/10o2Dd1LJ8BK9
# DATA HJb8jz5wlu1bAnn4r0iLwbAv+PvfOb8XrR87PJqgzNXB1E04oDuYeYKUGuqZrjij54JvKM8K/6ZZuk28rSIH3ZC4C+40cTVkPqfp
# DATA FFwbBsWKvKSTIn8b0s3dplPVglMl7+tCvpwYVNOcdhnYT313ffIz20yJ9tcUKZwdnbaVpz4Bbegcwbq7/BRds/we+D0lixyb6IkS
# DATA 8N8Xmy+UfzhfDgU5LuNviWtWfcZ/l/G6iyScewdHbFpalJw/qazCD1TYzrFp5UENeznOojUivjId98lhDt/eobeyuZouYh3NBxU7
# DATA wB3Ig2KVDn76Dtoi7c/pnf0ZFqF1p0/3nRp9NDgu30quVyjH9ZjV7cWpMYtXuKYWuIIZ4joz46n2S/ZYjQeTx8KMA5immolzE81J
# DATA mD2gwwWRXlIh68FmEmruwHQJc94mj9eJ2y3uBzynYC2dgfh0grM2oVVSfJEWJrjM04lRIrot8XXGffYEaX59wu8U6OAzEONN5THh
# DATA Vp9ap3TUWhGUCuViHwgUFuyjGTvha2FCN44AmMRwLNxzXXEYZxaHGkXMeMamfRptCDFcRdDXwrEfrabAZGRR9I2AjqE/L9Fb66W7
# DATA 0hkisA7cMPsM3UaXddWhVGwnj8i1QGXBsDMPK/8IvnE4xQPwYFvwZ7cQwrRU2IniPHHX+E44Gotxxp7+npuE+tpyzcDVMxXOs6Ra
# DATA +SxwnhNnDI5qzl4eB4Orxk1xNiBVSIF2616SyjpSEDWVgd55zhZWK2Vw19hwHx1E2Rhi6XCoWZYNhSTxVpKlQGQuEG7sI4Tt3jYd
# DATA GjEATboUrbMWqzStPP7EPUoEM3e76z4KNoKcZesQUTf5xF+Q7vze5q10C9hLrNOEEZ/gi3fRBZlEKVqWwl7Gp86lTBTbfBtttUI2
# DATA 0GFiOPK2l6deZGtsobiO5XWoou9ORs8RWUBrfhnOxHqAHqH+pdeOoq2jU4y6+I4ZHqzlKjgtZkM9wL4i480yR/HiYhmbvmoNTX+a
# DATA l24K3TZuMe5zK7FDQyUxmRSzbceBOERToqQhb7C1eQ6CWVYpa9Hs6tQd4ustTiPWjtLDUTIFfreikvT1+hbYYBqqsMIZkvhRbx3d
# DATA UGZrJbVw1xeQqLi7gsNyJB0FZVPe6455QxI2d+CjqQmv6lYrcYNmFzP6x5CdvMXzR2iWz0TkZtlCiE/e0nG4b2ztFIGj8pVrpkzd
# DATA 6DnkL40b8R5ZG/nuIovj0IpwaXz3Kl936UKl8QZtm/7X0hLPtBIfkHTuFf8ovYCfyNzawi0ljmCys8o9sd09qwbcCiZhkQ3pr2st
# DATA cMISL5uYD1aZq9glt7DntBbZwzzbK/O3sjZq8HgVcFjhc6RBZ1jKjRS7qltcaAFWtqRilPzcYJZCPxDSpaGgScfkpe2veOUQM9dk
# DATA NO6T1g8xGRqo0SKgohr9VBhmjZ6d1wY9BkD8DGqVumzn17jL5yQfdM6WHX/NZfTXbCBuZ8peOQ0Xus52x0ykE9p7eJ6zDXolKt/K
# DATA cl8fidf3Y/flz1p/bBItoo4obaTE7+EHmeTGkiB9HDgHxRRqZV5BpjaS/lU/0HsJo2ZAoL9JzgRj/JP0P1zCygLZ4DDLbN600CrA
# DATA aMWqeSTL8rI/Pm9gtOFSmEvXIelUvJ7cXH3/lj1kLTMdpRpn48lQY2s8GhWCr1GgngMaSpaPqvE13H7ZhDbEFvAnDKjaLQ9jQLnL
# DATA IYmfVMSH1r7TpBDRH0qwfRbE8JtwHVj18yRkAFC9iS+9efOGBJYmospOrk66y90OVAHD9WpbhuJXHcqNplKgzc87k36HVqM2N7gV
# DATA tol0VeblPHH7U8WzjtLuVKgOZV4RyzvnZKwcCaxU2H1KXNk2ewlPkbrJynZXL/1LsEM+UliXVGLxkTZlL9fqZLJT+ZH9Js2ERTbH
# DATA TdZVjvHv6uPk9LDV8pbDyWRjN+seQn8SHDNHP+q7RefL5s7UEaeiMLy1aGAwOzDFfa6EjlAouVb0NMJg0R3ppDNBPoo+4kw/iNsT
# DATA X9B7rIk7y1cQFccwyV0O1T/MNY5qeoHrxRGIC9gk88YqEx73B7ahCjkd9gPyhQzO997gcswLCZ/IcgyiWZWe4PvMSmiIn0UFV19E
# DATA QaCjxBdOykykx/lg7JiQHScUY8tQvZfyZVfKGr93bVdR+LEnw68BfwyJARYOdtnVagQv6AwZFnhw0QougPHl1JbFDo4sVck0L3gP
# DATA 5s4usMbRNi3/IkcaLRXylpb+tQfbZgupg1FXB+sLfNpRdzgdsEkdXrbFCVS1j8/S0FlKF9UpPkJ3UF1GfELv7Wys7ykX0J37n+7M
# DATA cw9FA8YtZcBwwxA8d07T/u/bl9N1rL2oUydOGQLzqpmzPQBpnRpHtIK2xys/x/lqb3xmip+h61YchwChDdA66ExbXL3W5oAIFfxQ
# DATA uL476mnUKHuJyMlyRBeJ71EHx4pnLprUUh9DrDSR8a4odSUVxXpcGTN7DT+05S64auiAFJ4yoPgc/lSLWb5anGrM3Olaq5fxf1Le
# DATA t1WOT5e2qC1VWB5sPZul99SGvaXglX99vYhz2gWU4WLQ3BrZrn6hAjwUM26bYIlnfSC2oX+jg4PTrldf3vHW769xFk5a2Xnyvadu
# DATA J6LJ2Q+GNgoV/noIuFO5bwdZ1MOAPq6bLAuLm279zdrzXRtsHHXfD6RaN2IcsmP8ad7mqd5AFXukaiIr98IbTmL5RJZPZqQXZazf
# DATA 35Ul8+0GNBYmYCak1AsDbl2OPEtPSL1UFlc5rKUMpdqdDogy9wuFQLYMAh0pF+eDrFrCmYV6l6aXOai23gvdkRuo23yWnxU1m0PG
# DATA OEZpWGdkmB1ofrgM9yrMVuI2bkKUoAe1ebq6utehaJIRk4RgckJqtKVI7hBBEi9J3GCnxGkQRLC60dfoV2Nja3tja6+e6F97Gw8f
# DATA 7X2uH2x8trm7V5WNo5xU8gHwbKK8gEDuOUZZu7UwPpnGG1fZaFwKKsh7CPam4nptFl7XOBSso2cGYE6+jU1agfvwe0BcgiZRtA8A
# DATA GejC4aDUVBoduHiAy0Dys/fKFqPnoNSwMMzL56chpFo5daLJjuglTtTOvs/7o1nRjsQeRO9VNkQB6XHjpfTkkA5RgjKcfUCoB3bj
# DATA ZbYpy8olXypfHKrbeeWOSXk5xdox7k6YsMRyPac9udhHiXJO4m+cbqFSLJArPW8sPl0tFxjWGcIbAksiQSVrSHArryfRoBykiAeB
# DATA xYKqcSP8yyHtFtiuFgrGiIK0XnI0Mmc+93Cl7Mg1AxkV9k95bnJyC2OODLBl/Bh9ZwP5+gm/tjikjlOFHwsfmXvaGO02zkO77R6p
# DATA QJp7KYbXpjYIGueJZmKj2rlnp+n2Cl6b3du0tu25K+i4R6dl729G9ApPhWfr9/aCsh67hQ6CExYWKZlHZ8MSuerNTsZiEcz82Wd1
# DATA pVZMXkaOCEvmQ3UALytOMYiw7T4egRsIxA9vP1qiR6C3cK/02kJA8KQNioOLgWLJcajMvLawpFZthbbAIuwu+tK8PWlqwwhErL1h
# DATA S9GHfdU9DH+fqFz5ACsF6XkLHqHCi+64kk9tRC8nwRPlcrpUlid672UMYhxlJ80RiXQ8aNp3Mn6QFAlQQ+lyUqEtvWWmVKQTQi/p
# DATA ZfGd5u+Qx6V1yzlf/yAFG0X/9KdWIxpt7KCi28vSaGURopLLY/Y3C7M/rVZ+DPdS/1PM0BQv3B+SQj/4oKqBQDlVNlAnTk7lbOKy
# DATA scRNlGJJQXm39BKEKgmSPjh9LokgZZFmDmoWSrDN8ixD6Y6IRB46fqRf9t6xs1HyVcCOO+WU4UagckWSALBGokmMWBUOye+Lt3Ft
# DATA EAcnVNPric4+zNGPCzSGdz33CMnJcgNFwjWkQuyu7PbBcVHn7yqVgvPURfNVRm9FbRRR2qjt3XAE8hI5PAwKyN7Q/82dO4H/2l89
# DATA 8JJ7OQ7zJBtRS8R4VnWFRuMd3zKqHfkZU0BV71iPVhoImcp7WRwk2DdyIV7+Uf8FRsFAj5d5US3Ul+ejfq8gQ8wKGWcnwKuLpNOd
# DATA jAqDED8pGqW36W/ghquavfD9+9J9w/mwTHuOdXBR855jzvMgXLCiMpxu2/AlCFxxk1dkJzG7j3uP7jOGAkqUGk2hFtvAwgCVguZI
# DATA FTdWEgzsNbcxfehIfWSYUHAeNHBpKRMgn4I5xyNOAi+k9PAJpE4LbVGrStwArRrwR2LpByjexqFDoiCsJGPNRSircvO8dPIsu7Jq
# DATA w6U1S1jQhoQuB+b1rtiu93E9HtdUAY8XLW88RN/sjhndciTFehvNAqIvpfPK32RBwv32NnFlPm0+mP4qVA5iPpBe2dyUh4gsoOou
# DATA Of98dXnbB9+7zrMM7XnKV+wTEv/KbkLeIts5bQKaratYIF+qpEj9l5D/kRydcOd8Tbk/5+b/XFu9fmv1XS//5+r1927+If/nN/E/
# DATA Pymn+l1ML5afs4s39CKarVPSl+uf05PBBfN21pNHs0n+CME9StJ45l1g0EU0deeZfoxJk+Fw31vfW3+w/VH70frex4p5Gx2ysWqm
# DATA +my0gZl3BqOn7IaH3laqDpVs8rpkmrQTTj5c39r8cGN3z2SkRF9PeoVWyAfr/PQWP6KwOJWj8tbNMJ8lZnqwaifL5ebWR/obeO++
# DATA UB/euhnpnC51f+MRTcO3l3b3oEftrfWH5AvZ0LlamIQv/Zvtxztb6w8iBZat/GFSmMTkSFXs2bezcW9j89GeLmBqOux0n83GUsn2
# DATA g/vt3b3HHyDgTnrnSm9Em4w20N07+N9k0Bk+bV3Nh1fv3kF0cQIoKfJp6yrh/8FTipO6K2EAd1b4552xeoLitHESvbMyvntnhapH
# DATA J//N+xtbe5sfbm7scARJd3Qy7iOPItwmBdpEmE033zt/8j3YGh9vfBYpe0SA37ducpm97U82tkpL3bjOpTY+29vY2t3c3tol00UD
# DATA e0VBH92ioH+/z/8Uzyl3emP6YiqPSdRKGy+k/Gl+CEe1fwTsOz2H3d8ddOBOuQuTzVcwcxvT6tBCRRm1Q4w4Hx9uLjZcNS6cqLt0
# DATA b9L7jx892LyHGxGzhrc/2fjcUf3HUeBcBDjpO84Ew002o+YqSwPB4HCHZ9PAk0JQ+KLYkl4E1AJgc20LbU7lVrdhreL50uvJTt6d
# DATA UcRAaf70YB43t767/mDzPs0i3JaIstI3anqIxHlQiR6SgckWmjmJHRCAQAAV4dfat0kBkD55QpFD9KKiY4+3dtc/3Giv7+5u7BEJ
# DATA TjMHuNkm9HZ6LBTo4/jNeA1kQM0rCspRwS5oRGfEXnjXR0FCHIYYKtv68vcUMJv+s92gg/7+uwTO1plMo5hN+AIn4SVHbTQa6TkH
# DATA i02mFopWI41+7HWj9p0msNofjifDH3ZmL344nA1+CPRifw269cPBeEp/ZFDoSaNxLfuO9Iqy/W2GQv6R9MLFuc50JFsxOzrqv4Dt
# DATA e5pjNgy5IxsilF1iRSOAmO3eiGTnC+87Z1ll791Nrr97Y4EjcH/74frmVizZkCZmVGNjgnlxx7Q+sFp82Pu9YQd+qrPfKbr9PvyW
# DATA iSrDp7vICVXds8+oDQAnuW95uAo+pAJMELaEzZpurZ2rN7RLgNXZWvzy6CucbCxrSLfK59BIsyy76MRHaTQq/wLQXceN6S2guatN
# DATA jjc5XVMDdtrxaLLAvma8ArOt/0dHd8fpeArC0hTIJr5Ac+GUxV981j+EqSxIV4AK3Bc3V1fnsGyaoN3PHz7Y3PrEdbKMg69XA6XP
# DATA acxelPWteyBeb++4jdZGBfsi4sWdAAFZl1/eZNTxrBJWvgoufpHZ+nRnk1yNSoZg5q1lzZvlgllQ4N6bzyZ1Zmt7rw0fbtyDfnx+
# DATA 4Y6Qkf3yuPUL9xDqe/xgfYeuO6XQ8222ZDBFIa98ajuWIcKmPUbZGRxufbQlkPGafcQPsiDTrTnLcUVj+6TzLDeA/yY/AQGnvfuu
# DATA 023zZ/mxIopmWg3IGjVKY7WaMgOOzaHbQx43dqJ0Ssmu0uZJMdjm/Ntzd5uUusTQxFqWKHfYoe8LHHOz2nTiJWssdxXetI96LW4x
# DATA 0A2bgUT8ksvSDEgjkVwD+viE5qeKflSqi9FMxblg7bgrd1IqnZYqA6/MrrBPgGwAP3FD+cGxPGw4E3LLmx3FaEboN2emhdlL8PqD
# DATA za11IEH4Mmava1sJH6i5zEq9ALJb3jmJwAvreD0usWACBoXwaxEv88gNxjPP56VW8Oka6XcebD7c3AuTKUhvy9IpdI6m+WTu6GJJ
# DATA F8jx2vS5PxzVvSHYv08w7qI9ZATiGrWqv9K/+CP9U39TIVzR+O99vL710cb9MI9DSUCpQ2Ka3ibW6Zodk7USBq5oYaDpRiu6FlTL
# DATA zBff0NXHfamafjBxVps3vI/EbmmYWpDE2P21pgdHqlIzmDbwAkiVa7oTC1KtpApRKkgtxUTXymBYpWi5pCRVlkHgIsIUL7Hp3IVj
# DATA UwOaE0lN/lbYX0VyG6vdbH5YTQl9vpg9ce72CK2G9hF259t6E2GnfM4Cvhnl4rImqGVTOvlaTL037pxhGeRWjP5lqfydoNRAl1+d
# DATA HWiRez1TNqnz4ebu7ubWR+Ht3umuYHC1VL99VaMBA3kyYXh3F5hFJ69WzaLWD38HLI4ashEYVJ5n0bNIARfxnXM80gtCX5GnyP/m
# DATA cDmlCXDm5D78a0OwQ/FJZ0CZaLGNfQsJWgPFC7QPwnuQxRYNVOyrWZPv5Vym+fPOIM0q8FlNNY3DUe+sTlXdG9FrRmyl8CivWMPN
# DATA IAPc9i0MHfmbjEVG0cbu+2176TjHkxp+yFiw/Nlb6Mukgw4oWLHWfdmK7ri6evdsOO28iGqpgQ/DNF5cYR3pY0QzRoqxzmkm4AfO
# DATA EV70bNqClwhdbDTAiktUk6zZp4QwdCryqQhXV9BKU3SP85OOcsAuWPlLuwkL7av3B37AnfvWO1gLzZQSoUanhZgr9qUPByUjwaIW
# DATA SrGj3Md3pNt3bJWX7FLEYAT1090amnERYsI+epMNT2Su+z0K4EKDHjvKax99gv7DqFia/4BrhW3sY2UHrsLZGP9sJasqS8X0L6Mh
# DATA jbWn1LVem2jE8pLDyNMGq6E1/LN6jpv9pPOifzI7KcvnYCdv8PI2yIRLTdpspypEPWZNT+cayDYIpejO6o1bq9lBll2C2NjBxAIs
# DATA SLPHy1SFpi3R5noT4Osbap9y7LPaqMaCfpEe0gdOsPOgR/BxuN3cGGiWV6wQIAbPiQYBsX3NxRBUI4SHjS7IX9gUBucNVaMyPmv4
# DATA 0pjZKOmTF6urpOBW/ZBdIj994p3NgYe5+AQpoMCXL1m/f37udEcJ9jRKy+ZFBuxsUZmeq24D4bm38fH2g/sbO21E+tz4bM/rCc8c
# DATA hnjUvHl1lcIppVrgXijzFm9FnNSbqzfjr6LU42XaORzNptomT79WrAbOG33KE5OTS4Rs04U0nTsb//YxXC7vg6T60cauER8dMJhC
# DATA dqeHEYCecUP0MESVGMnLOqZTb1/3ibqPDD2zK21bpeRka4KpE2/SjXSh0aC4Dev24MEmGhFDQ76moAdMEEoNRZ6sr9ItvgQS1tRU
# DATA TRE19gms4A/Zuc2FvNsEC3pwng+MOox8EpkZkf0y8IXACWuqI2CkdeuI1MltRQEscjX15E9no6n42maaNASHxsRn5xbQXwVdEhxe
# DATA m8QqKiWJWWSvaGvqfLLhuqyLQVDNFfPn2UlVhdXfX0KO29nYQrpgi3GxvcPLR35cet5hLmCJpkp/zY9R/hP7tCyzLVN520RDKUhN
# DATA inC4Mk3EfPXJ1vanW0xZlWTldt7ab8W+qv5Abz1tOj0bdm1FmKXrakV0XYvpKL4x9XeguSBFEg4ppnCI6rerlDZ2PCyL7IHS5gLa
# DATA 7E937ME6IScbn9178LWruUX1g6EqJcpuUf7ysOlC4r86GsyKYxfDqGq7uBYIT7fsq6L02gU6aFkOpgU9x+1DdnvNCgoQv498WAA3
# DATA apOrRUtyRCBFayPejSR3K3LYUR1Y8qJVS+tI4JtppnIQZcENVvoBH5z0uzK1dmdKdgGevtGkQ2nL6QRYzqGW+yNN+zJiwqKHaQP/
# DATA cxMYyXEuqaxkO+ra6v6MRFTBFVq8xY/yHJWjrJ1iV1b/wgy/8djz2NdCJiyKUUy6bYcOwKEspu0S0mAoW8N+FdAAIb7cZomxVSLr
# DATA dTm9E+RF1JDgTPjbM21qBL9Kk6bVMZm9uAoUThreI3XiWInt5FFwWGSQvBoflyev1naQSd6FO6QF/j4dTUk/x8GYiBQqGd2kIbgV
# DATA Winb5H3TvVFNMEp8TCRXCjTGo3Et8za8KuuGHzksybHXLEDGnBXk+ksPTCn/4+++Vg4oyb65UZUo3OoMJne2fvn5XWRk4dCjScQX
# DATA SzXupRyXjaEzjnsu6KjIoiW+m4Qe5s1Sj7O4cLe3sxGaRv0zhSDvNOxkhUdCCxQfAturuBRZrOKJyOPhUTnIYP3nuWID6nd7OqoJ
# DATA 0CWGb8Heq2VlE1jtfkSL+SZeWWUWoDiSiBkYrajOppGaENy6HnVW/r06yup7kbhoF6C5Ov5lOY7JAvarEuOihYTrBUAsM/1qVro8
# DATA XnITGur4TsvpSmnpXv9pXiCllqiYRnHcuf7urVp5/V+HY0UUQ+YNnC1i/7uAA0bJ2r5Fp4wr7vKQD4R60B+O6Ag6PhH2F/Aza871
# DATA mF3ExaH8HJo8qW7PKz9jhqs/nt/HQwmpt51LTuC+i9B+t+qmpmy+g7CsD9XYXCi58JtMkDk6jdkYfdhq1PD8j8zMLrPOeIHvWOGl
# DATA J2jta178xVx5Sjr6jXvyvM3RB+yHAO0M5wmHI3sArlb8V83O1BRVE5SKTRdwehAJ2SPZ+hKn1G0iHmWZ3T+tryFUGFdho73YbQhM
# DATA x7c9BvDhieuO6dL23QtjEDNX0URondAr6RvrDaS7sXe637VLWkWf9YeslRWtFilmSa1lbHb4Gu42oe3ucnZU85gap4c+9hjhDPjN
# DATA RYa4bzq+iLXQ/yQI+tHaRiooE3FAs+Y+ihiGuIAod83cB0PQtjLng4jNrLQNWg1vvB9vfBYOlMotFBjCEQN7RvVptNgiH/WHidPh
# DATA 0MgWM7BF7PVUXWXnqcSFjJp2zxdwWkSGk6Mb73gwOkMMspgG0ryFu4yOnnUkYEp9M6Fg2MgGXn6+pjJTuYokWxfKVQQ+ThtEfrzI
# DATA kjBaxXMNzjHzH9VHW5b/vqh1EYeaBgEvj/IJoSGKL0kJ+nOc7XzwePfz0GfEudXbsq2NHFQlVEd0dLEZsrURw2kkpabEop8Uz7uT
# DATA afCWH1OYNMgsrus3v3oAO+ODB5inZG0RDV0AReVcLRbJ7gHzYv3e+iBYrGqI7oss0uVTiLShL4SpXRvkRxgF2X96PHUZbXFWNJAS
# DATA A605cXIQAYOdvUizeN5xBqLqH4oWmGEOGvfuP3ggCRhmRd4muAMLMudoNhRkEb2lpAoGcIQN0pleh21FoW6qk/qrykToTgONzuQp
# DATA 9Qi1cdK3bpswGfUvdP5oj60Hc17P4P2B2wpiv2DkfcupJNSP4tzT/RD/aCtdr3rLa4Kv6a92RImqWqw5FZBgLCp9fMGpGetONW4p
# DATA eqOKXefs6qVprQVSu2eND1aNF9UY+qgAhvZqKPndz3c1jjzRNP1r+9HW9t7u40ePzivWkA+GHJ5al9xdUfMHfFQ/MSYUygvADpKo
# DATA YCmmcDhwphzttXpvdqJiLrq8pxa23sQ0w3HfjA1Ur6zvbW5vsa5l10qZvPAhi5yRuYer9PTMPUHR0azvbT/cvNdWxmTgt+3HW+vf
# DATA Xd98gO7ktk/QN3LcFj1ywbHjZWfFDP0ZHD17w2Ax63e7xHCkj6JXpX3MxClYzllYqVva3mvyyZoPf2pCWquOY7iqc4+RBo8qZdBk
# DATA yyKhMnbMlkIWe7n9xOYtmTnbKOCdRrEnXVFu0Q1/ndrKXO59okkGY6kQIp4lXrqGT+3CwoTCAl2IQg6yqcFUpnq5kqTcWpHi31oo
# DATA xeucQ29Uey2rEvKl5Oco9vuVF2JYUKWN94i8XzCE+4P1e588fkTAplUh6ZxWJxDW4yqAEYIsoqUOyB16npHzlfVtYImOqgYmnVN1
# DATA zS65Izi3A4PT47mNVN38wxQAVhJjk5RD5wUwzk/dHCQtZwN1Jt1jtAs0y/QPUgD6aiP9VGgk3oJOwXRQqxDqgkH3TesSBMUoUCnI
# DATA pd50lGoId1wZTkk1RIZ7rZVD7Dhd7dsX9VAdoSaEpuwgSIJbi2oHpPR89YAUzLLFNQR8YlNbkjE7y5wC55LMYQz+NrQLlxyOaOks
# DATA kjFDb1iPFmDUgH26idx1TkPySWKLUfLIxMyTuoR8uUrVsAmLP3gqPBPbENNccHjlBN1qcuewW1yknkxHz3IQIUeDXj0Z5qcCIloX
# DATA FmUjd6h1iJG2JZNCoKTrHNhtNe2IeRaLMIjDvfw5zqn1jftyoVspzzHpwz7f3dt4aMmAans4TcBmqVnoZegCRFNkuTV40fRSDUX7
# DATA r666kT1lK2mpceJbWgesREu6NFhrrTURbSZrio42K+lZPRC+bGLWjFAyRYmbtGXCz3nvN5M3OUrnme87pPiT2mfsLOPw0PT09JRD
# DATA 2HATAtmK71QsAC8uFscsDNGbX9oX8LccIZGXJIsMig32bsdEEIOeTBvIU/kp/I0HzplCLLP7FmbQq1UtipztlA83PqA/zu0YLL2b
# DATA iDcrN14P+fBacn3eDOovbGu78tdzVs6GIWTnziiwE8tER/1hvzguo2eOHlRuEJbHbH6Im9+Xvmjn2MmFngZFHOdAKhGjDFZqqkUo
# DATA StB0VPvoUlTi27z7ZTSZk9yAX6mOkJoEaoiEFEtWQi5XV1Pj6x8X60ALs9KdWm9ohioa16o9qaLOs55FIp/5RuQyGjt6URa5bvZf
# DATA kDmxKKIJY+ZtJa7m+3BChuQrV7pnbZWkFA/Nf+rFpS2AUkG95Di+udjN5MylY0K1hGDVLfqkJXFDTt6eTL6A2Y466wmphMMZWrG4
# DATA aBaX3a3BHigEensXxCT38BIdk6YXFOjjyH6+hI+rcFBP9A9ehIjIH50tXLwFBHoqVnqJ4EVe+BYhxXWr0bgrD/DOUEkbPTVV41Z1
# DATA XuTGsbezvrW7fm/PRCspgPOYQdxcakgqLb09uVcHqYhVn4vwDXdjLl1EGI18arEdIyIazjKX6+UvxiDKUoSktQ+CxNrOogucO188
# DATA 8dyoSt5wXdqLqEfmXUS6swnpsFpvJEOJnei54k7YpsP36vLbLH+mDJOY1QnLa38SSo4Qn87gGqq6r++T5rybFDYD2ixm3ukNzUxL
# DATA dWCu2p/n1RV1OeukRXSWqgSRKl2SvTscMeACKgKpq6fnXks2WsFaSpwsPfCk/5SCwdyj5X665BrFw3FxLVn1pr/gbd+csae5I8ep
# DATA 5cVZ56RVMhFRO4i+EclI7dtQvI+X6KcRG91W6ol/AHxROn5M8L7hjVI+8HZ1+djNtoxcr6mrptGIjEvybUQYtXrqo+6ViqOBqZ7b
# DATA 13W6G/cCnbQoUD08DxW0qB49MjRmmnd7u82ZeGuJKjQ8FxlKZAA2CaQOLsZVxDZzb/u7GzufY0j5hw827+2lWRXd0sOdf7zCYYUr
# DATA GS4O2zpLSJY+7bpPlNFIPp5LLSsH/E3yRilwRTMcN3dwORdbCH02wpvmp91TUWBGlqg8oqKNMKVF/ZmVCj+2sY7m129J9UCua7aF
# DATA 0F8KufS9lDuIKI0U+4ztXaPfSdKn+TCf0JaED9U58fQ+2lOxqQU27bs4Rxg5V7dkuCRP+50BR1ur0+q44cjD8jg07ZIRj/q6SJyz
# DATA 1jlcJNRZdfAtxXo5ahoVY3Hx8C42f2gGIZAB6HIVC9w66k8oyGSICZekhO8voez8VLQ8h6+3KP6XBl3RBtjAa2PYdLX3deAg44Vu
# DATA cXOLhm7FwkfeEAY7BDC+yzZBJ7LkCrvbqtwl2YIDDbR5zoKj9GTNbxAYJfotTRYrqoqFhC3WI8fQXNYxZ+yk1FO/AmWc7m09BNrL
# DATA 3nQEsXDhReIAqnwMEZQtnzyP+fK6cH5KZ+AzVde2uFQyGaKkzMIKrRBdYQb4ZoY56lPdOdSxsYyKBgSJn7cC+5hxRKwhb48d+AxH
# DATA nmnOZbMMyW4q+BzWDcrH6milEyCaoxOKD6GYcwUOYF3UbBNkJaoHRo+jwlGq0rTpcDQaRFzhVSeMWkw/Yi8A7pq+cUcDAjTqyML6
# DATA KIQD2tjVIHVmzRyHHcfgZs6GUeVEXMzlMmZKL6q6NuHfgfYaZiWmuHZC0Hm6TZyL1Ia/fclAF6qSKmzCFD2fVMq+yrfKPaMC2xDj
# DATA LWKPLVHOuYksWfZqv1WWRcrc/1UA1PNc1D+LGKt0p9R3/mXFmuQo9V6AZDDCRkAx9N0rGs5lkwvdOzdgxqUJViHr+YFNJqwi8uzg
# DATA 3I/1sDfUpTfQYpvoQmrHCB+IXTMio4irUMvF5sU7z9q6yP5lKYunCN+icvil00BZ6Nv+gevSVl/sKx3pVyE81P3P9Rsn/K+0A5Vb
# DATA JXbPx2eC4uRMxmWmugI0ipG7R/0uuxH3e/Bh/6ifT8iUY/0UNCnV/dr8TWKwO1EyxSdWda1WyMczo8gs8oHS69cW5PcevWH+L6kY
# DATA GzzEmoyU4c00y2xZLJO+Um+cm7vqURRa68LwWjb4pIOxpdqxMLZMbP+zHCUIH9cnsP9HOGylF4Avw/puQqIkClOCuJ9dFJVy2pnA
# DATA nYcCwLHfK0mAlyGsjAtqSP3SDtjwRvSJ7onv+WoguG7edAcgEB4Gt+6ljP6ajQIkgIVAeDl599O8MXk6GB3W0mtplp3XEfmvNeic
# DATA HPY6VKzpZ4Crq1wuPISYrtbHUBnmohgL3Xkq3KWcCNem3sYm1rWpZNt4YLTEPDYVrKBHBsuAPh113PyNcV7Wujhs2b4ZDil13H70
# DATA DJX4/iyivIv6/jiGCq3HuRLxEVk0+NzWhl/U0bHtWDCtR0EWSFu+ErrYSy05Msp9iASmchOKimMRz7sy8axs8znSV2RMRu5SM2WL
# DATA XQpLkZKAh5c1LljXqsW2aa30fhaFZg+/LvdDiBRf+Gb10cbWxs66ZVD+Wi9Xl71/GDu/1SMulXmRFVLUihuxG1UQ0wt6UKjKKEzn
# DATA QvEV6aJXH/Q9Kr1pZs6lsqpc3EOqCtJHexK0H21s3XfRdY29o0RKvohqJzRtRDYsjW9BrwmpaaFxmv0dIYVisGZBqNwmH3NV5Hnx
# DATA PEec8erCymSIfFs9Q39ablEN7I2s4UKPem1vXaK+/HJx5sbn++mYiCW7CX+R3Nf2aqkx+9cHr8dOe3PlTROvtSgLk01jLJF1rw/a
# DATA e9859NV8jb9/Q7WBqzLwptG5eniTVuK4THU6XM4M2VYqEPR0wNpIQwgi7HM3/yjIixNylXpKfzfWJ09nONmP6E3NgpVupZvMwJPD
# DATA 2bAHbDwB8tcZJEhkFbsoiDCOZtOE5g01X5iBAftcNHQiZKwZEc3bHWmsli4v28hsqLlsPdKKhLIvWNqsLGMhscAkdGBmtJq18jue
# DATA veUJu30u1h+RgJC9dHnCWJiYwsapbg3n6BKfybZZuIOKPC9bm0jxYYJgk+/oH/yyoA2TRdOL4+sGdjw4/3yAQ6UAOVvQZ9LxwG2H
# DATA XjrZN41DALyJsRe/jBJD1W9Rklda5mTYHE9r5hXG8qcz6EyRWLuTiGJ0Kut67+utgL3w9mkwT47I6U5A3ZmteukkyJuoMjW088+f
# DATA ZzNni82XPznyfcdMYS+ZDeFuhjOJWwarnhVAVUvmxLGZROdEGU/ohzFe2FugalbGkz4cCQuamZteBJs5C1jH6jxDVwQ5JOjAy5RK
# DATA CFOhv/HSH/YH5GK857YQiaCYwnV+EnRoDUi+Pq46vQ0q40xKFytBgD6pB0txO6tTBaYNwIsr4RO126TqardxNdpt8VPAroF8O60R
# DATA z4EJ+6Pf3/+QO9E+UlrKxvjsbbexCv+7dfMm/Qv/c/69vrZ24+aN99Qzfr629t577/5RsvpNTMAMUSqg+T/6n/N/fsa4l1dZzXW1
# DATA uVa/SiLL1eb+y6v93tXmVRIQp0Bn4MhdrV+l3Brw+NXfvf7R67989eXrP3/1i1e/ev3nr3/8+kevfpq8+jJ59Tv467ev/wyewZNX
# DATA X+Ffr7549Vv42BKcsIr/C17/8tXPoPCPSr6qJ/DvX0ILv3n9N1Dk1a/xFTQKRaHKX2Fr8H+/gqe/fv0T6MaP4d+/hQ+5Rij+29d/
# DATA DS9//urLBjRPqrCrzZdXVeYX6MSdK70RAU5Qqo67T54M7+AfyQAktdaTJ1fzIfzn7p3jvNO7e+ckn3Yor1KRT/ElaeHoPb3Bw4+P
# DATA n/fzUwRggj+VJg4fn/Z70+NWD6TTbr5MP+rK5rBcgNCYt9ZMXcfT6XgZ+cRz/PQe17K8i9nW+tOz5UejQb975jUgwtxyMekmT9Ii
# DATA Hxw9SW8nPOX+w+nZIPee9U+eOk/IKa95Oxkdfh+WX14Ngflh4cNOkS9DX6xHCP+yzOKaeRrOjrUJvP6vJ8/7xYyk52l+OBo9SyjJ
# DATA DkjLT4/xbnMMDOl4NOgVxFKnxyBhd4C9JsUJCuB8KcE82Qnq1eE5sLeTJO8UaAiZjpC5NpLd6ax3Rt+OJr3+EAGeBLMWBEMUzU8Q
# DATA epJ6TVv97iPUmaOYdIR+KskPk3876+fT5PloACLknRUudIc8gyb5AIfR7/LIoLtH+HulU8B+KVbweaN4/hTfkWyKZU+g+hV4+M6L
# DATA kwG1atdEq1Qc5/k0Vh8uQaNbFBf8jCyK6jNeCgTrD4p8H0vgBSGf3L2zwgXhDzoJeEwwSSFtEVIm4ec2qaDa4bAMoErq07P+2O7N
# DATA t5ANYqFdeIGrI/vgzkqHTxu2an1/iBcUZzjGiIjVuKsCdQw7z0HW6XeWB51DnpaHKH/B4/7Tjmw+bKGkvu3n+QTPMdVllSpg//Tz
# DATA QpfbHXfwACfy3C+OW1CX3cH9eDqaPKO1oaIr0B+ZVBwwi5g9/FTNzx1JKGWmYoxWJfyCKdPa3b3jDizhGGVrHToHWxz+Bplv2IDq
# DATA 1+7eGUOxPMFv4XicJced5/DH6DlqiTFf4TEdAExASa9xNUhcxZ06aiTwLVy/yfEOJHo4bVM8YmejGS4dfqwUXuroQqvju3d6/eem
# DATA 30waCn9nHM6mU+/AuEvxAQirqpnDHO7PiOwrE+3VgobI0bAHp9qpb5FFW4G+4j7n2Y5MuzzgSb9+d3uSjPvQsdkYJglIy9EMJmU0
# DATA GuB0X8fpvtcZdGdk+DwajOgWkXfYkzwhap/0Jp1TpDjoQYgzDOulN0fSG+W8lL18iriIcBMBGXiGZws6jhZmgsghyKTuCET9PirT
# DATA edYvsv/0eFdww929cwRXAtyJY/dEwe6ypwK1x3zbwHpNxiuoDwreVWvvdMWkT8Nv1omy/3HnZHwb5f7nne4Zdij5/36ZXKj/vGqq
# DATA 1ytIlPA8CS8Hpm+a/QO3/wO3n8fteVtegsm/ZR5/ORY/n8P/D8Tg3zJ/X4i9X4y7fyPMnXekPXzN0P/7OUFE8OfzTqD0oyJXHHRd
# DATA sU1WC0KLxN0V/7SHjHJNxwxzdCShljB22FaknpElkino9ifEfEkR6E0ETQ+JNIoFF6SWG+SdCSUNOAGmDTtrUCcGDIPon+S95HDW
# DATA H0xxBEgfCx4y9PRxgZ+QtKX6p0aALRiO3lXyQOELBCwOjIaDs0ayOVUyXBezkyPHx4kDtkUaa2MeV6JAp4cchtSU1EVclGUSC/Cs
# DATA FwUhJiW7ef4s+VPYK+gWpowUx/lgTDov7GTSOTrCVUKBpHOUT8/0CD8fzSaGR8vQQNIpkslsqEXNQ3SryieNZENSGuGU4jhmY5RW
# DATA UM5UuxD3eEEyDBTAZA0jFJKAPBRYpjM4m/a7JN3A2PLJFH0FnsIQOujHoZzosK7ucd59RqpTMhGR+tTpzH/70f9RyFhRW0z+RUV3
# DATA NIZ6SJ601qyR3MP1T8i+T9gaMLAzHLnUhV9gV59jE/kJrNSRqpQ0t3DWO32gRYO8TnIg5ktBQZnndmh6DmdiSosN30AJPSMJhSDI
# DATA xhrfvT86HbKYhxPJPmxd2DHoG+d1jfcpFylQCIeuwilHCtfNeaMfjwpeWvRenJCI/yzPx+ZQd7pdlP0HIzwM3S49f4oV9RGLESGe
# DATA aDKBe2A9RSPZGlG5Ga0aFM8ntGQ4l/pEYaVj7PBxrogEbJ+HSG3+f/betcmR47zz/SrlkGV2iwAGVbh3c4Y7vElckxSXQ4mxIfJF
# DATA ASg0SoMbq4DugcYTQUm2tRtyHG34RBxHOGLXsRHnvKdk0R5TIhWx/gLdX8Gf5Dz/58nMyipcGt3T3XNLiWQDhaqsvOeTT2b+f/Fc
# DATA kkBB282FcmxBlZuruWqtulVGD8hYRBJPKDCTFQOevOQK8l2KsdkAlUJGBPv++tLBeDjIQiWUxPoEaz9EFCveG+h8ZA8DiiTBuBhR
# DATA 36KqK70HJ8X4N6lSytq/9DRnt8FmpxnOjmbyjRn7l7H1r8DUzxtNZO9/72F3+oDMl58BlNPlWlqmK4/w0EOyeKajUbkb0Vw4niYH
# DATA 6ZiCHj5CuA/HYUK14aB6iJWSowSun4PjMNkrl2fhLEr2D3vTET0il8gu2z9E/3Xgt2YPbvmVZsOTXxDW/iH2s1OXf1I+ScLZQZdq
# DATA 4P0ypa3/KHwowcQTaiDx/BAUgfICm1TJ1ovK08GAEnRQCYJo/Cg8GCKch3xPH9QRbiRlqvy9+xNquwfB7MEjqSSleDJbzEuyD6yE
# DATA JzDWPOQoqnfpOyvy92E/TmkYXtLP/OrBKHpwSKPF0aTMWwcPehHg1oc/pdYZD5Zl1b70ZZqfktGCcfWgXp89OJyJcXBAOUF9pudX
# DATA fPw9lBI48GcPvJSmNH3Pyr+VjEbnMZnnc5rSqy+r0kzCfrxI1c/ypUQxkPIon0icmo3qIU2lUgpnNmVK92EhGw8wgVF5UjFNTOdO
# DATA duWhFU3qpiap7LxaqQ4qqJ+whYpd42nUv43F688eriSUk28HIFVMBXFAJYNRpf9wOgt7NBs8qDQaOjVqDkiVY0AGQlomezDGCKQe
# DATA zV/kSlG4JlWkcFFXmOK9izE1i2X+6kNq2qgxB7VCofJdVPflZ12XqWgeSTyov977CU+ReBinVvnZvnURRTn9bH+lDvNM+sCvVr+b
# DATA q3RNqnQbahdev797O86qLmpupWVVXF3ZajoRhfiXrIsSfxXdgJrmoYoqf5ZKXF7tRKjZldNhQl8Oqo9ywZGt/tlDHbnqI5MhVi74
# DATA 7SqFTZUt/ll0wJYTDVOPeH5k2vdREvcPj6gbqtQ4ZblmUq3K3RVOknlmU2fAwbQQSrH926HWKdQB+A5U/g+3lpFOnV8JGjpUyUCK
# DATA V3REo/hDO+BWtWoeqXqVOj3yaOiXhkFpWCvNVBdenk9n9PjQl95PXof5FcxkCagEPjTGu/FsL6jU8epSs9I4Pik1KviyTz16ta5i
# DATA qvJk/3BElhBVCbhdEQH5lboEZniUypVqrUGPHo7DByoNfrM3PFSR6k6pfY4poTWOdLBb5HzpTks1ilrAGY+o+e1zokZxCRrIzvy7
# DATA +c01eTO9xFO5TiHWigHmn+SW8QgZrJPWbPWGj+LxUSk9PjK1hplrh1Z7VRUkXMynj2ROXOL9CjKiq6YCMJ0fVKkilzBh2sOTXtlr
# DATA ok83EZFByg7p3LpaHLjYXU5j//wkiiZck/1Ko1CV/WrDdCsm29bV3EcV9l5IXrYkL+uSl8FqXupcC6pUIdaOQzSXyCeI+wW2HvAf
# DATA aXiBGlr57yN2h5ybC8V2uuntXigjl/Lq34YJ/FnR9DgwlsphoVk+qsAb9BAyDXzjIH4Q9Q9/VmYfDKX7EI2y7KOUD8H2oJxGRm/o
# DATA ok23gHRyyDIEPUQoePJRhUyaqe4cy0InbKLs8r0e/cfsfUPfuxhP0gN/kHj076b+jRsoh+9VyHKg13BauYvVZk1WpPUGNQS5exAf
# DATA LZLIGJLZ1V7I3lArnEo7SLL2iVRV2vxaNZU4vy60C8/70kYryuAvZE2jmlVrvnt9nVYPc4eUj8LOjcnOVOq+V7q/hh1LfpFHnWH+
# DATA Lso6lNzDHcoyiWY0K9yrlaieU6HsVUtUstRtZDF6VOmFSf+hNbJYo06Th/piLUwXyQCHxc+xL7abo/Jeb3aA2X+5N4xH/dVk8i0V
# DATA uM9LlfGCJqUPbQOBr1BA+N2uPB3JwxNs77etgc7aNrXefG5QJ1unf2v0bxOmVaGcuH7mCoB9dvnmssFQNwMMAin0hpLmg8l8KHmy
# DATA F0z2PZ2WTSURrFptjyrGb1qs69QNULLQSZhbPGUNSAaagR9DK0Z9fECI8FVag1yrjbbNVz178GtVcZ3SE893qaOUmarH0d1LrpUw
# DATA PudRBb4FY+0F11kv8SZezFk1EfXYUhHz7QItMFjbAjks2VT4MNdZibln9/OeqnNb6oBKGY8f9XUzSqst1KQ7OhnysUz0Vgc0KeNe
# DATA VMfogJIyX5o08khYke3vORu70tBWs2p+gXQr2he5xtKu26mrHuKuMi/gqLdkfsxR/HAHc6MwR6Geg+ZNcS96aGdJcT6mm6NuHjLu
# DATA VqRQaHp5ZBlRJurVHYYJedYLMd2g+eAOlSRXNzzzLcA32HSrDcIeU/L9tVfdzUDLx9KbWQOz+imlwX1y9LDgN6AGEh4VvSNi2m6p
# DATA m6aAAplEJvk6026uTio3NM1uWLBtdUtaGVsLdkGxCxeDQAXpyaQQjxz41jzLr3NPKU0hy+ii86YfpsMon8E/Gcb9fjT5LNeA/kxA
# DATA hOFk/oia20PjB3vAprs9N8L8IHtf/Zymb2dle1PDLrjdwsnyBG7oR1gbkVIehON4tDx4k0ysKY3LpU9feS/u6j30708n009fKY3p
# DATA D4ebb/OUl30ah+NRamVTsHt9VL6UhwWvVNFpVbDX9Tu93OyWm7CaRJ3XXA/zoyPHOFATnyzEmj3crzM6dzAAi1W+ncXSan1WHWhg
# DATA fFU35NwaPFPZzT9JPXbmrS7MRDdUh8osHo3KyfTkfCtb2dTzaGZKXXej9ewndOKm/ddVBz2HC4/DK7aCR/yTLjjqIkfhLCWrRH2w
# DATA J9B2DeSBeT4szfsyLeO8OEBscuPoTpVxvs3WelShGEQPuSeXDvzAv1X2eWy0fESW0SA2w3Qxny3mfLKhmFkyp+Ld/mUs26yxZnHM
# DATA LZxPk4d62F1ny0qN1h2dqdCP/tM46sfhnmWiNalb23+40elgexpqTfS9yquQby3KJlkdnbiyyGkMTHclm+w6w/PTjfPPQqOsYeZq
# DATA Z2V+PmmcLg3uq3ludCFjTBurm+Njv3z9FLKGxYb8DHHHbFkxGDZPy4OB9jE2LCtFP3jHnkvZ1TMomM/ajF2tF/Ua1wvOw5K2cjfG
# DATA h90y4nrhUb2TFU5uQhGIm05NNfPDw+6p3zm53Imsmf9wR05VyaR7xkuaaTmJ+ote1C+Pp1ws8pVax7o1MQ78e6XvHcimD/oQDtBu
# DATA wkk8zlxG2Th/yIsi8ZpfdDTklI9ui9IMS3oxqujwEPuYS1OZH5bLV1bqrF6BrQA1N+zS/PS+mW0Ub3r0KLdiqHdtYYcg/fEejEcT
# DATA XvvEvryDW7dOTk4qJ7XKNDm6FVSr1Vtqgxc2EL0xfYAbq17Va9bpH172RY33ZAMgfeeLnnRk2feEn/MDfB7QEMR7pmrVWr/ewcbH
# DATA O6+x7AnvFnrfb3p+Z1gLjts/COrHfnVI/23/wG/+LPfwIBjUBjV5GFHMr4qmNEJGT57INk3kaTLPKZiO1P42vjHbjEUVt7vEL7xv
# DATA LttdpzY/mav2ovNBtqPH7AGI+rwWvjQb8Kws6VS9er3h1Tp1L2hUR7Vq4PntWrlWbXl+vZbPmH6z342qq7naqnm1du3Hfqs5CgK/
# DATA 3Gl4gU+PV9vH9Pc9BN2oBvmgosHA5zzm6cJ9Tv936o1GtRFlF8um6GsrL0Wobf+4Hvjjajnw63hludPhyKiIeL7Uiku+IQiqXlD3
# DATA j/2gNvJ932u0fxx02j97v17reDWfqk/QHvnVVrne+nHQbOeT1+51ojBcCbLVoFzpDP2gOi43q/TPMT7W6XKt3h76Pl1uNOifY/pY
# DATA iHm32a3WB+tiXt9YU9X2RaqoBzih+FB5gg9UDT/k+f2BaiyHemp78J1mo9mt4YLxPtEj/L9DY9CsXgkOvhP5USNqHSof28F3Gp1m
# DATA q9U4FAvj4DvdQa/dwxPsdqaf+81a0D+U5f2DT1+5Fx1NI+9H79J04eNwSLZn6S5vH0upKyynURLjWd2l7XQ7uqcKdluSyZR16Qdi
# DATA TXpB3uncFkPA3G5GIzW/+X5EbToOSxJ0YWnusOgIg3FWalXqxyelljjCOGC1U26X6f1W/xbNVPMhFh3ltpmnCmb1Ae1Dz48Tubtm
# DATA OatSTE6+AeNPL8ZOoocXWB7I1gLEA1gwi8RpVb2YcePBRVvciJH3ClQ3GrO51JZWknaecac8eyt1jM2G67RUHq229Z+iqX/6Cnbv
# DATA UScR9+a8k3zCGyC9P4dwmXf7jtkCWfl8ESXLe7wvYJrspfvWvebmu0kSLiuDZDreW//c3dGIHrWeVXv5/jJaQuRRP4MWXsF2QIot
# DATA zy29V71PXzmwIziOxjjlLYCz98PZHgdqqOQsnHw/Wpa8QTgaoXLvew8hHED/lQBEkJ/3lN2TSIB9/S5l9Z4VqVehdbZ/aPjFzHGh
# DATA ly5GI+91b09iURmGKV62T5fUFQpKrhxYETjwcPRTNA1Y1v/Qe4Qjz70hxUq94SIh4vFHdqr5cL4kW0FpH+rHU3lc/3Co8iKX/nRD
# DATA +ksSb9SSyVE8WGpAlskWbLFZk5YBDomvRjJc7mHyvG+KIoIU7p/vffrKd8Tz++krFDREi6IRYLAV3K1OZ9CN+HZYCHI4PdkYphij
# DATA Fw5zshjvxf39LDUfLMbdKNnjMD+FvCD9WtG5mXu0rzaR7oksHAIXXQx606ev4Ostas7x5FAfc5EzLq9ksV8kiP6PPnqvIjsuf8jH
# DATA Q+g7VOC8N6DF9xOE81nJe4iAH6Ew5NHQbkjy9NujiHU3Pn0l5GwIK9j9B+2bZIRvOr5oTRRjXOqN4t59alPYevpxPI6mi/ne3j7a
# DATA OCKVRMdkVGSRonBAmCf7VWWFRAXrG7oUMJvAy+18mk6woXlvMEHCUTZ4gAX1xhAMefuYIv2e0myhMNJFdxxTQZa86JiL7Q49xh8r
# DATA UJ+hv2/Jxqw9VdQcEE3HaSr0Y3BC4vlyb5/Cn+CGRyqqf47o/UQOXITH0WcUyQo9+HbYG+6pzZ/8ohEZzWkoonbcu1CE8BXx+cln
# DATA 6o1/Jj1gnPLfPb6B3qif+8lnupQo/7E7Hgqg+xK+XF+yZibfX6FRZbToR6mKRtYh0q/0PrNJbn5Xi+ijhK2tb4jaPW60e0vogppn
# DATA 8pUf73ydKuY9SQ51MPIZ540eHeqo7mWPrykbri94n07OVWSV/rxDdlAC5C4yqmlqu3eMWIBSfNtbe/uB95NKhT/3S+vuMAVFFnCK
# DATA ZHI8uHu1EiORzmURerfsGZOtZh/6YtbXm8lzG/hVvr+htr2v3+N+KM9IWLylPVXb2XEmlAyK46jCLfyR/Juv3mbBK1/Hpw+yCs63
# DATA pLrY6CeTKebhzUUoD1MZmlBQiAhkxQb49JV1O/nsaPHvEjH+KBHgYpDgs/ogv+ueWL6tq6J88sauo8oEydR4LftlW7QPVFw+hRTo
# DATA mGwPqW0mCptqzob81BFQtUd/JftuckSTQZg+HpvxnnkvXSzUMt1aNtSrQ3OgYn3NQrXJ6o2qOzp/YK6aEZq/qZ5cbqBRn+ZWbIzx
# DATA Lfp7sbuXpvmuaKKa7OdMZiVkDvl1yUXvr/6KYo0KQf3XeI/+TN+bnkTJm5R5eyaLqSGkLOKmX5l7mqwkJJzrNU5M0H3VQ89qEMjU
# DATA fKWjC3bVYPFGiADRdbvTzMcmq4mcln3vL/7C29NRu31bxwSR4oBMFTD5dvu2SgrqL26RZT16859xFKS58cd9Scurr0pBKWMHK4c6
# DATA +/lLZu7g277ckQUr+YHesZqNSErxSMoQN5hA5Ld9dU9h+JCwuJZyDKOUBw4qeV2iaxojtyO0RatSIDmmHLc24NxD9CLEUVVTymQd
# DATA yH6+xuFGZXHs7d++wzbjp6+8Yw6FoZm8ugez79NXpOlR+r8n33kOyM19Pn0H2+r2gv1XkeD/87vKp/S/yVt6ljydztnV6oVzz6cZ
# DATA y6sSAB82owDoofXvIePpVv7W7F0+v+vf/8F6UEdoh+d6Y2ncMgPMDmS6g9nuYPZ5B7PdgewX+kC2l9turM5BP9MHtY3njH/OnQAc
# DATA Wce3781YdQ8jW9wH1kSf3s5u523FfE7u2TrP/bycajxPuMV2lHL8xeN85zXqaYvNUC+SIRpmpaIt613WCp5cCEf8LX9Qvbh4JU26
# DATA N0XmypuWk56OhvJj3/nhytoXm6lkDxQO/lvP8BdOB2fA7A4X7QGVO/RgqLxgDyXzJTYVm+dnohuQDkM+EatrlKc2XNC0kI8jL7o0
# DATA rnnw6nqYg1CYn3M8eJdSPE0q3g9n0YTP+Q747D49pA7zc2X1KKwhah3VSU+2ITDwCXfTm8FqoIAmSjdgR+Udr+Dj1joCfJ6Yo03W
# DATA AhnZRziXZmR4/hLHnFHhcLqbyRDehwvj7vUmuMzqR/KOmH5azGA2pBUPthT/mLJJNR3AyUMtpg9LTTUbMpenLAEwWCRkRSxW1RBe
# DATA zMO2JgRnvTnr7TzrLV/DnL6O09e5qNm20UC8Lt2de9jCZslB4DXwbUI4zyjwPD2Nt23DJXb3ebZcXc6S4/UPtj+wKKK25OhrXNjo
# DATA hMSOZZ+AzmTlBdwb778mPlHdACe8HoVCktDMc6a7yq6wV4y3f1QavIlIa2FT8nlDFC6OQ95v1FCbSaIZ7z6qSM9+i+NYiKp4IUx1
# DATA wLcdIqqfMvE0F0w0a5XmFUZTPCP0s/bS8IXXxNGqIqXvMZEyD7025Q4/i1yAN9/xD4Lqa7emyios3tNQ9zS23ONX1U30IbvrlkQr
# DATA S4qy1XVuqlUwejBrBnNb8ojMBn6CDYlkTO/lPcEqnWo1FKOXrprZJel54mN+0YzG6bnkwC0JAvMnlVuyTmuHkl3SO9TMlTuWwRli
# DATA QmZ1ALY0FRuN0uwXlCoIvxiD8n0aDKl/FqNRe62t9o8xNppwy2dD0Qy0cSJ2ZMW72+97fCZWmQWpHj4zG9J7D2soStUTEwEz0i4g
# DATA vy6OXjZKxRCnHgdvxC4MettsMRrxjwssw9KgHifa+P9RGonyjojYiO5P3I0pi0WqXotI6TqPBduUo0BmCQwLNqXRE2FeE6eYFlKS
# DATA JtL5aZUrttdHENC3ejmMgd2I9TI507iDlyLh0njxrWZ7AHSGszOczzOcCwaSs5yd5bzdHH4GFCs/prdx40hFMy/sq9aQmc0FzUYM
# DATA LkbnjRUR70dzKtDJkUjb5aUXhS02HWDcmioJyEwpUfQQi0ZywT+L7YpSCmrL4mvDGuvPaSFn3dgpxjVxmRmRSlgw2KcEvcVQosti
# DATA 2NPBANu/INPHfUHqDacn9LNHJSTDJed1xVPGBSQtKXbHGHfRz0wH3DFwnlvyleKz4uTkB715yN7MuwmGq5EZ6UyK7KS9x065sEc2
# DATA DoQ0T6jHylKGkbfMUwbZEM3I1HCU8nYxWDpI4hHZYqnu1fpUeEPqzbiUOJlyyodCmLCoONyIZDodydxJjBjtL5uOyWqcK3XBEFbB
# DATA fU8rhWxJ51vhknvi7QlFGYqrEmWs03hP+R8HUUTJ6scDlvaj2R0MNQgcYg8j9iFQtZrLFgzmKNMvaIr4hU1A72PG+XjMKUSAbFkx
# DATA mxaOQaqKOiHGousullKpl3PUZ2wS3ZLIj6J0TQLFrMhV4VVBVVPVyUplv+UJVOFRyUZogjzqJNE6IxZFWtJ2JEhxYT/G2TsZ6MRO
# DATA VWKSVHs/gv5LnzKR7EK2/ZB82HkLMib4ifvicdUuZYadoXaP5Z1iT+qptJY6HcTJmBdH1s1tOVEfU97IfBys3xmOkZKZZNTWqQUZ
# DATA 6zlb/E7Ffy33U35wdSRTQE3Pw1RsYe6dvPe1uCf1rgx7YFNaIb+ND5kaz302jzE1IMOXSjpczGN0G2HCOl1jpTzJ6qfSoYAvJW5j
# DATA shBwXU0pNqb2LyfTE6mfaCXURNBHQrBVJ/itKYc/x75K5La0RUrQDK4E7hp5bBO7xPIroPFTKWNLQzwykK6EpwsJFTdlH9lIlGGS
# DATA QipyHJDGjoxwRUE21w3zFGGyLKrJmvmELStr2fliM7+A1v6jRyXD0JkfAfKbLG2Czv939svT359+e/ovp18pRs5Xp9/Q/788+413
# DATA +s9g2tAPX9C/v1lF5/wv+uEx3fQY9zP85puzX59+5dGX3xqIztcUqFzmrwDt/OLs1yXv7K/pOXoGt4Ge8y296Q+M8flb+kGYOn84
# DATA fXz2Kx2ZP9EtvxdQD2A7jqXzHMxm0Cnj+BJ1OF36M8+JZh9FUwoniXvaBKt4bz+YjWR8HnGPGEnfkA7jGfUWI8sboTtHrCLOosxn
# DATA kM2FpqORGp/opVrmdytUB8uJKjzVUhxaJz+/0T3ITYN11pXM9eF1sqpjboVJl10uPjASvWlz93vynUf0Kybs8LimhvWp2tyKwdQB
# DATA dnYstqtH7GDtPWLrE4VTylyMbPwi9+CQSaMoZ5gOaTzhfGS5/XSOmWpht7JGcyIIcyglnq/wdc6vfpsdmmta1tPC7JyfDMfZcZbA
# DATA dVgCGrhzSQPgJXFu3tjgfy1j/05D/0VH/psZ+KV6ruZDxuB59lrXdcB4rBxgFE/+1WvSuwryoNeNZ2olURUe5VmClyrwTSRZk6q8
# DATA KXlKAttLhsv5cMyhyAETzqBdETyqyLKFSOqIR4yXWWClFirpc+T2XPln5ZjcIDyeYlRQrBkdY7xA4CY8nNKD2mJQ5+oOM3tBiEXw
# DATA /cCMOAknc9st1pvOHGPHMXYcY+c6GTu7jio7TXN2tZJv2OS/jMV/FQa/o+042o6j7TjajqPtONqOo+042o6j7TjajqPtONqOo+04
# DATA 2o6j7TjajqPtONqOo+042o6j7TjajqPtONqOo+042o6j7TjazrNE2wka4WVpO61BY9B7jmg7q2vPOzF3OHdV7mFXpsfvajZzCmmN
# DATA eiHX6812npsTRe2BAhvhcCNFr8eB1posA9LjUAMJhqUy/HozD/GpUYavQSO16l49qHqg2/iNzshvV72gWaD2NP1Go91dJeXUa17d
# DATA 7/zY79SH9fZxEDTGfsv3qj/2q7VhvXVc8/NR6AX9ere7JhGNdjVLhB90TCJq+QCCTtBvrBJ7KGO9eisYqly06DnmgRV6TvMS9Byu
# DATA sRY9hyp/jp7TqLfDy9BzGv1o4Gf0nGbQ9Ft9Q8/ptbuDfiej5zSbDb99/fQcVcfLXI3NuFATgo4ebnM3rXNU1XgcKXWOT0pttqRy
# DATA a0yN3vBwZ9JO8W3KwW27tsTEUHfhaMHV4HbsEFdxO2qi2TbGKsr4kHdyDMP+9OSg6sG7UfV0SeYAPdyuV1+h3e7GNG/J+kku1ws3
# DATA 5dbKZDgvwHAON+wHWB2tFCVpnadW1m23hKy6GjW06YaS1Yy6id/5rlTVZ2ym+ORK+xwbMZd5dmGqxOjJC6wQR9lxlB1H2XGUHUfZ
# DATA cZQdR9lxlB1H2XGUHUfZcZSdl4uyEw/EfsO6B2r8Q/ub1J3basRUA5f8VuK6uH/4yML0PJR8Q2bc5mBw6sgE8yo9AfzOp6+8uvoO
# DATA VakP9YCiXrJ6Y3aLOqBBd7Gde6ggQR/gGJe0fDblR0s+naPfWoxSxfuv6gy8dSiND56hrKlCmSiU9Q30w+vbRvwrygpjM5uk8uJU
# DATA Zf5gnqWZesdPX3nPOnlnkkHdpUqBTHQL53zcEXR3BH3nI+j5A2HuLLo7i756anCj3uazcEa9UMdzrcUWp2HPHwvQojKnmVqKEr6N
# DATA +1GY5tAtfCIaypYgF/FIk1J3JueEtZIKb6UrnJbd9Qw6J4H1GTGWszifkgSlV8GFOhM9vi7LLiJ+aw6Dql1Wq/r1ynZFFeRPSg1e
# DATA CYfrHzM9c3OFt9tC/jPicEz04tTK6s0q78YgZml0+ZzXeLfuMN2n/dSKQjssShzuRIcm97G46yZBd9WlcljfV5833y3H61nljj9t
# DATA vpP7XCUz24s23yf9NqefP20RlZeDplrOXexQW80dQ8wWLfdcTYD/3JZ1zX6Bt567Oj0PkE86z4t5VhDbZLe+6QXEquaalyw4N/7j
# DATA H/6HSUcx4lb+z1iiFH3OKJxl+qtqKZH3pCULSCTARpuyFMMESvCsRQ210phqIUOZwtmM6iTr61LHjNZHk9jJXI7/Q491Dv0jrUPL
# DATA WtW8+KFFZk+ocqvD4srnZbfM7OSzbhrZwWrjOMNllRSTM/roJV1gXzDXFLrXAgEUVVsvVERZRb1oAf3N/95cQLrSS/G8i2Kgipzq
# DATA Avr4ZEptNKGOzdOn/FJlglCftJjAE0lD0qzivUujPIyc8fRYBCkoDSw4AGGDo4i7VRSQ7B9W5RRpdQtVWk9eKiYFN1Yuplu4aLH8
# DATA 3f/aXCyqi5FSETnQ3jShyYhpORM1EZbLPM3psqYr6yrLJ28WomH1xXQQBd8B9eHTE1VEeTuSpdnZLM6Ng9bleA4j+slLyU7RjRVU
# DATA 1i9fuIf7zeaS0n28FNUnYTL2eHdX1sWd4JrAcfrH0MKmkjmiguH1C/R1kQz3k75IaUSsHgud6WgCCI6UgJoNdCMmd8Rz0eTA7lj7
# DATA Z6ZOPHn5ZMm4sdJ5khHo//nn3UegNzHIRokMCZYO+JjtaopXcl9Z2tykwhGrl4feeEHjzyhMsE9uBvlkZLT3YzEe1QBDJhIYBtJs
# DATA UOJPXhK56D4PTeXvd20q96aDuddFtQ9ROlm3hjG+S1k0hpYNNGN6NPJgcsCK0GH/pyH256gan6KwErbH43E8wnkD5BRUKshS/3wR
# DATA i1oNVBBZWEUKUCtCX0FTySXjUgWUNwLFo2kbgeaKZPedD6ba96g1hXj2oXyC00SojBigp9yJ64JVwj9Pwg56OcRdHJzbudIu4Upz
# DATA nrOXxHN2UV73M6HumNt/uR3bLXNuGkjn2KpJFuURO7U2krufURXI50g07TxtaHvf43VQvFdbyZWzvNfKiG4ieq+mXN1m1LHF+YJJ
# DATA UMXzjSQ2O5NK4jsSNciTqXFcZE4mRe1TDuExoNxG5i8r6JK3SAVfCllACgY7IyQJaVELe02tUfrcXCczPc1LaYF/AE/X5AjQQAGM
# DATA i26PkQK3lAU1+EZpZh0YOVGY1ZmoqK0k6rHPhCzWuZQW5j2wvj1sxIXe5nGuPshmNsks3q4KTdRJ1uBFu1DnFnK48jIZj3YQznx0
# DATA 5uPO5qNd19w6rFuHfUKrcaORej3rsO8L99NWis6Ih0+HVHETlHDe+4PqxccGc8uc6qcMr61uXVkvzBaSsuWxTWuL9vKGvVqz6f6C
# DATA o72wlLDpqZz7N+fT3vRE0U1ZdLNueq7oPSt6BTeunOZKgTdZIaaoTv24z/VBFppef03LV6piUfeCXy57ToUlrs6ZatJ5cREch8w1
# DATA f8+2qDzNvadO3bapxGWmX70DRZw3FYyXuQb0/CLEsdA0ZxLqDD19qizV6ch+SzTT44nMONkEj/RMykAkqf2Y1aoFmwoUGj2D597S
# DATA HQn6Fnt49pRACE8AjMmunvoElrj0PbLu2BfXMu8rp5hAuBsLNOqJW9PVgsvmjeudxlldy/YWguOp+ygq6UIJn88Af3GsZAsOyFJI
# DATA 03GODfg/FMTv29Nv6N8/nj4Ghu+xh2+M5fsWrL9vTr8ClG+VDvi/T//ExL/fqbsfn37tMSjwt6d/OPu/Tn9/+uXZL+jZP6hAv1YI
# DATA wa/Pfolr9Nu3Z1949AVEQgEBgkyIOMhzABYyN/BPDgb4PFj9ub57EJ2Q7cCT6FkI6VoFAUCvPh5APqILyS6NAaGOD6uydxVWd9pl
# DATA 5oHqnru609J99mLGr0ET4vDIyOiJ/ySaL2ZbEYB3IXXh9RcpNrtQe3YAwJy9r3uJm+b/rRbL9dH/2MJiwkp2a66+FXnmt6JlNIsj
# DATA sjb0/W+rCx5UhoDQniZXjAFk9TBGQi/mPP6rM1rUxBwJcNcivHoUIPU1WASnNj+JB+h0GAbPEGdsl0umD6ChE/HZZTHlYbCiFlLn
# DATA 1ptjC8OCpf/lx1RtPtF7T3RFE5cqWeLMuME0Lj6arGABd6+Wm22dlYb3tOCAuyfGQQKdhXB1FoJGA17KMHg5nIA3ZhRcg02wk0lw
# DATA YYvgZg0CqaLF7DBmwDPTqq4DCWilWi1/bYiihoux++L+0jtKwv4iVNC/NFt9gIxhfo2NUYP5RYmlbPrE0vwxu56w1sayiOks6mHk
# DATA N6bYTnBAM66zMjclOJV9dJSBA+DLuAKWp4MyKif3s1SHKh5UbHF8NhTLAT46JuCpOCi2GpI/S+hSymupqrSV+SaLhBxZvtFkX8X7
# DATA IAJATi7Ipr17C5ghyXRxNPQWEyqmuZxh5xenDiPoMIIOI3iNGMGdh6GdJkkXNahvdI5wmSnCVc4QHFXQUQUdVdBRBR1V0FEFHVXQ
# DATA UQUdVdBRBR1V0FEFHVXQUQUdVdBRBR1V0FEFHVXQUQUdVdBRBR1V0FEFHVXQUQUdVdBRBZ8ZqmDUivoD/5JUQb8dRPXwOaIKFleg
# DATA d2IK5uF5nboFz2tVDTyvlc/Xfi+q9wdr6HvNwKbv1TP6XrOzMW+zghn71bYX+C3P9+teu+V1GmW/EXh+3afyoqtBy2u3C1i+VrPT
# DATA 7rbXYflyUeZ9mKvxpRdayEO/ZeLbyAMmq1Gz11rzfBAE2fO1aoZMbO/2fE1eqfKrEWT5tdvz9YYV/5qV3zu+v9G2kI/1Wuui7/eb
# DATA dnn7WfxrO8bfri9Stvx4fbfHmy07+Tbsccfsl0dU8pudi74/n3vVHV5/EUikNBINiZS+zIJE9lphv+XnIZHmEQOJDKq1bqOTg0QG
# DATA 3Xqr2cggkb1qv9ofGEhkvddst+sZJHLg95vtwbVDIifoz8vp/WW2ziFHKI+jK1h3CCxXh7a52H4wr9UWYc70kZfRbAbT+jV7WFSG
# DATA 28FUoF2Ut++tUOw7tZWzG7EyF1G96KG4iFKC+h6VJQ93zbVK06Iaena2qNs8vaslnzd61op98jlHawHouGWHgtqPIOkop/TDODqA
# DATA 6OVmSqPJh1IhuVtMv2Ihl7aWFztTTJGJPbhSTcR8CnbJKQ7BUSAdBdJRIB0F0lEgHQXSUSAdBdJRIB0F0lEgHQXyJaNArkIcx+HR
# DATA bZh61KvjjBkl+ZZ81SdZkAkKufi+rSiAVvUqPU114R1siNzz91/99JV//4cKEw/vrtUZ4Gf2JPxwJocN8EYKZt+EEyCc//OlhPMm
# DATA WjwfXxqHk8UgZJ1+OdUl5xGpOc/k6BsOVYWCXIge0I18+JPMgZSGthwhMXdGx52+d6fvzzl9v+YIlzuL787iP8lZ/I16nNd6Rl8U
# DATA Ead8EDk77i3DyutGn/Ppy8fchFanjHaQUTVRGPABWWV17o3H+4qSqFvohB0gmaCfDsJ0a+aCUbRsNfJKkuN4IuteVaU6yatASm8S
# DATA +2341808RTMo21XlovG2AjFRt6+Z2AeNdZEPrKi3cxGvVhqbo27Gezvq+qKqR3v96CiJaKp+TgqssEwK7GsmBc212V+zc98PtmT+
# DATA RoVO3UpQo6WDeF7VOa0Rl3mIdGcirVkfcc+ZfZg3zdc3GXpVjCPr3WXWyO0bWGRf5POluKN0Ll2JPCl4RlMlsjD45u5SUI65fknr
# DATA DrB+hQ6N+hEyApWBiPneTMyGfoy5Hz8GDWGW1DgJlzLwSHHy2J9qYY2jRUgjzjyKWBpcCVt8Th0cmV84Wq9EQdbEaAcBzxfvwHph
# DATA VHSWtbOsz7GsC0aTs6qdVZ2zqjezlZ4l5at8KwhNfhnxqx+Bv2fUjrCKnWkdsZ4MXOIlo98k6OJoHKczlqDxPjZ0FTbeWTcngmfu
# DATA JGIya8nTezYwKkUzLOMn9AjqT9GizhMcV8SuzH009L8TK+mj4TSJfzY1kjdKwT/00nAAvk6UkFHEEkymVNLZNFNIZ4kiFo1Ss4go
# DATA TJc88g6n4wiiPDybILuvJJwMkeLBvTRa08Aaw4Tgziql3MIqglIDx1aFDVOGnG3Tj3Tc34MwT74DxNYJpdoDHmTWIRqbaDEJ2bCh
# DATA elXx3ognU9QhekZjdrUhMIkezNmQ5CUVZJDqR6cp3Faqh1UmkFSBMb/MAoWuMybWpu0vbTDCaHqkU/gRTjRLuUm1ys3ZYizIQv0j
# DATA zsSKDHdBJLxGS6WWzz1+el9qWjZu6E2RIv+asv7rAFLtnAitSMrQU8aFeXwWDLhtZO883ZaoD0XOS1pFtFSSWRipZ2PuwiSNogom
# DATA 8rPdrDzYAZgZp+HcCIZl4xHlBVVYSqNMOJWeEmUZdrmOsL+EqzKO0CR2hV6m8I1zbB5QAHMyDuM+aLAV760pN0kMf0aZDCJwymAc
# DATA oPNLrNisEJDYsjpX99XEpRuqwl5YCvpmPcUwSc0VGSSWckGL7KvJWf55/jE/9dKLU7lpVZWnQKo/y/oyJhZIzc2g9kpm/4ne5xvy
# DATA xChcKnR43lRJqSe82ncGPIQyrqcfj6X/udo3YJvinQ/02IE0zaJJLx5d7Vt4D/fbugXpJTS7B73a9zUEYDGIzJ4hanhsS06oteXf
# DATA dWsxujYG7Ys3v3IkWje12l0y2E2kXviJ1EXRs8+WhLDZ03sdDNNiZl85wXSN0vH5/NJRjqAgGsDshszrCm/B6z5bOsrPo4TojrgF
# DATA L7exXBvhmdyq5IuZbFRWJsfZtLfkHUGhOZvTYBbmhZgAY6uVmYf2aAps68eKaismTem8MCvNvAkFT4K2v0VAN1dryXo5js4Xkkad
# DATA HIczDXLYqQzWlOiHScQe9ZwadhqlqWYVvkSmW0a46ob3oySHt/qn069AnTr74vQbxaD6PWOuvjz7b4yr+jfv7G+AmTr97Src6h9B
# DATA q2IgFThWX5z9nXf6u7Nfn/7p9KuzX1Ggj0ve6b/SLX+k77/Ad+/0WxMaqFmbgVe/ANeK/uuYVs8DyZbqMJ6Hs4EqGEtgh4x7liGC
# DATA rK2YR4I+XBOQK1edE+Zk4tKYsNOC+6WBAvP05dIUfZzsrxVGHvUcKXu6tiKs3sAGWrSTCJ2FA1jZBqh0AjdNryqWyPWxqyAJ3S+8
# DATA dy2yiquYufEtrnDXA6uiUW+mNv2ilmKT8LQfLnkfIdWP+5EDVp1XblfOqXoDzYBLYBYlOCvKivU4jjdgwLacvvTIdoeWiVoFsbbg
# DATA 6fV+iOUfJVE/juCNBqOA+tQogbcrW05R/WI8IXNoITnsjRep9Gdihi2F6t2LZ9EKxWqXmrrZnik0vadFr9olEY5b5ayAS1sBGlN1
# DATA icH/pfA83dDAf+Xj/k7D/q6j/k0N+lIZ86k3g/zTaizXQZ/KJ9EbRqMZrBMyPIBgNpHLEpwMl/PhGCuykvQDGWoh9I4TLnP+ALQ0
# DATA skVWR6nDBM3oXTLww2MaJ1OdHYlIm/HWA6zJJgvWUqT4j2PDBdrOnlK7I+BhirBEHfGZLhmIOfYbBnNxcVgGAeOJeCxIxYQoo/33
# DATA c+YF7wPUmygUCohfwgIKQE3RP9hTATtPr5Ev5lPIQ/WY1OUAUw4w5QBT1weYOm8c2Wkus7upe4NW+2WM9qux2R1JypGkHEnKkaQc
# DATA ScqRpBxJypGkHEnKkaQcScqRpBxJypGkHEnKkaQcScqRpBxJypGkHEnKkaQcScqRpBxJypGkHEnKkaSeGZJUs1ZvBq1LkqQGg0Gj
# DATA 33uOSFL5leedOFJ2pgRNr9Zqf16ul/122/Mb9XJQDeiv7/n0T73j0dd8DvWidrfWWOVBdVpeAOpTzfOr7XHZD+ifuvpaAEFRJld7
# DATA 3XUgKL8jAVP6Yxq4NfqoZqGXao2mVfSKgyRQojy4KqqHUSNaiWi95XtBm5Ld8PxaMK61y369ob6txDPqdgdr41lbrV/VhldvNIbN
# DATA qv++Xw+8etsfNrRenMXAatSDaF2QqzW2WaeY1vwfd+rjqhc0yvSP3x4H9BoqljY+l4M2fVn9ofDSdrtZC3pbXnoR1JG0EI06ksZm
# DATA oY661ZYf9POoowH/z0Yd0ddwUM2hjgZ+f9D1M9RRq0tZFRrUUT/sNTqNDHXUrjeqfuPaUUe8w6TMpofNElKRzc8+fYyEnvyXmrk9
# DATA GbCZRjIz2Ab54ZEre/MO9KGcE65pnHCy9LYKKLLCXnXI8wgr2+booej+rnAibWkExQC8C4zXWx7bPnhvhBBZJWj7Aj0xoTenp1C4
# DATA LZRqSxVtPn82J8eRhBxJyJGEHEnIkYQcSciRhBxJyJGEHEnIkYQcSeilJwkNFEeIj15Rgksntwffk0vDZV9WDwH7IeOmlJqf0pAt
# DATA Sr66NFeXEfXI6rKmD72DcJkgNHiVcuiI+UCfUAzl4kkeRKR+v0fB88/p2p/fnUAUCcYCvY/vW6697+PpPBzJ+T6+6/1wPqyw32Bv
# DATA 8OrJq+mrS3WzzRnKTrK4o9LuqHT+qLR1rskdmHYHpjdL+T0DB6lxJnWQVfNw6YX4PSdvPmflE6nPKAEjEY56U8LPkM0bjaYn28/6
# DATA juMHfPx4lkynA33+GDrjpqHS+IutKIskSp9A25xGxGSJpMwpS5A+fdzyrpcuZuhUo75q0XFqyEdk2SiwUUIDHmon5PRG8RyLOFOa
# DATA PKSshC0gk16yGHcPoQ0TT/g8dmoOVQ/g7D3m87ufwIWbUzBJWNNdFLTT3nTKT/QWM8hsy7nmbQrab8KGSJayj87jISpL2gAi61AB
# DATA RJBcqpMo6qe6O5P0pvNEzGUqx+F01Oezrog5JZbmwCwHjlIZ4LcjivJoyULhJttM2YmyDsuk41S6VkXnNGAiN5rOkXS61J2ejLxw
# DATA lE75YPBWifB3qHpz05Fj2/TWKLEKjwWbu2xtcnbpm+NUn6I/QV1E98ziPiOc70U/XvFYUT3ryXvYkBJBHj0e8clcnI1PK96brNbM
# DATA ddfTgBpUB4o8QkVqwz42AnFY5hiiUvUP5+eJunPOcZxPaCAxuoLYjorz7x6O0uBl1HTCMb+OBjouHSUJ31vMpXCxrWamTgOLTrw5
# DATA 740ro1hRuFAtfgaZeobjpEbR/L6EJ/4VDpFMw5GdJbE5zx0m48vpmr8hQtTIOmr8FxY2RyO8amXzj5D5KLwBnNPSO12DoHnGthTB
# DATA IxQFG6JepkdwDZrmRpmRjZqJanvoZjHmXYPE+V3u9o2tpNQkbk4J/MU5yJ0F4mYUbkaRn1EUq5SbVrhpxc7Th43Tj+ubVtxDVmQ4
# DATA HImOnlI889qAN4EoFUcaXWbPl7d3dB4WUz9gOixzIaNzVC8DJK1uxnpmrj265Qf6i7f33fMiaz9oIpy7mFE82+viXG9YUe7sSlBl
# DATA fyMTSkbzHWKpbs8Qr+p7zqRaiZqdmbU8IXVL1MTpST/nvJI7RFI/aGJpLmR2baV1XkSDbRHdCEKV+StGK6ulPb80VGlqcZoXOzKa
# DATA pe9Q30Ktwzsyc/GS12x/1zP11huTSZ16tbq65wT+aZrl00Q6OkrQUfJTGpmF6bdws/hG7o74q9Jhk5mpgZzGrFYb90xXhzdGD2TN
# DATA RE8ZsAyGST3CKkiZsTyX1ZdpAdtUWGXytKxCYNKfTUskdur0QaRV0HagnL44trej7zjbe7s33xnaL6ShfVHKzlMWQuUdwNkG2VUD
# DATA 1IbQsOhgqD3YRi9UkrCZQvNU5VOfC1lB/u8VM40KQq9XTTRakcpdyzPaQbzW2kedSdjiWwThymk4KBmCDltZi3SoDKxCPcVOcSlZ
# DATA tVv8tWHtzjtJjHUb7FJkLyJdAqM+fgAbhr3/cp6LaYdx3tyhCSRmgdG6ZRelqilCpqJPqg4y8BYuZfLkDRialloeVWO1mOja8b6H
# DATA NSvEnOy7QsxFdtcsqlDseP3CtAnRGNXLMopBiuNk2J5trRaxfCovPeEs4pYIo9nvGFs+1jaZMv2X43sPK0FqgU5Pn6O8OGqYX9jj
# DATA JZORWfWjOCr4JFYgsAi2OaL0snX5+tJod1rkIDLceuDwWOygvz/96vQPp9+e/fz0MaA/p78/+zVDfUAP+jkzfL6g30AX+s0qPGjl
# DATA 4dNvzn4N3NDPT/909sXpl6e/ox9/xQyir0seffrq9OsyPfEYQXt8z7d0D71D0EIbYUIUOt7yJb2BbnRAoWffov4R9Mt4nZh7E0UL
# DATA W5ZkQRCXpKNVu1OT6Aj8ZS3nLAv/qr6awT1h0eYcZZp6460MoTeHoagaWJLhjiNkWdeqS7hpktC6crk+mhBvCBhOZ+bGT9SF9Uyh
# DATA QZx10+/Ec+MJvmKakECN2V4QX5FF9HnZOUK7lNiV04TuegJeBwi8PF90I1Py4sGPsYd27MlO8Ir3/pRqwMSAEKkQj6H3DkkPrBGw
# DATA hgfMslBtdgnxeSSbPhK4D8fMYxRnHRtfAmuESGwRHrS9Sm42Yta0s6eFDtqeBAcNciP9RUZ6zQm65AD/crjObmpwv5axfaeh/WIj
# DATA +/UP7FItV3Mg2+h6c63lOkBBWcogokUBpKtxnsPjhs2aevOfju/CpJ0POTFORBcgCDAx/858EyyBMW1FbQnlt4zDCaUuNemW1Jrg
# DATA BTM0nlEXNpnvhA2CfTXHQX7kA4U0SKi3ywb9WJb79cIWgmExOYYYGQJQEklWGSTyUoDKJWuknwLzMx0Iuhgvooro3Zsj2TF7POKB
# DATA R63qvtBQTqijwJ5BtEHeYJAg77RD1NGDHD3I0YOukR6025iyI9T8fJv3ho33y9juT2q6O3aQYwc5dpBjBzl2kGMHOXaQYwc5dpBj
# DATA Bzl2kGMHOXaQYwc5dpBjBzl2kGMHOXaQYwc5dpBjBzl2kGMHOXaQYwc5dpBjBz0z7KCoOqgOgkuyg/x2rdeoPkfsoNV15534QUcm
# DATA ybyLMM+a6Tei/qC6iTVz57VenMD+F7BPIAlRYJ8WizSwvIHvK8JQ7vZmtX7O7Rbnh8L26B6Pfiv7HfpbpX87jR/Q9ZHfqdK1phf4
# DATA dbrWLLc65aAeDOud9wMAi1rtYas+9muNcr0xbK6LST3YFHEFMLp1lKtA9cBHZOgN47LvVY8F0bMlG6NBt9Ncj0iqrlRPinMjqA6b
# DATA 9er7SHW90ziuV8f1ar1cr9KnIoKoE7a6zXVBBxenAUmd1zQgaT4WDYiS0WvV8jQgv1Vr1zs2DSio1tuNfo4GFLQbtWaY0YC6g369
# DATA 3zc0oEat1W1HGQ1oMOgN2r3rpgEpo2S940OntWBrqZEIG9fK260Qj27GsJPdWwT/mInSukmRdqNhrluqV+rM/wmY/7O6HtXMR0ob
# DATA N1Y3LbYLJ4RyPEzKR5gag2dR7UdHJWvt3f7sBZ3Zg9J3atVGq9llt99+aXNInQsGpaOczqLeRalE2uaF93DFpLJW5DYvjqulcPEJ
# DATA l1P6YRwd9MPk/mb2UJbDJTvqm22OgtkrdYhtJ0cSciQhRxJyJCFHEnIkIUcSciQhRxJyJCFHEnIkoZeWJKRIPx9bx7qy89z5c1xF
# DATA DI9wg+SUN+WRpgthRwCaEeg8vXGFYT5vTscsgL5yyJuPt2EpSdSqQhxUmU7U8TUtSJs/KCZtVCZy+qSFO+Pszjjnjtq4o87uqPMl
# DATA jzpvFB+8niPQ78SsdcFnadkFWTw9q49CP2tyGzehx60GF1Qdqq9KMhyp3OuNz5NoNs+aDiu7YkSa22u1uRu2SLPvV/MyzY0tUtc8
# DATA +EHSRfVefOE1sWWNirLckwlc64dem3JnaktIN3m55yPq+xReiOvJa7emSiRwzRNNzi4aW7xb3jyJ7rNW5LmPNfhFthkwhkHD8sn5
# DATA Z29JanYQqn5b109UWQ9V9vlVqX4/CtMFRKNxsLYXJplA9b25SPJRTzKdzuUGOdYMWZ/wCGLP8Eed0JhV8X7Eg9soOqZKgw4QnepY
# DATA hc3NWMFppokRHkqmZE5WvI94AUBMI3mA9RaVsB8NJ0sUNBVEPM/JVwOmlTu2L+dIvWSBM944ch3igD00HM14Dv1AstioznLhpzQ7
# DATA W6SzSPQPWTE7nCwGGIgTzKUkQHCR+vFggCuLLuupxxinKTDG7qyz9ZQIASVhvrPA9YtyztfJWzvz1TJfnb36UtirF9W2fsqSPbyu
# DATA nS3Abte2vkujERuNbECyHZtmUhTMUUi3aFzftNjPc6F3cR2y1qv1+sqlrddqOl1W3jpb9NfmmFgUyvaJQBblOpeJWrP5sySTRoCa
# DATA vBREr6t4b4huEM2SRKwmCicwUT6BiJDIvaQY3BgzKgRHrm4wo8jqirXwM9lwU7J5yKi7T2/QxJCLVZwfaiEWo+pk3OEvl+JJLmec
# DATA MeSMoUKf6rx5zpuX7zs3WlFPWdCQecAAF09HI9HZLwK7VTsJ00zCr+K9I5xutpLWyfPltPxmybQX9UHjFim6afL5IhJfzpPwue/G
# DATA BupsaLxzGkE1E3AczwU1LSOpx1ouHIMFN/KjcHFEo+ZHNAxrWmCJAxCzRJZ7FN4BHUY4GMApxq6SzOVpxul3Jxjv58KvXShaRDTu
# DATA Rn2IoPWjbkIjslCReQhlEUDsUNqKspbRP5NnFBxwSFUBflDWFFSmQaqtCyjHwV+TiLNUiU+TDdAfRd0wqXjvwX5CNKmSUuaGCgTW
# DATA D9HBAInQHYnw2pCF8dYJGfLH1FItFJdsCur151Tw8QA6b+MIa39xbyuMfMiq1lx5JnN4cNiLbJL8CaAc08HAO6IhSydR9kl6owVl
# DATA ai+EYiPXY+DVw5NwKY4pHU9Vhql263D28ThAwaiYU76kosAN/xKrcB8qWUNIYSZ8skBVXFOdc2CNOeoP80a8LkUg2uh1VqnmkUbG
# DATA FsiEMx88E6qG4JRpWWTGTCnxMcgkLP8Uj+jnkvZDcQIy2E4vTJIlKzfepTwL2W+nAhLCvMDjNMfnOGRJviyTPohiTpX4iZX6JVxy
# DATA R9Np33K3y1un1NBoNBxIW8sX4eVg32jLS1Z9pD7m9QvDvhG3q4Z9i10eSwNX+oXxBOD4qH8N0O83wLxXcqFq68g1ML4/KaiQXsub
# DATA GO79HpqG9DE0rsm2nFSIOVf7Nj4F9ImhJGKFaBbGiXcf3uJwNXXXSRR/MaY6FlxmGib9I/jWbbzM/1QYmW8Z6gI6zFfe6ePTfz77
# DATA 4uzXqzyZf6L7fn/6W0G+8F1MfgEV5tvTP9LHL5kl87jkGb7M49M/nH4JXM1j/FTWTz326OuXOii6jV74i7NfKrgMxePsbzxmzPwW
# DATA bBpQaBxU5jnANE40s2vFFzeLpkBAq5F7LgLTb+r5mvg9jnjbNgY5BQ1j7V6WF87IXWbgo+jpoXAx6W+lzNzlW7I3O8ZMbjZneoab
# DATA psyslsv1MWY4geau70NInPJ6NCje14f2swF6Yb/vPAmXV4mWoTaQko2diIA5zTRgjfFMDAXh4DLbi+rKqTKmE+rHZMbziT0xdch8
# DATA xVMQuY8feFwvvI94e4C4bY+wP3LdpnJhH0KjXSt9o8wm0Zw1zbH3g8bwdIUhs63mbbZTVtrQ0+LHbIu+o8e4If2JhnSNk7nUSP5y
# DATA +GRvbhS/hkF8pzF8xyH8ukdwqYvFZGfbJp9ii7kOpEwxoRlZxmhOZDGn3IxChZiB+43lBuDpmlCRprJai2QYfoYMq0BPHMcJ42JQ
# DATA WBorQykPU1zEkXFDFMZqqAysF4DILGFtsW9XQjySbWaYJtDH7kg8bkdJxOcBJNv1VjflW6fRH1II/P1cHskhxn/OksSyGfKYkShx
# DATA sBgHi3GwmGuExZwzZuyGhD/Xsr1R8/xSnOonMs4dH8bxYRwfxvFhHB/G8WEcH8bxYRwfxvFhHB/G8WEcH8bxYRwfxvFhHB/G8WEc
# DATA H8bxYRwfxvFhHB/G8WEcH8bxYRwfxvFhnhk+TLNV79arl+TDDAaDoD94jvgwxTXnnegwdrbUqp7faA1rrdpx0Kn/gL7nc6TbarXq
# DATA /dXsbASe365ShraOg3rzB/Q9/xzVzXZXcVm4LKWspOCWwmEJcroS9U6+jOv1QkS6UadVDDAIapcNsF/tBK3mSoDt4GpjWKv7VxvD
# DATA ulSdq4uhXShUlleQh1ahXDDADaVsFcqVxNAulCuJoV0oVxJDu1BqEvjVtZQLBnh+S7mSGNqFciUxtAvlSmKYK5RG/WpbygUDPL+l
# DATA XEkMc4VyFTHMFcpVxLARWG25ky9lv1YIUV1IVO4XB/9mVCuguJqdelhfC0tbBx1rNGoWdEzCTwwSzDJSdKgr/LSg8WQBNNodK4BG
# DATA 5+IB5JLQaT5hEnYL4CI8M7HRNM9MzD2LZxbWm/ValOeZDfh/Ns+MvnaiQY5nFrX7Ybef8cxa3Waz0TQ8s36z54ftjGfW7tXD4Np5
# DATA ZsrroTY0mJmQOOPJlmQHheW90IvUZn7W5pXKNYv++ZCLHLPvR2TExmFJYlLYi7ImONsRyYs8+dDVuu/50TDTl/W75PTtNDk+inZb
# DATA KmrssjhthVpcdbZ9JrqO5N3OgUzkV1YP/Zq1SKzu9YO8F0ZXV95jOQz70xNeiMGKW9XTdc7K2w47LHhWbGZzG/bT6Umsyu3qZgaa
# DATA nafneDSs3CrUSZ4sBw6E5kBoDoTmQGgOhOZAaA6E5kBoDoTmQGgOhOZAaC83CO2hqt0xFdxthTLDZ0p0iZOkLuLoHjJCbhfVzdvU
# DATA sVGd2UPVim9XD+PX+InD+NVX9x/iIt92GA/2TuIJWVdkhy1n8+nrMOI/AhRj/GMOZ/+hbkGz2wxaYxDIXj3o1DvNVtBp3uIo7X+P
# DATA /6godG/DBvwRzd5rgXS8/v5hf/pQ3lF8xV53//ARy2budX9S/ezObXrX/qFIvuHCdznoV/3DRxEZ60oLzoqL8N84wD0Vj326W6mP
# DATA zhY06qlu75FED5Xjtvr5p9N4sse9FeUg+HBoDK+qH2WBdm8vLHWpOMJXuyWyHjNLXqV2FN/eaM2OYhTMKLYr5G1pHlRu9CZJG80c
# DATA 8Vq28WVGgAPkaPczbCWY9PdG8f6h5FH+d16Vpom76orv+NX9/A0YglV83sS9FTk9TZXtkUbWmaOfTlnFKausKquYw8BOXcWpq1xQ
# DATA XWWjKPY1qK58BDkurQAymrLeB2t2GeGVpyvkdRN0OjYF6Kp4grzpgBNzDpZOPZT1SOp7Tk12hUjnW0C6po2j87fA6Nh8QdXHB8w/
# DATA UBQFGJ26J4PR6YdWGHFNCeqBmEibWXI8Jr0N7/p5d/qiBkwW6Hk3ssLuxyfRiDrRc+4NqureCZnAhXt3R9dx9UYr5xJ9bql1f6kZ
# DATA DTIepWQ9RH0jtWfkdcjIMrI4Yr4XpXaYJLebbA+L2HjpdJGA5TsQnAr0t8VqhIZDxqcTrwUZiRMl40NJXHrq0L0Ri6F3rqjFDGt3
# DATA bP0fSlONCmakC4UtMjs3rY26qgRGO9HmXgTFkGwscUanMzpXjc7MunBWp7M603Ptyaem9XePUUMcSXZxAzmK6m+MTgMkG8e9ZGpJ
# DATA 4C3YQlX6dyG1rkkPdItV7TszKGYtSg2GGlLCUnK96XgcJb1Yj4FsuSYRVlqwcWFn7T9O2ezOPfFWdZfwmUXYZYJh1ACUhP1Lgyn2
# DATA UqzR31Ln3VZNVOWeRU3kT8o4VTaH/jEzgMwVPvgMdFrE4aj4yXKDCA7qyK+1PY3PF5wg9TlveVp3mI7SfmrFsIPTFG0BrCm5L95m
# DATA B2rj/C024Dbd1ZuCuEHN5ZhvfjP7uvkZrkS4+0N82GJdysCsLTxxodomCQaJLeZdroSx50MatDramSEdqFMy7A72WMvqjspLOy8K
# DATA OCDeDWPauTiDuTYlC749+I8v/u+mSUUx2ipnlSmmpCqpgiTzpRhjZN/xyAQmj7YkeRCiaV8Zdlef54ve3X4f0nj0tLCAemhsVPt5
# DATA osj8ZLBX8CCbfzI6MhFFE5Nhm9JbKt4b4SSjAk76MimVn94BEQYvqVVpkDWUIH3s5FL5Wqg9l8je+ubszdVFyWXYy2LDU0Lm4Ujn
# DATA 813mydAgMStJrumJNedaiE0A83gc2VC22WjBs2eaXy7EomcCkvLoe3fjMfJqQNZaOgSsik1vXPIDfJ1NUzbRK97bgC/iNf047S1S
# DATA FBCHJIuSV5HLpr1dNH83561quTpX0eNT1zvHB52nb2FvT+jV/v0famAl9SlPsHgwAc/8BPggqlsLyjsqC5nip55PBdqB00LWX3oR
# DATA zUEq3ofUZdPU+65UbKm+IEAxJ4nPK3pwbxx6b9h34AyhuEt4Jq02eVW8H9DXiCsylf+VVeRLZ/H2HiKXzZ/QQEuTDAoi0XlszNkB
# DATA Nfyy6DllLDBoB1L9QmWaSR7Kik8qfYHcjUoKP02o0OOYEMqDH0C7FCcDU9YtDU0g4URDqUryMvoNSygSN870o1gkT8EjO46n1ELU
# DATA w6H0PM9G59G8UOfxXxYxr3zqwVsXgmQw1V8a41CxuQKyDaQNI5kOIdu9dBTPKD+5cXDfAtAZT2+6rG+qPYJQUMWoLkqs3DV5R9Fc
# DATA io6zEAuJ6XQc4cLRIuKOA0/HE5moUL80v5Lu4/oHvzd5XAITKTZV23SL4taYn0ylQ5asRW+cCkJThJKjOKHR7QSh6HrMMraxUfil
# DATA 6TqafqJaPtmCrOqMd1LXhNOK1Fsfq8kdhY0nxlMs5PLcAT0FYyeke4HNWszcvLkiy8a2uWKuSGbdoQamFni1kLCM32IqWuYrNbch
# DATA NzwplMp5rKcXweWSzbacy8W5XNYQFJyX5cX3smx0oDxTRIXcUYHVkXJksxa8UTzHEWdWQmEkJiiWajRhF0z2IJ8n4Yx92giGZ1mr
# DATA /Dx+knXwQ1Yl+ejLndeoIy22N330PXe8ri1n+axz+XIhHEl3WMRJrBxJl/bbm6J2yNuWk56OilJ5zPxutpg9l8caMIf1HH/h9KiV
# DATA mGFw5x7b5KaKAIIcTpZm1eoH0xPgkJeq7rzu8YUFvFNkVb3uvUn3R9SZwhiCEZJZwq9jEhaPucJN0hOZPcyx0c7jpWPW348V0VWz
# DATA qQCjDck2Ax8X2mVkeHWnD6IVXlS+trwTMzCTHZCUHYvenBIpxf4yLDnZnMsp87htyuU/MpbyX4CcPPuNByLl6e9Ovz79cpVwWbjz
# DATA TxnwEveXvLOf07XH9N9vT7/2zn519ovTr/AE7n2M2/8gCEy6/dvT3539d8ArPfrwBd32R7nVcSyfA5PNS9nvn6gDiKavR6J5cs49
# DATA QcWT3fJeupAJq2zIZ26tPMgNGGMGDybsEZjINGqACSs3OPjJsLQw5M3zWyiWb4gMmKAyHMIyb8JJo79pgGWhSK6PXgk74Njq7lXF
# DATA Ywq6/FR8QlVB88RHqkqiCk7gEbtSoCXvlhiGKftrgP5RjnJlwTio5a4leOV4y7uwS4/EVjHs6BJ3m3042DQgyPRZYmi/FQ8GcQ8b
# DATA 8rFtWXbcRJoBrm+dRBQG/ZyIu3+FaLlTHdxsluRb19PiWu6UCAe4dGP9E4z1Gm958SH+JfHQ3NDwftWj+06D+4XH9hsb2qVa5rIh
# DATA w1w+tXZzHZDLXBoxJQ/zCcO2UkkAgh3P5jIUzhJ0PeDUDcNuzAt/81SXGj1xdIQFlvtUDVKZx1M9VsvcmG7LyGxG4FFMFRLLX0L4
# DATA S6H4l+yKuEQ2GiYgpg0U/xF19TjDhjUQhXbUsedtrytYSVWTyjljQRaEOJYskYJQkIfIAKx8puVZlJTZqqMSWIy5lz20zATciCiX
# DATA yWDbaDY4BqZjYDoG5rUwMHceYHaayVzAHr450/4ylv0VGfYOjungmA6O6eCYDo7p4JgOjungmA6O6eCYDo7p4JgOjungmA6O6eCY
# DATA Do7p4JgOjungmA6O6eCYDo7p4JgOjungmA6O6eCYzwwcM2jWImZuXRKO2Yk6zxEcM7fyvBMZ00K9+Y2MsljLU8VahQyvye+S43lk
# DATA Wb3drLbWZDiwm81gWK+Py/W657eHgjqzwGNFGlkGHqutQN+qVlwLSLWVuFabm+La7TbbjXAlrkFAcW03ryquHSuurfbWuCqY3dq4
# DATA 1rtt/jUf15pf9QKqv1cT11r7SupAq9duhv5KXOvVq6wD9daV1IF+K+w3V+trvXOVdaDRvJI60Gq2u63uSlwb7SevA1ZwFFq92Ro2
# DATA a9Vjv/mDdgGPSx1qr3E5iB31pRpiJ92yBbGrN6nbaO8AsesPGnmIXT2q96sZxK7RajZaDQOx67V7UbeXQexqnUa7FVw7xA57qMqy
# DATA uqFH17rFr7NodW22ObP7L8alKzpda9lSa1Ocrhwyn1PZzZfa3OZL1XPCLNDVVRnla9bTDEwU1JSr01ihw8GnhgUn+U+NfzdcuHhC
# DATA dcprCxlOKkM9T6dTtWYdZe9yxDhZMVCLuGuLwLj2iv6CjbA5qwS22KarNcbx5RxfzvHlHF/O8eUcX87x5RxfzvHlHF/O8eUcX87x
# DATA 5QxfjtUbFUqOfZ6U6O/JVz68R19v6V8FNMfG5qevvK2O//XNSUgc1mOSGTPZelE82uPQmawm+plp5VP63+TuHLdJsOoHBWBT3xgO
# DATA o8Pt04Tb4xM8awK/VQyFg7EeTXlEMLgzp4PoDtpvPmjvDti/wAfsL6p++MwcvM8cW9vVEFnkjU+zTmiEIssCAstD+r5NC/HpntN/
# DATA zk6snqe+kzkqr0MbsaBCcMXCiEUdh3NUEe8qQA+LIVCuUhtKOTAjLfThAt4Y3sHgHS0ABetGzAYLLdVv6B7QZB3jtPcOXZ1C5F6r
# DATA H4pMFCMalLoC1dupFnCWE+Vc1ZV4A7Kfz5TjHHpXKgSeRp2LHsxkWqFUpouqh1uVlApNDt5rG37Bqtv3pjTSDdVpddn8qsW3Pwgh
# DATA t2hk+pPoJExwoF4Jip6EIzmaH6oK6o2QEOYksAM9DhMRppDI589Dz0MWSf3hYo4kmUPQRY3y1TjqXDbUhomUBFNsuIPAJgwPX/pR
# DATA aKTUw5RVGpSwVsh4Gj6tHs+3RO9dUG8uEDn0IiZilpCGrkgQwEyp8MNEAQymo1TxGA1Nh4NJ7nsn6IU4vjhtvyWSH8pr1mTiS3Ri
# DATA 3Q7F2cjORi7ayIVa5WSpnCzVZazjjdb4tclVfT/mNsBGQqiEnrSCDeXYfUu76oY1EW8CDizOHYbgwHpMIuQcVCq344H1Y6Z3Mhcy
# DATA wm29eh4iuFYVQ3YHSrB4nYDsNQ4mvsQuIbz8nAjr502EzYUswo31EZY4qij7xShXN8eZXWN21UXV2uMX3xLP1P652ZynMOvvWZyD
# DATA tXFuXDbK2mFGN7y/3ud2ToyzAEykrUtWXq+NthVrVX10pBu5OG8EIr+xiEd9a0RDb/H8cpHfl2FYRvdwxkdveAFbz6UMOJl7Lz4l
# DATA otShJPlDeigCj+uuN4hO2KXNjuO58ahCB2uNkPxRwkJ1ZvyfRMeaeWUkwH6k+nXdFQK4FgKLjv2zbJBXvP9KlkKf5z3UM1rdLJn9
# DATA fewMEtU1zcgUV7Z0pNxYKEXyZjY9MKWjaYZw4OL5pinbC2yE26OrM8KdEb7iqF6xtpwd7uzwbWb1syMbqwY73QzYB4a2YKvAA7dD
# DATA Y5VphcfZUKckSkuZiikPNUbgFHqd2FuFUQeBz0SyE8OrciKizQ0EiJIuYsHMyGGQTZqrl6YnZy/lhg0J/C4qhZ5F0Ojcd/zkXfjJ
# DATA E/ah4gnxpm6+U9zJMoXApy3kZO1WtJx/oNg++wTlLDcuiJH8eDNCUuerQCTv5jz3cGlTlQGUNolQTAVgahIdUY4Z/yz7YQWJRf8Z
# DATA YO6s1GepRqZ8I902mcc0YZYVCJ4rV7w3wyRZQpR1Osm7x5OQmY1stc6TpfISsygr9kAmEjH4zKcT7SdXkwe7kWarP7qJZKtLZg+k
# DATA jPJbkm/yV6so0gXe7MsNMwTj1MxEnogVmlXlCxbz25uLWTcKVczG6Z8tycheC+4xdEG/hy4WRk4oTNaELHa9ypFayHrRAhClaF56
# DATA kcDT0fRktBRJ6ISVjdG5YiwySz1U5ryBDx3k0PSKT1SE25N2Y4WY62UuWI4fbYEZZ/2VbrGCHlESyUkEFisNOZO+EgPnktQksKyd
# DATA 9uOQZoFjNlAH0XxJ4+kCeRwr51WoW7LCjZnJPC+60Oia8dFSs4RDg+8DzEjZ58YeMCwQxgJce+K2uS2hN1aul+6D7+3cB1OFndMt
# DATA QteNvAmzt9P7y5X+V7NtpFhh1YjQNBsZw2gcpzPWvvbe4x4zZC/BKEyOICsNZcZJqjn1J9NE+ldpK9K5DkIgkuEWuJJ2uT5Vz363
# DATA +oOdu1U1dpF9BXl9JDVUA1U/1ARr0yRl3Rvd5VQbi2KHwtvCp+MgjoOiVHzr+GgCV49MRLWFCccKS4PD6ExmCevVU68rxczxuIq2
# DATA t0PCnouu9a0Lda1a1h2GST8JT9BAeHfCKB5YC9XKuabvUNZDFGJbKGUOZO/F3rHtGcxouLC0ydNbzCseu/zMWrbaHtBLwhnynI+E
# DATA 6v0U2kP2ZOW6NYWXKtGbBXg/kYf2xfcpZgjMXkSjfdxL8wjMr86+OP3y9I+nj89+RZ9/Dp4lsJV/pD8/B8fy7At9cR0W89vTP9D/
# DATA vzr9+uxvGXd59tcMxfyjIDE56N/RlV8xP/NrJmd6Z788+xsANM9+yXRMCvv0D2d/R0H8kv7+ht5JIeCmn9MPv6ef6Z5/ppc8Pv3m
# DATA 7NcOk/lcOEqxLQ3dleoWVc3joNMD8UXxENal6UGJvx9hszu8qD0g6xSo5Thkz1VopgjG5xp68ML1hhXv7QezEcwX6kxRWIi1Mmgy
# DATA deCt/Mw3RzR+SUtE/BxB0/ah6j7jpgmaK4VyfQxNrpTmLmwt5DV15QFcIW5S1Y6n5vZ7/NWDaNdiBJGwqwRoxqlEBd5D2dkY4cxv
# DATA CH7QMpo7euYuZXcN5ExeJeXV8niMqS5CMxVAdU/ziI+o9VCP+Vi/934Upgu1fEs5tgAUiukKKDnqK43vOWXOkDePR5FyWSfsLycD
# DATA qb8YreI0d6uSmy2dYlt7WkTN3dLhkJrOLrgOu0CzNi9jDrwUy6k3ZgpcvSWwkyFwITvg5swAqZeFXLBxm89am7oODmch+ZxouKmZ
# DATA XWgiU4RvaoXiLHOO4cQYKR6nfZCGc4uXno3yXwbg029DZogvR+Mr0/vRvAe/9644zmzEtywGilyaDf9jsRP62JcH1Sgo1FB8PQmR
# DATA T9bk7AFe+Ka4Tftl5cdHO09T3kfm8R4usUW0U5FGJSRX/FGK1skbJdhtFZplNIfedOhNh968FvTmTmPNTlOgixjNNzkFuMwM4Kom
# DATA AA696dCbDr3p0JsOvenQmw696dCbDr3p0JsOvenQmw696dCbDr3p0JsOvenQmw696dCbDr3p0JsOvenQmw696dCbDr3p0JvPDHqz
# DATA 1qj3m8Fl0ZvNQWvQfo7Qm4XF553gmxR6TMOi1xOZsQ7nZW8pdMNOlrFBXXSo+JegmecXdvqDqL2ay2ACBrWhHzQ+L7e9hu8FvudX
# DATA O/yn1ii36x7Zx+VOrdwotzplP2h6QafcCjy/RV9q+cJottuNTiTvyMc5qAdZnOl9WZybQRZlIYtaFaNRa0arKMtWx/MbrWG7PSr7
# DATA VYpe6/MORbZZKwf0Q7Nd9v12uVVuNMp+vVOoLX7Ui/wC87DbDAdhsI55WF+XlLrEvqdi3LIgjHUrKfk63m/3et01REa/7dWC9uft
# DATA ZrlOKal1vCqlqe35QfXzMpVFrU4p9L0CWjGMWvXm2rg12q0sbhSwlc0dq2ZU87RIv96rNy9BauSmp0mN0ootUiPFpdfZhdSYuwJS
# DATA YxC1o75Fagyb/VY/IzW2+kE/tEiNfqPXrl07qRF728vbTBoacC0fl9jG5iFtydhQQqRy4BdmxPX2dz38S6aGx+ZGFoQeb60lRvmV
# DATA zckdvf6BFb+1cwkOEYLCts+/irt5DqJN00PLAM+5QlW5XwysKO6vDApZyJMG5Qn9W5N/c6tV9YbBRrYa311LeBRjkdIsc75sudRa
# DATA wFqPcNyIajy3Mmh7cn0tkEwJ7OLbOZxC0fAstjAZchxIx4F0HEjHgXQcSMeBdBxIx4F0HEjHgXQcSMeBdBzIQYjGfdsvC09RNh0D
# DATA /kjWjEY+3tPn3U8i5c9k3OOewkXiAp6QoFBV38FGvz2fkYy9sbAfc4GouaoVilw5PxgRkYV4sjpOL0ftvVkc9SJ9GhFn5OA/7KI8
# DATA 8hzI7OSNOx3uTofvfDq8eETLHRR3B8W3624/MwfI78UPpAmVaHyaLLHkH8shSxt8Y448WqKpaDIjOdSJZ++vnnrGUVDuedXZ6QFC
# DATA kZOZaTiKLiifbVQtxfXITZxuno7hGrXPeTvl7F2Us3lHCVdFfNh8H/pL3PZj+rtFM5sGxbngDz+Uj8+DXrbJgwuKRL6xWSRS5aYI
# DATA RL6BU5wDHOvGoJTpQWKzjEeWO1UVnAfH6XxwWWnKs4SA5ygeyAnm6ZwpECkPTXBBIRhvEFE9GsEgognLVA4ec0o0EeVJtDMvmyVv
# DATA 7pglb2tNUBqTdYa8EY6gK8BavRxdakx8wZy5liUclhX1BvAu09PIKV4g4XkdmHM0NOMPNUGy/mI5mY/AJleRMbodXDBffrw5X6RF
# DATA qZqy6LNlktWRSZjQnNSb0JzWQz/DYFBIt2JBAjIDGfwHFg1XqWgihDIIEqTMEaHPM/T3x0tt3DzFOvKfd6wjH04XrGHx08VRlh9a
# DATA bXqm1aen4wE2jQDTQJ3ADNMrNAimGSmMUZ9MDRrMepRxo+F0gRNvFe9jTAhYW4GVEsSuOxqFPzNCHU+oPpt1hRfMnw+3aM/qTlVy
# DATA iObX3kxfkhz6MJkeow5Qmml2cxQZdCxvkqNKEy56UOG4O/EWEyRX9zAQCGYgKrBMIyjvQyqaF5efYrv5aMd2w5VaKbdYyFpWZBhP
# DATA F1AfX0CpYiTGQ8JnZOHvBxWr39c9C5SWY+lK2SyzhXhDqS7UXxfz42albF8WhYbMzHaTcDcJ33kS7mbcL/iMe+Nk+pmWbON9LGZH
# DATA i1BZeVfLndeoQRdLWO+/RHLNtrq2bKW0NofKhXDE34ryZyv7IqXC9KbYOSQvW056OibqpPGdH65sq9ST/FV1Oesx/sKpyY3voxzZ
# DATA C/AJZr2w4lifqidN4LV/IXuIj07zcPOM6tY9T3JOOwrbemZLlVTfnOFgNlBtMdT+4x/+XpsR/MphIFJ2YkF682g04qmLAk2Iotf3
# DATA YX+m3pFYWeGcaRF9qLDRjGW4GHd1cYVeMlzOh2NlzbLBynODo1h+FsuPxcgwbYaomaX55fGeR4h0KWnkEuVWEmWCc0YNUK9AC2Yo
# DATA Q1echMmKpm6+QBlqZAxHJla9hLJaVjDOanNW285W20p9c2snbu3kEhbbRuPwOsV3GdA0UDr6LOaOvOaF+JwG79MXhN9mCOCcn2ev
# DATA tawsnYityLZlP3ctt6YhS/10+R3qf/nsN1/x9nrj80D3+lHTnZkLZoVBDogUkfF+HnRvI+OrFX/z+ovaUGBHVi7tElvzsIludsXE
# DATA t3OV0VUbL+j397X+73w6z1WJve+eF20TiIl2duWcbK5a8a5tjbYyX82CmexK5VUuqfIRb/EwTSG1EFGoYXdekzPBKs5qe7LtVMsu
# DATA Sf8TC6pqRmO3MmJvSRBPCH8S24pRWlkXYKtS/yg1+0vQ+Ixx+744U41SMyOHT4bxKMr6iRhqtXPs1UlY8tasdFBrjjLxZpYHViuc
# DATA MHFl44psfSNTt1AF9E4rr69QfaY30NrB6FKtvodStRjT/dgenIXDetK9cALt4BklIMY5xTCZ8UIve46BIoe78mQYiQGfdVxIGYSm
# DATA uV/jhS0yOiqegtkhhUZoOl3MqOtR+sF5celbnO8vi/VsQbh4js5zCJvD9Q/M4Prq7BfCuwI569vTf1ZoLsC5wOL6cpXA9U9022MA
# DATA ugStdfqvVjj0iQFbf6B7NGTrm7Nfn/6boXSdfkk3PuZ3/e7svzOhCycdvNPfnn51+q9UacKRA249F/Y/G/fW1g2gApMp8K5j9BNc
# DATA 34wdw6TWFPLk1CWxeh/1jBNR/T5h3XBZutCy2yXFDT1CYx+GXfRTMlsXNWyuMxA770aYIWyDbX1Cd5kIOdRWzvTPeoabpm0VSuX6
# DATA WFtC+zb8J96Sbb3VuvOnKRW3vjFfwa4SsRUK2ErDFdQCoSTG4bXOKa4rR2t9GJLRiZ8p1o1qqVqt8qhBGUBdVMX7kAYQY/UwwYIn
# DATA XcNwhrVgvfN/HnYPEUnBUacGQoHiih7QQICzBUWG1rnVbbOZkm88TwuedW4CHDfLDe9XPbxrZtbFR/WXw5l3gyP6VQ/oO43nOw/n
# DATA NzKaS23MJd320T1Lbeg6GFm5hDPiJ1XMdjuZNOkOU7Vo1seiWReWeYidxCVKaAykDzWamJIwisGSmvT1awdhPIK/sheCVcRsoXyy
# DATA MNqGJqPHNMDpBeZ4ks6QJLhIqYXsSsvKQmbNgFTeR/FnShNvRR9SnYN7hS7ymXI+bc7+jQlW+HgOu2BC1CwUB+y0z8gsMQtSc1ac
# DATA UnRvScbbA3jK4n6oTrJHYhhGKfYhxukQ65ghvBo94a4gXfEAGxB7w2gcerzznSlcMx6LHErLobQcSusaUVrnjkE7TXV2NJ9vbhZw
# DATA mUnAFcwBHDrLobMcOsuhsxw6y6GzHDrLobMcOsuhsxw6y6GzHDrLobMcOsuhsxw6y6GzHDrLobMcOsuhsxw6y6GzHDrLobMcOsuh
# DATA s54ZdFZQr1cbl0Zn1QetQes5QmflVp13AmdxxnJcOpxxgmaq+jk5iqbfzmd4rdPZnOPVWqe+CnLqBIykUkFZcKlWtd3pdNfBpWoS
# DATA SC9OWIJKvaxpsaVqHE8+MNfO06T6nVqrue75RmOn5zvdTrO77vl2fZfn21G3FfrFTBgH9ZoXBM0yVexGh6t3MK75jbIf+B5fK8u1
# DATA su/Xyn69VW61PL/t20HzhtECnqvdb/c763KQcWGFmt/qePWaTxUer/aqw061EJzJu5XgOpdAYHET0ggsaY0WAqvWbHZbwWUQWNWo
# DATA E4UWAiuggFoZAivoV/v1DIEVtJt+s3P9CCyaCZXp950m7UFAY2Xeb5UbaWTE0yF6fEDOcJ+0DaeMT51gHUCiXSvrAvEWo4cFl4k1
# DATA BqzcHRbMfmOKt5Upnj2gR+3iPHDdnE97CdvsJZTVQfgJ1yy2NfOJyC8EyBzRsyc+ypDLnjDD4JoVuyKGa63HR1fUvIdhE7TLOI9V
# DATA dOA3tqZf/P2cfMq/qInksF8xt/Vk8/NmnD7nNRumcJuxXqaC74Tj2lZ5N0/rC5V5XZ1cjM6dXHIUHOfLcb4c58txvhzny3G+HOfL
# DATA cb4c58txvhzny3G+XjLOF+qCOiEf9Q9t6tccS6acEUjdbanr00XSi1BBuFYdxgM2MlXDvNOowuCZDwEreDtJpojjW8ryQvMik4f6
# DATA 6ORI+mTz2tsFY9qaE7AJW8LkoiT0L2xr5HLYF+aYCYS+U1fx6Sts14h57r2THf0nO3qZrukL9g8fsY3+MIsNtloO4gllh6KasYyo
# DATA 0n04toJ/E50PNVe4VEs4xzgO5QwVlzre2sUeZZpf8ous+ClBXepqcBLqg6mxT70TnFlU1if9xhGkas25j1M7Zf0j/fL6NruDy5DK
# DATA J0vX7Sxl+w9zkRExKhMHLdKo3oTTgIiHWP2Hj4wx/+krJvAK4kZvNRdepb4KFDa6Rq09OwZ5S27UucFnj4rpVck1lW1re+F0riu8
# DATA 3YKhyRxeTwGxvSx5tic2dG+ejGjK91d/JV+xGZC+7v/FX8h3epTy9NNX3mbEwyv7DzdY3sropq4wnd9ji31PCtVJ3Ds1hUupKTgV
# DATA hRdbReGi6vZPVV3BOGAlRSLWZym5z0NUtzsfaBluTikfZF1A2jLenJC39Nn9THlAYomHtj14j9stb/PCotDGp3LZIcaC1fayp24h
# DATA plqHkI/GbhS4NyQmJYVArXq7uP0zJzbxHByu5v9eMTkhL4px1dyEotbIWmrCRVWyPkliZbrFE2Y1ku0GY8aoZBkdEFYuS2EBn0DI
# DATA bLwQDYcl+6lLRkBfKqOqPFxRMEqmomhvaXpA4yBki346mDNcKYnYjc4ELgXcYkPf44VB1hufRA/Yx6uUNc7lGL0Y5+RNCM64c8bd
# DATA TsZdQSnHaWY5zawLWHUbTcfr0tJ6VwSbqGKrubxyInA1z8g+N63YeBMi98qzoDNXJ/01vRNDK47r26CaLp4yXGZnWU5gnTJyNGKP
# DATA NgMQsFbMo9tfwMV0iD5NPh2oC8qilm8l+cNucXXbT/xSUKp9RoOijtEGSXnlVKN3vcufuMrmEcTmFtO3Zg+tEIADRjacTD3eSrIF
# DATA PFwXwxvcw8KdK6DgjWLyxoeVVZ3nV0ceUx6Rl1I20jqJs4UROJtJqykpCbP/HB6H96SLVWpmIKxoNyiaicoH1ns7meS10EQ1KwSk
# DATA xXbJKX0sGjAheiaIpNFSOUJNc4fClQhw0dMnON3FQydrTlnuv4pnigsjItnIi958oShMo3iMi7zRCIJVEIlj2gW0u1IdlUJFyKYi
# DATA tpmcTS2ktPKuU8wt9Qq/cR2qOZ+pOefLzr8YFmo2zDgT1ZmoO5moti3iDFRnoG41PJ+22OsHuUYywUA3j8cZlOmeLJOyAGrJogBK
# DATA 6ry3tQwiBBZxfIezi35HU+lPeayGLierhYZHFC9sOZssjR7kjgquHF0TGyFBUS2AoKMYBNRYqd1HrG+JzmONt06dOF5jqcoeBVQw
# DATA /qToQMqS0T9mxpW5wtITQM5HHI6Kney5Md3SZlaR2fjA0B/5nLcrrTtMl2g/tWIyYucARkd0jHJfvM3CRIvUvuTNd1k6toJxNF+3
# DATA hByl8RGn/S3+tMV2zbPBZSeBbbAomvkmszFXxthdLY31EgB2nRsXBLA/fLSZwC4ZKwR2TOIizUhXTvulJrF/jC2jlPJkkcp2L66B
# DATA E9ZOVUK6mAOBzKlXoGNswgixgcLrLsjQVYqpca/ivRWzwOqChXa9cZzy7FH2umC7ElNEeROIXOPWyivDQmIAgohelyg+2xOj7Qs1
# DATA 6IIZ/B9/+4fNOZyrjZLRLOmaRCL8C79q3IvnBnnPv2T0Jda+JaNatFSnM33qfk61LWEdXxxencdin98d8KFwmhuMu/HRAtxH5fot
# DATA 6e5OUFFCfwzJ2GcJ37jPv8mE/Spy9JJ1dZzuVlc/CMdSFSBlnWWd1BZMcaBgK/t8RdUWOtWjaA4kluxuMk97jPFA78WgjyXQskLr
# DATA mkAZEA2CrD+KDvWeVBRqg4JpIE+/+v2XC1U+YZ1x7CkVny+iRaTz7z3M4DBpowl0psR8EsbszOEL6rh5BAD0W9IgeU1CKk6aVVQO
# DATA GFk/wNECzk/KwAlcSBzQXJ4CpjcCRZGGShTalVQ907VfMCPf3VL31CAheVhcofTmSXhM4+YJpUFn5kfqKMFQCWSHUi0TsmGifqqM
# DATA AurlJnMGxyEs2CUyP6GGPDE9g+pVx9RrpDyXjCHxaC2rZnC5eazk3COa/2oVbth+TzVfP941Xz9mAp+1XIXzjVnrVsthSXSE/eBy
# DATA QIQSkqohA6NNpl5vJM9T9lVklmE0GHAO2/1A2E1ZvJpmaOzekXtUdUZvKlZfjM72p7KbtZCheSNB9izaRoK5ItlDdq3eXagnduxs
# DATA Ubv+qCPqDafQzwrhL6WS1AXxUiy82Rg9KonIJuj94+m3Z399+tXpv51+c/YbcO/Ofg4kHv3329Pfnv1a0Hi/O/3y7IvTx/h7+s3p
# DATA 47PfrBL17HCYlfdzpvHh2W/PfoWnTr+mi8zbE/Qe/f2jR7d8dfa39Nyfzn4BnB5i0E2ik7JB73199kv6+xv8zMS9Pzq03vPgrZGa
# DATA ZvPmZcp5P0Yrnci2YBAbfmR8M6J8D3OMLIY+lH7YUpD1Dfx+X28nSaJePFM2V7pAf8StfTxlsf6tJL03JV5WA3IwPdtLg9y5aY7e
# DATA aplcH0pPqk62kviRVCWRPCnejJ7IWnOMTq6Fls07qmfq0AVlhUwY8bZxNFk4nt4OZXblSD0x67kv564HXmbxm3XJgNC9m9jz3I19
# DATA nHVLVF2nJwrqownnrLMm6F8+dIBCi8djnNEBTIgK28CIL1T/tmCAi43qaSH2zk+EY+y5cf4Jx3mN1LvU8P6SLMDcyNB+DSP7TgP7
# DATA Rcb1mxnWpUoWc8BC6z3NpnMdJL1iUvWiiLhUQ5abLIyIqT0kIv4rY2JJoFiyOCtrrKJkcRzNpzN+Jkr5QPuUzKX5cNpPd8HkfYQ8
# DATA lGWsYowoe+Eh4I27lPxxjA0mU7LKsGdLBvqsutA7w3SRAAwWssAoZTL780vabZ9EaD+coiWXjOjgCAkQjhUm1enKkIYjwX314KzW
# DATA PDNHw3M0PEfDu0Ya3i6jx05zlV2N3Ru12y9jtl+F1e6oeI6K56h4jornqHiOiueoeI6K56h4jornqHiOiueoeI6K56h4jornqHiO
# DATA iueoeI6K56h4jornqHiOiueoeI6K56h4jor3zFDxGs2gW2tdloo3GHSi/nNExSuuPO8ExstR32odixpXq9YM9c1vtfLcuEGv3VF5
# DATA QxGMaWQ1QdSyIOr1alY2gdD25PBU0MmF16oHvVpvpaCChu8FQTAMWtVjv17/vNz0On7ZrzW8TkB/quU2vpQ7wZqSW0XzNQIKrVEd
# DATA 1puft1peyy/XqR749XOocyawFUxc0FqbAW2L3EeRtypnrZFlQC333u/Ue0GzVl2Jcq1Z9fyG/3mZ0lqn2lJu+eNGneL+eTno6CuX
# DATA ToAfXAJ0x61Cg+6kgVmgu1a9VqvXdwDd9QfNPOgu7Hd69Qx012o2Os2GAd31W71q1wLdtfyaX2/dAOgOTaq83d7weHixbi3y4b4f
# DATA US8QhyUJuLCYt4KKq/GCWbZclg9a2S0rTiqdQyuOyIK/3w5rnQf+QoOqx763KhtO6hm1BLY26catuhpJY5bnEXIqbEHXrd8qUCTa
# DATA rWLW1uaMGfj06ld1Gw1uh1pwXaaIQ7s5tJtDuzm0m0O7ObSbQ7s5tJtDuzm0m0O7ObTbS4Z2s2Fukmw+sHVbQGp9nHJ7Zf978o2X
# DATA HBnLpZBn03k4kvvRol59P5wPKzyT3OOL+69SDuA4Kr1HOdFm0JhZzPj2vdw7bsk3+jHlXmQ+fQfb8fZ8O5RP5DCZFUjxnYVg+NmV
# DATA I2eaICZTQHOkwx2idoeo1x2iLhzzccep3XHqix6n3iJ8e13HrKUVsB0MvXZZZTXHrJ+ikMdNUBf66ni2qhn46u0d7StJW93sJuzA
# DATA yATg1VNZ36S+Z8yCPIthHLMAXUNhG9j3L4tO2GLBa1EVf7PwrYynkGI2wxqKAYeqJf/Pia5+3sTXXDAR9pvrIty2IhzsHl8eVEFp
# DATA 43hwNOnKOZFUD2W6vep7jgOxEkPfimHbjmA+eht5D2+qFhUZ0aDnF/fwJlt5PIwxwAuTE30g+d0BVDbRh/Ax/JQHOrS9lMySWYl9
# DATA mtRKR/D6j5YelDRRyWLw8sQoEm+90Lmk1vG5cWqGKsQ+BUEBwswZ6gB7Uxg9KiR9HJz5E1yTo3SOdXeeUrEE05gtYksEAKfBWYGR
# DATA l1H7OEnmydrNoS0GAJMNvV86HUe6I3qPZi/HmCENGYDB7buH3cEqQYh21tecD2h4cQ4WO0iss2S3W7LObn3B7daLQmGfujwQL5hb
# DATA C8GrRt8oJwnI1J+URbcV/6DLx0hhimxlqD51VaHnRIHjOrCpKwpIV01OXaMmtR6eupsSYqH+IattmgKLSL+RIK1qWGfV9kxBmvf0
# DATA 6InQIhU4leansi0WYZ7VX+YkXUIPGyUWY2WfoYLRhzRShhICk5qUN1AUOvkdvsEYJUUJbo7zRyz2KlGOKIt1jN81E7WY54AUVdEz
# DATA msdJiZXZOTZalT1noWnFexsfwAYpgiIrAEcwtkT7QyzMbY/1PUBXVKx5m1LU1xF/W0tc9Wl2i9hQEjj3SjzlK3lLbJYVVSf0GPPp
# DATA UQQVq4pnGdVTVhYdewwqUNSXTdHVL1yN8UskYGP3Sc7SdJbmOkszN045j6nzmJ5noD59YUqJQaqUFZPpdMwqddwgMnnK0UiaylqR
# DATA xIqq5yVxVpRkMILuHJoR1qeZCsaeFU9W71S74mXEi1HA3mErQak7SptUy40cJnq+GWM34QIOR9jAIALZDgq2CxRMLC7btNp0p/Fz
# DATA M91Ff9l8v1bp5FxVnzffrWU88+bHs48Ry/LvghwX/8Bvbka56MIQlMsPJxF1JjN2LZZxZFFbhljf8Bvekb2SEdSrdEG5ET+JFIGM
# DATA piDYKjdalshux97fLtWLAb7OMV4iZOwhSbHmIac6Uu4hYGydhOlQtFS1hU6XRqP0Kjg4N5J/H59MOf/6NE7N8rlXq+Zzr962cu8e
# DATA L9Qg2dzXqkyCYimAznOWoxRpTLlL/MKjCPgibNb11CFcESq9gtzKtcGLZ1hjc4ZZDVry7PvUp1Ls3kl4KjuTCUyWb0Gh1tVaDSvf
# DATA 5jCleJmMDad4sphjyIFo6Sg/seIRg2E9VPNodqUoeGYSdowdjaNnIO+aF8i7N1EFEpGVyNYHc9lXqHa1oFrIvhJPpdlEPZKiSGme
# DATA KkqpIPZJa8R+9H4SnmArr14aYL3ZbGngSfLM7sMvmGXvb86vbDRQCL/p/VBb1zqT3mFOhXAjgO4TeuEx2RzGTCcL9z41vJFCO/VZ
# DATA dXg87TPJzxtiHdj7SISCmWmFK2b5xKzKpDTQU66zJi9a9FVkmz2YXbimBZszLhsYJeOMYyBvoOk8vIeryusy8fw21bC+zqvQqzV5
# DATA zxBVVGwLZBcCTZeUI0ZsN8bIc12bekeLWPG9mBurvDdsNvKW82cV4fWiOCQyjNcgnkNi1uZ4/b+nj89+cfrN6VdgbD32Tn9/+rvT
# DATA x6f/cvoVo7e+WgV2/U/66ben34KxdfbfcIsnSK7TP53+gX76+uznZ78uIRwKk8L6hn77N+/sV/ipTHc8pt9/wW96fPoNvfmrsy8Y
# DATA DwZklyKA/YK+/hsFSD85Ztfz4FLJoH7oMsc2D0j6kDSGD5SapMYFJovenNXvpUOhDIvmAl88xvQvHosLUtotXKgDnD4HBwAKJfwU
# DATA OIy8EZW3e/aURv40HG3FeL2NlfF+uDQxdRwv29eiOoibBnmtKZXrI3mpWpgtGd1T1XIUUzyTZfF+qY365ndzlfQqYV5wGaqYiBa+
# DATA 7MyP/n/23rXJjePM95zX+hRlOxzdbQIgCneQaupQ1HVGFx6SsnZW0jIKQKFRIoCCUEA327IiJGvmzEyM43hjdyI2YuLsTmycF/tm
# DATA X3Bs61iWLfnFfgH0V5hPss//eTKzsnBr9JVNMmWTBApVWXnPJ5/M/P90vBzQa7OiO3em1/0wBR2kLIgxIKm6yzJUDi45L0Fvg71A
# DATA IiPMUAVzihien0N8LXhvRR09O6beTabX4pxSKV0gex1fGVfbM4ut7GmhvY5PhUN7OXPg/M0BTfs6nRXwQqy2XJYFcBEGwEbj/wmH
# DATA /8sZ/aViLuSCBf26Yo3qIjhgC8kH1BRrQwlz3tenLMc1EKpXnIT5dL49UVsjeAsEi4REwdi8SQfFKZcFJxSnch1sRAZ7wL5e+IOw
# DATA ASeB6y0cB/2csuRoQIs6UxRf2OFihLE2phrCa8idFPPEEdamgNkxAvOAAhWXB5xT1MbhmomGecpiBrF7ZF1MomGoHVW8fIbQsQwN
# DATA syUnNgu9WOwQA4JylDBHCXOUsIujhG045Gw0B9rUdL7cacBpZgHnMQlwpDBHCnOkMEcKc6QwRwpzpDBHCnOkMEcKc6QwRwpzpDBH
# DATA CnOkMEcKc6QwRwpzpDBHCnOkMEcKc6QwRwpzpDBHCnOkMEcKuzKksEqr3OGfT0UKq3er3dYzRApbWHreCBVm54tf9cp+o1etNedo
# DATA UzXqHRvhMtpUuSE5xGUkZVBhRUohZfl+RqlnvuxKvl14tUz+m3dmQq82/QsMvVlLA680M4FLqtLA/XLNhoBlAm92G61Wdz7wWrV5
# DATA 7qFnQG8VYbEJpMyvpaC3aiMTQFgNgkZ5oVnQ457vN/Yr1X6p4fn1Ywhkq+tE/RQAMm5sGkAm7TYDIKsGzdoGALLMFQDIqp12t5gC
# DATA yGrtatgoGgBZu9sudUILQFattJvNCweQ6Qa6Fj5V8KuaQpa534yOeoGgugltLBuE5o2l/bjOqQVHpvVoC4syS57ZdFmgUFMWSMl2
# DATA PJQKS9aEfTaIMm/OeBTEMsBzPH8x3iS/SnYCTKolHsmS8UhKpswvsyxZ6KsuvKB0U8+1qPf2U7tkLvoNtueWcdGazWaWhoZV5tWU
# DATA sky55ebKYo21k71xzvdg3IcOQ+YwZA5D5jBkDkPmMGQOQ+YwZA5D5jBkDkPmMGQvGIYMdYFC6fTDXMjLRJ3dYo6d7vxpRGZ3mOx+
# DATA 9EkODtX9cJct2Bw62rv4aRdV8qap0Hy6DNbReHvn86i7LQ/tfK6DphYKEyQYtsPCkCzUnbx61U07+Jus6qwPbmxL9HZuoiv4eOtB
# DATA eoytIzixL6w5DvYR6vdLKeLYx5r3Iv30FCWVlTxoYjzeVr0V9Ikl/ZSAYefa7kjt3k9+BsPuJqUPgb9Mv+18zk/vjm7ymQyKE/34
# DATA I75G8ViamkyCTdbfNBl+U2odJvTc6NMaRnn+htJ3prxXSDh98scoP3sPcEgqe/5yTNFnggflRxRL9oktf/OL1a9j0ls7jPrb25TU
# DATA PNK8c51NW0DeVJZQTCjJpl5QQ+LUF9iNu/N5WmGsyxJ3+z7KOJuLl9YgFUvkquSQGgt2Pk8zDEWH4owoG6OXFTmPJd2QzujaNX1z
# DATA YTQl0+RzFfMbcidO2dF9OY4ITaw/xKm7//jyX9SZRmDzomv+DnUxFImF4PP+zpqwcTzSDvsejkvy8sdi6F+kdeELVUd4Mqnb5GJV
# DATA Vg/czNT+m1LPdjGD1VXPuiFXqhazLWo8HYqUsBD6uDpwK6MLr6wzcNM2r54a4wzpcU9x+drdhVXz0xyY62fWNYl7UFlN24NKFKKi
# DATA k2TmgEuixWdQoj7Nh0yfqmugeUzGip1MpCnYg2hI08VlgWIljR4K5zLJMWOczsQpdSacvsTzry9xUpLMVdCd4JWVjL9+PU7mXRyC
# DATA B5ED4qv64HSwh1dN4kE8ppnZWqbMVRSteHaOcF8EaWZRY+O8UTPLRExOyZrxMktEUqV5he2WX9TSwILZNHJi9DJ1CwQ8pZ6kIh+2
# DATA 0Psjsspy4noSLXtE3ljespoXjzCLBFxPWA+96XjCUl+Reu+IRv6h6CfESurDiNivEfo4Tnn0OTqin2k4zoRyJtSGJtRc/+pEu5xo
# DATA lzX8rjS+roKY16vTCEytrGyVkfJ6U3Sh7KaEkWcUxmhoB704M0IJQkAPYAXvNkRsUHSsqRPIXFjBx8JH1ByDftSF4g1Et+F8EAmp
# DATA YRh2NGbspPwUE1EFfFBy2pBWzy1R0nLwlE3gKYNYio717tXndUCUMbvRRAJfPq++G7t9hJt9hz+tvlObO4ovxJ+fBXSKnXsnVMlv
# DATA wHBcrZOflkWGZcFePS2Oz7OidGTD+DWOp3u9tDF8yrB3lvDQuKTpkIxH1qJKN0yjPe/HEWtbtdk89PQJeliNUxabG7F8L4xNisNe
# DATA ODkPysAZ8q96svx7LUweeexst9AC0MZVcCeTXpaME1d4wjxD23Q4CPqPKK+0fCCHh9umfWC6GdXohUMuAxZvwykIrzMda3FdGqTO
# DATA h2mRNsOTwhlK6/MtbdWSb6/SGC/7/pipM41M7VO2FdW5MFwpZIjVoyFYFpKXLE0niwmJoneFyaTg/Q0DMcJ2bxh9Ng2NgiJVUprQ
# DATA gZUw6WHa0Qu4JiJfJ6rinkNupt3USfPymDqoez3JyQ+p7rAKopZqNhhSk0mURq5CbKEq1KhBwpOF234EKcg5U1blXsCyiwr51w/V
# DATA JJOzXWnIGVHvbnYYflotuHayFvxq0Gc7Qk0VQptFA+OAMySZjjABowQG49ahmhu0RWdRdjoXPF6pQe6yHPlYsd0o17phCBFFTLXI
# DATA ogiTUdiOmAgr6pfjQ9YzNJPwYXhwHjloj30nrYDF9VmYDqUKtoLKNTYXNQWXpl0D7trQ2StSj5mGtQNQeSijDsjAhqmOHRRejyxC
# DATA 1C9kGauAsvAhVWroQO5jq5jaY3NloSrPkWsjDcL5NZxfY0O/RramObeGc2ucck1opQvkwjTKVZXN0F9hilM1N96Np87KWOfdYCbj
# DATA So49b/TmZQ7s/lYnF/U1M+nlXQ32yGmu6Fkv51J6PhI7Q+hb3O2KaRB0xC7IOCR4Vwv9zDaS6XW21faUHeUX0S18yBv68QqJlHra
# DATA 9Iz6u5nnl+X4JoaBMRn3ZLzwmTtcHASP5Y6inJMLR3w0b7XvhDfJcEqsMt04quppE1X93US1dGxU/cbGUZVtP4gsfzoubvr2NHbm
# DATA iolfZVn0fCt6pTWxU6uCxp8l5wJ4+gfe3nXepzggE1tuZPNjPLj1skgrpFmIYyF2HUwvZerciAb3iRzHvS5BpBXZ+Gas9mEurXDg
# DATA iElEk8GOZWpnFP7/lmzTtp6g0sS8i1HSgHRkynAQ0PAO2M6IHiUDDTMwRQVKZ7EaSKnohGqyJZRUs/fXQlpiSI77eYZZ8o4teksH
# DATA PMxYaKLwouS8TvSLX0QYUti9MpwmEORPDsn2jQdJ6kW1Y9YL+6NjFo7nSjVdPLb9qukysOS/7Nmix+/iQ1ripwpMtnJJowwnVvUR
# DATA G5ZL7MWwyi3W4XRMNjGZdDbt8L8xvPAb0AazDMKjX+PvRdrhv86eMI/wT7MfZr/zjv7u6OvZ97Pvjv4LPfkDfVLcQmYcglgogXPI
# DATA HgMRnwCjePQl3fDbo3+ih77DbT/Mfk/h6Cd/N/sBuMRvGYNIQTrm4bMwwzDVK51YcIUH8QQ5Ss/klL+SOxyNxGDhJEN3lgiTRXSX
# DATA SlFoBDCsDMGDelJt9IyisE2z8XVww3t6GwMNAIxWc2hDazKhC+yy4YYLpXJxaENVR/Rt4Gxo4g7/snA/tq9YHe79uKv2tJw72pAj
# DATA kAEbRglXdoc13KzYzh1r+PrjUR+9TKCdIYO4M+0HIK/HE9bsKXgfou/nvivd58WLX9gYT8+a/U8Uh+mAe8pEtkHBhRJPAr2WFQwF
# DATA HbMANDy+Cq62WuZb1tPCGR6fBoczdCP9GUZ6zS08zQD/YngKL21wP/+xfaOh/YQj++UM7FIt5/LAYhY+rZZzEXDCuVRiBQAkIMX5
# DATA i9pWYvU5x/kEBeLSVFA50Nb0JuoExcObr2VbsZbohpU0ZK/ofL5tSCQ0XtY0dskkbvOKI4/HGhXH/DiuJR2aaw8TE/1wOo69YMD4
# DATA Nx7yQzIbonaEpfGMTZCxAMLHOFiMwDshvFFqR7VaKyTrgYrz3TBIECG27doTuGLESGSvjlDqZG1dFXVreij1y9EKHa3Q0Qovila4
# DATA 4VCz0dRmU8v4Mm3805j452HhO1ahYxU6VqFjFTpWoWMVOlahYxU6VqFjFTpWoWMVOlahYxU6VqFjFTpWoWMVOlahYxU6VqFjFTpW
# DATA oWMVOlahYxU6VqFjFV4ZVmHVr1Sq7VOyCsNO1w/rzxCrcG7h+cSkwqrvlf3ifr7Z/Myv58t1r16lv3vlaumzStMrebWSV67vN5uZ
# DATA XGr7rXK7O4+xo7BqSzF2lQWyoZz0E4BfMwvwq5b9OYJfpZGWtRxbSwl+YSMM2ovgRIsP2Khmgi+Vm9ngm+WVoZtkZkKvFKtrQq+e
# DATA KnS7RBq+V6nU9yvNAXWt+Upzv9LcOKf9RRhh3feqfr1Xq1bnQmlX261WeymK8uTYQWk3GjsoTdDCDtY61Ua9cyx2MOi2urUMdrBD
# DATA f3dKFnawU6vWqwY72Gq3K62KhR0sVSuN8oVjB802NQj/7200X1/D7RP71luwi7Q5Pvc2M1CqqdebIXU3UZCT+C0FGFbVSlxpgdaH
# DATA hcWFF8y53W2jURdIdt5N5p7nww7wavLHDpOt041zqKpNJ2SKGLnZoG4F84aKhQ3MRtbeXKBHdLXsVVzm7ZXFlGzSSvB98l/qjz3j
# DATA Xk8cnMvW3HyerDFb1iaZ7QkHHHTAQQccdMBBBxx0wEEHHHTAQQccdMBBBxx0wMEXDDho890k2eLFEFIaHxVH9Hd+1iheKxVzNLNU
# DATA Px1wEe7IlE1jvl6XQzJ80A2N7Br/Ci5de4CAQ+//+z+8ZhHfOmE4KnxM/w1BW6Nwb+0WX/l460PWUudzdLxQg0DoRwmiwFMeirCE
# DATA ZQ7fIC5e6xD3Mh0vaCUIccc8hU/8rrfto2ySOi9MJvAjhze8//jV/4vILKR9u1wqXpOrLO6JrgFBapSZQ4i5s93Hne12Z7qf9zPd
# DATA JyWFXYWz3nMutvWYsHfQNMwTBe9dVHtb22UpHOypng5/do5GXgQFbP4w+3kzwBYlAU5LAMv6a/VZ/XeY2iUVQV7TDY2uzWtwPQZe
# DATA J6YfkgM+o30XTkhULZYC6gXRuODdjybsftKC71IBRbh8OpLjyapwM8f3g1TKaATRxrjLZ5FT0Zw5hZuFcn4UwlQOjNwObKLLV7p5
# DATA SqdgrRbkjCFnDM0bQws9qhO9caI3x5lRV0MM567UVyZadGKDv/g0bhlFnHtGu4GaYbQ3VOQvpaGm8JFjGhbaELfo4mZRkkgC4Ffh
# DATA HtV4HN6Qz/IdokMDN2Tf1m5ZopmyMfjrAVRn4B9LlWxsHgz7LkS1w+G+NsN9UVKgT6KSPuFWsxr2xW5HkYXmj6vv5e253LM84E/P
# DATA ArzLyosTclfur+En6VwV4sodtAoqXbGtBLjy4CAWsaZ4CsGYAHIsAlkZoKVoiUTU8IC9UCLLJOYhjWv78CL/AvIs40FWvUhUisj2
# DATA i9PxLoAgDNWOQDTqu2wo6zOn0mjU7GC5sPOiALRZeBObJE2gyTEt5YCxAQvKnDH0gCUIfTb+1alL7t7GJXdPDpiLla6L7h3YIugI
# DATA A2YDUHHsKfXvhElf4YjVcRRLKIsOQ/GxpI+ofVMRyCT1tuYzwmOo9kVxb9oPJwosMFZxSUbx5OxFlknZ5ZVZ2pucsMzeX0crU/2S
# DATA lNn7ECBCPrZiipANiGJpIr2OogXN9oSRRblLnTguxl2yRgxPqxseiOaUHtwmIgmPO2Vxh0v6gOlvzFwxjY5LvzVNDs9eWtk0PQPF
# DATA 9d7GxfVeAHA7L2ZQX5/yqJKeaOmbxkC93h784Y/CQ7H2WwEUtLxePJCGhcnBkENjjbqhRwU1Bi0MqBzwqtgB340eCz6OoQlpYc4L
# DATA v5290LIpu7RCS0fhE5bZg9Vlpsdz1SuKciCupeUl/gjsw8cwQE0oEVZgXxwxLI/cVuMEe+O821y+XcZ3UScEETKMe2J54tiUN5ry
# DATA 4TkWTxgC7XIO/V4a96tfIqVNS+S9UCnXYfiYqJ8U4VLOB4V6gJHmJNaGCPXFHh/vQgs4FEFCAQOqVsP9G8+sEQDMbh7KokQbKShd
# DATA 0b87hzazmJBTFdPlEubOhDF5EfxsVhDO0eYcbfOONrtKOR+b87GdcrFxpU/uggSnZUouMz2MgKjcsDGNi+0pQg0uiDyX8WTpvSew
# DATA 93mTNZafGrxvhmfC6vdjQGdpKKa7si6l1LjjUGe1DTlsB9pbZsBdPC9Qu/a224NjAXcSQAq4U98twN1SbJwvlzU4rrgx5E5288Bd
# DATA iA/CGBMKMlSKOa/mHIjqgdR7qENY8NnVi4z9wrZ27wALmby/qF5c7eXzfX7kQfgYPVHHeop+WfNYhR97i+4+tJ+pFNe4CVci6rRp
# DATA it20ZKlNnl1Ine26O+hRKN6nZHkOw8OCLfmsdJ2lE4BD6CD2fG5pwVjB4vSGtRFNk5TpjlVn6iwoTphe8cBNQRt3vDg0uG8Rj71y
# DATA 92t1bX6x2nbmMeCSCqxcKnK9s1o49VFTDb9Ue3Lb2ZoKvWklw06haBX2HFn4j6XrG1Ic+zJVZNXs0XQM0LssbMcJ66daAtkbQOSe
# DATA E+M5RchRLxK2x0F3YiHk3tXX8kd/P/vh6KujXwEiN/vdIjru35bi3+jLN/TU10dfHn2Fyx798w1d/C3//QTgOLry3ezJ0T8YJNy3
# DATA s2+UQjoUvkbQTqUh22Hirrypz5Z54Jk64/11sB94r3ciOYslovdqXwnPfrvjKBx2qAPhbwfxuN8x1j8839OR+E7hShDXWf+Q6box
# DATA XNpCEWWnQbpAoXoePBU+pobWWYuQexUCGqw14fHfwpNwHLl0RmA6hcvmyC0vmouDyfUoOkwuSOHUXF/19eNgcncCkQS/CKAcb74i
# DATA 25H+pTFBXFcYzdFgHFBus6I7d6Cc5FnAZs4QnZvMq8x0Shs2ajI1kA6KLBddUXiBj4Y39Ltsbe9NA2oUk5D6ttei5FEO1g89fefu
# DATA B14yChUpA8ffKW1KFWbKNhBci5MNaHPL6+hqE2dpG7wq2LnliXHoOWc9XJD1oLF0pzYaXggX4uUZDBdkL2xkLpzQWrg8Y0Eq6bLM
# DATA MIbC1WxoF0Gxs7IBoDksEnfCEThUZMqYgdrkEM/mV2RLOx4MpuiusYD3NmYQbXZYsKRIQvnSDu0Rfxyyg0K8f8iwRG22p5Geioyv
# DATA d6Mxn6JNko0JdwBpJco3q2FilCH7ZBGOxc+hfu3SXDniAw68I+jd+FMa0TxOXpsyMO5OCt49HW85oKBgYfNO4AW7Rc4KaASZ0bRg
# DATA khnyA7o4kA7uUSZHbfEec9qH4q7hvZzhkDk6OCGP1gUQmaoSlKuOeeeYd455d4HMuw1Hr1Md7Fpnll/6TOM8PKqnnWc4AJ4D4DkA
# DATA ngPgOQCeA+A5AJ4D4DkAngPgOQCeA+A5AJ4D4DkAngPgOQCeA+A5AJ4D4DkAngPgOQCeA+A5AJ4D4DkAngPgXRkAXskvd8ql0wPw
# DATA ys8UAG/ZCvRGFDyLF1dKcXRyGi3N9/qcQmm1kcmuSrVZr4ZzZLVSiQqgsoasZr26eepXN0qtUq18+leXaqd+dblRb1U6p391uXzq
# DATA V9dKzXKlfvpXV4pPrawr9adW1tXKUyvrmv/UyjrTrpuNy8zwTLs+2avPmuGZdn2yV581wzPt+mSvPnPjKj61ss6068st60y7vtyy
# DATA zrTryy1ru12XqrXLzHC7XZ/w1WfNcLtdn/DVZ81wu12f8NVnblzFp1bWdru+5LK22/Ull7Xdri+5rO12XfYrl2oqNE/96rNmuN2u
# DATA T/jqs2a43a5P+OozN67iUytru11fclnb7fqSy9pu15dS1rbroVT0yvVSr1or7terb9HXrNOh3qpVK+2lj1UqdX6sXFt8rAJHR/0k
# DATA 5piagFhweb+WCdJvlMulxZhUi1WvVK32SsVBueoVe6XiXG60qmG1VV+KZG+ciqZeTmnq4s+xaOqNYhBWa1maut8s+6VqhqY+x1cH
# DATA Tb0VNtvdlKZeLdVqlZahqQfNVjcopjT1il9tl4oXTlNnZ3C+xZv0jadTFts1Fj31tjbEYW0/Mw9EN0txy5bd9EaNOm/QxPZMZqIv
# DATA 7naswc8qr+GDYJtty6hZ2zJWAt2tUNez1qW4lNOyapZddI3gYwm9oBMf3GjSj/hT9FQpflGgVw3gAluxBFtaCG59HqYBemqrqd6/
# DATA JstW5tfRkt0Haq1X1zCzDKD2gqae7tzciYLs8nZxNWzdLqk17vBldY2d3OxXd1B1B1V3UHUHVXdQdQdVd1B1B1V3UHUHVXdQdQdV
# DATA f8Gg6qnFqLQbtneMfUep9u6J9kcq/HFTiFXcZbOt3D9kXLmIiuQHcSfcFXQFXZRttmjU6TURmcjDBtktVau1Kl/FLE9k05JdzUbn
# DATA qbFCnKvf0Cg1IB0RgwtiAmG23YYEHg0UbCT9pSYviCcdhMyFiS+o5tw2CgkN1eF2MVer7MA4wkGV7esffaz+u7H7kx/h3zEH88n1
# DATA vRyVq8Vp57L1FuH0UBXY/Xw/GEb9fnCjlBv1pzTtT26Uc5CMu1H94iOOCk9jTVw+0Xj6+9O9vTCRcZEFyLx7t9+9YbDx7TDqb+MN
# DATA 1+az52cFv8E0+TejVwVa/yrL/6Q6vHOhSAAigEOTfASh+fGjSKDyfqGkg0TnrFgiGBVE8AKaeiJ0yC9UdQaaeBPI803IXNY1SJSE
# DATA INmigPScCamGLF19ZZ05xRkcdVdYsp+biQYk0ubkaenptJLv3MTIAsfVnEYOxD5UAqDkYkvecIxlIPhxLivQ4XTqnE7dSXTq5sRc
# DATA nGKdU6xbovmzmmVxVZTsvNEY7ZQ1tLJxMlJ2t7OSbntTSONCmGmVdpsCWwzBm43akQoa8ztWY9ViVUyjnZeky6K1FuTozH290q27
# DATA GJqoa9ERF2+4lpv6uYzbSjEtJV/BBo6ZUA8MIFA3WMbJs4r+hAXqJbgEWr6ejPl6qnsTYrHQmlJqc0BsedaTjPOEshXFOYQ2PiUl
# DATA gnGtOYR85C/ucnTCx4CoiawXeirzMI1Uq5T6ON2vKbuI5fZSpVs1NOr03zeGlKcNKSjWAe8jSsU0HxbqicqhiHUsCt7PMXIuPNLu
# DATA TaFbrPXHlLlS8HjSkBloBQ8sAFTx1OYyVOHUoiDjEgp90nOjj2XMSoQIM6iYXmXOEiTrcuS26uIlR1Svzo3F5MYkHim2AdeVeMxq
# DATA clA/S6YjjNDYcgw9Z6pr7bBj9f+T4JHAFWAVsj2DydfoUBWqHlyCg+AwtahkAJLYw1ftPQjZkanjxmDXwDLFGERsDzlct6LJumTz
# DATA +/G2T2PKtBYGw4DrHM0bdMLfgQfFs2x7rQrINKisXqDQUFm0i6KEha0RlxxLyQUd6sIjQ7ZRgnI6ASJDp+FPeoKRCspp1g0DOoO0
# DATA lRlTjal22pRT2UB9Tj8+ZK/vPGRNlMGef4GzdNRxBqozUE9ioDpz9MUxR1eamVdcWNle4F9EmPUzdqq0GPp70uMBCbaKslDTR1iv
# DATA R6Gwrqr88rOlJnoc0MHayiG4Od4ic+tl6qDnW6o+jpbZ5NUozm3yUkfNgj5/W9ZeFo+JSetvx3BLyRsPh20dHaW+dOv9hVNm7MEn
# DATA m2eFkLf1LH/hdM1BwPRGGq2V/aqyGXtaeZrzRxtjbLAtF29WVpmWB2Zex3Rk2ZKGwUmDPexRPV0wmK+sgZk1Ry0H3xy+Yr4uvDqN
# DATA UPMX9balUiwQu44lfAzVi3MUkXFIpkvQIqtbAT7m2jtOv0pT0ATgXvnW/YEAvyk3DQ2Zmxtr+QaKiLyfnbWwDDio76MwHvWphX7I
# DATA 6x7Ii3T+wWpmirgoMskZnfCs4TgJUHE16M1Yi/NIaY6yKj0dXTX5M8Y+Zg+6PBUzTWYY2AkhM07GkmCWoroqVdprInZ3TEZke7I+
# DATA Ynd4vcFLYPEf6uipizKTZgvcC1CVOI+QkwdjVs2OD4Y0ZaOfogHk0HVlXRqbOzLZW4zNCyhS7LjJzoo/rRU/X+Wcn9n5mc9swK+c
# DATA Llycn9nwxOd5HAardiUxX5fBX9Yrv/TD649Hsm+HV8HJlAnjaaJ9rcfwjNNgTL9nXTIA38ZxAGZ/Y6CxMfo/5G4QEcsCjPUNKWPZ
# DATA TBPmucJqlR2/Kcf9agaxWoeXaR5/XH0vSp3NNvbbr2EUL6aM19JN6vCNERPKMN9+M3r1WMS0FUw2D/RFE8/KccVSPQFnmlf9FfSP
# DATA oioXsCeE2itlwvpIm8ct7LS+kvKmj4tuedPY8kaOtAMbUMdAfcdcHLE7x0aNTzpZzrh8N7G77SVkMellGjuqGzCpX9eoZO4gxiGv
# DATA WWjP9LMLqDZrBdIB94PpkOZDWBBIJllGtUl/B3AaNrt4jcCiDKFnH4PMDIS09DIF7zYu70dk79iLZGwJhY/bajXDk/UIddShq6iZ
# DATA 2OARCMDmMMGGNZ518IxNjCheq1CG0jiIFL0JLOlgJD31XHmmDhTVO6abSDIZa7lHDJJnkYucFrvk0RyOaQmHiVfY5kFMzLTqxKHg
# DATA o9TMzwMn6gCVjDKDkaHticL7mFHoeE728zZrsoDZ0yRqw8sTxRYye/bfjr6e/eHon0G1nv3p6Nez72dPjn7jgZ1NP/x+9u3Rbxbp
# DATA 2f8y+2H2Z7rvH2ffH/2G7p79gR7+C9371dGvcx59+oGe/N3sh6NfgaKNoIWk/RX9/e3sW+Zof0mP/DvdApL2Hz26C7zuX1Ow31Kw
# DATA T/D07LcUrT/ykxTEb+nv74HlPvrS0bWv/oSQOrF4EOZBlhNEluZOcV/VpmYKEF6fl4F5tfyuGiECbdPmBAnGziky40b9UPHCFO2K
# DATA er+xhtozGyw1WtdStO/hIeqDQofOzsz30u7hsuHZVolcHDFb1arEmunxBa6YyfzdrTBIu+tX6QtXxlZIY/15orIpXGZXR3okU1sr
# DATA FiZ1Lygre4NCO3dS9p1eDJ36ABBzGlOH2n6lDGa3kyJKcm9C5bawB1x8vmSxUCe1H/ZvIq493iZF9l1ie6mCRHpDvTnlJPVvtQWT
# DATA tqanxb4+NvIOe+2G9TMO6xpvfbLR/MXw3F7iSH6eA/lG4/iJhvFLGcWlJpqkp7t9n2pTuQhAtUmjbA9dlTzuvJXHh8s5JzspKQ17
# DATA LJURTHqShi42QvZkyVZWn2l6HgiZdtw7nPQGaYFZeyEDnRsKWYyheBMi9XuxZ6Ir4F3NXObYDGNPWs1yOG/Bu80/skB3ImRiVnSW
# DATA JSzVqyKgZBKPyNrqKQruJGghw+SAnVgPaaoMIJvyqx0lok+hs7QNZ4TjSzu+tONLXyBfeqMhZaP5yoaG7+XY7qcx3c/BcncgaQeS
# DATA diBpB5J2IGkHknYgaQeSdiBpB5J2IGkHknYgaQeSdiBpB5J2IGkHknYgaQeSdiBpB5J2IGkHknYgaQeSdiBpB5K+MiDpSqkcVKun
# DATA BEl3y91it/oMgaTNivNG9Gg7P+BirVZ7tWJpv1wuvkXffzGfj2G1uQRv1fD8RqVXrdT2G8BbNbKPtf1OvePPPzbwK1WvRI+Wi3m/
# DATA 7pXK9MErN/KVilem/9Nv9XzDq5Q9wLP8fLnB10q4veqVm17Zx924XPSaXqWRL/n2W3knZJZtVe5Ug1pxGdtqSd2oIj71fb80D2hr
# DATA 1Vp+q70slMoCjM+mpJWzyGAJ1wJ41dLqW86SzMOgWm8txLBUqp09hiW/nMawWj7nGDab5xDDRi2NYb12vjEs10tnj2GZm8QFlXKF
# DATA GsmZY1gply6ulKt+4+wxrBarF1fK1aZ/DjGsN865lE8C0pNBSIP0ZDyzQHrNStUvN7MgvXlsHl8J5kF63U4zrKYgvVpQDesNA9Jr
# DATA 11sdmqMbkF6TrONy48JBerz9M7/Oui+U5/h0X1gPLbLoMi4hv5Gd9ehMYBsLLlvKe2x63M6XOuHeTibkOULfmyGN61GQk7jPO7/L
# DATA 7PqWJW+G882v36uQebK26ZpaQZvv7M8tW0lHMJ7eeJSx3I1jAUcMtC8cG8PyJ1wCqixzQLMfzgpPecEW8XyqNmVLA4VheSXqWF5Z
# DATA vh1q4RUFxJpsVmuWTyaqbgx2CZNVXG03V0P30hLO2WWyZhaxWNtUcq1qpJzd6wuHpwKo9SunUWlBnWw+6iCADgLoIIAOAugggA4C
# DATA 6CCADgLoIIAOAugggA4C+IJBAFEX1ERxl63TXIBDnzlI+I5zLMNWvCn5wafDdqW2RJ3/ZRc/5lFbbnIgIh6xq4Y39ZXi9lExV8pV
# DATA cjXqI6PufA+pbtvZ0Y+bu2/y60xF3B7mIvDfhrrb21VPWL3ezs3h2lwCQE6PWGn81HtklHy8e+uxfoP0ZHRF2bmPVXdG/4FeZ88x
# DATA Rjg6tr3zeSYnb/IhYG0rcobuzKVquHuLEsTHL2GM8rwdzY/PwSEJBTn5qTB/FDT3SgqCt8PmXHYa+vGWOu+HjiKtlbs06rKErJwy
# DATA pvooDLx7cugYSRhRB8uYO5OwCVu8QO79SL19Ryz/5WVzTEom8d5eP5OSXETtHLVIksSBfoTvn5giUEDFeJdrpbb9kzZ0HpHcndxe
# DATA 5qc3aRJBFTumISukjBm2D6XQ+DX0tuIrfqN4o1wu3twr7NG9MBZ/jhtus1G/jVMLORWgbEPH5R19d/h4FA8h2Bb07wWD0YM4+2zR
# DATA X3z2WqFYQ4QoIUMqou09BKa/yN1Q0ouGvLKJO9kDtS2f4tH2shDrVExSgHclM1kwEXDHbXy45jOzMe56DS5STrz+5aeNm1wXd62J
# DATA DEo6Vy5iBU4AkHCjxFzXvlBzElbG1whGXR0+T+v+TVU1vtBtgKfAE2w34iK8fWf3IBrSxKrAp8q5Xj6e/PKX6uJB2HoUTeyfpLe4
# DATA szPp0TjtvT4ec+2WI+nWOI30cRZJPfjlLzEfvH2HIhQcBBHN/jj70E8PME4uqcwnbEXxyGpE0j9KQ7n5Bc/27TyRMpI4Z82LxePr
# DATA InokCjyQPpRT3K3QC2maptsm9TtmKrukq+PzcVGfpnWZTg9FZh6TIW/HiiUFqkphSZBY46dHTFDWc5y1r0irl2DEp2YO1TotG6dl
# DATA s0zLJnvQ2onaOFGbTUVtVgqQX5TYzetYd+HRFWoTw9CWbdHCN09PQO0yVMbFFKDLD/DB20ZxJNcH0XA6CY/TsdbPms7JXDCSy0o1
# DATA fF4SWvaGKE3o0joJa33Ml6LNx3WhGH+ILovzO2bhDCodXkDryUoTFycFIPdnM8asJ1k5YX5ks5SXrCVveApU5DuzGaE9OGlWmFvT
# DATA pPOD/py69fp3+Zu/y89mMx4snehdpc3fVcq8ix8sn+hd5c3fVc68ix+snOhdlc3fVVmQWr9VPdG7qpu/q5p5Fz9YO9G7apu/q5Z5
# DATA Fz9YP9G76pu/q76g/36rYd6l9VVMG16prm5PX58DMXU9VAjSRSsRWaMN9X2PBK2EozM0lZMOTEZIzB6ATeZJ+gBSS+NMlych+Dmv
# DATA nPOqPBzVQdEKhyyk6mEHAQctQOGBIYFZEaOBarn/1EP/yjADS/bLeNtTVSkapjBv0IpgGAQRpliNJ9cD20DK/NkXE3LQVjd1Wj91
# DATA cjOl53OmdFIQ61OXBeXNXek+r4tAeFrym+fM7bTFS5fCOlfiZFlDkE8empYqXBTIjK/Byl4BcdRnRCxwQ3lzL905qI0r8Vrq+bKc
# DATA 2KHcock0VDShkmQMrdtKoTUYs8gVHKNkDOFpMqvIvmL+Ka+9iFjrSKbxvLULOoyYp/OuphweUAWVKjfyhJ4KKerTO/axE1GoQHtg
# DATA k7H8JL2cGTnQ5dNi6CfPRZh9rBk5px17mZLpT8dSylRLZyw5Y2mZsZTpqpyb+YV3M680sp6+prqu+VSdA5aVPoQHYEj38WakVGN9
# DATA NEbThAzwXCPbm9L8mF3N41BpYC/Ie1NzMQrgljJ4rKb4XIfmHMsZq2FRRN3cR+OqbsY8IlHpGn1lDJtxt+sF+3HU4dXPYRwl7BIf
# DATA a01t6Q5S8HiaMK3oVvDu0xDtdSk0EVFPeJ1UjhJj8O1LXBLev4hADo0WOPUs01ZCjX46EcONZeTA/O5oIhxiXPDeVTrb3iBqj+NR
# DATA jx0wCh8XBm12y+N5ygHoVqP7Wu6JT909AdsaQ6UGrzPlfjgRMyJJpZ/7MTayTEDzlQ14o4Chhla3pwF6Be82MpOCjkYjBd5GEOyS
# DATA u+lhYRtXGb0dyF12mXs4I4G+eIjc0eh3STenyjugt/HK+JrkvRfArhFu8V5sVOdxlc0tKgmYxVLAGjtPpS6VfBIP4vE4PlD63lL9
# DATA eZVcFw1XfU8ycYh9nfG0DQ0YxqCL7yo9xJumTRjuBppORYWBT1GW16XnDZbnZ88YFngWADl9suh4ChLCWhQLVCnCxxikJjyE9chk
# DATA sA1LapOYNLCpl4hpSLd3cUIdTcGMg1IdgEMUTABe9Chk+DxqHmXjQAqJydNkWe6hKvdBoqfITIcYmLGmFI+S+USKPXUcKehVqee8
# DATA coX4SI5KLkznPcKINg82mY20Vq+b145jDHMrvcrrnMjZhRJTCmsyL/Ur8yvP+FpfXku/SLMyje98X8PLJdJoUhaWMAu4EZ3v23jB
# DATA 5B6XrKmsE3Q6VieMlnK+b+WlE+z7Xt0wsy+8Pu2f0Rf//M5+UsQlva0Tx+PE5lv+2+yHo78HkPLon5k7+RUTLr88+s3sf4AoOft2
# DATA 9s0i4PLfmGAJPOWX3uw7/MMwy+9m3x79vcfoyy+P/pH+fC2ESxUwvYixlt9T4N/M/qzplQzGpNu+A+Xym6N/ot/+6BCWV3/edl9m
# DATA WuMYRhKbwlg0iqd7vQkzckRmWg2v/WgCdQ05RWwmYtOhtl3IlMKoFzC8VQZ8tmASmbkBgwKzMOAzqGv5lfd5xwX1hVHf+5QsRjai
# DATA HMkyncPpXuCyMZZLC+bigJZcLxNr/qirqSCPsjejsppb76qai+HtPGmWZKyykIJaw5S9JtQkRo5kuUFpnTvI8rbaWtWn5nGYPwj6
# DATA j1JSE5nV4O0A/6OSBVu3HeC4EY2yY8izKbxO0MEIYaBRwzAkIx8L8FQvD3luoChIOD8/WiBZHlPzVpsly5rT0yJaHpMIx7N0Y/xZ
# DATA xngNszzt0P5CuGYvbVi/mFF9o0H9JGP6JQzpUi+X5IAZ0J9i+7kIwuWSpHo0D6VPzJ4L1DKpJBexzPE6Z4Bsj9oYZ5FiTu6yKPPG
# DATA Z/XwOBZQoPRNLaybc3wDjtswg9rbBG6ZcXQjSioZRvuT3d3Y6ucd0Bwba8CifJAIFdD7IElNKBn5yXLDLu8uxSyCISBowmjIa0uG
# DATA dglrJ5IXKM8wCo0Xsm5baEjlW+2ENEYOIjIbDnohxyLw2DThDXbd0NEuHe3S0S4vkHa5yRCz0ZRmI5v4ss3701j3ZzbuHfLSIS8d
# DATA 8tIhLx3y0iEvHfLSIS8d8tIhLx3y0iEvHfLSIS8d8tIhLx3y0iEvHfLSIS8d8tIhLx3y0iEvHfLSIS8d8tIhL68M8rJUqQTV2mmR
# DATA l42w2eo+Q8jLJSvPJ4VfVkpepVbzKN88v1zs+8Wq59eL71TqDa/e6JcaJa/cmONa0r2tRRzmwG+WvRJldNXPN+jvptes5SvVvO/n
# DATA SxR+9RfvVnwKu1Ht18p5v1j3GnXPL9XzVbqlki/T65v5UjVfrs+VSTWstzqLfMAyRbv+mV8t5qtFr9TwveKkUm54xf16461KORtG
# DATA rd3o1EuLYTQqXrVS/CxfKtbzDYpUqZL3KS8oRlXENN+oH0PWNJFb4Oj5DXldOxpjttTm4q9xJLw2F60vNXcsoMJMfDvVRqVSOQUt
# DATA j+uvpuVJU7Boea1aNSz7G9Dyap0wQ8sL651qs5XS8qrdGmxrQ8srtyqNUkrLa9Qrvh9eOC2Pq31+vWHA3v053zQVFc5efmEFoG2D
# DATA DDtNEr2Ic1P5uuj/wx9q4TePW0NYbuysgr9ZsTyewmdD9uTBk0H2KouQvTSYE0D2tANyZR7ZOa0yVGHsVP2zPUYlttPYGDCD2Ipt
# DATA BHrsVgtcxdXsuzRfc3ZWrTEnjskJQ7Rz8DkHn3PwOQefc/A5B59z8DkHn3PwOQefc/A5B597geBznDacRshrm4fS+Mq6AY0RRJJD
# DATA LDe0tD/1DH0MvUF/99Z2f4HvpFK8ozuyVyiYx5/ItOYjDx92rvWzlYxr/k7h0zgaUgAf03/gQ9005uXHW/rYeRqXwuQx8vXjrdcW
# DATA TqSrAK7hsyZF3TE7FHSoGvyk2UpOIdwdrF5zsNodqH5BDlSfVC/86R60Zr9k6kpbxBH1M1qYe3Hcwdlij/2E5pgtkyQQyBqd7ad9
# DATA PvtZOKPIf5+zVvuyg+Tnrdq+/Fz+Uv32DY7Jp35aox8eikAdSlvLTqrKYTRmHoQUhSQehBCC4aO1UtX4BLxyvzGRRXQDs+fL05Pj
# DATA Ocggk62ZNnaeM0LPFB7guNuFY1ofaBbdQwQuVY1fMX/4/CQi4gvVRA7kBql18nTEap7GaVbzvDOonEG1RI0urVBOsMYJ1pzWjlpp
# DATA r12MkA336boZkCUl2hWsgdGLJ/HeOBj1LFHxp6abdg4ASxqXX1MyNNbodULNYjEGEMg5CharsV8P5oNgxJljjfnLlG/PRbX4Q5b3
# DATA lr6RaiMUUtDzXYBw8Ruw1flFQy98TPnoJcNzlw9m0eK3h8m0H0xEvfxQJe8ACR1RJ971qL/r9y9CtnjKmkoTzZ2Zsgb4XGs43/dW
# DATA RXkaEt8dT0To9ThHw9/5vovpj3fDccJSTFipYr69yMIw2ygfRGTAT0fUIMNzVqOup53onAVNxRmABysMEDG4z1kieo41mU7LJMis
# DATA Y5Ie0lpB3uDQmB/S2xgcZQqAtBXVzXJQqiiPyYFdf1QTOkzVp2RAkxNHyQppqTYAi1pXytKlgioQi0t59yHwHQ49Bq8M21RQWn6q
# DATA q6gHlPc5o5AVq95ZS5pi4elQayXxjGg8bbUgks/lwkxiVJO4z/hiGQdE42g8hZCXpzPN6Hgp92YoLzCL3YHSTd0M9fj8TD8sg8JN
# DATA QNwEZGECkrUw3RTETUGyU5CVE4unraWpeB3MtOgFI4YNB5hh2OLYSah097QU5JxYJKN2tDqkQh+FMpmxdB4ntgAkxsr+AfhJU8GF
# DATA zEs8SoudUlOmvotKYT9covS4qdomp3Z06w1e2kzj3TpMZ0fMXW5No37HaPGpyLCjcdFtrA6PWgB6jd6W1X4GVuGTsrCUBaR/TOHZ
# DATA 5gqrCPSYFcM9myzOyu4VGrqtpGQh4Oq9ZgsBrFL1+WXZGKFebt1helb7qZdj7mFTww9r8Bhjqdmo+9i2jJUjd/52mqCqwwxv8qfV
# DATA d7b70aDFEcWH1fdRxxxjUxbd+bp8TO+9Lmm7NYcp17amrMbbpiZGlDWGZqZ0sRlYmr06I51azsG4Y6anvPlBJqoqH7P5MAfm4p3U
# DATA pjuQnQUysZ3y7RXv0cAkYz7eJlOhHFm+dS9iVlMnZJgQtdayeAkGcTLpHyr4JX6ClWik2HmtRnhd0XAiQ2AocpjYJZn0YqUnGgj0
# DATA XIvHMlB8aKRmqeXytFi7t5UUpgfLTFmH6qDW5WZg7QQZ+CHNifvsu4/GbZouplmIOSp1DEBx2R2dmuXAU0Ldwqdqiw71ZHd4lYBt
# DATA Y95bCbN9ELfwCPV+odRpKopHiSyaKQoYl8V5ZJfVSk6YX821+WWanGTY+5D8pHaxF5qsgjeB78nmkUFwSUYWvA9pzMx5rJIXkRF2
# DATA qPxPCiJG3blQ4mS3irjDNGeehg3GuIWd88gq0/GcMKPqazNK9WKSTW/BjyPmfDS0ahW/mirEAcUyYUdMMO6r1VPtm4ETAdvgAmjV
# DATA ykoXT7PxM7x/e4epvzDEEiD25As5F8Ax7vO4HUJSl9EVfNNTbZPVE7TJdwCiQ59G7S5Pic4L5MrUNvsyNTeh1qmMtFbewiA5xOKe
# DATA JsLRI2Tzi/Qw56fYIgkwXtaM/GlWML+0eQ17J6YipjGyHx6ymyCtY336JbVwlHdXHH40u6UmyJ641FhDhlAPzw4rvYiqFkXF2oI6
# DATA ME7kxKqOkrUiLijQCMdRe2m+ZQdi2VtnD8TmimTDrfdivQtOK0+zCaZ2p8EpokpSUaJ1fheOY4g9Lw6IlCU2CidA89oosf8uIDFv
# DATA 9ofZE4+xXqB//fnov8yezP48+3YRI/b/zL6ZfZef/QkAsKNfAUD2F+DCjr6i67+ffU9//5b+/mH2u9kP3tHXEjqC/hbQsSezPx39
# DATA evbd0df072/wJrDI6M0UxhMK4YkGk/159sTRxJ4BCvRQVn6wj6etVOpTCvQojEfMb2TAOg/t1PbEQOzEUD5nbyMGGsslrcRw+S70
# DATA 0amwOr+BepBIJOTZebyWKvYmzCVmtw8PHU7M9qGojuCyaWLZArlYjFg0tNZwX9e1VP+yyBIbTnAI0PSx+CojXTg+T55YMBFEQS9I
# DATA aDiFBUuWbtztOpzYpqV27kyxO0G/jVXHUBbADlNAdTDgnfa8BNLndRKvi6mEx1w4lvszqxwg6Q4GIU9+MZbwOmL0i5DpG14nCidL
# DATA MGLHVrrV1kmmLT09htixKXAcMTe6n8fornliJx7UX4hFkcsa0M95PN94MeREo/klDeZSI+08SLdbPf2mcxEoMTut4hhWOzh6MT2H
# DATA xYdsQpECE0tdWFgkWpP0t8Fg748SoSpx0iZB8kjtVUEEoiFOjuEYn8qSzVBiABjJUL0PXpeCNXVSspNUGxnW29omAHwqxkY72ARY
# DATA 24rIQFhiF0yhuxBNltkDyhpg8BHsAKxeJY8oMBOPCM5xrk1Uv/rYpY09ZNPJOJIyi4ftcDxMHEfMccQcR+yCOWIbjTQbnsDY0Di+
# DATA NCP/dL7HczDxHU3M0cQcTczRxBxNzNHEHE3M0cQcTczRxBxNzNHEHE3M0cQcTczRxBxNzNHEHE3M0cQcTczRxBxNzNHEHE3M0cQc
# DATA TczRxK4OTaxdLS2SrjaliXW7lbDxDNHE7GXnk2LE/GrZKzfrn+XLxbxP+VMv5/1qrZ+vAKvlf+b75XzV8yslzy+WvHopX/dwF+7w
# DATA G8CAZbOu0202690FwhgAX5Vi0yvROyp1r9LMN+lCyWvUEGTVqwLj5fkIu4nXlZvZYKu1RqfRXQLmKhctMFepWTVgLr+YrQ+tSr0S
# DATA LgmgWrECKFtkr8ZilagsI4OV6id93sqXcrnulSkfSlWvkae/fH9QqviURx4yt8hZvDohdinSnZVqtVetN+ZIZ+aBBdJZ7RScMm4Z
# DATA hlPGjczilFE9qteDDThlQbec4ZR1S516u2Zxypq1bj3llHUa7UqrknLKSo1auVa/cE7ZKJwcSynD+KLv2wDzZTnKyuwmKzR4eQxD
# DATA 2s4iCcyErDFnmZlupfpTr0p/SlV2OmbQXJKjEoKK8GZONZUq41grmenu3NtLFfYFshtvzrYRz9MahJdOVy4TvzVDeOY27QJzyC6H
# DATA 7HLILofscsguh+xyyC6H7HLILofscsguh+x6wZBdyuKwOFyd4DDZfTeY9ArdfkwTG5h9H2/hMBal/mcwaa6ra3w+ChflK02zYKhS
# DATA q2Hr8+Ot2yOa4D2GizLsH1JuXEPQ1yhXulORC+PjYV1L50qdteJVJJCygNTSh7kCdTgLGmQIUo7dBHxIGwdUzBks0ftzlC137Pik
# DATA x47dcePn9bjxafBaV+AYMrvvtL9rPWVLBKxMvJceVV7C17oqh5efqTN8FwHcyh63PmfS1lxlOC1iy3KkpofIVU6nWBDIM4qAvFJd
# DATA 4ezqlW+9wRN81pXTOnRcfSAUOlR6c3IQ1lSfg4CeaMUHOO0c7k37kO/TsnMDyInGXajhd6ZjrqDBeKCl79WZeH63jsBtsq0jMn55
# DATA 26yOgqaEUfZ0sUjaYi3OCfxEHm9OEcsES619Thv07Lgt4ERlK8SLO2STTcctIzz5ghz1tMJwdpWzq9aItdmVy+m6OF2XkxpUa3Bb
# DATA F6P38jfD+ADdvygOtII90ViD5IYa2PzLlxM7B7oWr0CoHSD6WkYbnif6dPWDIfQWQiXDYtxi3vajvZ05EtCQ14FS0I4KwnRT+nsG
# DATA h0SJpi4ZejKDiOVtiwX02dSzyJYcMY6wlzP9cYWcvfghAPSxBVtG2OJKg/32sfHVz6f9qr6QQrgaxWVxtmOM7Tp2lNdEmD0lTGmC
# DATA uzrVsUFGHRNX9aiJqv6ewYWtjae/JpZzBCW1voTWqpwuokbOVd2iJKFS3XpZ9pqqeKo1RlvLN70kvUu0Lymg8VcxW69LEGejQFnM
# DATA Jqt928JHSp9eIV4CNHujD/g6XE92A+YGzVop4eNIVFx4uEOPo11Qn02pF4JWeTLd2wvZAw1gBK9MqA4iHgNjAagSq0pjFOZAhwBU
# DATA 9DWNSxho7BtX7Q4CKmTKT9kfT0UDPRgoBAd7hhELBSoYp4mM5J2oy9IpE9EfYmVnT23lDU18RI4e0kQcjSXqRKkkEcsqw9OIyHjB
# DATA iOocBrhN2U7PibGbGcGcuevM3ZXm7oJp4yxeZ/GuNmGviMLhHVbfg2ZxF4NMNGQZs+V8J82XTaUAx+EgYkRHbpXq3hvCFFwYbljY
# DATA bG8adYAzTAdGCo3aa2cKACEPb/MmcBaasCBwaO6jcd0wTbXviYf6D5gTgPFsHNPQEUz0mMt2+IAa+BQmlLIDgr1xqPGVi0Om0j+k
# DATA kDo0VJvkwFW1MHCyNCDEZdhzFLImnBdMUKEpwjdtarsmQ4aPeXsU3hEBakC5vmJGIBJv8T7vb1IMTs3PHWmGFzZyCijkcThuR9jv
# DATA mIGgSoZzwbBonyVUqLxkBe9NcLa4G2VvGkO7erC5+C4GmIBYCXfdO+GE+1lOBkybYDLnb8PBNRNZjw83gH2yLo23tRyl6e91Ij/E
# DATA rE2zd1TfD5XJnGjuaTARHsH6IxV0P8kxHSMx1E5tdImZ9B4CQ095CBNMbbTkkWXMQ1ILlnbYidqBlKDCZyIrF2q6hTkLH9OY1z9c
# DATA l8r3+EixMb8YX6LTeZt3eqpDItNxDp5kVhgf6OLn6aMi5USAnyjzdQglPiX+aTHSOElZpcqCdz8MHzElBG5Z5nkgL/lWVS20YmWG
# DATA L8P+U+GGQG0RDmLtKA4SntQGe8M4iZIFMgcbYsfpfD+IqWPi/Ey7IG41JyZFs09bj0Hnwom23NyqMcC9zU7sCyBDv4vqq/fBUHMN
# DATA UHVF/11PUy6AEn0n4yxHm6XyFrrsBZCi34kmPCsbU7cFIUiBQipmDfecIjB5AbDou315JzpITm3auHia1bkAUPRt6oB0i0cv1TH6
# DATA ulyk8BaNO+fMTn7e528WF4eemiQ2FudfAcGZfT97cvSr2fdH/zz7xjv6Eoga+voNXf726DeLZJx/Y9TNvzPUJnv37I9MyfHop69m
# DATA v519c/RPKpT/Ci4OXfvh6O/xBL3qN/TLn+mFf/SO/iFD2rFgOg6N8wyQhRnMZrRrhZEFzy+QHjnZhipc4C53WweAch8oi2ovZMXg
# DATA R3A4C054olmJDBnlQRQMwb3+egLOO2HQ5bc4/E1mjsnt/bLpN1ZhXBz6RpKWdotcd7o8D5u/FSOHuZGneuPe4aQ3OE/cDW+ypWlP
# DATA DzW+wzMCIPd4KyZud9ibY0vs3Hk3mOTGLcwxuZ5pjzV2iqjpMPcv/WA8UEtT6eQzSsQVvbCHWvTT2baVuQSVFvVimNaR6QIH9wL+
# DATA Zn39W218pO3oaWFv1sfcEW/coH2CQVuDbU42Vr8YvuDLGafPc5jeaJTefJC++DFaqp9JtBmQL68tXASpxqRHCMnJfEL0/ot0EwPb
# DATA E714oGEwVpnITJcGNAx2QYcTyhR0Q6RIFGO5HU/HwqZIx1edcDnKTi9BXnHwm3Fr1BQ/MwYHxrmuR28zbid0Y2faD/WWSF7CglfR
# DATA S0ZhOwqTnIl/yi5WjtZ+JK7XkDrboBtODjOuQJUOxukyJppRwG1JVDZBDlDjADUOUHP+gJrjB46N5hyb2K+XY3+fxvw+q/XtYDQO
# DATA RuNgNA5G42A0DkbjYDQORuNgNA5G42A0DkbjYDQORuNgNA5G42A0DkbjYDQORuNgNA5G42A0DkbjYDQORuNgNA5Gc3VgNOVKWO6c
# DATA Fkbjd6vPFIzGLDeflERTLjW8cqXYY/xMqeL5lfJb5Wopmx3tbqNYXeSfVCgB5Ur9536pPM8/qVTblcYy/gmXUjaYcrPplSql/+w3
# DATA S16pVKQ/da/pf+ZXG17D8+slz6/69K6yV2qWPyv5tbxfpjIEMaeS92t0S56+0U0VusmnByr/udSkR0temUIoNz7z4UWueBW6p1zL
# DATA pKsSNpq14iIgRiKUJxM+7/uNgV+hfMGLakXgeebS2m52mkF7WVoVeoZKMSLzQ7FrKsVqyq6pNItWBa7Il8MltbnTDmvt7inYMVyR
# DATA DTuG24TFjqmU6kG1fCw7ptXtdGsZdgzFp9FuWeyYcq3JAQk7hjqJZhBa7JhqtVWuXDg7pk+t4Fh4DJxGX6S3GsqLxXFRqVt07LFz
# DATA r0T/Nn5qm9t1Nh/SII9H0ti8Gd5sJ3uLl8XCuK4KS9ZPycLysFTp1eRPJjRPWTQGKMOjqOn9M+QaKeK5FFOYsIy8qvwxrlFJdgPG
# DATA le3P8a01HhVEnTLMpz/qX21hsvXKA+JKWs0GZZnNuuwce2lGrAzIQW0c1MZBbRzUxkFtHNTGQW0c1MZBbRzUxkFtHNTmBYPaaINQ
# DATA S/ts7byybjRj+I3u9fnUhXoshz5wadfqqZRZlWr3VqR7r102iXduop1/vHUnVfPCYRVLzmVIOaw0XTB9zTJrzMkHd27YnRu2Tr64
# DATA 08Pu9PBxp4dXak1eyKniV1FzoTSXBm5OFj9V/Ylz0EuH1hzefBCGj/iEo7TZU2rNpWPL+anNhWFfqXK3ZJWEMkSrDypH9wXIzunz
# DATA xgrcNqJS7YyhPefRHCnsH16A5tzbQxxqnkgPmyilbNjL3VSg+gLE5x6w60ulkUwQ1ZtTnaCxIw/1684F6M7dk6PE8AGSKaeSbOAC
# DATA F1KurD33Hs5aB0aADi1PRjiYLGReYi/UdByes/qc8sAY6fhUkzGjDJAebtUJMadmKcPQBUwyPYglUZ+KwosEPCRU5w7rc29USNU1
# DATA O+NDndEpqiHoH4BbOAhZQh63YKGKDI1+v+C9E3VNc8gB99BfbItKRXWIqIy9Hv04DrFg1T+UJ7l7OQgSiY4mCim1Wq6DovKOxgZv
# DATA rmhX06QCS+z7KgBqHRRNqS89+AbH6kQ8dDLp0S4NKaskA3Su6OP+1E0OcfKdtxnQeMJSADRSz0v8zI1U90IcB1SnuGXSKnfIuHO8
# DATA bPwzfvLYISed/Z7a785if+4s9pMiJZ+iDhAv5puF6PUcyTcilj9XcBSIng893su7BiJ5yfJBV15O4yL4kKnI0XnDIW05qNOSIa1N
# DATA CnradA/Hqkx1kIkfC6co4anSXEFiV4OUotrdCGLjq2N5GDQAbKHT0MbbXn86iIbxlKaIxiYaUiWPIWIzCvt9SLtjDO0pxXWyv4YF
# DATA 7/2WyO2TYYJN19BS6pFJqjAHzLPRb7ej8SYMNL6LE6Nj8R7sIgqCYkeVl2qNZXaxycfnR0LehnCYQEs9SFhCXVqI1ngeQMJ6vO79
# DATA 7Ib2Mu9+U1pQQuZlwkvRBe/dOJlo+0/EhZj9o2N9Exkk7QvsJSjfUH8N2wDC9tSNUFVn2ZD5mDzvIjFWz+BsNWer2SODc7a+uM7W
# DATA 1czJpynh+C4vVur6rATY+Oi1BaWEtB7DEfah3SbtJ3Xe5NiNwIBJdqJpx2HBu5uKAeIUjqi0GbQPlyE7DQJLP5B9muw76EZtL6Hp
# DATA ftt4Vlq8lSzVDBTNxQ01IDnF4vhIG7+s9SEmw2A81jwhPlyC98Drs8RIVGccF2mXap0blZQ/KT+Z8mTpH1MgornCOQ7sSMjhyNPK
# DATA /RT3+1YKlhIgzeI5VxP5/LJsCVAvt+4wHaX91Msxd5ip+w6rzxgx+329NBrBHxora27+drIbuFXFB6vv2WOzh5FZ/Gn1nS2201gj
# DATA eyxWir7zuqQqzQcZj7W3UFagbT8fhoY1rsK1NqPl+QzGHeOE5wV/ccerHLRyYA4kxTuDTeuXpXSuQuMp58Rtk4D5GEtejthguwMR
# DATA x2gMIVPU+9Rshb2WV5qcOZEYzWNmpjVIaRgbxJ2Q/fgT2LMw/LQFJygl25kIB6SR6gxZaEgb2RPvFzTgFmz/6oa+VM9sk2NLI5sU
# DATA kzVawgyAVyx3cyOiZyyn67wte6LiSSvfCUvo/uoS0tVYCun+iH2w2RKiZswdiXjcgX2BVmaP7B9xgwae1HVl9VvsQLMGgudlFUSk
# DATA VmOoj2LKgdLFDkZlpZy9bOwUXP2CubtpwdwNxn0WlQ36A10w9+Muw1iHNKqxZuoBJnk0gu5l52YF7/Z+HGFmTHlv3Po52/XNpTKi
# DATA /gWTs46aJWJ6eObysCN+aeWR9r0nLI+/Xl0euheX8vhrMlgWOrJpuz3ts5osFgHVSULVOPRkVbH0qJfilQScx6Yho+C9Ra3rMEdF
# DATA SGZIHPVF5XjAvVg8GIj8MxkXA2GJ0U8RctCsF5+9oNIUXf1iurdpMd2btlrz/dmrLGKterNw+Gl8mPZgWoyr4H0Y0XS3M6WOfk+W
# DATA oox8sl4VSi08MLUpr9rBVOh4Zy4LO9pXvxN7Y9NO7NVo3OEdA0M4gKhxDK3G0xPF6950EHXyWChkiXFVHjzqJGzYQ1poAsv8w0Bz
# DATA qdN1fpu3hxI2vR2FRMaT2jYBLWS4h85cTosJOlVpZe0/2cZo23/miuT9rfdiveFQa3CLyS8WNy/9M9QyoBkLskOXslo4vRgm2jPt
# DATA 8UpZaEkvDjMotP9r9u9HX89+e/RrsMqAMaPPX82+mf1+9j39/VvGo/3RY9jZt7M/Hf16EYz2r4xRezL7Ez37O4/+4gBn3+YoxNkf
# DATA 6Bujz+h/P8y+MS+xSWp0059n3+CT4qj9HlQ0vF/e+8PsL0f/7KhozwCU22xz4C2v8eRAY1cNmRvixUJezfHMiLdZhTDxNAsA0FC4
# DATA E1hGhjoAgTOgAx2BbqCIrlSPxxPeM4bnurKEZZwC8HSsJadBWR5NQex8h0+zfX3cRVw2PW2+QC4OoUajRdCP91LEF+8w5JfPc7iv
# DATA d6O0m34jmlj4jvNjqMGUVuc2UENjGcE5Gxw+7fjSOnd+2ruCAfdaZFxgRxfN+3s07pjpZU4bWUmMw1DISBiySCa6O7WnFfMbRRp/
# DATA DJWUMO2cWOcrRzaVLEeOQ/YsMmFWHxMYUBEJXgOD1WSBrba+Xq42YuZa2dMCrK2PvgOsufH/nMd/DWE7xbD/QizvXc6Qf+4j/kYD
# DATA /gnG+4sf7qUiZpNuRvmr1XwugtuWTTgPkpwhBjpmUt06REg5OcM4nsqrJK4TATolgwALX2bpzZN+qRUmcGmFYyxNcqJpoE6PLajo
# DATA daKuYbtRsg89RTLZkNk2VuYab6vBkRUyKNgvEbYfYWxSaDKuY8K94lPDvBNIaHNRwnuokonQuHhpNkwmYiogX1LL4aaimIGeNZlS
# DATA CINgOO3i89g2EpTnFX4CtmnGh/l46JBtDtnmkG0XiGzbYHTZaKKziUl8iXb9acz6s1r1DtzmwG0O3ObAbQ7c5sBtDtzmwG0O3ObA
# DATA bQ7c5sBtDtzmwG0O3ObAbQ7c5sBtDtzmwG0O3ObAbQ7c5sBtDtzmwG0O3ObAbVcG3OZXy+1y8bTgtmq3FnafIXBbds35pPQ2slW9
# DATA cqXxWa2aL9e8Rjnvl0t9+qdU8hpVzy/SL2XPL9GnWr5U7teaXrXmNYteqf5ZuUJXvXLVq5Te8v3mZ/lGvlz3Sn6+OpelYbNb6rTm
# DATA oGd+vVIrV5ZBz5qLJVcqepVitVetl/bLtbfoa/YFJqwsha1EKSjVql7dz/uNQb5S9yoNr17M+3X6UvEqNa/WoC8bR8wvL8Ss6gMS
# DATA V/8sX6ZCzSMvau9SAIhtv0wXMrQ43smZfVnYrddWYO5UBW5HYz5h91gqfSlFv/l1BsmxqkEt2wJMsBQADBtPni4iaz15uNHIVvtu
# DATA l7/r/pflUFn8tdygekNhnBAbx81IY+OkRVrYuLDaqFSrWWwc3VQp1TLYuDmQnGDjmp1mio2rtGvVaj3FxnXa7VY3xcY1O+VmMbxw
# DATA bBza3/HYuLI2CsQk0M+s4MchmXP+xepPvQr9KdOfWvWndhBzvLi3BzSVmOSwFRjx9d5jxQ76asfcniZVi8Wb8848cffkGvsHOV4l
# DATA W7EipqIBeNXo802XCgoVKy+88jgbjKf3U2QMEjNfwq5q7eLTXs4s005lUon++FVt8rOvKJqQhdXOgOy0D5v65dICfq64mi9ncj9n
# DATA 58AaU+SYBLKV4DhyjiPnOHKOI+c4co4j5zhyjiPnOHKOI+c4co4j94Jx5JTFke0AoiGFvwt77+MtaXOU8GvyHYownA1sYn689SAY
# DATA Q4WWH/HkZjSva3yBqsUb2Ey37e9co9xoDwof03/D29Yp8dc/yB7D44ffDSa9As/Qtzmcn/mFKkJIj/ctOTSeKt9Cist0+xo1lx5b
# DATA cYeo3SHqTQ5R20eb3Flqd5Z6jV7y0z1jLUeDc/qs75KT1vfMuUCpI7msspo51CsHVpUgC58lhh19oHSY5SRvyCr76eHJUXCIybQc
# DATA noTWytA6ObmxBvIbonrcEkZUBwQqvDowHTo6Aqd7vInucTtIpoGSTcOn1XeiS6Wsxa0fysfV91IH24ljzuj35eOzoICc5sUJRRDv
# DATA rBZB1LkqIohklI0PO9AhCob7QZIqIOLkJDUvKIi3Y3abTEcjnHvGRgMcRvPGIguZAM8hh9nZC0ZNLSx41KojHB2e09Hh8bAzPsx5
# DATA YZAcckM5u+7hXBouTaLSqn/npxhqarLSqYbtMJ7CjEzLpj1NelRzQxbJxRl0OUIdiFw1mzmpEQGrEnaJYBhQUD1w79BFpMrUSs+B
# DATA j4dPUT/gL21p5smZ1KnTBDwDBfPhxgVzj6p6Hm6VQ2iAW8qhfLA5RyUyCrn1cLPRDYRBMig46o/QcLRuKM4RQrEKiuHhiG1DZLil
# DATA piGCA1jbkvEt6vfiKUuPnl3fNZOUSyulU3du72zaub0bYecMNDymY0sZmSYoNOfDrsBJPNJNpxuNBxAnnY48VTDxmCXY+FdRLzmg
# DATA RI3jlnR34xBfWTdsOuyRUQV1A1vG4yxFkon5pZWINUiesEgerC4SM9xKmTwYB1Ff9FICMmtModD3CYwT2G+x5HCHpj0w8lA1DQ1z
# DATA HKjmoDSrARPWSjOpkkQq9iYiLP1DUXs7c8Fko3/128r9TdvKhzInpQlqNKIqbAoGtRuWM03dZYsQDGsexnk6ClWPUcLjPab54NFi
# DATA Y65CZiWiGa5Ewicsao3Shef0zEUxF+MXV+v4eZAT0Y8775bzbm3i3bKrmPNuOe/Wxl6slU6wi/FusfCWAeAF3l4ciyie9m1dWf3a
# DATA db4vHGnwbA/YglNL6KbYMKL2IetrGW+TWp5hNNMQ++95oqoWSrfbgx3l9tINUyalKEUJ1TxvurL0inH9lHh37Rg9N3qxQcQGUom3
# DATA VQ8C3vKqN/KGI956XfBXO8h4BQm1PFblOjKqZVk/mbrRxEw/uOCa8hWhF3ZP54bne+3Baj+WX6iyA4ECi8Ix3V2oZu5f8GUpC8s4
# DATA CmXTDQXxupYvnOtlLTMJ5UdR4MNFOlWy+8o2XdJL0sQjMc9GNB5OZEP6dQnijAaQGCkYjKz2ZqtZPhiL+1WIsegHFlSi+6zXONRe
# DATA 2pzMGNiGY69IsBdEsusKW+IFI0Wzh4JnIHdpPS14XGg5HvwsIAuLV6ZBQq8y0dYxXgdrahQNBWOFMMkiNhKEWFBkBTUcGoOkY+tQ
# DATA mqcI8wVQoLRXEZPpHvi1vFMgXcNU09ahlqBkvcpUdnLKFuqhZ7YL6D1xI7ZhNF4WWf3cG57pUONMT2d6bmJ6Olvz+bU1V1qHV1Ct
# DATA mk90mNMFi2ZY3zJD34TZybEChXwcyjJhoq3Q9CGWXeLO9+qpW199yVf+W87p3HqZetD5hqWPBSJcc4SrISf8rDOLciHo87d5Ee75
# DATA 43rSTNsxJgvyrsNhW8xvo3916/2F0368g48KcUHc3HqKv3BaNhAWT4+taHtsDg5+EBzy9AV6zsYwu8NLdjI5GppFQfgT9yik0aEs
# DATA L8rcCTTCUbDPc5eCd4+XsybaglL3KPsMtRIuY3HGscEzv9YVYD2crDRN69ioEsxXptcfj/oINYkeY+u6LENK9b50uMelG08ppowq
# DATA 1H7Y35tSd2HDyv7t6OujXzGWDASxb/nzn4AuY2zY70AUwy9HXy9Syv538+NXs+9m3wJF9he+8Lujr2d/wqWcN/vD7AmjyH6F77iB
# DATA X3f0j/QHILLf0usAMvuWfn7CKLPvKIDv8dvRlxTMd4CVHX3pURhP6MI/4iLQaI5d9kxYh0gbT73gD2G5cl17b4BIGowfYZUvGIY5
# DATA uD1oVjrmueMokOkPBhmaoeKoNK8hQS/Dmw45MNYmn0Z9ZqNSiw54NydNLIOJQFJDbNWnzmwttUxg0qEMlA5aZtuKVodx2eiyuVK5
# DATA OHJZJ5JzmIm58zV1hSvqAr0M4565kyqd1MTxOcPLeJ4fJbwBAc2Bd4bpqDqC2Waldu4UM93ZdCN+LuiLUylp98LOVLaJ9IUdD8kP
# DATA BjlzL+ax2qvnV/ODaAhbO+hT5cY+kpva08voDLHCxiEFLCCFaIguWMxAZRlJm+wbfPOmVXO1iZNtak8LX7Y28o5e5iyAc7MANLfs
# DATA 5AP/C+EgusxB/7zH/I2G/BOO+Bc+4Et9zCTeppddieZzEdyyTIq9UOboiXikmMLtxd3svj3OhkmPYrnH6yZodBH2aRrLiBFHg2DE
# DATA CZfXoo+ScwNUO0FdwlKLRibJfk0ecaXee0acLdkQW8Y5pyqFR9kxxetkwAcQRNxlB9owoCJIEEuvgwM/ePmjYXwgpyM6anMpsFGj
# DATA kIu6F0/HYH8xgypqRX1kFaw7Bq3QeMS4KRgLooHAeC5zhkCBnIbxcviU45g5jpnjmF0gx2zDkWajKc8G9vHlmfinsfDPaOA7kJkD
# DATA mTmQmQOZOZCZA5k5kJkDmTmQmQOZOZCZA5k5kJkDmTmQmQOZOZCZA5k5kJkDmTmQmQOZOZCZA5k5kJkDmTmQmQOZXRmQWalRqdZL
# DATA pwWZdbtBt/gMgcwyK84n5ZjVKE+KlV6t1tgvNytv1eYRZKWw1u4u5mTRp6ys9KqNOn8uAzKmPlcoY/lzo+H5lMPlSnHgN4p5+ld9
# DATA 9vXnOagX5XynW1oG9So1FqJQqlIUiqXP/HrR830g2LySX5z4cBs3jsOH1atBvb30TdXaAg7Nr1fBJfPKpXyz4vm1CiBofpUyzi8z
# DATA +a3SPOZ17XKttZxWZkHU8pgOBBDolxrtNZeAzCguKciMImVAZoJjS1tApdytlzbO39qSV5WK9fRVZd+/wFeVhcgmryrV6hf4qmrJ
# DATA TlWjeIGvqjGKTqeqfM4ZeCKoHHdpGionvaMFlauUauVGJwuVm0fILYXKhX5Y71RTqFy1UwsbZQOVa9faYduCypXpvY3ahUPlZHdh
# DATA XpYZ9DBX5hmEp1enjO3SEPPPfmYeCvdmSJ15FOQW6W+VZfQ3+D/r+we5mvg/VciDYDPIW6G+zq2pp2dpoPMLJLZ5r8tnwbOpSiYT
# DATA DotbrHB9/aTVoA6sk3V6ncwO89hdi6Wq1WA4K6vW2HMLcc5Oiy7QOnSMOceYc4w5x5hzjDnHmHOMOceYc4w5x5hzjDnHmHvBGHOo
# DATA C9GEZvjjAFrsVMFuGuzc7q3PzZxklOxyPZFeis8v4+onVsuXhr97yzT7qLv9I35UNdydzxWXTisXQQxVznwx4mjEXbUYlze/kFd3
# DATA prL2vGsH9DPB3eFSisBjLp0s6dj35v2dn/nVa34V0dGh3ZIAWlOaL6JQTcxYbpYVaIdh2EnAu9PPAJInMgSJ0V7qhgfSgYzkVJ6I
# DATA fdElPsGYSQ4yGqcYd7VZP8aLJatk8WmbJ3Q7BVl82N4Ocvu5iAohuKYM7f2dn21H1DSKr9SKN/ydXBGbvrjVY/1pd7B7a3twa9ev
# DATA VIqvfLz1HlVJPmLJoSKDlOHD+dTtxzRnHVyvFXd+Wqrs0Aysw3pW26Xcx1tF3M2P6WcGP6UbF2+6mdYcyXLUgO2EY62qDpxHuxy/
# DATA baSeUYP/8eW/IGOTm7hybXdZYW5HL2cL8RW/eqOoc5NDvfnFTuHTOBrSswwulEirj9eWvLIbDaOkp0RR/aouTJyWFYeLABA/GEJl
# DATA QnAAeJ6hh9tzFSava8WOXS2o8XA9MtmyQ5G8yQVOJZHXswp6/pV1JiO3PDSeNJzPMQ6SMaQOHWvlDC1uoUPWbEVd6cy8iwLX56EL
# DATA k8foZ6w4Stj3dZj6IRpwEZbBNOqDaE4pwilFrFeKsI4pOr0IpxdxYr2IlTqlF6IjcXc6SRsA79rSmp4yshtRiasoY3QZOvZirIiM
# DATA +1ismDnlelxKdev1/abzMheM0HuxeUMtmCvh+hV69GrAZUX6CU6WMw/JCHtvq5H3OCV9E4yJUnolVdKvFJdJ6ZdtKf16qWhr6fvV
# DATA 1VL6lkGD6HPEaWJCsyquVlk5/czNVr7ZQSyo5XPMbpWL2v5Yratf4XhWqsffWeMwa0vCXNDe1wcYKd18EPGWMoqFGYSWQ7fKLypn
# DATA UiYUJg2cpmy5acfHfCZkyunddDzjoVAmILesy3MFcj6vvYdxk1u8/db06sW8VA4+ejTQjqmbyLw5+1OK90zLZSUdQXoyhQl4dpEI
# DATA 78C/J1I3yljRlrytnGE0Zjo0obPs/kwnz2YQhD8ytygBXqrCrD0DyRnW02C4AYs5aAbBKg2arOiMTQVb5H8t54RJBmbmDxgJ9QoF
# DATA +7b0EGRDwI7lGzz74hZZC8PNS9y85Jh5Scb+dFMTNzU5fsbxVCXuMMajgutIIHP6qcrdG2YiIsAD1nwybY1KL0hY5AqCU6w5ZkSo
# DATA cqKcNgjEcWmE0LRYw/zkYg69gG02NvZbeLS2ASZ8zQ9FeC4UwixcpWjflBiq0ImZ0jCji7In+WyKaO7xb9PkkMbcITO9KIHSWeQU
# DATA hEimR3qgZSA9dxfJIx3oqBdP4r1xMOKhehTCkFbyvtGYpcckidlhbxIwVvndeCzKumqsm4ebCiLZsvwktWKOWDg07sjQtx0oDDK2
# DATA CaqOTXz3WJ06AIoc+nC3hZ8mWIleYONF4SEHYYCl1uDbWxf7qMNW3drIzxuPkgKDFBCIcGIIwlDxnxjQc5sF4RT+QmsSp8p6wrLN
# DATA au+pYmmhyxY+gdVrB1J/16TpNnbYD2OQW+eTJWZClhu7oKpoKjKZhXfh3ldvRr6S2dYDwVchGyQL+AcAexF5rCW3WbYNRk0OlWgo
# DATA SQHzDt7beJqo/FABR5QPt/fjqMOS1KzSBoCCZCkNUDETYweQWhvxSTfenbJ8Ss+x/huhiSgHuEzKdJyxoJ4Rro67MguDDt1gEHek
# DATA caPw+LIpK08fnou7XfjUddlpDWspw5w3mrbIQrGeY/05boRBBxaQN+Y6LJWVxi6GF/MrPZDYadAhSzuhNrkuifeBBldwrwkGESuJ
# DATA IJTJC6lniKDtRd0dpXVEz3en/f6h4q2omLIbJ+GKKukeZEiFrCwofcJBL1bqiNRBYicoFfG4h3YoBYY+fh5RK4bp82dPO1qYs6U3
# DATA VoN2pvNzbTqflBX2lNWh7T3/62FhDzASaNglG1VS39fTwq6OmvQzIal6HEEi3fevWV7nCRXLKmSfN1NsXnF8KVJMud9YzRuFyrvQ
# DATA yAiSGpGIWRP3bXdoONKd2K33WLtEuGI0VWF9Ypk00fvod9zzRpRazug9IJk9hF0uNDKqN+m9MjOBTSu702NYeBGkyA7VTdfj/qrm
# DATA KfYy7FxUX55aBMscjGsxIXDFGpLzgv44LDCWIR6NUaOT0DQzUXAOzHRVttmQYT/AXWTnZrytZHNDtNjWQmdLm6eQklNTFiXXBu7C
# DATA OtuCrfe8WXkp1uwgbCnxa5tq9r/Nvpn9e/7o72c/MGXs29n3s98xXYw+Hf3d0ZezJzZh7OhrXFkEnP3fuDz7LT38DSPKvvHoyxO6
# DATA +C1d/h5kstlvPb7nD8w4+ye57+g3CmT2BCQ1esHX9O9vFMiM4/MEcTr6BzDQmHf2u9kP9APd/0fHNntWbFlp5Gh4Wnydl6wMeRPr
# DATA QDSHE3VxnrzFFNwErR5xpFb+AVQWmSEv3qN4n708wTj1KlkkRDSPtSizt+aj4XBmtk2bdhSXTTNbUjAXRzQTn0qy8HJ1ff522UFg
# DATA 7r4XJjQCtWXA5kI6Z7SZuJdEzx+uFVn4Y2qBA5ttVHjnzjW77Vl65+nMwNQAXjSGkM60zxSO1iH+xmkK5Z4D9UQiKHbOnbsf0P2i
# DATA aZ7TnAq938VATNj+2Qe82KOL/QWe2YY1c7WNs9jsnhbdbMOkOM6ZswZOaw1orNnpjIAXwql1iQbARYz/Gw3/Jxv9L3Hwl/q5kBMW
# DATA 6uyptKCLIJstJJLpZpRVyWK0wDiTZWWPqidq6g0BPeW8tx48uHs/pw6WqpVhLhneMzom+4FXdjgZGKHhlEhpSmNVltrzoPNUj7mb
# DATA 4s1MVfAor6EMljUAkLKoDcxZagRkAWejcdiBbyRrFNjGQI6bKToLDwbGsK3MA7YKwKES81CQUxz/hF6T0s3YqZIcJnyUUt3Tcnwz
# DATA xzdzfLML5ZttNtZsNPE5kYF8uRb/aQz+c7P3HfbMYc8c9sxhzxz2zGHPHPbMYc8c9sxhzxz2zGHPHPbMYc8c9sxhzxz2zGHPHPbM
# DATA Yc8c9sxhzxz2zGHPHPbMYc8c9sxhz64O9qxZadZqp8Welbv1busZwp4trD9vhD7jzFWZx5QwoW1VSpnDYn6tlM31srCcJNsbmYzr
# DATA NMJq2J3DN5Ub1aqguubxTRXJYise8m6Jh7Cv0niU5w+tldJoVOaxdct4YTWLF+Y3G4ZBlSGk/aTSafj18mLNaVSo6jR6Uues5AW1
# DATA VrMdLOWnrUteSUhpF5S8kkXz2jh59NC5Ja8sjK8LSl5ZPX2i5NFDZ0peuVS6Eo2kXG5cXCMp1/wzNJJyo3jmRmIn79wbSSZ5J24k
# DATA SN5ZG4mdvHNvJJnknbiRIHlnbSRVv3ElGkm1XLm4RkKxOEMjqdZrZ24kdvLOvZFkknfiRoLknbWR2Mk790aSSd6JGwmSd7pGYgNb
# DATA iw2vUq3uV2q9crOyn6/UBnm/WfMqtf3ycQDV1Y3gNDRMtnQNDZONZouGWW7VSo3qaWiYxTDo+hYNs1wLGxVDw2y1251O26Jh+lX5
# DATA +WJpmGozr8zuLGePWnYzfEyesJOJbjvVmrzGvmTbRCZUzF8X75nfqrC4ZNbgJbNCA1tlZNEsE6paMF8bco1Xz7KP6Vng8s2G6d00
# DATA m9wbB4PMGt1xyVXPLFmeX7xBr9Qv5Pni3akXcdUOSXmRL0UkroCFQLDUsIj6VNUuu1zQbDbhgTkZvJM9RktSxW7DBd/z4nahldxP
# DATA R+t0tE5H63S0TkfrdLROR+t0tE5H63S0TkfrdLROR+s8B1rnIppzL2opgCJW52B6KjimZlDRlet+sdKo1ms3M3MW9RgfHsZjGnFI
# DATA hvl0hCvXfDxZqtxUbMzX1TF26AcMJ73+oeFcMSKRYkL16g3s798uMRbxzehVQSq+g3Pmckp51J8mHgSbPfUiflZFadXzt71S9afm
# DATA banQjsxLKQ/2Q0Z1blMcfoY1/p1lIdksQ+ucqROEcYIwGUGYxUPHTh3GqcOcXh1mpZLyRarG6M4achDSXlBcrOSAjTa888aSkLk6
# DATA OmaXATSUoZJBHzKQsQoHXz0GJKifzHTzSQbZBjfCUpCgb3EE+aaivtPgBFfTBM1wDpag+oywWbBkhEFRJ8Hb/pvo1eOAiFZwJin2
# DATA NZOa6vFpKZ0gGWJtoAeAV1RMgu13j4+vfs5E1lywYrpZpm8YU20HcTuFUCIkR1K7hbquURQeV13SQFLwZHrJRL1+XMxra2K9EvJn
# DATA ugA9ZeLxUBXyMw/9W0b6MxZiaHo/9ExUx4Tlwc2jY+R1YBtwkQYDngPw8gwLwqi5ZpsmVawWzVAT7I2k6U3OO+hR5SPjcLwXWqGp
# DATA 3O12qa9tTcfwbeA5mlyNQyg0RRMt8KP81TLzSFiWm5WYqEodioHMOph2PSt4d+IBu8Wo68spsZ5hx+g/paJLajLXkSeCsdJFSm2Z
# DATA FDI7oHhNx+xbVeJDG1ADnzelGMc8cROBFRMBZ/O/EDb/SUknV0Up0t4psR558mbEI6aoJfJ6NETihqzaQ21rEK5lnzw9eclnS13t
# DATA OHXpuT0eFwE+WRTQPG/4yTId0qUAlEzZ6S0xUpGXAf7egD2vTYSld7Cq59o7XhXT2hgaJ5T7VuQ/xlVGLDgIkIhofAYTKXNlbm6C
# DATA w7yfTrs1XvGtB+++k/Pu3L+fU+OwtBceFpSWOyCWMi8SocURVEIDraTKSo1UCkb2M0rSeYMG23EDjyYYttcQFe9LZyAb3tbDIm9b
# DATA kVCVWKfoNpRAh0oelWPHCaKEdULQ/MJhG4qgw5Dip/RYc1R7qbr29DKbyLNmVVnXojmzHcgxUdeCs2JN62grmCIb3OqAYSj+DIGR
# DATA wuwX7Xs2oMeHShJTxbLg3dWcGsScV8d0RxZ43SDqT8fraJb3JBgsXK3iWb5AFrjdXzsb3NngS21wVUmcJ9554jPW3Urj/erot3Od
# DATA xkid4pwDTzyFxgMvvpoowca9mAfJrPi4dqHP08+mI+AEC97PsUf80CBa6I7OtA0RmQHGYiNtbPztTDRme2djIfdUt0CaJ77eelkb
# DATA fvdxzJsbNvQrEgXAlhmH6gtevm6sxIn03pMxPoowN17VFmc92RvjmMZgati9pTd8IGN6F9TmFbd8CJMNqRQtbhabxq3X8c7r+v0y
# DATA GM1HQxmqyoAzFg+/qXPrNbU5kWtwzsOw0qW+P6YyY+wnVbVJh+9UY0TOk8E4p6W2wbkDpjjpSbgdFa0V8Xg3GFKd6ti2oInM7VQC
# DATA f+53iYJtuhn7i0p0HEK8mxcPtOV1fER+Ho0nUyiqs5S4FQdVwGzmcW1lSXnuU8Zx30Tm/RErqpgbqJKHE1ZJH/HgSRnU7+uqnljx
# DATA ua4K6rqqdCu49Oux3/e1nZfmvZh8QWdAg76e5aRsH60krkjtSS+e9jvcLsWcHcLyw8ZzTK1EXV0KuOCxfUkWcD8+HHAQZJ+DZx1A
# DATA HN6SoQeL/tO4xQOnkpifDpmFqEJaBwQfxgdKr1ybzsGkp6P/4Zjl7KneeyxuIs5uXm/RfmN2OpM1TsEE2tuMXoo6O74HPzAjNbVx
# DATA gYQCZFHfzhMjkOqHcLDTcB4O9b0dxXpM1wbXJeZdcUWr9AQing+/unHvK886IqbXM1KuQi/sj1R/JgueVl/EMvg0UMYZqMIoDB6h
# DATA hKXHRN3DmmUnHOAF9gxLgRUoFJkPMhYercCemik7xgafm/VP1M9osCFD/Pmy7b/44pMvPh5uvfRXz/t/lPVh/yE6jGg4BVR1dHju
# DATA 78DaZa1S+Su1bjz3r1+sVkt/VUz/+6ui79eLtb/yipeRAVO0OXr9X72Y//34xz++NxVCRJs6kKjD4wwqxVbCe5HzjP1IK4h35523
# DATA qdfgZU5q33G/w0v49ECBwnpJpFLItt3jwzb6+6dkH+rPcfISj17o9PtRy1OX79JXfcvYPJhMW8o/o6/gSBaGA/19SqbLSy99eO/2
# DATA 3buv38MG6q2trZf4jM1LaoNlV/ZVs7NpmyaTnfBGN9na4d2MOBmyBQbfdeoVr4Pqe73dj2gGs3XzJdlq3U0KyAe4+e4fDtvbeCjn
# DATA bdF8vbFl7UDdYqdQHqHn09za2tnR/qVC+DiabPs7N1+a3/eZjRqfI3uoHqI3UO94MOQ3pwGFbeRWzvtIRWb5uz/JveR53ucTOUVy
# DATA w+ftDrlB8PjVaRd7H/1auVHJPSIr8360Nwz6N7buv/3m37z9zjtbuWTSieIbH23RdRoetnJbo2iEf9T3T77YUdmjNqaG4zENPb/8
# DATA pd6omnCA9gVeLJeNr6uzRPYQ72ZOa+nnOxgLJrE6VqHyX0eDH3yFC+qQX4KDUXj9j+TwUCFK7gfd8G2yi/ZwSAG3F5Bfd7CSvYM7
# DATA 5655L3vFZZdv8WmbpWnQV1RcD2DIbKv4zr+R7k9Pbc0H5X3xEirxSy/RFBpuyodMN9qOhsmIRuGHUug8+d+5gSJGFvAKOi7BBuAP
# DATA BbYmEkyhtrfyWzv4oR8Ot+VBSkjVL+EanhyHBewn4G3E2+Otj27n/+cg/4tivvmwcP3Gf8p/cm0r+0L8Nw4wlfs5EvY6in976+3h
# DATA Pk77WD0JP7O1w8+ogXiXW3omMTs6EXILV5ZtqvmThzipSzGteD/zsKFX/bM+DhyuFz5uk62byERSxQD25riD3gD9UYF3P2yrd6Lq
# DATA PMT+6u2dnUyeJhTTSTBsoyry4zkPpwdMdqqrO1TtPH+j3FFTXYUxDccqdvr6ro7nR8VP5Ad9I/Z8y018KHHr7Q4Vy5Z6PBzuR+N4
# DATA OFB7w+37aDrXjfbo3s+/2JErrw/35UiQndT5ShDku1QDPvm8VvmCbjax2NGVxsoa6+Vz2WP9sqMaz1kyCaeh5YALf8VkXTqNaGjn
# DATA QPqKxWLk+3M4esuR3CI7D09LMHxhPH/hcbE4d2l3S+1ZkWvp+5Yn64NhMh1huKLZhRVNlSj8x6c9H1LKpKfgHYPb9Jqc5+/MJ2Z5
# DATA a334idVsP/kZPYlTq8fFTGe4XX3oOStmnOUFGh7DYUcdQDXtdTrYRiHjlgJNNqh743N+KHusQ1D28NMo+VK1tkHzfd2KxrIm/BOs
# DATA LcGx4Q0Ux+u1uP0Ip2vwD1U+enB8yNOnnMyX21wfcZIBBYdOWWB6ZPoXVJDYgUV9r6LlwZbBnJbpfWqR6KbQz+CS0jN/+KBZMhTT
# DATA xaQXYP+VNFfT++1SZIchXxRHljJdCg9C2C7B+PA1FhaMx4csbBc93t2iFw+D9hQHys1Ijs6bpqodfXOagVRqD5UVw72quWXHu+5t
# DATA 2TXNPKJ95jG6kzgpgBC2rcPJ4cr7Dz+89/577/yt90v5dufe67cf6C+v/0933sl5xRhIDxMmp45+7nY4tPQV1D0dSOSpuYXBIFsb
# DATA 5ZoaKNEOC59SwW2rKnONm2b6komdcM5oxVPbtazEAhXY9keZ2/DfVodrCbpLeQqf8uLexUeT64U013dx2AvWZQF/VWhA6oWPc4tB
# DATA 5/OqSnDour+6gafNN36bMafl5TTNznfG8Wj3NiyuZeEmeomG7NPdYUzvOchj5hsBJJNIKFRyeZTcFvdopiB3lgaIWFIVwZPa5tWh
# DATA 6FaD7zBT9ICPn/FFGdjZYD/JwVkwmY7Dh7KFcvfBeKoOXuuPYn3ulos5WTfl6zvZgrRajCpUbUTBTzXazt6+2XClw5zrAVe20M26
# DATA SbbEvIh9YhO7lxT7Qln08/XRqn5slEmmB5NJ0O7Zcf1ksdSW/bdpnvtrM12dzMsa2Jvn98edz/1cVSwDtqFhdw4n2+qbspNvnCBv
# DATA rUmmRGohe1kOIH2J+bWLLR/9ue6Bom0ydjEaa4poPJDyoWGsHWaLx5Ns2rWefu31n7/3wTvvHFty9CTNkpY9mZZXVRfXGxBw2FEz
# DATA AIxE26oa86QIPbeeYRduj/fYq3+Xf1FFJ7fhLN/DQP1Oc4C8MropTXrvhVUxVj3DJvzSJ+g22GLqQf4HjyYqEpkOm89tbKeTGdxX
# DATA UPHJefKNJxjKmn0MDKf3Ov8DIVYT0E/UiH/9tVc9nnYmjAZVXa3tsC5472PQDjxG93jYvTSEl7Lt0fgUjMiomTNE7rNz/3XMwrbe
# DATA i7GPO62RbeNDb/H1bjQehJ0tlBFVtIcPYQ48JPtt19t6+BAl9vDhlkRaiu+KuhLHOMU+CC/C7beZ/69UL9Gvc/6/YtH3nf/vMv77
# DATA yY+uT5Px9VY0vE6mgzc6nPTiYfmlH//4xyzcIbxaLL7IwhjWGLDii+WKeBRq6K3ewHVPm1Eez7b6feoW1ngFsUxRq+hv2NOkP/eC
# DATA BL5B/TWCPtjYcgKe3p8oK4jma286ifrmG88hzLekv9oLSflhHJLB2PZHzvsnJ72xwPDMBWpvGeclx3467lPkpRPVSaBrPA+kPobX
# DATA UTyZyE8l22X0TAdSNUJQft+2+zpY1zT98VqHXESmYNhox4rKOPw0VEuByBuZgCZcbvq9H4z2xkEn/DmED/SLF+NihijKJhm5sKFs
# DATA m6ZJSeo5kp52SUL0bepRlvFBkernZPC3HDc84eE7LOcNT0KxQXSLN1Rt7ejwZJIxYrep8gBgw8+uzGTkHRMcjJnouRQHrWe68lMh
# DATA Sh4mhwPsl9m27EpO5tbs/5x9483+MHsy+8vs26Ovjv559lv6/M3sz97R39GHP87+5B39w+yboy/p2h+8o69m387+TLf8MPsT3Y4f
# DATA vpp9d/T10X+ln/jpP+HrDQ/zCFj2EgM1PKroyLnHwgBG/bZ8SZQNyPPZh7Ft+fHS6a72l3RX+URCMj0knzvTwSjRv4VDrHM+DJJ2
# DATA FIl9gi1nGGt3S3qyJj6ZTo4nx6zupCa8g0foPkZmlltIp7lkWlDsdzMpWmI/zE0x8RKaWiJa2QLH0vwBZpC7PHtcNfVESO0e1YBt
# DATA NQlFNIfx9o5Ui53V81Tk4tKfu/0plGgWXoNtyvNvSe+KsbzAIDItWiXlbPt86B7O0B+RcUEztGxKzJT/Ybdjzegz+amm9fdes6f1
# DATA r7197/U7D96/97fZKC9MszPpsN+WfW6pDa6eZUz8kmcXnpHEouUVuAInnCk7C2U3HXIb5B9VA5e1ZeWgMm5xeKeUIhtcUOUVDu/t
# DATA V26kzrNPMt/yn3xezNX8L6zfd175uLBzTV345PNSrlbGPMh+tdUt/PfZd9T8/wc18l+hg/g9tfg/UxfwvTf7d+4JZn+hLuEH+vEH
# DATA uhG9wZMcXaMrX9K1J97sW9zxNX3+1rixuSsUR2EfcijbOhNooDI7Ih9i+NCtFy4zKyvVlG7Od6kC/mgLO0aTG9evo+9R+WoCQFO/
# DATA Hoyi6/SurU+W53OxWlzIhv919nt0fdTLPUHnRx2iJI9SSnnCXSal/1v8hg7xHzkz/oz8oq+z72ffU5f4jfF10zSV/cAZb2lu6/9n
# DATA 792b2zqufNHzNz/FtpM7G5AA8KmHocAOJdE2x3rwkpQ9GYpBgcQmiRgEEGxAEofGlBNPJjk3rqQylbp1a6pm5qTu/QCKEk0UJ3a+
# DATA gvUVzie5vR7dvfqxAVCxM+femZwzFrF3736uXr16PX7L0WcvJ99qsA4ai5fh98qs9YHevIDVeQENQ/vPoJtP5+2+ZfF0Frz8+csf
# DATA Als3i8c6AqHBRu0LabCxo1K/N0KMHvw3uJyrcdILJgLH4mPW0Ns9TpV71+v7sjo9W2d0gZe62thSvvJC/l5c7TXWj78l9767uH+5
# DATA XFKbcdHuvVrz76vq6aXy4lspK3sD9ThVCG58PQB1OkZlsprd87QGF/taLZ2QB7B9hZ/srexrSlKzVp4xdH+8dWdrE/Fg5EfV0k6C
# DATA 38FmfvmLL/9YsRxA73bc+U9V4adQkSqmOMOXz4AHMH9Qleu5/sPLTxWFfQHkCZSrfv9czCoBGcZ2Mo11eR92sh63nEL4stNjQp0+
# DATA CTP2Ak7IH9TWUkue4KB+x8KO6vHLT5WUI3vMiig2NACyoeR29DbG5mhYF+N0F9r6ZlmnD5eHAlyXVIAzODGWhl9oz1JFYDMiYfIK
# DATA wFeGwQItK7KE52j+UMXw30Yj5NBH+iUXzsND6Vc0jJefRFbt85efqDlBMoZj6bdIW5/Svo2fX3g63XDeKTJWE/acJhKqDkj25acJ
# DATA lYCHhhJ4ubHbsdVWt9TSqP9h1nPXt9iArdjFw9r034oryCp9kZ56/glwdjWy9a3Nqt2McxAEj6iUrm9tNbfub+82VpeWlx72tjfu
# DATA 3lv/YP39jebW+r2NO80H23canMYGpePHrUdZfRVwH3qpswtT+6XqTHP3/nsb99BYgYMgUXzz3u7G9r31O82//mC3ubNxa3tjF4vw
# DATA /beGRZsn2ZPSKkjvbv0Pe7vbD3Z2m1vb9//mO43lh72769t/e3P9XvPOxjvrt77TvLN5773mxr31m3c2bjcQaxYNNbRacHP1pbDY
# DATA CqGunjXIcL9haFstoOHhDSpDlirUr6tXrqxeCZbo34h3WmZDpPnyp0RhioJVXfCSvncXxTage08OwajOm2cULBHuGWICYXFlijSo
# DATA KAoORNVlEBI+U4Tzuer3c+A5f3z5cxYG+c1TrWuJCH7cX2HiK1kLfd0VNc4nobHcFJ7mIoCrsbfvyOdg+o6bvdGEfWjg6aYZsm33
# DATA 9tRX+whmh98Vsnzt1tpkY1tJ2NYGWTbM1R3nUTYcdtSdPk2tLoRQJFH1oS23ffAs7hxSYAHiVxifWc1Dk4MMHIhJC4JCCqiDG/6s
# DATA gdNrOHP3qJ27YEUzAilVACey+iZ1bzzcb9SumR+vhWWDk+t3yGTVuaQoR/Gc50Tyv/jyl8hZ4RHwWmDFvwVVhNoKSgCBSqu69Muf
# DATA OazaOY5xEagP+JTnLw/ngUe8k43AhJ5HJiMnWmJK5M2kKwzP5QSFxs9Rrvk9dA6kB+9Q+ZwHBP+o3+wHAGIm7CO14ZV8oQ44+EhV
# DATA B6cVTNhzuyTxeWe3juK+zTPzfBR8pvryMzo3uBPBsOgE9heARXHdiTJQznJwUeuBxqsDqLumoOJjwSXeEHXDaBRLcb6xl95e312/
# DATA ub6zAadRul+u6W+lUab0XnaGOrtKEmgfvfaMdZVXXL+KHrRqrYBM/4ArB6wbmeFzEkBARoOHVpamBVWSpWKdv0ucjlvZivuh/zTX
# DATA ZXPxwFukYJDAS2D9kac42xSeGL8rXBFvF+BjroKeQCBOJnfDNrmTqHKdHCcEtHOeVwPZnKxRWhubwdKWFbd1Tw1PbF8YCymUlDSN
# DATA ln0YVUmUn3/PlmsdQvIMDKw4vYU7pnBIaDzsdhD+R80+/qmXhgKw4Al2WPeeerZOH+mDqeypMfEzUmNOYo2BcRNUcSV/2tCnKy3X
# DATA unTFhvuf7o97aLEdgvpNDheif5gmQFclhqOe42DSza11qgAuou90+wet7ubWo6v6oddrNThDw+pzPWMs3ZvHukvhxDOFA1Q5B/Sy
# DATA khGSEpTLOB2avKRiGS8wUKQ27imhu3RJV0S2AfDxgiON9w8qjLG45F1cEyoSipVBdhfHDytkkj8gxZi6J3yGSvMX0eMBX9ApcEPL
# DATA Uc+QxX6K1zvJIRLSTzwXWjVxIDjbXs9I7JDgGXj1Exo6qKbiFyC/Fp0OBdxNnAO6W5LTcrdfmdG6nVXlqICZtudwFxQHVy358pd0
# DATA 8j7Drv8EX/yex/o7XtXf40rg/eUW3DDMuO5t7H5wf/s9T16KTbFO19Hn8fLvHJ0rS1y8DL6zJDgekgjdlCeeJ9izUJzjcRW0ZGWW
# DATA 0GACEVnl4AsS0As/Qv/Y+kLgNXQ+cbi30QpGRO3QqxVLE+sL+QCv/T8leA+n6+lzY8iVrp+OysbcolCS+hjvvC+S9za+03h//c6D
# DATA Da0nUQ88Tx28CZj81/JSQPpKiKHH/LpwMYg6G6kapgwj2vPP0cj2WxS2viCtxA/woi4uV6ybJW0OXLx+n85xKUFXVz0aYneO25h7
# DATA X7E9nTrB3jVV/fl/8LUPtaU0tWK98Kk3APX1j8zFW3vUq55Jw6mOqbAG1YWpftGO9zZfvl3XdnGTBSEXpvF3yOJ+rHVEAR8jfgxj
# DATA +oKGrgb188it1m5bsJQ185PWypWrcjTtzjFEMza0h0CNi5Stl62wC6MlLB0exO2AsMkOT8a9D2GToRjdbZ0etFt1bdHDXAwi7qBc
# DATA SQ5SX59OPapRjHIJ63PGxe9Psif0l7HVUCRqEwaijlTrucuX935/FHr1stWsS8lKiOUNSG5FnS04NcNIwB6MZ/QATNbwgfoJJ9jA
# DATA WhJ33l1XM7fz4O6O5bqgZRw4Vu45IkRIg0Y1l21nsJtzKUCQaKyRHK0nSOjPaI8SQamNYA5rMsXCcBflOCAagnyIHfIpX06TJL1M
# DATA PbyMDv9eL/WaPEI0giYtjZ33Cp0iPTB2pxQdN3uZ0EFcC1LmfjHsP0ZRMOi79GIok9oEHaGl1F1oKlHr0Koeoe9rOUlK3uqUwX2v
# DATA /7jYUKLNACjGQ7ejEk3hymkm9YWQYfC4YLXxyx/BCfKJ4lp/FOwWkzI2cAYXY3YItALHSFG/YLJWTwNmAQSu7RzRsfyz30uW0KiX
# DATA oOifRoVF6hUxOpxGFLD12DRXYNArdd5bb/EaxWHXwO2CvYRHmf9Qu3rn5gnLNk5BI60YkkW1E1GtlDqoH9jFVCvA0OVDG1m7TiXo
# DATA fAAqLX9HP+h92INofQP7yl+kXnARj/tbDZ/EBHmhql0vhrsC8EivAJ3lvtIEJ02fdLS/wnksx6cHR8Yx+vAJ3g3FUIqHfw/hTuAV
# DATA d4DmIXWXW58PqU4OX4XcEcNShxhmB7k3oDVgPA1WtKeXFxHm0v1yOV6lGK5HIWV7X4t+iUeBVhRAD/ZkyAhPG9DZUUf1bIguvFz1
# DATA PkV/QqvI9rW7hg2e4y7xGLhbzkqYb4qocsq3giX2OkckEoiJmOdLfzZAx7HHWURSMsRhWhq8hFAje5R0hEZP5XEMWTvdd7ir/oDo
# DATA CIgDVUHbfcof6MsQ7rAxjhdJoDrkDzzanW9D/T98oDJL/gfFuX6jhGJ1VX75j5aLkapSMXO8KyvpTF1HQTQN+DjyQMMhSXR2r1gD
# DATA 5xR0TSDM7fGgdIPIJEtvHeT9LuRTExPEX5p6F+HBwlyHhJLI+91HmCkobw6zbmvUeZQ1R30ZJwWCgFMWTaphqJUj0leNtDJFnv8p
# DATA C8TWAZCE+GdgYcWZRUUGWO/xMv7lb+DcoVvLU5zvZ8KMqAerNw0yq/A4nN1hPLp+rupWt3W84/8A2Glxh10x3Z2rBaaAXjYeDVsA
# DATA JEGUoDUSSq41WDKAIgTzb20zgCZ43IMQX8qj1G2dZcM8gUyuSetoBDjm/R4mkEU/0RsM1kJB6IS2YhoylpqYg43lb/rE1N/Vzlqn
# DATA XXmU2hf0nMJCqoXfFb5Xr/dDIrbIOouJ0av7G6FwiSO+p1H9Krfm7kuxEPYaKCgLdYm4QjNqDzwEefUxFER11AvfVvzpuhu/jeOy
# DATA 91HYcOepRk9K68n5xGpCtM3h/s40k4PbC/RO9WeWXxdKtk9Ron2BuxOkWuPmrnV+KG3ANvkRO4r8EdQMz4yRhw0Uzwr4LVna6Pr+
# DATA W9S5kdoSefFzRxHhesLYxYrZRRm0SO+84B7JUln8iiIOTyo37eRccG4OfL7FjnDsZPKNhFFtCZeJgYY6vSo6u5rpZWwvdZ9/RCBK
# DATA /W7boDYhOS34Z+osJ+zoJQWEelQ7/AMolF/+UHegGtwtKfpeyxO6VXahtvuXZxQL6cmLiJt7qZlzsKdZzsmjotacUiBrgmxoG3O9
# DATA IizqgJFH0D9idXX+2XCOneK50KoGwUu1TOT1wDZtvOgL2Q9JTvBYik1WSego10JJqz5HdKImYyNuo78Jwlg4Yl6xsnSGo0bhlBkv
# DATA ZY1EbfaW27I/CF0+Ks3Il/Frry6BNxVqid7483WRS3A4yDluvu5amp6jdgPzL6mzAXG8s5IO0hCBnF2LNcAmJKM+1msHqn+4Dklr
# DATA 0zmeYEcszFWSJoApaPXOBCcFihXopH6pRvxrNH2Q0eipdlNNQvHpWaiN0glBXeI1m3uOSwBGfZKVVpMLBPAX3gTk7rDfRknHfR0n
# DATA HlsGZ0pv7bDLUWXKlh2+uAbrDlOwpI71wU8yAtomGO3xqdQJyZlE1iq65hrjdcFZrHP+HrPPDwActtTMnShR09YjOznsnLbQh7pY
# DATA wBLd4+LeDVFXwpbE6fT7CrMO2IatXjJm5Yw+bpHpul4CmqHLPlPuHn+53fgo2oz0TA6uOGIKyM6NXOJ/7N3rNUdGjuueH4roIbFD
# DATA DADAKvrfuQ2Rbtq2r7Xg9+7f3mju7K7vbph4mM2NHdyxzEQRHghOWO6MHRcq2YuY64zlobxNbirg1GqJA86nzaFID4592tiofPOl
# DATA iBPjcJnTTg5g1W5UGKn68riBkb83FxKPb3CsEkykZ4/hXmlQGBONJ+0g4dSRWj86+AbOwF8lS/1r167ZG7GZZRkgvp0RigQjB2eP
# DATA Ov1xnmzeXX9no5KMc0qMAP6AjzORLro3Yt2f2iwDQMMUNRLSXfL9cX/USr6nSAIOdlzIxxgXPszU1I4zjD7vIGoRZO9q8y0WwzLG
# DATA AxtuzsGIxAIq3s5Dd8J9d4/q+5lbUmoH3cnEm/T8N0B9kOJXajG5Z0ULhOUqwZ3N+NB2W70mAUuCXrnJ0nyJhlahWYaY/8OTDqaB
# DATA F66cjDnCDKHdAJLWigP+IVSUTaoSX0i1At0ebK4J7UFlQl7VNgQqEKzmcQdw2nBNH7eGbatPANtvsUqY1OoYbMLDmVYuEDz+CV0w
# DATA pMLnD2QdpUixp9rIm6CU9lxdPj8hzxhPS4R+IlY9/rMCn0LP4suTrZGwHAi5GFKc4sOU7BmYcP4RwGJ99PCbEWg46T3vOJeQahH6
# DATA 9eLL35EVG5RQSqJGQ9InkangCwtcvDGCJDa0RxSYjPnezVLxw8LR83t3/DEv9cult+oPa/Rn+Xy5QsF+9PU8g9bun+SM9AM0X8SH
# DATA SmamcHyatpp2oC65BWMNvmB/Q/eICCfF/+4VZ8evpjyvQZHMPHKmXKffiPTN2CXotEYGfPaYSRTPVdJuCTwa1D1+UEJQMMctvaaO
# DATA JIiD2lvaTy4la+W9+ponpkHFwazAnqA3U8f3K/aKgGv2UyRhXm6ONzIjA73Rb0mbxAMH349pFsgbpLcHTvHvhmMokvoRbSbHC/m3
# DATA rNh/QQHppPHVlGWxoHN3+8g3XFgdgU3vA5cMI9/oLDt+UX6+Lr+oBC1Ya5JPp6KQ8FnB3AOyh8zJnDoZm0i9c107e2d+K+wsOWUH
# DATA 2KBg1+YO8HvWH8K4ajrd8NpHw5+aGqeQubn6n/ob1585OykXGKTsa7AUflU+OiYtqFiM+dvib43bEUyDfmZmQBQKhyT8kAMqjbV0
# DATA Ab8Ux7uBYrX/EXWIP6DYTI8/BQac5yae0OdclFsB+osJOpztB092SLwCqGJ38zgvyfbNkhg5rSmZiAoaAQ29u60mtdPTs+XvFvnO
# DATA VKqem14WzHIwn/+q5oemwHi//gEDC38dRHJ8gSzpE/zvD798xjLORedyMECvij1KdsK+6Y2G7Tk67gU2b6YIJ5Id6I8qtOTHvw1h
# DATA C4orpDb+Jpib/6GG9GsMrnz68mcv/zszbz0/OqQhqnX7E8W1qApYagDX6R8ixX6ianoeilGfmZgXBnhpFESNsYv91hYHDApwWRYU
# DATA Vle0/pmqQrXz2tIbV/WsHJ4Q3WA75F9HdreHiKz2EL1WEE51P5yVf3JGXEAUUW32Czz50BkRH4gxFOnt2cViinLe6L4LL1HsHenE
# DATA 1UVdN/ajsASkjETN/YrkfOySNkNn+S8iStcXsfW8fM509nGgxwxYl1ZlGt2WzgzAY6fnzvCxY5XgdpRnG+Dku4VokuWysf6jfAai
# DATA GDhN1wD06MPsLC/tXeJ6uIl9+UktezICVfB89mXtyyfV7571wlykofZ64G42t3F9joMjVB3HA+1MT7Xe+5xMI+iGStY/8AgjZX49
# DATA 4usWdN54KGuWD6necSIc+3NaU3wgtXOjUzVR2I1/yQYKpb/KsbPFuBq5/rV2X1Bp+lSjlBIGtTur2l+Z5HQsTkrLKR74NGLrdj8X
# DATA +PNFLD+4oAZst9DGi1gt0UWe4gJjOourJK2+0sHFesbQYJ2VtNoc6akVp3x391Gj5a93J9gdoGQoCGqxPuBF8+V4nH1d+0LxD3bF
# DATA BOy5WjvLBvAHK6qEp6AVqOBkTyuay3O0OGiHX2sED4tccQr8A36uneQ/R7MaHO6ITJFArJSas9+AMw6Gi9oQ8Zef6KNdYiQIYTDi
# DATA BBOX2vTmb+hZ2bMbfB/HbkEr4luLiwdBMW4AihRV/mjMEkWnvSNuF9FKdnSUoYJQdb6kNYez2NU8IzIVTxtTsb4HfvxejwflPOPD
# DATA Wrj69m7xtGi4CFoNa2u6RwOk506cdRiCRIWCGCSnXhhrKRK97zJ0Lu4hAjjTSUWod52+tdrUeC3AqJlRKG0qCbgKqQjTeLBpo4FX
# DATA lELmfYFrB6pI/kgRKUBsNtqJI9U45CYG6iFghMN9pxmWS19RX6phpui/AwIoEK+3opw9Q0eU8mJ8Gxdjb2m/NjRoRfikumzwi+q6
# DATA jFwO0RaiIalfo+MhAYnrv7/PcOjtDj5WawrJAAATXMkoT9BRrtVu4xMlkGVHnQ/TqHXyy38r3Lmw2X+iqB8E0x9jrJZan88oClRr
# DATA qBLaQS9go+AWwQA0KIdgWh+jB+XP5J3pE7EwvA57PIEQyYV/+QVqg/6glB6MO11IpIFGBGHz2T3p5MxCACcETAh9hKsDFydMDmBc
# DATA POD1cNDvkokbTkwtK4j6hpAPNesBfRAwMdugIK9AT/UIIDi7ELyjKuxh4gMTPwZwxepArIUjlBD/MM7zS5diAY++9GUTUMAZKq5L
# DATA db68GVDCFPT76Te/qWOTDYnKUybGdeX5YbQd0ClhlpJdDCvGm/x+rM+cCkSVJZgrWQ87mdJnbtwsKsbppBDqcBILdO9i3y24AfVC
# DATA Tg47HYbKa85VePRGGUPxRE1Zy/CMcAr/L3ZCmLUrnHNjchwid9QlN+/t7K7fu7XR3P3O1gYsK3AztUOQkRFOb5/A9g9Psva4mw3T
# DATA ia81pP+VDvr97gzSYy5MkrAzn5o/NxpJURWGB5ULOiBmXs0H60ahJfVLbELahdSWJvyyc9jyPIEe4Ss8do2QY2Nrn5IB73eIU/dc
# DATA iaUvODzY8Z6afvgSrC1ui8tJeiO0jYRaVyd4lMxkxpn2WbEZ1fivG2uw66IV8oO6yHyDMmWEu3g03DVHtkPEVn8m5Ev4wtGWwYO5
# DATA VWWzBc8vYoLn8zgmDZqZP+MY/RnC9RTWPYv9z2DkdBU77LboLua0OJU1qBk130mGjnli+UVsD72GQDhxsWX6HD1zbiwazFBEUYS2
# DATA eWva/Q2sTQS44oYm8D/yrRiNg59rqQcsfwTMd0GK96j+3J3GeoL8Jnb4T9xACvdyjLdciWVq4qeA0TW0A0do3muQNrySSN1oYw8v
# DATA 86T6K++bl1aF2JAFROapiNwtfJAR3g7Q1QPDo/xyF4o9UKVYNigsuEWMnpBOrL6zoC5/yxd8sWWke+/eaXs/0/yOUb/XJ1Xz99qk
# DATA umZ+rKoX199oHew7T/Tfy+QnZxqLsxlC9ZgK8xkGRjxNLnY+PEf2/5QcI34MeCjaFcDiqX8aREjsFSwACMJ2WDJ04tx4StSTZYje
# DATA Mer/uu83irIEeW6yxolp0M30YgI6wQnK/K0+Js0aKqasKosyRIGDV13rWXS0r3pCo4Ju8a6FUvxnxT2rd6znVXQrTLQv1kwtPmrC
# DATA NZSugUTBn0FQR6ElRADx4kUz5osv3TYJ/fH6ZJf+uDr5W3bQf6hjm7FbcMn1AMBNMp5Qnx0JZ9VhWX7AtB/1FQ/2KngK31L8a9C8
# DATA jWkNYJVtxz1IJPdId8COvoATxegz0BEsZsipq/NA3Z1/jceDPj5wX7H+1WJSV6sywCeEEipcYdt98JWRuZXyiELanfgggDC3OB+P
# DATA OM1IzGEQHAktScIvz9sJgUkwgtO8y33ItTk98QojZf4EzjtgZSs8cuNa7NDkCJ2cFQ5UEiVpKPtFnwS+0q6xwczIYQBQyUpsrxVX
# DATA mV34MgLAOs8EfUEBNOjUxcLSZ1KzPcVsLZ3U9y5RxyzXVTLDJTtY5rpoVwrDL4XfehB9ZLKvFhsSbPxEiAEEO4KrmBGA42IDaX8G
# DATA zzJCng7sIslmfrL9w6TqM/g3nDfgGZ3DUxaA/cWeQXHLJJwgRISoNwHdp51R0ZZk80fTBRmavotfdUvME2uBdXhRFtrgHAlcCwio
# DATA PnfcbJx0yFIdRGuGQR7UKWHpxwfW0k8/52dNs8z7zwz3Iqi5QupwUHWsWzpOlOuQPtuGXug/LjPwhK7jtoQlLo9FmWhzHfNKxObI
# DATA Pyj2MZVKTG90C6fI077WvZ62ekoCbyeg9hB549hpnxoB10VIZg7/ajdy6Roek9zn9Bi8EDK5phr+pQQISN5+ESc2IWjTo4tgmP8F
# DATA dy5r3DVgGQvdri3WHlCaOgtsrYKJkuv5M/SyJQw18jSewjKnzxrtKnM/gQpCZzwhmMSk9yAHt3S5893MvCPZcbbddwRfXcsFvNMB
# DATA KBkd7BkXAi5xvgZvNp3EOhGzMdOyOToi+Gz/azJwRADzFd/BvTSJcT7tAKAx4TOoPmtCIFeT2JMO5CpxsAswqwuF3rtIY/SPAzPW
# DATA s/Dh0IbZELo9Fz+FN4MftUcyN/WGAvC5GhtjWgSRFG55KjNLgtWlrNy9b8GTtKw+f9BmEE1nQuhwViIxmz4AlY8QZIc+CyVIgA58
# DATA nR0OgkznYJ0BIpG6UbmSictHg0FHhjt1e+plla7H+0XCVUiI84WO/mcNGy2mGQobZeV2C+mhm4GluP+4Bykbe61BftIfhcZvifmc
# DATA Pup3x6f6uLHuVKOzAaiY0oNOr43mMup0XeYbBEM/rVM9cYfGQtsrha4Tv7WfgkT4Srq4xPW0rbvsxzjgYjmkybpHolIjR39MXLYR
# DATA DYP3rol+kDoNbx5GY3dyWXBpgyb652rK/Y7EcAXpV1kcWRqTlH7pY7A5piygOghK+1IOs27WyjPOWV1fmOl46YHLvpmsLQWaRnO3
# DATA 7inCHXYOjUOo2sP9RxnlkVSETYp77oLvBjo988wbExu5hj9N9Bq3WS7ulY43owgzE1vGHzrRZa7uCz67nJSWKuXkUlJaS6p88VPP
# DATA y8FEoy2lJIMrZ8Zw+mGbwRBS9nSp2MEYxxTtJxN4Gi24rkoOtvOodYyIpFxHbSjAneupJ9xqDGXwaKJkVurzegikzJUFXbXUMHsd
# DATA FwoRU9MSWp+5rsuqrrKqolp6FDwuv4Uv3qq3TttX1z5qDU+vrqmHeE4ce6BMdnY08qgBybf6oorAWg1e+us/HhAQcclW7mbDtc9l
# DATA 6r9SenxyOKx1+jaP1CJ5dZlfIa3xsdFkAHXrzWnEKdO0HSiiVDR8go35SFhIXFwM0+3QhW3B85k5tx5nxgcN/6gOhv0nZ97PKl3q
# DATA h9JBTbi3ha5u1sONnN4mATVaNLG5vWrAwQKjUedzxIg74AjPdgdTBuuOum6g4dtFbJ3m3xGMj6BCwFJsJSVWl2u9uSYjI0XBK/zX
# DATA NYvJYpE+xDpWifY2WtJrCs4pJdE4vXT6NpGbRl6pacSQoQP+oDsoZXbhSeRt0srBQc8/AXMf0oAkJRs7zb/5eBJAB3mjVHaSTjcF
# DATA HG140rr1ykwdTZvPu/g7074+qi36h5G4RQcYScSKvaKRAGXkIqHc0x3gjRLB9MTMs1Xkmp5E3skpjEM28JEw/JDBMaxf/5OqpVee
# DATA JT9jldiiVEXgFe6gCsNepHKhHUpSmO8H6I9di+uyLmMAE1enYGJiH5pSqRFMLDcfdHo9sEdHSYpZu51Wh7HzAT/HyVUwSI7z2ovh
# DATA N+ie7c8zWvNmvrhYucZ+LLwqWBgPD59psGP5phBauVQc2yvdQ/TTsj4CeRjqukKY4UHFTq87s0/03IY+0NjlET8JtXjYcj3isD4X
# DATA wRS2Wo5Q0cUpafqWof75UVZzUs4R+bIRv3YyJgqNZhs8wbuRjHicFdB3tbUetPQhFb4T98tlaUlKEWqsNXJHqGk9Tu7Egce9jrT1
# DATA tuy7h0bqs2UjIU2JpgwdIe5RRzyBmbekPmGeMxXU3VnZJNJQZzlLWHXu+iQUSueIr5iLXGMdcCb2QnTp9QV738VtLNegPzzGRCWW
# DATA vmp0C3NBXaaTuqm7E7mo65fl0O3d3yIX2h4U8lmxaGUnioB6FXaT15dyYH7OxJTCYVQCKSQUplIHHYUy4jAIynN0qXyq5D5SQrgC
# DATA YikcVCWQbEJhzW3P9U7AmP3PsEWUpYqiXmmGPLowngazNCr8b4DTpWvwfV718zd5LGGQ1LDVUSvygJp9n1pFLGV2fXXxZKSPts5m
# DATA D1nb/js5Gtfjrq5P8TuaAvVhhZ2T0Lik3xKleO4GGsJYGoCNl5FvYzEITGa6KtZQE1NJTbXGxIwji1+5aQQWy35rdMHAVGWVuou2
# DATA pBI6Txy864vB+xZiyrd02GRcaxpFLWAPeIIt+BpQCVLPgeNC6AvUuQDLI+pnYfCCut2S594TeDnMhNUH95wghvXlzyCSTSeTtxiz
# DATA 9EagMFmDDxNbEZqC51hSvxAmqTSlY3KXr9NPE1EYAaaBQL11pBwltSNzwThX59XBWZK1ht0OyljMi3M6o7NWW1TXR7THgbrDt0aM
# DATA 4NhRlXdOM/XVKUjH+Umr3X/s4s3WQpgF12908T/Sa3Rxhs+o6fP/ki6jc9CcGQA7jdpF8HxGF2Meoy4sqYQmYRdSdzfUdICwW1c9
# DATA ArvrwhvE3LTqAXSDvVbIjcQ+yf2euoN1/QwPMdJwtAX6Q7c/tr7iHtHyh/UnxIARxRsOag9SiZxWRK4DHZdimDLEo3BA7r8bP0ER
# DATA VP2Fk6vt5/TsYlRhxvfKSC/M0COGbldgiCSGEr6LUwAe9IHoOsUGT+EMCZGEZFH52Ba2FcRq/UsCR/DxDoegZoDFAGKuZoCG4roh
# DATA RVGdiHS+EJg4xfApU4Ag3AjA5+4AfNmvHoWHcMS7qCcEcuipJTw8EXFhtze4sKlYoje/sWgZr7mS3WlFSmkBW0E1xWRl21c/8XMM
# DATA o8l4Rl3Cnacxml4pf8iU3CGeR7l24pvC0m4g+BfljVPn3+/U09/r+LkvSAbzgDTxkUXKdZJ++B7DvXb2pGIkwQxNgy2DUD0TNieW
# DATA DefN5PolyIGD/5niGG5ho9Dl+8XLn+gcsL+msaoHbvpadMEB400EJUfnzqi7vawkOh1FPQlTZnCGOpgEKHlKFpWl/tWlpUnhwD3U
# DATA DtUnrRJFFG9vSiSodyUhb4pG4IBfjvgRR3NqVHR6quJUEzLiBZfc6DdUTdJpQpPpbNeUI3Y94Qon01wppCTa1OeSBaSjc0lkAkX8
# DATA dCXuNpxUGTN5nnbgipk10ItSWALqlikII0U95sgH9lITP8d/ESk40WIF3pRWlt8wLFndzkCazxPgNQmk9zrTt1JCI28NQdmIOVMJ
# DATA zR0rFXXB7NeSDUwgBsKC+ixH0Hf0BOu2GdJ6AIAd2AhLFOjRParFYdZDeWuWd7vcC3E5lBG0v5Ibl3/b8mVVjfhfDkqEUP/z++cb
# DATA Weor80+Ke/2LEGNO/7WB/yhqc9KmO4mv5A6LV+vuO8EIQCmm7+G9kQciJMQWCVOAGg2CMXCHRSqtdifH229JYNsL3aZhKIxpr6Vd
# DATA IGaJZm/sBXHzgojpitgQWJ6cbUIwKn/PDfRClgfDk6hRVq5wmeCI/+cwQzhCnHpe6BwqxvOPHvkOpLYXBqVOxR/axPZF8vLPjNYF
# DATA u9qEvVTiH3wC9IcfEmi1qyyc33xS4ypAw2cRnKIaQS7pqANNB7gH6WJa4Msvst4nOHMEq/SiMMlXocRUrdpjrgABFR7sGzM3P2C5
# DATA dM55ocOgSWemD21V8RuGrVXSk7GYDMQU+pnGkfs6Kkt6LICoKXCl7Cv6picrd6YYoXkdsNnniVABzp7iiCqFcDXikLzz5XLm8RbA
# DATA ZeitaF5LdNy4TkkrgsLByqoh5YSt60Ygn0toY7h0foz7+acicIYTQHjaUNRNOj2mFprvbXwnsg3+73jDz0nVDLltqUl1jZT1OJqB
# DATA c4QKOm0xLIAUgwTXDuRApkzyTyYeWtdsxYMJ8NyUGfPWcQWoJ8bpzl4GyS2Z/t5LN9tKCHMrdu7fdbVlqI59lPpHw5ZACtjbn0zJ
# DATA fl13z3i42Xe2+kMKuxmoPywAE7q/b93fRojoFfW/1PVzxQr4JFRd6OVqn50aZ6n4kciOrI6LVMUFNyCEkTQ1nohRgBIpbv5Z5yeD
# DATA sl/oFBT+JoyOUuxv4iGxh/FSc0EaFoKnMzNKvUsHicPGhzEGdRXzhuFrMXgfws/z0uF8M1mePXF1l/mV4yBf6I/h+mFMioHZpsKx
# DATA lWLslOC9AnKDx4G4XJriAFp+VeAtjxdHQAzD3sW+mIZqGLgrvSpSZRQH7WvCqfyP8v99VdhRk6nFFXDDnNukj/0MPAyMmfAXX/6y
# DATA kjDGWlTt6cA7fQ3Qgey7jBvdddoqwt+zV66+8aws2F8lrH1OvD7hAm5c16tOeftYfCnuqup7w+8K+4QQgC57nI7155ZdKCAVLcYT
# DATA Jp/tSv0VNuNMQNMLbP/44U8w31Mp3fqtTJFVHUXEsD9SghD5LapNVtdV7KkfFLCs/iCTq5DM8ILBL/iDSXHde0IYQR4Jl3EQVvjT
# DATA YoGlHNPfhHjWkc0SBcecGbm8h7bvmgiPaaTA+sBJpgF6BDumgpL70QYlYlOkdlBnmYXAqxrZ4I9wR4+IycY7vX+BAWr7HSycHhC5
# DATA ZfA6V6yXhumPPp31irMkpCqOKa7QfMtfXnDuzy9dUo8qyaVLpoZJmFK94mxHB0FLfV1SfR100c//RB0hJHLAX02gN1dUza2UqsuC
# DATA bbgPO6ukn2jrZ54/poTjhL6X1wi77CR7UlpdKS+YpAgod8Xw+rwvFIlv3d/ZfWd7Y6e5tb6z88H97duo+aeGvOgJUfjBzsY2BlGI
# DATA 09K8vH3TfeXX4oELHolztr64qH/Uz3U3Jt+23Lt9UL+ytrqyWFz729v37+02N+7dbt6+f3d9E8L305PRaJCruoHU7IqkW+v3Nu7Y
# DATA YuaNX+XOg5vNrQc372zesoUdCWs87OYlZ1XtysPW2rteh1vWux9s3lY9W795Z0P1buPt9Qd3YGmU+DHOwoHc3djd3rxl57rVPu2g
# DATA k4l+ASsWXdmVtXJQ2wcbN9+9f/89Jojmuxvrt7HaKF2wpl5tVIhcZGI2IrS7RYngQul50BqNsmEPA/C+CxM/zGoIT53Bzi9j1Fyj
# DATA dumbqSvQ6byR/HkFewHWyNpdj41y9+CT8YEtz4n9mvUkYDC6sqNu6zhvYJVTEtti/ZcbCLCqagjZ1WV8JZkDfMLMABEggBfQBGPE
# DATA 50GmPfPoh74t8ys3ABITI2n4Vz9XEvx+PX04fNgD3NfXL+Tvh4ClRuFxA9x7OE0UK0XtCcvZpSQkOwC1wx9kY2SRzrHpDFpnYNFW
# DATA gwMzRA3+BqtWnl1dqx1cXWMrm54WjQdFkUaOB3UkKxzXjSfth2UXPoff7X3IAgN7aLVuZcPRVnYKO+d7j0db4wPFt99jqHrVE/Ea
# DATA fqo38MtH0iV32Pdh3ckL1jE6lOyLSrJ7NqA/g1WRE/tbUPmxAySCF+vci08xswCpBC2y3FOAkgHI2B+gp/EPv3yBymrS2yKE04t4
# DATA wlOmzKPXjWDTOCd6mzzs2Q410nNGdFU0/bqi4Z2NO2/v7G6s32m+u7u7tYNfqiV9Y21tlSn8caszIqATZK8lHdnWOc3641FjZclG
# DATA IosAAwyRV8ziLoKW0AVXrW271VVyptAsuTuE9Uz6Y1I2CR3gjAay7hE4Ceqru1dYv8Va8YvY4CNdixWLuKMJaJXwiBcju41PDCqH
# DATA osvOEYgY2ZRMZIgZoErmi2AtPDxRFdQGin6N9s7WEiBlwKZZSr7llPF8EL7VSJZXl5eurUQZzK/RWwLcI57CpdbN4BOl1KcJzlTV
# DATA 4gOZSD7KTd5wemOt26yky1pHzPJ1duEq/O/mxjub95JbG9u7m29v3lrf3cCntUtv4b9KFgjepSJpuKpux2G+0Eww4F+FwwkGw3dx
# DATA YQbQiuonA32/8dKf53m3trVxtwnDbo76SizYxr9L0AklOpTLNZ0F3U4UHnzwJWUvbzJ8R5Nflg5baB6EG46YzrJTQ41xhfAwTD6i
# DATA +t7f2N58+zvNv7my9IYSL9SUKdq+9a6SeJwvlRzSOR2fihzD8O3unR2OE4A/Hy03V9gFvtVWNAdEDKyhdtpXUwxOfSWQAZhbkC3t
# DATA BGxEQaFvmSoESEwAGdcZnSQ5qA1HelJUb3vgO6BuOKV0eeVabUn9v+XUnMSWVanxlFYg3v5JqbZcMc1V/a5ABuBWrs6Cx5F859AB
# DATA PUGPh61Bk3pTUqVJ35gNm3r7N4xwCPUpxjseFl1UFEn6FEPFgYENsmyIxHLQ6bWGai37w1M+SA3VgB+CJr964bXQovcTeOTH4Pjn
# DATA wHiB4RTCXH6s865IRE614FXa8IjL/4O0XHDroq7nGTD8bukofWdjV7Ew2EeLy7VlEGjeVVNTT871DE3g2S2zlPXksAt+ECD5qP+D
# DATA xHQoTpTLRbO3srQEbKyDSi1qXrHPR6UryytaAVneW94HOltbWiqeIcHF5cl/f4ePfSkCbIInlC8D6CucJWIgr7ybZYNSjW9vtAwu
# DATA W5EZmnkNPkbw7D8kAtbzc8r2+fLTG1pbSDFJn+oE0rimlShbxozw/07ZcsAIjMJrlXSo2k0Bf3GCv5K9Q+UdcJpQBye7J1wCWufz
# DATA tDk6HBA1zne/hXNcVxdPs6AqBDydlFIuAABSsoTbekndFlFO0N+XJ8CTbjzsiaJ79fp+Ybk0cnBHmjN8pH4eO/1NbTgYORGkUEmd
# DATA 68JRmqbEGZLz8wXRyrjXeVJffNQaLqp9v2isA4vDcW8RF6IGzAXaSlCX3QRdRf+w372xcK7ammgNh2I5OOF2N90g21PebUr5ItLU
# DATA qOuJFNEvm3ArKvh6MOw8Uq/db3VH8wTPiNoK/7tKRUCSXEn6vRsLYgh4Nc2T/tHRDbYsKcJYHOfDRcURhxnNyOLJ6LRL71vjUR99
# DATA Ee0nGezFJsJ3ri2tJYvqPzXxQbutbr6ttlqHv6neIrGgCmJ89T7d5hUp5r3OkbqSdB+3zvLgq22AoRlmw+pWX10uzuBa0jkcsX9k
# DATA 9fFJ1qseDvt5zk+carp90iIl3/37ZPEJTAD4IC1qisBzt9uBEEh1PjUP+u0zEs2Wbpj3x8PBYZNkJTrRktWlpdx7Dzx32ntgTfhX
# DATA fXFxGv1hF5H+qILJxB2GGsXDh7XSW689zrrdKqJlLJbVaNSx2jsD7/EbwScwWDjSydcj+eZ42MH/LCYNtVBYXv1/tVkULyKdzebW
# DATA +1eb9zZ2P7i//Z7aohZCpNkZPLrazEA1lKey8K37997efAf0Yth22lbUiTbz9GDYaROoSNZrHXQzqGJNvcCQQOcpJI8EflaRVTT7
# DATA AwTvP5eWy142Ao1+jequHautolYcnVh1RWmvNUonXJWJWz53zYFQtsqjUZ8swwcuYD+Ol9myNpu72d2p/+2KdjeQXmNzGMZ5KMJO
# DATA LfHi9Fs3bbify50LBTAYdNxtbj26WqfcEOSlpa/CLyjJG2beYwxqhk81ziJkN/Ms2KoHETIB+zl3RLj8gzMyOXDpl3vht/tevH1/
# DATA oI3d+nu6TkqKiOTOKsVKA+ExCRLsPP9AO5pTXpKnCdC2mDzyf1O+vWq/BVqOFH0CijR1WS6H7zB9Hb6LNemNb7a1W5I3DX45jVXM
# DATA 8x04CMzcZhXaZlQ3/PVn1G6mUDHi/PvjDEIpyHg81kuHf0ZnRjs7YsY/Z5Y0xD4XuJykTVAxhkRIYPuzi0U9tXiPvUAsY5rxKu+f
# DATA FzpqInBFM+ZnKeoXBOQ8NxEGF8kga7KzFKH7wq75OlwoZgNROK0yKSBl+e4XaFFDFltk86fJl3UkmObmOWSjpMsUiPEU/vyp9gsQ
# DATA UjwEYhd4zbGbz3Odj/SLlz/i+HmMsJ/lAdAajVpgEPehygxfLxck/9MfRi2colYy5yLwgDDj6gIOezRfCVgpW5OqalLcSsonUkpt
# DATA Tabk6rU9L0zVO/tEQhfHWJ4064PsTl2URPKz/HAU4sTx4+AIiVieqWShmdk2gIkYMcgmzMOoIXm5dOAFAIp4Lx5B0cdDZN8P0U/3
# DATA Ya12+WGt3cntKVNJ0MxDCtehhvAELrmUxi7ZoWWJu6NNS+Vp24t2EK8EA7ib0YfOMZjmws+bZlxpdECzBGwPtpLprxYGBFmH1jAx
# DATA m7AFwFs74Nxx3UOwZUMh5HyCEdO6H7lAbcFl5zcxv4uOupGMwE/LOQT1c7WIS+FX+pgt+vr4cXN6BeGe1OUhnH+EZG8q/1ayFEl8
# DATA 5vfBfhj0TlUQn9kL7PXf2/4UuhDr4zQmG9H07NmJBVcD0DcuV0zNUz6TMyq+9Ica1qAJkvxozDpNIUvLSKNzps8F5xKgP7F3gKD9
# DATA mEyNEYh6WPVkSclScqDqyWTB8emICPXsB6LbmZUqNzDymh0LvlARYWohQrfxxqIURZIU5KpTZPUUozPRuvccFXifEw1R2kedpvo5
# DATA 2/9ClhXLW23OaZhO3bGFojMntnrhoCvebTC4RZeF5W36RYucxWDO1BHiTFf8u1KBEMLSHjJd4bsbio81ckdwTgsz6mlrzGvrdNx2
# DATA QNMZXYzrXnZBcqTzRCbHXyi8sgMudbdzfDLSV4MKH1dNUG81OJYHfBgX1fNFVfkifLcIPQC/snYrO+1TfgddOBsdLtLVZZHeclw4
# DATA TwV0oD8eDcajUmt4PAaPJxnHEphU2H+SvIn5R2047tmvAZ9hoEaZNaleVPaSk4X+ky0sy1fKxZpzUf0uld94MoCEhzNkM7urQPX9
# DATA qSsx00aDK5LpLljTXIQPHhOuFJgRvsb2NK43t5mP2mqcNVAUDkrlBbNARAMlvGcftSDAA6SoIO+UIJVkMTGl1d+quC/7upBFU8YY
# DATA DxCgtnBotiF1/6yxV0w4RhNZTaZbd5QsT4YDTR3xUYuKHF6v2wUekba6hJvDx045qlGKSISYveZHZCj58vkNPTKS+pz0P/Yq+7g1
# DATA bJN+iHusW7fv9IZXC4qed8LthffbXtoZwDfV7+F/US+BxdGV+aT/WA5HQyaY+vbwL5wI+gs4H71ElOex9mZoZ4ByD5xLPMTUDar6
# DATA MeCo5OzgYH45YXBUaaF6Tk5eEbHwIKgqoRDwOi6CLMzSNujdHg5j3yfi4uRYtfq3qwDnvnwFEPlNfa9+sft9gmfzD9FQ9g+UITs6
# DATA MK0pmJOUizpUQKlhJ9S0T+mGWHNtZaGM96V02FIz8waRhqBpUrjRFS0cQ+sQ+HRTfUsDWEmLZ3R7vYppoD5++RMELfuhr+DoZaTt
# DATA w9tiLeQlprHGisxefRuPM9Hn+TYt4gSqYVUSdlXAaVDbkI7HVKATwH6sgt28BfJren5e20GrU419GSYTADMorVyvgIC6VA48K/2A
# DATA H9kIR1YE7aktPxxRvZVkdRUu4pKJiVQEmt6/++it0sP25fLDmvxH1cYchgccwuNSXQDQ7SagwOe1Y0U0A5CWwPzNc1W0ylVMh0e6
# DATA Q395eZ02wBSXJSvXL4NJWcfCr9RWV2vLl61yXsgusXOJXruMVH4ijhY3wzsJPaQRHFwdwQ7MSduNWvJi8uXum4+CHXkjube+yzT3
# DATA G0xX/RQ3p0hUrUUyFLqmkGeks0dK2HmsjpWqhqcnHt074iHE923xcPSHCdcXaBt/p4egHnoJ5J8b9MULbTq260cD5acoq823cM6Z
# DATA w9JuIJap4c9uHtmr98CmPQEITdRqgddOLmLmWQuNDURtPrGjOtp6p5eDC01KkLXqiJaRaCZ21NXsF4A1FxmP2NY8h+HoNhmOZpiL
# DATA NvD2BxThWnxmG4vMl76dKSy6OdUgdBEAaf7xCtXoZcJqCmjs/8sGpSmSTKFJwDHxwF3lc0R/BF71Ry7+Ak5sE034CrhwNxKnei8N
# DATA MSpMNWov4WzqPKwwk35CDJjiqMNwPCs3TDMaUvhirsTy8agPs0dnbP/oKC0wNCMrBInvj+gpoo7Qnp4F9RV6ZiM3/ATkEPDO/qGE
# DATA zPwtBGbGHK29KOgYNhr77zqJ8SrJpem5AyA9tc2dgGOGwwEGWA9vXvO5BLBrgw8xGHXmj2gs4t+9Qj9ISRCvTqsJbkmQ1oivnVEj
# DATA GL/7SvJedkbed+Beib4/TlS3ncReGnPzD5ssgQkjoypdC0xGLYafMAqfvVv/RBHZr9HMYGbyRlIM1BjfUQRM5eQTV+JQTk64X0sf
# DATA U4nX2RuVuDkQ2pN1tX/q09E8yMDs2SVf/rSmNin5KJ+hMkR1MaCiuE8KsZQjxd5OSjGcJGNKN0ARxus2Nc6/jXR1aWmJzO5Pzhom
# DATA cBzDGcg5EUv7kXoFMBPeY/SHVC0sYwu4FxTrb2IAV4P3HrZkn9JOoLSx4JuIEHgicEG+o+rX1lb1007voD/utfnFdXgjs8DJOi2/
# DATA lHXLEIx4LBEQ4jNeYnb0t2zUdYDHsKK0vDArhNjtlxcIYhTHYkWCjv2SeLFvOweU2ohnvsUb/y0mBODMzF9Jd23XTPzlHjqaxqDH
# DATA Od7LX9LIYoY4z4BRTk0QSPlqFJbn39iD+6fJ+tZmxVmfFxDvRTg9T5O/GbbObCjS5wxNjmaKH1MgkgDbmTU5tEiFk+XG4Mi4t9kR
# DATA NzisIzOupMD3lu81FsJTXM/Myf0HTMv9NKSWxAQC1ZIv/8mHvHZcYNibGmbXkFBNYK67Wz6SbM3HZdIIuNgq4N0r2bW5fvvu5j03
# DATA +m4+4cSi6EbkFAtRFiQ4CPKyF6GeFYcvdvvHx3S1OhculnDNIiArEM0GGoHoXIlCT6rgzQqFVpcwCA8eYVH16ErKrqKg3ujrhHOY
# DATA wBBej3tdEHLzUX8wyDAvLTcPCWDoryAOttDTUqNcMi5IWwI6TYJqxt3OaYf9Pnt97u95mvePoGfLS2vXr1y7qjp0om7Q9sFkMpkP
# DATA p0uJSdpng4bOh1mDj7Ss94gQABH3zC7pYgIREY/S8n5UTQXLlTf2jlLhxs7BgHU8EOOfcVLgxh5joFQptIU8hMEn2EKjELZiXl9U
# DATA q7yoRrHIDwpqbmeAY5E3+72GhO5oH7BDba+NEAWY3I9zAZ2oDTo6OUsnDqoHQbLM/mgS7Qa9xty8qh8jRWGAgZXeunu7uvPuxp07
# DATA qMsbD7tJ9SjfQSf1+uIiuC93QbaAqVtepDoQ+RRVm2pO0GV3CfUWbAhDos4JkGQ0pCzDV+n8HY6ag2zY6bdpL+QSniTkKQE2CES6
# DATA DtS7NiFIpIaBCFV6uzVqQSBunLRMGH59+XrtWvrKREYG6pNTdFNvpFeWV04PqDYNtKDmePdvYZgPdm/BOlr60j20zucCg2dKc/Ms
# DATA 4OC42clBd3iWVB8k3/zmuYNmMEmqbefh7ZuTYDFXZ63lytJEirGKJgvmmnYMb5z6G7Xl2lq11R10etm3KcyrfuXqtZU3sqvXD9rt
# DATA 1vLqG4cH7dWjq+rN6vWr11fbh6tXVlZXV64cHV65tryctZZbq9feeGP1+tHyweq162+sHoHoOe++LZpYViqL71E1zjpste3gL/pF
# DATA gDSgIaZAanqqePlpdqpopjrAwAh6l6ktOTK6cIg1oH7Bb69r/A+GG/jF1W7BA+PatWv0Crgb/LVUOKBiMrEAT9XDLsINVfM5+jOA
# DATA w+bPoxKBAydYoCqlptRhccgU9QaJMj/811EchrcVzwFRvicBrhjIovhLjNjSodr+i8CHJvJpQ4sU4N8RvAZgp+tLlURdbCaFuFpa
# DATA NpTCLtn4yIfvMxafTNR9TNTFh0a+o8B6R/56QbJiGkVdyvckzlTgc7wf5wXhGoXUS1JL4/zSJfp2T8sxSHuF3s/RnLiRI3AKp5ff
# DATA a64PkuERITk772P7LiZyBCsM0sdydNvGBYRXO+in735KTaz2fQjFwjLfUQa2uNf5+Lfjgb4v6sgIlgNeL9dGJ+q+Nmy8qV0+sied
# DATA UWlY63/41lJ9uVyuHaJpr1T2SqhXRfzL4TJXZnGZ5ZWIYLHiChZ8Quh0oYDg7WU40gxHMEjLrY1wN/H8ap6QLyGpVeoFe4XeFuwK
# DATA eltfqS0v197gozGQIt65f3vj5oN3YGCn4+6oA+ZBCDpdAqmCKS+9vlS/DqchaEzqpDXRfy6O24NpYkVcCg72yC3oKuH0gl6sjp5Y
# DATA 2P9F86o+xDMRn1ZhUuuL8F/7jF3LFulfqVQVjWs49XNREeKue9X4WOwmzuuc4k0s9mwi8dv1n7DW1CCg99NfwhcTwGJRxWGWMLLq
# DATA pFrc2xdWbQRJFbs4EnLrFMItOfedSMZXNFI4tV5dhmVZuuHI0UabZm/2PMbKFOJQwoMmi2hAZVpJgm/U5TV3PuofL+bjAawO4hnG
# DATA uhxyblCrL8I8aOkr1g1mewVfH/aHmQHKjH0O6+iW2o+LNqjAgzWM0ZHn7RPR+OFZQEHj4n05vAVput3XGInByBAupXhJRt0c9mrR
# DATA AS9C44s4F76tL9dWrlu+FSPOhYtxGQr8Jv9Py2Yo+Bm9atqL7B2EhZDhTOdsrzg1F6119g64YIWPHz/WFcaiwKGPHvsULEsu4Kvy
# DATA x8lXAQlu9W6zQcEDVPCQPCIJ5EBU83DD4ZdftY8LjjDPEVBwmkQWlRisqC63q18x6ixMQQP/UKD90ggJNBtPzmgunpyF3SWw8Xqi
# DATA 9ehp/3Eva4ueovFVL1Z5Tp0bmyGlcPpg2M1DPOWpaH8Xun3JDCnnTstblOaazELuGxp7IENP20ROBbsAp/Bg3GkzHY7VnzX4z1qp
# DATA XPbiN6KZ2zRnnXrZieVldMYrcboarsGALCEa6KtBSmbHVlKmIptkK/FKORaUcsHRMttOUY/NRAgYtj8NCMwDDZVo9wZeVOIuA55G
# DATA yXp88+eocQBBPgeUoRLlZYB98tcf7DYd6E34sb1xe5P+QrxJiRgJf2sgyLSM7gUckHnuonKqcrc3tzdu7epfAapmJQaLCQ8tPK/6
# DATA 5aDpumDQGsYA72NNdQzAVabpAQa7WQBynfCnHvO4ANNYPNOgcAvlmlx0+HroyfUqWQCEH9yFMgFo894FnKWC5JD6zqbjoaJx19GY
# DATA KJMGswAJXCcI80O0p0KDz40APcy+P4ZQDx+wtuLBxE6MV5CTZiw4Ps4lAU4WioNLNehzNFKzM2t7EkS5hp42M2j3kx4XlaRW1bqZ
# DATA ooRg6YR2RJP7SW/Ln3OCS3be/CP6Xn0cDRVzErJT7imM1DBZ1AdKZHKWWed/bB2N4Ehtdbv9x77XAne2322DQPvYW12qoezc0UtY
# DATA XVlCx8LsqBq8XLuzeaEorj6ngMbXALXj8cy5/PL/Mm40ap4YUX+OWRQTh3dTdapQ3kuCmD1U56c6AbJ2aa90StsBfJAgOot/7vTH
# DATA w0P54HYGvpO4L8XT7Q9STlKEjuqcL+MuNqd2AnqA6ZlvUi9wAZqmR/SHXQL+LWYf9t6wD3mHS+lBp9fmOx9agPt5jeed+7Nx9976
# DATA rQc7u83t+/dxL6I5zwjtqrfWVIz3BqochpSittxmqdOv2OlMZtLF/jDDsiNjazm9xVBCPU4Z0aefgeaz/ygr8QdU/TeS++CqDlkA
# DATA RyfDLLP5wquDbqvXyxgDVK/oaessOcgA0Clr15INTC2oofu5QiyJ8W6tg04XA44Zy5tQeVGaoDue2vuoRwcRDbE6Rn3ecZ1cpxm3
# DATA acNojf7cDCnRXGJ6qnVjiD0SbtipiZPQzVINHVYCpWo79eG+NCXFauoKAGAe3ZWB9uzT1X3pmhxJJRCLftdN7a3sa/pBQUOJF7sb
# DATA TRJc7m9vbuzMWV+O21T7Q1DVy94Ncph1W5wamIrbHVDT75qjPm0one1J5iCD88v/sJM35/oWjzbH6c/gZXOvYG3BP0g/QHj/HF1r
# DATA VigizI2fkokk8UaMG6K616oeYTbJ1RUIpnJrg3hGrst5vIzHcHwF9vRC7YdrEe5i/GXoVlARMfqAD8TYOyYi+5QcY9DBuTiS2tV0
# DATA 36Pte5ftACDc31TECjlH4fet1mC93ea/bg/7GNC3New8UjdycBfZd0407/y0STPQ9y6sy9tMis/Ig0bLTfXkHDFdW4OyukYNsiES
# DATA H0wduGt2nqia19XNgFMgtTBfXckTZQFfM2A0JnOLOmtcvBFYBOgNHTjcL/jHHjb4Sxw1kTQnesTMJ3VFDVN98pES3ayudTI/J5BN
# DATA 4FQWt1G9cBuqfk5MPWvuFIUKTl5cMOqvF8ontoK6keVAfIvvMgtrV6Bhq6MWDm5YrGxLI1pgSJQgtMXRgqG+F/NBi98CoE6dtQQQ
# DATA jswlltXN6sDqF3RO4/A2895Jiimq8euptXqHJxFs9jBHZhTe2suU+fITxs4nlzu0MbsupWzQKF3wQlmeP5eqzAxHU+xlksNGZo4X
# DATA wnuddHEmIyJ5FQbYUi/0Q5iBL9TtRLJWI5l645ZCLQe9H3ZbdAGM3DRFxjmt2JefiptDqW1F63IQGIGZm2QJZBIQhy4eArFQvnaM
# DATA l8S/pN5FFK0NKaYdsq3CFWsR120+OyJ13VYlWuDWucIj04tiCUfoNvjKrYr6xyRX0kicTEfOXSTADDDzSh+XZ2gRtFwN5/STUYlO
# DATA cld8NCvtBiewZI1YXLgq+IBj17FtCofkfrgYM0Zy4/aZ8vna5VwxZQGMiacgSyIrDoLG7+px2bAk95YlRr1VqZy7exnaj195BgkD
# DATA CO+mn6JPnGf6FjktWUlRfTuRqSjF5uI170O6yaI/Ds2AgBGPkbpTJ0bosjMYXfs0hJPThrr3UgxQHLOwUAVSEHDyexb6IlzJcDM6
# DATA TZmWFoIrjqbRegHqXUCsdp9EyLZcDH8jlGSR3Yip1VBw1nXtx/f41HkDp6eXH6tj65mGbBc5ehFS1Z8oOhJMIlzIk/1TmE+SpdX/
# DATA 0fR5XStbVOZGIm1SpTR+y4A6pNWhdpI9YZdzRUWoCpyW1XaGKQ06ws/hzzKa5AYdJ6+tZa0VI5bHGWyoIMRs7XR534uwuSkHHhCT
# DATA 5sUNyefcxY8ePgWlwQFTn0COFV33cgbfNuyNoWRgMsRICw5kCf7lnMvaNHRObKWeaF2T5sm0LswRwX+JaKjOIxasHUhhT6/cvq3Y
# DATA VKTXz9Yhqp44IExQlxJK1d7OARyvne0AHe62hpu9oz6ccOAiUuPfAi6piYakTF1Ds1ELfG1KYB6qJJB7RN1/JXpSf9QC5ZrqSGuk
# DATA usElVO+aFpta19I8OBvhjC3B0kGVNfCVdtFH+WHyZrK8tLJ26dIK0gU2ox5dTS7p5zEWAGNkHRf3JNGNY2Bl1s5RPZa3jrIEQxnE
# DATA EcFf1Ap7Dqk8oCMWtghw3QFC/EnhBOGAwvnUBX2BDb1dFGewFZuSXqPHvXG33zv+ehrWlRc1ng9awzwrbJvTPmEhTjKvThdK8KXu
# DATA 76g8Rh2nXa7TzvFQy2R0jUKz++FI3KSa3BL4tmSt04rZCrA6TVzOxoohkNUKZW/kF8tL6n/cx9dff/0mTExCOPake+32jzuHisqQ
# DATA WOj2mzwedhAxodMb9ZFwMP4SIkIfQadVN7KaqmzBkTbx4iWPWr1JDpFXNpKlBZM5Re/BvtrlJfirf/C9hh4eOc0MP0pxpB21Rxv+
# DATA JsZIX54WT32ZoWMx6GD818TjoC+XG8myl6hjiNcX0ghiFTW8g5POK8yTCrW8KScatmv4tbqltg7UPXY8yuiqmtZqKWa6hGqLDBgP
# DATA erhRe+GuRjwwk58Tu5FGQQu5F52cLslaMDGPCYQlMROmHjFxl6f0yhBxL8ZwoJ6wN1w/5ZcicE/56E1BxUmVaKaoB4LNBVzNbKQE
# DATA A8zcbji3Pn3afq/f6cF8li6R8jQ2jfLi5mlvoxelqSyZ0iEqDqBIrR29jblTxosXRZUVUzgN7fRBzwjxVlLTGftcTsS9jCB7yEk4
# DATA /RD6hDt0qX9taQkCnkFGzTmkGeFCmv0PKRHMfFo94hNqT4pBFS1fjZr7c/oBx+3JeNTpAoDxh81x3jrO9GrWjsB+9C2HQi8nV9eK
# DATA jl8BNqF2x9FR5xBSdyRQMTJZJWadEoqlt6El34/eP/WpzMcB7lfqVTga+oaBgC9AkDoLm/ryVO1/i22n//eNZOPJYXecY2FIswUb
# DATA aDDMHsFMJ+0xeR3ovZ8TWgFIovoAIRegWOou6HLFWVk8C9InBykyd8LnqU8lxsMTRQAlXH+xJ9C356+Spf7y8jKZUpb6V5ciuMRk
# DATA uCPRvoj0bKIyUzq+3w66kKJHWIta6o7YAQsNf1ZJrl65snq1OHMV8BusZVbarshKPlYzNhqOe7Aa7YJsXDSjNViarIQNxcvZaak2
# DATA 0MhUUJbrO1L0cVKKvM5rR/lZ77Cky6lJ7PU1hpfBfFAnmHFTGJzFpB6hP9Zk4/Be9Te5egogtkEq9M7oFAGXUN4ocH2qYewHu4RG
# DATA oU+3kB6hcjCdA3xnQ77d3NrA59lw6D9n6adzijHTYJJugVkJ0U6HpWUIbdLFP+x0u6J4zWChGeQmeo43Q52EFKA8VBFjIHQQXAJc
# DATA 1ynypItOWnH0JAKTZQP/ga2vqAxIcDz01VHcJX4Zw5XFoQoy8ZBRMc2beN3utI57fbXVD3PCGdOFVVO0uZavrl5fK9c4v2w6Hh1V
# DATA r0MEAHQlV+Jjpm6BjirMq8Rv0fgE63KQ8LQk0pvaoAXilRC3cKs/7pJkdaQuviQqA7NAGU+OweobvTdO0gCcRpEKzcpt1OSc6DXp
# DATA rVYPLx3q0Ome4cYSZ88N4+wgtohi6hjt2daYM9iX8LZkCB20Tt1McZstesA7Rbs+gl+vGCXr3qDRriRWJO5D0LVJ2hBgvYM+UE38
# DATA bCugLPkqWENiNXmvNchP+nJToJZU9X/ca7j4xwSPTYUaBTxKwq+MPFVGNDHsN5L1hHEMNFmctj5U90U6MAFAATPrkeiG6R47GVHR
# DATA 98dKXFJ1HWadAbjPcH2H/ZMMlYV6bLVkW80dhGwlH2bZgETlyMp3W2fqv4oN98eIjE4jIfw7VDADBrRkrhYbTw9U6+729yvk38lC
# DATA 2Lxw0Xpz2U45UH2mM8wsDBgf+xUJ9dtmm9Hl/J4l0h2UdeUw1dIktz3u9VAGCoxn/2YQSg1YKSZgLFQ/f+HYCRlTRKhjEf2dda+f
# DATA FCF10CBk+l/PKMo6WFEYlaH7xlYIP4M8wPiQxWjr1vWa1OWy9v7VnEiges/2PTtLubSyenP8dJqCP7UzEbkTmFuAcEaTGVCKdqor
# DATA Z6gphg/2tC5SUTlOOT101eKuSD7VW8kqfmHyWSFb4FZD9e1HvQkKZ/VPCNf86RzTZ/U4wSQKJ1+YpjYnjxNM09lngYzmKqmhhkIA
# DATA 9m8wMGua2ytzrz1Q13S8UcGFYtzJT5APJq2DHLhdNztuYQZG8LR3K7PkjAcaiVaLACMAh6n6E29pLLLkteReBpk588foy4PcUl32
# DATA wcXDv29NOfWNXR4HSpKGMKrFXhd6sf5LCEHvGOVfRBdX2HQ4NSzAdn2O9jJGn8MceogQ+fEM4Nq4Bk/vIlRGgS+V1kdeYhoaHnf7
# DATA B6X0Ulr2KBZ0eSBhAaxvl3KPB47YjBIcpC4v6TfG7cMFFC5Pm8ip8N8Ijvknk8ocnCGehfP6IrZppqgUjVYDBm0yrIsRsgqObqhF
# DATA GkZU30pTgFD0Fg74V1PMfEQRz17+9OVPtJkwmtcdaAyJAp2lXYbsTQAOyLuLB4ulZ2Hq7Rw8i4xPQYzHTuHeaLp12DQa/Gf5M5Ur
# DATA KFkKR+Uhid0l/EuHxnJujRqeKI59UIcFgqwS/cbZMyTTwV0KNg6DoQpAUFCudPrjHPolHitOBmqVs2BHUSZw8FewNUufBHof1xHT
# DATA uzld7zjlOCekoF/cZfWIDJOu0g4TkntlCewmUroA9l+LFlfXJnihgCqnb3TvJER0XM33EB6OgOAoj55ir38kr1GwfP+aGauGiVO7
# DATA 57fwKOyqnAyMpsLAVESIWlTvFp8MWwh+E3lc1XkfJnQn1KtG80MJB5FwD8a9dhdwyeZ2jZS9em026S+CSoSmtHBG/8mblud6Ur4g
# DATA GHESZ1/oxJHPKG+KOKXAhQN9CWBCXTnvy6eIKAzV/Bif6WUQOHwAfIcVPQOnNJsbllGMn7k45k4H4wSmdyiTkuDDatfAX00iUa8c
# DATA icdTp+pf5soY48zNLwz4uho0ojFDSnbiv3wYSSI0CVX6OQrYBEotU3fBtRL1cUpOQ4mkA3nqhGIaXJWTQf8x3Pv6eQ4BSiBaHbaG
# DATA ZJboZY9FZXRJEE6Xydb4oKtEMBR5Hp/0VQv6uqlNh63eWcK6F4g6qAmNDtXSIbhMAeAKoi/gIiPhSsECpXorTATninCBkJ9xlI5o
# DATA ENPqNNi9GqOz6qjZxD/Zdx50F5C1IZM57IXWGeNdUculph91g9BeBX7db27fvn/vzneSj+iXltzNg3v3375/5879D1ySHMWYr1Gb
# DATA 2ia9RIS+EkV8STot+SXpO1Dn21Q3fXV7LvGhwwC79eAm+WeFB7HBfNDtn51SRCDWyaF8U+6yp63hh3jxT7d1xcn//PiXKIjoPLXW
# DATA px/2mhbX1AZ72GNwEYb/0PGh9sYnsogVO82abGKuSdnky5TJynRT5AjjrgbF/9GtUZyRPk4zvNbOZSgJwQOfaRG1hv53dA7j5BLo
# DATA bCHKU15rtQkXgzaI3UTCNE3ZI+26LWIhC0Rect4xmEosm0fYauxLRg+F/A3oV4WLryjry39G1zNYbUKO/iG5oIWhoFD4fygKAPzU
# DATA H+vbjThd9HeyfT+ZC4IPcDIQ9qKrq0eX9tIEvw4YkuyGBmfY34/Vqo4DN9voC0ho/hmiytqAw+mNERszE1red7I3mecinBnn8zLY
# DATA QhIZ+gX3GZTcSR31OaqteMBVs4+e3/CwlfEggvXSt8R4vugaW1FE6zAD+CHuYPZLBIBicbLVEg3ojKekKvVHTDL1MSl8NIrb07Bd
# DATA QHt7rhh4nlS7rQBNhF3d/6QK/hqkBNU4f4JjqSTWXxIRy6FziFsOwaEI+cYhRM+QnD6n1L866e+LWthgSrRocYjNN5jCniulFDNP
# DATA LUWTvyLsCY2rVQ7H8n8iSvznCGD8Uy/+AL1gVZVhhQQoFNYGnXxOZOnHMijiDOsZZsfqugP3h/igabdCFehre9iObjr1MCH1sY44
# DATA TwYYY4W2Rub1sLXGakWrFrUjvvH3I7FcFpGrEoGwM8hl1UErzx/3h+3a6AkCmgmMnYqGw6kQgk2FZ7HClzn4A4Bo3Lgvl7mRz094
# DATA RTS7Q7s1uqHaAZPEekTQAwldLG+w0b7sRlQDR9cN0/W1UJHiJVXKQBPX6R032IRWdtxQkTH7uhXKDIB6BnU7kElNYYO/vXlnYwdm
# DATA OBB27XDF4RKxjqDRHc3U7pDJWMuz4R4rplFYJyUOoHdPCScd/WUf6ot4p9fOnsw4c17+tAJc50eJdUk3bAtB02OMPE33ZT4ypmEk
# DATA T0Is0KCDjkVIXTPa1h3Xbjhwp7a1QPYFT5mA0aDwtbjCaGuhfWEW37McYjMZxeGg4oI+8a5MOFXA0J2e0CraKhyxrgiWRu11Nc9P
# DATA EWbzqSO7WaJAYaag3rK7yIVp2fA41Wc51kzCmIPIb9sQOWf0eU4B+Pu+HDa7d8UyUTihMB3/6lIRHGlzzwSD2XlquGP07PYGJ9nh
# DATA 3QKvI+Qgx9msHv+Kjmek+X+MAK7WWZA5zuaiiel0IZBdvYkJGpiXOHwCCZqI0Ao15kl8dqfzDrbiWnB2LgZgSeporvGlVqfs3auv
# DATA rrgny8w9HMZk0fpHtzMvMFHEuKcBEtrprEoFAQTjuMByz0Pv8WUlSo/VOddWt6Mu3ORiiALkdBFlVynD/Yk0WP5Z8Qkn2fgYtVM4
# DATA tAQ/eq7T+3z5IpQZdSvfCmt8c5GMWoztWb20yGI00CkG+LiyZTSl0JcvKqCNMro7+urFl78jzT7dmp5HtXJhZ0EQ4vn49znkUcKl
# DATA ZerXl/hpgiflzkREDzPtT6kRmMpfc8k/mDhUJ89FKOb+Slw4nvMN5pnq228x5wkMnNKG8BUCbyJ2lvhCqG34SuzX2s2o9k6JCRp8
# DATA 4OWPajbDLvIBUBsaOUWk2WIZRvOKuPSChGmlF1LlICYm71p02B6is+gx/l1b52TUW/jGaILUjm00m0oGbzbL4ku4ojd1/upS2h9k
# DATA Qx1mdHjSB71IgwEUAQQZZWFQFvYZFH40bPVyyM+IGH4g41RZ3MZv5N+E8AdplCGQQOdKbQ1RrEaXkSoHrFclxBSBECOCEvx9TDDE
# DATA xNxSTLeRn1RpK3HS1c7RmXjgsCzA8QseMgh68Jw7T10bD451sj7A/uyMqiLTKyQoAa26eKRBlKsioyQYq4TXBDbIqlPvsXbFkj4W
# DATA Q3blMTXRdENDVe6AnKyC19z5+Es9DnrrTMYIIATNWlpQHLvuOlkiqRi1M0SUyqpVHa97o6iADqgsLKBdkKY2Y++Mkpw9Wby4DXsQ
# DATA TW3F4LQVd/YUARIL39PCF79nwqIsOVP7AiDw+ZSahuzgBEGQw+O8AUr1qWNTlDatYxSealejsKTY01UnWrugvN03bC1rpDN6ilSo
# DATA Pqsi/or6sIVWtUaKRN2kxJpTm0Sc2P6fXwfgS1ZPCVXGkl1R+rV9MURbZs5WOAOGqQAzwd2Y+h2DZQafUha5ac0Sp3SXpLAtv3rM
# DATA NjSdKURY9ZyL73xKu22+XroSbdDl5aWZWx8PNbvKOq9gqrPmOutLb2ev7YVmGhK6FL/VacjL0lOey+I/UFqkUIZfNSMHWLhFYvAF
# DATA Tg/4ESF1erHEBuXDSwYrPtOhwWyVwocAGwixcpjjteyphMRnxojlg/piU5vQZYBrDXMEa6AkP9w5lrGV8UiYJVnElmi3hD9H2Uuk
# DATA iVk3dT51KcDS3aWUIqCMSUGeCgRMORxCTUZDudZJPwefLQ3AG19EIcTZRQTnaHJmxjclfzGnV8lHfd2dB21k9OuqJMGaz9FjIWrU
# DATA Q9IKavSR6OMgM37X/PUWpixI2AwqMsBzmA+JC/G+LOiUYgXrd+64CF2OGVFn8cILKeFvyNcDCziGTvBOQm89cbBdYMqovzaXJvc/
# DATA mo/Diel3OmHgnu0oouD4lIGsDRBcmIIMRjdtlG3CUGNchPlmExwcYpnN5uQG7iI6c8d78kxRBEZecCnaXb1+Op045b3DTi89aMLL
# DATA jOIhahapYmp9/uXgQsTOIBpF8FssnTWVtEHf84MyM1uvi3NOrSiivT+hA9OHGbvwiDMlEpRxQaYx9eokrt9cTEZy6GLusC+yiO5d
# DATA USR3zFVjoya/aPKRnMcOwZBr4g/+xJ6Os1PY2Jr0cht2wQ+I1kvleQYVu5sLGi2E9J46REuHFzt4vCu43CvwoskvnBN5yqIWzfH0
# DATA Tvi3fmnToeuC042L8IHI9dznMdrzo2gDS5ZAYheieXB181EePuHmjEcroyOS1rriWYssn7Gf2Zgb91MmxTD9me0I3mbLEQbG985m
# DATA jIAkoLTDMgKn9WlDqySzRuC54ZIrcqc3GI8c9Br0+6lbkydc/sgFtu54G+LLuExJcWmWuU7hvhiJIbJJFZHZNDWRk9oaS81FQXNt
# DATA 2anN8e6dj1z9K8esbVqo1Ar3LXXAybeBRUU3cDEqYgtyv2ZY1QFBcMZEuRpMsRb4vEnPL8RSjMK2Po16dKnSLGlBZLiJslGdUgCI
# DATA e8ZYAy3p9B5y6SaXntbTkIfgD/5yRresVtuXwiqQZwHRkHSRGGledAY5nZnfZ3Nc4099WGvKDzLNTOUN0Vty5PZ+I54ABi5AauA3
# DATA 4u5vIPsbG55oViJa7893WS48Fo1tYSqJ0M5VxUrTdqaReymHEf0gcPdwbkERNYNeQsVV3b9lGItOmFco3qTTxfJFOqDtGXP2QeeA
# DATA /aq7MXOtnLZmLplhnnPoDGY2jUI/NFns6ExRmCY1iZFXRIqhqX3ghFZ2DWYJbJ1TzHybn1k8APV3jXy4enB/KC2JDA5N5K/Npthj
# DATA HNFbDuo0SY9cTNBFytM2xcFABNXMA40MwdCfoSMlptENY+VMR2rsfoA/SoOKzvTnEJv5zHaVQlNdZJ8b4r0JQbtyxWeHqozj64c/
# DATA msQXSyE7cLNPGVYcyx9lVfkWtn8GiZANNDxdNFvG96W5jluTtk4eJVPZG+VYE+NxChaxgEjS4sgL2Yybv75CsKim0V5fvotMbnQh
# DATA 5EMn65ev//1zTii3ig0AWtuCEGRKDDejmjlO4RuvdgZqe7kjMAdpfQLhY26xRCsRjf2rivlR0kCN/eWvrM80Okpy9mxwjHwxPQ9D
# DATA ACpu+MOsm0paD7SenDI0xjyCsjLHqPNBNLmo/gpIq05Zzi33D0vRFjSZHJvgvVuSr8oxjW096QzUDIM1oNYZGKnWaHiA1DqHI4lc
# DATA UDRJiIa64AefBGpuXfV+AdgxfljBtC9hrpeiMBRfuFD74xFpux/BLZtCU6YhWVMNIoSl+CqHXh8XsEF5+Ra1LazuKXxSMhnWBQ+d
# DATA hEvGtnOJzhPNGMjl1gMJWlQyWxpeWFDtNpGUmk0cfrMJRNps8gQ4sWPkE7QgIJtCUCDAbkJMn/o0oUPv8X99+RO1eX9N8RcFDmYz
# DATA oxGwOcVfMCEziDMEeCAglxDAaOcsH2WnG5QMXQ6i9D5QBfa+kryXnfFfAFXOf97f4T8QLeavd+7fu41wUPi0LOMiN1E1g6mfOr3D
# DATA 7rit0fgwn1NeT3qI/oDjT4bZ9wj8huLBMDR03O0m0EDta56+WvLlv9mo0ZefEnQMQ3mY4JWKiybzU4q6FXyZ4ljcpGcvfwqoZxda
# DATA jf/2X//7T/o/xYgOuiBcKE5TG5x9LW0AtsXVtTX8V/3P/3fp6uqq+RufLy8vLa/9t2TpLzEBYwiDUc3/J13/119/HXiNOkDIAK8D
# DATA dDEgVufXI71kB6A/h1k3a+UAVkZx4Mu1ldobK7WFhd0T8LSXBTFVZjI6UUcpgkJyGBdC+XaOIa3ISdYdYLTYCXBYgBtVb/vj45MF
# DATA LGTuXMnura0qYSEfZS3AGkPjN0Sy2z6CYhmenrQeZap3GcR/gK25XVN9y4YYJN9WUscBSBuAl9frGweCQ3mOIvDyk+xwTPgdgH8H
# DATA QjdhkS4AHvasUztgsenurPGcqHNbdjr9CzFlJ4ru8Hv5f8D+v3b1yrK//1eWVv9r//8l/peO84zvIOmNhQW1EfJRcp5sDTv5aetW
# DATA t4M6CfqVTDDsCLd1Kf32AB8uHmKZtHyDv/3e45EsBhLb4+yArDBl08LOrftbmODsPibTRDzmv8tKe5ScLMedU9eo/r7Xdl4H6EYl
# DATA v3PohM5pFkSu8Pu8zh7lxQXgNqSq2YceHo17BLAzzMY5nI6lYf9xmVOx6dTf/cfJX/0V/FPjTHUOooFsCGNTUlXaqrrgs+zJQE3Q
# DATA +gg/7YHY+dFHifPiTczGextuNeVy8H1+qO5NeU3x1WOACFCV0JzqJx995Fxb5vrmcrKsR8VFWYjO3fiyOuXBcTrFNYF4fVbCr5PG
# DATA m9Gq8HdZzfRkYaEFGBiJmXF1k37UgetaiairgglldDpWvQag2Hxt8bt7S9U3WtWj/fPrk6r5e21SXTM/VtWL62+0DvadJ/rv5ZXJ
# DATA NxdroywflaAVmH/IuiImDrKd9I90MtjXSBEI6VdSKEyP9dx9K1ldKQMKsKIMWDeGaN3soW5Dn1N0wKjv2mrTdFqQGe6GxsRUdMN5
# DATA xqdSkiyv/U/h4glufglNW6016OzCjstrgFz3oNf5/lhdjZPHcA7W1fbG8U6SCTe+uJhsZ/lYtY3JDpMWHthVvLZq5LyKdqeB5pBG
# DATA z3S2NcgfAcPpA+LoMHvUP+Rz9CgZdo5PRnnNLJvpsCKz18z+0k/LeoVx8v2pZNe9BHlJcnjS6h1n7RvaoIvSgMnb5MAikEc9DZUS
# DATA BXXVckLtDTuDakELphAR0WH6gBfVRQ+JNmHNKonetXW7aeE/tV7/cQlie5aXkkvJ6tUr6r/Xr67hOQfesLg16slerVajDcRhdc7a
# DATA 7III1e+2k+NhSw2HrrCH/aEa+aAP+U8gFzFgJY6V2KTWAdHBDaZiTa0tiBS6tj4lUW4B9bQODbQi4kc7iwwyWAfpdERLjWNkMSi2
# DATA oPrvuZiHmEdaiYLZ13odot1zmPNJBVfinGdPTN5k4iwzM2t1JNVA4iyd85KpM28Iy1ZHxgvIRF0ILVzf2hRRZp2WWsy7YJk56vb7
# DATA Q2SgRArtdUzZBDjfmCh7GRfTfKi6U8Dh30rOAZeyBZr+OgC5Z5NEEZQqGLSkPw4bmpSTSUW4wAITqqg93eoe99WGPTlVI3l3B3xP
# DATA kIamMNm3+8NNYktRdluxee0l5w0e6g112G11TvMbEqJcdYueAtKvWgXyb7BV2KbOTfdhO/AA9tUA1FY4BJg4VdXipWQ9aXeOjggB
# DATA GW0PiHSrWM6HiuItW4WETbliY7AXNQnXkkuLycSxjnHfFOnSX2iEp7McaAFe8BHA75FvNuQ5IE5A3F9f5akkGnX2i+X/U3eOZP2a
# DATA 80NddTkas2PkvDiCT9mk2woOZ1GPOaNtbZNwJ84435FaqQMoPtYozSpmVWuP1dIoJq0hu1vD40eUo7oBCP96fmheqHaAS1T7Rokh
# DATA 5y5RRmayT5Il4O2PIUVEiWTet2pU1fukRX6rRuLuW7V80IV7XS0FlOrkrbcg6debjeQa7PFAfa6k2MEI8jwDPZaMbIz4Wq3BYBHN
# DATA EzTEfFEL1vxRdXCclmvUm63jcuk86hOqBtEjgMEdJMy6mSd1ENZur++u31zf2Wg+2L5TUTf8J/VkpTKjnl0C7b7b6SrZuK5YT3MJ
# DATA oJY77W7mvVqlV0F9E+BK+eFJdtqikavWS0XdKtfyDNCAt1rDliIpgjTAb9XSqulNMZb2EHia2xJwUEgCpqhdSQMRqBFsWt5nSrzW
# DATA klQ1j3GB23wJ5DY7JymBpwNspvN3JOiAiASiCLG3RI4rDTdEucTPpjFiOU/WYWHnwc2dW9ubW7ub9+81d++/t3Gv+eDB5m23+PrW
# DATA Fjs1VIKkCFOq2954oLqMlVplcQ0kihJJXGofedkcyK5Bbzl8WXyKU6o3IG4zxV1rGU1lEezxl7+DR4ihCP4GBofixwJ5Bo2Pn2E2
# DATA Z4vsEKBUxDXsv/jyl2i/jOMz+phCNYy50nP3pDO6hQ4BybI6lsRIGauPx8qM+JvobIfbqUS3HdrhcLT3KQ3ZuSWBSowaKvqePLmx
# DATA 8BfQ/zTt7v9KVcHT9T/LV66u+frf1ZVr/6X/+Uvpf7dQjrJrrz2CMRMMqFnVvsUbRaA+cW5ZWVvdwDBdIFvMgFNeXdO/QBGk/+7n
# DATA C4jVDn5P3c6BNrGBx4UuMsz0X2AqNX+blB36ySg7HcD9jiocD9WRdEAhj7pWcG+Bw3rBVE0RDAy0QO5n6PmL3tmkwT1qzwMAqvE+
# DATA 7e97N+/cv/Ve2WZABJzPNqU/bEP0Pae9ohyIwkZLiOmICgp46fTeS6YkUAGhUG2nubmzvfFOSWJuOyDcOtMopNCJ5ZSxhtdSunnv
# DATA /fU7m7f5VAGkCheFygOjJfAx3RCIxQx6f76EU6UO8Ew9LZUnUVTwpWvXyrN6ZHvSvAun1c2N5tb25vvruxsOdD0eTTyhNmXQFT9l
# DATA kHEuXHCc3mnl8b9Oxip8wiQSLeykghHuFfgW3TpwKbrmg3AhZiyCznlB5FoLXCm505qMyTeJQHb13d/4AxV215bUPaaQQs7HwCPQ
# DATA v2EQK0tr1zFs9+FDTH8ky0IAZX/YLh2WQR+2Co/4p5LSl1euUeSg/Ko8z3RQZC9KU1iavWhkciwM7uOOwI0AY4pDJxI9mYSe5EM4
# DATA 4Y3SR2CT2Wp4Nkvnly6xI4eOOMXojzCqeBLsXFudzp1+8XQ18dlSnGf9jp6re+vvr2/eWb/pbGMd3EwBs7LVe/RmJxuBAieX7d/z
# DATA IqL92gyQP7IHCdhomoOhwzNmEaX0pJ+jQv5g2GljGH/aA9fKsoPSj22QQtTvrXpKDruQXgJ2NSTK9mda9y+W5SbdW6/+bav6d4A6
# DATA b/9s1qr7in8pQp2kpNi70KRz1HnB5FvyTFIIxK4vIjK7wYg0oJxMouiQpn9I5z8zGbxAIO9v3d9GF2YCYDCOqdILS7Rv/oQsJ9gP
# DATA uY8pOBZjxbmP+hXWpc5TVYU+VS1r0NtQvanhzU2ut6oMgXwwNN2wGSgKpIBzoJ7Bb62b0781lqf+/f1xRpmL4MfRsHWMwocprI5c
# DATA 0ypiWFNr+BIOf8Ubll6F5bgDe62hx2KisJnaptX97u7u1g7XvL3xvz/Y3N64nTqnjtHZDi1ZV3TVitNvbd+/uQFsTIlZpLfQKZ7V
# DATA ZWJ9PDrpD/lOWk/Sm+pCrdgMgrf5178P1t/faK5vbdJJo64X6CweLWVmggFDPwDAUEPBpJjiXuylf1NVt5fHrWE7a8Nf6BKXqv1U
# DATA W1L/bzm9ES+5Newrbr2fmFmF25KntQRSRwEN2qOxtw5wRfGGvg5/3yJwsS5EmldMZsacNKgAV0AXNPyuhv+FctdBq6pu5Fo1xKo1
# DATA VK7nmdGvHWXAOGbMEQM8K/bJAwW4efLmrqd49VVECbroVrdO3aAfpIVDw5ZuuNb/UNuTmH4oPqZ1CB0gvQKoXUHIaywBPMm492He
# DATA 2NuHF8CGqdslGg6+RYuMrv6g3z5TkwmfX27gazZl3egcleDpm2uXMAMN/Kd87kzajUi/dMWqZxPqS20AKUNvjkFhWwP5vITP1WV4
# DATA YqYZXe8a6HFHeam5uHp7qORgqqhcG/VJr4XSnBLm7HSRH+xHH2lNLf5+rdFI+2hZRksdFaqZJfVKmxfis+jUiyEumD3rVqFeTDR2
# DATA f3J+2FV7UBMf0iOMfbJQQuIulRtvGmLWxu4GLRty9sXWoLNIxvBFYwwv31ADL3H/9VPt5gojYNV0OTIAgxNzQzfLBvCw1SJTufhW
# DATA VZ831ofD1lmtk+O/jEaQl9/ShnX+t8b/qm9V519zP4J6yrHuyibVZ1Bub2n/LdKIz93jxfQyhmlmD7Y3b+lAC10Za9cVwymXykZl
# DATA pdbF11cJXRL5ewpoF4Mm/hTAA412Ckp9Tm6dBA//W3oa1Uzh4VBJVBkEJISMKJSHiXRhtgHETZcIrZjuydN9qSnz1VaN5RvAZdB/
# DATA Ca8MqsBBVuIoD3sP4AsMHzqKr1AYdkU7WLFIVHyDCi8Z3Ia8YeCjaYfl1vo7G83Nu/DfUJ7Cq7W++td2M7jYt4Znt3XYTIkARiA9
# DATA rM5kiBSBQ67SFfyo31UM2slooMO36FWZw8K1SgwizmyHWTAjFSgCzqeR86AhxSfSkUbOXyzlqFFjInuJV8JJ/PQqgnuQkARtYZHK
# DATA i+8idP33pWz+U4j+VJDrtrk7Y8mOkLhsBtJ9hNfKDjGBM0T7VRn4HV3Oe4/KhjL3oMp9DfUHxeG/KCp5GDFBVALBWvRzVCE4I1EX
# DATA GrWww5IZiL2tlOfrPKPLV6sEnFmtDtTtA686GQNrSgA86kUx4EfRHOBztaBIYKmdBN5y0bnQfvfGrV464IusuDvmT9/RvmjLAtWv
# DATA 37q1sbPTfFvtWBBvKSsj3tOJ7YCe0KLWYG6UIubDLSqWtU1nrfpe8eOsDTr2R3Cj13NC2scbSX7SGpL3R0IJYhQHOhNZb4H7Cad+
# DATA SpEFN4gFmxszDifFOedc+CgOHFDCd2zzp3UxsjSy71UBHPBkQed6gbpsp4DlYJ6vvKSjy6gbEj0Zv+VxE4SVxr6IVtQfnQAcfkE9
# DATA bsYrvstXEvzIJtWRE1ODmiAbgb7kv2bSqOq5cgA5sBcMjkfwJecpLpWajPPJRJ8gNKC6l7Z0L5XQNHBhOL90SbNijUkg78qcqVKn
# DATA 8jGfgqbh0iVavknksiymziLbyYoJruM8RYcp1XVN0CmMXf2GfyaVJCCbCtOMPSr9e6N6JnvN75uUMm72FlTnpdZD3IXw5gf3dh5s
# DATA gXrA3DVDTRDkSZJAYQYEr+Ig4GHsYEzZU7FA3PpTSRZh8BklQ4KjgaRnGilodVBTqLc/wtXaAxwQXR0tD3RI6pnMoSRa1C/3ICRO
# DATA t2wPK3rudOC1hsd/5pzuW/fvvX1n89ZuZJrl7GLU37k620ag6OgqWqEs2dR8XX8j5r01GrWAewEkRUgZiHKe6nSDbn5iMQ+6Ep4C
# DATA d2T6ZdjPybSgPtExcKAtQc140VPf5qW9S7ZNmORyOdjNZggYOselHYcRhLsh/rDvZDlDhl/CNxXtA8hRlPUFl3sZ4qSEVUyZgreo
# DATA tYAElmivqh1cXWPLAX63l1KkA6Qy8ywKhN9P3oeoNOMPiCfsF8iK1Cdos6I/wL29H1THGVP/Yv7/HCH7lYcBTbf/rqysXVvz7L8r
# DATA a//l//8Xs//unPUO1d27B8ZCCE4hTxvX87g/7Bx3MJltS2aVIRc8C32P8hUKfJjL58lIWHf5CWcl1cbYo8PeqKt/AKSi+kL/NJHT
# DATA X6kNGS78r2Itfm/jO6Cg3Hlws7n14KZi9M3b9++ub95LF9Z3djbfuXd3494uRj6gIAKpYYbpd0tv1cndYy95ONq/XH4r+BxfXGrU
# DATA Ln0zBT5WuwsWvcNuK8+T27gd6aixp45JCqDmhRhirz88BWck5liFtj4+fOU1nFgjW/no6+TN5MryCvlVslMWpOh9mD98+L+99Y2H
# DATA T5aWqg+fLB89fHLtaD9lFhZY8WTXUxpok1XrfDx6ZgTm0cIeQU9CY4SIIS9Uys9pS2DgFDIXwBWlkqytrUbNExcfIHxJIzSV1EgP
# DATA VUo77V4rNedJudaFVK1smnZu5w54AP9ZguqcCGpLHAKLBugjPLbn7T2oBIAmsC2w+l5Ba25aS/WE4fjUI/hXDaxNmcTAJRKyAmI2
# DATA ZPsXGvy8TGCgou52S14uaLVjlp5ob9jLH8Ffat+kAPs0HJX5KjE0PRCOmEHtiEUStrDHdj/VEv+JVr+ryxP9pvzWXO29AtVzPk9t
# DATA q9qrV5f3NRlTcjc9kWi5QurX7/S6dLWrCizL2hItSy3Vlyv4TVdAmyfMGf8iD3y9+rdqsLXm31f3L6tHi/6z8iWadkjhdvGRsgCH
# DATA VEJGEeFwo11qBhQ04shtMuUpNi65WSSlKd8tLToLMAJ4Mk+f1e1o/W24su++m0a231fhBsR7FEBq7vVHbwOajbdVwbuGZ6Iec2A1
# DATA Tg5mLF+rf1Hp4g5GSytrySX6R7ztAdwUrMZymMTYlrq479DKSvRiNt/6YrbF1qjl+wyJIVxOlstys0HxsjvMV6MtXk+oT22Gb3sS
# DATA EWyOLugPyTPF3Q7aV6VmAp6BsX6YzvBW+2BbE+Wt7Y313VkUW9F3jiL6al0uoK+IW1ohsRlS+vNWMVBjoywJMTSHH3KbFX4GY2tu
# DATA /I0arvh972agEr0J33Z6x5v3vS1a0L8HW7fXdzeaNx/sfMfRdOpPzjpZt818j1dbrq32SkJYE3BJyktIjFMdkwxpEu6NTXqGOXAI
# DATA TJ10JQgzbwsV5IMrnvZ793ebd9fvrb9jVEdGXzgl4bdk1zalfMCz7SuHcdsWnDJx+LqLUAzIX5gvPAZ9SauBGFqijAsvtiDZo1Qw
# DATA QcWMp6SljuXkWw1kHfiyDL+WrxaJJ15dLKDD4R0RXOiARkel5cryynXjqOR6XmGzsQZFYzzeoq7za+z89VekF52k/dwuq871VydB
# DATA IHwhxAKE/pssWPA8rGtis71jFykrI3ZWir/INmX1VMY/BIw4MoWxGHR+sVHxUAhMKtKS8qDXiYEUTZ/DW/fvbt3f8dS2Ec4S3u6i
# DATA +e7LUXXfBZu34hAs5x5MFujr8Bhzp8i+pN8LvinBEGc0W0XU8oIjQhL3bZZ44lC5mEHRS3HpZK1HtyCRuUK/IFvp3n6sKcdrluuJ
# DATA 4qj5Le2ZH269MCmEAoLud0Ged1lXhJ5L+O0egY/ve+pefKfV3XiNwCehlYfWVDexr3eEfuAIQpSfXklCqyuvxg+0AGThLZl78mQy
# DATA FWlLoeoD3vZpsxm1Bu7cTu6Bs/nCMnJNnH/UTVslDQZGonEXPWc8pW7ZOcC4kuJWNAwfF9xT9znwKuFbYkNxs+Xy3vK+43yucfb2
# DATA 6nD5A0/F11W519PXBR19f9xH0YAKLslsNW39GAdSwpIVLbKSdr3TNZ9CeSXQ1k0X2FUaohWXWL2SSrYC776V4LWyhDXpayT8kEnD
# DATA 02+k5bkZi3s5lDNH3Vyuq3b3IwoLXQyUUTip6hxEXdo3tPIJIxrxXWO5jJMv5lo6aTFZ6QQkpVlkaD1dsAeWHGnPhEfXvru+IY1q
# DATA Q2iFabjQJCHyvevLkfaoCnZw2D+6sOj8uE7rfJTZ+mpkjwxQgaczbLpTQt514VQfM8BO4efCr8Q1zYYtHSWgfUUFNLRZj7pJ6Hmg
# DATA Mnvqi33rqSQTAznnu/7KV6IuXPBYZ1LUjZE2EfUaLDkfZ6gPZB13jTNClBfidMFpph3yEK1RdRocweSd0ApGQJw4SEFXiznHvDaR
# DATA PGpUBfEDzVE15CXxhYP0tJPn6O/jbKbzFAerRDgetLqoUOiiesQ9O8me6AZ0wlIq32lP9D60dgcOWyFMjwaGADCSFtyE+K6BFyd7
# DATA W7B31PDS7NxVCnY3hxWYK5nNvULIZo0LMArJP2kQ4d4XE0gtBDoXKcxhJcJcnWcjfojXJL0E6CQ1QMiTbb0Gk5i2hb7dC0vvQ3XU
# DATA oT27jvvzS4zvrt97ZyPG2O2O0o1TnykzmPcspD5H3D3ttwFXrm3l/1dmp9NYqZfOkMXZhSLHmCnM8RWlWtFZ/XWUkGZKuhdi0r4o
# DATA PI0Xx/ixvjsWiNTFXS8+KYvHUhv0ByXVvB8qFEjNUW+/sD48KLQcUljeZMPzHZCokuA79inAC2N7fDrIjctb1svBmaiVH3Y6pPiu
# DATA YG763qixorOAz+G2yA0gM4f5P0jTwEEhdpDiHnjNvUmQ9GIEPSEqs/0PGitYxkLq4w7KysYHGJSDtQVrT7veKw5kpqakYQx//PXC
# DATA NEoyfOSVBsT9hn9MGA645PLSqH+CTsVWDdy4oApzIr9GN+awUc3bzN3Z+c6/8evS8xwsJouYVijSg3yR9YPqDhlLK1KFgYGZHJ3j
# DATA 10plOM2djlA9ruaOnv15Kl2ulzJAgIq4sdS/BrAjlPUiJ41QgWONzeV12up1jkAK4Sxf1sNwz+leNHGXTsqED2FjPsGl57RgmEZS
# DATA 6kGi55bnx2uTgXmSmKioLEWmuRqZBAI79rZijrmsNz5FsNOSJho7dfteFrIRukALxUeoXbcNlOyhW443FBFZBfnETIC4skBHYtzx
# DATA DXoRWUQ0WjCfBW3EKasUpwkGP+faA43CwvTa7WTO/pKXSmeec/WW2ojRyrMN/BPiAIM11NQxBDf0XMnNXOdFl4pQmQTnqhfJCt7M
# DATA Tz/o0ZY77pGqf+HiB3tsbudeHGtcFUzVXAMuOfeF/3+gpjv+f6edY8b3+0pdAKf7/60ur1674uO/LK9c+S//v7/E/77x2uI4Hy4e
# DATA dHqLEDQxOBud9HurECV2fzCqKjbB+WwhdLTV+3/be/fmRq7rXjR/81O0RtZpYAYAH/OQDBmROSQ0YjxDMiRHsgIiKBBokrBAAEED
# DATA M0NTvGVJyY1Tdtl1UvePW6cqSeXeU+fvsSxZI8mSvwL5jc5ej/3s3Y0mh1KcHMLWEOjHfq699trr8VsaLjOBS2pBRwIWp+MVyO50
# DATA 7fEB+tvNKa/A0TF544EmA1au9MSTvymQ9+dwGnxpN8AEfAxkdZBIMuDlN9sv0PQinLt08i4vFE03oiEVO5qO8SdO12/vCbaXREJY
# DATA YQBkrUp7iE9aMV+m1ZYKUlbjCgUsyVOhTGVTAa9sMZEt8SoBLUjAMribuxjjVX0WnvGqDJXQryZsyaYOmuP7jS7WIOjfAiM5bI8R
# DATA j2RJ4ZHgFROSRFyAPVGnbJNHWtll+4Sbbg9Q6A1mliArQRB3x7Xtzsaj4LqL6ZVLg1POSaYTKVmdGE6D7RYle+iVTZgNQOIXDaY0
# DATA YdP1jFGRdp+OoUyrGWo1blJNJTrjztb4b8kXc6eM8zVWx2Ew1WOxMmuwCs0TTFHi5Mhwmna/J8SkWC80N+gs5ohKDLy8NFgKXVax
# DATA tDKc4qWWs9TCYhIm1FVL/1FKyCSjHfRZ52ZB9oYRQ6jz0tgJsVDOE6vr2wCyYjySxMPJwmIpze7ZO+wUy5kXNZTsBfgDvdVUp3+p
# DATA Wqa0dOS0bjlFW6eaq3BBTgU9OXFAT06/X9CTHI6EdK2gm16ynZWZqEraVRpMgnfu3HY6XNN+1zhUbywU060nKqtTCreg+aOcf5Mh
# DATA ZWku4L8GSYHC7IkYAWDU9motcRh3Nm5OyXsfa6GWc7hDzSYke4n4Aj6RKBXrlEETKZZqbRziiItacGLVJxqH0Wm0rjnYTYbZcvCB
# DATA qPHtrY31nVZ9fVVeYxPvE2wnpLg/dVs04CoTbVI2MhDpWkaUINofLs8G55ygwzji8b4ERwW0eSGZYVB+wWonVfNqsIosQ2Kixez7
# DATA 1e6Mh3EcYIYCFeytQtgmQwQ876BvJeax5MJ+BjD8cEu+wrG2hEEgrlMQzF4Egi/5cnYJH719tNc7mA6nMcflchRtzJ7M8JbUUJqD
# DATA AQHyeAOfN67VmB4p4N1/OGZI/oIRi18wyrnwnKV9sH1ITQ1yYnA3Vo4zlpsq2Ux0ozzz5rOyqMBjveAlLavRzVhY+35UAtv1WvWC
# DATA eajbE+Y+/pjQhPpbrzIxXQr5SlUCrAtAs56kY3d5WbdamFYf2bNUwqnHCU4ZG6yyRjZpwvtvQRoAy+9erJZpf6KVgHFEwIqimdpI
# DATA rdHryIzGtZjJBgEXNIdgs4bZGC2p88cIpq2KGj4doMEPi6yM+aEqudQsNCkn5mFnXOkN5/vDCfhRz+tw4QQcjOXkYgwCkTLUNWNm
# DATA x5EQQHp8jrIbNU+NKi8qz5+q3RfUpKnXlYiQbKQV8py8fTqb+qDw/Psnuo3pH66eWU/xTLqfREfgoOY7wzoR5IUE+IDEI5DnRnVB
# DATA Bc5TIDnUkTQOyzswkVADDy8QsOtmCKrTbhc3RWeVAfFLtSqUZnk8sDcGPYXRzLW+4D/dNlZclT3KaH5ReYETVAgEGwuxG3KCojRS
# DATA M3A3xE93TYpLhcZN46UmGcJqFDveaY8gi1hrOJ2MpvLihHCnaotvLCimyf2kboEiVA+QkYaVY/xJ/LXOFFC1YWsDGpY5mIJwhKdI
# DATA xsiEr1OUfxkIJZ4M6SfCoUgwFIR4OQW7C0OnGN6mlHgGfb+w1ZTJEuOdDCCeqB0TcH/BTngUQn63aecwME4MkDzz/BdnnwJOUnD2
# DATA 7fnH5x9hxk1I0Pnp+SeQPzM4+1Rm3wwdqHlwof9gIFhFsN9vY48ZwekjzHrMUge/LKGfEJjpM6z2D2cvAL6JanGSdibrgkwh4H4z
# DATA BNiTQS/qYoUGPFRw9oV4/0+YCvSfAMQ8WcZKe8AQowBiJGUcbmi3HR2heSzkCwhnZeJPfe4rk3lEm12dDFUPvv8Vpon+BSYp/RjQ
# DATA rsTI+HOjihuegS46M6uoEe2yQIyUoZDonwwZRAGCLOmWOg73BpKI5CUgNIbjMsG35AC8SGvqbwKTdM6eh24+VXmgSGbkLeyHZ/+D
# DATA smWL4fjs7LmsrXCiltxpkcnlC0T4gob9ErNqPwdg/BK16rPgJLF8T6twEfp/WgnMlN0MaC+o+leiQHgZkMEgOez5x7Yzrl5cgllo
# DATA LoVOIsBwCoTRgyoW0zUrEQuShJRxnLV8QSFg6E1q8LA8/Vx70Dm0T4w82jC7BRje55hhF7KQ/342OloKoVsqtIbrLzOymiTjnm3u
# DATA SHowDFrDsbADSIpNcxTUo1KHJkMb4UahaJnqEuo1u/v/r5Ui+EvFgV5qIJg6FKRVKZDdYTQrWvdlVuF49Z7OruiwEqMQTTSkQNd6
# DATA WLHdQUZzHA4EepLDQRCXY3RlbYTlfX4T7hWbTYkVwtYLilNqkTWQobFQWciXyMDbIi9ElTGcc5369mdRWT+KRjVC5oavGsXKXCTa
# DATA 8ODLsgCRdPrXXCpQtW49LySStThMySz8kbTg6XilZIgWrLDEYkXpiZ9VM6afVJeqlsTn0nhm8BSmTqklmUtxLi3IxpaWiGAYAi28
# DATA SSQphY9yeTAso2pghOkK1DWACEM+hPlc6fI+uCbinsUeIjDDIHa5xgpHjJtzfPMs12wn9AbPOqlr9p/FSv0dL07aJO3V6klokkdg
# DATA mTMx8ZGLajIvVijXAeymNhr+LIh5yysWLHaVrqB4+MJebUVXZe4BUOOvTevRRoirkTzp4Jt1F139wr1prw/Cj3b3029fEA7M1uC5
# DATA gGCzIdp0xaSllnU6BfctpT2U3BtW1LFOqrDLkG1MlO85BZ7OWe5bOJEGjyomPbcQ3hJ009JsipkHpeW0Mp10cMr34UohfO39145e
# DATA 6+689s5rj17b/hvybfN6fTWqb7Ci6QKuWYj4EEiPMHDIoihUXGs0juxSQaNHAoYRxOodk1JgQetX5SKEqGQzmLMaKFI7nUt6hGDj
# DATA SqoFxbksRzJqN5G+dCbL96Y0V9jv0i/md1JrY42UumqMll2HkTzPXHxP23FrTPCcokCtApO4nkauBHUwb2GogsNk6RRXLrfpgFYu
# DATA /920h+lz1XhLZukGNZnlasanG+Bh7BZipj45miUZzNnUqNj9tRBGU2FLOSCDrRODJwQipn3KjSQSuv3Kjb1bMlIeGLiwUshNrFI2
# DATA 95v4lqw1aFUd52WzMSbkbBIr02yOg5aZ4heZQjC2G5UuNs164sGH9ZlAHIdVWaqriPEy8Ia3xKYZS9AVwz3qtzuCiQFgUviDHzje
# DATA frn6ntI0M/+VCY7sGXPSpSpsZJ5XQ0FTTVf1aEGD7DQ089WZbq3GWDl8RRXiwTBJLLUZknxClZUip3uUeFoM10lCmzPlNslf5NAk
# DATA xgF60Ju0uNGSgxtTS0OUlNyLvpk14QOdcUPDhnjqiVdMLdlCOTajmDjkqYJeDbYnw9EIUdIOJBJtTJcqwXIgmRcm0urFos2cXRYt
# DATA S+IsHiBorXSnEiP4DE3Aq/cribmlRiuNG8q93UhycvFDylAeGOKbgjLKXQogNpkq6lkb9Dp63MABLrkJmMvdeD3pd9pCXQ0E/RTu
# DATA LRT9AdueXUl17ZL7klXFlW5F7pZHI3aSDL86jNp9jN7O3qXewcfMK/DINPa7M+fb8ciQyA0AdS3xrZCuHLv2hLTy08w36LBNJh/A
# DATA i0vfNhIbhhawsQzkqrOdevnw9C9KswrHINatIrg+KDm+AeUeab++5TPWF6jay5VPcobKJPTbKvfE0v3AN01y7mtibQ7kqGNAXub8
# DATA yZknFXtXnNtIWS74UDdt0pxB+veZx0mdm+D8l6BrDEzN6NlX558EZ7+HMyde4lwE3hFABUhhKQ/aukd19TFqjb8++xa0laA4/iOo
# DATA jL9Fdfln3IHfXmhmUjQTOdi3fw9u9dvHkMGDlDNXr1NhznHzpjxb6C36bQ5c8XXp1BZqkqKDqfXC75ZfTkqcgCyCoWjVtkubbP4t
# DATA VaPy2kE7znHjP3DHIm9/UhTC0bKgILfGMWYOks7KleXxwRTY2SbeKUgjp+h7rdUS20arVTTeBBNjq82vFEKl5SeYf1CH1IBM4s6Q
# DATA EwHEQlyRFjPUV0o5grSeUb9LWk4K2yLxic2y8IusfmRjY80XYd2gOU7a2ZHFhirAqQxHFPgpc8Kg5RnFJrTPYQKW6bhvavy83Suj
# DATA 4gBbmTEI5TKGzUD03/EoqqmEYWhQrMl38A+8FetTJfyqGMZJwUnV2KXJzPQODkvJdI+wOAA+RE5fYjd3pDu8aVi/bb8JpGh5jPK3
# DATA kefUkMNp6l0+hK/SdFmyFF7HMVMBkmwsWAD/W+P2j9A1l4t3vUcSG6droKON8hs0UAm2fyE+61VWU4c0t1EPpmqqQTKi1jd0t5pZ
# DATA U8vJF02eZu02Uu1vPkxF04EOv/NJDr9bBgC8os4S+EuZApSSX1NPS6wSMO+LSWuh3aPVQgpotYCptFqhx/WU2E2ql6TKzPGT6Hh2
# DATA Xg4wI0QO+usY3IzCs3/Drfxz2r1zGoQsKyTYld8MPCZTVjmXyDDKOYowrTbs6N+e/xYqgcLIoAqb/JdQOtRfCQQlPufWQGIkrPpT
# DATA fPcjtOShDCdkAhTpSoF47SNKtAS68n80coZjy14A7aItC+sEBFo4bdYgPIOcBgxSPKaUSIXF/xoBXFcZ/4UH1SuHf8+O/1pcuLt4
# DATA 183/vbS09Pp1/Nd/bPzXloZ5x0Qd0ZgQOEi7n4j/it8Um5Nglnu9CaTikk4OLO3F+WLAkqjxMntii/0T/Ejxl48Iw+yLf/bxYRcy
# DATA I2Mb/XGdGotf67ZUYreS4bxnSk0lywue5eUeAFb0JsdkwK1akM92jHsh3F0IKz8bggM9RE/DQeYD6dNOHu2mWjE0HIqk3bVY1MhG
# DATA Vpx8o7p0p6lwpTvDMSCoahggDELXHq2U1s2AQ1D4qglrUxxK8ZNeygQgNTPCMK7BVv3B2vbO1vuhje9kIjtRuQf94V4hvCmxXS3P
# DATA ZOkR4qn4IpUbHgOWoGYHj8v6INkkanU8E5wnbe4DqH9lY2s1mZAZSsqEolVzlnTEJHd5z9QZ0Lhzqh9wSbvSSCd7dd0zoF5R1ogI
# DATA SWLumjSzScowWdFs0N1ET70ZxckV+Gn7SVT22kMJrgMeBKB9XmLeBj4W7AnyBDXRzg3Lvz0gvC44ypzm6aMW2F+qo9lHAc4NMej9
# DATA HUJIGVivSMEQCACFGZI+PmrmLbIJl+wUFoolveKHsTRpemdjA+Ar30ei3rbdoqgMGbfLx1Ebgwy30Ha3jD7m2sV6uB+QDynp/Y/Q
# DATA NsDcW4ahiANf9KzdkRQrk9YRG3YAwbMWgiL6luNchuzIvO7jbRxmeGrUnb5KbLBQ42kPdejqZ0JYpzXHOkxJ3sBKe1hLRvHWikpU
# DATA a7oUlIwFFxZPE/wLX/ZGZxhK/143NqwXllEhxYIh4x+KdoDCQFByTKk37slwZk8e+3Z5H4KGTxaXSvfunIZ+x0QoKS8LX9lY31le
# DATA W69vAWZnfX1nw95IFCFfxIhyExpALvxieEhPpw/4YjyGTwnbTU/AfArHw2DQ3nA+80GfflzFisyo4iIhJafJqFiUN5BZWVzLiLdI
# DATA sXLo3fECwTKesBjw0qcBNVQoMo7AIFStjzKmIleMjxceyCiyArntBDEk45IaqrimGcPpGA48ChGpBynmAHo2x51blNyPyLVMBYyH
# DATA PjQ5bx/ZiTHF43nOB2eDHibsBQB/WMyPT73AgnrRelT+fsuPmTLFiU324Fgnc6hko/Fwajyx2agsNN5eSjTSBhkcbmI93NWUaEWv
# DATA kzWNVEo/EqlEUw2Yia1NQTpgnh0AMomzup4qXqOM6wCXOXUP44rMhRoOTCVwEoIQ87Kw5N2eFIpZWIl5U6YUfDlTzFhTGhnyvYfL
# DATA iecXFxYWisVs+MTsAdp4T2wh/lzJPu/fHLmJizlB3onZNWw5sGm5GnKYrhAI0CHs1JUyqIi5mcmSc6lnfTLM3NzD+oPlFZItKc35
# DATA 9ne8/+XdAiWGAts7MFAXxVQLSIG7kpJdTmd2zbFbJUdCAgRPRyM8LM9oRFpLaSmkttAGrJ3Z0ouGmxYVFsVBZChrWuNIiH1wVpCu
# DATA EVXpjiidJrI98IpJ6V7jBSj/sBkQBemB/47vmLLxYrQXmJNxz8yqS7t2GHAIGZnqckQ4KwVWyzTmEWa0lCg4vFnDy5hhGIanTlpa
# DATA tBwIPC4qU05BWoPp6CAnlarYDnUqJhPleB5QW1oeVZS7Xb3sAeU7Ppxc5mBy1YcSNxR+X/vrWMK8sVDIZ8306VnrGhhWacBPniES
# DATA ReXAGLDJWf96xWmFH55HywJJB51ZzVNrgGrudU08Ln23mC9S3cvj8/meXSIi3eSgjmISNwt7fabI+DDGzqLM05RZJ47EaeMCJ438
# DATA pwzLz7uRzEdzwdNH8uQBY2r8dPgZ5RWg04QfcPsyRwnDO1xpGceFmYcL59yZ42jxkseKSx0p8h4nch4lru4YkXk4uIIzxsXPFyl+
# DATA f5o85nKeRPKfQjwoISaShD5yYP4LVzetHbnETcFK0wR38H2LuvGKEsdQlTlDrjy9WgiLkhpe2WSNakHyWeSKZCrWNhlSS4Krbr4p
# DATA rWnNVC65z8EZYflE+kNh/tEs8QKp6dHag63lnbWN9db2xuOtlXpoBdpK7yQOPxoRxI1m6mJu9fN0yZ0vk9uPIM0GwUJZRkvc3aBw
# DATA rUfnJ22zIF9MUPortRxcO2UAcDmp9G+P1rYfLe+svJO0IIJunesXfBmJmzYY6XJFs0OIsPln371QMqYe6qglIFmgBnlORFc7tr7I
# DATA ulEH2tKmGQvrKJnRjV4yU6OnCEJLKAXhLOURWulUu2rT04xZJ+VlrHMYuH2pJmQcxwKVXebM1QCJ28iIXN+qr4bpuKV5Dk0uEk6e
# DATA Uduub727plbhqyhQxIHY/9HsVSZkKGn5ot08hjg4MQTB3nj4NEbl9Wg6iStzCcmm4YlcuulbOM1EOkmfhnV2ZupLmPBdgSBlr5Ja
# DATA GHFB5sxjgOaWkMmBCGhJJJFW00A8jIOm7klOZFudca/B6wlbyoKV/E2QLeYC4FwBc0lJJQ1XxBjkmpMz1nWtB9A8+tE0twduK6Z1
# DATA zqLI5Uf31x483ni8TVOys7z1oL4TXixHoNF3nShwQQbCJ3iXk2sLBQcqIsQQvaonRE95AmgrEl/Cs9+p8pGZgiAsRAGubzA92lPq
# DATA DLRYIx8JGBiNMdig9jcVrIhEBB9FY8BRiBFTCBHHcFFiFBtojJTZGjyOMNu2EsmxBVx3bq3EfxJlhGUJvApthLGsEnZFozJm8rkC
# DATA wmCETFC2ipBVJaD2pDMynoJZ24N8mYMDDdu7KaZPnL9xbcHkQov4IWgUf40ZOtgyzInKSvoB8P7Sjc4Ap4QaTQhQzi7SlICfvf39
# DATA CNUza5u69CMIuASwzqCN7awE67hDCHEO6Lg9MNwVIUdoBHCFXibhyJDO+tbal8TynomKZ2gg0iuYpT6QAql1umAuwnukI3QYN9HD
# DATA s6aeTIoO+jGzhcarqTyMCzhRPo+sE1AOj87i06UmQp0w6V0y8CztmD8TkErpAGZrPU6vRoB+NdgRfFJNCCwwcvKRfFVOH+xXTyJk
# DATA veP4sDcCxNoBwR3Jg1aX8ScTliXfbmGOqnfP0A/4do6cWF9J44EnwzvEUbQhnrc1GSK1GKSQ00ygF8UlkEbnUnA8le2HjT0V1/qj
# DATA kr/7U9KnJbSvkZ+WcWU4dmyVqi2vXNC+5BblyNkaETwdZDTFs7BYzOJ1XkGUGaak7iJkF76Edx1RngdyfxYwPl+0YXaSmc3MrBJE
# DATA wXTZjA6lSwX6Q9lRqVVmrmQ7JimPPzFA9iCfhrxR5O1r+ia+hLineyHFPOkIZ7jumnuUlESSc5kVZu+e41z0FwaapFoylm1OK8hL
# DATA mdq40ktE+RPIDFvA6ShlOnW6liHpYZ7cXJOHnsQhPZGmVEqzcD2xhJJh5uRXa7i+GoeulDbQK76KtRgmnSNKaJL1+PLO2vKll6jh
# DATA bJYwbmgoBotYbZQYLseLPWNIuImXULVmOHmmIytgal39IF8GDxGZ+djuPe853hbN3nlm+pPk8iLRvSypBoXTQftJu9dv7xHISpim
# DATA j76S42S6mprahckTqYEhB2eLS3vDYd/0T1dHkozyKHq5Sv1sVMUBr+n4r2Opupn6Vlax2v8nlexPPSCp6hTd7h4zJIwCWV6SmCYA
# DATA 1sA5d3GLOBoKfjcc9DqYlZufJ8iuQwC0TDz0I1WED0TLv1wuvFRsP3/7dOh49m9FaODV95MLpqiljbF+GgjJRq5IvJ+xMqE0B63E
# DATA C42f0iWrnGQ77HWf0QwbuSOLHWssUAmFkaleXV59X/kI8a5qKbBVOLnWWesIcy3cIc6BCa8dGZckN+sPxXE6v756Y7NO1hBbbZ1P
# DATA z67RHqwWy9amtIgClrMkE0B9sIUTRyJp2hViED7VJ5EhsFIsQGz2KN4sLiwoxInOsD8ce4o17cQGyWW1VbWCwSoUuoWnjXLCpM6n
# DATA mBS1kqP5So1n3BS0JFeSVKWCLsxd2lD1TcSJhTR9oMGTs6vATdFoO4FQFEBX7E3Ec6wOBCgqMCFGI9D4YOZSqeybJR/82WLA2tCv
# DATA GsPUh+pqGlU8Ry758Ew7C5s5QFuwvbb+QMK3ouZe6ftMUmR11wbGMYLlqtvug5GIxU8wDSKiJM4Th7XElUBqdSeH7YmhV4Cp5xIx
# DATA ZhSogFQSB6AKQz3D5OmwLAlCZ3SUtpa2TIaDJFFhXMtu9xihmlN1BXBWWpGPkagiWtUiiLMagGCKe6GUV2kGrC5RKJs6lNvBhYYI
# DATA QNtNpDLcx8jPTxKWba7RdpVB9ybZSk84oXVPqwJo2Thik3mkFuuJFlrNPYSKo2Fwsjug1YzZeXlMEufJ6u2FxYXdwamZdfxoKA6l
# DATA lFyJOtvgbjWpKU8E+R9ZY4cLEhT3nKDI9JUtYbY+duWlAgC5hXdE0LGGqQmI+HkGocE3CBSQB8wuFcmdy52PJp15fG5eEwip6IAc
# DATA qItFM0WMohr9HVxXqFv2FGr4YwwmFryrJtMAQ+VyXjS7VSXKKb8SItOUwCtdCuf8gEa+ATtGW6eUk4xB1kd+y0RmEZQQtyjd+WnR
# DATA yZLFb1qHGcyN1D6S3lAm4/Jk707hYO8sb7dW65v19dX6+o7kZ1KbkwMyOi1DPeWmN6IGy360Y3+W+gtgFauz6gVgiF244aaOUsXp
# DATA 0lNVNbS/dd5GIUfYtN1ndCzazgEbUnDvoThzigPcm+yxJHfJQIyQ6a/+qp3BI2AJIjiCTGWkXInhGCAYeXsQGIOI+7BWGis+Aa1u
# DATA 4glwXzlNNYw8ROY8wKhDMc3UYqRAA6WEg2F4cYRlDeuT/Vr+52fDMae+aQMy25BrtO+mhuTmUwNeIraXHP7b/RY1wI3INZpVJAuO
# DATA +q08FJ08SqpEFWifEuKrw3uzitPn1ROgiqoZm8vrTAflwhOnRd/6OWV/MEAN7Vqw1v/xELepJJIb8lazY8wl6ECdFAz0Ij+ol4OL
# DATA m7I6MkhZ4uZi0tBQZfCOWuyo5SL3qXlQsRrk+dVtT6IEEXqb4/MnM/muBjzkUhPGuMSke7XYyeHn8/HNxFZ4wXIofRUeHzBkPFkg
# DATA 79w5KN5Mt+ah/mIuw+NW/dGGOLujVmFlY/3tta1HdQd8w17cVcd1nNa7vUfbbzhK0H2/HOTzDsdslQmkjKa1lJX8Km2bnOYyE4LC
# DATA bZF6GcVvaQiXVzl35kGU0kYyruesymicZg3FdABQ43nJcoqZiVWc4Uv4M6csDW+srMoaawktABrpnKdCIReP2+pCMTWulkv0kFKy
# DATA 7ZC9FmQJJGyTwo3bYBBKCrlN76iD3iOLmJMbud6q2Os0DSvV2CNLBlcygSsILEUhaKKWW+4DUl/M6n0PrioE7RAD9XPzWXir3rVs
# DATA spCLDMWM9e3KFxeoxRpHpxwXIDhFNPFUYTw1HdBBOxG7QYcZG72AA4kSBi9vJFVmL7mnnG8CrQ6OjTrd58ofiTFTsXVxaNzMkAwT
# DATA NjcbMhdG0oXJNUMJNNUriwjoErs5nU7l1m9wymoi7ZdijFX5tg2NlAbGoSXinNK47TXlyuWKRF8SAcz0+U+K6kW7HlY0mXjy0utd
# DATA FmPEAfgQdhTklfWMqbTQ8rrpGkrZosyo47S5LDGn1grlzXYcs+OoJAgGC8QDT0f8hpEWv1Gfg3iCHWkciMU06GzaSp2c4Z+ciKlN
# DATA eOTk8ssoXnRiXddsmW2Lba5WcEe+VSHjvwPTlVk0G6K/QzcUhBzHBk80nVhbDN+xxgGuUUQYxF/FvZ9HwV8G9+7evX3vIt7o9fV3
# DATA DVlIO6WCJ0cPFNH9wjj8W08YeK1ghAaUm7d2K9m/iz+gjCZZ+jqIJak8SiAmKYfNmuWwaU6T46Bpb16UMY3oWuYDW3m8vdPafnx/
# DATA e2VrbRNDhLbqj7fr3DdQh1DRgnHsDpRF7+XCYcju6YTAmPHsHJdkyez240UtFctLyfTO/2nNNDlUizSN/lx0XrtKlo2dISY0kKZ5
# DATA gMkcaGt1oqXCMNG7AeNFGcNFBxIdasfevq7PHwW/vlwUdb5TZkqAXMrYJBE5uDEN2ZBmgxvQdCAo7ZVghUHlRNKY0RNxRl6vr/BC
# DATA /uvHa1vuaTmtDQnnA5iabh6wDlvff+GshfSaN2dhpsCnJb+bJ+KoVVVtxoOXJ5GWfWJMQQ/x5nA5Pc3IqZY6qZDMOcfCSTiPycES
# DATA Akc0nrSY17aYscbJyGRiF6WXSDboWnPSBz5hHnCZzWny5eSW0GACahq5eJSHgOtMJsfjMQ3Eu1QaEr0HGz6ZtNrzHi+W1Y331sXC
# DATA X6237j/cWPlJfVWMltjpQFjHUsF/HkzH+GPOpXNfbk99Py27ZwrFJOlCp9WTm7v7nufRzBR+tA3qh3kjKKZniLuQJyBKY+ZqpgEq
# DATA ltyuqGYaKeZ4g71MzsC00n2ZI+lky51C+2m+RFN57Hl/Rja87NWdYxF/F1aty1upLmwPy7JqfUdZCV+FvZgynsaRmEXxpX/8Jh76
# DATA jHAiGQ0TRxCfTXeH/T7UF5BDQWXuP73Nx2fRujpb4tVbBy9pnbwaW6K1/V+57Su59d68WTgJXVOYRMqetTshy0wKNfrIBc4Zsyxq
# DATA +bNVXt72dgm7Qqal7DvP4+V1ipyVeNJ0iryY/eridrGXMdfkNloks+plqN+TIRVJA4JlL7PvZRnguHBlWMNy8r+eZiy80ICnmBgN
# DATA OPmXMJ5dzowkMwVyLU7G5cy8e1dhH7psTr5r21KGben7TliYyujMfIVEV9OxrWF0BH0d+5eC4klPpeL3cPiF9A5xtZQFt7qijj80
# DATA 3M59toPkiQTBIJSOlFxia+SUMnx2XAslsEk4G7kkJ1wJ41L4MCnmrurMmGvoOSTSMmTYMDI5oo6BEdvjUGkPOofD8WwnztW1rfoK
# DATA IFigD0n90ebO+zqOsifhAS5gy7CsMkqqk5ASRmeEyI8AcUUDlBXreYk2o60EnHZVjIwiHeWDmy8UZmvjp0ahRJJGeLuMVfYHDttt
# DATA qWmvdtlTt7y0jm48Wl5LqCrRbp0fwZU06b3+hM5JfYidrokCKownLQ+ePIto1ZAzKuN80aJmTBEDjyZPYeRnjs3px1fdisyZk+gL
# DATA Yub+SlBHq/7Tte2d7TCxFEl1w6wmXfVC7M/Su/T2re4nqdz0+F3WMTXjiHli0B53DntPIj7ZclnodhsMB53oTZmA3lCnvRpMBwic
# DATA EOkae5A1pj3gOIwIjCmUOGZvDMteO/lyfWkqGdWwC7pYG0Xn0tEk2EI2SIJzBdieCR3hKeayyFouUgXuE3LQ5uURfmo5g+nns7te
# DATA Ijiu1vADYyT0y51D8WIB3ytmYIBbqdzEI7x1aP29R1FfO5xMRtV5DfRevb1AoW6+h2Ga5TKojDVMsE+HlLRQl8x2W4A0J3b8rhGd
# DATA WAXPKkHzcRn8MkcRBWcKMRXVJ9WgYbmDqKqKjuI9HCEukHh+P1xcer2yIP63WD2Bq6cYIuNq6onpwBsnDlgEiVvl8bCf5l7iljQ8
# DATA OKDA5pOwO+5hOmIyUpalDmg4kvrDk/Co/awMpnd4aHHhiHSQz8rc3/B2eOpWQDGnncOo8wGWMBFjB10NVx6tonQpqA55Kv67HwGS
# DATA wg2edz0YMArzaGwVsvI8lXmjWBHcZ1AY1/5ShptjStRxZfjBWwvVxWKx0kFghkLReULcYuQEUaCQaKDpd5HJc2CzviB4G3ApcWFx
# DATA iYJRx5PWKBr3huBJFy4txOHpadrmCiPekJMljnEzgT3gaEdfbQv1iQxyTzgR0bQk55mi43XTeDtw28aXZbAEQzCo1NmW2oTsz9Yb
# DATA J+oN0YpT9RY0CbLnwGRpf0PuAhegm+bKFmnKWmsh6bgqKWZfLu6smOigYWCXkWcWE6CL1aXK4mLlh0JEGfUGUZiDKSiDJ4zOg43V
# DATA +v3HD+DhIzF8PTi3TTqj2kKIoyj5QfjGQvUNZHh37tyuiv+Mr/PT7gipWEbE+fiNHib0Cav6ItOq46GSKcsQBludh3/1NRqZ6jzr
# DATA gS3vdRoz2QQaKV2SJAuzHLx2OosnkzBVlsKUOCy46v3vxv3O4V62f3EVwVQKSUpxTNhuFEByXjzdK1qQFfTl9CVgelI9Ak2NWqYy
# DATA NFXvn0OD2p2tUZCHM1u36VVE5baJnbqRTYQsakPKMdozJi+v8k4/jhFUSCb1rSyPD6awWjfxTkFC34HCoNUSs9dqFY03K4K+W21+
# DATA pRCqCHegWUJdrjVCpU8vaxhoAmlB9/6QoHwmfOhhTYa2v0zHkeLL5em4z3f4NFAGYHLcwUCsUnu38qfEo4qgF4aPwJNkmYNWkXlN
# DATA 46gMfEf/opJINnIxD+RW6MNsaGaMTLkM5Cuehijc2iaqwKQDjCFdmk72tgNRiBI9IgemJty1hsgeD91j2dfekZ2GlIp6hmWyVYU6
# DATA RwYUE+zB30EQQ7XrsbgTo0kfn8U/8HSsEafgV8UGU/BSiosygV5r3enRKC54AcaxXNJw4FcDzxx/m3wyGsSCvFrtuNPrMcQ0y/L9
# DATA rBZGoaX4RaM7PkxKNjED6Aqmr5NjLgZPX4GXkzyXmkasWuC0oGRru8AXEzVXbnuKai7Uq44FTw+9BIqfNcR8XsDvykJHL6U6TXo6
# DATA NWMucFlnUIcEAFOtvcyEuzwjoz4XvNkdJUPfRuPNypFLtMpgWxkNMvCC3bbAxctXrDmkCWDi90DPOQr8yyDMzHZI7u72XuquL1ar
# DATA sWhQCes2xfBlVqosYyBB4xHiedVD/yykwyOhrpxwDgy1eHZ35aZoZE5mhX9iYtFps5t3IWZXqzfgqiP6gukiu+qLM6JZTbF2/ASI
# DATA vnKGTmlWMX2dkHslpbaHmDbLj9K72RZPL7F29PacBE5K2CWSvVDDKU0UjYVmdoWGCJB2tjTIXfrNX8VsafHL7apGNUqbJ1myaSmX
# DATA CFvZJKcxt4SoKxrWQrNRq4VNarVgHbZa3CKY47h3MJgisGIBvrb7le21Bzv1rUelQP9+5/GmmWiertOfAhVQCjgVy82WOIkda11L
# DATA 0v+FZO+5Szt/kriwfRwLWq1DLdqVEzQswyfRaBzt955l+H/aUL1Wml4FapgrMaaneeIoHGNGdBftOV2qES06++fg7E/nvzj7/OwP
# DATA Z9+If78Mzj86/1hceC5+vjj/v88+D+D6+cfisbNvzz47++rs6/PfnP+jeBTu/zY4+wruPMeXvz57UQnO/n/xzHNR3Ivzj+Ht52ef
# DATA QfnnH1nPBfB/qPjF2adnz8WT35z/Cir/e/HIl2dfB8uba2Vx9VtRFtT0/E1o1yfn/wQFieufiu+/Eb+eixY4DX6ODRbln31x9kd8
# DATA GQuouKds0uEur6zUt7dbby+vPeQB+TdR1reiUZ+Lv19Babn6zZX+CV/+UjxPlQZmcee/xhF5Z2dnc7usx6UUiMe/xV58Ior8hr//
# DATA Wlyn1z4SFf7GP3rPYfQCc6Cc4Tj/lezAn8TPj8RTMEX/IgaOHoPGfqWab43Z+a8SY4Yu6623xVi1HkFsz30wGK29u7xTx6H7nymT
# DATA hx0U7f4D/JTT/g2MgLgIlPcc+ktWFuwcNAIvGZ1cuLewIJr+/8li5Yjj7+ei4aLHiQZLg6RuODbUIdFvz353/isxt0SDFyHLAJuH
# DATA g4aD+Udu1e+wv5+Lr4v3gp/07qc2TMcHeNqVtnR+J758Ae38RDz3ooR3sfqvgTBfyN/PeRiRAKsB6Lfj6jz7HEbP2kejPnoDJhqH
# DATA FMpNs5jF/0M1iFYJUv09EI/dMqzsczGan2DFH4mHsSwxb/zq1zxdX5//GijdLQBp9E/Yk1+ffSGK+RJHoj2dDM1WnqYzZckG0YVK
# DATA c2ghP5z9qygZpum54BIvEozDs1J4Mr9ACoSV+MuMZS2+/vfg7A9iTn6BtP01zsRX4qlvBPm8OPs93qG6fwPsTJT1FU6vpDLB1X4l
# DATA ihRNgLviniDKjyuwafzF9efP7zPpCxno+LutY0F87t25g3/Fx/m7tHRn8Z68xtdfX1y69xfBwvcxAFNQvYkq/w+d/xs3bqxE4wmF
# DATA YkcBOymBFM55ZbXxm3SL0dNgS1ripKMXhUlg0HbvCM+zUhssf1NBpMuT1+D8JL8P4zmMIwJrTr+3F/BlOFzIR8aqMC1SqivH6qtg
# DATA oSM4X8xRgSwdywLpLF2yDFstuhiXAjzRsJJbHAUGcdwv3ISDQQlBTjksd7/d68O5jZl0LRSSyOfAIwWv+wXyQ8kLN+viIACcV/Dc
# DATA F+d/z9wWWDXzSpbHQFjAjeNbeFDsjCSyWTLcC2S2ooqPoSjx1Fe4tT8PXWR6Q+AWnS80Qu4J+CFCXyCRI6RGq0GXxGGtPZpAb4bT
# DATA CVwki6NCtb5ruL0gjjjZBTrDblYWOWeEPEjaFcK4ks6MmgJbo3ZvXDgcxhOG89C3SpQ8yJy6uBYqf0DyvpJvsr1FvA2+ab0nFCGE
# DATA h1WjyCKra0TBBmI+nuesV+0Ye3Bi6yBeotiZRxQ1ib/D3cHueHchnKmipQMLCj5AJLxFS/lSiBQBCnMgPII4zeKjkD3wvPDi/B+A
# DATA GEDA/BRfEVSSzDM9MpAkoFdJCIDFhaU7wU38M7PB/56kPRYNmIJV40EEkY0XfStLsRMluRemaClkjl+CcBk86t1Xqf62onYXPaGC
# DATA eOiyI5j66O+m4B4DzuHgQjuNGbNWohiD7QNoqKIIoEWELuYYv4EXp7hKqom9Y1D4F9VEW1cpmIX5QPjs7sIP0Rg3GIKfA3xD34xo
# DATA gCaVN+7dQQcbZBSqWtmrDVHK9vZDGW0SB13MWIWYpr0YMQnAV2jCuPlvimUCaiIxkYOfR+OhzGpAwSX8PK1YlbBqL+wOo5jwDcxl
# DATA E0pHyJk9gbUjfunFZ/clZ7CxicqT4JReMgKJ8TNgi0BFjmz+e1gLQFt0onue7bp5FeUrPgDjgKvcs1cULC6kxwxtIdY9GbRr23uu
# DATA cq5efp4uMFf2GRjOQSDh0zkTjrqfwi5ljKjgBuLKczwCPU+cTXJwyu+lFZxQimSJuE8kAOIDGAQt+YF/0xb5c2ngejWAeZIwDHGw
# DATA N5wcBlvby7hg6yur28tvig2KU+QcgYsg3j0adqf9HmLmGOxqNN3r9zqAaJwgAnFLsDGLHnz8hpmZp6SRfF3ckvQ0akOqEzL/xnFV
# DATA lin5pXY4Nhr3Ss2pJHNV/ltCF6H3DdgOxDR8K2Sfj1HY+VjqxlBh5xN6zj+RfphgrvUOlF4taFnvkpeAM1aVbgSCTCGRykiUVcHH
# DATA YJJbk2ErFg8OunEBK5TJwWqUHGyxCaknJWFUBsOnBUkblemkU6zAL9GKo1FhBu9Cee+rAPVuX9Io8BHfJ/jBWf2f4LT+Dak3n5//
# DATA I6okPjr/rZ0FybMHqiCS0fFsgcuwfKXJXnpbvZwYx9MZgSlLYog4QR3zIZQRKzwk4+HcCE5n/4OGDkWm32OjYkf2Qo6iZC9DyFKq
# DATA HjHAHwka/hq1Il+GiaZ7fIJ9XsDGCwk/YBgzoOtCCDmyOodix6mMoiOyH/WeQMJO+MkCSr+r81GZ7h9YimE9oTyUstZ5uG3Bnlwo
# DATA T/HZ/0Jl1+e4uX5uCXogANryrCkSumMqXv8jHm7UqKKcaMizooMSIX1kyWfU6mTUsMdsYuMDggApBujnYs3jIBFncPrcngyPeh2u
# DATA yx04VY5lC2HzR/5qRdfcsNOsWTIQC7GsOCVqbiQD2TiLlU166aGkiW6PnH66UWj2w+iTJJ+XyZBk4lNCFYSkSHxAF+sE9J0jWOM1
# DATA jL4j13mEId7vPauFlUk/Loee2US45GFc2e8C5y+YlYRP90I0LAmWHrWP3KxZcI0Nl4mOGU/s96fxoRMGCPXFx4NOQT4j+jAYFoxo
# DATA 7mGsfPJp0jHIndYlRCr2jS4gd0OJMXWumEcr2Ly4cBRNDofdEuMgOAh8ZopyesCKLpOZyI0TIVxJHgrv3X7jjuc28LPgvwULw4XX
# DATA X8/isavr22abq4IXiK38D8rYYRz9gJuura8pxhGgjUDaSpAt3BNnKgdzzFQlVQhphV0NNaSYxFAzXyXWATv94KAQNrqDuLk7CG9h
# DATA Nw3vDDlfUR8zUkMSDOW2Kt5RPnrR+Kg3odD7wgncaXX6w2l3v98Gk/6oR1bvEAEDaN7IC0E9xAl/6N2DzpBe47fU1KW8KlNAUDsp
# DATA 4YTbiOiIkxx5GgdioJGIwuyNUaySh4yaQPJTTxvJtp+gO4oYUWBx/GPMP1T+DiqkggknZuWXOPtnIA5luCUqEtvF+T+QAP81Gnpx
# DATA //kdG0C+4QOdoMGyUp89J0smPBI6yHAm3J/sK8Pz5BYp/gVJ+vOzL0RlYLH6SBvgPsENz1gMVv3M7i4TQmSxXSoNQnQrPxv2BoX9
# DATA 8OSDU7CfPwEvfXJFKVnDL7N7VBBWEXPvMq8BZ3NDakMKKgWS7eQQBH1KOJuKwQpmOz9iLUYAqJEYdBwa0JCVW7vl5q0f6ysVEzyy
# DATA ebJUgsShWNps8SVNZUuLRvP0Q8EZ0L855AAJam14C//eCjEWAqledsRME4uz3Y81Oqi95+rCE4/Lr/NP2uP5fm9PpwKeF5fnLbkw
# DATA 7SFDVpR5ghQXpapvyZm6hQEg4S3x2q0wGQdih5EZeYdcbYfRN1FyTOro/NoTx0csuFVDlnILuBhRNxZbzNvc8szESYYTk3nWMINk
# DATA pFs8rRE4zY1lqh+xELB0naLPQ8I6j0q7cxSVG0S8zYZCPAWoIC5wNq9xiFZwHXR5+COcEz9GZvdHi9lxm0gsoMYm48u1RhufyNRo
# DATA X2AxKR6I1ufP8Ij6IlheeVRX6t4Yjd5iMxtFHXFAFJNIOpNnUWcbk9r83XQI/o0B6Ey66OvYmZBuJj6M+n15n/QnQhBsj2gXw47o
# DATA GMndXaChXfEJjcjJG3TxhnntNbj22mvcQoM+KDkVN5j/hsV5SQu3QhlEaCdIDRuPB72JkDVWjUiIrcg2pO083DbPyLuD5X0hy9Q4
# DATA 4qs8BBExYg+7gMOlubbdwXtt2C28zyJvshrDITmiPTsQSCCEpPhwKJ57/Kgdf1BbENLd7kCNfu2GYHQ0prfCG7ugJOKN6t6dO5cY
# DATA IFw8uYZHDowxKGJdiUFr96FPjR0oSby1MVhpCzm82x7XbpbF/4KF26XFu9WFhSrwKavrW4KwxL7586i7GvXbx9tRp3b7Hjy1CUr5
# DATA GA4DtYnYY7H8NbJsNml0o+794xo2PlYD64yFJzTmUlExuQJiJJYERbKMUKVnyhkK6ADjLwDfhNR7k0MVqzmWkqzhq9owQjlMrbT4
# DATA yXpDy5eVdnUMZKFMb1aYSMxQgSpqDL5ip81cF6NkFMgtZY1L3pQyLQdP1mRm5eSTFuefjnFQ3LdAaTXyh5Y47qhqwA03Zlfb1a5I
# DATA 63K7Yum72hXUeLXtSG5ok+kDm3BXHh1bTtNSVTe7GtNV/WJ1GiRkVG2cQNsVKQyKkvkU2q6YIrS/YCc8lQRNsycsaprlX7obRN5V
# DATA KzEvjJvatMVX2gl9jsIMJmlAW5OLc4VgFZNnxRSS4XVnS6KvBj+JohFaKiV+USC3YjxxQ07vQac/BbTzADwz9oaTMA76gEbAB5K4
# DATA ksyS3ggnfRlEysuyagymtZop2JM7ZRrDK1ooKPKSt56FdWk+Y6fLpI2Ah8kCofQrm0jQNZIwT/qxJ587yy/gp0SAbUZPUHax7kKb
# DATA fRhPXpmFzAvfnv8DHR/P/zs5ZuABE43zcMAUO7OTAojc0EWVDasxzeKb5i1oSTOHG/kM726/ezVs3QlPa0sxcinva7C+/4wASzCB
# DATA K6vISCQTLz/pwXHF4Ac65aBEIImC/vCg4rjsh2f/aji2iBGtigOU4deIkHw692hEbdc9Z91uaLrEsMMiutisra+VtEOF+D+b2yFi
# DATA FzpSM1KppTtdLv6f6KI43X/aOpi2x93v0Asw2/9vcenuvSXb/29x4fbiwrX/3/fk/7cTgW27Pe71AfAhBkML5A1lHKLHb78npFjM
# DATA psvbUYn0770BJZ0FS8SYEkwfZ7kA7ncGk/4F/P3iw+mkp16geJmLeQDyb8AukgoudNihCK8ZfnPk9uf3jhObv+Mod+duttdFNHhS
# DATA O7l5cxjLJAFif3240lp+iC7zK4bCd6af3RZ5NBr7GPiIfUZWzfOP4LStIyBeSJsbhmOIf38LF8UrYlrfDDz8dF8IXU8Bp+rsU/CR
# DATA wXiCT85/E8704RNj1jK2Q5kPREIQHvbQTGkM8ibabix0LRvpl63X8GblaVswaDnYd+8s5AHUpDcnoKweQIuK6QkFPJUsLiRg9o3G
# DATA 79BT9WcjG61OF/ZBr993gSR1LVnmNNuQRqdMrWCSdpxU7XSSPrL102CKRevrx6hDB3L4WgUICTLRFu6XsOSJbcZryQOjGpm/zfKx
# DATA x/msff+1jH3jaG84nLQkOy2IYSuxiqwzEccjsciERDPsC0mmxiqXhOq3DGMtSwAJaDroTWqpCprEi4gPq1VZmvKo3iuhva8sP4yc
# DATA FMj153KvOGqPP0DNOr1EqC8ElhGy5nEH0fLEcJfRwetnwz2xwEWnAZtvNHwqXuoP4xiGr9/7IJKKSnEWm4zbg7gH2x4eLF3NoxjF
# DATA l1c7MieAqSulqchwonAROru3aIYYNalDhPYoVaGpEAsgT0W3R1lZJ4d19KOoyfQeNIJFSmu1O0jVG9olmppDAJXjURGF3Ag4Z67Y
# DATA C9t7/cjQMm4O40ltfhqP5/d6g/nxUVDeDxLNsKpJU9EhIlR5CgcgQ01naCvRI95YUCGlUBdkD0d9qRJLPEVNDmktVTDPuTVP1EpI
# DATA G4FCk6xV+vPwVkZBvlUmzhmsAIXyqCs3yFJAQcuiaRyGEInhE+dw/vX0sNc5rJHMVMEfJSmVmYnDxOuELIjZp0ga4q0USxM35TcA
# DATA YbT3dMIJ3n8qHsIaCqH4YZsZxIXEDs4F2ls9OzTXaKyRz0mknGbSHw9vVNCVL4btgBKRTGPIK05DblkoMurldmaU6CnPx9v+3SdS
# DATA sePTtxyN/Bn7SAme9qaUno1wvD9RLPDZNzyG0haihpcvlMUYWY8IonQfEpfsmZCFsYZEPTWjWxzh6HBt6Sj9KXaLREt1ERw33cBi
# DATA Ggvl+JHsSLcXt8dHLeC/4EHBpIpEZ++BRd8myJDVYjEGqGnzbH1e7FJm/cuCx8jyZSo5kC1A5wYqDCkEV4LlAOQ4wcEkSuoYUFfR
# DATA jxdUFf2gxw74BsvoupC3nWG/zwBL5TLuxtg24u3lsmA/RHM1xIXUjE7cwx0G0oqMBPUc15Y7nem43UHbxSJoy2jh6GzkklM1i97U
# DATA GXKlGS/ARBhvzFo/CdnG0GhiY8W570iM19PDaMBg8xw81u71Dc2lvzF2602TagaXyLmK00heL1t0C2cv5F+IxfsCwl8/tWn77PM3
# DATA A/JPQp/mL6UFNlWEQX7AN+TFb6EIMJOCUzR6QFpgtGplFIr2eJlbEmOH4RoAhDpl0/nOMdpyIpF532VaCuEMIQ7YNdWirTrAXK/W
# DATA t3KBf3Ex1KW4wj8bi9WmwqKS16qLTVC7Asp+2CQ9onnfZJmyVGaZFCzGxSw0HbP5LNFXO709P/sdOrgDFSUt418pLX8x4cYXzotp
# DATA dwR08CGo9IedDxLnMnCERwiTAZ8gxa+N1spWfXkn+JB+bK2+tyW/r2+8vfHw4cZ7lqRC6P1CbBxPRwCFI/FJ9sdwenEcWxEr3wE/
# DATA WVvfMbFPsrFQkngoMg2AfqO19mDdVdr+JDreGwrxaE22tFDMhmS5UKv8CC3GqLDhe/axFKbJGDNQgInTprhYgH9KfAWAVVr1n2Zo
# DATA phOyoAYke3kLQ2IwM8BiQiXEoIAj/sNw1jfT+d+3iIZw/g8YcUO80q+NCm2zh7mcDMPHxewZGWA3fpODWasyOpi2Cwzm/SdUq/0q
# DATA VYfm6aCUKMI/NxsDJaoptw/AFfE7MgFk6v8XF+7eu3Pb1f+/vnAd//+9fF59RR28IQP56HhyOBzcnrtx48ZDTt0OmYCISqSTWgXW
# DATA Cad6pzTumOEA4eAgr8F4OD04RIlQSc25DQOH7RgMAurnUbtDlgIAfkE9Bmw5dBP0voDMsgUxwfHkHcEa+1cBLyBESPUdXK0mVG26
# DATA 8QF4hmVtwMqm476oqzKm1sk6ubEluA0bx5xqAPEeoxbt8IDYxN47jHk+R9nJ0aDO9voWuvoLSc7IkTC38nANTkw4532YYFK5SAkj
# DATA nFvZWN8Rglh9C7C2drY2HuLjthgCytTxsB/Obde33l1bqdtnMAapQ4pRasS5x+trO62tjY0dLdv4nMXmNh9vQQoPSESaUmb5yaKo
# DATA eWf5QX0bQ6RQi8HZXbrDpwNU5GCkFCWZZBhaynoRcmrPY34BnDl6AzGVDFrb25d3OoKcB+KF4tyj5Z+2Hm48aN1/fwerNMLmldqW
# DATA UkiNhwdirGPOjjOWMy0ICjAUEc2+FERPdHiMWBWbED4ZHwZ7YGIT60iMw4ieiUuc3UPKpVKMjvGY3H4aMBnKSHBYY3R+I4qrgVKz
# DATA 1YOMj3iBlVF05LYTbFh5VNHDBZaPQszmGZ9ntYmRTpC1M+zCIeqTWcxlI6T+QT+UprAxyjuIZCA0T7QoBcdEJ/XhHFo064QjD0fM
# DATA qJvU3DxGuklm93mwVd/etsVup8OUI0XOK6oUZL+cnJuDIajFMAIU/il4zt+yGGuEtdWAJR9APl8fTt4GcnCiyYwCTkIcJfTPocwa
# DATA +BfVqVF3GTC+RYvgRI2UBEjqCJLOUC6xASUv1smT3hB1cbKCBpfeVOgF8JJgFmJJRZiGBniQINRYakMAOJC8mgTBgvlQ+0LBwnsq
# DATA 5MtYIRXQnFbAgPysgDVBBK11VTaqmOx9w+hFsyEfBNeno/azwkIJp6Ls9kWPTLOYKLJCnIXaUuMRtV+riVLpRVzGOIfglAYhCrvP
# DATA FhbKu88W93efvb4vvvxwv8kp0/DZojiDLi005+xO8MRAuwueq7eCxknY1vOIJQGMPjERelD8xr+nzWKjvHSn6tbBWQiXKcu8KGjO
# DATA l7kPcxryOz6fVirF5W7k31V1GE6SF9iO8fhcQlPrT/XqXS+zF6jD84yFap8w1JnC9LCS3lTF9Db6VzqSrbjuULGznpT2YtSPONpK
# DATA D9joEGHS2fuTHwl5gGGXpwTdqiE2601y1YSVG7INgG94JovnTVZ0TVQXu5ljUUcglx9s0lyktShd/z3AaiWmLji3fhtP6/IyjVsD
# DATA x63a9KZp1EOA7igFXu7x9KigCm1ggc3MsgVzKMzkEcVkqlF0zlCNqAULVa/LhztXnAmsjyZFsLwon7luLx7128dBGyPq2pCbIbix
# DATA EDDYwI2K63+QTbKGV2Aila0QVQ1S1ptHgkDlRrIGYwV5m5CsbwWL8saKGHrgO/1oUKBx9WXwQNLdnmBGDetZTlzH5I8HbKzCTesU
# DATA jTvE3xYXFjzvEAFQ427iM/NmLW6TYmNbNJaMvkzpNySzrPpZqFNo1G+PYkhxgrMlXrKosmDUsy/IIT6kikgeegpE6G0Jbl/FRA8g
# DATA IvwIGrIlqcuoV14yt/vklnIq2HmnL0jBkocMJ0upLBbEQoxfInz0hwfM9NnTgfdcyJkKqYo8GTklV8GUF8mckHmjK9cG6HivELxE
# DATA cbqUHMnYLpZ+jWVAM92MCr/f7/rVq+9tbaw/fF/qVC1la/2nKw8zla0JhAIligGfTGbJrLqMVT0PQbnQeDglWNFn7lTpyasQXJEM
# DATA u1SXrQSj5Per71DwuAdwQD5jJdBNQ0UQI9LpQwrj/a7rB2VwKa1a3e9yXH+SLltI3QU6APHZCuI8JjoIlA9HJO0UwgbICJRXbzLe
# DATA xx08fO398mtH5de6O6+9U33tUfW17b8JybWvcnBEezyKEU30SqBzCKTMgl9UFXlJhCqiNpxO9stvQDQq9DyuhezmIWUQbpP0PEp2
# DATA i9GYmNIiY33aRJOLKpc3N+vrqy4ppjpYqeEGjSq1tOo6wKeMf8gQ1GQbkrjiSjkNebSUZwfdLOYtWZzAIUwSEPfgyJRNYQYTo7xz
# DATA Et0qwcrkskgdYhycVE7IDPD7HSleIHDL4rPMr7KHxhRnaYSk0sToHbq7aYvPFXF26xwOGpXH68vvimFYvv+wHqayYNmW5NTMMn1t
# DATA rZqrQNK9/r2OmPb5HA3HElYEg57sWT4SPIAhkNBvEDAz6DmP36DjhFLZbq1tb9UfFGQhEmsjNYolxyjqE8B00GnTQcMsn6E+LMWW
# DATA bZSj1sdR9IEUaBLvl+33nS6Ceqomy4HTRsF+2kOjqQac7B5TMDC+qDAcZL/NkqA94l8wJk/Q6a2whzy7sUQHFvVEowqPjYXU1uVH
# DATA QACmh8D1m8th8LB0Vp/RmmjQ5ZMMDDJkmy2MwzJ8gFEDokHQvMmg9MFP6u/jrZA8z/U470UHvcEgpaD79Qdr67mLAvQCahNs+Qjo
# DATA oUsH5RveJE8LIRf8SN+V1xx65YEKG1v11eWVnfpqYLShiXuweKLB5QK2U5HVF+L4I3hUrDGtrDXPdyUgVPIcaxm06PTaoDwm8vh9
# DATA UQWAOj6ZuZdrwYmskTJ3lhRn5Lys8qcn1R6LOZSF0OCp8pI89INWGarC3InyZuWgP9wrhDelUqNRvXcH9EX4kHrKW3MsJJTE27eX
# DATA NHQYVQniJ1eeoU1AEBdblYDvJFidYWbFd+jIY4jxuK17+J0x3uBGQmYNLKJhvN4sFq/8oAxjofcgQxrvRVlD4t2QfAmTL7U9vcwW
# DATA lbbrpO5XGdsQ43NMeoNpNOcJdDFSWKfz/5zs0zwdEVoq0mYFmDOciwS3+9vd+GbhrWr0DIxju/Gt4lsFhoRpNQ30mObNoniwBg9X
# DATA bhZ/YGetBmNN5VGx6tf5aM5K3OdDoJOngtQ/RL7yIUt5H+rAyA8BY+mtD6LjD2HLBCUZxCx/GLf7kw+7MUIHQGcai02seS1llOUS
# DATA o4eXmobHG6bo3r2xG4ZF76ui4aAQwRKKwV/WgjvV1AAlh6fSO+6aSgiSiQVDxSCKyBC0GYUTaj+iP+E3uMXc3cMXiA3gBuQ0/RQx
# DATA I2viakkivdCJ3liLtN/AH+VTT3WVjE2oKWNQeBuXKvzCW72jYqE9nRyKJf5zVCUKQmlUa00irj1BANH4QzGRvU4RaGx3GzBpxuHu
# DATA olG2uam6NYRchyiscUPwrLd29yziFNe36ytb9Z0PN5e3t9/b2Fr9ENO9fMjbZustsW9+KB5Yra/vrC0//HB5c42uLT/eeWdja+1v
# DATA liEtUtEtlCtTnSk2/nZ3vDto3grDi3VgtlDR2I13t5s33xK1zhJlPvxBMSylCgdZzdjdi47/yuikCQGV9nsvtGkgq/wCwPKI15v8
# DATA V5Rxq1Ju3qzOz8PQxfM/rjZvVelb89aPE2P44+zWP1vc2200FspvNW82gvK8+PfH5f9LWosS70lIr85he9zuQIA1AvOoX2I94ZOg
# DATA IDUvQnzEJAS5TTAp/TYupttLAfk4WjdeqQWLS69niaxKoFvl42LAOTtjivpuxxNCcq8EO4eRUthaqjvSVILnCGG1o1tFBWD4WB60
# DATA tdTy5CeOwvIrZe6dkG4Y3gDIEdlYuCS/n/Lhtg+IvZOWckRpsZ9KQVvgt8gIHhxNJ+B9HDzEVxCDvgTtHAh2NMEGg/cEOQmIn+0J
# DATA Ac8Hk/aBYXofDeMeH5V1tCeJPFv1R+vLK5Byaqu+ubG9trOx9T7lBZ5MjtqDeYV6U1bNde1nqdhogs7nnd9Am6o5+YziW/WH9eXt
# DATA uor2lGY9dlopaMVTKBMxiZ2uciCkkukeuNTOY43zJ7ri03npGTRPc/GWcutooetG7cT10j81nOAJpyyunYTLHdiHQC0CDhwQkAL4
# DATA qE8GXa7+Fkq0JcjcLsotr7CBsAoCebkD10JPjG74WFBhefmA82LrKTDPEeEpvWk4frL3TkE5eRgpM0AIG0fxaDiIo8QJlK+TTLR0
# DATA 9x57ksARU801bH/icbCK6ycuNYE48jaaCRRsEpWxDavcuoB6eRmKEUsB+4jFMKpH+wCVWpqSC06t4gne+tlXxCHzJ7tdwdPlP8An
# DATA 2wdOtObYrrM7bu+DraUXY3mYWjPx0Ejs6DI1tfXkZTrOeR2gL+CFboV98TVmSPJJEm+qKTNhCkT+UbEGRWy5+Lf4lhges+QZnXi3
# DATA vrUtpAalfBvjuXsyFay7cNQeAaIqlydBzyGTl0ZJGhwX4CWg08U7r9954/a9O6+TJQOuip0Ii7xMW3jsqEm3gsJCqSjWQeFOUMbV
# DATA QeXqsFnLnaaaabHxH7u8Pt2oCR+nAAqzxo8DhHE5A3buXWsVI660RNXNNQzbO5CIkKmK5X9j9VqI/H6iyb94zbp4wLEMHlb2pLgQ
# DATA pYJSGvn548drq/wqihf4NefK+uvH9e2d9HbF4tLIdENpyYj5I7HryF+c5FZBAVdneL+xA4THCWzOwN0Wv20Tmehzlu4pv0L88fr2
# DATA 8tv11ubyzjuh1aJ8dk35cMKqmfTq02OmKEkPlgHNStdQe+yiYenn0wGxDCJRRZVQTeVaMo2K1PfGQtNR+lGwKJrlzPTg6o0i8fXl
# DATA zc0WHaVQrPZhfIGncy2gnjB8lqlPUooaq29GCAXoIWyV69/qWmtwhNgHhM+Te3dOpaaBNQzJLklFAMLkUh4gA0CW2Qg9DXrX20uZ
# DATA RPRobXt7bf2BHADelUFLAZivR+1OZRA95eIU/G8pYK/bknS/rsSHbSF5oDTW7R2A6Ff0+I6l031JiO+kdK1S9acOircsCGiqYC7c
# DATA YiKPAc+QIfXFJoIguxgrZPCGBBwE90AM1dYzB84riDrGjuyCkzAmYCF8MuxPjyJwBG5YLoLKO7KBr5MqCr9B8iYqsbfvVa4UjCWA
# DATA TzJzpjxOcEHKSAiaiK5fCQdsYDF5S1cKlKQbt2ys3MirYVFIJUvNYtPQ9KhlKGbveAQHr3CvNzAhHgkQjplNUQM+VpNVsnt1C+IE
# DATA xH1gVadzPu8F08sAtoqGbEjTF71p0TtX1Xq08Xh9Byp+++Hayo4nGRoX7xjucPak3kvW6qN0e2uRiMBGBXJIUO9uekmr/BRpCdRT
# DATA XoQVxD59VZJLwacdXQTFrPS6CEfATpZVNOdeNO8TTx0nDJeFBCFqYvnnaRLwFQB3o26LN1LcGLrTo1FckPboYiqqBQdsF2ZgvoKS
# DATA QBzxgbAhV3FQIP6CegPp1inRLVwsXAeQIgl4G/dAMWFi3KoAGA5+Ccr30fRudI2iK3z9QkcQiojFl8zRgVuo40g0CsA7oOrhoMye
# DATA CbsDvoawtDYcb36sCx/p6siL+YADNkocfO5ObSJ1pMYWSEJllAg/whBBsl9XGBphuTwYPhVfuDUXLmlMI5VagjwUIECKkGBBJz85
# DATA ZoHRkFwMDRAA4ALmWR841rHKeyp4IW5qb0q6g5jOdjeYAHYMbatRW2zZONxKB5QqYqrEA+kbZ0YaAkvUlLLpSwmYEluT6vIwKh2X
# DATA oaVHE+w1UzCT13jExT4QmXJjlrjGDbu9FPyoZgtAteDOwg/vKczyQ21TYN0o4RjvjhFiB/VB4J4fNot/RnKTTNmQlJGUjyZqpKoq
# DATA JrvV6okV22qJJvT3ybZsRiyLi5V0slOP6COOfsM856jqUOTCupKO8MY5wizT3feMwtpPIm53QjVhDUtWefyuE5+gQ9ZJX9pNthkN
# DATA 2jW31a7FnfPJO97uPRnaxdCzIASAlzZFOLHhP1B2c3pKsFbZGj/8hEV46xs7rbV1cRB/CN5gumqpJqKSGyH/9sB0JJ7QwwIOXUww
# DATA Uk0JbgDmeXh2vJjCnQNnel/GKXnAxIElykn4AGTGiF2Bp5O0DwRyWqT+1g3ZEkMSZoASJ/UbIw4GSlHEheqwt3QH0o/A4/lct/zq
# DATA DndQU1dbIYSqsH84NW6Yi3/weSi+6wlwGpY9C0zHlhuiWqSGL6Kma/RlSS51DeTpRM5W+pg4wii2aPldQ0IcciyAIhxHJtfJAz4A
# DATA FpdvbqDohhDXMaTLP0M8S6JMOw4IwxzFmE0jPIDJgEc64BnxR0FZv2sGEiyA4vH1pYWUOBV4h+PesMaajJ9kX4yaoNCd+tbW480d
# DATA izOpJmPPRCkEOy4kqKpqByCFm4kFTMITXTGTGnB31bkD7WEHoJoJHYDx2QGS/qapgCnLuDji4BSa81Nju0qGVzMT7Ry2B0nuiTpj
# DATA JABE9iATAiiM2x3CxPFyGHkTdaYG40wL5sqS6zZXwUHg/uPt9xP+n8e+QCryHk52swKIl4dCfOv9PDJXIPW76JsMXymr+CfNpTO9
# DATA I4arM/l0ko+yuehb5GxI00GcWdGS2uQuurPpUFUVXCzPFxJlyThyCJn9YNzuRjn29nQOjwzHy6lE11AJYY4/dVRIFMOnrW4vRtwy
# DATA C2op0REIIZTtRHYBFRJpHbUHorgu2byQWGf2Y3P5Qb31aO3BFrqYYHfWtiyekLoG4GfKCqBb3yn9szd57p1z9uIx1IG+GO6U+Jzk
# DATA 3lvL2Hu9L2uWiRu3+pnu1XVhkcNhELL+2R27xIZlF+DsWj/K2LUuNP/5dwzlyObKX7RRQEAdhdnreaiarMeY3KoWtrW+To+KGYto
# DATA jImrd7PXpCdi28mvkUqxKaoUwmLMRCpknVoZYd4ADNAAMDShOQ4sKduvhRTvKRBDrdqiAtUNRl961H4GSjCgAXjAVc/hS/dB+YNK
# DATA udT6GKQOdhUt9pVYOoVMWdGY64cLvW4oGa24BKKD2k8s7ZLl6OEjtsIlsaoswpshmInj4tZOS0UQsbxUS4Y6zfndPdXOklNU9zw4
# DATA Dst88ik3T27fO93lB31RXRcg4ZQlbnXYCTSRwVAAUGsLCzDJlqxwSQHhyk+EF2LNl97EnE25WJ1xwExuY3nOjmT0T4AYgH6EmV6a
# DATA CGpdBvdARy0lY9oKOam06BbY6owjjn5CiWQ2s6ToPERC0QF/xnqB3DbshphvQSSp224XsBQ/C2ioY1CTUZ3E76JHIEmNMMRFI9du
# DATA zRw+vXMpuG9jCg1Ro+g/9l2x6KpGX8uvcgx0W5o+OeRKJN6Xknyv/BzxUuKbb/NQYtjL8GRyjPJEuKq08QTY2lh5uKb7lky/Sjuu
# DATA VFUirg34hIbNjNlEfwgumOYyrVxck6ZyQX1v+ndCRza6SUlf/DLBMTgUwAB1e4Oa8eZq/d31xw8f4h2QC+T6o3xT6qdPhHh9cWHB
# DATA L4NnLOuVjUebD+s7uPPbSzsfPWhoGSlP6EzpF4yjupyE09s3maCfnDhAnmACZg+RDJcX36UIcinBCtf7xmad17tX4GDOZIB6ND14
# DATA QDnWmGVtmSb0mZlqdT/2j+eglQIygrrBewtu4hrMB9Ai7Sb3k9T19vpJAq8ndO4sTtmF2EPTxqSGtRnG3l7M6Oj2YQWa0NQr6W7R
# DATA yJiE4DxepRvUmCQ4wOfpCjEooFOBBujpR23RQoAz2xsPn8aQnJi1FgA9AxQwifrHFT+3TFOHpB7402/msrKkC24WeXgsMWK4jKmv
# DATA ZrqRWKuIYevZOyWHFhm0+XLZ1AxCLWbXiV1GK6K9OyXzOE3HY448hHe0WfCCIaLFtGK9uuSbNznnZdh+IjqPbg5V9RK7lrNzjWqS
# DATA drvhB5MHWYVrJh5yQdgMGYsG5dQ0+3XkuQeSTbmhcmRgfpigNrIzYyLHVqvQGwwiX1AuXsc4UYY7IFdp6Wjt2nAZBxQBy0tJEHIL
# DATA MMcFyYEBveWRW7yiu4uwrdvp4GyL2gqIKQVjQ8KFcX/9fjFTK+YV2GUeMqhYiFprGylaJnv8Mnc3a5gtqvM0Knm64bl8hj4DWFYp
# DATA uNnyB7jqqi7cYq7/IZ4vrQ1Naemlr0Py7E13WujKXzJO4jqWAh1NSqlH88trnVPULrPYq9+QPUuXa2koXkqfeUlLe1YDUxs3C13w
# DATA Uh1Qjk006+DOI2fbZdj5qgL3ifX6e/Utp6JXg41BpDB1UdD42VB0tN0HfhxP9/d7nR46dkFcn4xRhBAt0DrAqLTFAe6wFyOoTSIU
# DATA 3QTqMjkeoysoPEoJs1DNz8OY2C2Yrga4QBkol8VqGa9w6c3UEPCXR/bKRvjKeWZIKTdD6a48X+nA5FOkS9dXrW13/VmZ9fj7dClF
# DATA fKok8v2o39NU3QmVvN8BppSqhp+ps/9+VPOmVv7PRQWfS8a9SoX8DOclCDi3HrqQGj6TgK9K+W7o3S+jcXf11mk7+kv7neXCJs/Q
# DATA WfcG+0OfZp7DSrPgwnUkEiEA5S4jPrygnhvumyYEn3Z9BskVr0Rxjq1g7flsEr5ixXnLb6M31JpEZQfVnOo41DRpFTsPWdQl5stq
# DATA dWyNvSuhGxiQfs0Yaf/+TVFqbtZoA0RgY2OH43EsLqqfYEHsrzbuW/ukiUOAQcyttfW3N1pviwXO5QFlF1PjSTwF1Nd3tt43S0DC
# DATA dhy4nGmiPR0mSedwmLvQ+d9en3YOBoP4dM/NXBFn/6YT91Bun0/Pf4V5uT6Cn5YHQ8q5SKYErGXATORSPJNyWwgA0L6yDEt3dOWq
# DATA 8CZGFNYgqjBPyM9MjTXSMqur8btvr/1hmqpagwxoUyLST8rT6Jne1TABDeIFaoH4kZCUOzS97i8czHOkaN2/8a5MTKOn6UR9Pa1y
# DATA YpsTWeCpCvEQr/A9/wI+3R3cUCEA6e3wZZU2NqZEh4If6aOQt97ihVx95MKEA9JWfXn1/fAiTbnQsewSxzPLwZ6pQE2OZpWv1PTs
# DATA XdLRyQRp8NSObCoRZQNCgboz62R06epfDe6TVhnqoxS7iIt/1D6G4xZmXGoHgwhw40eUJUbnWarMzdTOKnrmAa356UqqaORTkgyU
# DATA sIvFpbPB74g7/7NmxlaONcgqV4VcnZBn7vOzr89/HdBOKltN6WDy8V19gtlrC8mqZGxdhhVTAjz6ubFpHPy+2HIqPbvLFZaQf9ov
# DATA RNCMzdF6tLb9aHln5Z3wZWaZEyvBJP/r2e+S2VK/wEypkE7vl5RCMJwxqTOPa3lMnrNEPcfsmi3k+YtO1flQvZ5sJ0mnn+xURMWZ
# DATA xbvZc5z8D0YaHddhc3Y6nWz/Ar9lwE40AiFxZo4ib6tPU8TlSxh2MrVR36kR/FVESeOjB2HIQBBhgBr2brB3TDGmo2FvMKkEm2IQ
# DATA IJA42ERFy/wgmsAh21MqKxsgOnVYwvONqCPoDEeQ10wpOru99sFgGE96HVBhToa0v3RkWvRLmexT7PEtE8I+vxrUWA4zTV+X5kUJ
# DATA 8iffZq6ZcDj0ppQrvD6Fp32Tythk0rK5q6TnBC2j4pomBQPwt9/f3qk/am0ur/wEMqZIzyZxENx8vBNm9dSbN9VYAyu482zay2DQ
# DATA JQJwjPSv382qCcd/VsZWY5uSCVv51OtVWF1KvccD5wa8OYnQL+cfkkuCguOUVLwf9WIxCAc2+E9CpZT6tMoBM+g920b8xYKZ47Ky
# DATA c0gpEQ8e9Z6tDUpWAswKvoS8il6V6QEQGKA1wVdjUzkD2kCw9vCKc11cxG4woGjwUtDudnm9x9ORaBVGgqgXi553AL2FT6eFuwmb
# DATA pKdsBR8l2l7AmHtuCw0J5w8t+NOKFs28A8QOj0SZohhWdSbMq9YiJESCUf9YxpKJJVBCDDHnrb1h99jG1cCH1InTY4+IBt2WxBUs
# DATA wFNpDxGYYiFcIQjNMgBiyIyYElDRo6T0FGBBLJYQYhHRFsK8VT+MBgcTKXGDMQv67fqb4uv67djX+6domCYRA8uwhvwQJy+N/szA
# DATA +GyiMuEAtHhGuA15kOd9pmiEFQDRtD2OWowWgK3h3jI+gglKTBAJ4p/7CEiMJx+soZhu2cV9DynvzsJtELCkeSt8e2Pr/trqan09
# DATA PM2h4pWnC5mNFHw0H9R3yNsW75CaGfLFkhwRZtvDdcOWANOMxo194fwhsjnqp3QEMQg+hXAelNwU2j+f6meb1RqlxYaiyQrrlNm8
# DATA 2pYeRKkNleiMKe2hN5sS3mk+Gxec8BPhdLj03UWQpY8pVo/o5/Rt4fLDSATH0bwXbw2Fkr9k7ZY7MkXBXor2PZHHOVu2ubH9sk3r
# DATA I0dWFGYwoRYkcExy7kYzk8S4PMKWVmGeFm/bGbcH8X40Ltdhc6NYQVa/8duCMiq9WDDH3kSr5haCH8GppaCfQZWlDZJ7ZcTMOJ8G
# DATA AiLNHu47CPvptKWY6Y5hiLBQskSEw/GZMF7oK+ACgXgnGBfPuGRb0ZMeqhdOv+8l6yNMbOlLEicuvvl2h+Ip/2tS5dLde/+FiBJm
# DATA zIPhoEPDvgva1Jya4/+hQQ3ZliaJ0VaskLyk29XMT/ZLl9obUomcxMJr8v7PQN62Gvd7ImyTphO2maug43SZ2joc3LEOB2C6e3vj
# DATA 8fqqezj4TtWiVoN+SB48SgEEy8n0LSV9zx2xT2WpkXSfLqFLcufRGIvusCXkQYCHs86Y5n3gCf4HSK0iHXNompJe8/CUQgQ0XlFQ
# DATA fUjCxnU/FqDzss/a6d7Hn4XZYcuMKbi9sfKTuknlZnmWxyh63JjKp4lUQJGLTkmqYQhzHR+qeouVQNf3TMcEVlThn9b+EJMFYYLV
# DATA HvjDc3JNoKNWC6SYViuUWY/HMTpyiPWH3yvL44MpwBhu4h2VaQsspC0hA3VaraLxJuQna7X5lYJ2cUTnzU3UgDPQMP4S57PhaDKv
# DATA XDal5cZbmLnTdg6HgGxcI5BjFA+106SDbIAw6TLoVAxFWSJh4rMytKSZ2Q0ZB5n5ECnPi2+m3e+396J+xn00s2VXAd6g6QWg2jTj
# DATA PqP3ZjzBuJTcCA5m5WfxDzwt9U8QqoqbaTTtsY11wUWX3EY33/ozOItvTSnfDbmV0NpWsNWQKwRoRSdVEBVV7FBYHQc0l2bewLfI
# DATA vIFfxYDxN5wd/o4zwd9x1CU6ur9eoiATZxKA992qOPgJv/NI8y8e1exKEtRpQbrZEK5u1bkq4BWhi0VsTV1WsYIOq3LYsgsz11hG
# DATA iRp/Ai/iz15Xz40PlZ700m5Rxbm/uP5cf64/15/rz/Xn+nP9uf5cf64/15/rz/Xn+nP9uf5cf64/15/rz/Xn+nP9uf5cf64/15/r
# DATA z/Xn+nP9uf5cf64/15/rz/Xn+nP9uf5cf+TnfwOZSa2MAHgPAA==
# END_REMNACUST_HELPERS_V1
REMNACUST_INSTALLER_PAYLOAD_V1
if [[ $EUID == 0 ]]; then
    bash "$directory/installer.sh" "$@"
else
    sudo bash "$directory/installer.sh" "$@"
fi
