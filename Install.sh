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
HELPER_BUNDLE_SHA256='beabc95e446a7651a94d48110c955906f22d8ba3d3bb7e7653b717146305a04f'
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
  --panel-ip IP[/CIDR]      Все входящие порты и ping только от панели, кроме SSH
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
    local choice
    if [[ -n $STATE && -f $STATE ]]; then
        [[ -n $NODE_SITE_PORT ]] || NODE_SITE_PORT=$(python3 -c 'import json,sys;print(json.load(open(sys.argv[1])).get("nodeSitePort",443))' "$STATE") || return $?
        [[ -n $NODE_INBOUND_PORT ]] || NODE_INBOUND_PORT=$(python3 -c 'import json,sys;print(json.load(open(sys.argv[1])).get("nodeInboundPort",8443))' "$STATE") || return $?
    fi
    if [[ -z $NODE_SITE_MODE && -t 0 && ( $ACTION == install-node || $ACTION == migrate-remnawave-node ) ]] && ! $YES; then
        printf '\n  Сайт ноды\n  1  Отдельный HTTPS-сайт\n  2  Selfsteal через Xray\n'
        choice=$(ask 'Режим сайта' 1) || return $?
        case "$choice" in 1) NODE_SITE_MODE=standalone;; 2) NODE_SITE_MODE=selfsteal;; *) die 'Выберите 1 или 2';; esac
    fi
    NODE_SITE_MODE=${NODE_SITE_MODE:-selfsteal}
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
            [[ -n $PANEL_IP ]] || PANEL_IP=$(ask 'IP/CIDR главного сервера: все входящие порты кроме SSH только от него (Enter — свой firewall)')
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
    if [[ $https_port != 0 || ( -n $NODE_SITE_MODE && ( -f /etc/ufw/applications.d/remnacust-node-site || -f /etc/remnacust-node-firewall/state.json ) ) ]]; then
        python3 -I "$HELPER_ROOT/node_firewall.py" site --https-port "$https_port" || return $?
    fi
    command -v nft >/dev/null || package_step 'Сетевая защита ноды' install --no-install-recommends nftables || return $?
    local api_port inbound_port
    api_port=$(get apiPort)
    inbound_port=$(python3 -c 'import json,sys;s=json.load(open(sys.argv[1]));print(s.get("nodeInboundPort",8443) if s.get("nodeSiteMode")=="standalone" else "")' "$STATE") || return $?
    local -a control_options=(--api-port "$api_port")
    [[ -z $inbound_port ]] || control_options+=(--inbound-port "$inbound_port")
    python3 -I "$HELPER_ROOT/node_firewall.py" apply --panel "$PANEL_IP" --https-port "$https_port" --owner-root "$ROOT" "${control_options[@]}"
    if [[ $https_port == 0 ]]; then
        info "Все входящие порты и ping разрешены только от $PANEL_IP; SSH сохранён. Клиенты VPN должны идти через главный сервер."
    else
        info "HTTPS сайта TCP $https_port доступен посетителям; остальные порты и ping только от $PANEL_IP. SSH сохранён."
    fi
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
            completion_row 'HTTPS-сайт:' "https://$node_domain:$site_port/"
            completion_row 'Вход Xray в панели:' "TCP $inbound_port — задайте этот порт в профиле"
            completion_row 'REALITY target:' "127.0.0.1:$site_port · xver: 0"
        elif site_port=$(get nodeSelfstealPort 2>/dev/null) && [[ -n $site_port ]]; then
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
# DATA H4sIAAAAAAAC/+y9a3MjyXUgqs/1K2oohQHMgGi8AbJFjTls9gwtNtkm2TMac2hsoapAlhpAwSiAbKrNCNvavfdGeOP6F+x9xP0D
# DATA ste61not6S90/6M9r3wVCiR7ZI1j12pbQwCVlXny5MnzzpOHB3v7R6f73/t9/qvDv267TX/hn/u3UW82ml31m/ze7XXa3/Pr3/sO
# DATA /i2zRTCHIb/37/Pf50ev/N3nz/dPjv3P94/2T3YP/ZevPjs82PMPmTK8L+N5lqRTv1X1t/w/CabLYH7rN+vNjuftpbPbeXJ5tfDL
# DATA exX6zT+JJ9PgJriO/R9eLRazbPvJk8tkcbUc1sJ08mSunv7I27+O57fpNPaTzJ/F80myWMSRv0j9EDr1g2nkR0m2mCfD5SL2oe0w
# DATA WCQTfJjEmZeO/MUVvDhOwniaxX6UhstJPF1UfWjuh1fB9DKZXvrJAnufpgs/GI/TmziqeZ4v/17O42AyHMeed3YV+4SG0Siep/7n
# DATA 8TSeB2P/5XII3fuHMgR0FPijeRxXCcJxPFro4Ufp3MvS0eImmMcEerq4iuf+62QaZT7AepPOX2dVP5vFYTJKQgDm1o/iLLmc8pSh
# DATA k+U89sI0BUzAPAHbN4A0mGMMg00my2myuPWTKf8QwIjQ6TReYL9+Fs8BPb4av8YTEtAyhM2fpNnCLwBwNg/CBcLDEPr4VMHlAVyL
# DATA 4DU0vwlu/dt0OafZR+kEIc6uVE+E7Jggo05qvv/ZLUA9XcyDbFH18MVilPJ4yXQRTyPGwyXQVgDf4/x43sp4gEOkCqRMQnEAk0kv
# DATA 58FkcxM6miDgiFMkASC6IIFW2J1ZJsQLdpIsMn8JOMwAcV9dxYD5GBcqeI294isacVV8hK/OYyCUORIYDCVAVpHMvNkcpgYYOH5g
# DATA 0vbiG1gXV8ECZ+5d4f5BjFoYt3YDb4IV+Pyy4Gd+ySQJPUz8ZIRdAj1lV5WqHgLmEMbJNb68nIfYZQRENQfimvqX8YJ2Dr3o3cCC
# DATA wFfrVWxjrboeHl4HRPoAW8jQYSdToNMbj+CUBYKNgHDq7l5P0xvdb5Rinxn2DPjFNXkWX8dj3BcZv4JD3EdTMMoiDhdMQcScMo83
# DATA 0w2Q7SIGluSXGxU/yGDRF7SXmYWlU2c6DGW5WYGZwHJ7CCHxHMUQbq6S8Mq/BCRmBP44vgRwiJVlxDCFl1WtpfOgzye0IaNkdOuM
# DATA B1Pdhb0MGydCBjuE6Y0AgYDGCMhtGiG5Ib0SrZY0ZSSMFi+ZwMSvY2SCGZBUhBsL2i/i+TRgBqq3Co4qa1HFVYbvt56ih5sEaHMG
# DATA vDHCkYCfAkQTIPvrIBkHwC5p3zD3iKyVSb1kGqbzWQrsCzfAi2B6azdYoVX831UczGHzwzYAtHgxdLCcB5fwdciomcfZcrzAiVuc
# DATA ETr/Alg5TKia44hmbwPkEa6nyyKzKi8gdwtIuvVHMCteJ5zjMF0ualocrJEDLKsQx69pSXgtExhQcEyTGccLApxwzR0EIWyLDDcF
# DATA tlFsG0kThvVxQgDZOA4yllyZZ2/NRWp1VfsAmaU5jSN8YL1Y5hDxECKzJVAzYpLQFJtp2WAwNWSGHDwBTEspWJ4DZLl/sUwAz/SM
# DATA lw7JBtl0TmwBJEi4SaSYicWORi4gCr/z5XQquJ0rzHi0LfgVYBLcOcByhm2AZIGSZRmWLD1X160K6+IF0gxwxOuVIM1zd1XZ7Ktr
# DATA Kkhg4L37gMddPvXTcQRTFxEN+gSsCcoCaH//eiJl0cjZFe8Sbg6CKcgcmQJwpZMZtvOzZAJLNfcv02CcEUaAKpIMZgqQwdvAMAwk
# DATA pCppRMscFEwvD1m9ku9XQeYxweIGRja//kVhlmrvwGs0Iq7iEoQ/iiqjzQl5AxMKE5QE8FLGoh94Y7IgNoZcCJkr9GDxV7X7GOsh
# DATA a1KjFHU/7HT/5MWpv3v0zN87Pnp2cHZwfHTqefWa/ww47ZQ7hmYbZxaX32BhT0usZtdS83twA2JvWkfeAHacgbiPA4Bfi53NcQLi
# DATA fxzciHgLZjPanzkV0lMqJO5SWOwsniSIjmWIG2sSZK8F9BgUW2LtNuTIjPWIxMVpCwq+I14DYo6egtz39wMYSpqw+htFsKVptTN/
# DATA A0TeBrTakBfibINQv4GrBioAiKENYrFDlERRAjt8CfNHJSGdXwbT5GeBQvhZ6m+wQIQuGDJGkjIGRnMQdKiuRcGMVHn8MgPZoRYC
# DATA 3/FQ3gFDz66IRxADYtGhBLwRzVXBLmCcJYgwc+QLUy9+A1oxvccMxJJDBBygQnZsIIBbG3xDYPJAto0TZPD4CgLPnzaGAQunDRrY
# DATA bkUawEYIUnwOLfCXDUFEnAi4INqmekRZaKtz6tsTRUYeC4KByc6CSxDOqziOiEBI4WKzA0QUiwURTp6NuZt0OY5YaUWtJwI2Hy6A
# DATA ZAEKpb0k8HWcKG0BFmaEK0G6iZAaUjnsT2xh1gc2QdWP34QxLHL8Jg6XC7HhcFd7yNBAg0LyEfWJxS+o3NcBK8W4Xi9lnkgEoJKM
# DATA l8AWNafwHE5RpsmmRgbbbAN0ZSXhteojooZ5P+uHKDhRdwDVBQwe0sppqdCuugaWgrIyA7thPJZ1AAxdx3lCx/2JOx1pZ2ZNgDhC
# DATA PMXBpWMPyR57VYZDOteqPJsFqHzFYleReaeMyYBUR+hzni4vr4D/a4yKSOb1Bhngg+k2zUaxSGxWYsWQZvgBLyzJ9CjXMXdPP4wC
# DATA kOGA69k4uAVWsTvDSc0TXKZD0pKPUjA7gWUo9SF+s0DioPmS1SALF/B4U+QnhG/oaJJM4RuQ2HVC0tkbxcFCm0+o2uuRYXcH1tiG
# DATA 1KY0vlbxvQUsEAt2wVGwEPWCpg3ydY6G6S3JHcVx/LIQq9CFPQl5IRF7T1ScSFlgiq1mxCIZp9QH9WvYsRIkDOkVGEoohxIQtbws
# DATA vnKEGLZ9MEK7z1oHkKMZWQUBDJsRz6RJosoWkHSBdZ4RMzbyJfBgty6rbFYzxmFh0Jxk5kI9TeJ4kfH44RyezlnBadT8U1bj9kAT
# DATA Emm+YWl2G2x8O2yIBT7a1cDZ4PHE4e3kxODtaG9S2gbJAsXQ8fCnMXFt7N7sqmk63RS1THUaWMz2dBEgw4r8A4Uu87KFQt6HzIQT
# DATA egY2YRImwdjLVA8RKhGslQW4JdNLkHGoPkuDzB+mEeyjdNVu0QNlSktnHCD2cbuHS1TgxGSbIBLGYH0vwVRCnTUWAzAj2w32BVk/
# DATA wSSFdpYFhpMmfipsRXWh1uf0NsP1PUyG8wAZ2QZLQ+HERmmQvalFhshST8tSaoUkBEpfOo6F4stBBVEnb0cKBVNYFOAHsjbA3cLX
# DATA wSUz9hfBTwEFe8Ck0ql27bEeKbzIqAAwADX3rOa0t4cVVt6ByqesVzE7VWaABlj8bYDIlXFxywOZgT7NIizwV8mGlouBAw1CtxU5
# DATA lK0IEWVAkPwwJg/iAah519vIQbEhRINbLYVB3wBcQqiwMbApambAcACZoXrJK78G8z8eI2OfRsA8MlpjRg2ooiDlFA6UdSjGGq4A
# DATA N/bKCZLBbQWlME+QGbZLFWCTZVXWRHD4ZBzPmQ7ZvgM91bgIuR3sIbNlea8BA1iY97BP3NxCn3spsIZslrInhBmMw0gSt0ciKUHR
# DATA eOzljctpHCunI6nuixgxDJt1PBbSGTGUZqbEnCsEFpm11mDk0Epttw5PlMmdsAkccrYgTwn5RtMxNEvRptOaguPZWIBaFjOZqx2n
# DATA ui1lXn6zEkp5IuPN2XI+w54XacoKtzxAm9a4cdAZqjxyinKV68RSMgGrQBGITDa5XZBxT3rmZXdTMrQwq+dInm8C3BRVv2gdPS3w
# DATA LfVBG2X+KBmTHpWlIcrxiDerrCY/FHenoJ39i3F+a7HXOgLhJWjjMMPtNJiwX8QbJ9PXyLOXQ40apQto3X+tF1+cHlVPCdEh+uwX
# DATA yQR1jyhYBMpLIoYpmbBMCiOwUMFSWtzE8ZSR7NkwWB57wG7moJe3RxFWicYdCtJqvvKkzjMPva7zWG0CP1guUgBYpseW1+rIznAe
# DATA D3cfJO42zXM87cTMgomeVbPmfxZkwJFeauMDjcVdsP7Yq+tfUqwgKlCXiBjVY6WyoR8BZcyKx/el8oUimikkATO4Ttk8UZob09MC
# DATA yc+z/BDYfBIvlF9FjR+/QfsmQS01AE0BHRjkj15Ox8kkwT5cP7HiKavWnZigYJ6Ars7rofxfaBMZW5HMUvlO/lMLHJJ97OmVntiX
# DATA NSU/IwkUFHTwIVskC7AJWPM2nefnB2J6mt6ACXzJzu+5J2uCft4g4UCAdhTjvrgOxiyVM4PS4a1r/cHyfg0mJarEaNtUCS2i9bPx
# DATA 6gCVmRgCmLAYfmFFWtuttsMIxN0YNaJAVkKF7gjCG/QzSZgI/QhAMhTGUdCIgp4bXHw0maawLEWCYe6LIcqr4Fr8lBM21lzdFayH
# DATA 8TKDZRizXQFwER9X/lCKviCnA36YjJnfYjvj/0RmLI4hi05VmAY9gLeEC0/Rf5Y3GHA7apOOXCvIreYJ62QiFxjDnph/xLD0uhFl
# DATA kLS5WmqnuANkbtE8mao/WWYo5HBlbEzAhqAFGsZXwXhUld1NP7GvIUE3LXsDEZQqbWOaG00dEHGVDMmFAWinDaMMefaCcejMox71
# DATA NOLITBwoJxN/dEI+eV6vq2TGggferGHsW2FNXBrQO5N7mMzD5QT1ftTonfA2Ughq6OLzjB0KJeYC80Zvpe+fkoIoTlI3iv0UPS0k
# DATA Qhp1DwmLogqAcAy8ZcH8FsBr1ZCDYCQM33/FQSM2vk94qz5H1OyCfNrcI4CvUX2EPg9pIx6lzrKh6ATiGKJcBs020mIeNaTRKGYP
# DATA AAx3NU3H6SWKD7AgAwoxGPxYbh/Y7v5oOQbpPSaKgcleyr6Q9mj4gNLVaCih89XBy2OLYSzmYPdDnxEYrxzuadb9Z4CCyRBeb2xt
# DATA dXE3ecr/TS5WRRyKSGN0BzGKQgcJMCRKcTUHHRzmjUXcwOWQVY6yBogGnKpEA2G5yHoAoh8mIDnygzgY89VovusW4dCM/Spae4x2
# DATA ZqOgpM7DhEhFGHGBUCTiRdmMaivoofmtyQKQnXpZOA6SCc2EAvQLEVQkvnyTpgAIdpzttklFNiBr4PBzPEWuSgYjsHJUtW2FlnSR
# DATA Km9z4qbJnGkMdmtJkCkz09hcWTKvGJuwdu2ab/brlyqZZI8dZkbqyMrmsk3UpEQilzJHgWGBouOnCUfTEHGwTZLlpJg1T7MZmPXp
# DATA MhtTrotnuangF4nxIE3H6IWXlJh7nVlPvddxPMPVQu81blb+nRmLVvpcNQkVnumth14SpZBc64hLJHY6BpPmSukWxtMzgQomo+ge
# DATA AAR/wRAs1JCjb4Ae5VN7SmBc0sYBQ83ED9b4uKBVqjzVrp9bLyOnQOAglJCBFDVN5TOKH4NUe0lQdfDUFsB+KPAPu282S5HZzY0b
# DATA UJIMOLyEqu0oRv23Y5PZC6XJiQ4seVQF9GZ771eUUtEt8m4vbVUnohU6L4l3Rbm8bHpVjCH2tEKgFrVdRKsStIol8DKS/AwjuLY9
# DATA L6iQksr+PBTrISDq1nIdFpIioVmQ5CXisQE6YPcPhhavMfckwowCzxt+qzEoA8yEKYtMBd4DtiRmyue2ghuvp1RgsfLIEyTQZ5Kt
# DATA YB6gkaOQiou1sWZrbMDEwgrrmTgnpZUS8we2NtcWreVPW43WSYwPfYHQxucYPYwGNJ9mWZypoGxgolrWyzcgg9nbjYFy3thVe5fl
# DATA RLfmAR4gilAGzJaIqar4AUFqCwMxriTfimzJKizLZTCPxhhBR20ZvdtXuB3QYU6OwDjKGx4cgZ+mOfvJxpuyMo1CdhPcsvfQ8qqA
# DATA mg8mSYLExfLV6lBSpigLK4sBWObKwuIjdkpFFf/AEnZXQXZPMAQwQzyHdV4OT3hrwyJPERfiB3JET34U23NM5M52kBrBXzsCS1qO
# DATA NmgvAZkopDWTVk4ecnbmadnu6jxMHYxjhSeJikXxDLP6pgsVuHadRJzgA9r1lEM3pOg4CUqOYkJc2e0BABuSv11FLJXThdWDCUY7
# DATA UApov3kVDTs0STFMfJ2OlxPJA8kWKWYd4TMnPKjEtxXunXobweUlki3GURMFqUERTX6ROZlLSkwL5J5yb7IqRYKRs0gAAEfRSVf6
# DATA L0mqojeMYbMjSsQ3ZSLsYpyyyYHhoCmZVkXLRxFz+H81I+NxDIMlp+CZjYccxpb4Jhpp5LvqCCina0vCI1AvRAg+h6UplICuK6PA
# DATA lavlFrMaz8itDHgsIr6zVnxZAbYJbEOgm03McCNuVuivyg2WV0GYlqaxEYfAYkQQ7umxcg5uEuVgnIDMIL2KgmtXtxnpqizNF17Z
# DATA eIytpwV0WalKkk8wTXTGnFfsfEvesF4R+NFyzl4t1TN35oXAl9IJR+6JPslbqtLpiMtwxicL4n+zOQbezRwt6SnrZlWfeDjrYCA9
# DATA QcjjfsBEw9s4mLPj1GqSeZYPSKl3M5Y3RMhgvBMmLLWPnTvsWCDwQehjSAUjB2LsKbkrwlalvVmYkdgh5Z16Rqm9z1vKMtleBE4+
# DATA YChEu1nr8qsWr7fHiPUfvd5VFYck3Rnk7iTlSLt4aWAbZelUEjk4uKzGQjvGjhwkmWc8TVopJYrBLFuTSieK+TpqRmV3JY0wQP1P
# DATA FH/WqYRGLc7oWnP28kh+hLUwLp0hVHaWYhFgSqtSObdkDGbKZcMu2DQMg4z0JTb7MDyNMQE03vE30pI85a210rSjYpBZ5unNoG01
# DATA T54OlarWHbLGsmbjDsXWoS3J6yBo5vgGeb1BowD0ly/R8qetwpTBOK+wgsfYMv5eN0GyeEHFVmHff3CrElTMjzwwrbA3Ws7Zx8Yr
# DATA zS5arcGICu5bNuSD9JSzJi20UDIFB2sJAgrdzQrYXrZCj9W1ZOJJThxvT52BKWRcZs8K72fiUYhi4w25rXic38rMKbNRLUlOlrfY
# DATA kods0qIBkky9EBil5U0FmQ/6lxbs1syygHq8UYm2o4QDa96aDXDiKPQ3JhMXFNqMUkWKX60KrSOEyhVon4yxbTk3Ex1YuWLpJqKb
# DATA IYVyHDZz7DLUPOK1u2BJ/rNZHM83F+km/uVEKJ36prBJZwGSKVvXHByLKcWC8VQQGy6Kl7m+sjkmVzNnHBFDl+WQ2K1OOKZdIA4O
# DATA sVCtbR7JKQLUxYnvA5FYbjkLLNTI0W1vuwYSiUngFLVPoXjTIMk7QWjgXXobDnVAN3LjCytMTCfioIMarRyUbRsEiCUxKWsuW05Y
# DATA macmyqDQmT7eAs980ZxhKcgkRdsnhj1jJ41gtokt81RjkHPBBKRh1UuRWOE5WLCRCuZkRkqpCKoO/JLgHHNv5gwE+WjRAIdNjtl/
# DATA mDCHyji8hxplMpV9xcmCalrMSvKTrXpRuhwuRssx5+cbXzwsTDq+ZiyPgmtOsSeNICDm+DyXQ6S1By1WKFvJSjJC86LqbziIcjKJ
# DATA vcXtjPS1lDPIgLh0Kg0QZzgOePMr2H3XyFdR1KWc4Yvzg/s8CdoYAZ15M0knuaYeGMFLBSUvUfwGndsknYiYZ+whB8DpMIucfEHA
# DATA MMtGq3SFaM9BrhbL6oPMcdx+i4Aybzwjy1EYR0vUaBlV6GHVAzC4yyl1TTIcf4HxJFWPPPOkBSCNkduPnU2xJO9Zp3hoLp63ccC5
# DATA K2yGHhBvos8qRcbeYFZ+3AQmlUZZFSkjjCN0l1cxB+AqnUuGtv86vmXkMqtLTN+KtRKCJXmGTHXOmVk9/ZAV+BBUPpoDIHIfr+Bo
# DATA DR0qy9brX7EDHnpbvGyJqXpxXphI8A1s9CWyguWUOKiops7JDWZYnuKQeKIt5dQ9WC4MPjATYFcMz4vTUyjUN4zJmHajJEg3Q0z1
# DATA wINasHoHIyewNF1hkrbjUjF7sbZwMA502XkpIzmMxyaYjVuTHWNp42G4RGsp83RYj0VfoIaydqHkToxs3yJ2aejSc9YSkzskn9iS
# DATA a1pFkwyjWbxY4iFXpVd6bLVS0ka50FHoQpiRSgjfQIv9mSTartH4eN6uN1ghlRx0w9i2Oz05jbZuh+GB1+VCHS0zPmDtTSG/iZfg
# DATA iV0WarjW05RDopZuB28v6KAqB0tQibu1d1aOIuWQFGvPDsYpdU0nXNkuSo+oTjpkuXFy/KIiqTs29JbFs27iqxlqgZfrQu0wuztl
# DATA WKNmSEnYKqpC5LycoUuWswQkLkL71WwZjYW5NRF9YlCoqiqE5K0gR9Ny8lCnKCK0+RJ4SsMXBT6KySlxcxVPVwI0yKTi8UinFKgg
# DATA X4R8LOakIJJT5nicpaWpgQCW6yQdIzp4cssxp6whs16kIWb3jUQMm6yyIJynWWZ3RMkK9+wD5ghrV1lpveT0smOBhRuHT+HQy9pH
# DATA oY7UeeqYPuCNzipLdMHP5cuuT5b18qljYnfS6Mr6A/ZMvBBVQNBGbhBgQBPIMaKI5RSDCxSIRiegpAKI9QS46tX8XRPXOIvZYblh
# DATA /WZCBXjoaR7b6SdI3ZInvOI+1BGX4a3KSeETBHykjXLtpjEfcJnHStiZwFTNKwZCTo5J7EaiNCqFgKNIKoBAqiNwAc6e4KNcmCvF
# DATA 9jaoynx0xE7Stp1KTl6CpwQph2zYz7ZyvgfzusiQDgph99irrLKz7exRHc1k9xs+kb1H6ruJzHiKkafqfC73zUGfAiyoigCXqIhw
# DATA 0r63kiqBCWQseNS0i2ewJjWEXUlFSSI4iUAOqPPBC2Cbk1QSR4oHUTHeYCHHcZC9kYsGg9yMNI8c/uU1NCKoU34tk68qkZj0RsCA
# DATA 99BoA8sJrXG2OG7UBHMZzrWKSZIjJ4m3BnzkEMIMqxJfFQ8H2UhutMfNPKMwnCpNQB7XwiwIMxplLy1wCenshUr9UiUvUjw3pLit
# DATA Tdx8yESSwDCnA+AsAE+vIWXGi6psRJCB6IqO+VKyGS2c6rtyL5Nw03XoEQcWnklSDlmOKhEBY0YYR6JDIYlSGrRfSaXwFoX7M7/R
# DATA IebZ6ObHfor6JDr6T/QxSjJN5tdaUJmDKpYLmMNXOu0DLDRCD1C7du1nWuE3+XZz5QNciVd6Eq9UEU1GM4e4ULcI2JBOFgxxWMEt
# DATA rjO8gB60TeVIWFixy2SqjVZDmdCJOTnKz4pMGLLZNPxDPD86f0380rOwcUNH0DLLy6edKgxAoEuYMPhRBRZAFlPOorGTgsQfLqzy
# DATA R1D9l2DCHzj4nc4tjGtbWwHJA8QVTJAbM9IwgIFElMsYm4NJgtPhDD0xI8hdPwEawqc8ctU0ZfNQ9DnCRcbjjWwKwqDwZOqkihnI
# DATA KTvABj1YeAbBt252A/LYzJmeX1anQnNLBTyxwjuJK9KQxwCPEiwnInYJDEvbzqmRqDFQPp9pI1KPk2AK+9SHYkGxSSn/2mPhVDhh
# DATA yWpn/pRLxcpnWJCkRUcCaGTIkTbEIe7pVEZSSnDGsqfQ1lcRF501alzbSiS6aWwR5bGJiaJkcsIp4myjBLLNi9JtLLG6NnMrYNNO
# DATA qYigM65OxLBakY+M+pjOSKFGsVL/ScPn6Q59q0PSB4qKEPBRDCef11bYLLldJBIMGbozt0LV9qlPq1qVG6+mlK0CqNHOouzrbAlb
# DATA 7FoSVtbBb/wJBCyrpmmB22WdLk+z9UilJpmu08l0SpZ99KZKKRSAAMK/OABWyNatbcCbQV4nQ0+ICaN1IdGTtxJ0cJRb0cp3VxKQ
# DATA rL2T5ndTVSlBkmotIVVzMNRK9lF6ki6NgRxuoVRmo7Y/9dhaR/K0Iw0yWbH4QRQAtP0amRPJlP0GJguCzk3pMw6mPlBuzeS4MY2P
# DATA Yi0D1VdT0GpqG9qvqFDCPIAxWScd2BjXo3kyGldLu04TsQgpL8w9D7QQ8GO7vJJdwkPtdDvGTyxkYdUZWT26E7MfBN1PATybXTns
# DATA qoEOii+slChStTGjj8uAkZFcqNItRG+de7pUG8c1LVdyXmHzyY9DXgA2VCueVho5SCueW3J6gWExLtT7nDNAYLOPkqmLQvcgijmv
# DATA ivQa8BH3qskxks496RwLF9G2xo0zklghtzXoACZExQksnYQ8v1imjA+1dut+RFrKaCHrQCcIhDxfgBWaEs6dIzOPQqFnodCa0cqE
# DATA 1Bs0jyTOrJl4D89EKjolrA2MkjnmfySTWBsORqAJh4Gu19KLOvPJGmbF2FxeHlyTKh8uJeRnetXYbdnY9SRfAsCZaROXgUL3m+EL
# DATA +Gxld7nOFu14M/sR8aW3FzpnpU4EakxkQWlEqDQIPQBNE+eyuo9ZztrQUF/kM9NjR5LKsLAX2lr/qnVEy/8L0JXIgkx13QqsHOSU
# DATA K1SRf6MBOrm4qL943laNvHMzOmaDeY2iakpg7ws+e+Wk+KvcQTtsEYRcwiF3JgoEI6d9KCDRMsDTaHaSiHVGb3caArcMOCFZ1+9Y
# DATA TbkjTzupwxIfCFToCWBS2fEPBKI9CyyBB4sIEWvXlKGM+0DjyDpejMoERTGdMjh2mi3yZ96LbqJtkdzg7OncYcFYzgmzxccFYKxd
# DATA L0xcTpUVLIJbuwsdZrrmCx+RYySvHINkYhM9QsSUwcHKjufyN5TsilrxrpJ20kAU52fpDdAyFgwFIlOpJfAKlUjS/GbNuSA32uHI
# DATA U8WdMkuVXbURtdFQlaOiVa0fsC9YVoQLj9CY2ZJDBKRrOUh19wG6hKWICoYM1BEdPjuYEMaGt+5pHEtfNFWudqf+BvrY0DwyUZkN
# DATA 1uztOI2OBPEofJiQyy7ZZaFY3TKRVdwoY7KxYs43BWNQtaH8LlY0VvuYxPNLphm75hRxtXUblbOiOYNX5UFN/dXZSUo3h24I0SAo
# DATA 7Lki67UW2GYcnPOBqam6AWbL4OY0XFzl0nMMhMPftyU8xBZHdNKPHScUeARrAVhzxIbAchx55Ckz6hWGKpN0San3rGGBqjxeIlxy
# DATA mi5/VmBt+MyegibWNTChAuPln1MS+yJXbVQOp2nxHo9GmOCUU5LFnkaOU2AoZSoaJsfhdDwyd2AchTydyl6nNjsFC8T08+zxzW7F
# DATA esDz9DYYS/wqtdLT+KyRgcV78OC60Sv0jLEGAu5uTOlianUTaCncs8nH9Xj1KXuTvlMwBg8+LtENgkGtS2Wqe5ZaLo0No45MhKLK
# DATA 0ghYCmexVE2mIFU9Dsa8EREzc+25skuT4TgmDYnOTjQaNf8ljZ2pomdT9hCm8w2VBJNTEHE3aW8r5cEXHYRxBbNVGs2pXqIew0h0
# DATA 6IqFjSc7bZmZyngm+V8lDAiYsA9tqHX5Nzk14bQzpVlshEvsCPma87MHwiaOrOoQY9u5rDuumvShMcaxsGClqDWwLig6WalXv1aV
# DATA fMDybRSos9aalGtQ3aao2urjyt5qUvEoTxbk+OMzvBKsyqOk6qHXRdQ/FSnmqa4FicJBVIYqpxqpXV906LRgbN7Lnu02pQmZ4iJV
# DATA WcZ0vGHKjpk0B+Uk9WSJMnUqmw5YUfEdRBq75DJqolNJHXcABQEcmbnPhxANzJbSFZDnQh+Lx6p783GE9Z00t9nkCi6OYW0xfJcE
# DATA 11AgKhQel1qg/ChcSdngnBFOu5u3tilCwtUS7lFDeHSZ9jqyQDeVOqWIOdLMOqhOtBJR5FvacKfI7GF6q1wgHjSNxffEofBkwb41
# DATA OUOFgfpUDBUucEqZQFTigaxYCmWWdeGzqep5RfOlWunmHR7vOp4GfPiQypQvxWPPLezKhxVkMqm/Qau8IanbOccIJxqwRqHLM0p9
# DATA cM70XjPblXkpwrCPWlO/q9lGOXUVC3sAzHTebcz69nQFUD6RtTY91FYRVOkCN22X3PmerpBNtaExd1Gd3I0ePIKj88QDz5Ts1YPk
# DATA jgdowUwRf7e4LzsSvIUOcaLj00o/VYeh1swV5oAexdQkJptkUQzSXbKREWOdSrZHKDVEUGSV+abTHS45sDGcZLavRVfQKrf0CFWb
# DATA F3mP4EWrYX0K6UdCJ7QlxraJpO0fk1qPVfd+nCcWVT5P+18kOqLLxUhlURQJytTPkZYvlTmspGFvxXUtBTdZ51KeFQaMD8kVnSP0
# DATA 3DdZ7mjj1E69SPDoIggYTqJmTUUFLj3pwJwxE/8K6q5MDuMkvo5NUgTtOSxAPc+WASdGsZoMk5zGTolOFKpjN7UNA1C8zMzXrNPq
# DATA tilMlhpmcS6VbQUtxOatrhjJdNSaon9FPIjUATs/N87EVC0q6aLVMl3sRuXbatiUqPB0oALnqmrO2ZbRiu08LaARSsBn8FEaOC5q
# DATA JmRx7mCxKHMWxB2C1T1ydFM8WR+/JxV1N48WGGgD62LMExIm6fyWToAWFWrj6BuXnIO5WZk8nJld1XVIsry5wrp0ZkpMmYoArBEY
# DATA wyaXKqR1FpMO5KaErrc6rEpHpsRr3iAWjw2prMboRZFkiFOH9qykRonweRJDGqLeKImc5sgf+cPUvQsMoEkAIQE4C24nlHOUmnCB
# DATA jODUTZCSKcqHKqXqbjkxXlhKrlKcPV6+b9bJqqqItmbTxrnKXET541b2hnKuVum4j00+eWZPFTJXeYJ7as1hZzqRVVJpypzHlsRy
# DATA A4RY52mmagNXWHBgkAHgoON/nGg5jYqG1htU8swzUTrUceRM8UOKuRZsXwmUIGwxeQQirkogBGqYmqcPWbo4wbr2QrdV41dv9v0X
# DATA wRxWq1mv9zjb50qXNrWce/qcBBU2my917E6MZyt5hsxhTENMqD6gGJPmpouRdsk41awlfQT4mlaMh7Gbv6gd63b8Uk2TSi01mjX/
# DATA KPVPl6BdUENY62OqLFbyn/M1H6y15erOsTMikopZflnZg1RWbUkVSzhUYemMBtCKyibDFIYoCXVKvBqiKJh2qyqtARJRyOK42ge0
# DATA /l0dRkCPj81iXMGepXKAXx3gypLJcrwIpjEXyuGMuZVKUY4DQJXzUOey0CdBUzeviVhZ8bzbjh4BELh7QAU78k4hxQ0RteSoM1Fu
# DATA dX6Nouik4YIFj2U/lOVGio8+yKj1HGu3wlvAWiaWqPdyCZFyPkSuZmKfn0bbMCWtL3UuT3CwpE1uCiWM5rh9OUdSZYy5h7ZMjZ1G
# DATA q4Z3fKUwvyPRsQ9MpfGnmGtttM7116h82xw9wbtJQ/Q0Uog6Vk6McBqDVTWcrVt9k46ny2lY1e/nNMGxOYu6Wiydsv9oSBnJ02cy
# DATA yVazyq9X6EQHPeSLvKz4zbpimlqAqXmwcqc83c61I4XHTB8+Jm0sKFL3dCFrfQg+ABmly3fJqdJAF7XQp7jl+iIp1FIIDDNiu47t
# DATA +nPvEn21D7brizc86+KNNVekqIQi6zqiyNG8OeNDeRy0r+HbEqQ2dPIFaaavRVpimZKVGJnSlJx7OCSPufCekXU3/PAZQzYbPFMU
# DATA xZTBtatf5G6ykCNTxTnqlP1hn99wyn9QTpg+V7lasEUlXpu56kMXVLRAF28hDZ3O/dq5U2pPPQIFyJPayJNgheDlL52LrhyHG84V
# DATA 5SmQmxQ6eA6WXCRnxQJTdm0ufcllXdbNNuLHe8zdS8zOMTaIKIO/VNMRUGB35xEC0H8gVQqxcNQsmSf6OLakr5pLihCzCCxnleIL
# DATA ER4bwmusPLmhhYYAmgVNYyI6G8i3+VSHLBWFAXq4DCzppkgXS5g/kodqMV1iNUWdLujpcwSS/quMDZ0vzi+4R/aKEeblELYhux8P
# DATA vBh/OmtNonotzH4jaDh7ntiT5UNcc2WQuHRUMp4C1NOAzlVlOgcC37lwaZGnIc/Q0GpSpbYMGV231t1KPLwyKB4kJ5OBGF6lKgSm
# DATA +iI3pwbTKwLTInXWJW0wVxYTaOfNLd/HB08iddfdaInFmrz8XXIP7wXsSY5tVHUxlTe3pUxcd24CoRuuNyiz04isSJBSsxgv1Lt6
# DATA Q3mYjPpySEurFHw9E0Tspfjn7Jxbqgkl2duefebDKtUOAtV+w1JPc0o6nlKXhPi0IGeK9FG5m05Jf5qUumiSSBx0Zoc8kf11avpw
# DATA AJPUV3I8AJneF/sn+/7BqX907H+1e3Kye3T2tf/8+MSHB/7Lk+PPT3ZfVP2zY/q+/5Oz/aMz/+X+yYuDs7P9Z/5nX3u7L18eHuzt
# DATA fna47x/ufoX3Qv1kb//lmf/VF/tH/jF2/9XB6b5/eraLLxwc+V+dHJwdHH1OHe4dv/z65ODzL868L44Pn+2f0PVbT2B0etF/uXty
# DATA drB/inB8efBs34bJ39g9BbA3/K8Ozr44fnWmgfeOn0MnX/s/Pjh6VvX3D6ij/Z+8PNk/PQUAoO+DFwDxPjw8ONo7fPUMYKn6n0EP
# DATA R8dn/uEBzAyanR1XETWqreodgYH+X+yf7H0BX3c/Ozg8AHzhnWHPD86OYAjC3S5DvvfqcPfEe/nq5OXx6T4KU0QhdAIIPzk4/bEP
# DATA MxDE/umrXd0RYBf6eLF7tLePY1lz9mCZcLr+18evUFrAvA+fOUhBRO37z/af7++dHXy5X8WWMMzpqxf7gu/TM+jU2z089I/29wDe
# DATA 3ZOv/dP9ky8P9ggPJ/svdw9OEEt7xycn2MvxEZJQt8ZHD3RA7VDluyO7OELq2f8SaePV0SFi4WT/T1/BPJFCfJdCsO/dz0/2CckW
# DATA PXhfHQBQuHKaKHwmiiq9Ag8MUXwN5HXsvzh+dvAcl0SIZu/46Mv9r089GyOAY0Ouu58dI1I+A0AOCB6AADGEa/Zs98Xu5/unFlXg
# DATA mJ5celz1T1/u7x3gB3gOtAiLf8hoOjqFueKywg/Sib8L64s9IGHyGnqvYBMg8R0pooGx8Tcb2LIZe5Ug/cPjU6Q+79nu2a5PEMPf
# DATA z/ax9cn+ESCK9tfu3t6rE9hr2ALfAGhOX8HuOzji1cD50vY+OHnmqQ1GNPt89+Dw1Ume6HDkY0AhdknEZ60EtzitVD1cfP/gOQy1
# DATA 94Usm+9s46/9L2ApPtuHZrvPvjygrSjjAJAHghOYHfUgeETK69XYgMTLPzT1na4cUTJSK3JYnT4Jhc3GDgmbIxu6cAvnaYsTYhiL
# DATA 9jNOsaAFH17iqsqSGy+clw/IcYK5h8phfMNW0JLMPTJuWDuWnoIbdXgI65SOUz7zi4eb3tBtEJmHftNhlo6xSgIVjWblA1Xu5DoZ
# DATA W7AX+OUcs1clIztnwsxhFBcR5lh7litEplMisKoDiHm3sC2QHy1n4Q2KX/C1VLuEAc78O1OnDr5GKXYE6qj0n+nwo1xNJDdHzuw7
# DATA GLiSNt04JeE1AfKSDq1mIIpTCd4ts9wh4aqE1bIFF5PCDM8rCsfoTGEJqSYLz72SlpWcWN1LzhdjWNcuW7dP6+BkZs4inEkqYRUz
# DATA 7gPxJRu9VJ2K03q9Sh09IJMoC0Y4MYRXvz3RF4su5AgOZZxZpy/40hmMV6oa7ONbj5QpcYZbxR/desvUE3WRXZEziJRqVUSPbJyN
# DATA 0FxdOWYjFq88nKXk22AnlSp4NFrqorY4mxFqm4CTHyIi6V1VLs+aeymjk2TS7XCexCMMvAW6dpTEVmo/yl00/0Ms7vcj3/8hvZ6q
# DATA U5g/QhMvyVT3BIe9wNv6lmlnWZOF79zK7CWL4uDzYzTdIHu8Il5VJsmKwW/ybeZe2T0qXFm1UGqr8zbT0zdtXWEgSh3SUmYnbB9Y
# DATA OTbXlaKF/F8pW0/t+4m5H+UkN+xm5OX1JcDlOnXJN+rSaRw/zviRO+zp3nQ0dVVWoE25Or3dTbR8sG/Pqf9msMjGHFA0ZsXE/g+v
# DATA FotZtv3kyc3NTe1yuqyl88snKhPoyY/oCF9GhoBTgQZrvTB3pCAJX0tOBfvRJTxPp1jSCy84CWaY1ARz0/kZVj3GMDAXLTKkfNvx
# DATA PW5KT9/peGsQxaW83evmk4WSjixDdOkYvtWbszNVxftiL/jcpjzoIx6qUAdTOd4xY+51Yle1qlAc+BvqKi9ymfE5uTiIMg0DxxiB
# DATA iV/Hno6CRTpBnK/g4YLyt5nlDZfynlJgjm560qYcSV5SMNROGMaLhWQ9mfO66gKmp0QD+vhBSxmWOsCaLzL3dQ7piEbCVAyIS28x
# DATA s0Q82eamBHW/XzyvUFYd2n6wNfn6NYpAYjUoroamuKHRhTZMOoV1tbt1I8hzndvg0icSvXO9JGsy+INYnHof0Q3QgAnvwd3wvT/8
# DATA +5/kH9ggB3v7tUn0exyjDv+67Tb9hX/5v412q6E+y++9Zrv3Pb/+XSBgicoVDPnvdP2/7+8unMvT9VEszzuJJ9MAY0FyQpuPOnMR
# DATA UXaHjtPFAngvZnNP47GcA4tQTlO2G/nAqZcb0i6nkdS4Il6y2arVNzGM+dScdVFaMl+aSyUnWIWRKzvkZssaBS5+Mmdx9VpXzkJR
# DATA tZxJqtoLGKJZq2tvn5xSw/75fRgbVVNQBhd0GZDpI72ZgmW+t3+EispnoLBhDnY6Dk/O9pT6TShRZe7DW1OSTwHNQTSA2eS0fHX2
# DATA /OXhUwmCUFYkSH5A3JOpugPzci6u5DNMQtnkJBQ9CpptdJOEupqK7vJBTKtFA9nzSs2fAd32FbO+BM1hOawBEp/M1Zo8GQbha+i8
# DATA en8rWEhM6H2o2ZQKixY0+cnZ4ekTXK5NRIfEYvB8D92KSc5dLMHPZCOHbu4dyX53k94t92v1Wr2iUK0IrAb2VWboixZ1b98qv+CQ
# DATA HNNAjKbLv5P9j/dSYgJVLfxp9m/D/5v1Tq/n8v9Gvdns/IH/fxf/nnzsnyypJKAqbg5WJadQEGsCe49qyR7zBZS6/sdVACZuhkV/
# DATA 0XcV4vEuOmAArPXjJ14J/TJ8Lqv0lBKSF/4o83eUnlwuIavYHmWlinoczm9noH3mm/DPptlb/+U8ySbB3pjrs/A3/85+8QmYyk9A
# DATA jSV+NACrHgvnPfnjGTV9EtKbpsdoCO+WyxV/50f+W8+Hf5jcy5/wH7eSG9Kh6RFF7so88Kc17lXCzp/WuPdPa2DeJItyqVaqnNcv
# DATA /E8/9esV/0c7fs//1Ooa/wVRMAPLY5vcYOVHzkFe2pxdlio1huTlZaXs9izAi+vwdIFpa9uUIgw2QS2eXtfQw/zZ7un+4NXJIRbH
# DATA eLPtN6v39HEGlka6XLzAS/uybb9RH8B2BUMDxGPuUYsfOX3dVWH1wKyJJwHPFkYtrwOnUstitPpeBmiA1cCAKpf43VIF0Vlid1/J
# DATA v6uYUe78bWL/dBP7U/2zODSn5IY0xFOWNa1wyzuwsxegZBgkoll9Q6/tz+fpvFx6JsxSTuWNVYlcrMaA1zLS1rn17XmUVO/eXaWM
# DATA NEcFkveu4vA1dSr5yhkP4b+98548YeVEiSwOgEf+6Z8emsp8YNxTgYmAc0npKAjlOHOlHF3bBDpTIVZWW+CldA760zEV3CMHJpjz
# DATA WMs4wYtwqLQz720SiKa+/FPsC0/HRHh/rS9XavmTRFQWzrTiNGiwy+VqG10opSa7zQzzQr2Jm4qRXmrWm936VqPRrLeAfAbxPBgE
# DATA Y7TrBzqnckCl5Evb1joJLITUbDnZ9kuNrXorCob9ZjBqjZqNbrPVrLdb/U6v3mt16s1+d9TrNRr9sN8Nh/1hK+o34nrY3OoEW1EQ
# DATA 13vDkqEpdXJW9Q7Efe6QdakdRr3mKBrFvSju1OH1oBNtxd0wDBrNfjPsN7v9URh0h0Fvq9fuh/UhQNRp1eOtXiuMOlGv5G6TUjgK
# DATA Op1e2B0Ot0ZxOxqFW1vNKGhFvX6j0Rg1ekFjK+o2olELJ9Mc9VutTq8Js+mPmkEzCDpWfxf88a7q3Sl2l/Gt7Tt4NGEZI9P7k9Pj
# DATA o1pG7AGot0y/V/3yoOpfE1Nc3M5iLJvh7+zs+KUhkuWiBHzsurZImasA89yGxmoIpB97AObhtZC891/AQ9jKV0Gz0wXmxfVeywwV
# DATA j12p1KLkMs5gx1/Fb3ADqfLM6t69ODqMQQvMFKyzYIEDnl9UVQAdKOquIiSSjHxu6P/RH+nJMGw4Ia6mW8KHH+3OQUetJRn9FWjo
# DATA gXRAJS2mIfYAvECefbZEfxG8xR/UJBwCRaDOc4hGqCsXAOoVoUTgqBi+hR6dMqMUi5diWjC1qWFJbj1MIU7OoQlg47xWq+EwVZ+/
# DATA MyCa4cXjLH4UcDwWvybclF976t1ZqzMG1UBhzeDeQflHiHIepuT/5V/6H9HPNYpwZF+Bql8uvYFt39guwdRkKGrCgzM2hrdYPmfH
# DATA F8yjuVCWftAQKnfBDCgho+62FT4NGndy9DgJQk2PVUc87r58OTjd3zvZP9N0SsBtQjc4gc3rRknTqjNOmMzQsZ8b6lnMvyfX5VIQ
# DATA Z5sw4uZlOCnR6lR5VjWwbAKiPhCsjWZFdUsvgkxc7ILVchZclnOtG82q3+xX3DUS/GD6V7Aon0snMpVcB/hyVY1DxYrKlYuK2eKl
# DATA 5WLUR2zeeUF2Ow11zXQ/mwaz7CpdlBWrVIvPuKCdjasFlhtGdIa1H/zFMp7fngQ3r6YY9ipvnO4f7u+dccsBBXWenxy/sD2VA5b9
# DATA NensK8pq4fb8ZEcpBBvOQnCRxB0S4qegQ/D7tUkwKy+It9XMoAp51rab4V3mQLvn56UgmiRTWCqigAF/wx1W0kbpAFYHc+gy3arg
# DATA 0cWFzRhwexCINdhmZRwNtEXiKrlfGxeViqWPGP2hXAJIR2O5xBhj2OGtoNyoHgYf6DAw8hb/kZsdZFopiRBuWMj5YrBc8jd8iJDg
# DATA 58U8/WkwHaiSyvjTNYaedWP4qB9eGBlEqMIBijpVLwyQzeAP83Qc22/j7JLLAWxLKhcHiuMSzyivYlae8IxtErAkgv1zMh1iJA62
# DATA kk0fqyRwHgZTjNPQHSFJPI6yC4sTx3iuGZgu4dXh+fy2LMiOr3thocP0A0LUJicQovy15H9iXnia61LJb0MhuiloxtZA21YThgOf
# DATA C0SMrqcOJX5EXcMk6FsOYqKT0joipMQ4rJ3IrZ7qzOGnQn4GfnM65h6WUBKWEOJFjdP7eQK3KWQKP2hQtoLZ4zs/aPrHJ5i98hmG
# DATA KSPkc4NZmlH6HhEkc5Eqv1PJI1+NtaP1wk9rhkIuPtXAgGhjasFPesrEeELSiWrW1CrAcPHaMH70EWwVYtHRIFggTCw96NtFTRUp
# DATA KIeVirt8MnQN0/mlJzMw/Rjgj4E9Mq0t9PTQumolQzCA9oVDpSuYSiJcX3f81ZkLbSFnQOLkT7gP4E++x4yCpjH2i3qN2rLnWK8Q
# DATA vsv0LyoX+RdhYvfKn/8gxPaDt2oIs06ljdIn4Sfw30rtpyloN6VqqXLHpLjxg7dEJHcb/2Fl9mJCIdNRbOOz24PI4kI5NoPIB7aC
# DATA oFZyHoKCzZjjiqX8K3pHuwot9F7jVz+tCf+D0VALM0/0gxpYfZegBK6hDBmbqvlMU8VOM1t/LZimNJOp5ocsmoaeijQCgX2JIFv8
# DATA mzic9fhBasYg75Ij1LEGCV4sAp7Gt8YKosgZa/WNO2/9NwsVspFQuyiSrY40rVgbnFK00psK/uecf0I9nZVv67ccZEyR56LNYbsk
# DATA ujAa/irlU1cXlVw3hpaLuhKpiAr5vpKMKx2fhwU+Jpe+CxQnVIoYJGqC0gt9aejyyVtAArkziDORu7xlZjg47lDhJFXt5ORJb1uT
# DATA v3NZb6EwqDhqBKn4bCsUKRCqB+v9Gg9fKeIHsppo1ZFJxR0X7R8hNspbQ/6j18MWOcXbTjyf4+g5SzIj9GwoGSkwcwQGEXDxdP0m
# DATA 1p1p4w7P5Ra/IA1yiDI9sEwpn7OBS/bfBTksjKVpUauGDv6Db1wU7dyC32jjMfYe5ogiIzGoolGel5TwubTNP0m3Ilj8Un6z3eUo
# DATA 9q7YAM/ZYxiiLdsGuLJpg/nl9XmT9w9AG4PZcHm1KK1qrRPbNfegjqZbk0QHG1I8ZbhvppQJN8CSH1zJaoABR/guInTADu2BGXGj
# DATA tCpMjWsSnTyF8jPBqwixPJXuqGjbYKuaC0jFqKreKvGzjkK919x5Pl3p/KMnf34ebP5sd/PP6ptbg4tPfvCkhsmqZOCxlKVuLKSs
# DATA oyQ8vIgZVgvLv5qXTWbEEQx38bbbvlMD0jBqFSrrB+EbW4wHNzQOVKBOArsIJ+JtMyEKCUoY1D9R7yOtm99r2V+MS0U9Kn/OKKvF
# DATA b2Cxs1MgaHZBAY+HX7Fsz3PQNqzf8waMZXONoCvq8tMV9wX0RDXNy0++mX8zfXIJm+6bFdQqlikOX9UbgHJOH6owBP7P6ky6mmNn
# DATA FyzquATWI/2f0jrn+cRZnl8UrLuGzZgD+UVfJwmwEs/UiGoQJMc303KRW77KJADTLnp6jg8vCpdBg8ljIeUXAEwPaznfPe8TfrTi
# DATA ef+QybrxG5vul1MGy74xQpOoIX3/k8I+yUP/1Ed8oDHk7BgHKiT9pzpM4jYsa3ScNy5wxiVSpUU9XREDq2okKXR6UWqzJdBUwX69
# DATA K9B4mJ1rn13OhrQ6VcJOSY9sEaXLRQ0L4wPv/xJ5Bx2utrjzKivJeMJWt0bYIYbczVc8lI66aZFF93rFkXlZXNlrhZ2ariPrCkeT
# DATA QEQeSzlgHxqPA4EFklXXYd3hsMssmGdxOc/h6uglI35lIScHkna2PoS+l1otIedMVS70JJcTpoljAJGviiZbklJjlNatkwFWps57
# DATA KydK9FV27CdmRaRGYdVyTPFN1DUJFek4rtFP8sCKrFjB0U99s/pEUhJqZaqiN2sTzHC9jNFpsKathGV1RNX49asWyTKN3qpjw9qn
# DATA Ki5jLNFipTlgNRosS1NDZ5cOGrxJFnuYyrXjN56CNlmTov+SXYA6FGbscjy9jIv7b5//E2NCMsaOB+PgFslmdvvd5v+0m51GJ5f/
# DATA 02zUW3/I//lO8j8/erLM5k+GyfRJPL32Z7eLq3Ta8jY2Nl7wjXQ+l6M1dMIn8TPLoCGFUB0UIaMG982zNHyNtZNgT9agO0+VEZ1f
# DATA EtNT3zGZXX0eTSfIK9TXn2Z4izZ/TjMuaYJjjZOhKkr6Er6qJnPdZ3abqY9YeUF9Ruei58FDiomCNgH8cIHMFrhgGXsqDwbIAwcD
# DATA 1BPpam1gXwAtamYVPQze+TGRCit2HqIxYnw9t8kkwKxJSlzN4gEyJ8/zohjr6M5mcaQi2GDVYi7VTWVbWW1JpliiagNQymPLCkTQ
# DATA 8T1ghxz4BbFdxh+hx0pl+wK7UsFuX/1OV4tacVdcO/0S6ewguojNU6v1II2BZ67CdC5zQ33ImhpfkY52WiIx3Yv1PWNFqtWe34Ls
# DATA 2vbv6Z68LM4YNfyWlSuO7czT4oVQa4M0kZXZI7myIDqIhORai+J4hh+kdUXHjNQdaIkyzyVxiX/GwOBbkAo0OoBkpicNzkuwB4kE
# DATA S+iIknkWPLSnDegzT6iAiABBC3h+4VjL1+jaiq1WDCD/jPCdX1hgFawONZTlIVHJv3A3GOkHyuE0kWlU2l5RWrn1eYmzkexZ5p9Y
# DATA U3RmQLo5wF8WJzhFW7MYRPMiK+Vg/75/KrigG+yxypecOeRki4wLAmNGETGW7KlkVkdxOA7mVhmHYTxOb2orrlyVFeJgk70gK4i8
# DATA n9QJlyW9hvRou9AC4W1eylOJ83MeeSMqL50uZ4/BnDMxi4ypg3UU/K8xu287M0PU9qYzNF0M8UOEXYpiXFIG2CLyCHPU54N0tpC+
# DATA 3YkoOrabXZyrzgoIfk3D/EQdr5+wLtC7QTSB0qrmlZCXVsROGTojGYydlWa03JuboI/yh79YJjEYRJKpWlGsmDL4omyVqV/YYKBo
# DATA ro3TIEKOWTAa4BWPJsBIH0NnIDwZYL0NozJ7bSWfmOwSzhXEoBbuzZ2jdBrLtEZSDJ9ayol4ec3AOQ5gk/L05SGv1x4Ru5AB/XJI
# DATA LUskBt/e2QThgsDHYagxvwhTrfEkayI1atKUuZ77+nbeqUReRmOtIcNBh+bjRqjhSUHQqwZRMscFLFVWoyj+x4/sS+KHHDykzlTC
# DATA crW43/MJFj3mfvnAJr8mR3OXVOw8j/kX+LsIlYsLG8/BVLLrlFbCPr11agk/Fb3EYU+ExNwOFBI9mwuy5ftzsNqUzEdTeqCkchm1
# DATA sqq+1ZQTmXca/br0G4FpTgeFdriO1ySFPYKqbxlhkvbU8uaKzuTnG/1Qd2FxH2enMgTr9ihsIgLO3atEVFQzFPWSD92QxP4AhryS
# DATA AD+jBikdE1Xjdx6fj82Mx+VQKAErDdg762Q5nZIHi63oNa2+iIPx4sr+BZsscUeieDqiy31KV9TqVlY8JPoSqArXWx7myexbAEEp
# DATA CVM1/kPDD+dx8NrkjOPiZ2NQEMtNYdwBloX9EilW3CV7u0fHRwd7u4eDw92vj1+dDY6OzwYn+7vPvi4pRikHngfLKRbNKs/TdFE1
# DATA x99svmmxSLLDUBkB20Neql2O02FZv4h7aPPjUsUVg3wXVA1rOJD9VYYvcRYGs9i8iaQ+L21+E71ttO/gzyclTrutsY9YRq8l2SC7
# DATA neBR7nKFL+Bc6AfAuPjHe6RA5QGmKXjB0x4wO/8JpnmGr5ez7AlQAV5zsslejBI80uDl3xaTrjZ5jSBN0ijeqac9PMnAD7Id5B0o
# DATA kMC8GaSv6WvFISzpiKMVeT3IAKnaISejqFFZ/aKiI5voyELDtIb/aYO9eRW/Od/uW+FrmgfAZb2eJxNR6IROqACIjVVbloIpvivw
# DATA sR9cEsJUnWm6eYVujjGFkqkmChh715YiTTY90TcuBK+HsZol0U6R3Q7DpOUS/0z6Z/4gX0lrIuZ1PlUAiisdScLX8FTMmtctzWVl
# DATA 5x0cfbl7ePBssHf84uXx0f7RmYxmeTd2yKdQJniBg9JNzqBhlS40XKZxIbm7j4no7wPp1dHp7vP9wbP9l4fHX79YA5LVZw7FWKs0
# DATA Cjh8RnHtIk5ggwQrSzChBCiwL8ouIyiJ5vBNba4OAyMP6N+dwX+7d3+GnOCbGgofhx8UGS6KRUjal1/aC6LoFlWQ2pCu+duk+zs3
# DATA r2fTUlEH+pLJFT7DFTT4V+yvXLmwtVmDoxWlFveFZwkL6gWXHvYhbP0s+Vns/8jv+x/7jXqzrf7YGDad37vKh/uf7+59DXR39Pzg
# DATA 88HZ8TGw/pPP90tqo6idirFmo9TzLtDPkowAZpltfhcl5xLv/JhzehxR74UWDEDDeNOzIYiy4p78GpB3pTYnUVH6mFczJyK4Bwft
# DATA OSG8jrBP9j8/OD07+dpaUwNrDU0hUFXEp0YKTJnHqnD7gM83Y96KUnxsN5LpyrVf0WlJloJ4iSg0x74Yi2O8MMF1tgVyk3JUTerS
# DATA 4mBZ/FzU50JTnwGndDH2LdL7LkeBFeDTEmZX8xS/7+/xEOZOqmQqqNCBmkWa1vxdZtwR13LCSjHZQkqaBFPpS3mHqj56ZVhdr0pm
# DATA NV/ghT4Arn5qXfGULVI0VLVvwzP52Jbqars2mWtWSHUVMJFJf0xJrMoMg2fTdJMKwszwytxY/wZwbhIiliobd3OTs33xM5MlAaGr
# DATA XeUVX+ONsxw+0iZaTmZZWb8K4n2KZXAGQRYmyQ5ZB/wqe6AGyj57S6snp1pgK1hfcT+oMm5l8ZhafPuJ5T4tyok03qOccHRI624F
# DATA KJU04AxFbNV1kGkGSxLzMpm+IcOvVKkUqIyme2fju3x1PRNe8QQ9ipWubptVPnJ6/Opkb38d6zQ8Ra/3JzsUqgW9SjSnIBos4jeL
# DATA MjxOUZ/ZweDqZl96mOEF6XNKdTpfpK9jKRtLn4jDYBQvQqtnXiqVzv/8m2yj9PbuafXiE/hatQZmV+zH5DDi16Gf0qe57+fmOzNo
# DATA 2o40+n029hr3x6Ptb4TN6v8MPbVVcdNaHlsHJEDkue35yvJAWe5uva/u9Xh7RbvgES7p38kLfSH6lCBArI51Dk+e+wo5I9GvcVuu
# DATA GClmv+LJ8lWGUMkpcdYw6rUd3pnpXJcbYV+HmC5ZwcbJeT1WPB+PUBetx2oHa0iVEs5S6B797D7rTjdyVmJNZ0ZblKHNVrtneFTj
# DATA JI5Yk78hiiZzVBR3e0XNG78IcokLrE36KSCVsoYQtkTtieY4/It2XFU+XB3lVRarymLWc7GDxOgtWT4Bi5712/LhCb3pcvV5kflS
# DATA lt+VWWux+7ltzzxW9/tsd+/Hr14OXu6efVGq5MArsL7X2NvSPryCtmVqKqqhNrP1PMsltmY3WRUoNK6dl1egENGY8JHF87clOqm2
# DATA bS+sSt7bVqHgGgWN+Vde8rwLtYQDqF6MUMRf/T/yYeBe727NThS3u4zEOT1q5qDAgw6WYOVQZYO9tRTMbaJBw39QMWOX7zbP8K4i
# DATA 7P6azYYLVf7C5Y28jWO69A5g+1kyKxv4qtzVGgUgT2FrMeZ/tMMjnCv0XjxGORCtAKtPfr7/bPDs1cnB0eeD3ZO9Lw6+zKsIBX4U
# DATA 20vkNiacKPPEcCn28PufAUfZV6UNVpHFzArLcwKLo54qhQKFxi7YbPfqVmSlF8Gv5ubyVMIZMxXMWCqX3v2/7//m3S/e/9X7v333
# DATA S//dP7/7zbvfvvvVu1/xx1+//4/w5b++//n7v4I2/xs/+O27X8LXX777Nfz9a/z7/m85AQvJS3mknCiVqtcoEfZxHEyXs4Ex1vIO
# DATA TSfYs5JXgX6dzNdZHmgdMp8mvTkzlOuqv66zyOGPlMC8YgMjA1F+uZplbqwj6G9vAa8o1m5XPK9C45glij171NLefvwx27mWc227
# DATA yDt2l7OeCZe0GkZJu7jXJ8FDx/F0xSbnusPKnHHNCMvCWU5Jj8McfDa7Lfc05R6y581MBE+4FMq5QuVLsz9/x+T1FHjz8ia3cu7p
# DATA 10khjaePc0g/5IGtWKke8ZS8Anok5cydoqk7BjspvztMUtCDLtFv5f1c78EVx9GaveKEFewNw5Sw4xe5dbxVijBLXXGW2ldEVUA4
# DATA 981Tz48CKwdHp2e7h4f7zwQ4Cqsv8Aas+5y9VTVlDc3DuwJmBZ2j8s7db397KvmA+M9qRhj0asEjJgNilqaE3rFxVOi6/jZBIOyL
# DATA xI+Z7ff9/Td4ujJZUHWj+TQYP5FqiEYZ4bwauhwnGfOlLixzvz3SihCAA8h0dfyJV2cFA9jM6GZRfK1Q5v76CGe+CfBZqm/ipD8Q
# DATA FdrZD0KDKp/gglmjgOroCFYv/NjBxv1uaI43PjvAqz+OT76GzTF4dbpvICwaj+4W1yh7MKBhJn+GfhrehHpE5XSRDAuQXaEVYLV8
# DATA 3Xjs7nEJHJXHJWfkEcxibnir8gDQ1fe7DymdAYPyrYnJoHc2VSoU4C2k8bQsX4kD4ncDGI2JZu3qFi2d727+WbD5MzwBZj4OapsX
# DATA b+vVRrN3V6pKvttcO22UgmQN8Bih8fLk+E9gCYFi8B4Ys5KUb7/jF7iB+TGFdooTFCTr4ffmK3ZymlBXsXH6Q1ZfGL4ip9UDUTvW
# DATA 6vBSFo0avmdH7SYOou7k8kt5vKothbi5lHyw0j6Z0a1reO66ii847DMXloCymilzU1EmsLqS6Hb5LvCs9u1LvNeB+lkzwnld26KY
# DATA 5IEDOk7nKtO6QbJKvSXN5aGMkQvRHDjmkO/b7ZjW1HYMcSeyo8k3spohUGL/AKUHkGPAzYpY7yrg9x/IFqgUmOkCiaU2SaRTGevW
# DATA Pln3plo990X+dv+bWBzQeAXQqhKHACZ5Yz2fVL4LcWHxHVmMbYVRdHbwilBb+iROA3WahotceMUxjTwJrdpgAry9SVg2sqfUM9Fj
# DATA Ge5c+dXw6GCAvsjBIuVsd6Tdcs7nX6ne53RR0bZn8Sige9fAZh/jNQK6mCH+MlelUfEooTn2wA4Rug6lthJQURObxsvFPBgP1ARV
# DATA fxnP8pz0z5m4I9fizQ4w/j4xsY6WyMWTo0ENR8UKQM9vB5rjW1ShsPKIuPP278nklnRDf9Wa1k2mgKaBaldwPsPmwkqymFc+2ikK
# DATA EOTQUrxmZH/TopmAoXLKWc57KQMkVrtxe4iiDOusrBqLC8gxwU1j3Kw6+XICGTc6S1RJbsQvrTrmDloS1EZDTm10USAPXc+bAtba
# DATA 4aB+S5v8I4ULJ7hhiwZNi9srHj9fWWMSIy10UxYDrp2GyylTn1EInH1yr8itsiJgU9nNoEhpEqlbWVkV9cKDqpJkdLt+F+LZeSfG
# DATA SsfLmdaswETL9JfhMhlH/G225KxUqvisG1CmLlKGjOSMLlLksaNHWo0LY1DumN4/GK6PZVTXn2syZd3cXwNF4WuroVfuZ5VQpFJE
# DATA Wbc+V1bERaEFcX6f9XDhrWZPyeHVHUsP4jP4RadMJM9nLTD702uGBIOrwLmkvRrl3uY2Ss5LB1gfnH105m35sfgAS6EXny4wPBnQ
# DATA zYsHZ18rj35BJhjwiYEEh30NeFmye44wWgOSTr4+i/FWY0nxkWR1m1+siZNbMXKOI/N4BcAg+fyuwDwUtX88NOzw0QB9tGPD99jF
# DATA eHa892NYiS+PD1+92H/Mgihl3NjYePD7VJFy8biWjSGzJ9PDJqyo5J5dUxKzap9OcqSrMjgKpYCoHqoXz13GD5P82p/DfdnnFbRq
# DATA s3pHRfakVCBhHoh3JHTifHFbQHoAs8yNpJRJMlbvlM28KkVBjWJxpjuuWngpXnYNwkcMQ/Fa5xQXFdfQbxemi66RvBSEA41o+4FJ
# DATA rIffbccwVf0V6es0k7PxSkY7Mv3+kCCl3VznJbCjfeUFY6FW8OFqGcexqf7A9n311vx71ZeiZdcv36M3OYMUL6OtxFX9MhopVSzJ
# DATA Elccla54Uz+giXGfVpcrL7taKVpNBQn+Sku9P9Fft1qjvv4uzCtHrS4PW7GSnRQCd9dt/x4UX7V5LD/GY/TOVZ1TaZEfqOl9sM75
# DATA 3embRSfMVhqa2LxRT/NBpeIoiGZE6kyS96iokd1YoiXSk+fhTYMDkh+DAakZgwHK8cFAjnFT1YY5HWrhCg613fnlEkM5L+lJOYq1
# DATA CNsZDICXDAYV600Meg4CeaUMiETwsNAuKDY7L4ldy+0nkeVRW/OufYYkvEoRyTvnjzkecnF/t5ypsGnyqwKqqbdTooJPAyxWqNy7
# DATA cyocLR3RH+xKJTk6HJ4YymVWU4kQ0n2ORlezJOglXkV+XwfivPWyUJcqMPHkR/RjJ4j8P+9+8e7v3/3m/f/+7lfv/hvmhfwCM0be
# DATA /fd3v3n3XznxQ8pmrh6PEWFYNgpl1T8+lQ8/jm/p04pn/fQWJjzZf4MHUN/9f+9+C2P/1fu/e/ePAsM/wOC/hr+/9N//R/j43wiS
# DATA f/AxH8V/90/wyz9ggsr7/4NSVH5T89/93+//ClvQr/8ZYIdmv4WfqCf4+uv3f4vz+v8py+XXOLOn/rtfvf9rHPjdf3//n9/90/uf
# DATA Q1//Qhkyasj3fysDYurMf6K+fgWffv7+/3z/N+//+v3f1YAu/ies/3IVj2ck8qcLvF6WNMTv+P7HbqvZzdX/afTajT/U//ku/mGB
# DATA sg3yZEs63sa2v9HsNeP2sN4btYJ4qzFq9PvNftjuNUajrdYwGra69SjqNVuduNeOh71RtxMGjf6o3270OmF9qx1uYP7jBjmNN9RF
# DATA PRtyn+KGublng6opwg+tVr/XVzmTGwaOdm+r0RtFQA3BMArqYTTqtqJhXN/qBd1RswFvbYWdTmurE43qvXZv2Ip79bjRjYdBqzsK
# DATA os6Guv2G+tVXnRaB0NtqFQDQjeNG0AqCOBxG/WFv2A+ifi+Oht1mcytsdDvDRhS1g0aj22g0sJRVEDXbraA9Cuthtx/1IxcA+669
# DATA Ihj6nV6nAIi4N+y120ETRun3hlvxqBN0u+FW0Ixb7RAmHLWbndZwNBxFQdjf6tejYCvst7a2gvaw1W5sDXNAFBT8KgKm0YM9WISS
# DATA qN+pN+JucziCRWn12sNu1I27rU671R7hJUtRPRjVm4CzFpBOWG+OAFdx1Gi0Wr14FIYuNMx+BkO6YnMdJI1OIXVstYAytuqtdhx1
# DATA m0GnM+zV21G/0QI0NbtBI2z2W6Nes9sfdrtBBMQKmGk3u+1oq9drbIVRy4WE7rkbiBBeA0l7q1OEknqn0YLZN+vNfrDVD4NW2Ai6
# DATA cbvb6PZgSTqjeGur3QX8NIdNADWEPVOPwm68VW/DcgFdFQCSrYFgq1tIIlEY18Nhc6szCkdB2OoHsA/7XaCFXn9Yr/e6w0YjHo7C
# DATA TrcZ1etBv94HUg3rvd5w2OttdcLcRgFVGUCg46LFUOAdWs0CMGBBmsEo7sPzYSNubmEdt2HQbdZhx4xa9a1Gv9VqtEcRbCNYsTAK
# DATA GrCdAQFht96NmvV+Hoz5z4bBdB1VtBvtIhiaUWfUGg5h2E43rNe3APujZrvXHIWN+qjdHvU7YdwLevXe1tZoNBpuBVvNrV6/3W/B
# DATA itWb3aYLA92+NwIt5wbs6HXYqMM0CyAZRo1wC5a51+/EUSfobPW2+t1+a9iHYfsh/AHybYRAI/1g1IMNFMatRr0RRkCuIAE7WwWQ
# DATA ZGB1rYOi3egXEScw6F5n1N0atoBn90KAArjkqN3rdEIcf9jrbo0aQQM4SKODrDUe9ev1sB+3gxYw3KC9BopBCMxsnF6ugQYobauQ
# DATA Uhvd4Whr1OnE9SCKh4D3Xr8/BL4ZtcJ60B22t+JGpwM8ZBjVgVS34n631653g85w2AiDuFF3wSGFfyBJmcnidt2+bXeKGEi0FTWA
# DATA MYQN+B/szzZszXbcaQMFdzu9eiduRMBbR1sNkHNRGEXNRj/eateBiHvNRrwV5WBRpvGajdtptopggJXYGgaA51EDBoJ/fUBOC3Ef
# DATA tmE3xbB3gcVG0RZw2ijqx/GoO+psgUgYbQ07W/UcDFy9dEDyfB0uGkVUAruh3QE2thWGnVYMZAusvVGP+4027Ix6ux0OO2FvtNXs
# DATA dkb1GHbqqNWPga+3wh7eRJfnpbbZtU7YtWF1C5l6E4VsDAOHQbcVBs1W2N1qRwGwyl43irc6sG+7IN/b3Xaw1QJh1wXOFzcjRE7Y
# DATA 6KwHZGDusVyDGmAKRSS7VW8E9Tjo9xvBsN1uNPvAbRtRB7SixlZnGDYAI0Ciwz7wl0YvDMJRvRt2QQVpAn9HKr4HpChFE3stybSK
# DATA GFyjvVXvADriYQj0241ADDcbwagFjCRsNoZdQNsW8FOADiR1twGMD6GOQTlr1mEf3bNUpoDhOp7bqneK1CTgHrA5mqNGvR0H7QCo
# DATA poeyDThbH/5bBy7bjnqjANSbuNcIona/szXsw3KGI8DXMBjeA9LsHmGIOkenUB7D/7Ui2Ey9oA07ux/EoDIN+1Hc6XaAmFujqDkE
# DATA qJqdetTqRkPYaxHsqSCobwF9h10XnMV4rTBu97tFbKWxBapyHeQtyNZho9kBsgnDsBVHIxBLvXo46oM8BAIZtaNmHAy3tiJo2QKJ
# DATA POzWe60cvSxHN4PLZTCP1nFaIIciNQ1090YLtmwnhE0UNEadPqg8QdBthMDz6yNgI2E/2gKomu0GKHThFqjSYb/TgH3Vqed1EnYS
# DATA bcJa3KMTgAZetBhbsMSwGDBWGIxA5gQd4BjNUae5FQDzaHUDwEpzGAKb7wNrBQqOQVXrRQ0QkrBiSifwBJgNvtkJiZG+XvPFu0SF
# DATA tWYNetjw7rzv/eHfB9n/RgH/N7j/uwvaWd7+B93uD/b/v23938+wVkQw9dWhi7kkvEn5XywdlEwmS9I4qn46GlGNNKYnP0zxHsH7
# DATA 6v7y9ZzqWzyfT1P15fJnyUx9xotuxslQfU3S37048NVykYx1feBgjn4K/TWezOzvXDIY8xNOdvfO8NaLIodZyXt+fHy2f4LJGaVv
# DATA pt/3T/ZfHO3uvTo9G3yxf/hy/+R08GXjG2i2f/SM2nzfh0+Dda12j/a+OD6hG83JVYsnxObDjfKnk8qfc8vBZ6+Onh3uD06/2AU2
# DATA u1OybwEp/WCj4j0/ONw/xXSUUn6DlzjPU1RV/Ga7JfJO86LfHDXBvry4ZCw2fEcbsnR75Fh9yskS3dKyvZUL37a8nIFyeu4KhDNr
# DATA 5PU64MpTrY4RWgocJfi7Yx3ThCwJzXdarhglekJiwDnfLVMKfxc/GX7UHqtSxXux+5PBye5XWFq+6xbRoEe44PCsmXuUO1kWlXGx
# DATA VV1DrMwdxSHAUXYqYkhkiJ6rK06GfLlJlQhcl6mT20qsTuVd2bY1OeJLDTCjWl2WK++L9B68jtVty9ve2qJ0Jao1pf5T/nR70zr9
# DATA gN/Pa5sX9k+VjyufllSM9N4zDnJ/gTAvgUoXZ8J8/QHekBCr6zwkURPDPgu6OrJc2lSHaCj3YpTwEbHFcgabF2uMY2gFI7xSehHr
# DATA ESUZoAPrOXLlmHKD6xRVvPuqD6izmwYaVbqzVtJdO+vIMOCdNAkfHZvbr+Ctv4jrYZqOy6ZT+NWaiS6VDaRCm07QyRJhxyYwfqxW
# DATA kXdoiClNZeaRFf9HfuO+xXimb+aT5Ril6SKemzNKwmux6MjUCbPR16q09+U8uUxVBs+XPeS2tXgacfYOsOUHc4wPzO1MRRCqhSJx
# DATA mEzl4fn2Jp7qwf4vGCR8XlRCGcEq40M7qwhFxrPds12/JBUU7Y2BD/d2977Y9205QBtEfW8172gvYL+VymNO1r+axm9mfG+IM0tf
# DATA rioy64HzYpGlK+UwEVBm4b1r/UIuZDQ6howVTENQIFx+xMs5x8vDZ2VmQ/4nzI+EPhXEDo3K2zkILVKunNdlScrDjdJG5bxxodki
# DATA FYfS7E4ntNwzAAgU6KZYTG8QvPUScOduGz/DcFV7V5k6yYGqnjIJ3iST5WRHMXnDIR8suJk/Wr6K/y8Y23TaASuGYU7KchzMqaaD
# DATA OeNvHTpHauQB0hmsewmIr+IHGTaLg4kZi67A25Gf6RRCWWYCfTYc2iHhAFxBnj8CXqp1tkhTf4yZNi6V5GWdvm6B62SU54F1yQIO
# DATA jz/A6K1mr9t/DK6ko5XxZcbWOTfsWR93jkVM4p54W2Irlu7QFmFTxSr+JgxX0rU67ui6Unj1XL118eC+ejXNlrMZZaOqHaXgLlX+
# DATA 9SUsQ6dmcvHtZW0xVI52q0ZzkPVBQ7LQogvH3Wov3DFj3SnZY5Weoqeq8pTsN1xbUrj1qUIuiaKOdso3pLH7wczLFbaiShXPTZVT
# DATA KgCfyllJGytGIq6eOSG6eQFrDD/Nbv8SNPzKX4rS+ZescX4DKmdFjo4+Qhw62EWgqGbOiqy1sMjFKjQSEWWktsjm0DuAnEu8Ax6m
# DATA C+zBVI/5ULhVzqwLNyYnlbljhgVzsjM5d7hQcNX9H/pOI6QDxbA/EA4slGd2Q7acuMM7OiATgKrbgRQmVsIj+BjT1jouilvBkkVc
# DATA KV4SyoCtVaUsmZRNdOTgW1z9bRZhdHpeV2fi0zq6yBmdLZcDPG+LzR65bEzSHler9NhngBwOr7fxnbI05L66siiJNAm7cpGwb6cX
# DATA XfGXrRaSFFinyFUziD9zi7yCQM2L+NX9fMB1uCCeHIbgRykXUcN9UHJEjLCaj3a0wNGYuP8886q2xxeLr2E9Ts+rLEhffmmLY2rN
# DATA R1YqK/Xm5f5LhNyldwu5K22KK0WtJ3l1NeME7ysF3FkXna4hfn3d3grZAPsy5zlk6vcQmSkerV8qSL5d6QA3kfUKbALli6qyxlKp
# DATA 2hvUakqjV/LFMaQUooFhTf0zc6RbVhL36Mcfy8wVDNs4xt3q8utziC7ozvE7SZnm9Hpa7LJFK2qtK/n2qgpcF0EVrX8yjKMop/Vb
# DATA SnXObpQz4znbMV+B7x4jsgr6K9gItkUnxjAOGpGDr8T3XKK5dd7bvigwCB0jkLbBepPPUY7UMKJcyFdk/t11xVXXCx2FuwLp87NE
# DATA TuKzp7Y27LbFKpIhq5pcrXxdsg/QgVv7HP6Dx5dp36fDn+4kae0zXOeD4zL3XSm0HICkcoaDcn3lDQfR3B8h8/bdaWYrYk+pgHJm
# DATA mWYhrmE2dAomgcPz6YKd0nybzSDJwDawTBDD5ApSFQeBiuXH8goblAekK7Ye4mpnMAcQV7f5RcxyjgjulEQkd1/ocuBnYDZKpV/9
# DATA Yk1K92ovo3miRC9jD2uMPCmZcWq68sg33+R/fpwHAq8ZXyFRwWMpf9IFhYs1woWF8vgN+eppZtykwpSlbui4GWizbke0qlk6Kys+
# DATA V1nH3fVrDptXVzWtPtcq1TSK50UyJQxASNnV8B4SKelyMVvSuQFDmJUHaJjfUaR7s4ZyC2WAnHB8SBTkvVrTUcoHjQiYs2B+AL+U
# DATA V/U5bEj0VuWPCKH6iBELf8fRFqo+CIJ2G/4UHcvB7H5acny/aiPIlS4W39acjn8rEyNDq2weZ1mZ8YYbmFRurKhAUO3UdUVtERos
# DATA KHTVNlzUh+yzB1131MuHWjX0kp+zxwTMTzgSxZ5DKoiCjWsydeX60i62/Jsi4oyYwht5GZXnCdD3m236L3Ltev1CdcP2Cz3AI1DB
# DATA 9DJG77gtyar4gltP0pLm0JGCAoNoSk/j+uUc5RI7hdrbe2mdt1o7qpVpZ25Z0AUrtIfyif5UQwcCF9hg/aWi2QnF7sT+cd4uFWhw
# DATA ikxyBox2p6C+q3v6cv/k9OD4SA3MlT1q7BN9jKtPepVCYhzNUL8VmBVaLuaMOsua+yATzsUE3x30GCPuMazQdhPbTxWJ4M3aVGlD
# DATA nWdyqoCuWWCHcIgMTVkVZ9W/a0yRw0kQI+v3WDKx7V3tisSEGuON3Fad5t2S22tNXbfmsS40LPh4W1rpQDNxsfW2Hd5+d68Aclxf
# DATA lbs7a+OVrdsecJJVegdDjOpeJ2Q/08VOU1/qrnielENecQGo9X+ki99yF+ietbffskn41LZlAFnP7mcdFec1glPdCEmt1RZhf4HI
# DATA jgGzRZZiymdjeJX4FtbwJ0XelrGpOtdoeoT5SzeycZmjedlAZd3xRnHmb97U6xzpMm3W1AF6pAg0J9XUxUm6XzaB77n6SzQlsI87
# DATA HTndpwxc0w0gzlp376HCOCsnwE3jopDO2vqLj0bDZTyN1WU3Xu7W1VWfgz5Ifa+7QZWfdD0N6gygPvdnHwYsOAPIJbhegooVz6+5
# DATA 0FYUYEZIZAFd86VSnE+JIxns0lu56obqYeZ6kyQl3GFPfclhoCsYAF7QdWGpRlREc2FymAyJ1ArKF+XXumz7BO+vHyf63npSiDHX
# DATA KCAOQ+XAVBISUiZ+xrD8KHmzU6qJgbeJUZBkvmNtoMp6yvodnTm65riBU+SRw4QU337Me9qJ02677XVTU+1fbbl7SyekmT57r3oo
# DATA LtohtCmkiXZPjB8Kb2qmJzXKTFNOo7f0rba//5ODU9gS8g1E+P6Ll2df391TYmXlyff93SndtWQFv/H6ptlyOE6yK9oGGcp6swfU
# DATA /aJXSVbQ3WyehmCl4GF8Kh+ygC0TL4Ep8JV+vgouqcQOLP4gaXpFs/9dmNH9DAkoRR13L+BNXA+FcF90QfS/LqsqrI+Bk9d0uL5A
# DATA gtMsjybzRG6vMPeofGRzEut3hVz9JtKzU1nGbP9H41x8KMq7B6SBLFQy7QoqwXByZG0+WcxjazPZvgZX9VjryRAioQ3vvO54cO00
# DATA JXpBh+vBtKz8XgoPpDNFa3bpALQOqJ4axghKVa13PVAwIF/D4N7GhKVHt5bg76ObI019GDy8IKvNHyhtoKoZaERStQhCoCFLsrZ0
# DATA 3QFRo8fFrzLOrXcdY36lE7vgAZcsUFovNZU0IctA01UPWF/lL5ZGzCCxWlx5uBAG0+b/ImcM8qm3333+f6PRafZW8v8b3T/k/38X
# DATA /zY2Nk5irFDlZ8sZXVgTR1ZlZM7hllrWAToFMCE0gsYhKhuj5di+m/aedH9K1/+AJP3lUPQZ/cut/og+V8872X95fHpwdnxyQJnu
# DATA fCBJSsCgv+HyKpzXkvTJOF0swKR/Yi6w1WViVn7KX9u0vo/VyjJOfwWP832PU9DAiqDKPyi4xYU74zI3989VVcJZ/SU/DP0OPd95
# DATA fOMiIdXC59ViMcu2nzy5BF1kOUSvuB7uJDeJO2eyBsxHdcFw3HkHL3Y/x/qDuXMQ4kfaPq9vbgWbI07+qXjP9nefHR4cYQ48xXBV
# DATA oGWWZglVU9K3Jpjsv9Ifl5xr5Vaiweaya8mX/uMSBX9VIfR8q7k029bNFBiww4LxAEtyl3lLYTp5uqCMi9WbXnQJH+teI3oNweX3
# DATA rXCCTtPGKBA+5IKRBxHf1JiPOyi8WtEH0wWpoVaPfHcBw/nATTjOjatlC5ATWISz4DIzFUQ/WXn+jKxp08RbvUfReuOR1zOk80sK
# DATA fJlrJWrciVxkadUevkHv6TlMQYq1jdz7BrnYo01LVKPOZkHnehFXCrKir10ub3C6cJR73o48A3Pno2xFq/PKhb2gAHi+2PLlJRV9
# DATA k5ESdkrngbdmSQe5eDOYexbvcv4UkhFoOqBZSlYTjkRXBluz8oNxljK1kwWaiUsMfk+CLM5quV53r1OwB4PsNfb8jIoPoueGO8Cz
# DATA Z/QedOT/FDOU+fcIO47HI7ez4hUsnBsn0Lv4kKcF2LsoKK6lKlhaGwdT6/EkTBIuaijm0N2MVz5XKrZnbKxjf4qyttfcAFq49kW3
# DATA fq6F59x8uXCjafySOsJDaC9/jEpwlcT0gFXhXG4far1860OrjnBqhuvcSq5/3SQpXZukMF2ME5StS3BUVz/c8et5R+4Zl7ZULgNi
# DATA eqKdgqYRRJREA8o9aO+RuUuGHB87ltZQmy+n5XMpaIlF+nB6F1VOAROnbhjMFngBtEyXf8RIifrIoOxMQN1v1asG8IqThaJGzBYR
# DATA tKY8nPbjE3GE6mFJYI3hGTqo4ijTcx4nk2Th5mZaGeb5sQEkawV5Sdw2supD5PtgG3HuqLp5j+/b4ktGndCsNOPIrJnObRKPIz4K
# DATA hbcRwJvb/D7HfGUsrEU4YKmlTPqEytcL6ZVUncWACyvqQuZOipRaapZFK5fPXc7TJd2foGYGQ9hX/qkX9d3ZMjaYjpj3mL9A5u3b
# DATA GtHeHSYWf0ydu+A4K6J7dy88LFulF7nGp5TVfR3HMwEOLz8AZqr2Df1m6TL5TYSYbdZXcOGgWBGnNaRlW0tCY+YeVSC/s/WCEze8
# DATA L5Nb98cM8MH8hJdyH4FVVV11gZwkYR+hfVtsfuU49VOVHbfToTUs6y/xde+RttPQUUgXqUZ4UI/1qYlo+aWKdYG65uQIAK7r9oOQ
# DATA RzmwNSmqAQxN6t5dzkzpdkXHDQtk0Erv4+LdpiqdLoBzhrm95zI8a0g6zIc2+30sTuepiTGJcx+myylZmo4nUho4em/BxjbDW1ow
# DATA HzbG++ZAEN6DUt7Ma/GpdIwdySkaOfpw1dEJpx+s2Cu/cX5X/2hHb/rtopKcJ1pmCoqA8eDmibbXC0f2xO6A3YysP57PXW/vENq9
# DATA vjcc6ZoBBVz8wUvQv+9r8TaC9xFlmxiRYFsmiscx2rRPgaf4VIS3qtjhDIiQUgeldr2r662s7nxCdXj10lRyOhsv6Sc7fuNxQUpL
# DATA jzjVH4vClrI8rKaYNZFZh+lyzNfnoRN+fKsU22SxbnG4v1FpDxcVQH4rsN/Z3hltKgsxPNXVg+nWdMVgc5RSqnwb1/oHF+G1TaIP
# DATA KejLsgfjmnwV046yXNe0R1ZrledlBdh6XdmQD/iylaR2y+KKS1jd1UZfSGb/r+cc1kUafo9jPFD/pdlrtFz/b73X6f2h/ut35f/9
# DATA UqKqOh9QOIdc5MVOV7H9UWEBC50Z3H3+3lzdlnvdv1X/JdhhL8HkfrPGG2z5fqVei11/gg86k9oqZ7nY67CTL0NhJUbzvWuk6d5/
# DATA kJkSk66W09fke1sATxwHk2EUbDtHFCxrr4I1MvIRWoZIKYLUn3vkiJ8XVMhQIW8OVS2CS+BHGdg+SvmRy5tpPiZKZqWzW1o+NXii
# DATA CrPwZSCriv4YFrfwPc0fN9lJsb4LK5tVrtbkJEOuCEAnCJzHQnn8HOZ4nzr57r+8+yXX9laFvP8B/vz2/c/f//W7fxbK3Hz3m3d/
# DATA j1fYv/snLASuK3kI/Jl10C93BbVc/mmfqTPP5HzqI8rM3z04A6o1LjOg0uNYgPw3D8yAEqdJO30bnJcorfti2w+ISAMkUCYNnhN/
# DATA NhcJBbIUdAUn3yS0nOECg3JgruqzhKDkRE8txK2mB80SdLwhzZwzPtx7ynEU/pmcEYI7x4fJAVuCTZ8GpwtlkqmdBZ3O7ZZ4o0Oy
# DATA sBrKDw+eBXz3fym8cj13wvpv3v8NkRRWcodPWP79/d9QTfj3/wke/yOVn/9neOlf+MhgQQF9IRYLRDqGgJYAMDd1pywTUDCJum0k
# DATA nGA+gQ93D8L8X7Dw/G+QyN/9PVANwvIbLouPZemBUqzC9Fjv/t0/w1R+Dt//di28RDIAYdVEFgj28xzcF8UZYXLd2cgKLL3Vo9xt
# DATA voVNfLcJ9sjyzeZb7PCuBpy7dvmzUi4da6ZcGKN7glhWz9tvGUpd+O9CDcbDlFasGBM2oIvzaAnUySTrIRsTzvnex2RZ2twIFgKW
# DATA 4Vfv/uX93xXs4l+UKkXnrtbcuf5IdPyxRMNKfDV7/kS8mZ6+cJMdGB86NWa0v3j3j/Dll+//2sc/+AHIDGZ3L896/LEXF2JTBQBv
# DATA SyuuAKBigWs7oY8qEvbBs4Yt9Xc+7bVf00T5dgj+Geb+83f/Av/3i0esNbFiutyF+DfB9j/Ye/fmOLLrTlB/41MkqQlnJbtQAPhq
# DATA qciiBk2iu2GRAAcA1d0C4ZpCVQIod6GqXFlFEoIQIVv2ehzWju3Z/WNiImZnHbv/boTc1qMtqaWI/QTsr7CfZO953HvPfWRWAWS3
# DATA ZsbSeJqozJv3fc859zx+h1wyNa+xN0pw9cTzELGWnhNN379u7RfqAKww+yxWeqOXQ6DoK3gkVoLDgJ/TzBxORi/VlaitP2nPJgMm
# DATA p9SFd8wpEV+RdELl9OwDgcF5LgvIXowQI0f8GRPiH73+hfr7H15/kagZ/jmmH/kZZgGBnfib158nH/SnH84O/QDucj2lGAPFuCIi
# DATA VyYRHLDIPr1GBAcNpnbjxq0rnRfeDDCAH1VsEhYBtUCiw1XUmnanodjnJPQBkpc1fYmvQmZcEvmtjFNrBT+KjPK/IUP8GS8S5VTh
# DATA HCiJWig6I+rMJFiroocJ1eqGUuju7kvR68A3ohJrapVwpn34zSlw+YBBwrdaIA/ta1noAMeuJScQTnjjIms4cNbj/MYNfOlExXBH
# DATA jFSCGVhR8DDvtCDixcPIvqvCxHpTOHRNvfOiRxKawC3ZdDeoBrZAixZnh6rRP0wBeWMM0DROuRXVSy0+VVvQTeii+MYZAaEw0OQ5
# DATA Lw44P6j5bFQwuUBpIK3cW38fijCKvsoz49AKks1UcZDiYD9Syp8fC2wyHNUcdwBH6uQxOXLnQrWA3i2oJpRKI6P+T9jrP1cD+TsQ
# DATA H5R8F4qe6tFniqz8GPnQ596UgPiqvvryr8VRhIfO1QjpjYFd7B+dtTlOloHG5J7pR67WYlSLoJjsfri+rArF6J4QvD9TK0mkXRH5
# DATA tCxwmTqYTppKfnzLYfZovUCfi9lp7ZRi3U1mVlHuW2W8oHwXv/4sOng1blir/4ByxW8SyLQFJFM9+O3rfxFyA9CowrFzLhjQz6K5
# DATA o1Opicj4kFWCo3m/aHcOi9FgNmVn9LTRQPcofAtAl0VJLL/moTUDIYBhAQInQIMKLC6AqQsNCpFqd6j5YvHzd7j9f5JEJ/bnaXRc
# DATA egTFQk0Db/sMmBjkH1NH6W8gAxodp0s1ji2CztqLcQf7HDlRxKAJUqOT8PK0sjijvx5Nwl0efKxhG6J+COUzr4iGU9Ec4VaXdczJ
# DATA Ne5oeO506VAPVAAIo+8upgrtM8mh69nBwSUOHxIYI6cANfwZMIfX/wwHTVBQQ3O/gBsNHkstwpReaIjBIXUsw5kQA7PptIM1lRVF
# DATA 17WknqsvL99n/lKN+p+JwX75v6i/P5+z0hbSSXRZomhop0pxK/DUrzpETKo5BVfRd7X5a/yfYVnhTqaW9S9JM0OH9grcBscmZSih
# DATA 97QhysQcXfbJNuUa/wv2XslDv5k8HCiJrd+1RlDQYBfoQkdtMZO9Z50hek4pI9OzephE3cFg9JJ0gP7E1fVUmtv+gfFJZdfVtYML
# DATA x5av+25PpHmEGw69FfiiwC0v4M6EWRn/GU/bL+F0lR09LaiBJ0TLaXkpWJdzX4Qmd4p1R/hUUsKoMO+2C5bQ8dDop/oMXcSXtei8
# DATA yHs1Uu67K3r9+vWH0CNcG3XOZ50BUvoe31PYS36obRvTkw5oLDi6jRwXLXUF44nLEwz4FOd6tXhEoSyAx187KZRDvehhMErRDyuw
# DATA XqxUEbz+g1Rh3Kdg2t9pSWikSqlDo3ThD/TzsAInEfBvvaGSweYjlafuF5gLFTSS6sgtoKAqE1guAxBVyopK/UPATCRWHGwFrhQT
# DATA 1mNPixU3KmCe/MTxbosW9ztlqSnhWGnamvvNm6gkqKWHg9EhJUKgq0+JBwwxyAVhp7yZuCzjbM1jnK6sEoBjcaVLcQETNq0W4wxr
# DATA 4AeXFtV+L2KaL7DQ/d0fAjMDa7c0MfLk1lw5iHI55DJHcY6Acgnh5OvN4E2+N04UrdY84klBBSZpFQmxzfHDS5HPvs3w2mnnuNpn
# DATA yBhEF6vP6tjT30cuclfdVlVS+8EtNixUdS5aWPuGXjUNug74pe9J2xzZJELjTIvk+h9QFWTajvolazWvWDLC/4PQYfMsyMfOvYKj
# DATA YjrVjIOj+CnUA6V6PBk7OfQJRCJW61dU5+do599yO2iHXLc9rSz3J06rJyPzFnP79GdGn96QuXhqRPwQdpehSAHv9esmGlBaM4vi
# DATA 5CTZHzYOZ4DaUlJ9kZfWo29q/syYK6yemKDqWD57DWFTl4CG5B1aAijC7BXbxBMV9pQ2CqAi4ffZHO9dYka7Z4W60Wy8Uve7tSv6
# DATA HDrZjH4f/n9rq7dvrfn531dv3179g//f1+T/tzfpDAs6lOpCSzmwFCOD+J+CYxxAm5BP1A3WBnsrOgWS82g2pbKIK6KKgM94Z1As
# DATA nvqtOxqfvXlSt/6x6rz5Ne1MF48k16neJgMQuQl5xn0GbsxgmcX+8DMcUWLLoZqlDn/Nhvi3m0IODjLlZRkqRjmFwCo47HiLbqMu
# DATA TclaFg2GYWMUqdZDpZRtYlRetjMgPfiHGduAJzCeuy0x03+qaICOVVDcG1ZHyZJdUF4lTwx5IJnX0kGrE1lPev3O8XCkBOsu6TyU
# DATA 7IywM9NRUpyMXpqNgkQONwpKszPuCQWQ4Y5h27f6mCxP+KqejMa0O52YRAZwxCmkHF/yLqOT4LjqB/qmZd0/G5RpyLysRJnzZ2MR
# DATA rQJ4i/w5e4/8Cxjy3FQnemSUDWFu8p6wB/+3uiz8C2jYgobQBAhuKq5bWzStj04npOGObMyy2x8zTXDEEFGyHegxbr5ZryvtY9Y+
# DATA Cm4VpM/+wne7UNex179znSugzwYqVt3Apu0OAlhIr2E+ECYvn9xkNnlfGzZnzboP1xMb28A4x2KCyDVDfYyQ5p1pY7e9+WT70UaN
# DATA kI6nbXhnfWah4B8lqyPFFsuh6cGpjb9WpAVu3iO82+bq1yI75r/gLfWnah7VlZTunb9CH5vfgg7pd2BfhmVR19Bfq5kN7uS/+fLH
# DATA ZH+H2/cvyQ8RDfa//vI/pi4QZJvnmq+qPNuOk0UKj9Km3Y8AB0qxIM2E4J9T1Kvyz+SHMD1ra5ig8YW6a4Fal2dDPcArJsFN6Kfq
# DATA t58EJN6vptWlqgktuuoI9LlTKNcNpxAP7gFkz0CnIlxlc/UEtb01Lh+HwuasArBHjkagVtdEp2ASF8iP2JCrQOT9tPt467vufjK6
# DATA U1NkZ+ODsIh5+2hzp+Lt7vZDr/5SjeviBBK2HVKln8Km+5XckmQjF5sy7khY0T+iXvIRnap33yUDR+nhucTA/lHtd1Lu/BMO6efJ
# DATA l39JRA1ccqsHpI4Ten//gv139UTAR4rSob0ZFEi/Ag9e9Yhc3mqigburSoDwWvk8gfwdxsmjMx4PztoutaN/IC4LL/IOO9WXFCzS
# DATA LMkbgnLECHRIo4IsDVR+n87xQR2eb7d3Hm1vPf5EnVX8pbbXxsO97R3zYGv7/e3Hj7c/YjBVeQnl86GKHeHpsG06Vsaac+bFUUdN
# DATA pOkUk4iDeqKfEHU4cHZ4SJC1xctUxCRJVEREKZ5m6rI093PyEkRXn1+zuwHsCiDA7OsEpJeKCxnCcavFFY1rLwJ6F5tVmHLC5rNv
# DATA 7XD1BBCCA7ZFHv3+fCxFcRVV5d2Bki6dljmGx1wp2F9RaD5AoG33exLEPYguCPVqYjeRYZHSAZPqJe9xM1y3M5M22hva6AzRnctb
# DATA YcbQYHhmbWldQX0fWRHqWlon80RV0YxSKtloCheU3HwSDLIAOOgajwEAaCM+I45EFx0FOVY5vWUm7PVKdTjWLTGSpaBq9SqoWz2T
# DATA lTuLqc+cpzpdQKL5T4pC/hNKgOg6qNuGz7XAGO6STMp39sbhjxHn2XbSzjTbYSGaBqYmmEMTQgQlaFPNhhrrtZcaCpR7EUhkTDE/
# DATA F5HnlFCGVOILskYkijGBDeHX5EBtzSbIVdB1/5/RwRB9CVH0xliSUGSuUw/r4AzLf6WA0kxyFz7ZT0FfsMsPjVsqYy63T9S1UN/i
# DATA TDwtkAqX6whPbS6s5j4LZGB8hw/VPRtwL/jeTR+hFa25Qjlo6AkFHWlPerj4uDdFVUEDuoj2RzXt1MWKdvmbmZoFbaWG32N1WX45
# DATA mvTMb3WTmL9yf2/jKf5cKk9cUxcyji9gRZU48BfkAU8M4kfIEX6T4EIqQYTjlkBU//Kv0eT0L+UXUAMyZlUWtRr0HWP19DLVeXiw
# DATA F+CvP5vlgPQKfx5NOsenNo2KAy5UthSMV6Rx0lQB9krRWDEYINnOhy9qoJLl5N0SoObT/IyfmqpjUWmdqeo8RKZN0j+pfaeZv4IV
# DATA 2U+eTw/eyb4D+8CG2qgaOXoGXt9oNW78m1SSUUiXnYOSu8a1EkoQSFGNJx5dhRcEWAdJAkx5ChlN2k3oPtCQltmKurKjQee4aGGV
# DATA FfYErh/+0ZmQdSJkzK7yTtgAv3KgdtXnPOHjyejVGam/qR/OIa0nn/aHvVba7fR6Z6nVu5i5rX3n/jWRVrSxfJC5k0vV0fzWvhOU
# DATA ZQsn6BrBownlUZY1DQ2p+Qnch6MhoqXpD5dcNCyQIGZDuwzD2Drw8HgJzORvSqcw3Sv9Fzq2Q80PRMIhF1OLtwzMGoU+HveHjs+7
# DATA PnS8Q2BSTrM/qT0vbiD6/QTNt8+Ld7La/p/cU3u1di8LoCOFNwSNh5MZ4j/qLOEC0NTRo5uIuUd/3zqgHRezIClRDLnhqnBYHUpA
# DATA Fj+3Oe5DgRQDIAngU0F4DyFgINnjKdMdkYBvOoiK4tRxX1Rn8DaXnqcUiUqVwCP+W9d0rmsKs+G4wVWA73FEQVayJ/R9xOFkiPyd
# DATA J5SqwPN2jno0rMqN9caev2M8LBq4aaCBLFn2H154l1ucR43nhtnaw70jswsWjjaRd+p8zvOPwFTgdgkc4mcoQPwcZAUUEr7Aa+bP
# DATA 6MlnIE38Dn0VPlMSxd+pp79BpjPJIUYiJwpyT15i8CIDlxgK1UCFknnz5d+m5WB0Jt0mAOrUE6GWCeQ0YklGMWyVcEAAW1afZI6k
# DATA eswSJlRucgsFKcuD/D6hchRZmdHHYfdklfuqrQNETzWarCCzGOYC12nmsQlsPkhABX+Vn3+OLToljZenmDV6j3fffbe8AQRiv5Ar
# DATA onqvM2v2+joCxKwHU4+mnOvIqi3FZ8XcE5mJ6YaGLxB2DOzjKEjWbTYOmwhvxj6QWIKkZviQw3oROLRKpgwhykyd+/SXA+u6b/ca
# DATA antth+BGgB9orYcHK8ZMhXDFcJKJgxHspie7aMlHm0RQ+OlPRkO8EdOMqnvDlLJxFxGJqCTMgecJBDz1uZn4fS3Aw5KgL5jQvWhi
# DATA x5cZbRKSPfKnX79IhVsBLiVqOYNlpb6AvAZdsVl5DtwQl8WkPHG0AZyDus+6T2w3krUBC+kTauV679oc+fKbyd5JrjhuMU30roPT
# DATA 1JlNT0aTvjp1/Rc5Bx4O85fQqXsszlI2IbJ7jQGQdToahTk3jrR5qj8s6wJqUib9Y8RfbbnHCxdEaNFNYB+te13QNd8LJDJ+YLzY
# DATA if3ltQMCTNVCcJlATYKnkaJVi7qrUUnZcd6I0hlxF7A1natmmrRuFy4woV3+8i0qyZ/bHf5m3yl/gE7pUK0+pGATwF4BQWf8QPPQ
# DATA zYMu0EdTPkgEsqcY5p+qXb+MQahWQ8KPUQBkqEB+pA6HF0xqK7EnqM7u7eJMQXNHaZ2TbeleaooDvl5wHHnSaTB4p+eBwBiTlmMY
# DATA xo5lwknd9TdiY3INiuqxsr9ZeiO1rvgabLCvZKHJeDRgbzB8phZgGe3gM3YvdIA5pe5Fe8VHUA/3OUG4VkvUkxtC1wKq8X4Xjc+M
# DATA j+K+R8fdXU0mscCB1yaSzpD8SgdwGquktwdGZYRoeMa9v4KKa2g3rcTUrkwQnYwLJvQx8KmAE9Dt7GuP38PRaFCTWHH8Nw16d0qr
# DATA YAgHJ9zSsw1bBYUaJN7NRDePnzXRjUPJM/kY/qjRNpK2PB2abKx57gf02t/nE+5C0wzGDrjgERcXQtaATgIxZAEaflqsTk1daW/w
# DATA tn7fFwM9aQZ5f3CyQAawcs7CnzBJWOa2G2engzTsX62iAkz72Ji+gsNARmgcNzrK+iWyIOdshYdDZByBtRam0+gNcnBRCVX2Wpvm
# DATA Ku/r4I7SPs0Vr9QPwJqOMqr8DUyFf/eHCBIqH5GzmuIUk/xlZzCQt0yjxLPSC3ky1fQbm5PvbIzhebIqwxngjAAPqVEmVKcQ3zq1
# DATA Kvhaa3EN9f+h7lu/Agv5l3/Ndp6fO/cqc2cybcGtDPV2qhSo8lxsBTDO0w0L4uD/1vqU2Gl2RH00iEa6jrmq7CdGBQ8aUyC3WnJB
# DATA 2j0YzXpHgw7CNKbHXTjX2YI+Mj8j9CJUZgJAjkG9+i3awv4p2Xu8WzIotf9Hk57RRLNJZwGrkdXA65228JTYL8yMAOR8Mc07aJgA
# DATA Qb/XGagv32wGfkQOFqDC/XO4dMOt3B+/9h4xXXLtBtDnXfXuiXYzN/3M4vYyGiSMfsEBLjY+uP5/xurqL6pG91mokv7pl3/ljxpV
# DATA 9nj2xYmGnzVDJ8zS0g//YhuZo6eUUOv27VvM015NOmfRRiTxIeFS/p7T1CYV5ta+ZZubtxZozrQzjy8gEOfcnQAyu3TGfWwBhBc7
# DATA W3U7pgs0JN2av3z/jUwJX/5tsv50s+4sFsBOMA7FT5OPVc2B64JFnmDXBV7A4qQzIe3pHGstO2vELK9IiB15JmIsg1rJYog1iVIi
# DATA 5ytGS/kM1S+vxW1R2krglprgwAIbsxXI7ACa6BtG8sloAJNRMxYrxyhlR09Mi/GqrGlqAau38SCMTuWS5ytvTWdiAmSlzyYIFL6f
# DATA qrHvrx5cri9Ba3KWYa0e0TDDunglyW4Hx4NLZq7XpJpMlxlXzEnVAAVxowVyp2U//OLAmYzqThmeMv8M/meL9xJXylZabhvJ639E
# DATA qvrX6GPyUzAP/hyLU7AcmcW1VRHwAr/AT+k5c6Wf8sNfGQAdmhJPnlIPUV8JL2mZUj0LVghrmdlwBRLDeR2eHAu0C6fo/8HYur+Q
# DATA U0MeWIiWY10SyQoqSNFhp/vpbCz8F+gBuVDwiVt2YBLnZPSl7zlxtM4NDR5ZMom0VYHirQkldPJzRJhWrRVAKtaU4kuqpk49Uf8F
# DATA J0fa/k0rV5ekWb/AJF8gKpmfdBlqquur+jE+AYDVpvqDJHfExKOBcLfoR3YhEFwrpF+XfUVFLJkKgUDJ25Zf+1y9mlt7jhSO0JMF
# DATA fJMU29ZeqO7zTstCuNBet3Oq6B/FxnCt5dXtBX/h1Qxevs9zmHpmgbBOcUF2q6ZlyY+OFDsCTWOLXU8cCnotTgU52UTIX3GU56bT
# DATA DgvTOzONprqTTh8aWEFoW1wVi9qCXgmBjuZpW1RZNjejWr3qLvwQipH237PN7DPKBessopouM5UZY0Zz5TqkIGxTp115BWVwDy6T
# DATA fbca8pZGM08ApHpZGi/V2NsNZlAl6klbHKajSV6c1HTQqel93Zdn6hVWAX+tTEg3uVS1iSa13Iu1nu54lTg62Pym25HXAlUIQYUX
# DATA 76H9EqyqBO/cHzaKfMr5AGopZ5IgbZ4LfIE2fUCfwI+b8ezv+JJOED1LM8/sgyUcsw99Y5ICgp8LOcakpjmHhQbpt3GPrLzoTFYG
# DATA /UOLALuimGq6uKvy/2UuV4ZhEnTrT8gT9Z8oPMTEqRufU19joS7pStL4r/L2RoLFzzG2Xcosn2knJPXf/ygBo3COtX7uPAVlDBCZ
# DATA wz6mb0g5NR9xJHsm1Wnv5hNIEKjK8Pw3S6cGWWGn14bM51oIF8BqoEwe9H+Q99pmu+zzJqhe0Go7rDcYYi24AUSavxVNdXlDOmMO
# DATA 9svqgRxuZDtdVHcpsr2rxghILGJvHogsjOA/LCbKqTicUDN097yU7GZFu1xEcLjzcpMWfIIfGOQGnGzrqW12EM+rCYLwv9PJH/Fy
# DATA aV/uU4WI98ELqC9UyA5kSa5C3QOcALMFfcH/q+9jgbEQf4WqwC/AZVNfAX5V6TTOR/oeeVj8lrEvf0ISPfkFlsy1k1zr1Zk9BfPo
# DATA 976hogfRKvZvErCIYwkw85Z526mtfToiM+vAqsfXiNfZczIqMZeg2UpAm1pOg0mlzMbeT3e5B+4WdywlT3CwFlhfbPVHOahLKb18
# DATA 5X5npY/5kJvNAj8ows3DXtJZuFTsjXEFRmXyT5y9Arc/YAHsQxrfXj7+kbNy3C/pvaV6LI4L55Izwpma0vBtuT2CBWgsvI5xBihA
# DATA uzEtsi5fEun18t5T2KD4HfABrwRZr9TGcoVQKL0/xyJYT4TU0j+6tABXsmo70q2KoWE8BywNtvy/kirZu78jaCXGToZagS8WYd2f
# DATA M5quC2tDur6fYZwfYKD/1uqXIyOPDdh/o4UA/Nwx5UNJttTaFfT2BtWmDYRCwvReYD3B/cQLsgsdbS9jd8WmPRz30u69uREWpXje
# DATA 0viXvZfogykFpxo5oTbAwjrnpiIuVMLEDz5JJv41UOjaG0wtvmyuPUWoBzIXZNppJrBcLrIlzG2ar/nVOoUrqBQclz/ZouuZaFbC
# DATA yYwTuBnpb7UEo69wuFwa8Am1QM7AsnnugEmyYE31xNh82tPumKMBLxED+V9iSKKKMm1Bu75H6E+9S8E9IDMc9cak6Mt/MHENYFxw
# DATA ihvt5WfIyqTCUmsxfTdVzg6EitPPUbj6CzdAymp+jO0Ld3K1uQW+0CV2Nx6/v7u3sf64/eHe3tPd9tPtnb1FpMAjY3VJzqvqurCK
# DATA 318ywrlQ+xqL6a+Rd/9Uk2Yk6VhJsqtHppiBHyblAq3xxIMNyHD/hpgvHdoQ21vW6L+oas0SAJf2cisiLGHuwaqTqtT2IV1cK8Nd
# DATA 8P3PTEPSV5780XqhhIu+LnH9DpkzBA+kOvYdKwgQcseg4Pimnqfv72xv7bU3th61H20/Wd/cgiumtB6JkT9d39p4bIvpN1boBfsG
# DATA JUoX8VnqoTeJ5KoKQVaQV7faQuSlpIcWPFatBx0aU9ji4tNG7OW11qKmG3fOlAz/7L3202fvPd58qKdCN4ThAWHwkQuVWOWEuz8k
# DATA by0zL/uuqhMVPENUxKLA/7LzIl+OQL8ZP94lA44V2auRjSNsYtF9wwV1qjnJ1lqEpyB5YUtajj3bdctYkhcimpVcPBiCoUtEVJNq
# DATA krrkInhGqEq0KUXAx7VIc3VBfpyehbcA55pQehe4tPCqGxy9HOY9p8GYM6O8ibhf1OObMKs7+umDTGyzOTHOVyYQseN9sHQFGvB1
# DATA HsLzCK1oVlCKC3epeZsFBOqJRlkqXfh4aXCJLznbuHZk4LNouSL+urn05m3MX6ivgm+4AoBpv6yT7PDIps6DfbSo4q8MtxJ9H/PL
# DATA 5FJLwfVfE0tyLtc9wBgBDkYQgemPjIeGIMUevicxKBGbwHVemOycav/12oLiG8+HshNKYov5guohu3orkeZTUoCbCySVgQ6iT1+1
# DATA UNSZTUepHxjw5hZGWW+pj6JM5sLDsgWNTdrzU8SK9dgW8VdErW+pExY33NI9vrLrW+Da+JmbMu/n90ryMJiwOe/ylFp3Ar1bUUpt
# DATA 4X+Fpa/lGE4UI2CnW/oHZVuwALZ8e2CIZ51PIPu7oqm8yVs1h97Jw5DN2baGPFQ2syv2VdFK6xzmWEplLSHJrL+Cc6pKXcNkNU8p
# DATA 8SMb4sIeql34UFfZChpBz2ZU27S4o56nGDZdPQYZuI7UrWxSkBr6ExMj1ZlXoe4jOSDcuMGfemQLZ0I6rcnAhFoKmRe7J2BYHeen
# DATA cKbGk/4LReDwZ1bqQR+x4qm/HJfshX3bfOc7crhpl8GmxPBJ6JMQssNUxAGf5ndV3KcpSTb8jtXklYgDXA5Vigj3MD3jtkv5dUbB
# DATA WOjT7CkpKdy3bYbkXkwZQ7LikyvKCPMqupq4UDZ7sXtmmSAgl/HAhu5zL6uDHeyX/nV0gbFeay3Q/0hEOrVqfUjpgate5lY9nJVI
# DATA oPqnqJ3wvF1EE/pHthTPERCXualiV+rWfbqa2D1XgakN6jHhfP5iVIru30weI3YEgabOCk5sT5hBaZGMZ4dqRMmznccJIfNRvh6G
# DATA gCAkJDXDk7woGovpfCi0BxJJTvIB5YEZMgngzUsegaXxrfzZHGCq0iwbZaYMrtbD0R72xoq3SPood4SuCy2p2kSx8WRr/aP17220
# DATA Sfukpo78l2NaHVwW3UjmYO8oyrDgiMq2Oo8I4YrM35d2ZuMvq/3ZwkIHngVooSMVqQYupbEpbbqYSnoOfYrq5xMGvkHb7JK4YjFQ
# DATA McPyTKUl+GJRAms+CulPnJbbDw5Cfu3VhowE3P0MwAPHAtqOfROyd2AMrI3ZLRDG5CTvT2xkNQvFBNXxasqQOIpznzEdsMHbph6w
# DATA 7JGbMVjczONlg7XrhCdiHmiKTsxi86yH+nKiaIIN3fWc9mRyNoq79eKTZbC9jFOeG5pLaR84/srpixlkilcRxruDv51IwVgxgwxG
# DATA SSQYlTsveH/o6XdAKRdYVeadcqzonq5Xk6IdjFKOMrKqM7c5RSFWfpf54AnxSF/fkK1tlCZMnUT+uDUUJVmtvxE6usxF2GHLMQre
# DATA OCGMMxwm5Yr30QyANZK+RZzsBTTVcAvntwexbFZFjCzzhgtiw8HvfGyitrv5sjqkk1wGePfycWF+HM76gx7HxavrBapVwAOiAvTo
# DATA Rm0/Xe4xFCVPE3n9UpXoboc60BuUdstF7PUmKOC2ZbMVld6IiXd6Z1UB2TqhN3tza4f6GqrWmyEGqoWsb6hu1PYBOz5/lXdn087h
# DATA AOPqN9MofDy4GBJ+AO4s01JjrHZehomk9Tqg3n95TNpwJFDQGaASkG4IAxjqCI8/mk1bt1ZXWYFM6TBEB3fNnxtu3ovLOCVJtxRy
# DATA SpLRr8nrX5Exc1lHpn3546jXm42d/VzDDhE2NfvT/QLVLOB592t1EBEbHy9zTJeUtAdkS4JBc/RGObgj0SSKrTigWzIciUFO8wx1
# DATA 5r1lqJbuyxx6kUXxdbk+naXehg2sg/DhfhbZTZFoA4vbujCTXNCCIRmfiEPngBL0z39zNng11jY5pS2u2IwkRKlrE5FUYdDDtFg4
# DATA Dp9TvEcjooA8B4KYv1sx8B6YWqlo0JTrNLwRKH/JVTU35Cq40szRvggkHBfyJbgwGG91azSnCiI4WTwMBjKy+L5FBB2F6m3Mhuil
# DATA d9ov4NrUHn3qVRe6UbnCA1VTF2hYDIDldcICY9V1/04JtplyTkWQrcXBke6CmcW6tl2dK4G44Vv2fLfcEx0Rj8hngMQhJvtqF7ZR
# DATA Sbs4YQlaxREDO5rTpIh5cU6a9tAsYW/cHnmVZUbZNo8ORIUAR57CSHI8hW4TEqKcByBUnoz28Gl+JoGfL0mLLZqwiHcz87gIZAPH
# DATA UGq1vA6d+CW6GAHX+Q+Oav6rP632Ih/AyfEBlbB1LrocF6hWZeoGrrV8srCoZ3uQgsSBNsfQ1Z/MAzdvJDIPu/buYl8xSD5hfFUd
# DATA s8iVD4wje12Gtrhg29gFtrahPpBsSB4h9ROusYGhAQrb9rjT1ywysL4gm7MP6wSRRoUdyKd5FgRP30MSnc3rU5LCrHzZbc4ylqko
# DATA g5IfhsLRisNk37dIKDndu/43yDemlkUymrK9f8oa5nM95U1vBeqJnAMOKEIOLx5nDRG9ob5QcypLAjKwLHER3CQWP+w6yyvd3Q2q
# DATA XWSWnc0qGjH3/ihT1L1CmapupDybj8RhCFnJtUejM17TF+o4AQjFpqj4x2KRFv6waxHcOaopCKfO5kyNlb/IsCflrrpr4L9sVW9W
# DATA h5FG3XoCrY3rK+6ImwcMYSrFwfKmfYoWK0nVe3JmMOKKQdArkIPp/yu+ipDF7Uk+yBXh9ZhVbHBa66KNkI4M7wJyNV1GH+1u5oN4
# DATA XURBFVn7aY5oSGaaZVCIrOOMoYmUAlmSB7H40IEVcT8z5vdybESqyR+pUXh5E+uXi1ZLOeBQgS77WWKxLJsbUwt6TvCPK0yV++mb
# DATA TZau661N1/xzViVul4EoLqiNjMgXJvKjpT2Ym9HbMgMwQqQZ3oD1ndhRv2ESKjQioP4Xq5N/yES9kOZY64dX8ml3BUut2IgRLNPp
# DATA dcZThrz0Ykni98MFtQ2l6dkcZajJ0cZZNvBHTbAnGcxvZCeWrrK3NY+kXnCVDVBsmjpQ3pEbaLDeoSYozeZBTGhdURDwtjjbWFS3
# DATA FDA0KxUZac8nuVG5KCbyCK/6BTVXQU3tQedsNMOYLYeTh7xmwQMZ8JtS1h69kMCyLC22FCyWv6e+38A/FSkWV1ZHVeneZE1WJUPL
# DATA F0qr9IYoeyadXxmmjT16zShOrbcgMYhOD/nGIOME4FnZQi5FbweXCvWCXs/U3eSJvpQs4phJvoZ1BvN50hnLO8g8GNDMJDekXNeo
# DATA 2Cdy0lxEH8TXRbNsB55PZExf5OhRm+GW7ihBE6mx7Yy88GUVym/L4q4ZFqcj+aNdcVKTeHXqvFXxMdKSimxCTlCNyx3Ug1q60hn3
# DATA VwDve4XQaFOyhUMbtC9WNG7WGFBOyK9d5A9uoLGrTW9r3jvkex+qGR+od+ca27qXd3oMyo5TezpSEzEa9rs1UJiv3SSEopcnAEYe
# DATA FLhvPm+WZ3ynfJfYJUroh15a2vJzB1NfKnalZi6WYF1EZ/or4wpvxr+hRNgWqxY4G6gJjn90OOqduQDUuqeoCatBPlpOSwuzVQ55
# DATA 7qULgHoFJkbkLe093Roc3qrS+7Yk79p+8Xikjs86OBiBYaeOccEVEOmke7FqGtS2gZIMLVs/NYmkyHlYp8P9MaTY/S2Bu0AI9+8w
# DATA ZvLnoImLCPbeGjAPknmxG2CHq1ITEUg+AYIo0XeSh4nX0LVKMUZVKoE0WmmRPHu2+ajhy4WcfRj9rRQdova7HPpze/V2VkUWFt98
# DATA 8UHXtndxmHUx5XV3KtQwZCJsaxMubCgLHslikOfj2k1mlHHVKQVrcjzrb72QfIrc18pSXs0fvf6F+vsfXn/BplCAWiWUnlgm6DBo
# DATA 9tcmGYvOP0Fmyzcwf14Tcs58/fr/bhEHfv7l30Dor58uBkaXRnS0Iacrl7uMNfZrE7z6xRhgMWqdyXFhk9zBL6CvnPK8pXXUqad6
# DATA xs8aZI/CPx2dLz4BraQNCYpUrHuZRjpuqq+uwkybY+2hDbJgFWD4WSZmLszW1homqqGZQ3RJk+5nUiAHVaXw78b65HgG2+cpvqkJ
# DATA +bbVbvdG3XY7E182wDOww5/UUtOzFBwcRuD30drXliFjGNKZGqT1XpvuxWgwx/TRyADCxRpUN0XAe6wj2HjrKaXZVJxeiXE9aV6M
# DATA f2slFae7TlrMekyore6SksCWjdRp6100dqa6crgcLp9Sz2zdZaDSC9SFvinZvbIyjMjMxapqU3d1fZFNIaEt7pmULuBTtRSe/U6H
# DATA eh3ny30Uzy0kL+zW1DMssNXAyT0Y7QYIlTboAXY/euRiWfwHShe1zKEYw5GLv1nzDhqQXL2NgR8SyaiEqOcmcyLDzvS4oPMITRUB
# DATA nef2ErFPE2qkgtjpTkpM0D74w3IeAfyE7pjuGPg3LQL/4Ksn/7JRYvzAoI3I3xTijL8lmHeYVACTYHtzn5WTOgpD0+RDkgxJSgT5
# DATA kFkZSKV11B1OBw4Lc2zCHr0tzcSNGiN0AaOkdLVUcWzVlYyTcj/c2Vjf0ym4dx59tOOn465TMjDbDN0NisZRDxuQeaHTlyleDaAF
# DATA VwDC0TSO4EUN/lPnJ4+3H363vfGxK3a63DISDkq7BCX83ux0XEjCP3fTaBVFPcmHBXhid4puv99if0owRw2nrZsZMCC1sG10nWu3
# DATA cb+227Df2u3U+qEW/ePh7BQXHP7sDBq7mx/sbew8qSf294fPnkovLXpO/9SoApOF8kZbXfPRta8/renLiSPoEEeUcklNiqNGRv1u
# DATA fkaiaEQqJ/Fr90xR4dONV/2psNd6UIA5VWZwaB6yAzvuc27JE+MyHTb3+h+tqGouI0ZuDVwmou57c1z2EJhKAqEwLAyEUf7u9eeI
# DATA MvmNP/zvkv877Ux+cKjoxvjsq2tjVf3v7u3b+K/6n/fvrVu3372rn/Hzd9+9e/cbyerXMQEzcBdWTf4rXf9vXluZFZOVw/5wJR++
# DATA SMZnio8Oby1dv359J+/01HnH7aHu6AALhDAf6MyNN/cimZ5MRrPjk1gAlSrfULUsMY/Tcrz+DXYloDJAsXpT/VRd3fH+zD/VNe5E
# DATA Xbj1T+AC+u9RsYTOJnARU0U0KwVJWxeZmMYUldV/Qpv6b3md9545fXU1debprN+jPjDB1H3Ai6Wi8uq2rBhLd6AGlBh7Kt1+zdXS
# DATA XHfUoPkebtKAsyFESQ2nY0is1O+pFzLnEbmeoADAIUbWWX1JundW5zPHuFrFh4pprz9s9IvOdHpWCx3k3BGkT8gJNBHBTaraSR9c
# DATA 1EmWHg0xvVuH8MpP9ffNxJWEuUu89A3+t0bDRh5FIydO0x+OZ1P90kzv1mgnJxW5r1YFxYp+x9pVHhrFotCbNhevwX0Fb2pKahmD
# DATA uQOEyNPiWE2/Og5qy9chuaNqY+78QMOmfvUHmK7z3j04OHhcjijUCPVbEN5lB7M+7tsettv9YX/abnPPSDk7+lRthNRBbbHKZrou
# DATA m1g76Kvj3M353bWD5DlpvQ2IwoVRq9ngPLC9uSnv3YT3lBWe/tRZ4aMeg94cPVPPOnYOUN4czabiDKj5NnXrmtP4eFotDXGBZgvb
# DATA ezPQtZvvNlbV/1uDwWIGcSgDP5rNtfRikR7v5KejKdO6Qt/oKTqBlraTUGry3d0Pk+lsCCODwwAlUhleNDhq4FriX7igtIImq/sK
# DATA yO34wv2K9yG6vn28/P5o8rIz6eW95aeTEXgbJnY55Vv1F7yzM3BBc2eTuiwwQZwu4MLt0ELGDnFAQdy2508eOwNRgeoSUJyzJzCk
# DATA f9RSOzufO1FimDBKzAs4aI4x3FOEba6wH9ONG3IeLxykYbMY7l7gsvvpOiV7/QFHyYOC8b1cXV8nSNPs535Oad/RFg0XpblI+aOa
# DATA f6DZ1xc+RroI00JrIu5H+DZrcNksPo6HlIR8eY/hlN2JerX88uVLzLm5bFolPHPbYjizjqle8ZBcUWjYVhOImKzdEugtcFI/2Nhj
# DATA a+patoCLrNoo4Q7bEbsH5gesdrh1YAJb8B9DtluGfDtwKKENBK+8Yl/T1RoZgraJ3Z5nFHOz3bsmqVs3tUFK2KXKzFKA/cwVZcmD
# DATA xP92nrXIJ14gwuneQA5idRGdHOclHl7Mlp3krtSTmP/wpYxExoGMJIiodafKShjisLroQGZ/eTUDjbt989v15M7qTfjPLfjP7Qss
# DATA pjfs/eRmvGlpylE0RH+Qla5+ELU+b2FwMydHnf4g7zWRYyTac9YOIpOBa5GFqEVtVPVkjzZvzGJVMXm/91lRnwxz1NjyxNwDsyE4
# DATA TJyqot3k6fbuHuwKdDX0I/qgc+p2dzqm+CJrjAlztdcwkv5IbfSpk9AxL2YDOMS9aUPfWBCXz6u6DgXg2Q9U643ZtBtTZZVW1i9G
# DATA lOCYKmtwnH8t/T6w3ndWV5urq160AdXVmP4ALBHxmC3THJfVtdI3rWiH+XzxF51Cl6j5pRu2z5ntL3dVdfr7wq44fJFPlBxagPNw
# DATA 8WezTg9kutG0Q8lfASqk0x+S3cH4FMPNz2HxnNsVaiELuhZHBdQE32UmalZngwGC09cm6f768vc7yz9YXf52e/ng/Fb91t0L9Y0X
# DATA 0Vsqn5LI2xvlxKyP+lOU3nsW5z+hefA25iRXH2Kkkcj53D7tjFFAoTsRCCjrD/c2v7eBZgZ181J3J3AaSh9t7q6/93jjEcph/VN1
# DATA n8THjzefbO7R0/zVGGxJ8HTj46ebO/R0NGyfUPYwW4XJ52Xnjt1XTPIM27u5MzL8dDh6OdR6gUTXtESwHKeAzqja6WHidFp0ds1S
# DATA 3LiNBQiDbTWreyXgs/Z00jk66nd1Gbmsq8n9FjUBf3x7dfXdtW9/++ad2+/eXv32t9f0rQVLYQ8iheaNbnOILq8J90Lt3RncYAuz
# DATA iOBcfHyGsllkZG3YvdO2LkaDSIcjep5mjdl4rGRhiw+m6zM3lK3t9s7GrqK+ai0frX8C/3y0sfFd+PfJ9tbeh/DHJxvrO/KyUrZQ
# DATA hWptNAEHbWw+sd0in6HOBA4dogccBD0CLoANSdOtGb3t5z1Tj0bzx8+Sw7w7AmgCU1AeA4Zmpx23DzO5r7fkwYHcrfYxdsjsbmug
# DATA 8Bvf3mp/uP34EdR/ViT6DNxDq98LOq7A13qs1TY3OIBFz19aOmIJFFnUDY2inKyw2hJX5Pv5ZKQYaGdYJBAjiweWgUUkqWgkG69O
# DATA OrMCvea7XUq7cqp+J9RAwge84VxwYTM/aPmNmgOnZnPN953hecY9ZSmMJh8X8agqXBhTqMJpm5pdpnPm3J/0Frkm94jnb+Yv2Y6e
# DATA W5p0qNTum3sWRic5mk1nuFRDsMkVCTrdWr2SvF7Htqq14EG3K/bQswK8lChpkxJokh+oxb2n5OWputZTF087Z4lqdUi8oDNABIik
# DATA GIPAr2lH5xhdUZccVnxu2VaTPaX1Ftcp7g1tX4cLrJUz6DzQq5TyzlgaxI+1NeamInbLazeXb63t3bzVvPNt9X/fDwA1Uu7pY1jN
# DATA 9yBmVLXHJNx5t6sJR9NMLHhMIAvbBPo47Ax2ga8jMBKIq5g1E5y6asjvsyyA/EqFGQ/8r81IFClklM40xrlI+9xrd6ZpIKbt67fr
# DATA BCjtz534VuTy6yOAim2Bn6UyW9BMENMWuMfXuFSWLKs1fTGAcFCctdGfkodAcdLpjV5CuGghhmGruQz5HoNmpzsaNMVZYJELta4M
# DATA T0TaZ+HMoL9TUhcmF6rrgGMIwqzZXpOXA/58phYO9E41MRSt6bMDfKqfYEk5VK94UdiiLsSE7ptmfTyffjCLd1/QCm8uva9rIZ8/
# DATA GmXmZw6JhFlWa7RN36wa0lU5itx8dtbcFnRP3dNA15DMRTOHPn4LZRt126cS8OvWzUX6/FT31ehjHVFViqkczaP+RFF1knMqRpd0
# DATA 8lGiIcIpCkwFwVLFe7Y1SsItLDW7Mn+QkPodGJxyrbaVZYUTVFu918QjayB2p1CnakxA9ef+8tqBv08qrw1rd+t3b8O9QTWXLbIw
# DATA Muia1Lha39dJihMwE8GOIJ3xID/udM8inrI8geHypFgF7juMFJ0dhte3uuFsxr8Os3XxTQxsM8Ne3uPRfDN5aJYmUUKR2ixTVFFq
# DATA r7Ukf6HG8PIkp/pPUXODHLgDiFjgEgUSDF/I8f5IlKifD3ooZTpXNntwQrLiUg6kpnq0ll/WYwysjHMdGKLIeNzUK4ck8Rs9L2RF
# DATA 0NsMfC5BqtFvERzcv2/j5OOl1SBdR9n3OmaRuSY5lKlXFgnMdrZuNTn94yGyo/NCzSztBFe1UTi5SAvyYUH8MnN4okwcoUov5IYC
# DATA jmd7GP3oAImW7pYNQtLkpw2N1jrjvnP11mRSPdda3RpqnyDKEKIt0My8cni2rPcOxmY4NAFEMhM01jnKwTBmzQQS9cWaPqVDvrGS
# DATA SoW8wMegoahlUXuwTTyGxiGS6x7C0dLxNgXqmVFeBPsOWnYgBTfZMmAuLY8eHR0VuVCTr9aTNfKCcCvVaGNz5+o7VGNLaw7pJ6Ir
# DATA /REKd+YNVe8yNpRx4whA+IogRPdT/OVmaXRe4ObGL8KACChoVTgI0QM5Lxajqjj97HygMVnVZQ4N0bhC90gbqB92EoQyTNS9uz/q
# DATA pV48IbgYMxbrPvfmIIxPDVVOGQHI+Wai8n4/mpGxJGdRjJrGkMYCQd2gDyZvpBeMmQ/Bl7QW60d2j+ZC313gR+ZnUsUSGE+NS+L2
# DATA +VAJxZ/6rNCZEOimqOZBrJYydYp2gdTDpjWynF/Uey3oXrzSDayC76Cg9M7BOMU6DXTpd/DG2b9pmVrWWAbnPLimPq28cZvUhwuH
# DATA YmARDRI3G3qO/RikRz6hs+l4Ni3LZ1lmTyZvGNNl1AbAGhyCLVnVczgCbxqoLS1JVO40rujaaPBCG/5MWQbXIMzkguH90OFbo3jV
# DATA Ex95o38kvpeDQkfj4VlNvFW8AOrPFlGpqnGpG3wCdoIzuMg4E6Aj6IpG90R1qCaIrOgab6cW+ErQ+OlJ23g7SMlXFHM4EtjfhbsN
# DATA oe4+fLa7115/utne2/7uxhYQ1x2duBV9oMg8nJiEjFpF3HKqerK+8/331rfaz3Y3drbWn6D6RetMOz0lPKkajEuPSEZpxPh4dU/X
# DATA d3c/2t55JKvTn0CfxOQYpwL+aVgGSGiGZ2BfVrCoORasntB/yjtd07R2wVZ55K8gE0Ace5sqIr6AV/8Cg4itAizKuPosSizTJ4Dr
# DATA Ydnzftr3JA15GYFtaOWfVks7eNMXbazQCj5UfzZfDUyfU3l7o8LzAvX0ZJZfy/TVWF0xQd+7xSbG/iHrbRf9HwiUuTpZKgsWFvat
# DATA yKrZFLZREck57pyBobYuVbuu9SUyOfzQ6ju167S+k6m7BVzLfKsvhYq4q0synnhQ130Ssv9BgCZtKpPyl8ag05cWXchUmS3MewUl
# DATA wKkkDDSy9Pf6R0c5Yp7RjeAeNjpScwa8REm8HjdGH3uTvJ67gseC5z7Vk68e6j9lbE0zOlwB2q3tuO4w3DhE7e9dT8CBo9T1G6vD
# DATA TWW77B1wX6CAEIa8g/mkknmO4m4Pte5R21CYRNO0phelDFrCSFu2TCcipd7DpOEf6gluVMzR2vR37oVW6oFd6YgFhWZyboWMC5AO
# DATA O70z9VDdYDHAdLZ/XS/Idcr2NNMQE1Bc63YpV0dXiSf06ZzPQFGn2Pa04Oap+9lFKruIyhv0CmSyQblBVBVNY/i3iXwMT6a65tGw
# DATA p5Nc9eD4ZGrs5pIjqvs6Cc+NZActH4ldBjeKpzc5ayuhxw/ISB+p1VPPTVQgGeaJDIZHx43zNxE2Z4qwwpjJqTN9KF2L0Zg/PVGH
# DATA BLr2HdzpifoA2BzaF85AYe136yFs0EH5eCGgTHSGpQ9QzLN2GFTYB6gU5QXXD2ga8ZfNjYMwGbzu8qKGxABsoJRkicnEwT1txo6Q
# DATA xXK6bmEfq2mtdamNQDpGL3Wl7laeBFUiPNBhtRQ5qIZpmbs34619M1m3vklgX1Hy72Ck2C3rmBIDzEIe6OhIDKAlw24fMLERNDw5
# DATA VAJqb3BGd8BGtCEnPvvNpzg+zfraq7kXv65iXuVH+SGPl7TZEPvch/09yeH8jc05n47sfESD+2GrGyuITb8ejomSbC7edV21PTOV
# DATA lcdc5uazbn3bV2xIsRUzbCQ7ml87WFOxvVfCJPUA+IwfRNkly8IR9ii4d4TBsTKUWRw1VcoNdz9cv3nn7u6zJ7vo10J5vjgMolGc
# DATA dNTL2tiDeT3JX/X6x3A8Uc2TIPMYU5JI9fv5MCVzEErAqI8XN7fjweiwlt5g0p9lLg8litxjLsbTdJ230PUDYHWSM8pC5jkV025t
# DATA Thl6CAUs1/HXYi6j60xQZ03mr3uJmG7UKxXY9Ew9Bus7i17Mp5TkR8d01MNDlUZD0a8UhR7GNKM8BA61qR8Kfi9SXJCd6DclrbhX
# DATA qYVaIs3Bog3g1WUZri46uB0959SkddS0t9bUDT3WCEppYXi49P3SukNbmXhd1h0lniwTOFssrjvWkzM0E5RGgYcf6JvQMt+Eqr7W
# DATA Ud3RgG7YaWuoJXfvgPDozuqqkB90cLad7Gay9v/96H+7A36AdN80NsXInc7kbeGo2rnRrfOCTi95FxGRqeg+/Me721uPEIu69KpC
# DATA BOdqNw7z1BAZzGFBUiXKl6C3IS+9hjBzCQKAzStpGGBOVRUtDodSzWblgbRr/zPEm/p5Qr7++M93b62u3nTjP9fW1m7d+kP85+83
# DATA /nP75TAZDZUwPUVEp16eHM86k16C9op7yad5PsYoJzhgiocgpAL6pZxZH6gX6kBC8WgkKN7wOMeWCOHkJwTLYOIy1VEcjvSP/pgz
# DATA 8L15ZOjJIH9lf8ym/YH5Ne2YWE+b8MbEkeanYyAVS0t74GKY6JyHoCcm7DucrXRpZ3t7T2vqCTnVlFtGGD2DTZItPdp4f/3Z4732
# DATA 9kdbGztt/jJdGY2n9qN06dnWpldjgUSpx/+WNdDQMFjZ0sPtrb2d7cftpzvbgCTo1jY7erki0901en6NsESTEfR4d3Nv46q1FCSw
# DATA P1n/uA2ft9/7ZG9jF7wZbYSLeQnPleyLY2/vbXyME5Om+8+G/enB0iMhhlltPe5ZVkPhYiytw12yNcynL0eTT4GxN9iVpwe4/hM9
# DATA QUvvoUdV61QJIX20PHO5pX3OEniwBMyupW56kOBuaeNV3t0Ff8GWOUx8kJKqFV/BXimiq/Fgl8gXErsJLKalhJWl/U1Csz1Y+qgD
# DATA TOq9s0jH1Fzotdh4f/NjmJ19OxNbMBMYpHjwHFLODiDFhn6kuOAhLMXzoZRmCeihR5NoSsDWL1qpMIbdABHDzRqF0VcOtCg5EbhZ
# DATA reg75NEcqgWnnqvodsbg69km2ZQeViQNpdbxvzJplZbmecGdKBDjkmloSaM/bjslMS9WvzuV9hkbegE30P6rQY7wNqsJ4ozji37R
# DATA xvXpdoqp+3iGiTfxpuHfaiSw33rCxbocGrv5FOpR8zfMp9IlJ3XMlCA8UVuZybSnlhSMfqoSNZjiBBFv1KwfTvo9dWGsJxgrik9b
# DATA qyYUnTAz9VTgb5aN4Wu0KOElEjwZTKVZ8sPk/ObNC8e0y28eJHdva5shXBlq40wrv/uUS9SIxmP4z907d27dsXdWqqVqxrTOGdgR
# DATA lnYtzDxc6MjazW/pnlT7fDWa4PVVX7sDTl+HlKf4EHqjK1ukP4+QrPAn2jOzc9ofoGdyf3wXgyrTZkpeCBZItD9OXTvnUXpOH14k
# DATA BezX5ByLX4AbOYS6shhPruWtpJb2+0eoADhHbQBcr0iXICNFxajEkuoBUkquxDSBMjm/1MnSjZ8TrKrdTLHlxcAMW8Ss8yLzSHRK
# DATA uA4wQcKJmXbHSQ+rPLfVm14jfoBtVfabz82Rop3kg9GH83WO/PwiOT9fAl8dVc8p4diqJzhOLNZmVnEvORp01J2Pic695OJiKcEc
# DATA 6Xz9gGroMyUtgCbzZDTSVxN16xhNwM1ueW1VXVXB0H/G/b6nvtJLeH0wus6P1dPu1IBr0+T0JqOxen5OewV002JGzpNzu/annTFc
# DATA sep8orIL1Vtbsf3q39oxm7fnPOUXsgs5Oq/0i5O8V9e5jbvamE/hFSAOmkpO82knGdxGb1BFeF/cXe53T9UZV/95cZdmSfV42Fse
# DATA 5v3jk8PRZLmASQGPdPmw0wObJj6bqEnP9RMYjjpUaorH5B5y886dyzbu6F2Gk7yjFhOTLo47kPpneToaLR/2j4nNLGv/E0ysrdYK
# DATA +qIaUB+cOnNLa2T3xhEF5pfsDv12zv5YYCdceaXOmZZcyM6r/wM5w+BcdkHvatRkzByACSyx97YO3QwgSlJFqdtKCN3aeLi3ub1F
# DATA MXzsn+uQblsJOjDdJgga8xD8eBVn7fWP4UOhToDOoNcUqBXc8jGgLaCDCLMMjnhKOElRjitAkFMcjvKT7kEPpz214aijUD6erdvh
# DATA KXiinvfeSTHrczSLqNNZKKRnYt/0NoClLU/B6XgMsq1Dk20b64WeGThUkn0p8SqyfAw65NQGtC0xPHHSV6vdYl4GL//MmxC7cn3p
# DATA WivtZBKpubRtzk8OUA2qIt2GN3GUIq1gGxttqm1OcSVDN6yfG86A1uzz5wbzv8E3AO5Gg4o32NvPS2fl/U8PYxWZDZn8ttCmh7o2
# DATA njFmPYcTBIKkUpu99GC/uXZTr7KW5IgZE5U20poR6igJOLIsNYsDI4sIpwyc3OHRlOJHCcIDP6D5zeEB8jktubsirq6pQR3C4HnM
# DATA alNWbZG6FYkPff6+Q2BJ2rbVGZKcgEueqLqpOn1GO8Oio2lI7Sjt5ehNGLLr54TZH+s4iufM90GkwSkzGlI9nOUu/vcI/5vyJUa0
# DATA n4VfVJTl9IbARl/2h73RyxrASPDfxuN+HZlIz4xa9ZIierqDEQTBoce9GtVDxdsORyhJgS4GMFkSPvFJd9JRRL1omNvJ1VY+umBV
# DATA 1S204ldbdXES1CRtjZLRS/B0J+1THxy58D4MNlB1YyRPLX2lLhS/6wNWKgByVk5KgVPhTUlqJJ90sflBbyG7tLGIABEm+mx8POng
# DATA WUoonxWPCR0IwFFMAyDRIUcnoWlBOzbROfQaEsm6bDfWXEhOSK2TkKO5EHEvLdo+FygvVK9aCxC8oIdu3SThVsiUsq4sPF100jHS
# DATA nQ7FnMVKUc79FoIPXKRxshZdKNmomqWrtchzBH+u3TmlPmgqIHHGWa/AnraAtWr8iDFaqcp1WF6MdvKjGWGnJFxe3y57dVRNjiYd
# DATA dBDWasrG6aegGhyD5beFTZErMEIuHPVftdIG7sXlGN66BwN71LPwr1C3B/8KrdGYSd9i3hqfXtNBmgmnhEGpsGUs1jpipg3OnBM4
# DATA KijQizObmu98eaHQ2YttCZ2hF+CBOdWnvSoi8B4ag66g1LTL+nXfjFUPQUODmuzGy5O+kkFT9cxFyFAPShOQ06ADf2/9nLZN8JoD
# DATA A70i6BIe+RroWA0Eu/ZMjeEaXg+UJJarX3PKY0T+HyWro9WbN6vm59kQQoGSZ+9/lIj10vXK0ENqSOfFFWZQdV1kIC5diLrhk394
# DATA 2thtb+7ubHxQ01/pvuJo5MOSAfvfhWN8g3HSEf+qdcIoZVMosp0y9FQBxS5lIfanmzwenemFGTBW8bWbXqLisjpqOgja9b9y72Lq
# DATA m6LbAf0jTggKg+n+6vK3QdN352JFcavn4EpAdWWVFBhmnHuCyUxmw1OeHXJUKmKE1NFFebAIxCWoRk2V2QlUko93kpT7mfmJz2rq
# DATA WFMqA2BAs7FO3Rdb8/KvISPNAl+hj5id9DiQna12GeDkurnL2Rdti0P1cdWZiC+SrMPpYNi5ytP/FYygdBRxrzhvQ/CefEtrLhOW
# DATA sDHPJLsmawFbCq7EA415EHyKTkcvcgfJ6aocimHTm5YYXM5UwUrPwBtHGCrUr5tfi6ECKShPk2+x+J+PA5uBOlzJ8AqznupO1NZr
# DATA WkXx/3tj0v47ZF8PgHtdgn3HJ2keUxVeW4rFIdibo3187nP8h9TMc5fpc+Muu3+KS8EmqBrwyc7y0fry+43mysE7mWb8NctAa99p
# DATA 1u2v7DuZz1H9VcFezp2jcHIqOa6/kzR1wMZAo+ri6AF9IhHCfnStxbQF7txEQcB2gp6OVM3NA40mUQevWfzCO/2Lj+YwH4wgXGs6
# DATA Uh0ZTU8w3At1HDLETNFcEOHi65laSF11FTeBZxHy6zCOG7X9CGM7EDOD4tc+pMu1zA7ca1KLKpNOR8gLh2epYUXqv5lA+UXvBnlw
# DATA 5zJfHAbzIh6Fm198Dnf3OC3DAehg16+M8ZpxO+MwOysuE9L4AulknnQVVl8yVXOlDxc7BD1R5A3bnAt09QpOSXPp0j3y5vgo3T9X
# DATA M3dxWaLERnBzB0FLd4mxMyo5L7iQdjMulCROb3dP3IrMMktgg7wznI3bY8xUTQjG2kHfObvwTntZOXn4KGifFEidw2I0mKnpJSCc
# DATA RoO9C0jnMy0qmPaRZkjcI/yqCdM8PbkQyFJdtREwMzhCSd2YQOxNkVNuQJYYwHABPw8qAlYRu7Rla2sMPObN8wz5f7dG0/fBwzAS
# DATA QhTARDEAHvL7x1vfrUE7htfPIdDBFLCQpWbB9PNCwkGhjGUC8u3M4OkAvdnELqbsoekVCxurMSuT03UjbujY2FrYGkbTyS5ReJ1T
# DATA iZmb7+19nGXxZv0qHBnq0eaOO6fxSgj3w6uoFkhjTk0wXfoBUikY2Zp8ysKV6zWYZZdeV+S8cnFiK8zHFabWO6sI5k1nlWBVvA45
# DATA BzY44BE+EE/phQ1wwq7trcef+Cm77O+t9yDBlkOfKs6ND6RdlelrchjT9fLhhW/w1CJngf8MR7WsWv4uXXFxFJLozl90d0SwMhfb
# DATA ER6xE2j8RvKukW+Jg9vO3gpQNFu4+YdyJxo4dq8HvFB4tehhDIW6LU+Plr9lAZZ5c3VP+oPehDcN779KzmJZsuQgoTjGXWDPAd2M
# DATA 9SXQe6fA4zOh9jHGQ/FvBykOeAc8RKCt4K10++BGMgA+NT7AZWGDzqzuqYlUF4MzZ1mLyLqawWiOij1ruJldg0nEL+Qs0ld81T4a
# DATA gYysL+YFM+9Im5PcwAjgb2exdQlfPFCCjI9kjloKBg0ssSwQttVljAqG+1uzgpM3yO0WGiVrsQ0HDuzxDcdnyiGm6O6+QvhuuQ6X
# DATA XLt761u3LRwNfBaI+z4tg86NO/1JUQMviyIG5y6cQxgUrq4xwIbomxFuS4aHoyoW2IkC84msvOSIhXgIvvaVQP0AUs4BXAwg/QyG
# DATA cu5mPSf/6dEh5Bhq49Db4EjWwj+dIy7h4aaYUhgh4hbZFWIUvuOxesSbAk31JPrX4O9JG9Iz2v2K9nLzvKpZEvQHahhqJ7LHc5Es
# DATA L+PXlF2XoYJeUvoZ0JQ72w8PtehEw0rGwa60uEmZM8neJl8S4qVjbKBNi95E2OIO9g+VSPAz2KyuC6pWUWAtOtHvQWZQ9Kad7kmb
# DATA cY/FiFA9C2t+lfndoeq49soZDvcOt4se8lnc2JLukyf1wb5F0Vyt3715kfrdrt52PGz9jbfob2HBSbnSRVwGqnaFDP2p+oNbpT2B
# DATA IhFEA0NhjOxWXWsUJ2kozRmdnUPiqAaHqrGo9mzYN/GRAaiFXirugA5I7TWlDoySs5RibpTpSkQpdGhUXaai0skRYr0UqypkZLDu
# DATA BOmkFu+g7lAN+DxWj8fkVsIumMV+8ybiB+6nXmzaYac4eT5k351kOZ89HyI6nUNLYSNSNaCiQwxvkE8AIjvvJqnZrKYMjItKgGYg
# DATA i+QnprFEJxZAKeBW0zL17d9pamxZZ0MgMhZaJCDijJWH/LmtWr0iWkaF4L+6ECgyiv4rDpAZz4bd6YxgKronnUnRSu/90Q/vP6hl
# DATA qVcbmFimeTEGn0FsVVUPdXiloJUckx1gZJVzUwWXqRoWY5g+HArbSfxTz904AIdXLDnPfdJFmVQfOMv2Tcbz/TeoxSBMM/j9753f
# DATA i9YPHR5NQObqQF5CGNB9SKuESg39zFRM8REM3svPCv+mWbpNvK3CB92SuEvuNPYBJD5n6JS6NgyKFX6JJ4X/tqSbuo2nqqVOFb+v
# DATA M/lyABZsc8ZlYD/1Q9rQz2wzRdpf06RwdvSyraPZEEVqmRhI3XaXnoJrlt8Dv6dokSMTPVIC+vty8wXyDyWDwwj+ZfjNoB26z/Dv
# DATA Mlx3gYRT79QRm5YWRa9MLKvBcXXigti00qCGvRxmUYyIrkwnfXSYg7f38S1vrqYLx4rzgcUOYAfSoEilA5++A7ZI+Tm+k59BEVx3
# DATA /HTfqdGHOqXyreRmhXLcjFnfXpwas3iFa3qBK5ghrDMxnmqHYY/VeBiwJMw4aKC6mTg3MZyE2AM4XCDpRRWyGWzGOCoOBiUz5210
# DATA Tp243aJ+qOcYiaydU1WPYNYmuEqaL+LCBJd5PDFaRJcSX2fcJ0+Q5lcn/E4nEOvSa9vKY8KtObVO6ai1IigVysU+yrVasA9mFARj
# DATA hAnTOKA7I8MRST1MxWEQdRxHGxKiEPD6cbQhAChnQd8Ix34otkZK40UxNwI8hv68RG+tV+5KZwiocRgdhfgWeFnXHUrZdvIUXQt0
# DATA iqfcC5DRS7vvFg+Q8aXgT24hCNisgYFNlKfxnXA0FuOMXPA9Nwn9tXDNgNWzFc6zpIpkTTDPiTMGRzUnl8cBmKxRU5TqThfSGSlM
# DATA L1FlHSkImspA7zxnC+uVsqCiZLiPDqJsDLFcb9gsyYZMkmgr8VIA7KQSbuQRgnbv2Q6NCF0tXYrWWYtVmlYef+QeJYKZu91NHxn4
# DATA h8+yOETYTTrxl6Q7v7d5K90CcolNDkzkE3TxLrpKJtGKlqWwl/GpcykTAnfcA1stkw1wmBiOvO3lqRfJGltoriO8DnXI/OnoBcDm
# DATA GM0vYXWJBxyU6/B5CRFRB6cYffEdE/Zly1VwCmaDPYC+AuPNMkfx4gL1274aDU1/mpduCtM2bDHqcyuR8AmcdZOLSdtxIA7hlGhp
# DATA yBtsbZ6DYJZVylocGch5qdjXm51GxI4yw9EyBXy3ojPQ9voCSTcNVVjhDGn/FG8hPdAQsZZavOPvSj0WHK6jY+/EjsTMEx6msevE
# DATA 42vIXLRJmoa27X8tLfF/KvE0SOdeJI/SS3gjzK0t9FZwYv+ycn9fcKAxLMkMuBVMQgyt0duzwbrWAlcf9uWIefqUOSRl2UK4j94e
# DATA f+i5RoldrlkBzfYKfle5yY3qnMarsRcLn+4NOsNSmqeJYl3QugUI5pKOhPHTKwq1cSAKckNBk45hxVj5QLBlY8pkNO6jbgnQcRqg
# DATA N0Gstxr+1DCQjZ5MDQZ2aSXkBLVyXdLFMu5YCEHkZ8uOV+AyeAU2APo4Jd+Phov+KZ3+Eu6E8VGd59IBvm/ag6/co4ShXHxYF/6z
# DATA 1h/bXLXLiItAqBbqBxp+xsRN+uPABSWmtinzPbG1oYyp+wE+MhCbcQ3C2MFkPYY/UctAJUQi3QYF82XzpgVXQY2WbWdHvCzn/fFF
# DATA A2LalsJ05A5Jx+L15Pbqt+/KIRvOfJQaxKPnQ4Ny9HRUMNIRRsirhpLlo2qkI7dfktCGeCj+hCmqdtfDRdFOWUDiJxVRiLXvNDEQ
# DATA 8YcMqZAlPoyKDQpRq36RhAxgIhFGbt++xeGLCStMk+uT7nK3o6pQw/VqW1bFrzuUGwxyija/6Ez6HVyN2twQSrVNuKs8LxeJ258q
# DATA nnWUGgQITF7F9l1Ka1s5ErVSYfcx92/b7iU4Rfq+xNtdv/SvWg75SNW6pByKDbQpO1+ro2FIp5j3m7QTFtkcBAoBFGLecXJ62Gp5
# DATA y+EkA5PNuofQnwRHmd6Pegjh+ZLcGTviVBQGURYNiG5WTHGfKsEjFGZPqOhphMGC08tpZwJ8FDyRiX4gt0e+YPZYE3aWr4YoTtQk
# DATA dyl2+zA3UNTpJYTYIyUuQJPEG6sMRdQftQ11YOOwH5AvYHC+jwCVI16ISHHC/QRnlXsC7zORExY+iwquvogCkHOJL5yUGeJO8sHY
# DATA MVQ6rg5WY657z+XLLi41eu9aSKIIjs+HXwGEIxADKBzssuvVIIiqM6i+psFFK7gETKJTWxY7OLxUJdO84G2LOrvAGkfbFF4sjjRa
# DATA KuQtLf1bD/lSCqmDUdeEhDMC5VF3OB2Q4Va9bLOroW4fnqWhS44parIkhU6Hpgx7Hj7c2Vjf046GO48+2pnnhAhq8rtaTe46u3tO
# DATA g7b937fHoOu+eVnXQZgywDbXMyf9zHCdGke4gtKvkp7DfLU3PrbFz8BBKB7tDgH0YINypi2uxGmT2712sS9cDxH9NGr6u0J8XjnE
# DATA B0eR6IMjomaLJrbUh0AeQ2S8K0pdS0WxHldGZt6AD6Xcpa4aJuyBpkxRfAqyqcXsKy3K1hgBSLyUl4328axyr7my3WapQr8ttDlS
# DATA u2bMR0vBK//6ehkXqEuoXNlstjWSDmWhmjUUM+5Zl/xP+4rYhl50DtpKu159eYdbv7/GWThpZefJ99G5p0H29oOhjUK1shkC7FTq
# DATA 20EWtWPjx3WbqGZxA6G/WXu+AV2movC9Dap1I9btN8af5m2e6g1UsUeqJrJyL7zhJJZPZPlkRnpRxvr9XVky327YXGHDMkJKvTAC
# DATA 09XIM/cE1Utl0XvDWkpo1N3pAClzv9AoVMtKoEPl4nycaiGcCdCzNL3KQZV6L3B6bYBu89P8rKhJDhnjGKXBg5FhdlTzw2V1r4KE
# DATA T27jNhBG9aA2T1dX9zoUzdNk87hMTlGNthRJv8SYgSW5b2RWsQairOsbfQ1/NTa2tje29uqJ+bW38eTp3ifmwcbHm7t7VQmNykkl
# DATA HQDP8kYLqMg9RcIa5wlCwTIpG3RCL5eCMvAaoH/p6FHJwusG7YB09MQA7MmXsNUV6AJqvkDODmLwUfp3gEkqLQBUPAjFR2HWeyVl
# DATA 2jnAJCSZ0lz6aVWxVkoFa7O9eolgjX/ni/5oVrQj7ubRS46MSkelaryUmRxU6J0bqFC7KBjoLhsvMxQJkxN/qd0vsG7nlXWWwXUu
# DATA acN6tyAgaaLdSugbp3ZQNAWymudH46JtQ3Ixg5m6pDWYCMPp4HSXY3S7K/OGMI9A4NA6EdyS60k0FAMo1EFgQcBq3LjuciCzBXas
# DATA wD4YYWjOOcWgYq0+mpCMV7JAQWH/tL8e5eux5sEAUcSPzHb2kK8v8GuLA6k4VfgR0JG5x03VbsM8tNvuqSr52Fklge99zmbSpjHf
# DATA FcUJnZ+m3mXCxt5MJPiZe96a7jDUa3tUmuKMXASdJBWdUcZdhXeGJfOh3uRXFSEIN1U65kYCuQOW6625YLfBXd29xhqtOAI/NjDC
# DATA KAY3xFuuMmHjwtJJteVVhOHLLvoSrJw0TXkYkZekUX5UBrjqq6vV8PeRkpQPsFJ4nLfgEUq36I4r+VRiJTl54TAF3JWSw+F7L9EY
# DATA Qcc62dFQjKFB477j8SsOglAFWn+R8nHsLdN5Rz0I+J8us1cqfQc8Jq0Lt2fzA5VKGFfRn4pGDI7TQUW3l7nRyiJIWJbH5MkTJo1b
# DATA rfxY3cX8TyGxW7xwf4hK7OCDqgYChUzZQJ0IJJ3qjcrG8r1hZjaNXtwySxBew5H7U9ZtItT7N29iCnDOxS0kgLLwHgeqCGTIZnne
# DATA snSHpRkvj0iky3JbSVhxkoxlsB9+KWQhVyIIUELYhd+K1OGQ/L54e1pGzjvxcV5PTD5zCjlboDG4+riniw+d650fLi8WIh9Rtw+O
# DATA XzB9V6kjm6c9ma9BeStalIgOQ+/8hiNLl4jQoSd29obuYO7cMebS/uqBly7Q8VJGiElsCXnSqqnQKoDjW0a3E57CBXesR0Ytbkfl
# DATA zSiOzOrbfAA9/Kj/CkIPVI+XaVEF1MaLEUD8g1puBW2VE8XGi6TTnYwKi6A9sbjhwX32a7hj6mYvfQO+ct9gPoSlyzGWLWrtcqxb
# DATA Hm4GVFQGjiztQAx7FLcARXYSSQJxZ8p9ClwHYdOEsNdiG5h5o8YhPtLFrdEAointZcgcOtSmSP7knQdzZy1lAmhin3M84iTwUmoH
# DATA n0CaRPOCWlUGa5tbvT8ScbXHIAeHDrG+rJKMNRehrNrr8crp+GRl1XY8MUtQUOLwlqOhejdc1xm3Hg8mqcAki5a3DpOXu+3i82zO
# DATA lkMB19toAv27lM5r94sFCffb28Slml97MP1VqBzEfPSysrkp98tfQPNbcv7pVvO2D/48tVuJRoDE8GBPewCyGBqARYwy5SDLhLqu
# DATA fJ4q9iaKnGUXM29jyawiAZ8wVSyQ9ZkTPX/jD//7V/w/9NKCc/4V5X6em/95bfXm3dU7Xv7n1Zvv3v5D/uev439+Umb9u5heLj9z
# DATA F1QtRTRb80mngETM5uf0dHDJvM315Olskj8F/IuSNM55V4lTRTR185l5PFPXC0UWH67vrT/e/qD9dH3vQy1qWYW7Ncmm5my0lejV
# DATA GYyOyYcQXMV0HTpn8U1OWCzzFj9Z39p8f2N3zyY2BkdVfAUm1Mfr9PQuPcLIMZ3q+O7tMC0yJEMQtaPZdXPrA/ONeu++0B/evR3p
# DATA nCn1aOMpTsO3lnb3VI/aW+tP0JGzYdKZEMNd+uPtZztb648jBZZF7isujJeaSFXklriz8XBj8+meKWBrOux0P52NuZLtx4/au3vP
# DATA 3gNMmvT+td4INxluoAf34b/JoDM8bl3Ph9cf3Mf0jgiFkk9b1xEiTz3FIK8HHMNwf4V+3h/rJ3D5sR6u91fGD+6vYPUQobD5aGNr
# DATA b/P9zY0dCn/pjk7HfZAUENpI4xohrNHtdy+ef19tjQ83Po6UPUJM7Lu3qcze9nc3tkpL3bpJpTY+3tvY2t3c3tpFEIsG9AojVrpF
# DATA QRk96Z/ixTH+O3015ccoGKeNV1z+ZX6ojmr/SAlb6YXa/d1BpyiSXTXZdGG2d2ej1y50iFQ7hFHzIdTmwqdVQ6exctL0Jn307Onj
# DATA zYewEf94d3ur/d2NTxwbThwozQVJ477DTBAiYzNq2xP6IsJPOzybBm4gDFQXhV/0wrcWwGNrC0A2ndFRIj/xhQZG/igXT3fy7gzD
# DATA HWidIp4cwTxubn1v/fHmI5xFdbdFyorf6OlBEuehCXrB/jYLdubkPoAYfcYcVL/WvoXqmvT5cwx7whcVHXu2tbv+/kZ7fXd3Yw9J
# DATA cJo52MaS0MsMUnD9ikMcw6WdMCevabRDjUxgQI8BnuCODxQ0Nwv0gUwIjQf925gPGqqMwhrBC5iEcwo5aTTSC4p0m0wF0FQjnlLS
# DATA 60btO03Fan84ngx/2Jm9+uFwNvihohf7a6pbPxyMp/hHpgo9bzRuZN/hXsFtu7EZXsmOuBcuFHRmwvCK2dFR/5Xavi/hmqQ1GpYI
# DATA ZVdY0QhmZLs3wlvHpfeds6y89x4kN+/cWuAIPNp+sr65FcvHY4gZ1tiYQL73Ma6PWi067P3esKN+6rPfKbr9vvrNE1UG4XaZE6q7
# DATA J8+oxEjjnO403Krk5bxn1ZaQrOnu2oV+g7tEsTppcykPHYPJhrKWdOuUB400y7LLTnyURoOqNsCldXyw3gLgud7kcAc2NTXUTjtx
# DATA kuWW7WsK6bfb+n90AHSYjmMlLE0V2YQXYPedkvgLz/qHaioL1FiAuv3V7dXVOSwbJ2j3kyePN7e+63qIxvHJq7HE5zQmF2V966ES
# DATA r7d33EZro4IcKUHlgZh5ZHkpbzLqqFeJvF6FqL7IbH20s4l+WSVDsPPWEvMm/EcLjDp889nEzmxt77XVhxsPVT8+uXRH0Fvi6tDu
# DATA C/dQ1ffs8foOXndK0dnbZHciioIhBdh2LImCpD1WNR0cbnO0OQrzhjziB1mQDNae5bhauH3a+TS3mPgWwh+xxe7ccbpt/yw/VkjR
# DATA bKsBWcNGcayiKTvg2By6PaRxQydKpxStYG2aFAv/Tb8938BJqW8TTqywG7rDDp2Y1DG3q40nnhOrUlfVm/ZRr0UtBpp8O5CIU3UZ
# DATA Ej83EoHjN8cnNBZW9KNSuQ9GRUqXKoPG3Emp9D6rjBqzu0KeAN4Afm6D8oMjXKUoWXDLmx3NaEbgM2inhdhL8Pq9za11RYLgZcy6
# DATA 2hY5EbC5TGQnULJb3jmNIPCaYEMqsWCOAg2CK4iXfeRGEtrn87IP+HQN9TuPN59s7oX5Bri3ZRkHOkfTfDJ3dLG8BOiobvvcH47q
# DATA 3hDk71MIGmkPCaS3hq2ar8wv+sj8NN9UCFc4/ocfrm99sPEoTHVQEg3rkJimt4lNRmPHwUALA9eMMNB0Qy1de7cwysY3dPVxX6qm
# DATA H0Sc9eYN7yOxWxpk30Mxdn+t6SF26uwFtg24AGLlhu7EImwrqUKUCmJLMdG1MpJXK1quKEmVgexfRpiiJbadu3RgbUBzItm73wr7
# DATA q8j/ItrN5scEldDny1l/526P0MYrj7A73+JNhJ3SOQv4ZpSL85qAlk3r5Gsx9d64cwZlgFsRdJlQ+TsRtYEuvzqBziL3eqJsXOeT
# DATA zd3dza0Pwtu9010GEGvpfvuqRotk8nxCCOguqozJ76ybBa0f/A5YHDYk4SN0KmTWs3ABFxSd0iDiC4SO4afA/+ZwOa0JcObkkfpX
# DATA opSr4pPOAJO1Qhv7AizZYKkzLhFgk6CtGwxU5HRb4+/5XKb5i84gzSogTG01jcNR76yOVT0c4WsCNcWkKl6xhptkRXHbtzB04G88
# DATA Fh5FG7rvt+1lrBxPavAhwaXSZ2+hL5MOuAtBxUb3JRXdcXX17tlw2nkV1VIrPqym8fIK60gfI5oxVIx1XmaM3OAc4UXPphS8WOgi
# DATA owFUXKKaJM0+5kzBU5FPWbi6BlaaonuSn3a0J31Byl/cTVBoX78/8HP1uG+9g7XQTGkRavSyYHPFPvfhoGQkUFQA+TrKfXiHun3H
# DATA VnnFLkUMRqp+vFurZlx4m7CP3mSrJzzX/R5Gu4FBjyIeTLAF4hZCSC/Of8C1wjb2obIDV+FsjX9SyarLYjHzy2pIY+1pda3XJhix
# DATA vPwp/LRBamiDkKyfw2Y/7bzqn85Oy1IeyPwGXmoDnnCuyZjtdIWgx6yZ6VxTsg3gQLqzeuvuanaQZVcgNjISmlERcfZomaoApzlU
# DATA 3mwCeH1L71MK3NYb1VrQL9ND/MCJ1B70EPsOtpsbwE3yiojlIuSfaDQX2ddcAEQ9QvWw0VXyFzQFkYxD3SiPTwyfG7MbJX3+anUV
# DATA Fdy6H7xL+KdPvLM52DaXnyCNcnh+Tvr9iwunO1qwx1EKmxcasLNFZXqquq0Iz8OND7cfP9rYaQNM6cbHe15PaOYgVqfmzaurFE4x
# DATA GwH1Qpu3aCvCpN5evR1/FaUe52nncDSbGps8/loRDVw0+phKJUeXCN6mC2k6dzb+3TN1uXykJNUPNnat+Ogg2RS8Oz2AA/ApHII/
# DATA KKjEUF42AbBm+7pP9H1k6JldcdtqJSdZE2ydcJNupAuNBsRttW6PH2+CETE05BsKekAEodRQ5Mn6OiPhuSJhTUPVNFEjb8oK/pBd
# DATA SC7k3SZI0FPn+cCqw9AzlJgR2i8DXwiYsKY+AlZaF0ekjm4rGh2SqqknfzYbTdkzOjOkITg0Np49FyiFFXSJnVYlidVUinOX8F4x
# DATA 1tT5ZMMNMGCDoJ4r4s+z06oKq7+/ghy3s7EFdEGKcbG9Q8uHflxm3tVcqCWaav01PQb5j+3TvMxSpvK2iUGh55o04XBlmoj56rtb
# DATA 2x9tEWXVkpXbebHfin1d/YHZesZ0ejbsSkWY0HW1IrquxXQUX5v6O9BcoCIJhhRTOET121VKGxnYTCJ7oLS5hDb7ox05WCdAaOPj
# DATA h4+/cjU3q34gsKhE2c3KXxo2Xkj8V0eDWXHiAjBVbRfXAuHpln1VlFm7QAfNy0G0oOe4ffBur4kQDvb7yIeF4kZtdLVocRoFoGht
# DATA AOvh/GdFrnZURy150aqldSDwzTTTaXqy4AbL/VAfnPa7PLWyMyW7AE7faNLBzN54AoRzqHB/xGlfBkBb8DBtwH9uK0ZyknO2J96O
# DATA pra6PyMRVXCFFm/xozxH5chrp9mV6F+YBDcOIhD7msmEoBjFpNt26IA6lMW0XUIaLGVryFcBDWDiS22WGFsZIsGUMzuBX0QNCc6E
# DATA vz3TpoEfrDRpio7x7MVVoOqkwT3S5FblSFwaBQWxBvmd4XF5fmdjB5nkXXWHFMj109EU9XMUOgswp5z0jBtSt0KR1YzfN90b1QTC
# DATA /cdIcrlAYzwa1zJvw+uybrCYw5Ice80CZMxZQaq/9MCU8j/67ivlgJwPmxrVubRFZyD/sfjlp0DhkYVDj+bZXiwbt5eVmzeGScrt
# DATA uaCDIguX+EESepg3Sz3O4sLd3s5GaBr1zxQg1OOwkxUaCS5QfAhkr6JSlLA+mqs7HsyWKxms/yLXbED/bk9HNUbphGA7tfdqWdkE
# DATA Vrsf4WK+iVdWmQUoDgljB4YralKBpDZgum5GnZV/r4+y/p4lLtwFYK6Of1kOSLOA/arEuChgfL0AiGWiX81Kl8crbkJLHd9pOV0p
# DATA Ld3rH+cFUGqOimkUJ52bd+7Wyuv/KhwromBAb+BsEfvfJRwwStb2LTplXHOXB30g9IP+cIRH0PGJkF+on1lzrsfsIi4O5efQphJ1
# DATA e175GTFc8/H8Ph4yAIJ0LjlV9927d+7culu3NWXzHYR5fbDG5kL5d99kguzRaczG4MNWw4bnf2Rndpl0xgt8RwovM0FrX/HiL+bK
# DATA U9LRr92T522OPmA/iP5nOU84HN4D6mpFf9VkWHVUTVAqNl3C6YElZI9km0ucVrexeJRlsn9GX4MYPq7CxnixS8hQx7c9BsfiieuO
# DATA 6VL67oUxiJmraMJsMKpX3DfSG3B3Y+9Mv2tXtIp+2h+SVpa1WqiYRbWWtdnBa3W3CW13V7Oj2sfYOD70QeQQFSKWSN4b4r7t+CLW
# DATA Qv+TIOjHaBuxIE/EAc6a+yhiGKICrNy1cx8MwdjKnA8iNrPSNnA1vPF+uPFxOFAst1BgCEUM7FnVp9Vis3zUHyZOh0MjW8zAFrHX
# DATA Y3WVnccSlzJqyp4v4LQIDCcHN97xYHQGYHIxDaR9q+4yJnrWkYAxb88Eg2EjG3j5xZpOq+UqkqQulKoIfJw2kPx4kSVhtIrnGpxD
# DATA 2kKsD7cs/X1Z6yIMNQ0CXp7mE4S1ZF+SEujqONt579nuJ6HPiHOrl7KtxHmqEqojOrrYDEltxHCaRiA+KRb9tHjRnUyDt/QYw6SV
# DATA zOK6ftOrx2pnvPcYkqysLaKhC4DDnKvFIqlJ1LyI31vvBYtVjS9+mUW6ev6TtuoLAoLXBvkRREH2j0+mLqMtzooGUGJFa06dBEqK
# DATA wc5epVk8NTfBhvUPWQtMMAeNh48eP+bsEbMibyPcgQA4OpoNGZPFbCmugpA41QbpTG+qbYWhbrqT5qvKXOFOA43O5Bh7BNo47lu3
# DATA jeCa5hc4f7TH4sGc1zP1/sBtBZB6IPK+5VQS6kdh7vF+CH+0ta5Xv6U1gdf4VzuiRNUt1pwKUDBmlT68oLySdacatxS+0cVuUgLy
# DATA 0szPDEHeE+NTq0aLag19WABCew0O/u4nuwYEH2ma+bX9dGt7b/fZ06cXFWtIB4MPT62L7q6g+VN81DyxJhRMakAOkqBgKabqcMBM
# DATA Odpr/d7uRM1cTHlPLSzexDTDcd+MDVCvrO9tbm+RrmVXZBVe+JBFzsjcw1V6euaeoOho1ve2n2w+bGtjsuK37Wdb699b33wM7uTS
# DATA J+hrOW6LHrng2NGyk2IG/wyOntwwUEz8bpcYjsxR9KqUx4ydgvmchZW6peVe40/WfLBaG9JadRzDVZ17jAzsVimDRlsWCpWxY7YU
# DATA stir7Scyb/HMSaOAdxrZnnRNu0U3/HVqa3O594khGYSlgviFQrx0DZ/GhYUIhQBdiAJEkqnBVqZ7uZKk1FqRwt9GKIXrnENvdHst
# DATA UQn6UtJzEPv9ygs2LOjS1nuE3y8Ywv3e+sPvPnuKMLRVIemUEygQ1uMqgBFAYoKlTpE78DxD5yvxbWCJjqoGJp2X+ppdckdwbgcW
# DATA p8dzG6m6+Yf5EkQGZpvExCRRsM5P3VxJWs4G6ky6J2AXaJbpH7iA6qtE+qnQSLwFnYLtoFEh1Bkx8OvWJTCKUaBS4Eu97SjWEO64
# DATA MpySaogM91rLh9hxutqXF/VQHaEnBKfsIMjgW4tqB7j0fPUAF8yyxTUEdGJTKcnYnWVPgXNJpjAGfxvKwiWHI1o6i6QXMRvWowUQ
# DATA NSBPN5K7zsuQfKLYYpU8PDHzpC4mX65SNWxC8AdPhWdjG2KaCwqvnIBbTe4cdsFF6sl09GmuRMjRoFdPhvlLRrusM4uSyB16HWKk
# DATA bcnmgijpOgV2i6YdMU+wCIsP3ctfwJyKb9yXC91KaY5RH/bJ7t7GEyED6u3hNKE2S02gl4ELEE6RcGvwoum5Goz2X111I3vKVlKo
# DATA ceJb2gSsREu6NNhorQ0RbSZrmo42K+lZPRC+JDFrRiiZpsRN3DLh57T3m8mbHCWZc4ZkIs2f9D4jZxmHh6YvX76kEDbYhIpsxXcq
# DATA FFAvLhfHzAzRm1/cF+pvPkIsL3EGHRAb5G6HjB6DHk+bkqfyl+pvOHDOFEKZ3bcwg16telH4bKd0uOEB/nEhY7DMbkLerN14PeTD
# DATA G8nNeTNovpDWdu2v56ychCEk584osBPJREf9Yb84KaNnjh6UbxDCYzY/hM3vS1+4c2Sey+OgiOMciCVilEHk8VqEogRNR7WPLkVF
# DATA vk27n0eTOako6JXuCKpJVA2RkGJOqUjl6npqfP3jYh1oQUq9l+INzlBF40a1x1XUadazSOQz3YhcRiOjF3mR63b/BWkfiyKa+Wfe
# DATA VqJq/lSdkCH6ypXuWamS5OKh+U+/uLIFkCuolxzHNxe7iZy5dIypFhOsuqBPRhK35OTtyeQLmO2ws56QijicoRWLimZx2V0M9kDn
# DATA C5C7ICa5h5fomDS9oEAfR/bzJXxYhYN6Yn7QIkRE/uhsweItINBjsdJLBC3ywrcILm5ajcZdeYB3lkpK9NRUj1vXeZkbx97O+tbu
# DATA +sM9G62k4ehjBnF7qUGptPT25F4duCJSfS7CN9yNuXQZYTTyqWA7VkS0nGUu18tfjZUoixGSYh8EWcGdRWfEfLp4wrnRlbzhurQX
# DATA UY/Mu4h0ZxPUYbXeSIZiO9ELzZ2gTYfv1fm3Xf5MGyYhBxeUN/4kmMoiPp3BNVR339wn7Xm3CYcGuFnsvOMbnJmW7sBctT/Nqyvq
# DATA UopOQXSWqgSRKl2S3B2OGHAJFQHX1TNzbyQbo2AtJU5CDzzpH2MwmHu03E+XXKN4OC6qJave9Je87dszdpw7cpxeXph1SjHGExG1
# DATA g5gbEY9U3obifbxCP63Y6LZST/wD4IvS8WMC9w1vlPyBt6vLx263ZeR6jV21jUZkXJRvI8Ko6KmPulcqjgamemrf1Olu3Et0UlCg
# DATA engeKmhRPXpkcMw473K7zZl4sUQVGp7LDCUyAEkCsYOLcRW2zTzc/t7GzicQUv7+482He2lWRbfMcOcfr3BY4UqGi0O2zhKSZU67
# DATA 6RPmn+KP51LLygF/nbyRC1wzDMdNtFzOxRZCn43wpvlJEnUUmJUlKo8oayNsaVZ/ZqXCjzTW4fz6Leke8HVNWgj9peBL3znfQVhp
# DATA pNlnbO9a/U6SHufDfIJbUn2oz4mn9zGeik0jsBnfxTnCyIW+JatL8rTfGVC0tT6tjhsOPyyPQzMuGfGor8vEORudw2VCnXUH31Ks
# DATA l6Om0TEWlw/vIvOHYRAMGQAuV7HAraP+BINMhpAei0v4/hLazo9Fy5Mxe4vif2nRFSXABlwbw6arva8DBxkvdIuaWzR0KxY+8oYw
# DATA 2CGA8QOyCTqRJdfI3VbnLskWHGigzXMWHKQnMb9BYBTrtwxZrKgqFhK2WI8cQ3NZx5yxo1JP/wqUcaa39RBoL3vTEcTChReJA6jy
# DATA MQRQtnzyIubL68L5aZ2Bz1Rd2+JSyWSwkjILKxQhuswM4M2sALuN6Rzo2EhGBQMCx8+LwD5iHBFryNtjBz7D4WeGc0mWwbloGZ9D
# DATA 3KB8rI5WOlFEc3SK8SEYc67BAcRFTZogK1E9IHocFI5claFNh6PRIOIKrzth1WLmEXkBUNfMjTsaEGBQRxbWRwEc0MauAamza+Y4
# DATA 7DgGN3s2rCon4mLOlzFbelHVtQ3/DrTXalZiimsnBJ2m28a5cG3w25cMTKEqqUISpuj5xFLyKt8q94wKbEOEtwg9FqKccxNZEvZq
# DATA v1WSRcrc/3UA1Iuc1T+LGKtMp/R3/mVFTHKUei9AMghhI6AY5u4VDeeS5ML0zg2YcWmCKCSeH0gyIYrws4MLP9ZDbqgrb6DFNtGl
# DATA 1I4RPhC7ZkRGEVehlovNi3eetHWR/UtSFk0RvAXl8LnTQFno2/6B69JWX+wrE+lXITzU/c/NGyf8r7QDlVslds+HZ4zi5EzGVaa6
# DATA AjSKkLtH/S65Efd76sP+UT+foClH/GQ0Kd392vxNYrE7QTKFJ6K6Vivk45lVZBb5QOv1awvye4/eEP/nVIwNGmKNR0rwZoZltgTL
# DATA xK/0G+fmrnsUhda6NLyWBJ90MLZ0OwJjy8b2f5qDBOHj+gT2/wiHrfQC8GVY302IlURhShD3s8uiUk47E3XnwQBw6PdKEuBlMCuj
# DATA ggZSv7QDEt4IPzE98T1fLQTX7dvuABjCw+LWnfPob0gUIAYsVISXUq0f543J8WB0WEtvpFl2UQfkv9agc3rY62Cxpp8Brq5zudAQ
# DATA YrpaH0NlmLNiLHTnqXCXciJcm2Yb21jXppZt44HRHPPY1LCCHhksA/p01HHzN8ZFWevssCV9MxxS6rj9mBkq8f1ZRHkX9f1xDBVG
# DATA j3Mt4iOyaPC51IZf1tGx7VgwxaMgC6SUr5gu9lIhR0a5D5LAlG9CUXEs4nlXJp6VbT5H+oqMycpdeqak2KWxFDFle3hZo4J1o1ps
# DATA 29ZK72dRaPbw63I/hEjxhW9WH2xsbeysC4PyV3q5uur9w9r5RY+oVOZFVnBRETciG9UQ0wt6UOjKMEznUvEV6aJXH/A9Kr1pZs6l
# DATA sqpc3EOqCtLHeBK0n25sPXLRda29o0RKvoxqJzRtRDYsjm9BrwmuaaFx2v0dIYVssCZBqNwmH3NVpHnxPEec8ZrC2mQIfFs/A39a
# DATA alEP7I2s4UyPem1vXaK+/Hxxpsbn++nYiCXZhL9I7mu5WnrM/vXB67HT3lx508ZrLcrCeNNYS2Td64Px3ncOfTVfo+/fUG3gqgy8
# DATA aXSuHt6klTguY50Ol7NDlkoFhJ4OWBtqCJUI+8LNP6rkxQm6Sh3j3431yfEMJvspvqkJWOlWukkMPDmcDXuKjSeK/HUGCRBZzS4K
# DATA JIyj2TTBeQPNF2RggD4XDZMIGWoGRPN2hxurpcvLEpkNNJetp0aRUPYFSZuVZQQSi5qEjpoZo2at/I5mb3lCbp+L9YclIGAvXZow
# DATA EiamauNUtwZzdIXPeNss3EFNnpfFJtJ8GCHY+Dv8B74scMNk0fTi8LoBHQ/OPx3gUCmAzhb4GXc8cNvBl072TesQoN7E2ItfRouh
# DATA +jcrySstczxsiqe186rG8mcz1ZkiEbsTiWJ0Kutm75utAL3w9mkwT47I6U5A3Zmteukk8JuoMjW088+fZztni82XPzn8fcdOYS+Z
# DATA DdXdDGYStgxUPSsUVS2ZE8dmEp0TbTzBH9Z4IbdA1ayMJ311JAQ0MzW9CDZzFrCO1XmGrghySNCB8xRLMFPBv+HSH/ZHycVwz20B
# DATA EkExVdf5SdChNUXyzXE16W1AGWdTuogEAeakHizF7axOFZA2AC6uiE/UbqOqq92G1Wi32U8Buqbk22kNeY6asG/8/v4H3An3kdZS
# DATA NsZnb7uNVfW/u7dv47/qf86/N9fWbt2+9a5+Rs/X1t599843ktWvYwJmgFKhmv/Gv87/+Rnjzq+Tmut6c61+HUWW68398+v93vXm
# DATA dRQQp4rOqCN3vX4dc2uox6///ssffflXrz//8i9e//z1r778iy9//OWPXv80ef158vp36q/ffvnn6pl68voL+Ov1Z69/qz4WghNU
# DATA 8X+q1798/U+q8I9Kvqon6t+/Ui385su/VUVe/xpeqUZVUVXlr6A19X+/Uk9//eVPVDd+rP79O/Uh1aiK//bLv1Evf/b684ZqHlVh
# DATA 15vn13XmF9WJ+9d6IwScwFQdD54/H96HP5KBktRaz59fz4fqPw/un+Sd3oP7p/m0g3mVinwKL1ELh+/xDRx+ePyin78EACb1p9bE
# DATA weOX/d70pNVT0mk3X8YfdW1zWC6U0Ji31mxdJ9PpeBn4xAv49CHVsrwL2db607Plp6NBv3vmNcDC3HIx6SbP0yIfHD1P7yU05f7D
# DATA 6dkg9571T4+dJ+iU17yXjA7/VC0/vxoq5geFDztFvqz6Ih4B/MsyiWv2aTg7YhN4/V9PXvSLGUrP0/xwNPo0wSQ7Slo+PoG7zYli
# DATA SCejQa9Aljo9URJ2R7HXpDgFAZwuJZAnOwG9unqu2NtpkncKMIRMR8BcG8nudNY7w29Hk15/CABPjFmrBEMQzU8BehJ7jVv9wVPQ
# DATA mYOYdAR+KskPk3836+fT5MVooETI+ytU6D56Bk3yAQyj36WRqe4ewe+VTqH2S7ECzxvFi2N4h7IplD1V1a+oh++8Oh1gq7ImXKXi
# DATA JM+nsfpgCRrdorjkZ2hR1J/RUgBYf1DkT6EEXBDyyYP7K1RQ/YEnAY4JJCnELYLKJPhckgqsXR2WgaoS+/Rpfyx7801gg1BoV72A
# DATA 1eF9cH+lQ6cNWhXfH8IFxRmONSJCNe6qqDqGnRdK1ul3lgedQ5qWJyB/qcf94w5vPmihpL7tF/kEzjHWJUoVav/088KU2x134AAn
# DATA /NwvDlvQlN2B/fhyNPkU1waLrqj+8KTCgEnE7MGnen7uc0IpOxVjsCrBF0SZ1h7snXTUEo5Btjahc2qLq7+VzDdsqOrXHtwfq2J5
# DATA At+q43GWnHReqD9GL0BLDPkKT/AAQAJKfA2rgeIq7NRRI1Hfqus3Ot4piV6dtikcsbPRDJYOPtYKL310VavjB/d7/Re230QaCn9n
# DATA HM6mU+/AuEvxnhJWdTOHubo/A7IvT7RXCxgiR8OeOtVOfYss2orqK+xzmu3ItPMDmvSbD7YnybivOjYbq0lSpOVopiZlNBrAdN+E
# DATA 6X7YGXRnaPg8GozwFpF3yJM8QWqf9Cadl0BxwIMQZlitl9kcSW+U01L28ingIqqbiJKBZ3C2VMfBwowQOQiZ1B0pUb8PynSa9cvs
# DATA PzPeFdhwD+4fqSsB7MSxe6LU7pJTAdpjum1AvTbjlapPFXyg197pik2fBt+sI2X/o87p+B7I/S863TPoUPL//jK5VP9p1XSvV4Ao
# DATA wXliXq6Yvm32D9z+D9x+HrenbXkFJv+WefzVWPx8Dv8/EIN/y/x9IfZ+Oe7+tTB32pFy+Iah//dzgpDgz+editKPilxz0HXNNkkt
# DATA qFpE7q75pxwyyDUdO8zREYdaqrGrbYXqGV4inoJuf4LMFxWB3kTg9KBIo1lwgWq5Qd6ZYNKAU8W01c4a1JEBq0H0T/NecjjrD6Yw
# DATA AqCPBQ1Z9fRZAZ+gtKX7p0cALViO3tXyQOELBCQOjP5/9t51yZHjShN8lRjTqJkpAihE4J7JKk3xJnGapDgsSrQ2UT8CQCARKgAB
# DATA RgCZlaouM0qabu2YxlZjs2bbtm220zY/9j+lFqc5ulBmMy+Q+Qr9JHu+c9w9PAKXRGZlZt1cIplAIMLDL8f9fH7c/ftmk9Oa995C
# DATA Y7gB1Mnh8VFx5LY4Yp0vj2soEA7hYThMyVlEo1QZFqCvZxkzJnkPouih9znZCraF6UWKcTSZc8wLmfTC0QitBEASjqLFqSnh3yTL
# DATA NPfRqmiEdDIvXc4M1OxjW1WU1rx3lKQRqhTlWM6BVoAztRXCxjPGMHQDxBoSgCQaHjLcE05OF/GA0Q2VLUoX2CtwREUIsY9Db6JD
# DATA WoNxNHjIoVNeIuLwaSEz//rF/5OpsiJazPuLskEyp3QYT1ptVvPeQvt7vL7P3BpUsFOUXKWFJ5DVY7wimlJLjXSiHLmlvh7GNBZN
# DATA ogrjQOilAChL3c7ynFOfWHBj0zN0h6kRj48gKMOa33s7OZkJzENFyh62AVkM9saVsiZ2KrdkAOGUVerlGOEGkRj6OMmkabF7MWWI
# DATA /zCK5nmnDgcDYP9Jgs4wGPD1IyQUg4sRFE9cmeQ9kE5W8z5M+L4ltxrdHqXcZKhL06OQ6BwZHkd6kCDz+QCjTbyQIlDSdnehGluS
# DATA cbOZq96qe2X0iMAiinhCiZmqGPHkpdCQ71GOzQaoDDQi2Pc3lAHGw0EWaqE01idYhyGyWPPexOAjexjQJCn8YkRjizJXeg9OivFv
# DATA YlIK7V95mrObs9lphrMjTL41sH8VrH8NUL8Imgjvf+dxP3lE8OVnEMrps5VW6coTPPSYEE8ymVT7Ec2F4yQ9yKaU9PgJ0n08DVOy
# DATA hoP6IVZKjlKEfg6Ow3SvWp2H8yjdPxwkE3pELhEu2z/E+HXgd+aP7vi1dsuTX5DW/iH2s9OQf1I9ScP5QZ8s8GGVyjZ8Ej6WZOIZ
# DATA dZB4cQgVgeoSm1QJ60XVZDSiAh3UgiCaPgkPxkjnMd8zhOoId5IqGf/g4Yz67kEwf/REjKQSz+bLRUX2gVXwBHzNY86iepe+syZ/
# DATA Hw/jjNzwKf3Mrx5NokeH5C2OZlXeOngwiCBuffhT6p3x6LSq+pe+TPNTAi3wqwfN5vzR4VzAwQHVBI2Znl/z8fdQWuDAnz/yMprS
# DATA DD2r/lYqGoPHbFGsaSqvvqxaMw2H8TJTP8uXCuVA2qN6Inlqt+qHNJXKKJ15wirdh6VqPMAERtVJzXQxXTv5lcdWNmmYmmWy82rF
# DATA HFRSP2aEil3jWTS8i8XrnzxeKSgX305ATEwlcUAtA68yfJzMwwHNBg9qrZYujZoDknGMCCBkVcKDMTyQerR4kY2idE1MpHRRG0z5
# DATA 3uWUusVp8epj6tqwmINGqVH5LrJ9+VnbMjXNE8kHjdd7P+YpErtx6pU/2bcuoimTn+yv2DDPpA/8ev3bBaNrk9FtsC68fn/3fpyb
# DATA Liy31rEMVxtbQxeilP+KdVHyr7IbUNc8VFnlz2LE1dVBhLpdNRun9OWg/qSQHGH1nzzWmas/MRVi1YLfrVPaZGzxz6IDRk7kpp7w
# DATA /Mj076M0Hh4e0TBUa3DJCt2kXpe7a1wk88ymwYCT6SCVcv+3U21SqiPoO1D7P97aRrp0fi1o6VSlAilf0RF58cd2wp163TxS92pN
# DATA euTJ2K+Mg8q4UZmrIby6SOb0+NiX0U9eh/kVYLIkVIE+NPzddL4X1Jp4daVdax2fVFo1fNmnEb3eVDlVdbJ/OCEkRCaBsCsyIL/S
# DATA kMAaHpVqrd5o0aOH0/CRKoPfHowPVab6CfXPKRW0wZkOdsucL8NppUFZC7jikTW/e0HWKC9BC9VZfDe/uSFvppd4qtYpxUY5weKT
# DATA 3DOeoIJ10dqdwfhJPD2qZMdHxmpYc+3Q6q/KQMLlInkic+IK71cQj666CoTp/KBOhlzBhGkPT3pVr40x3WREnJSd0oW2WnZcHC4n
# DATA 3784iaIZW7Jfa5VM2a+3zLBiqm2d5T6pcfRC6rIjddmUugxW61LXWlAng1jrh2guUSwQjwuMHvAf6XiBcq389wmHQy6shXI/3fR2
# DATA LxTPpaL6dwGBf1KGHgcGqRyWuuWTGqJBj0HTwDeO4kfR8PBnVY7BULkP0SmrPlr5ENoeVNOo6A1DtBkWUE5OWVzQY6SCJ5/UCNIk
# DATA enCsijphG21XHPXoP2bvG8be5XSWHfij1KN/N41v3EE5fa9GyIFew2XlIVbDmrxJmy3qCHL3KD5appEBkvnVQcjRUCudWjdI8/6J
# DATA UtW6/Fo1lbjYFrql533pozUF+EtV06rnZs13r7dp9TAPSMUs7NyZ7Eql4Xtl+GvZueQXeTQYFu+iqkPLPd6hLdNoTrPCvUaF7Jwa
# DATA Za9eoZalYSPP0ZPaIEyHjy3PYnmdNrv6shVmy3SEw+IX4IvtcFTe680PMPuvDsbxZLhaTL6lhvB5pTZd0qT0sQ0Q+AolhN9t4+lJ
# DATA HZ5ge7+NBnpr+9R6+NyiQbZJ/zbo3zagVamd2D4LDcAxu2J32QDUjYNBIqXRUMp8MFuMpU72gtm+p8uyqSWCVdT2pGbipmVbp2GA
# DATA ioVBwtziKTQgFWgcP1wrvD4+IEXEKi0n1+mib/NVz3Z+nTquU3nixS42SpWpRhw9vBR6CcvnPKkhtmDQXnCTdok38WLOKkTUvqUm
# DATA 8O0SPTBY2wM5LdlU+LgwWAncs8d5T9ncFhtQJWP/0Vw3o7T6QkOGo5MxH8vEaHVAkzIeRXWODqgoi1NTRvaENdn+XsDYtZZGzar7
# DATA BTKs6FjkGqTdtEtXP8RdVV7AUW/J45iT+PEOcKM0R6GRg+ZN8SB6bFdJeT6mu6PuHuJ3a9IoNL08skCUyXp9Bzchz3ohphs0H9zB
# DATA SAq24ZlvAb4B0612CNunFMdrr74bQCvm0ptbjln9lJFznx09LsUNqIOER+XoiEDbLbZpGiiQSWRatJlue3VSuaFr9sMSttU9acW3
# DATA lnBBeQgXQKCS9GRSiEcOfGue5Td5pJSukFd0OXgzDLNxVKzgH4/j4TCa/aTQgf6NCBGGs8UT6m6PTRzsEUN3e26E+UH+vuYFXd+u
# DATA yu6mjl0Ku4Wz0xOEoZ9gbURaeRRO48npwVsEsRLyy5XPXns/7us99B8ks+Sz1ypT+sPpFvs81eWQ/HA8yaxqCna3RxVLeVyKSpWD
# DATA ViW8rt/pFWa33IXVJOqi7npY9I6c40BNfPIUG7a7Xwc6dwCAZZPv5rm0ep9lAy34V3VDIazBM5Xd4pM0YufR6tJMdIM51ObxZFJN
# DATA k5OLUbbC1ItoblpdD6PN/CcM4qb/N9UAvUAIj9Mr94In/JNuOBoiJ+E8I1SiPtgTaNsC2TEvxpXFUKZlXBcHyE3Bj+5kjIttWOtJ
# DATA jXIQPeaRXAbwA/9O1WffaMWILNAgmCFZLubLBZ9sKFeWzKl4t38VyzZr0CyOuYWLJH2s3e46LCsWrQc6Y9BP/t00GsbhngXR2jSs
# DATA 7T/eGHSwIw2NNsZeFVUo9haFSVa9ExuLnMbAdFeqybYZnp9unH+WOmUDM1e7KovzSRN0afFYzXOjS4ExDVY358d++fopZAOLDcUZ
# DATA 4o7VsgIYNk/Lg5GOMbYslKIfvGfPpWzzDErwWcPYVbtoNtguuA4rGuVuzA+HZST0wl69lzdOYUIRSJhOTTWL7mH30u9cXB5E1sx/
# DATA eCAnUzLlnvOSZlZNo+FyEA2r04SbRb5S71i3JsaJf6fynQPZ9EEfwhH6TTiLp3nIKPfzh7woEq/5RWdDTvnovijdsKIXo8oBD8HH
# DATA 3JoKflghX1mps0YFRgFqbtin+elDM9so3/TkSWHFUO/awg5B+uM9mk5mvPaJfXkHd+6cnJzUThq1JD26E9Tr9Ttqgxc2EL2ZPMKN
# DATA da/utZv0Dy/7wuI92QBI3/miJwNZ/j3l5/wAn0fkgnjPVKPeGDZ72Ph47w2mPeHdQh/4bc/vjRvBcff7QfPYr4/pv93v++2fFR4e
# DATA BaPGqCEPI4vFVdGMPGT09IXs0kSeJvNcgmSi9rfxjflmLDLc/il+4X1z+e46tfnJXLUXnQ/yHT1mD0A05LXwU7MBz6qSXt1rNlte
# DATA o9f0glZ90qgHnt9tVBv1juc3G8WKGbaH/ai+WqudhtfoNn7kd9qTIPCrvZYX+PR4vXtMf99H0q16UEwqGo18rmOeLjzk8n+r2WrV
# DATA W1F+sWqavrHyUqTa9Y+bgT+tVwO/iVdWez3OjMqI54tVXPENQVD3gqZ/7AeNie/7Xqv7o6DX/dkHzUbPa/hkPkF34tc71WbnR0G7
# DATA Wyxed9CLwnAlyU6LaqU39oP6tNqu0z/H+Niky41md+z7dLnVon+O6WMp5/12v94crct5c6Olqu2LZKgHOKH4WEWCD5SFH/L8/kB1
# DATA lkM9tT34VrvV7jdwwUSf6BH+36EBNKtXgoNvRX7UijqHKsZ28K1Wr93ptA4FYRx8qz8adAd4gsPO9POw3QiGh7K8f/DZaw+ioyTy
# DATA fvgeTRc+CceEPSv3eftYRkNhNYvSGM/qIW2n2zE81bDbkiBTPqQfCJr0gmLQuStAwNxuvJGa33wvoj4dhxVJurQ0d1gOhAGcVTq1
# DATA 5vFJpSOBME5Y7ZTbZXq/Nb5FM9ViiuVAuQ3zVMOsPqBj6EU/UbhrXkCVAjn5BvifQYydRI8vsTyQrwVIBLAEiyRoVb8cuPEQoi1v
# DATA xChGBeobwWyhtJWVol0E7lRkb8XGGDbcJFJ5strXf4qu/tlr2L1Hg0Q8WPBO8hlvgPT+LYjLvLv3zBbI2ufLKD19wPsCknQv27fu
# DATA NTffT9PwtDZKk+ne+ufuTyb0qPWs2sv319EpSB71M+jhNWwHpNzy3NJ73fvstQM7g9NoilPeInD2QTjf40SNKjkTJz+MTiveKJxM
# DATA YNz73mMQB9B/JQEh5Oc9ZQ8kE9C+fo+qes/K1OvgOts/NPrFrONCL11OJt53vT3JRW0cZnjZPl1SVygpuXJgZeDAw9FP4TRgWv9D
# DATA 7wmOPA/GlCv1hsukiMef2KXmw/lSbCVK+1g/nsnj+odDVReF8mcbyl+RfMNKZkfx6FQLZJlqwRabNWUZ4ZD4aibD0z1MnvdNU0Sg
# DATA wv23e5+99i2J/H72GiUN0qJoAjHYGu5WpzPoRnw7LCU5Tk42pilg9NJpzpbTvXi4n5fmw+W0H6V7nOZnoBekX2u6NguPDtUm0j2h
# DATA hUPiwotBb/rsNXy9Q905nh3qYy5yxuW1PPfLFNn/4cfv12TH5Q/4eAh9Bwuc9ya4+H6MdH5S8R4j4SdoDHk0tDuSPP3OJGLejc9e
# DATA C7kawhp2/4H7Jp3gm84vehPlGJcGk3jwkPoUtp5+Ek+jZLnY29tHH0em0uiYQEWeKUoHCvOEX1VVSFawvqFbAbMJvNyup2SGDc17
# DATA oxkKjrbBA0yoNwVhyDvHlOn3FWcLpZEt+9OYGrLiRcfcbPfoMf5YA/sM/X1bNmbtqabmhGg6TlOhH0EnJF6c7u1T+jPc8ERl9d8i
# DATA ez+WAxfhcfQTymSNHnwnHIz31OZPftGEQHMWCqkdjy6UIXxFfn78E/XGfyMjYJzx3z2+gd6on/vxT3QrUf1jdzwYQPclfbl+ypyZ
# DATA fH+NvMpkOYwylY18QKRf6X1mk9zivibRRwtbW9+QtQfcafdOwQtqnikaP975XTLMB1IcGmDkM84bPTnUWd3LH1/TNmwveJ8uznVU
# DATA lf68Q3VQAeQuAtU0td07Ri6gUnzXW3v7gffjWo0/Dyvr7jANRQg4QzE5Hzy8WoWRTBeqCKNb/oypVrMPfTkf6s3khQ38qt7fVNve
# DATA 1+9xP5RnJC3e0p6p7ew4E0qA4jiqcQ9/Iv8WzdsseBVtPHmUGzjfkulmo59MpZiHNzehPExtaFJBIyKRFQzw2WvrdvLZ2eLfJWP8
# DATA UTLAzSDJ5/Ygv+uRWL6tM1E+eWPbqIIgORuvhV+2ZftA5eUzUIFOCXuItZksbLKcDfWpM6CsR38lfDc7oskgoI/HMN4z76WLJSvT
# DATA vWWDXR2aAxXrLQtmk9uNsh1dP4CrxkPzNzWSyw3k9WluxWCMb9Hfy8O9dM33hBPVVD9XMjMhc8rflVr0/vZvKdcwCBq/pnv0J3k/
# DATA OYnSt6jy9kwVU0fImMRNv7LwNKEkFJztGicm6L76oWd1CFRq0ejogm0aTN4IEiC6bg+axdzklshl2ff+6q+8PZ21u3d1TpApTsiY
# DATA gKm3u3dVUWC/uEWW9ejN/4azIN2NP+5LWV5/XRpKgR2sHOrq5y853MG3fbkjT1bqA6NjPfdIivFI2hA3mETkt311T8l9SFpspZzD
# DATA KGPHQS2vW3RNZ+R+hL5oGQWKY9pxawcuPEQvQh6VmVIl60T2ixaHGxXi2Nu/e48x42evvWsOhaGbvL4H2PfZa9L1qPzfke88B+Tu
# DATA vkjexba6vWD/dRT4f/2u9hn9b/a2niUnyYJDrV648HyasbwuCfBhM0qAHlr/HgJPd4q35u/y+V3/+x+sB3WGdnhuMJXOLTPA/ECm
# DATA O5jtDmZfdDDbHch+qQ9ke4Xtxuoc9HN9UNtEzvjnwgnAiXV8+8GcWffg2eIhZE306e38dt5WzOfknq/z3C/KqcaLiFvsQCnnXyLO
# DATA 996gkbbcDfUiGbJhViq6st5lreDJhXDC34oH1cuLV9KlBwkqV950OhvobKg49r0frKx9MUwlPFA6+G89w1+4HFwB83vctAfU7uCD
# DATA ofYCHkoXp9hUbJ6fC29ANg75RKy2KE9tuKBpIR9HXvbJr3mI6nqYg1Can3M+eJdSnKQ17wfzaMbnfEd8dp8eUof52Vg9SmsMqyOb
# DATA 9GQbAgs+4W56M7QaKKGZ4g3YkXnHK8W4NY8AnyfmbBNaIJB9hHNphobnr3HMGQaH092sDOF9tDThXm+Gy8x+JO+I6aflHLAhq3nA
# DATA UvxjxpAqGSHIQz1mCKSmug3B5YQpAEbLlFDEcpUN4eU8bGtScOjNobeL0FvRwhy/juPXuSxs2wgQb4p35wG2sFl0EHgNYpsgzjMM
# DATA PM+O422bu8TuPs+mqysgOV7/YPyBRRG1JUdf48bGICQ4lmMCupJVFHBvuv+GxER1B5zxehQaSVIzz5nhKr/CUTHe/lFr8SYizYVN
# DATA xecNUbg4DXm/UUttJonmvPuoJiP7Hc5jKasShTDmgG87ZFQ/ZfJpLphsNmrta8ymREboZx2l4QtvSKBVZUrfYzJlHnoj4QE/z1yA
# DATA N9/zD4L6G3cShQrL97TUPa0t9/h1dRN9yO+6I9nKi6Kwuq5NtQpGD+bdYGFTHhFs4CcYSKRTei/vCVblVKuh8F7aNPNLMvLEx/yi
# DATA OfnphdTAHUkC8ydVW7JOa6eSX9I71MyVexbgDDEhswYAm5qKQaN0+yWVCsQvBlB+QM6QxmcBjTpqbfV/+Nhoxj2fgaJxtHEqOLLm
# DATA 3R8OPT4Tq2BBpt1njiG997GGolg9MREwnnYJ+nUJ9DIoFSBOIw7eiF0Y9Lb5cjLhH5dYhiWnHqca/P8wi4R5R0hshPcn7sdUxUJV
# DATA r0mktM1jwTbjLBAsAbBgKI2RCPOaOMO0kIo0k8FPs1wxXp+AQN8a5eAD+xHzZXKl8QAvTcKt8fKjZtsBOuDsgPNFwLkEkBxydsh5
# DATA Oxx+DhgrP6G3cefIhDMvHKrekMPmEmcjnIvheWNGxIfRghp0diTUdkXqRdEWS0bwW4migMyZEoUPsQySS/FZbFeUVlBbFt8YN5h/
# DATA ThM5685OOW5IyMyQVALBYJ8S+BZDyS6TYSejEbZ/gaaPx4LMGycn9LNHLSTukuu65ilwAUpLyt0x/C7GmWTEAwPXuUVfKTErLk7R
# DATA 6S1CjmbeT+GuJsbTmRLZRXufg3LhgDAOiDRPaMTKSwbPW+Upg2yIZsnUcJLxdjEgHRTxiLBYpke1ITXemEYzbiUuppzyoRRmTCqO
# DATA MCJBpyOZOwmI0fGyZEqocaHYBUOggoeeZgrZUs63w1MeibcXFG0ooUq0sS7jAxV/HEURFWsYj5jaj2Z3AGogOMQeRuxDILNayBYM
# DATA 1lGmX9AV8QtDQO8TlvPxWKcQCTKyYm1aBAbJFHVBDKLrL0/FqE8XsGdsEt1SyI+jbE0BBVYUTHiVUNWYOqFUjluegBUeRjZBF2Sv
# DATA k0brQCyatKJxJJTiwmGMs3fi6ASnKjJJst6Pwf8ypEokXMjYD8UHzlsSmOAnHkrEVYeUWewM1j2Vdwqe1FNpTXU6itMpL46sm9ty
# DATA oT6hupH5OLR+5zhGSjDJsK1TDzLoOV/8ziR+LfdTfbA5EhRQ0/MwEyzMo5P3gSb3pNGVxR4YSivJbxNDps7zkOExpgYEfKmlw+Ui
# DATA xrARpszTNVXMk8x+KgMK9KUkbEwIAdfVlGJjaf96lpyIfaKXUBfBGAnCVl3gtxNOf4F9laht6YtUoDlCCTw0sm8TXGLFFdD5qZWx
# DATA pSGeGJGulKcLKTU3VR9hJKowKSE1OQ5IY0dGuMIgWxiGeYowOy2zyZr5hE0ra+F8wcwvIdp/8qRiNHQWRxD5TU9tBZ3/7/yXZ78/
# DATA ++bsf5x9pTRyvjr7M/3/y/PfeGf/DE0b+uEL+vc3q9I5/41++Jpu+hr3s/jNn89/ffaVR19+a0R0/kCJymX+CqGdX5z/uuKd/0d6
# DATA jp7BbVDP+Ybe9EeW8fl7+kE0df549vX5r3Rm/kK3/F6EeiC247R0XoDZDAZlHF+iAadPfxYF0uyjKKF00nigIVjNe+fRfCL+ecIj
# DATA YiRjQzaO5zRaTKxohB4csYo4j/KYQT4XSiYT5Z/opZrmd6uoDpYTVXqqpzhpneL8Ro8gty2ss65lbk5eJzcdcysgXX65/MBE+KbN
# DATA 3e/Ld/bo16yww35NufVEbW6FM3UCOzs22/VL7GDtPWL0icap5CFGBr+oPQRksigqANMx+ROuR6bbzxaYqZZ2K2tpTiRhDqXEixV9
# DATA nYvNb3NAc03PelYyOxcXw+nsOCRwE0hAC+5cEQC8IsHNW3P+N+L7d3L9l/X8t+P4xTxX6yHX4Hn+etdNiPFYNcBSPMVXrynvqpAH
# DATA vW46VyuJqvGozlK8VAnfRFI1maqbiqcosL10fLoYTzkVOWDCFbSrBI9qsnwhkgbiCcvLLLFSC5b0BWp7oeKzckxuFB4n8ApKa0bn
# DATA GC8QcRN2p/SgRgzqXN1hjhdEsQixH8CIk3C2sMNig2TuNHacxo7T2LlJjZ1dvcpO05xdUfItQ/6rIP7rAPxObcep7Ti1Hae249R2
# DATA nNqOU9txajtObcep7Ti1Hae249R2nNqOU9txajtObcep7Ti1Hae249R2nNqOU9txajtObcep7Ti1Hae28zyp7QSt8KpqO51RazR4
# DATA gdR2Vteed9Lc4dpVtYddmR6/q90uMKS1mqVab7a7Rd2cKOqOlLARDjdS9gacaKPNNCADTjWQZJgqw2+2iyI+DarwNdJInabXDOoe
# DATA 1G38Vm/id+te0C6p9rT9VqvbX1XKaTa8pt/7kd9rjpvd4yBoTf2O79V/5Ncb42bnuOEXszAIhs1+f00hWt16Xgg/6JlCNIoJBL1g
# DATA 2FpV7KGK9ZqdYKxq0VLPMQ+sqOe0r6CewxZrqeeQ8RfUc1rNbngV9ZzWMBr5uXpOO2j7naFRzxl0+6NhL1fPabdbfvfm1XOUjVfZ
# DATA jI1faIiCjna3hZvWBaoa7EcqveOTSpeRVGGNqTUYH+6stFN+mwpw26EtgRjqLhwtuB65HTvFVbkdNdHsGrCKNj7knRzjcJicHNQ9
# DATA RDfqnm7JgkAP9+vVV+iwu4HmHVk/KdR66abCWpm485IYzuGG/QCr3kqpJK2L1Mq67ZaU1VCjXJvuKLllNE3+Lg6lqjFjs4pPobUv
# DATA wIiFyrMbUxVGT16AQpzKjlPZcSo7TmXHqew4lR2nsuNUdpzKjlPZcSo7TmXn1VLZiUeC37DuAYt/bH8T27mrPKZyXPJbhW1x//CJ
# DATA JdPzWOoNlXGXk8GpI5PM6/QE5Hc+e+311Xcooz7UDkW9ZPXG/BZ1QIPuYpx7qESCPsQxLun5DOUnp3w6R7+1nKWa9zfqDLx1KI0P
# DATA nqGtyaBMFqr6Bvrhu9s8/jVVhcHMpqi8OFVbPFrkZabR8bPX3rdO3pli0HCpSiAT3dI5H3cE3R1B3/kIevFAmDuL7s6ir54a3Mi3
# DATA +TycUS/ZeKG32OQ0HPljAloYc5azpSji23gYhVlBuoVPRIPZEspF7GkyGs7knLBmUuGtdKXTsrueQeciMD8jfDmT8ylKUHoVQqhz
# DATA 4ePrM+0i8rfmMKjaZbXKX6+wK0yQPyk2eEUcrn/M+czNFd5uC/rPiNMx2Yszq6o3s7wbQMzU6PK5yPFu3WGGT/upFYZ2IEoc7sSA
# DATA JvcxuesmQnc1pHJa31OfN98tx+uZ5Y4/bb6Tx1xFMzuINt8n4zaXnz9tIZWXg6aazl1wqM3mDhezhcu9YAmIn9u0rvkviNbzUKfn
# DATA AfJJ13m5zkpkmxzWN6OAoGq2vHTJtfGv//BfTDnKGbfqf84UpRhzJuE8519VS4m8Jy1dgiIBGC1hKoYZmOCZixpspTFZIYsyhfM5
# DATA 2STz69LAjN5Hk9jZQo7/g491Af4jzUPLXNW8+KFJZk/IuNVhcRXzsntmfvJZd438YLUJnOGyKoqpGX30ki5wLJgthe61hADKrK2X
# DATA aqLcUC/bQH/33zc3kDZ6aZ730AxkyJluoE9OEuqjKQ1snj7llykIQmPScoZIJLmkec17j7w8QM40ORZCCioDEw6A2OAo4mEVDST7
# DATA h1U7RZrdQrXW07eKKcGttYsZFi7bLP/5v21uFjXESKsIHeggSWkyYnrOTE2E5TJPc/rM6cq8yvLJm4foWEOBDsLgO6IxPDlRTVTE
# DATA kUzNzrC44Aety/ECIPrpW8ku0a01VD4uX3qE+83mltJjvDTVp2E69Xh3Vz7EneCaiOMMj8GFTS1zRA3D6xcY6yJx97OhUGlEzB4L
# DATA nuloBhEcaQE1G+hHrNwRL4STA7tj7Z9ZdeLp2ycvxq21ztN4oP/7n3f3QG/ByUapuASLB3zKuJrylT5USJu7VDhh9vLQmy7J/0zC
# DATA FPvk5qBPRkV7PxLwqBwMQSRoGEi3QYs/fUsUsvsidJX/umtXeZCMFl4fZh+idfJhDT6+T1U0BZcNOGMG5HkwOWBG6HD40xD7c5TF
# DATA Z2islPF4PI0nOG+AmgJLBSH1z5exsNWABZGJVaQBNSP0NXSVQjGu1EBFECgRTRsEmitS3fc+THTsUXMK8exDxQSTVFQZ4aATHsR1
# DATA wyrin6fRDno1yF2cOLcLpV0hlOYiZ69I5Oyyet3PBbtjYf/ldtlumXOTI11gqyYhyiMOam1U7n5OWSBfINK0i7ih7X2PN6HivdpL
# DATA rl3Ley2N6CZF79WSq9sMO7YEXzAJqnm+ocTmYFJFYkfCBnmSmMBFHmRSqn0qIDyFKLeh+csbuuItM5EvBS0gJYOdEVKErMyFvcZq
# DATA FD8322TOp3klLvAPEemaHUE0UATGhbfHUIFbzIJa+EZxZh0YOlHA6pxU1GYS9ThmQoh1Ia2FeQ/Qt4eNuODbPC7Yg2xmk8ri7arg
# DATA RJ3lHV64C3VtoYZrrxJ4tJNw8NHBx53ho21rbh3WrcM+JWrcCFJvZh32A9H9tJmic8XDZ6NUcRsq4bz3B+bFxwYLy5zqp1xeW926
# DATA sl6YLyTly2Ob1hbt5Q17tWbT/aVAe2kpYdNThfBvIaa96YlymLIcZt30XDl6Vo4Kblw5LbQCb7JCTmFOw3jI9iALTd99Q9NXqmZR
# DATA 90K/XPacipa4Omeqlc7Li+A4ZK7192xE5WndexrUbUwlITP96h1UxHlTwfS00IFeXAlxLDQtWAl1jpE+U0g1mdhvieban8iMkyF4
# DATA pGdSRkSS+o9ZrVoyVKDU6Bk897YeSDC22O7ZUwQhPAEwkF099SmQuIw9su44lNAy7yunnIC4Gws06ok7yWrD5fPG9UHj3NbyvYXQ
# DATA 8dRjFLV0qYUv1gB/eVCyJQ7IVEjJtKAN+F+UiN83Z3+mf/909jVk+L728I1l+b6B1t+fz76CKN+qOuB/P/sLK/79Tt399dkfPBYK
# DATA /O3ZH8//z7Pfn315/gt69o8q0T8oCcE/nP8S1+i3b86/8OgLFAlFCBDKhMiDPAfBQtYN/IsTA3wRUH9h7B5FJ4QdeBI9D0Fdq0QA
# DATA MKpPR6CP6IOyS8uA0MCHVdn7SlY36bPmgRqe+3rQ0mP2cs6vQRfi9AhkDCR+Ei2W860SgPdBdeENlxk2u1B/dgKABbyvR4nb1v9b
# DATA bZabU/9jhMUKK/mtBXsr65nfiU6jeRwR2tD3v6MueGAZgoR2kl6zDCCzh7Ek9HLB/l+d0aIu5pQAd23C65cCpLEGi+DU52fxCIMO
# DATA i8GziDO2y6XJI3DoRHx2WaA8ACuskAa3wQJbGJZM/S8/Zmrzid57og1NQqqExFnjBtO4+Gi2Igu4u1luxjorHe9ZiQPuXhgnEugQ
# DATA wvUhBC0NeCVg8GoEAW8NFNwAJtgJElwaEdwuIBATLVeHgQHPTa+6CUlAq9Rq+WtDFrW4GIcvHp56R2k4XIZK9C/LVx9AY1hcY2Op
# DATA weKixKls+sTS/DGHnrDWxrSI2TwawPMbKLaTOKDx68zMTQXOZB8dVeAI8mVsgNVkVIVx8jhLNlTzwGKL47OhIAfE6FgBT+VBaauh
# DATA +POULmW8lqpaW8E3WSTkzPKNpvpq3ocRBOTkgmzae7AEDEmT5dHYW86omRZyhp1fnDkZQScj6GQEb1BGcGc3tNMk6bKA+lbnCFeZ
# DATA IlznDMGpCjpVQacq6FQFnaqgUxV0qoJOVdCpCjpVQacq6FQFnaqgUxV0qoJOVdCpCjpVQacq6FQFnaqgUxV0qoJOVdCpCjpVQacq
# DATA 6FQFnxtVwagTDUf+FVUF/W4QNcMXSFWwvAK9k6ZgUTyv17TE8zp1I57XKdbrcBA1h6M16nvtwFbfa+bqe+3exrrNG2bq17te4Hc8
# DATA 32963Y7Xa1X9VuD5TZ/ai64GHa/bLcnyddq9br+7TpavkGXeh7maX3qhJXnod0x+W0WByXrUHnTWPB8EQf58o55LJnZ3e74hr1T1
# DATA 1Qry+trt+WbLyn/Dqu8d39/qWpKPzUbnsu/323Z7+3n+Gzvm37YXaVt+vLnb4+2OXXxb7HHH6pdHVPHbvcu+v1h79R1efxmRSOkk
# DATA WiRSxjJLJHLQCYcdvygSaR4xIpFBvdFv9QoikUG/2Wm3cpHIQX1YH46MSGRz0O52m7lI5MgftrujGxeJnGE8r2YPT/N1DjlCeRxd
# DATA w7pDYIU6NOZi/GBeqxFhAfrIy2g2g2n9mj0sqsLtZGrgLirieysV+06NcnZTrCxkVC96KF1EaUF9j6qSx7vWWq1tqRp6drWo2zy9
# DATA q6VYN3rWin3yhUBrSdBxyw4FtR9BylHN6IdpdADSy80qjaYeKqXiboF+5UaubG0vDqaYJhM8uGImAp+CXWqKU3AqkE4F0qlAOhVI
# DATA pwLpVCCdCqRTgXQqkE4F0qlAOhXIV0wFclXEcRoe3QXUo1EdZ8yoyHfkqz7JgkpQkosf2IwC6FWv09NkC+9iQ+Sev//6Z6/973+o
# DATA seLh/bU8A/zMnqQfzuWwAd5IyeybdAKk87++lHTeQo/n40vTcLYchczTL6e65Dwidee5HH3DoapQJBeiR3QjH/4kOJCRaysoJBbO
# DATA 6LjT9+70/QWn79cc4XJn8d1Z/Kc5i7+Rj/NGz+gLI2LCB5Hz497iVr5r+DmfPX3MbXB1ircDjarJwogPyCrUuTed7iuVRN1DZxwA
# DATA yQn9dBJmWDMXDKNlp1VkkpzGM1n3qivWSV4FUnyT2G/Dv27WUzRO2TaVy+bbSsRk3b5mch+01mU+sLLeLWS8Xmttzrrx93bW9UVl
# DATA R3vD6CiNaKp+QQmstEwJ7GumBO211d+wa98PtlT+RoZO3Utg0TJAvKjsnJbHZT1EujOV3qyPuBdgH+ZNi/Vdhl4V48h6/zTv5PYN
# DATA TLIv9PnS3FG2kKFEnhR5RmMSeRp8c/9UpBwL45LmHWD+Cp0ajSMEAhVAxHxvLrBhGGPux4+BQ5gpNU7CU3E80pzs+zNNrHG0DMnj
# DATA LKKIqcEVscXnNMAR/MLRekUKsiZHOxB4vnwH1kte0SFrh6wvQNYl0ORQtUPVBVS9WVvpeWK+KvaC0NSXIb/6IfT3DNsRVrFzriPm
# DATA k0FIvGL4m0S6OJrG2ZwpaLxPjLoKg3fmzYkQmTuJWJm14uk9G/BK0RzL+Ck9AvspI+qiguMK2ZW5j1z/u7GiPhonafyzxFDeKAb/
# DATA 0MvCEfR1opRAEVMwmVbJ5knOkM4URUwapWYRUZidsucdJ9MIpDw8myDcVxGdDKHiwb3krcmxxoAQPFhlVFtYRVBs4NiqsGHKUMA2
# DATA w0jn/X0Q8xQHQGydUKw90IPMB0SDiZazkIEN2VXNezOeJbAhekbL7GogMIseLRhI8pIKKkiNo0mGsJUaYRUEEhOY8sssodB1YGJt
# DATA 2f7aFkaYJEe6hB/jRLO0m5hVYc4WY0EW7B9xTlZkdBeEwmtyqtjyecTPHoql5X5Db4oU+teM+V9HoGrnQmhGUhY9Zbkwj8+CQW4b
# DATA 1bvIthXqI6Hzkl4RnSrKLHjq+ZSHMCmjsIIJ/Ww/bw8OAObgNFwYwrDcH1FdkMFSGWXCqfiUqMqwy3WC/SVsyjhCk9oGfZohNs65
# DATA eUQJLAgcxkOowda8txPuknB/hpkMJHAKMI4w+KVWblYUkBhZXcj7avLSD1VjLy0GfbOeYjRJzRVxEqdyQZPsq8lZ8Xn+sTj10otT
# DATA hWlVnadAajzLxzJWLBDLzUXtFc3+U73PN8oTk/BUSYcXoUpGI+H1vjNgF8pyPcN4KuPP9b4B2xTvfah9B8o0j2aDeHK9b+E93O/o
# DATA HqSX0OwR9Hrf1xIBi1Fk9gxRx2MsOaPeVnzXneXkxjRoX775lVOidVOr3SmD3UTqpZ9IXVZ69vmiEDZ7em9Cw7Rc2deuYLqG6fhi
# DATA /dJJQUFBOIA5DFnkFd4ir/t88Si/iBSiO8oteIWN5RqE53SrUi9mslFbmRzn096KdwSG5nxOg1mYF2ICjK1WZh46oCmwzR8rrK2Y
# DATA NGWL0qw0jyaUIgkafwuBbsFqCb0cRxcTScMmp+FcCzns1AZrWvSjNOKIeoENO4uyTGsVvkLQLVe46ocPo7Qgb/VPZ19Bder8i7M/
# DATA Kw2q37PM1Zfn/wfLVf1P7/zvIDN19ttVcat/hFoVC1JBx+qL8//snf3u/Ndnfzn76vxXlOjXFe/sX+iWP9H3X+C7d/aNSQ2qWZsF
# DATA r34BXSv6r9O0ehGUbMmG8TyCDWRgTIEdstyzuAhCWzF7giFCE6ArV4MT5mQS0phx0ILHpZES5hnKpQRjnOyvFY08GjkyjnRtlbB6
# DATA Exto0U8iDBZOwMoGoDII3LZ6VblFbk67CpTQw9J710pWsYmZG99mg7sZsSryenO16RdWik3CyTA85X2EZB8PIydYdVG7XbtO1Zvo
# DATA BtwC8yjFWVFmrMdxvBELbMvpS4+wO7hM1CqItQVPr/eDLP8ojYZxhGg0NApoTI1SRLvy5RQ1LsYzgkNLqWFvusxkPBMYdiqq3oN4
# DATA Hq2oWO1iqZvxTKnrPSv1ql0K4XSrHAq4MgrQMlVXcP6vROTplhz/tfv9ndz+rl7/tpy+GGOx9MbJP6vOchPqU8UieuNoMgc6IeAB
# DATA CWaTubzA6fh0MZ5iRVaKfiCuFkTvOOGy4A+Qlka1yOooDZhQM3qPAH54TH4y09WRCrUZbz3Ammy6ZC5Fyv80NrpA27Wn1O4IRJgi
# DATA LFFHfKZLHDHnfoMzlxCHBQhYnoh9QSYQoor+PyzAC94HqDdRKCkgfgkTKEBqiv7BngrgPL1GvlwkoIcasFKXE5hyAlNOYOrmBKYu
# DATA 8iM7zWV2h7q3iNqvAtqvB7M7JSmnJOWUpJySlFOSckpSTknKKUk5JSmnJOWUpJySlFOSckpSTknKKUk5JSmnJOWUpJySlFOSckpS
# DATA TknKKUk5JSmnJOWUpJyS1HOjJNVuNNtB54pKUqPRqDUcvEBKUsWV5510pOxKCdpeo9P9vNqs+t2u57ea1aAe0F/f8+mfZs+jr8Ua
# DATA GkTdfqO1qgfV63gBVJ8anl/vTqt+QP801deSEBRVcn3QXycE5fckYSp/TI5bSx81LOmlRqttNb3SQRJRoqJwVdQMo1a0ktFmx/eC
# DATA LhW75fmNYNroVv1mS31byWfU74/W5rOxal/1ltdstcbtuv+B3wy8ZtcftzRfnKWB1WoG0bokVy223aScNvwf9ZrTuhe0qvSP350G
# DATA 9Bpqli4+V4MufVn9ofTSbrfdCAZbXnoZqSPpIVrqSDqbJXXUr3f8YFiUOhrx/2ypI/oajuoFqaORPxz1/VzqqNOnqgqN1NEwHLR6
# DATA rVzqqNts1f3WjUsd8Q6TKkMPW0tIZbY4+/ThCT35L3VzezJgaxrJzGCbyA97rvzNO6gPFYJwbROEk6W3VYEiK+3VgDx7WNk2Rw9F
# DATA D3cVJ9JIIygn4F3CX295bLvz3ihCZLWgHQv0BEJvLk+pcTto1Y5q2mL9bC6OUxJySkJOScgpCTklIack5JSEnJKQUxJySkJOScgp
# DATA Cb3ySkIjpSPER6+owJWTu6PvyKXx6VBWDyH2Q+CmkpmfspARJV89NVdPIxqR1WWtPvQu0mUFodHrVENHrA/0KeVQLp4UhYjU7w8o
# DATA ef45W/vzezOQIgEs0Pv4vtO1932SLMKJnO/juz4IF+Maxw32Rq+fvJ69fqputnWG8pMs7qi0OypdPCptnWtyB6bdgenNVH7PwUFq
# DATA nEkd5WYennohfi/Qmy+Y+UTsGS1gKMJhNxX8DNq8ySQ52X7Wdxo/4uPH8zRJRvr8MXjGTUcl/4utKMs0yp6C25w8YnqKoiyoSlA+
# DATA fdzyvpct5xhUo6Hq0XFmlI8I2Shho5QcHqwTdHqTeIFFnIQmDxkzYYuQySBdTvuH4IaJZ3weOzOHqkcI9h7z+d1PEcItMJikzOku
# DATA DNrZIEn4icFyDpptOde8jUH7LWCI9FT20XnsovKijUCyDhZAJMmtOouiYaaHMylvtkgFLlM7jpPJkM+6IudUWJoDMx04WmWE344o
# DATA y5NTJgo31WbaTph1mCYdp9I1KzqXARO5SbJA0elSPzmZeOEkS/hg8FaK8HfJvLnryLFtemuUWo3HhM19RptcXfrmONOn6E9gixie
# DATA mdxngvO9GMdrHjOq5yP5ABtSItCjxxM+mYuz8VnNe4vZmtl2PS1QA3OgzCNVlDYcYiMQp2WOISpW/3BxEak71xzn+YQcieEVxHZU
# DATA nH/3cJQGL6OuE075deTouHUUJfxguZDGxbaauToNLDzx5rw3rkxipcIFs/gZaOpZHCczjOYPJT2Jr3CKBA0ndpXE5jx3mE6vxmv+
# DATA phBRo+qo81+a2Byd8LqZzT9G5aPxRghOy+h0A4TmubalEB6hKRiIejkfwQ1wmhtmRgY1M9X3MMzC590Axfl9HvYNVlJsErfHBP7y
# DATA HOTOE3EzCjejKM4oyiblphVuWrHz9GHj9OPmphUPUBW5HI5kR08pnntuwNuQKJVAGl3myJe3d3SRLKZ+wAxY5kKuzlG/iiBpfbOs
# DATA Zx7ao1u+r794e9++KLP2gybDhYu5imd3XZ6bLSvLvV0VVDneyAolk8UOuVS35xKv6nsBUq1kza7MRlEhdUvWJOhJPxeikjtkUj9o
# DATA cmku5Li21rkoo8G2jG4UQpX5K7yV1dNeXDVU6WpxViQ7Mpyl79LYQr3DOzJz8YrX7n7bM3brTQlSZ16jqe45QXyaZvk0kY6OUgyU
# DATA /JSWzML0W3Sz+EYejvir4mGTmakROY2ZrTYemKEOb4weyZqJnjJgGQyTeqRVojJjei5rLNMEtplolcnTsgqBSX8+LZHcqdMHkWZB
# DATA 20Hl9OXB3k59x2Hv7dF8B7RfSqB9WZWdZ0yEyjuA8w2yqwDUFqFh0sFQR7ANX6gUYbMKzTOlT30haAX5v9esaVQier1uRaMVqty1
# DATA ekY7kNda+6hzClt8i0BcmYSjilHQYZS1zMYKYJXsFDvFpWXVbvE3xo1776Yx1m2wS5GjiHQJGvXxI2AYjv7LeS5WO4yLcIcmkJgF
# DATA RuuWXRSrphCZCj+pOsjAW7gU5CkCGJqWWhFVg1pMdu18P8CaFXJO+K6Uc6HdNYsqlDtevzB9QjhG9bKM0iDFcTJsz7ZWi5g+lZee
# DATA cBZxS4bR7XfMLR9rmyWs/sv5fYCVILVAp6fPUZEcNSwu7PGSycSs+lEelfgkViCwCLY5o/SydfX6ynB3WspBBNwG0OGxtIP+69lX
# DATA Z388++b852dfQ/Tn7Pfnv2ZRH6gH/Zw1fL6g36Au9JtV8aCVh8/+fP5ryA39/Owv51+cfXn2O/rxV6xB9IeKR5++OvtDlZ74Gkl7
# DATA fM83dA+9Q6SFNooJUep4y5f0BrrRCQo9/4j6h+Av43ViHk2UWthpRRYEcUkGWrU7NY2OoL+s6Zxl4V/Zq3HuKZM2F1SmaTTeqiH0
# DATA 1jgUVgOLMtzpCFnoWg0Jt60ktK5dbk5NiDcEjJO5ufFTdWG9ptAozofpd+OFiQRfs5qQiBozXpBYkaXo86rrCO3SYteuJnTfE+F1
# DATA CIFXF8t+ZFpeIvgx9tBOPdkJXvM+SMgCZkYIkRrxGHzvoPTAGgFzeACWhWqzS4jPE9n0kSJ8OGU9RgnWMfgSsUaQxJbFg7ab5GYQ
# DATA s6afPSvpoO1FcKJBztNfxtNrnaArOvhXI3R2W879Rnz7Tq79cp795h27mOVqDeQbXW+vt9yEUFBeMpBoUQLZap4XiLhhs6be/Kfz
# DATA uzRl50NOLCeiGxAKMDH/zvomWAJjtRW1JZTfMg1nVLrMlFtKa5IXmaHpnIaw2WIn2SDgqwUO8qMeKKVRSqNd7vRjWe7XC1tIhsnk
# DATA WMTIKAClkVSVkUQ+FUHliuXpE8j8JCORLsaLyBC9BwsUO+aIRzzyqFc9FDWUExoosGcQfZA3GKSoOx0QdepBTj3IqQfdoHrQbj5l
# DATA R1HzizHvLYP3q2D3p4XuTjvIaQc57SCnHeS0g5x2kNMOctpBTjvIaQc57SCnHeS0g5x2kNMOctpBTjvIaQc57SCnHeS0g5x2kNMO
# DATA ctpBTjvIaQc57SCnHfTcaAdF9VF9FFxRO8jvNgat+gukHbS67ryTftCRKTLvIixqzQxb0XBU36Q1c++NQZwC/4uwTyAFUcI+HSZp
# DATA YHoD31cKQ4Xb2/XmBbdbOj+Utkf3ePRb1e/R3zr922t9n65P/F6drrW9wG/StXa106sGzWDc7H0QQLCo0x13mlO/0ao2W+P2upw0
# DATA g00ZVwJGd44KBtQMfGSG3jCt+l79WCR6tlRjNOr32uslkuor5kl5bgX1cbtZ/wClbvZax836tFlvVpt1+lSWIOqFnX57XdLB5dWA
# DATA xOa1GpB0H0sNiIox6DSKakB+p9Ft9mw1oKDe7LaGBTWgoNtqtMNcDag/GjaHQ6MG1Gp0+t0oVwMajQaj7uCm1YAUKFkf+NBlLWEt
# DATA 5Ymwca26HYV4dDPcTn5vWfjHTJTWTYp0GA1z3Uqz1mT9n4D1f1bXo9rFTGlwYw3Tgl24IFTjYVo9wtQYehb1YXRUsdbe7c9e0Js/
# DATA qnyrUW912n0O++1XNqfUu2RSOsvZPBpcVpVIY15ED1cglbUit3lxXC2FS0y4mtEP0+hgGKYPN2sP5TVcsbO+GXOUYK/YEGMnpyTk
# DATA lISckpBTEnJKQk5JyCkJOSUhpyTklISckpBTEnpllYSU0s8n1rGu/Dx38RxXWYZHdIPklDfVkVYXwo4AdCOo8wymNRbzeSuZMgH6
# DATA yiFvPt6GpSRhqwpxUCWZqeNrmpC2eFBM+qhM5PRJC3fG2Z1xLhy1cUed3VHnKx513kg+eDNHoN+NmeuCz9JyCLJ8elYfhX7e6DZu
# DATA g49bOReYDtmrogxHKfcG04soms2zZsDKrxiS5u5abu6WTdLs+/UiTXNrC9U1Oz9QuqjRiy+8IVjWsCjLPTnBtX7ojYQHU5tCus3L
# DATA PR/T2KfkhdhO3riTKJLANU+0ubrIt3h3vEUaPWSuyAsfa/GLbBgwBaBh+uTis3ekNDsQVb+j7RMm68FkX1yW6g+iMFuCNBoHawdh
# DATA mhNUP1gIJR+NJEmykBvkWDNofcIjkD0jHnVCPqvm/ZCd2yQ6JqPBAIhBdarS5m6sxGmS1BAPpQnByZr3MS8ACDSSB5hvURH7kTs5
# DATA RUNTQ8SLAn01xLQKx/blHKmXLnHGG0euQxywB4ej8efgDyTERjbLjZ/R7GyZzSPhP2TG7HC2HMERp5hLSYLQRRrGoxGuLPvMpx7D
# DATA T1NiLLuzDuspEgIqwmJnguuX5Zyvo7d28NWCrw6vvhJ49bLc1s+YsofXtfMF2O3c1vfJGzFoZADJODbLqShYRyHbwnF922Q/LwTf
# DATA xU3QWq/a9bVTW6/ldLoqvXW+6K/hmCAKhX0iKIuyzeWk1gx/TgnSiKAmLwXR62rem8IbRLMkIauJwhkgyqcgERK6lwzOjWVGRcGR
# DATA zQ0wilBXrImfCcMlhHkI1D2kN2jFkMsZzg80EYthdTLh8FeL8aRQMw4MOTBUGlNdNM9F84pj50YU9YwJDVkPGMLFyWQiPPtlwW7V
# DATA T8Isp/Cree+KTjejpHX0fAUuv3maDKIh1LiFii5JP19GEst5Gn3u+7ERdTZqvAvyoFoTcBovRGpaPKnHXC6cgyV38qNweURe82Ny
# DATA w1otsMIJCCyR5R4l74ABIxyNEBTjUEke8jR++r0Z/P1C9GuXSi0imvajIUjQhlE/JY8sqsjsQpkEEDuUtkpZi/fP6RlFDjgkU0Ac
# DATA lDkFFTTINLoAcxziNakESxX5NGGA4STqh2nNex/4CdkkI6XKDZUQ2DDEAANJhP5EiNfGTIy3jsiQP2YWa6GEZDOoXn9ODR+PwPM2
# DATA jbD2Fw+2ipGPmdWajWe2QASHo8imyJ9ClCMZjbwjclm6iLJP0pssqVIHIRgb2Y4hrx6ehKcSmNL5VG2Y6bAOVx/7AUpG5ZzqJRMG
# DATA bsSXmIX7UNEaggoz5ZMFynCNOReENRawH9Yb8fqUgWhj1FmVmj2N+BbQhLM+eE5UDcIp07MIxiRU+BjKJEz/FE/o54qOQ3EBcrGd
# DATA QZimp8zceJ/qLOS4nUpIFOZFPE7r+ByHTMmXV9KHUcylkjixYr9ESO4oSYZWuF3emlBHI284kr5WbMKriX2jL58y6yONMd+9tNg3
# DATA 8nbdYt+Cy2Pp4Iq/MJ5BOD4a3oDo95vQvFd0oWrryA1ofH9aYiG9kTexuPf76BoyxpBfk205mSjmXO/b+BTQp0YlEStE8zBOvYeI
# DATA FoerpbtJRfGXY6pjicskYTo8Qmzdlpf5f5WMzDcs6gJ1mK+8s6/P/vn8i/Nfr+rJ/BPd9/uz34rkC9/Fyi9Qhfnm7E/08UvWkvm6
# DATA 4hl9ma/P/nj2JeRqvsZPVf3U1x59/VInRbfRC39x/kslLkP5OP87jzVmfgttGqjQOFGZF0CmcaY1u1ZicfMogQS08twLIZh+S8/X
# DATA JO5xxNu24eSUaBhz9zK9cK7cZRwfZU+7wuVsuFVl5j7fkr/ZacwUZnNmZLhtlZnVdrk5jRkuoLnreyASp7qejMr3DcH9bAS9sN93
# DATA kYan1yktQ30gI4ydCoE5zTSAxngmhoZw4jLbm+raVWXMIDSMCcbziT2BOgRf8RRI7uNHHtuF9zFvD5Cw7RH2R67bVC7ah+Bo10zf
# DATA aLNZtGBOc+z9IB+erWjIbLO8zThlpQ89K/2Ybdl36jHOpT+VS9dyMlfy5K9GTPb2vPgNOPGdfPiOLvymPbjYYrnY+bbJZ9hjbkJS
# DATA plzQXFnGcE7kOafajEIlMYPwG9MNINI1oybNZLUWxTD6GeJWIT1xHKcsF4PG0rIyVPIww0UcGTeKwlgNFcd6CRGZU6Atju1Kikey
# DATA zQzTBPrYn0jE7SiN+DyAVLve6qZi6+T9QYXA3y/UIzmE/+cqSS3MUJQZiVInFuPEYpxYzA2KxVzgM3aThL8Q2d4qPL+STvVTgXOn
# DATA D+P0YZw+jNOHcfowTh/G6cM4fRinD+P0YZw+jNOHcfowTh/G6cM4fRinD+P0YZw+jNOHcfowTh/G6cM4fRinD+P0YZw+jNOHeW70
# DATA YdqdZr9Zv6I+zGg0CoajF0gfprzmvJM6jF0tjbrntzrjRqdxHPSa36fvxRrpdzqd5nC1OluB53frVKGd46DZ/j59Lz5HttntK10W
# DATA bktpK2m4U9FhCQq8Es1esY2bzVJG+lGvU04wCBpXTXBY7wWd9kqC3eB6c9ho+tebw6aYzvXl0G4UastrqEOrUS6Z4IZWthrlWnJo
# DATA N8q15NBulGvJod0oDUn8+nrKJRO8uKdcSw7tRrmWHNqNci05LDRKq3m9PeWSCV7cU64lh4VGuY4cFhrlOnLYCqy+3Cu2st8opagu
# DATA pKr2y86/HTVKUlztXjNsrhVLWyc61mo1LNExST81kmAWSNGpruinBa2nS6DV7VkJtHqXT6BQhF77KYuwWwKX0TMTjKb1zATuWXpm
# DATA YbPdbERFPbMR/8/WM6OvvWhU0DOLusOwP8z1zDr9drvVNnpmw/bAD7u5nll30AyDG9czU1EPtaHBzIQkGE9YkgMUVvRCL1Kb+VmX
# DATA VyrXLPoXUy7rmH0vIhAbhxXJSWkvyprk7EAkL/IUU1frvhdnw0xf1u+S07fT5Pgo2m2pqLXL4rSVannV2Y6ZaBsphp0DmcivrB76
# DATA DWuRWN3rB8UojDZX3mM5DofJCS/EYMWt7mmbs+q2xwELnhWb2dyG/XR6Eqtqu75ZA82u0wsiGlZtlWySJ8uBE0JzQmhOCM0JoTkh
# DATA NCeE5oTQnBCaE0JzQmhOCM0Job3aQmiPlXXH1HB3lZQZPlOhK1wkdRFH91ARcruwbt6lgY1sZg+mFd+tH8Zv8BOH8euv7z/GRb7t
# DATA MB7tncQzQleEw07ni+S7APEfQxRj+iNOZ/+x7kHzuyy0xkIge82g1+y1O0GvfYeztP8d/qOy0L8LDPhDmr03Ahl4/f3DYfJY3lF+
# DATA xV5///AJ02bu9X9c/8m9u/Su/UOhfMOFb3PSr/uHTyIC64oLzsqL6L9xgnsqH/t0t2IfnS/J66lh74lkD8ZxV/380ySe7fFoRTUI
# DATA fTh0htfVj7JAu7cXVvrUHOHr/QqhxxzJq9JO4rsb0ewkRsNMYtsg70r3oHajN0nZaOaI1zLGlxkBDpCj38+xlWA23JvE+4dSR8Xf
# DATA eVWaJu5qKL7n1/eLN8AFq/y8hXtrcnqajO2JlqwzRz8ds4pjVlllVjGHgR27imNXuSS7ykZS7BtgXfkYdFyaAWSSMN8Hc3YZ4pVn
# DATA S+R1G+p0DAXoqkSCvGTEhblAlk49lI9I6nuBTXZFkc63BOnathydv0WMjuELTB8fMP9AU5TE6NQ9uRidfmhFI64tST0SiLRZS459
# DATA 0juIrl90py9swIRAL7qRGXY/OYkmNIhecG9QV/fOCAKX7t1duo7NG72cW/SFVa37a63RIP4oI/QQDQ3VnqHXIZBlaHEEvpepdlhJ
# DATA bjfaHiax8bJkmULLdyRyKuDfFtQIDodcn06iFgQSZ4rGh4p46qlD94Ysht65whYzbtyz+X+oTA1qmIluFEZkdm1aG3VVC0x2Upt7
# DATA GRhDcl/iQKcDnaugM0cXDnU61JldiCefGdffA5Ya4kxyiBuSozB/AzqNINk0HqSJRYG3ZISq+O9C6l2zAdQtVrnvjFPMe5Ryhlqk
# DATA hKnkBsl0GqWDWPtARq5phJUWbFzYmfuPSza/90CiVf1TxMwi7DKBGzUCSqL9S84UeynW8G+p826rEFWFZ2GJ/EmBU4U59I85ADJX
# DATA +OAzpNMiTkflT5YbhHBQZ34t9jQxX+gEqc9F5GndYQZK+6kVYIegKfoCtKbkvngbDtTg/G0GcJvuGiRQ3KDucsw3v5V/3fwMGxHu
# DATA /ggftqBLccwa4UkI1YYkcBJb4F2hhbHnQzq0OtqZSzrQoGS0OzhiLas7qi7tuijJAfFuGNPPJRjM1pQu+fbgX7/4v9qmFOVsq5pV
# DATA UExRVZKBpItTAWOE79gzQZNHI0l2QjTtqwJ3DXm+6N0fDkGNR0+LFtAAnY2snyeKrJ8M7RU8yPBPvCMromjFZGBTekvNezOc5aqA
# DATA s6FMSuWnd6EIg5c06uRkjUqQPnZypXotWc8Vqre5uXoLtii1DLwsGJ4Ksggnup7vs54MOYl5RWpNT6y51kJsAljE08gWZZtPljx7
# DATA pvnlUhA9KyCpiL53P56irkaE1rIxxKoYeuOSH+DrPMkYote8dyC+iNcM42ywzNBAnJIsSl5HLZv+dtn63Vy3qufqWsWIT0PvAh90
# DATA nb6NvT2h1/jf/9CAVtKQ6gSLBzPomZ9APohsa0l1R20hU/zM86lBewhayPrLIKI5SM37iIZsmnrfF8MW84UCFOsk8XlFD+GNQ+9N
# DATA +w6cIZRwCc+k1Savmvd9+hqxIVP7X5shX7mKt48QhWr+lBwtTTIoiVTXsYGzI+r4VeFzyrXAwB1I9gVjmksdyopPJmOB3A0jRZwm
# DATA VNLjmBDKgx+CuxQnAzPmLQ1NIuFMi1JV5GX0G5ZQJG9c6UexUJ5Cj+w4TqiHqIdDGXmej8GjfanB4z8sY1751M5bN4JUMNkv+TgY
# DATA NhsgYyANjGQ6hGr3skk8p/rkzsFjC4TOeHrTZ35THREEgyq8ujCx8tDkHUULaTquQiwkZsk0woWjZcQDB56OZzJRoXFpcS3Dx807
# DATA v7fYL0ETKTambYZFCWssThIZkKVqMRpnIqEpRMlRnJJ3O0Eq2o6ZxjY2DL80XUfXT1XPJyzIrM54Jw1NOK1Io/WxmtxR2nhimmAh
# DATA l+cOGClYdkKGF2DWcuUW4YosG9twxVyRyrpHHUwt8GoiYfHfAhUt+ErdbcwdTxqldpHW08sQcslnWy7k4kIuaxQUXJTl5Y+ybAyg
# DATA PFeKCoWjAquecmJrLXiTeIEjzsyEwpKYULFU3oRDMPmDfJ6EK/ZZSzA8z1zlF+knWQc/ZFWSj77ce4MG0nJ/00ffC8frunKWzzqX
# DATA LxfCiQyHZTmJlSPp0n8HCaxD3nY6G+isKJbHPO5mk9lze6wR5rCe4y9cHrUSMw7uPWBMbkwEIsjh7NSsWn0/OYEc8qmyne96fGGJ
# DATA 6BShqu96b9H9EQ2mAEMAITkS/i4mYfGUDW6WncjsYYGNdh4vHTP/fqwUXbU2FcRoQ8Jm0McFdxkBr37yKFrRiypay7sxC2ZyAJKq
# DATA YzlYUCGl2V+FJSdb5zJhPW5b5fIfWZbyf0By8vw3HhQpz3539oezL1cVLkt3/iUXvMT9Fe/853Tta/rvN2d/8M5/df6Ls6/wBO79
# DATA Grf/USQw6fZvzn53/p8gXunRhy/otj/JrU7H8gWAbF7Gcf9UHUA0Yz0KzZNzHglqnuyW97KlTFhlQz7r1sqD3IHhM9iZcERgJtOo
# DATA ESas3OEQJ8PSwpg3z29RsXxTaMBEKsNJWBYhnHT62xawLDXJzalXAgccW8O9MjxWQZefyk8oEzRPfKxMEiY4Q0TsWgUtebfEOMw4
# DATA XgPpHxUoVwjGiVru2oLXLm95H7j0SLCK0Y6u8LA5RIBNCwSZMUuA9tvxaBQPsCEf25Zlx02kNcD1rbOI0qCfUwn3ryha7mSDm2FJ
# DATA sXc9K13LnQrhBC6dr38KX6/lLS/v4l+RCM0tuffr9u47OfdL+/Zbc+1iloVqyGUun1m/uQmRy0IZMSUPiwXDtlIpAJKdzhfiCucp
# DATA hh7o1I3DfswLf4tMtxo9cXSEBZaHZAaZzOPJjtUyN6bb4pmNB57EZJBY/hKFvwyMf+muEpeoRqMJiGkD5X9CQz3OsGENREk76tzz
# DATA ttcVWUllSdUCWJAFIc4lU6QgFdQhKgArn1l1HqVVRnXUAsspj7KHFkzAjchylQDbRtjgNDCdBqbTwLwRDcydHcxOM5lL4OHbg/ZX
# DATA QfbXBOydOKYTx3TimE4c04ljOnFMJ47pxDGdOKYTx3TimE4c04ljOnFMJ47pxDGdOKYTx3TimE4c04ljOnFMJ47pxDGdOKYTx3Ti
# DATA mE4c87kRxwzajYg1t64ojtmLei+QOGZh5XknZUxL6s1v5SqLjaKqWKdU4Q35XWq8KFnW7LbrnTUVDtnNdjBuNqfVZtPzu2OROrOE
# DATA x8pqZLnwWGNF9K1u5bUkqbaS13p7U177/Xa3Fa7kNQgor932deW1Z+W1092aVyVmtzavzX6Xfy3mteHXvYDs93ry2uheiw10Bt12
# DATA 6K/ktVm/Thtodq7FBoadcNhetddm7zptoNW+FhvotLv9Tn8lr63u09uAlRyl1mx3xu1G/dhvf79bkselAXXQupqIHY2lWsROhmVL
# DATA xK7ZpmGju4OI3XDUKorYNaPmsJ6L2LU67VanZUTsBt1B1B/kInaNXqvbCW5cxA57qKqyuqG9a9PSr7PU6rqMOfP7L6dLVw66NvKl
# DATA 1rYEXTllPqeyWyy1vS2WqueEeaKrqzIq1qynGZgoqClXr7WiDoeYGhac5D8N/t3owsUzsimvK8pwYgzNojqdspp1KntXU4yTFQO1
# DATA iLu2CUxorxwv2Cg2Z7XAFmy6ajFOX87pyzl9Oacv5/TlnL6c05dz+nJOX87pyzl9Oacv5/TljL4cszcqKTmOeVKhvyNf+fAefb2j
# DATA fxWhOQabn732jjr+NzQnIXFYj5XMWJNtEMWTPU6dldWEPzOrfUb/m91f4DZJVv2gBNjUNxaH0ekOacLt8QmeNYnfKafCyViPZuwR
# DATA jNyZ40F0B+03H7R3B+xf4gP2l2U/fG4O3ueBre1siEzyxqdZZ+ShCFmAYHlM37dxIT7bc/ov2InVi9h38kDlTXAjllgIrpkYsczj
# DATA cAEr4n0l0MNkCFSr1IcyTsxQC320RDSGdzB4R0uIgvUj1gYLLdZv8B7QZB1+2nuXriYgudfsh0ITxRINil2B7DbRBM5yopxNXZE3
# DATA oPr5TDnOoffFIPA0bC56NJdphWKZLrMebmVSKnU5RK9t8Qtm3X6QkKcbq9PqsvlVk29/GIJu0dD0p9FJmOJAvSIUPQkncjQ/VAbq
# DATA TVAQ1kngAHocpkJMIZkvnodehEyS+oPlAkUyh6DLHOWredS1bFQbZtISrGLDAwQ2YXj4MoxCQ6UeZszSoIi1Qpan4dPq8WJL9t6D
# DATA 6s0lModRxGTMItLQhgQCzIwaP0yVgEEyyZQeo1HT4WTSh94JRiHOL07bb8nkR/KaNZX4Cp1Yt1NxGNlh5DJGLlmVo6VytFRXQccb
# DATA 0fiN0VV9L+Y+wCAhVERPmsGGauyhxV11y5yItyEOLMEdFsEBekwj1BxYKrfLA+vHzOhkLuQKt836RRLBjboA2R1UgiXqBMleE2Di
# DATA SxwSwssvyLB+3mTYXMgz3FqfYcmjyrJfznJ9c545NGabLkxrj198RyJT+xdWc1GFWX/P8xyszXPrqlnWATO64YP1MbcLcpwnYDJt
# DATA XbLqem22rVwr89GZbhXyvFEQ+c1lPBlaHg2jxYuri/yBuGHx7uGcj97wAraeSxnhZB69+JSIYoeS4o/poQh6XPe9UXTCIW0OHC9M
# DATA RBU8WGuI5I9SJqoz/n8WHWvNK0MB9kM1ruuhEIJrIWTRsX+WAXnN+xtCCkOe99DIaA2zBPuH2BkkrGtaI1NC2TKQcmehEsmbGXpg
# DATA SkfTDNGBixebpmwvMQi3vasD4Q6ErwSqV9CWw+EOh2+D1c8PbaxydrobcAwMfcFmgYfcDvkq0wuPc1enKEorOYspuxpDcAq+Tuyt
# DATA gtdB4nOh7IR7VUFE9LmRCKJky1hkZuQwyCbO1SurJ+cv5Y4NCvw+jELPIsg7D51+8i76yTOOoeIJiaZuvlPCyTKFwKctysk6rGgF
# DATA /6Bi+/wrKOe1cUkZyU82S0jqehURyfuFyD1C2mQyEKVNIzRTSTA1jY6oxkx8luOwIolF/xlh7qzYZ8kiM76RbpstYpowywoEz5Vr
# DATA 3lthmp6ClDWZFcPjaciajYxaF+mpihIzKSv2QKaSMcTMk5mOk6vJg91J89Uf3UXy1SWzB1K8/Jbim/rVLIp0gTf7cscMoXFqZiJP
# DATA pRWam/Ilm/mdzc2sO4VqZhP0z5dkZK8Fjxi6od/HEAuQE4oma0qIXa9yZJZkvXABCFM0L71I4tkkOZmcCiV0yszGGFzhi8xSD7U5
# DATA b+DDADk2o+JTNeH2ot1aIxZGmUu248dbxIzz8Ur3WJEeURTJaQQtVnI5s6EiA+eW1EpgeT8dxiHNAqcMUEfR4pT86RJ1HKvgVah7
# DATA spIbM5N5XnQh75rro2VmCYec7yPMSDnmxhEwLBDGIrj21H1zW0FvrV2vPAY/2HkMJoNd0C2irht5M9bezh6eroy/WttGmhWoRoim
# DATA GWSMo2mczZn72nufR8yQowSTMD0CrTSYGWeZ1qk/SVIZX6WvyOA6CiGRjLDAtfTL9aV6/ofV7+88rCrfRfgK9Pooaqgc1TDUCtam
# DATA S8q6N4bLRINFwaGItvDpOJDjoCmVvnV8NEOoRyaiGmEisMLU4ACd6TxlvnoadaWZOR/X0fd2KNgLMbS+famhVdO6A5gM0/AEHYR3
# DATA J0zikbVQrYJr+g6FHqIQ20KpckB7L3jHxjOY0XBjacgzWC5qHof8zFq22h4wSMM56pyPhOr9FDpC9nTturWEV2rR2xXwfqoI7csf
# DATA U8wlMAcReft4kBUlML86/+Lsy7M/nX19/iv6/HPoWUK28k/05+fQsTz/Ql9cJ4v5zdkf6f9fnf3h/O9Z7vL8P7Io5p9EEpOT/h1d
# DATA +RXrZ/6BlTO981+e/x0ENM9/yeqYlPbZH8//MyXxS/r7G3onpYCbfk4//J5+pnv+mV7y9dmfz3/tZDJfiEAptqVhuFLDorI8Tjo7
# DATA kFgUu7A+TQ8q/P0Im90RRR1Ask4JtRyHHLkKzRTBxFxDD1G4wbjmvfNoPgF8ocEUjYVcK0CTswNv1c98a0L+S3oi8ucUNO0Yqh4z
# DATA bltBc6VRbk5Dk43S3IWthbymriKAK4qbZNpxYm5/wF89kHYtJyAJu04BzTiTrCB6KDsbI5z5DaEfdBotnHrmLm13A8qZvErKq+Xx
# DATA FFNdpGYMQA1Pi4iPqA1gx3ys3/sgCrOlWr6lGltCFIrVFdByNFaa2HPGOkPeIp5EKmSdcrycANJwOVmV09zNJDcjnXJfe1aKmruV
# DATA w0lqOlxwE7hAa21eBQ68EsuptwYFrh8J7AQELoUDbg8GiF2WasGW23ze+tRN6HCWis+FRpiatQtNZsrim5qhOK+cYwQxJkqP0z5I
# DATA w7XFS8+G+S8X4NNvQ2VILEfLV2YPo8UAce9d5Thzj28hBspclrv/qeCEIfblgTUKDDWUX09S5JM1BTzAC9+Ut2RYVXF89PMs431k
# DATA Hu/hEiyig4rklVBciUcptU7eKMFhq9AsoznpTSe96aQ3b0R6cydfs9MU6DKg+TanAFeZAVzXBMBJbzrpTSe96aQ3nfSmk9500ptO
# DATA etNJbzrpTSe96aQ3nfSmk9500ptOetNJbzrpTSe96aQ3nfSmk9500ptOetNJbzrpTSe96aQ3nxvpzUarOWwHV5XebI86o+4LJL1Z
# DATA WnzeSXyTUo/JLXoDoRnrcV0OTkXdsJdXbNAUHir+JWgX9Qt7w1HUXa1laAIGjbEftD6vdr2W7wW+59d7/KfRqnabHuHjaq9RbVU7
# DATA vaoftL2gV+0Ent+hL41iY7S73VYvkncU8xw0gzzP9L48z+0gz7Ioi1qG0Wq0o1Upy07P81udcbc7qfp1yl7n8x5ltt2oBvRDu1v1
# DATA /W61U221qn6zV7IWPxpEfknzsN8OR2GwTvOwua4oTcn9QOW4Y4kwNq2iFG182B0M+msUGf2u1wi6n3fb1SaVpNHz6lSmrucH9c+r
# DATA 1BaNJpXQ90rSimHUabbX5q3V7eR5o4Stau5ZllEvqkX6zUGzfQWlRu56WqlRerGl1Eh5GfR2UWosXIFSYxB1o6Gl1Bi2h51hrtTY
# DATA GQbD0FJq9FuDbuPGlRqxt726DdKQw7ViXIKNzUMaydiihCjlyC/NiJvdb3v4l6CGx3AjT0L7W2uJUX5lOLlj1D+w8rd2LsEpglDY
# DATA jvnXcTfPQTQ0PbQAeCEUqtr9csKKEv7KRSFLddKiOqF/G/JvYbWq2TKykZ3Wt9cqPApYpDLLnC9fLrUWsNZLOG6UarzQGDSeXG8F
# DATA UimB3Xw7p1NqGp7FliZDTgfS6UA6HUinA+l0IJ0OpNOBdDqQTgfS6UA6HUinA+l0IEchOvddvyp6irLpGOKPhGa05OMDfd79JFLx
# DATA TJZ73FNykbiAJyQpmOq72Oi357Mk42Aq2o+FRNRc1UpFrlycjJDIgjxZHaeXo/bePI4GkT6NiDNyiB/20R5FHcj85I07He5Oh+98
# DATA Orx8RMsdFHcHxbfzbj83B8gfxI+kC1XIP81OseQfyyFLW/jGHHm0SFPRZSZyqBPPPlw99YyjoDzyqrPTI6QiJzOzcBJdkj7bsFpK
# DATA 6JG7ON2cTBEatc95O+bsXZizeUcJmyI+bL4P4yVu+xH93cKZTU5xIfKHH8nHF4Ev29TBJUki39xMEqlqUwgi38QpzhGOdcMp5XyQ
# DATA 2CzjEXInU8F5cJzOhy4rTXlOQeA5iUdygjlZsApExq4JISgk440isqMJABFNWBI5eMwl0YooT8OdedUqeWvHKnlHc4KST9YV8mY4
# DATA Aa8Ac/Vydqkz8QVz5lqWcJhW1BshukxPo6Z4gYTnddCcI9eMP9QFCf3FcjIfic2uo2J0P7hkvfxoc71Ij1KWshwyMsltZBamNCf1
# DATA ZjSn9TDOsDAoqFuxIAGagVz8B4iGTSqaiUIZCAky1hGhz3OM98enGtw8Qxv59zvayEfJkjksfro8yutDs03PNft0Mh1h0whkGmgQ
# DATA mGN6hQ7BakZKxmhIUIOc2YAqbjJOljjxVvM+wYSAuRWYKUFw3dEk/Jkh6nhK9tl8KLxk/Xy0hXtWD6pSQzS/9ub6ktTQR2lyDBug
# DATA MtPs5igy0rG8SY6MJlwOwMJxf+YtZyiuHmFAEMyCqJBlmoB5H1TRvLj8DPvNxzv2GzZqxdxiSdYyI8M0WYJ9fAmmiomAh5TPyCLe
# DATA D1Ws4VCPLGBajmUoZVhmE/GGYi40Xpfr43apbF8VhoYcZrtJuJuE7zwJdzPul3zGvXEy/VxTtvE+FrOjRVRZeVfLvTeoQ5dbWO+/
# DATA RHHNtrqubKW0NofKhXDC38r0Zyv7IsVgBgl2DsnLTmcDnRN10vjeD1a2VepJ/iq7nPUYf+HSFPz7pKDsBfEJ1nphxrEhmSdN4HV8
# DATA IX+Ij06zu3lOeeteJDqnHYltPbOlSsy3ABzMBqotQO1f/+G/ahjBrxwHQmUnCNJbRJMJT12U0IQwen0P+DPzjgRlhQtWixiChY1m
# DATA LOPltK+bK/TS8eliPFVolgErzw2OYvlZkB+TkWHaDFIzi/PL4z2PIOlS1MgVqq00ygnnDBugXoEWmaFcuuIkTFc4dYsNyqJGBjiy
# DATA YtUrSKtlJeNQm0NtO6O2FXtzaydu7eQKiG0jOLxJ8l0WaBopHn0mc0dd80J8gYP32RPCbwMCOOfn2WstK0snghUZWw4L1wprGrLU
# DATA T5ffpfGXz37zFW9vML1I6F4/aoYzc8GsMMgBkbJkvF8Uurcl4+s1f/P6i9pQYGdWLu2SW/OwyW5+xeS3d53ZVRsv6PcPNP/vIlkU
# DATA TGLv2xdl2yRisp1fuaCa61a+G1uzreCrWTCTXam8yiUmH/EWD9MVMksiChZ27w05E6zyrLYn20G1/JKMP7FIVc3JdysQe0eSeErx
# DATA J8FWLKWVDwE2K/UPM7O/BJ3PgNsPJJhqmJpZcvhkHE+ifJyIwVa7wF6dlClvzUoH9eYoJ29memC1wgmIKxtXZOsbQd2SCeidVt5Q
# DATA SfWZ0UBzB2NItcYeKtVySvdje3CeDvNJD8IZuIPnVIAY5xTDdM4LvRw5hhQ5wpUn40gAfD5woWQgmuZxjRe2CHTUPCVmhxIaouls
# DATA OaehR/EHF8ml73C9vyro2RLh4jk6zyFsHa5/YA2ur85/IXpXUM765uyflTQXxLmgxfXlqgLXP9FtX0OgS6S1zv7FSoc+scDWH+ke
# DATA LbL15/Nfn/1Po9J19iXd+DW/63fn/4kVunDSwTv77dlXZ/9CRhNOnODWC4H/GdxbWzcgFZgmkHedYpxgezM4hpVaM9CT05DE7H00
# DATA Ms6E9fuEecNl6ULTbleUbugROvs47GOcktm6sGGzzYDsvB9hhrBNbOtTustkyEltFaB/PjLcttpWqVVuTmtL1L6N/hNvybbeat35
# DATA 04yaW99YNLDrlNgKRdhKiyuoBUIpjJPXuqC5rl1a66OQQCd+ply36pV6vc5egyqAhqia9xE5EIN6WMGCJ13jcI61YL3zfxH2D5FJ
# DATA kaPOjAgFmit6RI4AZwvKGloXmttmmFLsPM9KPOvCAjjdLOfer9u9a82sy3v1VyOYd4se/bod+k7+fGd3fiveXKyxUHQ7Rvc89aGb
# DATA 0MgqFJwlfjKl2W4XkybdYaYWzYZYNOsDmYfYSVyhgsaQ9KFOE1MRJjG0pGZD/dpRGE8QrxyE0CpibaFiseBtQ1PRU3JweoE5nmVz
# DATA FAkhUuohu6pl5SkzZ0Am76P8s0oTb0Ufk80hvEIX+Uw5nzbn+MYMK3w8h12yQtQ8lABsMmTJLIEFmTkrTiV6cErg7REiZfEwVCfZ
# DATA IwGGUYZ9iHE2xjpmiKjGQHRXUK54hA2Ig3E0DT3e+c4qXHP2RU5Ky0lpOSmtG5TSutAH7TTV2RE+394s4CqTgGuYAzjpLCed5aSz
# DATA nHSWk85y0llOOstJZznpLCed5aSznHSWk85y0llOOstJZznpLCed5aSznHSWk85y0llOOstJZznpLCed5aSznHTWcyOdFTSb9daV
# DATA pbOao86o8wJJZxVWnXcSzuKK5bz0uOJEmqnuF+go2n63WOGNXm9zjdcbveaqkFMvYEkqlZQlLtWpd3u9/jpxqYYkMohTpqBSL2tb
# DATA 2lINzicfmOsW1aSGvUanve75Vmun53v9Xru/7vluc5fnu1G/E/rlSpgGzYYXBO0qGXarx+YdTBt+q+oHvsfXqnKt6vuNqt/sVDsd
# DATA z+/6dtK8YbQkz9Uddoe9dTXIcmEly+/0vGbDJ4PHq736uFcvJWfqbiW53hUksLgLaQks6Y2WBFaj3e53gqtIYNWjXhRaElgBJdTJ
# DATA JbCCYX3YzCWwgm7bb/duXgKLZkJV+n2nSXsQkK8sxq0KnkY8nk7R4wNyRvdJYzgFPnWBdQKpDq2sS8RbTh6XQiaWD1i5OyzBfgPF
# DATA uwqK5w9or12eB66b8+koYZejhLI6iDjhmsW2drEQxYUAmSN69sRHAbn8CeMG16zYlWW41kZ8tKEWIwybRLtM8FhlB3Fja/rF3y+o
# DATA p+KL2igOxxULW082P2/89AWv2TCF2yzrZQx8Jzmubca7eVpfMuZ1NrmcXDi55Cw4nS+n8+V0vpzOl9P5cjpfTufL6Xw5nS+n8+V0
# DATA vpzO1yum8wVbUCfko+Ghrfq1wJIpVwRKd1dsPVmmgwgGwlZ1GI8YZKqOea9VB+BZjCFW8E6aJsjj2wp5oXsR5KExOj2SMdm89m4J
# DATA TFtzAoawFUwuKqL+hW2N3A77ojlmEqHvNFR89hrjGoHn3rv50X/C0afZmrFg//AJY/THeW6w1XIUz6g6lKoZ04gq3odjK/m3MPhQ
# DATA d0VItYJzjNNQzlBxq+OtfexRpvklv8jKnyLUpaEGJ6E+TAw+9U5wZlGhT/qNM0hmzbWPUztV/SP98t1tuIPbkNonL9fdvGT7jwuZ
# DATA ETIqkwdN0qjehNOAyIeg/sMnBsx/9ppJvIa80VvNhddprIIKG12j3p4fg7wjN+ra4LNH5fKq4hpj29pfuJzrGm+3ZGgyh9dTQoyX
# DATA pc72BEMPFumEpnx/+7fyFZsB6ev+X/2VfKdHqU4/e+0dlnh4bf/xBuStQDcNhdniASP2PWlUR3Hv2BSuxKbgWBRebhaFy7LbP1N2
# DATA BROAlRIJWZ/F5L4IYW73PtQ03FxSPsi6BLVlvLkgb+uz+znzgOQSD2178AH3W97mhUWhjU8VqkPAgtX38qfuIKeah5CPxm4kuDdK
# DATA TIoKgXr1dnL7545s4gU4XM3/vWblhCIpxnXrJpS5RtaqJlyWJevTNFbQLZ6xViNhN4AZw5JleECYuSwDAj4Bkdl0KRwOpxynrhgC
# DATA fTFGZTxsKPCSmTDaW5we4DgIGdEnowWLK6URh9FZgUsJbjHQ93hhkPnGZ9EjjvEqZo0LdYxejnPyJgUH7hy42wnclZhyHGeW48y6
# DATA BKrbCB1vikvrPSFsIsNWc3kVRGAzz5V9bpux8TZI7lVkQVeuLvobeieGZhzXt4E1XSJluMzBsgLBOlXkZMIRbRZAwFoxe7e/Qojp
# DATA EGOafDpQFxSilm8V+cNhcXXbj/1KUGn8hJyiztEGSnkVVKN3vcef2GSLEsTmFjO25g+tKAAHLNlwkni8lWSL8HBTgDd0D0t3rggF
# DATA bySTNzGs3HReXB55THmEXkphpHUUZ0tDcDaXXlNRFGb/PjwOH8gQq9jMoLCiw6DoJqoemO/tZFbkQhPWrBAiLXZITvFjkcME6ZlI
# DATA JE1OVSDUdHcwXAkBFz19gtNd7DqZc8oK/9U801zwiISRl4PFUqkwTeIpLvJGIxBWgSSO1S7A3ZXprJQMIZ+K2DA5n1pIaxVDp5hb
# DATA 6hV+EzpUcz5jORfTzr8cCDV3Mw6iOoi6E0S1sYgDqA6gbgWez5rs9cNCJ5nB0S3iaS7K9ECWSZkAtWKpAErpvHc0DSIIFnF8h6uL
# DATA fkdXGSbsq8HLyWyh4RHlC1vOZqeGD3JHBlfOrsmNKEGRFYDQUQABdVbq9xHzW2LwWBOtUyeO1yBV2aMAA+NPSh1IIRn9Yw6uzBWm
# DATA noDkfMTpqNzJnhszLG3WKjIbH1j0Rz4XcaV1hxkS7adWICN2DsA7YmCU++JtCBM9UseSN99l8diKjKP5uiXlKIuPuOxv86ct2LWo
# DATA DS47CWzAotTMN8HGQhtjd7V01isIsOvauKQA++MnmxXYpWJFgR2TuEhrpKug/alWYv8EW0ap5Okyk+1ebIEz5k5VRLqYA0GZU69A
# DATA x9iEEWIDhddfEtBVjKnxoOa9HTPB6pKJdr1pnPHsUfa6YLsSq4jyJhC5xr2VV4ZFiQESRPS6VOmzPbW0fcmCLlnB//r3f9xcwwVr
# DATA lIpmStc0EuJfxFXjQbwwkvf8S66+xNy3BKqFSzWZ61P3C7K2lHl8cXh1EQs+vz/iQ+E0N5j246MldB9V6LeihzuRihL1x5DAPlP4
# DATA xkP+TSbs11GjV7TVababrX4YTsUUQGWdV51YC6Y4YLCVfb7Cague6km0gCSW7G4yT3ss44HRi4U+TiEtK2pdMzADokMQ+qPs0OhJ
# DATA TaE2KJgO8uzN7z9cyvhE64xzT6X4fBktI11/72MGh0kbTaBzJuaTMOZgDl9Qx80jCEC/LR2S1yTEcLLcUDlhVP0IRwu4PqkCZwgh
# DATA cUILeQoyvRFUFMlVotGuxfTM0H7Jinxvi+0pJyF1WF6h9BZpeEx+84TKoCvzY3WUYKwIskMxy5QwTDTMFCigUW62YOE4pAVcIvMT
# DATA 6sgzMzKoUXVKo0bGc8kYFI/WsmouLreIFZ17RPNfzcIN7PdM6/WTXev1E1bgs5arcL4x791qOSyNjrAfXA6IUEEy5TLgbXL2ekN5
# DATA nnGsIkeG0WjENWyPA2E/Y/JqmqFxeEfuUeaM0VRQX4zB9qeym7VUoUWQIHsWbZBgrkj1EK7Vuwv1xI6DLWrXHw1Eg3EC/qwQ8VJq
# DATA Sd0Qr8TCmy2jRy0R2Qp6/3j2zfl/PPvq7H+e/fn8N9C9O/85JPHov9+c/fb81yKN97uzL8+/OPsaf8/+fPb1+W9WFfXsdFgr7+es
# DATA xodnvzn/FZ46+wNdZL09kd6jv3/y6Javzv+envvL+S8gp4cc9NPopGqk9/5w/kv6+xv8zIp7f3LSei9CtEYszdablynnwxi9dCbb
# DATA gqHY8EMTmxHme8AxQgxDMP0wUpD1Dfz+UG8nSaNBPFeYK1tiPOLePk2YrH+rkt5bki+rAzkxPTtKg9q5bR291Ta5OSk9MZ18JfFj
# DATA MSWhPCnfjJHIWnOMTm5ELZt3VM/VoQuqCpkw4m3TaLZ0eno7tNm1S+oJrOexnIceRJklbtYnAKFHN8HzPIx9kg9LZK7JiRL10Qrn
# DATA zLMm0r986ACNFk+nOKMDMSFqbCNGfCn72yIDXO5Uz0pi7+JCOI095+ef0s9rSb0rufdXZAHmVlz7DXj2nRz7Zfz67bh1MclyDVjS
# DATA es+y69yEkl65qHpRREKqIdNNljxiZrtE5H/FJ1ZEFEsWZ2WNVZgsjqNFMudnoowPtCcElxbjZJjtIpP3MepQlrHKOaLqRYSAN+5S
# DATA 8acxNpgkhMqwZ0scfW4u9M4wW6YQBguZYJQqmeP5FR22TyP0Hy7RKbeM8OCIEiACK6xUp40hCyci9zVAsFrrmTk1PKeG59TwblAN
# DATA bxfvsdNcZVewe6u4/Sqw/TpQu1PFc6p4ThXPqeI5VTyniudU8ZwqnlPFc6p4ThXPqeI5VTyniudU8ZwqnlPFc6p4ThXPqeI5VTyn
# DATA iudU8ZwqnlPFc6p4ThXPqeI9N6p4rXbQb3Suqoo3GvWi4Qukildeed5JGK+g+tboWapxjXrDqL75nU5RN2406PZU3VAGY/KsJolG
# DATA nkSzWc/bJhC1PTk8FfQK6XWawaAxWGmooOV7QRCMg0792G82P6+2vZ5f9RstrxfQn3q1iy/VXrCm5Val+VoBpdaqj5vtzzsdr+NX
# DATA m2QHfvMC1TmT2IpMXNBZWwFdS7mPMm8ZZ6OVV0Cj8N5vNQdBu1FfyXKjXff8lv95lcraJGupdvxpq0l5/7wa9PSVKxfAD64gdMe9
# DATA QgvdSQezhO46zUaj2dxB6G44aheF7sJhb9DMhe467Vav3TJCd8POoN63hO46fsNvdm5B6A5dqrodb3jsXqxby/pw34toFIjDiiRc
# DATA WsxbkYpr8IJZvlxWTFrhlpUgla6hlUBkKd5vp7UuAn8pp+px7K3OwEk9o5bA1hbdhFVXM2lgeVFCTqUt0nXrtwqUFe1WZdbW1oxx
# DATA fHr1q75NDW4HK7gpKOKk3Zy0m5N2c9JuTtrNSbs5aTcn7eak3Zy0m5N2c9Jur5i0my3mJsXmA1t3RUhtiFNur+1/R77xkiPLcinJ
# DATA s2QRTuR+9KjXPwgX4xrPJPf44v7rVAM4jkrvUUG0OThmlnO+fa/wjjvyjX7MeBRZJO9iO96eb6fyqRwmsxIpv7OUDD+7cuRMK4jJ
# DATA FNAc6XCHqN0h6nWHqEvHfNxxanec+rLHqbcQ397UMWvpBYyDwdcuq6zmmPUzJPK4DdWFoTqerSwDX729o31Faau73YwDGDkBvHoq
# DATA H5vU91yzoKjFMI2ZgK6lZBs49i+LTthiwWtRNX8z8a34U1AxG7eGZsChaqn/C7Krnzf5NRdMhv32ugx3rQwHu+eXnSpU2jgfnE26
# DATA ckEm1UM5b6/6XtCBWMmhb+Wwa2ewmL2Neg9vqR4VGdKgF1fu4S1GeezGWMALkxN9IPm9EVg2MYbwMfyMHR36XkawZF7hmCb10gmi
# DATA /pNTD0yaMLIYenkCiiRaL+pcYnV8bpy6oUpxSElQgoA5Y53gIAHoUSnp4+CsP8GWHGULrLvzlIopmKaMiC0SAJwGZwZGXkYd4iSZ
# DATA J2s3hzYZACAbRr8smUZ6IHqfZi/HmCGNWQCD+/cAu4NVgZDtfKy5WKDh5TlY7ERiHZLdjmQdbn3JcetlRWGfOT0QL5hbC8GroG9S
# DATA oARk1Z+MSbeV/kGfj5ECimzVUH3mrEIvCAPHTcimrjAgXbdy6ho2qfXiqbsxIZbsD1VtqykwifSbKcqq3DqztucM0rynR0+ElpmI
# DATA U2n9VMZiEeZZw9MCpUvoYaPEcqrwGQyMPmSRAkpITCypCFCUdPK7fIMBJWUKbs7zx0z2KlmOqIp1jt8zE7WY54CUVeEzWsRphZnZ
# DATA OTealb2A0DTjvS0fwIAUSREKwBGMLdn+CAtz23P9AKIrKte8TSka6oy/oymuhjS7RW6oCFx7FZ7yVbxTbJYVVieMGIvkKAKLVc2z
# DATA QHXCzKJTj4UKlOrLpuzqF67m+BUisLHHJIc0HdJchzQLfspFTF3E9CKA+uyJKSUHmWJWTJNkyix13CFyesrJRLrKWpLEmrLzigQr
# DATA KuKMwDuHboT1aVYF48iKJ6t3ql/xMuLlVMDeZZSg2B2lT6rlRk4TI9+cZTcRAg4n2MAgBNlOFGwXUTBBXDa02nSniXOzuov+svl+
# DATA zdLJtao+b75b03gW4cfzLyOW198ldVz8A7+9WcpFN4ZIufxgFtFgMufQYhVHFjUyxPqG3/KO7JWMoFmnCyqM+GmkFMhoCoKtcpPT
# DATA CuF27P3tk12M8HUBf4mUsYckw5qHnOrIeIQA2DoJs7FwqWqETpcmk+w6dHBupf4+OUm4/obkp+bF2mvUi7XX7Fq194AXalBsHmtV
# DATA JYGxFILOC6ajFGpMuUviwpMI8kXYrOupQ7hCVHoNtVXog5evsNbmCrM6tNTZ92hMpdy9m/JUdi4TmLzegpLVNTotq94WgFK8TMbA
# DATA KZ4tF3A5IC2dFCdW7DFYrIcsj2ZXSgXPTMKOsaNx8hzUXfsSdfcWTCAVWol8fbBQfSWzawT1UvVVeCrNEPVImiKjeaowpUKxT3oj
# DATA 9qMP0/Dk/2fvbZvcOK58T7/Wpyjb4ehuEwBReAappi5FUQ8zksxLUtbetbSKAlBolAigIBTQzbasCMmauTMTdlxH7E7ERty4dyc2
# DATA diP2zb7QyKNrWrLkF/sF0F9hPsme/zmZWVl4avQjm2TKJgkUqrLyOU+ezPz/sJVXLw2w3my6NHCWPLP78BNm2Tur8ysdDRTCL34U
# DATA aOtaZ9LrzKkQbgTQfUIv3Cebw5jpZOE+oobXV2inDqsOD+IOk/y8HtaBvfsiFMxMK1wxyydmVSahgZ5ynTV50aLPI9vswezENa20
# DATA OuPSgVEyzjgGsgaazsMHuKq8LkPPb1AN6+i8CrxyjfcMUUXFtkB2IdB0STlixHZjjDzXtdjbm0aK78XcWOW9YbORt5xfVYTX8+KQ
# DATA SDFe3WgCiVmb4/V/z54c/Xb2/ewbMLaeeLN/m309ezL7H7NvGL31zSKw67/TT/86+wGMraN/xC2eILlmf519Rz99e/TF0e9yCIfC
# DATA pLC+p9/+7B39A37K0x1P6Pff8puezL6nN39z9DnjwYDsUgSw39LXP1OA9JNjdj0LLpUU6ocuc2DzgKQPSSL4QKlJalzgeNqesPq9
# DATA dCiUYeFE4Iv7mP5FA3FBSruFC7WL0+fgAEChhJ8Ch5E3ovJ2z7bSyI+D/lqM112sjHeCQxNTx/GyfS2qg7hskNeSUrk4kpeqhemS
# DATA 0QNVLfsRxXN8OH+/1EZ981uZSnqeMC+4DFVMRAtfduaHOl4O6LVZ0Z070+tBmIIOUhbEGJBU3WUZKgeXnJegt8FeIJERZqiCOUUM
# DATA z88hvha8N6OOnh1T7ybTa3FOqZQukL2Or4yr7ZnFVva00F7Hp8KhvZw5cP7mgKZ9nc4KeCFWWy7LArgIA2Cj8f+Ew//ljP5SMRdy
# DATA wYJ+XbFGdREcsIXkA2qKtaGEOe/rU5bjGgjVK07CfDrfmqitEbwFgkVComBs3qSD4pTLghOKU7kONiKDPWRfL/xB2ICTwPUWjoN+
# DATA TllyNKBFnSmKL+xwMcJYG1MN4TXkTop54ghrU8DsGIF5QIGKywPOKWrjcM1EwzxlMYPYPbIuJtEw1I4qXj5D6FiGhtmSE5uFXix2
# DATA iAFBOUqYo4Q5StjFUcI2HHI2mgNtajpf7jTgNLOA85gEOFKYI4U5UpgjhTlSmCOFOVKYI4U5UpgjhTlSmCOFOVKYI4U5UpgjhTlS
# DATA mCOFOVKYI4U5UpgjhTlSmCOFOVKYI4U5UpgjhV0ZUlilVe7wz6cihdW71W7rGSKFLSw9b4QKs/PFr3plv9Gr1ppztKka9Y6NcBlt
# DATA qtyQHOIykjKosCKlkLJ8P6PUM192Jd8uvFom/807M6FXm/4Fht6spYFXmpnAJVVp4H65ZkPAMoE3u41WqzsfeK3aPPfQM6C3irDY
# DATA BFLm11LQW7WRCSCsBkGjvNAs6HHP9xv7lWq/1PD8+jEEstV1on4KABk3Ng0gk3abAZBVg2ZtAwBZ5goAZNVOu1tMAWS1djVsFA2A
# DATA rN1tlzqhBSCrVtrN5oUDyHQDXQufKvhVTSHL3G9GR71AUN2ENpYNQvPG0n5c59SCI9N6tIVFmSXPbLosUKgpC6RkOx5KhSVrwj4b
# DATA RJk3ZzwKYhngOZ6/GG+SXyU7ASbVEo9kyXgkJVPml1mWLPRVF15QuqnnWtR7+6ldMhf9Bttzy7hozWYzS0PDKvNqSlmm3HJzZbHG
# DATA 2sneOOd7MO5DhyFzGDKHIXMYMochcxgyhyFzGDKHIXMYMochcxiyFwxDhrpAoXT6YS7kZaLObjHHTnf+NCKzO0x2f/VhDg7V/XCX
# DATA LdgcOtp7+GkXVfKmqdB8ugzW0Xh759Oouy0P7Xyqg6YWChMkGLbDwpAs1J28etVNO/ibrOqsD25sS/R2bqIr+GDrYXqMrSM4sc+s
# DATA OQ72Eer3Syni2Mea9yL99BQllZU8aGI83la9FfSJJf2UgGHn2u5I7d5Pfg7D7ialD4G/TL/tfMpP745u8pkMihP9+GO+RvFYmppM
# DATA gk3W3zQZflNqHSb03OjTGkZ5/rrSd6a8V0g4ffLHKD97D3FIKnv+ckzRZ4IH5UcUS/aJLX/zs9WvY9JbO4z629uU1DzSvHOdTVtA
# DATA 3lSWUEwoyaZeUEPi1BfYjbvzaVphrMsSd/s+yjibi5fWIBVL5KrkkBoLdj5NMwxFh+KMKBujlxU5jyXdkM7o2jV9c2E0JdPkUxXz
# DATA G3InTtnRfTmOCE2s38epu3///J/VmUZg86Jr/g51MRSJheDz/s6asHE80g77Po5L8vLHYuifpXXhM1VHeDKp2+RiVVYP3MzU/ptS
# DATA z3Yxg9VVz7ohV6oWsy1qPB2KlLAQ+rg6cCujC6+sM3DTNq+eGuMM6XFPcfna3YVV89McmOtn1jWJ+1BZTduDShSiopNk5oBLosVn
# DATA UKI+zYdMn6proHlMxoqdTKQp2INoSNPFZYFiJY0eCucyyTFjnM7EKXUmnL7E868vcVKSzFXQneCVlYy/fj1O5h0cggeRA+Kr+uB0
# DATA sIdXTeJBPKaZ2VqmzFUUrXh2jnBfBGlmUWPjvFEzy0RMTsma8TJLRFKleYXtll/U0sCC2TRyYvQydQsEPKWepCIfttD7I7LKcuJ6
# DATA Ei17RN5Y3rKaF48wiwRcT1gPvel4wlJfkXrviEb+oegnxErqw4jYrxH6OE559Dk6op9pOM6EcibUhibUXP/qRLucaJc1/K40vq6C
# DATA mNer0whMraxslZHyekN0oeymhJFnFMZoaAe9ODNCCUJAD2AF7zZEbFB0rKkTyFxYwcfCR9Qcg37UheINRLfhfBAJqWEYdjRm7KT8
# DATA FBNRBXxQctqQVs8tUdJy8JRN4CmDWIqO9e7V53VAlDG70UQCXz6vvhu7fYSbfYc/rb5TmzuKL8SfnwV0ip17J1TJb8BwXK2Tn5ZF
# DATA hmXBXj0tjs+zonRkw/g1jqd7vbQxfMywd5bw0Lik6ZCMR9aiSjdMoz3vxxFrW7XZPPT0CXpYjVMWmxuxfC+MTYrDXjg5D8rAGfKv
# DATA erL8ey1MHnnsbLfQAtDGVXAnk16WjBNXeMI8Q9t0OAj6jyivtHwgh4fbpn1guhnV6IVDLgMWb8MpCK8zHWtxXRqkzodpkTbDk8IZ
# DATA SuvzLW3Vkm+v0hgv+/6YqTONTO1TthXVuTBcKWSI1aMhWBaSlyxNJ4sJiaJ3hcmk4P0tAzHCdm8YfTINjYIiVVKa0IGVMOlh2tEL
# DATA uCYiXyeq4p5Dbqbd1Enz8pg6qHs9ycn3qe6wCqKWajYYUpNJlEauQmyhKtSoQcKThdt+BCnIOVNW5V7AsosK+dcP1SSTs11pyBlR
# DATA 7252GH5aLbh2shb8atBnO0JNFUKbRQPjgDMkmY4wAaMEBuPWoZobtEVnUXY6FzxeqUHushz5WLHdKNe6YQgRRUy1yKIIk1HYjpgI
# DATA K+qX40PWMzST8GF4cB45aI99J62AxfVZmA6lCraCyjU2FzUFl6ZdA+7a0NkrUo+ZhrUDUHkoow7IwIapjh0UXo8sQtQvZBmrgLLw
# DATA IVVq6EDuY6uY2mNzZaEqz5FrIw3C+TWcX2NDv0a2pjm3hnNrnHJNaKUL5MI0ylWVzdBfYYpTNTfejafOyljn3WAm40qOPW/05mUO
# DATA 7P5WJxf1NTPp5V0N9shpruhZL+dSej4SO0PoW9ztimkQdMQuyDgkeFcL/cw2kul1ttX2lB3lF9EtfMgb+vEKiZR62vSM+ruZ55fl
# DATA +CaGgTEZ92S88Jk7XBwEj+WOopyTC0d8NG+174Q3yXBKrDLdOKrqaRNV/d1EtXRsVP3GxlGVbT+ILH86Lm769jR25oqJX2VZ9Hwr
# DATA eqU1sVOrgsafJecCePoH3t513qc4IBNbbmTzYzy49bJIK6RZiGMhdh1ML2Xq3IgG94kcx70uQaQV2fhmrPZhLq1w4IhJRJPBjmVq
# DATA ZxT+/xPZpm09QaWJeRejpAHpyJThIKDhHbCdET1KBhpmYIoKlM5iNZBS0QnVZEsoqWbvr4W0xJAc9/MMs+QdW/SWDniYsdBE4UXJ
# DATA eZ3o17+OMKSwe2U4TSDInxyS7RsPktSLasesF/ZHxywcz5Vqunhs+1XTZWDJf9mzRY/fw4e0xE8VmGzlkkYZTqzqIzYsl9iLYZVb
# DATA rMPpmGxiMuls2uF/Y3jhN6ANZhmER7/H34u0w/86+4p5hN/Nfpj90Tv6u6MvZ9/Pvj36z/TkD/RJcQuZcQhioQTOIXsMRPwKGMWj
# DATA z+mGr4/+iR76Frf9MPs3Ckc/+cfZD8AlPmEMIgXpmIfPwgzDVK90YsEVHsQT5Cg9k1P+Su5wNBKDhZMM3VkiTBbRPSpFoRHAsDIE
# DATA D+pJtdEzisI2zcbXwQ3v620MNAAwWs2hDa3JhC6wy4YbLpTKxaENVR3Rt4GzoYk7/MvC/di+YnW4D+Ku2tNy7mhDjkAGbBglXNkd
# DATA 1nCzYjt3rOHdx6M+eplAO0MGcWfaD0Bejyes2VPw3kffz31Xus+LF7+wMZ6eNfufKA7TAfeUiWyDggslngR6LSsYCjpmAWh4fBVc
# DATA bbXMt6ynhTM8Pg0OZ+hG+jOM9JpbeJoB/sXwFF7a4H7+Y/tGQ/sJR/bLGdilWs7lgcUsfFot5yLghHOpxAoASECK8xe1rcTqc47z
# DATA CQrEpamgcqCt6U3UCYqHN1/LtmIt0Q0rache0fl825BIaLysaeySSdzmFUcejzUqjvlxXEs6NNceJib64XQce8GA8W885IdkNkTt
# DATA CEvjGZsgYwGEj3GwGIF3Qnij1I5qtVZI1gMV5zthkCBCbNu1J3DFiJHIXh2h1Mnauirq1vRQ6pejFTpaoaMVXhStcMOhZqOpzaaW
# DATA 8WXa+Kcx8c/DwnesQscqdKxCxyp0rELHKnSsQscqdKxCxyp0rELHKnSsQscqdKxCxyp0rELHKnSsQscqdKxCxyp0rELHKnSsQscq
# DATA dKxCxyq8MqzCql+pVNunZBWGna4f1p8hVuHcwvOJSYVV3yv7xf18s/mJX8+X6169Sn/3ytXSJ5WmV/JqJa9c3282M7nU9lvldnce
# DATA Y0dh1ZZi7CoLZEM56ScAv2YW4Fct+3MEv0ojLWs5tpYS/MJGGLQXwYkWH7BRzQRfKjezwTfLK0M3ycyEXilW14RePVXodok0fK9S
# DATA qe9XmgPqWvOV5n6luXFO+4swwrrvVf16r1atzoXSrrZbrfZSFOXJsYPSbjR2UJqghR2sdaqNeudY7GDQbXVrGexgh/7ulCzsYKdW
# DATA rVcNdrDVbldaFQs7WKpWGuULxw6abWoQ/t/baL6+htsn9q23YBdpc3zubWagVFOvN0LqbqIgJ/FbCjCsqpW40gKtDwuLCy+Yc7vb
# DATA RqMukOy8m8w9z4cd4NXkjx0mW6cb51BVm07IFDFys0HdCuYNFQsbmI2svblAj+hq2au4zNsriynZpJXg++S/1B97xr2eODiXrbn5
# DATA PFljtqxNMtsTDjjogIMOOOiAgw446ICDDjjogIMOOOiAgw446ICDLxhw0Oa7SbLFiyGkND4qjujv/LxRvFYq5mhmqX464CLckSmb
# DATA xnzdlUMyfNANjewa/wouXXuAgEPv//vfvWYR3zphOCp8QP8NQVujcG/tFl/5YOt91lLnc3S8UINA6EcJosBTHoqwhGUO3yAuXusQ
# DATA 9zIdL2glCHHHPIVP/K637KNskjovTCbwI4c3vH//7f+LyCykfbtcKl6Tqyzuia4BQWqUmUOIubPdx53tdme6n/cz3SclhV2Fs95z
# DATA Lrb1mLC30TTMEwXvHVR7W9tlKRzsqZ4Of3aORl4EBWz+MPt5M8AWJQFOSwDL+mv1Wf23mdolFUFe0w2Nrs1rcD0GXiemH5IDPqN9
# DATA D05IVC2WAuoF0bjgPYgm7H7Sgu9SAUW4fDqS48mqcDPH94NUymgE0ca4y2eRU9GcOYWbhXJ+FMJUDozcDmyiy1e6eUqnYK0W5Iwh
# DATA ZwzNG0MLPaoTvXGiN8eZUVdDDOee1FcmWnRig7/4OG4ZRZz7RruBmmG0N1TkL6WhpvCRYxoW2hC36OJmUZJIAuBX4R7VeBzekM/y
# DATA HaJDAzdk39ZuWaKZsjH46yFUZ+AfS5VsbB4M+y5EtcPhvjbDfVFSoE+ikj7hVrMa9sVuR5GF5o+r7+XtudyzPORPzwK8y8qLE3JX
# DATA HqzhJ+lcFeLKHbQKKl2xrQS48vAgFrGmeArBmAByLAJZGaClaIlE1PCAvVAiyyTmIY1r+/Ai/xryLONBVr1IVIrI9ovT8S6AIAzV
# DATA jkA06rtsKOszp9Jo1OxgubDzogC0WXgTmyRNoMkxLeWAsQELypwx9IAlCH02/tWpS+7+xiV3Xw6Yi5Wui+5t2CLoCANmA1Bx7Cn1
# DATA 74RJX+GI1XEUSyiLDkPxsaSPqH1TEcgk9bbmM8JjqPZFcW/aDycKLDBWcUlG8eTsRZZJ2eWVWdqbnLDMfrGOVqb6JSmzX0CACPnY
# DATA iilCNiCKpYn0OooWNNsTRhblLnXiuBh3yRoxPK1ueCCaU3pwm4gkPO6UxR0u6QOmvzFzxTQ6Lv3WNDk8e2ll0/QMFNe7GxfXuwHA
# DATA 7byYQX19yqNKeqKlbxoD9Xp78Ic/Cg/F2m8FUNDyevFAGhYmB0MOjTXqhh4V1Bi0MKBywKtiB3w3eiz4OIYmpIU5L/x29kLLpuzS
# DATA Ci0dhU9YZg9Xl5kez1WvKMqBuJaWl/gjsA8fwwA1oURYgX1xxLA8cluNE+yN825z+XYZ30WdEETIMO6J5YljU95oyofnWDxhCLTL
# DATA OfR7adyvfomUNi2Rd0OlXIfhY6J+UoRLOR8U6gFGmpNYGyLUF3t8vAst4FAECQUMqFoN9288s0YAMLt5KIsSbaSgdEX/7hzazGJC
# DATA TlVMl0uYOxPG5EXws1lBOEebc7TNO9rsKuV8bM7HdsrFxpU+uQsSnJYpucz0MAKicsPGNC62pwg1uCDyXMaTpfeewN7nTdZYfmrw
# DATA vhmeCavfjwGdpaGY7sq6lFLjjkOd1TbksB1ob5kBd/G8QO3a224PjgXcSQAp4E59twB3S7FxvlzW4LjixpA72c0DdyE+CGNMKMhQ
# DATA Kea8mnMgqgdS76EOYcFnVy8y9gvb2r0DLGTy/qJ6cbWXz/f5kYfhY/REHesp+mXNYxV+7E26+9B+plJc4yZciajTpil205KlNnl2
# DATA IXW26+6gR6F4H5PlOQwPC7bks9J1lk4ADqGD2PO5pQVjBYvTG9ZGNE1SpjtWnamzoDhhesUDNwVt3PHi0OC+RTz2yt2v1bX5xWrb
# DATA mceASyqwcqnI9c5q4dRHTTX8Uu3JbWdrKvSmlQw7haJV2HNk4T+Wrm9IcezLVJFVs0fTMUDvsrAdJ6yfaglkbwCRe06M5xQhR71I
# DATA 2B4H3YmFkHtHX8sf/f3sh6Mvjn4LiNzsj4vouH9Zin+jL9/QU18efX70BS579M83dPFr/vsrgOPoyrezr47+wSDhnsy+UQrpUPga
# DATA QTuVhmyHibvypj5b5oFn6oz3N8F+4N3tRHIWS0Tv1b4Snv12x1E47FAHwt8O4nG/Y6x/eL6nI/GdwpUgrrP+IdN1Y7i0hSLKToN0
# DATA gUL1PHgqfEwNrbMWIfcqBDRYa8Ljv4Un4Thy6YzAdAqXzZFbXjQXB5PrUXSYXJDCqbm+6uvHweTuBCIJfhFAOd58RbYj/Utjgriu
# DATA MJqjwTig3GZFd+5AOcmzgM2cITo3mVeZ6ZQ2bNRkaiAdFFkuuqLwAh8Nb+h32dremwbUKCYh9W2vRcmjHKwfevrOvfe8ZBQqUgaO
# DATA v1PalCrMlG0guBYnG9DmltfR1SbO0jZ4VbBzyxPj0HPOergg60Fj6U5tNLwQLsTLMxguyF7YyFw4obVwecaCVNJlmWEMhavZ0C6C
# DATA YmdlA0BzWCTuhCNwqMiUMQO1ySGeza/IlnY8GEzRXWMB7y3MINrssGBJkYTypR3aI/44ZAeFeP+QYYnabE8jPRUZX+9GYz5FmyQb
# DATA E+4A0kqUb1bDxChD9skiHIufQ/3apblyxAcceEfQO/HHNKJ5nLw2ZWDcnRS8+zreckBBwcLmncALdoucFdAIMqNpwSQz5Ad0cSAd
# DATA 3KNMjtriPea0D8Vdw3s5wyFzdHBCHq0LIDJVJShXHfPOMe8c8+4CmXcbjl6nOti1ziy/9JnGeXhUTzvPcAA8B8BzADwHwHMAPAfA
# DATA cwA8B8BzADwHwHMAPAfAcwA8B8BzADwHwHMAPAfAcwA8B8BzADwHwHMAPAfAcwA8B8BzADwHwLsyALySX+6US6cH4JWfKQDeshXo
# DATA jSh4Fi+ulOLo5DRamu/1OYXSaiOTXZVqs14N58hqpRIVQGUNWc16dfPUr26UWqVa+fSvLtVO/epyo96qdE7/6nL51K+ulZrlSv30
# DATA r64Un1pZV+pPrayrladW1jX/qZV1pl03G5eZ4Zl2fbJXnzXDM+36ZK8+a4Zn2vXJXn3mxlV8amWdadeXW9aZdn25ZZ1p15db1na7
# DATA LlVrl5nhdrs+4avPmuF2uz7hq8+a4Xa7PuGrz9y4ik+trO12fcllbbfrSy5ru11fclnb7brsVy7VVGie+tVnzXC7XZ/w1WfNcLtd
# DATA n/DVZ25cxadW1na7vuSyttv1JZe13a4vpaxt10Op6JXrpV61VtyvV9+kr1mnQ71Vq1baSx+rVOr8WLm2+FgFjo76ScwxNQGx4PJ+
# DATA LROk3yiXS4sxqRarXqla7ZWKg3LVK/ZKxbncaFXDaqu+FMneOBVNvZzS1MWfY9HUG8UgrNayNHW/WfZL1QxNfY6vDpp6K2y2uylN
# DATA vVqq1SotQ1MPmq1uUExp6hW/2i4VL5ymzs7gfIs36RtPpyy2ayx66m1tiMPafmYeiG6W4pYtu+mNGnXeoIntmcxEX9ztWIOfVV7D
# DATA B8E225ZRs7ZlrAS6W6GuZ61LcSmnZdUsu+gawccSekEnPrjRpB/xp+ipUvysQK8awAW2Ygm2tBDc+jxMA/TUVlO9f02WrcyvoyW7
# DATA D9Rar65hZhlA7QVNPd25uRMF2eXt4mrYul1Sa9zhy+oaO7nZr+6g6g6q7qDqDqruoOoOqu6g6g6q7qDqDqruoOoOqv6CQdVTi1Fp
# DATA N2zvGPuOUu3dF+2PVPjjphCruMtmW7l/yLhyERXJD+JOuCvoCroo22zRqNNrIjKRhw2yW6pWa1W+ilmeyKYlu5qNzlNjhThXv6FR
# DATA akA6IgYXxATCbLsNCTwaKNhI+ktNXhBPOgiZCxNfUM25bRQSGqrD7WKuVtmBcYSDKtvXf/WB+u/G7k9/jH/HHMyH1/dyVK4Wp53L
# DATA 1luE00NVYPfT/WAY9fvBjVJu1J/StD+5Uc5BMu5G9bNfcVR4Gmvi8qHG0z+Y7u2FiYyLLEDm3b/9zg2DjW+HUX8bb7g2nz0/L/gN
# DATA psm/Eb0q0PpXWf4n1eGdC0UCEAEcmuQjCM2PH0UClfcLJR0kOmfFEsGoIIIX0NQToUN+oaoz0MSbQJ5vQuayrkGiJATJFgWk50xI
# DATA NWTp6ivrzCnO4Ki7wpL91Ew0IJE2J09LT6eVfOcmRhY4ruY0ciD2oRIAJRdb8oZjLAPBT3JZgQ6nU+d06k6iUzcn5uIU65xi3RLN
# DATA n9Usi6uiZOeNxminrKGVjZORsrudlXTbm0IaF8JMq7TbFNhiCN5s1I5U0JjfsRqrFqtiGu28JF0WrbUgR2fu65Vu3cPQRF2Ljrh4
# DATA w7Xc1C9l3FaKaSn5CjZwzIR6YACBusEyTp5V9CcsUC/BJdDy9WTM11PdmxCLhdaUUpsDYsuznmScJ5StKM4htPEpKRGMa80h5CN/
# DATA cZejEz4GRE1kvdBTmYdppFql1Mfpfk3ZRSy3lyrdqqFRp/+BMaQ8bUhBsQ54H1EqpvmwUE9UDkWsY1HwfomRc+GRdm8K3WKtP6bM
# DATA lYLHk4bMQCt4YAGgiqc2l6EKpxYFGZdQ6JOeG30sY1YiRJhBxfQqc5YgWZcjt1UXLzmienVuLCY3JvFIsQ24rsRjVpOD+lkyHWGE
# DATA xpZj6DlTXWuHHav/nwSPBK4Aq5DtGUy+RoeqUPXgEhwEh6lFJQOQxB6+au9hyI5MHTcGuwaWKcYgYnvI4boVTdYlm9+Pt30cU6a1
# DATA MBgGXOdo3qAT/jY8KJ5l22tVQKZBZfUChYbKol0UJSxsjbjkWEou6FAXHhmyjRKU0wkQGToNf9ITjFRQTrNuGNAZpK3MmGpMtdOm
# DATA nMoG6nP68SF7fecha6IM9vwLnKWjjjNQnYF6EgPVmaMvjjm60sy84sLK9gL/IsKsn7FTpcXQ35MeD0iwVZSFmj7Cej0KhXVV5Zef
# DATA LTXR44AO1lYOwc3xFplbL1MHPd9S9XG0zCavRnFuk5c6ahb0+duy9rJ4TExafzuGW0reeDhs6+go9aVbv1g4ZcYefLJ5Vgh5W8/y
# DATA F07XHARMb6TRWtmvKpuxp5WnOX+0McYG23LxZmWVaXlg5nVMR5YtaRicNNjDHtXTBYP5yhqYWXPUcvDN4Svm68Kr0wg1f1FvWyrF
# DATA ArHrWMLHUL04RxEZh2S6BC2yuhXgY6694/SrNAVNAO6Vbz0YCPCbctPQkLm5sZZvoIjI+9lZC8uAg/o+CuNRn1ro+7zugbxI5x+s
# DATA ZqaIiyKTnNEJzxqOkwAVV4PejLU4j5TmKKvS09FVkz9j7GP2oMtTMdNkhoGdEDLjZCwJZimqq1KlvSZi98ZkRLYn6yN2h9cbvAQW
# DATA /6GOnrooM2m2wL0AVYnzCDl5MGbV7PhgSFM2+ikaQA5dV9alsbkjk73F2LyAIsWOm+ys+NNa8fNVzvmZnZ/5zAb8yunCxfmZDU98
# DATA nsdhsGpXEvN1GfxlvfJLP9x9PJJ9O7wKTqZMGE8T7Ws9hmecBmP6PeuSAfg2jgMw+xsDjY3R/z53g4hYFmCsb0gZy2aaMM8VVqvs
# DATA +E057lcziNU6vEzz+OPqe1HqbLax334No3gxZbyWblKHb4yYUIb59hvRq8cipq1gsnmgL5p4Vo4rluoJONO86q+gfxRVuYA9IdRe
# DATA KRPWR9o8bmGn9ZWUN31cdMubxpY3cqQd2IA6Buo75uKI3Tk2anzSyXLG5buJ3W0vIYtJL9PYUd2ASX1Xo5K5gxiHvGahPdPPLqDa
# DATA rBVIB9wPpkOaD2FBIJlkGdUm/R3Aadjs4jUCizKEnn0MMjMQ0tLLFLzbuLwfkb1jL5KxJRQ+bqvVDE/WI9RRh66iZmKDRyAAm8ME
# DATA G9Z41sEzNjGieK1CGUrjIFL0JrCkg5H01HPlmTpQVO+YbiLJZKzlHjFInkUuclrskkdzOKYlHCZeYZsHMTHTqhOHgo9SMz8PnKgD
# DATA VDLKDEaGticK72NGoeM52c/brMkCZk+TqA0vTxRbyOzZfzv6cvano9+Baj377uj3s+9nXx39wQM7m374t9mToz8s0rP/efbD7C90
# DATA 3z/Ovj/6A909+xM9/Fe694uj3+c8+vQDPfnH2Q9HvwVFG0ELSfsL+vvJ7AlztD+nR/6VbgFJ+88e3QVe9+8p2CcU7Fd4evY1RevP
# DATA /CQF8TX9/T2w3EefO7r21Z8QUicWD8I8yHKCyNLcKe6r2tRMAcLr8zIwr5bfUyNEoG3anCDB2DlFZtyoHypemKJdUe831lB7ZoOl
# DATA RutaivZ9PER9UOjQ2Zn5Xto9XDY82yqRiyNmq1qVWDM9vsAVM5m/uxUGaXf9Kn3hytgKaaw/T1Q2hcvs6kiPZGprxcKk7gVlZW9Q
# DATA aOdOyr7Ti6FTHwBiTmPqUNuvlMHsdlJESe5NqNwW9oCLz5csFuqk9sP+TcS1x9ukyL5LbC9VkEhvqDennKT+rbZg0tb0tNjXx0be
# DATA Ya/dsH7GYV3jrU82mr8YnttLHMnPcyDfaBw/0TB+KaO41EST9HS371NtKhcBqDZplO2hq5LHnbfy+HA552QnJaVhj6UygklP0tDF
# DATA RsieLNnK6jNNzwMh0457h5PeIC0way9koHNDIYsxFG9CpH439kx0Bbyrmcscm2HsSatZDucteLf5RxboToRMzIrOsoSlelUElEzi
# DATA EVlbPUXBnQQtZJgcsBPrIU2VAWRTfrWjRPQpdJa24YxwfGnHl3Z86QvkS280pGw0X9nQ8L0c2/00pvs5WO4OJO1A0g4k7UDSDiTt
# DATA QNIOJO1A0g4k7UDSDiTtQNIOJO1A0g4k7UDSDiTtQNIOJO1A0g4k7UDSDiTtQNIOJO1A0g4k7UDSVwYkXSmVg2r1lCDpbrlb7Faf
# DATA IZC0WXHeiB5t5wdcrNVqr1Ys7ZfLxTfp+6/n8zGsNpfgrRqe36j0qpXafgN4q0b2sbbfqXf8+ccGfqXqlejRcjHv171SmT545Ua+
# DATA UvHK9H/6rZ5veJWyB3iWny83+FoJt1e9ctMr+7gbl4te06s08iXffivvhMyyrcqdalArLmNbLakbVcSnvu+X5gFtrVrLb7WXhVJZ
# DATA gPHZlLRyFhks4VoAr1pafctZknkYVOuthRiWSrWzx7Dkl9MYVsvnHMNm8xxi2KilMazXzjeG5Xrp7DEsc5O4oFKuUCM5cwwr5dLF
# DATA lXLVb5w9htVi9eJKudr0zyGG9cY5l/JJQHoyCGmQnoxnFkivWan65WYWpDePzeMrwTxIr9tphtUUpFcLqmG9YUB67XqrQ3N0A9Jr
# DATA knVcblw4SI+3f+bXWfeF8hyf7jProUUWXcYl5Deysx6dCWxjwWVLeY9Nj9v5Uifc28mEPEfoeyOkcT0KchL3eed3mV3fsuTNcL75
# DATA 9XsVMk/WNl1TK2jznf25ZSvpCMbTG48ylrtxLOCIgfaFY2NY/oRLQJVlDmj2w1nhKS/YIp5P1aZsaaAwLK9EHcsry7dDLbyigFiT
# DATA zWrN8slE1Y3BLmGyiqvt5mroXlrCObtM1swiFmubSq5VjZSze33h8FQAtX7lNCotqJPNRx0E0EEAHQTQQQAdBNBBAB0E0EEAHQTQ
# DATA QQAdBNBBAF8wCCDqgpoo7rJ1mgtw6DMHCd9xjmXYijclP/h02K7Ulqjzv+zixzxqy00ORMQjdtXwpr5S3H5VzJVylVyN+sioO99D
# DATA qtt2dvTj5u6b/DpTEbeHuQj8t6Hu9nbVE1avt3NzuDaXAJDTI1YaP/UeGSUf7956rN8gPRldUXbuY9Wd0X+g19lzjBGOjm3vfJrJ
# DATA yZt8CFjbipyhO3OpGu7eogTx8UsYozxvR/Pjc3BIQkFOfirMHwXNvZKC4O2wOZedhn6wpc77oaNIa+UujbosISunjKk+CgPvvhw6
# DATA RhJG1MEy5s4kbMIWL5B7P1Zv3xHLf3nZHJOSSby318+kJBdRO0ctkiRxoL/C9w9NESigYrzLtVLb/kkbOo9I7k5uL/PTGzSJoIod
# DATA 05AVUsYM24dSaPwaelvxFb9RvFEuF2/uFfboXhiLv8QNt9mo38aphZwKULah4/KOvjt8PIqHEGwL+veDwehhnH226C8+e61QrCFC
# DATA lJAhFdH2HgLTX+RuKOlFQ17ZxJ3sgdqWT/Foe1mIdSomKcB7kpksmAi44zY+XPOZ2Rh3vQYXKSde//Kzxk2ui7vWRAYlnSsXsQIn
# DATA AEi4UWKua5+pOQkr42sEo64On6Z1/6aqGp/pNsBT4Am2G3ER3r6zexANaWJV4FPlXC8fT37zG3XxIGw9iib2T9Jb3NmZ9Gic9u6O
# DATA x1y75Ui6NU4jfZxFUg9+8xvMB2/foQgFB0FEsz/OPvTTA4yTSyrzCVtRPLIakfSP0lBufsazfTtPpIwkzlnzYvH4uogeiQIPpA/l
# DATA FHcr9EKapum2Sf2Omcou6er4fFzUp2ldptNDkZnHZMjbsWJJgapSWBIk1vjpEROU9Rxn7SvS6iUY8amZQ7VOy8Zp2SzTssketHai
# DATA Nk7UZlNRm5UC5BcldnMX6y48ukJtYhjasi1a+ObpCahdhsq4mAJ0+SE+eNsojuT6IBpOJ+FxOtb6WdM5mQtGclmphs9LQsveEKUJ
# DATA XVonYa2P+VK0+bguFOMP0WVxfscsnEGlwwtoPVlp4uKkAOT+bMaY9SQrJ8yPbJbykrXkDU+BinxnNiO0ByfNCnNrmnR+0J9Tt17/
# DATA Ln/zd/nZbMaDpRO9q7T5u0qZd/GD5RO9q7z5u8qZd/GDlRO9q7L5uyoLUuu3qid6V3Xzd1Uz7+IHayd6V23zd9Uy7+IH6yd6V33z
# DATA d9UX9N9vNcy7tL6KacMr1dXt6etzIKauhwpBumglImu0ob7vkaCVcHSGpnLSgckIidkDsMk8SR9Aammc6fIkBD/nlXNelYejOiha
# DATA 4ZCFVD3sIOCgBSg8MCQwK2I0UC33n3roXxlmYMl+GW97qipFwxTmDVoRDIMgwhSr8eR6YBtImT/7YkIO2uqmTuunTm6m9HzOlE4K
# DATA Yn3qsqC8uSvd53URCE9LfvOcuZ22eOlSWOdKnCxrCPLJQ9NShYsCmfE1WNkrII76jIgFbihv7qU7B7VxJV5LPV+WEzuUOzSZhoom
# DATA VJKMoXVbKbQGYxa5gmOUjCE8TWYV2VfMP+W1FxFrHck0nrd2QYcR83Te1ZTDA6qgUuVGntBTIUV9esc+diIKFWgPbDKWn6SXMyMH
# DATA unxaDP3kuQizjzUj57RjL1My/elYSplq6YwlZywtM5YyXZVzM7/wbuaVRtbT11TXNZ+qc8Cy0ofwAAzpPt6MlGqsj8ZompABnmtk
# DATA e1OaH7OreRwqDewFeW9qLkYB3FIGj9UUn+vQnGM5YzUsiqib+2hc1c2YRyQqXaOvjGEz7na9YD+OOrz6OYyjhF3iY62pLd1BCh5P
# DATA E6YV3QreAxqivS6FJiLqCa+TylFiDL59iUvC+xcRyKHRAqeeZdpKqNFPJ2K4sYwcmN8dTYRDjAveO0pn2xtE7XE86rEDRuHjwqDN
# DATA bnk8TzkA3Wp0X8s98am7J2BbY6jU4HWmPAgnYkYkqfRzP8ZGlglovrIBbxQw1NDq9jRAr+DdRmZS0NFopMDbCIJdcjc9LGzjKqO3
# DATA A7nLLnMPZyTQFw+ROxr9LunmVHkH9DZeGV+TvHcD2DXCLd6Ljeo8rrK5RSUBs1gKWGPnqdSlkk/iQTwexwdK31uqP6+S66Lhqu9J
# DATA Jg6xrzOetqEBwxh08V2lh3jTtAnD3UDTqagw8CnK8rr0vM7y/OwZwwLPAiCnTxYdT0FCWItigSpF+BiD1ISHsB6ZDLZhSW0SkwY2
# DATA 9RIxDen2Lk6ooymYcVCqA3CIggnAix6FDJ9HzaNsHEghMXmaLMs9VOU+SPQUmekQAzPWlOJRMp9IsaeOIwW9KvWcV64QH8lRyYXp
# DATA vEcY0ebBJrOR1up189pxjGFupVd5nRM5u1BiSmFN5qV+ZX7lGV/ry2vpF2lWpvGd72t4uUQaTcrCEmYBN6LzfRsvmNznkjWVdYJO
# DATA x+qE0VLO9628dIJ936sbZvaF16f9M/rin9/ZT4q4pLd14nic2HzLf5n9cPT3AFIe/Y65k18w4fLzoz/M/geIkrMns28WAZf/wgRL
# DATA 4Ck/92bf4h+GWX47e3L09x6jLz8/+kf686UQLlXA9CLGWn5PgX8z+4umVzIYk277FpTLb47+iX77s0NYXv152wOZaY1jGElsCmPR
# DATA KJ7u9SbMyBGZaTW89qMJ1DXkFLGZiE2H2nYhUwqjXsDwVhnw2YJJZOYGDArMwoDPoK7lVz7gHRfUF0Z972OyGNmIciTLdA6ne4HL
# DATA xlguLZiLA1pyvUys+aOupoI8yt6MympuvadqLoa386RZkrHKQgpqDVP2mlCTGDmS5Qalde4gy9tqa1Wfmsdh/iDoP0pJTWRWg7cD
# DATA /I9KFmzddoDjRjTKjiHPpvA6QQcjhIFGDcOQjHwswFO9POS5gaIg4fz8aIFkeUzNW22WLGtOT4toeUwiHM/SjfFnGeM1zPK0Q/sL
# DATA 4Zq9tGH9Ykb1jQb1k4zplzCkS71ckgNmQH+K7eciCJdLkurRPJQ+MXsuUMukklzEMsfrnAGyPWpjnEWKObnLoswbn9XD41hAgdI3
# DATA tbBuzvENOG7DDGpvE7hlxtGNKKlkGO1Pdndjq593QHNsrAGL8kEiVEDvvSQ1oWTkJ8sNu7y7FLMIhoCgCaMhry0Z2iWsnUheoDzD
# DATA KDReyLptoSGVb7UT0hg5iMhsOOiFHIvAY9OEN9h1Q0e7dLRLR7u8QNrlJkPMRlOajWziyzbvT2Pdn9m4d8hLh7x0yEuHvHTIS4e8
# DATA dMhLh7x0yEuHvHTIS4e8dMhLh7x0yEuHvHTIS4e8dMhLh7x0yEuHvHTIS4e8dMhLh7x0yEuHvLwyyMtSpRJUa6dFXjbCZqv7DCEv
# DATA l6w8nxR+WSl5lVrNo3zz/HKx7xernl8vvl2pN7x6o19qlLxyY45rSfe2FnGYA79Z9kqU0VU/36C/m16zlq9U876fL1H41V+/U/Ep
# DATA 7Ea1Xyvn/WLda9Q9v1TPV+mWSr5Mr2/mS9V8uT5XJtWw3uos8gHLFO36J361mK8WvVLD94qTSrnhFffrjTcr5WwYtXajUy8thtGo
# DATA eNVK8ZN8qVjPNyhSpUrep7ygGFUR03yjfgxZ00RugaPnN+R17WiM2VKbi7/GkfDaXLS+1NyxgAoz8e1UG5VK5RS0PK6/mpYnTcGi
# DATA 5bVq1bDsb0DLq3XCDC0vrHeqzVZKy6t2a7CtDS2v3Ko0Siktr1Gv+H544bQ8rvb59YYBe/fnfNNUVDh7+ZkVgLYNMuw0SfQizk3l
# DATA 66L/D3+ohd88bg1hubGzCv5mxfJ4Cp8N2ZMHTwbZqyxC9tJgTgDZ0w7IlXlk57TKUIWxU/XP9hiV2E5jY8AMYiu2EeixWy1wFVez
# DATA 79J8zdlZtcacOCYnDNHOweccfM7B5xx8zsHnHHzOweccfM7B5xx8zsHnHHzuBYLPcdpwGiGvbR5K4yvrBjRGEEkOsdzQ0v7UM/Qx
# DATA 9Ab93Vvb/QW+k0rxju7IXqFgHn8o05pfefiwc62frWRc83cKH8fRkAL4gP4DH+qmMS8/2NLHztO4FCaPka8fbL22cCJdBXANnzUp
# DATA 6o7ZoaBD1eAnzVZyCuHuYPWag9XuQPULcqD6pHrhT/egNfslU1faIo6on9HC3IvjDs4We+wnNMdsmSSBQNbobD/t89nPwhlF/vuc
# DATA tdqXHSQ/b9X25efyl+q3b3BMPvXTGv3wUATqUNpadlJVDqMx8zCkKCTxIIQQDB+tlarGJ+CV+42JLKIbmD1fnp4cz0EGmWzNtLHz
# DATA nBF6pvAAx90uHNP6QLPoHiJwqWr8ivnD5ycREV+oJnIgN0itk6cjVvM0TrOa551B5QyqJWp0aYVygjVOsOa0dtRKe+1ihGy4T9fN
# DATA gCwp0a5gDYxePIn3xsGoZ4mKPzXdtHMAWNK4/JqSobFGrxNqFosxgEDOUbBYjf16MB8EI84ca8xfpnx7LqrF77O8t/SNVBuhkIKe
# DATA 7wKEi1+Hrc4vGnrhY8pHLxmeu3wwixa/NUym/WAi6uWHKnkHSOiIOvGuR/1dv38RssVT1lSaaO7MlDXA51rD+b63KsrTkPjueCJC
# DATA r8c5Gv7O911Mf7wXjhOWYsJKFfPtRRaG2Ub5ICIDfjqiBhmesxp1Pe1E5yxoKs4APFhhgIjBfc4S0XOsyXRaJkFmHZP0kNYK8gaH
# DATA xvyQ3sbgKFMApK2obpaDUkV5TA7s+qOa0GGqPiUDmpw4SlZIS7UBWNS6UpYuFVSBWFzKewCB73DoMXhl2KaC0vJTXUU9oLzPGYWs
# DATA WPXOWtIUC0+HWiuJZ0TjaasFkXwuF2YSo5rEfcYXyzggGkfjKYS8PJ1pRsdLuTdDeYFZ7A6UbupmqMfnZ/phGRRuAuImIAsTkKyF
# DATA 6aYgbgqSnYKsnFg8bS1NxetgpkUvGDFsOMAMwxbHTkKlu6elIOfEIhm1o9UhFfoolMmMpfM4sQUgMVb2D8BPmgouZF7iUVrslJoy
# DATA 9V1UCvvhEqXHTdU2ObWjW6/z0mYa79ZhOjti7nJrGvU7RotPRYYdjYtuY3V41ALQa/S2rPYzsAqflIWlLCD9YwrPNldYRaDHrBju
# DATA 2WRxVnav0NBtJSULAVfvNVsIYJWqzy/Lxgj1cusO07PaT70ccw+bGn5Yg8cYS81G3ce2ZawcufO30wRVHWZ4gz+tvrPdjwYtjig+
# DATA rL6POuYYm7LozrvyMb33uqTt1hymXNuashpvm5oYUdYYmpnSxWZgafbqjHRqOQfjjpme8uYHmaiqfMzmwxyYi3dSm+5AdhbIxHbK
# DATA t1e8RwOTjPl4m0yFcmT51v2IWU2dkGFC1FrL4iUYxMmkf6jgl/gJVqKRYue1GuF1RcOJDIGhyGFil2TSi5WeaCDQcy0ey0DxoZGa
# DATA pZbL02Lt3lZSmB4sM2UdqoNal5uBtRNk4Ps0J+6z7z4at2m6mGYh5qjUMQDFZXd0apYDTwl1Cx+rLTrUk93hVQK2jXlvJcz2QdzC
# DATA I9T7hVKnqSgeJbJopihgXBbnkV1WKzlhfjXX5pdpcpJhv4DkJ7WLvdBkFbwJfE82jwyCSzKy4L1PY2bOY5W8iIywQ+V/UhAx6s6F
# DATA Eie7VcQdpjnzNGwwxi3snEdWmY7nhBlVX5tRqheTbHoTfhwx56OhVav41VQhDiiWCTtignFfrZ5q3wycCNgGF0CrVla6eJqNn+H9
# DATA 2ztM/YUhlgCxJ1/IuQCOcZ/H7RCSuoyu4JueapusnqBNvg0QHfo0and5SnReIFemttmXqbkJtU5lpLXyFgbJIRb3NBGOHiGbX6SH
# DATA OT/FFkmA8bJm5E+zgvmlzWvY2zEVMY2R/fCQ3QRpHevTL6mFo7y74vCj2S01QfbEpcYaMoR6eHZY6UVUtSgq1hbUgXEiJ1Z1lKwV
# DATA cUGBRjiO2kvzLTsQy946eyA2VyQbbr0b611wWnmaTTC1Ow1OEVWSihKt87twHEPseXFApCyxUTgBmtdGif1fAhLzZn+afeUx1gv0
# DATA r78c/efZV7O/zJ4sYsT+n9k3s2/zs+8AADv6LQBkfwUu7OgLuv5vs+/p76/p7x9mf5z94B19KaEj6CeAjn01++7o97Nvj76kf/+A
# DATA N4FFRm+mML6iEL7SYLK/zL5yNLFngAI9lJUf7ONpK5X6lAI9CuMR8xsZsM5DO7U9MRA7MZTP2duIgcZySSsxXL4LfXQqrM5voB4k
# DATA Egl5dh6vpYq9AXOJ2e3DQ4cTs30oqiO4bJpYtkAuFiMWDa013Lu6lupfFlliwwkOAZo+Fl9lpAvH58kTCyaCKOgFCQ2nsGDJ0o27
# DATA XYcT27TUzp0pdifot7HqGMoC2GEKqA4GvNOel0D6vE7idTGV8JgLx3J/ZpUDJN3BIOTJL8YSXkeMfh0yfcPrROFkCUbs2Eq32jrJ
# DATA tKWnxxA7NgWOI+ZG9/MY3TVP7MSD+guxKHJZA/o5j+cbL4acaDS/pMFcaqSdB+l2q6ffdC4CJWanVRzDagdHL6bnsPiQTShSYGKp
# DATA CwuLRGuS/hYY7P1RIlQlTtokSB6pvSqIQDTEyTEc41NZshlKDAAjGar3wetSsKZOSnaSaiPDelvbBIBPxdhoB5sAa1sRGQhL7IIp
# DATA dBeiyTJ7QFkDDD6CHYDVq+QRBWbiEcE5zrWJ6lcfu7Sxh2w6GUdSZvGwHY6HieOIOY6Y44hdMEdso5FmwxMYGxrHl2bkn873eA4m
# DATA vqOJOZqYo4k5mpijiTmamKOJOZqYo4k5mpijiTmamKOJOZqYo4k5mpijiTmamKOJOZqYo4k5mpijiTmamKOJOZqYo4k5mtjVoYm1
# DATA q6VF0tWmNLFutxI2niGamL3sfFKMmF8te+Vm/ZN8uZj3KX/q5bxfrfXzFWC1/E98v5yven6l5PnFklcv5ese7sIdfgMYsGzWdbrN
# DATA Zr27QBgD4KtSbHolekel7lWa+SZdKHmNGoKselVgvDwfYTfxunIzG2y11ug0ukvAXOWiBeYqNasGzOUXs/WhValXwiUBVCtWAGWL
# DATA 7NVYrBKVZWSwUv2kz1v5Ui7XvTLlQ6nqNfL0l+8PShWf8shD5hY5i1cnxC5FurNSrfaq9cYc6cw8sEA6q52CU8Ytw3DKuJFZnDKq
# DATA R/V6sAGnLOiWM5yybqlTb9csTlmz1q2nnLJOo11pVVJOWalRK9fqF84pG4WTYyllGF/0fRtgvixHWZndZIUGL49hSNtZJIGZkDXm
# DATA LDPTrVR/5lXpT6nKTscMmktyVEJQEd7MqaZSZRxrJTPdnXt7qcK+QHbjzdk24nlag/DS6cpl4rdmCM/cpl1gDtnlkF0O2eWQXQ7Z
# DATA 5ZBdDtnlkF0O2eWQXQ7Z5ZBdLxiyS1kcFoerExwmu+8Ek16h249pYgOz74MtHMai1P8cJs11dY3PR+GifKVpFgxVajVsfX6wdXtE
# DATA E7zHcFGG/UPKjWsI+hrlSncqcmF8PKxr6Vyps1a8igRSFpBa+jBXoA5nQYMMQcqxm4APaeOAijmDJXp/jrLljh2f9NixO278vB43
# DATA Pg1e6wocQ2b3nfZ3radsiYCViffSo8pL+FpX5fDyM3WG7yKAW9nj1udM2pqrDKdFbFmO1PQQucrpFAsCeUYRkFeqK5xdvfKt13mC
# DATA z7pyWoeOqw+EQodKb04OwprqcxDQE634AKedw71pH/J9WnZuADnRuAs1/M50zBU0GA+09L06E8/v1hG4TbZ1RMYvb5vVUdCUMMqe
# DATA LhZJW6zFOYGfyOPNKWKZYKm1z2mDnh23BZyobIV4cYdssum4ZYQnX5CjnlYYzq5ydtUasTa7cjldF6frclKDag1u62L0Xv52GB+g
# DATA +xfFgVawJxprkNxQA5t/+XJi50DX4hUItQNEX8tow/NEn66+N4TeQqhkWIxbzNt+tLczRwIa8jpQCtpRQZhuSn/P4JAo0dQlQ09m
# DATA ELG8bbGAPpt6FtmSI8YR9nKmP66Qsxc/BIA+tmDLCFtcabDfPja++vm0X9UXUghXo7gsznaMsV3HjvKaCLOnhClNcFenOjbIqGPi
# DATA qh41UdXfM7iwtfH018RyjqCk1pfQWpXTRdTIuapblCRUqlsvy15TFU+1xmhr+aaXpHeJ9iUFNP4qZut1CeJsFCiL2WS1b1v4SOnT
# DATA K8RLgGZv9AHvwvVkN2Bu0KyVEj6ORMWFhzv0ONoF9cmUeiFolSfTvb2QPdAARvDKhOog4jEwFoAqsao0RmEOdAhARV/TuISBxr5x
# DATA 1e4goEKm/JT98VQ00IOBQnCwZxixUKCCcZrISN6JuiydMhH9IVZ29tRW3tDER+ToIU3E0ViiTpRKErGsMjyNiIwXjKjOYYDblO30
# DATA nBi7mRHMmbvO3F1p7i6YNs7idRbvahP2iigc3mH1PWgWdzHIREOWMVvOd9J82VQKcBwOIkZ05Fap7r0uTMGF4YaFzfamUQc4w3Rg
# DATA pNCovXamABDy8DZvAmehCQsCh+Y+GtcN01T7nniof485ARjPxjENHcFEj7lshw+ogU9hQik7INgbhxpfuThkKv1DCqlDQ7VJDlxV
# DATA CwMnSwNCXIY9RyFrwnnBBBWaInzTprZrMmT4mLdH4R0RoAaU6ytmBCLxFu/z/ibF4NT83JFmeGEjp4BCHofjdoT9jhkIqmQ4FwyL
# DATA 9llChcpLVvDeAGeLu1H2pjG0qwebi+9igAmIlXDXvR1OuJ/lZMC0CSZz/jYcXDOR9fhwA9gn69J4W8tRmv5eJ/J9zNo0e0f1/VCZ
# DATA zInmngYT4RGsP1JB95Mc0zESQ+3URpeYSe8iMPSUhzDB1EZLHlnGPCS1YGmHnagdSAkqfCaycqGmW5iz8DGNef3Ddal8l48UG/OL
# DATA 8SU6nbd5p6c6JDId5+BJZoXxgS5+nj4qUk4E+IkyX4dQ4lPinxYjjZOUVaoseA/C8BFTQuCWZZ4H8pJvVdVCK1Zm+DLsPxVuCNQW
# DATA 4SDWjuIg4UltsDeMkyhZIHOwIXaczvfDmDomzs+0C+JWc2JSNPu09Rh0Lpxoy82tGgPc2+zEvgAy9DuovnofDDXXAFVX9N/1NOUC
# DATA KNF3Ms5ytFkqb6HLXgAp+u1owrOyMXVbEIIUKKRi1nDPKQKTFwCLvteXd6KD5NSmjYunWZ0LAEXfpg5It3j0Uh2jr8tFCm/RuHPO
# DATA 7OTnff5mcXHoqUliY3H+KyA4s+9nXx39dvb90e9m33hHnwNRQ1+/octPjv6wSMb5F0bd/CtDbbJ3z/7MlByPfvpi9vXsm6N/UqH8
# DATA F3Bx6NoPR3+PJ+hVf6Bf/kIv/LN39A8Z0o4F03FonGeALMxgNqNdK4wseH6B9MjJNlThAne52zoAlPtAWVR7ISsGP4LDWXDCE81K
# DATA ZMgoD6JgCO711xNw3g6DLr/F4W8yc0xu75dNv7EK4+LQN5K0tFvkutPledj8rRg5zI081Rv3Die9wXnibniTLU17eqjxHZ4RALnH
# DATA WzFxu8PeHFti5867wSQ3bmGOyfVMe6yxU0RNh7l/6QfjgVqaSiefUSKu6IU91KKfzratzCWotKgXw7SOTBc4uBfwN+vr32rjI21H
# DATA Twt7sz7mjnjjBu0TDNoabHOysfrF8AVfzjh9nsP0RqP05oP0xY/RUv1Mos2AfHlt4SJINSY9QkhO5hOi91+kmxjYnujFAw2DscpE
# DATA Zro0oGGwCzqcUKagGyJFohjL7Xg6FjZFOr7qhMtRdnoJ8oqD34xbo6b4mTE4MM51PXqbcTuhGzvTfqi3RPISFryKXjIK21GY5Ez8
# DATA U3axcrT2I3G9htTZBt1wcphxBap0ME6XMdGMAm5LorIJcoAaB6hxgJrzB9QcP3BsNOfYxH69HPv7NOb3Wa1vB6NxMBoHo3EwGgej
# DATA cTAaB6NxMBoHo3EwGgejcTAaB6NxMBoHo3EwGgejcTAaB6NxMBoHo3EwGgejcTAaB6NxMBoHo3EwmqsDoylXwnLntDAav1t9pmA0
# DATA Zrn5pCSacqnhlSvFHuNnShXPr5TfLFdL2exodxvF6iL/pEIJKFfqv/RL5Xn+SaXarjSW8U+4lLLBlJtNr1Qp/Ue/WfJKpSL9qXtN
# DATA /xO/2vAanl8veX7Vp3eVvVKz/EnJr+X9MpUhiDmVvF+jW/L0jW6q0E0+PVD5j6UmPVryyhRCufGJDy9yxavQPeVaJl2VsNGsFRcB
# DATA MRKhPJnwed9vDPwK5QteVCsCzzOX1naz0wzay9Kq0DNUihGZH4pdUylWU3ZNpVm0KnBFvhwuqc2ddlhrd0/BjuGKbNgx3CYsdkyl
# DATA VA+q5WPZMa1up1vLsGMoPo12y2LHlGtNDkjYMdRJNIPQYsdUq61y5cLZMX1qBcfCY+A0+iy91VBeLI6LSt2iY4+deyX6t/Ez29yu
# DATA s/mQBnk8ksbmzfBmO9lbvCwWxnVVWLJ+ShaWh6VKryZ/MqF5yqIxQBkeRU3vnyHXSBHPpZjChGXkVeWPcY1Kshswrmx/jm+t8agg
# DATA 6pRhPv1R/2oLk61XHhBX0mo2KMts1mXn2EszYmVADmrjoDYOauOgNg5q46A2DmrjoDYOauOgNg5q46A2LxjURhuEWtpna+eVdaMZ
# DATA w290r8+nLtRjOfSBS7tWT6XMqlS7tyLde+2ySbxzE+38g607qZoXDqtYci5DymGl6YLpa5ZZY04+uHPD7tywdfLFnR52p4ePOz28
# DATA UmvyQk4Vv4qaC6W5NHBzsvip6k+cg146tObw5oMwfMQnHKXNnlJrLh1bzk9tLgz7SpW7JasklCFafVA5ui9Adk6fN1bgthGVamcM
# DATA 7TmP5khh//ACNOfeGuJQ80R62EQpZcNe7qYC1RcgPveQXV8qjWSCqN6c6gSNHXmoX3cuQHfuvhwlhg+QTDmVZAMXuJByZe25d3HW
# DATA OjACdGh5MsLBZCHzEnuhpuPwnNXnlAfGSMenmowZZYD0cKtOiDk1SxmGLmCS6UEsifpUFF4k4CGhOndYn3ujQqqu2Rkf6oxOUQ1B
# DATA /wDcwkHIEvK4BQtVZGj0+wXv7ahrmkMOuIf+YltUKqpDRGXs9ejHcYgFq/6hPMndy0GQSHQ0UUip1XIdFJV3NDZ4c0W7miYVWGLf
# DATA VwFQ66BoSn3pwTc4VifioZNJj3ZpSFklGaBzRR/3p25yiJPvvM2AxhOWAqCRel7iZ26kuh/iOKA6xS2TVrlDxp3jZeOf8ZPHDjnp
# DATA 7PfUfncW+3NnsZ8UKfkUdYB4Md8sRK/nSL4esfy5gqNA9Hzo8V7eNRDJS5YPuvJyGhfBh0xFjs4bDmnLQZ2WDGltUtDTpvs4VmWq
# DATA g0z8WDhFCU+V5goSuxqkFNXuRhAbXx3Lw6ABYAudhjbe9vrTQTSMpzRFNDbRkCp5DBGbUdjvQ9odY2hPKa6T/TUseL9oidw+GSbY
# DATA dA0tpR6ZpApzwDwb/XY7Gm/AQOO7ODE6Fu/CLqIgKHZUeanWWGYXm3x8fiTkbQiHCbTUg4Ql1KWFaI3nASSsx+vez25oL/PuN6QF
# DATA JWReJrwUXfDeiZOJtv9EXIjZPzrWN5FB0r7AXoLyDfXXsA0gbE/dCFV1lg2Zj8nzLhJj9QzOVnO2mj0yOGfri+tsXc2cfJoSju/w
# DATA YqWuz0qAjY9eW1BKSOsxHGEf2m3SflLnTY7dCAyYZCeadhwWvHupGCBO4YhKm0H7cBmy0yCw9APZp8m+g27U9hKa7reNZ6XFW8lS
# DATA zUDRXNxQA5JTLI6PtPHLWh9iMgzGY80T4sMleA+8PkuMRHXGcZF2qda5UUn5k/KTKU+W/jEFIpornOPAjoQcjjyt3E9xv2+lYCkB
# DATA 0iyeczWRzy/LlgD1cusO01HaT70cc4eZuu+w+owRs9/XS6MR/KGxsubmbye7gVtVfLD6nj02exiZxZ9W39liO401ssdipeg7r0uq
# DATA 0nyQ8Vh7C2UF2vbzYWhY4ypcazNans9g3DFOeF7wF3e8ykErB+ZAUrwz2LR+WUrnKjSeck7cNgmYj7Hk5YgNtjsQcYzGEDJFvU/N
# DATA VthreaXJmROJ0TxmZlqDlIaxQdwJ2Y8/gT0Lw09bcIJSsp2JcEAaqc6QhYa0kT3xfk0DbsH2r27oS/XMNjm2NLJJMVmjJcwAeMVy
# DATA NzciesZyus7bsicqnrTynbCEHqwuIV2NpZAejNgHmy0hasbckYjHHdgXaGX2yP4RN2jgSV1XVr/FDjRrIHheVkFEajWG+iimHChd
# DATA 7GBUVsrZy8ZOwdUvmHubFsy9YNxnUdmgP9AF8yDuMox1SKMaa6YeYJJHI+hedm5W8G7vxxFmxpT3xq2fs13fXCoj6l8wOeuoWSKm
# DATA h2cuDzvil1Yead97wvL4m9XloXtxKY+/IYNloSObttvTPqvJYhFQnSRUjUNPVhVLj3opXknAeWwaMgrem9S6DnNUhGSGxFFfVI4H
# DATA 3IvFg4HIP5NxMRCWGP0UIQfNevHZCypN0dUvpvubFtP9aas135+9yiLWqjcLhx/Hh2kPpsW4Ct77EU13O1Pq6PdkKcrIJ+tVodTC
# DATA A1Ob8qodTIWOd+aysKN99Tux1zftxF6Nxh3eMTCEA4gax9BqPD1RvO5NB1Enj4VClhhX5cGjTsKGPaSFJrDM3w80lzpd57d5eyhh
# DATA 09tRSGQ8qW0T0EKGe+jM5bSYoFOVVtb+k22Mtv1nrkje33o31hsOtQa3mPxicfPSP0MtA5qxIDt0KauF04thoj3THq+UhZb04jCD
# DATA Qvs/Zv969OXs66Pfg1UGjBl9/mL2zezfZt/T318zHu3PHsPOnsy+O/r9IhjtvzJG7avZd/TsHz36iwOcPclRiLM/0TdGn9H/fph9
# DATA Y15ik9Topr/MvsEnxVH7N1DR8H557w+zvx79zlHRngEot9nmwFte48mBxq4aMjfEi4W8muOZEW+zCmHiaRYAoKFwJ7CMDHUAAmdA
# DATA BzoC3UARXakejye8ZwzPdWUJyzgF4OlYS06Dsjyagtj5Dp9m+/q4i7hsetp8gVwcQo1Gi6Af76WIL95hyC+f53Bf70ZpN/16NLHw
# DATA HefHUIMprc5toIbGMoJzNjh82vGlde78tHcEA+61yLjAji6a9/do3DHTy5w2spIYh6GQkTBkkUx0d2pPK+Y3ijT+GCopYdo5sc5X
# DATA jmwqWY4ch+xZZMKsPiYwoCISvAYGq8kCW219vVxtxMy1sqcFWFsffQdYc+P/OY//GsJ2imH/hVjeu5wh/9xH/I0G/BOM9xc/3EtF
# DATA zCbdjPJXq/lcBLctm3AeJDlDDHTMpLp1iJBycoZxPJVXSVwnAnRKBgEWvszSmyf9UitM4NIKx1ia5ETTQJ0eW1DR60Rdw3ajZB96
# DATA imSyIbNtrMw13laDIytkULBfImw/wtik0GRcx4R7xaeGeSeQ0OaihPdQJROhcfHSbJhMxFRAvqSWw01FMQM9azKlEAbBcNrF57Ft
# DATA JCjPK/wEbNOMD/Px0CHbHLLNIdsuENm2weiy0URnE5P4Eu3605j1Z7XqHbjNgdscuM2B2xy4zYHbHLjNgdscuM2B2xy4zYHbHLjN
# DATA gdscuM2B2xy4zYHbHLjNgdscuM2B2xy4zYHbHLjNgdscuM2B264MuM2vltvl4mnBbdVuLew+Q+C27JrzSeltZKt65Urjk1o1X655
# DATA jXLeL5f69E+p5DWqnl+kX8qeX6JPtXyp3K81vWrNaxa9Uv2TcoWueuWqVym96fvNT/KNfLnulfx8dS5Lw2a31GnNQc/8eqVWriyD
# DATA njUXS65U9CrFaq9aL+2Xa2/S1+wLTFhZCluJUlCqVb26n/cbg3yl7lUaXr2Y9+v0peJVal6tQV82jphfXohZ1Qckrv5JvkyFmkde
# DATA 1N6hABDbfpkuZGhxvJMz+7KwW6+twNypCtyOxnzC7rFU+lKKfvPrDJJjVYNatgWYYCkAGDaePF1E1nrycKORrfbdLn/X/S/LobL4
# DATA a7lB9YbCOCE2jpuRxsZJi7SwcWG1UalWs9g4uqlSqmWwcXMgOcHGNTvNFBtXadeq1XqKjeu0261uio1rdsrNYnjh2Di0v+OxcWVt
# DATA FIhJoJ9ZwY9DMuf8i9WfeRX6U6Y/terP7CDmeHFvDWgqMclhKzDi673Lih301Y65PU2qFos355154u7JNfYPcrxKtmJFTEUD8KrR
# DATA p5suFRQqVl545XE2GE/vp8gYJGa+hF3V2sWnvZxZpp3KpBL98ava5GdfUTQhC6udAdlpHzb1y6UF/FxxNV/O5H7OzoE1psgxCWQr
# DATA wXHkHEfOceQcR85x5BxHznHkHEfOceQcR85x5BxH7gXjyCmLI9sBREMKfxf23gdb0uYo4dfkOxRhOBvYxPxg62EwhgotP+LJzWhe
# DATA 1/gCVYvXsZlu29+5RrnRHhQ+oP+Gt61T4nffyx7D44ffCSa9As/Qtzmcn/uFKkJIj/ctOTSeKt9Cist0+xo1lx5bcYeo3SHqTQ5R
# DATA 20eb3Flqd5Z6jV7y0z1jLUeDc/qs75KT1vfNuUCpI7msspo51CsHVpUgC58lhh19oHSY5SRvyCr76eHJUXCIybQcnoTWytA6Obmx
# DATA BvLronrcEkZUBwQqvDowHTo6Aqd7vInucTtIpoGSTcOn1XeiS6Wsxa3vy8fV91IH24ljzuhfyMdnQQE5zYsTiiDeWS2CqHNVRBDJ
# DATA KBsfdqBDFAz3gyRVQMTJSWpeUBBvx+w2mY5GOPeMjQY4jOaNRRYyAZ5DDrOzF4yaWljwqFVHODo8p6PD42FnfJjzwiA55IZydt3D
# DATA uTRcmkSlVf/OTzHU1GSlUw3bYTyFGZmWTXua9KjmhiySizPocoQ6ELlqNnNSIwJWJewSwTCgoHrg3qGLSJWplZ4DHw+fon7AX9rS
# DATA zJMzqVOnCXgGCub9jQvmPlX1PNwqh9AAt5RD+WBzjkpkFHLr4WajGwiDZFBw1B+h4WjdUJwjhGIVFMPDEduGyHBLTUMEB7C2JeNb
# DATA 1O/FU5YePbu+ayYpl1ZKp+7c3t60c3snws4ZaHhMx5YyMk1QaM6HXYGTeKSbTjcaDyBOOh15qmDiMUuw8a+iXnJAiRrHLenuxiG+
# DATA sm7YdNgjowrqBraMx1mKJBPzSysRa5A8YZE8XF0kZriVMnk4DqK+6KUEZNaYQqHvExgnsN9iyeEOTXtg5KFqGhrmOFDNQWlWAyas
# DATA lWZSJYlU7E1EWPqHovZ25oLJRv/qt5UHm7aV92VOShPUaERV2BQMajcsZ5q6yxYhGNY8jPN0FKoeo4THe0zzwaPFxlyFzEpEM1yJ
# DATA hE9Y1BqlC8/pmYtiLsYvrtbx8yAnoh933i3n3drEu2VXMefdct6tjb1YK51gF+PdYuEtA8ALvL04FlE87du6svq163xfONLg2R6w
# DATA BaeW0E2xYUTtQ9bXMt4mtTzDaKYh9t/zRFUtlG63BzvK7aUbpkxKUYoSqnnedGXpFeP6KfHu2jF6bvRig4gNpBJvqx4EvOVVb+QN
# DATA R7z1uuCvdpDxChJqeazKdWRUy7J+MnWjiZl+cME15StCL+yezg3P99qD1X4sv1BlBwIFFoVjurtQzdy/4MtSFpZxFMqmGwrirpYv
# DATA nOtlLTMJ5UdR4MNFOlWy+8o2XdJL0sQjMc9GNB5OZEP6dQnijAaQGCkYjKz2ZqtZPhyL+1WIsegHFlSi+6zXONRe2pzMGNiGY69I
# DATA sBdEsusKW+IFI0Wzh4JnIHdpPS14XGg5HvwsIAuLV6ZBQq8y0dYxXgdrahQNBWOFMMkiNhKEWFBkBTUcGoOkY+tQmqcI8wVQoLRX
# DATA EZPpHvi1vFMgXcNU09ahlqBkvcpUdnLKFuqhZ7YL6D1xI7ZhNF4WWf3cG57pUONMT2d6bmJ6Olvz+bU1V1qHV1Ctmk90mNMFi2ZY
# DATA 3zJD34DZybEChXwcyjJhoq3Q9CGWXeLO9+qpW199yVf+W87p3HqZetD5hqWPBSJcc4SrISf8rDOLciHo87d5Ee7543rSTNsxJgvy
# DATA rsNhW8xvo3916xcLp/14Bx8V4oK4ufUUf+G0bCAsnh5b0fbYHBz8IDjk6Qv0nI1hdoeX7GRyNDSLgvAn7lFIo0NZXpS5E2iEo2Cf
# DATA 5y4F7z4vZ020BaXuUfYZaiVcxuKMY4Nnfq0rwHo4WWma1rFRJZivTHcfj/oINYkeY+u6LENK9b50uMelG08ppowq1H7Y35tSd2HD
# DATA yv7l6Muj3zKWDASxJ/z5O6DLGBv2RxDF8MvRl4uUsv/N/PjF7NvZE6DI/soX/nj05ew7XMp5sz/NvmIU2W/xHTfw647+kf4ARPY1
# DATA vQ4gsyf081eMMvuWAvgevx19TsF8C1jZ0ecehfEVXfhHXAQazbHLngnrEGnjqRf8ISxXrmvvDRBJg/EjrPIFwzAHtwfNSsc8dxwF
# DATA Mv3BIEMzVByV5jUk6GV40yEHxtrk06jPbFRq0QHv5qSJZTARSGqIrfrUma2llglMOpSB0kHLbFvR6jAuG102VyoXRy7rRHIOMzF3
# DATA vqaucEVdoJdh3DN3UqWTmjg+Z3gZz/OjhDcgoDnwzjAdVUcw26zUzp1ipjubbsTPBX1xKiXtXtiZyjaRvrDjIfnBIGfuxTxWe/X8
# DATA an4QDWFrB32q3NhHclN7ehmdIVbYOKSABaQQDdEFixmoLCNpk32Db960aq42cbJN7Wnhy9ZG3tHLnAVwbhaA5padfOB/IRxElzno
# DATA n/eYv9GQf8IR/8IHfKmPmcTb9LIr0XwugluWSbEXyhw9EY8UU7i9uJvdt8fZMOlRLPd43QSNLsI+TWMZMeJoEIw44fJa9FFyboBq
# DATA J6hLWGrRyCTZr8kjrtR7z4izJRtiyzjnVKXwKDumeJ0M+ACCiLvsQBsGVAQJYul1cOAHL380jA/kdERHbS4FNmoUclH34ukY7C9m
# DATA UEWtqI+sgnXHoBUajxg3BWNBNBAYz2XOECiQ0zBeDp9yHDPHMXMcswvkmG040mw05dnAPr48E/80Fv4ZDXwHMnMgMwcycyAzBzJz
# DATA IDMHMnMgMwcycyAzBzJzIDMHMnMgMwcycyAzBzJzIDMHMnMgMwcycyAzBzJzIDMHMnMgMwcycyCzKwMyKzUq1XrptCCzbjfoFp8h
# DATA kFlmxfmkHLMa5Umx0qvVGvvlZuXN2jyCrBTW2t3FnCz6lJWVXrVR589lQMbU5wplLH9uNDyfcrhcKQ78RjFP/6rPvv48B/WinO90
# DATA S8ugXqXGQhRKVYpCsfSJXy96vg8Em1fyixMfbuPGcfiwejWot5e+qVpbwKH59Sq4ZF65lG9WPL9WAQTNr1LG+WUmv1Wax7yuXa61
# DATA ltPKLIhaHtOBAAL9UqO95hKQGcUlBZlRpAzITHBsaQuolLv10sb5W1vyqlKxnr6q7PsX+KqyENnkVaVa/QJfVS3ZqWoUL/BVNUbR
# DATA 6VSVzzkDTwSV4y5NQ+Wkd7SgcpVSrdzoZKFy8wi5pVC50A/rnWoKlat2amGjbKBy7Vo7bFtQuTK9t1G7cKic7C7MyzKDHubKPIPw
# DATA 9OqUsV0aYv7Zz8xD4d4IqTOPgtwi/a2yjP4G/2d9/yBXE/+nCnkQbAZ5K9TXuTX19CwNdH6BxDbvdfkseDZVyWTCYXGLFa6vn7Ya
# DATA 1IF1sk6vk9lhHrtrsVS1GgxnZdUae24hztlp0QVah44x5xhzjjHnGHOOMecYc44x5xhzjjHnGHOOMecYcy8YYw51IZrQDH8cQIud
# DATA KthNg53bvfWpmZOMkl2uJ9JL8fllXP3QavnS8HdvmWYfdbd/zI+qhrvzqeLSaeUiiKHKmS9GHI24qxbj8uZn8urOVNaed+2Afi64
# DATA O1xKEXjMpZMlHfvevL/zc796za8iOjq0WxJAa0rzRRSqiRnLzbIC7TAMOwl4d/oZQPJEhiAx2kvd8EA6kJGcyhOxL7rEJxgzyUFG
# DATA 4xTjrjbrx3ixZJUsPm3zhG6nIIsP29tBbj8XUSEE15Shvb/z8+2ImkbxlVrxhr+TK2LTF7d6rD/tDnZvbQ9u7fqVSvGVD7bepSrJ
# DATA Ryw5VGSQMnw4n7r9mOasg+u14s7PSpUdmoF1WM9qu5T7YKuIu/kx/czgZ3Tj4k0305ojWY4asJ1wrFXVgfNol+O3jdQzavDfP/9n
# DATA ZGxyE1eu7S4rzO3o5WwhvuJXbxR1bnKoNz/bKXwcR0N6lsGFEmn18dqSV3ajYZT0lCiqX9WFidOy4nARAOJ7Q6hMCA4AzzP0cHuu
# DATA wuR1rdixqwU1Hq5HJlt2KJI3ucCpJPJ6VkHPv7LOZOSWh8aThvMpxkEyhtShY62cocUtdMiaragrnZl3UeD6PHRh8hj9jBVHCfuB
# DATA DlM/RAMuwjKYRn0QzSlFOKWI9UoR1jFFpxfh9CJOrBexUqf0QnQk7k0naQPgXVta01NGdiMqcRVljC5Dx16MFZFxH4sVM6dcj0up
# DATA br2+33Re5oIRei82b6gFcyVcv0KPXg24rEg/wcly5iEZYe9tNfIep6RvgjFRSq+kSvqV4jIp/bItpV8vFW0tfb+6WkrfMmgQfY44
# DATA TUxoVsXVKiunn7nZyjc7iAW1fI7ZrXJR2x+rdfUrHM9K9fg7axxmbUmYC9r7+gAjpZsPIt5SRrEwg9By6Fb5ReVMyoTCpIHTlC03
# DATA 7fiYz4RMOb2Tjmc8FMoE5JZ1ea5Azue19zFucou335pevZiXysFHjwbaMXUTmTdnf0rxnmm5rKQjSE+mMAHPLhLhbfj3ROpGGSva
# DATA kreVM4zGTIcmdJbdn+nk2QyC8EfmFiXAS1WYtWcgOcN6Ggw3YDEHzSBYpUGTFZ2xqWCL/K/lnDDJwMz8ASOhXqFg35YegmwI2LF8
# DATA g2df3CJrYbh5iZuXHDMvydifbmripibHzzieqsQdxnhUcB0JZE4/Vbl73UxEBHjAmk+mrVHpBQmLXEFwijXHjAhVTpTTBoE4Lo0Q
# DATA mhZrmJ9czKEXsM3Gxn4Lj9Y2wISv+b4Iz4VCmIWrFO2bEkMVOjFTGmZ0UfYkn0wRzT3+bZoc0pg7ZKYXJVA6i5yCEMn0SA+0DKTn
# DATA 7iJ5pAMd9eJJvDcORjxUj0IY0kreNxqz9JgkMTvsTQLGKr8Tj0VZV41183BTQSRblp+kVswRC4fGHRn6tgOFQcY2QdWxie8eq1MH
# DATA QJFDH+628NMEK9ELbLwoPOQgDLDUGnx762IfddiqWxv5eeNRUmCQAgIRTgxBGCr+EwN6brMgnMJfaE3iVFlPWLZZ7T1VLC102cIn
# DATA sHrtQOrvmjTdxg77YQxy63yyxEzIcmMXVBVNRSaz8B7c++rNyFcy23og+Cpkg2QB/wBgLyKPteQ2y7bBqMmhEg0lKWDewXsbTxOV
# DATA HyrgiPLh9n4cdViSmlXaAFCQLKUBKmZi7ABSayM+6ca7U5ZP6TnWfys0EeUAl0mZjjMW1DPC1XFXZmHQoRsM4o40bhQeXzZl5enD
# DATA c3G3C5+6LjutYS1lmPNG0xZZKNZzrD/HjTDowALyxlyHpbLS2MXwYn6lBxI7DTpkaSfUJtcl8QHQ4AruNcEgYiURhDJ5IfUMEbS9
# DATA qLujtI7o+e603z9UvBUVU3bjJFxRJd2DDKmQlQWlTzjoxUodkTpI7ASlIh730A6lwNDHzyNqxTB9/uxpRwtztvTGatDOdH6uTeeT
# DATA ssKesjq0ved/PSzsIUYCDbtko0rq+3pa2NVRk34mJFWPI0ik+/41y+s8oWJZhezzZorNK44vRYop9xureaNQeRcaGUFSIxIxa+K+
# DATA 7Q4NR7oTu/Uua5cIV4ymKqxPLJMmeh/9jntej1LLGb0HJLOHsMuFRkb1Jr1XZiawaWV3egwLL4IU2aG66XrcX9U8xV6GnYvqy1OL
# DATA YJmDcS0mBK5YQ3Je0B+HBcYyxKMxanQSmmYmCs6Bma7KNhsy7Ae4i+zcjLeVbG6IFtta6Gxp8xRScmrKouTawF1YZ1uw9Z43Ky/F
# DATA mh2ELSV+bVPN/tfZN7N/zR/9/ewHpow9mX0/+yPTxejT0d8dfT77yiaMHX2JK4uAs/8Tl2df08PfMKLsG4++fEUXn9Dl70Emm33t
# DATA 8T1/YsbZP8l9R39QILOvQFKjF3xJ//5Bgcw4Pl8hTkf/AAYa887+OPuBfqD7/+zYZs+KLSuNHA1Pi6/zkpUhb2IdiOZwoi7Ok7eY
# DATA gpug1SOO1Mrfg8oiM+TFexTvs5cnGKdeJYuEiOaxFmX25nw0HM7MtmnTjuKyaWZLCubiiGbiU0kWXq6uz98uOwjM3ffDhEagtgzY
# DATA XEjnjDYT95Lo+cO1Igt/TC1wYLONCu/cuWa3PUvvPJ0ZmBrAi8YQ0pn2mcLROsTfOE2h3HOgnkgExc65c+89ul80zXOaU6H3uxiI
# DATA Cds/+4AXe3Sxv8Az27BmrrZxFpvd06KbbZgUxzlz1sBprQGNNTudEfBCOLUu0QC4iPF/o+H/ZKP/JQ7+Uj8XcsJCnT2VFnQRZLOF
# DATA RDLdjLIqWYwWGGeyrOxR9URNvSGgp5z35sOH9x7k1MFStTLMJcN7RsdkP/DKDicDIzScEilNaazKUnsedJ7qMXdTvJmpCh7lNZTB
# DATA sgYAUha1gTlLjYAs4Gw0DjvwjWSNAtsYyHEzRWfhwcAYtpV5wFYBOFRiHgpyiuOf0GtSuhk7VZLDhI9Sqntajm/m+GaOb3ahfLPN
# DATA xpqNJj4nMpAv1+I/jcF/bva+w5457JnDnjnsmcOeOeyZw5457JnDnjnsmcOeOeyZw5457JnDnjnsmcOeOeyZw5457JnDnjnsmcOe
# DATA OeyZw5457JnDnjns2dXBnjUrzVrttNizcrfebT1D2LOF9eeN0GecuSrzmBImtK1KKXNYzK+VsrleFpaTZHsjk3GdRlgNu3P4pnKj
# DATA WhVU1zy+qSJZbMVD3i3xEPZVGo/y/KG1UhqNyjy2bhkvrGbxwvxmwzCoMoS0n1Y6Db9eXqw5jQpVnUZP6pyVvKDWaraDpfy0dckr
# DATA CSntgpJXsmheGyePHjq35JWF8XVBySurp0+UPHroTMkrl0pXopGUy42LayTlmn+GRlJuFM/cSOzknXsjySTvxI0EyTtrI7GTd+6N
# DATA JJO8EzcSJO+sjaTqN65EI6mWKxfXSCgWZ2gk1XrtzI3ETt65N5JM8k7cSJC8szYSO3nn3kgyyTtxI0HyTtdIbGBrseFVqtX9Sq1X
# DATA blb285XaIO83a16ltl8+DqC6uhGchobJlq6hYbLRbNEwy61aqVE9DQ2zGAZd36Jhlmtho2JomK12u9NpWzRMvyo/XywNU23mldmd
# DATA 5exRy26Gj8kTdjLRbadak9fYl2ybyISK+eviPfNbFRaXzBq8ZFZoYKuMLJplQlUL5mtDrvHqWfYxPQtcvtkwvZtmk3vjYJBZozsu
# DATA ueqZJcvzizfolfqFPF+8O/UirtohKS/ypYjEFbAQCJYaFlGfqtpllwuazSY8MCeDd7LHaEmq2G244Hte3C60kvvpaJ2O1ulonY7W
# DATA 6WidjtbpaJ2O1ulonY7W6WidjtbpaJ3nQOtcRHPuRS0FUMTqHExPBcfUDCq6ct0vVhrVeu1mZs6iHuPDw3hMIw7JMJ+OcOWajydL
# DATA lZuKjXlXHWOHfsBw0usfGs4VIxIpJlSvXsf+/u0SYxHfiF4VpOLbOGcup5RH/WniQbDZUy/iZ1WUVj1/2ytVf2belgrtyLyU8mA/
# DATA ZFTnNsXh51jj31kWks0ytM6ZOkEYJwiTEYRZPHTs1GGcOszp1WFWKilfpGqM7qwhByHtBcXFSg7YaMM7bywJmaujY3YZQEMZKhn0
# DATA IQMZq3Dw1WNAgvrJTDefZJBtcCMsBQn6FkeQbyrqOw1OcDVN0AznYAmqzwibBUtGGBR1Erztv41ePQ6IaAVnkmJfM6mpHp+W0gmS
# DATA IdYGegB4RcUk2H7n+Pjq50xkzQUrpptl+oYx1XYQt1MIJUJyJLVbqOsaReFx1SUNJAVPppdM1OvHxby2JtYrIX+mC9BTJh4PVSE/
# DATA 89C/ZaQ/YyGGpvdDz0R1TFge3Dw6Rl4HtgEXaTDgOQAvz7AgjJprtmlSxWrRDDXB3kia3uS8gx5VPjIOx3uhFZrK3W6X+trWdAzf
# DATA Bp6jydU4hEJTNNECP8pfLTOPhGW5WYmJqtShGMisg2nXs4J3Jx6wW4y6vpwS6xl2jP5TKrqkJnMdeSIYK12k1JZJIbMDitd0zL5V
# DATA JT60ATXweVOKccwTNxFYMRFwNv8LYfOflHRyVZQi7Z0S65Enb0Q8YopaIq9HQyRuyKo91LYG4Vr2ydOTl3y21NWOU5ee2+NxEeCT
# DATA RQHN84afLNMhXQpAyZSd3hIjFXkZ4O912PPaRFh6B6t6rr3jVTGtjaFxQrlvRf5jXGXEgoMAiYjGZzCRMlfm5iY4zAfptFvjFd98
# DATA +M7bOe/Ogwc5NQ5Le+FhQWm5A2Ip8yIRWhxBJTTQSqqs1EilYGQ/oySdN2iwHTfwaIJhew1R8YF0BrLhbT0s8rYVCVWJdYpuQwl0
# DATA qORROXacIEpYJwTNLxy2oQg6DCl+So81R7WXqmtPL7OJPGtWlXUtmjPbgRwTdS04K9a0jraCKbLBrQ4YhuLPEBgpzH7RvmcDenyo
# DATA JDFVLAvePc2pQcx5dUx3ZIHXDaL+dLyOZnlfgsHC1Sqe5Qtkgdv9tbPBnQ2+1AZXlcR54p0nPmPdrTTer45+O9dpjNQpzjnwxFNo
# DATA PPDiq4kSbNyLeZDMio9rF/o8/Ww6Ak6w4P0Se8QPDaKF7uhM2xCRGWAsNtLGxt/ORGO2dzYWck91C6R54uutl7Xh9wDHvLlhQ78i
# DATA UQBsmXGovuDl68ZKnEjvPRnjowhz41VtcdaTvTGOaQymht1besN7MqZ3QW1eccv7MNmQStHiZrFp3Hod77yu3y+D0Xw0lKGqDDhj
# DATA 8fCbOrdeU5sTuQbnPAwrXer7Yyozxn5SVZt0+E41RuQ8GYxzWmobnDtgipOehNtR0VoRj3eCIdWpjm0LmsjcTiXw536XKNimm7G/
# DATA qETHIcS7efFAW17HR+SX0XgyhaI6S4lbcVAFzGYe11aWlOc+ZRz3TWR+MWJFFXMDVfJwwirpIx48KYP6fV3VEys+11VBXVeVbgWX
# DATA fj32+4G289K8F5Mv6Axo0NeznJTto5XEFak96cXTfofbpZizQ1h+2HiOqZWoq0sBFzy2L8kC7seHAw6C7HPwrAOIw1sy9GDRfxy3
# DATA eOBUEvPTIbMQVUjrgODD+EDplWvTOZj0dPTfH7OcPdV7j8VNxNnN6y3ab8xOZ7LGKZhAe5vRS1Fnx/fgB2akpjYukFCALOrbeWIE
# DATA Uv0QDnYazsOhvrejWI/p2uC6xLwjrmiVnkDE8+FXN+595VlHxPR6RspV6IX9kerPZMHT6otYBp8GyjgDVRiFwSOUsPSYqHtYs+yE
# DATA A7zAnmEpsAKFIvNBxsKjFdhTM2XH2OBzs/6J+hkNNmSIP1+2/WefffjZB8Otl370vP9HWR/2P0KHEQ2ngKqODs/9HVi7rFUqP1Lr
# DATA xnP/+sVqtfSjYvrfj4q+Xy/WfuQVLyMDpmhz9PofvZj//eQnP7k/FUJEmzqQqMPjDCrFVsJ7kfOM/UgriHfn7beo1+BlTmrfcb/D
# DATA S/j0QIHCekmkUsi23ePDNvr7x2Qf6s9x8hKPXuj0+1HLU5fv0Vd9y9g8mExbyj+jr+BIFoYD/X1KpstLL71///a9e3fvYwP11tbW
# DATA S3zG5iW1wbIr+6rZ2bRNk8lOeKObbO3wbkacDNkCg+869YrXQfW93u5HNIPZuvmSbLXuJgXkA9x8Dw6H7W08lPO2aL7e2LJ2oG6x
# DATA UyiP0PNpbm3t7Gj/UiF8HE22/Z2bL83v+8xGjc+RfaQeojdQ73gw5DenAYVt5FbO+5WKzPJ3f5h7yfO8TydyiuSGz9sdcoPg8avT
# DATA LvY++rVyo5J7RFbmg2hvGPRvbD14642/fevtt7dyyaQTxTd+tUXXaXjYym2NohH+Ud8//GxHZY/amBqOxzT0/OY3eqNqwgHaF3ix
# DATA XDa+rs4S2UO8mzmtpZ/vYCyYxOpYhcp/HQ1+8BUuqEN+CQ5G4fU/lsNDhSh5EHTDt8gu2sMhBdxeQH7dwUr2Du6cu+a97BWXXb7F
# DATA p22WpkFfUXE9gCGzreI7/0a6Pz21NR+U99lLqMQvvURTaLgpP2K60XY0TEY0Cn8khc6T/50bKGJkAa+g4xJsAP5QYGsiwRRqeyu/
# DATA tYMf+uFwWx6khFT9Eq7hyXFYwH4C3ka8Pd761e38/xzkf13MNz8qXL/xH/IfXtvKvhD/jQNM5X6JhN1F8W9vvTXcx2kfqyfhZ7Z2
# DATA +Bk1EO9yS88kZkcnQm7hyrJNNX/yEU7qUkwr3s89bOhV/6yPA4frhY/bZOsmMpFUMYC9Oe6gN0B/VODdD9vqnag6H2F/9fbOTiZP
# DATA E4rpJBi2URX58ZyH0wMmO9XVHap2nr9R7qiprsKYhmMVO319V8fzV8UP5Qd9I/Z8y018KHHrrQ4Vy5Z6PBzuR+N4OFB7w+37aDrX
# DATA jfbo3k8/25Erd4f7ciTITup8JQjyXaoBH35aq3xGN5tY7OhKY2WN9fK57LF+2VGN5yyZhNPQcsCFv2KyLp1GNLRzIH3FYjHy/Tkc
# DATA veVIbpGdh6clGL4wnr/wuFicu7S7pfasyLX0fcuT9d4wmY4wXNHswoqmShT+49OeH1HKpKfgHYPb9Jqc5+/MJ2Z5a/3oQ6vZfvhz
# DATA ehKnVo+Lmc5wu/rQc1bMOMsLNDyGw446gGra63SwjULGLQWabFD3xuf8UPZYh6Ds4adR8qVqbYPme9eKxrIm/FOsLcGx4Q0Ux+u1
# DATA uP0Ip2vwD1U+enB8yNOnnMyX21wfcZIBBYdOWWB6ZPoXVJDYgUV9r6LlwZbBnJbpfWqR6KbQz+CS0jN/+KBZMhTTxaQXYP+VNFfT
# DATA ++1SZIchXxRHljJdCg9D2C7B+PA1FhaMx4csbBc93t2iFw+D9hQHys1Ijs6bpqodfXOagVRqHykrhntVc8uOd93bsmuaeUT7zGN0
# DATA J3FSACFsW4eTw5VffPT+/V+8+/Z/8n4j3+7cv3v7of5y93+683bOK8ZAepgwOXX0c7fDoaWvoO7pQCJPzS0MBtnaKNfUQIl2WPiY
# DATA Cm5bVZlr3DTTl0zshHNGK57armUlFqjAtn+VuQ3/bXW4lqC7lKfwKS/uXXw0uV5Ic30Xh71gXRbwV4UGpF74OLcYdD6vqgSHrvur
# DATA G3jafOO3GXNaXk7T7HxnHI92b8PiWhZuopdoyD7dHcb0noM8Zr4RQDKJhEIll0fJbXGPZgpyZ2mAiCVVETypbV4dim41+A4zRQ/4
# DATA +BlflIGdDfbDHJwFk+k4/Ei2UO4+HE/VwWv9UazP3XIxJ+umfH0nW5BWi1GFqo0o+KlG29nbNxuudJhzPeDKFrpZN8mWmBexT2xi
# DATA 95JiXyiLfr4+WtWPjTLJ9GAyCdo9O64fLpbasv82zXN/baark3lZA3vz/P6g86mfq4plwDY07M7hZFt9U3byjRPkrTXJlEgtZC/L
# DATA AaQvMb92seWjP9c9ULRNxi5GY00RjQdSPjSMtcNs8XiSTbvW06/d/eW777399rElR0/SLGnZk2l5VXVxvQ4Bhx01A8BItK2qMU+K
# DATA 0HPrGXbh9niPvfr3+BdVdHIbzvJ9FKjfaQ6QV0Y3pUnvvbAqxqpn2IRf+gTdBltMPcj/4NFERSLTYfO5je10MoP7Cio+OU++8QRD
# DATA WbOPgeH07vI/EGI1Af1UjfjXX3vV42lnwmhQ1dXaDuuC9wsM2oHH6B4Pu5eG8FK2PRqfghEZNXOGyAN27t/FLGzr3Rj7uNMa2TY+
# DATA 9BZf70bjQdjZQhlRRfvoI5gDH5H9tuttffQRSuyjj7Yk0lJ8V9SVOMYp9kF4EW6/zfx/pXqJfp3z/xWLvu/8f5fx309/fH2ajK+3
# DATA ouF1Mh280eGkFw/LL/3kJz9h4Q7h1WLxRRbGsMaAFV8sV8SjUENv9Qau+9qM8ni21e9Tt7DGK4hlilpFf8OeJv25FyTwDeqvEfTB
# DATA xpYT8PT+RFlBNF9700nUN994DmG+Jf3VXkjKD+OQDMa2P3LePznpjQWGZy5Qe8s4Lzn203GfIi+dqE4CXeN5IPUxvI7iyUR+Ktku
# DATA o2c6kKoRgvL7tt3Xwbqm6Y/XOuQiMgXDRjtWVMbhx6FaCkTeyAQ04XLT731vtDcOOuEvIXygX7wYFzNEUTbJyIUNZds0TUpSz5H0
# DATA tEsSom9Tj7KMD4pUPyeDv+W44QkP32E5b3gSig2iW7yhamtHhyeTjBG7TZUHABt+dmUmI++Y4GDMRM+lOGg905WfClHyUXI4wH6Z
# DATA bcuu5GRuzf777Btv9qfZV7O/zp4cfXH0u9nX9Pmb2V+8o7+jD3+efecd/cPsm6PP6dqfvKMvZk9mf6Fbfph9R7fjhy9m3x59efRf
# DATA 6Cd++jt8veFhHgHLXmKghkcVHTn3WBjAqN+WL4myAXk++1FsW368dLqr/SXdVT6RkEwPyefOdDBK9G/hEOucHwVJO4rEPsGWM4y1
# DATA uyU9WROfTCfHk2NWd/r/2Xv35raOK1/0/M1Pse3kzgYkYPOll6HADiXRNscSxUtSdjIUgwKJTRIRCCAAKIlDY8qJJ5OcG1dyM5W6
# DATA dWuqZuakzv0AsmIlimM7X0H6CveT3F6P7l792ACo2JlzaybnjEXs3bufq1evXo/f4gvv8QNgH31zy83sNVeJFqr3dWdEEfnBu2JC
# DATA I+pqCd1yFxxM84/gBlnH22PR1RNq2j9SFFDiSyh0s9srlYksysX3VJjF6OuDzgkg0QTNgJuy34ot1QPzAiYi06BVtM5S56PK4IS+
# DATA poQLdUNzR2Ku/I2DlrjRO/PJ1/rNW/Jaf2ttc/Xm9t3N77tdDq7Zzjhka+53URmcv8U08ZFvg29osLDzMiTgIU5KOVi7ky7uQXzJ
# DATA G5xsy6ygMmpx0E4xIhuooJYLFN6lt2pWebbr/Kruni1UriyOxfvyW/ez8kV+sHu2VLmyDPcg2bRgC//zxedq+/9ebfKfAIP4TO34
# DATA LxQL+DJ58Slyghd/VizhK/XyK1UQuMGTinqmnnyknj1JXjyHEh+rv58bNTayQlIUdgAOpaQnQR1UxiOyAceH3r2gMhNTyVc6T3fJ
# DATA Fe+k4DE6rM3PA+/heTUVwFafb/bb86qtdDc+zwuXF4Jp+D9ffAasT3G5J8D8FEOk4amRqjlBlqnG/xzeAUP8OU7GFzBf6ueLL198
# DATA qVjiM6PrVtdU1AM72tJK6uizF5Pv1FkHjcXL8Htp2vpAb57D6jyHhqH9p9DNJ7N237J4Ogte/urlT4Ctm8VjHYHQYKP2hTTY2FGp
# DATA 3xshRg/+G1zO1TjpBROBY/Exa+jtHqfKnWu1XVmdnq1TusBLXW1sKV95If8orvYa68ffkjs/mN+9WC6pzThv917W+IeqenqhPP9W
# DATA ysreQD1OFYIbXxdAnQ5Rmaxm9yzN4GKfZemYPIDtK/xkZ2lXU5KatfKUofvjrTlbm4gHIz+qlnYS/A4288tfv/iiYjmA3u2485+o
# DATA wk+gIlVMcYYXT4EHMH9Qleu5/tPLTxSFfQXkCZSrfv9KzCoBGcZ2Mo11cRd2sh63nEL4st1lQp08CVP2Ak7In9TWUkue4KD+wMKO
# DATA 6vHLT5SUI3vMiig2NACyoeR29DbG5mhY5+N059r6ZlknD5eHAlyXVIBTODGWhl9oz1JFYDMiYfIKwFeGwQItK7KE52j+UMXw33o9
# DATA 5NAH+iUXHoaH0m9pGC8/jqzaly8/VnOCZAzH0mdIW5/Qvo2fX3g6XXfeKTJWE/aMJhKqDkj25ScJlYCHhhJ4ubHbsdVWt9TSqPcg
# DATA 77rrW2zAVuzifjb5t+IKskpfpKeefwycXY1sZWOtajfjDATBIyqlKxsbjY27m9v15YXFhfvdzdU76ysfrLy/2thYWV+93bi3ebvO
# DATA aWxQOn7UfJjXlgH3oZs6uzC1X6rONLbvvre6jsYKHASJ4mvr26ub6yu3G3/7wXZja/Xm5uo2FuH7b4ZFG0f549IySO9u/fe725v3
# DATA trYbG5t3v/f9+uL97p2Vzb+7sbLeuL36zsrN7zdur62/11hdX7lxe/VWHbFm0VBDqwU3V18Ki60Q6upZgwz3G4a21QIaHt6gMmSp
# DATA Qv26cvny8uVgif6deKdlNkSaL39BFKYoWNUFL+l7d1FsA7r35BCM6rxZRsES4Y4hJhAWlyZIg4qi4EBUXQYh4XNFOF+qfj8DnvPF
# DATA y1+xMMhvnmhdS0Tw4/4KE1/JWuhrrqhxNg6N5abwJBcBXI2dXUc+B9N33OyNJux9A083yZBtu7ejvtpFMDv8rpDla7fWBhvbSsK2
# DATA 1s/zwVDdcR7mg0Fb3enT1OpCCEUSVR/actsDz+L2PgUWIH6F8ZnVPDTZy8GBmLQgKKSAOrjuzxo4vYYzt07t3AErmhFIqQI4kdU3
# DATA qXvj4X6jds38eC0sG5xcf0Amq84lRTmK5zwjkv/1i98gZ4VHwGuBFX8Gqgi1FZQAApVWdemXv3RYtXMc4yJQH/Apz98wnAce8VY+
# DATA AhP6MDIZQ6IlpkTeTLrC8FxOUGj8EuWaP0LnQHrwDpUveUDwj/rNfgAgZsI+UhteyRfqgIOPVHVwWsGEPbNLEp93duso7tssM89H
# DATA weeqL7+kc4M7EQyLTmB/AVgU150oA+UsBhe1Lmi82oC6awoqPhZc4g1R141GsRTnGzvprZXtlRsrW6twGqW75Ux/K40ypffyU9TZ
# DATA VZJA++i1Z6yrvOL6VfSgVWsFZPonXDlg3cgMn5EAAjIaPLSyNC2okiwV6/xD4nTcylbcD/2nuS6biwfeIgWDBF4C6488xdmm8MT4
# DATA XeGKeLsAH3MV9AQCcXK5GzbJnUSVaw9xQkA753k1kM3JGqW1sRksbXlxW+tqeGL7wlhIoaSkabTsw6hKovzse7actQnJMzCw4vQW
# DATA 7pjCIaHxsNNG+B81+/inXhoKwIIn2GHde+rZCn2kD6ayp8bEz0iNOY41BsZNUMWV/GlDn660nHXoig33P90f99BiOwT1mxwuRP8w
# DATA TYCuSgxHPcfBpGsbK1QBXETf6fT2mp21jYdX9EOv12pwhobV53rGWLo3j3WXwolnCgeocg7oZSUjJCUol3E6NHlJxTJeYKBIdtJV
# DATA Qnfpgq6IbAPg4wVHGu8fVBhjccm7uCZUJBQrg+wujh9WyCR/TIoxdU/4HJXmz6PHA76gU+C6lqOeIov9BK93kkMkpJ94JrRq4kBw
# DATA tr2ekdghwTPw6ic0dFBNxa9Bfi06HQq4mzgHdLckp+VuvzKjdTurylEBM23P4C4oDq4sefEbOnmfYtd/ji/+yGP9A6/qH3El8P5y
# DATA E24YZlzrq9sf3N18z5OXYlOs03X0eLz8e4jOlSUuXgbfWRIc90mEbsgTzxPsWSge4nEVtGRlltBgAhFZ5eALEtALP0L/2Npc4DV0
# DATA Nna4t9EKRkTt0KsVSxPrC/kAr/0/J3gPp+vpM2PIla6fjsrG3KJQkvoI77zPk/dWv19/f+X2vVWtJ1EPPE8dvAmY/NfyUkD6Soih
# DATA x/y6cDGIOhupGiYMI9rzL9HI9hkKW1+RVuLHeFEXlyvWzZI2By5ef0xnuJSgq6seDbE7x23Mva/Ynk6cYO+aqv78P/jah9pSmlqx
# DATA XvjUG4D6+qfm4q096lXPpOFUx1RYg+rcRL9ox3ubL9+ua7u4yYKQC9P4B2RxP9M6ooCPET+GMX1FQ1eD+lXkVmu3LVjKGsOj5tLl
# DATA K3I0rfYhRDPWtYdAxkXK1stW2IXREpYO9uJ2QNhk+0cn3QewyVCM7jSP91rNmrboYS4GEXdQriR7qa9Ppx5lFKNcwvqccfH7o/wx
# DATA /WVsNRSJ2oCBqCPVeu7y5b3XG4VevWw161CyEmJ5fZJbUWcLTs0wErAH4xndB5M1fKB+wgnWt5bErXdX1Mxt3buzZbkuaBn7jpV7
# DATA hggR0qBRzWXbGezmTAoQJBprJEfrCRL6U9qjRFBqI5jDmkyxMNx5OQ6IhiAfYod8yhfTJEkvUg8vosO/10u9Jg8RjaBBS2PnvUKn
# DATA SBeM3SlFx01fJnQQ14KUuV8Meo9QFAz6Lr0YyqQ2QUdoKXUXmkrUOjSrB+j7Wk6Skrc6ZXDf6z0qNpRoMwCK8dDtqERTuHKaSX0l
# DATA ZBg8Llht/PKncIJ8rLjWF4LdYlLGOs7gfMwOgVbgGCnqF0zW6mnALIDAtZ0jOpZ/8XvJEhr1EhT9k6iwSL0iRofTiAK2HpvmCgx6
# DATA pc576y2eURx2Bm4X7CU8yv2H2tV7aJ6wbOMUNNKKIVlUOxHVSqmD+oFdTLUCDF0+tJG141SCzgeg0vJ39L3ugy5E6xvYV/4i9YKL
# DATA eNzfqfskJsgLVe16MdwVgEd6Begs95UmOGn6pKP9Fc5jOT49ODKO0YdP8G4ohlI8/HWEO4FX3AGah9Rdbn0+pDo5fBVyRwxKbWKY
# DATA beTegNaA8TRY0Y5eXkSYS3fL5XiVYrgehZTtfS36JR4FWlEAPdiRISM8bUBnB23VswG68HLVuxT9Ca0i29fuGjZ4jrvEY+BuOSth
# DATA vimiygnfCpbYbR+QSCAmYpYv/dkAHccOZxFJyRCHaWnwEkKN7FDSERo9lccx5K101+Gu+gOiIyAOVAVt9ih/oC9DuMPGOF4kgeqA
# DATA P/Bod7YN9f/wgcos+R8V5/qdEorVVfnlP1kuRqpKxczxrqykM3UdBdE04OPIAw2HJNHZvWL1nVPQNYEwt8eD0g0ikyy9uTfsdSCf
# DATA mpgg/tLUOw8P5mY6JJRE3us8xExBw8Yg7zRH7Yd5Y9STcVIgCDhl0aQahlo5In3VSCsT5PlfsEBsHQBJiH8KFlacWVRkgPUeL+Mv
# DATA fgfnDt1anuB8PxVmRD1YvWmQWYXH4fQO49H1K1W3uq3jHf/HwE6LO+yK6e5czTEFdPOT0aAJQBJECVojoeRagyUDKEIw/9Y2A2iC
# DATA h10I8aU8Sp3maT4YJpDJNWkejADHvNfFBLLoJ3qdwVooCJ3QVkxDxlITc7Cx/E2fmPq77LR53JFHqX1BzykspFr4XeF79Xo3JGKL
# DATA rDOfGL26vxEKlzjiexrVr3Jr7r4UC2GvgYKyUJeIKzSl9sBDkFcfQ0FUR73wbcWfrrnx2zguex+FDXeWavSktJacja0mRNsc7m5N
# DATA Mjm4vUDvVH9m+XWhZPsEJdrnuDtBqjVu7lrnh9IGbJOfsqPIF6BmeGqMPGygeFrAb8nSRtf3z1DnRmpL5MXPHEWE6wljFytmF2XQ
# DATA Ir3zgnskS2XxK4o4PKncpJNzzrk58PkWO8Kxk8m3Eka1JVwmBhpqd6vo7Gqml7G91H3+IYEo9Totg9qE5DTnn6nTnLCjlxQQ6lHt
# DATA 8I+gUH75E92BanC3pOh7LU/oVtmF2u5fnlEspCcvIm7upGbOwZ5mOSePilpzSoGsCbKhbcz1irCoA0YeQf+I5eXZZ8M5dornQqsa
# DATA BC/VMpHXA9u08aIvZD8kOcFjKTZZJaGjXAslrdoM0YmajI24jf4mCGPhiHnFytIpjhqFU2a8lDUStdlbbsv+IHT5qDQjX8avvboE
# DATA 3lSoJXrjz9d5LsHhIGe4+bpraXqO2g3Mv6TOBsTxzks6SEMEcnYs1gCbkIz6WK8dqP7hOiStTWd4gh2wMFdJGgCmoNU7Y5wUKFag
# DATA k/qNGvGnaPogo9ET7aaahOLT01AbpROCusRrNvcMlwCM+iQrrSYXCOAvvAnI3WG/jZKO+zpOPLYMzpTe2mGXo8qUDTt8cQ3WHaZg
# DATA SR3rg5/kBLRNMNonx1InJGcSWavommuM1wWnsc7Ze8w+PwBw2FQzd6RETVuP7OSgfdxEH+piAUt0j4t7N0RdCVsSJ9PvK8w6YBs2
# DATA u8kJK2f0cYtM1/US0Axd9ply9/jL7cZH0WakZ3JwxRFTQHZu5BL/Y+9erzkyclz3fF9ED4kdYgAAltH/zm2IdNO2fa0FX797a7Wx
# DATA tb2yvWriYdZWt3DHMhNFeCA4YbkzdlyoZC9irlOWh/I2uamAU6slDjifNociPTj2aWOj8s2XIk6Mw2WO20MAq3ajwkjVN4wbGPl7
# DATA cyHx+AbHKsFEevYY7pUGhTHReNIOEk4dqfWjg6/jDPxNstC7evWqvRGbWZYB4ps5oUgwcnD+sN07GSZrd1beWa0kJ0NKjAD+gI9y
# DATA kS66O2Ldn9osfUDDFDUS0l3yo5PeqJn8UJEEHOy4kI8wLnyQq6k9yTH6vI2oRZC9q8W3WAzLOOnbcHMORiQWUPF2HroT7rp7VN/P
# DATA 3JJSO+hOJt6kZ78B6oMUv1KLyT0rWiAsVwnubMaHttPsNghYEvTKDZbmSzS0Cs0yxPzvH7UxDbxw5WTMEWYIrTqQtFYc8A+homxQ
# DATA lfhCqhXo9mBzTWgPKhPyqrYhUIFgNY/agNOGa/qoOWhZfQLYfotVwqRWx2ATHs6kcoHg8c/ogiEVPn8i6yhFij3RRt4EpbRn6vL5
# DATA MXnGeFoi9BOx6vFfFvgUehZfnmyNhOVAyMWQ4hQfpmTPwISHHwIs1of3vx2BhpPe845zCakWoV/PX/yBrNighFISNRqSPo5MBV9Y
# DATA 4OKNESSxoT2kwGTM926Wih8Wjp7fu+OPealfLL1Vu5/Rn+WzxQoF+9HXswxau3+SM9KP0XwRHyqZmcLxadpq2IG65BaMNfiC/Q3d
# DATA IyKcFP+7V5wdv5ryrAZFMvPImXKdfiPSN2OXoNMaGfDZYyZRPFdJuyXwaFD3+H4JQcEct/RMHUkQB7WzsJtcSC6Vd2qXPDENKg5m
# DATA BfYEvZk4vt+yVwRcs58gCfNyc7yRGRnojT4jbRIPHHw/Jlkgr5PeHjjF7w3HUCT1U9pMjhfyZ6zYf04B6aTx1ZRlsaCH7vaRb7iw
# DATA OgIb3gcuGUa+0Vl2/KL8fEV+UQlasNYkn05FIeGzgrkHZA+Zkzl1MjaReue6dnZP/VbYWXLCDrBBwa7NHeD3rD+EcdV0uuG1j4Y/
# DATA NTVOIXNz9T/1N64/c3ZSzjFI2ddgKfyqfHRMWlCxGLO3xd8atyOYBv3MzIAoFA5J+CEHVBpr6Rx+KY53A8Vq/xPqEH9MsZkefwoM
# DATA OM9MPKHPuSi3AvQXE3Q42w+ebJF4BVDF7uZxXpLtmyUxclpTMhEVNAIaendbTWq7q2fL3y3ynalUPTe9LJjlYD7/Tc0PTYHxfv0T
# DATA BhZ+GkRyfIUs6WP8709ePGUZ57xz2e+jV8UOJTth3/R63fYcHfcCmzdThBPJDvRHFVry49+GsAXFFVIbfxPMzf9QQ/oUgyufvPzl
# DATA y//OzFvPjw5piGrd/kxxLaoClhrAdfonSLEfq5qehWLU5ybmhQFe6gVRY+xiv7HBAYMCXJYFheUlrX+mqlDtfGnhjSt6VvaPiG6w
# DATA HfKvI7vbfURWu49eKwinuhvOyj87Iy4giqg2+zmefOiMiA/EGIr09uxiMUE5b3TfhZco9o504uqirhu7UVgCUkai5n5Jcj52SZui
# DATA s/xXEaXri9h6Xr5kOvso0GMGrEurMo1uS2cG4LHTc2f42LFKcDsa5qvg5LuBaJLlsrH+o3wGohg4TWcAevQgPx2Wdi5wPdzErvwk
# DATA yx+PQBU8m31Z+/JJ9btnvTAXaai9FribzWxcn+HgCFXH8UA701Ot9z4j0wi6oZL1DzzCSJlfi/i6BZ03Hsqa5UOqd5wIx/6cZooP
# DATA pHZudKomCrvxL9lAofRXOXa2GFcj17/W7gsqTZ9qlFLCoHZnVfsrk5yOxUlpOcEDn0Zs3e5nAn8+j+UHF9SA7RbaeBGrJbrIE1xg
# DATA TGdxlaTVVzq4WM8YGqyzklabIz214pTv7j5qtPzN7gS7A5QMBUEt1ge8aL4cj7Nval8o/sGumIA9l7XyvA9/sKJKeApagQpO9rSi
# DATA uTxHi4N2+LV68LDIFafAP+BX2kn+SzSrweGOyBQJxEqpOfsdOONguKgNEX/5sT7aJUaCEAYjTjBxqU1v/rqelR27wXdx7Ba0Ir61
# DATA uHgQFOMGoEhR5Qtjlig67R1xu4hW8oODHBWEqvMlrTmcxq5mGZGpeNKYivU98OOPejwo5xkf1sLVt3eLJ0XDRdBqWFvTPRogPXfi
# DATA rMMQJCoUxCA59cJYS5HofZehc3EPEcCZTipCvWv3rNUm47UAo2ZOobSpJOAqpCJM48Gm9TpeUQqZ9zmuHagi+YIiUoDYbLQTR6px
# DATA yE0M1EPACIf7TjMsl76ivlSDXNF/GwRQIF5vRTl7ho4o5cX4Li7GzsJuNjBoRfikumjwi2q6jFwO0RaiIalfo8MBAYnrv3/EcOit
# DATA Nj5WawrJAAATXMkoj9FRrtlq4RMlkOUH7Qdp1Dr54t8Ldy5s9p8r6gfB9GcYq6XW53OKAtUaqoR20HPYKLhFMAANyiGY1kfoQflL
# DATA eWf6WCwMr8MOTyBEcuFffoGs3+uX0r2TdgcSaaARQdh8to/aQ2YhgBMCJoQewtWBixMmBzAuHvB60O91yMQNJ6aWFUR9A8iHmneB
# DATA PgiYmG1QkFegq3oEEJwdCN5RFXYx8YGJHwO4YnUgZuEIJcQ/jPPswoVYwKMvfdkEFHCGiutSjS9vBpQwBf1++u1v69hkQ6LylIlx
# DATA XXl+GG0HdEqYpWQXw4rxJr8b6zOnAlFlCeZK1sNOpvSZGzeLinE6KYQ6nMQC3bvYd3NuQL2Qk8NOh6HymnMVHr1RxlA8URPWMjwj
# DATA nML/i50QZu0K59yYHAfIHXXJtfWt7ZX1m6uN7e9vrMKyAjdTOwQZGeH09ghsf/8ob5108kE69rWG9L/SXq/XmUJ6zIVJEnbmU/Pn
# DATA ej0pqsLwoHJBB8TMq/lg3Si0pH6JTUi7kNrShF92DlueJ9AjfI3HrhFybGztEzLg/QFx6p4psfQ5hwc73lOTD1+CtcVtcTFJr4e2
# DATA kVDr6gSPkpnMONM+LTajGv91Yw12XbRCflATmW9QpoxwF4+GO+bIdojY6s+EfAlfONoyeDCzqmy64PlVTPB8FsekQTPz5xyjP0W4
# DATA nsC6p7H/KYycrmL7nSbdxZwWJ7IGNaPmO8nQMU8sv4jtodcQCCcutkyeo6fOjUWDGYooitA2b027v4O1iQBXXNcE/gXfitE4+KWW
# DATA esDyR8B856R4j+rP3GmsJchvYof/2A2kcC/HeMuVWKYmfgoYXV07cITmvTppwyuJ1I3Wd/AyT6q/8q55aVWIdVlAZJ6KyN3CBxnh
# DATA 7QBdPTA8yi+3odg9VYplg8KCG8ToCenE6jsL6vK3fMEXG0a69+6dtvdTze8Y9XttXDV/XxpXL5kfy+rFtTeae7vOE/33IvnJmcbi
# DATA bIZQPSbCfIaBEU+S850Pz5D9PyHHiJ8BHop2BbB46p8EERI7BQsAgrAdlgydODOeErVkEaJ3jPq/5vuNoixBnpuscWIadDO9mIBO
# DATA cIIyf6uPSbOGiimryqIMUeDgVdN6Fh3tq57QqKBbvGuhFP9Zcc/qLet5Fd0KY+2LNVWLj5pwDaVrIFHwZxDUUWgJEUC8eNGM+eJL
# DATA t01Cf7w23qY/roz/jh307+vYZuwWXHI9AHCTjCfUZ0fCWXVYlh8w7Ud9xYO9Cp7CtxT/GjRvY1oDWGXbcQ8SyT3SHbCjr+BEMfoM
# DATA dASLGXJq6jxQd+dP8XjQxwfuK9a/WkzqalUG+IRQQoUrbLsPvjIyt9IwopB2Jz4IIBxanI+HnGYk5jAIjoSWJOGX5+2EwCQYwWne
# DATA DX3ItRk98QojZf4MzjtgZSs8cuNa7NDkCJ2cFg5UEiVpKLtFnwS+0q6xwczIfgBQyUpsrxVXmV34MgLAOssEfUUBNOjUxcLS51Kz
# DATA PcFsLZ3Udy5QxyzXVTLDBTtY5rpoVwrDL4XfehB9ZLKvFhsSbPxEiAEEO4KrmBKA42IDaX8GzzJCng7sIslmfrL9w6TqM/h3nDfg
# DATA KZ3DExaA/cWeQnHLJJwgRISoNwHdx+1R0ZZk80fDBRmavItfdUvMEmuBdXhRFtrgHAlcCwioNnPcbJx0yFIdRGuGQR7UKWHpxwfW
# DATA 0k8/Z2dN08z7Tw33Iqi5QupwUHWsWzpOlOuQPt2GXug/LjPwhK7jtoQlLo9FmWhzHfNKxObIPyj2MZVKTG90C6fI057WvR43u0oC
# DATA byWg9hB549hpnxoB10VIZg7/ajdy6Roek9xn9Bg8FzK5phr+pQQISN5+Hic2IWjTo/NgmP8Vdy5r3DVgGQvdri3WHlCaOgtsrYKJ
# DATA kuv5U/SyJQw18jSewDInzxrtKnM/gQpCZzwhmMSk9yAHt3S5893MvCPZcbbddQRfXcs5vNMBKBkd7BkXAi5xvgZvOp3EOhGzMdOy
# DATA OToi+Gz3GzJwRADzFd/BvTSOcT7tAKAx4XOoPm9AIFeD2JMO5CpxsAswq3OF3rtIY/SPAzPWtfDh0IbZELo9Fz+FN4MftUcyN/WG
# DATA AvC5GhtjWgSRFG55KjNNgtWlrNy9a8GTtKw+e9BmEE1nQuhwViIxmz4AlY8QZIc+DSVIgA58kx0OgkxnYJ0BIpG6UbmSictHg0FH
# DATA hjtxe+plla7Hu0XCVUiIs4WO/mcNGy2mGQobZeV2E+mhk4OluPeoCykbu83+8Kg3Co3fEvM5fdjrnBzr48a6U41O+6BiSvfa3Raa
# DATA y6jTNZlvEAz9tE61xB0aC22vFLpO/NZ+ChLhK+niEtfTtuayH+OAi+WQJmseiUqNHP0xdtlGNAzeuyb6Qeo0vFkYjd3JZcGlDZro
# DATA X6op9zsSwxWkX2VxZGlMUvqlj8HGCWUB1UFQ2pdykHfy5jDnnNW1uamOlx647JvJpYVA02ju1l1FuIP2vnEIVXu49zCnPJKKsElx
# DATA z13w3UAnZ555Y2wj1/CniV7jNsvFvdLxZhRhZmLL+EMnuszVfcFnF5PSQqWcXEhKl5IqX/zU83Iw0WhLKcngyqkxnH7YZjCElD1d
# DATA KnYwxjFF+8kEnkZzrquSg+08ah4iIinXkQ0EuHMt9YRbjaEMHk2UzEp9XguBlLmyoKuWGqav41whYmpaQusz13VR1VVWVVRLD4PH
# DATA 5bfwxVu15nHryqUPm4PjK5fUQzwnDj1QJjs7GnnUgORbfVFFYK0GL/31P+kTEHHJVu5mw7XPZeq/Unp4tD/I2j2bR2qevLrMr5DW
# DATA +NhoMIC69eY04pRp2g4UUSrqPsHGfCQsJC4uhul26MI25/nMnFmPM+ODhn9U+4Pe41PvZ5Uu9QPpoCbc20JXN+vhRk5v44AaLZrY
# DATA zF414GCB0aizOWLEHXCEZ7uDKYN1R1030PDtIrZO8u8IxkdQIWAptpISq8u13lyTkZGi4BX+65rFZLFIH2Idq0R7Gy3pNQXnlJJo
# DATA nF46fRvLTSOv1DRiyNABf9AdlDK78CTyNmkOwUHPPwGHPqQBSUo2dpp/8/EkgA6G9VLZSTrdEHC04Unr1iszdTRsPu/i70z7+qi2
# DATA 6B9G4hYdYCQRK/aKRgKUkfOEck92gDdKBNMTM89WkWt6EnknpzAO2cBHwuABg2NYv/7HVUuvPEt+xiqxRamKwCvcQRWGvUjlQjuU
# DATA pDDfD9AfuxbXZV3GACauTsHExD40pVIjmFhu3m93u2CPjpIUs3Y7rQ5j5wN+hpOrYJAc57UTw2/QPdudZbTmzWxxsXKN/Vh4VbAw
# DATA Hh4+02DH8k0htHKpOLZXuofop2V9BPIw1HWFMMODip1et6ef6EMb+kBjl0f8ONTiYcu1iMP6TART2Go5QkXnp6TJW4b650dZzUg5
# DATA B+TLRvzayZgoNJot8ATvRDLicVZA39XWetDSh1T4dtwvl6UlKUWosWbkjpBpPc7QiQOPex1p623Zdw+N1GfLRkKaEk0ZOkLco454
# DATA AjNvSX3CPGMqqLmzskakoc5ylrBq3PVxKJTOEF8xE7nGOuBM7Lno0usL9r6D21iuQW9wiIlKLH1ldAtzQV0mk7qpux25qOuX5dDt
# DATA 3d8i59oeFPJZsWhlR4qAuhV2k9eXcmB+zsSUwmFUAikkFKZSBx2FMuIwCMozdKl8ouQ+UkK4AmIpHFQlkGxCYc1tz/VOwJj9z7FF
# DATA lKWKol5phjy6MJ4G0zQq/G+A06Vr8H1e9fM3eSxhkNSg2VYrco+afZ9aRSxldn118WSkj7bOZg9Z2/47ORrX4q6uT/A7mgL1YYWd
# DATA k9C4pN8SpXjuBhrCWBqAjZeRb2MxCExmuirWUBNTSU20xsSMI/Nfu2kEFst+a3TBwFRllbqLtqQSOo8cvOvzwfsWYso3ddhkXGsa
# DATA RS1gD3iCLfgGUAlSz4HjXOgL1LkAyyPqZ2HwgjqdkufeE3g5TIXVB/ecIIb15S8hkk0nk7cYs/RGoDBZgw8TWxGagudYUjsXJqk0
# DATA pWNyl2/STxNRGAGmgUC9daQcJbUjc8HJUJ1Xe6dJ3hx02ihjMS8e0hmdN1uiuh6iPfbVHb45YgTHtqq8fZyrr45BOh4eNVu9Ry7e
# DATA bBbCLLh+o/P/kV6j81N8Rk2f/5d0GZ2B5swA2GnULoLnMzof8xh1YUklNAm7kLq7IdMBwm5dtQjsrgtvEHPTqgXQDfZaITcS+yT3
# DATA uuoO1vEzPMRIw9EW6A/d/tj6intEyx/WnxADRhRvOKg9SCVyWhG5DnRcimHKEI/CAbm/N36CIqj6KydX26/o2fmowozvlZFemKFH
# DATA DN2uwBBJDCV8FycAPOgD0XWKDZ7CGRIiCcmi8rEtbCuI1frXBI7g4x0OQc0AiwHEXM0ADcV1Q4qiOhHpfCUwcYrhUyYAQbgRgM/c
# DATA AfiyXy0KD+GId1FPCOTQE0t4eCLiwm5vcGFTsURvfmPRMl5zJbvTipTSAraCaorJyravfuLnGEaT8Yy6gDtPYzS9Uv6QCblDPI9y
# DATA 7cQ3gaVdR/Avyhunzr8/qKd/1PFzX5EM5gFp4iOLlOsk/fA9hrut/HHFSII5mgabBqF6KmxOLBvOm8m1C5ADB/8zwTHcwkahy/fz
# DATA lz/XOWA/pbGqB276WnTBAeNNBCVH586oub2sJDodRS0JU2ZwhjqYBCh5TBaVhd6VhYVx4cA91A7VJ60SRRRvb0okqHclIW+KeuCA
# DATA X474EUdzalR0eqriVBMy4gWX3Og3VE3SaUKT6XTXlAN2PeEKx5NcKaQk2tDnkgWko3NJZAJF/HQl7tadVBlTeZ524IqZNdCLUlgC
# DATA apYpCCNFLebIB/ZSEz/HfxEpONFiBd6UVpZfNSxZ3c5Amh8mwGsSSO91qm+lhEbeHICyEXOmEpo7VirqgtnPklVMIAbCgvpsiKDv
# DATA 6AnWaTGkdR8AO7ARlijQo3uUxWHWQ3lrmne73AtxOZQRtL+WG5d/2/JlVY34Xw5KhFD/s/vnG1nqa/NPinv9ixBjTv+1iv8oanPS
# DATA pjuJr+QOi1fr7jvBCEAppu/h3ZEHIiTEFglTgBoNgjFwh0UqrVZ7iLffksC2F7pNw1AY015Lu0DMEs3e2Avi5gUR0xWxIbA8Od2E
# DATA YFT+nhvouSwPhidRo6xc4TLBEf8vYYZwhDj1vNA5VIznHz3yHUhtLwxKnYo/sYnti+TlXxqtC3a1AXupxD/4BOgNHhBotassnN18
# DATA knEVoOGzCE5RjSCXdNSBpgPcg3Q+LfDlF1nvE5w5glV6Xpjkq1BiqlbtMVeAgAoPdo2Zmx+wXDrjvNBh0KAz04e2qvgNw9Yq6cmY
# DATA T/piCv1M48h9HZUlPRZA1BS4UvYVfZOTlTtTjNC8Dtjss0SoAKdPcUSVQrgacUje2XI583gL4DL0VjSvJTpuXKekFUHhYGXVkHLC
# DATA 1nU9kM8ltDFcOj/C/fwLETjDCSA8bSjqJp0eUwuN91a/H9kG/zPe8DNSNUNuW2pSXSNlPY5m4Ayhgo6bDAsgxSDBtQM5kCmT/JOJ
# DATA h9Y0W/FgAjw3Zca8dVwBaolxurOXQXJLpr930rWWEsLcip37d01tGapjF6X+0aApkAJ2dscTsl/X3DMebvbtjd6Awm766g8LwITu
# DATA 7xt3NxEiekn9L3X9XLECPglVF7pDtc+OjbNU/EhkR1bHRarighsQwkiaGk/EKECJFDf/ovOTQdnPdQoKfxNGRyn2N/GQ2MN4qZkg
# DATA DQvB05kZpd6lg8Rh48MYg7qKecPwtRi8D+HnWWl/tpksT5+4msv8ynGQL/THcP0wxsXAbBPh2EoxdkrwXgG5weNAXC5NcAAtvyrw
# DATA lseLIyCGYe9iX0xCNQzclV4VqTKKg/YN4VT+R/n/virsqMnU4gq4Yc5t0sd+Dh4Gxkz46xe/qSSMsRZVezrwTt8AdCD7LuNGd522
# DATA ivD37JWrZzwrC/ZXCWufEa9PuIAb1/WqU94+Fl+Ku6r63vC7wj4hBKDLHidj/bll5wpIRYvxhMlnu1J7hc04FdD0HNs/fvgTzPdE
# DATA Srd+KxNkVUcRMeiNlCBEfotqk9V0FTvqBwUsqz/I5CokM7xg8Av+YFxc944QRpBHwmUchBX+tFhgKcf0NyGedWSzRMExp0Yu76Dt
# DATA OxPhMfUUWB84ydRBj2DHVFByN9qgRGyK1A7qLLMQeFUjG/wB7ugRMdl4p3fPMUBtv4OF0wMitwxe54r10jD90aezXnGWhFTFMcUV
# DATA mm/5y3PO/dmFC+pRJblwwdQwDlOqV5zt6CBoqa9Lqq/9Dvr5H6kjhEQO+KsB9OaKqkMrpeqyYBvuwc4q6Sfa+jkcPqKE44S+N8wI
# DATA u+wof1xaXirPmaQIKHfF8Pq8LxSJb9zd2n5nc3WrsbGytfXB3c1bqPmnhrzoCVH43tbqJgZRiNPSvLx1w33l1+KBCx6Ic7Y2P69/
# DATA 1M50N8bftdy7tVe7fGl5ab649rc3765vN1bXbzVu3b2zsgbh++nRaNQfqrqB1OyKpBsr66u3bTHzxq9y696Nxsa9G7fXbtrCjoR1
# DATA MugMS86q2pWHrbVzrQa3rHc/WLulerZy4/aq6t3q2yv3bsPSKPHjJA8Hcmd1e3Ptpp3rZuu4jU4m+gWsWHRlly6Vg9o+WL3x7t27
# DATA 7zFBNN5dXbmF1UbpgjX1aqNC5CITsxGh3S1KBBdKz/3maJQPuhiA9wOY+EGeITx1Dju/jFFz9ezCt1NXoNN5I/nzCvYCrJHZHY+N
# DATA cvfgk5M9W54T+zVqScBgdGUHnebhsI5VTkhsi/VfrCPAqqohZFcX8ZVkDvAJMwNEgABeQBOMEZ97ufbMox/6tsyv3ABITIyk4V/9
# DATA XEnw+/X0/uB+F3BfXz+Xvx8ClhqFx3Vw7+E0UawUtScsZ5eSkOwA1A5/kI2RRTrHptNvnoJFWw0OzBAZ/A1WrWF+5VK2d+USW9n0
# DATA tGg8KIo0cjyoI1nhuG48aR+UXfgcfrfzgAUG9tBq3swHo438GHbODx+NNk72FN9+j6HqVU/Ea/ip3sAvH0mX3GHfh3UnL1jH6FCy
# DATA LyrJ9mmf/gxWRU7sZ6DyYwdIBC/WuRefYGYBUglaZLknACUDkLE/Rk/jn7x4jspq0tsihNPzeMJTpsyD141gUz8jehvf79oO1dMz
# DATA RnRVNP26ouGt1dtvb22vrtxuvLu9vbGFX6olfePSpWWm8EfN9oiATpC9lnRkW/s4752M6ksLNhJZBBhgiLxiFncQtIQuuGptW82O
# DATA kjOFZsndIaxn0h+TsknoAKc0kHcOwElQX929wvot1opfxAYf6VqsWMQdTUCrhEe8GNktfGJQORRdtg9AxMgnZCJDzABVcjgP1sL9
# DATA I1VB1lf0a7R3tpYAKQM2zULyHaeM54PwnXqyuLy4cHUpymA+RW8JcI94ApdaN4NPlFKfJDhTVYsPZCL5KDd53emNtW6zki5vHjDL
# DATA 19mFq/C/G6vvrK0nN1c3t9feXru5sr2KT7MLb+G/ShYI3qUiabiqbsthvtBMMODfhsMJBsN3cWEG0Irqx319v/HSnw+HnWxj9U4D
# DATA ht0Y9ZRYsIl/l6ATSnQolzOdBd1OFB588CVlL28wfEeDX5b2m2gehBuOmM6yU0PGuEJ4GCYfUn3vr26uvf39xvcuL7yhxAs1ZYq2
# DATA b76rJB7nSyWHtI9PjkWOYfh2+/YWxwnAnw8XG0vsAt9sKZoDIgbWkB331BSDU18JZADmFmRLOwIbUVDoO6YKARITQMa1R0fJENSG
# DATA Iz0pqrdd8B1QN5xSurh0NVtQ/28xNSexZVVqPKUliLd/XMoWK6a5qt8VyADcHKqz4FEk3zl0QE/Qo0Gz36DelFRp0jfmg4be/nUj
# DATA HEJ9ivGeDIouKookfYqh4sDA+nk+QGLZa3ebA7WWvcExH6SGasAPQZNfrfBaaNH7CTzyI3D8c2C8wHAKYS4/03lXJCKnWvAqbXjE
# DATA 5f9xWi64dVHXhzkw/E7pIH1ndVuxMNhH84vZIgg076qpqSVneobG8OymWcpast8BPwiQfNT/QWI6FCfK5aLZW1pYADbWRqUWNa/Y
# DATA 58PS5cUlrYAs7yzuAp1dWlgoniHBxeXJf3eLj30pAqyBJ5QvA+grnCViIK9hJ8/7pYxvb7QMLluRGZp5DT5C8Ow/JQLW80vK9vny
# DATA k+taW0gxSZ/oBNK4ppUoW8aM8L+nbDlgBEbhtUo6VO2mgL84wV/J3qGGbXCaUAcnuydcAFrn87Qx2u8TNc52v4VzXFcXT7OgKgQ8
# DATA nZRSLgAAUrKA23pB3RZRTtDfl8fAk67f74qiO7XabmG5NHJwR5ozfKR2Fjv9TW04GDkRpFBJnevCQZqmxBmSs7M50cpJt/24Nv+w
# DATA OZhX+37eWAfmByfdeVyIDJgLtJWgLrsBuorefq9zfe5MtTXWGg7FcnDC7W66TranYach5YtIU6OOJ1JEv2zArajg6/6g/VC9dr/V
# DATA HR0meEZkS/zvMhUBSXIp6XWvz4kh4NV0mPQODq6zZUkRxvzJcDCvOOIgpxmZPxodd+h982TUQ19E+0kOe7GB8J2XFi4l8+o/mfig
# DATA 1VI332ZLrcP3qjdJLKiCGF+9S7d5RYrDbvtAXUk6j5qnw+CrTYChGeSD6kZPXS5O4VrS3h+xf2T10VHere4PesMhP3Gq6fRIi5T8
# DATA 4B+S+ccwAeCDNK8pAs/dThtCINX51NjrtU5JNFu4bt4fDvr7DZKV6ERLlhcWht574LmT3gNrwr9q8/OT6A+7iPRHFYzH7jDUKO7f
# DATA z0pvvfYo73SqiJYxX1ajUcdq9xS8x68Hn8Bg4UgnX4/k2yeDNv5nPqmrhcLy6v+rzaJ4Eels1jbev9JYX93+4O7me2qLWgiRRrv/
# DATA 8EojB9XQMJWFb95df3vtHdCLYdtpS1En2szTvUG7RaAiebe518mhikvqBYYEOk8heSTws4qsotHrI3j/mbRcdvMRaPQzqjs7VFtF
# DATA rTg6seqK0m5zlI65KhO3fOaaA6FslUejPlmED1zAfhwvs2VtNnezu1P/WxXtbiC9xmYwjPNQhJ1a4sXpt27acD+XOxcKYDDouFvb
# DATA eHilRrkhyEtLX4WfU5I3zLzHGNQMn2qcRchu5lmwVQ8iZAL2c+6IcPkHZ2Ry4NIvd8Jvd714+15fG7v193SdlBQRyZ1VipUGwmMS
# DATA JNh5/oF2NKe8JE8ToG0xeeT/Jnx7xX4LtBwp+hgUaeqyXA7fYfo6fBdr0hvfdGu3JG8a/GIaq5jnO3AQmLrNKrTNqG746y+o3Uyh
# DATA YsTDH53kEEpBxuMTvXT4Z3RmtLMjZvxzZklD7HOBi0naABVjSIQEtj+9WNRTi/fYc8Qyphmv8v55rqMmAlc0Y36Won5BQM4zE2Fw
# DATA ngyyJjtLEbov7JpvwoViOhCF0yqTAlKW736BFjVksUU2f5p8WUeCaW6eQTZKukyBGE/hz59ovwAhxUMgdoHXHLv5PNP5SL96+VOO
# DATA n8cI+2keAM3RqAkGcR+qzPD1ckHyP/1h1MIpaiVzLgIPCDOuLuCwR/OVgJWyNamqxsWtpHwipdTWeEKuXtvzwlS9008kdHGM5Umz
# DATA Psju1EVJZHg63B+FOHH8ODhCIpZnKlloZrYNYCJGDLIJ8zBqSF4uHXgBgCLei0dQ9HEf2fd99NO9n2UX72et9tCeMpUEzTykcB1o
# DATA CE/gkgtp7JIdWpa4O9q0VJ60vWgH8UowgLsZfegcg2ku/LxpxpVGBzRLwPZgK5n+amFAkHVoDROzCVsAvLUDzh3XPQRbNhRCzsYY
# DATA Ma37MRSoLbjs/Cbmd9FWN5IR+Gk5h6B+rhZxIfxKH7NFXx8+akyuINyTujyE84+Q7E3l30kWIonP/D7YD4PeqQriM3uOvf5H259C
# DATA F2J9nMZkI5qeHTux4GoA+sbFiql5wmdyRsWX/lDDGjRBkh+NWacJZGkZaXTO9LngXAL0J/YOELQfk6kxAlEPq5YsKFlKDlQ9Gc85
# DATA Ph0RoZ79QHQ701LlBkZes2PBFyoiTM1F6DbeWJSiSJKCXHWKrJ5gdCZa956hAu9LoiFK+6jTVD9j+1/IsmJ5q805DdOpOzZXdObE
# DATA Vi8cdMW7DQa36LKwvE2+aJGzGMyZOkKc6Yp/VyoQQljaQ6YrfHdD8TEjdwTntDCjnrTGvLZOx20HNJ3RxbjmZRckRzpPZHL8hcIr
# DATA O+BSd9qHRyN9NajwcdUA9VadY3nAh3FePZ9Xlc/Dd/PQA/ArazXz4x7ld9CF89H+PF1d5uktx4XzVEAHeiej/smo1BwcnoDHk4xj
# DATA CUwq7D9J3sT8IxucdO3XgM/QV6PMG1QvKnvJyUL/yRaWxcvlYs25qH6byq8+7kPCwymymd1VoPr+xJWYaaPBFcl0F6xpLsIHjwlX
# DATA CswI32B7Gteb2xyOWmqcGSgK+6XynFkgooES3rMPmhDgAVJUkHdKkEoyn5jS6m9V3Jd9XciiCWOMBwhQWzg025C6f2bsFROO0URW
# DATA k+nWHSXLk+FAU0d81KIih9frdoFHpM0O4ebwsVOOapQiEiFmr/kpGUpePLuuR0ZSn5P+x15lHzUHLdIPcY916/ad3vBqQdHzTri9
# DATA 8H7bSdt9+Kb6Q/wv6iWwOLoyH/UeyeFoyART3w7+hRNBfwHno5eI8nyivRlaOaDcA+cSDzF1g6r+BHBUhuzgYH45YXBUaaF6Tk5e
# DATA EbHwIKgqoRDwOi6CLMzS1undDg5j1yfi4uRYWe27VYBzX7wMiPymvle/2P0xwbP5J2go+0fKkB0dmNYUzEjKRR0qoNSwE2raJ3RD
# DATA rLm2slDG+1I6aKqZeYNIQ9A0KdzoihaOobkPfLqhvqUBLKXFM7q5UsU0UB+9/DmClv3EV3B0c9L24W0xC3mJaay+JLNX38LjTPR5
# DATA tk2LOIFqWJWEXRVwGtQ2pOMxFegEsB+rYDdvgvyanp1lW2h1ytiXYTwGMIPS0rUKCKgL5cCz0g/4kY1wZEXQntrygxHVW0mWl+Ei
# DATA LpmYSEWg6f0HD98q3W9dLN/P5D+qNuYwPOAQHpfqAoBuNwEFPs8OFdH0QVoC8zfPVdEqVzEdHukO/eXldVoFU1yeLF27CCZlHQu/
# DATA lC0vZ4sXrXJeyC6xc4leu4xUfiKOFjfDOwk9pBHsXxnBDhySthu15MXky903HwU78nqyvrLNNPc7TFf9BDenSFStRTIUuiaQZ6Sz
# DATA B0rYeaSOlaqGpyce3T3gIcT3bfFw9IcJ1xdoG/+gh6Aeegnknxn0xXNtOrbrRwPlJyirzbdwzpnD0m4glqnhz84wslfXwaY9BghN
# DATA 1GqB185QxMyzFhobiNp8Ykd1tPV2dwguNClB1qojWkaimdhRV7NfANZcZDxiW/MMhqNbZDiaYi5axdsfUIRr8ZluLDJf+namsOja
# DATA RIPQeQCk+ccrVKOXCaspoLH/PxuUJkgyhSYBx8QDd5UvEf0ReNUXXPw5nNgmmvAVcOGuJ071XhpiVJhq1F7C2dR5WGEm/YQYMMVR
# DATA h+F4Vm6YZjSk8MVcieUnox7MHp2xvYODtMDQjKwQJL4v0FNEHaFdPQvqK/TMRm74Mcgh4J39EwmZ+RkEZsYcrb0o6Bg2GvvvOonx
# DATA KsmFybkDID21zZ2AY4bDAQZYC29es7kEsGuDDzEYdeaPaCzi371CP0hJEK9OqwluSpDWiK+dUSMYv/tK8l5+St534F6Jvj9OVLed
# DATA xG4ac/MPmyyBCSOnKl0LTE4thp8wCp+9W/9cEdmnaGYwM3k9KQZqjO8oAqZy8okrcWhITrjfSB9TidfZHZW4ORDakxW1f2qT0TzI
# DATA wOzZJV/+IlOblHyUT1EZoroYUFHcJ4VYyoFib0elGE6SMaUboAjjdZsa5996urywsEBm98endRM4juEM5JyIpf1IvQKYCe8x+kOq
# DATA FhaxBdwLivU3MICrznsPW7JPaSdQ2ljwTUQIPBG4IN9R9ZcuLeun7e5e76Tb4hfX4I3MAifrtPxS1i1DMOKxRECIT3mJ2dHfslHX
# DATA AR7DitLy3LQQYrdfXiCIURyLFQk69hvixb7tHFBqI575Fm/8M0wIwJmZv5bu2q6Z+MsddDSNQY9zvJe/pJHFDHGeAaOcmiCQ8uUo
# DATA LM+/swf3L5KVjbWKsz7PId6LcHqeJN8bNE9tKNKXDE2OZoqfUSCSANuZNjm0SIWT5cbgyLi36RE3OKwDM66kwPeW7zUWwlNcz8zJ
# DATA /SdMy/0kpJbEBAJlyYt/9iGvHRcY9qaG2TUklAnMdXfLR5Kt+bhMGgEXWwW8eyW7NlZu3Vlbd6PvZhNOLIpuRE6xEGVBgoMgL3sR
# DATA 6llx+GKnd3hIV6sz4WIJ1ywCsgLRrK8RiM6UKPS4Ct6sUGh5AYPw4BEWVY8up+wqCuqNnk44hwkM4fVJtwNC7nDU6/dzzEvLzUMC
# DATA GPoriIMt9LTUKJeMC9KSgE7joJqTTvu4zX6f3R739ywd9g6gZ4sLl65dvnpFdehI3aDtg/F4PBtOlxKTtM8GDZ0PszofaXn3ISEA
# DATA Iu6ZXdL5BCIiHqbl3aiaCpZrWN85SIUbOwcD1vBAjH/GSYHrO4yBUqXQFvIQBp9gC41C2IrD2rxa5Xk1inl+UFBzKwcci2Gj161L
# DATA 6I7WHjvUdlsIUYDJ/TgX0JHaoKOj03TsoHoQJMv0j8bRbtBrzM2r+jFSFAYYWOnNO7eqW++u3r6NuryTQSepHgy30Em9Nj8P7ssd
# DATA kC1g6hbnqQ5EPkXVppoTdNldQL0FG8KQqIcESDIaUJbhK3T+DkaNfj5o91q0F4YSniTkKQE2CES69tW7FiFIpIaBCFV6qzlqQiBu
# DATA nLRMGH5t8Vp2NX1lIiMD9dExuqnX08uLS8d7VJsGWlBzvP13MMx72zdhHS196R5a53OBwTOhuVkWsH/YaA9Bd3iaVO8l3/72mYNm
# DATA ME6qLefhrRvjYDGXp63l0sJYirGKJgvmmnYMb5zaG9lidqna7PTb3fy7FOZVu3zl6tIb+ZVre61Wc3H5jf291vLBFfVm+dqVa8ut
# DATA /eXLS8vLS5cP9i9fXVzMm4vN5atvvLF87WBxb/nqtTeWD0D0nHXfFk0sK5XF96gaZx222nbwF/0iQBrQEFMgNT1VvPw4P1Y0U+1j
# DATA YAS9y9WWHBldOMQaUL/gt9c1/gfDDfziarfggXH16lV6BdwN/looHFAxmViAp+p+B+GGqsMZ+tOHw+YvoxKBAydYoCqlptRhccgU
# DATA 9QaJMj/811EchrcVzwFRvicBrhjIovhLjNjSodr+i8CHJvJpXYsU4N8RvAZgp2sLlURdbMaFuFpaNpTCLtn4yIfvcxafTNR9TNTF
# DATA h0a+o8B6R/56TrJiGkVdGu5InKnA53g3zgvCNQqpl6SW+tmFC/TtjpZjkPYKvZ+jOXEjR+AETi+/11wfJMMDQnJ23sf2XUzkCFYY
# DATA pI/F6LaNCwivdtBP3v2Umljt+xCKhWW+gxxsca/z8W/HA32f15ERLAe8Xs5GR+q+Nqi/qV0+8sftUWmQ9R68tVBbLJezfTTtlcpe
# DATA CfWqiH85XObyNC6zuBQRLJZcwYJPCJ0uFBC8vQxHmuEIBmm5tRHuxp5fzWPyJSS1Sq1gr9Dbgl1Bb2tL2eJi9gYfjYEU8c7dW6s3
# DATA 7r0DAzs+6YzaYB6EoNMFkCqY8tJrC7VrcBqCxqRGWhP95/xJqz9JrIhLwcEeuQldJZxe0IvV0BML+z9vXtUGeCbi0ypMam0e/muf
# DATA sWvZPP0rlaqicQ2nfiYqQtx1rxofi93EeZ1RvInFnk0kfrv+E9aaGgT0fvpL+GICWCyqOMwSRladVIs7u8KqjSCpYhdHQm6dQrgl
# DATA Z74TyfiKegqn1qvLsCxL1x052mjT7M2ex1iZQBxKeNBkEQ2oTCtJ8I26vA6dj3qH88OTPqwO4hnGuhxyblCrz8M8aOkr1g1mewVf
# DATA 7/cGuQHKjH0O6+iW2o2LNqjAgzWM0ZHn7RPR+OFZQEHj4n05vAVput3VGInByBAupXhJRp0h7NWiA16ExhdxLnxbW8yWrlm+FSPO
# DATA ufNxGQr8Jv9Py2Yo+Bm9alrz7B2EhZDhTOZsrzg15611+g44Z4WPHj3SFcaiwKGPHvsULEsu4Kvyx/HXAQlu9W7TQcEDVPCQPCIJ
# DATA 5EBU83DD4ZdftY8LjjDPEVBwmkQWlRisqCa3q18x6ixMQQP/UKD90ggJNBuPT2kuHp+G3SWw8Vqi9ehp71E3b4meovFVL1Z5Rp0b
# DATA myGlcHpv0BmGeMoT0f7OdfuSGVLOnJY3KM01mYXcNzT2QIaetImcCrYBTuHeSbvFdHii/szgP5dK5bIXvxHN3KY568TLTiwvozNe
# DATA idNVdw0GZAnRQF91UjI7tpIyFVkjW4lXyrGglAuOlul2ilpsJkLAsN1JQGAeaKhEuzfwohJ3GfA0Stbjmz9HjQMI8kNAGSpRXgbY
# DATA J3/7wXbDgd6EH5urt9boL8SblIiR8LcGgkzL6F7AAZlnLiqnKndrbXP15rb+FaBqVmKwmPDQwvOqXw6argsGrWEM8D7WUMcAXGUa
# DATA HmCwmwVgqBP+1GIeF2Aai2caFG6hXJOLDl8LPbleJQuA8IM7VyYAbd47h7NUkBxS39l0PFQ07joaE2XSYBYggesEYX6I9kRo8JkR
# DATA oAf5j04g1MMHrK14MLFj4xXkpBkLjo8zSYDjueLgUg36HI3UbE/bngRRrqGnzQza/aTHRSWpVbVupighWDqhHdHkftLb8lec4JKd
# DATA N79A36uPoqFiTkJ2yj2FkRomi3pfiUzOMuv8j82DERypzU6n98j3WuDO9jotEGgfeatLNZSdO3oJqytL6FiYHVWDl2t3Oi8UxdXn
# DATA FND4GqB2PJo6ly/+b+NGo+aJEfVnmEUxcXg3VacK5b0kiNl9dX6qEyBvlXZKx7QdwAcJorP451bvZLAvH9zKwXcS96V4uvlBykmK
# DATA 0FGd82XcwebUTkAPMD3zDeoFLkDD9Ij+sEvAv8Xsw94b9CDvcCnda3dbfOdDC3BvmPG8c39W76yv3Ly3td3YvHsX9yKa84zQrnpr
# DATA TcV4b6DKYUgpasttljr9ip3OZCZd7A8zLDsytpbTWwwl1OOUEX36GWg+ew/zEn9A1X8ruQuu6pAFcHQ0yHObL7za7zS73ZwxQPWK
# DATA HjdPk70cAJ3yVpasYmpBDd3PFWJJjHdr7rU7GHDMWN6EyovSBN3x1N5HPTqIaIjVMerxjmsPdZpxmzaM1ugvzZASzSWmp1o3htgj
# DATA 4YadmDgJ3SzV0GElUKq2Ux/uS1NSrKauAADm0V0ZaM8+Xd6VrsmRVAKx6Hfd1M7SrqYfFDSUeLG92iDB5e7m2urWjPUNcZtqfwiq
# DATA etG7QQ7yTpNTA1NxuwMy/a4x6tGG0tmeZA4yOL/8D9vDxkzf4tHmOP0ZvGzuFawt+AfpBwjvP0TXmiWKCHPjp2QiSbwR44ao7jSr
# DATA B5hNcnkJgqnc2iCeketyHi/iMRxfgR29ULvhWoS7GH8ZuhVURIw+4AMx9o6JyD4hxxh0cC6OpHY13eu0fe+wHQCE+xuKWCHnKPy+
# DATA 2eyvtFr8161BDwP6Ngbth+pGDu4iu86J5p2fNmkG+t6FdXmbSfEZedBouamWnCGma7NfVteofj5A4oOpA3fN9mNV84q6GXAKpCbm
# DATA qyt5oizgawaMxmRuUWeNizcCiwC9oQOH+wX/2MMGf4mjJpLmRI+Y+aSuqG6qTz5UopvVtY5n5wSyCZzK4jaq525D1c+JqafNnaJQ
# DATA wcmLC0b99UL5xFZQM7IciG/xXWZh7Qo0bDXUwsENi5VtaUQLDIkShLY4WjDU92I+aPFbANSps5YAwpG5xLK6WR1Y7ZzOaRzeZt47
# DATA STFFNX49WbO7fxTBZg9zZEbhrb1MmS8/Zux8crlDG7PrUsoGjdI5L5Tl2XOpysxwNMVeJjlsZOp4IbzXSRdnMiKSV2GALfVcP4QZ
# DATA +ErdTiRrNZKpN24p1HLQ+36nSRfAyE1TZJzTin35qbg5lFpWtC4HgRGYuUmWQCYBcejiIRAL5WvHeEn8S+pdRNFsQDHtkG0Vrljz
# DATA uG6z2RGp67Yq0QK3zhUemF4USzhCt8FXblXUPya5knriZDpy7iIBZoCZV/q4PEWLoOVqOKcfj0p0krvio1lpNziBJWvE4sJVwQcc
# DATA u45tUzgk98PFmDGSG7fPlM/XLueKKQtgTDwFWRJZcRA0fleLy4YlubcsMeqtSuXc3cvQfvzKM0gYQHg3/RR94jzTt8hJyUqK6tuK
# DATA TEUpNheveR/STRb9cWgGBIx4jNSdOjFCl53B6NqnIZycNtS9l2KA4piFhSqQgoCTP7LQF+FKhpvRacq0NBdccTSN1gpQ7wJitfsk
# DATA QrblYvgboSSL7EZMrYaCs65rN77HJ84bOD29/EgdW081ZLvI0YuQqv5E0ZFgEuFCnuxfwHySLK3+j6bP61rZojLXE2mTKqXxWwbU
# DATA Ia0O2VH+mF3OFRWhKnBSVtsppjToCD+HP8tokuu3nby2lrVWjFgeZ7ChghCztdPlfSfC5iYceEBMmhfXJZ9zFz96+BSUBgdMfQI5
# DATA VnTdyyl827A3hpKByRAjLTiQJfiXcy5r09AZsZVaonVNmifTujBHBP8loqEaj1iwdiCFHb1yu7ZiU5FeP1uHqHrsgDBBXUooVXt7
# DATA COB4rXwL6HC7OVjrHvTghAMXkYx/C7ikBhqScnUNzUdN8LUpgXmokkDuEXX/lehJvVETlGuqI82R6gaXUL1rWGxqXUtj73SEM7YA
# DATA SwdVZuAr7aKP8sPkzWRxYenShQtLSBfYjHp0Jbmgn8dYAIyRdVzck0Q3joGVeWuI6rFh8yBPMJRBHBH8RVbYc0jlAR2xsEWA6w4Q
# DATA 4o8LJwgHFM6nLugLbOjtojiDrdiU9Bo97J50et3Db6ZhXXlR48N+czDMC9vmtE9YiJPMq9OFEnyp+zsqj1HHaZfruH040DIZXaPQ
# DATA 7L4/EjepBrcEvi1587hitgKsTgOXs75kCGS5Qtkb+cXigvof9/H111+/AROTEI496V47vcP2vqIyJBa6/SaPBm1ETGh3Rz0kHIy/
# DATA hIjQh9Bp1Y08U5XNOdImXrzkUas3yT7yynqyMGcyp+g92FO7vAR/9fZ+WNfDI6eZwYcpjrSt9mjd38QY6cvT4qkvc3QsBh2M/5p4
# DATA HPTlYj1Z9BJ1DPD6QhpBrCLDOzjpvMI8qVDLm3KiYbuGX6tbanNP3WNPRjldVdMsSzHTJVRbZMC418WN2g13NeKBmfyc2I00ClrI
# DATA vWgP6ZKsBRPzmEBYEjNh6hETd3lCrwwRd2MMB+oJe8P1U34pAveUj94UVJxUiWaKeiDYXMDVzEZKMMDM7YZz69On7Q977S7MZ+kC
# DATA KU9j0ygvbp72NnpRmsiSKR2i4gCK1FrR25g7Zbx4UVRZMYWT0E7vdY0QbyU1nbHP5UTcywiyh5yE4wfQJ9yhC72rCwsQ8Awy6pBD
# DATA mhEupNF7QIlgZtPqEZ9Qe1IMqmj5MmruL+kHHLdHJ6N2BwCMHzROhs3DXK9mdgD2o+84FHoxuXKp6PgVYBNqdxwctPchdUcCFSOT
# DATA VWLWMaFYehta8v3o/VOfynwc4H6lXoWjoW8YCPgcBKmzsKkvj9X+t9h2+n/fSlYf73dOhlgY0mzBBuoP8ocw00nrhLwO9N4fEloB
# DATA SKL6ACEXoFjqLuhyxVlZPAvSx3spMnfC56lNJMb9I0UAJVx/sSfQt+dvkoXe4uIimVIWelcWIrjEZLgj0b6I9GyiMlM6vt/2OpCi
# DATA R1iLmuqO2AYLDX9WSa5cvrx8pThzFfAbrGVa2q7ISj5SMzYanHRhNVoF2bhoRjNYmryEDcXL2Wmp1tHIVFCW6ztQ9HFUirweZgfD
# DATA 0+5+SZdTk9jtaQwvg/mgTjDjptA/jUk9Qn+sycbhvepvcvUUQGz9VOid0SkCLqG8UeD6lGHsB7uERqFPN5AeoXIwnQN8Z12+XdtY
# DATA xef5YOA/Z+mnfYwx02CSboJZCdFOB6VFCG3SxR+0Ox1RPDNYaAa5iZ7jzVAnIQUoD1XEGAgdBJcA13WCPOmik1YcPYnAZFnFf2Dr
# DATA KyoDEjwZ+Ooo7hK/jOHK4lAFmXjIqJjmTbxutZuH3Z7a6vtDwhnThVVTtLkWryxfu1TOOL9sejI6qF6DCADoylCJj7m6BTqqMK8S
# DATA v0XjE6zLQcLTkkhvaoMWiFdC3MLN3kmHJKsDdfElURmYBcp4cgxW3+i9cZIG4DSKVGhWbqMmZ0SvSW82u3jpUIdO5xQ3ljh7rhtn
# DATA B7FFFFPHaM+WxpzBvoS3JUPooHXq5IrbbNAD3ina9RH8esUoWfcGjXYksSJx74OuTdKGAOvt94Bq4mdbAWXJV8EaEqsZdpv94VFP
# DATA bgrUkqr+n3TrLv4xwWNToXoBj5LwKyNPlRFNDPutZCVhHANNFsfNB+q+SAcmAChgZj0S3TDdYzsnKvrRiRKXVF37ebsP7jNc337v
# DATA KEdloR5blmyquYOQreRBnvdJVI6sfKd5qv6r2HDvBJHRaSSEf4cKZsCAlszVYuPpgWrd3e5uhfw7WQibFS5aby7bKQeqz3SGmYUB
# DATA 42O/IqF+W2sxupzfs0S6g7KuHKZamuQ2T7pdlIEC49m/G4RSA1aKCRgL1c9fOXZCxhQR6lhEf2fd68dFSB00CJn+1zOKsg5WFEZl
# DATA 6K6xFcLPIA8wPmQx2rp1vSZ1uay9fzUnEqjes31Pz1IurazeHD+ZpOBP7UxE7gTmFiCc0WQGlKKd6soZaorhgx2ti1RUjlNOD121
# DATA uCuST/RWsopfmHxWyBa41VB9u1FvgsJZ/TPCNX8yw/RZPU4wicLJF6apxcnjBNN09lkgo7lKaqihEID9WwzMmg7tlbnb6qtrOt6o
# DATA 4EJx0h4eIR9MmntD4Had/LCJGRjB096tzJIzHmgkWs0DjAAcpupPvKWxyDLMkvUcMnMOH6EvD3JLddkHFw//vjXh1Dd2eRwoSRrC
# DATA qBZ7XejF+q8hBL1jlH8eXVxh0+HUsADb9SXayxh9DnPoIULkR1OAa+MaPL2LUBkFvlRaH3mBaWhw2OntldILadmjWNDlgYQFsL4d
# DATA yj0eOGIzSnCQuryk3xi3DxdQuDxpIifCfyM45p9NKnNwhngazuvz2KaZoFI0Wg0YtMmwLkbIKji6oRZpGFF9K00BQtFbOODfTjDz
# DATA EUU8ffmLlz/XZsJoXnegMSQKdJZ2GbI3ATgg7y4eLJaehYm3c/AsMj4FMR47gXuj6dZh02jwn+bPVK6gZCkclQckdpfwLx0ay7k1
# DATA MjxRHPugDgsEWSX6jbNnSKaDuxRsHAZDFYCgoFxp906G0C/xWHEyUKucBjuKMoGDv4KtWfok0Pu4jpjezeh6xynHOSEF/eIuq0dk
# DATA mHSVdpiQ3CtLYDeR0gWw/1q0uHJpjBcKqHLyRvdOQkTH1XwP4eEICI7y6Cn2+gV5jYLl+1NmrBomTu2ez+BR2FU5GRhNhYGpiBA1
# DATA r97NPx40Efwm8riq8z6M6U6oV43mhxIOIuHunXRbHcAlm9k1UvbqtemkPw8qEZrSwhn9Z29anulJ+YpgxEmcfa4TRz6lvCnilAIX
# DATA DvQlgAl15bwXTxBRGKr5GT7TyyBw+AD4Dit6Ck5pNjcsoxg/dXHMnQ7GCUzvUCYlwYfVroG/GkSiXjkSjydO1b/OlDHGmZtfG/B1
# DATA NWhEY4aU7MR/+TCSRGgSqvSGKGATKLVM3QXXStTHKTkNJZI25KkTimlwVU76vUdw7+sNhxCgBKLVfnNAZolu/khURpcE4XSZbJzs
# DATA dZQIhiLPo6OeakFfN7XpsNk9TVj3AlEHmdDoUC1tgssUAK4g+gIuMhKuFCxQqrfCRHCuCBcI+RlH6YgGMa1Ond2rMTqrhppN/JN9
# DATA 50F3AVkbcpnDXmidMd4VtVxq+lE3CO1V4Nfdxuatu+u3v598SL+05G4erN99++7t23c/cElyFGO+Rm1qm/QSEfpKFPEl6bTkl6Tv
# DATA QJ1vQ9301e25xIcOA+zWgpvkXxQexAbzfqd3ekwRgVgnh/JNuMseNwcP8OKfbuqKk//3o9+gIKLz1FqffthrWlxTG+x+l8FFGP5D
# DATA x4faG5/IIlbsNGuyibkmZZMvUyYr002RI4y7GhT/R7dGcUb6OM3wWjuXoSQED3ymRdQa+t/ROYyTS6CzhShPw6zZIlwM2iB2EwnT
# DATA NGWPtOs2j4UsEHnJecdgKrFsHmGrsS8ZPRTyN6BfFS6+oqwX/4KuZ7DahBz9E3JBC0NBofD/UBQA+Kk/07cbcbro72T7fjIXBB/g
# DATA ZCDsRVdTjy7spAl+HTAk2Q0NzrC7G6tVHQduttHnkND8c0SVtQGHkxsjNmYmtLzrZG8yz0U4M87nRbCFJDL0C+4zKLmTOupLVFvx
# DATA gKtmHz277mEr40EE66VvifF80RlbUUTrMAP4Ie5g9ksEgGJxsmWJBnTGU1KV+gKTTH1ECh+N4vYkbBfQ3p4pBj5Mqp1mgCbCru5/
# DATA VgU/BSlBNc6f4FgqifWXRMRy6BzilkNwKEK+cQjRUySnLyn1r076+zwLG0yJFi0OsfkGU9hzpZRi5omlaPJXhD2hcbXK4Vj+L0SJ
# DATA /xIBjH/hxR+gF6yqMqyQAIXC2qCTz4gs/VgGRZxhPYP8UF134P4QHzTtVqgCfW33W9FNpx4mpD7WEedJH2Os0NbIvB621ola0apF
# DATA 7Yhv/N1ILJdF5KpEIOwMclm13xwOH/UGrWz0GAHNBMZORcPhVAjBpsKzWOHLHPwBQDRu3JfL3MjnJ7wimt2h3RrdUO2ASWI9IuiB
# DATA hC6WN9hoX3YjqoGj64bp+lqoSPGSKuWgiWt3D+tsQis7bqjImH3dCmUGQD2Duh3IpKawwd9eu726BTMcCLt2uOJwiVhH0OiOZmp3
# DATA yGSs5dlwjxXTKKyTEgfQu6eEk47+svf1RbzdbeWPp5w5L39RAa7z08S6pBu2haDpMUaeprsyHxnTMJInIRZo0EHHIqSuGS3rjms3
# DATA HLhT21og+4KnTMBoUPhaXGG0tdC+MIvvWQ6xmZzicFBxQZ94VyacKmDoTk9oFW0VjlhXBEuj9rqa5ycIs/nEkd0sUaAwU1Bv2V3k
# DATA wrRseJzqsxxrJmHMQeS3bYicM/o8pwD8XV8Om967YpkonFCYjn9zqQiOtJlngsHsPDXcIXp2e4OT7PBOgdcRcpDDfFqPf0vHM9L8
# DATA P0UAV2ssyBzmM9HEZLoQyK7exAQNzEocPoEETURohRrzJD6703kHW3EtODvnA7AkdTRnfKnVKXt3astL7skydQ+HMVm0/tHtzAtM
# DATA FHHS1QAJrXRapYIAgnGcY7lnoff4shKlx+qcaavbURducjFEAXI6j7KrlOH+TBos/6z4mJNsfITaKRxagh890+l9XjwPZUbdynfC
# DATA Gt+cJ6MWY3tWL8yzGA10igE+rmwZTSn04nkFtFFGd0dfPX/xB9Ls063pWVQrF3YWBCGej9/PII8SLi1Tv77ETxI8KXcmInqYaX9C
# DATA jcBUfsol/2TiUJ08F6GY+1tx4XjGN5inqm+fYc4TGDilDeErBN5E7CzxhVDb8JXYr7WbUe2dEhM0+MDLn2Y2wy7yAVAbGjlFpNli
# DATA GUbzirj0goRppRdS5SAmJu9adNgeoLPoIf6drXAy6g18YzRBasfWGw0lgzcaZfElXNEbOn91Ke3184EOM9o/6oFepM4AigCCjLIw
# DATA KAt7DAo/GjS7Q8jPiBh+IONUWdzGb+TfhPAHaZQhkEDnSm0OUKxGl5EqB6xXJcQUgRAjghL8fUgwxMTcUky3MTyq0lbipKvtg1Px
# DATA wGFZgOMXPGQQ9OA5d566dtI/1Mn6APuzPaqKTK+QoAS06uKRBlGuioySYKwSXhPYIKtOvcfaFUv6WAzYlcfURNMNDVW5A3KyCl5z
# DATA 5+Mv9TjorTMZI4AQNGtpQXHsuutkiaRi1M4QUSqrVnW87vWiAjqgsrCAdkGa2Iy9M0py9mTx4jbsQTSxFYPTVtzZYwRILHxPC1/8
# DATA ngmLsuRM7AuAwA8n1DRgBycIghwcDuugVJ84NkVpkzpG4al2NQpLij1ddaK1C8rbfcPWsno6padIheqzKuKvqA+baFWrp0jUDUqs
# DATA ObFJxInt/eV1AL5k9ZhQZSzZFaVf2xVDtGVmbIUzYJgKMBPc9YnfMVhm8CllkZvULHFKd0kK2/Krx2xDk5lChFXPuPjOp7TbZuul
# DATA K9EGXV5cmLr18VCzq6zzCqY6a66zvvR2+tqea6YhoUvxW52GvCw95bks/gOlRQpl+JUZOcDCLRKDL3B6wI8IqdOLJTYoH14yWPGZ
# DATA Dg1mqxQ+BNhAiJXDHK9lTyUkPjNGLB/UF5tagy4DXGuYI1gDJfnhzrGMrYxHwizJIrZEuyX8OcpeIk3MuqnzqUsBlu4upRQBZUwK
# DATA 8lQgYMrhEGoyGsq1TvoZ+GxpAN74Igohzi4iOEeTMzO+KfmLOblKPupr7jxoI6NfVyUJ1nyGHgtRoxaSVlCjj0QfB5nxu+avtzBl
# DATA QcJmUJEBnsNsSFyI92VBpxQrWLl920XocsyIOosXXkgJf0O+7lvAMXSCdxJ664mD7QJTRv21uTS5/9F8HE5Mv9MJA/dsRxEFx6cM
# DATA ZC2A4MIUZDC6SaNsEYYa4yLMNpvg4BDLbDYjN3AX0Zk73pOniiIw8oJL0e7q9tLJxCnvHXZ66UEDXuYUD5FZpIqJ9fmXg3MRO4No
# DATA FMFvsXTWUNIGfc8PysxsvS7OOLWiiPb+hA5MHmbswiPOlEhQxjmZxsSrk7h+czEZyaGLucM+zyK6d0WR3HGoGhs1+EWDj+Rh7BAM
# DATA uSb+4E/s6Tg9hY2tSS+3YRf8gGi9VJ5lULG7uaDRQkjviUO0dHi+g8e7gsu9Ai8a/MI5kScsatEcT+6Ef+uXNh26LjjdOA8fiFzP
# DATA fR6jPT+KNrBkCSR2IZoHVzcb5eETbs54tDI6ImmtK561yPIZ+5mNuXE/ZVIM05/ZjuBtthxhYHzvbMQISAJKOywjcFqfNLRKMm0E
# DATA nhsuuSK3u/2TkYNeg34/NWvyhMsfucDWHG9DfBmXKSkuzTLXCdwXIzFENqkiMpukJnJSW2OpmShopi07sTnevbORq3/lmLZNC5Va
# DATA 4b6lDjj5NrCo6AYuRkVsQe7XFKs6IAhOmShXgynWAp836Pm5WIpR2NYmUY8uVZomLYgMN1E2qlMKAHFPGWugJZ3cQy7d4NKTehry
# DATA EPzBX07pltVq+1JYBfIsIBqSLhIjzfPOIKcz8/tsjmv8qQ9rTflBppmJvCF6S47c3q/HE8DABUgN/Hrc/Q1kf2PDE81KROvd2S7L
# DATA hceisS1MJBHauapYadLONHIv5TCiHwTuHs4tKKKm0EuouKr5twxj0QnzCsWbdLpYPk8HtD1jxj7oHLBfdzemrpXT1tQlM8xzBp3B
# DATA 1KZR6Icmix2dKQrTpCYx8opIMTSxD5zQyq7BNIGtfYyZb4enFg9A/Z2RD1cX7g+lBZHBoYH8tdEQe4wjestBnSbpkYsJOk952iY4
# DATA GIigmlmgkSEY+nN0pMQ0umGsnOlIxu4H+KPUr+hMfw6xmc9sVyk01UX2uS7emxC0y5d9dqjKOL5++KNBfLEUsgM3+5RhxbH8UVaV
# DATA b2H7p5AI2UDD00WzZXxfmum4NWnr5FEykb1RjjUxHqdgEQuIJC2OvJDNuPnrKwSLahrt9uS7yORGF0I+dLJ++frfv+SEcqtYBaC1
# DATA DQhBpsRwU6qZ4RS+/mpnoLaXOwJzkNYnED5mFku0EtHYv6qYHyUN1Ngvfmt9ptFRkrNng2Pk88l5GAJQccMfpt1U0lqg9eSUoTHm
# DATA EZSVOUadD6LJRfVXQFo1ynJuuX9YiragyeTYAO/dknxVjmlsa0m7r2YYrAFZu2+kWqPhAVJr748kckHRJCEa6pwffBKouXXVuwVg
# DATA x/hhBdO+hLleisJQfOFC7Y+HpO1+CLdsCk2ZhGRNNYgQluKrHHp9nMMG5eVb1LawmqfwSclkWBM8dBwuGdvOJTpPNGMgl1sJJGhR
# DATA yXRpeG5OtdtAUmo0cPiNBhBpo8ET4MSOkU/QnIBsCkGBALsJMX1qk4QOvcf/7eXP1eb9lOIvChzMpkYjYHOKv2BCZhBnCPBAQC4h
# DATA gNHW6XCUH69SMnQ5iNL7QBXY+0ryXn7KfwFUOf95d4v/QLSYv926u34L4aDwaVnGRa6hagZTP7W7+52Tlkbjw3xOw1rSRfQHHH8y
# DATA yH9I4DcUD4ahoSedTgINZN/w9GXJi3+3UaMvPyHoGIbyMMErFRdN5hcUdSv4MsWxuEnPXv4CUM/OtRr/7b/+95/0f4oR7XVAuFCc
# DATA JuuffiNtALbFlUuX8F/1P//fhSvLy+ZvfL64uLB46b8lC3+NCTiBMBjV/H/S9X/99deB16gDhAzwOkAXA2J1fj3SS7YB+nOQd/Lm
# DATA EMDKKA58MVvK3ljK5ua2j8DTXhbEVJnJ6EgdpQgKyWFcCOXbPoS0Ikd5p4/RYkfAYQFuVL3tnRwezWEhc+dKtm9uVAkL+SBvAtYY
# DATA Gr8hkt32ERTL8PSo+TBXvcsh/gNsza1M9S0fYJB8S0kdeyBtAF5et2ccCPblOYrAy4/z/RPC7wD8OxC6CYt0DvCwp53aAYtNt6eN
# DATA 50id27LT6V+JKTtRdPs/HP4H7P+rVy4v+vt/aWH5v/b/X+N/6ckw5ztIen1uTm2E4Sg5SzYG7eFx82anjToJ+pWMMewIt3Up/W4f
# DATA H87vY5m0fJ2//eGjkSwGEtujfI+sMGXTwtbNuxuY4OwuJtNEPOa/z0s7lJxsiDunplH9fa/tYQ2gG5X8zqETOqdZELnC74c19igv
# DATA LgC3IVXNLvTw4KRLADuD/GQIp2Np0HtU5lRsOvV371HyN38D/2Scqc5BNJANYWxKqkpbVRd8lj/uqwlaGeGnXRA7P/wwcV68idl4
# DATA b8GtplwOvh/uq3vTMFN89RAgAlQlNKf6yYcfOteWmb65mCzqUXFRFqKHbnxZjfLgOJ3imkC8Pi3h10n9zWhV+LusZno8N9cEDIzE
# DATA zLi6ST9sw3WtRNRVwYQyOh2rXgNQbL42/4OdheobzerB7tm1cdX8fWlcvWR+LKsX195o7u06T/Tfi0vjb89no3w4KkErMP+QdUVM
# DATA HGQ76R3oZLCvkSIQ0q+kUJge67n7TrK8VAYUYEUZsG4M0brWRd2GPqfogFHftdSmaTchM9x1jYmp6IbzjE+kJFle+5/CxRPc/BKa
# DATA tqzZb2/DjhtmgFx3r9v+0Ym6GieP4Bysqe2N4x0nY258fj7ZzIcnqm1Mdpg08cCu4rVVI+dVtDsNNIc0eqqzrUH+CBhODxBHB/nD
# DATA 3j6fowfJoH14NBpmZtlMhxWZvWb2l35a1iuMk+9PJbvuJchLkv2jZvcwb13XBl2UBkzeJgcWgTzqaaiUKKijlhNqr9sZVAtaMIWI
# DATA iA7TB7yoJnpItAlrVkn0rq3ZTQv/ybq9RyWI7VlcSC4ky1cuq/9eu3IJzznwhsWtUUt2siyjDcRhdc7abIMI1eu0ksNBUw2HrrD7
# DATA vYEaeb8H+U8gFzFgJZ4osUmtA6KDG0zFTK0tiBS6th4lUW4C9TT3DbQi4kc7iwwyWBvpdERLjWNkMSi2oPrvmZiHmEdaiYLZ13od
# DATA ot0zmPNxBVfijGdPTN547CwzM2t1JGUgcZbOeMnUmTeAZash4wVkog6EFq5srIkos3ZTLeYdsMwcdHq9ATJQIoXWCqZsApxvTJS9
# DATA iItpPlTdKeDwbyVngEvZBE1/DYDc83GiCEoVDFrSH4cNjcvJuCJcYIEJVdSebnYOe2rDHh2rkby7Bb4nSEMTmOzbvcEasaUou63Y
# DATA vPaS8wYP9Yba7zTbx8PrEqJcdYueAtKvWgXyb7BV2KbOTPdhO/AAdtUA1FbYB5g4VdX8hWQlabUPDggBGW0PiHSrWM4DRfGWrULC
# DATA pqFiY7AXNQlnyYX5ZOxYx7hvinTpLzTC01kOtAAv+Ajg98g36/IcECcg7q+v81QSjTr7xfL/iTtHsn7N+aGumhyN2TFyXhzBp2zS
# DATA bQWHs6jHnNG2tnG4E6ec70it1AEUHzNKs4pZ1VonamkUk9aQ3c3B4UPKUV0HhH89PzQvVDvAJap9o8SQM5coIzPZI8kS8PZPIEVE
# DATA iWTetzKq6n3SIr+Vkbj7Vjbsd+Bel6WAUp289RYk/XqznlyFPR6oz5UU2x9Bnmegx5KRjRFfq9nvz6N5goY4nNeCNX9U7R+m5Yx6
# DATA s3FYLp1FfULVILoEMLiFhFkz86QOwuzWyvbKjZWt1ca9zdsVdcN/XEuWKlPq2SbQ7jvtjpKNa4r1NBYAarnd6uTeq2V6FdQ3Bq40
# DATA 3D/Kj5s0ctV6qahb5WyYAxrwRnPQVCRFkAb4rVpaNb0pxtLuA09zWwIOCknAFLUraSACNYJNy/tMiddakqrmMS5wmy+B3GLnJCXw
# DATA tIHNtP+eBB0QkUAUIfaWyHGl4YYol/jZJEYs58k6LGzdu7F1c3NtY3vt7npj++57q+uNe/fWbrnFVzY22KmhEiRFmFDd5uo91WWs
# DATA 1CqLM5AoSiRxqX3kZXMguwa95fBl8SlOqd6AuM0Ud81ymsoi2OMXf4BHiKEI/gYGh+JnAnkGjY+fYzZni+wQoFTENey/fvEbtF/G
# DATA 8Rl9TKEMY6703D1uj26iQ0CyqI4lMVLG6uOxMiP+Njrb4XYq0W2Hdjgc7T1KQ3ZmSaASo4aKviePr8/9FfQ/Dbv7v1ZV8GT9z+Ll
# DATA K5d8/e/y0tX/0v/8tfS/GyhH2bXXHsGYCQbUrGrf4o0iUJ84t6y8pW5gmC6QLWbAKa9c0r9AEaT/7g3nEKsd/J467T1tYgOPC11k
# DATA kOu/wFRq/jYpO/STUX7ch/sdVXgyUEfSHoU86lrBvQUO6zlTNUUwMNACuZ+h5y96Z5MG96A1CwCoxvu0v9dv3L57872yzYAIOJ8t
# DATA Sn/Yguh7TntFORCFjZYQ0xEVFPDS6b2XTEmgAkKhbKuxtrW5+k5JYm47INw60yik0InllLGG11K6tv7+yu21W3yqAFKFi0LlgdES
# DATA +JhuCMRiBr0/W8CpUgd4rp6WyuMoKvjC1avlaT2yPWncgdPqxmpjY3Pt/ZXtVQe6Ho8mnlCbMuiynzLIOBfOOU7vtPL4XydjFT5h
# DATA EokWdlLBCPcKfItuHbgUHfNBuBBTFkHnvCByzQJXSu60JmPyTSKQXX33N/5Ahd21JXWPKaSQ8zHwCPRvGMTSwqVrGLZ7/z6mP5Jl
# DATA IYCyN2iV9sugD1uGR/xTSemLS1cpclB+VZ5lOiiyF6UpLM1eNDI5Fgb3cUfgRoAxxaETiZ5MQk/yIZzwRukjsMlsNTybpbMLF9iR
# DATA Q0ecYvRHGFU8DnaurU7nTj9/upr4bCnOs3Jbz9X6yvsra7dXbjjbWAc3U8CsbHWd3mzlI1DgDGX7615EtF+bAfJH9iABG01zMHR4
# DATA xiyilB71hqiQ3xu0WxjGn3bBtbLsoPRjG6QQ9XurnpLDLqSXgF0NibL9mdb9i2W5SXdWqn/XrP49oM7bPxtZdVfxL0Wo45QUe+ea
# DATA dI46L5h8S55JCoHYtXlEZjcYkQaUk0kUHdL0D+n8ZyaDFwjk/Y27m+jCTAAMxjFVemGJ9s2fkOUE+yH3MQXHYqw491G/wrrUeaqq
# DATA 0KeqZQ16G6o3Gd7c5HqryhDIB0PTDZuBokAKOAfqGfzWujn9W2N56t8/OskpcxH8OBg0D1H4MIXVkWtaRQxrag1fwuGveMPCq7Ac
# DATA d2Cv1fVYTBQ2U9ukut/d3t7Y4po3V//3e2ubq7dS59QxOtuBJeuKrlpx+o3NuzdWgY0pMYv0FjrFs7pMrJyMjnoDvpPWkvSGulAr
# DATA NoPgbf7174OV91cbKxtrdNKo6wU6i0dLmZlgwNAPADDUUDApprgXO+n3qur28qg5aOUt+Atd4lK1n7IF9f8W0+vxkhuDnuLWu4mZ
# DATA VbgteVpLIHUU0KA9GntzD1cUb+gr8PdNAhfrQKR5xWRmHJIGFeAK6IKG32X4Xyh3DbSq6kauVUOsWkPl+jA3+rWDHBjHlDligGfF
# DATA PnmgADdP3ty1FK++iihBF93s1Kgb9IO0cGjY0g1nvQfansT0Q/ExzX3oAOkVQO0KQl59AeBJTroPhvWdXXgBbJi6XaLh4Fu0yOjq
# DATA 93qtUzWZ8PnFOr5mU9b19kEJnr556QJmoIH/lM+cSbse6ZeuWPVsTH3J+pAy9MYJKGwzkM9L+FxdhsdmmtH1ro4ed5SXmourt/tK
# DATA DqaKytmoR3otlOaUMGeni/xgP/xQa2rx92v1etpDyzJa6qhQZpbUK21eiM+iUy+GOGf2rFuFejHW2P3J2X5H7UFNfEiPMPbxXAmJ
# DATA u1Suv2mIWRu767RsyNnnm/32PBnD540xvHxdDbzE/ddPtZsrjIBV0+XIAAxOzHXdLBvAw1aLTOXiW1X9sL4yGDRPs/YQ/2U0gmH5
# DATA LW1Y538z/ld9qzr/mvsR1FOOdVc2qT6DcjsLu2+RRnzmHs+nFzFMM7+3uXZTB1royli7rhhOuVQ2Kiu1Lr6+SuiSyN9TQLsYNPEn
# DATA AB5otFNQ6kty6yR4+M/oaVQzhYdDJVFlEJAQMqJQHibShdkGEDddIrRiuidP96WmzFdb1RevA5dB/yW8MqgCe3mJozzsPYAvMHzo
# DATA KL5CYdgV7WDFIlHxDSq8ZHAb8oaBjyYdlhsr76w21u7Af0N5Cq/W+uqfbedwsW8OTm/psJkSAYxAelidyRApAodcpSv4Qa+jGLST
# DATA 0UCHb9GrMoeFa5UYRJzZDrNgRipQBJxPI+dBXYpPpCONnL9YylGjxkT2Eq+Ek/jpVQT3ICEJ2sIilRffRej670vZ/KcQ/akg121z
# DATA d8aSHSFx2Qykuwivle9jAmeI9qsy8Du6nHcflg1l7kCVuxrqD4rDf1FU8jBigqgEgrXoDVGF4IxEXWjUwg5KZiD2tlKerfOMLl+t
# DATA EnBmtdpXtw+86uQMrCkB8KgXxYAfRXOAz9WCIoGldhJ4y0XnQvvdG7d66YAvsuJumT99R/uiLQtUv3Lz5urWVuNttWNBvKWsjHhP
# DATA J7YDekKLWoO5UYqYD7eoWNYmnbXqe8WP8xbo2B/CjV7PCWkfryfDo+aAvD8SShCjONCpyHoL3E849VOKLLhBzNncmHE4Kc4558JH
# DATA ceCAEr5jmz+tiZGlkX2vCuCAx3M61wvUZTsFLAfzfA1LOrqMuiHRk/FbHjdBWGnsi2hFvdERwOEX1ONmvOK7fCXBj2xSHTkxGdQE
# DATA 2Qj0Jf81k0ZVz5UDyIG9YHA8gi85S3Gp1GScjcf6BKEB1by0pTuphKaBC8PZhQuaFWtMAnlX5kyVOpWP+RQ0DRcu0PKNI5dlMXUW
# DATA 2U5WTHAdZyk6TKmua4JOYezqN/wzriQB2VSYZuxR6d8b1TPZa37foJRx07egOi+1HuIOhDffW9+6twHqAXPXDDVBkCdJAoUZELyK
# DATA g4CHsYMxZU/FAnHrTyVZhMFnlAwJjgaSnmmkoNVBTaHe/ghXaw9wQHR1tDzQIalnMoeSaFG/3IGQON2yPazoudOB1+oe/5lxum/e
# DATA XX/79trN7cg0y9nFqL8zdbaNQNHRUbRCWbKp+Zr+Rsx7czRqAvcCSIqQMhDlPNXpBt38xGIedCU8Be7I9Muwn+NJQX2iY+BAW4Ka
# DATA 8aKnvh2Wdi7YNmGSy+VgN5shYOgcl3YcRhDuhvjDrpPlDBl+Cd9UtA8gR1HW5lzuZYiTElYxZQreotYCEliivSrbu3KJLQf43U5K
# DATA kQ6QysyzKBB+P3kfotKMPyCesFsgK1KfoM2K/gD39m5QHWdM/av5/3OE7NceBjTZ/ru0dOnqJc/+u3Tpv/z//2r2363T7r66e3fB
# DATA WAjBKeRp43oe9wbtwzYms23KrDLkgmeh71G+QoEPc/k8HgnrLj/hrKTaGHuw3x119A+AVFRf6J8mcvprtSHDhf9VrMXvrX4fFJRb
# DATA 9240Nu7dUIy+cevunZW19XRuZWtr7Z31O6vr2xj5gIIIpIYZpD8ovVUjd4+d5P5o92L5reBzfHGhnl34dgp8LLsDFr39TnM4TG7h
# DATA dqSjxp46JimAmhdiiN3e4BickZhjFdr6+PCV13BijWzlo6+TN5PLi0vkV8lOWZCi9/7w/v3/7a1v3X+8sFC9/3jx4P7jqwe7KbOw
# DATA wIonu57SQBusWufj0TMjMI8W9gh6EhojRAx5oVJ+RlsCA6eQuQCuKJXk0qXlqHni/AOEL2mEppKM9FCltN3qNlNznpSzDqRqZdO0
# DATA czt3wAP4zxJU50RQW+IQWDRAH+GxPWvvQSUANIFtgdX3Mlpz0yzVE4bjU4/gXzWwFmUSA5dIyAqI2ZDtX2jw8zKBgYq60yl5uaDV
# DATA jll4rL1hL34If6l9kwLs02BU5qvEwPRAOGIGtSMWSdjCDtv9VEv8J1r9riyO9ZvyWzO19wpUz/k8ta1qp1Zd3NVkTMnd9ESi5Qqp
# DATA X7/T69LRriqwLJcWaFmyVF+u4DddAW2eMGf88zzwlerfqcFmjX+o7l5Uj+b9Z+ULNO2Qwu38I2UBDqmEjCLC4Ua71PQpaMSR22TK
# DATA U2xccrNISlO+W1p0FmAE8GSWPqvb0crbcGXffjeNbL+vww2I9yiA1Kz3Rm8Dmo23VcG7hmeiFnNgNU4OZizfqH9R6fwORgtLl5IL
# DATA 9I942wW4KViNxTCJsS11ft+hpaXoxWy29cVsi81R0/cZEkO4mCyW5WaD4mV3mK9GW7yeUJ/aDN/1JCLYHB3QH5JnirsdtK9KZgKe
# DATA gbE+SKd4q32wqYny5ubqyvY0iq3oO0cRfTUvFtBXxC2tkNgMKf1lqxiosVGWhBia/QfcZoWfwdgaq99TwxW/128EKtEb8G27e7h2
# DATA 19uiBf27t3FrZXu1cePe1vcdTaf+5LSdd1rM93i15dpqrySENQGXpGEJiXGiY5IhTcK9sUnPMAcOgamTrgRh5m2hgnxwxdO+fne7
# DATA cWdlfeUdozoy+sIJCb8lu7Yp5QOebV85jNu24JSJw9edh2JA/sJ84THoS1oNxNASZVx4sTnJHqWCCSpmPCUtdSwm36kj68CXZfi1
# DATA eKVIPPHqYgEdDu+I4EIHNDoqLVYWl64ZRyXX8wqbjTUoGuPxFnWdX2Pnr70ivegk7Wd2WXWuvxoJAuELIRYg9N94zoLnYV1jm+0d
# DATA u0hZGbGzUvxFtimrpzL+IWDEkQmMxaDzi42Kh0JgUpGWlHvddgykaPIc3rx7Z+Pulqe2jXCW8HYXzXdfjqr7ztm8FYdgOXdgskBf
# DATA h8eYO0X2Jf2e800Jhjij2SqilhccEZK4b7PEE4fKxQyKXopLJ2s9ugWJzBX6BdlKd3ZjTTles1xPFEfNb2nH/HDrhUkhFBB0vwvy
# DATA vMu6IvRcwm93CHx811P34jut7sZrBD4JrTy0prqJXb0j9ANHEKL89EoSWl56NX6gBSALb8nckyeTqUhbClUf8LZPm82oNXDntoce
# DATA OJsvLCPXxPlH3bRV0mBgJBp30XPGU+qWnQOMKyluRcPwccEddZ8DrxK+JdYVN1ss7yzuOs7nGmdvpwaXP/BUfF2Vez19XdDRj056
# DATA KBpQwQWZraalH+NASliyokVW0q63O+ZTKK8E2prpArtKQ7TiAqtXUslW4N13ErxWlrAmfY2EHzJpePqttDwzY3Evh3LmqJuLNdXu
# DATA bkRhoYuBMgonVZ2DqEv7llY+YUQjvqsvlnHyxVxLJy0mK52ApDSNDK2nC/bAkiPtmfDo2nXXN6RRbQitMA0XmiREvnd9OdIeVcEO
# DATA DvtHFxadH9dpnY8yW19G9sgAFXgyw6Y7JeRdF071MQPsBH4u/Epc02zY0kEC2ldUQEObtaibhJ4HKrOjvti1nkoyMZBzvuuvfCXq
# DATA 3DmPdSZF3RhpE1GvwZLzYY76QNZxZ5wRojwXpwtOM+2Qh2iNqtPgCCbvhFYwAuLEXgq6Wsw55rWJ5JFRFcQPNEfVkJfEF/bS4/Zw
# DATA iP4+zmY6S3GwSoTjQauLCoUuqkfcs6P8sW5AJyyl8u3WWO9Da3fgsBXC9KhjCAAjacFNiO8aeHGytwV7Rw0vzc5dpWB3c1iBuZLZ
# DATA 3CuEbFY/B6OQ/JMGEe59MYHUQqBzkcIcViLM1cN8xA/xmqSXAJ2k+gh5sqnXYBzTttC3O2HpXaiOOrRj13F3donx3ZX1d1ZjjN3u
# DATA KN049Zkyg3nPQupzxN3jXgtw5VpW/n9ldjqJlXrpDFmcnStyjJnAHF9RqhWd1V9HCWmqpHsuJu2LwpN4cYwf67tjgUhd3PXik7J4
# DATA LFm/1y+p5v1QoUBqjnr7hfXhQaHlkMLyJhue74BElQTfsU8BXhhbJ8f9oXF5y7tDcCZqDvfbbVJ8V/6/9t69uZHruhfN3/wUrZF1
# DATA G5gBwMc8JENGZA4JjRjPkDwkR7ICIigQaJKwQABBAzNDj3jLkk5unLLLrpO6f9w6VUkq59y6f49lyZYlS/4K5De6ez32s3c3GhxK
# DATA cRzC1hDox36uvfba6/FbmJt+MKmtyCzgOdwWuQJk5jD+B2GYcFDwbaS4Bl6xTxIkvShBzxCV2f4HlaVMYyr1cQPNwqYHGJSDpSXm
# DATA nla98ziQmRiSmjL88dsLWZSk+MilOsTthj8qDAdccnlqxJ9Eo3yzBm5cUITakV+hE3OyUsnb1NnZes898cun82wsKouYVCjShXiR
# DATA 9YPiDOlLK1KGjoGZHJ3j7xSKsJtbDaFybM0dXXs5lS6XSxkgQEVcWxq+DrAjlPUiJo1QimONzuV10h70DkEK4Sxf2sOwYTXPm7hL
# DATA JmXCi7Awn+HUc1owTCNp6kG8+5bjx6uTgTmSmFFQ0RSZclVylhDYsbUltc1Fg+kJgp0WJNHooWs6Wcgm6AJtKD6S2nVdQUFvukV/
# DATA RR6R1SAfnwkQZxboyOi3f4HOI4sYlaaMZ0odfsoq+GmCwc+59IRGYSG7dD2Ys9/kqZKZ52y9pTRitOOojl8hDjAxh5I6xuCGHgu5
# DATA mcucd6oIlcngXNU0WcEZ+eyNHm250wGp+hfm39h9Y5t7crRx1WCq6hhw0zov/GWgplv+fye9I8b3u1IXwGz/v9vLt1+/6+K/LK/c
# DATA vfb/+y4+r76yOI3Hiwe9wSIETYxOJ8fDwW2IEtsaTcqCTXA+WwgdbQ80XGYCl9SCjgQsTscrkN3p2uMj9LdbUF6Bo1PyxgNNBqxc
# DATA 6Yknf1Mg70/hNPjSboAJ+BjI6iCRZMDLb7ZfoOlFuHDp5F1eKJpuREMqdjQd40+crt8+EGwviYSwxgDIWpX2EJ+0Yr5Mqy0VpKzG
# DATA FQpYkqdCmcqmAl7ZYiJb4lUCWpCAZXA3dzHGq/osPONVGSqhX03Ykk0dNMf3G12sQdC/BUZy3B4jHsmKwiPBKyYkibgAe6JO2SaP
# DATA tLLL9gk33R6g0BvMLEFWgiDujmvbnY1HwXUX0yuXBqeck0wnUrI6MZwG2y1K9tArmzAbgMQvGkxpwqbrGaMi7T4dQ5lWM9Rq3KSa
# DATA SnTGna3x35Iv5k4Z52usjsNgqsdiZdZgFZonmKLEyZHhNO1+T4hJsV5obtBZzBGVGHh5abAUuqxiaWU4xUstZ6mFxSRMqKuW/qOU
# DATA kElGO+izzs2C7A0jhlDnpbETYqGcJ9Y3dwFkxXgkiYeThcVSmt2zd9gpljMvaijZOfgDvdVUp3+pWqa0dOS0bjlFW6eaq3BBTgU9
# DATA ee6Anpx9t6AnORwJ6VpBN71kOyszUZW0qzSYBO/cue10uKb9rnGo3lgqpltPVFanFG5B80c5/yZDytJcwH8NkgKF2RMxAsCo7dVa
# DATA 4jDubNyckvc+1kIt53CHmk1I9hLxBXwiUSrWKYMmUizV2jjEERe14LlVn2gcRqfRuuZgNxlmy8EHosa3d7Y291r1zXV5jU28T7Cd
# DATA kOL+zG3RgKtMtEnZyECkaxlRgmh/uDwbXHCCDuOIx/sSHBXQ5oVkhkH5BaudVM2rwTqyDImJFrPvV7szHsZxgBkKVLC3CmGbDBHw
# DATA vIO+lZjHkgv7CcDwwy35CsfaEgaBuE5BMAcRCL7ky9klfPT2yUHvaDqcxhyXy1G0MXsyw1tSQ2kOBgTI4w183rhWY3qkgHf/4Zgh
# DATA +QtGLH7BKGfuOUv7YPuQmhrkxOBurBxnLDdVspnoRnnmzWdlUYHHesFLWlajm7GwDv2oBLbrteoF81C3J8x9/DGhCfW3XmViuhTy
# DATA laoEWBeAZj1Jx+7ysm61MK0+smephFOPE5wyNlhljWzShPffgjQAlt+9WC3T/kQrAeOIgBVFM7WRWqPXkRmNazGTDQIuaA7BZgOz
# DATA MVpS5w8RTFsVNXw6QIMfFlkZ80NVcqlZalJOzOPOuNIbLvaHE/CjXtThwgk4GMvJxRgEImWoa8bMjiMhgPT4HGU3apEaVV5Wnj9V
# DATA uy+oSVOvKxEh2Ugr5Dl5+2w29UHh+fdPdBvTP1w9s57imXQ/iU7AQc13hnUiyAsJ8AGJRyDPjeqCCpynQHKoI2kclndgIqEGHl4g
# DATA YNfNEFSn3S5uis4qA+KXalUozfJ4YG8MegqjmWt9wX+6bay4KnuU0fyi8gInqBAINhZiN+QERWmkZuBuiJ/umhSXCo2bxktNMoTV
# DATA KHa80x5BFrHWcDoZTeXFCeFO1ZbfWFJMk/tJ3QJFqB4gIw0rx/iT+GudKaBqw9YGNCxzMAXhCE+RjJEJX6co/zIQSjwZ0k+EQ5Fg
# DATA KAjxcgZ2F4ZOMbxNKfEM+n5hqymTJcY7GUA8UTsm4P6CnfAohPxu085xYJwYIHnmxc/OPwWcpOD8m4uPLz7CjJuQoPPTi08gf2Zw
# DATA /qnMvhk6UPPgQv/BQLCK4LDfxh4zgtNHmPWYpQ5+WUI/ITDTZ1jt786/APgmqsVJ2pmsCzKFgPvNEGBPBr2oixUa8FDB+e/F+3/C
# DATA VKD/BCDmyTLW2gOGGAUQIynjcEO77egEzWMhX0A4KxN/6nNfmcwj2uzqZKh68P0vMU30zzBJ6ceAdiVGxp8bVdzwDHTRmVlFjWiX
# DATA BWKkDIVE/2TIIAoQZEm31HG4N5BEJC8BoTEclwm+JQfgi7Sm/iowSef8RejmU5UHimRG3sJheP4/KVu2GI7Pzl/I2grP1ZI7KzK5
# DATA /B4RvqBhP8es2i8AGL9ErfoseJ5YvmdVuAj9P6sEZspuBrQXVP0LUSC8DMhgkBz24mPbGVcvLsEsNJdCJxFgOAXC6EEVi+malYgF
# DATA SULKOM5avqAQMPQmNXhYnn6uPegc2ydGHm2Y3QIM7wvMsAtZyH87Gx0thdAtFVrD9ZcZWU2Scc82dyQ9GAat4VjYASTFpjkK6lGp
# DATA Q5OhjXCjULRMdQn1mt39/8dKEfwHxYFeaiCYOhSkVSmQ3WE0K1r3ZVbhePWezq7osBKjEE00pEDXelix3UFGcxwOBHqSw0EQl2N0
# DATA ZW2E5UN+E+4Vm02JFcLWC4pTapE1kKGxUFnIl8jA2yIvRJUxnHOd+vZnUVk/ikY1QuaGrxrFylwk2vDgy7IAkXT610IqULVuPS8k
# DATA krU4TMks/JG04Ol4pWSIFqywxGJF6YmfVTOmn1SXqpbE59J4ZvAUpk6pJZlLcSEtyMaWlohgGAItvEkkKYWPcnkwLKNqYITpCtQ1
# DATA gAhDPoT5XOnyIbgm4p7FHiIwwyB2ucYKR4xbcHzzLNdsJ/QGzzqpa/afxUr9DS9O2iTt1epJaJJHYFkwMfGRi2oyL1Yo1wHspjYa
# DATA /iyIecsrFix2la6gePjCXm1FV2XuAVDjr03r0UaIq5E86eCbdRdd/cKDaa8Pwo9299NvzwkHZmvwXECw2RBtumLSUss6nYL7ltIe
# DATA Su4NK+pYJ1XYZcg2Jsr3nALPFiz3LZxIg0cVk55bCG8JumlpNsXMg9JyWplOOjjlh3ClEL72/msnr3X3XnvntUev7f4t+bZ5vb4a
# DATA 1TdY0TSHaxYiPgTSIwwcsigKFdcajSO7VNDokYBhBLF6x6QUWND6VbkIISrZDOasBorUzhaSHiHYuJJqQXEhy5GM2k2kL53J8r0p
# DATA zRX2u/SL+Z3U2lgjpa4ao2XXYSTPMxff03bcGhM8pyhQq8AkrqeRK0EdzFsYquAwWTrFlcttOqCVy38/7WH6XDXeklm6QU1muZrx
# DATA 6QZ4GLuFmKlPjmZJBnM2NSp2fy2E0VTYUg7IYOvE4AmBiGmfciOJhG6/cmPvloyUBwYurBRyE6uUzf0mviVrDVpVx3nZbIwJOZvE
# DATA yjSb46BlpvhFphCM7Uali02znnjwYX0mEMdhVZbqKmK8DLzhLbFpxhJ0xXCP+u2OYGIAmBR+73uOt1+uvqc0zcx/ZYIje8acdKkK
# DATA G5nn1VDQVNNVPVrQIDsNzXx1plurMVYOX1GFeDBMEktthiSfUGWlyOkeJZ4Ww3WS0OZMuU3yFzk0iXGAHvQmLW605ODG1NIQJSX3
# DATA om9mTfhAZ9zQsCGeeuIVU0u2UI7NKCYOeaqgV4PdyXA0QpS0I4lEG9OlSrAaSOaFibR6sWgzZ5dFy5I4iwcIWivdqcQIPkMT8Pr9
# DATA SmJuqdFK44ZybzeSnFz8kDKUB4b4pqCMcpcCiE2minrWBr2OHjdwgEtuAuZyN15P+p22UFcDQT+Fe0tFf8C2Z1dSXbvkvmRVcaVb
# DATA kbvl0Yg9T4ZfHUftPkZvZ+9S7+Bj5hV4ZBr73Znz7XhkSOQGgLqW+FZIV05de0Ja+WnmG3TYJpMP4MWlbxuJDUML2FgGctXZTr18
# DATA ePoXpVmFYxDrVhFcH5QcX4Nyj7Rf3/AZ6/eo2suVT3KGyiT02yoPxNL9wDdNcu5rYm0O5KhjQF7m/MmZJxV7V5zbSFku+FA3bdKc
# DATA Qfr3mcdJnZvg4uegawxMzej5lxefBOe/hTMnXuJcBN4RQAVIYSUP2rpHdfUxao2/Ov8GtJWgOP4jqIy/QXX5Z9yBX881MymaiRzs
# DATA 278Ht/rtU8jgQcqZq9epMOe4eVOeLfQW/TYHrvi6dGYLNUnRwdR64XfLLyclTkAWwVC0atulTTb/lqpRee2gHee48R+4Y5G3PykK
# DATA 4WhZUJBb4xgzB0ln5crq+GgK7Gwb7xSkkVP0vdZqiW2j1Soab4KJsdXmVwqh0vITzD+oQ2pAJnFnyIkAYiGuSIsZ6iulHEFaz6jf
# DATA JS0nhW2R+MRmWfhFVj+ysbHmi7Bu0Bwn7ezIYkMV4FSGIwr8lDlh0PKMYhPa5zABy3TcNzV+3u6VUXGArcwYhHIZw2Yg+u90FNVU
# DATA wjA0KNbkO/gH3or1qRJ+VQzjpOCkauzSZGZ6B4elZLpHWBwAHyKnL7GbO9Id3jSs37bfBFK0PEb528hzasjhNPUuH8JXabosWQqv
# DATA 45ipAEk2FiyB/61x+wfomsvFu94jiY3TNdDRRvk1GqgE25+Lz3qV1dQhzW3Ug6maapCMqPUN3a1m1tRy8kWTp1m7jVT7mw9T0XSg
# DATA w+98ksPvlgEAr6izBP5SpgCl5NfU0xKrBMz7YtJaaPdotZACWi1gKq1W6HE9JXaT6iWpMnP8KDqdnZcDzAiRg/46Bjej8PzfcCv/
# DATA nHbvnAYhywoJduU3A4/JlFXOJTKMco4iTKsNO/o3F7+GSqAwMqjCJv8HKB3qrwSCEl9wayAxElb9Kb77EVryUIYTMgGKdKVAvPYR
# DATA JVoCXfk/GjnDsWVfAO2iLQvrBARaOG3WIDyDnAYMUjyllEiF5b+MAK6rjP/Cg+qVw79nx38tL91dvuvm/15ZWXn9Ov7rPzb+a0fD
# DATA vGOijmhMCByk3U/Ef8Vvis1JMMuD3gRScUknB5b24nwxYEnUeJk9scX+CX6k+MtHhGH2xT/7+LC5zMjYRn9cp8bi17otlditZDjv
# DATA mVJTyfKCZ3m5B4AVvckpGXCrFuSzHeNeCPeXwspPhuBAD9HTcJD5QPq0k0e7qVYMDYciaXctFjWykRUn36iu3GkqXOnOcAwIqhoG
# DATA CIPQtUcrpXUz4BAUvmrC2hSHUvyklzIBSM2MMIxrsFN/sLG7t/N+aOM7mchOVO5Rf3hQCG9KbFfLM1l6hHgqnqdyw2PAEtTs4HFZ
# DATA HySbRK2OZ4LzpM19APWvbe2sJxMyQ0mZULRqzpKOmOQu75k6Axp3QfUDLmlXGulkr657BtQryhoRIUnMXZNmtkkZJiuaDbqb6Kk3
# DATA ozi5Aj9tP4nKXnsowXXAgwC0z0vM28DHgj1BnqAm2rlh+bcHhNcFR5mzPH3UAvtLdTT7KMC5IQa9v0cIKQPrFSkYAgGgMEPSx0fN
# DATA vEU24ZKdwkKxpFf8MJYmTe9tbQF85ftI1Lu2WxSVIeN2+ThqY5DhFtrultHHXLtYDw8D8iElvf8J2gaYe8swFHHgi561O5JiZdI6
# DATA YsMOIHjWQlBE33Kcy5Admdd9vI3DDM+MutNXiQ0WajztoQ5d/UwI67TmWIcpyRtYaQ9rySjeWlGJak2XgpKx4MLiWYJ/4cve6AxD
# DATA 6d/rxob1wjIqpFgwZPxD0Q5QGAhKjin1xj0ZzuzJY98uH0LQ8PPlldK9O2eh3zERSsrLwte2NvdWNzbrO4DZWd/c27I3EkXI8xhR
# DATA bkIDyIVfDA/p6fQBX4zH8Clhu+kJWEzheBgM2hsuZj7o04+rWJEZVcwTUnKWjIpFeQOZlcW1jHiLFCuH3h3nCJbxhMWAlz4NqKFC
# DATA kXEEBqFqfZQxFblifLzwQEaRFchtJ4ghGZfUUMU1zRhOx3DgUYhIPUgxB9CzOe7couR+RK5lKmA89KHJefvITowpHs8LPjgb9DBh
# DATA LwD4w2J+fOYFFtSL1qPy91t+zJQpTmyyB8c6mUMlG42HU+OJzUZlofH2UqKRNsjgcBPr4a6mRCt6naxppFL6kUglmmrATGxtCtIB
# DATA 8+wAkEmc1fVU8RplXAe4zKl7GFdkLtRwYCqBkxCEmJeFJe/2pFDMwkrMmzKl4MuZYsaa0siQ7z1cTjy/vLS0VCxmwydmD9DWe2IL
# DATA 8edK9nn/5shNXMwJ8k7MrmHLgU3L1ZDDdIVAgA5hZ66UQUUszEyWnEs965NhFhYe1h+srpFsSWnOd7/l/S/vFigxFNjegYG6KKZa
# DATA QArclZTscjqza47dKjkSEiB4OhrhYXlGI9JaSkshtYU2YO3Mls4bblpUWBRHkaGsaY0jIfbBWUG6RlSlO6J0msj2wCsmpXuNF6D8
# DATA w2ZAFKQH/ju+Y8rGi9FeYE7GPTOrLu3aYcAhZGSqyxHhrBRYLdOYR5jRUqLg8GYNL2OGYRieOmlp0XIg8LioTDkFaQ2mo4OcVKpi
# DATA O9SpmEyU43lAbWl5VFHudvWyB5Rv+XBymYPJVR9K3FD4Q+2vYwnzxkIhnzXTp2eja2BYpQE/eYZIFJUDY8AmZ/3rFacVfngeLQsk
# DATA HXRmNU+tAaq51zXxuPTdYr5IdS+Pz+d7domIdJODOopJ3Czs9Zki48MYO4syT1NmnTgSp405Thr5TxmWn3cjmY9mztNH8uQBY2r8
# DATA dPgZ5RWg04QfcPsyRwnDO1xpGceFmYcL59yZ42jxkseKSx0p8h4nch4lru4YkXk4uIIzxvznixS/P00eCzlPIvlPIR6UEBNJQh85
# DATA MP+Fq5vWjlzipmClaYI7+L5F3XhNiWOoypwhV55dLYRFSQ2vbLJGtSD5LHJFMhVrmwypJcFVN9+U1rRmKpfc5+CMsHwi/aEw/2iW
# DATA eIHU9Gjjwc7q3sbWZmt36/HOWj20Am2ldxKHH40I4kYzdTG3+nm65M6Xye1HkGaDYKEsoyXublC41qPzk7ZZkC8mKP2VWg6unTIA
# DATA uJxU+rdHG7uPVvfW3klaEEG3zvULvozETRuMdLmi2SFE2Pyz714oGVMPddQSkCxQgzwnoqsdW19k3agDbWnTjIV1lMzoRi+ZqdFT
# DATA BKEVlIJwlvIIrXSqXbfpacask/Iy1jkM3L5UEzKOY4HKLnPmaoDEbWREru/U18N03NI8hyYXCSfPqO3Wd97dUKvwVRQo4kDs/2j2
# DATA KhMylLR80W4eQxycGILgYDx8GqPyejSdxJWFhGTT8EQu3fQtnGYinaRPwzo7M/UlTPiuQJCyV0ktjLggc+YxQHNLyORABLQkkkir
# DATA aSAexkFT9yQnsq3OuNfg9YQtZcFK/ibIFnMBcK6AhaSkkoYrYgxyzckZ67rWA2ge/Wia2wO3FdM6Z1Hk6qP7Gw8ebz3epSnZW915
# DATA UN8L58sRaPRdJwpckoHwCd7l5NpCwYGKCDFEr+oJ0VOeANqKxJfw7HemfGSmIAgLUYDrG0xPDpQ6Ay3WyEcCBkZjDDao/U0FKyIR
# DATA wUfRGHAUYsQUQsQxXJQYxQYaI2W2Bo8jzLatRHJsAdedWyvxn0QZYVkCr0IbYSyrhF3RqIyZfK6AMBghE5StImRVCag96YyMp2DW
# DATA DiBf5uBIw/Zui+kT529cWzC50CJ+CBrFX2OGDrYMc6Kykn4AvL90ozPAKaFGEwKUs4s0JeBn7/AwQvXMxrYu/QQCLgGsM2hjOyvB
# DATA Ju4QQpwDOm4PDHdFyBEaAVyhl0k4MqSzvrX2JbG8Z6LiGRqI9ApmqQ+kQGqdLpiL8B7pCB3GTfTwrKknk6KDfsxsofFqKg/jAp4r
# DATA n0fWCSiHR2fx6VIToU6Y9C4ZeJZ2zJ8JSKV0ALO1HmdXI0C/GuwJPqkmBBYYOflIviqnD/arJxGy3nF83BsBYu2A4I7kQavL+JMJ
# DATA y5JvtzBH1btn6Ad8O0dOrK+k8cCT4R3iKNoQz9uaDJFaDFLIaSbQi+ISSKMLKTieyvbDxp6Ka/1Ryd/9KenTEtrXyE/LuDIcO7ZK
# DATA 1ZZX5rQvuUU5crZGBE8HGU3xLCwWs3idVxBlhimpuwjZhS/hXUeU54HcnwWMzxdtmJ1kZjMzqwRRMF02o0PpUoH+UHZUapWZK9mO
# DATA ScrjTwyQPcinIW8UefuavokvIe7pXkgxTzrCGa675h4lJZHkXGaF2bvnOBf9hYEmqZaMZZvTCvJSpjau9BJR/gQywxZwOkqZTp2u
# DATA ZUh6mCc31+ShJ3FIT6QpldIsXE8soWSYOfnVGq6vxqErpQ30iq9iLYZJ54gSmmQ9vryztnzpJWo4myWMGxqKwSJWGyWGy/FizxgS
# DATA buIlVK0ZTp7pyAqYWlc/yJfBQ0RmPrZ7z3uOt0Wzd56Z/iS5vEh0L0uqQeF00H7S7vXbBwSyEqbpo6/kOJmupqZ2YfJEamDIwdni
# DATA 0sFw2Df909WRJKM8il6uUj8bVXHAazr+61iqbqa+lVWs9v9JJfszD0iqOkW3u6cMCaNAllckpgmANXDOXdwiToaC3w0HvQ5m5ebn
# DATA CbLrGAAtEw/9QBXhA9HyL5e5l4rt52+fDh3P/p0IDbz6fnLBFLW0MdZPAyHZyBWJ9zNWJpTmoJV4ofFTumSVk2yHve4zmmEjd2Sx
# DATA Y40FKqEwMtWrq+vvKx8h3lUtBbYKJ9c6ax1hroU7xDkw4bUj45LkZv2hOE7n11dvbdfJGmKrrfPp2TXag9Vi2dqUFlHAcpZkAqgP
# DATA tnDiSCRNu0IMwqf6JDIEVooFiM0exZvlpSWFONEZ9odjT7Gmndgguay2qlYwWIVCt/C0UU6Y1PkUk6JWcjRfqfGMm4KW5EqSqlTQ
# DATA hblLG6q+iTixkKYPNHhydhW4KRptJxCKAuiKvYl4jtWBAEUFJsRoBBofzFwqlX2z5IM/WwxYG/pVY5j6UF1No4rnyCUfnmlnYTMH
# DATA aAt2NzYfSPhW1NwrfZ9Jiqzu2sI4RrBcddt9MBKx+AmmQUSUxHnisJa4Ekit7uS4PTH0CjD1XCLGjAIVkEriCFRhqGeYPB2WJUHo
# DATA jI7S1tKWyXCQJCqMa9ntniJUc6quAM5Ka/IxElVEq1oEcVYDEExxL5TyKs2A1SUKZVOHcju40BABaLuJVIb7GPn584Rlm2u0XWXQ
# DATA vUm20hNOaN3TqgBaNo7YZB6pxXqihVZzD6HiaBg83x/QasbsvDwmifNk9fbS8tL+4MzMOn4yFIdSSq5EnW1wt5rUlCeC/E+sscMF
# DATA CYp7TlBk+sqWMFsfu/JSAYDcwjsi6FjD1ARE/DyD0OAbBArIA2aXiuTO5S5Gk84iPreoCYRUdEAO1MWimSJGUY3+Dq4r1C17CjX8
# DATA MQYTC95Vk2mAoXI5L5rdqhLllF8JkWlK4JUuhXN+QCPfgB2jrVPKScYg6yO/ZSKzCEqIW5Tu/KzoZMniN63DDOZGap9IbyiTcXmy
# DATA d6dwsHdWd1vr9e365np9c0/yM6nNyQEZnZahnnLTG1GDZT/asT9L/RxYxeqsOgcMsQs33NRRqjhdeqqqhva3ztso5AibtvuMjkXb
# DATA OWBDCu49FGdOcYB7kz2W5C4ZiBEy/dVftTN4BCxBBCeQqYyUKzEcAwQjbw8CYxBxH9ZKY8UnoNVNPAEeKqephpGHyJwHGHUoppla
# DATA jBRooJRwMAznR1jWsD7Zr+V/fjYcc+qbNiCzDblG+25qSG4+NeAlYnvJ4b/db1ED3Ihco1lFsuCo38pD0cmjpEpUgfYpIb46vDer
# DATA OH1efQ5UUTVjc3md6aBceOKs6Fs/Z+wPBqihXQvW+j8e4jaVRHJD3mp2jLkEHaiTgoFe5Af1cnBxU1ZHBilL3FxMGhqqDN5Rix21
# DATA XOQ+NQ8qVoM8v7rtSZQgQm9zfP5kJt/VgIdcasIYl5h0rxY7Ofx8Pr6Z2ArnLIfSV+HxAUPGkwXyzp2D4s10ax7qL+YyPO7UH22J
# DATA sztqFda2Nt/e2HlUd8A37MVddVzHab3be7T9hqMEPfTLQT7vcMxWmUDKaFpLWcmv0rbJaS4zISjcFqmXUfyWhnB5lXNnHkUpbSTj
# DATA es6qjMZp1lBMBwA1npcsp5iZWMUZvoQ/c8rS8MbKqqyxltACoJHOeSoUcvG4rS4UU+NquUQPKSXbDtlrQZZAwjYp3LgNBqGkkNv0
# DATA jjroPbKIObmR662KvU7TsFKNPbJkcCUTuILAUhSCJmq55T4g9cWs3vfgqkLQDjFQPzefhbfqXcsmC5lnKGasb1e+mKMWaxydclyA
# DATA 4BTRxFOF8dR0QAftROwGHWZs9AIOJEoYvLyRVJm95J5yvgm0Ojg26nSfK38kxkzF1vzQuJkhGSZsbjZkLoykC5NrhhJoqlcWEdAl
# DATA dnM6ncqt3+CU1UTaL8UYq/JtGxopDYxDS8Q5pXHba8qVyxWJviQCmOnznxTVi3Y9rGgy8eSl17ssxogD8CHsKMgr6xlTaaHlddM1
# DATA lLJFmVHHaXNZYk6tFcrb7Thmx1FJEAwWiAeejvgNIy1+oz4H8QQ70jgQi2nQ2bSVOjnDPzkRU5vwyMnll1Gcd2Jd12yZbYttrlZw
# DATA R75VIeO/A9OVWTQbor9DNxSEHMcGTzSdWFsM37HGAa5RRBjEX8W9n0bBXwf37t69fW8eb/T65ruGLKSdUsGToweK6H5hHP6dJwy8
# DATA VjBCA8rNW/uV7N/F71FGkyx9HcSSVB4lEJOUw2bNctg0p8lx0LQ3L8qYRnQt84GtPd7da+0+vr+7trOxjSFCO/XHu3XuG6hDqGjB
# DATA OPYHyqL3cuEwZPd0QmDMeHaOS7JkdvvxopaK5aVkeuf/tGaaHKpFmkZ/LjqvXSXLxs4QExpI0zzAZA60tTrRUmGY6N2A8aKM4aID
# DATA iQ61Y29f1+ePgl9fLoo63ykzJUAuZWySiBzcmIZsSLPBDWg6EJT2SrDCoHIiaczoiTgjb9bXeCH/t8cbO+5pOa0NCecDmJpuHrAO
# DATA W98/d9ZCes2bszBT4NOS383n4qhVVW3Gg5cnkZZ9YkxBD/HmcDk7y8ipljqpkMw5x8JJOI/JwRICRzSetJjXtpixxsnIZGIXpZdI
# DATA Nuhac9IHPmEecJnNWfLl5JbQYAJqGrl4lIeA60wmx+MxDcS7VBoSvQcbPpm02vMeL5b1rfc2xcJfr7fuP9xa+1F9XYyW2OlAWMdS
# DATA wX8eTMf4Y8Glc19uT30/LbtnCsUk6UKn1ZObu/ue59HMFH60DeqHeSMopmeIm8sTEKUxczXTABVLbldUM40Uc7zBXiZnYFrpvsyR
# DATA dLLlTqH9NF+iqTz2vD8jG1726s6xiL8Nq9blrVRz28OyrFrfUlbCV2EvpoyncSRmUXzpn76Jhz4jnEhGw8QRxGfT3WG/D/UF5FBQ
# DATA WfhPb/PxWbSuzpZ49dbBS1onr8aWaG3/V277Sm69N28WnoeuKUwiZc/anZBlJoUafeQC54xZFrX82Sovb3u7hF0h01L2refx8jpF
# DATA zko8aTpFzme/mt8u9jLmmtxGi2RWvQz1ezKkImlAsOxl9r0sAxwXrgxrWE7+19OMhXMNeIqJ0YCTfwnj2eXMSDJTINfiZFzOzLt3
# DATA Ffahy+bku7YtZdiWvuuEhamMzsxXSHQ1HdsaRkfQ17F/KSie9FQqfg+HX0jvEFdLWXCrK+r4Q8Pt3Gc7SJ5IEAxC6UjJJbZGTinD
# DATA Z6e1UAKbhLORS3LClTAuhQ+TYuGqzoy5hp5DIi1Dhg0jkyPqGBixPQ6V9qBzPBzPduJc39iprwGCBfqQ1B9t772v4yh7Eh5gDluG
# DATA ZZVRUp2ElDA6I0R+BIgrGqCsWM9LtBltJeC0q2JkFOkoH9x8oTA7Wz82CiWSNMLbZayyP3DYbktNe7XLnrrlpXV069HqRkJViXbr
# DATA /AiupEnv9Sd0TupD7HRNFFBhPGl58ORZRKuGnFEZ54sWNWOKGHg0eQojP3NsTj++6lZkzpxEXxAz9zeCOlr1H2/s7u2GiaVIqhtm
# DATA NemqF2J/lt6ld2h1P0nlpsfvqo6pGUfME4P2uHPcexLxyZbLQrfbYDjoRG/KBPSGOu3VYDpA4IRI19iDrDHtAcdhRGBMocQxB2NY
# DATA 9trJl+tLU8mohs3pYm0UnUtHk2AL2SAJzhVgeyZ0hKeYyyJruUgVuE/IQVuUR/ip5Qymn8/ueonguFrDD4yR0C93jsWLBXyvmIEB
# DATA bqVyE4/w1qH19x5Ffe14MhlVFzXQe/X2EoW6+R6GaZbLoDLWMME+HVLSQl0y220B0jy343eN6MQqeFYJmo/L4Jc5iig4U4ipqD6p
# DATA Bg3LHURVVXQU7+EIcYHE84fh8srrlSXxv+Xqc7h6hiEyrqaemA688dwBiyBxqzwe9tPcS9yShkdHFNj8POyOe5iOmIyUZakDGo6k
# DATA /vB5eNJ+VgbTOzy0vHRCOshnZe5veDs8cyugmNPOcdT5AEuYiLGDroZrj9ZRuhRUhzwV/z2MAEnhBs+7HgwYhUU0tgpZeZHKvFGs
# DATA CO4zKIxrfy3DzTEl6rgy/OCtpepysVjpIDBDoeg8IW4xcoIoUEg00PS7yOQ5sFlfELwNuJS4sLxCwajjSWsUjXtD8KQLV5bi8Ows
# DATA bXOFEW/IyRLHuJnAHnC0o6+2hfq5DHJPOBHRtCTnmaLjddN4O3DbxpdlsARDMKjU2ZbahOzP1hvP1RuiFWfqLWgSZM+BydL+htwF
# DATA LkA3zZUt0pS11kLScVVSzL5c3Fkx0UHDwC4jzywmQBerK5Xl5cr3hYgy6g2iMAdTUAZPGJ0HW+v1+48fwMMnYvh6cG6bdEa1pRBH
# DATA UfKD8I2l6hvI8O7cuV0V/xlfF6fdEVKxjIjz8Rs9TOgTVvVFplXHQyVTliEMtroI/+prNDLVRdYDW97rNGayCTRSuiRJFmY5eO1s
# DATA Fk8mYaoshSlxWHDV+9+O+53DvWz/4iqCqRSSlOKYsN0ogOS8eLpXtCAr6MvZS8D0pHoEmhq1TGVoqt4/hwa1O1ujIA9ntm7Tq4jK
# DATA bRM7cyObCFnUhpRjtGdMXl7lnX4cI6iQTOpbWR0fTWG1buOdgoS+A4VBqyVmr9UqGm9WBH232vxKIVQR7kCzhLpca4RKn17WMNAE
# DATA 0oLu/SFB+Uz40MOaDG1/mY4jxZfL03Gf7/BpoAzA5LiDgVil9m7lT4lHFUEvDB+BJ8kyB60i85rGURn4jv5FJZFs5GIeyK3Qh9nQ
# DATA zBiZchnIVzwNUbi1bVSBSQcYQ7o0nextB6IQJXpEDkxNuGsNkT0euseyr70TOw0pFfUMy2SrCnWODCgm2IO/gyCGatdjcSdGkz4+
# DATA i3/g6VgjTsGvig2m4KUUF2UCvda605NRXPACjGO5pOHArwaeOf42+WQ0iAV5tdpxp9djiGmW5ftZLYxCS/GLRnd8mJRsYgbQFUxf
# DATA J8dcDJ6+Ai8neS41jVi1wGlBydZ2gS8maq7c9hTVXKhXHQueHnoJFD9riPm8gN+VhY5eSnWa9HRqxlzgss6gDgkAplp7mQl3eUZG
# DATA fS54sztKhr6NxpuVI5dolcG2Mhpk4AW7bYGLl69Yc0gTwMTvgZ5zFPiXQZiZ7ZDc3e291F3PV6uxaFAJ6zbF8GVWqixjIEHjEeJ5
# DATA 1UP/LKTDI6GunHAODLV4dnflpmhkTmaFf2Ji0Wmzm3chZlerN+CqI/qC6SK76vkZ0aymWDt+AkRfOUOnNKuYvk7IvZJS20NMm+VH
# DATA 6d1si2eXWDt6e04CJyXsEsleqOGUJorGUjO7QkMESDtbGuQu/eavYra0+OV2VaMapc2TLNm0lEuErWyS05hbQtQVDWuh2ajVwia1
# DATA WrAOWy1uEcxx3DsaTBFYsQBf2/3K7saDvfrOo1Kgf7/zeNtMNE/X6U+BCigFnIrlZkucxE61riXp/0Ky98KlnT9JXNg9jQWt1qEW
# DATA 7coJGpbhk2g0jg57zzL8P22oXitNrwI1zJUY09M8cRSOMSO6i/acLtWIFp3/c3D+p4ufnX9+/rvzr8W/fwguPrr4WFx4IX5+cfF/
# DATA nX8ewPWLj8Vj59+cf3b+5flXF7+6+EfxKNz/dXD+Jdx5gS9/df5FJTj/3+KZF6K4Ly4+hrdfnH8G5V98ZD0XwP+h4i/OPz1/IZ78
# DATA +uIXUPl/F4/84fyrYHV7oyyufiPKgppevAnt+uTin6Agcf1T8f1X4tcL0QKnwS+wwaL889+f/xFfxgIq7imbdLira2v13d3W26sb
# DATA D3lA/k2U9Y1o1Ofi75dQWq5+c6V/wpf/IJ6nSgOzuItf4oi8s7e3vVvW41IKxOPfYC8+EUV+zd9/Ka7Tax+JCn/lH70XMHqBOVDO
# DATA cFz8QnbgT+LnR+IpmKJ/EQNHj0Fjv1TNt8bs4heJMUOX9dbbYqxajyC25z4YjDbeXd2r49D9vymThx0U7f4d/JTT/jWMgLgIlPcC
# DATA +ktWFuwcNAIvGZ1cure0JJr+v2SxcsTx9wvRcNHjRIOlQVI3HBvqkOg357+5+IWYW6LBecgywObhoOFg/pFb9Rvs7+fi6/K94Ee9
# DATA +6kN0/EBnnalLZ3fiC+/h3Z+Ip77ooR3sfqvgDC/kL9f8DAiAVYD0G/H1UX2OYyetU9GffQGTDQOKZSbZjGL/5tqEK0SpPpbIB67
# DATA ZVjZ52I0P8GKPxIPY1li3vjVr3i6vrr4JVC6WwDS6J+wJ788/70o5g84Eu3pZGi28iydKUs2iC5UmkML+eH8X0XJME0vBJf4IsE4
# DATA PCuFJ/P3SIGwEn+esazF1/8RnP9OzMnPkLa/wpn4Ujz1tSCfL85/i3eo7l8BOxNlfYnTK6lMcLVfiCJFE+CuuCeI8uMKbBp/df35
# DATA 8/tM+kIGOv1261gSn3t37uBf8XH+rqzcWb4nr/H115dX7v1VsPRdDMAUVG+iyv+i83/jxo21aDyhUOwoYCclkMI5r6w2fpNuMXoa
# DATA 7EhLnHT0ojAJDNruneB5VmqD5W8qiHR58hqcn+T3YbyAcURgzen3DgK+DIcL+chYFaZFSnXlVH0VLHQE54sFKpClY1kgnaVLlmGr
# DATA RRfjUoAnGlZyi6PAII77hZtwMCghyCmH5R62e304tzGTroVCEvkceKTgdT9Dfih54XZdHASA8wqe+8XFf2duC6yaeSXLYyAs4Mbx
# DATA DTwodkYS2SwZ7gtktqKKj6Eo8dSXuLW/CF1kekPgFp0vNELuCfghQl8gkSOkRqtBl8RhrT2aQG+G0wlcJIujQrW+a7i9II442QU6
# DATA w25WFjlnhDxI2hXCuJLOjJoCW6N2b1w4HsYThvPQt0qUPMicurgWKn9A8r6Sb7K9RbwNvmm9JxQhhIdVo8giq2tEwQZiPp7nrFft
# DATA GHtwYusgXqLYmUcUNYm/w/3B/nh/KZypoqUDCwo+QCS8RUv5UogUAQpzIDyCOM3io5A98LzwxcU/ADGAgPkpviKoJJlnemQgSUCv
# DATA khAAy0srd4Kb+Gdmg/89SXssGjAFq8aDCCIbL/pWlmInSnJfmKKlkDl+DsJl8Kh3X6X624naXfSECuKhy45g6qO/n4J7DDiHgwvt
# DATA NGbMWoliDLYPoKGKIoAWEbqYY/wGXpziKqkmDk5B4V9UE21dpWAW5gPhs7tL30dj3GAIfg7wDX0zogGaVN64dwcdbJBRqGplr7ZE
# DATA Kbu7D2W0SRx0MWMVYpr2YsQkAF+hCePmvymWCaiJxEQOfhqNhzKrAQWX8PO0YlXCqoOwO4xiwjcwl00oHSFn9gTWjvilF5/dl5zB
# DATA xiYqT4JTeskIJMbPgC0CFTmy+W9hLQBt0YnuRbbr5lWUr/gAjAOucs9eUbC4kB4ztIVY92TQrm3vucq5evl5mmOu7DMwnINAwqdz
# DATA Jhx1P4VdyhhRwQ3ElRd4BHqROJvk4JTfSSs4oRTJEnGfSADEBzAIWvID/6Yt8qfSwPVqAPMkYRji4GA4OQ52dldxwdbX1ndX3xQb
# DATA FKfIOQEXQbx7MuxO+z3EzDHY1Wh60O91ANE4QQTilmBjFj34+A0zM09JI/m6uCXpadSGVCdk/o3jqixT8kvtcGw07pWaU0nmqvy3
# DATA hC5C7xuwHYhp+EbIPh+jsPOx1I2hws4n9Fx8Iv0wwVzrHSi9WtCy3iUvAWesKt0IBJlCIpWRKKuCj8EktybDViweHHTjAlYok4PV
# DATA KDnYchNST0rCqAyGTwuSNirTSadYgV+iFSejwgzehfLelwHq3f5Ao8BHfJ/gB2f1f4LT+tek3nxx8Y+okvjo4td2FiTPHqiCSEan
# DATA swUuw/KVJnvpbfVyYhxPZwSmLIkh4gR1LIZQRqzwkIyHcyM4nf9PGjoUmX6LjYod2Qs5ipK9DCFLqXrEAH8kaPgr1Ir8IUw03eMT
# DATA 7PMCNl5I+AHDmAFdF0LIkdU5FjtOZRSdkP2o9wQSdsJPFlD6XZ2PynT/wFIM6wnloZS1LsJtC/ZkrjzF5/8fKrs+x831c0vQAwHQ
# DATA lmdNkdAdU/H6H/Fwo0YV5URDnhUdlAjpI0s+o1Yno4Y9ZhMbHxAESDFAPxVrHgeJOIPT5/ZkeNLrcF3uwKlyLFsImz/yVyu65oad
# DATA Zs2SgViIZcUpUXMjGcjGWaxs0ksPJU10e+T0041Csx9GnyT5vEyGJBOfEqogJEXiA7pYJ6DvHMEar2H0HbnOIwzxYe9ZLaxM+nE5
# DATA 9MwmwiUP48phFzh/wawkfHoQomFJsPSofeJmzYJrbLhMdMx44rA/jY+dMECoLz4ddAryGdGHwbBgRHMPY+WTT5OOQe60LiFSsW90
# DATA AbkbSoypc8U8WsHmxYWTaHI87JYYB8FB4DNTlNMDVnSZzERunAjhSvJQeO/2G3c8t4GfBf9HsDRcev31LB67vrlrtrkqeIHYyn+n
# DATA jB3G0Q+46cbmhmIcAdoIpK0E2cI9caZyMMdMVVKFkFbY1VBDikkMNfNVYh2w0w+OCmGjO4ib+4PwFnbT8M6Q8xX1MSM1JMFQbqvi
# DATA HeWjF41PehMKvS88hzutTn847R7222DSH/XI6h0iYADNG3khqIc44Q+9e9QZ0mv8lpq6lFdlCghqJyWccBsRnXCSI0/jQAw0ElGY
# DATA vTGKVfKQURNIfuppI9n2E3RHESMKLI5/jPmHyt9BhVQw4cSs/BLn/wzEoQy3REViu7j4BxLgv0JDL+4/v2EDyNd8oBM0WFbqsxdk
# DATA yYRHQgcZzoT7k31leJ7cIsW/IEl/fv57URlYrD7SBrhPcMMzFoNVP7O7y4QQWWyXSoMQ3cpPhr1B4TB8/sEZ2M+fgJc+uaKUrOGX
# DATA 2T0qCKuIuXeZ14CzuSG1IQWVAsl2cgiCPiWcTcVgBbOdH7EWIwDUSAw6Dg1oyMqt/XLz1g/1lYoJHtl8vlKCxKFY2mzxJU1lS4tG
# DATA 8/RjwRnQvznkAAlqbXgL/94KMRYCqV52xEwTi7PdjzU6qL3n6sITj8uvi0/a48V+70CnAl4UlxctuTDtIUNWlHmCFBelqm/JmbqF
# DATA ASDhLfHarTAZB2KHkRl5h1xth9E3UXJM6uj82hPHRyy4VUOWcgu4GFE3FlvM29zyzMRJhhOTedYwg2SkWzytETjNjWWqH7EQsHSd
# DATA os9DwjqPSrtzEpUbRLzNhkI8BaggLnA2r3GIVnAddHn4I5wTP0Zm90eL2XGbSCygxibjy7VGG5/I1GjPsZgUD0Tr82d4RP0iWF17
# DATA VFfq3hiN3mIzG0UdcUAUk0g6k2dRZxeT2vz9dAj+jQHoTLro69iZkG4mPo76fXmf9CdCEGyPaBfDjugYyf19oKF98QmNyMkbdPGG
# DATA ee01uPbaa9xCgz4oORU3mP+GxUVJC7dCGURoJ0gNG48HvYmQNdaNSIidyDak7T3cNc/I+4PVQyHL1DjiqzwEETFiD7uAw6W5tv3B
# DATA e23YLbzPIm+yGsMhOaI9exBIIISk+Hgonnv8qB1/UFsS0t3+QI1+7YZgdDSmt8Ib+6Ak4o3q3p07lxggXDy5hkcOjDEoYl2JQWv3
# DATA oU+NPShJvLU1WGsLObzbHtdulsX/gqXbpeW71aWlKvApq+s7grDEvvnTqLse9dunu1GndvsePLUNSvkYDgO1idhjsfwNsmw2aXSj
# DATA 7v3TGjY+VgPrjIUnNOZSUTG5AmIklgRFsoxQpWfKGQroAOMvAN+E1HuTYxWrOZaSrOGr2jBCOUyttPjJekPLl5V2dQxkoUxvVphI
# DATA zFCBKmoMvmKnzVwXo2QUyC1ljUvelDItB0/WZGbl5JMW55+OcVDct0BpNfKHljjuqGrADTdmV9vVrkjrcrti6bvaFdR4te1IbmiT
# DATA 6QObcFcenVpO01JVN7sa01V9vjoNEjKqNk6g7YoUBkXJfAptV0wR2l+wE55KgqbZExY1zfIv3Q0i76qVmBfGTW3a4ivthD5HYQaT
# DATA NKCtycW5QrCKybNiCsnwurMl0VeDH0XRCC2VEr8okFsxnrghp/eg058C2nkAnhkHw0kYB31AI+ADSVxJZklvhJO+DCLlZVk1BtNa
# DATA zRTsyZ0yjeEVLRQUeclbz8K6NJ+x02XSRsDDZIFQ+pVNJOgaSZgn/diTz53lF/BTIsA2oycou1h3oc0+jCevzELmhW8u/oGOjxf/
# DATA gxwz8ICJxnk4YIqd2UkBRG7oosqG1Zhm8U3zFrSkmcONfIZ3t9+9GrbuhKe1pRi5lPc1WN9/QoAlmMCVVWQkkomXn/TguGLwA51y
# DATA UCKQREF/eFRxXPbD8381HFvEiFbFAcrwa0RIPp17NKK2656zbjc0XWLYYRFdbDY2N0raoUL8n83tELELHakZqdTSnS6X/yu6KE4P
# DATA n7aOpu1x91v0Asz2/1teuXtvxfb/W166vbx07f/3Hfn/7UVg226Pe30AfIjB0AJ5QxmH6PHb7wkpFrPp8nZUIv17b0BJZ8ESMaYE
# DATA 06dZLoCHncGkP4e/X3w8nfTUCxQvM58HIP8G7CKp4EKHHYrwmuE3R25/fu84sfk7jnJ37mZ7XUSDJ7XnN28OY5kkQOyvD9daqw/R
# DATA ZX7NUPjO9LPbIY9GYx8DH7HPyKp58RGctnUExBfS5obhGOLfX8NF8YqY1jcDDz89FELXU8CpOv8UfGQwnuCTi1+FM334xJi1jO1Q
# DATA 5gOREITHPTRTGoO8jbYbC13LRvpl6zW8WXnaFgxaDvbdO0t5ADXpzQkoqwfQomJ6QgFPJctLCZh9o/F79FT92chGq9OFfdDr910g
# DATA SV1LljnNNqTRKVMrmKQdJ1U7naSPbP00mGLR+vox6tCBHL5SAUKCTLSF+yUseWKb8VrywKhG5m+zfOxxPmvfX5axbxwdDIeTlmSn
# DATA BTFsJVaRdSbieCQWmZBohn0hydRY5ZJQ/ZZhrGUJIAFNB71JLVVBk3gR8WG1KktTHtV7JbT3peWHkZMCuf5c7hUn7fEHqFmnlwj1
# DATA hcAyQtY87iFanhjuMjp4/WR4IBa46DRg842GT8VL/WEcw/D1ex9EUlEpzmKTcXsQ92Dbw4Olq3kUo/jyakfmBDB1pTQVGU4ULkJn
# DATA 9xbNEKMmdYjQHqUqNBViAeSp6PYoK+vkuI5+FDWZ3oNGsEhprfYHqXpDu0RTcwigcjwqopAbAefMFXth+6AfGVrG7WE8qS1O4/Hi
# DATA QW+wOD4JyodBohlWNWkqOkSEKk/hAGSo6QxtJXrEGwsqpBTqguzhqC9VYomnqMkhraUK5jm35olaCWkjUGiStUp/Ht7KKMi3ysQ5
# DATA gxWgUB515QZZCihoWTSNwxAiMXziHM6/nh73Osc1kpkq+KMkpTIzcZh4nZAFMfsUSUO8lWJp4qb8BiCM9p5OOMGHT8VDWEMhFD9s
# DATA M4O4kNjBuUB7q2eH5hqNNfI5iZTTTPrj4Y0KuvLFsB1QIpJpDHnFacgtC0VGvdzOjBI95fl427/7RCp2fPqGo5E/Yx8pwdPelNKz
# DATA EY73J4oFPv+ax1DaQtTw8oWyGCPrEUGU7kPikj0TsjDWkKinZnSLIxwdri0dpT/FbpFoqS6C46YbWExjoRw/kh3p9uL2+KQF/Bc8
# DATA KJhUkejsPbDo2wQZslosxgA1bZ6tz4tdyqx/VfAYWb5MJQeyBejcQIUhheBKsBqAHCc4mERJHQPqKvrxgqqiH/TYAd9gGV0X8rYz
# DATA 7PcZYKlcxt0Y20a8vVwW7Idoroa4kJrRiXu4w0BakZGgntPaaqczHbc7aLtYBm0ZLRydjVxyqmbRmzpDrjTjBZgI441Z6ych2xga
# DATA TWysOPediPF6ehwNGGyeg8favb6hufQ3xm69aVLN4BI5V3Eayetli27h7IX8M7F4v4Dw109t2j7//M2A/JPQp/kP0gKbKsIgP+Ab
# DATA 8uI3UASYScEpGj0gLTBatTIKRXu8zC2JscNwDQBCnbLpfOsYbTmRyLzvMi2FcIYQB+yaatFOHWCu1+s7ucC/uBjqUlzhn43lalNh
# DATA Uclr1eUmqF0BZT9skh7RvG+yTFkqs0wKFuNilpqO2XyW6Kud3l6c/wYd3IGKkpbxL5WWv5hw4wsXxbQ7Ajr4EFT6w84HiXMZOMIj
# DATA hMmAT5Di11Zrbae+uhd8SD921t/bkd83t97eevhw6z1LUiH0fiE2jqcjgMKR+CSHYzi9OI6tiJXvgJ9sbO6Z2CfZWChJPBSZBkC/
# DATA 0dp4sOkqbX8UnR4MhXi0IVtaKGZDsszVKj9CizEqbPiefSyFaTLGDBRg4rQpLhbgnxJfAWCVVv3HGZrphCyoAcle3sKQGMwMsJhQ
# DATA CTEo4Ij/MJz1zXT+9w2iIVz8A0bcEK/0a6NC2+xhLifD8DGfPSMD7MZvcjBrVUYH03aBwbz/hGq1X6Tq0DwdlBJF+OdmY6BENeX2
# DATA EbgifksmgEz9//LS3Xt3brv6/9eXruP/v5PPq6+ogzdkIB+dTo6Hg9sLN27ceMip2yETEFGJdFKrwDrhVO+Uxh0zHCAcHOQ1GA+n
# DATA R8coESqpObdh4Lgdg0FA/Txpd8hSAMAvqMeALYdugt4XkFl2ICY4nrwjWGP/KuAFhAipvoOr1YSqTTc+AM+wrA1Y2XTcF3VVxtQ6
# DATA WSc3tgS3YeNYUA0g3mPUoh0eEJvYe4cxzxcoOzka1Nle30JXfyHJGTkSFtYebsCJCee8DxNMKhcpYYQLa1ube0IQq+8A1tbeztZD
# DATA fNwWQ0CZOh72w4Xd+s67G2t1+wzGIHVIMUqNuPB4c2OvtbO1tadlG5+z2ML24x1I4QGJSFPKLD9ZFjXvrT6o72KIFGoxOLtLd/h0
# DATA gIocjJSiJJMMQ0tZL0JO7XnKL4AzR28gppJBa3uH8k5HkPNAvFBceLT649bDrQet++/vYZVG2LxS21IKqfHwSIx1zNlxxnKmBUEB
# DATA hiKi2ZeC6IkOjxGrYhvCJ+Pj4ABMbGIdiXEY0TNxibN7SLlUitExHpPbTwMmQxkJDmuMzm9EcTVQarZ6kPERL7Ayio7cdoINK48q
# DATA erjA8lGI2Tzji6w2MdIJsnaGXThEfTKLuWyE1D/oh9IUNkZ5R5EMhOaJFqXgmOikPpxDi2adcOThiBl1k5qbx0g3yew+D3bqu7u2
# DATA 2O10mHKkyHlFlYLsl5NzczAEtRhGgMI/Bc/5WxZjjbC2GrDkA8jnm8PJ20AOTjSZUcDzEEcJ/XMoswb+RXVq1F0FjG/RIjhRIyUB
# DATA kjqCpDOUS2xAyYt18qQ3RF2crKDBpTcVegG8JJiFWFIRpqEBHiQINZbaEAAOJK8mQbBgPtS+ULDwngr5MlZIBTSnFTAgPytgTRBB
# DATA a12VjSome98wetFsyAfB9emk/aywVMKpKLt90SPTLCaKrBBnobbUeETt12qiVHoRlzHOITilQYjC/rOlpfL+s+XD/WevH4ov3z9s
# DATA cso0fLYozqArS80FuxM8MdDugufqraDxPGzrecSSAEafmAg9KH7j37NmsVFeuVN16+AshKuUZV4UtODL3Ic5Dfkdn08rleJyN/Lv
# DATA qjoMJ8kLbMd4fC6hqfWnevWul9kL1OF5xkK1TxjqTGF6WElvqmJ6G/0rHclWXHeo2FlPSnsx6kccbaUHbHSMMOns/cmPhDzAsMtT
# DATA gm7VEJv1JrlqwsoN2QbANzyTxfMmK7omqovdzLGoI5DLDzZpLtJalK7/HmC1ElMXnFu/jad1eZnGrYHjVm160zTqIUB3lAIv93h6
# DATA UlCFNrDAZmbZgjkUZvKIYjLVKDpnqEbUgqWq1+XDnSvOBNZHkyJYXpTPXLcXj/rt06CNEXVtyM0Q3FgKGGzgRsX1P8gmWcMrMJHK
# DATA VoiqBinrzSNBoHIj2YCxgrxNSNa3gmV5Y00MPfCdfjQo0Lj6Mngg6e5OMKOG9SwnrmPyxwM2VuGmdYrGHeJvy0tLnneIAKhxN/GZ
# DATA RbMWt0mxsS0aS0ZfpvQbkllW/SzUKTTqt0cxpDjB2RIvWVRZMOo5FOQQH1NFJA89BSL0tgS3r2KiBxARfgIN2ZHUZdQrL5nbfXJL
# DATA ORPsvNMXpGDJQ4aTpVQWC2Ihxi8RPvrDI2b67OnAey7kTIVURZ6MnJKrYMqLZE7IvNGVGwN0vFcIXqI4XUqOZGzzpV9jGdBMN6PC
# DATA 7w+7fvXqeztbmw/flzpVS9la//Haw0xlawKhQIliwCeTWTKrLmNVz0NQLjQeTglW9Jk7VXryKgRXJMMu1WUrwSj5/eo7FDzuARyQ
# DATA z1gJdNNQEcSIdPqQwviw6/pBGVxKq1YPuxzXn6TLFlJ3gQ5AfLaCOI+JDgLlwxFJO4WwATIC5dWbjA9xBw9fe7/82kn5te7ea+9U
# DATA X3tUfW33b0Ny7ascndAej2JEE70S6BwCKbPgF1VFXhKhiqgNp5PD8hsQjQo9j2shu3lIGYTbJD2Pkt1iNCamtMhYnzbR5KLK1e3t
# DATA +ua6S4qpDlZquEGjSi2tug7wKeMfMgQ12YYkrrhSTkMeLeXZQTeLeUsWJ3AIkwTEPTgyZVOYwcQo75xEt0qwMrksUocYByeVEzID
# DATA /G5HihcI3LL4LPOr7KExxVkaIak0MXqH7m7a4nNFnN06h4NG5fHm6rtiGFbvP6yHqSxYtiU5NbNMXzvr5iqQdK9/byKmfT5Hw7GE
# DATA FcGgJ3uWTwQPYAgk9BsEzAx6zuM36DihVHZbG7s79QcFWYjE2kiNYskxivoEMB102nTQMMtnqA9LsWUb5aj1cRR9IAWaxPtl+32n
# DATA i6Ceqsly4LRRsJ/20GiqASe7xxQMjC8qDAfZb7MkaI/4F4zJE3R6Kxwgz26s0IFFPdGowmNjIbV1+REQgOkhcP3mchg8LJ3VZ7Qm
# DATA GnT5JAODDNlmC+OwDB9g1IBoEDRvMih98KP6+3grJM9zPc4H0VFvMEgp6H79wcZm7qIAvYDaBFs+Anro0kH5hjfJ00LIBT/Qd+U1
# DATA h155oMLGTn19dW2vvh4YbWjiHiyeaHC5gO1UZPWFOP4IHhVrTCtrzfNdCQiVPMdaBi06vTYoj4k8fs+rAFDHJzP3ci14LmukzJ0l
# DATA xRk5L6v86Um1x2IOZSE0eKq8JA/9oFWGqjB3orxZOeoPDwrhTanUaFTv3QF9ET6knvLWHAsJJfH27RUNHUZVgvjJlWdoExDExVYl
# DATA 4DsJVmeYWfEdOvIYYjxu6x5+Z4w3uJGQWQOLaBivN4vFKz8ow1joPciQxntR1pB4NyRfwuRLbU8vs0Wl7Tqp+1XGNsT4HJPeYBot
# DATA eAJdjBTW6fw/J/s0T0eEloq0WQHmDOciwe3+bj++WXirGj0D49h+fKv4VoEhYVpNAz2mebMoHqzBw5Wbxe/ZWavBWFN5VKz6dT6a
# DATA sxL3+RDo5Kkg9Q+Rr3zIUt6HOjDyQ8BYeuuD6PRD2DJBSQYxyx/G7f7kw26M0AHQmcZyE2veSBllucTo4ZWm4fGGKbr3b+yHYdH7
# DATA qmg4KESwhGLw17XgTjU1QMnhqfSOu6YSgmRiwVAxiCIyBG1G4Tm1H9Gf8BvcYu7u4QvEBnADcpp+hpiRNXG1JJFe6ERvrEXab+CP
# DATA 8qmnukrGJtSUMSi8jUsVfuGt3kmx0J5OjsUS/ymqEgWhNKq1JhHXgSCAaPyhmMhepwg0tr8LmDTjcH/ZKNvcVN0aQq5DFNa4IXjW
# DATA W/sHFnGK67v1tZ363ofbq7u7723trH+I6V4+5G2z9ZbYNz8UD6zXN/c2Vh9+uLq9QddWH++9s7Wz8berkBap6BbKlanOFBt/tz/e
# DATA HzRvheF8HZgtVDT24/3d5s23RK2zRJkPv1cMS6nCQVYz9g+i078xOmlCQKX9PghtGsgqvwCwPOL1Jv8VZdyqlJs3q4uLMHTx4g+r
# DATA zVtV+ta89cPEGP4wu/XPlg/2G42l8lvNm42gvCj+/WH5/5TWosR7EtKrc9wetzsQYI3APOqXWE/4JChIzYsQHzEJQW4TTEq/jYvp
# DATA 9kpAPo7WjVdqwfLK61kiqxLo1vm4GHDOzpiivtvxhJDcK8HecaQUtpbqjjSV4DlCWO3oVlEBGD6WB20ttTz5iaOw/EqZeyekG4Y3
# DATA AHJENhYuye9nfLjtA2LvpKUcUVrsp1LQFvgdMoIHJ9MJeB8HD/EVxKAvQTsHgh1NsMHgPUFOAuJne0LA88GkfWSY3kfDuMdHZR3t
# DATA SSLPTv3R5uoapJzaqW9v7W7sbe28T3mBJ5OT9mBRod6UVXNd+1kqNpqg80XnN9Cmak4+o/hO/WF9dbeuoj2lWY+dVgpa8RTKRExi
# DATA p6scCalkegAutYtY4+JzXfHZovQMWqS5eEu5dbTQdaP23PXSPzOc4AmnLK49D1c7sA+BWgQcOCAgBfBRnwy6XP0tlGhLkLldlFte
# DATA YwNhFQTycgeuhZ4Y3fCxoMLy6hHnxdZTYJ4jwjN603D8ZO+dgnLyMFJmgBA2juLRcBBHiRMoXyeZaOXuPfYkgSOmmmvY/sTjYBXX
# DATA T1xqAnHkbTQTKNgkKmMbVrl1AfXyMhQjlgL2EYthVI/2ESq1NCUXnFrFE7z1s6+IQ+ZP9ruCp8t/gE+2j5xozbFdZ3fcPgRbSy/G
# DATA 8jC1ZuKhkdjRZWpq68nLdJzzOkBfwAvdCvvia8yQ5JMk3lRTZsIUiPyjYg2K2HLxb/EtMTxmyTM68W59Z1dIDUr5NsZz92QqWHfh
# DATA pD0CRFUuT4KeQyYvjZI0OC3AS0Cny3dev/PG7Xt3XidLBlwVOxEWeZm28NhRk24FhaVSUayDwp2gjKuDytVhs5Y7TTXTYuM/dnl9
# DATA ulETPk4BFGaNHwcI43IG7Ny71ipGXGmJqptrGHb3IBEhUxXL/8bqtRD5/USTf/GadfGAYxk8rOxJMRelglIa+fnjxxvr/CqKF/g1
# DATA 58r6b4/ru3vp7YrFpZHphtKSEfMnYteRvzjJrYICrs7wfmMHCI8T2IKBuy1+2yYy0ecs3VN+hfjjzd3Vt+ut7dW9d0KrRfnsmvLh
# DATA hFUz6dWnx0xRkh4sA5qVrqH22EXD0s+nA2IZRKKKKqGayrVkGhWp742lpqP0o2BRNMuZ6cHVG0Xi66vb2y06SqFY7cP4Ak/nWkA9
# DATA YfgsU5+kFDVW34wQCtBD2CrXv9O11uAIcQgIn8/v3TmTmgbWMCS7JBUBCJNLeYAMAFlmI/Q06F1vr2QS0aON3d2NzQdyAHhXBi0F
# DATA YL6etDuVQfSUi1Pwv6WAvW5L0v26Eh+3heSB0li3dwSiX9HjO5ZO9yUhvpPStUrVnzko3rIgoKmCuXCLiTwGPEOG1BebCILsYqyQ
# DATA wRsScBDcAzFUW88cOK8g6hg7sgtOwpiAhfDJsD89icARuGG5CCrvyAa+Tqoo/AbJm6jE3qFXuVIwlgA+ycyZ8jjBBSkjIWgiun4l
# DATA HLCBxeQtXSlQkm7csrFyI6+GRSGVrDSLTUPTo5ahmL3TERy8woPewIR4JEA4ZjZFDfhYTVbJ7tUtiBMQ94FVnS34vBdMLwPYKhqy
# DATA IU1f9KZF71xV69HW4809qPjthxtre55kaFy8Y7jD2ZN6L1mrj9LtrUUiAhsVyCFBvbvpJa3yU6QlUE95EVYQ+/RVSS4Fn3Z0ERSz
# DATA 0usiHAE7WVbRnDtv3ieeOk4YLgsJQtTE8s+zJOArAO5G3RZvpLgxdKcno7gg7dHFVFQLDtguzMB8BSWBOOIDYUOu4qBA/AX1BtKt
# DATA U6JbuFi4DiBFEvA27oFiwsS4VQEwHPwSlO+j6d3oGkVX+PqFjiAUEYsvmaMDt1DHkWgUgHdA1cNBmT0T9gd8DWFpbTje/FgXPtLV
# DATA kReLAQdslDj43J3aROpIjS2QhMooEX6EIYJkv64wNMJyeTB8Kr5wa+YuaUwjlVqCPBQgQIqQYEEnPzllgdGQXAwNEADgAuZZHzjW
# DATA qcp7KnghbmpvSrqDmM52N5gAdgxtq1FbbNk43EoHlCpiqsQD6RtnRhoCS9SUsulLCZgSW5Pq8jAqHZehpUcT7DVTMJPXeMTFPhCZ
# DATA cmOWuMYNu70S/KBmC0C14M7S9+8pzPJjbVNg3SjhGO+PEWIH9UHgnh82i39GcpNM2ZCUkZSPJmqkqiomu9XqiRXbaokm9A/JtmxG
# DATA LIuLlXSyU4/oI45+wzznqOpQ5MK6ko7wxjnCLNPd94zC2k8ibndCNWENS1Z5/K4Tn6BD1klf2k22GQ3aNbfVrsWd88k73u49GdrF
# DATA 0LMgBICXNkU4seE/UHZzekqwVtkaP/yERXibW3utjU1xEH8I3mC6aqkmopIbIf/2wHQkntDDAg5dTDBSTQluAOZ5eHa8mMKdA2d6
# DATA X8YpecDEgSXKSfgAZMaIXYGnk7QPBHJapP7WDdkSQxJmgBIn9RsjDgZKUcSF6rC3cgfSj8Dj+Vy3/OoOd1BTV1shhKqwfzg1bpiL
# DATA f/B5KL7tCXAalj0LTMeWG6JapIYvoqZr9GVJLnUN5OlEzlb6mDjCKLZo+V1DQhxyLIAiHEcm18kDPgAWl29uoOiGENcxpMs/QzxL
# DATA okw7DgjDHMWYTSM8gMmARzrgGfFHQVm/awYSLIHi8fWVpZQ4FXiH496wxpqMn2RfjJqg0L36zs7j7T2LM6kmY89EKQQ7LiSoqmoH
# DATA IIWbiQVMwhNdMZMacHfVuQPtYUegmgkdgPHZAZL+pqmAKcu4OOLgFJrzM2O7SoZXMxPtHLcHSe6JOmMkAET2IBMCKIzbHcLE8XIY
# DATA eRN1pgbjTAvmypLrttfBQeD+4933E/6fp75AKvIeTnazAoiXx0J86/00Mlcg9bvomwxfKev4J82lM70jhqsz+XSSj7K56FvkbEjT
# DATA QZxZ0ZLa5Obd2XSoqgoulucLibJkHDmEzH40bnejHHt7OodHhuPlVKJrqIQwx586KiSK4dNWtxcjbpkFtZToCIQQynYiu4AKibRO
# DATA 2gNRXJdsXkisM/uxvfqg3nq08WAHXUywOxs7Fk9IXQPwM2UF0K1vlf7Zmzz3zjl78RjqQF8Md0p8TnLvrWXsvd6XNcvEjVv9TPfq
# DATA mlvkcBiErH92xy6xYdkFOLvWDzJ2rbnmP/+OoRzZXPmLNgoIqKMwez0PVZP1GJNb1cK21tfpUTFjEY0xcfVu9pr0RGw7+TVSKTZF
# DATA lUJYjJlIhaxTKyPMG4ABGgCGJjTHkSVl+7WQ4j0FYqhVW1SgusHoS4/az0AJBjQAD7jqOXzpPih/UCmXWh+D1MGuosW+EkunkCkr
# DATA GnP9cKHXDSWjFZdAdFD7iaVdshw9fMRWuCRWlUV4MwQzcVzc2WupCCKWl2rJUKcFv7un2llyiuqeB8dhmU8+5ebz2/fO9vlBX1TX
# DATA HCScssStDjuBJjIYCgBqbWEBJtmSFS4pIFz5iXAu1nzpTczZlIvVGQfM5DaW5+xIRv8EiAHoR5jppYmg1mVwD3TUUjKmrZCTSotu
# DATA ga3OOOLoJ5RIZjNLis5DJBQd8GesF8htw26I+RZEkrrtdgFL8bOAhjoGNRnVSfwuegSS1AhDXDRy7dbM4dM7l4L7NqbQEDWK/mPf
# DATA FYuuavS1/CrHQLel6ZNDrkTifSnJ98rPES8lvvk2DyWGvQxPJscoT4SrShtPgK2NtYcbum/J9Ku040pVJeLagE9o2MyYTfSH4IJp
# DATA LtPKxTVpKhfU96Z/J3Rko5uU9MUvE5yCQwEMULc3qBlvrtff3Xz88CHeAblArj/KN6V++kSI15eXlvwyeMayXtt6tP2wvoc7v720
# DATA 89GDhpaR8oTOlD5nHNXlJJzeockE/eTEAfIEEzB7iGS4vPguRZBLCVa43re267zevQIHcyYD1KPpwQPKscYsa8s0oc/MVKv7sX88
# DATA B60UkBHUDd5bchPXYD6AFmk3uZ+krrfXTxJ4PaFzZ3HKLsQemjYmNazNMPb2YkZHtw8r0ISmXkl3i0bGJATn8SrdoMYkwQE+T1eI
# DATA QQGdCjRATz9qixYCnNnBePg0huTErLUA6BmggEnUP634uWWaOiT1wJ9+M5eVJV1ws8jDY4kRw2VMfTXTjcRaRQxbz94pObTIoM2X
# DATA y6ZmEGoxu07sMloR7d0pmcdpOh5z5CG8o82Cc4aIFtOK9eqSb97knJdh+4noPLo5VNVL7FrOzjWqSdrthh9MHmQVrpl4yAVhM2Qs
# DATA GpQz0+zXkeceSDblhsqRgflhgtrIzoyJHFutQm8wiHxBuXgd40QZ7oBcpaWjtWvDZRxQBCwvJUHILcAcFyQHBvSWR27xiu4uwrZu
# DATA p4OzLWorIKYUjA0JF8b9zfvFTK2YV2CXecigYiFqbWylaJns8cvc3axhtqjO06jk6Ybn8hn6DGBZpeBmyx/gqquau8Vc/0M8X1ob
# DATA mtLSS1+H5Nmb7rTQlb9knMR1LAU6mpRSj+aX1zqnqF1msVe/IXuWLtfSULyUPvOSlvasBqY2bha64KU6oBybaNbBnUfOtsuw81UF
# DATA 7hOb9ffqO05FrwZbg0hh6qKg8ZOh6Gi7D/w4nh4e9jo9dOyCuD4ZowghWqB1gFFpiwPccS9GUJtEKLoJ1GVyPEZXUHiUEmahmp+H
# DATA MbFbMF0NcIEyUC6L1TJe4dKbqSHgL4/slY3wlfPMkFJuhtJdeb7SgcmnSJeur1rb7vqzMuvx9+lSivhUSeS7Ub+nqboTKnm/A0wp
# DATA VQ0/U2f/3ajmTa38n4sKPpeMe5UK+RnOSxBwbj00lxo+k4CvSvlu6N0vo3F39dZpO/pL+53lwibP0Fn3BodDn2aew0qz4MJ1JBIh
# DATA AOUuIz6eU88N900Tgk+7PoPkileiOMdWsPZ8NglfseK85bfRG2pNorKjak51HGqatIqdhyzqEvNltTq2xt6V0A0MSL9mjLR//6Yo
# DATA NTdrtAEisLW1x/E4FhfVT7Ag9jdb96190sQhwCDm1sbm21utt8UC5/KAsoup8SSeAuqbezvvmyUgYTsOXM400Z4Ok6RzOCzMdf63
# DATA 16edg8EgPt1zM1fE+b/pxD2U2+fTi19gXq6P4KflwZByLpIpAWsZMBO5FM+k3BYCALSvLMPSHV25KryJEYU1iCrME/IzU2ONtMzq
# DATA avzu22u/n6aq1iAD2pSI9JPyNHqmdzVMQIN4gVogfiQk5Q5Nr/sLB/McKVoPb7wrE9PoaXquvp5VObHNc1ngmQrxEK/wPf8CPtsf
# DATA 3FAhAOnt8GWVNjamRIeCH+ijkLfe4lyuPnJhwgFpp766/n44T1PmOpZd4nhmOdgzFajJ0azylZqevUs6OpkgDZ7akU0lomxAKFB3
# DATA Zp2MLl39q8F90ipDfZRiF3HxT9qncNzCjEvtYBABbvyIssToPEuVhZnaWUXPPKA1P11JFY18SpKBEnaxuHQ2+C1x53/WzNjKsQZZ
# DATA 5aqQqxPyzH1+/tXFLwPaSWWrKR1MPr6rTzAHbSFZlYyty7BiSoBHPzc2jYPfFVtOpWd3ucIS8k/7XATN2BytRxu7j1b31t4JX2aW
# DATA ObESTPK/nv8mmS3195gpFdLp/ZxSCIYzJnXmcS2PyXOWqOeYXbOFPH/RqTofqteT7STp9JOdiqg4s3g3e46T/8FIo+M6bM5Op5Pt
# DATA X+C3DNiJRiAkzsxR5G31WYq4fAnDTqY26ls1gr+KKGl89CAMGQgiDFDD3g0OTinGdDTsDSaVYFsMAgQSB9uoaFkcRBM4ZHtKZWUD
# DATA RKcOS3i+EXUEneEI8popRWe31z4aDONJrwMqzMmQ9peOTIt+KZN9ij2+ZULY51eDGsthpunr0rwoQf7k28w1Ew6H3pRyhden8LSv
# DATA UxmbTFq2cJX0nKBlVFzTpGAA/u77u3v1R63t1bUfQcYU6dkkDoLbj/fCrJ5686Yaa2ANd55texkMukQAjpH+9btZNeH4z8rYamxT
# DATA MmErn3q9CqtLqfd44NyANycR+uX8Q3JJUHCckor3k14sBuHIBv9JqJRSn1Y5YAa9Z7uIv1gwc1xW9o4pJeLRo96zjUHJSoBZwZeQ
# DATA V9GrMj0AAgO0JvhqbCpnQBsI1h5eca6Li9gNBhQNXgra3S6v93g6Eq3CSBD1YtHzDqC38Om0cDdhk/SUreCjRNsLGHPPbaEh4fyh
# DATA BX9a0aKZd4DY4YkoUxTDqs6EedVahIRIMOqfylgysQRKiCHmvHUw7J7auBr4kDpxeuwR0aDbkriCBXgq7SECUyyEawShWQZADJkR
# DATA UwIqepSUngIsiMUSQiwi2kKYt+qH0eBoIiVuMGZBv11/U3xdvx37ev8UDdMkYmAZ1pAf4+Sl0Z8ZGJ9NVCYcgBbPCLchD/K8zxSN
# DATA sAIgmrbHUYvRArA13FvGRzBBiQkiQfxzHwGJ8eSDNRTTLbu47yHl3Vm6DQKWNG+Fb2/t3N9YX69vhmc5VLzydCGzkYKP5oP6Hnnb
# DATA 4h1SM0O+WJIjwmx7uG7YCmCa0bixL5w/RDZH/ZSOIAbBpxAugpKbQvsXU/1ss1qjtNhQNFlhnTKbV9vSoyi1oRKdMaU99GZTwjst
# DATA ZuOCE34inA5Xvr0IsvQxxeoR/Zy+LV1+GIngOJp3/tZQKPlL1m65I1MU7KVo3xN5nLNl21u7L9u0PnJkRWEGE2pBAsck5240M0mM
# DATA yyNsaRXmafG2vXF7EB9G43IdNjeKFWT1G78tKKPSiwVz7E20am4p+AGcWgr6GVRZ2iC5V0bMjPNpICDS7OG+g7CfTluKme4YhggL
# DATA JUtEOByfCeOFvgIuEIh3gnHxjEu2Ez3poXrh7Ltesj7CxJa+JHHi4ltsdyie8i+TKlfu3vsLIkqYMQ+Ggw4N+zZoU3Nqjv+HBjVk
# DATA W5okRluxQvKSblczP9mvXGpvSCVyEguvyfs/A3nbatzviLBNmk7YZq6CjtNlautwcMc6HIDp7u2tx5vr7uHgW1WLWg36PnnwKAUQ
# DATA LCfTt5T0PXfEPpWlRtJ9uoQuyZ1HYyy6w5aQBwEezjpjmveBJ/gfILWKdMyhaUp6zcNTChHQeEVB9SEJG9f9WIDOyz5rp3sffxZm
# DATA hy0zpuDu1tqP6iaVm+VZHqPocWMqnyZSAUUuOiWphiHMdXyo6i1WAl3fMx0TWFGFf1qHQ0wWhAlWe+APz8k1gY5aLZBiWq1QZj0e
# DATA x+jIIdYffq+sjo+mAGO4jXdUpi2wkLaEDNRptYrGm5CfrNXmVwraxRGdN7dRA85Aw/hLnM+Go8mictmUlhtvYeZO2zkeArJxjUCO
# DATA UTzUTpMOsgHCpMugUzEUZYmEic/K0JJmZjdkHGTmQ6Q8L76Zdr/fPoj6GffRzJZdBXiDpheAatOM+4zem/EE41JyIziYlZ/FP/C0
# DATA 1D9BqCpuptG0xzbWJRddchfdfOvP4Cy+M6V8N+RWQmtbwVZDrhCgFZ1UQVRUsUNhdRzQQpp5A98i8wZ+FQPG33B2+DvOBH/HUZfo
# DATA 6P56iYJMnEkA3ner4uAn/M4jzb94VLMrSVCnBelmQ7i6VeeqgFeELhaxNXVZxQo6rMphyy7MXGMZJWr8CbyIP3tdPTc+VHrSS7tF
# DATA FRf+6vpz/bn+XH+uP9ef68/15/pz/bn+XH+uP9ef68/15/pz/bn+XH+uP9ef68/15/pz/bn+XH+uP9ef68/15/pz/bn+XH98n/8f
# DATA tSuPvQB4DwA=
# END_REMNACUST_HELPERS_V1
REMNACUST_INSTALLER_PAYLOAD_V1
if [[ $EUID == 0 ]]; then
    bash "$directory/installer.sh" "$@"
else
    sudo bash "$directory/installer.sh" "$@"
fi
