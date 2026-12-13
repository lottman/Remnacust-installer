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
HELPER_BUNDLE_SHA256='b2696e075026e346a8c454cd61b8c93f7bafb632b1fabd311e8a54046c537d93'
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
# DATA H4sIAAAAAAAC/+y9a3MjyXUgqs/1K2oohQHMgGgAxINkixpz2OwZWmyyTbJnNObQ2EJVgSw1gIJRANlUmxG2tXvvjfDG9S/Y+4j7
# DATA B2Svda31WtJf6P5He175qiqQ7JE1jl2rbQ0BVFbmyZMnzztPHh7s7R+d7n/v9/mvCf96nQ79hX/u31az3Wr31G/ye6/f7XzPb37v
# DATA O/i3zBbBHIb83r/Pf58fvfJ3nz/fPzn2P98/2j/ZPfRfvvrs8GDPP2TK8L6M51mSTv2Nur/l/0kwXQbzW7/dbHc9by+d3c6Ty6uF
# DATA X92r0W/+STyZBjfBdez/8GqxmGXbT55cJour5bARppMnc/X0R97+dTy/Taexn2T+LJ5PksUijvxF6ofQqR9MIz9KssU8GS4XsQ9t
# DATA h8EimeDDJM68dOQvruDFcRLG0yz2ozRcTuLpou5Dcz+8CqaXyfTSTxbY+zRd+MF4nN7EUcPzfPn3ch4Hk+E49ryzq9gnNIxG8Tz1
# DATA P4+n8TwY+y+XQ+jeP5QhoKPAH83juE4QjuPRQg8/Sudelo4WN8E8JtDTxVU8918n0yjzAdabdP46q/vZLA6TURICMLd+FGfJ5ZSn
# DATA DJ0s57EXpilgAuYJ2L4BpMEcYxhsMllOk8Wtn0z5hwBGhE6n8QL79bN4Dujx1fgNnpCAliFs/iTNFn4JgLN5EC4QHobQx6cKLg/g
# DATA WgSvoflNcOvfpss5zT5KJwhxdqV6ImTHBBl10vD9z24B6uliHmSLuocvlqOUx0umi3gaMR4ugbYC+B7nx/MK4wEOkSqQMgnFAUwm
# DATA vZwHk/V16GiCgCNOkQSA6IIEWmF3ZpkQL9hJssj8JeAwA8R9dRUD5mNcqOA19oqvaMTV8RG+Oo+BUOZIYDCUAFlHMvNmc5gaYOD4
# DATA gUnbi29gXVwFC5y5d4X7BzFqYdzaDbwJCvD5VcHP/JJJEnqY+MkIuwR6yq5qdT0EzCGMk2t8eTkPscsIiGoOxDX1L+MF7Rx60buB
# DATA BYGv1qvYxlp1PTy8Doj0AbaQocNOpkCnNx7BKQsEGwHh1N29nqY3ut8oxT4z7Bnwi2vyLL6Ox7gvMn4Fh7iPpmCURRwumIKIOWUe
# DATA b6YbINtFDCzJr7ZqfpDBoi9oLzMLS6fOdBjKarsGM4Hl9hBC4jmKIdxcJeGVfwlIzAj8cXwJ4BAry4hhCi+rW0vnQZ9PaENGyejW
# DATA GQ+mugt7GTZOhAx2CNMbAQIBjRGQ2zRCckN6JVqtaMpIGC1eMoGJX8fIBDMgqQg3FrRfxPNpwAxUbxUcVdaijqsM3289RQ83CdDm
# DATA DHhjhCMBPwWIJkD210EyDoBd0r5h7hFZK5N6yTRM57MU2BdugBfB9NZuUKBV/N9VHMxh88M2ALR4MXSwnAeX8HXIqJnH2XK8wIlb
# DATA nBE6/wJYOUyonuOIZm8D5BGup8siszovIHcLSLr1RzArXiec4zBdLhpaHKyQAyyrEMevaUl4LRMYUHBMkxnHCwKccM0dBCFsiww3
# DATA BbZRbBtJE4b1cUIA2TgOMpZcmWdvzUVqddX4AJmlOY0jfGC9WOYQ8RAisyVQM2KS0BSbadlgMDVkhhw8AUxLKVieA2S5f7FMAM/0
# DATA jJcOyQbZdE5sASRIuEmkmInFjkYuIAq/8+V0KridK8x4tC34FWAS3DnAcoZtgGSBkmUZliw9i+tWh3XxAmkGOOL1SpDmubu6bPbi
# DATA mgoSGHjvPuBxl0/9dBzB1EVEgz4Ba4KyANrfv55IWTRydsW7hJuDYAoyR6YAXOlkhu38LJnAUs39yzQYZ4QRoIokg5kCZPA2MAwD
# DATA CalKGtEyBwXTy0NWr+T7VZB5TLC4gZHNr35RmKXaO/AajYiruAThj6LKaHNC3sCEwgQlAbyUsegH3pgsiI0hF0LmCj1Y/FXtPsZ6
# DATA yJrUKEXdDzvdP3lx6u8ePfP3jo+eHZwdHB+del6z4T8DTjvljqHZ2pnF5ddY2NMSq9ltqPk9uAGxN60jrwE7zkDcxwHAr8XO+jgB
# DATA 8T8ObkS8BbMZ7c+cCukpFRJ3KSx2Fk8SRMcyxI01CbLXAnoMii2xdhtyZMZ6ROLitAUF3xGvATFHT0Hu+/sBDCVNWP2NItjStNqZ
# DATA vwYibw1arckLcbZGqF/DVQMVAMTQGrHYIUqiKIEdvoT5o5KQzi+DafKzQCH8LPXXWCBCFwwZI0kZA6M5CDpU16JgRqo8fpmB7FAL
# DATA ge94KO+AoWdXxCOIAbHoUALeiOa6YBcwzhJEmDnyhakXvwGtmN5jBmLJIQIOUCE7NhDArQ2+JjB5INvGCTJ4fAWB509rw4CF0xoN
# DATA bLciDWAtBCk+hxb4y5ogIk4EXBBtUz2iLLTVOfXtiSIjjwXBwGRnwSUI5yKOIyIQUrjY7AARxWJBhJNnY+4mXY4jVlpR64mAzYcL
# DATA IFmAQmkvCXwdJ0pbgIUZ4UqQbiKkhlQO+xNbmPWBTVD34zdhDIscv4nD5UJsONzVHjI00KCQfER9YvELKvd1wEoxrtdLmScSAagk
# DATA 4yWwRc0pPIdTVGmyqZHBNtsAXVlJeK36iKhh3s/6IQpO1B1AdQGDh7RyWiq0q66BpaCszMBuGI9lHQBD13Ge0HF/4k5H2plZEyCO
# DATA EE9xcOnYQ7LHXpXhkM61Ks9mASpfsdhVZN4pYzIg1RH6nKfLyyvg/xqjIpJ5vUEG+GC6TbNRLBKblVgxpBl+wAtLMj3Kdczd0w+j
# DATA AGQ44Ho2Dm6BVezOcFLzBJfpkLTkoxTMTmAZSn2I3yyQOGi+ZDXIwgU83hT5CeEbOpokU/gGJHadkHT2RnGw0OYTqvZ6ZNjdgTW2
# DATA IbUpja9VfG8BC8SCXXAULES9oGmDfJ2jYXpLckdxHL8qxCp0YU9CXkjE3hMVJ1IWmGKrGbFIxin1Qf0adqwECUN6BYYSyqEERC0v
# DATA i68cIYZtH4zQ7rPWAeRoRlZBAMNmxDNpkqiyBSRdYJ1nxIyNfAk82K3LOpvVjHFYGDQnmblQT5M4XmQ8fjiHp3NWcFoN/5TVuD3Q
# DATA hESar1ma3Rob3w4bYoGPdjVwNng8cXg7OTF4O9qblLZBskAxdDz8aUxcG7s3u2qaTtdFLVOdBhazPV0EyLAi/0Chy7xsoZD3ITPh
# DATA hJ6BTZiESTD2MtVDhEoEa2UBbsn0EmQcqs/SIPOHaQT7KC3aLXqgTGnpjAPEPm73cIkKnJhsE0TCGKzvJZhKqLPGYgBmZLvBviDr
# DATA J5ik0M6ywHDSxE+Fragu1Pqc3ma4vofJcB4gI1tjaSic2CgNsje1yBBZ6mlZSq2QhEDpS8exUHw1qCHq5O1IoWAKiwL8QNYGuFv4
# DATA Orhkxv4i+CmgYA+YVDrVrj3WI4UXGRUABqDmntWc9vawxso7UPmU9Spmp8oM0ACLvw0QWRgXtzyQGejTLMICv0g2tFwMHGgQuq3I
# DATA oawgRJQBQfLDmDyIB6DmXW8tB8WaEA1utRQGfQNwCaHCxsCmqJkBwwFkhuolr/oazP94jIx9GgHzyGiNGTWgioKUUzhQ1qEYa7gC
# DATA 3NirJkgGtzWUwjxBZtguVYBNltVZE8Hhk3E8Zzpk+w70VOMi5Hawh8yW5b0GDGBh3sM+cXMLfe6lwBqyWcqeEGYwDiNJ3B6JpARF
# DATA 47GXNy6ncaycjqS6L2LEMGzW8VhIZ8RQmpkSc64RWGTWWoORQyu13To8USZ3wiZwyNmCPCXkG03H0CxFm05rCo5nYwFqWcxkrnac
# DATA 6raSefnNSijliYzXZ8v5DHtepCkr3PIAbVrjxkFnqPLIKcpVrhNLyQSsAkUgMtnkdkHGPemZl91NydDCrJ4jeb4JcFPU/bJ19LTA
# DATA t9QHbZT5o2RMelSWhijHI96sspr8UNydgnb2L8b5rcVe6wiEl6CNwwy302DCfhFvnExfI89eDjVqlC6gdf+VXnxxetQ9JUSH6LNf
# DATA JBPUPaJgESgviRimZMIyKYzAQgVLaXETx1NGsmfDYHnsAbuZg17eHmVYJRp3KEir+cqTOs889LrOY7UJ/GC5SAFgmR5bXsWRneE8
# DATA Hu4+SNxtmud42omZBRM9q3bD/yzIgCO91MYHGou7YP2xV9e/pFhBVKIuETGqx0plQz8CypiCx/el8oUimikkATO4Ttk8UZob09MC
# DATA yc+z/BDYfBIvlF9FjR+/QfsmQS01AE0BHRjkj15Ox8kkwT5cP7HiKUXrTkxQME9AV+f1UP4vtImMrUhmqXwn/6kFDsk+9vRKT+zL
# DATA mpKfkQQKCjr4kC2SBdgErHmbzvPzAzE9TW/ABL5k5/fckzVBP2+QcCBAO4pxX1wHY5bKmUHp8Na1/mB5vwaTElVitG3qhBbR+tl4
# DATA dYDKTAwBTFgMv7Aire1W22EE4m6MGlEgK6FCdwThDfqZJEyEfgQgGQrjKGhEQc8NLj6aTFNYliLBMPfFEOVVcC1+ygkba67uCtbD
# DATA eJnBMozZrgC4iI8rfyhFX5DTAT9MxsxvsZ3xfyIzFseQRacqTIMewFvChafoP8sbDLgdtUlHrhXkVvOEdTKRC4xhT8w/Ylh63Ygy
# DATA SNpcLbVT3AEyt2ieTNWfLDMUcrgyNiZgQ9ACDeOrYDyqy+6mn9jXkKCblr2BCEqdtjHNjaYOiLhKhuTCALTThlGGPHvBOHTmUY96
# DATA GnFkJg6Uk4k/OiGfPK/XVTJjwQNvNjD2rbAmLg3onck9TObhcoJ6P2r0TngbKQQ1dPF5xg6FEnOBeaO30vdPSUEUJ6kbxX6KnhYS
# DATA Ia2mh4RFUQVAOAbesmB+C+BtNJCDYCQM33/FQSM2vk94qz5H1OyCfFrfI4CvUX2EPg9pIx6lzrKh6ATiGKJcBs020mIeNaTRKGYP
# DATA AAx3NU3H6SWKD7AgAwoxGPxYbh/Y7v5oOQbpPSaKgcleyr6Q9mj4gNLVaimh89XBy2OLYSzmYPdDnxEYrxzuaTf9Z4CCyRBeb21t
# DATA 9XA3ecr/TS5WRRyKSGN0BzGKQgcJMCRKcTUHHRzmjUXcwOWQdY6yBogGnKpEA2G5yHoAoh8mIDnygzgY89VovusW4dCM/Spae4x2
# DATA ZqOgpM7DhEhFGHGJUCTiRdmMaivoofmtyQKQnXpZOA6SCc2EAvQLEVQkvnyTpgAIdpzttklFNiBr4PBzPEWuSgYjsHJUtW2FlnSR
# DATA Om9z4qbJnGkMdmtFkCkz09gsLJlXjk1Yu07DN/v1S5VMsscOMyN1ZGVz2SZqUiKRK5mjwLBA0fHThKNpiDjYJslyUs6ap9kMzPp0
# DATA mY0p18Wz3FTwi8R4kKZj9MJLSsy9zqyn3us4nuFqofcaNyv/zoxFK32umoQKz/TWQy+JUkiudcQlEjsdg0lzpXQL4+mbQAWTUXQP
# DATA AIK/YAgWasjRN0CP8qk9JTAuaeOAoWbiByt8XNAqVZ5q18+tl5FTIHAQSshAipqm8hnFj0GqvSSoOnhqC2A/FPiH3Tebpcjs5sYN
# DATA KEkGHF5C1XYUo/7btcnshdLkRAeWPKoSerO99wWlVHSLvNtLW9WJaIXOS+JdUS4vm14VY4g9rRCoRe2U0aoErWIJvIwkP8MIrm3P
# DATA C2qkpLI/D8V6CIi6tVyHpaRIaBYkeYl4bIAO2P2DocVrzD2JMKPA84bfagzKADNhyjJTgfeALYmZ8rmt4MbrKxVYrDzyBAn0mWQr
# DATA mAdo5Cik4mKtrdgaazCxsMZ6Js5JaaXE/IGtzbVFa/nTitE6ifGhLxDa+Byjh9GA5tMsizMVlA1MVMt6+QZkMHu7MVDOG7tu77Kc
# DATA 6NY8wANEEcqA2RIx1RU/IEhtYSDGleRbkS1Zh2W5DObRGCPoqC2jd/sKtwM6zMkRGEd5w4Mj8NM0Zz/ZeFNWplHIboJb9h5aXhVQ
# DATA 88EkSZC4WL5aHUrKFGVhZTEAy1xZWHzETqmo5h9Ywu4qyO4JhgBmiOewzsvhCW9lWOQp4kL8QI7oyY9ie46J3NkOUiP4K0dgScvR
# DATA Bu0lIBOFtGbSyslDzs48LdtdnYepg3Gs8CRRsSieYVbfdKEC166TiBN8QLuecuiGFB0nQclRTIgruz0AYEPyt6uIpXK6sHowwWgH
# DATA SgHtN6+jYYcmKYaJr9PxciJ5INkixawjfOaEB5X4tsK9U28tuLxEssU4aqIgNSiiyS8yJ3NJiWmB3FPuTValSDByFgkA4Cg6aaH/
# DATA iqQqesMYNjuiRHxTJsIuximbHBgOmpJpVbZ8FDGH/1czMh7HMFhyCp7ZeMhhbIlvopFGvquOgHJ6tiQ8AvVChOBzWJpSCei6Mkpc
# DATA uVpuMavxjNzKgMci4rsrxZcVYJvANgS6WccMN+Jmpf6q3GB5FYRpaRobcQgsRgThnh4r5+AmUQ7GCcgM0qsouHZ1m5GuytJ84VWN
# DATA x9h6WkKXtbok+QTTRGfMeeXOt+QN6xWBHy3n7NVSPXNnXgh8KZ1w5J7ok7ylKp2OuAxnfLIg/jebY+DdzNGSnrJuVveJh7MOBtIT
# DATA hDzuB0w0vI2DOTtOrSaZZ/mAlHo3Y3lDhAzGO2HCUvvYucOOBQIfhD6GVDByIMaekrsibFXam4UZiR1S3qlnlNr7vKUsk+1F4OQD
# DATA hkK0m5Uuv3r5enuMWP/R611XcUjSnUHuTlKOtIuXBrZRlk4lkYODy2ostGPsyEGSecbTpJVSohjMsjWpdKKYr6JmVHYLaYQB6n+i
# DATA +LNOJTRqcUbXmrOXR/IjrIVx6QyhsrMUywBTWpXKuSVjMFMuG3bBpmEYZKQvsdmH4WmMCaDxjr+RluQpb62Vph2Vg8wyT28Gbat5
# DATA 8nSoVLXekDWWFRt3KLYObUleB0EzxzfI6w0aBaC/eomWP20VpgzGeY0VPMaW8fe6CZLlCyq2Cvv+g1uVoGJ+5IFphb3Rcs4+Nl5p
# DATA dtFqDUZUcN+yIR+kp5w1aaGFkik4WEsQUOhuVsL2sgI91leSiSc5cbw9dQamkHGVPSu8n4lHIYqNN+S25nF+KzOnzEa1JDlZ3mJL
# DATA HrJJiwZIMvVCYJSWNxVkPuhfWrBbM8sC6vFGJdqOEg6seSs2wImj0N+YTFxQaDNKFSl/tS60jhAqV6B9Msa25dxMdGDliqWbiG6G
# DATA FMpx2Myxy1DziFfugiX5z2ZxPF9fpOv4lxOhdOqbwiadBUimbF1zcCymFAvGU0lsuCxe5vrK5phczZxxRAxdlkNitzrhmHaBODjE
# DATA QrW2eSSnCFAXJ74PRGK55SywUCNHt73tGkgkJoFT1D6F8k2DJO8EoYF36W041AHdyI0vFJiYTsRBBzVaOSjb1ggQS2JS1ly2nLAy
# DATA T02UQaEzfbwFnvmiOcNSkEmKtk8Me8ZOGsFsE1vmqcYg54IJSMO6lyKxwnOwYCMVzMmMlFIRVB34JcE55t7MGQjy0aIBDpscs/8w
# DATA YQ6VcXgPNcpkKvuKkwXVtJiV5Cdb96J0OVyMlmPOzze+eFiYdHzNWB4F15xiTxpBQMzxeS6HSGsPWqxQtpKVZITmRd1fcxDlZBJ7
# DATA i9sZ6WspZ5ABcelUGiDOcBzw5lew+66Rr6KoSznDF+cH93kStDECOvNmkk5yTT0wgpcKSl6i+A06t0k6ETHP2EMOgNNhFjn5goBh
# DATA lo1W6UrRnoNcLZbVB5njuP0WAWXeeEaWozCOlqjRMqrQw6oHYHCXU+qaZDj+AuNJqh555kkLQBojtx87m2JJ3rNO8dBcPG/tgHNX
# DATA 2Aw9IN5En1WKjL3BrPy4CUwqjbI6UkYYR+gur2MOwFU6lwxt/3V8y8hlVpeYvhVrJQRL8gyZ6pwzUzz9kJX4EFQ+mgMgch+v5GgN
# DATA HSrLVutfsQMeelu8bImpenFemEjwDWz0JbKC5ZQ4qKimzskNZlie4pB4oi3l1D1YLgw+MBNgVwzPi9NTKNQ3jMmYdqMkSDdDTPXA
# DATA g1qwegcjJ7A0LTBJ23GpmL1YWzgYB7rsvJSRHMZjE8zGrcmOsbTxMFyitZR5OqzHoi9QQ1m7UHInRrZvEbs0dOk5a4nJHZJPbMk1
# DATA raJJhtEsXizxkKvSKz22Wilpo1rqKHQhzEglhG+gxf5MEm1XaHw8b9cbrJBKDrphbNudnpxGW7XD8MDrcqGOlhkfsPamkN/ES/DE
# DATA Lgs1XOtpyiFRS7eDtxd0UJWDJajE3do7K0eRckiKtWcH45S6phOubBelR1QnHbLcODl+UZPUHRt6y+JZNfFihlrg5bpQO8zuThnW
# DATA qBlSEraKqhA5L2fokuUsAYmL0H41W0ZjYW5NRJ8YFKqqCyF5BeRoWk4e6hRFhDZfAk9p+KLARzE5JW6u4mkhQINMKh6PdEqBCvJF
# DATA yMdiTgoiOWWOx1lamhoIYLlO0jGigye3HHPKGjLrRRpidt9IxLDJKgvCeZpldkeUrHDPPmCOsHKVldZLTi87Fli6cfgUDr2sfRTq
# DATA SJ2njukD3uisskQX/Fy+7OpkWS+fOiZ2J42urD9gz8QLUQUEbeQGAQY0gRwjilhOMbhAgWh0AkoqgFhPgKt+w981cY2zmB2Wa9Zv
# DATA JlSAh57msZ1+gtQtecIF96GOuAxvVU4KnyDgI22UazeN+YDLPFbCzgSmGl45EHJyTGI3EqVRKQQcRVIBBFIdgQtw9gQf5cJcKba3
# DATA QVXmoyN2krbtVHLyEjwlSDlkw362wvkezOsiQzoohd1jr7LKzrazR3U0k91v+ET2HqnvJjLjKUaeqvO53DcHfUqwoCoCXKIiwkn7
# DATA XiFVAhPIWPCoaZfPYEVqCLuSypJEcBKBHFDngxfANiepJI6UD6JivMFCjuMgeyMXDQa5GWkeOfyrK2hEUKf8WiZfVSIx6Y2AAe+h
# DATA 0QaWE1rjbHHcqAnmMpwbNZMkR04SbwX4yCGEGdYlvioeDrKR3GiPm3lGYThVmoA8rqVZEGY0yl5a4BLS2QuV+qVKXqR4bkhxW5u4
# DATA +ZCJJIFhTgfAWQKeXkPKjBdV2YggA9EVHfOlZDNaONV37V4m4abr0CMOLDyTpByyHFUiAsaMMI5Eh0ISpTRov5JK4S0L92d+q0vM
# DATA s9XLj/0U9Ul09J/oY5RkmsyvtaAyB1UsFzCHr3TaB1hohB6gdu3az7TCb/Lt5soHWIhXehKvVBFNRjOHuFC3CNiQThYMcVjDLa4z
# DATA vIAetE3lSFhYsctkqo1WQ5nQiTk5ys/KTBiy2TT8Qzw/On9N/NKzsHFDR9Ayy8unnSoMQKBLmDD4UQ0WQBZTzqKxk4LEHy6s8kdQ
# DATA /Zdgwh84+J3OLYxrW1sByQPENUyQGzPSMICBRJTLGJuDSYLT4Qw9MSPIXT8BGsKnPHLdNGXzUPQ5wkXG441sCsKg8GTqpIoZyCk7
# DATA wAY9WHgGwbdudgPy2MyZnl9Vp0JzSwU8scY7iSvSkMcAjxIsJyJ2CQxL286pkagxUD6faSNSj5NgSvvUh2JBsUkp/9pj4VQ6Yclq
# DATA Z/6US8XKZ1iQpEVHAmhkyJHWxCHu6VRGUkpwxrKn0NZXERedNWpc20okumlsEeWxiYmiZHLCKeJsowSyzcvSbSyxujJzK2DTTqmI
# DATA oDMWJ2JYrchHRn1MZ6RQoyjUf9LwebpD3+qQ9IGyIgR8FMPJ57UVNktul4kEQ4buzK1QtX3q06pW5carKWWrBGq0syj7OlvCFruW
# DATA hJVV8Bt/AgHLqmla4nZZpcvTbD1SqUmm63QynZJlH72pUwoFIIDwLw6AAtm6tQ14M8jrZOgJMWG0LiR68gpBB0e5Fa18t5CAZO2d
# DATA NL+b6koJklRrCamag6FWso/Sk3RpDORwC6UyG7X9qcfWOpKnHWmQyYrFD6IAoN1skDmRTNlvYLIg6NyUPuNg6gPl1kyOG9P4KNYy
# DATA UH01BRVT29B+RYUS5gGMyTrpwMa4Hs2T0bha2nWaiEVIeWHueaCFgB/b5ZXsEh5qp9sxfmIhC6vOSPHoTsx+EHQ/BfBsduWwqxY6
# DATA KL6wUqJI1caMPi4DRkZyqUq3EL117ulSbRzXtFzJeYXNJz8OeQHYUK15WmnkIK14bsnpBYbFuFTvc84Agc0+SqYuCt2DKOa8KtJr
# DATA wEfc6ybHSDr3pHMsXETbGjfOSGKF3NagA5gQFSewdBLy/GKZMj7U2mv6EWkpo4WsA50gEPJ8AVZoSjh3jsw8CoWehUJrRoUJqTdo
# DATA HkmcWTPxHp6JVHRKWBsYJXPM/0gmsTYcjEATDgNdr6QXdeaTNcyasbm8PLgmVT5cSsjP9Kqxu2Fj15N8CQBnpk1cBgrdb4Yv4LPC
# DATA 7nKdLdrxZvYj4ktvL3TOSp0I1JjIgtKIUGkQegCaJs6luI9ZztrQUF/kM9NjR5LKsLAX2lr/unVEy/8L0JXIgkx13QqsHOSUK1SR
# DATA f6MBOrm4qL943laDvHMzOmaDeY2iakpg7ws+e+Wk+KvcQTtsEYRcwiF3JgoEI6d9KCDRMsDTaHaSiHVGb3caArcMOCFZ1+8optyR
# DATA p53UYYkPBCr0BDCp7PgHAtGeBZbAg0WEiLVrylDGfaBxZB0vRmWCophOGRw7zRb5M+9FN9G2TG5w9nTusGAs54TZ4uMCMNauFyYu
# DATA p8pKFsGt3YUOM13zhY/IMZILxyCZ2ESPEDFlcFDY8Vz+hpJdUSveVdJOGoji/Cy9AVrGgqFAZCq1BF6hEkma36w4F+RGOxx5qrhT
# DATA ZqmyRRtRGw11OSpa1/oB+4JlRbjwCI2ZLTlEQLqWg1R3H6BLWIqoYMhAHdHhs4MJYWx4657GsfRFU+Vqd+qvoY8NzSMTlVljzd6O
# DATA 0+hIEI/Chwm57JJdForVLRNZxY0yJhsr5nxTMAZVG8rvYkWj2Mcknl8yzdg1p4irrdqonBXNGbwqD2rqF2cnKd0cuiFEg6Cw54qs
# DATA 11pgm3FwzgempuoGmC2Dm9NwcZVLzzEQDn/fVvAQWxzRST92nFDgEawFYM0RGwLLceSRp8yoVxiqTNIlpd6zhgWq8niJcMlpuvxZ
# DATA gZXhM3sKmlhXwIQKjJd/Tknsi1y1UTmcpsV7PBphglNOSRZ7GjlOiaGUqWiYHIfT8cjcgXEU8nQqe5Xa7BQsENPPs8c3uxXrAc/T
# DATA 22As8avUSk/js0YGFu/Bg+tGr9AzxhoIuLsxpYup1U2gpXDPOh/X49Wn7E36TsEYPPi4RDcIBrUulanuWWq5NDaMOjIRijpLI2Ap
# DATA nMVSN5mCVPU4GPNGRMzMtefKLk2G45g0JDo70Wo1/Jc0dqaKnk3ZQ5jO11QSTE5BxN2kva2UB192EMYVzFZpNKd6iXoMI9GhKxY2
# DATA nuy0ZWYq45nkf5UwIGDCPrSh1uXf5NSE086UZrERLrEj5GvOzx4ImziyqkOMbeey7rhu0ofGGMfCgpWi1sC6oOhkpV79WlfyAcu3
# DATA UaDOWmtSrkF1m6Jqq48re8Wk4lGeLMjxx2d4JViVR0ndQ6+LqH8qUsxTXQkShYOoDFVONVK7vuzQacnYvJc9221KEzLFReqyjOl4
# DATA zZQdM2kOyknqyRJl6lQ2HbCi4juINHbJZdREp5I67gAKAjgyc58PIRqYLaUrIM+FPhaPVffm4wjrO2lus84VXBzD2mL4LgmuoEBU
# DATA KDwutUD5UbiSssE5I5x2N29tU4SEqyXco4bw6DLtVWSBbip1ShFzpJl1UJ1oJaLIt7TmTpHZw/RWuUA8aBqL74lD4cmCfWtyhgoD
# DATA 9akYKlzglDKBqMQDWbEUyqzqwmdT1XNB86Va6eYdHu86ngZ8+JDKlC/FY88t7MqHNWQyqb9Gq7wmqds5xwgnGrBGocszSn1wzvRe
# DATA MdvCvBRh2Eetqd9itlFOXcXCHgAznXcbs749LQDKJ7JWpofaKoIqXeCm7ZI739MVsqk2NOYuqpO70YNHcHSeeOCZkr16kNzxAC2Y
# DATA KeLvFvdlR4K30CFOdHxa6afqMNSKucIc0KOYmsRkkyyKQbpLNjJirFPJ9gilhgiKrDLfdLrDJQc2hpPM9rXoClrVDT1C3eZF3iN4
# DATA UTGsTyH9SOiEtsTYNpG0/WNS67Hq3o/zxKLK52n/i0RHdLkYqSyKIkGZ+jnS8qUyh5U07BVc11Jwk3Uu5VlhwPiQXNk5Qs99k+WO
# DATA Nk7t1IsEjy6CgOEkatZUVODSkw7MGTPxr6DuyuQwTuLr2CRF0J7DAtTzbBlwYhSryTDJaeyU6EShOnZT2zAAxcvMfM06rW6bwmSp
# DATA YRbnUtlW0EJs3nrBSKaj1hT9K+NBpA7Y+blxJqZqWUkXrZbpYjcq31bDpkSFpwMVOFdVc862jAq287SERigBn8FHaeC4qJmQxbmD
# DATA xaLMWRB3CFb3yNFN8WR9/J5U1N08WmCgNayLMU9ImKTzWzoBWlaojaNvXHIO5mZl8nBmdl3XIcny5grr0pkpMWUqArBGYAybXKqQ
# DATA 1llMOpCbErra6rAqHZkSr3mDWDw2pLIaoxdFkiFOHdqzkholwudJDGmIeqMkcpojf+QPU/cuMIAmAYQE4Cy4nVDOUWrCBTKCUzdB
# DATA SqYoH6qUqrvlxHhhKblKcfZ4+b5ZJ6urItqaTRvnKnMR5Y8r7A3lXK3TcR+bfPLMnipkFnmCe2rNYWc6kVVSaaqcx5bEcgOEWOdp
# DATA pmoD11hwYJAB4KDjf5xoOY3KhtYbVPLMM1E61HHkTPFDirmWbF8JlCBsMXkEIq5KIARqmJqnD1m6OMG69kK3deNXb2/6L4I5rFa7
# DATA 2exzts+VLm1qOff0OQkqbDZf6tidGM9W8gyZw5iGmFB9QDEmzU0XI+2ScapZS/oI8DWtGA9jN39RO9bt+KWaJpVaarUb/lHqny5B
# DATA u6CGsNbHVFms4j/naz5Ya8vVnWNnRCQVs/yqsgeprNqSKpZwqMLSGQ2gNZVNhikMURLqlHg1RFkw7VZVWgMkopDFcbUPaPW7OoyA
# DATA Hh+bxbiCPUvlAL86wJUlk+V4EUxjLpTDGXOFSlGOA0CV81DnstAnQVM3r4lYKXjebUePAAjcPaCCHXmnkOKGiFpy1Jkotzq/RlF0
# DATA 0nDBgseyH8pyI8VHH2TUeo61W+EtYC0TS9R7uYRIOR8iVzOxz0+jbZiS1pc6lyc4WNImN4USRnPcvpwjqTLG3ENbpsZOa6OBd3yl
# DATA ML8j0bEPTKXxp5hrbbTO1deofNscPcG7SUP0NFKIOgonRjiNwaoaztatvknH0+U0rOr3c5rg2JxFLRZLp+w/GlJG8vSZTLLVrPLr
# DATA NTrRQQ/5Ii8rfrOqmKYWYGoerNwpT7dz7UjpMdOHj0kbC4rUPV3IWh+CD0BG6fJdcqo00EUt9Cluub5ICrWUAsOM2K5ju/rcu0Rf
# DATA 7YPt+uINz7p4Y8UVKSqhyLqOKHI0b874UB4H7Wv4tgSpDZ18QZrpa5GWWKakECNTmpJzD4fkMZfeM7Lqhh8+Y8hmg2eKopgyuHb1
# DATA i9xNFnJkqjxHnbI/7PMbTvkPygnT5yqLBVtU4rWZqz50QUULdPEW0tDp3K+dO6X21CNQgDypgzwJVghe/tK56MpxuOFcUZ4CuUmh
# DATA g+dgyUVyViwwZdfm0pdc1mXdbCN+vMfcvcTsHGODiDL4SzUdAQV2dx4hAP0HUqUQC0fNknmij2NL+qq5pAgxi8ByVim+EOGxIbzG
# DATA ypMbWmgIoFnQNCais4F8m091yFJRGKCHy8CSbop0sYT5I3moFtMlVlPU6YKePkcg6b/K2ND54vyCe2SvHGFeDmFrsvvxwIvxp7PW
# DATA JKrXwuw3goaz54k9WT7EFVcGiUtHJeMpQD0N6FxVpnMg8J0LlxZ5GvIMDRWTKrVlyOi6te5W4uGVQfEgOZkMxPAqVSEw1Re5OTWY
# DATA XhmYFqmzLmmDWVhMoJ03t3wfHzyJ1F13oyUWa/Lyd8k9vBewJzm2UdfFVN7cVjJx3bkJhG643qDMTiOyIkFKzWK8UO/qDeVhMurL
# DATA IS2tUvD1TBCxl+Kfs3NuqSaUZG979pkPq1Q7CFT7DUs9zSnpeEpdEuLTkpwp0kflbjol/WlS6qJJInHQmR3yRPbXbejDAUxSX8nx
# DATA AGR6X+yf7PsHp/7Rsf/V7snJ7tHZ1/7z4xMfHvgvT44/P9l9UffPjun7/k/O9o/O/Jf7Jy8Ozs72n/mffe3tvnx5eLC3+9nhvn+4
# DATA +xXeC/WTvf2XZ/5XX+wf+cfY/VcHp/v+6dkuvnBw5H91cnB2cPQ5dbh3/PLrk4PPvzjzvjg+fLZ/QtdvPYHR6UX/5e7J2cH+KcLx
# DATA 5cGzfRsmf233FMBe8786OPvi+NWZBt47fg6dfO3/+ODoWd3fP6CO9n/y8mT/9BQAgL4PXgDE+/Dw4Gjv8NUzgKXufwY9HB2f+YcH
# DATA MDNodnZcR9Sotqp3BAb6f7F/svcFfN397ODwAPCFd4Y9Pzg7giEId7sM+d6rw90T7+Wrk5fHp/soTBGF0Akg/OTg9Mc+zEAQ+6ev
# DATA dnVHgF3o48Xu0d4+jmXN2YNlwun6Xx+/QmkB8z585iAFEbXvP9t/vr93dvDlfh1bwjCnr17sC75Pz6BTb/fw0D/a3wN4d0++9k/3
# DATA T7482CM8nOy/3D04QSztHZ+cYC/HR0hCvQYfPdABtUOV747s4gipZ/9LpI1XR4eIhZP9P30F80QK8V0Kwb53Pz/ZJyRb9OB9dQBA
# DATA 4cppovCZKOr0CjwwRPE1kNex/+L42cFzXBIhmr3joy/3vz71bIwAjg257n52jEj5DAA5IHgAAsQQrtmz3Re7n++fWlSBY3py6XHd
# DATA P325v3eAH+A50CIs/iGj6egU5orLCj9IJ/4urC/2gITJa+i9gk2AxHekiAbGxt9sYKtm7CJB+ofHp0h93rPds12fIIa/n+1j65P9
# DATA I0AU7a/dvb1XJ7DXsAW+AdCcvoLdd3DEq4Hzpe19cPLMUxuMaPb57sHhq5M80eHIx4BC7JKIz1oJbnFaq3u4+P7Bcxhq7wtZNt/Z
# DATA xl/7X8BSfLYPzXaffXlAW1HGASAPBCcwO+pB8IiU12+wAYmXf2jqOy0cUTJSK3JYnT4Jhc3GDgmbIxu6cAvnaYsTYhiL9jNOsaAF
# DATA H17iqsqSGy+clw/IcYK5h8phfMNW0JLMPTJuWDuWnoIbdXgI65SOUz7zi4eb3tBtEJmHftNhlo6xSgIVjWblA1Xu5DoZW7CX+OUc
# DATA s1clIztnwsxhFBcR5lh7litEplMisKoDiHm3sC2QHy1n6Q2KX/C1VLuEAc78O1OnDr5GKXYE6qj0n+nwo1xNJDdHzuw7GLiSNt04
# DATA JeE1AfKSDq1mIIpTCd4ts9wh4bqE1bIFF5PCDM8rCsfoTGEJqSYLz72SlpWcWN1LzhdjWNcuW7dP6+BkZs4inEkqYR0z7gPxJRu9
# DATA VJ2K03q9Sh09IJMoC0Y4MYRXvz3RF4su5AgOZZxZpy/40hmMV6oa7ONbj5QpcYZbxR/desvUE3WRXZEziJRqVUSPbJy10FxdOWYj
# DATA Fq88nKXk22AnlSp4NFrqorY4mxFqm4CTHyIi6V1VLs+aeyWjk2TS7XCexCMMvAW6dpTEVho/yl00/0Ms7vcj3/8hvZ6qU5g/QhMv
# DATA yVT3BIe9wNv6lmlnWZOF79zK7CWL8uDzYzTdIHu8Il5XJknB4Df5NnOv6h4VrhUtlEZx3mZ6+qatKwxEqUNayuyE7QMrx+a6UrSQ
# DATA /ytl66l9PzH3o5zkht2MvLy+BLhcpS75Rl06jePHGT9yhz3dm46mrsoKtClXp7e7iZYP9u059d8MFtmYA4rGrJjY/+HVYjHLtp88
# DATA ubm5aVxOl410fvlEZQI9+REd4cvIEHAq0GCtF+aOFCTha8mpYD+6hOfpFEt64QUnwQyTmmBuOj/DqscYBuaiRYaUbzu+x03p6Tsd
# DATA bw2iuJS3e918slDSkWWILh3Dt3pzdqaqeF/uBZ/blAd9xEMV6mAqxztmzL1O7KpWFYoDf01d5UUuMz4nFwdRpmHgGCMw8evY01Gw
# DATA SCeI8xU8XFD+NrO84VLeUwrM0U1P2pQjyUsKhtoJw3ixkKwnc15XXcD0lGhAHz/YUIalDrDmi8x9nUM6opEwFQPi0lvMLBFPtrkp
# DATA Qd3vF89rlFWHth9sTb5+jSKQWA2Kq6Epbmh0oTWTTmFd7W7dCPJc5za49IlE71wvyZoM/iAWp95HdAM0YMJ7cDd87w///if5BzbI
# DATA wd5+YxL9Hsdowr9ep0N/4V/+b6uz0VKf5fd+u9P/nt/8LhCwROUKhvx3uv7f93cXzuXp+iiW553Ek2mAsSA5oc1HnbmIKLtDx+li
# DATA AbwXs7mn8VjOgUUopynbjXzg1MsNaZfTSGpcES9Z32g01zGM+dScdVFaMl+aSyUnWIWRKzvkZssGBS5+Mmdx9VpXzkJRtZxJqtoL
# DATA GKLdaGpvn5xSw/75fRgbVVNQBhd0GZDpI72ZgmW+t3+EispnoLBhDnY6Dk/O9pT6TShRZe7DW1OSTwHNQTSA2eS0fHX2/OXhUwmC
# DATA UFYkSH5A3JOpugPzci6u5DNMQlnnJBQ9CpptdJOEupqK7vJBTKtFA9nzSs2fAd32FbO+BM1hOWwAEp/M1Zo8GQbha+i8fn8rWEhM
# DATA 6H2o2ZQKi5Y0+cnZ4ekTXK51RIfEYvB8D92KSc5dLMHPZCOHbu4dyX53nd6tbjaajWZNoVoRWAPsq8zQFy3q3r5VfsEhOaaBGE2X
# DATA fyf7H++lxASqRvjT7N+G/7eb3X7f5f+tZrvd/QP//y7+PfnYP1lSSUBV3BysSk6hINYE9h7Vkj3mCyh1/Y+rAEzcDIv+ou8qxONd
# DATA dMAAWOvHT7wK+mX4XFblKSUkL/xR5u8oPblaQVaxPcoqNfU4nN/OQPvMN+GfTbO3/st5kk2CvTHXZ+Fv/p394hMwlZ+AGkv8aABW
# DATA PRbOe/LHM2r6JKQ3TY/REN6tVmv+zo/8t54P/zC5lz/hP24lN6RD0yOK3FV54E8b3KuEnT9tcO+fNsC8SRbVSqNSO29e+J9+6jdr
# DATA /o92/L7/qdU1/guiYAaWxza5waqPnIO8tD67rNQaDMnLy1rV7VmAF9fh6QLT1rYpRRhsgkY8vW6gh/mz3dP9wauTQyyO8Wbbb9fv
# DATA 6eMMLI10uXiBl/Zl236rOYDtCoYGiMfcow1+5PR1V4fVA7MmngQ8Wxi1ugqcWiOL0ep7GaAB1gADqlrhdys1RGeF3X0V/65mRrnz
# DATA t4n9003sT/XP4tCckhvSEE9V1rTGLe/Azl6AkmGQiGb1Db22P5+n82rlmTBLOZU3ViVysRoDXstIW+fWt+dRUb17d7Uq0hwVSN67
# DATA isPX1KnkK2c8hP/2znvyhJUTJbI4AB75p396aCrzgXFPBSYCziWloyCU48yVcnRtE+hMhVhZbYGX0jnoT8dUcI8cmGDOYy3jBC/C
# DATA odLOvLdJIJr68k+xLzwdE+H9tb5cqeVPElFZONOK06DBLperbXShlIbsNjPMC/UmbipGeqXdbPeaW61Wu7kB5DOI58EgGKNdP9A5
# DATA lQMqJV/ZttZJYCGkZsvJtl9pbTU3omC42Q5GG6N2q9feaDc7G5vdfrO/0W22N3ujfr/V2gw3e+Fwc7gRbbbiZtje6gZbURA3+8OK
# DATA oSl1clb1DsR97pB1pRNG/fYoGsX9KO424fWgG23FvTAMWu3NdrjZ7m2OwqA3DPpb/c5m2BwCRN2NZrzV3wijbtSvuNukEo6Cbrcf
# DATA 9obDrVHciUbh1lY7Cjai/mar1Rq1+kFrK+q1otEGTqY92tzY6PbbMJvNUTtoB0HX6u+CP97VvTvF7jK+tX0HjyYsY2R6f3J6fNTI
# DATA iD0A9Vbp97pfHdT9a2KKi9tZjGUz/J2dHb8yRLJcVICPXTcWKXMVYJ7b0FgNgfRjD8A8vBGS9/4LeAhb+Spod3vAvLjea5Wh4rFr
# DATA tUaUXMYZ7Pir+A1uIFWeWd27F0eHMWiBmYJ1FixwwPOLugqgA0Xd1YREkpHPDf0/+iM9GYYNJ8TVdCv48KPdOeiojSSjvwINPZAO
# DATA qKTFNMQegBfIs8+W6C+Ct/iDmoRDoAjUeQ7RCHXtAkC9IpQIHDXDt9CjU2WUYvFSTAumNg0sya2HKcXJOTQBbJw3Gg0cpu7zdwZE
# DATA M7x4nMWPAo7H4teEm/JrT707a3XGoBoorBncOyj/CFHOw1T8v/xL/yP6uUERjuwrUPWrlTew7VvbFZiaDEVNeHDGxvAWy+fs+IJ5
# DATA NBeq0g8aQtUemAEVZNS9jsKnQeNOjh4nQajpse6Ix92XLwen+3sn+2eaTgm4degGJ7B+3apoWnXGCZMZOvZzQz2L+ffkuloJ4mwd
# DATA Rly/DCcVWp06z6oBlk1A1AeCtdWuqW7pRZCJi12wWs6Cy2qudatd99ubNXeNBD+Y/hUsqufSiUwl1wG+XFfjULGiau2iZrZ4ZbkY
# DATA bSI277wgu52Guma6n02DWXaVLqqKVarFZ1zQzsbVAssNIzrDxg/+YhnPb0+Cm1dTDHtV1073D/f3zrjlgII6z0+OX9ieygHL/oZ0
# DATA 9hVltXB7frKjFII1ZyG4SOIOCfFT0CH4/cYkmFUXxNsaZlCFPGvbzfAuc6Dd8/NKEE2SKSwVUcCAv+EOq2ijdACrgzl0mW5V8uji
# DATA wmYMuD0IxAZssyqOBtoicZXcr62LWs3SR4z+UK0ApKOxXGKMMezwVlBuVA+DD3QYGHmL/8jNDjKtkkQINyzkfDFYLvkbPkRI8PNi
# DATA nv40mA5USWX86RpDz7oxfNQPL4wMIlThAGWdqhcGyGbwh3k6ju23cXbJ5QC2JZWLA8VxiWeUi5iVJzxjmwQsiWD/nEyHGImDrWTT
# DATA R5EEzsNginEauiMkicdRdmFx4hjPNQPTJbw6PJ/flgXZ8XUvLHSYfkCI2uQEQpS/VvxPzAtPc10q+W0oRDcFzdgaaNtqwnDgc4GI
# DATA 0fXUocSPqGuYBH3LQUx0UllFhJQYh7UTudVTnTn8VMjPwG9Ox9zDEirCEkK8qHF6P0/gNqVM4QctylYwe3znB23/+ASzVz7DMGWE
# DATA fG4wSzNK3yOCZC5S53dqeeSrsXa0Xvhpw1DIxacaGBBtTC34SU+ZGE9IOlHDmloNGC5eG8aPPoKtQiw6GgQLhImlB327aKgiBdWw
# DATA VnOXT4ZuYDq/9GQGph8D/DGwR6a1hZ4eWletZAgG0L5wqLSAqSTC9XXHL85caAs5AxInf8J9AH/yPWYUNI2xX9Rr1JY9x3qF8F2m
# DATA f1G7yL8IE7tX/vwHIbYfvFVDmHWqrFU+CT+B/9YaP01Bu6nUK7U7JsW1H7wlIrlb+w+F2YsJhUxHsY3Pbg8iiwvl2AwiH9gKglrL
# DATA eQhKNmOOK1byr+gd7Sq00HuDX/20IfwPRkMtzDzRDxpg9V2CEriCMmRsquYzTRU7zWz9tWSa0kymmh+ybBp6KtIIBPYlgmzxb+Jw
# DATA 1uMHqRmDvEuOUMcaJHixDHga3xoriCJnrOIbd97qbxYqZCOhdlEmWx1pWrM2OKVopTc1/M85/4R6Oivf1m85yJgiz0Wbw3ZJdGE0
# DATA /CLlU1cXtVw3hpbLuhKpiAr5vpKMhY7PwxIfk0vfJYoTKkUMEjVB6YW+NHT55C0ggdwZxJnIXd4yMxwcd6hwkrp2cvKkt63J37ms
# DATA t1QY1Bw1glR8thXKFAjVg/V+g4evlfEDWU206sik4o7L9o8QG+WtIf/R62GLnPJtJ57PcfScJZkRejaUjBSYOQKDCLh4unoT6860
# DATA cYfncstfkAY5RJkeWKZUz9nAJfvvghwWxtK0qFVDB//BNy7Kdm7Jb7TxGHsPc0SRkRhU0SjPS0r4XNnmn6RbESx+Jb/Z7nIUe1du
# DATA gOfsMQzRVm0DXNm0wfzy+rzN+wegjcFsuLxaVIpa68R2zT2oo+nWJNHBhhRPGe6bKWXCDbDkB1eyGmDAEb6LCB2wQ3tgRlyrFIWp
# DATA cU2ik6dUfiZ4FSGWp9IdlW0bbNVwAakZVdUrEj/rKNR7w53n00LnHz358/Ng/We763/WXN8aXHzygycNTFYlA4+lLHVjIWUVJeHh
# DATA RcywWlj+1bxsMiOOYLiLt73OnRqQhlGrUFs9CN/YYjy4oXGgAnUS2GU4EW+bCVFIUMKg/ol6H2nd/N7I/mJcKetR+XNGWSN+A4ud
# DATA nQJBswsKeDz8imV7noO2Yf2eN2Asm2sEXVGXnxbcF9AT1TSvPvlm/s30ySVsum8KqFUsUxy+qjcA5Zw+1GEI/J/VmXQ1x84uWNRx
# DATA CaxH+j+ldc7zibM8vyhZdw2bMQfyi75KEmAlnqkR1SBIjm+m1TK3fJ1JAKZd9vQcH16ULoMGk8dCyi8BmB42cr573if8qOB5/5DJ
# DATA uvEbm+6XUwbLvjFCk6ghff+T0j7JQ//UR3ygMeTsGAcqJP2nOkziNqxqdJy3LnDGFVKlRT0tiIGiGkkKnV6UxmwJNFWyX+9KNB5m
# DATA 59pnl7MhrU6VsFPSI1tE6XLRwML4wPu/RN5Bh6st7lxkJRlP2OrWCDvEkLv5yofSUTctsuherzgyL4sre6WwU9N1ZF3paBKIyGMp
# DATA B+xD43EgsESy6jqsOxx2mQXzLK7mOVwTvWTEryzk5EDSztaH0PdSqyXknKnLhZ7kcsI0cQwg8lXRZEtSaozSunUyQGHqvLdyokRf
# DATA Zcd+YlZEGhRWrcYU30Rdk1CRjuMG/SQPrMiKFRz91DerTyQloVamKnqzMcEM18sYnQYr2kpYVkdUjV+/bpEs0+itOjasfariMsYS
# DATA LVaaA1ajwbI0DXR26aDBm2Sxh6lcO37rKWiTDSn6L9kFqENhxi7H06u4uP/2+T8xJiRj7HgwDm6RbGa3323+T6fdbXVz+T/tVnPj
# DATA D/k/30n+50dPltn8yTCZPomn1/7sdnGVTje8tbW1F3wjnc/laA2d8En8zDJoSCFUB0XIqMF98ywNX2PtJNiTDejOU2VE55fE9NR3
# DATA TGZXn0fTCfIK9fWnGd6izZ/TjEua4FjjZKiKkr6Er6rJXPeZ3WbqI1ZeUJ/Rueh58JBioqBNAD9cILMFLljFnqqDAfLAwQD1RLpa
# DATA G9gXQIuaWU0Pg3d+TKTCip2HaIwYX89tMgkwa5ISV7N4gMzJ87woxjq6s1kcqQg2WLWYS3VT21ZWW5IplqjaAJTy2LICEXR8D9gh
# DATA B35BbFfxR+ixVtu+wK5UsNtXv9PVolbcFddOv0Q6O4guYvPUajVIY+CZRZjOZW6oD1lT4yvS0U5LJKZ7sbpnrEhV7PktyK5t/57u
# DATA ycvijNHAb1m15tjOPC1eCLU2SBNZlT2ShQXRQSQk10YUxzP8IK1rOmak7kBLlHkuiUv8MwYG34JUoNEBJDM9aXBegT1IJFhBR5TM
# DATA s+ShPW1An3lCBUQECFrA8wvHWr5G11ZstWIA+WeE7/zCAqtkdaihLA+JSv6Fu8FIP1AOp4lMo8p2QWnl1ucVzkayZ5l/Yk3RmQHp
# DATA 5gB/VZzgFG3NYhDNi6ySg/37/qnggm6wxypfcuaQky0yLgiMGUXEWLKnklkdxeE4mFtlHIbxOL1pFFy5KivEwSZ7QQqIvJ/UCZcV
# DATA vYb0aLvUAuFtXslTifNzHnkjKi+dLmePwZwzMYuMqYNVFPyvMbtvOzND1PamMzRdDvFDhF2JYlxSBtgi8ghz1OeDdLaQvt2JKDq2
# DATA m12cq85KCH5Fw/xEHa+fsC7Qu0E0gdKq5pWQl1bEThU6IxmMnVVmtNzr66CP8oe/WCYxGESSqVpTrJgy+KKsyNQvbDBQNDfGaRAh
# DATA xywZDfCKRxNgpI+hMxCeDLDehlGVvbaST0x2CecKYlAL9+bOUTqNZVojKYZPLeVEvLxm4BwHsEl5+vKQ12uPiF3IgH45pJYVEoNv
# DATA 72yCcEHg4zDUmF+EqTZ4kg2RGg1pylzPfX0771QiL6Ox1pDhoEPzcSM08KQg6FWDKJnjAlZqxSiK//Ej+5L4IQcPqTOVsFwv7/d8
# DATA gkWPuV8+sMmvydHcJRU7z2P+Bf4uQuXiwsZzMJXsOqWVsE9vlVrCT0UvcdgTITG3A4VEz+aCbPn+HKw2JfPRlB4oqVxFrayubzXl
# DATA ROad1mZT+o3ANKeDQjtcx2uSwh5B1beKMEl7anlzRWfy841+qLuwuI+zUxmCVXsUNhEB5+5VIiqqGYp6yYduSGJ/AENeSYCfUYOU
# DATA jomq8TuPz8dmxuNqKJSAlQbsnXWynE7Jg8VW9IpWX8TBeHFl/4JNlrgjUTwd0eU+lStqdSsrHhJ9CVSl6y0P82T2LYCglISpGv+h
# DATA 4YfzOHhtcsZx8bMxKIjVtjDuAMvCfokUK+6Svd2j46ODvd3DweHu18evzgZHx2eDk/3dZ19XFKOUA8+D5RSLZlXnabqom+NvNt+0
# DATA WCTZYaiMgO0hLzUux+mwql/EPbT+caXmikG+C6qBNRzI/qrClzgLg1ls3kRSn1fWv4netjp38OeTCqfdNthHLKM3kmyQ3U7wKHe1
# DATA xhdwLvQDYFz84z1SoPYA0xS84GkPmJ3/BNM8w9fLWfYEqACvOVlnL0YFHmnw8m+LSdeYvEaQJmkU7zTTPp5k4AfZDvIOFEhg3gzS
# DATA 1/S15hCWdMTRirweZIBU7ZCTUdSoqn5R0ZF1dGShYdrA/3TA3ryK35xvb1rha5oHwGW9nicTUeiETqgAiI1VW5aCKb4r8LEfXBLC
# DATA VJ1punmFbo4xhZKpJgoYe9eWIk02PdE3LgSvh7GaJdFOkd0Ow6TlEv9M+mf+IF9FayLmdT5VAIorHUnC1/BUzIrXLc2lsPMOjr7c
# DATA PTx4Ntg7fvHy+Gj/6ExGs7wbO+RTqBK8wEHpJmfQsCoXGi7TuJTc3cdE9PeB9OrodPf5/uDZ/svD469frADJ6jOHYqxVGgUcPqO4
# DATA dhknsEGClSWYUAKU2BdVlxFURHP4pjFXh4GRB2zencF/e3d/hpzgmwYKH4cflBkuikVI2pdf2Qui6BZVkMaQrvlbp/s7169n00pZ
# DATA B/qSyQKf4Qoa/Cv2V61d2NqswVFBqcV94VnCgnrBpYd9CFs/S34W+z/yN/2P/Vaz3VF/bAybzu9d5cP9z3f3vga6O3p+8Png7PgY
# DATA WP/J5/sVtVHUTsVYs1HqeRfoZ0lGALPMNr+LknOJd37MOT2OqPdCCwagYbzp2RBEVXFPfg3Iu9aYk6iofMyrmRMR3IOD9pwQXkXY
# DATA J/ufH5yenXxtramBtYGmEKgq4lMjBabKY9W4fcDnmzFvRSk+thvJdOXar+i0JEtBvEQUmmNfjMUxXpjgOtsCuUk5qiZ1aXGwLH4u
# DATA 6nOpqc+AU7oY+xbpfZejwArwaQmzq3mK3/f3eAhzJ1UyFVToQM0iTRv+LjPuiGs5YaWYbCElTYKp9KW8Q3UfvTKsrtcls5ov8EIf
# DATA AFc/ta54yhYpGqrat+GZfGxLdbVdm8w1a6S6CpjIpD+mJFZlhsGzabpOBWFmeGVurH8DONcJEUuVjbu+ztm++JnJkoDQ1a7yiq/x
# DATA xlkOH2kTLSezrKpfBfE+xTI4gyALk2SHrAN+lT1QA2WfvaXVk1MtsBWsr7gfVBm3qnhMLb79xHKfluVEGu9RTjg6pHVXAEolDThD
# DATA EVt1HWSawZLEvEymb8jwq9RqJSqj6d7Z+C5fXc2EC56gR7HS4rYp8pHT41cne/urWKfhKXq9P9mhUC3oVaI5BdFgEb9ZVOFxivrM
# DATA DgZX1zelhxlekD6nVKfzRfo6lrKx9Ik4DEbxIrR65pVK5fzPv8nWKm/vntYvPoGvdWtgdsV+TA4jfh36qXya+35uvjODpu1Io99n
# DATA Y69wfzza/kbYrP7P0FNbFzet5bF1QAJEntuerywPlOXu1vvqXo+3V7YLHuGS/p280BeiTwkCxOpY5fDkuRfIGYl+hduyYKSY/Yon
# DATA y4sMoZZT4qxh1Gs7vDPTuS43wr4OMV2yko2T83oUPB+PUBetx2oHa0iVEs5S6B797D7rTjdyVmJFZ0ZblKHNVrtneFTjJI7YkL8h
# DATA iiZzVBR3e03NG78IcokLrEz6KSGVqoYQtkTjieY4/It2XNU+XB3lVRarymLWc7GDxOitWD4Bi5712/LhCb3pcvV5mflSld+VWWux
# DATA +7ltzzxW9/tsd+/Hr14OXu6efVGp5cArsb5X2NvSPryCtlVqKqqhNrP1PKsVtmbXWRUoNa6dlwtQiGhM+Mji+dsKnVTbthdWJe9t
# DATA q1Bwg4LG/Csved6FWsEBVC9GKOKv/h/5MHC/f7diJ4rbXUbinB41c1DgQQdLsHKossHeWgrmNtGg4T+omLHLd5tneFcTdn/NZsOF
# DATA Kn/h8kbexjFdegew/SyZVQ18de5qhQKQp7CVGPM/2uERzhV6Lx6jHIhWgNUnP99/Nnj26uTg6PPB7sneFwdf5lWEEj+K7SVyGxNO
# DATA lHliuBR7+P3PgKPsq9IGRWQxs8LynMDiqKdaqUChsUs22726FVnpZfCrubk8lXDGTAUzlqqVd//v+79594v3f/X+b9/90n/3z+9+
# DATA 8+6373717lf88dfv/yN8+a/vf/7+r6DN/8YPfvvul/D1l+9+DX//Gv++/1tOwELyUh4pJ0ql6jVKhH0cB9PlbGCMtbxD0wn2FPIq
# DATA 0K+T+TrLA61D5tOkN2eGcl3113UWOfyREpgLNjAyEOWXa1jmxiqC/vYWcEGxdrvieZUaxyxR7Nmjlvb244/ZzrWca9tl3rG7nPVM
# DATA uKTVMEraxb0+CR46jqcFm5zrDitzxjUjLAtnOSU9DnPw2ey23NOUe8ieNzMRPOFSKudKlS/N/vwdk9dT4s3Lm9zKuadfJ4U0nj7O
# DATA If2QB7ZmpXrEU/IK6JGUM3eKpu4Y7KT87jBJQQ+6RL+V93O1B1ccRyv2ihNWsDcMU8KOX+bW8YoUYZa65iy1r4iqhHDum6eeHwVW
# DATA Do5Oz3YPD/efCXAUVl/gDVj3OXvrasoamod3BcwKOkflnbvf/vZU8gHxn2JGGPRqwSMmA2KWpoTesXFU6rr+NkEg7IvEj5nt9/39
# DATA N3i6MllQdaP5NBg/kWqIRhnhvBq6HCcZ86UuLHO/PdLKEIADyHR1/IlXp4ABbGZ0syi+Vihzf32EM98E+CzVN3HSH4gK7ewHoUGV
# DATA T3DBrFFAdXQEqxd+7GDjfjc0xxufHeDVH8cnX8PmGLw63TcQlo1Hd4trlD0Y0DCTP0M/DW9CPaJyukiGBciu0AqwWr5uPHb3uASO
# DATA 2uOSM/IIZjE3vFV5AOjq+92HlM6AQfnWxGTQO5sqFQrwFtJ4WpWvxAHxuwGMxkSztrhFK+e7638WrP8MT4CZj4PG+sXbZr3V7t9V
# DATA 6pLvNtdOG6UgWQM8Rmi8PDn+E1hCoBi8B8asJOXb7/glbmB+TKGd8gQFyXr4vfmKnZwm1FVsnP6Q1ReGr8xp9UDUjrU6vJRFo4bv
# DATA 2VG7iYOoO7n8Uh6vbkshbi4lH6y0T2Z0qxqeu67iCw77zIUloKxmylxXlAmsriK6Xb4LPKt9+xLvdaB+Voxw3tS2KCZ54ICO07nO
# DATA tG6QrFJvSXN5KGPkQjQHjjnk+3Y7pjW1HUPciexo8o0UMwQq7B+g9AByDLhZEatdBfz+A9kCtRIzXSCx1CaJdCpj3donq95Uq+e+
# DATA yN/ufxOLAxqvAFpV4hDAJG+s55PKdyEuLL4ji7GtMIrODl4RakufxGmgTtNwkQuvPKaRJ6GiDSbA25uEZSN7Sj0TPZbhzpVfDY8O
# DATA BuiLHCxSznZH2q3mfP61+n1OFxVtexaPArp3DWz2MV4joIsZ4i9zVRoVjxKaYw/sEKHrUBqFgIqa2DReLubBeKAmqPrLeJbnpH/O
# DATA xB25Em92gPH3iYlVtEQunhwNajhqVgB6fjvQHN+iCoWVR8Sdt39PJrekG/pFa1o3mQKaBqpdyfkMmwsryWJe+WinLECQQ0v5mpH9
# DATA TYtmAobKKWc576UMkFjtxu0hijKss7JqLC4gxwTXjXFTdPLlBDJudJaoktyIXzaamDtoSVAbDTm10UWBPHQ9bwpYa4eD+i1t8o8U
# DATA Lpzghi0aNC1uFzx+vrLGJEZa6qYsB1w7DZdTpj6jEDj75F6RW2dFwKaym0GZ0iRSt1ZYFfXCg6qSZHS7fhfi2XknRqHj5UxrVmCi
# DATA ZfrLcJmMI/42W3JWKlV81g0oUxcpQ0ZyRhcp8tjRI63GhTEod0zvHwzXxzKq6881mbJu7q+BovS1YuiV+ykSilSKqOrW58qKuCi1
# DATA IM7vsx4uvGL2lBxe3bH0ID6DX3bKRPJ8VgKzP71mSDC4CpxL2qtR7m1uo+S8coD1wdlHZ96WH8sPsJR68ekCw5MB3bx4cPa18uiX
# DATA ZIIBnxhIcNjXgFclu+cIozUg6eTrsxhvNZYUH0lWt/nFiji5FSPnODKPVwIMks/vCsxDUfvHQ8MOHw3QRzs2fI9djGfHez+Glfjy
# DATA +PDVi/3HLIhSxo2NjQe/TxUpl49r2RgyezI9bMKKKu7ZNSUx6/bpJEe6KoOjVAqI6qF68dxl/DDJr/053Jd9XkGrNsU7KrInlRIJ
# DATA 80C8I6ET54vbEtIDmGVuJKVMkrF6p2rmVSsLapSLM91x3cJL+bJrED5iGMrXOqe4qLiGfrs0XXSF5KUgHGhE2w9MYjX8bjuGqe4X
# DATA pK/TTM7GKxntyPT7Q4KUdnOdl8CO9pUXjKVawYerZRzHpvoD2/fVW/PvVV/Kll2/fI/e5AxSvoy2Elf3q2ik1LEkS1xzVLryTf2A
# DATA JsZ9Wl0WXna1UrSaShL8lZZ6f6K/brVCff1dmFeOWl0eVrCSnRQCd9dt/x4UX7V5LD/GY/TOos6ptMgP1PQ+WOf87vTNshNmhYYm
# DATA Nm/U03xQqTwKohmROpPkPSpqZDeWaIn05Hl40+CA5MdgQGrGYIByfDCQY9xUtWFOh1q4gkNjd365xFDOS3pSjWItwnYGA+Alg0HN
# DATA ehODnoNAXqkCIhE8LLQLis3OS2LXcvtJZHnUVrxrnyEJr1JE8s75Y46HXNzfLWcqrJv8qoBq6u1UqODTAIsVKvfunApHS0f0B7tS
# DATA SY4OhyeGcpk1VCKEdJ+j0WKWBL3Eq8jv60Cct1oW6lIFJp78iH7sBJH/590v3v39u9+8/9/f/erdf8O8kF9gxsi7//7uN+/+Kyd+
# DATA SNnM4vEYEYZVo1DW/eNT+fDj+JY+FTzrp7cw4cn+GzyA+u7/e/dbGPuv3v/du38UGP4BBv81/P2l//4/wsf/RpD8g4/5KP67f4Jf
# DATA /gETVN7/H5Si8puG/+7/fv9X2IJ+/c8AOzT7LfxEPcHXX7//W5zX/09ZLr/GmT313/3q/V/jwO/++/v//O6f3v8c+voXypBRQ77/
# DATA WxkQU2f+E/X1K/j08/f/5/u/ef/X7/+uAXTxP2H9l6t4PCORP13g9bKkIX7H9z/2Ntq9XP2fVr/T+kP9n+/iHxYoWyNPtqTjrW37
# DATA a6NmJ9psB/1+Z6O/2YtHeLvNKNxsD9udrX7Y2ux02p1WczQMm83NXr8/bEcbvWA4bPb7QbMdR/Ea5j+ukdN4TV3Usyb3Ka6Zm3vW
# DATA qJoi/LCxsdnfVDmTawaOTn+r1R9FQA3BMAqaYTTqbUTDuLnVD3qjdgve2gq73Y2tbjRq9jv94Ubcb8atXjwMNnqjIOquqdtvqF99
# DATA 1WkZCP2tjRIAenHcCjaCIA6H0eawP9wMos1+HA177fZW2Op1h60o6gStVq/VamEpqyBqdzaCzihshr3NaDNyAbDv2iuDYbPb75YA
# DATA EfeH/U4naMMom/3hVjzqBr1euBW0441OCBOOOu3uxnA0HEVBuLm12YyCrXBzY2sr6Aw3Oq2tYQ6IkoJfZcC0YPVbZSiJNrvNVtxr
# DATA D0ewKBv9zrAX9eLeRrez0RnhJUtRMxg124Czja0WIKI9AlzFUau1sdGPR2HoQsPsZzCkKzZXQdLqllLH1gZQxlZzoxNHvXbQ7Q77
# DATA SLatDUBTuxe0wvbmxqjf7m0Oe70g2ujGgJlOu9eJtvr91lYYbbiQ0D13AxHCKyDpbHXLUNLstjZg9u1mezPY2gyDjbAV9OJOr9Xr
# DATA w5J0R/HWVqcH+IH9A6CGnXjYjMJevNXswHIBXZUAkq2AYKtXSiJRGDfDYXurOwpHQbixGXRD2JlAC/3NYbPZ7w1brXg4Cru9dtRs
# DATA BpvNTSDVELbrcNjvb3XD3EYBVRlAoOOi5VBsbHY2+yVgBEOgjRjoYbMdhd0NYAlbHRhq1OtthECLnSYsGbw63OjFm61uK9hEWHvN
# DATA rVG8EQadrSgPxvxnw2C6iio6rU67BIZ21B1tDIfDoNftAX+CvrdG7U6/PQqBY3U6o81uGPeDfrO/tTUajYZbwVZ7qw9AAUydZrvX
# DATA dmGg2/dGoOXcgB29ApL2Vq+3VQLJEJha3NwYNUfhMOwBHxkBs4Bd0Q9a/ai12QWwes3Nfhi2+s1ud9TZ6G11+kE8AsptdTthUAJJ
# DATA BlbXqjXptDbLiDOGJe6OelvDjSjq98PuVh+45KjT73ZD2D6tYb+3NWoFLeAgrS6y1ni02WyGm3En2ACGG3RWQDEIgZmN08sV0ACl
# DATA bZVSaqs3HG2Nut24GUTxEOloc3MIfDPaCJtBb9jZilvdLvCQYdQEUt2KQb50mr2gOxy2wiBuNV1wSOEfSFJmsrhdtW873TIGEm1F
# DATA LWAMYQv+B/uzA1uzE3c7wSjudWFJ4lYEvHW01erG/SiMonZrM97qNFubG/12K96KcrAo03jFxt0EUVbGTjuw4MDBglE7QsYVbW72
# DATA Ati5/S3YnMDDgZG2I9imna3NYCOCpdragu290WwDdwW4c0yMq5cOSJ6vwkWrjEpgN3S6wMa2Qti3cbjVA9beasIu7cDOaHY64bAb
# DATA 9kdb7V531Izbzc3RxmYMfH0j7ONNdHleaptdq4RdB1a3lKm3UcjGMHAYANsI2hsh7IsoAFbZ70XxVhf2bQ/ke6fXCbY2QNj1gPPF
# DATA 7SiCl8JWdzUgA3OP5QrUAFMoI9mtZitoxsHmZisYdjqt9iZw21bUbcEPW91h2AKMAIkON4G/tPphEI6avbAHKkgb+DtS8T0gRSma
# DATA 2KtIprtRxuBana1mF9ARD0Og314EYrjdCkYbIGyAcQx7gLatXrMH0IGk7rWA8SHUcafVbzdhH92zVKaA4Sqeu9HslqlJwD1gc7RH
# DATA rWYnDjoBUE0fZVsfiBn+C4oiLGB/FIB6E/dbQdTZ7G4NN2E5wxHgaxgM7wFpdo8wRJ2jWyqP4f82om632w86sLM3gxhUpuFmFHd7
# DATA XSBmYMTtIUDV7jZBcY2GzTCMultxEDS3gL7DngvOYrxSGHc2e2VspbXVB6IAeQuyddhqd4FswjDciKMRiKV+MxxtggYJBDLqRO04
# DATA gF0eQcsNkMjDXrO/kaOX5ehmcLkM5tEqTgvkUMZXRhtBawO2bDeETRS0Rt1NUHmCoNcKgec3R6MeKPTRFkAFqjwodOEWqNLhZrcF
# DATA +6rbzOsk7CRah7VYrRN0QQMvW4wtWGJYDBgrDEYgc4IucIz2qNveCoB5gOEAWGkPQ2Dzm8BagYJjUNVAQI6ARKJ4c03ffEDArPHN
# DATA TkiM9PWaL94lKmy0G+1ma8278773h38fZP8bBfzf4P7vHmhnefsfdLs/2P//tvV/P8NaEcHUV4cu5pLwJuV/sXRQMpksSeOo++lo
# DATA RDXSmJ78MMV7BO+r+8vXc6pv8Xw+TdWXy58lM/UZL7oZJ0P1NUl/9+LAV8tFMtb1gYM5+in013gys79zyWDMTzjZ3TvDWy/KHGYV
# DATA 7/nx8dn+CSZnVL6Zft8/2X9xtLv36vRs8MX+4cv9k9PBl61voNn+0TNq830fPg1Wtdo92vvi+IRuNCdXLZ4Qmw/Xqp9Oan/OLQef
# DATA vTp6drg/OP1iF9jsTsW+BaTyg7Wa9/zgcP8U01Eq+Q1e4TxPUVXxm+2WyDvNy35z1AT78uKKsdjwHW3I0u2RY/UpJ0t0S8v2Vi58
# DATA 2/JyBsrpuQUIZ9bIq3XAwlOtjhFaShwl+LtjHdOELAnNd1oWjBI9ITHgnO+WKYW/i58MP2qPVaXmvdj9yeBk9yssLd9zi2jQI1xw
# DATA eNbOPcqdLIuquNiqriFW5o7iEOCoOhUxJDJEz9UVJ0O+3KROBK7L1MltJVan8q5s24Yc8aUGmFGtLsuV90V6D17H6rblbW9lUboK
# DATA 1ZpS/6l+ur1unX7A7+eN9Qv7p9rHtU8rKkZ67xkHub9AmJdApYszYb7+AG9IiNV1HpKoiWGfBV0dWa2sq0M0lHsxSviI2GI5g82L
# DATA NcYxtIIRXim9iPWIkgzQgfUcuXJMtcV1imrefdUH1NlNA40q3dmo6K6ddWQY8E6ahI+Oze1X8NZfxPUwTcdV0yn8as1El8oGUqFN
# DATA J+hkibBjExg/VqvIOzTElKYq88ia/yO/dd9iPNM388lyjNJ0Ec/NGSXhtVh0ZOqE2ehrXdr7cp5cpiqD58secttGPI04ewfY8oM5
# DATA xgfmdqYyCNVCkThMpvLwfHsdT/Vg/xcMEj4vK6GMYFXxoZ1VhCLj2e7Zrl+RCor2xsCHe7t7X+z7thygDaK+b7TvaC9gv7XaY07W
# DATA v5rGb2Z8b4gzS1+uKjLrgfNikaUr5TARUGbhvWv9Qi5kNDqGjBVMQ1AgXH7EyznHy8NnVWZD/ifMj4Q+FcQOjcrbOQgtUq6dN2VJ
# DATA qsO1ylrtvHWh2SIVh9LsTie03DMACBToplxMrxG8zQpw514HP8NwdXtXmTrJgaqeMgneJJPlZEcxecMhHyy4mT9aXsT/F4xtOu2A
# DATA FcMwJ2U5DuZU08Gc8bcOnSM18gDpDNa9AsRX84MMm8XBxIxFV+DtyM90CqEqM4E+Ww7tkHAAriDPHwEv1TpbpKk/xkwbl0rysk5f
# DATA t8B1MqrzwLpkAYfHH2D0jXa/t/kYXElHhfFlxtY5N+xZH3eORUzinnhbYSuW7tAWYVPHKv4mDFfRtTru6LpSePVcvXXx4L56Nc2W
# DATA sxllo6odpeCu1P71JSxDp2Zy8e1lbTlUjnarRnOQ9UFDstCiC8fdai/cMWPdKdljlZ6ip6rylOw3XFtSuPWpQi6Joo52yjeksfvB
# DATA zMsVtqIqNc9NlVMqAJ/KKaSNlSMRV8+cEF2/gDWGn2a3fwkafu0vRen8S9Y4vwGVsyZHRx8hDh3sIlBUM6cgay0scrEKjUREGakt
# DATA sjn0DiDnEu+Ah+kCezDVYz4UbpUz68KNyUlV7phhwZzsTM4dLhRcTf+HvtMI6UAx7A+EAwvlmd2QLSfu8I4OyASg6nYghYmV8Ag+
# DATA xrS1ioviVrBkEVeKl4QyYGt1KUsmZRMdOfgWV3+bRRidntfVmfi0ji5yRmfL5QDP23KzRy4bk7THYpUe+wyQw+H1Nr5TlobcV1cV
# DATA JZEmYVcuEvbt9KIr/rLVQpIC6xS5agbxZ26RVxCoeRm/up8PuA4XxJPDEPwo5SJquA8qjogRVvPRjhY4GhP3n2cuant8sfgK1uP0
# DATA XGRB+vJLWxxTaz6yUivUm5f7LxFyl94t5BbalFeKWk3y6mrGCd5XCrizLjpdQfz6ur0C2QD7Muc5ZOr3EJkpHq1fKkm+LXSAm8h6
# DATA BTaB8kXVWWOp1e0NajWl0Wv54hhSCtHAsKL+mTnSLSuJe/Tjj2XmCoZtHOOuuPz6HKILunP8TlKmOb2eFrtq0Ypa61q+vaoC10NQ
# DATA ReufDOMoymn9llKdsxvlzHjOdsxX4LvHiKyD/go2gm3RiTGMg0bk4KvwPZdobp33ty9KDELHCKRtsNrkc5QjNYwoF/IVmX9vVXHV
# DATA 1UJH4a5E+vwskZP47KltDHsdsYpkyLomVytfl+wDdOA2Pof/4PFl2vfp8Kc7Sdr4DNf54LjKfddKLQcgqZzhoFxfecNBNPdHyLx9
# DATA d5pZQewpFVDOLNMsxDXMhk7JJHB4Pl2wU5lvsxkkGdgGlglimFxBquIgULH8WC2wQXlAuuLGQ1ztDOYA4uo2v4hZzhHBnZKI5O5L
# DATA XQ78DMxGqfSrX2xI6V7tZTRPlOhl7GGNkScVM05DVx755pv8z4/zQOA14wUSFTxW8iddULhYI1xYKI/fkK+eZsZNakxZ6oaOm4E2
# DATA 63ZEq5qls6ric7VV3F2/5rB5dVVT8blWqaZRPC+TKWEAQsquhveQSEmXi9mSzg0Ywqw9QMP8jiLdmxWUWyoD5ITjQ6Ig79WajlI+
# DATA aETAnAXzA/ilWtTnsCHRW50/IoTqI0Ys/B1HW6j7IAg6HfhTdiwHs/tpyfH9uo0gV7pYfFtzOv6tSowMrbJ5nGVVxhtuYFK5saIC
# DATA QbXT1BW1RWiwoNBV23BRH7LPHnTdUS8fatXQS37OHhMwP+FIFHsOqSAKNm7I1JXrS7vY8m+KiDNiCm/kZVSeJ0Dfb7bpv8i1m80L
# DATA 1Q3bL/QAj0AF08sYveO2JKvjC249SUuaQ0cKCgyiKT2N65dzlEvsFGpv76VV3mrtqFamnbllQRes0B7KJ/pTAx0IXGCD9ZeaZicU
# DATA uxP7x3m7UqLBKTLJGTDanYL6ru7py/2T04PjIzUwV/ZosE/0Ma4+6VUKiXE0Q/1WYlZouZgz6ixr7oNMOBcTfHfQY4y4x7BC201s
# DATA P1UkgjdrU6UNdZ7JqQK6YoEdwiEyNGVVnFX/rjFFDidBjKzfY8nEtne1KxITaow3clt1mndLbq80dd2ax7rQsODjbaXQgWbiYutt
# DATA O7z97l4B5Li+and31sarWrc94CTr9A6GGNW9Tsh+poudtr7UXfE8KYdccAGo9X+ki99yF+ietbffskn41LZlAFnP7mcdNec1glPd
# DATA CEmt1RZhf4HIjgGzRZZiymdjeJX4FlbwJ0XelrGpOtdoeoT5SzeycZmjedVAZd3xRnHmb940mxzpMm1W1AF6pAg0J9XUxUm6XzaB
# DATA 77n6SzQlsI+7XTndpwxc0w0gzlp376HCOIUT4KZxWUhnZf3FR6PhMp7G6rIbL3fratHnoA9S3+tuUOUnXU+DOgOoz/3ZhwFLzgBy
# DATA Ca6XoGLF82sutBUFmBESWUA3fKkU51PiSAa79FauuqF6mLneJEkJd9hTX3IY6AoGgBd0XViqERXRXJgcJkMijZLyRfm1rto+wfvr
# DATA x4m+t5oUYsw1CojDUDkwlYSElImfMSw/St7sVBpi4K1jFCSZ71gbqLaasn5HZ46uOW7gFHnkMCHFtx/znnbidDpue93UVPtXW+7e
# DATA 0glpps/eqx7Ki3YIbQppot0T44fSm5rpSYMy05TT6C19a+zv/+TgFLaEfAMRvv/i5dnXd/eUWCk8+b6/O6W7lqzgN17fNFsOx0l2
# DATA RdsgQ1lv9oC6X/QqyUq6m83TEKwUPIxP5UMWsGXiJTAFvtLPV8ElldiBxR8kTa9s9r8LM7qfIQGlqOPuJbyJ66EQ7ssuiP7XZVWl
# DATA 9TFw8poOVxdIcJrl0WSeyO0V5h6Vj2xOYv2ukKvfRHp2KsuY7f9onIsPRXn3gDSQhUqmXUklGE6ObMwni3lsbSbb1+CqHis9GUIk
# DATA tOGd1x0Prp2mRC/ocD2YlrXfS+GBdKZozS4dgNYB1VPDGEGlrvWuBwoG5GsY3NuYsPTo1hL8fXRzpKkPg4cXpNj8gdIGqpqBRiRV
# DATA iyAEGrIka0vXHRA1elz+KuPcetcx5gud2AUPuGSB0nqpqaQJWQaarnrA+ip/sTRiBonV4trDhTCYNv8XOWOQT7397vP/W61uu1/I
# DATA /2/1/pD//138W1tbO4mxQpWfLWd0YU0cWZWROYdbalkH6BTAhNAIGoeobIyWY/tu2nvS/Sld/wOS9JdD0Wf0L7f6I/pcPe9k/+Xx
# DATA 6cHZ8ckBZbrzgSQpAYP+hsurcN5I0ifjdLEAk/6JucBWl4kp/JS/tml1H8XKMk5/JY/zfY9T0MDKoMo/KLnFhTvjMjf3z1VVwin+
# DATA kh+Gfoee7zy+cZGQauHzarGYZdtPnlyCLrIcoldcD3eSm8SdM1kD5qO6YDjuvIMXu59j/cHcOQjxI22fN9e3gvURJ//UvGf7u88O
# DATA D44wB55iuCrQMkuzhKop6VsTTPZf5Y8rzrVyhWiwuexa8qX/uELBX1UIPd9qLs22dTMFBuywYDzAktxV3lKYTp4uKOOieNOLLuFj
# DATA 3WtEryG4/L4VTtBp2hgFwodcMPIg4psa83EHhVcr+mC6IDXU6pHvLmA4H7gJx7lxtWoBcgKLcBZcZqaC6CeF58/ImjZNvOI9itYb
# DATA j7yeIZ1fUuDLXCvR4E7kIkur9vANek/PYQpSrG3k3jfIxR5tWqIadTYLOteLWCjIir52ubzB6cJR7nk78gzMnY+yFa3Oaxf2ggLg
# DATA +WLLl5dU9E1GStgpnQfemiUd5OLNYO5ZvMv5U0hGoOmAZilZTTgSXRlszcoPxlnK1E4WaCYuMfg9CbI4a+R63b1OwR4MstfY8zMq
# DATA PoieG+4Az57Re9CR/1PMUObfI+w4Ho/czspXsHRunEDv4kOelmDvoqS4lqpgaW0cTK3HkzBJuGigmEN3M175XKvZnrGxjv0pytpe
# DATA cQNo6dqX3fq5Ep5z8+XCjabxS+oID6G9+jEqwXUS0wNWhXO5faj18q0PG02EUzNc51Zy/es6SenGJIXpYpygal2Co7r64Y7fzDty
# DATA z7i0pXIZENMT7RQ0jSCiJBpQ7kF7j8xdMuT42LG0hsZ8Oa2eS0FLLNKH07uocwqYOHXDYLbAC6BluvwjRkrURwZlZwLq/kazbgCv
# DATA OVkoasRsEUFrysPpPD4RR6gelgTWGJ6hgyqOMj3ncTJJFm5uppVhnh8bQLJWkJfEbSOrPkS+D7YR546qm/f4vi2+ZNQJzUozjsya
# DATA 6dwm8Tjio1B4GwG8uc3vc8xXxsJahAOWWsqkT6h8vZBeRdVZDLiwoi5k7qRIqaVmWVS4fO5yni7p/gQ1MxjCvvJPvajvzpaxwXTE
# DATA vMf8BTJv3zaI9u4wsfhj6twFx1kR3bt74WHVKr3INT6lrO7rOJ4JcHj5ATBTtW/oN0uXyW8ixGy7WcCFg2JFnNaQlm0tCY2Ze1SB
# DATA /M7WC07c8L5Mbt0fM8AH8xNeyn0EVlV11QVykoR9hPZtsfmV49RPVXbcTofWsKy+xNe9R9pOQ0chXaYa4UE91qcmouVXatYF6pqT
# DATA IwC4rtsPQh7lwNakqAYwNKl7dzkzpduVHTcskUGF3sflu01VOl0A5wxze89leNaQdJgPbfb7WJzOUxNjEuc+TJdTsjQdT6Q0cPTe
# DATA ko1thre0YD5sjPfNgSC8B6W8mVfiU+kYO5JTNHL04bqjE04/WLFXfuP8rv7Rjt7022UlOU+0zBQUAePBzRNtrxaO7IndAbsZWX88
# DATA n7ve3iG0e31vONI1A0q4+IOXoH/f1+JtBO8jytYxIsG2TBSPY7RpnwJP8akIb12xwxkQIaUOSu16V9crrO58QnV49dLUcjobL+kn
# DATA O37rcUFKS4841R/LwpayPKymmDWRWYfpcszX56ETfnyrFNtksWpxuL9RZQ8XFUB+K7Df2d4ZbSoLMTzV1YPp1nTFYHOUUql9G9f6
# DATA BxfhtU2iDynoy7IH45p8FdOOslxXtEdWa5XnZQXYel3ZkA/4spWkdsviiktY3dVGX0hm/6/nHNZFGn6PYzxQ/6Xdb224/t9mv9v/
# DATA Q/3X78r/+6VEVXU+oHAOuciLna5i+6PCAhY6M7j7/L25ui33un/r/kuww16Cyf1mhTfY8v1KvRa7/gQfdCa1Vc5ysddhJ1+GwkqM
# DATA 5nvXSNO9/yAzJSZdLaevyfe2AJ44DibDKNh2jihY1l4Na2TkI7QMkVIEqT/3yBE/L6mQoULeHKpaBJfAjzKwfZTyI5c303xMlMxK
# DATA Z7e0fGrwRBVm4ctAior+GBa39D3NH9fZSbG6CyubVa7W5CRDrghAJwicx0J5/BzmeJ86+e6/vPsl1/ZWhbz/Af789v3P3//1u38W
# DATA ylx/95t3f49X2L/7JywErit5CPyZddAvdwW1XP5pn6kzz+R86iPKzN89OAOqNS4zoNLjWID8Nw/MgBKnSTt9G5xXKK37YtsPiEgD
# DATA JFAmDZ4TfzYXCQWyFHQFJ98ktJzhAoNyYK7qs4Sg5ERPLcQV04NmCTrekGbOGR/uPeU4Cv9MzgjBnePD5IAtwaZPg9OFMsnUzoJO
# DATA 53ZLvNEhWVgN5YcHzwK++78UXrmeO2H9N+//hkgKK7nDJyz//v5vqCb8+/8Ej/+Rys//M7z0L3xksKSAvhCLBSIdQ0BLAJibulOW
# DATA CSiYRL0OEk4wn8CHuwdh/i9YeP43SOTv/h6oBmH5DZfFx7L0QClWYXqsd//un2EqP4fvf7sSXiIZgLBuIgsE+3kO7ovyjDC57mxk
# DATA BZbe6lHu1t/CJr5bB3tk+Wb9LXZ41wDO3bj8WSWXjjVTLozRPUEsq+fttwylLvx3oQbjYSoFK8aEDejiPFoCdTLJesjGhHO+9zFZ
# DATA ljY3goWAZfjVu395/3clu/gXlVrZuasVd64/Eh1/LNGwCl/Nnj8Rb6anL9xkB8aHTo0Z7S/e/SN8+eX7v/bxD34AMoPZ3cuzHn/s
# DATA xYXYVAHA29LKKwCoWODKTuijioR98KxhS/2dT3vt1zRRvh2Cf4a5//zdv8D//eIRa02s+H+w9+7dbWXXnWD+5qe4knvl4qpAkJRU
# DATA KhsSqpolsarYlkg1SbmqTCEYkLgUYYEAgguIommu5cTJpLPi6SQ980evntXTk9Xz76zlVFxJxXbZX0H6CvNJ5uzHOWefx70AKVW5
# DATA H3GnS8S955732Xuf/fhtTO6C9Bv7Ri6ZmtfYGyW4euJ5iFhLz4mm71+39gt1AFaYfRYrvdHpECj6Ch6JleAw4Oc0MweT0am6EnX0
# DATA J53ZZMDklLrwjjkl4iuSTqicnn0gMDjPZQHZixFi5Ii/ZEL801f/qP7+21dfJ2qGv8T0I7/ELCCwE3/z6qvk4/70k9mBH8BdrqcU
# DATA Y6AYV0TkyiSCAxbZp9eI4KDB1G7cuHWl88KbAQbw04pNwiKgFkh0uIpa08NpKPY5CX2A5GVNX+KrkBmXRH4r49RawY8io/wvyBB/
# DATA yYtEOVU4B0qiForOiDozCdaq6GFCtbqhFLq7+1L0avtGVGJNrRLOtA+/OQUuHzBI+FYL5KF9LQu1cexacgLhhDcusoa2sx7nN27g
# DATA SycqhjtipBLMwIqCh3mnBREvHkb2XRUm1pvCoWvqnRc9ktAEbsmmu0E1sAVatDg7VI3+YQrIG2OApnHKraheavGp2oJuQhfFN84I
# DATA CIWBJs950eb8oOazUcHkAqWBtHJv/U0owij6Ks+MQytINlPFQYqD/Ugpf34msMlwVHPcARypk8fkyJ0L1QJ6t6CaUCqNjPo/YK//
# DATA RA3kr0F8UPJdKHqqR18osvIz5ENfeVMC4qv66vVfiKMID52rEdIbA7vYPzrrcJwsA43JPdOPXK3FqBZBMdn9ZH1ZFYrRPSF4f6FW
# DATA kki7IvJpWeAydTCdNJX8+JbD7NF6gT4Xs5PaCcW6m8ysotx3y3hB+S5+9UV08GrcsFb/DuWK3ySQaQtIpnrw21f/LOQGoFGFY+dc
# DATA MKCfRXNHp1ITkfEhqwRH837R6R4Uo8Fsys7oaaOB7lH4FoAui5JYfs1DawZCAMMCBE6ABhVYXABTFxoUItXuUPPF4ufvcPv/PIlO
# DATA 7JdpdFx6BMVCTQNv+wKYGOQfU0fpLyEDGh2nSzWOLYLO2otxB/scOVHEoAlSo5Pw8rSyOKO/Hk3CXR58rGEbon4I5TOviIZT0Rzh
# DATA Vpd1zMk17mh47nTpUA9UAAij7y6mCu0zyaHrWbt9icOHBMbIKUANfwnM4dU/wEETFNTQ3K/hRoPHUoswpRcaYnBIHctwJsTAbDrt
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
# DATA 7QcbNUI6nnbgnfWZhYJ/mKyOFFssh6YHpzb+WpEWuHmP8G6bq1+L7Jj/hLfUX6h5VFdSunf+Cn1sfgs6pN+BfRmWRV1Df61mNriT
# DATA /+b1z8j+DrfvfyI/RDTY//r1v09dIMgOzzVfVXm2HSeLFB6lTbsfAQ6UYkGaCcE/p6hX5Z/JT2B61tYwQeMLddcCtS7PhnqAV0yC
# DATA m9BP1W8/CUi8X02rS1UTWhyqI9DnTqFcN5xCPLgHkD0DnYpwlc3VE9T21rh8HAqbswrAHjkagVpdE52CSVwgP2JDrgKR99Puw63v
# DATA u/vJ6E5NkZ2Nj8Mi5u2DzZ2Kt7vb9736SzWuixNI2HZIlX4Bm+5XckuSjVxsyrgjYUX/iHrJR3Sq3nuPDBylh+cSA/s7td9JufP3
# DATA OKQvk9d/RkQNXHKrB6SOE3p//yP77+qJgI8UpUN7MyiQfgUevOoRubzVRAN3VpUA4bXyVQL5O4yTR3c8Hpx1XGpH/0BcFl7kHXaq
# DATA LylYpFmSNwTliBHokEYFWRqo/D6d43Ydnm93dh5sbz38XJ1V/KW218b9ve0d82Br+6Pthw+3P2UwVXkJ5fOhih3h6bBtOlbGmnPm
# DATA xVFHTaTpFJOIdj3RT4g6tJ0dHhJkbfEyFTFJEhURUYqnmboszf2KvATR1efX7G4AuwIIMPs6Aeml4kKGcNxqcUXj2ouA3sVmFaac
# DATA sPnsWztcPQGE4IBtkUe/Px9LUVxFVfnhQEmXTsscw2OuFOyvKDQfINB2+j0J4h5EF4R6NbGbyLBI6YBJ9ZL3uBmu25lJG+0NbXSH
# DATA 6M7lrTBjaDA8s7a0rqC+j6wIdS2tk3miqmhGKZVsNIULSm4+CQZZABx0jccAALQRnxFHoouOghyrnN4yE/Z6pToc65YYyVJQtXoV
# DATA 1K2eycqdxdRnzlOdLiDR/AdFIf8eJUB0HdRtw+daYAx3SSblO3vj8MeI82w7aWea7bAQTQNTE8yhCSGCErSpZkON9dpLDQXKvQgk
# DATA MqaYn4vIc0ooQyrxNVkjEsWYwIbwa3KgtmYT5Crouv8P6GCIvoQoemMsSSgy16mHdXCG5b9SQGkmuQuf7KegL9jlh8YtlTGXO8fq
# DATA WqhvcSaeFkiFy3WEpzYXVnOfBTIwvsOH6p4NuBd876aP0IrWXKEcNPSEgo60Jz1cfNyboqqgAV1E+6OadupiRbv8zUzNgrZSw++x
# DATA uiyfjiY981vdJOav3N/YeIo/kcoT19SFjONrWFElDvwpecATg/gpcoTfJLiQShDhuCUQ1V//BZqc/rn8AmpAxqzKolaDvmOsnl6m
# DATA Og8P9gL89cezHJBe4c+jSffZiU2j4oALlS0F4xVpnDRVgL1SNFYMBkh28uGLGqhkOXm3BKh5np/xU1N1LCqtO1Wdh8i0SfpHtQ+a
# DATA +UtYkf3k6bT9TvYB7AMbaqNq5OgZeH2j1bjxr1JJRiFddg5K7hrXSihBIEU1Hnl0FV4QYB0kCTDlKWQ06TSh+0BDWmYr6sqOBt1n
# DATA RQurrLAncP3wj86ErBMhY3aVd8IG+JUDtas+5wkfT0Yvz0j9Tf1wDmk9ed4f9lrpYbfXO0ut3sXMbe2De9dEWtHGcjtzJ5eqo/mt
# DATA fRCUZQsn6BrBownlUZY1DQ2p+Qnch6MhoqXpD5dcNCyQIGZDuwzD2Drw8HgJzORvSqcw3Sv9Fzq2Q83vi4RDLqYWbxmYNQp9fNYf
# DATA Oj7v+tDxDoFJOcn+qPa0uIHo9xM03z4t3slq+390V+3V2t0sgI4U3hA0Hk5miP+os4QLQFNHj24i5h79fatNOy5mQVKiGHLDVeGw
# DATA OpSALH5uc9yHAikGQBLAp4LwHkLAQLLHU6Y7IgHfcRAVxanjvqjO4G0uPU8pEpUqgUf8t67pXNcUZsNxg6sA3+OIgqxkT+j7iMPJ
# DATA EPk7TyhVgeftHPVoWJUb6409f8d4WDRw00ADWbLsP7zwLrc4jxrPDbO1h3tHZhcsHG0i79T5nOfvgKnA7RI4xC9RgPgSZAUUEr7G
# DATA a+Yv6ckXIE38Dn0VvlASxV+rp79BpjPJIUYiJwpyV15i8CIDlxgK1UCFknnz+q/ScjA6k24TAHXqiVDLBHIasSSjGLZKOCCALatP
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
# DATA JvE7G2M8n2zbsBI4VMB0apQ61SnE11StO77WWlyl/X+pC9qvwKT++i/YMPSlcxEzlyzTFlzjUNGnSoHuzwVjAGs+XckgcP6vrBOK
# DATA XRfnboAW1EjXMbmV/cTo7GGigT5rUQeJ/WA06x0NuojrmD47BEKQLehU80uCO0LtJyDqGJis36Lx7O+TvYe7JYNSSz2a9Izqmm1A
# DATA C5iZrMpeb82Fp8R+YWYEMOqLad5FSwbcDHrdgfryzWbgp+SRATrfP4FbOlzj/fFrdxPTJdfQAH3eVe8eab90008z/ppznsz4nMOU
# DATA Vc4HtosYMWLg88f9f6Jd9BcEs4Mj/mRv7/EugIjAH8s4/l+izQIBIqR2+xceFoneHGA2/SW6p/zcRGGUT14JeBmMdcHlXWx1QVvy
# DATA BWv3v65a2y9CDf4vXv+53220cCCpFPQMftYMWTUbm374eoDIDnlM+cdu377FIsDLSfcs2oik1SSLy99zmtqkwtzad21zGsrW7sRW
# DATA 6UYmPDuxDrhkfmm9ZtgWfqKHsbvx8KPdvY31hx3ccZ3H2zt7WlrjKmU36IxFWqyFndbzbh/IjAnOK2/c+qxp2c0bzidq0Xe4iJbS
# DATA nDNa2dHwSKNzn9/2YsfCa0EYYjCYGTKQOJuSLIfdcR9XAuRvu4Prdp9d+AgCWB0aSG8t5njxX8hM9vqvkvXHm3XnZAGkCmOs/CL5
# DATA TDUZuOVYVBV2y3Ht67GtgXnVK/YU3u5hEIt0/8j0385frNILa9j9J8bBEWZdQwl/LakrU0Kir7seD+ABursDhvbd1UsNwPZffbhI
# DATA H6NU3kSrFsfdCVlk5niAsANYzJsDZTXnjhQxwEOt5IXgkxGRRxojMH0h3S+vr/CitL3VW4EDBxb4rdhLnh1AE/1N6WCMBjAZNWMF
# DATA dwzddvQk1zIGnjV3L+BJY7ySo1O55MXfWHO8mABZ6ZMJJh/YT9XY91fbl+tL0JqcZVirBzTMsC5eSfIFAMLFJTPXE1tNpiuvV8xJ
# DATA 1QCFBEAL5E7LfvhF25mM6k4ZMWu+nPEfLYZU3NBT6Q3SSF79HYoef4F+a78Al4MvsTgF4JKrjfZUAAzSr/FTes6C6y/44a8MKBdN
# DATA iXflUg/RBgIvaZlSPQv2ntYys+HeWYxw7ojtseDdcIr+X4zX/VM5NeTViQhc1s2ZPCsECwBiPxsLnyh6QG5ZfOKWHejVOVnC6XtO
# DATA Rq/zzYOXp0xMb80qqInBWz/5TiP0s9Y0IhVryhtOqqZOPVH/Bcdp2v5Ne1d3tS6kUW4m5xeYOBBuU+YnKViayT4oF8fHANrcVH+Q
# DATA NgBxNmkg3C36kV0IVOiKC7IrWNTi17D4bUSmXWEJxgq7vkhcLep6TltzxEwyolnfhPzl1GlZSObaw39OFf2j2Biutfy6Y9IaFHMm
# DATA xgtHRWURVPERr0DqGSrDloXKzu3ARWA4CXqjuljRm7IeaZh0+PRD7FgrqJoExnXoWMvdCeTXcHSk/gaLDF8ZXK5wLU7ZOSlPKDPg
# DATA Cp2bzjtsWZ+2NJoSVDrHaQAaoZV2VdHqWHklBIqkp5VWZdktB82PVTrD+1CMrKSeDXuf0YBYtxu1CJipzBhbnyvXoVdhmzo91Uso
# DATA g+dnmfxgqqHBaTTzrhtUL1/DSy2bdqMZ9J160hGE4GiSF8c1HZxvel/3ZbR6hfXUXysDfUGupx2isy1Xn6inO14ljg6OpOl25LVA
# DATA X0Pw9cV7aL8E7xOCwe8PG0U+5bwptZQz7pDVwwUIQt8nQOnBj/28k5C9HS+cM21RoGdp5pnHsYRjHqdvTPJU8AckB8LUNOeIBTKV
# DATA Erer9sjKi+5kZdA/sEjZK0pQSBcP6fivRqtihACCuP45eez/PYXRGTwP45vvK2r3Hu4q6ek/S7UNCUtf4p1LymFfaGdN9d9/L4H1
# DATA cI61HeM8BR00EJmDPqa5STmFKXFZeybVaT/MJ5BIVZXh+W+WTg2y926vMxoOzvTFQgBQgtFt0P9x3uuY7bLPm6B6Qav9VbzBEFvE
# DATA DSDSoa5oqssb0hlzsF9W23K4ke10Ud2lyPauGiMgVom92RbZaiHOQkyUU3E4oWbo7nkp2c2KdrmZE0Ajwk1akB5+YBBucLJtRIvZ
# DATA QTyvJljM/04nycULs325TxUiLhIvoL4kIjuQJbkKdbdxAnEXjJn5z74vGsaM/Tmqer8G13Z9rflVZXANH+m75In2W8YI/jndUsh/
# DATA umSunSSEL8/sKZhHv/cNFW1Hq9i/SQBMjsXUzFvmbaeO9n2LzKyjjoqvEa+z54xZYlZG876AgLacBpPvmY29n+5yD9wt7liUH+Fg
# DATA bQISsdUf5GAlQrGner+zitF8yM1mgb8o4YtiL+ksXCpG0YRMoA3t585egRstsAD2tY9vLx8nzlk57pf0clU9FseFc24a4UxNafi2
# DATA 3G7LQjQWXsd4LBTr3dg/WZcvifR6ee8xbFD8DviAV4Ks/GpjuUIolN6f4zlRT4TU0j+6tABXsmo70v2UIbQ8R1UNSv+/kQXN00kg
# DATA uC/GmIeajq8XYd1fMeq4C/8VGJysYSky8tiA/TdaCMDPHf0slGSPFruC3t6g2rQjhZAwvRdYT3A/8YKRw4CEy/inYNNevovS7r25
# DATA swpK8byl8S97L9EHUwpONXLWb4AnypybirhQCVco8N00OAGBklroNeLL5pqRXY3HHAfg6P8ub98JBhH4jyyy4UwLrACp1rZcQdni
# DATA OF7LFl3/cLPOTn6ysvRD+l6Ie0Cj7aG6zBlPPWb0aQU2v/qlFsx1UilZIRMgkD/rHp4hJMU0Zm2MrrGbGbRVMtyg09Hxa1NRZ3o4
# DATA LgErMC2JZEpGSqQBLM6d/1MMrlqR9S3ouh928AvvRnUXaDSHVjMdf/23JngOrHxOcaPO/gLlAKnB1mptPxaCU9ChJv0rlEz/1DWi
# DATA WZWfMbI5VsK4QXSebfq/TfOh4qR+LK6L5skTD8ZYIzo1xHzp+LnY9rSeZYvqVBcJnjB2wOBUR57VvbMa0TzizRm35vx7goObzr6z
# DATA qRYQsBIPgxke7ZuSbTlTQLP1dJETrqdM8At3D09yuo+I0IZQQURMcb6GCGVcQubdJzSUI52xz7lUR5dDps0r0RphCUdrxBgqJVoj
# DATA atkWdE7U1vaDjc76/Ucbncfre58462DGgRcP/eOavvi0F7u7/lcmT1qPJAVKFB6dU+FeYNEGvro2zxRP/obUP7dTru4If2VLlXp6
# DATA XV/YSmULlJ1atuAKiHyaRYzpXP5cJ6Zjz3q6uOqYu+AHE5iGZOAjmRh64TUcHZfjSmiyIwtBnerYd8zPcCgdS64TaHSefrSzvbXX
# DATA 2dh60Hmw/Wh9cwv0YNJsL0b+eH1r46Etpt/YmzkYluG8OcH26qE3iRR3BBHz6lzMMc23M+c0QAvefUIPOrRis6nblwawl9dai9rM
# DATA 3TnbT3effNh5/OTDh5v39VTohjDWM4wkd3GvqyKq9ofkem/mZd+1xyA9GaK1CLUSp90X+XIEx9cEZS0ZpNPIXo1sHOGMEN03XFAb
# DATA xKR03CJwLClSt6QPledZ1zI+VeVkpWShA1ezQEcQXgt1x8ejccRXrY6cea4vFSgey6SnyG0lq+i/6/knGWep458FjK90cIuO1m3O
# DATA H67pWahMcbQtpSqVS+sAdIOj02HecxqMxc5IhY77RT1+TLK6Y+ZrZ+IgzIHUuTIJixGg9tIVqNS3SSbOI9SsWUHLLtyl5m0WkNBH
# DATA GtSzdOHjpSECs4T64NqR74dNziDgfppLb97G/IX6JjibS6xM+2Wd5Pga9oJp76OzDf7KcCvR97EwIC61FGhRNTmnWEbdAwxJ5dhX
# DATA gYP0wDjvCWbhwckTCxWhsFznhUkGr/ZfryN4knGKKzuhJFiZL6gecrlqJdKDhuyIRg9HZaCDGBFSLbZ1Z9NR6sehvrmjhqy3NMJF
# DATA 5g7kYdmCxl3Ji3LBivXYFol2QR5W6jnNDbd0j68cOhAExnzhZmj+8m5J2i+D0uCpUVLraaZ3K8rRLfyvcJhoOfZnxQg4xov+Qekb
# DATA HClavltFmD4ln0z7R0BTeZO3ag69k4chm7NtDXmobGZX7KuildYZVaOUylpCkllXNudUlXoNy2oeU55x9mcIe6h24X1dZStoBAPp
# DATA UPvd4o56TsTYdPUYpLMcUreySUFq6E9MjFRnXoW6j+RdduMGf+qRLZwJ6c8s42BrKST6PjwG/5RxfgJnajzpv1AEDn9mpQGbEWcI
# DATA 9ZcT0Lew27Pvl02+mJ0ylL4YHB59EiLEmYoYX8T8roIZMSVJodu1BpEScYDLoWUG0cWmZ9x2Kb/OKPYfI+I8Ww+hy3TMkNyrM0OW
# DATA V3xyRRlhXkVXExfKZi92Ey4TBOQyti1SFPeyOrbWfulfmBcY67XWAv2PeFtSqza8gB64Vjpu1YP1i+AiPUf9iec0KJrQP7KleEqq
# DATA uMxNFbtSt+7T1cTuBY0xceF8/mJUiu7fSR4iVBlh9M8KUCZC+kDiE0Uynh2oESVPdh4mBARN6SEZcYyAN9UMT/KiaCymlaJIcshb
# DATA PskHlHZwyCSANy85i5fCqfBnc3BQS5O6lVmEuVrPAjfsjRVvkfRR7ghdFzqkaEvvxqOt9U/XfwC6W9CPqamj0JaY3gmXRTeSOVCP
# DATA ijIsOKKyrc4jQnRM8/elfYL5y2q34LBQ2zOkL3SkItXApTQ2pU0XwlPPoU9RvV4g36BtdkkY2xiGrWF5ptISONsogTUfZSVe5z4t
# DATA tx+0Q37t1YaMBLymDZ4YQ0/Yjn0HksUh5IqFiCkQNe84708skA8LxYQM93LKCIyKc58xHbBYQaYecJCgCBRwXDCPl01qBwcNoz/s
# DATA 5S8JDCOLzbMe6ulE0QSLFOP5PstcwGRh8uBwJLaThMWZiwRDWcY4et/pixlkilcRhleGvx1gilgxA0RLOcs4CUxe8P7Q0++AQiyw
# DATA qsw75VgxckmvJgXCGaUcTFV/qs7c5hSFWPld5mN1xYFlfH8g7YxhUJFI5I87laAkq/U3QkeXuYCO7ICDgjdOCKe1CHPAxvtoBsAa
# DATA Sd+xiCwaNNVwC+e37Vjy1CJGlnnDBVBEEJI0NiBBh/myOqSTXOIJ9fJxYX4czPqDHsMwqesFqlXAkawCY/NGbT9d7jHyOU8TBU9Q
# DATA lei1jDrQG5Tl1U0Q4U1QwG3LZisqvRET7/bOqvB/GEox51AdHWtVI7tAOSIKp/Lbh1RF+cv8cDbtHgwQxmkzjWYrAk9tgqvCnWVa
# DATA aozVzoOVgfZpstEysTwmbTgSKLBEGJ/AEjMEpYsjMyZXsjwxAe9h8gCb66mhJhRzvNUpfyZDxQBlGc2mrVurq6yipvxu4sNd8+eG
# DATA m8jtMt6j0txL3qMSnSV59StynFjW4eivfxZ1T7bYLl9pHE1KtsKOz/+Iihxwkf61OuqY7Amvi0z5lDwJhFFmN+HQwXK0cqJ6FNjX
# DATA pns4HLpBTisJdea9ZaiWbuQc95dFE0ZwfXxHETFe6yDeuJ9F9mskNExmYlAHE1a1bbvthZFhszaILDVBT9nCPHxBA4vkywKViUMh
# DATA MQrrzbn01Tjv5IROoOKCkk6mrslGEq1BD5PE4jh8RvYhjYhCyZ2EHPzdigG7w0SjRYPWi8cSS2wlmb5m1lwFV5o5yiGBC+kCIAb3
# DATA GROTZL0OqIIIaiwPg2E9bbaLIoIVSPU2ZkP0xT7pF3Cr64yee9WFVlFXtqFq6gIbluFgvU5YmNi67t8JJTEhsh3J8yJOnXQKz2zm
# DATA F9vVuQKSG3hsiUPLJQcR6Y2cLkhaY66kdmEHdciLU6WgVRwxcMs5TYrIRuekaT/8Eu7L7ZHvcGZ0gfPoQFRGccQ9BArCU+g2IRP2
# DATA 8ACERpbhzJ7nZzINyiUJuc2tISK1zTwugkfG0f/aaqAdm/4JfSGBZf07x3LwzZ9Wq2cIwJX5gEoQZxdrmQtUa1p1A9daPllYNH4p
# DATA SMjnJPpB0IWfz0v100jAifPVF5RYXLuhslMrpGIzEQmO1ebKB8YRqC5DW1wXM+wCGwNRXUkmLo+QTiJ+wNMBJD8eg8tWX7PIwDiE
# DATA bM4+rBNgMBV2AFDnGTh8h3AUB22Wy5KEvuXLbjP4skBG+UT9YEOOSR8m+77BRMk1nnaiQc5FtawdUXqQO8KUFeDnesqb3grUEzkH
# DATA HDaKHF48zhoiRk99oeZUloQ8GbLERXDRWfywa6dXUi0YjOfILDubVTRi1BJRpqh7hTJV3Uh5NjufwxCykluZxiq/pu/7cQIQik1R
# DATA 8Y/FIi38YdciKMxUUwAEks2ZGit/kd1Ryl111//gslW9WR1GGnXrCZRKbkSQI262GdBfioPlTfsULVaSqvfkzGDEFYOgVyAH0/9X
# DATA fBUTeKhb7CBXhNdjVrHBaaWQtpE6MrwLT9t0GX20u5kPaXsRhRhn5aw5oiGZaZYBg7MKNoaDVQrrTqEO4kMHEMv9zHgHlCOFU03+
# DATA SI0+zptYv1y0WsqITEFAop8lBtWyuTG1oGMH/7jCVLmfvtlk6bre2nTNP2dV4nYZpPiCytKIfGHi+1raBbwZvS0zHDnEE+MNWN+J
# DATA He0gRgmgjQPV01id/EMnU6TSVn29kk8PV7DUio0LxDLdXnc8ZQB4L2Iwfj9cUNtQmqzY0dWajMWccw5/1AR7kpAtRnZi6Sq0wXhi
# DATA ShkKZTkH55sH+eue5gdgHCrrTva2lpG0G66uA4pNUyevTuQCHGy3UIuVZvPQlbSeK/CYXpxrLaoXM9LQ4moxRE8KtGKuQGcEVZ9b
# DATA REW6mLQmIioWVLoFNXUG3bPRDIOKHSEkZJML0pKAVZZKJdG7FCzp0mLLyDeKD9X3G/in4iLitu2oaN1LuEmPatjQQvlR3xD92uTl
# DATA LgOSs8e0GU044S1IDGvfg5szcHQBYmW2kLPW2wGDRJWm1zNF7h7p+9QiLq/kxVlnBL1H3bG8Ps3D889MlvJ80j86w9BtJkXNRVRZ
# DATA fNM1y9b2vE1jqi5HBdwMt3RXychIr21nJBPIKpT+ljtfM9xZQ81Eu+LkGPTq1Alo42OkJRVpQZ2AKpexqQe1dKU77q9A4p4VSiuR
# DATA kpcBtEH7YkWDVY4BhosiBgb9g8Yk/2MlIk8baEbs0Nua9w5Z9idqxgfq3blOUtPLuz3OroRTezJSEzEa9g9roOtfu0nwf6fHkFUo
# DATA KHDPfC7UZb7uhBLXY5coMzf6v2mL17uYw16xOjVzReSeLQL8/ZVx5U7jOVJyTxCrFrhxqAmOf3Qw6p25mWR0T1GJV1tbvXk7uZHg
# DATA P2q2ynMXeXm/oF4B2hR5S3tPtwaHt6r0vi3Ju7ZfPByp47MOrltg0KojcEVFriNSG1kNEyoKQb+HFr1fmIyw5JZNADRfv/7Zq18T
# DATA sMgXmOH11e8wLv1LUCJG7iTeGjAP4n2KCqkG2B+rNFyU7YoQq5TUPsnDDMrotKYYoyqVQD7ctEiePNl80PBFxxplHkFPNkWHqP1D
# DATA Dqq6vXo7qyILi2+++KBr27s4zLqY8ro7FWoY+NiX5rqFDRLCI1kM8nxcu8mMMq715XwFhBnwWw8zhqBltJ6XV/Onr/5R/f23r75m
# DATA EzAkASAYuTB1bwyY4Ncmq6JOJEfm2jcw+14Tcs5808D/YSFxvnz9lwCv4Od9hNHF7PUhpyuXu4wV+lsTvPrFGIKf0Y3AZqtGnwRF
# DATA X0khQMEboCVPPa05ftYgUxr+6air8QkoVG2wVaRi3cs00nFTfXUVZtocQxVtkAWrAJvVMjFzYa63hjxRDc0cQjqbvJ2TAjmoKoV/
# DATA N9Ynz2awfR7jm5qQb1udTm902Olk4ssG+Fx2+ZNaanqWgmPHCDxqWvvaqGVsWjrlmvRa0C4LYjTqV394NDKIpbEG1S0TQJbrmASo
# DATA 9Rg3GXB6Jcb1pGU0/q2VVJzuOvnt6zGhtrpLSgJbNlKnrXfRqKTqyuG2uHxCPbN1l6U7WaAu9PrJ7paV4VwhXAxr0xHAHTL9FehL
# DATA bD4+mU1n6iZ71lFHfDAr+i/yzrPJaDauxT+Od0qXUsPpHuLmS0kLMFVrCoiwSpRrpU5yjnTB+sEnrLKJI3C6qmyDRwt3f4bdKGph
# DATA jqv5U+96TEWHWlmJGopWO1R97cbtwAZe7uOFyGYeAPqQelYoNjE5aduj3QAx3gbwsJ8al8V/oHRRyxwaPRy5MOM1j7QBk9OEAyQQ
# DATA ItKVybq4yZwYnzM9bvotRKuMpN/i9hJBGRJqpIK96E5KiPM++HZzCjb8hG717hj4Ny0C/+DLPv+yEY/8wACQyd/kOIi/ZWKfMB8b
# DATA CHH+3PvJ2Wy1FlQnkqrNFnMxdspZFQVoavIvSb5kBYL8y/R4pE09OhxOB44I4rgjePySrnVEuEfA4kYFXbxQW4jOkZQdvJYqiQvO
# DATA dh2KbHfu72ys7yU/oR87Dz7d0X9vbX+0/fDh9qd1yspsm6G7XdE46mEDtlU1otMUr3bQgivA4mgaR/CiBv+p85OH2/e/39n4zL02
# DATA uNJOJFCa9hze0HqzEyWvScXUvC2oVUz1JB8WEKPQLQ77/RZ7GoMldDht3cxAgFAL20Gn0k4Hd3+nA7u300mth3bRfzacneCCw5/d
# DATA QWN38+O9jZ1H9cT+/uTJY+ldSM/pnxpVUE8G3ZODXje50Wkm5PTan9b05dIRVEmikXJlTV4nzB3j+/kZXSUityoSn3fPFBc92XjZ
# DATA nwpXAR/qiCqraQH3Pod24D7nljwxPNMBpa/+zl41zGXS3DsCb52o2+kcV1NEvpRgYQydBgHGv3v1FcJY/8G//O+/j/+ddCc/PlDk
# DATA anz2zbWxqv535/Zt/Ff9z/v31q3b793Rz/j5e+/dufMHyeq3MQEz8N9XTf5Puv7fubYyKyYrB/3hSj58kYzPlDAwvLV0/fr1nbzb
# DATA U2QGt0daIGIfAu9gdAUqfIpkeqwE72fHsYhGVb6halli1qqvf/o3WFKBuAGh7E3102f5FNUu/FPd/o8H/QP9E5iP/ntULKF7Fdzf
# DATA VRHNweGCpotMTGOKuOs/oU39t9QCec+cvroKXvN01u9RH5hO6z6gPkIxl1G3p/jZ4UANKDEeBKQ0MRoJc0tWg2b1jRJ1IFBbsSlO
# DATA o6uaGEPgRr+nXrREWA45W6HcwTF/NnpkSTo0+zp1kfeedabA/opprz9s9IvudHpWC11C3RGkj8jtORHRhqraSR9iRuhCMBpieu8u
# DATA 5WE50d83E1ec5y7x0jf43xoNG1kjjZwYXH84nk31SzO9WyNtgfa18aCP0+9YKc9Do+AwetPh4jW45uIFXwlLY7CSgSR8UjxT06+O
# DATA g9ry9WSYn6o25s4PNGzqV3/8CFFQ78LBweNyRLF/qBaFeEs7mPVx3/aw0+kP+9NOh3tGOv3Rc7URUgdGydooSMtigl+hr044Q6M4
# DATA PFaCg3YJPidjiUE1uTDaWBstCybbBpx4+wvW6BQcifCXmrzJGf15NOk+g80Q9ZH15uiJeta1c4Bi7mg2FWdAzbepW9ecxsfTamnM
# DATA GbR22d6bga7dfK+xqv7fGgx2AGHZUAZ+NJtr6cUiPd7JT0ZTpnWFVgRRMA8tbTfBipPd3U+S6WwII4PDACVSGe83OGrgWuJfuKC0
# DATA go2JEgv7Y0yAwSvtfsX7EJ09P1v+aDQ57U56eW/58WQE/rWJXU75Vv0F7+wMXNDc2QR8C0wQp0G6cDu0kI1MHFCQ8u35k8fOYMag
# DATA lg3sLez7rmbwRF8WONzCiVxDEGUxL+CSPMb4axFHvcKeezduyHl0MozaxXD3ApfdT9dnqoeT/o8ZtgL00h/m6g4+QZpmP7f3w+60
# DATA q0r5ruVo74qCEYmPav6BZu92+BjpIkwLrYm4luHbrMFls/g47kOo8XC6vMdpItyJerl8enoKYUIny6ZVytNiWwxn1vHwUDwkVxQa
# DATA ttUEQphrtwScEpzUjzf22Ai/li3gFK42SrjDdsTugfkBYy9uHZjAFvzHkO2WId8OPlFoOsObttjXdKNHhqBNqbfn2VI1kADjvjiW
# DATA zFs3tR1TmDPLrJmQ04IrypL3E//beUZGn3iBCKd7o0jLSN1/J8/yEp9GZsvCJKt7EvOYv5Rt0bhMkgQRNQpWGZdDBHgXrsvsL69m
# DATA oHG3b36vnry7ehP+cwv+c/sCi+kNey+5GW9aWgAVDdEfZKWrH8BIzFsY3MzJUbc/yHtN5BiJ9hW3g8hknGdkIWpR02Y92aPNGzN0
# DATA Vkze731W1CfDHNXOPDF3wdoMfjYnquhh8nh7dw92BTrX+gGw0Dl1uzsZU0SdteEJXQu+qSc1hLY4Uht9mjkuKMVsAIe4N23oGwsC
# DATA ZXpV16EAPPuxar0xmx7GNGillfWLERDW7pQqazDwRi39IbDed1ZXm6urXnwN1dWY/hgMWPEoRdMcl9W10jetaIf5fPEX3UKXqPml
# DATA G7bPme0vd1V1+ofCHD18kU+UHFqAu3zxx7NuD2S60bSLeuYWYPd0+0MyVxkverj5OSyeMAzw2kmOF1ocFdgvfJeZqFmdDQaIXF2b
# DATA pPvryz/sLv94dfl7neX2+a36rTsX6hsvxL5UPiWRtzfKiVkf9acovfds/qKE5sHbmJNcfYixdTqL/HRWdE66YxRQ6E4EAsr6/b3N
# DATA H2ygrUTdvNTdCXzN0gebu+sfPtx4gHJY/0TdJ/Hxw81Hm3v0NH85BhMkPN347PHmDj0dDTvHlOnVVmFyr9q5Y68nkxTM9m7ujAyf
# DATA D0enQ60XSHRNZBmDntahHXCmB3WxbRK4cQcLECjialb3SsBnnemke3TUP9Rl5LKuJvda1AT88b3V1ffWvve9m+/efu/26ve+t6Zv
# DATA LVgKexApNG90m0N08k64F2rvzuAGW5hFBHf6Z2com0VG1oHdO+3oYjSIdDii52nWmI3HSha2gH26PnND2dru7GzsKuqr1vLB+ufw
# DATA z6cbG9+Hfx9tb+19An98vrG+Iy8rZQtVqNZGEwhJwOYT2y1yNetO4NAh4kM76BFwAWxIWvzN6G0/75p6DE4DfJYc5IcjwAoxBeUx
# DATA 4KQwtOP2YSb39ZZst+VutY+xQ2Z3W7uI3/j2VueT7YcPoP6zItFn4C6aLl/QcQW+1mNlurnBASJ+fmrpiCVQ5IhhaBR+jqstgX5+
# DATA mE9GioF2h0UCUeF4YBnpR5KKRrLx8rg7KzBO5PCQUiKcqN8JNZDwAW84F1zYzO+3/EbNgVOzuea7XPE8456yFEaTj4t4HCEujClU
# DATA EaZAzS7TOXNBvHmLXJN7xHNT9JdsR88tTTpUavfNXYtrlRzNpjNcqiEYFosEfbWtXkler2Nb1RoOodsVe+hJAc5tlIxSCTTJj9Xi
# DATA 3lXy8lRd66mLJ92zRLU6JF7QHSAkS1KMQeDXtKP7DD2YlxxWfG7ZVpMd7PUWb/IaGNq+DhdYK2fQeaBXKeXTszSIH2sj0E1F7JbX
# DATA bi7fWtu7eav57vfU//0wQLhJuacPYTU/hChp1R6TcOfdriYcTTOx4GiDLGwT6OOwO9gFvo5IZSCuYoZz8AWsIb/PsgCDLxXWQ3Db
# DATA NyNRpJBhc9MY5yLtc6/TnaaBmLav364Twrs/d+JbkaO4j4hGtgV+lsosiDNBTFsQkVHjUlmyrNb0xQACoHHWRj8iN4fiuNsbnUKA
# DATA dCGGYau5DPkeg2bncDRoirPAIhdqXRkvjLTPwiNDf6ekLkyaWNch9hB2XLO9JlcN/PlELRzonWpiKFrTZwf4WD/BknKoXvGisEVd
# DATA UBXdN836eD798C3vvqAV3lx6X9dCrqI0yszPWRYJLK7WaJu+WTWkq3IUOYftrLkt6J66p4GuIZmbXgD6+F2UbdRtn0rAr1s3F+nz
# DATA Y91Xo491RFUppnL8mvoTRdVJzimmXdLJR4mGCKcoMBUESxXv2dYoCbew1OzKvIhC6nfQnMq12laWFb5zHfVeE4+sgWC6Qp2qQTrV
# DATA n/vLa21/n1ReG9bu1O/chnuDai5bZGEkzACpcbW+r5sUx2Amgh1BOmNO6RY6WPMEhsuTYhW47zA2enYQXt/qhrMZt0zMQso3MbDN
# DATA DHt5j0fzneS+WZpECUVqs0xRRamdHZP8hRrD6XFO9Z+g5gY5cBcg6sCvCyQYvpDj/ZEoUT8f9FDKdK5s9uCEZMWlHEhN9Wgtv6zH
# DATA GFgZ52obosgA+dQrhyTxGz0vZEXQ2wxcdUGq0W8Rrd+/b+Pk46XVQM9H2fc6Jni7JjmUqVcWCcx2tm41Of1nQ2RH54WaWdoJrmqj
# DATA cLJlFeQ6g4CC5vBEmThiB1/IDQUcz/Yw+lEbiZbulo1d0+SnA43WuuO+c/XWZFI911rdGmqfIK4WgnTQzLxycLas9w6G9Dg0AUQy
# DATA E2vYPcrBMGbNBBLnyJo+ZRyHsZI6OTctIgwNRS2L2oMd4jE0DhPKBRBO6mjpMK0C9cwoL4J9By07+21KAlPHubQ8enR0VORCTb5a
# DATA T9bIC8KtVMP/zZ2rD6jGltYc0k/EE/tDFO7MG6reZWwo48Yxr/AVYfrup/jLzT7tvMDNjV+EcTRQ0KpwEJQKktAsRlVx+tn5QIMk
# DATA q8scGqJxhe6SNlA/7CaILZqoe3d/1Eu9MFTwTGdw5H3uTTuMyA5VThkhOvpmovJ+P5iRsSRnUYyaxkjYAlEWoQ8mH7YX/5sPwSG2
# DATA FutHdpfmQt9d4EfmZ4jHEogggEvi9vlACcXPfVboTAh0U1TzfqyWMnWK9rzUw6Y1spxf1Hst6F680g2sgu+goPTOwTjFOg2MBHES
# DATA ALB/0zK1rNE7znlwTX1aeeM2qQ8XDsXAIhpTkWElrS4ZYzvJFXU2Hc+mZXm6y+zJ5A1juozaAFiDA7Alq3oORuBNA7XxIG3ZVqRx
# DATA RddGgxfa8GfKMpwMgZgXjIaJcQIat66e+Fgz/SPxvRwUeksPz2rireIFUH+2iEpVjUvd4BOwE5zBRcaZAB14WTQOj1WHaoLIiq7x
# DATA dmqBrwSNn550jLeDlHxFMYcjgf1duNsQDPb9J7t7nfXHm5297e9vbAFx3dEJ6dEHiszDiUk0rVXELaeqR+s7P/xwfavzZHdjZ2v9
# DATA EapftM6021PCk6rBuPSIJLpGjI9X93h9d/fT7Z0Hsjr9CfRJTI5xKuCfhmWAhGZ4BvZlBYuaY8HqCf2nvNM1TWsXbJVH/goyAUAn
# DATA dKgi4gt49S8w9twqwKKMq8+ixDJ9Akg2lj3vp31P0pCXEdiGVv5ptbSXOn3RwQqt4EP1Z/PVwPQ5lbc3KjwvUI8YUWq3AYzVFRP0
# DATA vVtsYuwfst5O0f+xwFWsk6WyYGFh34qsmk1hGxUBwOPuGRhq61K161pfIpPDD62+U3ts6zuZulvAtcy3+lKEkbu6JOOJB3XdJyH7
# DATA h9AipjIpfzkZTtWlRRcyVWYL815BCXAqCfWPLP29/tFRjih/dCO4i42O1JwBL1ESr8eN0bWfme15yl3BY8Fzn+rJVw/1nzIkqxkd
# DATA rkDR13Zcdxhu+Kp2M68n4MBR6nGO1eGmsl32DrgvUEDkRN7FBG/JPP90t4da96htKEyiaVrTi1IGLXHdLVumE5FS72HS8A/1BDcq
# DATA Zodv+jv3Qiv1wK50xIJCMzm3QsYFSIfd3pl6qG6wGJc827+uF+Q6pV+baWQSKK51u5Q851CJJ/TpnM9AUafY9rTg5qn72UUqu4jK
# DATA G8qNTmSDkvWoKprG8G8zaxmeTHXNo2GPJ7nqwbPjqbGbS46o7uskPDeSHbR8JHYZ3FCk3uSso4QePw4kfaBWTz03waRkmCcyGB4d
# DATA Fx7ChAmdKcIKYyanzvS+dC1GY/70WB0S6NoHuNMT9QGwObQvnIHC2u/Wfdigg/LxQhyi6AxLH6CYZ+0wqLDbqBTlBdcPaBrxl01W
# DATA hegqvO7yoobEAGyglPWMyUT7rjZjR8hiOV23QKfVtNa61EZATKOXulJ3K0+CKhEe6LBaihxUw7TM3Zvx1r6TrFvfJLCvKPl3MFLs
# DATA lnVMicHzIQ90dCQGrJvhYR9A6hHFPzlQAmpvcEZ3wEa0ISes/82nOD7N+tqruRe/rmJe5Uf5Po+XtNkQMt+H/T3J4fyNzTmfjux8
# DATA RDEhYKsbK0ja1jwhHBNlvV2867pqe2YqK4+5zM1n3fq2r9iQYitm2Eh2NL920NVie6+ESeoB8BlvR9kly8IR9ii4d4TBsTKUWRw1
# DATA VcoNdz9Zv/nund0nj3bRr4US73EYRKM47qqXtbEHbHycv+z1n8HxRDVPgsxjTFlb1e+nw5TMQSgBoz5e3NyeDUYHtfQGk/4sc3ko
# DATA UeQeczGepuu8ha63gdVJzigLmedUTLu1OWXoIRSwXMdfi7mMrjtBnTWZv+4mYrpRr1Rg0zP1GKzvLHoxn1KSHx3TUQ8PVRpFMLgS
# DATA eEEYj43yEDjUpj6CwN1IcUF2ot+UtOJepRZqiTQHizaAV5dluLpoTAT0nOMo9daauqHHGkEpLUQVkL5fWndoKxOvy7qjxJNlwgOM
# DATA BafHenKGZoLyQPjgA30TWuabUNXXOjQ9GpUOO20NteTuHRAevbu6KuQHHWFuJ7uZrP1/P/3f3wU/QLpvGpti5E5nEilxMO/coNp5
# DATA sa6XvIuIgFh0H/43u9tbDxB9vfSqQgTnajcO89QQGUz5QlIlypegtyEvvYYwcwkCgM0raRiAfVUVLQ6HUs1m5fG7a/8jhLn6iXu+
# DATA /fjP99beu/2uG/+5trZ2+71/if/8/cZ/bp8Ok9FQCdNTBALr5cmzWXfSS9BecTd5nudjjHKCA6Z4COJCoF/KmfWBeqEOJBSPRoLi
# DATA DY+T3okQTn5C2BImLlMdxeFI/+iPOSXmm0eGHg/yl/bHbNofmF/Tron1tPmhTBxpfjIGUrG0tAcuholOQgp6YoJMxNlKl3a2t/e0
# DATA pp6wgk25ZURfNAAr2dKDjY/Wnzzc62x/urWx0+Ev05XReGo/SpeebG16NRZIlHr8b1kDDY2eli3d397a29l+2Hm8sw0AlG5ts6PT
# DATA FZl/stHza4Qlmoygx7ubextXraUggf3+w82Nrb0rd2XQp5DAR+ufdaCCzoef723sglOkDZQxL+G5EqFxCjt7G5/h/Kbp/pNhf9pe
# DATA eiCkOav0x63P2ixc0yXEzW0N8+npaPIc5IMGewT1ICHGRM/zEqWdap0oWaaPBmwut7TP2T/bS8AzW+rCCIkrlzZe5oe74HbYMmeS
# DATA z2NStXFWsFeKdmsk4yVyqcRuAqdqKZlnaX+TYKDbS592gdd9eBbpmJoLvaQbH21+BrOzb2diC2YCYx3bTyGV9ABy0+hHipkewIo+
# DATA HUqhmGAqejSJpgScoKKV6qVff/wYWvIauo8rW6R2g3CXjtL9c/vlhdsX2g/J3v3H8Y5wPC4XI7OF7ZA18t0Ik8dhVJmDtEvOEbGk
# DATA cyh7cAgaUDOu4rA7Bh/WDsnc9LAiOzG1jv+Vuev0LYV3oBPdYlxNDY1s9McdpyQm4Oub5H9LbkgJ3Kz7Lwc5Yg+tJpgxAF/0iw5u
# DATA mMNuMXUfzzDDL96g/NuaxLlcT7jYIYf8bj6GetT8DfOpdDVKHfMrCIXUVmZSeqqlBWOmqsQE0BNArB4ovSM9XfekP0BX4P74DkYx
# DATA ps2UzP4W8LU/TmWbR+ogkF2+D307Rxp/kZyfLyWYkZ5lS/iNlyCQGkFNdTwaablTiZSjCfhQLa+tqnsIWHHPcL+Np3fVV/3DkzF9
# DATA mqvr0LKO/vrRTD0eqxsPF3lxp7rQxYXuEfymDvX7R3j3vz4YXecW1dNzmoeLpIB9kZzj6C/s+95kNJb1HVHscMkY9dvqUara1P8B
# DATA UdELRxmFcWprk9kg18Y4YVCCQ5QOj6YU+0Lhx/gB4fXl8ADXQ59Odxvrmhq0lBj4hzkoyqotUrci8aG/m3cI6EHr5bpD8l7F/NaJ
# DATA qpuq0/hB3WFBF0WIFzlKezl6QoTb6inBVMc6jkeQdmgKyh2cMnO708NZPsT/HuF/UyZUov0s/KKiLCcjO1SXxdP+sDc6rUEILP9t
# DATA vAXXkR71zKhVL8kb+XAwAgd+9BZUo7qfT5RoiAQD5EiIJ0+YXCaHE3WdzjmvOc3LGy8/Fo0uIaVvfYM9cLV9IKiKmratUTI6Bb89
# DATA kqX7YJZGtgwaXcUnyO6sOXuhiF8f4OsA1axhCbWSMLoT9FL9o6fFDXv+1Y+n56CXwUlQF1jFL0Cv03ikpMrNh5tbG6V5OmNTU+Bk
# DATA e5Oe4s5gqMm5c8ZqD7GDYk6TIpLmyVhd5vHIJpTkhicKbSxgS9cYEURL0I46LehgJDqxVkNixJZt+poLlgb5NhLyxRMU3wxW0UGi
# DATA gvC6wxLe3eRo0H1WaNZ8VxG8pyIQnupVC5zDnWPmcxPiE9PDcdLDK8W/to0RBZV1ZeEhJoKCwYB09uYsVgpbI/0uxmdepPHjE10o
# DATA 2aiapau1yHMEf669e0J90MRGIviyiMLOSICCZ1yt0KG7yrtKShs7+dGMwssTLq9DI3p1vL2NJl30odI3ucbJc7g9jUE53sKmyFsK
# DATA o1KVSNRKG7gXl2NIxh5A31HPAvNB3R4wH7RGYybRzbw1bk+mgzQTTgkTyGvLWBRjhJUZnDkncFSQLzynOzTfeaYcVYxTmtoSOm0n
# DATA wkBSBvcOIEzUEGWkMy+lNMrVKLJ/d7V+br+5SIOszzqNw0RU7ciB8l7yDtf8jrodqwP01GR7x45yokLZRe576woX1Hpyo2qIwHMU
# DATA XZC91p4d/eHUCUu1ReDXnXffvfVu1Q7WnhR0vRKOk6rn4NeF2orG6XFfcYJUPXOjoNWD0pzMNBmBT59+Tvs+eM3BH14RdPuLfA2E
# DATA uJapfzozNYZriFKlrpi5+jWnPEZd/mGyOlq9ebNqfp4Mwd07efLRp4lYR12vDC+hhnS2T6HqzqddBlvRhagbPv+Cp43dzubuzsbH
# DATA Nf2V7iuORj4sGbD/XTjGNxgnB4HZgaCNEK6elPHUnwTyNXEGDf0y9oi1m15S1LI6ajr8zLV8u9E06ptC3X3zmjjEKM+mtQ+aijRk
# DATA H+yvLn+vfb5Wf/eCD3Sdh5RVUnmYFO4WpiKYDU/4ok/24iJGrJn00FH0olOJE1GN9cvQPS8nBfBMdQQJkRy43Wysk4fFFCpp6deQ
# DATA WGKBr9Bmb5ciDixkqxVZwK0YsWhbHDqJe4E5xiKY+04Hw85VntRvYASlo4h7KXg7gzfnW1pzmXeAlasm3S7c0+vE767Ix4y6Fu4C
# DATA J6MXucPArspNGD23aUlEhRJGCwLsf4AhtPAoC62j4CBA7+DXTe1sjkx2HOOt+NXYsFTr7EC1LMJiUT3J00SfhezjfxxuaQYa5yBm
# DATA PdUFrKPXtIoP/LfGUP13yNTeB552CVYbn6R5rFZY0RXjQ/AdJ6r0qa9Ov0/NPPW02PzUUWE/xqVgS0QNGGZ3+Wh9+aNGc6X9TqaV
# DATA 2DXLSRVvrdtf2QeZz1r9VcFezp2jcHIqWa+/kzR1wMb219oerhHQJxIs7EfXWkxb4IJPFOSkOybMJqrmZltH99bBiwm/8E7/4qM5
# DATA yAcjcJ+fjlRHRtNjdL9HLY10+Vc0N2a1YFprIQ7Vvd8EAkTIr8M4btT2I4ytLWZG52qUzA7MnamN8k+nI+SFw7PUsCL130ygLqKZ
# DATA SB7cucwXh8G8iEfhZjiew909TsvhmTr46BtjvGbczjjMzooLhzS+QDqZJ12F1ZdM1Vzpw43lRpOevM6bc4Gm9+CUNJcu3SNvjsHC
# DATA pmbu4rJEiY0Kxp4G9/M6OzHCgVW3e5Zkskzc3bOlSy6k3YwL5XrS290TtyKzzBLYIO8OZ+POGJPTEqKkdph01RvqnUn5LtNpURAl
# DATA aau6B8VoMFPTS8AEjQYbn0jBNC0qmPaRZkjcI/yqCdM8Pb4QSB8mOzlCe9yYgC90kVOKL5YYioy0RO2KACLEkmvZ2hoDj3nzPEMa
# DATA z63R9CPw+Ii4dAewHQxIhPz+4db3a9CO4fVzCHQwBSxkqVkw/byQ8BwoY5kASTszeDpASTexiyl7aHrFwgaYPoMT63TdiBs6VqkW
# DATA tobRDbJLFO7gVGLm5gd7n2VZvFm/CkeGerC5485pvBKKw/YqqgXSmFMTTJd+gFQKRrYmn7Jw5bpfZNml1xU5r1yc2ArzcYWp9c4q
# DATA gqvSWaUwd69DzoENDniED8Qzu2ADnLdle+vh537mFvt760PIs+LQp4pz4wObViV8mRzEFMt8eOEbPLXIWeA/w1Etq5a/S1dcHIUk
# DATA uvMX3R0R7LLFdoRH7AQ6spG8axQK7uDocmg5FM0Wbv6+3IkGHtfrAS8UXi166NOqbsvTo+XvWsBL3lyHx/1Bb8KbhvdfJWexLFly
# DATA kFAc4y5whKhuxuL46b1T4PGZUPvoc6v4t4PcA7wD86UD3wjeShBibiQDIDrjTFUWxuHM6p6aSHUxOHOWtYisqxmM5qjYs4aboDGY
# DATA RPxCziJ9xVftoxHIyPpiXjDzjrQ5yU1YJ/52FluX8MUDJcj4yLKopWAQpxIrAGGNXMYAYLi/NQE4eRzcbqEFtBbbcOBQGN9wfKYc
# DATA YoruhyuEt5Pr8JW1O7e+e9vCA8Bngbjv0zLo3LjbnxSYAruIwesKTHkG6alrTJYhBtGF25LheqiKBXaiwOAgkzJltsf4VF/7SiBL
# DATA APHjAGAFEEsG0zJ3kxeT39foAHI+dHDoHfCaaeGfzhGXcD2UsB0hexbZFWIUvsOUesSbAp0NSPSvwd+TDmTpsvsVjfPmeVWzJOgP
# DATA 1DDUTmRPrSJZXsavKUkmQzecUjoAMOU52w8PtehEw0rGwa60OBaZM8neJl8S4qVjghDZ2rHFHewfKpHgZ7BZU8f9S6sosBadr7Od
# DATA GVSjaffwuMM4lGJEqJ6FNb/K/O5QdVx75QyHe4fbRc++LG6CSfcJzay9b1HNVut3bl6kfrertx0PW3/jLfpbWHBSrhxinCxVu0Je
# DATA Ban6g1ulPYEiEURnQWGMtFNdaxTHaSjNGZ2dQ+KoBoeqsaj2ZNg38SpBkLFeKu6ADhDqNaUOjMDyS2Ogy3QlohTkewedORUl/RY+
# DATA q4HvvWJVhYzU0p0gndTiHdQdqgGfx+rxmNxC2B/4ud+8iXhO+6kXK3DQLY6fDtlRKFnOZ0+HiBbk0FLYiFQNqOgQUxXkE4AszQ+T
# DATA 1GxWUwbGRSVAM5BFkl7SWKITC0HCcKtpmfr2321qrD9nQyBSCVokIAKAlYf8ua1avSJaRoXgv7oQKDKK/kt27B3PhofTGYUNHx53
# DATA J0UrvfuHP7n3fi1LvdrAxDLNizH4QWKrqnqowysFreQIPo0u6s5NFfyzaliMYZNwKGwn8U89d6P9TsrpZKKXw5L/4QfOsn2H8RX/
# DATA FWoxCGMGfv8vzu9F64cOjyYgc3UhTxQM6B6kuUClhn5mKs7wOYMp8rPCv2mWbhNvq/BBtyTukjuN/RqJzxk6pa4Ng2KFX+JJ4b8t
# DATA 6aZu46lqqVPF7+tMvpyAV9scuSAhiqIfG4BObZsp0v6aJoWzo9OODgtAVA+Tx9p0l56CH5jfA7+naJHDDmRICejvy80XyD+UnAcj
# DATA KpfhNwdR6z7Dv8tw3QUSTr1TR2xaWhQ9TbGsBivUQNKxaaVBDXs5zKIYEV2ZjvvonQdv7+Fb3lxNFx4P5wOLtWEH0qBIpQOfvgO2
# DATA SPk5vpOfQRFcd/x036nRh56j8q3kZoVy3IxZ316cGrN4hWt6gSuYIawzMZ5qJ2iP1XiYfCTMOOhsupk4NzGchNgDoKAg6UUVshls
# DATA xnHtDiYYM+dtdK+duN2ifqjnGBlmcjafTmDWJrhKmi/iwgSXeTwxWkSXEl933Cenr+Y3J/xOFR18rsR4W3lMuDWn1ikdtVYEpUK5
# DATA 2EcdVQv28Yw8/o0wYRoHtE1kOAJk3VQcBrXFcU0BoJ6AcJ9FGwLAWBb0jXDsh8Zp5BpeFHMjwGPoz0v01nrlrnSHgOKjbph9wonD
# DATA y7ruUMq2k8foWqBTbsjsyto/gm4cTvEAqVgK/uQWggCaGqiRnSfet74TjsZinFFYgecmob8WrhmwerbCeZZUkTwD5jlxxuCo5uTy
# DATA OIBfNWqKUg/pQhoh3PQSVdaRgqCpDPTOc7awXikL8kaG++ggysYQy72DzZJsyCSJthIvBcCAKeFGHiFo967t0IjQbtKlaJ21WKVp
# DATA 5fFH7lEimLnb3fSRgRj4LItDhN2kE39JuvN7m7fSLSCX2OQkQz5BF+/iUMkkWtGyFPYyPnUuZcJA6rtgq2WyAQ4Tw5G3vTz1Illj
# DATA C811hIOxDvU7Gb0AGAOj+SXsFPEA/Bf9S68M2a2DU4y++I4Ji6zlKjgFs8EeQF+B8WaZo3hxgZNtX42Gpj8tMZ2bHKwjtNtC72u8
# DATA WMgNQ/0ONlE7UKK23zudZFJdHOsOyTGjQ4oBoJE4M62Ih6cuCrnqMSFTxnpy/EE6R7fHAc2hddEimTfjtXleillWKfDhEptkJewc
# DATA zp4rYlubEWvBBr5b0WkJe30Br5iGerRwmThi1ttMbvC22E5GwuwzLFbcZ8Lhe5yAA/NH7x2O6VQgGnngKGqov+5WK3HDhBfzPIhh
# DATA WXmL54/QLp+NQc6yhTCuvKWjAOfY2mkqi+Ur10zb28F9yV8aN8Y/sjb83WUWxyFY4dL4Pl6+AtUFh6MN2rH9r6Ul7nEljijpXD3D
# DATA UXoJZ5W5tYVbir3ReGfFnVrCPasH3AomYZEN6a9rLfAEY1efmCNYmb/aFbew5zkX2cM02yvzt7KxrNB4NVRa4bPFQXdYyhI1z6wL
# DATA VrgAP13SUVl+NjTBdYKbAjcUNOnY3YwRGO49bGubjMZ9ZHOAQtEAtRpCM9Xwp0Zta/RkJh9wW1CMJ6iV65IeuHG/00k+6J4tO06j
# DATA y+A02gCk0pRcgxouWJ/0CU24E8aFeZ7HD7hGagfPcocjRijw0Qr4z1p/bFNLgqIqbaQoDagfaBccc0r4ceChFNPqlbkm2drwCqL7
# DATA AS5UEGajbhW30aNhDH+iEopKiLyXDQoszeZNC66CGi2bVo94Wc7744sGxFcuhdmDHZKOxevJ7dXv3ZFDNoLbUWqQRZ4ODZrI41HB
# DATA iCIFKFtUQ8nyUTWiiNsvSWhDNAV/whRVu+OhKmifPSDxk4qI2NoHTQyK/QnDC2QBaoGNJFKrfpGEDEBVbyNqb9++xaG0CevTk+uT
# DATA w+XDrqpCDderbVkVv+5QbrDXKtr8ojvpd3E1anPDedU24a7yvFwkbn+qeNZRejhlqoO5Ztj8T1koK0eiVirsPqbq7Ni9BKdIX6d5
# DATA u+uX/k3cIR8QpJUy+gDQpux8rY52Q50R2m/STlhkc9wmhekYpe/K4+T0sNXylsPJ3SObdQ+hPwmOraUfdSDD8yW5M3bEqSgM6C0a
# DATA EL6vmOI+VYJHKJRcK3oaYbDgE3XSnQAfBUd1oh/I7ZEvmD3WhJ3la6mKYzXJhwROcJAb5Nj0EteLIyUuQJPEG6vsiNQftQ11jOqw
# DATA H5AvYHC+CwmVI16IiEzCOwlnlXsC7zORwhE+K7lOuiIKQDslvnBSZqc9zgdjx47teMJYg4ruPZcvU3bU6L1rQIsCrj0dfgOIa0AM
# DATA oHCwy65XY5apzqB1gwYXreASqGZObVns4PBSlUzzgvdg6uwCaxxtUzg5OdJoqZC3tPSvPaA6KaQORocGnoAB444Oh9MB2fXVyw57
# DATA our24VkaemyZoiapSeiTasqwY+r9nY31Pe2HuvPg0515PqpgRbmjrShuLITnU2rb/307lLrevZf1LIUpAyhiPXPSDRHXqXGEKyjd
# DATA buk5zFdn4zNb/Az8x+LICwDmACZKZ9riOr4ORWXoCIzCdSDST6OW4SuEb5Zj2HCQkT44Irq6aGJLfYjzMkTGu6LUtVQU63Fl4O4N
# DATA +FDKXeqqYaJiaMoUxacYrFrM/Nai5Gr2TtdavYoTlnYBrvK+urJZb6nC/CH1bEL5aqyLS8Er//p6GQ+5S2jk2aq6NZL+hqEWPhQz
# DATA 7tqIjed9RWxDJ0sH+adTr768w63fX+MsnLSy8+S7cN1NWJOzHwxtFFodzBBgp1Lf2lnUzQE/rtu8Eovbj/3N2vP9KyRyvO+MUq0b
# DATA sV7hMf40b/NUb6CKPVI1kZV74Q0nsXwiyycz0osy1u/vypL5dqMqCxu1E1LqhSHGrkaeuSeoXioL7hzWUgKPPZwOkDL3C425tqwE
# DATA OlQuzoeVFcKZwPlL06scVKn3Ap/oBug2n+dnRU1yyBjHKI0tjQyzq5ofLqt7FeRncRu3cVKqB7V5urq616FoWhWbdmFygmq0pUi2
# DATA FMZOL0lVIZMANRAUWd/oa/irsbG1vbG1V0/Mr72NR4/3PjcPNj7b3N2ryj9STirpAHiGWVpARe4pUNr41hAim0FY1/l3XArKWIMA
# DATA b6eDiyULrxswDNLREwOwJ58fBPhMAqS1ApPi94DcpJoEiT8Ai8B7iIOrU2mLoOIBZgSK1d4rKV3PgdIhGZlW1c/HiLVSDkmbJtLL
# DATA IGkckV/0R7OiE4mLiF63JHwCqnfjpczkoGqRA0ac7YGIDLLxMpOVMH7xl45l2Xm1JACDLFZZwAbd160EjdOx3nhWanfKtINX7EPr
# DATA 6QWJYYTXPZ6ExT5KtF8WfeOMGlRxgTTrOaLRmW65ALzOEN4QwBPIONpgAl1APYnGIwEdbgd2EqzGBTcohw5c4DQIAJARxqedUyA2
# DATA ZZj3gLZk0J7F0Ar7p51WKYmINYIGsDo+PIGzP32tiF9bHE3IqcKHAYjMPW6MTgedJDruiQ1kyHM29zaNGdL6jTQTiZ/lHs2m2yv1
# DATA 2u7epti2F3EcLxSwnGPoTg2bop3z147og/3D2JInhkDTwnPm+Sxk0aa9Qu3gzIZFSlbGOQJIX3uzkzFbNjN/PUntahSsV5GHwpLk
# DATA DvMmYiHBP0tf/Ah2QyBGeTtciFCB/sVVTRhLBwLLNjCoMIYwxgesMmfewhJntTVdIG/ILvq3EjlpesMwuK/csKW40b4JQg1/H+lm
# DATA +QArLwTzFjxC1xfdcSWfSng0JzUXZuG6Un4ufO/leiIEbCdBFYqmNGjcdzx+JfEiOonWSaVMrXrLRPtQtwUu58vsiE7fAddM6yLS
# DATA wfxARSGGUvWnohED3dau6PYyN1pZBAnl8pic98K8XatzP17WZDWe/8pWhcJ3VW3qtu53BDJ1xQv3h2jmCD6oaiBQ2ZVNmxPCqHN3
# DATA UdlYAi9MtaUh3VtmQUNFDUpHlEYZRaSyIEAH0AwE+GZ5tql0h0U2L0tCpF9yJ8qspHQTkiHBlDreCnyuyBRgCXGgjxX7wiH5ffGO
# DATA gcTXcKJovZ6YLNQUmLpAY3ADdg8kn1M3hidcQyxEfqFuH5zoAfquUlU6T4k2X5H2VpRpEVWW3t4N58JQck8I4zWyN/QKdOeOkdn2
# DATA V9tekjcnlgElLWwJ2diqqdDaAeJbRrfDP2Nqueod61Fei+5TeS2NYy37pj/Im3DUfwkBSqrHy7SoApDnxajfK9A8tYIm64ni/IUi
# DATA t5NRYTMFTIpGqTLhW7jg62YvrX64ct9gPoTB07GZLmr0dIycHroOVFSG1y7NgQyOFjcERnYSCQ9xn9p9grcA+dQAXdRiG5gZoNZP
# DATA Heni1nYEMdf2tmgOHSrVLBMKzoPBlA3OkatMM59ZqGMXdXjOAYoTyUtphXwSahKIC3pWCfpglBs+wxMaDgyWcigVK1YrCV1zEdqr
# DATA 3WOvnGZNVlZt8BWzBAUlync5qrKnJHC9tuvxoLQKbMNoeetZ+2Z32uiWQ6nZ22giE0Cw890djsq6yDYPZnRRFvD2NntlhnY64v5q
# DATA vZXBzkdVLJvr0nihaEfKNaPZAhaKEvJDN7W3TXc87QUJ+V6AQ8U2Rfm07OLn7R2ZfClgKqaKBRL7ci7feflfYf2+odyvc/O/rq3e
# DATA vLPq539dvfne7X/J//pt/M9Pyqp/F9PL5Wc9hJt5Ec3Wyunrzc/pyeCSeVvryePZJH8MeCslaVzzQ8V2i2jq1jPzGJJmqzNzf31v
# DATA /eH2x53H63ufaJZsddvWxpuas9FRLLo7GD0jp0TwPdN16GSjNznTqEw4+mh9a/Ojjd09m5EUPF/xFdhkH67T0zv0CIMEdY7SO7fD
# DATA fKaQkkPUjnbcza2PzTfqvftCf3jndqRzptSDjcc4Dd9d2t1TPepsrT9Cz9CGSYFDlHHp32w/2dlafxgpsCzyx3FhFI8jVZGf487G
# DATA /Y3Nx3umgK3poHv4fDbmSrYfPujs7j35EOxp6b1rvRFuMtxA79+D/yaD7vBZ63o+vP7+PQB8R8yYIp+2riMko3qKUWPvc1DEvRX6
# DATA eW+sn4AYbV1m762M37+3gtVDyMPmg42tvc2PNjd2KJ7mcHQy7gPpRygtjaOFMFq337t4+kO1NT7Z+CxS9ggx2O/cpjJ729/f2Cot
# DATA desmldr4bG9ja3dze2sXTSoN6BWGwBwWBf77I/qnePEM/52+nPJjFKDSxksuf5ofqKPaP1JcMb1Qu/9w0FV3yV012XT1srcwo1Qt
# DATA dMxVJ4Tt8yH75sL1VUP1sZrL9CZ98OTxw837sBEha3zn+xufOwaEODCfC8rHfYeZIATQZtSMJjQPhNd3cDYN/EoYGDEK9+nFgy2A
# DATA /9cRAIAsXdUk0hgLvjDyB7l4upMfzjB+gvPeh64hwTxubv1g/eHmA5xFdQdCyorf6OlBEuehV3rgEjZbbObk2gBMCMa4VL/WvosX
# DATA //TpU4yjwhcVHXuytbv+0UZnfXd3Yw9JcJo5WNqS0Mv0aCB+xyG14XJHGKfXNLqmRsIwINsAh/GuD0wFceAxoLz15R9qrDzzZ6eB
# DATA B/177yJeXncyjcJowQuYhHOKYWk00gsKnZtMBbBZI41+7HWj9kFTsdqfjCfDn3RnL38ynA1+oujF/prq1k8G4yn+kalCTxuNG9kH
# DATA 3CvM9rgZys5H3AsXejwzcX3F7Oio/1Jt39McEpTwzdcSoewKKxrBKO30RiiSXnrfOcvKe+/95Oa7txY4Ag+2H61vbsUSQRlihjU2
# DATA JpAXeYzro1aLDnu/N+yqn/rsd4vDfl/95okqgwy8zAnV3ZNnVGLyce5jGq5GdKnAd1RbQrKmO2sX+g3uEsXqpPa+PBYNJhvKWtKt
# DATA U2w00izLLjvxURoNSr8AB9nx3noLAPt6k8MFydTUUDvteDRZYF8TeoPd1v+9A+7DdKgLd3eqyCa8AKPjlMRfeNY/UFNZ4I0dFLcv
# DATA b6+uzmHZOEG7nz96uLn1fdflNI6HX41dP6cxuSjrW/eVeL294zZaGxXkmQn3YcRoJB1+eZNRf7tKpP8qBP9FZuvTnU10gSoZgp23
# DATA lpg34ZBaoNvKm88mdmZre6+jPty4r/rx+aU7gqb6q6cSWLiHqr4nD9d38LpTmg2gQxYMoigYo4Btx5J2SNpjVZjB4TZHm8M6b8gj
# DATA 3s6CTMf2LMfVgp2T7vPc5mCwKSMQy+7dd51u2z/LjxVSNNtqQNawURyraMoOODaHbg9p3NCJ0ilFe0qHJsXCzdNvzw1vUupYgxMr
# DATA LFDusEMPGnXM7WrjieeswdRV9aZz1GtRi4Em1w4k4qVdlvmBG4mkfzDHJzQ7VfSjUrkL5inKBSyj0NxJqXR9qgxDs7tCngDeAH4u
# DATA jfKDI/x0KBN2y5sdzWhG4M9np4XYS/D6w82tdUWC4GXMTtcROTiwuUxkw1CyW949iSA+m+hFKrFgTgwNuiyIl33khiba5/OyXfh0
# DATA DfU7Dzcfbe6F+S24t2UZLrpH03wyd3SxPBjob2773B+O6t4Q5O8TiELpDAkUuoatmq/ML/rI/DTfVAhXOP77n6xvfbzxIEytURJe
# DATA 65CYpreJTbpux1SthYFrRhhourGbruVUGO/iG7r6uC9V0w8iznrzhveR2C0Nsj2iGLu/1vQQYnW2DNsGXACxckN3YiG7lVQhSgWx
# DATA pZjoWhkarBUtV5SkypI6XEaYoiW2nbt0pG5AcyKp6d8K+6vINyTazeYHGZXQ58tZ9eZuj9AYJ4+wO9/iTYSd0jkL+GaUi/OagJZN
# DATA 6+RrMfXeuHsGZYBbERaaUPk7IbqBLr86YdMi93qibFzno83d3c2tj8PbvdNdRiRr6X77qkYLjfJ0Qoj7LkyNBgdPdbOg9YPfAYvD
# DATA hiQeBaNgaz0LF3BB+CntJr5ALBp+CvxvDpfTmgBnTh6ofyUqvio+6Q4wOTC0sS/AuQ12PwMdAdgJGkLBQEU+mjX+ns9lmr/oDtKs
# DATA AjLXVtMAvMc6VnV/hK8JRBejwrxiDTepj+K2b2HowN94LDyKDnTfb9vLkDqe1OBDguelz95CXyZdcCuBio3uSyq64+rq3bPhtPsy
# DATA qqVWfFhN4+UV1pE+RjRjqBjrnmYMBeEc4UXPphS8WOgiowFUXKKaJM0+5ujBU5FPWbi6Blaa4vA4P+lqN+6ClL+4m6DQvn7f9uMM
# DATA 3bfewVpoprQINTot2Fyxz31ol4wEigrgaEe5D+9Qt+/YKq/YpYjBSNWPd2vVjIuXE/bRm2z1hOe638PAMjDokbu98fRHIESIEcb5
# DATA D7hW2MY+VNZ2Fc7W+CeVrLosFjO/rIY01p5W13ptghHLy9fDTxukhjaI3Po5bPaT7sv+yeykLMWGzKfhpdLgCeeajNlOVwh6zJqZ
# DATA zrVV8NepebN6685q1s6yKxAbGVrNMIs4e7RMVQDnHHtvNgG8vqX3KUWC641qLeiX6SF+4IR+D3oIpgfbzY0IJ3lFBBIRlFA0lIjs
# DATA ay6ioh6hetg4VPIXNAVBg0PdKI9PDJ8bsxslffpydRUV3LofvEv4p0+8szlgOZefIA2beH5O+v2LC6c7WrDHUQqbFxqws0Vleqq6
# DATA owjP/Y1Pth8+2NjpAO7pxmd7Xk9o5iC0o+bNq6sUTjH7BfVCm7doK8Kk3l69HX8VpR7nafdgNJsamzz+WhENXDT6mLonR5cI3qYL
# DATA aTp3Nv7tE3W5fKAk1Y83dq346EDjFLw7PcQEcDgDZGs0h6K8bGJNzfZ1n+j7yNAzu+K21UpOsibYOuEm3UgXGg2I22rdHj7cBCNi
# DATA aMg3FLRNBKHUUOTJ+joD5rkiYU1D1TRRI1e7Cv6QXUgu5N0mSNBT57lt1WHo6kfMCO2XgS8ETFhTHwErrYsjUke3FQ03SdXUkz+e
# DATA jabsQZsZ0hAcGhuWngvYwwq6xKjEksRqKsW5cnivGGvqfLLhuqqzQVDPFfHn2UlVhdXfX0GO29nYArogxbjY3qHlQz8uM+9qLtQS
# DATA TbX+mh6D/Mf2aV5mKVN528QgSHBNmnC4Mk3EfPX9re1Pt4iyasnK7bzYb8W+rr5ttp4xnZ4ND6UiTOi6WhFd12I6im9N/R1oLlCR
# DATA BEOKKRyi+u0qpY2MqiWRPVDaXEKb/emOHKwTarLx2f2H37iam1U/EKJSouxm5S8NGy8k/qujwaw4dhGdqraLa4HwdMu+KsqsXaCD
# DATA 5uUgWtBz3D54t9eEqz/7feTDQnGjDrpatDgTBFC0DqD/cL69Ilc7qquWvGjV0joQ+Gaa6bRQWXCD5X6oD076hzy1sjMluwBO32jS
# DATA xUzyeAKEc6hwf8RpXwaEXPAwbcB/bitGcpxzdjHejqa2uj8jEVVwhRZv8aM8R+XIa6fZlehfmHQ5HsEe+5rJhKAYxeSw49ABdSiL
# DATA aaeENFjK1pCvAhrAxJfaLDG2cny+KWd2Ar+IGhKcCX97pk2DZ1hp0hQd49mLq0DVSYN7pMnlyzGdNAoK4wryicPj8nzixg4yyQ/V
# DATA HVJA4U9HU9TPURAm4KZykj1uSN0KRRY9ft90b1QTCBAfI8nlAo3xaFzLvA2vy7pBRQ5Lcuw1C5AxZwWp/tIDU8r/6LtvlANy/nVq
# DATA VOduF52BfNvil59yh0cWDj2a132x7O9eFnjeGCYJvOeCDoosXOL3k9DDvFnqcRYX7vZ2NkLTqH+mAPIeh52s0EhwgeJDIHsVlUKL
# DATA VTw3fDzqKFcyWP9FrtmA/t2ZjmoM+wnBVmrv1bKyCax2P8LFfBOvrDILUByPxA4MV9TkFklt6G3djDor/14fZf09S1y4C8BcHf+y
# DATA HA1lAftViXFR4AJ7ARDLRL+alS6PV9yEljq+03K6Ulq613+WF0CpOSqmURx3b757p1Ze/zfhWBFFonkDZ4vY/y7hgFGytm/RKeOa
# DATA uzzoA6Ef9IcjPIKOT4T8Qv3MmnM9ZhdxcSg/hzZ1rdvzys+I4ZqP5/fxgEPppXPJibrvAqLhnbqtKZvvIMzrgzU2F8r3/CYTZI9O
# DATA YzYGH7YaNjz/Izuzy6QzXuA7UniZCVr7hhd/MVeeko5+6548b3P0AftBoD3LecLh8B5QVyv6qyYDhaNqglKx6RJODywheyTbXOK0
# DATA uo3FoyyT/TP6GkSDcRU2xotdIn86vu0xYA9PXHdMl9J3L4xBzFxFE4KUql5x30hvwN2NvTP9rl3RKvq8PyStLGu1UDGLai1rs4PX
# DATA 6m4T2u6uZke1j7FxfOgjmCF6gN9cZIj7tuOLWAv9T4KgH6NtxII8EW2cNfdRxDBEBVi5a+c+GIKxlTkfRGxmpW3ganjj/WTjs3Cg
# DATA WG6hwBCKGNizqk+rxWb5qD9MnA6HRraYgS1ir8fqKjuPJS5l1JQ9X8BpERhODm6848HoDLDHYhpI+1bdZUz0rCMBYyKgCQbDRjbw
# DATA 8os1nafLVSRJXShVEfg4bSD58SJLwmgVzzU4hzyIWB9uWfr7stZFGGoaBLw8zieIqci+JCVY2HG28+GT3c9DnxHnVi9lW4kYVCVU
# DATA R3R0sRmS2ojhNJJglGPRT4oXh5Np8JYeY5i0kllc12969VDtjA8fQtaWtUU0dAEElXO1WCTXiZoX8Xvrw2CxqgHLL7NIV0+o0lF9
# DATA QYTx2iA/gijI/rPjqctoi7OiAZRY0ZoTJyOTYrCzl2kWTwVPAFT9A9YCE8xB4/6Dhw85HcWsyDsIdyCAcI5mQwbsMFuKqyAYSLVB
# DATA utObaltZrETVSfNVZW56p4FGd/IMewTaOO7bYQeRHc0vcP7ojMWDOa9n6n3bbQUgVSDyvuVUEupHYe7xfgh/dLSuV7+lNYHX+Fcn
# DATA okTVLdacClAwZpU+vKBElXWnGrcUvtHFblLC+9JM44wk3hPjU6tGi2oNfVgAQnsNsP7u57sGVR9pmvm1/Xhre2/3yePHFxVrSAeD
# DATA D0/tEN1dQfOn+Kh5Yk0omCWBHCRBwVJM1eGAmXK01/q93YmauZjynlpYvIlphuO+GRugXlnf29zeIl3LrkggvfAhi5yRuYer9PTM
# DATA PUHR0azvbT/avN/RxmTFbztPttZ/sL75ENzJpU/Qt3LcFj1ywbGjZSfFDP4ZHD25YaCY+N0pMRyZo+hVKY8ZOwXzOQsrdUvLvcaf
# DATA rPmwpzakteo4hqs69xgZTKZSBo22LBQqY8dsKWSxV9tPZN7imZNGAe80sj3pmnaLbvjr1NHmcu8TQzIISwVx7oR46Ro+jQsLEQoB
# DATA uhCFGiRTg61M93IlSam1IoW/jVAK1zmH3uj2WqIS9KWk5yD2+5UXbFjQpa33CL9fMIT7w/X733/yGAFNq0LSKclQIKzHVQAjAFcE
# DATA S50id+B5hs5X4tvAEh1VDUy6p/qaXXJHcG4HFqfHcxupuvmHqQlESmebi8TkK7DOT4e5krScDdSdHB6DXaBZpn/gAqqvEumnQiPx
# DATA FnQKtoNGhVBnaLdvW5fAKEaBSoEv9bajWEO448pwSqohMtxrLR9ix+lqX17UQ3WEnhCcsnaQErgW1Q5w6fnqAS6YZYtrCOjEplKS
# DATA sTvLngLnkkxhDP42lIVLDke0dBbJ5GE2rEcLIGpAnm4kd93TkHyi2GKVPDwx86QuJl+uUjVsQvAHT4VnYxtimgsKr5yAW03uHHbB
# DATA RerJdPQ8VyLkaNCrJ8P8lKFB68yiJHKHXocYaVuyiQhKuk6B3aJpR8wTLMIiDffyFzCn4hv35UK3Uppj1Id9vru38UjIgHp7OE2o
# DATA zVIT6GXgAoRTJNwavGh6rgaj/VdX3ciespUUapz4ljYBK9GSLg02WmtDRJvJmqajzUp6Vg+EL0nMmhFKpilxE7dM+Dnt/WbyJkfp
# DATA IvN9hzR/0vuMnGUcHpqenp5SCBtsQkW24jsVCqgXl4tjZobozS/uC/U3HyGWlzi7DYgNcrdDOolBj6dNyVP5qfobDpwzhVBm9y3M
# DATA oFerXhQ+2ykdbniAf1zIGCyzm5A3azdeD/nwRnJz3gyaL6S1XfvrOSsnYQjJuTMK7EQy0VF/2C+Oy+iZowflG4TwmM0PYPP70hfu
# DATA HJn06FlQxHEOxBIxyiBSZi1CUYKmo9pHl6Ii36bdz6PJnKQG9Ep3BNUkqoZISDHnaKRydT01vv5xsQ60IBnfqXiDM1TRuFHtcRV1
# DATA mvUsEvlMNyKX0cjoRV7kut1/QR7JooimnZm3laiaH6kTMkRfudI9K1WSXDw0/+kXV7YAcgX1kuP45mI3kTOXjjHVYoJVF/TJSOKW
# DATA nLw9mXwBsx121hNSEYcztGJR0Swuu4vBtjWuvNwFMck9vETHpOkFBfo4sp8v4cMqtOuJ+UGLEBH5o7MFi7eAQI/FSi8RtMgL3yK4
# DATA uGk1GnflAd5ZKinRU1M9bl3nZW4cezvrW7vr9/dstJLGDY8ZxO2lBqXS0tuTe3Xgikj1uQjfcDfm0mWE0cingu1YEdFylrlcL385
# DATA VqIsRkiKfRCkGXcWnVHS6eIJ50ZX8obr0llEPTLvInI4m6AOq/VGMhTbiV5o7gRtOnyvzr/t8mfaMAnZnKC88SfBlAfx6Qyuobr7
# DATA 5j5pz7tNXTPAzWLnHd/gzLR0B+aq/WleXVGXsmEKorNUJYhU6ZLk7nDEgEuoCLiunpl7I9kYBWspcRJ64En/GQaDuUfL/XTJNYqH
# DATA 46JasupNf8nbvj1jz3JHjtPLC7NOyap4IqJ2EHMj4pHK21C8j1fopxUb3VbqiX8AfFE6fkzgvuGNkj/wdnX52O22jFyvsau20YiM
# DATA i/JtRBgVPfVR90rF0cBUT+2bOt2Ne4lOCgpUD89DBS2qR48MjhnnXW63ORMvlqhCw3OZoUQGIEkgdnAxrsK2mfvbP9jY+RxCyj96
# DATA uHl/L82q6JYZ7vzjFQ4rXMlwccjWWUKyzGk3fcI8RfzxXGpZOeBvkzdygWuG4bg5jcu52ELosxHeND/dno4Cs7JE5RFlbYQtzerP
# DATA rFT4kcY6nF+/Jd0Dvq5JC6G/FHzpO+c7CCuNNPuM7V2r30nSZ/kwn+CWVB/qc+LpfYynYtMIbMZ3cY4wcqFvyeqSPO13BxRtrU+r
# DATA 44bDD8vj0IxLRjzq6zJxzkbncJlQZ93BtxTr5ahpdIzF5cO7yPxhGARDBoDLVSxw66g/wSCTIeQx4hK+v4S282PR8kzA3qL4X1p0
# DATA RQmwAdfGsOlq7+vAQcYL3aLmFg3dioWPvCEMdghg/D7ZBJ3Ikmvkbqtzl2QLDjTQ5jkLDtKTmN8gMIr1W4YsVlQVCwlbrEeOobms
# DATA Y87YUamnfwXKONPbegi0l73pCGLhwovEAVT5GAIoWz55EfPldeH8tM7AZ6qubXGpZDJYSZmFFYoQXWYG8GZWgN3GdA50bCSjggGB
# DATA 4+dFYB8xjog15O2xA5/h8DPDuSTL4KymjM8hblA+VkcrnSiiOTrB+BCMOdfgAOKiJk2QlageED0OCkeuytAmyEoXcYXXnbBqMfOI
# DATA vACoa+bGHQ0IMKgjC+ujAA5oY9eA1Nk1cxx2HIObPRtWlRNxMefLmC29qOrahn8H2ms1KzHFtROCTtNt41y4NvjtSwamUJVUIQlT
# DATA 9HxiKXmVb5V7RgW2IcJbhB4LUc65iSwJe7XfKskiZe7/OgDqRc7qn0WMVaZT+jv/siImOUq9FyAZhLARUAxz94qGc0lyYXrnBsy4
# DATA NEEUEs/bkkyIIvysfeHHesgNdeUNtNgmupTaMcIHYteMyCjiKtRysXnxzpO2LrJ/ScqiKYK3oBw+dxooC33bb7subfXFvjKRfhXC
# DATA Q93/3Lxxwv9KO1C5VWL3fHjGKE7OZFxlqitAowi5e9Q/JDfifk992D/q5xM05YifjCalu1+bv0ksdidIpvBEVNdqhXw8s4rMIh9o
# DATA vX5tQX7v0Rvi/5yKsUFDrPFICd7MsMyWYJn4lX7j3Nx1j6LQWpeG15Lgkw7Glm5HYGzZ2P7nOUgQPq5PYP+PcNhKLwBfhvXdhFhJ
# DATA FKYEcT+7LCrltDtRdx4MAId+ryQBXgazMipoIPVLOyDhjfAT0xPf89VCcN2+7Q6AITwsbt05j/6GRAFiwEJFeCkl97O8MXk2GB3U
# DATA 0htpll3UAfmvNeieHPS6WKzpZ4Cr61wuNISYrtbHUBnmrBgL3Xkq3KWcCNem2cY21rWpZdt4YDTHPDY1rKBHBsuAPh113PyNcVHW
# DATA OjtsSd8Mh5Q6bj9mhkp8fxZR3kV9fxxDhdHjXIv4iCwafC614Zd1dOw4FkzxKMgCKeUrpou9VMiRUe6DJDDlm1BUHIt43pWJZ2Wb
# DATA z5G+ImOycpeeKSl2aSxFzK0dXtaoYN2oFju2tdL7WRSaPfy63A8hUnzhm9XHG1sbO+vCoPyNXq6uev+wdn7RIyqVeZEVXFTEjchG
# DATA NcT0gh4UujIM07lUfEW66NUHfI9Kb5qZc6msKhf3kKqC9DGeBJ3HG1sPXHRda+8okZIvo9oJTRuRDYvjW9BrgmtaaJx2f0dIIRus
# DATA SRAqt8nHXBVpXjzPEWe8prA2GQLf1s/An5Za1AN7I2s406Nex1uXqC8/X5yp8fl+OjZiSTbhL5L7Wq6WHrN/ffB67LQ3V9608VqL
# DATA sjDeNNYSWff6YLz3nUNfzdfo+zdUG7gqA28anauHN2kljstYp8Pl7JClUgGhpwPWhhpCJcK+cPOPKnlxgq5Sz/Dvxvrk2Qwm+zG+
# DATA qQlY6Va6SQw8OZgNe4qNJ4r8dQcJEFnNLgokjKPZNMF5A80XZGCAPhcNkwgZagZE806XG6uly8sSmQ00l63HRpFQ9gVJm5VlBBKL
# DATA moSumhmjZq38jmZveUJun4v1hyUgYC+HNGEkTEzVxqluDeboCp/xtlm4g5o8L4tNpPkwQrDxd/gPfFnghsmi6cXhdQM6Hpx/OsCh
# DATA UgCdLfAz7njgtoMvneyb1iFAvYmxF7+MFkP1b1aSV1rmeNgUT2vnVY3lj2eqM0UidicSxehU1s3eN1sBeuHt02CeHJHTnYC6M1v1
# DATA 0kngN1Flamjnnz/Pds4Wmy9/cvj7rp3CXjIbqrsZzCRsGah6ViiqWjInjs0kOifaeII/rPFCboGqWRlP+upICGhmanoRbOYsYB2r
# DATA 8wxdEeSQoAPnKZZgpoJ/w6U/7I+Si+Ge2wIkgmKqrvOToENriuSb42rS24AyzqZ0EQkCzEltL8XtrE4VkDYALq6IT9TpoKqr04HV
# DATA 6HTYTwG6puTbaQ15jpqwP/j9/Q+4E+4jraVsjM/edhur6n93bt/Gf9X/nH9vrq3dun3rPf2Mnq+tvffeu3+QrH4bEzADlArV/B/8
# DATA z/k/P2Pc+XVSc11vrtWvo8hyvbl/fr3fu968jgLiVNEZdeSu169jbg31+NXfvP7p6z9/9dXrP3315atfvf7T1z97/dNXv0hefZW8
# DATA +p3667ev/0Q9U09efQ1/vfri1W/Vx0Jwgir+b/X6n179vSr805Kv6on6989VC795/VeqyKtfwyvVqCqqqvwVtKb+71fq6a9f/1x1
# DATA 42fq379WH1KNqvhvX/+levnLV181VPOoCrvePL+uM7+oTty71hsh4ASm6nj/6dPhPfgjGShJrfX06fV8qP7z/r3jvNt7/95JPu1i
# DATA XqUin8JL1MLhe3wDhx8ev+jnpwDApP7Umjh4fNrvTY9bPSWdHubL+KOubQ7LhRIa89aaret4Oh0vA594AZ/ep1qWdyHbWn96tvx4
# DATA NOgfnnkNsDC3XEwOk6dpkQ+OnqZ3E5py/+H0bJB7z/onz5wn6JTXvJuMDn6klp9fDRXzg8IH3SJfVn0RjwD+ZZnENfs0nB2xCbz+
# DATA rycv+sUMpedpfjAaPU8wyY6Slp8dw93mWDGk49GgVyBLnR4rCbur2GtSnIAATpcSyJOdgF5dPVfs7STJuwUYQqYjYK6NZHc6653h
# DATA t6NJrz8EgCfGrFWCIYjmJwA9ib3Grf7+Y9CZg5h0BH4qyU+Sfzvr59PkxWigRMh7K1ToHnoGTfIBDKN/SCNT3T2C3yvdQu2XYgWe
# DATA N4oXz+AdyqZQ9kRVv6IevvPyZICtyppwlYrjPJ/G6oMlaBwWxSU/Q4ui/oyWAsD6gyI/ghJwQcgn799boYLqDzwJcEwgSSFuEVQm
# DATA weeSVGDt6rAMVJXYp+f9sezNd4ANQqFd9QJWh/fBvZUunTZoVXx/ABcUZzjWiAjVuKui6hh2XyhZp99dHnQPaFoegfylHvefdXnz
# DATA QQsl9W2/yCdwjrEuUapQ+6efF6bc7rgLBzjh535x2IKm7A7sx9PR5DmuDRZdUf3hSYUBk4jZg0/1/NzjhFJ2KsZgVYIviDKtvb93
# DATA 3FVLOAbZ2oTOqS2u/lYy37Chql97/95YFcsT+FYdj7PkuPtC/TF6AVpiyFd4jAcAElDia1gNFFdhp44aifpWXb/R8e7/Z+9dlxw5
# DATA rnPRVymHLLFbA2CAwr2bM9zDm8RtkuLmUGI4RP4oAIVGaQAUWAV0DzSeCEqyrbNDjqMdPhFHcRxxtmP/OP8pWdymKYmKsF+g+xX8
# DATA JGd9a2VmZRUuje7p7rmlRLKBQlVWXlbm+nJl5vcRoqfeNkcXW8YLNB0e1gEv3XXprbO7rw6i4yzfMjSkRcvoLebzQofJN8XrBFb1
# DATA a3ohzZ/B7KsqupAKFiLj6YB6dS69XRrtNuUVdi61vaba1QWpdP/uDxJvFlHGFjOqJBpahguqlDgeo7p9VPcbwbi/4IXP4TjmWUQY
# DATA yE5yj0d7b5AEJxhxsIMQNUztZYzDG8ShNOUgnIMXkWYihIEX6FuUcawwM0UOUyb1Y4L6EYLpUusXsT9T3tswuLuvDmlKAEuc5XsU
# DATA WZddFYgey2wD6WaKV5Qe3XhXt30uK5l8Gp65xyP7d4LJ7BC4/zjoL5Eh79//1btQ/qXVdK5vY1BCf1K+nJx+9lrn7Z23P8/bi1le
# DATA wslfsY+/nIs/38M/Rw7+iv37Tu79Yt79Rpy7WKRdfOPQn50exAP++b6TRvo4DbUHvafdpoQF6Y3s3bX/tIsMXBNkxYyH6qgllZ3M
# DATA isMzqolUFfSjhJ0vBwILFcHVw5BGu+CUw3LjMEhYNGBCTpssa1xiB0yFiCbhwOstovEcJcD4mEqRKac/TPEIoy2dP10CvCHz6H2N
# DATA B9IiIBA4EE/Hy4r3zlxjuD7UyeHxUXHktjhinS2PaygQDOBhOEzJWUSjlBkWoK+nKTMmeffD8IH3GdkKtoXpRYpROJ5xzAuZ9ILh
# DATA EK0EQBIMw/nSlPCv40WS+WhVNEI6qZcspgZq9rCtKkwq3ltK0ghVinIsZkArwJnaCmHjKWMYugFiDTFAEg0PKe4Jxst51Gd0Q2UL
# DATA kzn2ChxREQLs49Cb6JBWfxT2H3DolJeIOHyay8x/fv7/pKqsiBbz/qK0H88oHcaTVptVvDfQ/h6v7zO3BhVsiZKrtPAEsnqMV4QT
# DATA aqmhTpQjt9TXg4jGonFYYhwIvRQAZanbaZZz6hNzbmx6hu4wNeLxEQRlWLO7b8YnU4F5qEjZw9Yni8HeuELWxE7llhQgnLJKvRwj
# DATA XD8UQx/FqTQtdi8mDPEfhOEs69RBvw/sP47RGfp9vn6EhCJwMYLiiSuTvAfSSSve+zHft+BWo9vDhJsMdWl6FBKdIcOjUA8SZD7v
# DATA YbSJ5lIEStruLlRjCzJuNnPVW3WvDB8SWEQRTygxUxVDnrzkGvIdyrHZAJWCRgT7/gYywHg4yEItlET6BOsgQBYr3usYfGQPA5ok
# DATA gV8MaWxR5krvwUkx/k1MSqH9S09zdnM2O81wdoTJNwb2L4P1rwDq50ET4f3vPurFDwm+/BRCOT220jJdeYyHHhHiicfjci+kuXAU
# DATA JwfphJIePUa6jyZBQtZwUD3ESslRgtDPwXGQ7JXLs2AWJvuH/XhMj8glwmX7hxi/Dmrt2cPbtUqr6ckvSGv/EPvZacg/KZ8kweyg
# DATA Rxb4oExlGzwOHkky0ZQ6SDQ/hIpAeYFNqoT1wnI8HFKBDiq+H04eBwcjpPOI7xlAdYQ7SZmMv/9gSn33wJ89fCxGUoqms8W8JPvA
# DATA SngCvuYRZ1G9S99Zkb+PBlFKbnhJP/Orh+Pw4SF5i6NpmbcOHvRDiFsf/oR6ZzRcllX/0pdpfkqgBX71oNGYPTycCTg4oJqgMdOr
# DATA VWr4eygtcFCbPfRSmtIMPKv+Vioag8d0nq9pKq++rFozCQbRIlU/y5cS5UDao3wieWo1q4c0lUopnVnMKt2HhWo8wARG1UnFdDFd
# DATA O9mVR1Y2aZiaprLzasUcVFI/ZoSKXeNpOLiDxetPH60UlItvJyAmppI4oJaBVxk8imdBn2aDB5VmU5dGzQHJOIYEENIy4cEIHkg9
# DATA mr/IRlG4JiZSuKgNpnjvYkLdYpm/+oi6NizmoF5oVL6LbF9+1rZMTfNY8kHj9d6PeYrEbpx65af71kU0Zfzp/ooN80z6oFatfjtn
# DATA dC0yug3Whdfv796PM9OF5VbaluFqY6vrQhTyX7IuSv5Vdn3qmocqq/xZjLi8OohQtyuno4S+HFQf55IjrP7pI5256mNTIVYt1DpV
# DATA SpuMLfppeMDIidzUY54fmf59lESDwyMahip1Llmum1SrcneFi2Se2TQYcDJtpFLs/3aqDUp1CH0Hav9HW9tIl65W8Zs6ValAyld4
# DATA RF78kZ1wu1o1j1S9SoMeeTyqlUZ+aVQvzdQQXp7HM3p8VJPRT16H+RVgsiRUgj40/N1ktudXGnh1qVVpHp+UmhV82acRvdpQOVV1
# DATA sn84JiREJoGwKzIgv9KQwBoepXKlWm/So4eT4KEqQ63VHx2qTPVi6p8TKmidM+3vlrmaDKelOmXN54pH1mqdc7JGefGbqM78u/nN
# DATA dXkzvcRTtU4p1osJ5p/knvEYFayL1mr3R4+jyVEpPT4yVsOaa4dWf1UGEizm8WOZE5d4v4J4dNVVIExX86tkyCVMmPbwpFf2WhjT
# DATA TUbESdkpnWurRcfF4XLy/fOTMJyyJdcqzYIp16pNM6yYaltnuY8rHL2QumxLXTakLv3VutS15lfJINb6IZpL5AvE4wKjB/xHOp6v
# DATA XCv/fczhkHNrodhPN73dC8Rzqaj+HUDgT4vQ48AglcNCt3xcQTToEWga+MZh9DAcHP60zDEYKvchOmW5hlY+hLYH1TQqesMQbYYF
# DATA lJNTFhf0CKngyccVgjSxHhzLok7YQtvlRz36j9n7hrF3MZmmB7Vh4tG/m8Y37qCcvlch5ECv4bLyEKthTdakjSZ1BLl7GB0tktAA
# DATA yexqP+BoqJVOpeMnWf9EqSodfq2aSpxvC53C8zXpoxUF+AtV06xmZs13r7dp9TAPSPks7NyZ7Eql4Xtl+GvaueQXeTQY5u+iqkPL
# DATA PdqhLZNwRrPCvXqJ7JwaZa9aopalYSPL0eNKP0gGjyzPYnmdFrv6ohWmi2SIw+Ln4IvtcFTe680OMPsv90fReLBaTL6lgvB5qTJZ
# DATA 0KT0kQ0Q+AolhN9t4+lKHZ5ge7+NBrpr+9R6+NykQbZB/9bp3xagVaGd2D5zDcAxu3x32QDUjYNBIoXRUMp8MJ2PpE72/Om+p8uy
# DATA qSX8VdT2uGLipkVbp2GAioVBwtziKTQgFWgcP1wrvD4+IEXEKi0n1+6gb/NVz3Z+7SquU3mi+S42SpWpRhw9vOR6CcvnPK4gtmDQ
# DATA nn+ddok38WLOKkTUvqUi8O0CPdBf2wM5LdlU+Cg3WAncs8d5T9ncFhtQJWP/0Vg3o7T6Ql2Go5MRH8vEaHVAkzIeRXWODqgo86Up
# DATA I3vCimx/z2HsSlOjZtX9fBlWdCxyDdJu2KWrHuKuMi/gqLdkccxx9GgHuFGYo9DIQfOmqB8+squkOB/T3VF3D/G7FWkUml4eWSDK
# DATA ZL26g5uQZ70A0w2aD+5gJDnb8Mw3H9+A6VY7hO1T8uO1V90NoOVz6c0sx6x+Ssm5T48eFeIG1EGCo2J0RKDtFts0DeTLJDLJ20yn
# DATA tTqp3NA1e0EB2+qetOJbC7igOIQLIFBJejIpxCMHNWueVWvwSCldIavoYvBmEKSjMF/BPx5Fg0E4/TTXgf5ChAiD6fwxdbdHJg72
# DATA kKG7PTfC/CB7X+Ocrm9XZWdTxy6E3YLp8gRh6MdYG5FWHgaTaLw8eIMgVkx+ufTJK+9GPb2H/r14Gn/ySmlCfzjdfJ+nuhyQH47G
# DATA qVVN/u72qGIpjwpRqWLQqoDX9Tu93OyWu7CaRJ3XXQ/z3pFz7KuJT5Zi3Xb360DnDgCwaPKdLJdW77NsoAn/qm7IhTV4prJbfJJG
# DATA 7CxaXZiJbjCHyiwaj8tJfHI+ylaYeh7OTKvrYbSR/YRB3PT/hhqg5wjhcXrFXvCYf9INR0PkOJilhErUB3sCbVsgO+b5qDQfyLSM
# DATA 6+IAucn50Z2Mcb4Naz2uUA7CRzySywB+ULtdrrFvtGJEFmgQzBAv5rPFnE82FCtL5lS827+MZZs1aBbH3IJ5nDzSbncdlhWL1gOd
# DATA MejH/2USDqJgz4JoLRrW9h9tDDrYkYZ6C2Oviirke4vCJKveiY1FTmNguivVZNsMz083zj8LnbKOmatdlfn5pAm6NHms5rnRhcCY
# DATA Bqub82O/fP0Uso7FhvwMccdqWQEMm6fl/lDHGJsWStEP3rXnUrZ5+gX4rGHsql006mwXXIcljXI35ofDMhJ6Ya/ezRonN6HwJUyn
# DATA ppp597B76XcuLg8ia+Y/PJCTKZlyz3hJMy0n4WDRDwflSczNIl+pd6xbE+PEv1v67oFs+qAPwRD9JphGkyxklPn5Q14Uidb8orMh
# DATA p3x0X5RuWNKLUcWAh+Bjbk0FP6yQr6zUWaMCowA1N+zR/PSBmW0Ub3r8OLdiqHdtYYcg/fEeTsZTXvvEvryD27dPTk4qJ/VKnBzd
# DATA 9qvV6m21wQsbiF6PH+LGqlf1Wg36h5d9YfGebACk73zRk4Es+57wczUfn4fkgnjPVL1aHzS62Ph491WmPeHdQu/VWl6tO6r7x53v
# DATA +43jWnVE/+18v9b6ae7hoT+sD+vyMLKYXxVNyUOGT17IDk3kaTLPJYjHan8b35htxiLD7S3xC++by3bXqc1P5qq96HyQ7egxewDC
# DATA Aa+FL80GPKtKulWv0Wh69W7D85vVcb3qe7VOvVyvtr1ao56vmEFr0Aurq7Xarnv1Tv1HtXZr7Pu1crfp+TV6vNo5pr/vIulm1c8n
# DATA FQ6HNa5jni484PJ/q9FsVpthdrFsmr6+8lKk2qkdN/zapFr2aw28stztcmZURryaWMUl3+D7Vc9v1I5rfn1cq9W8ZudHfrfz0/ca
# DATA 9a5Xr5H5+J1xrdouN9o/8ludfPE6/W4YBCtJtptUK91Rza9Oyq0q/XOMjw26XG90RrUaXW426Z9j+ljIea/VqzaG63Le2Gipavsi
# DATA GeoBTig+UpHgA2Xhhzy/P1Cd5VBPbQ++1Wq2enVcMNEneoT/d2gAzeoV/+BbYS1shu1DFWM7+Faz22q3m4eCMA6+1Rv2O308wWFn
# DATA +nnQqvuDQ1neP/jklfvhURx6P3yHpgsfBSPCnqV7vH0spaGwnIZJhGf1kLbT7RieKthtSZApG9IPBE16fj7o3BEgYG433kjNb74X
# DATA Up+OgpIkXViaOywGwgDOSu1K4/ik1JZAGCesdsrtMr3fGt+imWo+xWKg3IZ5qmFWH9Ax9LyfyN01y6FKgZx8A/xPP8JOokcXWB7I
# DATA 1gIkAliARRK0ql4M3HgI0RY3YuSjAtWNYDZX2tJK0c4Ddyqyt2JjDBuuE6k8Xu3rP0FX/+QV7N6jQSLqz3kn+ZQ3QHp/CeIy785d
# DATA swWy8tkiTJb3eV9AnOyl+9a95uZ7SRIsK8Mknuytf+7eeEyPWs+qvXx/FS5B8qifQQ+vYDsg5Zbnlt4t75NXDuwMTsIJTnmLwNl7
# DATA wWyPEzWq5Eyc/CBclrxhMB7DuPe9RyAOoP9KAkLIz3vK7ksmoH39DlX1npWpW+A62z80+sWs40IvXYzH3mvenuSiMgpSvGyfLqkr
# DATA lJRcObAycODh6KdwGjCt/6H3GEee+yPKlXrDRVLE44/tUvPhfCm2EqV9pB9P5XH9w6Gqi1z50w3lL0m+YSXTo2i41AJZplqwxWZN
# DATA WYY4JL6ayWC5h8nzvmmKEFS4f7n3ySvfksjvJ69Q0iAtCscQg63gbnU6g27Et8NCkqP4ZGOaAkYvnOZ0MdmLBvtZad5fTHphssdp
# DATA fgJ6Qfq1omsz9+hAbSLdE1o4JC68GPSmT17B19vUnaPpoT7mImdcXslyv0iQ/R9++G5Fdlz+gI+H0HewwHmvg4vvx0jn05L3CAk/
# DATA RmPIo4HdkeTpt8Yh82588krA1RBUsPsP3DfJGN90ftGbKMe41B9H/QfUp7D19KNoEsaL+d7ePvo4MpWExwQqskxROlCYJ/yqqkKy
# DATA gvUN3QqYTeDldj3FU2xo3htOUXC0DR5gQr0JCEPeOqZMv6s4WyiNdNGbRNSQJS885ma7S4/xxwrYZ+jvm7Ixa081NSdE03GaCv0I
# DATA OiHRfLm3T+lPccNjldW/RPZ+LAcuguPwU8pkhR58K+iP9tTmT37RmEBzGgipHY8ulCF8RX5+/Kl641/ICBil/HePb6A36ud+/Klu
# DATA Jap/7I4HA+i+pC/Xl8yZyfdXyKuMF4MwVdnIBkT6ld5nNsnN72kSfbSwtfUNWbvPnXZvCV5Q80ze+PHO18gw70txaICRzzhv9PhQ
# DATA Z3Uve3xN27C94H26OFdRVfrzDtVBBZC7CFTT1HbvGLmASvEdb+3tB96PKxX+PCitu8M0FCHgFMXkfPDwahVGMp2rIoxu2TOmWs0+
# DATA 9MVsoDeT5zbwq3p/XW17X7/H/VCekbR4S3uqtrPjTCgBiuOwwj38sfybN2+z4JW38fhhZuB8S6qbjX4ylWIe3tyE8jC1oUkFjYhE
# DATA VjDAJ6+s28lnZ4t/l4zxR8kAN4Mkn9mD/K5HYvm2zkT55I1towqCZGy8Fn7Zlu0DlZdPQAU6Iewh1maysMlyNtSnzoCyHv2V8N30
# DATA iCaDgD4ew3jPvJcuFqxM95YNdnVoDlSstyyYTWY3ynZ0/QCuGg/N39RILjeQ16e5FYMxvkV/Lw730jXfEU5UU/1cycyEzCm/JrXo
# DATA /c3fUK5hEDR+TfboT/xufBImb1Dl7Zkqpo6QMombfmXuaUJJKDjbNU5M0H3VQ8/qEKjUvNHRBds0mLwRJEB03R4087nJLJHLsu99
# DATA 5zvens7anTs6J8gUJ2RMwNTbnTuqKLBf3CLLevTmv+AsSHfjj/tSllu3pKEU2MHKoa5+/pLBHXzblzuyZKU+MDpWM4+kGI+kDXGD
# DATA SUR+21f3FNyHpMVWyjkMU3Yc1PK6Rdd0Ru5H6IuWUaA4ph23duDcQ/Qi5FGZKVWyTmQ/b3G4USGOvf07dxkzfvLK2+ZQGLrJrT3A
# DATA vk9eka5H5f+ufOc5IHf3efw2ttXt+fu3UOB//13lE/rf9E09S47jOYdavWDu1WjGcksS4MNmlAA9tP49BJ5u52/N3lXjd/3Hb6wH
# DATA dYZ2eK4/kc4tM8DsQKY7mO0OZp93MNsdyH6hD2R7ue3G6hz0M31Q20TO+OfcCcCxdXz7/oxZ9+DZogFkTfTp7ex23lbM5+SerfPc
# DATA z8upxvOIW+xAKedfIs53X6WRttgN9SIZsmFWKjqy3mWt4MmFYMzf8gfVi4tX0qX7MSpX3rSc9nU2VBz77g9W1r4YphIeKBz8t57h
# DATA L1wOroDZXW7aA2p38MFQewEPJfMlNhWb52fCG5COAj4Rqy3KUxsuaFrIx5EXPfJrHqK6HuYglOZnnA/epRTFScX7wSyc8jnfIZ/d
# DATA p4fUYX42Vo/SGsHqyCY92YbAgk+4m94MrQZKaKp4A3Zk3vEKMW7NI8DniTnbhBYIZB/hXJqh4fkrHHOGweF0NytDeB8sTLjXm+Iy
# DATA sx/JOyL6aTEDbEgrHrAU/5gypIqHCPJQjxkAqaluQ3A5ZgqA4SIhFLFYZUN4MQ/bmhQcenPo7Tz0lrcwx6/j+HUuCts2AsTr4t25
# DATA jy1sFh0EXoPYJojzDAPP0+N42+YusbvPs+nqckiO1z8Yf2BRRG3J0de4sTEICY7lmICuZBUF3JvsvyoxUd0Bp7wehUaS1MxzZrjK
# DATA rnBUjLd/VJq8iUhzYVPxeUMULk4C3m/UVJtJwhnvPqrIyH6b81jIqkQhjDng2w4Z1U+ZfJoLJpv1SusKsymREfpZR2n4wqsSaFWZ
# DATA 0veYTJmHXo15wM8y5+PNd2sHfvXV27FChcV7muqe5pZ7alV1E33I7rot2cqKorC6rk21CkYPZt1gblMeEWzgJxhIJBN6L+8JVuVU
# DATA q6HwXto0s0sy8kTH/KIZ+em51MBtSQLzJ1Vbsk5rp5Jd0jvUzJW7FuAMMCGzBgCbmopBo3T7BZUKxC8GUL5HzpDGZwGNOmpt9X/4
# DATA 2HDKPZ+BonG0USI4suLdGww8PhOrYEGq3WeGIb13sYaiWD0xETCedgH6dQn0MigVIE4jDt6IXRj0ttliPOYfF1iGJaceJRr8/zAN
# DATA hXlHSGyE9yfqRVTFQlWvSaS0zWPBNuUsECwBsGAojZEI85ooxbSQijSVwU+zXDFeH4NA3xrl4AN7IfNlcqXxAC9Nwq3x4qNm2wE6
# DATA 4OyA83nAuQCQHHJ2yHk7HH4GGCs/ordx50iFMy8YqN6QweYCZyOci+F5Y0bEB+GcGnR6JNR2eepF0RaLh/BbsaKAzJgShQ+xCJIL
# DATA 8VlsV5RWUFsWXx3VmX9OEznrzk45rkvIzJBUAsFgnxL4FgPJLpNhx8Mhtn+Bpo/HgtQbxSf0s0ctJO6S67riKXABSkvK3TH8LsaZ
# DATA eMgDA9e5RV8pMSsuTt7pzQOOZt5L4K7GxtOZEtlFe5eDckGfMA6INE9oxMpKBs9b5imDbIhmydRgnPJ2MSAdFPGIsFiqR7UBNd6I
# DATA RjNuJS6mnPKhFKZMKo4wIkGnI5k7CYjR8bJ4QqhxrtgFA6CCB55mCtlSzjeDJY/E2wuKNpRQJdpYl/G+ij8Ow5CKNYiGTO1HszsA
# DATA NRAcYg8j9iGQWc1lCwbrKNMv6Ir4hSGg9xHL+XisU4gEGVmxNi0Cg2SKuiAG0fUWSzHq5Rz2jE2iWwr5YZiuKaDAipwJrxKqGlMn
# DATA lMpxyxOwwsPIxuiC7HWScB2IRZOWNI6EUlwwiHD2Thyd4FRFJknW+yH4XwZUiYQLGfuh+MB5CwIT/MQDibjqkDKLncG6J/JOwZN6
# DATA Kq2pTodRMuHFkXVzWy7UR1Q3Mh+H1u8Mx0gJJhm2depBBj1ni9+pxK/lfqoPNkeCAmp6HqSChXl08t7T5J40urLYA0NpJfltYsjU
# DATA eR4wPMbUgIAvtXSwmEcYNoKEebominmS2U9lQIG+lISNCSHguppSbCztX03jE7FP9BLqIhgjQdiqC/xmzOnPsa8StS19kQo0QyiB
# DATA h0b2bYJLrLgCOj+1MrY0RGMj0pXwdCGh5qbqI4xEFSYlpCbHAWnsyAhWGGRzwzBPEabLIpusmU/YtLIWzhfM/AKi/cePS0ZDZ34E
# DATA kd9kaSvo/H9nvzj9/ek3p//79EulkfPl6Z/o/1+c/do7/Rdo2tAPn9O/v16Vzvmf9MNXdNNXuJ/Fb/509qvTLz368lsjovM1JSqX
# DATA +SuEdn5+9quSd/a39Bw9g9ugnvMNvekPLOPz9/SDaOr84fSrs1/qzPyZbvm9CPVAbMdp6TwHsxkMyji+RANOj/7Mc6TZR2FM6SRR
# DATA X0OwivfWw9lY/POYR8RQxoZ0FM1otBhb0Qg9OGIVcRZmMYNsLhSPx8o/0Us1ze9WUR0sJ6r0VE9x0jr5+Y0eQW5aWGddy1yfvE5m
# DATA OuZWQLrscvGBsfBNm7vfle/s0a9YYYf9mnLrsdrcCmfqBHZ2bLarl9jB2nvI6BONU8pCjAx+UXsIyKRhmAOmI/InXI9Mt5/OMVMt
# DATA 7FbW0pxIwhxKieYr+jrnm9/mgOaanvW0ZHbOL4bT2XFI4DqQgBbcuSQAeEmCmzfm/K/F9+/k+i/q+W/G8Yt5rtZDpsHz7PWu6xDj
# DATA sWqApXjyr15T3lUhD3rdZKZWElXjUZ0leKkSvgmlalJVNyVPUWB7yWg5H004FTlgwhW0qwSParJsIZIG4jHLyyywUguW9Dlqe67i
# DATA s3JMbhgcx/AKSmtG5xgvEHETdqf0oEYM6lzdYYYXRLEIsR/AiJNgOrfDYv145jR2nMaO09i5To2dXb3KTtOcXVHyDUP+yyD+qwD8
# DATA Tm3Hqe04tR2ntuPUdpzajlPbcWo7Tm3Hqe04tR2ntuPUdpzajlPbcWo7Tm3Hqe04tR2ntuPUdpzajlPbcWo7Tm3Hqe04tR2ntvMs
# DATA qe34zeCyajvtYXPYf47UdlbXnnfS3OHaVbWHXZkev6vVyjGkNRuFWm+0OnndnDDsDJWwEQ43Uvb6nGi9xTQgfU7Vl2SYKqPWaOVF
# DATA fOpU4WukkdoNr+FXPajb1Jrdca1T9fxWQbWnVWs2O71VpZxG3WvUuj+qdRujRufY95uTWrvmVX9Uq9ZHjfZxvZbPQt8fNHq9NYVo
# DATA dqpZIWp+1xSink/A7/qD5qpiD1Ws12j7I1WLlnqOeWBFPad1CfUctlhLPYeMP6ee02x0gsuo5zQH4bCWqee0/FatPTDqOf1Obzjo
# DATA Zuo5rVaz1rl+9Rxl42U2Y+MX6qKgo91t7qZ1gao6+5FS9/ik1GEklVtjavZHhzsr7RTfpgLcdmhLIIa6C0cLrkZux05xVW5HTTQ7
# DATA BqyijQ95J8coGMQnB1UP0Y2qp1syJ9DD/Xr1FTrsbqB5W9ZPcrVeuCm3VibuvCCGc7hhP8Cqt1IqSesitbJuuyVlNdQo16Y7SmYZ
# DATA DZO/80OpaszYrOKTa+1zMGKu8uzGVIXRkxegEKey41R2nMqOU9lxKjtOZcep7DiVHaey41R2nMqOU9l5uVR2oqHgN6x7wOIf2d/E
# DATA du4oj6kcl/xWYlvcP3xsyfQ8knpDZdzhZHDqyCRzi56A/M4nr9xafYcy6kPtUNRLVm/MblEHNOguxrmHSiTofRzjkp7PUH685NM5
# DATA +q3FLFW8v1Zn4K1DaXzwDG1NBmWyUNY30A+vbfP4V1QVBjObovLiVGX+cJ6VmUbHT1551zp5Z4pBw6UqgUx0C+d83BF0dwR95yPo
# DATA +QNh7iy6O4u+empwI9/ms3BGvWDjud5ik9Nw5I8JaGHMacaWoohvo0EYpDnpFj4RDWZLKBexp0lpOJNzwppJhbfSFU7L7noGnYvA
# DATA /Izw5UzOpyhB6VUIoc6Ej6/HtIvI35rDoGqX1Sp/vcKuMEH+pNjgFXG4/jHjMzdXeLst6D9DTsdkL0qtqt7M8m4AMVOjy+c8x7t1
# DATA hxk+7adWGNqBKHG4EwOa3MfkrpsI3dWQyml9T33efLccr2eWO/60+U4ecxXNbD/cfJ+M21x+/rSFVF4Ommo6d8GhNps7XMwWLvec
# DATA JSB+btO6Zr8gWs9DnZ4HyCdd58U6K5BtcljfjAKCqtnykgXXxn/+5n+YchQzbtX/jClKMeaMg1nGv6qWEnlPWrIARQIwWsxUDFMw
# DATA wTMXNdhKI7JCFmUKZjOySebXpYEZvY8msdO5HP8HH+sc/Eeah5a5qnnxQ5PMnpBxq8PiKuZl98zs5LPuGtnBahM4w2VVFFMz+ugl
# DATA XeBYMFsK3WsJARRZWy/URJmhXrSB/u5/bW4gbfTSPO+gGciQU91AH53E1EcTGtg8fcovVRCExqTFFJFIckmzivcOeXmAnEl8LIQU
# DATA VAYmHACxwVHIwyoaSPYPq3YKNbuFaq0nbxVTghtrFzMsXLRZ/uF/bm4WNcRIqwgdaD9OaDJies5UTYTlMk9zeszpyrzK8smbBehY
# DATA A4EOwuA7pDE8PlFNlMeRTM3OsDjnB63L0Rwg+slbyS7RjTVUNi5feIT79eaW0mO8NNXHQTLxeHdXNsSd4JqI4wyOwYVNLXNEDcPr
# DATA FxjrQnH304FQaYTMHgue6XAKERxpATUb6IWs3BHNhZMDu2Ptn1l14snbJyvGjbXOk3ig//tfdvdAb8DJhom4BIsHfMK4mvKVPFBI
# DATA m7tUMGb28sCbLMj/jIME++RmoE9GRXs/EvCoHAxBJGgYSLdBiz95S+Sy+zx0lX/ctavcj4dzrwezD9A62bAGH9+jKpqAywacMX3y
# DATA PJgcMCN0MPhJgP05yuJTNFbCeDyaRGOcN0BNgaWCkPpni0jYasCCyMQq0oCaEfoKukquGJdqoDwIlIimDQLNFanuu+/HOvaoOYV4
# DATA 9qFignEiqoxw0DEP4rphFfHPk2gHvRzkLk6c24XSLhFKc5GzlyRydlG97meC3TG3/3K7bLfMucmRzrFVkxDlEQe1Nip3P6MskM8R
# DATA adp53ND2vsfrUPFe7SVXruW9lkZ0k6L3asnVbYYdW4IvmARVvJqhxOZgUkliR8IGeRKbwEUWZFKqfSogPIEot6H5yxq65C1SkS8F
# DATA LSAlg50RUoS0yIW9xmoUPzfbZManeSku8PcR6ZoeQTRQBMaFt8dQgVvMglr4RnFmHRg6UcDqjFTUZhL1OGZCiHUurYV5D9C3h424
# DATA 4Ns8ztmDbGaTyuLtquBEnWYdXrgLdW2hhisvE3i0k3Dw0cHHneGjbWtuHdatwz4hatwIUq9nHfY90f20maIzxcOno1RxEyrhvPcH
# DATA 5sXHBnPLnOqnTF5b3bqyXpgtJGXLY5vWFu3lDXu1ZtP9hUB7YSlh01O58G8upr3piWKYshhm3fRcMXpWjApuXDnNtQJvskJOYU6D
# DATA aMD2IAtNr72q6StVs6h7oV8ue05FS1ydM9VK58VFcBwy1/p7NqLytO49Deo2ppKQmX71DirivKlgssx1oOdXQhwLTXNWQp1hpE8V
# DATA Uo3H9lvCmfYnMuNkCB7qmZQRkaT+Y1arFgwVKDV6Bs+9qQcSjC22e/YUQQhPAAxkV099DCQuY4+sOw4ktMz7yiknIO7GAo164na8
# DATA 2nDZvHF90DiztWxvIXQ89RhFLV1o4fM1wF8clGyJAzIVUjzJaQP+DyXi983pn+jfP55+BRm+rzx8Y1m+b6D196fTLyHKt6oO+L9O
# DATA /8yKf79Td391+rXHQoG/Pf3D2f95+vvTL85+Ts/+QSX6tZIQ/PrsF7hGv31z9rlHX6BIKEKAUCZEHuQ5CBaybuCfnRjg84D6c2P3
# DATA MDwh7MCT6FkA6lolAoBRfTIEfUQPlF1aBoQGPqzK3lOyunGPNQ/U8NzTg5Yesxczfg26EKdHIKMv8ZNwvphtlQC8B6oLb7BIsdmF
# DATA +rMTAMzhfT1K3LT+32qzXJ/6HyMsVljJbs3ZW1HP/Ha4DGdRSGhD3/+WuuCBZQgS2nFyxTKAzB7GktCLOft/dUaLuphTAty1Ca9e
# DATA CpDGGiyCU5+fRkMMOiwGzyLO2C6XxA/BoRPy2WWB8gCssEIa3PpzbGFYMPW//JiqzSd674k2NAmpEhJnjRtM46Kj6Yos4O5muRnr
# DATA rHS8pyUOuHthnEigQwhXhxC0NOClgMHLEQS8MVBwDZhgJ0hwYURws4BATLRYHQYGPDO96jokAa1Sq+WvDVnU4mIcvniw9I6SYLAI
# DATA lOhfmq0+gMYwv8bGUoP5RYmlbPrE0vwxh56w1sa0iOks7MPzGyi2kzig8evMzE0FTmUfHVXgEPJlbIDleFiGcfI4SzZU8cBii+Oz
# DATA gSAHxOhYAU/lQWmrofizhC6lvJaqWlvBN1kk5Mzyjab6Kt77IQTk5IJs2ru/AAxJ4sXRyFtMqZnmcoadX5w6GUEnI+hkBK9RRnBn
# DATA N7TTJOmigPpG5wiXmSJc5QzBqQo6VUGnKuhUBZ2qoFMVdKqCTlXQqQo6VUGnKuhUBZ2qoFMVdKqCTlXQqQo6VUGnKuhUBZ2qoFMV
# DATA dKqCTlXQqQo6VUGnKuhUBZ8ZVcGwHQ6GtUuqCtY6ftgIniNVweIK9E6agnnxvG7DEs9rV414Xjtfr4N+2BgM16jvtXxbfa+Rqe+1
# DATA uhvrNmuYSa3a8fxa26vVGl6n7XWb5VrT92qNGrUXXfXbXqdTkOVrt7qdXmedLF8uy7wPczW/9EJL8rDWNvlt5gUmq2Gr317zvO/7
# DATA 2fP1aiaZ2Nnt+bq8UtVX08/qa7fnG00r/3Wrvnd8f7NjST426u2Lvr/Wstu7luW/vmP+bXuRtuXHG7s93mrbxbfFHnesfnlEFb/V
# DATA vej787VX3eH1FxGJlE6iRSJlLLNEIvvtYNCu5UUizSNGJNKv1nvNbk4k0u812q1mJhLZrw6qg6ERiWz0W51OIxOJHNYGrc7w2kUi
# DATA pxjPy+mDZbbOIUcoj8MrWHfwrVCHxlyMH8xrNSLMQR95Gc1mMK1fs4dFVbidTAXcRXl8b6Vi36lRzm6KlbmM6kUPpYsoLajvUVXy
# DATA aNdaq7QsVUPPrhZ1m6d3teTrRs9asU8+F2gtCDpu2aGg9iNIOcop/TAJD0B6uVml0dRDqVDcLdCv2Milre3FwRTTZIIHV8xE4JO/
# DATA S01xCk4F0qlAOhVIpwLpVCCdCqRTgXQqkE4F0qlAOhVIpwL5kqlAroo4ToKjO4B6NKrjjBkV+bZ81SdZUAlKcvE9m1EAveoWPU22
# DATA 8DY2RO7V9m998sp//KbCiof31vIM8DN7kn4wk8MGeCMls2/S8ZHOv38h6byBHs/HlybBdDEMmKdfTnXJeUTqzjM5+oZDVYFILoQP
# DATA 6UY+/ElwICXXllNIzJ3Rcafv3en7c07frznC5c7iu7P4T3IWfyMf57We0RdGxJgPImfHvcWtvGb4OZ8+fcxNcHWKtwONqsnCkA/I
# DATA KtS5N5nsK5VE3UOnHADJCP10EmZYMxcMo2W7mWeSnERTWfeqKtZJXgVSfJPYb8O/btZTNE7ZNpWL5ttKxGTdvmZy7zfXZd63st7J
# DATA ZbxaaW7OuvH3dtb1RWVHe4PwKAlpqn5OCay0TAnsa6YErbXVX7drv+ZvqfyNDJ26l8CiZYB4Xtk5LY/Leoh0ZyK9WR9xz8E+zJvm
# DATA 67sMvSrCkfXeMuvk9g1Msi/0+dLcYTqXoUSeFHlGYxJZGnxzbylSjrlxSfMOMH+FTo3GEQKBCiBivjcT2DCIMPfjx8AhzJQaJ8FS
# DATA HI80J/v+VBNrHC0C8jjzMGRqcEVs8RkNcAS/cLRekYKsydEOBJ4v3oH1gld0yNoh63OQdQE0OVTtUHUOVW/WVnqWmK/yvSAw9WXI
# DATA r34I/T3DdoRV7IzriPlkEBIvGf4mkS4OJ1E6Ywoa7yOjrsLgnXlzQkTmTkJWZi15es8GvFI4wzJ+Qo/AfoqIOq/guEJ2Ze4j1/92
# DATA pKiPRnES/TQ2lDeKwT/w0mAIfZ0wIVDEFEymVdJZnDGkM0URk0apWUQYpEv2vKN4EoKUh2cThPtKopMhVDy4l7w1OdYIEIIHq5Rq
# DATA C6sIig0cWxU2TBly2GYQ6ry/C2Ke/ACIrROKtQd6kNmAaDDRYhowsCG7qnivR9MYNkTPaJldDQSm4cM5A0leUkEFqXE0ThG2UiOs
# DATA gkBiAhN+mSUUug5MrC3bX9nCCOP4SJfwQ5xolnYTs8rN2SIsyIL9I8rIiozuglB4jZeKLZ9H/PSBWFrmN/SmSKF/TZn/dQiqdi6E
# DATA ZiRl0VOWC/P4LBjktlG983RboT4QOi/pFeFSUWbBU88mPIRJGYUVTOhne1l7cAAwA6fB3BCGZf6I6oIMlsooE07Fp0RVhl2uY+wv
# DATA YVPGEZrENuhlitg45+YhJTAncBgNoAZb8d6MuUvC/RlmMpDAKcA4xOCXWLlZUUBiZHUu76vJSy9Qjb2wGPTNeorRJDVXxEks5YIm
# DATA 2VeTs/zz/GN+6qUXp3LTqipPgdR4lo1lrFgglpuJ2iua/Sd6X80oT4yDpZIOz0OVlEbCq32nzy6U5XoG0UTGn6t9A7Yp3n1f+w6U
# DATA aRZO+9H4at/Ce7jf0j1IL6HZI+jVvq8pAhbD0OwZoo7HWHJKvS3/rtuL8bVp0L548yunROumVrtTBruJ1As/kbqo9OyzRSFs9vRe
# DATA h4ZpsbKvXMF0DdPx+fql45yCgnAAcxgyzyu8RV732eJRfh4pRHeUW/ByG8s1CM/oVqVezGSjsjI5zqa9Je8IDM3ZnAazMC/ABBhb
# DATA rcw8tE9TYJs/VlhbMWlK54VZaRZNKEQSNP4WAt2c1RJ6OQ7PJ5KGTU6CmRZy2KkN1rToB0nIEfUcG3YapqnWKnyJoFumcNULHoRJ
# DATA Tt7qn0+/hOrU2eenf1IaVL9nmasvzv4Plqv6N+/s7yAzdfrbVXGrf4JaFQtSQcfq87N/8E5/d/ar0z+ffnn2S0r0q5J3+q90yx/p
# DATA +8/x3Tv9xqQG1azNglc/h64V/ddpWj0PSrZkw3gewQYyMKbADljuWVwEoa2IPcEAoQnQlavBCXMyCWlMOWjB49JQCfMM5FKMMU72
# DATA 14pGHo0cKUe6tkpYvY4NtOgnIQYLJ2BlA1AZBG5avarYItenXQVK6EHhvWslq9jEzI1vssFdj1gVeb2Z2vQLK8Um4XgQLHkfIdnH
# DATA g9AJVp3XbleuU/U6ugG3wCxMcFaUGetxHG/IAtty+tIj7A4uE7UKYm3B0+v9IMs/SsJBFCIaDY0CGlPDBNGubDlFjYvRlODQQmrY
# DATA myxSGc8Ehi1F1bsfzcIVFatdLHUznil0vaelXrVLIZxulUMBl0YBWqbqEs7/pYg83ZDjv3K/v5Pb39Xr35TTF2PMl944+afVWa5D
# DATA fSpfRG8UjmdAJwQ8IMFsMpcVOBkt56MJVmSl6AfiakH0jhMuc/4AaWlUi6yO0oAJNaN3COAHx+QnU10diVCb8dYDrMkmC+ZSpPxP
# DATA IqMLtF17Su2OQIQpxBJ1yGe6xBFz7jc4cwlxWICA5YnYF6QCIcro/4McvOB9gHoThZIC4pcwgQKkpugf7KkAztNr5It5DHqoPit1
# DATA OYEpJzDlBKauT2DqPD+y01xmd6h7g6j9MqD9ajC7U5JySlJOScopSTklKack5ZSknJKUU5JySlJOScopSTklKack5ZSknJKUU5Jy
# DATA SlJOScopSTklKack5ZSknJKUU5JySlJOScopST0zSlKteqPlty+pJDUcDpuD/nOkJJVfed5JR8quFL/l1dudz8qNcq3T8WrNRtmv
# DATA +vS35tXon0bXo6/5GuqHnV69uaoH1W17PlSf6l6t2pmUaz7901BfC0JQVMnVfm+dEFStKwlT+SNy3Fr6qG5JL9WbLavplQ6SiBLl
# DATA havCRhA2w5WMNto1z+9QsZtere5P6p1yrdFU31byGfZ6w7X5rK/aV7XpNZrNUatae6/W8L1GpzZqar44SwOr2fDDdUmuWmyrQTmt
# DATA 137UbUyqnt8s0z+1zsSn11CzdPC57Hfoy+oPhZd2Oq2639/y0otIHUkP0VJH0tksqaNetV3zB3mpoyH/z5Y6oq/BsJqTOhrWBsNe
# DATA LZM6aveoqgIjdTQI+s1uM5M66jSa1Vrz2qWOeIdJmaGHrSWkMpuffdbgCT35L3VzezJgaxrJzGCbyA97ruzNO6gP5YJwLROEk6W3
# DATA VYEiK+3VgDx7WNk2Rw+FD3YVJ9JIwy8m4F3AX295bLvz3ihCZLWgHQv0BEJvLk+hcdto1bZq2nz9bC6OUxJySkJOScgpCTklIack
# DATA 5JSEnJKQUxJySkJOScgpCb30SkJDpSPER6+owKWTO8PvyqXRciCrhxD7IXBTSs1PacCIkq8uzdVlSCOyuqzVh95GuqwgNLxFNXTE
# DATA +kAfUw7l4kleiEj9fp+S55/TtT+/MwUpEsACvY/vW66976N4HozlfB/f9V4wH1U4brA3vHVyK721VDfbOkPZSRZ3VNodlc4flbbO
# DATA NbkD0+7A9GYqv2fgIDXOpA4zMw+WXoDfc/Tmc2Y+EXtGCxiKcNhNCT+DNm88jk+2n/WdRA/5+PEsieOhPn8MnnHTUcn/YivKIgnT
# DATA J+A2J4+YLFGUOVUJyqePW97z0sUMg2o4UD06So3yESEbJWyUkMODdYJObxzNsYgT0+QhZSZsETLpJ4tJ7xDcMNGUz2On5lD1EMHe
# DATA Yz6/+zFCuDkGk4Q53YVBO+3HMT/RX8xAsy3nmrcxaL8BDJEsZR+dxy4qK9oQJOtgAUSS3KrTMBykejiT8qbzROAyteMoHg/4rCty
# DATA ToWlOTDTgaNVhvjtiLI8XjJRuKk203bCrMM06TiVrlnRuQyYyI3jOYpOl3rxydgLxmnMB4O3UoS/TebNXUeObdNbw8RqPCZs7jHa
# DATA 5OrSN0epPkV/AlvE8MzkPmOc78U4XvGYUT0byfvYkBKCHj0a88lcnI1PK94bzNbMtutpgRqYA2UeqaK0wQAbgTgtcwxRsfoH8/NI
# DATA 3bnmOM8n5EgMryC2o+L8u4ejNHgZdZ1gwq8jR8etoyjh+4u5NC621czUaWDhiTfnvXFlHCkVLpjFT0FTz+I4qWE0fyDpSXyFUyRo
# DATA OLarJDLnuYNkcjle89eFiBpVR53/wsTm6IRXzWz+ISofjTdEcFpGp2sgNM+0LYXwCE3BQNTL+AiugdPcMDMyqJmqvodhFj7vGijO
# DATA 7/Gwb7CSYpO4OSbwF+cgd5aIm1G4GUV+RlE0KTetcNOKnacPG6cf1zetuI+qyORwJDt6SvHMcwPehESpBNLoMke+vL2j82Qx9QNm
# DATA wDIXMnWO6mUESaubZT2z0B7d8n39xdv79nmZtR80Gc5dzFQ8O+vy3GhaWe7uqqDK8UZWKBnPd8iluj2TeFXfc5BqJWt2ZdbzCqlb
# DATA siZBT/o5F5XcIZP6QZNLcyHDtZX2eRn1t2V0oxCqzF/hraye9vyqoUpXi9I82ZHhLH2bxhbqHd6RmYuXvFbn256xW29CkDr16g11
# DATA zwni0zTLp4l0eJRgoOSntGQWpt+im8U38nDEXxUPm8xMjchpxGy1Ud8MdXhj+FDWTPSUActgmNQjrQKVGdNzWWOZJrBNRatMnpZV
# DATA CEz6s2mJ5E6dPgg1C9oOKqcvDvZ26jsOe2+P5jug/UIC7Yuq7DxlIlTeAZxtkF0FoLYIDZMOBjqCbfhCpQibVWieKn3qc0EryP+9
# DATA Yk2jAtHrVSsarVDlrtUz2oG81tpHnVHY4lsI4so4GJaMgg6jrEU6UgCrYKfYKS4tq3aLvzqq3307ibBug12KHEWkS9Cojx4Cw3D0
# DATA X85zsdphlIc7NIHELDBct+yiWDWFyFT4SdVBBt7CpSBPHsDQtNSKqBrUYrJr5/s+1qyQc8J3hZwL7a5ZVKHc8fqF6RPCMaqXZZQG
# DATA KY6TYXu2tVrE9Km89ISziFsyjG6/Y275WNs0ZvVfzu99rASpBTo9fQ7z5KhBfmGPl0zGZtWP8qjEJ7ECgUWwzRmll62r15eGu9NS
# DATA DiLg1ocOj6Ud9I+nX57+4fSbs5+dfgXRn9Pfn/2KRX2gHvQz1vD5nH6DutCvV8WDVh4+/dPZryA39LPTP599fvrF6e/ox1+yBtHX
# DATA JY8+fXn6dZme+ApJe3zPN3QPvUOkhTaKCVHqeMsX9Aa60QkKPfuI+ofgL+N1Yh5NlFrYsiQLgrgkA63anZqER9Bf1nTOsvCv7NU4
# DATA 94RJm3Mq0zQab9UQemMUCKuBRRnudIQsdK2GhJtWElrXLtenJsQbAkbxzNz4sbqwXlNoGGXD9NvR3ESCr1hNSESNGS9IrMhS9HnZ
# DATA dYR2abErVxO654nwOoTAy/NFLzQtLxH8CHtoJ57sBK9478VkAVMjhEiNeAy+d1B6YI2AOTwAywK12SXA57Fs+kgQPpywHqME6xh8
# DATA iVgjSGKL4kHbTXIziFnTz56WdND2IjjRIOfpL+LptU7QJR38yxE6uynnfi2+fSfXfjHPfv2OXcxytQayja4311uuQygoKxlItCiB
# DATA dDXPc0TcsFlTb/7T+V2YsvMhJ5YT0Q0IBZiIf2d9EyyBsdqK2hLKb5kEUypdasotpTXJi8zQZEZD2HS+k2wQ8NUcB/lRD5TSMKHR
# DATA LnP6kSz364UtJMNkcixiZBSAklCqykgiL0VQuWR5+hgyP/FQpIvxIjJE7/4cxY444hENPepVD0QN5YQGCuwZRB/kDQYJ6k4HRJ16
# DATA kFMPcupB16getJtP2VHU/HzMe8Pg/TLY/Umhu9MOctpBTjvIaQc57SCnHeS0g5x2kNMOctpBTjvIaQc57SCnHeS0g5x2kNMOctpB
# DATA TjvIaQc57SCnHeS0g5x2kNMOctpBTjvIaQc9M9pBYXVYHfqX1A6qder9ZvU50g5aXXfeST/oyBSZdxHmtWYGzXAwrG7Smrn7aj9K
# DATA gP9F2MeXgihhnzaTNDC9Qa2mFIZyt7eqjXNut3R+KG2P7vHot3KtS3+r9G+3+X26Pq51q3St5fm1Bl1rldvdst/wR43uez4Ei9qd
# DATA UbsxqdWb5UZz1FqXk4a/KeNKwOj2Uc6AGn4NmaE3TMo1r3osEj1bqjEc9rqt9RJJ1RXzpDw3/eqo1ai+h1I3us3jRnXSqDbKjSp9
# DATA KkoQdYN2r7Uuaf/iakBi81oNSLqPpQZExei363k1oFq73ml0bTUgv9roNAc5NSC/06y3gkwNqDccNAYDowbUrLd7nTBTAxoO+8NO
# DATA /7rVgBQoWR/40GUtYC3libBxrbwdhXh0M9xOdm9R+MdMlNZNinQYDXPdUqPSYP0fn/V/VtejWvlMaXBjDdOCXbggVONBUj7C1Bh6
# DATA FtVBeFSy1t7tz57fnT0sfatebbZbPQ777Zc2p9S9YFI6y+ks7F9UlUhjXkQPVyCVtSK3eXFcLYVLTLic0g+T8GAQJA82aw9lNVyy
# DATA s74ZcxRgr9gQYyenJOSUhJySkFMSckpCTknIKQk5JSGnJOSUhJySkFMSemmVhJTSz0fWsa7sPHf+HFdRhkd0g+SUN9WRVhfCjgB0
# DATA I6jz9CcVFvN5I54wAfrKIW8+3oalJGGrCnBQJZ6q42uakDZ/UEz6qEzk9EkLd8bZnXHOHbVxR53dUedLHnXeSD54PUeg346Y64LP
# DATA 0nIIsnh6Vh+FftboNm6Cj1s5F5gO2auiDEcp9/qT8yiazbNmwMquGJLmzlpu7qZN0lyrVfM0zc0tVNfs/EDpokYvvvCqYFnDoiz3
# DATA ZATX+qFXYx5MbQrpFi/3fEhjn5IXYjt59XasSALXPNHi6iLf4t325kn4gLkiz32syS+yYcAEgIbpk/PP3pbS7EBU/Za2T5isB5N9
# DATA flmq3wuDdAHSaBys7QdJRlB9fy6UfDSSxPFcbpBjzaD1CY5A9ox41An5rIr3Q3Zu4/CYjAYDIAbViUqbu7ESp4kTQzyUxAQnK96H
# DATA vAAg0EgeYL5FRexH7mSJhqaGiOY5+mqIaeWO7cs5Ui9Z4Iw3jlwHOGAPDkfjz8EfSIiNbJYbP6XZ2SKdhcJ/yIzZwXQxhCNOMJeS
# DATA BKGLNIiGQ1xZ9JhPPYKfpsRYdmcd1lMkBFSE+c4E1y/KOV9Hb+3gqwVfHV59KfDqRbmtnzJlD69rZwuw27mt75E3YtDIAJJxbJpR
# DATA UbCOQrqF4/qmyX6eC76L66C1XrXrK6e2XsvpdFl662zRX8MxQRQK+4RQFmWby0itGf4sCdKIoCYvBdHrKt7rwhtEsyQhqwmDKSDK
# DATA xyARErqXFM6NZUZFwZHNDTCKUFekiZ8Jw8WEeQjUPaA3aMWQixnODzQRi2F1MuHwl4vxJFczDgw5MFQYU100z0Xz8mPnRhT1lAkN
# DATA WQ8YwsXxeCw8+0XBbtVPgjSj8Kt4b4tON6OkdfR8OS6/WRL3wwHUuIWKLk4+W4QSy3kSfe57kRF1Nmq8c/KgWhNwEs1Falo8qcdc
# DATA LpyDBXfyo2BxRF7zQ3LDWi2wxAkILJHlHiXvgAEjGA4RFONQSRbyNH76nSn8/Vz0axdKLSKc9MIBSNAGYS8hjyyqyOxCmQQQO5S2
# DATA SlmL98/oGUUOOCBTQByUOQUVNEg1ugBzHOI1iQRLFfk0YYDBOOwFScV7F/gJ2SQjpcoNlBDYIMAAA0mE3liI10ZMjLeOyJA/phZr
# DATA oYRkU6hef0YNHw3B8zYJsfYX9beKkY+Y1ZqNZzpHBIejyKbIH0OUIx4OvSNyWbqIsk/SGy+oUvsBGBvZjiGvHpwESwlM6XyqNkx1
# DATA WIerj/0AJaNyTvWSCgM34kvMwn2oaA1BhZnwyQJluMacc8Iac9gP6414PcpAuDHqrErNnkZ8C2jCWR88I6oG4ZTpWQRjYip8BGUS
# DATA pn+KxvRzScehuACZ2E4/SJIlMzfeozoLOG6nEhKFeRGP0zo+xwFT8mWV9H4YcakkTqzYLxGSO4rjgRVul7fG1NHIGw6lr+Wb8HJi
# DATA 3+jLS2Z9pDHmtQuLfSNvVy32Lbg8kg6u+AujKYTjw8E1iH6/Ds17RReqto5cg8b3xwUW0mt5E4t7v4uuIWMM+TXZlpOKYs7Vvo1P
# DATA AX1sVBKxQjQLosR7gGhxsFq661QUfzGmOpa4TBwkgyPE1m15mf9Xych8w6IuUIf50jv96vRfzj4/+9Wqnsw/032/P/2tSL7wXaz8
# DATA AlWYb07/SB+/YC2Zr0qe0Zf56vQPp19AruYr/FTWT33l0dcvdFJ0G73w52e/UOIylI+zv/NYY+a30KaBCo0TlXkOZBqnWrNrJRY3
# DATA C2NIQCvPPReC6Tf0fE3iHke8bRtOTomGMXcv0wtnyl3G8VH2tCtcTAdbVWbu8S3Zm53GTG42Z0aGm1aZWW2X69OY4QKau74HInGq
# DATA 6/GweN8A3M9G0Av7fedJsLxKaRnqAylh7EQIzGmmATTGMzE0hBOX2d5UV64qYwahQUQwnk/sCdQh+IqnQHIfPfTYLrwPeXuAhG2P
# DATA sD9y3aZy0T4ER7tm+kabTcM5c5pj7wf58HRFQ2ab5W3GKSt96Gnpx2zLvlOPcS79iVy6lpO5lCd/OWKyN+fFr8GJ7+TDd3Th1+3B
# DATA xRaLxc62TT7FHnMdkjLFgmbKMoZzIss51WYYKIkZhN+YbgCRrik1aSqrtSiG0c8QtwrpieMoYbkYNJaWlaGSByku4si4URTGaqg4
# DATA 1guIyCyBtji2KykeyTYzTBPoY28sEbejJOTzAFLtequbiq2T9wcVAn8/V4/kEP6fqySxMENeZiRMnFiME4txYjHXKBZzjs/YTRL+
# DATA XGR7o/D8UjrVTwTOnT6M04dx+jBOH8bpwzh9GKcP4/RhnD6M04dx+jBOH8bpwzh9GKcP4/RhnD6M04dx+jBOH8bpwzh9GKcP4/Rh
# DATA nD6M04dx+jBOH+aZ0YdptRu9RvWS+jDD4dAfDJ8jfZjimvNO6jB2tdSrXq3ZHtXb9WO/2/g+fc/XSK/dbjcGq9XZ9L1ap0oV2j72
# DATA G63v0/f8c2SbnZ7SZeG2lLaShluKDouf45VodPNt3GgUMtILu+1igr5fv2yCg2rXb7dWEuz4V5vDeqN2tTlsiOlcXQ7tRqG2vII6
# DATA tBrlggluaGWrUa4kh3ajXEkO7Ua5khzajVKXxK+up1wwwfN7ypXk0G6UK8mh3ShXksNcozQbV9tTLpjg+T3lSnKYa5SryGGuUa4i
# DATA h03f6svdfCvX6oUU1YVE1X7R+bfCekGKq9VtBI21YmnrRMeazbolOibpJ0YSzAIpOtUV/TS/+WQJNDtdK4Fm9+IJ5IrQbT1hEXZL
# DATA 4CJ6ZoLRtJ6ZwD1LzyxotBr1MK9nNuT/2Xpm9LUbDnN6ZmFnEPQGmZ5Zu9dqNVtGz2zQ6teCTqZn1uk3Av/a9cxU1ENtaDAzIQnG
# DATA E5bkAIUVvdCL1GZ+1uGVyjWL/vmUizpm3wsJxEZBSXJS2IuyJjk7EMmLPPnU1brv+dkw05f1u+T07TQ5Pgp3Wypq7rI4baVaXHW2
# DATA YybaRvJhZ18m8iurh7W6tUis7q35+SiMNlfeYzkKBvEJL8Rgxa3qaZuz6rbLAQueFZvZ3Ib9dHoSq2q7ulkDza7TcyIaVm0VbJIn
# DATA y74TQnNCaE4IzQmhOSE0J4TmhNCcEJoTQnNCaE4IzQmhvdxCaI+UdUfUcHeUlBk+U6FLXCR1EUf3UBFyu7Bu3qGBjWxmD6YV3ake
# DATA Rq/yE4fRrVv7j3CRbzuMhnsn0ZTQFeGw5WwevwYQ/yFEMSY/4nT2H+keNLvDQmssBLLX8LuNbqvtd1u3OUv73+U/Kgu9O8CAP6TZ
# DATA e92Xgbe2fziIH8k7iq/Y6+0fPmbazL3ej6uf3r1D79o/FMo3XPg2J32rdvg4JLCuuOCsvIj+Gye4p/KxT3cr9tHZgryeGvYeS/Zg
# DATA HHfUzz+Jo+kej1ZUg9CHQ2e4pX6UBdq9vaDUo+YIbvVKhB4zJK9KO47ubESz4wgNM45sg7wj3YPajd4kZaOZI17LGF9mBDhAjn4/
# DATA w1aC6WBvHO0fSh3lf+dVaZq4q6H4bq26n78BLljl5w3cW5HT02Rsj7VknTn66ZhVHLPKKrOKOQzs2FUcu8oF2VU2kmJfA+vKh6Dj
# DATA 0gwg45j5PpizyxCvPF0ir5tQp2MoQFclEuTFQy7MObJ06qFsRFLfc2yyK4p0NUuQrmXL0dW2iNExfIHp4wPmH2iKghiduicTo9MP
# DATA rWjEtSSphwKRNmvJsU96C9H18+6sCRswIdDzbmSG3Y9OwjENoufc61fVvVOCwIV7d5euY/NGL+cWfW5V6/5KazSIP0oJPYQDQ7Vn
# DATA 6HUIZBlaHIHvRaodVpLbjbaHSWy8NF4k0PIdipwK+LcFNYLDIdOnk6gFgcSpovGhIi49dejekMXQO1fYYkb1uzb/D5WpTg0z1o3C
# DATA iMyuTWujrmqB8U5qcy8CY0jmSxzodKBzFXRm6MKhToc603Px5FPj+rvPUkOcSQ5xQ3IU5m9ApxEkm0T9JLYo8BaMUBX/XUC9a9qH
# DATA usUq951xilmPUs5Qi5QwlVw/nkzCpB9pH8jINQmx0oKNCztz/3HJZnfvS7Sqt0TMLMQuE7hRI6Ak2r/kTLGXYg3/ljrvtgpRVXgW
# DATA lsifFDhVmEP/mAEgc4UPPkM6LeR0VP5kuUEIB3Xm12JPE/OFTpD6nEee1h1moLSfWgF2CJqiL0BrSu6LtuFADc7fZAC36a5+DMUN
# DATA 6i7HfPMb2dfNz7AR4e4P8GELuhTHrBGehFBtSAInsQXe5VoYez6kQ6ujnZmkAw1KRruDI9ayuqPq0q6LghwQ74Yx/VyCwWxNyYJv
# DATA 9//z8/+rZUpRzLaqWQXFFFUlGUgyXwoYI3zHngmaPBpJshOiaV8ZuGvA80Xv3mAAajx6WrSA+uhsZP08UWT9ZGiv4EGGf+IdWRFF
# DATA KyYDm9JbKt7rwTRTBZwOZFIqP70NRRi8pF4lJ2tUgvSxk0vVa8F6LlG9jc3Vm7NFqWXgZcHwVJB5MNb1fI/1ZMhJzEpSa3pizbUW
# DATA YBPAPJqEtijbbLzg2TPNLxeC6FkBSUX0vXvRBHU1JLSWjiBWxdAbl2o+vs7ilCF6xXsL4ot4zSBK+4sUDcQpyaLkVdSy6W8Xrd/N
# DATA dat6rq5VjPg09M7xQdfpm9jbE3j1//hNHVpJA6oTLB5MoWd+Avkgsq0F1R21hUzxU69GDdpF0ELWX/ohzUEq3gc0ZNPU+54Ytpgv
# DATA FKBYJ4nPK3oIbxx6r9t34AyhhEt4Jq02eVW879PXkA2Z2v/KDPnSVbx9hMhV88fkaGmSQUkkuo4NnB1Sxy8Ln1OmBQbuQLIvGNNM
# DATA 6lBWfFIZC+RuGCniNIGSHseEUB58H9ylOBmYMm9pYBIJplqUqiQvo9+whCJ540o/ioTyFHpkx1FMPUQ9HMjI82wMHq0LDR7/bRHx
# DATA yqd23roRpILJfsnHwbDZABkDaWAk0yFUu5eOoxnVJ3cOHlsgdMbTmx7zm+qIIBhU4dWFiZWHJu8onEvTcRViITGNJyEuHC1CHjjw
# DATA dDSViQqNS/MrGT6u3/m9wX4JmkiRMW0zLEpYY34Sy4AsVYvROBUJTSFKDqOEvNsJUtF2zDS2kWH4pek6un6iej5hQWZ1xjtpaMJp
# DATA RRqtj9XkjtLGE5MYC7k8d8BIwbITMrwAsxYrNw9XZNnYhivmilTWXepgaoFXEwmL/xaoaMFX6m4j7njSKJXztJ5ehJBLNttyIRcX
# DATA clmjoOCiLC9+lGVjAOWZUlTIHRVY9ZRjW2vBG0dzHHFmJhSWxISKpfImHILJHuTzJFyxT1uC4VnmKj9PP8k6+CGrknz05e6rNJAW
# DATA +5s++p47XteRs3zWuXy5EIxlOCzKSawcSZf+249hHfK25bSvs6JYHrO4m01mz+2xRpjDeo6/cHnUSszIv3ufMbkxEYggB9OlWbX6
# DATA fnwCOeSlsp3XPL6wQHSKUNVr3ht0f0iDKcAQQEiGhF/DJCyasMFN0xOZPcyx0c7jpWPm34+UoqvWpoIYbUDYDPq44C4j4NWLH4Yr
# DATA elF5a3k7YsFMDkBSdSz6cyqkNPvLsORk61zGrMdtq1z+E8tS/m9ITp792oMi5envTr8+/WJV4bJw558zwUvcX/LOfkbXvqL/fnP6
# DATA tXf2y7Ofn36JJ3DvV7j9DyKBSbd/c/q7s/8O8UqPPnxOt/1RbnU6ls8BZPNSjvsn6gCiGetRaJ6c80hQ8WS3vJcuZMIqG/JZt1Ye
# DATA 5A4Mn8HOhCMCU5lGDTFh5Q6HOBmWFka8eX6LiuXrQgMmUhlOwjIP4aTT37SAZaFJrk+9Ejjg2BruleGxCrr8VHxCmaB54kNlkjDB
# DATA KSJiVypoybslRkHK8RpI/6hAuUIwTtRy1xa8cnnLe8ClR4JVjHZ0iYfNAQJsWiDIjFkCtN+MhsOojw352LYsO25CrQGub52GlAb9
# DATA nEi4f0XRcicb3AxL8r3raela7lQIJ3DpfP0T+Hotb3lxF/+SRGhuyL1ftXffyblf2LffmGsXs8xVQyZz+dT6zXWIXObKiCl5kC8Y
# DATA tpVKAZDsZDYXVzhLMPRAp24U9CJe+JunutXoiaMjLLA8IDNIZR5PdqyWuTHdFs9sPPA4IoPE8pco/KVg/Et2lbhENRpNQEwbKP9j
# DATA Gupxhg1rIEraUeeet72uyEoqSyrnwIIsCHEumSIFqaAOUQFY+UzLszApM6qjFlhMeJQ9tGACbkSWywTYNsIGp4HpNDCdBua1aGDu
# DATA 7GB2mslcAA/fHLS/DLK/ImDvxDGdOKYTx3TimE4c04ljOnFMJ47pxDGdOKYTx3TimE4c04ljOnFMJ47pxDGdOKYTx3TimE4c04lj
# DATA OnFMJ47pxDGdOKYTx3TimM+MOKbfqoesuXVJccxu2H2OxDFzK887KWNaUm+1ZqayWM+rirULFV6X36XG85JljU6r2l5T4ZDdbPmj
# DATA RmNSbjS8WmckUmeW8FhRjSwTHquviL5VrbwWJNVW8lptbcprr9fqNIOVvPo+5bXTuqq8dq28tjtb86rE7NbmtdHr8K/5vNZrVc8n
# DATA +72avNY7V2ID7X6nFdRW8tqoXqUNNNpXYgODdjBordpro3uVNtBsXYkNtFudXru3ktdm58ltwEqOUmu02qNWvXpca32/U5DHpQG1
# DATA 37yciB2NpVrEToZlS8Su0aJho7ODiN1g2MyL2DXCxqCaidg1261mu2lE7PqdftjrZyJ29W6z0/avXcQOe6jKsrqhvWvD0q+z1Oo6
# DATA jDmz+y+mS1cMutazpdaWBF05ZT6nslsstbUtlqrnhFmiq6syKtaspxmYKKgpV7e5og6HmBoWnOQ/df7d6MJFU7IpryPKcGIMjbw6
# DATA nbKadSp7l1OMkxUDtYi7tglMaK8YL9goNme1wBZsumoxTl/O6cs5fTmnL+f05Zy+nNOXc/pyTl/O6cs5fTmnL+f05Yy+HLM3Kik5
# DATA jnlSob8rX/nwHn29rX8VoTkGm5+88pY6/jcwJyFxWI+VzFiTrR9G4z1OnZXVhD8zrXxC/5vem+M2SVb9oATY1DcWh9HpDmjC7fEJ
# DATA njWJ3y6mwslYj6bsEYzcmeNBdAftNx+0dwfsX+AD9hdlP3xmDt5nga3tbIhM8sanWafkoQhZgGB5RN+3cSE+3XP6z9mJ1fPYd7JA
# DATA 5XVwIxZYCK6YGLHI43AOK+I9JdDDZAhUq9SHUk7MUAt9sEA0hncweEcLiIL1QtYGCyzWb/Ae0GQdftp7m67GILnX7IdCE8USDYpd
# DATA gew21gTOcqKcTV2RN6D6+Uw5zqH3xCDwNGwufDiTaYVimS6yHm5lUip0OUSvbfELZt2+H5OnG6nT6rL5VZNvvx+AbtHQ9CfhSZDg
# DATA QL0iFD0JxnI0P1AG6o1RENZJ4AB6FCRCTCGZz5+HngdMkvqDxRxFMoegixzlq3nUtWxUG6bSEqxiwwMENmF4+DIIA0OlHqTM0qCI
# DATA tQKWp+HT6tF8S/begerNBTKHUcRkzCLS0IYEAsyUGj9IlIBBPE6VHqNR0+FkkgfeCUYhzi9O22/J5AfymjWV+BKdWLdTcRjZYeQi
# DATA Ri5YlaOlcrRUl0HHG9H4tdFVfS/iPsAgIVBET5rBhmrsgcVddcOciDchDizBHRbBAXpMQtQcWCq3ywPrx8zoZC5kCreN6nkSwfWq
# DATA ANkdVIIl6gTJXhNg4kscEsLLz8mwft5k2FzIMtxcn2HJo8pyrZjl6uY8c2jMNl2Y1h6/+LZEpvbPrea8CrP+nuXZX5vn5mWzrANm
# DATA dMN762Nu5+Q4S8Bk2rpk1fXabFu5VuajM93M5XmjIPLri2g8sDwaRovnVxf5PXHD4t2DGR+94QVsPZcywsk8evEpEcUOJcUf0UMh
# DATA 9LjuecPwhEPaHDiem4gqeLDWEMkfJUxUZ/z/NDzWmleGAuyHalzXQyEE1wLIomP/LAPyivfXhBQGPO+hkdEaZgn2D7AzSFjXtEam
# DATA hLJlIOXOQiWSNzP0wJSOphmiAxfNN03ZXmAQbntXB8IdCF8JVK+gLYfDHQ7fBqufHdpY5ex0N+AYGPqCzQIPuR3yVaYXHmeuTlGU
# DATA ljIWU3Y1huAUfJ3YWwWvg8RnQtkJ96qCiOhzQxFESReRyMzIYZBNnKuXVk/OXsodGxT4PRiFnkWQdx44/eRd9JOnHEPFExJN3Xyn
# DATA hJNlCoFPW5STdVjRCv5BxfbZV1DOauOCMpIfbZaQ1PUqIpL3cpF7hLTJZCBKm4RopoJgahIeUY2Z+CzHYUUSi/4zxNxZsc+SRaZ8
# DATA I902nUc0YZYVCJ4rV7w3giRZgpQ1nubD40nAmo2MWufJUkWJmZQVeyATyRhi5vFUx8nV5MHupNnqj+4i2eqS2QMpXn5L8U39ahZF
# DATA usCbfbljBtA4NTORJ9IKzUz5gs381uZm1p1CNbMJ+mdLMrLXgkcM3dDvYogFyAlEkzUhxK5XOVJLsl64AIQpmpdeJPF0HJ+Ml0IJ
# DATA nTCzMQZX+CKz1ENtzhv4MECOzKj4RE24vWg31oi5UeaC7fjhFjHjbLzSPVakRxRFchJCi5VcznSgyMC5JbUSWNZPB1FAs8AJA9Rh
# DATA OF+SP12gjiMVvAp0T1ZyY2Yyz4su5F0zfbTULOGQ832IGSnH3DgChgXCSATXnrhvbivojbXrpcfg+zuPwWSwc7pF1HVDb8ra2+mD
# DATA 5cr4q7VtpFmBaoRomkHGKJxE6Yy5r713ecQMOEowDpIj0EqDmXGaap36kziR8VX6igyuwwASyQgLXEm/XF+qZ39Y/f7Ow6ryXYSv
# DATA QK+PogbKUQ0CrWBtuqSse2O4jDVYFByKaAufjgM5DppS6VtHR1OEemQiqhEmAitMDQ7QmcwS5qunUVeamfNxFX1vh4I9F0Prmxca
# DATA WjWtO4DJIAlO0EF4d8I4GloL1Sq4pu9Q6CEMsC2UKge094J3bDyDGQ03loY8/cW84nHIz6xlq+0B/SSYoc75SKjeT6EjZE/WrltL
# DATA eKkWvVkB7yeK0L74McVMArMfkreP+mleAvPLs89Pvzj94+lXZ7+kzz+DniVkK/9If34GHcuzz/XFdbKY35z+gf7/5enXZ3/Pcpdn
# DATA f8uimH8USUxO+nd05Zesn/k1K2d6Z784+zsIaJ79gtUxKe3TP5z9AyXxC/r7a3onpYCbfkY//J5+pnv+hV7y1emfzn7lZDKfi0Ap
# DATA tqVhuFLDorI8Tjo9kFgUu7AeTQ9K/P0Im90RRe1Dsk4JtRwHHLkKzBTBxFwDD1G4/qjivfVwNgZ8ocEUjYVcK0CTsQNv1c98Y0z+
# DATA S3oi8ucUNO0Yqh4zblpBc6VRrk9Dk43S3IWthbymriKAK4qbZNpRbG6/z189kHYtxiAJu0oBzSiVrCB6KDsbQ5z5DaAftAznTj1z
# DATA l7a7BuVMXiXl1fJogqkuUjMGoIanechH1PqwYz7W770XBulCLd9SjS0gCsXqCmg5GitN7DllnSFvHo1DFbJOOF5OAGmwGK/Kae5m
# DATA kpuRTrGvPS1Fzd3K4SQ1HS64DlygtTYvAwdeiuXUG4MCV48EdgICF8IBNwcDxC4LtWDLbT5rfeo6dDgLxedCI0zN2oUmM0XxTc1Q
# DATA nFXOMYIYY6XHaR+k4dripWfD/JcJ8Om3oTIklqPlK9MH4byPuPeucpyZx7cQA2Uuzdz/RHDCAPvywBoFhhrKrycp8smaHB7ghW/K
# DATA Wzwoqzg++nma8j4yj/dwCRbRQUXySiiuxKOUWidvlOCwVWCW0Zz0ppPedNKb1yK9uZOv2WkKdBHQfJNTgMvMAK5qAuCkN530ppPe
# DATA dNKbTnrTSW866U0nvemkN530ppPedNKbTnrTSW866U0nvemkN530ppPedNKbTnrTSW866U0nvemkN530ppPedNKbz4z0Zr3ZGLT8
# DATA y0pvtobtYec5kt4sLD7vJL5JqUfkFr2+0Ix1uS77S1E37GYV6zeEh4p/8Vt5/cLuYBh2VmsZmoB+fVTzm5+VO16z5vk1r1bt8p96
# DATA s9xpeISPy916uVlud8s1v+X53XLb92pt+lLPN0ar02l2Q3lHPs9+w8/yTO/L8tzysyyLsqhlGM16K1yVsmx3vVqzPep0xuValbLX
# DATA /qxLmW3Vyz790OqUa7VOuV1uNsu1RrdgLbWwH9YKmoe9VjAM/HWah411RWlI7vsqx21LhLFhFSVv44NOv99bo8hY63h1v/NZp1Vu
# DATA UEnqXa9KZep4Nb/6WZnaot6gEta8grRiELYbrbV5a3baWd4oYauau5ZlVPNqkbVGv9G6hFIjdz2t1Ci92FJqpLz0u7soNeauQKnR
# DATA DzvhwFJqDFqD9iBTamwP/EFgKTXWmv1O/dqVGrG3vbwN0pDDtWJcgo3NQxrJ2KKEKOWwVpgRNzrf9vAvQQ2P4UaWhPa31hKj/Mpw
# DATA cseov2/lb+1cglMEobAd86/ibp6DaGh6aAHwXChUtfvFhBUl/JWJQhbqpEl1Qv/W5d/calWjaWQj281vr1V4FLBIZZY5X7Zcai1g
# DATA rZdw3CjVeK4xaDy53gqkUny7+XZOp9A0PIstTIacDqTTgXQ6kE4H0ulAOh1IpwPpdCCdDqTTgXQ6kE4H0ulADgN07ju1sugpyqZj
# DATA iD8SmtGSj/f1efeTUMUzWe5xT8lF4gKekKRgqm9jo99ejSUZ+xPRfswlouaqVipy5fxkhEQW5MnqOL0ctfdmUdgP9WlEnJFD/LCH
# DATA 9sjrQGYnb9zpcHc6fOfT4cUjWu6guDsovp13+5k5QH4/eihdqET+abrEkn8khyxt4Rtz5NEiTUWXGcuhTjz7YPXUM46C8sirzk4P
# DATA kYqczEyDcXhB+mzDaimhR+7idHM8QWjUPuftmLN3Yc7mHSVsiviw+T6Ml7jtR/R3C2c2OcW5yB9+IB+fB75sUwcXJIl8fTNJpKpN
# DATA IYh8Hac4hzjWDaeU8UFis4xHyJ1MBefBcTofuqw05VmCwHMcDeUEczxnFYiUXRNCUEjGG4ZkR2MAIpqwxHLwmEuiFVGehDvzslXy
# DATA xo5V8pbmBCWfrCvk9WAMXgHm6uXsUmfiC+bMtSzhMK2oN0R0mZ5GTfECCc/roDlHrhl/qAsS+ovkZD4Sm15Fxeh+cMF6+dHmepEe
# DATA pSxlMWBkktnINEhoTupNaU7rYZxhYVBQt2JBAjQDmfgPEA2bVDgVhTIQEqSsI0KfZxjvj5ca3DxFG/mvO9rIB/GCOSx+sjjK6kOz
# DATA Tc80+3Q8GWLTCGQaaBCYYXqFDsFqRkrGaEBQg5xZnypuPIoXOPFW8T7ChIC5FZgpQXDd0Tj4qSHqeEL22WwovGD9fLCFe1YPqlJD
# DATA NL/2ZvqS1NAHSXwMG6Ay0+zmKDTSsbxJjowmWPTBwnFv6i2mKK4eYUAQzIKokGUag3kfVNG8uPwU+82HO/YbNmrF3GJJ1jIjwyRe
# DATA gH18AaaKsYCHhM/IIt4PVazBQI8sYFqOZChlWGYT8QZiLjReF+vjZqlsXxaGhgxmu0m4m4TvPAl3M+4XfMa9cTL9TFO28T4Ws6NF
# DATA VFl5V8vdV6lDF1tY779Ecc22uo5spbQ2h8qFYMzfivRnK/sixWD6MXYOycuW077OiTppfPcHK9sq9SR/lV3Oeoy/cGly/n2cU/aC
# DATA +ARrvTDj2IDMkybwOr6QPcRHp9ndPKO8dc8TndOOxLae2VIl5psDDmYD1Rag9p+/+UcNI/iVI1+o7ARBevNwPOapixKaEEav7wF/
# DATA pt6RoKxgzmoRA7Cw0YxltJj0dHMFXjJazkcThWYZsPLc4CiSnwX5MRkZps0gNbM4vzze8wiSLkWNXKLaSsKMcM6wAeoVaJEZyqQr
# DATA ToJkhVM336AsamSAIytWvYS0WlYyDrU51LYzaluxN7d24tZOLoHYNoLD6yTfZYGmoeLRZzJ31DUvxOc4eJ8+Ifw2IIBzfp691rKy
# DATA dCJYkbHlIHctt6YhS/10+W0af/nsN1/x9vqT84Tu9aNmODMXzAqDHBApSsbX8kL3tmR8tVLbvP6iNhTYmZVLu+TWPGyym10x+e1e
# DATA ZXbVxgv6/T3N/zuP5zmT2Pv2edk2iZhsZ1fOqeaqle/61mwr+GoWzGRXKq9yicmHvMXDdIXUkoiChd19Vc4Eqzyr7cl2UC27JONP
# DATA JFJVM/LdCsTeliSeUPxJsBVLaWVDgM1K/cPU7C9B5zPg9j0JphqmZpYcPhlF4zAbJyKw1c6xVydhyluz0kG9OczIm5keWK1wAuLK
# DATA xhXZ+kZQt2ACeqeVN1BSfWY00NzBGFKtsYdKtZjQ/dgenKXDfNL9YAru4BkVIMI5xSCZ8UIvR44hRY5w5ckoFACfDVwoGYimeVzj
# DATA hS0CHRVPidmhhIZoOl3MaOhR/MF5cunbXO8vC3q2RLh4js5zCFuH6zeswfXl2c9F7wrKWd+c/ouS5oI4F7S4vlhV4Ppnuu0rCHSJ
# DATA tNbpv1rp0CcW2PoD3aNFtv509qvTfzMqXadf0I1f8bt+d/bfWaELJx2809+efnn6r2Q0wdgJbj0X+J/BvbV1A1KBSQx51wnGCbY3
# DATA g2NYqTUFPTkNSczeRyPjVFi/T5g3XJYuNO12SemGHqGzj4IeximZrQsbNtsMyM57IWYI28S2Pqa7TIac1FYO+mcjw02rbRVa5fq0
# DATA tkTt2+g/8ZZs663WnT9Jqbn1jXkDu0qJrUCErbS4gloglMI4ea1zmuvKpbU+CAh04mfKdbNaqlar7DWoAmiIqngfkAMxqIcVLHjS
# DATA NQpmWAvWO//nQe8QmRQ56tSIUKC5wofkCHC2oKihda65bYYp+c7ztMSzzi2A081y7v2q3bvWzLq4V385gnk36NGv2qHv5M93duc3
# DATA 4s3FGnNFt2N0z1Ifug6NrFzBWeInVZrtdjFp0h2katFsgEWzHpB5gJ3EJSpoBEkf6jQRFWEcQUtqOtCvHQbRGPHKfgCtItYWyhcL
# DATA 3jYwFT0hB6cXmKNpOkORECKlHrKrWlaWMnMGpPI+yj+rNPFW9BHZHMIrdJHPlPNpc45vTLHCx3PYBStEzQIJwMYDlswSWJCas+JU
# DATA ovtLAm8PESmLBoE6yR4KMAxT7EOM0hHWMQNENfqiu4JyRUNsQOyPwkng8c53VuGasS9yUlpOSstJaV2jlNa5Pminqc6O8PnmZgGX
# DATA mQRcwRzASWc56SwnneWks5x0lpPOctJZTjrLSWc56SwnneWks5x0lpPOctJZTjrLSWc56SwnneWks5x0lpPOctJZTjrLSWc56Swn
# DATA neWks54Z6Sy/0ag2Ly2d1Ri2h+3nSDort+q8k3AWVyznpcsVJ9JM1VqOjqJV6+QrvN7tbq7xar3bWBVy6vosSaWSssSl2tVOt9tb
# DATA Jy5Vl0T6UcIUVOplLUtbqs755ANznbya1KBbb7fWPd9s7vR8t9dt9dY932ns8nwn7LWDWrESJn6j7vl+q0yG3eyyefuTeq1Zrvk1
# DATA j6+V5Vq5VquXa412ud32ap2anTRvGC3Ic3UGnUF3XQ2yXFjB8ttdr1GvkcHj1V511K0WkjN1t5Jc9xISWNyFtASW9EZLAqveavXa
# DATA /mUksKphNwwsCSyfEmpnElj+oDpoZBJYfqdVa3WvXwKLZkJl+n2nSbvvk6/Mx61ynkY8nk7R4wNyRvdJYzgFPnWBdQKJDq2sS8Rb
# DATA jB8VQiaWD1i5OyjAfgPFOwqKZw9or12cB66b8+koYYejhLI6iDjhmsW2Vr4Q+YUAmSN69sRHAbnsCeMG16zYFWW41kZ8tKHmIwyb
# DATA RLtM8FhlB3Fja/rF38+pp/yLWigOxxVzW082P2/89Dmv2TCF2yzrZQx8Jzmubca7eVpfMOZ1NrkYnzu55Cw4nS+n8+V0vpzOl9P5
# DATA cjpfTufL6Xw5nS+n8+V0vpzO10um8wVbUCfkw8Ghrfo1x5IpVwRKd0dsPV4k/RAGwlZ1GA0ZZKqOebdZBeCZjyBW8FaSxMjjmwp5
# DATA oXsR5KExOjmSMdm89k4BTFtzAoawJUwuSqL+hW2N3A77ojlmEqHvNFR88grjGoHn3tvZ0X/C0ct0zViwf/iYMfqjLDfYajmMplQd
# DATA StWMaUQV78OxlfwbGHyouyKkWsI5xkkgZ6i41fHWHvYo0/ySX2TlTxHq0lCDk1Dvxwafeic4s6jQJ/3GGSSz5trHqZ2y/pF+eW0b
# DATA 7uA2pPbJynUnK9n+o1xmhIzK5EGTNKo34TQg8iGo//CxAfOfvGISryBv9FZz4RaNVVBho2vU27NjkLflRl0bfPaoWF5VXGNsW/sL
# DATA l3Nd4+2WDE3m8HpKiPGy1NmeYOj+PBnTlO9v/ka+YjMgfd3/znfkOz1KdfrJK2+xxMMr+482IG8FumkoTOf3GbHvSaM6invHpnAp
# DATA NgXHovBisyhclN3+qbIrmACslEjI+iwm93kAc7v7vqbh5pLyQdYFqC2jzQV5U5/dz5gHJJd4aNuD97nf8jYvLAptfCpXHQIWrL6X
# DATA PXUbOdU8hHw0diPBvVFiUlQI1Ku3k9s/c2QTz8Hhav7vFSsn5Ekxrlo3ocg1slY14aIsWR8nkYJu0ZS1Ggm7AcwYlizDA8LMZSkQ
# DATA 8AmIzCYL4XBYcpy6ZAj0xRiV8bChwEumwmhvcXqA4yBgRB8P5yyulIQcRmcFLiW4xUDf44VB5hufhg85xquYNc7VMXoxzsmbFBy4
# DATA c+BuJ3BXYMpxnFmOM+sCqG4jdLwuLq13hLCJDFvN5VUQgc08U/a5acbGmyC5V5EFXbm66K/qnRiacVzfBtZ0iZThMgfLcgTrVJHj
# DATA MUe0WQABa8Xs3b6DENMhxjT5dKAuKEQt30ryh8Pi6rYf10p+qf4pOUWdow2U8iqoRu96hz+xyeYliM0tZmzNHlpRAPZZsuEk9ngr
# DATA yRbh4YYAb+geFu5cEQreSCZvYliZ6Ty/PPKY8gi9lMJI6yjOFobgbCa9pqQozP5rcBzclyFWsZlBYUWHQdFNVD0w39vJNM+FJqxZ
# DATA AURa7JCc4scihwnSM5FIGi9VINR0dzBcCQEXPX2C013sOplzygr/VTzTXPCIhJEX/flCqTCNowku8kYjEFaBJI7VLsDdleqsFAwh
# DATA m4rYMDmbWkhr5UOnmFvqFX4TOlRzPmM559POvxgINXMzDqI6iLoTRLWxiAOoDqBuBZ5Pm+z1/VwnmcLRzaNJJsp0X5ZJmQC1ZKkA
# DATA Sum8tzQNIggWcXyHq4t+R1cZxOyrwcvJbKHBEeULW86mS8MHuSODK2fX5EaUoMgKQOgogIA6K/X7kPktMXisidapE8drkKrsUYCB
# DATA 8SelDqSQjP4xA1fmClNPQHI+5HRU7mTPjRmWNmsVmY0PLPojn/O40rrDDIn2UyuQETsH4B0xMMp90TaEiR6pY8mb77J4bEXG0Xzd
# DATA knKYRkdc9jf50xbsmtcGl50ENmBRauabYGOujbG7WjrrJQTYdW1cUID90ePNCuxSsaLAjklcqDXSVdB+qZXYP8KWUSp5skhluxdb
# DATA 4JS5UxWRLuZAUObUK9ARNmEE2EDh9RYEdBVjatSveG9GTLC6YKJdbxKlPHuUvS7YrsQqorwJRK5xb+WVYVFigAQRvS5R+mxPLG1f
# DATA sKALVvB//v0fNtdwzhqlopnSNQmF+Bdx1agfzY3kPf+SqS8x9y2BauFSjWf61P2crC1hHl8cXp1Hgs/vDflQOM0NJr3oaAHdRxX6
# DATA LenhTqSiRP0xILDPFL7RgH+TCftV1OglbXWS7mar7wcTMQVQWWdVJ9aCKQ4YbGWfr7Dagqd6HM4hiSW7m8zTHst4YPRioY8lpGVF
# DATA rWsKZkB0CEJ/lB0aPakp1AYF00Gevvn9twsZn2idce6pFJ8twkWo6+9dzOAwaaMJdMbEfBJEHMzhC+q4eQgB6DelQ/KahBhOmhkq
# DATA J4yqH+JoAdcnVeAUISROaC5PQaY3hIoiuUo02pWYnhnaL1iR72yxPeUkpA6LK5TePAmOyW+eUBl0ZX6ojhKMFEF2IGaZEIYJB6kC
# DATA BTTKTecsHIe0gEtkfkIdeWpGBjWqTmjUSHkuGYHi0VpWzcTl5pGicw9p/qtZuIH9nmq9frRrvX7ECnzWchXON2a9Wy2HJeER9oPL
# DATA AREqSKpcBrxNxl5vKM9TjlVkyDAcDrmG7XEg6KVMXk0zNA7vyD3KnDGaCuqLMNj+RHazFio0DxJkz6INEswVqR7CtXp3oZ7YcbBF
# DATA 7fqjgag/isGfFSBeSi2pG+KlWHizZfSoJUJbQe+fTr85+9vTL0//7fRPZ7+G7t3ZzyCJR//95vS3Z78SabzfnX5x9vnpV/h7+qfT
# DATA r85+vaqoZ6fDWnk/YzU+PPvN2S/x1OnXdJH19kR6j/7+0aNbvjz7e3ruz2c/h5wectBLwpOykd77+uwX9PfX+JkV9/7opPWeh2iN
# DATA WJqtNy9TzgcReulUtgVDseGHJjYjzPeAY4QYBmD6YaQg6xv4/YHeTpKE/WimMFe6wHjEvX0SM1n/ViW9NyRfVgdyYnp2lAa1c9M6
# DATA eqttcn1SemI62Urih2JKQnlSvBkjkbXmGJ5ci1o276ieqUMXVBUyYcTbJuF04fT0dmizK5fUE1jPYzkPPYgyS9ysRwBCj26C53kY
# DATA +ygblshc4xMl6qMVzplnTaR/+dABGi2aTHBGB2JC1NhGjPhC9rdFBrjYqZ6WxN75hXAae87PP6Gf15J6l3LvL8kCzI249mvw7Ds5
# DATA 9ov49Ztx62KSxRqwpPWeZte5DiW9YlH1ooiEVAOmmyx4xNR2icj/ik8siSiWLM7KGqswWRyH83jGz4QpH2iPCS7NR/Eg3UUm70PU
# DATA oSxjFXNE1YsIAW/cpeJPImwwiQmVYc+WOPrMXOidQbpIIAwWMMEoVTLH80s6bJ+E6D9coiW3jPDgiBIgAiusVKeNIQ3GIvfVR7Ba
# DATA 65k5NTynhufU8K5RDW8X77HTXGVXsHujuP0ysP0qULtTxXOqeE4Vz6niOVU8p4rnVPGcKp5TxXOqeE4Vz6niOVU8p4rnVPGcKp5T
# DATA xXOqeE4Vz6niOVU8p4rnVPGcKp5TxXOqeE4Vz6niPTOqeM2W36u3L6uKNxx2w8FzpIpXXHneSRgvp/pW71qqcfVq3ai+1drtvG7c
# DATA sN/pqrqhDEbkWU0S9SyJRqOatY0vantyeMrv5tJrN/x+vb/SUH6z5vm+P/Lb1eNao/FZueV1a+Vavel1ffpTLXfwpdz117TcqjRf
# DATA 06fUmtVRo/VZu+21a+UG2UGtcY7qnElsRSbOb6+tgI6l3EeZt4yz3swqoJ5777cafb9Vr65kud6qerVm7bMylbVB1lJu1ybNBuX9
# DATA s7Lf1VcuXYCafwmhO+4VWuhOOpgldNdu1OuNxg5Cd4NhKy90Fwy6/UYmdNduNbutphG6G7T71Z4ldNeu1WuN9g0I3aFLlbfjDY/d
# DATA i3VrUR/ueyGNAlFQkoQLi3krUnF1XjDLlsvySSvcshKk0jW0EogsxPvttNZF4C/kVD2OvVUZOKln1BLY2qKbsOpqJg0sz0vIqbRF
# DATA um79VoGiot2qzNramjGOT69+Vbepwe1gBdcFRZy0m5N2c9JuTtrNSbs5aTcn7eak3Zy0m5N2c9JuTtrtJZN2s8XcpNh8YOuOCKkN
# DATA cMrtlf3vyjdecmRZLiV5Fs+DsdyPHnXrvWA+qvBMco8v7t+iGsBxVHqPCqLNwDGzmPHte7l33JZv9GPKo8g8fhvb8fZqdiofy2Ey
# DATA K5HiOwvJ8LMrR860gphMAc2RDneI2h2iXneIunDMxx2ndsepL3qcegvx7XUds5ZewDgYfO2yymqOWT9FIo+bUF0YqOPZyjLw1ds7
# DATA 2leUtrrbTTmAkRHAq6eysUl9zzQL8loMk4gJ6JpKtoFj/7LohC0WvBZVqW0mvhV/Cipm49bQDDhULfV/Tnb18ya/5oLJcK21LsMd
# DATA K8P+7vllpwqVNs4HZ5OunJNJ9VDG26u+53QgVnJYs3LYsTOYz95GvYc3VI8KDWnQ8yv38AajPHZjLOCFyYk+kPzOECybGEP4GH7K
# DATA jg59LyVYMitxTJN66RhR//HSA5MmjCyCXp6AIonWizqXWB2fG6duqFIcUBKUIGDOSCfYjwF6VEr6ODjrT7Alh+kc6+48pWIKpgkj
# DATA YosEAKfBmYGRl1EHOEnmydrNoU0GAMiG0S+NJ6EeiN6l2csxZkgjFsDg/t3H7mBVIGQ7G2vOF2h4cQ4WO5FYh2S3I1mHW19w3HpR
# DATA UdinTg/EC+bWQvAq6BvnKAFZ9Sdl0m2lf9DjY6SAIls1VJ86q9BzwsBxHbKpKwxIV62cuoZNar146m5MiAX7Q1XbagpMIv16grIq
# DATA t86s7RmDNO/p0ROhRSriVFo/lbFYiHnWYJmjdAk8bJRYTBQ+g4HRhzRUQAmJiSXlAYqSTn6bbzCgpEjBzXn+kMleJcshVbHO8Ttm
# DATA ohbxHJCyKnxG8ygpMTM750azsucQmma8t+UDGJAiKUIBOIKxJdsfYGFue67vQ3RF5Zq3KYUDnfG3NMXVgGa3yA0VgWuv9P+z965N
# DATA bhxnvqdf61OU7XCw2wJAFIDCRVRTh6KuM7rwkLS1Zy2togAUGiUCKAgFdLMtK0K2zpyZiXGsI3YnYiNOnN2Jjd2IfbMvNLZ1LMuW
# DATA 5sV+ge6vMJ9kn//zZGZl4dZA39gkUzZJoFCVlfd88snM/4+nfAXvCJtlRdUJPcY02Y+gYlXyLKM6YWXRocegAkV9WRVd/cLFGD9H
# DATA AjZ2n+QsTWdpLrM0c+OU85g6j+lpBuqTF6aUGKRKWXGSJENWqeMGkclTDgbSVJaKJJZUPS+Is6IggxF059CMsD7NVDD2rHiyeqfa
# DATA FS8jbkcBe4OtBKXuKG1SLTdymOj5xozdhAs4HGADgwhkOyjYJlAwsbhs02rVncbPzXQX/WX1/Vqlk3NVfV59t5bxzJsf1x8jluXf
# DATA lhwX/yW/vhrlogtDUC7vjyLqTMbsWiziyKK2DLG+4Qfevr2SUamV6YJyI34QKQIZTUGwVW5wVCC7HXt/21Qvevg6xXiJkLGHJMWa
# DATA h5zqSLmHgLF1GKZ90VLVFjpdGgzSi+DgXEn+PTxMOP+6NE6N87lXLedzr9a0cu8BL9Qg2dzXqkyCYimAzlOWoxRpTLlL/MKDCPgi
# DATA bNb11CFcESq9gNzKtcHtMyxYnWFWg5Y8e5P6VIrdGxOeyo5lApPlW2Wu1lUbgZVvU5hSvEzGhlM8mk0x5EC0dJCfWPGIwbAeqnk0
# DATA u1IUPDMJO8COxsE1yLv6Fnl3F1VgIrIS2fpgLvvmql21Up7LvgJPpdlE3ZeiSGmeKkqpIPZJa8R+9O4kPMRWXr00wHqz2dLAefLM
# DATA 7sO3zLJ3V+dXNhoohF/yKNTWtc6kN5hTIdwIoPuEXnhANocx08nCfUQNb6DQTl1WHR4mXSb5eX2sA3v3RSiYmVa4YpZPzKpMSgM9
# DATA 5Tpr8qJFX0S22YPZ1jWtsjrjsoFRMs44BvIGms7DB7iqvC4jz29SDevqvAq9ap33DFFFxbZAdiHQdEk5YsR2Y4w817XE25/Fiu/F
# DATA 3FjlvWGzkbecX1eE17PikMgwXr14ColZm+P1fx9/c/Kb4++OvwZj6xvv+I/Hvz/+5vi/H3/N6K2vF4Fd/zv99K/H34OxdfIPuMUT
# DATA JNfxvx3/hX769uTXJ/9UQDgUJoX1Hf32Z+/k7/FTke74hn7/Db/pm+Pv6M1fn3zBeDAguxQB7Df09c8UIP3kmF1Pg0slg/qhyxza
# DATA PCDpQ9IYPlBqkhoXOJl1pqx+Lx0KZVg0FfjiAaZ/8VBckNJu4ULt4fQ5OABQKOGnwGHkjai83bOjNPKTcLAW4/U6Vsa74ZGJqeN4
# DATA 2b4W1UFcNchrSalcHslL1cJsyeiBqpaDmOI5OZq/X2qjvvntXCW9SJgXXIYqJqKFLzvzIx0vB/TarOgunOn1IMpABxkLYgJIqu6y
# DATA DJWDS85L0dtgL5DICDNUwZwihufnCF9L3ltxV8+OqXeT6bU4p1RKF8hep1fG1fbMYit7Umiv01Ph0F7OHLh4c0DTvs5mBTwXqy1X
# DATA ZQFchgGw0fi/5fB/NaO/VMyFXLCgX9esUV0GB2wh+YCaYm0oZc77+pQVuAZC9YqTMJ/Ot6dqawRvgWCRkDicmDfpoDjlsuCE4lSu
# DATA g43IYA/Z1wt/EDbgpHC9RZNwUFCWHA1ocXeG4ou6XIww1iZUQ3gNuZthnjjC2hQwO0ZgHlCg4vKAc4raOFwz8ahIWcwgdo+si2k8
# DATA irSjipfPEDqWoWG2FMRmoReLHWJAUI4S5ihhjhJ2eZSwDYecjeZAm5rOVzsNOMss4CImAY4U5khhjhTmSGGOFOZIYY4U5khhjhTm
# DATA SGGOFOZIYY4U5khhjhTmSGGOFOZIYY4U5khhjhTmSGGOFOZIYY4U5khhjhTmSGHXhhRWa1e7/POZSGGNXtBrP0WksIWl541QYXa+
# DATA +IFX9Zv9oN6ao03VqXdsRstoU9Wm5BCXkZRBjRUphZTl+zmlnvmyq/h24dVz+W/emQs9aPmXGHqrngVea+UCl1RlgfvVug0BywXe
# DATA 6jXb7d584PWgdeGh50BvNWGxCaTMr2egt6CZCyAKwrBZXWgW9Ljn+82DWjCoND2/cQqBbHWdaJwBQMaNTQPIpN3mAGRB2KpvACDL
# DATA XQGALOh2euUMQFbvBFGzbABknV6n0o0sAFlQ67Ralw4g0w10LXyq5AeaQpa734yOeoEg2IQ2lg9C88ayflzn1IIj03q0jUWZJc9s
# DATA uixQqisLpGI7HiqlJWvCPhtEuTfnPApiGeA5nr8Yb5IfkJ0Ak2qJR7JiPJKSKfPLLEsW+oKFF1Ru6bkW9d5+ZpfMRb/J9twyLlqr
# DATA 1crT0LDKvJpSliu3wlxZrLF28jfO+R6M+9BhyByGzGHIHIbMYcgchsxhyByGzGHIHIbMYcgchuw5w5ChLlAo3UFUiHiZqLtXLrDT
# DATA nT+NyeyO0r1ffFSAQ/Ug2mMLtoCO9h5+2kOVvGUqNJ8ug3U02dn9LO7tyEO7n+mgqYXCBAlHnag0Igt1t6hedcsO/harOuuDGzsS
# DATA vd1b6Ao+vPEwO8bWFZzY59YcB/sI9fulFHHsY817kX56ipLKSh40MZ7sqN4K+sSSfkrAqPvi3ljt3k9/CsPuFqUPgb9Mv+1+xk/v
# DATA jW/xmQyKE/34Q75G8ViamlyCTdbfMhl+S2odJvTc6LMaRnn+htJ3prxXSDh98scoP3sPcUgqf/5yQtFnggflR5xI9oktf+vz1a9j
# DATA 0lsnigc7O5TUItK8e5NNW0DeVJZQTCjJpl5QQ+LUl9iNu/tZVmGsyxJ3+z7KOJuLl9UgFUvkquSQGgt2P8syDEWH4owpG+OXFTmP
# DATA Jd2QzvjFF/XNpfGMTJPPVMxfkjtxyo7uK3BEaGL9AU7d/fsX/6zONAKbF7/o71IXQ5FYCL7o764JG8cj7bDv47gkL38shv55Vhc+
# DATA V3WEJ5O6TS5WZfXArVztvyX1bA8zWF31rBsKlaCcb1GT2UikhIXQx9WBWxldeGWdgZu1efXUBGdIT3uKy9fuLqyan+XAXD+zrknc
# DATA h8pq1h5UohAVnSQzB1wSLT6DEg9oPmT6VF0DzWMyVuzmIk3BHsYjmi4uCxQrafRQNJdJjhnjdCbOqDPh9CWefX2JbUky10F3gldW
# DATA cv769TiZd3EIHkQOiK/qg9PhPl41TYbJhGZma5ky11G04uk5wn0ZpJlFjY2LRs0sEzE5I2vGyy0RSZXmFbbbfllLAwtm08iJ0cvU
# DATA LRDwlHqSiXzYQu+PyCoriOtJtOwReWN5y2peMsYsEnA9YT30Z5MpS33F6r1jGvlHop+QKKkPI2K/RujjNOXRZ+iIfq7hOBPKmVAb
# DATA mlBz/asT7XKiXdbwu9L4ug5iXq/OYjC18rJVRsrrTdGFspsSRp5xlKChHfaT3AglCAE9gJW8OxCxQdGxpk4oc2EFH4seUXMMB3EP
# DATA ijcQ3YbzQSSkRlHU1ZixbfkpJqIK+KDktCGtXliipOXgKZvAU4aJFB3r3avP64AoE3ajiQS+fF59N3b7CDf7Ln9afac2dxRfiD8/
# DATA DegUO/e2VMlvwnBcrZOflUWOZcFePS2Oz7OibGTD+DVJZvv9rDF8wrB3lvDQuKTZiIxH1qLKNkyjPR8kMWtbddg89PQJeliNMxab
# DATA G7N8L4xNisN+NL0IysA58i/YLv9ei9JHHjvbLbQAtHEV3MmklyXjxBWeMs/QNh0Ow8EjyistH8jh4bbZAJhuRjV60YjLgMXbcArC
# DATA 684mWlyXBqmLYVpkzXBbOENlfb5lrVry7VUa42XfHzN1ZrGpfcq2ojoXRSuFDLF6NALLQvKSpelkMSFV9K4onZa8v2UgRtTpj+JP
# DATA Z5FRUKRKShM6sBKmfUw7+iHXROTrVFXcC8jNrJvaNi9PqYO615Oc/IDqDqsgaqlmgyE1mURp5CrEFqpCjRokPFm4nUeQgpwzZVXu
# DATA hSy7qJB/g0hNMjnblYacEfXu5YfhJ9WC69u14FfDAdsRaqoQ2SwaGAecIelsjAkYJTCctI/U3KAjOouy07nk8UoNcpflyCeK7Ua5
# DATA 1osiiChiqkUWRZSOo07MRFhRv5wcsZ6hmYSPosOLyEF77Nu2ApbXZ2E2lCrYCirXxFzUFFyadg25a0Nnr0g9ZhrWCUHloYw6JAMb
# DATA pjp2UHh9sghRv5BlrALKwodUqaEDeYCtYmqPzbWFqjxDro0sCOfXcH6NDf0a+Zrm3BrOrXHGNaGVLpBL0yhXVTZHf4UpTtXceDee
# DATA OCtjnXeDmYwrOfa80ZuXObD7W51c1NfMpJd3Ndgjp7miZ72cS9n5SOwMoW9JryemQdgVuyDnkOBdLfQz20im19lR21N2lV9Et/AR
# DATA b+jHKyRS6mnTM+rvZp5fleObGAYmZNyT8cJn7nBxGD6WO8pyTi4a89G81b4T3iTDKbHKdOOoqqdNVPV3E9XKqVH1mxtHVbb9ILL8
# DATA 6bS46duz2JkrJn61ZdHzrehV1sROrQoaf5acC+DpH3h7N3mf4pBMbLmRzY/J8PbLIq2QZSGOhdh1MLuUq3NjGtynchz3pgSRVWTj
# DATA m7Hah7m0woEjJhFNBruWqZ1T+P9PZJt29ASVJuY9jJIGpCNThsOQhnfAdsb0KBlomIEpKlA2i9VASkUnVJMtoaSavb8W0hJDcjIo
# DATA MsySd2zRW7rgYSZCE4UXpeB141/+MsaQwu6V0SyFIH96RLZvMkwzL6ods340GJ+ycDxXqtnise1XzZaBJf9lzxY9fg8fshI/U2Cy
# DATA lUsaZTS1qo/YsFxiz4dVbrEOZxOyicmks2mH/43hhV+DNphnEJ78Fn8v0g7/6/FXzCP8y/H3x3/wTv7zyZfH3x1/e/Jf6Mnv6ZPi
# DATA FjLjEMRCCZxD9hiI+BUwiidf0A2/P/lHeuhb3Pb98R8pHP3kH46/By7xG8YgUpCOefg0zDBM9comFlzhQTxBjtIzBeWv5A5HIzFY
# DATA OMnQnSXCZBHdo1IUGgEMK0PwoJ5UGz3jOOrQbHwd3PC+3sZAAwCj1Rza0JpM6AK7arjhQqlcHtpQ1RF9GzgbmrjDvyzcj+0rVof7
# DATA IOmpPS0XjjbkCOTAhnHKld1hDTcrtgvHGr7+eDxALxNqZ8gw6c4GIcjryZQ1e0reB+j7ue/K9nnx4hc2xtOzZv8TxWE25J4ylW1Q
# DATA cKEk01CvZYUjQccsAA1Pr4KrrZb5lvWkcIanp8HhDN1If46RXnMLzzLAPx+ewisb3C9+bN9oaN9yZL+agV2q5VweWMzCJ9VyLgNO
# DATA OJdKrACABKQ4f3HHSqw+5zifoFBcmgoqB9qa3kSdonh487VsK9YS3bCSRuwVnc+3DYmExsuaxS6dJh1eceTxWKPimB/HtaRLc+1R
# DATA aqIfzSaJFw4Z/8ZDfkRmQ9yJsTSeswlyFkD0GAeLEXg3gjdK7ahWa4VkPVBxvhuFKSLEtl1nCleMGIns1RFKnaytq6Juz46kfjla
# DATA oaMVOlrhZdEKNxxqNprabGoZX6WNfxYT/yIsfMcqdKxCxyp0rELHKnSsQscqdKxCxyp0rELHKnSsQscqdKxCxyp0rELHKnSsQscq
# DATA dKxCxyp0rELHKnSsQscqdKxCxyp0rMJrwyoM/Fot6JyRVRh1e37UeIpYhXMLz1uTCgPfq/rlg2Kr9anfKFYbXiOgv/vVoPJpreVV
# DATA vHrFqzYOWq1cLnX8drXTm8fYUVj1pRi72gLZUE76CcCvlQf4BVV/juBXa2ZlLcfWMoJf1IzCziI40eIDNoNc8JVqKx98q7oydJPM
# DATA XOi1crAm9OBModsl0vS9Wq1xUGsNqWst1loHtdbGOe0vwggbvhf4jX49COZC6QSddruzFEW5PXZQ2o3GDkoTtLCD9W7QbHRPxQ6G
# DATA vXavnsMOdunvbsXCDnbrQSMw2MF2p1Nr1yzsYCWoNauXjh0029Qg/L+/0Xx9DbdP7FtvwS7S5vjc28xAqaZeb0bU3cRhQeK3FGAY
# DATA qJW4ygKtDwuLCy+Yc7vbRqMukPy8m8w9z4cd4NXljx0mW6cb51CgTSdkihi5+aBuh/OGioUNzEfW3lygR3S17FVe5u2VxZR80irw
# DATA ffJf6o89415PHJzL1sJ8nqwxW9Ymme0JBxx0wEEHHHTAQQccdMBBBxx0wEEHHHTAQQccdMDB5ww4aPPdJNnixRBSGh8VR/R3f9os
# DATA v1gpF2hmqX465CLclSmbxny9Lodk+KAbGtmL/Cu4dJ0hAo68/+9/81plfOtG0bj0If03Am2Nwr29V37lwxsfsJY6n6PjhRoEQj9K
# DATA ECWe8lCEJSxz+AZx8dpHuJfpeGE7RYi75il84ne9bR9lk9R5UTqFHzl6yfv33/y/iMxC2neqlfKLcpXFPdE1IEiNMnMIMXe2+7Sz
# DATA 3e5M97N+pntbUth1OOs952Jbjwl7B03DPFHy3kW1t7VdlsLBnujp8KfnaORlUMDmD7NfNANsURLgrASwvL9Wn9V/h6ldUhHkNb3I
# DATA 6Nq8Btdj6HUT+iE95DPa9+CERNViKaB+GE9K3oN4yu4nLfguFVCEy2djOZ6sCjd3fD/MpIzGEG1MenwWORPNmVO4WSjnRxFM5dDI
# DATA 7cAmunqlmyd0CtZqQc4YcsbQvDG00KM60RsnenOaGXU9xHDuSX1lokU3MfiLT5K2UcS5b7QbqBnG+yNF/lIaagofOaFhoQNxix5u
# DATA FiWJNAR+Fe5RjcfhDfks3yE6NHBDDmztliWaKRuDvx5CdQb+sUzJxubBsO9CVDsc7msz3BclBfokKulTbjWrYV/sdhRZaP64+l7e
# DATA nss9y0P+9DTAu6y82JK78mANP0nnqhBX7qJVUOmKbSXAlYeHiYg1JTMIxoSQYxHIyhAtRUskooaH7IUSWSYxD2lcO4AX+ZeQZ5kM
# DATA 8+pFolJEtl+SjXchBGGodoSiUd9jQ1mfOZVGo2YHy4WdFwWgzcKb2CRZAk2OaSkHjA1YUOaMoQcsQejz8a/OXHL3Ny65+3LAXKx0
# DATA XXTvwBZBRxgyG4CKY1+pf6dM+orGrI6jWEJ5dBiKjyV9RO2bikAmqXc0nxEeQ7UvinvTQTRVYIGJiks6TqbnL7Jcyq6uzLLeZMsy
# DATA e38drUz1S1Jm70OACPnYTihCNiCKpYn0OooWNNsXRhblLnXiuJj0yBoxPK1edCiaU3pwm4okPO6UxR0u6UOmvzFzxTQ6Lv32LD06
# DATA f2nl0/QUFNd7GxfXeyHA7byYQX19xqNK+6KlbxoD9Xr78Ic/io7E2m+HUNDy+slQGhYmByMOjTXqRh4V1AS0MKBywKtiB3wvfiz4
# DATA OIYmZIU5L/x2/kLLp+zKCi0bhbcss4ery0yP56pXFOVAXMvKS/wR2IePYYCaUCqswIE4YlgeuaPGCfbGeXe4fHuM76JOCCJkGPfE
# DATA 8sSxKW8848NzLJ4wAtrlAvq9LO7Xv0Qqm5bIe5FSrsPwMVU/KcKlnA+K9AAjzUmsDRHqSzw+3oUWcCSChAIGVK2G+zeeWSMAmN08
# DATA lMWpNlJQuqJ/dwFtZjEhZyqmqyXMnQtj8jz42awgnKPNOdrmHW12lXI+NudjO+Ni40qf3CUJTsuUXGZ6GAFRuWFjGhfbE4QaXBJ5
# DATA LufJ0ntPYO/zJmssPzV53wzPhNXvp4DOslBMd2Vdyqhxp6HO6hty2A61t8yAu3heoHbt7XSGpwLuJIAMcKe+W4C7pdg4Xy5rcFx5
# DATA Y8id7OaBuxAfhDEmFGSoFHNezTkQ1QOZ91CHsOCza5QZ+4Vt7d4hFjJ5f1GjvNrL5/v8yMPoMXqirvUU/bLmsRo/9hbdfWQ/Uyuv
# DATA cROuRNRp0xS7aclSmz69kDrbdXfYp1C8T8jyHEVHJVvyWek6SycAh9Bh4vnc0sKJgsXpDWtjmiYp0x2rztRZUJwwveKBm4I27nhx
# DATA aHDfIh575e7X6tr8YrXtzGPAJRVYtVLmeme1cOqjZhp+qfbkdvI1FXrTSoadQtEq7AWy8B9L1zeiOA5kqsiq2ePZBKB3WdhOUtZP
# DATA tQSyN4DIPSPGc4aQo14k6kzC3tRCyL2rrxVP/u74+5Nfn/wGELnjPyyi4/5lKf6NvnxNT3158sXJr3HZo3++pou/57+/AjiOrnx7
# DATA /NXJ3xsk3DfHXyuFdCh8jaGdSkO2w8Rde1OfLfPQM3XG+5vwIPRe78ZyFktE79W+Ep799iZxNOpSB8LfDpPJoGusf3i+Z2PxncKV
# DATA IK6zwRHTdRO4tIUiyk6DbIFC9Tx4KnpMDa27FiH3KgQ0WGvC47+FJ+E4ctmMwHQKV82RW140lweT61N0mFyQwam5vurrp8Hk7oYi
# DATA CX4ZQDnefEW2I/1LY4K4rjCao8E4oNxmRXfhQDnJs5DNnBE6N5lXmemUNmzUZGooHRRZLrqi8AIfDW/od9na3p+F1CimEfVtr8Xp
# DATA owKsH3r67r2feek4UqQMHH+ntClVmBnbQHAtTjegzS2vo6tNnKVt8Lpg55YnxqHnnPVwSdaDxtKd2Wh4LlyIV2cwXJK9sJG5sKW1
# DATA cHXGglTSZZlhDIXr2dAug2JnZQNAc1gk7kZjcKjIlDEDtckhns2vyJZOMhzO0F1jAe9tzCA67LBgSZGU8qUT2SP+JGIHhXj/kGGp
# DATA 2mxPIz0VGV/vxRM+RZumGxPuANJKlW9Ww8QoQw7IIpyIn0P92qO5cswHHHhH0LvJJzSieZy8DmVg0puWvPs63nJAQcHC5p3AC3aL
# DATA nBXQCDKjacEkM+QHdHEgHdynTI474j3mtI/EXcN7OaMRc3RwQh6tCyAyVSUoVx3zzjHvHPPuEpl3G45eZzrYtc4sv/KZxkV4VM86
# DATA z3AAPAfAcwA8B8BzADwHwHMAPAfAcwA8B8BzADwHwHMAPAfAcwA8B8BzADwHwHMAPAfAcwA8B8BzADwHwHMAPAfAcwA8B8C7NgC8
# DATA il/tVitnB+BVnyoA3rIV6I0oeBYvrpLh6OQ0WpbvjTmF0qCZy65a0GoE0RxZrVKhAqitIatZr26d+dXNSrtSr5791ZX6mV9dbTba
# DATA te7ZX12tnvnV9UqrWmuc/dW18hMr61rjiZV1UHtiZV33n1hZ59p1q3mVGZ5r19u9+rwZnmvX2736vBmea9fbvfrcjav8xMo6166v
# DATA tqxz7fpqyzrXrq+2rO12XQnqV5nhdrve8tXnzXC7XW/56vNmuN2ut3z1uRtX+YmVtd2ur7is7XZ9xWVtt+srLmu7XVf92pWaCq0z
# DATA v/q8GW636y1ffd4Mt9v1lq8+d+MqP7Gyttv1FZe13a6vuKztdn0lZW27Hiplr9qo9IN6+aARvEVf806HRrse1DpLH6vVGvxYtb74
# DATA WA2OjsY25piagFhweb+eC9JvVquVxZgE5cCrBEG/Uh5WA6/cr5TncqMdREG7sRTJ3jwTTb2a0dTFn2PR1JvlMArqeZq636r6lSBH
# DATA U5/jq4Om3o5anV5GUw8q9XqtbWjqYavdC8sZTb3mB51K+dJp6uwMLrZ5k77xdMpiu8aiZ97Wpjis7WfmgehmKW7ZspveqNHgDZrY
# DATA nslM9MXdjnX4WeU1fBBss20ZdWtbxkqguxXqeta6FJdyWgZm2UXXCD6W0A+7yeFLLfoRf8qeKsXPS/SqIVxgK5ZgKwvBrc/DLEBP
# DATA bTXV+9dk2cr8Ol6y+0Ct9eoaZpYB1F7QzNNdmDtRkF/eLq+GrdsltcYdvqyusZOb/eoOqu6g6g6q7qDqDqruoOoOqu6g6g6q7qDq
# DATA DqruoOrPGVQ9sxiVdsPOrrHvKNXefdH+yIQ/bgmxirtstpUHR4wrF1GR4jDpRnuCrqCLss0WjTq7JiITRdgge5UgqAd8FbM8kU1L
# DATA 9zQbnafGCnGufkOj1IB0RAwuiCmE2faaEng8VLCR7Je6vCCZdhEyFya+oJpz2yilNFRHO+VCvbYL4wgHVXZu/uJD9d9Lez/+If6d
# DATA cDAf3dwvULlanHYuW28RTg9Vgb3PDsJRPBiEL1UK48GMpv3pS9UCJONeCj7/BUeFp7EmLh9pPP2D2f5+lMq4yAJk3v07775ksPGd
# DATA KB7s4A0vzmfPT0t+k2nyb8avCrT+VZb/yXR450KRAEQAhyb5CELz48exQOX9UkUHic5ZsUQwKojgBTT1ROiQX6jqDDTxppDnm5K5
# DATA rGuQKAlBskUB6TkTMg1ZuvrKOnOKMzjurbBkPzMTDUikzcnT0tNZJd+9hZEFjqs5jRyIfagEQMnFlrzhGMtA8KNCXqDD6dQ5nbpt
# DATA dOrmxFycYp1TrFui+bOaZXFdlOy88QTtlDW08nEyUnZ38pJu+zNI40KYaZV2mwJbjMCbjTuxChrzO1Zj1WJVTKOdl6TLo7UW5OjM
# DATA ff3K7XsYmqhr0REXb7iWm/q5jNtKMS0jX8EGTphQDwwgUDdYximyiv6UBeoluBRavp6M+XqqewtisdCaUmpzQGx51pOM84SyFcU5
# DATA gjY+JSWGca05hHzkL+lxdKLHgKiJrBd6KvMwjVSrlPo43a8pu4jl9jKlWzU06vQ/MIaUpw0pKNYB7yNKxTQfFuqJyqGYdSxK3s8x
# DATA ci480unPoFus9ceUuVLyeNKQG2gFDywAVPHUFnJU4cyiIOMSCn3Sc6OPZcxKjAgzqJheZc4SpOty5I7q4iVHVK/OjcXkxjQZK7YB
# DATA 15VkwmpyUD9LZ2OM0NhyDD1nqmudqGv1/9PwkcAVYBWyPYPJ1/hIFaoeXMLD8CizqGQAktjDV+09jNiRqePGYNfQMsUYRGwPOVy3
# DATA 4um6ZPP78bZPEsq0NgbDkOsczRt0wt+BB8WzbHutCsg0qLxeoNBQWbSLooSFrTGXHEvJhV3qwmNDtlGCcjoBIkOn4U96gpEJymnW
# DATA DQM6w6yVGVONqXbalFPZQH3OIDlir+88ZE2UwZ59gbNs1HEGqjNQtzFQnTn6/JijK83May6sbC/wLyLMBjk7VVoM/T3t84AEW0VZ
# DATA qNkjrNejUFjXVX756VITPQ3oYG3lENwcb5G5/TJ10PMtVR9Hy23yapbnNnmpo2bhgL8tay+Lx8Sk9XcSuKXkjUejjo6OUl+6/f7C
# DATA KTP24JPNs0LI23qWv3C65iBgeiON1sp+VdmMfa08zfmjjTE22JaLNyurTMsDM69jNrZsScPgpMEe9qieLhjMV97AzJujloNvDl8x
# DATA XxdencWo+Yt621IpFohdpxI+RurFBYrIJCLTJWyT1a0AH3PtHadfpSloAnC/evvBUIDflJuGhszNjbV8Q0VEPsjPWlgGHNT3cZSM
# DATA B9RCP+B1D+RFNv9gNTNFXBSZ5JxOeN5wnIaouBr0ZqzFeaQ0R1mVno6umvwZYx+zB12eipkmMwzshJAZJ2NJMEtRXZUq7TURuzch
# DATA I7IzXR+xu7ze4KWw+I909NRFmUmzBe6FqEqcR8jJwwmrZieHI5qy0U/xEHLourIujc1dmewtxuY5FCl23GRnxZ/Vip+vcs7P7PzM
# DATA 5zbgV04XLs/PbHji8zwOg1W7lpivq+Av65Vf+uH1x2PZt8Or4GTKRMks1b7WU3jGWTCm37MuGYBv8zQAs78x0NgY/R9wN4iI5QHG
# DATA +oaMsWymCfNcYbXKjt+U4341g1itw8s0jz+uvhelzmYb++3XMIoXU8Zr6SZ1+MaICWWY77wZv3oqYtoKJp8H+qKJZ+20Ygm24Ezz
# DATA qr+C/lFU5QL2hFB7pUxYH2nzuIWd1lcy3vRp0a1uGlveyJF1YEPqGKjvmIsjdufYqPFpN88Zl+8mdne8lCwmvUxjR3UDJvXrGpXM
# DATA HcQk4jUL7Zl+egHVZq1AOuBBOBvRfAgLAuk0z6g26e8CTsNmF68RWJQh9OwTkJmBkJZepuTdweWDmOwde5GMLaHocUetZniyHqGO
# DATA OvQUNRMbPEIB2Byl2LDGsw6esYkRxWsVylCahLGiN4ElHY6lp54rz8yBonrHbBNJLmMt94hB8ixykbNilzyawzEt4TDxCts8iImZ
# DATA Vt0kEnyUmvl54EQdopJRZjAytDNVeB8zCp3OyX7WZk0WMHuWxh14eeLEQmYf/7eTL4//dPJPoFof/+Xkt8ffHX918jsP7Gz64Y/H
# DATA 35z8bpGe/c/H3x//le77h+PvTn5Hdx//iR7+N7r31ye/LXj06Xt68g/H35/8BhRtBC0k7V/T398cf8Mc7S/okX+lW0DS/rNHd4HX
# DATA /VsK9hsK9is8ffx7itaf+UkK4vf093fAcp984eja139CSJ1YMoyKIMsJIktzp7iv6lAzBQhvwMvAvFp+T40QobZpC4IEY+cUmXHj
# DATA QaR4YYp2Rb3fREPtmQ2WGa1rKdr38RD1QZFDZ+fme1n3cNXwbKtELo+YrWpVas30+AJXzHT+7nYUZt31q/SFK2M7orH+IlHZFC6z
# DATA q2M9kqmtFQuTuueUlb1BoV04KftuP4FOfQiIOY2pI22/Ugaz20kRJbk3oXJb2AMuPl+yWKiTOogGtxDXPm+TIvsutb1UYSq9od6c
# DATA sk39W23BZK3pSbGvT428w167Yf2cw7rGW283mj8fntsrHMkvciDfaBzfahi/klFcaqJJerbb94k2lcsAVJs0yvbQVcnjzlt5fLic
# DATA C7KTktKwz1IZ4bQvaehhI2Rflmxl9Zmm56GQaSf9o2l/mBWYtRcy1LmhkMUYijchUr+XeCa6At7VzGWOzSjxpNUsh/OWvDv8Iwt0
# DATA p0ImZkVnWcJSvSoCSqfJmKytvqLgTsM2MkwO2In1kKXKALIpvzpxKvoUOks7cEY4vrTjSzu+9CXypTcaUjaar2xo+F6N7X4W0/0C
# DATA LHcHknYgaQeSdiBpB5J2IGkHknYgaQeSdiBpB5J2IGkHknYgaQeSdiBpB5J2IGkHknYgaQeSdiBpB5J2IGkHknYgaQeSdiDpawOS
# DATA rlWqYRCcESTdq/bKveApAkmbFeeN6NF2fsDFGgT9erlyUK2W36Lvv5zPxyhoLcFbNT2/WesHtfpBE3irZv6xjt9tdP35x4Z+LfAq
# DATA 9Gi1XPQbXqVKH7xqs1ireVX6P/3WKDa9WtUDPMsvVpt8rYLbA6/a8qo+7sblstfyas1ixbffyjsh82yrajcI6+VlbKsldSNAfBoH
# DATA fmUe0Naut/12Z1kotQUYn01Jq+aRwRKuBfCqZ9W3mieZR2HQaC/EsFKpnz+GFb+axTCoXnAMW60LiGGznsWwUb/YGFYblfPHsMpN
# DATA 4pJKuUaN5NwxrFUrl1fKgd88fwyDcnB5pRy0/AuIYaN5waW8DUhPBiEN0pPxzALptWqBX23lQXrz2Dy+Es6D9HrdVhRkIL16GESN
# DATA pgHpdRrtLs3RDUivRdZxtXnpID3e/llcZ92XqnN8us+thxZZdDmXkN/Mz3p0JrCNBZct5T02Pe4UK91ofzcX8hyh782IxvU4LEjc
# DATA 553fVXZ9y5I3w/nm1+9VyDxZ23RNraTNd/bnVq2kIxhPbzzKWe7GsYAjBtoXjo1hxS2XgGrLHNDsh7PCU16wRTyfqk350kBhWF6J
# DATA BpZXlm+HWnhFCbEmm9Wa5ZOJqhuDXcJkFQed1mroXlbCBbtM1swiFmubSq5VjZSze33h8FQAtX7lNCorqO3mow4C6CCADgLoIIAO
# DATA AugggA4C6CCADgLoIIAOAugggM8ZBBB1QU0U99g6LYQ49FmAhO+kwDJs5VuSH3w6bE9qS9z9n/bwYxG15RYHIuIRe2p4U18pbr8o
# DATA FyqFWqFOfWTcm+8h1W27u/pxc/ctfp2piDujQgz+20h3e3vqCavX2701WptLAMjpESuLn3qPjJKP924/1m+QnoyuKDv3serO6D/Q
# DATA 6+w5xhhHx3Z2P8vl5C0+BKxtRc7Q3blUjfZuU4L4+CWMUZ63o/nxOTgkoSQnPxXmj4LmXklB8HbZnMtPQz+8oc77oaPIauUejbos
# DATA ISunjKk+CgPvvhw6RhLG1MEy5s4kbMoWL5B7P1Rv3xXLf3nZnJKSabK/P8ilpBBTO0ctkiRxoL/A949MESigYrLHtVLb/mkHOo9I
# DATA 7m5hP/fTmzSJoIqd0JAVUcaMOkdSaPwaelv5Fb9ZfqlaLd/aL+3TvTAWf44b7rBRv4NTCwUVoGxDx+VdfXf0eJyMINgWDu6Hw/HD
# DATA JP9s2V989sVSuY4IUUJGVEQ7+whMf5G7oaQXj3hlE3eyB2pHPiXjnWUhNqiYpADvSWayYCLgjjv48KLPzMak5zW5SDnx+pefNG9x
# DATA XdyzJjIo6UK1jBU4AUDCjZJwXftczUlYGV8jGHV1+Cyr+7dU1fhctwGeAk+x3YiL8M7dvcN4RBOrEp8q53r5ePqrX6mLh1H7UTy1
# DATA f5Le4u7utE/jtPf6ZMK1W46kW+M00sdZJPXgV7/CfPDOXYpQeBjGNPvj7EM/PcQ4uaQyb9mKkrHViKR/lIZy63Oe7dt5ImUkcc6b
# DATA F4vH10X0SBR4IH0op7jbkRfRNE23Tep3zFR2SVfH5+PiAU3rcp0eisw8JkPerhVLClSVwpIgscZPj5igrOc4a1+RVi/BiE/NHKp1
# DATA WjZOy2aZlk3+oLUTtXGiNpuK2qwUIL8ssZvXse7CoyvUJkaRLduihW+enIDaVaiMiylAlx/ig7eD4khvDuPRbBqdpmOtnzWdk7lg
# DATA JJeVavi8JLTsDVGa0JV1Etb6mC9Fm4/rQjH+CF0W53fCwhlUOryA1peVJi5OCkDuz2eMWU+ycsL8yGYpL1lL3vAUqMx35jNCe3Cy
# DATA rDC3ZknnB/05dev17/I3f5efz2Y8WNnqXZXN31XJvYsfrG71rurm76rm3sUP1rZ6V23zd9UWpNZvB1u9K9j8XUHuXfxgfat31Td/
# DATA Vz33Ln6wsdW7Gpu/q7Gg/367ad6l9VVMG16prm5PX58BMXU9VAjSRSsRWaMN9X2PBK2EozM0lZMOTEZIzB6ATeZJ+hBSS5Nclych
# DATA +AWvWvACHo4aoGhFIxZS9bCDgIMWoPDQkMCsiNFAtdx/6qF/ZZiBJftlvO2ZqhQNU5g3aEUwDIIIU6zG7fXANpAyf/rFhBy01U2d
# DATA 1k+d3Ezp2ZwpbQtifeKyoLy5K9vndRkIT0t+84K5nbZ46VJY50qcLGsI8slD01KFiwKZ8TVY2WsgjvqUiAVuKG/uZTsHtXElXks9
# DATA X5YTO5Q7NJmGiiZUkoyhdUcptIYTFrmCY5SMITxNZhXZV8w/5bUXEWsdyzSet3ZBhxHzdN7VVMADqqAy5Uae0FMhxQN6xwF2IgoV
# DATA aB9sMpafpJczIwe6fFoMfftchNnHmpFz2rFXKZn+ZCylXLV0xpIzlpYZS7muyrmZn3s380oj68lrquuaT9U5ZFnpI3gARnQfb0bK
# DATA NNbHEzRNyADPNbL9Gc2P2dU8iZQG9oK8NzUXowBuKYMnaorPdWjOsZyzGhZF1M19NK7qZswjEpWu0VfGsJn0el54kMRdXv0cJXHK
# DATA LvGJ1tSW7iADj2cJ04puJe8BDdFej0ITEfWU10nlKDEG34HEJeX9iwjkyGiBU88ya6fU6GdTMdxYRg7M764mwiHGJe9dpbPtDePO
# DATA JBn32QGj8HFR2GG3PJ6nHIBuNbqv5Z74zN0Tsq0xUmrwOlMeRFMxI9JM+nmQYCPLFDRf2YA3DhlqaHV7GqBX8u4gMynoeDxW4G0E
# DATA wS65Wx4WtnGV0duh3GWXuYczEuiLR8gdjX6XdHOqvEN6G6+Mr0neeyHsGuEW7ydGdR5X2dyikoBZLAWssfNU6lLJp8kwmUySQ6Xv
# DATA LdWfV8l10XDV9yQTR9jXmcw60IBhDLr4rrJDvFnahOFuoOlUVBj4FGV5XXreYHl+9oxhgWcBkDMgi46nIBGsRbFAlSJ8gkFqykNY
# DATA n0wG27CkNolJA5t6qZiGdHsPJ9TRFMw4KNUBOETBBOBFjyKGz6PmUTYOpZCYPE2W5T6q8gAkeorMbISBGWtKyTidT6TYU6eRgl6V
# DATA es4rV4iP5KjkwmzeI4xo82CT20hr9bpF7TjGMLfSq7zOiZxfKDGlsCbzMr8yv/Kcr/XltfSLNCvT+C72NbxcIo0mY2EJs4Ab0cW+
# DATA jRdM7nPJmso6RadjdcJoKRf7Vl46wb7v1Q0z/8Kbs8E5ffHP7uwnQ1zS27pJMkltvuW/HH9/8ncAUp78E3Mnf82Eyy9Ofnf830GU
# DATA PP7m+OtFwOW/MMESeMovvONv8Q/DLL89/ubk7zxGX35x8g/050shXKqA6UWMtfyOAv/6+K+aXslgTLrtW1Auvz75R/rtzw5hef3n
# DATA bQ9kpjVJYCSxKYxFo2S2358yI0dkptXwOoinUNeQU8RmIjYbaduFTCmMeiHDW2XAZwsmlZkbMCgwC0M+g7qWX/mAd1xQXxgPvE/I
# DATA YmQjypEsszmc7gWuGmO5tGAuD2jJ9TK15o+6mgryKH8zKqu59Z6quRjeLpJmScYqCymoNUzZa0JNYuxIlhuU1oWDLO+orVUDah5H
# DATA xcNw8CgjNZFZDd4O8D8qWbB1OyGOG9EoO4E8m8LrhF2MEAYaNYoiMvKxAE/18ojnBoqChPPz4wWS5Sk1b7VZsqw5PSmi5SmJcDxL
# DATA N8afZ4zXMMuzDu3PhWv2yob1yxnVNxrUtxnTr2BIl3q5JAfMgP4E289lEC6XJNWjeSh9YvZcqJZJJbmIZYHXOUNke9zBOIsUc3KX
# DATA RZk3PquHJ4mAAqVvamPdnOMbctxGOdTeJnDLnKMbUVLJMNqf7O7GVj/vkObYWAMW5YNUqIDez9LMhJKRnyw37PLuUcxiGAKCJoxH
# DATA vLZkaJewdmJ5gfIMo9B4IeuOhYZUvtVuRGPkMCaz4bAfcSxCj00T3mDXixzt0tEuHe3yEmmXmwwxG01pNrKJr9q8P4t1f27j3iEv
# DATA HfLSIS8d8tIhLx3y0iEvHfLSIS8d8tIhLx3y0iEvHfLSIS8d8tIhLx3y0iEvHfLSIS8d8tIhLx3y0iEvHfLSIS8d8vLaIC8rtVoY
# DATA 1M+KvGxGrXbvKUJeLll53hZ+Wat4tXrdo3zz/Gp54JcDz2+U36k1ml6jOag0K161Oce1pHvbizjMod+qehXK6MAvNunvlteqF2tB
# DATA 0feLFQo/+OW7NZ/CbgaDerXolxtes+H5lUYxoFtqxSq9vlWsBMVqY65MgqjR7i7yAasU7canflAuBmWv0vS98rRWbXrlg0bzrVo1
# DATA H0a90+w2KothNGteUCt/WqyUG8UmRapSK/qUFxSjADEtNhunkDVN5BY4en5TXteJJ5gtdbj46xwJr8NF60vNnQioMBffbtCs1Wpn
# DATA oOVx/dW0PGkKFi2vXQ+iqr8BLa/ejXK0vKjRDVrtjJYX9OqwrQ0tr9quNSsZLa/ZqPl+dOm0PK72xfWGAXv353zTVFQ4e/m5FYC2
# DATA DXLsNEn0Is5N5eui/w9/qIXfOm0NYbmxswr+ZsXydAqfDdmTB7eD7NUWIXtZMFtA9rQDcmUe2TmtMlRh7FT9sz1GFbbT2Bgwg9iK
# DATA bQR67FYLXOXV7LssXwt2Vq0xJ07JCUO0c/A5B59z8DkHn3PwOQefc/A5B59z8DkHn3PwOQefe47gc5w2nEYoapuH0vjKugGNEUSS
# DATA Qyw3tLQ/9Qx9DL3BYO/2zmCB76RSvKs7slcomMcfybTmFx4+7L44yFcyrvm7pU+SeEQBfEj/gQ91y5iXH97Qx86zuJSmj5GvH954
# DATA beFEugrgRXzWpKi7ZoeCDlWDnzRbySmEu4PVaw5WuwPVz8mB6m31wp/sQWv2S2autEUc0SCnhbmfJF2cLfbYT2iO2TJJAoGs0dl+
# DATA 0uezn4Yzivz3BWu1LztIftGq7cvP5S/Vb9/gmHzmpzX64ZEI1KG0teykqhxGY+ZhRFFIk2EEIRg+WitVjU/AK/cbE1lENzB/vjw7
# DATA OV6ADDLZmllj5zkj9EzhAU56PTim9YFm0T1E4FLV+BXzh8+3ERFfqCZyIDfMrJMnI1bzJE6zmuedQeUMqiVqdFmFcoI1TrDmrHbU
# DATA SnvtcoRsuE/XzYAsKdGuYA2MfjJN9ifhuG+Jij8x3bQLAFjSuPyakqGxRq8tNYvFGEAgFyhYrMZ+PZgPwzFnjjXmL1O+vRDV4g9Y
# DATA 3lv6RqqNUEhBz3cJwsVvwFbnF4286DHlo5eOLlw+mEWL3x6ls0E4FfXyI5W8QyR0TJ14z6P+bjC4DNniGWsqTTV3ZsYa4HOt4WLf
# DATA G4jyNCS+u56I0Otxjoa/i30X0x/vRZOUpZiwUsV8e5GFYbZRMYzJgJ+NqUFGF6xG3cg60TkLmoozBA9WGCBicF+wRPQcazKblkmQ
# DATA ecckPaS1grzhkTE/pLcxOMoMAGkrqpvloExRHpMDu/6oJnSUqU/JgCYnjtIV0lIdABa1rpSlSwVVIBaX8h5A4DsaeQxeGXWooLT8
# DATA VE9RDyjvC0YhK1G9s5Y0xcLTkdZK4hnRZNZuQySfy4WZxKgmyYDxxTIOiMbRZAYhL09nmtHxUu7NSF5gFrtDpZu6Gerx2Zl+WAaF
# DATA m4C4CcjCBCRvYbopiJuC5KcgKycWT1pLU/E6mGnRD8cMGw4xw7DFsdNI6e5pKcg5sUhG7Wh1SIU+imQyY+k8Tm0BSIyVg0Pwk2aC
# DATA C5mXeJQWO6OmTH0XlcJBtETpcVO1TU7t+PYbvLSZxbt9lM2OmLvcnsWDrtHiU5FhR+Oi21gdHrUA9Bq9Lav9DKzCJ2VhKQtI/5jB
# DATA s80VVhHoMyuGezZZnJXdKzR0W0nJQ8DVe80WAlil6vPLsjFCvdy6w/Ss9lMvJ9zDZoYf1uAxxlKzUfexbZkoR+787TRBVYcZ3uRP
# DATA q+/sDOJhmyOKD6vvo445waYsuvN1+Zjde1PSdnsOU65tTVmNt01NjChrDM1c6WIzsDR7dUY6s5zDSddMT3nzg0xUVT7m82EOzMU7
# DATA qU13IDsLZGI749tr3qOhScZ8vE2mQjmyevt+zKymbsQwIWqtVfESDJN0OjhS8Ev8BCvRSLHzWo3wuuLRVIbASOQwsUsy7SdKTzQU
# DATA 6LkWj2Wg+MhIzVLL5Wmxdm8rKUwPlpmyDtVBravNwPoWGfgBzYkH7LuPJx2aLmZZiDkqdQxAcdkdnZrlwFNC3cInaosO9WR3eZWA
# DATA bWPeWwmzfZi08Qj1fpHUaSqKR6ksmikKGJfFRWSX1Uq2zK/W2vwyTU4y7H1IflK72I9MVsGbwPfk88gguCQjS94HNGYWPFbJi8kI
# DATA O1L+JwURo+5cKHGyW0XcYZozT8MGY9yi7kVklel4tsyoxtqMUr2YZNNb8OOIOR+PrFrFr6YKcUixTNkRE04GavVU+2bgRMA2uBBa
# DATA tbLSxdNs/Azv3/5R5i+MsASIPflCzgVwjPs8boeQ1GV0Bd/0RNtksEWbfAcgOvRp1O6KlOiiQK5MbbMvU3MTap3KSGvlLQrTIyzu
# DATA aSIcPUI2v0gPc36KLZIC42XNyJ9kBfMrm9ewdxIqYhojB9ERuwmyOjagXzILR3l3xeFHs1tqguyJy4w1ZAj18Oyw0ouoalFUrC2o
# DATA A+NETqLqKFkr4oICjXASd5bmW34glr119kBsrkg23H4v0bvgtPI0m2BqdxqcIqokFSVa53fpNIbYs+KAyFhi42gKNK+NEvu/BCTm
# DATA Hf/p+CuPsV6gf/315L8cf3X81+NvFjFi/8/x18ffFo//AgDYyW8AIPs34MJOfk3X/3j8Hf39e/r7++M/HH/vnXwpoSPobwAd++r4
# DATA Lye/Pf725Ev693d4E1hk9GYK4ysK4SsNJvvr8VeOJvYUUKBHsvKDfTwdpVKfUaDHUTJmfiMD1nlop7YnBmI3gfI5exsx0FguaSWG
# DATA y3ehj86E1fkN1IPEIiHPzuO1VLE3YS4xu3105HBitg9FdQRXTRPLF8jlYsTikbWG+7qupfqXRZbYaIpDgKaPxVcZ6aLJRfLEwqkg
# DATA CvphSsMpLFiydJNez+HENi21C2eK3Q0HHaw6RrIAdpQBqsMh77TnJZABr5N4PUwlPObCsdyfWeUASXc4jHjyi7GE1xHjX0ZM3/C6
# DATA cTRdghE7tdKttk5ybenJMcROTYHjiLnR/SJGd80T23pQfy4WRa5qQL/g8XzjxZCtRvMrGsylRtp5kG23evJN5zJQYnZaxTGsdnD0
# DATA E3oOiw/5hCIFJpa6sLBItCbpb4PBPhinQlXipE3D9JHaq4IIxCOcHMMxPpUlm6HEADCSofoAvC4Fa+pmZCepNjKsd7RNAPhUgo12
# DATA sAmwthWTgbDELphBdyGeLrMHlDXA4CPYAVi9Sh9RYCYeMZzjXJuofg2wSxt7yGbTSSxllow60WSUOo6Y44g5jtglc8Q2Gmk2PIGx
# DATA oXF8ZUb+2XyPF2DiO5qYo4k5mpijiTmamKOJOZqYo4k5mpijiTmamKOJOZqYo4k5mpijiTmamKOJOZqYo4k5mpijiTmamKOJOZqY
# DATA o4k5mpijiV0fmlgnqCySrjalifV6taj5FNHE7GXnbTFiflD1qq3Gp8VquehT/jSqRT+oD4o1YLX8T32/Wgw8v1bx/HLFa1SKDQ93
# DATA 4Q6/CQxYPuu6vVar0VsgjAHwVSu3vAq9o9bwaq1iiy5UvGYdQQZeAIyX5yPsFl5XbeWDDerNbrO3BMxVLVtgrkorMGAuv5yvD+1a
# DATA oxYtCSCoWQFULbJXc7FK1JaRwSqNbZ+38qVabXhVyodK4DWL9JfvDys1n/LIQ+aWOYtXJ8QuRbqzFgT9oNGcI52ZBxZIZ/UzcMq4
# DATA ZRhOGTcyi1NG9ajRCDfglIW9ao5T1qt0G526xSlr1XuNjFPWbXZq7VrGKas069V649I5ZeNoeiqlDOOLvm8DzJflKKuym6zU5OUx
# DATA DGm7iyQwE7LGnOVmurXgJ15AfyoBOx1zaC7JUQlBRXgzp5pKlXGsVcx0d+7tlRr7AtmNN2fbiOdpDcJLp6uQi9+aITx3m3aBOWSX
# DATA Q3Y5ZJdDdjlkl0N2OWSXQ3Y5ZJdDdjlkl0N2PWfILmVxWByubniU7r0bTvul3iChiQ3Mvg9v4DAWpf6nMGluqmt8PgoX5StNs2Co
# DATA Uqth6/PDG3fGNMF7DBdlNDii3HgRQb9IudKbiVwYHw/rWTpX6qwVryKBlAWklj7MFarDWdAgQ5By7CbkQ9o4oGLOYInen6NsuWPH
# DATA 2x47dseNn9XjxmfBa12DY8jsvtP+rvWULRGwMvFeelR5CV/ruhxefqrO8F0GcCt/3PqCSVtzleGsiC3LkZodIlc5nWFBIM8oAvJK
# DATA dYWzq1+9/QZP8FlXTuvQcfWBUOhI6c3JQVhTfQ5DeqKdHOK0c7Q/G0C+T8vODSEnmvSght+dTbiChpOhlr5XZ+L53ToCd8i2jsn4
# DATA 5W2zOgqaEkbZ08MiaZu1OKfwE3m8OUUsEyy1Djht0LPjtoATle0IL+6STTabtI3w5HNy1NMKw9lVzq5aI9ZmVy6n6+J0XbY1qNbg
# DATA ti5H7+VvR8khun9RHGiH+6KxBskNNbD5Vy8ndgF0LV6BUDtA9LWcNjxP9Onqz0bQW4iUDItxi3k7j/Z350hAI14HykA7KgjTTenv
# DATA ORwSJZq6ZOjJDGOWty2X0GdTzyJbcsQ4wl7O7McVcvbihwDQxxZsGWOLKw32O6fGVz+f9av6QgbhapaXxdmOMbbr2FFeE2H2lDCl
# DATA Ce7qTMcGGXVKXNWjJqr6ew4Xtjae/ppYzhGU1PoSWqtyuogaOVd1i5KESnX7ZdlrquKp1hhtLd/skvQu8YGkgMZfxWy9KUGcjwJl
# DATA MZus9m0LHyl9eoV4CdHsjT7g63A92Q2YGzRrpUSPY1Fx4eEOPY52QX06o14IWuXpbH8/Yg80gBG8MqE6iGQCjAWgSqwqjVGYAx0B
# DATA UDHQNC5hoLFvXLU7CKiQKT9jfzwVDfRgoBAc7htGLBSoYJymMpJ34x5Lp0xFf4iVnT21lTcy8RE5ekgTcTSWqBNlkkQsqwxPIyLj
# DATA hWOqcxjgNmU7PSPGbm4Ec+auM3dXmrsLpo2zeJ3Fu9qEvSYKh3dZfQ+axT0MMvGIZcyW8500XzaTApxEw5gRHYVVqntvCFNwYbhh
# DATA YbP9WdwFzjAbGCk0aq/dGQCEPLzNm8B5aMKCwKG5j8Z1wzTVvice6n/GnACMZ5OEho5wqsdctsOH1MBnMKGUHRDuTyKNr1wcMpX+
# DATA IYXUpaHaJAeuqoWBk6UBIS7DnqOINeG8cIoKTRG+ZVPbNRkyeszbo/COGFADyvUVMwKReEsOeH+TYnBqfu5YM7ywkVNAIY+jSSfG
# DATA fsccBFUynAuGRfssoULlJSt5b4Kzxd0oe9MY2tWHzcV3McAExEq4696JptzPcjJg2oTTOX8bDq6ZyHp8uAHsk3VpvKPlKE1/rxP5
# DATA AWZtmr2j+n6oTBZEc0+DifAI1h+poAdpgekYqaF2aqNLzKT3EBh6yiOYYGqjJY8sEx6S2rC0o27cCaUEFT4TWblQ0y3MWfSYxrzB
# DATA 0bpUvsdHio35xfgSnc47vNNTHRKZTQrwJLPC+FAXP08fFSknBvxEma8jKPEp8U+LkcZJyitVlrwHUfSIKSFwyzLPA3nJt6pqoRUr
# DATA c3wZ9p8KNwRqi3AQa0dxmPKkNtwfJWmcLpA52BA7Tef7YUIdE+dn1gVxq9maFM0+bT0GXQgn2nJzq8YA9zY7sS+BDP0uqq/eB0PN
# DATA NUTVFf13PU25BEr03ZyzHG2WylvospdAin4nnvKsbELdFoQgBQqpmDXcc4rA5CXAou8N5J3oIDm1WePiaVb3EkDRd6gD0i0evVTX
# DATA 6OtykcJbNOleMDv5WZ+/WVwcemqa2lic/woIzvF3x1+d/Ob4u5N/Ov7aO/kCiBr6+jVd/ubkd4tknH9h1M2/MtQmf/fxn5mS49FP
# DATA vz7+/fHXJ/+oQvmfwcWha9+f/B2eoFf9jn75K73wz97J3+dIOxZMx6FxngKyMIPZjHatMLLg+QXSoyDbUIUL3ONu6xBQ7kNlUe1H
# DATA rBj8CA5nwQlPNSuRIaM8iIIhuD9YT8B5Jwp7/BaHv8nNMbm9XzX9xiqMy0PfSNKybpHrTo/nYfO3YuQwN/JUb9I/mvaHF4m74U22
# DATA NO3po8Z3eUYA5B5vxcTtDntzaoldOO8Gk9ykjTkm1zPtscZOETUd5v5lEE6Gamkqm3zGqbiiF/ZQi34627Yyl6DSol4M0zoyXeDg
# DATA XsDfrK9/q42PrB09KezN+pg74o0btLcYtDXYZrux+vnwBV/NOH2Rw/RGo/Tmg/Tlj9FS/UyizYB8dW3hMkg1Jj1CSE7nE6L3X2Sb
# DATA GNie6CdDDYOxykRmujSgYbALu5xQpqAbIkWqGMudZDYRNkU2vuqEy1F2egnyioPfjFujpvi5MTg0znU9eptxO6Ubu7NBpLdE8hIW
# DATA vIpeOo46cZQWTPwzdrFytA5icb1G1NmGvWh6lHMFqnQwTpcx0YwC7kii8glygBoHqHGAmosH1Jw+cGw059jEfr0a+/ss5vd5rW8H
# DATA o3EwGgejcTAaB6NxMBoHo3EwGgejcTAaB6NxMBoHo3EwGgejcTAaB6NxMBoHo3EwGgejcTAaB6NxMBoHo3EwGgejcTCa6wOjqdai
# DATA avesMBq/FzxVMBqz3LwtiaZaaXrVWrnP+JlKzfNr1beqQSWfHZ1esxws8k9qlIBqrfFzv1Kd55/Ugk6tuYx/wqWUD6baanmVWuU/
# DATA +q2KV6mU6U/Da/mf+kHTa3p+o+L5gU/vqnqVVvXTil8v+lUqQxBzakW/TrcU6RvdVKObfHqg9h8rLXq04lUphGrzUx9e5JpXo3uq
# DATA 9Vy6alGzVS8vAmIkQkUy4Yu+3xz6NcoXvKheBp5nLq2dVrcVdpalVaFnqBRjMj8Uu6ZWDjJ2Ta1VtipwTb4cLanN3U5U7/TOwI7h
# DATA imzYMdwmLHZMrdIIg+qp7Jh2r9ur59gxFJ9mp22xY6r1Fgck7BjqJFphZLFjgqBdrV06O2ZAreBUeAycRp9ntxrKi8VxUalbdOyx
# DATA c69C/zZ/YpvbDTYfsiBPR9LYvBnebCd7i5fFwriuSkvWT8nC8rBU6dXlTy40T1k0BijDo6jp/XPkGiniuRRTmLCMvED+GNeoJLsJ
# DATA 48r25/jWGo8KokEZ5tMf9a+2MNl65QFxJa1mg7LMZ11+jr00I1YG5KA2DmrjoDYOauOgNg5q46A2DmrjoDYOauOgNg5q85xBbbRB
# DATA qKV9buy+sm40Y/iN7vX51IV6rIA+cGnX6qmUWZVq73ase689Nol3b6Gdf3jjbqbmhcMqlpzLiHJYabpg+ppn1piTD+7csDs3bJ18
# DATA caeH3enh004Pr9SavJRTxa+i5kJpLgvcnCx+ovoTF6CXDq05vPkwih7xCUdps2fUmsvGlotTm4uigVLlbssqCWWIVh9Uju5LkJ3T
# DATA 540VuG1MpdqdQHvOozlSNDi6BM25t0c41DyVHjZVStmwl3uZQPUliM89ZNeXSiOZIKo3pzpBY0cR6tfdS9Cduy9HieEDJFNOJdnA
# DATA BS6lXFl77j2ctQ6NAB1anoxwMFnIvMReqNkkumD1OeWBMdLxmSZjThkgO9yqE2JOzVKGoQuY5noQS6I+E4UXCXhIqM4d1ufeqJSp
# DATA a3YnRzqjM1RDODgEt3AYsYQ8bsFCFRkag0HJeyfumeZQAO5hsNgWlYrqCFGZeH36cRJhwWpwJE9y93IYphIdTRRSarVcB0XlHY0N
# DATA 3lzRrqZJBZbYD1QA1DoomlJf+vANTtSJeOhk0qM9GlJWSQboXNHH/ambHOHkO28zoPGEpQBopJ6X+Jkbqe5HOA6oTnHLpFXukHHn
# DATA dNn4p/zksUNOOvs9s9+dxf7MWezbIiWfoA4QL+abhej1HMk3YpY/V3AUiJ6PPN7LuwYiecXyQddeTuMy+JCZyNFFwyFtOaizkiGt
# DATA TQp62nQfx6pMdZCJHwunKOGpylxBYleDlKLa3Qhi46sTeRg0AGyh09DGO95gNoxHyYymiMYmGlElTyBiM44GA0i7YwztK8V1sr9G
# DATA Je/9tsjtk2GCTdfQUuqTSaowB8yz0W+3o/EmDDS+ixOjY/Ee7CIKgmJHlZdqjWV2scnH50ci3oZwlEJLPUxZQl1aiNZ4HkLCerLu
# DATA /eyG9nLvflNaUErmZcpL0SXv3SSdavtPxIWY/aNjfQsZJO0L7CUo31B/DdsAwvbUjVBVZ9mQ+Zg86yIxVs/gbDVnq9kjg3O2Pr/O
# DATA 1tXMyScp4fguL1bq+qwE2PjotQWlhLQewxEOoN0m7Sdz3hTYjcCASXaiacdhybuXiQHiFI6otBm0D5chOw1CSz+QfZrsO+jFHS+l
# DATA 6X7HeFbavJUs0wwUzcUNNSA5xeL4yBq/rPUhJqNwMtE8IT5cgvfA67PESFRnHBdpl2qdG5WUPyk/mfJk6R8zIKK5wjkO7EjE4cjT
# DATA yv2UDAZWCpYSIM3iOVcT+fyybAlQL7fuMB2l/dTLCXeYmfsOq88YMQcDvTQawx+aKGtu/nayG7hVJYer79lns4eRWfxp9Z1tttNY
# DATA I3siVoq+86akKssHGY+1t1BWoG0/H4aGNa7CtTaj5fkMJ13jhOcFf3HHqxy0cmAOJMU7g03rl6V0rkKTGefEHZOA+RhLXo7ZYLsL
# DATA Ecd4AiFT1PvMbIW9VlSanAWRGC1iZqY1SGkYGybdiP34U9izMPy0BScoJduZCAekkeqMWGhIG9lT75c04JZs/+qGvlTPbJNjSyOf
# DATA FJM1WsIMgFcsd3Mjomcsp+u8LbtV8WSVb8sSerC6hHQ1lkJ6MGYfbL6EqBlzRyIed2BfoJXZJ/tH3KChJ3VdWf0WO9CsgeB5WQUR
# DATA qdUE6qOYcqB0sYNRWSnnLxs7Bde/YO5tWjD3wsmARWXDwVAXzIOkxzDWEY1qrJl6iEkejaD7+blZybtzkMSYGVPeG7d+wXZ9c6mM
# DATA qX/B5KyrZomYHp67POyIX1l5ZH3vluXxN6vLQ/fiUh5/QwbLQkc263RmA1aTxSKgOkmoGoeerCqWHvVSvJKA89g0ZJS8t6h1HRWo
# DATA CMkMSeKBqBwPuRdLhkORfybjYigsMfopRg6a9eLzF1SWoutfTPc3Lab7s3Z7vj97lUWsVW8WjT5JjrIeTItxlbwPYprudmfU0e/L
# DATA UpSRT9arQpmFB6Y25VUnnAkd79xlYUf7+ndib2zaib0aT7q8Y2AEBxA1jpHVePqieN2fDeNuEQuFLDGuyoNHnZQNe0gLTWGZfxBq
# DATA LnW2zm/z9lDCprejkMh4UtsmoIUM99C5y2kxQWcqrbz9J9sYbfvPXJG8v/1eojccag1uMfnF4ualf4ZahjRjQXboUlYLp5fDRHuq
# DATA PV4ZCy3tJ1EOhfZ/HP/ryZfHvz/5LVhlwJjR518ff338x+Pv6O/fMx7tzx7Dzr45/svJbxfBaP+VMWpfHf+Fnv2DR39xgMffFCjE
# DATA 4z/RN0af0f++P/7avMQmqdFNfz3+Gp8UR+2PoKLh/fLe74//7eSfHBXtKYBym20OvOU1mR5q7Kohc0O8WMirBZ4Z8TarCCaeZgEA
# DATA Ggp3AsvIUAcgcAZ0oGPQDRTRlerxZMp7xvBcT5awjFMAno615DQoy6MpiJ3v8Gm2r4+7iKump80XyOUh1Gi0CAfJfob44h2G/PJ5
# DATA DvfNXpx102/EUwvfcXEMNZjS6twGamgiIzhng8OnnV5aF85Pe1cw4F6bjAvs6KJ5f5/GHTO9LGgjK01wGAoZCUMWyUR3p/a0Yn6j
# DATA SOOPoZISZZ0T63wVyKaS5chJxJ5FJszqYwJDKiLBa2Cwmi6w1dbXy9VGzFwre1KAtfXRd4A1N/5f8PivIWxnGPafi+W9qxnyL3zE
# DATA 32jA32K8v/zhXipiPulmlL9ezecyuG35hPMgyRlioGMm1e0jhFSQM4yTmbxK4joVoFM6DLHwZZbePOmX2lEKl1Y0wdIkJ5oG6uzY
# DATA gopeN+4Zthsl+8hTJJMNmW0TZa7xthocWSGDgv0SUecRxiaFJuM6JtwrPjXMO4GENhenvIcqnQqNi5dmo3QqpgLyJbMcbimKGehZ
# DATA 0xmFMAxHsx4+T2wjQXle4Sdgm2ZyVExGDtnmkG0O2XaJyLYNRpeNJjqbmMRXaNefxaw/r1XvwG0O3ObAbQ7c5sBtDtzmwG0O3ObA
# DATA bQ7c5sBtDtzmwG0O3ObAbQ7c5sBtDtzmwG0O3ObAbQ7c5sBtDtzmwG0O3ObAbQ7cdm3AbX5Q7VTLZwW3Bb161HuKwG35Nedt6W1k
# DATA q3rVWvPTelCs1r1mtehXKwP6p1LxmoHnl+mXqudX6FO9WKkO6i0vqHutsldpfFqt0VWvGni1ylu+3/q02CxWG17FLwZzWRq1epVu
# DATA ew565jdq9WptGfSstVhylbJXKwf9oFE5qNbfoq/5F5iw8hS2CqWgUg+8hl/0m8NireHVml6jXPQb9KXm1epevUlfNo6YX12IWeAD
# DATA Etf4tFilQi0iL+rvUgCI7aBKF3K0ON7JmX9Z1GvUV2DuVAXuxBM+YfdYKn0lQ7/5DQbJsapBPd8CTLAUAAwbT54uI2s9ebjZzFf7
# DATA Xo+/6/6X5VBZ/LXapHpDYWyJjeNmpLFx0iItbFwUNGtBkMfG0U21Sj2HjZsDyQk2rtVtZdi4WqceBI0MG9ftdNq9DBvX6lZb5ejS
# DATA sXFof6dj46raKBCTQD+zgh+HZM75F4OfeDX6U6U/9eAndhBzvLi3hzSVmBawFRjx9d5jxQ76asfcniYF5fKteWeeuHsKzYPDAq+S
# DATA rVgRU9EAvGr82aZLBaWalRdedZIPxtP7KXIGiZkvYVe1dvFpL2eeaacyqUJ//ECb/OwriqdkYXVyIDvtw6Z+ubKAnyuv5suZ3C/Y
# DATA ObDGFDklgWwlOI6c48g5jpzjyDmOnOPIOY6c48g5jpzjyDmOnOPIPWccOWVx5DuAeETh78He+/CGtDlK+IvyHYownA1sYn5442E4
# DATA gQotP+LJzWheL/IFqhZvYDPdjr/7IuVGZ1j6kP4b3bFOib/+s/wxPH743XDaL/EMfYfD+alfChBCdrxvyaHxTPkWUlym29eouezY
# DATA ijtE7Q5Rb3KI2j7a5M5Su7PUa/SSn+wZazkaXNBnfZectL5vzgVKHSnkldXMoV45sKoEWfgsMezoQ6XDLCd5I1bZzw5PjsMjTKbl
# DATA 8CS0VkbWycmNNZDfENXjtjCiuiBQ4dWh6dDRETjd4010jzthOguVbBo+rb4TXSplLW79QD6uvpc62G6ScEa/Lx+fBgXkLC+2FEG8
# DATA u1oEUeeqiCCSUTY56kKHKBwdhGmmgIiTk9S8oCDeSdhtMhuPce4ZGw1wGM2biCxkCjyHHGZnLxg1tajkUauOcXR4TkeHx8Pu5Kjg
# DATA RWF6xA3l/LqHc2m4MolKq/5dnGKoqclKpxq2w2QGMzIrm84s7VPNjVgkF2fQ5Qh1KHLVbOZkRgSsStglgmFAQfXBvUMXkSlTKz0H
# DATA Ph4+Q/2Av7StmSfnUqfOEvAUFMwHGxfMfarqRbhVjqABbimH8sHmApXIOOLWw81GNxAGyaDgqD9Cw9G6oThHCMUqKIZHY7YNkeGW
# DATA moYIDmBtS8a3eNBPZiw9en5911xSrqyUzty5vbNp5/ZujJ0z0PCYTSxlZJqg0JwPuwKnyVg3nV48GUKcdDb2VMEkE5Zg419FveSQ
# DATA EjVJ2tLdTSJ8Zd2w2ahPRhXUDWwZj/MUSS7mV1Yi1iC5ZZE8XF0kZriVMnk4CeOB6KWEZNaYQqHvUxgnsN8SyeEuTXtg5KFqGhrm
# DATA JFTNQWlWAyaslWYyJYlM7E1EWAZHovZ27oLJR//6t5UHm7aVD2ROShPUeExV2BQMajcsZ5q6yxYhGNY8jPN0FKoe45THe0zzwaPF
# DATA xlyFzEpFM1yJhE9Z1BqlC8/puYtiLsbPr9bxsyAnoh933i3n3drEu2VXMefdct6tjb1YK51gl+PdYuEtA8ALvf0kEVE87du6tvq1
# DATA 63xfONLg2R6wBaeW0E2xYUTtQ9bXct4mtTzDaKYR9t/zRFUtlO50hrvK7aUbpkxKUYoSqnnedGXZFeP6qfDu2gl6bvRiw5gNpApv
# DATA qx6GvOVVb+SNxrz1uuSvdpDxChJqeaLKdWxUy/J+MnWjiZl+cME15StCL+ye7kue73WGq/1YfilgBwIFFkcTursU5O5f8GUpC8s4
# DATA CmXTDQXxupYvnOtlLTMJ5UdR4MNFOlWy+8o2XbJL0sRjMc/GNB5OZUP6TQninAaQGCkYjKz2ZqtZPpyI+1WIsegHFlSiB6zXONJe
# DATA 2oLMGNiGY69IuB/GsusKW+IFI0Wzh5JnIHdZPS15XGgFHvwsIAuLV2ZBQq8y1dYxXgdrahyPBGOFMMkiNhKEWFBkBTUcGoOkY/tI
# DATA mqcI84VQoLRXEdPZPvi1vFMgW8NU09aRlqBkvcpMdnLGFuqRZ7YL6D1xY7ZhNF4WWf3MG57ZUONMT2d6bmJ6Olvz2bU1V1qH11Ct
# DATA mk90mNMFi2bYwDJD34TZybEChXwSyTJhqq3Q7CGWXeLO9/qpW19/yVf+W87p3H6ZetD5hqWPBSJcc4SrKSf8rDOLciEc8Ld5Ee75
# DATA 43rSTDsJJgvyrqNRR8xvo391+/2F0368g48KcUHc3HqKv3BaNhAWz46taHtsDg5+GB7x9AV6zsYwu8tLdjI5GplFQfgT9ymk8ZEs
# DATA L8rcCTTCcXjAc5eSd5+Xs6baglL3KPsMtRIuY3HGscEzv9YVYj2crDRN69ioEsxXptcfjwcINY0fY+u6LENK9b5yuMeVG08Zpowq
# DATA 1EE02J9Rd2HDyv7l5MuT3zCWDASxb/jzX4AuY2zYH0AUwy8nXy5Syv5X8+Ovj789/gYosn/jC384+fL4L7hU8I7/dPwVo8h+g++4
# DATA gV938g/0ByCy39PrADL7hn7+ilFm31IA3+G3ky8omG8BKzv5wqMwvqIL/4CLQKM5dtlTYR0ibTz1gj+E5cp17X0JRNJw8girfOEo
# DATA KsDtQbPSCc8dx6FMfzDI0AwVR6V5DQl6Gd5sxIGxNvksHjAblVp0yLs5aWIZTgWSGmGrPnVma6llApOOZKB00DLbVrQ6jKtGl82V
# DATA yuWRy7qxnMNMzZ2vqStcURfoZRj3zJ1U6aQmTi4YXsbz/DjlDQhoDrwzTEfVEcw2K7ULp5jpzqYX83PhQJxKaacfdWeyTWQg7HhI
# DATA fjDImXsxj9VePT8oDuMRbO1wQJUb+0huaU8vozPECptEFLCAFOIRumAxA5VlJG1yYPDNm1bN1SZOvqk9KXzZ2sg7epmzAC7MAtDc
# DATA su0H/ufCQXSVg/5Fj/kbDflbjviXPuBLfcwl3qaXXYvmcxncslyKvUjm6Kl4pJjC7SW9/L49zoZpn2K5z+smaHQx9mkay4gRR8Nw
# DATA zAmX16KPknMDVDtBXcJSi0YmyX5NHnGl3ntGnC3dEFvGOacqhUfZMcPrZMAHEETcZYfaMKAiSBFLr4sDP3j5o1FyKKcjumpzKbBR
# DATA 44iLup/MJmB/MYMqbscDZBWsOwat0HjEuCkYC6KBwHguc4ZAgZxGyXL4lOOYOY6Z45hdIsdsw5FmoynPBvbx1Zn4Z7Hwz2ngO5CZ
# DATA A5k5kJkDmTmQmQOZOZCZA5k5kJkDmTmQmQOZOZCZA5k5kJkDmTmQmQOZOZCZA5k5kJkDmTmQmQOZOZCZA5k5kJkDmV0bkFmlWQsa
# DATA lbOCzHq9sFd+ikBmuRXnbTlmdcqTcq1frzcPqq3aW/V5BFklqnd6izlZ9ikra/2g2eDPVUDG1OcaZSx/bjY9n3K4WisP/Wa5SP+q
# DATA z77+PAf1opzv9irLoF6V5kIUKgFFoVz51G+UPd8Hgs2r+OWpD7dx8zR8WCMIG52lbwrqCzg0vxGAS+ZVK8VWzfPrNUDQ/IAyzq8y
# DATA +a3WOuV1nWq9vZxWZkHUipgOhBDolxrttZaAzCguGciMImVAZoJjy1pArdprVDbO3/qSV1XKjexVVd+/xFdVhcgmr6rUG5f4qqBi
# DATA p6pZvsRX1RlFp1NVveAM3Aoqx12ahspJ72hB5WqVerXZzUPl5hFyS6FykR81ukEGlQu69ahZNVC5Tr0TdSyoXJXe26xfOlROdhcW
# DATA ZZlBD3NVnkF4enXK2C5NMf/sZ+ahcG9G1JnHYWGR/lZbRn+D/7NxcFioi/9ThTwMN4O8lRrr3Jp6epYFOr9AYpv3unwWPJuqZHLh
# DATA sLjFCtfXj9tN6sC6eafXdnaYx+5aLFWtBsNZWbXGnluIc35adInWoWPMOcacY8w5xpxjzDnGnGPMOcacY8w5xpxjzDnG3HPGmENd
# DATA iKc0w5+E0GKnCnbLYOf2bn9m5iTjdI/rifRSfH4ZVz+yWr40/L3bptnHvZ0f8qOq4e5+prh0WrkIYqhy5osRR2PuqsW4vPW5vLo7
# DATA k7XnPTugnwruDpcyBB5z6WRJx7636O/+1A9e9ANER4d2WwJoz2i+iEI1MWO5WVagHUVRNwXvTj8DSJ7IEKRGe6kXHUoHMpZTeSL2
# DATA RZf4BGMuOchonGLc02b9BC+WrJLFpx2e0O2WZPFhZycsHBRiKoTwRWVoH+z+dCemplF+pV5+yd8tlLHpi1s91p/2hnu3d4a39/xa
# DATA rfzKhzfeoyrJRyw5VGSQMnw4n3qDhOasw5v18u5PKrVdmoF1Wc9qp1L48EYZd/Nj+pnhT+jGxZtuZTVHshw1YCflWKuqA+fRHsdv
# DATA B6ln1OC/f/HPyNj0Fq68uLesMHfil/OF+IofvFTWucmh3vp8t/RJEo/oWQYXSqTVxxeXvLIXj+K0r0RR/UAXJk7LisNFAIg/G0Fl
# DATA QnAAeJ6hhztzFaaoa8WuXS2o8XA9MtmyS5G8xQVOJVHUswp6/pV1JiO3PDSeLJzPMA6SMaQOHWvlDC1uoUPWbEVd6cy8iwLX56FL
# DATA 08foZ6w4StgPdJj6IRpwEZbBNOqDaE4pwilFrFeKsI4pOr0IpxextV7ESp3SS9GRuDebZg2Ad21pTU8Z2Y2oxHWUMboKHXsxVkTG
# DATA fSJWzJxyPS5luvX6ftN5mQtG6L3cekktmCvh+hV69GrAZUX6KU6WMw/JCHvvqJH3NCV9E4yJUnYlU9KvlZdJ6VdtKf1GpWxr6fvB
# DATA ail9y6BB9DniNDGhWRVXq7ycfu5mK9/sIBbU8jlmt6tlbX+s1tWvcTxrwel31jnM+pIwF7T39QFGSjcfRLytjGJhBqHl0K3yi8qZ
# DATA jAmFSQOnKV9u2vExnwm5cno3G894KJQJyG3r8lyBXMxr72Pc5BZvvzW7ejkvlYOPHg20E+omcm/O/5ThPbNyWUlHkJ5MYQKeXiTC
# DATA O/DvidSNMla0JW8rZxiNmS5N6Cy7P9fJsxkE4Y/cLUqAl6owa89Acob1NBhuwGIOmkGwSoMmLzpjU8EW+V/LOWGSgbn5A0ZCvULB
# DATA vi09BNkQsFP5Bk+/uEXewnDzEjcvOWVekrM/3dTETU1On3E8UYk7jPGo4DoSyJxBpnL3hpmICPCANZ9MW6PSC1MWuYLgFGuOGRGq
# DATA giinDUNxXBohNC3WMD+5mEMvYJuNjf0WHq1tgAlf8wMRnouEMAtXKdo3JYYqdGqmNMzoouxJP50hmvv82yw9ojF3xEwvSqB0FgUF
# DATA IZLpkR5oGUjP3UX6SAc67ifTZH8SjnmoHkcwpJW8bzxh6TFJYn7Ym4aMVX43mYiyrhrr5uGmgki2LD9JrZgjFg6NOzL0bYcKg4xt
# DATA gqpjE989VqcOgSKHPtwd4acJVqIf2nhReMhBGGCpNfj21sU+7rJVtzby88ajpMAgBQQinBqCMFT8pwb03GFBOIW/0JrEmbKesGzz
# DATA 2nuqWNrosoVPYPXaodTfNWm6gx32owTk1vlkiZmQ58YuqCqaikxm4T2499Wbka9ktvVB8FXIBskC/gHAXkQea8kdlm2DUVNAJRpJ
# DATA UsC8g/c2maUqP1TAMeXDnYMk7rIkNau0AaAgWUoDVMLE2CGk1sZ80o13pyyf0nOs/1ZoIsoBLpMyHWcsqOeEq5OezMKgQzccJl1p
# DATA 3Cg8vmzKytOH55JeDz51XXZaw1rKsOCNZ22yUKznWH+OG2HYhQXkTbgOS2WlsYvhxfxKDyR2GnTI0k6pTa5L4gOgwRXca4pBxEoi
# DATA CGXyQuoZYmh7UXdHaR3T873ZYHCkeCsqpuzGSbmiSrqHOVIhKwtKn3DYT5Q6InWQ2AlKRTzpox1KgaGPn0fUimH67NnTjhbmbOmN
# DATA 1aCd6fxMm87bssKesDq0ved/PSzsIUYCDbtko0rq+3pa2PVRk34qJFVPI0hk+/41y+sioWJ5heyLZorNK44vRYop9xureaNQeRca
# DATA GUFSI1Ixa5KB7Q6NxroTu/0ea5cIV4ymKqxPLJMmeh/9jnveiDPLGb0HJLNHsMuFRkb1JrtXZiawaWV3egILL4YU2ZG66WYyWNU8
# DATA xV6GnYvqy1OLcJmDcS0mBK5YQ3Je0B+HBcYyxOMJanQamWYmCs6hma7KNhsy7Ie4i+zcnLeVbG6IFtta6Gxp8xRScmrGouTawF1Y
# DATA Z1uw9Z41Ky/Dmh1GbSV+bVPN/pfjr4//tXjyd8ffM2Xsm+Pvjv/AdDH6dPKfT744/somjJ18iSuLgLP/E5ePf08Pf82Isq89+vIV
# DATA XfyGLn8HMtnx7z2+50/MOPtHue/kdwpk9hVIavSCL+nf3ymQGcfnK8Tp5O/BQGPe2R+Ov6cf6P4/O7bZ02LLSiNHw9Pi67xkZcib
# DATA WAeiOZyoi/PkLaHgpmj1iCO18p9BZZEZ8uI9Sg7YyxNOMq+SRUJE81iLMntrPhoOZ2bbtFlHcdU0syUFc3lEM/GppAsvV9fnb5cd
# DATA BObu+1FKI1BHBmwupAtGm4l7SfT84VqRhT+mFjiw2UaFd+FcszuepXeezQxMDeBFYwjpzAZM4Wgf4W+cplDuOVBPJIJi59y99zO6
# DATA XzTNC5pTofe7GIgJ2z8HgBd7dHGwwDPbsGautnEWm92TopttmBTHOXPWwFmtAY01O5sR8Fw4ta7QALiM8X+j4X+70f8KB3+pnws5
# DATA YaHOnkgLugyy2UIimW5GWZUuRguMM1lW9qh6oqa+JKCngvfWw4f3HhTUwVK1Mswlw3tGJ2Q/8MoOJwMjNJwSGU1pospSex50nuox
# DATA d1O8makKHuU1lMHyBgBSFneAOcuMgDzgbDyJuvCN5I0C2xgocDNFZ+HBwBh1lHnAVgE4VGIeCnKK45/SazK6GTtV0qOUj1Kqe9qO
# DATA b+b4Zo5vdql8s83Gmo0mPlsZyFdr8Z/F4L8we99hzxz2zGHPHPbMYc8c9sxhzxz2zGHPHPbMYc8c9sxhzxz2zGHPHPbMYc8c9sxh
# DATA zxz2zGHPHPbMYc8c9sxhzxz2zGHPHPbs+mDPWrVWvX5W7Fm11+i1nyLs2cL680boM85clXlMCRPaVq2SOyzm1yv5XK8Ky0myvZnL
# DATA uG4zCqLeHL6p2gwCQXXN45tqksVWPOTdEg9hX2XxqM4fWqtk0ajNY+uW8cLqFi/MbzUNgypHSPtxrdv0G9XFmtOsUdVp9qXOWckL
# DATA 6+1WJ1zKT1uXvIqQ0i4peRWL5rVx8uihC0teVRhfl5S8qnp6q+TRQ+dKXrVSuRaNpFptXl4jqdb9czSSarN87kZiJ+/CG0kueVs3
# DATA EiTvvI3ETt6FN5Jc8rZuJEjeeRtJ4DevRSMJqrXLayQUi3M0kqBRP3cjsZN34Y0kl7ytGwmSd95GYifvwhtJLnlbNxIk72yNxAa2
# DATA lpteLQgOavV+tVU7KNbqw6Lfqnu1+kH1NIDq6kZwFhomW7qGhslGs0XDrLbrlWZwFhpmOQp7vkXDrNajZs3QMNudTrfbsWiYfiA/
# DATA Xy4NU23mldmd5exRy26Gj8kTdjLRbadai9fYl2ybyIWK+eviPfNbFRaXzJq8ZFZqYquMLJrlQlUL5mtDrvPqWf4xPQtcvtkwu5tm
# DATA k/uTcJhbozstueqZJcvzizfolfqFPF+8O/MirtohKS/ypYjEFbAQCJYaFlGfqtrllwtarRY8MNvBO9ljtCRV7DZc8D0vbhdayf10
# DATA tE5H63S0TkfrdLROR+t0tE5H63S0TkfrdLROR+t0tM4LoHUuojn347YCKGJ1DqangmNqBhVduemXa82gUb+Vm7Oox/jwMB7TiEMy
# DATA zGdjXHnRx5OV2i3FxnxdHWOHfsBo2h8cGc4VIxIpJlSv3sD+/p0KYxHfjF8VpOI7OGcup5THg1nqQbDZUy/iZ1WUVj1/x6sEPzFv
# DATA y4R2ZF5KeXAQMapzh+LwU6zx7y4LyWYZWudMnSCME4TJCcIsHjp26jBOHebs6jArlZQvUzVGd9aQg5D2guJiJQdstOGdN5aEzPXR
# DATA MbsKoKEMlQz6kIGMVTj46ikgQf1krptPc8g2uBGWggR9iyPIN5X1nQYnuJomaIZzsATVZ4TNgiVjDIo6Cd7O38avngZEtIIzSbGv
# DATA mdQEp6elskUyxNpADwCvqJgEO++eHl/9nImsuWDFdLNM3zCm2g7idgqhREiOZHYLdV3jODqtumSBZODJ7JKJeuO0mNfXxHol5M90
# DATA AXrKxOOhKuSnHvq3jPRnLMTI9H7omaiOCcuDm0fXyOvANuAiDYc8B+DlGRaEUXPNDk2qWC2aoSbYG0nTm4J32KfKR8bhZD+yQlO5
# DATA 2+tRX9ueTeDbwHM0uZpEUGiKp1rgR/mrZeaRsiw3KzFRlToSA5l1MO16VvLuJkN2i1HXV1BiPaOu0X/KRJfUZK4rT4QTpYuU2TIZ
# DATA ZHZI8ZpN2LeqxIc2oAY+a0oxjnniJgIrJgLO5n8ubP5tSSfXRSnS3imxHnnyZswjpqgl8no0ROJGrNpDbWsYrWWfPDl5yadLXe00
# DATA dem5PR6XAT5ZFNC8aPjJMh3SpQCUXNnpLTFSkZcB/t6APa9NhKV3sKrn2jteFdPaGBpbyn0r8h/jKmMWHARIRDQ+w6mUuTI3N8Fh
# DATA Psim3Rqv+NbDd98peHcfPCiocVjaCw8LSssdEEuZF4nQ4hgqoaFWUmWlRioFI/sZp9m8QYPtuIHHUwzba4iKD6QzkA1v62GRd6xI
# DATA qEqsU3QHSqAjJY/KseMEUcK6EWh+0agDRdBRRPFTeqwFqr1UXft6mU3kWfOqrGvRnPkO5JSoa8FZsaZ1tBVMkQ1udcAwEn+GwEhh
# DATA 9ov2PRvQkyMlialiWfLuaU4NYs6rY7ojC71eGA9mk3U0y/sSDBauVvEsnyML3O6vnQ3ubPClNriqJM4T7zzxOetupfF+ffTbuU5j
# DATA pM5wzqEnnkLjgRdfTZxi417Cg2RefFy70OfpZ7MxcIIl7+fYI35kEC10R3fWgYjMEGOxkTY2/nYmGrO9s7GQe6ZbIM0TX2+/rA2/
# DATA BzjmzQ0b+hWpAmDLjEP1BS/fNFbiVHrv6QQfRZgbr+qIs57sjUlCYzA17P7SG34mY3oP1OYVt3wAkw2pFC1uFpvGrTfxzpv6/TIY
# DATA zUdDGarKgDMWD7+pe/s1tTmRa3DBw7DSo74/oTJj7CdVtWmX71RjRMGTwbigpbbBuQOmOO1LuF0VrRXxeDccUZ3q2ragicydTAJ/
# DATA 7neJgm26GfuLSnQSQbybFw+05XV6RH4eT6YzKKqzlLgVB1XAbOZxbWVJee5TJsnAROb9MSuqmBuokkdTVkkf8+BJGTQY6KqeWvG5
# DATA qQrqpqp0K7j067HfD7Sdl+W9mHxhd0iDvp7lZGwfrSSuSO1pP5kNutwuxZwdwfLDxnNMrURdXQq45LF9SRbwIDkachBkn4NnHUIc
# DATA 3pKhB4v+k6TNA6eSmJ+NmIWoQloHBB8lh0qvXJvO4bSvo//BhOXsqd57LG4izm5eb9F+Y3Y6kzVOwYTa24xeijo7vgc/MCM1s3GB
# DATA hAJkUd/OEyOQ6kdwsNNwHo30vV3FeszWBtcl5l1xRav0hCKeD7+6ce8rzzoiptczMq5CPxqMVX8mC55WX8Qy+DRQJjmowjgKH6GE
# DATA pcdE3cOaZTca4gX2DEuBFSgUmQ8yFh6twJ6aKTvGBp+b9U/Uz3i4IUP82bLtP//8o88/HN144QfP+n+U9dHgY3QY8WgGqOr46MLf
# DATA gbXLeq32A7VuPPevXw6Cyg/K2X8/KPt+o1z/gVe+igyYoc3R63/wfP73ox/96P5MCBEd6kDiLo8zqBQ3Ut6LXGTsR1ZBvLvvvE29
# DATA Bi9zUvtOBl1ewqcHShTWCyKVQrbtPh+20d8/IftQf07SF3j0Qqc/iNueunyPvupbJubBdNZW/hl9BUeyMBzo7zMyXV544YP7d+7d
# DATA e/0+NlDfuHHjBT5j84LaYNmTfdXsbNqhyWQ3eqmX3tjl3Yw4GXIDDL6b1CveBNX3ZmcQ0wzmxq0XZKt1Ly0hH+Dme3A06uzgoYJ3
# DATA g+brzRvWDtQb7BQqIvRills3dne1f6kUPY6nO/7urRfm933mo8bnyD5WD9EbqHc8HPGbs4CiDnKr4P1CRWb5uz8qvOB53mdTOUXy
# DATA ks/bHQrD8PGrsx72Pvr1arNWeERW5oN4fxQOXrrx4O03//btd965UUin3Th56Rc36DoNDzcKN8bxGP+o7x99vquyR21MjSYTGnp+
# DATA 9Su9UTXlAO0LvFguG19XZ4nsId7LndbSz3cxFkwTdaxC5b+OBj/4ChfUEb8EB6Pw+h/K4aFSnD4Ie9HbZBft45ACbi8hv+5iJXsX
# DATA d85d8172yssu3+bTNkvToK+ouB7CkNlR8Z1/I92fndqaD8r7/AVU4hdeoCk03JQfM91oJx6lYxqFP5ZC58n/7ksoYmQBr6DjEmwA
# DATA /lBiayLFFGrnRvHGLn4YRKMdeZASEvgVXMOTk6iE/QS8jXhncuMXd4r/Y1j8ZbnY+rh086X/UPzoxRv5F+K/SYip3M+RsNdR/Ds3
# DATA 3h4d4LSP1ZPwMzd2+Rk1EO9xS88lZlcnQm7hyrJDNX/6MU7qUkxr3k89bOhV/6yPA4frRY87ZOumMpFUMYC9OemiN0B/VOLdDzvq
# DATA nag6H2N/9c7ubi5PU4rpNBx1UBX58YKH0wMmO9XVXap2nr9R7qiprsKYRhMVO319T8fzF+WP5Ad9I/Z8y018KPHG210qlhvq8Wh0
# DATA EE+S0VDtDbfvo+lcL96nez/7fFeuvD46kCNBdlLnK0FY7FEN+Oizeu1zutnEYldXGitrrJfPZY/1y65qPOfJJJyGlgMu/BWTdek0
# DATA 4pGdA9krFouR7y/g6C1H8gbZeXhaguELk/kLj8vluUt7N9SeFbmWvW95sn42SmdjDFc0u7CiqRKF//i058eUMukpeMfgDr2m4Pm7
# DATA 84lZ3lo//shqth/9lJ7EqdXTYqYz3K4+9JwVM87yEg2P0airDqCa9job7qCQcUuJJhvUvfE5P5Q91iEoe/hplHwlqG/QfF+3orGs
# DATA Cf8Ya0twbHhDxfF6Lek8wuka/EOVjx6cHPH0qSDz5Q7XR5xkQMGhUxaYHpn+JRUkdmBR36toebBlMKdlep9aJLol9DO4pPTMHz5o
# DATA lgzFdDHth9h/Jc3V9H57FNlRxBfFkaVMl9LDCLZLODl6jYUFk8kRC9vFj/du0ItHYWeGA+VmJEfnTVPVrr45y0AqtY+VFcO9qrll
# DATA 17vp3bBrmnlE+8wTdCdJWgIhbEeHU8CV9z/+4P77773zn7xfybe791+/81B/ef1/uPtOwSsnQHqYMDl19HOvy6Flr6Du6VAiT80t
# DATA Cof52ijX1ECJdlj6hApuR1WZF7lpZi+Z2gnnjFY8tT3LSixRge38Incb/rvR5VqC7lKewqeiuHfx0eR6Kcv1PRz2gnVZwl81GpD6
# DATA 0ePCYtDFoqoSHLrur17C0+Ybv82Y0/JymmYXu5NkvHcHFteycFO9REP26d4oofccFjHzjQGSSSUUKrkiSu4G92imIHeXBohYUhXB
# DATA k9rm1aHoVoPvMFP0gI+f8UUZ2PlgPyrAWTCdTaKPZQvl3sPJTB281h/F+tyrlguybsrXd/MFabUYVajaiIKfaryTv32z4UqHOdcD
# DATA rmyhm3WTbIl5MfvEpnYvKfaFsujn66NV/dgok0wPp9Ow07fj+tFiqS37b9M899dmujqZlzewN8/vD7uf+YVALAO2oWF3jqY76puy
# DATA k1/aIm+tSaZEaiF7WQ4ge4n5tYctH4O57oGibTJ2MRprimgylPKhYawT5YvHk2zas55+7fWfv/ezd945teToSZolLXsyK69AF9cb
# DATA EHDYVTMAjEQ7qhrzpAg9t55hl+5M9tmrf49/UUUnt+Es38eh+p3mAEVldFOa9N4Lq2KseoZN+KVP0G2wxdSD/A8eTVUkch02n9vY
# DATA ySYzuK+k4lPw5BtPMJQ1+xgYTu91/gdCrCagH6sR/+Zrr3o87UwZDaq6WtthXfLex6Adeozu8bB7aQQvZcej8Skck1EzZ4g8YOf+
# DATA 65iF3XgvwT7urEZ2jA+9zdd78WQYdW+gjKiiffwxzIGPyX7b8258/DFK7OOPb0ikpfiuqStxglPsw+gy3H6b+f+qZd+vBXP+Pzzg
# DATA /H9X8d+Pf3hzlk5utuPRTTIdvPHRtJ+Mqi/86Ec/YuEO4dVi8UUWxrDGgBVfLFck40hDb/UGrvvajPJ4tjUYULewxiv4/7P37stt
# DATA XOm96P6bT9HyeKcbEtDgTbIMDaxQEm0z1oWbpOxMKA4KJJokRiCAQQOiGBopXzKZ2duumTOpqVOnUpVkT+3zALLGiuXrvAL1CvtJ
# DATA zvou674aADX2JKd2nIyI7l69el2/9V1/H5gprizLK/Bpkr8PmznoBuVlG/DBBoYS8OX1iWRBVJeHo2G7o65QhlBXeadYCynGQykk
# DATA mwNTH+nqJ4eHA0qGp26I/WYpL7H1o0FHNJ6IqOyCuIdyoKAxaEeJSJAf0bDT6akPUj4hxHivmLQOuGsh/kS7JzhFamKQaQeLyiD7
# DATA WcamQBgbEkBznDf53fv9g0Gzlb0LwAfyw35b1BElholOLnAoS4SYlGvNEVHaQEdkMX4VYXxgSuV7dPgbihsUeLCEobxBIRQcRGN0
# DATA qIpLsj4SMvqoNmUNADj81EmSoW8MITBmKGUprFpKuvQobeeN/OQI/GUSg6/EbsZn/3z2LDr74uzJ2R/Pnr/48MUnZ0/F72dn30Qv
# DATA /l78+PLs6+jFL8+evfhA3PsievHh2fOzb0SR786+FsXhwYdnX734+MWvxSN8+2u4rEUgRwBnTy3g45GbQ3GP6REw9Qld5MwDojzb
# DATA 6JmcH5pO61Jfsl+kE8kE60Hj3Bod9XP5LOuCnbPRzPfabeJPwOUMztr6ohTWSCfTKqNwjOhOLPAePQTy0VdSbqrFXMFaiNbXrR4F
# DATA +AdHxISPCNESmmVPOJjmj0GCrKP0WCR6Qk17h2IFJCyEQjO7vaREy6JULKfCKAYf73dGgETjfQbclN2v6FI9MC9gIjIJWkXzbOp8
# DATA RBkc0AuCuRASmt0TJfI39luGRG+NJ4v1G7dMsf7W2sbqza17Gz+xm+yJ2VY/zK/Z7wV5cH4X08QH3vXeoc7CzktxAec4KCVv7kZd
# DATA 3IP4kDc42ZZZQaXU4qCdYkQ2UEEtFSi8k+s1rTzbsa4qO6fz5SsLY+N56fqDtHSJb+ycLpavLIEcZH7aIAv/6+wrsf3/TWzyj4BA
# DATA fC52/DeCBHwbnX2GlODsj4IkfCceficKAjV4Uhb3xJ0PxL0n0dlzKPGx+P1cqbGRFJKisANwKIkcBHFQKY/IBhwfcveCyswYShbp
# DATA HN0lV7wdg8doXqtWgfbwuKoKYKtXm/12VXwr3gmP8/zleW8Y/q+zz4H0CSr3BIifIIjUPdFTMSZIMkX/n8MzIIi/wsH4BsZLXJ59
# DATA e/atIInPlK5biKmoB7a0peXY0mcvRD+usw4ai5fgenHa/EBrnsPsPIcPw/efQjOfzNp8TeLpLHjxmxcfAVlXk8c6AkODjdoX0mBj
# DATA Q0393hAxevCvJ5yLftIDXgSWxUfNobN7rCq3r9Z2zOrkaJ2QAG/qakNT+dIT+aUh2kusH3dLbv+0unOplIjNWNV7L238XUXcvViq
# DATA Xo9Z2eupx6lCcOPrAqjTASqTxeiexikI9mkaj8kDWD/CV7YXd+RKEqNWmtJ1t781a2vT4sHIj4peOxG+B5v5xW/PvilrCiB3O+78
# DATA J6LwE6hIFBOU4ewp0ACmD6JyOdZfv/hUrLDvYHnCyhXXvzFGlYAMQzuZ+rqwAztZ9tscQniz3eWFOnkQpuwFHJCvxdYSUx5hp75g
# DATA Zke0+MWngssxW8yKKDY0ALKhSe3oaYjMUbfOR+nOtfXVtE7uLncFqC6pAKdQYiwNV2jPEkVgM+LC5BmAtxSBhbUsliXcR/OHKIZ/
# DATA 63WfQu/Lh1w49w+l31M3XnwcmLVvX3wsxgSXMRxLn+Pa+pT2bfj8wtPpmvVMLGMxYM9oIKFqb8m++DSiEnBTrQSebmx2aLaFlJoM
# DATA ew+zrj2/xQZsQS4epJOvBVUwq3RZemr5x0DZRc9W1tcqejPOsCC4R0m8sr7eWL+3sVVfml+Yf9DdWL1zd+W9lXdXG+srd1dvN+5v
# DATA 3K5zGhvkjo+bj7LaEuA+dGNrF8b6TdGYxta9d1bvorECO0Gs+NrdrdWNuyu3G3/13lZjc/XmxuoWFmH5N8WijcPscbIE3Ltd/4Pu
# DATA 1sb9za3G+sa9v/5JfeFB987Kxt/cWLnbuL361srNnzRur919p7F6d+XG7dVbdcSaRUMNzRZIri4XFpoh1NWzBhnkG4a2lQwaHt6g
# DATA MmSuQlxduXx56bI3Rf9KtFMTG1qaLz6hFSZWsKgLHtL79qToD8jWk0MwqvNm6QVzhNtqMQGzuDiBGxQrCg5E0WRgEr4SC+db0e5n
# DATA QHO+efEbZgb5yROpawkwftxew8SXaAt9zWY1Tse+sVwVnuQigLOxvWPx52D6Dpu90YS9p+DpJhmydfO2xVs7CGaH7xWSfOnW2mBj
# DATA W2LY1vpZNsiFjPMoGwzaQqaPY60LIRRJVH1Iy20PPIvbexRYgPgVymdW0tBoNwMHYtKCIJMC6uC6O2rg9OqP3F36zh2woimGlCqA
# DATA E1m8E9sSD7cbtWvq4oJf1ju5vkAiK84lsXIEzXlGS/63Z79Dygq3gNYCKf4cVBFiKwgGBCqtyNIvfm2Raus4xkmgNuBdHr/cHwfu
# DATA 8WY2BBN6HhiMnNYSr0TeTLJC/1yOkGn8FvmaL6FxwD04h8q33CH4I67ZDwDYTNhHYsML/kIccPCSqA5OKxiwZ3pKwuPObh3FbZtl
# DATA 5Pko+Eq05dd0bnAjvG7RCexOALPishElWDkLnqDWBY1XG1B3VUFBxzwhXi3qutIoJmG6sR3fWtlaubGyuQqnUbxTSuW7plEmeSc7
# DATA QZ1dOfK0j873lHWVZ1w+Ch60Yq5gmX6NMwekG4nhM2JAgEeDm5qXpgkVnKUgnV9EVsM1b8XtkD+VuKwED5QiDQIJtATmH2mKtU3h
# DATA jvK7whlxdgHe5iroDgTiZOZu2CB3ElGuneOAgHbO8Wogm5M2SktjM1jasuJv3RXdM7Yv9IUUSoKbRss+9Coxys++Z0tpm5A8PQMr
# DATA Dm/hjinsEhoPO22E/xGjjz/l1FAAFtzBBsvWU8tW6CV5MJUcNSa+RmrMcehjYNwEVVziDhv6dMWltEMiNsh/sj32ocV2CGo3OVwY
# DATA 7cM0AbIqozviPnYmXltfoQpAEH2r09ttdtbWH12RN51Wi86pNSxelyPG3L26LZvkDzyvcIAq54BeVjJCUoJSCYdDLi9TsYwCDBRJ
# DATA R13BdCcXZUVkGwAfLzjSeP+gwhiLm7SLa0JFQrEySO/i8GGFRPJDUowJOeErVJo/Dx4P+IBOgWuSj3qKJPZTFO9MChGRfuKZoVUz
# DATA DgRr28sRCR0SPAIvf0JDA8VQ/Bb416LToYC6GeeAbJZJabnZL01o7caKclRADdszkAWNgyuNzn5HJ+9TbPqv8MGX3NcveFa/xJlA
# DATA +eUmSBiqX3dXt967t/GOwy+Fhlim6+hxf/k6R+fKhIuXwHeWGMc9YqEb5onnMPbMFOd4XHlf0jyLbzCBiKyS9wYx6IUvoX9sbc7z
# DATA GjodW9RbaQUDrLbv1YqlifT5dIDn/h8jlMNJPH2mDLmm66elslFSFHJSH6DM+zx6Z/Un9XdXbt9flXoSccPx1EFJQOW/NoUC0ldC
# DATA DD3m1wXBIOhsJGqY0I1gy79FI9vnyGx9R1qJD1FQN4Qr1s2SNgcEry/jGYQSdHWVvSFyZ7mN2fKKbunEAXbEVPHzf7DYh9pSGlpj
# DATA vvCu0wHx9i+U4C096kXLTMOpjKnQBtW5iX7Rlvc2C9+2a7shyQKTC8P4BZK4X0odkUfHiB5Dn76jrotO/SYg1eptC5ayRn7YXLx8
# DATA xexNq30A0Yx16SGQcpGS9rI17MJoCYsHu2E7IGyyvcNR9yFsMmSjO82j3VazJi16mIvBiDsolaPd2NWnU4tSilFOsD6rX/z8MHtM
# DATA v5SthiJRG9ARcaRqz10W3nu9oe/Vy1azDiUrIZLXJ74Vdbbg1Aw9AXswntF9MFnDC+ISTrC+tiRuvr0iRm7z/p1NTXVBy9i3rNwz
# DATA RIiQBo1qLunGYDNnUoDgotFGcrSe4EJ/SnuUFpTYCOqwJlMsdLdq9gOiIciH2Fo+pUtxFMWXqIWX0OHfaaWck0eIRtCgqdHjXqZT
# DATA pAvG7pii46ZPEzqIS0ZKyReD3jGygl7bTS+GEqlN0BHa5LoLTSViHpqVffR9LUVR4sxOCdz3esfFhhJpBkA2Hpod5GgKZ04Sqe8M
# DATA HgaPC1Ybv/gFnCAfC6r1jUFuMSljHUewGrJDoBU4tBTlA17W4q5HLGCBSztHsC//5LaSOTRqJSj6J63CIvWK0TscRmSwZd8kVWDQ
# DATA K3Hea2/xlOKwU3C7YC/hYebelK7eubrDvI1VUHErasmi2olWrcl1UDuwibFUgKHLhzSydqxK0PkAVFrujr7ffdiFaH0F+8pvxE5w
# DATA Eff7x3V3iRnLC1XtcjLsGYBbcgboLHeVJjho8qSj/eWPYyk8PNgzjtGHV1A2NLpS3P27CHcCj7gBNA6xPd3yfIhlcvgK5I4YJG0i
# DATA mG2k3oDWgPE0WNG2nF5EmIt3SqVwlUZ3nRVS0vJa8E08CqSiAFqwbYaM8LDBOttvi5YN0IWXq96h6E/4KpJ96a6hg+e4SdwHbpY1
# DATA E+qdolU54V2DJHbb+8QSGAMxy5vuaICOY5uziMRkiMO0NCiE0Ee2KekI9Z7KYx+yVrxjUVf5Aq0jWByoCtroUf5Al4ewu41xvLgE
# DATA KgN+wVm7s22o/5cPVCbJfy8o1x8EUyxE5Rf/oKkYqSoFMUdZWXBnQhwF1tSj40gDFYUk1tkWsfrWKWibQJja40FpB5GZJL25m/c6
# DATA kE/NGCB+U9VbhRtzMx0SgiPvdR5hpqC8Mcg6zWH7UdYY9sw4KWAErLJoUvVDrSyWvqK4lQn8/CfMEGsHQGLin4KFFUcWFRlgvUdh
# DATA /OwPcO6Q1PIEx/upYUaUnZWbBomVfxxObzAeXb8RdQtpHWX8D4GcFjfYZtPtsZrjFdDNRsNBE4AkaCVIjYTgaxWWDKAIwfhr2wyg
# DATA CR50IcSX8ih1mifZII8gk2vU3B8Cjnmviwlk0U/0GoO1UBA6oa2oDylLTcjBRtM3eWLK99KT5lHHPEr1A7pPYSGVwvcKn4vHO/4i
# DATA 1sg61Ujp1d2NUDjFAd/ToH6Vv2bvS2MitBhorCzUJeIMTand8xDk2cdQENFQJ3xb0Kerdvw29kvLo7DhTmOJnhTXotOx1oRIm8O9
# DATA zUkmB7sV6J3qjiw/LuRsnyBH+xx3J3C1ys1d6vyQ24Bt8gt2FPkG1AxPlZGHDRRPC+gtWdpIfP8cdW6ktkRa/MxSRNieMHqyQnZR
# DATA Bi2SO8+TI5krC4soxuFJ5SadnHOW5MDnW+gIx0ZGP4oY1ZZwmRhoqN2toLOrGl7G9hLy/CMCUep1Wgq1CZfTnHumTnPCDgopwNSj
# DATA 2uHvQaH84iPZgIonW1L0veQn5FfZhVrvXx5RLCQHL8BubsdqzMGepikn94q+ZpUCXhN4Q/0x2ytCow4ofgT9I5aWZh8N69gpHgup
# DATA ajBoqeSJnBboTysv+kLyQ5wT3DbZJq0ktJRrPqdVmyE6US5jxW6jvwnCWFhsXrGydIqjRuGQKS9liUSt9pb9ZbcTsnyQmzEfhsVe
# DATA WQIlFfoSPXHH6zxCsN/JGSRfey5Vy1G7gfmXxNmAON5ZIoM0jEDOjsYaYBOSUh/LuQPVP4hDprXpFE+wfWbmylEDwBSkemeMgwLF
# DATA CnRSvxM9/gxNH2Q0eiLdVCOffXrqa6NkQlB78arNPYMQgFGfZKWVywUC+AslAXN36HeDS8d+HF48ugyOlNzafpODypR13X1DDJYN
# DATA pmBJGeuDr2QEtE0w2qMjUydkjiSSVqNptjFeFpxGOmdvMfv8AMBhU4zcoWA1dT1mIwftoyb6UBczWEbzuLgjIcpK2JI4ef2+xKgD
# DATA tmGzG41YOSOPWyS6tpeAJOhmmyl3jzvddnwUbUa6Z3auOGIKlp0ducR/tOx1weKRw7rnB0b0kLFDFADAEvrf2R8i3bT+vtSC3713
# DATA a7WxubWytariYdZWN3HHMhFFeCA4Ybkxul+oZC8irlOmh/I22amAY60l9iifNIfierDs08pG5ZovjTgxDpc5aucAVm1HhZGqLw8b
# DATA GPl9JZA4dINjlWAgHXsMt0qCwqhoPNMO4g8dqfWDna/jCPxFNN977bXXtESsRtkMEN/ICEWCkYOzR+3eKI/W7qy8tVqORjklRgB/
# DATA wOPMSBfdHbLuT2yWPqBhGjUS0l3081Fv2Ix+JpYEHOw4kccYFz7IxNCOMow+byNqEWTvarEUi2EZo74ON+dgRCIBZWfnoTvhjr1H
# DATA pXxmlzS1g/ZgoiQ9uwQoD1J8S0wmt6xogrBc2ZPZlA9tp9ltELAk6JUbzM0n1LUyjTLE/O8dtjENvOHKyZgjTBBadVjSUnHAF4aK
# DATA skFV4gNTrUDSg841IT2oVMir2IawCgxSc9wGnDac0+PmoKX1CWD7LVYJk1odg024O5PKeYzHP6ILhqnw+ZqsoxQp9kQaeSPk0p4J
# DATA 4fNj8oxxtEToJ6LV478u8Cl0LL482BIJy4KQCyHFCTpMyZ6BCOfvAyzW+w9eDUDDmd7zlnMJqRahXc/PviArNiihBEeNhqSPA0PB
# DATA AgsI3hhBEuraIwpMxnzvaqr4ZmHv+bnd/5CX+qXkeu1BSj9LpwtlCvajt2fptHT/JGekD9F8Ee4qmZn8/sm11dAdtZeb11fvDfY3
# DATA tI8If1Dc915ydNxqSrMaFMnMY46U7fQb4L4ZuwSd1siAzx4zkaC5gttNwKNByPH9BEHBLLf0VBxJEAe1Pb8TXYyWS9u1ZYdNg4q9
# DATA UYE9QU8m9u/37BUBYvYTXMI83RxvpHoGeqPPSZvEHQffj0kWyGuktwdK8W+KYogl9QvaTJYX8ues2H9OAemk8ZUrS2NB5/b2MZ9w
# DATA YXEENpwX7GUYeEdm2XGL8v0V842y9wVtTXLXqVHI8FnB3ANmC5mSWXUyNpF4Zrt2dk/cr7Cz5IQdoIOCbZs7wO9pfwjlqmk1w/k+
# DATA Gv7E0FiFlOTqvupuXHfk9KCco5NmW72pcKty0TFpQo3JmP1b/K5yO4JhkPfUCBiF/C4ZfsjeKg196Rx+KZZ3A8Vq/wPqED+k2EyH
# DATA PnkGnGcqntClXJRbAdqLCTqs7Qd3Nom9Aqhie/NYD8n2zZwYOa0JnogKKgYNvbu1JrXdlaPl7hbzmapU3FetLBhlbzz/RYwPDYHy
# DATA fv0aAws/8yI5vkOS9DH++9HZU+ZxzjuW/T56VWxTshP2Ta/XdcvRcc+zefOKsCLZYf1RhXr58bVa2MaKK1xt/I43Nv9TdOkzDK58
# DATA 8uLXL/47E285PjKkIah1+yPFtYgKmGsA1+mPcMV+LGp65rNRX6mYFwZ4qRdEjbGL/fo6Bwwa4LLMKCwtSv0zVYVq5+X516/IUdk7
# DATA pHWD3yH/OrK7PUBktQfotYJwqjv+qPyj1eOCRRHUZj/Hkw+dEfGG0YcivT27WExQzivdd6EQxd6RVlxd0HVjJwhLQMpI1NwvmpSP
# DATA XdKm6Cz/2YjSdVlsOS7f8jr7wNNjeqRLqjKVbktmBuC+032r+9iwsicd5dkqOPmuI5pkqaSs/8ifASsGTtMpgB49zE7yZPsi18Of
# DATA 2DFfSbPHQ1AFz2Zflr58pvrdsV4oQRpqr3nuZjMb12c4OHzVcTjQTrVU6r1PyTSCbqhk/QOPMFLm1wK+bl7jlYeyJPmQ6h0HwrI/
# DATA x6mgA7EeG5mqicJuXCEbVij9KoXOFuVqZPvX6n1BpelViVJKGNT2qEp/ZeLTsTgpLSd44FOPtdv9TODP57H84IQqsN1CGy9itQQn
# DATA eYILjGoszpJp9TUdXLRnDHXWmkmtzTE9tcIr39599NHSD7sT9A4QPBQEtWgf8KLxsjzOfqh9IegHu2IC9lzayrI+/GBFleEpqBkq
# DATA ONnjsqTyHC0O2uELde9mkStOgX/Ab6ST/LdoVoPDHZEpIoiVEmP2B3DGwXBRHSL+4mN5tJsYCQYzGHCCCXNtcvPX5ahs6w2+g33X
# DATA oBXhrcXFvaAYOwDFZFW+UWaJotPeYreL1kq2v5+hglA0PpGaw2nkapYeqYon9alY3wMXX8r+IJ+nfFgLZ1/LFk+Kuoug1TC3qnnU
# DATA QbpvxVn7IUhUyItBsuqFviaB6H2boHNxBxHAGk4qQq1r97TVJuW5AKNmRqG0sbmAK5CKMA4Hm9brKKIUEu9ziB2oIvmGIlJgselo
# DATA J45U45CbEKiHASPs7ztJsOz1FfSlGmRi/beBAYXF68woZ8+QEaU8GX+Jk7E9v5MOFFoR3qksKPyimixjTofxLURDElfDgwEBicvf
# DATA P2c49FYbb4s5hWQAgAkueJTH6CjXbLXwjmDIsv32wzhonTz718KdC5v9V2L1A2P6S4zVEvPzFUWBSg1VRDvoOWwU3CIYgAblEEzr
# DATA A/Sg/LUpM31sTAzPwzYPIERy4S+3QNrv9ZN4d9TuQCINNCIYNp+tw3bOJARwQsCE0EO4OnBxwuQAysUDHg/6vQ6ZuOHElLyCUd8A
# DATA 8qFmXVgfBEzMNijIK9AVLQIIzg4E74gKu5j4QMWPAVyxOBBTv4cmxD/08/TixVDAo8t96QQUcIYa4lKNhTcFShiDfj9+9VUZm6yW
# DATA qHnKhKiueX4obQc0yjBLmU30K0ZJfifUZk4FIsoSzJVZDzuZ0mt23CwqxumkMNThxBbI1oXem7MD6g0+2W+0HyovKVfh0RskDMUD
# DATA NWEu/TPCKvwf7IRQc1c45srkOEDqKEuu3d3cWrl7c7Wx9ZP1VZhWoGZihyAhI5zeHoHt7x1mrVEnG8RjV2tI/yW7vV5nytJjKkyc
# DATA sDWekj7X61FRFYoGlQoaYIy8GA/WjcKXxJWxCWkX0rfkwi9Zhy2PE+gRvsdjVzE5Orb2CRnwvkCcumeCLX3O4cGW99Tkw5dgbXFb
# DATA XIria75txNe6WsGjZCZTzrRPi82oyn9dWYNtFy2fHtSMzDfIUwaoi7OGO+rIthax1p8Z/CW8YWnL4MbMqrLpjOd3IcbzWRiTBs3M
# DATA X3GM/hTmegLpnkb+pxByEsX2Ok2SxawvTiQNYkTVeyZBxzyx/CC0hy4gEE6YbZk8Rk8tiUWCGRpRFL5tXpt2/wBzEwCuuCYX+Dcs
# DATA FaNx8FvJ9YDlj4D5zrninVV/ag9jLUJ6Ezr8x3YghS0co5RrYpmq+CkgdHXpwOGb9+qkDS9Hpm60vo3CPKn+SjvqoVYh1s0CRuap
# DATA AN9t+CAjvB2gq3uGR/PNLSh2X5Ri3qCw4DoRekI60frOgrrcLV/wxrri7h25U7d+qvkdo36vjivq9/K4sqwulsSDq683d3esO/L3
# DATA AvnJqY+FyQyhekyE+fQDI55E5zsfniH5f0KOEb8EPBTpCqDx1D/1IiS2CyYAGGHdLTN04lR5StSiBYjeUer/mus3irwEeW6yxonX
# DATA oJ3pRQV0ghOU+i1eJs0aKqa0KosyRIGDV03qWWS0r7hDvYJm8a6FUvyzbJ/Vm9rzKrgVxtIXa6oWHzXhEkpXQaLgpRfUUWgJMYB4
# DATA UdAM+eKbbpuE/nh1vEU/roz/hh30H8jYZmwWCLkOALhKxuPrswPhrDIsyw2YdqO+wsFeBXfhXYp/9T6vY1o9WGXdcAcSyT7SLbCj
# DATA 7+BEUfoMdAQLGXJq4jwQsvNneDzI4wP3FetfNSZ1pWIG+PhQQoUzrJsPvjJmbqU8oJC2B94LIMw1zscjTjMSchgER0K9JOHK8XZC
# DATA YBKM4FTPchdybUZPvMJImT+C8w5Y2QqP3LAW2zc5QiOnhQMlRknqyk7RK56vtG1sUCOy5wFUshLb+YqtzC58GABgnWWAvqMAGnTq
# DATA YmbpK1OzPcFsbTqpb1+khmmqK3iGi7qzTHXRruSHXxp+6170kcq+WmxI0PETPgYQ7AiuYkoAjo0NJP0ZHMsIeTqwiySb+cn2D4Mq
# DATA z+A/cN6Ap3QOT5gA9hd7CsU1kbCCEBGiXgV0H7WHRVuSzR8NG2Ro8i5+2S0xS6wF1uFEWUiDcyBwzVtAtZnjZsNLhyzVXrSmH+RB
# DATA jTIs/XhDW/rpcnbSNM28/1RRL4KaK1wdFqqOdkvHgbId0qfb0Av9x80MPL7ruC6hF5dDolS0uYx5pcVm8T/I9vEqNTG90S2cIk97
# DATA Uvd61OwKDrwVgdrDyBvHTvv0EXBdhGTm8Fe6kZuu4SHOfUaPwXMhk8tVw1eCgYDk7edxYjMYbbp1HgzzP+POZY27BCxjptu2xeoD
# DATA Sq7OAlurQUTJ9fwpetkShhp5Gk8gmZNHjXaVkk+gAt8Zz2BMQty7l4PbdLlz3cycI9lytt2xGF9Zyzm80wEoGR3sGRcChDhXgzd9
# DATA nYQaEbIx07RZOiJ4becHMnAEAPMF3cG9NA5RPukAIDHhM6g+a0AgV4PIkwzkSjjYBYjVuULvbaQx+mPBjHU1fDh8Q20I+T0bP4U3
# DATA gxu1Rzw3tYYC8LkaHWNaBJHkb3kqM42DlaU0372jwZMkrz570KYXTadC6HBUAjGbLgCVixCkuz4NJcgAHfghG+wFmc5AOj1EIiFR
# DATA 2ZyJTUe9Tge6O3F7ymk1XY93ipgrfyHOFjr6f2rYaPGaobBRVm43cT10MrAU9467kLKx2+znh72hb/w2MZ/jR73O6EgeN9qdanjS
# DATA BxVTvNvuttBcRo2umfkGwdBP81SL7K4x0/ZSoetEb/WrwBG+lC4usj1tazb5UQ64WA7XZM1ZoqZGjn6MbbIRDIN3xEQ3SJ26Nwuh
# DATA 0Tu5ZFBphSb6p2rK3YaEcAXpqmQcWRKTlK7kMdgYURZQGQQlfSkHWSdr5hnnrK7NTXW8dMBl34iW5z1No5Ktu2LhDtp7yiFU7OHe
# DATA o4zySIqFTYp7boLrBjo588zrYx25hpcqeo2/WSpulYw3owgzFVvGL1rRZbbuC167FCXz5VJ0MUqWowoLfuJ+yRtotKUkZnDl1BhO
# DATA N2zT60LMni5l3RnlmCL9ZDxPoznbVcnCdh42DxCRlOtIBwa4cy12mFuJoQweTZTMSrxe84GUuTKvqXo1TJ/HuULE1DhB6zPXdUnU
# DATA VRJVVJJH3u3SdXxwvdY8al1Zfr85OLqyLG7iOXHggDLp0ZHIowokX+uLygbWqvfQnf9Rn4CIE125nQ1X3zdT/yXxweHeIG33dB6p
# DATA Knl1qSt/rfGx0WAAde3Nqdgp9WndUUSpqLsLNuQjoSFxcTJUs30XtjnHZ+ZUe5wpHzT8UekPeo9PnMsKCfUD00HNcG/zXd20hxs5
# DATA vY291ajRxGb2qgEHC4xGnc0RI+yAY3i2W5gyWHfQdQMN3zZi6yT/Dq9/BBUClmLNKbG6XOrN5TJSXBQ8wr+2WcwsFmhDqGHlYGuD
# DATA JZ1PwTklOBqrlVbbxuamMUVq6jFk6IAfJINSZhceRN4mzRwc9NwTMHchDYhT0rHTfM3HkwF0kNeTkpV0umHA0fonrV2vmamjofN5
# DATA F7+nvi+Pao3+oThuowGMJKLZXuMjHsrIeUK5JzvAKyWCaokaZ63IVS0JPDOHMAzZwEfC4CGDY2i//scVvV55lNyMVcYWpSo8r3AL
# DATA VRj2IpXz7VDmCnP9AN2+S3bdrEsZwAzRyRuY0IuqVKwYE03N++1uF+zRwSXFpF0Pq0XY+YCf4eQq6CTHeW2H8Btky3Zm6a16Mltc
# DATA rDnHbiy8KFgYDw+vSbBj80khtHJSHNtruofIuyV5BHI3hLhCmOFexVar29NP9FyHPlDfzSN+7Gvx8Mu1gMP6TAum8KulwCo6/0qa
# DATA vGWofW6U1YwrZ5982YheWxkTDY1mCzzBO4GMeJwV0HW11R609CIVvh32y2VuyeQiRF9TckdIpR4nt+LAw15H0npbct1DA/XpsoGQ
# DATA pkiuDBkh7qyOcAIzZ0rdhXnKq6Bmj8oaLQ1xljOHVeOmj32mdIb4ipmWa6gB1sCea106bcHWd3Abm3PQGxxgohK9vlKSwmxQl8lL
# DATA XdXdDgjq8mHJd3t3t8i5tgeFfJY1WtmhWEDdMrvJS6EciJ81MInfjbLHhfjMVGyho1BGHAZBeYYulU8E30dKCJtBTPxOlT3OxmfW
# DATA 7O/Z3gkYs/8VfhF5qaKoVxohZ10oT4NpGhX+6+F0yRpcn1d5/w3uix8kNWi2xYzcp8++S19FLGV2fbXxZEwfbZnNHrK2/XdyNK6F
# DATA XV2f4Hs0BOLFMjsnoXFJPqWV4rgbSAhj0wCsvIxcG4tCYFLDVdaGmpBKaqI1JmQcqX7vphGYLP2u0gUDUTWrlE3UJQXTeWjhXZ8P
# DATA 3rcQU74pwybDWtMgagF7wBNswQ+AShA7DhznQl+gxnlYHkE/C4UX1OkkjnuP5+UwFVYf3HO8GNYXv4ZINplMXmPM0hMDhUkbfHix
# DATA FaEpOI4ltXNhkpqmdEzu8kP6aSIKI8A0EKi3jJSjpHZkLhjl4rzaPYmy5qDTRh6LaXFOZ3TWbBnV9RDtsS9k+OaQERzbovL2USbe
# DATA OgLuOD9stnrHNt5s6sMs2H6j1X9Pr9HqFJ9R1eb/kC6jM6w51QF2GtWT4PiMVkMeozYsqQlNwi6k9m5IZYCwXVctALtrwxuE3LRq
# DATA HnSDFivMjcQ+yb2ukME6boaH0NKwtAXyRbs9ur7iFtH0+/VHRIARxRsOagdSiZxWjFwHMi5FEWWIR+GA3H9TfoJGUPV3Vq6239C9
# DATA 860K1b+XRnphgh4wdNsMQyAxlOG7OAHgQR6ItlOsdxfOEB9JyCxq3taFdQWhWv+cwBF8vMMhKAlgMYCYrRmgrthuSEFUJ1o63xmY
# DATA OMXwKROAIOwIwGd2B1zerxaEh7DYu6AnBFLoiSUcPBFDYNcSnP+pUKI392PBMs7nEr3TipTSBmwF1RTilXVb3cTPIYwm5Rl1EXee
# DATA xGh6qfwhE3KHOB7l0olvAkm7huBflDdOnH9fiLtfyvi574gHc4A08ZZGyrWSfrgew91W9risOMEMTYNNhVA9FTYnlA3njejqRciB
# DATA g/9McAzXsFHo8v38xa9kDtjPqK/ihp2+Fl1wwHgTQMmRuTNqdivLkUxHUYv8lBmcoQ4GAUoekUVlvndlfn5c2HEHtUO0SapEEcXb
# DATA GRIT1LsckTdF3XPALwX8iIM5NcoyPVVxqgkz4gWnXOk3RE2m04RcptNdU/bZ9YQrHE9ypTA50YY8lzQgHZ1LRiZQxE8X7G7dSpUx
# DATA leZJB66QWQO9KA1LQE0TBcNIUQs58oG9VMXP8S9aCla0WIE3peblVxVJFtIZcPN5BLQmgvReJ1IqJTTy5gCUjZgzldDcsVKjLhj9
# DATA NFrFBGLALIjXcgR9R0+wToshrfsA2IEfYY4CPbqHaRhm3ee3pnm3m3shzIcygvb3InG50pbLq0rE/5JXwof6n90/X/FS35t/Utjr
# DATA 3wgx5vRfq/hHrDYrbbqV+MrcYeFq7X1nEAJQikk5vDt0QIQMtsWEKUCNBsEY2N0ilVarnaP0mxjY9oZuUxEUxrSX3C4sZhPNXtkL
# DATA wuYFI6YrYENgfnK6CUGp/B030HNZHhRNoo+ycoXLeEf8P/kZwhHi1PFC51AxHn/0yLcgtZ0wKHEqfqQT2xfxy79WWhdsagP2UsIX
# DATA fAL0Bg8JtNpWFs5uPkm5CtDwaQSnoEaQS1rqQNUAbkFcjQt8+Y2s9xGOHMEqPS9M8lXIMVUq+pgrQECFGzvKzM03mC+dcVzoMGjQ
# DATA melCW5XdD8PWSuRgVKO+MYRupnGkvpbKkm4bQNQUuFJyFX2Tk5VbQ4zQvBbY7LPIUAFOH+KAKoVwNcKQvLPlcub+FsBlyK2oHpvo
# DATA uGGdklQE+Z01q4aUE7quax5/bkIbg9D5Ae7nT4zAGU4A4WhDUTdptZi+0Hhn9SeBbfC/wh9+RqpmyG1LnxRipFmPpRk4RaigoybD
# DATA AphskEG1PT6QVyb5JxMNrUmy4sAEOG7KjHlruQLUIuV0p4VBckum39vxWkswYXbFlvxdE1uG6thBrn84aBpIAds74wnZr2v2GQ+S
# DATA fXu9N6Cwm774oQGY0P19/d4GQkQviv9i288VK+CTUDShm4t9dqScpcJHIjuyWi5SZRvcgBBG4lh5IgYBSkx28086PxmU/VynoOFv
# DATA wugoxf4mDhK7Hy81E6RhIXg6E6PYETqIHVY+jCGoq5A3DIvF4H0Il6fJ3mwjWZo+cDWb+JXCIF/oj2H7YYyLgdkmwrElIXJK8F7e
# DATA coPbHrucTHAALb0s8JZDiwMghn7rQm9MQjX03JVeFqkyiIP2A+FU/nv5/74s7KjK1GIzuH7ObdLHfgUeBspM+Nuz35UjxlgLqj0t
# DATA eKcfADqQfZdxo9tOW0X4e1rk6inPyoL9lWDtM+L1GS7gynW9YpXXt403DVlVvK/oXWGbEALQJo+Tsf7ssnMFS0Wy8YTJp5tSe4nN
# DATA OBXQ9BzbP3z4E8z3xJWu/VYm8KqWImLQGwpGiPwWxSarySq2xQUFLIsfZHI1ODMUMPgBvzAurnvbYEaQRoIwDswKv1rMsJRC+hsf
# DATA zzqwWYLgmFMjl7fR9p0a4TH1GEgfOMnUQY+g+1RQcif4QROxKVA7qLPURKCoRjb4fdzRQyKy4UbvnKOD0n4HEyc7RG4ZPM9l7aWh
# DATA 2iNPZznjzAmJikOKKzTf8pvnHPvTixfFrXJ08aKqYeynVC9b29FC0BJvJ6Kt/Q76+R+KI4RYDvjVgPVms6q55lJlWbAN92BnJfKO
# DATA tH7m+TElHCf0vTwl7LLD7HGytFiaU0kRkO8K4fU5b4glvn5vc+utjdXNxvrK5uZ79zZuoeafPuRETxiF72+ubmAQhXFaqoe3btiP
# DATA 3FoccMF945ytVavyonYqmzH+S029W7u1y8tLi9Xi2t/cuHd3q7F691bj1r07K2sQvh8fDof9XNQNS03PSLy+cnf1ti6mnrhVbt6/
# DATA 0Vi/f+P22k1d2OKwRoNOnlizqmcettb21RpIWW+/t3ZLtGzlxu1V0brVN1fu34apEezHKPM7cmd1a2Ptph7rZuuojU4m8gHMWHBm
# DATA F5dLXm3vrd54+969d3hBNN5eXbmF1QbXBWvqxUaFyEVezIqFtrcoLTife+43h8Ns0MUAvJ/CwA+yFOGpM9j5JYyaq6cXX41thk7m
# DATA jeTXy9gKsEamdxwyys2DV0a7ujwn9mvUIo/AyMr2O82DvI5VTkhsi/VfqiPAqqjBJ1eX8JFJHOAVJgaIAAG0gAYYIz53M+mZRxdS
# DATA WuZHdgAkJkaS8K9uriS4fiV+MHjQBdzXV87l74eApUrhcQ3cezhNFCtF9QnL2aVMSHYAaocfZGNkls6y6fSbJ2DRFp0DM0QKv8Gq
# DATA lWdXltPdK8tsZZPDIvGgKNLI8qAOZIXjuvGkfViy4XP42fZDZhjYQ6t5MxsM17Mj2Dk/Ox6uj3YF3X6HoepFS4zHcCmewJWLpEvu
# DATA sO/CvJMXrGV0SPSDcrR10qef3qyYA/s5qPzYARLBi2XuxSeYWYBUghpZ7glAyQBk7IfoafzR2XNUVpPeFiGcnocTnvLK3H9FMTb1
# DATA U1pv4wdd3aB6fMqIrmJNvyLW8Obq7Tc3t1ZXbjfe3tpa38Q3xZS+vry8NIdVrdy8I+pb2Xpb3I2rj5qDaqe9W1WSbLW5d5RVjrPd
# DATA Qa83jM1NgTIYGGOEANZK7DBVQEKDmahke+LPII7jObEQtqPKZhT4xGDUrWJtad7bexjtXAPDH2GYwA1B1uqvvpqIQzqqgjBQ7WbD
# DATA 6qjbfqx22gWy4+xH8X/NYZe/8uqr/OIr0fuROF/6UWX156J7+JXtdAeevvpqbHwIG38UVSrTG8gK6znx/9njbC+qsk8W8lbo6Jjm
# DATA hxGWjyoHgO2ZHfWEdLC/fy2eE0OxY44iDG8Dc4MnLpqMUq0NEseDGRzNrHkBMixEa/GvM6dwe9CLNa4NwFwQrA2/632W7/t+095X
# DATA 5fDztQfhkcgHXmoh4w20gIQJ32foxQFuG09A2A45OsOirswvKDIocc24/qOHUD36Icz3Xrt8uRxhU+x86EfZsAn4daLH8j3yV5D9
# DATA O2zm4lQaJD3Q3wqSlRF+MIq38mXwbQDw4QtCWkQpGgrRMJhFlPvD/OLirJ1mrQCYyJ44/Rc3pozA3qH4ZIKdl5bK42Z7SEsA+alE
# DATA hrK2j7LeaFhfnOeGwZlmBmJaabERIkMwC3cQtIgUXIK2t5odIWcammWsRPlRwinJumZZASmcDZxn5xtZZx8cgztYDj8UImkFHwwV
# DATA tY2XUDqInuRz8UbDb+EdBbwjjp72PkgR2YRkgwgLIkrmVXAI2DsUFaR9cUQpBb2uxdtJ0NT56MdWGcfN6Mf1aGFpYf61xZm3kulv
# DATA 5B9GtLI2KxoCTAXrYmoUULAYrdEOLKyHz5r7zNXJBOIV+O/G6ltrd6Obqxtba2+u3VzZWsW76cXr+Few+96zuCw/iezjpjV/8Bmv
# DATA w7/3u+N1htVthqVP2qIe96UKAzx5xEGQsmdSnnfS9dU7Deh2Y9gTnP8G/k6gEUI6KJXSVvsgy+UQYKuRt4U3xaEMjgmM0NPgh+JU
# DATA Qw8AIPLGcJasGlKGDkN+N3qf6nt3dWPtzZ80/vry/OuC1IshE4v85ttCqLHeFKJG+2h0ZKQRh3e3bm9yKBD8fLTQWOQol2ZLrDlY
# DATA xEAMUnFq9Ybgt5vA+cL0gajLIZiBiUAAGfSK/1hVZsdJMcMMKgF4ebvmQKUOQ142gHHBnIAcRtG/LjgU9bpJEi8svpbOi/9biBV7
# DATA rsmZGIFkEUA4HifpQlk1q+I2GdKCN3PBIB4XOMtAI+SwHg+a/Qa1KBFvkCEiGzQk0agrqRHqFBzZaFCkwdBnjLXW6BWgg/0sG+Ay
# DATA 2213mwOxCnqDI+ay1XqDY0cu3OLP2Ok9CF32A/AMtnD+wLMC4uB+KRMzmZC9YrlUiFxg4o4P41Lh12QX8gxOhU6yH7+1uiWIIOzE
# DATA 6kK6AFLP22KYatGpHK0x3LupprYW7XXAWQrEI/E/yF6JMkepNGkkF+fngRi2UftNTRBE+FFyeWFRWipK2ws7sEaX5+cnjxYdJoRA
# DATA ZIl3StxkweHeJksNpgSxBo6Urgihxas8t3wq7ZMINwMs0byTZf0kXdSRQHZBmlCbvJnJ4Hk2P0Cc/q8jA0H4W0osDFIKROlt3VxH
# DATA 5ybg29OfCTYWUY4EYSrTJ0slztzyR0b1ByL7qczd4lNcsG38G6XuAnYF2d0KGXQkJyJFCDAoJlqhk7fBg0t8k32lLsL+YjagMdzr
# DATA 4+pHpzHmNxqdXq8P7mAU/1eOgLFpgHkHjl8rKHCack5UD4KQOpVVW8IJY2wFgCpsyb+BdhIjzO9O42jULO9jyCYMdHQaemUs/aY9
# DATA ZxTDACVj0n6JXMA37sH4nWVtotHYjyk3DiDVRfNIaudrUvqEA+Xag65RYrsmqLrzOJ6bMBggKljjrOJbrWk3NhG065LTMHUK1AoG
# DATA x2yJXBvWXFurxrIf+63TZ5mYv6vzExJpIIPOcZHPlRrnSYQZMp5BIjsrmwxHT37KTBpNjyTVxtQ0R8PD3qA9BOOsWtTAFalWCRGf
# DATA 1P/7saawamJig+lVYzHYF/IpnWXR6elcYNqvzkeShaFy1+bcqS8owkcktlO3x3qGysscJWWqtUea+ejvop9WH6THWadTQdwe0koI
# DATA HrrTyboHWdXGUH5Vtp2sm2LTntpiMX+VeB5qKSAjot6v2u8IqmAUaOfNXXBPJ35ctM54OITzGJ3OXh0N2lF9eX6ZHo7HdgeqoklS
# DATA oF+avxpJTfapmsbxq4Ps56MMxMhB+xpUIP4f1AW21YKn6lJUOFOgGalN17KI3RChAb0BBpLeXq9zbe5U7Kvx1LnKOw1T4gl8athx
# DATA hJzgmw1QxRa83R+0H4nH9ruyoXmEXGu6yH+XqAiM6aKanoIlhcuhOsoHVcFpDTIakerh8KhDz8V89DAAQr+SwQneQMxwMb9RVfyT
# DATA Gi+0Wo1DwVSKefjryk0SVCqgO6zcIxOCODXybnt/P2p2jpsnuffWBmDfDbJBZb3Xae+dgL6nvTfkoIzK8WHWrewNennOd6xq1Pr6
# DATA 6d9F1ccwAOD4XDXX/16nDbgLgv9t7PZaJyQszuslfDDo7zVIeiOOWazP+dx5DjzcpOfAzOAvsaQnrT9sIq6/8DYRvXjwIE2uXzC2
# DATA egm2TivrnkDI2rXwznL2IfxTpd3IGwn20dwcGYrW1t+90ri7uvXevY13gP6rJjba/UdXGhnYo/LYLHzz3t03194CYxx+O26J1YmO
# DATA evHuoN0iJLOsi2RCVLEsHjAfYtyFjNXIt5hVNHp9zBh0arpLdbMhuBGkVHd6ILaKmHFUHcmK4m5zGI+5KgWWcmr7IEHZCvdGvLIA
# DATA L9hZgrC/zH5JXz3TIAppfqD9rbL0cTRd1WfwxuOuGM5xJkitfEq+ZAVwl7KQh71Fh+za+qMrNUpIRa7hUv/+nDLLYrpfTnzBmO3K
# DATA Q5WcdRy3OdGCwDIBpz1uiBFnCLpE8hqXD7f9d3cckJ9eX3rYyfdJ22WuiEDCziRUGhYeL0HKdcMX6LxjlTeXp0KF0UCA5n8T3r2i
# DATA 34W1HCj6GKx3zQ71wH6GOXPxWeiTTv+mu9iZy5s6vxCHKubx9rwSp26zMm0zqht+/Qm1qyEUhDgXxzzEb5LH2khOHf4MjoyMsMA0
# DATA w9Yoybw+XEDIZw0Q4fxFSBl+phcLuofzHnuOCRRoxCu8f55PFzlM9UFBFPAzFdZ4nrT1KiVcUUoB2DU/hN/mdPQr66u8FHBluT6f
# DATA 6MaDJLbI0ZAG36zDkRwcqYHG2ZDRAf2lwFWffYufySTo3734BYP2IKzPNLfD5nDYBC88Fx9V0fVSQcZh+WLQrcqolXzIUN4yfMdk
# DATA AYs8qrcMAU3XJKoaF38l5hMppm+N3TCLYMud0+g8JxLbdPzEozrwyR664BLJT/K9oQ9Oy7e9IyTg7kYlC33b9Acw+zNG9vrJn2Ue
# DATA AC7tuR6C9d8JghTr4wGS7wcYHPQgTS89SKWcxaQXfUtQBTAcSNxwoJLzcUhh57uzcHOkP0tp0vaiHcQzwVljVO99j1zMreUma1X+
# DATA uxJFxcwS420l1V7JDBjL2nfBMUYTtgCEiHmUO6zH9Lasz4ScjhGmRbYjN6DicNr5ScjZsy31D9YhKO+LSZz335LHbNHbB8eNyRX4
# DATA e1KWBwyhIS57VfmPo/lAtlW3DfpFr3WigvDInmOvf6nbUxi3JI/TEG9Ew7OtBxb8G8GesVBWNU94zRxR4023q34NckGS866apwnL
# DATA UhPS4JjJc8ESAuQrWgbwvh/iqRH2QHarFs2DZd7oqLgznrMcSQNMPTufyu9MOdZ9zzK1Y8EBO8BMzQXWbfhjwRVFnBQkyBXL6gkq
# DATA bVFZj4pEwUV9SKp9hFlD1At5kodIlp8vZFuf0zCcsmFzRWdOaPb8TpcdadCToktGyN9kQUt5i8ARYg1X+L2kgAlhbg+JrhEw5LOP
# DATA KflAWqeF6vWkOea5tRquGyDXGQnGNSelMXnvOyyT5aTsi+yQDKPTPjgcStGgzMdVA9RbdQ4gRl8pcR/9peC9KrQAnNnJIwmD5GXh
# DATA bLjHfkxVespgNDwU0IDeaNgfDZPm4GAEbtZm8KxntuWgDQph4ot0MOrqtwEUqi96mTWoXjbqgApW/mQL7sJlw73TtbcZ1W9R+dXH
# DATA fciyPIU307sKjGCf2hwzbTQQkVRzwb5vw4pxn3CmwCz5A35PJhPhb+bDluhnCorCflKaUxNEayBBOXu/CVGlwEV5yS6NpRJVI1Va
# DATA /BbFXd7Xxkmc0MdwVCJ9C7umPyTkz5Rdcf0+KjgXciaxe8n8pN/R2GIfJavImD7yu0Aj4maHwPr42CkFNUoBjhBT5v2CTKZnz67J
# DATA nhHXZ+Uc1KLscXPQIv0Qt1h+XT+TG15MKLr7G762vN+243YffSl/hv+iXgKLY/zUYe/Y7I50pFL1beMvHAj6BZSPHmJqiZF0tmpl
# DATA j9inzbiJ+aJE9SMAb8vZ/0pdWbH3VGmhes4cvKLFwp2gqgyFgNNwwzKnprZOz7axGzvuIi7OyJnW/rICOWQWLkMaIFXfywt2X0Z4
# DATA Nn+EBvG/B97uxYfBjklNwYxLuahBBSvVb4QY9gnNMOZcWllA1QcbZtAUI/M6LQ1jTZPCjUQ0vw/NPaDTDfEudWAxLh7RjZUK5p78
# DATA 4MWvECn1I1fB0c1I24fSYurTEvWx+qIWwD6PbuFxZrR5tk0bsUtzOWLnKRwGsQ3peIwNSCTYjxXwx2kC/xqfnqabaHVK2btqPAYE
# DATA pWTxahkY1PmSF87hRhmbH+FwTu97YssPhlRvOVpaAkHcJGJG/iO53n/66HryoHWp9CA1/4jamMJwh31MfqoLsoLYWa/wfnogFk0f
# DATA uCVwpeGxKprlCubgJd2hO708T6tgisuixauXwHVEAvAspktL6cIlrZw3eJfQucTO1hYhNV8xjharu8z0kEawf2UIOzAnbTdqyYuX
# DATA LzdfveTtyGvR3ZUtXnN/gHUOKgF0liEOQFxJlgyZrgnLM9DYfcHsHItjpSJz4hCN7u5zF8L7trg78sWI6/O0jV/ILoibz2xFyDMF
# DATA +XyuTcf+OEF0ngnKavUunHPqsNQbiHlq+NnJA3v1Lti0x4DbjVot8ArMDaAe1kLjB4I2n9BRHfx6u5uDa15MOPniiDbD3xVgha3Z
# DATA L8gQUWQ8YlvzDIajW2Q4mmIuWkXpD1aEbfGZbixSb7p2Jr/o2kSD0HmyVvDFS1QjpwmrKVhj/382KE3gZApNApaJh9wDn2Fs01PY
# DATA ulj8OZzYCsLgJcBor0VW9QZhULYHmSqAwL1l8ncYSTcLFwyxzpcYzgSFQ8IgABCUAYYUFswFWz4a9mD06Izt7e/HBYZmJIXA8X2D
# DATA niLiCO3KURBvYTgYUsOPgQ+BkLCPTJzuz9EhLBDd5UCvhABZOaLAysZbji5OTli0vVMyQiuwz3A4QAdrvuQ1m0sAuza4uMbBCMKA
# DATA xiL83ku0QzmBBqqTaoKbJjJ8wENXqRFUsF85eic7IZ9dcN1G3x/LFVAPYjcOxRb6nwQf2iSjKm0LTEZf9F9h6F8tW/9KLLLP0Myg
# DATA RvJaVIwOHd5RhIapUgvSmDdzCgv4QdoYmyDh3WHCnwOmPVoR+6c2GUKMDMyOXfLFJ6nYpBQ1cYLKENFEbxWFfVKIpOwL8naYhMAZ
# DATA lSldoVMpj/5YBRfU46X5+Xkyuz8+qSu0GgypIqdiLO3CAxRgWzm30e9ZfGEBv4B7QZD+BkaNS/dmir9Ud2knUK56cFTFeLdY+c7G
# DATA 5jOqfnl5Sd5td3d7o26LH1ylJxfNV1znahU6Fvawbu87TdFk1mySGS4WjoSD9fuUVwZHLGnqa0fymJFv1vcth+vEzpSp8tM7zb1Q
# DATA n9K436E3Ecb1El6+4a+LWneA0ndceGc8GlxTPiD1T++qNRnfZ1eDvss/VFcKQWrsNjuhhspKYGy/wIwVNikQGKYz2nyOKaeekVbl
# DATA e2mubppC+NjG2IFQchsOOXH3b2Dn+plEIAsOfYLS4CwFXdQ5nuDFJ9HK+lrZmp/ngChASJBPor8eNE90sPu3nPyGAwkw1N2Ac5y8
# DATA C4MR6QWZs2YMe2CZVGO+G6K1Wo/WxjQnP1IxpoH2+1vr6vzE1urGioKzNKwgPmDGhUYLvnDhqZ4RPL2BUjE97uTPPPhpdPaPboIa
# DATA y3eMYyBgpartmBoZkuyzMpAa2UVRlfkq8KuQnUoIfY2VW3fW7tpYGbPRO53zIsDga0BhL6zewQguxiguBhvp9A4OSCdxavgmg36C
# DATA YGdBpulLvNBTIUM8roAbOBRamkfIDLiFRcWtyzH7WINesCfTQ2O6cXg86nZAOsyHvX4/a6F2hT4P6Rrpl4daU+iiLDHpGcWvZcKv
# DATA jr1qRp32UZsdprs9bu9pnPf2oWUL88tXL792RTTosDlo6Rvj8Xg2VF0hX0hnJ+o6c4F15gWz7iPC60aUYj2l1QhCEx/FpZ2gfhej
# DATA 5+rb+7ERocRBODXkJMOvPep1RkeAss6IhRWKNyXXenCm10CGhISe16pilquiF1W+UVBzK4Pg+LzR69ZNoL3WLnuid1sIKIapuDlz
# DATA 56HYoMPDk3hsYfARgOL0l8bBZtDjvcNMsJan8VCsMECsjW/euVXZfHv19m1Ugo8Gnaiyn29idEetWgW//w4w5TB0C1WqA/MUoE1A
# DATA jAn6us+jwo8tyLioc4IPHA7aiIx7hTjQwbDRzwbtXov2Qm6CCfo0xUPyA1yavnjWIry3WBEQwwYF0A8AmxNeWgo0q7bwegos/0su
# DATA MvLsODzC+I56fHlh8WiXapOwaGKMt/4Gunl/6ybMo15fsoU6asNAzJzwuVkmsH/QaOegdD+JKvejV189tbDHxlGlZd28dWPsTebS
# DATA tLlcnB+XrGi2vGCsacfwxqm9ni6mi5Vmp9/uZn9Jcde1Zja/3Lw8v7iUXW3ttfb2rzSz7LXly8uLe82lq9lCdlnQk9d3m62rV69m
# DATA r+0u7u++/vre4tLi7pXmlaXdxQUwlc26b4sGlq0xxvtoU2Ljj9h28IuuCOUCTCsEe0R3BS0/yo7Emqn0MaKInmViSw6VEQmCdKhd
# DATA cO00jf9gnI5bXOwWPDBee+01egTUDX7NF3aoeJloONbKXgfBQSv5DO3pw2Hzp60SA7XZIIGilBhSi8QhUZQbJEj88K+lcffFfMdz
# DATA 13xODFwx7FzxmxiPKiOP3Qee81ng1bpkKcAxynsMMKxX58sQRjouRMGVvKEpOJBxnJxfv2L2SWFkhcQGvKn4O4LBsviv58QrxkGM
# DATA 1HzbRIX1nPV3wrTAnyN/9RLXUj+9eJHe3ZZ8DK69wrCBWihmIHAETqD05vuS6gNnuE95V6znoX0XYjm8GQbuYyG4bcMMwssd9JN3
# DATA P0ozCBQWh6lHvJ+BEfsVPv51f6DtVRlSxHzAK6UUAL2SQf0N6SuVPW4Pk0Hae3h9vrZQKqV7aBNPSk4J8aiIfllU5vI0KrOwGGAs
# DATA Fm3Ggk8IoD2wxSHfjpOPVBIcg0Bqaq2Yu7HjkPaYnHBJH1kr2Cv0tGBX0NPaYrqwkL7OR6PHRbx179bqjftvQceORp1hG+zqgMow
# DATA D1wFr7z4KoSKQ2sF+aiRUlH+rI5a/UlsRZgL9vbITWgqZdVAmDN0YcT2V9UjwD4r84hUYFBrVfhX32OfzCr9Na0Rxsdl8qNToyLM
# DATA kuRU42ZOUgGSpxSopTNFRGa2JfkT5po+CLm26JfhxAypHVBdpKYwMOukk9/eMdxBMKWBsYsDiVatQrglZ5aJzMCkegyn1svzsMxL
# DATA 1y0+WmlitGTPfSxPWByCeZDLIhiJHJcj7x0hvObWS72Daj7qw+wg+nioyT7lBntUFcZBcl+hZjDZK3h7rzfIFKx96HWYR7vUTpi1
# DATA QWUozGFoHe14yi5Xe4pnAaGkGM9LvhQk1+2OBF7zeobIZ8VTMuzksFeLDngDO6aIcuHT2kK6tCCIlyZdofU5N4ntDmFbTlppBKlA
# DATA ntWaDhGsAPqrtarsd4eFkCJNJn0vOXbnrXX6FjlnhcfHx7LCEL4CtHEnEBPhKlkDgWjBdRBYdcWImi5qk6KlZo0vS7jH30dmId3W
# DATA 6bmFvORC/rIM5KEGHtJJPwRXbtVueiHMFhPILUSDyDwcAyLWTDriVozKFFXQxKwJZmog6zJnjHh8QmPx+MRvLuUsqkXSWBL3jrtZ
# DATA y2gpulPIySrNqAxkxwKTa74/6OR+WpaJoOHnEgvNRIun1pfXMeyYXR7sJ9R3j7mftHmtCrYAIOU+IJrSOhyJnyn8s5yUSk5EVjAB
# DATA tNx8E6WwUHp3q78mnmjdtmSQuUtihdZJ+20ZxEpUZI0MYk4py0w2xcBTC3UXir0tSm1wIVwCljOcfX6SAXayNcYyxUrzWKnw8zYK
# DATA Knw/ZIsJ5TcwE3OpTAhmihhA4Ul0nAi/juoWkGJywD1MKIUc7MW/em+rYWUJgIuN1Vtr9Auh8U1we/gtMevjEjolcRj3qZ1AQJS7
# DATA tbaxenNLXnkJAMohBH+4qTOJiCsr8Yedt0aCn6Aw2hBHHMhxDSe3iZ2wLJe5SWshPy2wsYaTohvO5FyTnciq5vt/vkzCMsN79lxJ
# DATA y6Sd+Bwull4eeymwyijKIFpDMJJyT2wQBIsvSFokcxm7wA4TsxjNnKwGYLYgQMzNrVF2MlqMlS+hlRHZO6JOzQU4nisOSZf5aYLx
# DATA 3e1p25OoisySo0ZQ7yfZLypJXxXzpooS2L4VEBbMQ276aP+GXL7/yC7f36DH5gfBAFOM8cIFARxgpOK7pBfnESKPm3MjU9U394dw
# DATA bDc7nd6x6+vEje11WsDKHzuzSzWULAVFgtWVzCwXMDqihtrczIPtzY14ncKgLwDWz/HUsTz7f5TznRgnxl6cYRSNgUPBHNhY9Ail
# DATA bBh74owWJ0DWSraTI9oO4LkIMZ18udkbDfbMG7cy8LjGfWnc3Xgv5nyqGN7Cqf3u4OfETkC/UTnyxEznOAEN1SL6oaeAr43Rh703
# DATA 6HUgeVy82+62WOBF83cvT3ncuT2rd+6u3Ly/udXYuHcP9yLaMpVAIlqr7eQoE1Hl0KUYTQU6obZ8xK6qhh8FtYcJlu4ZuwrQUwxA
# DATA lv0044DlPQkHyy9Q9T+K7kGACyQsHx4OMtjv0rLd7zS7gh9l+YC/eNQ8iXYzgIHLWmm0ilnQZZYxrhBLYpRsc7fdQZgCTjtECUTQ
# DATA 5YOkW7H30YgAbCAi/Ax7vOPaEKPgZDimOfpTkzkG0x6rjAD8MUQs8jfsxByv6Jwtug4zgZy7Hnp/X6qSxmzKCiAXFgY5wNrTd5d2
# DATA zICGQNazEGaG/NT24o5cP8hoCPZia7VBjMu9jbXVzRnry3GbSmcQqnrBkY4HWUds20eYuhOL6x2QymeNYY82lExMa6ZLhvPLfbGd
# DATA N2Z6F482y1VYpfbhVsHcgqOZvIGZyHL0K1qkOFI76tLMeY9SN26Iynazso+J75cWIQTTrg2ioLku6/YCHsPhGdiWE7Xjz4W/i/FK
# DATA rVtjFRGh9+hAiLxjzuRPySsIwyKK8RdsNf9d2r532AgCzP0NsVjFXKBV4Wazv9Jq8a9bgx6GAa8P2o+E1A++MjvWieacnzq/H7re
# DATA +nU5m0nQGfOgkXxTLTpFbPpmvyREtX42wMUHQwdO3u3HouYVIRlwttYmptZOHFYWUL49QqOSTIqzxkYpgkmA1tCBw+2CP/qwwSvj
# DATA qAlkZJQ9ZjopK6qr6qP3BeumFc3j2SmB+QkcyuJvVM79DVE/dXPq2IkValDy4oJBJ0WfP9EV1BQvB+xbeJdpMMwC7WENNYwgYbEi
# DATA MQ6owCGnm6EqDxb0ld01OP6NawPWUpy1lNoEiUsoAbWb7mZ2zzwOilXPVfYaWMVGNW49abO7dxhII+Xlmo9myXjz4mNO80X+hmhg
# DATA t32T2ZqTnFOgLM0oOzpJrGmInaTX+JGp/QVQACuztUreTi6VHiLdc3kTRuA7IZ2YpFVxpk6/TaaWoTL2Ok0SAAOSppEcW+qXzVcN
# DATA ySFpada65IVTYZJZswQSCUCvMG7CYhk2BweUIo5+mXoXo2g6ICSMuEpK9irO22xGVGq6rsr4An+dK9xXrSjmcAzdBovcoqh7THIl
# DATA 9chKymrJIh7SiBpXerk0RYsg+Wo4px8PEzrJbfZRzbQd0sScNSL44azgDUa8wG9TEDW3w0amUpwbf59XPotdlohpFkAkDQrNpmXF
# DATA 0An4Xi3MGybm3tKLUW5VKmfvXgYE5UeO0UMltrEz5dIr1j0pRU7Kq1hU32ZgKJLQWFxwXiRJFp2RaASMpCahpW7ViXH97AlHYp8E
# DATA frO+IeReihwMI50WqkAKwtS+ZKYvQJUUNaPTlNfSnCfiyDVaK8DK9Bar3ieBZVsqBs0ylGSB3YhZoJFxlnXthPf4xHEDj68XH4hj
# DATA 66lMHgOsMQWRfItAzO5A0ZHAZB+PNMxKwby0+B8Nn9O0ksZyr0em3SuJw1IG1GFaNtLDjNMHwipCVaA6NtBQx7+347UWuntNNNdh
# DATA Njy6Dz9LaPbrk0PQNrvpaNJaVmx5mMD6CsK9HmSAQuF9O0DmJhx4sJgkLa6bdM6e/ODhU1AavE/lCWS5EMhWTqHbirwxABUMhtHT
# DATA ggPZhAy0zmVpfjolslKLpK5J0mSaF6aI4LxFa6jGPTZIOyyFbTlzO7piVZGcP12HUfXYgm6DugRTKvZ2DpCarWwT1uFWc7DW3e/B
# DATA CQf+MSlfGyBrDTRWZUIM5ayBCViNyhHkUBPyr4m51hs2QbkmGoLZCbmEaF1DI9rLWhq7J0McsXmYOqgyBUdxG7OYb0ZvRAvzi8sX
# DATA Ly7iusDPiFtXoovyfogEQB9Zx8Ut0YkVIRw7a+WoHsub+1mEcRxmMhN6Iy1sOaQkg4ZosDPIBgGJBx4XDhB2yB9PWdBl2NDVR1AG
# DATA XbEq6Xz0oDvq9LoHP8yHZeVFH8/7zUGeFX6bM9RioYhSIojThXIRC/kdlceo49TTddQ+GEiejMQoNO3vDQ1JqsFfAseerHlUVlsB
# DATA ZqeB01lfVAtkqUyJ5vnBwrz4j9v4yiuv3ICBiSj7BeleO72D9p5YZbhYSPqNjgdtxFlpd4c9XDgYtQ1x5I+g0aIZWSoqm7O4TRS8
# DATA zKNWbpI9pJX1aH5O5XKTe7AndnkCv3q7P6vL7pG70OD9GHvaFnu07m5ixAfgYXHUl5lMcuc9JhoHbblUjxZsyMQmpdskjSBWkaIM
# DATA TjovVwlBtbxhDjRsV/9tIaU2d4UcOxpmJKrGaRpjBr6ml3FMr6D7XdyoXX9XI4ogYLnAh6kZcRDqlFvRzklIloyJuk3QTZEaMHGL
# DATA F3dpQqvUIu6GCA7U47eG66c8mQQJbN56w1jFUYXWTFELDDLnUTW1kSKMrrObYUl98rSFNGswnslFUp6GhtEU3BztbVBQmkiSKXO7
# DATA oABiqbWC0pg9ZDx5QSxqYwgnYSTf7yomXnNqMrm4TYm4lQE8IHMQ7KS+8/MAkwA8as5ACIEUv1O1ekQnxJ40OlU0fSl97k9pBxy3
# DATA h6NhuwOw5w8bo7x5kMnZTPfBfvRja4Veiq4sFx2/BkSN2B37++09SPgDeaseIpEVbNYRYd86G9qk+0H5U57KfBzgfqVW+b2hdxg+
# DATA /BwLUmaTFW8eif2vETHlfz+KVh/vdUY5Fobkn7CB+oPsEYx01BqR14Hc+zlhnAAnKg8QcjOaCyQUhSaXrZnFsyB+vBsjcSdUr9rE
# DATA xajyK8/PG3tCpXleWFggU8p878p8AM2cDHfE2hctPZ1wVZUO77fdDiT2MqxFTSEjtsFCw6+VoyuXLy9dKcifyfQGaylOi1k4k8di
# DATA xIaDURdmo1WQF5RGNIWpyRL8ULicHpZKHY1MBWW5vn2xPg6TwOM83c9PunuJLCcGsduTyH8KKUacYMpNoX8S4noM/bFcNhbtFb/J
# DATA ndSAb+zHht5Z5WfnjQLiU4qBL+x2GgRMXsf1CJWD6RxAf+vm07X1VbyfDQbufeZ+2kcYMA4m6SaYlRAjeZAsQFyXLP6w3ekYxVOF
# DATA oKhc3Og+SoY8yAgKJIooA6GF++ShQU/gJ21M47KlJzGQnFbxD2x9scpgCY4GrjqKm8QPQ2jU2FVjmTh4yphs1njcajcPuj2x1fdy
# DATA QieUhcWnaHMtXFm6ulxKWxmmpY1Hw/3KVQh/gKbkgn3MhBRoqcKcStwvKr9jWQ5StSdGYnYdsUG0EoI2bvZGHeKs9tuQivmQ+P4I
# DATA eTyzD1rf6DyxUo3gMBq5TjXfRp+cEfMqvtnsotAhDp3OCW4s4+y5ppwdjC0iiDqGurYkUhW2xZeW1EIHrVMnE9RmnW7wTpGuj+A7
# DATA bPSSdW/w0Y65WHFx74GuzVwbBsR3vwerJny2Faws85E3h0Rq8m6znx/2zE2BWlLR/lG3bqOmE6g+FaoX0CgTfWnoqDKCCe5/FK1E
# DATA DOIgl8VR86GQF+nABPQIzLtLrBsmn25ntIp+PhLskqhrL2v3wX2G69vrHWaoLJR9S6MNMXaI/PIwy/rEKgdmvtM8Ef8KMtwbYT4F
# DATA 6gmhZqKCGZDjTeKqETVlR6XubmenTP6dzITNCjIvN5dulAXwqRrDxEJBeLJfkaF+W2sxJqXbssh0B2VdOQy1aZLbGHW7yAN5xrN/
# DATA VbjGCuIYEzgXqp+/s+yEDKhiqGMxZwTrXj8ugimhTmjl545rFGUdrFEYlaE7ylYIlyC3cP5UEvjwJrPR2q3rgqnLZe39yzmRQPWO
# DATA 7dsAFvsKA40l0k7QyuqM8ZNJCv5Yj0RAJlBSgOGMZuZNKtqpNp8hhhhe2Ja6SLHKccjppq0Wt1nyid5KWvELg88K2QK3GqpvJ+hN
# DATA UDiqf0SQ909nGD6tx/EG0XDyhWFqccpJg2ha+8zj0WwlNdRQmLbhRwznHOdaZO62+kJMR4kKBIpROz9EOhg1d3Ogdp3soIl5W8HT
# DATA 3q5ML2c80Ii1qgKGAhym4idKacyy5Gl0N4N8vvkx+vIgtRTCPrh4uPLWhFNf2eWxo8RpGEa10ONCL9Z/9hNXWEb558HJNWw6nC4e
# DATA UPu+RXsZY1Zi5k3Elf1gCtx1WIMndxEqo8CXSuojL/IaGhx0ertJfDEuOSsWdHnAYQEYeAfmLPGEWYktbpEsGLdEPlFuHzYMeWnS
# DATA QE5MGoCQun+MXvw9ekd8Dc4QT/1xfR7aNBNUikqrAZ0Wc03Jf40esgqOJNQiDSOqb01TgKHoLezw7yeY+WhFPH3xyYtfSTNhyPEF
# DATA 1xguCnSWtgmyMwDYIUcW9yZLjsJE6Rw8i5RPQYjGTqDeaLq1yDQa/Kf5M5XKyFkajsqDTKI4DjIVF8wZeVI8USz7oAw9BF4l+I61
# DATA Z4inA1kKNg5DKBswwqBcafdGObTLuC0oGahVTrwdhawhcAyJrtn0SaDnYR0xPZvR9Y4KNziNDV1xk8UtMkzaSrv2QZYPnbKE9BMo
# DATA XZAsRLIWV5bHKFBAlZM3unMSIqa2pHuIjUcoeJR9U5DXb8hrFCzfnzFhVYCZvwEMPG+5g5OgMRgYTYVBtwiPVRXPqo8HTUT+Cdyu
# DATA yGwxY5IJ5azR+FCaUly4u6NuqwOgbDO7RpqtujB96VdBJUJDWjii/+gMyzM5KN9R8gFiZ5/LdLNPKduScUqBCwf6EsCA2nze2RPE
# DATA IYdqfon35DQYIISA+ocVPQWnNJ1RmrHPn9rZD6wGhheY3KG8lAw6LHYN/GrQEnXKEXs8caj+eaY8U9bY/FalbBCdRgx38YDpLx9G
# DATA 5iJUaZh6OTLYhC5rJvwDsRL1cYJPQ46kDdktDcU0uCpH/d4xyH29PIcAJWCt9poDMkt0s2OjMhISDKfLaH202xEsGLI8x4c98QUp
# DATA bkrTYbN7ErHuBaIOUkOjQ7W0CXfVgH0G1hfQ1HHhmowFcvWamfDOFcMFwnyNo3SMD2Iyrjq7V2N0Vg01m/iTfedBdwG5XjIyGdRc
# DATA CwTG1KKWSww/6gbhe2W4utfYuHXv7u2fRO/TleTc1Y279968d/v2vffsJTkMEV+lNtWfdNKXukoU403SaZlvkr4Ddb4NIekL6Tnh
# DATA Q4dhuWueJPknhQexwbzf6Z0cUUQg1smhfBNk2aPm4CEK/vGGrDj63x/8DhkRmd1a+/TDXpPsmthgD7qMrMLYJzI+VEt8Ru7BYqdZ
# DATA lYPQNimrLLtmikP5KXKEsWeD4v9IajTOSBfdHR5L5zLkhOCGS7Rotfr+d3QO4+ASenEhxFWeNlsECkIbRG8iwzRNOWf1vFWxkE5f
# DATA kFjPGEkmlAPI/2roTYZOhawv6FeFky9W1tk/oesZzDbhzX9ELmh+KCgU/p9iBQB47C+ldGOcLvI98/tuCigEOOAUQuxFVwMA9u04
# DATA wrc9gmQ2QwJA7OyEahXHgZ2jWJxW36F/3sdGwOHkjxEZUwNa2rFyvqn7RjgzjuclsIVEZugXyDPIuZM66ltUW3GHK2ofPbvmgHTj
# DATA QQTzJaXEcJb5lK0oxtdhBPBF3MHslwhI18bJlkYSGRxPSVHqG0xN9wEpfCSE3RP/uwB190wQ8DyqdJoeUgq7uv9RFPwMuATxcX4F
# DATA +1KOtL8k5jmAxmG2AwgORbw7DiF6isvpW0oYLlOFP0/9D8a0FjUIs3oHZKrnXCklpnqiVzT5K8KekKBiJb8v/zfmlvgW0Zs/ceIP
# DATA 0AtWVOlXSGhKfm3QyGe0LN1YBrE4/XoG2YEQd0B+CHeaditUgb62e63gphM3I1Ify4jzqI8xVmhrZFoPW2skZrSikUHCG38nEMul
# DATA 4cjKAfw+BdtW6Tfz/Lg3aKXDx4jmZuAHlSXUT5nQeco8imUW5uAHgOzYcV82cSOfH19EVLtDYeVYodoekcR6jKAHYrqY32CjfcmO
# DATA qAaKLj9M4muhIsVJxZaBJq7dPaizCa1kuaEiYXZ1K5RPBPUMQjowUyHDBn9z7fbqJoywx+zq7hqHS8A6gkZ3NFPbXSZjLY+Gfayo
# DATA j8I8CXYAvXsSHHT0l30gBfF2t5U9nnLmvPikDFTnF5F2SVdkC9H3Q4Q8jnfMLIa8hnF5EmKBRFy0LEJCzGhpd1y94cCdWtcCOVsc
# DATA ZQJGg8LbhggjrYX6gZp8x3KIn8koDgcVF/SKIzLhUAFBt1pCs6irsNi6IugbsdfFOD9BjNEnFu+mFwUyMwX1luxJLkzmiMepPMux
# DATA ZmLGrNQO+htGpip5nlMA/o7Lh01vXTFP5A8oDMe/2KsIjrSZR4KR/Bw13AF6djudM8nhnQKvI6QgB9m0Fv+ejmdc8/8QQJutMSNz
# DATA kM20JiavCwPW1hkY7wOzLg53gXifCKwV+pjD8emdzjtYs2ve2Vn1AJnE0ZyyUCsTfW/Xlhbtk2XqHvZjsmj+g9uZJ5hWxKgrARJa
# DATA 8bRKjQXg9eMc0z3Leg9PK630UJ0zbXXd68JNbnTRQHitIu9q8nB/JA2We1Z8zNlaPkDtFHYtwpeeyaRgZ899nlF+5cd+jW9UyajF
# DATA wKaVi1Vmo2GdYoCPzVsGE5GdPS+DNkrp7uit52dfkGafpKZnQa2c31hghHg8/m0GfpRAeXn1SyF+EuNJGXcR0UMN+xP6CAzlZ1zy
# DATA axWHaiX58Nnc3xsCxzOWYJ6Ktn2OyXOg45QzhUUIlET0KLFAKG34gu2X2s2g9k6wCRJ84MUvUp2XG+kAqA0Vn2Ik52MeRtKKMPeC
# DATA C1NzL6TKQUBQ3rXosD1AZ9ED/J2ucAr7dXyiNEFix9YbDcGDNxol400Q0Rsy630S9/rZQIYZ7R32QC9SZ5BGAGpDXhiUhT1GxB8O
# DATA mt0csroiTiDwOBVmt/Ed8zehCELydQgkkBmWmwNkq9FlpMIB6xUTYooQmBFBCX4fEAYzEbcYc43khxXaSpyqub1/YtywSBZgBXo3
# DATA GQHeu8+Np6aN+gcyxSfAkraHFSM/NGRnAa26cUsiSFeMPLRgrDK8JvCDrDp1bktXLNPHYsCuPKomGm74UIUbYA5WwWNufPih7Ac9
# DATA tQZjCDCFai41KI6ed5lilVSM0hkiuMoqFRmve62ogAyoLCwgXZAmfkbLjOZydnjx4m/og2jiVxROW3FjjxCEsfA5TXzxc15YlCJo
# DATA YlsAAT+fUNOAHZwgCHJwkNdBqT6xb2KlTWoYhafq2SgsaezpihWtXVBe7xu2ltXjKS3FVSheqyD+inixiVa1eoyLukHpeCd+ErFo
# DATA e396HYAqWTkiVBm97IqyL+4YXcydVGhTv8LpP1QFAPVePAn4HgNyeq9i7skZPyshM192hOAwqUjUz5eohGi2vTgKe+12FJM+TSZP
# DATA gUNjxmVovUr7frZW2ry11+SF+alECI9Xvd5kXtRYZv22Vho9nT5T5xppyKtT/BRMa1rwZJ99Lot/oLSRAh6uUsWRaOBHOmoK3C/w
# DATA JcIMdaKaFd6Ik8zaeE0GKbN9DG8CgCFE7WGO6pKjnDJeU+Y0F8IYP7UGTQbgWD/HuYRscgOvQxmnGRmFiaPGjgk2y/AsKTmJgDFr
# DATA MCcat1hpkqKSGKFtUN+N/mAGFqfZHcKIRpO91I4/A+8xCTccnkSDndSTCG7aDYUInCfuZE6ukpmOmj0O0tzp1lWOvDmfocUG01Pz
# DATA l5ZXo5sQIAx34zbNnW/DqAYJ50FZB8gSs2GCIfKYhr8SpGDl9m0bK8wyaMpkaigaExKI+bivoc/QHd/FYFbbBYaM2qvTw3L7g2lR
# DATA LHQBqxEK3Fr3IpijgBLBtQAMDDPBQe8m9bJFaG6M0DDbaIKrRSjB3IzUwJ5Ea+x4T56IFYExIFyKdle3F09enKYEpIeXbjTgYUaR
# DATA GanGzJhYnyumnGuxM5xHERAY84kNwffQ+3yjxMTWaeKMQ2sUkX6o0IDJ3QyJXsaZEggPOSfRmCjEGYoALmbGlMhidrfPM4m21Grk
# DATA 2MzFx4YNftDgIzkPHYI+1cQLfkWfjtMzCema5HQrcsE3aK0npVk6FdISGGu0EFx8Yhf1OjzfweMoA8y9Ag8a/MA6kSdMatEYT26E
# DATA q38wrUvEUVvNOA8dCCgKXBojfVCKNrBJEojtQlwRrm62lYd3+HPKt5ZxGkl/XnbsVprO6Nd09I/9Ki9FPwudbgjK1aUAAWMJuBFa
# DATA QCa0tUUyPPf5SV0rR9N64DgEk1N0u9sfDS0cHfRAqmnjK4ih5Ixbs/we8WGYp6QIOU1cJ1BfjAkxknoVLbNJCisrWzuWmmkFzbRl
# DATA J36Od+9sy9UVOaZt00L1mr9vqQFWdhEsajQDJ6NsbEFu1xT7PmAZThkoW5dqzAXeb9D9c5EUpTquTVo9slQyjVsw8vkEyahMbgCL
# DATA e0pfPX3t5BZy6QaXntRSn4bgBb85pVlav+5yYWXI+IC4TLJIaGmedwQ5q5zbZnVc46U8rOXK9/LqTKQNQSk5IL1fC6e7AQFIdPxa
# DATA 2BEPeH9lTTQ+a2Jr78wmLBcei8rKMXGJ0M4VxZJJO1PxvZSxiS4IZt4fW1BETVkvvuKq5koZyrbkZ1EKf9JqYuk8DZCWlRnbIFPx
# DATA ft/NmDpX1remTpkinjPoDKZ+Gpl++GSxyzXFg6okKYpfMRIqTWwDp+/SczCNYWsfYQLi/EQjE4jfKXmTdUF+SOaNXBINpK+NhrHH
# DATA OLa45NWpki7Z6KRVyoY3wdXBCO+ZBaQZwrK/QpdOzGbsR+2phqTsCIEXSb8sEy5ai029pptKQbI2xtA147kKhrt8OaCIlAkO4TLx
# DATA KYCdXktR31BOK21H0DkDpklk+iWV+6rufEDeL0dWgi6jmHW/5OmBpiX3EmIvZqTBcsfZLtjBk757cojhtBw0zcOjaNGTfdk/L+VB
# DATA g8+TmRgIlXbQPBwnEmzKkWcMgVWwiKgFsmEHHpifwdNFJRsoE+Ss+mi3Zz4LrJ3gOjNvmlnbyoFcacXrxZ/46YvmezjL7SpWARxv
# DATA HcLGKWHglGpm4FeuvRy3IH0cLNHCS8XksWkzM3BS3apslhXMaRN7Cv+z32s/d3Ru5XTv4Mz6fHLuDA8IXlHSaTJdXPPoAue4DZHZ
# DATA MA0JvRDMhivfgiVbw1w9iT4n/VK0tVWGzwZ4XCfmo1JIt12L2n0xwmA3Sdt9xf8rXRgstbZY8gbaRNEgIYLtnBsw5BkEZNU7BQDV
# DATA +GIZU/X4+XmKQodcNkzsj0dkF3gE+ggKJ5qEPk41GGFHxUIveuqcw1rn5OGUVsOaoxqLybhaM2jz2J8y9ncwEZWCWR653IonaxiV
# DATA TJcb5ubEdxu4lBoN7H6jAYu00eABsOL9yI9rzoDZ8oGcAG8LcZhqk9gzucf/5cWvxOb9jGJmCpwCp0aQ4OcEfcEM4sD4EUiFAZOF
# DATA oFObJ/kwO1p93B4mC1YnkndhVWDry9E72Qn/Anh5/nlvk38gws9fbd67ewshvPBuyYxlXUMlFqbranf3OqOWRFDEHFx5LeoiYgf2
# DATA PxpkPyPAIorhw3DeUacTwQfSH3j40ujsX3Wk74tPCe6H4VdUwFHZRgD6hCKlDbpMsUd2oroXnwBS3blm47/853//Uf8TlGK3A6e/
# DATA IAVp/+QH+QYAhlxZXsa/4j/37/yVpSX1G+8vLMwvLP+XaP7PMQAjiC0Sn/8/dP5feeUVIAaCwpMvgYx6xihjmbSQVKxtwFMdZJ2s
# DATA mQMCHAXXL6SL6euL6dzc1iGEL5gFMf9oNDwUZx0ibXJsHOIjtw8gV8th1uljCN4hkEDAcBVPe6ODwzkspMTCaOvmeoUApvezJgC4
# DATA oR0f4AF0G0FHDncPm48y0boMgmrAbN5KRduyASIPtARbsAvsAIAQdnvKF2LPPOgQzfpxtjciUBQAFQSumABe5wBkfNqx6tHAeGta
# DATA fw7FwWo2Ov4zUU0rNHHvZ/m/w/5/7crlBXf/L84v/ef+/3P8F4/yjIWE+NrcnNgI+TA6jdYH7fyoebPTRmUEXUVjjOXCbZ3Ef9nH
# DATA m9U9LBOXrvG7PzsemsWApTrOdsmgVFJf2Lx5bx2zxt3DDKUIcv23WbJNGd9y3Dk1mSrBdYXPa4CHKRhsjkeRieK8cCB+ntfYTb+4
# DATA AIgropodaOH+qEuoRYNslMPpmAx6xyXObyfzqfeOo7/4C/iTcvo/CybC/BAG/MSitNbawWvZ474YoJUhvtoFvvD99yPrwRuY4vgW
# DATA iB2lkvd+vicEmzwVdPUAcBdEJTSm8s7771tyxUzvXIoWZK+4KHO5uR20V6PkQlajuCbgf08SfDuqvxGsCq9LYqTHc3NNABaJ1IgL
# DATA UfdRG+SphFZXGbP0yBy3cg5AR3uh+tPt+crrzcr+zunVcUX9Xh5XltXFknhw9fXm7o51R/5eWBy/Wk2HWT5M4Csw/pDKxhg4SCHT
# DATA 25cZdi+QghNy2sRQmG7LsftxtLRYAmhlsTJg3hj3dq2Lygd5TtEBI95riU3TbkK6vWsSaFSsG07ePnElmeWlKy1IhuCxGNGwpc1+
# DATA ewt2XJ4CHOD9bvvnIyG7RsdwDtbE9sb+jqMxf7xajTayfCS+jRkkoyYe2BWUKyUcYVl6BsHncI2eyBR2kJQDutMDGNdB9qi3x+fo
# DATA fjRoHxwO81RNm2qwWGYX1P6Sd0tyhnHw3aFkL8QIaUm0d9jsHmSta9I2jdyASoZlYU1QmAJ1lbIvdcR0Qu11PYJiQguGEGHmYfiA
# DATA FtWMFtLahDkrR3LX1vSmhX/Sbu84gYCphfnoYrR05bL49+qVZTznwLEXt0Yt2k7TlDYQxypac7MFLFSv04oOBk3RHZIx93oD0fN+
# DATA D5LKQIJnAKAcCbZJzANCriugylTMLbAUsrYeZaZuwupp7im8SgTltiYZeLA2rtMhTTX2kdmg0ITK3zMRD2McaSYKRl8qXmjtnsKY
# DATA j8s4E6c8esbgjcfWNDOxFkdSChxncspTJs68AUxbDQkvwD11IF5zZX3NCN1rN8Vk3gEj036n1xsgAaWl0FrBPFgAno7ZxxdwMtWL
# DATA ojkFFP56dApgn01Q8dcAHT8bR2JBiYLel+TL/ofGpWhcNrx5gQiVxZ5udg56YsMeHomevL0JbjS4hiYQ2Td7gzUiS0FyC2jJ3RYq
# DATA Tk3K692UG2qv02wf5ddM3HfRLLoL8MliFshVQ1ehP3Wqmg/bgTuwIzogtsIeYO+JqqoXo5Wo1d7fJ1hpNDogfLAgOQ/FitdkFbJg
# DATA 5YKMwV6USziNLlajsWXo47aJpUu/0J+AznJYC/CAjwB+jnSzbp4DxgmI++v7PJWMj1r7RdP/iTvHJP2S8kNdNbM3aseY42IxPiWV
# DATA w8w7nI161Bmtaxv7O3HK+Y6rlRqA7GNKuWsxVV1rJKZGEGmJg94cHDyixN91SJsgx4fGhWoHDEqxbwQbcmovysBI9oizhCQGI8i7
# DATA kRDPez2lqt4lNe/1lNjd62ne74Bcl8YA/R1dvw6Z1N6oR6/BHvf024KL7Q8heTasx0Txxgha1uz3q2g/oC7mVclY80uV/kFcSqk1
# DATA 6wel5DRoTBWd6BJq4yYuzJoaJ3EQprdWtlZurGyuNu5v3C4LCf9xLVosT6lni5DQ77Q7gjeuCdLTmAf86narkzmPluiRV98YqFK+
# DATA d5gdNann4utJUbNKaZ4BxPJ6c9AUS4pwIvBdMbVieGMMUN4DmmZ/CSgoZFYTq11wAwH8Fvy0Kc8kPNfmUpU0xkbDczmQW+xnJRie
# DATA NpCZ9t8SowMsErAiRN4is1+xvyFKCd+bRIjNcdK+F5v3b2ze3Fhb31q7d7exde+d1buN+/fXbtnFV9bX2T+j7GWamFDdxup90WSs
# DATA VGtzU+AoEuK4xD5yUmSQ4YGecky48SoOqdyAuM0EdU0zGsoiLOmzL+AWAlOC64QC9/ilAeeD1sGvMEW2hsvwoD/CKvDfnv0ODYxh
# DATA 0EsXqCnF8DE5do/bw5vo6BAtiGPJ6CkDIHJfmRC/in6DuJ0SknZoh8PR3qPcbqd6CZRDq6Es5eTxtbk/g/6noXf/96oKnqz/Wbh8
# DATA ZdnV/y4tvvaf+p8/l/53HfkoPffSuRnT64CaVexblCg89YklZWUtIYFhDkY2aQGlvLIsr0ARJH/38jkEwAcXrk57V9rAwCVCFhlk
# DATA 8hfYMtVvlQdF3hlmR32Q76jC0UAcSbsUvSlrBb8WOKznVNUUjMHoFeRJh07M6GhOGtz91iyoqhJEVV/fvXH73s13SjqtJICntiin
# DATA ZAsgDTiXGCWWNIyoBEOPUKsAQk/PnQxVBtQiFEo3G2ubG6tvJSaQuYVsLtO3Ql6iUKIebRlN4rW7767cXrvFpwrAf9jQXg7CLyG6
# DATA yQ8BW8yZBE7ncajEAZ6Ju0lpHIRan3/ttdK0FumWNO7AaXVjtbG+sfbuytaqlQ8AjyYeUJ2H6bKbh0n5Sc5Z/vs08/ivlQYM7/AS
# DATA CRa28usY/g/4FP0ucCo66gV/IqZMgkwkQss19bxCudFyGZPzECEXS9lfOewUNleXlC2m6EhOcsE9kNfQicX55asYgfzgAeaUMstC
# DATA LGhv0Er2SqAPW4JbfCm49IXF1ygI0nyrNMtwUJAyclNYmt1czIxjGKfIDQGJAMOjfS8POZgESeXiYqFE6cLamSmAeDST04sX2dNC
# DATA Bs9iIIsfID32dq6uTiakP38OoPBoCcqzcluO1d2Vd1fWbq/csLaxjNOm2F/zq3fpyWY2BAVObn7/rhPc7damsiMgeTBRMNXnoOtw
# DATA j0lEEh/2clTI7w7aLUQkiLvgMlqyUh/gN0gh6rZW3CXfY8jZAbsaso+7Iy3bF0odFG+vVP6mWflbgPLXPxtpZUfQL7FQxzEp9s41
# DATA 6BxAXzD4enlGMfgd1qoId6+ANxXSKS9R9BiTF6Z3nhoMniDg99fvbaA3NmFJKDds003K+L76CaljsB3mPqY4Xwx75zbKR1iXOE9F
# DATA FfJU1aRBbkPxJEXJzZxvURmiI2GUvSIzUBSWAo6BuAfXUjcnryVAqrz++SijdFBwsT9oHiDzoQqLI1d9FYHB6Wv4EA5/QRvmX4bk
# DATA 2B27UJd9UQHlvNom1f321tb6Jte8sfrf7q9trN6KrVNH6WwHelmXZdWC0q9v3LuxCmRMsFmkt5B5s4UwsTIaHvYGLJPWoviGEKgF
# DATA mUFEPFf8e2/l3dXGyvoanTRCvEC/92ApNRKMwvoeoLCqFUyKKW7FdvzXFSG9HDcHrawFv9BnLRb7KZ0X/7cQXwuXXB/0BLXeidSo
# DATA grTkaC1hqSODBt+jvjd3cUZRQl+B3zcJsa0DQfNlle4yJw0qIC+QgIbvpfgvlLsKWlUhkUvVEKvWULmeZ0q/tp8B4ZgyRoyaLcgn
# DATA dxQw/NnfPEbRVyxK0EU3OzVqBl2QFg4NW/LDae+htCfx+qFQn+YeNID0CqB2BSavPg9IK6Puw7y+vQMPgAxTsxPqDj5Fi4ysfrfX
# DATA OhGDCa9fquNjNmVda+8ncPeN5YuY1gf+KZ1ag3Yt0C5ZsWjZmNqS9iEP640RKGxT4M8TvC+E4bEaZvSNq6NLHCX75uLi6Z7gg6mi
# DATA UjrskV4LuTnBzOnhIkfV99+Xmlq8vlCvxz20LKOljgqlakqd0uqB8Vpw6I0uzqk9a1chHoxlQoTodK8j9qBcfLgeoe/juQQXd1Kq
# DATA v6EWszR212nakLJXm/12lYzhVWUML10THU+4/fKu9EOFHrBquhTogIK8uSY/ywZw/6tFpnLjXVF9Xl8ZDJonaTvHvwyskJeuS8M6
# DATA /035r3hXNP6C/RLUUwo11/ykeA3Kbc/vXCeN+MwtrsaXMOI0u7+xdlNGWMjKWLsuCE4pKSmVlZgXV19l6JLIIdNAqVEQ7U8AkVFp
# DATA p6DUt+R3SZj7n9PdoGYKD4dyJMogyiOkmaHkVqQL0x9AMHoT9hZzaDm6LzFkrtqqvnANqAz6L6HIIArsZgmHd2g5gAUYPnQEXaGI
# DATA 8rJ0sGKWqFiC8oUM/oYpYeCtSYfl+spbq421O/Cvz0+haC1F/3QrA8G+OTi5JeNlEsJKgZy7Mj0krgjscoVE8P1eRxBoK02EjESj
# DATA RyWOcJcqMQie0w1mxoxUoIjiHwfOg7rJPpGONHD+YilLjRpi2ROeCSub1ssw7l6WF7SFBSovlkVI/He5bP5psP5UkOvWCVFDGaRw
# DATA cem0rjuIFJbtYVZsCFysMJo++oR3H5XUytyGKnckfiIUh3+RVXLgbrywAULo6OWoQrB6IgQaMbGDRHVESyul2RrPkP2VCqGRVip9
# DATA IX2gqJMxWqmJKkitKI6UKxoDvC8mFBdYrAeBt1xwLKRjvPJ7Nz3kjVTDm+qn6wlftGVh1a/cvLm6udl4U+xYYG8p1SXK6UR2QE+o
# DATA AXgw4UwR8eEvCpK1QWeteF/Q46wFOvZHINHLMSHt47UoP2wOyPsjoqw7ggKdGKmEgfoZXveUdwwkiDmdcDSMjMWJ/GwkLPbsF8x3
# DATA aPPHNaNncWDfiwLY4fGcTKADdelGAcnB5Gl5IsO/qBkmJDW+y/0mNC4J4xGsqDc8hBwDBfXYacRYli9H+JLOVGQOTAo1QYoHKeRf
# DATA ULlp5VhZ2CLYCsb5IySW0xinSgzG6XgsTxDqUM3JBbsdmyg7IDCcXrwoSbGEVzBlZU7/KfMjqVdB03DxIk3fOCAsG0OnQfrMigl5
# DATA 5DRGhynRdLmgY+i7uIY/43LkLZsyrxl9VLpyo7hntpqfNygP3/QtKM5LqYe4A5Ha9+9u3l8H9YCSNX1NECSfMjHPFJ5f2QLzw+C+
# DATA kLKnrNHN5avmsvCjwyjDFBwNxD1TT0Grg5pCuf0RA1gf4ACTa2l5oEGmnkkdSsYX5cNtiFmTX9aHFd23GnCh7tCfGYf75r27b95e
# DATA u7kVGGZzdDEs71ScbUNQdHTEWqHU4/T5mnzHGPfmcNgE6gXoGv7KQOj4WOZwtJM+G+MgK+EhsHsmH/rtHE+KujMaBg60CdSMgp54
# DATA N0+2L+pvwiCXSt5uVl3A2DYubTmMIHIP0YcdK3UcEvwEn5SlDyCHOdbmbOqlFidlAeOVadAWMReQFRTtVenulWW2HOB72zFFOkB+
# DATA OMeiQEkRyPsQlWb8AtGEnQJekdoE3yzLF3Bv73jVcRraP5v/P4ewfu9hQJPtv4uLy68tO/bfxeX/9P//s9l/N0+6e0L27oKxEIJT
# DATA yNPG9jzuDdoHbcwQ3DRT9ZALns4ngPwVMnyYIOnx0LDu8h1O9SqNsft73WFHXgA6pHhDXqrQ5u/VhgwC/8tYi99Z/QkoKDfv32is
# DATA 378hCH3j1r07K2t347mVzc21t+7eWb27hZEPyIhAvp1B/NPkeo3cPbajB8OdS6Xr3uv44GI9vfhqDHQsvQMWvb1OM8+jW7gd6ajR
# DATA p47KtCDGhQhitzc4AmckpliFtj4+fE0xnEgjW/no7eiN6PLCIvlVslMW5D1+kD948F+v/+jB4/n5yoPHC/sPHr+2vxMzCfOseGbT
# DATA Y+pog1XrfDw6ZgSm0YY9gu74xggjyLtQKT+jLYExYMhcgEgl0fLyUtA8cf4OwpvUQ1VJSnqoJG63us1YnSeltAP5b9k0bUnnVnQ/
# DATA /0ygOivEWS8OA1YH1od/bM/aelAJwJrAb4HV9zJac+M0lgOG/RO34K/oWIvSs4FLJKRaxBTT+hca/Jz0aqCi7nQSJ8H2/9feuza3
# DATA dV1pwv2Zv+JYjucAEgBedLEDB+1QJCyzI5EckorjBtEokABJxCCA4ACSGJlTsTM9na6kkpqu98NbU9Xd1TNT81lx7NixY+cvUP9o
# DATA 9rrs+z4HBxTtTmek7pjAwT77uvbaa6/Ls8SOWXoivWFvfACfxL6JAcFqPCnyVWKsemA4Ynq1IwiJ30KD7X6iJf6IVr87y+fyl+Jb
# DATA udq7BNVzklRpq2pUy8tNScaUMU9OJFqukPrlb3Jd+tJVBZbl1hItSyWWlyv4TldAnXzNGv8iD3y1/LdisJXWfyk3b4hHi+6z4nWa
# DATA dsiLN/9IWYBDKiGjiOFwI11qRhQ0YsltZh5ZbNzkZoE8sXy31PApwAjgSZ4+i9vR6ttwZd97Jw5sv6twA+I9Cigym8PJ2wBj42xV
# DATA 8K7hmaiGHFiVk4MayzfqX1SY38FoaeVWdJ3+GL8OADkLVmPZzwytS83vO7SyEryY5VtfTGHZnrRdnyFjCDei5aK52aB40R7m5WiL
# DATA 1xPqE5vh+45EBJujD/pD8kyxt4P0VamogGdgrO/HM7zV3t2RRLm2U1/dm0WxJXnnSKOv9o0U+gq4paUSmyKlF1tFT42NsiTE0By+
# DATA z22W+BmMrVX/kRiu8X3zrqcSvQvv9gbHG1vOFk3p38Pt9dW9euvuw933LE2nfOWs1+13mO/xaptrK72SEHcEXJKSAhJjpmOSIk0C
# DATA ptGZ5DCxEOHCk64EEfN1oZQke+nTvrm113qwurl6T6mOlL4wI4u6ya7Vc59n658sxq1bsMqEkfjmoRiQvzAJewjFk1YDQa6MMjb+
# DATA 14LJHk0FE1TMgEdS6liOvldD1oE/FuHb8p008cSpiwV0OLwDggsd0OiotFxaXnlDOSrZnlfYbKhBozEeb1rX+Wfs/BuXpBfSwdei
# DATA p3pZZQLFKgkC/g+GWIAohucLGjUP6zpX6h3qIqW6xM6a4i+yTbN6KuMeAkocyWAsCifR2Kh4KHgmFdOS8nDQC6EIZc/h2taD7a1d
# DATA R20b4Cz+7Y71uBQ5I9XzxaC6b87mtTgEy9mAyQJ9HR5j9hTpH+n7gmtKUMQZTLwRtLzgiJDEXZslnjhULmRQdPKGso23JWnSSsIh
# DATA fyBbaaMZasrymuV6gkBnbksN9cWuFyaFUEDQ/Y7LhOsK0HMB320QjnrTUffib1LdjdcIfOJbeWhNZRNNuSPkA0sQwrIgCd1cuRw/
# DATA kAKQxrVk7smTyVQkLYWiD3jbp82m1Bq4c3uJg57mCsvINXH+UTetlTQYGInGXfSccZS6ResA40rSW5E4eVywIe5z4FXCt8Sa4GbL
# DATA xcZy03I+l0B4jSpc/sBT8Zoody2+ZtDRT6ZDFA2o4JKZeKcjH+NACliyJEVW0q73+upVKC8E2qrqArtKQ7TiEqtXYpOtwG/fi/Ba
# DATA WcCa5DUSvpiZ2ONX42JuxmJfDs2Zo24uV0W7zYDCQhYDZRROqjgHUZf2qlQ+YUQj/lZbLuLkG3NtOmkxWclcKoVZZKg9XbAHmhxp
# DATA z/hHV9NeX59GpSG0xDScapJQGZK1P6v0qPJ2sN8/urDIpMNW63yU6foqZI/0AI6zGTbdKSGZveFUHzLAZvBzw6/ENs36LR1FoH1F
# DATA BTS0WQ26Sch5oDIN8UZTeyqZOY6s812+5SpRF+Y81pkUZWOkTUS9BkvOx13UB7KOu8LJLYoLYbrg3N0WeRitUXUSHEGl0JAKRkCc
# DATA OIhBV4vp05w2kTwqVAXxA8lRJSYl8YWD+LSXJOjvY22mpzEOVohwPGhxUaHQRfGIe3bSfSIbkFlgqXyvcy73obY7cNgKYXrUMASA
# DATA kbTgJsR3Dbw46duCvqP6l2brrpKyuzmsQF3JdBoZQjarzcEoTP5Jg/D3vjGB1IKnczGFOazEMFcn3Qk/xGuSXAJ0khoh5MmOXIPz
# DATA kLaF3m34pZtQHXWoodexmV9ifGd18149xNj1jpKNU58pyZnzzKc+S9w9HXYAV66j5f9Ls9MsVupkZmRxdiHNMSaDOV5SqjU6K98O
# DATA EtJMSXcuJu2Kwlm8OMSP5d0xRaRO73r6SZk+lspoOCqI5t1QIU9qDnr7+fXhQSHlkNTyKrGf64BElXjvsU8BXhg709NRolzeuoME
# DATA nInayWGvR4pviNIDkJLaikytnsNtkRtAZg7zfxDHnoNC6CDFPfCKfZMg6UUJeoaozPY/aCxlGVOpjztoVjY9wKAcrM1be9r1TnEg
# DATA MzElNWX447cXsihJ8ZFLDYj7DX9UGA645PLSiD9ep0KrBm5cUIU6kV+hG7PfqORt6u5svefe+GXpPAeLSogmFYr0IFlk/aC4Q4Yy
# DATA pJRhYGAmR+f4W4UinOZWR6geW3NHz15Mpcv1UjILUBHXloavA+wIJfBISCOU4lij05Kdtge9I5BCOGGZ9jBsWN0L5iCT+aXwIWzM
# DATA J7j0nOEMM2KaepDgueX48eq8Zo4kZlRUNEWmXI2cewI79rakjrnuYHqKYKcFSTR66ppOQrUJukAbig9fu64bKOhDtxhuKCCyGuQT
# DATA MgHiygIdGeMOb9B5ZBGj0ZT5TGkjTFmFME0wOjnX7mkUFrJr15M5+01eKplEz9ZbSiNGO+nW8SPEAXprKKljDG7oiZCbuc55l4pQ
# DATA mQzOVU2TFZyZzz7o0ZY7HZCqf2H+gz00t7kXRxtXDaaqrgHXrfvCXwasueX/d9o7Zny/K3UBzPb/u7l88/XbLv7L8srtl/5/38a/
# DATA V19ZnCbjxYPeYBGCJkZnk5Ph4CZEiW2NJmXBJjg1L4SOtgcaLtPDJbWgIwGL0/EKZHe69vgY/e0WlFfg6Iy88UCTATtXeuLJ7xTI
# DATA +1O4Db6wG6AHHwNpFySSDHj5zfYLNL0IFy6dhywIRdPp0pSKE03H+BOn67cPBNvzkRDWGABZq9LuY0kr5su02lJFympcoYAleSuU
# DATA uWYq4JUtFrIlXiWgBQlYBr/mrsZ4Vd+FZ7wqQyX0q54t2dRBc3y/McQaBP1bYCQn7THikawoPBJ8YkKSiAdwJursc/JKK4ds33DT
# DATA 7QEKvcFM42Nl8OHhuLbd2XgU3HYxvXFpcMq5yHQjJasTw2mw3aJkT72yCbMBSHyjyZQmbHqeMSvS7nNoKNNqhlqNu1RTGc54sDX+
# DATA WwrF3CnjfI3VcRhM9VDszBrsQvMGU5Q4OTKcpt3vCTEp0RvNDTpLOKISAy8vDZZCj1UsrQyneKHtLLWwmCUJddXSf5QyJsloB33X
# DATA uV6Qo2HEEBq8NHZCLJRTYn1zF0BWjCI+Hk4WFktp9sjeYadYTiKpoWTn4A/0VlPd/qVqmfLRkdO65RRt3WquwgU5FfTkqQN6cv7t
# DATA gp7kcCSkZwXd9ZLtrMxEVdKu0mASvHXrpjPgmva7xql6Y6mYbj1RaZdSuAWtHyX7mwwp4XQB/2uQFCjMHokZAEZt79YSh3Fn4+aU
# DATA gr9jK9RzDneo2YRkb5FQwCcSpWKdMmgixVKtjUMccVGLnlrtic5hdBrtaw52k2G2HHwgWnx7Z2tzr1XfXJfP2MT7CPspXiueuz0a
# DATA cJNen5SNDES6lhEliPaHy7PBBSfoMOnyfF+CowLavJDMMCi/YPWTmnk1WkeWITHREvb9ah+Oh0kSYYYCFeytQtgmQwQ8P0TfSkxg
# DATA yZX9GGD44Sf5CsfaEgaBeE5BMAddEHzJl7ND+Ojt04Pe8XQ4TTgul6NoE/ZkhrekhtKcDAiQxx+wvPGsxvRIAe/hyzFD8heMWPyC
# DATA Uc/ca5b2D/uH1NQgJwb3YOU4Y3moks1EdyqwbiEriwo81hte0rKa3YyNdRRGJbBdr9UomIe6I2HuE44J9dTfepeJ5VLIV6oRYF0A
# DATA mvUoHbsryLrVxrTGyJ6lEk498ThlYrDKGtmkCe+/BWkALL97sVum/YlWAiZdAlYU3dRGao1eR2Y0bsXMBgi4oDkEmw1Ml2hJnd9H
# DATA MG1V1fDxAA1+WGVlzIWq5FKz1KSklSeH40pvuNgfTsCPelGHC3twMJaTizEJRMrQ1oyVHXeFANLje5TdqUXqVHlZef5U7bGgJk29
# DATA rkQEv5NWyLP/8/ls6oPK85+f6Damv7h6Zr3EM+l+0j0FB7XQHdaJIC944AMSj0DeG9UDFThPgeTQhm8clr/AQkILPL1AwK6bIahO
# DATA Ox08FJ1dBsQv1apQm+XxwN4YVAqjmWt9wX86bWy4KkeU0f2i8gInqBAINhZiNyTtRGmkZuBuiK/unhSPCo3rxktNMoTVKHb8sD2C
# DATA LGKt4XQymsqHE8Kdqi2/saSYJo+ThgWKUD1BRp5UjvEn8de6U0DThq0NaFjmYIriEd4iGSMTPk5R/mUglGQypK8IhyLBUBDi5Rzs
# DATA LgydYnibUuIZ9P3CXlOqSYx3MoB4uu2EgPsLdsKjGPK7TQ9PIuPGANktn//s4mPASYouvn7+0fMPMSUmZND8+PnPIcFldPGxTI8Z
# DATA O1Dz4EL//kCwiuio38YRM4LTh5iWmKUOfllCPyEw0yfY7O8vPgf4JmrFyarptwWZQsD9ZgiwJ4Net4MNGvBQ0cVn4v0/Ya7OfwQQ
# DATA c7+OtfaAIUYBxEjKONzRTrt7iuaxmB8gnJWJP/VpqE7mEW12dTJUPfj+F5jH+WeYRfQjQLsSMxNOXip+CEx00VlZRY1olwVipAyF
# DATA RP9kyCAKEGRJP6nrcG8giUg+AkJjOC4TfEtOwOdpXf11ZJLOxbPYTXgqLxR+ytzCUXzxPyidtZiOTy6eydYKT9WWOy8yuXyGCF/Q
# DATA sV9g2utnAIxfol59Ej31tu95FR7C+M8rkZlTmwHtBVX/UlQILwMyGGRvff6R7YyrN5dgFppLoZMIMJwCYfSgisV0zfJiQXxIGcdZ
# DATA KxQUAoZeX4OH9ely7cHhiX1j5NmG1S3A9D7DFLiQJvx3s9HRUgjdUqE1XH+ZkdUlGfdsc0fSg2HQGs6FHUBSbJqzoIpKHZoMbYQf
# DATA CkXLVOep1+zh//9WDt8/KA70QhPB1KEgrUqRHA6jWdG+L7MKJ6j3dE5Fh5UYlWiiIQW61sOK4w5SjuN0INCTnA6CuByjK2sjLh/x
# DATA m/BbsdmUWCFsvaA4pRZZAxkaC5WF/IgMvC3yQlQpvTnXaeh8Fo31u91RjZC54aNGsTI3iTY8hLIsQCSd/raQClSte88biWQtDlMy
# DATA K38gLXg6XskP0YId5m1WlJ64rFoxXVI9qloSn0vjmcFTmDql5jOX4kJakI0tLRHBMARafJ1IUgof5fJgWEbVwAjTFahnABGGfAjz
# DATA udLjI3BNxDOLPURghUHsco0Vjhi34PjmWa7ZTugN3nVS9+w/iZ36W96cdEjauzWQ0CSPwLJgYuIjF9VkXqxQrgM4TW00/FkQ85ZX
# DATA LFjsKh1B8fCBvdqKrso8AKDGH5tW0UaMu5E86eCT9Su6+sUH014fhB/t7qffnhMOzNbguYBgsyHadMOkpZZtOhX3LaU91NwbVtS1
# DATA Tqqwy5BtTNQfuAWeL1juW7iQBo8q+p5bCG8JumlpNsXMg9JyWplODnHJj+BJIX7tvddOX+vsvfbOaw9e2/1b8m0Len01qm+womkO
# DATA 1yxEfIikRxg4ZFEUKu41mkd2qaDZIwHDCGINzkkpsqD1q3ITQlSyGcxZjRSpnS/4HiHYuZLqQXEhy5GM+k2kL53J8r0pzRX2u/SN
# DATA +Z3U2lgzpZ4as2W3YSTPMzff43bSGhM8p6hQq8AkrqeRK0FdzFsYquAwWbrFlcttuqCVyz+Z9jB9rppvySzdoCazXs34dAcCjN1C
# DATA zNQ3R7MmgzmbGhV7vBbCaCpsKQdksHVi8IhAxLRPuZFEQvdfubF3SkbKAwMXVgq53i5lc7+Jb8lag1bVcV42O2NCzvpYmWZ3HLTM
# DATA FL/IFIKx3ah0tWnWkwA+bMgE4jisylpdRUyQgTeCNTbNWIKOmO5Rv30omBgAJsXf+Y7j7Zdr7CldM/NfmeDIgTknXarCRuZ1NRQ0
# DATA 1XRVjxY0yE5DK1+d6dZqzJXDV1QlAQwTb6vNkOQ9VVaKnB5Q4mkxXCcJbc6U2yR/kVPjzQOMoDdpcaclBzeWlqbIl9yLoZU14QOd
# DATA eUPDhij1KCimlmyhHLtR9C55qqJXo93JcDRClLRjiUSb0KNKtBpJ5oWJtHqJ6DNnl0XLkriLRwhaK92pxAw+QRPw+t2Kt7bUaaVx
# DATA Q7m305WcXHyRMlQAhvi6oIxyhwKITaaKetYGvY4eN3CB8w8Bc7sbr/t+py3U1UDQT+HOUjEcsB04ldTQLnkuWU1c6VHkHnk0Y0/9
# DATA 8KuTbruP0dvZp9Q7WMx8AkWmSdidOd+JR4ZE7gCoa4lvxfTkzLUnpNWfZr5Bh20y+QBeXPqx4R0YWsDGOpCrznbq5cvTPyvNKlyD
# DATA WLeK4Pqg5PgKlHuk/fqa71ifoWovVz7JGSqTOGyrPBBb9/3QMsm1r4m9OZCzjgF5mesnV55U7B1xbyNlueBDnbRFcybp32ZeJ3Vu
# DATA gue/AF1jZGpGL754/vPo4ndw58RHnIsgOAOoACms5EFbD6iuPkKt8ZcXX4O2EhTHfwSV8deoLv+EB/CbuVYmRTORg32Hz+BWv30G
# DATA GTxIOXP1OhXmHNevy7uFPqLf5sCV0JDObaHGFx1MrRd+tvxyUuIEZBUMRauOXTpk8x+pGpXXDtpxrhv/jicWefuTohCulgUFuTVO
# DATA MHOQdFaurI6Pp8DOtvGXgjRyirHXWi1xbLRaReNNMDG22vxKIVZafoL5B3VIDcgkORxyIoBEiCvSYob6SilHkNaz2++QlpPCtkh8
# DATA YrMsfCOrH9nYWPNFWDdojpN2dmSxsQpwKsMVBb7KnDBoeUaxCe1zmIBlOu6bGr/g8MqoOMBeZkxCuYxhMxD9dzbq1lTCMDQo1uQ7
# DATA +AfeSvStEr5VDOOk4KRq7tJkZnoHp6VkukdYHAALkdOXOM0d6Q5/NKzftt8EUrS8RoX7yGtqyOG09C4fwldpuSxZCp/jnKkASTYW
# DATA LIH/rfHz99A1l6t3vUe8g9M10NFB+RUaqATbn4vPBpXVNCDNbVTBVE01SEbU+4YeVjNraTn5osnTrNNGqv3NwlQ1XejwM9/k8LNl
# DATA AMAn6i6B35QpQCn5NfW0xC4B875YtBbaPVotpIBWC5hKqxUHXE+J3aR6SarMHD/ons3OywFmhK6D/joGN6P44l/xKP+UTu+cBiHL
# DATA Cgl25TejgMmUVc4lMoxyjiJMqw0n+tfPfwONQGVkUIVD/g9QO7RfiQQlPuPeQGIkbPpjfPdDtOShDCdkAhTpSpF47UNKtAS68n8w
# DATA coZjzz4H2kVbFrYJCLRw26xBeAY5DRikeEYpkQrLfxkBXFcZ/4UX1SuHf8+O/1peur18283/vbKy8vrL+K9/3/ivHQ3zjok6umNC
# DATA 4CDtvhf/lbwpDifBLA96E0jFJZ0cWNpL8sWA+ajxMntii/0Twkjxl48Iw+yLf/bxYXOZkbGP4bhOjcWvdVsqsVvJcN4zpaaS5QXP
# DATA 8nIPACt6kzMy4FYtyGc7xr0Q7y/FlR8PwYEeoqfhIvO+9Gknj3ZTrRgbDkXS7losamQjK06+UV251VS40ofDMSCoahggDELXHq2U
# DATA 1s2AQ1D4qp61KYml+EkvZQKQmhlhGNdgp35vY3dv573YxncykZ2o3uP+8KAQX5fYrpZnsvQICTQ8T+OGx4AlqNnB47I9SDaJWp3A
# DATA AudJm3sP2l/b2ln3EzJDTZlQtGrNfEdMcpcPLJ0BjbugxgGPtCuNdLJXzwMTGhRljYgQH3PXpJltUobJhmaD7nojDWYUJ1fgx+1H
# DATA 3XLQHkpwHVAQgPZ5iwU7+FCwJ8gT1EQ7N2z/9oDwuuAqc55njFpgf6GBZl8FODfEoPcThJAysF6RgiEQACozJH0sauYtsgmX7BQW
# DATA iiW9EoaxNGl6b2sL4CvfQ6Letd2iqA4Zt8vXURuDDI/QdqeMPubaxXp4FJEPKen9T9E2wNxbhqGIC1/3SftQUqxMWkds2AEEz9oI
# DATA iuhbjnMZsiPzeYi3cZjhudF2+i6xwUKN0gHq0M3PhLBO6451mZK8gZX2sJeM6q0d5TVruhSUjA0XF889/oUvB6MzDKV/r5MY1gvL
# DATA qJBiwZDxD0U7QGEgKDmh1Bt3ZDhzII99u3wEQcNPl1dKd26dx2HHRKgpLwtf29rcW93YrO8AZmd9c2/LPkgUIc9jRLkOHSAXfjE9
# DATA pKfTF3wxH8PHhO2mF2AxheNhMGhvuJhZMKQfV7EiM5qYJ6Tk3I+KRXkDmZXFtYx4ixQrhz4d5wiWCYTFgJc+TaihQpFxBAahan2U
# DATA sRS5YnyC8EBGlRXIbSeIwY9LaqjqmmYMp2M4CChEpB6kmAPo2Zx37pF/HpFrmQoYj0NocsExshNjisfzQgjOBj1M2AsA/rCYn5wH
# DATA gQX1pg2o/MOWHzNlihObHMCx9nOoZKPxcGo8cdioLDTBUUo00gYZHK5jOzzUlGjFoJM1zVTKOLxUoqkGTO9oU5AOmGcHgEySrKGn
# DATA itco4zrAZU7bw6Qic6HGA1MJ7EMQYl4Wlrzbk0IxCysxb8qUQihnihlrSjNDvvfw2Cu/vLS0VCxmwydmT9DWu+IICedKDnn/5shN
# DATA XMwJ8k7MrmHLgU3L1ZDDdIVAgA5h566UQVUszEyWnEs9G5JhFhbu1++trpFsSWnOd7/h8y/vESgxFNjegYG6KKZaQAo8lJTscjqz
# DATA a47Typ8JCRA8HY3wsjyjE2k9pa2Q2kMbsHZmT+cNNy0qLIrjrqGsaY27QuyDu4J0jahKd0TpNJHtgVf0pXuNF6D8w2ZAFKQH/ju+
# DATA Y8rGi9FeYE7GMzOrLe3aYcAhZGSqyxHhrBRYLdOYR5jRUqLg8GYNL2OGYRieOmlp0XIg8LioTDkFaQ2mo4OcVKpiO9Sp6CfKCRRQ
# DATA R1oeVZR7XL3oBeUbvpxc5mJy1ZcSNxT+SPvrWMK8sVHIZ8306dnoGBhWacBPgSkSVeXAGLDJWX97xelFGJ5HywK+g86s7qk9QC33
# DATA OiYel/61mC9SPcjj8/meXSIi3eSgjmISDwt7f6bI+DDHzqbM05VZNw7vtjHHTSP/LcPy8274+WjmvH34Nw+YU+Orw88orwDdJsKA
# DATA 25e5Shje4UrLOC7MvFw4984cV4sXvFZc6kqR9zqR8ypxddeIzMvBFdwx5r9fpPj9afJYyHkTyX8LCaCEmEgS+sqB+S9c3bR25BI/
# DATA ClaaJriD71u3k6wpcQxVmTPkyvOrhbAoqemVXdaoFiSfdV2RTMXa+iG1JLjq7pvSmtZM5ZL7HJwRlk+kPxTmH80SL5CaHmzc21nd
# DATA 29jabO1uPdxZq8dWoK30TuLwoxFB3GimLtZWl6dH7nqZ3H4EaTYIFsoyWuLpBpVrPTqXtM2C/NCj9FdqObh2ygTgdlLp3x5s7D5Y
# DATA 3Vt7x7cggm6d2xd8GYmbDhjpckWrQ4iw+VfffVAylh7aqHmQLNCCvCeiqx1bX2TbqANtadOMhXXkZ3Sjl8zU6CmC0ApKQbhKeYRW
# DATA utWu2/Q0Y9VJeZnoHAbuWKqejONYoLLrnLkbIHEbGZHrO/X1OB23NM+lyUXCyTNru/WdH26oXfgqChRJJM5/NHuVCRlKWr7oNE8g
# DATA Dk5MQXQwHj5OUHk9mk6SyoIn2TQCkUvXQxun6aWTDGlYZ2emvoQJ3xUIUs4qqYURD2TOPAZobgmZHIiAtoSPtJoG4mFcNPVIciLb
# DATA 6ox7Dd5P2FMWrOR3gmwxNwDnCljwJZU0XBFjkmtOzljXtR5A8+hL0zweuK+Y1jmLIlcf3N2493Dr4S4tyd7qzr36XjxfjkBj7DpR
# DATA 4JIMhPd4l5NrCwUHqiLGEL1qIERPeQJoKxI/wrvfufKRmYIgLEQBbm8wPT1Q6gy0WCMfiRgYjTHYoPU3FayIRAQfdceAo5AgphAi
# DATA juGmxCg20BgpszV4HGG2bSWSYw+47dxaif8gygjLEngV2ghjW3l2RaMxZvK5AsJghkxQtoqQVSWg9uRwZJSCVTuAfJmDYw3buy2W
# DATA T9y/cW/B4kKPuBB0ij8mDB1sGeZEYyVdALy/dKczwCmhRRMClLOLNCXgZ+/oqIvqmY1tXfspBFwCWGfUxn5Wok08IYQ4B3TcHhju
# DATA ipAjtAtwhUEm4ciQzv7W2hdve89ExTM0EOkNzFIfSIHUul0wF+Ez0hE6jB/Rw7OmSvqigy5m9tB4NZWHcQVPlc8j6wSUw6Oz+XSt
# DATA XqgTJr3zA8/SrvkzAamUDmC21uP8agToV6M9wSfVgsAGIycfyVfl8sF59aiLrHecnPRGgFg7ILgjedHqMP6kZ1kKnRbmrAbPDF0g
# DATA dHLkxPryjQeBDO8QR9GGeN7WZIjUYpBCTjOB3hSXQBpdSMHxVLYfNvZUXOuPSv4eTkmfltC+Rn5axpPh2LFVqr68Mqd9ya3KkbM1
# DATA Ing6yGiKZ2GxmMXrgoIoM0xJ3UXILnwJ7zqivADk/ixgfH5ow+z4mc3MrBJEwfTYjA6lRwX6Q9lRqVdmrmQ7JimPPzFA9iCfhrxR
# DATA 5O1r+ia+gLinRyHFPOkIZ7jummeUlET8tcwKs3fvcS76CwNNUisZ2zanFeSFTG3c6CWi/Alkhi3gdJUynTpdy5D0MPcPV//S413S
# DATA vTSlUpqF594W8sPMya/WcH01Ll0pfaBXQg1rMUw6R5TQJBvw5Z115EsvUcPZzDNuaCgGi1htlBiuJ4g9Y0i43kuoWjOcPNORFTC1
# DATA ri7Ij8FDRGY+tkfPZ06wR7NPnpn+JLm8SPQoS6pD8XTQftTu9dsHBLISp+mjr+Q6ma6mpn5h8kTqYMzB2eLRwXDYN/3T1ZUkoz6K
# DATA Xq7SOBtVccFrOv7rWKvupv4pq1rt/5NK9ucBkFR1i253zhgSRoEsr0hMEwBr4Jy7eEScDgW/Gw56h5iVm8sTZNcJAFp6hb6nqgiB
# DATA aIW3y9xbxfbzt2+Hjmf/ThcNvPp3f8MUtbQx1qWBkGzkCu/9jJ0JtTloJUFo/JQhWfX4/bD3fUY3bOSOLHassUAlFEamenV1/T3l
# DATA I8SnqqXAVuHkWmetI8y1cIc4Bya8dtd4JLlZfyiu0/n11VvbdbKG2GrrfHp2jfZg9Vj2NqVHFLCcJZkA6oMtnDgSSdNuEIPwqT2J
# DATA DIGNYgXisEfxZnlpSSFOHA77w3GgWtNObJBcVl9VLxisQqFbBPooF0zqfIq+qOXP5is1XnFT0JJcSVKVCrowT2lD1TcRNxbS9IEG
# DATA T66uAjdFo+0EQlEAXbE3EeVYHQhQVGBC7I5A44OZS6Wyb5Z88GeLAWtDv2oM0xCqq2lUCVy5ZOGZdhY2c4C2YHdj856Eb0XNvdL3
# DATA maTI6q4tjGMEy1Wn3QcjEYufYBpERElcJw5rSSqR1OpOTtoTQ68AS881YswoUAGpJI5BFYZ6hsnjYVkShM7oKG0tbZkMB0miwriW
# DATA nc4ZQjWn6grgrrQmi5GoInrVIoizGoBgit9iKa/SClhDolA2dSm3gwsNEYCOm67KcJ8gP3/qWba5RdtVBt2bZC8D4YTWb1oVQNvG
# DATA EZvMK7XYT7TRau4lVFwNo6f7A9rNmJ2X58S7T1ZvLi0v7Q/Ozazjp0NxKaXkSjTYBg+rSV15JMj/1Jo73JCguOcERaavbAmz9bEr
# DATA L1UAyC18IoKONU5NQMTlGYQG3yBQQJ4wu1Ykd653sTs5XMRyi5pASEUH5EBDLJopYhTV6M/gukLDspdQwx9jMLHgXTWZBhgal+ui
# DATA 2a2qUS75lRCZpgTe6VI45wIa+QbsGG2dUk4yBtke+S0TmXWhhqRF6c7Pi06WLH7TusxgbqT2qfSGMhlXIHt3Cgd7Z3W3tV7frm+u
# DATA 1zf3JD+T2pwckNFpGeopN70RNVgOox2Hs9TPgVWs7qpzwBC7cMNNHaWKy6WXqmpof+t8jEKOsGm7z+hYdJwDNqTg3kNx5xQXuDfZ
# DATA Y0mekpGYIdNf/VU7g0fEEkR0CpnKSLmSwDVAMPL2IDImEc9hrTRWfAJ63cQb4JFymmoYeYjMdYBZh2qaqdVIgQZqiQfDeH6EZQ3r
# DATA k/1a/vKz4ZhT37QBmW3INTp3U0Ny86kBLxHbSw7/7X6LOuBG5BrdKpIFR31XHopOHiVVowq0Twnx1eG9WdXp++pToIqqGZvL+0wH
# DATA 5UKJ82Jo/5yzPxighnYsWOt/f4jbVBLJDXmr2THmEnSgTgoGelEY1MvBxU3ZHRmkLHFzMWlorDJ4d1vsqOUi96l1ULEa5PnVaU+6
# DATA HhEGuxPyJzP5rgY85Fo9Y5y36EEttj/9fD++7h2Fc9ZD6avw+oAh436FfHLnoHgz3VqA+ou5DI879Qdb4u6OWoW1rc23N3Ye1B3w
# DATA DXtzVx3Xcdrv9hltv+EoQY/CclDIOxyzVXpIGU1rKyv5Vdo2Oc1lJgSF2yP1Morf0hAun3LuzONuSh/JuJ6zKaNzmjUU0wFAjfKS
# DATA 5RQzE6s40+f5M6dsjWCsrMoaawktABrp3KdiIReP2+pBMTWulmsMkJLfd8heC7IEErZJ4cbPYBDyhdxmcNZB75FFzP5Bro8q9jpN
# DATA w0o1zsiSwZVM4AoCS1EImqjllueA1Bezej+AqwpBO8RAw9x8Ft5qcC+bLGSeqZixv135Yo5WrHl06nEBglNEk0ATRqnpgC7aXuwG
# DATA XWZs9AIOJPIMXsFIqsxR8kg53wRaHRwbdbrPVTgSY6Zia35o3MyQDBM2NxsyF2bShck1Qwk01SuLCOgSOzmdTuXRb3DKqpf2SzHG
# DATA qnzbhkZKA+PQEnFOadz2mnLlckWiL4gAZvr8+6J60W6HFU0mnrz0epfVGHEAIYQdBXlllTGVFlpeN11DKVuUGXWctpYl5tRaobzd
# DATA ThJ2HJUEwWCBeOE5FN9hpsV31OcgnuChNA4kYhl0Nm2lTs7wT/Ziaj2PnFx+GcV5F9Z1zZbZttjmagV35NsVMv47Ml2ZRbch+jt2
# DATA Q0HIcWzwSNOJdcTwL9Y8wDOKCIP4q6T3027019Gd27dv3pnHG72++UNDFtJOqeDJ0QNFdL8wjv8uEAZeKxihAeXmjf1K9vfidyij
# DATA SZa+DmJJKg88xCTlsFmzHDbNZXIcNO3DizKmEV3LfGBrD3f3WrsP7+6u7WxsY4jQTv3hbp3HBuoQqlowjv2Bsui9WDgM2T2dEBgz
# DATA np3jkiyZ3S5e1FKxfOSnd/4Pa6bJoVqkZQznogvaVbJs7AwxoYE0zQtM5kRbuxMtFYaJ3g0YL8oYLrqQ6FA79vZ1ff4o+PXFoqjz
# DATA 3TJTAuRS5sZH5ODONGRHmg3uQNOBoLR3ghUGlRNJY8ZIxB15s77GG/k/P9zYcW/LaX3wnA9gaTp5wDpsff/cWQvptWDOwkyBT0t+
# DATA 15+Kq1ZV9RkvXoFEWvaNMQU9JJjD5fw8I6da6qJCMuccG8dzHpOTJQSO7njSYl7bYsaa+JHJxC5KL5Bs0LXmpE+8Zx5wmc25/7J/
# DATA JDSYgJpGLh7lIeA6k8n5eEgT8UOqDYk+gA3vJ60OvMebZX3r3U2x8dfrrbv3t9Z+UF8XsyVOOhDWsVbwnwfTMX5ZcOk8lNtT/56W
# DATA 3TOFYny60Gn15OHuvhcompnCj45BXZgPgmJ6hri5PAFRGjN3M01QseQORXXTSDHHB+xlcgam1R7KHEk3Wx4U2k/zJZrKY8/7M7Lh
# DATA Ze/uHJv4m7BqXd5KNbc9LMuq9Q1lJXwVzmLKeJp0xSqKD/2zN/HSZ4QTyWiYpAvx2fTrsN+H9iJyKKgs/Ie3+YQsWldnS7x66+Al
# DATA rZNXY0u0jv8rt335R+/164WnsWsKk0jZs04nZJm+UKOvXOCcMcuilj9b5eVtb5ewK2Rayr7xPF5Bp8hZiSdNp8j57Ffz28VexFyT
# DATA 22jhZ9XLUL/7IRW+AcGyl9m/ZRnguHJlWMN68r+eZiyca8JTTIwGnPwLGM8uZ0aSmQK5FSfjcmbevauwD102J99L21KGbenbTliY
# DATA yujMfIVEV9OxrWF0BH0d+5eC4kmlUvF7OPxCeoe4WsqC21xRxx8abuch24F/I0EwCKUjJZfYGjmlDJ+c1WIJbBLPRi7JCVfCuBQh
# DATA TIqFq7oz5pp6Dom0DBk2jEyOqGNgxPY8VNqDw5PheLYT5/rGTn0NECzQh6T+YHvvPR1H2ZPwAHPYMiyrjJLqJKSEMRgh8iNAXNEA
# DATA ZcV2XqDPaCsBp10VI6NIR/ng5guF2dn6kVEpkaQR3i5jlcOBw3ZfatqrXY7UrS9toFsPVjc8VSXarfMjuJImvdef0D2pD7HTNVFB
# DATA hfGk5cWTVxGtGnJFZZwvWtSMJWLgUf8WRn7m2J1+ctW9yFw5ib4gVu5vBHW06j/a2N3bjb2tSKobZjXpqhdif5bepXdkDd+nctPj
# DATA d1XH1Iy7zBOj9vjwpPeoyzdbrgvdbqPh4LD7pkxAb6jTXo2mAwRO6OoWe5A1pj3gOIwuGFMocczBGLa9dvLl9tJUMqpjc7pYG1Xn
# DATA 0tF4bCEbJMF5AmzPhI4IVHNZZC0XqQLPCTlpi/IKP7WcwXT57KGXCI6rNXzfmAn98uGJeLGA7xUzMMCtVG6iCB8dWn8fUNTXTiaT
# DATA UXVRA71Xby5RqFuoMCyz3AaVsYYJDumQfAt1yey3BUjz1I7fNaITq+BZJWg+KYNf5qhLwZlCTEX1STVqWO4gqqmio3iPR4gLJMof
# DATA xcsrr1eWxP8tV5/C03MMkXE19cR04I2nDlgEiVvl8bCf5l7i1jQ8PqbA5qdxZ9zDdMRkpCxLHdBwJPWHT+PT9pMymN6h0PLSKekg
# DATA n5R5vPHN+NxtgGJOD0+6h+9jDRMxdzDUeO3BOkqXguqQp+J/j7qApHCN111PBszCIhpbhay8SHVeK1YE9xkUxrW/luHmmBJ1XBm+
# DATA /9ZSdblYrBwiMEOh6JQQPzFygqhQSDTQ9dvI5DmwWT8QvA24lHiwvELBqONJa9Qd94bgSRevLCXx+Xna4Qoz3pCLJa5xM4E94GpH
# DATA H20L9VMZ5O45EdGy+OtM0fG6a3wcuH3jxzJYgiEYVOpsS21C9mfrjafqDdGLc/UWdAmy58BiaX9DHgJXoLvmyhZpylprI+m4Kilm
# DATA Xy7urOgN0DCwy8gziwnQw+pKZXm58l0hoox6g26cgykogyfMzr2t9frdh/eg8KmYvh7c2yaHo9pSjLMo+UH8xlL1DWR4t27drIr/
# DATA GR8Xp50RUrGMiAvxGz1N6BNWDUWmVcdDJVOWIQy2ugj/1c9oZqqLrAe2vNdpzmQXaKZ0TZIszHrw2fksnkzCVFkKU+Ky4Kr3vxn3
# DATA O4d72f7FVQRTKfiU4piw3SgAf10CwytakBX04fwFYHpSPQJNjVqmMjRV759Dg9qZrVGQlzNbtxlUROW2iZ27kU2ELGpDyjHaMyYv
# DATA r/JJP04QVEgm9a2sjo+nsFu38ZeChL4DhUGrJVav1Soab1YEfbfa/EohVhHuQLOEulxrxEqfXtYw0ATSgu79MUH5TPjSw5oMbX+Z
# DATA jruKL5en4z7/wreBMgCT4wkGYpU6u5U/JV5VBL0wfATeJMsctIrMa5p0y8B39DeqiWQjF/NAHoUhzIZmxsyUy0C+ojRE4da2UQUm
# DATA HWAM6dJ0srcdiGKU6BE5MDXhrjVF9nzoEcux9k7tNKRU1ROsk60qNDgyoJhgD+EBghiqXY/FLwma9LEs/oHSiUacgm8VG0whSCku
# DATA ygR6rXWmp6OkEAQYx3pJw4EfDTxz/G7yye4gEeTVaieHvR5DTLMs38/qYTe2FL9odMfCpGQTK4CuYPo5OeZi8PQVeDnJe6lpxKpF
# DATA Tg9KtrYLfDFRc+X2p6jWQr3qWPD01Eug+FlTzPcF/KwsdPRSqtNkYFAz1gK3dQZ1SAAw1dvLLLjLMzLac8Gb3Vky9G0036wcuUSv
# DATA DLaV0SEDL9jtCzy8fMOaQ5oAJmEP9JyzwN8Mwszsh+Tu7uil7nq+Vo1Ng0pYtyuGL7NSZRkTCRqPGO+rAfpnIR2KxLpxwjkw1OLZ
# DATA w5WHopE5mRX+3sKi02Yn70bMblYfwFVH9AXTRXbT8zOiWV2xTnwPRF85Q6d0q5i+T8i9klLbQ0yb5UcZPGyL55fYO/p49oGTPLuE
# DATA Pwo1ndJE0VhqZjdoiABpd0uD3KXf/FWslha/3KFqVKO0dZI1m5ZyibCVTXIac0uIuqJjLTQbtVrYpVYL9mGrxT2CNU56x4MpAisW
# DATA 4GO7X9nduLdX33lQivT3dx5um4nm6Tn9KVAFpYhTsVxviZvYmda1+P4vJHsvXNr5k8SF3bNE0GodWtGunKBhGT7qjsbdo96TDP9P
# DATA G6rXStOrQA1zJcYMdE9chRPMiO6iPadLNaJHF/8UXfzp+c8uPr34/cVX4r9/iJ5/+Pwj8eCZ+Pr58/928WkEz59/JIpdfH3xycUX
# DATA F18+//XzfxBF4fffRBdfwC/P8OUvLz6vRBf/S5R5Jqr7/PlH8Pazi0+g/ucfWuUi+H9o+POLjy+eiZJfPf8lNP5fRZE/XHwZrW5v
# DATA lMXTr0Vd0NKzN6FfP3/+j1CReP6x+Pxr8e2Z6IHT4WfYYVH/xWcXf8SXsYKKe8smHe7q2lp9d7f19urGfZ6QfxV1fS069an4+wXU
# DATA lmvc3Oif8OU/iPLUaGRW9/xXOCPv7O1t75b1vJQiUfxrHMXPRZVf8edfief02oeiwV+HZ+8ZzF5kTpQzHc9/KQfwJ/H1Q1EKluif
# DATA xcRRMejsF6r71pw9/6U3Z+iy3npbzFXrAcT23AWD0cYPV/fqOHX/O2XxcICi37+Hr3LZv4IZEA+B8p7BeMnKgoODTuAjY5BLd5aW
# DATA RNf/p6xWzjh+fyY6LkbsdVgaJHXHsaMOiX598dvnvxRrSzQ4D1lG2D2cNJzMP3Kvfovj/VR8XL4T/aB3N7VjOj4g0K+0rfNb8eEz
# DATA 6OfPRbnPS/grNv8lEObn8vsznkYkwGoE+u2kusg+h90n7dNRH70Bvc4hhXLXLGbx/1ELoleCVH8HxGP3DBv7VMzmz7HhD0VhrEus
# DATA G7/6JS/Xl89/BZTuVoA0+iccya8uPhPV/AFnoj2dDM1enqczZckG0YVKc2ghP1z8i6gZlumZ4BKfe4wjsFN4MT9DCoSd+IuMbS0+
# DATA /vfo4vdiTX6GtP0lrsQXotRXgnw+v/gd/kJt/xrYmajrC1xeSWWCq/1SVCm6AL+K3wRRflSBQ+OvXv778/s36QsZ6OybbWNJ/Ltz
# DATA 6xb+Ff+cvysrt5bvyGf8/PXllTt/FS19GxMwBdWbaPL/0fW/du3aWnc8oVDsbsROSiCFc15Zbfwm3WL3cbQjLXHS0YvCJDBou3eK
# DATA 91mpDZbfqSLS5clncH+Sn4fJAsYRgTWn3zuI+DFcLmSRsapMi5TqyZn6KFjoCO4XC1QhS8eyQrpLlyzDVoseJqUIbzSs5BZXgUGS
# DATA 9AvX4WJQQpBTDss9avf6cG9jJl2LhSTyKfBIwet+hvxQ8sLturgIAOcVPPfz5/+VuS2wauaVLI+BsIAHx9dQUJyMJLJZMtznyGxF
# DATA Ex9BVaLUF3i0P4tdZHpD4BaDLzRiHgn4IcJYIJEjpEarwZDEZa09msBohtMJPCSLo0K1vm24vSCOONkFDoedrCxyzgwFkLQrhHEl
# DATA nRk1BbZG7d64cDJMJgznoX8qUfIgc+mSWqz8Acn7Sr7J9hbxNvim9R5RhBBeVo0qi6yuERUbiPl4n7NetWPswYntEPESxck8oqhJ
# DATA /B7vD/bH+0vxTBUtXVhQ8AEi4SNaypdCpIhQmAPhEcRpFh+F7IH3hc+f/z0QAwiYH+Mrgkr8PNMjA0kCRuVDACwvrdyKruOfmR3+
# DATA N5/2WDRgCladBxFEdl6MrSzFTpTkPjdFSyFz/AKEy+hB765K9bfTbXfQEypKhi47gqXv/mQK7jHgHA4utNOEMWslijHYPoCGKooA
# DATA WkToYo3xE3hxiqekmjg4A4V/US209ZSCWZgPxE9uL30XjXGDIfg5wCf0zegO0KTyxp1b6GCDjEI1K0e1JWrZ3b0vo02SqIMZqxDT
# DATA tJcgJgH4Ck0YN/9NsU1ATSQWcvDT7ngosxpQcAmXpx2rElYdxJ1hNyF8A3PbxNIRcuZIYO+Ib3rz2WPJGWxsovJ4nDJIRiAxfgJs
# DATA EajIkc1/B3sBaItudM+yXTevon7FB2AecJcHzoqCxYX0nKEtxPpNBu3a9p6rXKsXX6c51sq+A8M9CCR8umfCVfdjOKWMGRXcQDx5
# DATA hlegZ97dJAen/FZ6wQmlSJZI+kQCID6AQdCSH/g7HZE/lQauVyNYJwnDkEQHw8lJtLO7ihu2vra+u/qmOKA4Rc4puAjir6fDzrTf
# DATA Q8wcg12Npgf93iEgGntEIH4SbMyihxC/YWYWqGkkXxc/SXoatSHVCZl/k6Qq65T8UjscG517peY0krkr/9XTRehzA44DsQxfC9nn
# DATA IxR2PpK6MVTYhYSe5z+Xfphgrg1OlN4taFnvkJeAM1eVThcEmYKXykjUVcFisMitybCViIKDTlLABmVysBolB1tuQupJSRiVwfBx
# DATA QdJGZTo5LFbgm+jF6agwg3ehvPdFhHq3P9As8BU/JPjBXf0f4bb+Fak3nz3/B1RJfPj8N3YWpMAZqIJIRmezBS7D8pUme+lj9XJi
# DATA HC9nF0xZEkPECepYjKGOROEhGYVzIzhd/A+aOhSZfoedShzZCzmKkr0MIUupesQEfyho+EvUivwh9roe8AkOeQEbL3h+wDBnQNeF
# DATA GHJkHZ6IE6cy6p6S/aj3CBJ2wlcWUPodnY/KdP/AWgzrCeWhlK0uws8W7MlceYov/g8quz7Fw/VTS9ADAdCWZ02R0J1T8fof8XKj
# DATA ZhXlREOeFQOUCOkjSz6jXvtRwwGziY0PCAKkmKCfij2Pk0ScwRlzezI87R1yW+7EqXosWwibP/I3K4bmhp1mrZKBWIh1JSlRcyMZ
# DATA yMZZrGzSSw8l9YY9csbpRqHZhdEnSZaXyZBk4lNCFYSkSHxBF/sE9J0j2OM1jL4j13mEIT7qPanFlUk/KceB1US45GFSOeoA5y+Y
# DATA jcSPD2I0LAmW3m2fulmz4BkbLr2BGSWO+tPkxAkDhPaSs8FhQZYRYxgMC0Y09zBRPvm06BjkTvsSIhX7xhCQu6HEmLpWzKMVbF5S
# DATA OO1OToadEuMgOAh8ZopyKmBFl8lM5MaNEJ74l8I7N9+4FfgZ+Fn0n6Kl4dLrr2fx2PXNXbPPVcELxFH+e2XsMK5+wE03NjcU44jQ
# DATA RiBtJcgW7og7lYM5ZqqSKoS0wq6GGlJMYqiZrxLrgJN+cFyIG51B0twfxDdwmIZ3hlyvbh8zUkMSDOW2Kt5RPnrd8WlvQqH3hafw
# DATA S+uwP5x2jvptMOmPemT1jhEwgNaNvBBUIU74Q+8eHw7pNX5LLV3KqzIFBPWTEk64neiecpKjQOdADDQSUZijMapV8pDREkh+qrSR
# DATA bPsRuqOIGQUWx1/G/EXl76BKKphwYlZ+iYt/AuJQhluiInFcPP97EuC/REMvnj+/ZQPIV3yhEzRYVuqzZ2TJhCKxgwxnwv3JsTI8
# DATA T26R4p+RpD+9+Ew0BharD7UB7ud44BmbwWqf2d1lQogstku1QYhu5cfD3qBwFD99/xzs54/AS59cUUrW9MvsHhWEVcTcu8xrwNnc
# DATA kNqQgkqRZDs5BMGQEs6mYrCC2c6P2IoRAGokBh3HBjRk5cZ+uXnj+/pJxQSPbD5dKUHiUKxttviSprKlTaN5+ongDOjfHHOABPU2
# DATA voF/b8QYC4FULwdiponF1e4nGh3UPnN15V5x+XHxUXu82O8d6FTAi+LxoiUXphUyZEWZJ0hxUWr6hlypGxgAEt8Qr92I/TgQO4zM
# DATA yDvkajuMsYmaE1JH59eeOD5i0Y0aspQbwMWIurHaYt7ulmcmTjKcmMy7hhkkI93iaY/AbW4sU/2IjYC16xR9ARLWeVTah6fdcoOI
# DATA t9lQiKcAFcQVzuY1DtEKroMuD3+Ee+JHyOz+aDE77hOJBdRZP75ca7SxRKZGe47NpHggWp8/wSvq59Hq2oO6UvcmaPQWh9moeygu
# DATA iGIRSWfypHu4i0ltfjIdgn9jBDqTDvo6Hk5IN5OcdPt9+TvpT4Qg2B7RKYYD0TGS+/tAQ/viX2xETl6jh9fMZ6/Bs9de4x4a9EHJ
# DATA qbjD/DcuLkpauBHLIEI7QWrceDjoTYSssW5EQux0bUPa3v1d8468P1g9ErJMjSO+ykMQEbvsYRdxuDS3tj94tw2nRbAs8iarMxyS
# DATA I/qzB4EEQkhKToai3MMH7eT92pKQ7vYHavZr1wSjozm9EV/bByURH1R3bt26xATh5sk1PXJijEkR+0pMWrsPY2rsQU3ira3BWlvI
# DATA 4Z32uHa9LP4vWrpZWr5dXVqqAp+yhr4jCEucmz/tdta7/fbZbvewdvMOlNoGpXwCl4HaRJyxWP8GWTabNLvdzt2zGnY+URPrzEUg
# DATA NOZSUTG5AmIklgRFsoxQpWfKGQroAOMvAN+E1HuTExWrOZaSrOGr2jBCOUyttPjKekPLl5VOdQxkoUxvVphIwlCBKmoMPuKgzVwX
# DATA Iz8K5Iayxvk/SpmWgydrMrOyX9Li/NMxTor7FiitRuHQEscdVU244cbsarvaFWldblcsfVe7ghqvth3JDX0yfWA9d+XRmeU0LVV1
# DATA s5sxXdXna9MgIaNp4wbarkhhUNTMt9B2xRShwxU74akkaJojYVHTrP/SwyDyrlqJeWHe1KEtPtJJGHIUZjBJA9qaXJwrBKvo3xVT
# DATA SIb3nS2Jvhr9oNsdoaVS4hdF8ijGGzfk9B4c9qeAdh6BZ8bBcBInUR/QCPhCklT8LOmNeNKXQaS8LavGZFq7mYI9eVCmMbyihYIi
# DATA b3mrLOxLs4ydLpMOAp4mC4QyrGwiQddIwjzpJ4F87iy/gJ8SAbYZI0HZxfoV+hzCeArKLGRe+Pr539P18fl/J8cMvGCicR4umOJk
# DATA dlIAkRu6aLJhdaZZfNP8CXrSzOFGPsO7O+xeDUe352ltKUYu5X0N1vcfE2AJJnBlFRmJZOLlRz24rhj8QKcclAgk3ag/PK44Lvvx
# DATA xb8Yji1iRqviAmX4NSIkn8492qW+65Gzbjc2XWLYYRFdbDY2N0raoUL8P5vbIWIXBlIzUqmlO10u/7/oojg9etw6nrbHnW/QCzDb
# DATA /2955fadFdv/b3np5vLSS/+/b8n/b68Ltu32uNcHwIcEDC2QN5RxiB6+/a6QYjGbLh9HJdK/9waUdBYsEWNKMH2W5QJ4dDiY9Ofw
# DATA 90tOppOeeoHiZebzAOTvgF0kFVzosEMRXjP85sjtL+wdJw5/x1Hu1u1sr4vu4FHt6fXrw0QmCRDn6/211up9dJlfMxS+M/3sdsij
# DATA 0TjHwEfsE7JqPv8Qbts6AuJzaXPDcAzx39/AQ/GKWNY3owA/PRJC12PAqbr4GHxkMJ7g589/Hc/04RNz1jKOQ5kPREIQnvTQTGlM
# DATA 8jbabix0LRvpl63X8GblcVswaDnZt28t5QHUpDcnoKweQI+K6QkFAo0sL3kw+0bn96hU/cnIRqvTlb3f6/ddIEndSpY5zTak0S1T
# DATA K5ikHSdVO+3TR7Z+GkyxaH39CHXoQA5fqgAhQSbawv0CljxxzAQteWBUI/O3WT+OOJ+17y/L2DfuHgyHk5ZkpwUxbSVWkR1OxPVI
# DATA bDIh0Qz7QpKpscrFU/2WYa5lDSABTQe9SS1VQeO9iPiwWpWlKY/avRLa+8Lyw8hJgdx+LveK0/b4fdSs00uE+kJgGTFrHvcQLU9M
# DATA dxkdvH48PBAbXAwasPlGw8fipf4wSWD6+r33u1JRKe5ik3F7kPTg2MOLpat5FLP44mpH5gSwdKU0FRkuFG5C5/QW3RCzJnWI0B+l
# DATA KjQVYhHkqej0KCvr5KSOfhQ1md6DZrBIaa32B6l6Q7tGU3MIoHI8K6KSaxHnzBVnYfug3zW0jNvDZFJbnCbjxYPeYHF8GpWPIq8b
# DATA VjNpKjpEhCpP4QJkqOkMbSV6xBsbKqYU6oLs4aovVWJeKepyTHupgnnOrXWiXkLaCBSaZKvSn4ePMgryrTJxzmAFKJR3O/KALEUU
# DATA tCy6xmEIXTF94h7O3x6f9A5PaiQzVfBLSUplZuIw8TohC2L2KZKG+CjF2sSP8hOAMNpnOuEEHz0WhbCFQiy+2GYG8cA7wblC+6hn
# DATA h+YazTXyOYmU0/T98fCHCrryJXAcUCKSaQJ5xWnKLQtFRrvcz4waA/WFeNu/hUQqdnz6mqORP2EfKcHT3pTSsxGO9yeKBb74iudQ
# DATA 2kLU9PKDspgjq4ggSreQeGSvhKyMNSSq1IxhcYSjw7Wlo/THOCwSLdVDcNx0A4tpLpTjhz+QTi9pj09bwH/Bg4JJFYnOPgOLoUOQ
# DATA IavFZoxQ0xY4+oLYpcz6VwWPkfXLVHIgW4DODVQYUgiuRKsRyHGCg0mU1DGgrqIfL6gq+lGPHfANltFxIW8Ph/0+AyyVy3gaY9+I
# DATA t5fLgv0QzdUQF1IzOvEbnjCQVmQkqOestnp4OB23D9F2sQzaMto4Ohu55FTNYjB1htxpxguwEMYbs/aPJ9sYGk3srLj3nYr5enzS
# DATA HTDYPAePtXt9Q3MZ7ozde9OkmsElcu7iNJLX2xbdwtkL+Wdi834O4a8f27R98embEfknoU/zH6QFNlWEQX7AP8iHX0MVYCYFp2j0
# DATA gLTAaNXOKBTt+TKPJMYOwz0ACHXKpvONY7TlRCILvsu0FMMdQlywa6pHO3WAuV6v7+QC/+JqaEhJhb82lqtNhUUln1WXm6B2BZT9
# DATA uEl6RPN3k2XKWpllUrAYV7PUdMzms0Rf7fT27OK36OAOVORbxr9QWv6i58YXL4pldwR08CGo9IeH73v3MnCERwiTAd8gxbet1tpO
# DATA fXUv+oC+7Ky/uyM/b269vXX//ta7lqRC6P1CbBxPRwCFI/FJjsZwe3EcWxEr3wE/2djcM7FPsrFQfDwUmQZAv9HauLfpKm1/0D07
# DATA GArxaEP2tFDMhmSZq1dhhBZjVtjwPftaCstkzBkowMRtUzwswH9K/ASAVVr1H2Vopj1ZUAOSvbiFwZvMDLCYWAkxKOCI/2E465vp
# DATA /O9rREN4/vcYcUO8MqyNim2zh7mdDMPHfPaMDLCbsMnBbFUZHUzbBQbz/iOq1X6ZqkMLDFBKFPGfm42BEtWU28fgivgNmQAy9f/L
# DATA S7fv3Lrp6v9fX3oZ//+t/Hv1FXXxhgzko7PJyXBwc+HatWv3OXU7ZAIiKpFOahXYJ5zqndK4Y4YDhIODvAbj4fT4BCVCJTXnNgyc
# DATA tBMwCKivp+1DshQA8AvqMeDIoR9B7wvILDsQE5xM3hGssX8V8AJChFSfwdVqQs2mGx+AZ1jWBmxsOu6Ltipj6p1skztbgp/h4FhQ
# DATA HSDeY7SiHR4Qmzj4C2OeL1B2cjSos72+ha7+QpIzciQsrN3fgBsTrnkfFphULlLCiBfWtjb3hCBW3wGsrb2drftY3BZDQJk6Hvbj
# DATA hd36zg831ur2HYxB6pBilBpx4eHmxl5rZ2trT8s2IWexhe2HO5DCAxKRptRZfrQsWt5bvVffxRAp1GJwdpfO8PEAFTkYKUVJJhmG
# DATA lrJexJza84xfAGeO3kAsJYPW9o7kL4eCnAfiheLCg9Ufte5v3WvdfW8PmzTC5pXallJIjYfHYq4Tzo4zlistCAowFBHNvhR1H+nw
# DATA GLErtiF8MjmJDsDEJvaRmIcRlUlKnN1DyqVSjE7wmtx+HDEZykhw2GN0fyOKq4FSs9WDjI/4gJVRdOW2E2xYeVTRwwW2j0LM5hVf
# DATA ZLWJkU6QtTPswiHak1nMZSek/kEXSlPYGPUdd2UgNC+0qAXnRCf14RxatOqEIw9XzG7H19w8RLrxs/vc26nv7tpitzNgypEi1xVV
# DATA CnJcTs7NwRDUYhgBCv8pBO7fshprhrXVgCUfQD7fHE7eBnJwosmMCp7GOEvon0OZNfAvqlO7nVXA+BY9ghs1UhIgqSNIOkO5JAaU
# DATA vNgnj3pD1MXJBhpce1OhF8BLglmILdXFNDTAgwShJlIbAsCB5NUkCBbMh9oXCjbeYyFfJgqpgNa0AgbkJwVsCSJoraeyU0V/9A1j
# DATA FM2GLAiuT6ftJ4WlEi5F2R2Lnplm0auyQpyF+lLjGbVfq4la6UXcxriG4JQGIQr7T5aWyvtPlo/2n7x+JD5896jJKdOwbFHcQVeW
# DATA mgv2IHhhoN+FwNMbUeNp3NbriDUBjD4xESoovuPf82axUV65VXXb4CyEq5RlXlS0EMrchzkN+Z2QTyvV4nI38u+qOgzH5wW2YzyW
# DATA 8zS14VSvwf0ye4M6PM/YqPYNQ90pTA8r6U1VTO9jeKcj2YrnDhU7+0lpL0b9Lkdb6QkbnSBMOnt/cpGYJxhOeUrQrTpis16fq3pW
# DATA bsg2AL7hmSyeD1kxNNFc4maORR2B3H5wSHOV1qZ0/fcAq5WYuuDc+m28rcvHNG8NnLdqM5imUU8BuqMUeLsn09OCqrSBFTYz6xbM
# DATA oTCTRxT9VKPonKE6UYuWqkGXD3etOBNYH02KYHlRPnOdXjLqt8+iNkbUtSE3Q3RtKWKwgWsV1/8gm2QNr0Avla0QVQ1S1oeHR6Dy
# DATA INmAuYK8TUjWN6Jl+cOamHrgO/3uoEDzGsrggaS7O8GMGlZZTlzH5I8XbGzCTevUHR8Sf1teWgq8QwRAnbuOZRbNVtwuJcaxaGwZ
# DATA /ZjSb0hmWQ2zUKfSbr89SiDFCa6WeMmiyoLRzpEgh+SEGiJ56DEQYbAneHwVvRFARPgpdGRHUpfRrnxkHvf+kXIu2PlhX5CCJQ8Z
# DATA TpZSWSyIhRi/RPjoD4+Z6bOnA5+5kDMVUhUFMnJKroIpL/yckHmjKzcG6HivELxEdbqWHMnY5ku/xjKgmW5Ghd8fdcLq1Xd3tjbv
# DATA vyd1qpaytf6jtfuZylYPoUCJYsAn/SyZVZexqvIQlAudh1uCFX3mLpVevArBFcmwS/XYSjBKfr/6FwoeDwAOyDJWAt00VAQxI4d9
# DATA SGF81HH9oAwupVWrRx2O6/fpsoXUXaALEN+tIM5jooNA+XJE0k4hboCMQHn1JuMjPMHj194rv3Zafq2z99o71dceVF/b/duYXPsq
# DATA x6d0xqMY0USvBLqHQMos+EZNkZdErCJq4+nkqPwGRKPCyJNazG4eUgbhPknPI39YjMbElNY19qdNNLmocnV7u7657pJiqoOVmm7Q
# DATA qFJPq64DfMr8xwxBTbYhiSuulNOQR0t5dtCPxbw1ixs4hEkC4h5cmbIpzGBilHdOolt5rExui9QpxslJ5YTMAL/dmeINAj9ZfJb5
# DATA VfbUmOIszZBUmhijQ3c3bfG5Is5u3cNBo/Jwc/WHYhpW796vx6ksWPbFX5pZpq+ddXMXSLrX3zcR0z6fo+FYwopg0JO9yqeCBzAE
# DATA EvoNAmYGlQv4DTpOKJXd1sbuTv1eQVYisTZSo1hyzKK+AUwHh226aJj1M9SHpdiyjXLU+6TbfV8KNN77Zft9Z4ignqrJeuC2UbBL
# DATA B2g01YCTPWIKBsYXFYaDHLdZE/RH/BeMyRN0eiscIM9urNCFRZVoVKHYWEhtHS4CAjAVAtdvrofBw9JZfUZvuoMO32RgkiHbbGEc
# DATA l+EfMGpANIia1xmUPvpB/T38KSbPcz3PB93j3mCQUtHd+r2NzdxVAXoB9QmOfAT00LWD8g1/JE8LIRd8T/8qnzn0yhMVN3bq66tr
# DATA e/X1yOhDE89gUaLB9QK2U5HVF+L6I3hUojGtrD3Pv0pAKP8eaxm06PbaoDwm8vo9rwJAXZ/M3Mu16KlskTJ3lhRn5Lys8msg1R6L
# DATA OZSF0OCp8pG89INWGZrC3Inyx8pxf3hQiK9LpUajeucW6IuwkCoVbDkREor39s0VDR1GTYL4yY1naBMQxMVWJeA7HqszzKz4Dl15
# DATA DDEej/UAvzPmG9xIyKyBVTSM15vF4pVflGEu9BlkSOO9btaUBA+kUMLkSx1PL3JEpZ06qedVxjHE+ByT3mDaXQgEuhgprNP5f072
# DATA ad6OCC0VabMCzBnuRYLb/d1+cr3wVrX7BIxj+8mN4lsFhoRpNQ30mOb1oihYg8KV68Xv2FmrwVhTeVCshnU+mrMS9/kA6OSxIPUP
# DATA kK98wFLeBzow8gPAWHrr/e7ZB3BkgpIMYpY/SNr9yQedBKEDYDCN5Sa2vJEyy3KLUeGVpuHxhim696/tx3Ex+KroOChEsIZi9Ne1
# DATA 6FY1NUDJ4an0jrunPEHS2zBUDaKIDEGbUXhK/Uf0J/wEPzF3D/AFYgN4ADldP0fMyJp4WpJIL3SjN/YinTfwR/nUU1sl4xBqyhgU
# DATA PsalCr/wVu+0WGhPJydii/8UVYmCUBrVWpOI60AQQHf8gVjI3mERaGx/FzBpxvH+slG3eai6LcTchqiscU3wrLf2DyziFM9362s7
# DATA 9b0Ptld3d9/d2ln/ANO9fMDHZustcW5+IAqs1zf3Nlbvf7C6vUHPVh/uvbO1s/G3q5AWqehWyo2pwRQbf7c/3h80b8TxfAOYLVQ0
# DATA 9pP93eb1t0Srs0SZD75TjEupwkFWN/YPumd/YwzShIBK+34Q2zSQVX8BYHnE603+K+q4USk3r1cXF2HqksXvV5s3qvSpeeP73hx+
# DATA P7v3T5YP9huNpfJbzeuNqLwo/vv98n+R1iLvPQnpdXjSHrcPIcAagXnUN7GfsCQoSM2HEB8xiUFuE0xKv42b6eZKRD6O1g+v1KLl
# DATA ldezRFYl0K3zdTHinJ0JRX23kwkhuVeivZOuUthaqjvSVILnCGG1o1tFBWD4WB60tdTy5ieuwvIjZe6dkG4Y3gDIEdlZeCQ/n/Pl
# DATA tg+IvZOWckRpsZ9KQVvgd8gIHp1OJ+B9HN3HVxCDvgT9HAh2NMEOg/cEOQmIr+0JAc9Hk/axYXofDZMeX5V1tCeJPDv1B5ura5By
# DATA aqe+vbW7sbe18x7lBZ5MTtuDRYV6U1bdde1nqdhogs4Xne9Am6o7+YziO/X79dXduor2lGY9dlopaMVTLBMxiZOuciykkukBuNQu
# DATA YouLT3XD54vSM2iR1uIt5dbRQteN2lPXS//ccIInnLKk9jRePYRzCNQi4MABASmAj/po0OHmb6BEW4LM7aLe8hobCKsgkJcP4Vkc
# DATA iNGNHwoqLK8ec15svQTmPSI+pzcNx0/23ikoJw8jZQYIYeNuMhoOkq53A+XnJBOt3L7DniRwxVRrDcefKA5WcV3iUguIM2+jmUDF
# DATA JlEZx7DKrQuol5ehGLEVcIxYDaN6tI9RqaUpueC0Kkrw0c++Ig6ZP9rvCJ4u/wN8sn3sRGuO7TY74/YR2Fp6CdaHqTW9QiNxosvU
# DATA 1FbJywyc8zrAWMAL3Qr74mfMkGRJEm+qKSthCkThWbEmRRy5+Lf4lpges+YZg/hhfWdXSA1K+TbGe/dkKlh34bQ9AkRVrk+CnkMm
# DATA L42SNDgrwEtAp8u3Xr/1xs07t14nSwY8FScRVnmZvvDcUZduRIWlUlHsg8KtqIy7g+rVYbOWO00102ITvnYFfbpREz5OARRmjR8H
# DATA CON2Buzc29YuRlxpiaqbaxp29yARIVMVy//G7rUQ+cNEk3/zmm3xhGMdPK3sSTEXpYJSGvn5w4cb6/wqihf4MefO+s8P67t76f1K
# DATA xKOR6YbSkhHzp+LUkd84ya2CAq7O8H5jB4iAE9iCgbstvtsmMjHmLN1TfoX4w83d1bfrre3VvXdiq0f57JqysGfV9L369JwpStKT
# DATA ZUCz0jPUHrtoWLp8OiCWQSSqqhKqqVxLptGQ+txYajpKPwoWRbOcmR5cvVEkvr66vd2iqxSK1SGML/B0rkU0EobPMvVJSlFjjc0I
# DATA oQA9hK1y/Tvdag2uEEeA8Pn0zq1zqWlgDYM/JKkIQJhcygNkAMgyG6HSoHe9uZJJRA82dnc3Nu/JCeBTGbQUgPl62j6sDLqPuToF
# DATA /1uK2Ou2JN2vK8lJW0geKI11escg+hUDvmPpdF8S4jspXavU/LmD4i0rApoqmBu36OUx4BUypL7ERBBkF2OFDN6QgIPgHoih2nrl
# DATA wHkFUcfYkV1wEsYELMSPhv3paRccgRuWi6Dyjmzg66SKwk+QvIlq7B0FlSsFYwtgSWbOlMcJHkgZCUET0fXLc8AGFpO3dqVA8d24
# DATA ZWflQV6Ni0IqWWkWm4amR21DsXpnI7h4xQe9gQnxSIBwzGyKGvCx6jfJ7tUtiBMQvwOrOl8IeS+YXgZwVDRkR5qh6E2L3rmp1oOt
# DATA h5t70PDb9zfW9gLJ0Lh6x3CHqyf1XrLVEKXbR4tEBDYakFOCenfTS1rlp0hLoJ7yIuwg9umrklwKPu3oIihWpddBOAJ2sqyiOXfe
# DATA vE+8dJwwXFYSxaiJ5a/nPuArAO52Oy0+SPFg6ExPR0lB2qOLqagWHLBdmIH5CkoCccUHwoZcxVGB+AvqDaRbp0S3cLFwHUAKH/A2
# DATA 6YFiwsS4VQEwHPwSle+i6d0YGkVXhMaFjiAUEYsvmbMDP6GOw+sUgHdA08NBmT0T9gf8DGFpbTje/FgXIdLVkReLEQdslDj43F1a
# DATA L3WkxhbwoTJKhB9hiCDZrysMjbhcHgwfiw/cm7lrGtNMpdYgLwUIkCIkWNDJT85YYDQkF0MDBAC4gHnWB451pvKeCl6Ih9qbku4g
# DATA prPdiSaAHUPHarctjmycbqUDShUxVeKB9IMzIw2BJWpK2fSFBEyJrUltBRiVjsvQ0qMJ9popmMlnPOPiHOiacmOWuMYdu7kSfa9m
# DATA C0C16NbSd+8ozPITbVNg3SjhGO+PEWIH9UHgnh83i39GcpNM2eDLSMpHEzVSVRWT3Wr1xI5ttUQX+kdkWzYjlsXDSjrZqSL6iqPf
# DATA MO85qjkUubAt3xHeuEeYdbrnnlFZ+1GX++2pJqxpyaqP33XiE3TIOulLO36f0aBdc3vtWtw5n7zj7d6ToV0MPQtCAHhpU4QTG/4j
# DATA ZTenUoK1yt6E4Scswtvc2mttbIqL+H3wBtNNSzUR1dyI+XsApsMroacFHLqYYKSaEtwAzPvw7HgxhTsHzvShjFPygokTS5Tj+QBk
# DATA xohdgaeTtA9Eclmk/tYN2RJTEmeAEvv6jREHA6Uo4mJ12Vu5BelHoHg+162wusOd1NTdVoihKRwfLo0b5hKefJ6Kb3oBnI5lrwLT
# DATA seWGqDap4Yuo6Rp9WfytroE8ncjZSh8TRxjVFi2/a0iIQ44FUIXjyOQ6ecA/AIvLtzZQdUOI6xjSFV4hXiVRpx0HhGGOYs6mXbyA
# DATA yYBHuuAZ8UdRWb9rBhIsgeLx9ZWllDgVeIfj3rDFmoyfZF+MmqDQvfrOzsPtPYszqS7jyEQtBDsuJKiq6gcghZuJBUzCE0Mxkxrw
# DATA cNW9A+1hx6CaiR2A8dkBkuGuqYApy7g44uAUWvNz47jyw6uZiR6etAc+90SdMRIAInuQCQEUxu1DwsQJchj5I+pMDcaZFsyVJddt
# DATA r4ODwN2Hu+95/p9noUAq8h72h1kBxMsTIb71fto1dyCNuxhajFAt6/gnzaUzfSCGqzP5dJKPsrnpW+RsSMtBnFnRkjrk5j3ZdKiq
# DATA Ci6W9wuJsmRcOYTMfjxud7o5zvZ0Do8MJ8ipxNBQCWHOPw1USBTDx61OL0HcMgtqyRsIhBDKfiK7gAaJtE7bA1Fdh2xeSKwzx7G9
# DATA eq/eerBxbwddTHA4GzsWT0jdA/A1ZQfQT98o/bM3ee6Tc/bmMdSBoRjulPgc/+ytZZy9wZc1y8SDW31N9+qaW+RwGIRsf/bALnFg
# DATA 2RU4p9b3Mk6tudY//4mhHNlc+YsOCgioozB7vQ5Vk/UYi1vVwrbW1+lZMWMRjTlx9W72ngxEbDv5NVIpNkWVQliMmUiFrFMrI8wb
# DATA gAEaAIYmNMexJWWHtZDiPQViqFVbVKH6gdGXHrSfgBIMaAAKuOo5fOkuKH9QKZfaHoPUwamixb4SS6eQKas75vbhQa8TS0YrHoHo
# DATA oM4TS7tkOXqEiK1wSawqi/BmCGbiuriz11IRRCwv1fxQp4Wwu6c6WXKK6oGC47jMN59y8+nNO+f7XDAU1TUHCadscWvATqCJDIYC
# DATA gFpbWIBFtmSFSwoIV34jnIs1X/oQcw7lYnXGBdM/xvLcHcno74EYgH6EmV6aCGo9BvdARy0lY9oKOam06FbYOhx3OfoJJZLZzJKi
# DATA 8xAJRQf8GfsFctuwG2K+DeFTt90vYClhFtBQ16AmozqJ78WAQJIaYYibRu7dmjl9+uRScN/GEhqiRjF87bti0VXNvpZf5RzovjRD
# DATA csiVSLwvJPle+T3ihcS30OGhxLAX4cnkGBWIcFVp4wmwtbF2f0OPzU+/SieuVFUirg34hMbNjNVEfwiumNYyrV7ck6ZyQX1uhk9C
# DATA Rza6TklfwjLBGTgUwAR1eoOa8eZ6/YebD+/fx19ALpD7j/JNqa8hEeL15aWlsAyesa3Xth5s36/v4clvb+189KChZaQ8oTOlzxlH
# DATA dTkJp3dkMsEwOXGAPMEEzJ4iGS4vPksR5FKCFe73re067/egwMGcyQD1aAbwgHLsMcvaMvX0mZlq9TD2T+CilQIygrrBO0tu4hrM
# DATA B9Ai7SaPk9T19v7xgdc9nTuLU3Yl9tS0MalhbYaxt5cwOrp9WYEuNPVOul00MiYhOE9Q6QYt+gQH+DwdIQZFdCvQAD39blv0EODM
# DATA DsbDxwkkJ2atBUDPAAVMuv2zSphbpqlDUi/86T/msrKkC24WeQQsMWK6jKWvZrqRWLuIYevZOyWHFhm0+XLb1AxCLWa3iUNGK6J9
# DATA Ovl5nKbjMUcewjvaLDhniGgxrdqgLvn6dc55GbcficGjm0NVvcSu5exco7qk3W64oH+RVbhmopALwmbIWDQp56bZ71DeeyDZlBsq
# DATA Rwbm+x61kZ0ZEzm2WoXeYNANBeXic4wTZbgDcpWWjtauDZdxQBGwvOSDkFuAOS5IDkzojYDcEhTdXYRt3U8HZ1u0VkBMKZgbEi6M
# DATA 3zfvFjO1YkGBXeYhg4aFqLWxlaJlsucv83SzptmiukCn/NsNr+UT9BnAukrR9VY4wFU3NXePuf37eL+0DjSlpZe+Dv7dm35poSt/
# DATA ybiJ61gKdDQppV7NL691TlG7zGKvYUP2LF2upaF4IX3mJS3tWR1M7dwsdMFLDUA5NtGqgzuPXG2XYedrCtwnNuvv1nechl6NtgZd
# DATA hamLgsaPh2Kg7T7w42R6dNQ77KFjF8T1yRhFCNECrQPMSltc4E56CYLaeKHoJlCXyfEYXUHhUUqYhWp+HsbEbsF0NcAFykC5LFbL
# DATA +IRrb6aGgL84slc2wlfOO0NKvRlKd+X5ShemkCJdur5qbbvrz8qsJzymSyniUyWRb0f9nqbq9lTyYQeYUqoafqbO/ttRzZta+T8X
# DATA FXwuGfcqFfIznJcg4NwqNJcaPpOAr0r5bujdL6Nxd/XWaSf6C/ud5cImz9BZ9wZHw5BmnsNKs+DCdSQSIQDlriM5mVPPDb+bJoSQ
# DATA dn0GyRWvRHGOvWDt+WwSvmLFeStsozfUmkRlx9Wc6jjUNGkVO09Zt0PMl9Xq2Bv7VEI3MCD9mjHT4fObotTcrNEGiMDW1h7H41hc
# DATA VJdgQexvtu5a56SJQ4BBzK2Nzbe3Wm+LDc71AWUXU+NJAhXUN/d23jNrQMJ2HLicZaIzHRZJ53BYmOv+b+9POweDQXx65GauiIt/
# DATA 1Yl7KLfPx89/iXm5PoSvlgdDyr1IpgSsZcBM5FI8k3JbCADQv7IMS3d05aryJkYU1iCqME/Iz0yNNdIyq6vxc+is/W6aqlqDDGhT
# DATA ItJPSmn0TO9omIAG8QK1QcJISModml4PVw7mOVK0Hl37oUxMo5fpqfp4XuXENk9lhecqxEO8wr+FN/D5/uCaCgFI70coq7RxMHkD
# DATA ir6nr0LBdotzufrIjQkXpJ366vp78TxdmetadonrmeVgz1SgFkezyldqevUu6ehkgjQEWkc25UXZgFCgfpl1M7p0869Gd0mrDO1R
# DATA il3ExT9tn8F1CzMutaNBF3DjR5QlRudZqizM1M4qeuYJrYXpSqpoZClJBkrYxerS2eA3xJ3/STNjK8caZJWrQq5OyDP36cWXz38V
# DATA 0Ukqe03pYPLxXX2DOWgLyapkHF2GFVMCPIa5sWkc/LbYcio9u9sVtlB42eciaMbmaD3Y2H2wurf2Tvwiq8yJlWCR/+Xit3621M8w
# DATA Uyqk0/sFpRCMZyzqzOtaHpPnLFHPMbtmC3nhqlN1PtRuINuJ7/STnYqoOLN6N3uOk//BSKPjOmzOTqeT7V8QtgzYiUYgJM7MURTs
# DATA 9XmKuHwJw06mNuobNYK/iihpfPUgDBkIIoxQw96JDs4oxnQ07A0mlWhbTAIEEkfbqGhZHHQncMkO1MrKBohOHZbwfiPaiA6HI8hr
# DATA phSdnV77eDBMJr1DUGFOhnS+HMq06Jcy2afY41smhH1+NaixHWaavi7NizzyJ99mbplwOPShlCu8PoWnfZXK2GTSsoWrpGePllFx
# DATA TYuCAfi77+3u1R+0tlfXfgAZU6Rnk7gIbj/ci7NGGsybauyBNTx5tu1tMOgQAThG+tdvZ7WE8z8rY6txTMmErXzrDSqsLqXe44lz
# DATA A96cROiX8w/JJUHBdUoq3k97iZiEYxv8x1MppZZWOWAGvSe7iL9YMHNcVvZOKCXi8YPek41ByUqAWcGXkFfRqzI9AAIDtCb4amIq
# DATA Z0AbCNYe3nGui4s4DQYUDV6K2p0O7/dkOhK9wkgQ9WIx8A6gt/DttHDbs0kG6lbwUaLvBYy5577QlHD+0EI4rWjRzDtA7PBU1Cmq
# DATA YVWnZ161NiEhEoz6ZzKWTGyBEmKIOW8dDDtnNq4GFlI3zoA9ojvotCSuYAFKpRUiMMVCvEYQmmUAxJAZMSWgYkBJGajAglgsIcQi
# DATA oi3EeZu+3x0cT6TEDcYsGLfrb4qv67eT0Ogfo2GaRAysw5ryE1y8NPozA+OzicqEA9DiGeE25EGeD5miEVYARNP2uNtitADsDY+W
# DATA 8RFMUGKCSBD/uYuAxHjzwRaK6ZZdPPeQ8m4t3QQBS5q34re3du5urK/XN+PzHCpeebuQ2UjBR/NefY+8bfEXUjNDvliSI+Jse7ju
# DATA 2ApgmtG8sS9cOEQ2R/uUjiABwacQL4KSm0L7F1P9bLN6o7TYUDVZYZ06m1fb0+NuakclOmNKf+jNpoR3WszGBSf8RLgdrnxzEWTp
# DATA c4rNI/o5fVq6/DQSwXE07/y9oVDyF2zdckemKNhL0X4g8jhnz7a3dl+0a33kyIrCDCbUggSOPuduNDNJjOsjbGkV5mnxtr1xe5Ac
# DATA dcflOhxuFCvI6jd+W1BGpZcI5tibaNXcUvQ9uLUUdBlUWdoguVdGzIzzaSAg0urhuYOwn05fipnuGIYICzVLRDicnwnjhb4CLhCI
# DATA d4Jx8YxLttN91EP1wvm3vWVDhIk9fUHixM232D6keMq/TKpcuX3nL4goYcUCGA46NOyboE3NqTn+HzrUkH1pkhhtxQrJR7pfzfxk
# DATA v3KpsyGVyEksfEne/xHI21bjfkuEbdK0Z5u5CjpOl6mty8Et63IApru3tx5urruXg29ULWp16LvkwaMUQLCdTN9S0vfcEudUlhpJ
# DATA j+kSuiR3HY256AxbQh4EeDjrjmn+DjwhXIDUKtIxh5bJ95qHUgoR0HhFQfUhCRvPw1iAzssha6f7O34tzA5bZkzB3a21H9RNKjfr
# DATA szxG0ePGVD5NpAKKXHRKUg1DmOtYqBqsVgJd3zEdE1hRhX9aR0NMFoQJVnvgD8/JNYGOWi2QYlqtWGY9HifoyCH2H36urI6PpwBj
# DATA uI2/qExbYCFtCRnosNUqGm9CfrJWm18paBdHdN7cRg04Aw3jN3E/G44mi8plU1pugpWZJ+3hyRCQjWsEcozioXaadJANECZdBp2K
# DATA qShLJEwsK0NLmpnDkHGQmYVIeV58M+33fvug28/4Hc1s2U2AN2h6Bag2zfid0XszSjAuJXeCg1m5LP6B0lL/BKGqeJh2pz22sS65
# DATA 6JK76OZbfwJ38Z0p5bshtxLa2wq2GnKFAK3opAqioYodCqvjgBbSzBv4Fpk38KOYMP6Eq8OfcSX4M866REcPt0sUZOJMAvC+2xQH
# DATA P+Fnnmn+xrOa3YhHnRakmw3h6jadqwHeEbpaxNbUdRUr6LAqpy27MnOPZdSo8SfwIX7tdfTahFDpSS/tVlVc+KuX/17+e/nv5b+X
# DATA /17+e/nv5b+X/17+e/nv5b+r+Pd/AVjAKOMAeA8A
# END_REMNACUST_HELPERS_V1
REMNACUST_INSTALLER_PAYLOAD_V1
if [[ $EUID == 0 ]]; then
    bash "$directory/installer.sh" "$@"
else
    sudo bash "$directory/installer.sh" "$@"
fi
