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
HELPER_BUNDLE_SHA256='0e1dc4b5ca7bc3c829a9ddd8f174176d01bbe126a1049579bdc2b57d39dbc073'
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
  --panel-ip IP[/CIDR]      Ограничить служебный TCP-порт и ping адресом панели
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
            [[ -n $PANEL_IP ]] || PANEL_IP=$(ask 'IP/CIDR панели для служебного TCP-порта и ping (Enter — внешний firewall)')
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
    local api_port
    api_port=$(get apiPort) || return $?
    local -a control_options=(--api-port "$api_port")
    if [[ $https_port != 0 || ( -n $NODE_SITE_MODE && ( -f /etc/ufw/applications.d/remnacust-node-site || -f /etc/remnacust-node-firewall/state.json ) ) ]]; then
        python3 -I "$HELPER_ROOT/node_firewall.py" site --https-port "$https_port" "${site_options[@]}" || return $?
    fi
    command -v nft >/dev/null || package_step 'Сетевая защита ноды' install --no-install-recommends nftables || return $?
    python3 -I "$HELPER_ROOT/node_firewall.py" apply --panel "$PANEL_IP" --https-port "$https_port" --owner-root "$ROOT" "${control_options[@]}" "${site_options[@]}" || return $?
    info "Служебный TCP-порт $api_port и ping разрешены с $PANEL_IP."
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
# DATA asgPfyUDYurMf6K+fgWf/vLD//nhLz78+Ye/bgBd/E9Y/+UqnsxJ5M+WeL0saYjf8/2P/U47f/9Xa9Bt/67+z/fxDwuUbZAnW9Lx
# DATA Nnb8jVGzF8dhp9NvtZvbzW486IW9dqvT7I86vVbYHYX9ragTb7W6nXg0ijv9qNketMO4t93rBFuDINzA/McNchpvqIt6NuQ+xQ1z
# DATA c88GVVOEHzqdrcGWypncMHB0B9utwTgCaghGUdAMo3G/E43i5vYg6I8BoK3BdtjrdbZ70bg56A5GnXjQjFv9eBR0+uMg6m2o22+o
# DATA X33VaRkIg+1OCQD9OG4FnSCIw1G0NRqMtoJoaxBHo367vR22+r1RK4q6QavVb7VaWMoqiNrdTtAdh01E0VbkAmDftVcGw1Zv0CsB
# DATA Ih6MBt1u0IZRtgaj7XjcC/r9cDtox51uCBOOuu1eZzQejaMg3NreakbBdrjV2d4OuqNOt7U9ygFRUvCrDJjWYNBtlaEk2uo1W3G/
# DATA PRrDonQG3VE/6sf9Tq/b6Y7xkqWoGYybbcBZZ7sFiGiPAVdx1Gp1OoN4HIYuNMx+hiO6YnMdJK1eKXVsd4Aytpudbhz120GvNxo0
# DATA u9FWC6h2q90PWmF7qzMetPtbo34/iDq9GDDTbfe70fZg0NoOo44LCd1zNxQhvAaS7navDCXNXqsDs28321vB9lYYdMJW0I+7/VZ/
# DATA AEvSG8fb290+4Kc9agOoYTceNaOwH8POguUCuioBJFsDwXa/lESiMG6Go/Z2bxyOg7CzFfTC5lYfaGGwNWo2B/1RqxWPxmGv346a
# DATA zWCruQWkGjYHg9FoMNiGze1CAKoygEDHRcuhgB3X65aAEXSa4aAXdLsAR6/ZHg3i9ihqb0WDIArGnWAEzzrbze12Kxy0BoCYXjuK
# DATA orjfGsQDQO2gAMbiF6Ngto4quq1uuwSGdtQbd0ajUdDv9cNmcxuwP253B+1x2GqOu93xVi+MB8GgOdjeHo/Ho+1gu7092OpudWDF
# DATA mu1+24WBbt8bg5ZzA3b0Omw0+80y+hwPRu1Wa3u83R0PWs3tON6CxYc9EXQ7LaCEsNPdCoBpAbPd3traiuNxpzeO4KXuONoawx4u
# DATA gSQDq2sdFN3WVhlxxrDEvXF/e9SJogEgfXsAXHLcHfR6IWyf1mjQ3x63ghZwkFYPWWs83mo2w624i4sZBd01UAxDYGaT9HINNEBp
# DATA 26WU2uqPxtvjXi9uBlE8ArwPtrZGwDejTtgM+qPudtzq9YCHjKImkOp2vNUfdJv9oDcatcIgbjVdcEjhH0pSZrK8Xbdvu72yBYq2
# DATA oxYwhrAF/4P92YWt2Y173WAc93sDEIGtCHjreLvViwdRGEXt1la83W22tjqDdivejnKwKNN4DbmiUtMsAWIA9DECHtEM2+NW1OvB
# DATA /8bjXjduN5sj2ExNvPqtGQL3aG6F7bDd74Sjzmi7OwC1qQW7OUevXL50SAJ9HTJaZWQC26ELg3e2w7DXicPtPvD2VhNlPGyNZrcb
# DATA jnohgNru98ZNgG1r3NmKgbF3wgFeRZdnprbdtU7adWF5S7l6G6VsDAOHAcw2aHfC/nY3CoBXDvpRvN2DjdsHAd/td4PtDki7PrC+
# DATA GDnJVhy2eusBGZqLLNegBrhCGc1uN1tBMw62tlrBqNttAUMLgTZ6LfhhuzcKW4ARoNHRFjAYYGtBOG72wz7oIG1g8EjG94AUpWhj
# DATA r2P2vU4Zh2t1t5s9QEc8CoGA+xHI4XYL+CtIm7DdGvUBbdv9Zh+gA1ENKtw4RKjjbmvQbsJGumepTAXDdVTcafbK9CRgH7A7gIBB
# DATA WQy6AVDNAIXbIALGtj1oApvtRoNxACw+HrSCqLvV2x5twXKGY8DXKBjdA9L8HmmISkevVCDD/3VgM/UGQRe29lYQg8402oriXr8H
# DATA xNwZR+0RQNXuNSPQXkfNMIx623EQNLeBvsO+C85yslYad7f6ZXyltT0AogCBC8J11Gr3gGzCMOzE0Rjk0qAZjrdAhQQCGXejdhyM
# DATA trcjaNkBkTzqNwedHL2sxjfDy1WwiNaxWiCHMj0NBG6rA1u2F8ImClrj3hboPEHQb4XA9JvjcX8cbkXbAFW72wKNLtwGXTrc6rVg
# DATA X/WaeaWEvUSbsBbrlYIeqOBli7ENSwyLAWOFwRiETgA8btwG4b8dAPPo9APASht4Xbe5BbwVKDgGXW0QtcZAIlG8taGvPiBgNvhq
# DATA JyRG+nrNN+8SFTbajXZve8O7837wu3/fxv43Cvi/wf3ffdDO8vZ/63f2/791/d/PsFZEMPPVoYuFJLxJ+V8sHZRMpytSOOp+Oh5T
# DATA jTSmJz9M8R7B++r+8vWc6lu8WMxS9eXyF8lcfcaLbibJSH1N0t+8OPDVaplMdH3gYIF+Cv01ns7t71wyGPMTTvb2z/DWizKHWcV7
# DATA fnx8dnCCyRmVb2Y/9E8OXh7t7b8+PRt+cfDi1cHJ6fDL1jfQ7ODoGbX5oQ+fhuta7R3tf3F8Qjeak6sWT4gtRhvVT6e1P+aWw89e
# DATA Hz17cTA8/WIPuOxuxb4FpPKjjZr3/PDFwSmmo1TyG7zCeZ6iquI32y2Rd5qX/eZoCfblxRVjseE72pCl2yMn6lNOlOiWlu2tXPi2
# DATA 5eUMlFNzCxDOrZHXq4CFp1obI7SUOErwd8c6pglZAprvtCwYJXpCYsA53y1TCn8XPxl+1B6rSs17ufez4cneV1havu8W0aBHuODw
# DATA rJ17lDtZFlVxsVVdQ6zMHcUhwFF1KmJIZIieqytORny5SZ0IXJepk9tKrE7lXdm2DTniSw0wo1pdlivvi/AevonVbcs73tqidBWq
# DATA NaX+U/10Z9M6/YDfzxubF/ZPtY9rn1ZUjPTeMw5yf4EwL4FKF2fCfP0h3pAQq+s8JFETwz5LujqyWtlUh2go92Kc8BGx5WoOmxdr
# DATA jGNoBSO8UnoR6xElGaAD6zly5Zhqi+sU1bz7qg+os5sGGlW6s1HRXTvryDDgnTQJHx1b2K/grb+I61GaTqqmU/jVmokulQ2kQptO
# DATA 0MkSYdcmMH6sVpF3aIgpTVXmkTX/J37rvsV4pm/mk+UYp+kyXpgzSsJrsejIzAmz0de6tPflPLlMVQbPlz3kto14FnH2DrDlB3OM
# DATA D83tTGUQqoUicZjM5OH5ziae6sH+LxgkfF5WQhnBquJDO6sIRcazvbM9vyIVFO2NgQ/39/a/OPBtOUAbRH3vtO9oL2C/tdpjTta/
# DATA nsVv53xviDNLX64qMuuB82KRpSvlMBFQZuG9a/1SLmQ0OoaMFcxCUCBcfsTLucDLw+dVZkP+J8yPhD4VxA6Nyts5CC1Srp03ZUmq
# DATA o43KRu28daHZIhWH0uxOJ7TcMwAIFOimXExvELzNCnDnfhc/w3B1e1eZOsmBqp4yDd4m09V0VzF5wyEfLLiZP1pexP8XjG067YAV
# DATA wzAnZTUJFlTTwZzxtw6dIzXyAOkc1r0CxFfzgwybxcHUjEVX4O3Kz3QKoSozgT5bDu2QcACuIM8fAS/VOlumqT/BTBuXSvKyTl+3
# DATA wHUyqovAumQBh8cfYPROe9DfegyupKPC+DJj65wb9qyPO8ciJnFPvKuwEUt3aIuwqWMVfxOGq+haHXd0XSm8eq7eunhwX72eZav5
# DATA nLJR1Y5ScFdq//oSlqFTM7n47rK2HCpHu1WjOcj6VkOy0KILx91qL9wxY90p2WOVnqKnqvKU7DdcW1K49alCLomijnbKN6Sx+8HM
# DATA yxW2oio1z02VUyoAn8oppI2VIxFXz5wQ3byANYaf5rd/Chp+7U9F6fxT1ji/AZWzJkdHHyEOHewiUFQzpyBrLSxysQqNREQZqS2y
# DATA OfQOIN8S74CH6QJ7MNVjvi3cKmfWhRuTk6rcMcOCOdmZnDtcKria/o99pxHSgWLY3xIOLJRndkO2mrrDOzogE4Cq24EUJlbCI/gY
# DATA 09Y6LopbwZJFXCleEsqArdWlLJmUTXTk4Dtc/R0WYXR6Xldn4tM6usgZnS2XAzzvys0euWxM0h6LVXrsM0AOh9fb+E5ZGnJfXVWU
# DATA RJqEXblI2LfTi674y1YLSQqsU+SqGcSfuUVeQaDmZfzqfj7gOlwQTw5D8KOUi6jhPqg4IkZYzUe7WuBoTNx/nrmo7fHF4mtYj9Nz
# DATA kQXpyy9tcUyt+chKrVBvXu6/RMhdereQW2hTXilqPcmrqxmneF8p4M666HQN8evr9gpkA+zLnOeQqd9DZKZ4tH6pJPm20AFuIusV
# DATA 2ATKF1VnjaVWtzeo1ZRGr+WLY0gpRAPDmvpn5ki3rCTu0Y8/lpkrGHZwjLvi8utziC7ozvE7SZnm9Hpa7KpFK2qta/n2qgpcH0EV
# DATA rX86iqMop/VbSnXObpQz4znbMV+B7x4jsg76K9gItkUnxjAOGpGDr8L3XKK5dT7YuSgxCB0jkLbBepPPUY7UMKJcyFdk/v11xVXX
# DATA Cx2FuxLp84tETuKzp7Yx6nfFKpIh65pcrXxdsg/Qgdv4HP6Dx5dp36ejn+8maeMzXOfD4yr3XSu1HICkcoaDcn3lDQfR3B8h8w7c
# DATA aWYFsadUQDmzTLMQ1zAbOiWTwOH5dMFuZbHDZpBkYBtYpohhcgWpioNAxfJjtcAG5QHpip2HuNoZzAHE1W1+EbOcI4I7JRHJ3Ze6
# DATA HPgZmI1S6Ve/2JDSvdrLaJ4o0cvYwxojTypmnIauPPLNN/mfH+eBwGvGCyQqeKzkT7qgcLFGuLBQHr8lXz3NjJvUmLLUDR03Q23W
# DATA 7YpWNU/nVcXnauu4u37NYfPqqqbic61SzaJ4USZTwgCElF0N7yGRkq6W8xWdGzCEWXuAhvkdRbo3ayi3VAbICceHREHeqzUbp3zQ
# DATA iIA5CxaH8Eu1qM9hQ6K3On9ECNVHjFj4u462UPdBEHS78KfsWA5m99OS4/t1G0GudLH4tuZ0/FuVGBlaZYs4y6qMN9zApHJjRQWC
# DATA arepK2qL0GBBoau24aI+ZJ896LqjXr6tVUMv+Tl7TMD8hCNR7DmkgijYuCFTV64v7WLLvykizogpvJGXUXmeAH2/3aH/ItduNi9U
# DATA N2y/0AM8AhXMLmP0jtuSrI4vuPUkLWkOHSkoMIim9DSuX85RLrFTqL29l9Z5q7WjWpl25pYFXbBCeyif6E8NdCBwgQ3WX2qanVDs
# DATA Tuwf5+1KiQanyCRnwGh3Cuq7uqcvD05OD4+P1MBc2aPBPtHHuPqkVykkxtEM9VuJWaHlYs6os6y5b2XCuZjgu4MeY8Q9hhXabmL7
# DATA qSIRvFmbKm2o80xOFdA1C+wQDpGhKavirPr3jSlyOAliZP0eSya2vatdkZhPY7yRO6rTvFtyZ62p69Y81oWGBR/vKoUONBMXW2/H
# DATA 4e139wogx/VVu7uzNl7Vuu0BJ1mndzDEqO51QvYzW+629aXuiudJOeSCC0Ct/yNd/Ja7QPesvf2WTcKnti0DyHp2P+uoOa8RnOpG
# DATA SGqttgj7C0R2DJktshRTPhvDq8S3sIY/KfK2jE3VuUbTI8xfupGNyxwtqgYq6443ijN/87bZ5EiXabOmDtAjRaA5qaYuTtL9sgl8
# DATA z9VfoimBfdzryek+ZeCabgBx1rp7DxXGKZwAN43LQjpr6y8+Gg2X8SxWl914uVtXiz4HfZD6XneDKj/pehrUGUB97s8+DFhyBpBL
# DATA cL0CFSteXHOhrSjAjJDIArrhS6U4nxJHMtilt3LVDdXDzPUmSUq4w576ksNAVzAAvKDrwlKNqYjm0uQwGRJplJQvyq911fYJ3l8/
# DATA TvS99aQQY65RQByGyoGpJCSkTPyMYflx8na30hADbxOjIMli19pAtfWU9Rs6c3TNcQOnyCOHCSm+/Zj3tBOn23Xb66am2r/acveW
# DATA TkgzffZe9VBetENoU0gT7Z4YP5Te1ExPGpSZppxG7+hb4+DgZ4ensCXkG4jwg5evzr6+u6fESuHJD/29Gd21ZAW/8fqm+Wo0SbIr
# DATA 2gYZynqzB9T9oldJVtLdfJGGYKXgYXwqH7KELROvgCnwlX6+Ci6pxA4s/iBpemWz/02Y0f0MCShFHXcv4U1cD4VwX3ZB9L8uqyqt
# DATA j4GT13S4vkCC0yyPJvNEbq8w96h8ZHMS63eFXP0m0rNTWcZs/0fjXHwoyrsHpIEsVDLtSirBcHJkYzFdLmJrM9m+Blf1WOvJECKh
# DATA De+87nhw7TQlekGH68G0rP1WCg+kc0VrdukAtA6onhrGCCp1rXc9UDAgX8Pg3saEpUe3luDvo5sjTX07eHhBis0fKG2gqhloRFK1
# DATA CEKgIUuytnTdAVGjJ+WvMs6tdx1jvtCJXfCASxYorZeaSpqQZaDpqgesr/IXSyNmkFgtrj1cCINp83+RIwb51NvvP/+/1eoVz/+3
# DATA Wv3f5f9/H/82NjZOYqxQ5WerOV1YE0dWZWTO4ZZa1gE6BTAhNILGISob49XEvpv2nnR/Stf/Fkn6q5HoM/qXW/0Rfa6ed3Lw6vj0
# DATA 8Oz45JAy3fk8kpSAQX/D5VW4aCTpk0m6XIJJ/8RcYKvLxBR+yl/btL6PYmUZp7+Sx/m+JyloYGVQ5R+U3OLCnXGZm/vnqirhFH/J
# DATA D0O/Q893Ht+4SEi18Hm1XM6znSdPLkEXWY3QK66HO8lN4s6ZrAHzUV0wHHfe4cu9z7H+YO4chPiRds6bm9vB5piTf2res4O9Zy8O
# DATA jzAHnmK4KtAyT7OEqinpWxNM9l/l9yvOtXKFaLC57FrypX+/QsFfVQg932ohzXZ0MwUG7LBgMsSS3FXeUphOni4p46J404su4WPd
# DATA a0SvIbj8vhVO0GnaGAXCh1ww8jDimxrzcQeFVyv6YLogNdTqke8uYDgfuAnHuXG1agFyAotwFlxmpoLoJ4Xnz8iaNk284j2K1huP
# DATA vJ4hXVxS4MtcK9HgTuQiS6v28A16T89hClKsbezeN8jFHm1aohp1Ngs614tYKMiKvna5vMHpwlHueTvyDMydj7IVrc5rF/aCAuD5
# DATA YsuXl1T0TUZK2CmdB96aJR3k4s1g7lm8y/lTSEag6YBmKVlNOBJdGWzNyg8mWcrUThZoJi4x+D0Jsjhr5Hrdu07BHgyyN9jzMyo+
# DATA iJ4b7gDPntF70JH/c8xQ5t8j7DiejN3OylewdG6cQO/iQ56WYO+ipLiWqmBpbRxMrceTMEm4bKCYQ3czXvlcq9mesYmO/SnK2llz
# DATA A2jp2pfd+rkWnnPz5cKNpvFL6ggPob36MSrBdRLTQ1aFc7l9qPXyrQ+dJsKpGa5zK7n+dZOkdGOawnQxTlC1LsFRXf1412/mHbln
# DATA XNpSuQyI6Yl2CppGEFESDSj3oL1H5i4ZcnzsWlpDY7GaVc+loCUW6cPpXdQ5BUycumEwX+IF0DJd/hEjJeojg7I7BXW/06wbwGtO
# DATA FooaMVtG0JrycLqPT8QRqoclgTWGZ+igiqNMz3mSTJOlm5tpZZjnxwaQrBXkJXHbyKqPkO+DbcS5o+rmPb5viy8ZdUKz0owjs2Y6
# DATA t0k8ifgoFN5GAG/u8Psc85WxsBbhkKWWMukTKl8vpFdRdRYDLqyoC5k7KVJqqVkWFS6fu1ykK7o/Qc0MhrCv/FMv6ruzZWwwHTHv
# DATA MX+BzLt3DaK9O0ws/pg6d8FxVkT37l54WLVKL3KNTymr+yaO5wIcXn4AzFTtG/rN0mXymwgx224WcOGgWBGnNaRlW0tCY+YeVSC/
# DATA s/WCEze8L5Nb98cM8MH8hFdyH4FVVV11gZwkYR+hfVtsfuU49VOVHbfToTUs6y/xde+RttPQUUiXqUZ4UI/1qalo+ZWadYG65uQI
# DATA AK7rzoOQRzmwNSmqAQxN6t5dzkzpdmXHDUtkUKH3SfluU5VOl8A5w9zecxmeNSQd5kOb/T4Wp/PUxJjEuY/S1YwsTccTKQ0cvbdk
# DATA Y5vhLS2YDxvjfXMgCO9BKW/mtfhUOsau5BSNHX247uiEs2+t2Cu/cX5X/2RXb/qdspKcJ1pmCoqA8eDmiXbWC0f2xO6C3YysP14s
# DATA XG/vCNq9uTcc6ZoBJVz8wUvQf+hr8TaG9xFlmxiRYFsmiicx2rRPgaf4VIS3rtjhHIiQUgeldr2r6xVWdzGlOrx6aWo5nY2X9JNd
# DATA v/W4IKWlR5zqj2VhS1keVlPMmsisw3Q14evz0Ak/uVWKbbJctzjc37iyj4sKIL8T2O9s74w2lYUYnurqwXRrumKwOUqp1L6La/1b
# DATA F+G1TaJvU9CXZQ/GNfkqpl1lua5pj6zWKs/LCrD1urIhH/BlK0ntlsUVl7C6q42+kMz+X885rIs0/BbHeKD+S3vQ6rj+3+agN2j9
# DATA zv/7Pfl/v5Soqs4HFM4hF3mx01Vsf1RYwEJnBnefvzdXt+Ve92/dfwV22Cswud+u8QZbvl+p12LXn+CDzqS2ylku9jrs5stQWInR
# DATA fO8aabr3H2SmxKSr1ewN+d6WwBMnwXQUBTvOEQXL2qthjYx8hJYhUoog9eceOeLnJRUyVMibQ1XL4BL4UQa2j1J+5PJmmo+Jklnp
# DATA 7JaWTw2eqMIsfBlIUdGfwOKWvqf54yY7KdZ3YWWzytWanGTIFQHoBIHzWCiPn8Mc71Mn3/+X97/k2t6qkPffwZ9/+fCXH/78/T8K
# DATA ZW6+//X7v8Ur7N//AxYC15U8BP7MOuiXu4JaLv+0z9SZZ3I+9RFl5u8enAHVGpcZUOlxLED+6wdmQInTpJ2+C84rlNZ9seMHRKQB
# DATA EiiTBs+JP5uLhAJZCrqCk28SWs1xgUE5MFf1WUJQcqJnFuKK6UHzBB1vSDPnjA/3nnIchX8mZ4TgzvFhcsCWYNOnwelCmWRmZ0Gn
# DATA C7sl3uiQLK2G8sODZwHf/18Kr1zPnbD+6w9/QSSFldzhE5Z///AXVBP+w3+Cx39P5ef/EV76Jz4yWFJAX4jFApGOIaAlAMxN3SnL
# DATA BBRMo34XCSdYTOHD3YMw/xcsPP9rJPL3fwtUg7D8msviY1l6oBSrMD3Wu3//jzCVv4Tvf7UWXiIZgLBuIgsE+3kO7ovyjDC57mxs
# DATA BZbe6VHuNt/BJr7bBHtk9XbzHXZ41wDO3bj8RSWXjjVXLozxPUEsq+eddwylrvt3oQbjYSoFK8aEDejiPFoCdTLJesjGhHO+9zFZ
# DATA ljY3goWAZfjV+3/68Nclu/hvKrWyc1dr7lx/JDp+X6JhFb6aPX8i3kxPX7jJDoxvOzVmtH/z/u/hyy8//LmPf/ADkBnM7l6e9fhj
# DATA Ly7E/4O9t+1uK7vOBPOZv+JK7pWLqwIhUlKpylChqlkSq4qxRGpIylVlCsGAACjCBQIILiCKprmWEyeTzoqnk/TMh14zqyeTNfN1
# DATA 1qpU7MSxXfZfkP7C/JI5++Wcs8/LvbikVOWe7rjTJeLec8/72Xuf/fJsiwIA2dLiCADaFlhYCf6pLWGXHrU6Un+T4Fn7GgdK2SHo
# DATA sRr7T1/+Rv2/LyusNZJiTO6C9Bv7Ri6ZmtfYGyW4euJ5iFhLz4mmH1y39gt1AG4y+8xv9ienY6DoN/FI3AwOA35OM3M4m5yqK1FH
# DATA f9JZzEZMTqkLb5lTIr4i6YTK6dkHAoPzXBSQXY0QI0f8ORPin7z8Z/X33738OlEz/AtMP/JzzAICO/E3L3+ZfDycf7I49AO4i/WU
# DATA YgwU44qIXJlEcMAiB/QaERw0mNqNG7evdF54M8AAflKySVgE1AKJDldRa9qbh2Kfk9AHSF7W9CW+EplxReS3Mk6tJfwoMsq/R4b4
# DATA c14kyqnCOVAStVB0RtSZSbBWRQ8TqtUNpdDdPZCiV9s3ohJrahVwpgP4zSlw+YBBwrdaIA8daFmojWPXkhMIJ7xxkTW0nfU4v3ED
# DATA XzpRMdwRI5VgBlYUPMw7LYh48TCy76owsd4UDl1T77zokYQmcEs23Q2qgS3QosXZoWr0D1NA3hgjNI1TbkX1UotP5RZ0E7oovnFG
# DATA QCgMNHnOizbnBzWfTXImFygNpKV7629DEUbRV3lmHFpBspkqDlIc7EdK+fNTgU2Go1riDuBInTwmR+6sVAvo3YJqQqk0Mur/hL3+
# DATA UzWQvwHxQcl3oeipHn2lyMpPkQ/90psSEF/VV6/+UhxFeOhcjZDeGNjF4dFZh+NkGWhM7plh5GotRlUFxWTvk41VVShG94Tg/ZVa
# DATA SSLtisinRYHL1MF01lTy4xsOs0frBfpcLE5qJxTrbjKzinLvFvGC4l388qvo4NW4Ya3+A8oVv0kg0xaQTPXgty//VcgNQKNyx85Z
# DATA MaCfRXNHp1ITkfEhqwRH82He6R7mk9Fizs7oaaOB7lH4FoAu84JYfs1DawZCAMMCBE6ABhWoLoCpCw0KkWp3qPli8fN3uP1/lkQn
# DATA 9hdpdFx6BHmlpoG3fQVMDPKPqaP0V5ABjY7TpRrHFkFn7cW4g32OnChi0ASp0Ul4eVpZnNFfT2bhLg8+1rANUT+E4plXRMOpaIlw
# DATA q8s65uQadzQ8d7p0qAfKAYTRdxdThQ6Y5ND1rN2+xOFDAmPkFKCGPwfm8PKf4KAJCmpo7tdwo8FjqUWYwgsNMTikjkU4E2JgNp12
# DATA sKayoui6FtRz9eXl+8yfq1H/EzHYV/+T+vuXS1baQjqJLksUDe1UKW4FnvpVh4hJNafgKvqutnyN/zMsK9zJ1LL+OWlm6NBegdvg
# DATA 2KQMJfSeNkSZmKPLPtmmXON/wd4reeh3kvsjJbENe9YIChrsHF3oqC1msvesM0TfKWVkelYPk6g7Gk1OSQfoT1xdT6W57beNTyq7
# DATA rq63Lxxbvu67PZHmEW449FbgiwK3XMGdCbMy/hOetn+B01V09LSgBp4QLafllWBdzn0RmtwpNhzhU0kJk9y828lZQsdDo5/qM3QR
# DATA X9a8+3zQr5Fy313R69ev34ce4dqoc77ojpDS9/mewl7yY23bmB93QWPB0W3kuGipKxhPXJ5gwKc416vFIwplATz+2kmhGOpFD4NR
# DATA in5cgvVipYrg9b9JFcZ9Cqb9rZaERiqVOjRKF/5APw8rcBIBf/c1lQw2H6k8df+MuVBBI6mOXAUFVZHAchmAqEJWVOgfAmYiseJg
# DATA K3ClmLAee1qsuFEC8+QnjndbtLjfKUtNCcdK09Y8aN5CJUEtPRxNDikRAl19CjxgiEFWhJ3yZuKyjLO1jHG6skoAjsWVrsQFTNi0
# DATA WowzrIEfXFpU+72Iab7AQvd3fwjMDKzd0sTIk1tz6SCK5ZDLHMUlAsolhJNvN4M3+d44UbRa84gnBRWYpFUkxDbHDy9FPvsmw2vn
# DATA 3WflPkPGIFqtPqtjT38fuchddVtZSe0HV21YqOqsWlj7hl41DboO+KXvSdsc2SRC40yL5PofUBVk2o76JWs1r1gywv+D0GHzLMjH
# DATA zr2Co2I61YyDo/gp1AOlejwZOzn0CUQiVuuXVOfnaOffcjtoh1y3Pa0s9ydOqycj8xZz+/RnRp/ekLl4akT8EHaXoUgB7/XrJhpQ
# DATA WDOL4uQkORw3DheA2lJQfT4orEff1PyZMVdYPTFB1bF89hrCpi4BDck7tABQhNkrtoknKuwpbRRARcLvsyXeu8SM9s5ydaPZfKHu
# DATA d+tX9Dl0shn9Pvz/IPx7zc//tnbn9p1/8//7lvz/9mfdcU6HUl1oKQeWYmQQ/5NzjANoEwYzdYO1wd6KToHkPFnMqSziiqgi4DPe
# DATA HeXVU7/1JtOz10/qNnymOm9+zbvz6pHkOtXbbAQiNyHPuM/AjRkss9gffoYjSmw5VLPU4a/FGP92U8jBQaa8LGPFKOcQWAWHHW/R
# DATA HdSlKVnLosEwbIwi1XqolLJNjMrLdgakB/8wYxvxBMZztyVm+k8UDdCxCop7w+ooWbIHyqvkkSEPJPNaOmh1IhtJf9h9Np4owbpH
# DATA Og8lOyPszHyS5MeTU7NRkMjhRkFpdsE9oQAy3DFs+1Yfk+UJX9WTyZR2pxOTyACOOIWU40veZXQSHFf9QN+0rPtngzINmZelKHP+
# DATA bFTRKoC3yJ+y98i/giHPTXWiR0bZEJYm7wl78H+ry8K/goYtaAhNgOCm4rq1RdP66HRCGu7Ixiy7/THTBEcMESU7gR7j1uv1utQ+
# DATA Zu2j4FZB+uyvfbcLdR17+TvXuQL6bKBi1Q1s3ukigIX0GuYDYfLyyU1mk/d1YHPWrPtwPbGxDYxzLCaIXDPUxwhp3p039jpbj3Ye
# DATA bNYI6XjegXfWZxYK/mGyNlFssRiaHpza+GtFWuDmPcG77UD9qrJj/je8pX6p5lFdSene+Sv0sfkt6JB+B/ZlWBZ1Df21mtngTv6b
# DATA Vz8l+zvcvv+F/BDRYP/rV/8xdYEgOzzXfFXl2XacLFJ4lDbtfgQ4UIoFaSYE/5yiXpV/Jj+G6VlfxwSNz9VdC9S6PBvqAV4xCW5C
# DATA P1W//SQg8X41rS5VTWjeU0dgyJ1CuW48h3hwDyB7AToV4So7UE9Q21vj8nEobM4qAHvkaAJqdU10ciZxgfyIDbkKRN5Pew+3v+fu
# DATA J6M7NUV2Nz8Oi5i3D7Z2S97u7dz36i/UuFYnkLDtkCp9CZvuV3JLko1cbMq4I2FJ/4h6yUd0qt55hwwchYfnEgP7B7XfSbnzjzik
# DATA XySv/pyIGrjklg9IHSf0/v5n9t/VEwEfKUqH9mZQIP0KPHjVI3J5q4kG7q4pAcJr5ZcJ5O8wTh7d6XR01nGpHf0DcVl4kXfYqb6k
# DATA YJFmQd4QlCMmoEOa5GRpoPIHdI7bdXi+09l9sLP98HN1VvGX2l6b9/d3ds2D7Z2Pdh4+3PmUwVTlJZTPhyp2hKfDtulYGWvOmRdH
# DATA HTWRplNMItr1RD8h6tB2dnhIkLXFy1TEJElUREQpnmbqsjT3l+QliK4+v2Z3A9gVQIDZ1wlILxUXMoTjVosrGtdeBPQuNqsw5YTN
# DATA Z9/a4eoJIAQHbIs8+v35WIniKqrKeyMlXTotcwyPuVKwv6LQfIBA2xn2JYh7EF0Q6tXEbiLDIqUDJtXLoM/NcN3OTNpob2ijO0Z3
# DATA Lm+FGUOD4Zm1pfUm6vvIilDX0jqZJ8qKZpRSyUZTuKDk5pNgkDnAQdd4DABAG/EZcSS66CjIscrpLTNhr1eqw7FuiZGsBFWrV0Hd
# DATA 6pms3FlMfeY81WkFieY/KQr5jygBouugbhs+1wJjuEsyKd/ZG4c/Rpxn20k702yHhWgamJpgDk0IEZSgTbUYa6zXfmoo0MCLQCJj
# DATA ivlZRZ5TQhlSia/JGpEoxgQ2hF+TA7U1myBXQdf9f0IHQ/QlRNEbY0lCkblOPayDMyz/lQJKM8ld+OQgBX3BHj80bqmMudw5VtdC
# DATA fYsz8bRAKlyuIzy1ubCa+yyQgfEdPlT3bMC94Hs3fYRWtOZNykFDTyjoSHvSw8XHvSmqChrQRbQ/qmmnLpa0y98s1CxoKzX8nqrL
# DATA 8ulk1je/1U1i+cr9rY2n+FOpPHFNXcg4voYVVeLAn5EHPDGInyBH+E2CC6kEEY5bAlH91V+iyelfiy+gBmTMqixqNeg7xurpZarz
# DATA 8GAvwF9/shgA0iv8eTTrPjuxaVQccKGipWC8Io2TpgqwV4rGisEAyc5g/LwGKllO3i0Bar4YnPFTU3UsKq07V52HyLRZ+se1D5qD
# DATA F7AiB8nTefut7APYBzbURtXI0TPw+karcePfpZKMQrrsASi5a1wroQSBFNV45NFVeEGAdZAkwJSnkNGk04TuAw1pma2oKzsadZ/l
# DATA LayyxJ7A9cM/OhOyToSM2VXeChvgVw7UrvrcpIZXF1tQgQNKtBJ+IFE3/jfXOR4NkLZeg8W4L51VjnRgHjpw4KcO2IU42gwTjIAr
# DATA gYZcRM5RgzoaFP6u6FDwxZhwwGQYHhi6ONzxcDjup3g5EO81GByUgFso/S5Iwu59i7YDmLkU04JaTUB89cwoRd74Zpod3Gr7T9ba
# DATA Vx47R1hABNE5jeWieU41XTRnk9SXHOm7yYxXVqTAqSLaHqUv/545CDix/wz5L4usvwKVgCJEJNj+ItG9SOjKF/dC3H42HL9wkhXR
# DATA fsNhyU2ML3gXT2eTF2dkxKHT5LCaevKFWvhW2uv2+2ep1R4aClH74L1rIjluY7WduSSCqiMqUfsgKMt2etCYQ1fxVsU3JsMJWUVp
# DATA 53Ss9s0EQdjpwxUX0w3k4MXYEpNxjJrw8JiQGBKyJV0bda/0XxieATW/L9JmuchwvDtg1iiAF9ek6fXQ0jmYlJPsj2tP8xuYw2GG
# DATA TghP87ey2sEf31MUt3YvCwBQhU8PjYdTcuI/iiPgAtDU0aNbiBxJf99uE92M2UHVhQJlujXhdj2WsEKaaumEjEhNBd4RQH2AZxCh
# DATA loSwl+RVQvkaiZF9x8EFFQeM+6I6g6QjPU8pnpoqgUf8t67pXNcU5nRyQwQBpeaIQgVlT+j7iNvUGKVUnlCqArnGOWqDsSoXsQB7
# DATA /pbxE2rgpoEGsmTVf3jhqWhwHjUqIfzIwr0jc2Tmjk6cd+py+ekfQDQCHQnIOT9HMfgXIPGiqPs1Kkt+Tk++Apn4d+hx85WiSn+j
# DATA nv4GRafZACJ9BkRB7smrOFItuIpTwBGqRc2bV3+dFkMqmqSxAAtVT4RyMbhtkGBlzBuWgQAbb1mtqDmS6jHfk6BykyFL7H7K6xRk
# DATA qQpV/CiQGTaO3ZNVHqi22ogBbPSxQX48zGjf4LSg2AQ2H6RRg7+Kzz9HyJ2Q3tYzLxjt3TvvvFPcAKYTuJAronqv88P2hzqOyawH
# DATA U4+mnOvIqq3EZ8VoO1gU0w2NnyN4Hnh54HWobnPK2HSOC/bkxRIkRsCHHJyO8LdlN6MQaM/UeUB/OeDEB3avoc3CdgjutfiB1t15
# DATA whozFULHw0kmDkbgsZ4EruV3bdhDEX44m4xRr0Mzqm6/c8opn0fk+oJgHZ4nuKaoz83EH+hrKCwJejQKDaImdnwl14ZN2SN/+vWL
# DATA VDjH4FKi5BEsK/UFbh3QFZtbqu0GalW7q4ijDRAz1H3W4GO7kdwjWEifUHs79ZQ/kS+/k+wfDxTHzeeJ3nVwmrqL+fFkNlSnbvh8
# DATA wOGz48EpdOoeX8ooJxZZb6cAKzyfTMLMMUfayDocF3UB9YGz4TNEEW65xwsXRNiCTHgqrXtd0DXflykyfmC82ImD1fU2wf7qq1zR
# DATA tZCuT+YuqFrUXY3e9xwXpCidETdaW9O5aqZJ63bhwmva5S/eosUyOn9z4JRvY2gFVKsPKVi2sFdA0BkF0zw0iL9EPyyGbsoHiaAi
# DATA FcP8odr1qxhKbfV8/BgFQAa85EfqcHgh0bYSe4LqHKQhzhQ0d5TWOWWc7qWmOOCxCMeRJ50Gg5opHgiMMWk57g3YsUyEWrhec+wS
# DATA UYOieqzsNZneSG1AiYbMHCpZaDadjNinEZ+pBVhFb44FO8k68LJSg6hjOyLYnQec5l4r1+rJDaExBAPPsIcuFIzy475H9/M9TSax
# DATA QNtrE0lnSH5lGAONVdLbtlF8IqajCVIpoeIaoFCr4rVDHsTY44IJrSJ8KkAxdDsH2m/9cDIZ1STiIf9Ng96b0yoYwsFp4/Rsw1ZB
# DATA oQaJdzPRzeNnTXRGUvLMYAp/1GgbSYu0DrA3Nmn3A3rt7/MZd6FpBmMHnPOI8wsha0AngRiyAA0/LeKspq60N3hbf+SLgZ40g7w/
# DATA OFkgA1g5p/InTBJWue3G2ckoDftXK6kAk5c25i/gMJArBY4b3b39ElmQObnETycyjsDnAKbT6A0G4GgVGp60Ttg1QdXBqapzMlC8
# DATA Uj8AnxCUUeVvYCr8ezhGqFv5iFwuFaeYDU67oxGjjd/gb0eTyfSw2/tC1gf6685sQLPoGG2N7tqKO+TAV9NvbCrKsylGpcq2DSuB
# DATA QwVMp0YJgJ1CfE3VFpBrreqGmf9DXdB8LZC8iJlLlmkLrnGorlalQIPtQoqATwpdyQD+4a+tK5VdF+dugH4Aka5jijb7ibE8wUQD
# DATA fdaiDhL70WTRPxp1EZ00fdYDQpBVdA37OYF2oQ4fcKEM2Ntv0QT8j8n+w72CQamlnsz6xgDDlswKxlJreNJbs/KU2C/MjECmhXw+
# DATA 6KI9Dm4G/e5Iffl6M/AT8isCy8Wfwi0drvH++LXTlOmSay6DPu+pd490dIXppxl/zTlPZnzOYcpK5wPbRaQjMfDl4/7f0br/JYFF
# DATA 4Yg/2d9/vAdQOPDHKo7/52h5Q5gTaaP50kPU0ZsDjP8/Ryern5lYouLJK4Dgg7FWXN5qqwvakq/YRvV12dp+Fdqhvnz1F3630U6H
# DATA pFLQM/hZM2TVbGz64esBIjvkMWXRu3PnNosAL2bds2gjklaTLC5/L2lqiwpza+/a5jQgs92JrcKNTGYKsQ64ZH5pvWbYFn6ih7G3
# DATA +fCjvf3NjYcd3HGdxzu7+1pa4yplN+iMRVqshZ3W824fyLwfzitv3PqsadnNG84natF3uYiW0pwzWtrR8Eiji6rfdrVj4bUgzIkY
# DATA kg95dJxNSfbv7nSIKwHyt93BdbvPLnwcDKwOrVu3q7kP/T0Ze1/9dbLxeKvunCwABmKkoC+Tz1STgXOZxQZi5zLXSyS2NWBGyvYU
# DATA 3u5hEFVNRNR/O3+xSi+se8K/MJqTcE4wlPDXkroyJST6uufxAB6guztgaO+uXWoAtv/qwyp9jFJ5E3OdH3dnZJFZ4sfEbowxnySU
# DATA 1Zw7UsSNBGolXxqfjIhs6BhH7Avpfnl9hRel7a3eChw4sMD7yl7y7ACaaCulgzEZwWTUjC+H465hR09yLSM5WqeNCv5gxrc+OpUr
# DATA XhSZdSoREyArfTLDFBoHqRr7wVr7cn0JWpOzDGv1gIYZ1sUrSR4tQLi4ZObGE6jJdOX1kjkpG6CQAGiB3Gk5CL9oO5NR3ikjZi2X
# DATA M/6zRUKLG3pKfZoayct/QNHjL9H78kuwTf8Ci1MYOTmMaX8bQNL9Gj+l5yy4fskPf2Wg5WhKvCuXeog2EHhJy5TqWbD3tJaZDffO
# DATA YoRzR2yPhaCHU/T/YNT5n8mpId9kxJGzzvrkHyRYABD7xVR49tEDci7kE7fqAAgvyXVP30Pi+uGshtfitck74KtM8Uy5TAShbueo
# DATA icFbP0UAIIC51jQiFWvKG06qpk49Uf8F93/a/k17V3e1LqRRbibnF5j+Em5T5icpWJrJASgXp8cAPd5Uf5A2ANFiaSDcLfqRXQhs
# DATA 85ILsitY1OLXsPhtRCYPYgnGCru+SFwu6nquh0vETDKiWd+EwYu507KQzHWcypIqhkexMVxr+XXHpDUo5kyMF1SNyiKo4iNegdQz
# DATA VIYtC5Wd24GLwHAS9EZ1saQ3RT3SYP/w6YfYsVZQNQmMG9CxlrsTyK/h6Ej9DRYZvjK4XOFanLJzaqlQZsAVOjedd9iyPm1pNLGt
# DATA dPHUMEpCK+2qotWx8koILFRPK63KslsOmh/LdIb3oRhZST0b9gFjWrFuN2oRMFOZcYYIrlwHEIZt6iRrL6AMnp9V8oMpB7in0Sy7
# DATA blC9fA0vtGzajWYwpOpJRxCCo9kgP65piAnT+7ovo9VLrKf+WhkAF3Kg7hCdbbn6RD3d8SpxdHAkTbcjrwWGIKYQqN5D+yV6GyKa
# DATA 8HDcyAdzzv5TSzlvFFk9XJgr9H2KuCpS9lRwUMML50JbFIwzomsexxKOeZy+MSmAwauV3GBT05wjFsiEYNyu2iM3n3dnN0fDQ4v3
# DATA flMJCmn1wKT/y2hVjBBAQO0/o7iTf6RgUINKU+iut/9wT0lP/0WqbUhY+gXeuaQc9pV2OVb//Y8SHhLnWNsxzskXs8mOmKBxIt9L
# DATA 4rL2TKrT3hvMIB2wKsPz3yycGmTv2g+TLxYCRhWMbqPhjwb9jtkuB7wJyhe03F/FGwyxRdwAIqnvTU11eUM6Yw72y1pbDjeynS7K
# DATA uxTZ3mVjBNw1sTfbIucyRAuJiXIqDifUDN09LwW7WdEuN/8HaES4SQs1xQ8MThN78RrFpd5BPK8m5NH/znj3woXZvjygCtueWzDU
# DATA gOxAluQq1N3GCSevGPn1X3xfNIx8/AtU9X4NARr6WvOr0hAxPtL3yBPNdbflKICCuXZSab44s6dgGf0+MFS0Ha3i4BbBiDkWUzNv
# DATA mbedOtr3LTKzjjoqvka8zp4zZoFZGc37AsjcchpMIWk29kG6xz1wt7hjUX6Eg7VpdMRWfzAAKxGKPeX7nVWM5kNuNgv8RQklF3tJ
# DATA Z+FSkbYm8AdtaD9z9grcaIEFcMRIfHv5aIfOynG/pJer6rE4Lpw51ghnakrDt8V2WxaisfAGRhWiWO9GsMq6fEmk3x/0H8MGxe+A
# DATA D3glyMqvNpYrhELpgyWeE/VESC3Do0sLcAWrtivdTxkIznNU1akV/meyoHk6CYSoRqSEUNPxdRXW/UvGzndB7AKDkzUsRUYeG7D/
# DATA RgsB+Lmjn4WS7NFiV9DbG1SbdqQQEqb3AusJ7ideSH0YmHEZ/xRs2svaUti913dWQSmetzT+Ze8l+mBKwalGzvoN8ERZclMRFyrh
# DATA CgW+mwbtIlBSC71GfNlcM7Kr8VjiABz935uy70A3lm00UysrPco1LFdQsLjO1jpRq+MPbtbVyaq3EkmYpe+AuN4aHxJVY8446jED
# DATA Tyuw79UrL47rjFKwEp4uBWU23fe6GUWD0ttSNEJND2j7463tzzrbG482O59s7H2ShREYkW3qUHvEmouUcysaDZ51e2eXmkltYOrM
# DATA e9MCoI7QchrVcImHRqilDtW5Y1eanGVxwkHEleIsGHHlRz586V3q7gGbYIwCZiWv/s5EoYKh0SluNOpfoSgilehas+6HY3AuR1Tm
# DATA /xKF4z+T3gwli+loJI0N0DFixu21y0zn/3VaNxWj9wPeXchcXhSwFRvJriFEOx2kGtv21vGtqsq3SmyHMVMGhCjyrO6RmIhiFC/2
# DATA uG2XX2Oc5ATs2pvqM4eVeEDn8OjAlGzLmYK9p6eLfISzUBlFDHi5NgqlTI99E/depSi6VULlRlYuFg9gqrqouSwL3sXaleByczDv
# DATA 3cRab0JFjf7NtbVI/Q7Ztm0UepoPJUobtuUwLNJN21jAvAOQ1p3DBUrvCBm2fuvde0/Hl1BsReJM0buMEqly1ijyuUIKFI0wVS+Y
# DATA 3tGBK+2jdx1ibRbR5ZqZJAFD20NPzLJlcRYbyq+eDg4Z5tjQ+J0Hm52N+4rEP97Y/2SJLwO2GVgKQ+Wbs4fhI+6YDQiKcm63MdgL
# DATA xV2I7xR31qBsLGiTaZII5F0qFNXJEGgpVlpdP89d8CM2TEMyupTsOP1Q14He4XHBk4z14jZEdRw4Nn4gLY653InmOk8/2t3Z3u9s
# DATA bj/oPNh5tLG1DcpG6RshRv54Y3vzoS2m31j1B1jv4Zrr4HKoh94kUnAXgGso4rjE/6GdObQVWvAubXrQoasA+xP4JAV7ea1V1THB
# DATA nbODdO/Jh53HTz58uHVfT4VuCANqQ9CJUKYsCls7GFN8g5mXA9fohar+MZI9VP2cdp8PViOQ3ybybUUIqsFejWwc4fER3TdcUFsd
# DATA 5XWkRTh68g7Tko5qnvtiyziuFZOegoUO/PnaoWju3711x6eTacQhsI4UZanDGmh3i2TAiOyYlfTfda+U7L/Qu9Lmlij1IoyO1m3O
# DATA H67pWaixclRahXqrSytadIOT0/Gg7zQYC1CSWjP3i3r8mGR1x5bazsRBWIK+dWUSFiNA7ZUrUKlvk0ycR6hZs4SWXbhLzdssIKGP
# DATA NP5v4cLHS0OYawH1wbUjBxubx0UggzVXXr+N5Qv1TXA2l1iZ9os6yUFM7GrUPkCPJvyV4Vai72OxVlxqJVBVa3JOAaO6Bxj3ywHG
# DATA AjLtgfGQFMzCyzxBLFTEG3OdvH3Is6nfETzJeB4WnVASrMwXVA/5tbUS6aZExlqj7KQy0EEMuykX27qL+ST1g31f3xtG1lsYRiTT
# DATA jPKwbEHjE+aFEmHFemxVQoqQhxW6p3PDLd3jK8dnBNFHX7nJ3H9xr+jmpKEwPEVRat359G5FObqF/xU3npZj5FeMgAPp6B+UvsFb
# DATA peX7roTwR4PZfHgENJU3eavm0Dt5GLIl29aQh9Jm9sS+yltpnaFLCqmsJSSZ9Rd0TlWha7as5jHiFGqnkbCHahfe11W2gkYwWhFN
# DATA DC3uqOepjU2Xj0Fqx5G6FU0KUkN/YmKkOvMq1H0kF74bN/hTj2zhTEincRlsXEuPFqNR7xicgKaDEzhT09nwuSJw+DMrjIqNeJyo
# DATA v5yoycq+5b7zOzm8dooAPWPImfRJCCZpKmIQF/O7DMvFlCR/s661OhWIA1wOzV8IRDg/47YL+XVGAAsYdugp6QnCp2OG5F6dObtB
# DATA ySdXlBGWVXQ1caFo9mI34SJBQC5j28JxcS/LA5jtl/6FucJYr7Uq9D/i0kqt2hgOeuCaQrlVDwE0Aj71BepPPM9M0YT+ka3Es9fF
# DATA ZW6q2JW6dZ+uJnZXtILFhfPli1Equn8neYh4cJTOY5ED1ApkGiU+kSfTxaEaUfJk92FCmPGUSZZh3QijV83wbJDnjWpaKQrXfzYA
# DATA AXREGUrHTAJ485JHfiFmDX+2BDK5ELKwyOzO1XoZnsb9qeItkj7KHaHrQq8fbU7ffLS98enG90GRCvoxNXUUPxTTO+Gy6EYyBxVW
# DATA UYaKIyra6jwiBNI1f1/a8Zq/LPe9Dgu1PW+FSkcqUg1cSmNT2nTRfvUc+hTV6wXyDdpml0S8jsFdG5ZnKi1Avo4SWPNRVuDa79Ny
# DATA +0E75NdebchIwDXdgLYxvoft2HcgryTi2lgcHjSaqxM+nFm0JBaKCX7vxZxhLhXnPmM6YAGZTD3ghUJhPuAdYh6vmiwwDuTIcNwf
# DATA vCDEkSw2z3qopzNFEywcj+dgLtOGk53MwxySAFoSe2gp3A4lJGSIBKcvZpApXkUYiR3+dtA/YsUMZjWlN+R8UYOc94eefgd5o8Kq
# DATA Mu+UY8XwML2aFG1olHIwVcO5OnNbcxRi5XeZD4gWR+/xna50AJ6BniKRP+65g5Ks1t8IHV3momaylxMK3jghnAEnTBcd76MZAGsk
# DATA fe8tsmjQVMMtnN+2Y3mW8xhZ5g0X4D1B3NfUIDH1BqvqkM4GErSpP5jm5sfhYjjqM9aVul6gWgW89UqATG/UDtLVPidJ4GmiCBWq
# DATA El3DUQd6gxJCu7lkvAkKuG3RbEWlN2Li3f5ZGcgS41UOOB5KB7TVyC5QDDvDWT8PIKvZ4MWgt5h3D0eIlbWVRhObgTs8YYLhzjIt
# DATA NaZq58HKQPs02WiZWJ2SNhwJFFgijONlgRmCMkuSqZMrWZ0ZVIEwz4hNC9dQE4rpIOuUapfxeICyTBbz1u21NVZRUypI8eGe+XPT
# DATA zfl4GRdd6aRJLroSAid5+Sty/1jVMf+vfhr1AbcAOr/UYKWUl4m9y/8ZFTngh/5rddQxLxxeF5nyKXkSCKNMhMTxmcWJDYjqUfRk
# DATA m+7hcOhGA1pJqHPQX4Vq6UbOwZVZNLcM18d3FBFItwHijftZZL9G4u9k0hZ1MGFV27bbXqweNmsj9VITWZZV5uEVDSySLwvoK443
# DATA xVC31+fSV+O8sxM6gYoLSjqZuiYbSbRGfcwnjePwGdmHNCKK13dy9/B3Nw2iIOYkzhu0XjyWWA48yfQ1s+YquNLMUQ4J8E0XZTK4
# DATA z5jAL+t1QBVEoHl5GIydahPjxHwwqN7GYowO7yfDHG51nckXrWVQ8a5sQ9XUBQAvY+56nbBYvHXdvxPKd0RkO5ISSpw66Xmf2SRR
# DATA tqtLBSQ3utsSh5ZLDiLSGzldkLTGXEntwg7qkKtTpaBVHDFwyyVNivBR56TpYIcC7svtkYN2VtnROCqjOOIeojHhKXSbkLm9eABC
# DATA I8uYcV8MzmTGpEsScpuGR4TDm3msAvrGEAvaaqCjEP8FvT2BZf0Hx3LwzZ9Wq2cIEKz5gEqkbBfQmguUa1p1A9daPlmoGiQW5O50
# DATA coIhssXPlmUFayTgivryK0SD0K6h2m0XsjaasA/HanPlA+MIVJehLa6nGXaBjYGoriQTl0dI/UzlbP9ogD65M+0ONYsMjEPI5uzD
# DATA OqEyU2EHZXaZgcNTR5E4aBPiFuT+Ll52m+ybBTJKPexHdHLg/zg58A0mSq7xtBMNci6qZe2I0oPcEeasAD/XU970VqCeyDng2Fzk
# DATA 8OJx1hCBkOoLNaeyJKTUkSUugotO9cOuXXdJtWCAtCOz7GxW0YhRS0SZou4VylR1I+XZRJ4OQ8gKbmUaEP6avu/HCUAoNkXFPxaL
# DATA tPCHXYtAXVNNAdpKtmRqrPxFdkcpd9Vd/4PLVvV6dRhp1K0nUCq5YVeOuNnmrAlSHCxu2qdosZJUvSdnBiMuGQS9AjmY/r/iq+h1
# DATA rG6xo4EivB6zig1OK4W0jdSR4V0M4KbL6KPdzXzc4IsojjsrZ80RDclMswh9nVWwMbCxQux8CtgQHzqoY+5nxjugGI6davJHavRx
# DATA 3sT65aLVUvJ0ir4S/SwwqBbNjakFHTv4xxWmyv309SZL1/XGpmv5OSsTt4tw2ysqSyPyhQmibGkX8Gb0tsyY7xC0jTdgfSd2tIOY
# DATA iwptHKiexurkHzrvKpW26muMxcBSN23wJZbp9rvTOaPse2GZhanEqmgbCvOaO7pak9yc01Pij5pgTxIXx8hOLF2FNhhPTCmC+izm
# DATA 4HzzIH9djo8o6k72ppaRtBuurgOKzVMneVHkAhxst1CLlWbLIKy0nivwmK7OtarqxYw0VF0thhBVgVbMFeiMoOpzi6hIF5PWRERF
# DATA RaVbUFNn1D2bLDBy2xFCQjZZkZYErLJQKonepWBJV6otI98oPlTfb+KfiouI27ajonUv4SaTsmFDlVIpvybEOBvUzgvR+uwxbUaz
# DATA engLEkto4GH6Gcy/ABY0q+Ss9WYQN1Gl6fVMkbtH+j5VxeWVvDjrDFP4qDuV16dlSRMynWX3+WA2PDrD+HgmRc0qqiy+6Zpla3ve
# DATA pjFVl6MCboZbuqtkZKTXtjOSCWQlSn/Lna8Z7qzxfKJdcRI5enXqXNXxMdKSigzCTkCVy9jUg1p6szsd3oTsSDcpd0dKXgbQBu2L
# DATA mxoRdApYZxQxMBoeNmaDP1Ei8ryBZsQOva1575Blf6JmfKTenetMQP1Bt88prHBqTyZqIibjYa8Guv71W4SxeHoMqZuCAu+Zz4W6
# DATA zNedgDWOO9yAf8j/TVu83s5AlaFYnZq5PHLPZptybGVcudN4jhTcE8SqBW4caoLjHx1O+mduuh7dU1Ti1dbXbt1JbiT4j5qt4gRR
# DATA XnI1qFcgY0Xe6pSv1Boc3rLSB7Yk79ph/nCijs8GuG6BQauO6CAlCaVIbWQ1TKgoBP0eWvS+NMmjyS2bUH6+fvXTl78m9JavMBn0
# DATA y99h5P0vQIkYuZN4a8A8iPcpKqQaYH8s03BRSjGCBVNS+2wQJltHpzXFGFWpBFJnp3ny5MnWg4YvOtYovQt6skGmXWy/x0FVd9bu
# DATA ZGVkofrmiw+6trOHw6yLKa+7U6GGgY99aa6b2yAhPJL5aDCY1m4xo4xrfTkpBKEi/NYD5iH8Hq3n5dX8yct/Vn//3cuv2QQMmRYI
# DATA qy/M8h2DXvi1SV2ps/WRufY1zL7XhJyz3DTwv1rcoV+8+isAkPCTa8LoYvb6kNMVy13GCv2tCV7DfArgWOhGYBPbo0+Coq+kEKDg
# DATA DdCSp57WHD9rkCkN/3TU1fgEFKo22CpSse5lGum4qb68CjNtjqGKNkjFKsBmtUrMXJjrrSFPVEMzh7jZJjnqLEcOqkrh342N2bMF
# DATA bJ/H+KYm5NtWp9Of9DqdTHzZAJ/LLn9SS03PUnDsmIBHTetAG7WMTUvntZNeC9plQYxG/RqOjyYGFjbWoLplUhw/wNa1HuMmA06v
# DATA xLi+tIzGv7WSitNdlFf4UurHcrHTcmm1SgJbNVKnrbdqVFJ55XBbXD2hntm6i3LKVKgLvX6ye0VlOCELF8PadARwh0x/OfoSm49P
# DATA FvOFusmeddQRHy3y4fNB59lsspjW4h/HO6VLqeF0e7j5UtICzNWaAuyuEuVaqZMBJa1YP/iElTZxBE5XpW3waOHuz3gjeS1MJLZ8
# DATA 6l2PqehQSytRQ9Fqh7Kv3bgd2MCrQ7wQ2fQOQB9SzwrFJqbMia+JdQPEeBvAw35qXBb/gdJ5LXNo9HjiYrnXPNIGTE4TDpBAiEiX
# DATA ZkTjJgfE+JzpcXOcISRoJMcZt5cIypBQIyXsRXdSYpoNwbeb89zhJ3Srd8fAv2kR+Adf9vmXjXjkBwblTf4mx0H8LbMnhUnvQIjz
# DATA 597PgGertdBAkXx4tpiLFFTMqihAU5N/SfIlKxDkX+YgJG3qUW88HzkiiOOO4PFLutYR4Z4Ai5vkdPFCbSE6R1IK9lqqJC4423Uo
# DATA stO5v7u5sZ/8mH7sPvh0V/+9vfPRzsOHO5/WKfW1bYbudnnjqI8N2FbViE5TvNpBC64Ai6NpHMGLGvynzk8e7tz/XmfzM/fa4Eo7
# DATA kUBp2nN4Q+svTpS8JhVTy7agVjHVk8E4hxiFbt4bDlvsaQyW0PG8dSsDAUItbAedSjsd3P2dDuzeTie1Htr58Nl4cYILDn92R429
# DATA rY/3N3cf1RP7+5Mnj6V3IT2nf2pUQT0ZdU8O+93kRqeZkNPrcF7Tl0tHUCWJRsqVNXmdMHeM7w3O6CoRuVWR+Lx3prjoyeaL4Vy4
# DATA CniAzgOqzKD73OfQDtzn3JInhmc6oPTlP9irhrlMmntH4K0TdTtd4mqK8KIS8kxAM/0OwJgUNfuDf/vf7/F/J93Zjw4VDZqefXNt
# DATA rKn/3b1zB/9V//P+vX37zjt39TN+/s47d+/+QbL2bUzAApzyVZP/na7/d67dXOSzm4fD8c3B+HkyPVMcfnx75fr167uDbl/RDtwe
# DATA aY5ggoimgyETqMXJk/mxkqafHcfCFFX5hqplhfmlvtPp32AeBYoF1K8/10+fDeaoS+GfgMc2Gh7qn8BR9N+TfAV9puBSropotgy3
# DATA Ll1kZhpTFFv/CW3qv6Vqx3vm9NXV2pqni2Gf+sDEV/cBlQyKY0y6fcWkeiM1oMS4BZAmxKgZzNVXDZp1Mkp+gehrxXs4AbFqYgrR
# DATA GMO+etESsTbkQYXCBAfy2ZCQFeml7CvK6anM0AU8LZ/3h+PGMO/O52e10M/THUH6iHyZExFCqKqdDSEQhKT8yRgTo3cpg82J/r6Z
# DATA uDI6d4mXvsH/1mjYyO9o5MS1huPpYq5fmundnmizsq9iByWbfseadh4aRXzRmw4Xr8HdFW/tSgKagukLxNuT/JmafnUc1JavJ+PB
# DATA qWpj6fxAw6Z+9ccPEfH2HhwcPC5HFNCHuk4IorSD2ZgObQ87neF4OO90uGekqJ98oTZC6mAjWcMDqU5MRCv01YlRaOS9YyUNaD/f
# DATA c7KAGKiSC6NitSGwYIdtwIm3v2CNTsE7CH+pyZud0Z9Hs+4z2AxRx1dvjp6oZ107Byi7ThZzcQbUfJu6dc1pfDytlgaSQROW7b0Z
# DATA 6Pqtdxpr6v+tw2BHEGsNZeBHs7meXlTp8e7gZDJnWpdr7Q5F6NDSdhOsONnb+ySZL8YwMjgMUCKVQXyjowauJf6FC0or2JgpWW84
# DATA xdQhvNLuV7wP0YPzs9WPJrPT7qw/6K8+nk3AaTaxyynfqr/gnZ2BC5o7m7qwwgRxAqkLt0OVDF/igILobs+fPHYGCAZVZ2BEYYd2
# DATA NYMn+gbAMRROOBrCUot5AT/jKQZVi+Dom+yOd+OGnEcnN6tdDHcvcNmDdGOhejgb/oixKEDZ/OFAXaxnSNPs5/bS150DxKvvL45G
# DATA rELETP6o5h9odlmHj5EuwrTQmoi7Fr7NGlw2i4/jPsQPj+er+5xgw52oF6unp6cQ+3OyalqlDDe2xXBmHbcNxUMGikLDtppBXHLt
# DATA tsBIgpP68eY+W9bXswqe3mqjhDtsV+wemB+w4OLWgQlswX8M2W4Z8u2ADoX2MLw+i31N13RkCNo+emeZgVSjAzCYi2OevH1LGyeF
# DATA jbLIRAnZQLiiLHk/8b9dZjn0iReIcLo3irRM1KV29mxQ4KjIbFnYWXVPYm7wlzIYGj9IkiCilr4yi7F7nGSN3v7yagYad+fWd+vJ
# DATA 22u34D+34T93LgjDljfse8mteNPSrKdoiP4gK1z9ABti2cLgZk6OusPRoN9EjpFoB3A7iEwGb0YWoha1V9aTfdq8MetlyeT93mdF
# DATA fTIeoC6ZJ+YemJDBeeZEFe0lj3f29mFXoMesH9UKnVO3u5MphclZw5xQoOCbelJDvIojtdHnmeNXki9GcIj784a+sSD6pVd1HQrA
# DATA sx+p1huLeS+mFiusbJhPgLB251RZg9E0aukPgPW+tbbWXFvzgmaorsb8R2CViocemua4rK6VvmlFO8zni7/o5rpEzS/dsH3ObH+5
# DATA q6rTPxA25vHzwUzJoTn4wOd/suj2QaabzLuoPG4BIE93OCYblHGNh5ufw+IJmACvneRNocVRAejCd5mZmtXFaITpimqz9GBj9Qfd
# DATA 1R+trX63s9o+v12/ffdCfePFzRfKpyTy9icDYtZHwzlK732b+SmhefA25mygPsSAuRUdfLPIOyfdKQoodCcCAWXj/v7W9zfRAKJu
# DATA XuruBA5k6YOtvY0PH24+QDlseKLuk/j44dajrX16OngxBbsiPN387PHWLj2djDvHlCPXVmGy1tq5Y1cmk07N9m7pjIy/GE9Ox1ov
# DATA kOiayNwFPa1DO+AhDzpg2yRw4w4WIKTDtazulYDPOvNZ9+ho2NNl5LKuJe+1qAn447tra++sf/e7t96+886dte9+d13fWrAU9iBS
# DATA aNnotsbouZ1wL9TeXcANNjeLCD7yz85QNouMrAO7d97RxWgQ6XhCz9OssZhOlSxsUfh0feaGsr3T2d3cU9RXreWDjc/hn083N78H
# DATA /z7a2d7/BP74fHNjV15WihYqV61NZhBngM0ntlvkP9adwaFDGId20CPgAtiQNOOb0dt+3jP1GPAF+Cw5HPQmAABiCspjwKl1aMcd
# DATA wEwe6C3Zbsvdah9jh8zutsYOv/Gd7c4nOw8fQP1neaLPwD20Rz6n4wp8rc8acnODA7T7wamlI5ZAkXeFoVH4Oa62RO/5wWA2UQy0
# DATA O84TCPXGA8vwPZJUNJLNF8fdRY7BH70eJYw4Ub8TaiDhA95wLriwmd9v+Y2aA6dmcz1IzUDzjHvKUhhNPi7iwYG4MKZQSewBNbtK
# DATA 58xF5uYtck3uEc/30F+yXT23NOlQqd039yxYVXK0mC9wqcZgLcwTdMC2eiV5vY5tVWsNhG6X7KEnOXisURpPJdAkP1KLe0/Jy3N1
# DATA racunnTPEtXqmHhBd4Q4K0k+BYFf047uM3RLXnFY8bllW032mtdbvMlrYGj7BlxgrZxB54FepZSJ0NIgfqwtO7cUsVtdv7V6e33/
# DATA 1u3m299V//eDALYm5Z4+hNX8EEKfVXtMwp13e5pwNM3EgvcMsrAtoI/j7mgP+DrCj4G4irnhwcGvhvw+ywJgvVSYBMEX34xEkULG
# DATA wk1jnIu0z/1Od54GYtqBfrtBsO3+3IlvRXbnIcIU2Rb4WSrzRy4EMW1BmEWNS2XJqlrT5yOIasZZm/yQfBfy425/cgpRz7kYhq3m
# DATA MuR7Cpqd3mTUFGeBRS7UujIIGGmfhZuF/k5JXZhusq7j5iGWuGZ7Tf4X+POJWjjQO9XEULSmzw7wsX6CJeVQveJ5bou6SCm6b5r1
# DATA 8XwGmb7c+4JWeHPpA10L+X/SKB0xGWqPRAuXa7RN36wa0kuPY7M121lzW9A9dU8DXUMyN2cA9PFdlG3UbZ9KwK/bt6r0+bHuq9HH
# DATA OqKqFFM5KE39iaLqbMDJuV3SyUeJhginKDAVBEsV79n2JAm3sNTsyoySQup3IJqKtdpWlhUOcR31XhOPrIEIuUKdqpE31Z8Hq+tt
# DATA f5+UXhvW79bv3oF7g2ouq7IwEjuA1Lha39dN8mMwE8GOIJ0xJ6ILvaZ5AsPlSbEK3HcY8Lw4DK9vdcPZjK8l5m/lmxjYZsb9QZ9H
# DATA 853kvlmaRAlFarPMUUWpPRiTwXM1htPjAdV/gpob5MBdwJ0DZy2QYPhCjvdHokTDwaiPUqZzZbMHJyQrLuVAaqpHa/llPcbAijhX
# DATA 2xBFRr2nXjkkid/oeSErgt5m4H8LUo1+ixD8/n0bJx8vrQZPPsq+NzD33DXJoUy9skhgtrN1q8kZPhsjOzrP1czSTnBVG7mTnT4n
# DATA fxhECTSHJ8rEERD4Qm4o4Hi2h9GP2ki0dLdsQJomPx1otNadDp2rtyaT6rnW6tZQ+wTBshB5g2bmm4dnq3rvYJyOQxNAJDMBhN2j
# DATA ARjGrJlAghdZ06cMzjBWUidbqYV5oaGoZVF7sEM8hsZh4rMAl0kdLR17laOeGeVFsO+gZeegTZld6jiXlkdPjo7ygVCTr9WTdfKC
# DATA cCvVmH5L5+oDqrGlNYf0E0HC/hCFO/OGqncZG8q4cSArfEVAvQcp/nLzdjsvcHPjF2FwDBS0KhxEmoLMMtWoKk4/Ox9o5GN1mUND
# DATA NK7QPdIG6ofdBAFDE3XvHk76qRdbCu7mjHh8wL1ph2HWocopI5hG30xU3O8HCzKWDFgUo6YxvDVH6ETog8kk7gX1Dsbg5VqL9SO7
# DATA R3Oh7y7ww1lRkCmwBMIC4JK4fT5UQvEXPit0JgS6Kap5P1ZLkTpFu1PqYdMaWc4v6r0WdC9e6SZWwXdQUHoPwDjFOg0M73BQ/dm/
# DATA aZVa1pAc5zy4pj6tvHGb1IcLh2JgEQ2UyFiRVpeMAZvkX7qYTxfzogznRfZk8oYxXUZtAKzBIdiSVT2HE/Cmgdp4kLZsK9K4omuT
# DATA 0XNt+DNlGSOGkMlzhrhE538NRldPfACZ4ZH4Xg4KXaDHZzXxVvECqD+rolJV41I3+ATsBGdwkXEmQEdT5o3esepQTRBZ0TXeTi3w
# DATA laDx05OO8XaQkq8o5nAksL8LdxvCtr7/ZG+/s/F4q7O/873NbSCuu4AY34N1AYsEmYcTk6Jbq4hbTlWPNnZ/8OHGdufJ3uYuJOtF
# DATA DR7rTLt9JTypGoxLj0gkbMT4eHWPN/b2Pt3ZfSCr059An8TkGKcC/mlYBkhohmdgX25iUXMsWD2h/5R3uqZp7YKt8shfQSYAPIQO
# DATA VUR8Aa/+OQaUWwVYlHENWZRYpU8Ansay54N06Eka8jIC29DKP62Wdj2nLzpYoRV8qP5suRqYPqfy9kaF5wXqESNK7TaAsbpigr53
# DATA i02M/UPWixlGLQpbnSyVOQsLB1Zk1WwK2yiJ6p12z8BQW5eqXdf6Epkcfmj1ndoNW9/J1N0CrmW+1ZfChtzVJRlPPKjrPgnZP8QL
# DATA MZVJ+UtDKepLiy5kqswq815BCXAqCcqPLP394dHRAKH76EZwDxudqDkDXqIkXo8bo78+M9vzlLuCx4LnPtWTrx7qP2WcVTM63Iss
# DATA CEZ1h+HGpGrf8XoCDhyFbuRYHW4q22XvgPsCBYRDDLqYtS1Z5nTu9lDrHrUNhUk0TWt6UcigJVi7Zct0IlLqPUwa/qGe4EZ9hDky
# DATA /Z17oZV6YFc6YkGhmZxbIeMCpMNu/0w9VDdYDDZeHFzXC3KdcqotNNwIFNe6XcqI01PiCX265DNQ1Cm2Pc+5eep+dpHKLqLyBr0C
# DATA mWxQBh5VRdMY/v3svHBcsK5lNOzxbKB68Ox4buzmkiOq+zoJz41kFy0fiV0GN76oPzvrKKHHD+5IH6jVU89NhCgZ5okMhkfHxXww
# DATA sT9nirDCmMmpM70vXYvRmD8/VocEuvYB7vREfQBsDu0LZ6Cw9rt1HzboqHi8EFwoOsPSByjmWTsMKuw2KkV5wfUDmkb8ZTNQIWQK
# DATA r7u8qCExABsopTJjMtG+p83YEbJYTNctemk5rbUutRFk0uilrtDdypOgCoQHOqyWIgfVMC1z92a8te8kG9Y3CewrSv4dTRS7ZR1T
# DATA YkB6yAMdHYkBwGbcGwLyPELzJ4dKQO2PzugO2Ig25MTqv/4Ux6dZX3s19+LXZcyr+Cjf5/GSNhvi4Iewv2cDOH9Tc87nEzsfUaAH
# DATA 2OrGCpK2NU8Ix0SpbKt3XVdtz0xp5TGXueWsW9/2FRtSbMUMG8mO5tcOZFps7xUwST0APuPtKLtkWTjCHgX3jjA4VoYyi6OmCrnh
# DATA 3icbt96+u/fk0R76tVA2PQ6DaOTHXfWyNvXQio8HL/rDZ3A8Uc2TIPOYUipW9fvpOCVzEErAqI8XN7dno8lhLb3BpD/LXB5KFLnP
# DATA XIyn6TpvoettYHWSM8pC5jkV025tThl6CAUs1/HXYimj685QZ03mr3uJmG7UK+XY9EI9Bus7i17Mp5TkR8d00sdDlUZhCa6ESBAG
# DATA WaM8BA61qQ8LcC9SXJCd6DcFrbhXqUotkeagagN4dVmFq4sGOkDPOQ49b62rG3qsEZTSQqgA6fuldYe2MvG6qDtKPFklkL9YxHms
# DATA J2doJiiObg8+0DehVb4JlX2t482joeaw09ZRS+7eAeHR22trQn7QYeN2spvJ+v/7k//lbfADpPumsSlG7nQmOxJH6C6NlF0WwHrJ
# DATA u4iIckX34T/a29l+gJDqhVcVIjhXu3GYp4bIYB4XkipRvgS9DXnpNYSZSxAAbF5Jw4DWq6pocTiUajYrDspd/28hdtXPxvPtx3++
# DATA c/vurTU3/nN9ff3O+r/Ff/5+4z93TsfJZKyE6Tmie/UHybNFd9ZP0F5xL/liMJhilBMcMMVDEOwB/VLOrA/Uc3UgoXg0EhRveJzJ
# DATA ToRw8hMCjDBxmeoojif6x3DKeS5fPzL0eDR4YX8s5sOR+TXvmlhPm/TJxJEOTqZAKlZW9sHFMNGZRUFPTDiIOFvpyu7Ozr7W1BMA
# DATA sCm3ipCKBjUlW3mw+dHGk4f7nZ1Ptzd3O/xlenMynduP0pUn21tejTkSpT7/W9RAQ0OiZSv3d7b3d3cedh7v7gCqpFvb4uj0pkwq
# DATA 2ej7NcISzSbQ472t/c2r1pKTwH7/4dbm9v6VuzIaUkjgo43POlBB58PP9zf3wCnSBsqYl/BcidA4hZ39zc9wftP04Ml4OG+vPBDS
# DATA nFX649ZnbRau6QqC4bbGg/npZPYFyAcN9gjqQ5aLmZ7nFcol1TpRsswQDdhcbuWAU3q2V4BnttSFEbJRrmy+GPT2wO2wZc4kn8ek
# DATA bOPcxF4p2q3hiVfIpRK7CZyqpWSelYMtwnZur3zaBV734VmkY2ou9JJufrT1GczOgZ2JbZgJjHVsP4X80CNIOKMfKWZ6CCv6dCyF
# DATA YsKe6NMkmhJwgvJWqpd+4/FjaMlr6D6ubJ7aDcJdOkoPzu2XF25faD8k+/cfxzvC8bhcjMwWtkPWyHcjzAiHUWUOfC45R8QyyaHs
# DATA wSFoQM24il53Cj6sHZK56WFJymFqHf8rE9LpWwrvQCe6xbiaGhrZGE47TknMqjc0Gf1W3JASuFkPX4wGCCi0lmAaAHwxzDu4YXrd
# DATA fO4+XmDaXrxB+bc1CV65kXCxHof8bj2GetT8jQdz6WqUOuZXEAqprczk6VRLC8ZMVUkd/CEQY8hJecQgsHrc+Ju9LronwxF6Bg+n
# DATA dzGoMW2m5AVgQV2H09RoQbn6wDpRg9tPTb/O9Psh5SC2wr7+Xv199+23b7+dlc2R1p7jeQGxVdjLoabZYoT+qmnq9816rdSsk0Oq
# DATA ZPveNOljoXNd/CIZDo9QPXB9NLmOh2A6fyojOIu+O6fZu0hy2FzJOc7ZxWVq6M8mU13QWeYjRXvIFWII2+Ec2apq8XwFVD/omAXi
# DATA PPzGeycI6qAZPJ5MtKivpPjJDNzWVtfX1NUPDOdn3Ld7K+dm+i7UuvZOplTLQF1GV3Xs3Q8X6vFU3TdXqMjzu+WFLi505+A39S0y
# DATA tepp6cSp9zAtsr4jitwuGK5+WzpgqE39H5B0fWwoSTPOcg2ngveiMOcBCUvHR3OKPKLgb/yAIBAH8ACXRtNGl4jomhq0qhh2iWk9
# DATA iqrNU7ci8aF/TnYJZkNrRbtjOm6YMjxRdVN1GpKpO87pmg7ROkdpf4B+KOEOe0rI37GOIwEkgpCCag2nzNyt9XBWe/jfI/xvymxC
# DATA tJ+FX5SU5fxuPXVVPx2O+5PTGgQg89/GV3MDuUHfjFr1knzBe6MJhE+gr6Ya1f3BTAnmSJBAiodo/oSZVdKbdfPjAaeKp3l57eXH
# DATA otElpIy4r7EHrrYPBIFR07Y9SSan4DVJN5khOAWgUAT6dMWlyeqv5apcsZ4hIAICUFzDskkl33Vn6CP8x0/zG/b8qx9Pz0ErhpOQ
# DATA z/uKW4NWrfFIyfRbD7e2NwtTn8amJsfJ9iY9xZ3B6J1L54yVTmIHxVxWRRzTk+mzWRePbEJ5g3ii0MIFngwaoYNoCVqx5zkdjETn
# DATA KmtI2N2iTV9z8ecghUlCnpCC+JvBKjpIVBBed1i+vpccjbrPci0Y3VMET7Igqlct8ABufAufsRDLsDzq39vGQnaWhYeYCAqGYtLZ
# DATA W7JYKWyN9F2Mjr1I48cnulCyUTVLV2uR5wj+XH/7hPqgiY0ERWYBkV3BAFjQOLqhO32Zb5uUY3YHRwsK7k+4vA5M6dfx7jyZddGD
# DATA Td+jGydfwN11CqaJFjZFvmoYE6wE0lbawL24GgOH9jAPj/oW6xDq9rAOoTUaMwnO5q1xOjMdpJlwSpgwalvGAkMjqM/ozDmBk5wi
# DATA ETiDpPnOM6SpYpwl1pbQmVARWXM2wWTagO9RQ4yXzrIs3XirwQvTu2v1c/vNRRok0taZMWaiakc8k7fCt7jmt5L0pjpAcFBERzn3
# DATA o+wi9711BfVAPblRNkTgOSCGi15HBHEMCrZFjCheRRKny60Qw1XPwasOdUWN0+Oh4gSpeubGoKsHhWmuaTICj0r9nPZ98JpDb7wi
# DATA 6HQZ+RoIcS1T/3QWagzXECNMXfAH6teS8hjz+ofJ2mTt1q2y+XkyBmf75MlHnyZiHXW9MriHGtIJVIWhYTDvMtSNLkTd8PkXPG3s
# DATA dbb2djc/rumvdF9xNPJhwYD978IxvsY4OQTPDgQttHDxpySy/iSQp48zaOiXsQat3/LyzBbVUdPBf67fgRvLpL7Je111SsQhRnk2
# DATA rX3QVKQh++BgbfW77fP1+tsXfKDrPKSslMrDpHC3MLvDYnzCahay1ucxYs2kh46iFxtMnIhqrF+G7nlpPoBnqiNIIO/A7RZTnY8t
# DATA ps5KC7+GXB0VvkKPCbsUcVgnW61IrG7FiKptceAq7gXmGFXSGDgdDDtXelK/gREUjiLuI+LtDN6cb2jNZSoHVm2bDMakY0J+d0U+
# DATA ZpTlcBc4mTwfOAzsqtyEAYmblkSU6Ly0IMDeHxjADI+y0DYN7hn0Dn7d0q7+yGSnhUquqWGp1tWEaqms7OJpos9C9vHfDrc0A41z
# DATA ELOe6gLW0Wtaxgf+a2Oo/jtkau8DT7sEq41P0jJWK3wYFOND6CMnpvepb8y4T8089WwI/NQxIDzGpWA7UA0YZnf1aGP1o0bzZvut
# DATA TJsQapaTKt5at7+yDzKftfqrgr1cOkfh5JSyXn8naeqAjR2stz1UKaBPJFjYj661mLbABZ8oyEl3SohZVM2tto6troMPGX7hnf7q
# DATA ozkcjCYQvDCfqI5M5scY/IBaGhlwoWhuzGbEtNYCTKp7vwnDiJBfh3HcqB1EGFtbzIxOfymZHRibU4uxkM4nyAvHZ6lhReq/mcC8
# DATA RCOdPLhLmS8Og3kRj8JNGr2Eu3ucloNjdejXN8Z4zbidcZidFRcOaXyBdLJMugqrL5iqpdKHG0mPBlV5nTfnAh0fglPSXLl0j7w5
# DATA BvummrmLyxIlNioYaybcz+vsQgoHVt3uWZLJMnF3z1YuuZB2M1ZKn6W3uyduRWaZJbDRoDteTDtTzPdLeJ7aXdVVb6h32l3AyVBG
# DATA Iaykreoe5pPRQk0vwUI0GmzrIwXTPC9h2keaIXGP8KsmTPP8+ELgrJiE7wiscmMGnuj5gLKmscSQZ6QlapeEbyGSX8vW1hh5zJvn
# DATA GTKjbk/mH4G/TcShPgBNYTgo5PcPt79Xg3YMr19CoIMpYCFLzYLp54UER0EZy4Sn2pnB0wFKupldTNlD0ysWNsDwHJxYp+tG3NCR
# DATA YrWwNYwtkV2iYBOnEjM339//LMvizfpVODLUg61dd07jlVAUvFdRLZDGnJpguvQDpFIwsnX5lIUr1/klyy69rsh55eLEVpiPK0yt
# DATA d1YR2pbOKoEMeB1yDmxwwCN8IJ4sBxvgVDg72w8/95Ph2N/bH0LqGoc+lZwbH1a2LIfO7DCmWObDC9/gqUXOAv8ZT2pZufxduOLi
# DATA KCTRnV91d0SQ46rtCI/YCWxqI3nXKBDfQTHmwH4omlVu/r7ciQac2OsBLxReLfroUaxuy/Oj1Xct3Chvrt7xcNSf8abh/VfKWSxL
# DATA lhwkFMe4Cxyfq5uxKIp67+R4fGbUPno8K/7t4CYB78AU9MA3grcSApobyQAG0LiyFQXROLO6ryZSXQzOnGXNI+tqBqM5Kvas4ea8
# DATA DCYRv5CzSF/xVftoAjKyvpjnzLwjbc4GJqgWfzuLrUv44oESZHxcX9RSMIRWgRWAkF4uYwAw3N+aAJwsGm630AJai204cOeMbzg+
# DATA Uw4xRefPm4R2NNDBQ+t3b797x4IzwGeBuO/TMujctDuc5ZhVPI+BGwtEf4ZIqmtEnDGGMIbbksGSqIoKO1EgoJBJGcdF0cG+9pUg
# DATA rgBgyYEfCwCuDKLowM0HTV53k0PIuNHBoXfAa6aFfzpHXIIlzTHZKgImVdkVYhS+u5p6xJsCnQ1I9K/B37MOJD6z+xWN8+Z5WbMk
# DATA 6I/UMNROZD+5PFldxa8p7ygDZ5xSMgYw5TnbDw+16ETDSsbBrrQoIpkzyd4mXxHipWOCoE2LoeXY4i72D5VI8DPYrGkqZ1CrKLAW
# DATA nQK1nRlMqXm3d9xhFFAxIlTPwppfZX53qTquvXSGw73D7aJfZRY3waQHhCXXPrCYcmv1u7cuUr/b5duOh62/8Rb9DSw4KVd6GKVM
# DATA 1d4kr4JU/cGt0p5AkQhi46AwxjmqrjXy4zSU5ozOziFxVIND1VhUezIemmihIMRbLxV3QIdn9ZtSB0apCgoj0It0JaKUYlnoaUlF
# DATA Sb+Fz2oQ+aBYVS7j5HQnSCdVvYO6QzXg81g9HpPbCLoEPw+atxBN6yD1IjUOu/nx0zE7CiWrg8XTMWI1ObQUNiJVAyo6RLQF+QQA
# DATA Ywe9JDWb1ZSBcVEJ0AxkkTyiNJboxEKINtxqWqa+g7ebGmnR2RCIE4MWCYi/YOUhf26rVq+IllEh+K8uBIqMfPiC3aqni3FvvqCg
# DATA 7d5xd5a30nt/+OP33q9lqVcbmFjmg3wKfpDYqqoe6vBKQSsDhP5GX1vnpgr+WTUsxqBVOBS2k/innrvRfivlZD7Ry2HB//ADZ9m+
# DATA w+iW/w61GITwA7//R+d31fqhw5MZyFxdyNIFA3oPkoygUkM/MxVn+JyhLPlZ7t80C7eJt1X4oFsSd7mdpo+Rkl0k6HPNUCx1gRjl
# DATA QLLQF1c9gGPTI29IDwXOZiPW7zn3sPpz9e3G+npjzXtyq6HDMC8kkBnPCAjppJWgBwdrbahed1m8WG8zuLiiF2mUCJ3OQCyeIXqm
# DATA HxOC7nRbKXKdmibCi6PTjg4HQTQXk5TcTA89tTBK3JkmDIHby5Dk6MYZ/00P771EllQ3v1uXpBI0kTqKNtFH6EBW2/TbMN3lzzVw
# DATA sJ5WOH89k6zZn9Iq/QIZkdJHYczvKvzmMH89u/DvKqgEgM3RPCoyNC8sit64WFbDaWqoc7WgZh64tzzCcX/wImkFc0zb4XiIboxQ
# DATA 5D25KE0XxRGnE4vh1qORke4LPn0LjLbOmopNaYrg5sRPD5wafYREKt/iLsatCGbg+prn1JjFK1w3S14sNcBqE4cu9xb3eLIHHUlS
# DATA nwMiqJuJs13DcomPAlgP8ijUtZvBZgy/4EDXsRSzg37IM7db1A/1HAMYTb5wfRBhlfR+x4UJtB54wPVdRorGJkyl+c3dEuaKYXyh
# DATA 7ju28tgtwJAdp3TUrBOUCi8QPjiuWrCPFxQaYaQu0ziAwiJnFrkATMVh7GUcfhfyKBBe87NoQ4BrzDcic4vwIzgjoUUmrCiYl+j1
# DATA /spd6Y4BbEpdxYdzG1+kO5Sykekx+mDozDAys7d2JKGrmVM8ANSWNyTyn0GcV81P2Mvkfetk4qh2phnFX3j+JPpr4cMCq2crXGZy
# DATA FjleYJ4TZwyODrM48ouaogxZupAGsje9RN1+pCCodAMF/ZItrFfKYhGSh0N0EEVjiKWIwmZJiGaSRFuJlwLQ6hRblUcI2r1nOzQh
# DATA UKZ0JVpnLVZpWnr8kXsUSLDudjd9ZLwQPsviEGE36cRfku783uatcAvIJTap85BPkIYi7ynBRGukVsJexqfOpUwY738PjNpMNsCz
# DATA ZDzxtpenhyWzda65jvDE1hGpJ5PngLZhVOQE8SMegKOnrx2QkeV18B7SGoIpQea1XE2wYDbYA+grMN4sczRULr637atRZQ3nBT4G
# DATA JlXwBA3c0PsaLxZyw1ARRsGYh+om4vdO50JVN+y6Q3LM6JBiALYpzkwr4gqri9aTwRjzhmVsUMAfpJx1exzQHFoXLZJ5M15b5s6Z
# DATA ZaUCHy6xyanDXvTs4iO2tRmxFmzgu5s6e2Z/KFBA01DhGC4TB3Z7m8nFGBDbyUiYQ0ZvizuXOHyP88RgmvP93pROBYLmBx61hvrr
# DATA brUSN5q9motGDHLNWzx/hHb5bKh8llWCYvOWjuLwY2unqSyWL10z7ZgAfl7+0rhQFJG14e8uszgOwQqXxneG8zXNLoYhbdCO7X8t
# DATA LfAjLPDYSZcqZI7SS3j1LK0t3FLstsc7K+79E+5ZPeBWMAlVNqS/rrXAZY59omIec0WOfVfcwp6LYWQP02zfXL6VjQmKxqsR/XKf
# DATA LY6640KWqHlmXbDCCvx0RYev+Un7BNcJbgrcUNCkY6A01nK497BRcjaZDpHNAVhKA/SPiCBWw58aXLDRlwmnwL9DMZ6gVq5LuirH
# DATA HXRng1H3bNXxrl0F79oGAOqm5EPVcDElpfNswp0wvt7LXKPAh1R7whZ7ZjGQhg+qwX/WhlObARXiW9NGitKA+oEG1ClJAsNp4MoV
# DATA U38W+XDZ2vAKovsBvmas9bqDrh9T+BM1UVRCpGdtUARutmxacBXUaNkGfcTLcj6cXjQgEHUlTHLtkHQsXk/urH33rhyyEdyOUgOA
# DATA 83RsQG8eT3IGvslB2aIaSlaPyoFv3H45+BMByoc/YYqq3fXQPrRzI5D4WUnocO2DJkYP/5hxGLIA3sGGXKlVv0hCBqCqt6HHd+7c
# DATA 5pjjhA0PyfVZb7XXVVWo4Xq1rari1x3KDYZtRZufd2fDLq5GbWncs9om3FWel4vE7U8ZzzpKe3OmOpgSif0kKFlq6UjUSoXdx4yy
# DATA HbuX4BTp6zRvd/3Sv4k75AOi2VKGaQDalJ2v19HAqhOX+03aCYtsjjukMJ2i9F16nJwetlrecjgppmSz7iH0J8ExSg2jnnZ4viR3
# DATA xo44FYWRz3kDcA4UUzygSvAIhZJrSU8jDBacx066M+Cj4NFP9AO5PfIFs8easLN8LVV+rCa5RygOhwMDcJxe4npxpMQFaJJ4Y5nB
# DATA lfqjtqEO5h0PA/IFDM73taFyxAsROEy4ceGsck/gfSYyjcJnBddJV0QBBLLEF06KDNrHg9HUMfg7LkPW/qN7z+WLlB01eu9aGqO4
# DATA gE/H3wAwIBADKBzssuvl0HqqM2jdoMFFK7gE+J5TWxY7OLxUBdNc8R5Mna2wxtE2hTeYC55UJOStrPx7D09RCqmjSc/gODCu4VFv
# DATA PB+RA4R62WGXXd0+PEtD1zZT1OTeCZ13TRn24L2/u7mxrx12dx98urvMmResKHe1FcUNGvGcb237v2/PW9cN+rIuuDBlgJitZ076
# DATA a+I6NY5wBaV/Mj2H+epsfmaLn4GjXRyiAlAvwE7pTFtcx9eh8BUdqpK7nlb6adSSfYU412KwH47G0gdHhKHnTWxpCAFxhsh4V5S6
# DATA lopiPS6NcL4BH0q5S101TPgQTZmi+BSsVouZ31qUA9De6VprV/FW077SZW5qVzbrlQHfST2bUL4a6+JK8Mq/vl7GlfASGnm2qm5P
# DATA pGNmqIUPxYx7NrTli6EitqE3qgOR1KmXX97h1u+vcRZOWtF58n3d7iWsyTkIhjYJrQ5mCLBTqW/tLOrrgB/XbfqT6vZjf7P2fScL
# DATA meDA9/wo141Y9/kYf1q2eco3UMkeKZvI0r3wmpNYPJHFkxnpRRHr93dlwXy74ae5DW8KKXVlLLarkWfuCaqXiqJgx7WUMI578xFS
# DATA 5mGuwelWlUCHysXl6MdCOBOAiGl6lYMq9V7gPN4A3eYXg7O8JjlkjGMUBuFGhtlVzY9X1b0K0gi5jduAMvBhW6arq3sdimb/sdlB
# DATA ZieoRluJJPVhiP+CjCoyV1UDsbv1jb6Gvxqb2zub2/v1xPza33z0eP9z82Dzs629/bI0OcWkkg6AZ5ilBVTkniLKjW8NQdeZRAA6
# DATA TZRLQRmUEXAAdRS2ZOF1gxpCOnpiAPbk84MAyIoeXxK/9veAeKWahAtAALKB1xIHj6jUNEHFA6wNlLK9V1LYXgJBRCIzLbKfRRRr
# DATA pcynNrmpl/fUOHA/H04WeScSTxK9fUnYCdT2xkuZyUFNIwfaOLsFkSxk40UWLGEL4y8dQ7PzakUALVmMt4Aruq9bCdqqY73xjNbu
# DATA lGl/r9iH1vEL0hmJaAU8GNU+SrSbFn3jjBo0c4Fw6/mlGckx3pp6jc4CWTGisn66ojXEOZouYijU7ty8JqIqsAu09QQ6h3oSDRAD
# DATA et8O7DFYjYs2UYzlWOGYCUSWCQYMnlNkPNbqI5/JKEoLahb2T3vIUk4da2wNcI58vAhn4/vaF7+2OLyTU4WPyxCZe9xxnQ46Y3Rc
# DATA UhDIqudsVm4ac6f1T2kmEtDMPfNNt1fqtT0WTUesNDu4aXbhRRxtDaU759C788V2cOe0tyPKaP/ot+T5JGi78Jx5DhNZtGmvUDs4
# DATA s2GRguVyzgVS8/7iZMpm1cxfZNL5Gu3uVYSxsCT54ryOTEog3TJiIoKwEchw3rYX8lug/HH1IsbMgvC/DQz9jOHA8akrzStZWdwt
# DATA N+ULfBTZRf9KJCdNbxiGYJYbthDd27d/qOEfIDEtHmDpbWTZgkeIfdUdV/CpBLFz0tdhpror5bDD914+NAqycJK4oVxMg8Z9x+NX
# DATA 4jZiyGiFWMokrL9KBBEVa+Dvvspe8PQdMNW0LmItzA/UUmLA23AuGjEAe+2Sbq9yo6VFkFCuTslzMMxtt7b041VNVuM54mxVKOqX
# DATA 1aYIud8RyGYXLzwco40l+KCsgUBfWDRtTqCpzm9HZWNJ7jAdnY7saZkFDbVEKDxRqnG83BSFajqwc3BdaBZnZEt3WUD0MolE+iV3
# DATA oszcS/cuGbiNXwrx0pWjAsQnDjWyF7ZwSH5fvGMgUVCcWGevJyZTO4UPV2gMo9ycA8nn1A0gCtcQC5FTqtsHJ3SBvivV0y7T4C3X
# DATA 4r0RTV5Ej6a3d8O5nhTcSsJgkew1XRLduWP8PAwdPCoMpEBJC1tCNrZmKrRGiPiW0e3wz5hOsHzHepTXYjCVXoLjiNi+3RGyWxwN
# DATA X0B0lOrxKi2qgE16Phn2c7SN3UR7+Uxx/lyR29kkt/kcZnmjUHXxLagTdLOXVnZcuW8wH8La6hhsq1pcHQurh4EEFRWh6ktbJEPY
# DATA xa2QkZ1EwkPcofeAQEhAPjVwJLXYBmYGqLVhR7q4NVxBZLy9QppDhxo9y4SC82CQf4Nz5GryzGfmkdDrOT32MKOXHKw48byUbson
# DATA rTAjPp0rhewwKhafEQo9C0ZwORSMtb2lBLBZhSZrn90rpyiUlZVbocUsQUGJ0V6Mie1pFFxX8no8Uq4EmTJa3rr7OsUa08nU6q/q
# DATA iZUqC26TJHR53u5ZBO/zspfo6F5GMd3bwSJBRHDU3COFusjwXIUbuirPeXOnqNBwYmmKvw3eyGCXg20WzXVhdFS0I8WK36yCPaaA
# DATA rtHV8E0TtAobvJ7ElL1lmxfF5KL7p7ejZKaugLeZKirk4Oa027+X/M+wVb6h3M9L8z+vr926u/a2l/957dY7d/4t//O38T8/KbP+
# DATA nc8vl5+5B1qHPJqt+bibQyJm83N+Mrpk3uZ68ngxGzwGxJ+CNM6DnhId8mjq5jPzeKGEcHUQ72/sbzzc+bjzeGP/Ey1WWGW+NZ6n
# DATA 5mx0lJjRHU2ekbcnOPXpOnSy4VucaVgmHH60sb310ebevs1IDC7F+AqM3Q836OldeoTRlzpH8d07YT5jSAojakcD+db2x+Yb9d59
# DATA oT+8eyfSOVPqweZjnIZ3V/b2VY862xuP0OW2YZIwERFe+aOdJ7vbGw8jBVZFBkMujKJ/pCpyIN3dvL+59XjfFLA1HXZ7XyymXMnO
# DATA wwedvf0nH4JlMn3vWn+Cmww30PvvwX+TUXf8rHV9ML7+/nuQcgBRi/LBvHUdQUHVUwzHe5+jTd67ST/fm+oncEWwvsjv3Zy+/95N
# DATA rB5iSbYebG7vb320tblLgUq9ycl0CFwGwdw0khsCud155+LpD9TW+GTzs0jZI8wCcPcOldnf+d7mdmGp27eo1OZn+5vbe1s723to
# DATA Q2pArzC2qJfn+O8P6Z/8+TP8d/5izo9RVksbL7j86eBQHdXhkWLA6YXa/b1RV92T99Rk07XS3jCNwjjXwWydEDjSB41cChhZDhbJ
# DATA KjzTm/TBk8cPt+7DRvyjvZ3tzvc2P3eMI3FoSBcWkvsOM0EYtM2o3VBoVQgx8vBsHjjsMDRnFHDWC7SrgEDZERCULMjVJNYdy9gw
# DATA 8gcD8XR30FtgYAqtU8TnJpjHre3vbzzceoCzqO5xSFnxGz09SOI8/FQPtcNmi86cbC8AtsEoq+rX+ruo1EifPsUANXxR0rEn23sb
# DATA H212Nvb2NveRBKeZg+YuCb1M0AeSfhzUHS6ohLJ7TeO7aogRA/MOOCNv+9BoEGAfg2rcWP2BRms0f3YaeNC/+zYiNnZn8yiQG7yA
# DATA STin4KBGI72gmMTZXEDrNdLox143ah80Fav98XQ2/nF38eLH48Xox4peHKyrbv14NJ3jH5kq9LTRuJF9wL3CfKNboZh+xL1wwe8z
# DATA EzCZL46Ohi/U9j0dQIocvr1bIpRdYUUjKLmd/gTl3EvvO2dZee+9n9x6+3aFI/Bg59HG1nYsFZkhZlhjYwZ50ae4Pmq16LAP++Ou
# DATA +qnPfjfvDYfqN09UEWjlZU6o7p48oxIVknOf03A1VE4JwqjaEpI13V2/0G9wlyhWJy0TxUF+MNlQ1pJuneSlkWZZdtmJj9JoUGgG
# DATA SNyOH9wbSPGgNzncukxNDbXTjiezCvuaYDHstv7/e8oHmA51F+7OFdmEF2BQnZP4C8+Gh2oqc1QOgFL6xZ21tSUsGydo7/NHD7e2
# DATA v+f68sYzMpRnT1jSmFyUje37Srze2XUbrU1ycnmFSzaihJJ9orjJqOdiaa6JshwSVWbr090t9PkqGIKdt5aYN+Hpm6NLzuvPJnZm
# DATA e2e/oz7cvK/68fmlO4JuCFdPZlG5h6q+Jw83dvG6U5iPokPWGaIoGPyBbcfSxkjaY9WwweE2R5vjZW/II97Oglzb9izHNZCdk+4X
# DATA A5sFxCYtQZDAt992um3/LD5WSNFsqwFZw0ZxrKIpO+DYHLo9pHFDJwqnFG1FHZoUm/CAfnt+h7NCpyGcWGFdc4cdegepY25XG088
# DATA 562mrqo3naN+i1oMlMZ2IBH396LcI9xIJAGJOT6hSa2kH6V6ZDC9UTZqGd7nTkqpW1dpfJ/dFfIE8Abws7kUHxzhg0S52Fve7GhG
# DATA MwEHRjstxF6C1x9ubW8oEgQvYzbIjsgCg81lIh+Lkt0G3ZMI5rgJC6USFbOyaNhvQbzsIzfm0z5flm/Fp2uo33m49WhrP8ywwr0t
# DATA yrHSPZoPZktHF8vEgp77ts/D8aTuDUH+PoHwns6YYMlr2Kr5yvyij8xP802JcIXjv//JxvbHmw/C5C4FccsOiWl6m9gkjHfM8FoY
# DATA uGaEgaYbFOtahYUBMr6hy4/7Sjn9IOKsN294H4nd0iDfKIqxB+tND3pX52uxbcAFECs3dCcWC11KFaJUEFuKia6lMdda0XJFSaoo
# DATA rchlhClaYtu5S4dABzSHmQx5SrxB9leS8Uq0my2P3iqgz5czIC7dHqHdTx5hd77Fmwg7pXMW8M0oF+c1AS2b1snXYuq9afcMygC3
# DATA IpA5ofJ3Yp8DXX55yrAq93qibFzno629va3tj8PbvdNdhnpr6X77qkaLOfN0RjkfXPyf2eBoCKDhqW4WtH7wO2Bx2JAE+qBvjZ6F
# DATA C7hpICjxK75AkB9+CvxvCZfTmgBnTh6of2VeBlV81h1hempoA3HguVsmewQjSAGKDGHGd/M5+Z/W+Hs+l+ngeXeUZiVYxLaaBgBp
# DATA 1rGq+xN8TejEGF/nFWu4aaUUt30DQwf+xmPhUXSg+37bXo7e6awGHxLuMX32Bvoy64JrDFRsdF9S0R1XV++djefdF1EtteLDahov
# DATA r7CO9DGiGUPFWPc0Y4wN5whXPZtS8GKhi4wGUHGBapI0+5glCk/FYM7C1TWw0uS948FJV7uo56T8xd0EhQ70+7Yfsem+9Q5WpZnS
# DATA ItTkNGdzxQH3oV0wEigqELkd5T68Q92+Y6u8YpciBiNVP96tVTMuEFHYR2+y1ROe62EfI+nAoEehBCaKAREmIfga5z/gWmEbB1BZ
# DATA 21U4W+OfVLLqsljM/LIa0lh7Wl3rtQlGLC9jFD9tkBraQJ3r57DZT7ovhieLk6IkLzKji5fMhSecazJmO10h6DFrZjrX18A1qObN
# DATA 6u27a1k7y65AbGTMOuNX4uzRMpUhxzOogdkE8Pq23qcUYq83qrWgX6aH+IETUz/qI0ohbLcwU4wTJEUYTdEwKbKvuVCVeoTqYaOn
# DATA 5C9oCqIkx7pRHp8YPjdmN0r69MXaGiq4dT94l/BPn3hnS1CILj9BGo/y/Jz0+xcXTne0YI+jFDYvNGBnVWV6qrqjCM/9zU92Hj7Y
# DATA 3O0AoOzmZ/teT2jmIGyl5s2rqxROMa0I9UKbt2grwqTeWbsTfxWlHudp93CymBubPP66KRq4aAwxedQAXSJ4m1bSdO5u/g9P1OXy
# DATA gZJUP97cs+KjgzmU8+70oCjAiw0gw9EcivKyCa51Eh3ZJ/o+MvbMrrhttZKTrAm2TrhJN9JKowFxW63bw4dbYEQMDfmGgraJIBQa
# DATA ijxZX+dgPVckrGmomiZq5L9Xwh+yC8mFvNsECXrqPLetOgy9CokZof0y8IWACWvqI2CldXFE6ui2onE8qZp68ieLyZy9gDNDGoJD
# DATA YwP8BwJPsoQuMdyzJLGaSmUmZRXsFWNNXU42XDd8NgjquSL+vDgpq7D8+yvIcbub20AXpBgX2zu0fOjHZeZdzYVaornWX9NjkP/Y
# DATA Ps3LLGUqb5sYLA6uSRMOV6aJmK++t73z6TZRVi1ZuZ0X+y0/0NW3zdYzptOzcU8qwoSuqxXRdVXTUXxr6u9Ac4GKJBhSTOEQ1W+X
# DATA KW1kxDCJ7IHS5hLa7E935WCdMJrNz+4//MbV3Kz6gfCbAmU3K39p2Hgh8V8djRb5sQuVVbZdXAuEp1v2VVFm7QIdNC8H0YK+4/bB
# DATA u70mogrY72MwzhU36qCrRYtTbABF6wCsEmd8zAdqR3XVkuetWloHAt9MM51vKwtusNwP9cHJsMdTKztTsAvg9E1m3dlZQtZP6Rwq
# DATA 3B9x2lcBehg8TBvwnzuKkRwPXrChhdbF1Fb3ZySiCi7R4lU/yktUjrx2ml2J/oVpv+PR+bGvmUwIipHPeh2HDqhDmc87BaTBUraG
# DATA fBXQACa+1GaBsZWxB0w5sxP4RdSQ4Ez4mzNtGqDIUpOm6BjPXlwFqk4a3CNNNmmOV6VRUIhakNEeHhdntDd2kNmgp+6QIsfAfDJH
# DATA /RwFmAIgLacw5IbUrVCkJ+T3TfdGNYPg9ymSXC6A0UuZt+F1WTcwymFJjr2mAhlzVpDqLzwwhfyPvvtGOaB6OxsOmOnkaKyfCd6G
# DATA Gd/FLz+XEY8sHDrX24z6BMJLFJgLS0mFG20MzHAacUEHRRYu8ftJ6GHeLPQ4iwt3+7uboWnUP1OQSwCHndykkeACxYdA9ioqhRYr
# DATA 9eVocqrDgvMYFIdMiDAfPh9oNqB/d+aTGuOpQlyX2nu1rGgCy92PcDFfxyuryAIUx1qxA8MVNUlbUhtWXDejzoq/10dZf88SF+4C
# DATA MFfHvyxGeqlgvyowLgrAZS8AYpXoV7PU5fGKm9BSx7daTlcKS/eHzwY5UGqOimnkx91bb9+tFdf/TThWRFF2XsPZIva/SzhgFKzt
# DATA G3TKuOYuD/pA6AfD8QSPoOMTIb9QP7PmUo/ZKi4OxefQJgZ2e176GTFc8/HyPh4yTIB0LjlR913AhrxbtzVlyx2EeX2wxmaljOOv
# DATA M0H26DQWU/Bhq2HDyz+yM7tKOuMK35HCy0zQ+je8+NVceQo6+q178rzJ0QfsB5EFLecJh8N7QF2t6K+aDOSNqgkKxaZLOD2whOyR
# DATA bHOJ0+o2Fo+yTPbP6GsQ6cZV2Bgvdomh6vi2x0BLPHHdMV1K370wBjFzFU0I96p6xX0jvQF3N/bO9Lt2RavoF8MxaWVZq4WKWVRr
# DATA WZsdvFZ3m9B2dzU7qn2Mjbc5PbyDFYFABX5zkSEe2I5XsRb6nwRBP0bbiAV5Ito4a+6jiGGICrBy1859MARjK3M+iNjMCtvA1fDG
# DATA +8nmZ+FAsVylwBCKGNi3qk+rxWb5aDhOnA6HRraYgS1ir8fqSjuPJS5l1JQ9r+C0CAxnAG6809HkDHDVYhpI+1bdZUz0rCMBY4al
# DATA GQbDRjbw6vN1nQDNVSRJXShVEfg4bSL58SJLwmgVzzV4AAkmsT7csvT3Za2LMNQ0CHh5PJghXiT7khSAjMfZzodP9j4PfUacW72U
# DATA bSUaUplQHdHRxWZIaiPG80jmVo5FP8mf92bz4C09xjBpJbO4rt/06qHaGR8+hHQ461U0dAG8lnO1qJJERs2L+L39YbBY5Ujwl1mk
# DATA q2eq6ai+IHR7bTQ4gijI4bPjucto87O8AZRY0ZoTJ9WVYrCLF2nIYfHoEbjW8JC1wARz0Lj/4OFDzvOxyAcdhDsQYD5HizGjgJgt
# DATA xVUQxKXaIN35LQexR3XSfFWUytN2SBdtdGfPsEegjeO+9TqIWml+gfNHZyoeLHm9UO/bbiuA3gKR9y2nklA/CnOP90P4o6N1vfot
# DATA rQm8xr86ESWqbrHmVICCMav04QVlAK071bil8I0udguT5K0VpnBnTPa+GJ9aNVpUa+jDAhDaazIW7H2+Z9IVIE0zv3Yeb+/s7z15
# DATA /PiiZA3pYPDhqfXQ3RU0f4qPmifWhILpJ8hBEhQs+VwdDpgpR3ut39udqJmLKe+phcWbmGY47puxCeqVjf2tnW3SteyJzNyVD1nk
# DATA jCw9XIWnZ+kJio5mY3/n0db9jjYmK37bebK98f2NrYfgTi59gr6V41b1yAXHjpadFDP4Z3D05IaBYuJ3p8BwZI6iV6U8ZuwUzOcs
# DATA rNQtLfcaf7LuQ7rakNay4xiu6tJjZICeChk02rJQqIwds5WQxV5tP5F5i2dOGgW808j2pGvaLbrhr1NHm8u9TwzJICwVxOoT4qVr
# DATA +DQuLEQoBOhCFEaRTA22Mt3Lm0lKreUp/G2EUrjOOfRGt9cSlaAvJT0Hsd+vPGfDgi5tvUf4fcUQ7g837n/vyWMEay0LSafsTYGw
# DATA HlcBTAA4Eix1ityB5xk6X4lvA0t0VDUw657qa3bBHcG5HVicHs9tpOzmH+ZiELmybVYXk6DBOj/1BkrScjZQd9Y7BrtAs0j/wAVU
# DATA XyXST4lG4g3oFGwHjQqhzihy37YugVGMApUCX+ptR7GGcMcV4ZSUQ2S411o+xI7T1YG8qIfqCD0hOGXtINdyLaod4NLL1QNcMMuq
# DATA awjoxKZSkrE7y54C55JMYQz+NpSFCw5HtHQWSV1iNqxHCyBqQJ5uJHfd05B8othilTw8McukLiZfrlI1bELwB0+FZ2MbYpoLCq+c
# DATA gVvNwDnsgovUk/nki4ESISejfj0ZD04ZWrHOLEoid+h1iJG2FZtkoaDrFNgtmnbEPMEiLIpyf/Ac5lR8476sdCulOUZ92Od7+5uP
# DATA hAyot4fThNosNYFeBi5AOEXCrcGLpudqMNp/bc2N7ClaSaHGiW9pE7ASLenSYKO1NkS0maxrOtospWf1QPiSxKwZoWSaEjdxy4Sf
# DATA 095vJq9zlC4y33dI8ye9z8hZxuGh6enpKYWwwSZUZCu+U6GAenG5OGZmiN784r5Qf/MRYnmJ0/mA2CB3O6TKGPV52pQ8NThVf8OB
# DATA c6YQyuy9gRn0atWLwmc7pcMND/CPCxmDZXYT8mbtxushH95Ibi2bQfOFtLZrfz1n5SQMITl3RoGdSCY6Go6H+XERPXP0oHyDEB6z
# DATA g0PY/L70hTtHZnl6FhRxnAOxRIwyiBxhVShK0HRU++hSVOTbtPt5NJmTsIFe6Y6gmkTVEAkp5uSXVK6up8bXP1brQAvSGp6KNzhD
# DATA JY0b1R5XUadZzyKRz3QjchmNjF7kRa7b/Rck6MzzaEqdZVuJqvmhOiFj9JUr3LNSJcnFQ/OffnFlCyBXUC84jq8vdhM5c+kYUy0m
# DATA WHVBn4wkbsnJm5PJK5jtsLOekIo4nKEVi4pmcdldDLatsfHlLohJ7uElOiZNVxTo48h+voQPq9CuJ+YHLUJE5I/OFixeBYEeixVe
# DATA ImiRK98iuLhpNRp35QHeWSop0VNTPW5d52VuHPu7G9t7G/f3bbSShiiPGcTtpQal0sLbk3t14IpI9VmFb7gbc+UywmjkU8F2rIho
# DATA OctSrjd4MVWiLEZIin0Q5G93Fp0B2eniCedGV/Ka69Kpoh5ZdhHpLWaow2q9lgzFdqLnmjtBmw7fq/Nvu/yZNkxCpioob/xJMLtC
# DATA fDqDa6juvrlP2vNu0/KMcLPYecc3ODMt3YGlan+aV1fUpfSfguislAkiZbokuTscMeASKgKuq2/m3kg2RsFaSJyEHng2fIbBYO7R
# DATA cj9dcY3i4biolqx801/ytm/P2LOBI8fp5YVZp0RcPBFRO4i5EfFI5W0o3scr9NOKjW4r9cQ/AL4oHT8mcN/wRskfeLu6eOx2W0au
# DATA 19hV22hExkX5NiKMip76qHuF4mhgqqf2TZ3uxr1EJwUFqofnoYQW1aNHBseM8y6325KJF0tUouG5zFAiA5AkEDtYjauwbeb+zvc3
# DATA dz+HkPKPHm7d30+zMrplhrv8eIXDClcyXByydRaQLHPaTZ8w1xJ/vJRalg742+SNXOCaYThuEudiLlYJfTbCm5anEtRRYFaWKD2i
# DATA rI2wpVn9mRUKP9JYh/Prt6R7wNc1aSH0l4Ivfed8B2GlkWafsb1r9TtJ+mwwHsxwS6oP9Tnx9D7GU7FpBDbju7hEGLnQt2R1SZ4P
# DATA uyOKttan1XHD4YfFcWjGJSMe9XWZOGejc7hMqLPu4BuK9XLUNDrG4vLhXWT+MAyCIQPA5SoWuHU0nGGQyRhSJnGJWH4wsPNj0eIs
# DATA x96i+F9adEUJsAHXxrDpcu/rwEHGC92i5qqGbsXCR14TBjsEMH6fbIJOZMk1crfVuUuyigMNtHnOgoP0JOY3CIxi/ZYhiyVVxULC
# DATA qvXIMTQXdcwZOyr19K9AGWd6Ww+B9rLXHUEsXLhKHECZjyGAsg1mz2O+vC6cn9YZ+EzVtS2uFEwGKymzsEIRosvMAN4scrDbmM6B
# DATA jo1kVDAgcPy8COwjxhGxhrw5duAzHH5mOJdkGZyxlfE5xA3Kx+popTNFNCcnGB+CMecaHEBc1KQJshTVA6LHQeHIVRnaBAnwIq7w
# DATA uhNWLWYekRcAdc3cuKMBAQZ1pLI+CuCANvcMSJ1dM8dhxzG42bNhVTkRF3O+jNnSVVXXNvw70F6rWYkprp0QdJpuG+fCtcFvXzIw
# DATA hcqkCkmYoucTS8mrfKvYMyqwDRHeIvRYiHLOTWRF2Kv9VkkWKXL/1wFQzwes/qlirDKd0t/5lxUxyVHqXYFkEMJGQDHM3SsaziXJ
# DATA hemdGzDj0gRRSDxvSzIhivCz9oUf6yE31JU3ULVNdCm1Y4QPxK4ZkVHEVajFYnP1zpO2LrJ/ScqiKYK3oBw+dxooCn07aLsubfVq
# DATA X5lIvxLhoe5/bt444X+FHSjdKrF7PjxjFCdnMq4y1SWgUYTcPRn2yI142FcfDo+GgxmacsRPRpPS3a8t3yQWuxMkU3giqmu1Qj6e
# DATA WUVmPhhpvX6tIr/36A3xf07F2KAh1nikBG9mWGZLsEz8Sr9xbu66R1ForUvDa0nwSQdjS7cjMLZsbP8XA5AgfFyfwP4f4bClXgC+
# DATA DOu7CbGSKEwJ4n52WVTKeXem7jwYAA79vpkEeBnMyqiggdQv7ICEN8JPTE98z1cLwXXnjjsAhvCwuHXnPPobEgWIAQsV4aW04s8G
# DATA jdmz0eSwlt5Is+yiDsh/rVH35LDfxWJNPwNcXedyoSHEdLU+hsp4wIqx0J2nxF3KiXBtmm1sY12bWraNB0ZzzGNTwwp6ZLAI6NNR
# DATA xy3fGBdFrbPDlvTNcEip4/ZjZqjA96eK8i7q++MYKowe51rER6Rq8LnUhl/W0bHjWDDFoyALpJSvmC72UyFHRrkPksCUb0JRcSzi
# DATA eVcknhVtPkf6iozJyl16pqTYpbEUMY13eFmjgnWjWuzY1grvZ1Fo9vDrYj+ESPHKN6uPN7c3dzeEQfkbvVxd9f5h7fyiR1Qq8yIr
# DATA uKiIG5GNaojpih4UujIM07lUfEVa9eoDvkeFN83MuVSWlYt7SJVB+hhPgs7jze0HLrqutXcUSMmXUe2Epo3IhsXxVfSa4JoqjdPu
# DATA 7wgpZIM1CULFNvmYqyLNi+c54ozXFNYmQ+Db+hn401KLemCvZQ1netTveOsS9eXnizM1vtxPx0YsySb8RXJfy9XSY/avD16PnfaW
# DATA yps2XqsqC+NNYy2Rda8PxnvfOfTlfI2+f021gasy8KbRuXp4k1bguIx1OlzODlkqFRB6OmBtqCFUIuxzN/+okhdn6Cr1DP9ubMye
# DATA LWCyH+ObmoCVbqVbxMCTw8W4r9h4oshfd5QAkdXsIkfCOFnME5w30HxBBgboc94wiZChZkA073S5sVq6uiqR2UBz2XpsFAlFX5C0
# DATA WVpGILGoSeiqmTFq1tLvaPZWZ+T2Wa0/LAEBe+nRhJEwMVcbp7w1mKMrfMbbpnIHNXleFZtI82GEYOPv8B/4MscNk0XTi8PrBnQ8
# DATA OP90gEOlADpb4Gfc8cBtB1862TetQ4B6E2MvfhkthurfrCQvtczxsCme1s6rGsufLFRn8kTsTiSK0amsm71vtgL0wtunwTw5Iqc7
# DATA AXVntuqFk8BvosrU0M6/fJ7tnFWbL39y+PuuncJ+shiruxnMJGwZqHqRK6paMCeOzSQ6J9p4gj+s8UJugbJZmc6G6kgIaGZqugo2
# DATA cxawjrVlhq4IckjQgfMUSzBTwb/h0h/2R8nFcM9tARJBPlfX+VnQoXVF8s1xNeltQBlnU7qIBAHmpLZX4nZWpwpIGwAXV8Qn6nRQ
# DATA 1dXpwGp0OuynAF1T8u28hjxHTdgf/P7+B9wJ95HWUjamZ2+6jTX1v7t37uC/6n/Ov7fW12/fuf2OfkbP19ffeeftP0jWvo0JWABK
# DATA hWr+D/77/J+fMe78Oqm5rjfX69dRZLnePDi/Puxfb15HAXGu6Iw6ctfr1zG3hnr88m9f/eTVX7z85as/e/mLl7969WevfvrqJy+/
# DATA TF7+Mnn5O/XXb1/9qXqmnrz8Gv56+dXL36qPheAEVfyf6vW/vPxHVfgnBV/VE/XvX6gWfvPqr1WRl7+GV6pRVVRV+StoTf3fr9TT
# DATA X7/6merGT9W/f6M+pBpV8d+++iv18ucvf9lQzaMq7Hrz/LrO/KI68d61/gQBJzBVx/tPn47fgz+SkZLUWk+fXh+M1X/ef+940O2/
# DATA /97JYN7FvEr5YA4vUQuH7/ENHH54/Hw4OAUAJvWn1sTB49Nhf37c6ivptDdYxR91bXNYzZXQOGit27qO5/PpKvCJ5/DpfapldQ+y
# DATA rQ3nZ6uPJ6Nh78xrgIW51XzWS56m+WB09DS9l9CU+w/nZ6OB92x48sx5gk55zXv/H3vvuuTIcZ2Lvko5ZIndIoABCvfumeEe3iRu
# DATA kxTNocRwiPxRAAqN0gAosAroHmg8EZRkW2eHHEc7fCKO4jjibMf+cf5TsrjNTUlUhP0C3a/gJznrWyszK6twaXRPd88tJZINFKqy
# DATA 8rIy15crM7/Pi3s/oeZXP03J+eHmXpCGZcqLdQn0L2WBa9nV1dqxjKCQ/3vecZQuGD3Pw14cP/BYZIfQ8tEIc5sROaRRPB6k7FLn
# DATA I0LYAblXL50AgMukBDrZHuLqdJ3c28QLgxQLIfMYzrXi3Z8vBkt+Nk4G0RQET4qzloAhoPkE1JOcazb1ux8gZg6YNMQ+Fe9vvb9e
# DATA ROHcO47HBCFv35KbbvPOoCQcoxhRX0pG2R3i+60gJXtJb+F6JT0+wm+MTXHvhJK/RRdffTgZ81vtlLiV0lEYztelhyao9NP0go/x
# DATA iqJ+TJoCZP0rt/wEd2CCECZ3b9+SG+kD9wR0E4gUsolwMAmP20MFp06dZUxJcp4eRDM7N9+CG8RN9+kHtI6yg9u3AulteKv1fA8T
# DATA lFxxskVEJJNvFUpjGhwT1omC8jjoSbW8B/xFl6OjQBkf3rAhvR8chwn6Madl3ZWS/URhau67PwvQgT11vXg7TNDc+yHs8SROHnDb
# DATA 8K23KD+qUlFggZgDPKrr57YSlMqqYoZVJTwhI1Pt7kejgJpwBmxtjs6RidNnwnzTCiVfu3t7RreFHp6l7rH0RsExfYiPESWGXuGI
# DATA OwAEKPlntAbDVVhqXPHoWZp+88Y7QvTU2+boYst4gabDwzrgpbsuvXV29/YgOs7yLUNDWrSM3mI+L3SYfFO8TmBVv6YX0vwZzL6q
# DATA ogupYCEyng6oV+fS26XRblFeYedS22uqXV2QSvfv/iDxZhFlbDGjSqKhZbigSonjMarbR3W/EYz7C174HI5jnkWEgewk93i09wZJ
# DATA cIIRBzsIUcPUXsY4vEEcSlMOwjl4EWkmQhh4gb5FGccKM1PkMGVSPyaoHyGYLrV+Efsz5b0Fg7t7e0hTAljiLN+jyLrsqkD0WGYb
# DATA SDdTvKL06Ma7uu1zWcnk0/DMPR7ZvxNMZofA/cdBf4kMef/+b96F8i+tpnN9C4MS+pPy5eT0s9c6b++8/XneXszyEk7+in385Vz8
# DATA +R7+OXLwV+zfd3LvF/PuN+LcxSLt4huH/uz0IB7wz/edNNLHaag96D3tNiUsSG9k7679p11k4JogK2Y8VEctqexkVhyeUU2kqqAf
# DATA Jex8ORBYqAiuHoY02gWnHJYbh0HCogETctpkWeMSO2AqRDQJB15vEY3nKAHGx1SKTDn9YYpHGG3p/OkS4A2ZR+9rPJAWAYHAgXg6
# DATA Xla8d+Yaw/WhTg6Pj4ojt8UR62x5XEOBYAAPw2FKziIapcywAH09TZkxybsfhg+8z8hWsC1ML1KMwvGMY17IpBcMh2glAJJgGM6X
# DATA poR/Ey+SzEerohHSSb1kMTVQs4dtVWFS8d5SkkaoUpRjMQNaAc7UVggbTxnD0A0Qa4gBkmh4SHFPMF7Ooz6jGypbmMyxV+CIihBg
# DATA H4feRIe0+qOw/4BDp7xExOHTXGb+8/P/J1VlRbSY9xel/XhG6TCetNqs4r2B9vd4fZ+5NahgS5RcpYUnkNVjvCKcUEsNdaIcuaW+
# DATA HkQ0Fo3DEuNA6KUAKEvdTrOcU5+Yc2PTM3SHqRGPjyAow5rdfTM+mQrMQ0XKHrY+WQz2xhWyJnYqt6QA4ZRV6uUY4fqhGPooTqVp
# DATA sXsxYYj/IAxnWacO+n1g/3GMztDv8/UjJBSBixEUT1yZ5D2QTlrx3o/5vgW3Gt0eJtxkqEvTo5DoDBkehXqQIPN5D6NNNJciUNJ2
# DATA d6EaW5Bxs5mr3qp7ZfiQwCKKeEKJmaoY8uQl15DvUI7NBqgUNCLY9zeQAcbDQRZqoSTSJ1gHAbJY8V7H4CN7GNAkCfxiSGOLMld6
# DATA D06K8W9iUgrtX3qas5uz2WmGsyNMvjGwfxmsfwVQPw+aCO9/91Evfkjw5acQyumxlZbpymM89IgQTzwel3shzYWjODlIJ5T06DHS
# DATA fTQJErKGg+ohVkqOEoR+Do6DZK9cngWzMNk/7MdjekQuES7bP8T4dVBrzx7eqlVaTU9+QVr7h9jPTkP+SfkkCWYHPbLAB2Uq2+Bx
# DATA 8EiSiabUQaL5IVQEygtsUiWsF5bj4ZAKdFDx/XDyODgYIZ1HfM8AqiPcScpk/P0HU+q7B/7s4WMxklI0nS3mJdkHVsIT8DWPOIvq
# DATA XfrOivx9NIhScsNL+plfPRyHDw/JWxxNy7x18KAfQtz68CfUO6Phsqz6l75M81MCLfCrB43G7OHhTMDBAdUEjZlerVLD30NpgYPa
# DATA 7KGX0pRm4Fn1t1LRGDym83xNU3n1ZdWaSTCIFqn6Wb6UKAfSHuUTyVOrWT2kqVRK6cxiVuk+LFTjASYwqk4qpovp2smuPLKyScPU
# DATA NJWdVyvmoJL6MSNU7BpPw8EdLF5/+miloFx8OwExMZXEAbUMvMrgUTwL+jQbPKg0m7o0ag5IxjEkgJCWCQ9G8EDq0fxFNorCNTGR
# DATA wkVtMMV7FxPqFsv81UfUtWExB/VCo/JdZPvys7ZlaprHkg8ar/d+zFMkduPUKz/dty6iKeNP91dsmGfSB7Vq9ds5o2uR0W2wLrx+
# DATA f/d+nJkuLLfStgxXG1tdF6KQ/5J1UfKvsutT1zxUWeXPYsTl1UGEul05HSX05aD6OJccYfVPH+nMVR+bCrFqodapUtpkbNFPwwNG
# DATA TuSmHvP8yPTvoyQaHB7RMFSpc8ly3aRalbsrXCTzzKbBgJNpI5Vi/7dTbVCqQ+g7UPs/2tpGunS1it/UqUoFUr7CI/Lij+yE29Wq
# DATA eaTqVRr0yONRrTTyS6N6aaaG8PI8ntHjo5qMfvI6zK8AkyWhEvSh4e8msz2/0sCrS61K8/ik1Kzgyz6N6NWGyqmqk/3DMSEhMgmE
# DATA XZEB+ZWGBNbwKJUr1XqTHj2cBA9VGWqt/uhQZaoXU/+cUEHrnGl/t8zVZDgt1SlrPlc8slbrnJM1yovfRHXm381vrsub6SWeqnVK
# DATA sV5MMP8k94zHqGBdtFa7P3ocTY5K6fGRsRrWXDu0+qsykGAxjx/LnLjE+xXEo6uuAmG6ml8lQy5hwrSHJ72y18KYbjIiTspO6Vxb
# DATA LTouDpeT75+fhOGULblWaRZMuVZtmmHFVNs6y31c4eiF1GVb6rIhdemv1qWuNb9KBrHWD9FcIl8gHhcYPeA/0vF85Vr572MOh5xb
# DATA C8V+uuntXiCeS0X17wACf1qEHgcGqRwWuuXjCqJBj0DTwDcOo4fh4PCnZY7BULkP0SnLNbTyIbQ9qKZR0RuGaDMsoJycsrigR0gF
# DATA Tz6uEKSJ9eBYFnXCFtouP+rRf8zeN4y9i8k0PagNE4/+3TS+cQfl9L0KIQd6DZeVh1gNa7ImbTSpI8jdw+hokYQGSGZX+wFHQ610
# DATA Kh0/yfonSlXp8GvVVOJ8W+gUnq9JH60owF+ommY1M2u+e71Nq4d5QMpnYefOZFcqDd8rw1/TziW/yKPBMH8XVR1a7tEObZmEM5oV
# DATA 7tVLZOfUKHvVErUsDRtZjh5X+kEyeGR5FsvrtNjVF60wXSRDHBY/B19sh6PyXm92gNl/uT+KxoPVYvItFYTPS5XJgialj2yAwFco
# DATA IfxuG09X6vAE2/ttNNBd26fWw+cmDbIN+rdO/7YArQrtxPaZawCO2eW7ywagbhwMEimMhlLmg+l8JHWy50/3PV2WTS3hr6K2xxUT
# DATA Ny3aOg0DVCwMEuYWT6EBqUDj+OFa4fXxASkiVmk5uXYHfZuverbza1dxncoTzXexUapMNeLo4SXXS1g+53EFsQWD9vzrtEu8iRdz
# DATA ViGi9i0VgW8X6IH+2h7Iacmmwke5wUrgnj3Oe8rmttiAKhn7j8a6GaXVF+oyHJ2M+FgmRqsDmpTxKKpzdEBFmS9NGdkTVmT7ew5j
# DATA V5oaNavu58uwomORa5B2wy5d9RB3lXkBR70li2OOo0c7wI3CHIVGDpo3Rf3wkV0lxfmY7o66e4jfrUij0PTyyAJRJuvVHdyEPOsF
# DATA mG7QfHAHI8nZhme++fgGTLfaIWyfkh+vvepuAC2fS29mOWb1U0rOfXr0qBA3oA4SHBWjIwJtt9imaSBfJpFJ3mY6rdVJ5Yau2QsK
# DATA 2Fb3pBXfWsAFxSFcAIFK0pNJIR45qFnzrFqDR0rpCllFF4M3gyAdhfkK/vEoGgzC6ae5DvQXIkQYTOePqbs9MnGwhwzd7bkR5gfZ
# DATA +xrndH27KjubOnYh7BZMlycIQz/G2oi08jCYROPlwRsEsWLyy6VPXnk36uk99O/F0/iTV0oT+sPp5vs81eWA/HA0Tq1q8ne3RxVL
# DATA eVSIShWDVgW8rt/p5Wa33IXVJOq87nqY946cY19NfLIU67a7Xwc6dwCARZPvZLm0ep9lA034V3VDLqzBM5Xd4pM0YmfR6sJMdIM5
# DATA VGbReFxO4pPzUbbC1PNwZlpdD6ON7CcM4qb/N9QAPUcIj9Mr9oLH/JNuOBoix8EsJVSiPtgTaNsC2THPR6X5QKZlXBcHyE3Oj+5k
# DATA jPNtWOtxhXIQPuKRXAbwg9qtco19oxUjskCDYIZ4MZ8t5nyyoVhZMqfi3f5lLNusQbM45hbM4+SRdrvrsKxYtB7ojEE//i+TcBAF
# DATA exZEa9Gwtv9oY9DBjjTUWxh7VVQh31sUJln1TmwschoD012pJttmeH66cf5Z6JR1zFztqszPJ03QpcljNc+NLgTGNFjdnB/75eun
# DATA kHUsNuRniDtWywpg2Dwt94c6xti0UIp+8K49l7LN0y/AZw1jV+2iUWe74DosaZS7MT8clpHQC3v1btY4uQmFL2E6NdXMu4fdS79z
# DATA cXkQWTP/4YGcTMmUe8ZLmmk5CQeLfjgoT2JuFvlKvWPdmhgn/t3Sdw9k0wd9CIboN8E0mmQho8zPH/KiSLTmF50NOeWj+6J0w5Je
# DATA jCoGPAQfc2sq+GGFfGWlzhoVGAWouWGP5qcPzGyjeNPjx7kVQ71rCzsE6Y/3cDKe8ton9uUd3Lp1cnJSOalX4uToll+tVm+pDV7Y
# DATA QPR6/BA3Vr2q12rQP7zsC4v3ZAMgfeeLngxk2feEn6v5+DwkF8R7purV+qDRxcbHu7eZ9oR3C71Xa3m17qjuH3e+7zeOa9UR/bfz
# DATA /Vrrp7mHh/6wPqzLw8hiflU0JQ8ZPnkhOzSRp8k8lyAeq/1tfGO2GYsMt7fEL7xvLttdpzY/mav2ovNBtqPH7AEIB7wWvjQb8Kwq
# DATA 6Va9RqPp1bsNz29Wx/Wq79U69XK92vZqjXq+YgatQS+srtZqu+7VO/Uf1dqtse/Xyt2m59fo8WrnmP6+i6SbVT+fVDgc1riOebrw
# DATA gMv/rUazWW2G2cWyafr6ykuRaqd23PBrk2rZrzXwynK3y5lRGfFqYhWXfIPvVz2/UTuu+fVxrVbzmp0f+d3OT99r1LtevUbm43fG
# DATA tWq73Gj/yG918sXr9LthEKwk2W5SrXRHNb86Kbeq9M8xPjbocr3RGdVqdLnZpH+O6WMh571Wr9oYrst5Y6Olqu2LZKgHOKH4SEWC
# DATA D5SFH/L8/kB1lkM9tT34VqvZ6tVxwUSf6BH+36EBNKtX/INvhbWwGbYPVYzt4FvNbqvdbh4Kwjj4Vm/Y7/TxBIed6edBq+4PDmV5
# DATA /+CTV+6HR3Ho/fAdmi58FIwIe5bu8faxlIbCchomEZ7VQ9pOt2N4qmC3JUGmbEg/EDTp+fmgc0eAgLndeCM1v/leSH06CkqSdGFp
# DATA 7rAYCAM4K7UrjeOTUlsCYZyw2im3y/R+a3yLZqr5FIuBchvmqYZZfUDH0PN+InfXLIcqBXLyDfA//Qg7iR5dYHkgWwuQCGABFknQ
# DATA qnoxcOMhRFvciJGPClQ3gtlcaUsrRTsP3KnI3oqNMWy4TqTyeLWv/wRd/ZNXsHuPBomoP+ed5FPeAOn9JYjLvDt3zRbIymeLMFne
# DATA 530BcbKX7lv3mpvvJUmwrAyTeLK3/rl74zE9aj2r9vL9VbgEyaN+Bj28gu2AlFueW3qvep+8cmBncBJOcMpbBM7eC2Z7nKhRJWfi
# DATA 5AfhsuQNg/EYxr3vPQJxAP1XEhBCft5Tdl8yAe3rd6iq96xMvQqus/1Do1/MOi700sV47L3m7UkuKqMgxcv26ZK6QknJlQMrAwce
# DATA jn4KpwHT+h96j3HkuT+iXKk3XCRFPP7YLjUfzpdiK1HaR/rxVB7XPxyqusiVP91Q/pLkG1YyPYqGSy2QZaoFW2zWlGWIQ+KrmQyW
# DATA e5g875umCEGF+5d7n7zyLYn8fvIKJQ3SonAMMdgK7lanM+hGfDssJDmKTzamKWD0wmlOF5O9aLCfleb9xaQXJnuc5iegF6RfK7o2
# DATA c48O1CbSPaGFQ+LCi0Fv+uQVfL1F3TmaHupjLnLG5ZUs94sE2f/hh+9WZMflD/h4CH0HC5z3Orj4fox0Pi15j5DwYzSGPBrYHUme
# DATA fmscMu/GJ68EXA1BBbv/wH2TjPFN5xe9iXKMS/1x1H9AfQpbTz+KJmG8mO/t7aOPI1NJeEygIssUpQOFecKvqiokK1jf0K2A2QRe
# DATA btdTPMWG5r3hFAVH2+ABJtSbgDDkrWPK9LuKs4XSSBe9SUQNWfLCY262u/QYf6yAfYb+vikbs/ZUU3NCNB2nqdCPoBMSzZd7+5T+
# DATA FDc8Vln9S2Tvx3LgIjgOP6VMVujBt4L+aE9t/uQXjQk0p4GQ2vHoQhnCV+Tnx5+qN/6FjIBRyn/3+AZ6o37ux5/qVqL6x+54MIDu
# DATA S/pyfcmcmXx/hbzKeDEIU5WNbECkX+l9ZpPc/J4m0UcLW1vfkLX73Gn3luAFNc/kjR/vfI0M874UhwYY+YzzRo8PdVb3ssfXtA3b
# DATA C96ni3MVVaU/71AdVAC5i0A1TW33jpELqBTf8dbefuD9uFLhz4PSujtMQxECTlFMzgcPr1ZhJNO5KsLolj1jqtXsQ1/MBnozeW4D
# DATA v6r319W29/V73A/lGUmLt7Snajs7zoQSoDgOK9zDH8u/efM2C155G48fZgbOt6S62egnUynm4c1NKA9TG5pU0IhIZAUDfPLKup18
# DATA drb4d8kYf5QMcDNI8pk9yO96JJZv60yUT97YNqogSMbGa+GXbdk+UHn5BFSgE8IeYm0mC5ssZ0N96gwo69FfCd9Nj2gyCOjjMYz3
# DATA zHvpYsHKdG/ZYFeH5kDFesuC2WR2o2xH1w/gqvHQ/E2N5HIDeX2aWzEY41v09+JwL13zHeFENdXPlcxMyJzya1KL3t/+LeUaBkHj
# DATA 12SP/sTvxidh8gZV3p6pYuoIKZO46VfmniaUhIKzXePEBN1XPfSsDoFKzRsdXbBNg8kbQQJE1+1BM5+bzBK5LPved77j7ems3bmj
# DATA c4JMcULGBEy93bmjigL7xS2yrEdv/gvOgnQ3/rgvZXn1VWkoBXawcqirn79kcAff9uWOLFmpD4yO1cwjKcYjaUPcYBKR3/bVPQX3
# DATA IWmxlXIOw5QdB7W8btE1nZH7EfqiZRQojmnHrR049xC9CHlUZkqVrBPZz1scblSIY2//zl3GjJ+88rY5FIZu8uoeYN8nr0jXo/J/
# DATA V77zHJC7+zx+G9vq9vz9V1Hgf/9d5RP63/RNPUuO4zmHWr1g7tVoxvKqJMCHzSgBemj9ewg83crfmr2rxu/6j99YD+oM7fBcfyKd
# DATA W2aA2YFMdzDbHcw+72C2O5D9Qh/I9nLbjdU56Gf6oLaJnPHPuROAY+v49v0Zs+7Bs0UDyJro09vZ7bytmM/JPVvnuZ+XU43nEbfY
# DATA gVLOv0Sc796mkbbYDfUiGbJhVio6st5lreDJhWDM3/IH1YuLV9Kl+zEqV960nPZ1NlQc++4PVta+GKYSHigc/Lee4S9cDq6A2V1u
# DATA 2gNqd/DBUHsBDyXzJTYVm+dnwhuQjgI+EastylMbLmhayMeRFz3yax6iuh7mIJTmZ5wP3qUUxUnF+8EsnPI53yGf3aeH1GF+NlaP
# DATA 0hrB6sgmPdmGwIJPuJveDK0GSmiqeAN2ZN7xCjFuzSPA54k524QWCGQf4VyaoeH5KxxzhsHhdDcrQ3gfLEy415viMrMfyTsi+mkx
# DATA A2xIKx6wFP+YMqSKhwjyUI8ZAKmpbkNwOWYKgOEiIRSxWGVDeDEP25oUHHpz6O089Ja3MMev4/h1LgrbNgLE6+LduY8tbBYdBF6D
# DATA 2CaI8wwDz9PjeNvmLrG7z7Pp6nJIjtc/GH9gUURtydHXuLExCAmO5ZiArmQVBdyb7N+WmKjugFNej0IjSWrmOTNcZVc4KsbbPypN
# DATA 3kSkubCp+LwhChcnAe83aqrNJOGMdx9VZGS/xXksZFWiEMYc8G2HjOqnTD7NBZPNeqV1hdmUyAj9rKM0fOG2BFpVpvQ9JlPmodsx
# DATA D/hZ5ny8+W7twK/evhUrVFi8p6nuaW65p1ZVN9GH7K5bkq2sKAqr69pUq2D0YNYN5jblEcEGfoKBRDKh9/KeYFVOtRoK76VNM7sk
# DATA I090zC+akZ+eSw3ckiQwf1K1Jeu0dirZJb1DzVy5awHOABMyawCwqakYNEq3X1CpQPxiAOV75AxpfBbQqKPWVv+Hjw2n3PMZKBpH
# DATA GyWCIyvevcHA4zOxChak2n1mGNJ7F2soitUTEwHjaRegX5dAL4NSAeI04uCN2IVBb5stxmP+cYFlWHLqUaLB/w/TUJh3hMRGeH+i
# DATA XkRVLFT1mkRK2zwWbFPOAsESAAuG0hiJMK+JUkwLqUhTGfw0yxXj9TEI9K1RDj6wFzJfJlcaD/DSJNwaLz5qth2gA84OOJ8HnAsA
# DATA ySFnh5y3w+FngLHyI3obd45UOPOCgeoNGWwucDbCuRieN2ZEfBDOqUGnR0Jtl6deFG2xeAi/FSsKyIwpUfgQiyC5EJ/FdkVpBbVl
# DATA 8faozvxzmshZd3bKcV1CZoakEggG+5TAtxhIdpkMOx4Osf0LNH08FqTeKD6hnz1qIXGXXNcVT4ELUFpS7o7hdzHOxEMeGLjOLfpK
# DATA iVlxcfJObx5wNPNeAnc1Np7OlMgu2rsclAv6hHFApHlCI1ZWMnjeMk8ZZEM0S6YG45S3iwHpoIhHhMVSPaoNqPFGNJpxK3Ex5ZQP
# DATA pTBlUnGEEQk6HcncSUCMjpfFE0KNc8UuGAAVPPA0U8iWcr4ZLHkk3l5QtKGEKtHGuoz3VfxxGIZUrEE0ZGo/mt0BqIHgEHsYsQ+B
# DATA zGouWzBYR5l+QVfELwwBvY9YzsdjnUIkyMiKtWkRGCRT1AUxiK63WIpRL+ewZ2wS3VLID8N0TQEFVuRMeJVQ1Zg6oVSOW56AFR5G
# DATA NkYXZK+ThOtALJq0pHEklOKCQYSzd+LoBKcqMkmy3g/B/zKgSiRcyNgPxQfOWxCY4CceSMRVh5RZ7AzWPZF3Cp7UU2lNdTqMkgkv
# DATA jqyb23KhPqK6kfk4tH5nOEZKMMmwrVMPMug5W/xOJX4t91N9sDkSFFDT8yAVLMyjk/eeJvek0ZXFHhhKK8lvE0OmzvOA4TGmBgR8
# DATA qaWDxTzCsBEkzNM1UcyTzH4qAwr0pSRsTAgB19WUYmNp/2oan4h9opdQF8EYCcJWXeA3Y05/jn2VqG3pi1SgGUIJPDSybxNcYsUV
# DATA 0PmplbGlIRobka6EpwsJNTdVH2EkqjApITU5DkhjR0awwiCbG4Z5ijBdFtlkzXzCppW1cL5g5hcQ7T9+XDIaOvMjiPwmS1tB5/87
# DATA +8Xp70+/Of1fp18qjZwvT/9E///i7Nfe6b9C04Z++Jz+/fWqdM7/oB++opu+wv0sfvOns1+dfunRl98aEZ2vKVG5zF8htPPzs1+V
# DATA vLO/o+foGdwG9Zxv6E1/YBmff6AfRFPnD6dfnf1SZ+bPdMvvRagHYjtOS+c5mM1gUMbxJRpwevRnniPNPgpjSieJ+hqCVby3Hs7G
# DATA 4p/HPCKGMjako2hGo8XYikbowRGriLMwixlkc6F4PFb+iV6qaX63iupgOVGlp3qKk9bJz2/0CHLTwjrrWub65HUy0zG3AtJll4sP
# DATA jIVv2tz9rnxnj37FCjvs15Rbj9XmVjhTJ7CzY7NdvcQO1t5DRp9onFIWYmTwi9pDQCYNwxwwHZE/4Xpkuv10jplqYbeyluZEEuZQ
# DATA SjRf0dc53/w2BzTX9KynJbNzfjGczo5DAteBBLTgziUBwEsS3Lwx538tvn8n139Rz38zjl/Mc7UeMg2eZ693XYcYj1UDLMWTf/Wa
# DATA 8q4KedDrJjO1kqgaj+oswUuV8E0oVZOquil5igLbS0bL+WjCqcgBE66gXSV4VJNlC5E0EI9ZXmaBlVqwpM9R23MVn5VjcsPgOIZX
# DATA UFozOsd4gYibsDulBzViUOfqDjO8IIpFiP0ARpwE07kdFuvHM6ex4zR2nMbOdWrs7OpVdprm7IqSbxjyXwbxXwXgd2o7Tm3Hqe04
# DATA tR2ntuPUdpzajlPbcWo7Tm3Hqe04tR2ntuPUdpzajlPbcWo7Tm3Hqe04tR2ntuPUdpzajlPbcWo7Tm3Hqe04tZ1nSW3HbwaXVdtp
# DATA D5vD/nOktrO69ryT5g7Xrqo97Mr0+F2tVo4hrdko1Hqj1cnr5oRhZ6iEjXC4kbLX50TrLaYB6XOqviTDVBm1Risv4lOnCl8jjdRu
# DATA eA2/6kHdptbsjmudque3Cqo9rVqz2emtKuU06l6j1v1RrdsYNTrHvt+c1No1r/qjWrU+arSP67V8Fvr+oNHrrSlEs1PNClHzu6YQ
# DATA 9XwCftcfNFcVe6hivUbbH6latNRzzAMr6jmtS6jnsMVa6jlk/Dn1nGajE1xGPac5CIe1TD2n5bdq7YFRz+l3esNBN1PPabWatc71
# DATA q+coGy+zGRu/UBcFHe1uczetC1TV2Y+UuscnpQ4jqdwaU7M/OtxZaaf4NhXgtkNbAjHUXThacDVyO3aKq3I7aqLZMWAVbXzIOzlG
# DATA wSA+Oah6iG5UPd2SOYEe7terr9BhdwPN27J+kqv1wk25tTJx5wUxnMMN+wFWvZVSSVoXqZV12y0pq6FGuTbdUTLLaJj8nR9KVWPG
# DATA ZhWfXGufgxFzlWc3piqMnrwAhTiVHaey41R2nMqOU9lxKjtOZcep7DiVHaey41R2nMrOy6WyEw0Fv2HdAxb/yP4mtnNHeUzluOS3
# DATA Etvi/uFjS6bnkdQbKuMOJ4NTRyaZV+kJyO988sqrq+9QRn2oHYp6yeqN2S3qgAbdxTj3UIkEvY9jXNLzGcqPl3w6R7+1mKWK9zfq
# DATA DLx1KI0PnqGtyaBMFsr6BvrhtW0e/4qqwmBmU1RenKrMH86zMtPo+Mkr71on70wxaLhUJZCJbuGcjzuC7o6g73wEPX8gzJ1Fd2fR
# DATA V08NbuTbfBbOqBdsPNdbbHIajvwxAS2MOc3YUhTxbTQIgzQn3cInosFsCeUi9jQpDWdyTlgzqfBWusJp2V3PoHMRmJ8RvpzJ+RQl
# DATA KL0KIdSZ8PH1mHYR+VtzGFTtslrlr1fYFSbInxQbvCIO1z9mfObmCm+3Bf1nyOmY7EWpVdWbWd4NIGZqdPmc53i37jDDp/3UCkM7
# DATA ECUOd2JAk/uY3HUTobsaUjmt76nPm++W4/XMcsefNt/JY66ime2Hm++TcZvLz5+2kMrLQVNN5y441GZzh4vZwuWeswTEz21a1+wX
# DATA ROt5qNPzAPmk67xYZwWyTQ7rm1FAUDVbXrLg2vjP3/x3U45ixq36nzFFKcaccTDL+FfVUiLvSUsWoEgARouZimEKJnjmogZbaURW
# DATA yKJMwWxGNsn8ujQwo/fRJHY6l+P/4GOdg/9I89AyVzUvfmiS2RMybnVYXMW87J6ZnXzWXSM7WG0CZ7isimJqRh+9pAscC2ZLoXst
# DATA IYAia+uFmigz1Is20N//z80NpI1emucdNAMZcqob6KOTmPpoQgObp0/5pQqC0Ji0mCISSS5pVvHeIS8PkDOJj4WQgsrAhAMgNjgK
# DATA eVhFA8n+YdVOoWa3UK315K1iSnBj7WKGhYs2yz/+j83NooYYaRWhA+3HCU1GTM+ZqomwXOZpTo85XZlXWT55swAdayDQQRh8hzSG
# DATA xyeqifI4kqnZGRbn/KB1OZoDRD95K9klurGGysblC49wv97cUnqMl6b6OEgmHu/uyoa4E1wTcZzBMbiwqWWOqGF4/QJjXSjufjoQ
# DATA Ko2Q2WPBMx1OIYIjLaBmA72QlTuiuXByYHes/TOrTjx5+2TFuLHWeRIP9H//6+4e6A042TARl2DxgE8YV1O+kgcKaXOXCsbMXh54
# DATA kwX5n3GQYJ/cDPTJqGjvRwIelYMhiAQNA+k2aPEnb4lcdp+HrvJPu3aV+/Fw7vVg9gFaJxvW4ON7VEUTcNmAM6ZPngeTA2aEDgY/
# DATA CbA/R1l8isZKGI9Hk2iM8waoKbBUEFL/bBEJWw1YEJlYRRpQM0JfQVfJFeNSDZQHgRLRtEGguSLVfff9WMceNacQzz5UTDBORJUR
# DATA DjrmQVw3rCL+eRLtoJeD3MWJc7tQ2iVCaS5y9pJEzi6q1/1MsDvm9l9ul+2WOTc50jm2ahKiPOKg1kbl7meUBfI5Ik07jxva3vd4
# DATA HSreq73kyrW819KIblL0Xi25us2wY0vwBZOgilczlNgcTCpJ7EjYIE9iE7jIgkxKtU8FhCcQ5TY0f1lDl7xFKvKloAWkZLAzQoqQ
# DATA Frmw11iN4udmm8z4NC/FBf4+Il3TI4gGisC48PYYKnCLWVAL3yjOrANDJwpYnZGK2kyiHsdMCLHOpbUw7wH69rARF3ybxzl7kM1s
# DATA Ulm8XRWcqNOswwt3oa4t1HDlZQKPdhIOPjr4uDN8tG3NrcO6ddgnRI0bQer1rMO+J7qfNlN0pnj4dJQqbkIlnPf+wLz42GBumVP9
# DATA lMlrq1tX1guzhaRseWzT2qK9vGGv1my6vxBoLywlbHoqF/7NxbQ3PVEMUxbDrJueK0bPilHBjSunuVbgTVbIKcxpEA3YHmSh6bXb
# DATA mr5SNYu6F/rlsudUtMTVOVOtdF5cBMchc62/ZyMqT+ve06BuYyoJmelX76AizpsKJstcB3p+JcSx0DRnJdQZRvpUIdV4bL8lnGl/
# DATA IjNOhuChnkkZEUnqP2a1asFQgVKjZ/Dcm3ogwdhiu2dPEYTwBMBAdvXUx0DiMvbIuuNAQsu8r5xyAuJuLNCoJ27Fqw2XzRvXB40z
# DATA W8v2FkLHU49R1NKFFj5fA/zFQcmWOCBTIcWTnDbgf1cift+c/on+/ePpV5Dh+8rDN5bl+wZaf386/RKifKvqgP/z9M+s+Pc7dfdX
# DATA p197LBT429M/nP2fp78//eLs5/TsH1SiXysJwa/PfoFr9Ns3Z5979AWKhCIECGVC5EGeg2Ah6wb+2YkBPg+oPzd2D8MTwg48iZ4F
# DATA oK5VIgAY1SdD0Ef0QNmlZUBo4MOq7D0lqxv3WPNADc89PWjpMXsx49egC3F6BDL6Ej8J54vZVgnAe6C68AaLFJtdqD87AcAc3tej
# DATA xE3r/602y/Wp/zHCYoWV7NacvRX1zG+Fy3AWhYQ29P1vqQseWIYgoR0nVywDyOxhLAm9mLP/V2e0qIs5JcBdm/DqpQBprMEiOPX5
# DATA aTTEoMNi8CzijO1ySfwQHDohn10WKA/ACiukwa0/xxaGBVP/y4+p2nyi955oQ5OQKiFx1rjBNC46mq7IAu5ulpuxzkrHe1rigLsX
# DATA xokEOoRwdQhBSwNeChi8HEHAGwMF14AJdoIEF0YENwsIxESL1WFgwDPTq65DEtAqtVr+2pBFLS7G4YsHS+8oCQaLQIn+pdnqA2gM
# DATA 82tsLDWYX5RYyqZPLM0fc+gJa21Mi5jOwj48v4FiO4kDGr/OzNxU4FT20VEFDiFfxgZYjodlGCePs2RDFQ8stjg+GwhyQIyOFfBU
# DATA HpS2Goo/S+hSymupqrUVfJNFQs4s32iqr+K9H0JATi7Ipr37C8CQJF4cjbzFlJppLmfY+cWpkxF0MoJORvAaZQR3dkM7TZIuCqhv
# DATA dI5wmSnCVc4QnKqgUxV0qoJOVdCpCjpVQacq6FQFnaqgUxV0qoJOVdCpCjpVQacq6FQFnaqgUxV0qoJOVdCpCjpVQacq6FQFnaqg
# DATA UxV0qoJOVfCZURUM2+FgWLukqmCt44eN4DlSFSyuQO+kKZgXz+s2LPG8dtWI57Xz9Troh43BcI36Xsu31fcamfpeq7uxbrOGmdSq
# DATA Hc+vtb1areF12l63Wa41fa/WqFF70VW/7XU6BVm+dqvb6XXWyfLlssz7MFfzSy+0JA9rbZPfZl5gshq2+u01z/u+nz1fr2aSiZ3d
# DATA nq/LK1V9Nf2svnZ7vtG08l+36nvH9zc7luRjo96+6PtrLbu9a1n+6zvm37YXaVt+vLHb4622XXxb7HHH6pdHVPFb3Yu+P1971R1e
# DATA fxGRSOkkWiRSxjJLJLLfDgbtWl4k0jxiRCL9ar3X7OZEIv1eo91qZiKR/eqgOhgakchGv9XpNDKRyGFt0OoMr10kcorxvJw+WGbr
# DATA HHKE8ji8gnUH3wp1aMzF+MG8ViPCHPSRl9FsBtP6NXtYVIXbyVTAXZTH91Yq9p0a5eymWJnLqF70ULqI0oL6HlUlj3attUrLUjX0
# DATA 7GpRt3l6V0u+bvSsFfvkc4HWgqDjlh0Kaj+ClKOc0g+T8ACkl5tVGk09lArF3QL9io1c2tpeHEwxTSZ4cMVMBD75u9QUp+BUIJ0K
# DATA pFOBdCqQTgXSqUA6FUinAulUIJ0KpFOBdCqQL5kK5KqI4yQ4ugOoR6M6zphRkW/JV32SBZWgJBffsxkF0KtepafJFt7Ghsi92v6r
# DATA n7zyH7+psOLhvbU8A/zMnqQfzOSwAd5IyeybdHyk8+9fSDpvoMfz8aVJMF0MA+bpl1Ndch6RuvNMjr7hUFUgkgvhQ7qRD38SHEjJ
# DATA teUUEnNndNzpe3f6/pzT92uOcLmz+O4s/pOcxd/Ix3mtZ/SFETHmg8jZcW9xK68Zfs6nTx9zE1yd4u1Ao2qyMOQDsgp17k0m+0ol
# DATA UffQKQdAMkI/nYQZ1swFw2jZbuaZJCfRVNa9qop1kleBFN8k9tvwr5v1FI1Ttk3lovm2EjFZt6+Z3PvNdZn3rax3chmvVpqbs278
# DATA vZ11fVHZ0d4gPEpCmqqfUwIrLVMC+5opQWtt9dft2q/5Wyp/I0On7iWwaBkgnld2Tsvjsh4i3ZlIb9ZH3HOwD/Om+fouQ6+KcGS9
# DATA t8w6uX0Dk+wLfb40d5jOZSiRJ0We0ZhElgbf3FuKlGNuXNK8A8xfoVOjcYRAoAKImO/NBDYMIsz9+DFwCDOlxkmwFMcjzcm+P9XE
# DATA GkeLgDzOPAyZGlwRW3xGAxzBLxytV6Qga3K0A4Hni3dgveAVHbJ2yPocZF0ATQ5VO1SdQ9WbtZWeJearfC8ITH0Z8qsfQn/PsB1h
# DATA FTvjOmI+GYTES4a/SaSLw0mUzpiCxvvIqKsweGfenBCRuZOQlVlLnt6zAa8UzrCMn9AjsJ8ios4rOK6QXZn7yPW/HSnqo1GcRD+N
# DATA DeWNYvAPvDQYQl8nTAgUMQWTaZV0FmcM6UxRxKRRahYRBumSPe8onoQg5eHZBOG+kuhkCBUP7iVvTY41AoTgwSql2sIqgmIDx1aF
# DATA DVOGHLYZhDrv74KYJz8AYuuEYu2BHmQ2IBpMtJgGDGzIrire69E0hg3RM1pmVwOBafhwzkCSl1RQQWocjVOErdQIqyCQmMCEX2YJ
# DATA ha4DE2vL9le2MMI4PtIl/BAnmqXdxKxyc7YIC7Jg/4gysiKjuyAUXuOlYsvnET99IJaW+Q29KVLoX1Pmfx2Cqp0LoRlJWfSU5cI8
# DATA PgsGuW1U7zzdVqgPhM5LekW4VJRZ8NSzCQ9hUkZhBRP62V7WHhwAzMBpMDeEYZk/orogg6UyyoRT8SlRlWGX6xj7S9iUcYQmsQ16
# DATA mSI2zrl5SAnMCRxGA6jBVrw3Y+6ScH+GmQwkcAowDjH4JVZuVhSQGFmdy/tq8tILVGMvLAZ9s55iNEnNFXESS7mgSfbV5Cz/PP+Y
# DATA n3rpxanctKrKUyA1nmVjGSsWiOVmovaKZv+J3lczyhPjYKmkw/NQJaWR8Grf6bMLZbmeQTSR8edq34Btinff174DZZqF0340vtq3
# DATA 8B7ut3QP0kto9gh6te9rioDFMDR7hqjjMZacUm/Lv+vWYnxtGrQv3vzKKdG6qdXulMFuIvXCT6QuKj37bFEImz2916FhWqzsK1cw
# DATA XcN0fL5+6TinoCAcwByGzPMKb5HXfbZ4lJ9HCtEd5Ra83MZyDcIzulWpFzPZqKxMjrNpb8k7AkNzNqfBLMwLMAHGViszD+3TFNjm
# DATA jxXWVkya0nlhVppFEwqRBI2/hUA3Z7WEXo7D84mkYZOTYKaFHHZqgzUt+kESckQ9x4adhmmqtQpfIuiWKVz1ggdhkpO3+pfTL6E6
# DATA dfb56Z+UBtXvWebqi7P/g+Wq/rd39veQmTr97aq41T9DrYoFqaBj9fnZP3qnvzv71emfT788+yUl+lXJO/03uuWP9P3n+O6dfmNS
# DATA g2rWZsGrn0PXiv7rNK2eByVbsmE8j2ADGRhTYAcs9ywugtBWxJ5ggNAE6MrV4IQ5mYQ0phy04HFpqIR5BnIpxhgn+2tFI49GjpQj
# DATA XVslrF7HBlr0kxCDhROwsgGoDAI3rV5VbJHr064CJfSg8N61klVsYubGN9ngrkesirzeTG36hZVik3A8CJa8j5Ds40HoBKvOa7cr
# DATA 16l6Hd2AW2AWJjgryoz1OI43ZIFtOX3pEXYHl4laBbG24On1fpDlHyXhIAoRjYZGAY2pYYJoV7acosbFaEpwaCE17E0WqYxnAsOW
# DATA ourdj2bhiorVLpa6Gc8Uut7TUq/apRBOt8qhgEujAC1TdQnn/1JEnm7I8V+539/J7e/q9W/K6Ysx5ktvnPzT6izXoT6VL6I3Cscz
# DATA oBMCHpBgNpnLCpyMlvPRBCuyUvQDcbUgescJlzl/gLQ0qkVWR2nAhJrROwTwg2Pyk6mujkSozXjrAdZkkwVzKVL+J5HRBdquPaV2
# DATA RyDCFGKJOuQzXeKIOfcbnLmEOCxAwPJE7AtSgRBl9P9BDl7wPkC9iUJJAfFLmEABUlP0D/ZUAOfpNfLFPAY9VJ+VupzAlBOYcgJT
# DATA 1ycwdZ4f2WkuszvUvUHUfhnQfjWY3SlJOSUppyTllKSckpRTknJKUk5JyilJOSUppyTllKSckpRTknJKUk5JyilJOSUppyTllKSc
# DATA kpRTknJKUk5JyilJOSUppyTllKSeGSWpVr3R8tuXVJIaDofNQf85UpLKrzzvpCNlV4rf8urtzmflRrnW6Xi1ZqPsV336W/Nq9E+j
# DATA 69HXfA31w06v3lzVg+q2PR+qT3WvVu1MyjWf/mmorwUhKKrkar+3Tgiq1pWEqfwROW4tfVS3pJfqzZbV9EoHSUSJ8sJVYSMIm+FK
# DATA Rhvtmud3qNhNr1b3J/VOudZoqm8r+Qx7veHafNZX7ava9BrN5qhVrb1Xa/heo1MbNTVfnKWB1Wz44bokVy221aCc1ms/6jYmVc9v
# DATA lumfWmfi02uoWTr4XPY79GX1h8JLO51W3e9veelFpI6kh2ipI+lsltRRr9qu+YO81NGQ/2dLHdHXYFjNSR0Na4Nhr5ZJHbV7VFWB
# DATA kToaBP1mt5lJHXUazWqtee1SR7zDpMzQw9YSUpnNzz5r8ISe/Je6uT0ZsDWNZGawTeSHPVf25h3Uh3JBuJYJwsnS26pAkZX2akCe
# DATA Paxsm6OHwge7ihNppOEXE/Au4K+3PLbdeW8UIbJa0I4FegKhN5en0LhttGpbNW2+fjYXxykJOSUhpyTklISckpBTEnJKQk5JyCkJ
# DATA OSUhpyTklIReeiWhodIR4qNXVODSyZ3hd+XSaDmQ1UOI/RC4KaXmpzRgRMlXl+bqMqQRWV3W6kNvI11WEBq+SjV0xPpAH1MO5eJJ
# DATA XohI/X6fkuef07U/vzMFKRLAAr2P71uuve+jeB6M5Xwf3/VeMB9VOG6wN3z15NX01aW62dYZyk6yuKPS7qh0/qi0da7JHZh2B6Y3
# DATA U/k9AwepcSZ1mJl5sPQC/J6jN58z84nYM1rAUITDbkr4GbR543F8sv2s7yR6yMePZ0kcD/X5Y/CMm45K/hdbURZJmD4Btzl5xGSJ
# DATA osypSlA+fdzynpcuZhhUw4Hq0VFqlI8I2Shho4QcHqwTdHrjaI5FnJgmDykzYYuQST9ZTHqH4IaJpnweOzWHqocI9h7z+d2PEcLN
# DATA MZgkzOkuDNppP475if5iBpptOde8jUH7DWCIZCn76Dx2UVnRhiBZBwsgkuRWnYbhINXDmZQ3nScCl6kdR/F4wGddkXMqLM2BmQ4c
# DATA rTLEb0eU5fGSicJNtZm2E2YdpknHqXTNis5lwERuHM9RdLrUi0/GXjBOYz4YvJUi/G0yb+46cmyb3homVuMxYXOP0SZXl745SvUp
# DATA +hPYIoZnJvcZ43wvxvGKx4zq2Ujex4aUEPTo0ZhP5uJsfFrx3mC2ZrZdTwvUwBwo80gVpQ0G2AjEaZljiIrVP5ifR+rONcd5PiFH
# DATA YngFsR0V5989HKXBy6jrBBN+HTk6bh1FCd9fzKVxsa1mpk4DC0+8Oe+NK+NIqXDBLH4KmnoWx0kNo/kDSU/iK5wiQcOxXSWROc8d
# DATA JJPL8Zq/LkTUqDrq/BcmNkcnvGpm8w9R+Wi8IYLTMjpdA6F5pm0phEdoCgaiXsZHcA2c5oaZkUHNVPU9DLPweddAcX6Ph32DlRSb
# DATA xM0xgb84B7mzRNyMws0o8jOKokm5aYWbVuw8fdg4/bi+acV9VEUmhyPZ0VOKZ54b8CYkSiWQRpc58uXtHZ0ni6kfMAOWuZCpc1Qv
# DATA I0ha3SzrmYX26Jbv6y/e3rfPy6z9oMlw7mKm4tlZl+dG08pyd1cFVY43skLJeL5DLtXtmcSr+p6DVCtZsyuznldI3ZI1CXrSz7mo
# DATA 5A6Z1A+aXJoLGa6ttM/LqL8toxuFUGX+Cm9l9bTnVw1VulqU5smODGfp2zS2UO/wjsxcvOS1Ot/2jN16E4LUqVdvqHtOEJ+mWT5N
# DATA pMOjBAMlP6UlszD9Ft0svpGHI/6qeNhkZmpETiNmq436ZqjDG8OHsmaipwxYBsOkHmkVqMyYnssayzSBbSpaZfK0rEJg0p9NSyR3
# DATA 6vRBqFnQdlA5fXGwt1Pfcdh7ezTfAe0XEmhfVGXnKROh8g7gbIPsKgC1RWiYdDDQEWzDFypF2KxC81TpU58LWkH+7xVrGhWIXq9a
# DATA 0WiFKnetntEO5LXWPuqMwhbfQhBXxsGwZBR0GGUt0pECWAU7xU5xaVm1W/z2qH737STCug12KXIUkS5Boz56CAzD0X85z8Vqh1Ee
# DATA 7tAEErPAcN2yi2LVFCJT4SdVBxl4C5eCPHkAQ9NSK6JqUIvJrp3v+1izQs4J3xVyLrS7ZlGFcsfrF6ZPCMeoXpZRGqQ4Tobt2dZq
# DATA EdOn8tITziJuyTC6/Y655WNt05jVfzm/97ESpBbo9PQ5zJOjBvmFPV4yGZtVP8qjEp/ECgQWwTZnlF62rl5fGu5OSzmIgFsfOjyW
# DATA dtA/nX55+ofTb85+dvoVRH9Of3/2Kxb1gXrQz1jD53P6DepCv14VD1p5+PRPZ7+C3NDPTv989vnpF6e/ox9/yRpEX5c8+vTl6ddl
# DATA euIrJO3xPd/QPfQOkRbaKCZEqeMtX9Ab6EYnKPTsI+ofgr+M14l5NFFqYcuSLAjikgy0andqEh5Bf1nTOcvCv7JX49wTJm3OqUzT
# DATA aLxVQ+iNUSCsBhZluNMRstC1GhJuWkloXbtcn5oQbwgYxTNz48fqwnpNoWGUDdNvR3MTCb5iNSERNWa8ILEiS9HnZdcR2qXFrlxN
# DATA 6J4nwusQAi/PF73QtLxE8CPsoZ14shO84r0XkwVMjRAiNeIx+N5B6YE1AubwACwL1GaXAJ/HsukjQfhwwnqMEqxj8CVijSCJLYoH
# DATA bTfJzSBmTT97WtJB24vgRIOcp7+Ip9c6QZd08C9H6OymnPu1+PadXPvFPPv1O3Yxy9UayDa63lxvuQ6hoKxkINGiBNLVPM8RccNm
# DATA Tb35T+d3YcrOh5xYTkQ3IBRgIv6d9U2wBMZqK2pLKL9lEkypdKkpt5TWJC8yQ5MZDWHT+U6yQcBXcxzkRz1QSsOERrvM6Uey3K8X
# DATA tpAMk8mxiJFRAEpCqSojibwUQeWS5eljyPzEQ5EuxovIEL37cxQ74ohHNPSoVz0QNZQTGiiwZxB9kDcYJKg7HRB16kFOPcipB12j
# DATA etBuPmVHUfPzMe8Ng/fLYPcnhe5OO8hpBzntIKcd5LSDnHaQ0w5y2kFOO8hpBzntIKcd5LSDnHaQ0w5y2kFOO8hpBzntIKcd5LSD
# DATA nHaQ0w5y2kFOO8hpBzntIKcd9MxoB4XVYXXoX1I7qNap95vV50g7aHXdeSf9oCNTZN5FmNeaGTTDwbC6SWvm7u1+lAD/i7CPLwVR
# DATA wj5tJmlgeoNaTSkM5W5vVRvn3G7p/FDaHt3j0W/lWpf+VunfbvP7dH1c61bpWsvzaw261iq3u2W/4Y8a3fd8CBa1O6N2Y1KrN8uN
# DATA 5qi1LicNf1PGlYDRraOcATX8GjJDb5iUa171WCR6tlRjOOx1W+slkqor5kl5bvrVUatRfQ+lbnSbx43qpFFtlBtV+lSUIOoG7V5r
# DATA XdL+xdWAxOa1GpB0H0sNiIrRb9fzakC1dr3T6NpqQH610WkOcmpAfqdZbwWZGlBvOGgMBkYNqFlv9zphpgY0HPaHnf51qwEpULI+
# DATA 8KHLWsBayhNh41p5Owrx6Ga4nezeovCPmSitmxTpMBrmuqVGpcH6Pz7r/6yuR7XymdLgxhqmBbtwQajGg6R8hKkx9Cyqg/CoZK29
# DATA 2589vzt7WPpWvdpst3oc9tsvbU6pe8GkdJbTWdi/qCqRxryIHq5AKmtFbvPiuFoKl5hwOaUfJuHBIEgebNYeymq4ZGd9M+YowF6x
# DATA IcZOTknIKQk5JSGnJOSUhJySkFMSckpCTknIKQk5JSGnJPTSKgkppZ+PrGNd2Xnu/DmuogyP6AbJKW+qI60uhB0B6EZQ5+lPKizm
# DATA 80Y8YQL0lUPefLwNS0nCVhXgoEo8VcfXNCFt/qCY9FGZyOmTFu6MszvjnDtq4446u6POlzzqvJF88HqOQL8dMdcFn6XlEGTx9Kw+
# DATA Cv2s0W3cBB+3ci4wHbJXRRmOUu71J+dRNJtnzYCVXTEkzZ213NxNm6S5VqvmaZqbW6iu2fmB0kWNXnzhtmBZw6Is92QE1/qh2zEP
# DATA pjaFdIuXez6ksU/JC7Gd3L4VK5LANU+0uLrIt3i3vHkSPmCuyHMfa/KLbBgwAaBh+uT8s7ekNDsQVb+l7RMm68Fkn1+W6vfCIF2A
# DATA NBoHa/tBkhFU358LJR+NJHE8lxvkWDNofYIjkD0jHnVCPqvi/ZCd2zg8JqPBAIhBdaLS5m6sxGnixBAPJTHByYr3IS8ACDSSB5hv
# DATA URH7kTtZoqGpIaJ5jr4aYlq5Y/tyjtRLFjjjjSPXAQ7Yg8PR+HPwBxJiI5vlxk9pdrZIZ6HwHzJjdjBdDOGIE8ylJEHoIg2i4RBX
# DATA Fj3mU4/gpykxlt1Zh/UUCQEVYb4zwfWLcs7X0Vs7+GrBV4dXXwq8elFu66dM2cPr2tkC7HZu63vkjRg0MoBkHJtmVBSso5Bu4bi+
# DATA abKf54Lv4jporVft+sqprddyOl2W3jpb9NdwTBCFwj4hlEXZ5jJSa4Y/S4I0IqjJS0H0uor3uvAG0SxJyGrCYAqI8jFIhITuJYVz
# DATA Y5lRUXBkcwOMItQVaeJnwnAxYR4CdQ/oDVox5GKG8wNNxGJYnUw4/OViPMnVjANDDgwVxlQXzXPRvPzYuRFFPWVCQ9YDhnBxPB4L
# DATA z35RsFv1kyDNKPwq3tui080oaR09X47Lb5bE/XAANW6hoouTzxahxHKeRJ/7XmREnY0a75w8qNYEnERzkZoWT+oxlwvnYMGd/ChY
# DATA HJHX/JDcsFYLLHECAktkuUfJO2DACIZDBMU4VJKFPI2ffmcKfz8X/dqFUosIJ71wABK0QdhLyCOLKjK7UCYBxA6lrVLW4v0zekaR
# DATA Aw7IFBAHZU5BBQ1SjS7AHId4TSLBUkU+TRhgMA57QVLx3gV+QjbJSKlyAyUENggwwEASoTcW4rURE+OtIzLkj6nFWigh2RSq159R
# DATA w0dD8LxNQqz9Rf2tYuQjZrVm45nOEcHhKLIp8scQ5YiHQ++IXJYuouyT9MYLqtR+AMZGtmPIqwcnwVICUzqfqg1THdbh6mM/QMmo
# DATA nFO9pMLAjfgSs3AfKlpDUGEmfLJAGa4x55ywxhz2w3ojXo8yEG6MOqtSs6cR3wKacNYHz4iqQThlehbBmJgKH0GZhOmfojH9XNJx
# DATA KC5AJrbTD5JkycyN96jOAo7bqYREYV7E47SOz3HAlHxZJb0fRlwqiRMr9kuE5I7ieGCF2+WtMXU08oZD6Wv5Jryc2Df68pJZH2mM
# DATA ee3CYt/I21WLfQsuj6SDK/7CaArh+HBwDaLfr0PzXtGFqq0j16Dx/XGBhfRa3sTi3u+ia8gYQ35NtuWkophztW/jU0AfG5VErBDN
# DATA gijxHiBaHKyW7joVxV+MqY4lLhMHyeAIsXVbXub/VTIy37CoC9RhvvROvzr917PPz361qifzL3Tf709/K5IvfBcrv0AV5pvTP9LH
# DATA L1hL5quSZ/Rlvjr9w+kXkKv5Cj+V9VNfefT1C50U3UYv/PnZL5S4DOXj7O891pj5LbRpoELjRGWeA5nGqdbsWonFzcIYEtDKc8+F
# DATA YPoNPV+TuMcRb9uGk1OiYczdy/TCmXKXcXyUPe0KF9PBVpWZe3xL9manMZObzZmR4aZVZlbb5fo0ZriA5q7vgUic6no8LN43APez
# DATA EfTCft95EiyvUlqG+kBKGDsRAnOaaQCN8UwMDeHEZbY31ZWryphBaBARjOcTewJ1CL7iKZDcRw89tgvvQ94eIGHbI+yPXLepXLQP
# DATA wdGumb7RZtNwzpzm2PtBPjxd0ZDZZnmbccpKH3pa+jHbsu/UY5xLfyKXruVkLuXJX46Y7M158Wtw4jv58B1d+HV7cLHFYrGzbZNP
# DATA scdch6RMsaCZsozhnMhyTrUZBkpiBuE3phtApGtKTZrKai2KYfQzxK1CeuI4SlguBo2lZWWo5EGKizgybhSFsRoqjvUCIjJLoC2O
# DATA 7UqKR7LNDNME+tgbS8TtKAn5PIBUu97qpmLr5P1BhcDfz9UjOYT/5ypJLMyQlxkJEycW48RinFjMNYrFnOMzdpOEPxfZ3ig8v5RO
# DATA 9ROBc6cP4/RhnD6M04dx+jBOH8bpwzh9GKcP4/RhnD6M04dx+jBOH8bpwzh9GKcP4/RhnD6M04dx+jBOH8bpwzh9GKcP4/RhnD6M
# DATA 04d5ZvRhWu1Gr1G9pD7McDj0B8PnSB+muOa8kzqMXS31qldrtkf1dv3Y7za+T9/zNdJrt9uNwWp1Nn2v1qlShbaP/Ubr+/Q9/xzZ
# DATA ZqendFm4LaWtpOGWosPi53glGt18GzcahYz0wm67mKDv1y+b4KDa9dutlQQ7/tXmsN6oXW0OG2I6V5dDu1GoLa+gDq1GuWCCG1rZ
# DATA apQryaHdKFeSQ7tRriSHdqPUJfGr6ykXTPD8nnIlObQb5UpyaDfKleQw1yjNxtX2lAsmeH5PuZIc5hrlKnKYa5SryGHTt/pyN9/K
# DATA tXohRXUhUbVfdP6tsF6Q4mp1G0FjrVjaOtGxZrNuiY5J+omRBLNAik51RT/Nbz5ZAs1O10qg2b14ArkidFtPWITdEriInplgNK1n
# DATA JnDP0jMLGq1GPczrmQ35f7aeGX3thsOcnlnYGQS9QaZn1u61Ws2W0TMbtPq1oJPpmXX6jcC/dj0zFfVQGxrMTEiC8YQlOUBhRS/0
# DATA IrWZn3V4pXLNon8+5aKO2fdCArFRUJKcFPairEnODkTyIk8+dbXue342zPRl/S45fTtNjo/C3ZaKmrssTlupFled7ZiJtpF82NmX
# DATA ifzK6mGtbi0Sq3trfj4Ko82V91iOgkF8wgsxWHGretrmrLrtcsCCZ8VmNrdhP52exKrarm7WQLPr9JyIhlVbBZvkybLvhNCcEJoT
# DATA QnNCaE4IzQmhOSE0J4TmhNCcEJoTQnNCaC+3ENojZd0RNdwdJWWGz1ToEhdJXcTRPVSE3C6sm3doYCOb2YNpRXeqh9FtfuIwevXV
# DATA /Ue4yLcdRsO9k2hK6Ipw2HI2j18DiP8QohiTH3E6+490D5rdYaE1FgLZa/jdRrfV9rutW5yl/e/yH5WF3h1gwB/S7L3uy8Bb2z8c
# DATA xI/kHcVX7PX2Dx8zbeZe78fVT+/eoXftHwrlGy58m5N+tXb4OCSwrrjgrLyI/hsnuKfysU93K/bR2YK8nhr2Hkv2YBx31M8/iaPp
# DATA Ho9WVIPQh0NneFX9KAu0e3tBqUfNEbzaKxF6zJC8Ku04urMRzY4jNMw4sg3yjnQPajd6k5SNZo54LWN8mRHgADn6/QxbCaaDvXG0
# DATA fyh1lP+dV6Vp4q6G4ru16n7+BrhglZ83cG9FTk+TsT3WknXm6KdjVnHMKqvMKuYwsGNXcewqF2RX2UiKfQ2sKx+CjkszgIxj5vtg
# DATA zi5DvPJ0ibxuQp2OoQBdlUiQFw+5MOfI0qmHshFJfc+xya4o0tUsQbqWLUdX2yJGx/AFpo8PmH+gKQpidOqeTIxOP7SiEdeSpB4K
# DATA RNqsJcc+6S1E18+7syZswIRAz7uRGXY/OgnHNIiec69fVfdOCQIX7t1duo7NG72cW/S5Va37K63RIP4oJfQQDgzVnqHXIZBlaHEE
# DATA vhepdlhJbjfaHiax8dJ4kUDLdyhyKuDfFtQIDodMn06iFgQSp4rGh4q49NShe0MWQ+9cYYsZ1e/a/D9Upjo1zFg3CiMyuzatjbqq
# DATA BcY7qc29CIwhmS9xoNOBzlXQmaELhzod6kzPxZNPjevvPksNcSY5xA3JUZi/AZ1GkGwS9ZPYosBbMEJV/HcB9a5pH+oWq9x3xilm
# DATA PUo5Qy1SwlRy/XgyCZN+pH0gI9ckxEoLNi7szP3HJZvdvS/Rqt4SMbMQu0zgRo2Akmj/kjPFXoo1/FvqvNsqRFXhWVgif1LgVGEO
# DATA /WMGgMwVPvgM6bSQ01H5k+UGIRzUmV+LPU3MFzpB6nMeeVp3mIHSfmoF2CFoir4ArSm5L9qGAzU4f5MB3Ka7+jEUN6i7HPPNb2Rf
# DATA Nz/DRoS7P8CHLehSHLNGeBJCtSEJnMQWeJdrYez5kA6tjnZmkg40KBntDo5Yy+qOqku7LgpyQLwbxvRzCQazNSULvt3/z8//r5Yp
# DATA RTHbqmYVFFNUlWQgyXwpYIzwHXsmaPJoJMlOiKZ9ZeCuAc8XvXuDAajx6GnRAuqjs5H180SR9ZOhvYIHGf6Jd2RFFK2YDGxKb6l4
# DATA rwfTTBVwOpBJqfz0NhRh8JJ6lZysUQnSx04uVa8F67lE9TY2V2/OFqWWgZcFw1NB5sFY1/M91pMhJzErSa3piTXXWoBNAPNoEtqi
# DATA bLPxgmfPNL9cCKJnBSQV0ffuRRPU1ZDQWjqCWBVDb1yq+fg6i1OG6BXvLYgv4jWDKO0vUjQQpySLkldRy6a/XbR+N9et6rm6VjHi
# DATA 09A7xwddp29ib0/g1f/jN3VoJQ2oTrB4MIWe+Qnkg8i2FlR31BYyxU+9GjVoF0ELWX/phzQHqXgf0JBNU+97YthivlCAYp0kPq/o
# DATA Ibxx6L1u34EzhBIu4Zm02uRV8b5PX0M2ZGr/KzPkS1fx9hEiV80fk6OlSQYlkeg6NnB2SB2/LHxOmRYYuAPJvmBMM6lDWfFJZSyQ
# DATA u2GkiNMESnocE0J58H1wl+JkYMq8pYFJJJhqUaqSvIx+wxKK5I0r/SgSylPokR1HMfUQ9XAgI8+zMXi0LjR4/PUi4pVP7bx1I0gF
# DATA k/2Sj4NhswEyBtLASKZDqHYvHUczqk/uHDy2QOiMpzc95jfVEUEwqMKrCxMrD03eUTiXpuMqxEJiGk9CXDhahDxw4OloKhMVGpfm
# DATA VzJ8XL/ze4P9EjSRImPaZliUsMb8JJYBWaoWo3EqEppClBxGCXm3E6Si7ZhpbCPD8EvTdXT9RPV8woLM6ox30tCE04o0Wh+ryR2l
# DATA jScmMRZyee6AkYJlJ2R4AWYtVm4ersiysQ1XzBWprLvUwdQCryYSFv8tUNGCr9TdRtzxpFEq52k9vQghl2y25UIuLuSyRkHBRVle
# DATA /CjLxgDKM6WokDsqsOopx7bWgjeO5jjizEwoLIkJFUvlTTgEkz3I50m4Yp+2BMOzzFV+nn6SdfBDViX56Mvd2zSQFvubPvqeO17X
# DATA kbN81rl8uRCMZTgsykmsHEmX/tuPYR3ytuW0r7OiWB6zuJtNZs/tsUaYw3qOv3B51ErMyL97nzG5MRGIIAfTpVm1+n58AjnkpbKd
# DATA 1zy+sEB0ilDVa94bdH9IgynAEEBIhoRfwyQsmrDBTdMTmT3MsdHO46Vj5t+PlKKr1qaCGG1A2Az6uOAuI+DVix+GK3pReWt5O2LB
# DATA TA5AUnUs+nMqpDT7y7DkZOtcxqzHbatc/jPLUv4vSE6e/dqDIuXp706/Pv1iVeGycOefM8FL3F/yzn5G176i/35z+rV39suzn59+
# DATA iSdw71e4/Q8igUm3f3P6u7P/BvFKjz58Trf9UW51OpbPAWTzUo77J+oAohnrUWienPNIUPFkt7yXLmTCKhvyWbdWHuQODJ/BzoQj
# DATA AlOZRg0xYeUOhzgZlhZGvHl+i4rl60IDJlIZTsIyD+Gk09+0gGWhSa5PvRI44Nga7pXhsQq6/FR8QpmgeeJDZZIwwSkiYlcqaMm7
# DATA JUZByvEaSP+oQLlCME7UctcWvHJ5y3vApUeCVYx2dImHzQECbFogyIxZArTfjIbDqI8N+di2LDtuQq0Brm+dhpQG/ZxIuH9F0XIn
# DATA G9wMS/K962npWu5UCCdw6Xz9E/h6LW95cRf/kkRobsi9X7V338m5X9i335hrF7PMVUMmc/nU+s11iFzmyogpeZAvGLaVSgGQ7GQ2
# DATA F1c4SzD0QKduFPQiXvibp7rV6ImjIyywPCAzSGUeT3aslrkx3RbPbDzwOCKDxPKXKPylYPxLdpW4RDUaTUBMGyj/YxrqcYYNayBK
# DATA 2lHnnre9rshKKksq58CCLAhxLpkiBamgDlEBWPlMy7MwKTOqoxZYTHiUPbRgAm5ElssE2DbCBqeB6TQwnQbmtWhg7uxgdprJXAAP
# DATA 3xy0vwyyvyJg78QxnTimE8d04phOHNOJYzpxTCeO6cQxnTimE8d04phOHNOJYzpxTCeO6cQxnTimE8d04phOHNOJYzpxTCeO6cQx
# DATA nTimE8d04pjPjDim36qHrLl1SXHMbth9jsQxcyvPOyljWlJvtWamsljPq4q1CxVel9+lxvOSZY1Oq9peU+GQ3Wz5o0ZjUm40vFpn
# DATA JFJnlvBYUY0sEx6rr4i+Va28FiTVVvJabW3Ka6/X6jSDlbz6PuW107qqvHatvLY7W/OqxOzW5rXR6/Cv+bzWa1XPJ/u9mrzWO1di
# DATA A+1+pxXUVvLaqF6lDTTaV2IDg3YwaK3aa6N7lTbQbF2JDbRbnV67t5LXZufJbcBKjlJrtNqjVr16XGt9v1OQx6UBtd+8nIgdjaVa
# DATA xE6GZUvErtGiYaOzg4jdYNjMi9g1wsagmonYNdutZrtpROz6nX7Y62cidvVus9P2r13EDnuoyrK6ob1rw9Kvs9TqOow5s/svpktX
# DATA DLrWs6XWlgRdOWU+p7JbLLW1LZaq54RZoqurMirWrKcZmCioKVe3uaIOh5gaFpzkP3X+3ejCRVOyKa8jynBiDI28Op2ymnUqe5dT
# DATA jJMVA7WIu7YJTGivGC/YKDZntcAWbLpqMU5fzunLOX05py/n9OWcvpzTl3P6ck5fzunLOX05py/n9OWMvhyzNyopOY55UqG/K1/5
# DATA 8B59vaV/FaE5BpufvPKWOv43MCchcViPlcxYk60fRuM9Tp2V1YQ/M618Qv+b3pvjNklW/aAE2NQ3FofR6Q5owu3xCZ41id8qpsLJ
# DATA WI+m7BGM3JnjQXQH7TcftHcH7F/gA/YXZT98Zg7eZ4Gt7WyITPLGp1mn5KEIWYBgeUTft3EhPt1z+s/ZidXz2HeyQOV1cCMWWAiu
# DATA mBixyONwDiviPSXQw2QIVKvUh1JOzFALfbBANIZ3MHhHC4iC9ULWBgss1m/wHtBkHX7ae5uuxiC51+yHQhPFEg2KXYHsNtYEznKi
# DATA nE1dkTeg+vlMOc6h98Qg8DRsLnw4k2mFYpkush5uZVIqdDlEr23xC2bdvh+Tpxup0+qy+VWTb78fgG7R0PQn4UmQ4EC9IhQ9CcZy
# DATA ND9QBuqNURDWSeAAehQkQkwhmc+fh54HTJL6g8UcRTKHoIsc5at51LVsVBum0hKsYsMDBDZhePgyCANDpR6kzNKgiLUClqfh0+rR
# DATA fEv23oHqzQUyh1HEZMwi0tCGBALMlBo/SJSAQTxOlR6jUdPhZJIH3glGIc4vTttvyeQH8po1lfgSnVi3U3EY2WHkIkYuWJWjpXK0
# DATA VJdBxxvR+LXRVX0v4j7AICFQRE+awYZq7IHFXXXDnIg3IQ4swR0WwQF6TELUHFgqt8sD68fM6GQuZAq3jep5EsH1qgDZHVSCJeoE
# DATA yV4TYOJLHBLCy8/JsH7eZNhcyDLcXJ9hyaPKcq2Y5ermPHNozDZdmNYev/iWRKb2z63mvAqz/p7l2V+b5+Zls6wDZnTDe+tjbufk
# DATA OEvAZNq6ZNX12mxbuVbmozPdzOV5oyDy64toPLA8GkaL51cX+T1xw+LdgxkfveEFbD2XMsLJPHrxKRHFDiXFH9FDIfS47nnD8IRD
# DATA 2hw4npuIKniw1hDJHyVMVGf8/zQ81ppXhgLsh2pc10MhBNcCyKJj/ywD8or3N4QUBjzvoZHRGmYJ9g+wM0hY17RGpoSyZSDlzkIl
# DATA kjcz9MCUjqYZogMXzTdN2V5gEG57VwfCHQhfCVSvoC2Hwx0O3warnx3aWOXsdDfgGBj6gs0CD7kd8lWmFx5nrk5RlJYyFlN2NYbg
# DATA FHyd2FsFr4PEZ0LZCfeqgojoc0MRREkXkcjMyGGQTZyrl1ZPzl7KHRsU+D0YhZ5FkHceOP3kXfSTpxxDxRMSTd18p4STZQqBT1uU
# DATA k3VY0Qr+QcX22VdQzmrjgjKSH22WkNT1KiKS93KRe4S0yWQgSpuEaKaCYGoSHlGNmfgsx2FFEov+M8TcWbHPkkWmfCPdNp1HNGGW
# DATA FQieK1e8N4IkWYKUNZ7mw+NJwJqNjFrnyVJFiZmUFXsgE8kYYubxVMfJ1eTB7qTZ6o/uItnqktkDKV5+S/FN/WoWRbrAm325YwbQ
# DATA ODUzkSfSCs1M+YLN/NbmZtadQjWzCfpnSzKy14JHDN3Q72KIBcgJRJM1IcSuVzlSS7JeuACEKZqXXiTxdByfjJdCCZ0wszEGV/gi
# DATA s9RDbc4b+DBAjsyo+ERNuL1oN9aIuVHmgu344RYx42y80j1WpEcURXISQouVXM50oMjAuSW1EljWTwdRQLPACQPUYThfkj9doI4j
# DATA FbwKdE9WcmNmMs+LLuRdM3201CzhkPN9iBkpx9w4AoYFwkgE1564b24r6I2166XH4Ps7j8FksHO6RdR1Q2/K2tvpg+XK+Ku1baRZ
# DATA gWqEaJpBxiicROmMua+9d3nEDDhKMA6SI9BKg5lxmmqd+pM4kfFV+ooMrsMAEskIC1xJv1xfqmd/WP3+zsOq8l2Er0Cvj6IGylEN
# DATA Aq1gbbqkrHtjuIw1WBQcimgLn44DOQ6aUulbR0dThHpkIqoRJgIrTA0O0JnMEuarp1FXmpnzcRV9b4eCPRdD65sXGlo1rTuAySAJ
# DATA TtBBeHfCOBpaC9UquKbvUOghDLAtlCoHtPeCd2w8gxkNN5aGPP3FvOJxyM+sZavtAf0kmKHO+Uio3k+hI2RP1q5bS3ipFr1ZAe8n
# DATA itC++DHFTAKzH5K3j/ppXgLzy7PPT784/ePpV2e/pM8/g54lZCv/SH9+Bh3Ls8/1xXWymN+c/oH+/+Xp12f/wHKXZ3/Hoph/FElM
# DATA Tvp3dOWXrJ/5NStneme/OPt7CGie/YLVMSnt0z+c/SMl8Qv6+2t6J6WAm35GP/yefqZ7/pVe8tXpn85+5WQyn4tAKbalYbhSw6Ky
# DATA PE46PZBYFLuwHk0PSvz9CJvdEUXtQ7JOCbUcBxy5CswUwcRcAw9RuP6o4r31cDYGfKHBFI2FXCtAk7EDb9XPfGNM/kt6IvLnFDTt
# DATA GKoeM25aQXOlUa5PQ5ON0tyFrYW8pq4igCuKm2TaUWxuv89fPZB2LcYgCbtKAc0olawgeig7G0Oc+Q2gH7QM5049c5e2uwblTF4l
# DATA 5dXyaIKpLlIzBqCGp3nIR9T6sGM+1u+9FwbpQi3fUo0tIArF6gpoORorTew5ZZ0hbx6NQxWyTjheTgBpsBivymnuZpKbkU6xrz0t
# DATA Rc3dyuEkNR0uuA5coLU2LwMHXorl1BuDAlePBHYCAhfCATcHA8QuC7Vgy20+a33qOnQ4C8XnQiNMzdqFJjNF8U3NUJxVzjGCGGOl
# DATA x2kfpOHa4qVnw/yXCfDpt6EyJJaj5SvTB+G8j7j3rnKcmce3EANlLs3c/0RwwgD78sAaBYYayq8nKfLJmhwe4IVvyls8KKs4Pvp5
# DATA mvI+Mo/3cAkW0UFF8koorsSjlFonb5TgsFVgltGc9KaT3nTSm9civbmTr9lpCnQR0HyTU4DLzACuagLgpDed9KaT3nTSm05600lv
# DATA OulNJ73ppDed9KaT3nTSm05600lvOulNJ73ppDed9KaT3nTSm05600lvOulNJ73ppDed9KaT3nTSm8+M9Ga92Ri0/MtKb7aG7WHn
# DATA OZLeLCw+7yS+SalH5Ba9vtCMdbku+0tRN+xmFes3hIeKf/Fbef3C7mAYdlZrGZqAfn1U85uflTtes+b5Na9W7fKferPcaXiEj8vd
# DATA erlZbnfLNb/l+d1y2/dqbfpSzzdGq9NpdkN5Rz7PfsPP8kzvy/Lc8rMsi7KoZRjNeitclbJsd71asz3qdMblWpWy1/6sS5lt1cs+
# DATA /dDqlGu1TrldbjbLtUa3YC21sB/WCpqHvVYwDPx1moeNdUVpSO77KsdtS4SxYRUlb+ODTr/fW6PIWOt4db/zWadVblBJ6l2vSmXq
# DATA eDW/+lmZ2qLeoBLWvIK0YhC2G621eWt22lneKGGrmruWZVTzapG1Rr/RuoRSI3c9rdQovdhSaqS89Lu7KDXmrkCp0Q874cBSagxa
# DATA g/YgU2psD/xBYCk11pr9Tv3alRqxt728DdKQw7ViXIKNzUMaydiihCjlsFaYETc63/bwL0ENj+FGloT2t9YSo/zKcHLHqL9v5W/t
# DATA XIJTBKGwHfOv4m6eg2hoemgB8FwoVLX7xYQVJfyViUIW6qRJdUL/1uXf3GpVo2lkI9vNb69VeBSwSGWWOV+2XGotYK2XcNwo1Xiu
# DATA MWg8ud4KpFJ8u/l2TqfQNDyLLUyGnA6k04F0OpBOB9LpQDodSKcD6XQgnQ6k04F0OpBOB9LpQA4DdO47tbLoKcqmY4g/EprRko/3
# DATA 9Xn3k1DFM1nucU/JReICnpCkYKpvY6PfXo0lGfsT0X7MJaLmqlYqcuX8ZIREFuTJ6ji9HLX3ZlHYD/VpRJyRQ/ywh/bI60BmJ2/c
# DATA 6XB3Onzn0+HFI1ruoLg7KL6dd/uZOUB+P3ooXahE/mm6xJJ/JIcsbeEbc+TRIk1FlxnLoU48+2D11DOOgvLIq85OD5GKnMxMg3F4
# DATA Qfpsw2opoUfu4nRzPEFo1D7n7Zizd2HO5h0lbIr4sPk+jJe47Uf0dwtnNjnFucgffiAfnwe+bFMHFySJfH0zSaSqTSGIfB2nOIc4
# DATA 1g2nlPFBYrOMR8idTAXnwXE6H7qsNOVZgsBzHA3lBHM8ZxWIlF0TQlBIxhuGZEdjACKasMRy8JhLohVRnoQ787JV8saOVfKW5gQl
# DATA n6wr5PVgDF4B5url7FJn4gvmzLUs4TCtqDdEdJmeRk3xAgnP66A5R64Zf6gLEvqL5GQ+EpteRcXofnDBevnR5nqRHqUsZTFgZJLZ
# DATA yDRIaE7qTWlO62GcYWFQULdiQQI0A5n4DxANm1Q4FYUyEBKkrCNCn2cY74+XGtw8RRv5rzvayAfxgjksfrI4yupDs03PNPt0PBli
# DATA 0whkGmgQmGF6hQ7BakZKxmhAUIOcWZ8qbjyKFzjxVvE+woSAuRWYKUFw3dE4+Kkh6nhC9tlsKLxg/XywhXtWD6pSQzS/9mb6ktTQ
# DATA B0l8DBugMtPs5ig00rG8SY6MJlj0wcJxb+otpiiuHmFAEMyCqJBlGoN5H1TRvLj8FPvNhzv2GzZqxdxiSdYyI8MkXoB9fAGmirGA
# DATA h4TPyCLeD1WswUCPLGBajmQoZVhmE/EGYi40Xhfr42apbF8WhoYMZrtJuJuE7zwJdzPuF3zGvXEy/UxTtvE+FrOjRVRZeVfL3dvU
# DATA oYstrPdforhmW11HtlJam0PlQjDmb0X6s5V9kWIw/Rg7h+Rly2lf50SdNL77g5VtlXqSv8ouZz3GX7g0Of8+zil7QXyCtV6YcWxA
# DATA 5kkTeB1fyB7io9Psbp5R3rrnic5pR2Jbz2ypEvPNAQezgWoLUPvP3/yThhH8ypEvVHaCIL15OB7z1EUJTQij1/eAP1PvSFBWMGe1
# DATA iAFY2GjGMlpMerq5Ai8ZLeejiUKzDFh5bnAUyc+C/JiMDNNmkJpZnF8e73kESZeiRi5RbSVhRjhn2AD1CrTIDGXSFSdBssKpm29Q
# DATA FjUywJEVq15CWi0rGYfaHGrbGbWt2JtbO3FrJ5dAbBvB4XWS77JA01Dx6DOZO+qaF+JzHLxPnxB+GxDAOT/PXmtZWToRrMjYcpC7
# DATA llvTkKV+uvw2jb989puveHv9yXlC9/pRM5yZC2aFQQ6IFCXja3mhe1syvlqpbV5/URsK7MzKpV1yax422c2umPx2rzK7auMF/f6e
# DATA 5v+dx/OcSex9+7xsm0RMtrMr51Rz1cp3fWu2FXw1C2ayK5VXucTkQ97iYbpCaklEwcLu3pYzwSrPanuyHVTLLsn4E4lU1Yx8twKx
# DATA tySJJxR/EmzFUlrZEGCzUv8wNftL0PkMuH1PgqmGqZklh09G0TjMxokIbLVz7NVJmPLWrHRQbw4z8mamB1YrnIC4snFFtr4R1C2Y
# DATA gN5p5Q2UVJ8ZDTR3MIZUa+yhUi0mdD+2B2fpMJ90P5iCO3hGBYhwTjFIZrzQy5FjSJEjXHkyCgXAZwMXSgaiaR7XeGGLQEfFU2J2
# DATA KKEhmk4XMxp6FH9wnlz6Ftf7y4KeLREunqPzHMLW4foNa3B9efZz0buCctY3p/+qpLkgzgUtri9WFbj+hW77CgJdIq11+m9WOvSJ
# DATA Bbb+QPdoka0/nf3q9H8bla7TL+jGr/hdvzv7b6zQhZMO3ulvT788/TcymmDsBLeeC/zP4N7augGpwCSGvOsE4wTbm8ExrNSagp6c
# DATA hiRm76ORcSqs3yfMGy5LF5p2u6R0Q4/Q2UdBD+OUzNaFDZttBmTnvRAzhG1iWx/TXSZDTmorB/2zkeGm1bYKrXJ9Wlui9m30n3hL
# DATA tvVW686fpNTc+sa8gV2lxFYgwlZaXEEtEEphnLzWOc115dJaHwQEOvEz5bpZLVWrVfYaVAE0RFW8D8iBGNTDChY86RoFM6wF653/
# DATA 86B3iEyKHHVqRCjQXOFDcgQ4W1DU0DrX3DbDlHzneVriWecWwOlmOfd+1e5da2Zd3Ku/HMG8G/ToV+3Qd/LnO7vzG/HmYo25otsx
# DATA umepD12HRlau4CzxkyrNdruYNOkOUrVoNsCiWQ/IPMBO4hIVNIKkD3WaiIowjqAlNR3o1w6DaIx4ZT+AVhFrC+WLBW8bmIqekIPT
# DATA C8zRNJ2hSAiRUg/ZVS0rS5k5A1J5H+WfVZp4K/qIbA7hFbrIZ8r5tDnHN6ZY4eM57IIVomaBBGDjAUtmCSxIzVlxKtH9JYG3h4iU
# DATA RYNAnWQPBRiGKfYhRukI65gBohp90V1BuaIhNiD2R+Ek8HjnO6twzdgXOSktJ6XlpLSuUUrrXB+001RnR/h8c7OAy0wCrmAO4KSz
# DATA nHSWk85y0llOOstJZznpLCed5aSznHSWk85y0llOOstJZznpLCed5aSznHSWk85y0llOOstJZznpLCed5aSznHSWk85y0lnPjHSW
# DATA 32hUm5eWzmoM28P2cySdlVt13kk4iyuW89LlihNppmotR0fRqnXyFV7vdjfXeLXebawKOXV9lqRSSVniUu1qp9vtrROXqksi/Shh
# DATA Cir1spalLVXnfPKBuU5eTWrQrbdb655vNnd6vtvrtnrrnu80dnm+E/baQa1YCRO/Ufd8v1Umw2522bz9Sb3WLNf8msfXynKtXKvV
# DATA y7VGu9xue7VOzU6aN4wW5Lk6g86gu64GWS6sYPntrteo18jg8WqvOupWC8mZultJrnsJCSzuQloCS3qjJYFVb7V6bf8yEljVsBsG
# DATA lgSWTwm1Mwksf1AdNDIJLL/TqrW61y+BRTOhMv2+06Td98lX5uNWOU8jHk+n6PEBOaP7pDGcAp+6wDqBRIdW1iXiLcaPCiETywes
# DATA 3B0UYL+B4h0FxbMHtNcuzgPXzfl0lLDDUUJZHUSccM1iWytfiPxCgMwRPXvio4Bc9oRxg2tW7IoyXGsjPtpQ8xGGTaJdJnissoO4
# DATA sTX94u/n1FP+RS0Uh+OKua0nm583fvqc12yYwm2W9TIGvpMc1zbj3TytLxjzOptcjM+dXHIWnM6X0/lyOl9O58vpfDmdL6fz5XS+
# DATA nM6X0/lyOl9O5+sl0/mCLagT8uHg0Fb9mmPJlCsCpbsjth4vkn4IA2GrOoyGDDJVx7zbrALwzEcQK3grSWLk8U2FvNC9CPLQGJ0c
# DATA yZhsXnunAKatOQFD2BImFyVR/8K2Rm6HfdEcM4nQdxoqPnmFcY3Ac+/t7Og/4ehlumYs2D98zBj9UZYbbLUcRlOqDqVqxjSiivfh
# DATA 2Er+DQw+1F0RUi3hHOMkkDNU3Op4aw97lGl+yS+y8qcIdWmowUmo92ODT70TnFlU6JN+4wySWXPt49ROWf9Iv7y2DXdwG1L7ZOW6
# DATA k5Vs/1EuM0JGZfKgSRrVm3AaEPkQ1H/42ID5T14xiVeQN3qrufAqjVVQYaNr1NuzY5C35EZdG3z2qFheVVxjbFv7C5dzXePtlgxN
# DATA 5vB6SojxstTZnmDo/jwZ05Tvb/9WvmIzIH3d/8535Ds9SnX6yStvscTDK/uPNiBvBbppKEzn9xmx70mjOop7x6ZwKTYFx6LwYrMo
# DATA XJTd/qmyK5gArJRIyPosJvd5AHO7+76m4eaS8kHWBagto80FeVOf3c+YBySXeGjbg/e53/I2LywKbXwqVx0CFqy+lz11CznVPIR8
# DATA NHYjwb1RYlJUCNSrt5PbP3NkE8/B4Wr+7xUrJ+RJMa5aN6HINbJWNeGiLFkfJ5GCbtGUtRoJuwHMGJYswwPCzGUpEPAJiMwmC+Fw
# DATA WHKcumQI9MUYlfGwocBLpsJob3F6gOMgYEQfD+csrpSEHEZnBS4luMVA3+OFQeYbn4YPOcarmDXO1TF6Mc7JmxQcuHPgbidwV2DK
# DATA cZxZjjPrAqhuI3S8Li6td4SwiQxbzeVVEIHNPFP2uWnGxpsguVeRBV25uui39U4MzTiubwNrukTKcJmDZTmCdarI8Zgj2iyAgLVi
# DATA 9m7fQYjpEGOafDpQFxSilm8l+cNhcXXbj2slv1T/lJyiztEGSnkVVKN3vcOf2GTzEsTmFjO2Zg+tKAD7LNlwEnu8lWSL8HBDgDd0
# DATA Dwt3rggFbySTNzGszHSeXx55THmEXkphpHUUZwtDcDaTXlNSFGb/NTgO7ssQq9jMoLCiw6DoJqoemO/tZJrnQhPWrAAiLXZITvFj
# DATA kcME6ZlIJI2XKhBqujsYroSAi54+wekudp3MOWWF/yqeaS54RMLIi/58oVSYxtEEF3mjEQirQBLHahfg7kp1VgqGkE1FbJicTS2k
# DATA tfKhU8wt9Qq/CR2qOZ+xnPNp518MhJq5GQdRHUTdCaLaWMQBVAdQtwLPp032+n6uk0zh6ObRJBNlui/LpEyAWrJUAKV03luaBhEE
# DATA izi+w9VFv6OrDGL21eDlZLbQ4IjyhS1n06Xhg9yRwZWza3IjSlBkBSB0FEBAnZX6fcj8lhg81kTr1InjNUhV9ijAwPiTUgdSSEb/
# DATA mIErc4WpJyA5H3I6Kney58YMS5u1iszGBxb9kc95XGndYYZE+6kVyIidA/COGBjlvmgbwkSP1LHkzXdZPLYi42i+bkk5TKMjLvub
# DATA /GkLds1rg8tOAhuwKDXzTbAx18bYXS2d9RIC7Lo2LijA/ujxZgV2qVhRYMckLtQa6Spov9RK7B9hyyiVPFmkst2LLXDK3KmKSBdz
# DATA IChz6hXoCJswAmyg8HoLArqKMTXqV7w3IyZYXTDRrjeJUp49yl4XbFdiFVHeBCLXuLfyyrAoMUCCiF6XKH22J5a2L1jQBSv4P//h
# DATA D5trOGeNUtFM6ZqEQvyLuGrUj+ZG8p5/ydSXmPuWQLVwqcYzfep+TtaWMI8vDq/OI8Hn94Z8KJzmBpNedLSA7qMK/Zb0cCdSUaL+
# DATA GBDYZwrfaMC/yYT9Kmr0krY6SXez1feDiZgCqKyzqhNrwRQHDLayz1dYbcFTPQ7nkMSS3U3maY9lPDB6sdDHEtKyotY1BTMgOgSh
# DATA P8oOjZ7UFGqDgukgT9/8/vpCxidaZ5x7KsVni3AR6vp7FzM4TNpoAp0xMZ8EEQdz+II6bh5CAPpN6ZC8JiGGk2aGygmj6oc4WsD1
# DATA SRU4RQiJE5rLU5DpDaGiSK4SjXYlpmeG9gtW5DtbbE85CanD4gqlN0+CY/KbJ1QGXZkfqqMEI0WQHYhZJoRhwkGqQAGNctM5C8ch
# DATA LeASmZ9QR56akUGNqhMaNVKeS0ageLSWVTNxuXmk6NxDmv9qFm5gv6darx/tWq8fsQKftVyF841Z71bLYUl4hP3gckCECpIqlwFv
# DATA k7HXG8rzlGMVGTIMh0OuYXscCHopk1fTDI3DO3KPMmeMpoL6Igy2P5HdrIUKzYME2bNogwRzRaqHcK3eXagndhxsUbv+aCDqj2Lw
# DATA ZwWIl1JL6oZ4KRbebBk9aonQVtD759Nvzv7u9MvT/336p7NfQ/fu7GeQxKP/fnP627NfiTTe706/OPv89Cv8Pf3T6Vdnv15V1LPT
# DATA Ya28n7EaH5795uyXeOr0a7rIensivUd//+jRLV+e/QM99+ezn0NODznoJeFJ2UjvfX32C/r7a/zMint/dNJ6z0O0RizN1puXKeeD
# DATA CL10KtuCodjwQxObEeZ7wDFCDAMw/TBSkPUN/P5AbydJwn40U5grXWA84t4+iZmsf6uS3huSL6sDOTE9O0qD2rlpHb3VNrk+KT0x
# DATA nWwl8UMxJaE8Kd6MkchacwxPrkUtm3dUz9ShC6oKmTDibZNwunB6eju02ZVL6gms57Gchx5EmSVu1iMAoUc3wfM8jH2UDUtkrvGJ
# DATA EvXRCufMsybSv3zoAI0WTSY4owMxIWpsI0Z8IfvbIgNc7FRPS2Lv/EI4jT3n55/Qz2tJvUu595dkAeZGXPs1ePadHPtF/PrNuHUx
# DATA yWINWNJ6T7PrXIeSXrGoelFEQqoB000WPGJqu0Tkf8UnlkQUSxZnZY1VmCyOw3k842fClA+0xwSX5qN4kO4ik/ch6lCWsYo5oupF
# DATA hIA37lLxJxE2mMSEyrBnSxx9Zi70ziBdJBAGC5hglCqZ4/klHbZPQvQfLtGSW0Z4cEQJEIEVVqrTxpAGY5H76iNYrfXMnBqeU8Nz
# DATA anjXqIa3i/fYaa6yK9i9Udx+Gdh+FajdqeI5VTyniudU8ZwqnlPFc6p4ThXPqeI5VTyniudU8ZwqnlPFc6p4ThXPqeI5VTyniudU
# DATA 8ZwqnlPFc6p4ThXPqeI5VTyniudU8Z4ZVbxmy+/V25dVxRsOu+HgOVLFK6487ySMl1N9q3ct1bh6tW5U32rtdl43btjvdFXdUAYj
# DATA 8qwmiXqWRKNRzdrGF7U9OTzld3PptRt+v95faSi/WfN83x/57epxrdH4rNzyurVyrd70uj79qZY7+FLu+mtablWar+lTas3qqNH6
# DATA rN322rVyg+yg1jhHdc4ktiIT57fXVkDHUu6jzFvGWW9mFVDPvfdbjb7fqldXslxvVb1as/ZZmcraIGspt2uTZoPy/lnZ7+orly5A
# DATA zb+E0B33Ci10Jx3MErprN+r1RmMHobvBsJUXugsG3X4jE7prt5rdVtMI3Q3a/WrPErpr1+q1RvsGhO7Qpcrb8YbH7sW6tagP972Q
# DATA RoEoKEnChcW8Fam4Oi+YZctl+aQVblkJUukaWglEFuL9dlrrIvAXcqoex96qDJzUM2oJbG3RTVh1NZMGlucl5FTaIl23fqtAUdFu
# DATA VWZtbc0Yx6dXv6rb1OB2sILrgiJO2s1JuzlpNyft5qTdnLSbk3Zz0m5O2s1JuzlpNyft9pJJu9liblJsPrB1R4TUBjjl9sr+d+Ub
# DATA LzmyLJeSPIvnwVjuR4969b1g/v+z97ZNbhxXvqdf61PUzISD3SYAogAUHkQ1dSlaTzOSzEvS1t61tI4CUGiUCKAgFNDNtqwI2b5z
# DATA ZybGsY7YnYiNuHF3JzZ2I/bNvtDYo2tZtjQv9gt0f4X5JHv+52RmZeGpgX4mmbJJAoWqrHzOkycz/79+iWeSO3xx9zblAI6j0nuU
# DATA E20MjZnZmG/fyb3jjnyjH1PuRabJW9iOt+PboXwoh8msQObfORcMP7tw5EwTxGQKaI50uEPU7hD1skPUc8d83HFqd5x62+PUa4Rv
# DATA L+uYtbQCtoOh1y6rrOaY9TUKeVwFdaGrjmermoGv3s7+rpK01c1uxA6MTABePZX1Tep7xizIsxiGMQvQBQrbwL5/WXTCFgteiyr5
# DATA q4VvZTyFFLMZ1lAMOFQt+X9KdPXzJr7mgomwX18W4aYV4crm8eVBFZQ2jgdHk66cEkn1UKbbq77nOBALMfStGDbtCOajt5L38EC1
# DATA qMiIBj2/uIcHbOXxMMYAL0xO9IHkd3tQ2UQfwsfwUx7o0PZSMkvGBfZpUisdwOs/OPKgpIlKFoOXJ0aReOuFziW1js+NUzNUIXYp
# DATA CAoQZk5fB9hJYPSokPRxcOZPcE2O0inW3XlKxRJMQ7aILREAnAZnBUZeRu3iJJknazd3bTEAmGzo/dJkGOmO6D2avRxghtRnAAa3
# DATA 7w52B6sEIdpZX3M6oOHFOVjsILHOkl1vyTq79QW3W7eFwl67PBAvmFsLwYtG3yAnCcjUn5RFtxX/oM3HSGGKrGWoXruq0HOiwHEZ
# DATA 2NQFBaSLJqcuUZNaDk/dTAlxrv4hq22aAotIvzFBWtWwzqrtmYI07+nRE6FZKnAqzU9lWyzCPKt7lJN0CT1slJgNlX2GCkYf0kgZ
# DATA SghMalLeQFHo5Lf4BmOUzEtwc5wfsdirRDmiLNYxftdM1GKeA1JURc9oGk8KrMzOsdGq7DkLTSve2/gANkgRFFkBOIKxJtoPsTC3
# DATA PtaPAV1RseZtSlFXR/xNLXHVpdktYkNJ4Nwr8JSv4B1hs6yoOqHHmCb7EVSsSp5lVCesLDr0GFSgqC+roqtfuBjjl0jAxu6TnKXp
# DATA LM1llmZunHIeU+cxPc1AvX5hSolBqpQVJ0kyZJU6bhCZPOVgIE1lqUhiSdXzgjgrCjIYQXcOzQjr00wFY8+KJ6t3ql3xMuJ2FLC3
# DATA 2EpQ6o7SJtVyI4eJnm/M2E24gMMBNjCIQLaDgm0CBROLyzatVt1p/NxMd9FfVt+vVTo5V9Xn1XdrGc+8+XHzMWJZ/m3JcfFf9eur
# DATA US66MATl8qNRRJ3JmF2LRRxZ1JYh1jf8wNu3VzIqtTJdUG7EDyNFIKMpCLbKDY4KZLdj72+b6kUPX6cYLxEy9pCkWPOQUx0p9xAw
# DATA tg7DtC9aqtpCp0uDQXoRHJwryb8nhwnnX5fGqXE+96rlfO7VmlbuPeaFGiSb+1qVSVAsBdB5ynKUIo0pd4lfeBABX4TNup46hCtC
# DATA pReQW7k2uH2GBaszzGrQkmdvU59KsXtrwlPZsUxgsnyrzNW6aiOw8m0KU4qXydhwikezKYYciJYO8hMrHjEY1kM1j2ZXioJnJmEH
# DATA 2NE4uAF5V98i7x6gCkxEViJbH8xl31y1q1bKc9lX4Kk0m6j7UhQpzVNFKRXEPmmN2I/enYSH2MqrlwZYbzZbGjhPntl9+JZZ9v7q
# DATA /MpGA4XwS56G2rrWmfQWcyqEGwF0n9ALD8jmMGY6WbhPqeENFNqpy6rDw6TLJD+vj3Vg75EIBTPTClfM8olZlUlpoKdcZ01etOiL
# DATA yDZ7MNu6plVWZ1w2MErGGcdA3kDTefgYV5XXZeT5TaphXZ1XoVet854hqqjYFsguBJouKUeM2G6Mkee6lnj7s1jxvZgbq7w3bDby
# DATA lvObivB6URwSGcarF08hMWtzvP7v469PfnX87fFXYGx97R3/6/Hvjr8+/u/HXzF666tFYNf/Tj/9y/F3YGyd/D1u8QTJdfxvx3+i
# DATA n745+eXJPxYQDoVJYX1Lv/3RO/k7/FSkO76m33/Fb/r6+Ft681cnXzAeDMguRQD7FX39IwVIPzlm1/PgUsmgfugyhzYPSPqQNIYP
# DATA lJqkxgVOZp0pq99Lh0IZFk0FvniA6V88FBektFu4UHs4fQ4OABRK+ClwGHkjKm/37CiN/CQcrMV4vYmV8W54ZGLqOF62r0V1EFcN
# DATA 8lpSKpdH8lK1MFsyeqyq5SCmeE6O5u+X2qhvfjdXSS8S5gWXoYqJaOHLzvxIx8sBvTYrugtnej2OMtBBxoKYAJKquyxD5eCS81L0
# DATA NtgLJDLCDFUwp4jh+TnC15L3TtzVs2Pq3WR6Lc4pldIFstfplXG1PbPYyq4L7XV6Khzay5kDF28OaNrX2ayAl2K15aosgMswADYa
# DATA /7cc/q9m9JeKuZALFvTrhjWqy+CALSQfUFOsDaXMeV+fsgLXQKhecRLm0/nuVG2N4C0QLBIShxPzJh0Up1wWnFCcynWwERnsCft6
# DATA 4Q/CBpwUrrdoEg4KypKjAS3uzlB8UZeLEcbahGoIryF3M8wTR1ibAmbHCMwDClRcHnBOURuHayYeFSmLGcTukXUxjUeRdlTx8hlC
# DATA xzI0zJaC2Cz0YrFDDAjKUcIcJcxRwi6PErbhkLPRHGhT0/lqpwFnmQVcxCTAkcIcKcyRwhwpzJHCHCnMkcIcKcyRwhwpzJHCHCnM
# DATA kcIcKcyRwhwpzJHCHCnMkcIcKcyRwhwpzJHCHCnMkcIcKcyRwhwp7MaQwmrtapd/PhMprNELeu3niBS2sPS8ESrMzhc/8Kp+sx/U
# DATA W3O0qTr1js1oGW2q2pQc4jKSMqixIqWQsnw/p9QzX3YV3y68ei7/zTtzoQct/xJDb9WzwGutXOCSqixwv1q3IWC5wFu9Zrvdmw+8
# DATA HrQuPPQc6K0mLDaBlPn1DPQWNHMBREEYNqsLzYIe93y/eVALBpWm5zdOIZCtrhONMwDIuLFpAJm02xyALAhb9Q0AZLkrAJAF3U6v
# DATA nAHI6p0gapYNgKzT61S6kQUgC2qdVuvSAWS6ga6FT5X8QFPIcveb0VEvEASb0MbyQWjeWNaP65xacGRaj7axKLPkmU2XBUp1ZYFU
# DATA bMdDpbRkTdhngyj35pxHQSwDPMfzF+NN8gOyE2BSLfFIVoxHUjJlfpllyUJfsPCCyl0916Le28/skrnoN9meW8ZFa7VaeRoaVplX
# DATA U8py5VaYK4s11k7+xjnfg3EfOgyZw5A5DJnDkDkMmcOQOQyZw5A5DJnDkDkMmcOQvWQYMtQFCqU7iAoRLxN198oFdrrzpzGZ3VG6
# DATA 99OPC3CoHkR7bMEW0NE+xE97qJJ3TYXm02WwjiY7u5/FvR15aPczHTS1UJgg4agTlUZkoe4W1avu2sHfZVVnfXBjR6K3exddwUe3
# DATA nmTH2LqCE/vcmuNgH6F+v5Qijn2seS/ST09RUlnJgybGkx3VW0GfWNJPCRh1b++N1e799Acw7O5S+hD4a/Tb7mf89N74Lp/JoDjR
# DATA j3/B1ygeS1OTS7DJ+rsmw+9KrcOEnht9VsMoz99S+s6U9woJp0/+GOVn7wkOSeXPX04o+kzwoPyIE8k+seXvfr76dUx660TxYGeH
# DATA klpEmnfvsGkLyJvKEooJJdnUC2pInPoSu3F3P8sqjHVZ4m7fRxlnc/GyGqRiiVyVHFJjwe5nWYah6FCcMWVj/Joi57GkG9IZ376t
# DATA by6NZ2SafKZi/qrciVN2dF+BI0IT6w9x6u7fv/gndaYR2Lz4tr9LXQxFYiH4or+7Jmwcj7TDfoTjkrz8sRj651ld+FzVEZ5M6ja5
# DATA WJXVA3dztf+u1LM9zGB11bNuKFSCcr5FTWYjkRIWQh9XB25ldOH1dQZu1ubVUxOcIT3tKS5fu7uwan6WA3P9zLom8Qgqq1l7UIlC
# DATA VHSSzBxwSbT4DEo8oPmQ6VN1DTSPyVixm4s0BXsYj2i6uCxQrKTRQ9FcJjlmjNOZOKPOhNOXePH1JbYlydwE3QleWcn569fjZN7H
# DATA IXgQOSC+qg9Oh/t41TQZJhOama1lytxE0Yrn5wj3ZZBmFjU2Lho1s0zE5IysGS+3RCRVmlfY7vllLQ0smE0jJ0YvU7dAwFPqSSby
# DATA YQu9PyWrrCCuJ9GyR+SN5S2reckYs0jA9YT10J9Npiz1Fav3jmnkH4l+QqKkPoyI/Rqhj9OUR1+gI/q5huNMKGdCbWhCzfWvTrTL
# DATA iXZZw+9K4+smiHm9MYvB1MrLVhkpr7dFF8puShh5xlGChnbYT3IjlCAE9ABW8u5DxAZFx5o6ocyFFXwsekrNMRzEPSjeQHQbzgeR
# DATA kBpFUVdjxrblp5iIKuCDktOGtHphiZKWg6dsAk8ZJlJ0rHevPq8DokzYjSYS+PJ59d3Y7SPc7Af8afWd2txRfCH+/DygU+zc21Il
# DATA vwnDcbVOflYWOZYFe/W0OD7PirKRDePXJJnt97PG8AnD3lnCQ+OSZiMyHlmLKtswjfZ8kMSsbdVh89DTJ+hhNc5YbG7M8r0wNikO
# DATA +9H0IigD58i/YLv8+2GUPvXY2W6hBaCNq+BOJr0sGSeu8JR5hrbpcBgOnlJeaflADg+3zQbAdDOq0YtGXAYs3oZTEF53NtHiujRI
# DATA XQzTImuG28IZKuvzLWvVkm9v0Bgv+/6YqTOLTe1TthXVuShaKWSI1aMRWBaSlyxNJ4sJqaJ3Rem05P0NAzGiTn8UfzqLjIIiVVKa
# DATA 0IGVMO1j2tEPuSYiX6eq4l5Abmbd1LZ5eUod1L2e5OSHVHdYBVFLNRsMqckkSiNXIbZQFWrUIOHJwu08hRTknCmrci9k2UWF/BtE
# DATA apLJ2a405Iyody8/DF9XC65v14LfCAdsR6ipQmSzaGAccIakszEmYJTAcNI+UnODjugsyk7nkscrNchdliOfKLYb5VoviiCiiKkW
# DATA WRRROo46MRNhRf1ycsR6hmYSPooOLyIH7bFv2wpYXp+F2VCqYCuoXBNzUVNwado15K4Nnb0i9ZhpWCcElYcy6pAMbJjq2EHh9cki
# DATA RP1ClrEKKAsfUqWGDuQBtoqpPTY3FqryArk2siCcX8P5NTb0a+RrmnNrOLfGGdeEVrpALk2jXFXZHP0VpjhVc+PduHZWxjrvBjMZ
# DATA V3LseaM3L3Ng97c6uaivmUkv72qwR05zRc96OZey85HYGULfkl5PTIOwK3ZBziHBu1roZ7aRTK+zo7an7Cq/iG7hI97Qj1dIpNTT
# DATA pmfU3808vyrHNzEMTMi4J+OFz9zh4jB8JneU5ZxcNOajeat9J7xJhlNilenGUVVPm6jq7yaqlVOj6jc3jqps+0Fk+dNpcdO3Z7Ez
# DATA V0z8asui51vRq6yJnVoVNP4sORfA0z/w9u7wPsUhmdhyI5sfk+G910RaIctCHAux62B2KVfnxjS4T+U47h0JIqvIxjdjtQ9zaYUD
# DATA R0wimgx2LVM7p/D/n8g27egJKk3MexglDUhHpgyHIQ3vgO2M6VEy0DADU1SgbBargZSKTqgmW0JJNXt/LaQlhuRkUGSYJe/Yord0
# DATA wcNMhCYKL0rB68Y//3mMIYXdK6NZCkH+9Ihs32SYZl5UO2b9aDA+ZeF4rlSzxWPbr5otA0v+y54tevwhPmQlfqbAZCuXNMpoalUf
# DATA sWG5xF4Oq9xiHc4mZBOTSWfTDv8bwwu/Am0wzyA8+Q3+XqQd/tfjL5lH+Kfj745/753855NfH397/M3Jf6Env6NPilvIjEMQCyVw
# DATA DtljIOKXwCiefEE3/O7kH+ihb3Dbd8f/SuHoJ39//B1wiV8zBpGCdMzD52GGYapXNrHgCg/iCXKUnikofyV3OBqJwcJJhu4sESaL
# DATA 6CGVotAIYFgZggf1pNroGcdRh2bj6+CGj/Q2BhoAGK3m0IbWZEIX2FXDDRdK5fLQhqqO6NvA2dDEHf5l4X5sX7E63MdJT+1puXC0
# DATA IUcgBzaMU67sDmu4WbFdONbwzWfjAXqZUDtDhkl3NghBXk+mrNlT8j5E3899V7bPixe/sDGenjX7nygOsyH3lKlsg4ILJZmGei0r
# DATA HAk6ZgFoeHoVXG21zLes68IZnp4GhzN0I/05RnrNLTzLAP9yeAqvbHC/+LF9o6F9y5H9agZ2qZZzeWAxC6+r5VwGnHAulVgBAAlI
# DATA cf7ijpVYfc5xPkGhuDQVVA60Nb2JOkXx8OZr2VasJbphJY3YKzqfbxsSCY2XNYtdOk06vOLI47FGxTE/jmtJl+bao9REP5pNEi8c
# DATA Mv6Nh/yIzIa4E2NpPGcT5CyA6BkOFiPwbgRvlNpRrdYKyXqg4nw/ClNEiG27zhSuGDES2asjlDpZW1dF3Z4dSf1ytEJHK3S0wsui
# DATA FW441Gw0tdnUMr5KG/8sJv5FWPiOVehYhY5V6FiFjlXoWIWOVehYhY5V6FiFjlXoWIWOVehYhY5V6FiFjlXoWIWOVehYhY5V6FiF
# DATA jlXoWIWOVehYhY5V6FiFN4ZVGPi1WtA5I6sw6vb8qPEcsQrnFp63JhUGvlf1ywfFVutTv1GsNrxGQH/3q0Hl01rLq3j1ildtHLRa
# DATA uVzq+O1qpzePsaOw6ksxdrUFsqGc9BOAXysP8Auq/hzBr9bMylqOrWUEv6gZhZ1FcKLFB2wGueAr1VY++FZ1ZegmmbnQa+VgTejB
# DATA mUK3S6Tpe7Va46DWGlLXWqy1DmqtjXPaX4QRNnwv8Bv9ehDMhdIJOu12ZymKcnvsoLQbjR2UJmhhB+vdoNnonoodDHvtXj2HHezS
# DATA 392KhR3s1oNGYLCD7U6n1q5Z2MFKUGtWLx07aLapQfh/f6P5+hpun9i33oJdpM3xubeZgVJNvd6OqLuJw4LEbynAMFArcZUFWh8W
# DATA FhdeMOd2t41GXSD5eTeZe54PO8Cryx87TLZON86hQJtOyBQxcvNB3QvnDRULG5iPrL25QI/oatmrvMzbK4sp+aRV4Pvkv9Qfe8a9
# DATA njg4l62F+TxZY7asTTLbEw446ICDDjjogIMOOOiAgw446ICDDjjogIMOOOiAgy8ZcNDmu0myxYshpDQ+Ko7o7/6gWb5dKRdoZql+
# DATA OuQi3JUpm8Z8vSmHZPigGxrZbf4VXLrOEAFH3v/3v3mtMr51o2hc+oj+G4G2RuHe2yu//tGtD1lLnc/R8UINAqEfJYgST3kowhKW
# DATA OXyDuHjtI9zLdLywnSLEXfMUPvG73rWPsknqvCidwo8cver9+6/+X0RmIe071Ur5tlxlcU90DQhSo8wcQsyd7T7tbLc70/2in+ne
# DATA lhR2E856z7nY1mPC3kPTME+UvPdR7W1tl6VwsGs9Hf78HI28DArY/GH2i2aALUoCnJUAlvfX6rP67zG1SyqCvKYXGV2bH8L1GHrd
# DATA hH5ID/mM9kM4IVG1WAqoH8aTkvc4nrL7SQu+SwUU4fLZWI4nq8LNHd8PMymjMUQbkx6fRc5Ec+YUbhbK+WkEUzk0cjuwia5e6eaa
# DATA TsFaLcgZQ84YmjeGFnpUJ3rjRG9OM6NuhhjOQ6mvTLToJgZ/8UnSNoo4j4x2AzXDeH+kyF9KQ03hIyc0LHQgbtHDzaIkkYbAr8I9
# DATA qvE4vCGf5TtEhwZuyIGt3bJEM2Vj8NcTqM7AP5Yp2dg8GPZdiGqHw31thvuipECfRCV9yq1mNeyL3Y4iC80fV9/L23O5Z3nCn54H
# DATA eJeVF1tyVx6v4SfpXBXiygO0Cipdsa0EuPLkMBGxpmQGwZgQciwCWRmipWiJRNTwkL1QIssk5iGNawfwIv8c8iyTYV69SFSKyPZL
# DATA svEuhCAM1Y5QNOp7bCjrM6fSaNTsYLmw86IAtFl4E5skS6DJMS3lgLEBC8qcMfSAJQh9Pv7VmUvu0cYl90gOmIuVrovuPdgi6AhD
# DATA ZgNQcewr9e+USV/RmNVxFEsojw5D8bGkj6h9UxHIJPW+5jPCY6j2RXFvOoimCiwwUXFJx8n0/EWWS9nVlVnWm2xZZj9aRytT/ZKU
# DATA 2Y8gQIR8bCcUIRsQxdJEeh1FC5rtCyOLcpc6cVxMemSNGJ5WLzoUzSk9uE1FEh53yuIOl/Qh09+YuWIaHZd+e5Yenb+08ml6Dorr
# DATA g42L64MQ4HZezKC+PuNRpX3R0jeNgXq9ffjDn0ZHYu23Qyhoef1kKA0Lk4MRh8YadSOPCmoCWhhQOeBVsQO+Fz8TfBxDE7LCnBd+
# DATA O3+h5VN2ZYWWjcJbltmT1WWmx3PVK4pyIK5l5SX+COzDxzBATSgVVuBAHDEsj9xR4wR747z7XL49xndRJwQRMox7Ynni2JQ3nvHh
# DATA ORZPGAHtcgH9Xhb3m18ilU1L5INIKddh+JiqnxThUs4HRXqAkeYk1oYI9SUeH+9CCzgSQUIBA6pWw/0bz6wRAMxuHsriVBspKF3R
# DATA v7uANrOYkDMV09US5s6FMXkZ/GxWEM7R5hxt8442u0o5H5vzsZ1xsXGlT+6SBKdlSi4zPYyAqNywMY2L7RqhBpdEnst5svTeE9j7
# DATA vMkay09N3jfDM2H1+ymgsywU011ZlzJq3Gmos/qGHLZD7S0z4C6eF6hdezud4amAOwkgA9yp7xbgbik2zpfLGhxX3hhyJ7t54C7E
# DATA B2GMCQUZKsWcV3MORPVA5j3UISz47Bplxn5hW7t3iIVM3l/UKK/28vk+P/IkeoaeqGs9Rb+seazGj71Ddx/Zz9TKa9yEKxF12jTF
# DATA blqy1KbPL6TOdt0d9ikU7xOyPEfRUcmWfFa6ztIJwCF0mHg+t7RwomBxesPamKZJynTHqjN1FhQnTK944KagjTteHBrct4jHXrn7
# DATA tbo2v1htO/MYcEkFVq2Uud5ZLZz6qJmGX6o9uZ18TYXetJJhp1C0CnuBLPxn0vWNKI4DmSqyavZ4NgHoXRa2k5T1Uy2B7A0gci+I
# DATA 8Zwh5KgXiTqTsDe1EHLv62vFk789/u7klye/AkTu+PeL6Lh/Xop/oy9f0VO/Pvni5Je47NE/X9HF3/HfXwIcR1e+Of7y5O8MEu7r
# DATA 46+UQjoUvsbQTqUh22Hibrypz5Z56Jk64/11eBB6b3ZjOYslovdqXwnPfnuTOBp1qQPhb4fJZNA11j8837Ox+E7hShDX2eCI6boJ
# DATA XNpCEWWnQbZAoXoePBU9o4bWXYuQewMCGqw14fHfwpNwHLlsRmA6havmyC0vmsuDyfUpOkwuyODUXF/19dNgcg9CkQS/DKAcb74i
# DATA 25H+pTFBXFcYzdFgHFBus6K7cKCc5FnIZs4InZvMq8x0Shs2ajI1lA6KLBddUXiBj4Y39Ltsbe/PQmoU04j6th/G6dMCrB96+sHD
# DATA H3vpOFKkDBx/p7QpVZgZ20BwLU43oM0tr6OrTZylbfCmYOeWJ8ah55z1cEnWg8bSndloeClciFdnMFySvbCRubCltXB1xoJU0mWZ
# DATA YQyFm9nQLoNiZ2UDQHNYJO5GY3CoyJQxA7XJIZ7Nr8iWTjIcztBdYwHvXcwgOuywYEmRlPKlE9kj/iRiB4V4/5BhqdpsTyM9FRlf
# DATA 78UTPkWbphsT7gDSSpVvVsPEKEMOyCKciJ9D/dqjuXLMBxx4R9D7ySc0onmcvA5lYNKblrxHOt5yQEHBwuadwAt2i5wV0Agyo2nB
# DATA JDPkB3RxIB3cp0yOO+I95rSPxF3DezmjEXN0cEIerQsgMlUlKFcd884x7xzz7hKZdxuOXmc62LXOLL/ymcZFeFTPOs9wADwHwHMA
# DATA PAfAcwA8B8BzADwHwHMAPAfAcwA8B8BzADwHwHMAPAfAcwA8B8BzADwHwHMAPAfAcwA8B8BzADwHwHMAPAfAuzEAvIpf7VYrZwfg
# DATA VZ8rAN6yFeiNKHgWL66S4ejkNFqW7405hdKgmcuuWtBqBNEcWa1SoQKorSGrWa9unfnVzUq7Uq+e/dWV+plfXW022rXu2V9drZ75
# DATA 1fVKq1prnP3VtfK1lXWtcW1lHdSurazr/rWVda5dt5pXmeG5dr3dq8+b4bl2vd2rz5vhuXa93avP3bjK11bWuXZ9tWWda9dXW9a5
# DATA dn21ZW2360pQv8oMt9v1lq8+b4bb7XrLV583w+12veWrz924ytdW1na7vuKyttv1FZe13a6vuKztdl31a1dqKrTO/OrzZrjdrrd8
# DATA 9Xkz3G7XW7763I2rfG1lbbfrKy5ru11fcVnb7fpKytp2PVTKXrVR6Qf18kEjeIe+5p0OjXY9qHWWPlarNfixan3xsRocHY1tzDE1
# DATA AbHg8n49F6TfrFYrizEJyoFXCYJ+pTysBl65XynP5UY7iIJ2YymSvXkmmno1o6mLP8eiqTfLYRTU8zR1v1X1K0GOpj7HVwdNvR21
# DATA Or2Mph5U6vVa29DUw1a7F5YzmnrNDzqV8qXT1NkZXGzzJn3j6ZTFdo1Fz7ytTXFY28/MA9HNUtyyZTe9UaPBGzSxPZOZ6Iu7Hevw
# DATA s8pr+CDYZtsy6ta2jJVAdyvU9ax1KS7ltAzMsouuEXwsoR92k8NXW/Qj/pQ9VYqfl+hVQ7jAVizBVhaCW5+HWYCe2mqq96/JspX5
# DATA dbxk94Fa69U1zCwDqL2gmae7MHeiIL+8XV4NW7dLao07fFldYyc3+9UdVN1B1R1U3UHVHVTdQdUdVN1B1R1U3UHVHVTdQdVfMqh6
# DATA ZjEq7YadXWPfUaq9R6L9kQl/3BViFXfZbCsPjhhXLqIixWHSjfYEXUEXZZstGnV2TUQmirBB9ipBUA/4KmZ5IpuW7mk2Ok+NFeJc
# DATA /YZGqQHpiBhcEFMIs+01JfB4qGAj2S91eUEy7SJkLkx8QTXntlFKaaiOdsqFem0XxhEOquzc+elH6r9X9/7qL/DvhIP5+M5+gcrV
# DATA 4rRz2XqLcHqoCux9dhCO4sEgfLVSGA9mNO1PX60WIBn3avD5TzkqPI01cflY4+kfz/b3o1TGRRYg8x7df/9Vg43vRPFgB2+4PZ89
# DATA Pyj5TabJvx2/IdD6N1j+J9PhnQtFAhABHJrkIwjNjx/HApX3SxUdJDpnxRLBqCCCF9DUE6FDfqGqM9DEm0Keb0rmsq5BoiQEyRYF
# DATA pOdMyDRk6err68wpzuC4t8KS/cxMNCCRNidPS09nlXz3LkYWOK7mNHIg9qESACUXW/KGYywDwV8W8gIdTqfO6dRto1M3J+biFOuc
# DATA Yt0SzZ/VLIubomTnjSdop6yhlY+TkbK7n5d0259BGhfCTKu02xTYYgTebNyJVdCY37EaqxarYhrtvCRdHq21IEdn7utX7j3E0ERd
# DATA i464eMO13NRPZNxWimkZ+Qo2cMKEemAAgbrBMk6RVfSnLFAvwaXQ8vVkzNdT3bsQi4XWlFKbA2LLs55knCeUrSjOEbTxKSkxjGvN
# DATA IeQjf0mPoxM9A0RNZL3QU5mHaaRapdTH6f6hsotYbi9TulVDo07/Y2NIedqQgmId8D6iVEzzYaGeqByKWcei5P0EI+fCI53+DLrF
# DATA Wn9MmSsljycNuYFW8MACQBVPbSFHFc4sCjIuodAnPTf6WMasxIgwg4rpVeYsQbouR+6rLl5yRPXq3FhMbkyTsWIbcF1JJqwmB/Wz
# DATA dDbGCI0tx9BzprrWibpW/z8NnwpcAVYh2zOYfI2PVKHqwSU8DI8yi0oGIIk9fNXek4gdmTpuDHYNLVOMQcT2kMN1K56uSza/H2/7
# DATA JKFMa2MwDLnO0bxBJ/w9eFA8y7bXqoBMg8rrBQoNlUW7KEpY2BpzybGUXNilLjw2ZBslKKcTIDJ0Gv6kJxiZoJxm3TCgM8xamTHV
# DATA mGqnTTmVDdTnDJIj9vrOQ9ZEGezFFzjLRh1noDoDdRsD1ZmjL485utLMvOHCyvYC/yLCbJCzU6XF0N/TPg9IsFWUhZo9wno9CoV1
# DATA U+WXny810dOADtZWDsHN8RaZe69RBz3fUvVxtNwmr2Z5bpOXOmoWDvjbsvayeExMWn8ngVtK3ng06ujoKPWlez9aOGXGHnyyeVYI
# DATA eVvP8hdO1xwETG+k0VrZbyibsa+Vpzl/tDHGBtty8WZllWl5YOZ1zMaWLWkYnDTYwx7V0wWD+cobmHlz1HLwzeEr5uvCG7MYNX9R
# DATA b1sqxQKx61TCx0i9uEARmURkuoRtsroV4GOuveP0qzQFTQDuV+89Hgrwm3LT0JC5ubGWb6iIyAf5WQvLgIP6Po6S8YBa6Ie87oG8
# DATA yOYfrGamiIsik5zTCc8bjtMQFVeD3oy1OI+U5iir0tPRVZM/Y+xj9qDLUzHTZIaBnRAy42QsCWYpqqtSpb0mYg8nZER2pusj9oDX
# DATA G7wUFv+Rjp66KDNptsC9EFWJ8wg5eThh1ezkcERTNvopHkIOXVfWpbF5IJO9xdi8hCLFjpvsrPizWvHzVc75mZ2f+dwG/MrpwuX5
# DATA mQ1PfJ7HYbBqNxLzdRX8Zb3ySz+8+Wws+3Z4FZxMmSiZpdrXegrPOAvG9HvWJQPwbZ4GYPY3Bhobo/9D7gYRsTzAWN+QMZbNNGGe
# DATA K6xW2fGbctyvZhCrdXiZ5vHH1fei1NlsY7/9GkbxYsp4Ld2kDt8YMaEM85234zdORUxbweTzQF808aydVizBFpxpXvVX0D+KqlzA
# DATA nhBqr5QJ6yNtHrew0/pKxps+LbrVTWPLGzmyDmxIHQP1HXNxxO4cGzU+7eY54/LdxO6+l5LFpJdp7KhuwKR+U6OSuYOYRLxmoT3T
# DATA zy+g2qwVSAc8CGcjmg9hQSCd5hnVJv1dwGnY7OI1AosyhJ59AjIzENLSy5S8+7h8EJO9Yy+SsSUUPeuo1QxP1iPUUYeeomZig0co
# DATA AJujFBvWeNbBMzYxonitQhlKkzBW9CawpMOx9NRz5Zk5UFTvmG0iyWWs5R4xSJ5FLnJW7JJHczimJRwmXmGbBzEx06qbRIKPUjM/
# DATA D5yoQ1QyygxGhnamCu9jRqHTOdkv2qzJAmbP0rgDL0+cWMjs4/928uvjP5z8I6jWx386+c3xt8dfnvzWAzubfvjX469PfrtIz/6n
# DATA 4++O/0z3/f3xtye/pbuP/0AP/xvd+8uT3xQ8+vQdPfn74+9OfgWKNoIWkvYv6e+vj79mjvYX9Mi/0C0gaf/Ro7vA6/4NBfs1Bfsl
# DATA nj7+HUXrj/wkBfE7+vtbYLlPvnB07Zs/IaROLBlGRZDlBJGluVPcV3WomQKEN+BlYF4tf6hGiFDbtAVBgrFzisy48SBSvDBFu6Le
# DATA b6Kh9swGy4zWtRTtR3iI+qDIobNz872se7hqeLZVIpdHzFa1KrVmenyBK2Y6f3c7CrPu+g36wpWxHdFYf5GobAqX2dWxHsnU1oqF
# DATA Sd1LysreoNAunJT9oJ9Apz4ExJzG1JG2XymD2e2kiJLcm1C5LewBF58vWSzUSR1Eg7uIa5+3SZF9l9peqjCV3lBvTtmm/q22YLLW
# DATA dF3s61Mj77DXblg/57Cu8dbbjeYvh+f2CkfyixzINxrHtxrGr2QUl5pokp7t9r3WpnIZgGqTRtkeuip53Hkrjw+Xc0F2UlIa9lkq
# DATA I5z2JQ09bITsy5KtrD7T9DwUMu2kfzTtD7MCs/ZChjo3FLIYQ/EmROoPEs9EV8C7mrnMsRklnrSa5XDekneff2SB7lTIxKzoLEtY
# DATA qldFQOk0GZO11VcU3GnYRobJATuxHrJUGUA25VcnTkWfQmdpB84Ix5d2fGnHl75EvvRGQ8pG85UNDd+rsd3PYrpfgOXuQNIOJO1A
# DATA 0g4k7UDSDiTtQNIOJO1A0g4k7UDSDiTtQNIOJO1A0g4k7UDSDiTtQNIOJO1A0g4k7UDSDiTtQNIOJO1A0g4kfWNA0rVKNQyCM4Kk
# DATA e9VeuRc8RyBps+K8ET3azg+4WIOgXy9XDqrV8jv0/efz+RgFrSV4q6bnN2v9oFY/aAJv1cw/1vG7ja4//9jQrwVehR6tlot+w6tU
# DATA 6YNXbRZrNa9K/6ffGsWmV6t6gGf5xWqTr1Vwe+BVW17Vx924XPZaXq1ZrPj2W3knZJ5tVe0GYb28jG21pG4EiE/jwK/MA9ra9bbf
# DATA 7iwLpbYA47MpadU8MljCtQBe9az6VvMk8ygMGu2FGFYq9fPHsOJXsxgG1QuOYat1ATFs1rMYNuoXG8Nqo3L+GFa5SVxSKdeokZw7
# DATA hrVq5fJKOfCb549hUA4ur5SDln8BMWw0L7iUtwHpySCkQXoynlkgvVYt8KutPEhvHpvHV8J5kF6v24qCDKRXD4Oo0TQgvU6j3aU5
# DATA ugHptcg6rjYvHaTH2z+L66z7UnWOT/e59dAiiy7nEvKb+VmPzgS2seCypbzHpsedYqUb7e/mQp4j9L0d0bgehwWJ+7zzu8qub1ny
# DATA Zjjf/Pq9Cpkna5uuqZW0+c7+3KqVdATj6Y1HOcvdOBZwxED7wrExrLjlElBtmQOa/XBWeMoLtojnU7UpXxooDMsr0cDyyvLtUAuv
# DATA KCHWZLNas3wyUXVjsEuYrOKg01oN3ctKuGCXyZpZxGJtU8m1qpFydq8vHJ4KoNavnEZlBbXdfNRBAB0E0EEAHQTQQQAdBNBBAB0E
# DATA 0EEAHQTQQQAdBPAlgwCiLqiJ4h5bp4UQhz4LkPCdFFiGrXxX8oNPh+1JbYm7/9MefiyittzlQEQ8Yk8Nb+orxe2n5UKlUCvUqY+M
# DATA e/M9pLptd1c/bu6+y68zFXFnVIjBfxvpbm9PPWH1ert3R2tzCQA5PWJl8VPvkVHy2d69Z/oN0pPRFWXnPlPdGf0Hep09xxjj6NjO
# DATA 7me5nLzLh4C1rcgZujuXqtHePUoQH7+EMcrzdjQ/PgeHJJTk5KfC/FHQ3CspCN4um3P5aehHt9R5P3QUWa3co1GXJWTllDHVR2Hg
# DATA PZJDx0jCmDpYxtyZhE3Z4gVy7y/U23fF8l9eNqekZJrs7w9yKSnE1M5RiyRJHOhP8f1jUwQKqJjsca3Utn/agc4jkrtb2M/99DZN
# DATA IqhiJzRkRZQxo86RFBq/ht5Wft1vll+tVst390v7dC+MxZ/ghvts1O/g1EJBBSjb0HF5V98dPRsnIwi2hYNH4XD8JMk/W/YXn71d
# DATA KtcRIUrIiIpoZx+B6S9yN5T04hGvbOJO9kDtyKdkvLMsxAYVkxTgQ8lMFkwE3HEHH277zGxMel6Ti5QTr3/5fvMu18U9ayKDki5U
# DATA y1iBEwAk3CgJ17XP1ZyElfE1glFXh8+yun9XVY3PdRvgKfAU2424CO8/2DuMRzSxKvGpcq6Xz6a/+IW6eBi1n8ZT+yfpLR7sTvs0
# DATA TntvTiZcu+VIujVOI32cRVIPfvELzAfvP6AIhYdhTLM/zj7000OMk0sq85atKBlbjUj6R2kodz/n2b6dJ1JGEue8ebF4fF1Ej0SB
# DATA B9KHcoq7HXkRTdN026R+x0xll3R1fD4uHtC0LtfpocjMYzLk7VqxpEBVKSwJEmv89IgJynqOs/Z1afUSjPjUzKFap2XjtGyWadnk
# DATA D1o7URsnarOpqM1KAfLLErt5E+suPLpCbWIU2bItWvjm+gTUrkJlXEwBuvwEH7wdFEd6ZxiPZtPoNB1r/azpnMwFI7msVMPnJaFl
# DATA b4jShK6sk7DWx3wp2nxcF4rxR+iyOL8TFs6g0uEFtL6sNHFxUgByfz5jzHqSlRPmRzZLecla8oanQGW+M58R2oOTZYW5NUs6P+jP
# DATA qVuvf5e/+bv8fDbjwcpW76ps/q5K7l38YHWrd1U3f1c19y5+sLbVu2qbv6u2ILV+L9jqXcHm7wpy7+IH61u9q775u+q5d/GDja3e
# DATA 1dj8XY0F/fd7TfMura9i2vBKdXV7+voCiKnroUKQLlqJyBptqO97KmglHJ2hqZx0YDJCYvYAbDJP0oeQWprkujwJwS941YIX8HDU
# DATA AEUrGrGQqocdBBy0AIWHhgRmRYwGquX+Uw/9K8MMLNkv423PVKVomMK8QSuCYRBEmGI1bq8HtoGU+fMvJuSgrW7qtH7q5GZKL+ZM
# DATA aVsQ67XLgvLmrmyf12UgPC35zQvmdtripUthnStxsqwhyCcPTUsVLgpkxtdgZW+AOOpzIha4oby5l+0c1MaVeC31fFlO7FDu0GQa
# DATA KppQSTKG1n2l0BpOWOQKjlEyhvA0mVVkXzH/lNdeRKx1LNN43toFHUbM03lXUwEPqILKlBt5Qk+FFA/oHQfYiShUoH2wyVh+kl7O
# DATA jBzo8mkx9O1zEWYfa0bOacdepWT69VhKuWrpjCVnLC0zlnJdlXMzv/Ru5pVG1vVrquuaT9U5ZFnpI3gARnQfb0bKNNbHEzRNyADP
# DATA NbL9Gc2P2dU8iZQG9oK8NzUXowBuKYMnaorPdWjOsZyzGhZF1M19NK7qZswjEpWu0VfGsJn0el54kMRdXv0cJXHKLvGJ1tSW7iAD
# DATA j2cJ04puJe8xDdFej0ITEfWU10nlKDEG34HEJeX9iwjkyGiBU88ya6fU6GdTMdxYRg7M764mwiHGJe99pbPtDePOJBn32QGj8HFR
# DATA 2GG3PJ6nHIBuNbqv5Z74zN0Tsq0xUmrwOlMeR1MxI9JM+nmQYCPLFDRf2YA3DhlqaHV7GqBX8u4jMynoeDxW4G0EwS65ux4WtnGV
# DATA 0duh3GWXuYczEuiLR8gdjX6XdHOqvEN6G6+Mr0neByHsGuEW7ydGdR5X2dyikoBZLAWssfNU6lLJp8kwmUySQ6XvLdWfV8l10XDV
# DATA 9yQTR9jXmcw60IBhDLr4rrJDvFnahOFuoOlUVBj4FGV5XXreYnl+9oxhgWcBkDMgi46nIBGsRbFAlSJ8gkFqykNYn0wG27CkNolJ
# DATA A5t6qZiGdHsPJ9TRFMw4KNUBOETBBOBFTyOGz6PmUTYOpZCYPE2W5T6q8gAkeorMbISBGWtKyTidT6TYU6eRgt6Qes4rV4iP5Kjk
# DATA wmzeI4xo82CT20hr9bpF7TjGMLfSq7zOiZxfKDGlsCbzMr8yv/Kcr/XltfSLNCvT+C72NbxcIo0mY2EJs4Ab0cW+jRdMHnHJmso6
# DATA RadjdcJoKRf7Vl46wb7v1Q0z/8I7s8E5ffEv7uwnQ1zS27pJMkltvuU/H3938rcAUp78I3Mnf8mEyy9Ofnv830GUPP76+KtFwOU/
# DATA M8ESeMovvONv8A/DLL85/vrkbz1GX35x8vf059dCuFQB04sYa/ktBf7V8Z81vZLBmHTbN6BcfnXyD/TbHx3C8ubP2x7LTGuSwEhi
# DATA UxiLRslsvz9lRo7ITKvhdRBPoa4hp4jNRGw20rYLmVIY9UKGt8qAzxZMKjM3YFBgFoZ8BnUtv/Ix77igvjAeeJ+QxchGlCNZZnM4
# DATA 3QtcNcZyacFcHtCS62VqzR91NRXkUf5mVFZz60NVczG8XSTNkoxVFlJQa5iy14SaxNiRLDcorQsHWd5XW6sG1DyOiofh4GlGaiKz
# DATA Grwd4H9UsmDrdkIcN6JRdgJ5NoXXCbsYIQw0ahRFZORjAZ7q5RHPDRQFCefnxwsky1Nq3mqzZFlzui6i5SmJcDxLN8afZ4zXMMuz
# DATA Du0vhWv2yob1yxnVNxrUtxnTr2BIl3q5JAfMgH6N7ecyCJdLkurRPJQ+MXsuVMukklzEssDrnCGyPe5gnEWKObnLoswbn9XDk0RA
# DATA gdI3tbFuzvENOW6jHGpvE7hlztGNKKlkGO1Pdndjq593SHNsrAGL8kEqVEDvx2lmQsnIT5Ybdnn3KGYxDAFBE8YjXlsytEtYO7G8
# DATA QHmGUWi8kHXfQkMq32o3ojFyGJPZcNiPOBahx6YJb7DrRY526WiXjnZ5ibTLTYaYjaY0G9nEV23en8W6P7dx75CXDnnpkJcOeemQ
# DATA lw556ZCXDnnpkJcOeemQlw556ZCXDnnpkJcOeemQlw556ZCXDnnpkJcOeemQlw556ZCXDnnpkJcOeXljkJeVWi0M6mdFXjajVrv3
# DATA HCEvl6w8bwu/rFW8Wr3uUb55frU88MuB5zfK79UaTa/RHFSaFa/anONa0r3tRRzm0G9VvQpldOAXm/R3y2vVi7Wg6PvFCoUf/Pz9
# DATA mk9hN4NBvVr0yw2v2fD8SqMY0C21YpVe3ypWgmK1MVcmQdRodxf5gFWKduNTPygXg7JXafpeeVqrNr3yQaP5Tq2aD6PeaXYblcUw
# DATA mjUvqJU/LVbKjWKTIlWpFX3KC4pRgJgWm41TyJomcgscPb8pr+vEE8yWOlz8dY6E1+Gi9aXmTgRUmItvN2jWarUz0PK4/mpanjQF
# DATA i5bXrgdR1d+AllfvRjlaXtToBq12RssLenXY1oaWV23XmpWMltds1Hw/unRaHlf74nrDgL37c75pKiqcvfzcCkDbBjl2miR6Eeem
# DATA 8nXR/4c/1MLvnraGsNzYWQV/s2J5OoXPhuzJg9tB9mqLkL0smC0ge9oBuTKP7JxWGaowdqr+2R6jCttpbAyYQWzFNgI9dqsFrvJq
# DATA 9l2WrwU7q9aYE6fkhCHaOficg885+JyDzzn4nIPPOficg885+JyDzzn4nIPPvUTwOU4bTiMUtc1DaXx93YDGCCLJIZYbWtqfeoY+
# DATA ht5gsHdvZ7DAd1Ip3tUd2esUzLOPZVrzUw8fdm8P8pWMa/5u6ZMkHlEAH9F/4EPdNeblR7f0sfMsLqXpM+TrR7d+uHAiXQVwG581
# DATA KeqB2aGgQ9XgJ81Wcgrh7mD1moPV7kD1S3Kgelu98Os9aM1+ycyVtogjGuS0MPeTpIuzxR77Cc0xWyZJIJA1OtvXfT77eTijyH9f
# DATA sFb7soPkF63avvxc/lL99g2OyWd+WqMfHolAHUpby06qymE0Zp5EFIU0GUYQguGjtVLV+AS8cr8xkUV0A/Pny7OT4wXIIJOtmTV2
# DATA njNCzxQe4KTXg2NaH2gW3UMELlWNXzF/+HwbEfGFaiIHcsPMOrkesZrrOM1qnncGlTOolqjRZRXKCdY4wZqz2lEr7bXLEbLhPl03
# DATA A7KkRLuCNTD6yTTZn4TjviUqfm26aRcAsKRx+YdKhsYavbbULBZjAIFcoGCxGvv1YD4Mx5w51pi/TPn2QlSLP2R5b+kbqTZCIQU9
# DATA 3yUIF78FW51fNPKiZ5SPXjq6cPlgFi1+d5TOBuFU1MuPVPIOkdAxdeI9j/q7weAyZItnrKk01dyZGWuAz7WGi31vIMrTkPjueiJC
# DATA r8c5Gv4u9l1Mf3wYTVKWYsJKFfPtRRaG2UbFMCYDfjamBhldsBp1I+tE5yxoKs4QPFhhgIjBfcES0XOsyWxaJkHmHZP0kNYK8oZH
# DATA xvyQ3sbgKDMApK2obpaDMkV5TA7s+qOa0FGmPiUDmpw4SldIS3UAWNS6UpYuFVSBWFzKewyB72jkMXhl1KGC0vJTPUU9oLwvGIWs
# DATA RPXOWtIUC09HWiuJZ0STWbsNkXwuF2YSo5okA8YXyzggGkeTGYS8PJ1pRsdLuTcjeYFZ7A6VbupmqMcXZ/phGRRuAuImIAsTkLyF
# DATA 6aYgbgqSn4KsnFhct5am4nUw06Ifjhk2HGKGYYtjp5HS3dNSkHNikYza0eqQCn0UyWTG0nmc2gKQGCsHh+AnzQQXMi/xKC12Rk2Z
# DATA +i4qhYNoidLjpmqbnNrxvbd4aTOLd/somx0xd7k9iwddo8WnIsOOxkW3sTo8agHoNXpbVvsZWIVPysJSFpD+MYNnmyusItBnVgz3
# DATA bLI4K7tXaOi2kpKHgKv3mi0EsErV59dkY4R6uXWH6Vntp15LuIfNDD+swWOMpWaj7mPbMlGO3PnbaYKqDjO8zZ9W39kZxMM2RxQf
# DATA Vt9HHXOCTVl055vyMbv3jqTt3hymXNuashpvm5oYUdYYmrnSxWZgafbqjHRmOYeTrpme8uYHmaiqfMznwxyYi3dSm+5AdhbIxHbG
# DATA t9e8p0OTjPl4m0yFcmT13qOYWU3diGFC1Fqr4iUYJul0cKTgl/gJVqKRYue1GuF1xaOpDIGRyGFil2TaT5SeaCjQcy0ey0DxkZGa
# DATA pZbL02Lt3lZSmB4sM2UdqoNaV5uB9S0y8EOaEw/Ydx9POjRdzLIQc1TqGIDisjs6NcuBp4S6hU/UFh3qyR7wKgHbxry3Emb7MGnj
# DATA Eer9IqnTVBRPU1k0UxQwLouLyC6rlWyZX621+WWanGTYjyD5Se1iPzJZBW8C35PPI4PgkowseR/SmFnwWCUvJiPsSPmfFESMunOh
# DATA xMluFXGHac48DRuMcYu6F5FVpuPZMqMaazNK9WKSTe/AjyPmfDyyahW/mirEIcUyZUdMOBmo1VPtm4ETAdvgQmjVykoXT7PxM7x/
# DATA +0eZvzDCEiD25As5F8Ax7vO4HUJSl9EVfNO1tslgizb5HkB06NOo3RUp0UWBXJnaZl+m5ibUOpWR1spbFKZHWNzTRDh6hGx+kR7m
# DATA /BRbJAXGy5qRX2cF8yub17D3EipiGiMH0RG7CbI6NqBfMgtHeXfF4UezW2qC7InLjDVkCPXw7LDSi6hqUVSsLagD40ROouooWSvi
# DATA ggKNcBJ3luZbfiCWvXX2QGyuSDbc+yDRu+C08jSbYGp3GpwiqiQVJVrnd+k0htiL4oDIWGLjaAo0r40S+78EJOYd/+H4S4+xXqB/
# DATA /fnkvxx/efzn468XMWL/z/FXx98Uj/8EANjJrwAg+zfgwk5+Sdf/9fhb+vt39Pd3x78//s47+bWEjqC/BnTsy+M/nfzm+JuTX9O/
# DATA v8WbwCKjN1MYX1IIX2ow2Z+Pv3Q0seeAAj2SlR/s4+kolfqMAj2OkjHzGxmwzkM7tT0xELsJlM/Z24iBxnJJKzFcvgt9dCaszm+g
# DATA HiQWCXl2Hq+lir0Nc4nZ7aMjhxOzfSiqI7hqmli+QC4XIxaPrDXcN3Ut1b8sssRGUxwCNH0svspIF00ukicWTgVR0A9TGk5hwZKl
# DATA m/R6Die2aaldOFPsQTjoYNUxkgWwowxQHQ55pz0vgQx4ncTrYSrhMReO5f7MKgdIusNhxJNfjCW8jhj/PGL6hteNo+kSjNiplW61
# DATA dZJrS9fHEDs1BY4j5kb3ixjdNU9s60H9pVgUuaoB/YLH840XQ7Yaza9oMJcaaedBtt3q+pvOZaDE7LSKY1jt4Ogn9BwWH/IJRQpM
# DATA LHVhYZFoTdLfBYN9ME6FqsRJm4bpU7VXBRGIRzg5hmN8Kks2Q4kBYCRD9QF4XQrW1M3ITlJtZFjvaJsA8KkEG+1gE2BtKyYDYYld
# DATA MIPuQjxdZg8oa4DBR7ADsHqVPqXATDxiOMe5NlH9GmCXNvaQzaaTWMosGXWiySh1HDHHEXMcsUvmiG000mx4AmND4/jKjPyz+R4v
# DATA wMR3NDFHE3M0MUcTczQxRxNzNDFHE3M0MUcTczQxRxNzNDFHE3M0MUcTczQxRxNzNDFHE3M0MUcTczQxRxNzNDFHE3M0MUcTuzk0
# DATA sU5QWSRdbUoT6/VqUfM5oonZy87bYsT8oOpVW41Pi9Vy0af8aVSLflAfFGvAavmf+n61GHh+reL55YrXqBQbHu7CHX4TGLB81nV7
# DATA rVajt0AYA+CrVm55FXpHreHVWsUWXah4zTqCDLwAGC/PR9gtvK7aygcb1JvdZm8JmKtatsBclVZgwFx+OV8f2rVGLVoSQFCzAqha
# DATA ZK/mYpWoLSODVRrbPm/lS7Xa8KqUD5XAaxbpL98fVmo+5ZGHzC1zFq9OiF2KdGctCPpBozlHOjMPLJDO6mfglHHLMJwybmQWp4zq
# DATA UaMRbsApC3vVHKesV+k2OnWLU9aq9xoZp6zb7NTatYxTVmnWq/XGpXPKxtH0VEoZxhd93waYL8tRVmU3WanJy2MY0nYXSWAmZI05
# DATA y810a8H3vYD+VAJ2OubQXJKjEoKK8GZONZUq41irmOnu3NsrNfYFshtvzrYRz9MahJdOVyEXvzVDeO427QJzyC6H7HLILofscsgu
# DATA h+xyyC6H7HLILofscsguh+x6yZBdyuKwOFzd8Cjdez+c9ku9QUITG5h9H93CYSxK/Q9g0txR1/h8FC7KV5pmwVClVsPW50e37o9p
# DATA gvcMLspocES5cRtB36Zc6c1ELoyPh/UsnSt11opXkUDKAlJLH+YK1eEsaJAhSDl2E/IhbRxQMWewRO/PUbbcseNtjx2748Yv6nHj
# DATA s+C1bsAxZHbfaX/XesqWCFiZeC89qryEr3VTDi8/V2f4LgO4lT9ufcGkrbnKcFbEluVIzQ6Rq5zOsCCQZxQBeaW6wtnVr957iyf4
# DATA rCundei4+kAodKT05uQgrKk+hyE90U4Ocdo52p8NIN+nZeeGkBNNelDD784mXEHDyVBL36sz8fxuHYH7ZFvHZPzytlkdBU0Jo+zp
# DATA YZG0zVqcU/iJPN6cIpYJlloHnDbo2XFbwInKdoQXd8kmm03aRnjyJTnqaYXh7CpnV60Ra7Mrl9N1cbou2xpUa3Bbl6P38jej5BDd
# DATA vygOtMN90ViD5IYa2PyrlxO7ALoWr0CoHSD6Wk4bnif6dPXHI+gtREqGxbjFvJ2n+7tzJKARrwNloB0VhOmm9PccDokSTV0y9GSG
# DATA Mcvblkvos6lnkS05YhxhL2f24wo5e/FDAOhjC7aMscWVBvudU+Orn8/6VX0hg3A1y8vibMcY23XsKK+JMHtKmNIEd3WmY4OMOiWu
# DATA 6lETVf09hwtbG09/TSznCEpqfQmtVTldRI2cq7pFSUKluvea7DVV8VRrjLaWb3ZJepf4QFJA469itt6RIM5HgbKYTVb7toWPlD69
# DATA QryEaPZGH/BNuJ7sBswNmrVSomexqLjwcIceR7ugPp1RLwSt8nS2vx+xBxrACF6ZUB1EMgHGAlAlVpXGKMyBjgCoGGgalzDQ2Deu
# DATA 2h0EVMiUn7E/nooGejBQCA73DSMWClQwTlMZybtxj6VTpqI/xMrOntrKG5n4iBw9pIk4GkvUiTJJIpZVhqcRkfHCMdU5DHCbsp1e
# DATA EGM3N4I5c9eZuyvN3QXTxlm8zuJdbcLeEIXDB6y+B83iHgaZeMQyZsv5Tpovm0kBTqJhzIiOwirVvbeEKbgw3LCw2f4s7gJnmA2M
# DATA FBq11+4MAEIe3uZN4Dw0YUHg0NxH47phmmrfEw/1P2ZOAMazSUJDRzjVYy7b4UNq4DOYUMoOCPcnkcZXLg6ZSv+QQurSUG2SA1fV
# DATA wsDJ0oAQl2HPUcSacF44RYWmCN+1qe2aDBk94+1ReEcMqAHl+ooZgUi8JQe8v0kxODU/d6wZXtjIKaCQZ9GkE2O/Yw6CKhnOBcOi
# DATA fZZQofKSlby3wdnibpS9aQzt6sPm4rsYYAJiJdx170VT7mc5GTBtwumcvw0H10xkPT7cAPbJujTe13KUpr/XifwQszbN3lF9P1Qm
# DATA C6K5p8FEeATrj1TQg7TAdIzUUDu10SVm0gcIDD3lEUwwtdGSR5YJD0ltWNpRN+6EUoIKn4msXKjpFuYsekZj3uBoXSo/4CPFxvxi
# DATA fIlO533e6akOicwmBXiSWWF8qIufp4+KlBMDfqLM1xGU+JT4p8VI4yTllSpL3uMoesqUELhlmeeBvORbVbXQipU5vgz7T4UbArVF
# DATA OIi1ozhMeVIb7o+SNE4XyBxsiJ2m8/0koY6J8zPrgrjVbE2KZp+2HoMuhBNtublVY4B7m53Yl0CGfh/VV++DoeYaouqK/rueplwC
# DATA JfpBzlmONkvlLXTZSyBFvxdPeVY2oW4LQpAChVTMGu45RWDyEmDRDwfyTnSQnNqscfE0q3sJoOj71AHpFo9eqmv0dblI4S2adC+Y
# DATA nfyiz98sLg49NU1tLM5/BQTn+NvjL09+dfztyT8ef+WdfAFEDX39ii5/ffLbRTLOPzPq5l8YapO/+/iPTMnx6KdfHv/u+KuTf1Ch
# DATA /M/g4tC1707+Fk/Qq35Lv/yZXvhH7+TvcqQdC6bj0DjPAVmYwWxGu1YYWfD8AulRkG2owgXucbd1CCj3obKo9iNWDH4Kh7PghKea
# DATA lciQUR5EwRDcH6wn4LwXhT1+i8Pf5OaY3N6vmn5jFcbloW8kaVm3yHWnx/Ow+Vsxcpgbeao36R9N+8OLxN3wJlua9vRR47s8IwBy
# DATA j7di4naHvTm1xC6cd4NJbtLGHJPrmfZYY6eImg5z/zIIJ0O1NJVNPuNUXNELe6hFP51tW5lLUGlRL4ZpHZkucHAv4G/W17/VxkfW
# DATA jq4Le7M+5o544wbtLQZtDbbZbqx+OXzBVzNOX+QwvdEovfkgffljtFQ/k2gzIF9dW7gMUo1JjxCS0/mE6P0X2SYGtif6yVDDYKwy
# DATA kZkuDWgY7MIuJ5Qp6IZIkSrGcieZTYRNkY2vOuFylJ1egrzi4Dfj1qgpfm4MDo1zXY/eZtxO6cbubBDpLZG8hAWvopeOo04cpQUT
# DATA /4xdrBytg1hcrxF1tmEvmh7lXIEqHYzTZUw0o4A7kqh8ghygxgFqHKDm4gE1pw8cG805NrFfr8b+Pov5fV7r28FoHIzGwWgcjMbB
# DATA aByMxsFoHIzGwWgcjMbBaByMxsFoHIzGwWgcjMbBaByMxsFoHIzGwWgcjMbBaByMxsFoHIzGwWgcjObmwGiqtajaPSuMxu8FzxWM
# DATA xiw3b0uiqVaaXrVW7jN+plLz/Fr1nWpQyWdHp9csB4v8kxoloFpr/MSvVOf5J7WgU2su459wKeWDqbZaXqVW+Y9+q+JVKmX60/Ba
# DATA /qd+0PSant+oeH7g07uqXqVV/bTi14t+lcoQxJxa0a/TLUX6RjfV6CafHqj9x0qLHq14VQqh2vzUhxe55tXonmo9l65a1GzVy4uA
# DATA GIlQkUz4ou83h36N8gUvqpeB55lLa6fVbYWdZWlV6BkqxZjMD8WuqZWDjF1Ta5WtClyTL0dLanO3E9U7vTOwY7giG3YMtwmLHVOr
# DATA NMKgeio7pt3r9uo5dgzFp9lpW+yYar3FAQk7hjqJVhhZ7JggaFdrl86OGVArOBUeA6fR59mthvJicVxU6hYde+zcq9C/ze/b5naD
# DATA zYcsyNORNDZvhjfbyd7iZbEwrqvSkvVTsrA8LFV6dfmTC81TFo0ByvAoanr/HLlGinguxRQmLCMvkD/GNSrJbsK4sv05vrXGo4Jo
# DATA UIb59Ef9qy1Mtl55QFxJq9mgLPNZl59jL82IlQE5qI2D2jiojYPaOKiNg9o4qI2D2jiojYPaOKiNg9q8ZFAbbRBqaZ9bu6+vG80Y
# DATA fqN7fT51oR4roA9c2rV6KmVWpdq7F+vea49N4t27aOcf3XqQqXnhsIol5zKiHFaaLpi+5pk15uSDOzfszg1bJ1/c6WF3evi008Mr
# DATA tSYv5VTxG6i5UJrLAjcni69Vf+IC9NKhNYc3H0bRUz7hKG32jFpz2dhycWpzUTRQqtxtWSWhDNHqg8rRfQmyc/q8sQK3jalUuxNo
# DATA z3k0R4oGR5egOffuCIeap9LDpkopG/ZyLxOovgTxuSfs+lJpJBNE9eZUJ2jsKEL9unsJunOP5CgxfIBkyqkkG7jApZQra899gLPW
# DATA oRGgQ8uTEQ4mC5mX2As1m0QXrD6nPDBGOj7TZMwpA2SHW3VCzKlZyjB0AdNcD2JJ1Gei8CIBDwnVucP63BuVMnXN7uRIZ3SGaggH
# DATA h+AWDiOWkMctWKgiQ2MwKHnvxT3THArAPQwW26JSUR0hKhOvTz9OIixYDY7kSe5eDsNUoqOJQkqtluugqLyjscGbK9rVNKnAEvuB
# DATA CoBaB0VT6ksfvsGJOhEPnUx6tEdDyirJAJ0r+rg/dZMjnHznbQY0nrAUAI3U8xI/cyPVowjHAdUpbpm0yh0y7pwuG/+cnzx2yEln
# DATA v2f2u7PYXziLfVuk5DXqAPFivlmIXs+RfCtm+XMFR4Ho+cjjvbxrIJJXLB904+U0LoMPmYkcXTQc0paDOisZ0tqkoKdNj3CsylQH
# DATA mfixcIoSnqrMFSR2NUgpqt2NIDa+MZGHQQPAFjoNbbzvDWbDeJTMaIpobKIRVfIEIjbjaDCAtDvG0L5SXCf7a1TyftQWuX0yTLDp
# DATA GlpKfTJJFeaAeTb67XY03oaBxndxYnQsPoBdREFQ7KjyUq2xzC42+fj8SMTbEI5SaKmHKUuoSwvRGs9DSFhP1r2f3dBe7t1vSwtK
# DATA ybxMeSm65L2fpFNt/4m4ELN/dKzvIoOkfYG9BOUb6q9hG0DYnroRquosGzIfkxddJMbqGZyt5mw1e2RwztaX19m6mjl5nRKO7/Ni
# DATA pa7PSoCNj15bUEpI6zEc4QDabdJ+MudNgd0IDJhkJ5p2HJa8h5kYIE7hiEqbQftwGbLTILT0A9mnyb6DXtzxUprud4xnpc1byTLN
# DATA QNFc3FADklMsjo+s8ctaH2IyCicTzRPiwyV4D7w+S4xEdcZxkXap1rlRSfmT8pMpT5b+MQMimiuc48CORByOPK3cT8lgYKVgKQHS
# DATA LJ5zNZHPr8mWAPVy6w7TUdpPvZZwh5m577D6jBFzMNBLozH8oYmy5uZvJ7uBW1VyuPqefTZ7GJnFn1bf2WY7jTWyJ2Kl6DvvSKqy
# DATA fJDxWHsLZQXa9vNhaFjjKlxrM1qez3DSNU54XvAXd7zKQSsH5kBSvDPYtH5ZSucqNJlxTtw3CZiPseTlmA22BxBxjCcQMkW9z8xW
# DATA 2GtFpclZEInRImZmWoOUhrFh0o3Yjz+FPQvDT1twglKynYlwQBqpzoiFhrSRPfV+TgNuyfavbuhL9cw2ObY08kkxWaMlzAB4xXI3
# DATA NyJ6xnK6ztuyWxVPVvm2LKHHq0tIV2MppMdj9sHmS4iaMXck4nEH9gVamX2yf8QNGnpS15XVb7EDzRoInpdVEJFaTaA+iikHShc7
# DATA GJWVcv6ysVNw8wvm4aYF8zCcDFhUNhwMdcE8TnoMYx3RqMaaqYeY5NEIup+fm5W8+wdJjJkx5b1x6xds1zeXypj6F0zOumqWiOnh
# DATA ucvDjviVlUfW925ZHn+9ujx0Ly7l8ddksCx0ZLNOZzZgNVksAqqThKpx6MmqYulRL8UrCTiPTUNGyXuHWtdRgYqQzJAkHojK8ZB7
# DATA sWQ4FPlnMi6GwhKjn2LkoFkvPn9BZSm6+cX0aNNiejRrt+f7szdYxFr1ZtHok+Qo68G0GFfJ+zCm6W53Rh39vixFGflkvSqUWXhg
# DATA alNedcKZ0PHOXRZ2tG9+J/bWpp3YG/GkyzsGRnAAUeMYWY2nL4rX/dkw7haxUMgS46o8eNRJ2bCHtNAUlvmHoeZSZ+v8Nm8PJWx6
# DATA OwqJjCe1bQJayHAPnbucFhN0ptLK23+yjdG2/8wVyft7HyR6w6HW4BaTXyxuXvpnqGVIMxZkhy5ltXB6OUy059rjlbHQ0n4S5VBo
# DATA /8fxv5z8+vh3J78BqwwYM/r8y+Ovjv/1+Fv6+3eMR/ujx7Czr4//dPKbRTDaf2WM2pfHf6Jnf+/RXxzg8dcFCvH4D/SN0Wf0v++O
# DATA vzIvsUlqdNOfj7/CJ8VR+1dQ0fB+ee93x/928o+OivYcQLnNNgfe8ppMDzV21ZC5IV4s5NUCz4x4m1UEE0+zAAANhTuBZWSoAxA4
# DATA AzrQMegGiuhK9Xgy5T1jeK4nS1jGKQBPx1pyGpTl0RTEznf4NNvXx13EVdPT5gvk8hBqNFqEg2Q/Q3zxDkN++TyH+04vzrrpt+Kp
# DATA he+4OIYaTGl1bgM1NJERnLPB4dNOL60L56e9Lxhwr03GBXZ00by/T+OOmV4WtJGVJjgMhYyEIYtkortTe1oxv1Gk8WdQSYmyzol1
# DATA vgpkU8ly5CRizyITZvUxgSEVkeA1MFhNF9hq6+vlaiNmrpVdF2BtffQdYM2N/xc8/msI2xmG/Zdiee9qhvwLH/E3GvC3GO8vf7iX
# DATA iphPuhnlb1bzuQxuWz7hPEhyhhjomEl1+wghFeQM42Qmr5K4TgXolA5DLHyZpTdP+qV2lMKlFU2wNMmJpoE6O7agoteNe4btRsk+
# DATA 8hTJZENm20SZa7ytBkdWyKBgv0TUeYqxSaHJuI4J94pPDfNOIKHNxSnvoUqnQuPipdkonYqpgHzJLIe7imIGetZ0RiEMw9Gsh88T
# DATA 20hQnlf4CdimmRwVk5FDtjlkm0O2XSKybYPRZaOJziYm8RXa9Wcx689r1TtwmwO3OXCbA7c5cJsDtzlwmwO3OXCbA7c5cJsDtzlw
# DATA mwO3OXCbA7c5cJsDtzlwmwO3OXCbA7c5cJsDtzlwmwO3OXCbA7fdGHCbH1Q71fJZwW1Brx71niNwW37NeVt6G9mqXrXW/LQeFKt1
# DATA r1kt+tXKgP6pVLxm4Pll+qXq+RX6VC9WqoN6ywvqXqvsVRqfVmt01asGXq3yju+3Pi02i9WGV/GLwVyWRq1epdueg575jVq9WlsG
# DATA PWstllyl7NXKQT9oVA6q9Xfoa/4FJqw8ha1CKajUA6/hF/3msFhreLWm1ygX/QZ9qXm1uldv0peNI+ZXF2IW+IDENT4tVqlQi8iL
# DATA +vsUAGI7qNKFHC2Od3LmXxb1GvUVmDtVgTvxhE/YPZNKX8nQb36DQXKsalDPtwATLAUAw8aTp8vIWk8ebjbz1b7X4++6/2U5VBZ/
# DATA rTap3lAYW2LjuBlpbJy0SAsbFwXNWhDksXF0U61Sz2Hj5kBygo1rdVsZNq7WqQdBI8PGdTuddi/DxrW61VY5unRsHNrf6di4qjYK
# DATA xCTQz6zgxyGZc/7F4Ptejf5U6U89+L4dxBwv7t0hTSWmBWwFRny9D1ixg77aMbenSUG5fHfemSfunkLz4LDAq2QrVsRUNACvGn+2
# DATA 6VJBqWblhVed5IPx9H6KnEFi5kvYVa1dfNrLmWfaqUyq0B8/0CY/+4riKVlYnRzITvuwqV+uLODnyqv5cib3C3YOrDFFTkkgWwmO
# DATA I+c4co4j5zhyjiPnOHKOI+c4co4j5zhyjiPnOHIvGUdOWRz5DiAeUfh7sPc+uiVtjhJ+W75DEYazgU3Mj249CSdQoeVHPLkZzes2
# DATA X6Bq8RY20+34u7cpNzrD0kf03+i+dUr8zR/nj+Hxw++H036JZ+g7HM4P/FKAELLjfUsOjWfKt5DiMt2+Rs1lx1bcIWp3iHqTQ9T2
# DATA 0SZ3ltqdpV6jl3y9Z6zlaHBBn/VdctL6kTkXKHWkkFdWM4d65cCqEmThs8Swow+VDrOc5I1YZT87PDkOjzCZlsOT0FoZWScnN9ZA
# DATA fktUj9vCiOqCQIVXh6ZDR0fgdI830T3uhOksVLJp+LT6TnSplLW49UP5uPpe6mC7ScIZ/SP5+DwoIGd5saUI4oPVIog6V0UEkYyy
# DATA yVEXOkTh6CBMMwVEnJyk5gUF8U7CbpPZeIxzz9hogMNo3kRkIVPgOeQwO3vBqKlFJY9adYyjw3M6OjwedidHBS8K0yNuKOfXPZxL
# DATA w5VJVFr17+IUQ01NVjrVsB0mM5iRWdl0Zmmfam7EIrk4gy5HqEORq2YzJzMiYFXCLhEMAwqqD+4duohMmVrpOfDx8BnqB/ylbc08
# DATA OZc6dZaA56BgPty4YB5RVS/CrXIEDXBLOZQPNheoRMYRtx5uNrqBMEgGBUf9ERqO1g3FOUIoVkExPBqzbYgMt9Q0RHAAa1syvsWD
# DATA fjJj6dHz67vmknJlpXTmzu29TTu392PsnIGGx2xiKSPTBIXmfNgVOE3Guun04skQ4qSzsacKJpmwBBv/Kuolh5SoSdKW7m4S4Svr
# DATA hs1GfTKqoG5gy3icp0hyMb+yErEGyS2L5MnqIjHDrZTJk0kYD0QvJSSzxhQKfZ/COIH9lkgOd2naAyMPVdPQMCehag5KsxowYa00
# DATA kylJZGJvIsIyOBK1t3MXTD76N7+tPN60rXwoc1KaoMZjqsKmYFC7YTnT1F22CMGw5mGcp6NQ9RinPN5jmg8eLTbmKmRWKprhSiR8
# DATA yqLWKF14Ts9dFHMxfnm1jl8EORH9uPNuOe/WJt4tu4o575bzbm3sxVrpBLsc7xYLbxkAXujtJ4mI4mnf1o3Vr13n+8KRBs/2gC04
# DATA tYRuig0jah+yvpbzNqnlGUYzjbD/nieqaqF0pzPcVW4v3TBlUopSlFDN86Yry64Y10+Fd9dO0HOjFxvGbCBVeFv1MOQtr3ojbzTm
# DATA rdclf7WDjFeQUMsTVa5jo1qW95OpG03M9IMLrilfEXph93Rf9XyvM1ztx/JLATsQKLA4mtDdpSB3/4IvS1lYxlEom24oiDe1fOFc
# DATA L2uZSSg/igIfLtKpkt1XtumSXZImHot5NqbxcCob0u9IEOc0gMRIwWBktTdbzfLJRNyvQoxFP7CgEj1gvcaR9tIWZMbANhx7RcL9
# DATA MJZdV9gSLxgpmj2UPAO5y+ppyeNCK/DgZwFZWLwyCxJ6lam2jvE6WFPjeCQYK4RJFrGRIMSCIiuo4dAYJB3bR9I8RZgvhAKlvYqY
# DATA zvbBr+WdAtkappq2jrQEJetVZrKTM7ZQjzyzXUDviRuzDaPxssjqF97wzIYaZ3o603MT09PZmi+urbnSOryBatV8osOcLlg0wwaW
# DATA Gfo2zE6OFSjkk0iWCVNthWYPsewSd743T9365ku+8t9yTufea9SDzjcsfSwQ4ZojXE054WedWZQL4YC/zYtwzx/Xk2baSTBZkHcd
# DATA jTpifhv9q3s/Wjjtxzv4qBAXxM2tp/gLp2UDYfHs2Iq2x+bg4IfhEU9foOdsDLMHvGQnk6ORWRSEP3GfQhofyfKizJ1AIxyHBzx3
# DATA KXmPeDlrqi0odY+yz1Ar4TIWZxwbPPNrXSHWw8lK07SOjSrBfGV689l4gFDT+Bm2rssypFTvK4d7XLnxlGHKqEIdRIP9GXUXNqzs
# DATA n09+ffIrxpKBIPY1f/4T0GWMDfs9iGL45eTXi5Sy/9X8+Mvjb46/Bors3/jC709+ffwnXCp4x384/pJRZL/Cd9zArzv5e/oDENnv
# DATA 6HUAmX1NP3/JKLNvKIBv8dvJFxTMN4CVnXzhURhf0oW/x0Wg0Ry77LmwDpE2nnrBH8Jy5br2vgoiaTh5ilW+cBQV4PagWemE547j
# DATA UKY/GGRohoqj0ryGBL0MbzbiwFibfBYPmI1KLTrk3Zw0sQynAkmNsFWfOrO11DKBSUcyUDpomW0rWh3GVaPL5krl8shl3VjOYabm
# DATA zh+qK1xRF+hlGPfMnVTppCZOLhhexvP8OOUNCGgOvDNMR9URzDYrtQunmOnOphfzc+FAnEpppx91Z7JNZCDseEh+MMiZezGP1V49
# DATA PygO4xFs7XBAlRv7SO5qTy+jM8QKm0QUsIAU4hG6YDEDlWUkbXJg8M2bVs3VJk6+qV0Xvmxt5B29zFkAF2YBaG7Z9gP/S+EguspB
# DATA /6LH/I2G/C1H/Esf8KU+5hJv08tuRPO5DG5ZLsVeJHP0VDxSTOH2kl5+3x5nw7RPsdzndRM0uhj7NI1lxIijYTjmhMtr0UfJuQGq
# DATA naAuYalFI5NkvyaPuFLvPSPOlm6ILeOcU5XCo+yY4XUy4AMIIu6yQ20YUBGkiKXXxYEfvPzpKDmU0xFdtbkU2KhxxEXdT2YTsL+Y
# DATA QRW34wGyCtYdg1ZoPGLcFIwF0UBgPJc5Q6BATqNkOXzKccwcx8xxzC6RY7bhSLPRlGcD+/jqTPyzWPjnNPAdyMyBzBzIzIHMHMjM
# DATA gcwcyMyBzBzIzIHMHMjMgcwcyMyBzBzIzIHMHMjMgcwcyMyBzBzIzIHMHMjMgcwcyMyBzBzIzIHMbgzIrNKsBY3KWUFmvV7YKz9H
# DATA ILPcivO2HLM65Um51q/XmwfVVu2d+jyCrBLVO73FnCz7lJW1ftBs8OcqIGPqc40ylj83m55POVytlYd+s1ykf9VnX3+eg3pRznd7
# DATA lWVQr0pzIQqVgKJQrnzqN8qe7wPB5lX88tSH27h5Gj6sEYSNztI3BfUFHJrfCMAl86qVYqvm+fUaIGh+QBnnV5n8Vmud8rpOtd5e
# DATA TiuzIGpFTAdCCPRLjfZaS0BmFJcMZEaRMiAzwbFlLaBW7TUqG+dvfcmrKuVG9qqq71/iq6pCZJNXVeqNS3xVULFT1Sxf4qvqjKLT
# DATA qapecAZuBZXjLk1D5aR3tKBytUq92uzmoXLzCLmlULnIjxrdIIPKBd161KwaqFyn3ok6FlSuSu9t1i8dKie7C4uyzKCHuSrPIDy9
# DATA OmVsl6aYf/Yz81C4tyPqzOOwsEh/qy2jv8H/2Tg4LNTF/6lCHoabQd5KjXVuTT09ywKdXyCxzXtdPgueTVUyuXBY3GKF6+uv2k3q
# DATA wLp5p9d2dpjH7losVa0Gw1lZtcaeW4hzflp0idahY8w5xpxjzDnGnGPMOcacY8w5xpxjzDnGnGPMOcbcS8aYQ12IpzTDn4TQYqcK
# DATA dtdg5/bufWbmJON0j+uJ9FJ8fhlXP7ZavjT8vXum2ce9nb/gR1XD3f1Mcem0chHEUOXMFyOOxtxVi3F593N5dXcma897dkA/ENwd
# DATA LmUIPObSyZKOfW/R3/2BH9z2A0RHh3ZPAmjPaL6IQjUxY7lZVqAdRVE3Be9OPwNInsgQpEZ7qRcdSgcyllN5IvZFl/gEYy45yGic
# DATA YtzTZv0EL5asksWnHZ7Q7ZZk8WFnJywcFGIqhPC2MrQPdn+wE1PTKL9eL7/q7xbK2PTFrR7rT3vDvXs7w3t7fq1Wfv2jWx9QleQj
# DATA lhwqMkgZPpxPvUFCc9bhnXp59/uV2i7NwLqsZ7VTKXx0q4y7+TH9zPD7dOPiTXezmiNZjhqwk3KsVdWB82iP47eD1DNq8N+/+Cdk
# DATA bHoXV27vLSvMnfi1fCG+7gevlnVucqh3P98tfZLEI3qWwYUSafXx9pJX9uJRnPaVKKof6MLEaVlxuAgA8ccjqEwIDgDPM/RwZ67C
# DATA FHWt2LWrBTUerkcmW3Ypkne5wKkkinpWQc+/vs5k5JaHxpOF8xnGQTKG1KFjrZyhxS10yJqtqCudmXdR4Po8dGn6DP2MFUcJ+7EO
# DATA Uz9EAy7CMphGfRDNKUU4pYj1ShHWMUWnF+H0IrbWi1ipU3opOhIPZ9OsAfCuLa3pKSO7EZW4iTJGV6FjL8aKyLhPxIqZU67HpUy3
# DATA Xt9vOi9zwQi9l1uvqgVzJVy/Qo9eDbisSD/FyXLmIRlh7x018p6mpG+CMVHKrmRK+rXyMin9qi2l36iUbS19P1gtpW8ZNIg+R5wm
# DATA JjSr4mqVl9PP3Wzlmx3Eglo+x+xetaztj9W6+jWOZy04/c46h1lfEuaC9r4+wEjp5oOI95RRLMwgtBy6VX5ROZMxoTBp4DTly007
# DATA PuYzIVdO72fjGQ+FMgG5Z12eK5CLee0jjJvc4u23Zlcv56Vy8NGjgXZC3UTuzfmfMrxnVi4r6QjSkylMwPOLRHgP/j2RulHGirbk
# DATA beUMozHTpQmdZffnOnk2gyD8kbtFCfBSFWbtGUjOsJ4Gww1YzEEzCFZp0ORFZ2wq2CL/azknTDIwN3/ASKhXKNi3pYcgGwJ2Kt/g
# DATA +Re3yFsYbl7i5iWnzEty9qebmripyekzjmuVuMMYjwquI4HMGWQqd2+ZiYgAD1jzybQ1Kr0wZZErCE6x5pgRoSqIctowFMelEULT
# DATA Yg3zk4s59AK22djYb+HR2gaY8DU/FOG5SAizcJWifVNiqEKnZkrDjC7KnvTTGaK5z7/N0iMac0fM9KIESmdRUBAimR7pgZaB9Nxd
# DATA pE91oON+Mk32J+GYh+pxBENayfvGE5YekyTmh71pyFjl95OJKOuqsW4ebiqIZMvyk9SKOWLh0LgjQ992qDDI2CaoOjbx3WN16hAo
# DATA cujD3Rd+mmAl+qGNF4WHHIQBllqDb29d7OMuW3VrIz9vPEoKDFJAIMKpIQhDxX9qQM8dFoRT+AutSZwp6wnLNq+9p4qljS5b+ARW
# DATA rx1K/V2TpvvYYT9KQG6dT5aYCXlu7IKqoqnIZBY+hHtfvRn5SmZbHwRfhWyQLOAfAOxF5LGW3GHZNhg1BVSikSQFzDt4b5NZqvJD
# DATA BRxTPtw/SOIuS1KzShsACpKlNEAlTIwdQmptzCfdeHfK8ik9x/pvhCaiHOAyKdNxxoJ6Trg66cksDDp0w2HSlcaNwuPLpqw8fXgu
# DATA 6fXgU9dlpzWspQwL3njWJgvFeo7157gRhl1YQN6E67BUVhq7GF7Mr/RAYqdBhyztlNrkuiQ+Bhpcwb2mGESsJIJQJi+kniGGthd1
# DATA d5TWMT3fmw0GR4q3omLKbpyUK6qke5gjFbKyoPQJh/1EqSNSB4mdoFTEkz7aoRQY+vh5RK0Ypi+ePe1oYc6W3lgN2pnOL7TpvC0r
# DATA 7JrVoe09/+thYU8wEmjYJRtVUt/X08Jujpr0cyGpehpBItv3r1leFwkVyytkXzRTbF5xfClSTLnfWM0bhcq70MgIkhqRilmTDGx3
# DATA aDTWndi9D1i7RLhiNFVhfWKZNNH76Hfc81acWc7oPSCZPYJdLjQyqjfZvTIzgU0ru9MTWHgxpMiO1E13ksGq5in2MuxcVF+eWoTL
# DATA HIxrMSFwxRqS84L+OCwwliEeT1Cj08g0M1FwDs10VbbZkGE/xF1k5+a8rWRzQ7TY1kJnS5unkJJTMxYl1wbuwjrbgq33oll5Gdbs
# DATA MGor8Wubava/HH91/C/Fk789/o4pY18ff3v8e6aL0aeT/3zyxfGXNmHs5Ne4sgg4+z9x+fh39PBXjCj7yqMvX9LFr+nytyCTHf/O
# DATA 43v+wIyzf5D7Tn6rQGZfgqRGL/g1/ftbBTLj+HyJOJ38HRhozDv7/fF39APd/0fHNntebFlp5Gh4Wnydl6wMeRPrQDSHE3Vxnrwl
# DATA FNwUrR5xpFb+Y6gsMkNevEfJAXt5wknmVbJIiGgea1Fm78xHw+HMbJs26yiumma2pGAuj2gmPpV04eXq+vztsoPA3P0oSmkE6siA
# DATA zYV0wWgzcS+Jnj9cK7Lwx9QCBzbbqPAunGt237P0zrOZgakBvGgMIZ3ZgCkc7SP8jdMUyj0H6olEUOycBw9/TPeLpnlBcyr0fhcD
# DATA MWH75wDwYo8uDhZ4ZhvWzNU2zmKzuy662YZJcZwzZw2c1RrQWLOzGQEvhVPrCg2Ayxj/Nxr+txv9r3Dwl/q5kBMW6uxaWtBlkM0W
# DATA Esl0M8qqdDFaYJzJsrJH1RM19VUBPRW8d548efi4oA6WqpVhLhneMzoh+4FXdjgZGKHhlMhoShNVltrzoPNUj7mb4s1MVfAor6EM
# DATA ljcAkLK4A8xZZgTkAWfjSdSFbyRvFNjGQIGbKToLDwbGqKPMA7YKwKES81CQUxz/lF6T0c3YqZIepXyUUt3TdnwzxzdzfLNL5Ztt
# DATA NtZsNPHZykC+Wov/LAb/hdn7DnvmsGcOe+awZw575rBnDnvmsGcOe+awZw575rBnDnvmsGcOe+awZw575rBnDnvmsGcOe+awZw57
# DATA 5rBnDnvmsGcOe+awZzcHe9aqter1s2LPqr1Gr/0cYc8W1p83Qp9x5qrMY0qY0LZqldxhMb9eyed6VVhOku3NXMZ1m1EQ9ebwTdVm
# DATA EAiqax7fVJMstuIh75Z4CPsqi0d1/tBaJYtGbR5bt4wXVrd4YX6raRhUOULaX9W6Tb9RXaw5zRpVnWZf6pyVvLDebnXCpfy0dcmr
# DATA CCntkpJXsWheGyePHrqw5FWF8XVJyauqp7dKHj10ruRVK5Ub0Uiq1eblNZJq3T9HI6k2y+duJHbyLryR5JK3dSNB8s7bSOzkXXgj
# DATA ySVv60aC5J23kQR+80Y0kqBau7xGQrE4RyMJGvVzNxI7eRfeSHLJ27qRIHnnbSR28i68keSSt3UjQfLO1khsYGu56dWC4KBW71db
# DATA tYNirT4s+q26V6sfVE8DqK5uBGehYbKla2iYbDRbNMxqu15pBmehYZajsOdbNMxqPWrWDA2z3el0ux2LhukH8vPl0jDVZl6Z3VnO
# DATA HrXsZviYPGEnE912qrV4jX3JtolcqJi/Lt4zv1VhccmsyUtmpSa2ysiiWS5UtWC+NuQ6r57lH9OzwOWbDbO7aTa5PwmHuTW605Kr
# DATA nlmyPL94g16pX8jzxbszL+KqHZLyIl+KSFwBC4FgqWER9amqXX65oNVqwQOzHbyTPUZLUsVuwwXf8+J2oZXcT0frdLROR+t0tE5H
# DATA 63S0TkfrdLROR+t0tE5H63S0TkfrvABa5yKacz9uK4AiVudgeio4pmZQ0ZU7frnWDBr1u7k5i3qMDw/jMY04JMN8NsaV2z6erNTu
# DATA Kjbmm+oYO/QDRtP+4MhwrhiRSDGhevUW9vfvVBiL+Hb8hiAV38M5czmlPB7MUg+CzZ56ET+rorTq+fteJfi+eVsmtCPzUsqDg4hR
# DATA nTsUhx9gjX93WUg2y9A6Z+oEYZwgTE4QZvHQsVOHceowZ1eHWamkfJmqMbqzhhyEtBcUFys5YKMN77yxJGRujo7ZVQANZahk0IcM
# DATA ZKzCwVdPAQnqJ3PdfJpDtsGNsBQk6FscQb6prO80OMHVNEEznIMlqD4jbBYsGWNQ1Enwdv4mfuM0IKIVnEmKfc2kJjg9LZUtkiHW
# DATA BnoAeEXFJNh5//T46udMZM0FK6abZfqGMdV2ELdTCCVCciSzW6jrGsfRadUlCyQDT2aXTNQbp8W8vibWKyF/pgvQUyYeD1UhP/fQ
# DATA v2WkP2MhRqb3Q89EdUxYHtw8ukZeB7YBF2k45DkAL8+wIIyaa3ZoUsVq0Qw1wd5Imt4UvMM+VT4yDif7kRWayt1ej/ra9mwC3wae
# DATA o8nVJIJCUzzVAj/KXy0zj5RluVmJiarUkRjIrINp17OS9yAZsluMur6CEusZdY3+Uya6pCZzXXkinChdpMyWySCzQ4rXbMK+VSU+
# DATA tAE18EVTinHMEzcRWDERcDb/S2Hzb0s6uSlKkfZOifXIk7djHjFFLZHXoyESN2LVHmpbw2gt++T65CWfL3W109Sl5/Z4XAb4ZFFA
# DATA 86LhJ8t0SJcCUHJlp7fESEVeBvh7C/a8NhGW3sGqnmvveENMa2NobCn3rch/jKuMWXAQIBHR+AynUubK3NwEh/k4m3ZrvOI7T95/
# DATA r+A9ePy4oMZhaS88LCgtd0AsZV4kQotjqISGWkmVlRqpFIzsZ5xm8wYNtuMGHk8xbK8hKj6WzkA2vK2HRd63IqEqsU7RfSiBjpQ8
# DATA KseOE0QJ60ag+UWjDhRBRxHFT+mxFqj2UnXt62U2kWfNq7KuRXPmO5BToq4FZ8Wa1tFWMEU2uNUBw0j8GQIjhdkv2vdsQE+OlCSm
# DATA imXJe6g5NYg5r47pjiz0emE8mE3W0SwfSTBYuFrFs3yJLHC7v3Y2uLPBl9rgqpI4T7zzxOesu5XG+83Rb+c6jZE6wzmHnngKjQde
# DATA fDVxio17CQ+SefFx7UKfp5/NxsAJlryfYI/4kUG00B3dWQciMkOMxUba2PjbmWjM9s7GQu6ZboE0T3y995o2/B7jmDc3bOhXpAqA
# DATA LTMO1Re8dsdYiVPpvacTfBRhbryqI856sjcmCY3B1LD7S2/4sYzpPVCbV9zyIUw2pFK0uFlsGrfewTvv6PfLYDQfDWWoKgPOWDz8
# DATA pu69H6rNiVyDCx6GlR71/QmVGWM/qapNu3ynGiMKngzGBS21Dc4dMMVpX8LtqmitiMf74YjqVNe2BU1k7mcS+HO/SxRs083YX1Si
# DATA kwji3bx4oC2v0yPyk3gynUFRnaXErTioAmYzj2srS8pznzJJBiYyPxqzooq5gSp5NGWV9DEPnpRBg4Gu6qkVnzuqoO6oSreCS78e
# DATA +/1Y23lZ3ovJF3aHNOjrWU7G9tFK4orUnvaT2aDL7VLM2REsP2w8x9RK1NWlgEse25dkAQ+SoyEHQfY5eNYhxOEtGXqw6D9J2jxw
# DATA Kon52YhZiCqkdUDwUXKo9Mq16RxO+zr6H05Yzp7qvcfiJuLs5vUW7TdmpzNZ4xRMqL3N6KWos+N78AMzUjMbF0goQBb17TwxAql+
# DATA BAc7DefRSN/bVazHbG1wXWLeF1e0Sk8o4vnwqxv3vvKsI2J6PSPjKvSjwVj1Z7LgafVFLINPA2WSgyqMo/ApSlh6TNQ9rFl2oyFe
# DATA YM+wFFiBQpH5IGPh0QrsqZmyY2zwuVn/RP2MhxsyxF8s2/7zzz/+/KPRrVe+96L/R1kfDX6GDiMezQBVHR9d+Duwdlmv1b6n1o3n
# DATA /vXLQVD5Xjn773tl32+U69/zyleRATO0OXr9917O//7yL//y0UwIER3qQOIujzOoFLdS3otcZOxHVkG8B++9S70GL3NS+04GXV7C
# DATA pwdKFNYrIpVCtu0+H7bR3z8h+1B/TtJXePRCpz+I2566/JC+6lsm5sF01lb+GX0FR7IwHOjvMzJdXnnlw0f3Hz588xE2UN+6desV
# DATA PmPzitpg2ZN91exs2qHJZDd6tZfe2uXdjDgZcgsMvjvUK94B1fdOZxDTDObW3Vdkq3UvLSEf4OZ7fDTq7OChgneL5uvNW9YO1Fvs
# DATA FCoi9GKWW7d2d7V/qRQ9i6c7/u7dV+b3feajxufIfqYeojdQ73g44jdnAUUd5FbB+6mKzPJ3f1x4xfO8z6ZyiuRVn7c7FIbhszdm
# DATA Pex99OvVZq3wlKzMx/H+KBy8euvxu2//zbvvvXerkE67cfLqT2/RdRoebhVujeMx/lHfP/58V2WP2pgaTSY09PziF3qjasoB2hd4
# DATA sVw2vq7OEtlDvJc7raWf72IsmCbqWIXKfx0NfvB1LqgjfgkORuH1fyGHh0px+jjsRe+SXbSPQwq4vYT8eoCV7F3cOXfNe80rL7t8
# DATA j0/bLE2DvqLieghDZkfFd/6NdH92ams+KO/zV1CJX3mFptBwU/6M6UY78Sgd0yj8Myl0nvzvvooiRhbwCjouwQbgDyW2JlJMoXZu
# DATA FW/t4odBNNqRBykhgV/BNTw5iUrYT8DbiHcmt356v/g/hsWfl4utn5XuvPofih/fvpV/If6bhJjK/QQJexPFv3Pr3dEBTvtYPQk/
# DATA c2uXn1ED8R639FxidnUi5BauLDtU86c/w0ldimnN+4GHDb3qn/Vx4HC96FmHbN1UJpIqBrA3J130BuiPSrz7YUe9E1XnZ9hfvbO7
# DATA m8vTlGI6DUcdVEV+vODh9IDJTnV1l6qd52+UO2qqqzCm0UTFTl/f0/H8aflj+UHfiD3fchMfSrz1bpeK5ZZ6PBodxJNkNFR7w+37
# DATA aDrXi/fp3s8+35Urb44O5EiQndT5ShAWe1QDPv6sXvucbjax2NWVxsoa6+Vz2WP9sqsaz3kyCaeh5YALf8VkXTqNeGTnQPaKxWLk
# DATA +ws4esuRvEV2Hp6WYPjCZP7Cs3J57tLeLbVnRa5l71uerB+P0tkYwxXNLqxoqkThPz7t+TNKmfQUvGNwh15T8Pzd+cQsb60/+9hq
# DATA th//gJ7EqdXTYqYz3K4+9JwVM87yEg2P0airDqCa9job7qCQcUuJJhvUvfE5P5Q91iEoe/hplHwlqG/QfN+0orGsCf8V1pbg2PCG
# DATA iuP1w6TzFKdr8A9VPnpwcsTTp4LMlztcH3GSAQWHTllgemT6l1SQ2IFFfa+i5cGWwZyW6X1qkeiu0M/gktIzf/igWTIU08W0H2L/
# DATA lTRX0/vtUWRHEV8UR5YyXUpPItgu4eTohywsmEyOWNgufrZ3i148CjszHCg3Izk6b5qqdvXNWQZSqf1MWTHcq5pbdr073i27pplH
# DATA tM88QXeSpCUQwnZ0OAVc+dHPPnz0ow/e+0/eL+Tbg0dv3n+iv7z5Pzx4r+CVEyA9TJicOvq51+XQsldQ93QokafmFoXDfG2Ua2qg
# DATA RDssfUIFt6OqzG1umtlLpnbCOaMVT23PshJLVGA7P83dhv9udbmWoLuUp/CpKO5dfDS5XspyfQ+HvWBdlvBXjQakfvSssBh0saiq
# DATA BIeu+6tX8bT5xm8z5rS8nKbZxe4kGe/dh8W1LNxUL9GQfbo3Sug9h0XMfOP/n713X27rOvMF+28+xbbj0xuQcOFNsgwFdtMSE7Mt
# DATA SxySspOmGBRIbJKIQQDBBiSxaXb50unkTFLJpCs1NdVV3X1SZx5AVqxYcWznFaRXmCeZ77buawOgEqd75nTOaYvYe+11X9/6rr8P
# DATA E8nkXAusXBVXLiWKpheyHK0QewlbBL9UPK+qRZ0a/I1sirrw8TX+EAbbrXavgsqC8WSUtdiFsrkzmkjgtfqTuc/mymKF7ab0vOwu
# DATA pHViZFEVE4V6qmHJLT7fdaXq9Chg4Qmdj0wSJ5Z0SSc2tqkk8xfC0fv70dp+xJTxpLfH4/bBsd3XvXDVYv+bd86Xpk66ROa5DPb8
# DATA 832vc7ZUucKcAfHQyHf2xyX5JXxy4wJzawmZ3KlgegkOwDSi3x6iy0fPIw/QbT2xYTemLNHohNcHrrGDzF2ehKepaX19c/3d23dv
# DATA 3Zq5cvAlSEmxL816XVHL9R0EcCiLBIA3UUm2MQlFSLmVhF1bGx2RVn+T3sjScTGM5Wu15T3IAFVhumFMyvfC2hhF3xALH/0CiiEv
# DATA Jh/SP/hpLp1wCDbFbZSMMIPlatKfSsK/SMAQbvYhpuFM1ukfBGLVFX1Lbvz6zTcTEjtzSg0qpNZWWNeSO3hptxNK3ZOg91IftZQH
# DATA CdxP7SEwNR4jsk3K/XWUwtLbA/TjNjvyQOvQ9+n5YXd0knVSXCPYaK0WsgMt4N+aSdpq4Yq1Wil3mpfvP6kqcYRR7CfZN6H2m0//
# DATA t7J4ZfWqr/9bXFxa/S/931/if996qT7JR/X9br8OrEMyPB0fD/orCy+//DIBd3C+WjS+sGEMbQxo8UVzxWCYqaS3yoFrS7FRCUlb
# DATA vR6QhSlaQTRTXF1Vv9CnSf193M5RN6h+dhEfbGQpAV9cn8gWRP3zeDLu9vQvkiH0r7xXrIWE+dAKyfbI1kf6+snx8YiT4ekHcN4c
# DATA 5SX1fjLqQeeZiKohwDOSA4HGkB0lYUF+wtPOt6e5SOWGgPles2kdctcg/iT7p7REemGIaUeLyij7YSamQJwbFkBzWjfV7t3h0ajd
# DATA yd5F4APVcNgXfUXBNPHNhQ5lJRCTcqM5YkobGYgqJp8SjA8uqfqOL39LcUMCD5WwlDckhKKDaEoOVWlZ1cdCxpDUpqIBQIefJksy
# DATA 3MYYA2PGSpaiqpWky69q3byVn56gv0zJ4itpmOmzf332JHn2+bNHz/747Onzj57/7Nlj+PvJsy+T5/8If/z+2R+S5z959uT5h/Ds
# DATA 8+T5R8+ePvsSinz97A9QHF989OyL5588/wW8oq//gD8bCcoRyNlzD+R6lO5w3GPtBJn6Ev/IhQckebY1sDk/Mp02lb7ksEgnkgHr
# DATA wfPcmZwMc/Uu66Ods9XOD7pd5k/Q5Qzv2uayEtZYJ9OpkHBM6E4i8J68j+RjqKXcmhFzgbWA3jedEUX4B0/ExEZAtMRuuQuOpvkH
# DATA KEE2SXosEj2xpoNj2AElEUKxm/1Bqczbolwsp+IsRl8f9iaIRBM0g27Kfium1ADNC5SITIFW8TrbOh8oQxP6EjAXIKG5I9Eif+uw
# DATA Y0n0znyKWL910xbrb25srd/YubP1fbfLgZjtjMNuzf0uyoPLt5QmPvJt8A0PFk9ejTZwTpNSDtZu0qczSC/lgLNtWRRUWi2O2ilB
# DATA ZEMV1EqBwrv0RsMoz/acX9W9s8XK1aVz6335jXu18mV5sHe2XLm6gnKQ3bRFFv7nsy/g+P8ODvnHSCA+gxP/JZCAr5JnnxIlePZH
# DATA IAlfw8uvoSBSg0cVeAZPPoRnj5JnT7HEJ/D3U63GJlLIisIewqGU1CTARaU9Ilt4fajTiyozaypFpPN0l1Lxbooeo3mjXkfaI/Oq
# DATA K8CjXm8Pu3VoK92Lz/PilcVgGv6PZ58h6QMq9wiJHxBEHh6MFOaESCaM/ym+Q4L4U5qML3G+4Oezr559BSTxidZ1g5hKemBHW1pJ
# DATA HX32UvLtpuigqXgZfy/PWh/szVNcnafYMLb/GLv5aN7uGxLPd8HzXz7/GMm6XjzREVgabNK+sAabOmrr98aE0UP/BsI5jJNfyCZw
# DATA LD56Db3T41S5e62xZ1enZuuUBXhbVxtbyhdeyN9bor3C+vGP5O4P6nuXyyU4jHVz9mqtf6jC00vl+hupKHsD9ThXiG58fQR1OiJl
# DATA MszuWVpDwb5WS8/ZA9i8ok92l/fUToJZK88Yuj/ehnO0efNQ5EfV7J2EvsPD/PxXz76sGAqgTjud/EdQ+BFWBMWAMjx7jDRA6ANU
# DATA rub6D89/Djvsa9yeuHPh9y+tWWUgw9hJ5rEu7eFJVuO2pxC/7PZlo06fhBlngSbkD3C0YMkTGtTnwuxAj5//HLgcu8eiiBJDAyIb
# DATA 2tSO38bIHA/rYpTuQkdfL+v04cpQkOqyCnAGJabS+IvsWVAEDyNtTFkB/EoTWNzLsC3xOZk/oBj922yGFPpQvZTCeXgp/YaH8fyT
# DATA yKp99fwTmBPaxngtfUZ76+d8buP3F91O1513sI1hwp7wRGLVwZZ9/vOES+BDvRNkuanbsdUGKbU0Hryf9d31LTZgA7m4V5v+G6iC
# DATA XaXP0nPPP0HKDiNb29yomsM4x4aQEZXStc3N1uadrZ3myuLS4r3+1vo7t9feW3t3vbW5dnv9Vuvu1q2mpLEh7vhB+37WWEHch37q
# DATA nMLUfAmdae3ceXv9NhkraBDMim/c3lnfur12q/W37+20ttdvbK3vUBGRf2tUtHWcPSytIPfu1n+vv7N1d3untbl153vfby7d67+z
# DATA tvV3b67dbt1a/+7aje+3bm3cfru1fnvtzVvrN5uENUuGGl4tlFx9Liy2QqSrFw0yyjcCbasYNLq8UWUoXAX8unrlysqVYIn+nWmn
# DATA ITa8NZ//jHcY7GCoC1/y9+6imAZU79khmNR584xCOMJdvZmQWVyewg3CjsILEbqMTMIXsHG+gn4/QZrz5fNfCjMobx4pXUuE8ZP+
# DATA Wia+krHQN1xW4+w8NJbrwtNcBGg1dvcc/hxN33GzN5mwDzQ83TRDtuneLny1R2B29F0hyVdurS0xtpUs29owy0Y5yDj3s9GoCzJ9
# DATA mhpdCKNIkupDWW4H6FncPeDAAsKv0D6zioYm+xk6ELMWhJgUVAc3/VlDp9dw5m5zO++gFU0zpFwB3sjwTepKPNJv0q7pHy+FZYOb
# DATA 63MisnAvwc4BmvOEt/yvnv2aKCs+QlqLpPgzVEXAUQAGBCutqtLPf+GQauc6pkXgPtBTmb88nAcZ8XY2RhN6HpmMnPeS7EQ5TKrC
# DATA 8F5OiGn8ivia32PnkHvwLpWvZED4D/wWPwBkM/EcwYEH/gIuOPwIqsPbCifsiVmS+LyLW0dx3+aZebkKvoC+/ILvDelEMCy+gf0F
# DATA EFZcdaKMO2cpENT6qPHqIuquLgh0LBDi9aZuao1iKU43dtObaztrb65tr+NtlO6Va+pb2yhTejs7JZ1dJQm0j1572roqK65eRS9a
# DATA WCvcpn+glUPSTcTwCTMgyKPhQ8NL84ICZwmk8/PE6bjhraQf6k8tLmvBg6RIi0AiLcH1J5riHFN8ov2uaEW8U0CPpQp+goE4mX0a
# DATA ttidBMp1c5oQ1M55Xg1sczJGaWVsRktbVtzWbRiedXxxLKxQAm6aLPs4qpJVfv4zW651GckzMLDS9BaemMIhkfGw1yX4H5h9+lMt
# DATA DQdg4RPqsOo992yNP1IXU9lTY9JnrMY8jzWGxk1UxZX8aSOfrrRc67GIjfKf6o97aYkdgvvNDhdW/yhNgKrKGg48p8GkG5trXAEK
# DATA ot/tDfbbvY3N+1fVQ6/XMDi9h+FzNWPC3evHqkvhxMsOR6hyCegVJSMmJSiXaTrU9rIVyyTAYJHapA9Md+mSqohtA+jjhVeanB9S
# DATA GFNxm3ZJTaRIKFYGmVMcv6yISH7EijGQE74gpfnT6PVAL/gWuK74qMdEYn9O4p1NIRLWTzyxtGrWheAcezUjsUtCZuDFb2jsIEzF
# DATA r5B/LbodCqibdQ+obtmUVrr9woTW7SyU4wJ62p6gLGhdXLXk2a/55n1MXf8pvfi9jPVzWdXf00qQ/HIDJQw9rtvrO+/d2Xrb45di
# DATA U6zSdQxkvPI7J+fKkhQvo+8sM44HzEK37BvPY+yFKc7pugpaMjxLaDDBiKxy8AUz6IUfkX9sYyHwGjo7d6i31gpGWO3Qq5VKM+kL
# DATA 6YCs/T8nJIezePpEG3Jt109HZaOlKOKkPiSZ92ny9vr3m++u3bq7rvQk8MDz1CFJQOe/toUC1ldiDD3l10XBIOpsBDVMGUa051+R
# DATA ke0zYra+Zq3ERySoW8KV6GZZm4OC1+/TOYQScnVVo2Fy57iNufKK6enUCfbEVPjzfxexj7SlPLXWetFTbwDw9Y+14K086qFntuFU
# DATA xVQYg+rCVL9ox3tbhG/Xtd2SZJHJxWn8nEjcT5SOKKBjTI9xTF/z0GFQv4xItebYoqWslR+3l69ctUfT6R5hNGNTeQjUpEjZeNla
# DATA dmGyhKWj/bgdEA/ZwfGk/z4eMmKje+2T/U67oSx6lIvBijsoV5L91Nenc49qHKNcovqcccn74+wh/6VtNRyJ2sKBwJVqPHdFeB8M
# DATA xqFXr1jNepyshEnekPlW0tmiUzOOBO3BdEcP0WSNH8BPvMGGxpK4/dYazNz23Xe2DdVFLePQsXLPESHCGjSuuWw6Q92cSwFCm8YY
# DATA ycl6Qhv9MZ9R3lBwEPRlzaZYHG7dHgdGQ7APsbN9ypfTJEkvcw8vk8O/10u1JvcJjaDFS2PmvcK3SB+N3SlHx81eJnIQV4yUli9G
# DATA gwfECgZ9t70Yyqw2IUdom+suNJXAOrSrh+T7Wk6Skrc6ZXTfGzwoNpQoMwCx8djtKEdTuHKKSH1t8TB0XYja+PmP8Qb5BKjWlxa5
# DATA paSMTZrBeswOQVbg2FZUL2Rbw9OAWOAGV3aO6Fj+xe+lcGjcS1T0T9uFReoVa3Q0jcRgq7EpqiCgV3DfG2/xGsdh19DtQryEx5n/
# DATA ULl65/qJ8DZOQc2t6C1LaifetTbXwf2gLqZKAUYuH8rI2nMqIecDVGn5J/pu//0+Rutr2Ff5IvWCi2Tc3276W8zaXqRqV4vhrgA+
# DATA UivAd7mvNKFJUzcdn69wHsvx6aGRSYw+fkKyoTWU4uHfJrgTfCUd4HlI3eVW90OqksNXMXfEqNRlgtkl6o1oDRRPQxXtquUlhLl0
# DATA r1yOV2kN19shZSOvRb+kq0ApCrAHu3bIiEwb7rPDLvRsRC68UvUeR39iq0T2lbuGCZ6TLskYpFvOSuhvinbllG8tktjvHjJLYE3E
# DATA PF/6s4E6jl3JIpKyIY7S0pAQwo3sctIRHj2XpzFknXTPoa7qA95HuDlIFbQ14PyBPg/hDpvieGkLVEfygbd35ztQ/7dcqEKS/xEo
# DATA 12+BKQZR+fk/GSrGqkog5iQrA3cG4iiypgEdJxqoKSSzzq6INXRuQdcEItSeLko3iMwm6e39fNDDfGrWBMmXut46PliY65IAjnzQ
# DATA u0+ZgvLWKOu1x937WWs8sOOkkBFwypJJNQy1clj6quZWpvDzPxOG2DgAMhP/GC2sNLOkyEDrPQnjz36L9w5LLY9ovh9bZkQ1WHVo
# DATA iFiF1+HsDtPV9UuoG6R1kvE/QnJa3GGXTXfnakF2QD+bjEdtBJLgnaA0EsDXaiwZRBHC+Te2GUQTPOpjiC/nUeq1T7NRnmAm16R9
# DATA OEYc80GfEsiSn+h1AWvhIHRGW9ENaUtNzMHG0Dd1Y6rvaqftk559lZoX/JzDQqqF3xW+h9d74SY2yDr1ROvV/YNQuMQR39OoflVa
# DATA c8+ltRBGDLR2FukSaYVm1B54CMrqUygIdNQL3wb6dM2N36ZxGXkUD9xZqtCT0kZydm40IcrmcGd7msnB7QV5p/ozK68LOdtHxNE+
# DATA pdOJXK12c1c6P+I28Jj8WBxFvkQ1w2Nt5BEDxeMCesuWNhbfPyOdG6stiRY/cRQRrieMWayYXVRAi9TJC+RI4criIop1eXK5aTfn
# DATA giM5yP0Wu8Kpk8m3EkG1ZVwmARrq9qvk7KqnV7C9QJ6/zyBKg15HozbRdlrw79RZTthRIQWZelI7/CMqlJ9/rDpQDWRLjr5X/IRq
# DATA VVyozfmVGaVCavIi7OZuqucc7WmGcsqouDWnFPKayBuaxlyvCIM6oPkR8o9YWZl/Npxrp3gulKrBoqWKJ/J6YJrWXvSF5Ic5J3xs
# DATA s01GSego10JOqzFHdKLaxprdJn8TgrFw2LxiZekMR43CKdNeygqJWp8tt2V/EKp8lJuxX8bFXlWCJBVuid/483URITgc5BySr7uW
# DATA uuek3aD8S3A3EI53VlJBGlYgZ89gDYgJSauP1dqh6h/FIdvadEY32KEwc5WkhWAKSr1zTpOCxQp0Ur+GEX9Kpg82Gj1SbqpJyD49
# DATA DrVRKiGou3n14Z5DCKCoT7bSqu2CAfyFkoB9Osy30a3jvo5vHlOGZkod7bDLUWXKphm+JQarDnOwpIr1oU8yBtpmGO3Jia0TsmeS
# DATA SKvVNdcYrwrOIp3z91h8fhDgsA0zdwyspqnH7uSoe9ImH+piBsvqnhT3JERViVgSp+/fF5h1xDZs95OJKGfUdUtE1/USUATd7jPn
# DATA 7vGX242P4sPIz+zBFUdM4bZzI5fkHyN7veTwyHHd8z0resg6IRoAYIX879yGWDdt2lda8Nt3bq63tnfWdtZ1PMzG+jadWCGiBA+E
# DATA N6x0xoyLlOxFxHXG8nDeJjcVcGq0xAHlU+ZQ2g+OfVrbqHzzpRUnJuEyJ90cwardqDBW9eVxA6N8rwUSj25IrBJOpGePkV4pUBgd
# DATA jWfbQcKpY7V+dPBNmoG/ThYHr776qpGI9SzbAeJbGaNICHJwdr87mOTJxjtr312vJJOcEyOgP+CDzEoX3R+L7g8OyxDRMK0aGeku
# DATA +dFkMG4nP4QtgRc7LeQDigsfZTC1k4yiz7uEWoTZuzoixVJYxmRows0lGJFJQMU7eeROuOeeUSWfuSVt7aA7mSRJzy8BqouUvoLF
# DATA lJ4VLRCVqwQym/ah7bX7LQaWRL1yS7j5Eg+twrOMMf8Hx11KA2+5cgrmiBCEThO3tFIcyA9LRdniKumFrVZg6cHkmlAeVDrkFY4h
# DATA 7gKL1DzoIk4bremD9qhj9Alo+y1WCbNanYJNZDjTygWMxz+TC4at8PkDW0c5UuyRMvImxKU9AeHzE/aM8bRE5Cdi1OO/KPAp9Cy+
# DATA MtkKCcuBkIshxQEd5mTPSITzDxAW64N7r0Sg4Wzvece5hFWL2K+nzz5nKzYqoYCjJkPSJ5GpEIEFBW+KIIkN7T4HJlO+d71U8rBw
# DATA 9PLeHX/MS/1y6Y3GvRr/WT5bqnCwH389z6CV+yc7I31E5ov4UNnMFI5P7a2WGai73YKxBl+Iv6F7RYST4n/3grPjV1Oe16DIZh57
# DATA plyn3wj3Ldgl5LTGBnzxmEmA5gK3W0KPBpDjhyUCBXPc0mtwJWEc1O7iXnIpWS3vNlY9Ng0rDmYFzwS/mTq+34hXBIrZj2gLy3JL
# DATA vJEeGeqNPmNtkgwcfT+mWSCvs94eKcXvNMWALfVjPkyOF/Jnoth/ygHprPFVO8tgQefu8bHfSGG4AlveB+42jHyjsuz4ReX5mv1F
# DATA JWjBWJP8fWoVsnxWKPeA3UOhZE6dgk0E71zXzv6p34o4S045ASYo2LW5I/ye8YfQrppON7z2yfAHU+MU0pKr/6l/cP2ZM5NygUHa
# DATA fQ2Wwq/KR8fkBbUWY/625FvtdoTToJ7pGbAKhUOy/JCDXRpr6QJ+KY53A8dq/xPpED/i2EyPPgUGnCc6ntCnXJxbAftLCTqc44dP
# DATA tpm9Qqhi9/A4L9n2LZwYO60BT8QFNYNG3t1Gk9rtq9nyT4v9TlcKz3UvC2Y5mM9/g/nhKdDer3+gwMJPg0iOr4kkfUL//fjZY+Fx
# DATA LjqXwyF5VexyshPxTW82Tc/JcS+wecuOcCLZcf9xhWb7yW+9sa0dV7jb5Jtgbv4HDOlTCq589PwXz/+7EG81PyqkIap1+yPHtUAF
# DATA wjWg6/THtGM/gZqehGzUFzrmRQBemgVRY+Jiv7kpAYMWuKwwCivLSv/MVZHaeXXxtatqVg6Oed9QO+xfx3a3e4Ssdo+8VghOdS+c
# DATA lX92RlywKaLa7Kd085EzIj2wxlCktxcXiynKea37LhSixDvSiauLum7sRWEJWBlJmvtlm/KJS9oMneW/WlG6Pout5uUr2WcfBnrM
# DATA gHQpVabWbanMADJ2fu4MnzpWCaSjPFtHJ99NQpMsl7X1n/gzZMXQabqGoEfvZ6d5afeS1CNN7Nmf1LKHY1QFz2dfVr58tvrds15o
# DATA QRprbwTuZnMb1+e4OELVcTzQTvdU6b3P2DRCbqhs/UOPMFbmNyK+bkHntYeyIvmY6p0mwrE/pzWgA6mZG5WqicNufCEbdyj/VY7d
# DATA LdrVyPWvNeeCS/OnCqWUMajdWVX+ysynU3FWWk7xwOcRG7f7ucCfL2L5oQXVYLuFNl7Caoku8hQXGN1ZWiXb6ms7uBjPGB6ss5JG
# DATA m2N7asV3vnv6uNHyN3sSzAkAHgqDWowPeNF8OR5n39S5APohrpiIPVfrZNkQ/xBFleUpaBgqvNnTiqLyEi2O2uGXmsHDIlecAv+A
# DATA Xyon+a/IrIaXOyFTJBgrBXP2W3TGoXBREyL+/BN1tdsYCRYzGHGCiXNt6vA31azsmgO+R2M3oBXxoyXFg6AYNwDFZlW+1GaJotve
# DATA YbeL9kp2eJiRghA6X1Kaw1nkap4R6YqnjalY34M/fq/GQ3ye9mEtXH0jWzwqGi6BVuPa6u7xAPm5E2cdhiBxoSAGyakXx1qKRO+7
# DATA BF2Ke4gAznRyEe5dd2CsNjVZCzRqZhxKm9obuIqpCNN4sGmzSSJKIfG+gNhBKpIvOSIFN5uJdpJINQm5iYF6WDDC4blTBMvdX1Ff
# DATA qlEG+7+LDChuXm9FJXuGiiiVxfgbWozdxb3aSKMV0ZPqksYvaqgy9nJYbREaEvwaH40YSFz9/SOBQ+906TGsKSYDQExw4FEekqNc
# DATA u9OhJ8CQZYfd99OodfLZvxeeXDzsP4Xdj4zpTyhWC9bnC44CVRqqhE/QUzwodEQoAA3LEZjWh+RB+QtbZvrEWhhZh12ZQIzkor/8
# DATA ArXhYFhK9yfdHibSICOCZfPZOe7mQkIQJwRNCAOCq0MXJ0oOoF088PVoOOixiRtvTMUrWPWNMB9q1sf9wcDEYoPCvAJ96BFCcPYw
# DATA eAcq7FPiAx0/hnDFcCHWwhHaEP84zrNLl2IBjz73ZRJQ4B1qiUsNEd40KGGK+v30lVdUbLLeovYtE6O69v2htR3YKcssZXcxrJgk
# DATA +b1YnyUVCJRlmCu7HnEy5c/cuFlSjPNNYanDmS1QvYt9t+AG1Ft8ctjpMFReUa7CqzdKGIonaspahneEU/g/2Q2h165wzrXJcUTU
# DATA UZXcuL29s3b7xnpr5/ub67isSM3ghBAhY5zeAYPtHxxnnUkvG6XnvtaQ/1faHwx6M7aeUGHmhJ35VPS52UyKqtA0qFzQAWvmYT5E
# DATA N4otwS/rEPIp5LbUxi87l63ME+oR/ozXrmZyTGztIzbgfU44dU+ALX0q4cGO99T0y5dhbelYXE7S66FtJNS6OsGjbCbTzrSPi82o
# DATA 2n9dW4NdF62QHjSszDfEU0aoi7eHe/rKdjax0Z9Z/CV+4WjL8MHcqrLZjOfXMcbzSRyThszMX0iM/gzmegrpnkX+ZxByFsUOem2W
# DATA xZwWp5IGmFH9nU3QKU+svIidoZcICCfOtkyfo8eOxKLADK0oitA2b0y7v8W1iQBXXFcb/EuRisk4+JXietDyx8B8F9zx3q4/c6ex
# DATA kRC9iV3+524ghSsck5RrY5nq+CkkdE3lwBGa95qsDa8ktm60uUvCPKv+ynv6pVEhNu0CVuapCN9t+SATvB2iqweGR/vLHSx2F0oJ
# DATA b1BYcJMJPSOdGH1nQV3+kS/4YlNz957caXo/0/xOUb/Xzqv679Xz6qr+sQIvrr3W3t9znqi/l9hPTjcWJzOM6jEV5jMMjHiUXOx+
# DATA eELk/xE7RvwE8VCUK4DBU/95ECGxW7AAyAibYdmhE2faU6KRLGH0jlb/N3y/UeIl2HNTNE6yB91MLzqgE52g9N/wMWvWSDFlVFmc
# DATA IQodvBpKz6KifeEJjwq7JacWS8mfFfeu3jaeV9GjcK58sWZq8UkTrqB0NSQK/QyCOgotIRYQLwmaMV98222T0R+vne/wH1fP/04c
# DATA 9O+p2GbqFgq5HgC4TsYT6rMj4awqLMsPmPajvuLBXgVP8VuOfw2aNzGtAayy6bgHieRe6Q7Y0dd4o2h9BjmCxQw5DbgPQHb+lK4H
# DATA dX3QuRL9q8GkrlbtAJ8QSqhwhU330VfGzq2URxTS7sQHAYS5wfm4L2lGYg6D6EhotiT+8rydCJiEIjj1u9yHXJvTE68wUuaP6LyD
# DATA VrbCKzeuxQ5NjtjJWeFAJaskD2Wv6JPAV9o1NugZOQgAKkWJ7bXiKrMLX0YAWOeZoK85gIacuoRZ+sLWbE8xW9tO6ruXuGOG6gLP
# DATA cMkMVqgu2ZXC8EvLbz2IPtLZV4sNCSZ+IsQAwhMhVcwIwHGxgZQ/g2cZYU8HcZEUMz/b/nFS1R38W8kb8Jjv4SkLIP5ij7G4IRJO
# DATA ECJB1OuA7pPuuOhIivmj5YIMTT/FL3ok5om1oDq8KAtlcI4ErgUbqDF33Gx867ClOojWDIM8uFOWpZ8eGEs//5yfNM0y7z/W1Iuh
# DATA 5gp3h4OqY9zSaaJch/TZNvRC/3E7A0/oOm5KmM3lkSgdba5iXnmzOfwPsX2yS21Mb3IL58jTgdK9nrT7wIF3ElR7WHnjxGmfG0HX
# DATA RUxmjv8qN3LbNTzGuc/pMXghZHK1a+QXMBCYvP0iTmwWo82PLoJh/hc8uaJxV4BlwnS7tlhzQandWWBrtYgou54/Ji9bxlBjT+Mp
# DATA JHP6rPGp0vIJVhA641mMSYx7D3Jw2y53vpuZdyU7zrZ7DuOrarmAdzoCJZODveBCoBDna/Bm75NYJ2I2Zl42R0eEn+19QwaOCGA+
# DATA 0B06S+cxyqccABQmfIbVZy0M5GoxeVKBXCUJdkFidaHQexdpjP9xYMb6Bj4c29AHQrXn4qfIYfCj9pjn5t5wAL5UY2JMiyCSwiPP
# DATA ZWZxsKqU4bv3DHiS4tXnD9oMoul0CB3NSiRm0weg8hGCzNBnoQRZoAPfZIeDINM5SGeASAQSlcuZuHQ0GHRkuFOPp1pW2/V4r4i5
# DATA CjfifKGj/6uGjRbvGQ4bFeV2m/ZDL0NL8eBBH1M29tvD/HgwDo3fNuZzen/Qm5yo68a4U41Ph6hiSve7/Q6Zy7jTDTvfIBr6eZ0a
# DATA iTs0YdpeKHSd6a35FDnCF9LFJa6nbcMlP9oBl8rRnmx4W9TWyPEf5y7ZiIbBe2KiH6TOw5uH0JiTXLaotEYT/VM15X5HYriC/Kts
# DATA XVkKk5R/qWuwNeEsoCoISvlSjrJe1s4zyVndWJjpeOmBy76erC4GmkYtW/dh4466B9ohFM7w4H7GeSRhY7PiXrrgu4FOzzzz2rmJ
# DATA XKOfOnpN2iwX90rFm3GEmY4tkw+d6DJX94WfXU5Ki5VycikprSZVEfzgeTmYaLKllOzgypkxnH7YZjCEVDxdKmYw2jFF+ckEnkYL
# DATA rquSg+08bh8RIqnUURtZ4M6N1GNuFYYyejRxMiv4vBECKUtlQVfNbpi9jguFiKlpiazPUtdlqKsMVVRL94PH5TfoxRuN9knn6uoH
# DATA 7dHJ1VV4SPfEkQfKZGZHIY9qkHyjL6pYWKvBS3/9J0MGIi6Zyt1suOa5nfqvlB4dH4xq3YHJI1Vnry79K9xrcm20BEDdeHNqdko3
# DATA bQZKKBVNf8PGfCQMJC4thu526MK24PnMnBmPM+2DRn9Uh6PBw1PvZ5WF+pHtoGa5t4WubsbDjZ3ezoPdaNDE5vaqQQcLikadzxEj
# DATA 7oBjebY7mDJUd9R1gwzfLmLrNP+OYHwMFYKWYsMpibpc6c3VNtJcFL6if12zmF0s0odYxyrR3kZLek3hPQUcjdNLp2/n9qGxRWoe
# DATA MWbowD9YBuXMLjKJckzaOTro+Tdg7kMaMKdkYqflt1xPFtBB3iyVnaTTLQuONrxp3XrtTB0tk8+7+DvdvrqqDfqH5ritDgiSiGF7
# DATA rUYClJGLhHJPd4DXSgTdEz3PRpGrexJ5Z09hHLJBroTR+wKOYfz6H1bNfpVZ8jNWWUeUqwi8wh1UYTyLXC60Q9k7zPcD9Meu2HW7
# DATA Lm0As0SnYGJiH+pSqWZMDDUfdvt9tEdHt5SQdjOtDmGXC36Om6tgkBLntRvDb1A925tntPrNfHGx9hr7sfBQsDAeHj9TYMf2m0Jo
# DATA 5VJxbK/tHqKeltUVKMMAcYUxw4OKnV53Z9/ouQl94LHbV/x5qMWjlhsRh/W5Nkxhq+XILrr4Tpp+ZLh/fpTVnDvnkH3ZmF47GRMt
# DATA jWYHPcF7kYx4khXQd7U1HrT8IRe+FffLFW7J5iJgrDV2R6gpPU7uxIHHvY6U9bbsu4dG6jNlIyFNidoZKkLc2x3xBGbekvob80x2
# DATA QcOdlQ3eGnCXC4fVkK6fh0zpHPEVc23XWAecib3QvvT6Qr3v0TG212AwOqJEJWZ/1VgKc0Fdpm91XXc3Iqirl+XQ7d0/Ihc6Hhzy
# DATA WTFoZcewgfoVcZNXQjkSP2diSuEwKgEXEjJTqYOOwhlxBATlCblUPgK+j5UQLoNYCgdVCTibkFlz23O9Eyhm/wtqkXipoqhXniFv
# DATA X2hPg1kaFfk3wOlSNfg+r+r56zKWMEhq1O7CitzlZt/lVglLWVxfXTwZ20dbZbPHrG3/nR2NG3FX10f0HU8BfFgR5yQyLqm3vFM8
# DATA dwMFYWwbgLWXkW9j0QhMeroqxlATU0lNtcbEjCP1P7tpBBfLfKt1wUhU7SpVF01JYDqPHbzri8H7FmLKt1XYZFxrGkUtEA94hi34
# DATA BlAJUs+B40LoC9y5AMsj6meh8YJ6vZLn3hN4OcyE1Uf3nCCG9fkvMJJNJZM3GLP8xkJhMgYf2WxFaAqeY0njQpiktimdkrt8k36a
# DATA hMKIMA0M6q0i5TipHZsLJjncV/unSdYe9brEYwktzvmOztodq7oBoT0OQYZvjwXBsQuVd08y+OoEueP8uN0ZPHDxZmshzILrN1r/
# DATA j/Qarc/wGdV9/k/pMjrHntMDEKdRswiez2g95jHqwpLa0CTiQuqehpoKEHbrakRgd114g5ibViOAbjBihX2QxCd50AcZrOdneIht
# DATA DUdboD50+2PqK+4RL39Yf8IEmFC88aL2IJXYacXKdaDiUjRRxngUCcj9nfYTtIKqv3Zytf2Sn11sV+jxvTDSixD0iKHbZRgiiaEs
# DATA 38UpAA/qQnSdYoOneIeESEJ2UfuxKWwqiNX6lwSOkOsdL0FFAIsBxFzNAA/FdUOKojrx1vnawsQphk+ZAgThRgA+cQfg836NKDyE
# DATA w95FPSGIQk8t4eGJWAK7keDCpmKJ3vzGomW85krmpBUppS3YCq4pxiubvvqJn2MYTdoz6hKdPIXR9EL5Q6bkDvE8ypUT3xSSdp3A
# DATA vzhvHNx/n8PT36v4ua+ZB/OANOmRQcp1kn74HsP9TvawojnBjEyDbY1QPRM2J5YN5/Xk2iXMgUP/meIYbmCjyOX76fOfqhywn/JY
# DATA 4YGbvpZccNB4E0HJUbkzGm4vK4lKR9FIwpQZkqEOJwFLnrBFZXFwdXHxvHDgHmoH9EmpRAnF25sSG9S7krA3RTNwwC9H/IijOTUq
# DATA Kj1VcaoJO+KFllzrN6Am22lCbdPZrimH4noiFZ5Pc6WwOdGWupcMIB3fS1YmUMJPB3a36aTKmEnzlANXzKxBXpSWJaBhiIJlpGjE
# DATA HPnQXqrj5+Qv3gpOtFiBN6Xh5dc1SQbpDLn5PEFak2B6r1MllTIaeXuEykbKmcpo7lSpVRfOfi1ZpwRiyCzAZzmBvpMnWK8jkNZD
# DATA BOygRoSjII/ucS0Osx7yW7O82+2zEOdDBUH7zyJx+dKWz6sqxP9yUCKE+p/fP1/zUn82/6S4178VYizpv9bpH9htTtp0J/GVfcLi
# DATA 1brnziIEqBRTcnh/7IEIWWyLDVNAGg2GMXCHxSqtTjcn6bdkYdtbuk1NUATTXnG7uJltNHttL4ibF6yYrogNQfjJ2SYErfL33EAv
# DATA ZHnQNIkbFeWKlAmu+H8JM4QTxKnnhS6hYjL/5JHvQGp7YVBwK35sEtsX8cu/0FoX6moLz1JJfsgNMBi9z6DVrrJwfvNJTapADZ9B
# DATA cIpqBKWkow7UHZAepPW0wJffynqf0MwxrNLTwiRfhRxTtWquuQIEVHywp83c8kD40jnnhS+DFt+ZPrRVxW8Yj1ZJTUY9GVpT6Gca
# DATA J+rrqCz5sQVEzYErZV/RNz1ZuTPFBM3rgM0+SSwV4OwpjqhSGFcjDsk7Xy5nGW8BXIY6ivq1jY4b1ykpRVA4WLtqTDlh6roe8Oc2
# DATA tDEKnR/Sef6ZFTgjCSA8bSjpJp0ecwutt9e/HzkG/zPe8BNWNWNuW24SxEi7HkczcEZQQSdtgQWw2SCLagd8oOxM9k9mGtpQZMWD
# DATA CfDclAXz1nEFaCTa6c4Ig+yWzH/vphsdYMLcih35uwFHhuvYI65/PGpbSAG7e+dTsl833DseJfvu5mDEYTdD+MMAMJH7++adLYKI
# DATA Xob/pa6fK1UgNyF0oZ/DOTvRzlLxK1EcWR0XqYoLbsAII2mqPRGjACU2u/kn3Z8Cyn6hW9DyNxF0lGJ/Ew+JPYyXmgvSsBA8XYhR
# DATA 6gkdzA5rH8YY1FXMG0bEYvQ+xJ9npYP5ZrI8e+IaLvErx0G+yB/D9cM4LwZmmwrHVoqRU4b3CrYbPg7Y5dIUB9DyiwJvebQ4AmIY
# DATA 9i72xTRUw8Bd6UWRKqM4aN8QTuV/lP/vi8KO6kwtLoMb5txmfewX6GGgzYS/evbrSiIYa1G1pwPv9A1AB4rvMh1012mrCH/PiFwD
# DATA 7VlZcL5KVPuceH2WC7h2Xa865c1j60tLVoXvNb0r7BNBALrkcTrWn1t2oWCrKDaeMflMVxovcBhnAppe4PjHL3+G+Z66043fyhRe
# DATA 1VFEjAZjYITYbxEOWUNVsQs/OGAZ/mCTq8WZkYAhL+SD8+K6dy1mhGgkCuPIrMinxQxLOaa/CfGsI4clCo45M3J5l2zfNSs8ppki
# DATA 6UMnmSbqEcyYCkruRRu0EZsitaM6Sy8EiWpsgz+kEz1mIhvv9N4FBqjsd7hwakDsliHrXDFeGro/6nZWKy6cEFQcU1yR+Va+vODc
# DATA n126BI8qyaVLuobzMKV6xTmODoIWfF2Cvg575Od/DFcIsxz4Vwv3m8uq5oZLVWXRNjzAk1VST5T1M88fcMJxRt/La4xddpw9LK0s
# DATA lxd0UgTiu2J4fd4XsMU372zvfHdrfbu1uba9/d6drZuk+eeGvOgJq/Dd7fUtCqKwbkv98uab7iu/Fg9c8NC6Zxv1uvrROFPdOP8b
# DATA Q707+40rqyvL9eLav7N15/ZOa/32zdbNO++sbWD4fno8Hg9zqBu3mlmRdHPt9votU0y/8avcvvtma/Pum7c2bpjCDoc1GfXykrOq
# DATA ZuXxaO1ea6CU9dZ7GzehZ2tv3lqH3q1/Z+3uLVwaYD8mWTiQd9Z3tjZumLlud0665GSiXuCKRVd2ebUc1Pbe+ptv3bnztmyI1lvr
# DATA azep2ui+EE09HFSMXJTNrFlo94jyhgu552F7PM5GfQrA+wFO/CirETx1hie/TFFzzdqlV1KXoVN5I+XzCvUCrZG1dzwyKt3DTyb7
# DATA prwk9ms1koDAqMoOe+2jvElVTklsS/VfbhLAKtQQkqvL9MomDviJEANCgEBawBNMEZ/7mfLM4x9KWpZXbgAkJUZS8K9+riT8/XJ6
# DATA b3Svj7ivL1/I348AS7XC4zq690iaKFGKmhtWskvZkOwI1I5/sI1RWDrHpjNsn6JFGwaHZoga/o1WrTy7ulrbv7oqVjY1LQoPiiON
# DATA HA/qSFY4qZtu2vfLLnyOvNt9XxgG8dBq38hG483sBE/ODx+MNyf7QLffFqh66In1Gn/CG/zlI+myO+y7uO7sBesYHUrmRSXZOR3y
# DATA n8Gq2BP7Gar8xAGSwItV7sVHlFmAVYIGWe4RQskgZOxH5Gn88bOnpKxmvS1BOD2NJzyVnXn4smZsmme8387v9U2HmumZILrCnn4Z
# DATA 9vD2+q3vbO+sr91qvbWzs7lNX8KSvra6urJAVa3deAfqW9t5C56m9fvtUb3X3a9rSbbePjjJqg+y/dFgME4Xbn934/b3WrfX4Ju3
# DATA 1rbpGzJIjkinnpPxs7U/AbFfrN9Xlpavw+6G82WdJxLf0I4Dslun5Ea4IogaLmI1O4B/RmmaLsAe2k2q20mkd6NJv0611fLBwfvJ
# DATA 3nW0GTL8CT4Aith85ZUS3O9JHeWIej8b1yf97kN9SF9iE9Bhkv63HAnEy6+8Ih++nHyQwNU0TKrrP4KZoVZ2a3v49pVXUqsh6vxJ
# DATA Uq3O7qDouhfg/2cPs4OkLu5cxJaRj2QtP06ofFI9QljQ7GQAgsXh4fV0AaZiz55FXJkWpRUv+UA0Wis3KnnOz+ij5iwpUnCQyuG/
# DATA 3nbAx6NBaiBxECGDEXHk26BZeR66XAetqumX3wH6R0m9CLISWV+Q8SROMz8lBxD0+HiEcnrMRxrPQ3VxSVNQBYkm9Z+8j9WTC8Pi
# DATA 4NUrVyoJdcVNpX6SjdsIfQcjVt+xq4MaH5wHuNBGpQGqfoHaZQw9TJKx+hjdIhC3+CUQNEkAx0I8DXYR7TmxuLw876BFoYDWtUfe
# DATA +OHBjBk4OIYmSzR4ZeR80O6OeQsQK1ZSUbDdk2wwGTeXF6VjeB3aMZxORm1C1wA+4x3CO2LdGFwLnXYPRFRLKU2VaBdMvGBFTa0q
# DATA YF21BRHttZH1DtGnuEflqKEYNSxoMFbUtXti6SjwUigAWB2/SU80Zg/cWt1DFECyKXkKCVEESuZ19CU4OIYKakO43bRu39QSnCTs
# DATA 6mLybaeM56H07WaytLK0+Ory3EfJdlUK7zHeWdtVgx6m43wpqwrqZqzeGN8XUeFn7UNhCFXu8Sr+7811uHySG+tbOxvf2bixtrNO
# DATA T2uX3qB/QVII3qUV1SRxntvO+mEzwYB/Ew4nGIxo6iwjoTJjPRwq7Qfeg3AR1MSpKc97tc31d1o47NZ4AELDFv1dwk6AYFEu1zrd
# DATA oyxXU0C9JrYYv4T7HH0aBNynJS/hViPnASTy1nSWnRpqgjpGrHLyAdf37vrWxne+3/relcXXgNTDlMEmv/EWyEPOlyCldE8mJ1YG
# DATA cvx259a2RBHhn/eXWssSINPuwJ7DTYzEoAa31mCMLr8lvF+EPjB1OUYLMhMIJINB8W/rytwQK+G1UZuAH+82PJTVccxBB+ExhBNQ
# DATA 0wjj66Mv0qBfKqVLy6/WFuH/LaWaszfkDGagtIz4HQ9LtaWK7lbV7zJmFG/nwFs+KPCzwU6oaX0wag9b3KMSfME2DOCfFNFoaoET
# DATA 6wRmbjIqUn6YO8bZa/wJ0sFhlo1om+13++0R7ILB6EQYdL3f8NpRG7e4GTczCAPTfohOxQ5EIDplYAjdT1ROJxvtF7ZLlckF5fz4
# DATA KC0XtqaGkGd4K/RKh+l313eACOJJrC/VllBgegumqZGcqdk6x2c39NI2koMe+lmhZAX/h4kvSVwpl6fN5PLiIhLDLinOuQtAhO+X
# DATA gIlVRo7y7tIe7tHVxcXps8WXCYMXOZKhllRF5rizLQKHLXxsoA+mL30YySzPHXdM9yaiw4BbNO9l2bBUWzZBRG5BXlCXvNl55GU1
# DATA PySI/z8kFvjwV5yTGAUcDPDbubFJflHIt9d+CGwsASQBYapwk+WyJH35oyQEQCL7c5X2JaS4aBb5HWf9QnaF2N0q24IUJ6JECLRF
# DATA lowuKO+i8xe0KW5Wl/B8CRvQGh8MafeTv5nwG63eYDBETzIOHawkyNi00DKE168TTzhLrzfu5a12pzPK8px9WVKUNBqzpRagqwnZ
# DATA slqoqxwcDHomEk8PKJ6wxlVA6MKO/B0ZLHPT8u0stkhvlUMKGcXVSs5in5wrv+3AGcYygKmYuJ8QK/Glf7t+7Vi7nClVCmfoxyIR
# DATA 7cWGEoFxCmHzHaa7DbgWnKcOexjMA4oazhTr0Fpn21iH0O2SMIuH5iJpFEwN9UXvkx7B/qH4LAfmMOX8Q/T4TBo4v44iKV5+8oCc
# DATA Yu0OqPBU5gwuULP+hq+fORti5bfWCKr9b1Lu1JAEgJScWuWPJm1Sdh+CAKvs8a/gG7x6DAEvJ2dnSnBdXV66npxrpwkojqeSv/mH
# DATA S8kPzuyOnEN7b5Qa7DRbfuOVWEWoRmAunQ82zY8W0uwj7/gNhFvDMCJwbq4tTkmgQtKVxMM+1eq7RwllRnmCCQydLEISNftz4bD5
# DATA WKh71joS7cn4eDDqjk+t+SeWVvdqdXWFzT6HqZldfShSS2LRczHCteGdAJO3YG0YddKuLfo7xi5Fx66giPA3pJjOSZVhqyhWV1ev
# DATA L8ACLcxoPdacUz/NgxlvYdtnZk+eU5UDtv4k/5D8oH6v9iDr9aqEDcWaLxC2er2sf5TVXZzuV1RP2YIOhPnM1Z9ID5zjeTrMSLdc
# DATA h9PS7VsFunl7H0MgWHCDnlovx8i4kWPjK5NRN2muLq7ySzkfegB1a9+vLF5LlLXkTG+Z81dG2Y8mGeobRl06Fzjz5mww5KGn4rts
# DATA NsrlxN0nZyHhoTkFWqevsjwhOaG2LP+uyMpAkVFG3rjHQG6Bd30/08OesWXgTHtb5szvQMGe8Bcfe2GL4JG7Gmp2pW7Tf+vLFpoV
# DATA Cr4ejrr34bX77YzpwbVbnjkfuO3qk3xUh+kbZcxS1I/HJz1+D+s+oGAe80mGLGWL8O9hHyV1+E/N+qDTaR2DlAOT+r3qDZacq6gH
# DATA r95hcxhwIHm/e3iYtHsP2qd58NUW4jiOslF1c9DrHpyiArJ7MJYAo+qD46xfPRgN8lyeONXoffyDf0jqD3EC0Im/bp+zg14XMURA
# DATA IGvtDzqnrL1YNEflaDQ8aLE6gUU4OAeLufcehYpp75G7pr/g6Exj4KiLxMDFjyOM4t69WumNlyySQldTJ+ufYvjl9fgJ9s47/qfO
# DATA p14OLJ7XhQU2em5svnu1dXt95707W2/jnaa72OoO719tZWhbzVO78I07t7+z8V00LFPbaQd2JzmdpvujbodR+bI+kSOoYhVeCGNs
# DATA PcXs68RI21W0BkPKfnVmu/71szG6xNS47toRHBVYcdJlqorSfnucnktVGvjnzPWnw7JVGQ18soQfuBmvaLwiDyi/U9u4jymrsP+d
# DATA ivLXtcMu5vAslaFYjp424LJ6y36RBdCtqlCAI8eMw8bm/asNTq7GYQ7KlvSUsyRT6mpJ4iL5B7S3NTueeS6g0IPINkEHVOmIFTOL
# DATA ym2OgFAvd8Nv9zzAqsFQeYuq71n9au+ISPLZUqw0bjzZgpy3SX6QI5pT3t6eGuHIgFra/5vy7VXzLe7lSNGHyF22ezwC9x3lf6Z3
# DATA sSa98c12F7W3Nw9+KY1VLPMdeNjOPGYVPmZcN/71J9SupxAIcQ7sBMYis/flRC0d/RmdGRUtRCmznVlSOaqkwOUkbaFOIdyEnK1q
# DATA drFoqIOcsaeUDIRnvCrn5+ls8dXWZxVEtD/RIbpFmH2x9Bg6vWFRegw8Nd+ED/JsJDenVdkKtLN8/2VySSMSW+Q0y5Nv1+FJQ54k
# DATA xPNsKY0Qyagg7ET85J+QVgot8c9/LABUBFE1y4UWRMk2epT6WL+arpcLsmerD6Muglat7A9JMqTlB6kKOORRf2UJnaYmqOq8uJVU
# DATA bqSU2zr3Q4aiPfduo4vcSGJkDJPomiA+d+qiWyQ/zQ/GIdCyPA6ukIjrJpcs9NM0DVAmc4pSDxOZq5wWUjpwo0VPFi+gF/bHPSLf
# DATA 9yjQ7V6tdvleTclzQnrJT4p0SuORwsBHKrmYxjTIoWuWdEf5ZpWnHS8+QbISkgFJjz70Lqc8cX7iYe2LrhCB7IxHwVHS/VXMgLWt
# DATA Q3cyazbxCGC4Y0C544r14MiGTMjZOUEOqX7kFuwhLbu8iTkud5VOxbkE1XNYxMXwK3XNFn199KA1vYLwTKryiIc1pm2vK/92shjJ
# DATA HOz3wXwY9A4qiM/sBc76701/CmPw1HUa4414enbNxKKvLhrYliq65imf2TNqfekPNaxBbUh2RNfrNGVbGkIanTN1LzhCgPrEyABB
# DATA +zGemiA81LAaySK6ilgDhSfnC45TdISpF0dq1c6Maz30ktQnFoMJIszUQmTfxhuL7ijmpDDZM2yrR2QAIOsRKUeBi/qIbU0EGUgI
# DATA Luomj5GsMPfNrrmncTpVxxaK7pzY6oWDrnjSYCBFl63w1emClnZfwivEma74d6UCJkS4PSK6VvBbyD7W2J/XuS30qKetsayt03HT
# DATA AbXPWDBueOm5ORLFY5kch/tQZMfELr3u0fFYiQYVua5aqN5qSjA8Oe/Bc3Lgw+/q2AMMzGAXOQJ8UIWz8YE41tX5rQAryVRgBwaT
# DATA 8XAyLrVHRxMMGbADwQM/AglA4nA8+VEbTfrmawQ4G8IosxbXK1ZGVPWqP8WlYOmK5arsG4Ct6ne4/PrDIWYMn8GbmVOFVtmfuxwz
# DATA HzQUkXR30eHEhciTMdFKoZ38G2xPJcaRNvNxB8ZZQ0XhsFRe0AvEe6BEcvZhGyOkkYsKErdaWyWpJ7o0/A3Ffd7XxfycMsZ4hC23
# DATA RUMzDYH8WRO38nCMGpqIvZvcUQo/GQ40ddhHxSoKPpVqF2lE2u4x8KRcO+WoRinCEVL6xx+zDf/Zk+tqZMz1OfkzjSj7oD3qsH5I
# DATA eqxaN+/UgYcFJQO45Tcu52037Q7JufeH9F/SS1BxigU8Hjywh6M8+3R9u/QXTQT/hZSPX1KalIny/utk98XJ0npIuc+g+gkCEebi
# DATA EKh/OTgSXGmhes6evKLNIoPgqiyFgNdxy9qol7bJ73ZpGHv+Ji7OLltr/E0V8yEtXcGUVrq+Fxfsfp/Q3fwxeWj8I/J2zz+KDkxp
# DATA CubcykUdKtipYSdg2qd0w1pz7U9R5gMzasPMvMZbw9rTrHBjES0cQ/sA6XQLvuUBLKfFM7q1VqU8qh8+/ymh/n7sKzj6GWv7SFqs
# DATA hbREN9ZcNgLYZ8lNus6sPs93aBPxsa8k4s1H0wDHkK/H1IL3wvNYRQexNvKv6dlZbZusTjVx9zs/RzSw0vK1CjKoi+UgNMmPmLcb
# DATA kdDkoD048qMx11tJVlZQELeJmJXLS+33H9x/o3Svc7l8r2b/A7UJhZEBh/kluC7McONmcKPntSPYNEPkltC3S+aqaJWrlE+adYf+
# DATA 8so6raMpLkuWr11GXyYFJrVcW1mpLV02ynmLd4ndS+L97xBS+xPranGGK0wPawSHV8d4AnPWdpOWvHj7Svf1R8GJvJ7cXtuRPfdb
# DATA 3OeoEiDvLeYA4JdiyYjpmrI9I509BGbnAVwrVZXfiWl0/1CGED+3xcNRHyZSX6Bt/FwNAR4+cRUhTzR8+YUOnTiIRZGmpiir9bd4
# DATA z+nL0hwg4anxz14eOau30b59jhj0pNVCN9XcAp0SLTQ1ELX5xK7qaOvdfo6+oinnfIAr2oZy0OArrma/INtJkfFIbM1zGI5usuFo
# DATA hrlonaQ/3BGuxWe2sUh/6duZwqIbUw1CF8nAIj9eoBq1TFRNwR77/7JBaQonU2gScEw87K/6hOL0HuPRpeJP8cbWcBwvAKx8PXGq
# DATA twiDtj2otBcMVI/4hEoA9jPK4RSb3J/xrGY0JQJogVFCaEgRwRzY8sl4gLPHd+zg8DAtMDQTKUSO70vyFIErtK9mAb6i0Eaihp8g
# DATA H4LhjR/bmPOfkZNbJFLRgxGKgQtLiIuTWbqSXJqefGt3r2zF+tCY8XLAATZCyWs+lwBxbfAxuqPRsBGNRfy7F+iH9kqOVKfUBDfs
# DATA LAcRl3GtRtCBq5Xk7eyUncgxloB8fxz3RjOJ/TQWJxs2iU7dpYyrdC0wGbcYfiIw1ka2/ilssk/JzKBn8npSjHQeP1GM7KrTZPKc
# DATA t3OOU/lG+pjagPf9cUmaQ6Y9WYPz05gOh8cGZs8u+fxn6DDLYTynpAyBLga7KO6TwiTlEMjbcSkGNKpN6RppTYeYpDrapZmuLC4u
# DATA stn94WlTIy9RjB97uVNpH+qiAKfNe0yO+NDCErVAZwFIf4sQEJS/PQcE66d8EughOd9SAGaqnbFT+x1Xv7q6op52+/uDSb8jL67x
# DATA m0v2J763v45ljLv8dw+9rhgya3fJjl+Mh2bi/n0sO0NC6Az1dUPL7FBMp33Heb/kZn1lSB8yDzndfak5o3O/Jm8iilHn3A+WDzJp
# DATA 3TEthOeWPOfV4JvyMevE7KE6i/HnHGrUH/ubGkoh4JLbZy/2VVsJrOMXWbHCLkUiFU12ps8ofdoT1qr8WbpruqbRanYpDiWWqEli
# DATA oPzzGzm5YVYczOjETXBKp5Wo273Epjz/WbK2uVFx1ucpomMwqumj5Huj9qkBbvhKEjlJUArBNljQpNNPYRRdoSAL3JwhNCKTmvwF
# DATA lmit96NzMO3FT3TQc6T/4dG6tji1t6azUHCejhXEPMy50XjDF248PTJOtWAhrsyOYfoLT34tefbPfrIlx3dM4jpwp+rjWLOyfbl3
# DATA ZSTNt48IrHKvUKuYaQ2EvtbazXc2bru4L/PRO5O/JcLgG3DsAOfBw7suxtsuBs7pDY6OWCdxZvkmo36CIZRRphkq7NszkCEeVtEN
# DATA HAutLBL8Cz6iovDoSio+1qgXHKhU50DDRughlU76PZQO8/FgOMw6pF3h5jH1KP8VIDAVuiir/AqCSNmxoYTPg2omve5JVxym+wPp
# DATA 71maDw6xZ0uLq9euvHoVOnTcHnXMg/Pz8/kQokG+UM5OPHThApvCC2b9+4w9T4jbZknrCcbK3k/Le1H9LoVzNnedeDcJLGoQJxn/
# DATA 7P6gNznBjAGCvlnlAGh2rUdnegPKyaj+eaMOq1yHUdTlQUHNnQwD8PLWoN+0QSM7++KJ3u8QOB6llZcstMdwQMfHp+m5gyfJYKCz
# DATA PzqPdoNfHxxnwFqepWPYYYi+nN5452Z1+631W7dICT4Z9ZLqYb5N0R2Neh39/nvIlOPULdW5Dsq5QTYBmBPydV8khZ9YkGlT5wyF
# DATA OR51CeX5KnOgo3FrmI26gw6fhdwGxgxpSoBKiRhLQwz4Y+zCVBMQywaFWCQIARXfWhoArrH0Wg1Z/hfcZOzZcXxC8R3N9MrS8sk+
# DATA 16Yg/mCOd/4Oh3l35wauo9lfqocmasNCf53S3DwLODxqdXNUup8m1bvJK6+cOTh650m14zy8+eZ5sJgrs9ZyefG87ETo5QVzzSdG
# DATA Dk7jtdpybbna7g27/exvGAig0c4WV9tXFpdXsmudg87B4dV2lr26emV1+aC9ci1byq4APXltv925du1a9ur+8uH+a68dLK8s719t
# DATA X13ZX15CU9m857ZoYsUaY31PNiUx/sCxw7/4F0fSommFIbz4KdDyk+wE9kx1SBFF/C6DIznWRiQM0uF+4W+va/IPxen4xeG00IXx
# DATA 6quv8iukbvjXYuGAireJgRauHvQI6Laaz9GfIV42f9ousRDILRIIpWBKHRJHRFEdkCjxo38djXso5nueu/Z7ZuCKIRSLv6QYWxXF
# DATA 7r8InM8inzYVS4GOUcFrhBS+tljB0NjzQkRnxRvaggMbx9n59QthnzTeW0xsoIeav2NIN4f/esq8YhrF+813bYTjwFl/L04LwjUK
# DATA dy9zLc2zS5f4213Fx9DeKwwbaMRiBiJX4BRKb3+vqD5yhoecQ8h5Hzt3MZYjWGHkPpaixzbOILzYRT/99JM0Q8h1aZx6pIcZGrFf
# DATA luvfjAf7XlchRcIHvFyuIcJcadR8XflKZQ+749KoNnj/jcXGUrlcOyCbeKnslYBXRfTLoTJXZlGZpeUIY7HsMhZyQyDtwSOOuaO8
# DATA 3LqK4FgE0lBrzdydew5pD9kJl/WRjYKzwm8LTgW/bSzXlpZqr8nVGHAR371zc/3Nu9/FgZ1MeuMu2tURJmQRuQrZeek1DEDH3gL5
# DATA aLBSUf1Zn3SG09iKOBccnJEb2FXOEEO4e+TCSP2v61cIxleRGanipDbq+F/zTHwy6/yvbY2wGleJvM6siijjl1eNnwVMB0iecaCW
# DATA yXqS2JnD1J+41twg5o3jvywnZkxTwhApagkjq846+d09yx2E0nNYpziSNNgpREdybpnIDkxqpnhrvTgPK7x00+GjtSbGSPYyxsqU
# DATA zQHMg9oW0UjktJIE34DwmjsfDY7q+WSIq0NI+rEuh5Qb7VF1nAfFfcW6IWSv4OuDwSjTKRpin+M6uqX24qwNKUNxDWP7aC9Qdvna
# DATA U7oLGLbHel8OpSC1b/cUuEswMoLiK16ScS/Hs1p0wVtgRkWUi942lmorS0C8DOmK7c+FaWx3DGx12k5jTCL2rDZ0iGEFyF+tUxe/
# DATA OypEFGk66XvBubtorbOPyAUrfPDggaowhq+AfdyLxET4StZIIFp0H0R2XTHEqw8jpmmpXeOLEu7zP0eWLNPX2XmygkRZ4baM5FRH
# DATA HtJLpYW//Kr9VFmU+SiSJ4snUXg4Qehs2HTEr5iUKbqgjcMTzTrC1mXJfvLwlOfi4WnYXc6/1UiUsSQdPOhnHaun5E6hFqs8pzJQ
# DATA HAtsrvnuqJeHKYamAuBfSCy0k4aeOS1vUtixuDy4b3jsAXM/7fA6FewgQMpdhNjlfTiBP2v4n9VSuexFZEWTmavDN1UKK0e4Dme8
# DATA NsBt07VksLlLgdc2WfvtGMTKXGSDDWJeKcdMNsPA04gNF4u9BaW2pBBtAccZzr0/2QA73RrjmGKVeaxc2LwLy4vtx2wxsVwddpI5
# DATA ndXDTneEKDwlEycin5O6BaWYHIE4S5wOEc/i376303IyXuCPrfWbG/wXpXmwEzXg3yr/QlompyQJ4z5zk2FAuZsbW+s3dtSvIJlF
# DATA JZaNAh+arDjwy0li4+ZgUuAnqETrtCJaGHZOuqAnGaUsMAWt9KCBi5V2vSFHnEgHgJkh3Qsy0JK2oY8uq73u32cIx9vuLIRuVmwu
# DATA bpqP0M2mU5oGjExcuIo+bvf8BATSXd20Mk7DlHBjRJv1aKagchbMgbj2oVKgBawGytMtL1+SmwQxV/mOGzF/ObR1R2mTpBuMTHRz
# DATA 5i6w4gGkE25evUbowvsi+RMtB+gL5VBUpv4LeMn6vnI6e5gKhI0CbkSDYQ+AxlHuioIcaiq1uo/NMTWp2ty5sxCRDWP8/FQ/FS/B
# DATA zrk+xE6C9oDLOLNpyPlCMaqASpcVDdHvzqKwfDGopF16Bg1JVOPiktwqrJsuyrk/nJg+29FbRWGHVNIkLnupmUy9qAvZhiDxo3XZ
# DATA hR3EfkRKly8IU8BaZp1Y3AQP/JJjEf4osQhfkivxh9HIZwo+pLGjaJLowEPlXnxCORrsHbefwcoDvW0fjpGfbPd6gwehE54CgI6R
# DATA EBsma9DroBj6wNvW3EjZUa6VqEXt0TCtBRvallc3eyBpgIPVd/CqY5UFLhH/l3YdhckUFNo5prqRRBq3cyfhJof5aCzMfWaCIzZj
# DATA k887Z5HMfbFNiNAYPUFAeKmpJzl+Bv/UyXNiYkmCJWdwTup0AOw5sAZZp7RbOuGVRqdlDOeWn9uDyejAfnAzw2ALoufW0633UkkL
# DATA TpFtkqH2HWoOKCi5jKuNy3J0Tvu3pXvEf5gdLL+tzYtzORr0MAdqut/td0TXRSzJIK/JQkt/1t+5vXbj7vZOa+vOHaLh5MagdRHQ
# DATA W+MiQ+oQrhyHlJKVUBetqlfipW65UHF/5KIzIxMvIX5L2ANqnDYEgHqmoMnlA67+W8kdjG0bH2fwf6MM7wnl1DLstfsgiopqQFo8
# DATA aZ8m+xkiQGadWrJ+PwOBXSXLlAqpJAXIt/e7PUIokex5nAeLzzsptuDOIPshUlsC9xoPhKZ1MTxpQWUcZfcgXqM/NSexylIv9WJO
# DATA GeOGpRqjwxjSu6mpyikuA4aOK0FCu5n6kBDoktZqqgowpSPFN+HeM09X9uxYpvlJAH+9vKf2D8kYIFnsrLdYZrmztbG+PWd9OR1T
# DATA 5QfGVS95irFR1oNje58yUFNxcwJq6l1rPOADpfKrmzLEqQcfdvPWXN+6zL2ToU56hWuLPqbqASXUzOnSX+YQcjfg+p4xlVZJ4UYH
# DATA orrbrh4iAPXZyjJGX7u1IQCC1OU8XiL2Lb4Cu2qh9sK1CE8x/dL71tpFTOgDOhAj72jkRuw0AmEn43ch9Ipr4bvNx/cdsX+iXP8m
# DATA bFZYCzIo3mgP1zod+evmaEAIAJuj7v1uL0M3uT3nCvU4FMPtkdd9WJd3mIDO2BeN4rcbyRnlSWkPy7XJcJiNaPPh1GF8R/ch1Ly2
# DATA 2VJJx9tDas0TgTDjREBodK5kuGtcgDJcBOwNXzjSL/zHXDb0y7pqIomF1YgVXyQVNXX1yQfA8hsb0/n8lMBugqayuI3qhduA+nmY
# DATA M+cOdqhFyYsLRv2TQ/7EVNDQ3DIyyPFTZnBwCwwHDTIuoFAvNoQ0Yv3C1KSWlSxaMLRzNfD6t35biLZw13KaLSIuoQrBCvNRoDZz
# DATA O+VKPLx+rzOp4S62qvHrqbX7B8eRbIgY3+JkQ0rmyb72/BPJVsmuxuRb44YliGqjdEFFRHlOnQNehdiCA2gksINK0KdGZo4X8UA+
# DATA gt2HkRafWtEgyps6AKN8qh7iDHwN8p9NWjVn6o3bZmoFJeeg12bFQURDQZYO/lKZluxPLVGl1DGsdajiolzpdgkiEghcYz3EzTJu
# DATA j4440yn/ZatcraK1EYPgpHW2r9Vp3ebzn+Cum6qsFqR1qfBQ96KYw7F0YqKqgaL+NSmVNBMnt7gjiwQgQ3pe+ePyDO2T4qvxnn44
# DATA LvFN7rKPeqXdaEbhrAm8k1aFHgjYDbXN+AnSDxeUTnNu0r7sfBG7HJnWLkAgOozKwNtKUFPou0acNyzZZ8tsRnVUuZx7egULWF55
# DATA 9k6dZM1N+M6fOM+UFDktPXBRfduRqSjF5uIl70OWZMkPkWfAUljEtrpTJ0F6iBMsi31KLe+0AXIvBw3HQY4LlUwFEaq/F6YvQpU0
# DATA NePbVPbSQiDiqD3aKIDJDTarOSeRbVsuxsuzlKuR04g7kxlnVdde/IxPnTd09nz+IVxbj1UiM2SNOX7sK8Jg9yeKrwQh+3SlUXIj
# DATA 4aXh/3j6vK6VTRqHZmKbvEtpXMrAOmyjZu04k1S2uItIhayvDbLRy9+76UaHPD2nWuopMys/xz/LZPEfsi/grnjoGdJa0Wx5nMCG
# DATA iuWDAWYjJOF9N0Lmplx4uJkULW7adM5d/OjlU1AaHc/VDeR4D6lezqDbmrwJ9hxOhjXSggvZRgt17mVleT5jstJIlK5J0WReF6GI
# DATA 6LfJe6ghI7ZIO26FXbVye6ZiXZFaP1OHVfW5g9qIdQFTCmc7RzTdTraN+3CnPdroHw7whkPXuJr8tvAVW2SnzkAMlQy2JTQYVxLM
# DATA 5wnyrw23OBi3UbkGHaFMuVICetcyySxULa390zHN2CIuHVZZwxgRF65cHiavJ0uLy6uXLi3TvqBm4NHV5JJ6HiMBOEbRcUlPTJJf
# DATA tA1mnZzUY3n7MEsohMvOzcRf1Ap7jukxsSMG5xATwWDOkYeFE0QDCudTFfQZNvLyA8pgKtYlvUaP+pPeoH/0zTSsKi9qPB+2R3lW
# DATA 2LYkWqdCCWdDgduF7dMgv5PymHScZrlOukcjxZOxGEVePQdjS5JqSUvo05e1Tyr6KODqtGg5m8t6g6ygQQPTsfCLpUX4n/Tx5Zdf
# DATA fhMnJuHEN6x77Q2Ougewy2izsPSbPBh1CWKp2x8PaOMQYANCSNzHTkM3shpUtuBwmyR42VetOiQHRCubyeKCziuqzuAATnkJ/xrs
# DATA /7CphseegqMPUhppF85o0z/EBA0i0+KpLzOVcDV4zTQO+3K5mSy5aKltTv3MGkGqokYyOOu8fCUE1/K6PdF4XMOvQUpt74McOxln
# DATA LKqmtVpK2WDbQfZLs4Pu9umg9sNTTQCiCOOEDXM30ijKsfSim7OQrBgT/ZhR2xI9YfBINnd5Sq/0Ju7HCA7WE/ZG6ueczYwGbj96
# DATA 3drFSZX3TFEPLDIXUDV9kBIKrHW74Uh96rbFPIM4n6VLrDyNTaMtuHna26igNJUkZ/lBe4gUALZaJyqNuVMmixc1NVtTOA0e/W5f
# DATA M/GGUxu2TxE0zaNE0ssIFJg9CW6C+cVFREhBHjUXDJRIuvmZWj2mE3AmrUEVLV+Nm/tT+oHX7fFk3O1hxoP3W5O8fZSp1awdov3o
# DATA 284OvZxcXS26fi10Kjgdh4fdA8z1hanx3iciC2zWCcNeewfapvtR+VPdynId0HnlXoWj4W8kc8AFNqTKbA5fnsD5N2C46n/fStYf
# DATA HvQmORXGRNR4gIaj7D7OdNKZsLeKOvs5e1UhJ6ouEHbLWogkt8YuV5yVpbsgfbifEnFnQL/G1M14cAwboETrb50J8vb762RxsLS0
# DATA xKaUxcHVxUgiAzbcMWtftPVM8m9dOn7e9nuYFNeyFrVBRuyihUY+qyRXr1xZuVqQy1noDdVSnKK5cCUfwIyNR5M+rkanIEc1z2gN
# DATA lyYrUUPxcmZaqk0yMhWUlfoOYX8clyKv89phfto/KKlyMIn9gQL91CBRcINpR5DhaYzrsfTHats4tBf+Zk9yC7kVrTXGawzdTlAI
# DATA lYOC4hOlfK2Kx3kUK32T9iNWjqZzxPtu2m83NtfpeTYa+c+F++meEFYEmqTbaFYiePRRaQlDOlXx97u9nlW8psFTtXcrPyfJUCaZ
# DATA 8MCgiDYQOr6IARD8FH7ShTOvOHoSy61wnf7Bow+7DLfgZOSro6RL8jIGRE9DtbaJB6VOic+t151u+6g/gKN+kDMwqSoMTfHhWrq6
# DATA cm21XOtklCI9nYwPq9cw8gm7kgP7yMl902iLWInfog45UOUetLvjkoLAX7boh9BKjNe6MZj0mLM6BMGXWWUkFsTj2WMw+kbvjZNl
# DATA iKYx8CtCvo2bnBPuLr3R7pPQAZdO75QOlnX3XNfODtYRAaJOUe4dBVJHfQmlJb3RUevUy4DabPIDOSnK6xnDBqxRiu4NG+3Zm5U2
# DATA 9wHq2uy9YaH7Dwe4a+J3W8HOsl8Fayj+x/32MD8e2IeCtKTQ/0m/6SZM4HwaXKhZQKNs4LWxp8rwjRPiYbKWCH6L2hYn7fdBXuQL
# DATA E4FjKAc8s277MG8Y3Urb4UcTYJegroOsO0T3GanvYHCckbJQja2WbMHcEejT+1k2ZFY5svK99in8F8jwYEKpVHgkDJhLCmZMGmET
# DATA VwOmqwaqdHd7exV2KRYmbN78EupwmU452L66M0IsNHqv+BVZ6reNjsDR+j1LbDdi0ZXjVNsmua1Jv088UGA8+3cNaa7Rzb9CVWqh
# DATA +vlrx04oWEqWOpbSxYju9ZMihCIehO057hlFRQdrFSZl6J62FeJPlFskRTMLfPRQ2Gjj1vWSrcsV7f2LOZFg9Z7t28IU/IIwBhTI
# DATA VtTK6s3xo2kK/tTMREQm0FKA5Yxmp0wrOqkunwFTjB/sKl0k7HKacn7oqsVdlnyqt5JR/OLki0K2wK2G69uLehMUzuofKb/Dz+eY
# DATA PqPHCSbRcg7HaepItlmLaDrnLODRXCU11lCYseVbguSe5kZk7neGIKaTRIUCxaSbHxMdTNr7OVK7XnbUppTNGGTjVma2M11ozFrV
# DATA ET4FL1P4k6Q0YVnyWnI7w7zc+QPy5SFqCcI+unj48taUW1/b5WmgzGlYRrXY60Iv1n8Nc9Y4Rvmn0cW1bDrX2RkKATu/InuZwNVS
# DATA 0l2ClP5wBtJ9XIOnThEpo9CXSukjL8keGh31Bvul9FJa9nYs6vKQw8I8AD1cs1IgzKq0Ag7JwnkrqTfa7cPNQFCeNpFT84UQmvYf
# DATA k+f/SN4Rf0BniMfhvD6NHZopKkWt1cBBw1pz3m9rhKKCYwm1SMNI6lvbFGApegsH/JspZj7eEY+f/+z5T5WZMOb4QnuMNgU5S7sE
# DATA 2ZsAGpAniweLpWZhqnSOnkXapyBGY6dQbzLdOmSaDP6z/JnKFeIsLUflUaYAXEeZhgSQZFw1ulEc+6CKOkZeJfqNc2aYp0NZCg+O
# DATA oKdbwWuoXOkOJjn2y3oMlAzVKqfBiSLWEDmGkqnZ9kng93EdMb+b0/WOC7ckgxX/ki7DIzZMukq77lGWj72yDPIVKV2QJ0ixFldX
# DATA z0mgwCqnH3TvJiQ4fUX3CBaTATA58S6Q1y/ZaxQt358KYdVYub9E+Mtgu6OToDUZFEhJ8faEjFeHd/WHozaBfkUeV1WiqHOWCdWq
# DATA 8fxwhmLauPuTfqeHeIxzu0bavXpp9tavo0qEp7RwRv/Zm5YnalK+5rwjzM4+VZmmH3OiNeuWQhcO8iXACXX5vGePKAUBVvMTeqaW
# DATA wcIfRcBPqugxOqWZZPKS9uCxm/jE6WB8g6kTKlvJosNwavCvFm9Rrxyzx1On6l/nSjHnzM2vdLYWGDSlb4AXQn/lMrI3oc7ANshr
# DATA OpSsb+f6RLGS9HHApxFH0sXEtpZiGl2Vk+HgAcp9gzzHuDFkrQ7aIzZL9LMHVmUsJFhOl8nmZL8HLBixPA+OB9CCEjeV6bDdP01E
# DATA 94JRBzVLo8O1dBly2UJ8R9YXEynQxrUZC+LqDTMR3CuWC4T9mUTpWA1SHr6muFdTVF+DNJv0p/jOo+4C0zxlbDJo+BYICmUiLRdM
# DATA P+kGsb0K/rrT2rp55/at7ycf8C/FuesHt+98586tW3fec7fkOEZ8tdrUNOllLvaVKNaXrNOyv2R9B+l8WyDpg/RckktHEPkbgST5
# DATA J4UHicF82BucnnAkaVEUtPfNSXv0Pgn+6ZaqOPl/Pvw1MSIqsb3x6cezptg1OGD3+gKqJLBHKiTZSHxW2tFip1mdftQ1KesE23Z2
# DATA U9UUO8K4q6HiwSlht7kj/cQO+Fo5lxEnhA98osW7NfS/43uYJpdjwwvR7fJau8N4QHxAzCGyTNOcbtqsW50KmcwlJeedgEjF0n+F
# DATA rca+FNRkTPhEflW0+LCznv0LuZ7hanOqiY/ZBS0MIcbC/wN2AOJG/0RJN9btor6z2/ezvxG2iWQPEy+6BuZe2E0T+jogSHY3FPbL
# DATA 3l6sVrgO3PTkcFt9Tf55n1gBh9MbYzKmJ7S856R71M+tMHiaz8toC0ns0C+UZ4hzZ3XUV6S2kgFX9Tl6ct3D56eLCNdLSYnqHFJa
# DATA ZEpGhtd+TawoVus4A/QhnWDxS0SQe+tmqyUqKQDdklDqS8pK+SErfBR65aOwXUS5fAIEPE+qvXYAkiSu7n+Egp8ilwCNyyc0lkpi
# DATA /CUpxQl2jhKdYHAoQV1KCNFj2k44C08SlU3u2dNa2GDKe9Hgr+tvUKZ6KpVyTrpHZkezvyKeCYUnWA7H8n9SWpmvCLj9Z178AXnB
# DATA QpVhhQykFtaGnXzC29KPZYDNGdYzyo5A3EH5IT5oPq1YBfnaHnSihw4eJqw+VkgFyZBirMjWKLQej9YEVrRqQIHiB38vEstlkAgr
# DATA EehOjdhYHbbz/MFg1KmNHxKQowUdVlEoXxUG5qrILFZEmMM/EF/LjftyiRv7/IQioj4dGibLCYYPiCTVYwU9MNMl/IYY7ctuCDdS
# DATA dNUwi6+FihQvC2OGmrhu/6gpJrSy44ZKhNnXrXAqIdIzgHRgZ0HHA/6djVvr2zjDAbNrhmtdLhHrCBndyUztDpmNtTIb7rWiG8V1
# DATA AnaAvHtKNOnkL3tPCeLdfid7OOPOef6zClKdHyfGJV2TLUq8ESPkabpnJzCVPUzbk5EuFNiqYxECMaNj3HHNgUN3alMLpmvylAkU
# DATA DYpfWyKMshaaF3rxPcshNZNxHA4pLvgTT2SiqUKC7vSEV9FU4bB1RahXcNZhnh8RvPAjh3czm4KYmYJ6y+4iF+ZxpetU3eVUMzNj
# DATA TlYX04YFLaTucw7A3/P5sNm9K+aJwgnF6fg3dxfhlTb3TAiIp6eGOyLPbm9wNjl8p8DriCjIUTarx7/h65n2/D9FgKYbwsgcZXPt
# DATA ien7wkK09iYmaGDezeFvkKCJyF7hxjyOz5x0OcGGXQvuznoA8QJXc02EWjnV5d3GyrJ7s8w8w2FMFq9/9DjLAvOOmPQVQEInnVWp
# DATA tQGCcVxguefZ7/Fl5Z0eq3Ouo25GXXjIrSFa4M514l1tHu6PrMHy74pPJFHTh6SdoqEl9NETlQ/w2dOQZ1StfDus8fU6G7UE07h6
# DATA qS5sNO5TCvBxectoDsJnTyuojdK6O/7q6bPPWbPPUtOTqFYu7CwyQjIfv5uDH2U8btn9Soifxnhysm1C9NDT/ogbwan8VEr+Qceh
# DATA Ovl9Qjb3N5bA8UQkmMfQt88obxYOnNMliQhBkoiZJREIlQ0f2H6l3Yxq74BNUOADz3+sZCGxvZPaUPMpVl5O4WEUrYhzL7QxDffC
# DATA qhzCR5NTSw7bI3IWPaK/a2ujowk2tUlvtCYITmyz1QIevNUqW1+iiN5qyyeldDDMRirM6OB4gHqRpuCzIkYj8cKoLBxIMozxqN3P
# DATA MaEzQYQij1MVdpu+sf9mAFH4RYEEKrl6e0RsNbmMVCVgvWpDkzH4OgFb4d9HDL/OxC2lNEP5cZWPkmRp7x6eWg8ckoUwocFDSf4Q
# DATA PJfOc9cmwyOV3RcRibvjqpUaHhMzoVbdeqTA46tWCmo0VlleE9SgqE69x8oVy/axGIkrj66JpxsbqkoH7MkqeC2dj79U4+C3zmSM
# DATA EaFUr6UBxTHrrrIrs4pROUNEd1m1quJ1rxcVUAGVhQWUC9LUZozMaG9njxcvbsOCkZzWisb3K+7sCeGvFr7nhS9+LxuLs4NN7Qsm
# DATA v8in1DQSBycMghwd5U1Uqk8dG+y0aR3j8FSzGoUlrTNddaK1C8qbcyPWsmY6o6e0C+GzKuGvwIdtsqo1U9rULc7EPbVJgqEe/Ol1
# DATA IKBs9YRRZcy2K0q8umcNMfeyIM5sRTL/6Aowy0PxItB3gsUbfEppZ+dsVqHlvugM4WVSVYC/L1AJ02x3cxSO2h8o5XubTp4il8ac
# DATA 29D5lM/9fL10eeugy0uLM4kQXa9mv6mUyCkphSRdk66R385eqQvNNKbUKn6LpjUjeIrPvpSlf7B0btBe8FdNcyQGMJSvmgL3C/rI
# DATA Ao81Uc0ab8TLY299poKUxT5GDxHrEKP2KD192VNOWZ9pc5qPXk5NbWCXETN6c+32+q3Wxua7V1u313feu7P1toJs8gOvY8nmBRlF
# DATA iKPBjol2y/IsKXs5wClheJJherncYaVZiiqlBG1D+m7yB7MwXO3hMDw8meyVdvwJeo8ppPH4IlrspFlEdNNuaTDwvOQv5vQqhelo
# DATA uPOgzJ1+XZUkWPM5emwxPY1wawU1+rlA4nA3ftf89baMau39HinrEFliPkwwQh4z8FdACtZu3XKxwhyDpsqjSKIxI4HYr4cG+ozc
# DATA 8X34dX1ccMq4vyYztPQ/mhHJQRdwOqFx7c0ooulJOAdkB8HAKAkkjm7aKDuM5iYIDfPNJrpaxHJLzkkN3EV05k7O5CnsCIoBkVJ8
# DATA uvqDdPrmtCUgM738oIUvM47MqBnMjKn1+WLKhTa7wHkUAYEJn9gCvoe/lwdlIbZeF+ecWquI8kPFDkwfZkz0su6USHjIBYnGVCHO
# DATA UgRIMTumRBVzh32RRXSlViu9bg6NjVvyoiVXch67BEOqST/kE3M7zk4iZmpSy63JhTzgvV4qzzOomJbA2qOFePZTh2j24cUuHk8Z
# DATA YJ8VfNGSF86NPGVRi+Z4eid8/YNtXWKO2unGRehARFHg0xjlg1J0gG2SwGwX4YpIdfPtPHoizWnfWsFpZP15xbNbGTpjPjPRP+6n
# DATA shXDBJSmIyRXlyMETCTgVmwD2VjaDskI3OenDa2SzBqB5xDMTtHd/nAydnB0yAOpYYyvKIayM27D8Xukl3GekiPkDHGdQn0pJsTK
# DATA 51e0zaYprJz8GlRqrh0015Gd2pyc3vm2qy9yzDqmheq18NxyBxwYdSpqdYMWo2IdQenXDPs+YhnOmChXl2qtBT1v8fMLkRStOm5M
# DATA 2z2qVGkWt2Cl8oqSUZUUAzf3jLEG+trpPZTSLSk9rachDaEf8uWMbhn9us+FVTBTCOEyqSKxrXnRGZSEkn6f9XVNP9VlrXZ+kFJr
# DATA Km2ISskR6f16PNMVCkAw8OtxRzzk/bU10WrWxtbem09YLrwWtZVj6hbhkwvFStNOpuZ7OVkb/2CY+XBuURE1Y7+EiquGL2Vo21KY
# DATA QC3epNPF8kU6oCwrc/ZBZeH+c3dj5lo5bc1cMk0859AZzGyamH5sstjlmuNBdXIdza9YudSm9kEy95k1mMWwSf6r/NQgE8DfNfYm
# DATA 66P8UFq0ckm0iL62WtYZk9jiclCnzrfmopPWORHmFFcHK7xnHpBmDMv+glw6KZF5GLWnO1ITRwj6URpWVK5VZ7Ppz0xXOUjWxRi6
# DATA br3XwXBXrkQUkSq3Kf4shRTAzaynqW8snZ2xI5icAbMkMvORTnvX9BpQzyuJk5vPKuY8Lwd6oFl5/UDspZw/VO5Bto928NLQvzlg
# DATA Oh0HTfvyKNr0bF8O70t10dD70lwMhM44al+OUwk2p8e0psApWETUwis09sJuhm4XnWygwpCzutH+wH4X2TvRfWY/tBM2ViJpEov3
# DATA S7jwszfNn+Eud6tYR3C8TQwb51yhM6qZg1+5/mLcgvJxsKIjpiVHaro5P1SdgvSEAOZxuTKStHKaQYQKYeq9eVPw2bgG9N3ULE6c
# DATA r3yqHDzb0hGDvItluYPGYgntivNwNWXMcYytGctDX9piYpC4LGC552bGlepc25+rlJ9oRg7oaR0OzD7PfmOiHcjF+Y8UK/sxujQ/
# DATA nZ5BJUgHoO/TWZJ92gg2tKQ8i1228Zsk9kE0Hbr6CglXgzI2lQy3FJZiAq9TPLfQ775kvyrHLByNpDuEtUHrWa071FKg1ogiwekC
# DATA 4bMwR4omiXCMgzSigVlIVb1XAFMuiUoxYVOYpakogMxnxoFK3mfr0H3USnFQ2TQMeq7BCj4rVn2Qv9YFbLZeImZlO254CtKUTewN
# DATA 64Y+D5dMvF6KqZZQICm3FkicViWzpceFBWi3RVup1aLht1q4SVstmQAn6pO9+ewcriGcF6KuERpXYxqTrs74vz3/KRzeTzlyqsA1
# DATA dGYcETUHlAl5+yay/wxVYoGlEfTY9mk+zk7WH3bHpSVnECWTf7aSvJ2dyl+YZED+1JlqCefpb7fv3L5JQG5+ztpvJRukyqSkbd3+
# DATA QW/SUTialIktbyR9wm2h8Sej7IcMW8WRnBTUPen1Emyg9g1PXy159u8m3vv5zxn0SUB4dNhZxcWB+hnHy1t0mSPQ3HSFz3+GeIUX
# DATA Wo2/+v/V/+Bw7ffwqoXTUxuefiNtINLK1dVV+hf+5/+7eHVlRf9Nz5eWFpdW/ypZ/EtMwASDsqD5v/pf838vv/wynh8giuyEocLF
# DATA KTxbZXtk3XQXgWhHWS9r5widx6gES7Xl2mvLtYWFnWOM+7ALUsLfZHwM1wNBlEpQIQFLd48wyc1x1htS7OIxZQa/n+HbweToeIEK
# DATA aXk62bmxWWVk7sOsjch3xLUjroLpIxoX8Okx8JLQuwyjkdDfoFODvmUjgmzowE26jzcoojf2B9qJ5MC+GwgG/GF2MGE0GURjRBaU
# DATA kXEXEJ191k0UkI10Z9Z4juEusjud/oUIjRPTefDD/D/g/L969cqSf/6XF1f+6/z/Jf6XTvJM+Or0+sICHIR8nJwlm6NuftK+0euS
# DATA Fod/JecUBEfHupT+zZAe1g+oTFq+Lt/+8MHYLoZcyINsny1xZd3C9o07m5Ru7w6ldiV08L/PSrucKi+nk9NQOSb8GIK8gUCiwJNK
# DATA II/KsBfEUcn7vCHxDcUFkMOHavawh4eTPsM9jbJJjrdjaTR4UJbEgILXCk+Sv/5r/KcmeRMdfA27IYqUSqG0UXfiZyBgwgStjenT
# DATA PrJSH3yQOC9ep9TaN5FTL5eD7/MDkAXyGtDVIwSsgEp4TtWTDz5wWPG5vrmcLKlRSVFhDHM32rHBWZmcTklNyDKelujrpPl6tCr6
# DATA XYaZPl9YaCMiS6JnHKTD+10UQUq8uyqU3kglB1ZrgMrtl+o/2F2svtauHu6dXTuv6r9Xz6ur+scKvLj2Wnt/z3mi/l5aPn+lXhtn
# DATA +biEreD8Yw4ga+Iw987gUKUmfok1w5gMKMXC/FjN3beTleUyYlLDzsB1E8DgjT7J6+qe4gsGvuvAoem2MU/hdYXQCvuG99L0nWSX
# DATA Vz7IKEyhq2fC01ZrD7s7eOLyGuIo3u13fzQBcS95gPdgA443jfc8OZfG6/VkK8sn0Dal3kzadGFXSRRTOI4V5VKFzdEePVW5/zCb
# DATA CQ5ngPi3o+z+4EDu0cNk1D06Huc1vWy6w7DNXtLnSz0tqxWmyfenUpRYCdGS5OC43T/KOteVUZ+4AZ1FzAHp4PgOHiqnrerBcmLt
# DATA TTODsKAFU0j4/Dh9SIsaVg95b+KaVRJ1ahvm0OJ/av3BgxJGmi0tJpeSlatX4L/Xrq7SPYce0XQ0GslurVbjAyRBns7a7CALNeh1
# DATA kqNRG4bDYhlI/jDy4QCz8WBmbETunADbBOtAWPUa4bMGa4sshaptwCm927h72gca6JPQzJ1FRh6sS/t0fKoS0HdHwgbFFlT9PRfx
# DATA sOaRV6Jg9pWugvfuGc75eYVW4kxmz5q883NnmYVYw5VUQ46zdCZLBnfeCJetQYQXcbJ6GOi6trlhaQW7bVjMd9A6d9gbDEZEQHkr
# DATA dNYogRiizlPa9iVaTP0hdKeAwr+RnCFKahttIw1MK5CdJ7ChoGDQkvo4bOi8nJxXLDdoJEIVONPt3tEADuzxCYzkrW30P6I9NIXI
# DATA fmcw2mCyFCW3CDPd75Cu0aa8wUN1oA567e5Jft0GzIdu8VPEnYZVYB8XU4Vp6kx3H4+DDGAPBgBH4QBBC6Gq+qVkLel0Dw8Zj5us
# DATA NYS7DCTnfdjxhqxi+rAcyBieRbWFa8mlenLuWEilb7B1+S9yxOC7HPcCvpArQN4T3Wza94B1A9L5+nPeSlajznkx9H/qybFJv6L8
# DATA WFfDHo0+Mfa8OIxPWSd/Cy5nqx59R5vazsOTOON+p93KHSD2scbmAcrx15nA0gCRVgDy7dHRfc6Y3sR8E2p+eF64dgTvhHMDbMiZ
# DATA uykjMzlgzhJNRRNMWFJinveNGlf1LmtG36gxu/tGLR/2UK6rpYiZnrzxBqage72ZvIpnPLTcdNrDMWYdx/1Y0rwxob21h8M6qdx5
# DATA iHldMdbyUXV4lJZr3JvNo3LpLGq2gEH0Ge5ymzZmQ88TXIS1m2s7a2+uba+37m7dqoCE/7CRLFdm1LPDEPLvdHvAGzeA9LQWEfi7
# DATA 2+ll3qsVfhXUd45UKT84zk7aPHJovVTUrXItzxCberM9asOWYoAN+haWFqY3pcjuA6RpbktIQTElHex24AYiwDfUtC3PlGSt7a2q
# DATA aIwLI+hzIDfFQQ0Yni6Sme7fM6ODLBKyIkzeEntcaXggyiV5No0Q2/NknFa27765fWNrY3Nn487t1s6dt9dvt+7e3bjpFl/b3BTH
# DATA lkqQomNKdVvrd6HLVKlRgNaQoygxxwXnyMstwrp6fivB9NanNKXqANIxA+pay3gqi0C4n32OjwjRE31ONCrKTywcJDKofUG5xQ3O
# DATA SICZEtca/+rZr8kmF0cL9RGuahR3p+buYXd8gzxEkiW4lqyRCnKkjFUI8SvkcEnHqcTSDp9wvNoHnBTvzGyBSmw3VJScfH594S+g
# DATA /2mZ0/9nVQVP1/8sXbm66ut/V5Zf/S/9z19K/7tJfJRZe+UVTnmJUM0K55YkikB94khZWQckMEpeKVYgpJRXV9UvVASpvwf5AmUO
# DATA QN+3XndfmY3Ql0QVGWXqLzT/6b91Ahn1ZJydDFG+4wonI7iS9jnsVdWKDkF4WS/oqjmKRWA/2AWRvL/JQ581uIedeeBoFfqs+X37
# DATA zVt3brxdNvk4EXW2w8k4O4gFIUnYOCOnZXdk/H7CqEX0fn7vpfayMCqxUG27tbG9tf7dko0A70DCq7y3mNApluHIGBNL6cbtd9du
# DATA bdyUWwVxU1xMNA8amaHwVEPIFksKhrNFmiq4wDN4WiqfRzHqF199tTyrR6YnrXfwtnpzvbW5tfHu2s66k0iBriaZUJPA6oqfwEo7
# DATA mC44gQ+88vRfJ38aPZEtEi3sJCayXAboLbkq0FL09AfhQsxYBJWBhbdrLXCnlU6rbcxeVwz5rGR/7R1T2F1TUvWYw0olO4iMQP3G
# DATA QSwvrl6j0O179ygZl10Wg2gHo07poIz6sBV8JD+BS19afpWjR+2vyvNMB0d3EzdFpcUzxPbrogBP6QhKBBRXHjpGqMlkLC8fUIwk
# DATA Sh8P0M6dJLNZOrt0SZwTlMMVRQCF/lbnwck11clcv0DypPhsAeVZu6Xm6vbau2sbt9bedI6xCnDnoGm71dv8ZjsbowInt9u/7UXF
# DATA +7XptBJEHmz4UN0cDh2fCYkopceDnBTy+6Nuh6Ac0j762padnBHUBitE/d7CU3baxmQneKoxbbs/06p/sZxL6e5a9e/a1b/HHAjm
# DATA z1atugf0CzbqecqKvQtNuiAPFEy+2Z5Jig6bjTrlCdCIpRoiVrYoOVmpH7YrnJ4MWSDk9zfvbJEbO4NwaP9127PIal//iTl3qB/2
# DATA OeYAacILkD6qV1QX3KdQhbpVDWlQxxDe1Ehys9cbKiNYKYIn0GQGi+JWoDmAZ/hb6ebUb4Usq37/aJJxHi38cThqHxHzoQvDlatb
# DATA JUR1bo1e4uUPtGHxRUiOO7CXmmosOhJfdtu0ut/a2dnclpq31v+3uxtb6zdT59bROtuR2dYVVTVQ+s2tO2+uIxkDNov1FirhOAgT
# DATA a5Px8WAkMmkjSd8EgRrIDEEJ+uLfe2vvrrfWNjf4pgHxggIGoqX0TAh87XsIX6t3MCumpBe76feqIL08aI86WQf/IjevFM5TbRH+
# DATA 31J6PV5yczQAar2X6FlFacnTWuJWJwYN2+Oxt/dpRUlCX8O/bzDUXQ/RBio6T2jOGlSErGABjb6r0X+x3DXUqoJErlRDoloj5Xqe
# DATA af3aYYaEY8YcCdw4kE8ZKCY/EEf9lERf2JSoi273GtwN/sFaODJsqYZrg/eVPUn2D8dItQ+wA6xXQLUrMnnNRYSomfTfz5u7e/gC
# DATA yTB3u8TDobdkkVHV7w86pzCZ+PnlJr0WU9b17mEJn76+eonyIeF/ymfOpF2P9EtVDD07577UhpjA9s0JKmxryJ+X6DkIw+d6msmd
# DATA rEleZJwlXYrD2wPgg7micm08YL0WcXPAzJnpYt/ODz5Qmlr6/VKzmQ7IskyWOi5U00vqldYvrM+iU28NcUGfWbcKeHGuMkkkZwc9
# DATA OINq89F+xLGfL5Roc5fKzdf1ZlbG7iYvG1H2envYrbMxvK6N4eXrMPCS9F89Va6bOAJRTZcjA9BYQddVs2IAD1stMpVb30L1eXNt
# DATA NGqf1ro5/SuIFHn5DWVYl39r8i98C51/yf0I6ynHums3CZ9hud3FvTdYIz53j+vpZQrVze5ubdxQoSmqMtGuA8Epl8paZQXr4uur
# DATA LF0S+zBa8D4a2/4RQllq7RSW+opdFTlZwWf8NKqZosuhkkAZgsfE/DycFYx1YaYBQvG38YIp+Zin+4Ip89VWzaXrSGXIf4lEBiiw
# DATA n5UkLsbIASLAyKUDdIVD8SvKwUpYomIJKhQypA1bwqBH0y7LzbXvrrc23sH/hvwUidZK9K/tZCjYt0enN1WgUYlBZjBZscqrSTuC
# DATA hlxlEfxw0AMC7eTXUCF8/Kos0ABKJYZRh6bDwpixCpTSH6SR+6Bps0+sI43cv1TKUaPGWPaSrISThuxFGPcgPQ7ZwiKVF8siLP77
# DATA XPb/2967N7d1XXmi/Tc/xbEczwEoAHzoYQcO2qEoWGZHIjkkFccNIiiQAEnEIIDggJIYmlOxMz2drqSSmq77x62p6u7qe2/dvxXH
# DATA jh07dr4C9Y1mr8d+73NwQNHudIZILALnsZ9rr732evwWfzVEf3qQy9aZZEOpt5C4dD7cJkKsdfcxnThEfJY5DQG6UQ+eFBVlNqDI
# DATA pgSehMfhXxSVHJwgz9OeoE2GCaoQrJ6IA42Y2HFBdUSfVor5Gs+5DsplgnEtl0fi9IFHnS7DvJpwjNSK9JiUtDHA62JCkcBiPQi8
# DATA 5IJjIX3Jlau46VRu5GjeVl9d5/G0JQtUv7K6Wt/ebr0tViyIt5QjFM/pxHZAT6iRizBTTxrz4RoFy9qivVa8L/hxtwM69idwopdj
# DATA QtrHN6PkqD0m74+I0hUJDnRq5GAG7mc4qlPCNjhBzOlMrWFIMc6AaAdSsTO8EL5Diz+uGj2LA+tePIAdPp+TmYegLN0oYDmYdS4p
# DATA yLg5aoaJ5Y3vcr8JxkzinwQLGk6OIDlDSjl2/jU+y5cifEmneDIHpgIlQW4Mech/RSX1lWNlgbJgKxggkSBszmKcKjEYZ+fncgeh
# DATA DlWdJLoNKxwNDgxn8/OSFYfC2DhvaiCSrRTNz9P0nQcOy8bQaXRDs2CCbDmL0WFKNF0SdAx9F7/hz3kp8simxDSjt0r33Ciuma3m
# DATA +y1KYDh9CYr9UuohHkGI++P17ceboB5QZ01fEwRZu0ywOAWEWLJQEDGSLqTsKWlYePmqSRZ+QBWl5oKtgaRn6ilodVBTKJc/gifr
# DATA DRzwhS0tDzTI1DOpTcmoUd5sQJiXrFlvVnTdasArNYf/5Bzu1Y31tx+ure4EhtkcXYxkOxN72wQUHX1BK5SznaqvyneMcW9PJm3g
# DATA XgBL4lMGYu7HMvmlnS3bGAdZCA+B3TN502/neVagmtEwcKAtQMl40BPvJoXGvK4TBrlY9Faz6gKGg/HTlsMIQh4Rf2haOfeQ4Rfw
# DATA Tkn6AHJkYHXO5l6KOCl9GlOmwVvEXEA6VbRXVfbu3mbLAb7XiCnSARLrORYFyiZB3oeoNOMXiCc0U2RFahPUWZIv4NpuesVx/t5v
# DATA zf+foz6vPAwo2/67vHz79duO/Xf59rX//7dm/90+HeyLs/cAjIUQnEKeNrbn8XDcO+xhauW2meOIXPB0IgaUr1Dgw8xSzyaGdZev
# DATA cI5caYw92B9M+vIHwGqKN+RPFQ18pTZkOPBfxlr8g/p7oKD0Y9/nVra31x6sP6qv72DkAwoikKhoHP+48FaV3D0a0e6kebP4lvc6
# DATA 3pivVea/EwMfqzwCi95+v50k0X1cjrTV6F1HpagQ40IMcTAcH4MzEnOsVFsfb77mMZxYI1v56O3ob6M7S8vkV8lOWZAwejfZ3X3t
# DATA rVd3ny0ulnefLR3sPnv9oBkzC/OseGbTY+poi1XrvD06ZgTm0YY9gq74xggjLjpVKZ/TlsDgOWQuQIiX6PbtW0HzxOwdhDeph6qQ
# DATA CumhCnGvM2jHaj8pVvqQOJhN09bp3AqI568FKM6KCtbEYeARAX3423be1oNKAGgC6wKr7x205saVWA4Y9k9cgr+iYx3KawcukZCj
# DATA EnNz629o8HPy0oGKut8vOJnJxYpZfCa9YW9+AN/EuokB+ms8KfJRYqxaYDhieqUjeotfQ4PtfqIm/opWv7tL5/JO8a1c9V2C6jm7
# DATA rLRVNarlpaYkY0o1KAcSLVdI/fKenJe+dFWBabm9SNNSieXhCn7TEVBnrbP6v8AdXyn/vehspfXfys2b4tKCe604T8MOCQVn7ykL
# DATA cEglZBQxHG6kS82IgkYsuc1MwIuVm9wskGCXz5YadwYYAVzJ02ZxOlp5G47sO+/EgeV3FW5AvEYBfmd9OHkb8H+cpQreNTwS1ZAD
# DATA qwVeg335Rv2LCrM7GC0u347m6Y9xdwCQYzAbS35Kbf3U7L5Dy8vBg1m++cXcn+1J2/UZMrpwM1oqmosNHi/a3bwcbfF8QnliMXzf
# DATA kYhgcfRBf0ieKfZykL4qFRXwDIz1/XiKt9q7W5IoV7fqKzvTKLYkzxxp9NW+mUJfAbe0VGJTpPRys+ipsVGWhBia/fe5zhJfg761
# DATA 6j8S3TV+r9/zVKL34N3e4HBtw1miKe17vHl/Zafeuvd4+z1L0ylfOe11+x3mezzb5txKrySE6gCXpKSAxJjpmKRIk7BcdAo+zMhE
# DATA gPqkK8FUA/qhlOyE6cO+vrHTerSyvvJAqY6UvjAj/bzJrtV1n2frWxbj1jVYz4QhDGehGJC/MHt9CP6UZgMRpYxnbOC0OZM9mgom
# DATA KJgxgqTUsRR9r4asA28W4dfS3TTxxCmLBXTYvAOCC23Q6Ki0VFpafkM5KtmeV1htqEKjMu5vWtP5Njb+jUvSC+nga9GZnlaZebJK
# DATA goB/wxALEP7xfE7DDWJZ50q9Q02kHKHYWFP8RbZpFk/PuJuAEkcyGIsCmDQWKm4KnknFtKQ8HvRCwDvZY7i68WhzY9tR2wY4i3+6
# DATA Yz0uRc5I9XwxqO6bsXotDsF0NmCwQF+H25g9RPom/Z5zTQmKOIMZS4KWF+wRkrhrs8Qdh54LGRSdhKts421JmrSyl8gbZCttNENV
# DATA WV6zXE4QG8ytqaF+2OXCoBAKCLrf8TPhsgL0XMB3GwRA33TUvXhPqrvxGIFXfCsPzamsoilXhLxgCUL4LEhCt5Yvxw+kAKQBQZl7
# DATA 8mAyFUlLoWgDnvZpsSm1Bq7cXuIAjrnCMnJNHH/UTWslDQZGonEXPWccpW7R2sC4kPRaJLQcP9gQ5znwKuFTYk1ws6ViY6lpOZ9L
# DATA 7LhGFQ5/4Kl4Qzx3I75h0NFPT4YoGtCDi2bGoo68jB0p4JMlKbKSdr3XV6/C80KgraomsKs0RCsusnolNtkK3PtehMfKApYkj5Hw
# DATA w0xhH78aF3MzFvtwaI4cNXOpKuptBhQW8jFQRuGgin0QdWmvSuUTRjTivdpSEQffGGvTSYvJSiahKUwjQ+3pgi3Q5Ehrxt+6mvb8
# DATA +jQqDaElpuFUk4RKLa39WaVHlbeC/fbRgUVma7Zq561Ml1che6SHDJ3NsOlMKeQx06k+ZIDN4OeGX4ltmg1hlIL2FRXQUGcYY1SO
# DATA Az3TEG80taeSmRzK2t/lW64SdW7GbZ1JUVZG2kTUa7DkfNhFfSDruCucFaQ4F6YLTnpukYdRGxUnwRFU7hGpYATEib0YdLWYd86p
# DATA E8mjQkUQP5AcVcI4El/Yi497SYL+PtZiOouxs0KE406LgwqFLopL3LKj7jNZgUyfS8/3OudyHWq7A4etEKZHDUMAGEkLTkJ81sCD
# DATA kz4t6DOqf2i2ziopq5vDCtSRTOffIWSz2gyMwuSf1Al/7RsDSDV4OhdTmMNCDHN10p3wRTwmySlAJylCqt2Sc3Ae0rbQuw3/6SYU
# DATA Rw1q6Hls5pcY31lZf1APMXa9omTl1GbKDudc86nPEnePhx3Aleto+f/S7DSLlTopLVmcnUtzjMlgjpeUak1EaH47SEhTJd2ZmLQr
# DATA Cmfx4hA/lmfHFJE6venpO2V6Xyqj4aggqndDhTypOejt55eHG4WUQ1KfVxkRXQckKsR7j30K8MDYOTkeJcrlrTtIwJmonez3eqT4
# DATA hig9ACmpLcuc9DncFrkCZOYw/ntx7DkohDZSXAOv2CcJkl6UoGeIymz/g8pSpjGV+riBZmEnexiUg6V5c0+r3nkcyEwMSU0Z/vjt
# DATA uSxKUnzkUh3idsMfFYYDLrk8NeKP16jQrIEbFxShduRX6MTsVyp5mzo7W++5J375dJ6NRWWSkwpFupAssH5QnCFDqWXK0DEwk6Nz
# DATA /O1CEXZzqyFUjq25o2svp9LlcikLCKiIa4vD1wF2hDKfJKQRSnGs0fncjtuD3gFIIZzpTXsYNqzmBZO3ycRceBEW5jOcek4Nh6lE
# DATA TT1IcN9y/Hh1QjhHEjMKKpoiU65Kzj2BHVtbUttcd3ByjGCnBUk0euiaTia6CbpAG4oPX7uuKyjoTbcYriggshrkEzIB4swCHRn9
# DATA Di/QWWQRo9KU8UypI0xZhTBNMKA3l+5pFOayS9eDOf1NniqZfdDWW0ojRjvp1vErxAF6cyipYwxu6ImQm7nMWaeKUJkMzlVNkxWc
# DATA kc/e6NGWezIgVf/c7Bt7aGxzT442rhpMVR0D5q3zwl8HErjl/3fcO2R8vyt1Acz2/7u1dOv1Oy7+y9LynWv/v2/j8+orCyfJeGGv
# DATA N1iAoInR6eRoOLgFUWIbo0lZsAnOaQyho+2Bhsv0cEkt6EjA4nS8Atmdrj0+RH+7OeUVODolbzzQZMDKlZ548jcF8v4MToMv7Qbo
# DATA wcdApgKJJANeftP9Ak0vwrlLJ3ALQtF0ujSkYkfTMf7E6frtPcH2fCSEVQZA1qq0h/ikFfNlWm2pIGU1rlDAkjwVyvQsFfDKFhPZ
# DATA Eq8S0IIELIO7uYsxXtVn4SmvylAJ/apnSzZ10Bzfb3SxBkH/FhjJUXuMeCTLCo8Er5iQJOIC7Ik6bZ880sou2yfcdHuAQm8wM99Y
# DATA SW+4O65tdzoeBdddTK9cGpxyTjKdSMnqxHAabLco2UOvbMJsABK/aDClCZuuZ4yKtPvsG8q0mqFW4ybVVGo47myN/5ZCMXfKOF9j
# DATA dRwGUz0WK7MGq9A8wRQlTo4Mp2n3e0JMSvRCc4POEo6oxMDLS4Ol0GUVSyvDKV5qOUstLCYWQl219B+lJEMy2kGfdeYLsjeMGEKd
# DATA l8ZOiIVynri/vg0gK8YjPh5OFhZLaXrP3mGnWM6+qaFkZ+AP9FZTnf6lapkS+ZHTuuUUbZ1qrsIFORX05MwBPTn/dkFPcjgS0rWC
# DATA bnrJdlZmoippV2kwCd6+fcvpcE37XeNQvbFYTLeeqExFKdyC5o+yJE6GlKm7gP8aJAUKsydiBIBR26u1xGHc2bg5peB9rIVazuEO
# DATA NZuQ7CUSCvhEolSsUwZNpFiqtXGIIy5q0ZlVn2gcRqfRuuZgNxlmy8EHosa3tzbWd1r19fs6GR+acZ9gO8VrxXO3RQOu0muTspGB
# DATA SNcyogTR/nB5NjjnBB0mXR7vS3BUQJsXkhkG5ResdlI1r0b3kWVITLSEfb/a++NhkkSYoUAFe6sQtskQAc/30bcSM39yYT8BGH64
# DATA JV/hWFvCIBDXKQhmrwuCL/lydggfvX281zs8GZ4kHJfLUbQJezLDW1JDaQ4GBMjjDXzeuFZjeqSA9/DhmCH5C0YsfsEoZ+Y5S/tg
# DATA +5CaGuTE4G6sHGcsN1WymehGBeYtZGVRgcd6wUtaVqObsbAOwqgEtuu16gXzULcnzH3CMaGe+luvMjFdCvlKVQKsC0CznqRjdwVZ
# DATA t1qYVh/Zs1TCqScep0wMVlkjmzTh/bcgDYDldy9Wy0l/opWASZeAFUUztZFao9eRGY1rMRPoAS5oDsFmDTMMWlLn9xFMWxU1fDpA
# DATA gx8WWRnzQ1VyqVlsUp7Ho/1xpTdc6A8n4Ee9oMOFPTgYy8nFGAQiZahrysyOu0IA6fE5ym7UAjWqvKQ8f6p2X1CTpl5XIoLfSCvk
# DATA 2b99Pp36oPD8+ye6jekfrp5ZT/FUup90j8FBLXSGdSLICx74gMQjkOdGdUEFzlMgOdThG4flHZhIqIGHFwjYdTME1Wmng5uis8qA
# DATA +KVaFUqzPB7YG4OewmjmWl/wn04bK67KHmU0v6i8wAkqBIKNhdgNeS5RGqkZuBvip7smxaVCY954qUmGsBrFju+3R5BFrDU8mYxO
# DATA 5MUJ4U7Vlt5YVEyT+0ndAkWoHiAjtSjH+JP4a50poGrD1gY0LHMwRfEIT5GMkQlfT1D+ZSCUZDKknwiHIsFQEOLlHOwuDJ1ieJtS
# DATA 4hn0/cJWU3ZGjHcygHi67YSA+wt2wqMY8rud7B9FxokBEkK++PnFx4CTFF18/eKjFx9iFklIOvnxi19ATsjo4mOZUTJ2oObBhf79
# DATA gWAV0UG/jT1mBKcPMZMvSx38soR+QmCmT7DaP1x8DvBNVIuTiNKvCzKFgPvNEGBPBj3IWCwqNOChoovPxPt/xvSW/wQg5n4Zq+0B
# DATA Q4wCiJGUcbihnXb3GM1jMV9AOCsTf+rTUJnMI9rs6mSoevD9LzD18c8x8eZHgHYlRiac71PcCAx00ZlZRY1olwVipAyFRP9kyCAK
# DATA EGRJt9RxuDeQRCQvAaExHJcJviUH4PO0pv4mMknn4nns5giVBwo/y2zhIL74X5QBWgzHJxfPZW2FM7XkzotMLp8hwhc07JeYKfo5
# DATA AOOXqFWfRGfe8j2vwkXo/3klMtNQM6C9oOpfiQLhZUAGg4SnLz6ynXH14hLMQnMpdBIBhlMgjB5UsZiuWV4siA8p4zhrhYJCwNDr
# DATA a/CwPP1ce7B/ZJ8YebRhdgswvM8xayxk1v79dHS0FEK3VGgN119mZDVJxj3b3JH0YBi0hmNhB5AUm+YoqEelDk2GNsKNQtEy1Xnq
# DATA Nbv7/7eV9vaPigO91EAwdShIq1Iku8NoVrTuy6zCCeo9nV3RYSVGIZpoSIGu9bBiu4Ms3TgcCPQkh4MgLsfoytqIywf8JtwrNpsS
# DATA K4StFxSn1CJrIENjobKQL5GBt0VeiCoLNuc6De3PorJ+tzuqETI3fNUoVuYi0YaHUJYFiKTTv+ZSgap163khkazFYUpm4Y+kBU/H
# DATA K/khWrDCvMWK0hM/q2ZMP6kuVS2Jz6XxzOApTJ1S85lLcS4tyMaWlohgGAItnieSlMJHuTwYllE1MMJ0BeoaQIQhH8J8rnT5AFwT
# DATA cc9iDxGYYRC7XGOFI8bNOb55lmu2E3qDZ53UNfvPYqX+jhcnbZL2ag0kNMkjsMyZmPjIRTWZFyuU6wB2UxsNfxrEvOUVCxa7SkdQ
# DATA PHxhr7aiqzIPAKjx16b1aIMzzTflkcq6i65+8d5Jrw/Cj3b302/PCAdma/BcQLDpEG26YtJSyzqdgvuW0h5K7g0r6lgnVdhlyDYm
# DATA yg+cAs/nLPctnEiDRxV9zy2EtwTdtDSbYuZBaTmtnEz2ccoP4Eohfu29145f6+y89s5rj17b/nvybQt6fTWqb7CiaQbXLER8iKRH
# DATA GDhkURQqrjUaR3apoNEjAcMIYg2OSSmyoPWrchFCVLIZzFmNFKmdz/keIdi4kmpBcS7LkYzaTaQvncnyvSnNFfa79Iv5ndTaWCOl
# DATA rhqjZddhJM8zF9/TdtIaEzynKFCrwCSup5ErQR3MWxiq4DBZOsWVy206oJXLPz3pYfpcNd6SWbpBTWa5mvHpBgQYu4WYqU+OZkkG
# DATA czY1KnZ/LYTRVNhSDshg68TgCYGIaZ9yI4mEbr9yY++UjJQHBi6sFHK9VcrmfhPfkrUGrarjvGw2xoSc9bEyzeY4aJkpfpEpBGO7
# DATA Ueli06wnAXzYkAnEcViVpbqKmCADbwRLbJqxBB0x3KN+e18wMQBMir/zHcfbL1ffU5pm5r8ywZEDY066VIWNzPNqKGiq6aoeLWiQ
# DATA nYZmvjrVrdUYK4evqEICGCbeUpsiyXuqrBQ5PaDE02K4ThLanCq3Sf4ih8YbB+hBb9LiRksObkwtDZEvuRdDM2vCBzrjhoYN8dST
# DATA oJhasoVybEbRO+Spgl6NtifD0QhR0g4lEm1ClyrRSiSZFybS6iWizZxdFi1L4iweIWitdKcSI/gMTcD371W8uaVGK40byr2druTk
# DATA 4oeUoQIwxPOCMsodCiA2mSrqWRv0OnrcwAHO3wTM5W687vudtlBXA0E/hbuLxXDAdmBXUl275L5kVXGlW5G75dGInfnhV0fddh+j
# DATA t7N3qXfwMfMKPHKShN2Z8+14ZEjkBoC6lvhWTFdOXXtCWvlp5ht02CaTD+DFpW8b3oahBWwsA7nqdKdePjz9i9KswjGIdasIrg9K
# DATA jq9AuUfar6/5jPUZqvZy5ZOcojKJw7bKPbF03w9Nk5z7mlibAznqGJCXOX9y5knF3hHnNlKWCz7USZs0Z5D+fepxUucmePFL0DVG
# DATA pmb04osXv4gufg9nTrzEuQiCI4AKkMJyHrT1gOrqI9Qaf3nxNWgrQXH8J1AZf43q8k+4A7+daWZSNBM52Hd4D27126eQwYOUM1ev
# DATA U2HOMT8vzxZ6i36bA1dCXTq3hRpfdDC1Xvjd8stJiROQRTAUrdp2aZPNv6VqVF47aMc5bvwH7ljk7U+KQjhaFhTk1jjBzEHSWbmy
# DATA Mj48AXa2iXcK0sgp+l5rtcS20WoVjTfBxNhq8yuFWGn5CeYf1CE1IJNkf8iJABIhrkiLGeorpRxBWs9uv0NaTgrbIvGJzbLwi6x+
# DATA ZGNjzRdh3aA5TtrZkcXGKsCpDEcU+ClzwqDlGcUmtM9hApaTcd/U+AW7V0bFAbYyYxDKZQybgei/01G3phKGoUGxJt/BP/BWok+V
# DATA 8KtiGCcFJ1VjlyYz0zs4LCXTPcLiAPgQOX2J3dyR7vCmYf22/SaQouUxKtxGnlNDDqepd/kQvkrTZclSeB3HTAVIsrFgEfxvjdvf
# DATA Q9dcLt71HvE2TtdARxvlV2igEmx/Jj4bVFZThzS3UQ+maqpBMqLWN3S3mllTy8kXTZ5m7TZS7W8+TEXTgQ6/80kOv1sGALyizhL4
# DATA S5kClJJfU09LrBIw74tJa6Hdo9VCCmi1gKm0WnHA9ZTYTaqXpMrM8YPu6fS8HGBG6Dror2NwM4ov/g238k9p985pELKskGBXfjMK
# DATA mExZ5VwiwyjnKMK02rCjf/3it1AJFEYGVdjk/wilQ/2VSFDic24NJEbCqj/Gdz9ESx7KcEImQJGuFInXPqRES6Ar/0cjZzi27HOg
# DATA XbRlYZ2AQAunzRqEZ5DTgEGKp5QSqbD01xHAdZXxX3hQvXL49+z4r6XFO0t33Pzfy8vLr1/Hf/3Hxn9taZh3TNTRHRMCB2n3vfiv
# DATA 5E2xOQlmudebQCou6eTA0l6SLwbMR42X2RNb7J8QRoq/fEQYZl/8i48Pm8mMjG0Mx3VqLH6t21KJ3UqG854pNZUsL3iWl3sAWNGb
# DATA nJIBt2pBPtsx7oV4dzGu/GQIDvQQPQ0HmfelTzt5tJtqxdhwKJJ212JRIxtZcfKN6vLtpsKV3h+OAUFVwwBhELr2aKW0bgYcgsJX
# DATA 9axNSSzFT3opE4DUzAjDuAZb9Qdr2ztb78U2vpOJ7ETlHvaHe4V4XmK7Wp7J0iMkUPEslRseA5agZgePy/og2SRqdQITnCdt7gOo
# DATA f3Vj676fkBlKyoSiVXPmO2KSu3xg6gxo3DnVD7ikXWmkk726HhjQoChrRIT4mLsmzWySMkxWNB101+tpMKM4uQI/bT/ploP2UILr
# DATA gAcBaJ+XWLCBjwV7gjxBTbRzw/JvDwivC44y53n6qAX2l+po9lGAc0MMej9FCCkD6xUpGAIBoDBD0sdHzbxFNuGSncJCsaRXwjCW
# DATA Jk3vbGwAfOV7SNTbtlsUlSHjdvk4amOQ4Rba7pTRx1y7WA8PIvIhJb3/MdoGmHvLMBRx4Os+a+9LipVJ64gNO4DgWQtBEX3LcS5D
# DATA dmReD/E2DjM8N+pOXyU2WKjxdIA6dPVTIazTmmMdpiRvYKU9rCWjeGtFedWaLgUlY8HFxXOPf+HLwegMQ+nf6ySG9cIyKqRYMGT8
# DATA Q9EOUBgISk4o9cZdGc4cyGPfLh9A0PDZ0nLp7u3zOOyYCCXlZeGrG+s7K2vr9S3A7Kyv72zYG4ki5FmMKPPQAHLhF8NDejp9wBfj
# DATA MXxK2G56AhZSOB4Gg/aGC5kPhvTjKlZkShWzhJSc+1GxKG8gs7K4lhFvkWLl0LvjDMEygbAY8NKnATVUKDKOwCBUrY8ypiJXjE8Q
# DATA HsgosgK57QQx+HFJDVVc04zhdAwHAYWI1IMUcwA9m+POLfL3I3ItUwHjcQhNLthHdmJM8XieC8HZoIcJewHAHxbzk/MgsKBetAGV
# DATA f9jyY6ZMcWKTAzjWfg6VbDQeTo0nNhuVhSbYS4lG2iCDwzzWw11NiVYMOlnTSKX0w0slmmrA9LY2BemAeXYAyCTJ6nqqeI0yrgNc
# DATA 5tQ9TCoyF2o8MJXAPgQh5mVhybs9KRSzsBLzpkwphHKmmLGmNDLkew+XveeXFhcXi8Vs+MTsAdp4V2wh4VzJIe/fHLmJizlB3onZ
# DATA NWw5sGm5GnKYrhAI0CHs3JUyqIi5qcmSc6lnQzLM3NzD+oOVVZItKc359je8/+XdAiWGAts7MFAXxVQLSIG7kpJdTmd2zbFb+SMh
# DATA AYJPRiM8LE9pRFpLaSmkttAGrJ3a0lnDTYsKi+KwayhrWuOuEPvgrCBdI6rSHVE6TWR74BV96V7jBSj/sCkQBemB/47vmLLxYrQX
# DATA mJNxz8yqS7t2GHAIGZnqckQ4KwVWyzTmEWa0lCg4vFnDy5hhGIanTlpatBwIPC4qU05BWoPp6CAnlarYDnUq+olyAg+oLS2PKsrd
# DATA rl72gPINH04uczC56kOJGwp/oP11LGHeWCjks2b69Kx1DAyrNOCnwBCJonJgDNjkrH+94rQiDM+jZQHfQWda89QaoJp7HROPS98t
# DATA 5otUD/L4fL5nl4hINzmoo5jEzcJenykyPoyxsyjzNGXaicM7bcxw0sh/yrD8vBt+PpoZTx/+yQPG1Pjp8DPKK0CniTDg9mWOEoZ3
# DATA uNIyjgtTDxfOuTPH0eIljxWXOlLkPU7kPEpc3TEi83BwBWeM2c8XKX5/mjzmcp5E8p9CAighJpKEPnJg/gtXN60ducRNwUrTBHfw
# DATA fet2klUljqEqc4pceX61EBYlNbyyyRrVguSzriuSqVhbP6SWBFfdfFNa05qpXHKfgzPC8on0h8L8o1niBVLTo7UHWys7axvrre2N
# DATA x1ur9dgKtJXeSRx+NCKIG83Uxdzq5+mSO18mtx9Bmg2ChbKMlri7QeFaj85P2mZBvuhR+iu1HFw7ZQBwOan0b4/Wth+t7Ky+41sQ
# DATA QbfO9Qu+jMRNG4x0uaLZIUTY/LPvXigZUw911DxIFqhBnhPR1Y6tL7Ju1IG2tGnGwjryM7rRS2Zq9BRBaBmlIJylPEIrnWrv2/Q0
# DATA ZdZJeZnoHAZuX6qejONYoLLLnLoaIHEbGZHrW/X7cTpuaZ5Dk4uEk2fUtutbP1xTq/BVFCiSSOz/aPYqEzKUtHzRbp5AHJwYgmhv
# DATA PHyaoPJ6dDJJKnOeZNMIRC7NhxZO00snGdKwTs9MfQkTvisQpOxVUgsjLsiceQzQ3BIyORABLQkfaTUNxMM4aOqe5ES21Rn3Grye
# DATA sKUsWMnfBNliLgDOFTDnSyppuCLGINecnLGuaz2A5tGPprk9cFsxrXMWRa48urf24PHG422akp2VrQf1nXi2HIFG33WiwEUZCO/x
# DATA LifXFgoOVESMIXrVQIie8gTQViS+hGe/c+UjcwKCsBAFuL7ByfGeUmegxRr5SMTAaIzBBrW/qWBFJCL4qDsGHIUEMYUQcQwXJUax
# DATA gcZIma3B4wizbSuRHFvAdefWSvwnUUZYlsCr0EYYy8qzKxqVMZPPFRAGI2SCslWErCoBtSf7I+MpmLU9yJc5ONSwvZti+sT5G9cW
# DATA TC60iB+CRvHXhKGDLcOcqKykHwDvL93oDHBKqNGEAOXsIk0J+Nk7OOiiemZtU5d+DAGXANYZtbGdlWgddwghzgEdtweGuyLkCO0C
# DATA XGGQSTgypLO+tfbFW95TUfEMDUR6BdPUB1IgtU4XzEV4j3SEDuMmenjW1JO+6KAfM1tovJrKw7iAM+XzyDoB5fDoLD5dqhfqhEnv
# DATA /MCztGP+VEAqpQOYrvU4vxoB+tVoR/BJNSGwwMjJR/JVOX2wXz3pIusdJ0e9ESDWDgjuSB60Oow/6VmWQruFOarBPUM/ENo5cmJ9
# DATA +caDQIZ3iKNoQzxvazJEajFIIaeZQC+KSyCNzqXgeCrbDxt7Kq71RyV/D6ekT0toXyM/LePKcOzYKlVbXpnRvuQW5cjZGhE8HWQ0
# DATA xbOwWMzidUFBlBmmpO4iZBe+hHcdUV4Acn8aMD5ftGF2/MxmZlYJomC6bEaH0qUC/aHsqNQqM1eyHZOUx58YIHuQT0PeKPL2NX0T
# DATA X0Lc072QYp50hDNcd809Skoi/lxmhdm75zgX/YWBJqmWjGWb0wryUqY2rvQSUf4EMsMWcDpKmU6drmVIepj7m6t/6PEO6V6aUinN
# DATA wnVvCflh5uRXa7i+GoeulDbQK6GKtRgmnSNKaJIN+PJO2/Kll6jhbOYZNzQUg0WsNkoMlxPEnjEkXO8lVK0ZTp7pyAqYWlc/yJfB
# DATA Q0RmPrZ7z3tOsEXTd56p/iS5vEh0L0uqQfHJoP2k3eu39whkJU7TR1/JcTJdTU3twuSJ1MCYg7PFpb3hsG/6p6sjSUZ5FL1cpX42
# DATA quKA13T817FU3Ux9K6tY7f+TSvbnAZBUdYpud04ZEkaBLC9LTBMAa+Ccu7hFHA8FvxsOevuYlZufJ8iuIwC09B76nioiBKIVXi4z
# DATA LxXbz98+HTqe/VtdNPDq+/6CKWppY6yfBkKykSu89zNWJpTmoJUEofFTumSV47fDXvcZzbCRO7LYscYClVAYmerVlfvvKR8h3lUt
# DATA BbYKJ9c6ax1hroU7xDkw4bW7xiXJzfpDcZzOr6/e2KyTNcRWW+fTs2u0B6vFsrUpLaKA5SzJBFAfbOHEkUiadoUYhE/1SWQIrBQL
# DATA EJs9ijdLi4sKcWJ/2B+OA8WadmKD5LLaqlrBYBUK3SLQRjlhUudT9EUtfzRfqfGMm4KW5EqSqlTQhblLG6q+iTixkKYPNHhydhW4
# DATA KRptJxCKAuiKvYl4jtWBAEUFJsTuCDQ+mLlUKvumyQd/sRiwNvSrxjANobqaRpXAkUs+PNXOwmYO0BZsr60/kPCtqLlX+j6TFFnd
# DATA tYFxjGC56rT7YCRi8RNMg4goifPEYS1JJZJa3clRe2LoFWDquUSMGQUqIJXEIajCUM8weTosS4LQGR2lraUtk+EgSVQY17LTOUWo
# DATA 5lRdAZyVVuVjJKqIVrUI4qwGIJjiXizlVZoBq0sUyqYO5XZwoSEC0HbTVRnuE+TnZ55lm2u0XWXQvUm2MhBOaN3TqgBaNo7YZB6p
# DATA xXqihVZzD6HiaBid7Q5oNWN2Xh4T7zxZvbW4tLg7ODezjh8PxaGUkitRZxvcrSY15Ykg/2Nr7HBBguKeExSZvrIlzNbHrrxUACC3
# DATA 8I4IOtY4NQERP88gNPgGgQLygNmlIrlzuQvdyf4CPregCYRUdEAO1MWimSJGUY3+Dq4r1C17CjX8MQYTC95Vk2mAoXI5L5rdqhLl
# DATA lF8JkWlK4JUuhXN+QCPfgB2jrVPKScYg6yO/ZSKzLpSQtCjd+XnRyZLFb1qHGcyN1D6W3lAm4wpk707hYO+sbLfu1zfr6/fr6zuS
# DATA n0ltTg7I6LQM9ZSb3ogaLIfRjsNZ6mfAKlZn1RlgiF244aaOUsXp0lNVNbS/dd5GIUfYSbvP6Fi0nQM2pODeQ3HmFAe4N9ljSe6S
# DATA kRgh01/9VTuDR8QSRHQMmcpIuZLAMUAw8vYgMgYR92GtNFZ8AlrdxBPggXKaahh5iMx5gFGHYpqpxUiBBkqJB8N4doRlDeuT/Vr+
# DATA 56fDMae+aQMy25BrtO+mhuTmUwNeIraXHP7b/RY1wI3INZpVJAuO+q08FJ08SqpEFWifEuKrw3uzitPn1TOgiqoZm8vrTAflwhPn
# DATA xdD6OWd/MEAN7Viw1v/xELepJJIb8lazY8wl6ECdFAz0ojCol4OLm7I6MkhZ4uZi0tBYZfDutthRy0XuU/OgYjXI86vTnnQ9Igw2
# DATA J+RPZvJdDXjIpXrGOG/Sg1psf/j5fDzvbYUzlkPpq/D4gCHjfoG8c+egeDPdWoD6i7kMj1v1Rxvi7I5ahdWN9bfXth7VHfANe3FX
# DATA HddxWu/2Hm2/4ShBD8JyUMg7HLNVekgZTWspK/lV2jY5zWUmBIXbIvUyit/SEC6vcu7Mw25KG8m4nrMqo3GaNRTTAUCN5yXLKWYm
# DATA VnGGz/NnTlkawVhZlTXWEloANNI5T8VCLh631YVialwtlxggJb/tkL0WZAkkbJPCjdtgEPKF3GZw1EHvkUXM/kautyr2Ok3DSjX2
# DATA yJLBlUzgCgJLUQiaqOWW+4DUF7N6P4CrCkE7xEDD3Hwa3mpwLZssZJahmLK+XflihlqscXTKcQGCU0STQBXGUycDOmh7sRt0mLHR
# DATA CziQyDN4BSOpMnvJPeV8E2h1cGzU6T5X4UiMqYqt2aFxM0MyTNjcbMhcGEkXJtcMJdBUrywioEvs5HQ6lVu/wSmrXtovxRir8m0b
# DATA GikNjENLxDmlcdtrypXLFYm+JAKY6fPvi+pFux5WNJl48tLrXRZjxAGEEHYU5JX1jKm00PK66RpK2aLMqOO0uSwxp9YK5c12krDj
# DATA qCQIBgvEA8+++A0jLX6jPgfxBPelcSAR06CzaSt1coZ/shdT63nk5PLLKM46sa5rtsy2xTZXK7gj36qQ8d+R6cosmg3R37EbCkKO
# DATA Y4Mnmk6sLYbvWOMA1ygiDOKvkt7PutHfRnfv3Ll1dxZv9Pr6Dw1ZSDulgidHDxTR/cI4/nEgDLxWMEIDys2bu5Xs38XvUEaTLH0d
# DATA xJJUHnmIScphs2Y5bJrT5Dho2psXZUwjupb5wFYfb++0th/f217dWtvEEKGt+uPtOvcN1CFUtGAcuwNl0Xu5cBiyezohMGY8O8cl
# DATA WTK7/XhRS8Xykp/e+T+tmSaHapGmMZyLLmhXybKxM8SEBtI0DzCZA22tTrRUGCZ6N2C8KGO46ECiQ+3Y29f1+aPg15eLos53ykwJ
# DATA kEsZGx+RgxvTkA1pNrgBTQeC0l4JVhhUTiSNKT0RZ+T1+iov5P/6eG3LPS2ntcFzPoCp6eQB67D1/TNnLaTXgjkLMwU+LfnNn4mj
# DATA VlW1GQ9egURa9okxBT0kmMPl/Dwjp1rqpEIy5xwLx3Mek4MlBI7ueNJiXttixpr4kcnELkovkWzQteakD7xnHnCZzbn/sr8lNJiA
# DATA mkYuHuUh4DqTyfF4TAPxQyoNiT6ADe8nrQ68x4vl/sa762Lh36+37j3cWP1B/b4YLbHTgbCOpYL/PJiO8cecS+eh3J76flp2zxSK
# DATA 8elCp9WTm7v7XuDRzBR+tA3qh3kjKKZniJvJExClMXM10wAVS25XVDONFHO8wV4mZ2Ba6aHMkXSy5U6h/TRfoqk89ry/IBte9urO
# DATA sYi/CavW5a1UM9vDsqxa31BWwldhL6aMp0lXzKL40j99Ew99RjiRjIZJuhCfTXeH/T7UF5FDQWXuP73NJ2TRujpb4tVbBy9pnbwa
# DATA W6K1/V+57cvfeufnC2exawqTSNnTdidkmb5Qo49c4JwxzaKWP1vl5W1vl7ArZFrKvvE8XkGnyGmJJ02nyNnsV7PbxV7GXJPbaOFn
# DATA 1ctQv/shFb4BwbKX2feyDHBcuDKsYTn5X08zFs404CkmRgNO/iWMZ5czI8lMgVyLk3E5M+/eVdiHLpuT79q2lGFb+rYTFqYyOjNf
# DATA IdHVydjWMDqCvo79S0HxpKdS8Xs4/EJ6h7hayoJbXVHHHxpu5yHbgX8iQTAIpSMll9gaOaUMn53WYglsEk9HLskJV8K4FCFMirmr
# DATA OjPmGnoOibQMGTaMTI6oY2DE9jhU2oP9o+F4uhPn/bWt+iogWKAPSf3R5s57Oo6yJ+EBZrBlWFYZJdVJSAmjM0LkR4C4ogHKivW8
# DATA RJvRVgJOuypGRpGO8sHNFwqztfEjo1AiSSO8XcYqhwOH7bbUtFe77KlbXlpHNx6trHmqSrRb50dwJU16rz+hc1IfYqdrooAK40nL
# DATA gyfPIlo15IzKOF+0qBlTxMCj/imM/MyxOf3kqluROXMSfUHM3N8J6mjVf7S2vbMde0uRVDfMatJVL8T+LL1L78Dqvk/lpsfvio6p
# DATA GXeZJ0bt8f5R70mXT7ZcFrrdRsPBfvdNmYDeUKe9Gp0MEDihq2vsQdaY9oDjMLpgTKHEMXtjWPbayZfrS1PJqIbN6GJtFJ1LR+Ox
# DATA hWyQBOcKsD0TOiJQzGWRtVykCtwn5KAtyCP8ieUMpp/P7nqJ4Lhaw/eNkdAv7x+JFwv4XjEDA9xK5SYe4a1D6+8Divra0WQyqi5o
# DATA oPfqrUUKdQs9DNMsl0FlrGGCQzok30JdMtttAdKc2fG7RnRiFTyrBM0nZfDLHHUpOFOIqag+qUYNyx1EVVV0FO/xCHGBxPMH8dLy
# DATA 65VF8b+l6hlcPccQGVdTT0wH3jhzwCJI3CqPh/009xK3pOHhIQU2n8WdcQ/TEZORsix1QMOR1B+excftZ2UwvcNDS4vHpIN8Vub+
# DATA xrfic7cCijndP+ruv48lTMTYQVfj1Uf3UboUVIc8Ff896AKSwg2edz0YMAoLaGwVsvIClXmjWBHcZ1AY1/5WhptjStRxZfj+W4vV
# DATA pWKxso/ADIWi84S4xcgJokAh0UDT7yCT58BmfUHwNuBS4sLSMgWjjietUXfcG4InXby8mMTn52mbK4x4Q06WOMZNBfaAox19tS3U
# DATA ZzLI3XMiomnx55mi43XTeDtw28aXZbAEQzCo1NmW2oTsz9YbZ+oN0Ypz9RY0CbLnwGRpf0PuAhegm+bKFmnKWmsh6bgqKWZfLu6s
# DATA 6HXQMLDLyDOLCdDF6nJlaanyXSGijHqDbpyDKSiDJ4zOg4379XuPH8DDx2L4enBum+yPaosxjqLkB/Ebi9U3kOHdvn2rKv4zvi6c
# DATA dEZIxTIiLsRv9DChT1g1FJlWHQ+VTFmGMNjqAvyrr9HIVBdYD2x5r9OYySbQSOmSJFmY5eC182k8mYSpshSmxGHBVe9/M+53Dvey
# DATA /YurCKZS8CnFMWG7UQD+vAS6V7QgK+jL+UvA9KR6BJoatUxlaKreP4cGtTNdoyAPZ7ZuM6iIym0TO3cjmwhZ1IaUY7RnTF5e5Z1+
# DATA nCCokEzqW1kZH57Aat3EOwUJfQcKg1ZLzF6rVTTerAj6brX5lUKsItyBZgl1udaIlT69rGGgCaQF3ftjgvKZ8KGHNRna/nIy7iq+
# DATA XD4Z9/kOnwbKAEyOOxiIVWrvVv6UeFQR9MLwEXiSLHPQKjKvk6RbBr6jf1FJJBu5mAdyKwxhNjQzRqZcBvIVT0MUbm0TVWDSAcaQ
# DATA Lk0ne9uBKEaJHpEDUxPuWkNkj4fusexr79hOQ0pFPcMy2apCnSMDign2EO4giKHa9VjcSdCkj8/iH3g60YhT8KtigykEKcVFmUCv
# DATA tc7J8SgpBAHGsVzScOBXA88cf5t8sjtIBHm12sl+r8cQ0yzL97Na2I0txS8a3fFhUrKJGUBXMH2dHHMxePoKvJzkudQ0YtUipwUl
# DATA W9sFvpiouXLbU1RzoV51LHh66CVQ/LQh5vMCflcWOnop1Wky0Kkpc4HLOoM6JACYau1lJtzlGRn1ueDN7igZ+jYab1aOXKJVBtvK
# DATA aJCBF+y2BS5evmLNIU0Ak7AHes5R4F8GYWa2Q3J3t/dSdz1brcaiQSWs2xTDl1mpsoyBBI1HjOfVAP2zkA6PxLpywjkw1OLZ3ZWb
# DATA opE5mRX+3sSi02Yn70LMrlZvwFVH9AXTRXbVszOiaU2xdnwPRF85Q6c0q5i+Tsi9klLbQ0yb5UcZ3GyL55dYO3p79oGTPLuE3ws1
# DATA nNJE0VhsZldoiABpZ0uD3KXf/FXMlha/3K5qVKO0eZIlm5ZyibCVTXIac0uIuqJhLTQbtVrYpFYL1mGrxS2COU56h4MTBFYswNd2
# DATA v7K99mCnvvWoFOnf7zzeNBPN03X6U6ACShGnYplviZPYqda1+P4vJHvPXdr5k8SF7dNE0GodatGunKBhGT7pjsbdg96zDP9PG6rX
# DATA StOrQA1zJcYMNE8chRPMiO6iPadLNaJFF/8cXfz5xc8vPr34w8VX4t8/Ri8+fPGRuPBc/Pz8xf+4+DSC6y8+Eo9dfH3xycUXF1++
# DATA +M2LfxSPwv3fRhdfwJ3n+PKXF59Xoov/VzzzXBT3+YuP4O3nF59A+S8+tJ6L4P9Q8ecXH188F09+9eJXUPl/F4/88eLLaGVzrSyu
# DATA fi3Kgpqevwnt+sWLf4KCxPWPxfffiF/PRQucBj/HBovyLz67+BO+jAVU3FM26XBXVlfr29utt1fWHvKA/Jso62vRqE/F3y+gtFz9
# DATA 5kr/jC//UTxPlUZmcS9+jSPyzs7O5nZZj0spEo9/jb34hSjyK/7+a3GdXvtQVPib8Og9h9GLzIFyhuPFr2QH/ix+fiiegin6FzFw
# DATA 9Bg09gvVfGvMXvzKGzN0WW+9Lcaq9Qhie+6BwWjthys7dRy6/y9l8rCDot1/gJ9y2r+CERAXgfKeQ3/JyoKdg0bgJaOTi3cXF0XT
# DATA /x9ZrBxx/P1cNFz02GuwNEjqhmNDHRL9+uJ3L34l5pZocBayjLB5OGg4mH/iVv0O+/up+Lp0N/pB715qw3R8QKBdaUvnd+LLZ9DO
# DATA X4jnPi/hXaz+SyDMz+Xv5zyMSIDVCPTbSXWBfQ67z9rHoz56A3qNQwrlplnM4v+iGkSrBKn+HojHbhlW9qkYzV9gxR+Kh7EsMW/8
# DATA 6pc8XV+++DVQulsA0uifsSe/vvhMFPNHHIn2yWRotvI8nSlLNoguVJpDC/nh4l9FyTBNzwWX+NxjHIGVwpP5GVIgrMRfZixr8fV/
# DATA Rhd/EHPyc6TtL3EmvhBPfSXI5/OL3+Mdqvs3wM5EWV/g9EoqE1ztV6JI0QS4K+4JovyoApvG31x//vI+k76QgU6/2ToWxefu7dv4
# DATA V3ycv8vLt5fuymt8/fWl5bt/Ey1+GwNwAqo3UeX/ofN/48aN1e54QqHY3YidlEAK57yy2vhNusXu02hLWuKkoxeFSWDQdu8Yz7NS
# DATA Gyx/U0Gky5PX4Pwkvw+TOYwjAmtOv7cX8WU4XMhHxqowLVKqK6fqq2ChIzhfzFGBLB3LAuksXbIMWy26mJQiPNGwklscBQZJ0i/M
# DATA w8GghCCnHJZ70O714dzGTLoWC0nkU+CRgtf9HPmh5IWbdXEQAM4reO7nL/47c1tg1cwrWR4DYQE3jq/hQbEzkshmyXCfI7MVVXwE
# DATA RYmnvsCt/XnsItMbArfofKERc0/ADxH6AokcITVaDbokDmvt0QR6MzyZwEWyOCpU6zuG2wviiJNdYH/Yycoi54xQAEm7QhhX0plR
# DATA U2Br1O6NC0fDZMJwHvpWiZIHmVOX1GLlD0jeV/JNtreIt8E3rfeEIoTwsGoUWWR1jSjYQMzH85z1qh1jD05s+4iXKHbmEUVN4u94
# DATA d7A73l2Mp6po6cCCgg8QCW/RUr4UIkWEwhwIjyBOs/goZA88L3z+4h+AGEDA/BhfEVTi55keGUgS0CsfAmBpcfl2NI9/pjb4333a
# DATA Y9GAKVg1HkQQ2XjRt7IUO1GS+9wULYXM8UsQLqNHvXsq1d9Wt91BT6goGbrsCKa++9MTcI8B53BwoT1JGLNWohiD7QNoqKIIoEWE
# DATA LuYYv4EXp7hKqom9U1D4F9VEW1cpmIX5QPzszuJ30Rg3GIKfA3xD34zuAE0qb9y9jQ42yChUtbJXG6KU7e2HMtokiTqYsQoxTXsJ
# DATA YhKAr9CEcfPfFMsE1ERiIgc/646HMqsBBZfw87RiVcKqvbgz7CaEb2Aum1g6Qk7tCawd8UsvPrsvOYONTVQej1MGyQgkxk+ALQIV
# DATA ObL572EtAG3Rie55tuvmVZSv+ACMA67ywF5RsLiQHjO0hVj3ZNCube+5yrl6+XmaYa7sMzCcg0DCp3MmHHU/hl3KGFHBDcSV53gE
# DATA eu6dTXJwym+lFZxQimSJpE8kAOIDGAQt+YF/0xb5M2ngejWCeZIwDEm0N5wcRVvbK7hg66v3t1feFBsUp8g5BhdBvHs87Jz0e4iZ
# DATA Y7Cr0clev7cPiMYeEYhbgo1Z9BDiN8zMAiWN5OvilqSnURtSnZD5N0mqskzJL7XDsdG4V2pOJZmr8t88XYTeN2A7ENPwtZB9PkJh
# DATA 5yOpG0OFXUjoefEL6YcJ5trgQOnVgpb1DnkJOGNV6XRBkCl4qYxEWRV8DCa5NRm2EvHgoJMUsEKZHKxGycGWmpB6UhJGZTB8WpC0
# DATA UTmZ7Bcr8Eu04nhUmMK7UN77IkK92x9pFPiIHxL84Kz+T3Ba/4rUm89f/COqJD588Vs7C1JgD1RBJKPT6QKXYflKk730tno5MY6n
# DATA swumLIkh4gR1LMRQRqLwkIyHcyM4XfwvGjoUmX6PjUoc2Qs5ipK9DCFLqXrEAH8oaPhL1Ir8MfaaHvAJDnkBGy94fsAwZkDXhRhy
# DATA ZO0fiR2nMuoek/2o9wQSdsJPFlD6HZ2PynT/wFIM6wnloZS1LsBtC/ZkpjzFF/8/Krs+xc31U0vQAwHQlmdNkdAdU/H6n/Bwo0YV
# DATA 5URDnhUdlAjpI0s+o1b7UcMBs4mNDwgCpBign4k1j4NEnMHpc3syPO7tc13uwKlyLFsImz/yVyu65oadZs2SgViIZSUpUXMjGcjG
# DATA Waxs0ksPJfW6PXL66Uah2Q+jT5J8XiZDkolPCVUQkiLxAV2sE9B3jmCN1zD6jlznEYb4oPesFlcm/aQcB2YT4ZKHSeWgA5y/YFYS
# DATA P92L0bAkWHq3fexmzYJrbLj0OmY8cdA/SY6cMECoLzkd7BfkM6IPg2HBiOYeJsonnyYdg9xpXUKkYt/oAnI3lBhT54p5tILNSwrH
# DATA 3cnRsFNiHAQHgc9MUU4PWNFlMhO5cSKEK/6h8O6tN24HbgM/i/5LtDhcfP31LB57f33bbHNV8AKxlf9BGTuMox9w07X1NcU4IrQR
# DATA SFsJsoW74kzlYI6ZqqQKIa2wq6GGFJMYauarxDpgpx8cFuJGZ5A0dwfxTeym4Z0h56vbx4zUkARDua2Kd5SPXnd83JtQ6H3hDO60
# DATA 9vvDk85Bvw0m/VGPrN4xAgbQvJEXgnqIE/7Qu4f7Q3qN31JTl/KqTAFB7aSEE24jusec5CjQOBADjUQUZm+MYpU8ZNQEkp962ki2
# DATA /QTdUcSIAovjH2P+ofJ3UCEVTDgxLb/ExT8DcSjDLVGR2C5e/AMJ8F+ioRf3n9+xAeQrPtAJGiwr9dlzsmTCI7GDDGfC/cm+MjxP
# DATA bpHiX5CkP734TFQGFqsPtQHuF7jhGYvBqp/Z3WVCiCy2S6VBiG7lJ8PeoHAQn71/DvbzJ+ClT64oJWv4ZXaPCsIqYu5d5jXgbG5I
# DATA bUhBpUiynRyCYEgJZ1MxWMFs50esxQgANRKDjmMDGrJyc7fcvPl9faVigkc2z5ZLkDgUS5suvqSpbGnRaJ5+JDgD+jfHHCBBrY1v
# DATA 4t+bMcZCINXLjphpYnG2+4lGB7X3XF2497j8uvCkPV7o9/Z0KuAFcXnBkgvTHjJkRZknSHFRqvqmnKmbGAAS3xSv3Yz9OBA7jMzI
# DATA O+RqO4y+iZITUkfn1544PmLRzRqylJvAxYi6sdhi3uaWpyZOMpyYzLOGGSQj3eJpjcBpbixT/YiFgKXrFH0BEtZ5VNr7x91yg4i3
# DATA 2VCIpwAVxAVO5zUO0Qqugy4Pf4Jz4kfI7P5kMTtuE4kF1Fg/vlxrtPGJTI32DItJ8UC0Pn+CR9TPo5XVR3Wl7k3Q6C02s1F3XxwQ
# DATA xSSSzuRZd38bk9r89GQI/o0R6Ew66Ou4PyHdTHLU7fflfdKfCEGwPaJdDDuiYyR3d4GGdsUnNiInb9DFG+a11+Daa69xCw36oORU
# DATA 3GD+GxcXJC3cjGUQoZ0gNW48HvQmQta4b0RCbHVtQ9rOw23zjLw7WDkQskyNI77KQxARu+xhF3G4NNe2O3i3DbtF8FnkTVZjOCRH
# DATA tGcHAgmEkJQcDcVzjx+1k/dri0K62x2o0a/dEIyOxvRmfGMXlES8Ud29ffsSA4SLJ9fwyIExBkWsKzFo7T70qbEDJYm3NgarbSGH
# DATA d9rj2nxZ/C9avFVaulNdXKwCn7K6viUIS+ybP+t27nf77dPt7n7t1l14ahOU8gkcBmoTscdi+Wtk2WzS6HY7905r2PhEDawzFoHQ
# DATA mEtFxeQKiJFYEhTJMkKVnilnKKADjL8AfBNS702OVKzmWEqyhq9qwwjlMLXS4ifrDS1fVtrVMZCFMr1ZYSIJQwWqqDH4ip02c12M
# DATA /CiQm8oa59+UMi0HT9ZkZmX/SYvzn4xxUNy3QGk1CoeWOO6oasANN2ZX29WuSOtyu2Lpu9oV1Hi17UhuaJPpA+u5K49OLadpqaqb
# DATA Xo3pqj5bnQYJGVUbJ9B2RQqDomQ+hbYrpggdLtgJTyVB0+wJi5pm+ZfuBpF31UrMC+OmNm3xlXbCkKMwg0ka0Nbk4lwhWEX/rJhC
# DATA MrzubEn01egH3e4ILZUSvyiSWzGeuCGn92C/fwJo5xF4ZuwNJ3ES9QGNgA8kScXPkt6IJ30ZRMrLsmoMprWaKdiTO2UawytaKCjy
# DATA kreehXVpPmOny6SNgIfJAqEMK5tI0DWSME/6SSCfO8sv4KdEgG1GT1B2se5Cm0MYT0GZhcwLX7/4Bzo+vvif5JiBB0w0zsMBU+zM
# DATA TgogckMXVTasxjSLb5q3oCXNHG7kU7y7w+7VsHV7ntaWYuRS3tdgff8JAZZgAldWkZFIJl5+0oPjisEPdMpBiUDSjfrDw4rjsh9f
# DATA /Kvh2CJGtCoOUIZfI0Ly6dyjXWq77jnrdmPTJYYdFtHFZm19raQdKsT/2dwOEbvQkZqRSi3d6XLp/0QXxZODp63Dk/a48w16AWb7
# DATA /y0t37m7bPv/LS3eWlq89v/7lvz/drpg226Pe30AfEjA0AJ5QxmH6PHb7wopFrPp8nZUIv17b0BJZ8ESMaYE06dZLoAH+4NJfwZ/
# DATA v+ToZNJTL1C8zGwegPwbsIukggsddijCa4rfHLn9hb3jxObvOMrdvpPtddEdPKmdzc8PE5kkQOyvD1dbKw/RZX7VUPhO9bPbIo9G
# DATA Yx8DH7FPyKr54kM4besIiM+lzQ3DMcS/v4WL4hUxrW9GAX56IISup4BTdfEx+MhgPMEvXvwmnurDJ8asZWyHMh+IhCA86qGZ0hjk
# DATA TbTdWOhaNtIvW6/hzcrTtmDQcrDv3F7MA6hJb05AWT2AFhXTEwoEKlla9GD2jcbv0FP1ZyMbrU4X9n6v33eBJHUtWeY025BGp0yt
# DATA YJJ2nFTttE8f2fppMMWi9fUj1KEDOXypAoQEmWgL90tY8sQ2E7TkgVGNzN9m+djjfNa+vy5j37i7NxxOWpKdFsSwlVhFtj8RxyOx
# DATA yIREM+wLSabGKhdP9VuGsZYlgAR0MuhNaqkKGu9FxIfVqixNeVTvldDeF5YfRk4K5PpzuVcct8fvo2adXiLUFwLLiFnzuINoeWK4
# DATA y+jg9ZPhnljgotOAzTcaPhUv9YdJAsPX773flYpKcRabjNuDpAfbHh4sXc2jGMWXVzsyJ4CpK6WpyHCicBE6u7dohhg1qUOE9ihV
# DATA oakQiyBPRadHWVknR3X0o6jJ9B40gkVKa7U7SNUb2iWamkMAleNREYXciDhnrtgL23v9rqFl3Bwmk9rCSTJe2OsNFsbHUfkg8pph
# DATA VZOmokNEqPIJHIAMNZ2hrUSPeGNBxZRCXZA9HPWlSsx7ipoc01qqYJ5za56olZA2AoUmWav05+GtjIJ8q0ycU1gBCuXdjtwgSxEF
# DATA LYumcRhCVwyfOIfzr6dHvf2jGslMFfxRklKZmThMvE7Igph9iqQh3kqxNHFTfgMQRntPJ5zgg6fiIayhEIsftplBXPB2cC7Q3urZ
# DATA oblGY418TiLlNH1/PLxRQVe+BLYDSkRykkBecRpyy0KRUS+3M6PEQHkh3vbvIZGKHZ++5mjkT9hHSvC0N6X0bITj/ZligS++4jGU
# DATA thA1vHyhLMbIekQQpfuQuGTPhCyMNSTqqSnd4ghHh2tLR+mPsVskWqqL4LjpBhbTWCjHD78jnV7SHh+3gP+CBwWTKhKdvQcWQ5sg
# DATA Q1aLxRihpi2w9QWxS5n1rwgeI8uXqeRAtgCdG6gwpBBciVYikOMEB5MoqWNAXUU/XlBV9KMeO+AbLKPjQt7uD/t9Blgql3E3xrYR
# DATA by+XBfshmqshLqRmdOIe7jCQVmQkqOe0trK/fzJu76PtYgm0ZbRwdDZyyamaxWDqDLnSjBdgIow3pq0fT7YxNJrYWHHuOxbj9fSo
# DATA O2CweQ4ea/f6huYy3Bi79aZJNYNL5FzFaSSvly26hbMX8s/F4v0cwl8/tmn74tM3I/JPQp/mP0oLbKoIg/yAb8iLX0MRYCYFp2j0
# DATA gLTAaNXKKBTt8TK3JMYOwzUACHXKpvONY7TlRCILvsu0FMMZQhywa6pFW3WAub5f38oF/sXFUJeSCv9sLFWbCotKXqsuNUHtCij7
# DATA cZP0iOZ9k2XKUpllUrAYF7PYdMzm00Rf7fT2/OJ36OAOVORbxr9QWv6i58YXL4hpdwR08CGo9If773vnMnCERwiTAZ8gxa+N1upW
# DATA fWUn+oB+bN1/d0t+X994e+Phw413LUmF0PuF2Dg+GQEUjsQnORjD6cVxbEWsfAf8ZG19x8Q+ycZC8fFQZBoA/UZr7cG6q7T9Qfd0
# DATA byjEozXZ0kIxG5JlplaFEVqMUWHD9/RjKUyTMWagABOnTXGxAP+U+AoAq7TqP8rQTHuyoAYke3kLgzeYGWAxsRJiUMAR/2E465vp
# DATA /O9rREN48Q8YcUO8MqyNim2zh7mcDMPHbPaMDLCbsMnBrFUZHUzbBQbz/hOq1X6VqkMLdFBKFPFfmo2BEtWU24fgivgNmQAy9f9L
# DATA i3fu3r7l6v9fX7yO//9WPq++og7ekIF8dDo5Gg5uzd24ceMhp26HTEBEJdJJrQLrhFO9Uxp3zHCAcHCQ12A8PDk8QolQSc25DQNH
# DATA 7QQMAurncXufLAUA/IJ6DNhy6CbofQGZZQtigpPJO4I19q8CXkCIkOo7uFpNqNp04wPwDMvagJWdjPuirsqYWifr5MaW4DZsHHOq
# DATA AcR7jFq0wwNiEwfvMOb5HGUnR4M62+tb6OovJDkjR8Lc6sM1ODHhnPdhgknlIiWMeG51Y31HCGL1LcDa2tnaeIiP22IIKFPHw348
# DATA t13f+uHaat0+gzFIHVKMUiPOPV5f22ltbWzsaNkm5Cw2t/l4C1J4QCLSlDLLT5ZEzTsrD+rbGCKFWgzO7tIZPh2gIgcjpSjJJMPQ
# DATA UtaLmFN7nvIL4MzRG4ipZNDa3oG8sy/IeSBeKM49WvlR6+HGg9a993awSiNsXqltKYXUeHgoxjrh7DhjOdOCoABDEdHsS1H3iQ6P
# DATA EatiE8Ink6NoD0xsYh2JcRjRM0mJs3tIuVSK0Qkek9tPIyZDGQkOa4zOb0RxNVBqtnqQ8REvsDKKjtx2gg0rjyp6uMDyUYjZPOML
# DATA rDYx0gmydoZdOER9Mou5bITUP+iH0hQ2RnmHXRkIzRMtSsEx0Ul9OIcWzTrhyMMRs9vxNTePkW787D4Pturb27bY7XSYcqTIeUWV
# DATA guyXk3NzMAS1GEaAwj+FwPlbFmONsLYasOQDyOfrw8nbQA5ONJlRwFmMo4T+OZRZA/+iOrXbWQGMb9EiOFEjJQGSOoKkM5RLYkDJ
# DATA i3XypDdEXZysoMGlNxV6AbwkmIVYUl1MQwM8SBBqIrUhABxIXk2CYMF8qH2hYOE9FfJlopAKaE4rYEB+VsCaIILWuiobVfR73zB6
# DATA 0WzIB8H16bj9rLBYwqkou33RI9MsekVWiLNQW2o8ovZrNVEqvYjLGOcQnNIgRGH32eJieffZ0sHus9cPxJfvHjQ5ZRo+WxRn0OXF
# DATA 5pzdCZ4YaHchcPVm1DiL23oesSSA0ScmQg+K3/j3vFlslJdvV906OAvhCmWZFwXNhTL3YU5Dfifk00qluNyN/LuqDsPxeYHtGI/P
# DATA eZracKrX4HqZvkAdnmcsVPuEoc4UpoeV9KYqprcxvNKRbMV1h4qd9aS0F6N+l6Ot9ICNjhAmnb0/+ZGYBxh2eUrQrRpis16fq3pW
# DATA bsg2AL7hmSyeN1nRNVFd4maORR2BXH6wSXOR1qJ0/fcAq5WYuuDc+m08rcvLNG4NHLdqM5imUQ8BuqMUeLknJ8cFVWgDC2xmli2Y
# DATA Q2Eqjyj6qUbROUM1ohYtVoMuH+5ccSawPpoUwfKifOY6vWTUb59GbYyoa0NuhujGYsRgAzcqrv9BNskaXoFeKlshqhqkrDcPj0Dl
# DATA RrIGYwV5m5Csb0ZL8saqGHrgO/3uoEDjGsrggaS7PcGMGtaznLiOyR8P2FiFm9apO94n/ra0uBh4hwiAGjePzyyYtbhNSoxt0Vgy
# DATA +jKl35DMshpmoU6h3X57lECKE5wt8ZJFlQWjngNBDskRVUTy0FMgwmBLcPsqej2AiPBjaMiWpC6jXnnJ3O79LeVcsPP9viAFSx4y
# DATA nCylslgQCzF+ifDRHx4y02dPB95zIWcqpCoKZOSUXAVTXvg5IfNGV64N0PFeIXiJ4nQpOZKxzZZ+jWVAM92MCr8/6ITVq+9ubaw/
# DATA fE/qVC1la/1Hqw8zla0eQoESxYBP+lkyqy5jVc9DUC40Hk4JVvSZO1V68ioEVyTDLtVlK8Eo+f3qOxQ8HgAckM9YCXTTUBHEiOz3
# DATA IYXxQcf1gzK4lFatHnQ4rt+nyxZSd4EOQHy2gjiPiQ4C5cMRSTuFuAEyAuXVm4wPcAePX3uv/Npx+bXOzmvvVF97VH1t++9jcu2r
# DATA HB7THo9iRBO9EugcAimz4BdVRV4SsYqojU8mB+U3IBoVep7UYnbzkDIIt0l6HvndYjQmprSusT5toslFlSubm/X1+y4ppjpYqeEG
# DATA jSq1tOo6wKeMf8wQ1GQbkrjiSjkNebSUZwfdLOYtWZzAIUwSEPfgyJRNYQYTo7xzEt3KY2VyWaQOMQ5OKidkBvjtjhQvELhl8Vnm
# DATA V9lDY4qzNEJSaWL0Dt3dtMXniji7dQ4Hjcrj9ZUfimFYufewHqeyYNkWf2qmmb627purQNK9/r2OmPb5HA3HElYEg57sWT4WPIAh
# DATA kNBvEDAz6LmA36DjhFLZbq1tb9UfFGQhEmsjNYolxyjqE8DJYL9NBw2zfIb6sBRbtlGOWp90u+9LgcZ7v2y/73QR1FM1WQ6cNgr2
# DATA 0wEaTTXgZPeYgoHxRYXhIPttlgTtEf+CMXmCTm+FPeTZjWU6sKgnGlV4bCyktg4/AgIwPQSu31wOg4els/qM1nQHHT7JwCBDttnC
# DATA OC7DBxg1IBpEzXkGpY9+UH8Pb8Xkea7Hea972BsMUgq6V3+wtp67KEAvoDbBlo+AHrp0UL7hTfK0EHLB9/Rdec2hVx6ouLFVv7+y
# DATA ulO/HxltaOIeLJ5ocLmA7VRk9YU4/ggelWhMK2vN810JCOWfYy2DFp1eG5THRB6/Z1UAqOOTmXu5Fp3JGilzZ0lxRs7LKn8GUu2x
# DATA mENZCA2eKi/JQz9olaEqzJ0ob1YO+8O9QjwvlRqN6t3boC/Ch9RTwZoTIaF4b99a1tBhVCWIn1x5hjYBQVxsVQK+47E6w8yK79CR
# DATA xxDjcVsP8DtjvMGNhMwaWETDeL1ZLF75QRnGQu9BhjTe62YNSXBDCiVMvtT29DJbVNquk7pfZWxDjM8x6Q1OunOBQBcjhXU6/8/J
# DATA Ps3TEaGlIm1WgDnDuUhwux/vJvOFt6rdZ2Ac201uFt8qMCRMq2mgxzTni+LBGjxcmS9+x85aDcaayqNiNazz0ZyVuM8HQCdPBal/
# DATA gHzlA5byPtCBkR8AxtJb73dPP4AtE5RkELP8QdLuTz7oJAgdAJ1pLDWx5rWUUZZLjB5ebhoeb5iie/fGbhwXg6+KhoNCBEsoRn9b
# DATA i25XUwOUHJ5K77hryhMkvQVDxSCKyBC0GYUzaj+iP+E3uMXcPcAXiA3gBuQ0/RwxI2viakkivdCJ3liLtN/AH+VTT3WVjE2oKWNQ
# DATA eBuXKvzCW73jYqF9MjkSS/xnqEoUhNKo1ppEXHuCALrjD8RE9vaLQGO724BJM453l4yyzU3VrSHmOkRhjRuCZ721u2cRp7i+XV/d
# DATA qu98sLmyvf3uxtb9DzDdywe8bbbeEvvmB+KB+/X1nbWVhx+sbK7RtZXHO+9sbK39/QqkRSq6hXJlqjPFxo93x7uD5s04nq0D04WK
# DATA xm6yu92cf0vUOk2U+eA7xbiUKhxkNWN3r3v6d0YnTQiotN97sU0DWeUXAJZHvN7kv6KMm5Vyc766sABDlyx8v9q8WaVvzZvf98bw
# DATA +9mtf7a0t9toLJbfas43ovKC+Pf75f8mrUXeexLSa/+oPW7vQ4A1AvOoX2I94ZOgIDUvQnzEJAa5TTAp/TYuplvLEfk4WjdeqUVL
# DATA y69niaxKoLvPx8WIc3YmFPXdTiaE5F6Jdo66SmFrqe5IUwmeI4TVjm4VFYDhY3nQ1lLLk584CsuvlLl3QrpheAMgR2Rj4ZL8fs6H
# DATA 2z4g9k5ayhGlxX4qBW2B3yIjeHR8MgHv4+ghvoIY9CVo50Cwowk2GLwnyElA/GxPCHg+mrQPDdP7aJj0+Kisoz1J5NmqP1pfWYWU
# DATA U1v1zY3ttZ2NrfcoL/BkctweLCjUm7Jqrms/S8VGE3S+4PwG2lTNyWcU36o/rK9s11W0pzTrsdNKQSueYpmISex0lUMhlZzsgUvt
# DATA Ata4cKYrPl+QnkELNBdvKbeOFrpu1M5cL/1zwwmecMqS2lm8sg/7EKhFwIEDAlIAH/XJoMPV30SJtgSZ20W55VU2EFZBIC/vw7U4
# DATA EKMbPxZUWF455LzYegrMc0R8Tm8ajp/svVNQTh5GygwQwsbdZDQcJF3vBMrXSSZavnOXPUngiKnmGrY/8ThYxfUTl5pAHHkbzQQK
# DATA NonK2IZVbl1AvbwMxYilgH3EYhjVo32ISi1NyQWnVvEEb/3sK+KQ+ZPdjuDp8h/gk+1DJ1pzbNfZGbcPwNbSS7A8TK3pPTQSO7pM
# DATA TW09eZmOc14H6At4oVthX3yNGZJ8ksSbaspMmAJReFSsQRFbLv4tviWGxyx5Sid+WN/aFlKDUr6N8dw9ORGsu3DcHgGiKpcnQc8h
# DATA k5dGSRqcFuAloNOl26/ffuPW3duvkyUDroqdCIu8TFt47KhJN6PCYqko1kHhdlTG1UHl6rBZy52mmmmxCR+7gj7dqAkfpwAKs8aP
# DATA A4RxOQN27h1rFSOutETVzTUM2zuQiJCpiuV/Y/VaiPxhosm/eM26eMCxDB5W9qSYiVJBKY38/PHjtfv8KooX+DXnyvqvj+vbO+nt
# DATA SsSlkemG0pIR88di15G/OMmtggKuTvF+YweIgBPYnIG7LX7bJjLR5yzdU36F+OP17ZW3663NlZ13YqtF+eya8mHPqul79ekxU5Sk
# DATA B8uAZqVrqD120bD08+mAWAaRqKJKqKZyLZlGRep7Y7HpKP0oWBTNcmZ6cPVGkfj6yuZmi45SKFaHML7A07kWUU8YPsvUJylFjdU3
# DATA I4QC9BC2yvXHutYaHCEOAOHz7O7tc6lpYA2D3yWpCECYXMoDZADIMhuhp0Hvems5k4gerW1vr60/kAPAuzJoKQDz9bi9Xxl0n3Jx
# DATA Cv63FLHXbUm6X1eSo7aQPFAa6/QOQfQrBnzH0um+JMR3UrpWqfpzB8VbFgQ0VTAXbtHLY8AzZEh9iYkgyC7GChm8IQEHwT0QQ7X1
# DATA zIHzCqKOsSO74CSMCViInwz7J8ddcARuWC6Cyjuyga+TKgq/QfImKrF3EFSuFIwlgE8yc6Y8TnBBykgImoiuX54DNrCYvKUrBYrv
# DATA xi0bKzfyalwUUslys9g0ND1qGYrZOx3BwSve6w1MiEcChGNmU9SAj1W/SnavbkGcgLgPrOp8LuS9YHoZwFbRkA1phqI3LXrnqlqP
# DATA Nh6v70DFbz9cW90JJEPj4h3DHc6e1HvJWkOUbm8tEhHYqEAOCerdTS9plZ8iLYF6youwgtinr0pyKfi0o4ugmJVeB+EI2Mmyiubc
# DATA WfM+8dRxwnBZSBSjJpZ/nvuArwC42+20eCPFjaFzcjxKCtIeXUxFteCA7cIUzFdQEogjPhA25CqOCsRfUG8g3ToluoWLhesAUviA
# DATA t0kPFBMmxq0KgOHgl6h8D03vRtcouiLUL3QEoYhYfMkcHbiFOg6vUQDeAVUPB2X2TNgd8DWEpbXhePNjXYRIV0deLEQcsFHi4HN3
# DATA ar3UkRpbwIfKKBF+hCGCZL+uMDTicnkwfCq+cGtmLmlMI5VagjwUIECKkGBBJz85ZYHRkFwMDRAA4ALmWR841qnKeyp4IW5qb0q6
# DATA g5jOdieaAHYMbavdttiycbiVDihVxFSJB9I3zow0BJaoKWXTlxIwJbYm1RVgVDouQ0uPJthrpmAmr/GIi32ga8qNWeIaN+zWcvS9
# DATA mi0A1aLbi9+9qzDLj7RNgXWjhGO8O0aIHdQHgXt+3Cz+BclNMmWDLyMpH03USFVVTHar1RMrttUSTegfkG3ZjFgWFyvpZKce0Ucc
# DATA /YZ5zlHVociFdfmO8MY5wizT3feMwtpPutxuTzVhDUtWefyuE5+gQ9ZJX9rx24wG7ZrbatfizvnkHW/3ngztYuhZEALAS5sinNjw
# DATA Hym7OT0lWKtsTRh+wiK89Y2d1tq6OIg/BG8wXbVUE1HJjZh/B2A6vCf0sIBDFxOMVFOCG4B5Hp4eL6Zw58CZPpRxSh4wcWCJcjwf
# DATA gMwYsSvwdJL2gUhOi9TfuiFbYkjiDFBiX78x4mCgFEVcrA57y7ch/Qg8ns91K6zucAc1dbUVYqgK+4dT44a5hAefh+KbngCnYdmz
# DATA wHRsuSGqRWr4Imq6Rl8Wf6lrIE8ncrbSx8QRRrFFy+8aEuKQYwEU4TgyuU4e8AGwuHxzA0U3hLiOIV3hGeJZEmXacUAY5ijG7KSL
# DATA BzAZ8EgHPCP+KCrrd81AgkVQPL6+vJgSpwLvcNwb1liT8ZPsi1ETFLpT39p6vLljcSbVZOyZKIVgx4UEVVXtAKRwM7GASXiiK2ZS
# DATA A+6uOnegPewQVDOxAzA+PUAy3DQVMGUZF0ccnEJzfm5sV354NTPR/aP2wOeeqDNGAkBkDzIhgMK4vU+YOEEOI2+iztRgnGnBXFly
# DATA 3eZ9cBC493j7Pc//8zQUSEXew343K4B4eSTEt97PuuYKpH4XQ5MRKuU+/klz6UzviOHqTD6d5KNsLvoWORvSdBBnVrSkNrlZdzYd
# DATA qqqCi+X5QqIsGUcOIbMfjtudbo69PZ3DI8MJcirRNVRCmONPHRUSxfBpq9NLELfMglryOgIhhLKdyC6gQiKt4/ZAFNchmxcS69R+
# DATA bK48qLcerT3YQhcT7M7alsUTUtcA/ExZAXTrG6V/9ibPvXNOXzyGOjAUw50Sn+PvvbWMvTf4smaZuHGrn+leXTOLHA6DkPVP79gl
# DATA Niy7AGfX+l7GrjXT/OffMZQjmyt/0UYBAXUUZq/noWqyHmNyq1rY1vo6PSpmLKIxJq7ezV6TgYhtJ79GKsWmqFIIizETqZB1amWE
# DATA eQMwQAPA0ITmOLSk7LAWUrynQAy1aosKVDcYfelR+xkowYAG4AFXPYcv3QPlDyrlUutjkDrYVbTYV2LpFDJldcdcP1zodWLJaMUl
# DATA EB3UfmJplyxHjxCxFS6JVWUR3hTBTBwXt3ZaKoKI5aWaH+o0F3b3VDtLTlE98OA4LvPJp9w8u3X3fJcfDEV1zUDCKUvc6rATaCKD
# DATA oQCg1hYWYJItWeGSAsKVnwhnYs2X3sScTblYnXLA9LexPGdHMvp7IAagH2GmlyaCWpfBPdBRS8mYtkJOKi26Bbb2x12OfkKJZDqz
# DATA pOg8RELRAX/GeoHcNuyGmG9B+NRttwtYSpgFNNQxqMmoTuJ3MSCQpEYY4qKRa7dmDp/euRTctzGFhqhRDB/7rlh0VaOv5Vc5Brot
# DATA zZAcciUS70tJvld+jngp8S20eSgx7GV4MjlGBSJcVdp4AmxtrD5c033z06/SjitVlYhrAz6hcTNjNtEfggumuUwrF9ekqVxQ35vh
# DATA ndCRjeYp6UtYJjgFhwIYoE5vUDPevF//4frjhw/xDsgFcv1Rvin1MyRCvL60uBiWwTOW9erGo82H9R3c+e2lnY8eNLSMlCd0pvQZ
# DATA 46guJ+H0DkwmGCYnDpAnmIDpQyTD5cV3KYJcSrDC9b6xWef1HhQ4mDMZoB7NAB5QjjVmWVtOPH1mplo9jP0TOGilgIygbvDuopu4
# DATA BvMBtEi7yf0kdb29fnzgdU/nzuKUXYg9NG1MalibYuztJYyObh9WoAlNvZLuFI2MSQjOE1S6QY0+wQE+T0eIQRGdCjRAT7/bFi0E
# DATA OLO98fBpAsmJWWsB0DNAAZNu/7QS5pZp6pDUA3/6zVxWlnTBzSKPgCVGDJcx9dVMNxJrFTFsPXun5NAigzZfLpuaQajF7Dqxy2hF
# DATA tHcnP4/TyXjMkYfwjjYLzhgiWkwrNqhLnp/nnJdx+4noPLo5VNVL7FrOzjWqSdrthh/0D7IK10w85IKwGTIWDcq5afbbl+ceSDbl
# DATA hsqRgfmhR21kZ8ZEjq1WoTcYdENBuXgd40QZ7oBcpaWjtWvDZRxQBCwv+SDkFmCOC5IDA3ozILcERXcXYVu308HZFrUVEFMKxoaE
# DATA C+P++r1iplYsKLDLPGRQsRC11jZStEz2+GXubtYwW1QXaJR/uuG5fIY+A1hWKZpvhQNcdVUzt5jrf4jnS2tDU1p66evgn73pTgtd
# DATA +UvGSVzHUqCjSSn1aH55rXOK2mUaew0bsqfpci0NxUvpMy9pac9qYGrjpqELXqoDyrGJZh3ceeRsuww7X1XgPrFef7e+5VT0arQx
# DATA 6CpMXRQ0fjIUHW33gR8nJwcHvf0eOnZBXJ+MUYQQLdA6wKi0xQHuqJcgqI0Xim4CdZkcj9EVFB6lhFmo5udhTOwWTFcDXKAMlMti
# DATA tYxXuPRmagj4yyN7ZSN85TwzpJSboXRXnq90YAop0qXrq9a2u/6szHrCfbqUIj5VEvl21O9pqm5PJR92gCmlquGn6uy/HdW8qZX/
# DATA S1HB55Jxr1IhP8V5CQLOrYdmUsNnEvBVKd8NvftlNO6u3jptR39pv7Nc2OQZOuve4GAY0sxzWGkWXLiORCIEoNxlJEcz6rnhvmlC
# DATA CGnXp5Bc8UoU59gK1p5PJ+ErVpy3wjZ6Q61JVHZYzamOQ02TVrHzkHU7xHxZrY6tsXcldAMD0q8ZIx3evylKzc0abYAIbGzscDyO
# DATA xUX1EyyI/d3GPWufNHEIMIi5tbb+9kbrbbHAuTyg7GJqPEmggPr6ztZ7ZglI2I4DlzNNtKfDJOkcDnMznf/t9WnnYDCIT/fczBVx
# DATA 8W86cQ/l9vn4xa8wL9eH8NPyYEg5F8mUgLUMmIlcimdSbgsBANpXlmHpjq5cFd7EiMIaRBXmCfmZqrFGWmZ1NX4P7bXfTVNVa5AB
# DATA bUpE+kl5Gj3TOxomoEG8QC2QMBKScoem18OFg3mOFK0HN34oE9PoaTpTX8+rnNjmTBZ4rkI8xCt8L7yAz3cHN1QIQHo7QlmljY3J
# DATA 61D0PX0UCtZbnMnVRy5MOCBt1VfuvxfP0pSZjmWXOJ5ZDvZMBWpyNKt8paZn75KOTiZIQ6B2ZFNelA0IBerOtJPRpat/NbpHWmWo
# DATA j1LsIi7+cfsUjluYcakdDbqAGz+iLDE6z1Jlbqp2VtEzD2gtTFdSRSOfkmSghF0sLp0NfkPc+Z81M7ZyrEFWuSrk6oQ8c59efPni
# DATA 1xHtpLLVlA4mH9/VJ5i9tpCsSsbWZVgxJcBjmBubxsFviy2n0rO7XGEJhad9JoJmbI7Wo7XtRys7q+/ELzPLnFgJJvlfL37nZ0v9
# DATA DDOlQjq9X1IKwXjKpE49ruUxeU4T9Ryza7aQFy46VedD9QaynfhOP9mpiIpTi3ez5zj5H4w0Oq7D5vR0Otn+BWHLgJ1oBELizBxF
# DATA wVafp4jLlzDsZGqjvlEj+KuIksZHD8KQgSDCCDXsnWjvlGJMR8PeYFKJNsUgQCBxtImKloVBdwKH7ECprGyA6NRhCc83oo5ofziC
# DATA vGZK0dnptQ8Hw2TS2wcV5mRI+8u+TIt+KZN9ij2+ZULY51eDGsthqunr0rzII3/ybeaaCYdDb0q5wutTeNpXqYxNJi2bu0p69mgZ
# DATA Fdc0KRiAv/3e9k79UWtzZfUHkDFFejaJg+Dm4504q6fBvKnGGljFnWfTXgaDDhGAY6R//U5WTTj+0zK2GtuUTNjKp96gwupS6j0e
# DATA ODfgzUmEfjn/kFwSFBynpOL9uJeIQTi0wX88lVLq0yoHzKD3bBvxFwtmjsvKzhGlRDx81Hu2NihZCTAr+BLyKnpVpgdAYIDWBF9N
# DATA TOUMaAPB2sMrznVxEbvBgKLBS1G70+H1npyMRKswEkS9WAy8A+gtfDot3PFskoGyFXyUaHsBY+65LTQknD+0EE4rWjTzDhA7PBZl
# DATA imJY1emZV61FSIgEo/6pjCUTS6CEGGLOW3vDzqmNq4EPqRNnwB7RHXRaElewAE+lPURgioV4lSA0ywCIITNiSkDFgJIyUIAFsVhC
# DATA iEVEW4jzVv2wOzicSIkbjFnQb9ffFF/Xbyeh3j9FwzSJGFiGNeRHOHlp9GcGxmcTlQkHoMUzwm3IgzwfMkUjrACIpu1xt8VoAdga
# DATA 7i3jI5igxASRIP65h4DEePLBGorpll3c95Dybi/eAgFLmrfitze27q3dv19fj89zqHjl6UJmIwUfzQf1HfK2xTukZoZ8sSRHxNn2
# DATA cN2wZcA0o3FjX7hwiGyO+ikdQQKCTyFeACU3hfYvpPrZZrVGabGhaLLCOmU2r7alh93Uhkp0xpT20JtNCe+0kI0LTviJcDpc/uYi
# DATA yNLHFKtH9HP6tnj5YSSC42je2VtDoeQvWbvljkxRsJei/UDkcc6WbW5sv2zT+siRFYUZTKgFCRx9zt1oZpIYl0fY0irM0+JtO+P2
# DATA IDnojst12NwoVpDVb/y2oIxKLxHMsTfRqrnF6HtwainoZ1BlaYPkXhkxM86ngYBIs4f7DsJ+Om0pZrpjGCIslCwR4XB8JowX+gq4
# DATA QCDeCcbFMy7ZVvdJD9UL59/2kg0RJrb0JYkTF99Ce5/iKf86qXL5zt2/IqKEGQtgOOjQsG+CNjWn5vh/aFBDtqVJYrQVKyQv6XY1
# DATA 85P98qX2hlQiJ7Hwmrz/M5C3rcb9lgjbpGnPNnMVdJwuU1uHg9vW4QBMd29vPF6/7x4OvlG1qNWg75IHj1IAwXIyfUtJ33Nb7FNZ
# DATA aiTdp0voktx5NMaiM2wJeRDg4awzpnkfeEL4AVKrSMccmibfax6eUoiAxisKqg9J2LgexgJ0Xg5ZO937+LMwPWyZMQW3N1Z/UDep
# DATA 3CzP8hhFjxtT+TSRCihy0SlJNQxhruND1WCxEuj6rumYwIoq/NM6GGKyIEyw2gN/eE6uCXTUaoEU02rFMuvxOEFHDrH+8HtlZXx4
# DATA AjCGm3hHZdoCC2lLyED7rVbReBPyk7Xa/EpBuzii8+YmasAZaBh/ifPZcDRZUC6b0nITLMzcafePhoBsXCOQYxQPtdOkg2yAMOky
# DATA 6FQMRVkiYeKzMrSkmdkNGQeZ+RApz4tvpt3vt/e6/Yz7aGbLrgK8QdMLQLVpxn1G7814gnEpuREczMrP4h94WuqfIFQVN9PuSY9t
# DATA rIsuuuQ2uvnWn8FZfOuE8t2QWwmtbQVbDblCgFZ0UgVRUcUOhdVxQHNp5g18i8wb+FUMGH/D2eHvOBP8HUddoqOH6yUKMnEmAXjf
# DATA rYqDn/A7jzT/4lHNrsSjTgvSzYZwdavOVQGvCF0sYmvqsooVdFiVw5ZdmLnGMkrU+BN4EX/2OnpuQqj0pJd2iyrO/c315/pz/bn+
# DATA XH+uP9ef68/15/pz/bn+XH+uP9ef68/15/pz/bn+XH+uP9ef68/15/pz/bn+XH+uP9ef68/15/pz/bn+hD7/GyP90kwAoA8A
# END_REMNACUST_HELPERS_V1
REMNACUST_INSTALLER_PAYLOAD_V1
if [[ $EUID == 0 ]]; then
    bash "$directory/installer.sh" "$@"
else
    sudo bash "$directory/installer.sh" "$@"
fi
