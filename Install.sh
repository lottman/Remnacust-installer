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
HELPER_BUNDLE_SHA256='c1c1f4013933829793f725e1420a9c369d68ef84c31e3599801eabd83693ffe7'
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
# DATA H4sIAAAAAAAC/+y9e3cb6Xkn6L/rU5RpnwBogxBAgleZ7rAlqpuxJCok1e0emuEUUAUSFggwKEBqWuY5SZydnT3J2ezuX/vP7Oye
# DATA /QIeJ06ci52voP5G83su762qQFLtuH1m4p6JRQBV7+V5n/e5X57uP9p7frT3jd/mf238t97t8r/4L/y3017prKyb7/T79Y217jfi
# DATA 9je+hv/m+SyZYspv/Pv87+PnL+PdJ0/2Dg/ij/ee7x3uPo1fvPzo6f6j+KlgRvRpNs2Hk3G82oy34j9KxvNkeh2vtFfWoujR5Op6
# DATA Ojy/mMX1Rw3+Lj7MLsfJm+R1Fn/3Yja7yrcfPDgfzi7mvVZ/cvlgan79XrT3OpteT8ZZPMzjq2x6OZzNsjSeTeI+Bo2TcRqnw3w2
# DATA HfbmsyzGs71kNrykH4dZHk0G8ewCL46G/WycZ3E66c8vs/GsGePxuH+RjM+H4/N4OKPRx5NZnIxGkzdZ2oqiWP97Mc2Sy94oi6Lj
# DATA iyxmMAwG2XQSf5yNs2kyil/Mexg+fqpTYKAkHkyzrMkrHGWDmZ1+MJlG+WQwe5NMM176ZHaRTeNXw3Gax1jrm8n0Vd6M86usPxwM
# DATA +1jMdZxm+fB8LFvGIPNpFvUnE0AC+wS03wBo2GOGyS4v5+Ph7DoejuWLBDNi0HE2o3HjPJsCPLGZvyUb0qXltLb4cpLP4ooFXk2T
# DATA /ozWIyuM6VezrgjrmiWv8Pib5Dq+nsynvPt0ckkrzi/MSAzsjFfGg7Ti+KNrrHo8myb5rBnRi9UglfmG41k2TgUO58CtBJ+z4nxR
# DATA aT7AkLCCMJNBnGAzk/Npcrm8jIEuaeEEU0IBIF0yxFM0nDsmggsNMpzl8RwwzAG4zy4yQD6jg0pe0aj0igVck36iV6cZEGVKCIap
# DATA dJFNQrPoaoqtAQIHd2zaP3y31tlFMqOdRxd0fwiiHsS92yCXoLS+uK7wmZ4LSmKEy3g4oCGBT/lFo2mnwB762fA1vTyf9mnIFEg1
# DATA BXKN4/NsxjeHX4ze4EDw0XuVnvFO3U6P1wHIGGvry+pokDHw9E3E69QDwkWgddrhXo0nb+y46YTGzGlkwJfO5HH2OhvRvcjlFZri
# DATA NpzCLLOsPxMMYuKUR3KZ3gBtZxlIUlzvNOIkx6HP+C4LCZuMg+3IKusrDewExx3RCpnmGILw5mLYv4jPAcSclz/KzrEcJmU5E0yl
# DATA ZU3v6CKM+YAvZDocXAfzYau7uMu4OCkR2B62NwAAAcYU6DZOCd0IXxlXaxYzhgKWaHiJjb/OiAjmQKmULhaen2XTcSIE1F4VmlXP
# DATA okmnjM/XkcGHN0Pg5hVoY0ozgZ5iRZdA+9fJcJSAXPK9EeqReicziYbj/mR6NQH5ogvwLBlf+w+UcJX+7yJLprj8uAYAS5RhgPk0
# DATA OcfHnoBmmuXz0Yw27lFGDP4JSDk21CxQRHe3sfKUzjMkkXlTDlCGBZCu4wF2JedEe+xN5rOWZQcL+IDwKoLxKz4SOcshJlQY82ZG
# DATA 2YwXzrCWAZI+rkVOl4KeMWSbUBPTxrQhrGyUJblwrjzyr+Zs4g3Veg+eZSlNwHxwXsJzGHkYkPkc2EyQZDBlblv+MgQbcocOkS7M
# DATA cikczz6R3D+dDwFn/k2OjtCGyHSBbWElhLjD1BATjxwNwoUY+E7n47HCdmogE/G1kFdAJGRwrOWYngHKApP1GObCPcvn1sS5RIk+
# DATA BhjJeQ0J52W4pl728pkqEGTx0W2Lp1s+jiejFFtXFg15AmdCvADP336ehFk8c34ht0QeB2NK8oCnYF2Tyyt6Ls6HlziqaXw+SUY5
# DATA QwRYMcyxU6wMb4NguJWwqGQBrXswa3rxVMQr/XyR5JEgLF1gIvOLX1Riae4OXuMZ6RTnYP7Eqpw0p+gNItQfEifAS7mwftDG4YzJ
# DATA GFEhIq4YwaOv5vYJ1PsiSQ0mJPvRoHuHz47i3eeP40cHzx/vH+8fPD+KonYrfgxKO5aB8djSsUfll4TZ8xGb3a2a/d15AWk0KyMv
# DATA gRznYPdZgvVbtrM8GoL9j5I3yt6Sqyu+nwURMjIiJN1SHHaeXQ4JHPM+XazLJH+lS88g2DJp91dOxNjOyFScr6DCO5UzYOIYmZXH
# DATA 8V6CqfQREX/TFFeaTzuPl8DylvDUkr6Q5UsM+iU6NYgAYENLTGJ7xInSIW74HPsnIWEyPU/Gwx8nBuDHk3hJGCKGkJUJkIwyMJiC
# DATA 0ZG4liZXLMrThyvwDnMQ9E5E/A4EPb9gGsEESFiHYfCONTcVuoC4cBAl5kQXxlH2BaRifk8IiMeHeHEAhd7YRBfuXfAlXVME3jYa
# DATA EoGnV2jx8tdSLxHmtMQT+0+xBLDUBxef4gn6ZkkBkQ11uWBtYzujHrQ3OI8dqSCjPyuAQWSvknMw5zKMU0YQFrhE7QCLEragzCny
# DATA IfdmMh+lIrSS1JOCzPdnQFmswkgvQ3wcDY20gIMZ0EmwbKKoRliO+0lPuPPBJWjG2Rf9DIecfZH15zPV4ehWR0TQIEER+qj4JOwX
# DATA IvfrRIRiOq8Xuk9CAogkoznIoqUUUUAp6rzZiePBPtmArGw4vBV9lNUI7Rf5kBgnyQ4QXaDwsFTOR0V61WuQFOKVOfSG0UjPARB6
# DATA nRURne4n3XTCnStvA0wRsjFNrgNHhPY0qlEcJlMryotaQMJXpnoVq3dGmUxYdMSY08n8/AL030JUWbKcN3hADNVtnA8y5dgixKoi
# DATA LesHXIST2VleZzI8fzFIwMMB66tRcg1SsXtFm5oO6ZiespT8fAK1EyTDiA/ZFzNCDt4vaw16cInMNyZ6wvDGQJfDMT4BxV4PmTtH
# DATA gyyZWfWJRHs7M2534s3tUG3M81sRP5rhgISxK4ySmYoXvG3w1ykpptfMdwzFieuKrIoX/ib0haHqeyripEYDM2Q1ZxIpMOUxeFxH
# DATA jg0jkZVeQFEiPjQEq5VjiY0hxJHt/QHpfd45gI/mrBUkmDZnmsmbJJEtYe6Cc75iYuz4SxLhts6bolYLxHEwpE4KceGRLrNslsv8
# DATA /Sl+nYqA02nFRyLGPYIkpNx8yZPslkT5DsiQMHzSq0HZ8PNlQNvZiCHX0b+kfA2GM2JDB70fZUy1aXh3q8aT8bKKZWbQxCO2R7OE
# DATA CFYa7xtwuZc9EMo9FCI85N+gEw77w2QU5WaElIQIkcoSupKTc/A4Ep/1gTzuTVLco0lZb7ET5UZKFxgQ9Om69+ckwKnKdklAGEH7
# DATA nkNVIpk1UwUwZ90N94K1n+Ryguc8DYw2zfRUyYoZwpzP0XVO5/t02JsmRMiWhBsqJXZCg95NyzKUl0aWl/JThEIQ+iajTDG+njQI
# DATA dPp2akAwxqGAHujZgLr1XyXnQtifJT8CCB6BSE3G1rQncqTSIicCYAJ+PPIe57vda4jwDiwfi1wl5NSoAXbBam8DIEvz0pUHmkGe
# DATA FhaWxGW04eOSxUGCsM8qH8pLTMQoEMw/nMpDcAA270ZLhVUsKdLQVYNpDaSmaRAVF4MeJckMBAfA7JuXovorqP/ZiAj7OAXxyPmM
# DATA BTQQRcHlDAyMdqjKGp2APBzVh4QG1w3iwrJBIdghVkAny5siidD0w1E2FTwU/Q5yqjMRynO4Q+7Kyl0DAZi592hMutyKn48mIA35
# DATA 1UQsIUJgAkIyDEdklFIQjUZRUbkcw3yiRkcW3WcZQRiXdTRS1BnIKt1OmTg3eFms1nqTsUFr4pt1ZKOC7gxNUMirGVtK2DY6gd3h
# DATA YkI6nZUUAsvGDGJZJmhubpwZtpZHxcvKIJWNjJav5rDDkOI0mYjArT+QTuvMOGQMNRY5g7nGdOIJmYAqMIKAKSp3uGS6k5F7ObyU
# DATA slrs6gmh5xcJXYpmXHWOkWX4nvhglbJ4MByxHJVP+sTHU7msepryo5o7FexiX8yKV0us1imYl4JN3AzX4+RS7CLRaDh+RTR73rOg
# DATA MbKAlf0XWvHV6NGMDBPtkc0eXguSPdJklhgriSqmrMIKKgygoUJTmr3JsrEAOfLX4FnsAd08AK9cjyqoMo4HGGTFfGNJneYRWV2n
# DATA mbkEcTKfTbBg3Z5oXuWZg+kime62lYTXtEjxrBEzTy7trlZa8UewhfXjF1b5IGVxF9qfWHXjc/YVpBXiEiOj+dmIbGRHIB5Tsvi+
# DATA MLZQAjO7JLCD1xNRT4zkJvg0I/SLPDsEPX6ZzYxdxcyffUH6zZCk1ASSAhkw2B49H49gjqExQjuxoSll7U5VUKgnkNXlPIz9i3Qi
# DATA pyuyWqqf2X7qLYd5n1h6dSSxZY3ZzsgMhRgd/shnwxl0ApG83eDF/YFNw2oPFfhcjN/TSM+E7LzJUBwB1lBM9+J1MhKunDuQ9q5D
# DATA 7Q/H+zlUShKJSbdpMlhU6hflNVhU7nwIUGHJ/SKCtNVbfYMR2N2IJKJET8K47niFb8jOpG4isiMAZdiNY1ajAnphcrXR5BbD8gkh
# DATA jFBfclHCjaN2yktR1kLZFdrDaJ7jGEaiV2BdTMeNPZS9L0TpQA+HI6G39JyzfxIxVsOQh6fGTUMWwGuGRWTwPy8qDHQdrUrHphWi
# DATA VtOhyGTKFwTCkap/TLDsuTFmMLe5mFujeLDIwqFFutX4Ep53OjicjA8JXAg+oF52kYwGTb3d/JXYGoZkphVrIC2lydeY98ZbByAu
# DATA hj02YQDsfGGMIi9WMHGdRTyi3UaWuo0Dc3K1Rw/ZJi/ndTG8EsaDN1vk+zZQU5MGRhd07w+n8EaT3E8SfeDeJgwhCV1tnlmAoUxc
# DATA sG+yVsbxEQuIaiQNvdgPydLCLKTTjgix2KsAgJPjLYf3CMtbbREFIU8Yvf9SnEaifB/KVX1CoNkFf1p+xAt+TeIjxnzKF/H5JDg2
# DATA Yp1Ajh7xZUi2qWXzJCHBBCoWAEx3MZ6MJufEPqBBJuxicPDxzD647vFgPgL3HjHGYLPnei/0eVJ8IHR1OobpfLb/4sAjGDM4qaCR
# DATA JymUV3H3rLRhyu1nlz283tnaWqfbFBn7N5tYDXIYJM3IHCQg6gdAwJTExc0erHNYLhZTg5BCNsXLmhAYaKvqDcRxsfYApO8NwTmK
# DATA kwQQi81scWgWEdeM/yppewJ2IaMQUqcwltM+lBBXMEVGXuLNJLZCDi1eTWGAYtTL+6ME4Ra0E3bQz5RRMfuKXZgCABwY232VinVA
# DATA kcDxdTYmqsoKI0g5idq+QMuySFOuOVPT4VRwDLe1psDUnVlolo4sqoYmzq7bit19/dQEkzwSg5njOnqyhWgTsynlyLU8EGCEoVj/
# DATA 6VC8aQQ4XJPh/LKaNI/zK6j1k3k+4liXyDNT4Rv18RBOZ2SF15CYW41ZD6NXWXZFp0XWa7qs8r0QFiv0hWISCTzj64isJEYgeW09
# DATA Lqnq6eRMmhqhWwnPhnNUCBqltyxA4Zf0oKH2xfsG8Bib2kNexjlfHChqzn+wwMaFpybGUh3aue0xSggETcIBGYRRMOLJ38R+HFD9
# DATA IyHRITJXgMZhxz9u3xXc2jM2FBszoAYZiHuJRNtBRvLvmo9mz4wkpzKwxlFV4JtvvS8JpSpbFM1eVqseqlQYvKTWFWPy8vHVEAa4
# DATA bo1AYA61W4Wr6rTK1PEy0PgMx7i2owi2nWNz65mt9wGoa890WImKDGYFUjRUiw3wQMw/5Fp8TbEnKUUURFHvK83BEWDOTVmlKsgd
# DATA 8DmxYL48q7CJNowIrFoeW4J09blGK7gfSMkxQKXDWlpwNZawsX5D5Ezak5FKmfiDrE2tRuvZ08reOvXxkS0Qz8Tio8dswPkJzEK5
# DATA ccomzqvlvfwGPFis3eQol4vd9G9ZgXVbGhABUAwyEFtGpqahB7xSnxmocqXxVqxLNnEs5zCijciDTtIyWbcv6DqQwZwNgQjYKyge
# DATA 4oEfTwr6kw83o2U6gQwBbGI99KwqEPOhkgwJuYS/egNqyBRHYeUZFitUWUl8KkaptAFTu5sQ3vBbnCGADNMckXnFPREtdIs8JFio
# DATA HShgPcVZfMsxo7voQWaGeOEMwmnF22CtBKyisNTMUjlbyMWYZ3l7KPMIdgiMDZzUK5ZmVxTVBxuk6iehkUgCfCBdj8V1w4JOEKAU
# DATA CCZMlcMRsLAe29uNx9IYXUQ8uCRvB3EBazdvkmJHKim5iV9PRogXlR3l8KAD1ei3wD1o2Lfn7h1HS8n5OaEt+VGHZqUORLz5WR5E
# DATA Lhk2rSuPjHlTRClmjBJFggUEgs6kNH5NQxWjXobLTiBR25TzsKtyKioHuYPGrFpVHR97zPH/zY6cxbGfzCUEz108ojA+x3feSMff
# DATA zUDAnHWfEz6HeKFMEKbAy0oOGJoyKky5lm8JqYkc38pBYwnwawvZl+dgu8Q1BN4sU4QbU7NKe1VhsqIIIrg0zhw7BIlRRvjIzlUw
# DATA cDMrh3ICnsFyFTvXLq5zllWFm8Ni7yzG3q8VeAlPogT5IJTCRsxF1ca34RciVyDkBwF2bNUyI8tgUR90CWY/9twzfrK11ITTMZWR
# DATA iE9hxL+zPSbRmylp0mORzZox03CRwcA9weTpPlCg4TUiK8Rw6j2SR54NyIh3V8JvGJGhvDMkPLFPjDtiWODlg+mTS4U8B6rsGb6r
# DATA zNaEvXmQUd8hx51GTqi9zVoqPNk/BAk+kFWodLPQ5NesPu9IABvf+7ybxg/JsjP47uVEPO1qpcE1yidjDeQQ57KZi/QY33MwzCNn
# DATA abJCKWMMRdm6UDoVzBdhMwm7pTDChOQ/FfxFplIc9ShjqM35x6PxEd7BhHhGq/KjFKsWZqQqE3PLymBuTDZigp304fJleUnUPnJP
# DATA k0+AlHf6jqWkyFhrvTDttHrJwvPsZbC6WqS/9oyott4TiWXBxe2prsNXUs5BwSz+DbZ6Q6IA+OvnpPnzVRHMEJg3RMATaDl7bxgg
# DATA WX2gqquI7T+5NgEq7kuZmE84GsynYmOTkxYTrZVgVASPPR3yTnwqaJMeWDiYQpy1vAJ23V1VkL28hI/NhWgSaUycXE8bgaloXBfL
# DATA itxnplEEYmcNuW5EEt8qxCn3Qa1BTp612OOHotKSAjIcRzCrJZ41FTwf8pdl7N7O8oRHfGMCbQdDcaxFCy7AYSDQv3GRuBBocw4V
# DATA qX61qbhOKzSmQD8zxtflwkh0kHJD0p1HNycMFT9sHuhlJHlkC2/BnO1nV1k2RQrJMv0rgVA29M1Ak3MBhmPRrsU5lnGIhcCpwjdc
# DATA 5S8LbWVTCq4Wyjhggq7Hob5bG3DMt0ANHKqhetc81SwCksWZ7gNJPLOctyySyMls75sGhuqToC1am0L1pSGUD5zQoF32GvasQzcN
# DATA /QslImYDcchATVoO8bYlXojHMTlqLp9fijDPjxiFwkb6RDPK+eI94yhYJSXdByke137QCEWb+DzPPAw+BycwKHA0IWTF79BgU+PM
# DATA yR2XMh5U6/hlxjmS0VwOBNtoSQHHJafoPwqYI2Ec75FEORzrvZJgQbMtISXFzSJscTLvzWAtl/h8Z4vHwUxGrwXKg+S1hNizRJAw
# DATA cXxSiCGy0oNlKxyt5AUZkXrRjJcCQAWRxNHs+orltYlEkAG5bCgNkBNmY7n8Zu1xqOQbL+pcc/iy4uSxbIIvRsI5by7opPBoBCV4
# DATA blYpRwS/K5CLuRMj85VYyLFwTmbRzBdaGEXZWJGuEuyFlZvD8sZgdZyu3yzhyJvI8XJixumcJFoBFVlY7QSyXPiCaWjm4fQN5tNQ
# DATA PbbMsxRAOMZmPzE2ZRq852Xx8F4Q+b0vsSuihu4zbeK/TYiMf8G8+Dj4ri8mKWwxGKqfpWQub1IMwMVkqhHa8avsWoArpG7oxjak
# DATA lQGswTOsqkvMTDn7Ia+wIZh4tGCBRH2iitQaTirLF8tfWbA8srYgjoJC9bIiM1HnG3T0OZGC+ZgpqIqmQeaGEKzIUEjKaJtI6B6O
# DATA i5wPQgTEFCP7kvAUdvUhY4aU6dBLQnjTo1APStTC6e0PAsfSuEQkfcOlIfaqbdFk4ujy41IGmownKpgPWxcd40nj/f6ctKU8sm49
# DATA YX2Jmcq7hRo7MfBtizSkw8soOEsK7tB4Yo+vWRFNI4yustmcklyNXBmJ1spBG/VKQ2G4wpxFQnyCFPtjDbRdIPHJvkNrsAEqG+h6
# DATA ma93RpqNtuiGUcLrfGZSy5wN2FpT2G4SDSljV5ganfV4Ii5RT7bD2zNOVBVnCQlx1/7NKmCkJkmJ9BxAnEPXbMCVb6KMGOt0QOEb
# DATA hwfPGhq646/e03gWbbwcoZZEhSHMDfOHM4o1SYYchG28KozO8ysyyUqUgPpF+L66K2OhMPU2YjMGFauaikhRCTgWl4d3DUoswqov
# DATA SWQkfBXg04yNEm8usnHJQUNEKhsNbEiBcfKlRMcyCQpiPuXS4zwpzUyEtbweTkYEDtncfCQha0SsZ5M+RfcNlA27qLKkP53kuT8Q
# DATA Byvccg+EIiw8ZSP1stHL9wVWXhzJwuGXrY3CpNRFJk0fcONcZfUuxIV42cXBslExdEz1Tp7daH8gz0wLSQSENPKGFgwwgY8xRszH
# DATA 5FxgRzQZATUUQLUnwAqenl3n1zjOxGC55H3nXAWU9DTN/PATwm6NEy6ZD63HpXdtYlIkg0BS2jjWbpxJgss0M8zOOaZaUfUiNHNM
# DATA fTfqpTEhBOJFMg4EFh1BBSR6QlK5KFZK9G2IypI64gdp+0alIC4hMoxUXDZiZyvl91BcFyvSSeXaI7Eqm+hsP3rUejPF/Ea/6N1j
# DATA 8d15ZiJDyCcmP1fGFqdPBRRMRYBzEkQkaD8qhUpQAJkwHrPt6h0sCA0RU1JVkAhtItEEdUm8ANm8nGjgSPUkxsebzDQdh8gbm2jI
# DATA yS1Ai9jgX1+AIwo6Y9dy8arqiZm80WXgPVLaoDmRNi4axxuzwUKEc6vhguTYSBItWD5RCCWGTfWvqoWDdaTQ2xNGnrEbzpQmYItr
# DATA ZRSEm42jl2Z0hJx7YUK/TMmLCeUNGWrrI7ckmWgQGMV0YJ0Vy7NnyJHxKio7FuRWdMFpvhxsxgdnxm7cSiTCcB3+SRwLjzUohzVH
# DATA E4hAPiPyI3FSyNAIDdauZEJ4q9z9edxZY+LZWS/O/ZDkSTL0H9o0SlZNpq8to3KJKp4JWNxXNuwDGhqDB9huTfu5FfhdvN3U2ABL
# DATA /spI/ZXGoylgFhcXyRaJKNLDmawYZt8XXoQX8MHqVAGHxYmdD8dWaXWYiUFc5qj8VqXCsM5m19+j/NHpK6aXkQeNN5yClntWPmtU
# DATA kQUktoSJLB8G2qfmMDUXTYwUzP7oYI09guu/JJfyhzi/J1MP4lbXNouUCWD7QoDcSIBGDgxCokLE2BQqCW1HIvRUjWBz/SVwiH6V
# DATA mZvuUVEPVZ5jWOQy38DHIHIKX46DUDG3co4O8JeOaHAH4OswuoFobB5sD4bTaeVRgSY25CZJRRq2GFAqwfxS2S4vw5O2C2IkSQwc
# DATA z+eeUa4nQTCVY9qkWAg2E46/joQ5VW5Yo9qFPhVCsYoRFsxpyZAAiYwo0pIaxCMbyshCCe1Y7xTp+sbjYqNGnWnbsMQwjC3lODZV
# DATA UQxPHkqIuOgoiV7zqnAbj60ujNxKRLUzIiJkxvJGHKlV/iigzzhHiiSKUv0nu77IDhh7A7I8UFWEQFIxgnheX2Dz+HYVS3BoGO7c
# DATA c1X7WZ9etarQX80hWxWrJj2Lo69hvnjNRXuI/ixav7Mn8GJFNJ1UmF0WyfK824hFaubpNpzMhmT5qTdNDqEAABj+agAooW1Y20Au
# DATA g77Oip4iE3nr+oxPUcnpEAi3KpXvlgKQvLszKd6mphGCNNRaXaouMdQL9jFyki2NQRRuZkRmJ7Y/jERbJ/T0PQ26WdX4wQqw2s0W
# DATA qxPDsdgNXBQE503ZHAdXH6hwZppuzPMTW0PwaGQxqBzaRvorCZTYBwiTl+kgyridLdLZpFra68lQNUKOCwvzgWa6/Mwvr+SX8DA3
# DATA 3ffxMwmZeXVGyqk7mdhByPyU4Leri4BcdchA8YkXEsWiNkX0SRkwVpIrRbqZyq3TyJZqE7+mZ0ouCmwx23HYCiCKaiOyQqM4adVy
# DATA y0YvKBajSrkvyAGCzj4YjkMQhokoLl+V8DWRFPemizHSwSMdnAoX8bWmizNQX6E868ABIsTFCTyZhC2/VKZMklrX2wivJCllMNNz
# DATA 4AwCRc9n0EInDPMgZeZeIIw8EHo7Km3IvMH7GGa5t5Po7p1oRaehSANItKL4j+FlZhUHx9CUwmDohfhicj5Fwmw4nSsqLteFyvfn
# DATA 6vJzo1rorvrQjTReAsu5siquLIrMb44u0G+l2xUaW6zhzd1Hgpe9XmSc1ToRJDGxBmUBYcIg7AS8TdpL+R4Ln/VXw2OxzczOnWoo
# DATA w8w/aO/8m16KVvynkJVYg5zYuhVUOSgoV2g8/04CDGJxSX6Joq0WW+euOM2G4hpV1FTH3ieSexWE+JvYQd9tkfSlhEMhJwqMUcI+
# DATA zCJJM6BsND9IxMvR2x3D6T5KJCDZ1u8oh9yxpZ3FYfUPJMb1hDWZ6Pg7HNGRtyxdDxURYtJuMcMo94mFkZdeTMIEezGDMjh+mC3R
# DATA Z7mLYaBtFd+Q6OlCsmCmecKi8UkBGO/WKxHXrLKKQwhrd5HBzNZ8kRQ5AXIpDVKQTeUIZVMOBqUbL+VvONiVpOJdw+30ARWcH8M4
# DATA kpPF7BJIZkJL8AqXSLL0ZkFeUOjtCPipoU65J8qWdUSrNDQ1VbRp5QOxBeuJSOERnhNOyR9Jlk8RqOE9IJOwFlEhl4FJ0ZHcwSFD
# DATA rHcdZuN48qKrcoVKMEtkYyP1yHlllkSy9/001hMks0gyoZRd8stCibjlPKt0UUasY2USbwpl0DzD8V0iaJTHgLv1XHDGrznFVG3R
# DATA RZWoaIngNXFQ47i8Ow3pFtcNAxqMwt8rkV7vgH3CITEfFJpqH6BoGbqcjoqbWHrxgYj7+7pGSWwIdCE+LYYTdjxCWwBpTkURQIGm
# DATA iC1lTrwiV+UQYQ2xlbAgKiMwmBItJJuumCuw0H3mb8Ei64I1kQATFX/nIPZZodqoJqdZ9o7sNgpwKgjJqk8TxalQlHLjDdN0OOuP
# DATA LCSME5PnrOxFYnNQsEBVv8if391Wqgc8nVwj6u/ac5K7Iqz+WqI7E9edXGF3TDUQ6HZTSJdgaxhAy+6eZUnXk9Pn6E3+zM4YSnyc
# DATA kxmEnFrnRlWPPLFcH3aEOnUeiqZwI5AUiWJpukhBrnqcjOQiEmSm1nLllyajeVwYEudOdFAi6AXPnZuiZ2OxEE6mSyYIpiAg0m2y
# DATA 1laOg69KhAkZs1caLaheYn7GTJx0Jcwm0ps2z11lPBf8bwIGdJm4h/6qbfk3zZoInnOlWXyAq++I6FrwdQRmk6VedYiRb1y2Azdd
# DATA +NCI/FhUsFLFGpwLsU4R6s23TcMfqHwbO+q8s2bhGqLbmERbm64clYOKB0W0YMOf5PCqs6oIkmZEVhcV/4ynWLa6cEnsDuIyVAXR
# DATA yNz6qqTTirnlLke+2ZQ35IqLNPUYJ6MlV3bMhTkYI2mkR5SbrGxOsOLiOwQ0Mcnl/IgNJQ3MAewECHjmniQhujV7QlfClgubFk9V
# DATA 96ajlOo7WWqzLBVcAsXaI/ghCi7AQBIoIim1wPFRdJJ6wSUinG+3XG1XhESqJdwihsjsuu1FaEFmKpOlSDHSQjq4TrRhUWxbWgq3
# DATA KORhfG1MIBEezdT2JK7w4Uxsa5pDRY76iSoqUuCUI4G4xANrsezKrNvCZ2Mzckny5Vrp7h2ZDwFAiSQfcpnyuVrs5Qm/8mGDiAwK
# DATA APIpL2nodsEwIoEGIlHY8oxaH1wivRfstrQvgxh+qjWPW442KoirVNgDa+Z8t5HI2+PSQiUja2F4qC8imNIFYdgum/MjWyGba0NT
# DATA 7KLJ3E3vTMGxceJJ5Er22kkK6QGWMbPHPyzuK4aEaGZdnGT49MJPTTLUgr1iD2RRnLjAZBcsSk66c1EyMqpTKfoIh4YoiLwy35zd
# DATA EaKDKMPD3Le12Apa9VU7Q9OnRdE9aFHZrc8u/VTxhK/EyFeRrP7jQuup6t73i8hiyudZ+4t6R2y5GK0sSizBqPoF1Iq1MocXNByV
# DATA TNdacFNkLmNZkYVJklxVHmEUvil8xyqnfujFkFIXwWAkiFokFeO4jHQAl2Om9hWSXQUdUNL1deaCIvjOUQHqaT5PJDBKxGRscpwF
# DATA JTqJqY7C0DZyQMkxC13zstV9VZg1NYrinBvdCk+oztssKcmcas3evyoaxOKAH5+b5aqqVpV0sWKZLXZj4m3t2gyriKyjgvZqas75
# DATA mlFJdx5X4AgH4MvyiRsEJmpBZDXuULEolwsSTiHiHhu62Z9s0+9ZRN0tggUTLVFdjOmQmclkes0ZoFWF2sT7JiXnsDcvkkcis5u2
# DATA DkleVFdEls5diSlXEUAkAqfYFEKFrMziwoHCkNDFWodX6ciVeC0qxGqxYZHVKb3EkhxyWteeF9SoHr5IfUg9khs1kNOl/LE9zPRd
# DATA kAW6ABBmgFfJ9SXHHE2cu0BnCOomaMkUY0PVUnXXEhivJKVQKc6frzi2yGRNU0TbkmlnXBUqYuxxpbthjKtNTvfx0adI7LlCZpkm
# DATA hFlrATmzgawaSlOXOLZhph0gVDuf5KY2cEMYBzkZsA5O/5NAy3FaNbW9oBpnnqvQYdKRc0MP2edacX3VUUJry9gikEpVAkVQR9Qi
# DATA m2QZwoTq2iveNp1dfWUT1T6RoIiCP+0Nifa5sKVNPeOezZPgwmbTufXdqfLsBc+wOkxhiEOuD6jKpOt0MbAmmaCatYaPgK5ZwbiX
# DATA hfGL1rDu+y/NNrnUUgel7lBu6QiG4YwfxFkfcGWxGoo0cZsPkdoKdefEGJFqxSyUs1Z9kMuqzbliibgqPJnRLbRhoskohAHWUhsS
# DATA b6aocqZdm0prACIxWZrX2oAWv2vdCGTx8UlMyNhhDpMEfpPAhdpNMMLBoyCFciRirlQpKjAAmHIeJi+LbBK8dfeaspWS5d039OgC
# DATA Qd0TLthRNAoZakigZUOd83Kb/DX2orOECw2eyn4YzY0FH5vIaOUc77biLZCWS4/VR4WASM0P0dZMYvOzYOtNWOqbBM0TAihZlZtd
# DATA CYMpXV+JkTQRY2HSlqux00FhMfT4Qvmb+LnK2Puu0vhDirV2UufiNipfNUZP4e7CECMLFMaOUsaIhDF4VcNFu7WddCJbTsOrfj/l
# DATA DY5cLmq5WDpH//GUOlNkczJZV/PKrzc4o4N/lEZenv9mUTFNy8DMPkS4M5buoO1IZZrp3WnSToNicc8WsrZJ8PBmRbZ8l2aVJrao
# DATA hc3i1vZFWqilcjFCiP06tovz3tX76ie228Ybkdd4Y0GLFBNQ5LUjSgPJWyI+jMXB2hq+KkJaRadYkGb8SrkllSkp+ciMpBT04dA4
# DATA 5so+I4s6/EiOoagNkSuK4srg+tUvCp0sNGWqOkadoz/8/I2g/AfHhNm8ynLBFhN47fZqky64aIEt3sISOuf9+rFT5k7dAwREk7pE
# DATA k3BCePnToNFVYHCjvRI/BbppoYMn0ORSzRVLXNm1qY6lzbq8zjZqx7tP7yUh5+QbJJDhX67pCBD4w0UMALIfaJVCKhx1hXhJm46t
# DATA 4auuSRFBlhYrUaX0QkppQ9TGKtIOLTwFcBaSxqXKbOBv07F1WRoMA3ikDCzLpoQXc+yf0MM8MZ5TNUUbLhjZPAIN/zXKho0XlxfC
# DATA lL1qgEUFgC3p7aeEF2dPF6lJRa+Zu2+8GomeZ/Lk2RAXtAxSk44JxjMLjexCp6YyXbCCOGi4NCviUORwqBxUaTVDAde111tJpjcK
# DATA xZ3o5CIQ+xcT4wIzY7GZ0y4zqlqmh+oiS/rLLB0mcOeLa+nHh19S0+tuMKdiTVGxl9zdd4FG0rSNpi2m8gV8mWq6CwMIQ3e9A5kf
# DATA RuR5goyYJXDh0c0bxsLkxJenfLRGwLc7IcCeq33Oj7nlmlAavR35OR9eqXYwVP8NTzwtCOmUpa4B8ZOKmCmWR7U3neH+vCnTaJJR
# DATA HDJzgJ5E/lB20CQHCEp9pukBRPQ+2Tvci/eP4ucH8We7h4e7z48/j58cHMb4IX5xePDx4e6zZnx8wJ/3fnC89/w4foFGWfvHx3uP
# DATA 448+j3ZfvEAn2N2Pnu7FT3c/o75QP3i09+I4/uyTvefxAQ3/2f7RXnx0vEsv7D+PPztEa63nH/OAjw5efH64//Enx9EnB08f7x1y
# DATA +60HmJ1fjF/sHh7v7x3ROj7df7znrwldY46w7CVUfT3+5ODlsV18dPAEg3wef3//+eNmvLfPA+394MXh3tERFoCx959hxXv4cf/5
# DATA o6cvH2MtzfgjjPD84BhNbbEzPHZ80CTQmGfN6LQYjP9s7/DRJ/i4+9H+033Ai3qGPdk/fo4pGHa7svJHL5/uHkYvXh6+ODjaI2ZK
# DATA IMQgAPjh/tH3Y+xAAfvHL3ftQIAuxni2+/zRHs3l7TnCMdF2488PXhK3wL6fPg6AQoDaix/vPdl7dLz/6V6TnsQ0Ry+f7Sm8j44x
# DATA aLT79Gn8fO8R1rt7+Hl8tHf46f4jhsPh3ovd/UOC0qODw0Ma5eA5oRDqdXHqgXWoPTXx7kQunhP27H1KuPHy+VOCwuHeH7/EPglD
# DATA 4hBDaOzdjw/3GMgePkSf7WNRdHIWKWJBiia/gh8cUnwO9DqInx083n9CR6JIg7Ztn+59fhT5EAGMHbrufnRAQPkIC9nn9WAFBCE6
# DATA s8e7z3Y/3jvysILmjLTpcTM+erH3aJ/+wO/ARRz+UwETeiD/8Us6Vnyhg8S7OF8agRBTzjB6iUtAyPfcIA3mpu/8xdbd3GWEjJ8e
# DATA HBH2RY93j3djXjH+/WiPnj7cew5A8f3affTo5SHuGj1Bb2A1Ry9x+/afy2nQfvl67x8+jswFY5x9srv/9OVhEelo5gOAkIZk5PNO
# DATA Qp44ajQjOvx4/wmmevSJHlscXOPP409wFB/t4bHdx5/u81XUebDIfYUJdscjKBwJ85BuuW+af1jsOyqlKDmulQakzmZC0WOjAIVd
# DATA yoYt3CJx2mqE6GUq/YwmVNBCkpekqrLGxivllQQ5CTCPSDjM3ogWNGd1j5UbkY51pOSNSR6iOqWjieT8UnLTF9wNAl7LMZXDRRXC
# DATA WSZFo0X4IJEb9sqRt/YKu1yg9ppg5CAnzCWjhIBwae15oRCZDYmgqg5g82FhW6AfH2dlB8VPpC3VLkNAIv+OTdbB58TFnkMc1fFz
# DATA 637U1kTaOfLK78EglbS545S613SR55y0iqIOFKo0NG18giThprrV8pkUk6IIzwt2x9hIYXWpDmdR2JJWhJzM9CWXxhhe22Wv+7R1
# DATA TuYuF+FYQwmbFHGfqC3ZyaUmK87K9SZ0dJ9VojwZ0MZovfbtS9tYdKYpOBxx5mVfSNMZ8leaGuyw6LIwpcZwr/hjWG+ZR+Ih8gs2
# DATA BrFQbYrosY6z1HetK0eixFLLw6sJ2zbESGUKHqE4zcgmcVAULyAEmHyXAMnvmnJ53t7hqKNMMh22h4YsA3K8JbZ2lPpWWt8rNJr/
# DATA LhX3+14cf5dfn5gszO+RijfMzfC8Dv+At22X6eBYh7M46MocDWfVzuf7SLpJfn9BvGlUkpLC7+JtplE9TBVulDWUVnnfbnu209YF
# DATA OaJMkpZRO3F9cHKirhtBi+i/EbYe+v2JZRxjJHfkZhAV5SXAcpG4FDtx6SjL7qf8aA977ptOqq6JCvQx14a3h4GWd44dBfXfHBRF
# DATA mQNGU1RMFn/3YjZD5/AHD968edM6H89bCCh9YCKBHnyPU/hyVgSCCjRU60WoIztJpC05F+wnk/AUBWf60uAkuaKgJuzNxmd49Rj7
# DATA iWu0KCuVbse3mCkj29Px2gFKSnmH7eaHM8MdhYfY0jHS1VuiM03F+2or+NTHPIyR9YyrQ7Ccesy4vk5iqjYVihHfY1p5sclM8uQQ
# DATA pJHbNYiPEUT8dRZZL1hqA8SlBY8UlL/OPWu4lvfUAnPc6cmqcsx5WcAwNwHNl2Ya9eTydU0DpoeMAzb9YNUoltbBWiwy93kB6ARG
# DATA hhQysUaTa4osUUu265Rg+vtl0wZH1ZHuh6sp7dfYA0nVoKQamqGGThZacuEUXmt3ryPIExvbEOInIX3QXlIkGfpCNU57j7gDNCAR
# DATA 3XkbvvH7//4H+Q86yP6jvdZl+luco43/1rtd/hf/Ff/tdFc75m/9fmOlu/GNuP11AGBOwhWm/Hd6/t+Kd2dB83SbihVF8PONE/IF
# DATA aYa2pDpLEVExh44msxloL0Vzo8+k5oGlxKc52o1t4DzKG5Yux6nWuGJasrzaai+TG/Ohy3UxUrI0zeWSEyLCaMsO7WzZYsfFD6bC
# DATA rl7ZylnEquZXGqoG087ySqttrX2apUbjy/uYm0RTCIMzbgbkxkC8GzTzR3vPSVD5CAIbxWBPRv3D40dG/GaQmDL3/WtXks8sWpxo
# DATA WLOLafns+MmLpw/VCcJRkeD8ANyDsemBeT5VU/IxBaEsSxCKnYXUNu4kYVpTcS8fgrQ5NPCel2b/stDt2BDrc0gO814LQHwwNWfy
# DATA oIdaSBi8eftTOEgK6L3rsTEXFq145AfHT48e0HEtEzjUF0P5PdwVk427VIJf0EaTbm6dyX93md+tb7barXbDgNogGKwLHLei+MWH
# DATA CsObK78QoJzgQEaqy7+T+099KSmAqtX/Uf67of8r7bWNjZD+d9orK2u/p/9fx38PPogP51wS0BQ3h1YpIRRMmqDvcS3ZA2lAaet/
# DATA IInrgqo3jNn51Kf0Lk4wAGn94EFUI7uM5GXVHnJAMsJ983jHyMn1GpGK7UFea5if+9PrK0ifxUfka/fYW1iShvll8mgk9VnkU3zj
# DATA v/gAqvIDiLFMj86g1VPhvAd/eMWPPujzm27EtId36/VGvPO9+G0U4z8K7pW/6D95Sjuk49Hn7Lmry8QftmRUdTt/2JLRP2xBvRnO
# DATA 6rVWrXHSPo0//DBuN+Lv7aBv1ofe0PQf2lCgf910m81g9XvuQV9avjqvNVqykhfnjXo4si5eTYdHMwpb2+YQYegErWz8ukUW5o92
# DATA j/bOXh4+peIYX2zHK81bxjiGpgFjwDNq2pdvIw/7DNcVigbYY+GnVfkpGOumidODWgN3v+wWs9YXLafRyjPS+l4kpIC1oEDVa/Ju
# DATA rUHgrIm5rxbfNNwsN/E2k3/uxP7Qfq0GzTGbIR3y1PVMG/LkDfTsGYQMB0RSq9/wa3vT6WRarz1WYqlZeSNTIpeqMVBbRr4617G/
# DATA j5oZPbpp1AnnuEDyo4us/4oH1XjlXKaI395EDx6IcGJYljjA0Ubsj5+6ynxQ7rnARCKxpJwKwjHOUinH1jbBYMbFKmILXkIcEu4z
# DATA F9xjAybUeaplPKRGOFzaWe42M0RXX/4hjUXZMSn1r421pRZqbKnIIpFWEgYNvVxb29hCKS29bW6aZ+ZNulQC9NpKe2W9vdXprLRX
# DATA gT5nsHicJSPS689sTOUZl5KvbXvnpGthoMLuvR3XOlvtVbR32VxJBquDlc76yupKu7u6ubbR3lhda69srg82Njqdzf7mer+32VtN
# DATA NztZu7+ytZZspUnW3ujVHE6ZzFkzOpD7JEDrWrefbqwM0kG2kWZrbbyerKVb2Tp6PXRWNlf6myvrm4N+st5LNrY2upv9dg8rWltt
# DATA Z1sbq/10Ld2ohdek1h8ka2sb/fVeb2uQddNBf2trJU1W043NTqcz6Gwkna10vZMOVmkzK4PN1dW1jRXsZnOwkqwkyZo33qn8edOM
# DATA bgy5y6Vr+w6lJiCwB0Tvj47gA8yZPAB76/x9M66fobsKE0VU/M6obEa8s7MT13qElrMa6Njr1mwiVAXEcxsPmykIf/wJhIa3+my9
# DATA /wQ/4ipfJCtr6yBeUu+1LquSuRuNVjpEY2Hc+IvsC7pApjyz6buXpU8zSIG5WSvCaWnCk9OmcaADo24aiiKwg8iD8R/8gd2MrI02
# DATA JNV0a/TjN3dh07xuDXP+V1fDP+gAXNICgQlUEwDLlt8+mpO9CG/JH2YTAYLSok4KgKZVN06x1AsGia6j4egWWXTqAlIqXkphwfxM
# DATA i0py22kqYXKCRwCNk1arRdM0Y/ksC7EELxvl2b0WJ3PJa0pN5bWH0Y13OjBFjQ3UHOwDkH+TQC7T1OKf/CT+Jn/dYg9H/hlE/XoN
# DATA OQ5JZ7uGrelU/IhMLtDoXVP5nJ1YIU/qQl3HIUWovg41oEaEer1r4OnAuFPAR3SEsvjYDNgjHNtnR3uPDveOLZ7y4pYxDG1g+XWn
# DATA ZnE1mAcpJ2TYL0z1OJPvh6/rtSTLlzHj8nn/ssan05RdtaDZJIx9YKydlYYZll8ET5yhRMXFcXJeLzzdWWkiLr4RnpHCh8K/kln9
# DATA RAfRrRQGoJebZh4uVlRvnDbcFa/NZ4NNguZNlOTX476tmR7n4+QKxs5Z3ZBKc/gCC77ZdFrQ3Mij02t9GwHX0+vD5M3LMbm96ktH
# DATA e08RiiBPnrFT5wnKUvuWyjPh/S0d7DOOapHn5ZcdIxAsBQchRRJ3mIkfQYaQ91uXyVV9xrSt5SY1wPOu3RX1MgfunpzUkhQhxDgq
# DATA xoAz+UQ3rGaV0jOcDsXQ5fapip9OT33CQNeDl9jCNavTbJAWmaoUvu2cNhqePOLkh3oNKx2MtIkx+bBhi5BdOtHDwYMMBo7f0n9s
# DATA ZgdPqw1TWjcOcjo7m8/lE/1IK6G/4a74UTI+MyWV6avX5Hq2D+NP++Op40EMKpqgalDzwhmRGfoCidiZ/zbtbnh+hmvJ5eIgOM4p
# DATA R7kMWf1FduyjgMcR/K+H4x554nCVfPwoo8AJvC/kp+EeIcNslOanHiXOKK8ZRJfhGtB8eVsPZCe2owjTEfwBE/XRCUxUPtbi77gX
# DATA HhaGNPzbYYh9FJKxN9G294isg37XFQm4HgaY+E0eGpvgT4UVM57UFiEhB8ZR7UR56qGNHH6o6OfW77JjbiEJNSUJfWrUOL6dJsgz
# DATA lUTh2x2OVnB3fOfbK4hboeiVj8hNmRKdO0M0AYfvMUIKFWnKO40i8M1cO1Yu/LDlMOT0Q7sYsDbBFvrLbpkJT59lopa3tQYILrUN
# DATA k5++iavCJDo9S2a0JuEe/Om0ZYoU1PuNRnh8OnWLwvl1JDcxf5nQl4k/M58tRrrrXK2QoRAg/SLA0hKkUAt8Jy7MX9654hZRBkJO
# DATA +YvuAf4pjpiz0zSjcUmuMVf2hOoV4rNu/7RxWnwRG7uV//xHRbZvvzVTuHOqLdW+0/8O/rfR+hECH+q1Zq1xI6i49O23jCQ3S/+x
# DATA tHtVoYjoGLLx0fV+6lGhApkh4IOs0FIbBQtBxWUsUMVa8RV7o0OBFqO35NUPW0r/MBtJYe4X+0MLWt85hMAFmKFzczWf8cSQ09yX
# DATA Xyu2qY/pVotTVm3DbkUfAsM+pyV79JspnPfzndhMTt65eKgzuyS8WLV4nt+bCy7+YK7yGzfR4k8eKPQikXRRxVsDbtrwLjiHaE3e
# DATA NOh/TuQrktNF+Pa+K6xMMPJEpTl6bpieOgm/jPk81GmjMIzD5aqhlCuSQL5nOGNp4JN+hY0pxO8KwYmEIlkSP0Lci2xpZPIpakC6
# DATA 8mCSYCM3Rc3MUXC6oUpJmtbIKZve9jZ/E5LeSmbQCMQIFvFFV6gSIMwI3vstmb5RRQ/0NEmrY5VKBq66P4psHLdG9Meeh89yqq+d
# DATA Wj5H6RPhZI7p+asUoGDntBgCwOnDxZfYDmaVO8rLrX5BHygAyo0gPKV+Igou63+nbLBwmqaHrXZ1+B9647Tq5lZ8xxdPoHc3RVQe
# DATA SU4VC/Iip8TfsF7xVzqsMpa4VrxsNwWMvalWwAv6GLlo674CbnRaZP29PlmR+4PVZlAbEERSK0utl75p7k4ZzT7NHB06pFrK6N6M
# DATA ORLujEp+SCWrM3I44rOy0DMxaJ+5GZdqZWbqTJNk5Knkn0NqRUjlqexAVdeGnmqFC2k4UTUqI7/IKDx6K9znw9Lg33zwJyfJ8o93
# DATA l/9De3nr7PQ7337QomBVVvCEy/IwHlAWYRIlL1KE1cyzrxZ5k5txgOlO3653b8yEPI05hcbiSaRji7Pg9p0BFdjJy66CiVrbnItC
# DATA nRIO9A/M+4Tr7vtW/qejWtWIxp4zgN3lCxx2fgSEFhMUaDy+pbI9TyBteN8XFRhP5xpgKB7yw5L5AiNxTfP6gx9Ofzh+gAJmtR+W
# DATA QGtIphp8zWhYygn/0cQU9H/eYDrUlAY7FVYnJbDuaf/UpwuWT9rlyWnFudu1OXWgeOiLOAFV4hk7Vg1GcvBmXK8yyzcFBbDtql9P
# DATA 6MfTymOwy5S5CPMrFsw/tgq2e7kn8lPJ8v4+mw39Nz7ez8eyLL9jhEVRh/rxdyrHZAs94gEBD1KGghsTrIpQ/6F1k4QP1i04YNih
# DATA HddYlFbxtMQGymIkC3T2UFpXc+BUxX29qZB4hJxbm11Bh/QGNczOcI98hjaksxYVxgft/5RoBydXe9S5TEpy2bA3rGN2BKHw8lVP
# DATA Zb1ulmVxX68sdS+rKXshszPbDXhd5WzqiChCqbDYu+YTR2AFZ7V1WHfE7YIAnzyrFylcm6xkTK884BSWZI2td4HvhRVL2DjT1Iae
# DATA bHKiMHFyIEqraNYlOTTGSN02GKC0dblbBVZiW9mJnVgEkRa7VesZ+zdJ1mRQwMzX4q/0B8+z4jlHYRGwp88opa5WwSp+s3VJEa4I
# DATA ANpe+Ky6Za1H1dn1mx7KCo5em7Rha1NVkzGVaPHCHKgaDZWlaZGxyzoNvhjOHlEo107cgeGr0dKi/xpdQDIUReyKP71Oh/u7j//J
# DATA KCCZfMdniMcmtLm6/nrjf7ora521QvzPSqe9+vv4n68l/vObD+b59AHKMTyAyyu+QnvryXg1WlpaeiYd6WIpR+vwRDLxc0+hYYHQ
# DATA JIqwUkP35vEEkYVT1oVaGC4yZUSn50z0zGcKZjd/D8aXRCvMxx/l1EVb/p7kUtKE5hoNe6YoKaoI28endsz8Ojd/UuUF8zcZF6MI
# DATA P7JPFNIE6OGMiC2oYJ1Gqp+dEQ08OyM5kVtrg3xhtSSZNew01PPjUius+HGITomJ7d4uER2bNiVwNc/OiDhFaPSVUR3dq6ssNR5s
# DATA aLUUS/WmsW20NtQbUZJonsEq9WdPC6Sl03sgh+L4Bduu05cYsdHYPqWhjLM7Nt9za1HP70pnZ19imR2si8k8P7V4SYj1mZXXdKJ7
# DATA I3nI25q0SCc9bag+3dPFI1NFqvLIb8G7tuNbhmcrSzBHiz7l9UagO8u25CDM2RBO5HWxSJYOxDqRCF1bKWJw6Q99umF9RqYH2tCo
# DATA 5xq4JF+TYxBhCS2eHUty29MHTmq4g4yCNTJE6T4rfvS3DfC5X7iAiC6CD/DkNNCWX5NpK/OekgXK17S+k1NvWRWnww/q8TCrlG9k
# DATA GPL0A3MkTGSc1rZLQqs8fVKTaCR/l8VfvC0GO2DZHOuvqxGcva1IzcHJwvgczvgtOAgEFtzBnqp8ac6hBFvkUhCYIoqYsCDRRyKr
# DATA UfZilEy9Mg6o6QlzdcmUa6JCAmiKFaQEyNtRnWFZs2fIP21XaiByzWtFLAm+LgJvwOWlJ/Or+0Au2JiHxjzAIgz+t9jdV92ZQ2r/
# DATA 0jmcrl7xXYhdQ4YyjlQW7CF5SjHq0zMYP3TscCMGj/3HTk/MYBUIv+DB4kYDq5+SLsjdYE0QWs2+hmylVbZTx2DMg2mw2hUf9/Iy
# DATA 5FH5A5F9GRQijVRtGFLMEXwwdpeI+qm/DGLNrdEEeXr1ytkAV0pNwEwfYDAwT1mwvYZpXay2Gk/MeonECpJTi+7mznNkeui2BloM
# DATA n5/UjHh9za0TfkZQPN6+/ijn9YiRXdGAv3nKT9aYDb698REiXIKkw/DD8iK22pJNtpRrtPRRoXrh69tFoxJbGZ22RgSHDJr3m6FF
# DATA mYKQq87QXJIOsNYoe1HiD+45lvoPxXnIg5mA5Wb1uCeXVPRYxpWETXlNU3PnXOy8CPln9L0yldNTH87IaKwHUonY9BaJJfKryiUB
# DATA eWIgFm6goujxVIGtn59AazM8n1TpM8OV6ySVNW1XUwlk3ulstnVcpKSnnCi0I3W8Lie4IyT61mlN+jw/iQoClJNffOi7dgiP+gQ3
# DATA VVaw6I7iEvHiwrvKSMU1Q0kued8LyeQPaygKCfiaJEgdmLGaPsv8kjYzGtX7iglUacC/WUglGLMFS7ToBU99kqEM5oX/DT0ypxtJ
# DATA 7Ok5N/eBBZSeutYT7zN+6aoqz1t/LKLZV1gEhySMzfx3Td+D6eaVixmnw89HEBBRAV7QL6GysJ8Sxqq55NHu84PnqJjz9OzpLsq1
# DATA HJ8hCfPscG/38ec1Qyg14flsPqaiWfBoTmZNl/7m002PRLIeRsIIdA99qXU+mvTq9kW6Q8sfwKwUsEHpBdWiGg6sfyELoZXlfeSk
# DATA uzcJ1ae15R+mbzvdG/zznZqE3bbERqyzI9LgLL++pFTuekMacM7sDyBc8uUtXKBxB9FUuFC2B3YXP6Awz/4rpPwhN4zKl6bLYsWo
# DATA 4Se7vOLbqtK1Ll/RkmAEznbakw3KZJAf8h2iHcSQoN6cTV7xx0aAWDqQeCuKcpBbpHmOKBl7jermG+MdWSZDFimmLfqfLvRNWP5P
# DATA tjc99zXvA+vyXi+iiQp0iidcAMSHqs9LoYrv6vrEDq4BYabONHde4c4xrlAy10SBsvfaE6RZp2f8poOQ83BaswbaGbTbkTVZviRf
# DATA s/xZTOSrWUnEvS5ZBRBcOSWJXqOsmAWve5JL6ebtP/8Uhbgenz06ePbi4DmKOulsnnVjh20KdV4vKCh3coaEVTu163IPV6J7+DMj
# DATA /W1Levn8aPfJ3tnjvRdPDz5/tmBJ3pgFEFOt0jQR9xn7tasogb8knCyviThAhX5RDwlBTSWHH7amJhmYaMDmzTH+d/3mPxAl+GGL
# DATA mE9AD6oUF0MiNOwrrj1CKM01iSCtHrf5W+b+ncuvr8a1qgFsk8kSnZEKGvItjYfAZV+adTAqCbV0LyKPWfAodPS4h7j6OQoMxt+L
# DATA N+MPkOu00jX/+BB2g996yk/3Pt599Dnw7vmT/Y/Pjg8OQPoPP96rmYtibir5mp1QL7fA/oakYVqw8Gz3vQo559TzYyrhcYy9p5Yx
# DATA AIep07NDiLqhnvIa0BsWL2YVtQ/kNAssQkYIwF5gwosQ+3Dv4/2j48PPvTN1a22RKgRRRW1qLMDUZa6GPJ9IfjPFrRjBxzcjuaFC
# DATA /ZWMlqwpqJWIXXNii/EoxjPnXBddoLCpQNTkIT0KlmdPVHyuVPVl4RwuJrZFfj+kKDgByZZwt1q2+C0USJZWc7YnFTwJAgrrqJlN
# DATA JuhYKYQ7lVpOVCkGdVylpAn6IcpYxjqEFAPqpc3ielMjq6WBF9kApPqp1+IJ7hBSVK1tI3Lx2J7o6ps2hWo2WHTVZRKR/oCDWI0a
# DATA ht/Gk2UuCHNFLXMz+x3WucyAmJto3OVlifalvwUteRG22lVR8HXWOM/go8+kqIiW1+2rYO9jKoNzluT94XCHtQN5VSxQZ0Y/e8un
# DATA p1ktuAreR7oPpoxbXS2mHt1+4JlPq2IinfWowBwD1LopLcoEDQRTMVkNDWSWwDLHhFH+C1b8ao1Ghcjohg8ufkhXFxPhkiXoXqS0
# DATA fG3KdOTo4OXho71FpNPRFHve39lhVy3kKpWckvRshjTLOn6ekDyzQ87V5U0d4YoapE851OlkNkExBKmkw38xhSEvXkpaz7RWq538
# DATA yQ8RooQg3ubpd/Cx6U0sptgP2GAkr2Oc2oeFzyfusxBovo48+2069gLzx731b1qbN/4xWWqbaqb1LLbBkgDIE9/ylRcX5Zm77b26
# DATA 1eIdVd2Ce5ikfyMr9KnKUwoA1ToWGTxl7yV0JqRfYLYsKSnuvlJmeZkgNApCnDeNeW1HbuZkasuNiK1DVZe84uIUrB4ly8c9xEXv
# DATA Z3OD7UqNEC5c6Bb57Dbtzj4UnMSCwZy0qFO7q3bL9CTGqR+xpf/2iTW5VFG67Q2zb/qgwGUqsDDopwJV6naFuBKtB5biyDfWcNV4
# DATA f3FUTlm1Ko9YT1UPUqW35tkEPHy2b+sfD/jNkKpPq9SXun5v1FqP3E99fea+st9Hu4++//LF2Yvd409qjcLyKrTvBfq2Pt+/wLN1
# DATA flRFQ6tm233Wa6LNLosoUKlcBy+XVqGscSgpiydva5yptu0frAne2zau4BY7jeVbOfKiCbVGE5hRHFOkb+M/iDHxxsbNgpuoZned
# DATA SWJ6zM4hwEMGG1LlUKODvfUEzG3GQUd/SDATk++27PCmoeT+tagNp6b8RUgb5Rpn3PQOa/vx8Kru1teUoRYIAEUMWwgxhGvLDCcG
# DATA vKf3EQ5UKqDqkx/vPT57/PIQ5ZLPdlGOEuWxCyJChR3FtxKFDzNMjHriqJRY+OOPQFH2TGmDMrCEWFF5TpA4HqlRyVB47orLdqts
# DATA xVp61frN3kKayjATokIRS/Xau//vy79497Mv/+zLv3r3i/jdP7379bt/fffLd7+UP3/15V/iw99++dMv/wzP/Cf54V/f/QIff/Hu
# DATA V/j3z+nfL/9KArAIvYxFKvBSmXqN6mFHDOR4fnXmlLWiQTNw9pTiKsiuk8c2yoO0Q6HTLDfnDnND8Tc0FgX0kQOYSzowERBjl2t5
# DATA 6sYihP7qGnBJsA6Hkn1VKsfCUfzdk5T29oMPRM/1jGvbVdaxm4L2zLDk03BC2umtNgmZOsvGJZ1c6g4bdSZUIzwNBz2QSI6jGHxR
# DATA uz3zNMceiuXNbYQyXCr5XKXwZclfvOPieiqseUWV2xj37OsskGbj+xmk77LANrxQj2zMVgE7kzHmjknVRU2ZrHg7XFDQnSbRr2T9
# DATA XGzBVcPRgrsSuBX8CyOYsBNXmXWiMka4o24ERx0bpKpAnNv2affHjpX956iO//Tp3mNdHLvVZ9QB6zZjb9Ns2a7m7luBXWFwEt5l
# DATA +O2vjiXv4f8pR4RhVG89qjIQZHlLZB0bpZWm66/iBKKxmP243X4r3vuCsisRrkzVjZDsP3qg1RCdMCJxNdwcZziSpi7Cc7860KoA
# DATA QBPodq3/SU6nBAF6zMlmiMMwIAu/vYcx3zn4PNF3GIQ/MBb60Q+Kgyae4FRIoy41kBG8UeTnABq3m6HF3/h4n1p/HBx+jstxhiYV
# DATA boVV83FvcQuyOx0abvPHZKeRS2hnNEYXjbAA7+p7DlbP1k1pd/cL4GjcLzijCGBhc71rEwdApr7ffEodDAQq9jamk974WGlAQF1I
# DATA 4WHXj0wB6bNbGM9Jam35itZOkG2GnDPKAHN/nrWWT9+2m52VjZtaU+PdptZoYwQkb4L7MA00A/kjHCEwhvrAuJPkePuduMIMLD+z
# DATA a6c6QEGjHn5rtuIgpolkFR+m3xXxRdZXZbS6w2snUh01ZbGgkT475jaJE3WnEF8q8zV9LiSPa8kHL+xTCN2iB09CU/GpuH2mShKI
# DATA VwtmLhvMBKmrqWxXHIJyta9fUF8HHmfBDChNY3RRCvKgCQOjc1Nw3QHZhN6y5HJXxMipSg7icyiOHQ7MZ+obhmQQvdFsGylHCNTE
# DATA PsDhAWwYCKMiFpsK5P07ogUaFWq6rsQTm9TTaZR1754setOcXviifLr9TSoO6KwCpFWpQYCCvKmez0Q/K3JR8R09jG0DUTJ2yInw
# DATA s/yXGg1MNo0UuYiqfRpFFCrrYLp4/5IIbxRLaeS8xzrdibGrUepgQrbIs9lEot0Jd+sFm3+jeZvRxXjbHmeDhPuuQWcfURsBW8yQ
# DATA vpma0qiUSujSHsQgwu1QWiWHitnYOJsjxWp0ZjZoxstllycsf16pOXIh3HwH428TEotwiU08BRy062h4Dujp9Zml+B5WGKjcw++8
# DATA /VtSuTXcMC5r0/aRMcB0Zp6ryM/wqbDhLO6Vb+5UOQgKYKk+M9a/+dCcw9AY5TzjvZYBUq3dmT1UUMY5G63GowKaJrjslJuyka/A
# DATA kOmiC0fV4Eb6sNqm2EGPg/pgKIiNIQj0x9DyZhbr3XCI3/pM8ScDi8C54bMGi4vbJYtfbLQx9ZFWmimrF26NhvOxYJ8TCIJ7civL
# DATA bYog4GPZm7MqoUm5bqN0KuaFO0UljegO7S5Ms4tGjNLA8ysrWUFFy+2H3nw4SuXT1VyiUrnis32AI3UJM3SmYHblIvedPbViXD+D
# DATA cCf4/t7r+kBnDe25LlI2jP11q6h8rex6lXHKiKKVIur26ROjRZxWahAnt2kPp1E5ekqTV3c8OUhy8KuyTDTOZ+Fi9savZSXkXAXl
# DATA 0ufNLLc+7oPkpLZP9cHFRufe1i+rE1gqrfjcwPDwjDsvooWUsehXRIKBTpypczi2C69rdM9z8taA0+nHxxl1NdYQHw1W9+nFAj+5
# DATA 5yMXP7LMV7EYQp/fdDF3ee3vvxox+NgFfXPHX999D+PxwaPv4yQ+PXiKrqL3ORAjjDsdmxK/jwwqV8/r6Ri6e1Y9fMRKa2HumuGY
# DATA TT87KeCuRuGo5AIqephRovAY34/zW3uOjOXnK1jRptyjAnVRKjjMHf6OIWecz64rUA9r1r0xl3JBxuaduttXo8qpUc3O7MBNDy7V
# DATA x26X8E1ZQ/VZFwQX49ewb1eGiy7gvOyEg0S0fccmFq8/fE7W1IxL3Dd4THPjDY8OePrtLkEOu3ld5MCB9FVkjJVSwfuLZeLH5voD
# DATA 27fVW4tvFV+qjt2+fIvcFExSfYy+EId646SkNKkkS9YIRLrqS32HJCZjekOWXg6lUtKaKgL8jZR6e6C/fWqB+PqbEK8CtoY0rKQl
# DATA ByEE4a3b/i0IvubyeHaM+8idZZnTSJHvKem9t8z59cmbVRlmpQedb96Jp0WnUrUXxBIik5MU3ctr5D+s3hIdCT5IAO+M+cfZGYsZ
# DATA Z2fEx8/ONI2bqzZMOalFKji0dqfnc3LlvOBfEGhiWdjO2RloCeooeG+S0/Ms0VfqACQtjwrtQrDZecHkWrufpJ5FbcG7fg4JGiUS
# DATA kHdO7pMecnr7sBKpsOziqxKuqbdT44JPZ1Ss0Jh3p1w4Wgfif2goE+QYUHgmKKgdagIhdPgCjpajJPglOUV53zriosW80JYqcP7k
# DATA e4zjB4j8v+9+9u6/vfv1l/8rwj/+keJCfkYRI+/+GfEhfyuBH1o2s5weo8yw7gRKdHc/0j++n13zXyXL+tE1Nny59wUloL77/xFv
# DATA 8muEp/zNu7/TNfwck/8K//4iRnTKz979I6/k5zHFo8Tv/gHf/JwCVL78zxyi8utW/O6/Ilzl1/rtX2PteOxf8RWPhI+IX6F9/T1H
# DATA ufyKdvYwfvdLhLZg4nf//OVfv/uHL3+Ksf6FI2TMlF/+lU5IoTP/C4/1S/z10y//9y//4ss///JvUAjof8SeYRfZ6IpZPoyZwHWW
# DATA EL/m/o/rqyvF/l+dje7K7+v/fB3/UYGyJbZkazje0na81GuvZVl/dXUdjXi22t1sY62/ttJZba/3Vtc6/W6vv76ZrmabaNyZ9XrZ
# DATA 6nraXtlY6WdrW2uryeZG0l+i+MclNhovmUY9S9pPccl17lniaor4YnV1c2PTxEwuuXV0N7Y6G4MU2JD00qTdTwfrq2kva29tJOto
# DATA ooO3tvpra6tba+mgvdHd6K1mG+2ss571ktX1QZKuLZnuNzyubXVatYSNrdWKBaxnWSdZTZKs30s3exu9zSTd3MjS3vrKyla/s77W
# DATA 66RpN+l01tGZh0pZJelKdzXpDvptAtFmGi7A77VXtQb0J1qrWES20dvodhO0MepsbvS2ssFasr7e30pWstVuHxtOUUFrtTfoDdKk
# DATA v7m12U6Trf7m6tZW0u2tdjtbvcIiKgp+VS2ms7HR7VSBJN1ca3ey9ZXeAIeyutHtrafr2frqWne1O6AmS2k7GbTRhyhb3eoAECsD
# DATA wCpLO53V1Y1s0O+HqxHyc9bjFpuLVtJZq8SOrVVgBho9dbN0fQUtk3ob7S46OQFr0XIp6fRXNlcHG2i+1FtfT9LVtQyQ6a6sd9Mt
# DATA 9H7a6qer4Uq4z92ZMuEFK+lurVWBpL3WWcXu0bxqM9na7Cer/U6ynnXXO+sbOJK1Qba11V0HfFZ6K1hqv5v12ml/PcPNwnEBryoW
# DATA ki9YwdZ6JYqkffSv6qGB1QDNo/qrm8lav725DlzY2Oyhm+56r9PJeoP+2vpK2m4nm+1NoGq/vbHR621sbOFyhyuAqIwlcLpo9Spw
# DATA 49a6FctIVtv9jbWk28U60Gart5Gt9NKVzXQD/eoGq0kPv61utbdWOv2NzgYAs7aSpmm23tnINgDajdIypj/uwYe5ACu6ne5KxRpW
# DATA 0rXBaq/XS9bX1vvtNlpobQ3QTXhl0O+0B93uYHOtn20kaAS2tTUYDHpbydbK1sZmd3MVJ4buYyvhGrj7HvJSszfQoxdBo73ersLP
# DATA wUYPbbm2BlvdwUanvZVlmzh83IkE/Y6BCf3V7mYCogViu7W5uZllg9U1dBHb6HUH6eYAd7hiJehTseiW4KpvViFnhiNeG6xvoctZ
# DATA ugGgo+tYtjHobqyt9XF9Or2N9a1BJ0FDsl5njUhrNthst/ubWZcOM026C1ZxhqqOyWhyvmA1wLStSkztrPcGW4O1taydpFkPcN/Y
# DATA 3OyBbqar/TZ6pHW3ss7aGmhIL20DVbeyzfWNbns9Wev1Ov0k67TD5bDAf6ZBmTB4Lbq33bWqA0q30g4IQ7+D/8P97OJqdrO1Lmpb
# DATA r6NT3FrWQae97mCrs4bObv00XelsZlvddmdzFe3Wsq20sBajGi9AVxJq2hWL2AB+9EAj0H9u0EnX1vB/g8FaN1tpt3u4TG1q/dbu
# DATA g3q0N/sr/ZX11X5vtbfV3YDY1MFtLuCrlC89Y4a+CBidKjTBdehi8tWtfn9tNetvrYO2d9rE43E12t1uv7fWx1JX1tcGbaxtc7C6
# DATA mYGwr/Y3qBVdkZj6etcibtfF8VZS9RXishkmRtO81X6ystpf3+qmCWjlxnqaba3h4q6DwXfXu8nWKrjdOkhfRpRkM+t31hYv5Mw1
# DATA slwAGlCFKpzdaneSdpZsbnaSXreLpn4gtzgmdNzrbK31+h1ABDja2wSBAVlL+oP2Orr3JdRzcJPQ+JYlpRPSsRcR+7XVKgrX6W61
# DATA 1wCOrNcHAq+n4MMrHdBXcJv+Sqe3DrBtrbfXsTqwaohwgz6tOut2NlbauEi3HJWrYLgIi1fba1VyEsgHbgcQGMJi0k2ANRvE3DZS
# DATA ELatjTbIbDfdQFvDDVylTpJ2N9e2eps4zv4A8OolvVuWdHULNyShY62SIeP/reIyrW0kXVztzSSDzNTbRH/G9TUg8+ogXelhVStr
# DATA 7RTSa6/dRyPGrSxJ2lvA7/56uJzZaCE37m6uV9GVztYGkAIMF8y111lZA9r0+/3VLB2AL220+4NNiJBAkEE3XcmS3tZWiidXwZJ7
# DATA 6+jpWMCX+eDN2fk8Qfb9AlILdKiS08BwO6u4smt9XKKkM1jbhMyTJOudPoh+ezBYH/Q30y2saqXbgUSHLpP9tf7mWgf3aq1dFErE
# DATA SrSMs1gsFKxBBK86jC0cMQ4Dc/WTAZhOAho3WAHz30pAPFbXE0BlBbSu294EbQUGZ5DVNtLOACiSZptLtvUBL2ZJWjsRMvLH19J5
# DATA l7GwtdJaWd1aQunhb/z+v/fR/50A/jvo/70O6ayo/3d+r///ruv/fkS1IpJxbJIuphrwpuV/qXTQ8PJyzgIH3KSDAddIE3yC0Zn6
# DATA CN5W91fac5pPCIobT8yHc2QYmr+p0Q3q/ZqPw8lvXhz4AiHDI1sfOJmSncJ+zC6v/M9SMpjiEw530epkh8qSlQ1mtejJwQFigSk4
# DATA A6UHvhUf7j17vvvo5dHx2Sd7T1/sHR6dfdpBSYJoD83o6BlkSDx/fLboqd3njz45OOSO5myqpQyxaW+p/uFl40/kybOPXj5//HTv
# DATA 7OiTXVDZnZrfBaT27aVG9GT/6d4RhaPUihe8JnGeKqrSJ98sUTSaV30XSAl+8+Ka09joHavIcvfIkfmrwErsk57ubUz4vuYVTFQQ
# DATA c0srvPJmXiwCln610hiDpcJQQt8H2jFvyGPQ0tOypJTYDakCF3z2VCn6Xu1k9Ke1WMG2/Gz3B2eHu59Rafn1sIgG/0QHjt9WCj8V
# DATA MsuQdYa5TF1DqsyNSrdYRz2oiKGeIf7dtDjpSXOTJiO4LVOn3Uq8QfVdvbYtTfHlByii2jTL1feVeZ+hbLOWVNmOFhalq3GtKfM/
# DATA 9Q+3l73sB/p8grwH/6vGB40Pa8ZHemuOg/YvUOKlq7LFmShe/4w6JGSmnYcGapLbZ8atI+E8Mkk0HHuBngmcIjZDmzn0qEKwOLlW
# DATA yMOrpRepHtEwBzionqNUjql3pE5RI7qt+oDJ3XSrMaU7WzU7dHCOsgbqSTOU1LGp/wp1/SVY9yaTUd0Nim+9ndhS2UAVvnQKTuEI
# DATA Oz6Cyc/mFOWG9imkqS40soEqMJ3bDuOx7cynxzGA4wqeVjum0loqOjIO3Gz8sanPx5pPrlvVyYtlD+VZNBdLJXoHZPnOGON9152p
# DATA aoXmoJgdDsf648n2MmX10PinsiT6vaqEMi2rTj/6UUXEMh7vHu/GNa2g6F8M+vHR7qNP9mKfD/AFMZ9XV274LtC4jcZ9MutfInbm
# DATA SvqGBLuMtVWROw/al7AsWylHkIAjC28962fakNHJGDoXyrxAgAjpkRznlJqHX9WFDMEVyX8ofpoVBziqbxdW6KFyA4ktiiW9JfSP
# DATA Rk8eSxa5OJQldzag5ZYJwFAwTDWbXuL1tmugzutd+hvTNf1b5eokJ6Z6ymXyxfByfrljiLyjkHcW3Cymlpfh/4lAm7MdqGIYxaTM
# DATA Ufmcazq4HH8v6ZywUSZAsxeQPSAfsgRzeixLLt1c3AJvR7/mLIS67gRjdgLcYeYAqqC/32O9XOsM5c9QnHlqK0bqMRR5nW23IHUy
# DATA 6tPEa7JA09MXmB1OyPXN+8BKByrNrzv28txoZJvunCmbpDvxtiZKLPfQVmbTpCr+zg1Xs7U6brhdKV49MW+d3nmv0KFvfnXF0ajm
# DATA Rpl11xr/9hxWVmd2cvrVeW31qgLp1swWAOu9phSmxQ3Hw2ovMrBAPSjZ45We4l9N5Sm9b3S2LHDbrEIpiWJSO/UT4djtyyzyFdGi
# DATA ao0oDJUzIoBk5ZTCxqqBSKfnMkSXT3HG+Orq+ieQ8Bs/UaHzJyJx/hAiZ0NTR+/BDgPo0qK4Zk6J13pQlGIVFogEMhZb9HLYG8C2
# DATA JbkBd+MFjeCqx7zvuk3MbLhuCk6qy8CyForJzjXvcGbW1UaJ7+AhwgNDsN9zHVQoz90GtFALpw9kQEEAU7eDMEy1hHvQMcGtRVSU
# DATA roLHi6RSvAaUgaw1tSyZlk0M+OBbOv1tYWGcPW+rM0m2ji1yxrnlmsDztlrt0WZjGvZYrtLj5wAFFN5e4xujaWi/uroKibwJv3KR
# DATA ku9gFFvxV7QW5hRUpygUM5g+yxNFAYEfr6JXt9OB0OBCcAoIQpxOpIga3YNawGKU1HxzxzIcC4nb85nL0p40Fl9AeoKRyyTINr/0
# DATA 2TE/LSkrjVK9ee1/SSsP8d0DbumZ6kpRi1HetGa8pH6lgJ3X6HQB8tt2eyW0Afly+Ry69VuQzBWPti9VBN+WBqBL5L2CS2BsUU2R
# DATA WBpN/4J6j/LsjWJxDC2F6NawoP6ZS+nWk6Q7+sEHunOzhm2a46Z8/DYPMVx6kH6nIdMSXs+HXfdwxZx1o/i8qQK3TktVqf+ylyGM
# DATA IJT6PaG6oDdqznhBdyxW4LtFiWxCfoWO4Gt0qgzTpCkb+GrS55LUrZON7dMKhTBQAvkaLFb5AuHITKPChX4k4r++qLjqYqZjYFfB
# DATA fWCElUx8sdS2egidyRSsPGXToqsXr8v6ARlwWx/jfyh9me89+i3tDCetj+ic9w/qMnajUnMAShUUB2P6KioOKrnfg+fthdvMS2zP
# DATA iICas8y7UNOwKDoVm6DpJbtgpzbdFjVII7DdWi4JwmwKMhUHgcX6Zb1EBvUHlhVX76Jqx9gD2NV18RDzgiFCBmUWKcNXmhzkN6iN
# DATA WunXvtjS0r3Wyuh+MaxXoEc1Rh7U3DwtW3nkhz8sfn0/CwS1GS+hqMKxVsx0IebizXDqgRxpIGSr553JIw3BLNOh482ZVet2VKq6
# DATA mlzVDZ1rLKLu9rWAzJtWTeXfrUg1ThEwX8FTED1wkfnV8O5iKbBLX805b8AhZuMOHJZ3DOq+WYC5lTxAMxzvYgVFq9Z4MJFEI17M
# DATA cTLdxzf1sjxHDzK+NeVPWqH5kzwW8U4gLTRRuwCORfxTlZZD0f185PR+0wdQyF08um0pnXxXZ0JGWhkC3lGxgeFGF5hFbqqowKva
# DATA aduK2so0hFHYqm10qHfpZ3ea7niU99Vq+KW4oI/pMr8jniixHHJBFHq4pVs3pi9rYiu+qSzOsSnqyCugPIGRLftim/+XqHa7fWqG
# DATA Ef2Ff6AUKPQKzcg67nOyJr0Q1pP0uDkGMqsgJ5qR06R+uXi5VE/h5/27tMhabQ3VRrVzXRZswQproXxg/2qRAUEKbIj80rDkhH13
# DATA qv8Eb9cqJDiDJgUFxppTSN61I30KN+H+wXMzsVT2aIlN9D6mPh1VC4mJN8N8V6FWWL5YUOo8be69VLgQEtI76D5K3H1IoW8m9n81
# DATA KEKdtbnShslnCqqALjjgAHEYDV1ZleDUv25IscFJAaPnd1808fVda4qkeBpnjdw2gxbNktsLVd2w5rEtNKzweFsrDWCJuOp62wFt
# DATA v7mVAQWmr8bNjXfx6l63B9pkk98hF6Pp60TkBzVnV2xTd0PztBxyyQRgzv+eJn7PXGBHttZ+TyeRrG1PAfJ+u510NILXeJ2mIyQ/
# DATA ba6I2AuUd5wJWRQuZmw2jlapbWEBfTLo7SmbZnALpnuov9yRTcocTetuVV6PN/Yz//CLdls8Xe6ZBXWA7skCXaaaaZxkxxUV+JbW
# DATA XyopQT9eW9PsPqPgumEAOO/co7sK45QywN3DVS6dhfUX7w0GhFtkptlNVOi6WrY52ETqW80NpvxkaGkwOYA2789PBqzIAZQSXC8g
# DATA YiFdVgptpQlFhKTeoluxVoqLOXAEFbqSa211w/UwC6NpkBLdsIexxjBwCwasF7IujmrARTRnLobJoUironxR8azrvk3w9vpxKu8t
# DATA RoWMYo0SpjBcDswEIRFm0t/klh8Mv9iptVTBWyYvyHC6412gxmLM+g2NObbmuFun8qOACBm6fZ/3rBGn2w2ft4+6av/myt1aOmGS
# DATA 29x7M0J10Q7FTUVN0nsy+qOyUzP/0uLINGM0esufWnt7P0B5sWasn8DC9569OP785pYSK6VfvhXvjrnXkuf8pvZNV/Meuqpf8DXI
# DATA ide7O2D6i14M84rhUBkKWdBkT5HyITNcmQx54NrSLzbOJRPYQcUfNEyvave/CTG6nSABU0y6ewVtknooDPuqBtH/tqSqsj4Gbd7i
# DATA 4eICCcFjRTC5X7R7heuj8k2fknjfG+DaNwmfg8oy7vrfG+ZqQzHWPaAGkVCNtKuoBCPBka3pJcxv3mXybQ2h6LHQkqFIwhc+eD2w
# DATA 4PphSvyCdddDtWz8VgoPwBSiuOaXDiDtgOupkY+g1rRy1x0FA4o1DG59mKF076fV+Xvvxwmn3m89ciDlx+8obWCqGVhAcrUIBqBD
# DATA S9a2bN0BFaNH1a8KzL13A2W+NIhf8EBKFhiplx/VMCFPQbNVD0RelQ+eRCxLErG4cXchDMHN/0lSDIqht19//D/Se8v5/0ip/n38
# DATA /9fxHyL0DzOqUIVQgytuWJOlXmVkieHWWtYJGQUoIBRNOuZ9EjZgwPR7094S7s/h+u8RpD/vqTxjv7m2f5LNNYoO914cHO2jEvk+
# DATA R7pLPpKWgCF7w/lFH+6MyYPRZDaDSv/ANbC1ZWJKXxXbNi0eo1xZJhiv4ufi2KMJJLCqVRV/qOjiIoNJmZvb92oq4ZS/KU7D32Pk
# DATA m0g6LjJQPXhezGYoWfPgASKWL+Y9sorb6Q4Lm7gJNuuWea8hZB030f6z3Y+p/mAhD0LtSNsnMI7DRC7BP43oMdqnP0UJSTzNPlzj
# DATA aEEhsyFXU7JdE1z0X+0Pa0FbuZI32DW71njpP6yx89cUQi8+NdXHtu1jZhm4YSgCTSW563KlKJwcVuy+FHEqdHqxJXy8vkb8Gi1X
# DATA 3vfcCTZMm7xA9KMUjNxPpVNj0e9g4Op5H9wQLIZ6I0rvAlnnHZ1wgo6rdW8hhziE4+Q8dxVEv1P6/TFr0+6RqNxH0Xvjnu0ZJtNz
# DATA dny5thItGUQbWXq1h9+Q9fQEW9BibYOw36AUe/RxiWvU+SToxB5iqSAr2dq1eUMwRCDcy3WUHbiej3oVvcEbp/6BYuHFYsvn51z0
# DATA TWcailG6uHhvl5zIJZfB9Vm8KdhTmEeQ6kBqKWtNNBO3DPZ2FSMabCLYzhporiYxfD+EoyFvFUbdfT2BPpjkr2jkx1x8kCw3MgDl
# DATA nvF7GCj+EUUoy/cpDZyNBuFg1SdYuTcJoA/hob9WQO+0oriWqWDpXRwKradMGIQ0tojNkbmZWj4jv8Iv1mV9fwazthd0AK08+6qu
# DATA nwvXc+I+nIbeNHnJpPAw2OsfkBDcZDZ9JqJwIbaPpF7p+rDapnVaght0JbffLjOXhgMX2yU/Qd1rgmOGQpBku2jIPZbSlsZkwERP
# DATA pVNIGknKQTQQ7iG9p66XDBs+djypoYUUt/qJFrSkIn20vdOmhICpURe9jWbUAFq3K1+Sp8T8KUvZuYS4v9puuoU3gigUM2M+S/E0
# DATA x+F07x+Io1iPI8EZ4zcyUGUo7m72PBpeDmdhbKYXYV6cG0vyTlCOJHxGT71HdB+6kcSOms570m9LmowGrll9TDyzbjvXwwz9ruTH
# DATA E35zW94Xn6/ORbUIz4RrGZV+yOXrFfVqps5iIoUVbSHzIETKHLXwolLzufPpZM79E8zOMIXf8s+8aHtn69xQHSnusdhA5u3bFuPe
# DATA DQUWf8CDh8sJTsSOHjY8rHulF6XGp5bVfZVlV7o4an4AYmruDX/nyTLFS0SQXWmXYBGA2CCnN6WnW2tAYx6mKrDd2Xsh8BveFslt
# DATA xxMCeGd8wgvtR+BVVTdDECUZio3Q7xZbPDkJ/TRlx/1waLuWxU18wz7Sfhg6Mekq0YgS9USeulQpv9bwGqhbSk4LoHPdvnPlaWHZ
# DATA FhXNBA4n7eghZeZwu6p0wwoeVBp9VH3bTKVTlLiEIaeA7AHB86bkZD7S2W8jcTZOTZVJ2nsPGYGsaQaWSH0gkHsrLrab3pOCJdmY
# DATA +s2BEd4CUrnMC+FpZIwdjSkaBPJwM5AJx+8t2Bu7cfFWf2/HXvrtqpKch5ZnKohAeOjypNuLmaNYYnegNxPph0E9tPb28NyrW92R
# DATA oRpQQcXvbIL+rdiytwHeJ5Atk0dCdJkU4Sek0z4ETYm5CG/TkMMrICGHDmrt+lDWK53u9JLr8NqjaRRkNjlSRC117uek9OSII/tn
# DATA ldtSj0fEFHcmumukvY6kfR4Z4eGEUcF2OFt0ODLeoPaIDhVLfqtrv/GtM1ZVVmR4aKsHc9d0Q2ALmFJrfBXT+nsX4fVVovcp6Cu8
# DATA h/ya0oppx2iuC54nUuuV5xUB2Hvd6JB32LINpw7L4qpJ2PRq4w/Ms//nMw7bIg2/xTnuqP+ystFZDe2/KMO10fm9/fdrsv9+ql5V
# DATA Gw+olEMbeYnRVXV/EligoQuBu83eW6jbcqv5txm/gB72Air3FwuswZ7tV+u1+PUnJNGZxVbN5RKrw06xDIUXGC1911jSvT2RmQOT
# DATA LubjV2x7gxm8PkouUY12O0hR8LS9BtXIKHpoZUVGEOTxwpQj+b2iQoZxeYurCgYK0KMcuo8RfrR5M+/Hecm8cHZPyucHHpjCLNIM
# DATA pCzowxL1qvI9Sx+XxUixeAgvmlVba0qQoVQE4AyC4GfFPPkde7xNnHz3X1Cbm2t7m0LeP8c//4pK3H/+7p8UM5dRyPu/UQt7lAdH
# DATA IXBbyUPXn3uJfoUW1Nr808+pc79pfuo9yszf3LkDrjWuO+DS41SA/Nd37IADp1k6fYv0Ow7rPt2GCY6QNCEEFdSQPcnfrpFQokfB
# DATA LTilkxBKbeCAIRy4Vn0eE9SY6LEHuHJ40NWQDG+EMycCj7BPOc0iX7MxQmEX2DDFYctrs9ng3FBmOPajoCdT/0nq6DCceQ/qF3fm
# DATA Ar77fwxcpZ47Q/3XqApPKEWV3PEXlX//8i+4JjxKvf8aheip/Dzq4L/7F0kZrCigr8jiLZHTEEgTAHEzPWUFgZLLdL1LiJNML/HH
# DATA zZ1r/i9UeP7XhOQozP/PvJZfS1l8KksPTPEK01O9+3f/hK2guv2Xf7VwvYwyWGHTeRZ47SeFdZ9WR4Rpu7OB51h6a2e5WX6LS3yz
# DATA DH1k/sXyWxrwpgXK3Tr/ca0QjnVlTBiDW5xY3sjbb2WVtu7fqZlMpqmVtBjnNuDGeXwEJjPJ+1GUiSC/9z5Rlj41wkHgGH6JxgF/
# DATA U3GLf1ZrVOVdLei5fk9w/KF6w2rSmr2YEe+2ZxtuigHjfbcmhPZn7/4OH37x5Z/H9A/9ATTD7m6lWfdPewlX7KoAULe06goAxhe4
# DATA cBD+03jC3nvXuFJ/E/Nd+xVvVLpDyNfY+0/f/Qv+38/ucdZMirm5C9NvXpuEZBpe4zRKCvXk+1DhLX0rNP1kyfkvcAEeKPvMH6Tw
# DATA OBBFf8BX4kHpMvDrApnedPIGKtGZeeVsPh0pOZUlfMfeEu8tkU7kOQN9IjAM50UJ2fcjxMwR/04J8Z+9+3v8/X+++1UMCP+C24/8
# DATA HXcBIUz8l3e/jD8ezj6Z94oJ3IvtlN4eJMeVK3I1/AoO/MiJ/MwVHEwxtQ8+WP1K90WRgTbwZ7cgiYqARiAx6So40/6sLPYFDX2I
# DATA 5DW2ixLfLTJj5PW3skGtt/Cjil3+V2aIf6eHJD1VtAdKjIOSO4I7E/OooIexjBqmUpjlnvii12nRiSqsaWcBZzqhz9oCVy8YNXyr
# DATA l+ShEyMLnfLejeREwokiLrOG0+A8ECHNPwZZMboQK5VwB1YWPOxvRhAp5MP4a8fDwnprdOm2DeZVXkmaglFyO0RQU9iCPVraHaou
# DATA /ygFVMQYsWtceiviRyM+3e5Bt6mL3jvBDqQKgwAv+OFU+4Pa1ya5kguWBmq34tb/URZhQF/9OxPQCpHN8DhJcYSP0vLnp15tMt7V
# DATA HeEAgdSpewrkznuNQna30jBlqbRi1/8Xr/rPsZG/IfEB8l1Z9MRXPwdZ+SnzoV8WQELiK95CsyR3FenLQDViemPLLg4H12eaJ6uF
# DATA xnycGVao1t6u7lPFBAlRy3ioiu55gvfPcZJC2kHka4sSl2WBSLKH/PhvnGbP3guOuUClnUvJdbedWb3nNhfxgsVYjBZVVZvHvums
# DATA /jPLFf8SU6ctIpn44tfv/tGTG4hG5YGf854J/SqaBzaVupcZX2aVFGiOCPakh1j0+UyD0WutFodH8a9U6DJfkMtveGjdlhDgtACv
# DATA ToApKnB/AQwKDQuRwA7AS8XPf2X0/+u4ErC/qFXuy+wgv9fUxNt+TkyM+o/hKv1v1AFNrtN7Tc4zks26kONO/jkJoqgqTVCzNolC
# DATA n1YVZ8zbk2kZy0svm7INlXEIiyEPohEMdIdwa54N3Ml1XWj53pmny3agnIowFsPF8NCJkhxRz05P3+PyMYGxcgpRw78j5vDub+mi
# DATA eRTU0txfkUbD19KIMAsVGmFwTB0X1ZnwNubaaZfO1B+o8lwXjPPVj1f1mb/Erv9WGOyX/wl///KOk3Ylnbwl+1U0TFClpxUUzK8m
# DATA Rcw3c3pcxehqd5/x/03HSjoZjvUvxTIjl/YrcBvemy9DeXZPl6IszDFkn+pTruu/5O/1eSgqK4wgsQ37zglKFuycQ+hkLmWyD10w
# DATA RBo8ZWV6NQ+LqDsaTd6IDbAIuKYBpdX2T21Mqoaudk5vAl++Wbu7kfYrRjiOVlBFQWe+RzgTd2X8W75t/0C3a9HVM4IaRULsBDNH
# DATA pXN5WxShJZxiNxA+ISVMcvvbQa4SOl8a8625QzfVx5oncLjWxbgfnijcHY9oRXw2uOdzeKqJvqeqp2iU/Nj4NmYXCVksNLtNAhcd
# DATA dSXnScgTbPEp7fXq6hGVZQG+/iZIYXGpF7MNrVL0k1tqvTipovTz76UKGz5FYEcggVca6Vapw1Tp4g8c5+EETiHgm7+hkcH1I/Vv
# DATA 3d9zL1SySOLK3cNAtUhgeZ8CUQtZ0cL4EHITeSdOvoJQiimP426LEzduKfNUbBwfzujqftdUaoo1V1pQ82R7hY0EsJYhLkUaIYjq
# DATA syACRhjkPctOFSDxvoxz5y7GGcoqpeJYOmhULWAS0hoxzrIG/eK9RbXfiZhWFFhEfy9uQZmB81vaHHkJa751E4vlkPe5incIKO8h
# DATA nHy9Hbwl9ibIojWWR74pbMAUq+J/Z+/du9vKrvzA/pufApIzfXFlAHzoUWVQkMOSWC62JUohKbvKFBsDEqAEFwmgAVASTXMtd/f0
# DATA msmKJ8k8/pjHymSyZv6dtao9dtqx2+615hNUfYV8ktmvc84+j3txSanKncROp0Tce+55n7332Y/fZsQ2zw8vIz77PsNrQc9Z7jNk
# DATA DaLV6nM69uwPkYvcV7eVlTR+cNWGRarOqoWNb+h106CbgF/+nrXNiU2iNM68SL7/AVfBpu2kX7JR86olY/w/DB22z6J87NIrPCq2
# DATA U+00OEqYQj1SqqeTsbNDn0IkErV+SXVhjnb5rbeDccj12zPK8nDijHoyMW8pt89wZszpjZlLoEakD3F3WYoU8d6wbqYBhTWLKM5O
# DATA kpCY5/AMUVsKqp8NCusxN7VwZuwV1kxMVHUqn72BsGloQEP2Di0AFBH2Sm3SiYp7yhsFUZHo+3yB9y4zo93zGdxoNt/C/W71mj6H
# DATA XjajP4T/H4Z/r4T53yCP9J0/+v99Q/5/exDqM+NDCRdazoEFjAzjf2YS44DaBPCt7qtgb6BTKDmDBz2XJVwRKII+4xA4Vj3129F4
# DATA cv7uSd2GL6Hz9he4OFWPJDep3qYnKHIz8oz/DN2Y0TJL/ZFnNKKaK0dqlgb+dTaiv/0UcniQOS8LRHlN5xhYhYedbtFd0qWBrOXQ
# DATA YAQ2Bki1GSqnbFOjCrKdIemhP+zYTmQC07nbanb6T4EGmFgF4N64OiBLHqHyqvbEkgeWeR0ddDqRDVBP9V6OxiBYH7HOA2Rngp0B
# DATA T1GIx3ljNwoROdooJM2eSU84gIx2jNi+4WO2PNErwKyb8O70YhIFwJGmkHN86buMSYLjqx/4m45z/2xxpiH7shRlLpyNKloF9Bb5
# DATA S/Ee+Q9oyPNTnZiRcTaEhcl74h7833BZ+A+oYYsaIhMguqn4bm3JtD4mnZCBO3Ixy35/7DThESNEyW6kx1h7t16X2secfRTdKlif
# DATA /bvQ7QKuY1/+g+9cgX22ULFwA5t3ewRgob2G5UDYvHx6k7nkfV3cnHXnPtyoudgGwTlWE8SuGfAxQZr35q3d7taTp48264x0PO/i
# DATA O+cziwX/FECNgS0WQ9OjU5t8DaQFb95jutsO4FeVHfO/0S31C5hHuJLyvfM35GPze9Qh/QPal3FZ4Br6W5jZ6E7+91/9Ndvf8fb9
# DATA d+yHSAb73371LzMfCLIrcy1XVZltz8kiw0dZ2+1HhAPlWJB2jeGfM9Krys/aT3F6VlcpQeNruGuhWldmAx7QFZPhJsxT+B0mAUn3
# DATA q+10qTCh4IY3YlxItH2jXAfuHUNtRyRcvTPUqShX2QE8IW1vXcqnobAlqwDukeMxqtUN0ZkJiYvkR2rIVyDKftp9vP19fz9Z3akt
# DATA srP5vbiIfftoa6fk7e7Th0H9hRrX6gQStx1RpS9w0/1Gb0m2katNmXYkLOkfUy/9iE/VBx+wgaPw8FxhYP8O9jsrd/6WhgQanP+G
# DATA iRq65JYPCI4TeX//e/HfNROBHwGlI3szKpB+gx688Ihd3uqqAQBPa4St/LqG+TuskweERJ2cd31qx/9gXBZd5D12ai4pVKRdkDeE
# DATA 5Igx6pDGM7Y0cPl9PsdgbYHnT7s7j55uP/4Mzir9gu21+RBCwuyD7acfP338+OkPBUxVX0LlfECxYzodrk3Pylj3zrw66qSJtJ0S
# DATA EnHQqJknTB0OvB0eE2Rj8bIVCUlSFTFRSqeZuirN/TV7CZKrz2/F3QB3BRJg8XVC0svFlQzhudXSiqa1FxG9S80qTjlj87m3brhm
# DATA AhjBgdpij/5wPpaSuIpQ+dEJSJdeyxLDY68U4q+oNB8o0HaHfQ3iHkUXxHo1tZvYsMjpgFn1MuhLM1K3N5Mu2hvbAFME2gSCFRYM
# DATA DYFnNpbWZdL3sRWhYaR1Nk+UFc05pZKLpvBBye0n0SBnCAddlzEgAG3CZ8ST6JKjYMcqr7fChINeQYdT3VIjWYqqhldR3fBMV+4t
# DATA pjlzgeq0gkTzPwKF/FuSAMl10LSNnxuBMd4luZbv3I0jHCPNs+ukm2mxw2I0DU5NNIc2hAhL8KY6Gxms135mKdAgiEBiY4r9WUWe
# DATA A6GMqMTv2BpRA8aENoTfsgO1M5sQVyHX/f+XHAzJl5BEb4oliUXmBvewgc6w8leGKM0sd9GT/Qz1Bbvy0LqlCuZy9xVcC80tzsbT
# DATA IqnwuY7y1JbCMPd5JAPTO3oI92zEvZB7N39EVjRwmCdTMj/hoCPjSY8XH/+mCBW0sItkf4Rp5y6WtCvfQBT71Fip8fcELstvxtO+
# DATA /Q03icUr969dPMVfauWJb+oixvE7XFEQB/6KPeCZQfyMOMLf12ghQRCRuCUU1cEX9Hd8YSq6gFqQMaeyqNex7xSrZ5apIcPDvYB/
# DATA gSIEkV7xz+Np7+WpS6PigQsVLYXgFRmcNCggXikGK4YCJCGx++s6qmQlebcGqAFQC3lqq05FpfXm0HmMTJtmfw7pVCCkB1Zkv/Zi
# DATA DklLv4v7wIXaQI0SPYOvb3Vat/5JpskopsseoJK7LrUyShBKUa0nAV3FFwxYh0kCbHkOGa1129h9pCEduxVNZccnYEjtUJUl9gSp
# DATA H/8xmZBNImTKrvLtuAF55UHtwuc2NTxcbFEFjijRIPxgom7678zkeLRA2mYNALlDO6scm8A8cuCgTz2wC3W0BSaYAFciDbmKnOMG
# DATA TTQo/l3RoeDzEeOA6TA8NHRJuOMhxN9kdDlQ7w0YHJbAWyj/LkjCHnxLtgOcuYzSgjpNQHr17ChV3ngI3dpfOwifrBxce+wSYYER
# DATA RBc8Fgia45ou29NxFkqO/N14KiurUuBUEW2PwWlWOAg6sf+c+K+IrL9BlQAQIhZsf1UzvajxlS/thbgNmuS3XrIi3m80LL2J6YXs
# DATA YtDwvj1nIw6fJo/VAOASLHwnOwLr5nnmtIeWQtS/e/+GSo4LSY5zn0RwdUwl6t+NyoqdHjXm2FW6VcmNyXJCUVG6OYX0KYT5Zz5c
# DATA 8jHdUA4+GzliMkpRExmeEBJLQra0a6PplfmLwjOw5gcqbZaPDCe7A2eNA3hpTdpBDx2dw0k5zf+8/mJ2i3I4TMkJ4cXs23l9/8/X
# DATA geLW1/MIAFX59PB4JCUn/QMcgRaAp44frRFyJP99+4DpZsoOChcKkulWlNv1SMMKGaplEjISNVV4Rwj1gZ5BjFoSw16yVwnna2RG
# DATA 9i0PF1QdMOkLdIZIR3aRcTw1V4KP5G9T04WpKc7p5IcIIkrNMYcK6p7w9wm3qRFJqTKhXAVxjQvSBlNVPmIB9fzb1k+oRZsGG8gB
# DATA 3C94eBmoaGgeDSoh/sjjvaNzZM48nbjs1MXy079D0Qh1JCjn/JLE4F+hxEui7u9IWfJLfvILlIn/gTxufgFU6V/B078n0QmidhBX
# DATA hynIur6KE9XCqzgHHJFa1L756l9kxZCKNmkswkI1akq5GN02WLCy5g3HQJCNd5xW1B5JeCz3JKzcZshSu5/zOkVZqmIVPwlklo1T
# DATA 93SV+9DWAWEAW31slB+PMtq3JC0oNUHNR2nU8K/i8y8Rcqestw3MC1Z79wFo7woboHQCl3pFoPcmP2x/aOKY7HoI9WjruU6s2lJ6
# DATA Vqy2Q0Qx09DoNYHnoZcHXYcaLqeMS+d4Jp68VILFCPxQgtMJ/rbsZhQD7dk69/kvD5x43+01slm4DuG9lj4wurtAWBOmwuh4NMnM
# DATA wRg8NpDAjfxuDHskwg+n4xHpdXhG4fY755zys4RcXxCsI/OE1xT43E78vrmG4pKQR6PSIBpiJ1dyY9jUPQqn37zIlHMMLSVJHtGy
# DATA cl/w1oFdcbmlDvxArWp3FXW0EWKGuy8afGo3kXuECpkT6m6ngfIn8eW3anvgvA623XnN7Do8Tb0zsNBCXg8wyL4eSPjsaPAGO7Uu
# DATA lzLOicXW2wnCCkMO3ThzzLExsg5HRV0gfeB0+JJQhDv+8aIFUbYgG57K695QdC30ZUqMHxkvdWK/uXrAsL/mKld0LeTrk70LQoum
# DATA q8n7nueClKQz6kbrarqAZtq8bpc+vKZb/uItWiyjyzf7XvkDCq3Aas0hRcsW9QoJuqBg2ocW8Zfph8PQzeQgMVQkMMwfw65vUii1
# DATA 0/PJYxIABfBSHsHhCEKiXSXuBDUkSEOdKWzuOGtIyjjTS0Nx0GMRj6NMOg+GNFMyEBxjreO5N1DHchVq4XvNiUtEHYuasYrXZHYr
# DATA cwElBjITnBoG08n4RHwa6RksQJO8Oc7ESdaDl9UaRBPbkcDu3Jc090a5BiCHSmOIBh7I4oT1C8qP/57cz3cNmaQCB0GbRDpj8qvD
# DATA GHismt4eWMUnYTraIJUSKm4ACo0q3jjkYYw9LZjSKuKnChTDtLNv/NYPx+OTukY8lL950LtzXgVLOCRtnJlt3Cok1BDxbtdM8/RZ
# DATA m5yRQJ4ZTPCPOm8jbZE2AfbWJu1/wK/DfT6VLrTtYNyAZzLi2aWSNbCTSAxFgMafDnHWUFfeG7KtPw7FwECaId4fnSyUAZycU/kT
# DATA IQlNabsFluss7l+9pAJKXtqav8XDwK4UNG5y9w5L5FHm5BI/ncQ4Ip8DnE6rNxigo1VseDI6Yd8E1UCnqu7pAHileYA+ISSj6t/I
# DATA VOT3cERQt/oRu1wCp5gO3oAtQNDGb8m3J+Px5LAHIOWqPtRfg5KOZ9Ez2lrdtRN32IGvbt64VJSgB6sHbVtWgocKmU6dEwB7heSa
# DATA aiwgNzrVDTP/B1zQQi2QvojZS5ZtC69xpK6GUqjB9iFF0CeFr2QI//AvnCuVWxfvbkB+AImuU4o294m1POFEI302og4R+5PxWR9U
# DATA K4ROmr08QkKQV3QN+yWDdpEOH3GhLNjb78kE/Le1vce7BYOCpQZ7gjXAiCWzgrHUGZ7M1qw8Je4LOyOYaQF8P3tkj8ObQb93Al++
# DATA 2wz8jP2K0HLxl3hLx2t8OH7jNGW75JvLsM+78O6Jia6w/bTjr3vnyY7PO0x56XxQu4R0pAa+eNz/O1n3v2CwKBrxJ3t7z3YRCgf/
# DATA aNL4f0mWN4I50TaaLwJEHbM50Pj/S3Ky+rmNJSqevAIIPhxrxeWttrqoLfmF2Kh+V7a2v4jtUF989Tdht8lOR6RS0TP8Wbdk1W5s
# DATA /hHqARI75Bln0btz57aIAG+nvfNkI5pWsyyufy9oaosLS2sfuuYMILPbiZ3CjcxmCrUOtGRhabNm1BZ9Yoaxu/n44929zY3HXdpx
# DATA 3WdPd/aMtCZV6m7wGUu0WI87bebdPdB5P7xXwbjNWTOyWzCcT2DRd6SIkdK8M1ra0fhIk4tq2Ha1YxG0oMyJFJKPeXS8Tcn2795k
# DATA SCuB8rfbwQ23zy5DHAyqjqxbt6u5D/1bNvaC49fGs62Gd7IQGEiQgr6ofQpNRs5lDhtInMt8L5HU1sAZKdtTdLvHQVQ1EXH/3fyl
# DATA Kr107gl/J2hOyjnBUsLfauoqlJDp627AA2SA/u7AoX24cqUBuP7Dh1X6mKTyNuYagnqnbJFZ4MckbowpnySS1bw7UsKNBGtlX5qQ
# DATA jKhs6BRHHArpYXlzhVel3a3eCRw0sMj7yl3y3ADaZCvlgzE+wcmoW18Oz13DjZ7lWkFydE4bFfzBrG99ciqXgigy51SiJkBX+nxK
# DATA KTT2Mxg7GGqu1peoNT3LuFaPeJhxXbKS7NGChEtK5n48AUymL6+XzEnZAJUEwAvkT8t+/MWBNxnlnbJi1mI5439xSGhpQ0+pT1Or
# DATA Bp66KHr8t+R9+QXapn9FxTmMnB3GjL8NIun+jj7l5yK4fiEPf2Oh5XhKgisXPCQbCL7kZcrMLLh7WsfOhn9nscK5J7anQtDjKfp/
# DATA KOr8r/TUsG8y4cg5Z332D1IsAIk95A5xnn38gJ0L5cQ1PQDhBbnu+XtMXA+u83QtBsMN+ipzPNNMJ4KA2zlpYujWzxEABGBuNI1E
# DATA xdr6hpPB1MET+C+6//P2b7u7uq91YY0ypJ28pPSXeJuyP1nB0gaVGPyYvELocQiLEW0AocXyQKRb/CO/VNjmJRdkX7Cop69h6duI
# DATA Th4kEowTdkORuFzUDVwPF4iZbERzvgmgO/RaVpK5iVNZUMXwODWGG52w7pS0hsW8iQmCqklZhFV8LCuQBYbKuGWlsvM7cBkZTqLe
# DATA QBdLelPUIwP2j59+RB3rRFWzwLiBHev4O4H9GiDc+YgsMnJl8LnCjTRll9RSscxAK3RhO++xZXPasmRiW+3iaWCUlFbaV0XDsQpK
# DATA KCzUQCsNZcUth8yPZTrDh1iMraSBDXtfMK1Et5u0CNipzCVDhFRuAgjjNk2StbdYhs5Pk/1gygHueTSLrhtcr1zDCy2bbqNZDKlG
# DATA rasIwTGYGF7VDcSE7X0jlNEaJdbTcK0sgAs7UHeZznZ8faKZ7nSVNDo8krbbidcKQ5BSCFTvofuSvA0JTRjQAQA8QbL/QCIBzhvF
# DATA Vg8f5op8nxKuipw9FR3U6MJ5ZiwK1hnRN49TCc88zt/YFMDo1cpusJltzhMLdEIwaRf2yPLr3nQZAowd3vsyCApZ9cCk/8tqVawQ
# DATA wEDtP+e4k7/lYFCLSlPorge6SZCe/o1W27Cw9Cu6c2k57BfG5Rj++y81PCTNsbFjXLAvZlscMVHjxL6XzGXdmYTTfgRB0jMMjzDz
# DATA 3y6cGmLvxg9TLhYKRhWNbicQo9rv2u2yL5ugfEHL/VWCwTBbpA2gkvouG6orG9Ibc7RfVg70cBPb6bK8S4ntXTZGxF1Te/NA5VzG
# DATA aCE1UV7F8YTaofvnpWA3A+3y83+gRkSadFBT8sDiNIkXr1Vcmh0k82pDHsPvrHcvXpjdy32u8CBwC8YaiB3oklIF3G28cPKKkV//
# DATA JvRFo8jHvyFV7+8wQMNca35TGiImR3qdPdF8d1uJAiiYay+V5ttzdwoW0e99S0UPklXsrzGMmGcxtfOWB9upa3zfEjPrqaPSayTr
# DATA HDhjFpiVybyvgMwdp6EUknZj72e70gN/i3sW5Sc0WJdGR231RwO0EpHYU77fRcVoP5Rm88hflFFyqZd8Fq4UaWsDf8iG9nNvr+CN
# DATA FlmARIykt1eIduitnPRLe7lCj9VxkcyxVjiDKY3fFtttRYimwhsUVUhivR/BqusKJZE+ZDJ6hhuUvkM+EJRgKz9sLF8IxdL7Czwn
# DATA GjUltQyPryzAFazajnY/FSC4wFHVpFb479mCFugkCKKakBJiTcfvqrDuXwt2vg9iFxmcnGEpMfLUgMM3Rgigzz39LJYUjxa3gsHe
# DATA 4NqMI4WSMIMXVE90PwlC6uPAjKv4p1DTQdaWwu69u7MKSfGypekvdy8xB1MLTnV21m+hJ8qCm4q6UClXKPTdtGgXkZJa6TXSy+ab
# DATA kX2NxwIH4OT/3pd9B7uxaKPZWkXpUa5huYaCxXe2NolaPX9wu65eVr2lRMIscwek9Tb4kKQa88bRSBl4OpF9r1F5cXxnlIKVCHQp
# DATA JLOZvjfsKFqc3pajEepmQNvf29r+tLu98WSz+8nG7id5HIGR2KYetSesuUQ5v6KTwcve0fmVZtIYmLrzo0kBUEdsOU1quNRDK9Ry
# DATA hxrSsWtNzqI44SjiCjgLRVyFkQ9fBJe6dWQTglEgrOSr/8FGoaKh0StuNeq/IFFEK9GNZj0Mx5BcjqTM/zUJx3+lvRlKFtPTSFob
# DATA oGfETNtrF5nO/3FaN4HRhwHvPmSuLAraiq1k11KinQlSTW175/hWVeVbJbbDmikjQpR41ghITEIxShd72raLrzFecgJx7c3MmaNK
# DATA AqBzfLRvSx7omcK9Z6aLfYTzWBnFDHixNoqkzIB9M/duchRdk1G5iZWrxUOYqh5pLsuCd6l2EFyWB/OjZap1GStq9ZdXVhL1e2Tb
# DATA tVHoaT7UKG3UlsewWDftYgFnXYS07h6ekfROkGGrax+uvxhdQbGViDMl7zJOpCpZo9jniihQMsIUXgi94wNX2sfgOiTaLKbLdTtJ
# DATA Cob2iDwxy5bFW2ws33wzOBSYY0vjAY+mu/EQSPyzjb1PFvgyUJuRpTBWvnl7GD+SjrmAoCTn9hvDvVDchfRO8WcNy6aCNoUmqUDe
# DATA hUJRgw2BjmJl1fXz0oUwYsM2pKNL2Y7Tj3Ud5B2eFjzZWK9uQ1zHvmfjR9Limcu9aK6L7OOdp9t73c3tR91HT59sbG2jslH7RqiR
# DATA P9vY3nzsipk3Tv2B1nu85nq4HPAwmEQO7kJwDSCOC/wfDnKPtmILwaXNDDp2FRB/gpCkUC9vdKo6JvhzBtqc5x91nz3/6PHWQzMV
# DATA piEKqI1BJ2KZsihsbX/E8Q12XvZ9oxep+kdE9kj18wagi5sJyG8b+bakBNVoryY2jvL4SO4bKWisjvo60mEcPX2H6WhHtcB9sWMd
# DATA 14pJT8FCR/58B7FoHt69Tccn40nCIbBBFGWhwxpqd4tkwITsmJf033ev1Oy/0LvS5ZYo9SJMjtZvLhyu7VmssfJUWoV6qysrWkyD
# DATA AAox6HsNpgKUtNbM/6KRPiZ5w7OlHuTqICxA37o2CUsRoIOla1Cpb5JMXCSoWbuEll36Sy3bLCKhTwz+b+HCp0tjmGsB9aG1Ywcb
# DATA l8dFIYO1l969jcUL9XVwNp9Y2faLOilBTOJqdLBPHk30K6etxN+nYq2k1FKkqjbknANGTQ8o7lcCjBVk2iPrIamYRZB5glmoijeW
# DATA OmX7sGdTv6t4kvU8LDqhLFjZL7ge9mvr1LSbEhtrrbKTy2AHKeymXGyDAOVxFgb7vrs3jK63MIxIpxmVYbmC1icsCCWiis3YqoQU
# DATA EQ8rdE+Xhjumx9eOz4iij37hJ3P/1XrRzclAYQSKosy585ndSnJ0h/6rbjwdz8gPjEAC6fgfkr7RW6UT+q7E8EfgGzA8Rpoqm7xT
# DATA 9+idPgz5gm1ryUNpM7tqX80gKFygSwqprCMkufMX9E5VoWu2ruYZ4RQap5G4h7ALH5oqO1EjFK1IJoaOdDTw1Kamy8egteNE3Yom
# DATA hahhODEpUp0HFZo+sgvfrVvyaUC2aCa007gONq5nx2cnJ4AaA05AE4jqRZ/O6fA1EDj6mRdGxSY8TuAvL2qysm956PzODq/dIkDP
# DATA FHImfxKDSdqKBMTF/i7DcrEl2d+s56xOBeKAlCPzFwERzs+l7UJ+nTPAAoUdBkp6hvDp2iH5V2fJblDyyTVlhEUVXU9cKJq91E24
# DATA SBDQy3jg4Likl+UBzO7L8MJcYaw3OhX6n3Bp5VZdDAc/8E2h0mqAAJoAn/qc9CeBZ6ZqwvzIl9LZ69IyN1fsS92mT9cTuytawdLC
# DATA +eLFKBXdv1V7THhwnM7jbIZQK5hplPkEZPc4O4QR1Z7vPK4xZjxnkhVYN8bohRkGl9BZq5pWisP1Xw5QAD3hDKUjIQGyedkjvxCz
# DATA Rj5bAJlcCFlYZHaXaoMMT6P+BHiLpo96R5i6yOvHmNM3n2xv/HDjB6hIRf0YTB3HD6X0TrQsppHcQ4UFylBxREVbXUZEQLr27ys7
# DATA XsuX5b7XcaGDwFuh0pFKVIOX0tSUtn20XzOHIUUNekF8g7fZFRGvU3DXluXZSguQr5ME1n6UF7j2h7TcfXAQ8+ugNmIk6JpuQdsE
# DATA 38N17FuYV5JwbRwODxnN4YQPpw4tSYRiht8DhTkHPADnPhc64ACZbD3ohcJhPugdYh83bRYYD3IEXCEHbxlxJE/NsxnqGwCLGjg4
# DATA nsDBXKcNZztZgDmkAbQ09tBCuB1OSCgQCV5f7CAzuooIEjv+7aF/pIpZzGpObyj5ogA1j/eHmX4PeaPCqgrv1GOl8DCzmhxtaJVy
# DATA OFVDgPjsb81JiNXf5SEgWhq9J3S6MgF4FnqKRf605w5JskZ/o3R0uY+aKV5OJHjThEgGnDhddLqPdgCikQy9t9iiwVONt3B5e5DK
# DATA szxLkWXZcBHeE8Z9TSwS09EA8JkAc1uDNgG6xsz+ODwbnvQF6wquF6RWQW+9EiDTW/X9rNmXJAkyTRyhwlWSazjpQG9xQmg/l0ww
# DATA QRG3LZqtpPTGTLzXPy8DWRK8yoHEQ5mAtjrbBYphZyTr5z5mNRu8HRydzXuHJ4SVtZUlE5uhOzxjgtHOsi1B0sEM0y5S7BRPNlkm
# DATA mhPWhhOBQkuEdbwsMENwZkk2dUolzalFFYjzjLi0cC2YUEoH2eBUu4LHg5QFcpZ1bkNOlSWVClJ9uGv/3PRzPl7FRVc7abKLrobA
# DATA AV0Mu380Tcz/V3+d9AF3ADq/NmClnJdJvMv/PSly0A/9t3DUKS8cXReF8oE8iYRRJ0KS+MzixAZM9Th68oDv4XjoTga8kljnoN/E
# DATA avlGLsGVeTK3jNQndxQVSLeB4o3/WWK/JuLvdNIWOJi4qgeu20GsHjXrIvUyG1mWV+bhFQ0smi8r6CuJN6VQt3fn0tfjvNNTPoHA
# DATA BTWdzHyTjSZaJ33KJ03jCBnZRzwijtf3cvfId8sWUZByEs9avF4yllQOPM30DbOWKqTS3FMOKfBNH2Uyus/YwC/ndcAVJKB5ZRiC
# DATA neoS46R8MLje1tmIHN5PhzO81XXHn3cWQcX7sg1X01AAvIK5G3TCYfE2TP9OOd8Rk+1ESih16rTnfe6SRLmuLhSQ/OhuRxw6PjlI
# DATA SG/sdMHSmnAl2IVd0iFXp0pRqzRi5JYLmlTho95JM8EOBdxX2mMH7byyo3FSRvHEPUJjolPoN6Fze8kAlEZWMONA8akzJl2RkLs0
# DATA PCoc3s5jFdA3gVgwVgMThfh35O2JLOu/8ywHX/9pdXqGCMFaDqhGyvYBraVAuabVNHCjE5KFqkFiUe5OLycYIVv8fFFWMHAM/bcU
# DATA E4JoEMY11LjtYtZGG/bhWW2ufWA8geoqtMX3NKMuiDGQ1JVs4goIaZipXOwfLdQng8ZtaFhkZBwiNuceNhiVmQt7KLOLDByBOorF
# DATA QZcQtyD3d/Gyu2TfIpBx6uEwolMC/wGKNzSYgFwTaCda7FxUzw8SSg92R5iLAvzCTHk7WIFGTc+BxOYSh1eP85YKhIQvYE51SUyp
# DATA o0tcRhed6ofduO6yasECaSdm2dusqhGrlkgyRdMrkqkaVspziTw9hpAX3MoMIPwNc99PE4BYbEqKfyIWGeGPupaAuuaaIrSVfMHU
# DATA OPmL7Y5a7mr4/gdXrerd6rDSqF9PpFTyw648cfNAsiZocbC46ZCipUpy9YGcGY24ZBD8CuVg/v/AV8nrGG6xJwMgvAGzSg3OKIWM
# DATA jdST4X0M4LbP6JPdzUPc4MskjrsoZ+0RjclMuwh9XVSwKbCxQux8DthQH3qoY/5n1jugGI6dawpHavVxwcSG5ZLVcvJ0jr5S/Sww
# DATA qBbNja2FHDvkxzWmyv/03SbL1PXepmvxOSsTt4tw2ysqSxPyhQ2i7BgX8HbytiyY7xi0TTdgcyf2tIOUi4psHKSepur0HybvKpd2
# DATA 6muKxaBSyy74ksr0+r3JXFD2g7DMwlRiVbQNhXnNPV2tTW4u6SnpR12xJ42LY2Unka5iG0wgphRBfRZzcLl5sL+uxEcUdSd/X8vI
# DATA 2g1f14HF5pmXvChxAY62W6zFyvJFEFZGzxV5TFfnWlX1YlYaqq4WI4iqSCvmC3RWUA25RVKkS0lrKqKiotItqql70jsHtW3dcsmZ
# DATA kZVDNlmRlkSsslAqSd6lcEmXqi2j3Cg+gu836U/gIuq27alo/Uu4zaRs2VClVMrvCDEuBrWLQrQ+d0zbyawewYKkEhoEmH4W8y+C
# DATA Bc0rOWu9H8RNUmkGPQNy98Tcp6q4vLIXZ0NgCp/0Jvr6tChpQm6y7II5anh8TvHxQoraVVRZctO1y3YQeJumVF2eCrgdb+keyMhE
# DATA r11nNBPIS5T+jjvfsNzZ4Pkku+IlcgzqNLmq02PkJVUZhL2AKp+xwQNAcIJo4WXMjrTMuTsy9jLANnhfLBtE0AlinXHEAADAgEYJ
# DATA UuXO5i0yI3b5bT14Ryz7E5jxE3h3YTIB9UEXJSmsaGpPxzAR49HwqI66/tU1xlh88wpTN0UF7tvPlbos1J2gNU463MJ/2P/NWLzu
# DATA 5qjKAFYHMzdL3LPFppxaGV/utJ4jBfcEtWqRGwdMcPqjw3H/3E/XY3pKSrz66srandqtGv0Ds1WcICpIrob1KmSsxFuT8pVbw8Nb
# DATA VnrflZRdO5w9HsPx2UDXLTRoNQgdpCShFKuNnIaJFIWo3yOL3hc2eTS7ZTPKD+j5vvwto7f8gpJBg6LwC3LV/q3N/FyyBsKDZJ+S
# DATA QqqF9scyDRenFGNYMJDawR8lorzktAaMEUrVMHU2eLM9f771qBWKjnVO70KebJhpl9o/kqCqOyt38jKyUH3zpQddf7pLw2yoKW/4
# DATA UwHDoMehNAfZv91pwyM5OwFX1/qaMMq01leSQjAqwu8DYB7G7zF6XlnNn4Ei/ZeIGSYmYMy0wFh9cZbvFPTCb23qSpOtj82172D2
# DATA vaHknMWmgf/Z4Q796qt/jgASYXJNHF3KXh9zumK5y1qhvzHBazibIDgWuRG4xPbkkwD0lRUCHLyBWvIs0JrTZy02pdGfnrqanqBC
# DATA 1QVbJSo2vcwSHbfVl1dhp80zVPEGqVgF2qyazMyVud4Z8lQ1PHOEm22TowISFnJQKEV/tzamL89w+zyjN3Ul33a6gEt6BJ4l6ssW
# DATA +lz25BMIRzQ9y9CxY4weNZ19Y9SyNi2T1057LRiXBTUa+DUcHY8tLGyqQbhlchw/wtZ1ntEmQ04PYlxfW0bT3zpJxesuyStyKQ1j
# DATA ucRpubRakMCaVup09VaNSiqvHG+LzVPumau7KKdMhbrI6ydfLyojCVmkGNVmIoC7bPqbkS+x/fj0bH4GN9nzLhzxE/CoBqXry+n4
# DATA bFJPf5zulCkFw+kd0ebLWAswhzVF2F0Q5TqZlwElq1g/+oSVNnGMTlelbcho8e4veCOzepxIbPHU+x5TyaGWVgJDMWqHsq/9uB3c
# DATA wM0hXYhcegekD1lghRITU+7F16S6gWK8C+ARPzUpS/9g6Vk992j0aOxjudcD0oZMzhAOlECYSJdmRJMmB8z4vOnxc5wRJGgix5m0
# DATA V1OUocaNlLAX00mNaTZE327Jc0ef8K3eH4P85kWQH3LZl18u4lEeWJQ3/ZsdB+m3zp4UJ71DIS6c+zADnqvWQQMl8uG5Yj5SUDGr
# DATA 4gBNQ/41ydesQJF/nYOQtanHR6P5iSeCeO4IAb/kax0T7jGyuPGML16kLSTnSE7BXs9A4sKz3cAiT7sPdzY39mo/5R87j364Y/7e
# DATA fvrx08ePn/6wwamvXTN8t5u1jvvUgGsVRvQmo6sdtuALsDSa1jG+qON/GvLk8dOH3+9ufupfG3xpJxEozXuObmj9s1OQ17RiatEW
# DATA NComQDAazTBGoTc7Gg474mmMllCIdVzLUYCAhe2SU2m3S7u/28Xd2+1mzkN7NnwJdlxacPwTwLN2t763t7nzpFFzvz95/kx7F/Jz
# DATA /qfOFUBcRO/0sN+r3eqCmoacXiG0w1wuPUGVJRotV9b1dcLeMb4/OOerROJWxeLz7jlw0dPNt8O5chUIAJ0HXJlF93kooR20z6Wl
# DATA QAzPTUApwIXaq4a9TNp7R+Stk3Q7XeBqSvCiGvJMQTP9A4IxATX7kz/+7w/4v9Pe9CeHQIMm519fGyvwv3t37tC/8L/g39u373xw
# DATA zzyT5x98cO/en9RWvokJOEOnfGjyv9D1/9aN5bPZdBkg0JchGKw2OQcOP7q9dPPmzR3QpgHtoO0B+hoEEyQ0HQqZIC0OpIB/BdL0
# DATA y1epMEUo34JaloRfmjud+Y3mUaRYSP36c/MU1DikS5GfiMcGyhfzEzmK+Xs8WyKfKbyUQxHDlvHWZYpMbWNAsc2f2Kb5W6t2gmde
# DATA X32trX0KuY+4D0J8TR9IyQAcAzQnwKSOTmBANesWwJoQq2awV18YtOhkQH7B6GvgPZKAGJqYYDTGEKy8o46KtWEPKhImJJDPhYQs
# DATA aS/lUFHOT3WGLuRps3kfAuiHs94cIr9jP09/BNkT9mWuqRBCqHY6xEAQlvJBI42J0XucwebUfA+hjp6MLl2SpW/Jv3UeNvE7Hjlz
# DATA reFocjY3L+30bo+NWTlUsaOSzbwTTbsMjSO++E1Xitfx7kq3dpCAJmj6QvH2dAYZv1/BcYAtD2hZgzfQxsL5wYZt/fDHjwnxdh0P
# DATA Dh2XYw7oI10nBlG6wWxMhq6H3e4Q1JrdrvSMFfXjz2EjZB42kjM8sOrERrRiX70YhdYMwlxObQ7YC7aAWKiSS6tidSGwaIdt4Yl3
# DATA v3CN3qB3EP2CyQMQBfrzeNp7iZsh6fgazNFzeNZzc0CyK1gg1BmA+bZ1m5qz9Hg6HQMkQyYs13s70NW1D1or8P9WcbAnGGuNZfBH
# DATA u72aXVbp8Q6gGM6F1s2MdocjdHhpezWquLa7+0ltDuppGBkeBiyR6SC+k+MWrSX9RQvKK9iagqw3nFDqEFlp/yvZh+TB+Wnz4/H0
# DATA TW8K3h9NsCWh02zNLad+C3/hOzcDlzx3LnVhhQmSBFKXfocqGb7UAUXR3Z0/fewsEAypztCIIg7tMIOn5gYgMRReOBrBUqt5QT/j
# DATA CQVVq+DoZXHHu3VLz6OXm9Uthr8XpOx+tgGGQAh2+IlgUaCy+aMBXKynRNPc5+7S15sjxGvoL05GrELETPmoHh5ocVnHj4ku4rTw
# DATA mqi7Fr2FJAxcNk+P4yHGD4/mzT1JsOFP1NvmmzdvMPbntGlb5Qw3rsV4Zj23DeAhAI9K526Kccn12wojCU/q9zb3xLK+mlfw9IaN
# DATA Eu+wHbV7cH7QgktbByewg/+xZLtjybcHOhTbw+j6rPY1X9OJIRj76J1FBlKDDiBgLp558vaaMU4qG2WRiRKzgUhFee1BLfx2keUw
# DATA JF4owpneAGkZw6V2+nJQ4KgobFnZWU1PUm7wVzIYWj9IliCSlr4yi7F/nHSNwf4KakYad2ftO43a3ZU1/M9t/M+dS8awlQ17v7aW
# DATA blqb9YCGmA/ywtWPsCEWLQxt5tpxD/RH/TZxjJpxAHeDyHXwZmIh6kl7JYRo8+ZNWS9LJu8PPivwyWhAumSZmHU0IaPzDGSjgVvG
# DATA s6e7e7gryGM2jGrFzsHt7nTCYXLOMKcUKPQGFCiEVwEKsN489/xKZqBQR6eoecvcWAj9Mqi6gQXw2U+g9dbZ/CilFiusbDgbI2Ht
# DATA zbmylqBp1LMfIev99spKe2UlCJrhulrzn6BVKh16aJuTsqZW/qaT7LCcL/miNzMl6mHplutz7vorXYVO/0jZmEdguwU5dIY+8LO/
# DATA OOv1UaYbz3ukPO4gIA+ozNgGZV3j8ebnsXgGJqBrJ3tTGHFUAbrIXQZCGRAPjNIV1afZ/kbzR73mT1aa3+k2Dy5uN27fu4Rvgrj5
# DATA QvmURd7+eMDM+hj8qlB677vMTzWeh2BjQjhY75QC5pZM8A2AaZ/2JiSg8J0IBZSNh3tbP9gkAwjcvODuhA5k2aOt3Y2PHm8+Ijls
# DATA CM6J/Pjx1pOtPX4KKTTQrohPNz99trXDT8cjgGA58auwWWvd3Ikrk02n5nq3cEZGn48A59XoBWqmJjZ3YU8b2A56yKMO2DWJ3LhL
# DATA BRjpcCVvBCXwM7AU9UANfmTK6GVdqd3vcBP4x3dASbT6ne+s3b3zwZ2V73xn1dxaqBT1IFFo0ei2RuS5XZNewN49wxvszC4i+si/
# DATA PCfZLDGyLu5ecMGVYjwIsAzxcwhpPgN8gqmzPdn67A1lG5T8m7tAfWEtH218hv/8cHPz+/jvE8AC/wT/+GxzY0dfVooWagatgTpi
# DATA gDEV0HzNdYv9x3pTPHQE43AQ9Qi5ADWkzfh29K6f67YeC76AnwEwDej14czYgvoYSGod3nH7OJP7ZkseHOjd6h5Th+zudsaOsPGn
# DATA 291Pnj5+hPWfz2rmDKyTPfI1H1fka33RkNsbHKLdD944OuIIFHtXWBpFn9Nqa/SeHw2mY2CgPbA/Y6g3HViB79GkolXbfPuqBxpH
# DATA DP44OuKEEafwu8YN1OSAt7wLLm7mB52wUXvgYDZXo9QMPM+0pxyFMeTjMh0cSAtjC5XEHnCzTT5nPjK3bJEbeo8Evofhku2YueVJ
# DATA x0rdvll3YFW1YzDm01KN0Fo4q5EDttMr6et1aqs6ayB2u2QPPZ+hxxqn8QSBpvYTWNx1kJchMkK6eNo7r0GrI+YFvRPCWakBdhk+
# DATA EdrRe0luyUseK75wbKstXvNmi7dlDSxt38ALrJMz+Dzwq4wzEToaJI+NZWcNiF1zda15e3Vv7Xb77nfg/34UwdZk0tPHuJofYegz
# DATA tCck3Hu3awhH204ses8QC9tC+giKrF3k6wQ/huIq5YZHB7868fs8j4D1MmUSRF98OxIghYKFm6U4F2ufweQ/zyIxbd+83WDY9nDu
# DATA 1Lcqu/OQYIpcC/Is0/kjzxQx7WCYRV1K5bUmrOnrE4xqplkb/5h9FwANtD9+g1HPMzUMV81VyPcENTtH45O2OgsicpHWVUDAWPus
# DATA 3CzMdyB1UbrJhombx1jiuus1+1/Qz+ewcKh3qquhGE2fG+Az84RK6qEGxWczV9RHSjF9M6xP5jPK9OXfF4zCW0rvm1rY/5NH6YnJ
# DATA WHsiWrhco2375tSQQXocl63ZzZrfgumpfxr4GpL7OQOwjx+SbAO3fS6Bv26vVenzM9NXq4/1RFUtpkpQGvxJoioA7XFybp90ylHi
# DATA IeIpikwF0VKle7Y9rsVbWGt2dUZJJfV7EE3FWm0nyyqHuC68N8QjbxFCrlKnGuRN+HO/uXoQ7pPSa8Pqvca9O3hvgObyKgujsQNY
# DATA jWv0fT2ACkYzEe4I1hlLIrrYa1omMF6ejKqgfUcBz2eH8fWtYTmb9bWk/K1yE0PbDDhT9GU036o9tEtTA6EINsucVJTGg7EG2Gcj
# DATA iDoYcP2npLkhDtxD3Dl01kIJRi7kdH9kSjQcnPRJyvSubO7gxGTFpxxETc1oHb9spBhYEec6sERRUO+5Vx5JkjdmXtiKYLYZ+t+i
# DATA VGPeEgR/eN+myadLq8WTT7LvDco9d0NzKFuvLhKZ7VzdMDngmELs6AL0uWe8E3zVxszLTj9jfxhCCbSHJ8nECRD4Um8o5Hiuh8mP
# DATA DohomW65gDRDfrrYaB2CabyrtyGT8NxodeukfcJgWYy8ITPz8uF50+wditPxaAKKZDaAEByw0DDmzAQavMiZPnVwhrWSetlKHcwL
# DATA DwWWBfZgl3kMj8PGZyEuExwtE3s1Iz0zyYto3yHLzv4BZ3Zp0Fw6Hj0+Pp4NlJp8BSCB2QvCr9Rg+i2cq+9yjR2jOeSfBBL2pyTc
# DATA 2Tdcvc/YSMZNA1nRKwbqhbgu/OXn7fZe0OamL+LgGCzoVDiENIWZZapRVZp+cT4wyMdwmSNDNK3QOmsDzcNejQBDa3DvHoILdBBb
# DATA iu7mgni8L705iMOsY5VTzjCNoZmouN+PzthYMhBRjJum8NYZQSdiH2wm8SCodzBCL9d6qh/5Os+FubvgD29FUaagEgQLQEvi9/kQ
# DATA hOLPQ1boTQh2U1XzIFVLkTrFuFOaYfMaOc6v6r0RdS9d6SZVIXdQVHoP0DglOg0K7/BQ/cW/qcktG0iOCxlc25xW2bht7sOlRzGo
# DATA iAFKFKxIp0umgE32Lz2bg29CUYbzInsye8PYLpM2ANfgEG3JUM/hGL1psDYZpCvbSTQOdG188toY/mxZwYhhZPKZQFyS878Bo2vU
# DATA QgCZ4bH6Xg+KXKBH53X1FngB1p9XUanCuOAGX0M7wTleZLwJMNGU4Bj6CjpUV0RWdU22Uwd9JXj8/KRrvR205KuKeRwJ7e/K3Yax
# DATA rR8+393rgumhu/f0+5vbSFx3EDH+CNcFLRJsHq7ZFN1GRdzxqnqysfOjjza2u893N3cwWS9p8ERn2uuD8AQ1WJcelUjYivHp6p5t
# DATA 7O7+8OnOI12d+QT7pCbHOhXIT8syUEKzPIP6skxF7bEQ9YT5U9/p2ra1S7HKE39FmQDxELpcEfMFuvrPKKDcKcCSjGsookSTP0F4
# DATA GseeIaIvkDT0ZQS3oZN/Oh3jes5fdKlCJ/hw/fliNTB/zuXdjYrOC9ajRpS5bYBj9cUEc+9Wm5j6R6yXMow6FLYGWypnIizsO5HV
# DATA sClqoySqd9I7R0NtQ6t2fetLYnLkodN3GjdscyeDuwVey0KrL4cN+avLMp560DB9UrJ/jBdiK9Pyl4FSNJcWU8hWmVfmvYoS0FQy
# DATA lB9b+vvD4+MBQffxjWCdGoVEpVPkJSDxBtyY/PWF2V5k0hU6FjL3mZl8eGj+1HFW7eRwL/MoGNUfhh+TanzHwawLDhyFbuRUHW0q
# DATA 1+XggIcCBYZDACYVKeUWOZ37PTS6R2NDERLN05pdFjJoDdbu2DKfiIx7j5NGf8AT2qhPKEdmuHMvjVIP7UrHIii0axdOyLhE6RBU
# DATA tfAQbrAUbHy2f9MsyE3OqXZm4EawuNHtckYccIiSTxd8hoo6YNvzmTTP3c8vM91FUt6QV6CQDc7AA1W0reE/zM6Lx4XqWkTDnkHa
# DATA +JPhy1dzazfXHBHu6yw8t2o7ZPmouWXw44v60/MuCD1hcEf2CFYPntsIUTbMMxmMj46P+WBjf86BsOKY2akze6hdi8mYP38FhwS7
# DATA 9l3a6TX4ANkc2RfOUWEddushbtCT4vFicKHqjEgfqJgX7TCqsA9IKSoLbh7wNNIvl4GKIFNk3fVFjYgB2kA5lZmQiYN1Y8ZOkMVi
# DATA uu7QS8tprXOpTSCTJi91he5WgQRVIDzwYXUUOapGaJm/N9Otfau24XyT0L4C8u8JOB8aHVPNgvSwBzo5EiOAzehoiMjzBM1fA89z
# DATA cPE95ztgK9mQF6v/7lOcnmZz7TXcS16XMa/io/xQxsvabIyDH+L+Bq/DM1Scm3M+H7v5SAI94Fa3VhDATBCeEI+JU9lW77qp2p2Z
# DATA 0spTLnOLWbe57QMbArZih01kx/BrDzIttfcKmKQZgJzxgyS7FFk4wR4V904wOFGGCovjpgq54e4nG2t37+0+f7JLfi2cTU/CIFpg
# DATA aYGX9UmAVvxq8LY/fInHk9Q8NWIeE07FCr9fALQRmYNIAiZ9vLq5vTwZH9azW0L689znoUyR+8LFZJpuyha6eYCsTnNGXcg+52LG
# DATA rc0rww+xgOM64VosZHRgpkWdNZu/1mtqukmvNKOmwWY2Q+u7iF7Cp0Dy42M67tOhypKwBNdCJIiDrEkeQofaLIQFWE8UV2Qn+U1B
# DATA K/5VqlJLrDmo2gBdXZp4dTFAB+Q5J6HnHVBeJhshKS2GCtC+X0Z36CpTr4u6A+JJk0H+UhHnqZ6ck5mgOLo9+sDchJpyEyr72sSb
# DATA J0PNcaetkpbcvwPio7vgOefkBxM27ia7XVv9jz/7n+6iHyDfN61NMXGns9mRJEJ3YaTsogDWK95FVJQruQ//2e7T7UcEqV54VWGC
# DATA c70bh31qiQzlcWGpkuRL1Nuwl15LmbkUAaDmQRpGtF6ooiPhUNBsXhyUu/qfQ+xqmI3nm4///OD2vbUVP/5zdXX1zuof4z//sPGf
# DATA T8HNczwCYXpO6F7gCffyDIKJamSvWAdz6WBCUU54wICHENgD+aWcOx+o13AgsXgyEpRueJLJToVwyhMGjLBxmXAUR2PzYziRPJfv
# DATA Hhn66mTw1v04mw9P7C+wM9u/baYnG0cK6mskFUtLe+hiWDOZRVFPzDiINFvZ0s7Tp3tGU88AwLZckyAVLWpKvvRo8+ON54/3uk9/
# DATA uL2505Uvs2VAj3EfZUvPt7eCGmdElPryb1EDLQOJli89BGfSnaePu892niKqpF/b2fGbZZ1UstUPa8QlAtQMqGgXfAWvW8uMBfaH
# DATA j7c2t/eu3RVAHqOQwCcbn3axgu5Hn+1t7qJTpAuUsS/xOYjQNIXdvc1PaX6zbP85xFgeLD1S0pxT+tPWF20WrekSgeF2RoM5KMI/
# DATA R/mgJR5BfcxyMTXzvMS5pDqnIMsMyYAt5Zb2JaXnwRLyzA5cGDEb5dImZFLbRbfDjj2Tch5rZRtnmXoFtNvAEy+xSyV1EzlVB2Se
# DATA pf0txnY+WPphD3ndR+eJjsFcmCXd/HjrU5ydfTcT2zgTFOt48ALzQ59gwhnzCJjpIa7oi5EWihl7os+TaEvgCYI06mbpN549w5aC
# DATA hh7Sys4yt0GkS8fZ/oX78tLvC++H2t7DZ+mOSDyuFGOzheuQM/LdijPCUVSZB5/LzhGpTHIke0gIGlIzqeIIUL4R04Rlbn5YknKY
# DATA W6f/6oR05pYiO9CLbrGuppZGtoaTrleSsuoNbUa/JT+kBG/Ww7cnAwIUWqlRGgB6ARZA2jBHEBbiPz6jtL10gwpvaxq8cqMmxY4k
# DATA 5HfrGdYD8zcazLWrUeaZX1Eo5LZym6cTlhaNmVBJA/0hCGPIS3kkILBm3PRbvC4gLOOEPIOHk3sU1Ji1M/YCcKCuw0lmtaBSfWSd
# DATA qOPtp25e5+b9kHMQO2HffA9/37t79/bdvGyOjPaczguKrcpejjVNz07IXzXLwr45r5W6c3IAZcD8aFLrU6ELUxxif4fHpB64eTK+
# DATA SYdgMn+hIziLvrvg2bsERxvYXLULmrPLq9TQn44npqC3zMdAe9gVYojb4YLYKrR4sYSqH3LMQnEef9O9EwV11Ay+Go+NqA9SPATn
# DATA glG5uboCVz80nJ9L39aXLuz0XcK6Hp1OuJYBXEabJvbuxxBBW5vAfXOJi7y+V17o8tJ0Dn9z3xJTC09LJw7e47To+o45crtguOZt
# DATA 6YCxNvg/JOnm2HCSZprlOk2F7EVlzkMSlo2O5xx5xMHf9AFDIA7wAS2NoY0+ETE1tXhVKeyS0noUVTvL/IrUh+E52WGYDaMV7Y34
# DATA uFHK8BrUzdUZSCaIxeBrOkbrHIO/OfmhxDvsBSN/pzpOBJAJQoaqNZoye7c2w2ke0X+P6b+ZsAnVfh5/UVJW8rsdwVX9Deiyx2/q
# DATA GIAsf1tfzQ3iBn07augl+4IDhiOGT5CvJozqIdh+D8dEkFCKx2j+mjArUKODMmMgqeJ5Xt55+alocgk5I+477IHr7QNFYGDawCcZ
# DATA gtdg3vgmM0SnABKKUJ8OXJqt/kaumgHrGSIiIALFtRybBPmuNyUf4T9/Mbvlzj/8eHGBWjGaBFAfALdGrVrrCcj0W4+3tjcLU5+m
# DATA pmZGkx1MekY7Q9A7F86ZKJ3UDkq5rKo4pucTUKXQka1x3iCZKLJwoSeDQehgWkJW7PmMD0bN5Cpradjdok1f9/HnMIVJjT0hFfG3
# DATA gwU6yFQQX3dFvgal8kkP9G0iGK0DwdMsiOuFBR7gje8sZCzMMhyP+qeusZid5fEhZoJCoZh89hYsVoZbI/uQomMvs/TxSS6UbhRm
# DATA 6Xotyhzhn6t3T7kPhthoUGQREMUVDIEFraMbudOX+bZpOWZncHzGwf01KW8CU/oNujuPpz3yYDP3aHBQw7vrBE0THWqKfdUoJhgE
# DATA 0k7Wor3YTIFDB5iHx32HdYh1B1iH2BqPmQVn+9Y6ndkO8kx4JWwYtSvjgKEJ1Ofk3DuB4xlHIkgGSftdYEiDYpIl1pUwmVAJWXM6
# DATA pmTaiO9RJ4yX7qIs3XSroQvThyuNC/fNZRYl0jaZMaaqak8807fCb0vNYFxahgOEB0V1VHI/6i5K3zvXUA8AXkvZEJHnoBiuep0Q
# DATA xCko2BWxongVSZwvt0oMh56jVx3pilqQhQE4QQbP/Bh0eFCY5ponI/KoNM9530evJfQmKEJOl4mvkRBDZD7oosBQgO4SY0LWGsCv
# DATA BeUp5vVPwdlyZW2tbH4gQg2c7WvPP/5hTa2jqVcH93BDJoGqMjQM5j2BujGFuBsh/8Knrd3u1u7O5vfq5ivTVxqNflgw4PC7eIzv
# DATA ME4JwXMDIQstXvw5iWw4Cezp4w0a+2WtQatrQZ7ZojrqJvjP9zvwY5ngmxloHgZ1dYhJns3q320Daci/uw9hThDk1Lh7KQe6IUPK
# DATA S6k8Top0i7I7nI1ORc3C1vpZilgL6eGjGMQGMyfiGhtXoXtBmg/kmXAEGeQdud3ZxORjS6mzssKvMVdHha/IY8ItRRrWyVWrEqs7
# DATA MaJqWxK4SntBOEaVNAZeB+POlZ7Ur2EEhaNI+4gEO0M253tac53KQVTbNoMx65iI312Tj1llOd4FTsFVxWNg1+UmAkjcdiSiROdl
# DATA BAHx/qAAZnyUx7ZpdM/gd/hrzbj6E5OdFCq5JpalOlcTrqWyskumiT+L2cd/PtzSDjTNQex6wgWsa9a0jA/8Y2Oo4Ttiag+Qp12B
# DATA 1aYnaRGrVT4MwPgI+siL6X0RGjMecjMvAhuCPPUMCM9oKcQOVEeG2WsebzQ/brWXD76dGxNC3XFS4K0N9yv/bh6y1nBVqJcL5yie
# DATA nFLWG+4kQx2osf3VgwBVCukTCxbuoxsdoS14wWcKArgtjJjF1awdmNjqBvqQ0RfB6a8+msMBZAvBaz3AKcG0vKLgB9LS6IALoLkp
# DATA m5HQWgcwCfd+G4aRIL8e44B0mAnGdqBmxqS/1MwOjc2Zw1gANybihaPzzLIi+G+uMC/JSKcP7kLmS8MQXiSj8JNGL+DuAaeV4FgT
# DATA +vW1MV47bm8cdmelhUMeXySdLJKu4uoLpmqh9OFH0pNBVV/n7bkgx4folLSXrtyjYI7Rvgkzd3lVoiRGBWvNxPt5Q1xI8cDC7V4k
# DATA mTxXd/d86YoL6TZjpfRZZrsH4lZilkUCg6ToozPIGEX5fhnP07ir+uoNeGfcBbwMZRzCytqq3iHEQ57B9DIsRKsltj5WMM1nJUz7
# DATA 2DAk6RF91cZpnr+6VDgrNuE7AavcmqInOiAM1ZUWa5azluigJHyLkPw6rrbWScC8ZZ4xM+r2eP4x+tskHOoj0BSBgyJ+/3j7+3Vs
# DATA x/L6BQQ6mgIRsmAWbD8vNTgKyVg2PNXNDJ0OVNJN3WLqHtpeibCBhufoxHpdt+KGiRSrx61RbInuEgebeJXYufnB3qd5nm42rMKT
# DATA oR5t7fhzmq6Eo+CDiuqRNObVhNNlHhCVwpGt6qciXPnOL3l+5XUlzqsXJ7XCclxxaoOzStC2fFYZZCDokHdgowOe4APpZDnUgKTC
# DATA ebr9+LMwGY77vf0Rpq7x6FPJuQlhZcty6EwPU4plObz4DZ1a4iz4n9G4npfL34Urro5CLbnzq+6OBHJctR0REDuFTW0l7zoH4nso
# DATA xhLYj0Xzys0/1DvRghMHPZCFoqtFnzyK4bY8P25+6OBGZXMdQXpccH8Z6dSWpZzFsWTNQWJxTLog8bmmGYeiaPbOjI7PlNsnj2fg
# DATA 3x5uEvIOSkGPfCN6qyGgpZEcYQCtK1tREI03q3swkXAxOPeWdZZYVzsYw1GpZy0/52U0ifSFnkX+Sq7ax2OUkc3FfCbMO9HmdGCD
# DATA aum3t9imRCgegCAT4vqSlkIgtAqsAIz0chUDgOX+zgTgZdHwu0UW0Hpqw6E7Z3rDyZnyiCk5fy4z2tHABA+t3rv94R0HzoCfReJ+
# DATA SMuwc5PecDqjrOKzFLixQvQXiKSGQcQZUQhjvC0FLImrqLATFQIKm5RpXBwdHGpfGeIKAZY8+LEI4Moiig78fNDsdTc+xIwbXRp6
# DATA F71mOvSnd8Q1WNKckq0SYFKVXaFGEbqrwSPZFORswKJ/Hf+edjHxmduvZJy3z8uaZUEf0uB9DjtR/ORmkBuQvua8owKc8YaTMaAp
# DATA z9t+dKhVJ1pOMo52pUMRyb1JDjb5khIvPRMEb1oKLacWd6h/pETCn9FmzTI9g0ZFQbWYFKgHucWUmvcgcEZQQNWISD2La36d+d3h
# DATA 6qT20hmO9460S36VedoEk+0zltzBvsOUW2ncW7vMwm6XbzsZtvkmWPT3sOCsXDmiKGWudpm9CjL4Q1rlPUEiEcbGYWGKc4SuQYxi
# DATA FktzVmfnkTiuwaNqIqqBO7aNFopCvM1SSQdMeBaE/SgdGKcqKIxAL9KVqFLAssjTkouyfoue1THyAVjVTMfJmU6wTqp6B02H6sjn
# DATA qXo6JrcJdAl/7rfXCE1rPwsiNQ7Be+vFSByFas3B2YsRYTV5tBQ3IleDKjpCtEX5BAFjB0e1zG5WWwbHxSVQM5An8ojyWJITiyHa
# DATA eKvp2Pr277YN0qK3IQgnhiwSGH8hykP53FUNr5iWcSH8rymEiowZeIWwW/UE4vsh0S8FbYP6E9J9ZOt/+tP7D+p5FtSGJhYIm52g
# DATA HyS1CtVjHUEpbGVA0N/ka+vdVNE/q07FBLSKhiJ2kvDUSzcOvp1JMp/k5bDgf/SBt2zfEnTLf0JaDEb4wd//tfe7av3YYYDyqeOU
# DATA gf8hDug+JhkhpYZ5ZivO6blAWcqzWXjTLNwmwVaRg+5I3NV2mjlGILto0Oe6pVhwgQCEUfiLfHHhAR6bI/aGDFDgXDZi815yD8Of
# DATA zbut1dXWSvBkrWXCMC81kJnMCArprJXgB/srB1i96bJ6sXog4OJAL7IkEXozRbF4SuiZYUwIudNtZcR16oYIg/qua8JBCM3FJiW3
# DATA 08NPHYySdKaNQ5D2ciI5pnHBfzPDu1/TJeHmt3ZFKsETaaJoa+YI7etq22EbtrvyuQEONtOK5+/IJmsOp7RKv1BG5PRRFPPbxN8S
# DATA 5m9mF/9tokoA2RzPI5CheWFR8salsgZO00Cdw4LaeZDeyghBv/u21onmmLfDqyG5MWKR+3pR2j6KI00nFaOtxyNj3Rd++m002npr
# DATA qjalLUKbkz7d92oMERK5fEe6mLYi2IGba55XY56ucNUuebHUgKvNHLrcWzzgyQF0JEt9HoigaSbNdi3LZT6KYD3Eo0jXbgebC/yC
# DATA B10nUsxT8kOe+t3ifsBzCmC0+cLNQcRVMvudFibSetABN3cZLRrbMJX213dLAD92CH/rd13lqVuAJTte6aRZJyoVXyBCcFxYsO+d
# DATA cWiElbps4wgKS5xZ5QKwFcexl2n4XcyjwHjNL5MNIa6x3IjsLSKM4EyEFtmwomhektf7a3cFPLsBbAqu4sO5iy8yHcrEyPSMfDBM
# DATA Zhid2ds4kvDVzCseAWrrGxL7zxDOq+En4mXywDmZeKqdSc7xF4E/ifla+bDg6rkKF5mcVY4XnOeaNwZPh1kc+cVNcYYsU8gA2dte
# DATA km4/URBVupGCfsEWNivlsAjZwyE5iKIxpFJEUbMsRAtJ4q0kS4FodcBW9RHCdtddh8YMypQtJeuspyrNSo8/cY8CCdbf7raPghci
# DATA Z1kdIuomn/gr0p0/2LwVbgG9xDZ1HvEJ1lDMjkAwMRqppbiX6anzKRPF+6+jUVvIBnqWAL6Sv70CPSybrWeG6yhPbBORCiZvRNuw
# DATA KnKG+FEP0NEz1A7oyPIGeg8ZDcGEIfM6viZYMRvqAfYVGW+eexoqH9/b9dWqsobzAh8Dmyp4TAZu7H1dFou4YawI42DMQ7iJhL0z
# DATA uVDhht3wSI4dHVEMxDalmekkXGFNUcANHVHesFwMCvSDlbN+jyOaw+tiRLJgxuuL3DnzvFTgoyW2OXXEi15cfNS2tiM2gg1+t2yy
# DATA Z/aHCgU0ixWO8TJJYHewmXyMAbWdrIQ5FPS2tHOJx/ckTwylOd87mvCpIND8yKPWUn/TrU7Nj2av5qKRglwLFi8coVs+Fyqf55Wg
# DATA 2IKl4zj81NoZKkvlS9fMOCagn1e4ND4URWJt5LurLI5HsOKlCZ3hQk2zj2HIG7Tr+l/PCvwICzx2soUKmePsCl49C2uLt5S47cnO
# DATA Snv/xHvWDLgTTUKVDRmuaz1ymROfqJTHXJFj3zW3cOBimNjDPNvLi7eyNUHxeA2i3yxki4AIWsgSDc9sKFZYgZ8umfC1MGmf4jrR
# DATA TUEaipr0DJTWWo73HjFKQkT6kNgcgqW0UP9ICGJ1+mnABVt9nXAK/TuA8US1Sl3aVTntoDsdnPTOm553bRO9a1sIqJuxD1XLx5TU
# DATA zrM16YT19V7kGoU+pMYTttgzS4A0QlAN+bM+nLgMqBjfmrUykgbgBxlQJywJDCeRK1dK/Vnkw+VqoyuI6Qf6monW6w65fkzwT9JE
# DATA cQmVnrXFEbj5ommhVYDRig36WJblYji5bGEg6lKc5Noj6VS8AVmcv3NPD9kKbuDgaABwXows6M0z0KQx8M0MlS3QUK15XA584/fL
# DATA w5+IUD7CCQOqdi9A+zDOjUjipyWhw+DZTdHDPxUchjyCd3AhV7Dql7WYAUD1LvT4zp3bEnNcE8ND7eb0qAlAK0cQjN0MamtC8Zse
# DATA 5UbDNtDm173psEerUV8Y9wzbRLoq83JZ8/tTxrOOs6O5UB1KiSR+EpwstXQksFJx9ymjbNftJTxF5jot2928DG/iHvnAaLZMYBqQ
# DATA NuXgeE8GVpO4PGzSTVhic9xhhemEpO/S4+T1sNMJlsNLMaWb9Q9hOAmeUWqY9LSj86W5M3XEqyiOfJ61EOcAmOI+V0JHKJZcS3qa
# DATA YLDoPAaJVpCPokc/0w/i9sQX7B5r484KtVSzVzDJR4ziAKDPBuA4u8L14hjEBWySeWOZwZX7A9vQBPOOhhH5QgYX+tpwOeaFBBym
# DATA 3LhoVqUn+D5XmUbxs4LrpC+iIAJZLRROigzarwYnE8/g77kMOfuP6b2UL1J21Pm9b2lM4gK+GH0NwIBIDLBwtMtulkPrQWfIusGD
# DATA S1ZwBfA9r7Y8dXBkqQqmueI9mDtbYY2TbSpvMB88qUjIW1r6pwGeohZSTwCvzghJgmt4fDSan7ADBLzsisuuaR+fZbFrmy1qc+/E
# DATA zru2jHjwPtzZ3NgzDrs7j364s8iZF60o94wVxQ8aCZxvXft/aM9b3w36qi64OGWImG1mTvtr0jq1jmkFtX8yP8f56m5+6oqfo6Nd
# DATA GqICUS/QTulNW1rH1+XwFROqMvM9rczTpCX7GnGuxWA/Eo1lDo4KQwfXVmxpiAFxlsgEV5SGkYpSPS6NcL6FH2q5C64aNnyIpwwo
# DATA Pger1VPmtw7nAHR3us7KdbzVjK90mZvatc16ZcB3Ws+mlK/WurgUvQqvr1dxJbyCRl6sqgDwpBwzYy18LGasu9CWz4dAbGNvVA8i
# DATA qdsov7zjrT9c4zyetKLzFPq6rddEk7MfDW0cWx3sEHCnct8O8qSvA33ccOlPqtuPw83aD50sdIKD0POjXDfi3OdT/GnR5infQCV7
# DATA pGwiS/fCO05i8UQWT2aiF0WsP9yVBfPth5/OXHhTTKkrY7FdjzxLT0i9VBQFC0hYjHF8ND8hyjycGXC6Jgh0pFxcjH6shDMFiJhl
# DATA 1zmoWu+FzuMt1G2C7/qsrjlkimMUBuEmhtmD5keAQElphPzGXUAZ+rAt0tU1gg4ls/+47CDTU1KjLSWS+gjEf0FGFZ2rqkXY3eZG
# DATA X6dfrc3tp2CVaNTsr73NJ8/2PrMPNj/d2t0rS5NTTCr5AASGWV5AIPccUW59axi6ziYCMGmifAoqoIyIA2iisDULb1jUENbRMwNw
# DATA J18eREBW/PiK+LV/AMQraBIvABHIBl1LPDyiUtMEF4+wNkjKDl5pYXsBBBGLzLzIYRZRqpUzn7rkpkHeU+vA/Xo4Ppt1E/EkyduX
# DATA hp0gbW+6lJ0c0jRKoI23WwjJQjdeZMFStjD50jM0e6+WFNCSw3iLuKL/Gjzp0Fad6k1gtPanzPh7pT50jl+YzkhFK9DBqPZRzbhp
# DATA 8TfeqFEzFwm3gV+alRzTrcFrchbIixGVzdMloyGekekihULtz807IqoiuyBbT6RzaNSSAWJI7w8iewxV46NNFGM5VjhmCpFlTAGD
# DATA FxwZT7WGyGc6itKBmsX9Mx6ynFPHGVsjnKMQL8Lb+KH2JawtDe/kVRHiMiTmnnZct0vOGF2fFESy6oWYldvW3On8U9o1DWjmn/m2
# DATA 3yt47Y5F2xMr7Q5u2114mUZbI+nOO/T+fIkd3DvtBwlldHj0O/p8MrRdfM4Ch4k82XRQ6CA6s3GRguXyzgVR8z4Ad4tZNQ8XmXW+
# DATA Vrt7HWEsLsm+OO8ikzJIt46YSCBsRDJcsO2V/BYpf3y9iDWzEPxvi0I/UzhwcupK80pWFnfLTfkKH0V3MbwS6UkzG0YgmPWGLUT3
# DATA Du0fMPx9IqbFAyy9jSxa8ASxr7rjCj7VIHZe+jrKVHetHHb0PsiHxkEWXhI3kot50LTvZPwgbhOGjFGIZULC+k0miKRYQ3/3pnjB
# DATA 83fIVLOGirWwP0hLSQFvw7lqxALsHZR0uymNlhYhQtmcsOdgnNtuZeHHTUNW0zniXFUk6pfVBoQ87Ahms0sXHo7IxhJ9UNZApC8s
# DATA mjYv0NTkt+OyqSR3lI7ORPZ07ILGWiISnjjVOF1uikI1Pdg5vC60izOyZTsiIAaZRBL90jtRZ+7le5cO3KYvlXjpy1ER4pOEGrkL
# DATA WzyksC/BMdAoKF6sc9ATm6mdw4crNEZRbt6BlHPqBxDFa0iF2CnV74MXusDfleppF2nwFmvx3osmL6FHM9u75V1PCm4lcbBI/o4u
# DATA if7cCX4ehQ4eFwZSkKRFLREbW7EVOiNEesuYduRnSidYvmMDyuswmEovwWlE7NDuiNktAPAdo6Ogx01eVAWb9Ho87M/INrZM9nJw
# DATA 4EO95dF0PHP5HKazVqHq4htQJ5hmr6zsuHbfcD6UtdUz2Fa1uHoW1gADCSsqQtXXtkiBsEtbIRM7iYWHtEPvPoOQoHxq4UjqqQ0s
# DATA DNBow45NcWe4wsh4d4W0h440eo4JRefBIv9G58jX5NnP7COl1/N6HGBGLzhYaeJ5Jd1USFpxRkI6VwrZYVUsISNUehaK4PIomGh7
# DATA SwlguwpNNj67105RqCsrt0KrWcKCGqO9GBM70Cj4ruSNdKRcCTJlsrxz9/WKtSbjidNfNWpOqiy4TbLQFXi75wm8z6teopN7mcT0
# DATA YAerBBHRUfOPFOki43MVb+iqPOf9naJCw4mjKeE2eC+DXQy2WTTXhdFRyY4UK37zCvaYArrGV8P3TdAqbPBGLaXsLdu8JCYX3T+D
# DATA HaUzdUW8zVZRIQe3pN3+g+R/xq3yNeV+Xpj/GfKz3lu5G+R/Xln74M4f8z9/E/8LkzKb37P51fIzH6HWYZbM1gxBpJiI2f6cn55c
# DATA MW8zaNwha+ozRPwpSOM8OALRYZZM3XxuH5+BEA4H8eHG3sbjp9/rPtvY+8SIFU6Z74znmT0bXRAzeifjl+ztiU59pg6TbHhNMg3r
# DATA hMNPNra3Pt7c3XMZidGlmF6hsfvxBj+9x48o+tLkKL53J85njElhVO1kIN/a/p79Bt77L8yH9+4kOmdLPdp8RtPw4dLuHvSou73x
# DATA hFxuWzYJExPhpT97+nxne+NxokBTZTCUwiT6J6piB9KdzYebW8/2bAFX0yFEY51NpJKnjx91d/eef4SWyez+DVBNUg443EAP7uN/
# DATA wTg0etm5ORjdfHAfUw4QahEgA3RuEigoPKVwvAcSbXJ/mX/en5gneEVwvsj3lycP7i9T9RhLsvUIPBS2Pt7a3OFAJYhomAyRyxCY
# DATA m0FyIyC3Ox9cvvgRbI1PNj9NlD2mLAD37nCZvaff39wuLHV7jUuBEWJze3fr6fYu2ZBa2CuKLTqazejfH/M/s9cv6d/527k8Jlkt
# DATA a72V8pB0GY7q8BgYcHYJu//opAf35F2YbL5WuhumVRjPTDBbNwaODEEjFwJGloNFigrP9iZ79PzZ462HuBH/bPfpdvf7m595xpE0
# DATA NKQPCyl9x5lgDNp20m6otCqMGHl4Po8cdgSaMwk4GwTaVUCg7CoIShHk6hrrTmRsHPmjgXq6Mzg6o8AUXqeEz000j1vbP9h4vPWI
# DATA ZhHucURZ6RszPUTiAvzUALXDZYvOvWwvCLYhKKvwa/VDUmpkL15QgBq9KOnY8+3djY83uxu7u5t7RIKz3ENz14ReJ+hDST8N6o4X
# DATA VEbZvWHwXQ3EiIV5R5yRuyE0GgbYp6AaN5o/MmiN9s9uiw76d+4SYmNvOk8CueELnIQLDg4CtPlLjkmczhW0XitLfhx0A6KZgNX+
# DATA dDId/bR39vano7OTnwK92F+Fbv30ZDKnP3Io9KLVupV/V3pF+Ua3YjH9WHrhg9/nNmBydgZxGW9h+4InFMyq3N4dEcqvsaIJlFww
# DATA L5Gce+V95y2r7D1Ajrl7u8IRePT0ycbWdioVmSVmVGNrinnRJ7Q+sFp82If9UQ9+mrMPgWzDIfyWiSoCrbzKCTXd02dUo0JK7nMe
# DATA roHKKUEYhS2hWdO91UvzhnYJsDptmSgO8sPJxrKOdJskL60sz/OrTnySRqNCM0Li9vzg3kOKB7PJ8dZla2rBTns1nlbY1wyL4bb1
# DATA f+opH3A64C7cmwPZxBdoUJ2z+IvPhocwlTNSDqBS+u2dlZUFLJsmaPezJ5Dh+Pu+L286I0N59oQFjelF2dh+COL10x2/0Toorcnl
# DATA FS/ZhBLK9oniJpOei6W5JspySFSZrR/ubJHPV8EQ3Lx11LwpT98ZueS8+2xSZ8D3tgsfbj6Efnx25Y6QG8L1k1lU7iHU9/zxxg5d
# DATA dwrzUXTZOsMUhYI/qO1U2hhNe5waNjrc9mhLvOwtfcQP8ijXtjvLaQ0kKH0+H7gsIC5pCYEE3r3rddv9WXysiKK5ViOyRo3SWFVT
# DATA bsCpOfR7yOPGThROKdmKujwpLuEB/w78DqeFTkM0scq65g879g6CY+5Wm0685K3mrsKb7nG/wy1GSmM3kIT7e1HuEWkkkYDEHp/Y
# DATA pFbSj1I9MpreOBu1Du/zJ6XUras0vs/tCn0CZAOE2VyKD47yQeJc7J1gdgyjGaMDo5sWZi/R64+2tjeABOHLlA2yq7LAUHO5yscC
# DATA stugd5rAHLdhoVyiYlYWA/utiJd75Md8uueL8q2EdI30O4+3nmztxRlWpLdFOVZ6x/PBdOHoUplYyHPf9Xk4GjeCIejfpxje0x0x
# DATA LHmdWrVf2V/8kf1pvykRrmj8Dz/Z2P7e5qM4uUtB3LJHYtrBJrYJ4z0zvBEGblhhoO0HxfpWYWWATG/o8uO+VE4/mDibzRvfR1K3
# DATA NMw3SmLs/mo7gN41+VpcG3gBpMot3UnFQpdShSQVpJZSomtpzLVRtFxTkipKK3IVYYqX2HXuyiHQEc0RJsOeEu+R/ZVkvFLt5ouj
# DATA twro89UMiAu3R2z300fYn2/1JsFO+ZxFfDPJxWVNUMtmdPL1lHpv0jvHMsitGGROqfy92OdIl1+eMqzKvZ4pm9T5ZGt3F7Ts8e3e
# DATA 665AvXVMv0NVo8OceTHlnA8+/s90AMobVKSbZlHrh78jFkcNaaAP/tbqWaSAnwaCE7/SCwL5kafI/xZwOaMJ8ObkEfyr8zJA8Wnv
# DATA hNJTYxuEAy/dstkjBEEKUWQYMx4MVOx/Wpfv5VxmA9DlZHkJFrGrpoVAmg2qChDi8DWjE1N8XVCs5aeVAm77HoaO/E3GIqPoYvfD
# DATA toMcvZNpHT9k3GP+7D30ZdpD1xis2Oq+tKI7ra7ePR/Ne2+TWmrgwzCNV1dYJ/qY0IyRYqz3JheMDe8IVz2bWvASoYuNBlhxgWqS
# DATA NfuUJYpOBfgUsHB1A600M/DMP+0ZF/UZK39pN2GhffP+IIzY9N8GB6vSTBkRavxmJuaKfenDQcFIsKhC5PaU+/iOdPuerfKaXUoY
# DATA jKB+ultDMz4QUdzHYLLhicz1sE+RdGjQ41ACG8VACJMYfE3zH3GtuI19rOzAVzg7459WspqyVMz+chrSVHtGXRu0iUasIGOUPG2x
# DATA GtpCnZvnuNlPe2+Hp2enRUledEaXIJmLTLjUZM12pkLUY9btdK6uoGtQPZjV2/dW8oM8vwax0THrgl9Js8fLVIYcL6AGdhPg69tm
# DATA n3KIvdmozoJ+lR7SB15M/UmfUApxu8WZYrwgKcZoSoZJsX3Nh6o0I4SHLYDEG2BTGCU5Mo3K+NTwpTG3UbIXb1dWSMFt+iG7RH6G
# DATA xDtfgEJ09QkyeJQXF6zfv7z0umMEexqlsnmRATuvKtNz1V0gPA83PwE/APCyR0BZMEgFPeGZw7CVejCvvlI4o7Qi3Atj3uKtiJN6
# DATA Z+VO+lWSelxkPfA3nlubPP1aVg1cgkcyJo8akEuEbNNKms6dzX/2HC6Xj0BS/d7mrhMfPcyhmezOAIoCvdgQMpzMoSQv2+BaL9GR
# DATA e2LuI6PA7Erb1ig52Zrg6sSbdCurNBoUt2HdHj/eQiNibMi3FPSACUKhoSiQ9U0O1gsgYW1L1QxRY/+9Ev4AiJyKCwW3CRb04Dwf
# DATA OHUYeRUyMyL7ZeQLgRPWNkfASevqiDTIbcXgeHI1jdpfnI3n4gWcW9IQHRoX4D9QeJIldEngnjWJNVQqtymrcK9Ya+pisuG74YtB
# DATA 0MwV8+ez07IKy7+/hhy3s7mNdEGLcam9w8tHflx23mEuYInmRn/Nj1H+E/u0LLOWqYJtYrE4pCZDOHyZJmG++v42BA0xZTWSld95
# DATA td8g85JUf2C3njWdno+OtCJM6bo6CV1XNR3FN6b+jjQXpEjCIaUUDkn9dpnSRkcMs8geKW2uoM3+4Y4erBdGs/npw8dfu5pbVD8Y
# DATA flOg7BblLw+bLiThq+OTs9krHyqrbLv4FohAtxyqouzaRTpoWQ6mBX3P7UN2e11FFYjfByQGA27UJVeLjqTYQIrWRVglyfg4G8CO
# DATA 6sGSzzp1gLuHqWlnucm3lUc3WOkHfHA6PJKp1Z0p2AV4+sbT3vS8xtZP7Ryq3B9p2psIPYwepi38zx1gJK8Gb8XQwutia2uEM5JQ
# DATA BZdo8aof5QUqR1k7w65U/+K03+no/NTXQiYUxZhNj7oeHYBDCSrfAtLgKFtLv4pogBBfbrPA2CrYA7ac3QnyImlI8Cb8/Zk2LVBk
# DATA qUlTdUxmL60ChZOG90ibTVriVXkUHKIWZbTHx8UZ7a0dBAy/cIdUOQbm4znp5zjAFAFpJYWhNAS3QpWeUN63/RvVFIPfJ0RypQBF
# DATA L+XBhjdl/cAojyV59poKZMxbQa6/8MAU8j/+7mvlgPB2OhwI05mRsX6qeBtlfFe/wlxGMrJ46FJvO+kTiC9JYC4spRVuvDEow2nC
# DATA BR0VWbTED2qxh3m70OMsLdzt7WzGptHwTGEuARo2BAzRSGiB0kNgexWXIosVfAlefCYseJaC4tAJEebD1wPDBszv7nxcFzxVjOuC
# DATA vVfPiyaw3P2IFvNdvLKKLEBprBU3MFpRm7Qlc2HFDTvqvPh7c5TN9yJx0S5Ac3X6y2Kklwr2qwLjogJcDgIgmky/2qUuj9fchI46
# DATA frvjdaWwdH/4EjzxYSNJVAxkh+2t3b1XL67/63CsSKLsvIOzRep/V3DAKFjb9+iUccNfHvKBMA/Al4GOoOcTob+An3l7ocdsFReH
# DATA 4nPoEgP7PS/9jBmu/XhxHw8FJkA7l5zCfRexIe81XE35YgdhWR+qsV0p4/i7TJA7Oq2zCfqw1anhxR+5mW2yzrjCd6zwshO0+jUv
# DATA fjVXnoKOfuOePO9z9BH7IWRBx3ni4cgegKsV/1XXgbxJNUGh2HQFpweRkAOSbS9xRt0m4lGe6/5ZfQ0h3fgKG+vFrjFUPd/2FGhJ
# DATA IK57pkvtuxfHIOa+oongXqFX0jfWG0h3U+9sv+vXtIp+Djpy0sqKVosUs6TWcjY7fA13m9h2dz07qntMjR9IengPK4KACsLmEkPc
# DATA dx2vYi0MP4mCfqy2kQrKRBzQrPmPEoYhLiDKXTf30RCsrcz7IGEzK2yDViMYL8Q5xgOlcpUCQzhiYM+pPp0WW+Sj4ajmdTg2sqUM
# DATA bAl7PVVX2nkqcSWjpu55BadFZDgDdOOdnIzPEVctpYF0b+EuY6NnPQmYMixNKRg2sYGbr1dNAjRfkaR1oVxF5OO0SeQniCyJo1UC
# DATA 1+ABJpik+mjL8t9XtS7iULMo4OXZYEp4keJLUgAynmY7Hz3f/Sz2GfFu9Vq21WhIZUJ1QkeXmiGtjYBcPgnsTI5FP529PprOo7f8
# DATA mMKkQWbxXb/51WPYGR89xnQ4q1U0dBG8lne1qJJEBuZF/d7+KFqsciT4qyzS9TPVdKEvBN0OFqhjjIIcvnw19xktAAG0kBIDrTn1
# DATA Ul0Bgz17m8Uclo4eg2sND0ULzDAHrYePHj+WPB9nAIFIcAcKzOf4bCQoIHZLSRUMcQkbpDdf8xB7oJP2q6JUnq5DpmgLcBuoR6iN
# DATA k74ddQm10v5C54/uRD1Y8PoM3h/4rSB6C0bed7xKYv0ozj3dD/GPrtH1mre8Jvia/uomlKimxbpXAQnGotLHF5wBtOFV45eiN6bY
# DATA GiXJWylM4S6Y7H01Plg1XlRn6KMCGNprMxbsfrZr0xUQTbO/nj6DiKXd58+eXZasIR8MOTz1I3J3Rc0f8FH7xJlQKP0EO0iigmUG
# DATA AX8EfeVpr817txMNc7HlA7WwepPSDKd9MzZRvbKxByZ91rXsqszclQ9Z4owsPFyFp2fhCUqOZmPv6ZOth11jTAZ+232+vfGDja3H
# DATA 6E6ufYK+keNW9chFx46XnRUz9Gd09PSGwWLqd7fAcGSPYlClPmbiFCznLK7UL633mnyyGkK6upDWsuMYr+rCY2SBngoZNNmySKhM
# DATA HbOlmMVebz+xeUtmThsFgtMo9qQbxi26Fa5T15jLg08syWAsFcLqU+Klb/i0LixMKBToQhJGkU0NrjLTS8Dr4tZmGf5thVK8znn0
# DATA xrTXUZWQLyU/R7E/rHwmhgVT2nmPyPuKIdwfbTz8/vNnBNZaFpLO2ZsiYT2tAhgjcCRa6oDcoecZOV+pbyNLdFI1AP7G5ppdcEfw
# DATA bgcOpydwGym7+ce5GFSubJfVxSZocM5PRwOQtLwN1JtCPNBr6zwT6x+kAPRVI/2UaCTeg07BddCqEBqCIvdN6xIExShSKcil3nWU
# DATA aoh3XBFOSTlEhn+tlUPsOV3t64t6rI4wE0JTdhDlWq4ntQNSerF6QArmeXUNAZ/YTEsybme5U+BdkjmMIdyGunDB4UiWzhOpS+yG
# DATA DWgBRg3o003krvcmJp8ktjglj0zMIqlLyJevVI2bUPwhUOG52IaU5oLDK6foVjPwDrviIuA3N/58ACIk2FwbkJvqjUArNoRFaeQO
# DATA sw4p0rbkkiwUdJ0Du1XTnpinWIRDUe4PXuOcqm/8l5VupTzHpA/7bBfc85QMaLaH1wRslrpCL0MXIJoi5dYQRNNLNRTtv7LiR/YU
# DATA raRS46S3tA1YSZb0abDVWlsi2q6tGjraLqVnjUj40sSsnaBkhhK3acvEn/Peb9fe5Shd5qHvkOFPZp+xs4zHQ7M3b95wCBtuQiBb
# DATA 6Z2KBeDF1eKYhSEG80v7Av6WIyTykqTzQbFB73ZMlXHSl2kDeWrwBv7GA+dNIZbZfQ8zGNRqFkXOdsaHGx/QH5c6BsvuJuLNxo03
# DATA QD68VVtbNIP2C21tN/563sppGEJ27kwCO7FMBCqkIbg9FtAzTw8qNwjlMTs4xM0fSl+0c3SWp5dREc85kEqkKIPKEVaFokRNJ7WP
# DATA PkUlvs27X0aTewkb+JXpCKlJoIZESLEkv+RyDTM1of6xWgc6mNbwjXpDM1TSuFXtSRUNnvU8EfnMNyKf0ejoRVnkhtt/UYLO2SyZ
# DATA UmfRVuJqfgwnZES+coV7VqskpXhs/jMvrm0BlAoaBcfx3cVuJmc+HROqJQSroeiTlcQdOXl/MnkFsx11NhBSCYcztmJx0Twtu6vB
# DATA HhhsfL0LUpJ7fIlOSdMVBfo0sl8o4eMqHDRq9gcvQkLkT84WLl4FgZ6KFV4ieJEr3yKkuG01GXcVAN45KqnRUzMzblPnVW4cezsb
# DATA oDF4uOeilQxEecog7i41JJUW3p78q4NUxKrPKnzD35hLVxFGE58qtuNERMdZFnI9iE0HUZYiJNU+iPK3e4sugOx88cRzYyp5x3Xp
# DATA VlGPLLqIQNA66bA67yRDiZ3oteFO2KbH9xry2y1/bgyTmKkKy1t/EsqukJ7O6Bpqum/vk+68u7Q8J7RZ3LzTG5qZjunAQrU/z6sv
# DATA 6nL6T0V0lsoEkTJdkt4dnhhwBRWB1NW3c28lG6tgLSROSg8MxiMKBvOPlv/pkm8Uj8fFteTlm/6Kt313xl4OPDnOLC/OOifikolI
# DATA 2kHsjUhGqm9D6T5eo59ObPRbadTCAxCK0uljgveNYJTyQbCri8futmXiek1ddY0mZFySbxPCqOppiLpXKI5Gpnpu39bpb9wrdFJR
# DATA oEZ8HkpoUSN5ZGjMNO96uy2YeLVEJRqeqwwlMQBNAqmD1biK2GYePv3B5s5nGFL+MaCN72V5Gd2yw118vOJhxSsZLw7bOgtIlj3t
# DATA tk+Ua0k+XkgtSwf8TfJGKXDDMhw/iXMxF6uEPpvgTYtTCZooMCdLlB5R0Ua40qL+zAuFH22so/kNWzI9kOuathCGSyGXvgu5g4jS
# DATA yLDP1N51+h1IXg0pJKe0JeFDc04CvY/1VGxbgc36Li4QRi7NLRkuyfMhwBhRtLU5rZ4bjjwsjkOzLhnpqK+rxDlbncNVQp1NB99T
# DATA rJenpjExFlcP72Lzh2UQAhmALlepwC3IN0xBJiNMmSQlUvnB0M5PRYuzHAeLEn7p0BU1wAZeG+Omy72vIweZIHSLm6saupUKH3lH
# DATA GOwYwPgB2wS9yJIb7G5rcpfkFQcaafO8BUfpSc1vFBgl+i1LFkuqSoWEVeuRZ2gu6pg3dlLqmV+RMs72thED7eXvOoJUuHCVOIAy
# DATA H0MEZYO8MSlfXh/Oz+gMQqbq2xaXCiZDlJR5XKEK0RVmgG/OZmi3sZ1DHRvLqGhAkPh5FdjHjCNhDXl/7CBkOPLMci7NMiRjq+Bz
# DATA qBtUiNXRySDLEDyk+BCKOTfgAOqipk2QpageGD2OCkepytImTICXcIU3nXBqMfuIvQC4a/bGnQwIsKgjlfVRCAcEiltjWHJr5jns
# DATA eAY3dzacKifhYi6XMVe6qurahX9H2muYlZTi2gtB5+l2cS5SG/4OJQNbqEyq0IQpeT6plL7Kd4o9oyLbEOMtYo+VKOfdRJaUvTps
# DATA lWWRIvd/EwAF+PJ8RatirLKdMt+FlxU1yUnqXYFkMMJGRDHs3SsZzqXJhe2dHzDj0wRVSD0/0GRCFZFnB5dhrIfeUNfeQNU20ZXU
# DATA jgk+kLpmJEaRVqEWi83VO8/ausT+ZSmLpwjfonL4wmugKPQNsvh698BGta9spF+J8NAIP7dvvPC/wg6UbpXUPR+fCYqTNxnXmeoS
# DATA 0ChG7h4Pj9iNeNiHD4fHQ4jsQVOO+iloUqb79cWbxGF3omSKT1R1nU7Mx3OnyJwNToxev16R3wf0hvm/pGJs8RDrMlKGN7Mss6NY
# DATA Jn1l3ng3d9OjJLTWleG1NPikh7Fl2lEYWy62HywnUD7E9Yns/wkOW+oFEMqwoZuQKInilCD+Z1dFpQSHfLjzUAA49nu5FuFlCCvj
# DATA ghZSv7ADGt6IPrE9CT1fHQTXnTv+AATCw+HWXcjob2kUIAEsBMLLacVfQr6ulyfjw3p2C9xqLxuI/Nc56Z0e9ntUrB1mgGuYXC48
# DATA hJSuNsRQAdNW1xDx6u5SXoRr225jF+vaNrJtOjBaYh7bBlYwIINFQJ+eOm7xxrgsal0ctrRvhkdKPbcfO0MFvj9VlHdJ3x/PUGH1
# DATA ODcSPiJVg8+1Nvyqjo5dz4KpHkVZILV8JXSxnyk5Msl9iARmchNKimMJz7si8axo83nSV2JMTu4yM6XFLoOlSGm848saF2xY1WLX
# DATA tVZ4P0tCs8dfF/shJIpXvll9b3N7c2dDGZS/1svVde8fzs6vesSl8iCyQoqquBHdqIGYruhBYSqjMJ0rxVdkVa8+6HtUeNPMvUtl
# DATA Wbm0h1QZpI/1JOg+AwBRH13X2TsKpOSrqHZi00Ziw9L4KnpNSE2Vxun2d4IUisGaBaFim3zKVZHnJfAc8cZrCxuTIfJt8wz9ablF
# DATA M7B3soYLPep3g3VJ+vLLxZkbX+yn4yKWdBPhIvmv9WqZMYfXh6DHXnsL5U0Xr1WVhcmmcZbIRtAH673vHfpyvsbfv6PawFcZBNPo
# DATA XT2CSStwXKY6PS7nhqyVCgQ9HbE20hCCCPvazz8K8uKUXKVe0t+tjenLM5zsZ/SmrmClO9kWM/DaIWixgY3XgPyBQg2JrGEXMyKM
# DATA gBZeo3lDzRdmYMA+z1o2ETLWjIjm3Z40Vs+aTY3MhprLzjOrSCj6gqXN0jIKiQUmoQczY9Wspd/x7DWn7PZZrT8iASF7OeIJY2Fi
# DATA DhunvDWco2t8JtumcgcNeW6qTWT4MEGwyXf0D345ow2TJ9OL4+sWdjw6/3yAY6UAOVvQZ9LxyG2HXnrZN51DALxJsZewjBFDzW9R
# DATA kpda5mTYHE/r5hXG8hdn0JlZTe1OIorJqWzYvW+3AvYi2KfRPHkipz8BDW+2GoWTIG+SytTYzr94nt2cVZuvcHLk+56bwn4NHAEg
# DATA 40+N9zpWDaHv/aI58WwmyTkxxhP64YwXeguUzcpkCh7XGpqZm66CzZxHrGNlkaErgRwSdeAioxLCVOhvvPTH/QG5GO+5HUQimM3h
# DATA Oj+NOrQKJN8eV5veBpVxLqWLShBgT+rBUtrO6lWBaQPw4kr4RN0uqbq6XVyNblf8FLBrIN/O68RzYML+5A/3P+ROtI+MlrI1OX/f
# DATA bazA/0DrQ//C/7x/11ZXb9+5/YF5xs9XVz/44O6f1Fa+iQk4Q5QKaP5P/sv8X5gx7uImq7lutlcbN0lkudnev7g57N9s3yQBcQ50
# DATA Bo7czcZNyq0Bj7/811/97Ku/+fLXX/3Vl7/68jdf/dVXf/3Vz778ovblr2tf/gP89fuv/hKewZMvf4d/ffmLL38PHyvBCav4P+H1
# DATA 3335t1D4ZwVfNWrw799AC3//1b+AIl/+Fl9Bo1AUqvwNtgb/9xt4+tuvfg7d+Gv491/Bh1wjFP/9V/8cXv7yy1+3oHlShd1sX9w0
# DATA mV+gE/dv9McEOEGpOh68eDG6j3/UTkBS67x4cXMwgv88uP8K3B8e3D8F1xHKqwQRMviStHD0nt7g4cfHr4eDNwjABH8aTRw+fjPs
# DATA z19Bbs7XoBtv0o+GsTk0wTcIyNeqq+vVfD5pIp94jZ8+5Fqau5htbTg/bz4bnwyPzoMGRJhrAvR67UUGWqDjF9l6jac8fDg/PxkE
# DATA z4anL70n5JTXXq+ND38Myy+vRsD8sPAhAB80oS/qEcK/NFlcc0/j2VGbIOj/Ru31cHZG0vN8ADb5z2uUZAekZQD2AXnuFTCkV6BG
# DATA mxFLnb8CCbsH7LU2O0UBnC8lmCe7hnp1eA7sDYCmejM0hMzHyFxbtd35Wf+cvgXYRnAXAf4smLUgGKJoforQk9Rr2uoPnqHOHMWk
# DATA Y/RTAe+vf3Y2BG36a8gmeTq4v8yF7pNnECBY4jAgVx6NDLp7jL+XIbwMjCPL+Lw1e/0S35FsimVPofplePjtt6cn1KquiVZp9mow
# DATA mKfqwyVoHc1mV/yMLIrmM14KBOuPivwYS+AFYTB9cH+ZC8IfdBLwmGCSQtoipEzCzzWpoNrhsJxAldSnz4cT3ZtvIRvEQrvwAldH
# DATA 9sH95R6fNmxVfX+IFxRvOM6IiNX4qwJ1jHqvQdYZ9ponvUOelicof8Hj4cuebD5soaC+p2A1wHNMdalSM9g/4Nxmy+2CsQEOcE2e
# DATA h8VxC9qyO7gf34ynn9PaUNFl6I9MKg6YRcw+fmrm574klHJTMUGrEn7BlGn1wd6rHizhBGVrGzoHWxz+Bplv1ILqVx/cn0AxwOnH
# DATA 3XwKp+ZVDzQl6Ljcb1C+wld0ADABJb3G1SBxFXfquFWDb+H6TY53INHDaZvjETsfn+HS4cdG4WWOLrQ6eXC/P3zt+s2kYRbuDPC5
# DATA mwcHxl+Kj0BYNc0cDuD+jMi+MtFBLWiIHI/6cKq9+qos2jL0Ffc5z3Zi2uUBT/rag6eg4BpCx84mMElAWkDFCp0cn+B0r+F0P+yd
# DATA HJ2R4ROw9ugWMeixJ3mNqH2tD67RSHHQgxBnGNbLbg4wFg14KfuDOeIiwk0EZOAzPFvQcbQwE0QOQSYdjUHUH6IynWf9KvvPjncZ
# DATA N9yD+8dwJcCdOPFPFOwuPRWoPebbBtbrMl5BfVDwgVl7rysufRp+s0GU/U97p5N1lPtf947OsUO1/+/valfqP6+a6fUyEiU8T8LL
# DATA gem7Zv/I7f/I7Rdxe96W12Dy75nHX4/FL+bw/wkx+PfM3yux96tx92+EufOO1MO3DP0fzwkigr+YdwKlBy9rw0E3DNtktSC0SNzd
# DATA 8E89ZJRrem6Y42MJtYSxw7Yi9YwskUzB0XBKzJcUgcFE0PSQSGNY8IzUcieD3pSSBoCldAA7C4AUkAHDIAAPHzJFnA1BDwcjQPo4
# DATA 4yFDT5/P8BOStkz/zAiwBcfRj4w8MAsFAhYHxqOT81Zta25kuCPMTo4cHycO2BZprJ153IgCvT5yGFJTUhdxUZokFuBZn80IMam2
# DATA Oxh8DoknIUYN3MKMkeLV4GRCOi/sJOD/H+MqoUACVuf5uR3hZ2ApcjxahgaSDkC6no2sqHmIblWgAK1tSkojnFIcx9kEpRWUM80u
# DATA xD0+IxkGCmCyhjEKSUAeZlimd3I+Hx6RdANjG0zn6CvwEobQQz8O40SHdYHO4uhzUp2SiYjUp15n/uPP/teZjBW1xeRfNDuCgJ8+
# DATA y5NqzVq1h7j+NbLvE7YGDOwcRy514RfY1dfYxOAUVurYVEqaWzjrvSHQopNBg+RAzJeCgjLP7cj1HM7EnBYbvoESdkZqFIIgG2vy
# DATA 4BHgKrGYhxPJPmzgZNdD37iga7xPucgMhXDoKpxypHBHA97or8YzXlr0XpySiP/5YDBxh7p3dISyP+gCZ/g3PX+JFQ0RixEhnmgy
# DATA gXtgPbMWaMGp3BmtGhQHYxalYIG5tCcKK51gh18NDJGA7fMEqc1wzkOAqvVxgRkD3Rxr8OW0mlMJ7mgg5qI1DSqzU3FMlxdvIbeg
# DATA x9YBaoYwIuj312cCU8NAFlih6dBEsPZ72MVW7SMkPuzDgEsyRb4IHk9mu0I7GClG73hLibR/7WtONWZT6YZTUUz+xoT968j670HU
# DATA 94UmkPdvXRyO34L48hNMlHNIu7QJTy7xowuQeCCkrHk4gLvwENT6s1Oo+tUl1nsBuPawG9or62gpeTlF1U/7dW9abzYnkMp3mq8f
# DATA jU/gE34Eclm+jvSrvfrB5O3yauve3Rq/wbrydfRnB5L/BnJG9ibtQ9iBnzdhbP3L3gVXMxzBARnO1zGLQPMMnVRB1hs0x8cAoztv
# DATA t9bWBqeXvfYrrOeCyvQx6wgdkiZs/qPPR3B222uTt5e8SRrD0eRs3mA/sAZ+gbzmgroobZmSLf73oj+cARs+h9fU9PHJ4O06cIuX
# DATA oya5DraPBpjcev3HcDqHx+dNOV/mMdxPQWhBvtq+c2fydn3CwkEbZgJoZm21tYr/rvMKtFcnb8F+BOHSNTV/0UQj8QC/F2+mYbzm
# DATA sazmtNcfgrsFv+YfDegBr0fzDffp3t2VdbhKgc2qPRlTlu71YBrbeIGROWnZI2Zmxz25UN0EMjWasedVtB2kqn2SUNFrHAx7HTRe
# DATA H1xEA6Xh6wp4i0kVbVgZ5Cr9izFoeOA22G7dvWtGI3dA2BzHICDMmiAPDpEDyaf+Q9oUwTPeIsFDs2HCsmencCzO/acXcLRxx7Rv
# DATA B4tKpWDv82uzl2FpLrkfQK/r+3RFIjYOp/IgVw9xKccHebSH6SbdXl1Z+a+8TXcPNl3B7sLm8+rn2G1d3LmtD9TGNZvtthlE0P+G
# DATA esj9l+6uwdFcl67S37yJmzERgWPXnL0CO+jn7ZVLrzqQ1Q8uTOdWLu2EqFlY/XAF6obNBgqlNklOwKYu6X5kz/fL6bC//hLIUOs2
# DATA jcw7JisrXLpFQ7LfFBEDquYDrCU8/7pWCKK9PMb8DrD+F6VrZEa32lq7a2rlCYR+DcC037/QFQOUpv1kpda6A59cvlptvFprvLrd
# DATA mAgJb87HE/j81SpTP24O71coJnNFDcwPjfzudFJfa93Bphv3Wndfv2ncbeGPHCj6yh3pqcxJvn4CkhBsCVS7Ygf4LZAEyuHRaLZW
# DATA bt+FT9dPe29lDKv3jl6tS6cOx3A+T2Ggt6nTa9U6t8rktHEburZGE49dW/1wQdegL2t3cTr9tqnl29wyNFKTWYcab4cV+l/SybjE
# DATA CTZDu/fB0atLUCg1QMlhdw3lXFtX51U2SO9sPr7kO/H/z96790hynOeeXyUN2WaP2N1T98s0h9zhTdIxKfNwKBELUX9kVWV1l6Yu
# DATA zcqqbrbGA0jyRceQsTrwLtaAsecYB9j9n7rQh6YkCjj+AjNfwZ9kn+d9IyIjsy5d3VPd0zMTgjhdlZUZGfd4442I57cr+xV0RDdN
# DATA hWC6cqWEirzLCdMOnwTNscE+3UVEByk/pHPranHgEnc5xv7ZaZKMpSaX9+uFqlwu1V234rJtWc19tC/eC83LpuZlTfOyspiXNtcq
# DATA JVSIpeMQ5hL5BEm/INYD/9GGVzFDq/x9JO6Qc3Oh2E5XvT2KdeQyXv27NIF/WDQ97jhL5aDQLB/t0xv0kDINcmN/8FnSO/jxnvhg
# DATA kO4DNsq9Mkv5gGwP5DQzekUX7boFplNC1iHoIUPhk4+wW3I6sZ3jntIJGyy7fK+Hf9zeN/a989E4vVPuTyP8t6p/kwYq4Uf7sBzw
# DATA GkmrdLHWrMmKtFZHQ9C7+4NDeMmcIZld7cbiDfXC2W9Vpln7ZKr2W/JaM5U4vy60Cs+XtY3uG4O/kDX1Ulat5e7lddo8LB1SPgob
# DATA NyY/U9F9L3R/dT+W8qIInWH+LmQdS+7hBmWJTU6YFe5Ud1HPUSg7pV2ULLqNLEaP9rvxtPfQG1m8UachQ32xFmKvUZ+Hxc+xL9ab
# DATA o/re6PgOZ/978KIOe4vJlFv26T7f3R9BiaL30DcQ5AoC4u9+5WlrHp5ye79vDbSXtqnl5nMdnWwN/1XxX4OmVaGcpH7mCkB8dvnm
# DATA ssJQdwMMAyn0hprmO+PZkebJTgWatzYtq0qismi1Pdp3ftNiXUc3gGSxk3C3RMYa0Ax0Az+HVo76/MAQ6av0Brlmi21brkb+4Ncs
# DATA 8TrSM5htUkeRmabHsd1LrpUIPufRPn0LztqrXGW95JtkMWfRRLRjy76abxdogZWlLVDC0k2FD3OdlZp7fj8fmTq3pg6YlMn4UVs2
# DATA o/TaQlW7o9MjOZbJ3uoOJmXSi9oY3UFSZmcujTIS7uv295yNvV+3VrNpfhXtVqwvcomlXfNTVzrgXXuygGPekvkxh4OHG5gbhTkK
# DATA eg7Mm+Dqe+hnSXE+ZpujbR467u5roWB6eegZUS7qpQ2GCX0W/j5EAfPBDSpJrm5E7luF32jTLTYIf0zJ99dRaTMDLR/L6NgbmM1P
# DATA cDtOxocPC34DNJD4sOgdUdN2Td10BVTRSeQ0X2dajcVJ5Yqm2YkLtq1tSQtja8EuKHbhahCYICOdFPKRO2VvnlWuSU+pTSHL6KLz
# DATA pofDqUk+g39wNOjh2PkPcw3oTxREGI9nj9DcHjo/2GdiuvtzI84PsvfVzmn6fla2VjXsgtsNqsyndEM/4tqIlnI/Hg2gFoTldlSY
# DATA ON395JX3Bh27h/79yXjyySu7I/yRcPNtHnmJjRlw+KdeNlU2r4/Gl/Kw4JUqOq0K9rp9Z5Sb3UoTNpOo85rrQX50lBhXzMQnC7Hq
# DATA D/fLjM4NDMBilW9lsfRan1cH6hxfzQ05t4bMVDbzT6LHzrzVhZnoiuqwf4w1B5xpOT3fyjY29Sw5dqVuu9Fa9hM7cdf+a6aDntGF
# DATA J+EVW8Ej+ckWHLrIYXyM0wn2gz+B9mugDMzYUzLr6bRM8uIOY5MbRzeqjLN1ttajfcQgeSg9uXbgd8q398oyNno+Is9oUJsBjj94
# DATA r+RkQzGzdE4lu/33uGyzxJrlMTdIL04f2mF3mS2rNdp2dK5CP/rfsFw7iHc8E62Bbu3Ww5VOB9/TUG2w7zVehXxrMTbJ4ugklUVP
# DATA Y3C6q9nk1xmZn66cfxYaZZUzVz8r8/NJ53SpS18tc6MLGWPWWF0dH//ly6eQVS425GeIG2bLgsGwelpe6VsfY92zUuyDr/tzKb96
# DATA VgrmszVjF+tFrSr1QvJw11q5K+Mjbhl1vcio3s4KJzehqKibzkw188PD5qnfOLnSiSyZ/0hHjqrk0n0sS5opzmH15hAo2MOyO4tF
# DATA v6J1LFsTk8C/ufvNO7rpAx/iPttNPMauJucyysb5A1kUGSz5xUZDT/nYtqjNcNcuRhUdHmofS2ka88Nz+epKndcriBVg5oYdzE8f
# DATA uNlG8aZHj3IrhnbXFncI4k+EfVpjWfvkvrw7t2/juPP+aXV/Mj28Dddk6bbZ4MUNRG9OPuONpagEHyX+L8u+rPGRbgDEd7kYaUeW
# DATA fZ/Kc+UKP2PpXnYwfaNaqvZqbW58xKIsZU9kt9D75UZUbh9VKyetb1dqJ+XSEf5tfbvc+HHu4X6lX+1X9WFGMb8qmmKETJ4+kS1M
# DATA 5DGZlxRMhmZ/m9yYbcZCxe2c8RfZN5ftrjObn9xVf9H5Trajx+0BSHqyFn7mNuB5WdIuRbVaPaq2a1GlXhpWS5Wo3KruVUvNqFyr
# DATA 5jOm1+h1ktJirjarUbVV/X652RhWKuW9dj2qlPF4qXWCv+8x6Hqpkg8q6ffLkscyXXgg6f9GrV4v1ZPs4p4r+urCSxlqq3xSq5RH
# DATA pb1KucZX7rXbEhkTkaisteKSb6hU4GqplU/KleqwXC5H9db3K+3Wj9+vVdtRtYzqU2kNy6XmXq35/UqjlU9eq9tO4nghyGYdudI+
# DATA gl9+tNco4f8n/FjD5WqtdVQu43K9jv+f4GMh5p1Gp1TrL4t5bWVNNdsXUVHv8ITiQ+MJvmNq+IHM7++YxnJgp7Z3vtGoNzpVXnDe
# DATA Jzwi/ztwBs3ilcqdbyTlpJ40D4yP7c436u0GzqIdqIVx5xudfrfV5RPidsbPvUa10jvQ5f07n7xyPzmcJNH3voPpwkfxEWzP3Xuy
# DATA fSxFV7iHHTcDPmu7tI1uZ/e0z92WMJmyLv2OWpNRJe90bqkh4G53o5GZ33wrQZsexLsadGFp7qDoCKNxttvcr8ER1lRHmARsdspt
# DATA Mr1f69/CTDUfYtFR7pt5pmAWH7A+9Pw4kbvrOGdVqskpN3D86Q64k+jhBZYHsrUA9QAWzCJ1WpUuZtxEdNEWN2LkvQKllcZsLrW7
# DATA C0k7z7gznr2FOiZmw1VaKo8W2/qP2NQ/eYW799BJgEIlO8nHsgEy+lMKl0V3X3dbIPc/nSfTs/uyLwBHrbHHILvX3XxvOo3P9vvT
# DATA yWhn+XP3hkM86j1r9vL9RXJGkUf7DFv4PrcDIrYyt4SY2yev3PEjOMKmwOlZpICz9+PjHQnUUclFOBkHpXFCGbtuWblvRQ8pHIB/
# DATA NQAV5Jc9Zfc1EmRffwdZveNF6lVqnd06cPxi4bjgpVD2id6IdjQW+5AN48tu4ZK5gqD0yh0vAnciHv1UTQOR9T+IHvHIc/cIsTJv
# DATA uEiIfPyRn2o5nK/JNlDah/bxVB+3PxyYvMilP12R/l2NN2sJhDT6ZxaQ5bKFW2yWpKXPQ+KLkYzPdjh5vuWKIqEU7p/ufPLKN9Tz
# DATA +8krCJqiRcmQMNh93m1OZ+BGfjsoBHk0OV0ZphqjFw5zPB/tDHq3stR8dz6Cm2pHwvyE8oL4dd/mZu7RntlEuqOycAxcdTHwpk9e
# DATA 4dfbaM6D8YE95qJnXF7JYj+fMvrf+/C9fd1x+ZdyPATfqQIXvUktvh8wHGiJPWTAj1gY+mjsNyR9+p1hIrobn7wSSzbE+9z9R+2b
# DATA 6ZDfbHzZmhBjXuri6Atkng649fQjbMSGX2EHClFo44wUtF5gVGSRQjgkzMN+NVmhUeH6hi0Fzib4cj+fJmNuaN7pj5lwlg0fEEG9
# DATA EQVD3jlBpN8zmi0II513RgMUJKQITqTYXsdj8nGf6jP4+7ZuzNoxRS0BYTqOqdD3yQnBNi5IAET9MW94ZKL6p4zeD/TABfY6/xCR
# DATA 3MeD78SQ7TKbP+VF2N4RpbGK2knvggjxK+MDaVZ9459oDzhI5e+O3IA32ud+8ENbSsh/7o6nAugtDV+vn4lmptyPhe/ucI6TPCYa
# DATA WYeIX/E+t0luds+K6LOEva1vjNp9abQ7Z9QFdc/kKz/f+QYq5n1NDjoY/czzRo8ObFR3sseXlI3UF77PJmcbWWU/b5AdSIDeBaMa
# DATA U9udE8aClOK70dLb70Q/2N+Xz9iWvOQOV1CwgFMmU+Ih3auXGI10LovYu2XPuGx1+9Dnxz27mTy3gd/k+5tm2/vyPe4H+oyGJVva
# DATA U7OdnWdCYVBAUkpa+CP9L1+93YJXvo5PPssquNyS2mLDTy5T3MOri1AfRhm6UFiIDGTBBvjklWU7+fxoye8aMfmoEZBi0OCz+qC/
# DATA 255Yvy2ronLyxq+jxgTJ1Hg9+2VdtO+YuHxCKdARbA+tbS4Kq2rOivy0ETC1x36FfTc+xGSQpk8kZnzk3ouLhVpmW8uKenXgDlQs
# DATA r1msNlm9MXXH5g/NVTdCyzfTk+sNGPUxtxJjTG6x34vdvTbN76gmqst+yWRRQpaQ39BcjP7qrxBrVgj0XyMos80m701wBOEtZN6O
# DATA y2I0hFRE3Owrc0/DSmLCpV7zxATuKx1EXoNgpuYrHS74VUPEGykChOt+p5mPTVYTJS2AmPx5tGOjdveujQkjJQG5KuDy7e5dkxTW
# DATA X96iy3p4859IFLS5ycdbmpZXX9WCMsYOVw5t9suXzNzht1t6Rxas5gd7x1I2IhnFIy1D3uAC0d9umXsKw4eGJbVUYpikMnCg5G2J
# DATA LmmM0o7YFr1KweS4clzbgHMP4UWMo6mmyGQbyK18jeONxuLYuXX3dbEZP3nlXXcojM3k1R2afZ+8ok0P6f+mfpc5oDT32eRdbqvb
# DATA qdx6lQn+X7/GOVYE/LadJcNzIq7WCOIAZcxYXtUA5LAZAsBDy98D4+l2/tbsXWV517//k/egjdAGz3VH2rh1BpgdyAwHs8PB7PMO
# DATA ZocD2S/0gewot93YnIO+0Qe1nedMfs6dABx6x7fvH4vqHkc2LKNjrc2e3s5ul23Fck7uZp3nfl5ONZ4n3OI7SiX+6nF+/TX0tMVm
# DATA aBfJGA23UtHS9S5vBU8vxEP5lj+oXly80iaNTUcDHcliQgdsNIwfG2IyxbUvMVNhDxQO/nvPyBdJh2TA8etStBByFz0YlBftoens
# DATA jJuK3fPHqhsAqoCciLU1KjIbLjAtlOPI8w7GtYhe3YhzEIT5qcRDdilhXXg/+kuchZVzvn05u4+HzGF+qaxwT+IST+bG9IByG4IA
# DATA n3g33kxWAwIaG92ADZV3ooKP2+oIyHliiTasBRjZhzyX5mR4/oLHnFnheLpbyBDRB3Pn7oXTNjbqR/oOnEtO58c0G3DGmbaU/JiK
# DATA SQXZAcIk0AfTUjPNBubyRCQA+nDNDdgRF9UQXszDti6EYL0F6+086y1fw4K+TtDXuajZttJAvCrdnfvcwubJQfA19G1SOM8p8Dw7
# DATA jbd1wyV390W+XF3OkpP1D7E/uChituTYa1LY7ITUjhWfgM1k4wXcGd16TX2itgGOZT2KhaShuedcd5VdEa+YbP/Yr8smIquFjeTL
# DATA hihexGI3P9fNZpLkWHYf7WvPflviWIiqeiFcdeC3DSJqn3LxdBdcNKv7jS1GUz0j+Nl6aeTCa+poNZGy97hIuYdem0iHn0Wuwje/
# DATA XsaJytduT4xVWLynbu6pr7mnXDI34UN2122NVpYUY6vb3DSrYHgwawYzX/IIZoM8IYbEdIT3yp5gk06zGsrRy1bN7JL2PABTSNvE
# DATA OD3THLitQXD+ZHJL12n9ULJLdoeau/K6Z3DGnJB5HYAvTSVGozZ7LGaJ8IszKN/HYIj+WY1G67X22j/HWLg22fLFUHQD7WCqduR+
# DATA dK8H4Ro6xoxZkNrhM7Mho/e4hmJUPTkRcCPtnPLr6ugVo1QNcfQ4fCN3YeBtx9gVID/OuQyLQX0wtcb/99JElXdUxEZ1fwadAbJY
# DATA peqtiJSt81ywTSUKMEtoWIgpzZ6I8xqoQGBaiCSNtfOzKldirw8poO/1chwDO4noZUqmSQevRSKl8eJbzf4AGAznYDifZzgXDKRg
# DATA OQfLeb05fAMUKz/C26RxpKqZF/dMa8jM5oJmIwcXp/MmiogPEqzfcWOj8tlz0ovKFpv0OW5NjARkppSoeohFI7ngn+V2RS0Fs2Xx
# DATA taOq6M9ZIWfb2BHjqrrMnEglLRjuU6LeYqzRFTFsKBxx+xdl+qQvSCG6d4qfgSuZ6XApeb0fGeOCkpaI3QnHXfYz8C6xY5A89+Qr
# DATA 1WclyckPejiXKiPXlMPV0I10LkV+0t4Tp1yMwx0phTRP0WNlKePIuydTBt0QLchUbJiT7WK0dJjEQ9hiqe3VgB+jH+2+lJIkU0/5
# DATA IISxiIrTjQjT6VDnTmrEWH/ZZASrcWbUBWNaBQ8iqxSyJp1vx2fSE69PKMtQXZUsY5vG+8b/2E9A/kFc+yLth9kdDTUKHHIPI/ch
# DATA oFrNdAuGcJTxC5sifxETELizMylRcgoZoFhWwqalYxBV0SbEWXSd+ZlW6rMZ6zM3ia5J5IegGi0mUM2KXBVeFFR1VR1WqvgtT6kK
# DATA z0o2ZBOUUWeaLDNiWaS71o4kKQ5bj3n2Tgc6tVONmCRq74fUf+khE2EXiu3H5NPOm8OYkCceqMfVupQFdsbaPdJ3qj1pp9JW6rQ/
# DATA mI5kcWTZ3FYS9RHyRufjZP0e8xgpzCSnto4W5KznbPE7Vf+13o/8kOoIU8BMz+NUbWHpnXDk14h7oncV2IOY0gb57XzIaDwPxDzm
# DATA 1ACGL0oaG5sH7Dbiqeh0jYzypKifaodCvpS6jWEh8LqZUqxM7V+MJ6daP9lK0ETYR1Kw1Sb47YmEP+O+Sua2tkUk6JiuBOkaZWxT
# DATA u8TzK7Dxo5S5pWEwdJCuqUwXwGVGQ45gIyHDNIUoch6Q5o6MeEFBNtcNyxRhfFZUk3XzCV9W1rPz1WZ+Aa39R492HUNndkjI7/TM
# DATA J+j8f8DV/BYgm399/IVh5HwBuM0fHn/+5JfR49+QaYMffoL/frmIzvnv+OFL3PQl7xf4zR+e/OLxFxG+/MpBdIDlMZflK0E7P3vy
# DATA CzB1/gbP4RneRnrO13jT7wTj83f4QZk6vwNl5+c2Mn/ELb9VUA9hO4Gl8xzMZtgp8/gSOpwO/sxyotmHyQTh4KiFNcEg2/wZdJpl
# DATA fB5Kj5ho35AeDY7RWww9b4TtHLmKeJxkPoNsLoQjpGZ8wkutzO9aqA6XE014pqUEtE5+fmN7kOsG6ywrmavD62RVx91Kky67XHxg
# DATA qHrT7u739LuM6Fsm7Mi4Zob1idncysE0AHY2LLbtI3a49p6I9cnC2c1cjGL8MvfokEmTJGeYHmE8kXwUuX04h8/S4m5li+ZkEO5Q
# DATA ymC2wNc5v/qtdmguaVnPCrNzfjICZydYAldhCVjgziUNgJfEuXltg/+VjP0bDf0XHfmvZ+DX6rmYDxmD5+a1rquA8Xg5ICie/KuX
# DATA pHcR5IHX4eiHcfaawoJCDl9qwDeJZk1q8gZuCZXAjqZH8J6NJBQ9YCIZtCmCxxRZthCJjngoeJk5V2qpkj5jbs+Mf1aPyfXjkwlH
# DATA BcOasTHmCxRuIsMpHrQWgzlXd5DZC0osou+HZsRpPJ75bjFwaAJjJzB2AmPnKhk7m44qG01zNrWSr9nkv4zFvw2DP9B2Am0n0HYC
# DATA bSfQdgJtJ9B2Am0n0HYCbSfQdgJtJ9B2Am0n0HYCbSfQdgJtJ9B2Am0n0HYCbSfQdgJtJ9B2Am0n0HYCbecm0XYq9fiytJ1mv97v
# DATA Pke0ncW1542YO5K7Jve4KzOSdzUaOYW0eq2Q67VGK8/NSZJW34CNeLgR0etKoNWGyIB0JdSKBiNSGeVaIw/xqSLDl6CRmrWoBuIN
# DATA 6TblenuIVZmo0ihQexrler3VWSTl1KpRrdz+frldO6oB+lOpj8rNclT6frlUPao1T6rlfBS6lV6t01mSiHqrlCWiXGm7RFTzAVTa
# DATA lV59kdiDjI1qzcqRyUWPnuMeWKDnNC5Bz5Ea69FzUPlz9Jx6rRVfhp5Tx8JoOaPnNCqNcrPn6DndVqffa2f0nEajXm5dPT3H1PE9
# DATA qcZuXKgqQccOt7mbljmqqjKO7LbhqGqJJZVbY4L/+WBj0k7xbcbB7bu21MQwd/FowXZwO36Ii7gdM9FsOWOVZXwgOzmgEjg5xWof
# DATA vRulyJZkDtAj7XrxFdbt7kzzpq6f5HK9cFNurUyH8wIM52DFfoDF0cpQkpZ5anXddk3IpqsxQ5ttKFnNqLn4ne9KNX3GaopPrrTP
# DATA sRFzmecXpkmMnbzQCgmUnUDZCZSdQNkJlJ1A2QmUnUDZCZSdQNkJlJ1A2Xm5KDuDvtpvXPdgjX/of9O6c9eMmGbg0t92pS7eOnjk
# DATA YXoear4xM+5KMDx15IIB30bwOwDjLL7DVOoDO6CYlyzemN1iDmjgLrFzDwwk6Ls8xqUtX0x5nHDi6Rz71mKU9qP/3ZyB9w6lycEz
# DATA ljUqlIvCnr0BP7yxbsTfUlY4m9klVRan9mefzbI0o3fEKrF38s4lA92lSYFOdAvnfMIR9HAEfeMj6PkDYeEsejiLvnhqcKXe5k04
# DATA o16o47nW4ovTiOdPBGhZmdNMLcUI32LnAfTjfHSLnIimsiXJRTLSpOjO9JywVVKRrXSF07KbnkGXJIg+I8dyEeczkqB4FV2ox6rH
# DATA 1xHZRcZvyWFQs8tqUb/e2K6sgvLJqMEb4XD7Y6Zn7q7IdlvKfyYSjoveIPWyerXKuzOIRRpdP+c13r07XPfpP7Wg0E6Lkoc72aHp
# DATA fSLuukrQ3XSpEta3zOfVd+vxelG5k0+r75Q+18jMdpPV92m/LemXT2tE5fWgqZVzVzvUV3PnELNGyz1XE+g/92Vds1/orZeuzs4D
# DATA 9JPN82KeFcQ2xa3vegG1qqXmwQ/K2//jn/6rS0cx4l7+H4tEKfscbDbK9FfNUqLsSZvOKZFAG20iUgxjKsGLFjXVSgeohQJlio+x
# DATA 12Qq+rromNn6MIkdz/T4P/VYZ9Q/sjq0olUtix9WZPYUldscFjc+L79lZiefbdPIDlY7xxkvm6S4nLFHL3FBfMFSU3CvBwIoqrZe
# DATA qIiyinrRAvrb/7G6gGyl1+L5DosBFTm1BfTRKZQ2oeyJXLWn/FJjgqBPmo/picSQdIxD8RjlaeRAwEAFKZAGERygsAH8+UdGnV/3
# DATA D5tySqy6hSmtpy8Vl4JrKxfXLVy0WP7hv68uFtPFaKmoHCjOQmEy4lrO2EyE9bJMczqi6Sq6yvoJygJsWD01HVTBt48+fHJqiihv
# DATA R4o0u5jFuXHQuwytBhjRT19KfoquraCyfvnCPdwvV5eU7eO1qD6OsQogu7uyLu6U1xSO0zuhFjZK5hAFI+sX7OsSHe7HPZXSSEQ9
# DATA ljrTWMBOVW3PzQY6iZA7BjPV5ODuWP9noU48fflkybi20nmaEej//s3mI9BbHGSTqQ4Jng74SOxqxAtqKmppS5OKh6JeHkejOcaf
# DATA ITYOcFMx5ZOZ0dH31Xg0AwxMJDIMtNmwxJ++JHLRfR6ayj9u2lTuT/oQt2e1j1k6WbfGMb6DLBpRy4aaMV2MPJwciCJ03PtRzP05
# DATA psanLKyp2OMDbEPheQPmFFUqYKnD06BqNVRBFGEVLUCrCL2FppJLxqUKKG8EqkfTNwLdFc3u1yGMY3yPVlNIZh/GJziZKpWRA/RE
# DATA OnFbsEb452nYQS+HuEuAcwdX2iVcacFz9pJ4zi7K674R6o65/Zfrsd0658ZAOuNWTViUh+LUWknuvqEqkM+RaNp52tD+vseroHgv
# DATA tpKts7yXyoiuInovptzc5tSx1fnCSdB+VHaS2OJM2lXfkapBwn9hHReZk8lQ+4xDeEQot5P5ywp6F3KPii+lLCCC4c4ITUJa1MJe
# DATA UmuMPrfUyUxP81Ja4N+lp2t8SGigAsZVt8dJgXvKghZ8YzSz7jg5UZrVmaioryQaic8EFutMS4vzHlrfETfiUm/zJFcfdDObZpZs
# DATA V6Um6jhr8KpdaHOLObz/MhmPfhDBfAzm48bmo1/XwjpsWId9SqtxpZF6Neuw7yv301eKzoiHz4ZUcR2UcNn7w+olxwZzy5zmpwyv
# DATA bW5dWC/MFpKy5bFVa4v+8oa/WrPq/oKjvbCUsOqpnPs359Ne9UTRTVl0s656rug9K3oFV66c5kpBNlkxpqxOPZziYn3QhaY3XrPy
# DATA laZYzL3kl+ueU2WJm3OmlnReXATnIXPL3/Mtqshy79Gp+zaVuszsqzegiMumgtFZrgE9vwhxLjTNhIR6zJ4+NZbqZOi/BQIWZjzR
# DATA GaeY4ImdSTmIJNqPW62ai6mA0PAMn3vbdiTsW/zhOTICITIBcCa7eepjWuLa9+i6Y09dy7KvHDGhcDcXaMwTtyeLBZfNG5c7jbO6
# DATA lu0tJMfT9lEo6UIJn88Af3GsZA8OKFJIk1GODfhfDcTvayD4vn78e8D4filYPnwTLN/XZP39Acw+QPkW6YD/4/Efhfj3a3P3l4+/
# DATA igQU+Ctg//4PoPw+BxnwC3zWQL8yCMGvACTENfwG0F+ELyQSKgiQZELGQZ8jsFC4gX8MMMDnwerP9d19nCjr6CQaZ9BROw0EgL36
# DATA qE/5iA4luywGBB0fV2XvGazupCPMA9M9d2ynZftsbNjia9iEJDwYGV31n+BQ3fFaBOA9Sl1EvXnKzS5ozwEAmLP3bS9x3fy/xWK5
# DATA OvqfWFhCWMluzdW3Is/8dnKWHA8SWBv2/nfMhYgqQ0RoT6ZbxgCKepggoeczGf/NGS00sUAC3LQIt48CRF/DRXC0eZz6YKcjMHiB
# DATA OHO73HTyGTV0Ejm7rKY8DVbWQnRuWAiH+2Mu0v/6Y2o2n9i9J7aiqUsVlrgwbjiNg9jCAhZw82q52tZZaHjPCg64eWICJDBYCNuz
# DATA ECwa8FKGwcvhBLw2o+AKbIKNTIILWwTXaxBoFS1mhzMDbkyrugokoJdqs/y1IooWLibuiwdn2OgZ9+axgf6l2eoDZQzza2yCGswv
# DATA Spzppk8uzZ+I64lrbSKLmB4nXY78zhTbCA7oxnVR5kaCU91HhwzsE18mFRA8nT1WTulnUYew6QzWFY/Pxmo50EcnBDwTB8NWY/Kx
# DATA qNjFQiTXUk1pG/NNFwklsnKjyz5w3xIC5PSCbtq7P6cZghWWwyM4fFFMMz3DLi9OA0YwYAQDRvAKMYIbD0MbTZIualBf6xzhMlOE
# DATA bc4QAlUwUAUDVTBQBQNVMFAFA1UwUAUDVTBQBQNVMFAFA1UwUAUDVTBQBQNVMFAFA1UwUAUDVTBQBQNVMFAFA1UwUAUDVTBQBW8M
# DATA VTBpJr1++ZJUwXKrktTi54gqWFyB3ogpmIfntWsePK9ZcvC8Zj5fe92k1usvoe81Kj59r5bR9xrtlXmbFcyoXGpFlXIzKpdrUasZ
# DATA tet75XolKtfKKC9crTSjVquA5Ws22q1OaxmWLxdl2Ye5GF+80EMelpsuvvU8YLKUNLrNJc9XKpXs+WopQya2Nnu+qq80+VWvZPm1
# DATA 2fO1uhf/qpffG76/3vKQj7Vq86LvLzf88i5n8a9uGH+/vmjZyuO1zR5vNP3k+7DHDbNfHzHJb7Qv+v587pU2eP1FIJHaSCwkUvsy
# DATA DxLZbca9ZjkPiXSPOEhkpVTt1Ns5SGSlU2s26hkkslvqlXp9B4msdRutVi2DRPbLvUarf+WQyDH78z1sSszWOfQI5UmyhXWHiufq
# DATA sDaX2A/utdYizJk++jLMZjitX7KHxWS4H8w+tYvy9r0Xin+ntXI2I1bmImoXPQwXUUvQ3mOy5OGmubbf8KiGkZ8t5rbI7mrJ542d
# DATA tXKffM7RWgA6rtmhYPYjaDqw/R9bBJM7FL1cTWl0+bBbSO4a069YyLtry0ucKa7I1B5cqCZqPlU2ySkJIVAgAwUyUCADBTJQIAMF
# DATA MlAgAwUyUCADBTJQIAMF8iWjQC5CHHEC+C5NPfTqPGOGJN/Wr/YkCzPBIBff9xUF2KpexdOoC+9yQ+RO+RZwh//+T/tCPLy3VGdA
# DATA ntnR8KFEIIcN+EYEc8uFU2E4/+tzDecttng5vjSKx/N+LDr9eqpLzyOiOR/r0TceqooVuYBTV92ZHP6EOZBiaMsREnNndMLp+3D6
# DATA /pzT90uOcIWz+OEs/tOcxV+px3mlZ/RVEXEiB5Gz4946rLzh9DmfvXzMdWh16mhHGVUXhb4ckDVW585odMtQEm0LHYsDJBP0s0G4
# DATA bs1dcIqWzXpeSRJbF3Tdq2RUJ2UVyOhNcr+N/Lqap+gGZb+qXDTeXiAu6v41F/tKfVnkK17UW7mIl/brq6Puxns/6vaiqUc7veQQ
# DATA OpHpeSnwwnIp8K+5FDSWZn/Vz/1yZU3mr1TotK2ENVo7iOdVndMbcYWHiDun2prtEfec2cd502x5k8GrBjyyDkRpsqxuisi+yudr
# DATA cSdYwJCuRJ9UPKOrElkYcnPnTFGOuX7J6g6IfoUNDf0IjEBjIHK+d6xmAxZk0J3KY9QQFkmNU2gKyMCjxSljf2qFNQ7n2LaFESkR
# DATA aXAjbPEpOjiYXzxab0RBlsRoAwHPF+/AemFUDJZ1sKzPsawLRlOwqoNVnbOqV7OVbpLyVb4VxC6/nPjV98jfc2pHXMXOtI5ET4Yu
# DATA 8V2n36To4mSE/QMiQQMtHEtXEeNddHMSeuZOEyGzgnFj9mxwVEqOuYwPv4fUn6JFnSc4Lohdufsw9L87MNJH0N4f/HjiJG+Mgj/E
# DATA euI++TrJFEaRSDC5UkmPJ5lCukgUiWiUmUWArX4mIy/2oyQU5ZHZBOy+XeVkqBQP78VojYF1QBNCOqsUucVVBKMGzq0KK6YMOdum
# DATA l9i4v0dhnnwHyK0TRrWHPMisQ3Q2EfzEYtigXkFxZzCesA7hGYvZtYbAGH5BMSRlSYUZZPpR6BjNp4npYY0JpFVgJC/zQKHLjIml
# DATA afsLH4wABSSbwg95olnLTatVbs424IIs1T8GmViR4y6ohNfwzKjlS4+fPtCalo0bdlOkyr+mov/ap1S7JMIqkgr0VHBhkZwFI26b
# DATA 2TtL1yXqA5Xz0laRnBnJLI7UxyPpwjSNqgqm8rOdrDzEAZgZp/HMCYZl4xHyAhUWadQJp9FTQpZxl+uQ+0ukKvMIzdSv0GcpfeMS
# DATA m88QwAzG4aBHGux+9PZEmiSHP6dMRhE4YzD22flNvdgsEJDEsjpX99XFpRObwp57CvpuPcUxSd0VHSTO9IIV2TeTs/zz8mN+6mUX
# DATA p3LTqpJMgUx/lvVlQizQmptB7Y3M/lO9r+zIE9hQZdDheVMF3u/Zdt9ZkSFUcD29wUj7n+2+gdsUX/+uHTuYJvhJuoPhdt8ie7jf
# DATA sS3ILqH5Peh231dXgEU/cXuG0PDElhyjteXfdXs+vDIG7Ys3vwok2jC12lwyOEykXviJ1EXRszdLQtjt6b0Khmkxs7dOMF2idHw+
# DATA v3SYIyioBrC4IfO6wmvwujdLR/l5lBDdELcQ5TaWWyM8k1vVfHGTjf2FyXE27d2NDqnQnM1pOAuLYk6AudXKzUOxWTXx9WNVtZWT
# DATA pnRWmJVm3oSCJ8Ha3yqgm6u1sF5OkvOFpFknsafLghw2KoMlJfrBNBGPek4NG0rBqWUVvkSmW0a46kBFeJrDW/0LKFKgTgFS9QfD
# DATA oPqtYK4+f/JfBFf1b9GTvyVm6vGvFuFW/0xalQCpyLH6yZN/iB7/+skvgKL6Apyqrx5/uRs9/p+45ff4/jN+jx5/7UIjNWs18Opn
# DATA 5Frh38C0eh5ItqjDfJ7OBlQwkcCOBfesQwSsrYGMBD26JihXbjonzsnUpTEWp4X0S30D5unppQn7ON1fq4w89BypeLrWIqze5AZa
# DATA tpOEnUUAWPkGqHYC102vKpbI1bGrKAndK7x3KbJKqpi78W2pcFcDq8Kod2w2/bKWcpPwpBefyT5C1A/4OAOw6pxy2zqn6k02AykB
# DATA +FN5VlQU63kcry+AbT19GcF2p5aJWQXxtuDZ9X6K5WPXCCDd9EaTUYA+FWsSDNEtp5h+cYAtr9O55nA0mqfan6kZdqZU7+7gOFmg
# DATA WG1SU1fbM4Wm96zoVZskInCrghVwaSvAYqouMfi/FJ6naxr4tz7ubzTsbzrqX9egr5Uxn3o3yD+rxnIV9Kl8EuERGx7TOoHhQQSz
# DATA i1yW4OnR2exoxBVZTfodHWop9M4TLjP5QLQ0s0VXR9FhkmaEXXP9+ATjZGqzY6rSZrL1gGuy07loKSL+2L6QpJuwp8zuCHqYEi5R
# DATA J3KmSwdiif2KwVxdHJ5BIHgiGQtSNSH22P57OfNC9gHaTRQGBSQvEQEFoqbwf+6poJ1n18ghIEB5qK6QugJgKgCmAmDq6gBT540j
# DATA G81lNjd1r9Fqv4zRvh2bPZCkAkkqkKQCSSqQpAJJKpCkAkkqkKQCSSqQpAJJKpCkAkkqkKQCSSqQpAJJKpCkAkkqkKQCSSqQpAJJ
# DATA KpCkAkkqkKQCSerGkKQa1Vqj0rwkSarf79d73eeIJJVfed6II+VnSqURVZutT/dqe+VWKyrXa3uVEjBOdWCc8P9aO8LXfA51k1an
# DATA Wl/kQYH6VCH1qYotuK3RXrmC/9fM1wIICplc6naWgaDKbQ0Y6R9g4Lboo6qHXqrWG17RGw6SQony4CrAXpJ6shDRWrMcVVpIdj0q
# DATA VyujamuvXKubbwvxTDqd/tJ4VhfrV6ke1er1o0ap/H65VolqrfJR3erFeQyseq2SLAtyscY2ANOqVMvfb9dGcPzU9/D/cmtUwWtQ
# DATA LC1+3qu08GXxh8JLW61GtdJd89KLoI60hVjUkTY2D3XUKTXLlV4eddSX//moI3yN+6Uc6gjson6nnKGOmh1kVexQR724W2/XM9RR
# DATA q1YvletXjjqSHSZ7Ynr4LCET2fzss8yRMNJ/0cz9yYDPNNKZwTrIj4xc2Zs3oA/lnHAN54TTpbdFQJEX9qJDXkZY3TaHh5IHm8KJ
# DATA rKVRKQYQXWC8XvPY+sF7JYTIK0HfFxipCb06PYXCbbJUm6Zo8/mzOjmBJBRIQoEkFEhCgSQUSEKBJBRIQoEkFEhCgSQUSEIvPUmo
# DATA bzhCcvQKCd49vdv/pl46Ouvp6iFhPzBudlP3UxqLRSlXz9zVM0jE2suWPvQuwxWCUB+AoOhQ+EAfI4Z68TQPIjK/30fw8nO69Ofv
# DATA jCmKRGMB75P7zpbe99FkBvebHMaQu96HR2df/AY7/VdPX01fPTM3+5yh7CRLOCodjkrnj0p755rCgelwYHq1lN8NOEjNM6n9rJrj
# DATA kGTM33Py5jNRPtH6zBJwEuGsN7v8mbJ5Qyzvrz/rOxp8JsePsZ1w0rfnj6kz7hoqxl9uRcGab/oU2uYYEadnTArObUr67HFLKF7P
# DATA j9mpJj3TogepIx/BsjFgoykGPNZOyulhzZiLOBNMHlJRwlaQSXcKN8cBtWEGYzmPnbpD1X06e0/k/O7HdOHmFEymoumuCto4ljuR
# DATA J7rAkvDEtgyu6xS036INMT3TfXSRDFFZ0voUWacKIIOUUh0nCc7Smu5M0wvnlJrLKMejCQgqPOvKmCOxmAOLHDhLpc/fcPgEqtki
# DATA FO6yzZWdKuuITDpPpVtVdEkDJ3JDHCuMRD6nMzkdQroxncjB4LUS4e+iekvT0WPbeGsy9QpPBJs7Ym1KdtmbB6k9RX/KusjuWcR9
# DATA hjzfy358PxJF9awn73JDSkJ59MFQTubybDyO+L4las1SdyMLqGF1QOQZKlMb97gRSMJyxxCNqn88O0/UXXJO4nyKgcTpCnI7Ks+/
# DATA RzxKw5eh6cQjeR0GOikdIwnfnc+0cLmt5ticBladeHfem1eGA0PhYrX4MWXqBY6TOkXzBxqe+lckRJiGQz9LBu48N8S5L6dr/qYK
# DATA UTPr0PgvLGzORrhtZfMPmfksvD6d09o7XYGgeca2VMEjFoUYolGmR3AFmuZOmVGMmrFpe+xmOeZdgcT5Pen2na1k1CSuTwn8xTnI
# DATA nQUSZhRhRpGfURSrVJhWhGnFxtOHldOPq5tW3GdWZDgcjY6dUtx4bcDrQJSqIw2XxfMV7Ryeh8W0D7gOy13I6BylywBJS6uxnplr
# DATA D7d8236Jdv7svMj6D7oI5y5mFM/WsjjX6l6U25sSVMXfKIQSuGjPj6W5PUO8mu85k2ohan5mVvOE1DVRU6cnfs55JTeIpH3QxdJd
# DATA yOza/eZ5Ea2si+hKEKrOXzlaeS3t+aWhalMbpHmxI6dZ+i76FrSO6NDNxXejRuvPIldvsUkEu82ias3cc0r/NGb5mEgDbcuOUp6y
# DATA yCxOv5WbJTdKdyRfjQ6bzkwd5HQgarWQbbddHd+YfKZrJnbKwGUwTuoZVkHKTOS5vL7MCtimyirTp3UVgpP+bFqisTOnDxKrgrYB
# DATA 5fTFsb0DfSfY3uu9+cHQfiEN7YtSdp6xEKrsAM42yC4aoD6ERkQHY+vBdnqhmoTVFJpnKp/6XMgKyr9bZhoVhF63TTRakMpdyjPa
# DATA QLzW20edSdjyW0LhSriRdx1BR6wsSMYaA6tQT7lTXEvW7BZ/7aj6+rvYmY11G+5SFC8iLpFRP/iMNox4//U8l9AOB3lzBxNIzgKT
# DATA ZcsuRlVThUxVn9QcZJAtXMbkyRswmJZ6HlVntbjo+vG+zzUrxhz2XSHmKrvrFlUQO1m/cG1CNUbtsoxhkPI4Gbdne6tFIp8qS088
# DATA i7gmwmz2G8ZWjrWNJ0L/lfje50qQWaCz0+ckL44a5xf2ZMlk6Fb9EEcDn+QKBBfBVkcUL1uWry+NdqdHDoLh1iWHx2MH/SNAPr8D
# DATA sOen4AQB+vP4t09+IVAf0oN+Kgyfn+A30oV+uQgPWngYAKJfEDf008d/BI3o88e/xo8/FwbRV7sRPoFTtIcnvmTQkdzzNe7BOxQt
# DATA tBImhND5ls/xBtwYgEI336L+HvXLZJ1YehNDC8PhhQd2hVQ7WrM7dZockr9s5Zx14d/UVze4T0W0OUeZRm+8liH01lGsqgaeZHjg
# DATA CHnWtekSrpsktKxcro4mJBsCjibH7saPzYXlTCHwu92d78IPaz3BW6YJKdRY7AX1FXlEn5edI7RJiW2dJnQvUvA6QeB7szkkzW3J
# DATA qwd/wD20wHiLDbUPFRvUgLEDIaIQT6j3TkkPrhGIhgfNsthsdon5eaibPqZ0H46Ex6jOOjG+FNZIkdgiPGh9lVxtxCxpZ88KHbQ+
# DATA CQEaFEb6i4z0lhN0yQH+5XCdXdfgfiVj+0ZD+8VG9qsf2LVaLuZAttH1+lrLVYCCspRRRAsBpItxntHjxs2advOfje/cpV0OOQlO
# DATA xBYgCTAD+V34JlwCE9qK2RIqbxnFY6QudenW1LrgFTMETZwxnTGbYINoX814kJ/5gJD6U/R22aA/0OV+u7DFYERMTiBGjgAEx41k
# DATA lUMinylQedcb6SfE/Ez6ii7mi1ARsRGWyR6IxwNOJrSqB0pDwe7ShHsG2QZlg8GUeWcdooEeFOhBgR50hfSgzcaUDaHm59u812y8
# DATA X8Z2f1rTPbCDAjsosIMCOyiwgwI7KLCDAjsosIMCOyiwgwI7KLCDAjsosIMCOyiwgwI7KLCDAjsosIMCOyiwgwI7KLCDAjsosIMC
# DATA O+jGsIOSUr/Ur1ySHVRuVbv10nPEDlpcd96IH3Tokiy7CPOsmV496fVLq1gzr7/WHUxp/yvYp6IJMWCfpog0iLxBuWwIQ7nbG6Xa
# DATA Obd7nB+EDbQRsD5l0HHa+As+D/5+G9eH5XYJ1xpRpVzDtcZeEwydWuWo1n6/QmBRs3XUrI3K1fpeDTyfZTGpVVZF3ACMbh/mKlCt
# DATA UmZk8AaQkaLSiSJ61mRj0u+0G8sRSaWF6ok4gzR01KiV3meqa+36Sa00woGZvVoJn4oIonYMts6yoCsXpwFpnbc0IG0+Hg0Iyeg2
# DATA q3kaULlZbdXaPg2oUqq16r0cDajSqlcbcUYD6vR7tV7P0YBAhOq0kowG1O93+63uVdOAjFGy3PFh01qwtcxIxI1re+utELhc6hx2
# DATA snuL4B83UVo2KbJuNM51Qf6pCf+nIvyfxfWoRj5S1rjxumm1XSQhyPF4unfIqTF5FqVecrjrrb37n6NKGwtH36iW6s1GR9x+t3ZX
# DATA h9S+YFA2yulx0r0olcjavPQeLphU3orc6sVxsxSuPmFsCccmtOQO9iQ8WM0eynJ414/6apujYPZqHRLbKZCEAkkokIQCSSiQhAJJ
# DATA KJCEAkkokIQCSSiQhAJJ6KUlCRnSz0fesa7sPHf+HFcRw6PcID3ljTyydCHuCGAzIp2nO9oXmM9bOGfGkzQLh7zleBuXklStKuZB
# DATA lcnYHF+zgrT5g2LaRnUiZ09ahDPO4Yxz7qhNOOocjjpf8qjzSvHBqzkC/e5AtC7kLK24IIunZ+1R6Jsmt3EdetxmcGHVQX01kuFM
# DATA 5U53dJ5Es3vWdVjZFSfS3FqqzV33RZrL5VJeprm+RupaBj9KupjeSy68prasU1HWezKBa/vQaxPpTH0J6YYs93yIvs/ghaSeQJrZ
# DATA iAQueaIh2YWxJboNj1TyQLQiz32sLi/yzYARDRqRT84/e1tTs4FQ9Tu2frLKRqyyz69K9fvQ955TNJoHa7EinglU35+pJB96Eqzp
# DATA 6A16rJmyPvEhxZ7pjzrFmLUffU8GtyH8NEM5ZMxOdWTClmZs4DSTqRMemk5gTu5HH8oCgJpG+oDoLRphPwwnZyxoFMRglpOvJkwr
# DATA d2xfz5Hi1DvPePPIdcwD9tRwdOM59QNhsaHOSuHjaHQ6h89d9Q9FMRvaAn0OxFPOpTRAcpF6g36fV+Yd0VMfcJxGYILdWWbrGREC
# DATA JGG2scD1i3LON8hbB/PVM1+DvfpS2KsX1bZ+xpI9sq6dLcCu17a+h9FIjEYxIMWOTTMpCuEopGs0rq9b7Oe50Lu4ClnrxXq9dWnr
# DATA pZpOl5W3zhb9rTmmFoWxfRKSRaXOZaLWYv6cwaRRoKYsBeF10EdR3SDMklSsBspJNFE+poiQyr2kHNwEM6oER6luNKNgdQ2s8DNs
# DATA OByzoFH3AG+wxJCLVZy/tEIsTtXJucNfLsWTXM4EYygYQ4U+NXjzgjcv33eutKKesaCh8IAJLsb2c9XZLwK7TTuJ00zCbz96Vznd
# DATA YiUtk+fLafnBL4F976RxqxTdZIoFN/XlPA2f+97AQZ0djXeGEdQyAeHUUdS0jqSRaLlIDObSyA/jOTZPRR9iGLa0wF0JQM0SXe4x
# DATA eAd2GDE8BV0jn5a5PN04DSLbMX8Xfu3c0CISuPh6FEHrJZ0pRmSlIssQKiKA3KG0FmWto38mz6g4YLhVxA8qmoLGNEitdUHlOPpr
# DATA puosNeLTsAF6wwRen/3oPdpPjCYqKTI3NiCwXswOhkiEzlCF145EGG+ZkKF8TD3VQnXJpqRef4qCH/Sp8zZKuPY36K6FkR+JqrVU
# DATA HrjvkIHiRXZJ/phQDqgYRdg96ZxHuk8yGs6RqfDizAzXmnj1+BQae+KYsvE0ZZhat45kn4wDCMbEHPmSqgI3/Uuiwn1gZA0phTmV
# DATA kwWm4rrqnANrzFh/hDcSdRCBZKXX2aRaRhodWygTLnzwTKiaglOuZcGMwfZ86DHSJ075pwGciWe71g8lCchgO/D1Tc9EufEe8iwW
# DATA v50JSAnzCo+zHB842VlUWSZ9NxlIqtRPbNQv6ZI7nEx6nrtd3wptvilGw762tXwRXg72zbZ8JqqP6GPeuDDsm3HbNuxb7fKBNnCj
# DATA XzgYExyf9K4A+v0mmfdGLtRsHbkCxvfHBRXSK3mTwL3fY9PQPgbjmm7LSZWYs923ySmgjx0lkStEx/FgGj2gtzheTN1VEsVfjKmO
# DATA B5eZ4FTdIX3rPl7mvxmMzNcCdSEd5gtgXh7/BlSZXyzyZP4F9/328a8U+SJ3CfmFVJivQaT5IwAwZMl8uRs5vsyXwMl8TlzNl/xp
# DATA zz4Fkswf8LsJCrfhhT8DUuZzG48nfxsJY+ZXZNOQQhOgMs8BpnFsmV0LvrjjZEIEtBm5Zyow/Zadr6nf41C2bXOQM9Aw0e4VeeGM
# DATA 3OUGPkTPDoXYHLSWMnNPbsneHBgzudmc6xmumzKzWC5Xx5iRBLq7vkUhceT1sF+8r0ftZwf04n5feBnPtomWQRtIYWNPVcAcMw1a
# DATA YzITY0EEuMz6oto6VcZ1QjjcFumJPTV1YL7yKYrcgzwo9QJr4tweoG7bQ+6PXLapXNmH1Gi3St8sszFUPqhpzr0fGMPTBYbMupq3
# DATA 2k5ZaEPPih+zLvqBHhOG9Kca0i1O5lIj+cvhk72+UfwKBvGNxvANh/CrHsG1LhaTnW2bfIYt5iqQMsWEZmQZpzmRxRy5iUVLddHR
# DATA /SZyA/R0jVGkqa7WMhmOn6HDKtETJ4Op4GJYWBYrg5Rj41ksUTtzRGGuhurAegGIzBmtLfHtaoiHus2M0wR87AzV4wZWsJwH0Gy3
# DATA W92Mbx2jP6UQ5Pu5PJIDjv+SJVPPZshjRpJpgMUEWEyAxVwhLOacMWMzJPy5lu21mueX4lQ/lXEe+DCBDxP4MIEPE/gwgQ8T+DCB
# DATA DxP4MIEPE/gwgQ8T+DCBDxP4MIEPE/gwgQ8T+DCBDxP4MIEPE/gwgQ8T+DCBDxP4MIEPc2P4MI1mrVMrXZIP0+/3K73+c8SHKa45
# DATA b0SH8bOlCk9rvXlUbVZPKu3at/E9nyOdZrNZ6y1mZ70SYa0EGdo8qdQa38b3/HOom62O4bJIWWpZacGdKYelktOVqLXzZVyrFSLS
# DATA SdrNYoCVSvWyAfZK7UqzsRBgq7LdGFZr5e3GsKZVZ3sx9AsFZbmFPPQK5YIBrihlr1C2EkO/ULYSQ79QthJDv1CqGvj2WsoFAzy/
# DATA pWwlhn6hbCWGfqFsJYa5QqnXtttSLhjg+S1lKzHMFco2YpgrlG3EsF7x2nI7X8rlaiFEc2Fqcr84+DeSagHF1WjX4tpSWNoy6Fi9
# DATA XvWgYxr+1CHBPCPFhrrAT6vUny6AeqvtBVBvXzyAXBLajadMwmYBXIRnpjaa5ZmpuefxzOJao1ZN8jyzvvzP55nhazvp53hmSasX
# DATA d3oZzwwEtka94XhmvUa3HLcynlmrW4srV84zM14Ps6HBzYTUGQ9bUhwUnvfCLlK7+VlLViqXLPrnQy5yzL6VwIgdxLsak8JelCXB
# DATA +Y5IWeTJh27Wfc+Phpu+LN8lZ2/H5Pgw2WypqL7J4rQXanHV2feZ2DqSdztXdCK/sHpYrnqLxObeciXvhbHVVfZYHsXABMlCDFfc
# DATA SpGtc17etsVhIbNiN5tbsZ/OTmJNbpdWM9D8PD3Ho+HlVqFOymS5EkBoAYQWQGgBhBZAaAGEFkBoAYQWQGgBhBZAaAGE9nKD0B6a
# DATA 2o1dAOldgzLjZyR6V5JkLvLoHjNCb1fVzbvo2FBndli1BndLB4PX5ImDwauv3nrIi3LbwaC/c4q94ZNT2GFnx7PJGzTiPyQUY/R9
# DATA CefWQ9uCju8KaE1AIDs1rPq0G81Ku3FbonTrm/LHRKFzlzbg9zB7r1a04y3fOuhNHuo7iq/Y6dw6eCSymTudH5R++PpdvOvWgUq+
# DATA 8cKfSdCvlg8eQQ7bqIr6cVH+mwS4Y+JxC3cb9dHjOUY90+090uixctw1P/8I+392pLdCDpIPx8bwqvlRF2h3duLdDoojfrWzC+sx
# DATA s+RNaoeDuyut2eGABTMc+BXyrjYPlBvepGnDzJGvFRtfZwQ8QM52f8ytBCDbDQe3DjSP8r/LqjQm7qYrfr1cupW/gUOwic9bvHdf
# DATA T0+jsj2yyDp39DMoqwRllUVlFXcYOKirBHWVC6qrrBTFvgLVlQ8px2UVQCDiwHYjml1OeOXZCnldB51OTAFcVU8QVJUlMedg6cxD
# DATA WY9kvufUZBeIdGUPSNfwcXTlNTA6MV9Y9fmB8w8WRQFGZ+7JYHT2oQVGXEOD+kxNpNUsORmT3qF3/bw7y6oGDAv0vBtFYfej02SI
# DATA TvSceyslc+8YJnDh3s3RdVK92cqlRJ9bat1fWEaDjkdYvUCdclJ7Tl4HRpaTxVHzvSi1IyS5zWR7RMQG22/nU7J8+4pTof62Wo3U
# DATA cMj4dOq1gJE4NjI+SOJZZA7dO7EYvHNBLeao+rqv/4M0VVEwQ1soYpH5uelt1DUlMNyINvciKIZkY0kwOoPRuWh0ZtZFsDqD1Zme
# DATA a08+M62/+4IakkiKi5vIUVZ/Z3Q6INlogC3engTeXCxUo3+H3dlQuSLdYlH7zg2KWYsyg6GFlIiUHGARo2TaHdgxUCxXuA8wjHLj
# DATA wsbaf5IyQGTVWwXUBbXkucuEw6gDKCn7F4Mp91Is0d8y590WTVTjnmVNlE/GODU2h/0xM4DcFTn4THRaIuGY+OlygwoO2sgvtT2d
# DATA z5ecIPM5b3l6d7iO0n9qwbCj05RtgawpvW+wzg60xvnbYsCtuqs7IXEDzeVEbn4r+7r6GalEvPsDflhjXerAbC08daH6JgkHiTXm
# DATA Xa6EuedDG7Q52pkhHdApOXaHeKx1dcfkpZ8XBRyQ7IZx7VydwVKbsHzP2yv/8ZP/s+FSUYy2yVljihmpSlSQ6exMjTHYdzIykclj
# DATA LUkZhDDt26Pd1ZP5YnSv16M0Hp5WFlCXjQ21XyaKwk8me4UPivmno6MQUSwxmbYp3gI9u3icUQHHPZ2U6k/vkgjDl2A3Pbywdppo
# DATA j51cKl8LtecS2Vtbnb25uqi5THtZbXgkZBYPbT7fE54MBonjXc01O7GWXIu5CQCQisSHsh3j4AEzGfPLuVr0QkAyHv3o3mDEvOrD
# DATA WsOqdJyq6c1L5Qq/QvNETHRIXxK+yNdgpxc23bGAJCRdlNxGLrv2dtH8XZ23puXaXGWPj653xg82T9/m3p44qv77P1XJSoJY4j0u
# DATA HozJMz8lPgh1a468Q1noFD+NyijQNp0Wuv7SxRERiEZ+gC4bU+97WrG1+pIAJZwkOa8Y0b1xEL3p38EzhOoukZm02eS1H30bXxOp
# DATA yCj/rVXkS2fx+h4il80gs8EkxToOL2keO3MWZAie5xd2rGOBUTsQ9YuV6VjzUFd8Uu0L9G5WUvppYoMe54RQH/wutUt5MjAV3dLY
# DATA BRKPLZRqV1+G37iEonGTTD8cqOQpeWQ4IIYWYh6Otee5GZ1H40Kdx3+eD2Tl0w7ethA0g1F/McaxYksFFBvIGkY6HWK2R+lwcIz8
# DATA lMYhfQtBZzK96Yi+qfUIUkGVo7oqsUrXBL/eTItOspALiSlYkrxwOE+k4+DTg7FOVNAvzbbSfVz94PeWjEtkIg1c1Xbdoro14KLU
# DATA Dlmzlr1xqghNFUpOgFXCYWmGYuuxyNgOnMIvputs+lPT8mELiqoz34muiacV0VufmMkdwuYTowkXcmXuwJ5CsBPavdBmLWZu3lzR
# DATA ZWPfXHFXNLNeRwMzC7xWSFjHbzUVPfMVze1IGp4Wyv55rKcXweWSzbaCyyW4XJYQFIKX5cX3sqx0oNwookLuqMDiSDn0WQvYfzHj
# DATA EWdRQhEkJimWZjQRF0z2oJwnkYx91giGm6xVfh4/yTv4oauScvQF/MbRYbG92aPvueN1LT3L553L1wvxULvDIk5i4Ui6tl/ICQ10
# DATA sIrTs3HXRsWoPGZ+N1/MXspjCZjDe06+SHrMSgxWpu6LTe6qCCHIkLFxq1bfxmIVcMhnpu68EcmFOb1TsKreiN7C/Qk6UxpDNEIy
# DATA S/gNTsIGI6lw4/RUZw8zbrSLZOlY9PcHhuhq2VSE0cawzcjHpXYZDC/s20wWeFH52vLuQICZ4oBEdsyBOZ8aROTLsOTkcy4nwuP2
# DATA KZf/LFjKfyVy8skvIxIpgZz86vHni4TLwp1/zICXvH83evJTXPsS/379+Kvoyc9BzvyCT/DeL3n77xSBiduBrHzy94RXAm+Jr18A
# DATA gSm3Bo7lc2CyRan4/afmAKLr65lomZxLTwD3n+wTAa1GJ6y6IV+4tfqgNGCOGTKYiEdgrNOoPies0uDoJ+PSwpFsnl9DsXxTZcAU
# DATA lREQlnkTThv9dQMsC0VydfRK2gEnXndvKp5Q0PWn4hOmCronPjRVklVwTI/YVoGWslsCZwbFX0P0j3GUGwsmQC03LcGt4y3v0S49
# DATA VFvFsaN3pdvs0cFmAUGuz1JD+204hQZdbsjntmXdcZNYBri9dZwgDPw8VXf/AtFyozq42izJt65nxbXcKBEBcBnG+qcY6y3e8uJD
# DATA /Eviobmm4X3bo/tGg/uFx/ZrG9q1WuayIcNcPrN2cxWQy1waOSWP8wnjtlJNAIPFuoQOhcdTdj3k1B3FnYEs/M1SW2p44vCQCywg
# DATA 14AwKPN41GOzzM3pto7MbgQeDlAhufylhL+Uin/TTRGXzEbHBOS0AfGHd2TMM2xcAzFoRxt72fa6gJU0NWkvZyzogpDEUiRSGArz
# DATA kBnAlc90D/6OPbHqUALzkfSyB56ZwBsZ5T0YbCvNhsDADAzMwMC8EgbmxgPMRjOZC9jD12faX8ay35JhH+CYAY4Z4JgBjhngmAGO
# DATA GeCYAY4Z4JgBjhngmAGOGeCYAY4Z4JgBjhngmAGOGeCYAY4Z4JgBjhngmAGOGeCYAY4Z4JgBjnlj4JiVRjUR5tYl4ZjtpP0cwTFz
# DATA K88bkTE91Fu5nlEWq3mqWLOQ4VX9XXM8jyyrtRql5pIMJ3azUTmq1UZ7tRpImkeKOvPAY0UaWQYeqy5A30peXAtItYW4lhqr4trp
# DATA NFr1eCGulQri2mpsK65tL67N1tq4Gpjd0rjWOi35NR/XahluINTf7cS12tpKHWh2W424vBDXWmmbdaDW3Eod6DXjXmOxvtba26wD
# DATA 9cZW6kCz0QJicCGu9dbT1wEvOIRWazSPGtXSSbnx7VYBj4sOtVu/HMQOfamF2Gm37EHsag10G60NIHa9fj0PsasltV4pg9jVm416
# DATA s+4gdt1WN+l0M4hdtV1vNStXDrHjHqo9Xd2wo2vN49d5tLqW2JzZ/Rfj0hWdrtVsqbWhTlcJWc6pbOZLbazzpdo5YRbo4qqM8TXb
# DATA aQYnCmbK1a4v0OHoU+OCk/5Tld8dFw4iG9BYaSkZTitDLU+nM7VmGWXvcsQ4XTEwi7hLi8C59or+gpWwOa8E1timizUm8OUCXy7w
# DATA 5QJfLvDlAl8u8OUCXy7w5QJfLvDlAl8u8OUcX07UGw1KTnyeSPQ39asc3sPX2/ZXBc2JsfnJK++Y4389dxKSh/WEZCZMtm4yGO5I
# DATA 6EJWU/3MFKeaEY17M96mwZofDIDNfBM4jA23hwl3JCd4lgR+uxiKBOM9msqI4HBnQQcxHLRffdA+HLB/gQ/YX1T98MYcvM8cW+vV
# DATA EEXkTU6zjjFCwbKgwDLkj6frtBCf7Tn95+zE6nnqO5mj8iq0EQsqBFsWRizqOJyjinjPAHpEDAG5ijaUSmBOWuiDOb0xsoMBitqE
# DATA gnUSYYPFnuo3dQ8wWec4Hb2LqxOK3Fv1Q5WJEkSDUVdAvZ1YAWc9US5V3Yg3MPvlTDnPoXe0QvBp1rnks2OdVhiV6aLq4VolpUKT
# DATA o/fah1+I6vZ9iIdTLlxOq+vmVyu+/d2YcotOpn+anMJHnjpB0dN4qEfzY1NB4ZZEQoSTIA70AXZHyuZ2jXz+PDT2gkonNp8xSe4Q
# DATA dFGjfDGONpcdtWGsJSEUG+kguAkj4hcga5yUepyKSoMR1ooFTyOn1QezNdH7Dqk3F4gcexEXMU9Iw1YkCmDisD2lEhRgAKUDw2N0
# DATA NB0JBqoHp+yFJL48bb8mkh/oa5Zk4kt0Yt0PJdjIwUYu2siFWhVkqYIs1WWs45XW+JXJVX1rIG1AjITYCD1ZBRvk2ANPu+qaNRGv
# DATA Aw6szh2B4NB6xKI4co4qlevxwPYx1zu5CxnhtlY6DxFcLakhuwElWL1ORPY6B5NcEpcQX35OhO3zLsLuQhbh+vIIaxxNlMvFKJdW
# DATA x1lcY37VZdXakRffVs/UrXOzOU9htt+zOFeWxrl+2ShbhxlueH+5z+2cGGcBuEh7l7y8XhptL9am+thI13NxXglEfnOOPcfeiMbe
# DATA 4vnlIr+vw7CO7vGxHL2RBWw7l3LgZOm95JSIUYfS5B/hoYQ8rntRHyvk9O2K43jmPKrUwVoiJH84FaE6N/6PkxPLvHISYN8z/brt
# DATA Cglci4lF5/5ZMcj3I4izYdldJl5YGci6WZj9Pe4MUtU1y8hUV7Z2pNJYkCJ9s5genNJhmqEcuMFs1ZTtBTbC/dE1GOHBCF9wVC9Y
# DATA W8EOD3b4OrP65sjGmsHONgPxgbEt+CrwxO1grHKt8CQb6oxE6W6mYipDjRM4pV4n91Zx1GHgxyrZyeHVOBHZ5voKREnnA8XM6GGQ
# DATA VZqrl6YnZy+Vhk0J/A4rhZ1FYHTuBX7yJvzksfhQ+YR6U1ffqe5knULw0xpysnUres4/UmxvPkE5y40LYiQ/Wo2QtPmqEMl7Oc89
# DATA XdqoMoTSwt+bLgBTpxAtnYydf1b8sIrEwj99zp2N+ixqZCo34jbs3MKEWVcgZK4M8dt4ig0hAwrT5t3jWKgQ2CStVmzdNV5iEWXl
# DATA HsipRow+88nY+snN5MFvpNnqj20i2eqS2wOpo/ya5Lv8tSqKuCCbfaVhxmScupnIU7FCs6p8wWJ+Z3Ux20Zhitk5/bMlGd1rIT2G
# DATA Lej32MXSyImVyQqPyZFd5Ug9ZL1qAahStCy9aOAp1nUgNCyS0FNRNmbnyrHILfWgzGUDHzvII9crPlURrk/atRVirpe5YDl+uAZm
# DATA nPVXtsUqesRIJGPjL1isGHLGPSMGLiVpSWBZO8WZC8wCR2Kg9hNspOrwlEes4tlys2nJBjfmJvOy6ILRNeOjpW4JB4PvZ5yRis9N
# DATA PGBcIBwocO2p2+a6hF5buV66D76/cR+MCjvDLUrXxVqnsLfTB2cL/a9l22ix0qpRoWkxMiATjnNLon0dvSc9ZixegiHO31BWmsqM
# DATA 49Ry6uG20v5V24p2rv2YiGS6BbbSLpen6uZ3q9/euFs1YxfsK8rrM6mxGajgWjOTVdckdd2b3eXEGotqh9LbIqfjKI7DojR8a5wn
# DATA o6tHJ6LWwqRjRaTBaXRO4aGgXj16XS1micc22t4GCXsuuta3L9S1Wll3GiY9nF1iA5HdCcNB31uoNs41e4exHpKY20KROZS9V3vH
# DATA t2c4o5HCsiZPF16nSFx+bi3bbA/oQq2FeS5HQu1+Cushe7pyXZvCS5Xo9QK8n8pD++L7FDMEZhdyUiOQLfIIzC9AofwcFMovn/wc
# DATA n39KniWxlb/Hn5+SY/nkJ/biMizm10Bb/g4Ey6+e/J3gLp/8jUAxf69ITAn617jyc+FnfiXkzOjJXz/5WwI0n/y10DER9uPfPfkH
# DATA BPHX+PtLvBMh8Kaf4off4mfc8xu85MvHf3jyi4DJfC4cpdyWxu7KdIum5knQENcQX5QMYR1MD3bl+yE3u9OL2iWyzoBaTmLxXMVu
# DATA iuB8rlhngBeuewTcy2fgu8B8QWfKwmKsjUGTqQOv5We+hYPdpiUyfoGg6ftQbZ9x3QTNhUK5OoamVEp3F7cWypq68QAuEDdRtQcT
# DATA d/t9+RpRtGs+pEjYNgGag1SjQu+h7mxMeOY3Jj/oLJkFeuYmZXcF5ExZJZXVcizTYKrL0FwFMN0TvFqcinVZj+VYf/Q+PGBzs3yL
# DATA HJsTCiV0BZYc+krne06FMwTP9DAxLuup+MthIPXmw0Wc5mZVcrWlU2xrz4qouVk6AlIz2AVXYRdY1uZlzIGXYjn12kyB7VsCGxkC
# DATA F7IDrs8M0HpZyAUft3nT2tRVcDgLyZdE000t7EIXmSJ80yoUZ5lzQifG0PA4/YM0kluy9OyU/zIAn30bM0N9ORZfmT5I4LfgFH1D
# DATA HGc24nsWAyKXZsP/SO2EHvflUTWKCjWIb6QhysmanD0gC9+I26S3Z/z4bOdpKvvIItnDpbaIdSpiVGJy1R9laJ2yUULcVrFbRgvo
# DATA zYDeDOjNK0FvbjTWbDQFuojRfJ1TgMvMALY1AQjozYDeDOjNgN4M6M2A3gzozYDeDOjNgN4M6M2A3gzozYDeDOjNgN4M6M2A3gzo
# DATA zYDeDOjNgN4M6M2A3gzozYDeDOjNgN68MejNar3Wa1Qui95s9Jv91nOE3iwsPm8E30ToAwyLUVdlxtqSl90zpRu2s4yt1FSHSn6p
# DATA NPL8wnavn7QWc5lMwEr1qFypf7rXiuplEALB+GnLn2p9rwVOYK20167u1fea7b1ypRFV2nvNSlRu4ks1XxiNVqveTvQd+ThXapUs
# DATA znhfFudGJYuykkW9ilGvNpJFlGWzHZXrzaNWawh3KqLX/LSNyDaqexX80GjtlcutveZevb5XrrULtaWcdJNygXnYacT9uLKMeVhb
# DATA lpSaxr5rYtz0IIw1Lyn5Ot5rdbudJURGrGNUK61PW429GlJSbUclpKkVYTHg0z2URbWGFJajAloxTpq1xtK4gVmYxQ0Be9nc9mpG
# DATA KU+LLNe6tcYlSI3S9CypUVuxR2pEXLrtTUiNuSskNVaSFjznGakxbvSavYzU2OxVerFHaizXu63qlZMaubd9b51JgwHX83Gpbewe
# DATA spaMDyVkKvvlwoy41oJTEv/B1IjE3MiCsOOtt8Sov4o5uaHXv+LFb+lcQkKkoLDv8y/xbpmDWNP0wDPAc65QU+4XAyuq+yuDQhby
# DATA pI48wX9V/S+3WlWrO2xks/5nSwmPaiwizTrny5ZLvQWs5QjHlajGcyuDtSeX1wLNlIpffBuHUygamcUWJkOBAxk4kIEDGTiQgQMZ
# DATA OJCBAxk4kIEDGTiQgQMZOJCBAwkPAxrE3fKe8hR10zHhj7BmLPLxvj3vfpoYf6bgHncMLpIX+IQGxar6Ljf67ZQFydgdKfsxF4iZ
# DATA q3qh6JXzg1ERWYonm+P0etQeZ/bhx7KnEXlGjv7DDssjz4HMTt6E0+HhdPjGp8OLR7TCQfFwUHy97vaNOUB+f/CZNqFdjE/jMy75
# DATA D/SQpQ++cUcePdFUNpmhHurksw8WTz3zKKj0vObsdJ+h6MnMNB4mF5TPdqqW6nqUJo6bIfsd55pqGpSzN1HOlh0lUhX5YfV97C95
# DATA 2/fxd41mNgbFmeIPP9CPz4NetsuDC4pEvrlaJNLkpgpEvslTnH0e6+aglOlBcrNMBMsdVYXnwXk6n1xWTHnOKOAJaUU9wTyZCQUi
# DATA laGJLigGA5FW1KMhDSJMWCZ68FhSYokoT6OdedkseWvDLHnHaoJiTLYZ8mY8pK6AaPVKdNGY5II7c61LOCIrGvXpXcbTzClZIJF5
# DATA HZlzGJr5B00Q1t9AT+YzsPE2Msa2gwvmy/dX54u2KFNT5j2xTLI6gsP3mJPCgQ+1KfYzAgaldCsXJCgzkMF/aNFIlUrGSiijIEEq
# DATA HBF8PmZ/f3JmjZtnWEf+04Z15AOc/+do8qP5YZYfVm362KpPT0Z9bhohpgGdwDGnV2wQQjMyGCMIlnIDShcZNwSllCfeoHrACYFo
# DATA K4hSgtp1h8P4x06o4ynVZ7Ou8IL588Ea7VnbqWoOYX4dHdtLmkMfTCcnrANIM2Y3h4lDx8omOVSaGBt4oMIBneX5mMm1PQwFggWI
# DATA SizTkMr7lIqWxeVn2G4+3LDdSKU2yi0eslYUGUbwyx+J7DX1K8R4mMoZWfr7ScXq9WzPQqXlgXalYpb5QryxVhf018X8uF4p25dF
# DATA oSEzs8MkPEzCN56Ehxn3Cz7jXjmZvtGSbbKPxe1oUSqr7Gp5/TU06GIJ2/2XTK7bVtfSrZTe5lC9EA/lW1H+bGFfpFYYHGkZaJ8Z
# DATA p2fjro2JOWkMZdPitko7yV9Ul/Meky+Smtz4PsyRvQifENaLKI6BVYB1lTPrX8gekqPTMtzcUN2650nOaUNh28htqdLqmzMc3Aaq
# DATA NYbaf/zTP1ozQl4JyS6RslMLEu734VCmLgY0oYpe36L9mUaHamXFM6FF9KjChhnLEbaS2OICQ+robHY0MtasGKwyNzgc6M9q+YkY
# DATA GafNFDXzNL8i2fNIkS4jjbyL3JommeCcUwO0K9CKGcrQFafxdEFTN1+gAjVyhqMQq15CWS0vmGC1BattY6ttob6FtZOwdnIJi22l
# DATA cXiV4rsCaOobHX0Rc2dey0J8ToP32QvCrzMEeM4v8tdaFpZO1FYU27KXu5Zb09ClflwGTG4gZ7/lCnZ7jM4D3dtHXXfmLrgVBj0g
# DATA UkTGl/Ogex8ZX9ovr15/MRsK/MjqpU1i6x520c2uuPi2txlds/ECv79v9X9nk1muSuz82XnRdoG4aGdXzsnmkhfv6tpoG/PVLZjp
# DATA rlRZ5dIqn8gWD9cUUg8RxRqGpSU5E2zibLYn+0617JL2PwNFVR1j7DZG7G0N4inhT2pbCUor6wJ8VervpW5/CRufM27fV2eqU2oW
# DATA 5DBOFA6TrJ8YUK12xr06U5G8dSsdaM1JJt4s8sBmhZMmrm5c0a1vMHULVcDutIIP+MyuxmpvYLWD2aV6fQ9ShZ3QqWwTzsIRPWl4
# DATA hakdjL2yvQHPKcbTY1noFc8xUeR0V+JwvBrwWcfFlFFoWvo1WdiC0bEfGZgdU+iEptP5Mboeox+cF5e+Lfn+sljPHoRL5ugyh/A5
# DATA XP8kDK4vAL8S3hXJWV8//o1BcxHORRbX54sErn/BbV8S0KVorcf/0wsHnwSw9TvcYyFbQGg9/jdH6QLV62d4nO/69ZO/F0IXTzpE
# DATA j38FpNf/RKWJhwG49VzY/2Lce1s3iAqcToh3HbGfkPrm7BghtaaUJ0eXJOp96BnHqvp9KrrhunRhZbd3DTf0kI39KO6wn9LZuqph
# DATA S52h2Hkn4QxhHWzrY9zlIhRQWznTP+sZrpu2VSiVq2NtKe3b8Z9kS7b3Vu/OH4EW7m7MV7BtIrZiBVtZuIJZINTEBLzWOcW1dbTW
# DATA B9hIk/BnxLpe2sV5Khk1kAHoovajDzCAOKtHCBYy6YLXj2vBduc/NgwcMJKKo04dhILFlXyGgYBnC4oMrXOr22ozJd94nhU869wE
# DATA BG5WGN63PbxbZtbFR/WXw5l3jSP6tgf0jcbzjYfzaxnNtTbmku776G5SG7oKRlYu4YL4SQ2z3U8mJt1xahbNelw069Ayj7mTeBcJ
# DATA HRDpg0YzQBLgbTmTRJjX9rGmS39lNyarSNhC+WRxtI1dRsOnMbYLzAPIWzBJdJGihWxKy8pCFs2AVN+H+AulSbai44RSSvcKLsqZ
# DATA cjltLv6NMVf4ZA47F0LUcawOWOg+0hRQsyB1Z8WRovtnMN4+o6cMngpzkj1RwxAuIOxDhBuR65gxvRpd5a4wXYM+NyDCozOKI9n5
# DATA LhSuYxmLAkoroLQCSusKUVrnjkEbTXU2NJ+vbxZwmUnAFuYAAZ0V0FkBnRXQWQGdFdBZAZ0V0FkBnRXQWQGdFdBZAZ0V0FkBnRXQ
# DATA WQGdFdBZAZ0V0FkBnRXQWQGdFdBZAZ0V0FkBnRXQWTcGnVWp1Ur1S6OzauD3NJ8jdFZu1XkjcJZkrMSlLRmnaKZSOSdH0Si38hle
# DATA bbdX53gJ+K1FkFO7IkgqE5QHl2qWWu12ZxlcqqqBdAdTkaAyL2t4bKmqxFMOzLXyNKleu9psLHu+Xt/o+Xan3egse75V2+T5VtJp
# DATA xuViJowqtSpYYo09VOx6W6p3ZQQ6Ezhh5Uiu7ek1ALqqYHM195rNqNwq+0HLhtECnqvVa/Xay3JQcGGFmg82WK1aRoXnq6PSUbtU
# DATA CM7l3UJw7UsgsKQJWQSWtkYPgVVtNDrNymUQWKWkncQeAquCgJoZAqvSK/VqGQKr0mqUG+2rR2BhJrSH3zeatFcqGCvzfqvcSKMj
# DATA ng0xkgNyjvtkbThjfNoE2wCm1rWyLJBoPnxYcJl4Y8DC3XHB7HemeMuY4tkDdtQuzgOXzfmsl7AlXkJdHaSfcMliWyOfiPxCgM4R
# DATA I3/iYwy57Ak3DC5ZsStiuJZ6fGxFzXsYVkG7nPPYRId+Y2/6Jd/Pyaf8ixpMjvgVc1tPVj/vxulzXrNiCrca6+Uq+EY4rnWVd/W0
# DATA vlCZl9XJ+fDcyaVEIXC+AucrcL4C5ytwvgLnK3C+AucrcL4C5ytwvgLn6yXjfLEumBPy2DboU79mXDKVjGDq7mpdxxGibsIKIrXq
# DATA YNAXI9M0zNfrJRo8syPCCt4BsoBxfNtYXmxeMHnQR08PtU92r71bMKa9OYGYsLucXOwq/YvbGqUcbilzzAWC7+gqPnlF7Bo1z6E0
# DATA 5I7+w44+S5f0BQB+iY3+MIsNt1pCXAnZYahmIiNqdB9OvODfYueD5kqX6i7PMY5iPUMlpc63drhHGfNLeZEXPyOoi66GJ6FwtMva
# DATA pxBXSp21jN8kgqjWkvs8tbNnf8Qvb6yzO6QMUT5Zuu5mKbv1MBcZFaNycbAijeZNPA3IeKjVf/DIGfOfvOIC32fc8FZ3ASQ2obDh
# DATA Glp7dgzytt5oc0POHhXTa5LrKtva9iLpXFZ4mwWDyRxfj4DEXtY821EbujubDjHl+6u/0q/cDIivt/78z/U7HkWefvLKO4J4eOXW
# DATA wxWWtzG60RWms/tise9ooQaJ+6CmcCk1haCi8GKrKFxU3f6Zqis4B6ymSMX6PCV37OnjL9+1MtySUjnIOqe05WB1Qt62Z/cz5QGN
# DATA JR9a9+B9abeyzYuLQiufymWHGgte28ueus2YWh1CORq7UuDekZiMFAJa9Xpx+xsnNvEcHK6Wf7dMTsiLYmybm1DUGllKTbioStbH
# DATA 04Ex3QZjYTXCdqMx41SynA6IKJeltIBPKWQ2mquGw5n4qXedgL5WRlN5pKJwlExV0d7T9KDGQSwW/QQ7VMbK2RL5jM7QAbfE0I9k
# DATA YVD0xsfJZ+LjNcoa53KMXoxz8i6EYNwF424j466glBM0s4Jm1gWsupWm41VpaX1HBZtQsc1c3jgRpJpnZJ/rVmy8DpF741mwmWuT
# DATA /prdiWEVx+1tVE1XTxkvi7MsJ7COjBwOxaMtAASuFcvo9ud0MR2wT9NPd8wFY1Hrt139I25xc9sPyruV3eoPMSjaGK2QlDdONbzr
# DATA O/JJqmweQexucX1r9tACAbgiyIbTSSRbSdaAh2tqeJN7WLhzARS8Ukze+bCyqvP86shzyqPyUsZGWiZxNncCZ8faanaNhNl/wurF
# DATA fe1ijZoZCSvWDcpmYvJB9N7Ai8hpoalqVkxIi++SM/pYGDApeqaIpOGZcYS65k6FKxXgwtOnPN0lQ6doTnnuv/3IFRdHRNjIc/As
# DATA DIVpOBjxomw0omAVReKEdkHtrtRGpVARsqmIbyZnUwstrbzrlHNLu8LvXIdmzudqzvmy8y+GhZoNM8FEDSbqRiaqb4sEAzUYqGsN
# DATA z2ct9vrdXCMZc6CbYf+WM0zv6zKpCKDuehRATR0gZkYGkQKLPL4j2YXf2VR6ExmrqcspaqHxIeLFLWfjM6cHuaGCq0TXxUZJUKgF
# DATA FHRUgwCNFe0+EX1Ldh5LvHXmxPESS1X3KLCCySdDBzKWjP0xM67cFZGeIHI+kXBM7HTPjeuWVrOK3MYHgf7o57xd6d3hukT/qQWT
# DATA kTsHODqyY9T7BussTLZI60tefZenY6sYR/d1TcjQ/jqUtL8tn9bYrnk2uO4k8A0WQzNfZTbmypi7q7WxXgLAbnPjggD2h49WE9g1
# DATA Y5XAzklcYhnpxml/ZknsH3HLKFI+nae63Utq4Fi0U42QLudAJHPaFegBN2HE3ECBHWkwdI1i6qC7H709EIHVuQjtQtcgldmj7nXh
# DATA diWhiMomEL0mrVVWhpXEQAQRXjc1fLanRtsXatAFM/g//u53q3M4Vxs1o0XSFevxIvxLv+oAaoUOeS+/ZPQl0b6FUa1aqhBVNX7p
# DATA GWrbVHR8eXh1NlD7/F5fDoVjbjDqwC9N7qNx/e7a7k5RUUp/jGHsi4TvoCe/6YR9Gzl6ybo6Sjerq9+NR1oVKGWdZZ3WFk5xqGCr
# DATA +3xV1ZY61dgtQySW7m5yT0eC8WDvJaCPM6JlldY1pjIgGwSsP0QHvSeKwmxQcA3k2Ve//3yhyqesM4k9UoFtDfPE5t97nMFx0oYJ
# DATA dKbEfBoPxJkjF8xx84QA6Le1QcqahFacNKuoEjCzvs+jBZKfyMAxXUgS0EyfIqY3IUURQyULbStVz3XtF8zI76ype2aQ0DwsrlBi
# DATA IQabFaFejTTYzPzQHCU4MgLZsVbLKWyYpJcaowC9HLa7sq9kWLRLdH6Chjx2PYPpVUfoNVKZSw4o8egtq2ZwudnAyLlD/H1gVbhp
# DATA +z3TfP1o03z9SAh83nIVzzdmrdssh02TQ+4H1wMiSEhqhgyONpl6vZM8T8VXkVmGSb8vOez3A3EnFfFqzNDEvaP3mOrM3lStvgE7
# DATA 2x/pbtZChuaNBN2z6BsJ7opmD+xau7vQTuzE2WJ2/aEjwgZK6mfF9JeiJG1BvBQLbz5GDyWR+AS9fwbS7m+Arfs3MO5+Se4dqHhA
# DATA 4uHfrx//6skvFI33axDvfgLOHf4+/gPId79cJOr54Qgr76dC4+OzXz/5OZ8CJe/JT4W3p+g9/P19hFu+ePJ3eO6PQOoBp8cYQKf6
# DATA dM+h97568tf4+0v+LMS93we03vPgrdGa5vPmdcr5YMBWOtZtwSQ2fM/5ZlT5nuYYLIYelX7EUtD1Df7+wG4nwWn8wbGxudI5+yNp
# DATA 7Vh5H8v+zDUkvbc0Xl4DCjA930vD3Llujt5imVwdSk+rTraS+KFWJZU8Kd7Mnshbc4R78Cpo2bKj+tgcukBW6ISRb8Niwjzw9DYo
# DATA s60j9dSsl75cuh56mdVvhmPYR7Z3U3teurGPsm4J1RVb/hXqYwnnorOm6F85dMBCG4xGPKNDmBAK28GIL1T/1mCAi43qWSH2zk9E
# DATA YOyFcf4px3mL1LvU8P6SLMBcy9B+BSP7RgP7Rcb16xnWtUoWc8BD6z3LpnMVJL1iUu2iiLpUY5GbLIyIqT8kMv4LY+KuQrF0cVbX
# DATA WFXJ4iSB+o88k6RyoB0egGR2NOmlm2DyPmQe6jJWMUbIXnoIZOMukg9vOt8Jq4x7tnSgz6oL3hlDbYlgsFgERpHJ4s/ftW57uJ/p
# DATA lGKKzqRkVAdHSYB0rAipzlaGNB4q7qtLZ7XlmQUaXqDhBRreFdLwNhk9NpqrbGrsXqvdfhmzfRtWe6DiBSpeoOIFKl6g4gUqXqDi
# DATA BSpeoOIFKl6g4gUqXqDiBSpeoOIFKl6g4gUqXqDiBSpeoOIFKl6g4gUqXqDiBSpeoOIFKt6NoeLVG5VOtXlZKl6/3056zxEVr7jy
# DATA vBEYL0d9q7Y9aly1VHXUt3KzmefG9buttskbRHCAkdUFUc2CAAYtK5uK0vb08FSlnQuvWat0q92FgqrUy+DIVY4qzdJJuVb7dK8R
# DATA tct75Wo9alfwp7TX4pe9dmVJyS2i+eqgz1XqpaNa41Pw5prlvRrqQbl2DnXOBbaAias0l2ZAyyP3IfJe5azWswyo5t77jVq30qiW
# DATA FqJcbcD5XS9/uoe01lBb9prlUb2GuH+6V2nbK5dOQLlyCdCdtAoLutMG5oHumrVqtVbbAHTX6zfyoLu41+7WMtBds1FvN+oOdNdr
# DATA dksdD3TXBJOw1rwG0B2b1N56eyOS4cW7tciH+1aCXmAQ72rAhcW8BVRcVRbMsuWyfNDGbllwUtkcWnBEFvz9fljLPPAXGlQj8b2V
# DATA xHAyz5glsKVJd27VxUg6szyPkDNhK7pu+VaBItFuEbO2NGfcwGdXv0rraHAb1IKrMkUC2i2g3QLaLaDdAtotoN0C2i2g3QLaLaDd
# DATA AtotoN1eMrSbD3PTZMuBrbsKUuvxlNsrt76p32TJUbBcBnk2mcEHJvezRb36Phws+zKT3JGLt8D3ingcFe8xTrRjaszMj+X2ndw7
# DATA bus3/JhKLzKbvMvteDtlP5SP9TCZF0jxnYVg5NmFI2eWIKZTQHekIxyiDoeolx2iLhzzCcepw3Hqix6nXiN8e1XHrLUViB1MvXZd
# DATA ZXXHrJ+hkMd1UBd65ni2qRn8Gu0c3jKStrbZjcWBkQnAm6eyvsl8z5gFeRYDPKoCaTDYBvH966ITt1jIWtR+ebXwrY6nlGJ2wxqL
# DATA gYeqNf/Pia593sXXXXARLjeWRbjlRbiyeXxlUCWlTeIh0cSVcyJpHsp0e833HAdiIYZlL4YtP4L56K3kPbxlWlTiRIOeX9zDW2Ll
# DATA yTAmAC9OTuyBZJzwjlUTSY7hpzLQse1BzHF6vCs+TbTSIb3+OM5NJU1WsgF5eWoUqbde6Vxa6+TcOJqhCbGHIBAgzZwjG2B3QqPH
# DATA hGSPgwt/Qmoy9BW57i5TKpFgGolF7IkA8DS4KDDKMmqPJ8kiXbs58MUAaLKx90tBDrQd0XuYvZxwhnQkAAxp313uDjYJYrSzvuZ8
# DATA QMOLc7A4QGKDJbvekg126wtut14UCvvM5YFkwdxbCF40+oY5SUCh/qQium34Bx05RkpTZC1D9ZmrCj0nChxXgU1dUEDaNjl1iZrU
# DATA cnjqZkqIhfrHrPZpCiIi/eaUaTXDuqi2ZwrSsqfHToTmqcKpLD9VbLGE8yws6fuSLiAUYKPEfGTsM1YwfEgTYygxMK1JeQPFoJPf
# DATA lRucUVKU4JY4fyhirxpl6DM56sJ33ERtIHNARFX1jCAavivK7BIbq8qes9Cs4r2PDxCDlEHBCuARjDXR/oALc+tjfZ/QFRNr2aaU
# DATA 9GzE37ESVz3MbhkbJEFyb1emfLvRGTfLqqoTe4zZBJsGjtjKPaN6Isqio0hABYb6siq69oWLMX6JBGz8PilYmsHSXGZp5sap4DEN
# DATA HtPzDNRnL0ypMUiNsiK2545EpU4aRCZPiW1u05Uiifumnu+qs2JXByPqzrEZcX1aqGDiWYl09c60K1lGvBgF7F2xEoy6o7ZJs9wo
# DATA YbLnOxbsJl3A8ZAbGFQgO0DBNoGCqcXlm1ar7nR+bqG72C+r77cqnZKr5vPqu62MZ978uPkYsSz/LshxKUODaDXKxRaGolz+Eocs
# DATA MfMT1+Iejyxay5DrG+U61n69lYwKNvYfWjfix4khkGEKwq1yQ2zqPI6597eDetHn1xnHS4bMPSQp1zz0VEcqPQSNrVOcMFYtVWuh
# DATA 49JwmG6Dg3Mt+Qf+suQfPLAgK+Vyr1rK516t5eXefVmoYbKlrzWZRMVSAp1nIkep0ph6l/qFhwnxRdysG5lDuCpUuoXcyrXBi2dY
# DATA fXWGeQ1a8+xb6FMRu3enMpU91glMlm+VQq2rNutevs1oSskymRhOgzE2Kaa7Ilo6zE+sZMQQWA9qHmZXhoLnJmEn3NE4vAF517hA
# DATA 3r3FKjBVWYlsfTCXfYVqV62UCtm3K1NpMVEPtSjg8FeZZCH2aWvkfvQetpRzK69dGhC92Wxp4GnyzO/DL5hl76/Or2w0MAi/yYPY
# DATA Wtc2k94VToVyI4juU3rhCWwOZ6bDwn2Ahjc0aKeeqA6PICggFeeI68DRhyoULEwrXnHLJ25VJsVAj1wXTV626G1kmz+YXbimVVZn
# DATA XDYwasY5x0DeQLN5eJ9XjddlHEGa7lCXiJVsXG3IniFUVG4LFBcCpkvGEaO2m2Dkpa5NIvAlDd9LuLHGeyNmo2w5v6kIrxfFIZFh
# DATA vPqDGSVmfY7X/wuo1s+A2fqCjK0vo8e/BXjry8f/CrIW0VtfLAK7/ht++hV4WmBsPfkvvCVSJBcAXb/DT189+emTX+wyHISJsP6A
# DATA 30D1+jl/2sMdQHg9+Zm86UsQv36G9/5E8GBEdhkC2M/w9d8QIH4KzK7nwaWSQf3YZY58HpD2IemAPlA0SYsLnM67M1G/1w4FGZbM
# DATA FL54wukffIzigtR2Sxdqn6fPyQGgQok8RQ6jbESV7Z5do5E/iYdrMV7vcGW8B+l0G9PA8fJ9LaaDuG6Q15JSuTqSl6mF2ZLRfVMt
# DATA hwPEc3pWvF9ro735O7lKuk2YF12GJiaqha878xMbrwD02qzots70up9koIOMBTElJNV2WY7KISWH7TjzsRAKVEZYoAruFDE9P2f8
# DATA uh99e9Czs2P0bjq9VueUSekC2ev8yrjanllsZc8K7XV+KgLaK5gD2zcHLO3rclbAS7Hacl0WwFUYABuN/xcc/q9n9NeKuZALHvTr
# DATA hjWqq+CALSSfUFOuDaXCeV+fsl2pgVS9kiQU0/mdmdkaIVsgRCRkEE/dm2xQknJdcGJxGtfBRmSwj8TXS38QN+CkdL3BPzLcNZYc
# DATA BrRBb87iwx4WFiONtSlqiKwh9zLMk0TYmgJuxwjNAwSqLg86p9DG6ZqBZAmyWEDsWLGYw5OTWEeVLJ8xdC5D02zZVZsFL1Y7xIGg
# DATA AiUsUMICJezqKGEbDjkbzYE2NZ2vdxpwmVnANiYBgRQWSGGBFBZIYYEUFkhhgRQWSGGBFBZIYYEUFkhhgRQWSGGBFBZIYYEUFkhh
# DATA gRQWSGGBFBZIYYEUFkhhgRQWSGGBFBZIYTeGFFbrVHvy86VIYc1+vd95jkhhC0vPG6HC/HzBkdVquXVUb7QLtKkGesdWsow2VW1p
# DATA DkkZaRnURJFSSVnlck6pp1h2lbJfeI1c/rt35kKvt8tXGHq7kQVea+cC11RlgZerDR8Clgu83W91Ov1i4GBfbT30HOitpiw2hZSV
# DATA Gxnord7KBZDU47hVXWgWeBzktNZJrT6stKJy8xwC2eo60bwEgEwamwWQabvNAcjqcbuxAYAsd4UAsnqv2y9lALJGt560Sg5A1u13
# DATA K73EA5DVa912+8oBZLaBroVPwRtuKWS5+93oaBcI6pvQxvJBWN5Y1o/bnFpwZHqPdrgos+SZTZcF9hvGAqn4jofK/pI14bIYRLk3
# DATA 5zwKahnwOZm/OG9SuQ47gSbVEo9kxXkkNVOKyyxLFvrqCy+oHNi5FnrvcmaXFKLfEntuGRet3W7naWhcZV5NKcuV226hLNZYO/kb
# DATA C74H5z4MGLKAIQsYsoAhCxiygCELGLKAIQsYsoAhCxiygCF7yTBkrAsIpYdd2YksE/XulnbF6S6fjmF2J+ndH/xwlw5VgDjEgt1l
# DATA R/sBf7rLKnngKrScLqN1NN259XDQ39GHbj20QaOF0gSJcSgGOw1Od27tmVcd+MEfiKqzPbixo9ED/AxdAdhn2TG2nuLEHnlzHO4j
# DATA tO/XUuSxjzXvZfrxFJIqSh6YGE93TG9FfWJNPxIw7r1699js3k+/ScPuAOlj4K/ht1sP5em7xwdyJgNxwo9/ItcQj6WpySXYZf2B
# DATA y/ADrXWc0Eujz2oY8vxdo++MvDdIOHvyxyk/Rx/xkFT+/CUcchMheCA/BhPNPrXlDx6tfp2Q3rrJALA6JHWPacZuYZq2hLyZLEFM
# DATA kGRXL9CQJPX74sa99TCrMN5ljbt/HzLO5+JlNcjEkrmqOWTGglsPswxj0bE4B8jGwWuGnCeSbkzn4NVX7c37x3OYJg9NzO/onTxl
# DATA h/t2JSKYWH/MU3f/8ZP/y5xpJDZv8Gr5FroYRGIh+L3yrTVh83ikH/aHPC4pyx+LoT/K6sIjU0dkMmnb5GJVNg8c5Gr/gdazu5zB
# DATA 2qrn3bBbqZfyLQonMVVKWAl9Uh2kleHCG+sM3KzNm6emPEN63lNSvn534dX8LAcK/cy6JvEhVVaz9mASxajYJLk54JJoyRkUHN2d
# DATA nbk+1dZA95iOFbdykUaw4GthurgsUK6k4aGkkEmBGRN0Ji6pMxH0JV58fYmLkmRugu6ErKzk/PXrcTLv8xA8iRwUX7UHp+NDvgqb
# DATA iyZTzMzWMmVuomjF83OE+ypIM4saG9tGzSwTMbkkaybKLRFplZYVttfLJSsNrJhNJyeGl5lbKOCp9SQT+fCF3h/AKttV15Nq2TPy
# DATA zvLW1bzJMWeRhOsp6+FoPp2J1NfAvBfecHmtSASoOoMTsV8j9HGe8ugLdEQ/13CCCRVMqA1NqEL/GkS7gmiXN/yuNL5ugpjXm/MB
# DATA mVp52Son5fUt1YXymxJHnuNkwoZ2ejTJjVCKELAD2H50jyI2LDrR1Il1LmzgY8kDNEcsF/apeEPRbTofVEJqnCQ9ixm7KD/FRdQA
# DATA H4ycNqXVd5coaQV4yibwlNFEi0707s3ndUCUqbjRVAJfP6++m7t9lJv9lnxafac1dwxfSD4/D+gUP/cuqJLfouG4Wic/K4scy0K8
# DATA elYcX2ZF2cjG8QvuwcOjrDH8SGDvIuFhcUnzMYxH0aLKNkyzPZ9MBqJt1RXzMLIn6Gk1zkVs7ljke2lsIg7YS7MNysBT5F/9Yvn3
# DATA dpI+iMTZ7qEFqI1r4E4uvSIZp67wVHiGvukAZgzkvpx8oITH2+ZDYroF1YjVASkDEW/jKYioN59acV0MUtthWmTN8KJwhsr6fMta
# DATA tebbmxjjdd+fMHWAkrP5Z2wr1DmwCVYJGXL1aEyWhealSNPpYkJq6F1wbe9HfyFAjKR7NB5gBdApKKKSYkJHVgKgWezwY6mJzNeZ
# DATA qbhbyM2sm7poXp5TB22vpzn5MeqOqCBaqWaHIXWZhDRKFRIL1aBGHRIeFi6WrqcLpqzJvVhkFw3yD8saOsmUbDcack7Uu58fhp9V
# DATA C25crAW/GQ/FjjBThcRn0dA4kAxJ58ecgCGB8bRzZuYGXdVZ1J3OAEqxEjJ3RY58athuyDVANiiiyKkWLAoQUMCZEyKsql9Oz0TP
# DATA 0E3CsZFsGznoj30XrYCl9VmYDaUGtsLKNXUXLQUX066RdG3s7A2px03DujGpPMioUxjYNNW5gwLqjqdSv5hlogIqwoeo1NSBPOFW
# DATA MbPH5sZCVV4g10YWRPBrBL/Ghn6NfE0Lbo3g1rjkmtBKF8iVaZSbKpujv9IURzV33o1nzspY590QJuNKjr1s9JZlDu7+NicX7TU3
# DATA 6ZVdDf7I6a7YWa/kUnY+kjtD8A1ymGoaxD21C3IOCdnVgp/FRnK9zo7ZnnLL+EVsCx/Lhn6+QiNlnnY9o/3u5vlVPb7JYQCHf2m8
# DATA yJk7XsR5Hr2jpOfkkmM5mrfadyKbZCQlXpluHFXztIuq/e6iWjk3qhC93DSquu2HkZVP58XN3p7Fzl1x8asti17Zi15lTezMqqDz
# DATA Z+m5AJn+kbd3W/YpYqvabb1RzI/pCH4bkVbIspDHQvw6mF3K1bljDO4zPY57W4PIKrLzzXjtw11a4cBRkwiTwZ5naucU/qEgby1D
# DATA QSz3OUo6kI5OGU5jDO+E7RzjURhonIEZKlA2i7VASkMnNJMtpaS6vb8e0pJD8mS4JzBL2bGFt/TIw5woTZRelN2oN/gxhKEpf073
# DATA ynieUpA/PYPtOxmlmRfVj9lRMjw+Z+G4UKrZ4rHvV82WgTX/dc8WHv+AH7ISv1RgupVLG2Uy86qP2rBSYi+HVe6xDrERcUCTzqcd
# DATA /j8CL/yCtME8gxD0Qfy7SDv858efC4/wd8AY/iZ68jdP/hpEw6+e/B2e/BqfDLdQGIckFmrgEnIkQMTPiVEE4vDrx79+8vd46Cve
# DATA 9vXj3yIc++RvHn9NXOKXgkFEkIF5+DzMMFz1yiYWUuFJPGGO4pld46+UDsciMUQ4ydGdNcKwiD5AKSqNgIaVI3igJ7VGz/EgwTGc
# DATA tXDDD+02BgwAglYLaENvMmEL7LrhhgulcnVoQ1NH7G3kbFjijvyycD+3r3gd7v1J3+xp2TraUCKQAxsOUqnsAWu4WbFtHWv4zmfg
# DATA 9UzFiavOEACwQRUmeX0yE80e+GzZ90vfle3zksUvbozHs27/E+IwH0lPmeo2KLpQJrPYrmXFY0XHLAANz6+Cq62WYst6VjjD89MQ
# DATA cIZhpH+Kkd5yCy8zwL8cnsJrG9y3P7ZvNLRfcGS/noFdq2UhDzxm4bNqOVcBJyykkisAJAEZzt+g6yXWnnMsJihWl6aBypG2ZjdR
# DATA pywe2Xyt24qtRDetpLF4RYv5tiGR0HlZs9hhV3NXVhxlPLaoOOHHSS3pYa49Tl30kzmODMQjwb/JkJ/AbBgAS4T12ZxNkLMAks94
# DATA sJiB9xJ6o8yOarNWCOsBxfk+1twZIbHtsPgSm7qsXh2l1OnauinqzvxM61egFQZaYaAVXhWtcMOhZqOpzaaW8XXa+Jcx8bdh4QdW
# DATA YWAVBlZhYBUGVmFgFQZWYWAVBlZhYBUGVmFgFQZWYWAVBlZhYBUGVmFgFQZWYWAVBlZhYBUGVmFgFQZWYWAVBlZhYBXeGFZhvVyD
# DATA C+mSrMKk1y8nzeeIVVhYeL4wqbBeBqmwdLLXbn9abu5Vm1Gzjn+Pqv8/e+/aHOdx5Xn2a32Kx+31AhABsO5VIA1pIYq6tCmKQ1LW
# DATA 9FAcRKEuQElAFVSFIoWWtWFZ7W732tHa7u2IjejYGW/HbMS+mRe0bLXu8ov9AsBXmE+y//85mfnkc6lC4UpSTHdLQlU9l7znyZMn
# DATA /79q6f3KSlSKaqWoXH+wspIopVZxo9zqpjF2eFYtF2NXyZAN9aSfAvxWkgC/armYIvhVGnFd67G1mODXaXSarSw40eMDNqqJx5fK
# DATA K8nHr5QnPt1lM/H0SqE65enVEz3dr5FGMapU6g8qKzsYWpcqKw8qKzOXdDELI6wXo2qxvlWrVlNPaVVbGxutXBTl8bGD2m8sdlC7
# DATA oIcdrLWrjXr7SOxgs7vRrSWwg238u13ysIPtWrVeddjBjVarslHxsIOlaqVRPnfsoAtTo/D/5kzr9SncPrVvo4xdZM3x1NvcRGmW
# DATA Xq92MNz0mouavlyAYdXsxJUytD5uLGZekHK7+0ajrZDkuhvmXlSkHRDV9B//mWKdzlxCVWs6sVDUyE0+6oVm2lDxsIHJxPrBBXZG
# DATA N9tehTxvr26mJLNWou9T/mX+8Vfc04mDqWJdTJfJFLNlapbFngjAwQAcDMDBABwMwMEAHAzAwQAcDMDBABwMwMEAHHzGgIM+302z
# DATA rV4MJaXJUXEmf+H5RuFSqbCIlaX56aFU4YIu2Szm67oekpGDbuxkl+RXculaO3xwJ/r//s9opcBPbZz/wdlXJIG0NTz3hdXCi+C8
# DATA iZa6nKOTjRo+BD/qI5ZlyYME67Pc4RumJYIeKa4VOl5zY8QnLri7+Je863X/KJvmDkqke/Qjd65E/+NX/52JyeR9vlwqXNJvRdyT
# DATA QwMfaVFmASEWznYfdbY7nOn+oZ/pPi4p7Ek4651ysU3HhN1g13B34GQvm72v7ZILB3usp8OfnqOR50EBSx9mP2sGWFYS4KQEsKS/
# DATA 1p7VvyHULm0I+ppux+navEzXI86xD/DD6KGc0b5FJySblkgBbTV7OA9+B0d9RS7QCL5rA1Th8vGuHk82lZs4vt+MpYx2KdoI+jDP
# DATA IseiOSmFm0w9v9ehqdx0cju0iS5e6eYxnYL1elAwhoIxlDaGMiNqEL0JojdHmVFPhhjOLW2vQrRoDxz+4t3BhlPEue20G9ANsR1t
# DATA yF9GQ83gI4eYFloUt+jyYlWSGDWJX6V71OJxJCBf5DtUh4ZuyG1fuyVHM2Vm8Nddqs7QPxYr2fg8GPFdqGpHwH3NhvtCVqhPYrK+
# DATA J71mMuxL3I4qCy1/Tr5WwnNlZLkrfz0N8C6vLI7JXbkzhZ9kS1WJK9fYK1C7alspcOXuw4GKNQ3GFIxpUo5FISs77ClWIpEtvCle
# DATA KJVlUvMQ89oDepH/hvIs2CtLqBepShFsv0E83zUpCIPW0VSN+q4YyvbMqXYaszrIF3bOCkC7jTe1SeIMuhKzUg6cG7ihLAWDGzxB
# DATA 6NPxr05cc7dnrrnbesBcrXRbdTdoi3AgbAobANWxadS/R0L6gprPVswSSqLDWH0i6aNq36gCXaSuWT4jPYYmLkpGU3jBDVhgaNIy
# DATA 2h3snb7KEjm7uDqLR5Nj1tmb02hlZlzSOnuTAkQsx40BEuQDokSayO6jWEGzTWVkoXQxiPPLAaJ2+46n1cW+vWhO2cltTyXheaVu
# DATA 7khNPxT6mzBXXKeT2t8Yj/ZPX1vJPD0F1XVz5uq62SS4XTYzMNbHPKrRlmrpu86AUW+T/nAEtqi1v9GkghZUu3a0Y3Fx0JeniUYd
# DATA MGp9hoZR3eua8KrEAY8D9oqPE2hCXJlp4bfTV1oyZxdWafEsfMw6uzu5zux8bkZFVQ7kd3F9qT+CcficBtCFRsoK3FZHjMgjt8w8
# DATA Id64aE3qtyv4LgxCFCHjvKeWJ49NRbtjOTwn4gl9ol3OYNyL0/7k10hp1hq52THKdZw+9sxPhnCp54M6doLR7qTWhgr1DSI53sUe
# DATA sK+ChAoGNL1GxjdZWfMBNLtlKuuNrJHC2lX9uzPoM9mMnKiaLpYwdyqMybPgZ/MeERxtwdGWdrT5TSr42IKP7YSbjRN9cuckOK1L
# DATA cl3pcQZk46aN6VxsjxFqcE7kuYQny8ae0N6XIGtuPzUkbkZWwub3I0Bn8VPccOV9FVPjjkKd1WbksD203jIH7pJ1gYnam2/tHAm4
# DATA 0wfEgDvz2QPc5WLjivq1BccVZobcaTQP3YX8QxljSkGmSrGUVcqBaG6IvYf2CRmfXb0g2C+GtcNFBGtK4ovqhclevmJRbrmLYLIx
# DATA cxffhV+m3FaR217D1fv+PZXCFDfhRESdNU0ZTQtLbe/phdT5rruH8Cp34KTHMN/ZX/Yln42usw4CdAjBfViUngb/n87JNmAN3idr
# DATA unPXGYMF0sTllUzceLRzx6tDQ8YW9dgbd79V15YXm7CzSACXqDAEmUm783o4xqixhV+amNxWsqVSb9rIsOMpVoUdhyuaH+jQh5A+
# DATA XCxjmahm746HBL3rxvZgJPqpnkD2DBC5H4jxHCPkMIp0WkOcKfcQcm/Y75YOf33w/eHHoMMBInfwxyw67ve5+Dd8+Bx3fQLk3Mf8
# DATA OsJ/QJ4D/I3/fkRwHL75Gti5v3dIuC8PPjcK6VT42qV2KqbsgIl74k19scybkWsz0V8hjDy63u7pWSwVvTdxJbL67WIbCcTRRf0E
# DATA Ge7ttrP+6fke76rvlK4EdZ1t7wtdd0CXtlJExWkQb1CYkYd3Ad2Ah01FyL1EAQ3Rmojk38qTCBy5eEXgBoWL5sjlV835weSwESbv
# DATA 8ODU0l7t90fB5K41VRL8PIByEnwF2xH/xZygrivO5uwwASg3W9WdOVBOy6wpZk6fg5uuq9xyyho2ZjG1owMULBfbUGSDD9Mbx12x
# DATA tjfHcKSi02Bse7k3em+R1g/uvnbrLfhCOoaUwePvyJtRhRmLDUTX4t4MtLn8NjrZxMntg08Kdi4/MwE9F6yHc7IeLJbuxEbDM+FC
# DATA vDiD4ZzshZnMhWNaCxdnLGgjzSsMZyg8mR3tPCh2XjEQNMdNYrgvyKGCKeMmaldCspqfUCxwZeyMOVxzA+91riBa4rAQSZERyqXV
# DATA 8Wd8yDzRQaHePxbYyATbY6ZHlcn3XfhM6CYdjWYm3BGkNTK+WQsTQ4E8gEU4VD+H+bWLtXJPDjhIRNAbg3cxo0WSPajKcf98Obpt
# DATA 060HFAwsLO0EztgtelbAIsicpoWQzFge1MWhdPAWChnQEyk9yXtf3TUSy9npC0eHJ+TZuwgiM00CpRqYd4F5F5h358i8m3H2OtHB
# DATA rmlm+YWvNM7Co3rSdUYA4AUAXgDgBQBeAOAFAF4A4AUAXgDgBQBeAOAFAF4A4AUAXgDgBQBeAOAFAF4A4AUAXgDgBQBeAOAFAF4A
# DATA 4AUAXgDgBQDeEwPAKxXL7XLp5AC88lMFwMvbgZ6Jgufx4koxjk5Po8XlXk8plFYbieKqVFfq1U6KrFYqoQIqU8hq3qtXTvzqRmmj
# DATA VCuf/NWl2olfXW7UNyrtk7+6XD7xq2ullXKlfvJXVwqPra4r9cdW19XKY6vrWvGx1XWiX680LrLAE/36eK8+bYEn+vXxXn3aAk/0
# DATA 6+O9+tSdq/DY6jrRry+2rhP9+mLrOtGvL7au/X5dqtYussD9fn3MV5+2wP1+fcxXn7bA/X59zFefunMVHltd+/36guva79cXXNd+
# DATA v77guvb7dblYuVBTYeXErz5tgfv9+pivPm2B+/36mK8+decqPLa69vv1Bde1368vuK79fn0hde27HiANUq6Xtqq1woN69TV8TDod
# DATA 6hu1aqWVextQ6HJbuZa9rUJHR/045phZgHhw+WIt8chio1wuZVNSLVQBga5ulQo75WoE10khVRob1U51o56LZG+ciKZejmnq6s/x
# DATA aOqNQrNTrSVp6sWVcrFUTdDUU3x10tQ3OiutbkxTr5ZqtcqGo6k3Vza6zUJMU68Uq61S4dxp6uIMXtqQIH3n6dTNdotFj72tDXVY
# DATA +/ekgehuKy5v280GatQlQJPhmcJEz0Y71uhn1dfIQbDZwjJqXljGRKC799TprHWtLuO0rLptF9si5FjCVhMnua6s4Ef+U4hMLcLh
# DATA 2Rnu0AU2YQu2lHnc9DKMHxiZUFMbv6bbVu7X3ZzoA7PXa1uY2wYwsaCxp3sxdaIgub1dmAxb92tqijs8r62Jk1v86gGqHqDqAaoe
# DATA oOoBqh6g6gGqHqDqAaoeoOoBqh6g6s8YVD22GI12w/yCs++QawiQiPZHLPxxVYlVMmSLrby9L7hyFRVBjFC7s6roCnypYbbs1PF3
# DATA KjKxRBtkFX6WWlW+5SpPZdMQYmLY6LI0Nohz8xs7pQWkM2F0QexRmG21oQ/v7RjYSPxLTV8w2GvzyVKZ/MBmLn1jeYSpuoNgt1pl
# DATA gcYRD6rMX773jvnfldUf/4j/Hcpj7l/eRNhv5HHapW6jLJyeqgKrHz5A4BMCM6+UFqGPi2U/DgMvUjLuSvWje5IUWca6tNy3ePo7
# DATA 403oSui8KAJk0e21N644bHyr09ue5xsupYvneZzvFJr8q72XFFr/ksj/xDq8qafoA1QAB4t8PsLy46G3Lo9EKJp9JAdnwxLhrKCC
# DATA F9TUU6FDeaFpM9TE26M8HxR3nJqQKglRssUA6aUQYg1ZfPviNHNKCrjXnWDJfugWGpRIS8nT4u64kS9c5cxCx1VKI4diHyYDVHLx
# DATA JW8kxToRwHOQEOgIOnVBp+44OnUpMZegWBcU63I0fyazLJ4UJTsE57KfioZWMk1Oym4tKem2OaY0LoWZJmm3GbBFn7zZXqtnHs31
# DATA naixWrEqodGmJemSaK2MHJ27DppStzg1YWixCVdvuJWb+rnO20YxLSZf0QYeCKGeGECibriNsyQq+nsiUK+PG1HLN9I53y51r1Is
# DATA llpTRm2OiK3Iu1NwnlS2Qpo71MZHVno0ri2HUI78Aa+xpzCAlpX14kjlbsZMNUmpT/L9srGLRG4vVro1U6PN/x1nSEXWkKJiHfE+
# DATA qlSM9bBST0wJ9UTHYjn6OWfOzC2trTF1i63+mDFXliNZNCQmWsUDKwBVPbWLCapwbFHAuKRCn47cHGMFs9JjggVUjFe5swSjaSWy
# DATA ZoZ4LREzqktncaWBbQPDNpC2MhiKmhzVz0bjXc7QDDmmnjPaGkLlvfEfKs0KV6BVKPYMF1+7+6ZS7eTSfAjRNWdR6QSkqaevOrrb
# DATA EUemTZuAXZueKSYgYn/KkbbV25uWbXk/3/YuDpPBKzEWwSKFRNuM36AHJfJse6sKKDSopF6g0lBFtAtJ4sbWrtScSMk12xjCe45s
# DATA YwTlbAZUhs7Cn+wCIxaUs6wbAXQ2417mTDWh2llTzhQDxpztwb54fdOQNVUG++ELnMWzTjBQg4F6HAM1mKPPjjk60cx8woWV/Q3+
# DATA LMJsO2Gnao/Bv+E/5oREW8VYqPEtotdjUFhPqvzy06UmehTQwQvlUNychMi88FMM0Omeao+jJYK8GoVUkJc5atbclk95/SV7TEx7
# DATA P47593QibI72+y2bHKO+BNZE+pSZePBh80wQ8vbulQ+SrxQEzAbSWK3sl4zNuGWVp6V8rDEmBlu+eLOxyqw8sPA6xrueLekYnJjs
# DATA aY/a5YLDfCUNzKQ56jn4UviKdFt4adxjy8/qbWujyBC7jiR89M2LES6Ad8J0aW7A6jaAj1R/5+lX7QqWAAz68Z0dBX6jNB0NWbqb
# DATA aPk2DRH5QXLVIjLgpL7vdgZQFQagUfY9WBbx+kPUzAxxUWWSEzrhScMRoiBMmunczlpMI6Ulyab2bHLN4s8Z+1w92Po0zDRdYTAS
# DATA QlecgiXhKsUMVaa2pyTs1hBGZGtvesKuyX5DNKLFv2+TZ77UlbRY4FGTTUnKiCX5cCiq2fCvYsmGn3DCd0jqzZTUXNPFXjY1z6BI
# DATA ceAmByv+pFZ8uskFP3PwM5/agJ+4XDg/P7Pjiad5HA6r9kRivi6Cv2x3fvEDSNMatyO74DBlEKQ4sr7WI3jG8WPcuOd95QC+jaMA
# DATA zMWZgcbO6H9bhkEmLAkwthfEjGW3TEhzhc0uO38zjvvJDGKzD6/LPPlz8rWsdTHbxG8/hVGczZnspbvc8ZMgJoxhPo+t9CMR095j
# DATA kmVgv3TprBxVLdVjcKZl199A/5BU/YIxIeivKITpiXa3e9hp+03Mmz4queVZUyuBHPEABiryCGNHKo2MzvFR43vtJGdcP7vUAekO
# DATA i8lu0/hJnYFJfd2ikmWAGHZkz8J6pp9eQLXbK9ABeLuJsKEtDooYWpOMapf/NuE0YnbJHoFHGeLIPiSZmQhpHWWWozV+/QA7cIlN
# DATA MrGEwIw2uxmR7keYow5dQ81kgEdTATb7IwasyapDVmxqRMlehTGUhs2eoTeRJd3c1ZE6VZ+xA8WMjnEQSaJgPfeIQ/JkuchxtWsZ
# DATA pXBMORwm2WFLg5iEadUedBQfZVZ+ETlRD9nIUBiCDG3tGbyPm4WO5mT/0FZNHjB7PAIuCl6e3sBDZh/8X4efHHxx+FtSrQ++Ofwd
# DATA iNaPDj+NyM7GD38CIPvTLD37XwDH/hbX/ebgu8NPcfXBF7j5z7j248PfLUb463vc+UcQuH9FijYfrSTtj/HvLwHRJkcbPO2DP+AS
# DATA krS/inAVed2/w2O/xGMf8W5guX+Ln3gnHgEGN94GLPfhLwNd+8lfEGIQG+x0lkiWU0SW5U7JWIVDbwLC25ZtYNktv2VmiKa1aRcV
# DATA CSbOKZhxcD4ZXpihXWH0G1qovbDBYqN1KkX7Nm/CGNQJ6OzEei8eHi4anu3VyPkRs02rGnkrPflCGuYoffUGzkbFS1J8kMa4Ac7Z
# DATA 1lmisvFcYVf37ExmQisyi7pnlJU9Q6WdOSn72taAOvVNQswxp/at/YoCFreTIUrKaIJ6y8SAq88XFgsGqQcdHKJDWrckTAr23cj3
# DATA UjVHOhra4JTjtL/JFkzcmx4X+/rIxAfsdZjWTzmtW7z18WbzZ8Nze4Ez+VlO5DPN48eaxi9kFteW6LIeR/s+1q5yHoBql0cND52U
# DATA PRm8jcdH6nlRIymRh02RysCBG81Dl4GQW7plq7vPWJ43lUw73Nrf29qJK8yLhWza0jDIYk7FsxCpbw4il1wF71rmsqQGjGXtNflw
# DATA Xjhm5EcR6B4pmVgUnXULy4yqfBA2qeDMgEa+mnNQqWeB6QE7tR7iXDlANsqr1RupPoUt0hadEYEvHfjSgS99jnzpmaaUmdYrMxq+
# DATA F2O7n8R0PwPLPYCkA0g6gKQDSDqApANIOoCkA0g6gKQDSDqApANIOoCkA0g6gKQDSDqApANIOoCkA0g6gKQDSDqApANIOoCkA0g6
# DATA gKQDSPqJAUlXSuVmtXpCkHS33C10q08RSNrtOM9Ej/bLgy5WwKFqhdIDENVew+e/SZdjp7qSg7dqRMVGZataqT1oEG/VSN7WKrbr
# DATA 7WL6tp1iBSwq3FouLBXrUamMP6JyY6lSicr4f/xWX2pElXJEeFZxqdyQ70q8vBqVV6JykVfz60K0ElUaS6Wi/1aJhEyyrcrtarNW
# DATA yGNb5bSNKtNTf1AspQFtG7WN4kYr7ymVDIzPp6SVk8hgfa4H8KrFzbecJJl3mtX6RiaFpVLt9CkEMSlOYbV8xilcWTmDFDZqcQrr
# DATA tbNNIVhup09hWbrEOdVyBZ3k1CmslEvnV8vVYuP0KQSX7vxqubpSPIMU1htnXMvHAenpJGRBejqfeSC9lUq1WF5JgvTS2Dz5ppkG
# DATA 6XXbK51qDNKrNaudesOB9Fr1jTbW6A6ktwLruNw4d5CehH8uTbPul8spPt1H3k1ZFl3CJVRsJFc9thDExqLLFmXPoMf5pVK7s7mQ
# DATA eHKK0PdqB/N6r7moaU87v8vi+tYtb4HzpffvzZNlsTbrntqyNd/Fn1v2ss7HRDbwKGG5O8cCjxhYXzgDw5aOuQVUyXNAix/Oe57x
# DATA gmXxfKY1JWuDleF5JercXskPh8q8Ypmphs3qrfJhotrO4NcwrOJqa2UydC+u4UW/TqasIrKtzWTXa0bG2T29cmQpwFY/cRkVV9Tx
# DATA 1qMBAhgggAECGCCAAQIYIIABAhgggAECGCCAAQIYIIDPGASQbcEsFFfFOl1s8tDnIiV8h4siw4ZjLFIecjpsVVtLr/2fV/njElvL
# DATA VXmIikesmunNfETa7iHIZrGyWMMYCXhbaoQ0ly0s2Nvd1Vflda4hzuN8EflvfTvsrZo7vFFv4Wp/aikRIGdnrDh95j06S36w+sIH
# DATA 9g06kuEbY+d+YIYz/I/0On+NscujY8AnJkryqhwCtraiFOhCKlf91ReQITl+SWNU1u3sfnIOjllY1pOfBvOHR8uoZCB4C2LOJZeh
# DATA 78yZ834cKOJWCfyhSsjqKWO0R2Xg3dZDx8wCDqcq5s5lbE8sXiL3fmTevqCWf37dHJGTvcHm5nYiJ4s99HO2Is2SPPQeP993VWCA
# DATA ioNVaZXW9h+1qPPI7C4sbiZ+ehWLCDTsAaYsCFXgGN++Vpq8Bm8rvIjzKlfgoby6ubyJa2ks/pwXrIlRP89TC4vmgRqGzq8X7NWQ
# DATA 2YXXok95jNvwYd0dJO8tFLP3Xlou1JggZAT6snvzm3yY/aBXU0kP+1Asc14pHqh5/WuwO5/3xDqqSSvwlhamCCYS7jjPPy4VhdkI
# DATA XFRDqlQyb3/5SeOqtMVVbyHDml4sF7gDpwBIulEG0tY+MmsSUca3CEbbHD6M2/5V0zQ+sn1AlsB7DDeSKly7tvoQofiDh8tyqlza
# DATA 5Qd7v/iF+fJhZ+O93p7/k44W1xYg/g5pmevDobRuPZLuzdPMnxSRtoNf/ILrwbVrSBCE7HHYV4uP4/QO58mcxnzMXgQcVNyJdHzU
# DATA jnL1I1nt+2WidaRpTpoX2ePrKnqkCjyUPtRT3Dg4DMfXnu2bGHfcUjZnqJPzcT3EWewnBj1WmbtNp7wFL5V4qKmFnEdyjx+3uEd5
# DATA 90nRvqi9Xh+jPjV3qDZo2QQtmzwtm+RB6yBqE0RtZhW1mShAfl5iN9e57yKzK9Um+h1ftsUK3zw+AbWLUBlXUwBf3+Uf0TyrY3QZ
# DATA uylwrx2lY23vdYOT+8JJLhvV8LQktMaGGE3o0jQJa3vMF8mW47pUjN/nkCXlPRDhDNSObKBt6U6TVCceoNcnC8btJ3kl4X4Us1S2
# DATA rLVsZAlUkCuTBWE9OHFRuEvjrMuNxZS69fR3FWd/VzFZzLyxdKx3lWZ/VynxLrmxfKx3lWd/VznxLrmxcqx3VWZ/VyUjtf5C9Vjv
# DATA qs7+rmriXXJj7Vjvqs3+rlriXXJj/Vjvqs/+rnpG//2FhnuX1VdxfXiiurq/fP0BiKnbqUKRLlaJyJttMPa9p2glHp3BUk4HMJ0h
# DATA uXogNlkW6TuUWhomhjx9QnExKi9GVZmO6qRowdMlOlKMIJBHK1B4x5HAvIRhosr3n0YcXwVm4Ml+OW97rCqFaYrrBqsIxkmQz1Sr
# DATA 8fh6YDNImT/9YkIB2hqWTtOXTmGl9MNcKR0XxPrYZUEluCuO8zoPhKcnv3nG3E5fvDQX1jkRJysagnLy0PVU5aJQZnwKVvYJEEd9
# DATA SsQCZ5Q3j+LIQWtcqdfSrpf1xA5KB4tpqmhSJckZWmtGobU5FJErOkZhDPFumFWwr4R/KnsvKta6q8t4Ce2iDiPX6RLVtMgbTEXF
# DATA yo2yoEclwdcLAicjEZUKtEk2mchP4uXCyKEunxVDP34p0uwTzciUduxFSqY/Hksp0SyDsRSMpTxjKTFUBTfzM+9mnmhkPX5Nddvy
# DATA 0ZybIiu9Tw9AH9dJMFKssb47ZNekDHCqk22OsT4WV/OwYzSwM/Le6C5OAdxTBh+YJb60oZRjOWE1ZEXU3XWYV203lhkJtev0lTlt
# DATA Qoszaj4Y9Nqy+9kf9EbiEh9aTW0dDmLweJwxq+gGJW5M0VEXT1MR9ZHsk+pRYk6+25qWkcQv8iH7TgscI8t4Azuqe+M9NdxERo7M
# DATA 77YlwjHFYOsanW34oXEqeXdLHDAGH9dBsAOv5v0oAepWc/jK98TH7p6m2Bp9owZvC+UOYmbEjBjF0s/bAway7JHmqwF4u02BGnrD
# DATA ngXoQZydhYlH93Z3DXibjxCXHKIix6pdLejtpl7l13nEMxIci/ssHYt+13xLrgDRe9CRnfEp2bvZpF2j3OLNgVOd57dibqEmaBZr
# DATA BVvsPGpdGzm0IQbY1X9o9L21+csuua0aafqRFmKfcZ2DcYsaMIJBV99VfIg3zpsy3B00HVXFic9Qlqfl5xWR5xfPGDd4MoCcbVh0
# DATA sgTp0FpUC9Qowg84Se3JFLYFk8E3LNEnuWgQU2+kpiEu7/KEOruCmwe1ORCHqJgAvui9jsDn2fJQjDtaSUKehmW5yaa8TRI9EjPu
# DATA c2LmnhKcculMqj11FCnoJW3nsnPF9GiJaimM0x5hJlsmm0QgrTfqLlnHMae5iV7laU7k5EaJq4UphRf7leWVp3xtUV+LX7Rbuc53
# DATA tq+R7RLtNDELS5kF0onO9m2yYXJbatY11j0OOt4gzJ5ytm+VrRPGfU/umMkXXh5vn9IX/8Nd/cSIS7ytPRgMRz7f8vcgRv6aQMrD
# DATA 3wp38mMhXP7y8NODfydREvTJz7OAy98LwZJ4yl9GYE/iPwKz/Bpwyl9Hgr785eFv8M8nSrg0D8aLBGsJKCYe/a2lVwoYE5d9Tcrl
# DATA 54f/gN++CgjLJ3/ddkdXWjgVutdRU5ibRoMxnHPCyFGZaTO9YueM6hp6itgtxMZ9a7vAlOKs1xR4q074YsGMdOVGDArNwqacQZ3K
# DATA r7wjERcYC3Gq411YjGJEBZJlvIazo8BFYyxzK+b8gJbSLkfe+tE2U0UeJS9mY3WX3jItl9PbWdIsYayKkILZw9RYE3SJ3UCynKG2
# DATA zhxkuWZCq+CZbe4vPWxuvxeTmmBWk7dD/I/JFm3dVpPHjTDLDinPZvA6gD/xMJmFRvUBIB/JBjza5b6sDQwFiefndzMkyyNa3mSz
# DATA JK87PS6i5RGZCDzLMMefZo63MMuTTu3PhGv2wqb185nVZ5rUjzOnX8CUru0ypwTchP4Y+895EC5zshphHYq/hD3XNNukml2mclH2
# DATA OZss9l6L8yxzLNnNS7IEPpubhwMFBerYtMF9c0lvU9LWT6D2ZoFbJhzdTJLJhtP+FHc3Q/0A7mvKHrAqH4yUChi9NYpNKJ35Ybkx
# DATA yruLlPVoCCiasNeXvSVHu6S109MXGM8wK002stY8NKTxrUI9uTNEUHOHgXKSimYkpokE2HU7gXYZaJeBdnmOtMtZppiZljQz2cQX
# DATA bd6fxLo/tXEfkJcBeRmQlwF5GZCXAXkZkJcBeRmQlwF5GZCXAXkZkJcBeRmQlwF5GZCXAXkZkJcBeRmQlwF5GZCXAXkZkJcBeRmQ
# DATA lwF5+cQgL0uVSrNaOynystFZ2eg+RcjLnJ3n48IvK6WoUqtFKLeoWC5sw2MbFeuFG5V6I6o3tksNgAIbKa4lrt3I4jB3iitgVqKg
# DATA q8WlBv69Eq3UlirVpWJxCcTGUvVv3qgU8exGdbtWhueyHjXqEch0S1VcUlkC+rK4slSqLpXrqToBmG2jneUDlpHs+vvFKqiYcIw0
# DATA ilFhrwIoZuFBvfFapZx8Rq3VaNdL2Wc0KlG1Unh/qVQAchOJKlWWiigLpKjKlC416keQNV3iMhy9YkNf1+oNuVpqSfXXJBFRS6q2
# DATA qC13qKDCRHrb1UalUjkBLU/ar6XlaVfwaHkbtWqnXJyBlldrdxK0vE69XV3ZiGl51W6NtrWj5ZU3Ko1STMtr1CvFYufcaXnS7Jem
# DATA Gwbi3U/5plFVPHv5kfcAaxsk2Gma6SzOzZRr1v/Hf9DDrx61h5Bv7EyCv3mpPJrC50P29MbjQfYqWche/JhjQPasA3JiGfklbQrU
# DATA YOxM+/M9RiWx08QYcJPYhDACO3ebDa7CZPZdXK6LflFNMSeOKAlHtAvwuQCfC/C5AJ8L8LkAnwvwuQCfC/C5AJ8L8LkAn3uG4HOS
# DATA N55GWLI2D/L44rQJTRBEWkIiN5Q7nkaOPsbRYHv1hfntDN/J5HjBDmQv4jEf3Ndlzb2Ifyxc2k42Mmn5C8vvYg8RD3gH/yMf6qoz
# DATA L9+Zs8fO47Qs733Acn1n7uXMiXTzgEv825KirrkIBftUC36ybKWgEB4OVk85WB0OVD8jB6qPqxf+eA9ai18ydqVlcUTbCS3MzcGg
# DATA zbPFkfgJ3TFbIUnwIVN0th/3+eyn4Yyi/PuMtdrzDpKftWp7/rn8XP32GY7Jx35apx/eUYE61raVnTSNw2nM3MW2G1z8cMH0jZK3
# DATA NjU5AW/cb0JkUd3A5Pny+OT4ImWQYWvGnV3WjNQzpQcYp7jomLYHmlX3kA/XpiavSB8+P46IeKaZ6IHcZmydPB6xmsdxmtXdHwyq
# DATA YFDlqNHFDSoI1gTBmpPaURPttfMRspEx3XYDWFKqXSEaGFsDkLgRILnliYo/Nt20MwBYYl5+2cjQeLPXMTWL1RjgQ85QsNjM/XYy
# DATA hzNCCseb8/OUb89EtfhtkffWsRGtkQopHPnOQbj4Fdrq8qI+tENQjtGof+bywSJa/Hof7q7mnqqX75vsPWRGcViIctxbsM3OQ7Z4
# DATA LJpKe5Y7MxYN8FRvONv3VlV5mhLf7UhF6O08h+nvbN8l9Mdb8F6LFBN3qoRvr7IwwjZaaiKgZTTeRYfsnLEadT0eRFMWNKqzSR6s
# DATA MkDU4D5jiegUazJelukjk45J3GS1gqKdfWd+6GjjcJQxANJXVHfbQbGiPBcHfvsxXWg/Vp/SCU1PHI0mSEu1CFi0ulKeLhVVgURc
# DATA KrpDgW84mQW8ApmdbSc/1TXUA5T9olPIGpjR2UqacuNp32olyYpoON7YoEi+1IswidlMEMxKfLHOA6pxNBxTyCuyheZ0vIx7s6Mv
# DATA cJvdTaObOhvq8Yez/PAMirAACQuQzAIkaWGGJUhYgiSXIBMXFo9bS9PwOoRpsYXIYy4Fmlxh+OLYo47R3bNSkCmxSEHtWHVIgz7q
# DATA 6GLG03nc8wUgOVduPyQ/aay4kLTEo/bYMboyxi7UwoNOjtLjrGqbkttdkGO25cCdTffGfrw6Eu7yxhjnSZwWn0mMOBqzbmNzeNQD
# DATA 0Fv0tu72C7CKfxkLy1hA9scYnu2+ERWBLWHFyMimm7MavYKp28tKEgJu3utCCGiVmr9/qoER5uXeFW5k9e/66UBG2Njw4x4851h0
# DATA G3Od2JYD48hNX44FqjnM8Kr8NflK7BTvbEhC+cfk6zAwDxiUhSuv65/xtZc1by+kMOXW1tTdeN/U5IwyxdBM1C6DgbXbmzPSseWM
# DATA 0GW3PJXgB12omnJMlkMKzCWR1G440MgCXdiO5fJK9N6Oy0Y63a5QqRxZfuF2T1hN7Y7AhNBby+ol2IG6JfQ0FX7Jn2glOil22atR
# DATA Xhd2Y3QK7KgcJqMkERRq9ESbCj234rECFO87qVn0XFkWW/e2kcKMaJkZ69Ac1LrYAqwdowDfxpp4W3z3ONeB5WJchFyjYmAgissf
# DATA 6Mwqh54SDAvvmhAdjGTXZJdAbGOJraTZvjPY4C0Y/TraplEViO+STTNDAZO6OIvi8nrJMctrZWp5uS6nBfYmJT/RLzY7rqjoTZBr
# DATA kmXkEFxakMvR25gzEUZNlbwejLB9438yEDEM50qJ02gVdYdZzjymDcG4ddpnUVRu4DlmQdWnFpQZxbSYXqMfR835Xt9rVfJqNIiH
# DATA SOVIHDHN4bbZPbW+GToRGAbXpFat7nTJMps/0/u3uR/7CzvcAmRMvpJzCRyTMU/6ISV1BV0hFz3WPlk9Rp+8QRAdxzT0uyVkekkh
# DATA V661+V+juym1zhSkt/PWwZ4lN/csEQ63wOZX6WEpT7VFRsR4eSvyx9nAiqXZW9gNSHNwjtzGYQO6CeI2to1fYgvHeHfV4YfVLbqg
# DATA eOJiY40FghFeHFZ2E9Vsiqq1RXVgnsgZmDYKa0VdUKQRDnut3HJLTsQaW+dPxO4bLYYXIJ9souCs8rSYYCY6jU4RU5OGEm3Le/ko
# DATA htgPxQERs8R2cdwNtriPEvtvChKLDr44eBQJ1ov0r28P/w7Mr28PvsxixP5foL6+Xjr4hgCww18RQPZn4sJAA/sceLHv8O/P8O/v
# DATA D/548H0Elpg8nY/+ktCxRwffHP7u4OvDT/DfT/kmssjwZjzjEZ7wyILJQCMLNLGngALd150fxvG0jEp9TIHe7Qx2hd8ogHWZ2tH3
# DATA 1EBsD6h8Lt5GTjSeS9qI4cpVHKNjYXV5A0aQnkrIi/N4KlXsVZpLwm7v7wecmO9DMQPBRdPEkhVyvhgxbMfFe7jXbSu1v2RZYogu
# DATA 2/fGWH7Uma4zPEueWHNPEQU4bojplBYsLF1sCASc2Ky1duZMsWuQrOGuY0c3wPZjQHVzRyLtZQtkW/ZJoi6XEpFw4UTuz+1ykKS7
# DATA g0N/XPxyLpF9RGiYCH0DnqzOXg5G7MhGN9k6SfSlx8cQOzIHgSMWZvezmN0tT+zYk/ozsSlyURP6Gc/nM2+GHGs2v6DJXFukXwZx
# DATA uNXj7zrngRLz86qOYRPBgS3TkWw+JDPKHLhU2sriJtGUrL9OBvs2tP+EqiRZw+G990ysChPQ6/PkGI/xmSKZDSVGgJFO1Q/I6zKw
# DATA pnZMdtJmo9N6y9oEhE8NGGhHm4B7W9BbybMLxtRd6O3l2QPGGhDwEe0A7l6N4CKJ09Gjc1xaE9rXNqO0GUM2hotE62yAqI5hfxQ4
# DATA YoEjFjhi58wRm2mmmfEExozG8YUZ+SfzPZ6BiR9oYoEmFmhigSYWaGKBJhZoYoEmFmhigSYWaGKBJhZoYoEmFmhigSYWaGKBJhZo
# DATA YoEmFmhigSYWaGKBJhZoYoEmFmhigSb25NDEWtVSlnQ1K02s2610Gk8RTczfdj4uRqxYLUfllfr7S+UCiF+1qA6cVrW2vVQhVqv4
# DATA frFYXgJSC7CxYqEU1UtLYH8RFYYr4C8HBixZdO3uykq9myGMEfBVKaxEJbyjUo8qK0sr+KIUATeGR1ajKjFewJfh2St8XXkl+dhq
# DATA rdFudHPAXOWCB+YqrVQdmKtYSLaHjUq90sl5QLXiPaDskb0a2SZRySODlerHvd8rl3K5HpVRDqVq1ABDDdnfKVWKKKOIhVuQIp6c
# DATA Eb8WcWWlWt2q1hsp0pm7IUM6q52AUyY9w3HKpJN5nDK0o3q9OQOnrNktJzhl3VK73qp5nLKVWrcec8rajVZloxJzykqNWrlWP3dO
# DATA GYI0j6SUcX6x182A+fIcZWVxky03ZHuMU9pClgTmnmwxZ4mVbqUKLBf+KVXF6ZhAc2mJ6hNMgmdzqplcOcdayS13U28vVcQXKG68
# DATA lG2jnqcpCC+br8VE+qZM4YnLrAssILsCsisguwKyKyC7ArIrILsCsisguwKyKyC7ArLrGUN2GYvD43DhBMRo9Q14B5axP4KFDc2+
# DATA d+Z4GAu5f54mzWXznZyP4pf6EcssGqroNWJ9vjO3tosF3gd0UXZw3AZoLD76EkqlO1a5MDke1vV0rsxZK9lFIimLSC17mKtpDmdR
# DATA g4yP1GM3TTmkzQMq7gyW6v0FylY4dnzcY8fhuPEP9bjxSfBaT8AxZHHfWX/XdMqWCli5dOceVc7haz0ph5efqjN85wHcSh63PmPS
# DATA VqoxnBSx5TlS40PkpqRjLAjlGVVA3qiuSHFBd+4VWeCLrpzVoZPmQ6HQvtGb04Owrvk8RIwTFkwPedq5s4lD2pDvs7JzO5QTHXSp
# DATA ht8eD6WBNuFeMdL35ky8vNsmYA22Nc5k64F3mwRLCUPxdLlJuiFanHv0E0USnKKWCbdatyVv1LOTvsATlRsdvhjOcXjENpzw5DNy
# DATA 1NN7RrCrgl01RazNb1xB1yXouhzXoJqC2zofvZef9cE/ebhlFAc2mpuqsUbJDTOxFS9eTuwM6FqyA2EiQOx3CW14Wejj27f61Fvo
# DATA GBkW5xaL5t/bXEiRgPqyDxSDdswj3DBlPydwSMg0hmTqySAuTuJaljlmY2TRkBw1jhjLGf84Qc5e/RAE+viCLbsMccVkP39keu39
# DATA 8bhqv4ghXI1CXpr9FDNcx0/ylASLp0QoTXRXxzo2LKgj0mpudUm1nxO4sKnpLE5JZYqgZPaX2FuN00XVyKWpe5QkNioo8kusqUmn
# DATA 2WP0tXzjr3R0gSq95ADzr2G2XtZHnI4C5TGbvP7tCx8ZfXqDeGmy2zt9wOt0PfkdWDq0aKV0PuipiotMdxxxrAvq/TFGIWqVj8ab
# DATA ECuh1U5ghOxMmAFiMCTGglAlUZXmLCwP7RNQsW1pXMpAE9+46XcUUIEpPxZ/PKqGejBUCG5uOkYsFahonI50Jm/3uiKdsqf6Q6Ls
# DATA HJlQ3o5Lj8rRU5pIkpGjThRLEomsMj2NTEzU3EWb4wQ3K9vpB2LsJmawYO4Gc3eiuZsxbYLFGyzeySbsE6JweE3U96hZ3OUkAw/h
# DATA YCLfyfJlYylAhNT1BNGxOEl17xVlCmamGxE22xz32sQZxhMjnob+2h4TQCjTW9oETkITMgKH7jrM645pan1PMtW/JZwAzmfDAaaO
# DATA 5p6dc8UO30EHH9OEMnZAc3PYsfjK7JRp9A/xJITx77ns0FWVmThFGpDiMuI56ogmHDbA2KCR4Ks+td2SIYFOYXgU39Ej1AClPmFF
# DATA oBJvON3E+CbD4LT83F3L8GIgp4JCPugMAU/ppCCoWuBSMSLa5wkVGi8Z/MvkbMkwKt40gXZt0eaSqwRgQmIl3XU3Onsyzko2aNo0
# DATA 91L+Nh5cc4mN5HAD2SfT8rhm5SjdeG8z+TZXbZa9Y8Z+qkwuquaeBRPxFu4/oqK3R4tCxxg5aqc1utRMusmHcaTcpwlmAi1lZhnK
# DATA lLRBSxu7kK2m1qDBZ7IoMy3dw5xBUq8FANO0XN6UI8XO/BJ8ic3nmkR6mkMiY8gQNg2KaMdWvywfDSmnR/iJMV/7VOIz4p8eI02y
# DATA lFSqhO5jp/OeUELolhWeB8tSLjXNwipWJvgy4j9VbgjVFukgto7i5kgWtc1NnOnsjTJkDjHEjtL5vjvAwCTlGQ9B0muOTYoWn7ad
# DATA g86EE+25uU1noHtbnNjnQIZ+g83XxsGguzbZdFX/3S5TzoESfS3hLGefRX0rXfYcSNE3enuyKkMskghBKhTSMGtk5FSByXOARd/a
# DATA 1ndygJTcxp1LllntcwBFr2EAsj2eo1Tb6etKldJbNGyfMTv5h75+87g4uGtv5GNx/pUQHHBsHgFS893hbw8+j0CleUTiDQA334F9
# DATA 82mWjPN7Qd38QaA2yasPvhJKToSfPgYe5/PDfzBP+UdycfDd94e/5h141af45Vu88Kvo8O8TpB0PphPQOE8BWVjAbE67VhlZ9PwS
# DATA 6bGoYajKBe7KsPWQUO6HxqLCMQbaTu/R4aw44T3LShTIqEyiZAhubk8n4GAjsytvCfibxBpT+vtF02+8yjg/9I1mLR4Wpe10ZR2W
# DATA vpQzh7tQlnrDrf29rZ2zxN1IkC2WPVts8W1ZERC5J6GYvDxgb46ssTPn3XCRO9jgGlPamfVYM1LELIdlfEFgxY7ZmooXn72RuqIz
# DATA MdSqny62ra4lUFsYxbisg+lCB3cGfzO9/U02PuJ+9LiwN9NTHog3YdI+xqRtwTbHm6ufDV/wxczTZzlNzzRLzz5Jn/8crc3PZdpN
# DATA yBfXF86DVOPyo4TkUTojNv4iDmIQewKH9y0MxqsTXeliQuNkhxOgzKhQ0B2RYmQYyzjmMVQ2RTy/2ozrUXa8hGUlj5+NW2OW+Ik5
# DATA uOmc63b2dvP2CBe2x9sdGxIpW1j0KkajXVCxO/Br2vTH7GLjaN3uqesV/i86avf2E65Akw/B6QomWlDALc1UMkMBUBMANQFQc/aA
# DATA mqMnjpnWHLPYrxdjf5/E/D6t9R1gNAFGE2A0AUYTYDQBRhNgNAFGE2A0AUYTYDQBRhNgNAFGE2A0AUYTYDQBRhNgNAFGE2A0AUYT
# DATA YDQBRhNgNAFGE2A0AUbz5MBoypVOuX1SGE2xW32qYDRuu/m4JJpyqQEYSmFL8DMlIFAq5dfK1VKyOFrdRqGa5Z9gOwL31n9eLJXT
# DATA /BN47yqNPP6J1FLyMeUVMGoqpf9QXAGTpQTnRqkerQCCU21EILHUAcGpFvGuclRaKb9fKtaWiqDWrJCYU1kq1nDJEj7hogouKuKG
# DATA yn8oAXTTKEVlPKHceL9IL3IlquCaci2RL2BVVmqFLCBGEwQiDOk8jZ1iBeXCF9UKxPOk8tpaaa80W3l5NegZ1GIP5odh11QK1Zhd
# DATA U1kpeA24oh/2c1pzu9WptbonYMdIQ3bsGOkTHjumUqo3q+Uj2TEb3Xa3lmDHID2N1obHjinXVuRByo7BILHS7HjsmGp1o1w5d3YM
# DATA Ylq6R8Jj6DT6KL7UUV48jovJXdaxJ869Ev7b+IlvbtfFfIgfeTSSxufNSLCdxhbnpcK5rpZz9k9hYUXcqoxq+k/iaZGxaBxQRmZR
# DATA N/onyDVaxakc45m0jKKq/uNco5rtBo0r359T9PZ4zCPqKLAi/jH/tRamWK8yIU6k1cxQl8miS66xcwti4oMC1CZAbQLUJkBtAtQm
# DATA QG0C1CZAbQLUJkBtAtQmQG2eMaiNNQittM/cwovTZjOB39hRX05dmNsWOQbmDq2RyZnXqFZf6NnRa1VMYnBw0M/fmbsWq3nxsIon
# DATA 59JHCRtNFy5fk8wad/IhnBsO54a9ky/h9HA4PXzU6eGJWpPncqr4JbZcKs3FD3cnix+r/sQZ6KVTa45vRhTDe3LCUfvsCbXm4rnl
# DATA 7NTmOp1to8q9obskKBCrPmgc3ecgO2fPGxtw2y5qtT2k9hwEs5Gi/XPQnHu9z0PNezrCjoxSNu3lbixQfQ7ic3fF9WXyCBPEjOZo
# DATA E5g7lqh+3T4H3bnbepSYPkCYcibLDi5wLvUq2nM3eda66QTo2PN0hqPJAvOSsVDYZjhj9TnjgXHS8bEmY0IZID7cajPiTs2iwDgE
# DATA 7CVGEE+iPhaFVwl4SqimDuvLaLQcq2u2h/u2oGNUQ3P7IbmFOx2RkOcl3KiCobG9DaHTXtd1h0XiHrazfdGoqPaZFEho4kdsDWOU
# DATA 3t7XO2V4AfZIk2OJQkatVtqgqryzs9Gbq9rVWFRwi/2BeQB6B5Kp7WWLvsGhORFPnUzc2sWUMkkywJaKPe6PYbLPk+8SZoD5RKQA
# DATA MFOnJX5SM9XtDo8DmlPcumjVK3TeOVo2/ik/eRyQk8F+j+33YLH/4Cz24yIlH6MOkGzmu43o6RzJV3oif27gKBQ9x8YbY3mnQCQv
# DATA WD7oiZfTOA8+ZCxydNZwSF8O6qRkSC9IwS6bbvNYlWsOuvAT4RQjPFVKVSSjGrQWTXQjiY0vDfVm0gAYQmehjWsRgh56fWh/o3Fa
# DATA mwhiQdsDitjsIlSJ0u6cQ7eM4jrsL6iZv7mhcvswTBh0TS0laId3DOZAeDb27X4yXqWBJldJZmwqbtIuwiOQOjRetBrP7BKTT86P
# DATA dCQMYX9ELfXmSCTUtYdYjecdSlgPp71f3NBR4t2vag8awbwcyVb0Ms4njPas/afiQsL+sam+ygLS/kX2EpVvMF7TNqCwPYYRNHWR
# DATA DUmn5IcuEuONDMFWC7aaPzMEZ+uz62ydzJx8nBKOb8hmpW3PRoBNjl57UEpK6wkc4QG127T/xM6bRXEjCGBSnGjWcbgc3YrFAHkK
# DATA R1XaHNpH6lCcBk1PP1B8muI76PZaOEo0HracZ2VDQslizUDVXJxRA1JyrI6PuPPrXh9TAlm6oeUJyeESvodenxwj0ZxxzNIuzT43
# DATA G6n8ZfxkxpNlf4yBiO4bKXFiRzryHL3buJ9wXMLLQS4B0m2eSzPRv3+qIQHm5d4VbqD07/rpQAbM2H3H3WfOmNvbdmu0R3/owFhz
# DATA 6cthN0ivGjycfM2mmD2CzJK/Jl+5IXaaaGQP1UqxV17WXMXloPOx9RbqDrTv5+PUMMVVONVm9DyfCBF2TnjZ8Fd3vClBrwRSICmJ
# DATA DHa9X7fSpQkh+FHK12UgnWIty10x2K5RxLE3pJAp231sttJeWzKanIsqMbrElZnVIMU0toPTqOLH36M9S8PPWnCKUvKdiXRAOqnO
# DATA jggNWSN7L/obTLjLvn91Rl9q5MLkxNJIZsUVjZUwI+CV293SiXCP53RN27LHqp648R2zhu5MriHbjLWS7uyKDzZZQ+jGMpCox53Y
# DATA F2plgnnUVTdoM9K2bqx+jx3o9kB4v+6CqNTqgOqjXHKwdhnBaKyU09eNn4Mnv2JuzVoxt4C5ElHZ5vaOrZg7g67AWPuY1UQz9SEX
# DATA eZhBN5NrM0BNHwx6XBmj7J1bf9F3fUutQLWDi0WKj8oqkcvDU9eHn/ALq4947D1mffzV5Pqwo7jWx1/BYMkMZOMWQLKiJstNQHOS
# DATA 0HQOu1g1LD2MUrKTwPPYmDKWo9fQuxBv/pDBtgPENYrK8Y6MYgBhq/wzjIsdZYnhpx5L0O0Xn76i4hw9+dV0e9Zquj3e2EiPZy+J
# DATA iLUZzTr9dwf78QhmxbiWo7d7WO624RbS3rQfyyfbXaHYwiNTG2UFCKHS8U5dF36yn/xB7JVZB7GXesO2RAz06QBC5+h7nWdLFa+3
# DATA 4MRqL3GjUCTGTX3IrDMSw57SQnu0zN9uWi51vM/v8/ZYw260w5NgPJmwCWoh0z106nrKZuhEtZW0/zSM0bf/3Dda9tiRtgGHVoNb
# DATA TX61uGXrX6CWTaxYWBy2ls3G6fkw0Z5qj1fMQsOJmk4ChfZfD/5w+MnBZ4e/I6uMGDP8/THQZH8Cwexz0My+U1oZYWdfHnxz+Lss
# DATA GO1fBaP2CCSz7w/+CAiaPvDgy0U88eALfBL0Gf7ve3DW7Et8khou+hbUNPxlOGp/IhWN79f3fn/w58PfBiraUwDldmEOEvI6gBKM
# DATA wa46MjfFi5W8uigrIwmz6tDEsywAQkPpThAZGQwACmfgALpLuoEhuqIdD/ckZoz3dXULyzkF6OmYSk6jsjy7gtr5AZ/m+/pkiLho
# DATA elq6Qs4PoYbZogmoQYz4kghDeXmaw439sHiYfqW35+E7zo6hRlPanNtgCx3oDC7FEPBpR9fWmfPT3lAMOM43wYcKQw3rfsRBddzy
# DATA ctEaWaMBD0OxIGnIMpsc7kxMK9c3hjT+AVVSOvHgJDpf2B3t6HYkzjHSsyiEWXtMYAdVpHgNTlZ7Gbba9HY52YhJ9bLHBVibnvwA
# DATA WAvz/xnP/xbCdoJp/5nY3ruYKf/MZ/yZJvxjzPfnP91rQ0xm3c3yT1b3OQ9uWzLjMklKgTjomMv1xj6ftKhnGIdjfZWmdU+BTqOd
# DATA Jje+3NZbpOPSBrxemzzux61JyTQm6vjYgkleu9d1bDdkez8yJJMZmW1DY65JWA2PrMCgEL8E/GecmwyaTNqYcq/k1LBEAiltrjeS
# DATA GCrsXWpr4NYsnCxqKrBcYsvhqqGYkZ61N8YTdpr9cZd/D30jwXhe6ScQm2a4D22kgGwLyLaAbDtHZNsMs8tMC51ZTOILtOtPYtaf
# DATA 1qoP4LYAbgvgtgBuC+C2AG4L4LYAbgvgtgBuC+C2AG4L4LYAbgvgtgBuC+C2AG4L4LYAbgvgtgBuC+C2AG4L4LYAbgvgtgBue2LA
# DATA bcVquVUunBTcVu3WOt2nCNyW3HM+Lr0NtioIbI33a9Wlci1qgIlWLm3jP6VS1KiCOIJfQD0DQa1QWyqVt2srUbUWrcANUX+/DKYZ
# DATA bq6CZ/Vasbjy/lJjqVyPSsWlaqpIOyvdUnsjBT0DZa1WruRBz1ayNQemG6hnW9V66UG59ho+Jl/gnpWksJWQgxJ2kevguzV2lir1
# DATA qNIAR2qpWMcH4NxqUa2BDzMnrFjOpKxaJCSu/v5SGZW6xLKovYEHMLXbZXyRoMVJJGfyZZ1uvTYBc2cacKs3lBN2H2ijL8Xot2Jd
# DATA QHKialBL9gD3WDyAhk2kdxdYtJHe3Ggkm323K5/t+CtyqCL+Wm6g3eAZx8TGSTey2DjtkR42rlNtVLABm8DG4aJKqZbAxqVAcoqN
# DATA Ay0vxsZVWrVqtR5j49qt1kY3xsattMsrhc65Y+PY/47GxpWtUaAmgb1nAj+O2Uz5F6vwL+KfMv6pVX/iPyLFi3sdoW3Y72UoMNMb
# DATA 3RTFDnz0U+4vk6rYBUw789Tds9iAM092ySbsiJlkEF61++GsWwXLFa8sovIw+ZjIxlMkDBK3XmJUtXXxWS9nkmlnCqmEf4pVa/KL
# DATA r6iHMKFeKwGysz5sjMulDH6uMJkv50p/0S+BKabIERkUKyFw5AJHLnDkAkcucOQCRy5w5AJHLnDkAkcucOQCR+4Z48gZiyM5AODY
# DATA OjQfae+9M6d9Dhm/pJ+pCCPFICbmO3N3sZ/RMbdEejG71yX5As3iFQbTzRcXLqE0Wjs4o4qXrnmnxK+/lTyGJzdDAXRrWVbo8/Kc
# DATA 5+He5xPi4305h8Zj5VtKcblh36Lm4mMr4RB1OEQ9yyFq/2hTOEsdzlJP0Ut+vGes9Wjwoj3rm3PS+rY7F6htZDGprOYO9eqBVSPI
# DATA ImeJaUc/NDrMepK3Iyr78eHJ3eY+F9N6eJJaK33v5OTMGsivqOrxhjKi2iRQ8dVNN6BzIAi6x7PoHreg59I0smn8a/KVHFJRtLz0
# DATA bf1z8rUYYNuDgRT0m/rn06CAHJfFMUUQr00WQbSlqiKIMMqG+23qEDX7D5qjWAGRJyfRvagg3hqI22S8u8tzzww04GE0nEQXWcgR
# DATA 8Rx6mF28YOhqOACNXt3j0eGUjo7Mh1Abhc8HEBTpKKfXPUzl4cIkKr32d3aKoa4lG51q2g4489+nkr2tG+xZbaHldkQkl2fQ9Qh1
# DATA U+WqxcyJjQhalbRLFMPAitoi945DRKxMbfQc5Hj4mO2D/tINyzw5lTp1nIGnoGLenrlibqOpL9Gtsk8NcE85VA42QzoXiq3Se6Tb
# DATA 2A4iIBlWHMYjdhyrG8pzhFSsomI4AoloG7LAPTUNFRzg3pbOb73trcFYpEdPr++ayMqF1dKJB7cbsw5ub/QYOUMNj/HQU0bGAgVr
# DATA PkYFImzHdp1ub7hDcVIIjZmKgYjEyP6q6iUPkSnoHutwN+zwo+iGjftbMKqobuDLeJymShIpv7Aa8SbJY1bJ3clV4qZbrZO7EGDf
# DATA Vr0UuGjiSsHnPRontN8GWsJtLHto5LFpOhrmsGm6g9GsJkzYKs3EShKx2JuKsED5Q9TeTl0xyeQ/+X3lzqx95W1dk2KB2ttFE3YV
# DATA w9ZNyxlLdw0RomEt07gsR6nqsTuS+Z7LfPJoGZhrkFkj1Qw3IuF7ImrN2qXn9NRVkUrxs6t1/EOQE7G3B+9W8G7N4t3ym1jwbgXv
# DATA 1sxerIlOsPPxbonwlgPgNaPNwUBF8axv64nVr53m++KRhsj3gGWcWko3ZcCIiUO23yW8TWZ7RtBMfcbfy0LVbJTOt3YWjNvLdkxd
# DATA lLIW9anufjeUxd84109JomuHHLk5iuF8hnwrYdUI1+MHG8jb2ZXQ6+XiZAeZ7CCxlQ9Mve461bKkn8xc6FJmb8y4poqG0Eu7p30l
# DATA KmKjabIfC1tJ4kDAw3oIoEWIZDVxfcaXZSws5yjUoBs84rqVL0yNsp6ZxPpDEuRwkc2VRl/5pkv8lXbxnppnu5gP9zQg/bI+4pQG
# DATA kBopnIy8/uarWd4dqvtVibEcBzIq0dui19i3XtpFXTGIDSdekeZms6dRVwyJV4wUVg/LkYPcxe0U3mZW2qJMfh6QRcQr40dSr3Jk
# DATA rWO+jtbULvaYtywLDBaxkyDkhqIoqPHQGCUd4VKW7qnCfE0qUPq7iKPxJvm1EikQ72GaZWvfSlCKXmUsOzkWCxUChDZcwMbE7YoN
# DATA Y/GyLOofvOEZTzXB9Aym5yymZ7A1f7i25kTr8AlUq5YTHe50QdYM2/bM0FdpdkqqSCEfdnSbcGSt0PgmkV2SwffJU7d+8iVf5d96
# DATA TueFn2IETXcseyyQz3VHuBp6ws87s6hfNLflU1qEO31cT7sphBZ6OkdhX63fUvPb6V8Bo5E+7ScRfKjEjLi5d5d8kLzMICweH1ux
# DATA 9lgKDv4QO3RcvlDP2Rlm12TLThdHfbcpSH8iNk53d/d1e1HXTqQR7sKRJ6Hw0W3ZztqzFpS5xthnbJV0GaszTgye9F5Xk/vhsNIs
# DATA rWOmRpBuTNc/gNI2W3TvA4au6zakNu8Lh3tcuPEUY8rQoB50tjfHGC58WNnvDz8BD4xYMhLEvpS/vyG6TLBhfyRRjL8cfpKllP0f
# DATA 7sePD74GXQwosj/LF38ErewbfgVe2ReAkRFF9it+5gXyusPf4B+CyD7D6wgy+xI/PxKU2dd4wHf87fCXeMzXhJUBaoZnPMIXv+GX
# DATA RKMFdtlTYR0yb7L0oj9E5Mpt671CImlz+B53+Zp9HNmB2wOr0qGsHXebuvzhJIMVKo9Kyx4S9TKw1yEPE23yMQ7/k42KHt2UaE4s
# DATA LJt7CkntMFQfg9lUapnCpDs6UQZomW8regPGRaPLUrVyfuQyHHKVc5gjd+XL5htpqBl6Gec9dyUanbbE4RnDy2SdD3chAxDYHSQy
# DATA zCY1EMxmq7Uzp5jZwQb8Xt7X3Fan0ggepfZYw0S2lR1PyQ8BOcsoFonaK04vL8GtSVsbzqrBQ8aRXLWeXkFnqBWGjfRtA1Lo9TkE
# DATA qxloLCPtk9sO3zxr05xs4iS72uPCl01NfKCXBQvgzCwAyy07/sT/TDiILnLSP+s5f6Yp/5gz/rlP+NoeE5n36WVPRPc5D25ZIseA
# DATA GMkafaQeKaFwR4NuMm5PimFvC6nclH0Tdroe4zSdZSSIIxwOlYzrazlG6bkBtE5Sl7jVYpFJGq8pM662+8iJs41mxJZJyZlGEaE4
# DATA xnydTvgEgqi77KE1DFAFI6YSagEdZdO+14dPTk5HtE1wKbFRiC7l9diGGpL9JQyq3kZvm0VF605AK5iPBDdFY0E1EATP5c4QGJAT
# DATA TlLkwqcCxyxwzALH7Bw5ZjPONDMteWawjy/OxD+JhX9KAz+AzALILIDMAsgsgMwCyCyAzALILIDMAsgsgMwCyCyAzALILIDMAsgs
# DATA gMwCyCyAzALILIDMAsgsgMwCyCyAzALILIDMAsjsiQGZlQBJqpdOCjLrdpvdwlMEMkvsOB+XY1ZDmRQqW7Va40F5pfJaLY0gK3Vq
# DATA rW62JAtFFGVlq9qoy99lQsbM3xUUrPzdaACAVnlQrhR2sKWyhP+av4v27xTUCyXf7pbyoF6lRiYJpSqSUCi9X6zDT1wkgg0ItcJe
# DATA kW7jxlH4sHq1WW/lvqlay+DQivUquWRRubS0AnRbrUIIWhE4t2KxLOS3ysoRr2uVaxv5tDIPorbE5UCTAv3aoqOVHJAZ0hKDzJAo
# DATA BzJTHFvcAyrlbr00c/nWcl5VKtTjV5WLxXN8VVmJbPqqUq1+jq+qlvxcNQrn+KqaoOhsrspnXIDHgsrJkGahcjo6elA50OPKjXYS
# DATA KpdGyOVC5TrFTr1djaFy1Xat0yg7qFyr1uq0PKhcGe9t1M4dKqfRhUu6zWCnubKsICK7O+Vsl4aaf/49aSjcqx0M5r3mYpb+Vsmj
# DATA v9H/WYf/s6b+T/NkBErO5tasT3Nr2uVZ/ND0Bolv3tv6yXg2Tc0kniPiFhNcXz/eaGAAayedXsezwyJx13KrajIYziuqKfZcJs3J
# DATA ZdE5WoeBMRcYc4ExFxhzgTEXGHOBMRcYc4ExFxhzgTEXGHPPGGOObQGuaTyvSS12NLCrDju3+sKHbk2yO1qVdqKjlJxf5rf3vZ6v
# DATA HX/1Bdfte935H8mtpuMufGi4dFa5iGKoeuZLEEe7MlSrcXn1I311e6x7z6v+g55X3B2/ihF4wqXTLR3/2qXiwvPF6qVilcmxT3tB
# DATA H7AxxnqRlepSJnKzokDb73Rwwgy8O3sPIXkqQzBy2kvdzkMdQHb1VJ6KfeErOcGYyA4LmqcYV61ZP+SLtah082leFnQLy7r5MD/f
# DATA XHyw2EMlNC8ZQ/vBwvPzPXSNwou1wpXiwmKBQV/S67n/tLqz+sL8zgurxUql8OI7czfRJOWIpTyVBWQMHyknbLZizbpzuVZY+Emp
# DATA soAVWFv0rLAx9s5cgVfLbfaenZ/gwuxFV+OWo0XOFjA/klSbpkPn0aqkb565F9Tg//jlv7BgR1f5zaXVvMqc7/00WYkvFqtXCrY0
# DATA 5alXP1pYfhcxArhXwIWaaPPnpZxXQnqtN9oyoqjFqq1MnpZVh4sCEN/qU2VCcQC8X6CH86kGs2RbxYLfLNB5pB25YllAIq9KhaMm
# DATA luyqAve/OM1klJ7HzhM/50POgzCGzKFjq5xhxS3sky1b0TY6t+7Cw+156OW9DzjOeGnUZ9+xz7Q3YcLlsxym0R5EC0oRQSliulKE
# DATA d0wx6EUEvYhj60VM1Ck9Fx2JW+O9uANI1JbV9NSZ3YlKPIkyRhehY6/Gisq4D9WKSSnX86tYt95e7wYv94UTei+sXDEb5ka4foIe
# DATA vZlwRZF+jyfLhYfkhL3nzcx7lJK+e4xLUvxNrKRfKeRJ6Zd9Kf16qeBr6Rerk6X0PYOGyZeEY2GCVZU0q6ScfuJir9z8R2TU8iVl
# DATA L5QL1v6YrKtfkXRWqkdfWZNn1nKemdHetwcYkW85iPiCMYqVGcSeg0v1F1MyMROKiwbJU7LerOMjXQiJenojns9kKtQFyAve16kK
# DATA OZvX3ua8KT3ef2v87fm8VA8+wmMOR0wrkd/UTzHeM66XiXQEHckMJuDpRSLcoH9PpW6MsWIteV85w2nMtLGg8+z+xCAvZhCFPxKX
# DATA GAFeNGHRnqHkjOhpCNxAxBwsg2CSBk1SdMangmX5X/mcMC3AxPqBM6HdoRDflp2CfAjYkXyDp1/cImlhhHVJWJccsS5J2J9haRKW
# DATA JkevOB6rxB3neDZwmwgWznascveKW4go8EA0n1xfQ+01RyJyRcEp0RxzIlSLqpwGf53MUE4IzYo1pBcXKfQCw2x87LfyaH0DTPma
# DATA b6vwXEcJs3SVsn8jM2jQI7ekEUYXimf0/pjJ3JTfxiPo5L/eF6YXMqiDxaKBEOnyyE60AqSX4WL0nn3o7tZgb7CJsyUyVe92aEgb
# DATA ed/eUKTHNIvJaQ/n2pgtMCRUWdfMdWm4qSKSPctPc6vmiIdDk4GMY9tDg0FmmKAZ2NR3z92ph0SRUx9uTflpipVAvIuHF6WHnIQB
# DATA kVqjb29a6rGnQatuauLTxqPmwCEFFCI8cgRhqvjvOdBzSwThDP7CahLHynrKsk1q75lq2eCQrXwCb9Ruavudkqc1Rtj3ByS3prOl
# DATA ZkKSG5tRVXQNGWbhLbr3zZtZrjDbtkjwNcgGLQL5gcBeJp57yS2RbaNRs8hG1NeskHlH7+1gPDLlYR4M73+09mCAeDvWlqi0EaCg
# DATA RYoJaiDE2B1Kre3KSTeJTslf0kuqf6Y0EeMA10WZTTM31BPC1XBpyyqMOnQ7O4O2dm5Wnnzt6iqyh+cgRUSfuq07q2GtdbgY7Y43
# DATA YKF494n+nHRCKBFy630obVgbK+YugRfLKyOS2DHpwNKGb3xqFu8QDW7gXnucRLwsklCmL8TI0KO2F4Y75HUX90Mqc3vf8FZMSsWN
# DATA M5KGqvneSZAKRVlQxwTg1Iw6IgZIRoKiiodb7IdaYRzj04haNUx/ePZ0oIUFW3pmNehgOv+gTefjssIeszq0H/M/HRZ2lzOBhV2K
# DATA UaXtfTot7MlRk34qJFWPIkjEcf+W5XWWULGkQvZZM8XSiuO5SDHjfhM1b1aqRKHBCNIWMVKzZrDtu0PhezSD2As3RbtEuWJYqog+
# DATA sS6a8D78zmte6cWWM0cPSmb3aZcrjQztJr5WVya0aTU6fUALr0cpsn1z0eXB9qTuqfYy7Vw2X1laNPMcjFMxIXTFOpJzRn+cFpjI
# DATA EO8O2aJHHdfNVMG56ZarGmYDw36HV8HOTXhbYXNTtNjXQhdLW5aQWlJjESW3Bm5mny1j6/3QrLwYa/aws2HEr32q2T8DK/aHpcNf
# DATA gx1GytiXIIz9Uehi+OvwbwEpe+QTxoAUwzdZwNm/8Wsgyr4TSJkAzj4jhgx/PsJzQCY7+CySa74Qxtk/6HWHnxqQ2SOS1PAC0NAO
# DATA PzUgM0nPI6bp8O/JQBPeGTBr+AHXfxXYZk+LLaudnB3Piq/LlpUjb3IfCGs4VReXxRvkaRg/PBwwjejlb1FlURjy6j0aPBAvD3wC
# DATA oxwSIrvHVJTZa+lkBJyZb9PGA8VF08xyKub8iGbqUxllXm6+T1+uEQTu6tudEWaglk7YUklnjDZT95Lq+dO1oht/Qi0IYLOZKu/M
# DATA uWZrkad3Hq8MXAuQTWMK6Yy3hcKxsc9/8zSFcc+ReqIJVDvn2q23cL1qmi9aToWNd3EQE7F/HhBeHOHL7QzPbMaWOdnGyXa7x0U3
# DATA mzErgXMWrIGTWgMWa3YyI+CZcGpdoAFwHvP/TNP/8Wb/C5z8tX1mSsJDnT2WHnQeZLNMJoVuhqIaZZNFxpluK2MDdYMt9YqCnhaj
# DATA 1+7evXVn0RwsNTvDUjMSMwohqoHs7Eg2OEPTKRHTlIamLq3nwZapnXNnxZu5phChrKkMljQAmLNei5iz2AhIAs5wZrlN30jSKPCN
# DATA gUXpphwsIhoY/ZYxD8QqIIdKzUNFTkn6R3hNTDcTp8pofyRHKc01G4FvFvhmgW92rnyz2eaamRY+xzKQL9biP4nBf2b2fsCeBexZ
# DATA wJ4F7FnAngXsWcCeBexZwJ4F7FnAngXsWcCeBexZwJ4F7FnAngXsWcCeBexZwJ4F7FnAngXsWcCeBexZwJ4F7NmTgz1bqazUaifF
# DATA ngFC1N14irBnmf3nmdBnUrim8IQSprStSilxWKxYKyVLvawsJy32RqLg2o1OtdNN4ZvKjWpVUV1pfFNFi9hLh75b06Hsqzgd5fSh
# DATA tVKcjEoaW5fHC6t5vLDiSsMxqBKEtB9X2o1ivZxtOQ2AzlYaW9rmvOw1axsrrWYuP21a9kpKSjun7JU8mtfM2cNNZ5a9sjK+zil7
# DATA ZXP3sbKHm06VvXKp9ER0knK5cX6dpFwrnqKTACJ36k7iZ+/MO0kie8fuJMzeaTuJn70z7ySJ7B27kzB7p+0k1WLjiegk1XLl/DoJ
# DATA UnGKTlKt107dSfzsnXknSWTv2J2E2TttJ/Gzd+adJJG9Y3cSZu9kncQHthYaUaVafVCpbYE0+2CpUttZKq7UokoN5NkjAKqTO8FJ
# DATA aJhi6ToaphjNHg2zvFErNaonoWEWOs1u0aNhlkHDrDga5kar1W63PBpmsao/ny8N0wTz6urOc/aYbTfHx5QFO0x036m2InvsOWET
# DATA iady/Zq9Jh2qkN0ya8iW2XKDoTK6aZZ4qtkwn/rkmuyeJW+zq8D8YMP4aqwmIfa2k9ijOyq75p6c7fnsBXanPlPm2atjL+KkCEl9
# DATA UVGrSF0BmYdwqyGL+jTNLrldsLKyQg/M8eCd4jHKyZW4DTO+52y40ETuZ6B1BlpnoHUGWmegdQZaZ6B1BlpnoHUGWmegdQZaZ6B1
# DATA ngGtM4vm3OxtGIAid+doeho4pmVQ4ZvLxUKlAbfP1cSaxdwmh4d5m0UcwjAf7/KbS0XeWapcNWzM6+YYO/UDEKaLY8z2HYJIRErQ
# DATA rl5hfP98SbCIr/ZeUqTiDZ4z11PKu9jLiyjYHJkXyb0mSZPuX4tK1Z+4t8VCO7ouRRk86Aiqcx5peJ57/At5T/JZht450yAIEwRh
# DATA EoIw2UPHQR0mqMOcXB1mopLyearG2MGachDaX1hdouTAQBuJvPEkZJ4cHbOLABrqVCmgD53IRIVDvj0CJGjvTAzzowSyjW6EXJBg
# DATA 0eMIykUFe6XDCU6mCbrpnCxB8zefLYIlu5wUbRai+Z/1XjoKiOg9zmXF/87lpnp0XkrHyIZaGxwB6BVVk2D+jaPTa+9ziXVfeCmd
# DATA rdBnTKm1g6SfUiiRkiOx3YKhaxdaN0dxJ91DYvBk/JVLev2olNempHoi5M8NAXbJJPOhqeSnHvqXR/pzFmLHjX4cmdDGlOUh3aPt
# DATA 5HVoG0iVNndkDSDbMyIIY9aaLSyqRC1aoCaMjcTyBgBx7FHQfTHc7HhPM6XbBR0WHpkhfRu8D4srOCNGvNMK/Bh/ta48RiLLLUpM
# DATA aFL7aiCLDqbfziBSNNgRtxiGvkUj1tNvO/2nWHTJLObaekdzaHSRYlsmhszuIF3Y+aJv1YgPzUAN/KEpxQTmSVgITFgIBJv/mbD5
# DATA j0s6eVKUIv1IienIk1d7MmOqWqLsR1Mkri+qPehbO52p7JPHJy/5dKmrHaUunYrxOA/wSVZA86zhJ3k6pLkAlETd2ZAYbch5gL9X
# DATA aM9bEyH3ClH1nHrFS2paO0PjmHLfhvwnuMqeCA4SJKIan9Bflzo35uYsOMw78bLb4hVfu/vGjcXo2p07i2Ye1v4i04LRcifEUtdF
# DATA KrS4S5XQplVSFaVG1IKT/eyN4nWDBdtJB4d4I6btKUTFOzoYaMDbdFjkmpcI04htjtaoBNo38qiSOskQMtbukOYHGUUqgvY7SJ/R
# DATA Y11E60Vz3bLbbCrPmlRlnYrmTA4gRyTdCs6qNW2TbWCKYnCbA4Yd9WcojJRmv2rfiwE93DeSmCaVy9Ety6lhymV3zA5kTYSN9LbH
# DATA w2k0y9v6GG5cTeJZPkMWuD9eBxs82OC5NrhpJMETHzzxCetuovH+5Oi3S5vmTB3jnJuRegqdB159Nb0RA/cGMkkmxcetCz1NPxvv
# DATA Eie4HP2cMeL7DtGCK+CtoojMDudiJ23s/O1CNBZ7Z2Yh91i3QLsnP+JggjH87vCYt3Rs6leMDABbVxxmLPjpZWcl7unovTfknyrM
# DATA zVe11FkPe2M4wByMjr2Ve8FbOqd3SW2ecMnbNNmYS9XiFrFpXnqZ77xs36+TUToZxlA1BpyzeORNbchza3CitGCgkTGtdDH2D1Bn
# DATA gv1EU9try5VmjoBKu0zGi1Zqm5w7YopHW/rctknWhHS8AWX0TQVFWzPMJWYtlsBP/a5J8E03Z3+hRhETOlL1eGd5HZ2Qn/eGe2Mq
# DATA qouUuJcGU8Fi5klrFUl5GVPg5nWJeXNXFFXcBWjkkAmhSvquTJ4ooO1t29RHXnoum4q6bBrdBC79dOz3HWvnxWWvJl+zDY97z65y
# DATA YraPVRI3pHZEQYy329Iv1Zzt0/Jj4DmXVqqurhW8HIl9CQt4e7C/I4+AfU6edZPi8J4MPVn07w42ZOI0EvPjvrAQzZOmAcH7g4dG
# DATA r9yazjifY5P/9lDk7NHuIxE3UWe37LdYv7E4nWGN4zFN623mKIXBTq7hD8JIjW1cIqEIWbSXy8KIpPo+HeyYzjt9e23bsB7jvcFp
# DATA mXlDXdEmP00Vz6df3bn3jWedCbP7GTFXAXT6XTOe6YanNxaJDD4mykECqgA5jPdYwzpisu1xz7Ld2eEL/BWWASvgKboeFCw8e4G/
# DATA NDN2jA8+d/ufbJ+9nRkZ4j8s2/6jj+5/9E5/7rm/+KH/D0Xf2V7ngNHrjwlV3d0/83dw77JWqfyF2TdO/RcCtdXSXxTi//1FoVis
# DATA F2p/ERUuogDG7HN4/V88m//7y7/8y9tjJURgz6/da8s8w0YxN5JY5CXBfsQNJLp243WMGrLNif492G7LFj5uWMaznlOpFNi2m3LY
# DATA xn5+F/ah/Xswek5mLw76272NyHx9Cx/tJUN3IzaFjX/GfsMjWZwO7OcxTJfnnnv79tqtW9dvM4B6bm7uOTlj85wJsOxqXLU4m+ax
# DATA mGx3rnRHcwsSzciTIXNk8F3GqHiZVN/LiKjHCmbu6nMaat0dLbMc6Oa7A4fjPG9ajOawXm/MeRGoc+IUWuLTl+LSQmyv9S8tdz7o
# DATA 7c0XF64+l477TCZNzpGtm5vwBoyOD/vy5vhBnRZLCwHhJjH5776/+FwU4ZiKniK5UpRwByhHffDSuMvYx2Kt3Kgsvgcr8w4O0DW3
# DATA r8zdef3Vn71+48bc4mgPyu9X7s3he0wPc4tzu71d/sd8vv/RgikeE5iKkA5MPQgBNZ9H8kD/C9ks18DXyUWiMcSridNa9v4254K9
# DATA gTlWYcrfJkNufFEqal9ewoNRfP2P9PAQQuXvNLud12EXbfKQAi9fZnld4072Aq9MfRf9FEccc75+QU7b5ObBfmPS+pCGzLxJb/qN
# DATA uD4+tZV+VPTRc2zEzz2HJTTdlOtCN0K4/WgXs/C6Vros/heusIpZBLKDzq9oA8gfy2JNjLiEmp9bwhkn/IDI9nm9ERmpFkv8jnfC
# DATA 6cd4Agkjnh/O3Vtb+k/Npb8pLK2sL1++8r8s3b80l3wh/zdscin3c2bsOqt/fu71/gOe9vFGErlnbkHuMRPxqvT0RGYWbCb0Emks
# DATA iO4e7a3zpC5SWomejxjQa/4zPQ3yXKB3WrB1R7qQNCmgvTlsczTgeLQs0Q/z5p1sOuuMr8ZBpUSZwr1DH1CLTVFuRxADhglXnObb
# DATA BTS7qDhT6ZilrsGYdoYmdfb7VZvOe4X7+oO9kDHfepEcSpx7vY1qmTO3d/oPehD/3DGx4f51WM5hcwPXfvjRgn5zvf9AjwT5WU03
# DATA guZSFy3g/oe1yke42KViwTYar2i8l6eKx/tlwXSe0xQST0PrARf5yMW6DhpwcHivil+RrUa5fpFHbyWRc7DzeLc+Rr4Ypr/4oFBI
# DATA fbU6Z2JW9Lv4ffnZeqs/Gu9yusLqwkumyRT/J6c915EzHSkkYnAer8HpvoV0ZvJ76/p9r9vefx538tTqUSmzBe43H9znpUyKfBnT
# DATA I3ZFzAFU118ReM9K5iXLWGxgeJNzfqx77kOgeORu1nypWpuh+173kpHXhX/MvSU6NqIdw/GCV+M9nq7hf9D4cONwX5ZPi7pebkl7
# DATA 5EkGVhwHZYXpwfRfNo9kBBbGXkPLoy3DNa3Q+8wm0VWln9ElZVf+9EGLZCiXiyM48hG5pN3VjX6rSGy/I1+qI8uYLst3O7RdsGX7
# DATA sggL4siECNv1Plidw4v7TSgz7HkzOQdvLFXb9uK4AFFr68aKkVHVXbIQXY7m/JbmbrE+8wGHk8FomYSwefucRX7z5vrbt9+8eeOv
# DATA 4bKWT9duX1+7az9c/4/XsBNYGBDp4Z4pucPP3bY8LX4FhqeHmnh0t05zJ9ka9TszUbIfLr+Lips3TeaSdM34JXt+xqWgDU9t1bMS
# DATA l1Fh8/cSl/F/c21pJRwu9S7+taTuXf7pSn05LvVVHvaidbnMf1UwIW11PljMPnppyTQJebodr67wbvdJ3ubMaX05ltlL7eFgd3WN
# DATA Flfec0d2iwb26Wp/gPc8XOLKt0eQzEifgppbYs3NyYjmKnIh94FMJZoI77Q2r32K7TX8TDPFTvj8mR+MgZ18LE5B0zMK/8e6hlCu
# DATA 3h2OzcFr+6dan6vlwqLum8r3C8mK9HqMqVRrRNFPBYmBxOWzTVf2makRcGIPnW2YFEsMrnT6xPb8UVLtC2PRp9uj1/zEKNNCb+5B
# DATA fXbLT+v9bK3l/W/WMi9OLXRzMi9pYM9e3u+0PywuVtUyEBuadifOuptPxk6+coyy9RaZmqhM8YocQPwS92uXIR/bqeEByXYFm03G
# DATA lCoa7mj9YBprdZLVE2kxrXp3v3z95zffunHjyJrDnVgl5d0Z11fVVtcrFHBYMCsAzkTzphnLoogjt11hL68NN8Wrf0t+MVWnl/Es
# DATA 33rT/I41wJIxupEnG3vhNYxJ94gJn3sHLqMtZm6U//DWkUlEYsCWcxvz8WKG1y2b9CxG+kkWGMaa/YAYzui6/IdCrO5BPzYz/uWX
# DATA X4pk2TkSNKgZan2H9XL0JidtxDXwQF3E6KU+vZQt+F/RhWDUpAyRO+Lcv85V2NzNAeO44xbZcj70Dfm+2xtCSGaOdYSGtr5Oc2Ad
# DATA 9hvcCevrrLH19TlNtFbfE+pKHPIUO/bhzsHtN5v/r1yoVmpp/x+8gpXg/7uI//34R5fHo+HljV7/MkyHaHd/b2vQLz8HV54Idyiv
# DATA lpsvujHGPQbu+HK7YrDbsdBbG8B125pRkay2IKI7nOYV5DZFrWI/MabJ/o2dGfoG7cce9cGGnhPw5P5E3UF0H7fG2GV1n2QN4T6N
# DATA tid7IVEeziHZHPr+yLR/cm9rqDA89wX6W8J5KamHkgsSr4OozQK+k3UgxhjZR4l0IT/WYtfZM55IzQyB8l7zxzpa11j+4OibVJGr
# DATA GDHauaMy7LzbMVuBLBtdgI6k3ux739pF3Ge783MKH9gXZ9PipigUk85cDCiDVNNoFHuOdKTNyYi9zNwqMj6sUnufTv6e40YWPHKF
# DATA 57yRRSgDROckoAoeQvM8XWTsitvUeAAY8LOqKxl9xx4PxuzZtZQ82q509Se4EddH+zuMl5n37ErJ5tzBfzn4PDr44uDRwZ8Pvjz8
# DATA +PC3B5/h788Pvo0O/xZ/fHXwTXT49wefH/4S330RHX588OXBt7jk+4NvcDl/+Pjg68NPDv8RP8nd3/DjlYjrCFr2mgIzPZrk6LnH
# DATA 5R0a9fP6YWRsQFnPrg98y0+2Tletv6Q7ySfSgemh5dzG/ufI/oaoa9qczVGr11P7hCFnnGtXS3axpj4ZCLtwNhR1J7Pg3XmPw8eu
# DATA W+Uux8tcmBZI/WoiRzn2Q2qJyZdgaclkJSucW/MPuYJcldXjpKUnn9TaQguYN4tQJrM/mF/QZrEweZ3KUsz9uYuA462U6czXMEw5
# DATA /Zb4qgG3FwREZkWrtJ59nw+ukQKFh3EOK7RkTtySf73b9lb0ifI0y/rbL/vL+pdfv3392t03b/91MsmZZXYiH/7bkvfl2uDmXsHE
# DATA 59ybuUczy563LA14JIWykKm7cV/6oPxoOrjuLRsHlXOL0ztlFNnogipPcHjPv3gldp7dT3xauv9hYbFW/Mj7feHFd5YXLpkv7n9Y
# DATA WqyVuQ7yX+0NC//t4Gt0/39HJ/8VB4g/ocd/iyHgu+jgDzISHPwZQ8L3+PF7XMjR4NEivsM3v8R3j6KDL3nFJ/j7S+fGlqFQHYXb
# DATA lEOZt4WAicpFRK5z+rC9ly4zryjNki7luzQPvjfHiNER5PQ59phydQ9gV4fjoHcZ75q7n1/OhWohUwz/+8GfOPRhlHvEwQ8DomYP
# DATA OUWZyJCJ/H/J3zgg/kYK41uWFz4efHfwHYbEz52vG8tU8QMnvKWLcwl/djH66arxQcvlC/xcOqp+mJovWTtf8sV8/2dM5qNZkx8P
# DATA 8ToXHH56+CsO667yjI/A82CL90U92JJQ37+3Jxo98t/M4hz51B9MI0js+Lg6TPWexCPvNa7c9x9nS2tfF/C+rzavKk9ckV95S3ur
# DATA 9ZPukvf+8+X7lxbm0Rkvx31vef1/xW7UwvMLl1+cM87ejHtcH8gwvj5FnTbFmYzS/XBumQv75eW5jzQCOP5JbrlXum9bEkpt4Yis
# DATA p/N7JdG1tfHIyY+luO1Ech878+E/HXy7GI8AtrdLz3+Eix/xQbgMI8PBZxwDzPiAh9uy/ubwd2hh37N5suXi86deqaqQYV5P1rwW
# DATA 77Mn23z7Rcg7e33TUKcXwhF9QQrkG3QtVHkkmfrCGDtI8eHvYOX4KTaOKLPRQGVDf7TTX/OGOc3W8Ua6Y3V9V63Ts2uywlFXXYBH
# DATA jMRyNT/JfhYuYWeUhmlqgHe5AZZtGc2S38v2By6T/66uZkforv3RXDzKTkr/ptk4/CSn1r47/ARlIs2Y09KfpG39Tvtt/vwls9PV
# DATA xG9oxiiwz7Ug+ehMkz38XaRX8EvXEkx1S7Lzahur1Pk9aGD2k/U7eQMbw8U7y9M/Y1TwH5k26TXln3BkR87Wbr2+FHfGGRqEydH8
# DATA HBzo67fevH0XvnCo7/dvX3/j5trbaz+/vn5r7eb1G+vQ81w1GBuxjh9CLeBKmboP/blEL5yL70Ri1u+++bPrN2WzQjKhpvjrN+9e
# DATA v31z7cb6X719d/3OdWzh3JVLzPp3WS5dx4bGfJnWe/L57/Tv3n7rzt31W7ff/I9/jZMk/TfWbv+nl9Zurt+4/uratb9ev/H6zZ+t
# DATA X7+59tKN6y+vitasbNRobXHlmrbC8mpIfPXGg8z1jZG2tQaaTN50GRqrAp9q1Wq5mqmi3+vYGQ822jQPf6stDC0Yz+KPen+yUuIX
# DATA 2NRrQLC482bJhbEI77nGRGOxNMUaRIvihIgk00j4Gg3nO6T7c4453x5+aoxB88sj62vJMfxMer0tvvl4h/5K0tT48KPsZrm7eFqI
# DATA gNTGvfsJ+5xb3/nb3rKF3XLydNM2suPk3cNd90XMTu6bOOTbsNZ1s9k27+2t7XbgmMAaB5G8kN/Gym8u9oWoiqS4PuzO7YCRxb2W
# DATA HiwQ/QoXM2vHUDh5GUCsXhAxUugOXk2XGoNesyV3U9/zBnfRnEGqD+CMjHvmkisek27xrrkPP8pem5m5vpBBFvMSWg7GnM+1yf/T
# DATA wb/IyMqvONZyKP4TXRHoCjBA+NAlezXcDf5QnZiOpRI0DfKtKb9RthxMju909riFPsopjJG2JdMSTWeyD8zOy5EYjd+JXfMVE0fr
# DATA ITWpfGcyxP/gs4kDoJnJfoQOD/sCExxvwuM4W7HAPo+rJL/cTVjH5LTNUvJmKvgaaflHnTdMIjLZ0hk4XQHGFLeJWGDLKWYWan16
# DATA vHpU3XUXYhzLLOJdo151HsX5/HHj3tzLa3fXXlq7c52z0dz9hWV7r78pMw99cvHZLUYZ72PqfW531dS4/Sl3okVdsZl+IzXHoVsG
# DATA w8/VAKGNxi9jW1orFJYlhs4vokTCY9vKpMP+6ZbLbuEhq0hvgORYwvqXMSXRTfmNi7uSGkn1AvnaPEK/4UGcjt8bbms4Ca5D0AgL
# DATA hN65VFSD7jnFm9J2s5k7bZ3J77qJ7Hndl3lRhxKsadnZZ67mvetn77MIc1Ulz8wGqxTvxB4zMUuyebjdE/kflL78aatGD2DxG0mw
# DATA Tb2mbE1vshPTQsqNKbepG/OjvJdxc5OuuPl0sUlMF4Jtt3WJzfWfTU9y0jL7EJpuDbjw0ieYAPsoLzv4XjIz9/qtNX0AF6KvQk2+
# DATA uf36rQc1+2Uq1cica8O43ZaYse7d1zZJ2YI3LZxS5eZAr3EyEkoACWUWh21evmNZFjC8BI42GN3zz9sH6d4AY7w4pZn+Iw5judwf
# DATA u8yTxJEw2RkU9+L8yUoGyY/VMYZ1wtfiNP8yd3qQH3QWuGrtqM9kiP2dLO/8ESJS/8TnnlfNmxAS3d6WSN4kYUrg5DM0E4ii+Cfa
# DATA r5NmhwmjmzcP2GT5I61J9okH2mRicZ1e4Irtc64FvYlrOTr4F515P5Ok/0Z++Mrk9QtTq19JTcj65RpXGC5fN6/fffvN2z9L2Ut5
# DATA RWxxHQOTX/N5JMGV8+byBcbOquHYUhN63Z/xUoa9MYpHMl1l3hTbLNkNE57IWsjcoQb6xJskPvbKc5mooQ8/SozeziuYY2pno1rl
# DATA ah36suOAqft/jmQdrsvTz91Grh/6mXDZuFWUWFK/lDXvl9HPrv/16s/Xbrx13fpJ8EUqUkdWAo5/7S8K1F/JM/TC1+XCIDfYCE+Y
# DATA ko3clH8nm2x/EmPre/VKfCwLdW9xZXyz6s3hwuuruRkWJRLqanOjw10ibCy5XolTOrWAU8tU/Pm/mWWfeEu1aL36km9TGcDdv3YL
# DATA bxtRj5T5G6f2TEW8ofrc1LjoRPS2WXwnQ9u9lSyNXBbjFzLE/b31EWXGMR2PmafvNevI1Kc5q9q423KnbB1htQgb9nPT7m3yNOOq
# DATA jRBYNpcsxFG23r6w7ITNDTfy9wHZyVpbY2gf8HQ8zWggwTbazSt2R09YDN65A2wObsyl/emaomU9ozwvz0vky/wOV4v+5fZq9CTq
# DATA OjOCKTWO3DWLd8QnZ6N6za7ZtsJKdMjbVbtVfLYMamZOuB8sc/Qut6x5Az5yBtuNdxLvvLaGkrvz1ht34lGXXsbdxC73DCdE1IOm
# DATA T16IEyPJnMkBIo0m3iSX3RNp6J9pH9UGhY7gJmvdimV2L/v54GkIjSFONJ+FS3Pwal3SFF6SgP9UKm2dPBA1gnWtmrjcF3UW6XOz
# DATA e05Pxx1dTRIgbg0pt77AiXQxBTNp96MYFtRtIoHQvtU9casE9YDwV4l9XYii+VTtLDB8b/Bw8kaJ3QYQM57JzrVoJtacHaS+92wY
# DATA mS6M2/jw15xBPsGo9a033AqUcVVK8HLePoTsAuc1RfuDadb4NjNYsIHbfY7cvPxrOpXGQtNU0tE/rRVOcq94uZNiFAPb5s2OCkb0
# DATA CvN9HC2+rOewlxl2YaKEoaOS+tKGeo/cN8a2SVzorBXXZMXtpK3Wtzo0HZLEOesAk5APu8m6nXiIBB/QpZXu0W/13+vztL6TfTV3
# DATA zKUOF5l8/3Q13cS85iWudlsZyRrgV7YGdC5PO02k0OxMp/0rW44L+cUjOTNn9HmLrA29rEzO/k2RO+FPJgFaDnPJ6rbzw5yFwy+R
# DATA HTGc7+mA2ZPRm2oNcp5GHnTPVq8ozMEZs5D/SC+7qRayEK/Xcu+UqcA6CpiCe/6REVNsbGeI08CxSQnhNY++r6c/+VYZ9m24Rnx4
# DATA ziTJ5MEkK1ET7p5JrXLKvd6QCAiJmgReQcxyZ7o06OO4Zygic7oRJ1gaWYToS+4pdERzr9dLHhAIfD8xutobtB2xcYgr6PZA+YFp
# DATA GyKZbTnHK00AyoN6Q6rtztah/h8zoZoh+W8xcv0RRjGWyod/F49i6qrEYC5rZVhnWI7SNM2M4zIGuhFSTefkEms3MQsmt0DMaC8T
# DATA ZfIQmT+kNzfACyVPzSsgc6d77mV+8dxMkwQs8sH2AyEFjdahcYFwwwed9b2Bf06KhkDiWtlSzR61Spj0S85amWLP/9YYxHEAoBrx
# DATA n3GHVUpWHBncvZfF+MEfOe/oquWRlPdn3jaizaztNDJYZafDoxMsU9eneDZW67LG/5jD6eQEJ830ZFk9Z1pAvzOGCg2FJLQlWI8E
# DATA 7FqnJUMVIZZ/vDdDNcHNPo/4KkcJSGE4XSOSXKNmd4865oguHkgcMhaLV41Yix5CV7UV9yK3U5MXYBOPb3bGtPct7zd3tv2pNP5B
# DATA v9djIUsT75v4O36+n23EsbLO5cj51dMdYWIV58Se5vpXzduS/dKriHgZ6LUs8SVKDR3x9EyEoKl9OQqChKaOb2N8aiTPb0u+4vUo
# DATA O9yHc1Y9ae4KHCGxJ8TuObx5Z9qWQzIVEp2aLlnz80TL9pFYtF9K76RV68Lcrc9PrA12k1+bQJFv6Wb4zG3ymA2KzyaMt7rTpsv3
# DATA P4nPTd2WMhZ/nnBEJCNh4srK2xc1okW252XWkcYqy1+ieJOnXjdt5nwusXIw81veFC6JxDkdo2qrukxGaAgwZgl2dcVrtL2wnn+g
# DATA IkpQFHGqTdKcnkvPqUcFYecuUmjUi9vhb+lQhr/VDoyZtaWevrf2hH2rCaGO+68pUbnIFl6OuYmDZbbMuZ8Wj5wmV/q2xFW0NWkb
# DATA xi9LRkXEqgPOHpH4iHJ59tJITDuTy8K6Gryx1NpEqRTEr3ZR9BOHH7Wc+LVvNsVOwoRzLWtpXZnhdKJtxs7clngTkbFImHmTnaVH
# DATA BGpMLDIXpWyVqF3fSr45nQl7fa414/+Yv+y1V8hKRd+kv6TL6ziL4GwmZ1j5JuvSpVy8G8JfwtwgOt6deXtIwzvIuR1rDZgtJOc+
# DATA tnVH1z+XQ/5u04cyg3WNMQclBYopWPfOR1IovGyCT+pfkOM/yNaHbho9smGqUdZ8+izrjbJA0GTjdZ17hkWAnPrUXVrbXHiAf+JK
# DATA wO8d8b25TSf5c37jia+RkrJdO5vkXGfKrTj73jLYJlgPS9qzPnJLR4W2VUZ7vOP7hPySlKHVS1pyM95eeNTQOXuKTcwPBQ6bKDmI
# DATA D3rjvZ9IgFGbEkM92cDykmcuT60Q7UPMTuL09nuCUqe2IfS5xsY5Y6dbGXSTUQJ2QPfTrOyedHUnz0dpZ9Tv/MxNPjHFZpc8uWT+
# DATA E6+9fpSwkfN9z+94p4e8HuIEAMoSf5d8kfqm4/dbL/jNN1++vn7n7trd6+48zOvX70iPNYOoyANxhjWJifMlTvZJg+sR1aPcpiQK
# DATA eC72EmdGPrsdKu0hsT/t9qjS25feOTFzXAbauxSrTp4KU1ffKH+D0dzvFiSpccOcVWJBpvZjTKqsKIw7jefvg2SLTt36uZlflRL4
# DATA n6E8Uq/X4xWxK2X/gPjtjqpIGOVgqKQPoD32+htrr15fhKy+ghEYD/iw4+Gi+3vG94fOsks1TO+JqnQHZPIAR+jeRZPgxC4V+VDO
# DATA hQ87KFpss/H0eU9Ui0jvaptVrBzLGO/Gx83NYUQdAhZTPU/CCe8n+6hdnyWv9L2DycKUlfTsK0A7kcpdqEyTskkVJNctZtZsLoYW
# DATA qtHrKixJv/K6sebnNWuLWso88w+pO8HAe6GcRnPEDAjtVTZp6zgwHzwX5bo+Un7w3Qq6eohZEzaCyh15RTdkK/CGmoc96rRJnT5s
# DATA QnzL+RO49zvZJaxudTlsYrIz7bqM4fHPEoLhO3y+0d1RPSn2yG7yRmKlfY7F5ycaGZPyEkmcSOwe/8cJMYWpHV9T2FYJKyEhl6cU
# DATA h3FYYc8chEe/oCzWL975n3Kk4fzo+URwiboWmS5EteguNp1QsKhlI+mTnKIwCxYuvOUESV7WHujBZOG9u6oyX07Mvfk9mf+8KPVL
# DATA OIKEIwPy5wJC1vWwn949S6Zt+KcGI30s2xf5WdVtpmz+bNtajzOabG6ZvGbuMPGGySkiWyjp+05YOunHLMy6oajbPH5JJYN+c6xv
# DATA o10iQWu6gW8iZiKMubB25xnRgHX87ryIgiXC0pcxJfEcFOIO4JuqLNy7UkmZaXxwplTYJ/SXqfn7NxMVwWX2I2nCprrNeSOXM/qN
# DATA /qTeJJNxxn5M24G8qn57jhT/7kYMNKlfa2dKRCH/yTj2v9QD6erxtS0r1oIeJbuP/4u5GFPgeuqGZDPMucdSdtKXmu/X/DsWM2+I
# DATA d5PS7dS7yItZEfaAn0IzkiWeabSJ8FsytBOxD6m3mGDJKT0gPhSc3HOn/F4cD+FCNRPJSL1fNv5QNImL3Mo1fWu646ZLLi6UY2TS
# DATA T2umKtKPSqtjaoV6lTH7u8y9LuyIxWC/cyXgXZTNkheHnGmleW86RlxKIrpBz2r/nfgQP9azmanxKbOB87k7T5geuZStwPQKoCPR
# DATA /fjNHTWvKFWc7DyJH3Xv21hiGrQGm0gvdAaaRHfHntRe35ZWurf4v7mH4nuXygmlnCnP/4ry0SJw0a/fyMHCP2ROcnwvQ9In8m/s
# DATA Qxob57hlubsrURX3FHZiYtOxteBSLoF7mT1v0yISJ9nZ/vSBcfMzn13D9lrcxNZm7smUzf+NLP1BDlc+wtbBP5jB25aPPdKQ63X7
# DATA s55rwQOM1cDQ6V9Ji/0ET/o8a0Z97c68GIGX1QmnxkyIPU4p6oFBT1zWGArlkvU/66PE7VwprNRsqbS2tN3IezS+Tvfd3hFltXck
# DATA akXkVO9nS+WfEzme0ChyvdlfyswnwYjyhZeHSX57E2IxxTnvfN8TF1EmOjJxri43dON+riyBOiPFc1/yRz4TknaEz/K/eKd00ya2
# DATA LZfvTDv7ZcaPmRm6rCvT+bYsGcDkXb9PZF8StphZHY061xnke0vUJBcW3O6/2Gc0xRg0vUzRI0TZjubvPW+eY15x378Fnoc9uoJn
# DATA 21+2sXy++z21e+EW0nz6lUy42cyb6zNMHFnXcf5BO5dS6/f+ULdGJAxVd/8YEabO/Cs5sW6ZxLsIZTvkE/UuBZHYf56Dd+bBXFw2
# DATA FtWkx27Si2y2UP1rIW9ucaFGyfjauF/o1XqrVSlVDepkqdp4ZbXT5XJ1Wk6JwNccx2H3M4k/H2fnRyrUie1O3OMVrZbcSp4SAuMS
# DATA K7Xk7/r6AS5xZIxmNlGTsTfHj9TKb/nJ3qcvXTjfnhD3ANhQPNQSx4BPKq9ExNl59QuMHyYUk9pz2JTq7PIP46jyIgVjg4oz+9yi
# DATA HeXNaXF6h3+0mvlyUijOhPiAT22Q/HeyrcbJXZQpIp6VQpn9kcE4clw0PiJ++Imd2n2NBM8YzAmCybfabOdftaVyL+7g9yXvsWhF
# DATA ftcyl2cOxSQPoPimyrduW2LSbJ8wtye1lQ5oFuIgROLnrefwqOFqlhy5B0/L02R/Dz98ZfMjdp6LYZ1Y+/Ha4tGk7IpoNevWJU8z
# DATA qN8nzllnjyDpRZkzSInnMq/zOaf3kwO6uTylCJAoTr1EU9cbxLs2y6YuuKnZ+f/Ze/flxq7zTjR/8ymgiwOgBYCXZrdaaEMy1U1J
# DATA HKu7eUi2L6FoFEiAbFokQQNkX0IjZcuTcabsSmpSqVNTqcrkpM4LtBV33HYs+RWsVzhPcr7rWt+67A2w1VIymXgmamLvtdf98q3v
# DATA 8vtxKG3VTuAmUhFW88GmnQ5dUQo370tcO0hF8nuOSMHJ5qOdJFJNQm5yoB4GRjhdd7phhfMr60sF2G9AIIoCKE7eaESFPUMjSmUw
# DATA vkWDARqr1sihFdGT5qLDL2prGjscpixCQ4JfZwcjBhLXv38kcOjAhIN/wJgiGQBigoOM8pgc5cBHlZ6AQAZgfh9Xs9bJP/5j4crF
# DATA xf5XMPtRMP05xWrB+PyOo0BVQ1XhFfQcFwotEQpAw3QEpvUT8qD8a3tn+pkZGBmHbelAjOSiv+IErdMhxPrungPhDjSIjAjG5rP1
# DATA AHSmIvsckiUKxhjh6tDFicgBnIsHvh4BFSCbuPHEVFnB5DdCPlSwhw0UmFhsUMgrcAI1QgjOIwzegQxPiPjAxY8hXDEciK20hRbi
# DATA H9t5ceVKLuAxlr48AQWeoea61JbLmwMlrKJ+v/r66xqb7KaoPWVyu649P5y2AytlzFK2imnGdJPfydVZqEAgLcNc2XzEyZQ/C+Nm
# DATA STHOJ4VRh7NYoLXLfTcXBtQbOTmtdBoqrztX4dGb3RiKO6pkLNMzIkj87+yEcGNX2OfO5Dii3VFTrt0Fi/3dW6vdre+vr+Kw4m4G
# DATA K4Q2MsbpHTLYPniP9M8B7BYQ3yKtIf+vBkyFR1OmnuzCLAkH/an7c6dTKcrC7UH1ggqYnof+EN0olgS/zCLkVchl6cSvB4et9BPq
# DATA EV7iseuEHB9b+5QNeL8hnLpnIJY+l/DgwHuq/PBlWFtaFgBXdTO1jaRa1yB4lM1kzpn202IzqvNfd9bg0EUr3Q/ahvmGZMrM7hLN
# DATA 4SN3ZAeT2OvPjHyJXwTaMnwws6psuuD5eU7wfJbHpCEz8+8kRn+KcF2ydU/b/qds5HwVA6RpvosFJZZuDdCj7ju7oRNPrLzIraFX
# DATA CAgnL7aU99GnwY1FwQxNFEVqm/em3X/GsckAV9zUCf57uRWTcfAzlXrQ8sfAfJec8dGsvwi7sV2h/SZ3+E/CQIrwcky3XItl6uKn
# DATA cKPrqANHat7rsDa8UbG60c42XeZZ9VffcS+9CrFjExjmqYzcbXyQCd4O0dUTw6P9cguT3YdUIhsUJlznjZ6RTry+syCveMkXfLHu
# DATA pPvo3ulrP9X8TlG/NyZN9/fypLnsflyFFzfe6u3uBE/070X2k3OF5bcZRvUohflMAyOeVi53Pjyj7f8pO0b8HPFQ1BXA46n/MomQ
# DATA 2C4YABSEfbNs6MSF85RoVxYxesep/9ux3yjJEuy5KRonmYMh04sL6EQnKPc3fMyaNVJMeVUWM0Shg1db9Swa7QtPuFVYLVm1mEr+
# DATA bIRn9ab3vMouhYn6Yk3V4pMmXKF0HSQK/UyCOgotIQaIly6aOV9867bJ6I83Jlv8x/XJn4mD/kca20zVwktuBADuyHhSfXYmnFXD
# DATA suKA6TjqKx/sVfAUv+X416R4H9OawCr7ikeQSOGRHoAdfY4nitNnkCNYzpAD0MOfwt35V3Q86PFB60r0rx6Tutm0AT4plFDhCPvq
# DATA o6+M5VYaZxTSYccnAYRjj/PxUGhGcg6D6EjopyT+irydCJiEIjjdu3EMuTajJ15hpMwf0HkHrWyFR25ei52aHLGS08KBaiYlN2Wn
# DATA 6JPEVzo0Nrge2UsAKkWJHZUSKrMLX2YAWGfpoM85gIacukRY+p3VbJeYra2T+vYVrpjfdUFmuOIbK7su2ZXS8Evjt55EHzn21WJD
# DATA go+fSDGAcEVIFlMCcEJsIPVniCwj7OkgLpJi5mfbP3aqnsH/LLwBn/I5XDIA4i/2KSb3m0QQhEgQ9S6gGyg3i5akmD+6IchQ+Sp+
# DATA 0SUxS6wF5RFFWajBORO4lkyg9sxxs/mpw5bqJFozDfLgShlLPz3wln7+OfvWNM28/6nbvRhqrnB2BKg63i2dOip0SJ9uQy/0H7cM
# DATA PKnruE/hJ1e0Rbloc4155ckWyD8k9skstZje5BbOkadD1b1CaCdI4ICJhC7PnjdOnPa5EHRdRDJz/FfdyK1reE5yn9Fj8FLI5Dpr
# DATA 5BcIEEjefhknNiNo86PLYJh/jStXNO4KWCZCd2iL9QeUzs4CW6vZRNn1/FPysmUMNfY0Ltkyy3uNV5W7n2AGqTOeEUxy0nvCwW1d
# DATA 7mI3s+hIDpxtdwLBV3O5hHc6AiWTg73gQuAlLtbgTZ8nuUrkbMw8bIGOCD/b+YoMHBnAfNh3aC1NcjufOgAoJvwAswfocQhB6vL2
# DATA pIFcNQl2wc3qUqH3IdIY/xPAjJ14+HAswy0ILS/ET5HFEEftsczNteEAfMnGx5gWQSSlS57TTJNgNZWXu3c8eJLK6rMHbSbRdC6E
# DATA jnolE7MZA1DFCEG+6dNQggzowFdZ4STIdIatM0EkghtVKJmE+2jS6ExzS5enDqt1Pd4pEq7SiThb6Oj/qWGjxXOGw0ZFud2j+XA0
# DATA QEsxBPUiZeNJ73T8YHiWGr8t5nP1IbiOHetx492pzp6cooqpCuyffTKXcaXblm8QDf08Tu1K2DQR2l4odJ33W/8pSoQvpIurhJ62
# DATA 7XD7cQ64lI7mZDuaolYjx39Mwm0jGwYfXRPjIHVu3iwbjV/JdbNLOzTRL6spjyuSwxXkX3VzZCkmKf/SY7B7ziygGgSlvpSAqzUA
# DATA BaVwVrfnpjpeRuCyb4MHeaJpdHfrE5i4I6AxVYdQWMPg/Ms8kjCxWXEvVYjdQMuZZ96a+Mg1+umi16TMenGtNN6MI8xcbJl8GESX
# DATA hbov/OyNSm2hUYd4s9pypSkXP3heTzqabCk1G1w5NYYzDttMmlAVT5eGb4xzTFE/mcTTaC50VQqwnc96B4RIKnm0RgbcuV2NhFvF
# DATA UEaPJiazgs/bKZCyZJZU1c+G6eM4V4iYWq2R9VnyegPyqkMWzdrD5HH9HXrxTrt33L++/OPe6Pj6Mjykc+IgAmXyvaPIow4k3+uL
# DATA GgZrNXkZjz+AJxEQcc1nHrLh+ueW+q9WPXiwN2odDj2P1Dx7dblf6VyTY6MrAOrem9OJU65o31BCqejEEzbnI+EhcWkwXLVTF7a5
# DATA yGfmwnucOR80+qMJOsnHT6KfTb7Uj6yDmnFvS13dvIcbO71Nktno0cRm9qpBBwuKRp3NESPvgGM82wNMGco767pBhu8QsbXMvyNp
# DATA H0OFoKXYS0qiLle9uU4jJ0XhK/o3NIvZZJk65CrWyNY2mzIqCs8pkGiCWgZ1m9hFY6/U3GJk6MA/+A7KzC7SibJMgNIaHPTiE3Ac
# DATA QxqwpORjp+W3HE8G6GDcqdUD0umugaNNT9owX8vU0fV83sXfufL1qPboH07iNhUQJBEv9ppCEpSRy4RylzvAOyWCq4nrZ6/IdTXJ
# DATA vLNdmIdskCNh9LGAY3i//sdNP1+ll2LGKrNEOYvEKzxAFca1yOlSO5SdYbEfYNx2FddtXs4AZq5OScfkPnSpqk4w8bs5uJieoD06
# DATA O6Vka/fdGmzscsDPcHIVNFLivLZz+A1as51ZWuvezBYXa8c4joWHhIXx8PiZgh3bN4XQyrXi2F7rHqJP63oESjPgusKY4UnGQa0P
# DATA p5/oYx/6wG23R/wk1eJRye2Mw/pME6aw1HpmFl1+JpUvGa5fHGU148zZZ1823q8DxkSj0eyjJ/hRhhFPWAFjV1vvQcsfcuIP8365
# DATA Ii1ZKQLa2mJ3hJbqccZBHHje60itt/XYPTSTn0+bCWmq6MzQCPFoduQJzKIhjSfmhcyCdtgrazw14CwXCastVZ+kQukM8RUzTddc
# DATA BYKOvdS8jOpCtT+iZWzHYDg6IKISP79afAsLQV3Kp7rL+zBzUdeX9dTtPV4il1oeHPLZ8GhlQEuG5i92k9dLOW5+QcfU0mY0Eikk
# DATA FaaqAToKM+IICMozcql8CnIfKyFCAbGWNqqRSDapsBaWF3onUMz+76hEkqWKol65h6J54TwNpmlU5N8Ep0tziH1e9fnb0pY0SGrU
# DATA O4QRuc/FfodLJSxlcX0N8WSsj7ay2SNr239nR+N23tX1KX3HXQAfNsQ5iYxL+pZnSuRuoBDG1gDsvIxiG4tDYHLd1fCGmpxKqtQa
# DATA kzOOzL900wgOlv/W6YJxU7VZahV9ShA6HwR415eD9y3ElO9p2GRea5pFLRAPeIYt+ApQCaqRA8el0Be4cgmWR9bPwuEFHR3VIvee
# DATA xMthKqw+uuckMazgQ/6JJ5P3GLP8xqAweYOPTLYiNIXIsaR9KUxSa0oncpev0k+TUBgRpoFBvTVSjknt2FxwPobzavdJBSDljg5J
# DATA xpK9eMxnNAAGm+yGhPZ4Cnf43pkgOB5C5odg1zjrHaN0DMr4PrArBXizrRRmIfQbnf+39Bqdn+Iz6ur879JldIY55xogTqN+ECKf
# DATA 0fmcx2gIS2qhScSFNFwNLQ0QDvNqZ2B3Q3iDnJtWO4Fu8NcKu5DEJ3l4Anewo5jhITc1Am2BfhjWx+dXXCMe/jT/Cm/AhOKNB3UE
# DATA qcROK4brQONS3KaM8SgSkPsvzk/QBFV/HnC1/Q0/u9yscO17YaQX2dAzhu5QYMgQQxnfxRKABz0QQ6fY5CmeISmSkE1qH/vEPoNc
# DATA rl8ncIQc73gI6gZYDCAWaga4KaEbUhbViafO5wYTpxg+pQQIIowAfBY2IJb92ll4iEC8y3pC0A5dmiLCEzEXdn+DS4vKEb3FhWXT
# DATA RMXV/EorUkob2ArOKScr+7rGxM85jCbnGXWFVp5iNL0Qf0gJd0jkUa5OfCVb2k0C/2LeODj/fgNPf6vxc5+zDBYBadIjj5QbkH7E
# DATA HsMn/cHjhpMEB2Qa7DmE6qmwOTk2nLcrN64gBw79p8Qx3MNGkcv3c4BMEA7YX3Fb4UFIX0suOGi8yaDkKHdGO6xlo6J0FO1KSpkh
# DATA DHXYCZjymC0qC8PrCwuTwoZHqB1QJ1WJEop31CUW1LtRYW+KTuKAX8/4EWc5NRpKT1VMNWEjXmjInX4DcrJOEzpNp7um7IvriWQ4
# DATA KXOlsJJoV88lD0jH55JhAiX8dBB3OwFVxtQ9Tx24cmYN8qI0loC23xSMkaKdc+RDe6mLn5O/eCoE0WIF3pRell91WzLczlCaB9hE
# DATA 2GsqSO/1RG+ljEYOfljQVuJMZTR3ytTkhb3fqqwSgRgKC/DZmEDfyRMMsNkZ0voUATuoEJEoyKP7rJWHWU/lrWne7XYt5OVQQdB+
# DATA KTeu+LYVy6qK+F9PUqRQ/7P75ztZ6qX5J+W9/k2IsdB/rdI/MNsC2vSA+MqusHy24bozGwEqxfQeDr7EIYiQEVssTAFpNBjGIGwW
# DATA q7TAlYBuvzWDbW90m25DEUx7lXZxMls0e2cvyJsXTExXxoYg8uR0E4JT+UduoJeyPLg9iQsV5YqkSY74v08ZwgniNPJCl1Ax6X/y
# DATA yA8gtaMwKDgVP/HE9kXy8l87rQtVtYtrqSY/5AQYjj5m0OpQWTi7+aQlWaCGzyM4ZTWCkjJQB7oKSA3AP6bAl9+w3leo5xhW6Xkh
# DATA yVehxNRs+mOuAAEVH+w4M7c8ELl0xn7hw6DLZ2YMbdWIC8alVdPOAJxD04Ux0zjtvoHKkh8bIGoOXKnHir5ysvKgiwmaNwCbfVYx
# DATA KsDpXZxRpTCuRh6SdzYuZ2lvAVyGLkX32qLj5nVKqghKG2uzRsoJn9fNRD630MZ46fwJredfmMAZIYCItKGkmwxqzCV0v736/cwy
# DATA +H/zBT9jVTNy23KRcI20+QSagQuCCjruCSyAFYPMrp3IgTIz2T+Z99C2bisRTEDkpiyYt4ErQLvinO78ZZDdkvnv7eoagBtEGQf3
# DATA 7zYsGc5jh6R+UKUYpIDtnUkJ+3U7POPxZn+4Phxx2M0p/OEBmMj9ff3eBkFEL8H/qqGfK2UgJyFU4WQM6+zYOUvlj0RxZA1cpBoh
# DATA uAEjjFSrzhMxC1Bixc0vdX4KKPulTkHjbyLoKMX+JhESexovNROkYSF4umxG1ejSweKw82HMQV3lvGHkWozeh/jzorY3W0/Wp3dc
# DATA O9z86nmQL/LHCP0wJsXAbKVwbLXcdsrwXsl0w8eJuFwrcQCtvyjwVrQXZ0AM09rlvihDNUzclV4UqTKLg/YV4VT+W/n/vijsqGNq
# DATA CQXclHOb9bG/Qw8DZyYEmCmwmD9VApdU7RnAO30F0IHiu0wLPXTaKsLf81euofOsLFhfNcp9Rrw+4wLuXNebQXr/2Hxp7qrwvdvv
# DATA CutEEIDh9liO9RemnSuYKirGMyafr0r7BRbjVEDTSyz//OHPMN+lM937rZTIqoEiYjQ8A0GI/RZhkbU1i234wQHL8AebXI1kRhcM
# DATA eSEfTIrz3jbCCO2ReBlHYUU+LRZY6jn9TYpnnVksWXDMqZHL22T7bpnwmE4Vtz50kumgHsG3qSDlTrZAi9iUyR3VWW4g6KrGNvh9
# DATA WtFnvMnmK71ziQaq/Q4HThvEbhkyzg3vpeHqo6ezjrhIQpBxTnFF5lv58pJ9D1Hj8AjMF1dcDpOUUr0RLMcAQQu+rkFdIXYQ/fzB
# DATA e+mMRQ78q4vzLRRVx15K1bRoGx7iyqrpE7V+jsePmHCc0ffGLcYuA6bM2tWl+pwjRSC5K4fXF30BU3z93ubW+xurm931lc3N797b
# DATA uE2afy4oip4wie9vrm5QEIU5Ld3L2++Gr+JcInDBfXPOtufn9Uf7Qqsx+Zbfvfu77WvLV5fmi3N/b+Pe3a3u6t3b3dv37qysYfh+
# DATA 9cHZ2ekY8sap5kekur5yd/VDn8y9ibPcvP9ud/3+ux+u3fKJAwkL8BHBa9qOqh95XFrbN9p4y/rgu2u3oWYr7364CrVbfW/l/oc4
# DATA NCB+nA/ShtxZ3dpYu+X7utc/PiQnE32BI5Yd2aXlepLbd1ff/eDevW/LhOh+sLpym7LNzgvR1MNCxchFmcxOhA6XKE+4VHoGTSqA
# DATA o5xQAN4PsONBo03w1ANc+XWKmuu0rrxeDQU65Y2UzxtUC7RGtu5E26hUDz853/Xphdiv264kG4xmtn/UOxh3KMsSYlvK/40OAaxC
# DATA Dul29Qa9spsDfiKbASFA4F7AHUwRn7sD9czjH3pblldhACQRIyn8a8yVhL9fBfzXj04Q9/XVS/n7EWCpU3jcRPceoYkSpag/YYVd
# DATA ykKyI1A7/sE2RhHpApvOae8JWrShcWiGaOHfaNUaD64vt3avL4uVTbtF8aA40ijwoM6wwknedNJ+XA/hc+Td9sciMIiHVu8WmL7X
# DATA B8e4cn746Gz9fBf27W8LVD3UxLzGn/AGf8VIuuwO+x0cd/aCDYwONf8C3HwhVp7+TEbFduyvUeUnDpAEXqzci0+JWYBVgh5Z7ilC
# DATA ySBk7E/J0xhcckhZzXpbgnB6nic8lZm5/6oTbDoXPN8mH534CnWqF4LoCnP6VZjDm6sfvre5tbryYfeDra31TfoShvSt5eWrc5TV
# DATA yq07kN/K1gfwtDr/sDeaB1LneXeTne/tHQ+ajwa7oyGADszdfX/t7ve6d1fgmw9WNukbMkiOSKc+JuNnd/ccrv1i/YaI5Jswu2F9
# DATA mfVE1ze048DdrV8LI1wRRA0HsTnYg39G1Wp1DubQdqW5WcnUDlBn5ym31hh0DZWdm2gzZPgTfAA7Yuf118FFCHyz8B4xfzI4mz8/
# DATA OXzsFukrbAICxPJvjHGDePX11+XDVys/rsDRdFpprv4IeoZK2W7t4FsAFjYFUeWPQdU7vYKi656D/z94PNirzIs7F4ll5CMJdNoV
# DATA Sl9pHiAsKAS/w8Vif/9mdQ66Ysf2Io5Ml2jFazEQjdPKjWqR8zP6qAVDijs43Mrhv9F0wMejYdVD4iBCBiPiyLdJsfI8dblOStXu
# DATA l98J+kdNXySsROYLMp7k98xfkQMIenw8xXt6zkca10NzYdHtoAqJJvkff4zZkwsDOCtcuwaQp1iVkEr9GKJHEPoOWqzfsauDtg/W
# DATA Axxoo9oQVb+w2w0YephuxvoxukUgbjEYmod0AcdE3A02ifOcWFhamrXRolBA69rTqP3wYEoP7D2AImvUeDVyPuqB1z5NARLFahoF
# DATA Cz65wLLdWVqQiuFxaGM4A0ZtQtcAOeMO4R2xbgyOhX4PcHKsUpoycS6YeMCKmlozYF21gYiOyhgc7aNP8RGlo4Jyu2FBgbmkod0T
# DATA U2eBl9ILgKn4bXriMHvg1DrcxwvIoISnkBBFIOV4Hn0J9h5ABq1TON2cbt/nkqwkrOpC5ZtBmshDCRz7F68uLry5NPNSsq5K6TnG
# DATA M2uz6dHDXJwvsaqgbsbUxvu+iAp/0NsXgVC5x5v4v3dX4fCp3Frd2Fp7b+0WIPHQ09aVd+hfuCkk76oNLZIkz81g/LCYpMH/lDYn
# DATA aYxo6oyRUM1Yj09V+4HnIBwELXFqGo+PWuurd7rYbEAshEvDBv1dw0rAxaIOXkuHB+DfUDMdRWIxfgnnOfo0CLhPV17CqUbOA7jJ
# DATA m+6sBzm0BHWMROXKjzm/76xurL33/e73ri28BVs9dBlM8lsfwH0o+BJuKYfH58eGgRy/3fpwU6KI8M+Hi90lCZDp9WHO4STGzaAF
# DATA p9bwDF1+a3i+yP7Au8sDtCDzBoHbYJL8my6zMMRKZG3UJuDH2+0IZfUs56CD8BgiCWg3QvtO0BcJNCa16uLSm60F+H+LVSfZ++0M
# DATA eqC2hPgdj2stMBJqtZpxlZFRvDcG2fJRgZ8NVkK79dGod9rlGtXgC7ZhgPykm0bHXTgxTxDmzkdFyg9/xgRzjT/BffB0MBjRNAO8
# DATA J/BV6aJRTgR0N9/w2NGJW1xMyAzCwLQ/QafiACIQnTIwhO7nyulk0X5hujR5uyDOj59W64WlaRMgYqyPfsr71fdXt2ATxJU4v9ha
# DATA xAvTB9BN4KmkvTXBZ7fc0ILm8Qj9rPBmBf+HxJd0XanXy3pyCTjCYTM8JMU5VwE24Yc1EGLVyFEHlBeco8sLC+W9xYcJgxcFN0N3
# DATA U5U7x71NuXDYy8ca+mDGtw9/MxuPA3fM8CSixYBTdHwEFtJaa8kHEYUJeUDD7c3yyMto/oQg/oHL0YMPf8acxHjBwQC/rVvr5BeF
# DATA cnvrhyDGEkASbEwNLrJeF9KXPwghAG6yv1Tal3THRbPIvzDrF4orJO422RakkoheIdAWWfO6ILAiDUg7J25WV3B9iRjQPds7pdlP
# DATA /mYib3SPhsNT9CTj0EHQ94Bg00XLEB6/QTzhNL3e2RGQdvb7oM0asy9LFW8a7em3FthXK2TL6qKucrg3PPKReK5BecKaUAHhEgf3
# DATA 70xjWZqWb6eJRW6q7FPIKI5W5SL3yUT9thNnGGMA05i4n5Mo8fv4dP08sHYFXaoKZ6jHAm3aC229AmMXwuTbr2634VgIngbiYdIP
# DATA eNUIutiF1gbTxizCsEoiLO77g6Rd0DVUFzdPjgj2D6/PsmD2q8w/RI8vpIDJTbyS4uEnD8gp1lZAw1NZMrhEzu4bPn5mLIiV304j
# DATA qPPfU+60cAuAW3LVpD8475Gyex8usGqPfx3f4NHjN/B65eJCL67LS4s3KxPnNAHJcVXyN39xpfKDC1uRCZT3Tq3NTrP1d17PZYRq
# DATA BJbSeWFT/7hLml3ygd9AOjW8IALr5sZCCYEK3a4kHva5U98Bpu4n9ONXdlngvspRs78UCZuXhZ6zZkn0zs8gMhhAqU3/k0jragWq
# DATA HTb77Fd977pFUTU3FtcXIxwbngnQeXNmwuhKu7EQzxibipZdQRKRb0gxPSZVhlVRLC8v35yDAZqbUnquuCB/6gff3sKyL/ycnFCW
# DATA Q7b+VP6i8oP5j1qPADehSdhQrPmCyxb4zAOfy3yI0/261pQt6LAxX4T6E6lBsDxBo0i65XlYLYcnJsHhuLeLIRB8cYOampdnKLiR
# DATA Y+Pr56PDSmd5YZlfyvpwDZg38/7qwo2KWksu3JSZvD4a/Ai0/KBvGB3SusCe92uDIQ8jFd8bfqK8UQnnyUW68VCfwl7njrJxhe4J
# DATA rSX596qMDCQZDcgb9wFstyC7fjxwzZ4yZWBNR1PmIq5AwZyIBx9rYa/gmbMacg5v3b7+5ssumhUKvgYF40N4HX47pXtw7Jam9gdO
# DATA u/nz8Wgeum80YJFi/sHZ8RG/h3EfUjCP/2SAImWX8O9hHlXm4T8t80G/D6YjCC0bVb7XvMU35ybqwZv32BwGEsgYgmRAp3/0CKIu
# DATA kq82EMdxBArN9SFo55+gAhLCyiTAqPkINKbNvdFwPJYnQTZuHv/gLyrzj7ED0Il/3q6zPYgaBwwRuJB1d4f9J6y9WPBL5WB0utdl
# DATA dQJf4WAdLIyj93ipKHuP0jX9BUunTICjKpIAl1+O0IqPPmrV3nnFbCl0NAGpwBMMv7yZX8HResf/zPOqlwWL63Vujo2ea+vfud69
# DATA u7oFFt9v45nmqtg9PH14vTtA2+q4ahPfunf3vbX30bBMZVf7MDvJ6bS6CzEyjMo3OKHtCLJYhhciGJunyL5OgrTNojs8JfarC+v6
# DATA B/p2dIlpcd6tA1gqMOKky9SMIAD3rDqRrBzwz0XoT4dpm9Ia+GQRPwgZr6i9ch9Qv1Nr3EfKKqx/v6H+ujbsYgbPUmmKcfS0gMv6
# DATA lv0iC6BbNVGCI8eCw9r6w+ttJlfjMAe1JT1nlmSirhYSF+EfcN7W7HgWuYBCDTLTBB1QpSImZhaV2xwBoS+30293IsCq4al6i+r3
# DATA rH61MyJDPlvLpcaJJ1OQeZvkBzmiBent9HQIRx7U0v6v5Nvr/lucy5mkj1G67B1xC8J3xP9M73JFRu2b7i5qpzc3frGay1j6O/Gw
# DATA nbrMGrzMOG/860vk7roQNuIxiBMYi8zel+c6dPRntmc0Wogos4NeUo4qSQAKgy7qFNJJyGxV05NlQx1kjT0nMhDu8aasn+fTr69W
# DATA n1UQ0f7MhegWYfbl6DEcvWERPQaumq/CB3k6kltQqkwFmlmx/zK5pNEWW+Q0y51v84huQ9FNiPvZKI0Qyagg7ET85J+RVgot8V/8
# DATA pQBQEUTVNBdauEr20KM0xvp1+3q9gD1bP8y6CJpc2R+S7pDGD1ITBNuj+8pcOn1OkNWkuJSqnEhVLmsShwxlax6dRpc5kcTImJLo
# DATA +iC+sOuyU2T8ZLx3lgIty+PkCMm4bnLKQj9NXwAxmVOUekpkrpwWkjpxo0VPliigF+bHR7R9f0SBbh+1WhC3q/c52XrJT4p0SmCq
# DATA ERAr3CUXqjkNcuqaJdVR36x62fLiFSQjIQxIrvWpdznxxMXEw84XXRGBLONRspRcfVUYMNM6dSczvYlLAMMdk507r1hPlmwqhFxM
# DATA CHJI6zE2sIc07PIm57h8qDqV4BDU5zCIC+lXeswWfX3wqFueQbomNT3iYZ3RtHeZfxPMuClzcFwH/2FSO8gg37OXWOu/9fUpjMHT
# DATA 4zQnG3H3bPuORV9dNLAtNlzOJZ/ZHjVfxk1Nc9AJyY7obpxKpqXfSLN9pudCcAnQT/wdICk/J1MThIc2C/A20FXENBSeTOYCp+iM
# DATA UC+O1FrOlGM99ZJ0KxaDCTLC1Fxm3uYLy84olqSQ7Bmm1VMyAJD1iJSjIEX9lG1NBBlICC56kue2rJT7Ztuf09idWrG5ojMnN3pp
# DATA oxvRbTC5RddN+Gr5Rcu5L+EREnRX/rtagRAi0h5tuib4LRUfW+zPG5wWrtVlYyxjG1TcV0DnGV+M2xE9N0eiRCJT4HCfXtmR2OXo
# DATA 8ODBmV4NGnJcdVG91ZFgeHLeg+fkwIffzWMNMDCDXeQI8EETD872xLFunt8KsJJ0BVYAdD9AG1sDVJ9zDBmwgeCJH4EEIHE4nvxo
# DATA gQbIf40AZ6fQSgAvo3zFyoiqXv1TXAoWrxlX5dgAbLLf4vSrj0+RMXyKbOZXFVplfxlKzLzQ8IrkqosOJyFEnrSJRgrt5F9heUqM
# DATA I2WOz/rQzhYqCk/B+cUNEM+BGt2z93sYIY1SVELcaqYKaM9cavgbkseyb4j5WdLGfIQtl0VN8wXB/bMlbuVpGx00EXs3ha0UeTJt
# DATA aDUQH1VUFHwqLRf3iCooEQl4Uo6delajlJEIif7xL9mG/8dnN7VlLPUF/Jn+KvsIdOasH5Iaa+n+nS54GFAygBu/cVlvEM92Ss69
# DATA P6T/kl6CklMs4IPhI9sc9exz+W3TX9QR/BfufPySaFLO1fuvP3goTpbmIXGfQfbnCEQ4FodA9yvAkeBMC9VztvOKJos0grMyCoGo
# DATA 4sba6Ia2w++2qRk78SQuZpdttb/VRD6kxWtIaeXye/GL3W8rdDZ/Qh4a/xVluy9+mm2YagpmnMpFFSqYqWkloNtLqmHG3PlT1HnB
# DATA jHrQM2/x1DBzmhVufEVL29Dbw326C99yA5aqxT26sdIkHtWffPFXhPr7SazgOBmwto9ui610L3GFdZb8BezXldt0nJk6z7ZoK+Jj
# DATA D05s7M1H3QDLkI/HqoH3wvXYRAexHsqv1YuL1iZZnVri7jeZIBpYbelGAwXUhXoSmhRHzNtCJDQ5KQ+W/OiM821Url7Fi7jdxAyX
# DATA l873Hzx8p/ZR/406WFbMP5Cb7DDS4JRfgvNChpuQwY2etw5g0pyitIS+XdJXRaPcJD5p1h3GwyvjtIqmuEFl6cYb6MukYFJLratX
# DATA W4tveOW8kV1y55J4/wcbqf3EHC1Bc0XoYY3g6fUzXIFj1naTlrx4+kr13UfJirxZubuyJXPun3Geo0qAvLdYAoBfKpKR0FUyPTOV
# DATA 3Qdh5xEcK03ld+I9+mRfmpBft8XN0Q8rkl+ibfyNNgEePgsVIc8cfPmlFp04iGWRpkqU1e5bPOfcYekXkMjU+OfROLNW76J9e4IY
# DATA 9KTVQjfVsQGdEi00FZC1+eSO6mzpoHhAX9Eqcz7AEW2hHBz4SqjZL2A7KTIeia15BsPRbTYcTTEXrdLtD2dEaPGZbixyX8Z2pjTp
# DATA WqlB6DIMLPLjBbLRYaJsCubY/84GpRJJptAkEJh42F/1GcXpfYpLl5I/xxPbwXG8ALDyzUqQvdkYnO1BaS8YqB7xCfUCHDPKYRd7
# DATA 7s88qxl1iQBaYJQQGlLkYg5iOXh9YO/xGQueH9UCQzNthSjx/Z48ReAIPdFegK8otJF2w5+hHILhjZ9YzPlfk5NbJlIxghHKgQtL
# DATA iEvALA2+uuXkW0BkbGJ9qM14OGAD2+nNazaXAHFtiDG6s9GwGY1F/rsXqIfzSs5kp2qCW5blIOMy7tQILnC1UYEoWHYix1gC8v0J
# DATA 3Bt9J55Uc3GyaZHo1F0bcJahBWbAJaafCIy1v1v/FUyyX5GZwfXkzUox0nl+RTGyq6PJ5D7vjTlO5SupY9UC3kOEgBSHQntlBdZP
# DATA uxwOjw3MkV3yi1+gwyyH8TwhZQhUMZlFeZ8U3lL2YXt7UMsBjTpTukNacyEmVRft0qmCB9QCm90fP+k45CWK8WMvd0odQ10U4LRF
# DATA j8kRH0pYpBJoLcDW3yUEBPW354Bg95RXAj0k51sKwKw6Z+yqfcfZg7urPj082YVw2L68uMFvrthPYm9/F8uYd/k/3I+q4rdZWyUb
# DATA v5gPzcT5+6nMDAmh87tvGFpmQzGD8gPn/VrI+sqQPmQeCqr7SmdK5f6OvIkoRp25H4wPMmndkRYickue8WiITfnIOjG9qcFgvMym
# DATA Zv2xv6qmFAIuhXWOYl+dlcAsv8yIFVYpE6no2Zl+TfRpz1ir8lKq66vm0Gq2KQ4lR9QkMVDx+s2s3JQVBxmduAimdLqadbuX2BQA
# DATA /1xZX2sE4/Mc0TEY1fRp5Xuj3hMP3PCZEDlJUArBNhho0vJVmEVXKGCBmzGERu6knr/AXK3dfAwWph38igt6ztQ/XVrgsl9WW19Z
# DATA SDhLxQpiHmacaDzhCyeeaxlTLRjElekxTF9z57cqf/zbmGwp8B2TuA6cqW45tgzbV3hWZmi+Y0Rg5V6hUpFpDS593ZXbdyBiOsB9
# DATA mW2/8/wtGQHfg2MnOA8R3nUx3nYxcM7R8OCAdRIXxjcZ9RMMoYx3mlPFvr2AO8TjJrqBY6KrCwT/go8oKTy6VhUfa9QLDpXqHPaw
# DATA EXpIgfb/CG+HgCsPcVx90q5w8Ug9yn8lCEyFLsrKryCIlH0LJTxJsjk/OgQKRM7nZCj1BVTi4T7WbHFh+ca1N69DhcCzv+8fTCaT
# DATA 2RCi4X6hzk7cdJECOyILAqQRY88T4rYfUkAagPs4mE92svpdCufsbAfxbhJY1CZJMv/Zw+ERmALhQ0HfbHIANLvWozO9B+VkVH+I
# DATA W4FRnodWzMuDgpyBmAMUe+Pu8KRjQSP7u+KJDtxQZ8xeocZxjFU4OnvwBFzILZ4kg4FO/2iSrQa/Bp8DEC0vqmDYwUHcrt66c7u5
# DATA +cHqhx+SEhzgxSrN/fEmRXdAdAH6/R+hUI5dtzjPeRDnBtkEoE/I132BFH5iQaZJPWYoTLAmEsrzdZZAAVoA+PIOh31eC2MLjJnu
# DATA KQkqJWIsnWLAH2MXVt0GYmxQiEWCEFD5qeUA4NqLb7VQ5H/BScaeHQ+OKb6jU4Xo6+Ndzk0h/qCPt/4Mm3l/6xaOo59fWkMftWHQ
# DATA X0uKm2UATw+6h2NUuj+pNO9XXn/9IsDRm1Sa/eDh7XcnyWBenTaWSwuTehChNy7oa14xsnDab7WWWkvN3hGQngy+xUAA7d5gYbl3
# DATA bWHp6uBGf6+/t3+9Nxi8uXxteWmvd/XGYHFwDfaTt3Z7/Rs3bgze3F3a333rrb2lq0u713vXr+4uLaKpbNZ1W9SxYo0x35NNSYw/
# DATA sOzwL/7FkbRoWmEIL34Ke/kx2AdGT5qnFFHE7wawJM+cEQmDdLhe+DuqmvxDcTpxclgtdGAAFRG/wt0N/1oobFDxNPHQwk0IU6L8
# DATA xjPU5xQPmy83SwwCudkCIRV0abDF0aaoCyS7+dG/gcY9veZHnrv2PQtwxRCKxV9SjK1GsccvEuezzKcdFSnQMSp5jZDCN8BsCRqB
# DATA SSGis8qG9uLAxnF2fv2diE8O7y13baCHTr5jSLdA/nrOsmI1i/cLLo4G4Thx1t/J7wXpGKWzl6WWDsCi8rfbKsfQ3CsMG2jnYgYy
# DATA R2DJTm+/110fJcN95hAK3ufWXU7kSEYYpY/F7LLNCwgvdtCXr366zRByXTW/e1T3B2jEflWOf98erPu8hhSJHPBqvYUIc7VR5231
# DATA lQKLE6gdW8OP31log6G8tUc28Vo9SgGvivavYJe5Nm2XWVzKCBZLoWAhJwTuPbjEkTsq4tbVDcdskH63dsLdJHJIe8xOuKyPbBes
# DATA FX5bsCr4bXuptbjYekuOxkSKeB9itt+9/z427BjcSQ7Rro4wIQsoVcjMq97AAHSsLWwfbVYq6p/z5/3TMrEiLwUna+QWVpUZYgh3
# DATA j1wYqf7z7hWC8TWkR5rYqe15/K9/Jj6Z8/yvtUaYwpXI68JkRIxfUTYxC5gLkLzgQC3PelKxzGH6J441F4i8cfyXcWJGmhKGSNEh
# DATA zIw66+S3d4w7CNFzmFWcIQ0OEtGSnPlOZAOTOlU8tV5chhVZuhPI0U4T42/20sZGyeQA4UGnRTYSudqoJN/A5XUcfDQ8mB+fn+Lo
# DATA EJJ+rsrpzo32qHnsB5W+ctWQba/gayBIHDiKhtznOI5hqp28aEPKUBzD3DzaSZRdsfaUzgKG7THv6+ktSOftjoK7JC0jKL7iIYFI
# DATA G1yrRQe8ATMq2rnobRvAAADratFvXbn5OVcmdufAVstmGmMSsWe134cYVoD81frz4ndHiWhHKt/6XrDvLpvr9CVyyQwfPXqkGebw
# DATA FbCOO5mYiFjJmglEy86DzKwrhniNYcTcXmpzfNGNe/IyWLJ8XafzZCVEWem0zHCqowwZUWnhrzjrmCqLmI8yPFnciSLDCUJn2+4j
# DATA ccakTHEJLQ5PlnWErcvCfvL4CffF4ydpdZl/q11RY0kVUCMGfVNTcqfQwarPqAwUxwIrNd8fHY1TiqFSAPxLXQstaehFUPI6hR2L
# DATA y0P4htueCPdlizfIYAsBUu4jxC7Pw3P4s4X/WQYPySgiK0tmrouv9BZWz0gdQXstwG0ntGSwuUvBazus/Q4MYnVOssYGsShVYCab
# DATA YuBp55qLyT6AVBuSiKZA4AwXnp9sgC23xgSmWDWP1QuLD2F5sfycLSbH1WFJ5hyrh6U7QhSemo8Tkc9J3YK3mDECcdaYDhHX4n/5
# DATA 7lY3YLzAHxurt9f4L6J5sEQN+LfyL0CwRcWHcV+EZBiQ7vbaxuqtLf2VkFk0cmwU+NCz4sCvgMQm5GBS8BNUovW7GS0MOydd0pOM
# DATA KAt8QkMPmrhYOdcbcsTJVACEGdK9oAAttA0n6LJ6BEpdhOPt9edSNys2F3f8R+hm06+VASOTFK7Rx72jmIBAquuKVuM0dAkXRnuz
# DATA a00JKmdBH4hrHyoFuiBq4H26G/ElhSSIY+U7buf85dDWnd2bhG4w09GdqbPAxANIJUJevXbqwvsi/InGAfpSHIpq6r+El2zsK+fY
# DATA wzQQNgu4kQ2G3YM9jrgrCjjUlFo9xuYoJVWbmTsLEdkwxi+m+mlEBDsTt4gDgvZEyriwe8hkrhhVQOmysiH6h9N2WD4YlLTL9aDf
# DATA ErVdnJJLhXFzSZn7I4jps47eGoWd7pKeuOyVTqX0oC4UGxLiR3PYpRXEemRS1y8JU8BaZkcs7oMH/oZjEf4gsQi/J1fin2Qjnyn4
# DATA kNqOV5OKCzxU9+Jj4miwM253ACMP+21v/wzlSTBQDx+lTngKAJ3bQixM1vCoj9fQR9G05kLqgXKtRiU6j4ayEiy0LY/u4JHQACej
# DATA H+BV5zJLXCL+p3Mdhc4UFNoZurpdyRRuuZNwkkN/tOdmXjPJEpsyyWftswxzX24SIjTGkSAgvNJxnZxfg1+284KYWLrBkjM4kzrt
# DATA gXgOosGgX9uuHfNIo9MyhnPLz83h+WjPPrg9wGAL2s/N043vVoUWnCLbhKH2DhUHOyi5jOvE5Xv0mOZv19WI//AzWH6byYt9CbYQ
# DATA 5ECtAo56X3RdJJIAX4cMtNRn9c7dlVv3N7e6G/fu0R5ObgxOFwG19S4ypA7hzLFJVbISuqRNfSVe6saFiusjB51vmXgJ8VvCHtB2
# DATA WggAfabQ5PIBZ/9a5R7GtoHhAf5vNMBzQp1aALIUwNX7ohqQEo/Bk253gAiQgBxRWQXT7hNHlikZUkoKkO/tHh4RQomw5zEPFq93
# DATA UmzBmUH2Q9xtCdzrbCh72iGGJ80p4yi7B/EYfVlOYmWpl3yRU8a7YWlhtBjT/a6UqpziMqDpOBJ0afddn24ELqUZTc0AKR0pvgnn
# DATA nn96dcfGMs2+BfDXSzs6f+iOATeLrdUu31nubaytbs6Y35iWqfqBcdaLkWJsNADWOfDjQjGVkvsV0NJ3AG3KC0r51X0aktSTDyFa
# DATA cqZvQ+E+YKiTWuHYoo+pPiBCzTEd+kscQh4GXH/kTaVNUrjRgmhu95r7CEB9cXUJo6/D3BAAQfIKHi+S+JYfgW0dqJ10LNJVTL/c
# DATA vDWziDf6ZB/Ibe9o5EbsNAJhJ+N3IfRKaOG7y8v3jtg/8V7/LkxWGAsyKN7qna70+/LX7dGQEADWwbUPFH7oJrcTHKGRhOKlPfK6
# DATA T/OKFhPsM/agUXkbrFnEk9I7rYOWBuwgNPmw6zC+4/Ax5LwCSgEhHe+dUmnRFQgZJ5KNxnElw1kTApThIGBt+MCReuE//rChX+ao
# DATA yRALa4tVLpKMOi57YCm7MDamyew7gS2CurK4jOaly4D8uZlT+w5mqNnJixNm/ZNT+cRn0HbSMgrI+VXmcXALDAdtMi7gpV5sCNWM
# DATA 9QupSY2VLJswtXO18fg3vw2iLZy1TLNFm0uqQjBhPgpqM7NTrsTDu/eOSQ1nsckmzqcFIVQPMmyIGN8SsCFVZmFfg+goZqtkV2Py
# DATA rQnDEkS1UbukIqI+o84Bj0IsIQA0EthBvehTIVPbi3ggP4XZh5EWvzLRIOpNnYBRPteH2AOfw/3Pbq1OMo3abYVaQcnZO+qx4iCj
# DATA oSBLB3+ppiX7qbmq1PpetE5VXMSVblPQJoHANeYhThZQsB4w0yn/ZVWuJmlrxCA41Xm2r83TuM3mP8FV91mZEqR0yXDf1aJYwjE6
# DATA MVHVQNL4mJRMOpWAWzy4iyQgQ65f+eP6FO2TytV4TgOSA5/kofjoRjqMZhTJmsA7aVTogYDdUNmMnyD1CEHpnOQm5cvMl2tXcKe1
# DATA CQhEh1EZeFoJagp9187LhjW7tvxk1KXK6cLVK1jA8iqydzqStZDwnT8JnuktsoweuCi/zUxX1HJ98Ur0Id9kyQ+Re8AoLHJTPciT
# DATA ID3ECZavfaqWD8qAey8HDedBjguVTAURqr8VoS+zK7ndjE9TmUtzyRVH52i7ACY3max+nWSmbb0YL88oVzOrEWcmC86a105+jZf2
# DATA Gzp7gvvmLxgLiQipoFc4fuwzwmCPO4qPBNn26UgjciORpeH/uPuiqtU9jUOnYk3eQKSTvWVgHtao2QKibwm1gVlEKmR3bJCNXv7e
# DATA rq71ydOz1FJPzKz8HP+sk8X/lH0Bt8VDz2+tDSeW5zfYVLG8N0Q2Qrq8b2e2uZIDDyeT7sUdu8+Fg589fApSo+O5nkCB95DWcsq+
# DATA 7bY3wZ7DzjAtLTiQLVpocC6r5fmCt5V2RXVNuifzuMiOiH6bPIfa0mKzteNU2NaR2/EZu4x0/HweJutJgNqIeYFQCmt7jGi6YL3F
# DATA ebjVG62d7A/xhEPXuJb8NviKXbJTg+pSGWxraDAG/TPwecL918ItDkHBBN0IFSGmXEkBtet6MgvNpbv75Ix6bAGHDrNsYYxICFcu
# DATA DytvQ9DU0vKVK0s0L6gYeHS9ckWf57YAbKPouKQmnuQXbYOD/pjUY+Pe/qBCIVyWm4m/aBXWHOkxsSIe5xCJYJBz5HFhB1GD0v7U
# DATA hLHARl5+sDP4jF3KqNCDk3MI4z34agrWzIsKH4MGZDwoLFuI1ilRhdlQ4HRh+zTc30l5TDpOP1zHhwcjlcn4GkVePXtn5ibVlZLQ
# DATA p2/QO264pYCj06XhBNw1nSBX0aCBdCz8YhHi25Tg+NVXX30XO6bCxDesewUnSzA5HlGIhdx+K48Awhe3PHC8HtLEIcAGhJB4iJWG
# DATA agxakNlcIG3SxcsetbpI9miv7FQW5hyvqK7BIazyGv413P1hR5vHnoKjH1eppYewRjvxIiZoEOmWSH05UMLV5DXvcViXN4A7OERL
# DATA 7TH1M2sEKYsW3cFZ5xUrITiXt21H43JNv4Zbam8X7rGA7cdX1WoL4POQDbaXsF/6GXT/hBbqSbqqCUAUYZywYK5GNYtyLLU4HPMl
# DATA WQUT95hR2yquw+CRTO56Sa3cJD7JbTiYT1obyZ85mxkN3D5628xi0NjQnCmqgdnmkl3NLaQKBdaG1QhufXraIs8g9mftCitPc91o
# DATA L26R9jZ7USrdkgdjUEvhDgBTrZ+9jYVdJoOXNTWbLiyDR79/4oR4L6md9p4gaFq0E0ktM1BgthNCgvmFBURIQRl1LBgoGbr5qVo9
# DATA 3idgTZpGFQ1fi4v7MvXA4/bB+dnhETIefNw9H4MeS0cT4J4GOE3tDH2jcn256Pg16FSwOvaBVg25vpAa72PaZEHMOmbY62hB230/
# DATA e//UU1mOA1qvXKu0NfyNMAdcYkIqszl8eQzr34Ph6v9eq6w+3js6H1NiJKLGBQS654fY05X+OXur6Nofs1cVSqJ6gLBb1lyG3Bqr
# DATA 3AhGls6C6uPdKm3uDOjXLp2Mew9gAtRo/M2aIG+/P60sDBcXF9mUsjC8vpAhMmDDHYv2RVPPk3+71Pn1tnuEpLjGWgQOYEjF7T5r
# DATA VK5fu3b1egGXs+w3lEsxRXPhSD6CHgO0uRMcjX4BRzX3aAuHZlCjgvLpfLc0O2RkKkgr+e3D/HhQy7wet/bHT072apoOOvFkqKCf
# DATA DiQKTjDnCHL6JCf1GP2xTptg74W/2ZPcILeitcZ7jaHbCV5CZaHg9YkoX5vicZ7FSl+n+YiZo+kc8b479u3a+io9B+ir+LlIP6B9
# DATA R6wINEn30KxE8Oij2iKGdGryjw+PjkzylgNPdd6t/JxuhtLJhAcGSZyBMPBFTIDgS+TJEM68EehJjFvhKv2DSx9mGU5BwAKMypAq
# DATA ycscED011UyTCEqdiM/N6/5h7wBoG88O98YMTKqJoSheXIvXr95YBkb4AVGkV8/P9ps3MPIJqwJgX0LuW82WiJnEJbqQA033qAdh
# DATA iQqBv2T2D9krMV7r1vD8iCWrfbj4sqiMmwXJeLYNXt8YvQlYhqgbE78ilNu4yBnh7sA2dkKXDjh0jp7QwjJnz03n7GCWCGzqFOXe
# DATA V5A6qkt6W3ITHbVORwPYbdb5gawU9XrGsAHTStG9YaFHdrLS5N5DXZudGwbdH4xT8CZ/thXMLPsqGUPxPz4B++CDoV0UpCWF+p+f
# DATA dELCBObT4ESdgj3KAq+dRaqM2DghHiYrFcFv0WlxDFyyYzkwETiGOOBZdAOlSg+jW2k6/OgcxCXIa28ArlXwSPLbGz4YkLJQ29aq
# DATA bEDfEejTx4DCx6JyZuSPek/gv7AND8+JSoVbwoC5pGBG0gi7uXowXW2o6u52QFnHccYshM3KL6GLy1cqwPZ1lZHNwqH3il+RUb+t
# DATA 9QWONq5ZxboRi64cu9qa5DbOT05IBkqMZ//oIM0duvlnqEotVD9/HtgJBUvJqGOJLkZ0rz8rQijiRljP8cgoKjpYk5iUoTvOVog/
# DATA 8d4iFM184aOHIkZ7t65XrC5XtPcv5kSC2Ue2b4Mp+DvCGFCQrayVNerjp2UK/qrvicydwN0CjDOapUwrWqmhnAFdjB9sqy4SZjl1
# DATA OT8M1eKhSF7qreQVv9j5opAtcKvh/Hay3gSFvfoH4nf45Qzd5/U4SSca53Dspr6wzZpNM1hniYwWKqkxh0LGltcEyb069lfmk/4p
# DATA XNPpRoUXivPD8QPaByugVsHdDpxxekTZjEE2YWZ+OtOBxqLVPMKn4GEKf9ItTUSWcatyd4C83ONH5MtDuyVc9tHFI75vlZz6zi5P
# DATA DWVJwxjVcq8LvVj/IeWsCYzyz7ODa2w6N9kZCgE7PyN7mcDVEukuQUr/ZArSfV6Dp6uIlFHoS6X6yCsyh0YHR8PdWvUK2Cgip0FQ
# DATA 3aGEhTwARzhmteQyq7QCwZaF/VbTN87tI2QgqJd1ZClfCKFp/6ECML7oHfGv6Azxadqvz3OLpkSl6LQa2GgYa+b9Ni0UFRzfUIs0
# DATA jKS+taYAo+gtbPA/lZj5eEaAoQ/QgsVMmHN8oTlGk4KcpcMNOeoAalB0F08GS3uh9HaOnkXOpyC3x5bs3mS6DbZpMvhP82cCqxSF
# DATA CniBYjRQANfRwEECCBlXi06UwD6oUccoq2S/CdYMy3R4l8KFI+jpJngNlSuHw/Mx1ss8hp0M1SpPkhVFoiFKDDWfs/VJ4Pd5HTG/
# DATA m9H1jhN3hcGKf0mV4REbJkOl3eEBqGqitAzylUldwBOkosX15QldKDDL8oUenYQEp6/7HsFiMgAmE+/C9vp79hpFy/evZGN1WLl/
# DATA g/CXyXRHJ0HTGRRISfH2hIw3D+/mHwNYK/nRp4+bShQ14Tuhjhr3DzMU08TdBUPNEeIxzuwaaWv1yvSpP48qEe7Swh7926hbnmmn
# DATA fM68IyzOPlem6U+ZaM2cUujCQb4E2KGhnPfHp0RBgNn8nJ7pMBj8UQT8pIw+Rac0TyYvtAefhsQnQQXzE0xXqEwlsw/DqsG/ujxF
# DATA o3QsHpd21T/MRDEX9M3/cGwt0Giib4AXsv/KYWQnoWNgA9WaCyU7sVyfeK0kfRzIaSSRHCKxrVFMo6syRDI8wnvfEDRecPVG0WoP
# DATA 4DrJLAF+tCYzviQYp8vK+vkuhAU8IJHn0QPA2nLXTTUdgutLRXQvGHXQMhodzuWQIZcN4juKvkikQBPXChYk1XthIjlXjAuE/Uyi
# DATA dEyBxMPXEfdqiuprk2aT/hTfedRdIM3TgE0G7dgCQaFMpOWC7ifdIJbXwF/3uhu379398Pvg1Uy/VHJ3D+7ee+/ehx/e+244Jc9y
# DATA m69Tm/oiI+biWIlivmSdlv2S9R2k8+3CTR9uzzU5dASRv53cJL9UeJAYzE+Phk+OOZK0KAo6+ua4N/qYLv7VDc248v/95O9IEFFi
# DATA e+/Tj2tNxTVYYB+dCKiSwB5pSLK/8Rna0WKnWUc/GpqUHcG2ZTfVotgRJhwNjQcnwm5/RsbEDvhanctIEsIH8abFszX1v+NzmDqX
# DATA Y8ML0e3GLYh0IjwgXiB+ERnTNNNN+3Gbp0SeuaQWvBMQqRz9V1pq7ktBTUbCJ/KrosGHmfXHvyfXMxxtppr4hF3Q0hBiTPz/wAxA
# DATA 3Oif6+3GnC76nS0/Zn8jbBNhDxMvujZyL2xXK/R1siHZaij2y85OLlc4DkJ6cjitPif/vJ+ZgMPywngbcx1a3wnoHt1zEwZP/fkG
# DATA 2kIqNvQL7zMkubM66jNSW0mDm24dAaVmiM9PBxGOl94SdR0SLTKRkeGx3xIriikde4A+pBUsfokIcm9ONkAbF1IAOiUh1e+JlfIn
# DATA rPBR9MqnabmIcvkMNnCI8DjqJSBJ4uoOyg+YGyAlQOHyCbWlUfH+kkRxgpUjohMMDiWoSwkh+pSmE/bCs4qyyf3xeSstsMpz0eOv
# DATA u2/wTvVcMmVOuqd+RrO/Iq4JxROsp235v4lW5jMCbv9FFH9AXrCQZZohA6mluWEln/G0jGMZYHKm+YwGB3DdwftDvtG8WjEL8rXd
# DATA 62cXHTyssPpYkQoqpxRjRbZG2etxaZ3DiDY9KFB+4e9kYrk8EmEjA93pEBshwH48hqCvfuvsMQE5GuiwhqJ8NRiYqyG92JDLHP6B
# DATA +Fph3Fe4ubHPT3pFdKvDwWQFwfDJJkn5mKAHFrpE3hCjfT0M4cYdXQvm62uhIiViYRygJg5Uax0xodUDN1TamGPdClMJkZ4BbgeW
# DATA BR0X+HtrH4IfLfRwIuz65prDJWMdIaM7manDJrOxVnojPFZcoThOIA6Qd0+NOp38ZT/Sizgo7AaPp5w5X/yigbvOX1a8S7rbtoh4
# DATA I7eRV6s7lsBU5jBNT0a6ULDVwCIE14y+d8f1Cw7dqX0uSNcUKRMoGhS/NlcYtRb6F27wI8shFTPgOBxSXPAn0ZWJugo39KAmPIo+
# DATA i0CsK0K9grUO/fyU4IWfBrKbnxQkzBTkWw8HuZDHlY5TPcspZxbGAlYXX4aBFtLznAPwd2I5bHrtimWitEOxO/5XOIvwSJu5JwTE
# DATA M1LDHZBnd9Q4ux3eKfA6oh3kYDCtxv/ExzPN+f+WAZpuiyBzMJhpTpTPC4NoHXVMUsCskyOeIEkRmbnChUUSn1/psoK9uJacnfMJ
# DATA xAsczS251Mqqrm+3ry6FJ8vUNZzGZPH4Z5ezDDDPCMCSF4CEfnVapmYCJO24xHDPMt/zw8ozPZfnTEvdt7pwkZsmGnDneZJdrQz3
# DATA B9ZgxWfFz4So6SeknaKmVeijZ8oHCBw0ifikpXwzzfHteTZqCaZx88q8iNE4TynAJ5QtsxyEf3zeQG2U093xV2DnYc0+35qeZbVy
# DATA aWVREJL++JcZ5FHG45bZr5f4MsGTybYJ0cN1+1MuBLvyV5LyX10casDvk4q5/2QuHM/kBgNWeDK8Q6V/LtaM38gVgm4ivpfkQqg2
# DATA fBD7VbuZ1d6BmKDgA1/8pd6FxPZOakMnpxheTpFhdK/ISy80Mb30wqocwkeTVUsO2yNyFj2gv1sro4NzLGqd3jhNEKzYThcwePa6
# DATA 3br5Eq/o4MLCn9SAoWgw0jAjCJpGvUhH8FkRo5FkYVQWDoUMA/zKTsZI6EwQoSjjNEXcpm/s3wwgCr8okEDJ1UG9SH+iy0hTAtab
# DATA FpqMwdcJ2Ar/PmD4dd7cqkQzNH7Q5KUkLO2H+0/Mg2DLQpjQ5KGQPyTPpfJctfPTA2X3RUTiw7OmoYZHYibUqptHCh7fNBTUaKwy
# DATA XhNUoKhOo8fqimV9LEbiyuNy4u7GgppSAdtZBa+l8vmX2g5+G3TGGSKUurH0oDh+3JVdmVWM6gyRnWVAoSJBqjeLEmhAZWECdUEq
# DATA LcbfGe10jmTx4jIMjGRZKQ7fr7iyx4S/WvieB774vUwsZgcrrQuSX4xLchqJgxMGQYK3XgeV6qVtg5lWVjEOT/WjUZjSrOlmEK1d
# DATA kN6vG7GWdapTakqzED5rEv4KfNgjqxqQsOKk7jITd2mRBEM9/PJ5IKBs85hRZfy0KyJe3TFNHEcsiFNLEeYflwGyPBQPAn0nWLzJ
# DATA p0Q7O2Oxipb7oj2Eh0lTAX9fIBPes8PJUdjquKHE91a+PWUOjRmnYfApr/vZahnK1kmVFxembkJ0vPr5ppTIVVIKCV2Ty5HfTh+p
# DATA S/U0UmoVv0XTmr94is++pKV/MPXYo73gr5aTSDxgKB81Be4X9JEBj/VRzQ5vJOKxN59pkLLYx+ghYh1i1B7R09cj5ZT5zJnTYvRy
# DATA KmoNq4yY0esrd1c/7K6tf+d6F4CJvntv49sK2RQHXufI5gUZRTZHjx2TrZbxLKlHHOBEGF4ZIL3cOBCl+RYFir1PVd9N/mAGw9U2
# DATA h+HhyWSv2vFn6D2mSOP5QTTipB9EdNPuOjDwcS0ezPIsRehoh/2g5s44r0YlGfMZamyEnnY6tZIcYy6QPNxNXLV4vI1Rrbd7RMo6
# DATA RJaYDROMkMc8/BVsBStACBhghQUGTeVRpKsxI4HY16ce+ozc8WP4dbdcsMu4vp4ZWuqfZUQK0AWCSjhce9+KLD0Jc0D2EQyMSCCx
# DATA dWWt7DOamyA0zNab6GqR45accTcIBzHoO1mTT2BGUAyIpOLVdTKslk9OewPy3csPuvhywJEZLY+ZUZpffE251GQXOI8iIDCREwEp
# DATA RnpLHtRls42qOGPXmiTqh4oVKG9m7uplzpRMeMglN43SS5xRBEgyG1OiycJmX2YQw1urodcdQ2FnXXnRlSN5nDsE012Tfsgn/nSc
# DATA TiLmc9LhdtuFPOC5XqvP0qiclsDM0UI8+9Im+nl4uYMnUgbYtYIvuvIiOJFLBrWoj8srEesfrHWJJeqgGpfZBzKKgniPUR+UogVs
# DATA twQWuwhXRLKbbebREynO+dYKTiPrzxuR3crvM/4zH/0TfipTMSWg9BWhe3U9s4HJDbibm0AWSzvYMhL3+bKmNSrTWhA5BLNTNCAb
# DATA nJ8FODrkgdT2xle8hrIzbjvwe6SXeZmSI+T85lqy+1JMiOHzK5pmZQqrgF+DUs00g2ZasqXFyeqdbbrGV45py7RQvZauW65AAKNO
# DATA SU01aDAaZglKvabY9xHLcEpHhbpUMxb0vMvPL7WlONVxu2z2aKraNGnBUHllt1ElxcDJPaWtib62vIaSuiupy2qa7iH0Q76cUi2v
# DATA X4+lsAYyhRAukybJTc3L9qAQSsZ1dsc1/dTDWmd+QqlVujdkb8mZ2/vNPNMVXoCg4Tfzjngo+ztroinWYmvvzHZZLjwWnZWjdIrw
# DATA yoVktbKV6eReJmvjHwwzn/YtKqKmzJdUcdWObxnOtpQSqOWLDKpYv0wF1LIyYx2UhftlV2PqWAVlTR0yt3nOoDOYWjQJ/Vhkscs1
# DATA x4M6ch0nrxgutdI6CHOfH4NpApvwX42feGQC+LvF3mQneH+oLRguiS7tr2BWNDD3HDZQT/J0fGshOuk8E2GWuDqY8J5ZQJoxLPt3
# DATA 5NJJROZp1J6rSEscIehHDXjnhX8qmGzuM19VDpINMYZumvcuGO7atYwiUrlN8Wct3QFCZj23++bo7LwdwXMGTLuR+Y8c7V0nKkCf
# DATA A42i5eYzyYLn9UQPNI3XD669xPlD6R4NdtEOXjuNTw7ozsBB0x4eRZOe7cvpeakHDb2vzSRAOMZReziWbthMj2m6IEhYtKmlR2ju
# DATA hS2GThdHNtBgyFlX6MnQvsvMnew8sw8tYWMjQ5NYPF/SgZ8+aV7CWR5msYrgeOsYNs5coVOymUFeufli0oL6OJjoiDJypE7I+aF5
# DATA CtITApjn75UZ0soygwglQuq9WSn4LK4BfVfK4sR85aX34OmWjhzkXY7lDgrLEdoV83B1pM15jK0pw0Nf2mtiQlyWiNwzC+OqOnf2
# DATA 5ybxE03hgC6rcGL2Ab8oF+1ALs5/oFjZT9Cl+Xk5g0pCB+DO02k3+2o7mdBCeZY7bPMnSe6DLB26foUbV5sYm2peWkpT8QbvKJ67
# DATA 6Hdfs6/qOQtHu3J4CmOD1rPW4am7BTqNKG44ENNlMUeKOolwjBMa0cQspFnvFMCUC1EpEjalLE1FAWSxMA675EO2Dj1ErRQHlZVh
# DATA 0HMOJvisWPVB/lqXsNlGRMxqO25HCtIqm9jb5oSepEMmXi/Fu5bsQJJuJblxmkym3x7n5qDcLk2lbpea3+3iJO12pQOCqE/25rMc
# DATA rimcF6KuERpXu0xI1zX+vwDX4TmIyRQ5VeAaOjWOiIqDnQll+w6K/wxVYsDSCHps8wm4qxyvPgaMrcWgETXPP9uofHvwRP5CkgH5
# DATA 0zHVEs7Tf9m8d/c2AbnFnLWvVdZIlUmkbYcnAEbZVxxNYmIbA+s44bZQ+0F19kOGreJITgrqBjyBChbQ+oq7D9xI/9HHe3/xSwZ9
# DATA EhAeF3bWCHGgfsHx8mZf5gi0kK7wi18gXuGlRuNP/kP9DxYXWEW7BHvcOn3ylZSBSCvXl5fpX/hf/O/C9atX3d/0fHFxYXH5TyoL
# DATA X0cHnGNQFhT/J/9n/g/AxnH9wKbIThgaLk7h2cr2yLrpQwSiBaDmAaho+4pKsNhaar211Jqb23qAcR82IRH+AqABHA8EUSpBhQQs
# DATA fXiAJDcPBkenFLv4gJjBAfwW3g7PDx7MUSJ3n65s3VpvMjL3PmDlnguQDOIq+DqicQGfPgBZEmo3wGgk9DcA4L0tRPDDY6oPJ+ku
# DATA nqCI3ngydE4ke/ZsIBjwx4O9c0aTQTRGFEEZGXcO0dmnnUTJtlHdmtYe8CgIKl39mjaaIKZz74fjf4P1/+b1a4vx+l9auPqf6//r
# DATA +F/1fDwQubp6E5g9QDY7q1xUgI9xfNy7dXRIWhz+VZlQEBwt61r1W6f0cH6P0oB/onz7w0dnNhlKIaCHYktc3ZWweeveOtHt3SNq
# DATA V0IH//NBbZup8sa0ctrKMRHHEIzbCCQKMqkE8ijDXhJHJe/HbYlvKE6AEj5ks4M13Ae0Z1r6owFAmMPpCNEkj+pCDCh4rfCk8qd/
# DATA iv+0hDcxwNewBVGkVBVSe3UnfgYXTOiglTP69ARFqR//uBK8eJuotW+jpA5uY/H3YMw7hbhn2FcPELACMuE+1Sc//nEgis/0zRuV
# DATA RW2VJBXBcBxGO7aZlSmolOSEIiM40uHXlc7b2azodx16GvgNe4jIUnE9DrfDh4d4Banx7GoQvZGSA+sYoHL7lfkfbAOAFcBY7Vzc
# DATA mDTd38uT5rL7cRVe3Hirt7sTPNG/F5cmr8+3gIblrIalYP8jB5DpOOTeGe4rNfErrBlGMqAqJubH2nffrFxdqiMmNcwMHDcBDF47
# DATA ofu6nlN8wMB3fVg0hz3kKbypCK0wb3gulc8km159kPEyha6eFe42cE443MIVB5A3EOt0/+TwR+dw3QNgITgHgfuUehWW80QKn5+v
# DATA bAC8MJRN1JuAZIQHdpOuYorj2FCXKiyO5ugT5f5DNhNszhDxbwHrZ7gn5yjEah0ePABaWjdsrsIwzV5x60uf1nWEqfPjrhQlVoX2
# DATA EvBI6p2Az+RNNeqTNOBYxAKQDo7v4KYybRXgK9MS7vgehAEt6ELC58fuw72obWrIcxPHrFHRVdv2ixb/A9qURzWMNFtcAHjBq9ev
# DATA wX9vXF+mcw49omlpAJ1Wq9XiBSRBnsHYbKEIBeSrFfAug+bwtQxu/tBy0LODLguZsRG58xzEJhgHwqp3CJ8AV0wiheY2ZErvHs4e
# DATA CBBQoE9CMw8GGWWwQ5qnZ0+UgP5wJGJQbkD175k2D9OPPBIFva+6Cp67F9jnkwaNxIX0num8ySQYZtms4UhqocRZu5AhgzNvhMPW
# DATA po0XcbKOMNB1ZX3NaAUPezCYd9A6tw9q+BFtoDwV+itEIIao80TbvkiD6T6E6hTs8O9ULhAltYe2kTbSCgwmFZhQkDApST9OC5rU
# DATA K5OGcYPGTQhAloAp+QAguc4eHENLPthE/yOaQyWb7HtDoPyhbSm73SLMNNA2Y/fbnTd5qAsKWMEOj8c3LWA+VIufIu40jAL7uPgs
# DATA fFEXrvq4HKQBO9AAWAp7CFoIWc1fARS2/uH+PuNxk7WGcJdhy/kYZrzfVpE+DMBsaS3qFG5VIN53ElhIpW4wdfkvcsTgsxznAr6Q
# DATA I0De077ZseeAOQFpfb3MU8kUGqwXv/+Xrhy79evOj3m1bWvcirH9Egg+dUf+lhzOJh93RvvcJulKnHK+02zlCpD42GLzAHH89c9h
# DATA aGCTVgB50BA+ZMb0DvJNaP9wv3DuCN4J6wbEkItwUmZ6csiSJZqKzpGwpMYy7zstzuo7rBl9p8Xi7jutMegy4V7XqiJmeuWdd5CC
# DATA 7u1O5U1c46nlpg947cg6jvOx5mRjQnsDQ8s8qdy5ieN5Fazlo+Yp4Ka3uDbrB/XaRdZsAY04YbjLTZqYbddPcBC2bq9srby7srna
# DATA vb/xIbCA9R63K0uNKflsMYT8HaAAOIQlubjQXUDg70OAzoxeXeVXSX4T3JXG4Dl83OOWQ+m1omqB/8cAsakhvroHU4oBNuhbGFro
# DATA 3ipFdu/hnhaWhDsoUtLBbAdpIAN8Q0Xb+0xNxtpOVd1jQhjBWAK5LQ5qIPAc4jZz+Ocs6KCIhKIIb28V265quiDqNXlWthHbfvJO
# DATA K2B427y1sba+tXbvbnfr3rdX73bv31+7HSZfWV8Xx5ZGQtFRkt3G6n2oMmXqFaAtlChqLHHBOoq4RVhXz28lmN58Sl2qC5CWGeyu
# DATA rQF3ZREIN/ig/BqdThDkE3xOHCrKzw0OEhnUfkfc4h5nJMFMyWuN/8cf/45scnm00BjhqkVxd9p3oMm5RR4ilUU4lkxLBTlS2iob
# DATA 8evkcEnLqca3HV7heLQPmRTvwk+BRm42NPSePLk59zXof7p+9b9UVXC5/mfx2vXlWP97denN/9T/fF3633WSo/zYq1c48RKhmhXW
# DATA Ld0oEvVJcMsC9xO46aF6VKxAuFNeX9ZfqAjSv4fjOWIOQN83UMiq2Qh9STQJcB2pMQk0r+5vRyCjT0BPdIr3O84QnH8gPw571VzR
# DATA IQgP6zmXNUexCOwHuyCS9zd56LMGd78/Cxytos/633ff/fDerW/XPR8nos72mYyzj1gQQsLGjJzG7sj4/YRRi+j9/D6i9jIYlZio
# DATA tdld29xYfb9mEeADSHjlvUVCpxzDkTcmgqLi7ndWPly7LacK4qaEmGgRNDJD4WlBKBYLBcPFAnUVHOADeFqrT7IY9QtvvlmfViNf
# DATA k+4dPK3eXe2ub6x9Bxg8AiIFOpqkQz2B1bWYwMo5mM4FgQ888vTfgD+NnsgUySYOiImMywC9JVcFGooj90E6EFMGQRlYeLq2Enda
# DATA qbROY/a6Yshnvfs775jC6vqUWmMOKxV2EGmB/sZGLC0s36DQ7Y8+IjIumxaDaMEjobZXR33YVXwkP0FKX1x6k6NH7Vf1WbqDo7tJ
# DATA mqLU4hli/boowFMqgjcCiitPHSO0MxnLKwYUoxtljAdouZOkN2sXV66Ic4I6XFEEUOpvNUlWrs9O+voFyJPyvQU7z8qH2ld3V76z
# DATA svbhyrvBMtYAdw6atqXe5TebgzNU4Ixt+XejqPg4N0crQduDhQ91xWHT8ZlsEbUq2ApJIb87OuwTlAP4VIOvbT3gjKAyWCEa1xae
# DATA stM2kp3gqkba9rintX45zqXq9krzz3rNP0cOBP9nt9Xcgf0LJuqkyoq9S3W6IA8UdL6fnhBcDA6b7XniCXCIpQ4iVqYoOVnpD+sK
# DATA 5zpDBgjl/fV7G+TGziAczn/dehaZ8t2fyLlD9bDrmAOkCS9A6qivKC84TyELPVX91qDLEN606OZmxxsyI1gpgidw2wwmxalAfQDP
# DATA 8Lfq5vS3Isvqb1BnMI8W/tgf9Q5I+HCJ4ch1pRKiOpdGL/Hwh71h4UW2nLBhr3S0LS4SX2ZbWd4fbG2tb0rOG6v/130As79dDU4d
# DATA p7Md+Wnd0Kxhp1/fuPfuKm5jIGax3kIJx+EysQLqX1Ch8Z0UlIDvwoUathmCEoyvf99d+c5qF3RcfNLA9YICBrKpXE8IfO13Eb7W
# DATA zWBWTEkttqvfa8Lt5RGQHgz6+Be5eVVhPbUW4P8tVm/mUwLTIezWOxXXq3hbirSWONVJQMPyuO29XRpRuqGv4N+3GOruCNEGGo4n
# DATA dMwaVISs4Asafdei/2K6G6hVhRu5qoZEtUbK9fHA6df2B7hxTOkjgRuH7VMaiuQH4qhfpasvTErURQMXN1eDf7AWjgxbWnBr+LHa
# DATA k2T+cIxUbw8rwHoFVLuikNdZQIia85OPAaFmB1/gNszVrnFz6C1ZZDT73WH/CXQmfv5Gh16LKevm4X4Nn769fIX4kPA/9Yug025m
# DATA 6qUZQ80mXJfWKRLYvnuOCtsWyuc1eg6X4YnrZnIn65AXGbOkS3J4C/oD/mBcb50NWa9F0hwIc7672LcTFIOiqaXfYKqrDsmyTJY6
# DATA TtRyQxqldi/MZ9muN02cc2s2zAJeTJRJonKxB84yI518NB+x7ZO5Gk3uWr3ztpvMauzu8LDRzg7KwcN5NobPO2M4aCRggKT++lRd
# DATA N7EFopquZxrgsIJuarFiAE9LLTKVm28h+3FnZQTcOxBiRP8KIsW4/o4a1uXflvwL30LlXwk/wnzqueraIuEzTAfa1ndYIz5zjeer
# DATA b1Co7uD+xtotDU3RzES7DhsOqOWcygrGJdZXGV0S+zAaeB+Hbf8UoSyddgpTfcauikxW8Gt+mtVM0eEAPoy/ZnhM5OdhVjDWhfkC
# DATA CMXf4gUT+Vik+4Iui9VWncWbuMuQ/xJdGSDBLnBlcFyMvwfIBUYOHdhXOBS/oQ5WIhIV36DSS4aUYW8Y9KjssFxfeX+1u3YH/5vK
# DATA U3S11qt/a2uAF3tgaLqtgUY1BplBsmLl1aQZQU1u8hV8Hyyqg1HAr6EhfPyqLtAAqhLDqENfYRHMWAVK9AfVzHnQseIT60gz5y+l
# DATA CtSoOZG9JiMR0JC9iOCe0OOQLSyTefFdhK//sZQtfxrRnxNK3p5JNke9RZPL8+HuEMTaYI/oxDHisyk0BORGffKw7mbmNma5o8CT
# DATA mBz/S6JShBOUeNoztAk4Lp6QGGFaAhcaGNhRzTXE31bqs1VeuA4AHPKY/z2F2wdddQYC82rhGLkWxTEpRX1Az2FAaYJVfSfIksv2
# DATA hfqSO1dx61RuOJo33Z+x83jRksVZv3Lr1urmZvc9WLEo3jJHKN3TedtBPaFHLiKmnqLNR0qELWuDz1r4HvZjUEUiaBbe6LVPWPsI
# DATA 4esPeiP2/qgwXRHsQE8MBzPufsZRnQnb8AYx55la85BiwoAYBlKJMzwI37nFDzoB37JqZt1DAmrwZE6ZhzAvXynccoh1blzTuDmu
# DATA hsXypm+l3Qxjpvgn2YyGYNEZFeYT8q/JXR4UeviRp3iyHdPCnJAbQy/5rzhSX+2rAJSFaiEAiQxhc1GloYLOuJhM9AThBrUjEt3t
# DATA IBwNLwygidGtOBfGJrypmUg2IAi6wsM3yVyWTdd5dEObMUO2XFTJYQqqrhO6im2H3/gPGECTadOQOeOPyvjeCM9sreV9lwkMpy9B
# DATA OC9VD3EHQ9zv3928v47qAXfXTDVByNplweIcEGIjQEGkSLqcsqfhYeH1Uzst0oAqpubCo4GlZ24panVIU6jLn8CT/QGO+MKBlgcr
# DATA ZPVM7lAyJerLbQzz0pL9YcXPgwq80on2nxm7+9a9u+9BSORWpptt71Ik2wWcbWeo6DiCucKc7Vx8W78x/Q5kyT3cvRCWJJ0ZhLlf
# DATA VfLLkC3b9INmIl0QtkxfpvWclAWqmYqhA20Nc6aLHnw7rm1f8WViJ9fryWp2TaBwMEkdOIwQ5BHvDzsB5x5t+DV601AfQIkMbM+F
# DATA u5ebnEyfJjPT7C0wFkinSvaq1u71ZbEc0HfbVY50QGK9yKLAbBLsfUhKM/mA94SdAlmR64RlNvQDWts7SXbC3/u1+f9L1OdLDwMq
# DATA t/8uLS2/uRzZf5eW/9P//2uz/26CKgLu3idoLMTgFPa0CT2PQa8IgBG4hnqW44hd8DwRA8lXJPARs9TjM2PdlSfCkavG2P29k7Mj
# DATA /YGwmvCF/nTRwC/VhowX/hexFn979fuooExj3+dWNjfX3r97Z/XuFkU+kCCCREWj6g9q77TZ3WO78tHZzhv1d5LP6cWVTuvK61Xc
# DATA x1p30KIHjnWAIHybliMfNf7UcRQV0C+8IZ4ATBU6I8mOVWjrk8PXXsN5axQrH38NJr5ri0vsVylOWUgY/dH4o4++8c5rHz1eWGh+
# DATA 9Hhx/6PHb+7vVGULS6x4tupVbmhXVOtyPEZmBNmjjT2Cn6TGCBMXXaiUn9GWIOA5bC4giJcKoLVnzROXbyB+yS10mbRYD1WrHvZP
# DATA QJGn5wlYsZA4WEzTwe08CIiXP2uYXRAV7CeHwSPC+ZEe27PWHlUCOCeoLLT6XiNrLjg8aodR++AR/gsN6zOvHbpEIkclcXP7v8jg
# DATA F/HSoYoaPN4iZnJYMQuP1Rv2jR/jX7Buqgj9BVADcpUYuRoYR8wkd0JvSUvYFrsflCR/ktXv+uJE39Tfmam8F5j1wi6rtqrtdnNx
# DATA R6cxUw1qR5Llima/vtNxOVJXFRyW5QUellZVL1f4m6+AnrUuaP+8NBzMntDYVvcvmjtvwKP5+Fn9Cnc7EgpevqUiwNEsYaOIcbhR
# DATA l5pTDhoJ5DZLwEuF290sQ7Ard0uPO4MbAT6Zpc5wO1p5D6/sWx9UM8vvZbgByRpF+J27w7P3EP8nWqroXSM90c45sAbgNdSWr9S/
# DATA qHZ5ByOwEEFgC/1j3p4g5BiOxmJKqe1TXd53aGkpezGbbXyJ+xMsJrHPkGkCROvU7WLD5PWwmS82t2Q8MT9YDN+KJCJcHEeoP2TP
# DATA lHA5qK9KywU848b6cXWKt9p3N3RSgj/wyta0GdvQO0fR/Oq9UTC/Mm5phZPNTaUvN4qJGptkSYyhAYhvLrMhz7Bt3dXvQXPN77vv
# DATA JirRd/FbUHCv3YuWaEH97q+Dr/dq9937m98PNJ36yZPDwVFf9j0ZbTu26pVEUB3okjSu0WQsdUxyU5OxXDwFHzEyMaA+60qIasAn
# DATA KmAnLO72u/e2undW7oKOQzd1py8soZ+327V7nu7Z/lWwcfsSgjR5CMPLzBiUv4i9Pgd/yqNBiFImTQicNme3R6tgwowFI0iljsXK
# DATA Nzu0ddDLOv5avF4knkR5iYCOh3dGcOEDmhyVFsFR6YZzVAo9r6jYXIGmMGlvUdXlNVX+xgvOF9bBg5bWD6syT7ZZEEhfGLGA4B8n
# DATA cx5ukPKaOPUOV5E5QqmyVvylbdNmz2niQ8CJIyUbiwOYNAuVDoXEpGItKRB7lQPeKe/DW/furN/bjNS2mZ0lvd2JHpcjZ1Q9X8+q
# DATA +y5ZvBeHcDi3sbNQX0fHWNhF/iX/notNCW5yZhlLspYXahFN8dhmSScOp8sZFCPCVbHxdnVOBuwl+oJtpds7uaICr1nJJ4sNFpe0
# DATA 7X6E+WKnMAoIud9Jmnxemflco2+3GYB+J1L30jtVd9M1gp6kVh4eUy1iR1eEPggEIUqLktDVpRfbD1QA8oCgsntKZ8osUksh1IFu
# DATA +7zYnFqDVi6ERIeAY7GwTLsm9T/ppr2ShgIjybhLnjORUrceHGCSSXEpCi0nCbfhPodeJXJL7MButliHMMXA+Vyx47bbePlDT8VX
# DATA Id2r1VfNPPrR+ZBEA064YBmL+vqYGlKjlA0VWVm7fnjkPsX0INC2XRXEVRqjFRdEvVK12wq++2aFrpU1ykmvkfjDUthXX6vWZ95Y
# DATA wsuh7Tmu5mIbyt3JKCw0GSqjqFPhHCRd2muqfKKIRnrXWaxT55u+tk5aMq2UhKY2bRp6TxeqgZ+OvGbSo2snHN90jqohtCFzuNAk
# DATA 4ailvT+relQlKzitH19YlK05KF2OMp9fi+2RCTJ0+YbNd0qQx6xTfc4AW7KfG7+S0DSbwyhF7SspoLHMPMao9gOn2YYvdrynkiWH
# DATA Cs53/SpWos5d8liXqaiFsTaR9BoiOQM9OeoDRcfdElaQ+lx+XgjpeTA9TGmcnYIjOO4RVTAi4sRuFXW1xDsXlUnTo8VZ8H6gO6rC
# DATA OPK+sFs9PhyPyd8nWEwXVWosiHDSaLiocOgiPJKaPRg81gKUPpfTQ8i5rkNvd5CwFcb06FAIgCBp4U1I7hp0cfK3BX9HTS/NwV2l
# DATA YHVLWIG7knn+HUY261xio7D7JzciXfumA7mEROdihTnKxJirwTArD+mapENATlKMVLuhYzDJaVv42+009Q5mxxXa9uO4M7vE+MHK
# DATA 3fdXcxu7X1FaONeZ2eGiZ+nsC8RdUBcgrlzfy/8vvJ2WbaURpaWIs3NFjjElm+MLSrUWEVq+zk6kqZLupTbpWBQu24tz+7HeHQtE
# DATA 6uKqF5+UxW0Bq81pDYqPQ4USqTnr7ZfmRweFyiGF6R0jYuyAxJkk34lPAV0Y++fHQL2pHkIAzYHORL3x3uEhK74xSg9BSjpLykk/
# DATA g9uiFECbOfb/brWaOCjkDlJaA6+ENwmWXpygZ0Rlsf9hYQXDWDj7pII2s/NdCsqh3JKx51UfJcdpBl3ScYY/+XqubCa5feSFGiT1
# DATA xn9cGA665MrQwD9JpXKjhm5cmIU7kV/hG3NaqO5t7u4cfBff+DX1LAeLY5JThSI/GM+LfhDukDlqmSY2DM3k5By/DPZJOM2DinA+
# DATA oeaOn305la7kyywgqCLuANUHwo4w88mYNUIFjjWezw006of7KIUI05v3MNwOqpclb1NiLnqIC/MxDb1QwxGVqNWDZM+tyI/XE8JF
# DATA kpjJqG5FppkKmSQCO9W24Y65wQlAuiHYaU0nje+6nYiJ7oxcoI3iI9Wu+wJq/tCt5wvKiKxm+uRMgDSyOI9Mu/ML9DKyiCm0oD8L
# DATA ysjPrFp+Tgigt+SeaBTmynP3nTn9SxkqZR8M9ZZqxAA/tlX6E+MAkzHU2TFCN3RA8q1JnpcdKkZlMjtXu0hWiHq+/KAnW+75Cav6
# DATA 5y5/sOf6dubB8cZVs6m6a8CV4L7wHwMJPPD/Oz48EHy/l+oCWO7/d3Xx6pvXYvyXxaVr/+n/93X877VX5s/Ho/ndw5N5DJo4fQIx
# DATA xCdXMUrs3ulZE7YJ4TTG0FHw1ndwjwkuaQAdiVickVeguNOB4y/52805r8DTJ+yNh5oMXLnqiae/OZD3z/E2+KXdABP4GGQqUCQZ
# DATA 9PKb7hdovQjnXpjALQtFA1CZ1KVwovkYf97pjnq7sO2lSAi3BADZq9I+pJRBzJe12nJGzmrc4oAlvRUqPUsLvbJhILvwKQMtKGAZ
# DATA vp05G/OpvwtP+VRDJfyniS3Z6qAlvt80sYNB/wEYCYSSEB7JksMjoScWkgQe4Jnoafv0SqtNDm+4xfYAh95gmW8C0htpTmzbnY5H
# DATA IWXXiwtXg9OMg8w3UrY6CZyG2C0aYdc7m7AYgOAXd6aasPl5Sa+o3WfPKNM6Rq0mVeo4ajhpbEf+beRi7pxxviPqOAqmug8rs4Or
# DATA 0N5g6oqTo+E0oJgCMWnsF1ocdDaWiEoKvHxhsBR+7GJpNZziSy1n1cISsRDpqtV/lEmGNNrB33Wu1LQ1ghjCjVdjJ8ZCRSlu391E
# DATA kBWTJMXDKcNiaUxv2QfiFCvsmx5K9hL7A3+1427/qlpmIj92Wg+cooNbzctwQS4EPbmIQE8mXy/oyQyOhPys5qveCJ2VZVI1vKs0
# DATA mgTBQTpqcMf7XVNX3VioF1tPHFNRwW7B48csiWdDZuqu0X/NlEKFGZCF0EYdrtaGhHGX4+Y0su+pFK65hDt0wokULpFcwCdNSrd1
# DATA atBEgaXaG4ck4gJ020F5UDmKTuN1LcFuGmYrwQdQ4nsb9+5udVfv3vZkfGTGfUj1hM/qk7hGJ1JkUidnI0ORrmuiBMn+8OLb4FwU
# DATA dDgeSH+/wI6KaPMgmVFQfi2oJxfzGugGcMtQTLSx+H719kZDiKoghgIX7O1C2ABCHQHP98i3kpg/JbMfIgw/vtJPJNaWMQjgOQfB
# DATA 7A5Q8GVfzj7jo/eOdyFwdHg+lrhciaIdiyczfqUaStsZGCBPLyi9edaR+cgB7/nLsUDy10wsfs3kc+kxK/of1Y9m0zY7McQHq8QZ
# DATA 66HKNhNfqcy45awsLvDYL3idy653SxbWfh6VIHS9dq2QPTRuiew++ZjQRP3tVxkMl0O+coXg1oWgWQ+LsbuyW7dbmEEbxbNU4dTH
# DATA yU45Nltlh23SjPffRRqAwO8eVguEfXol4HjAwIpQTW+k9uh1bEaTUiyBHuKCziDYrBHDYCB1fovAtF1Ww0cnZPCjLEEVz4na7FKz
# DATA sMM8jw/2Rq3D4fzR8Az9qOd9uHACBxM4uZhO4KmMZU0ZWaBWHgIrL9+jwkrNc6Wai87zpx22hTRp7nMnIqSVDEKe09eT6bMPM5/9
# DATA /CS3Mf8j1jP7IZ4670Hhiw5quTtsFEFeS8AHFI9A743ugQuc50ByLCM1DusbHEgsQboXJ3DsZoiq036fDsVoleHkV7Uq5hZ4PIg3
# DATA BqeiaObOEew//R4V3NYWlVS/7rzAGSoEg41B7EaeS5JGOgZ3A37GaxIeQTy1+WiHDWEdjh3fA6h4NCoCzBRwOsrDM8ad6izeWHCb
# DATA prSTm4WKUN9BhlpUYvxZ/A3uFFi0sbXhHFYOJvA6p1ukYGTin+ck/woQCgQ280+CQ1EwFIJ4maDdRaBTjLcpE8+Q7xfVmtkZKd7J
# DATA APEAHR0D99dCwqMq8rsB6kfF3BiQEBKAkz5FnCTAFwcUpZ8SiySSTn4KkEvACVkBCCdhlKxGUPPoQv8xELqAm8FRj1osCE4/JSZf
# DATA kTrkY4V+ImCmX1Ox/wJ0lgDfxKVERJRpWcgUgu43Q4Q9OTlExmIo0MBDVQAr/SmhQj374r8jiHmax63eiUCMIoiRyjhS0X4PeGFo
# DATA aOQBwVlZ/KlnuTxlj+iJq5NR9dD3vyPq458Q8eYniHYFPZPn+4QXmY6uRyPrZiPZZXEyMkMhz382ZPAMgGnJr9x1+PBEJ5E+wokm
# DATA cFwWfEs74HlRVf+6YqfOH59WY45QvVCkLLO1/eof/54ZoKE7ANxeS6tduCUHnC48XX5DCF9Ysb8ipuinCIzf4Fr9unKRLN9JGx9i
# DATA +yeAKmZoqAXQHmb1LyBD/BiRwZDw9ItPQmdcv7hgs/C7FDmJ4IZTY4weUrFY16wkFiSFlImctXJBIWjoTTV4lJ9PBy5RD8Ibo/Q2
# DATA jm4Nu/cpscYis/Y/T0dHK5jogQptO/aXOQ2qpHHP4e7IejAKWqO+CANI6ju2F1xS1aFpaCO+qNUDU12iXgub/z8D2tvfuh3oS3WE
# DATA zA4HadWoaHMEzYrXfVNUOFm9Z3QqRluJycRPGlagez0sHHfI0k3dQUBP2h0McTkiV9btanNfvsR39Z0dxQoR6wXHKXXZGijQWKQs
# DATA lEds4O2yF6JjwRau09z5DIUdDQanHUbmxj89ipVdJN7wkGNZwEg6/2uuEKja114WEstaEqZkM7+jFjwfr5SGaOEKSxYrSU+S1o2Y
# DATA T+ketQOJL57jpcFTRJ3SSTeX+lxRkE0oLfGEEQi06hWekip8AJjasEmqgVOiK3DPECKM9iHic+XH++iaSGeWeIjgCKPYFRsrIjFu
# DATA LvLNC1yzo9AbuusUrtm/hZX6K1mcfEiGqzVDaDKLwDJnMfFpF/XTvN5irgM8TUM0/GkQ84FXLFrswIo+OMU/xKutHqvMMwBq8udO
# DATA kHRbmOZ39EoVvCVXv+ru+eERCj/e3c9/fUk4sFCDFwOCTYdo8wWzllrLjDI+CpT2mPPhsOWudarCbiLbGOSfuQVO5gL3LRpIs0fV
# DATA U88tgrdE3bSaTYl5UC2nrfOzPRryfXxSq37j+984/kZ/6xsffOPONzb/jH3bsl5f2+0bomi6hGsWIT5U1CMMHbI4CpXWGvejuFRw
# DATA 77GAYYJYs33SqATQ+m1dhBiVbIM5wclLp9pkLvUIoco1XA3qc2WOZFxvnvrqTDbbl2quCL/lX7LfqdYm6Cn31PRWWIYhz7OL71Fv
# DATA 3B0xPCdk6FVgiutpuBLcxbxLoQrRJsu3uGazxxe0ZhPYyog+1/W3bpZxUJPN1298vgKZjT1AzPQ3R5uT2ZytRiVsb4AwWghbKgEZ
# DATA Yp0A/2QCEfM+5YZEwtffubH3G4bywODCqpCbrFIx91t8S9EadNuR87KtjIWcTbEybXUitMwCv8iCCRO6Uflsi6wnGXzYnAkkcljV
# DATA XGNFTHYD387muGNjCfrQ3QAKByESVQRMqr7+euTtN1PbC6pm+a8sOHKmz1mX6rCRZVyNgqZdrOrxggbbaXjk21PdWk1fRfuKyySD
# DATA YZIstSmSfKLKKpDTM0o8L4Z7ktCdqXKb7i/aNUk/YAsOz7pSad3BzdByF6WSez03shY+MOo3MmxAqodZMbURCuVUjXpyyXMZvVbZ
# DATA BI3XKaGkHSgS7ZgftYDIVDcvItICpcpoIOyyZFmCu3iFQGvVnQp68DGZgG+/20rGlivtNG4k94L/1dj9UBkqA0N8BWZGs88BxHZT
# DATA JT3rNn9OHjd4gUsPAbvczeep32mXdDUY9FO7vlDPB2xnTiXXtBc8l4IiXupRFB953GMXafgVUEEcUfR2+Sn1ASWzTzDJ+Tjvzjzb
# DATA iceGRKkAqmt536rykyexPaEo/yLzDTlss8kH8eKKj43kwPACNuVBu+p0p165PP2D06ziNUh0qwSuj0qOz1C5x9qvz+WO9RtS7c3E
# DATA JzlFZVLN2yp3Yel+nBsmHXuwVZ2faK9TQF7p+OnIs4q9D/c2VpbDPtQvGrSok/5p6nXScxOAtvFfKYklOfjiZ5U//jPeOemRcBFk
# DATA e4AUILWlWdDWM6qrT0hrDLo71Fai4vj3qDL+nNTlv5YG/M2lRqZAMzHD9p0/g7tHvSfI4MHKmZevU5GdA0jF5G7hj+j3JHAl16RJ
# DATA KNSkooPVetHfgV9OQZyAZiFQtO7Y5UN29iPVo/KGQTvRdePf8MRib39WFOLVsuYgt8C9BJmD1Fm5tTI6OMftbJ3e1NTICW3vdAE1
# DATA dw+8fM2XaGLs9uSTWtVp+RnmH9UhHZwmwA4rRABjEFfUYkb6SpUjWOsJGFKs5eSwLRafxCyLv9jqxzY20Xwx1g2Z49TOTlts1QU4
# DATA NfGKgj+VE4YszyQ2kX2OCFjAy8tq/LLNa5LigGpZ0gnNJoXNYPQfeIB1HGEYGRQ7+g39g1+N/a0Sf7WMcRJ2Utd3RTIzf0Pd0rDu
# DATA EcEOQInY6QtO80i6o5fG+h36TdCM1mtUvo4ypkYO56GP9yH6lIcrkKXoOfWZC5AUY8EC+t+a198k11zJPvYeSQ7O2EDHB+VnZKCC
# DATA bf9S+2xWWc0N8ruNS1ioqUbJiGu/7Zu1Uza0Qr5o97TgtFG1v03MWfOFjv6Wmxz9HRgA6Im7S9AvZwpwSn4/e7qwStC8D4PWJbtH
# DATA t0szoNvFTaXbrWZcT3m7KfSSdMwc3x48mc7LgWaEQYT+OkI3I2AtoqP8GZ/eMxqEAisk2pVvVjImU1E5N9gwKhxFRKuNJ/rnX/wN
# DATA FoKZsUEVD/nfYu5YPpgq/4FMm58IMRIV/Sl9+1Oy5JEMBzIBiXRg/3wGOf8r1+8pyG6eM5xq9hznLtmyqExEoMXbZgfDM9hpwEzF
# DATA J0yJVFv8jxHA9TLjv+ii+tLh38vjvxYXri1ei/m/l5aW3vzP+K9/2/ivDQ/zTkQdgxEjcLB2P4n/AvIdcLjpjXYPz5CKS50cRNob
# DATA zxYDlqLGK3tiV/wT8kjxLx4RRuyL/+7jwy5lRqY65uM6PRa/1205YreGcd6zUlMj8IIXefkQASsOz56wAbcdQD6HMe6AnrBQbf1w
# DATA iA70GD2NF5mP1aedPdqtWrFqHIrU7gpOsQ4PIYiT324vLe84XOk9iJgYWxggCkL3Hq1M62bgEBy+amJtGldV/OSPSgFILSOM4BoA
# DATA /u3a5tbG96shvpNFduJ8D46GAIpxRbFdA89k9QjJFHyZwo3HQCCohcHjWh6STZJWJzPAs9Dmvo/l37q3cTslZMacSqFo3Ziljpjs
# DATA Lp8ZOgONO+fagY+8K4062bvnmQ7NirImIiTF3LVzZp2VYVrQdNDdpKVZRnF2BX7UezhoZu2hDNeBCRFoX5ZYtoL3YXtCnqAdsnPj
# DATA 8geIDMLrwqvMZJY2eoH9SzW0/Cog3BAnhz8iCCmD9UozGAMBMDMj6VNSy1sUTly2UwQolvxJHsbSzumte/cQvvL7NKk3Q7cozkPj
# DATA duU6GmKQ0RHa6zfJx9y7WEMcNfuQst7/mGwDsntrGApc+AaPQfEtM1ZJ63gbjgDByxaCm/TdyLmMtiP7PLe3SZjhxJRdvEpCsFCT
# DATA OjM7fPFTIayLqhNcpnRvEKU9riWTfbCikmKtS0HDLLhqfZLsX/RxNjrDKP0P+2NjvQiMCgUWDI1/qIcBCicwk8dMvXFdw5kzPPZA
# DATA k4FBwxeLS43ry5Nq3jERc5p1Cwcasy2IIlvdQMxOgEy6Fx4kbiJfxohyBSvALvzQPayn8xd86A/wziVsNz8A8wU7HgWDQsRHacKc
# DATA ftzFikwp4jIhJZM0KpbkDdqsgl3LxFsUWDn86XiJYJlMWAx66XOHGhWKxhGYier1UWYoZorxycIDmSxbyG0HkyGNS9p22e3YGM7I
# DATA cJBRiKgepD4D0LPtd6lReh6xa5kLGK/m0OSybRQnxgKP57kcnA15mIgXAP4jYv54kgUW9Is2o/LPW34sZUoUm5zBsU45VMrReIQa
# DATA Dw4bx0KTbaWikW6zweEKlSNNLYhWzDpZc08VtCOhEi00YCZHm4N0IJ4dBDIZlzW9ULwmGTcCLovKBuoL5UKtnlglcApBSLwsInn3
# DATA zmr1MqzEWSlTajnOFBtryj3Dvvf4OEm/CHqYer0cPrG8g+59F46QPFdyzvt3Bm7i+owg77zZbYdy4E7gaihhuiAQkEPYJJYyOIu5
# DATA qWTJM6lnczLM3NyHq++v3GLZkmnON7/i82/WI1AxFMTeQYG6JKYGQArSlAJ2Oc/sOsNplfaEAgSfn57SZXlKJYpqykuhsIYhYO3U
# DATA ml423LTusCgOBkZZ0x0NQOzDu4K6RrTVHVGdJso98OqpdO/xApx/2BSIguLA/8h3zNl4KdoLzcl0ZpaV5V07DBxCCVPdDBHOToHV
# DATA tcY8xoxWiULCmz28jA3DMJ46RbRoMyDwxKhMMwrSHkzHBzk5quIw1KmeEuVkErgjbRZVVHxcfdkLyld8OXmRi8nLvpTEofD73l8n
# DATA EObNQmGfNevTs9Y3GFZFwE+ZLoKsZsAYCKez//VKVIs8PI+XBVIHnWnVc2uAS4Z4AYPH5d/WZ4tUz+7xs/mevUBEut1BI8UkHRbh
# DATA +iyQ8bGPo0U5S1Wm3TiS28Ylbhqz3zICP+/tlI/mkreP9OaBfWp+RvsZ8wrwbSIPuP0iVwnjHe60jKPa1MtFdO+c4WrxJa8VL3Sl
# DATA mPU6MeNV4uVdI0ovBy/hjnH5+0WB35+fHnMz3kRmv4VkUEIskoS/chD/Rayb9o5c8BK20iLBHX3fBv3xLSeOkSpzilw5ebkQFg3X
# DATA vVplj2rB8tkgFslcrG0aUsuCq6++lda8ZmomuS/CGRH5RP2hiH+0TLyg2XRn7f2Nla21e3e7m/fub9xarQaBtuqdJOFHpwxx4zd1
# DATA GFufnh/F42V3+1Ok2WBYqMBoSacbZu716JIyNAvKw2Smv9KZYdcu6ABaTo7+7c7a5p2VrVsfpBZE1K1L+bAv0+TmA0Zdrnh0GBF2
# DATA 9tGPHzTM0GMZnQSSBUvQeyK52on1RcsmHWjXm2YCrKOU0Y0/stToBYLQEklBNEqzCK18q70dzqcpo87Ky7HnMIjb0k5knMgCVZ7n
# DATA 1NWAxG1sRF7dWL1dLcYtneXSFCPhzNJrm6sb31lzq/A1EigAwA3ij7F5TUaGUssXn+ZjjIODLgBX/OGjMSmvwftz3JpLJJvtTOTS
# DATA ldzC2UnoJHMa1unM1C9gwo8FgoKzSrUw8EA58wSguQsyOU4CXhIp0moRiIe5aPqWzIhs6xn3tmU9UU1FsNLfDNliF4BwBcylkkoR
# DATA rojp5E7EGRu71iNoHv/YsceD1JVonctm5Mqdd9fev3/v/iYPydbKxvurW9XLcQSatnuiwAUNhE/2rohriwQHzqJKIXrtTIie8wTw
# DATA ViR5RHe/ifOROUdBGEQBKQ+IG3adOoMs1rSPVAQYTTDYsPSbDlZEEcHB3RlxFMaEKUSIY7QoKYoNNUbObI0eR8S27URyqoGUPbNW
# DATA 4n8TZURgCXwZ2gizrBK7oilMNvmZAsKwhywoG+gZ+wqofbZ3alLhqO0iX+bJgYftXYfhg/s3rS0cXKyRJMJKyZ9jgQ4ODHNQWMMn
# DATA QO8vX+kScEos0UKACrvIjgJ+Hu7vD0g9s7bucz/GgEsE6wSwKqxnq3KXTggQ53Ae906MuyJyhA4QrjC7SUQyZLS+vfYlWd5TUfGM
# DATA BqK4gGnqAxVIg9uF7CJyRkZCh3lJHp4dlzIVHXwyW0PzaeEeJhlcOJ9H0Qk4h8do8flck1AnIr1LA8+KrvlTAamcDmC61mPycgTo
# DATA 1ypb/3973/rcxnXlOZ/5VyByvI2WAJDUywkcrEORtM2EEjl82PGQCAoiQBIxSXDRoCRG4lbsTHaTSipTM7WftmomNbtb+1lx4kS2
# DATA Y+dfoP6jPa/77NuNBkh5kwyRWAT6cZ/nnnvuefwO8Ek9IbjA2MlH8VU1fbhfQQQyst5Bst87RsTaI4Y7UgetjuBPpixLod3CHtXg
# DATA nmEeCO0cBbG+0saDQIZ3jKNoYzwvWBGIWixSKGgmMItiAqTRqQwcT237EWNPzbf+6OTv4ZT0WQntG+ynZV3pDzxbpW7LN8a0L/lF
# DATA eXK2QQTPBhnN8CyM4zxeFxREhWEq6o4xu/AE3nVMeQHI/VHA+HLRhdlJZzazs0owBfNlOzqUL5X5D2dH5VbZuZLdmKQi/sQI2UN8
# DATA GvNGsbev7Zt4AXHP9EKJecoRznLdtfcoJYmk5zIvzN4/x/noLwI0ybXkLNuCVpALmdqk0gmi/BlkRizgfJSynTp9y5DyME9vrulD
# DATA T+qQnkpTqqRZvJ5aQukwc/artVxfrUNXRhv4lVDFRgxTzhEVMskGfHlHbfnKS9RyNksZNwwUg0OsLkqMlBPEnrEk3NRLpFqznDyz
# DATA kRUota55UC6jh4jKfOz2XvacYItG7zwj/UkKeZGYXlZ0g8DBtv0IYjzbDxlkJcrSR1/KcTJbTc3touSJ3MBIgrPh0sN+/8D2T9dH
# DATA kpzyOHq5zv2EaI87d5ue/zqVapppbuUVa/x/Msn+LACSqk/R7c6pQMJokOWbCtMEwRok5y5tEYCx2x9ClusdysotzzNk1z4CWqYe
# DATA +o4uIgSiFV4uYy8V18/fPR16nv1rXTLwmvvpBRMbaWNgnkZCcpErUu/nrEwszUMrCULjZ3TJKSfdDnfd5zTDRe7IY8cGC1RBYeSq
# DATA V+cWPtA+QrKrOgpsHU5udNYmwtwId4RzYMNrd61Lipsd9OE4XVxfvbK6yNYQV21dTM9u0B6cFqvWZrSIA5bzJBNEfXCFE08iaboV
# DATA UhA+16eQIahSKgA2exJvwAapESd2+gf9QaBY205skVxeW3UrBKxCo1sE2qgmTOl84rSolR7NbzRkxm1BS3ElRVU66MLepS1V3xBO
# DATA LKzpQw2eml0NbkpG2yGGoiC6Ym8Iz4k6EKGo0ITYPUaND2UuVcq+UfLBXywGrAv9ajBMQ6iutlElcORSD4+0s4iZA7UF60sP3lHw
# DATA raS51/o+mxRF3bVCcYxoueq0D9BIJOInmgYJUZLmScJaklpJaXWH++2hpVfAqZcSKWYUqYBVEnuoCiM9A2jkqoogTEZHZWtpq2Q4
# DATA RBI1wbXsdE4JqjlTV4BnpXn1GIsq0KoWQ5w1EAQT7kVKXuUZcLrEoWz6UO4GF1oiAG83XZ3hPiF+/jRl2ZYaXVcZcm9SrQyEEzr3
# DATA jCqAl40nNtlHalhPvNAa/iEUjoalp9tHvJopO6+MSeo8Wb8FgfPbR2d21vFDUMEPObkSd3ZLutXkpjwC8j90xo4WJCruJUGR7Stb
# DATA oWx94srLBSByi+yIqGONMhMQyfMCQkNvMCigDJhbKpG7lDvdHe5M03PThkBYRYfkwF2M7RQxmmrMd3Rd4W65U2jgjymYGHhXQ6UB
# DATA xsrVvBh2q0tUU34pRGYoQVa6Es7lAYN8g3aMtkkppxiDqo/9lpnMulhC0uJ052exlyVL3nQOM5QbqX2ovKFsxhXI3p3Bwd6dW28t
# DATA LK5C8jGwgSh+prQ5BSCjszLUc256K2qwGkY7DmepHwOrWJ9Vx4Ah9uGGmyZKlabLTFXd0v4uyjaKOcJOAEGB0bF4O0dsSODekJ6s
# DATA Bwe4N8VjSe2SYHFz/NVfczN4lESCKB1ipjJWriR4DABG3j4qWYNI+7BRGms+ga1u0glwVztNbVl5iOx5wFHHYpqZxSiBBkuBJCzR
# DATA +AjLBtYn/7Xiz4+GY8580wVkdiHXeN/NDMktpgacILaXHf7bBy1ugB+RazUrZguO/q09FL08SrpEHWifEeJrwnvzijPn1adIFXU7
# DATA NlfWmQnKxSfO4tD6ORN/MEQN7Tiw1v//IW4zSaQw5K1hx5RL0IM6KVvoRWFQLw8XN2N15JCyws2lpKGRzuDdbYmjlo/cp+dBx2qw
# DATA 51enPeymiDDYnJA/mc13DeChlJoyxqUmPajFTg+/nI+vp7bCMcvh9FV0fKCQ8XSBsnMXoHg73VqA+uNChkcIvFmBsztpFUAP/vbS
# DATA 2v1FD3zDXdx1z3Wc17u7R7tveErQ3bAcFPIOp2yVKaSMprOUtfyqbJuS5jIXgsJvkX6ZxG9lCFdXJXfmXjejjWxcL1iV1TjDGuJs
# DATA AFDrecVy4tzEKt7wpfyZM5ZGMFZWZ411hBYEjfTOU6AaA08IfSHOjKuVEgOklG47Zq9FWYII26Zw6zYahNJCbjM46qj3yCPm9EZu
# DATA tirxOs3CSrX2yIrFlWzgCgZL0QiapOVW+4DSF4t6P4CrikE7zEDD3HwU3mpwLdssZJyhGLG+fflijFqccfTK8QGCM0STQBXWUydH
# DATA fNBOxW7wYcZFL5BAopTBKxhJldtL6ankmyCrg2ejzva5CkdijFRsjQ+NmxuSYcPm5kPm4kj6MLl2KIGhem0RQV1ip6DTqdr6LU5Z
# DATA T6X90oyxrt52oZGywDiMRFxQGne9pny5XJPoBRHAbJ//tKgeu/WIosnGk1de76oYKw4ghLCjIa+cZ2ylhZHXbddQzhZlRx1nzWVF
# DATA OLVRKK9C0npxHFUEIWCBdOABv1AaafhN+hzCE9xRxoEEpsFk09bq5Bz/5FRMbcojp5BfRjzuxPqu2SrblthcneCOYqtCxX+XbFdm
# DATA aDZGf0d+KAg7jkH+aE0nzhYjd5xxwGscEYbxVwkEQoGv7N07d27dHccbffHBe5YsZJxS0ZOjh4poMDNEPwyEgTfKVmhAtXlju5b/
# DATA O/4mZzTJ09dhLEntfgoxSTtsNhyHTXuaPAdNd/PijGlM1yof2PzmOmi2Nu+tz68trVKI0NriJrj4cd9QHcJFA+PYPtIWvYuFw7Dd
# DATA 0wuBsePZJS7Jkdndx2MjFatL6fTOf7VmmgKqRZ7GcC66oF0lz8YuEBMGSNM+wOQOtLM6yVJhmej9gPFYxXDxgcSE2om3r+/zx8Gv
# DATA F4uiLnbKzAiQyxibNCKHNGZLNQT0hNyApgdB6a4EJwyqIJLGiJ7AGfnB4rws5L/fXFrzT8tZbUg5H+DUdIqAdbj6/rGzFvJrwZyF
# DATA uQKfkfyuP4WjVl23mQ5egURa7okxAz0kmMPl7Cwnp1rmpGIy5wILJ+U8pgYLBA5A1W0Jr20JY03SkcnMLioXSDboW3OyBz5lHvCZ
# DATA zVn65fSWsCUE1LRy8WgPAd+ZTI3HJg/Ee1waEX0AGz6dtDrwniyWBXBrh4W/sNi6t7wy//3FBRgt2OlQWKdS0X8eTcf0Y8qn81Bu
# DATA T3M/K7tnBsWk6cKk1VObu/9e4NHcFH68DZqHZSOIszPEjeUJSNKYvZp5gOKK3xXdTCvFnGywk+QMzCo9lDmST7bSKbKfFks0VcSe
# DATA 9xdkw8tf3QUW8auwak1upRrbHpZn1XpFWQlfw72YM54mXZhF+HJw+iYd+qxwIhUNAwZuXPV0t39wgPWV2KGgNvVXb/MJWbQuz5Z4
# DATA +dbBCa2Tl2NLdLb/S7d9pbdeSOf8NPJNYQope9TuRCwzLdSYIxc6Z4yyqBXPVjm57W0Cu0KupeyV5/EKOkWOSjxpO0WOZ78a3y52
# DATA EXNNYaNFOqtejvo9HVKRNiA49jL3Xp4BTgrXhjUqp/jrWcbCsQY8w8RowclfwHg2mRlJZQqUWryMy7l59y7DPjRpTr4r21KObenr
# DATA TliYyejsfIVMVycDV8PoCfom9i8DxZOfysTvkfAL5R3iaynLfnWxiT+03M5DtoP0iYTAILSOlF1iG+yUAh6YjUgBm0SjkUsKwpUI
# DATA LkUIk2Lqss6MhYZeQiIdQ4YLI1Mg6hgZsTsONXDk3e8PRjtxLoAObB4RLMiHZPH+6sYHJo6yp+ABxrBlOFYZLdUpSAmrMyDyE0Bc
# DATA bIGyUj0XaDPZStBpV8fIaNLRPrjFQmHWVn5gFcokaYW3q1jlcOCw25aG8WpXPfXLy+royn2IbPVVlWS3Lo7gypr03sGQz0kHGDsN
# DATA uGmHNcGTVgdPmUWyaqgZVXG+ZFGzpkiAR9OnMPYzp+YcJJfdityZU+gLMHPfA+poLf4ATLDrUWopsupGWE226oXZn6N36e063U9T
# DATA ue3xO2diagZd4YkAOQI53R915WQrZZHbLdhOd8D3VxLQW+q018CHl4ATuqbGHmaNAe9ejsPoojGFE8c8HOCyN06+Ul+WSkY3bEwX
# DATA a6voQjqaFFvIB0nwriDbs6EjAsVMiqzlI1XQPqEGbVod4U8cZzDzfH7XKwzH1ep/aI2EeXlnH14s03txDga4k8oNHpGtw+jvA4r6
# DATA xv5weFyfNkDvEDDCoW6hh3Ga1TIA5HMNExzSIaUt1BW73Q4gzVM3fteKTqyjZxXQfFJFv8zjLgdngphK6hPQtznuILqq2FO8R8eE
# DATA CwTP70YAN1ebgf/N1p/i1TMKkfE19cx08I2nHlgEi1uQFfkgy73EL6m/t8eBzeDIMuhROmI2UlaVDqh/rPSHT0Hh+KSKpnd8aHbm
# DATA kHWQT6rS3+hWdOZXwDGnYKze+ZBKAOxLHDgwod1fIOkSqI54Kv2720UkhWsy72YwcBSmydgKsvI0l3ktrgH3AbiOxn9W4eaUEnVQ
# DATA 63/41kx9FsJHdgiYoRx7T8AtQU6AAkGiwabfISYvgc3mAvA25FJwAUAdShyo2oIAxl4fPemimzNJdHaWtbniiG+pyYJj3EhgDzza
# DATA 8VfXQv1UBbmnnIh4WtLzzNHxpmmyHfhtk8sqWEIgGHTqbEdtwvZn542n+g1oxZl+C5uE2XNwsoy/oXRBCjBN82WLLGWts5BMXJUS
# DATA syeLO4tTHbQM7CryzGECfLF+szY7W/s2iCgQPdqNCjAFbfDE0XlnZWHx3uY7+PAhDF8Pz20AWdaYiWgUFT+IvjVT/xYxvNu3b9Xh
# DATA P+vr9EnnmKhYRcSF+I0ZJvIJq4ci0+qDvpYpqxgGW5/Gf801Hpn6tOiBHe91HjPVBB4pU5IiC7scunY2iiezMFVVwhQcFnz1/qtx
# DATA v/O4l+tfXCcwlXKaUjwTth8FkJ6XQPdiB7KCv5xdAKYn0yPQ1qjlKkMz9f4FNKid0RoFdThzdZtBRVRhm9iZH9nEyKIupJygPVPy
# DATA 8rrs9IOEQIVUUt/a3GDvBFfrKt0pK+g7VBi0WjB7kPHWerMG9N1qyysQ5asi3JFmGXW5sRVpfXrVwEAzSAu590cM5TOUQ49oMoz9
# DATA BbQkmi9XIVGv3JHTQBWByWkHQ7FK793an5KOKkAvAh9BJ8mqBK0S8wK/ySryHfOLS2LZyMc8UFthCLOhmTMy1SqSLzyNUbiNVVKB
# DATA KQcYS7q0nexdB6KIJHpCDsxMuOsMkTsepseqr71DNw0pF/WEyhSrCneODSg22EO4gyiGGtdjuJOQSZ+epT/4dGIQp/BXzQVTCFKK
# DATA jzJBXmudk8PjpBwEGKdyWcNBXy08c/pt88nuEYRaQsOSnV5PIKZFlj/Ia2E3chS/ZHSnh1nJBjNArmDmOjvmUvD0JXg5qXOpbcQC
# DATA 8Bi3BRVX24W+mKS58tsT67nQr3oWPDP0Cih+1BDLeYG+awsdv5TpNBno1Ii5oGWdQx0KAEy3dpIJ93lGTn0+eLM/Spa+jcdblCMT
# DATA tMpiWzkNsvCC/bbgxckrNhzSBjAJe6AXHAX5ZRFmbjsUd/d7r3TX49VqLRpSwvpNsXyZtSrLGkjUeER0Xg3Qvwjp+EhkKmecA0st
# DATA nt9dtSlamZNF4Z+aWHLa7BRdiPnVmg247om+aLrIr3p8RjSqKc6OnwLR187QGc2Ks9cJu1dyanuMaXP8KIObbXw2wdox23MaOCll
# DATA l0j3Qg+nMlGAE3x+hZYIkHW2tMhd+c1fxmwZ8cvvqkE1yponVbJtKVcIW/kkZzC3QNSFhrXIbNRqUZNaLVyHrZa0COc46e2BxYim
# DATA Gb+2D2rrS+9A0oT7lZL5/e7mqp1onq/znzIXUClJKpbrLTiJnRpdS9r/hWXvqYmdP1lcWD8Fb6vDRazFuHKihgVggsDzZbf3JMf/
# DATA 04XqddL0alDDQokxA82Do3BCGdF9tOdsqQZadP4vpfM/v/zJ+afnfzj/Ev79rPTyo5cfw4Xn8PPFy/92/mkJr7/8GB47/+r89+ef
# DATA n3/x8tcv/zs8ivf/qXT+Od55Ti9/cf6iVjr/3/DMcyjuxcuP8e3n57/H8l9+5DxXwv9jxS/OPzl/Dk9++fKXWPk/wiOfnX9RAgfp
# DATA Klz9CsrCmp6/ie366ctfYEFw/RP4/mv49Rxa4DX4OTUYyj//4/mf6GUqoOafslmHOzcPoCvrrbfnlpZlQH4DZX0FjfoU/n6OpRXq
# DATA t1T6Z3r5M3ieKy3Zxb38FY3Iuxsbq+tVMy6VEjz+FfXip1Dkl/L9V3CdX/sIKvx1ePSe4+iV7IHyhuPlL1UH/gw/P4KncIr+FQaO
# DATA H8PGfq6b74zZy1+mxoxc1ltvw1i17mNszz00GC29N7exSEP3fzImjzoI7f4D/lTT/iWOAFxEynuO/WUrC3UOG0GXrE7O3J2Zgab/
# DATA L1WsGnH6/RwaDj1ONVgZJE3DqaEeiX51/tuXv4S5ZRochyxL1DwaNBrMP0mrfkv9/RS+zt4tfb93L7NhJj4g0K6spfNb+PJHbOdP
# DATA 4bkXFbpL1X+BhPlC/X4uw0gEWC+hfjsBBTd7GAFa2eHxAXkDphpHFCpNc5jF/+AaoFVAqr9D4nFbRpV9CqP5U6r4I3iYyoJ5k1e/
# DATA kOn64uWvkNL9AohG/0w9+dX5H6GYz2gk2ifDvt3Ks2ymrNgguVAZDg3yw/m/Qck4Tc+BS7xIMY7ASpHJ/CNRIK7En+csa/j6z6Xz
# DATA P8Cc/IRo+wuaic/hqS+BfF6c/47ucN2/RnYGZX1O06uoDLjaL6FIaALehXtAlB/XcNP4u6vPX95neAAy0OmrrQMsjzN3b9+mv/Dx
# DATA /t68eXv2rrom19+YvXn370ozX8cAnKDqDar8Dzr/EGg9DzFUHIrdLYmTEkrhklfWGL9Zt9h9DHCSYolTjl4cJkFB271DOs8qbbD6
# DATA zQWxLk9dw/OT+t5PpiiOCK05B72HJbmMhwv1yEAXZkRKfeVUfwUWeozniykuUKRjVSCfpSuOYavFF8E5kk40ouSGo8BRkhyUr+PB
# DATA oEIgpxKWuwvYsXhuEybdiEAS+RR5JPC6nxA/VLxwdREOAsh5gee+ePmPwm2RVQuvFHkMhQXaOL7CB2FnZJHNkeFeELOFKj7GouCp
# DATA z2lrfx75yPSWwA2dB88c6Qn6IWJfMJEjpkZrYJfgsNY+HmJvwFiAF9niqFGt71huL4QjznYBiMbOyyLnjVAASbvGGFfKmdFQIPhh
# DATA gkPFPiQZEjgPc6vCyYPsqUvAQ1D5A7L3lXpT7C3wNvqm9R5xhBAdVq0iY1HXQMEWYj6d55xX3Rh7dGLbIbxE2JmPOWqSfkMA+PZg
# DATA eyYaqaLlAwsJPkgkskUr+RJEihIJcyg8ojgt4iPIHnReePHyZ0gMKGB+Qq8AlaTzTB9bSBLYqzQEwOzMzdul6/RnZIP/PU17IhoI
# DATA BevGowiiGg99qyqxkyS5F7ZoCTLHz1G4LN3v3dOp/tZAY0CeUBDt47MjnHoweaB7DDqHowstqAwZs1ahGKPtA2mopgmgxYQOc0zf
# DATA 0IsTrrJq4uEpKvxjPdHOVQ5mET4QPbkz820yxh310c8Bv5FvBjjO4I9v3b1NDjbEKHS1qlcrUMr6+rKKNknACwgzVhGmaS8hTAL0
# DATA FRoKbv6bsExQTQQTefTj7qCvshpwcIk8zytWJ6x6CHaYbsL4BvayiZQj5Mie4NqBX2bxuX0pGGxso/KkOGWQjFBi/D2yRaQiTzb/
# DATA Ha4FpC0+0T3Pd928jPI1H8BxoFUe2CvKDhcyY0a2EOeeCtp17T2XOVcXn6cx5so9A+M5CCV8PmfiUfcT3KWsEQVuAFee0xHoeeps
# DATA UoBTfi2tkIRSLEskB0wCKD6gQdCRH+Q3b5E/Vgau10o4TwqGAZww+xApt7Y+Rwt2cX5hfe5N2KAkRc4hugjSXXD/OznoEWaOxa6O
# DATA Tx5C6CkiGqeIAG4BG3PoIcRvhJkFSjpWr8MtRU/HbUx1wubfJKmrMhW/NA7HVuO+0fAqyV2Vv0npIsy+gdsBTMNXIPt8TMLOx0o3
# DATA Rgq7kNDz8qfKDxPNtcGBMquFLOsd9hLwxgqijFCQKadSGUFZNXoMJxnU1y3AUe4DvHKZKlTJwRqcHGy2iaknFWHUjvqPy4o2aifD
# DATA HXC1g1/QisPj8gjeRfLe5yXSu33GoyBH/JDgh2f1X+Bp/UtWbz4H3Q+qJEBf4WZBCuyBOojk+HS0wGVZvrJkL7OtTibGyXR20ZSl
# DATA MES8oI7pCMtINB6S9XBhBKfz/8lDRyLT76hRiSd7EUfRspclZGlVDwzwR0DDX5BW5LMo1fSAT3DIC9h6IeUHjGOGdF2OMEcWRIX1
# DATA wGe9e8j2o94jTNiJP0VAOeiYfFS2+weVYllPOA+lqnUabzuwJ2PlKT7/v6Ts+pQ2108dQQ8FQFeetUVCf0zh9T/R4UaPKsmJljwL
# DATA HVQI6ceOfMatTkcNB8wmLj4gCpAwQD+GNU+DxJzB63N72D/s7Uhd/sDpchxbiJg/ilcLXfPDTvNmyUIspLKSjKi5YxXIJlmsXNLL
# DATA DiVNdfvY66cfheY+TD5J6nmVDEklPmVUQUyKJAd0WCeo7zzGNd6g6Dt2nScYYrBANaIaKKeqUWA2CS65n9R2O8j5y3Yl0eOHERmW
# DATA gKV324d+1iy8JobLVMesJ3YPTpJ9LwwQ60tOj3bK6hnow1G/bEVz9xPtk8+TTkHuvC4xUvHA6gJxN5IYM+dKeLSGzQNvpe5wvw+2
# DATA SsZB8BD47BTl/IATXaYykVsnQrySPhTevfWt24HbyM9K/6k005954408HrvwYN1ucx14AWzlf9DGDuvoh9x06cGSZhwlshEoWwmx
# DATA BTCXRB7mmK1KqjHSirgaGkgxhaFmv8qsA3d68OiJtjpHSRO8mG9QNy3vDDVf3QPKSI1JMLTbKryjffS6A8Af4NB7gAuAO62dg/5J
# DATA Z/egjSb94x5bvSMCDOB5Yy8E/ZAk/OF393b6/Jq8pacu41WVAoLbyQkn/EZ0DyXJUaBxKAZaiSjs3ljFannIqgklP/20lWz7Ebmj
# DATA wIgii5MfA/mh83dwITVKODEqvwToSIA4tOGWqQi2C1B+sHGFDL20//xWDCBfyoEOaLCq1WfP2ZKJj0QeMpwN96f6KvA8hUWKfyWS
# DATA BlMWVIYWq4+MAe6ntOFZi8GpX9jdJCFEDtvl0jBEt/YjCOAp70ZPPzxD+/kj9NJnV5SKM/wqu0eNYBUp967wGnQ2t6Q2oqBKSbGd
# DATA AoJgSAnnUjFawVznR6rFCgC1EoMOIgsasnZjG9Ahv2uu1GzwyObTmxVMHEqljRZfslS2vGgMT4eAmQ75N0cSIMGtjW7Q3xsRxUIQ
# DATA 1auO2GliabYPEoMO6u65pvDU4+rr9KP2YBo04iYV8DRcnnbkwqyHLFlR5QnSXJSrvqFm6gYFgEQ34LUbUToOxA0js/IO+doOq29Q
# DATA csLq6OLaE89HrHSjQSzlBnIxpm4qNi7a3OrIxEmWE5N91rCDZJRbPK8RPM0NVKofWAhUuknRFyBhk0elvXPYrW4x8Ta3NOIpQgVJ
# DATA gaN5jUe0wHXI5eFPeE78mJjdnxxmJ21isYAbm44vNxpteiJXoz3GYtI8kKzPv6cj6ovS3Pz9Ra3uTcjoDZsZOKTBAREmkXUmT7o7
# DATA 65TU5r+c9NG/sYQ6kw75OoJalHQzyX4X4mnlPutPQBBsH/MuRh0xMZLb20hD2/CJrMjJa3zxmn3tdbz2+uvSQos+ODmVNFj+RvG0
# DATA ooUbkQoidBOkRlubR70hyBoLViTEWtc1pG0sr9tn5O2juV2QZRoS8VXto4jYFQ+7koRLS23bR++3cbcIPku8yWmMhORAezYwkACE
# DATA pGS/D89t3m8nHzbA9PrG9pEe/cY1YHQ8pjeia9uoJJKNCuy5EwwQLZ5Cw6MGxhoUWFcwaO0D7NPWBpYEb60czbdBDu+0B43rVfhf
# DATA aeZWZfZOfWamjnzK6foaEBbsmz/udhYglPh0vbvTuHUXn1pFpXyCh4HGEPZYKn+JLZtNHt1u595pgxqf6IH1xiIQGjNRVEyhgBiF
# DATA JcGRLMek0rPlDA10QPEXiG/C6r3hvo7VHChJ1vJV3bJCOWytNPwUvaHjy8q7OgWycKY3J0wkEahAHTWGX6nTdq6L43QUyA1tjUvf
# DATA VDKtBE82VGbl9JMO5wev1yTwFiqtjsOhJZ47qh5wy43Z13a1a8q63K45+q52jTRebTeSG9tk+8Cm3JWPTx2naaWqG12N7ao+Xp0W
# DATA CVlVWyfQdk0Jg1CynELbNVuEDhfshaeyoGn3RERNu/yJu8HkXXcS8+K46U0bvvJOGHIUFjBJC9qaXZxrDKuYPitmkIysO1cSfQ08
# DATA Y7vHZKlU+EUltRXTiRtzeh/tHJwg2nkJPTPAlBAlED0JaARyIElq6SzpW9HwQAWRyrKsW4PprGYO9pRO2cbwmhEKYlnyzrO4Lu1n
# DATA 3HSZvBHIMDkglGFlEwu6VhLm4UESyOcu8gv6KTFgm9UTkl2cu9jmEMZTUGZh88JXL3/Gx8eX/8yOGXTAJOM8HjBhZ/ZSALEbOlS5
# DATA 5TSmGb9p38KWNAu4kY/w7g67V+PWnfK0dhQjE3lfo/X9RwxYQglcRUXGIhm8/KiHxxWLH5iUgwqBpAspH/Zqnss+eC1aji0wouCG
# DATA ecPyayRIPpN7tMttNz0X3W5ku8SIwyK52ICeoGIcKuD/Ym7HiF3sSMNKpZbtdDn7H9FF8WT3cWvvpA15R16dF2C+/9/szTt3b7r+
# DATA f7Mzt2Znrvz/vib/v40u2rbbg94BAj4kaGjBvKGCQ7T59vsgxVI2XdmOKqx/h5wflHQWLREDTjB9mucCuLtzNDwYw98v2YcsEPoF
# DATA jpcZzwNQfiN2kVJwkcMOR3iN8Jtjt7+wdxxs/p6j3O07+V4XEM/YgFB8sBBIZCPsr8vzrbllcpmftxS+I/3s1tij0drH0Efs92zV
# DATA BCPar+wIiBfK5kbhGPDvP+FFeAWm9c1SgJ/ugtD1GHGqQLEKPjIUTwBRKtFIHz4Ys5a1Hap8IAqCcL9HZkprkFfJduOga7lIv2K9
# DATA xjdrj9vAoNVg37k9UwRQk98corL6CFsUZycUCFQyO5OC2bcav8FPQU5fF63OFPZhDyLU4qxa8sxpriGNT5lGwaTsOJna6TR95Oun
# DATA 0RRL1tePSYeO5PCFDhACMjEW7gtY8mCbCVry0KjG5m+7fOpxMWvf35axb9CFiP9hS7HTMgxbRVRk4OFYwUUGEg1YjUE3JCqXlOq3
# DATA imOtSkAJCAImh41MBU3qRcKHNaosQ3lc76XQ3ueOH0ZBCpT6C7lXHLYHH5JmnV9i1BcGy4hE87hBaHkw3FVy8PpR/yEscOg0YvMd
# DATA 9x/DSweQjxuH76D3YVcpKuEsBmkyIV0Zbnt0sPQ1jzCKF1c7CifAqatkqchoomgRers3NANGTekQsT1aVWgrxEqYpwJQgSkr63B/
# DATA kfwoGiq9B49gzGmtQCGWpTd0S7Q1hwgqJ6MChVwrSc5c2AvbkOTc0jKugk6/MX2SDKYf9o6mB4el6m4p1QynmiwVHSFCVU/wAGSp
# DATA 6SxtJXnEWwsq4hTqQPZ41FcqsdRT3OSI11KN8pw788StxLQRJDSpWpU/j2xlHORbF+IcwQpIKO921AZZKXHQMjRNwhC6MHxwDpdf
# DATA j/d7O/sNlplq9KOipDI7cRi8zsiClH2KpSHZSqk0uKm+IQiju6czTvDuY3iIaoCkg7uPXTMDXEjt4FKgu9WLQ3ODx5r4nELKaab9
# DATA 8ehGjVz5EtwOOBHJSYJ5xXnIHQtFTr3SzpwSA+WFeNu/h0QqcXz6SqKRfy8+UsDT3lTSsxWO92eOBT7/UsZQ2UL08MqFKoyR8wgQ
# DATA pf8QXHJnQhUmGhL91IhuSYSjx7WVo/Qn1C0WLfVFdNz0A4t5LLTjR7ojYMppDw5byH/Rg0JIlYjO3QPj0CYokNWwGEukaQtsfUHs
# DATA UmH9c8BjVPkqlRzKFqhzQxWGEoJrAOGKchxwMIWSOkDUVfLjRVUFYKSLA77FMjo+5O0O5C8RgKVqlXZjahvz9ioYbKpMcw3ChTSM
# DATA Du7RDoNpRUC1ODxtzO1ANh7IrIa2i1nUlvHCMdnIFadqxsHUGWqlWS/gRFhvjFo/KdnG0mhSY+Hcdwjj9RjwJQVsXoLHQL9raS7D
# DATA jXFbb5tUc7hEwVWcRfJm2ZJbuHgh/wQW7wsMf/3Epe3zT98ssX8S+TR/piywmSIM8QO5oS5+hUWgmRSdoskD0gGj1SujHLvjZW9J
# DATA gh1GawAR6rRN55VjtBVEIgu+K7QU4RkCDtgN3SKApQWY64XFtULgX1IMdympyc+t2XpTY1Gpa/XZJqpdEWUf9OOkR7Tv2yxTlSos
# DATA k4PFpBhASnHN5qNEX+P09hz8kz4ip7dfByzjn2stf5xy44umYdo9AR19CMAuAZiw/rkMHeEJwuRITpDwa6U1v7Y4t1F6xj/WFt5f
# DATA U98frLy9sry88r4jqTB6P4iNg5NjhMJR+CS7Azy9eI6thJXvgZ8sPdiwsU/ysVDSeCgqDYB5o7X0zgNfaQs674d9EI+WVEvLcT4k
# DATA y1itCiO0WKMihu/Rx1KcJmvMUAEGp024WMZ/KnIFgVUAqjxHM52SBQ0g2cUtDKnBzAGLibQQQwIO/EfhrG9m87+vCA3h5c8o4oZ5
# DATA ZVgbFblmD3s5WYaP8ewZOWA3YZODXas2Oti2Cwrm/QWp1X6ZqUMLdFBJFNFfmo2BE9VUwTMKXBFfkQkgV/8/O3Pn7u1bvv7/jZmr
# DATA +P+v5fPaN/TBGzOQH5+Cwfjo1hTo8ZcldTtmAmIqUU5qNVwnkuqd07hThgOCg8O8BmAt2NsniVBLzYUNA/vtBA0C+udhe4ctBQj8
# DATA QnoM3HL4Jup9EZllDWOCk+G7wBoPLgNeAERI/R1drYZcbbbxAXmGY22gysBLAeqqDbh1qk5pbAVv48YxpRvAvMeqxTg8EDZx8I5g
# DATA nk9xdnIyqIu9vkWu/iDJWTkSpuaXl/DERHN+gBPMKhclYURTgLC1AYLY4hpibW2srSzT464YgspUwMmPptYX195bml90z2ACUkcU
# DATA o9WIU5sPljZaaysrG0a2CTmLTa1urmEKD0xEmlFm9dEs1LwBcGDrFCJFWgzJ7tIB1GlS5FCkFCeZFBhaznoRSWrPU3kBnTnAWy5J
# DATA BLS2t6vu7AA5H8EL8dT9uR+0llfead37YIOqtMLmtdqWU0gN+nsw1olkxxmomQaCQgxFQrMHvc0jEx4Dq2IVwyeTfdBEnpDmDsbh
# DATA mJ9JKpLdQ8mlSoxO6JjcflwSMlSR4LjG+PzGFNdApSaA25Xlgiij+MjtJthw8qiShwsuH42YLTM+LWoTK52gaGfEhQPqU1nMVSOU
# DATA /sE8lKWwscqD7BESCC0TDaXQmJikPpJDi2edceTxiAn63ZRovkl0k87u884aoKa5YrfXYc6RouaVVAqqX17OTQj7RIsIRoDiP+XA
# DATA +VsV44ywsRqI5IPI5w/6w7eRHLxoMquApxGNEvnncGYN+kvq1G5nDjG+oUV4oiZKQiR1AkkXKJfEgpKHdfKo1yddnKpgS0pvavQC
# DATA fAmYBSypLqWhQR4EhJoobQgCB7JXExAsmg+NLxQuvMcgXyYaqYDntIYG5CdlqgkjaJ2rqlFxuvdbVi+aW+pBdH2CfBplMAfgVFT9
# DATA vpiRacapImvMWbgtDRlR97UGlMov0jKmOUSnNAxR2H4yM1PdfjK7u/3kjV348u3dpqRMo2djOIPenGlOuZ2QicF2lwNXb5S2nkZt
# DATA M49UEsLoMxPhB+E3/T1rxltVAPHw65AshHOcZR4Kmgpl7qOchvJOyKeVS/G5G/t31T2Gk+YFrmM8PZfS1IZTvQbXy+gF6vE8a6G6
# DATA Jwx9prA9rJQ3VZzdxvBKJ7KF6x4Ve+tJay8AtE6ircyAHe8TTLp4f8ojkQww7vKcoFs3xGW9aa6asnJjtgH0Dc9l8bLJQtegusTP
# DATA HEs6ArX8cJOWIp1F6fvvIVYrM3Xg3OZtOq2ryzxuWzRu9WYwTaMZAnJHKctyT04Oy7rQLSqwmVs2MIfySB4Rp1ONknOGbkSjNFMP
# DATA unz4cyWZwA7IpIiWF+0zB5o+MP6dghsyRtS1MTdD6dpMScAGrtV8/4N8krW8AlOpbEFUtUjZbB4pAlUbyRKOFeZtIrK+UZpVN+Zh
# DATA 6JHvgDm8zOMayuBBpLs+pIwazrOSuE7Inw7YVIWf1qkLCmGqZ3ZmJvAOEwA37jo9M23X4jcpsbZFa8mYy5x+QzHLepiFeoVCDMFx
# DATA gilOaLbgJYcqy1Y9oDMHCY8rYnnoMRJhsCW0fcWpHmBE+CE2ZE1Rl1WvumRv9+kt5QzY+c4BkIIjD1lOlkpZDMTCjF8hfIBHpzB9
# DATA 8XSQPRdzpmKqokBGTsVVKOVFOidk0ejKpSNyvNcIXlCcKaVAMrbx0q+JDGinm9Hh97udsHr1/bWVB8sfKJ2qo2xd/MH8cq6yNYVQ
# DATA oEUx5JPpLJl1n7Hq5zEoFxuPpwQn+syfKjN5NYYrUmGX+rKTYJT9fs0dDh4PAA6oZ5wEulmoCDAiEI4MmW92O74flMWljGp1tyNx
# DATA /Wm6bBF1l/kAJGcrjPMYmiBQORyxtAOB3ygjcF694WCXdvDo9Q+qrx9WX+9svP5u/fX79dfX/yFi177a3iHv8SRGNMkrgc8hmDIL
# DATA f3FV7CUR6Yja6GS4W/0WRqNiz8GpQtw8lAwibVKeR+luCRqTUFrXWp8u0RSiyrnV1cUHCz4pZjpY6eFGjSq3tO47wGeMfyQQ1Gwb
# DATA UrjiWjmNebS0ZwffjIuWDCdwDJNExD08MuVTmMXEOO+cQrdKsTK1LDKHmAYnkxMKA/x6R0oWCN5y+Kzwq/yhscVZHiGlNLF6R+5u
# DATA xuJzSZzdOYejRmXzwdx7MAxz95YXo0wWrNqSnppRpq+1BXsVKLo3vx8Qpn0xR8OBghWhoCd3liHKpi0QSOQ3iJgZ/FzAb9BzQqmt
# DATA t5bW1xbfKatCFNZGZhRLgVE0J4CTo502HzTs8gXqw1FsuUY5bn3S7X6oBJrU+1X3fa+LqJ5qqHLwtFF2nw7QaKYBJ7/HHAxML2oM
# DATA B9VvuyRsD/yLxuQhOb2VHxLP3rrJBxb9xFYdHxuA1NaRR1AA5ofQ9VvKEfCwbFaf0xpw0pOTDA4yZpsFPUIVP8ioEdGg1LwuoPSl
# DATA 7y9+QLci9jw34/wQ8tgdHWUUdG8RrJ6Fi0L0Am4TbvkE6GFKR+Ub3WRPC5ALvmPuqmsevcpARVuAuj43v7G4ULLa0KQ9GJ7YknIR
# DATA 2ykW9QUcf4BHJQbTylnzclcBQqXPsY5Bi0+vW5zHRB2/x1UA6OOTnXsZVHCqRs7cWdGcUfKyqp+BVHsi5nAWQounqkvq0I9aZayK
# DATA cieqm7W9g/7DcnRdKTW26ndvo76IHtJPBWsGAJL027duGugwrhLFT6k8R5tAIC6uKoHeSbE6y8xK7/CRxxLjaVsP8DtrvNGNhM0a
# DATA VMSW9Xozji/9oIxjYfYgSxrvdfOGJLghhRImT7Q9XWSLytp1MvernG1I8DkAdeGkOxUIdLFSWGfz/4Ls0z4dMVoq0WYNmTOei4Db
# DATA /XA7uV5+q959gsax7eRG/FZZIGFaTQs9pnk9hgcb+HDtevxNN2s1Gmtq9+N6WOdjOCtzn2dIJ4C10HlGfOWZSHnPTGDkM8RYegtC
# DATA QJ/hlolKMoxZfpZA8uVnnYSgA7AzgB1JNS9ljLJaYvzwzabl8UYpurevbUdRHHwVGo4KESoBtOuN0u16ZoCSx1P5HX9NpQTJ1ILh
# DATA YghFpI/ajPJTbj+hP9E3vCXcPcAXmA3QBuQ1/YwwIxtwtaKQXvhEb61F3m/wj/ap57oq1ibUVDEoso0rFX75rd5hXAZoon1Y4j8m
# DATA VSIQyla90WTieggE0B08g4ns7cRIY9vriEkziLZnrbLtTdWvIZI6oLCta8Cz3tp+6BAnXF9fBPXBxrPVufX191fWFp5Rupdnsm22
# DATA 3oJ98xk8sLD4YGNpbvkZJHHha3ObG++urC39wxymRYr9QqUy3Zl464cA6HLUvBFF43VgtFCxtZ1srzevvwW1jhJlnn0zjiqZwkFe
# DATA M7Yfdk+/Z3XShoDK+v0wcmkgr/wywvLA6035C2XcAJyp65ByBocumf5uvXmjzt8AjCo1ht/Nb/2T2YfbW1sz1bea17dK1Wn497vV
# DATA /6qsRan3FKQXID2B1y8GWBMwj/4F64meRAWpfRHjI4YRym3ApMzbtJhu3Syxj6NzAxRIkDI+T2TVAt2CHBdLkrMz4ajvNii1Ccm9
# DATA BpE1Xa2wdVR3rKlEzxHGaie3ihrC8Ik86Gqp1ckPjsLqK2fuHbJuGN9AyBHVWLykvp/J4fYAEXuHLe2I0hI/lbKxwK+xERz08kP0
# DATA Pi4t0yuEQV/BdkLgBrA1bDB6T7CTAPxsDxl4HuDc9izTO+R17slR2UR7ssgDPq4P5uYx5dTaIjg5LG2srH3AeYGHQ1D/T2vUm6pu
# DATA rm8/y8RGAzqf9n4jbermFDOKry0uL86tL+poT2XWE6eVslE8RSoRE+x0tT2QSk4eokvtNNU4/dRUfDatPIOmeS7e0m4dLXLdaDz1
# DATA vfTPLCd4xilLGk8j8H2HfQjVIujAgQEpiI/66Kgj1d8gibaCmduh3Oq8GAjrKJBDNmC4FgVidKNNoMLq3J7kxTZTYJ8jIDk2vWk5
# DATA for3Tlk7eVgpM1AIA907ZNtOuqkTqFxnmQhC38WTBI+Yeq5x+4PH0SpunphoAmnkXTQTLNgmKmsb1rl1EfVyEoqBpUB9pGIE1aO9
# DATA R0otQ8llr1Z4QrZ+8RXxyPzRdgd4uvoH+WR7z4vWHLh1dgbtXbS1QIAflkepNVMPgc5ap6Z2npyk45LXAfuCXuhO2JdcE4aknmTx
# DATA pp4xE7ZAFB4VZ1Bgy6W/8VswPHbJIzrx3uLaOkgNWvk2oHP38ARYN+h9jhFRVcpToOeYycugJAFsHL6EdDp7+43b37p19/YbbMnA
# DATA q7ATUZGTtEXGjpt0owQaqBjWQfk2qJ0OSMuH5ZqwWcedpp5rsQkfu4I+3aQJH2QACovGTwKEaTkjdu4dZxUTrrRC1S00DGDC3NBU
# DATA JfK/tXodRP4w0RRfvHZdMuBUhgyreFKMRamolCZ+vrm5tCCvknhBXwuurL/fXFzfyG4XwNGeHNtuKC0VMQ8Okon6JUluNRRwfYT3
# DATA mzhABJzApizcbfjtmsigz3m6p+IK8c0H63NvQyrKuY13I6dFxeya6uGUVTPt1WfGTFOSGSwLmpWvkfbYR8Myz2cDYllEoouqkJrK
# DATA t2RaFenvWzNNT+nHwaJklrPTg+s3YubrYO1q8VGKxOoQxhd6OoPbFWNiMnyWrU/Sihqnb1YIBeohXJXrD02tDTxC7CLC59O7t8+U
# DATA pkE0DOkuKUUAweRyHiALQFbYCD+NetdbN3OJ6P7S+vrSg3fUAMiujFoKxHwFZ+oaQChKcRr+F5JgsddtRblf15L9NkgeJI11enso
# DATA +sUB37FsugccL1G61rn6Mw/FWxWENFW2F26cymMgM2RJfYmNICguxhoZfEsBDqJ7IIVqm5lD5xVCHRNHduAkgglYjh5BYBeA8kPT
# DATA txwXQe0duUWvsyqKvmHyJi6xtxtUrpStJUBPCnPmPE54QclIBJpIrl8pB2xkMUVL1wqUtBu3aqzayOugF5+t32zGTUvTo5chzB7o
# DATA SFEiBv9wG+KRAeGE2cQG8LGerlLcq1sYJwD3kVWdTYW8F2wvA9wqtlRDmqHoTYfeparW/ZXNBxtY8dvLS/MbgWRoUrxnuKPZU3ov
# DATA VWuI0t2tRSECWxWoISG9u+0lrfNTZCVQz3gRV5D49NVZLkWfdnIRhFnpdQiOQJws62TOHTfvk0ydJAxXhYAPEQ6t/DxLA74i4G63
# DATA 05KNlDaGzsnhcVJW9ug4E9VCArbLIzBfUUkAR3wkbMxVXCozfyG9gXLrVOgWPhauB0iRBrxNeqiYsDFudQCMBL+UqvfI9G51jaMr
# DATA Qv0iRxCOiKWX7NHBW6TjSDUKwTuwarDLiGfC9pFcI1haF463ONZFiHRN5MV0SQI2KhJ87k9tKnWkwRZIQ2VUGD/CEkHyX9cYGqBK
# DATA BB83+CKtGbukAY9UZgnqUEAAKSDBok5+eCoCoyW5WBogBMBFzLMD5FinOu8p8ELa1N5UdIcxnaD6GiJ2DG+rXdAssK+Q1gFlipg6
# DATA 8UD2xpmThsARNZVseiEBU2Frcl0BRmXiMoz0aIO95gpm6pqMOOwDXVtuzBPXpGGgq/xOwxWAwBow8+27GrN839gURDfKOMaQeqJC
# DATA Lln4L7jnR834L0huUikb0jKS9tEkjVRdx2S3QIPZG7Za0ISDXbYt2xHLcLGWTXb6EXPEMW/Y5xxdHYlcVFfaEd46R9hl+vueVRgA
# DATA 8Uu7U6oJZ1jyypN3vfgEE7LO+tJOus1k0G74rfYt7pJP3vN276nQLoGeRSEAvbQ5wkkM/yVtN+engLWq1oThJxzCe7Cy0Vp6AAfx
# DATA ZfQGM1UrNRGXvBXJ7wBMR+oJMyzo0CUEo9SU6AZgn4dHx4tp3Dl0pg9lnFIHTBpYppyUD0BujNgleDop+0BJTYvS3/ohWzAkUQ4o
# DATA cVq/cSzBQBmKuEgf9m7exvQj+Hgx162wusMf1MzVBgpMqIr6R1Pjh7mEB1+G4lVPgNew/FkQOnbcEPUitXwRDV2TL0t6qRsgTy9y
# DATA tnZAiSOsYmPH7xoT4rBjARbhOTL5Th74QbC4YnODRW+BuE4hXeEZklmCMt04IApzhDE76dIBTAU88gHPij8Clah+1w4kmEHF4xs3
# DATA ZzLiVPAdiXujGhsqflJ8MRpAoQCUsba5uuFwJt1k6hmUwrDjIEHVdTsQKdxOLGATHnTFTmog3dXnDrKH7aFqJvIAxkcHSIabpgOm
# DATA HOPisQSn8JyfWdtVOrxamCjYS4/S3JN0xkQAhOzBJgRUGLd3GBMnyGHUTdKZWowzK5grT65bXUAHgXub6x+k/D9PQ4FU7D2c7mYN
# DATA ES8hev8I3DvtFcj9jkOTESplgf5kuXRmd8RydWafTvZRthd9i50NeTqYM2ta0pvcuDubCVXVwcXqfKFQlqwjB8jsewOwSRbY27M5
# DATA PDGcIKeCrpESwh5/7ihIFP3HLYgZI9wyB2op1REMIVTtJHaBFTJpgaEZiuuwzYuIdWQ/ViGoqnV/6Z01cjGh7iytOTwhcw3gz4wV
# DATA wLdeKf2LN3nhnXP04rHUgaEY7oz4nPTe28jZe4MvG5ZJG7f+me3VNbbI4TEIVf/ojk2wYbkFeLvWd3J2rbHmv/iOoR3ZfPmLNwoM
# DATA qOMwezMPdZv1WJNbN8K20deZUbFjEa0x8fVu7poMRGx7+TUyKTZDlcJYjLlIhaJTqxLMG4IBWgCGNjTHniNlh7WQ8J4GMTSqLS5Q
# DATA 3xD0pfvtJ6gEQxrAB3z1HL10D5U/pJTLrE9A6nBXMWJfRaRTzJTVHUj9eKHXiRSjhUsoOuj9xNEuOY4eIWIrT4hV5RDeCMEMjotr
# DATA Gy0dQSTyUiMd6jQVdvfUO0tBUT3wIDgEysmn2nx66+7ZtjwYiuoag4QzlrjTYS/QRAVDIUCtKyzgJDuywoQCwqWfCMdizRNvYt6m
# DATA HNdHHDDT21iRsyMb/VMgBqgfEaaXJYI6l9E90FNLqZi2ckEqjf0CW6Ctk+gnkkhGM0uOziMkFBPwZ60XzG0jbojFFkSaut12IUsJ
# DATA s4AtfQxqCqoT/I4DAklmhCEtGrV2G/bwmZ1Lw31bU2iJGnH42HfJoqsefSO/qjEwbWmG5JBLkXgvJPle+jniQuJbaPPQYthFeDI7
# DATA RgUiXHXaeAZs3QIXWdO3dPpV3nGVqpJwbdAnNGrmzCb5Q0jBPJdZ5dKatJUL+nszvBN6stF1TvoSlglO0aEABwgi1hrWmwuL7z3Y
# DATA XF6mOygXqPXH+ab0z5AI8cbszExYBs9Z1vMr91eXFzdo53eXdjF6MNAySp4wmdLHjKOaTMLp7dpMMExOEiDPMAGjh0iFy8N3JYJM
# DATA JFjRel9ZXZT1HhQ4hDNZoB7NAB5QgTXmWFtOUvrMXLV6GPsncNDKABkh3eDdGT9xDeUDaLF2U/rJ6np3/aSB11M6dxGn3ELcoWlT
# DATA UsPGCGNvLxF0dPewgk1ompV0J7YyJhE4T1DphjWmCQ7xeTogBpX4VGAAesA7GFqIcGYPB/3HCSYnFq0FQs8gBQy7B6e1MLfMUodk
# DATA HvizbxaysmQLbg55BCwxMFzW1Ndz3UicVSSw9eKdUkCLjNp8tWwaFqHG+XVSl8mK6O5O6TxOJ4OBRB7iO8YsOGaIaJxVbFCXfP26
# DATA 5LyM2o+g8+TmUNcviWu5ONfoJhm3G3kwfZDVuGbwkA/CZslYPChnttlvR517MNmUHyrHBublFLWxnZkSOYKhGaK7u6GgXLpOcaIC
# DATA d8Cu0srR2rfhCg4oAZZX0iDkDmCOD5KDA3ojILcERXcfYdu008PZhtrKhCmFY8PChXX/wb04VysWFNhVHjKsGEStpZUMLZM7frm7
# DATA mzPMDtUFGpU+3chcPiGfASqrUrreCge4mqrGbrHUv0znS2dD01p65euQPnvznRa58lesk7iJpSBHk0rm0XxyrXOG2mUUew0bskfp
# DATA ch0NxYX0mRNa2vMamNm4UeiCE3VAOzbxrKM7j5ptn2EXqwrdJx4svr+45lUEmKWAvKcwdUnQ+BE4sGK6ZeDHyckuZDTqkWMXxvWp
# DATA GEUM0UKtA44KmLBK4OVFoDapUHQbqMvmeIKuoPEoFcxCvTgPE2J3YLq20AXKQrmM61W6IqU3M0PAL47slY/wVfDMkFFujtJde77y
# DATA gSmkSFeur0bb7vuzCusJ92kiRXymJPL1qN+zVN0plXzYAaaSqYYfqbP/elTztlb+L0UFX0jGvUyF/AjnJQw4dx4aSw2fS8CXpXy3
# DATA 9O6TaNx9vXXWjn5hv7NC2OQ5Ouve0W4/pJmXsNI8uHATicQIQIXLSPbH1HPjfduEENKujyC5+FIU59QK0Z6PJuFLVpy3wjZ6S63J
# DATA VLZXL6iOI02TUbHLkHU7zHxFrU6tcXclcgND0m9YIx3evzlKzc8abYEIgE+/xOM4XNQ8IYLY91buOfukjUNAQczggfr2SuttWOBS
# DATA HlJ2nBlPEigAQEnWPrBLIML2HLi8aeI9HSfJ5HCYGuv8765PNweDRXym53auiPPfmMQ9nNvnE0jNhXm5PsKfjgdDxrlIpQRs5MBM
# DATA FFI8s3IbBABsX1WFpXu6cl14kyIKGxhVWCTkZ6TGmmhZ1NX0PbTXfjtLVW1ABowpkegn42nyTO8YmIAt5gV6gYSRkLQ7NL8eLhzN
# DATA c6xo3b32nkpMY6bpqf56VpfENk9VgWc6xANekXvhBXy2fXRNhwBktyOUVdramFIdAq8XfRQK1huP5eqjFiYekEDHsvBBNE5TxjqW
# DATA TXA8cxzshQr05BhW+Y2Gmb0JHZ1skIZA7cSmUlE2KBToO6NORhNX/1rpHmuVsT5OsUu4+IcACQ/HLcq41IYUMIgbf8xZYkyepdrU
# DATA SO2spmcZ0EaYrpSKRj2lyEALu1RcNht8Rdz5XwwzdnKsYVa5OubqxDxzkF4XcijyTqpazelgivFdc4IBaK99OZLw1mVZMRXAY5gb
# DATA 28bBr4stZ9Kzv1xxCYWnfSyCFmwOMIWv35/bmH83usgsS2IlnOR/g7R6qWypf6RMqZhO7+ecQjAaMakjj2tFTJ6jRD3P7Jov5IWL
# DATA ztT5ZGY7STv95KciikcW72fP8fI/WGl0fIfN0el08v0LwpYBN9EIhsTZOYqCrT7LEJcnMOzkaqNeqRH8NUJJk6MHY8hgEGGJNOyd
# DATA 0sNTjjE9Bvi3Ya20CoOAgcSlVVK0TB91h3jIDpQqygaMTu1X6HwDdUA86zHmNdOKzk6vvXfUh5iYHVRhDvu8v+yotOgTmewz7PEt
# DATA G8K+uBrUWg4jTV8T86IU+bNvs9TMOBxmUyoUXp/B077MZGwqadnUZdJzipZJcc2TQgH46x+sbyzeh1jg+e9jxhTl2QQHwdXNjSiv
# DATA p8G8qdYamKedZ9VdBqBspic9I/0bd/JqovEflbHV2qZUwlY59QYVVhOp92Tg/IA3LxH6ZP4hhSQoPE4pxfthL4FB2HPBf1Iqpcyn
# DATA dQ6Yo96TdcJfLNs5Lmsb+5wSce9+78kS6Bucm/QS8Sp+VaUHIGCA1pBeTWzlDGoD0dojK853cYHd4IijwcFHsNOR9Z6cgM6ZI0H0
# DATA i3HgHURvkdNp+U7KJhkoW8NHQdvLFHMvbeEhkfyh5XBa0djOO8DsENBiEihGVJ0p86qzCBmRABJPqlgyWAIVwhDz3nrY75y6uBr0
# DATA kD5xBuwRAF7SUriCZXwq6yEGUwTUFIbQrCIghsqIqQAVA0rKQAEOxGKFIBYJbSEqWvVy92hvqCRuNGZhv31/U3rdvJ2Eev+YDNMs
# DATA YlAZzpDv0+Rl0Z8dGJ9PVDYcgBHPGLehCPJ8yBRNsAIomgK2cEvQAqg10lvBR7BBiRkiAf65R4DEdPKhGuJsyy7te0R5t2duoYCl
# DATA zFvR2ytr95YWAFA4Oiug4lWnC5WNFH003wGsBPYqwjusZsZ8sSxHRPn2cNOwm4hpxuMmvnDhENkC9XM6ggQFH0gxi0puDu2fzvSz
# DATA zWuN1mJj0WyF9cpsXm5L97qZDVXojBnt4TebCt5pOh8XnPET8XR489VFkGWPKVVP6Of8bWbyYWSCk2je8VvDoeQXrN1xR+Yo2Ilo
# DATA PxB5XLBlgEJy0aYdEEfWFGYxoRYmcExz7q1mLolJeYwtrcM8Hd62MWgfJbuAv7uImxvHCor6Td4GygAdHDDH3tCo5mZAV9rDg7l+
# DATA hlSWLkjupRGz4HxaCIg8e7TvEOyn15Y41x3DEmGxZIUIR+MzFLzQb6ALBOGdUFy84JKtgQcGqRfOvu4lGyJMaukFiZMW33R7h+Mp
# DATA /zapEuCA/oaIEmcsgOFgQsNeBW0aTi3x/9igLdWWJovRTqyQumTa1SxO9jcn2hsyiZzFwivy/msgb1eN+zURtk3TKdvMZdBxtkzt
# DATA HA5uO4cDNN29DaiaC/7h4JWqRZ0GfZs9eLQCCJeT7VvK+p7bsE/lqZFMnybQJfnzaI1Fp98CeRDh4Zwzpn0feUL4AVarKMccnqa0
# DATA 1zw+pREBrVc0VB+RsHU9jAXovRyydvr36Wd5dNiyYAqug+v8ok3ldnmOxyh53NjKp6FSQLGLTkWpYRhznR6qB4tVQNd3bccEUVTR
# DATA nxZ46mKyIEqw2kN/eEmuiXTUaqEU02pFKuvxICFHDlh/9L02N9g7QRjDVbqjM22hhbQFMtBOqxVbb2J+slZbXikbF0dy3lwlDbgA
# DATA DdMvOJ/1j4fT2mVTWW6Chdk77c5+H5GNGwxyTOKhcZr0kA0IJl0FncJQVBUSJj2rQkuaud1QcZC5D7HyPH4z6z5ExID9NPs+mdny
# DATA q0Bv0OwCSG2ac1/Qe3OeEFxKaYQEs8qz9AefVvonDFWlzbQLQPdsY53x0SXXyc138QmexcF5lt3Mya2E17aGrcZcIUgrJqkCVFRz
# DATA Q2FNHNBUlnmD3mLzBn2FAZNvNDvynWZCvtOoK3T0cL1MQTbOJALv+1VJ8BN9l5GWXzKq+ZWkqNOBdHMhXP2qC1UgK8IUS9iapqy4
# DATA Rg6ratjyC7PXWE6JBn+CLtLPXsfMTQiVnvXSflHx1N9dfa4+V5+rz9Xn6nP1ufpcfa4+V5+rz9Xn6nP1ufpcfa4+V5+rz9Xn6nP1
# DATA ufpcfa4+V5+rz9Xn6nP1ufpcfa4+V5+rT+jz/wAaOe8tAKAPAA==
# END_REMNACUST_HELPERS_V1
REMNACUST_INSTALLER_PAYLOAD_V1
if [[ $EUID == 0 ]]; then
    bash "$directory/installer.sh" "$@"
else
    sudo bash "$directory/installer.sh" "$@"
fi
