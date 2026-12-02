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
HELPER_BUNDLE_SHA256='fba40d76b5a045d72b14cad7132b3621fd4c169744b5045e2a8d2bf54f87026b'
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
# DATA H4sIAAAAAAAC/+y9a3MjyXUgqs/1K2oohQHMgGgAxINkixpz2OwZWmyyTbJnNObQ2EJVgSw1gIKrALKpNiNsa/feG+GN61+w9xH3
# DATA D8he61rrtaS/0P2P9rzyVSiQ7JE1jl2rbQ0BVFbmyZMnzztPHh7s7R+d7n/v9/mvCf96nQ79hX/u31az3Wr31G/ye6/f7XzPb37v
# DATA O/i3yOdBBkN+79/nv8+PXvm7z5/vnxz7n+8f7Z/sHvovX312eLDnHzJleF/GWZ6kU3+j7m/5fxJMF0F267eb7a7n7aWz2yy5vJr7
# DATA 1b0a/eafxJNpcBNcx/4Pr+bzWb795MllMr9aDBthOnmSqac/8vav4+w2ncZ+kvuzOJsk83kc+fPUD6FTP5hGfpTk8ywZLuaxD22H
# DATA wTyZ4MMkzr105M+v4MVxEsbTPPajNFxM4um87kNzP7wKppfJ9NJP5tj7NJ37wXic3sRRw/N8+fcyi4PJcBx73tlV7BMaRqM4S/3P
# DATA 42mcBWP/5WII3fuHMgR0FPijLI7rBOE4Hs318KM08/J0NL8JsphAT+dXcea/TqZR7gOsN2n2Oq/7+SwOk1ESAjC3fhTnyeWUpwyd
# DATA LLLYC9MUMAHzBGzfANJgjjEMNpkspsn81k+m/EMAI0Kn03iO/fp5nAF6fDV+gyckoOUImz9J87lfAuAsC8I5wsMQ+vhUweUBXPPg
# DATA NTS/CW7923SR0eyjdIIQ51eqJ0J2TJBRJw3f/+wWoJ7OsyCf1z18sRylPF4yncfTiPFwCbQVwPe4OJ63NB7gEKkCKZNQHMBk0sss
# DATA mKyvQ0cTBBxxiiQARBck0Aq7M8uEeMFOknnuLwCHOSDuq6sYMB/jQgWvsVd8RSOujo/w1SwGQsmQwGAoAbKOZObNMpgaYOD4gUnb
# DATA i29gnV8Fc5y5d4X7BzFqYdzaDbwJluDzq4Kf7JJJEnqY+MkIuwR6yq9qdT0EzCGMk2t8eZGF2GUERJUBcU39y3hOO4de9G5gQeCr
# DATA 9Sq2sVZdDw+vAyJ9gC1k6LCTKdDpjUdwygLBRkA4dXevp+mN7jdKsc8cewb84po8i6/jMe6LnF/BIe6jKRhlHodzpiBiTrnHm+kG
# DATA yHYeA0vyq62aH+Sw6HPay8zC0qkzHYay2q7BTGC5PYSQeI5iCDdXSXjlXwIScwJ/HF8COMTKcmKYwsvq1tJ50OcT2pBRMrp1xoOp
# DATA 7sJeho0TIYMdwvRGgEBAYwTkNo2Q3JBeiVYrmjISRouXTGDi1zEywRxIKsKNBe3ncTYNmIHqrYKjylrUcZXh+62n6OEmAdqcAW+M
# DATA cCTgpwDRBMj+OkjGAbBL2jfMPSJrZVIvmYZpNkuBfeEGeBFMb+0GS7SK/7uKgww2P2wDQIsXQweLLLiEr0NGTRbni/EcJ25xRuj8
# DATA C2DlMKF6gSOavQ2QR7ieLovM67yA3C0g6dYfwax4nXCOw3Qxb2hxsEIOsKxCHL+mJeG1TGBAwTFNZhzPCXDCNXcQhLAtctwU2Eax
# DATA bSRNGNbHCQFk4zjIWXLlnr0156nVVeMDZJbmNI7wgfVimUPEQ4jMF0DNiElCU2ymZYPB1JAbcvAEMC2lYHkOkOX+xSIBPNMzXjok
# DATA G2TTBbEFkCDhJpFiJhY7GrmAKPxmi+lUcJspzHi0LfgVYBLcOcByhm2AZIGSZRkWLD2X160O6+IF0gxwxOuVIM1zd3XZ7MtrKkhg
# DATA 4L37gMddPvXTcQRTFxEN+gSsCcoCaH//eiJl0cj5Fe8Sbg6CKcgdmQJwpZMZtvPzZAJLlfmXaTDOCSNAFUkOMwXI4G1gGAYSUpU0
# DATA omUOCqaXh6xeyferIPeYYHEDI5tf/aIwS7V34DUaEVdxAcIfRZXR5oS8gQmFCUoCeCln0Q+8MZkTG0MuhMwVerD4q9p9jPWQNalR
# DATA irofdrp/8uLU3z165u8dHz07ODs4Pjr1vGbDfwacdsodQ7O1M4vLr7GwpyVWs9tQ83twA2JvWkdeA3acg7iPA4Bfi531cQLifxzc
# DATA iHgLZjPanwUV0lMqJO5SWOw8niSIjkWIG2sS5K8F9BgUW2LtNuTIjPWIxMVpCwq+I14DYo6egtz39wMYSpqw+htFsKVptXN/DUTe
# DATA GrRakxfifI1Qv4arBioAiKE1YrFDlERRAjt8AfNHJSHNLoNp8rNAIfws9ddYIEIXDBkjSRkDowwEHaprUTAjVR6/zEB2qIXAdzyU
# DATA d8DQ8yviEcSAWHQoAW9Ec12wCxhnCSLMHPnC1IvfgFZM7zEDseQQAQeokB0bCODWBl8TmDyQbeMEGTy+gsDzp7VhwMJpjQa2W5EG
# DATA sBaCFM+gBf6yJoiIEwEXRNtUjygLbXVOfXuiyMhjQTAw2VlwCcJ5GccREQgpXGx2gIhisSDCybMxd5MuxhErraj1RMDmwzmQLECh
# DATA tJcEvo4TpS3AwoxwJUg3EVJDKof9iS3M+sAmqPvxmzCGRY7fxOFiLjYc7moPGRpoUEg+oj6x+AWV+zpgpRjX66XME4kAVJLxAtii
# DATA 5hSewymqNNnUyGCbbYCurCS8Vn1E1DDvZ/0QBSfqDqC6gMFDWjktFdpV18BSUFbmYDeMx7IOgKHruEjouD9xpyPtzKwJEEeIpzi4
# DATA dOwh2WOvynBIM63Ks1mAylcsdhWZd8qYDEh1hD6zdHF5BfxfY1REMq83yAAfTLdpPopFYrMSK4Y0ww94YUmmR7mOuXv6YRSADAdc
# DATA z8bBLbCK3RlOKktwmQ5JSz5KwewElqHUh/jNHImD5ktWgyxcwONNkZ8QvqGjSTKFb0Bi1wlJZ28UB3NtPqFqr0eG3R1YYxtSm9L4
# DATA WsX35rBALNgFR8Fc1AuaNsjXDA3TW5I7iuP4VSFWoQt7EvJCIvaeqDiRssAUW82JRTJOqQ/q17BjJUgY0iswlFAOJSBqeVl85Qgx
# DATA bPtghHaftQ4gR3OyCgIYNieeSZNElS0g6QLrPCNmbORL4MFuXdTZrGaMw8KgOcnMhXqaxPE85/HDDJ5mrOC0Gv4pq3F7oAmJNF+z
# DATA NLs1Nr4dNsQCH+1q4GzweOLwdnJi8Ha0Nyltg2SOYuh4+NOYuDZ2b3bVNJ2ui1qmOg0sZns6D5BhRf6BQpd52UIh70Nmwgk9A5sw
# DATA CZNg7OWqhwiVCNbKAtyS6SXIOFSfpUHuD9MI9lG6bLfogXKlpTMOEPu43cMFKnBisk0QCWOwvhdgKqHOGosBmJPtBvuCrJ9gkkI7
# DATA ywLDSRM/FbaiulDrc3qb4/oeJsMsQEa2xtJQOLFRGmRvapEhstTTspRaIQmB0peOY6H4alBD1MnbkULBFBYF+IGsDXC38HVwyYz9
# DATA RfBTQMEeMKl0ql17rEcKLzIqAAxAzT2rOe3tYY2Vd6DyKetVzE6VGaABFn8bIHJpXNzyQGagT7MIC/xlsqHlYuBAg9BtRQ7lS0JE
# DATA GRAkP4zJg3gAat711gpQrAnR4FZLYdA3AJcQKmwMbIqaGTAcQGaoXvKqr8H8j8fI2KcRMI+c1phRA6ooSDmFA2UdirGGK8CNvWqC
# DATA ZHBbQynME2SG7VIF2GR5nTURHD4ZxxnTIdt3oKcaFyG3gz1ktizvNWAAc/Me9ombW+hzLwXWkM9S9oQwg3EYSeL2SCQlKBqPvaJx
# DATA OY1j5XQk1X0eI4Zhs47HQjojhtLMlJhzjcAis9YajBxaqe3W4YkyuRM2gUPO5uQpId9oOoZmKdp0WlNwPBtzUMtiJnO141S3ldwr
# DATA blZCKU9kvD5bZDPseZ6mrHDLA7RpjRsHnaHKI6coV7lOLCUTsAoUgchkk9sFGfekZ152NyVDC7N6juT5JsBNUffL1tHTAt9SH7RR
# DATA 5o+SMelReRqiHI94s8pq8kNxdwra2b8YF7cWe60jEF6CNg4z3E6DCftFvHEyfY08ezHUqFG6gNb9V3rxxelR95QQHaLPfp5MUPeI
# DATA gnmgvCRimJIJy6QwAgsVLKX5TRxPGcmeDYPlsQfs5g56eXuUYZVo3KEgreYrT2qWe+h1zWK1CfxgMU8BYJkeW17LIzvDeTzcfZC4
# DATA 27TI8bQTMw8melbthv9ZkANHeqmNDzQWd8H6Y6+uf0mxgqhEXSJiVI+VyoZ+BJQxSx7fl8oXimimkATM4Dpl80RpbkxPcyQ/z/JD
# DATA YPNJPFd+FTV+/AbtmwS11AA0BXRgkD96MR0nkwT7cP3EiqcsW3digoJ5Aro6r4fyf6FNZGxFMkvlO/lPLXBI9rGnV3piX9aU/Iwk
# DATA UFDQwYd8nszBJmDN23RenB+I6Wl6AybwJTu/M0/WBP28QcKBAO0oxn1xHYxZKucGpcNb1/qD5f0aTEpUidG2qRNaROtn49UBKjcx
# DATA BDBhMfzCirS2W22HEYi7MWpEgayECt0RhDfoZ5IwEfoRgGQojKOgEQW9MLj4aHJNYXmKBMPcF0OUV8G1+CknbKy5uitYD+NFDssw
# DATA ZrsC4CI+rvyhFH1BTgf8MBkzv8V2xv+JzFgcQxadqjANegBvCReeov+8aDDgdtQmHblWkFtlCetkIhcYw56Yf8Sw9LoRZZC0uVpo
# DATA p7gDZGHRPJmqP1nkKORwZWxMwIagBRrGV8F4VJfdTT+xryFBNy17AxGUOm1jmhtNHRBxlQzJhQFopw2jDHn2gnHozKMe9TTiyEwc
# DATA KCcXf3RCPnler6tkxoIH3mxg7FthTVwa0DuTe5hk4WKCej9q9E54GykENXTxecYOhRJzgXmjt9L3T0lBFCepG8V+ip4WEiGtpoeE
# DATA RVEFQDgG3vIguwXwNhrIQTAShu+/4qARG98nvFWfI2p2QT6t7xHA16g+Qp+HtBGPUmfZUHQCcQxRLoNmG2kxjxrSaBSzBwCGu5qm
# DATA 4/QSxQdYkAGFGAx+LLcPbHd/tBiD9B4TxcBkL2VfSHs0fEDparWU0Pnq4OWxxTDmGdj90GcExiuHe9pN/xmgYDKE11tbWz3cTZ7y
# DATA f5OLVRGHItIY3UGMotBBAgyJUlzNQQeHeWMRN3A5ZJ2jrAGiAacq0UBYLrIegOiHCUiO4iAOxnw1mu+6RTg0Y7+K1h6jndkoKKlZ
# DATA mBCpCCMuEYpEvCibUW0FPbS4NVkAslMvD8dBMqGZUIB+LoKKxJdv0hQAwY6z3TapyAZkDRx+jqfIVclgBFaOqrat0JIuUudtTtw0
# DATA yZjGYLdWBJkyM43NpSXzyrEJa9dp+Ga/fqmSSfbYYWakjqxsIdtETUokciV3FBgWKDp+mnA0DREH2yRZTMpZ8zSfgVmfLvIx5bp4
# DATA lpsKfpEYD9J0jF54SYm515n11HsdxzNcLfRe42bl35mxaKXPVZNQ4ZneeuglUQrJtY64RGKnYzApU0q3MJ6+CVQwGUX3ACD4C4Zg
# DATA oYYcfQP0KJ/aUwLjkjYOGGomfrDCxwWtUuWpdv3cehk5BQIHoYQMpKhpKp9R/Bik2kuCqoOntgD2Q4F/2H2zWYrMLjNuQEky4PAS
# DATA qrajGPXfrk1mL5QmJzqw5FGV0JvtvV9SSkW3KLq9tFWdiFbovCTeFeXysulVMYbY0wqBWtROGa1K0CqWwMtI8jOM4Nr2vKBGSir7
# DATA 81Csh4CoW8t1WEqKhGZBkpeIxwbogN0/GFq8xtyTCDMKPG/4rcagDDATpiwzFXgP2JKYKZ/bCm68vlKBxcojT5BAn0u2gnmARo5C
# DATA Ki7W2oqtsQYTC2usZ+KclFZKzB/YWqYtWsufthytkxgf+gKhjc8xehgNaD7N8zhXQdnARLWsl29ABrO3GwPlvLHr9i4riG7NAzxA
# DATA FKEMmC0RU13xA4LUFgZiXEm+FdmSdViWyyCLxhhBR20ZvdtXuB3QYU6OwDgqGh4cgZ+mBfvJxpuyMo1CdhPcsvfQ8qqAmg8mSYLE
# DATA xfLV6lBSpigLK48BWObKwuIjdkpFNf/AEnZXQX5PMAQwQzyHdV4OT3grwyJPERfiB3JET3EU23NM5M52kBrBXzkCS1qONmgvAZko
# DATA pDWTVk4ecnbmadnu6jxMHYxjhSeJikXxDLP6pnMVuHadRJzgA9r1lEM3pOg4CUqOYkJc2e0BABuSv11FLJXThdWDCUY7UApov3kd
# DATA DTs0STFMfJ2OFxPJA8nnKWYd4TMnPKjEtxXunXprweUlki3GURMFqUERTX6eO5lLSkwL5J5yb7IqRYKRs0gAAEfRSZf6r0iqojeM
# DATA YbMjSsQ3ZSLsYpyyyYHhoCmZVmXLRxFz+H81I+NxDIMFp+CZjYccxpb4Jhpp5LvqCCinZ0vCI1AvRAg+h6UplYCuK6PElavlFrMa
# DATA z8itHHgsIr67UnxZAbYJbEOgm3XMcCNuVuqvKgxWVEGYlqaxEYfAYkQQ7umxCg5uEuVgnIDMIL2KgmtXtznpqizN517VeIytpyV0
# DATA WatLkk8wTXTGnFfufEvesF4R+NEiY6+W6pk780LgS+mEI/dEn+QtVel0xGU445MF8b/ZHAPvJkNLesq6Wd0nHs46GEhPEPK4HzDR
# DATA 8DYOMnacWk1yz/IBKfVuxvKGCBmMd8KEpfaxc4cdCwQ+CH0MqWDkQIw9JXdF2Kq0NwszEjukvFPPKLX3eUtZJtuLwMkHDIVoNytd
# DATA fvXy9fYYsf6j17uu4pCkO4PcnaQcaRcvDWyjPJ1KIgcHl9VYaMfYkYMk94ynSSulRDGYZWtS6UQxX0XNqOwupREGqP+J4s86ldCo
# DATA xRlda85eHsmPsBbGpTOEys5SLANMaVUq55aMwVy5bNgFm4ZhkJO+xGYfhqcxJoDGO/5GWpKnvLVWmnZUDjLLPL0ZtK3mydOhUtV6
# DATA Q9ZYVmzcodg6tCV5HQTNHN8grzdoFID+6iVa/rRVmDIY5zVW8Bhbxt/rJkiWL6jYKuz7D25Vgor5kQemFfZGi4x9bLzS7KLVGoyo
# DATA 4L5lQz5ITwVr0kILJVNwsJYgoNDdrITt5Uv0WF9JJp7kxPH21BmYQsZV9qzwfiYehSg23pDbmsf5rcycchvVkuRkeYstecgmLRog
# DATA ydQLgVFa3lSQ+aB/acFuzSwPqMcblWg7Sjiw5q3YACeOQn9jMnFBoc0pVaT81brQOkKoXIH2yRjblnMz0YGVK5ZuIro5UijHYXPH
# DATA LkPNI165CxbkP5vFcbY+T9fxLydC6dQ3hU06C5BM2brm4FhMKRaMp5LYcFm8zPWVZZhczZxxRAxdlkNitzrhmHaBODjEQrW2eSSn
# DATA CFAXJ74PRGK55SywUCNHt73tGkgkJoFT1D6F8k2DJO8EoYF36W041AHdyI0vLDExnYiDDmq0clC2rREglsSkrLl8MWFlnpoog0Jn
# DATA +nhzPPNFc4alIJMUbZ8Y9oydNILZJrbMU41BzgUTkIZ1L0VihedgwUYqmJMbKaUiqDrwS4JzzL2ZMxDko0UDHDY5Zv9hwhwq4/Ae
# DATA apTJVPYVJwuqaTErKU627kXpYjgfLcacn2988bAw6fiasTwKrjnFnjSCgJjj80IOkdYetFihbCUryQjNi7q/5iDKyST25rcz0tdS
# DATA ziAD4tKpNECc4Tjgza9g910jX0VRF3KGLy4O7vMkaGMEdObNJJ0UmnpgBC8UlLxE8Rt0bpN0ImKesYccAKfDLHLyBQHDLBut0pWi
# DATA vQC5WiyrDzLHcfvNA8q88YwsR2EcLVCjZVShh1UPwOAuptQ1yXD8BcaTVD3yzJMWgDRGbj92NsWSvGed4qG5eN7aAeeusBl6QLyJ
# DATA PqsUGXuDWflxE5hUGuV1pIwwjtBdXsccgKs0kwxt/3V8y8hlVpeYvhVrJQRL8gyZ6pwzs3z6IS/xIah8NAdA5D5eydEaOlSWr9a/
# DATA Ygc89LZ4+QJT9eKiMJHgG9joC2QFiylxUFFNnZMbzLA8xSHxRFvKqXuwXBh8YCbArhieF6enUKhvGJMx7UZJkG6GmOqBB7Vg9Q5G
# DATA TmBpusQkbcelYvZibeFgHOiy81JGchiPTTAbtyY7xtLGw3CB1lLu6bAei75ADWXtQsmdGNm+RezS0KXnrCUmd0g+sSXXtIomGUaz
# DATA eL7AQ65Kr/TYaqWkjWqpo9CFMCeVEL6BFvszSbRdofHxvF1vsEIqOeiGsW13enIabdUOwwOvi7k6WmZ8wNqbQn4TL8ETuyzUcK2n
# DATA KYdELd0O3p7TQVUOlqASd2vvrAJFyiEp1p4djFPqmk64sl2UHlGddMhy4+T4RU1Sd2zoLYtn1cSXM9QCr9CF2mF2d8qwRs2QkrBV
# DATA VIXIeTFDlyxnCUhchPar2TIaC5k1EX1iUKiqLoTkLSFH03LyUKcoIrT5EnhKwxcFPorJKXFzFU+XAjTIpOLxSKcUqCBfhHws5qQg
# DATA klPmeJylpamBAJbrJB0jOnhyizGnrCGznqchZveNRAybrLIgzNI8tzuiZIV79gFzhJWrrLRecnrZscDSjcOncOhl7aNQR+o8dUwf
# DATA 8EZnlSW64BfyZVcny3rF1DGxO2l0Zf0BeyZeiCogaCM3CDCgCeQYUcRiisEFCkSjE1BSAcR6Alz1G/6uiWucxeywXLN+M6ECPPSU
# DATA xXb6CVK35AkvuQ91xGV4q3JS+AQBH2mjXLtpzAdcslgJOxOYanjlQMjJMYndSJRGpRBwFEkFEEh1BC7A2RN8lAtzpdjeBlWZj47Y
# DATA Sdq2U8nJS/CUIOWQDfvZls73YF4XGdJBKewee5VVdradPaqjmex+wyey90h9N5EZTzHyVJ3P5b456FOCBVUR4BIVEU7a95ZSJTCB
# DATA jAWPmnb5DFakhrArqSxJBCcRyAF1PngBbHOSSuJI+SAqxhvM5TgOsjdy0WCQm5HmkcO/uoJGBHXKr2XyVSUSk94IGPAeGm1gOaE1
# DATA zhbHjZpgIcO5UTNJcuQk8VaAjxxCmGFd4qvi4SAbyY32uJlnFIZTpQnI41qaBWFGo+ylOS4hnb1QqV+q5EWK54YUt7WJmw+ZSBIY
# DATA 5nQAnCXg6TWkzHhRlY0IMhBd0TFfSjajhVN91+5lEm66Dj3iwMIzScohy1ElImDMCONIdCgkUUqD9iupFN6ycH/ut7rEPFu94thP
# DATA UZ9ER/+JPkZJpkl2rQWVOahiuYA5fKXTPsBCI/QAtWvXfq4VfpNvlykf4FK80pN4pYpoMpo5xIW6RcCGdDJniMMabnGd4QX0oG0q
# DATA R8LCil0mU220GsqETszJUX5WZsKQzabhH+L50ew18UvPwsYNHUHLLS+fdqowAIEuYcLgRzVYAFlMOYvGTgoSf7iwyh9B9V+CCX/g
# DATA 4HeaWRjXtrYCkgeIa5ggN2akYQADiaiQMZaBSYLT4Qw9MSPIXT8BGsKnPHLdNGXzUPQ5wkXO441sCsKg8GTqpIoZyCk7wAY9mHsG
# DATA wbdudgPy2NyZnl9Vp0ILSwU8scY7iSvSkMcAjxIsJiJ2CQxL2y6okagxUD6faSNSj5NgSvvUh2JBsUkp/9pj4VQ6YclqZ/5USMUq
# DATA ZliQpEVHAmhkyJHWxCHu6VRGUkpwxrKn0NZXERedNWpc20okumlsEeWxiYmiZHLCKeJsowSyzcvSbSyxujJzK2DTTqmIoDMuT8Sw
# DATA WpGPjPqYzkihRrFU/0nD5+kOfatD0gfKihDwUQwnn9dW2Cy5XSYSDBm6M7dC1fapT6talRuvppStEqjRzqLs63wBW+xaElZWwW/8
# DATA CQQsq6ZpidtllS5Ps/VIpSaZrtPJdEqWffSmTikUgADCvzgAlsjWrW3Am0FeJ0NPiAmjdSHRk7cUdHCUW9HKd5cSkKy9kxZ3U10p
# DATA QZJqLSFVczDUSvZRepIujYEcbq5UZqO2P/XYWkfytCMNMlmx+EEUALSbDTInkin7DUwWBJ2b0mccTH2gwprJcWMaH8VaDqqvpqDl
# DATA 1Da0X1GhhHkAY7JOOrAxrkfzZDSulnadJmIRUl6Yex5oLuDHdnklu4SH2ul2jJ9YyNyqM7J8dCdmPwi6nwJ4Nrty2FULHRRfWClR
# DATA pGpjRh+XASMjuVSlm4vemnm6VBvHNS1XclFh88mPQ14ANlRrnlYaOUgrnltyeoFhMS7V+5wzQGCzj5Kpi0L3IIo5r4r0GvAR97rJ
# DATA MZLOPekcCxfRtsaNM5JYIbc16AAmRMUJLJ2EPL9YpowPtfaafkRaymgu60AnCIQ8X4AVmhLOnSMzj0KhZ6HQmtHShNQbNI8kzq2Z
# DATA eA/PRCo6JawNjJIM8z+SSawNByPQhMNA1yvpRZ35ZA2zZmwurwiuSZUPFxLyM71q7G7Y2PUkXwLAmWkTl4FC95vhC/hsaXe5zhbt
# DATA eDP7EfGltxc6Z6VOBGpMZEFpRKg0CD0ATRPnsryPWc7a0FBf5DPTY0eSyjC3F9pa/7p1RMv/C9CVyIJMdd0KrBzklCtUkX+jATq5
# DATA uKi/eN5Wg7xzMzpmg3mNompKYO8LPnvlpPir3EE7bBGEXMKhcCYKBCOnfSgg0TLA02h2koh1Rm93GgK3DDghWdfvWE65I087qcMS
# DATA HwhU6AlgUtnxDwSiPQssgQeLCBFr15ShjPtA48g6XozKBEUxnTI4dpot8mfei26ibZnc4OzpwmHBWM4Js8XHBWCsXS9MXE6VlSyC
# DATA W7sLHWa65gsfkWMkLx2DZGITPULElMHB0o7n8jeU7Ipa8a6SdtJAFOdn6Q3QMhYMBSJTqSXwCpVI0vxmxbkgN9rhyFPFnXJLlV22
# DATA EbXRUJejonWtH7AvWFaEC4/QmPmCQwSkazlIdfcBuoSliAqGDNQRHT47mBDGhrfuaRxLXzRVrnan/hr62NA8MlGZNdbs7TiNjgTx
# DATA KHyYkMsu2WWhWN0ykVXcKGOysWLONwVjULWh/C5WNJb7mMTZJdOMXXOKuNqqjcpZ0ZzBq/Kgpv7y7CSlm0M3hGgQFPZckfVaC2wz
# DATA Ds75wNRU3QCzZXBzGi6ucuk5BsLh79sKHmKLIzrpx44TCjyCtQCsOWJDYDGOPPKUGfUKQ5VJuqDUe9awQFUeLxAuOU1XPCuwMnxm
# DATA T0ET6wqYUIHxis8piX1eqDYqh9O0eI9HI0xwKijJYk8jxykxlHIVDZPjcDoeWTgwjkKeTmWvUpudggVi+nn2+Ga3Yj3gLL0NxhK/
# DATA Sq30ND5rZGDxHjy4bvQKPWOsgYC7G1O6mFrdBFoK96zzcT1efcrepO8UjMGDjwt0g2BQ61KZ6p6llktjw6gjE6GoszQClsJZLHWT
# DATA KUhVj4Mxb0TETKY9V3ZpMhzHpCHR2YlWq+G/pLFzVfRsyh7CNFtTSTAFBRF3k/a2Uh582UEYVzBbpdGc6iXqMYxEh65Y2Hiy0xa5
# DATA qYxnkv9VwoCACfvQhlqXf5NTE047U5rFRrjEjpCvOT97IGziyKoOMbady7rjukkfGmMcCwtWiloD64Kik5V69WtdyQcs30aBOmut
# DATA SbkG1W2Kqq0+ruwtJxWPimRBjj8+wyvBqiJK6h56XUT9U5FinupKkCgcRGWoCqqR2vVlh05Lxua97NluU5qQKS5Sl2VMx2um7JhJ
# DATA c1BOUk+WKFensumAFRXfQaSxSy6nJjqV1HEHUBDAkZn7fAjRwGwpXQF5LvSxeKy6l40jrO+kuc06V3BxDGuL4bskuIICUaHwuNQC
# DATA 5UfhSsoG54xw2t28tU0REq6WcI8awqPLtFeRBbqp1ClFzJFm1kF1opWIIt/SmjtFZg/TW+UC8aBpLL4nDoUnc/atyRkqDNSnYqhw
# DATA gVPKBKISD2TFUiizqgufTVXPS5ov1Uo37/B41/E04MOHVKZ8IR57bmFXPqwhk0n9NVrlNUndLjhGONGANQpdnlHqg3Om94rZLs1L
# DATA EYZ91Jr6Xc42KqirWNgDYKbzbmPWt6dLgPKJrJXpobaKoEoXuGm75M73dIVsqg2NuYvq5G704BEcnSceeKZkrx6kcDxAC2aK+LvF
# DATA fdmR4M11iBMdn1b6qToMtWKuMAf0KKYmMdkki2KQ7pKNjBjrVLI9QqkhgiKrzDed7nDJgY3hJLd9LbqCVnVDj1C3eZH3CF60HNan
# DATA kH4kdEJbYmybSNr+Man1WHXvx0ViUeXztP9FoiO6XIxUFkWRoEz9Amn5UpnDShr2llzXUnCTdS7lWWHA+JBc2TlCz32T5Y42Tu3U
# DATA iwSPLoKA4SRq1lRU4NKTDswZM/GvoO7K5DBO4uvYJEXQnsMC1Fm+CDgxitVkmOQ0dkp0olAdu6ltGIDiZWa+Zp1Wt01hstQwi3Oh
# DATA bCtoITZvfclIpqPWFP0r40GkDtj5uXEupmpZSRetluliNyrfVsOmRIWnAxU4V1VzzraMlmznaQmNUAI+g4/SwHFRMyGLcweLRZmz
# DATA IO4QrO6Ro5viyfr4Pamou0W0wEBrWBcjS0iYpNktnQAtK9TG0TcuOQdzszJ5ODO7ruuQ5EVzhXXp3JSYMhUBWCMwhk0hVUjrLCYd
# DATA yE0JXW11WJWOTInXokEsHhtSWY3RiyLJEKcO7VlJjRLh8ySGNES9URI5zZE/8oepexcYQJMAQgJwFtxOKOcoNeECGcGpmyAlU5QP
# DATA VUrV3XJivLCUQqU4e7xi36yT1VURbc2mjXOVuYjyxy3tDeVcrdNxH5t8isyeKmQu8wT31JrDznQiq6TSVDmPLYnlBgixztNc1Qau
# DATA seDAIAPAQcf/ONFyGpUNrTeo5JnnonSo48i54ocUcy3ZvhIoQdhi8ghEXJVACNQwNU8fsnRxgnXthW7rxq/e3vRfBBmsVrvZ7HO2
# DATA z5UubWo59/Q5CSpsli107E6MZyt5hsxhTENMqD6gGJPmpouRdsk41awlfQT4mlaMh7Gbv6gd63b8Uk2TSi212g3/KPVPF6BdUENY
# DATA 62OqLFbxn/M1H6y1FerOsTMikopZflXZg1RWbUEVSzhUYemMBtCayibDFIYoCXVKvBqiLJh2qyqtARJRyOK42ge0+l0dRkCPj81i
# DATA XMGep3KAXx3gypPJYjwPpjEXyuGMuaVKUY4DQJXzUOey0CdBUzeviVhZ8rzbjh4BELh7QAU7ik4hxQ0RteSoM1FudX6Nouik4YIF
# DATA j2U/lOVGio8+yKj1HGu3wlvAWiaWqPcKCZFyPkSuZmKfn0bbMCWtL3UuT3CwpE1uCiWMMty+nCOpMsbcQ1umxk5ro4F3fKUwvyPR
# DATA sQ9MpfGnmGtttM7V16h82xw9wbtJQ/Q0Uog6lk6McBqDVTWcrVt9k46ny2lY1e8zmuDYnEVdLpZO2X80pIzk6TOZZKtZ5ddrdKKD
# DATA HvJFXlb8ZlUxTS3A1DxYuVOebufakdJjpg8fkzYWFKl7upC1PgQfgIzS5bvkVGmgi1roU9xyfZEUaikFhhmxXcd29bl3ib7aB9v1
# DATA xRuedfHGiitSVEKRdR1R5GjenPGhPA7a1/BtCVIbOsWCNNPXIi2xTMlSjExpSs49HJLHXHrPyKobfviMIZsNnimKYsrg2tUvCjdZ
# DATA yJGp8hx1yv6wz2845T8oJ0yfq1wu2KISr81c9aELKlqgi7eQhk7nfu3cKbWnHoEC5Ekd5EmwQvDyl85FV47DDeeK8hTITQodPAdL
# DATA LpKzYoEpu5ZJX3JZl3WzjfjxHnP3ErNzjA0iyuAv1XQEFNjdeYQA9B9IlUIsHDVLskQfx5b0VXNJEWIWgeWsUnwhwmNDeI2VJze0
# DATA 0BBAs6BpTERnA/mWTXXIUlEYoIfLwJJuinSxgPkjeagW0wVWU9Tpgp4+RyDpv8rY0Pni/IJ7ZK8cYV4BYWuy+/HAi/Gns9Ykqtfc
# DATA 7DeChrPniT1ZPsQVVwaJS0cl4ylAPQ1opirTORD4zoVL8yINeYaGlpMqtWXI6Lq17lbi4ZVB8SA5mQzE8CpVITDVF7k5NZheGZgW
# DATA qbMuaYO5tJhAO29u+T4+eBKpu+5GCyzW5BXvknt4L2BPcmyjroupvLmt5OK6cxMI3XC9QZmdRmRFgpSaxXih3tUbysNk1JdDWlql
# DATA 4OuZIGIvxT9n59xSTSjJ3vbsMx9WqXYQqPYblnpaUNLxlLokxKclOVOkj8rddEr606TURZNE4qAzO+SJ7K/b0IcDmKS+kuMByPS+
# DATA 2D/Z9w9O/aNj/6vdk5Pdo7Ov/efHJz488F+eHH9+svui7p8d0/f9n5ztH535L/dPXhycne0/8z/72tt9+fLwYG/3s8N9/3D3K7wX
# DATA 6id7+y/P/K++2D/yj7H7rw5O9/3Ts1184eDI/+rk4Ozg6HPqcO/45dcnB59/ceZ9cXz4bP+Ert96AqPTi/7L3ZOzg/1ThOPLg2f7
# DATA Nkz+2u4pgL3mf3Vw9sXxqzMNvHf8HDr52v/xwdGzur9/QB3t/+Tlyf7pKQAAfR+8AIj34eHB0d7hq2cAS93/DHo4Oj7zDw9gZtDs
# DATA 7LiOqFFtVe8IDPT/Yv9k7wv4uvvZweEB4AvvDHt+cHYEQxDudhnyvVeHuyfey1cnL49P91GYIgqhE0D4ycHpj32YgSD2T1/t6o4A
# DATA u9DHi92jvX0cy5qzB8uE0/W/Pn6F0gLmffjMQQoiat9/tv98f+/s4Mv9OraEYU5fvdgXfJ+eQafe7uGhf7S/B/Dunnztn+6ffHmw
# DATA R3g42X+5e3CCWNo7PjnBXo6PkIR6DT56oANqhyrfHdnFEVLP/pdIG6+ODhELJ/t/+grmiRTiuxSCfe9+frJPSLbowfvqAIDCldNE
# DATA 4TNR1OkVeGCI4msgr2P/xfGzg+e4JEI0e8dHX+5/ferZGAEcG3Ld/ewYkfIZAHJA8AAEiCFcs2e7L3Y/3z+1qALH9OTS47p/+nJ/
# DATA 7wA/wHOgRVj8Q0bT0SnMFZcVfpBO/F1YX+wBCZPX0HsFmwCJ70gRDYyNv9nAVs3YywTpHx6fIvV5z3bPdn2CGP5+to+tT/aPAFG0
# DATA v3b39l6dwF7DFvgGQHP6CnbfwRGvBs6XtvfByTNPbTCi2ee7B4evTopEhyMfAwqxSyI+ayW4xWmt7uHi+wfPYai9L2TZfGcbf+1/
# DATA AUvx2T4023325QFtRRkHgDwQnMDsqAfBI1Jev8EGJF7+oanvdOmIkpFakcPq9EkobDZ2SNgc2dCFWzhPW5wQw1i0n3GKBS348BJX
# DATA VZbceOG8fECOE8w9VA7jG7aCFmTukXHD2rH0FNyow0NYp3Sc8plfPNz0hm6DyD30mw7zdIxVEqhoNCsfqHIn18nYgr3EL+eYvSoZ
# DATA 2TkTZg6juIgwx9rzQiEynRKBVR1AzLuFbYH8aDlLb1D8gq+l2iUMcObfmTp18DVKsSNQR6X/XIcf5WoiuTlyZt/BwJW06cYpCa8J
# DATA kJd0aDUHUZxK8G6RFw4J1yWsls+5mBRmeF5ROEZnCktINZl77pW0rOTE6l5yvhjDunbZun1aBydzcxbhTFIJ65hxH4gv2eil6lSc
# DATA 1utV6ugBmUR5MMKJIbz67Ym+WHQuR3Ao48w6fcGXzmC8UtVgH996pEyJM9wq/ujWW6aeqIv8ipxBpFSrInpk46yF5urKMRuxeOXh
# DATA LCXfBjupVMGj0UIXtcXZjFDbBJz8EBFJ76pyedbcKzmdJJNuh1kSjzDwFujaURJbafyocNH8D7G43498/4f0eqpOYf4ITbwkV90T
# DATA HPYCb+tbpp1lTea+cyuzl8zLg8+P0XSD/PGKeF2ZJEsGv8m3ybyqe1S4tmyhNJbnbaanb9q6wkCUOqSlzE7YPrBybK4rRQv5v1K2
# DATA ntr3E3M/yklu2M3IK+pLgMtV6pJv1KXTOH6c8SN32NO96WjqqqxAm3J1erubaPlg355T/81gkY05oGjMion9H17N57N8+8mTm5ub
# DATA xuV00UizyycqE+jJj+gIX06GgFOBBmu9MHekIAlfS04F+9ElnKVTLOmFF5wEM0xqgrnp/AyrHmMYmIsWGVK+7fgeN6Wn73S8NYji
# DATA Ut7udfPJXElHliG6dAzf6s3ZmarifbkXPLMpD/qIhyrUwVSOd8yYe53YVa0qFAf+mrrKi1xmfE4uDqJcw8AxRmDi17Gno2CRThDn
# DATA K3i4oPxtbnnDpbynFJijm560KUeSlxQMtROG8XwuWU/mvK66gOkp0YA+frChDEsdYC0Wmfu6gHREI2EqBsSlt5hZIp5sc1OCut8v
# DATA zmqUVYe2H2xNvn6NIpBYDYqroSluaHShNZNOYV3tbt0I8lznNrj0iUTvXC/Jmgz+IBan3kd0AzRgwntwN3zvD//+J/kHNsjB3n5j
# DATA Ev0ex2jCv16nQ3/hX/Fvq7PRUp/l93670/+e3/wuELBA5QqG/He6/t/3d+fO5en6KJbnncSTaYCxIDmhzUeduYgou0PH6XwOvBez
# DATA uafxWM6BRSinKduNfODUyw1pl9NIalwRL1nfaDTXMYz51Jx1UVoyX5pLJSdYhZErO+RmywYFLn6Ssbh6rStnoahazCRV7QUM0W40
# DATA tbdPTqlh//w+jI2qKSiDc7oMyPSR3kzBMt/bP0JF5TNQ2DAHOx2HJ2d7Sv0mlKgy9+GtKcmngOYgGsBsclq+Onv+8vCpBEEoKxIk
# DATA PyDuyVTdgXmZiSv5DJNQ1jkJRY+CZhvdJKGupqK7fBDTatFA9rxS82dAt33FrC9Bc1gMG4DEJ5lakyfDIHwNndfvbwULiQm9DzWb
# DATA UmHRkiY/OTs8fYLLtY7okFgMnu+hWzHJuYsl+Jls5NDNvSPZ767Tu9XNRrPRrClUKwJrgH2VG/qiRd3bt8ovOCTHNBCj6fLvZP/j
# DATA vZSYQNUIf5r/2/D/drPb77v8v9Vst7t/4P/fxb8nH/snCyoJqIqbg1XJKRTEmsDeo1qyx3wBpa7/cRWAiZtj0V/0XYV4vIsOGABr
# DATA /fiJV0G/DJ/LqjylhOS5P8r9HaUnVyvIKrZHeaWmHofZ7Qy0z2IT/tk0e+u/zJJ8EuyNuT4Lf/Pv7BefgKn8BNRY4kcDsOqxcN6T
# DATA P55R0ychvWl6jIbwbrVa83d+5L/1fPiHyb38Cf9xK7khHZoeUeSuygN/2uBeJez8aYN7/7QB5k0yr1Yaldp588L/9FO/WfN/tOP3
# DATA /U+trvFfEAUzsDy2yQ1WfeQc5KX12WWl1mBIXl7Wqm7PAry4Dk/nmLa2TSnCYBM04ul1Az3Mn+2e7g9enRxicYw32367fk8fZ2Bp
# DATA pIv5C7y0L9/2W80BbFcwNEA8Fh5t8COnr7s6rB6YNfEk4NnCqNVV4NQaeYxW38sADbAGGFDVCr9bqSE6K+zuq/h3NTPKnb9N7J9u
# DATA Yn+qfxaH5pTckIZ4qrKmNW55B3b2HJQMg0Q0q2/otf0sS7Nq5ZkwSzmVN1YlcrEaA17LSFvn1rfnUVG9e3e1KtIcFUjeu4rD19Sp
# DATA 5CvnPIT/9s578oSVEyWyOAAe+ad/emgq84FxTwUmAs4lpaMglOPMlXJ0bRPoTIVYWW2Bl9IM9KdjKrhHDkww57GWcYIX4VBpZ97b
# DATA JBBNffmn2Beejonw/lpfrtTyJ4moLJxpxWnQYJfL1Ta6UEpDdpsZ5oV6EzcVI73SbrZ7za1Wq93cAPIZxFkwCMZo1w90TuWASslX
# DATA tq11ElgIqflisu1XWlvNjSgYbraD0cao3eq1N9rNzsZmt9/sb3Sb7c3eqN9vtTbDzV443BxuRJutuBm2t7rBVhTEzf6wYmhKnZxV
# DATA vQNxnztkXemEUb89ikZxP4q7TXg96EZbcS8Mg1Z7sx1utnubozDoDYP+Vr+zGTaHAFF3oxlv9TfCqBv1K+42qYSjoNvth73hcGsU
# DATA d6JRuLXVjoKNqL/ZarVGrX7Q2op6rWi0gZNpjzY3Nrr9Nsxmc9QO2kHQtfq74I93de9Osbucb23fwaMJixiZ3p+cHh81cmIPQL1V
# DATA +r3uVwd1/5qY4vx2FmPZDH9nZ8evDJEs5xXgY9eNecpcBZjnNjRWQyD92AMwD2+E5L3/Ah7CVr4K2t0eMC+u91plqHjsWq0RJZdx
# DATA Djv+Kn6DG0iVZ1b37sXRYQxaYK5gnQVzHPD8oq4C6EBRdzUhkWTkc0P/j/5IT4ZhwwlxNd0KPvxoNwMdtZHk9FegoQfSAZW0mIbY
# DATA A/ACefbZAv1F8BZ/UJNwCBSBOi8gGqGuXQCoV4QSgaNm+BZ6dKqMUixeimnB1KaBJbn1MKU4OYcmgI3zRqOBw9R9/s6AaIYXj/P4
# DATA UcDxWPyacFN+7al3Z63OGFQDhTWDewflHyHKeZiK/5d/6X9EPzcowpF/Bap+tfIGtn1ruwJTk6GoCQ/O2BjeYvmcHV8wj+ZCVfpB
# DATA Q6jaAzOggoy611H4NGjcKdDjJAg1PdYd8bj78uXgdH/vZP9M0ykBtw7d4ATWr1sVTavOOGEyQ8d+YahnMf+eXFcrQZyvw4jrl+Gk
# DATA QqtT51k1wLIJiPpAsLbaNdUtvQgycb4LVstZcFkttG616357s+aukeAH07+CefVcOpGpFDrAl+tqHCpWVK1d1MwWryzmo03E5p0X
# DATA 5LfTUNdM9/NpMMuv0nlVsUq1+IwL2tm4WmC5YURn2PjBXyzi7PYkuHk1xbBXde10/3B/74xbDiio8/zk+IXtqRyw7G9IZ19RVgu3
# DATA 5yc7SiFYcxaCiyTukBA/BR2C329Mgll1TrytYQZVyLO23QzvMgfaPT+vBNEkmcJSEQUM+BvusIo2SgewOphDl+tWJY8uLmzGgNuD
# DATA QGzANqviaKAtElcp/Nq6qNUsfcToD9UKQDoayyXGGMMObwXlRvUw+ECHgZG3+I/c7CDTKkmEcMNCZvPBYsHf8CFCgp/nWfrTYDpQ
# DATA JZXxp2sMPevG8FE/vDAyiFCFA5R1ql4YIJvBH7J0HNtv4+ySywFsSyoXB4rjAs8oL2NWnvCMbRKwJIL9czIdYiQOtpJNH8skcB4G
# DATA U4zT0B0hSTyO8guLE8d4rhmYLuHV4fn8tizIjq97YaHD9ANC1CYnEKL8teJ/Yl54WuhSyW9DIbopaMbWQNtWE4YDnwtEjK6nDiV+
# DATA RF3DJOhbAWKik8oqIqTEOKydyK2e6szhp0J+Bn5zOuYellARlhDiRY3T+3kCtyllCj9oUbaC2eM7P2j7xyeYvfIZhikj5HODWZpT
# DATA +h4RJHOROr9TKyJfjbWj9cJPG4ZCLj7VwIBoY2rBT3rKxHhC0oka1tRqwHDx2jB+9BFsFWLR0SCYI0wsPejbRUMVKaiGtZq7fDJ0
# DATA A9P5pSczMP0Y4I+BPTKtLfT00LpqJUMwgPaFQ6VLmEoiXF93/OWZC20hZ0Di5E+4D+BPscecgqYx9ot6jdqy51ivEL7L9C9qF8UX
# DATA YWL3yp//IMT2g7dqCLNOlbXKJ+En8N9a46cpaDeVeqV2x6S49oO3RCR3a/9hafZiQiHTUWzjs9uDyOJCBTaDyAe2gqDWCh6Cks1Y
# DATA 4IqV4it6R7sKLfTe4Fc/bQj/g9FQCzNP9IMGWH2XoASuoAwZm6r5TFPFTnNbfy2ZpjSTqRaHLJuGnoo0AoF9iSBb/Js4nPX4QWrG
# DATA IO+CI9SxBgleLAOexrfGCqLIGWv5jTtv9TcLFbKRULsok62ONK1ZG5xStNKbGv7nnH9CPZ2Vb+u3AmRMkeeizWG7JLowGv4y5VNX
# DATA F7VCN4aWy7oSqYgK+b6SjEsdn4clPiaXvksUJ1SKGCRqgtILfWno8ilaQAK5M4gzkbuiZWY4OO5Q4SR17eTkSW9bk79zWW+pMKg5
# DATA agSp+GwrlCkQqgfr/QYPXyvjB7KaaNWRScUdl+0fITbKW0P+o9fDFjnl2048n+PoOUsyI/RsKBkpMHMEBhFw8XT1JtadaeMOz+WW
# DATA vyANCogyPbBMqZ6zgUv23wU5LIylaVGrhg7+g29clO3ckt9o4zH2HuaIIiMxqKJRXpSU8LmyzT9JtyJY/Epxs90VKPau3AAv2GMY
# DATA oq3aBriyaYPs8vq8zfsHoI3BbLi8mleWtdaJ7Zp7UEfTrUmigw0pnjLcN1PKhBtgyQ+uZDXAgCN8FxE6YIf2wIy4VlkWpsY1iU6e
# DATA UvmZ4FWEWJ5Kd1S2bbBVwwWkZlRVb5n4WUeh3hvuPJ8udf7Rkz8/D9Z/trv+Z831rcHFJz940sBkVTLwWMpSNxZSVlESHl7EDKu5
# DATA 5V8tyiYz4giGu3jb69ypAWkYtQq11YPwjS3GgxsaBypQJ4FdhhPxtpkQhQQlDOqfqPeR1s3vjfwvxpWyHpU/Z5Q34jew2PkpEDS7
# DATA oIDHw69Ytuc5aBvW70UDxrK5RtAVdfnpkvsCeqKa5tUn32TfTJ9cwqb7Zgm1imWKw1f1BqCc04c6DIH/szqTrjLs7IJFHZfAeqT/
# DATA U1oXPJ84y/OLknXXsBlzoLjoqyQBVuKZGlENguT4Zlotc8vXmQRg2mVPz/HhRekyaDB5LKT8EoDpYaPgu+d9wo+WPO8fMlk3fmPT
# DATA /WLKYNk3RmgSNaTvf1LaJ3non/qIDzSGnB3jQIWk/1SHSdyGVY2O89YFzrhCqrSop0tiYFmNJIVOL0pjtgCaKtmvdyUaD7Nz7bMr
# DATA 2JBWp0rYKemRz6N0MW9gYXzg/V8i76DD1RZ3XmYlOU/Y6tYIO8SQu/nKh9JRNy2y6F6vODIviyt7pbBT03VkXeloEogoYqkA7EPj
# DATA cSCwRLLqOqw7HHaZBVkeV4scroleMuJXFnIKIGln60Poe6nVEnLO1OVCT3I5YZo4BhD5qmiyJSk1RmndOhlgaeq8twqiRF9lx35i
# DATA VkQaFFatxhTfRF2TUJGO4wb9JA+syIoVHP3UN6tPJCWhVqYqerMxwQzXyxidBivaSlhWR1SNX79ukSzT6K06Nqx9quIyxhItVpoD
# DATA VqPBsjQNdHbpoMGbZL6HqVw7fuspaJMNKfov2QWoQ2HGLsfTq7i4//b5PzEmJGPseDAObpFsZrffbf5Pp91tdQv5P+1Wc+MP+T/f
# DATA Sf7nR08WefZkmEyfxNNrf3Y7v0qnG97a2toLvpHO53K0hk74JH5uGTSkEKqDImTU4L55loavsXYS7MkGdOepMqLZJTE99R2T2dXn
# DATA 0XSCvEJ9/WmOt2jz5zTnkiY41jgZqqKkL+GrapLpPvPbXH3EygvqMzoXPQ8eUkwUtAngh3NktsAFq9hTdTBAHjgYoJ5IV2sD+wJo
# DATA UTOr6WHwzo+JVFix8xCNEePruU0mAWZNUuJqHg+QOXmeF8VYR3c2iyMVwQarFnOpbmrbympLcsUSVRuAUh5bViCCju8BO+TAL4jt
# DATA Kv4IPdZq2xfYlQp2++p3ulrUirvi2umXSGcH0UVsnlqtBmkMPHMZpnOZG+pD1tT4inS00xKJ6V6s7hkrUi33/BZk17Z/T/fkZXHG
# DATA aOC3vFpzbGeeFi+EWhukibzKHsmlBdFBJCTXRhTHM/wgrWs6ZqTuQEuUeS6JS/wzBgbfglSg0QEkMz1pcF6BPUgkWEFHlMyz5KE9
# DATA bUCfeUIFRAQIWsDzC8davkbXVmy1YgD5Z4Tv/MICq2R1qKEsD4lK/oW7wUg/UA6niUyjyvaS0sqtzyucjWTPsvjEmqIzA9LNAf6q
# DATA OMEp2prHIJrneaUA+/f9U8EF3WCPVb7kzCEnW+RcEBgzioix5E8lszqKw3GQWWUchvE4vWksuXJVVoiDTfaCLCHyflInXFb0GtKj
# DATA 7VILhLd5pUglzs9F5I2ovHS6mD0Gc87ELDKmDlZR8L/G7L7tzAxR25vO0HQ5xA8RdiWKcUkZYIvII8xRzwbpbC59uxNRdGw3uzhX
# DATA nZUQ/IqGxYk6Xj9hXaB3g2gCpVXNKyEvrYidKnRGMhg7q8xoudfXQR/lD3+xSGIwiCRTtaZYMWXwRfkyU7+wwUDR3BinQYQcs2Q0
# DATA wCseTYCRPobOQHgywHobRlX22ko+MdklnCuIQS3cmztH6TSWaY2kGD61lBPx8pqBcxzAJuXpy0Nerz0idiED+uWQWlZIDL69swnC
# DATA BYGPw1BjfhGm2uBJNkRqNKQpcz339e2iU4m8jMZaQ4aDDs3HjdDAk4KgVw2iJMMFrNSWoyj+x4/sS+KHHDykzlTCcr283/MJFj3m
# DATA fvnAJr8mR3MXVOy8iPkX+LsIlYsLG8/BVLLrlFbCPr1Vagk/Fb3EYU+ExMIOFBI9ywTZ8v05WG1K5qMpPVBSuYpaWV3fasqJzDut
# DATA zab0G4FpTgeFdriO1ySFPYKqbxVhkvbU8uaKzuQXG/1Qd2FxH2enMgSr9ihsIgLO3atEVFQzFPWSD92QxP4AhqKSAD+jBikdE1Xj
# DATA dx6fj82Mx9VQKAErDdg762QxnZIHi63oFa2+iIPx/Mr+BZsscEeieDqiy30qV9TqVlY8JPoSqErXWx4WyexbAEEpCVM1/kPDD7M4
# DATA eG1yxnHx8zEoiNW2MO4Ay8J+iRQr7pK93aPjo4O93cPB4e7Xx6/OBkfHZ4OT/d1nX1cUo5QDz4PFFItmVbM0ndfN8Tebb1oskuww
# DATA VEbA9pCXGpfjdFjVL+IeWv+4UnPFIN8F1cAaDmR/VeFLnIfBLDZvIqlnlfVvoretzh38+aTCabcN9hHL6I0kH+S3EzzKXa3xBZxz
# DATA /QAYF/94jxSoPcA0BS942gNm5z/BNM/w9WKWPwEqwGtO1tmLUYFHGrzi22LSNSavEaRJGsU7zbSPJxn4Qb6DvAMFEpg3g/Q1fa05
# DATA hCUdcbSiqAcZIFU75GQUNaqqX1R0ZB0dWWiYNvA/HbA3r+I359ubVvia5gFwWa8XyUQUOqETKgBiY9WWpWCK7wp87AeXhDBVZ5pu
# DATA XqGbY0yhZKqJAsbetaVIk01P9I0LwethrGZJtFNkt8MwabnEP5P+WTzIV9GaiHmdTxWA4kpHkvA1PBWz4nVLc1naeQdHX+4eHjwb
# DATA 7B2/eHl8tH90JqNZ3o0d8ilUCV7goHSTM2hYlQsNl2lcSu7uYyL6+0B6dXS6+3x/8Gz/5eHx1y9WgGT1WUAx1iqNAg6fUVy7jBPY
# DATA IMHKEkwoAUrsi6rLCCqiOXzTyNRhYOQBm3dn8N/e3Z8hJ/imgcLH4QdlhotiEZL25Vf2gii6RRWkMaRr/tbp/s7169m0UtaBvmRy
# DATA ic9wBQ3+Ffur1i5sbdbgaEmpxX3hWcKCesGlh30IWz9Pfhb7P/I3/Y/9VrPdUX9sDJvO713lw/3Pd/e+Bro7en7w+eDs+BhY/8nn
# DATA +xW1UdROxVizUep5F+hnSU4As8w2v4uSc4l3fmScHkfUe6EFA9Aw3vRsCKKquCe/BuRda2QkKiof82oWRAT34KC9IIRXEfbJ/ucH
# DATA p2cnX1tramBtoCkEqor41EiBqfJYNW4f8PlmzFtRio/tRjJdufYrOi3JUhAvEYXm2BdjcYwXJrjOtkBhUo6qSV1aHCyPn4v6XGrq
# DATA M+CULsa+RXrf5SiwAnxawuxqnuL3/T0ewtxJlUwFFTpQM0/Thr/LjDviWk5YKSafS0mTYCp9Ke9Q3UevDKvrdcms5gu80AfA1U+t
# DATA K57yeYqGqvZteCYf21Jdbdcmc80aqa4CJjLpjymJVZlh8GyarlNBmBlemRvr3wDOdULEQmXjrq9zti9+ZrIkIHS1q6Lia7xxlsNH
# DATA 2kSLySyv6ldBvE+xDM4gyMMk2SHrgF9lD9RA2WdvafXkVAtsBesr7gdVxq0qHlOLbz+x3KdlOZHGe1QQjg5p3S0BpZIGnKGIrboO
# DATA Ms1gSWJeJtM3ZPhVarUSldF072x8l6+uZsJLnqBHsdLlbbPMR06PX53s7a9inYan6PX+ZIdCtaBXieYURIN5/GZehccp6jM7GFxd
# DATA 35QeZnhBekapTufz9HUsZWPpE3EYjOJFaPVklUrl/M+/ydcqb++e1i8+ga91a2B2xX5MDiN+HfqpfFr4fm6+M4Om7Uij32djr3B/
# DATA PNr+Rtis/s/QU1sXN63lsXVAAkSe256vvAiU5e7W++pej7dXtgse4ZL+nbzQF6JPCQLE6ljl8OS5L5EzEv0Kt+WSkWL2K54sX2YI
# DATA tYISZw2jXtvhnZlmutwI+zrEdMlLNk7B67Hk+XiEumg9VjtYQ6qUcJZC9+hn91l3upGzEis6M9qiDG222j3DoxonccSG/A1RNJmj
# DATA orjba2re+EWQS1xgZdJPCalUNYSwJRpPNMfhX7Tjqvbh6iivslhVFrPOxA4So7di+QQsetZvy4cn9KbL1bMy86Uqvyuz1mL3mW3P
# DATA PFb3+2x378evXg5e7p59UakVwCuxvlfY29I+vIK2VWoqqqE2s/U8qxW2ZtdZFSg1rp2Xl6AQ0ZjwkcXztxU6qbZtL6xK3ttWoeAG
# DATA BY35V17yogu1ggOoXoxQxF/9P/Jh4H7/bsVOFLe7jMQ5PWrmoMCDDpZg5VBlg721FMxtokHDf1AxY5fvNs/wribs/prNhgtV/sLl
# DATA jbyNY7r0DmD7WTKrGvjq3NUKBaBIYSsx5n+0wyOcK/RePEY5EK0Aq09+vv9s8OzVycHR54Pdk70vDr4sqgglfhTbS+Q2Jpwo88Rw
# DATA Kfbw+58BR9lXpQ2WkcXMCstzAoujnmqlAoXGLtls9+pWZKWXwa/m5vJUwhkzFcxYqlbe/b/v/+bdL97/1fu/ffdL/90/v/vNu9++
# DATA +9W7X/HHX7//j/Dlv77/+fu/gjb/Gz/47btfwtdfvvs1/P1r/Pv+bzkBC8lLeaScKJWq1ygR9nEcTBezgTHWig5NJ9izlFeBfp3c
# DATA 11keaB0ynya9OTeU66q/rrPI4Y+UwLxkAyMDUX65hmVurCLob28BLynWblc8r1LjmCWKPXvU0t5+/DHbuZZzbbvMO3ZXsJ4Jl7Qa
# DATA Rkm7uNcnwUPH8XTJJue6w8qccc0Iy8JZTEmPwxx8Nrst9zTlHrLnzUwET7iUyrlS5UuzP3/H5PWUePOKJrdy7unXSSGNp49zSD/k
# DATA ga1ZqR7xlLwCeiTlzJ2iqTsGO6m4O0xS0IMu0W/l/VztwRXH0Yq94oQV7A3DlLDjl7l1vGWKMEtdc5baV0RVQjj3zVPPjwIrB0en
# DATA Z7uHh/vPBDgKq8/xBqz7nL11NWUNzcO7AmYFnaPyzt1vf3sq+YD4z3JGGPRqwSMmA2KWpoTesXFU6rr+NkEg7IvEj5nt9/39N3i6
# DATA MplTdaNsGoyfSDVEo4xwXg1djpOM+VIXlrnfHmllCMABZLo6/sSrs4QBbGZ0syi+Vihzf32EM98E+CzVN3HSH4gK7ewHoUGVT3DB
# DATA rFFAdXQEqxd+7GDjfjc0xxufHeDVH8cnX8PmGLw63TcQlo1Hd4trlD0Y0DCTP0M/DW9CPaJyukiGBciu0AqwWr5uPHb3uASO2uOS
# DATA M4oIZjE3vFV5AOjq+92HlM6AQfnWxGTQO5sqFQrwFtJ4WpWvxAHxuwGMxkSzdnmLVs531/8sWP8ZngAzHweN9Yu3zXqr3b+r1CXf
# DATA LdNOG6UgWQM8Rmi8PDn+E1hCoBi8B8asJOXb7/glbmB+TKGd8gQFyXr4vfmKnZwm1FVsnP6Q1ReGr8xp9UDUjrU6vJRFo4bv2VG7
# DATA iYOoO4X8Uh6vbkshbi4lH6y0T2Z0qxqeu67iCw77ZMISUFYzZa4rygRWVxHdrtgFntW+fYn3OlA/K0Y4b2pbFJM8cEDH6VxnWjdI
# DATA Vqm3pLk8lDFyIZoDxxyKfbsd05rajiHuRHY0+UaWMwQq7B+g9AByDLhZEatdBfz+A9kCtRIzXSCx1CaJdCpj3donq95Uq+e+yN/u
# DATA fxOLAxqvAFpV4hDAJG+s55PKdyEuLL4ji7GtMIrODl4RakufxGmgTtNwkQuvPKZRJKFlG0yAtzcJy0b2lHomeizDnSu/Gh4dDNAX
# DATA OZinnO2OtFst+Pxr9fucLira9iweBXTvGtjsY7xGQBczxF8yVRoVjxKaYw/sEKHrUBpLARU1sWm8mGfBeKAmqPrLeZbnpH/OxB25
# DATA Em92gPH3iYlVtEQungINajhqVgA6ux1ojm9RhcLKI+LO278nk1vSDf1la1o3mQKaBqpdyfkMmwsryWJe+WinLEBQQEv5mpH9TYtm
# DATA AobKKWc576UMkFjtxu0hijKss7JqLC4gxwTXjXGz7OQrCGTc6CxRJbkRv2w0MXfQkqA2Ggpqo4sCeeh63hSw1g4H9VvaFB8pXDjB
# DATA DVs0aFrcXvL4+coakxhpqZuyHHDtNFxMmfqMQuDsk3tFbp0VAZvKbgZlSpNI3drSqqgXHlSVJKPb9bsQzy46MZY6Xsy0ZgUmWq6/
# DATA DBfJOOJvswVnpVLFZ92AMnWRMmQkZ3SRIo8dPdJqXBiDcsf0/sFwfSyjuv5ckynr5v4aKEpfWw69cj/LhCKVIqq69bmyIi5KLYjz
# DATA +6yHC285e0oOr+5YehCfwS87ZSJ5PiuB2Z9eMyQYXAXOJe3VKPc2t1FyXjnA+uDsozNvy4/lB1hKvfh0geHJgG5ePDj7Wnn0SzLB
# DATA gE8MJDjsa8Crkt1zhNEakHTy9VmMtxpLio8kq9v8YkWc3IqRcxyZxysBBsnndwXmoaj946Fhh48G6KMdG77HLsaz470fw0p8eXz4
# DATA 6sX+YxZEKePGxsaD36eKlMvHtWwMmT2ZHjZhRRX37JqSmHX7dJIjXZXBUSoFRPVQvXjuMn6Y5Nf+HO7LPq+gVZvlOyryJ5USCfNA
# DATA vCOhE+fz2xLSA5hlbiSlTJKxeqdq5lUrC2qUizPdcd3CS/myaxA+YhjK17qguKi4hn67NF10heSlIBxoRNsPTGI1/G47hqnuL0lf
# DATA p5mcjVcy2pHp94cEKe3muiiBHe2rKBhLtYIPV8s4jk31B7bvq7fm36u+lC27fvkevckZpHwZbSWu7lfRSKljSZa45qh05Zv6AU2M
# DATA +7S6XHrZ1UrRaipJ8Fda6v2J/rrVCvX1d2FeBWp1ediSleykELi7bvv3oPiqzWP5MR6jdy7rnEqL/EBN74N1zu9O3yw7YbbU0MTm
# DATA jXpaDCqVR0E0I1JnkrxHRY3sxhItkZ48D28aHJD8GAxIzRgMUI4PBnKMm6o2ZHSohSs4NHazywWGcl7Sk2oUaxG2MxgALxkMatab
# DATA GPQcBPJKFRCJ4GGhXVBsdl4Su5bbTyLLo7biXfsMSXiVIpJ3zh9zPOTi/m45U2Hd5FcFVFNvp0IFnwZYrFC5dzMqHC0d0R/sSiU5
# DATA OhyeGMpl3lCJENJ9gUaXsyToJV5Ffl8H4rzVslCXKjDx5Ef0YyeI/D/vfvHu79/95v3//u5X7/4b5oX8AjNG3v33d79591858UPK
# DATA Zi4fjxFhWDUKZd0/PpUPP45v6dOSZ/30FiY82X+DB1Df/X/vfgtj/9X7v3v3jwLDP8Dgv4a/v/Tf/0f4+N8Ikn/wMR/Ff/dP8Ms/
# DATA YILK+/+DUlR+0/Df/d/v/wpb0K//GWCHZr+Fn6gn+Prr93+L8/r/Kcvl1zizp/67X73/axz43X9//5/f/dP7n0Nf/0IZMmrI938r
# DATA A2LqzH+ivn4Fn37+/v98/zfv//r93zWALv4nrP9yFY9nJPKnc7xeljTE7/j+x95Gu1eo/9Pqd1p/qP/zXfzDAmVr5MmWdLy1bX+t
# DATA 3+r14n6/u9nphJvB5iiON0ZhP9rq98NOJ2iNOv2NzX7Q6jSHzXZ7s7mxAe3bUae11elsRc2gt4b5j2vkNF5TF/WsyX2Ka+bmnjWq
# DATA pgg/bEB3mypncs3A0elvtfqjCKghGEZBM4xGvY1oGDe3+kFv1G7BW1tht7ux1Y1GzX6nP9yI+8241YuHwUZvFETdNXX7DfWrrzot
# DATA A6G/tVECQC+OW8FGEMThMNoc9oebQbTZj6Nhr93eClu97rAVRYCQVq/VamEpqyBqdzaCzihshr3NaDNyAbDv2iuDYbPb75YAEfeH
# DATA fUB7G0bZ7A+34lE36PXCraAdb3RCmHDUaXc3hqPhKArCza3NZhRshZsbW1tBZ7gBazIsAFFS8KsMmFYf9mAZSqLNbrMV99rDESzK
# DATA Rr8z7EW9uLfR7Wx0RnjJEhDAqNkGnG1stQAR7RHgKo5arY2NfjwKQxcaZj+DIV2xuQqSVreUOrY2gDK2mhudOOq1g2532G92os3W
# DATA BqCp3QtaYXtzY9Rv9zaHvV4QbXRjwEyn3esgGbe2wmjDhYTuuRuIEF4BSWerW4aSZre1AbNvN9ubwdZmGGyEraAXd3qtXh+WpDuK
# DATA t7Y6PcBPe9gGUMNOPGxGYS/eanZguYCuSgDJV0Cw1SslkSiMm+GwvdUdhaMg3NgMumFzswe00N8cNpv93rDVioejsAu7tNkMNpub
# DATA QKphs98fDvv9rW5Y2CigKgMIdFy0HAq8Q6tdAgYsSDsYxZvwfNiK21tYx20Y9NpN2DGjjeZWaxNYRWcUwTaCFQujoAXbGRAQ9pq9
# DATA qN3cLIKR/WwYTFdRRafVKYOhHXVHG8MhDNvthc3mFmB/1O7026Ow1Rx1OqPNbhj3g36zv7U1Go2GW8FWe6u/2dncgBVrtnttFwa6
# DATA fW8EWs4N2NErIGnDKpbRZ3ej3QcC3ez1e+1+s9vtR+1oc6s9ivrD1rC92W4BIx11262t0dZWNNwMu81uZwhbGTY00HBrVAJJDlbX
# DATA qjXptDbLiDOGJe6OelvDjSgC/t3d6gOXBA7e7YawfVrDfm9r1ApawEFaXWSt8Wiz2Qw3406wAQw36KyAYhACMxunlyugAUrbKqXU
# DATA Vm842hp1u3EziOIh4L2/uTkEvhlthCA4hp2tuNXtAg8ZRk0g1a0YsNdp9oLucNgKg7jVdMEhhX8gSZnJ/HbVvu10yxYo2opawBjC
# DATA FvwP9mcHtmYn7naAgntdWLC4FcFSjLZa3bgfhVHUbm3GW50mEHG/3YpB0LmwKNN4xcbttjfKYICV2BoGgOdRCwaCf5uAnA3EfdiB
# DATA 3RTD3gUWG0VbwGmjaDOOR71RdwtEwmhr2N1qFmDg6qUDkuercNEqoxLYDZ0usLGtMAQCDLd6wNpbzXiz1YGd0QQ1YNgN+6Otdq87
# DATA asawU0cbmzHw9Y2wjzfRFXmpbXatEnYdWN1Spt5GIRvDwGHQ2wiD9kbY2+pEAWyyfi+Kt7qwb3sg3zu9TrC1AcKuB5wvbkeInLDV
# DATA XQ3IwNxjuQI1wBTKSHar2QqacbC52QqGnU6rvQncthV1W/DDVncYtgAjQKLDTeAvrX4YhKNmL+yBCtIG/o5UfA9IUYom9kqS2Shj
# DATA cK3OVrML6IiHIdBvLwIx3G4Fow0QNmG7NewB2raAnwJ0IKl7LWB8CHXcafXbTdhH9yyVKWC4iuduNLtlahJwD9gc7VGr2YmDTgBU
# DATA 00fZ1o82N+G/TeCynag/CkC9ifutIOpsdreGm7Cc4QjwNQyG94A0u0cYos7RLZXH8H8bEWymftCBnb0ZxKAyDTejuNvrAjFvjKL2
# DATA EKBqd5vRRi8awl6LYE8FQXML6DvsueDMxyuFcWezV8ZWWlt9IAqQtyBbh612F8gmDEPg6yMQS/1mONoEeQgEMupE7TgYAveHlhsg
# DATA kYe9Zn+jQC+L0c3gchFk0SpOC+RQpqaNNkC6wpbthrCJQGfvboLKEwS9Vgg8vzkCNhJuRlsAVbvTAoUu3AJVOtzstmBfdZtFnYSd
# DATA ROuwFvfoBKCBly3GFiwxLAaMFQYjkDlBFzhGGwTfVgDMY6MXAFbawxDY/CawVqDgGFS1ftQaAYlEsdIJPAFmjW92QmKkr9d88S5R
# DATA YaPdgE255t153/vDvw+y/40C/m9w/3cPtLOi/Q+63R/s/3/b+r+fYa2IYOqrQxeZJLxJ+V8sHZRMJgvSOOp+OhpRjTSmJz9M8R7B
# DATA ++r+8vWc6lucZdNUfbn8WTJTn/Gim3EyVF+T9HcvDny1mCdjXR84yNBPob/Gk5n9nUsGY37Cye7eGd56UeYwq3jPj4/P9k8wOaPy
# DATA zfT7/sn+i6PdvVenZ4Mv9g9f7p+cDr5sfQPN9o+eUZvv+/BpsKrV7tHeF8cndKM5uWrxhFg2XKt+Oqn9ObccfPbq6Nnh/uD0i11g
# DATA szsV+xaQyg/Wat7zg8P9U0xHqRQ3eIXzPEVVxW+2W6LoNC/7zVET7MuLK8Ziw3e0IUu3R47Vp4Is0S0t21u58G3LyxmooOcuQTiz
# DATA Rl6tAy491eoYoaXEUYK/O9YxTciS0Hyn5ZJRoickBpzz3TKl8Hfxk+FH7bGq1LwXuz8ZnOx+haXle24RDXqECw7P2oVHhZNlURUX
# DATA W9U1xMrcURwCHFWnIoZEhui5uuJkyJeb1InAdZk6ua3E6lTelW3bkCO+1AAzqtVlufK+SO/B61jdtrztrSxKV6FaU+o/1U+3163T
# DATA D/j9vLF+Yf9U+7j2aUXFSO894yD3FwjzEqh0cSbM1x/gDQmxus5DEjUx7DOnqyOrlXV1iIZyL0YJHxGbL2awebHGOIZWMMIrpRex
# DATA HlGSAzqwniNXjqm2uE5Rzbuv+oA6u2mgUaU7GxXdtbOODAPeSZPw0bHMfgVv/UVcD9N0XDWdwq/WTHSpbCAV2nSCTpYIOzaB8WO1
# DATA irxDQ0xpqjKPrPk/8lv3LcYzfTOfLMcoTedxZs4oCa/FoiNTJ8xGX+vS3pfz5DJVGbxY9pDbNuJpxNk7wJYfzDE+MLczlUGoForE
# DATA YTKVh+fb63iqB/u/YJDweVkJZQSrig/trCIUGc92z3b9ilRQtDcGPtzb3fti37flAG0Q9X2jfUd7Afut1R5zsv7VNH4z43tDnFn6
# DATA clWRWQ+cF4ssXSmHiYAyC+9d6xdyIaPRMWSsYBqCAuHyI17ODC8Pn1WZDfmfMD8S+lQQOzQqbxcgtEi5dt6UJakO1yprtfPWhWaL
# DATA VBxKszud0HLPACBQoJtyMb1G8DYrwJ17HfwMw9XtXWXqJAeqesokeJNMFpMdxeQNh3yw4GbxaPky/r9gbNNpB6wYhjkpi3GQUU0H
# DATA c8bfOnSO1MgDpDNY9woQX80PcmwWBxMzFl2BtyM/0ymEqswE+mw5tEPCAbiCPH8EvFTrbJ6m/hgzbVwqKco6fd0C18moZoF1yQIO
# DATA jz/A6Bvtfm/zMbiSjpbGlxlb59ywZ33cORYxiXvibYWtWLpDW4RNHav4mzBcRdfquKPrSuHVc/XWxYP76tU0X8xmlI2qdpSCu1L7
# DATA 15ewDJ2aycW3l7XlUDnarRrNQdYHDclCiy4cd6u9cMeMdadkj1V6ip6qylOy33BtSeHWpwq5JIo62infkMbuB7MoV9iKqtQ8N1VO
# DATA qQB8Kmcpbawcibh65oTo+gWsMfw0u/1L0PBrfylK51+yxvkNqJw1OTr6CHHoYBeBopo5S7LWwiIXq9BIRJSR2iKbQ+8Aci7xDniY
# DATA LrAHUz3mQ+FWObMu3JicVOWOGRbMyc7l3OFcwdX0f+g7jZAOFMP+QDiwUJ7ZDfli4g7v6IBMAKpuB1KYWAmP4GNMW6u4KG4FSxZx
# DATA pXhJKAO2VpeyZFI20ZGDb3H1t1mE0el5XZ2JT+voImd0tlwO8LwtN3vksjFJe1yu0mOfAXI4vN7Gd8rSkPvqqqIk0iTsykXCvp1e
# DATA dMVftlpIUmCdIlfNIP7MLYoKAjUv41f38wHX4YJ4chiCH6VcRA33QcURMcJqPtrRAkdj4v7zzMvaHl8svoL1OD0vsyB9+aUtjqk1
# DATA H1mpLdWbl/svEXKX3i3kLrUprxS1muTV1YwTvK8UcGdddLqC+PV1e0tkA+zLnOeQqd9DZKZ4tH6pJPl2qQPcRNYrsAmUL6rOGkut
# DATA bm9QqymNXisWx5BSiAaGFfXPzJFuWUncox9/LDNXMGzjGHfLy6/PIbqgO8fvJGWa0+tpsasWrai1rhXbqypwPQRVtP7JMI6igtZv
# DATA KdUFu1HOjBdsx2IFvnuMyDror2Aj2BadGMM4aEQOvgrfc4nm1nl/+6LEIHSMQNoGq00+RzlSw4hyIV+R+fdWFVddLXQU7kqkz88S
# DATA OYnPntrGsNcRq0iGrGtytfJ1yT5AB27jc/gPHl+mfZ8Of7qTpI3PcJ0Pjqvcd63UcgCSKhgOyvVVNBxEc3+EzNt3p5kviT2lAsqZ
# DATA ZZqFuIbZ0CmZBA7Ppwt2Ktk2m0GSgW1gmSCGyRWkKg4CFcuP1SU2KA9IV9x4iKudwRxAXN0WFzEvOCK4UxKR3H2py4GfgdkolX71
# DATA iw0p3au9jOaJEr2MPawx8qRixmnoyiPffFP8+XEeCLxmfIlEBY+V4kkXFC7WCBcWyuM35KunmXGTGlOWuqHjZqDNuh3RqmbprKr4
# DATA XG0Vd9evOWxeXdW0/FyrVNMozspkShiAkLKr4T0kUtLFfLagcwOGMGsP0DC/o0j3ZgXllsoAOeH4kCgoerWmo5QPGhEwZ0F2AL9U
# DATA l/U5bEj0VuePCKH6iBELf8fRFuo+CIJOB/6UHcvB7H5acny/biPIlS4W39acjn+rEiNDqyyL87zKeMMNTCo3VlQgqHaauqK2CA0W
# DATA FLpqGy7qQ/bZg6476uVDrRp6yS/YYwLmJxyJYs8hFUTBxg2ZunJ9aRdb8U0RcUZM4Y28jMrzBOj7zTb9F7l2s3mhumH7hR7gEahg
# DATA ehmjd9yWZHV8wa0naUlz6EhBgUE0padx/XKOcomdQu3tvbTKW60d1cq0M7cs6IIV2kP5RH9qoAOBC2yw/lLT7IRid2L/OG9XSjQ4
# DATA RSYFA0a7U1Df1T19uX9yenB8pAbmyh4N9ok+xtUnvUohMY5mqN9KzAotFwtGnWXNfZAJ52KC7w56jBH3GFZou4ntp4pE8GZtqrSh
# DATA zjM5VUBXLLBDOESGpqyKs+rfNabI4SSIkfV7LJnY9q52RWJCjfFGbqtOi27J7ZWmrlvzWBcaFny8rSx1oJm42HrbDm+/u1cAOa6v
# DATA 2t2dtfGq1m0POMk6vYMhRnWvE7Kf6XynrS91VzxPyiEvuQDU+j/SxW+5C3TP2ttv2SR8atsygKxn97OOmvMawaluhKTWaouwv0Bk
# DATA x4DZIksx5bMxvEp8Cyv4kyJvy9hUnWs0PcL8pRvZuMxRVjVQWXe8UZz5mzfNJke6TJsVdYAeKQLNSTV1cZLul03ge67+Ek0J7ONu
# DATA V073KQPXdAOIs9bde6gwztIJcNO4LKSzsv7io9FwGU9jddmNV7h1ddnnoA9S3+tuUOUnXU+DOgOoz/3ZhwFLzgByCa6XoGLF2TUX
# DATA 2ooCzAiJLKAbvlSK8ylxJIddeitX3VA9zEJvkqSEO+ypLzkMdAUDwAu6LizViIpozk0OkyGRRkn5ouJaV22f4P3140TfW00KMeYa
# DATA BcRhqByYSkJCysTPGJYfJW92Kg0x8NYxCpJkO9YGqq2mrN/RmaNrjhs4RR45TEjx7ce8p504nY7bXjc11f7Vlru3dEKa67P3qofy
# DATA oh1Cm0KaaPfE+KH0pmZ60qDMNOU0ekvfGvv7Pzk4hS0h30CE7794efb13T0lVpaefN/fndJdS1bwG69vmi2G4yS/om2Qo6w3e0Dd
# DATA L3qV5CXdzbI0BCsFD+NT+ZA5bJl4AUyBr/TzVXBJJXZg8QdJ0yub/e/CjO5nSEAp6rh7CW/ieiiE+7ILov91WVVpfQycvKbD1QUS
# DATA nGZFNJkncnuFuUflI5uTWL8r5Oo3kZ6dyjJm+z8a5+JDUd49IA1koZJpV1IJhpMjG9lknsXWZrJ9Da7qsdKTIURCG9553fHg2mlK
# DATA 9IIO14NpWfu9FB5IZ4rW7NIBaB1QPTWMEVTqWu96oGBAsYbBvY0JS49uLcHfRzdHmvoweHhBlps/UNpAVTPQiKRqEYRAQ5Zkbem6
# DATA A6JGj8tfZZxb7zrG/FIndsEDLlmgtF5qKmlCloGmqx6wvspfLI2YQWK1uPZwIQymzf9FzhgUU2+/+/z/Vqvb7i/l/7d6f8j//y7+
# DATA ra2tncRYocrPFzO6sCaOrMrInMMttawDdApgQmgEjUNUNkaLsX037T3p/pSu/wFJ+ouh6DP6l1v9EX2unney//L49ODs+OSAMt35
# DATA QJKUgEF/w+VVmDWS9Mk4nc/BpH9iLrDVZWKWfipe27S6j+XKMk5/JY+LfY9T0MDKoCo+KLnFhTvjMjf3z1VVwln+pTgM/Q4933l8
# DATA 4yIh1cLn1Xw+y7efPLkEXWQxRK+4Hu6kMIk7Z7IGzEd1wXDceQcvdj/H+oOFcxDiR9o+b65vBesjTv6pec/2d58dHhxhDjzFcFWg
# DATA ZZbmCVVT0rcmmOy/yh9XnGvllqLB5rJryZf+4woFf1Uh9GKrTJpt62YKDNhhwXiAJbmrvKUwnTydU8bF8k0vuoSPda8RvYbg8vtW
# DATA OEGnaWMUCB9ywciDiG9qLMYdFF6t6IPpgtRQq0e+u4DhfOAmHOfG1aoFyAkswllwmZsKop8sPX9G1rRp4i3fo2i98cjrGdLskgJf
# DATA 5lqJBnciF1latYdv0Ht6DlOQYm0j975BLvZo0xLVqLNZ0LlexKWCrOhrl8sbnC4c5Z63I8/A3PkoW9HqvHZhLygAXiy2fHlJRd9k
# DATA pISd0kXgrVnSQS7eDOaexbuCP4VkBJoOaJaS1YQj0ZXB1qz8YJynTO1kgebiEoPfkyCP80ah193rFOzBIH+NPT+j4oPoueEO8OwZ
# DATA vQcd+T/FDGX+PcKO4/HI7ax8BUvnxgn0Lj7kaQn2LkqKa6kKltbGwdR6PAmThPMGijl0N+OVz7Wa7Rkb69ifoqztFTeAlq592a2f
# DATA K+E5N18u3Ggav6SO8BDaqx+jElwnMT1gVbiQ24daL9/6sNFEODXDdW4l17+uk5RuTFKYLsYJqtYlOKqrH+74zaIj94xLWyqXATE9
# DATA 0U5B0wgiSqIB5R6098jcJUOOjx1La2hki2n1XApaYpE+nN5FnVPAxKkbBrM5XgAt0+UfMVKiPjIoOxNQ9zeadQN4zclCUSPm8wha
# DATA Ux5O5/GJOEL1sCSwxvAMHVRxlOs5j5NJMndzM60M8+LYAJK1grwkbhtZ9SHyfbCNOHdU3bzH923xJaNOaFaacWTWTOc2iccRH4XC
# DATA 2wjgzW1+n2O+MhbWIhyw1FImfULl64X0KqrOYsCFFXUhcydFSi01y6Kly+cus3RB9yeomcEQ9pV/6kV9d7aMDaYj5j0WL5B5+7ZB
# DATA tHeHicUfU+cuOM6K6N7dCw+rVulFrvEpZXVfx/FMgMPLD4CZqn1Dv1m6THETIWbbzSVcOChWxGkNadnWktCYu0cVyO9sveDEDe/L
# DATA 5Nb9MQN8MD/hpdxHYFVVV10gJ0nYR2jfFltcOU79VGXH7XRoDcvqS3zde6TtNHQU0mWqER7UY31qIlp+pWZdoK45OQKA67r9IORR
# DATA AWxNimoAQ5O6d5czU7pd2XHDEhm01Pu4fLepSqdz4JxhYe+5DM8akg7zoc1+H4vTeWpiTOLch+liSpam44mUBo7eW7KxzfCWFsyH
# DATA jfG+ORCE96CUN/NKfCodY0dyikaOPlx3dMLpByv2ym9c3NU/2tGbfrusJOeJlpmCImA8uHmi7dXCkT2xO2A3I+uPs8z19g6h3et7
# DATA w5GuGVDCxR+8BP37vhZvI3gfUbaOEQm2ZaJ4HKNN+xR4ik9FeOuKHc6ACCl1UGrXu7re0upmE6rDq5emVtDZeEk/2fFbjwtSWnrE
# DATA qf5YFraU5WE1xayJzDpMF2O+Pg+d8ONbpdgm81WLw/2NKnu4qADyW4H9zvbOaFNZiOGprh5Mt6YrBluglErt27jWP7gIr20SfUhB
# DATA X5Y9GNfkq5h2lOW6oj2yWqs8LyvA1uvKhnzAl60ktVsWV1zC6q42+kIy+38957Au0vB7HOOB+i/tfmvD9f82+93+H+q/flf+3y8l
# DATA qqrzAYVzyEVe7HQV2x8VFrDQmcHd5+8t1G251/1b91+CHfYSTO43K7zBlu9X6rXY9Sf4oDOprXKWi70OO8UyFFZiNN+7Rpru/QeZ
# DATA KTHpajF9Tb63OfDEcTAZRsG2c0TBsvZqWCOjGKFliJQiSP25R474eUmFDBXy5lDVPLgEfpSD7aOUH7m8meZjomRWOrul5VODJ6ow
# DATA C18Gsqzoj2FxS9/T/HGdnRSru7CyWeVqTU4y5IoAdILAeSyUx89hjvepk+/+y7tfcm1vVcj7H+DPb9///P1fv/tnocz1d7959/d4
# DATA hf27f8JC4LqSh8CfWwf9CldQy+Wf9pk680zOpz6izPzdgzOgWuMyAyo9jgXIf/PADChxmrTTt8F5hdK6L7b9gIg0QAJl0uA58Wdz
# DATA kVAgS0FXcPJNQosZLjAoB+aqPksISk701ELccnrQLEHHG9LMOePDvaccR+GfyRkhuHN8mBywJdj0aXC6UCaZ2lnQaWa3xBsdkrnV
# DATA UH548Czgu/9L4ZXruRPWf/P+b4iksJI7fMLy7+//hmrCv/9P8Pgfqfz8P8NL/8JHBksK6AuxWCDSMQS0BIC5qTtlmYCCSdTrIOEE
# DATA 2QQ+3D0I83/BwvO/QSJ/9/dANQjLb7gsPpalB0qxCtNjvft3/wxT+Tl8/9uV8BLJAIR1E1kg2M8LcF+UZ4TJdWcjK7D0Vo9yt/4W
# DATA NvHdOtgjizfrb7HDuwZw7sblzyqFdKyZcmGM7gliWT1vv2UodeG/CzUYD1NZsmJM2IAuzqMlUCeTrIdsTDjnex+TZWlzI1gIWIZf
# DATA vfuX939Xsot/UamVnbtacef6I9HxxxINq/DV7MUT8WZ6+sJNdmB86NSY0f7i3T/Cl1++/2sf/+AHIDOY3b086/HHXlyITRUAvC2t
# DATA vAKAigWu7IQ+qkjYB88attTf+bTXfk0T5dsh+GeY+8/f/Qv83y8esdbEiulyF+LfBBunZCpZYyxKTPWk/VASLX3LPP18zcQvYAM8
# DATA EfGZ/w/23rU5juw6EPRn/IokNeGsZBcKAMlmq4ssatAkuhvTJMABQHW3QLimUJUgSixUlSurCEIUImTLXo/D2rE9ux9mJ2J21rH7
# DATA dSOktmS1JbUUsb+A/AvzS/a87vtmVgFkt2Y80niaqMyb93Huueece54rvdHpECn6Ch2JleAw0OcMmcPJ6BSuRG31SXs2GQg55Sm8
# DATA o0+J9RVLJ9xOQR8JDMG5LCB7MUJMHPHnQoh/9Oqf4O+/f/VVAhD+BZUf+TlVAUFM/M2rL5OP+tOPZ4d+AHe5ntJaA8e4UkauzM7g
# DATA QE32+TVlcFDJ1K5du3Gp8yLIgAv4UQWSiAioBBIVrgJ72p2GYp9T0AdJXtb0Jb4KmXHJqm+lnVor+FFklf+VGOLPZZO4porUQElg
# DATA o/iMwJlJqFeghwn36oZSqOnu26LXgW9EZdbUKuFM+/hbSuDKAcOCb7VAHtpXstABrV1JTiicCOISazhw9uPltWv00omKkYloqYQq
# DATA sJLgod8pQcSLh7HnDo2Z9aZ46JoK86JHEocglGy6CKoSW5BFS6pD1fgfoYCCGAMyjXNtRXipxKdqC7oOXbS+cVbAWRgYeM6LA6kP
# DATA qj8bFUIuSBpIK3Hr70IRBuirfWYcWsGyGTRHKQ7xkUv+/NjKTUarmuMO4EidsiZH7lyoF9S7Bd2EUmlk1f+RZv1nsJC/RfEB5LtQ
# DATA 9IRHXwBZ+THxoS89kKD4Cl+9/ivrKOJD52pE9EanXewfnbUlTlYSjdk4049cra1VLZLFZPfj9WVoFKN7luD9Bewkk3Yg8mlZ4DJP
# DATA MJ00QX58y2H2ZL0gn4vZSe2EY911ZVar3bfLeEE5Fr/6Irp4WDfu1b8nueI3CVbaQpIJD3776p8tuQFpVOHYORcM6BfR3NGp1KzI
# DATA +JBVoqN5v2h3DovRYDYVZ/S00SD3KHqLiS6Lklh+xUNrOoUAhQVYeQJUUoHFBTC40JAQCdgB8BLx83eE/j9JooD9RRpdl1pBsdDQ
# DATA yNu+QCaG9cfgKP01VkDj43ShwWlE1Fl7Me5on2MnilhqglTrJLw6rSLOqK9HkxDLg49V2oaoH0I55IFoOB3NEW5VW8ecXJOJhudO
# DATA tQ71QAUmYfTdxaDRvpAcvp4dHFzg8BGB0XIKUsOfI3N49Y940CwKqmnuV3ijoWOpRJjSCw0zOKKOZXkmrIWZctrBntodRfe1pJ/L
# DATA b6/cZ/4CVv2PzGBf/y/w95dzdtqkdLKmbGfRUE6V1q3AU7+qEDFbzWlxFXVXm7/H/wm3Fe9ksK1/wZoZPrSX4Da0NluGsvSeJkSZ
# DATA maPLPsWmXJN/0d5r89BvJfcGILH1u8YIihrsglzoeCxhsreNM0TPaaVlelEPs6g7GIxOWQfoA66uQKlv+wfaJ1VcV9cOzh1bvpq7
# DATA OZH6ESEceSvIRUFGXsCdiaoy/iOdtl/i6So7ekpQQ0+IljPyUrAvL30Rmt0p1h3hE6SEUaHfbRciodOhUU/VGTqPb2vReZ73aqzc
# DATA d3f06tWr93BGtDdwzmedAVH6ntxTxEt+qGwb0+MOaiwkuo0dFw11ReOJyxN08imp9WryEYWyAB1/5aRQnupFLUOyFP2wIteLkSqC
# DATA 13+QKrT7FIL9nZadGqlS6lBZuugH+XkYgZMJ+LffUMlg6pHap+6fqBYqaiThyC2goCoTWC6SIKqUFZX6h6CZyNpxtBW4UkzYjzkt
# DATA RtyoSPPkF453RzR5v1ORmhKJlWbU3G9eJyVBLT0cjA65EAJffUo8YJhBLph2yoPERRlnax7jdGWVIDmWdLoUFzARaZUYp1mDPLiw
# DATA qPZ7EdN8gYXv7/4ShBkYu6WOkWe35spFlMshFzmKcwSUCwgn32wFb/a9caJoleaRTgopMFmryBnbHD+8lPjs2wyvnXaeVvsMaYPo
# DATA Yv0ZHXv6+6hF7qrbqloqP7jFlkWqzkUbK9/Qy5ZBVwG//D1rmyNIYmmceZNc/wPugk3bUb9kpea1tozz/2HosH4W1GOXWeFR0ZNq
# DATA xpOj+CXUA6V6vBg7O/RZGYlErV/RnV+jXX7b6KAcct3xlLLcB5xST0bgFnP79CGjTm/IXDw1In2I2KUpUsB7/b6ZBpT2LKI4O0n2
# DATA h43DGWZtKem+yEv7UTc1HzL6CqsAE3Qdq2evUtjU7YSG7B1aklBE2CuNSScqnCkjCmZFou+zOd67zIx2zwq40Wy8gPvd2iV9Dp1q
# DATA Rr8P/7+11Zs31vz676s3b67+wf/vG/L/25t0hgUfSrjQcg0sYGQY/1NIjANqE/IJ3GBNsDfQKZScR7Mpt6W8ItAEfcY7g2Lx0m/d
# DATA 0fjszYu69Z/C5PWvaWe6eCS5KvU2GaDIzZln3GfoxoyWWZqPPKMVJaYdqVnq+NdsSH+7JeTwIHNdliEwyikGVuFhp1t0m3RpIGuZ
# DATA bDCSNgZItVoql2yzVuVVO0PSQ3/otQ0EgPHabYkG/wnQABWrANwbdwdkyS4qr5KHmjywzGvooNGJrCe9fufpcASCdZd1HiA7U9qZ
# DATA 6SgpjkenGlGIyBGikDQ7k5lwABlhjNi+4WO2PNGrejIaM3Y6MYmSwJFAyDW+7LuMKoLjqh/4m5Zx/2xwpSH9sjLLnA+NRbQK6C3y
# DATA Z+I98s9oyHNLnaiVcTWEucV7whn8P3BZ+GfUsAUDkQkQ3VRct7ZoWR9VTkilOzIxy+58NJjwiFFGyXagx7j+ZrOutI8Z+yi6VbA+
# DATA +yvf7QKuY69+5zpX4Jx1qli4gU3bHUpgYXsNy4HQdflsJDPF+9qInDXjPlxPTGyD5Dm2AMSuGfAxpTTvTBu77c2H2/c3apzpeNrG
# DATA d8ZnFhv+cbI6ArZYnpoendrkayAtePMe0d02h1+LYMx/plvqTwGOcCXle+evyMfmt6hD+h3al3Fb4Br6a4BscCf/zesfs/0db9+/
# DATA ZD9EMtj/+vV/SN1EkG2BtVxVBdqOk0WKj9KmwUdMB8qxIM2E0z+npFeVn8kPETxra1Sg8TnctVCtK9CAB3TF5HQT6in89ouAxOfV
# DATA NLpUAGjRhSPQl0mRXDecYjy4lyB7hjoVy1U2hyek7a1J+3gqbKkqgDhyNEK1uiI6hZC4QH6kgVwFouDT7oOtT1x80rpT3WRn46Ow
# DATA iX57f3On4u3u9j2v/1KN6+IEEtGOqNJPEel+ZaMk28gtpIw7ElbMj6mX/YhP1XvvsYGj9PBcYGH/APjOyp2f0ZJ+kbz+CyZq6JJb
# DATA vSA4TuT9/U/iv6sAgR8BpSN7MyqQfoUevPCIXd5q1gC3VkGA8Eb5MsH6HdrJozMeD87aLrXjfzAuiy7yDjtVlxRq0iypG0JyxAh1
# DATA SKOCLQ3cfp/P8UEdn2+3d+5vbz34HM4q/QL02ri3t72jH2xtf7j94MH2p5JM1b6EyvmAZkd0OsyYjpWx5px566iTJlJPSkjEQT1R
# DATA T5g6HDgYHhJkZfHSHQlJsjpiohQvM3VRmvslewmSq8+vxd0AsQIJsPg6Ienl5pYM4bjV0o7GtRcBvYtBFUHOufnMW7NcBQDO4EBj
# DATA sUe/D4+laF5F6Lw7AOnSGVliePSVQvwVLc0HCrTtfs9O4h5EF4R6NQub2LDI5YBZ9ZL3ZBjp24GkifbGMTpDcufydlhyaEh6ZmVp
# DATA XSF9H1sR6kpaZ/NEVdOMSyqZaAo3Kbn+JFhkgemga7IGTEAb8RlxJLroKtixypmtMGFvVjDh2LSslSwFXcOroG94ZnfubKY6c57q
# DATA dAGJ5j8ChfwZSYDkOqjGxs+VwBhiSWbLd+bG4a+R4GwmaSAtdliMpkHQBDDUIUTYgpFqNlS5XnuppkC5F4HExhT9cxF5DoQyohJf
# DATA sTUiAcaENoRfswO1MZsQVyHX/X8kB0PyJSTRm2JJQpG5zjOsozOs/JVilmaWu+jJfor6gl15qN1SJedy+xiuheoWp+NpkVS4XMfy
# DATA 1JbGAPsskIHpHT2EezbmvZB7N39EVrTmCteg4SccdKQ86fHi494UoYMGTpHsjwB2nmLFuPLNDKCgrNT4ewyX5dPRpKd/w01i/s79
# DATA nYmn+DNbeeKauohxfIU7CuLAn7MHPDOIHxFH+E1CGwmCiMQtoaj++q/I5PTP5RdQnWTMqCxqNZw7xeqpbarL8hAX8K8/neWY6RX/
# DATA PJp0np6YMipOcqGyrZB8RSpPGjQQrxSVK4YCJNv58HkNVbJSvNtOUPMsP5OnuutYVFpnCpPHyLRJ+ie17zTzF7gj+8mT6cE72XcQ
# DATA D0yoDfQo0TP4+lqrce1fpTYZxXLZOSq5a9IrZwlCKarx0KOr+IIT1mGRAN2eQ0aTdhOnjzSkpVFRdXY06DwtWtRlhT1B+sd/VCVk
# DATA VQiZqqu8Ew4gr5xUu/C5AHw8Gb04Y/U3z8M5pPXkWX/Ya6XdTq93lhq9i4Zt7Tt3rlhlRRvLB5kLXO6O4Vv7TtBWLJyoa0SPJpJH
# DATA RdbUNKTmF3AfjoaULU19uORmw0IJYjY02zCM7YMsT7ZAA3/TdgpTs1J/kWM79nzXKjjk5tQSlEGocejj0/7Q8XlXh04wBIFykv1J
# DATA 7UlxjbLfT8h8+6R4J6vt/8ltwNXa7SxIHWl5Q/B6pJgh/QNniTaAQcePrlPOPf77xgFjXMyCBKIYccNVy2F1aCdk8WubEx5amWIw
# DATA SQL6VHC+hzBhINvjudIdk4BvORkVrVMnc4HJ0G0ufZlyJCp3go/kb9XTS9VTWA3HDa7C/B5HHGRlz4S/jzicDIm/C0C5CzpvL0mP
# DATA Rl25sd4083e0h0WDkAYHyJJl/+G5d7klOKp8blStPcQdu7pg4WgTBVPnc55/QKaCt0vkED8nAeIXKCuQkPAVXTN/zk++QGnid+Sr
# DATA 8AVIFH8LT39DTGeSY4xEzhTktn2JoYsMXmI4VIMUSvrN679Jy5PR6XKbmFCnnlhqmUBOY5akFcNGCYcEsGX0SfpIwmORMLFzXVso
# DATA KFke1PcJlaPEyrQ+jqZnd7kPYx1Q9lStyQoqi1EtcFVmnoag4YMCVPhX+fmX2KIT1nh5ilmt93jvvffKB6BE7Of2jsDsVWXNXl9F
# DATA gOj9EOrRtGEd2bWlOFT0PVGYmBpo+JzSjqF9nATJuqnGYQrhzcQHklqw1IwfSlgvJQ6tkinDFGW6z33+y0nrum9wjbS9ZkJ4I6AP
# DATA lNbDSysmTIXzihGQmYNx2k1PdlGSjzKJkPDTn4yGdCNmiMK9YcrVuIuIRFQS5iBwQgEPPteA31cCPG4J+YJZuhdF7OQyo0xC9ox8
# DATA 8KsXqeVWQFtJWs5gW3kuKK/hVExVngM3xGUxKc862picg6cvuk8aN1K1gRqpE2rkeu/aHPnyW8necQ4ct5gmCuvwNHVm0+PRpA+n
# DATA rv88l8DDYX6Kk7ot4ixXE2K71xgTsk5Ho7DmxpEyT/WHZVMgTcqk/5Tyr7bc40UbYmnRdWAf73vdomu+F0hk/ch4aRL7y2sHnDBV
# DATA CcFlAjULnlqKhhHVVKOSsuO8EaUz1l3A9PQShmnyvp27iQnN9pejqE3+3OnIN/tO+wNySsdu1SFFmwDNCgm65A/UD9066Fb20VQO
# DATA EifZA4b5fcD6ZQpCNRoSeUwCoKQKlEdwOLxgUtOJOUF1cW+3zhQOd5TWpdiWmqWiOOjrhcdRgM6LoTu9LATXmLQcwzBNLLOc1F1/
# DATA IzEm17CpWqv4m6XXUuOKr5IN9kEWmoxHA/EGo2ewActkB5+Je6GTmNPWvSiv+EjWw30pEK7UEvXkmqVrQdV4v0vGZ8mP4r4nx91d
# DATA RSapwYE3JpHOkPzaDuC8VpveHmiVEWXD0+79FVRcpXZTSkzlyoTRybRhlj4GP7XSCahx9pXH7+FoNKjZueLkb1707pR3QRMOKbil
# DATA oI2oQkINEe9mooanz5rkxgHyTD7GP2qMRrYtT4Uma2ue+wG/9vF8IlNo6sWYBRey4uLckjVwkkgMRYDGnyZXp6KujBuC1h/6YqAn
# DATA zRDvD04WygBGzln4EyEJyzJ24+xkkIbzq1V0QGUfG9MXeBjYCE3rJkdZv0UW1Jyt8HCIrCOw1iI4td4gRxeVUGWvtGmu8r6O7ijt
# DATA kxx4pXqA1nSSUe3fyFTkd39ISULtR+ysBpxikp92BgP7lqmVeEZ6YU+mmnpjavKdjSk8z+5KcwY8I8hDalwJ1Wkkt06lCr7SWlxD
# DATA /X/CfetXaCF//Vdi5/mFc6/SdyY9Ft7KSG8HrVCV5+ZWQOM837AwDv5vjE+JAbMj6pNBNDJ1qlVlPtEqeNSYIrlVkgvR7sFo1jsa
# DATA dChNY/q0i+c6W9BH5uecvYiUmZggR2e9+i3Zwn6W7D3YLVkU4P9o0tOaaDHpLGA1Mhp4hWkLg8R8oSGCKeeLad4hwwQK+r3OAL58
# DATA Mwj8iB0sUIX7Z3jpxlu5v37lPaKn5NoNcM678O6hcjPX88zi9jJeJK5+wQUutj68/n8h6uqvqlb3RaiS/unrv/RXTSp7OvvWicaf
# DATA NU0n9NbyD/9iG4HRIy6odfPmDeFpLyads+ggNvFh4dL+PWeoTW4so33bDDdvL8icaSBPLzAQ56ULADa7dMZ9GgGFFwOtulnTORmS
# DATA bszfvv/KpoTXf5OsP9qsO5uFaSckD8VPk8+g58B1wWSeENcF2cDiuDNh7ekca604a8Qsr0SIHXkmYizDXtliSD1ZrayarxQt5TNU
# DATA v70St63WRgI31IQWFtiYjUBmFtAk3zCWT0YDBEZNW6wco5RZPTMtyVdlTFMLWL21B2EUlEuer7wxnVkAsDt9PKFE4fsprH1/9eBi
# DATA cwlGs6GMe3Wflxn2JTvJdjs8HtIyc70mAZguM66ASdUCLeLGG+SCZT/84sABRvWkNE+Zfwb/k8n3ElfKVlpuG8mrfyCq+lfkY/JT
# DATA NA/+gppzsBybxZVVEfMFfkWf8nPhSj+Vh7/SCXQYJJ48BQ9JX4kveZtSBQUjhLU0NFyBRHNehyfHAu1CEP2/FFv35zZo2AOLsuUY
# DATA l0S2glqk6LDTfTYbW/4L/IBdKOTELTtpEudU9OXvpXC0qg2NHll2EWmjAqVbE0no7OdIaVqVVoCoWNMWX1IAHTyB/6KTI6N/08jV
# DATA JWXWz6nIF4pK+idfhppwfYUf42NMsNqEP1hyp5x4vBCZFv/Izq0MrhXSr8u+oiKWXQqBk5K3Db/2uXo1t/YcKRyhJwv4Jiu2jb0Q
# DATA 7vPOyJZwobxu53TRP4qt4UrL69sL/qKrGb78UGCYemaBsE/rgux2zduSHx0BO0JNY0tcTxwKeiVOBaXYRMhfaZUv9aQdFqYwM42W
# DATA urOdPlRiBUvb4qpYAAW9FlZ2NE/bAm3F3Exq9aq78D1sxtp/zzazL1kuRGcR1XRpUGaSM1o6VyEF4Ziq7MoLbEM4uMz23eqUt7ya
# DATA eQIg9yvSeKnG3iCYzipRT9rWYTqa5MVxTQWd6tnXfXmmXmEV8PdKh3SzS1WbaVLLvVgrcMe7pNUh8utpR15bWYUoqfDiMzRfolWV
# DATA 0zv3h40in0o9gFoqlSRYm+cmviCbPmafoI+b8erv9JJPED9LM8/sQy0csw9/o4sCop8LO8akejiHhQbltwlHVp53JiuD/qHJALsC
# DATA TDVd3FX5/9aXK80wOXXrT9gT9WccHqLj1LXPqa+xgEs6SBr/xb69sWDxC4ptt2WWL5QTEvz3P9gJowjGSj/3MkVlDBKZwz6Vb0il
# DATA NB9zJHMm4bR38wkWCIQ2Av9mKWiIFXZ6bax8roRwK7EaKpMH/R/kvbZGl31BguoNrbbDeoth1kIIYJX5W1FUVxDSWXOAL6sH9nIj
# DATA 6HRePaUIeletETOxWLh5YFVhRP9hC1BOxyFA9dLd81KCzUC73IzgeOeVIU3yCXmgMzcQsI2ntsYggasOgvC/U8Uf6XJpXu5zh5Tv
# DATA QzZQXaiIHdgtpQu4BzgBZgv6gv8X38eCYiH+klSBX6HLproC/KrSaVyO9G32sPit5L78CUv07BdYAmunuNaLM3MK5tHvfU1FD6Jd
# DATA 7F/nxCKOJUDDLfPQqa18OiKQddKqx/dI9tlzMioxl5DZykptajgNFZXSiL2f7soMXBR3LCUPabEmsb6F6vdzVJdyeflKfBelj/5Q
# DATA hs0CPyjOm0ez5LNwodgb7QpMyuSfOLiCtz9kAeJDGkcvP/+Rs3MyL9t7C2ZsHRepJaeFMwBp+LbcHiECNDVepzgDEqDdmBa7L18S
# DATA 6fXy3iNEUPoO+YDXgq1XgFiuEIqt9+dYBOuJJbX0jy4swJXs2o7tViWpYTwHLJVs+X9lVbJ3f6eklRQ7GWoFvlqEdX8p2XTdtDas
# DATA 6/s5xflhDvTfGv1yZOWxBftvlBBAnzumfGwpllqzgx5ucG/KQGhJmN4L6ie4n3hBdqGj7UXsrjS0l8e9dHpvboQlKV5Qmv4y9xJ1
# DATA MG3BqcZOqA20sM65qVgXKsvEjz5JOv41UOiaG0wtvm2uPcVSD2RukmlnmMByuQhK6Nu0XPOrdQqXUCk4Ln/2iK5not4JpzJO4Gak
# DATA vlUSjLrC0XaphE+kBXIWls1zB0ySBXuqJ9rm0552xxINeIEYyP8cyyQKlGkLx/U9Qn/qXQpuI5mRqDchRa//Xsc1oHHBaa61l18Q
# DATA K7MVlkqL6bupSnUgUpx+ScLVn7sBUkbzo21fhMnV5hb8QrXY3Xjw4e7exvqD9sd7e49224+2d/YWkQKPtNUleVnV17lR/P5SMpxb
# DATA al9tMf018e6fKtJMJJ06SXbVyoAZ+GFSbqI1ATzagDT3b1jwUqENMdwyRv9FVWuGALi0V0axwhLmHqw6q0rNHNLFtTIyBd//TA9k
# DATA +8qzP1ovlHDJ1yWu32FzhsUDuY99xwqChNwxKDi+qS/TD3e2t/baG1v32/e3H65vbuEV07YeWSt/tL618cA0U2+M0Iv2DS6UbsVn
# DATA wUMPiOyqikFWWFe32kLklaTHETxWrRYdGlPE4uLTRprlldaiphsXZiDDP/6g/ejxBw827ylQqIEoPCAMPnJTJVY54e4P2VtLw2Xf
# DATA VXWSgmdIilgS+E87z/PlSOo37ce7pJNjRXA1gjiWTSyKN9JQlZqz2VqL8ynYvLBlW44923VLW5IXIpqVXDxYgqZLTFSTapK65Gbw
# DATA jFCV6FBAwMe1yHB1i/w4MwtvAc41ofQucGHhVQ04Oh3mPWfAmDOjfRNxv6jHkTCrO/rpg8xCszkxzpcmELHjfbB0CRrwTR7ClxFa
# DATA 0aygFOfuVguaBQTqocqyVLrx8dboEl9ytmnv2MBnsuVa8dfNpTcfY/5GfR18wxUA9PhlkxSHRzF1HuyTRZV+ZYRK/H3ML1NaLQXX
# DATA f0Us2blczYBiBCQYwQpMv689NCxS7OX3ZAZlxSZIn+e6OifgX69tUXzt+VB2Qlls0V9wP2xXbyW2+ZQV4PoCyW1wguTTVy0UdWbT
# DATA UeoHBry5hdHut9RH0S7mIssyDbVN2vNTpI7V2hbxVyStb6kTlgzcUjO+tOtb4Nr4hVsy7xe3S+ow6LA57/KUGncCha0kpbbov5al
# DATA r+UYToARiNMt/0OyLVoAW749MMxnnU+w+jvQVEHyVs2hd/ZhyOagrSYPlcPsWnhVtNK6hDmWUllDSDLjr+CcqlLXMLubR1z4UQxx
# DATA 4QwBC++pLlvBIOTZTGqblkzU8xSjoavXYAeuE3UrAwpRQx8wMVKdeR2qObIDwrVr8qlHtggSttOaHZhQS7HyYvcYDavj/ATP1HjS
# DATA fw4Ejn5mpR70ESse/OW4ZC/s2+Y737HDTbssbUosPwl/Eqbs0B1JwKf+XRX3qVuyDb9jNHkl4oC0I5UipXuYnsnYpfw642As8mn2
# DATA lJQc7tvWS3IvppJDsuKTS8oI8zq6nLhQBr3YPbNMELC38cCE7sssq4MdzJf+dXSBtV5pLTD/SEQ6j2p8SPmBq16WUb08K5FA9Wek
# DATA nfC8Xawh1I9sKV4jIC5zc8eu1K3mdDmxe64CUxnUY8L5/M2oFN2/lTyg3BGcNHVWSGF7zhmUFsl4dggrSh7vPEg4Mx/X65EUEJwJ
# DATA CSA8yYuisZjOh0N7sJDkJB9wHZihkABBXvYILI1vlc/mJKYqrbJRZsqQbr082sPeGHiLTR9tjFB9kSVVmSg2Hm6tf7r+3Y02a58A
# DATA dOy/HNPq0LaoQTIn9w5QhgVXVIbqsiJKV6T/vrAzm3xZ7c8WNjrwLEALHalIN3gpjYG06eZUUjD0KapfTxj5BqPZBfOKxZKKaZan
# DATA Oy3JLxYlsPqjkP7Eabn54CDk115vxEjQ3U8neJBYQDOxb2H1DoqBNTG7BaUxOc77ExNZLUIxp+p4MZWUOMC5z4QOmOBt3Q9a9tjN
# DATA GC1u+vGyzrXrhCdSHWiOTsxicFZLPZ0ATTChu57Tnl2cjeNuvfhkO9jejlOeG5rLZR8k/sqZi15kSlcRyXeHfzuRgrFmOjMYF5GQ
# DATA rNx5IfihwO8kpVxgV4V32msl93S1mxztoJVyXJEVztzmlIRY+7vMT54Qj/T1DdnKRqnD1Fnkj1tDSZJV+htLR5e5GXbEckyCNwFE
# DATA 8gyHRbnic9QLEI2kbxFnewGDGm/h8vYgVs2qiJFlQbggNhz9zsc6arubL8MhneR2gHcvHxf6x+GsP+hJXDxcL0itgh4QFUmPrtX2
# DATA 0+WepKIUMLHXL3dJ7nakA73GZbfcjL0egAJuWwatqPTGTLzTO6sKyFYFvcWbWznU10i13gxzoJqU9Q2YRm0fc8fnL/LubNo5HFBc
# DATA /WYaTR+PLoacP4AwS4/UGAPmZVRIWu0D6f2Xx6wNJwKFk0EqgeWGKIChTunxR7Np68bqqiiQuRyGNcFd/eeGW/fiIk5JtlsKOyXZ
# DATA 0a/Jq1+xMXNZRaa9/nHU683Ezn6p0g5xbmrxp/snUrOg592v4SBSbny6zAldAmkPyZadDFqiN8qTOzJN4tiKA74l45EY5Axn7DPv
# DATA LWO3fF+W0Issml9X+lNV6k3YwDoKH+5nEWyKRBuYvK0LM8kFLRg247Pi0CWghPzz35wNXo61TU4YxYHN2IQodW0iNlUY9KgsFq3D
# DATA 5xQf8Io4IM9JQSzfrej0HlRaqWgwyFUZ3kgqf5urKm4oXUinmaN9sTLhuClfgguD9lY3RnPuIJInS5YhiYxMft8ikh2F+23MhuSl
# DATA d9Iv8NrUHj3zugvdqFzhgbupW9mwJAGWNwmTGKuu5nfCaZu55lQks7V1cGx3wczkujZTnSuBuOFb5ny33BMdEY/YZ4DFISH7gIVt
# DATA UtIuTliCUWnFyI7mDGnFvDgnTXlolrA3GY+9yjKtbJtHB6JCgCNPUSQ5nUJ3CDtFuSzAUnlKtodn+Zmd+PmCtNhkE7bi3TQcF0nZ
# DATA IDGUSi2vQid+SS5GyHX+vaOa//pPq7nIB+nk5IDaaevc7HLSoFqVqQa40vLJwqKe7UEJEie1OYWu/mRecvNGYtdhV95d4iuGxSe0
# DATA r6pjFrn0gXFkr4vQFjfZNk1BrG2kD2QbkkdI/YJrYmBooMK2Pe70FYsMrC/E5szDOqdI48ZOyqd5FgRP38MSnanrU1LCrHzbTc0y
# DATA kam4gpIfhiLRisNk37dIgJzuXf8b7BtTyyIVTcXePxUN80sF8qa3A/XEhoEEFBGHtx5nDSt6A74AmNotMTOw3eI8uEksfthVlVe+
# DATA u+usdhEoO8hqDaLv/VGmqGZFMlVdS3mmHonDELKSa4/KznhFXajjBCAUm6Lin4hFSvijqUXyznFPQTh1Ngc0Rv5iw54td9VdA/9F
# DATA u3qzPrQ06vYTaG1cX3FH3DyQFKa2OFg+tE/RYi25e0/ODFZcsQh+hXIw/3/gq5SyuD3JBzkQXo9ZxRantC7KCOnI8G5CrqbL6KPT
# DATA zfwkXufRpIqi/dRHNCQzzbJUiKLjjGUTKU1kyR7E1odOWhH3M21+L8+NyD35K9UKLw+wfrtot1wDjhTo9jxLLJZlsNG9kOeE/LgE
# DATA qNxP3wxYqq+3Bq7556xK3C5LorigNjIiX+jIj5byYG5Gb8uSgBEjzegGrO7EjvqNilCREYH0v9Sd/YddqBfLHCv98Eo+7a5QqxUT
# DATA MUJtOr3OeCopL71Ykvj9cEFtQ2l5NkcZqmu0SZUN+lGz2JMdzK9lJ5GusrcFR1YvuMoGbDZNnVTekRtosN+hJijN5qWYULqiIOBt
# DATA cbaxqG4pYGhGKtLSnk9yo3JRTOSxvOoX1FwFPbUHnbPRjGK2HE4e8poFD2TAb0pZe/RCgtuytNhWiFj+AXy/QX8CKbaurI6q0r3J
# DATA 6qpKmpYvVFbpDbPs6XJ+ZTltzNFrRvPUehsSS9HpZb7RmXGC5FnZQi5FbycvFekFvZnB3eShupQs4pjJvoZ1SebzsDO27yDz0oBm
# DATA urgh17omxT6Tk+Yi+iC5LuptO/B8ImP6IkeP2gxRugOCJlFjMxn7wpdVKL8Ni7uiWZyK5I9OxSlN4vWp6lbF18hbalUTcoJqXO4A
# DATA D2rpSmfcX8F83yucjTZlWziOwXixovJmjTHLCfu1W/WDG2TsavPbmveO+N7HAPEBvHupclv38k5PkrITaE9GAIjRsN+tocJ87Tpn
# DATA KDo9xmTkQYM7+vNmecV3rndJU+KCfuSlpSw/71LpS2BXALlYgXUrOtPfGVd40/4NJcK2tWuBswEAOP7R4ah35iagVjMlTVgN69FK
# DATA WVqEVnnKc69cAPZr5cSIvGXcU6Ph4a1qvW9aCtb2iwcjOD7r6GCEhp06xQVXpEhn3YtR05C2DZVkZNn6qS4kxc7Dqhzuj7HE7m85
# DATA uQuGcP+OYiZ/gZq4iGDv7YHwILsudgPtcFVqIk6SzwlBQPSd5GHhNXKtAsYIrRIso5UWyePHm/cbvlwo1YfJ3wroEI/fldCfm6s3
# DATA syqysDjyxRdd296lZdYtkNddUMAy7ELYxiZcmFAWOpLFIM/HtevCKOOqUw7WlHjW33oh+Ry5r5Slsps/evVP8Pffv/pKTKGYapWz
# DATA 9MQqQYdBs7/WxVhU/Qk2W76B+fOKJefM16//7ybjwC9e/zWG/vrlYnB1aURHG3K6crlLW2O/McGrX4wxLUatM3lamCJ3+Avpq5Q8
# DATA bykddeqpnumzBtuj6E9H50tPUCtpQoIiHatZppGJ6+6ru9Bgc6w9jCALdoGGn2Vm5pbZ2ljDrG4YcpRdUpf7mRTEQaEV/d1Ynzyd
# DATA Ifo8ojc1S75ttdu9UbfdzqwvG+gZ2JFPaqmeWYoODiP0+2jtK8uQNgypSg229V6Z7q3VUI3po5FOCBcbEG6KmO+xTsnGW4+4zCZw
# DATA ehDjerZ5Mf6tkVSc6TplMesxobZ6SiCBLWup0/S7aOxMded4OVw+4ZmZvsuSSi/QF/mmZLfL2khGZmlW1Rvc1dVFNsWCtoQzKV/A
# DATA p7AVnv1OhXo9zZf7JJ6blLyIralnWBCrgVN7MDoNFCpN0ANiP3nkUlv6B1sXtcyhGMORm3+z5h00JLkKjZEfMsmoTFEvQ+ZMhh3w
# DATA uEnnKTVVJOm8jJdYeJrwIBXETk3SzgnaR39YqSNAn/Ad012D/OZNkB9y9ZRfJkpMHuhsI/ZvDnGm33Yy77CoABXB9mCflZM6DkNT
# DATA 5MMmGTYpsciHXZWBVVpH3eF04LAwxybs0dvSStykMSIXMC5KV0uBY8NUMinKfW9nY31PleDeuf/pjl+Ou87FwMwwfDcoGkc9GsCu
# DATA C52epnQ1wBFcAYhW0zjCFzX8T12ePNi+90l74zNX7HS5ZSQclLGEJPze7GRc2IR/LtIoFUU9yYcFemJ3im6/3xJ/SjRHDaet6xky
# DATA INjYNrnOtduEr+024lu7nRo/1KL/dDg7oQ3HPzuDxu7mR3sbOw/rifn98eNHtpcWP+d/atyBrkJ5rQ3XfHLt609r6nLiCDrMEW25
# DATA pGaLo1pG/SQ/Y1E0IpWz+LV7BlT4ZONFf2rZa71UgDl3pvPQ3BMHdsJzGckT4zIVNvfqH4yoqi8jWm4NXCai7ntzXPYoMZWdCEXS
# DATA wmAY5e9efUlZJv/oD/+74P9OOpMfHALdGJ99fWOswv9u3bxJ/8L/vH9v3Lj53i31TJ6/996tW3+UrH4TAJihuzAM+T/p/n/rysqs
# DATA mKwc9ocr+fB5Mj4DPjq8sXT16tWdvNOD807oAXd0TAtEaT7ImZtu7kUyPZ6MZk+PYwFU0L4BvSwJj1NyvPqNdiWkMkixelP1FK7u
# DATA dH+Wn3CNO4YLt/qJXED9PSqWyNkEL2LQRLFSlLRVk4keDKis+hPHVH/b13nvmTNXV1Onn876PZ6DEEw1B7pYApWH2zIwlu4AFpRo
# DATA eyrffvXVUl93YNFyD9dlwMUQAlLDyRgLK/V78MKuecSuJyQASIiRcVZfst07q+uZU1wt8KFi2usPG/2iM52e1UIHOXcF6UN2Ak2s
# DATA 4CbodtJHF3WWpUdDKu/W4XzlJ+r7ZuJKwjIl2fqG/FvjZROP4pUzp+kPx7OpeqnBuzXayVlF7qtVUbGi3ol2VZbGsSj8pi3Na3hf
# DATA oZsaSC1jNHegEHlSPAXww3EAlK9jcUcYYy58cGDdP/yBpuu8dxsPDh2XIw41Iv0WhneZxayP+2aG7XZ/2J+22zIzVs6OngEipE7W
# DATA FqNs5uuyjrXDuTrO3VLfXTlIvmStt06icK7VaiY4D21vbsl7t+A9V4XnP1VV+KjHoAejx/CsY2BA8uZoNrXOAMBb9616TuPrabVU
# DATA igsyW5jZ64WuXX+vsQr/bw0XSxXEsQ3+aDbX0vNFZryTn4ymQusKdaPn6ATe2k7Cpcl3dz9OprMhrgwPA7ZI7fCiwVGD9pL+og3l
# DATA HdRV3VdQbqcX7leCh+T69tnyh6PJaWfSy3vLjyYj9DZMzHbab+EvfGcgcM6wM0VdFgCQlAs4dye0kLHDOqAobpvzZx87naKC1CWo
# DATA OBdPYCz/qKR2cT53osSoYJQFF3TQHFO4pxW2uSJ+TNeu2XA8dzIN681wcUHa7qfrXOz1BxIljwrGD3K4vk6IppnP/ZrSvqMtGS5K
# DATA a5HKRzX/QIuvL35MdBHBwnti3Y/obdaQtll8Hfe4CPnynqRTdgH1Yvn09JRqbi7rUTmfuRkxhKxjqgcekgOFRrSaYMRk7YaVvQVP
# DATA 6kcbe2JNXcsWcJEFRAkxbMfCHoQPWu0IdRCALfyPJtstTb6ddCihDYSuvBZe89WaGIKyid2cZxRzq927Jqkb15VByrJLlZmlMPez
# DATA dJQldxP/23nWIp94oQinZoM1iOEiOnmal3h4CVt2irvyTGL+wxcyEmkHMpYgotadKithmIfVzQ6k8cvrGWnczevv15N3V6/jf27g
# DATA f26eUzOFsHeS6/GhbVMO0BD1QVa6+0HU+ryNIWROjjr9Qd5rEsdIlOesWURmB65FNqIWtVHVkz1G3pjFqgJ4v3eowCfDnDS2Apjb
# DATA aDZEh4kTaNpNHm3v7iFWkKuhH9GHk4Pb3cmY44uMMSas1V6jSPojQPSpU9AxL2YDPMS9aUPdWCgvn9d1HRvgsx/A6I3ZtBtTZZV2
# DATA 1i9GXOCYO2tInH8t/R6y3ndWV5urq160AffVmP4ALRHxmC09nLRVvfI3reiE5XzJF51Ctaj5rRtmzpmZr0wVJv09y644fJ5PQA4t
# DATA 0Hm4+NNZp4cy3Wja4eKvmCqk0x+y3UH7FOPNz2HxUtsVe2ELuhJHrVQTcpeZAFRngwElp69N0v315e91ln+wuvx+e/ng5Y36jVvn
# DATA 8I0X0Vsqn7LI2xvlzKyP+lOS3nsmz3/CcPAQc5LDhxRpZNV8bp90xiSg8J0IBZT1e3ub390gMwPcvODuhE5D6f3N3fUPHmzcJzms
# DATA fwL3SXr8YPPh5h4/zV+M0ZaETzc+e7S5w09Hw/YxVw8zXeh6XgZ24r6ii2eY2c2FyPDZcHQ6VHqBRPW0xGk5TjA7I4zTo8LpvOni
# DATA mgXcuE0NOAfbalb3WuBn7emkc3TU76o29rauJndaPAT+8f7q6ntr779//d2b791cff/9NXVroVY0g0ijeavbHJLLayKzANyd4Q22
# DATA 0JuIzsVPz0g2i6ysjdg7batmvIh0OOLnadaYjccgC5v8YKo/fUPZ2m7vbOwC9YW9vL/+Of7z6cbGJ/jvw+2tvY/xj8831nfsy0rZ
# DATA RhUw2miCDto0fGKmxT5DnQkeOsoecBDMCLkADWSbbvXqzTxv635UNn/6LDnMuyNMTaAb2sdAUrMzxu0jJPcVSh4c2NhqHtOENHYb
# DATA A4U/+PZW++PtB/ex/7MiUWfgNln9nvNxRb7WE622vsFhWvT81NARQ6DYoq5pFNdkxd2284p8L5+MgIF2hkWCMbJ0YCWxiE0qGsnG
# DATA i+POrCCv+W6Xy66cwO+EB0jkgDecCy4i892WP6g+cADNNd93RuBMOGUojCIf5/GoKtoY3ajCaZuHXeZz5tyfFIpcsXHE8zfzt2xH
# DATA wZaBjp0avLlt0ugkR7PpjLZqiDa5IiGnW6NXsq/XMVQ1FjycdgUOPS7QS4mLNoFAk/wANvc2yMtTuNbzFE86ZwmMOmRe0BlQBoik
# DATA GKPAr2hH5ym5oi45rPilYVtN8ZRWKK5K3Gvavo4XWCNn8HngVynXnTE0SB4ra8x1IHbLa9eXb6ztXb/RfPd9+L/vBQk1UpnpA9zN
# DATA DzBmFMYTEu6821WEo6kBix4TxMI2kT4OO4Nd5OuUGAnFVaqaiU5dNeL3WRak/EotMx76X+uVACmULJ1pjHOx9rnX7kzTQEzbV2/X
# DATA OaG0DzvrW6uWX58SqJgR5FlqVwuaWcS0he7xNWmVJcuwp88HGA5KUBt9nz0EiuNOb3SK4aKFtQzTzUXI9xg1O93RoGmdBRG5SOsq
# DATA 6YlY+2w5M6jvQOqi4kJ1FXCMQZg1M2v2cqCfj2HjUO9Us5aiNH1mgY/UE2ppL9VrXhSmqZtiQs1NsT6Bpx/M4t0XlMJbWu+rXtjn
# DATA j1eZ+ZVDImGW1RptPTejhnRVjlZtPgM1dwQ1U/c08DUkc7OZ4xy/TbIN3Pa5Bf66cX2ROT9Sc9X6WEdUtcVUieaBP0lUneRSitEl
# DATA nXKUeIl4igJTQbBV8ZltjZIQhW3Nrl0/yJL6nTQ45VptI8taTlBteK+IR9ag3J2WOlXlBIQ/95fXDnw8qbw2rN2q37qJ9wYYLltk
# DATA Y+yga1bjKn1fJymO0UyEGME640H+tNM9i3jKCgDD7UmpC8I7ihSdHYbXt7rmbNq/jqp1yU0MbTPDXt6T1Xwruae3JgGhCJBlSipK
# DATA 5bWW5M9hDafHOfd/Qpob4sAdzIiFLlEowciFnO6PTIn6+aBHUqZzZTMHJyQrLuUgaqpWa/hlPcbAyjjXgSaKko+bZ+WQJHmj4MJW
# DATA BIVm6HOJUo16S8nB/fs2AZ8urTrTdZR9r1MVmSs2h9L92k0Cs53pG4DTfzokdvSyAMgyJriqjcKpRVqwDwvlL9OHJ8rEKVXpuY1Q
# DATA yPHMDKMfHRDRUtMyQUiK/LRx0Fpn3Heu3opMwnOl1a2R9gmjDDHagszMK4dnywp3KDbDoQkokumgsc5RjoYxYyaws74Y06ftkK+t
# DATA pLZC3sqPwUuBbQEcbDOP4XVYxXUP8WipeJuC9MwkL6J9hyw7WIKbbRkIS8OjR0dHRW6pyVfryRp7Qbidqmxjc2H1He6xpTSH/JOy
# DATA K/0xCXf6DXfvMjaSceMZgOgVpxDdT+mXW6XReUHITV+EARHY0KhwKEUP1rxYjKoS+MX5QOVkhcscGaJph26zNlA97CSUyjCBe3d/
# DATA 1Eu9eEJ0MZZcrPsym4MwPjVUOWWcQM43E5XP+/6MjSW5iGI8NIU0FpTUDeeg60Z6wZj5EH1Ja7F5ZLcZFurugj8yv5IqtaB4atoS
# DATA d86HIBQ/81mhAxCcptXN3VgvZeoU5QKpls17ZDi/1e+VYHrxTjeoC7mDotI7R+OU6DTIpd/JNy7+Tcs8sspl8FIW11SnVRC3yXM4
# DATA dygGNVFJ4mZDz7GfgvTYJ3Q2Hc+mZfUsy+zJ7A2jp0zaANyDQ7QlQz+HI/Smwd7SkkLlzuBA10aD58rwp9tKcg3OmVxIej9y+FZZ
# DATA vOqJn3mjf2R9by+KHI2HZzXrLfAC7D9bRKUK64IbfIJ2gjO8yDgAUBF0RaN7DBOqWUTWmpqgUwt9JXj9/KStvR1syddq5nAktL9b
# DATA 7jacdffe49299vqjzfbe9icbW0hcd1ThVvKBYvNwogsyKhVxy+nq4frO9z5Y32o/3t3Y2Vp/SOoXpTPt9EB4gh60S49VjFKL8fHu
# DATA Hq3v7n66vXPf7k59gnOygKOdCuSnZhkooWmeQXNZoab6WIh6Qv1p3+maerRzscoTf0WZAOPY29wR8wW6+hcURGwUYFHG1RdRYpk/
# DATA wbwehj3vp31P0rAvI4iGRv5ptZSDN3/Rpg6N4MP9Z/PVwPw5tzc3Kjov2E/PrvJrmD6s1RUT1L3bQmKaH7HedtH/gZVlrs6WykKE
# DATA hX0jsio2RWNURHKOO2doqK3bql3X+hIBjjw0+k7lOq3uZHC3wGuZb/XlUBF3d1nGsx7U1Zws2f8gyCatO7PlL5WDTl1aVCPdZbYw
# DATA 77UoAYGSc6Cxpb/XPzrKKecZ3whu06AjgBnyEpB4PW5MPva6eL1MhY6FwD5VwIeH6k87tqYZXa6VtFvZcd1luHGIyt+7nqADR6nr
# DATA N3VHSGWm7B1wX6DAEIa8Q/WkknmO4u4Mle5R2VCERDNY0/NSBm2nkTZsmU9EyrNHoNEf8IQQlWq0Nn3MPVdKPbQrHYmg0ExeGiHj
# DATA HKXDTu8MHsINlgJMZ/tX1YZc5WpPM5ViApsr3S7X6uiCeMKfzvkMFXXAtqeFDM/Tz85Te4qkvCGvQCEbXBsEumhqw78p5KN5Mvc1
# DATA j4Y9muQwg6fHU203tzki3NdZeG4kO2T5SMw2uFE8vclZG4QePyAjvQ+7B891VCAb5pkMhkfHjfPXETZnQFhxzezUmd6zXYvJmD89
# DATA hkOCU/sOYXoCHyCbI/vCGSqs/WndQwQdlK8XA8qsyYj0gYp50Q6jCvuAlKKy4eoBg5F+mdo4lCZD9t2+qBExQBsoF1kSMnFwW5mx
# DATA I2SxnK6btI/VtNa41EZSOkYvdaXuVp4EVSI88GE1FDnoRmiZi5vx0b6VrBvfJLSvgPw7GAG7FR1TohOzsAc6ORJj0pJht485sSlp
# DATA eHIIAmpvcMZ3wEZ0ICc++81BHAezuvYq7iWvq5hX+VG+J+tlbTbGPvcRvyc5nr+xPufTkYFHNLgfUV1bQUz59XBNXGRz8amrrs2Z
# DATA qew85jI3n3Wr2z6wIWAretlEdhS/dnJNxXCvhEmqBcgZP4iyS5GFI+zR4t4RBifKUGFxPFQpN9z9eP36u7d2Hz/cJb8WrvMlYRCN
# DATA 4rgDL2tjL83rcf6i13+Kx5PUPAkxjzEXiYTfT4Ypm4NIAiZ9vHVzezoYHdbSa0L6s8zloUyRe8LFBExXBYWuHiCrszmj3Ug/52bK
# DATA rc1pww+xgeE6/l7MZXSdCems2fx1O7HATXqlgoaewWO0vovoJXwKJD8+pqMeHao0Gop+qSj0MKaZ5CF0qE39UPDbkeYW2Yl+UzKK
# DATA e5VaaCTWHCw6AF1dlvHqooLbyXMOgNYBsLfW4IYeG4SktDA83Pb9UrpD05n1umw6IJ4sc3K2WFx3bCZnZCYojQIPP1A3oWW5CVV9
# DATA raK6owHdiGlrpCV374D46N3VVUt+UMHZBtjNZO2//eh/exf9APm+qW2KkTudrtsiUbVzo1vnBZ1e8C5iRaaS+/C/2d3euk+5qEuv
# DATA KkxwLnfj0E81kaEaFixVknyJehv20mtYZi6LANDwIA1jmlPooiXhUDBsVh5Iu/YvId7UrxPyzcd/vrd6872bbvzn2trazXf/EP/5
# DATA +43/3D4dJqMhCNNTyujUy5Ons86kl5C94nbyLM/HFOWEBwx4CKVUIL+UM+MD9RwOJDaPRoLSDU9qbFkhnPKE0zLouEw4isOR+tEf
# DATA SwW+N48MPR7kL8yP2bQ/0L+mHR3raQre6DjS/GSMpGJpaQ9dDBNV8xD1xJz7jqCVLu1sb+8pTT1nTtXtlimNns5Nki3d3/hw/fGD
# DATA vfb2p1sbO235Ml0Zjafmo3Tp8dam12NBRKkn/5YN0FBpsLKle9tbezvbD9qPdrYxk6Db2+zodMUud9fo+T3iFk1GOOPdzb2Ny/ZS
# DATA sMB+78Hmxtbepacy6HNI4MP1z9rYQfuDz/c2dtEp0gTK6Jf4HERoAmF7b+Mzgm+a7j8e9qcHS/ctac4o/Qn1RZtFe7q0jlfS1jCf
# DATA no4mz1A+aIhHUA/LA0wUnJc+IMes1gnIMn0yYEu7pX0pNniwhDyzBRdGrJO3tPEi7+6i22FLn0k5j0kV4qzQrIB2q7SyS+xSSdNE
# DATA TtUCmWdpf5OT4h4sfdpBXvfBWWRiAAu1pRsfbn6G0Nk3kNhCSFCs48ETrFw7wEod6hEw00Pc0SdDWyjmfBE9BqJugSeoaKVq69cf
# DATA PcKRvIHu0c4WqUEQmdJRuv/SfHnuzoXxIdm79yg+EYnHlWZstjATMka+ayg6udWwKKrMSZnKzhFutS7+jmQPCUFDaiZddDtj9GFt
# DATA s8zNDyuKofLo9F+7GJe6pQgGOtEt2tVU08hGf9x2WlK9r353atudTEgJ3qz7LwY5pe1ZTSh/Or3oF21CmG6nmLqPZ1RQlG5Q/m3N
# DATA Tli4nkizroT8bj7CfgB+w3xquxqljvkVhUIeK9MVBGFr0ZgJnegAes70qRbK71hP1znpD8gVuD++RVGMaTNls7/J3Nkfp/aYR3AQ
# DATA 2C7fx7m9JBp/nrx8uZRQAWyRLfE3XYJQakQ11fFopOROEClHE/ShWl5bhXsIWnHPCN/G09vwVb97MuZPc7gOLavor+/P4PEYbjzS
# DATA 5Pmt6kbn52pG+Jsn1O8f0d3/6mB0VUaEpy8ZDudJgXiRvKTVn5v3vclobPd3xLHDJWtUb6tXCb3B/yFRURvHBUwJtLXJbJArY5xl
# DATA UMJDlA6Pphz7wuHH9AEnXsvxAe2HOp0uGqueGryVFPhHGfnLui1StyPrQx+bdzjRg9LLdYbsvUrldBPom7tTiXw6w4IvihgvcpT2
# DATA cvKECNHqCecbjk2cjqAUpkflDoFM3+7Ucpa79N8j+m8qhMoaPwu/qGgrpZm6cFk87Q97o9MahsDK39pbcJ3oUU+vGmbJ3sjdwQgd
# DATA +MlbEFZ1L5+AaEgEA+VIjCdPhFwm3Qlcp3Mpo8xweePtp6bRLeRqkW+AA5fDA4uqANi2RsnoFP32WJbuo1ma2DJqdIFPsN1ZcfYC
# DATA iF8fM79herGGIdQgYXQm5KX6J0+Ka+b8w48nL1EvQ0CACyzwC9TrNB6CVLn5YHNro7TwYAw0BQHbA3pKmCE5A+fCTNQeFgbFnCat
# DATA SJrHY7jM05FNuOSHAIpsLGhLVzkimJaQHXVa8MFIVJmhhp3sswzpa27WMqw+kLAvnkXx9WKBDjIVxNdtkfBuJ0eDztNCsebbQPCe
# DATA WIHw3C9scI53jpnPTZhPTLvjpEdXin9tBmMKaveVhYeYCQoFA/LZm7NZKaJG+m2KzzxP48cnulH2oACly40oMMI/19494TkoYmOn
# DATA YhURRZyRMB2ddrUih+4q7ypb2tjJj7i4O3lRWf5TR7063d5Gkw75UKmbXOPkGd6exqgcb9FQ7C1FUakgErXSBuHiciwlrZcp76hn
# DATA MuRh316GPByN18yim36r3Z70BBkSTgsdyGvamHS0lFZmcOacwFHBvvBS/E1/55lyoJkUeDQtVBFDzKAo1dAov4jkTpQa0q1L3PvM
# DATA tuKxsnrNlGNEn+vM66hO0wR/3Xr33RvvViGAckTg24nldwgzRLcouuw3To/7QEhTeOYGEcOD0hqtvOjAJU49Z7QJXkvshNeEvOYi
# DATA XyMdq2XwT3sGa7hCSZ7ghpbDrzntKWjxj5PV0er161XweTxEb+nk8YefJtZ+qX7t6AweKCz0fpJPO5KrRDXiafjkH582dtubuzsb
# DATA H9XUV2qutBr7YcmC/e/CNb7BOvmIf933XXK45WgtAzIy5uEdkQs1+uBmpxAHvAgBbThYu+7Vcizro6bixFwTtRv2At8UcEnNawwQ
# DATA kjnT/dXl9w9ertXfPV8BbvUErS3cV1ZJgRHiMhPK9z4bngh02JZbxAgppvvS59yLHGUuwT0qqix+Mjb5eCdJZZ6ZXxumBseasz2n
# DATA VKdcVTeK7Xn515i0f4GvyIxugB7P9WO6tcoUG86+6FgSzUi7LkR8kXzmzgTDyVWe/q9hBaWriDsOeAghOPmW9tzO6S76Tl0PFK/O
# DATA dWIpxSV5oNagonh+MnqeO8kuLsuhJLNs0xCDCr0ITZ/8g8klgKJa8VEWGizRZs/v8Nd15f9NjHsc49f01VizaeN/wL0swraJggqY
# DATA +LOQJf3L4cB6oQ5X0rxC7yfcidpqT6so/n9vTNp/R+zrLnKvC7DvOJDmMVXLsA0sjvLhOIGeT3yOf4+HeeIpluWpw+4f0VaIcaCG
# DATA fLKzfLS+/GGjuXLwTqYYf80w0Np3mnXzK/tO5nNUf1dolnNhFAKnkuP6mKSoAw22v3bgpRpC+sQihPnoSktoC965mYKcdMacRom7
# DATA uX6gAm7r6FhEX3inf/HVHOaDEXq0T0cwkdH0mDziSXFie+EDzY0ZEoTWmqyDcBXXvvkR8uswjmu1/QhjO7AgQ+LXPhU718wOLZCp
# DATA CbxPpyPihcOzVLMi+G9mJUIky419cOcyX1qG8CJZhVuCdQ539zitREyqeKCvjfHqdTvr0JgVlwl5fYF0Mk+6CrsvAdVc6cMNryYr
# DATA m33D1ueCrOHBKWkuXXhGHozR6AWQO78oURI9v76DoHRcF79CPLAgPIskk8Ul5wU30iDjQnV0FLp74lYEyiKBDfLOcDZuj6mYJyd5
# DATA VD6MztnFd7omtV2qiOMaWYFkSnpTroBGQ+xBrPOZFhVM+0gxJJkRfdVEME+Pz63kG7p8MmXbuDZB9+Qi5/JJIjEUGStuDipieii9
# DATA W8v01hh4zFvgjCUSt0bTD9EJI+JlHWTSkBxBxO8fbH1Sw3E0r59DoAMQiJAFUNDzPLczZpCMpWMWDWTodKDebGI2056hnpUIG2iN
# DATA DE6sM3UtbqjwoVo4GgUc2FPiCASnEw2b7+59lmXxYf0uHBnq/uaOC9N4Jxwa7XVUC6Qxp6eEirzzA6JSuLI1+6kIV65HRJZdeF+J
# DATA 89qbE9thOa4IWu+sUr5TPqscee5NyDmwwQGP8IF41RMaQGqabG89+NyvamJ+b32ANUgc+lRxbvxco1XFUCaHMV2vHF78hk4tcRb8
# DATA z3BUy6rl79Idt45CEsX8RbEjkk5sMYzwiJ2VsFhL3jWOznZS20q0NzbNFh7+no2JOmOtNwPZKLpa9MjNFG7L06Plb5sclIJc3eP+
# DATA oDcRpBH8q+QshiXbHCQUx2QKErSphjGp9RTuFHR8Jjw+ucEC/3aS6SDvoHrSyDeCt3ZeYBkkw9xw2r+pLLLCgeoeABIuBmfOthaR
# DATA fdWLURyVZtZwi98FQKQvbCjyV3LVPhqhjKwu5oUw78iYk1xHWtJvZ7NVC188AEHGT/ZKWgrJq1RiWeD0HxcxKmjub8wKTmkFd1pk
# DATA lKzFEA59/OIIJ2fKIabkEbjCKXByFVGyduvGt2+aiH38LBD3fVqGkxt3+pOCygsXsYy3Vpp3yZtTV2lShhTXFqKlZNDhLhbARCst
# DATA Blt5uWo4hYz62lfOe4RZd5ycVEHWI51mMncLw7Ir1ugQyzC0aeltdGRp0Z/OEbcz6HAxbMqiswhWWKvwfZjgkSAF2f9Z9K/h35M2
# DATA VrAy+Er2cv28algW9AewDMBEcZ4qkuVl+poLEEo2hVPO0I+acgf96FBbk2gYyTjASpNaInOA7CH5kiVeOsYGqxI2jbhD8yMlEv4M
# DATA kDV1PLKUioJ6UbUQDzKdaGja6R63JTWktSJSz+KeXwa+O9yd9F4J4RB3ZFxytsvixpZ0nxOMHeybRGOr9VvXz1N/2tVoJ8tW33ib
# DATA /hY2nJUrXQpd5W5X2NCfwh8yKuMEiUQYMIWNKfgNptYojtNQmtM6O4fEcQ8OVRNR7fGwr0NIgrhftVUyARWz02vaOjDOX18allym
# DATA K7FaYS1t1JlzU9Zv0bMausMDqyrs4Ck1CdZJLT5BNaEa8nnqno7JDcrEgz/3m9cpxdJ+6rnvH3aK4ydD8d1JlvPZkyEl8HFoKSIi
# DATA d4MqOkpzivIJZhHNu0mqkVW3wXVxC9QMZJESjryWKGAxbhdvNS3d3/67TZV+z0EISh5CFgl0yhfloXxuuoZXTMu4Ef5XNUJFRtF/
# DATA Ib6249mwO51xJG/3uDMpWuntP/7hnbu1LPV6QxPLNC/G6JpIo0L32IfXCkfJKR80eY07N1V0mapRM8lkREsRO4l/6mUaB++kUuEl
# DATA ejks+R994GzbtyTl4b8iLQanfcHf/875vWj/OOHRBGWuDpZuwgXdwcoTpNRQz3THGT2X/IbyrPBvmqVo4qGKHHRD4i6IaeJqyHxO
# DATA 0ym4NgyKFXlJJ0X+NqSbp02nqgWnSt7XhXw5MahmOO0ysJ/67vrkZ7aZEu2vKVI4OzptK099SrShawTr6fJTdM3yZ+DPlCxybKIn
# DATA SsB/XwxeKP9wvRwKclzG3xLXrOaM/y7jdRdJOM8Ojti0tCk5f1JblT9Q5XaOgZUXNezlCEVrRXxlOu6Twxy+vUNvBbmabsY6ggc1
# DATA O0AM5EWxSgc/fQdtkfbn9M7+DJvQvtOn+06PfjY4bt9Krlcox/Wa1e3F6TGLd7imNriCGeI+M+Op9kv2WI2XJo+FGSdhmhomzk00
# DATA J2H2gA4XRHpJhawXm0mouZOmS5jzNnm8Ttxp8TzgOQVr6QrEpxOE2oR2SfFF2pjgMk8nRonotsTXGffZE6T59Qm/U6CDz0CMN53H
# DATA hFt9ap3WUWtF0CqUi/1EoLBhH83YCV8LE3pwTIBJDMfKe647DuPM4qlGMWc856Z9Gh0Ic7iKoK+FYz9aTSWTkU3RNwI6hj5corfW
# DATA S0+lM8TEOnDD7HPqNrqsqwmlYjt5RK4FqgqGXXlY+UfwjcNpHiQPtgV/dguhnJYqd6I4T9w1vhOOxmKcsae/5yahvrZcM3D3TIfz
# DATA LKlWPQuEc+KswVHN2dvj5OCq8VBcDUg1Ukm79SxJZR1piJrKQO88B4XVTpm8a2y4jy6ibA2xcjg0LMuGQpIYlWQrMDMXCDf2EcJx
# DATA b5sJjTgBTboU7bMW6zStPP7EPUoEMxfd9RwlN4KcZesQ0TT5xF+Q7vze4FaKAvYW6zJhxCf44l10QSZRipalcJZx0LmUiWKbb6Ot
# DATA VsgGOkwMRx56eepFtsYWiutYXocq+u5k9BwzC2jNL6czsR6gR6h/6bWjaOvoFKMuvmNOD9ZyFZwWs6EZ4FyR8WaZo3hxcxmbuWoN
# DATA TX+alyKFHhtRjOfcSuzQUClMJs1s23EgDhFIlDTkLbY2z0EwyyplLYKuLt0hvt7iNGJhlF6OkinwuxVVpK/Xt5INpqEKK4SQxI96
# DATA ++iGMls7qYW7viSJirsrOCxHylFQNeW97pgRknJzBz6amvCqabUSN2h2MaN/LLOTt3n+Cs32mYjcLFso45O3dRzuG9s7ReCofeWe
# DATA KVM3eg75W+NGvEf2Rr67yOY4tCLcGt+9ytdduqnSGEHbZv61tMQzrcQHJJ17xT9KL+AnMre3EKXEEUwwq9wT28VZteBWAIRFENLf
# DATA 11rghCVeNjEfrDJXsUuisOe0FsFhhvbKfFTWRg1er0ocVvgcadAZlnIjxa7qFhdagJUtqRglvzaYpdAPhHQZKBjSMXlp+yteOcTM
# DATA NRmN+6T1w5wMDdRoUaKiGv1UOcwaPbuuDXoMgPgZ9Cp92c6vcZfPST7onC07/prL6K/ZwLydKXvlNNzUdbY7ZiKT0N7D85xt0CtR
# DATA +VaW+/pIvL4fuy9/1vpjU2gRdURpIyV+Dz/IJDeWAunjwDkoplAr8woyvZH0r+aB3ksYNQMC/U1yJhjjn6T/4RZWFcgGh1lm88BC
# DATA uwCrFavmkWzLy/74vIHRhkthLV2HpFPzenJz9f1b9pK1zHSU6jwbT4Y6t8ajUSH5NQrUc8BAyfJRdX4Nd142oQ1zC/gAA6p2y8sx
# DATA oNzlkMRPKuJDa99pUojoDyXYPgti+E24Duz6eRIyAOjexJfevHlDAksTUWUnVyfd5W4HuoDler0tQ/OrDuVGUynQ5uedSb9Du1Gb
# DATA G9wKaCJTFbicJ+58qnjWUdqdCtWhyitieeeajJUrgZ0Kp0+FK9sGl/AUqZusoLt66V+CHfKRwr6kEouPtCl7uVYnk52qj+wPaQAW
# DATA QY6brKsc49/Vx8mZYavlbYdTycYe1j2EPhAcM0c/6rtF58vmzjQRp6MwvLVoYDA7MMV97oSOUCi5Vsw0wmDRHemkM0E+ij7iTD+I
# DATA 2xNf0DjWRMzyFUTFMQC5y6H6h7nOo5pe4HpxBOICDsm8scqEx/MBNFQhp8N+QL6QwfneG9yOeSHlJ7IcgwiqMhN8n1kFDfGzqODq
# DATA iyiY6CjxhZMyE+lxPhg7JmTHCcXYMtTspX3ZlbLG713bVTT92JPh15B/DIkBNg6w7Gp1Bi+YDBkWeHHRDi6Q48vpLYsdHNmqEjAv
# DATA eA/myS6wx9ExLf8iRxotFfKWlv61l7bNFlIHo64O1pf0aUfd4XTAJnV42RYnUDU+PktDZyndVJf4CN1BdRvxCb23s7G+p1xAd+5/
# DATA ujPPPRQNGLeUAcMNQ/DcOc34v29fTtex9qJOnQgyTMyrIGd7ANI+NY5oB22PV36O8GpvfGaan6HrVjwPAaY2QOugA7a4eq3NAREq
# DATA +KFwfXfU06hR9hKRk+UZXSS+Rx0cK565aNJIfQyx0kTGu6LUlVQUm3FlzOw1/NCWu+CqoQNSGGRA8Tn8qRazfLW41Ji507VWL+P/
# DATA pLxvqxyfLm1RW6qwPNh6NkvvqQ17S8Er//p6Eee0CyjDxaC5NbJd/UIFeChm3DbBEs/6QGxD/0YnD067Xn15x1u/v8dZCLSy8+R7
# DATA T91ORJOzHyxtFCr89RIQU3luB1nUw4A+rpsqC4ubbn1k7fmuDXYedd8PpFo3YhyyY/xpHvJUI1AFjlQBshIX3hCI5YAsB2ZkFmWs
# DATA 38fKEni7AY2FCZgJKfXCCbcuR55lJqReKourHNZSTqXanQ6IMvcLlYFsGQQ6Ui7OT7JqCWdW1rs0vcxBtfVe6I7cQN3ms/ysqNkc
# DATA MsYxSsM6I8vswPDDZbhXYbUSd3ATogQzqM3T1dW9CUWLjJgiBJMTUqMtRWqHSCbxksINdkmcBqUIVjf6Gv1qbGxtb2zt1RP9a2/j
# DATA 4aO9z/WDjc82d/eqqnGUk0o+AJ5NlDcQyD3HKGu3Fs5PpvONq2o0LgWVzHuY7E3F9dosvK7zULCOnhmAOfl2btKKvA+/h4xLMCSK
# DATA 9kFCBrpwOFlqKo0O3DzIy0Dys/fKFqPnZKlhYZi3zy9DSL1y6URTHdErnKidfZ/3R7OiHYk9iN6r7BQFpMeNt9LAIR2iBGU4eEBZ
# DATA D+zBy2xTlpVLvlS+ONS388pdk/Jyio1j3J2wYInlek44udhHiXJO4m+caaFSLJArPW8sPl0tNzGss4Q3TCyJBJWsIcGtvJ5Eg3KQ
# DATA Ih4EFgvqxo3wL09ptwC6WlkwRhSk9ZKjkbnyuZdXyo5cMymjwvkpz00ubmHMkUFuGT9G30EgXz/h9xZPqeN04cfCR2BPiNFuIxza
# DATA bfdIBdLcSzG8NrVB0DhPNBM7q517dprurOC1wd6mhbbnrqDjHp2Wjd+c0Ss8FZ6t38MFZT12Gx0EJyxsUgJHB2GJXPVmJ2OxCGY+
# DATA 9FldqRWTl5Ejwpb5UB3Ay4pTnETYdh+PpBsIxA8PHy3RI9BbuFd6bSGg9KQNioOLJcWS41BZeW1hSa3aCm0li7Cn6EvzNtAUwkiK
# DATA WBthS7MP+6p7WP4+UbnyBVYK0vM2PEKFF8W4kk/tjF5OgSeq5XSpKk/03qsYxHmUnTJHJNLxognvZP0gKVJCDaXLSYW29JaZUpFO
# DATA CL2kl8V3mr9DHpfWLed8/YMUbBT9059ag+hsYwcV016WQSubEJVcHrO/WVj9abXyY7iX+p9ihaZ44/6QFPrBB1UDBMqpsoU6cXKq
# DATA ZhO3jRVuohJLKpV3S29BqJIg6YPL55IIUhZp5mTNQgm2WV5lKN0RkcjLjh+Zl407djVKvgrYcadcMtwIVK5IEiSskWgSI1aFS/Ln
# DATA 4iGuncTBCdX0ZqKrD3P04wKD4V3PPUJystxAkXAPqRG7K7tzcFzU+btKpeA8ddF8ldFbURtFlDYKvRuOQF4ih4dBAdkb+r+5sJP0
# DATA X/urB15xL8dhnmQjGokYz6ru0Gi84yijxpGfMQVUNcZ6tNKkkKm8l8WTBPtGLsyXf9R/gVEwMONl3lQr68vzUb9XkCFmhYyzE+DV
# DATA RdLpTkaFyRA/KRqlt+lv4Iarhr3w/fvSc0N4WKY9xzq4qHnPMed5KVywo7I83bbhSzJwxU1eEUxidh/3Ht3nHAooUepsCrUYAgsD
# DATA VAqaI9XcWEkwsNfcxvShI/WRYULBedCJS0uZAPkUzDkecRJ4IaWHTyB1WWiLWlXmDdCqAX8lln6A4m0cOiQKwkoy1lyEsio3z0sX
# DATA z7I7qzZcWlDChnZK6PLEvN4V2/U+rsfjmirS40XbGw/RN7tjRlGOpFgP0axE9KV0XvmbLEi43x4SV9bT5oPp70LlIuYn0iuDTXmI
# DATA yAKq7pLzz1eXt33wves8y9Cep3wFnpD4V3YT8jbZrmkT0GzdxQL1UqVE6r+E+o/k6ISY8zXV/pxb/3Nt9fqt1Xe9+p+r19+7+Yf6
# DATA n9/E//yinOp3Mb1Yfc4u3tCLaLVOKV+uf05PBhes21lPHs0m+SNM7lFSxjPvAoMuoqU7z/RjLJoMh/ve+t76g+2P2o/W9z5WzNvo
# DATA kI1VM9Vnow3MvDMYPWU3PPS2Un2oYpPXpdKkXXDy4frW5ocbu3umIiX6etIrtEI+WOent/gRhcWpGpW3bob1LLHSg9U7WS43tz7S
# DATA 38B794X68NbNyOR0q/sbjwgM317a3YMZtbfWH5IvZEPXamESvvRvth/vbK0/iDRYtuqHSWMSkyNdsWffzsa9jc1He7qB6emw0302
# DATA G0sn2w/ut3f3Hn+ACXfSO1d6I0IyQqC7d/C/yaAzfNq6mg+v3r2D2cUpQUmRT1tXKf8fPKU4qbsSBnBnhX/eGasnKE4bJ9E7K+O7
# DATA d1aoe3Ty37y/sbW3+eHmxg5HkHRHJ+M+8ijK26SSNlHOppvvnT/5HqDGxxufRdoeUcLvWze5zd72Jxtbpa1uXOdWG5/tbWztbm5v
# DATA 7ZLpooGzoqCPblHQv9/nf4rnVDu9MX0xlcckaqWNF9L+ND+Eo9o/AvadngP2dwcduFPuArD5CmZuY1odWqgoo3aYI87PDzc3N1x1
# DATA XjhRd+nZpPcfP3qweQ8REauGtz/Z+NxR/cezwLkZ4GTuCAlON9mMmqssDQQnhzs8mwaeFJKFL5pb0ouAWiDZXNvKNqdqq9tpreL1
# DATA 0uvJTt6dUcRAaf30AI6bW99df7B5n6AItyWirPSNAg+ROC9VopfJwFQLzZzCDpiAQBIqwq+1b5MCIH3yhCKH6EXFxB5v7a5/uNFe
# DATA 393d2CMSnGZO4mab0NvlsVCgj+dvxmsgJ9S8olI5qrQLOqMz5l5418+ChHkYYlnZ1pe/pxKz6T/bDTro779Lydk6k2k0ZxO+QCC8
# DATA 5KiNRiM952CxydTKotVIox9706h9pwms9ofjyfCHndmLHw5ngx8Cvdhfg2n9cDCe0h8ZNHrSaFzLviOzomp/m6GQfySzcPNcZzqS
# DATA rZgdHfVfAPqe5lgNQ+7Ihghll9jRSELMdm9EsvOF8c7ZVsG9u8n1d28scATubz9c39yKFRvSxIx6bEywLu6Y9gd2iw97vzfswE91
# DATA 9jtFt9+H3wKosvx0Fzmhanr2GbUTwEntW16uSh9SkUwQUMJmTbfWztUbwhJgdbYWvzz6CoGNbQ3pVvUcGmmWZRcFfJRGo/IvSLrr
# DATA uDG9hWzuCsnxJqd7agCmHY8mC+A15yswaP0/enZ3BMdTEJamQDbxBZoLpyz+4rP+IYCyIF0BKnBf3FxdncOyCUC7nz98sLn1ietk
# DATA GU++Xp0ofc5g9qasb90D8Xp7xx20NirYFxEv7pQQkHX55UNGHc8q08pXpYtfBFqf7mySq1HJEgzcWhbcLBfMggL33hyaNJmt7b02
# DATA fLhxD+bx+YUnQkb2y+etX3iG0N/jB+s7dN0pTT3fZksGUxTyyqexYxUibNpjlJ3B4dZHWwIZr9lH/CALKt2asxxXNLZPOs9yk/Df
# DATA 1CegxGnvvutM2/xZfqyIoplRA7JGg9JaraHMgmMwdGfI68ZJlIKU7CptBorJbc6/PXe3SalLDAHWskS5yw59X+CYm92mEy9VY3mq
# DATA 8KZ91GvxiIFu2Cwk4pdcVmZABonUGtDHJzQ/VcyjUl2MZiquBWvHXblAqXRaqgy8MlhhnwBBAL9wQ/nBsTxsuBJyy4OOYjQj9Jsz
# DATA YGH2Erz+YHNrHUgQvozZ69pWwQcaLrNKL4DslndOIumFdbwet1iwAIPK8GsRL/PIDcYzz+eVVvDpGul3Hmw+3NwLiynIbMvKKXSO
# DATA pvlk7upiRRfI8drMuT8c1b0l2L9PMO6iPeQMxDUaVX+lf/FH+qf+pkK4ovXf+3h966ON+2Edh5KAUofEND0k1uWaHZO1EgauaGGg
# DATA 6UYruhZUy8wXR+jq475UTT+YOCvkDe8jsVsalhYkMXZ/remlI1WlGcwYeAGkzjXdiQWpVlKFKBWkkWKia2UwrFK0XFKSKqsgcBFh
# DATA irfYTO7CsakBzYmUJn8r7K+iuI01bjY/rKaEPl/MnjgXPUKroX2EXXhbbyLslM9ZwDejXFz2BLVsSidfi6n3xp0zbIPcirN/WSp/
# DATA Jyg10OVXVwda5F7PlE36fLi5u7u59VF4u3emKzm4WmrevqrRJAN5MuH07m5iFl28Wg2LWj/8HbA4GsjOwKDqPIueRRq4Gd+5xiO9
# DATA oOwr8hT53xwupzQBDkzuw792CnZoPukMqBItjrFvZYLWieIltQ+m9yCLLRqo2FezJt/LuUzz551BmlXkZzXdNA5HvbM6dXVvRK85
# DATA YyuFR3nNGm4FGeC2b2HpyN9kLbKKNk7fH9srxzme1PBDzgXLn72FuUw66ICCHWvdl63ojqurd8+G086LqJYa+DCA8eIK68gcI5ox
# DATA Uox1TjNJfuAc4UXPpi14idDFRgPsuEQ1yZp9KghDpyKfinB1Ba00Rfc4P+koB+yClb+ETdhoX70/8APu3LfewVoIUkqEGp0WYq7Y
# DATA lzkclKwEm1pZih3lPr4j3b5jq7zklCIGI+if7tYwjJshJpyjB2x4IrDu9yiACw167CivffQp9R9GxRL8A64VjrGPnR24Cmdj/LOV
# DATA rKotNdO/jIY0Np5S13pjohHLKw4jTxushtbpn9VzRPaTzov+yeykrJ6DXbzBq9sgAJeetNlOdYh6zJoG5xrINphK0YXqjVur2UGW
# DATA XYLY2MHEkliQoMfbVJVNW6LNNRLg6xsKTzn2WSGqsaBfZIb0gRPsPOhR+jhENzcGmuUVKwSIk+dEg4DYvubmEFQrhIeNLshfOBQG
# DATA 5w3VoLI+a/kymEGU9MmL1VVScKt5CJbIT594Z3PSw1wcQCpR4MuXrN8/P3emowR7WqVl8yIDdraoTM9dt4Hw3Nv4ePvB/Y2dNmb6
# DATA 3Phsz5sJQw5DPGoeXF2lcEqlFngWyrzFqIhAvbl6M/4qSj1epp3D0WyqbfL0a8Ua4LzRpzoxOblECJoupOnc2fi3j+FyeR8k1Y82
# DATA do346CSDKQQ7vRwB6Bk3RA9DVImRvKxjOjX6uk/UfWTomV0JbZWSk60Jpk+8STfShVaD4jbs24MHm2hEDA35moIeMEEoNRR5sr4q
# DATA t/gSSFhTUzVF1NgnsII/ZOc2F/JuEyzowXk+MOow8klkZkT2y8AXAgHWVEfASOvWEamT24pKsMjd1JM/nY2m4mubadIQHBoTn51b
# DATA if4q6JLk4bVJrKJSUphFcEVbU+eTDddlXQyCClbMn2cnVR1Wf38JOW5nYwvpgi3GxXCHt4/8uDTcARawRVOlv+bHKP+JfVq22Zap
# DATA PDTRqRSkJ0U4XJkmYr76ZGv70y2mrEqycidv4Vuxr7o/0KinTadnw66tCLN0Xa2IrmsxHcU3pv4ONBekSMIlxRQOUf12ldLGjodl
# DATA kT1Q2lxAm/3pjr1YJ+Rk47N7D752NbeofjBUpUTZLcpfXjZdSPxXR4NZcezmMKpCF9cC4emWfVWU3rtABy3bwbSg57h9CLbXrKAA
# DATA 8fvIhwVwoza5WrSkRgRStDbmu5HibkUOGNWBLS9atbSOBL6ZZqoGURbcYGUe8MFJvyugtSdTggV4+kaTDpUtpxNgOYda7o8E9mXM
# DATA CYsepg38z01gJMe5lLISdNS91X2IRFTBFVq8xY/yHJWj7J1iV9b8wgq/8djz2NdCJiyKUUy6bYcOwKEspu0S0mAoW8N+FdAAIb48
# DATA ZomxVSLrdTuNCfIiakhwAP72TJs6g1+lSdOamEAvrgKFk4b3SF04VmI7eRUcFhkUr8bH5cWrtR1kknfhDmklf5+OpqSf42BMzBQq
# DATA Fd1kILgVWiXb5H3TvVFNMEp8TCRXGjTGo3Et8xBetXXDjxyW5NhrFiBjzg5y/6UHppT/8XdfKweUYt88qCoUbk0Giztbv/z6LrKy
# DATA cOnRIuKLlRr3So4LYuiK454LOiqyaIvvJqGHebPU4ywu3O3tbISmUf9MYZJ3WnaywiuhDYovge1V3IosVvFC5PHwqBxksP7zXLEB
# DATA 9bs9HdUk0SWGbwHu1bIyAFa7H9FmvolXVpkFKJ5JxCyMdlRX00hNCG5drzor/14dZfW9SFyEBWiujn9ZnsdkAftViXHRyoTrBUAs
# DATA M/1qVro8XhIJDXV8p+VMpbR1r/80L5BSS1RMozjuXH/3Vq28/6/DsSKaQ+YNnC1i/7uAA0bJ3r5Fp4wr7vaQD4R60B+O6Ag6PhH2
# DATA F/Aza871mF3ExaH8HJo6qe7MKz9jhqs/nj/HQwmpt51LTuC+i6n9btVNT9l8B2HZH+qxuVBx4TcBkDk6jdkYfdhqNPD8jwxkl1ln
# DATA vMB3rPDSAFr7mjd/MVeekol+4548b3P1AfuhhHaG84TLERyAqxX/VbMrNUXVBKVi0wWcHkRC9ki2vsQpdZuIR1lmz0/raygrjKuw
# DATA 0V7sdgpMx7c9luDDE9cd06XtuxfGIGauoomydcKsZG6sN5Dpxt7pedcuaRV91h+yVla0WqSYJbWWsdnha7jbhLa7y9lRzWManB76
# DATA uccoz4A/XGSJ+2bii1gL/U+CoB+tbaSGAogDgpr7KGIY4gai3DWwD5agbWXOBxGbWekYtBveej/e+CxcKLVbKDCEIwb2jOrTaLFF
# DATA PuoPE2fCoZEtZmCL2Oupu8rJU4sLGTXtmS/gtIgMJ0c33vFgdIY5yGIaSPMW7jI6etaRgKn0zYSCYSMIvPx8TVWmchVJti6Uuwh8
# DATA nDaI/HiRJWG0iucanGPlP+qPUJb/vqh1EZeaBgEvj/IJZUMUX5KS7M9xtvPB493PQ58R51Zvy7Z25qAqoTqio4tByNZGDKeRkpoS
# DATA i35SPO9OpsFbfkxh0iCzuK7f/OoBYMYHD7BOydoiGrogFZVztVikugfAxfq99UGwWdUpui+ySZcvIdKGuVBO7dogP8IoyP7T46nL
# DATA aIuzooGUGGjNiVODCBjs7EWaxeuOcyKq/qFogTnNQePe/QcPpADDrMjblO7ASplzNBtKZhGNUtIFJ3AEBOlMrwNaUaibmqT+qrIQ
# DATA ujNAozN5SjNCbZzMrdumnIz6Fzp/tMfWgzmvZ/D+wB0Fc79g5H3L6STUjyLs6X6If7SVrle95T3B1/RXO6JEVSPWnA5IMBaVPr7g
# DATA 0ox1pxu3Fb1Rza5zdfXSstaSUrtnrQ92jTfVGPqoAYb26lTyu5/v6jzyRNP0r+1HW9t7u48fPTqv2EM+GHJ4al1yd0XNH/BR/cSY
# DATA UKguADtIooKlmMLhQEg52mv13mCiYi66vacWtt7ENMNx34wNVK+s721ub7GuZdcqmbzwIYuckbmHq/T0zD1B0dWs720/3LzXVsZk
# DATA 4Lftx1vr313ffIDu5LZP0Ddy3BY9csGx421nxQz9GRw9G2GwmfW7XWI40kfR69I+ZuIULOcs7NRtbeOafLLmpz81Ia1VxzHc1bnH
# DATA SCePKmXQZMsioTJ2zJZCFns5fGLzlkDONgp4p1HsSVeUW3TD36e2Mpd7n2iSwblUKCOeJV66hk/twsKEwkq6EE05yKYG05ma5UqS
# DATA 8mhFin9roRSvcw69UeO1rE7Il5Kfo9jvd16IYUG1Nt4j8n7BEO4P1u998vgRJTatCknnsjqBsB5XAYwwySJa6oDcoecZOV9Z3waW
# DATA 6KhqYNI5VdfskjuCczsweXo8t5Gqm39YAsAqYmyKcui6AMb5qZuDpOUgUGfSPUa7QLNM/yANYK52pp8KjcRb0CmYCWoVQl1y0H3T
# DATA ugTJYhSoFORSbyZKPYQYV5anpDpFhnutlUPsOF3t2xf1UB2hAEIgOwiK4Nai2gFpPV89IA2zbHENAZ/Y1JZkDGaZU+BckjmMwUdD
# DATA u3HJ4Yi2ziIVMzTCerQAowbs003krnMakk8SW4ySRwAzT+oS8uUqVcMhLP7gqfBMbENMc8HhlRN0q8mdw25xkXoyHT3LQYQcDXr1
# DATA ZJifShLRurAoO3OH2ocYaVsyJQRKps6B3dbQjphnsQiTcbiXP0eYWt+4Lxe6lTKMSR/2+e7exkNLBlTo4QwByFKzspehCxCByHJr
# DATA 8KLppRuK9l9ddSN7ynbSUuPEUVoHrERbujRYa601EW0ma4qONivpWT0Qvmxi1oxQMkWJm4Qy4eeM+83kTY7Seeb7Din+pPCMnWUc
# DATA Hpqenp5yCBsiIZCtOKZiA3hxsThmYYgefAkv4G85QiIvSRUZFBtsbMdCEIOegA3kqfwU/sYD54AQ2+y+BQh6vapNkbOd8uHGB/TH
# DATA uR2DpbGJeLNy4/UyH15Lrs+DoP7CtrYrfz1n5+w0hOzcGU3sxDLRUX/YL47L6JmjB5UbhOUxmx8i8vvSF2GOXVzoadDEcQ6kFjHK
# DATA YJWmWoSiBENHtY8uRSW+zdgvq8mc4gb8Sk2E1CTQQySkWKoScru6Ao2vf1xsAi2sSndqvSEIVQyuVXvSRZ2hnkUin/lG5DIaO3pR
# DATA Nrlu8C+onFgU0YIx81CJu/k+nJAh+cqV4qytkpTmoflPvbi0BVA6qJccxzcXu5mcuXRMqJYQrLpFn7QkbsjJ25PJFzDb0WQ9IZXy
# DATA cIZWLG6axWV3a7EHKgO9jQUxyT28RMek6QUF+nhmP1/Cx104qCf6B29CROSPQgs3bwGBnpqVXiJ4kxe+RUhzPWo07spLeGeopJ09
# DATA NVXrVn1e5Maxt7O+tbt+b89EK6kE5zGDuLnUkFRaentyrw7SEas+F+EbLmIuXUQYjXxqsR0jIhrOMpfr5S/GIMpShKSFB0FhbWfT
# DATA JZ07Xzzx3KhO3nBf2ouoR+ZdRLqzCemwWm8kQ4md6LniTjimw/fq8ttsf6YMk1jVCdtrfxIqjhAHZ3ANVdPX90lz3k0JmwEhi4E7
# DATA vSHItNQE5qr9Ga6uqMtVJy2is1QliFTpkmzscMSAC6gIpK+ehr2WbLSCtZQ4WXrgSf8pBYO5R8v9dMk1iofr4l6yaqS/4G3fnLGn
# DATA uSPHqe1FqHPRKgFE1A6ib0SyUvs2FJ/jJeZpxEZ3lHriHwBflI4fE7xveKuUDzysLl+7QcvI9ZqmagaNyLgk30aEUWumfta9UnE0
# DATA MNXz+LpPF3EvMEmLAtXD81BBi+rRI0NrJrjb6DYH8NYWVWh4LrKUyAJsEkgTXIyriG3m3vZ3N3Y+x5DyDx9s3ttLsyq6pZc7/3iF
# DATA ywp3MtwctnWWkCx92vWcqKKRfDyXWlYu+JvkjdLgimY4bu3gci62UPbZCG+aX3ZPRYEZWaLyiIo2wrQW9WdWKvzYxjqCrz+SmoFc
# DATA 12wLob8Vcul7KXcQURop9hnDXaPfSdKn+TCfEErCh+qceHof7anY1AKb9l2cI4ycq1syXJKn/c6Ao63VaXXccORheRyadsmIR31d
# DATA JM5Z6xwuEuqsJviWYr0cNY2Ksbh4eBebPzSDkJQB6HIVC9w66k8oyGSIBZekhe8voez81LS8hq+3Kf6XJruinWADr43h0NXe14GD
# DATA jBe6xcMtGroVCx95wzTYYQLju2wTdCJLrrC7rapdki240ECb52w4Sk8WfIPAKNFvabJY0VUsJGyxGTmG5rKJOWsnpZ76FSjj9Gzr
# DATA YaK97E1XEAsXXiQOoMrHEJOy5ZPnMV9eN52f0hn4TNW1LS6VAEOUlFnYoRWiK8wA38ywRn2qJ4c6NpZR0YAg8fNWYB8zjog15O2x
# DATA A5/hyDPNuWyWIdVNJT+HdYPyc3W00gkQzdEJxYdQzLlKDmBd1GwTZGVWD4weR4WjdKVp0+FoNIi4wqtJGLWYfsReADw1feOOBgTo
# DATA rCML66MwHdDGrk5SZ/bMcdhxDG7mbBhVTsTFXC5jpvWiqmsT/h1orwEqMcW1E4LO4DZxLtIb/vYlA92oSqqwCVP0fFIr+yrfKveM
# DATA CmxDnG8RZ2yJcs5NZMmyV/ujsixS5v6vAqCe56L+WcRYpSelvvMvKxaQo9R7AZLBGTYCiqHvXtFwLptc6Nm5ATMuTbAaWc8PbDJh
# DATA NZFnB+d+rIeNUJdGoMWQ6EJqxwgfiF0zIquIq1DLxebFJ8/augj+spTFIMK3qBx+6QxQFvq2f+C6tNUX+0pH+lUID3X/c/3GCf8r
# DATA nUAlqsTu+fhMsjg5wLgMqCuSRnHm7lG/y27E/R582D/q5xMy5Vg/JZuUmn5tPpKY3J0omeITq7tWK+TjmVFkFvlA6fVrC/J7j94w
# DATA /5dSjA1eYk1WyunNNMtsWSyTvlJvnJu7mlE0tdaF02vZySedHFtqHCvHlontf5ajBOHn9Qns/xEOW+kF4MuwvpuQKInCkiDuZxfN
# DATA SjntTODOQwHgOO+VJMiXIayMG+qU+qUTsNMb0Sd6Jr7nq0nBdfOmuwBJ4WHy1r2U1V+zswBJwkIgvFy8+2nemDwdjA5r6bU0y87r
# DATA mPmvNeicHPY61KzpV4Crq1ouvISYrtbPoTLMRTEWuvNUuEs5Ea5NjcYm1rWpZNt4YLTEPDZVWkGPDJYl+nTUcfMR47xsdHHYsn0z
# DATA HFLquP1oCJX4/iyivIv6/jiGCq3HuRLxEVk0+NzWhl/U0bHtWDCtR0EVSFu+ErrYSy05Msp9iASmchOKimMRz7sy8awM+RzpK7Im
# DATA I3cpSNlil8qlSEXAw8saN6xr1WLbjFZ6P4umZg+/LvdDiDRf+Gb10cbWxs66ZVD+Wi9Xl71/GDu/NSNulXmRFdLUihuxB1Upphf0
# DATA oFCdUZjOheIr0kWvPuh7VHrTzJxLZVW7uIdUVUof7UnQfrSxdd/NrmvsHSVS8kVUO6FpI4KwtL4FvSakp4XWafA7QgrFYM2CULlN
# DATA PuaqyHDxPEec9erGymSIfFs9Q39aHlEt7I2s4UKPem1vX6K+/HJx5sHn++mYiCV7CH+T3Nf2bqk1+9cHb8bOeHPlTROvtSgLE6Qx
# DATA lsi6Nwftve8c+mq+xt+/odrAVRl4YHSuHh7QShyXqU+Hy5kl20oFSj0dsDbSEIII+9ytPwry4oRcpZ7S3431ydMZAvsRvalZaaVb
# DATA 6SYz8ORwNuwBG0+A/HUGCRJZxS4KIoyj2TQhuKHmCysw4JyLhi6EjD1jRvN2RwarpcvLdmY21Fy2HmlFQtkXLG1WtrEysQAQOgAZ
# DATA rWat/I6htzxht8/F5iMSELKXLgOMhYkpIE71aAijS3wmaLPwBBV5XraQSPFhSsEm39E/+GVBCJNFy4vj6wZOPDj/fIBDpQA5W9Bn
# DATA MvHAbYdeOtU3jUMAvImxF7+NEkPVb1GSV1rmZNkcT2vgCmv50xlMpkgs7CSiGAVlXeO+RgWchYenAZwckdMFQN2BVr0UCPImqkwN
# DATA 7fzz4Wxgthi8fODI9x0Dwl4yG8LdDCGJKINdzwqgqiUwcWwmUZgo4wn9MMYLGwWqoDKe9OFIWKmZeehFcjNnAetYnWfoimQOCSbw
# DATA MqUWwlTob7z0h/MBuRjvuS3MRFBM4To/CSa0BiRfH1dd3gaVcaaki1UgQJ/Ug6W4ndXpAssG4MWV8hO126TqardxN9pt8VPAqYF8
# DATA O60RzwGA/dHv73/InQiPlJayMT5722Oswv9u3bxJ/8L/nH+vr63duHnjPfWMn6+tvffeu3+UrH4TAJhhlgoY/o/+5/yfXzHu5VVW
# DATA c11trtWvkshytbn/8mq/d7V5lQTEKdAZOHJX61eptgY8fvV3r3/0+i9fffn6z1/94tWvXv/56x+//tGrnyavvkxe/Q7++u3rP4Nn
# DATA 8OTVV/jXqy9e/RY+tgQn7OL/gte/fPUzaPyjkq/qCfz7lzDCb17/DTR59Wt8BYNCU+jyVzga/N+v4OmvX/8EpvFj+Pdv4UPuEZr/
# DATA 9vVfw8ufv/qyAcOTKuxq8+VVVfkFJnHnSm9ECSeoVMfdJ0+Gd/CPZACSWuvJk6v5EP5z985x3undvXOSTztUV6nIp/iStHD0nt7g
# DATA 4cfHz/v5KSZggj+VJg4fn/Z70+NWD6TTbr5MP+rK5rBcgNCYt9ZMX8fT6XgZ+cRz/PQe97K8i9XW+tOz5UejQb975g0gwtxyMekm
# DATA T9IiHxw9SW8nDHL/4fRskHvP+idPnSfklNe8nYwOvw/bL6+GwPyw8WGnyJdhLtYjTP+yzOKaeRpCx0ICb/7ryfN+MSPpeZofjkbP
# DATA EiqyA9Ly02O82xwDQzoeDXoFsdTpMUjYHWCvSXGCAjhfSrBOdoJ6dXgO7O0kyTsFGkKmI2SujWR3Ouud0bejSa8/xARPkrMWBEMU
# DATA zU8w9STNmlD97iPUmaOYdIR+KskPk3876+fT5PloACLknRVudIc8gyb5AJfR7/LKYLpH+HulUwC+FCv4vFE8f4rvSDbFtifQ/Qo8
# DATA fOfFyYBGtXuiXSqO83wa6w+3oNEtigt+RhZF9RlvBSbrD5p8H1vgBSGf3L2zwg3hDzoJeEywSCGhCCmT8HObVFDvcFgG0CXN6Vl/
# DATA bM/mW8gGsdEuvMDdETy4s9Lh04ajWt8f4gXFWY4xImI37q5AH8POc5B1+p3lQeeQwfIQ5S943H/aEeTDEUr6236eT/AcU19WqwLw
# DATA p58Xut3uuIMHOJHnfnNEQd12B/HxdDR5RntDTVdgPgJUXDCLmD38VMHnjhSUMqAYo1UJv2DKtHZ377gDWzhG2VqHzgGKw98g8w0b
# DATA 0P3a3TtjaJYn+C0cj7PkuPMc/hg9Ry0x1is8pgOABSjpNe4GiauIqaNGAt/C9Zsc70Cih9M2xSN2Nprh1uHHSuGlji6MOr57p9d/
# DATA bubNpKHwMeNwNp16B8bdig9AWFXDHOZwf8bMvgJorxc0RI6GPTjVTn+LbNoKzBXxnKEdAbs8YKBfv7s9ScZ9mNhsDEAC0nI0A6CM
# DATA RgME93UE973OoDsjw+fRYES3iLzDnuQJUfukN+mcIsVBD0KEMOyXRo6kN8p5K3v5FPMiwk0EZOAZni2YOFqYKUUOpUzqjkDU76My
# DATA naF+EfzT611BhLt75wiuBIiJY/dEAXbZoEDtMd82sF9T8Qr6g4Z31d47UzHl0/CbdaLsf9w5Gd9Guf95p3uGE0r+v18mF5o/75qa
# DATA 9QoSJTxPwsuB6Zth/8Dt/8Dt53F7RstLMPm3zOMvx+Lnc/j/gRj8W+bvC7H3i3H3b4S5M0bay9cM/b+fE0QEfz7vBEo/KnLFQdcV
# DATA 22S1IIxI3F3xT3vJKNd0zDJHRxJqCWsHtCL1jGyRgKDbnxDzJUWgBwgCD4k0igUXpJYb5J0JFQ04AaYNmDWoEwOGRfRP8l5yOOsP
# DATA prgCpI8FLxlm+rjAT0jaUvNTK8ARDEfvKnmg8AUCFgdGw8FZI9mcKhmui9XJkeMj4IBtkcbamMeVKNDpIYchNSVNETdlmcQCPOtF
# DATA QRmTkt08f5b8KeAKuoUpI8VxPhiTzgsnmXSOjnCXUCDpHOXTM73Cz0ezieHRsjSQdIpkMhtqUfMQ3arySSPZkJJGCFJcx2yM0grK
# DATA mQoLEccLkmGgARZrGKGQBOShwDadwdm03yXpBtaWT6boK/AUltBBPw7lRId9dY/z7jNSnZKJiNSnzmT+24/+j0LWitpi8i8quqMx
# DATA 9EPypLVnjeQe7n9C9n3KrQELO8OVS1/4BU71OQ6Rn8BOHalOSXMLZ73TB1o0yOskB2K9FBSUGbZDM3M4E1PabPgGWmiIJBSCIIg1
# DATA vnt/dDpkMQ8ByT5sXcAY9I3zpsZ4yk0KFMJhqnDKkcJ1c0b041HBW4veixMS8Z/l+dgc6k63i7L/YISHodul50+xoz7mYsQUTwRM
# DATA 4B7YT9FItkbUbka7Bs3zCW0ZwlKfKOx0jBM+zhWRAPR5iNSmP+UlQNf2cQGIzQC5Cc3ltKpTmb8AYRGX+P+z965Njhznne9XKYcs
# DATA s1sEMKjCvZsz3OFN4pqkuBxKjA2RLwpAoVEa3FgFdA80nghKsq3dkONowyfiOMIRu46NOOc9JYv2mBKpiPUX6P4K/iTn+T9PZlZW
# DATA 4dLonu6eW0okGyhUZeU9n3wy8/87ocBMVgx48pIryHcpxmYDVAoZEez760sH4+EgC5VQEusTrP0QUax4b6DzkT0MKJIE42JEfYuq
# DATA rvQenBTj36RKKWv/0tOc3QabnWY4O5rJN2bsX8bWvwJTP280kb3/vYfd6QMyX34GUE6Xa2mZrjzCQw/J4pmORuVuRHPheJocpGMK
# DATA evgI4T4chwnVhoPqIVZKjhK4fg6Ow2SvXJ6FsyjZP+xNR/SIXCK7bP8Q/deB35o9uOVXmg1PfkFY+4fYz05d/kn5JAlnB12qgffL
# DATA lLb+o/ChBBNPqIHE80NQBMoLbFIlWy8qTwcDStBBJQii8aPwYIhwHvI9fVBHuJGUqfL37k+o7R4EswePpJKU4slsMS/JPrASnsBY
# DATA 85CjqN6l76zI34f9OKVheEk/86sHo+jBIY0WR5Mybx086EWAWx/+lFpnPFiWVfvSl2l+SkYLxtWDen324HAmxsEB5QT1mZ5f8fH3
# DATA UErgwJ898FKa0vQ9K/9WMhqdx2Sez2lKr76sSjMJ+/EiVT/LlxLFQMqjfCJxajaqhzSVSimc2ZQp3YeFbDzABEblScU0MZ072ZWH
# DATA VjSpm5qksvNqpTqooH7CFip2jadR/zYWrz97uJJQTr4dgFQxFcQBlQxGlf7D6Szs0WzwoNJo6NSoOSBVjgEZCGmZ7MEYI5B6NH+R
# DATA K0XhmlSRwkVdYYr3LsbULJb5qw+paaPGHNQKhcp3Ud2Xn3VdpqJ5JPGg/nrvJzxF4mGcWuVn+9ZFFOX0s/2VOswz6QO/Wv1urtI1
# DATA qdJtqF14/f7u7Tiruqi5lZZVcXVlq+lEFOJfsi5K/FV0A2qahyqq/FkqcXm1E6FmV06HCX05qD7KBUe2+mcPdeSqj0yGWLngt6sU
# DATA NlW2+GfRAVtONEw94vmRad9HSdw/PKJuqFLjlOWaSbUqd1c4SeaZTZ0BB9NCKMX2b4dap1AH4DtQ+T/cWkY6dX4laOhQJQMpXtER
# DATA jeIP7YBb1ap5pOpV6vTIo6FfGgalYa00U114eT6d0eNDX3o/eR3mVzCTJaAS+NAY78azvaBSx6tLzUrj+KTUqODLPvXo1bqKqcqT
# DATA /cMRWUJUJeB2RQTkV+oSmOFRKleqtQY9ejgOH6g0+M3e8FBFqjul9jmmhNY40sFukfOlOy3VKGoBZzyi5rfPiRrFJWggO/Pv5jfX
# DATA 5M30Ek/lOoVYKwaYf5JbxiNksE5as9UbPorHR6X0+MjUGmauHVrtVVWQcDGfPpI5cYn3K8iIrpoKwHR+UKWKXMKEaQ9PemWviT7d
# DATA REQGKTukc+tqceBidzmN/fOTKJpwTfYrjUJV9qsN062YbFtXcx9V2HshedmSvKxLXgarealzLahShVg7DtFcIp8g7hfYesB/pOEF
# DATA amjlv4/YHXJuLhTb6aa3e6GMXMqrfxsm8GdF0+PAWCqHhWb5qAJv0EPINPCNg/hB1D/8WZl9MJTuQzTKso9SPgTbg3IaGb2hizbd
# DATA AtLJIcsQ9BCh4MlHFTJpprpzLAudsImyy/d69B+z9w1972I8SQ/8QeLRv5v6N26gHL5XIcuBXsNp5S5WmzVZkdYb1BDk7kF8tEgi
# DATA Y0hmV3she0OtcCrtIMnaJ1JVafNr1VTi/LrQLjzvSxutKIO/kDWNalat+e71dVo9zB1SPgo7NyY7U6n7Xun+GnYs+UUedYb5uyjr
# DATA UHIPdyjLJJrRrHCvVqJ6ToWyVy1RyVK3kcXoUaUXJv2H1shijTpNHuqLtTBdJAMcFj/Hvthujsp7vdkBZv/l3jAe9VeTybdU4D4v
# DATA VcYLmpQ+tA0EvkIB4Xe78nQkD0+wvd+2Bjpr29R687lBnWyd/q3Rv02YVoVy4vqZKwD22eWbywZD3QwwCKTQG0qaDybzoeTJXjDZ
# DATA 93RaNpVEsGq1PaoYv2mxrlM3QMlCJ2Fu8ZQ1IBloBn4MrRj18QEhwldpDXKtNto2X/Xswa9VxXVKTzzfpY5SZqoeR3cvuVbC+JxH
# DATA FfgWjLUXXGe9xJt4MWfVRNRjS0XMtwu0wGBtC+SwZFPhw1xnJeae3c97qs5tqQMqZTx+1NfNKK22UJPu6GTIxzLRWx3QpIx7UR2j
# DATA A0rKfGnSyCNhRba/52zsSkNbzar5BdKtaF/kGku7bqeueoi7yryAo96S+TFH8cMdzI3CHIV6Dpo3xb3ooZ0lxfmYbo66eci4W5FC
# DATA oenlkWVEmahXdxgm5FkvxHSD5oM7VJJc3fDMtwDfYNOtNgh7TMn31151NwMtH0tvZg3M6qeUBvfJ0cOC34AaSHhU9I6IabulbpoC
# DATA CmQSmeTrTLu5Oqnc0DS7YcG21S1pZWwt2AXFLlwMAhWkJ5NCPHLgW/Msv849pTSFLKOLzpt+mA6jfAb/ZBj3+9Hks1wD+jMBEYaT
# DATA +SNqbg+NH+wBm+723Ajzg+x99XOavp2V7U0Nu+B2CyfLE7ihH2FtREp5EI7j0fLgTTKxpjQulz595b24q/fQvz+dTD99pTSmPxxu
# DATA vs1TXvZpHI5HqZVNwe71UflSHha8UkWnVcFe1+/0crNbbsJqEnVecz3Mj44c40BNfLIQa/Zwv87o3MEALFb5dhZLq/VZdaCB8VXd
# DATA kHNr8ExlN/8k9diZt7owE91QHSqzeDQqJ9OT861sZVPPo5kpdd2N1rOf0Imb9l9XHfQcLjwOr9gKHvFPuuCoixyFs5SsEvXBnkDb
# DATA NZAH5vmwNO/LtIzz4gCxyY2jO1XG+TZb61GFYhA95J5cOvAD/1bZ57HR8hFZRoPYDNPFfLaY88mGYmbJnIp3+5exbLPGmsUxt3A+
# DATA TR7qYXedLSs1Wnd0pkI/+k/jqB+He5aJ1qRubf/hRqeD7WmoNdH3Kq9CvrUom2R1dOLKIqcxMN2VbLLrDM9PN84/C42yhpmrnZX5
# DATA +aRxujS4r+a50YWMMW2sbo6P/fL1U8gaFhvyM8Qds2XFYNg8LQ8G2sfYsKwU/eAdey5lV8+gYD5rM3a1XtRrXC84D0vayt0YH3bL
# DATA iOuFR/VOVji5CUUgbjo11cwPD7unfufkcieyZv7DHTlVJZPuGS9ppuUk6i96Ub88nnKxyFdqHevWxDjw75W+dyCbPuhDOEC7CSfx
# DATA OHMZZeP8IS+KxGt+0dGQUz66LUozLOnFqKLDQ+xjLk1lflguX1mps3oFtgLU3LBL89P7ZrZRvOnRo9yKod61hR2C9Md7MB5NeO0T
# DATA +/IObt06OTmpnNQq0+ToVlCtVm+pDV7YQPTG9AFurHpVr1mnf3jZFzXekw2A9J0vetKRZd8Tfs4P8HlAQxDvmapVa/16Bxsf77zG
# DATA sie8W+h9v+n5nWEtOG7/IKgf+9Uh/bf9A7/5s9zDg2BQG9TkYUQxvyqa0ggZPXki2zSRp8k8p2A6Uvvb+MZsMxZV3O4Sv/C+uWx3
# DATA ndr8ZK7ai84H2Y4eswcg6vNa+NJswLOypFP16vWGV+vUvaBRHdWqgee3a+VateX59Vo+Y/rNfjeqruZqq+bV2rUf+63mKAj8cqfh
# DATA BT49Xm0f09/3EHSjGuSDigYDn/OYpwv3Of3fqTca1UaUXSyboq+tvBShtv3jeuCPq+XAr+OV5U6HI6Mi4vlSKy75hiCoekHdP/aD
# DATA 2sj3fa/R/nHQaf/s/Xqt49V8qj5Be+RXW+V668dBs51PXrvXicJwJchWg3KlM/SD6rjcrNI/x/hYp8u1envo+3S50aB/juljIebd
# DATA ZrdaH6yLeX1jTVXbF6miHuCE4kPlCT5QNfyQ5/cHqrEc6qntwXeajWa3hgvG+0SP8P8OjUGzeiU4+E7kR42odah8bAffaXSarVbj
# DATA UCyMg+90B712D0+w25l+7jdrQf9QlvcPPn3lXnQ0jbwfvUvThY/DIdmepbu8fSylrrCcRkmMZ3WXttPt6J4q2G1JJlPWpR+INekF
# DATA eadzWwwBc7sZjdT85vsRtek4LEnQhaW5w6IjDMZZqVWpH5+UWuII44DVTrldpvdb/Vs0U82HWHSU22aeKpjVB7QPPT9O5O6a5axK
# DATA MTn5Bow/vRg7iR5eYHkgWwsQD2DBLBKnVfVixo0HF21xI0beK1DdaMzmUltaSdp5xp3y7K3UMTYbrtNSebTa1n+Kpv7pK9i9R51E
# DATA 3JvzTvIJb4D0/hzCZd7tO2YLZOXzRZQs7/G+gGmyl+5b95qb7yZJuKwMkul4b/1zd0cjetR6Vu3l+8toCZFH/QxaeAXbASm2PLf0
# DATA XvU+feXAjuA4GuOUtwDO3g9nexyooZKzcPL9aFnyBuFohMq97z2EcAD9VwIQQX7eU3ZPIgH29buU1XtWpF6F1tn+oeEXM8eFXroY
# DATA jbzXvT2JRWUYpnjZPl1SVygouXJgReDAw9FP0TRgWf9D7xGOPPeGFCv1houEiMcf2anmw/mSbAWlfagfT+Vx/cOhyotc+tMN6S9J
# DATA vFFLJkfxYKkBWSZbsMVmTVoGOCS+GslwuYfJ874pighSuH++9+kr3xHP76evUNAQLYpGgMFWcLc6nUE34tthIcjh9GRjmGKMXjjM
# DATA yWK8F/f3s9R8sBh3o2SPw/wU8oL0a0XnZu7RvtpEuieycAhcdDHoTZ++gq+3qDnHk0N9zEXOuLySxX6RIPo/+ui9iuy4/CEfD6Hv
# DATA UIHz3oAW308Qzmcl7yECfoTCkEdDuyHJ02+PItbd+PSVkLMhrGD3H7RvkhG+6fiiNVGMcak3inv3qU1h6+nH8TiaLuZ7e/to44hU
# DATA Eh2TUZFFisIBYZ7sV5UVEhWsb+hSwGwCL7fzaTrBhua9wQQJR9ngARbUG0Mw5O1jivR7SrOFwkgX3XFMBVnyomMutjv0GH+sQH2G
# DATA /r4lG7P2VFFzQDQdp6nQj8EJiefLvX0Kf4IbHqmo/jmi9xM5cBEeR59RJCv04Nthb7inNn/yi0ZkNKehiNpx70IRwlfE5yefqTf+
# DATA mfSAccp/9/gGeqN+7ief6VKi/MfueCiA7kv4cn3Jmpl8f4VGldGiH6UqGlmHSL/S+8wmufldLaKPEra2viFq97jR7i2hC2qeyVd+
# DATA vPN1qpj3JDnUwchnnDd6dKijupc9vqZsuL7gfTo5V5FV+vMO2UEJkLvIqKap7d4xYgFK8W1v7e0H3k8qFf7cL627wxQUWcApksnx
# DATA 4O7VSoxEOpdF6N2yZ0y2mn3oi1lfbybPbeBX+f6G2va+fo/7oTwjYfGW9lRtZ8eZUDIojqMKt/BH8m++epsFr3wdnz7IKjjfkupi
# DATA o59MppiHNxehPExlaEJBISKQFRvg01fW7eSzo8W/S8T4o0SAi0GCz+qD/K57Yvm2roryyRu7jioTJFPjteyXbdE+UHH5FFKgY7I9
# DATA pLaZKGyqORvyU0dA1R79ley7yRFNBmH6eGzGe+a9dLFQy3Rr2VCvDs2BivU1C9Umqzeq7uj8gblqRmj+pnpyuYFGfZpbsTHGt+jv
# DATA xe5emua7oolqsp8zmZWQOeTXJRe9v/orijUqBPVf4z36M31vehIlb1Lm7ZkspoaQsoibfmXuabKSkHCu1zgxQfdVDz2rQSBT85WO
# DATA LthVg8UbIQJE1+1OMx+brCZyWva9v/gLb09H7fZtHRNEigMyVcDk2+3bKimov7hFlvXozX/GUZDmxh/3JS2vvioFpYwdrBzq7Ocv
# DATA mbmDb/tyRxas5Ad6x2o2IinFIylD3GACkd/21T2F4UPC4lrKMYxSHjio5HWJrmmM3I7QFq1KgeSYctzagHMP0YsQR1VNKZN1IPv5
# DATA GocblcWxt3/7DtuMn77yjjkUhmby6h7Mvk9fkaZH6f+efOc5IDf3+fQdbKvbC/ZfRYL/z+8qn9L/Jm/pWfJ0OmdXqxfOPZ9mLK9K
# DATA AHzYjAKgh9a/h4ynW/lbs3f5/K5//wfrQR2hHZ7rjaVxywwwO5DpDma7g9nnHcx2B7Jf6APZXm67sToH/Uwf1DaeM/45dwJwZB3f
# DATA vjdj1T2MbHEfWBN9eju7nbcV8zm5Z+s89/NyqvE84RbbUcrxF4/zndeopy02Q71IhmiYlYq2rHdZK3hyIRzxt/xB9eLilTTp3hSZ
# DATA K29aTno6GsqPfeeHK2tfbKaSPVA4+G89w184HZwBsztctAdU7tCDofKCPZTMl9hUbJ6fiW5AOgz5RKyuUZ7acEHTQj6OvOjSuObB
# DATA q+thDkJhfs7x4F1K8TSpeD+cRRM+5zvgs/v0kDrMz5XVo7CGqHVUJz3ZhsDAJ9xNbwargQKaKN2AHZV3vIKPW+sI8HlijjZZC2Rk
# DATA H+FcmpHh+Uscc0aFw+luJkN4Hy6Mu9eb4DKrH8k7YvppMYPZkFY82FL8Y8om1XQAJw+1mD4sNdVsyFyesgTAYJGQFbFYVUN4MQ/b
# DATA mhCc9east/Ost3wNc/o6Tl/nombbRgPxunR37mELmyUHgdfAtwnhPKPA8/Q03rYNl9jd59lydTlLjtc/2P7AoojakqOvcWGjExI7
# DATA ln0COpOVF3BvvP+a+ER1A5zwehQKSUIzz5nuKrvCXjHe/lFp8CYirYVNyecNUbg4Dnm/UUNtJolmvPuoIj37LY5jIarihTDVAd92
# DATA iKh+ysTTXDDRrFWaVxhN8YzQz9pLwxdeE0eripS+x0TKPPTalDv8LHIB3nzHPwiqr92aKquweE9D3dPYco9fVTfRh+yuWxKtLCnK
# DATA Vte5qVbB6MGsGcxtySMyG/gJNiSSMb2X9wSrdKrVUIxeumpml6TniY/5RTMap+eSA7ckCMyfVG7JOq0dSnZJ71AzV+5YBmeICZnV
# DATA AdjSVGw0SrNfUKog/GIMyvdpMKT+WYxG7bW22j/G2GjCLZ8NRTPQxonYkRXvbr/v8ZlYZRakevjMbEjvPayhKFVPTATMSLuA/Lo4
# DATA etkoFUOcehy8Ebsw6G2zxWjEPy6wDEuDepxo4/9HaSTKOyJiI7o/cTemLBapei0ipes8FmxTjgKZJTAs2JRGT4R5TZxiWkhJmkjn
# DATA p1Wu2F4fQUDf6uUwBnYj1svkTOMOXoqES+PFt5rtAdAZzs5wPs9wLhhIznJ2lvN2c/gZUKz8mN7GjSMVzbywr1pDZjYXNBsxuBid
# DATA N1ZEvB/NqUAnRyJtl5deFLbYdIBxa6okIDOlRNFDLBrJBf8stitKKagti68Na6w/p4WcdWOnGNfEZWZEKmHBYJ8S9BZDiS6LYU8H
# DATA A2z/gkwf9wWpN5ye0M8elZAMl5zXFU8ZF5C0pNgdY9xFPzMdcMfAeW7JV4rPipOTH/TmIXsz7yYYrkZmpDMpspP2Hjvlwh7ZOBDS
# DATA PKEeK0sZRt4yTxlkQzQjU8NRytvFYOkgiUdki6W6V+tT4Q2pN+NS4mTKKR8KYcKi4nAjkul0JHMnMWK0v2w6JqtxrtQFQ1gF9z2t
# DATA FLIlnW+FS+6JtycUZSiuSpSxTuM95X8cRBElqx8PWNqPZncw1CBwiD2M2IdA1WouWzCYo0y/oCniFzYBvY8Z5+MxpxABsmXFbFo4
# DATA Bqkq6oQYi667WEqlXs5Rn7FJdEsiP4rSNQkUsyJXhVcFVU1VJyuV/ZYnUIVHJRuhCfKok0TrjFgUaUnbkSDFhf0YZ+9koBM7VYlJ
# DATA Uu39CPovfcpEsgvZ9kPyYectyJjgJ+6Lx1W7lBl2hto9lneKPamn0lrqdBAnY14cWTe35UR9THkj83Gwfmc4RkpmklFbpxZkrOds
# DATA 8TsV/7XcT/nB1ZFMATU9D1Oxhbl38t7X4p7UuzLsgU1phfw2PmRqPPfZPMbUgAxfKulwMY/RbYQJ63SNlfIkq59KhwK+lLiNyULA
# DATA dTWl2Jjav5xMT6R+opVQE0EfCcFWneC3phz+HPsqkdvSFilBM7gSuGvksU3sEsuvgMZPpYwtDfHIQLoSni4kVNyUfWQjUYZJCqnI
# DATA cUAaOzLCFQXZXDfMU4TJsqgma+YTtqysZeeLzfwCWvuPHpUMQ2d+BMhvsrQJOv/f2S9Pf3/67em/nH6lGDlfnX5D///y7Dfe6T+D
# DATA aUM/fEH//mYVnfO/6IfHdNNj3M/wm2/Ofn36lUdffmsgOl9ToHKZvwK084uzX5e8s7+m5+gZ3AZ6zrf0pj8wxudv6Qdh6vzh9PHZ
# DATA r3Rk/kS3/F5APYDtOJbOczCbQaeM40vU4XTpzzwnmn0UTSmcJO5pE6zivf1gNpLxecQ9YiR9QzqMZ9RbjCxvhO4csYo4izKfQTYX
# DATA mo5Ganyil2qZ361QHSwnqvBUS3Fonfz8RvcgNw3WWVcy14fXyaqOuRUmXXa5+MBI9KbN3e/Jdx7Rr5iww+OaGtananMrBlMH2Nmx
# DATA 2K4esYO194itTxROKXMxsvGL3INDJo2inGE6pPGE85Hl9tM5ZqqF3coazYkgzKGUeL7C1zm/+m12aK5pWU8Ls3N+Mhxnx1kC12EJ
# DATA aODOJQ2Al8S5eWOD/7WM/TsN/Rcd+W9m4JfquZoPGYPn2Wtd1wHjsXKAUTz5V69J7yrIg143nqmVRFV4lGcJXqrAN5FkTarypuQp
# DATA CWwvGS7nwzGHIgdMOIN2RfCoIssWIqkjHjFeZoGVWqikz5Hbc+WflWNyg/B4ilFBsWZ0jPECgZvwcEoPaotBnas7zOwFIRbB9wMz
# DATA 4iSczG23WG86c4wdx9hxjJ3rZOzsOqrsNM3Z1Uq+YZP/Mhb/VRj8jrbjaDuOtuNoO46242g7jrbjaDuOtuNoO46242g7jrbjaDuO
# DATA tuNoO46242g7jrbjaDuOtuNoO46242g7jrbjaDuOtuNoO88SbSdohJel7bQGjUHvOaLtrK4978Tc4dxVuYddmR6/q9nMKaQ16oVc
# DATA rzfbeW5OFLUHCmyEw40UvR4HWmuyDEiPQw0kGJbK8OvNPMSnRhm+Bo3Uqnv1oOqBbuM3OiO/XfWCZoHa0/QbjXZ3lZRTr3l1v/Nj
# DATA v1Mf1tvHQdAY+y3fq/7Yr9aG9dZxzc9HoRf0693umkQ02tUsEX7QMYmo5QMIOkG/sUrsoYz16q1gqHLRoueYB1boOc1L0HO4xlr0
# DATA HKr8OXpOo94OL0PPafSjgZ/Rc5pB02/1DT2n1+4O+p2MntNsNvz29dNzVB0vczU240JNCDp6uM3dtM5RVeNxpNQ5Pim12ZLKrTE1
# DATA esPDnUk7xbcpB7ft2hITQ92FowVXg9uxQ1zF7aiJZtsYqyjjQ97JMQz705ODqgfvRtXTJZkD9HC7Xn2Fdrsb07wl6ye5XC/clFsr
# DATA k+G8AMM53LAfYHW0UpSkdZ5aWbfdErLqatTQphtKVjPqJn7nu1JVn7GZ4pMr7XNsxFzm2YWpEqMnL7BCHGXHUXYcZcdRdhxlx1F2
# DATA HGXHUXYcZcdRdhxlx1F2Xi7KTjwQ+w3rHqjxD+1vUnduqxFTDVzyW4nr4v7hIwvT81DyDZlxm4PBqSMTzKv0BPA7n77y6uo7VKU+
# DATA 1AOKesnqjdkt6oAG3cV27qGCBH2AY1zS8tmUHy35dI5+azFKFe+/qjPw1qE0PniGsqYKZaJQ1jfQD69vG/GvKCuMzWySyotTlfmD
# DATA eZZm6h0/feU96+SdSQZ1lyoFMtEtnPNxR9DdEfSdj6DnD4S5s+juLPrqqcGNepvPwhn1Qh3PtRZbnIY9fyxAi8qcZmopSvg27kdh
# DATA mkO38IloKFuCXMQjTUrdmZwT1koqvJWucFp21zPonATWZ8RYzuJ8ShKUXgUX6kz0+Losu4j4rTkMqnZZrerXK9sVVZA/KTV4JRyu
# DATA f8z0zM0V3m4L+c+IwzHRi1MrqzervBuDmKXR5XNe4926w3Sf9lMrCu2wKHG4Ex2a3MfirpsE3VWXymF9X33efLccr2eVO/60+U7u
# DATA c5XMbC/afJ/025x+/rRFVF4Ommo5d7FDbTV3DDFbtNxzNQH+c1vWNfsF3nru6vQ8QD7pPC/mWUFsk936phcQq5prXrLg3PiPf/gf
# DATA Jh3FiFv5P2OJUvQ5o3CW6a+qpUTek5YsIJEAG23KUgwTKMGzFjXUSmOqhQxlCmczqpOsr0sdM1ofTWInczn+Dz3WOfSPtA4ta1Xz
# DATA 4ocWmT2hyq0Oiyufl90ys5PPumlkB6uN4wyXVVJMzuijl3SBfcFcU+heCwRQVG29UBFlFfWiBfQ3/3tzAelKL8XzLoqBKnKqC+jj
# DATA kym10YQ6Nk+f8kuVCUJ90mICTyQNSbOK9y6N8jByxtNjEaSgNLDgAIQNjiLuVlFAsn9YlVOk1S1UaT15qZgU3Fi5mG7hosXyd/9r
# DATA c7GoLkZKReRAe9OEJiOm5UzURFgu8zSny5qurKssn7xZiIbVF9NBFHwH1IdPT1QR5e1IlmZnszg3DlqX4zmM6CcvJTtFN1ZQWb98
# DATA 4R7uN5tLSvfxUlSfhMnY491dWRd3gmsCx+kfQwubSuaICobXL9DXRTLcT/oipRGxeix0pqMJIDhSAmo20I2Y3BHPRZMDu2Ptn5k6
# DATA 8eTlkyXjxkrnSUag/+efdx+B3sQgGyUyJFg64GO2qyleyX1laXOTCkesXh564wWNP6MwwT65GeSTkdHej8V4VAMMmUhgGEizQYk/
# DATA eUnkovs8NJW/37Wp3JsO5l4X1T5E6WTdGsb4LmXRGFo20Izp0ciDyQErQof9n4bYn6NqfIrCStgej8fxCOcNkFNQqSBL/fNFLGo1
# DATA UEFkYRUpQK0IfQVNJZeMSxVQ3ggUj6ZtBJorkt13Pphq36PWFOLZh/IJThOhMmKAnnInrgtWCf88CTvo5RB3cXBu50q7hCvNec5e
# DATA Es/ZRXndz4S6Y27/5XZst8y5aSCdY6smWZRH7NTaSO5+RlUgnyPRtPO0oe19j9dB8V5tJVfO8l4rI7qJ6L2acnWbUccW5wsmQRXP
# DATA N5LY7Ewqie9I1CBPpsZxkTmZFLVPOYTHgHIbmb+soEveIhV8KWQBKRjsjJAkpEUt7DW1Rulzc53M9DQvpQX+ATxdkyNAAwUwLro9
# DATA RgrcUhbU4BulmXVg5ERhVmeioraSqMc+E7JY51JamPfA+vawERd6m8e5+iCb2SSzeLsqNFEnWYMX7UKdW8jhystkPNpBOPPRmY87
# DATA m492XXPrsG4d9gmtxo1G6vWsw74v3E9bKTojHj4dUsVNUMJ57w+qFx8bzC1zqp8yvLa6dWW9MFtIypbHNq0t2ssb9mrNpvsLjvbC
# DATA UsKmp3Lu35xPe9MTRTdl0c266bmi96zoFdy4cporBd5khZiiOvXjPtcHWWh6/TUtX6mKRd0LfrnsORWWuDpnqknnxUVwHDLX/D3b
# DATA ovI09546ddumEpeZfvUOFHHeVDBe5hrQ84sQx0LTnEmoM/T0qbJUpyP7LdFMjycy42QTPNIzKQORpPZjVqsWbCpQaPQMnntLdyTo
# DATA W+zh2VMCITwBMCa7euoTWOLS98i6Y19cy7yvnGIC4W4s0Kgnbk1XCy6bN653Gmd1LdtbCI6n7qOopAslfD4D/MWxki04IEshTcc5
# DATA NuD/UBC/b0+/oX//ePoYGL7HHr4xlu9bsP6+Of0KUL5VOuD/Pv0TE/9+p+5+fPq1x6DA357+4ez/Ov396Zdnv6Bn/6AC/VohBL8+
# DATA +yWu0W/fnn3h0RcQCQUECDIh4iDPAVjI3MA/ORjg82D15/ruQXRCtgNPomchpGsVBAC9+ngA+YguJLs0BoQ6PqzK3lVY3WmXmQeq
# DATA e+7qTkv32YsZvwZNiMMjI6Mn/pNovphtRQDehdSF11+k2OxC7dkBAHP2vu4lbpr/t1os10f/YwuLCSvZrbn6VuSZ34qW0SyOyNrQ
# DATA 97+tLnhQGQJCe5pcMQaQ1cMYCb2Y8/ivzmhRE3MkwF2L8OpRgNTXYBGc2vwkHqDTYRg8Q5yxXS6ZPoCGTsRnl8WUh8GKWkidW2+O
# DATA LQwLlv6XH1O1+UTvPdEVTVyqZIkz4wbTuPhosoIF3L1abrZ1Vhre04ID7p4YBwl0FsLVWQgaDXgpw+DlcALemFFwDTbBTibBhS2C
# DATA mzUIpIoWs8OYAc9Mq7oOJKCVarX8tSGKGi7G7ov7S+8oCfuLUEH/0mz1ATKG+TU2Rg3mFyWWsukTS/PH7HrCWhvLIqazqIeR35hi
# DATA O8EBzbjOytyU4FT20VEGDoAv4wpYng7KqJzcz1IdqnhQscXx2VAsB/jomICn4qDYakj+LKFLKa+lqtJW5pssEnJk+UaTfRXvgwgA
# DATA Obkgm/buLWCGJNPF0dBbTKiY5nKGnV+cOoygwwg6jOA1YgR3HoZ2miRd1KC+0TnCZaYIVzlDcFRBRxV0VEFHFXRUQUcVdFRBRxV0
# DATA VEFHFXRUQUcVdFRBRxV0VEFHFXRUQUcVdFRBRxV0VEFHFXRUQUcVdFRBRxV0VEFHFXxmqIJRK+oP/EtSBf12ENXD54gqWFyB3okp
# DATA mIfndeoWPK9VNfC8Vj5f+72o3h+soe81A5u+V8/oe83OxrzNCmbsV9te4Lc836977ZbXaZT9RuD5dZ/Ki64GLa/dLmD5Ws1Ou9te
# DATA h+XLRZn3Ya7Gl15oIQ/9lolvIw+YrEbNXmvN80EQZM/Xqhkysb3b8zV5pcqvRpDl127P1xtW/GtWfu/4/kbbQj7Wa62Lvt9v2uXt
# DATA Z/Gv7Rh/u75I2fLj9d0eb7bs5Nuwxx2zXx5RyW92Lvr+fO5Vd3j9RSCR0kg0JFL6MgsS2WuF/Zafh0SaRwwkMqjWuo1ODhIZdOut
# DATA ZiODRPaq/Wp/YCCR9V6z3a5nkMiB32+2B9cOiZygPy+n95fZOoccoTyOrmDdIbBcHdrmYvvBvFZbhDnTR15GsxlM69fsYVEZbgdT
# DATA gXZR3r63QrHv1FbObsTKXET1oofiIkoJ6ntUljzcNdcqTYtq6NnZom7z9K6WfN7oWSv2yeccrQWg45YdCmo/gqSjnNIP4+gAopeb
# DATA KY0mH0qF5G4x/YqFXNpaXuxMMUUm9uBKNRHzKdglpzgER4F0FEhHgXQUSEeBdBRIR4F0FEhHgXQUSEeBdBTIl4wCuQpxHIdHt2Hq
# DATA Ua+OM2aU5FvyVZ9kQSYo5OL7tqIAWtWr9DTVhXewIXLP33/101f+/R8qTDy8u1ZngJ/Zk/DDmRw2wBspmH0TToBw/s+XEs6baPF8
# DATA fGkcThaDkHX65VSXnEek5jyTo284VBUKciF6QDfy4U8yB1Ia2nKExNwZHXf63p2+P+f0/ZojXO4svjuL/yRn8TfqcV7rGX1RRJzy
# DATA QeTsuLcMK68bfc6nLx9zE1qdMtpBRtVEYcAHZJXVuTce7ytKom6hE3aAZIJ+OgjTrZkLRtGy1cgrSY7jiax7VZXqJK8CKb1J7Lfh
# DATA XzfzFM2gbFeVi8bbCsRE3b5mYh801kU+sKLezkW8WmlsjroZ7+2o64uqHu31o6Mkoqn6OSmwwjIpsK+ZFDTXZn/Nzn0/2JL5GxU6
# DATA dStBjZYO4nlV57RGXOYh0p2JtGZ9xD1n9mHeNF/fZOhVMY6sd5dZI7dvYJF9kc+X4o7SuXQl8qTgGU2VyMLgm7tLQTnm+iWtO8D6
# DATA FTo06kfICFQGIuZ7MzEb+jHmfvwYNIRZUuMkXMrAI8XJY3+qhTWOFiGNOPMoYmlwJWzxOXVwZH7haL0SBVkTox0EPF+8A+uFUdFZ
# DATA 1s6yPseyLhhNzqp2VnXOqt7MVnqWlK/yrSA0+WXEr34E/p5RO8IqdqZ1xHoycImXjH6ToIujcZzOWILG+9jQVdh4Z92cCJ65k4jJ
# DATA rCVP79nAqBTNsIyf0COoP0WLOk9wXBG7MvfR0P9OrKSPhtMk/tnUSN4oBf/QS8MB+DpRQkYRSzCZUkln00whnSWKWDRKzSKiMF3y
# DATA yDucjiOI8vBsguy+knAyRIoH99JoTQNrDBOCO6uUcgurCEoNHFsVNkwZcrZNP9Jxfw/CPPkOEFsnlGoPeJBZh2hsosUkZMOG6lXF
# DATA eyOeTFGH6BmN2dWGwCR6MGdDkpdUkEGqH52mcFupHlaZQFIFxvwyCxS6zphYm7a/tMEIo+mRTuFHONEs5SbVKjdni7EgC/WPOBMr
# DATA MtwFkfAaLZVaPvf46X2padm4oTdFivxryvqvA0i1cyK0IilDTxkX5vFZMOC2kb3zdFuiPhQ5L2kV0VJJZmGkno25C5M0iiqYyM92
# DATA s/JgB2BmnIZzIxiWjUeUF1RhKY0y4VR6SpRl2OU6wv4Srso4QpPYFXqZwjfOsXlAAczJOIz7oMFWvLem3CQx/BllMojAKYNxgM4v
# DATA sWKzQkBiy+pc3VcTl26oCnthKeib9RTDJDVXZJBYygUtsq8mZ/nn+cf81EsvTuWmVVWeAqn+LOvLmFggNTeD2iuZ/Sd6n2/IE6Nw
# DATA qdDheVMlpZ7wat8Z8BDKuJ5+PJb+52rfgG2Kdz7QYwfSNIsmvXh0tW/hPdxv6xakl9DsHvRq39cQgMUgMnuGqOGxLTmh1pZ/163F
# DATA 6NoYtC/e/MqRaN3UanfJYDeReuEnUhdFzz5bEsJmT+91MEyLmX3lBNM1Ssfn80tHOYKCaACzGzKvK7wFr/ts6Sg/jxKiO+IWvNzG
# DATA cm2EZ3Krki9mslFZmRxn096SdwSF5mxOg1mYF2ICjK1WZh7aoymwrR8rqq2YNKXzwqw08yYUPAna/hYB3VytJevlODpfSBp1chzO
# DATA NMhhpzJYU6IfJhF71HNq2GmUpppV+BKZbhnhqhvej5Ic3uqfTr8Cdersi9NvFIPq94y5+vLsvzGu6t+8s78BZur0t6twq38ErYqB
# DATA VOBYfXH2d97p785+ffqn06/OfkWBPi55p/9Kt/yRvv8C373Tb01ooGZtBl79Alwr+q9jWj0PJFuqw3gezgaqYCyBHTLuWYYIsrZi
# DATA Hgn6cE1Arlx1TpiTiUtjwk4L7pcGCszTl0tT9HGyv1YYedRzpOzp2oqwegMbaNFOInQWDmBlG6DSCdw0vapYItfHroIkdL/w3rXI
# DATA Kq5i5sa3uMJdD6yKRr2Z2vSLWopNwtN+uOR9hFQ/7kcOWHVeuV05p+oNNAMugVmU4KwoK9bjON6AAdty+tIj2x1aJmoVxNqCp9f7
# DATA IZZ/lET9OII3GowC6lOjBN6ubDlF9YvxhMyhheSwN16k0p+JGbYUqncvnkUrFKtdaupme6bQ9J4WvWqXRDhulbMCLm0FaEzVJQb/
# DATA l8LzdEMD/5WP+zsN+7uO+jc16EtlzKfeDPJPq7FcB30qn0RvGI1msE7I8ACC2UQuS3AyXM6HY6zIStIPZKiF0DtOuMz5A9DSyBZZ
# DATA HaUOEzSjd8nAD49pnEx1diQibcZbD7AmmyxYS5HiP44NF2g7e0rtjoCHKcISdcRnumQg5thvGMzFxWEZBIwn4rEgFROijPbfz5kX
# DATA vA9Qb6JQKCB+CQsoADVF/2BPBew8vUa+mE8hD9VjUpcDTDnAlANMXR9g6rxxZKe5zO6m7g1a7Zcx2q/GZnckKUeSciQpR5JyJClH
# DATA knIkKUeSciQpR5JyJClHknIkKUeSciQpR5JyJClHknIkKUeSciQpR5JyJClHknIkKUeSciQpR5J6ZkhSzVq9GbQuSZIaDAaNfu85
# DATA IknlV5534kjZmRI0vVqr/Xm5Xvbbbc9v1MtBNaC/vufTP/WOR1/zOdSL2t1aY5UH1Wl5AahPNc+vtsdlP6B/6uprAQRFmVztddeB
# DATA oPyOBEzpj2ng1uijmoVeqjWaVtErDpJAifLgqqgeRo1oJaL1lu8FbUp2w/NrwbjWLvv1hvq2Es+o2x2sjWdttX5VG1690Rg2q/77
# DATA fj3w6m1/2NB6cRYDq1EPonVBrtbYZp1iWvN/3KmPq17QKNM/fnsc0GuoWNr4XA7a9GX1h8JL2+1mLehteelFUEfSQjTqSBqbhTrq
# DATA Vlt+0M+jjgb8Pxt1RF/DQTWHOhr4/UHXz1BHrS5lVWhQR/2w1+g0MtRRu96o+o1rRx3xDpMymx42S0hFNj/79DESevJfaub2ZMBm
# DATA GsnMYBvkh0eu7M070IdyTrimccLJ0tsqoMgKe9UhzyOsbJujh6L7u8KJtKURFAPwLjBeb3ls++C9EUJklaDtC/TEhN6cnkLhtlCq
# DATA LVW0+fzZnBxHEnIkIUcSciQhRxJyJCFHEnIkIUcSciQhRxJyJKGXniQ0UBwhPnpFCS6d3B58Ty4Nl31ZPQTsh4ybUmp+SkO2KPnq
# DATA 0lxdRtQjq8uaPvQOwmWC0OBVyqEj5gN9QjGUiyd5EJH6/R4Fzz+na39+dwJRJBgL9D6+b7n2vo+n83Ak5/v4rvfD+bDCfoO9wasn
# DATA r6avLtXNNmcoO8nijkq7o9L5o9LWuSZ3YNodmN4s5fcMHKTGmdRBVs3DpRfi95y8+ZyVT6Q+owSMRDjqTQk/QzZvNJqebD/rO44f
# DATA 8PHjWTKdDvT5Y+iMm4ZK4y+2oiySKH0CbXMaEZMlkjKnLEH69HHLu166mKFTjfqqRcepIR+RZaPARgkNeKidkNMbxXMs4kxp8pCy
# DATA EraATHrJYtw9hDZMPOHz2Kk5VD2As/eYz+9+AhduTsEkYU13UdBOe9MpP9FbzCCzLeeatylovwkbIlnKPjqPh6gsaQOIrEMFEEFy
# DATA qU6iqJ/q7kzSm84TMZepHIfTUZ/PuiLmlFiaA7McOEplgN+OKMqjJQuFm2wzZSfKOiyTjlPpWhWd04CJ3Gg6R9LpUnd6MvLCUTrl
# DATA g8FbJcLfoerNTUeObdNbo8QqPBZs7rK1ydmlb45TfYr+BHUR3TOL+4xwvhf9eMVjRfWsJ+9hQ0oEefR4xCdzcTY+rXhvsloz111P
# DATA A2pQHSjyCBWpDfvYCMRhmWOIStU/nJ8n6s45x3E+oYHE6ApiOyrOv3s4SoOXUdMJx/w6Gui4dJQkfG8xl8LFtpqZOg0sOvHmvDeu
# DATA jGJF4UK1+Blk6hmOkxpF8/sSnvhXOEQyDUd2lsTmPHeYjC+na/6GCFEj66jxX1jYHI3wqpXNP0Lmo/AGcE5L73QNguYZ21IEj1AU
# DATA bIh6mR7BNWiaG2VGNmomqu2hm8WYdw0S53e52ze2klKTuDkl8BfnIHcWiJtRuBlFfkZRrFJuWuGmFTtPHzZOP65vWnEPWZHhcCQ6
# DATA ekrxzGsD3gSiVBxpdJk9X97e0XlYTP2A6bDMhYzOUb0MkLS6GeuZufbolh/oL97ed8+LrP2giXDuYkbxbK+Lc71hRbmzK0GV/Y1M
# DATA KBnNd4iluj1DvKrvOZNqJWp2ZtbyhNQtUROnJ/2c80ruEEn9oImluZDZtZXWeRENtkV0IwhV5q8YrayW9vzSUKWpxWle7Mholr5D
# DATA fQu1Du/IzMVLXrP9Xc/UW29MJnXq1erqnhP4p2mWTxPp6ChBR8lPaWQWpt/CzeIbuTvir0qHTWamBnIas1pt3DNdHd4YPZA1Ez1l
# DATA wDIYJvUIqyBlxvJcVl+mBWxTYZXJ07IKgUl/Ni2R2KnTB5FWQduBcvri2N6OvuNs7+3efGdov5CG9kUpO09ZCJV3AGcbZFcNUBtC
# DATA w6KDofZgG71QScJmCs1TlU99LmQF+b9XzDQqCL1eNdFoRSp3Lc9oB/Faax91JmGLbxGEK6fhoGQIOmxlLdKhMrAK9RQ7xaVk1W7x
# DATA 14a1O+8kMdZtsEuRvYh0CYz6+AFsGPb+y3kuph3GeXOHJpCYBUbrll2UqqYImYo+qTrIwFu4lMmTN2BoWmp5VI3VYqJrx/se1qwQ
# DATA c7LvCjEX2V2zqEKx4/UL0yZEY1QvyygGKY6TYXu2tVrE8qm89ISziFsijGa/Y2z5WNtkyvRfju89rASpBTo9fY7y4qhhfmGPl0xG
# DATA ZtWP4qjgk1iBwCLY5ojSy9bl60uj3WmRg8hw64HDY7GD/v70q9M/nH579vPTx4D+nP7+7NcM9QE96OfM8PmCfgNd6Der8KCVh0+/
# DATA Ofs1cEM/P/3T2RenX57+jn78FTOIvi559Omr06/L9MRjBO3xPd/SPfQOQQtthAlR6HjLl/QGutEBhZ59i/pH0C/jdWLuTRQtbFmS
# DATA BUFcko5W7U5NoiPwl7Wcsyz8q/pqBveERZtzlGnqjbcyhN4chqJqYEmGO46QZV2rLuGmSULryuX6aEK8IWA4nZkbP1EX1jOFBnHW
# DATA Tb8Tz40n+IppQgI1ZntBfEUW0edl5wjtUmJXThO66wl4HSDw8nzRjUzJiwc/xh7asSc7wSve+1OqARMDQqRCPIbeOyQ9sEbAGh4w
# DATA y0K12SXE55Fs+kjgPhwzj1GcdWx8CawRIrFFeND2KrnZiFnTzp4WOmh7Ehw0yI30FxnpNSfokgP8y+E6u6nB/VrG9p2G9ouN7Nc/
# DATA sEu1XM2BbKPrzbWW6wAFZSmDiBYFkK7GeQ6PGzZr6s1/Or4Lk3Y+5MQ4EV2AIMDE/DvzTbAExrQVtSWU3zIOJ5S61KRbUmuCF8zQ
# DATA eEZd2GS+EzYI9tUcB/mRDxTSIKHeLhv0Y1nu1wtbCIbF5BhiZAhASSRZZZDISwEql6yRfgrMz3Qg6GK8iCqid2+OZMfs8YgHHrWq
# DATA +0JDOaGOAnsG0QZ5g0GCvNMOUUcPcvQgRw+6RnrQbmPKjlDz823eGzbeL2O7P6np7thBjh3k2EGOHeTYQY4d5NhBjh3k2EGOHeTY
# DATA QY4d5NhBjh3k2EGOHeTYQY4d5NhBjh3k2EGOHeTYQY4d5NhBjh3k2EGOHfTMsIOi6qA6CC7JDvLbtV6j+hyxg1bXnXfiBx2ZJPMu
# DATA wjxrpt+I+oPqJtbMndd6cQL7X8A+gSREgX1aLNLA8ga+rwhDudub1fo5t1ucHwrbo3s8+q3sd+hvlf7tNH5A10d+p0rXml7g1+la
# DATA s9zqlIN6MKx33g8ALGq1h6362K81yvXGsLkuJvVgU8QVwOjWUa4C1QMfkaE3jMu+Vz0WRM+WbIwG3U5zPSKpulI9Kc6NoDps1qvv
# DATA I9X1TuO4Xh3Xq/VyvUqfigiiTtjqNtcFHVycBiR1XtOApPlYNCBKRq9Vy9OA/FatXe/YNKCgWm83+jkaUNBu1JphRgPqDvr1ft/Q
# DATA gBq1VrcdZTSgwaA3aPeumwakjJL1jg+d1oKtpUYibFwrb7dCPLoZw052bxH8YyZK6yZF2o2GuW6pXqkz/ydg/s/qelQzHylt3Fjd
# DATA tNgunBDK8TApH2FqDJ5FtR8dlay1d/uzF3RmD0rfqVUbrWaX3X77pc0hdS4YlI5yOot6F6USaZsX3sMVk8pakdu8OK6WwsUnXE7p
# DATA h3F00A+T+5vZQ1kOl+yob7Y5Cmav1CG2nRxJyJGEHEnIkYQcSciRhBxJyJGEHEnIkYQcSciRhF5akpAi/XxsHevKznPnz3EVMTzC
# DATA DZJT3pRHmi6EHQFoRqDz9MYVhvm8OR2zAPrKIW8+3oalJFGrCnFQZTpRx9e0IG3+oJi0UZnI6ZMW7oyzO+OcO2rjjjq7o86XPOq8
# DATA UXzweo5AvxOz1gWfpWUXZPH0rD4K/azJbdyEHrcaXFB1qL4qyXCkcq83Pk+i2TxrOqzsihFpbq/V5m7YIs2+X83LNDe2SF3z4AdJ
# DATA F9V78YXXxJY1KspyTyZwrR96bcqdqS0h3eTlno+o71N4Ia4nr92aKpHANU80ObtobPFuefMkus9akec+1uAX2WbAGAYNyyfnn70l
# DATA qdlBqPptXT9RZT1U2edXpfr9KEwXEI3GwdpemGQC1ffmIslHPcl0Opcb5FgzZH3CI4g9wx91QmNWxfsRD26j6JgqDTpAdKpjFTY3
# DATA YwWnmSZGeCiZkjlZ8T7iBQAxjeQB1ltUwn40nCxR0FQQ8TwnXw2YVu7Yvpwj9ZIFznjjyHWIA/bQcDTjOfQDyWKjOsuFn9LsbJHO
# DATA ItE/ZMXscLIYYCBOMJeSAMFF6seDAa4suqynHmOcpsAYu7PO1lMiBJSE+c4C1y/KOV8nb+3MV8t8dfbqS2GvXlTb+ilL9vC6drYA
# DATA u13b+i6NRmw0sgHJdmyaSVEwRyHdonF902I/z4XexXXIWq/W6yuXtl6r6XRZeets0V+bY2JRKNsnAlmU61wmas3mz5JMGgFq8lIQ
# DATA va7ivSG6QTRLErGaKJzARPkEIkIi95JicGPMqBAcubrBjCKrK9bCz2TDTcnmIaPuPr1BE0MuVnF+qIVYjKqTcYe/XIonuZxxxpAz
# DATA hgp9qvPmOW9evu/caEU9ZUFD5gEDXDwdjURnvwjsVu0kTDMJv4r3jnC62UpaJ8+X0/KbJdNe1AeNW6Topsnni0h8OU/C574bG6iz
# DATA ofHOaQTVTMBxPBfUtIykHmu5cAwW3MiPwsURjZof0TCsaYElDkDMElnuUXgHdBjhYACnGLtKMpenGaffnWC8nwu/dqFoEdG4G/Uh
# DATA gtaPugmNyEJF5iGURQCxQ2krylpG/0yeUXDAIVUF+EFZU1CZBqm2LqAcB39NIs5SJT5NNkB/FHXDpOK9B/sJ0aRKSpkbKhBYP0QH
# DATA AyRCdyTCa0MWxlsnZMgfU0u1UFyyKajXn1PBxwPovI0jrP3Fva0w8iGrWnPlmczhwWEvsknyJ4ByTAcD74iGLJ1E2SfpjRaUqb0Q
# DATA io1cj4FXD0/CpTimdDxVGabarcPZx+MABaNiTvmSigI3/Euswn2oZA0hhZnwyQJVcU11zoE15qg/zBvxuhSBaKPXWaWaRxoZWyAT
# DATA znzwTKgaglOmZZEZM6XExyCTsPxTPKKfS9oPxQnIYDu9MEmWrNx4l/IsZL+dCkgI8wKP0xyf45Al+bJM+iCKOVXiJ1bql3DJHU2n
# DATA fcvdLm+dUkOj0XAgbS1fhJeDfaMtL1n1kfqY1y8M+0bcrhr2LXZ5LA1c6RfGE4Djo/41QL/fAPNeyYWqrSPXwPj+pKBCei1vYrj3
# DATA e2ga0sfQuCbbclIh5lzt2/gU0CeGkogVolkYJ959eIvD1dRdJ1H8xZjqWHCZaZj0j+Bbt/Ey/1NhZL5lqAvoMF95p49P//nsi7Nf
# DATA r/Jk/onu+/3pbwX5wncx+QVUmG9P/0gfv2SWzOOSZ/gyj0//cPolcDWP8VNZP/XYo69f6qDoNnrhL85+qeAyFI+zv/GYMfNbsGlA
# DATA oXFQmecA0zjRzK4VX9wsmgIBrUbuuQhMv6nna+L3OOJt2xjkFDSMtXtZXjgjd5mBj6Knh8LFpL+VMnOXb8ne7Bgzudmc6RlumjKz
# DATA Wi7Xx5jhBJq7vg8hccrr0aB4Xx/azwbohf2+8yRcXiVahtpASjZ2IgLmNNOANcYzMRSEg8tsL6orp8qYTqgfkxnPJ/bE1CHzFU9B
# DATA 5D5+4HG98D7i7QHitj3C/sh1m8qFfQiNdq30jTKbRHPWNMfeDxrD0xWGzLaat9lOWWlDT4sfsy36jh7jhvQnGtI1TuZSI/nL4ZO9
# DATA uVH8GgbxncbwHYfw6x7BpS4Wk51tm3yKLeY6kDLFhGZkGaM5kcWccjMKFWIG7jeWG4Cna0JFmspqLZJh+BkyrAI9cRwnjItBYWms
# DATA DKU8THERR8YNURiroTKwXgAis4S1xb5dCfFItplhmkAfuyPxuB0lEZ8HkGzXW92Ub51Gf0gh8PdzeSSHGP85SxLLZshjRqLEwWIc
# DATA LMbBYq4RFnPOmLEbEv5cy/ZGzfNLcaqfyDh3fBjHh3F8GMeHcXwYx4dxfBjHh3F8GMeHcXwYx4dxfBjHh3F8GMeHcXwYx4dxfBjH
# DATA h3F8GMeHcXwYx4dxfBjHh3F8GMeHeWb4MM1WvVuvXpIPMxgMgv7gOeLDFNecd6LD2NlSq3p+ozWstWrHQaf+A/qez5Fuq9Wq91ez
# DATA sxF4frtKGdo6DurNH9D3/HNUN9tdxWXhspSykoJbCoclyOlK1Dv5Mq7XCxHpRp1WMcAgqF02wH61E7SaKwG2g6uNYa3uX20M61J1
# DATA ri6GdqFQWV5BHlqFcsEAN5SyVShXEkO7UK4khnahXEkM7UKpSeBX11IuGOD5LeVKYmgXypXE0C6UK4lhrlAa9attKRcM8PyWciUx
# DATA zBXKVcQwVyhXEcNGYLXlTr6U/VohRHUhUblfHPybUa2A4mp26mF9LSxtHXSs0ahZ0DEJPzFIMMtI0aGu8NOCxpMF0Gh3rAAanYsH
# DATA kEtCp/mESdgtgIvwzMRG0zwzMfcsnllYb9ZrUZ5nNuD/2Twz+tqJBjmeWdTuh91+xjNrdZvNRtPwzPrNnh+2M55Zu1cPg2vnmSmv
# DATA h9rQYGZC4ownW5IdFJb3Qi9Sm/lZm1cq1yz650Mucsy+H5ERG4cliUlhL8qa4GxHJC/y5ENX677nR8NMX9bvktO30+T4KNptqaix
# DATA y+K0FWpx1dn2meg6knc7BzKRX1k99GvWIrG61w/yXhhdXXmP5TDsT094IQYrblVP1zkrbzvssOBZsZnNbdhPpyexKrermxlodp6e
# DATA 49GwcqtQJ3myHDgQmgOhORCaA6E5EJoDoTkQmgOhORCaA6E5EJoDob3cILSHqnbHVHC3FcoMnynRJU6Suoije8gIuV1UN29Tx0Z1
# DATA Zg9VK75dPYxf4ycO41df3X+Ii3zbYTzYO4knZF2RHbaczaevw4j/CFCM8Y85nP2HugXNbjNojUEge/WgU+80W0GneYujtP89/qOi
# DATA 0L0NG/BHNHuvBdLx+vuH/elDeUfxFXvd/cNHLJu51/1J9bM7t+ld+4ci+YYL3+WgX/UPH0VkrCstOCsuwn/jAPdUPPbpbqU+OlvQ
# DATA qKe6vUcSPVSO2+rnn07jyR73VpSD4MOhMbyqfpQF2r29sNSl4ghf7ZbIeswseZXaUXx7ozU7ilEwo9iukLeleVC50ZskbTRzxGvZ
# DATA xpcZAQ6Qo93PsJVg0t8bxfuHkkf533lVmibuqiu+41f38zdgCFbxeRP3VuT0NFW2RxpZZ45+OmUVp6yyqqxiDgM7dRWnrnJBdZWN
# DATA otjXoLryEeS4tALIaMp6H6zZZYRXnq6Q103Q6dgUoKviCfKmA07MOVg69VDWI6nvOTXZFSKdbwHpmjaOzt8Co2PzBVUfHzD/QFEU
# DATA YHTqngxGpx9aYcQ1JagHYiJtZsnxmPQ2vOvn3emLGjBZoOfdyAq7H59EI+pEz7k3qKp7J2QCF+7dHV3H1RutnEv0uaXW/aVmNMh4
# DATA lJL1EPWN1J6R1yEjy8jiiPlelNphktxusj0sYuOl00UClu9AcCrQ3xarERoOGZ9OvBZkJE6UjA8lcempQ/dGLIbeuaIWM6zdsfV/
# DATA KE01KpiRLhS2yOzctDbqqhIY7USbexEUQ7KxxBmdzuhcNToz68JZnc7qTM+1J5+a1t89Rg1xJNnFDeQoqr8xOg2QbBz3kqklgbdg
# DATA C1Xp34XUuiY90C1Wte/MoJi1KDUYakgJS8n1puNxlPRiPQay5ZpEWGnBxoWdtf84ZbM798Rb1V3CZxZhlwmGUQNQEvYvDabYS7FG
# DATA f0udd1s1UZV7FjWRPynjVNkc+sfMADJX+OAz0GkRh6PiJ8sNIjioI7/W9jQ+X3CC1Oe85WndYTpK+6kVww5OU7QFsKbkvnibHaiN
# DATA 87fYgNt0V28K4gY1l2O++c3s6+ZnuBLh7g/xYYt1KQOztvDEhWqbJBgktph3uRLGng9p0OpoZ4Z0oE7JsDvYYy2rOyov7bwo4IB4
# DATA N4xp5+IM5tqULPj24D+++L+bJhXFaKucVaaYkqqkCpLMl2KMkX3HIxOYPNqS5EGIpn1l2F19ni96d/t9SOPR08IC6qGxUe3niSLz
# DATA k8FewYNs/snoyEQUTUyGbUpvqXhvhJOMCjjpy6RUfnoHRBi8pFalQdZQgvSxk0vla6H2XCJ765uzN1cXJZdhL4sNTwmZhyOdz3eZ
# DATA J0ODxKwkuaYn1pxrITYBzONxZEPZZqMFz55pfrkQi54JSMqj792Nx8irAVlr6RCwKja9cckP8HU2TdlEr3hvA76I1/TjtLdIUUAc
# DATA kixKXkUum/Z20fzdnLeq5epcRY9PXe8cH3SevoW9PaFX+/d/qIGV1Kc8weLBBDzzE+CDqG4tKO+oLGSKn3o+FWgHTgtZf+lFNAep
# DATA eB9Sl01T77tSsaX6ggDFnCQ+r+jBvXHovWHfgTOE4i7hmbTa5FXxfkBfI67IVP5XVpEvncXbe4hcNn9CAy1NMiiIROexMWcH1PDL
# DATA oueUscCgHUj1C5VpJnkoKz6p9AVyNyop/DShQo9jQigPfgDtUpwMTFm3NDSBhBMNpSrJy+g3LKFI3DjTj2KRPAWP7DieUgtRD4fS
# DATA 8zwbnUfzQp3Hf1nEvPKpB29dCJLBVH9pjEPF5grINpA2jGQ6hGz30lE8o/zkxsF9C0BnPL3psr6p9ghCQRWjuiixctfkHUVzKTrO
# DATA QiwkptNxhAtHi4g7DjwdT2SiQv3S/Eq6j+sf/N7kcQlMpNhUbdMtiltjfjKVDlmyFr1xKghNEUqO4oRGtxOEousxy9jGRuGXputo
# DATA +olq+WQLsqoz3kldE04rUm99rCZ3FDaeGE+xkMtzB/QUjJ2Q7gU2azFz8+aKLBvb5oq5Ipl1hxqYWuDVQsIyfoupaJmv1NyG3PCk
# DATA UCrnsZ5eBJdLNttyLhfncllDUHBelhffy7LRgfJMERVyRwVWR8qRzVrwRvEcR5xZCYWRmKBYqtGEXTDZg3yehDP2aSMYnmWt8vP4
# DATA SdbBD1mV5KMvd16jjrTY3vTR99zxurac5bPO5cuFcCTdYREnsXIkXdpvb4raIW9bTno6KkrlMfO72WL2XB5rwBzWc/yF06NWYobB
# DATA nXtsk5sqAghyOFmaVasfTE+AQ16quvO6xxcW8E6RVfW69ybdH1FnCmMIRkhmCb+OSVg85go3SU9k9jDHRjuPl45Zfz9WRFfNpgKM
# DATA NiTbDHxcaJeR4dWdPohWeFH52vJOzMBMdkBSdix6c0qkFPvLsORkcy6nzOO2KZf/yFjKfwFy8uw3HoiUp787/fr0y1XCZeHOP2XA
# DATA S9xf8s5+Ttce03+/Pf3aO/vV2S9Ov8ITuPcxbv+DIDDp9m9Pf3f23wGv9OjDF3TbH+VWx7F8Dkw2L2W/f6IOIJq+HonmyTn3BBVP
# DATA dst76UImrLIhn7m18iA3YIwZPJiwR2Ai06gBJqzc4OAnw9LCkDfPb6FYviEyYILKcAjLvAknjf6mAZaFIrk+eiXsgGOru1cVjyno
# DATA 8lPxCVUFzRMfqSqJKjiBR+xKgZa8W2IYpuyvAfpHOcqVBeOglruW4JXjLe/CLj0SW8Wwo0vcbfbhYNOAINNniaH9VjwYxD1syMe2
# DATA ZdlxE2kGuL51ElEY9HMi7v4VouVOdXCzWZJvXU+La7lTIhzg0o31TzDWa7zlxYf4l8RDc0PD+1WP7jsN7hce229saJdqmcuGDHP5
# DATA 1NrNdUAuc2nElDzMJwzbSiUBCHY8m8tQOEvQ9YBTNwy7MS/8zVNdavTE0REWWO5TNUhlHk/1WC1zY7otI7MZgUcxVUgsfwnhL4Xi
# DATA X7Ir4hLZaJiAmDZQ/EfU1eMMG9ZAFNpRx563va5gJVVNKueMBVkQ4liyRApCQR4iA7DymZZnUVJmq45KYDHmXvbQMhNwI6JcJoNt
# DATA o9ngGJiOgekYmNfCwNx5gNlpJnMBe/jmTPvLWPZXZNg7OKaDYzo4poNjOjimg2M6OKaDYzo4poNjOjimg2M6OKaDYzo4poNjOjim
# DATA g2M6OKaDYzo4poNjOjimg2M6OKaDYzo4poNjPjNwzKBZi5i5dUk4ZifqPEdwzNzK805kTAv15jcyymItTxVrFTK8Jr9LjueRZfV2
# DATA s9pak+HAbjaDYb0+Ltfrnt8eCurMAo8VaWQZeKy2An2rWnEtINVW4lptboprt9tsN8KVuAYBxbXdvKq4dqy4ttpb46pgdmvjWu+2
# DATA +dd8XGt+1Quo/l5NXGvtK6kDrV67Gforca1Xr7IO1FtXUgf6rbDfXK2v9c5V1oFG80rqQKvZ7ra6K3FttJ+8DljBUWj1ZmvYrFWP
# DATA /eYP2gU8LnWovcblIHbUl2qInXTLFsSu3qRuo70DxK4/aOQhdvWo3q9mELtGq9loNQzErtfuRd1eBrGrdRrtVnDtEDvsoSrL6oYe
# DATA XesWv86i1bXZ5szuvxiXruh0rWVLrU1xunLIfE5lN19qc5svVc8Js0BXV2WUr1lPMzBRUFOuTmOFDgefGhac5D81/t1w4eIJ1Smv
# DATA LWQ4qQz1PJ1O1Zp1lL3LEeNkxUAt4q4tAuPaK/oLNsLmrBLYYpuu1hjHl3N8OceXc3w5x5dzfDnHl3N8OceXc3w5x5dzfDnHlzN8
# DATA OVZvVCg59nlSor8nX/nwHn29pX8V0Bwbm5++8rY6/tc3JyFxWI9JZsxk60XxaI9DZ7Ka6GemlU/pf5O7c9wmwaofFIBNfWM4jA63
# DATA TxNuj0/wrAn8VjEUDsZ6NOURweDOnA6iO2i/+aC9O2D/Ah+wv6j64TNz8D5zbG1XQ2SRNz7NOqERiiwLCCwP6fs2LcSne07/OTux
# DATA ep76TuaovA5txIIKwRULIxZ1HM5RRbyrAD0shkC5Sm0o5cCMtNCHC3hjeAeDd7QAFKwbMRsstFS/oXtAk3WM0947dHUKkXutfigy
# DATA UYxoUOoKVG+nWsBZTpRzVVfiDch+PlOOc+hdqRB4GnUuejCTaYVSmS6qHm5VUio0OXivbfgFq27fm9JIN1Sn1WXzqxbf/iCE3KKR
# DATA 6U+ikzDBgXolKHoSjuRofqgqqDdCQpiTwA70OExEmEIinz8PPQ9ZJPWHizmSZA5BFzXKV+Ooc9lQGyZSEkyx4Q4CmzA8fOlHoZFS
# DATA D1NWaVDCWiHjafi0ejzfEr13Qb25QOTQi5iIWUIauiJBADOlwg8TBTCYjlLFYzQ0HQ4mue+doBfi+OK0/ZZIfiivWZOJL9GJdTsU
# DATA ZyM7G7loIxdqlZOlcrJUl7GON1rj1yZX9f2Y2wAbCaESetIKNpRj9y3tqhvWRLwJOLA4dxiCA+sxiZBzUKncjgfWj5neyVzICLf1
# DATA 6nmI4FpVDNkdKMHidQKy1ziY+BK7hPDycyKsnzcRNheyCDfWR1jiqKLsF6Nc3Rxndo3ZVRdVa49ffEs8U/vnZnOewqy/Z3EO1sa5
# DATA cdkoa4cZ3fD+ep/bOTHOAjCRti5Zeb022lasVfXRkW7k4rwRiPzGIh71rRENvcXzy0V+X4ZhGd3DGR+94QVsPZcy4GTuvfiUiFKH
# DATA kuQP6aEIPK673iA6YZc2O47nxqMKHaw1QvJHCQvVmfF/Eh1r5pWRAPuR6td1VwjgWggsOvbPskFe8f4rWQp9nvdQz2h1s2T297Ez
# DATA SFTXNCNTXNnSkXJjoRTJm9n0wJSOphnCgYvnm6ZsL7ARbo+uzgh3RviKo3rF2nJ2uLPDt5nVz45srBrsdDNgHxjagq0CD9wOjVWm
# DATA FR5nQ52SKC1lKqY81BiBU+h1Ym8VRh0EPhPJTgyvyomINjcQIEq6iAUzI4dBNmmuXpqenL2UGzYk8LuoFHoWQaNz3/GTd+EnT9iH
# DATA iifEm7r5TnEnyxQCn7aQk7Vb0XL+gWL77BOUs9y4IEby480ISZ2vApG8m/Pcw6VNVQZQ2iRCMRWAqUl0RDlm/LPshxUkFv1ngLmz
# DATA Up+lGpnyjXTbZB7ThFlWIHiuXPHeDJNkCVHW6STvHk9CZjay1TpPlspLzKKs2AOZSMTgM59OtJ9cTR7sRpqt/ugmkq0umT2QMspv
# DATA Sb7JX62iSBd4sy83zBCMUzMTeSJWaFaVL1jMb28uZt0oVDEbp3+2JCN7LbjH0AX9HrpYGDmhMFkTstj1KkdqIetFC0CUonnpRQJP
# DATA R9OT0VIkoRNWNkbnirHILPVQmfMGPnSQQ9MrPlERbk/ajRVirpe5YDl+tAVmnPVXusUKekRJJCcRWKw05Ez6SgycS1KTwLJ22o9D
# DATA mgWO2UAdRPMljacL5HGsnFehbskKN2Ym87zoQqNrxkdLzRIODb4PMCNlnxt7wLBAGAtw7Ynb5raE3li5XroPvrdzH0wVdk63CF03
# DATA 8ibM3k7vL1f6X822kWKFVSNC02xkDKNxnM5Y+9p7j3vMkL0EozA5gqw0lBknqebUn0wT6V+lrUjnOgiBSIZb4Era5fpUPfvd6g92
# DATA 7lbV2EX2FeT1kdRQDVT9UBOsTZOUdW90l1NtLIodCm8Ln46DOA6KUvGt46MJXD0yEdUWJhwrLA0OozOZJaxXT72uFDPH4yra3g4J
# DATA ey661rcu1LVqWXcYJv0kPEED4d0Jo3hgLVQr55q+Q1kPUYhtoZQ5kL0Xe8e2ZzCj4cLSJk9vMa947PIza9lqe0AvCWfIcz4SqvdT
# DATA aA/Zk5Xr1hReqkRvFuD9RB7aF9+nmCEwexGN9nEvzSMwvzr74vTL0z+ePj77FX3+OXiWwFb+kf78HBzLsy/0xXVYzG9P/0D//+r0
# DATA 67O/Zdzl2V8zFPOPgsTkoH9HV37F/MyvmZzpnf3y7G8A0Dz7JdMxKezTP5z9HQXxS/r7G3onhYCbfk4//J5+pnv+mV7y+PSbs187
# DATA TOZz4SjFtjR0V6pbVDWPg04PxBfFQ1iXpgcl/n6Eze7wovaArFOgluOQPVehmSIYn2vowQvXG1a8tx/MRjBfqDNFYSHWyqDJ1IG3
# DATA 8jPfHNH4JS0R8XMETduHqvuMmyZorhTK9TE0uVKau7C1kNfUlQdwhbhJVTuemtvv8VcPol2LEUTCrhKgGacSFXgPZWdjhDO/IfhB
# DATA y2ju6Jm7lN01kDN5lZRXy+MxproIzVQA1T3NIz6i1kM95mP93vtRmC7U8i3l2AJQKKYroOSorzS+55Q5Q948HkXKZZ2wv5wMpP5i
# DATA tIrT3K1KbrZ0im3taRE1d0uHQ2o6u+A67ALN2ryMOfBSLKfemClw9ZbATobAheyAmzMDpF4WcsHGbT5rbeo6OJyF5HOi4aZmdqGJ
# DATA TBG+qRWKs8w5hhNjpHic9kEazi1eejbKfxmAT78NmSG+HI2vTO9H8x783rviOLMR37IYKHJpNvyPxU7oY18eVKOgUEPx9SREPlmT
# DATA swd44ZviNu2XlR8f7TxNeR+Zx3u4xBbRTkUalZBc8UcpWidvlGC3VWiW0Rx606E3HXrzWtCbO401O02BLmI03+QU4DIzgKuaADj0
# DATA pkNvOvSmQ2869KZDbzr0pkNvOvSmQ2869KZDbzr0pkNvOvSmQ2869KZDbzr0pkNvOvSmQ2869KZDbzr0pkNvOvSmQ28+M+jNWqPe
# DATA bwaXRW82B61B+zlCbxYWn3eCb1LoMQ2LXk9kxjqcl72l0A07WcYGddGh4l+CZp5f2OkPovZqLoMJGNSGftD4vNz2Gr4X+J5f7fCf
# DATA WqPcrntkH5c7tXKj3OqU/aDpBZ1yK/D8Fn2p5Quj2W43OpG8Ix/noB5kcab3ZXFuBlmUhSxqVYxGrRmtoixbHc9vtIbt9qjsVyl6
# DATA rc87FNlmrRzQD8122ffb5Va50Sj79U6htvhRL/ILzMNuMxyEwTrmYX1dUuoS+56KccuCMNatpOTreL/d63XXEBn9tlcL2p+3m+U6
# DATA paTW8aqUprbnB9XPy1QWtTql0PcKaMUwatWba+PWaLeyuFHAVjZ3rJpRzdMi/Xqv3rwEqZGbniY1Siu2SI0Ul15nF1Jj7gpIjUHU
# DATA jvoWqTFs9lv9jNTY6gf90CI1+o1eu3btpEbsbS9vM2lowLV8XGIbm4e0JWNDCZHKgV+YEdfb3/XwL5kaHpsbWRB6vLWWGOVXNid3
# DATA 9PoHVvzWziU4RAgK2z7/Ku7mOYg2TQ8tAzznClXlfjGwori/MihkIU8alCf0b03+za1W1RsGG9lqfHct4VGMRUqzzPmy5VJrAWs9
# DATA wnEjqvHcyqDtyfW1QDIlsItv53AKRcOz2MJkyHEgHQfScSAdB9JxIB0H0nEgHQfScSAdB9JxIB0H0nEgByEa922/LDxF2XQM+CNZ
# DATA Mxr5eE+fdz+JlD+TcY97CheJC3hCgkJVfQcb/fZ8RjL2xsJ+zAWi5qpWKHLl/GBERBbiyeo4vRy192Zx1Iv0aUSckYP/sIvyyHMg
# DATA s5M37nS4Ox2+8+nw4hEtd1DcHRTfrrv9zBwgvxc/kCZUovFpssSSfyyHLG3wjTnyaImmosmM5FAnnr2/euoZR0G551VnpwcIRU5m
# DATA puEouqB8tlG1FNcjN3G6eTqGa9Q+5+2Us3dRzuYdJVwV8WHzfegvcduP6e8WzWwaFOeCP/xQPj4PetkmDy4oEvnGZpFIlZsiEPkG
# DATA TnEOcKwbg1KmB4nNMh5Z7lRVcB4cp/PBZaUpzxICnqN4ICeYp3OmQKQ8NMEFhWC8QUT1aASDiCYsUzl4zCnRRJQn0c68bJa8uWOW
# DATA vK01QWlM1hnyRjiCrgBr9XJ0qTHxBXPmWpZwWFbUG8C7TE8jp3iBhOd1YM7R0Iw/1ATJ+ovlZD4Cm1xFxuh2cMF8+fHmfJEWpWrK
# DATA os+WSVZHJmFCc1JvQnNaD/0Mg0Eh3YoFCcgMZPAfWDRcpaKJEMogSJAyR4Q+z9DfHy+1cfMU68h/3rGOfDhdsIbFTxdHWX5otemZ
# DATA Vp+ejgfYNAJMA3UCM0yv0CCYZqQwRn0yNWgw61HGjYbTBU68VbyPMSFgbQVWShC77mgU/swIdTyh+mzWFV4wfz7coj2rO1XJIZpf
# DATA ezN9SXLow2R6jDpAaabZzVFk0LG8SY4qTbjoQYXj7sRbTJBc3cNAIJiBqMAyjaC8D6loXlx+iu3mox3bDVdqpdxiIWtZkWE8XUB9
# DATA fAGlipEYDwmfkYW/H1Ssfl/3LFBajqUrZbPMFuINpbpQf13Mj5uVsn1ZFBoyM9tNwt0kfOdJuJtxv+Az7o2T6Wdaso33sZgdLUJl
# DATA 5V0td16jBl0sYb3/Esk12+raspXS2hwqF8IRfyvKn63si5QK05ti55C8bDnp6Ziok8Z3friyrVJP8lfV5azH+AunJje+j3JkL8An
# DATA mPXCimN9qp40gdf+hewhPjrNw80zqlv3PMk57Shs65ktVVJ9c4aD2UC1xVD7j3/4e21G8CuHgUjZiQXpzaPRiKcuCjQhil7fh/2Z
# DATA ekdiZYVzpkX0ocJGM5bhYtzVxRV6yXA5H46VNcsGK88NjmL5WSw/FiPDtBmiZpbml8d7HiHSpaSRS5RbSZQJzhk1QL0CLZihDF1x
# DATA EiYrmrr5AmWokTEcmVj1EspqWcE4q81ZbTtbbSv1za2duLWTS1hsG43D6xTfZUDTQOnos5g78poX4nMavE9fEH6bIYBzfp691rKy
# DATA dCK2ItuW/dy13JqGLPXT5Xeo/+Wz33zF2+uNzwPd60dNd2YumBUGOSBSRMb7edC9jYyvVvzN6y9qQ4EdWbm0S2zNwya62RUT385V
# DATA RldtvKDf39f6v/PpPFcl9r57XrRNICba2ZVzsrlqxbu2NdrKfDULZrIrlVe5pMpHvMXDNIXUQkShht15Tc4Eqzir7cm2Uy27JP1P
# DATA LKiqGY3dyoi9JUE8IfxJbCtGaWVdgK1K/aPU7C9B4zPG7fviTDVKzYwcPhnGoyjrJ2Ko1c6xVydhyVuz0kGtOcrEm1keWK1wwsSV
# DATA jSuy9Y1M3UIV0DutvL5C9ZneQGsHo0u1+h5K1WJM92N7cBYO60n3wgm0g2eUgBjnFMNkxgu97DkGihzuypNhJAZ81nEhZRCa5n6N
# DATA F7bI6Kh4CmaHFBqh6XQxo65H6QfnxaVvcb6/LNazBeHiOTrPIWwO1z8wg+urs18I7wrkrG9P/1mhuQDnAovry1UC1z/RbY8B6BK0
# DATA 1um/WuHQJwZs/YHu0ZCtb85+ffpvhtJ1+iXd+Jjf9buz/86ELpx08E5/e/rV6b9SpQlHDrj1XNj/bNxbWzeACkymwLuO0U9wfTN2
# DATA DJNaU8iTU5fE6n3UM05E9fuEdcNl6ULLbpcUN/QIjX0YdtFPyWxd1LC5zkDsvBthhrANtvUJ3WUi5FBbOdM/6xlumrZVKJXrY20J
# DATA 7dvwn3hLtvVW686fplTc+sZ8BbtKxFYoYCsNV1ALhJIYh9c6p7iuHK31YUhGJ36mWDeqpWq1yqMGZQB1URXvQxpAjNXDBAuedA3D
# DATA GdaC9c7/edg9RCQFR50aCAWKK3pAAwHOFhQZWudWt81mSr7xPC141rkJcNwsN7xf9fCumVkXH9VfDmfeDY7oVz2g7zSe7zyc38ho
# DATA LrUxl3TbR/cstaHrYGTlEs6In1Qx2+1k0qQ7TNWiWR+LZl1Y5iF2EpcooTGQPtRoYkrCKAZLatLXrx2E8Qj+yl4IVhGzhfLJwmgb
# DATA mowe0wCnF5jjSTpDkuAipRayKy0rC5k1A1J5H8WfKU28FX1IdQ7uFbrIZ8r5tDn7NyZY4eM57IIJUbNQHLDTPiOzxCxIzVlxStG9
# DATA JRlvD+Api/uhOskeiWEYpdiHGKdDrGOG8Gr0hLuCdMUDbEDsDaNx6PHOd6ZwzXgscigth9JyKK1rRGmdOwbtNNXZ0Xy+uVnAZSYB
# DATA VzAHcOgsh85y6CyHznLoLIfOcugsh85y6CyHznLoLIfOcugsh85y6CyHznLoLIfOcugsh85y6CyHznLoLIfOcugsh85y6CyHznpm
# DATA 0FlBvV5tXBqdVR+0Bq3nCJ2VW3XeCZzFGctx6XDGCZqp6ufkKJp+O5/htU5nc45Xa536KsipEzCSSgVlwaVa1Xan010Hl6pJIL04
# DATA YQkq9bKmxZaqcTz5wFw7T5Pqd2qt5rrnG42dnu90O83uuufb9V2eb0fdVugXM2Ec1GteEDTLVLEbHa7ewbjmN8p+4Ht8rSzXyr5f
# DATA K/v1VrnV8vy2bwfNG0YLeK52v93vrMtBxoUVan6r49VrPlV4vNqrDjvVQnAm71aC61wCgcVNSCOwpDVaCKxas9ltBZdBYFWjThRa
# DATA CKyAAmplCKygX+3XMwRW0G76zc71I7BoJlSm33eatAcBjZV5v1VupJERT4fo8QE5w33SNpwyPnWCdQCJdq2sC8RbjB4WXCbWGLBy
# DATA d1gw+40p3lamePaAHrWL88B1cz7tJWyzl1BWB+EnXLPY1swnIr8QIHNEz574KEMue8IMg2tW7IoYrrUeH11R8x6GTdAu4zxW0YHf
# DATA 2Jp+8fdz8in/oiaSw37F3NaTzc+bcfqc12yYwm3GepkKvhOOa1vl3TytL1TmdXVyMTp3cslRcJwvx/lynC/H+XKcL8f5cpwvx/ly
# DATA nC/H+XKcL8f5esk4X6gL6oR81D+0qV9zLJlyRiB1t6WuTxdJL0IF4Vp1GA/YyFQN806jCoNnPgSs4O0kmSKObynLC82LTB7qo5Mj
# DATA 6ZPNa28XjGlrTsAmbAmTi5LQv7CtkcthX5hjJhD6Tl3Fp6+wXSPmufdOdvSf7OhluqYv2D98xDb6wyw22Go5iCeUHYpqxjKiSvfh
# DATA 2Ar+TXQ+1FzhUi3hHOM4lDNUXOp4axd7lGl+yS+y4qcEdamrwUmoD6bGPvVOcGZRWZ/0G0eQqjXnPk7tlPWP9Mvr2+wOLkMqnyxd
# DATA t7OU7T/MRUbEqEwctEijehNOAyIeYvUfPjLG/KevmMAriBu91Vx4lfoqUNjoGrX27BjkLblR5wafPSqmVyXXVLat7YXTua7wdguG
# DATA JnN4PQXE9rLk2Z7Y0L15MqIp31/9lXzFZkD6uv8XfyHf6VHK009feZsRD6/sP9xgeSujm7rCdH6PLfY9KVQnce/UFC6lpuBUFF5s
# DATA FYWLqts/VXUF44CVFIlYn6XkPg9R3e58oGW4OaV8kHUBact4c0Le0mf3M+UBiSUe2vbgPW63vM0Li0Ibn8plhxgLVtvLnrqFmGod
# DATA Qj4au1Hg3pCYlBQCtert4vbPnNjEc3C4mv97xeSEvCjGVXMTiloja6kJF1XJ+iSJlekWT5jVSLYbjBmjkmV0QFi5LIUFfAIhs/FC
# DATA NByW7KcuGQF9qYyq8nBFwSiZiqK9pekBjYOQLfrpYM5wpSRiNzoTuBRwiw19jxcGWW98Ej1gH69S1jiXY/RinJM3ITjjzhl3Oxl3
# DATA BaUcp5nlNLMuYNVtNB2vS0vrXRFsooqt5vLKicDVPCP73LRi402I3CvPgs5cnfTX9E4MrTiub4NqunjKcJmdZTmBdcrI0Yg92gxA
# DATA wFoxj25/ARfTIfo0+XSgLiiLWr6V5A+7xdVtP/FLQan2GQ2KOkYbJOWVU43e9S5/4iqbRxCbW0zfmj20QgAOGNlwMvV4K8kW8HBd
# DATA DG9wDwt3roCCN4rJGx9WVnWeXx15THlEXkrZSOskzhZG4GwmraakJMz+c3gc3pMuVqmZgbCi3aBoJiofWO/tZJLXQhPVrBCQFtsl
# DATA p/SxaMCE6JkgkkZL5Qg1zR0KVyLARU+f4HQXD52sOWW5/yqeKS6MiGQjL3rzhaIwjeIxLvJGIwhWQSSOaRfQ7kp1VAoVIZuK2GZy
# DATA NrWQ0sq7TjG31Cv8xnWo5nym5pwvO/9iWKjZMONMVGei7mSi2raIM1CdgbrV8HzaYq8f5BrJBAPdPB5nUKZ7skzKAqgliwIoqfPe
# DATA 1jKIEFjE8R3OLvodTaU/5bEaupysFhoeUbyw5WyyNHqQOyq4cnRNbIQERbUAgo5iEFBjpXYfsb4lOo813jp14niNpSp7FFDB+JOi
# DATA AylLRv+YGVfmCktPADkfcTgqdrLnxnRLm1lFZuMDQ3/kc96utO4wXaL91IrJiJ0DGB3RMcp98TYLEy1S+5I332Xp2ArG0XzdEnKU
# DATA xkec9rf40xbbNc8Gl50EtsGiaOabzMZcGWN3tTTWSwDYdW5cEMD+8NFmArtkrBDYMYmLNCNdOe2XmsT+MbaMUsqTRSrbvbgGTlg7
# DATA VQnpYg4EMqdegY6xCSPEBgqvuyBDVymmxr2K91bMAqsLFtr1xnHKs0fZ64LtSkwR5U0gco1bK68MC4kBCCJ6XaL4bE+Mti/UoAtm
# DATA 8H/87R8253CuNkpGs6RrEonwL/yqcS+eG+Q9/5LRl1j7loxq0VKdzvSp+znVtoR1fHF4dR6LfX53wIfCaW4w7sZHC3Afleu3pLs7
# DATA QUUJ/TEkY58lfOM+/yYT9qvI0UvW1XG6W139IBxLVYCUdZZ1UlswxYGCrezzFVVb6FSPojmQWLK7yTztMcYDvReDPpZAywqtawJl
# DATA QDQIsv4oOtR7UlGoDQqmgTz96vdfLlT5hHXGsadUfL6IFpHOv/cwg8OkjSbQmRLzSRizM4cvqOPmEQDQb0mD5DUJqThpVlE5YGT9
# DATA AEcLOD8pAydwIXFAc3kKmN4IFEUaKlFoV1L1TNd+wYx8d0vdU4OE5GFxhdKbJ+ExjZsnlAadmR+powRDJZAdSrVMyIaJ+qkyCqiX
# DATA m8wZHIewYJfI/IQa8sT0DKpXHVOvkfJcMobEo7WsmsHl5rGSc49o/qtVuGH7PdV8/XjXfP2YCXzWchXON2atWy2HJdER9oPLARFK
# DATA SKqGDIw2mXq9kTxP2VeRWYbRYMA5bPcDYTdl8WqaobF7R+5R1Rm9qVh9MTrbn8pu1kKG5o0E2bNoGwnmimQP2bV6d6Ge2LGzRe36
# DATA o46oN5xCPyuEv5RKUhfES7HwZmP0qCQim6D3j6ffnv316Ven/3b6zdlvwL07+zmQePTfb09/e/ZrQeP97vTLsy9OH+Pv6Tenj89+
# DATA s0rUs8NhVt7PmcaHZ789+xWeOv2aLjJvT9B79PePHt3y1dnf0nN/OvsFcHqIQTeJTsoGvff12S/p72/wMxP3/ujQes+Dt0Zqms2b
# DATA lynn/RitdCLbgkFs+JHxzYjyPcwxshj6UPphS0HWN/D7fb2dJIl68UzZXOkC/RG39vGUxfq3kvTelHhZDcjB9GwvDXLnpjl6q2Vy
# DATA fSg9qTrZSuJHUpVE8qR4M3oia80xOrkWWjbvqJ6pQxeUFTJhxNvG0WTheHo7lNmVI/XErOe+nLseeJnFb9YlA0L3bmLPczf2cdYt
# DATA UXWdniiojyacs86aoH/50AEKLR6PcUYHMCEqbAMjvlD924IBLjaqp4XYOz8RjrHnxvknHOc1Uu9Sw/tLsgBzI0P7NYzsOw3sFxnX
# DATA b2ZYlypZzAELrfc0m851kPSKSdWLIuJSDVlusjAipvaQiPivjIklgWLJ4qyssYqSxXE0n874mSjlA+1TMpfmw2k/3QWT9xHyUJax
# DATA ijGi7IWHgDfuUvLHMTaYTMkqw54tGeiz6kLvDNNFAjBYyAKjlMnszy9pt30Sof1wipZcMqKDIyRAOFaYVKcrQxqOBPfVg7Na88wc
# DATA Dc/R8BwN7xppeLuMHjvNVXY1dm/Ubr+M2X4VVruj4jkqnqPiOSqeo+I5Kp6j4jkqnqPiOSqeo+I5Kp6j4jkqnqPiOSqeo+I5Kp6j
# DATA 4jkqnqPiOSqeo+I5Kp6j4jkqnqPiOSreM0PFazSDbq11WSreYNCJ+s8RFa+48rwTGC9Hfat1LGpcrVoz1De/1cpz4wa9dkflDUUw
# DATA ppHVBFHLgqjXq1nZBELbk8NTQScXXqse9Gq9lYIKGr4XBMEwaFWP/Xr983LT6/hlv9bwOgH9qZbb+FLuBGtKbhXN1wgotEZ1WG9+
# DATA 3mp5Lb9cp3rg18+hzpnAVjBxQWttBrQtch9F3qqctUaWAbXce79T7wXNWnUlyrVm1fMb/udlSmudaku55Y8bdYr75+Wgo69cOgF+
# DATA cAnQHbcKDbqTBmaB7lr1Wq1e3wF01x8086C7sN/p1TPQXavZ6DQbBnTXb/WqXQt01/Jrfr11A6A7NKnydnvD4+HFurXIh/t+RL1A
# DATA HJYk4MJi3goqrsYLZtlyWT5oZbesOKl0Dq04Igv+fjusdR74Cw2qHvveqmw4qWfUEtjapBu36mokjVmeR8ipsAVdt36rQJFot4pZ
# DATA W5szZuDTq1/VbTS4HWrBdZkiDu3m0G4O7ebQbg7t5tBuDu3m0G4O7ebQbg7t5tBuLxnazYa5SbL5wNZtAan1ccrtlf3vyTdecmQs
# DATA l0KeTefhSO5Hi3r1/XA+rPBMco8v7r9KOYDjqPQe5USbQWNmMePb93LvuCXf6MeUe5H59B1sx9vz7VA+kcNkViDFdxaC4WdXjpxp
# DATA gphMAc2RDneI2h2iXneIunDMxx2ndsepL3qceovw7XUds5ZWwHYw9NplldUcs36KQh43QV3oq+PZqmbgq7d3tK8kbXWzm7ADIxOA
# DATA V09lfZP6njEL8iyGccwCdA2FbWDfvyw6YYsFr0VV/M3CtzKeQorZDGsoBhyqlvw/J7r6eRNfc8FE2G+ui3DbinCwe3x5UAWljePB
# DATA 0aQr50RSPZTp9qrvOQ7ESgx9K4ZtO4L56G3kPbypWlRkRIOeX9zDm2zl8TDGAC9MTvSB5HcHUNlEH8LH8FMe6ND2UjJLZiX2aVIr
# DATA HcHrP1p6UNJEJYvByxOjSLz1QueSWsfnxqkZqhD7FAQFCDNnqAPsTWH0qJD0cXDmT3BNjtI51t15SsUSTGO2iC0RAJwGZwVGXkbt
# DATA 4ySZJ2s3h7YYAEw29H7pdBzpjug9mr0cY4Y0ZAAGt+8edgerBCHaWV9zPqDhxTlY7CCxzpLdbsk6u/UFt1svCoV96vJAvGBuLQSv
# DATA Gn2jnCQgU39SFt1W/IMuHyOFKbKVofrUVYWeEwWO68CmriggXTU5dY2a1Hp46m5KiIX6h6y2aQosIv1GgrSqYZ1V2zMFad7ToydC
# DATA i1TgVJqfyrZYhHlWf5mTdAk9bJRYjJV9hgpGH9JIGUoITGpS3kBR6OR3+AZjlBQluDnOH7HYq0Q5oizWMX7XTNRingNSVEXPaB4n
# DATA JVZm59hoVfachaYV7218ABukCIqsABzB2BLtD7Ewtz3W9wBdUbHmbUpRX0f8bS1x1afZLWJDSeDcK/GUr+QtsVlWVJ3QY8ynRxFU
# DATA rCqeZVRPWVl07DGoQFFfNkVXv3A1xi+RgI3dJzlL01ma6yzN3DjlPKbOY3qegfr0hSklBqlSVkym0zGr1HGDyOQpRyNpKmtFEiuq
# DATA npfEWVGSwQi6c2hGWJ9mKhh7VjxZvVPtipcRL0YBe4etBKXuKG1SLTdymOj5ZozdhAs4HGEDgwhkOyjYLlAwsbhs02rTncbPzXQX
# DATA /WXz/Vqlk3NVfd58t5bxzJsfzz5GLMu/C3Jc/AO/uRnlogtDUC4/nETUmczYtVjGkUVtGWJ9w294R/ZKRlCv0gXlRvwkUgQymoJg
# DATA q9xoWSK7HXt/u1QvBvg6x3iJkLGHJMWah5zqSLmHgLF1EqZD0VLVFjpdGo3Sq+Dg3Ej+fXwy5fzr0zg1y+derZrPvXrbyr17vFCD
# DATA ZHNfqzIJiqUAOs9ZjlKkMeUu8QuPIuCLsFnXU4dwRaj0CnIr1wYvnmGNzRlmNWjJs+9Tn0qxeyfhqexMJjBZvgWFWldrNax8m8OU
# DATA 4mUyNpziyWKOIQeipaP8xIpHDIb1UM2j2ZWi4JlJ2DF2NI6egbxrXiDv3kQVSERWIlsfzGVfodrVgmoh+0o8lWYT9UiKIqV5qiil
# DATA gtgnrRH70ftJeIKtvHppgPVms6WBJ8kzuw+/YJa9vzm/stFAIfym90NtXetMeoc5FcKNALpP6IXHZHMYM50s3PvU8EYK7dRn1eHx
# DATA tM8kP2+IdWDvIxEKZqYVrpjlE7Mqk9JAT7nOmrxo0VeRbfZgduGaFmzOuGxglIwzjoG8gabz8B6uKq/LxPPbVMP6Oq9Cr9bkPUNU
# DATA UbEtkF0INF1Sjhix3Rgjz3Vt6h0tYsX3Ym6s8t6w2chbzp9VhNeL4pDIMF6DeA6JWZvj9f+ePj77xek3p1+BsfXYO/396e9OH5/+
# DATA y+lXjN76ahXY9T/pp9+efgvG1tl/wy2eILlO/3T6B/rp67Ofn/26hHAoTArrG/rt37yzX+GnMt3xmH7/Bb/p8ek39Oavzr5gPBiQ
# DATA XYoA9gv6+m8UIP3kmF3Pg0slg/qhyxzbPCDpQ9IYPlBqkhoXmCx6c1a/lw6FMiyaC3zxGNO/eCwuSGm3cKEOcPocHAAolPBT4DDy
# DATA RlTe7tlTGvnTcLQV4/U2Vsb74dLE1HG8bF+L6iBuGuS1plSuj+SlamG2ZHRPVctRTPFMlsX7pTbqm9/NVdKrhHnBZahiIlr4sjM/
# DATA 0vFyQK/diu7KmV73ogx0kLEgEkBSdZdlqBxccl76/7P3rk1uHGe+57zWpyjb4ehuEwBRuINUU4eiqMuMLjwkZe2spGUUgEKjRAAF
# DATA oQA227IiJGvmzEyM43hjdyI2YuLsTmycF/tmX3Bs65iWLfnFfgH0V5hPss//eTKzsnBr9JVNMmWTBApVWXnPJ5/M/P/Q22AvkMgI
# DATA M1TBnCKG5+cAXwve21FHz46pd5PptTinVEoXyF5HV8bV9sxiK3tWaK+jU+HQXs4cOHtzQNO+TmYFvBSrLRdlAZyHAbDR+H/M4f9i
# DATA Rn+pmAu5YEG/LlmjOg8O2ELyATXF2lDCnPf1KctxDYTqFSdhPp3vTNTWCN4CwSIhUTA2b9JBccplwQnFqVwHG5HB7rOvF/4gbMBJ
# DATA 4HoLx0E/pyw5GtCizhTFF3a4GGGsjamG8BpyJ8U8cYS1KWB2jMA8oEDF5QHnFLVxuGaiYZ6ymEHsHlkXk2gYakcVL58hdCxDw2zJ
# DATA ic1CLxY7xICgHCXMUcIcJez8KGEbDjkbzYE2NZ0vdhpwklnAWUwCHCnMkcIcKcyRwhwpzJHCHCnMkcIcKcyRwhwpzJHCHCnMkcIc
# DATA KcyRwhwpzJHCHCnMkcIcKcyRwhwpzJHCHCnMkcIcKcyRwi4NKazSKnf45xORwurdarf1HJHCFpaeN0KF2fniV72y3+hVa8052lSN
# DATA esdGuIw2VW5IDnEZSRlUWJFSSFm+n1HqmS+7km8XXi2T/+admdCrTf8cQ2/W0sArzUzgkqo0cL9csyFgmcCb3Uar1Z0PvFZtnnno
# DATA GdBbRVhsAinzaynordrIBBBWg6BRXmgW9Ljn+41HlWq/1PD8+hEEstV1on4CABk3Ng0gk3abAZBVg2ZtAwBZ5goAZNVOu1tMAWS1
# DATA djVsFA2ArN1tlzqhBSCrVtrN5rkDyHQDXQufKvhVTSHL3G9GR71AUN2ENpYNQvPG0n5c59SCI9N6tIVFmSXPbLosUKgpC6RkOx5K
# DATA hSVrwj4bRJk3ZzwKYhngOZ6/GG+SXyU7ASbVEo9kyXgkJVPml1mWLPRVF15Quq7nWtR7+6ldMhf9Bttzy7hozWYzS0PDKvNqSlmm
# DATA 3HJzZbHG2sneOOd7MO5DhyFzGDKHIXMYMochcxgyhyFzGDKHIXMYMochcxiylwxDhrpAoXT6YS7kZaLObjHHTnf+NCKzO0x2P/40
# DATA B4fqo3CXLdgcOto7+GkXVfK6qdB8ugzW0Xh754uouy0P7Xyhg6YWChMkGLbDwpAs1J28etV1O/jrrOqsD25sS/R2rqMr+GTrfnqM
# DATA rSM4sS+tOQ72Eer3Syni2Mea9yL99BQllZU8aGI83la9FfSJJf2UgGHnyu5I7d5PfgbD7jqlD4G/Sr/tfMFP746u85kMihP9+CO+
# DATA RvFYmppMgk3WXzcZfl1qHSb03OjTGkZ5/qbSd6a8V0g4ffLHKD9793FIKnv+ckzRZ4IH5UcUS/aJLX/9y9WvY9JbO4z629uU1DzS
# DATA vHOVTVtA3lSWUEwoyaZeUEPi1BfYjbvzRVphrMsSd/s+yjibi5fWIBVL5KrkkBoLdr5IMwxFh+KMKBujVxU5jyXdkM7oyhV9c2E0
# DATA JdPkCxXza3InTtnRfTmOCE2sP8Kpu//46l/UmUZg86Ir/g51MRSJheDz/s6asHE80g77Lo5L8vLHYuhfpnXhS1VHeDKp2+RiVVYP
# DATA XM/U/utSz3Yxg9VVz7ohV6oWsy1qPB2KlLAQ+rg6cCujC6+tM3DTNq+eGuMM6VFPcfna3YVV89McmOtn1jWJu1BZTduDShSiopNk
# DATA 5oBLosVnUKI+zYdMn6proHlMxoqdTKQp2P1oSNPFZYFiJY0eCucyyTFjnM7ECXUmnL7Ei68vcVySzGXQneCVlYy/fj1O5j0cggeR
# DATA A+Kr+uB0sIdXTeJBPKaZ2VqmzGUUrXh+jnCfB2lmUWPjrFEzy0RMTsia8TJLRFKleYXthl/U0sCC2TRyYvQydQsEPKWepCIfttD7
# DATA Q7LKcuJ6Ei17RN5Y3rKaF48wiwRcT1gPvel4wlJfkXrviEb+oegnxErqw4jYrxH6OEp59AU6op9pOM6EcibUhibUXP/qRLucaJc1
# DATA /K40vi6DmNfr0whMraxslZHyekt0oeymhJFnFMZoaPu9ODNCCUJAD2AF7yZEbFB0rKkTyFxYwcfCh9Qcg37UheINRLfhfBAJqWEY
# DATA djRm7Lj8FBNRBXxQctqQVs8tUdJy8JRN4CmDWIqO9e7V53VAlDG70UQCXz6vvhu7fYSbfYs/rb5TmzuKL8Sfnwd0ip17x1TJb8Bw
# DATA XK2Tn5ZFhmXBXj0tjs+zonRkw/g1jqd7vbQxfMawd5bw0Lik6ZCMR9aiSjdMoz0/iiPWtmqzeejpE/SwGqcsNjdi+V4YmxSHvXBy
# DATA FpSBU+Rf9Xj590aYPPTY2W6hBaCNq+BOJr0sGSeu8IR5hrbpsB/0H1JeaflADg+3TfvAdDOq0QuHXAYs3oZTEF5nOtbiujRInQ3T
# DATA Im2Gx4UzlNbnW9qqJd9epzFe9v0xU2camdqnbCuqc2G4UsgQq0dDsCwkL1maThYTEkXvCpNJwfsbBmKE7d4w+nwaGgVFqqQ0oQMr
# DATA YdLDtKMXcE1Evk5UxT2D3Ey7qePm5RF1UPd6kpMfUd1hFUQt1WwwpCaTKI1chdhCVahRg4QnC7f9EFKQc6asyr2AZRcV8q8fqkkm
# DATA Z7vSkDOi3t3sMPysWnDteC349aDPdoSaKoQ2iwbGAWdIMh1hAkYJDMatAzU3aIvOoux0Lni8UoPcZTnysWK7Ua51wxAiiphqkUUR
# DATA JqOwHTERVtQvxwesZ2gm4cNw/yxy0B77jlsBi+uzMB1KFWwFlWtsLmoKLk27Bty1obNXpB4zDWsHoPJQRu2TgQ1THTsovB5ZhKhf
# DATA yDJWAWXhQ6rU0IF8hK1iao/NpYWqvECujTQI59dwfo0N/RrZmubcGs6tccI1oZUukHPTKFdVNkN/hSlO1dx4N545K2Odd4OZjCs5
# DATA 9rzRm5c5sPtbnVzU18ykl3c12COnuaJnvZxL6flI7Ayhb3G3K6ZB0BG7IOOQ4F0t9DPbSKbX2VbbU3aUX0S38CFv6McrJFLqadMz
# DATA 6u9mnl+W45sYBsZk3JPxwmfucHEQPJY7inJOLhzx0bzVvhPeJMMpscp046iqp01U9XcT1dKRUfUbG0dVtv0gsvzpqLjp29PYmSsm
# DATA fpVl0fOt6JXWxE6tChp/lpwL4OkfeHtXeZ/igExsuZHNj/HgxqsirZBmIY6F2HUwvZSpcyMa3CdyHPeqBJFWZOObsdqHubTCgSMm
# DATA EU0GO5apnVH4/1uyTdt6gkoT8y5GSQPSkSnDfkDDO2A7I3qUDDTMwBQVKJ3FaiClohOqyZZQUs3eXwtpiSE57ucZZsk7tugtHfAw
# DATA Y6GJwouS8zrRL34RYUhh98pwmkCQPzkg2zceJKkX1Y5ZL+yPjlg4nivVdPHY9qumy8CS/7Jnix6/gw9piZ8oMNnKJY0ynFjVR2xY
# DATA LrGXwyq3WIfTMdnEZNLZtMP/xvDCb0EbzDIID3+Nvxdph/86e8I8wj/Nfpj9zjv8u8NvZt/Pvjv8L/TkD/RJcQuZcQhioQTOIXsM
# DATA RHwCjOLhV3TDbw//iR76Drf9MPs9haOf/N3sB+ASnzIGkYJ0zMPnYYZhqlc6seAKD+IJcpSeySl/JXc4GonBwkmG7iwRJovoDpWi
# DATA 0AhgWBmCB/Wk2ugZRWGbZuPr4IZ39TYGGgAYrebQhtZkQhfYRcMNF0rl/NCGqo7o28DZ0MQd/mXhfmxfsTrce3FX7Wk5c7QhRyAD
# DATA NowSruwOa7hZsZ051vD241EfvUygnSGDuDPtByCvxxPW7Cl4H6Hv574r3efFi1/YGE/Pmv1PFIfpgHvKRLZBwYUSTwK9lhUMBR2z
# DATA ADQ8ugqutlrmW9azwhkenQaHM3Qj/SlGes0tPMkA/3J4Ci9scD/7sX2jof2YI/vFDOxSLefywGIWPquWcx5wwrlUYgUAJCDF+Yva
# DATA VmL1Ocf5BAXi0lRQOdDW9CbqBMXDm69lW7GW6IaVNGSv6Hy+bUgkNF7WNHbJJG7ziiOPxxoVx/w4riUdmmsPExP9cDqOvWDA+Dce
# DATA 8kMyG6J2hKXxjE2QsQDCxzhYjMA7IbxRake1Wisk64GK870wSBAhtu3aE7hixEhkr45Q6mRtXRV1a3og9cvRCh2t0NEKz4tWuOFQ
# DATA s9HUZlPL+CJt/JOY+Gdh4TtWoWMVOlahYxU6VqFjFTpWoWMVOlahYxU6VqFjFTpWoWMVOlahYxU6VqFjFTpWoWMVOlahYxU6VqFj
# DATA FTpWoWMVOlahYxVeGlZh1a9Uqu0TsgrDTtcP688Rq3Bu4fnYpMKq75X94qN8s/m5X8+X6169Sn/3ytXS55WmV/JqJa9cf9RsZnKp
# DATA 7bfK7e48xo7Cqi3F2FUWyIZy0k8Afs0swK9a9ucIfpVGWtZybC0l+IWNMGgvghMtPmCjmgm+VG5mg2+WV4ZukpkJvVKsrgm9eqLQ
# DATA 7RJp+F6lUn9UaQ6oa81Xmo8qzY1z2l+EEdZ9r+rXe7VqdS6UdrXdarWXoiiPjx2UdqOxg9IELexgrVNt1DtHYgeDbqtby2AHO/R3
# DATA p2RhBzu1ar1qsIOtdrvSqljYwVK10iifO3bQbFOD8P/eRvP1Ndw+sW+9BbtIm+NzbzMDpZp6vRVSdxMFOYnfUoBhVa3ElRZofVhY
# DATA XHjBnNvdNhp1gWTn3WTueT7sAK8mf+ww2TrdOIeq2nRCpoiRmw3qRjBvqFjYwGxk7c0FekRXy17FZd5eWUzJJq0E3yf/pf7YM+71
# DATA xMG5bM3N58kas2VtktmecMBBBxx0wEEHHHTAQQccdMBBBxx0wEEHHHTAQQccfMmAgzbfTZItXgwhpfFRcUR/52eN4pVSMUczS/XT
# DATA PhfhjkzZNObrthyS4YNuaGRX+Fdw6doDBBx6/9//4TWL+NYJw1HhE/pvCNoahXtjt/jaJ1sfsZY6n6PjhRoEQj9KEAWe8lCEJSxz
# DATA +AZx8VoHuJfpeEErQYg75il84ne9Yx9lk9R5YTKBHzm85v3Hr/5fRGYh7dvlUvGKXGVxT3QNCFKjzBxCzJ3tPupstzvT/aKf6T4u
# DATA KewynPWec7Gtx4S9i6Zhnih476Ha29ouS+Fgz/R0+PNzNPI8KGDzh9nPmgG2KAlwUgJY1l+rz+q/y9QuqQjymm5odG3egOsx8Dox
# DATA /ZDs8xntO3BComqxFFAviMYF7140YfeTFnyXCijC5dORHE9WhZs5vh+kUkYjiDbGXT6LnIrmzCncLJTzwxCmcmDkdmATXbzSzTM6
# DATA BWu1IGcMOWNo3hha6FGd6I0TvTnKjLocYjh3pL4y0aITG/zFZ3HLKOLcNdoN1AyjvaEifykNNYWPHNOw0Ia4RRc3i5JEEgC/Cveo
# DATA xuPwhnyW7xAdGrgh+7Z2yxLNlI3BX/ehOgP/WKpkY/Ng2Hchqh0O97UZ7ouSAn0SlfQJt5rVsC92O4osNH9cfS9vz+We5T5/eh7g
# DATA XVZeHJO7cm8NP0nnqhBXbqFVUOmKbSXAlfv7sYg1xVMIxgSQYxHIygAtRUskooYH7IUSWSYxD2lcewQv8i8gzzIeZNWLRKWIbL84
# DATA He8CCMJQ7QhEo77LhrI+cyqNRs0Olgs7LwpAm4U3sUnSBJoc01IOGBuwoMwZQw9YgtCn41+duOTublxyd+WAuVjpuujehS2CjjBg
# DATA NgAVx55S/06Y9BWOWB1HsYSy6DAUH0v6iNo3FYFMUm9qPiM8hmpfFPem/XCiwAJjFZdkFE9OX2SZlF1cmaW9yTHL7IN1tDLVL0mZ
# DATA fQABIuRjK6YI2YAolibS6yha0GxPGFmUu9SJ42LcJWvE8LS64b5oTunBbSKS8LhTFne4pPeZ/sbMFdPouPRb0+Tg9KWVTdNzUFzv
# DATA b1xc7wcAt/NiBvX1KY8q6YmWvmkM1OvtwR/+MDwQa78VQEHL68UDaViYHAw5NNaoG3pUUGPQwoDKAa+KHfDd6LHg4xiakBbmvPDb
# DATA 6Qstm7ILK7R0FD5mmd1fXWZ6PFe9oigH4lpaXuKPwD58DAPUhBJhBfbFEcPyyG01TrA3zrvJ5dtlfBd1QhAhw7gnlieOTXmjKR+e
# DATA Y/GEIdAuZ9DvpXG//CVS2rRE3g+Vch2Gj4n6SREu5XxQqAcYaU5ibYhQX+zx8S60gAMRJBQwoGo13L/xzBoBwOzmoSxKtJGC0hX9
# DATA uzNoM4sJOVExXSxh7lQYk5fBz2YF4RxtztE272izq5TzsTkf2wkXG1f65M5JcFqm5DLTwwiIyg0b07jYniHU4JzIcxlPlt57Anuf
# DATA N1lj+anB+2Z4Jqx+PwJ0loZiuivrUkqNOwp1VtuQw7avvWUG3MXzArVrb7s9OBJwJwGkgDv13QLcLcXG+XJZg+OKG0PuZDcP3IX4
# DATA IIwxoSBDpZjzas6BqB5IvYc6hAWfXb3I2C9sa/f2sZDJ+4vqxdVePt/nR+6Hj9ETdayn6Jc1j1X4sbfp7gP7mUpxjZtwJaJOm6bY
# DATA TUuW2uT5hdTZrrv9HoXifUaW5zA8KNiSz0rXWToBOIT2Y8/nlhaMFSxOb1gb0TRJme5YdabOguKE6RUP3BS0cceLQ4P7FvHYK3e/
# DATA VtfmF6ttZx4DLqnAyqUi1zurhVMfNdXwS7Unt52tqdCbVjLsFIpWYc+Rhf9Yur4hxbEvU0VWzR5NxwC9y8J2nLB+qiWQvQFE7gUx
# DATA nlOEHPUiYXscdCcWQu49fS1/+PezHw6/PvwVIHKz3y2i4/5tKf6NvnxLT31z+NXh17js0T/f0sXf8t9PAI6jK9/Nnhz+g0HCPZ19
# DATA qxTSofA1gnYqDdkOE3fpTX22zAPP1Bnvr4NHgXe7E8lZLBG9V/tKePbbHUfhsEMdCH/bj8f9jrH+4fmejsR3CleCuM76B0zXjeHS
# DATA FoooOw3SBQrV8+Cp8DE1tM5ahNzrENBgrQmP/xaehOPIpTMC0ylcNEduedGcH0yuR9FhckEKp+b6qq8fBZO7FYgk+HkA5XjzFdmO
# DATA 9C+NCeK6wmiOBuOAcpsV3ZkD5STPAjZzhujcZF5lplPasFGTqYF0UGS56IrCC3w0vKHfZWt7bxpQo5iE1Le9ESUPc7B+6Olbdz70
# DATA klGoSBk4/k5pU6owU7aB4FqcbECbW15HV5s4S9vgZcHOLU+MQ8856+GcrAeNpTux0fBSuBAvzmA4J3thI3PhmNbCxRkLUkmXZYYx
# DATA FC5nQzsPip2VDQDNYZG4E47AoSJTxgzUJod4Nr8iW9rxYDBFd40FvHcwg2izw4IlRRLKl3Zoj/jjkB0U4v1DhiVqsz2N9FRkfL0b
# DATA jfkUbZJsTLgDSCtRvlkNE6MMeUQW4Vj8HOrXLs2VIz7gwDuC3os/oxHN4+S1KQPj7qTg3dXxlgMKChY27wResFvkrIBGkBlNCyaZ
# DATA IT+giwPp4B5lctQW7zGnfSjuGt7LGQ6Zo4MT8mhdAJGpKkG56ph3jnnnmHfnyLzbcPQ60cGudWb5hc80zsKjetJ5hgPgOQCeA+A5
# DATA AJ4D4DkAngPgOQCeA+A5AJ4D4DkAngPgOQCeA+A5AJ4D4DkAngPgOQCeA+A5AJ4D4DkAngPgOQCeA+A5AN6lAeCV/HKnXDo5AK/8
# DATA XAHwlq1Ab0TBs3hxpRRHJ6fR0nyvzymUVhuZ7KpUm/VqOEdWK5WoACpryGrWq5snfnWj1CrVyid/dal24leXG/VWpXPyV5fLJ351
# DATA rdQsV+onf3Wl+MzKulJ/ZmVdrTyzsq75z6ysM+262bjIDM+06+O9+rQZnmnXx3v1aTM8066P9+pTN67iMyvrTLu+2LLOtOuLLetM
# DATA u77Ysrbbdalau8gMt9v1MV992gy32/UxX33aDLfb9TFfferGVXxmZW236wsua7tdX3BZ2+36gsvabtdlv3KhpkLzxK8+bYbb7fqY
# DATA rz5thtvt+pivPnXjKj6zsrbb9QWXtd2uL7is7XZ9IWVtux5KRa9cL/WqteKjevVt+pp1OtRbtWqlvfSxSqXOj5Vri49V4OioH8cc
# DATA UxMQCy7v1zJB+o1yubQYk2qx6pWq1V6pOChXvWKvVJzLjVY1rLbqS5HsjRPR1MspTV38ORZNvVEMwmotS1P3m2W/VM3Q1Of46qCp
# DATA t8Jmu5vS1KulWq3SMjT1oNnqBsWUpl7xq+1S8dxp6uwMzrd4k77xdMpiu8aip97Whjis7WfmgehmKW7ZspveqFHnDZrYnslM9MXd
# DATA jjX4WeU1fBBss20ZNWtbxkqguxXqeta6FJdyWlbNsouuEXwsoRd04v1rTfoRf4qeKsUvC/SqAVxgK5ZgSwvBrc/DNEBPbTXV+9dk
# DATA 2cr8Olqy+0Ct9eoaZpYB1F7Q1NOdmztRkF3eLq6GrdsltcYdvqyusZOb/eoOqu6g6g6q7qDqDqruoOoOqu6g6g6q7qDqDqruoOov
# DATA GVQ9tRiVdsP2jrHvKNXeXdH+SIU/rguxirtstpX7B4wrF1GR/CDuhLuCrqCLss0WjTq9JiITedggu6VqtVblq5jliWxasqvZ6Dw1
# DATA Vohz9RsapQakI2JwQUwgzLbbkMCjgYKNpL/U5AXxpIOQuTDxBdWc20YhoaE63C7mapUdGEc4qLJ99eNP1H/Xdn/yI/w75mA+vbqX
# DATA o3K1OO1ctt4inB6qArtfPAqGUb8fXCvlRv0pTfuTa+UcJOOuVb/8mKPC01gTl081nv7edG8vTGRcZAEy7+7N964ZbHw7jPrbeMOV
# DATA +ez5WcFvME3+reh1gda/zvI/qQ7vXCgSgAjg0CQfQWh+/CgSqLxfKOkg0TkrlghGBRG8gKaeCB3yC1WdgSbeBPJ8EzKXdQ0SJSFI
# DATA tiggPWdCqiFLV19bZ05xBkfdFZbsF2aiAYm0OXlaejqt5DvXMbLAcTWnkQOxD5UAKLnYkjccYxkIfpzLCnQ4nTqnU3ccnbo5MRen
# DATA WOcU65Zo/qxmWVwWJTtvNEY7ZQ2tbJyMlN3NrKTb3hTSuBBmWqXdpsAWQ/Bmo3akgsb8jtVYtVgV02jnJemyaK0FOTpzX6904w6G
# DATA JupadMTFG67lpn4u47ZSTEvJV7CBYybUAwMI1A2WcfKsoj9hgXoJLoGWrydjvp7qXodYLLSmlNocEFue9STjPKFsRXEOoY1PSYlg
# DATA XGsOIR/5i7scnfAxIGoi64WeyjxMI9UqpT5O9xvKLmK5vVTpVg2NOv33jCHlaUMKinXA+4hSMc2HhXqicihiHYuC93OMnAuPtHtT
# DATA 6BZr/TFlrhQ8njRkBlrBAwsAVTy1uQxVOLUoyLiEQp/03OhjGbMSIcIMKqZXmbMEybocuam6eMkR1atzYzG5MYlHim3AdSUes5oc
# DATA 1M+S6QgjNLYcQ8+Z6lo77Fj9/yR4KHAFWIVsz2DyNTpQhaoHl2A/OEgtKhmAJPbwVXv3Q3Zk6rgx2DWwTDEGEdtDDtetaLIu2fx+
# DATA vO2zmDKthcEw4DpH8wad8HfhQfEs216rAjINKqsXKDRUFu2iKGFha8Qlx1JyQYe68MiQbZSgnE6AyNBp+JOeYKSCcpp1w4DOIG1l
# DATA xlRjqp025VQ2UJ/Tjw/Y6zsPWRNlsBdf4CwddZyB6gzU4xiozhx9eczRlWbmJRdWthf4FxFm/YydKi2G/p70eECCraIs1PQR1utR
# DATA KKzLKr/8fKmJHgV0sLZyCG6Ot8jceJU66PmWqo+jZTZ5NYpzm7zUUbOgz9+WtZfFY2LS+tsx3FLyxoNhW0dHqS/d+GDhlBl78Mnm
# DATA WSHkbT3LXzhdcxAwvZFGa2W/rmzGnlae5vzRxhgbbMvFm5VVpuWBmdcxHVm2pGFw0mAPe1RPFwzmK2tgZs1Ry8E3h6+YrwuvTyPU
# DATA /EW9bakUC8SuIwkfQ/XiHEVkHJLpErTI6laAj7n2jtOv0hQ0AbhXvnFvIMBvyk1DQ+bmxlq+gSIiP8rOWlgGHNT3URiP+tRCP+J1
# DATA D+RFOv9gNTNFXBSZ5IxOeNZwnASouBr0ZqzFeaQ0R1mVno6umvwZYx+zB12eipkmMwzshJAZJ2NJMEtRXZUq7TURuzMmI7I9WR+x
# DATA W7ze4CWw+A909NRFmUmzBe4FqEqcR8jJ/TGrZsf7Q5qy0U/RAHLourIujc0tmewtxuYlFCl23GRnxZ/Uip+vcs7P7PzMpzbgV04X
# DATA zs/PbHji8zwOg1W7lJivi+Av65Vf+uH245Hs2+FVcDJlwniaaF/rETzjNBjT71mXDMC3cRSA2d8YaGyM/o+4G0TEsgBjfUPKWDbT
# DATA hHmusFplx2/Kcb+aQazW4WWaxx9X34tSZ7ON/fZrGMWLKeO1dJM6fGPEhDLMt9+KXj8SMW0Fk80DfdHEs3JUsVSPwZnmVX8F/aOo
# DATA ygXsCaH2SpmwPtLmcQs7ra+kvOmjolveNLa8kSPtwAbUMVDfMRdH7M6xUeOTTpYzLt9N7G56CVlMepnGjuoGTOrbGpXMHcQ45DUL
# DATA 7Zl+fgHVZq1AOuB+MB3SfAgLAskky6g26e8ATsNmF68RWJQh9OxjkJmBkJZepuDdxOVHEdk79iIZW0Lh47ZazfBkPUIddegqaiY2
# DATA eAQCsDlIsGGNZx08YxMjitcqlKE0DiJFbwJLOhhJTz1XnqkDRfWO6SaSTMZa7hGD5FnkIqfFLnk0h2NawmHiFbZ5EBMzrTpxKPgo
# DATA NfPzwInaRyWjzGBkaHui8D5mFDqak/2izZosYPY0idrw8kSxhcye/bfDb2Z/OPxnUK1nfzr89ez72ZPD33hgZ9MPv589PfzNIj37
# DATA X2Y/zP5M9/3j7PvD39Ddsz/Qw3+he78+/HXOo08/0JO/m/1w+CtQtBG0kLS/pr+fzp4yR/sreuTf6RaQtP/o0V3gdf+agn1KwT7B
# DATA 07PfUrT+yE9SEL+lv78HlvvwK0fXvvwTQurE4kGYB1lOEFmaO8V9VZuaKUB4fV4G5tXyO2qECLRNmxMkGDunyIwb9UPFC1O0K+r9
# DATA xhpqz2yw1GhdS9G+i4eoDwodOjsz30u7h4uGZ1slcn7EbFWrEmumxxe4Yibzd7fCIO2uX6cvXBlbIY31Z4nKpnCZXR3pkUxtrViY
# DATA 1L2krOwNCu3MSdm3ejF06gNAzGlMHWr7lTKY3U6KKMm9CZXbwh5w8fmSxUKd1KOwfx1x7fE2KbLvEttLFSTSG+rNKcepf6stmLQ1
# DATA PSv29ZGRd9hrN6yfcljXeOvjjeYvh+f2AkfysxzINxrHjzWMX8goLjXRJD3d7ftMm8p5AKpNGmV76KrkceetPD5czjnZSUlp2GOp
# DATA jGDSkzR0sRGyJ0u2svpM0/NAyLTj3sGkN0gLzNoLGejcUMhiDMWbEKnfjz0TXQHvauYyx2YYe9JqlsN5C95N/pEFuhMhE7Oisyxh
# DATA qV4VASWTeETWVk9RcCdBCxkmB+zEekhTZQDZlF/tKBF9Cp2lbTgjHF/a8aUdX/oc+dIbDSkbzVc2NHwvxnY/iel+Bpa7A0k7kLQD
# DATA STuQtANJO5C0A0k7kLQDSTuQtANJO5C0A0k7kLQDSTuQtANJO5C0A0k7kLQDSTuQtANJO5C0A0k7kLQDSTuQ9KUBSVdK5aBaPSFI
# DATA ulvuFrvV5wgkbVacN6JH2/kBF2u12qsVS4/K5eLb9P0X8/kYVptL8FYNz29UetVK7VEDeKtG9rG236l3/PnHBn6l6pXo0XIx79e9
# DATA Upk+eOVGvlLxyvR/+q2eb3iVsgd4lp8vN/haCbdXvXLTK/u4G5eLXtOrNPIl334r74TMsq3KnWpQKy5jWy2pG1XEp/7IL80D2lq1
# DATA lt9qLwulsgDjsylp5SwyWMK1AF61tPqWsyTzMKjWWwsxLJVqp49hyS+nMayWzziGzeYZxLBRS2NYr51tDMv10uljWOYmcU6lXKFG
# DATA cuoYVsql8yvlqt84fQyrxer5lXK16Z9BDOuNMy7l44D0ZBDSID0ZzyyQXrNS9cvNLEhvHpvHV4J5kF630wyrKUivFlTDesOA9Nr1
# DATA Vofm6Aak1yTruNw4d5Aeb//Mr7PuC+U5Pt2X1kOLLLqMS8hvZGc9OhPYxoLLlvIemx6386VOuLeTCXmO0PdWSON6FOQk7vPO7zK7
# DATA vmXJm+F88+v3KmSerG26plbQ5jv7c8tW0hGMpzceZSx341jAEQPtC8fGsPwxl4AqyxzQ7IezwlNesEU8n6pN2dJAYVheiTqWV5Zv
# DATA h1p4RQGxJpvVmuWTiaobg13CZBVX283V0L20hHN2mayZRSzWNpVcqxopZ/f6wuGpAGr9ymlUWlDHm486CKCDADoIoIMAOgiggwA6
# DATA CKCDADoIoIMAOgiggwC+ZBBA1AU1Udxl6zQX4NBnDhK+4xzLsBWvS37w6bBdqS1R53/ZxY951JbrHIiIR+yq4U19pbh9XMyVcpVc
# DATA jfrIqDvfQ6rbdnb04+bu6/w6UxG3h7kI/Leh7vZ21RNWr7dzfbg2lwCQ0yNWGj/1HhklH+/eeKzfID0ZXVF27mPVndF/oNfZc4wR
# DATA jo5t73yRycnrfAhY24qcoTtzqRru3qAE8fFLGKM8b0fz43NwSEJBTn4qzB8Fzb2SguDtsDmXnYZ+sqXO+6GjSGvlLo26LCErp4yp
# DATA PgoD764cOkYSRtTBMubOJGzCFi+Qez9Sb98Ry3952RyRkkm8t9fPpCQXUTtHLZIkcaAf4/unpggUUDHe5Vqpbf+kDZ1HJHcnt5f5
# DATA 6S2aRFDFjmnICiljhu0DKTR+Db2t+JrfKF4rl4vX9wp7dC+MxZ/jhpts1G/j1EJOBSjb0HF5R98dPh7FQwi2Bf27wWB0P84+W/QX
# DATA n71SKNYQIUrIkIpoew+B6S9yN5T0oiGvbOJO9kBty6d4tL0sxDoVkxTgHclMFkwE3HEbH674zGyMu16Di5QTr3/5aeM618VdayKD
# DATA ks6Vi1iBEwAk3Cgx17Uv1ZyElfE1glFXhy/Sun9dVY0vdRvgKfAE2424CG/e2t2PhjSxKvCpcq6Xjye//KW6uB+2HkYT+yfpLW7t
# DATA THo0Tnu3x2Ou3XIk3RqnkT7OIqkHv/wl5oM3b1GEgv0gotkfZx/66QHGySWV+ZitKB5ZjUj6R2ko17/k2b6dJ1JGEuesebF4fF1E
# DATA j0SBB9KHcoq7FXohTdN026R+x0xll3R1fD4u6tO0LtPpocjMYzLk7VixpEBVKSwJEmv89IgJynqOs/Y1afUSjPjUzKFap2XjtGyW
# DATA adlkD1o7URsnarOpqM1KAfLzEru5jXUXHl2hNjEMbdkWLXzz7ATULkJlXEwBunwfH7xtFEdydRANp5PwKB1r/azpnMwFI7msVMPn
# DATA JaFlb4jShC6tk7DWx3wp2nxcF4rxB+iyOL9jFs6g0uEFtJ6sNHFxUgByfzZjzHqSlRPmRzZLecla8oanQEW+M5sR2oOTZoW5NU06
# DATA P+jPqVuvf5e/+bv8bDbjwdKx3lXa/F2lzLv4wfKx3lXe/F3lzLv4wcqx3lXZ/F2VBan1G9Vjvau6+buqmXfxg7Vjvau2+btqmXfx
# DATA g/Vjvau++bvqC/rvNxrmXVpfxbThlerq9vT1BRBT10OFIF20EpE12lDf91DQSjg6Q1M56cBkhMTsAdhknqQPILU0znR5EoKf88o5
# DATA r8rDUR0UrXDIQqoedhBw0AIUHhgSmBUxGqiW+0899K8MM7Bkv4y3PVWVomEK8watCIZBEGGK1Xh8PbANpMyffzEhB211U6f1Uyc3
# DATA U3oxZ0rHBbE+c1lQ3tyV7vM6D4SnJb95xtxOW7x0KaxzJU6WNQT55KFpqcJFgcz4GqzsJRBHfU7EAjeUN/fSnYPauBKvpZ4vy4kd
# DATA yh2aTENFEypJxtC6qRRagzGLXMExSsYQniaziuwr5p/y2ouItY5kGs9bu6DDiHk672rK4QFVUKlyI0/oqZCiPr3jEXYiChVoD2wy
# DATA lp+klzMjB7p8Wgz9+LkIs481I+e0Yy9SMv3ZWEqZaumMJWcsLTOWMl2VczO/9G7mlUbWs9dU1zWfqnPAstIH8AAM6T7ejJRqrI/G
# DATA aJqQAZ5rZHtTmh+zq3kcKg3sBXlvai5GAdxSBo/VFJ/r0JxjOWM1LIqom/toXNXNmEckKl2jr4xhM+52veBRHHV49XMYRwm7xMda
# DATA U1u6gxQ8niZMK7oVvHs0RHtdCk1E1BNeJ5WjxBh8+xKXhPcvIpADowVOPcu0lVCjn07EcGMZOTC/O5oIhxgXvPeUzrY3iNrjeNRj
# DATA B4zCx4VBm93yeJ5yALrV6L6We+JTd0/AtsZQqcHrTLkXTsSMSFLp536MjSwT0HxlA94oYKih1e1pgF7Bu4nMpKCj0UiBtxEEu+Su
# DATA e1jYxlVGbwdyl13mHs5IoC8eInc0+l3Szany9ultvDK+JnnvB7BrhFu8FxvVeVxlc4tKAmaxFLDGzlOpSyWfxIN4PI73lb63VH9e
# DATA JddFw1Xfk0wcYl9nPG1DA4Yx6OK7Sg/xpmkThruBplNRYeBTlOV16XmT5fnZM4YFngVATp8sOp6ChLAWxQJVivAxBqkJD2E9Mhls
# DATA w5LaJCYNbOolYhrS7V2cUEdTMOOgVAfgEAUTgBc9DBk+j5pH2TiQQmLyNFmWe6jKfZDoKTLTIQZmrCnFo2Q+kWJPHUUKel3qOa9c
# DATA IT6So5IL03mPMKLNg01mI63V6+a14xjD3Eqv8joncnahxJTCmsxL/cr8ylO+1pfX0i/SrEzjO9vX8HKJNJqUhSXMAm5EZ/s2XjC5
# DATA yyVrKusEnY7VCaOlnO1beekE+75XN8zsC69O+6f0xb+4s58UcUlv68TxOLH5lv82++Hw7wGkPPxn5k5+zYTLrw5/M/sfIErOns6+
# DATA XQRc/hsTLIGn/MqbfYd/GGb53ezp4d97jL786vAf6c83QrhUAdOLGGv5PQX+7ezPml7JYEy67TtQLr89/Cf67Y8OYXn55233ZKY1
# DATA jmEksSmMRaN4utebMCNHZKbV8NqPJlDXkFPEZiI2HWrbhUwpjHoBw1tlwGcLJpGZGzAoMAsDPoO6ll95j3dcUF8Y9b3PyGJkI8qR
# DATA LNM5nO4FLhpjubRgzg9oyfUyseaPupoK8ih7MyqrufWOqrkY3s6SZknGKgspqDVM2WtCTWLkSJYblNaZgyxvqq1VfWoeB/n9oP8w
# DATA JTWRWQ3eDvA/KlmwddsBjhvRKDuGPJvC6wQdjBAGGjUMQzLysQBP9fKA5waKgoTz86MFkuURNW+1WbKsOT0rouURiXA8SzfGn2aM
# DATA 1zDLkw7tL4Vr9sKG9fMZ1Tca1I8zpl/AkC71ckkOmAH9Gbaf8yBcLkmqR/NQ+sTsuUAtk0pyEcscr3MGyPaojXEWKebkLosyb3xW
# DATA D49jAQVK39TCujnHN+C4DTOovU3glhlHN6KkkmG0P9ndja1+3j7NsbEGLMoHiVABvQ+T1ISSkZ8sN+zy7lLMIhgCgiaMhry2ZGiX
# DATA sHYieYHyDKPQeCHrpoWGVL7VTkhj5CAis2G/F3IsAo9NE95g1w0d7dLRLh3t8hxpl5sMMRtNaTayiS/avD+JdX9q494hLx3y0iEv
# DATA HfLSIS8d8tIhLx3y0iEvHfLSIS8d8tIhLx3y0iEvHfLSIS8d8tIhLx3y0iEvHfLSIS8d8tIhLx3y0iEvHfLy0iAvS5VKUK2dFHnZ
# DATA CJut7nOEvFyy8nxc+GWl5FVqNY/yzfPLxb5frHp+vfhupd7w6o1+qVHyyo05riXd21rEYQ78ZtkrUUZX/XyD/m56zVq+Us37fr5E
# DATA 4Vd/8V7Fp7Ab1X6tnPeLda9R9/xSPV+lWyr5Mr2+mS9V8+X6XJlUw3qrs8gHLFO065/71WK+WvRKDd8rTirlhld8VG+8XSlnw6i1
# DATA G516aTGMRsWrVoqf50vFer5BkSpV8j7lBcWoipjmG/UjyJomcgscPb8hr2tHY8yW2lz8NY6E1+ai9aXmjgVUmIlvp9qoVConoOVx
# DATA /dW0PGkKFi2vVauGZX8DWl6tE2ZoeWG9U222UlpetVuDbW1oeeVWpVFKaXmNesX3w3On5XG1z683DNi7P+ebpqLC2csvrQC0bZBh
# DATA p0miF3FuKl8X/X/4Qy38+lFrCMuNnVXwNyuWR1P4bMiePHg8yF5lEbKXBnMMyJ52QK7MIzunVYYqjJ2qf7bHqMR2GhsDZhBbsY1A
# DATA j91qgau4mn2X5mvOzqo15sQROWGIdg4+5+BzDj7n4HMOPufgcw4+5+BzDj7n4HMOPufgcy8RfI7ThtMIeW3zUBpfWzegMYJIcojl
# DATA hpb2p56hj6E36O/e2O4v8J1Uind0R/YaBfP4U5nWfOzhw86VfraScc3fKXwWR0MK4BP6D3yo68a8/GRLHztP41KYPEa+frL1xsKJ
# DATA dBXAFXzWpKhbZoeCDlWDnzRbySmEu4PVaw5WuwPVL8mB6uPqhT/bg9bsl0xdaYs4on5GC3Mvjjs4W+yxn9Acs2WSBAJZo7P9rM9n
# DATA Pw9nFPnvM9ZqX3aQ/KxV25efy1+q377BMfnUT2v0w0MRqENpa9lJVTmMxsz9kKKQxIMQQjB8tFaqGp+AV+43JrKIbmD2fHl6cjwH
# DATA GWSyNdPGznNG6JnCAxx3u3BM6wPNonuIwKWq8SvmD58fR0R8oZrIgdwgtU6ejVjNszjNap53BpUzqJao0aUVygnWOMGak9pRK+21
# DATA 8xGy4T5dNwOypES7gjUwevEk3hsHo54lKv7MdNPOAGBJ4/IbSobGGr2OqVksxgACOUPBYjX268F8EIw4c6wxf5ny7ZmoFn/E8t7S
# DATA N1JthEIKer5zEC5+E7Y6v2johY8pH71keObywSxa/M4wmfaDiaiXH6jk7SOhI+rEux71d/3+ecgWT1lTaaK5M1PWAJ9rDWf73qoo
# DATA T0Piu+OJCL0e52j4O9t3Mf3xTjhOWIoJK1XMtxdZGGYb5YOIDPjpiBpkeMZq1PW0E52zoKk4A/BghQEiBvcZS0TPsSbTaZkEmXVM
# DATA 0kNaK8gbHBjzQ3obg6NMAZC2orpZDkoV5TE5sOuPakIHqfqUDGhy4ihZIS3VBmBR60pZulRQBWJxKe8eBL7DocfglWGbCkrLT3UV
# DATA 9YDyPmcUsmLVO2tJUyw8HWitJJ4RjaetFkTyuVyYSYxqEvcZXyzjgGgcjacQ8vJ0phkdL+XeDOUFZrE7ULqpm6EeX5zph2VQuAmI
# DATA m4AsTECyFqabgrgpSHYKsnJi8ay1NBWvg5kWvWDEsOEAMwxbHDsJle6eloKcE4tk1I5Wh1Too1AmM5bO48QWgMRY2d8HP2kquJB5
# DATA iUdpsVNqytR3USk8CpcoPW6qtsmpHd14k5c203i3DtLZEXOXW9Oo3zFafCoy7GhcdBurw6MWgF6jt2W1n4FV+KQsLGUB6R9TeLa5
# DATA wioCPWbFcM8mi7Oye4WGbispWQi4eq/ZQgCrVH1+VTZGqJdbd5ie1X7q1Zh72NTwwxo8xlhqNuo+ti1j5cidv50mqOoww1v8afWd
# DATA 7X40aHFE8WH1fdQxx9iURXfelo/pvVclbTfmMOXa1pTVeNvUxIiyxtDMlC42A0uzV2ekU8s5GHfM9JQ3P8hEVeVjNh/mwFy8k9p0
# DATA B7KzQCa2U7694j0cmGTMx9tkKpQjyzfuRsxq6oQME6LWWhYvwSBOJv0DBb/ET7ASjRQ7r9UIrysaTmQIDEUOE7skk16s9EQDgZ5r
# DATA 8VgGig+N1Cy1XJ4Wa/e2ksL0YJkp61Ad1LrYDKwdIwM/ojlxn3330bhN08U0CzFHpY4BKC67o1OzHHhKqFv4TG3RoZ7sFq8SsG3M
# DATA eythtg/iFh6h3i+UOk1F8TCRRTNFAeOyOIvsslrJMfOruTa/TJOTDPsAkp/ULvZCk1XwJvA92TwyCC7JyIL3EY2ZOY9V8iIywg6U
# DATA /0lBxKg7F0qc7FYRd5jmzNOwwRi3sHMWWWU6nmNmVH1tRqleTLLpbfhxxJyPhlat4ldThdinWCbsiAnGfbV6qn0zcCJgG1wArVpZ
# DATA 6eJpNn6G92/vIPUXhlgCxJ58IecCOMZ9HrdDSOoyuoJveqZtsnqMNvkuQHTo06jd5SnReYFcmdpmX6bmJtQ6lZHWylsYJAdY3NNE
# DATA OHqEbH6RHub8FFskAcbLmpE/ywrmlzavYe/GVMQ0RvbDA3YTpHWsT7+kFo7y7orDj2a31ATZE5caa8gQ6uHZYaUXUdWiqFhbUAfG
# DATA iZxY1VGyVsQFBRrhOGovzbfsQCx76+yB2FyRbLjxfqx3wWnlaTbB1O40OEVUSSpKtM7vwlEMsRfFAZGyxEbhBGheGyX23wUk5s3+
# DATA MHviMdYL9K8/H/6X2ZPZn2dPFzFi/8/s29l3+dmfAAA7/BUAZH8BLuzwa7r++9n39Pdv6e8fZr+b/eAdfiOhI+ingI49mf3p8Nez
# DATA 7w6/oX9/gzeBRUZvpjCeUAhPNJjsz7Mnjib2HFCgh7Lyg308baVSn1KgR2E8Yn4jA9Z5aKe2JwZiJ4byOXsbMdBYLmklhst3oY9O
# DATA hdX5DdSDRCIhz87jtVSxt2AuMbt9eOBwYrYPRXUEF00TyxbI+WLEoqG1hntb11L9yyJLbDjBIUDTx+KrjHTh+Cx5YsFEEAW9IKHh
# DATA FBYsWbpxt+twYpuW2pkzxW4F/TZWHUNZADtIAdXBgHfa8xJIn9dJvC6mEh5z4Vjuz6xygKQ7GIQ8+cVYwuuI0S9Cpm94nSicLMGI
# DATA HVnpVlsnmbb07BhiR6bAccTc6H4Wo7vmiR17UH8pFkUuakA/4/F848WQY43mFzSYS4208yDdbvXsm855oMTstIpjWO3g6MX0HBYf
# DATA sglFCkwsdWFhkWhN0t8Bg70/SoSqxEmbBMlDtVcFEYiGODmGY3wqSzZDiQFgJEP1I/C6FKypk5KdpNrIsN7WNgHgUzE22sEmwNpW
# DATA RAbCErtgCt2FaLLMHlDWAIOPYAdg9Sp5SIGZeERwjnNtovrVxy5t7CGbTsaRlFk8bIfjYeI4Yo4j5jhi58wR22ik2fAExobG8YUZ
# DATA +SfzPZ6Bie9oYo4m5mhijibmaGKOJuZoYo4m5mhijibmaGKOJuZoYo4m5mhijibmaGKOJuZoYo4m5mhijibmaGKOJuZoYo4m5mhi
# DATA jiZ2eWhi7WppkXS1KU2s262EjeeIJmYvOx8XI+ZXy165Wf88Xy7mfcqfejnvV2v9fAVYLf9z3y/nq55fKXl+seTVS/m6h7twh98A
# DATA BiybdZ1us1nvLhDGAPiqFJteid5RqXuVZr5JF0peo4Ygq14VGC/PR9hNvK7czAZbrTU6je4SMFe5aIG5Ss2qAXP5xWx9aFXqlXBJ
# DATA ANWKFUDZIns1FqtEZRkZrFQ/7vNWvpTLda9M+VCqeo08/eX7g1LFpzzykLlFzuLVCbFLke6sVKu9ar0xRzozDyyQzmon4JRxyzCc
# DATA Mm5kFqeM6lG9HmzAKQu65QynrFvq1Ns1i1PWrHXrKaes02hXWpWUU1Zq1Mq1+rlzykbh5EhKGcYXfd8GmC/LUVZmN1mhwctjGNJ2
# DATA FklgJmSNOcvMdCvVn3pV+lOqstMxg+aSHJUQVIQ3c6qpVBnHWslMd+feXqqwL5DdeHO2jXie1iC8dLpymfitGcIzt2kXmEN2OWSX
# DATA Q3Y5ZJdDdjlkl0N2OWSXQ3Y5ZJdDdjlk10uG7FIWh8Xh6gQHye57waRX6PZjmtjA7PtkC4exKPU/g0lzVV3j81G4KF9pmgVDlVoN
# DATA W5+fbN0c0QTvMVyUYf+AcuMKgr5CudKdilwYHw/rWjpX6qwVryKBlAWklj7MFajDWdAgQ5By7CbgQ9o4oGLOYInen6NsuWPHxz12
# DATA 7I4bv6jHjU+C17oEx5DZfaf9XespWyJgZeK99KjyEr7WZTm8/Fyd4TsP4Fb2uPUZk7bmKsNJEVuWIzU9RK5yOsWCQJ5RBOSV6gpn
# DATA V698402e4LOunNah4+oDodCh0puTg7Cm+uwH9EQr3sdp53Bv2od8n5adG0BONO5CDb8zHXMFDcYDLX2vzsTzu3UEbpJtHZHxy9tm
# DATA dRQ0JYyyp4tF0hZrcU7gJ/J4c4pYJlhq7XPaoGfHbQEnKlshXtwhm2w6bhnhyZfkqKcVhrOrnF21RqzNrlxO18XpuhzXoFqD2zof
# DATA vZe/Gcb76P5FcaAV7InGGiQ31MDmX7yc2BnQtXgFQu0A0dcy2vA80aerHw6htxAqGRbjFvO2H+7tzJGAhrwOlIJ2VBCmm9LfMzgk
# DATA SjR1ydCTGUQsb1ssoM+mnkW25IhxhL2c6Y8r5OzFDwGgjy3YMsIWVxrst4+Mr34+7Vf1hRTC1Sgui7MdY2zXsaO8JsLsKWFKE9zV
# DATA qY4NMuqIuKpHTVT19wwubG08/TWxnCMoqfUltFbldBE1cq7qFiUJlerGq7LXVMVTrTHaWr7pJeldokeSAhp/FbP1qgRxOgqUxWyy
# DATA 2rctfKT06RXiJUCzN/qAt+F6shswN2jWSgkfR6LiwsMdehztgvp8Sr0QtMqT6d5eyB5oACN4ZUJ1EPEYGAtAlVhVGqMwBzoEoKKv
# DATA aVzCQGPfuGp3EFAhU37K/ngqGujBQCE42DOMWChQwThNZCTvRF2WTpmI/hArO3tqK29o4iNy9JAm4mgsUSdKJYlYVhmeRkTGC0ZU
# DATA 5zDAbcp2ekGM3cwI5sxdZ+6uNHcXTBtn8TqLd7UJe0kUDm+x+h40i7sYZKIhy5gt5ztpvmwqBTgOBxEjOnKrVPfeFKbgwnDDwmZ7
# DATA 06gDnGE6MFJo1F47UwAIeXibN4Gz0IQFgUNzH43rhmmqfU881H/InACMZ+OYho5gosdctsMH1MCnMKGUHRDsjUONr1wcMpX+IYXU
# DATA oaHaJAeuqoWBk6UBIS7DnqOQNeG8YIIKTRG+blPbNRkyfMzbo/COCFADyvUVMwKReIsf8f4mxeDU/NyRZnhhI6eAQh6H43aE/Y4Z
# DATA CKpkOBcMi/ZZQoXKS1bw3gJni7tR9qYxtKsHm4vvYoAJiJVw170bTrif5WTAtAkmc/42HFwzkfX4cAPYJ+vSeFPLUZr+XifyI8za
# DATA NHtH9f1QmcyJ5p4GE+ERrD9SQfeTHNMxEkPt1EaXmEnvIzD0lAcwwdRGSx5ZxjwktWBph52oHUgJKnwmsnKhpluYs/AxjXn9g3Wp
# DATA fJ+PFBvzi/ElOp03eaenOiQyHefgSWaF8YEufp4+KlJOBPiJMl+HUOJT4p8WI42TlFWqLHj3wvAhU0LglmWeB/KSb1XVQitWZvgy
# DATA 7D8VbgjUFuEg1o7iIOFJbbA3jJMoWSBzsCF2lM73/Zg6Js7PtAviVnNsUjT7tPUYdCacaMvNrRoD3NvsxD4HMvR7qL56Hww11wBV
# DATA V/Tf9TTlHCjRtzLOcrRZKm+hy54DKfrdaMKzsjF1WxCCFCikYtZwzykCk+cAi77Tl3eig+TUpo2Lp1mdcwBF36QOSLd49FIdo6/L
# DATA RQpv0bhzxuzkF33+ZnFx6KlJYmNx/hUQnNn3syeHv5p9f/jPs2+9w6+AqKGv39Llp4e/WSTj/Bujbv6doTbZu2d/ZEqORz99Pfvt
# DATA 7NvDf1Kh/FdwcejaD4d/jyfoVb+hX/5ML/yjd/gPGdKOBdNxaJzngCzMYDajXSuMLHh+gfTIyTZU4QJ3udvaB5R7X1lUeyErBj+E
# DATA w1lwwhPNSmTIKA+iYAju9dcTcN4Ngy6/xeFvMnNMbu8XTb+xCuP80DeStLRb5LrT5XnY/K0YOcyNPNUb9w4mvcFZ4m54ky1Ne3qo
# DATA 8R2eEQC5x1sxcbvD3hxZYmfOu8EkN25hjsn1THussVNETYe5f+kH44Famkonn1EiruiFPdSin862rcwlqLSoF8O0jkwXOLgX8Dfr
# DATA 699q4yNtR88Ke7M+5o544wbtYwzaGmxzvLH65fAFX8w4fZbD9Eaj9OaD9PmP0VL9TKLNgHxxbeE8SDUmPUJITuYTovdfpJsY2J7o
# DATA xQMNg7HKRGa6NKBhsAs6nFCmoBsiRaIYy+14OhY2RTq+6oTLUXZ6CfKKg9+MW6Om+JkxODDOdT16m3E7oRs7036ot0TyEha8il4y
# DATA CttRmORM/FN2sXK09iNxvYbU2QbdcHKQcQWqdDBOlzHRjAJuS6KyCXKAGgeocYCaswfUHD1wbDTn2MR+vRj7+yTm92mtbwejcTAa
# DATA B6NxMBoHo3EwGgejcTAaB6NxMBoHo3EwGgejcTAaB6NxMBoHo3EwGgejcTAaB6NxMBoHo3EwGgejcTAaB6NxMJrLA6MpV8Jy56Qw
# DATA Gr9bfa5gNGa5+bgkmnKp4ZUrxR7jZ0oVz6+U3y5XS9nsaHcbxeoi/6RCCShX6j/3S+V5/kml2q40lvFPuJSywZSbTa9UKf1nv1ny
# DATA SqUi/al7Tf9zv9rwGp5fL3l+1ad3lb1Ss/x5ya/l/TKVIYg5lbxfo1vy9I1uqtBNPj1Q+c+lJj1a8soUQrnxuQ8vcsWr0D3lWiZd
# DATA lbDRrBUXATESoTyZ8Hnfbwz8CuULXlQrAs8zl9Z2s9MM2svSqtAzVIoRmR+KXVMpVlN2TaVZtCpwRb4cLKnNnXZYa3dPwI7himzY
# DATA MdwmLHZMpVQPquUj2TGtbqdby7BjKD6Ndstix5RrTQ5I2DHUSTSD0GLHVKutcuXc2TF9agVHwmPgNPoyvdVQXiyOi0rdomOPnXsl
# DATA +rfxU9vcrrP5kAZ5NJLG5s3wZjvZW7wsFsZ1VViyfkoWloelSq8mfzKhecqiMUAZHkVN758h10gRz6WYwoRl5FXlj3GNSrIbMK5s
# DATA f45vrfGoIOqUYT79Uf9qC5OtVx4QV9JqNijLbNZl59hLM2JlQA5q46A2DmrjoDYOauOgNg5q46A2DmrjoDYOauOgNi8Z1EYbhFra
# DATA Z2vntXWjGcNvdK/Ppy7UYzn0gUu7Vk+lzKpUuzci3Xvtskm8cx3t/JOtW6maFw6rWHIuQ8phpemC6WuWWWNOPrhzw+7csHXyxZ0e
# DATA dqeHjzo9vFJr8lxOFb+OmguluTRwc7L4mepPnIFeOrTm8Ob9MHzIJxylzZ5Qay4dW85ObS4M+0qVuyWrJJQhWn1QObrPQXZOnzdW
# DATA 4LYRlWpnDO05j+ZIYf/gHDTn3hniUPNEethEKWXDXu6mAtXnID53n11fKo1kgqjenOoEjR15qF93zkF37q4cJYYPkEw5lWQDFziX
# DATA cmXtufdx1jowAnRoeTLCwWQh8xJ7oabj8IzV55QHxkjHp5qMGWWA9HCrTog5NUsZhi5gkulBLIn6VBReJOAhoTp3WJ97o0KqrtkZ
# DATA H+iMTlENQX8f3MJByBLyuAULVWRo9PsF792oa5pDDriH/mJbVCqqQ0Rl7PXox3GIBav+gTzJ3ct+kEh0NFFIqdVyHRSVdzQ2eHNF
# DATA u5omFVhif6QCoNZB0ZT60oNvcKxOxEMnkx7t0pCySjJA54o+7k/d5BAn33mbAY0nLAVAI/W8xM/cSHU3xHFAdYpbJq1yh4w7R8vG
# DATA P+cnjx1y0tnvqf3uLPYXzmI/LlLyGeoA8WK+WYhez5F8M2L5cwVHgej50OO9vGsgkhcsH3Tp5TTOgw+ZihydNRzSloM6KRnS2qSg
# DATA p013cazKVAeZ+LFwihKeKs0VJHY1SCmq3Y0gNr4+lodBA8AWOg1tvOn1p4NoGE9pimhsoiFV8hgiNqOw34e0O8bQnlJcJ/trWPA+
# DATA aIncPhkm2HQNLaUemaQKc8A8G/12OxpvwUDjuzgxOhbvwy6iICh2VHmp1lhmF5t8fH4k5G0IBwm01IOEJdSlhWiN5wEkrMfr3s9u
# DATA aC/z7rekBSVkXia8FF3w3ouTibb/RFyI2T861teRQdK+wF6C8g3117ANIGxP3QhVdZYNmY/Jiy4SY/UMzlZztpo9Mjhn68vrbF3N
# DATA nHyWEo7v8WKlrs9KgI2PXltQSkjrMRzhEbTbpP2kzpscuxEYMMlONO04LHh3UjFAnMIRlTaD9uEyZKdBYOkHsk+TfQfdqO0lNN1v
# DATA G89Ki7eSpZqBorm4oQYkp1gcH2njl7U+xGQYjMeaJ8SHS/AeeH2WGInqjOMi7VKtc6OS8iflJ1OeLP1jCkQ0VzjHgR0JORx5Wrmf
# DATA 4n7fSsFSAqRZPOdqIp9flS0B6uXWHaajtJ96NeYOM3XfYfUZI2a/r5dGI/hDY2XNzd9OdgO3qnh/9T17bPYwMos/rb6zxXYaa2SP
# DATA xUrRd16VVKX5IOOx9hbKCrTt58PQsMZVuNZmtDyfwbhjnPC84C/ueJWDVg7MgaR4Z7Bp/bKUzlVoPOWcuGkSMB9jycsRG2y3IOIY
# DATA jSFkinqfmq2w1/JKkzMnEqN5zMy0BikNY4O4E7IffwJ7FoaftuAEpWQ7E+GANFKdIQsNaSN74v2CBtyC7V/d0JfqmW1ybGlkk2Ky
# DATA RkuYAfCK5W5uRPSM5XSdt2WPVTxp5TtmCd1bXUK6Gksh3RuxDzZbQtSMuSMRjzuwL9DK7JH9I27QwJO6rqx+ix1o1kDwvKyCiNRq
# DATA DPVRTDlQutjBqKyU05eNnYLLXzB3Ni2YO8G4z6KyQX+gC+Ze3GUY65BGNdZM3cckj0bQvezcrODdfBRHmBlT3hu3fs52fXOpjKh/
# DATA weSso2aJmB6eujzsiF9YeaR97zHL469Xl4fuxaU8/poMloWObNpuT/usJotFQHWSUDUOPVlVLD3qpXglAeexacgoeG9T6zrIURGS
# DATA GRJHfVE5HnAvFg8GIv9MxsVAWGL0U4QcNOvFpy+oNEWXv5jublpMd6et1nx/9jqLWKveLBx+Fh+kPZgW4yp4H0U03e1MqaPfk6Uo
# DATA I5+sV4VSCw9MbcqrdjAVOt6py8KO9uXvxN7ctBN7PRp3eMfAEA4gahxDq/H0RPG6Nx1EnTwWClliXJUHjzoJG/aQFprAMv8o0Fzq
# DATA dJ3f5u2hhE1vRyGR8aS2TUALGe6hU5fTYoJOVFpZ+0+2Mdr2n7kieX/j/VhvONQa3GLyi8XNS/8MtQxoxoLs0KWsFk7Ph4n2XHu8
# DATA UhZa0ovDDArt/5r9++E3s98e/hqsMmDM6PPXs29nv599T3//lvFof/QYdvZ09qfDXy+C0f6VMWpPZn+iZ3/n0V8c4OxpjkKc/YG+
# DATA MfqM/vfD7FvzEpukRjf9efYtPimO2u9BRcP75b0/zP5y+M+OivYcQLnNNgfe8hpP9jV21ZC5IV4s5NUcz4x4m1UIE0+zAAANhTuB
# DATA ZWSoAxA4AzrQEegGiuhK9Xg84T1jeK4rS1jGKQBPx1pyGpTl0RTEznf4NNvXx13ERdPT5gvk/BBqNFoE/XgvRXzxDkN++TyH+2o3
# DATA SrvpN6OJhe84O4YaTGl1bgM1NJYRnLPB4dOOLq0z56e9Jxhwr0XGBXZ00by/R+OOmV7mtJGVxDgMhYyEIYtkortTe1oxv1Gk8cdQ
# DATA SQnTzol1vnJkU8ly5DhkzyITZvUxgQEVkeA1MFhNFthq6+vlaiNmrpU9K8Da+ug7wJob/894/NcQthMM+y/F8t7FDPlnPuJvNOAf
# DATA Y7w//+FeKmI26WaUv1zN5zy4bdmE8yDJGWKgYybVrQOElJMzjOOpvEriOhGgUzIIsPBllt486ZdaYQKXVjjG0iQnmgbq9NiCil4n
# DATA 6hq2GyX7wFMkkw2ZbWNlrvG2GhxZIYOC/RJh+yHGJoUm4zom3Cs+Ncw7gYQ2FyW8hyqZCI2Ll2bDZCKmAvIltRyuK4oZ6FmTKYUw
# DATA CIbTLj6PbSNBeV7hJ2CbZnyQj4cO2eaQbQ7Zdo7Itg1Gl40mOpuYxBdo15/ErD+tVe/AbQ7c5sBtDtzmwG0O3ObAbQ7c5sBtDtzm
# DATA wG0O3ObAbQ7c5sBtDtzmwG0O3ObAbQ7c5sBtDtzmwG0O3ObAbQ7c5sBtDtx2acBtfrXcLhdPCm6rdmth9zkCt2XXnI9LbyNb1StX
# DATA Gp/XqvlyzWuU83651Kd/SiWvUfX8Iv1S9vwSfarlS+V+relVa16z6JXqn5crdNUrV71K6W3fb36eb+TLda/k56tzWRo2u6VOaw56
# DATA 5tcrtXJlGfSsuVhypaJXKVZ71XrpUbn2Nn3NvsCElaWwlSgFpVrVq/t5vzHIV+pepeHVi3m/Tl8qXqXm1Rr0ZeOI+eWFmFV9QOLq
# DATA n+fLVKh55EXtPQoAse2X6UKGFsc7ObMvC7v12grMnarA7WjMJ+weS6Uvpeg3v84gOVY1qGVbgAmWAoBh48nTRWStJw83Gtlq3+3y
# DATA d93/shwqi7+WG1RvKIxjYuO4GWlsnLRICxsXVhuVajWLjaObKqVaBhs3B5ITbFyz00yxcZV2rVqtp9i4Trvd6qbYuGan3CyG546N
# DATA Q/s7GhtX1kaBmAT6mRX8OCRzzr9Y/alXoT9l+lOr/tQOYo4X986AphKTHLYCI77e+6zYQV/tmNvTpGqxeH3emSfunlzj0X6OV8lW
# DATA rIipaABeNfpi06WCQsXKC688zgbj6f0UGYPEzJewq1q7+LSXM8u0U5lUoj9+VZv87CuKJmRhtTMgO+3Dpn65tICfK67my5ncz9k5
# DATA sMYUOSKBbCU4jpzjyDmOnOPIOY6c48g5jpzjyDmOnOPIOY6c48i9ZBw5ZXFkO4BoSOHvwt77ZEvaHCX8inyHIgxnA5uYn2zdD8ZQ
# DATA oeVHPLkZzesKX6Bq8SY20237O1coN9qDwif03/CmdUr89ofZY3j88HvBpFfgGfo2h/Mzv1BFCOnxviWHxlPlW0hxmW5fo+bSYyvu
# DATA ELU7RL3JIWr7aJM7S+3OUq/RS362Z6zlaHBOn/VdctL6rjkXKHUkl1VWM4d65cCqEmThs8Swo/eVDrOc5A1ZZT89PDkKDjCZlsOT
# DATA 0FoZWicnN9ZAflNUj1vCiOqAQIVXB6ZDR0fgdI830T1uB8k0ULJp+LT6TnSplLW49SP5uPpe6mA7ccwZ/YF8fB4UkNO8OKYI4q3V
# DATA Iog6V0UEkYyy8UEHOkTB8FGQpAqIODlJzQsK4u2Y3SbT0QjnnrHRAIfRvLHIQibAc8hhdvaCUVMLCx616ghHh+d0dHg87IwPcl4Y
# DATA JAfcUE6veziXhguTqLTq39kphpqarHSqYTuMpzAj07JpT5Me1dyQRXJxBl2OUAciV81mTmpEwKqEXSIYBhRUD9w7dBGpMrXSc+Dj
# DATA 4VPUD/hLW5p5cip16jQBz0HBfLRxwdylqp6HW+UAGuCWcigfbM5RiYxCbj3cbHQDYZAMCo76IzQcrRuKc4RQrIJieDhi2xAZbqlp
# DATA iOAA1rZkfIv6vXjK0qOn13fNJOXCSunEndu7m3Zu70XYOQMNj+nYUkamCQrN+bArcBKPdNPpRuMBxEmnI08VTDxmCTb+VdRL9ilR
# DATA 47gl3d04xFfWDZsOe2RUQd3AlvE4TZFkYn5hJWINkscskvuri8QMt1Im98dB1Be9lIDMGlMo9H0C4wT2Wyw53KFpD4w8VE1DwxwH
# DATA qjkozWrAhLXSTKokkYq9iQhL/0DU3k5dMNnoX/62cm/TtvKRzElpghqNqAqbgkHthuVMU3fZIgTDmodxno5C1WOU8HiPaT54tNiY
# DATA q5BZiWiGK5HwCYtao3ThOT11UczF+OXVOn4R5ET048675bxbm3i37CrmvFvOu7WxF2ulE+x8vFssvGUAeIG3F8ciiqd9W5dWv3ad
# DATA 7wtHGjzbA7bg1BK6KTaMqH3I+lrG26SWZxjNNMT+e56oqoXS7fZgR7m9dMOUSSlKUUI1z5uuLL1iXD8l3l07Rs+NXmwQsYFU4m3V
# DATA g4C3vOqNvOGIt14X/NUOMl5BQi2PVbmOjGpZ1k+mbjQx0w8uuKZ8ReiF3dO55vlee7Daj+UXquxAoMCicEx3F6qZ+xd8WcrCMo5C
# DATA 2XRDQdzW8oVzvaxlJqH8KAp8uEinSnZf2aZLekmaeCTm2YjGw4lsSL8qQZzSABIjBYOR1d5sNcv7Y3G/CjEW/cCCSnSf9RqH2kub
# DATA kxkD23DsFQn2gkh2XWFLvGCkaPZQ8AzkLq2nBY8LLceDnwVkYfHKNEjoVSbaOsbrYE2NoqFgrBAmWcRGghALiqyghkNjkHRsHUjz
# DATA FGG+AAqU9ipiMt0Dv5Z3CqRrmGraOtQSlKxXmcpOTtlCPfDMdgG9J27ENozGyyKrX3jDMx1qnOnpTM9NTE9na764tuZK6/ASqlXz
# DATA iQ5zumDRDOtbZuhbMDs5VqCQj0NZJky0FZo+xLJL3PlePnXryy/5yn/LOZ0br1IPOt+w9LFAhGuOcDXkhJ91ZlEuBH3+Ni/CPX9c
# DATA T5ppO8ZkQd51MGyL+W30r258sHDaj3fwUSEuiJtbT/EXTssGwuLpsRVtj83BwfeDA56+QM/ZGGa3eMlOJkdDsygIf+IehTQ6kOVF
# DATA mTuBRjgKHvHcpeDd5eWsibag1D3KPkOthMtYnHFs8MyvdQVYDycrTdM6NqoE85Xp9uNRH6Em0WNsXZdlSKneFw73uHDjKcWUUYV6
# DATA FPb3ptRd2LCyfzv85vBXjCUDQewpf/4T0GWMDfsdiGL45fCbRUrZ/25+/Hr23ewpUGR/4Qu/O/xm9idcynmzP8yeMIrsV/iOG/h1
# DATA h/9IfwAi+y29DiCzp/TzE0aZfUcBfI/fDr+iYL4DrOzwK4/CeEIX/hEXgUZz7LLnwjpE2njqBX8Iy5Xr2nsNRNJg/BCrfMEwzMHt
# DATA QbPSMc8dR4FMfzDI0AwVR6V5DQl6Gd50yIGxNvk06jMblVp0wLs5aWIZTASSGmKrPnVma6llApMOZaB00DLbVrQ6jItGl82VyvmR
# DATA yzqRnMNMzJ1vqCtcURfoZRj3zJ1U6aQmjs8YXsbz/CjhDQhoDrwzTEfVEcw2K7Uzp5jpzqYb8XNBX5xKSbsXdqayTaQv7HhIfjDI
# DATA mXsxj9VePb+aH0RD2NpBnyo39pFc155eRmeIFTYOKWABKURDdMFiBirLSNpk3+CbN62aq02cbFN7VviytZF39DJnAZyZBaC5Zccf
# DATA +F8KB9FFDvpnPeZvNOQfc8Q/9wFf6mMm8Ta97FI0n/PglmVS7IUyR0/EI8UUbi/uZvftcTZMehTLPV43QaOLsE/TWEaMOBoEI064
# DATA vBZ9lJwboNoJ6hKWWjQySfZr8ogr9d4z4mzJhtgyzjlVKTzKjileJwM+gCDiLtvXhgEVQYJYeh0c+MHLHw7jfTkd0VGbS4GNGoVc
# DATA 1L14Ogb7ixlUUSvqI6tg3TFohcYjxk3BWBANBMZzmTMECuQ0jJfDpxzHzHHMHMfsHDlmG440G015NrCPL87EP4mFf0oD34HMHMjM
# DATA gcwcyMyBzBzIzIHMHMjMgcwcyMyBzBzIzIHMHMjMgcwcyMyBzBzIzIHMHMjMgcwcyMyBzBzIzIHMHMjMgcwcyOzSgMxKjUq1Xjop
# DATA yKzbDbrF5whklllxPi7HrEZ5Uqz0arXGo3Kz8nZtHkFWCmvt7mJOFn3Kykqv2qjz5zIgY+pzhTKWPzcank85XK4UB36jmKd/1Wdf
# DATA f56DelHOd7qlZVCvUmMhCqUqRaFY+tyvFz3fB4LNK/nFiQ+3ceMofFi9GtTbS99UrS3g0Px6FVwyr1zKNyueX6sAguZXKeP8MpPf
# DATA Ks0jXtcu11rLaWUWRC2P6UAAgX6p0V5zCciM4pKCzChSBmQmOLa0BVTK3Xpp4/ytLXlVqVhPX1X2/XN8VVmIbPKqUq1+jq+qluxU
# DATA NYrn+Koao+h0qspnnIHHgspxl6ahctI7WlC5SqlWbnSyULl5hNxSqFzoh/VONYXKVTu1sFE2ULl2rR22Lahcmd7bqJ07VE52F+Zl
# DATA mUEPc2WeQXh6dcrYLg0x/+xn5qFwb4XUmUdBbpH+VllGf4P/s/5oP1cT/6cKeRBsBnkr1Ne5NfX0LA10foHENu91+Sx4NlXJZMJh
# DATA cYsVrq+ftBrUgXWyTq/j2WEeu2uxVLUaDGdl1Rp7biHO2WnROVqHjjHnGHOOMecYc44x5xhzjjHnGHOOMecYc44x5xhzLxljDnUh
# DATA mtAMfxxAi50q2HWDndu98YWZk4ySXa4n0kvx+WVc/dRq+dLwd2+YZh91t3/Ej6qGu/OF4tJp5SKIocqZL0YcjbirFuPy+pfy6s5U
# DATA 1p537YB+Jrg7XEoReMylkyUd+968v/Mzv3rFryI6OrQbEkBrSvNFFKqJGcvNsgLtMAw7CXh3+hlA8kSGIDHaS91wXzqQkZzKE7Ev
# DATA usQnGDPJQUbjFOOuNuvHeLFklSw+bfOEbqcgiw/b20HuUS6iQgiuKEP70c7PtiNqGsXXasVr/k6uiE1f3Oqx/rQ72L2xPbix61cq
# DATA xdc+2XqfqiQfseRQkUHK8OF86vZjmrMOrtaKOz8tVXZoBtZhPavtUu6TrSLu5sf0M4Of0o2LN11Pa45kOWrAdsKxVlUHzqNdjt82
# DATA Us+owf/46l+Qscl1XLmyu6wwt6NXs4X4ml+9VtS5yaFe/3Kn8FkcDelZBhdKpNXHK0te2Y2GUdJToqh+VRcmTsuKw0UAiB8OoTIh
# DATA OAA8z9DD7bkKk9e1YseuFtR4uB6ZbNmhSF7nAqeSyOtZBT3/2jqTkVseGk8azhcYB8kYUoeOtXKGFrfQIWu2oq50Zt5Fgevz0IXJ
# DATA Y/QzVhwl7Hs6TP0QDbgIy2Aa9UE0pxThlCLWK0VYxxSdXoTTizi2XsRKndJz0ZG4M52kDYB3bWlNTxnZjajEZZQxuggdezFWRMZ9
# DATA LFbMnHI9LqW69fp+03mZC0bovdi8phbMlXD9Cj16NeCyIv0EJ8uZh2SEvbfVyHuUkr4JxkQpvZIq6VeKy6T0y7aUfr1UtLX0/epq
# DATA KX3LoEH0OeI0MaFZFVerrJx+5mYr3+wgFtTyOWY3ykVtf6zW1a9wPCvVo++scZi1JWEuaO/rA4yUbj6IeEMZxcIMQsuhW+UXlTMp
# DATA EwqTBk5Ttty042M+EzLl9F46nvFQKBOQG9bluQI5m9fexbjJLd5+a3r1fF4qBx89GmjH1E1k3pz9KcV7puWyko4gPZnCBDy/SIR3
# DATA 4d8TqRtlrGhL3lbOMBozHZrQWXZ/ppNnMwjCH5lblAAvVWHWnoHkDOtpMNyAxRw0g2CVBk1WdMamgi3yv5ZzwiQDM/MHjIR6hYJ9
# DATA W3oIsiFgR/INnn9xi6yF4eYlbl5yxLwkY3+6qYmbmhw943imEncY41HBdSSQOf1U5e5NMxER4AFrPpm2RqUXJCxyBcEp1hwzIlQ5
# DATA UU4bBOK4NEJoWqxhfnIxh17ANhsb+y08WtsAE77mRyI8FwphFq5StG9KDFXoxExpmNFF2ZN8PkU09/i3aXJAY+6QmV6UQOkscgpC
# DATA JNMjPdAykJ67i+ShDnTUiyfx3jgY8VA9CmFIK3nfaMzSY5LE7LA3CRir/F48FmVdNdbNw00FkWxZfpJaMUcsHBp3ZOjb9hUGGdsE
# DATA VccmvnusTu0DRQ59uJvCTxOsRC+w8aLwkIMwwFJr8O2ti33UYatubeTnjUdJgUEKCEQ4MQRhqPhPDOi5zYJwCn+hNYlTZT1h2Wa1
# DATA 91SxtNBlC5/A6rUDqb9r0nQTO+yHMcit88kSMyHLjV1QVTQVmczCO3DvqzcjX8ls64Hgq5ANkgX8A4C9iDzWktss2wajJodKNJSk
# DATA gHkH7208TVR+qIAjyoebj+Kow5LUrNIGgIJkKQ1QMRNjB5BaG/FJN96dsnxKz7H+G6GJKAe4TMp0nLGgnhGujrsyC4MO3WAQd6Rx
# DATA o/D4sikrTx+ei7td+NR12WkNaynDnDeatshCsZ5j/TluhEEHFpA35joslZXGLoYX8ys9kNhp0CFLO6E2uS6J94AGV3CvCQYRK4kg
# DATA lMkLqWeIoO1F3R2ldUTPd6f9/oHiraiYshsn4Yoq6R5kSIWsLCh9wn4vVuqI1EFiJygV8biHdigFhj5+HlErhumLZ087WpizpTdW
# DATA g3am8wttOh+XFfaM1aHtPf/rYWH3MRJo2CUbVVLf19PCLo+a9HMhqXoUQSLd969ZXmcJFcsqZJ81U2xecXwpUky531jNG4XKu9DI
# DATA CJIakYhZE/dtd2g40p3YjfdZu0S4YjRVYX1imTTR++h33PNmlFrO6D0gmT2EXS40Mqo36b0yM4FNK7vTY1h4EaTIDtRNV+P+quYp
# DATA 9jLsXFRfnloEyxyMazEhcMUakvOC/jgsMJYhHo1Ro5PQNDNRcA7MdFW22ZBhP8BdZOdmvK1kc0O02NZCZ0ubp5CSU1MWJdcG7sI6
# DATA 24Kt96JZeSnWbD9sKfFrm2r2v82+nf17/vDvZz8wZezp7PvZ75guRp8O/+7wq9kTmzB2+A2uLALO/m9cnv2WHv6WEWXfevTlCV18
# DATA Spe/B5ls9luP7/kDM87+Se47/I0CmT0BSY1e8A39+xsFMuP4PEGcDv8BDDTmnf1u9gP9QPf/0bHNnhdbVho5Gp4WX+clK0PexDoQ
# DATA zeFEXZwnbzEFN0GrRxyplX8IlUVmyIv3KH7EXp5gnHqVLBIimsdalNnb89FwODPbpk07ioummS0pmPMjmolPJVl4ubo+f7vsIDB3
# DATA 3w0TGoHaMmBzIZ0x2kzcS6LnD9eKLPwxtcCBzTYqvDPnmt30LL3zdGZgagAvGkNIZ9pnCkfrAH/jNIVyz4F6IhEUO+fWnQ/pftE0
# DATA z2lOhd7vYiAmbP88ArzYo4v9BZ7ZhjVztY2z2OyeFd1sw6Q4zpmzBk5qDWis2cmMgJfCqXWBBsB5jP8bDf/HG/0vcPCX+rmQExbq
# DATA 7Jm0oPMgmy0kkulmlFXJYrTAOJNlZY+qJ2rqNQE95by379+/cy+nDpaqlWEuGd4zOib7gVd2OBkYoeGUSGlKY1WW2vOg81SPuZvi
# DATA zUxV8CivoQyWNQCQsqgNzFlqBGQBZ6Nx2IFvJGsU2MZAjpspOgsPBsawrcwDtgrAoRLzUJBTHP+EXpPSzdipkhwkfJRS3dNyfDPH
# DATA N3N8s3Plm2021mw08TmWgXyxFv9JDP4zs/cd9sxhzxz2zGHPHPbMYc8c9sxhzxz2zGHPHPbMYc8c9sxhzxz2zGHPHPbMYc8c9sxh
# DATA zxz2zGHPHPbMYc8c9sxhzxz2zGHPLg/2rFlp1monxZ6Vu/Vu6znCni2sP2+EPuPMVZnHlDChbVVKmcNifq2UzfWysJwk2xuZjOs0
# DATA wmrYncM3lRvVqqC65vFNFcliKx7ybomHsK/SeJTnD62V0mhU5rF1y3hhNYsX5jcbhkGVIaT9pNJp+PXyYs1pVKjqNHpS56zkBbVW
# DATA sx0s5aetS15JSGnnlLySRfPaOHn00JklryyMr3NKXlk9fazk0UOnSl65VLoUjaRcbpxfIynX/FM0knKjeOpGYifvzBtJJnnHbiRI
# DATA 3mkbiZ28M28kmeQdu5EgeadtJFW/cSkaSbVcOb9GQrE4RSOp1munbiR28s68kWSSd+xGguSdtpHYyTvzRpJJ3rEbCZJ3skZiA1uL
# DATA Da9SrT6q1HrlZuVRvlIb5P1mzavUHpWPAqiubgQnoWGypWtomGw0WzTMcqtWalRPQsMshkHXt2iY5VrYqBgaZqvd7nTaFg3Tr8rP
# DATA 50vDVJt5ZXZnOXvUspvhY/KEnUx026nW5DX2JdsmMqFi/rp4z/xWhcUlswYvmRUa2Coji2aZUNWC+dqQa7x6ln1MzwKXbzZM76bZ
# DATA 5N44GGTW6I5KrnpmyfL84g16pX4hzxfvTr2Iq3ZIyot8KSJxBSwEgqWGRdSnqnbZ5YJmswkPzPHgnewxWpIqdhsu+J4Xtwut5H46
# DATA WqejdTpap6N1Olqno3U6WqejdTpap6N1Olqno3U6WucZ0DoX0Zx7UUsBFLE6B9NTwTE1g4quXPWLlUa1XruembOox/jwMB7TiEMy
# DATA zKcjXLni48lS5bpiY95Wx9ihHzCc9PoHhnPFiESKCdWrN7G/f7vEWMS3otcFqfguzpnLKeVRf5p4EGz21Iv4WRWlVc/f9ErVn5q3
# DATA pUI7Mi+lPHgUMqpzm+LwM6zx7ywLyWYZWudMnSCME4TJCMIsHjp26jBOHebk6jArlZTPUzVGd9aQg5D2guJiJQdstOGdN5aEzOXR
# DATA MbsIoKEMlQz6kIGMVTj46hEgQf1kpptPMsg2uBGWggR9iyPINxX1nQYnuJomaIZzsATVZ4TNgiUjDIo6Cd7230SvHwVEtIIzSbGv
# DATA mdRUj05L6RjJEGsDPQC8omISbL93dHz1cyay5oIV080yfcOYajuI2ymEEiE5ktot1HWNovCo6pIGkoIn00sm6vWjYl5bE+uVkD/T
# DATA BegpE4+HqpCfe+jfMtKfsRBD0/uhZ6I6JiwPbh4dI68D24CLNBjwHICXZ1gQRs012zSpYrVohppgbyRNb3Lefo8qHxmH473QCk3l
# DATA brdLfW1rOoZvA8/R5GocQqEpmmiBH+WvlplHwrLcrMREVepADGTWwbTrWcG7FQ/YLUZdX06J9Qw7Rv8pFV1Sk7mOPBGMlS5Sasuk
# DATA kNkBxWs6Zt+qEh/agBr4oinFOOaJmwismAg4m/+lsPmPSzq5LEqR9k6J9ciTtyIeMUUtkdejIRI3ZNUealuDcC375NnJSz5f6mpH
# DATA qUvP7fE4D/DJooDmWcNPlumQLgWgZMpOb4mRirwM8Pcm7HltIiy9g1U9197xupjWxtA4pty3Iv8xrjJiwUGARETjM5hImStzcxMc
# DATA 5r102q3xim/ff+/dnHfr3r2cGoelvfCwoLTcAbGUeZEILY6gEhpoJVVWaqRSMLKfUZLOGzTYjht4NMGwvYaoeE86A9nwth4WedOK
# DATA hKrEOkU3oQQ6VPKoHDtOECWsE4LmFw7bUAQdhhQ/pceao9pL1bWnl9lEnjWryroWzZntQI6IuhacFWtaR1vBFNngVgcMQ/FnCIwU
# DATA Zr9o37MBPT5QkpgqlgXvjubUIOa8OqY7ssDrBlF/Ol5Hs7wrwWDhahXP8iWywO3+2tngzgZfaoOrSuI88c4Tn7HuVhrvl0e/nes0
# DATA RuoU5xx44ik0Hnjx1UQJNu7FPEhmxce1C32efjYdASdY8H6OPeIHBtFCd3SmbYjIDDAWG2lj429nojHbOxsLuae6BdI88fXGq9rw
# DATA u4dj3tywoV+RKAC2zDhUX/DqVWMlTqT3nozxUYS58aq2OOvJ3hjHNAZTw+4tveFDGdO7oDavuOUjmGxIpWhxs9g0br2Kd17V75fB
# DATA aD4aylBVBpyxePhNnRtvqM2JXINzHoaVLvX9MZUZYz+pqk06fKcaI3KeDMY5LbUNzh0wxUlPwu2oaK2Ix3vBkOpUx7YFTWRuphL4
# DATA c79LFGzTzdhfVKLjEOLdvHigLa+jI/LzaDyZQlGdpcStOKgCZjOPaytLynOfMo77JjIfjFhRxdxAlTycsEr6iAdPyqB+X1f1xIrP
# DATA VVVQV1WlW8GlX4/9vqftvDTvxeQLOgMa9PUsJ2X7aCVxRWpPevG03+F2KebsEJYfNp5jaiXq6lLABY/tS7KA+/HBgIMg+xw86wDi
# DATA 8JYMPVj0n8UtHjiVxPx0yCxEFdI6IPgw3ld65dp0DiY9Hf2PxixnT/XeY3ETcXbzeov2G7PTmaxxCibQ3mb0UtTZ8T34gRmpqY0L
# DATA JBQgi/p2nhiBVD+Eg52G83Co7+0o1mO6NrguMe+JK1qlJxDxfPjVjXtfedYRMb2ekXIVemF/pPozWfC0+iKWwaeBMs5AFUZh8BAl
# DATA LD0m6h7WLDvhAC+wZ1gKrEChyHyQsfBoBfbUTNkxNvjcrH+ifkaDDRniL5Zt/+WXn375yXDrlb960f+jrA/7D9BhRMMpoKqjgzN/
# DATA B9Yua5XKX6l147l//WK1WvqrYvrfXxV9v16s/ZVXvIgMmKLN0ev/6uX878c//vHdqRAi2tSBRB0eZ1ApthLei5xn7EdaQbxb775D
# DATA vQYvc1L7jvsdXsKnBwoU1isilUK27R4fttHfPyP7UH+Ok1d49EKn349anrp8h77qW8bmwWTaUv4ZfQVHsjAc6O9TMl1eeeWjuzfv
# DATA 3Ll9Fxuot7a2XuEzNq+oDZZd2VfNzqZtmkx2wmvdZGuHdzPiZMgWGHxXqVe8Cqrv1XY/ohnM1vVXZKt1NykgH+Dmu3cwbG/joZy3
# DATA RfP1xpa1A3WLnUJ5hJ5Pc2trZ0f7lwrh42iy7e9cf2V+32c2anyO7IF6iN5AveP+kN+cBhS2kVs572MVmeXv/jT3iud5X0zkFMk1
# DATA n7c75AbB49enXex99GvlRiX3kKzMe9HeMOhf27r3zlt/8867727lkkkniq99vEXXaXjYym2NohH+Ud8//XJHZY/amBqOxzT0/PKX
# DATA eqNqwgHaF3ixXDa+rs4S2UO8mzmtpZ/vYCyYxOpYhcp/HQ1+8DUuqAN+CQ5G4fU/ksNDhSi5F3TDd8gu2sMhBdxeQH7dwkr2Du6c
# DATA u+a96hWXXb7Bp22WpkFfUXHdhyGzreI7/0a6Pz21NR+U9+UrqMSvvEJTaLgpHzDdaDsaJiMahR9IofPkf+caihhZwCvouAQbgD8U
# DATA 2JpIMIXa3spv7eCHfjjclgcpIVW/hGt4chwWsJ+AtxFvj7c+vpn/n4P8L4r55oPC1Wv/Kf/pla3sC/HfOMBU7udI2G0U//bWO8NH
# DATA OO1j9ST8zNYOP6MG4l1u6ZnE7OhEyC1cWbap5k8e4KQuxbTi/czDhl71z/o4cLhe+LhNtm4iE0kVA9ib4w56A/RHBd79sK3eiarz
# DATA APurt3d2MnmaUEwnwbCNqsiP5zycHjDZqa7uULXz/I1yR011FcY0HKvY6eu7Op4fFz+VH/SN2PMtN/GhxK13OlQsW+rxcPgoGsfD
# DATA gdobbt9H07lutEf3fvHljly5PXwkR4LspM5XgiDfpRrw6Re1ypd0s4nFjq40VtZYL5/LHuuXHdV4TpNJOA0tB1z4Kybr0mlEQzsH
# DATA 0lcsFiPfn8PRW47kFtl5eFqC4Qvj+QuPi8W5S7tbas+KXEvftzxZHw6T6QjDFc0urGiqROE/Pu35gFImPQXvGNym1+Q8f2c+Mctb
# DATA 64NPrWb76c/oSZxaPSpmOsPt6kPPWTHjLC/Q8BgOO+oAqmmv08E2Chm3FGiyQd0bn/ND2WMdgrKHn0bJl6q1DZrvbSsay5rwT7C2
# DATA BMeGN1Acrzfi9kOcrsE/VPnowfEBT59yMl9uc33ESQYUHDplgemR6V9QQWIHFvW9ipYHWwZzWqb3qUWi60I/g0tKz/zhg2bJUEwX
# DATA k16A/VfSXE3vt0uRHYZ8URxZynQp3A9huwTjgzdYWDAeH7CwXfR4d4tePAzaUxwoNyM5Om+aqnb0zWkGUqk9UFYM96rmlh3vqrdl
# DATA 1zTziPaZx+hO4qQAQti2DieHKx88+OjuB++/+7feL+Xbrbu3b97XX27/T7fezXnFGEgPEyanjn7udji09BXUPe1L5Km5hcEgWxvl
# DATA mhoo0Q4Ln1HBbasqc4WbZvqSiZ1wzmjFU9u1rMQCFdj2x5nb8N9Wh2sJukt5Cp/y4t7FR5PrhTTXd3HYC9ZlAX9VaEDqhY9zi0Hn
# DATA 86pKcOi6v7qGp803fpsxp+XlNM3Od8bxaPcmLK5l4SZ6iYbs091hTO/Zz2PmGwEkk0goVHJ5lNwW92imIHeWBohYUhXBk9rm1aHo
# DATA VoPvMFP0gI+f8UUZ2NlgP83BWTCZjsMHsoVy9/54qg5e649ife6WizlZN+XrO9mCtFqMKlRtRMFPNdrO3r7ZcKXDnOsBV7bQzbpJ
# DATA tsS8iH1iE7uXFPtCWfTz9dGqfmyUSaYHk0nQ7tlx/XSx1Jb9t2me+2szXZ3MyxrYm+f3J50v/FxVLAO2oWF3Difb6puyk68dI2+t
# DATA SaZEaiF7WQ4gfYn5tYstH/257oGibTJ2MRprimg8kPKhYawdZovHk2zatZ5+4/bP3//w3XePLDl6kmZJy55My6uqi+tNCDjsqBkA
# DATA RqJtVY15UoSeW8+wCzfHe+zVv8O/qKKT23CW70Ggfqc5QF4Z3ZQmvffCqhirnmETfukTdBtsMfUg/4NHExWJTIfN5za208kM7iuo
# DATA +OQ8+cYTDGXNPgaG07vN/0CI1QT0EzXiX33jdY+nnQmjQVVXazusC94HGLQDj9E9HnYvDeGlbHs0PgUjMmrmDJF77Ny/jVnY1vsx
# DATA 9nGnNbJtfOgtvt6NxoOws4Uyoor24AHMgQdkv+16Ww8eoMQePNiSSEvxXVJX4hin2Afhebj9NvP/leol+nXO/1cs+r7z/13Efz/5
# DATA 0dVpMr7aioZXyXTwRgeTXjwsv/LjH/+YhTuEV4vFF1kYwxoDVnyxXBGPQg291Ru47mozyuPZVr9P3cIaryCWKWoV/Q17mvTnXpDA
# DATA N6i/RtAHG1tOwJP7E2UF0XztTSdR33zjOYT5lvRXeyEpP4xDMhjb/sh5/+SkNxYYnrlA7S3jvOTYT8d9irx0ojoJdI3ngdTH8DqK
# DATA JxP5qWS7jJ7pQKpGCMrvm3ZfB+uapj9e64CLyBQMG+1YURmHn4VqKRB5IxPQhMtNv/fD0d446IQ/h/CBfvFiXMwQRdkkIxc2lG3T
# DATA NClJPUfS0y5JiL5NPcoyPihS/ZwM/pbjhic8fIflvOFJKDaIbvGGqq0dHZ5MMkbsNlUeAGz42ZWZjLxjgoMxEz2X4qD1TFd+KkTJ
# DATA g+RggP0y25Zdycncmv2fs2+92R9mT2Z/mT09/Prwn2e/pc/fzv7sHf4dffjj7E/e4T/Mvj38iq79wTv8evZ09me65YfZn+h2/PD1
# DATA 7LvDbw7/K/3ET/8JX695mEfAspcYqOFRRUfOPRYGMOq35UuibECezz6IbcuPl053tb+ku8onEpLpIfncmQ5Gif4tHGKd80GQtKNI
# DATA 7BNsOcNYu1vSkzXxyXRyPDlmdSc14R08RPcxMrPcQjrNJdOCYr+bSdES+2FuiomX0NQS0coWOJbm9zGD3OXZ46qpJ0Jq96gGbKtJ
# DATA KKI5jLd3pFrsrJ6nIheX/tztT6FEs/AabFOef0t6V4zlBQaRadEqKWfb50P3cIb+iIwLmqFlU2Km/A+6HWtGn8lPNa2/+4Y9rX/j
# DATA nbu3b93/4O7fZqO8MM3OpMN+W/a5pTa4epYx8UueXXhGEouWV+AKnHCm7CyU3XTIbZB/VA1c1paVg8q4xeGdUopscEGVVzi8t1+7
# DATA ljrPPs18y3/6RTFX87+0ft957ZPCzhV14dMvSrlaGfMg+9VWt/DfZ99R8/8f1Mh/hQ7i99Ti/0xdwPfe7N+5J5j9hbqEH+jHH+hG
# DATA 9AZPcnSNrnxF1554s6e44xv6/NS4sbkrFEdhH3Io2zoTaKAyOyIfYPjQrRcuMysr1ZRuznepAv54CztGk2tXr6LvUflqAkBTvxqM
# DATA oqv0rq1Pl+dzsVpcyIb/dfZ7dH3Uyz1B50cdoiSPUkp5wl0mpf8pfkOH+I+cGX9GftHX2fez76lL/Nb4ummayn7gjLc0t5XxZ/ve
# DATA q7vKB8237+B76ajyQWyeonSe/v/svXtzW8eVL3r+5qfYdnJnAxIAPvUwFNihJNrmWA9ekrInQzEokNgkEYMAgg1I4tCYcuLJJOfG
# DATA lVSmUrduTdXMnNS9H0BRoonixM5XsL7C+SS316O7Vz82ACp25tw7k3PGIvbu3c/Vq1evx29Bw9D+M+jm03m7b1k8nQUvf/7yh8DW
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
# DATA IgRNDM5GJ/3eKkSJ3R+MqopNcD5bCB1t9SxcZoBL6kBHAhan5xXI7nSt4TH62y0Yr8DBGXnj/b/tvXtzI9d1L5q/+SlaI+s0MAOA
# DATA j3lIhozIHBIaMZ4hGZIjWQERFAg0SVgggKCBmaEp3rKk5MYpu+w6qfvHrVOVpHLvqfP3WJaskWTJX4H8Rmevx3727kaTQylODmFr
# DATA CPRjP9dee+31+C3QZMDKlZ548jcF8v4cToMv7QaYgI+BrA4SSQa8/Gb7BZpehHOXTt7lhaLpRjSkYkfTMf7E6frtPcH2kkgIKwyA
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
# DATA XH+uP9ef68/15/pz/bn+XH+uP9ef64/8/G/+D/S0AHgPAA==
# END_REMNACUST_HELPERS_V1
REMNACUST_INSTALLER_PAYLOAD_V1
if [[ $EUID == 0 ]]; then
    bash "$directory/installer.sh" "$@"
else
    sudo bash "$directory/installer.sh" "$@"
fi
