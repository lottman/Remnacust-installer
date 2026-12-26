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
HELPER_BUNDLE_SHA256='b784fd4fd9298582af72ebd4582dc304fc37fde80d5ebf1c8cbdee3d8fe91838'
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
# DATA l7GwtdJa6W4tofTwN37/3/vo/04A/x30/16HdFbU/zu/1/9/1/V/P6JaEck4NkkXUw140/K/VDpoeHk5Z4EDbtLBgGukCT7B6Ex9
# DATA BG+r+yvtOc0nBMWNJ+bDOTIMzd/U6Ab1fs3H4eQ3Lw58gZDhka0PnEzJTmE/ZpdX/mcpGUzxCYe7aHWyQ2XJygazWvTk4ACxwBSc
# DATA gdID34oP954933308uj47JO9py/2Do/OPu2gJEG0h2Z09AwyJJ4/Plv01O7zR58cHHJHczbVUobYtLdU//Cy8Sfy5NlHL58/frp3
# DATA dvTJLqjsTs3vAlL79lIjerL/dO+IwlFqxQtekzhPFVXpk2+WKBrNq74LpAS/eXHNaWz0jlVkuXvkyPxVYCX2SU/3NiZ8X/MKJiqI
# DATA uaUVXnkzLxYBS79aaYzBUmEooe8D7Zg35DFo6WlZUkrshlSBCz57qhR9r3Yy+tNarGBbfrb7g7PD3c+otPx6WESDf6IDx28rhZ8K
# DATA mWXIOsNcpq4hVeZGpVusox5UxFDPEP9uWpz0pLlJkxHclqnTbiXeoPquXtuWpvjyAxRRbZrl6vvKvM9QtllLqmxHC4vS1bjWlPmf
# DATA +ofby172A30+Qd6D/1Xjg8aHNeMjvTXHQfsXKPHSVdniTBSvf0YdEjLTzkMDNcntM+PWkXAemSQajr1AzwROEZuhzRx6VCFYnFwr
# DATA 5OHV0otUj2iYAxxUz1Eqx9Q7UqeoEd1WfcDkbrrVmNKdrZodOjhHWQP1pBlK6tjUf4W6/hKse5PJqO4GxbfeTmypbKAKXzoFp3CE
# DATA HR/B5GdzinJD+xTSVBca2UAVmM5th/HYdubT4xjAcQVPqx1TaS0VHRkHbjb+2NTnY80n163q5MWyh/IsmoulEr0DsnxnjPG+685U
# DATA tUJzUMwOh2P98WR7mbJ6aPxTWRL9XlVCmZZVpx/9qCJiGY93j3fjmlZQ9C8G/fho99Ene7HPB/iCmM+rKzd8F2jcRuM+mfUvETtz
# DATA JX1Dgl3G2qrInQftS1iWrZQjSMCRhbee9TNtyOhkDJ0LZV4gQIT0SI5zSs3Dr+pChuCK5D8UP82KAxzVtwsr9FC5gcQWxZLeEvpH
# DATA oyePJYtcHMqSOxvQcssEYCgYpppNL/F62zVQ5/Uu/Y3pmv6tcnWSE1M95TL5Yng5v9wxRN5RyDsLbhZTy8vw/0SgzdkOVDGMYlLm
# DATA qHzONR1cjr+XdE7YKBOg2QvIHpAPWYI5PZYll24uboG3o19zFkJdd4IxOwHuMHMAVdDf77FernWG8mcozjy1FSP1GIq8zrZbkDoZ
# DATA 9WniNVmg6ekLzA4n5PrmfWClA5Xm1x17eW40sk13zpRN0p14WxMllntoK7NpUhV/54ar2VodN9yuFK+emLdO77xX6NA3v7riaFRz
# DATA o8y6a41/ew4rqzM7Of3qvLZ6VYF0a2YLgPVeUwrT4objYbUXGVigHpTs8UpP8a+m8pTeNzpbFrhtVqGURDGpnfqJcOz2ZRb5imhR
# DATA tUYUhsoZEUCyckphY9VApNNzGaLLpzhjfHV1/RNI+I2fqND5E5E4fwiRs6Gpo/dghwF0aVFcM6fEaz0oSrEKC0QCGYstejnsDWDb
# DATA ktyAu/GCRnDVY9533SZmNlw3BSfVZWBZC8Vk55p3ODPraqPEd/AQ4YEh2O+5DiqU524DWqiF0wcyoCCAqdtBGKZawj3omODWIipK
# DATA V8HjRVIpXgPKQNaaWpZMyyYGfPAtnf62sDDOnrfVmSRbxxY549xyTeB5W632aLMxDXssV+nxc4ACCm+v8Y3RNLRfXV2FRN6EX7lI
# DATA yXcwiq34K1oLcwqqUxSKGUyf5YmigMCPV9Gr2+lAaHAhOAUEIU4nUkSN7kEtYDFKar65YxmOhcTt+cxlaU8aiy8gPcHIZRJkm1/6
# DATA 7JiflpSVRqnevPa/pJWH+O4Bt/RMdaWoxShvWjNeUr9SwM5rdLoA+W27vRLagHy5fA7d+i1I5opH25cqgm9LA9Al8l7BJTC2qKZI
# DATA LI2mf0G9R3n2RrE4hpZCdGtYUP/MpXTrSdId/eAD3blZwzbNcVM+fpuHGC49SL/TkGkJr+fDrnu4Ys66UXzeVIFbp6Wq1H/ZyxBG
# DATA EEr9nlBd0Bs1Z7ygOxYr8N2iRDYhv0JH8DU6VYZp0pQNfDXpc0nq1snG9mmFQhgogXwNFqt8gXBkplHhQj8S8V9fVFx1MdMxsKvg
# DATA PjDCSia+WGpbPYTOZApWnrJp0dWL12X9gAy4rY/xP5S+zPce/ZZ2hpPWR3TO+wd1GbtRqTkApQqKgzF9FRUHldzvwfP2wm3mJbZn
# DATA REDNWeZdqGlYFJ2KTdD0kl2wU5tuixqkEdhuLZcEYTYFmYqDwGL9sl4ig/oDy4qrd1G1Y+wB7Oq6eIh5wRAhgzKLlOErTQ7yG9RG
# DATA rfRrX2xp6V5rZXS/GNYr0KMaIw9qbp6WrTzywx8Wv76fBYLajJdQVOFYK2a6EHPxZjj1QI40ELLV887kkYZglunQ8ebMqnU7KlVd
# DATA Ta7qhs41FlF3+1pA5k2rpvLvVqQapwiYr+ApiB64yPxqeHexFNilr+acN+AQs3EHDss7BnXfLMDcSh6gGY53sYKiVWs8mEiiES/m
# DATA OJnu45t6WZ6jBxnfmvInrdD8SR6LeCeQFpqoXQDHIv6pSsuh6H4+cnq/6QMo5C4e3baUTr6rMyEjrQwB76jYwHCjC8wiN1VU4FXt
# DATA tG1FbWUawihs1TY61Lv0sztNdzzK+2o1/FJc0Md0md8RT5RYDrkgCj3c0q0b05c1sRXfVBbn2BR15BVQnsDIln2xzf9LVLvdPjXD
# DATA iP7CP1AKFHqFZmQd9zlZk14I60l63BwDmVWQE83IaVK/XLxcqqfw8/5dWmSttoZqo9q5Lgu2YIW1UD6wf7XIgCAFNkR+aVhywr47
# DATA 1X+Ct2sVEpxBk4ICY80pJO/akT6Fm3D/4LmZWCp7tMQmeh9Tn46qhcTEm2G+q1ArLF8sKHWeNvdeKlwICekddB8l7j6k0DcT+78a
# DATA FKHO2lxpw+QzBVVAFxxwgDiMhq6sSnDqXzek2OCkgNHzuy+a+PquNUVSPI2zRm6bQYtmye2Fqm5Y89gWGlZ4vK2VBrBEXHW97YC2
# DATA 39zKgALTV+Pmxrt4da/bA22yye+Qi9H0dSLyg5qzK7apu6F5Wg65ZAIw539PE79nLrAjW2u/p5NI1ranAHm/3U46GsFrvE7TEZKf
# DATA NldE7AXKO86ELAoXMzYbR6vUtrCAPhn09pRNM7gF0z3UX+7IJmWOpnW3Kq/HG/uZf/hFuy2eLvfMgjpA92SBLlPNNE6y44oKfEvr
# DATA L5WUoB+vrWl2n1Fw3TAAnHfu0V2FcUoZ4O7hKpfOwvqL9wYDwi0y0+wmKnRdLdscbCL1reYGU34ytDSYHECb9+cnA1bkAEoJrhcQ
# DATA sZAuK4W20oQiQlJv0a1YK8XFHDiCCl3Jtba64XqYhdE0SIlu2MNYYxi4BQPWC1kXRzXgIpozF8PkUKRVUb6oeNZ13yZ4e/04lfcW
# DATA o0JGsUYJUxguB2aCkAgz6W9yyw+GX+zUWqrgLZMXZDjd8S5QYzFm/YbGHFtz3K1T+VFAhAzdvs971ojT7YbP20ddtX9z5W4tnTDJ
# DATA be69GaG6aIfipqIm6T0Z/VHZqZl/aXFkmjEaveVPrb29H6C8WDPWT2Dhe89eHH9+c0uJldIv34p3x9xryXN+U/umq3kPXdUv+Brk
# DATA xOvdHTD9RS+GecVwqAyFLGiyp0j5kBmuTIY8cG3pFxvnkgnsoOIPGqZXtfvfhBjdTpCAKSbdvYI2ST0Uhn1Vg+h/W1JVWR+DNm/x
# DATA cHGBhOCxIpjcL9q9wvVR+aZPSbzvDXDtm4TPQWUZd/3vDXO1oRjrHlCDSKhG2lVUgpHgyNb0EuY37zL5toZQ9FhoyVAk4QsfvB5Y
# DATA cP0wJX7BuuuhWjZ+K4UHYApRXPNLB5B2wPXUyEdQa1q5646CAcUaBrc+zFC699Pq/L3344RT77ceOZDy43eUNjDVDCwguVoEA9Ch
# DATA JWtbtu6AitGj6lcF5t67gTJfGsQveCAlC4zUy49qmJCnoNmqByKvygdPIpYliVjcuLsQhuDm/yQpBsXQ268//h/pveX8f6RU/z7+
# DATA /+v4DxH6hxlVqEKowRU3rMlSrzKyxHBrLeuEjAIUEIomHfM+CRswYPq9aW8J9+dw/fcI0p/3VJ6x31zbP8nmGkWHey8OjvZRiXyf
# DATA I90lH0lLwJC94fyiD3fG5MFoMptBpX/gGtjaMjGlr4ptmxaPUa4sE4xX8XNx7NEEEljVqoo/VHRxkcGkzM3tezWVcMrfFKfh7zHy
# DATA TSQdFxmoHjwvZjOUrHnwABHLF/MeWcXtdIeFTdwEm3XLvNcQso6baP/Z7sdUf7CQB6F2pO0TGMdhIpfgn0b0GO3Tn6KEJJ5mH65x
# DATA tKCQ2ZCrKdmuCS76r/aHtaCtXMkb7Jpda7z0H9bY+WsKoRefmupj2/YxswzcMBSBppLcdblSFE4OK3ZfijgVOr3YEj5eXyN+jZYr
# DATA 73vuBBumTV4g+lEKRu6n0qmx6HcwcPW8D24IFkO9EaV3gazzjk44QcfVureQQxzCcXKeuwqi3yn9/pi1afdIVO6j6L1xz/YMk+k5
# DATA O75cW4mWDKKNLL3aw2/IenqCLWixtkHYb1CKPfq4xDXqfBJ0Yg+xVJCVbO3avCEYIhDu5TrKDlzPR72K3uCNU/9AsfBiseXzcy76
# DATA pjMNxShdXLy3S07kksvg+izeFOwpzCNIdSC1lLUmmolbBnu7ihENNhFsZw00V5MYvh/C0ZC3CqPuvp5AH0zyVzTyYy4+SJYbGYBy
# DATA z/g9DBT/iCKU5fuUBs5Gg3Cw6hOs3JsE0Ifw0F8roHdaUVzLVLD0Lg6F1lMmDEIaW8TmyNxMLZ+RX+EX67K+P4NZ2ws6gFaefVXX
# DATA z4XrOXEfTkNvmrxkUngY7PUPSAhuMps+E1G4ENtHUq90fVht0zotwQ26kttvl5lLw4GL7ZKfoO41wTFDIUiyXTTkHktpS2MyYKKn
# DATA 0ikkjSTlIBoI95DeU9dLhg0fO57U0EKKW/1EC1pSkT7a3mlTQsDUqIveRjNqAK3blS/JU2L+lKXsXELcX2033cIbQRSKmTGfpXia
# DATA 43C69w/EUazHkeCM8RsZqDIUdzd7Hg0vh7MwNtOLMC/OjSV5JyhHEj6jp94jug/dSGJHTec96bclTUYD16w+Jp5Zt53rYYZ+V/Lj
# DATA Cb+5Le+Lz1fnolqEZ8K1jEo/5PL1ino1U2cxkcKKtpB5ECJljlp4Uan53Pl0Muf+CWZnmMJv+WdetL2zdW6ojhT3WGwg8/Zti3Hv
# DATA hgKLP+DBw+UEJ2JHDxse1r3Si1LjU8vqvsqyK10cNT8AMTX3hr/zZJniJSLIrrRLsAhAbJDTm9LTrTWgMQ9TFdju7L0Q+A1vi+S2
# DATA 4wkBvDM+4YX2I/CqqpshiJIMxUbod4stnpyEfpqy4344tF3L4ia+YR9pPwydmHSVaESJeiJPXaqUX2t4DdQtJacF0Llu37nytLBs
# DATA i4pmAoeTdvSQMnO4XVW6YQUPKo0+qr5tptIpSlzCkFNA9oDgeVNyMh/p7LeROBunpsok7b2HjEDWNANLpD4QyL0VF9tN70nBkmxM
# DATA /ebACG8BqVzmhfA0MsaOxhQNAnm4GciE4/cW7I3duHirv7djL/12VUnOQ8szFUQgPHR50u3FzFEssTvQm4n0w6AeWnt7eO7Vre7I
# DATA UA2ooOJ3NkH/VmzZ2wDvE8iWySMhukyK8BPSaR+CpsRchLdpyOEVkJBDB7V2fSjrlU53esl1eO3RNAoymxwpopY693NSenLEkf2z
# DATA ym2pxyNiijsT3TXSXkfSPo+M8HDCqGA7nC06HBlvUHtEh4olv9W13/jWGasqKzI8tNWDuWu6IbAFTKk1vopp/b2L8Poq0fsU9BXe
# DATA Q35NacW0YzTXBc8TqfXK84oA7L1udMg7bNmGU4dlcdUkbHq18Qfm2f/zGYdtkYbf4hx31H9Z2eishvZflOHa6Pze/vs12X8/Va+q
# DATA jQdUyqGNvMToqro/CSzQ0IXA3WbvLdRtudX824xfQA97AZX7iwXWYM/2q/Va/PoTkujMYqvmconVYadYhsILjJa+ayzp3p7IzIFJ
# DATA F/PxK7a9wQxeHyWXqEa7HaQoeNpeg2pkFD20siIjCPJ4YcqR/F5RIcO4vMVVBQMF6FEO3ccIP9q8mffjvGReOLsn5fMDD0xhFmkG
# DATA Uhb0YYl6VfmepY/LYqRYPIQXzaqtNSXIUCoCcAZB8LNinvyOPd4mTr77L6jNzbW9TSHvn+Off0Ul7j9/90+Kmcso5P3fqIU9yoOj
# DATA ELit5KHrz71Ev0ILam3+6efUud80P/UeZeZv7twB1xrXHXDpcSpA/us7dsCB0yydvkX6HYd1n27DBEdImhCCCmrInuRv10go0aPg
# DATA FpzSSQilNnDAEA5cqz6PCWpM9NgDXDk86GpIhjfCmROBR9innGaRr9kYobALbJjisOW12WxwbigzHPtR0JOp/yR1dBjOvAf1iztz
# DATA Ad/9PwauUs+dof5rVIUnlKJK7viLyr9/+RdcEx6l3n+NQvRUfh518N/9i6QMVhTQV2TxlshpCKQJgLiZnrKCQMllut4lxEmml/jj
# DATA 5s41/xcqPP9rQnIU5v9nXsuvpSw+laUHpniF6ane/bt/wlZQ3f7Lv1q4XkYZrLDpPAu89pPCuk+rI8K03dnAcyy9tbPcLL/FJb5Z
# DATA hj4y/2L5LQ140wLlbp3/uFYIx7oyJozBLU4sb+Ttt7JKW/fv1Ewm09RKWoxzG3DjPD4Ck5nk/SjKRJDfe58oS58a4SBwDL9E44C/
# DATA qbjFP6s1qvKuFvRcvyc4/lC9YTVpzV7MiHfbsw03xYDxvlsTQvuzd3+HD7/48s9j+of+AJphd7fSrPunvYQrdlUAqFtadQUA4wtc
# DATA OAj/aTxh771rXKm/ifmu/Yo3Kt0h5Gvs/afv/gX/72f3OGsmxdzchek3r01CMg2vcRolhXryfajwlr4Vmn6y5PwXuAAPlH3mD1J4
# DATA HIiiP+Ar8aB0Gfh1gUxvOnkDlejMvHI2n46UnMoSvmNvifeWSCfynIE+ERiG86KE7PsRYuaIf6eE+M/e/T3+/j/f/SoGhH/B7Uf+
# DATA jruAECb+y7tfxh8PZ5/Me8UE7sV2Sm8PkuPKFbkafgUHfuREfuYKDqaY2gcfrH6l+6LIQBv4s1uQREVAI5CYdBWcaX9WFvuChj5E
# DATA 8hrbRYnvFpkx8vpb2aDWW/hRxS7/KzPEv9NDkp4q2gMlxkHJHcGdiXlU0MNYRg1TKcxyT3zR67ToRBXWtLOAM53QZ22BqxeMGr7V
# DATA S/LQiZGFTnnvRnIi4UQRl1nDaXAeiJDmH4OsGF2IlUq4AysLHvY3I4gU8mH8teNhYb01unTbBvMqryRNwSi5HSKoKWzBHi3tDlWX
# DATA f5QCKmKM2DUuvRXxoxGfbveg29RF751gB1KFQYAX/HCq/UHta5NcyQVLA7Vbcev/KIswoK/+nQlohchmeJykOMJHafnzU682Ge/q
# DATA jnCAQOrUPQVy571GIbtbaZiyVFqx6/+LV/3n2MjfkPgA+a4seuKrn4Os/JT50C8LICHxFW+hWZK7ivRloBoxvbFlF4eD6zPNk9VC
# DATA Yz7ODCtUa29X96ligoSoZTxURfc8wfvnOEkh7SDytUWJy7JAJNlDfvw3TrNn7wXHXKDSzqXkutvOrN5zm4t4wWIsRouqqs1j33RW
# DATA /5nlin+JqdMWkUx88et3/+jJDUSj8sDPec+EfhXNA5tK3cuML7NKCjRHBHvSQyz6fKbB6LVWi8Oj+FcqdJkvyOU3PLRuSwhwWoBX
# DATA J8AUFbi/AAaFhoVIYAfgpeLnvzL6/3VcCdhf1Cr3ZXaQ32tq4m0/JyZG/cdwlf436oAm1+m9JucZyWZdyHEn/5wEUVSVJqhZm0Sh
# DATA T6uKM+btybSM5aWXTdmGyjiExZAH0QgGukO4Nc8G7uS6LrR878zTZTtQTkUYi+FieOhESY6oZ6en73H5mMBYOYWo4d8Rc3j3t3TR
# DATA PApqae6vSKPha2lEmIUKjTA4po6L6kx4G3PttEtn6g9Uea4Lxvnqx6v6zF9i138rDPbL/4S/f3nHSbuSTt6S/SoaJqjS0woK5leT
# DATA IuabOT2uYnS1u8/4/6ZjJZ0Mx/qXYpmRS/sVuA3vzZehPLunS1EW5hiyT/Up1/Vf8vf6PBSVFUaQ2IZ95wQlC3bOIXQylzLZhy4Y
# DATA Ig2esjK9modF1B2NJm/EBlgEXNOA0mr7pzYmVUNXO6c3gS/frN3dSPsVIxxHK6iioDPfI5yJuzL+Ld+2f6DbtejqGUGNIiF2gpmj
# DATA 0rm8LYrQEk6xGwifkBImuf3tIFcJnS+N+dbcoZvqY80TOFzrYtwPTxTujke0Ij4b3PM5PNVE31PVUzRKfmx8G7OLhCwWmt0mgYuO
# DATA upLzJOQJtviU9np19YjKsgBffxOksLjUi9mGVin6yS21XpxUUfr591KFDZ8isCOQwCuNdKvUYap08QeO83ACpxDwzd/QyOD6kfq3
# DATA 7u+5FypZJHHl7mGgWiSwvE+BqIWsaGF8CLmJvBMnX0EoxZTHcbfFiRu3lHkqNo4PZ3R1v2sqNcWaKy2oebK9wkYCWMsQlyKNEET1
# DATA WRABIwzynmWnCpB4X8a5cxfjDGWVUnEsHTSqFjAJaY0YZ1mDfvHeotrvREwrCiyivxe3oMzA+S1tjryENd+6icVyyPtcxTsElPcQ
# DATA Tr7eDt4SexNk0RrLI98UNmCKVfG/s/fu3W1lV35g/81PAcmZvrgyAD70qDIoyGFJLBfbEqWQlF1lio0BCVCCiwTQACiJprmWu3t6
# DATA zWTFk2Qef8xjZTJZM//OWtUeO+3Ybfda8wmqvkI+yezXOWefx724pFTlTmKnUyLuPfe8z9777MdvM2Kb54eXEZ99n+G1oOcs9xmy
# DATA BtFq9Tkde/aHyEXuq9vKSho/uGrDIlVn1cLGN/S6adBNwC9/z9rmxCZRGmdeJN//gKtg03bSL9moedWSMf4fhg7bZ1E+dukVHhXb
# DATA qXYaHCVMoR4p1dPJ2NmhTyESiVq/pLowR7v81tvBOOT67RlleThxRj2ZmLeU22c4M+b0xswlUCPSh7i7LEWKeG9YN9OAwppFFGcn
# DATA SUjMc3iGqC0F1c8GhfWYm1o4M/YKayYmqjqVz95A2DQ0oCF7hxYAigh7pTbpRMU95Y2CqEj0fb7Ae5eZ0e75DG40m2/hfrd6TZ9D
# DATA L5vRH8L/D8O/V8L8b5BH+s4f/f++If+/PQj1mfGhhAst58ACRobxPzOJcUBtAvhW91WwN9AplJzBg57LEq4IFEGfcQgcq5767Wg8
# DATA OX/3pG7Dl9B5+wtcnKpHkptUb9MTFLkZecZ/hm7MaJml/sgzGlHNlSM1SwP/OhvR334KOTzInJcForymcwyswsNOt+gu6dJA1nJo
# DATA MAIbA6TaDJVTtqlRBdnOkPTQH3ZsJzKB6dxtNTv9p0ADTKwCcG9cHZAlj1B5VXtiyQPLvI4OOp3IBqinei9HYxCsj1jnAbIzwc6A
# DATA pyjE47yxG4WIHG0UkmbPpCccQEY7Rmzf8DFbnugVYNZNeHd6MYkC4EhTyDm+9F3GJMHx1Q/8Tce5f7Y405B9WYoyF85GFa0Ceov8
# DATA pXiP/Ac05PmpTszIOBvCwuQ9cQ/+b7gs/AfUsEUNkQkQ3VR8t7ZkWh+TTsjAHbmYZb8/dprwiBGiZDfSY6y9W69L7WPOPopuFazP
# DATA /l3odgHXsS//wXeuwD5bqFi4gc27PQKw0F7DciBsXj69yVzyvi5uzrpzH27UXGyD4ByrCWLXDPiYIM1789Zud+vJ00ebdUY6nnfx
# DATA nfOZxYJ/CqDGwBaLoenRqU2+BtKCN+8x3W0H8KvKjvnf6Jb6BcwjXEn53vkb8rH5PeqQ/gHty7gscA39LcxsdCf/+6/+mu3vePv+
# DATA O/ZDJIP9b7/6l5kPBNmVuZarqsy252SR4aOs7fYjwoFyLEi7xvDPGelV5Wftpzg9q6uUoPE13LVQrSuzAQ/oislwE+Yp/A6TgKT7
# DATA 1Xa6VJhQcMMbMS4k2r5RrgP3jqG2IxKu3hnqVJSr7ACekLa3LuXTUNiSVQD3yPEY1eqG6MyExEXyIzXkKxBlP+0+3v6+v5+s7tQW
# DATA 2dn8XlzEvn20tVPydvfpw6D+Qo1rdQKJ246o0he46X6jtyTbyNWmTDsSlvSPqZd+xKfqgw/YwFF4eK4wsH8H+52VO39LQwINzn/D
# DATA RA1dcssHBMeJvL//vfjvmonAj4DSkb0ZFUi/QQ9eeMQub3XVAICnNcJWfl3D/B3WyQNCok7Ouz61438wLosu8h47NZcUKtIuyBtC
# DATA csQYdUjjGVsauPw+n2OwtsDzp92dR0+3H38GZ5V+wfbafAghYfbB9tOPnz5+/PSHAqaqL6FyPqDYMZ0O16ZnZax7Z14dddJE2k4J
# DATA iTho1MwTpg4H3g6PCbKxeNmKhCSpipgopdNMXZXm/pq9BMnV57fiboC7Agmw+Doh6eXiSobw3GppRdPai4jepWYVp5yx+dxbN1wz
# DATA AYzgQG2xR384H0tJXEWo/OgEpEuvZYnhsVcK8VdUmg8UaLvDvgZxj6ILYr2a2k1sWOR0wKx6GfSlGanbm0kX7Y1tgCkCbQLBCguG
# DATA hsAzG0vrMun72IrQMNI6myfKiuacUslFU/ig5PaTaJAzhIOuyxgQgDbhM+JJdMlRsGOV11thwkGvoMOpbqmRLEVVw6uobnimK/cW
# DATA 05y5QHVaQaL5H4FC/i1JgOQ6aNrGz43AGO+SXMt37sYRjpHm2XXSzbTYYTGaBqcmmkMbQoQleFOdjQzWaz+zFGgQRCCxMcX+rCLP
# DATA gVBGVOJ3bI2oAWNCG8Jv2YHamU2Iq5Dr/v9LDobkS0iiN8WSxCJzg3vYQGdY+StDlGaWu+jJfob6gl15aN1SBXO5+wquheYWZ+Np
# DATA kVT4XEd5akthmPs8koHpHT2EezbiXsi9mz8iKxo4zJMpmZ9w0JHxpMeLj39ThApa2EWyP8K0cxdL2pVvIIp9aqzU+HsCl+U342nf
# DATA /oabxOKV+9cunuIvtfLEN3UR4/gdriiIA3/FHvDMIH5GHOHva7SQIIhI3BKK6uAL+ju+MBVdQC3ImFNZ1OvYd4rVM8vUkOHhXsC/
# DATA QBGCSK/45/G09/LUpVHxwIWKlkLwigxOGhQQrxSDFUMBkpDY/XUdVbKSvFsD1ACohTy1Vaei0npz6DxGpk2zP4d0KhDSAyuyX3sx
# DATA h6Sl38V94EJtoEaJnsHXtzqtW/8k02QU02UPUMldl1oZJQilqNaTgK7iCwaswyQBtjyHjNa6bew+0pCO3YqmsuMTMKR2qMoSe4LU
# DATA j/+YTMgmETJlV/l23IC88qB24XObGh4utqgCR5RoEH4wUTf9d2ZyPFogbbMGgNyhnVWOTWAeOXDQpx7YhTraAhNMgCuRhlxFznGD
# DATA JhoU/67oUPD5iHHAdBgeGrok3PEQ4m8yuhyo9wYMDkvgLZR/FyRhD74l2wHOXEZpQZ0mIL16dpQqbzyEbu2vHYRPVg6uPXaJsMAI
# DATA ogseCwTNcU2X7ek4CyVH/m48lZVVKXCqiLbH4DQrHASd2H9O/FdE1t+gSgAIEQu2v6qZXtT4ypf2QtwGTfJbL1kR7zcalt7E9EJ2
# DATA MWh4356zEYdPk8dqAHAJFr6THYF18zxz2kNLIerfvX9DJceFJMe5TyK4OqYS9e9GZcVOjxpz7CrdquTGZDmhqCjdnEL6FML8Mx8u
# DATA +ZhuKAefjRwxGaWoiQxPCIklIVvatdH0yvxF4RlY8wOVNstHhpPdgbPGAby0Ju2gh47O4aSc5n9efzG7RTkcpuSE8GL27by+/+fr
# DATA QHHr63kEgKp8eng8kpKT/gGOQAvAU8eP1gg5kv++fcB0M2UHhQsFyXQryu16pGGFDNUyCRmJmiq8I4T6QM8gRi2JYS/Zq4TzNTIj
# DATA +5aHC6oOmPQFOkOkI7vIOJ6aK8FH8rep6cLUFOd08kMEEaXmmEMFdU/4+4Tb1IikVJlQroK4xgVpg6kqH7GAev5t6yfUok2DDeQA
# DATA 7hc8vAxUNDSPBpUQf+Tx3tE5MmeeTlx26mL56d+haIQ6EpRzfkli8K9Q4iVR93ekLPklP/kFysT/QB43vwCq9K/g6d+T6ARRO4ir
# DATA wxRkXV/FiWrhVZwDjkgtat989S+yYkhFmzQWYaEaNaVcjG4bLFhZ84ZjIMjGO04rao8kPJZ7ElZuM2Sp3c95naIsVbGKnwQyy8ap
# DATA e7rKfWjrgDCArT42yo9HGe1bkhaUmqDmozRq+Ffx+ZcIuVPW2wbmBau9+wC0d4UNUDqBS70i0HuTH7Y/NHFMdj2EerT1XCdWbSk9
# DATA K1bbIaKYaWj0msDz0MuDrkMNl1PGpXM8E09eKsFiBH4owekEf1t2M4qB9myd+/yXB0687/Ya2Sxch/BeSx8Y3V0grAlTYXQ8mmTm
# DATA YAweG0jgRn43hj0S4YfT8Yj0OjyjcPudc075WUKuLwjWkXnCawp8bid+31xDcUnIo1FpEA2xkyu5MWzqHoXTb15kyjmGlpIkj2hZ
# DATA uS9468CuuNxSB36gVrW7ijraCDHD3RcNPrWbyD1ChcwJdbfTQPmT+PJbtT1wXgfb7rxmdh2ept4ZWGghrwcYZF8PJHx2NHiDnVqX
# DATA SxnnxGLr7QRhhSGHbpw55tgYWYejoi6QPnA6fEkowh3/eNGCKFuQDU/ldW8ouhb6MiXGj4yXOrHfXD1g2F9zlSu6FvL1yd4FoUXT
# DATA 1eR9z3NBStIZdaN1NV1AM21et0sfXtMtf/EWLZbR5Zt9r/wBhVZgteaQomWLeoUEXVAw7UOL+Mv0w2HoZnKQGCoSGOaPYdc3KZTa
# DATA 6fnkMQmAAngpj+BwBCHRrhJ3ghoSpKHOFDZ3nDUkZZzppaE46LGIx1EmnQdDmikZCI6x1vHcG6hjuQq18L3mxCWijkXNWMVrMruV
# DATA uYASA5kJTg2D6WR8Ij6N9AwWoEneHGfiJOvBy2oNoontSGB37kuae6NcA5BDpTFEAw9kccL6BeXHf0/u57uGTFKBg6BNIp0x+dVh
# DATA DDxWTW8PrOKTMB1tkEoJFTcAhUYVbxzyMMaeFkxpFfFTBYph2tk3fuuH4/FJXSMeyt886N05r4IlHJI2zsw2bhUSaoh4t2umefqs
# DATA Tc5IIM8MJvhHnbeRtkibAHtrk/Y/4NfhPp9KF9p2MG7AMxnx7FLJGthJJIYiQONPhzhrqCvvDdnWH4diYCDNEO+PThbKAE7OqfyJ
# DATA kISmtN0Cy3UW969eUgElL23N3+JhYFcKGje5e4cl8ihzcomfTmIckc8BTqfVGwzQ0So2PBmdsG+CaqBTVfd0ALzSPECfEJJR9W9k
# DATA KvJ7OCKoW/2IXS6BU0wHb8AWIGjjt+Tbk/F4ctgDkHJVH+qvQUnHs+gZba3u2ok77MBXN29cKkrQg9WDti0rwUOFTKfOCYC9QnJN
# DATA NRaQG53qhpn/Ay5ooRZIX8TsJcu2hdc4UldDKdRg+5Ai6JPCVzKEf/gXzpXKrYt3NyA/gETXKUWb+8RannCikT4bUYeI/cn4rA+q
# DATA FUInzV4eISHIK7qG/ZJBu0iHj7hQFuzt92QC/tva3uPdgkHBUoM9wRpgxJJZwVjqDE9ma1aeEveFnRHMtAC+nz2yx+HNoN87gS/f
# DATA bQZ+xn5FaLn4S7yl4zU+HL9xmrJd8s1l2OddePfERFfYftrx173zZMfnHaa8dD6oXUI6UgNfPO7/naz7XzBYFI34k729Z7sIhYN/
# DATA NGn8vyTLG8GcaBvNFwGijtkcaPz/JTlZ/dzGEhVPXgEEH4614vJWW13UlvxCbFS/K1vbX8R2qC+++puw22SnI1Kp6Bn+rFuyajc2
# DATA /wj1AIkd8oyz6N25c1tEgLfT3nmyEU2rWRbXvxc0tcWFpbUPXXMGkNntxE7hRmYzhVoHWrKwtFkzaos+McPY3Xz88e7e5sbjLu24
# DATA 7rOnO3tGWpMqdTf4jCVarMedNvPuHui8H96rYNzmrBnZLRjOJ7DoO1LESGneGS3taHykyUU1bLvasQhaUOZECsnHPDrepmT7d28y
# DATA pJVA+dvt4IbbZ5chDgZVR9at29Xch/4tG3vB8Wvj2VbDO1kIDCRIQV/UPoUmI+cyhw0kzmW+l0hqa+CMlO0put3jIKqaiLj/bv5S
# DATA lV4694S/EzQn5ZxgKeFvNXUVSsj0dTfgATJAf3fg0D5cudIAXP/hwyp9TFJ5G3MNQb1Ttsgs8GMSN8aUTxLJat4dKeFGgrWyL01I
# DATA RlQ2dIojDoX0sLy5wqvS7lbvBA4aWOR95S55bgBtspXywRif4GTUrS+H567hRs9yrSA5OqeNCv5g1rc+OZVLQRSZcypRE6ArfT6l
# DATA FBr7GYwdDDVX60vUmp5lXKtHPMy4LllJ9mhBwiUlcz+eACbTl9dL5qRsgEoC4AXyp2U//uLAm4zyTlkxa7Gc8b84JLS0oafUp6lV
# DATA A09dFD3+W/K+/AJt07+i4hxGzg5jxt8GkXR/R5/ycxFcv5CHv7HQcjwlwZULHpINBF/yMmVmFtw9rWNnw7+zWOHcE9tTIejxFP0/
# DATA FHX+V3pq2DeZcOScsz77BykWgMQecoc4zz5+wM6FcuKaHoDwglz3/D0mrgfXeboWg+EGfZU5nmmmE0HA7Zw0MXTr5wgAAjA3mkai
# DATA Ym19w8lg6uAJ/Bfd/3n7t91d3de6sEYZ0k5eUvpLvE3Zn6xgaYNKDH5MXiH0OITFiDaA0GJ5INIt/pFfKmzzkguyL1jU09ew9G1E
# DATA Jw8SCcYJu6FIXC7qBq6HC8RMNqI53wTQHXotK8ncxKksqGJ4nBrDjU5Yd0paw2LexARB1aQswio+lhXIAkNl3LJS2fkduIwMJ1Fv
# DATA oIslvSnqkQH7x08/oo51oqpZYNzAjnX8ncB+DRDufEQWGbky+FzhRpqyS2qpWGagFbqwnffYsjltWTKxrXbxNDBKSivtq6LhWAUl
# DATA FBZqoJWGsuKWQ+bHMp3hQyzGVtLAhr0vmFai201aBOxU5pIhQio3AYRxmybJ2lssQ+enyX4w5QD3PJpF1w2uV67hhZZNt9EshlSj
# DATA 1lWE4BhMDK/qBmLC9r4RymiNEutpuFYWwIUdqLtMZzu+PtFMd7pKGh0eSdvtxGuFIUgpBKr30H1J3oaEJgzoAACeINl/IJEA541i
# DATA q4cPc0W+TwlXRc6eig5qdOE8MxYF64zom8ephGce529sCmD0amU32Mw254kFOiGYtAt7ZPl1b7oMAcYO730ZBIWsemDS/2W1KlYI
# DATA YKD2n3Pcyd9yMKhFpSl01wPdJEhP/0arbVhY+hXdubQc9gvjcgz//ZcaHpLm2NgxLtgXsy2OmKhxYt9L5rLuTMJpP4Ig6RmGR5j5
# DATA bxdODbF344cpFwsFo4pGtxOIUe137XbZl01QvqDl/irBYJgt0gZQSX2XDdWVDemNOdovKwd6uIntdFnepcT2Lhsj4q6pvXmgci5j
# DATA tJCaKK/ieELt0P3zUrCbgXb5+T9QIyJNOqgpeWBxmsSL1youzQ6SebUhj+F31rsXL8zu5T5XeBC4BWMNxA50SakC7jZeOHnFyK9/
# DATA E/qiUeTj35Cq93cYoGGuNb8pDRGTI73Onmi+u61EARTMtZdK8+25OwWL6Pe+paIHySr21xhGzLOY2nnLg+3UNb5viZn11FHpNZJ1
# DATA DpwxC8zKZN5XQOaO01AKSbux97Nd6YG/xT2L8hMarEujo7b6owFaiUjsKd/vomK0H0qzeeQvyii51Es+C1eKtLWBP2RD+7m3V/BG
# DATA iyxAIkbS2ytEO/RWTvqlvVyhx+q4SOZYK5zBlMZvi+22IkRT4Q2KKiSx3o9g1XWFkkgfMhk9ww1K3yEfCEqwlR82li+EYun9BZ4T
# DATA jZqSWobHVxbgClZtR7ufChBc4KhqUiv892xBC3QSBFFNSAmxpuN3VVj3rwU73wexiwxOzrCUGHlqwOEbIwTQ555+FkuKR4tbwWBv
# DATA cG3GkUJJmMELqie6nwQh9XFgxlX8U6jpIGtLYffe3VmFpHjZ0vSXu5eYg6kFpzo767fQE2XBTUVdqJQrFPpuWrSLSEmt9BrpZfPN
# DATA yL7GY4EDcPJ/78u+g91YtNFsraL0KNewXEPB4jtbm0Stnj+4XVcvq95SImGWuQPSeht8SFKNeeNopAw8nci+16i8OL4zSsFKBLoU
# DATA ktlM3xt2FC1Ob8vRCHUzoO3vbW1/2t3eeLLZ/WRj95M8jsBIbFOP2hPWXKKcX9HJ4GXv6PxKM2kMTN350aQAqCO2nCY1XOqhFWq5
# DATA Qw3p2LUmZ1GccBRxBZyFIq7CyIcvgkvdOrIJwSgQVvLV/2CjUNHQ6BW3GvVfkCiilehGsx6GY0guR1Lm/5qE47/S3gwli+lpJK0N
# DATA 0DNipu21i0zn/zitm8Dow4B3HzJXFgVtxVayaynRzgSppra9c3yrqvKtEtthzZQRIUo8awQkJqEYpYs9bdvF1xgvOYG49mbmzFEl
# DATA AdA5Ptq3JQ/0TOHeM9PFPsJ5rIxiBrxYG0VSZsC+mXs3OYquyajcxMrV4iFMVY80l2XBu1Q7CC7Lg/nRMtW6jBW1+ssrK4n6PbLt
# DATA 2ij0NB9qlDZqy2NYrJt2sYCzLkJadw/PSHonyLDVtQ/XX4yuoNhKxJmSdxknUpWsUexzRRQoGWEKL4Te8YEr7WNwHRJtFtPlup0k
# DATA BUN7RJ6YZcviLTaWb74ZHArMsaXxgEfT3XgIJP7Zxt4nC3wZqM3IUhgr37w9jB9Jx1xAUJJz+43hXijuQnqn+LOGZVNBm0KTVCDv
# DATA QqGowYZAR7Gy6vp56UIYsWEb0tGlbMfpx7oO8g5PC55srFe3Ia5j37PxI2nxzOVeNNdF9vHO0+297ub2o+6jp082trZR2ah9I9TI
# DATA n21sbz52xcwbp/5A6z1ecz1cDngYTCIHdyG4BhDHBf4PB7lHW7GF4NJmBh27Cog/QUhSqJc3OlUdE/w5A23O84+6z55/9HjroZkK
# DATA 0xAF1MagE7FMWRS2tj/i+AY7L/u+0YtU/SMie6T6eQPQxc0E5LeNfFtSgmq0VxMbR3l8JPeNFDRWR30d6TCOnr7DdLSjWuC+2LGO
# DATA a8Wkp2ChI3++g1g0D+/epuOT8SThENggirLQYQ21u0UyYEJ2zEv677tXavZf6F3pckuUehEmR+s3Fw7X9izWWHkqrUK91ZUVLaZB
# DATA AIUY9L0GUwFKWmvmf9FIH5O84dlSD3J1EBagb12bhKUI0MHSNajUN0kmLhLUrF1Cyy79pZZtFpHQJwb/t3Dh06UxzLWA+tDasYON
# DATA y+OikMHaS+/exuKF+jo4m0+sbPtFnZQgJnE1Otgnjyb6ldNW4u9TsVZSailSVRtyzgGjpgcU9ysBxgoy7ZH1kFTMIsg8wSxUxRtL
# DATA nbJ92LOp31U8yXoeFp1QFqzsF1wP+7V1atpNiY21VtnJZbCDFHZTLrZBgPI4C4N9390bRtdbGEak04zKsFxB6xMWhBJRxWZsVUKK
# DATA iIcVuqdLwx3T42vHZ0TRR7/wk7n/ar3o5mSgMAJFUebc+cxuJTm6Q/9VN56OZ+QHRiCBdPwPSd/ordIJfVdi+CPwDRgeI02VTd6p
# DATA e/ROH4Z8wba15KG0mV21r2YQFC7QJYVU1hGS3PkLeqeq0DVbV/OMcAqN00jcQ9iFD02VnagRilYkE0NHOhp4alPT5WPQ2nGibkWT
# DATA QtQwnJgUqc6DCk0f2YXv1i35NCBbNBPaaVwHG9ez47OTE0CNASegCUT1ok/ndPgaCBz9zAujYhMeJ/CXFzVZ2bc8dH5nh9duEaBn
# DATA CjmTP4nBJG1FAuJif5dhudiS7G/Wc1anAnFAypH5i4AI5+fSdiG/zhlggcIOAyU9Q/h07ZD8q7NkNyj55JoywqKKricuFM1e6iZc
# DATA JAjoZTxwcFzSy/IAZvdleGGuMNYbnQr9T7i0cqsuhoMf+KZQaTVAAE2AT31O+pPAM1M1YX7kS+nsdWmZmyv2pW7Tp+uJ3RWtYGnh
# DATA fPFilIru36o9Jjw4TudxNkOoFcw0ynwCsnucHcKIas93HtcYM54zyQqsG2P0wgyDS+isVU0rxeH6LwcogJ5whtKRkADZvOyRX4hZ
# DATA I58tgEwuhCwsMrtLtUGGp1F/ArxF00e9I0xd5PVjzOmbT7Y3frjxA1Skon4Mpo7jh1J6J1oW00juocICZag4oqKtLiMiIF3795Ud
# DATA r+XLct/ruNBB4K1Q6UglqsFLaWpK2z7ar5nDkKIGvSC+wdvsiojXKbhry/JspQXI10kCaz/KC1z7Q1ruPjiI+XVQGzESdE23oG2C
# DATA 7+E69i3MK0m4Ng6Hh4zmcMKHU4eWJEIxw++BwpwDHoBznwsdcIBMth70QuEwH/QOsY+bNguMBzkCrpCDt4w4kqfm2Qz1DYBFDRwc
# DATA T+BgrtOGs50swBzSAFoae2gh3A4nJBSIBK8vdpAZXUUEiR3/9tA/UsUsZjWnN5R8UYCax/vDTL+HvFFhVYV36rFSeJhZTY42tEo5
# DATA nKohQHz2t+YkxOrv8hAQLY3eEzpdmQA8Cz3FIn/ac4ckWaO/UTq63EfNFC8nErxpQiQDTpwuOt1HOwDRSIbeW2zR4KnGW7i8PUjl
# DATA WZ6lyLJsuAjvCeO+JhaJ6WgA+EyAua1BmwBdY2Z/HJ4NT/qCdQXXC1KroLdeCZDprfp+1uxLkgSZJo5Q4SrJNZx0oLc4IbSfSyaY
# DATA oIjbFs1WUnpjJt7rn5eBLAle5UDioUxAW53tAsWwM5L1cx+zmg3eDo7O5r3DE8LK2sqSic3QHZ4xwWhn2ZYg6WCGaRcpdoonmywT
# DATA zQlrw4lAoSXCOl4WmCE4sySbOqWS5tSiCsR5RlxauBZMKKWDbHCqXcHjQcoCOcs6tyGnypJKBak+3LV/bvo5H6/ioqudNNlFV0Pg
# DATA gC6G3T+aJub/q79O+oA7AJ1fG7BSzssk3uX/nhQ56If+WzjqlBeOrotC+UCeRMKoEyFJfGZxYgOmehw9ecD3cDx0JwNeSaxz0G9i
# DATA tXwjl+DKPJlbRuqTO4oKpNtA8cb/LLFfE/F3OmkLHExc1QPX7SBWj5p1kXqZjSzLK/PwigYWzZcV9JXEm1Ko27tz6etx3ukpn0Dg
# DATA gppOZr7JRhOtkz7lk6ZxhIzsIx4Rx+t7uXvku2WLKEg5iWctXi8ZSyoHnmb6hllLFVJp7imHFPimjzIZ3Wds4JfzOuAKEtC8MgzB
# DATA TnWJcVI+GFxv62xEDu+nwxne6rrjzzuLoOJ92YaraSgAXsHcDTrhsHgbpn+nnO+IyXYiJZQ6ddrzPndJolxXFwpIfnS3Iw4dnxwk
# DATA pDd2umBpTbgS7MIu6ZCrU6WoVRoxcssFTarwUe+kmWCHAu4r7bGDdl7Z0Tgpo3jiHqEx0Sn0m9C5vWQASiMrmHGg+NQZk65IyF0a
# DATA HhUOb+exCuibQCwYq4GJQvw78vZElvXfeZaDr/+0Oj1DhGAtB1QjZfuA1lKgXNNqGrjRCclC1SCxKHenlxOMkC1+vigrGDiG/luK
# DATA CUE0COMaatx2MWujDfvwrDbXPjCeQHUV2uJ7mlEXxBhI6ko2cQWENMxULvaPFuqTQeM2NCwyMg4Rm3MPG4zKzIU9lNlFBo5AHcXi
# DATA oEuIW5D7u3jZXbJvEcg49XAY0SmB/wDFGxpMQK4JtBMtdi6q5wcJpQe7I8xFAX5hprwdrECjpudAYnOJw6vHeUsFQsIXMKe6JKbU
# DATA 0SUuo4tO9cNuXHdZtWCBtBOz7G1W1YhVSySZoukVyVQNK+W5RJ4eQ8gLbmUGEP6Gue+nCUAsNiXFPxGLjPBHXUtAXXNNEdpKvmBq
# DATA nPzFdkctdzV8/4OrVvVudVhp1K8nUir5YVeeuHkgWRO0OFjcdEjRUiW5+kDOjEZcMgh+hXIw/3/gq+R1DLfYkwEQ3oBZpQZnlELG
# DATA RurJ8D4GcNtn9Mnu5iFu8GUSx12Us/aIxmSmXYS+LirYFNhYIXY+B2yoDz3UMf8z6x1QDMfONYUjtfq4YGLDcslqOXk6R1+pfhYY
# DATA VIvmxtZCjh3y4xpT5X/6bpNl6npv07X4nJWJ20W47RWVpQn5wgZRdowLeDt5WxbMdwzaphuwuRN72kHKRUU2DlJPU3X6D5N3lUs7
# DATA 9TXFYlCpZRd8SWV6/d5kLij7QVhmYSqxKtqGwrzmnq7WJjeX9JT0o67Yk8bFsbKTSFexDSYQU4qgPos5uNw82F9X4iOKupO/r2Vk
# DATA 7Yav68Bi88xLXpS4AEfbLdZiZfkiCCuj54o8pqtzrap6MSsNVVeLEURVpBXzBTorqIbcIinSpaQ1FVFRUekW1dQ96Z2D2rZuueTM
# DATA yMohm6xISyJWWSiVJO9SuKRL1ZZRbhQfwfeb9CdwEXXb9lS0/iXcZlK2bKhSKuV3hBgXg9pFIVqfO6btZFaPYEFSCQ0CTD+L+RfB
# DATA guaVnLXeD+ImqTSDngG5e2LuU1VcXtmLsyEwhU96E319WpQ0ITdZdsEcNTw+p/h4IUXtKqosuenaZTsIvE1Tqi5PBdyOt3QPZGSi
# DATA 164zmgnkJUp/x51vWO5s8HySXfESOQZ1mlzV6THykqoMwl5Alc/Y4AEgOEG08DJmR1rm3B0ZexlgG7wvlg0i6ASxzjhiAABgQKME
# DATA qXJn8xaZEbv8th68I5b9Ccz4Cby7MJmA+qCLkhRWNLWnY5iI8Wh4VEdd/+oaYyy+eYWpm6IC9+3nSl0W6k7QGicdbuE/7P9mLF53
# DATA c1RlAKuDmZsl7tliU06tjC93Ws+RgnuCWrXIjQMmOP3R4bh/7qfrMT0lJV59dWXtTu1Wjf6B2SpOEBUkV8N6FTJW4q1J+cqt4eEt
# DATA K73vSsquHc4ej+H4bKDrFhq0GoQOUpJQitVGTsNEikLU75FF7wubPJrdshnlB/R8X/6W0Vt+QcmgQVH4Bblq/9Zmfi5ZA+FBsk9J
# DATA IdVC+2OZhotTijEsGEjt4I8SUV5yWgPGCKVqmDobvNmeP9961ApFxzqndyFPNsy0S+0fSVDVnZU7eRlZqL750oOuP92lYTbUlDf8
# DATA qYBh0ONQmoPs3+604ZGcnYCra31NGGVa6ytJIRgV4fcBMA/j9xg9r6zmz0CR/kvEDBMTMGZaYKy+OMt3CnrhtzZ1pcnWx+badzD7
# DATA 3lByzmLTwP/scId+9dU/RwCJMLkmji5lr485XbHcZa3Q35jgNZxNEByL3AhcYnvySQD6ygoBDt5ALXkWaM3psxab0uhPT11NT1Ch
# DATA 6oKtEhWbXmaJjtvqy6uw0+YZqniDVKwCbVZNZubKXO8MeaoanjnCzbbJUQEJCzkolKK/WxvTl2e4fZ7Rm7qSbztdwCU9As8S9WUL
# DATA fS578gmEI5qeZejYMUaPms6+MWpZm5bJa6e9FozLghoN/BqOjscWFjbVINwyOY4fYes6z2iTIacHMa6vLaPpb52k4nWX5BW5lIax
# DATA XOK0XFotSGBNK3W6eqtGJZVXjrfF5in3zNVdlFOmQl3k9ZOvF5WRhCxSjGozEcBdNv3NyJfYfnx6Nj+Dm+x5F474CXhUg9L15XR8
# DATA NqmnP053ypSC4fSOaPNlrAWYw5oi7C6Icp3My4CSVawffcJKmzhGp6vSNmS0ePcXvJFZPU4ktnjqfY+p5FBLK4GhGLVD2dd+3A5u
# DATA 4OaQLkQuvQPShyywQomJKffia1LdQDHeBfCIn5qUpX+w9KyeezR6NPax3OsBaUMmZwgHSiBMpEszokmTA2Z83vT4Oc4IEjSR40za
# DATA qynKUONGStiL6aTGNBuib7fkuaNP+Fbvj0F+8yLID7nsyy8X8SgPLMqb/s2Og/RbZ0+Kk96hEBfOfZgBz1XroIES+fBcMR8pqJhV
# DATA cYCmIf+a5GtWoMi/zkHI2tTjo9H8xBNBPHeEgF/ytY4J9xhZ3HjGFy/SFpJzJKdgr2cgceHZbmCRp92HO5sbe7Wf8o+dRz/cMX9v
# DATA P/346ePHT3/Y4NTXrhm+281ax31qwLUKI3qT0dUOW/AFWBpN6xhf1PE/DXny+OnD73c3P/WvDb60kwiU5j1HN7T+2SnIa1oxtWgL
# DATA GhUTIBiNZhij0JsdDYcd8TRGSyjEOq7lKEDAwnbJqbTbpd3f7eLu7XYz56E9G74EOy4tOP4J4Fm7W9/b29x50qi53588f6a9C/k5
# DATA /1PnCiAuond62O/VbnVBTUNOrxDaYS6XnqDKEo2WK+v6OmHvGN8fnPNVInGrYvF59xy46Onm2+FcuQoEgM4Drsyi+zyU0A7a59JS
# DATA IIbnJqAU4ELtVcNeJu29I/LWSbqdLnA1JXhRDXmmoJn+AcGYgJr9yR//9wf832lv+pNDoEGT86+vjRX43707d+hf+F/w7+3bdz64
# DATA Z57J8w8+uHfvT2or38QEnKFTPjT5X+j6f+vG8tlsugwQ6MsQDFabnAOHH91eunnz5g5o04B20PYAfQ2CCRKaDoVMkBYHUsC/Amn6
# DATA 5atUmCKUb0EtS8IvzZ3O/EbzKFIspH79uXkKahzSpchPxGMD5Yv5iRzF/D2eLZHPFF7KoYhhy3jrMkWmtjGg2OZPbNP8rVU7wTOv
# DATA r77W1j6F3EfcByG+pg+kZACOAZoTYFJHJzCgmnULYE2IVTPYqy8MWnQyIL9g9DXwHklADE1MMBpjCFbeUUfF2rAHFQkTEsjnQkKW
# DATA tJdyqCjnpzpDF/K02bwPAfTDWW8Okd+xn6c/guwJ+zLXVAghVDsdYiAIS/mgkcbE6D3OYHNqvodQR09Gly7J0rfk3zoPm/gdj5y5
# DATA 1nA0OZubl3Z6t8fGrByq2FHJZt6Jpl2GxhFf/KYrxet4d6VbO0hAEzR9oXh7OoOM36/gOMCWB7SswRtoY+H8YMO2fvjjx4R4u44H
# DATA h47LMQf0ka4TgyjdYDYmQ9fDbncIas1uV3rGivrx57ARMg8byRkeWHViI1qxr16MQmsGYS6nNgfsBVtALFTJpVWxuhBYtMO28MS7
# DATA X7hGb9A7iH7B5AGIAv15PO29xM2QdHwN5ug5POu5OSDZFSwQ6gzAfNu6Tc1ZejydjgGSIROW670d6OraB60V+H+rONgTjLXGMvij
# DATA 3V7NLqv0eAdQDOdC62ZGu8MROry0vRpVXNvd/aQ2B/U0jAwPA5bIdBDfyXGL1pL+ogXlFWxNQdYbTih1iKy0/5XsQ/Lg/LT58Xj6
# DATA pjcF748m2JLQabbmllO/hb/wnZuBS547l7qwwgRJAqlLv0OVDF/qgKLo7s6fPnYWCIZUZ2hEEYd2mMFTcwOQGAovHI1gqdW8oJ/x
# DATA hIKqVXD0srjj3bql59HLzeoWw98LUnY/2wBDIAQ7/ESwKFDZ/NEALtZTomnuc3fp680R4jX0FycjViFipnxUDw+0uKzjx0QXcVp4
# DATA TdRdi95CEgYum6fH8RDjh0fz5p4k2PAn6m3zzZs3GPtz2rStcoYb12I8s57bBvAQgEelczfFuOT6bYWRhCf1e5t7YllfzSt4esNG
# DATA iXfYjto9OD9owaWtgxPYwf9Yst2x5NsDHYrtYXR9Vvuar+nEEIx99M4iA6lBBxAwF888eXvNGCeVjbLIRInZQKSivPagFn67yHIY
# DATA Ei8U4UxvgLSM4VI7fTkocFQUtqzsrKYnKTf4KxkMrR8kSxBJS1+Zxdg/TrrGYH8FNSONu7P2nUbt7soa/uc2/ufOJWPYyoa9X1tL
# DATA N63NekBDzAd54epH2BCLFoY2c+24B/qjfps4Rs04gLtB5Dp4M7EQ9aS9EkK0efOmrJclk/cHnxX4ZDQgXbJMzDqakNF5BrLRwC3j
# DATA 2dPdPdwV5DEbRrVi5+B2dzrhMDlnmFMKFHoDChTCqwAFWG+ee34lM1Coo1PUvGVuLIR+GVTdwAL47CfQeutsfpRSixVWNpyNkbD2
# DATA 5lxZS9A06tmPkPV+e2WlvbISBM1wXa35T9AqlQ49tM1JWVMrf9NJdljOl3zRm5kS9bB0y/U5d/2VrkKnf6RszCOw3YIcOkMf+Nlf
# DATA nPX6KNON5z1SHncQkAdUZmyDsq7xePPzWDwDE9C1k70pjDiqAF3kLgOhDIgHRumK6tNsf6P5o17zJyvN73SbBxe3G7fvXcI3Qdx8
# DATA oXzKIm9/PGBmfQx+VSi9913mpxrPQ7AxIRysd0oBc0sm+AbAtE97ExJQ+E6EAsrGw72tH2ySAQRuXnB3Qgey7NHW7sZHjzcfkRw2
# DATA BOdEfvx468nWHj+FFBpoV8Snm58+29rhp+MRQLCc+FXYrLVu7sSVyaZTc71bOCOjz0eA82r0AjVTE5u7sKcNbAc95FEH7JpEbtyl
# DATA Aox0uJI3ghL4GViKeqAGPzJl9LKu1O53uAn84zugJFr9znfW7t754M7Kd76zam4tVIp6kCi0aHRbI/LcrkkvYO+e4Q12ZhcRfeRf
# DATA npNslhhZF3cvuOBKMR4EWIb4OYQ0nwE+wdTZnmx99oayDUr+zV2gvrCWjzY+w39+uLn5ffz3CWCBf4J/fLa5saMvK0ULNYPWQB0x
# DATA wJgKaL7musX+Y70pHjqCcTiIeoRcgBrSZnw7etfPdVuPBV/AzwCYBvT6cGZsQX0MJLUO77h9nMl9syUPDvRudY+pQ3Z3O2NH2PjT
# DATA 7e4nTx8/wvrPZzVzBtbJHvmajyvytb5oyO0NDtHuB28cHXEEir0rLI2iz2m1NXrPjwbTMTDQHtifMdSbDqzA92hS0aptvn3VA40j
# DATA Bn8cHXHCiFP4XeMGanLAW94FFzfzg07YqD1wMJurUWoGnmfaU47CGPJxmQ4OpIWxhUpiD7jZJp8zH5lbtsgNvUcC38NwyXbM3PKk
# DATA Y6Vu36w7sKraMRjzaalGaC2c1cgB2+mV9PU6tVWdNRC7XbKHns/QY43TeIJAU/sJLO46yMsQGSFdPO2d16DVEfOC3gnhrNQAuwyf
# DATA CO3ovSS35CWPFV84ttUWr3mzxduyBpa2b+AF1skZfB74VcaZCB0NksfGsrMGxK65uta8vbq3drt99zvwfz+KYGsy6eljXM2PMPQZ
# DATA 2hMS7r3bNYSjbScWvWeIhW0hfQRF1i7ydYIfQ3GVcsOjg1+d+H2eR8B6mTIJoi++HQmQQsHCzVKci7XPYPKfZ5GYtm/ebjBsezh3
# DATA 6luV3XlIMEWuBXmW6fyRZ4qYdjDMoi6l8loT1vT1CUY106yNf8y+C4AG2h+/wajnmRqGq+Yq5HuCmp2j8UlbnQURuUjrKiBgrH1W
# DATA bhbmO5C6KN1kw8TNYyxx3fWa/S/o53NYONQ71dVQjKbPDfCZeUIl9VCD4rOZK+ojpZi+GdYn8xll+vLvC0bhLaX3TS3s/8mj9MRk
# DATA rD0RLVyu0bZ9c2rIID2Oy9bsZs1vwfTUPw18Dcn9nAHYxw9JtoHbPpfAX7fXqvT5memr1cd6oqoWUyUoDf4kURWA9jg5t0865Sjx
# DATA EPEURaaCaKnSPdse1+ItrDW7OqOkkvo9iKZirbaTZZVDXBfeG+KRtwghV6lTDfIm/LnfXD0I90nptWH1XuPeHbw3QHN5lYXR2AGs
# DATA xjX6vh5ABaOZCHcE64wlEV3sNS0TGC9PRlXQvqOA57PD+PrWsJzN+lpS/la5iaFtBpwp+jKab9Ue2qWpgVAEm2VOKkrjwVgD7LMR
# DATA RB0MuP5T0twQB+4h7hw6a6EEIxdyuj8yJRoOTvokZXpXNndwYrLiUw6ipma0jl82UgysiHMdWKIoqPfcK48kyRszL2xFMNsM/W9R
# DATA qjFvCYI/vG/T5NOl1eLJJ9n3BuWeu6E5lK1XF4nMdq5umBxwTCF2dAH63DPeCb5qY+Zlp5+xPwyhBNrDk2TiBAh8qTcUcjzXw+RH
# DATA B0S0TLdcQJohP11stA7BNN7V25BJeG60unXSPmGwLEbekJl5+fC8afYOxel4NAFFMhtACA5YaBhzZgINXuRMnzo4w1pJvWylDuaF
# DATA hwLLAnuwyzyGx2HjsxCXCY6Wib2akZ6Z5EW075BlZ/+AM7s0aC4djx4fH88GSk2+ApDA7AXhV2ow/RbO1Xe5xo7RHPJPAgn7UxLu
# DATA 7Buu3mdsJOOmgazoFQP1QlwX/vLzdnsvaHPTF3FwDBZ0KhxCmsLMMtWoKk2/OB8Y5GO4zJEhmlZonbWB5mGvRoChNbh3D8EFOogt
# DATA RXdzQTzel94cxGHWscopZ5jG0ExU3O9HZ2wsGYgoxk1TeOuMoBOxDzaTeBDUOxihl2s91Y98nefC3F3wh7eiKFNQCYIFoCXx+3wI
# DATA QvHnISv0JgS7qap5kKqlSJ1i3CnNsHmNHOdX9d6IupeudJOqkDsoKr0HaJwSnQaFd3io/uLf1OSWDSTHhQyubU6rbNw29+HSoxhU
# DATA xAAlClak0yVTwCb7l57NwTehKMN5kT2ZvWFsl0kbgGtwiLZkqOdwjN40WJsM0pXtJBoHujY+eW0Mf7asYMQwMvlMIC7J+d+A0TVq
# DATA IYDM8Fh9rwdFLtCj87p6C7wA68+rqFRhXHCDr6Gd4BwvMt4EmGhKcAx9BR2qKyKruibbqYO+Ejx+ftK13g5a8lXFPI6E9nflbsPY
# DATA 1g+f7+51wfTQ3Xv6/c1tJK47iBh/hOuCFgk2D9dsim6jIu54VT3Z2PnRRxvb3ee7mzuYrJc0eKIz7fVBeIIarEuPSiRsxfh0dc82
# DATA dnd/+HTnka7OfIJ9UpNjnQrkp2UZKKFZnkF9Waai9liIesL8qe90bdvapVjlib+iTIB4CF2uiPkCXf1nFFDuFGBJxjUUUaLJnyA8
# DATA jWPPENEXSBr6MoLb0Mk/nY5xPecvulShE3y4/nyxGpg/5/LuRkXnBetRI8rcNsCx+mKCuXerTUz9I9ZLGUYdCluDLZUzERb2nchq
# DATA 2BS1URLVO+mdo6G2oVW7vvUlMTny0Ok7jRu2uZPB3QKvZaHVl8OG/NVlGU89aJg+Kdk/xguxlWn5y0ApmkuLKWSrzCvzXkUJaCoZ
# DATA yo8t/f3h8fGAoPv4RrBOjUKi0inyEpB4A25M/vrCbC8y6QodC5n7zEw+PDR/6jirdnK4l3kUjOoPw49JNb7jYNYFB45CN3KqjjaV
# DATA 63JwwEOBAsMhAJOKlHKLnM79Hhrdo7GhCInmac0uCxm0Bmt3bJlPRMa9x0mjP+AJbdQnlCMz3LmXRqmHdqVjERTatQsnZFyidAiq
# DATA WngIN1gKNj7bv2kW5CbnVDszcCNY3Oh2OSMOOETJpws+Q0UdsO35TJrn7ueXme4iKW/IK1DIBmfggSra1vAfZufF40J1LaJhzyBt
# DATA /Mnw5au5tZtrjgj3dRaeW7UdsnzU3DL48UX96XkXhJ4wuCN7BKsHz22EKBvmmQzGR8fHfLCxP+dAWHHM7NSZPdSuxWTMn7+CQ4Jd
# DATA +y7t9Bp8gGyO7AvnqLAOu/UQN+hJ8XgxuFB1RqQPVMyLdhhV2AekFJUFNw94GumXy0BFkCmy7vqiRsQAbaCcykzIxMG6MWMnyGIx
# DATA XXfopeW01rnUJpBJk5e6QnerQIIqEB74sDqKHFUjtMzfm+nWvlXbcL5JaF8B+fcEnA+NjqlmQXrYA50ciRHAZnQ0ROR5guavgec5
# DATA uPie8x2wlWzIi9V/9ylOT7O59hruJa/LmFfxUX4o42VtNsbBD3F/g9fhGSrOzTmfj918JIEecKtbKwhgJghPiMfEqWyrd91U7c5M
# DATA aeUpl7nFrNvc9oENAVuxwyayY/i1B5mW2nsFTNIMQM74QZJdiiycYI+KeycYnChDhcVxU4XccPeTjbW793afP9klvxbOpidhEC2w
# DATA tMDL+iRAK341eNsfvsTjSWqeGjGPCadihd8vANqIzEEkAZM+Xt3cXp6MD+vZLSH9ee7zUKbIfeFiMk03ZQvdPEBWpzmjLmSfczHj
# DATA 1uaV4YdYwHGdcC0WMjow06LOms1f6zU13aRXmlHTYDObofVdRC/hUyD58TEd9+lQZUlYgmshEsRB1iQPoUNtFsICrCeKK7KT/Kag
# DATA Ff8qVakl1hxUbYCuLk28uhigA/Kck9DzDigvk42QlBZDBWjfL6M7dJWp10XdAfGkySB/qYjzVE/OyUxQHN0efWBuQk25CZV9beLN
# DATA k6HmuNNWSUvu3wHx0V3wnHPygwkbd5Pdrq3+x5/9T3fRD5Dvm9ammLjT2exIEqG7MFJ2UQDrFe8iKsqV3If/bPfp9iOCVC+8qjDB
# DATA ud6Nwz61RIbyuLBUSfIl6m3YS6+lzFyKAFDzIA0jWi9U0ZFwKGg2Lw7KXf3PIXY1zMbzzcd/fnD73tqKH/+5urp6Z/WP8Z9/2PjP
# DATA p+DmOR6BMD0ndC/whHt5BsFENbJXrIO5dDChKCc8YMBDCOyB/FLOnQ/UaziQWDwZCUo3PMlkp0I45QkDRti4TDiKo7H5MZxInst3
# DATA jwx9dTJ4636czYcn9hfYme3fNtOTjSMF9TWSiqWlPXQxrJnMoqgnZhxEmq1saefp0z2jqWcAYFuuSZCKFjUlX3q0+fHG88d73ac/
# DATA 3N7c6cqX2TKgx7iPsqXn21tBjTMiSn35t6iBloFEy5cegjPpztPH3Wc7TxFV0q/t7PjNsk4q2eqHNeISAWoGVLQLvoLXrWXGAvvD
# DATA x1ub23vX7gogj1FI4JONT7tYQfejz/Y2d9Ep0gXK2Jf4HERomsLu3uanNL9Ztv8cYiwPlh4pac4p/WnrizaL1nSJwHA7o8EcFOGf
# DATA o3zQEo+gPma5mJp5XuJcUp1TkGWGZMCWckv7ktLzYAl5ZgcujJiNcmkTMqntotthx55JOY+1so2zTL0C2m3giZfYpZK6iZyqAzLP
# DATA 0v4WYzsfLP2wh7zuo/NEx2AuzJJufrz1Kc7OvpuJbZwJinU8eIH5oU8w4Yx5BMz0EFf0xUgLxYw90edJtCXwBEEadbP0G8+eYUtB
# DATA Qw9pZWeZ2yDSpeNs/8J9een3hfdDbe/hs3RHJB5XirHZwnXIGfluxRnhKKrMg89l54hUJjmSPSQEDamZVHEEKN+IacIyNz8sSTnM
# DATA rdN/dUI6c0uRHehFt1hXU0sjW8NJ1ytJWfWGNqPfkh9Sgjfr4duTAQEKrdQoDQC9AAsgbZgjCAvxH59R2l66QYW3NQ1euVGTYkcS
# DATA 8rv1DOuB+RsN5trVKPPMrygUclu5zdMJS4vGTKikgf4QhDHkpTwSEFgzbvotXhcQlnFCnsHDyT0KaszaGXsBOFDX4SSzWlCpPrJO
# DATA 1PH2Uzevc/N+yDmInbBvvoe/7929e/tuXjZHRntO5wXFVmUvx5qmZyfkr5plYd+c10rdOTmAMmB+NKn1qdCFKQ6xv8NjUg/cPBnf
# DATA pEMwmb/QEZxF313w7F2Cow1srtoFzdnlVWroT8cTU9Bb5mOgPewKMcTtcEFsFVq8WELVDzlmoTiPv+neiYI6agZfjcdG1AcpHoJz
# DATA wajcXF2Bqx8azs+lb+tLF3b6LmFdj04nXMsALqNNE3v3Y4igrU3gvrnERV7fKy90eWk6h7+5b4mphaelEwfvcVp0fcccuV0wXPO2
# DATA dMBYG/wfknRzbDhJM81ynaZC9qIy5yEJy0bHc4484uBv+oAhEAf4gJbG0EafiJiaWryqFHZJaT2Kqp1lfkXqw/Cc7DDMhtGK9kZ8
# DATA 3ChleA3q5uoMJBPEYvA1HaN1jsHfnPxQ4h32gpG/Ux0nAsgEIUPVGk2ZvVub4TSP6L/H9N9M2IRqP4+/KCkr+d2O4Kr+BnTZ4zd1
# DATA DECWv62v5gZxg74dNfSSfcEBwxHDJ8hXE0b1EGy/h2MiSCjFYzR/TZgVqNFBmTGQVPE8L++8/FQ0uYScEfcd9sD19oEiMDBt4JMM
# DATA wWswb3yTGaJTAAlFqE8HLs1WfyNXzYD1DBEREIHiWo5NgnzXm5KP8J+/mN1y5x9+vLhArRhNAqgPgFujVq31BGT6rcdb25uFqU9T
# DATA UzOjyQ4mPaOdIeidC+dMlE5qB6VcVlUc0/MJqFLoyNY4b5BMFFm40JPBIHQwLSEr9nzGB6NmcpW1NOxu0aav+/hzmMKkxp6Qivjb
# DATA wQIdZCqIr7siX4NS+aQH+jYRjNaB4GkWxPXCAg/wxncWMhZmGY5H/VPXWMzO8vgQM0GhUEw+ewsWK8OtkX1I0bGXWfr4JBdKNwqz
# DATA dL0WZY7wz9W7p9wHQ2w0KLIIiOIKhsCC1tGN3OnLfNu0HLMzOD7j4P6alDeBKf0G3Z3H0x55sJl7NDio4d11gqaJDjXFvmoUEwwC
# DATA aSdr0V5spsChA8zD477DOsS6A6xDbI3HzIKzfWudzmwHeSa8EjaM2pVxwNAE6nNy7p3A8YwjESSDpP0uMKRBMckS60qYTKiErDkd
# DATA UzJtxPeoE8ZLd1GWbrrV0IXpw5XGhfvmMosSaZvMGFNVtSee6Vvht6VmMC4twwHCg6I6KrkfdRel751rqAcAr6VsiMhzUAxXvU4I
# DATA 4hQU7IpYUbyKJM6XWyWGQ8/Rq450RS3IwgCcIINnfgw6PChMc82TEXlUmue876PXEnoTFCGny8TXSIghMh90UWAoQHeJMSFrDeDX
# DATA gvIU8/qn4Gy5srZWNj8QoQbO9rXnH/+wptbR1KuDe7ghk0BVGRoG855A3ZhC3I2Qf+HT1m53a3dn83t185XpK41GPywYcPhdPMZ3
# DATA GKeE4LmBkIUWL/6cRDacBPb08QaN/bLWoNW1IM9sUR11E/zn+x34sUzwzQw0D4O6OsQkz2b177aBNOTf3YcwJwhyaty9lAPdkCHl
# DATA pVQeJ0W6RdkdzkanomZha/0sRayF9PBRDGKDmRNxjY2r0L0gzQfyTDiCDPKO3O5sYvKxpdRZWeHXmKujwlfkMeGWIg3r5KpVidWd
# DATA GFG1LQlcpb0gHKNKGgOvg3HnSk/q1zCCwlGkfUSCnSGb8z2tuU7lIKptm8GYdUzE767Jx6yyHO8Cp+Cq4jGw63ITASRuOxJRovMy
# DATA goB4f1AAMz7KY9s0umfwO/y1Zlz9iclOCpVcE8tSnasJ11JZ2SXTxJ/F7OM/H25pB5rmIHY94QLWNWtaxgf+sTHU8B0xtQfI067A
# DATA atOTtIjVKh8GYHwEfeTF9L4IjRkPuZkXgQ1BnnoGhGe0FGIHqiPD7DWPN5oft9rLB9/OjQmh7jgp8NaG+5V/Nw9Za7gq1MuFcxRP
# DATA TinrDXeSoQ7U2P7qQYAqhfSJBQv30Y2O0Ba84DMFAdwWRsziatYOTGx1A33I6Ivg9FcfzeEAsoXgtR7glGBaXlHwA2lpdMAF0NyU
# DATA zUhorQOYhHu/DcNIkF+PcUA6zARjO1AzY9JfamaHxubMYSyAGxPxwtF5ZlkR/DdXmJdkpNMHdyHzpWEIL5JR+EmjF3D3gNNKcKwJ
# DATA /fraGK8dtzcOu7PSwiGPL5JOFklXcfUFU7VQ+vAj6cmgqq/z9lyQ40N0StpLV+5RMMdo34SZu7wqURKjgrVm4v28IS6keGDhdi+S
# DATA TJ6ru3u+dMWFdJuxUvoss90DcSsxyyKBQVL00RlkjKJ8v4znadxVffUGvDPuAl6GMg5hZW1V7xDiIc9gehkWotUSWx8rmOazEqZ9
# DATA bBiS9Ii+auM0z19dKpwVm/CdgFVuTdETHRCG6kqLNctZS3RQEr5FSH4dV1vrJGDeMs+YGXV7PP8Y/W0SDvURaIrAQRG/f7z9/Tq2
# DATA Y3n9AgIdTYEIWTALtp+XGhyFZCwbnupmhk4HKummbjF1D22vRNhAw3N0Yr2uW3HDRIrV49YotkR3iYNNvErs3Pxg79M8TzcbVuHJ
# DATA UI+2dvw5TVfCUfBBRfVIGvNqwukyD4hK4chW9VMRrnznlzy/8roS59WLk1phOa44tcFZJWhbPqsMMhB0yDuw0QFP8IF0shxqQFLh
# DATA PN1+/FmYDMf93v4IU9d49Knk3ISwsmU5dKaHKcWyHF78hk4tcRb8z2hcz8vl78IVV0ehltz5VXdHAjmu2o4IiJ3CpraSd50D8T0U
# DATA Ywnsx6J55eYf6p1owYmDHshC0dWiTx7FcFueHzc/dHCjsrmOID0uuL+MdGrLUs7iWLLmILE4Jl2Q+FzTjENRNHtnRsdnyu2TxzPw
# DATA bw83CXkHpaBHvhG91RDQ0kiOMIDWla0oiMab1T2YSLgYnHvLOkusqx2M4ajUs5af8zKaRPpCzyJ/JVft4zHKyOZiPhPmnWhzOrBB
# DATA tfTbW2xTIhQPQJAJcX1JSyEQWgVWAEZ6uYoBwHJ/ZwLwsmj43SILaD214dCdM73h5Ex5xJScP5cZ7WhggodW793+8I4DZ8DPInE/
# DATA pGXYuUlvOJ1RVvFZCtxYIfoLRFLDIOKMKIQx3pYClsRVVNiJCgGFTco0Lo4ODrWvDHGFAEse/FgEcGURRQd+Pmj2uhsfYsaNLg29
# DATA i14zHfrTO+IaLGlOyVYJMKnKrlCjCN3V4JFsCnI2YNG/jn9Pu5j4zO1XMs7b52XNsqAPafA+h50ofnIzyA1IX3PeUQHOeMPJGNCU
# DATA 520/OtSqEy0nGUe70qGI5N4kB5t8SYmXngmCNy2FllOLO9Q/UiLhz2izZpmeQaOioFpMCtSD3GJKzXsQOCMooGpEpJ7FNb/O/O5w
# DATA dVJ76QzHe0faJb/KPG2CyfYZS+5g32HKrTTurV1mYbfLt50M23wTLPp7WHBWrhxRlDJXu8xeBRn8Ia3yniCRCGPjsDDFOULXIEYx
# DATA i6U5q7PzSBzX4FE1EdXAHdtGC0Uh3mappAMmPAvCfpQOjFMVFEagF+lKVClgWeRpyUVZv0XP6hj5AKxqpuPkTCdYJ1W9g6ZDdeTz
# DATA VD0dk9sEuoQ/99trhKa1nwWRGofgvfViJI5Ctebg7MWIsJo8WoobkatBFR0h2qJ8goCxg6NaZjerLYPj4hKoGcgTeUR5LMmJxRBt
# DATA vNV0bH37d9sGadHbEIQTQxYJjL8Q5aF87qqGV0zLuBD+1xRCRcYMvELYrXoC8f2Q6JeCtkH9Cek+svU//en9B/U8C2pDEwuEzU7Q
# DATA D5JaheqxjqAUtjIg6G/ytfVuquifVadiAlpFQxE7SXjqpRsH384kmU/ycljwP/rAW7ZvCbrlPyEtBiP84O//2vtdtX7sMED51HHK
# DATA wP8QB3Qfk4yQUsM8sxXn9FygLOXZLLxpFm6TYKvIQXck7mo7zRwjkF006HPdUiy4QADCKPxFvrjwAI/NEXtDBihwLhuxeS+5h+HP
# DATA 5t3W6mprJXiy1jJhmJcayExmBIV01krwg/2VA6zedFm9WD0QcHGgF1mSCL2Zolg8JfTMMCaE3Om2MuI6dUOEQX3XNeEghOZik5Lb
# DATA 6eGnDkZJOtPGIUh7OZEc07jgv5nh3a/pknDzW7sileCJNFG0NXOE9nW17bAN21353AAHm2nF83dkkzWHU1qlXygjcvooivlt4m8J
# DATA 8zezi/82USWAbI7nEcjQvLAoeeNSWQOnaaDOYUHtPEhvZYSg331b60RzzNvh1ZDcGLHIfb0obR/FkaaTitHW45Gx7gs//TYabb01
# DATA VZvSFqHNSZ/uezWGCIlcviNdTFsR7MDNNc+rMU9XuGqXvFhqwNVmDl3uLR7w5AA6kqU+D0TQNJNmu5blMh9FsB7iUaRrt4PNBX7B
# DATA g64TKeYp+SFP/W5xP+A5BTDafOHmIOIqmf1OCxNpPeiAm7uMFo1tmEr767slgB87hL/1u67y1C3Akh2vdNKsE5WKLxAhOC4s2PfO
# DATA ODTCSl22cQSFJc6scgHYiuPYyzT8LuZRYLzml8mGENdYbkT2FhFGcCZCi2xYUTQvyev9tbsCnt0ANgVX8eHcxReZDmViZHpGPhgm
# DATA M4zO7G0cSfhq5hWPALX1DYn9Zwjn1fAT8TJ54JxMPNXOJOf4i8CfxHytfFhw9VyFi0zOKscLznPNG4OnwyyO/OKmOEOWKWSA7G0v
# DATA SbefKIgq3UhBv2ALm5VyWITs4ZAcRNEYUimiqFkWooUk8VaSpUC0OmCr+ghhu+uuQ2MGZcqWknXWU5VmpcefuEeBBOtvd9tHwQuR
# DATA s6wOEXWTT/wV6c4fbN4Kt4BeYps6j/gEayhmRyCYGI3UUtzL9NT5lIni/dfRqC1kAz1LAF/J316BHpbN1jPDdZQntolIBZM3om1Y
# DATA FTlD/KgH6OgZagd0ZHkDvYeMhmDCkHkdXxOsmA31APuKjDfPPQ2Vj+/t+mpVWcN5gY+BTRU8JgM39r4ui0XcMFaEcTDmIdxEwt6Z
# DATA XKhww254JMeOjigGYpvSzHQSrrCmKOCGjihvWC4GBfrBylm/xxHN4XUxIlkw4/VF7px5Xirw0RLbnDriRS8uPmpb2xEbwQa/WzbZ
# DATA M/tDhQKaxQrHeJkksDvYTD7GgNpOVsIcCnpb2rnE43uSJ4bSnO8dTfhUEGh+5FFrqb/pVqfmR7NXc9FIQa4FixeO0C2fC5XP80pQ
# DATA bMHScRx+au0MlaXypWtmHBPQzytcGh+KIrE28t1VFscjWPHShM5woabZxzDkDdp1/a9nBX6EBR472UKFzHF2Ba+ehbXFW0rc9mRn
# DATA pb1/4j1rBtyJJqHKhgzXtR65zIlPVMpjrsix75pbOHAxTOxhnu3lxVvZmqB4vAbRbxayRUAELWSJhmc2FCuswE+XTPhamLRPcZ3o
# DATA piANRU16BkprLcd7jxglISJ9SGwOwVJaqH8kBLE6/TTggq2+TjiF/h3AeKJapS7tqpx20J0OTnrnTc+7tonetS0E1M3Yh6rlY0pq
# DATA 59madML6ei9yjUIfUuMJW+yZJUAaIaiG/FkfTlwGVIxvzVoZSQPwgwyoE5YEhpPIlSul/izy4XK10RXE9AN9zUTrdYdcPyb4J2mi
# DATA uIRKz9riCNx80bTQKsBoxQZ9LMtyMZxctjAQdSlOcu2RdCregCzO37mnh2wFN3BwNAA4L0YW9OYZaNIY+GaGyhZoqNY8Lge+8fvl
# DATA 4U9EKB/hhAFVuxegfRjnRiTx05LQYfDspujhnwoOQx7BO7iQK1j1y1rMAKB6F3p8585tiTmuieGhdnN61ASglSMIxm4GtTWh+E2P
# DATA cqNhG2jz69502KPVqC+Me4ZtIl2Vebms+f0p41nH2dFcqA6lRBI/CU6WWjoSWKm4+5RRtuv2Ep4ic52W7W5ehjdxj3xgNFsmMA1I
# DATA m3JwvCcDq0lcHjbpJiyxOe6wwnRC0nfpcfJ62OkEy+GlmNLN+ocwnATPKDVMetrR+dLcmTriVRRHPs9aiHMATHGfK6EjFEuuJT1N
# DATA MFh0HoNEK8hH0aOf6Qdxe+ILdo+1cWeFWqrZK5jkI0ZxANBnA3CcXeF6cQziAjbJvLHM4Mr9gW1ognlHw4h8IYMLfW24HPNCAg5T
# DATA blw0q9ITfJ+rTKP4WcF10hdREIGsFgonRQbtV4OTiWfw91yGnP3H9F7KFyk76vzetzQmcQFfjL4GYEAkBlg42mU3y6H1oDNk3eDB
# DATA JSu4AvieV1ueOjiyVAXTXPEezJ2tsMbJNpU3mA+eVCTkLS390wBPUQupJ4BXZ4QkwTU8PhrNT9gBAl52xWXXtI/Psti1zRa1uXdi
# DATA 511bRjx4H+5sbuwZh92dRz/cWeTMi1aUe8aK4geNBM63rv0/tOet7wZ9VRdcnDJEzDYzp/01aZ1ax7SC2j+Zn+N8dTc/dcXP0dEu
# DATA DVGBqBdop/SmLa3j63L4iglVmfmeVuZp0pJ9jTjXYrAficYyB0eFoYNrK7Y0xIA4S2SCK0rDSEWpHpdGON/CD7XcBVcNGz7EUwYU
# DATA n4PV6inzW4dzALo7XWflOt5qxle6zE3t2ma9MuA7rWdTyldrXVyKXoXX16u4El5BIy9WVQB4Uo6ZsRY+FjPWXWjL50MgtrE3qgeR
# DATA 1G2UX97x1h+ucR5PWtF5Cn3d1muiydmPhjaOrQ52CLhTuW8HedLXgT5uuPQn1e3H4Wbth04WOsFB6PlRrhtx7vMp/rRo85RvoJI9
# DATA UjaRpXvhHSexeCKLJzPRiyLWH+7Kgvn2w09nLrwpptSVsdiuR56lJ6ReKoqCBSQsxjg+mp8QZR7ODDhdEwQ6Ui4uRj9WwpkCRMyy
# DATA 6xxUrfdC5/EW6jbBd31W1xwyxTEKg3ATw+xB8yNAoKQ0Qn7jLqAMfdgW6eoaQYeS2X9cdpDpKanRlhJJfQTivyCjis5V1SLsbnOj
# DATA r9Ov1ub2U7BKNGr2197mk2d7n9kHm59u7e6VpckpJpV8AALDLC8gkHuOKLe+NQxdZxMBmDRRPgUVUEbEATRR2JqFNyxqCOvomQG4
# DATA ky8PIiArfnxF/No/AOIVNIkXgAhkg64lHh5RqWmCi0dYGyRlB6+0sL0AgohFZl7kMIso1cqZT11y0yDvqXXgfj0cn826iXiS5O1L
# DATA w06Qtjddyk4OaRol0MbbLYRkoRsvsmApW5h86RmavVdLCmjJYbxFXNF/DZ50aKtO9SYwWvtTZvy9Uh86xy9MZ6SiFehgVPuoZty0
# DATA +Btv1KiZi4TbwC/NSo7p1uA1OQvkxYjK5umS0RDPyHSRQqH25+YdEVWRXZCtJ9I5NGrJADGk9weRPYaq8dEmirEcKxwzhcgypoDB
# DATA C46Mp1pD5DMdRelAzeL+GQ9ZzqnjjK0RzlGIF+Ft/FD7EtaWhnfyqghxGRJzTzuu2yVnjK5PCiJZ9ULMym1r7nT+Ke2aBjTzz3zb
# DATA 7xW8dsei7YmVdge37S68TKOtkXTnHXp/vsQO7p32g4QyOjz6HX0+GdouPmeBw0SebDoodBCd2bhIwXJ554KoeR+Au8WsmoeLzDpf
# DATA q929jjAWl2RfnHeRSRmkW0dMJBA2Ihku2PZKfouUP75exJpZCP63RaGfKRw4OXWleSUri7vlpnyFj6K7GF6J9KSZDSMQzHrDFqJ7
# DATA h/YPGP4+EdPiAZbeRhYteILYV91xBZ9qEDsvfR1lqrtWDjt6H+RD4yALL4kbycU8aNp3Mn4QtwlDxijEMiFh/SYTRFKsob97U7zg
# DATA +TtkqllDxVrYH6SlpIC34Vw1YgH2Dkq63ZRGS4sQoWxO2HMwzm23svDjpiGr6RxxrioS9ctqA0IedgSz2aULD0dkY4k+KGsg0hcW
# DATA TZsXaGry23HZVJI7SkdnIns6dkFjLREJT5xqnC43RaGaHuwcXhfaxRnZsh0REINMIol+6Z2oM/fyvUsHbtOXSrz05agI8UlCjdyF
# DATA LR5S2JfgGGgUFC/WOeiJzdTO4cMVGqMoN+9Ayjn1A4jiNaRC7JTq98ELXeDvSvW0izR4i7V470WTl9Cjme3d8q4nBbeSOFgkf0eX
# DATA RH/uBD+PQgePCwMpSNKiloiNrdgKnREivWVMO/IzpRMs37EB5XUYTKWX4DQidmh3xOwWAPiO0VHQ4yYvqoJNej0e9mdkG1smezk4
# DATA 8KHe8mg6nrl8DtNZq1B18Q2oE0yzV1Z2XLtvOB/K2uoZbKtaXD0La4CBhBUVoeprW6RA2KWtkImdxMJD2qF3n0FIUD61cCT11AYW
# DATA Bmi0YcemuDNcYWS8u0LaQ0caPceEovNgkX+jc+Rr8uxn9pHS63k9DjCjFxysNPG8km4qJK04IyGdK4XssCqWkBEqPQtFcHkUTLS9
# DATA pQSwXYUmG5/da6co1JWVW6HVLGFBjdFejIkdaBR8V/JGOlKuBJkyWd65+3rFWpPxxOmvGjUnVRbcJlnoCrzd8wTe51Uv0cm9TGJ6
# DATA sINVgojoqPlHinSR8bmKN3RVnvP+TlGh4cTRlHAbvJfBLgbbLJrrwuioZEeKFb95BXtMAV3jq+H7JmgVNnijllL2lm1eEpOL7p/B
# DATA jtKZuiLeZquokINb0m7/QfI/41b5mnI/L8z/DPlZ763cDfI/r6x9cOeP+Z+/if+FSZnN79n8avmZj1DrMEtma4YgUkzEbH/OT0+u
# DATA mLcZNO6QNfUZIv4UpHEeHIHoMEumbj63j89ACIeD+HBjb+Px0+91n23sfWLECqfMd8bzzJ6NLogZvZPxS/b2RKc+U4dJNrwmmYZ1
# DATA wuEnG9tbH2/u7rmMxOhSTK/Q2P14g5/e40cUfWlyFN+7E+czxqQwqnYykG9tf89+A+/9F+bDe3cSnbOlHm0+o2n4cGl3D3rU3d54
# DATA Qi63LZuEiYnw0p89fb6zvfE4UaCpMhhKYRL9E1WxA+nO5sPNrWd7toCr6RCisc4mUsnTx4+6u3vPP0LLZHb/BqgmKQccbqAH9/G/
# DATA YBwavezcHIxuPriPKQcItQiQATo3CRQUnlI43gOJNrm/zD/vT8wTvCI4X+T7y5MH95epeowl2XoEHgpbH29t7nCgEkQ0TIbIZQjM
# DATA zSC5EZDbnQ8uX/wItsYnm58myh5TFoB7d7jM3tPvb24Xlrq9xqXACLG5vbv1dHuXbEgt7BXFFh3NZvTvj/mf2euX9O/87Vwek6yW
# DATA td5KeUi6DEd1eAwMOLuE3X900oN78i5MNl8r3Q3TKoxnJpitGwNHhqCRCwEjy8EiRYVne5M9ev7s8dZD3Ih/tvt0u/v9zc8840ga
# DATA GtKHhZS+40wwBm07aTdUWhVGjDw8n0cOOwLNmQScDQLtKiBQdhUEpQhydY11JzI2jvzRQD3dGRydUWAKr1PC5yaax63tH2w83npE
# DATA swj3OKKs9I2ZHiJxAX5qgNrhskXnXrYXBNsQlFX4tfohKTWyFy8oQI1elHTs+fbuxseb3Y3d3c09IsFZ7qG5a0KvE/ShpJ8GdccL
# DATA KqPs3jD4rgZixMK8I87I3RAaDQPsU1CNG80fGbRG+2e3RQf9O3cJsbE3nSeB3PAFTsIFBwcB2vwlxyRO5wpar5UlPw66AdFMwGp/
# DATA OpmOfto7e/vT0dnJT4Fe7K9Ct356MpnTHzkUetFq3cq/K72ifKNbsZh+LL3wwe9zGzA5O4O4jLewfcETCmZVbu+OCOXXWNEESi6Y
# DATA l0jOvfK+85ZV9h4gx9y9XeEIPHr6ZGNrO5WKzBIzqrE1xbzoE1ofWC0+7MP+qAc/zdmHQLbhEH7LRBWBVl7lhJru6TOqUSEl9zkP
# DATA 10DllCCMwpbQrOne6qV5Q7sEWJ22TBQH+eFkY1lHuk2Sl1aW5/lVJz5Jo1GhGSFxe35w7yHFg9nkeOuyNbVgp70aTyvsa4bFcNv6
# DATA P/WUDzgdcBfuzYFs4gs0qM5Z/MVnw0OYyhkpB1Ap/fbOysoClk0TtPvZE8hw/H3flzedkaE8e8KCxvSibGw/BPH66Y7faB2U1uTy
# DATA ipdsQgll+0Rxk0nPxdJcE2U5JKrM1g93tsjnq2AIbt46at6Up++MXHLefTapM+B724UPNx9CPz67ckfIDeH6ySwq9xDqe/54Y4eu
# DATA O4X5KLpsnWGKQsEf1HYqbYymPU4NGx1ue7QlXvaWPuIHeZRr253ltAYSlD6fD1wWEJe0hEAC7971uu3+LD5WRNFcqxFZo0ZprKop
# DATA N+DUHPo95HFjJwqnlGxFXZ4Ul/CAfwd+h9NCpyGaWGVd84cdewfBMXerTSde8lZzV+FN97jf4RYjpbEbSML9vSj3iDSSSEBij09s
# DATA UivpR6keGU1vnI1ah/f5k1Lq1lUa3+d2hT4BsgHCbC7FB0f5IHEu9k4wO4bRjNGB0U0Ls5fo9Udb2xtAgvBlygbZVVlgqLlc5WMB
# DATA 2W3QO01gjtuwUC5RMSuLgf1WxMs98mM+3fNF+VZCukb6ncdbT7b24gwr0tuiHCu94/lgunB0qUws5Lnv+jwcjRvBEPTvUwzv6Y4Y
# DATA lrxOrdqv7C/+yP6035QIVzT+h59sbH9v81Gc3KUgbtkjMe1gE9uE8Z4Z3ggDN6ww0PaDYn2rsDJApjd0+XFfKqcfTJzN5o3vI6lb
# DATA GuYbJTF2f7UdQO+afC2uDbwAUuWW7qRioUupQpIKUksp0bU05tooWq4pSRWlFbmKMMVL7Dp35RDoiOYIk2FPiffI/koyXql288XR
# DATA WwX0+WoGxIXbI7b76SPsz7d6k2CnfM4ivpnk4rImqGUzOvl6Sr036Z1jGeRWDDKnVP5e7HOkyy9PGVblXs+UTep8srW7C1r2+Hbv
# DATA dVeg3jqm36Gq0WHOvJhyzgcf/2c6AOUNKtJNs6j1w98Ri6OGNNAHf2v1LFLATwPBiV/pBYH8yFPkfwu4nNEEeHPyCP7VeRmg+LR3
# DATA QumpsQ3CgZdu2ewRgiCFKDKMGQ8GKvY/rcv3ci6zAehysrwEi9hV00IgzQZVBQhx+JrRiSm+LijW8tNKAbd9D0NH/iZjkVF0sfth
# DATA 20GO3sm0jh8y7jF/9h76Mu2hawxWbHVfWtGdVlfvno/mvbdJLTXwYZjGqyusE31MaMZIMdZ7kwvGhneEq55NLXiJ0MVGA6y4QDXJ
# DATA mn3KEkWnAnwKWLi6gVaaGXjmn/aMi/qMlb+0m7DQvnl/EEZs+m+Dg1VppowINX4zE3PFvvThoGAkWFQhcnvKfXxHun3PVnnNLiUM
# DATA RlA/3a2hGR+IKO5jMNnwROZ62KdIOjTocSiBjWIghEkMvqb5j7hW3MY+VnbgK5yd8U8rWU1ZKmZ/OQ1pqj2jrg3aRCNWkDFKnrZY
# DATA DW2hzs1z3OynvbfD07PToiQvOqNLkMxFJlxqsmY7UyHqMet2OldX0DWoHszq7Xsr+UGeX4PY6Jh1wa+k2eNlKkOOF1ADuwnw9W2z
# DATA TznE3mxUZ0G/Sg/pAy+m/qRPKIW43eJMMV6QFGM0JcOk2L7mQ1WaEcLDFkDiDbApjJIcmUZlfGr40pjbKNmLtysrpOA2/ZBdIj9D
# DATA 4p0vQCG6+gQZPMqLC9bvX1563TGCPY1S2bzIgJ1Xlem56i4Qnoebn4AfAHjZI6AsGKSCnvDMYdhKPZhXXymcUVoR7oUxb/FWxEm9
# DATA s3In/SpJPS6yHvgbz61Nnn4tqwYuwSMZk0cNyCVCtmklTefO5j97DpfLRyCpfm9z14mPHubQTHZnAEWBXmwIGU7mUJKXbXCtl+jI
# DATA PTH3kVFgdqVta5ScbE1wdeJNupVVGg2K27Bujx9voRExNuRbCnrABKHQUBTI+iYH6wWQsLalaoaosf9eCX8ARE7FhYLbBAt6cJ4P
# DATA nDqMvAqZGZH9MvKFwAlrmyPgpHV1RBrktmJwPLmaRu0vzsZz8QLOLWmIDo0L8B8oPMkSuiRwz5rEGiqV25RVuFesNXUx2fDd8MUg
# DATA aOaK+fPZaVmF5d9fQ47b2dxGuqDFuNTe4eUjPy477zAXsERzo7/mxyj/iX1allnLVME2sVgcUpMhHL5MkzBffX8bgoaYshrJyu+8
# DATA 2m+QeUmqP7Bbz5pOz0dHWhGmdF2dhK6rmo7iG1N/R5oLUiThkFIKh6R+u0xpoyOGWWSPlDZX0Gb/cEcP1guj2fz04eOvXc0tqh8M
# DATA vylQdovyl4dNF5Lw1fHJ2eyVD5VVtl18C0SgWw5VUXbtIh20LAfTgr7n9iG7va6iCsTvAxKDATfqkqtFR1JsIEXrIqySZHycDWBH
# DATA 9WDJZ506wN3D1LSz3OTbyqMbrPQDPjgdHsnU6s4U7AI8feNpb3peY+undg5V7o807U2EHkYP0xb+5w4wkleDt2Jo4XWxtTXCGUmo
# DATA gku0eNWP8gKVo6ydYVeqf3Ha73R0fuprIROKYsymR12PDsChBJVvAWlwlK2lX0U0QIgvt1lgbBXsAVvO7gR5kTQkeBP+/kybFiiy
# DATA 1KSpOiazl1aBwknDe6TNJi3xqjwKDlGLMtrj4+KM9tYOAoZfuEOqHAPz8Zz0cxxgioC0ksJQGoJboUpPKO/b/o1qisHvEyK5UoCi
# DATA l/Jgw5uyfmCUx5I8e00FMuatINdfeGAK+R9/97VyQHg7HQ6E6czIWD9VvI0yvqtfYS4jGVk8dKm3nfQJxJckMBeW0go33hiU4TTh
# DATA go6KLFriB7XYw7xd6HGWFu72djZj02h4pjCXAA0bAoZoJLRA6SGwvYpLkcUKvgQvPhMWPEtBceiECPPh64FhA+Z3dz6uC54qxnXB
# DATA 3qvnRRNY7n5Ei/kuXllFFqA01oobGK2oTdqSubDihh11Xvy9Ocrme5G4aBeguTr9ZTHSSwX7VYFxUQEuBwEQTaZf7VKXx2tuQkcd
# DATA v93xulJYuj98CZ74sJEkKgayw/bW7t6rF9f/dThWJFF23sHZIvW/KzhgFKzte3TKuOEvD/lAmAfgy0BH0POJ0F/Az7y90GO2iotD
# DATA 8Tl0iYH9npd+xgzXfry4j4cCE6CdS07hvovYkPcarqZ8sYOwrA/V2K6UcfxdJsgdndbZBH3Y6tTw4o/czDZZZ1zhO1Z42Qla/ZoX
# DATA v5orT0FHv3FPnvc5+oj9ELKg4zzxcGQPwNWK/6rrQN6kmqBQbLqC04NIyAHJtpc4o24T8SjPdf+svoaQbnyFjfVi1xiqnm97CrQk
# DATA ENc906X23YtjEHNf0URwr9Ar6RvrDaS7qXe23/VrWkU/Bx05aWVFq0WKWVJrOZsdvoa7TWy7u54d1T2mxg8kPbyHFUFABWFziSHu
# DATA u45XsRaGn0RBP1bbSAVlIg5o1vxHCcMQFxDlrpv7aAjWVuZ9kLCZFbZBqxGMF+Ic44FSuUqBIRwxsOdUn06LLfLRcFTzOhwb2VIG
# DATA toS9nqor7TyVuJJRU/e8gtMiMpwBuvFOTsbniKuW0kC6t3CXsdGzngRMGZamFAyb2MDN16smAZqvSNK6UK4i8nHaJPITRJbE0SqB
# DATA a/AAE0xSfbRl+e+rWhdxqFkU8PJsMCW8SPElKQAZT7Odj57vfhb7jHi3ei3bajSkMqE6oaNLzZDWRkAunwR2Jsein85eH03n0Vt+
# DATA TGHSILP4rt/86jHsjI8eYzqc1Soaughey7taVEkiA/Oifm9/FC1WORL8VRbp+plqutAXgm4HC9QxRkEOX76a+4wWgABaSImB1px6
# DATA qa6AwZ69zWIOS0ePwbWGh6IFZpiD1sNHjx9Lno8zgEAkuAMF5nN8NhIUELulpAqGuIQN0puveYg90En7VVEqT9chU7QFuA3UI9TG
# DATA Sd+OuoRaaX+h80d3oh4seH0G7w/8VhC9BSPvO14lsX4U557uh/hH1+h6zVteE3xNf3UTSlTTYt2rgARjUenjC84A2vCq8UvRG1Ns
# DATA jZLkrRSmcBdM9r4aH6waL6oz9FEBDO21GQt2P9u16QqIptlfT59BxNLu82fPLkvWkA+GHJ76Ebm7ouYP+Kh94kwolH6CHSRRwTKD
# DATA gD+CvvK01+a924mGudjygVpYvUlphtO+GZuoXtnYA5M+61p2VWbuyocscUYWHq7C07PwBCVHs7H39MnWw64xJgO/7T7f3vjBxtZj
# DATA dCfXPkHfyHGreuSiY8fLzooZ+jM6enrDYDH1u1tgOLJHMahSHzNxCpZzFlfql9Z7TT5ZDSFdXUhr2XGMV3XhMbJAT4UMmmxZJFSm
# DATA jtlSzGKvt5/YvCUzp40CwWkUe9IN4xbdCtepa8zlwSeWZDCWCmH1KfHSN3xaFxYmFAp0IQmjyKYGV5npJeB1cWuzDP+2Qile5zx6
# DATA Y9rrqErIl5Kfo9gfVj4Tw4Ip7bxH5H3FEO6PNh5+//kzAmstC0nn7E2RsJ5WAYwROBItdUDu0POMnK/Ut5ElOqkaAH9jc80uuCN4
# DATA twOH0xO4jZTd/ONcDCpXtsvqYhM0OOenowFIWt4G6k0hHui1dZ6J9Q9SAPqqkX5KNBLvQafgOmhVCA1BkfumdQmCYhSpFORS7zpK
# DATA NcQ7rginpBwiw7/WyiH2nK729UU9VkeYCaEpO4hyLdeT2gEpvVg9IAXzvLqGgE9spiUZt7PcKfAuyRzGEG5DXbjgcCRL54nUJXbD
# DATA BrQAowb06SZy13sTk08SW5ySRyZmkdQl5MtXqsZNKP4QqPBcbENKc8HhlVN0qxl4h11xEfCbG38+ABESbK4NyE31RqAVG8KiNHKH
# DATA WYcUaVtySRYKus6B3appT8xTLMKhKPcHr3FO1Tf+y0q3Up5j0od9tgvueUoGNNvDawI2S12hl6ELEE2RcmsIoumlGor2X1nxI3uK
# DATA VlKpcdJb2gasJEv6NNhqrS0RbddWDR1tl9KzRiR8aWLWTlAyQ4nbtGXiz3nvt2vvcpQu89B3yPAns8/YWcbjodmbN284hA03IZCt
# DATA 9E7FAvDianHMwhCD+aV9AX/LERJ5SdL5oNigdzumyjjpy7SBPDV4A3/jgfOmEMvsvocZDGo1iyJnO+PDjQ/oj0sdg2V3E/Fm48Yb
# DATA IB/eqq0tmkH7hba2G389b+U0DCE7dyaBnVgmAhXSENweC+iZpweVG4TymB0c4uYPpS/aOTrL08uoiOccSCVSlEHlCKtCUaKmk9pH
# DATA n6IS3+bdL6PJvYQN/Mp0hNQkUEMipFiSX3K5hpmaUP9YrQMdTGv4Rr2hGSpp3Kr2pIoGz3qeiHzmG5HPaHT0oixyw+2/KEHnbJZM
# DATA qbNoK3E1P4YTMiJfucI9q1WSUjw2/5kX17YASgWNguP47mI3kzOfjgnVEoLVUPTJSuKOnLw/mbyC2Y46GwiphMMZW7G4aJ6W3dVg
# DATA Dww2vt4FKck9vkSnpOmKAn0a2S+U8HEVDho1+4MXISHyJ2cLF6+CQE/FCi8RvMiVbxFS3LaajLsKAO8cldToqZkZt6nzKjeOvZ0N
# DATA 0Bg83HPRSgaiPGUQd5cakkoLb0/+1UEqYtVnFb7hb8ylqwijiU8V23EiouMsC7kexKaDKEsRkmofRPnbvUUXQHa+eOK5MZW847p0
# DATA q6hHFl1EIGiddFidd5KhxE702nAnbNPjew357ZY/N4ZJzFSF5a0/CWVXSE9ndA013bf3SXfeXVqeE9osbt7pDc1Mx3Rgodqf59UX
# DATA dTn9pyI6S2WCSJkuSe8OTwy4gopA6urbubeSjVWwFhInpQcG4xEFg/lHy/90yTeKx+PiWvLyTX/F2747Yy8HnhxnlhdnnRNxyUQk
# DATA 7SD2RiQj1behdB+v0U8nNvqtNGrhAQhF6fQxwftGMEr5INjVxWN32zJxvaauukYTMi7JtwlhVPU0RN0rFEcjUz23b+v0N+4VOqko
# DATA UCM+DyW0qJE8MjRmmne93RZMvFqiEg3PVYaSGIAmgdTBalxFbDMPn/5gc+czDCn/GNDG97K8jG7Z4S4+XvGw4pWMF4dtnQUky552
# DATA 2yfKtSQfL6SWpQP+JnmjFLhhGY6fxLmYi1VCn03wpsWpBE0UmJMlSo+oaCNcaVF/5oXCjzbW0fyGLZkeyHVNWwjDpZBL34XcQURp
# DATA ZNhnau86/Q4kr4YUklPakvChOSeB3sd6KratwGZ9FxcII5fmlgyX5PkQYIwo2tqcVs8NRx4Wx6FZl4x01NdV4pytzuEqoc6mg+8p
# DATA 1stT05gYi6uHd7H5wzIIgQxAl6tU4BbkG6YgkxGmTJISqfxgaOenosVZjoNFCb906IoaYAOvjXHT5d7XkYNMELrFzVUN3UqFj7wj
# DATA DHYMYPyAbYJeZMkNdrc1uUvyigONtHnegqP0pOY3CowS/ZYliyVVpULCqvXIMzQXdcwbOyn1zK9IGWd724iB9vJ3HUEqXLhKHECZ
# DATA jyGCskHemJQvrw/nZ3QGIVP1bYtLBZMhSso8rlCF6AozwDdnM7Tb2M6hjo1lVDQgSPy8CuxjxpGwhrw/dhAyHHlmOZdmGZKxVfA5
# DATA 1A0qxOroZJBlCB5SfAjFnBtwAHVR0ybIUlQPjB5HhaNUZWkTJsBLuMKbTji1mH3EXgDcNXvjTgYEWNSRyvoohAMCxa0xLLk18xx2
# DATA PIObOxtOlZNwMZfLmCtdVXXtwr8j7TXMSkpx7YWg83S7OBepDX+HkoEtVCZVaMKUPJ9USl/lO8WeUZFtiPEWscdKlPNuIkvKXh22
# DATA yrJIkfu/CYACfHm+olUxVtlOme/Cy4qa5CT1rkAyGGEjohj27pUM59LkwvbOD5jxaYIqpJ4faDKhisizg8sw1kNvqGtvoGqb6Epq
# DATA xwQfSF0zEqNIq1CLxebqnWdtXWL/spTFU4RvUTl84TVQFPoGWXy9e2Cj2lc20q9EeGiEn9s3XvhfYQdKt0rqno/PBMXJm4zrTHUJ
# DATA aBQjd4+HR+xGPOzDh8PjIUT2oClH/RQ0KdP9+uJN4rA7UTLFJ6q6Tifm47lTZM4GJ0avX6/I7wN6w/xfUjG2eIh1GSnDm1mW2VEs
# DATA k74yb7ybu+lRElrryvBaGnzSw9gy7SiMLRfbD5YTKB/i+kT2/wSHLfUCCGXY0E1IlERxShD/s6uiUoJDPtx5KAAc+71ci/AyhJVx
# DATA QQupX9gBDW9En9iehJ6vDoLrzh1/AALh4XDrLmT0tzQKkAAWAuHltOIvIV/Xy5PxYT27BW61lw1E/uuc9E4P+z0q1g4zwDVMLhce
# DATA QkpXG2KogGmra4h4dXcpL8K1bbexi3VtG9k2HRgtMY9tAysYkMEioE9PHbd4Y1wWtS4OW9o3wyOlntuPnaEC358qyruk749nqLB6
# DATA nBsJH5GqwedaG35VR8euZ8FUj6IskFq+ErrYz5QcmeQ+RAIzuQklxbGE512ReFa0+TzpKzEmJ3eZmdJil8FSpDTe8WWNCzasarHr
# DATA Wiu8nyWh2eOvi/0QEsUr36y+t7m9ubOhDMpf6+XquvcPZ+dXPeJSeRBZIUVV3Ihu1EBMV/SgMJVRmM6V4iuyqlcf9D0qvGnm3qWy
# DATA rFzaQ6oM0sd6EnSfAYCoj67r7B0FUvJVVDuxaSOxYWl8Fb0mpKZK43T7O0EKxWDNglCxTT7lqsjzEniOeOO1hY3JEPm2eYb+tNyi
# DATA Gdg7WcOFHvW7wbokffnl4syNL/bTcRFLuolwkfzXerXMmMPrQ9Bjr72F8qaL16rKwmTTOEtkI+iD9d73Dn05X+Pv31Ft4KsMgmn0
# DATA rh7BpBU4LlOdHpdzQ9ZKBYKejlgbaQhBhH3t5x8FeXFKrlIv6e/WxvTlGU72M3pTV7DSnWyLGXjtELTYwMZrQP5AoYZE1rCLGRFG
# DATA QAuv0byh5gszMGCfZy2bCBlrRkTzbk8aq2fNpkZmQ81l55lVJBR9wdJmaRmFxAKT0IOZsWrW0u949ppTdvus1h+RgJC9HPGEsTAx
# DATA h41T3hrO0TU+k21TuYOGPDfVJjJ8mCDY5Dv6B7+c0YbJk+nF8XULOx6dfz7AsVKAnC3oM+l45LZDL73sm84hAN6k2EtYxoih5rco
# DATA yUstczJsjqd18wpj+Ysz6MyspnYnEcXkVDbs3rdbAXsR7NNonjyR05+AhjdbjcJJkDdJZWps5188z27Oqs1XODnyfc9NYb8GjgCQ
# DATA 8afGex2rhtD3ftGceDaT5JwY4wn9cMYLvQXKZmUyBY9rDc3MTVfBZs4j1rGyyNCVQA6JOnCRUQlhKvQ3Xvrj/oBcjPfcDiIRzOZw
# DATA nZ9GHVoFkm+Pq01vg8o4l9JFJQiwJ/VgKW1n9arAtAF4cSV8om6XVF3dLq5Gtyt+Ctg1kG/ndeI5MGF/8of7H3In2kdGS9manL/v
# DATA Nlbgf6D1oX/hf96/a6urt+/c/sA84+erqx98cPdPaivfxAScIUoFNP8n/2X+L8wYd3GT1Vw326uNmySy3GzvX9wc9m+2b5KAOAc6
# DATA A0fuZuMm5daAx1/+669+9tXffPnrr/7qy199+Zuv/uqrv/7qZ19+Ufvy17Uv/wH++v1XfwnP4MmXv8O/vvzFl7+Hj5XghFX8n/D6
# DATA 7778Wyj8s4KvGjX492+ghb//6l9AkS9/i6+gUSgKVf4GW4P/+w08/e1XP4du/DX8+6/gQ64Riv/+q38OL3/55a9b0Dypwm62L26a
# DATA zC/Qifs3+mMCnKBUHQ9evBjdxz9qJyCpdV68uDkYwX8e3H8F7g8P7p+C6wjlVYIIGXxJWjh6T2/w8OPj18PBGwRggj+NJg4fvxn2
# DATA 568gN+dr0I036UfD2Bya4BsE5GvV1fVqPp80kU+8xk8fci3NXcy2NpyfN5+NT4ZH50EDIsw1AXq99iIDLdDxi2y9xlMePpyfnwyC
# DATA Z8PTl94Tcsprr9fGhz+G5ZdXI2B+WPgQgA+a0Bf1COFfmiyuuafx7KhNEPR/o/Z6ODsj6Xk+AJv85zVKsgPSMgD7gDz3ChjSK1Cj
# DATA zYilzl+BhN0D9lqbnaIAzpcSzJNdQ706PAf2BkBTvRkaQuZjZK6t2u78rH9O3wJsI7iLAH8WzFoQDFE0P0XoSeo1bfUHz1BnjmLS
# DATA MfqpgPfXPzsbgjb9NWSTPB3cX+ZC98kzCBAscRiQK49GBt09xt/LEF4GxpFlfN6avX6J70g2xbKnUP0yPPz229MTalXXRKs0ezUY
# DATA zFP14RK0jmazK35GFkXzGS8FgvVHRX6MJfCCMJg+uL/MBeEPOgl4TDBJIW0RUibh55pUUO1wWE6gSurT58OJ7s23kA1ioV14gasj
# DATA ++D+co9PG7aqvj/EC4o3HGdExGr8VYE6Rr3XIOsMe82T3iFPyxOUv+Dx8GVPNh+2UFDfU7Aa4DmmulSpGewfcG6z5XbB2AAHuCbP
# DATA w+K4BW3ZHdyPb8bTz2ltqOgy9EcmFQfMImYfPzXzc18SSrmpmKBVCb9gyrT6YO9VD5ZwgrK1DZ2DLQ5/g8w3akH1qw/uT6AY4PTj
# DATA bj6FU/OqB5oSdFzuNyhf4Ss6AJiAkl7japC4ijt13KrBt3D9Jsc7kOjhtM3xiJ2Pz3Dp8GOj8DJHF1qdPLjfH752/WbSMAt3Bvjc
# DATA zYMD4y/FRyCsmmYOB3B/RmRfmeigFjREjkd9ONVefVUWbRn6ivucZzsx7fKAJ33twVNQcA2hY2cTmCQgLaBihU6OT3C613C6H/ZO
# DATA js7I8AlYe3SLGPTYk7xG1L7WB9dopDjoQYgzDOtlNwcYiwa8lP3BHHER4SYCMvAZni3oOFqYCSKHIJOOxiDqD1GZzrN+lf1nx7uM
# DATA G+7B/WO4EuBOnPgnCnaXngrUHvNtA+t1Ga+gPij4wKy91xWXPg2/2SDK/qe908k6yv2ve0fn2KHa//d3tSv1n1fN9HoZiRKeJ+Hl
# DATA wPRds3/k9n/k9ou4PW/LazD598zjr8fiF3P4/4QY/Hvm75XY+9W4+zfC3HlH6uFbhv6P5wQRwV/MO4HSg5e14aAbhm2yWhBaJO5u
# DATA +KceMso1PTfM8bGEWsLYYVuRekaWSKbgaDgl5kuKwGAiaHpIpDEseEZquZNBb0pJA8BSOoCdBUAKyIBhEICHD5kizoagh4MRIH2c
# DATA 8ZChp89n+AlJW6Z/ZgTYguPoR0YemIUCAYsD49HJeau2NTcy3BFmJ0eOjxMHbIs01s48bkSBXh85DKkpqYu4KE0SC/Csz2aEmFTb
# DATA HQw+h8STEKMGbmHGSPFqcDIhnRd2EvD/j3GVUCABq/P83I7wM7AUOR4tQwNJByBdz0ZW1DxEtypQgNY2JaURTimO42yC0grKmWYX
# DATA 4h6fkQwDBTBZwxiFJCAPMyzTOzmfD49IuoGxDaZz9BV4CUPooR+HcaLDukBncfQ5qU7JRETqU68z//Fn/+tMxoraYvIvmh1BwE+f
# DATA 5Um1Zq3aQ1z/Gtn3CVsDBnaOI5e68Avs6mtsYnAKK3VsKiXNLZz13hBo0cmgQXIg5ktBQZnnduR6DmdiTosN30AJOyM1CkGQjTV5
# DATA 8AhwlVjMw4lkHzZwsuuhb1zQNd6nXGSGQjh0FU45UrijAW/0V+MZLy16L05JxP98MJi4Q907OkLZH3SBM/ybnr/EioaIxYgQTzSZ
# DATA wD2wnlkLtOBU7oxWDYqDMYtSsMBc2hOFlU6ww68GhkjA9nmC1GY45yFA1fq4wIyBbo41+HJazakEdzQQc9GaBpXZqTimy4u3kFvQ
# DATA Y+sANUMYEfT76zOBqWEgC6zQdGgiWPs97GKr9hESH/ZhwCWZIl8EjyezXaEdjBSjd7ylRNq/9jWnGrOpdMOpKCZ/Y8L+dWT99yDq
# DATA +0ITyPu3Lg7Hb0F8+QkmyjmkXdqEJ5f40QVIPBBS1jwcwF14CGr92SlU/eoS670AXHvYDe2VdbSUvJyi6qf9ujetN5sTSOU7zdeP
# DATA xifwCT8CuSxfR/rVXv1g8nZ5tXXvbo3fYF35OvqzA8l/Azkje5P2IezAz5swtv5l74KrGY7ggAzn65hFoHmGTqog6w2a42OA0Z23
# DATA W2trg9PLXvsV1nNBZfqYdYQOSRM2/9HnIzi77bXJ20veJI3haHI2b7AfWAO/QF5zQV2UtkzJFv970R/OgA2fw2tq+vhk8HYduMXL
# DATA UZNcB9tHA0xuvf5jOJ3D4/OmnC/zGO6nILQgX23fuTN5uz5h4aANMwE0s7baWsV/13kF2quTt2A/gnDpmpq/aKKReIDfizfTMF7z
# DATA WFZz2usPwd2CX/OPBvSA16P5hvt07+7KOlylwGbVnowpS/d6MI1tvMDInLTsETOz455cqG4CmRrN2PMq2g5S1T5JqOg1Doa9Dhqv
# DATA Dy6igdLwdQW8xaSKNqwMcpX+xRg0PHAbbLfu3jWjkTsgbI5jEBBmTZAHh8iB5FP/IW2K4BlvkeCh2TBh2bNTOBbn/tMLONq4Y9q3
# DATA g0WlUrD3+bXZy7A0l9wPoNf1fboiERuHU3mQq4e4lOODPNrDdJNur66s/FfeprsHm65gd2HzefVz7LYu7tzWB2rjms122wwi6H9D
# DATA PeT+S3fX4GiuS1fpb97EzZiIwLFrzl6BHfTz9sqlVx3I6gcXpnMrl3ZC1CysfrgCdcNmA4VSmyQnYFOXdD+y5/vldNhffwlkqHWb
# DATA RuYdk5UVLt2iIdlviogBVfMB1hKef10rBNFeHmN+B1j/i9I1MqNbba3dNbXyBEK/BmDa71/oigFK036yUmvdgU8uX602Xq01Xt1u
# DATA TISEN+fjCXz+apWpHzeH9ysUk7miBuaHRn53Oqmvte5g0417rbuv3zTutvBHDhR95Y70VOYkXz8BSQi2BKpdsQP8FkgC5fBoNFsr
# DATA t+/Cp+unvbcyhtV7R6/WpVOHYzifpzDQ29TptWqdW2Vy2rgNXVujiceurX64oGvQl7W7OJ1+29TybW4ZGqnJrEONt8MK/S/pZFzi
# DATA BJuh3fvg6NUlKJQaoOSwu4Zyrq2r8yobpHc2H1/ynfj/Z+/deyQ5znPPr5KGbLNH7O6p+2WaQ+7wJumYlHk4lIiFqD+yqrK6S1OX
# DATA ZmVVN1vjAST5omPIWB14F2vA2HOMA+z+T13oQ1MSBRx/gZmv4E+yz/O+EZGRWZeu7qnu6ZkJQZyuysqMjHu88UbE89uV/Qo6opum
# DATA QjBduVJCRd7lhGmHT4Lm2GCf7iKig5Qf0rl1tThwibscY//sNEnGUpPL+/VCVS6X6q5bcdm2rOY+2hfvheZlU/OypnlZWcxLm2uV
# DATA EirE0nEIc4l8gqRfEOuB/2jDq5ihVf4+EnfIublQbKer3h7FOnIZr/5dmsA/LJoed5ylclBolo/26Q16SJkGubE/+CzpHfx4T3ww
# DATA SPcBG+VemaV8QLYHcpoZvaKLdt0C0ykh6xD0kKHwyUfYLTmd2M5xT+mEDZZdvtfDP27vG/ve+Wic3in3pxH+W9W/SQOV8KN9WA54
# DATA jaRVulhr1mRFWqujIejd/cEhvGTOkMyudmPxhnrh7Lcq06x9MlX7LXmtmUqcXxdahefL2kb3jcFfyJp6KavWcvfyOm0elg4pH4WN
# DATA G5Ofqei+F7q/uh9LeVGEzjB/F7KOJfdwg7LEJifMCnequ6jnKJSd0i5KFt1GFqNH+9142nvojSzeqNOQob5YC7HXqM/D4ufYF+vN
# DATA UX1vdHyHs/89eFGHvcVkyi37dJ/v7o+gRNF76BsIcgUB8Xe/8rQ1D0+5vd+3BtpL29Ry87mOTraG/6r4r0HTqlBOUj9zBSA+u3xz
# DATA WWGouwGGgRR6Q03znfHsSPNkpwLNW5uWVSVRWbTaHu07v2mxrqMbQLLYSbhbImMNaAa6gZ9DK0d9fmCI9FV6g1yzxbYtVyN/8GuW
# DATA eB3pGcw2qaPITNPj2O4l10oEn/Non74FZ+1VrrJe8k2ymLNoItqxZV/Ntwu0wMrSFihh6abCh7nOSs09v5+PTJ1bUwdMymT8qC2b
# DATA UXptoard0emRHMtkb3UHkzLpRW2M7iApszOXRhkJ93X7e87G3q9bq9k0v4p2K9YXucTSrvmpKx3wrj1ZwDFvyfyYw8HDDcyNwhwF
# DATA PQfmTXD1PfSzpDgfs83RNg8dd/e1UDC9PPSMKBf10gbDhD4Lfx+igPngBpUkVzci963Cb7TpFhuEP6bk++uotJmBlo9ldOwNzOYn
# DATA uB0n48OHBb8BGkh8WPSOqGm7pm66AqroJHKarzOtxuKkckXT7MQF29a2pIWxtWAXFLtwNQhMkJFOCvnInbI3zyrXpKfUppBldNF5
# DATA 08Ph1CSfwT84GvRw7PyHuQb0JwoijMezR2huD50f7DMx3f25EecH2ftq5zR9Pytbqxp2we0GVeZTuqEfcW1ES7kfjwZQC8JyOypM
# DATA nO5+8sp7g47dQ//+ZDz55JXdEf5IuPk2j7zExgw4/FMvmyqb10fjS3lY8EoVnVYFe92+M8rNbqUJm0nUec31ID86SowrZuKThVj1
# DATA h/tlRucGBmCxyreyWHqtz6sDdY6v5oacW0NmKpv5J9FjZ97qwkx0RXXYP8aaA860nJ5vZRubepYcu1K33Wgt+4mduGv/NdNBz+jC
# DATA k/CKreCR/GQLDl3kMD7G6QT7wZ9A+zVQBmbsKZn1dFomeXGHscmNoxtVxtk6W+vRPmKQPJSeXDvwO+Xbe2UZGz0fkWc0qM0Axx+8
# DATA V3KyoZhZOqeS3f57XLZZYs3ymBukF6cP7bC7zJbVGm07OlehH/1vWK4dxDueidZAt3br4Uqng+9pqDbY9xqvQr61GJtkcXSSyqKn
# DATA MTjd1Wzy64zMT1fOPwuNssqZq5+V+fmkc7rUpa+WudGFjDFrrK6Oj//y5VPIKhcb8jPEDbNlwWBYPS2v9K2Pse5ZKfbB1/25lF89
# DATA KwXz2Zqxi/WiVpV6IXm4a63clfERt4y6XmRUb2eFk5tQVNRNZ6aa+eFh89RvnFzpRJbMf6QjR1Vy6T6WJc0U57B6cwgU7GHZncWi
# DATA X9E6lq2JSeDf3P3mHd30gQ9xn+0mHmNXk3MZZeP8gSyKDJb8YqOhp3xsW9RmuGsXo4oOD7WPpTSN+eG5fHWlzusVxAowc8MO5qcP
# DATA 3GyjeNOjR7kVQ7trizsE8SfCPq2xrH1yX96d27dx3Hn/tLo/mR7ehmuydNts8OIGojcnn/HGUlSCjxL/l2Vf1vhINwDiu1yMtCPL
# DATA vk/luXKFn7F0LzuYvlEtVXu1Njc+YlGWsieyW+j9ciMqt4+qlZPWtyu1k3LpCP+2vl1u/Dj3cL/Sr/ar+jCjmF8VTTFCJk+fyBYm
# DATA 8pjMSwomQ7O/TW7MNmOh4nbO+Ivsm8t215nNT+6qv+h8J9vR4/YAJD1ZCz9zG/C8LGmXolqtHlXbtahSLw2rpUpUblX3qqVmVK5V
# DATA 8xnTa/Q6SWkxV5vVqNqqfr/cbAwrlfJeux5Vyni81DrB3/cYdL1UyQeV9PtlyWOZLjyQ9H+jVq+X6kl2cc8VfXXhpQy1VT6pVcqj
# DATA 0l6lXOMr99ptiYyJSFTWWnHJN1QqcLXUyiflSnVYLpejeuv7lXbrx+/Xqu2oWkb1qbSG5VJzr9b8fqXRyiev1W0ncbwQZLOOXGkf
# DATA wS8/2muU8P8TfqzhcrXWOiqXcblex/9P8LEQ806jU6r1l8W8trKmmu2LqKh3eELxofEE3zE1/EDm93dMYzmwU9s732jUG50qLzjv
# DATA Ex6R/x04g2bxSuXON5JyUk+aB8bHducb9XYDZ9EO1MK4841Ov9vq8glxO+PnXqNa6R3o8v6dT165nxxOkuh738F04aP4CLbn7j3Z
# DATA PpaiK9zDjpsBn7Vd2ka3s3va525LmExZl35Hrcmoknc6t9QQcLe70cjMb76VoE0P4l0NurA0d1B0hNE4223u1+AIa6ojTAI2O+U2
# DATA md6v9W9hppoPsego9808UzCLD1gfen6cyN11nLMq1eSUGzj+dAfcSfTwAssD2VqAegALZpE6rUoXM24iumiLGzHyXoHSSmM2l9rd
# DATA haSdZ9wZz95CHROz4SotlUeLbf1HbOqfvMLde+gkQKGSneRj2QAZ/SmFy6K7r7stkPufzpPp2X3ZF4Cj1thjkN3rbr43ncZn+/3p
# DATA ZLSz/Ll7wyEe9Z41e/n+IjmjyKN9hi18n9sBEVuZW0LM7ZNX7vgRHGFT4PQsUsDZ+/HxjgTqqOQinIyD0jihjF23rNy3oocUDsC/
# DATA GoAK8suesvsaCbKvv4Os3vEi9Sq1zm4dOH6xcFzwUij7RG9EOxqLfciG8WW3cMlcQVB65Y4XgTsRj36qpoHI+h9Ej3jkuXuEWJk3
# DATA XCREPv7IT7UcztdkGyjtQ/t4qo/bHw5MXuTSn65I/67Gm7UEQhr9MwvIctnCLTZL0tLnIfHFSMZnO5w833JFkVAK9093PnnlG+r5
# DATA /eQVBE3RomRIGOw+7zanM3Ajvx0UgjyanK4MU43RC4c5no92Br1bWWq+Ox/BTbUjYX5CeUH8um9zM/doz2wi3VFZOAauuhh40yev
# DATA 8OttNOfB+MAec9EzLq9ksZ9PGf3vffjevu64/Es5HoLvVIGL3qQW3w8YDrTEHjLgRywMfTT2G5I+/c4wEd2NT16JJRvife7+o/bN
# DATA dMhvNr5sTYgxL3Vx9AUyTwfcevoRNmLDr7ADhSi0cUYKWi8wKrJIIRwS5mG/mqzQqHB9w5YCZxN8uZ9PkzE3NO/0x0w4y4YPiKDe
# DATA iIIh75wg0u8ZzRaEkc47owEKElIEJ1Jsr+Mx+bhP9Rn8fVs3Zu2YopaAMB3HVOj75IRgGxckAKL+mDc8MlH9U0bvB3rgAnudf4hI
# DATA 7uPBd2LIdpnNn/IibO+I0lhF7aR3QYT4lfGBNKu+8U+0Bxyk8ndHbsAb7XM/+KEtJeQ/d8dTAfSWhq/Xz0QzU+7Hwnd3OMdJHhON
# DATA rEPEr3if2yQ3u2dF9FnC3tY3Ru2+NNqdM+qCumfylZ/vfAMV874mBx2MfuZ5o0cHNqo72eNLykbqC99nk7ONrLKfN8gOJEDvglGN
# DATA qe3OCWNBSvHdaOntd6If7O/LZ2xLXnKHKyhYwCmTKfGQ7tVLjEY6l0Xs3bJnXLa6fejz457dTJ7bwG/y/U2z7X35HvcDfUbDki3t
# DATA qdnOzjOhMCggKSUt/JH+l6/ebsErX8cnn2UVXG5JbbHhJ5cp7uHVRagPowxdKCxEBrJgA3zyyrKdfH605HeNmHzUCEgxaPBZfdDf
# DATA bU+s35ZVUTl549dRY4Jkarye/bIu2ndMXD6hFOgItofWNheFVTVnRX7aCJjaY7/CvhsfYjJI0ycSMz5y78XFQi2zrWVFvTpwByqW
# DATA 1yxWm6zemLpj84fmqhuh5ZvpyfUGjPqYW4kxJrfY78XuXpvmd1QT1WW/ZLIoIUvIb2guRn/1V4g1KwT6rxGU2WaT9yY4gvAWMm/H
# DATA ZTEaQioibvaVuadhJTHhUq95YgL3lQ4ir0EwU/OVDhf8qiHijRQBwnW/08zHJquJkhZATP482rFRu3vXxoSRkoBcFXD5dveuSQrr
# DATA L2/RZT28+U8kCtrc5OMtTcurr2pBGWOHK4c2++VLZu7w2y29IwtW84O9YykbkYzikZYhb3CB6G+3zD2F4UPDkloqMUxSGThQ8rZE
# DATA lzRGaUdsi16lYHJcOa5twLmH8CLG0VRTZLIN5Fa+xvFGY3Hs3Lr7utiMn7zyrjsUxmby6g7Nvk9e0aaH9H9Tv8scUJr7bPIut9Xt
# DATA VG69ygT/r1/jHCsCftvOkuE5EVdrBHGAMmYsr2oActgMAeCh5e+B8XQ7f2v2rrK869//yXvQRmiD57ojbdw6A8wOZIaD2eFg9nkH
# DATA s8OB7Bf6QHaU225szkHf6IPaznMmP+dOAA6949v3j0V1jyMbltGx1mZPb2e3y7ZiOSd3s85zPy+nGs8TbvEdpRJ/9Ti//hp62mIz
# DATA tItkjIZbqWjpepe3gqcX4qF8yx9ULy5eaZPGpqOBjmQxoQM2GsaPDTGZ4tqXmKmwBwoH/71n5IukQzLg+HUpWgi5ix4Myov20HR2
# DATA xk3F7vlj1Q0AVUBOxNoaFZkNF5gWynHkeQfjWkSvbsQ5CML8VOIhu5SwLrwf/SXOwso5376c3cdD5jC/VFa4J3GJJ3NjekC5DUGA
# DATA T7wbbyarAQGNjW7Ahso7UcHHbXUE5DyxRBvWAozsQ55LczI8f8FjzqxwPN0tZIjog7lz98JpGxv1I30HziWn82OaDTjjTFtKfkzF
# DATA pILsAGES6INpqZlmA3N5IhIAfbjmBuyIi2oIL+ZhWxdCsN6C9Xae9ZavYUFfJ+jrXNRsW2kgXpXuzn1uYfPkIPga+jYpnOcUeJ6d
# DATA xtu64ZK7+yJfri5nycn6h9gfXBQxW3LsNSlsdkJqx4pPwGay8QLujG69pj5R2wDHsh7FQtLQ3HOuu8quiFdMtn/s12UTkdXCRvJl
# DATA QxQvYrGbn+tmM0lyLLuP9rVnvy1xLERVvRCuOvDbBhG1T7l4ugsumtX9xhajqZ4R/Gy9NHLhNXW0mkjZe1yk3EOvTaTDzyJX4Ztf
# DATA L+NE5Wu3J8YqLN5TN/fU19xTLpmb8CG767ZGK0uKsdVtbppVMDyYNYOZL3kEs0GeEENiOsJ7ZU+wSadZDeXoZatmdkl7HoAppG1i
# DATA nJ5pDtzWIDh/Mrml67R+KNklu0PNXXndMzhjTsi8DsCXphKjUZs9FrNE+MUZlO9jMET/rEaj9Vp77Z9jLFybbPliKLqBdjBVO3I/
# DATA uteDcA0dY8YsSO3wmdmQ0XtcQzGqnpwIuJF2Tvl1dfSKUaqGOHocvpG7MPC2Y+wKkB/nXIbFoD6YWuP/e2miyjsqYqO6P4POAFms
# DATA UvVWRMrWeS7YphIFmCU0LMSUZk/EeQ1UIDAtRJLG2vlZlSux14cU0Pd6OY6BnUT0MiXTpIPXIpHSePGtZn8ADIZzMJzPM5wLBlKw
# DATA nIPlvN4cvgGKlR/hbdI4UtXMi3umNWRmc0GzkYOL03kTRcQHCdbvuLFR+ew56UVli036HLcmRgIyU0pUPcSikVzwz3K7opaC2bL4
# DATA 2lFV9OeskLNt7IhxVV1mTqSSFgz3KVFvMdboihg2FI64/YsyfdIXpBDdO8XPwJXMdLiUvN6PjHFBSUvE7oTjLvsZeJfYMUiee/KV
# DATA 6rOS5OQHPZxLlZFryuFq6EY6lyI/ae+JUy7G4Y6UQpqn6LGylHHk3ZMpg26IFmQqNszJdjFaOkziIWyx1PZqwI/Rj3ZfSkmSqad8
# DATA EMJYRMXpRoTpdKhzJzVirL9sMoLVODPqgjGtggeRVQpZk8634zPpidcnlGWorkqWsU3jfeN/7Ccg/yCufZH2w+yOhhoFDrmHkfsQ
# DATA UK1mugVDOMr4hU2Rv4gJCNzZmZQoOYUMUCwrYdPSMYiqaBPiLLrO/Ewr9dmM9ZmbRNck8kNQjRYTqGZFrgovCqq6qg4rVfyWp1SF
# DATA ZyUbsgnKqDNNlhmxLNJda0eSFIetxzx7pwOd2qlGTBK190Pqv/SQibALxfZj8mnnzWFMyBMP1ONqXcoCO2PtHuk71Z60U2krddof
# DATA TEeyOLJsbiuJ+gh5o/Nxsn6PeYwUZpJTW0cLctZztvidqv9a70d+SHWEKWCm53GqtrD0Tjjya8Q90bsK7EFMaYP8dj5kNJ4HYh5z
# DATA agDDFyWNjc0DdhvxVHS6RkZ5UtRPtUMhX0rdxrAQeN1MKVam9i/Gk1Otn2wlaCLsIynYahP89kTCn3FfJXNb2yISdExXgnSNMrap
# DATA XeL5Fdj4Ucrc0jAYOkjXVKYL4DKjIUewkZBhmkIUOQ9Ic0dGvKAgm+uGZYowPiuqybr5hC8r69n5ajO/gNb+o0e7jqEzOyTkd3rm
# DATA E3T+P+BqfguQzb8+/sIwcr4A3OYPjz9/8svo8W/ItMEPP8F/v1xE5/x3/PAlbvqS9wv85g9PfvH4iwhffuUgOsDymMvylaCdnz35
# DATA BZg6f4Pn8AxvIz3na7zpd4Lx+Tv8oEyd34Gy83MbmT/ilt8qqIewncDSeQ5mM+yUeXwJHU4Hf2Y50ezDZIJwcNTCmmCQbf4MOs0y
# DATA Pg+lR0y0b0iPBsfoLYaeN8J2jlxFPE4yn0E2F8IRUjM+4aVW5nctVIfLiSY801ICWic/v7E9yHWDdZaVzNXhdbKq426lSZddLj4w
# DATA VL1pd/d7+l1G9C0TdmRcM8P6xGxu5WAaADsbFtv2ETtce0/E+mTh7GYuRjF+mXt0yKRJkjNMjzCeSD6K3D6cw2dpcbeyRXMyCHco
# DATA ZTBb4OucX/1WOzSXtKxnhdk5PxmBsxMsgauwBCxw55IGwEvi3Ly2wf9Kxv6Nhv6LjvzXM/Br9VzMh4zBc/Na11XAeLwcEBRP/tVL
# DATA 0rsI8sDrcPTDOHtNYUEhhy814JtEsyY1eQO3hEpgR9MjeM9GEooeMJEM2hTBY4osW4hERzwUvMycK7VUSZ8xt2fGP6vH5PrxyYSj
# DATA gmHN2BjzBQo3keEUD1qLwZyrO8jsBSUW0fdDM+I0Hs98txg4NIGxExg7gbFzlYydTUeVjaY5m1rJ12zyX8bi34bBH2g7gbYTaDuB
# DATA thNoO4G2E2g7gbYTaDuBthNoO4G2E2g7gbYTaDuBthNoO4G2E2g7gbYTaDuBthNoO4G2E2g7gbYTaDuBtnOTaDuVenxZ2k6zX+93
# DATA nyPazuLa80bMHcldk3vclRnJuxqNnEJavVbI9VqjlefmJEmrb8BGPNyI6HUl0GpDZEC6EmpFgxGpjHKtkYf4VJHhS9BIzVpUA/GG
# DATA dJtyvT3EqkxUaRSoPY1yvd7qLJJyatWoVm5/v9yuHdUA/anUR+VmOSp9v1yqHtWaJ9VyPgrdSq/W6SxJRL1VyhJRrrRdIqr5ACrt
# DATA Sq++SOxBxka1ZuXI5KJHz3EPLNBzGpeg50iN9eg5qPw5ek691oovQ8+pY2G0nNFzGpVGudlz9Jxuq9PvtTN6TqNRL7eunp5j6vie
# DATA VGM3LlSVoGOH29xNyxxVVRlHdttwVLXEksqtMcH/fLAxaaf4NuPg9l1bamKYu3i0YDu4HT/ERdyOmWi2nLHKMj6QnRxQCZycYrWP
# DATA 3o1SZEsyB+iRdr34Cut2d6Z5U9dPcrleuCm3VqbDeQGGc7BiP8DiaGUoScs8tbpuuyZk09WYoc02lKxm1Fz8znelmj5jNcUnV9rn
# DATA 2Ii5zPML0yTGTl5ohQTKTqDsBMpOoOwEyk6g7ATKTqDsBMpOoOwEyk6g7LxclJ1BX+03rnuwxj/0v2nduWtGTDNw6W+7UhdvHTzy
# DATA MD0PNd+YGXclGJ46csGAbyP4HYBxFt9hKvWBHVDMSxZvzG4xBzRwl9i5BwYS9F0e49KWL6Y8TjjxdI59azFK+9H/bs7Ae4fS5OAZ
# DATA yxoVykVhz96AH95YN+JvKSuczeySKotT+7PPZlma0Ttildg7eeeSge7SpEAnuoVzPuEIejiCvvER9PyBsHAWPZxFXzw1uFJv8yac
# DATA US/U8Vxr8cVpxPMnArSszGmmlmKEb7HzAPpxPrpFTkRT2ZLkIhlpUnRnek7YKqnIVrrCadlNz6BLEkSfkWO5iPMZSVC8ii7UY9Xj
# DATA 64jsIuO35DCo2WW1qF9vbFdWQflk1OCNcLj9MdMzd1dkuy3lPxMJx0VvkHpZvVrl3RnEIo2un/Ma794drvv0n1pQaKdFycOd7ND0
# DATA PhF3XSXobrpUCetb5vPqu/V4vajcyafVd0qfa2Rmu8nq+7TflvTLpzWi8nrQ1Mq5qx3qq7lziFmj5Z6rCfSf+7Ku2S/01ktXZ+cB
# DATA +snmeTHPCmKb4tZ3vYBa1VLz4Afl7f/xT//VpaMYcS//j0WilH0ONhtl+qtmKVH2pE3nlEigjTYRKYYxleBFi5pqpQPUQoEyxcfY
# DATA azIVfV10zGx9mMSOZ3r8n3qsM+ofWR1a0aqWxQ8rMnuKym0Oixufl98ys5PPtmlkB6ud44yXTVJcztijl7ggvmCpKbjXAwEUVVsv
# DATA VERZRb1oAf3t/1hdQLbSa/F8h8WAipzaAvroFEqbUPZErtpTfqkxQdAnzcf0RGJIOsaheIzyNHIgYKCCFEiDCA5Q2AD+/COjzq/7
# DATA h005JVbdwpTW05eKS8G1lYvrFi5aLP/w31cXi+litFRUDhRnoTAZcS1nbCbCelmmOR3RdBVdZf0EZQE2rJ6aDqrg20cfPjk1RZS3
# DATA I0WaXczi3DjoXYZWA4zopy8lP0XXVlBZv3zhHu6Xq0vK9vFaVB/HWAWQ3V1ZF3fKawrH6Z1QCxslc4iCkfUL9nWJDvfjnkppJKIe
# DATA S51pLGCnqrbnZgOdRMgdg5lqcnB3rP+zUCeevnyyZFxb6TzNCPR//2bzEegtDrLJVIcETwd8JHY14gU1FbW0pUnFQ1Evj6PRHOPP
# DATA EBsHuKmY8snM6Oj7ajyaAQYmEhkG2mxY4k9fErnoPg9N5R83bSr3J32I27PaxyydrFvjGN9BFo2oZUPNmC5GHk4ORBE67v0o5v4c
# DATA U+NTFtZU7PEBtqHwvAFziioVsNThaVC1GqogirCKFqBVhN5CU8kl41IFlDcC1aPpG4Huimb36xDGMb5Hqykksw/jE5xMlcrIAXoi
# DATA nbgtWCP88zTsoJdD3CXAuYMr7RKutOA5e0k8Zxfldd8Idcfc/sv12G6dc2MgnXGrJizKQ3FqrSR331AVyOdINO08bWh/3+NVULwX
# DATA W8nWWd5LZURXEb0XU25uc+rY6nzhJGg/KjtJbHEm7arvSNUg4b+wjovMyWSofcYhPCKU28n8ZQW9C7lHxZdSFhDBcGeEJiEtamEv
# DATA qTVGn1vqZKaneSkt8O/S0zU+JDRQAeOq2+OkwD1lQQu+MZpZd5ycKM3qTFTUVxKNxGcCi3WmpcV5D63viBtxqbd5kqsPuplNM0u2
# DATA q1ITdZw1eNUutLnFHN5/mYxHP4hgPgbzcWPz0a9rYR02rMM+pdW40ki9mnXY95X76StFZ8TDZ0OquA5KuOz9YfWSY4O5ZU7zU4bX
# DATA NrcurBdmC0nZ8tiqtUV/ecNfrVl1f8HRXlhKWPVUzv2b82mveqLopiy6WVc9V/SeFb2CK1dOc6Ugm6wYU1anHk5xsT7oQtMbr1n5
# DATA SlMs5l7yy3XPqbLEzTlTSzovLoLzkLnl7/kWVWS59+jUfZtKXWb21RtQxGVTwegs14CeX4Q4F5pmQkI9Zk+fGkt1MvTfAgELM57o
# DATA jFNM8MTOpBxEEu3HrVbNxVRAaHiGz71tOxL2Lf7wHBmBEJkAOJPdPPUxLXHte3TdsaeuZdlXjphQuJsLNOaJ25PFgsvmjcudxlld
# DATA y/YWkuNp+yiUdKGEz2eAvzhWsgcHFCmkySjHBvyvBuL3NRB8Xz/+PWB8vxQsH74Jlu9rsv7+AGYfoHyLdMD/8fiPQvz7tbn7y8df
# DATA RQIK/BWwf/8HUH6fgwz4BT5roF8ZhOBXABLiGn4D6C/CFxIJFQRIMiHjoM8RWCjcwD8GGODzYPXn+u4+TpR1dBKNM+ionQYCwF59
# DATA 1Kd8RIeSXRYDgo6Pq7L3DFZ30hHmgemeO7bTsn02NmzxNWxCEh6MjK76T3Co7ngtAvAepS6i3jzlZhe05wAAzNn7tpe4bv7fYrFc
# DATA Hf1PLCwhrGS35upbkWd+OzlLjgcJrA17/zvmQkSVISK0J9MtYwBFPUyQ0POZjP/mjBaaWCABblqE20cBoq/hIjjaPE59sNMRGLxA
# DATA nLldbjr5jBo6iZxdVlOeBitrITo3LITD/TEX6X/9MTWbT+zeE1vR1KUKS1wYN5zGQWxhAQu4ebVcbessNLxnBQfcPDEBEhgshO1Z
# DATA CBYNeCnD4OVwAl6bUXAFNsFGJsGFLYLrNQi0ihazw5kBN6ZVXQUS0Eu1Wf5aEUULFxP3xYMzbPSMe/PYQP/SbPWBMob5NTZBDeYX
# DATA Jc500yeX5k/E9cS1NpFFTI+TLkd+Z4ptBAd047oocyPBqe6jQwb2iS+TCgiezh4rp/SzqEPYdAbrisdnY7Uc6KMTAp6Jg2GrMflY
# DATA VOxiIZJrqaa0jfmmi4QSWbnRZR+4bwkBcnpBN+3dn9MMwQrL4REcviimmZ5hlxenASMYMIIBI3iFGMGNh6GNJkkXNaivdY5wmSnC
# DATA NmcIgSoYqIKBKhiogoEqGKiCgSoYqIKBKhiogoEqGKiCgSoYqIKBKhiogoEqGKiCgSoYqIKBKhiogoEqGKiCgSoYqIKBKhiogjeG
# DATA Kpg0k16/fEmqYLlVSWrxc0QVLK5Ab8QUzMPz2jUPntcsOXheM5+vvW5S6/WX0PcaFZ++V8voe432yrzNCmZULrWiSrkZlcu1qNWM
# DATA 2vW9cr0SlWtllBeuVppRq1XA8jUb7VantQzLl4uy7MNcjC9e6CEPy00X33oeMFlKGt3mkucrlUr2fLWUIRNbmz1f1Vea/KpXsvza
# DATA 7Pla3Yt/1cvvDd9fb3nIx1q1edH3lxt+eZez+Fc3jL9fX7Rs5fHaZo83mn7yfdjjhtmvj5jkN9oXfX8+90obvP4ikEhtJBYSqX2Z
# DATA B4nsNuNes5yHRLpHHCSyUqp26u0cJLLSqTUb9QwS2S31Sr2+g0TWuo1Wq5ZBIvvlXqPVv3JI5Jj9+R42JWbrHHqE8iTZwrpDxXN1
# DATA WJtL7Af3WmsR5kwffRlmM5zWL9nDYjLcD2af2kV5+94Lxb/TWjmbEStzEbWLHoaLqCVo7zFZ8nDTXNtveFTDyM8Wc1tkd7Xk88bO
# DATA WrlPPudoLQAd1+xQMPsRNB3Y/o8tgskdil6upjS6fNgtJHeN6Vcs5N215SXOFFdkag8uVBM1nyqb5JSEECiQgQIZKJCBAhkokIEC
# DATA GSiQgQIZKJCBAhkokIEC+ZJRIBchjjgBfJemHnp1njFDkm/rV3uShZlgkIvv+4oCbFWv4mnUhXe5IXKnfAu4w3//p30hHt5bqjMg
# DATA z+xo+FAikMMGfCOCueXCqTCc//W5hvMWW7wcXxrF43k/Fp1+PdWl5xHRnI/16BsPVcWKXMCpq+5MDn/CHEgxtOUIibkzOuH0fTh9
# DATA f87p+yVHuMJZ/HAW/2nO4q/U47zSM/qqiDiRg8jZcW8dVt5w+pzPXj7mOrQ6dbSjjKqLQl8OyBqrc2c0umUoibaFjsUBkgn62SBc
# DATA t+YuOEXLZj2vJImtC7ruVTKqk7IKZPQmud9Gfl3NU3SDsl9VLhpvLxAXdf+ai32lvizyFS/qrVzES/v11VF3470fdXvR1KOdXnII
# DATA ncj0vBR4YbkU+NdcChpLs7/q5365sibzVyp02lbCGq0dxPOqzumNuMJDxJ1Tbc32iHvO7OO8aba8yeBVAx5ZB6I0WVY3RWRf5fO1
# DATA uBMsYEhXok8qntFViSwMublzpijHXL9kdQdEv8KGhn4ERqAxEDnfO1azAQsy6E7lMWoIi6TGKTQFZODR4pSxP7XCGodzbNvCiJSI
# DATA NLgRtvgUHRzMLx6tN6IgS2K0gYDni3dgvTAqBss6WNbnWNYFoylY1cGqzlnVq9lKN0n5Kt8KYpdfTvzqe+TvObUjrmJnWkeiJ0OX
# DATA +K7Tb1J0cTLC/gGRoIEWjqWriPEuujkJPXOniZBZwbgxezY4KiXHXMaH30PqT9GizhMcF8Su3H0Y+t8dGOkjaO8PfjxxkjdGwR9i
# DATA PXGffJ1kCqNIJJhcqaTHk0whXSSKRDTKzCLAVj+TkRf7URKK8shsAnbfrnIyVIqH92K0xsA6oAkhnVWK3OIqglED51aFFVOGnG3T
# DATA S2zc36MwT74D5NYJo9pDHmTWITqbCH5iMWxQr6C4MxhPWIfwjMXsWkNgDL+gGJKypMIMMv0odIzm08T0sMYE0iowkpd5oNBlxsTS
# DATA tP2FD0aAApJN4Yc80azlptUqN2cbcEGW6h+DTKzIcRdUwmt4ZtTypcdPH2hNy8YNuylS5V9T0X/tU6pdEmEVSQV6KriwSM6CEbfN
# DATA 7J2l6xL1gcp5aatIzoxkFkfq45F0YZpGVQVT+dlOVh7iAMyM03jmBMOy8Qh5gQqLNOqE0+gpIcu4y3XI/SVSlXmEZupX6LOUvnGJ
# DATA zWcIYAbjcNAjDXY/ensiTZLDn1MmowicMRj77PymXmwWCEhiWZ2r++ri0olNYc89BX23nuKYpO6KDhJnesGK7JvJWf55+TE/9bKL
# DATA U7lpVUmmQKY/y/oyIRZozc2g9kZm/6neV3bkCWyoMujwvKkC7/dsu++syBAquJ7eYKT9z3bfwG2Kr3/Xjh1ME/wk3cFwu2+RPdzv
# DATA 2BZkl9D8HnS776srwKKfuD1DaHhiS47R2vLvuj0fXhmD9sWbXwUSbZhabS4ZHCZSL/xE6qLo2ZslIez29F4Fw7SY2VsnmC5ROj6f
# DATA XzrMERRUA1jckHld4TV43Zulo/w8SohuiFuIchvLrRGeya1qvrjJxv7C5Dib9u5Gh1RozuY0nIVFMSfA3Grl5qHYrJr4+rGq2spJ
# DATA UzorzEozb0LBk2DtbxXQzdVaWC8nyflC0qyT2NNlQQ4blcGSEv1gmohHPaeGDaXg1LIKXyLTLSNcdaAiPM3hrf4FFClQpwCp+oNh
# DATA UP1WMFefP/kvgqv6t+jJ3xIz9fhXi3CrfyatSoBU5Fj95Mk/RI9//eQXQFF9AU7VV4+/3I0e/0/c8nt8/xm/R4+/dqGRmrUaePUz
# DATA cq3wb2BaPQ8kW9RhPk9nAyqYSGDHgnvWIQLW1kBGgh5dE5QrN50T52Tq0hiL00L6pb4B8/T00oR9nO6vVUYeeo5UPF1rEVZvcgMt
# DATA 20nCziIArHwDVDuB66ZXFUvk6thVlITuFd67FFklVczd+LZUuKuBVWHUOzabfllLuUl40ovPZB8h6gd8nAFYdU65bZ1T9SabgZQA
# DATA /Kk8KyqK9TyO1xfAtp6+jGC7U8vErIJ4W/Dsej/F8rFrBJBueqPJKECfijUJhuiWU0y/OMCW1+lcczgazVPtz9QMO1Oqd3dwnCxQ
# DATA rDapqavtmULTe1b0qk0SEbhVwQq4tBVgMVWXGPxfCs/TNQ38Wx/3Nxr2Nx31r2vQ18qYT70b5J9VY7kK+lQ+ifCIDY9pncDwIILZ
# DATA RS5L8PTobHY04oqsJv2ODrUUeucJl5l8IFqa2aKro+gwSTPCrrl+fIJxMrXZMVVpM9l6wDXZ6Vy0FBF/bF9I0k3YU2Z3BD1MCZeo
# DATA EznTpQOxxH7FYK4uDs8gEDyRjAWpmhB7bP+9nHkh+wDtJgqDApKXiIACUVP4P/dU0M6za+QQEKA8VFdIXQEwFQBTATB1dYCp88aR
# DATA jeYym5u612i1X8Zo347NHkhSgSQVSFKBJBVIUoEkFUhSgSQVSFKBJBVIUoEkFUhSgSQVSFKBJBVIUoEkFUhSgSQVSFKBJBVIUoEk
# DATA FUhSgSQVSFKBJHVjSFKNaq1RaV6SJNXv9+u97nNEksqvPG/EkfIzpdKIqs3Wp3u1vXKrFZXrtb1KCRinOjBO+H+tHeFrPoe6SatT
# DATA rS/yoEB9qpD6VMUW3NZor1zB/2vmawEEhUwudTvLQFDltgaM9A8wcFv0UdVDL1XrDa/oDQdJoUR5cBVgL0k9WYhorVmOKi0kux6V
# DATA q5VRtbVXrtXNt4V4Jp1Of2k8q4v1q1SPavX6UaNUfr9cq0S1VvmobvXiPAZWvVZJlgW5WGMbgGlVquXvt2sjOH7qe/h/uTWq4DUo
# DATA lhY/71Va+LL4Q+GlrVajWumueelFUEfaQizqSBubhzrqlJrlSi+POurL/3zUEb7G/VIOdQR2Ub9TzlBHzQ6yKnaoo17crbfrGeqo
# DATA VauXyvUrRx3JDpM9MT18lpCJbH72WeZIGOm/aOb+ZMBnGunMYB3kR0au7M0b0IdyTriGc8Lp0tsioMgLe9EhLyOsbpvDQ8mDTeFE
# DATA 1tKoFAOILjBer3ls/eC9EkLklaDvC4zUhF6dnkLhNlmqTVO0+fxZnZxAEgokoUASCiShQBIKJKFAEgokoUASCiShQBIKJKGXniTU
# DATA NxwhOXqFBO+e3u1/Uy8dnfV09ZCwHxg3u6n7KY3FopSrZ+7qGSRi7WVLH3qX4QpBqA9AUHQofKCPEUO9eJoHEZnf7yN4+Tld+vN3
# DATA xhRForGA98l9Z0vv+2gyg/tNDmPIXe/Do7MvfoOd/qunr6avnpmbfc5QdpIlHJUOR6XzR6W9c03hwHQ4ML1ayu8GHKTmmdR+Vs1x
# DATA SDLm7zl585kon2h9Zgk4iXDWm13+TNm8IZb315/1HQ0+k+PH2E446dvzx9QZdw0V4y+3omDNN30KbXOMiNMzJgXnNiV99rglFK/n
# DATA x+xUk55p0YPUkY9g2Riw0RQDHmsn5fSwZsxFnAkmD6koYSvIpDuFm+OA2jCDsZzHTt2h6j6dvSdyfvdjunBzCiZT0XRXBW0cy53I
# DATA E11gSXhiWwbXdQrab9GGmJ7pPrpIhqgsaX2KrFMFkEFKqY6TBGdpTXem6YVzSs1llOPRBAQVnnVlzJFYzIFFDpyl0udvOHwC1WwR
# DATA CnfZ5spOlXVEJp2n0q0quqSBE7khjhVGIp/TmZwOId2YTuRg8FqJ8HdRvaXp6LFtvDWZeoUngs0dsTYlu+zNg9Seoj9lXWT3LOI+
# DATA Q57vZT++H4mietaTd7khJaE8+mAoJ3N5Nh5HfN8StWapu5EF1LA6IPIMlamNe9wIJGG5Y4hG1T+enSfqLjkncT7FQOJ0Bbkdleff
# DATA Ix6l4cvQdOKRvA4DnZSOkYTvzmdauNxWc2xOA6tOvDvvzSvDgaFwsVr8mDL1AsdJnaL5Aw1P/SsSIkzDoZ8lA3eeG+Lcl9M1f1OF
# DATA qJl1aPwXFjZnI9y2svmHzHwWXp/Oae2drkDQPGNbquARi0IM0SjTI7gCTXOnzChGzdi0PXazHPOuQOL8nnT7zlYyahLXpwT+4hzk
# DATA zgIJM4owo8jPKIpVKkwrwrRi4+nDyunH1U0r7jMrMhyORsdOKW68NuB1IErVkYbL4vmKdg7Pw2LaB1yH5S5kdI7SZYCkpdVYz8y1
# DATA h1u+bb9EO392XmT9B12EcxczimdrWZxrdS/K7U0JquJvFEIJXLTnx9LcniFezfecSbUQNT8zq3lC6pqoqdMTP+e8khtE0j7oYuku
# DATA ZHbtfvO8iFbWRXQlCFXnrxytvJb2/NJQtakN0rzYkdMsfRd9C1pHdOjm4rtRo/Vnkau32CSC3WZRtWbuOaV/GrN8TKSBtmVHKU9Z
# DATA ZBan38rNkhulO5KvRodNZ6YOcjoQtVrIttuujm9MPtM1Eztl4DIYJ/UMqyBlJvJcXl9mBWxTZZXp07oKwUl/Ni3R2JnTB4lVQduA
# DATA cvri2N6BvhNs7/Xe/GBov5CG9kUpO89YCFV2AGcbZBcNUB9CI6KDsfVgO71QTcJqCs0zlU99LmQF5d8tM40KQq/bJhotSOUu5Rlt
# DATA IF7r7aPOJGz5LaFwJdzIu46gI1YWJGONgVWop9wpriVrdou/dlR9/V3szMa6DXcpihcRl8ioH3xGG0a8/3qeS2iHg7y5gwkkZ4HJ
# DATA smUXo6qpQqaqT2oOMsgWLmPy5A0YTEs9j6qzWlx0/Xjf55oVYw77rhBzld11iyqInaxfuDahGqN2WcYwSHmcjNuzvdUikU+VpSee
# DATA RVwTYTb7DWMrx9rGE6H/SnzvcyXILNDZ6XOSF0eN8wt7smQydKt+iKOBT3IFgotgqyOKly3L15dGu9MjB8Fw65LD47GD/hEgn98B
# DATA 2PNTcIIA/Xn82ye/EKgP6UE/FYbPT/Ab6UK/XIQHLTwMANEviBv66eM/gkb0+eNf48efC4Poq90In8Ap2sMTXzLoSO75GvfgHYoW
# DATA WgkTQuh8y+d4A24MQKGbb1F/j/plsk4svYmhheHwwgO7QqodrdmdOk0OyV+2cs668G/qqxvcpyLanKNMozdeyxB66yhWVQNPMjxw
# DATA hDzr2nQJ100SWlYuV0cTkg0BR5Njd+PH5sJyphD43e7Od+GHtZ7gLdOEFGos9oL6ijyiz8vOEdqkxLZOE7oXKXidIPC92RyS5rbk
# DATA 1YM/4B5aYLzFhtqHig1qwNiBEFGIJ9R7p6QH1whEw4NmWWw2u8T8PNRNH1O6D0fCY1RnnRhfCmukSGwRHrS+Sq42Ypa0s2eFDlqf
# DATA hAANCiP9RUZ6ywm65AD/crjOrmtwv5KxfaOh/WIj+9UP7FotF3Mg2+h6fa3lKkBBWcooooUA0sU4z+hx42ZNu/nPxnfu0i6HnAQn
# DATA YguQBJiB/C58Ey6BCW3FbAmVt4ziMVKXunRral3wihmCJs6YzphNsEG0r2Y8yM98QEj9KXq7bNAf6HK/XdhiMCImJxAjRwCC40ay
# DATA yiGRzxSovOuN9BNifiZ9RRfzRaiI2AjLZA/E4wEnE1rVA6WhYHdpwj2DbIOywWDKvLMO0UAPCvSgQA+6QnrQZmPKhlDz823eazbe
# DATA L2O7P63pHthBgR0U2EGBHRTYQYEdFNhBgR0U2EGBHRTYQYEdFNhBgR0U2EGBHRTYQYEdFNhBgR0U2EGBHRTYQYEdFNhBgR0U2EGB
# DATA HXRj2EFJqV/qVy7JDiq3qt166TliBy2uO2/EDzp0SZZdhHnWTK+e9PqlVayZ11/rDqa0/xXsU9GEGLBPU0QaRN6gXDaEodztjVLt
# DATA nNs9zg/CBtoIWJ8y6Dht/AWfB3+/jevDcruEa42oUq7hWmOvCYZOrXJUa79fIbCo2Tpq1kblan2vBp7PspjUKqsibgBGtw9zFahW
# DATA KTMyeAPISFHpRBE9a7Ix6XfajeWIpNJC9UScQRo6atRK7zPVtXb9pFYa4cDMXq2ET0UEUTsGW2dZ0JWL04C0zlsakDYfjwaEZHSb
# DATA 1TwNqNystmptnwZUKdVa9V6OBlRp1auNOKMBdfq9Wq/naEAgQnVaSUYD6ve7/Vb3qmlAxihZ7viwaS3YWmYk4sa1vfVWCFwudQ47
# DATA 2b1F8I+bKC2bFFk3Gue6IP/UhP9TEf7P4npUIx8pa9x43bTaLpIQ5Hg83Tvk1Jg8i1IvOdz11t79z1GljYWjb1RL9WajI26/W7ur
# DATA Q2pfMCgb5fQ46V6USmRtXnoPF0wqb0Vu9eK4WQpXnzC2hGMTWnIHexIerGYPZTm860d9tc1RMHu1DontFEhCgSQUSEKBJBRIQoEk
# DATA FEhCgSQUSEKBJBRIQoEk9NKShAzp5yPvWFd2njt/jquI4VFukJ7yRh5ZuhB3BLAZkc7THe0LzOctnDPjSZqFQ95yvI1LSapWFfOg
# DATA ymRsjq9ZQdr8QTFtozqRsyctwhnncMY5d9QmHHUOR50vedR5pfjg1RyBfncgWhdyllZckMXTs/Yo9E2T27gOPW4zuLDqoL4ayXCm
# DATA cqc7Ok+i2T3rOqzsihNpbi3V5q77Is3lcikv01xfI3Utgx8lXUzvJRdeU1vWqSjrPZnAtX3otYl0pr6EdEOWez5E32fwQlJPIM1s
# DATA RAKXPNGQ7MLYEt2GRyp5IFqR5z5Wlxf5ZsCIBo3IJ+efva2p2UCo+h1bP1llI1bZ51el+n3oe88pGs2DtVgRzwSq789Ukg89CdZ0
# DATA 9AY91kxZn/iQYs/0R51izNqPvieD2xB+mqEcMmanOjJhSzM2cJrJ1AkPTScwJ/ejD2UBQE0jfUD0Fo2wH4aTMxY0CmIwy8lXE6aV
# DATA O7av50hx6p1nvHnkOuYBe2o4uvGc+oGw2FBnpfBxNDqdw+eu+oeimA1tgT4H4innUhoguUi9Qb/PK/OO6KkPOE4jMMHuLLP1jAgB
# DATA kjDbWOD6RTnnG+Stg/nqma/BXn0p7NWLals/Y8keWdfOFmDXa1vfw2gkRqMYkGLHppkUhXAU0jUa19ct9vNc6F1chaz1Yr3eurT1
# DATA Uk2ny8pbZ4v+1hxTi8LYPgnJolLnMlFrMX/OYNIoUFOWgvA66KOobhBmSSpWA+UkmigfU0RI5V5SDm6CGVWCo1Q3mlGwugZW+Bk2
# DATA HI5Z0Kh7gDdYYsjFKs5fWiEWp+rk3OEvl+JJLmeCMRSMoUKfGrx5wZuX7ztXWlHPWNBQeMAEF2P7uersF4Hdpp3EaSbhtx+9q5xu
# DATA sZKWyfPltPzgl8C+d9K4VYpuMsWCm/pynobPfW/goM6OxjvDCGqZgHDqKGpaR9JItFwkBnNp5IfxHJunog8xDFta4K4EoGaJLvcY
# DATA vAM7jBiegq6RT8tcnm6cBpHtmL8Lv3ZuaBEJXHw9iqD1ks4UI7JSkWUIFRFA7lBai7LW0T+TZ1QcMNwq4gcVTUFjGqTWuqByHP01
# DATA U3WWGvFp2AC9YQKvz370Hu0nRhOVFJkbGxBYL2YHQyRCZ6jCa0cijLdMyFA+pp5qobpkU1KvP0XBD/rUeRslXPsbdNfCyI9E1Voq
# DATA D9x3yEDxIrskf0woB1SMIuyedM4j3ScZDefIVHhxZoZrTbx6fAqNPXFM2XiaMkytW0eyT8YBBGNijnxJVYGb/iVR4T4wsoaUwpzK
# DATA yQJTcV11zoE1Zqw/whuJOohAstLrbFItI42OLZQJFz54JlRNwSnXsmDGYHs+9BjpE6f80wDOxLNd64eSBGSwHfj6pmei3HgPeRaL
# DATA 384EpIR5hcdZjg+c7CyqLJO+mwwkVeonNuqXdMkdTiY9z92ub4U23xSjYV/bWr4ILwf7Zls+E9VH9DFvXBj2zbhtG/atdvlAG7jR
# DATA LxyMCY5PelcA/X6TzHsjF2q2jlwB4/vjggrplbxJ4N7vsWloH4NxTbflpErM2e7b5BTQx46SyBWi43gwjR7QWxwvpu4qieIvxlTH
# DATA g8tMcKrukL51Hy/z3wxG5muBupAO8wUwL49/A6rMLxZ5Mv+C+377+FeKfJG7hPxCKszXINL8EQAYsmS+3I0cX+ZL4GQ+J67mS/60
# DATA Z58CSeYP+N0Ehdvwwp8BKfO5jceTv42EMfMrsmlIoQlQmecA0zi2zK4FX9xxMiEC2ozcMxWYfsvO19TvcSjbtjnIGWiYaPeKvHBG
# DATA 7nIDH6Jnh0JsDlpLmbknt2RvDoyZ3GzO9QzXTZlZLJerY8xIAt1d36KQOPJ62C/e16P2swN6cb8vvIxn20TLoA2ksLGnKmCOmQat
# DATA MZmJsSACXGZ9UW2dKuM6IRxui/TEnpo6MF/5FEXuQR6UeoE1cW4PULftIfdHLttUruxDarRbpW+W2RgqH9Q0594PjOHpAkNmXc1b
# DATA bacstKFnxY9ZF/1AjwlD+lMN6RYnc6mR/OXwyV7fKH4Fg/hGY/iGQ/hVj+BaF4vJzrZNPsMWcxVImWJCM7KM05zIYo7cxKKluujo
# DATA fhO5AXq6xijSVFdrmQzHz9BhleiJk8FUcDEsLIuVQcqx8SyWqJ05ojBXQ3VgvQBE5ozWlvh2NcRD3WbGaQI+dobqcQMrWM4DaLbb
# DATA rW7Gt47Rn1II8v1cHskBx3/JkqlnM+QxI8k0wGICLCbAYq4QFnPOmLEZEv5cy/ZazfNLcaqfyjgPfJjAhwl8mMCHCXyYwIcJfJjA
# DATA hwl8mMCHCXyYwIcJfJjAhwl8mMCHCXyYwIcJfJjAhwl8mMCHCXyYwIcJfJjAhwl8mMCHuTF8mEaz1qmVLsmH6ff7lV7/OeLDFNec
# DATA N6LD+NlShae13jyqNqsnlXbt2/iez5FOs9ms9Razs16JsFaCDG2eVGqNb+N7/jnUzVbHcFmkLLWstODOlMNSyelK1Nr5Mq7VChHp
# DATA JO1mMcBKpXrZAHuldqXZWAiwVdluDKu18nZjWNOqs70Y+oWCstxCHnqFcsEAV5SyVyhbiaFfKFuJoV8oW4mhXyhVDXx7LeWCAZ7f
# DATA UrYSQ79QthJDv1C2EsNcodRr220pFwzw/JaylRjmCmUbMcwVyjZiWK94bbmdL+VytRCiuTA1uV8c/BtJtYDiarRrcW0pLG0ZdKxe
# DATA r3rQMQ1/6pBgnpFiQ13gp1XqTxdAvdX2Aqi3Lx5ALgntxlMmYbMALsIzUxvN8szU3PN4ZnGtUasmeZ5ZX/7n88zwtZ30czyzpNWL
# DATA O72MZwYCW6PecDyzXqNbjlsZz6zVrcWVK+eZGa+H2dDgZkLqjIctKQ4Kz3thF6nd/KwlK5VLFv3zIRc5Zt9KYMQO4l2NSWEvypLg
# DATA fEekLPLkQzfrvudHw01flu+Ss7djcnyYbLZUVN9kcdoLtbjq7PtMbB3Ju50rOpFfWD0sV71FYnNvuZL3wtjqKnssj2JggmQhhitu
# DATA pcjWOS9v2+KwkFmxm82t2E9nJ7Emt0urGWh+np7j0fByq1AnZbJcCSC0AEILILQAQgsgtABCCyC0AEILILQAQgsgtABCe7lBaA9N
# DATA 7cYugPSuQZnxMxK9K0kyF3l0jxmht6vq5l10bKgzO6xag7ulg8Fr8sTB4NVXbz3kRbntYNDfOcXe8Mkp7LCz49nkDRrxHxKKMfq+
# DATA hHProW1Bx3cFtCYgkJ0aVn3ajWal3bgtUbr1TfljotC5Sxvwe5i9Vyva8ZZvHfQmD/UdxVfsdG4dPBLZzJ3OD0o/fP0u3nXrQCXf
# DATA eOHPJOhXywePIIdtVEX9uCj/TQLcMfG4hbuN+ujxHKOe6fYeafRYOe6an3+E/T870lshB8mHY2N41fyoC7Q7O/FuB8URv9rZhfWY
# DATA WfImtcPB3ZXW7HDAghkO/Ap5V5sHyg1v0rRh5sjXio2vMwIeIGe7P+ZWApDthoNbB5pH+d9lVRoTd9MVv14u3crfwCHYxOct3ruv
# DATA p6dR2R5ZZJ07+hmUVYKyyqKyijsMHNRVgrrKBdVVVopiX4HqyoeU47IKIBBxYLsRzS4nvPJshbyug04npgCuqicIqsqSmHOwdOah
# DATA rEcy33NqsgtEurIHpGv4OLryGhidmC+s+vzA+QeLogCjM/dkMDr70AIjrqFBfaYm0mqWnIxJ79C7ft6dZVUDhgV63o2isPvRaTJE
# DATA J3rOvZWSuXcME7hw7+boOqnebOVSos8tte4vLKNBxyOsXqBOOak9J68DI8vJ4qj5XpTaEZLcZrI9ImKD7bfzKVm+fcWpUH9brUZq
# DATA OGR8OvVawEgcGxkfJPEsMofunVgM3rmgFnNUfd3X/0GaqiiYoS0Uscj83PQ26poSGG5Em3sRFEOysSQYncHoXDQ6M+siWJ3B6kzP
# DATA tSefmdbffUENSSTFxU3kKKu/MzodkGw0wBZvTwJvLhaq0b/D7myoXJFusah95wbFrEWZwdBCSkRKDrCIUTLtDuwYKJYr3AcYRrlx
# DATA YWPtP0kZILLqrQLqglry3GXCYdQBlJT9i8GUeymW6G+Z826LJqpxz7ImyidjnBqbw/6YGUDuihx8JjotkXBM/HS5QQUHbeSX2p7O
# DATA 50tOkPmctzy9O1xH6T+1YNjRacq2QNaU3jdYZwda4/xtMeBW3dWdkLiB5nIiN7+VfV39jFQi3v0BP6yxLnVgthaeulB9k4SDxBrz
# DATA LlfC3POhDdoc7cyQDuiUHLtDPNa6umPy0s+LAg5IdsO4dq7OYKlNWL7n7ZX/+Mn/2XCpKEbb5KwxxYxUJSrIdHamxhjsOxmZyOSx
# DATA lqQMQpj27dHu6sl8MbrX61EaD08rC6jLxobaLxNF4SeTvcIHxfzT0VGIKJaYTNsUb4GeXTzOqIDjnk5K9ad3SYThS7CbHl5YO020
# DATA x04ula+F2nOJ7K2tzt5cXdRcpr2sNjwSMouHNp/vCU8Gg8TxruaanVhLrsXcBABIReJD2Y5x8ICZjPnlXC16ISAZj350bzBiXvVh
# DATA rWFVOk7V9OalcoVfoXkiJjqkLwlf5Guw0wub7lhAEpIuSm4jl117u2j+rs5b03JtrrLHR9c74webp29zb08cVf/9n6pkJUEs8R4X
# DATA D8bkmZ8SH4S6NUfeoSx0ip9GZRRom04LXX/p4ogIRCM/QJeNqfc9rdhafUmAEk6SnFeM6N44iN707+AZQnWXyEzabPLaj76Nr4lU
# DATA ZJT/1irypbN4fQ+Ry2aQ2WCSYh2HlzSPnTkLMgTP8ws71rHAqB2I+sXKdKx5qCs+qfYFejcrKf00sUGPc0KoD36X2qU8GZiKbmns
# DATA AonHFkq1qy/Db1xC0bhJph8OVPKUPDIcEEMLMQ/H2vPcjM6jcaHO4z/PB7LyaQdvWwiawai/GONYsaUCig1kDSOdDjHbo3Q4OEZ+
# DATA SuOQvoWgM5nedETf1HoEqaDKUV2VWKVrgl9vpkUnWciFxBQsSV44nCfScfDpwVgnKuiXZlvpPq5+8HtLxiUykQauartuUd0acFFq
# DATA h6xZy944VYSmCiUnwCrhsDRDsfVYZGwHTuEX03U2/alp+bAFRdWZ70TXxNOK6K1PzOQOYfOJ0YQLuTJ3YE8h2AntXmizFjM3b67o
# DATA srFvrrgrmlmvo4GZBV4rJKzjt5qKnvmK5nYkDU8LZf881tOL4HLJZlvB5RJcLksICsHL8uJ7WVY6UG4UUSF3VGBxpBz6rAXsv5jx
# DATA iLMooQgSkxRLM5qICyZ7UM6TSMY+awTDTdYqP4+f5B380FVJOfoCfuPosNje7NH33PG6lp7l887l64V4qN1hESexcCRd2y/khAY6
# DATA WMXp2bhro2JUHjO/my9mL+WxBMzhPSdfJD1mJQYrU/fFJndVhBBkyNi4VatvY7EKOOQzU3feiOTCnN4pWFVvRG/h/gSdKY0hGiGZ
# DATA JfwGJ2GDkVS4cXqqs4cZN9pFsnQs+vsDQ3S1bCrCaGPYZuTjUrsMhhf2bSYLvKh8bXl3IMBMcUAiO+bAnE8NIvJlWHLyOZcT4XH7
# DATA lMt/FizlvxI5+eSXEYmUQE5+9fjzRcJl4c4/ZsBL3r8bPfkprn2Jf79+/FX05OcgZ37BJ3jvl7z9d4rAxO1AVj75e8IrgbfE1y+A
# DATA wJRbA8fyOTDZolT8/lNzANH19Uy0TM6lJ4D7T/aJgFajE1bdkC/cWn1QGjDHDBlMxCMw1mlUnxNWaXD0k3Fp4Ug2z6+hWL6pMmCK
# DATA yggIy7wJp43+ugGWhSK5Onol7YATr7s3FU8o6PpT8QlTBd0TH5oqySo4pkdsq0BL2S2BM4PiryH6xzjKjQUToJabluDW8Zb3aJce
# DATA qq3i2NG70m326GCzgCDXZ6mh/TacQoMuN+Rz27LuuEksA9zeOk4QBn6eqrt/gWi5UR1cbZbkW9ez4lpulIgAuAxj/VOM9RZvefEh
# DATA /iXx0FzT8L7t0X2jwf3CY/u1De1aLXPZkGEun1m7uQrIZS6NnJLH+YRxW6kmgMFiXUKHwuMpux5y6o7izkAW/mapLTU8cXjIBRaQ
# DATA a0AYlHk86rFZ5uZ0W0dmNwIPB6iQXP5Swl9Kxb/ppohLZqNjAnLagPjDOzLmGTaugRi0o429bHtdwEqamrSXMxZ0QUhiKRIpDIV5
# DATA yAzgyme6B3/Hnlh1KIH5SHrZA89M4I2M8h4MtpVmQ2BgBgZmYGBeCQNz4wFmo5nMBezh6zPtL2PZb8mwD3DMAMcMcMwAxwxwzADH
# DATA DHDMAMcMcMwAxwxwzADHDHDMAMcMcMwAxwxwzADHDHDMAMcMcMwAxwxwzADHDHDMAMcMcMwAx7wxcMxKo5oIc+uScMx20n6O4Ji5
# DATA leeNyJge6q1czyiL1TxVrFnI8Kr+rjmeR5bVWo1Sc0mGE7vZqBzVaqO9Wg0kzSNFnXngsSKNLAOPVRegbyUvrgWk2kJcS41Vce10
# DATA Gq16vBDXSgVxbTW2Fde2F9dma21cDcxuaVxrnZb8mo9rtQw3EOrvduJabW2lDjS7rUZcXohrrbTNOlBrbqUO9Jpxr7FYX2vtbdaB
# DATA emMrdaDZaAExuBDXeuvp64AXHEKrNZpHjWrppNz4dquAx0WH2q1fDmKHvtRC7LRb9iB2tQa6jdYGELtev56H2NWSWq+UQezqzUa9
# DATA WXcQu26rm3S6GcSu2q63mpUrh9hxD9Werm7Y0bXm8es8Wl1LbM7s/otx6YpO12q21NpQp6uELOdUNvOlNtb5Uu2cMAt0cVXG+Jrt
# DATA NIMTBTPlatcX6HD0qXHBSf+pyu+OCweRDWistJQMp5WhlqfTmVqzjLJ3OWKcrhiYRdylReBce0V/wUrYnFcCa2zTxRoT+HKBLxf4
# DATA coEvF/hygS8X+HKBLxf4coEvF/hygS8X+HKOLyfqjQYlJz5PJPqb+lUO7+HrbfurgubE2PzklXfM8b+eOwnJw3pCMhMmWzcZDHck
# DATA dCGrqX5milPNiMa9GW/TYM0PBsBmvgkcxobbw4Q7khM8SwK/XQxFgvEeTWVEcLizoIMYDtqvPmgfDti/wAfsL6p+eGMO3meOrfVq
# DATA iCLyJqdZxxihYFlQYBnyx9N1WojP9pz+c3Zi9Tz1ncxReRXaiAUVgi0LIxZ1HM5RRbxnAD0ihoBcRRtKJTAnLfTBnN4Y2cEARW1C
# DATA wTqJsMFiT/WbugeYrHOcjt7F1QlF7q36ocpECaLBqCug3k6sgLOeKJeqbsQbmP1yppzn0DtaIfg061zy2bFOK4zKdFH1cK2SUqHJ
# DATA 0Xvtwy9Edfs+xMMpFy6n1XXzqxXf/m5MuUUn0z9NTuEjT52g6Gk81KP5samgcEsiIcJJEAf6ALsjZXO7Rj5/Hhp7QaUTm8+YJHcI
# DATA uqhRvhhHm8uO2jDWkhCKjXQQ3IQR8QuQNU5KPU5FpcEIa8WCp5HT6oPZmuh9h9SbC0SOvYiLmCekYSsSBTBx2J5SCQowgNKB4TE6
# DATA mo4EA9WDU/ZCEl+etl8TyQ/0NUsy8SU6se6HEmzkYCMXbeRCrQqyVEGW6jLW8Upr/Mrkqr41kDYgRkJshJ6sgg1y7IGnXXXNmojX
# DATA AQdW545AcGg9YlEcOUeVyvV4YPuY653chYxwWyudhwiultSQ3YASrF4nInudg0kuiUuILz8nwvZ5F2F3IYtwfXmENY4myuVilEur
# DATA 4yyuMb/qsmrtyItvq2fq1rnZnKcw2+9ZnCtL41y/bJStwww3vL/c53ZOjLMAXKS9S15eL422F2tTfWyk67k4rwQivznHnmNvRGNv
# DATA 8fxykd/XYVhH9/hYjt7IAradSzlwsvReckrEqENp8o/wUEIe172ojxVy+nbFcTxzHlXqYC0Rkj+cilCdG//HyYllXjkJsO+Zft12
# DATA hQSuxcSic/+sGOT7EcTZsOwuEy+sDGTdLMz+HncGqeqaZWSqK1s7UmksSJG+WUwPTukwzVAO3GC2asr2Ahvh/ugajPBghC84qhes
# DATA rWCHBzt8nVl9c2RjzWBnm4H4wNgWfBV44nYwVrlWeJINdUaidDdTMZWhxgmcUq+Te6s46jDwY5Xs5PBqnIhsc30FoqTzgWJm9DDI
# DATA Ks3VS9OTs5dKw6YEfoeVws4iMDr3Aj95E37yWHyofEK9qavvVHeyTiH4aQ052boVPecfKbY3n6Cc5cYFMZIfrUZI2nxViOS9nOee
# DATA Lm1UGUJp4e9NF4CpU4iWTsbOPyt+WEVi4Z8+585GfRY1MpUbcRt2bmHCrCsQMleG+G08xYaQAYVp8+5xLFQIbJJWK7buGi+xiLJy
# DATA D+RUI0af+WRs/eRm8uA30mz1xzaRbHXJ7YHUUX5N8l3+WhVFXJDNvtIwYzJO3UzkqVihWVW+YDG/s7qYbaMwxeyc/tmSjO61kB7D
# DATA FvR77GJp5MTKZIXH5MiucqQesl61AFQpWpZeNPAU6zoQGhZJ6KkoG7Nz5VjklnpQ5rKBjx3kkesVn6oI1yft2gox18tcsBw/XAMz
# DATA zvor22IVPWIkkrHxFyxWDDnjnhEDl5K0JLCsneLMBWaBIzFQ+wk2UnV4yiNW8Wy52bRkgxtzk3lZdMHomvHRUreEg8H3M85Ixecm
# DATA HjAuEA4UuPbUbXNdQq+tXC/dB9/fuA9GhZ3hFqXrYq1T2Nvpg7OF/teybbRYadWo0LQYGZAJx7kl0b6O3pMeMxYvwRDnbygrTWXG
# DATA cWo59XBbaf+qbUU7135MRDLdAltpl8tTdfO71W9v3K2asQv2FeX1mdTYDFRwrZnJqmuSuu7N7nJijUW1Q+ltkdNxFMdhURq+Nc6T
# DATA 0dWjE1FrYdKxItLgNDqn8FBQrx69rhazxGMbbW+DhD0XXevbF+paraw7DZMezi6xgcjuhOGg7y1UG+eavcNYD0nMbaHIHMreq73j
# DATA 2zOc0UhhWZOnC69TJC4/t5Zttgd0odbCPJcjoXY/hfWQPV25rk3hpUr0egHeT+WhffF9ihkCsws5qRHIFnkE5hegUH4OCuWXT36O
# DATA zz8lz5LYyt/jz0/JsXzyE3txGRbza6AtfweC5VdP/k5wl0/+RqCYv1ckpgT9a1z5ufAzvxJyZvTkr5/8LQGaT/5a6JgI+/HvnvwD
# DATA gvhr/P0l3okQeNNP8cNv8TPu+Q1e8uXjPzz5RcBkPheOUm5LY3dlukVT8yRoiGuIL0qGsA6mB7vy/ZCb3elF7RJZZ0AtJ7F4rmI3
# DATA RXA+V6wzwAvXPQLu5TPwXWC+oDNlYTHWxqDJ1IHX8jPfwsFu0xIZv0DQ9H2ots+4boLmQqFcHUNTKqW7i1sLZU3deAAXiJuo2oOJ
# DATA u/2+fI0o2jUfUiRsmwDNQapRofdQdzYmPPMbkx90lswCPXOTsrsCcqaskspqOZZpMNVlaK4CmO4JXi1Oxbqsx3KsP3ofHrC5Wb5F
# DATA js0JhRK6AksOfaXzPafCGYJnepgYl/VU/OUwkHrz4SJOc7MqudrSKba1Z0XU3CwdAakZ7IKrsAssa/My5sBLsZx6babA9i2BjQyB
# DATA C9kB12cGaL0s5IKP27xpbeoqOJyF5Eui6aYWdqGLTBG+aRWKs8w5oRNjaHic/kEayS1ZenbKfxmAz76NmaG+HIuvTB8k8Ftwir4h
# DATA jjMb8T2LAZFLs+F/pHZCj/vyqBpFhRrEN9IQ5WRNzh6QhW/EbdLbM358tvM0lX1kkezhUlvEOhUxKjG56o8ytE7ZKCFuq9gtowX0
# DATA ZkBvBvTmlaA3NxprNpoCXcRovs4pwGVmANuaAAT0ZkBvBvRmQG8G9GZAbwb0ZkBvBvRmQG8G9GZAbwb0ZkBvBvRmQG8G9GZAbwb0
# DATA ZkBvBvRmQG8G9GZAbwb0ZkBvBvRmQG/eGPRmtV7rNSqXRW82+s1+6zlCbxYWnzeCbyL0AYbFqKsyY23Jy+6Z0g3bWcZWaqpDJb9U
# DATA Gnl+YbvXT1qLuUwmYKV6VK7UP91rRfUyCIFg/LTlT7W+1wInsFbaa1f36nvN9l650ogq7b1mJSo38aWaL4xGq1VvJ/qOfJwrtUoW
# DATA Z7wvi3OjkkVZyaJexahXG8kiyrLZjsr15lGrNYQ7FdFrftpGZBvVvQp+aLT2yuXWXnOvXt8r19qF2lJOukm5wDzsNOJ+XFnGPKwt
# DATA S0pNY981MW56EMaal5R8He+1ut3OEiIj1jGqldanrcZeDSmptqMS0tSKsBjw6R7KolpDCstRAa0YJ81aY2ncwCzM4oaAvWxuezWj
# DATA lKdFlmvdWuMSpEZpepbUqK3YIzUiLt32JqTG3BWSGitJC57zjNQYN3rNXkZqbPYqvdgjNZbr3Vb1ykmN3Nu+t86kwYDr+bjUNnYP
# DATA WUvGhxIylf1yYUZca8Epif9gakRibmRB2PHWW2LUX8Wc3NDrX/Hit3QuISFSUNj3+Zd4t8xBrGl64BngOVeoKfeLgRXV/ZVBIQt5
# DATA Ukee4L+q/pdbrarVHTayWf+zpYRHNRaRZp3zZcul3gLWcoTjSlTjuZXB2pPLa4FmSsUvvo3DKRSNzGILk6HAgQwcyMCBDBzIwIEM
# DATA HMjAgQwcyMCBDBzIwIEMHMjAgYSHAQ3ibnlPeYq66ZjwR1gzFvl43553P02MP1NwjzsGF8kLfEKDYlV9lxv9dsqCZOyOlP2YC8TM
# DATA Vb1Q9Mr5waiILMWTzXF6PWqPM/vwY9nTiDwjR/9hh+WR50BmJ2/C6fBwOnzj0+HFI1rhoHg4KL5ed/vGHCC/P/hMm9AuxqfxGZf8
# DATA B3rI0gffuCOPnmgqm8xQD3Xy2QeLp555FFR6XnN2us9Q9GRmGg+TC8pnO1VLdT1KE8fNkP2Oc001DcrZmyhny44SqYr8sPo+9pe8
# DATA 7fv4u0YzG4PiTPGHH+jH50Ev2+XBBUUi31wtEmlyUwUi3+Qpzj6PdXNQyvQguVkmguWOqsLz4DydTy4rpjxnFPCEtKKeYJ7MhAKR
# DATA ytBEFxSDgUgr6tGQBhEmLBM9eCwpsUSUp9HOvGyWvLVhlrxjNUExJtsMeTMeUldAtHolumhMcsGdudYlHJEVjfr0LuNp5pQskMi8
# DATA jsw5DM38gyYI62+gJ/MZ2HgbGWPbwQXz5fur80VblKkp855YJlkdweF7zEnhwIfaFPsZAYNSupULEpQZyOA/tGikSiVjJZRRkCAV
# DATA jgg+H7O/Pzmzxs0zrCP/acM68gHO/3M0+dH8MMsPqzZ9bNWnJ6M+N40Q04BO4JjTKzYIoRkZjBEES7kBpYuMG4JSyhNvUD3ghEC0
# DATA FUQpQe26w2H8YyfU8ZTqs1lXeMH8+WCN9qztVDWHML+Oju0lzaEPppMT1gGkGbObw8ShY2WTHCpNjA08UOGAzvJ8zOTaHoYCwQJE
# DATA JZZpSOV9SkXL4vIzbDcfbthupFIb5RYPWSuKDCP45Y9E9pr6FWI8TOWMLP39pGL1erZnodLyQLtSMct8Id5Yqwv662J+XK+U7cui
# DATA 0JCZ2WESHibhG0/Cw4z7BZ9xr5xM32jJNtnH4na0KJVVdrW8/hoadLGE7f5LJtdtq2vpVkpvc6heiIfyrSh/trAvUisMjrQMtM+M
# DATA 07Nx18bEnDSGsmlxW6Wd5C+qy3mPyRdJTW58H+bIXoRPCOtFFMfAKsC6ypn1L2QPydFpGW5uqG7d8yTntKGwbeS2VGn1zRkObgPV
# DATA GkPtP/7pH60ZIa+EZJdI2akFCff7cChTFwOaUEWvb9H+TKNDtbLimdAielRhw4zlCFtJbHGBIXV0NjsaGWtWDFaZGxwO9Ge1/ESM
# DATA jNNmipp5ml+R7HmkSJeRRt5Fbk2TTHDOqQHaFWjFDGXoitN4uqCpmy9QgRo5w1GIVS+hrJYXTLDagtW2sdW2UN/C2klYO7mExbbS
# DATA OLxK8V0BNPWNjr6IuTOvZSE+p8H77AXh1xkCPOcX+WstC0snaiuKbdnLXcutaehSPy4DJjeQs99yBbs9RueB7u2jrjtzF9wKgx4Q
# DATA KSLjy3nQvY+ML+2XV6+/mA0FfmT10iaxdQ+76GZXXHzb24yu2XiB39+3+r+zySxXJXb+7Lxou0BctLMr52RzyYt3dW20jfnqFsx0
# DATA V6qscmmVT2SLh2sKqYeIYg3D0pKcCTZxNtuTfadadkn7n4Giqo4xdhsj9rYG8ZTwJ7WtBKWVdQG+KvX3Ure/hI3PGbfvqzPVKTUL
# DATA chgnCodJ1k8MqFY7416dqUjeupUOtOYkE28WeWCzwkkTVzeu6NY3mLqFKmB3WsEHfGZXY7U3sNrB7FK9vgepwk7oVLYJZ+GInjS8
# DATA wtQOxl7Z3oDnFOPpsSz0iueYKHK6K3E4Xg34rONiyig0Lf2aLGzB6NiPDMyOKXRC0+n8GF2P0Q/Oi0vflnx/WaxnD8Ilc3SZQ/gc
# DATA rn8SBtcXgF8J74rkrK8f/8aguQjnIovr80UC17/gti8J6FK01uP/6YWDTwLY+h3usZAtILQe/5ujdIHq9TM8znf9+snfC6GLJx2i
# DATA x78C0ut/otLEwwDcei7sfzHuva0bRAVOJ8S7jthPSH1zdoyQWlPKk6NLEvU+9IxjVf0+Fd1wXbqwstu7hht6yMZ+FHfYT+lsXdWw
# DATA pc5Q7LyTcIawDrb1Me5yEQqorZzpn/UM103bKpTK1bG2lPbt+E+yJdt7q3fnj0ALdzfmK9g2EVuxgq0sXMEsEGpiAl7rnOLaOlrr
# DATA A2ykSfgzYl0v7eI8lYwayAB0UfvRBxhAnNUjBAuZdMHrx7Vgu/MfGwYOGEnFUacOQsHiSj7DQMCzBUWG1rnVbbWZkm88zwqedW4C
# DATA AjcrDO/bHt4tM+vio/rL4cy7xhF92wP6RuP5xsP5tYzmWhtzSfd9dDepDV0FIyuXcEH8pIbZ7icTk+44NYtmPS6adWiZx9xJvIuE
# DATA Doj0QaMZIAnwtpxJIsxr+1jTpb+yG5NVJGyhfLI42sYuo+HTGNsF5gHkLZgkukjRQjalZWUhi2ZAqu9D/IXSJFvRcUIppXsFF+VM
# DATA uZw2F//GmCt8MoedCyHqOFYHLHQfaQqoWZC6s+JI0f0zGG+f0VMGT4U5yZ6oYQgXEPYhwo3IdcyYXo2ucleYrkGfGxDh0RnFkex8
# DATA FwrXsYxFAaUVUFoBpXWFKK1zx6CNpjobms/XNwu4zCRgC3OAgM4K6KyAzgrorIDOCuisgM4K6KyAzgrorIDOCuisgM4K6KyAzgro
# DATA rIDOCuisgM4K6KyAzgrorIDOCuisgM4K6KyAzgrorBuDzqrUaqX6pdFZNfB7ms8ROiu36rwROEsyVuLSloxTNFOpnJOjaJRb+Qyv
# DATA tturc7wE/NYiyKldESSVCcqDSzVLrXa7swwuVdVAuoOpSFCZlzU8tlRV4ikH5lp5mlSvXW02lj1fr2/0fLvTbnSWPd+qbfJ8K+k0
# DATA 43IxE0aVWhUsscYeKna9LdW7MgKdCZywciTX9vQaAF1VsLmae81mVG6V/aBlw2gBz9XqtXrtZTkouLBCzQcbrFYto8Lz1VHpqF0q
# DATA BOfybiG49iUQWNKELAJLW6OHwKo2Gp1m5TIIrFLSTmIPgVVBQM0MgVXplXq1DIFVaTXKjfbVI7AwE9rD7xtN2isVjJV5v1VupNER
# DATA z4YYyQE5x32yNpwxPm2CbQBT61pZFkg0Hz4suEy8MWDh7rhg9jtTvGVM8ewBO2oX54HL5nzWS9gSL6GuDtJPuGSxrZFPRH4hQOeI
# DATA kT/xMYZc9oQbBpes2BUxXEs9Prai5j0Mq6BdznlsokO/sTf9ku/n5FP+RQ0mR/yKua0nq5934/Q5r1kxhVuN9XIVfCMc17rKu3pa
# DATA X6jMy+rkfHju5FKiEDhfgfMVOF+B8xU4X4HzFThfgfMVOF+B8xU4X4Hz9ZJxvlgXzAl5bBv0qV8zLplKRjB1d7Wu4whRN2EFkVp1
# DATA MOiLkWka5uv1Eg2e2RFhBe8AWcA4vm0sLzYvmDzoo6eH2ie7194tGNPenEBM2F1OLnaV/sVtjVIOt5Q55gLBd3QVn7wido2a51Aa
# DATA ckf/YUefpUv6AgC/xEZ/mMWGWy0hroTsMFQzkRE1ug8nXvBvsfNBc6VLdZfnGEexnqGSUudbO9yjjPmlvMiLnxHURVfDk1A42mXt
# DATA U4grpc5axm8SQVRryX2e2tmzP+KXN9bZHVKGKJ8sXXezlN16mIuMilG5OFiRRvMmngZkPNTqP3jkjPlPXnGB7zNueKu7ABKbUNhw
# DATA Da09OwZ5W2+0uSFnj4rpNcl1lW1te5F0Liu8zYLBZI6vR0BiL2ue7agN3Z1Nh5jy/dVf6VduBsTXW3/+5/odjyJPP3nlHUE8vHLr
# DATA 4QrL2xjd6ArT2X2x2He0UIPEfVBTuJSaQlBReLFVFC6qbv9M1RWcA1ZTpGJ9npI79vTxl+9aGW5JqRxknVPacrA6IW/bs/uZ8oDG
# DATA kg+te/C+tFvZ5sVFoZVP5bJDjQWv7WVP3WZMrQ6hHI1dKXDvSExGCgGter24/Y0Tm3gODlfLv1smJ+RFMbbNTShqjSylJlxUJevj
# DATA 6cCYboOxsBphu9GYcSpZTgdElMtSWsCnFDIbzVXD4Uz81LtOQF8ro6k8UlE4SqaqaO9pelDjIBaLfoIdKmPlbIl8RmfogFti6Eey
# DATA MCh64+PkM/HxGmWNczlGL8Y5eRdCMO6CcbeRcVdQygmaWUEz6wJW3UrT8aq0tL6jgk2o2GYub5wIUs0zss91KzZeh8i98SzYzLVJ
# DATA f83uxLCK4/Y2qqarp4yXxVmWE1hHRg6H4tEWAALXimV0+3O6mA7Yp+mnO+aCsaj1267+Ebe4ue0H5d3KbvWHGBRtjFZIyhunGt71
# DATA HfkkVTaPIHa3uL41e2iBAFwRZMPpJJKtJGvAwzU1vMk9LNy5AApeKSbvfFhZ1Xl+deQ55VF5KWMjLZM4mzuBs2NtNbtGwuw/YfXi
# DATA vnaxRs2MhBXrBmUzMfkgem/gReS00FQ1KyakxXfJGX0sDJgUPVNE0vDMOEJdc6fClQpw4elTnu6SoVM0pzz3337kiosjImzkOXgW
# DATA hsI0HIx4UTYaUbCKInFCu6B2V2qjUqgI2VTEN5OzqYWWVt51yrmlXeF3rkMz53M153zZ+RfDQs2GmWCiBhN1IxPVt0WCgRoM1LWG
# DATA 57MWe/1urpGMOdDNsH/LGab3dZlUBFB3PQqgpg4QMyODSIFFHt+R7MLvbCq9iYzV1OUUtdD4EPHilrPxmdOD3FDBVaLrYqMkKNQC
# DATA CjqqQYDGinafiL4lO48l3jpz4niJpap7FFjB5JOhAxlLxv6YGVfuikhPEDmfSDgmdrrnxnVLq1lFbuODQH/0c96u9O5wXaL/1ILJ
# DATA yJ0DHB3ZMep9g3UWJluk9SWvvsvTsVWMo/u6JmRofx1K2t+WT2ts1zwbXHcS+AaLoZmvMhtzZczd1dpYLwFgt7lxQQD7w0erCeya
# DATA sUpg5yQusYx047Q/syT2j7hlFCmfzlPd7iU1cCzaqUZIl3MgkjntCvSAmzBibqDAjjQYukYxddDdj94eiMDqXIR2oWuQyuxR97pw
# DATA u5JQRGUTiF6T1iorw0piIIIIr5saPttTo+0LNeiCGfwff/e71Tmcq42a0SLpivV4Ef6lX3UAtUKHvJdfMvqSaN/CqFYtVYiqGr/0
# DATA DLVtKjq+PLw6G6h9fq8vh8IxNxh14Jcm99G4fndtd6eoKKU/xjD2RcJ30JPfdMK+jRy9ZF0dpZvV1e/GI60KlLLOsk5rC6c4VLDV
# DATA fb6qakudauyWIRJLdze5pyPBeLD3EtDHGdGySusaUxmQDQLWH6KD3hNFYTYouAby7Kvff75Q5VPWmcQeqcC2hnli8+89zuA4acME
# DATA OlNiPo0H4syRC+a4eUIA9NvaIGVNQitOmlVUCZhZ3+fRAslPZOCYLiQJaKZPEdObkKKIoZKFtpWq57r2C2bkd9bUPTNIaB4WVyix
# DATA EIPNilCvRhpsZn5ojhIcGYHsWKvlFDZM0kuNUYBeDttd2VcyLNolOj9BQx67nsH0qiP0GqnMJQeUePSWVTO43Gxg5Nwh/j6wKty0
# DATA /Z5pvn60ab5+JAQ+b7mK5xuz1m2Ww6bJIfeD6wERJCQ1QwZHm0y93kmep+KryCzDpN+XHPb7gbiTing1Zmji3tF7THVmb6pW34Cd
# DATA 7Y90N2shQ/NGgu5Z9I0Ed0WzB3at3V1oJ3bibDG7/tARYQMl9bNi+ktRkrYgXoqFNx+jh5JIfILePwNp9zfA1v0bGHe/JPcOVDwg
# DATA 8fDv149/9eQXisb7NYh3PwHnDn8f/wHku18uEvX8cISV91Oh8fHZr5/8nE+Bkvfkp8LbU/Qe/v4+wi1fPPk7PPdHIPWA02MMoFN9
# DATA uufQe189+Wv8/SV/FuLe7wNa73nw1mhN83nzOuV8MGArHeu2YBIbvud8M6p8T3MMFkOPSj9iKej6Bn9/YLeT4DT+4NjYXOmc/ZG0
# DATA dqy8j2V/5hqS3lsaL68BBZie76Vh7lw3R2+xTK4OpadVJ1tJ/FCrkkqeFG9mT+StOcI9eBW0bNlRfWwOXSArdMLIt2ExYR54ehuU
# DATA 2daRemrWS18uXQ+9zOo3wzHsI9u7qT0v3dhHWbeE6oot/wr1sYRz0VlT9K8cOmChDUYjntEhTAiF7WDEF6p/azDAxUb1rBB75yci
# DATA MPbCOP+U47xF6l1qeH9JFmCuZWi/gpF9o4H9IuP69QzrWiWLOeCh9Z5l07kKkl4xqXZRRF2qschNFkbE1B8SGf+FMXFXoVi6OKtr
# DATA rKpkcZJA/UeeSVI50A4PQDI7mvTSTTB5HzIPdRmrGCNkLz0EsnEXyYc3ne+EVcY9WzrQZ9UF74yhtkQwWCwCo8hk8efvWrc93M90
# DATA SjFFZ1IyqoOjJEA6VoRUZytDGg8V99Wls9ryzAINL9DwAg3vCml4m4weG81VNjV2r9Vuv4zZvg2rPVDxAhUvUPECFS9Q8QIVL1Dx
# DATA AhUvUPECFS9Q8QIVL1DxAhUvUPECFS9Q8QIVL1DxAhUvUPECFS9Q8QIVL1DxAhUvUPECFe/GUPHqjUqn2rwsFa/fbye954iKV1x5
# DATA 3giMl6O+VdseNa5aqjrqW7nZzHPj+t1W2+QNIjjAyOqCqGZBAIOWlU1FaXt6eKrSzoXXrFW61e5CQVXqZXDkKkeVZumkXKt9uteI
# DATA 2uW9crUetSv4U9pr8cteu7Kk5BbRfHXQ5yr10lGt8Sl4c83yXg31oFw7hzrnAlvAxFWaSzOg5ZH7EHmvclbrWQZUc+/9Rq1baVRL
# DATA C1GuNuD8rpc/3UNaa6gte83yqF5D3D/dq7TtlUsnoFy5BOhOWoUF3WkD80B3zVq1WqttALrr9Rt50F3ca3drGeiu2ai3G3UHuus1
# DATA u6WOB7prgklYa14D6I5Nam+9vRHJ8OLdWuTDfStBLzCIdzXgwmLeAiquKgtm2XJZPmhjtyw4qWwOLTgiC/5+P6xlHvgLDaqR+N5K
# DATA YjiZZ8wS2NKkO7fqYiSdWZ5HyJmwFV23fKtAkWi3iFlbmjNu4LOrX6V1NLgNasFVmSIB7RbQbgHtFtBuAe0W0G4B7RbQbgHtFtBu
# DATA Ae0W0G4vGdrNh7lpsuXA1l0FqfV4yu2VW9/Ub7LkKFgugzybzOADk/vZol59Hw6WfZlJ7sjFW+B7RTyOivcYJ9oxNWbmx3L7Tu4d
# DATA t/UbfkylF5lN3uV2vJ2yH8rHepjMC6T4zkIw8uzCkTNLENMpoDvSEQ5Rh0PUyw5RF475hOPU4Tj1RY9TrxG+vapj1toKxA6mXruu
# DATA srpj1s9QyOM6qAs9czzb1Ax+jXYObxlJW9vsxuLAyATgzVNZ32S+Z8yCPIsBHlWBNBhsg/j+ddGJWyxkLWq/vFr4VsdTSjG7YY3F
# DATA wEPVmv/nRNc+7+LrLrgIlxvLItzyIlzZPL4yqJLSJvGQaOLKOZE0D2W6veZ7jgOxEMOyF8OWH8F89FbyHt4yLSpxokHPL+7hLbHy
# DATA ZBgTgBcnJ/ZAMk54x6qJJMfwUxno2PYg5jg93hWfJlrpkF5/HOemkiYr2YC8PDWK1FuvdC6tdXJuHM3QhNhDEAiQZs6RDbA7odFj
# DATA QrLHwYU/ITUZ+opcd5cplUgwjcQi9kQAeBpcFBhlGbXHk2SRrt0c+GIANNnY+6UgB9qO6D3MXk44QzoSAIa07y53B5sEMdpZX3M+
# DATA oOHFOVgcILHBkl1vyQa79QW3Wy8KhX3m8kCyYO4tBC8afcOcJKBQf1IR3Tb8g44cI6Upspah+sxVhZ4TBY6rwKYuKCBtm5y6RE1q
# DATA OTx1MyXEQv1jVvs0BRGRfnPKtJphXVTbMwVp2dNjJ0LzVOFUlp8qtljCeRaW9H1JFxAKsFFiPjL2GSsYPqSJMZQYmNakvIFi0Mnv
# DATA yg3OKClKcEucPxSxV40y9JkcdeE7bqI2kDkgoqp6RhAN3xVldomNVWXPWWhW8d7HB4hByqBgBfAIxppof8CFufWxvk/oiom1bFNK
# DATA ejbi71iJqx5mt4wNkiC5tytTvt3ojJtlVdWJPcZsgk0DR2zlnlE9EWXRUSSgAkN9WRVd+8LFGL9EAjZ+nxQszWBpLrM0c+NU8JgG
# DATA j+l5BuqzF6bUGKRGWRHbc0eiUicNIpOnxDa36UqRxH1Tz3fVWbGrgxF159iMuD4tVDDxrES6emfalSwjXowC9q5YCUbdUdukWW6U
# DATA MNnzHQt2ky7geMgNDCqQHaBgm0DB1OLyTatVdzo/t9Bd7JfV91uVTslV83n13VbGM29+3HyMWJZ/F+S4lKFBtBrlYgtDUS5/iUOW
# DATA mPmJa3GPRxatZcj1jXIda7/eSkYFG/sPrRvx48QQyDAF4Va5ITZ1Hsfc+9tBvejz64zjJUPmHpKUax56qiOVHoLG1ilOGKuWqrXQ
# DATA cWk4TLfBwbmW/AN/WfIPHliQlXK5Vy3lc6/W8nLvvizUMNnS15pMomIpgc4zkaNUaUy9S/3Cw4T4Im7WjcwhXBUq3UJu5drgxTOs
# DATA vjrDvAatefYt9KmI3btTmcoe6wQmy7dKodZVm3Uv32Y0pWSZTAynwRibFNNdES0d5idWMmIIrAc1D7MrQ8Fzk7AT7mgc3oC8a1wg
# DATA 795iFZiqrES2PpjLvkK1q1ZKhezblam0mKiHWhRw+KtMshD7tDVyP3oPW8q5ldcuDYjebLY08DR55vfhF8yy91fnVzYaGITf5EFs
# DATA rWubSe8Kp0K5EUT3Kb3wBDaHM9Nh4T5AwxsatFNPVIdHEBSQinPEdeDoQxUKFqYVr7jlE7cqk2KgR66LJi9b9DayzR/MLlzTKqsz
# DATA LhsYNeOcYyBvoNk8vM+rxusyjiBNd6hLxEo2rjZkzxAqKrcFigsB0yXjiFHbTTDyUtcmEfiShu8l3FjjvRGzUbac31SE14vikMgw
# DATA Xv3BjBKzPsfr/wVU62fAbH1BxtaX0ePfArz15eN/BVmL6K0vFoFd/w0//Qo8LTC2nvwX3hIpkguArt/hp6+e/PTJL3YZDsJEWH/A
# DATA b6B6/Zw/7eEOILye/Eze9CWIXz/De38ieDAiuwwB7Gf4+m8IED8FZtfz4FLJoH7sMkc+D0j7kHRAHyiapMUFTufdmajfa4eCDEtm
# DATA Cl884fQPPkZxQWq7pQu1z9Pn5ABQoUSeIodRNqLKds+u0cifxMO1GK93uDLeg3S6jWngePm+FtNBXDfIa0mpXB3Jy9TCbMnovqmW
# DATA wwHiOT0r3q+10d78nVwl3SbMiy5DExPVwted+YmNVwB6bVZ0W2d63U8y0EHGgpgSkmq7LEflkJLDdpz5WAgFKiMsUAV3ipienzN+
# DATA 3Y++PejZ2TF6N51eq3PKpHSB7HV+ZVxtzyy2smeF9jo/FQHtFcyB7ZsDlvZ1OSvgpVhtuS4L4CoMgI3G/wsO/9cz+mvFXMgFD/p1
# DATA wxrVVXDAFpJPqCnXhlLhvK9P2a7UQKpeSRKK6fzOzGyNkC0QIhIyiKfuTTYoSbkuOLE4jetgIzLYR+LrpT+IG3BSut7gHxnuGksO
# DATA A9qgN2fxYQ8Li5HG2hQ1RNaQexnmSSJsTQG3Y4TmAQJVlwedU2jjdM1AsgRZLCB2rFjM4clJrKNKls8YOpehabbsqs2CF6sd4kBQ
# DATA gRIWKGGBEnZ1lLANh5yN5kCbms7XOw24zCxgG5OAQAoLpLBACguksEAKC6SwQAoLpLBACguksEAKC6SwQAoLpLBACguksEAKC6Sw
# DATA QAoLpLBACguksEAKC6SwQAoLpLBACguksBtDCqt1qj35+VKksGa/3u88R6SwhaXnjVBhfr7gyGq13DqqN9oF2lQDvWMrWUabqrY0
# DATA h6SMtAxqokippKxyOafUUyy7StkvvEYu/907c6HX2+UrDL3dyAKvtXOBa6qywMvVhg8BywXe7rc6nX4xcLCvth56DvRWUxabQsrK
# DATA jQz0Vm/lAkjqcdyqLjQLPA5yWuukVh9WWlG5eQ6BbHWdaF4CQCaNzQLItN3mAGT1uN3YAECWu0IAWb3X7ZcyAFmjW09aJQcg6/a7
# DATA lV7iAcjqtW67feUAMttA18Kn4A23FLLc/W50tAsE9U1oY/kgLG8s68dtTi04Mr1HO1yUWfLMpssC+w1jgVR8x0Nlf8macFkMotyb
# DATA cx4FtQz4nMxfnDepXIedQJNqiUey4jySminFZZYlC331hRdUDuxcC713ObNLCtFviT23jIvWbrfzNDSuMq+mlOXKbbdQFmusnfyN
# DATA Bd+Dcx8GDFnAkAUMWcCQBQxZwJAFDFnAkAUMWcCQBQxZwJC9ZBgy1gWE0sOu7ESWiXp3S7vidJdPxzC7k/TuD364S4cqQBxiwe6y
# DATA o/2AP91llTxwFVpOl9E6mu7cejjo7+hDtx7aoNFCaYLEOBSDnQanO7f2zKsO/OAPRNXZHtzY0egBfoauAOyz7BhbT3Fij7w5DvcR
# DATA 2vdrKfLYx5r3Mv14CkkVJQ9MjKc7preiPrGmHwkY9169e2x276ffpGF3gPQx8Nfw262H8vTd4wM5k4E44cc/kWuIx9LU5BLssv7A
# DATA ZfiB1jpO6KXRZzUMef6u0XdG3hsknD3545Sfo494SCp//hIOuYkQPJAfg4lmn9ryB49Wv05Ib91kAFgdkrrHNGO3ME1bQt5MliAm
# DATA SLKrF2hIkvp9cePeephVGO+yxt2/Dxnnc/GyGmRiyVzVHDJjwa2HWYax6FicA2Tj4DVDzhNJN6Zz8Oqr9ub94zlMk4cm5nf0Tp6y
# DATA w327EhFMrD/mqbv/+Mn/Zc40Eps3eLV8C10MIrEQ/F751pqweTzSD/tDHpeU5Y/F0B9ldeGRqSMymbRtcrEqmwcOcrX/QOvZXc5g
# DATA bdXzbtit1Ev5FoWTmColrIQ+qQ7SynDhjXUGbtbmzVNTniE97ykpX7+78Gp+lgOFfmZdk/iQKqtZezCJYlRsktwccEm05AwKju7O
# DATA zlyfamuge0zHilu5SCNY8LUwXVwWKFfS8FBSyKTAjAk6E5fUmQj6Ei++vsRFSTI3QXdCVlZy/vr1OJn3eQieRA6Kr9qD0/EhX4XN
# DATA RZMpZmZrmTI3UbTi+TnCfRWkmUWNjW2jZpaJmFySNRPlloi0SssK2+vlkpUGVsymkxPDy8wtFPDUepKJfPhC7w9gle2q60m17Bl5
# DATA Z3nrat7kmLNIwvWU9XA0n85E6mtg3gtvuLxWJAJUncGJ2K8R+jhPefQFOqKfazjBhAom1IYmVKF/DaJdQbTLG35XGl83QczrzfmA
# DATA TK28bJWT8vqW6kL5TYkjz3EyYUM7PZrkRihFCNgBbD+6RxEbFp1o6sQ6FzbwseQBmiOWC/tUvKHoNp0PKiE1TpKexYxdlJ/iImqA
# DATA D0ZOm9Lqu0uUtAI8ZRN4ymiiRSd69+bzOiDKVNxoKoGvn1ffzd0+ys1+Sz6tvtOaO4YvJJ+fB3SKn3sXVMlv0XBcrZOflUWOZSFe
# DATA PSuOL7OibGTj+AX34OFR1hh+JLB3kfCwuKT5GMajaFFlG6bZnk8mA9G26op5GNkT9LQa5yI2dyzyvTQ2EQfspdkGZeAp8q9+sfx7
# DATA O0kfROJs99AC1MY1cCeXXpGMU1d4KjxD33QAMwZyX04+UMLjbfMhMd2CasTqgJSBiLfxFETUm0+tuC4Gqe0wLbJmeFE4Q2V9vmWt
# DATA WvPtTYzxuu9PmDpAydn8M7YV6hzYBKuEDLl6NCbLQvNSpOl0MSE19C64tvejvxAgRtI9Gg+wAugUFFFJMaEjKwHQLHb4sdRE5uvM
# DATA VNwt5GbWTV00L8+pg7bX05z8GHVHVBCtVLPDkLpMQhqlComFalCjDgkPCxdL19MFU9bkXiyyiwb5h2UNnWRKthsNOSfq3c8Pw8+q
# DATA BTcu1oLfjIdiR5ipQuKzaGgcSIak82NOwJDAeNo5M3ODruos6k5nAKVYCZm7Ikc+NWw35BogGxRR5FQLFgUIKODMCRFW1S+nZ6Jn
# DATA 6Cbh2Ei2jRz0x76LVsDS+izMhlIDW2HlmrqLloKLaddIujZ29obU46Zh3ZhUHmTUKQxsmurcQQF1x1OpX8wyUQEV4UNUaupAnnCr
# DATA mNljc2OhKi+QayMLIvg1gl9jQ79GvqYFt0Zwa1xyTWilC+TKNMpNlc3RX2mKo5o778YzZ2Ws824Ik3Elx142essyB3d/m5OL9pqb
# DATA 9MquBn/kdFfsrFdyKTsfyZ0h+AY5TDUN4p7aBTmHhOxqwc9iI7leZ8dsT7ll/CK2hY9lQz9foZEyT7ue0X538/yqHt/kMIDDvzRe
# DATA 5MwdL+I8j95R0nNyybEczVvtO5FNMpISr0w3jqp52kXVfndRrZwbVYhebhpV3fbDyMqn8+Jmb89i5664+NWWRa/sRa+yJnZmVdD5
# DATA s/RcgEz/yNu7LfsUsVXttt4o5sd0BL+NSCtkWchjIX4dzC7l6twxBveZHse9rUFkFdn5Zrz24S6tcOCoSYTJYM8ztXMK/1CQt5ah
# DATA IJb7HCUdSEenDKcxhnfCdo7xKAw0zsAMFSibxVogpaETmsmWUlLd3l8PackheTLcE5il7NjCW3rkYU6UJkovym7UG/wYwtCUP6d7
# DATA ZTxPKcifnsH2nYzSzIvqx+woGR6fs3BcKNVs8dj3q2bLwJr/umcLj3/AD1mJXyow3cqljTKZedVHbVgpsZfDKvdYh9iIOKBJ59MO
# DATA /x+BF35B2mCeQQj6IP5dpB3+8+PPhUf4O2AMfxM9+Zsnfw2i4VdP/g5Pfo1PhlsojEMSCzVwCTkSIOLnxCgCcfj1418/+Xs89BVv
# DATA +/rxbxGOffI3j78mLvFLwSAiyMA8fB5mGK56ZRMLqfAknjBH8cyu8VdKh2ORGCKc5OjOGmFYRB+gFJVGQMPKETzQk1qj53iQ4BjO
# DATA Wrjhh3YbAwYAQasFtKE3mbAFdt1ww4VSuTq0oakj9jZyNixxR35ZuJ/bV7wO9/6kb/a0bB1tKBHIgQ0HqVT2gDXcrNi2jjV85zPw
# DATA eqbixFVnCADYoAqTvD6ZiWYPfLbs+6XvyvZ5yeIXN8bjWbf/CXGYj6SnTHUbFF0ok1ls17LisaJjFoCG51fB1VZLsWU9K5zh+WkI
# DATA OMMw0j/FSG+5hZcZ4F8OT+G1De7bH9s3GtovOLJfz8Cu1bKQBx6z8Fm1nKuAExZSyRUAkoAM52/Q9RJrzzkWExSrS9NA5Uhbs5uo
# DATA UxaPbL7WbcVWoptW0li8osV825BI6LysWeywq7krK44yHltUnPDjpJb0MNcepy76yRxHBuKR4N9kyE9gNgyAJcL6bM4myFkAyWc8
# DATA WMzAewm9UWZHtVkrhPWA4nwfa+6MkNh2WHyJTV1Wr45S6nRt3RR1Z36m9SvQCgOtMNAKr4pWuOFQs9HUZlPL+Dpt/MuY+Nuw8AOr
# DATA MLAKA6swsAoDqzCwCgOrMLAKA6swsAoDqzCwCgOrMLAKA6swsAoDqzCwCgOrMLAKA6swsAoDqzCwCgOrMLAKA6swsApvDKuwXq7B
# DATA hXRJVmHS65eT5nPEKiwsPF+YVFgvg1RYOtlrtz8tN/eqzahZx79H1f+fvXdtjvO48jz7tT7F4/Z6AYgAWPcqkIa0EEVd2hTFISlr
# DATA eigOolAXoCSgCqpCkULL2rCsdrd77Wht93bERnTsjLdjNmLfzAtatlp3+cV+AeArzCfZ//+czHzyuVShcCUpprsloaqeS97z5MmT
# DATA /1+19H5lJSpFtVJUrj9YWUmUUqu4UW510xg7PKuWi7GrZMiGetJPAX4rSYBftVxMEfwqjbiu9dhaTPDrNDrNVhac6PEBG9XE40vl
# DATA leTjV8oTn+6ymXh6pVCd8vTqiZ7u10ijGFUq9QeVlR0MrUuVlQeVlZlLupiFEdaLUbVY36pVq6mntKqtjY1WLory+NhB7TcWO6hd
# DATA 0MMO1trVRr19JHaw2d3o1hLYwTb+3S552MF2rVqvOuzgRqtV2ah42MFStdIonzt20IWpUfh/c6b1+hRun9q3UcYusuZ46m1uojRL
# DATA r1c7GG56zUVNXy7AsGp24koZWh83FjMvSLndfaPRVkhy3Q1zLyrSDohq+o//TLFOZy6hqjWdWChq5CYf9UIzbah42MBkYv3gAjuj
# DATA m22vQp63VzdTklkr0fcp/zL/+Cvu6cTBVLEupstkitkyNctiTwTgYAAOBuBgAA4G4GAADgbgYAAOBuBgAA4G4GAADj5jwEGf76bZ
# DATA Vi+GktLkqDiTv/B8o3CpVFjEytL89FCqcEGXbBbzdV0PychBN3ayS/IruXStHT64E/1//2e0UuCnNs7/4OwrkkDaGp77wmrhRXDe
# DATA REtdztHJRg0fgh/1Ecuy5EGC9Vnu8A3TEkGPFNcKHa+5MeITF9xd/Eve9bp/lE1zByXSPfqRO1ei//Gr/87EZPI+Xy4VLum3Iu7J
# DATA oYGPtCizgBALZ7uPOtsdznT/0M90H5cU9iSc9U652KZjwm6wa7g7cLKXzd7XdsmFgz3W0+FPz9HI86CApQ+znzUDLCsJcFICWNJf
# DATA a8/q3xBqlzYEfU2343RtXqbrEefYB/hh9FDOaN+iE5JNS6SAtpo9nAe/g6O+IhdoBN+1Aapw+XhXjyebyk0c32/GUka7FG0EfZhn
# DATA kWPRnJTCTaae3+vQVG46uR3aRBevdPOYTsF6PSgYQ8EYShtDmRE1iN4E0ZujzKgnQwznlrZXIVq0Bw5/8e5gwyni3HbaDeiG2I42
# DATA 5C+joWbwkUNMCy2KW3R5sSpJjJrEr9I9avE4EpAv8h2qQ0M35Lav3ZKjmTIz+OsuVWfoH4uVbHwejPguVLUj4L5mw30hK9QnMVnf
# DATA k14zGfYlbkeVhZY/J18r4bkystyVv54GeJdXFsfkrtyZwk+yparElWvsFahdta0UuHL34UDFmgZjCsY0KceikJUd9hQrkcgW3hQv
# DATA lMoyqXmIee0Bvch/Q3kW7JUl1ItUpQi23yCe75oUhEHraKpGfVcMZXvmVDuNWR3kCztnBaDdxpvaJHEGXYlZKQfODdxQloLBDZ4g
# DATA 9On4Vyeuudsz19xtPWCuVrqtuhu0RTgQNoUNgOrYNOrfIyF9Qc1nK2YJJdFhrD6R9FG1b1SBLlLXLJ+RHkMTFyWjKbzgBiwwNGkZ
# DATA 7Q72Tl9liZxdXJ3Fo8kx6+zNabQyMy5pnb1JASKW48YACfIBUSJNZPdRrKDZpjKyULoYxPnlAFG7fcfT6mLfXjSn7OS2p5LwvFI3
# DATA d6SmHwr9TZgrrtNJ7W+MR/unr61knp6C6ro5c3XdbBLcLpsZGOtjHtVoS7X0XWfAqLdJfzgCW9Ta32hSQQuqXTvasbg46MvTRKMO
# DATA GLU+Q8Oo7nVNeFXigMcBe8XHCTQhrsy08NvpKy2ZswurtHgWPmad3Z1cZ3Y+N6OiKgfyu7i+1B/BOHxOA+hCI2UFbqsjRuSRW2ae
# DATA EG9ctCb12xV8FwYhipBx3lPLk8emot2xHJ4T8YQ+0S5nMO7FaX/ya6Q0a43c7BjlOk4fe+YnQ7jU80EdO8Fod1JrQ4X6BpEc72IP
# DATA 2FdBQgUDml4j45usrPkAmt0ylfVG1khh7ar+3Rn0mWxGTlRNF0uYOxXG5Fnws3mPCI624GhLO9r8JhV8bMHHdsLNxok+uXMSnNYl
# DATA ua70OAOycdPGdC62xwg1OCfyXMKTZWNPaO9LkDW3nxoSNyMrYfP7EaCz+CluuPK+iqlxR6HOajNy2B5ab5kDd8m6wETtzbd2jgTc
# DATA 6QNiwJ357AHucrFxRf3aguMKM0PuNJqH7kL+oYwxpSBTpVjKKuVANDfE3kP7hIzPrl4Q7BfD2uEigjUl8UX1wmQvX7Eot9xFMNmY
# DATA uYvvwi9TbqvIba/h6n3/nkphiptwIqLOmqaMpoWltvf0Qup8191DeJU7cNJjmO/sL/uSz0bXWQcBOoTgPixKT4P/T+dkG7AG75M1
# DATA 3bnrjMECaeLySiZuPNq549WhIWOLeuyNu9+qa8uLTdhZJIBLVBiCzKTdeT0cY9TYwi9NTG4r2VKpN21k2PEUq8KOwxXND3ToQ0gf
# DATA LpaxTFSzd8dDgt51Y3swEv1UTyB7BojcD8R4jhFyGEU6rSHOlHsIuTfsd0uHvz74/vBj0OEAkTv4YxYd9/tc/Bs+fI67PgFy7mN+
# DATA HeE/IM8B/sZ/PyI4Dt98Dezc3zsk3JcHnxuFdCp87VI7FVN2wMQ98aa+WObNyLWZ6K8QRh5db/f0LJaK3pu4Eln9drGNBOLoon6C
# DATA DPd221n/9HyPd9V3SleCus6294WuO6BLWymi4jSINyjMyMO7gG7Aw6Yi5F6igIZoTUTyb+VJBI5cvCJwg8JFc+Tyq+b8YHLYCJN3
# DATA eHBqaa/2+6NgcteaKgl+HkA5Cb6C7Yj/Yk5Q1xVnc3aYAJSbrerOHCinZdYUM6fPwU3XVW45ZQ0bs5ja0QEKlottKLLBh+mN465Y
# DATA 25tjOFLRaTC2vdwbvbdI6wd3X7v1FnwhHUPK4PF35M2owozFBqJrcW8G2lx+G51s4uT2wScFO5efmYCeC9bDOVkPFkt3YqPhmXAh
# DATA XpzBcE72wkzmwjGthYszFrSR5hWGMxSezI52HhQ7rxgImuMmMdwX5FDBlHETtSshWc1PKBa4MnbGHK65gfc6VxAtcViIpMgI5dLq
# DATA +DM+ZJ7ooFDvHwtsZILtMdOjyuT7LnwmdJOORjMT7gjSGhnfrIWJoUAewCIcqp/D/NrFWrknBxwkIuiNwbuY0SLJHlTluH++HN22
# DATA 6dYDCgYWlnYCZ+wWPStgEWRO00JIZiwP6uJQOngLhQzoiZSe5L2v7hqJ5ez0haPDE/LsXQSRmSaBUg3Mu8C8C8y7c2TezTh7nehg
# DATA 1zSz/MJXGmfhUT3pOiMA8AIALwDwAgAvAPACAC8A8AIALwDwAgAvAPACAC8A8AIALwDwAgAvAPACAC8A8AIALwDwAgAvAPACAC8A
# DATA 8AIALwDwAgDviQHglYrldrl0cgBe+akC4OXtQM9EwfN4caUYR6en0eJyr6cUSquNRHFVqiv1aidFViuVUAGVKWQ179UrJ351o7RR
# DATA qpVP/upS7cSvLjfqG5X2yV9dLp/41bXSSrlSP/mrK4XHVteV+mOr62rlsdV1rfjY6jrRr1caF1ngiX59vFeftsAT/fp4rz5tgSf6
# DATA 9fFeferOVXhsdZ3o1xdb14l+fbF1nejXF1vXfr8uVWsXWeB+vz7mq09b4H6/PuarT1vgfr8+5qtP3bkKj62u/X59wXXt9+sLrmu/
# DATA X19wXfv9ulysXKipsHLiV5+2wP1+fcxXn7bA/X59zFefunMVHltd+/36guva79cXXNd+v76QuvZdD5AGKddLW9Va4UG9+ho+Jp0O
# DATA 9Y1atdLKvQ0odLmtXMveVqGjo34cc8wsQDy4fLGWeGSxUS6XsimpFqqAQFe3SoWdcjWC66SQKo2Naqe6Uc9FsjdORFMvxzR19ed4
# DATA NPVGodmp1pI09eJKuViqJmjqKb46aeobnZVWN6apV0u1WmXD0dSbKxvdZiGmqVeK1VapcO40dXEGL21IkL7zdOpmu8Wix97Whjqs
# DATA /XvSQHS3FZe37WYDNeoSoMnwTGGiZ6Mda/Sz6mvkINhsYRk1LyxjItDde+p01rpWl3FaVt22i20Rcixhq4mTXFdW8CP/KUSmFuHw
# DATA 7Ax36AKbsAVbyjxuehnGD4xMqKmNX9NtK/frbk70gdnrtS3MbQOYWNDY072YOlGQ3N4uTIat+zU1xR2e19bEyS1+9QBVD1D1AFUP
# DATA UPUAVQ9Q9QBVD1D1AFUPUPUAVQ9Q9WcMqh5bjEa7YX7B2XfINQRIRPsjFv64qsQqGbLFVt7eF1y5ioogRqjdWVV0Bb7UMFt26vg7
# DATA FZlYog2yCj9LrSrfcpWnsmkIMTFsdFkaG8S5+Y2d0gLSmTC6IPYozLba0If3dgxsJP6lpi8Y7LX5ZKlMfmAzl76xPMJU3UGwW62y
# DATA QOOIB1XmL997x/zvyuqPf8T/DuUx9y9vIuw38jjtUrdRFk5PVYHVDx8g8AmBmVdKi9DHxbIfh4EXKRl3pfrRPUmKLGNdWu5bPP2d
# DATA 8SZ0JXReFAGy6PbaG1ccNr7V6W3P8w2X0sXzPM53Ck3+1d5LCq1/SeR/Yh3e1FP0ASqAg0U+H2H58dBbl0ciFM0+koOzYYlwVlDB
# DATA C2rqqdChvNC0GWri7VGeD4o7Tk1IlYQo2WKA9FIIsYYsvn1xmjklBdzrTrBkP3QLDUqkpeRpcXfcyBeucmah4yqlkUOxD5MBKrn4
# DATA kjeSYp0I4DlICHQEnbqgU3ccnbqUmEtQrAuKdTmaP5NZFk+Kkh2Cc9lPRUMrmSYnZbeWlHTbHFMal8JMk7TbDNiiT95sr9Uzj+b6
# DATA TtRYrViV0GjTknRJtFZGjs5dB02pW5yaMLTYhKs33MpN/VznbaOYFpOvaAMPhFBPDCBRN9zGWRIV/T0RqNfHjajlG+mcb5e6VykW
# DATA S60pozZHxFbk3Sk4TypbIc0dauMjKz0a15ZDKEf+gNfYUxhAy8p6caRyN2OmmqTUJ/l+2dhFIrcXK92aqdHm/44zpCJrSFGxjngf
# DATA VSrGelipJ6aEeqJjsRz9nDNn5pbW1pi6xVZ/zJgry5EsGhITreKBFYCqntrFBFU4tihgXFKhT0dujrGCWekxwQIqxqvcWYLRtBJZ
# DATA M0O8logZ1aWzuNLAtoFhG0hbGQxFTY7qZ6PxLmdohhxTzxltDaHy3vgPlWaFK9AqFHuGi6/dfVOpdnJpPoTomrOodALS1NNXHd3t
# DATA iCPTpk3Ark3PFBMQsT/lSNvq7U3Ltryfb3sXh8nglRiLYJFCom3Gb9CDEnm2vVUFFBpUUi9Qaagi2oUkcWNrV2pOpOSabQzhPUe2
# DATA MYJyNgMqQ2fhT3aBEQvKWdaNADqbcS9zpppQ7awpZ4oBY872YF+8vmnImiqD/fAFzuJZJxiowUA9joEazNFnxxydaGY+4cLK/gZ/
# DATA FmG2nbBTtcfg3/Afc0KirWIs1PgW0esxKKwnVX756VITPQro4IVyKG5OQmRe+CkG6HRPtcfREkFejUIqyMscNWtuy6e8/pI9Jqa9
# DATA H8f8ezoRNkf7/ZZNjlFfAmsifcpMPPiweSYIeXv3ygfJVwoCZgNprFb2S8Zm3LLK01I+1hgTgy1fvNlYZVYeWHgd413PlnQMTkz2
# DATA tEftcsFhvpIGZtIc9Rx8KXxFui28NO6x5Wf1trVRZIhdRxI++ubFCBfAO2G6NDdgdRvAR6q/8/SrdgVLAAb9+M6OAr9Rmo6GLN1N
# DATA tHybhoj8ILlqERlwUt93OwOoCgPQKPseLIt4/SFqZoa4qDLJCZ3wpOEIURAmzXRuZy2mkdKSZFN7Nrlm8eeMfa4ebH0aZpquMBgJ
# DATA oStOwZJwlWKGKlPbUxJ2awgjsrU3PWHXZL8hGtHi37fJM1/qSlos8KjJpiRlxJJ8OBTVbPhXsWTDTzjhOyT1ZkpqruliL5uaZ1Ck
# DATA OHCTgxV/Uis+3eSCnzn4mU9twE9cLpyfn9nxxNM8DodVeyIxXxfBX7Y7v/gBpGmN25FdcJgyCFIcWV/rETzj+DFu3PO+cgDfxlEA
# DATA 5uLMQGNn9L8twyATlgQY2wtixrJbJqS5wmaXnb8Zx/1kBrHZh9dlnvw5+VrWupht4refwijO5kz20l3u+EkQE8Ywn8dW+pGIae8x
# DATA yTKwX7p0Vo6qluoxONOy62+gf0iqfsGYEPRXFML0RLvbPey0/SbmTR+V3PKsqZVAjngAAxV5hLEjlUZG5/io8b12kjOun13qgHSH
# DATA xWS3afykzsCkvm5RyTJADDuyZ2E9008voNrtFegAvN1E2NAWB0UMrUlGtct/m3AaMbtkj8CjDHFkH5LMTIS0jjLL0Rq/foAduMQm
# DATA mVhCYEab3YxI9yPMUYeuoWYywKOpAJv9EQPWZNUhKzY1omSvwhhKw2bP0JvIkm7u6kidqs/YgWJGxziIJFGwnnvEIXmyXOS42rWM
# DATA UjimHA6T7LClQUzCtGoPOoqPMiu/iJyoh2xkKAxBhrb2DN7HzUJHc7J/aKsmD5g9HgEXBS9Pb+Ahsw/+r8NPDr44/C2p1gffHP4O
# DATA ROtHh59GZGfjhz8BkP1plp79L4Bjf4vrfnPw3eGnuPrgC9z8Z1z78eHvFiP89T3u/CMI3L8iRZuPVpL2x/j3l4Bok6MNnvbBH3AJ
# DATA SdpfRbiKvO7f4bFf4rGPeDew3L/FT7wTjwCDG28Dlvvwl4Gu/eQvCDGIDXY6SyTLKSLLcqdkrMKhNwHhbcs2sOyW3zIzRNPatIuK
# DATA BBPnFMw4OJ8ML8zQrjD6DS3UXthgsdE6laJ9mzdhDOoEdHZivRcPDxcNz/Zq5PyI2aZVjbyVnnwhDXOUvnoDZ6PiJSk+SGPcAOds
# DATA 6yxR2XiusKt7diYzoRWZRd0zysqeodLOnJR9bWtAnfomIeaYU/vWfkUBi9vJECVlNEG9ZWLA1ecLiwWD1IMODtEhrVsSJgX7buR7
# DATA qZojHQ1tcMpx2t9kCybuTY+LfX1k4gP2Okzrp5zWLd76eLP5s+G5vcCZ/Cwn8pnm8WNN4xcyi2tLdFmPo30fa1c5D0C1y6OGh07K
# DATA ngzexuMj9byokZTIw6ZIZeDAjeahy0DILd2y1d1nLM+bSqYdbu3vbe3EFebFQjZtaRhkMafiWYjUNweRS66Cdy1zWVIDxrL2mnw4
# DATA Lxwz8qMIdI+UTCyKzrqFZUZVPgibVHBmQCNfzTmo1LPA9ICdWg9xrhwgG+XV6o1Un8IWaYvOiMCXDnzpwJc+R770TFPKTOuVGQ3f
# DATA i7HdT2K6n4HlHkDSASQdQNIBJB1A0gEkHUDSASQdQNIBJB1A0gEkHUDSASQdQNIBJB1A0gEkHUDSASQdQNIBJB1A0gEkHUDSASQd
# DATA QNIBJP3EgKQrpXKzWj0hSLpb7ha61acIJO12nGeiR/vlQRcr4FC1QukBiGqv4fPfpMuxU13JwVs1omKjslWt1B40iLdqJG9rFdv1
# DATA djF9206xAhYVbi0Xlor1qFTGH1G5sVSpRGX8P36rLzWiSjkiPKu4VG7IdyVeXo3KK1G5yKv5dSFaiSqNpVLRf6tEQibZVuV2tVkr
# DATA 5LGtctpGlempPyiW0oC2jdpGcaOV95RKBsbnU9LKSWSwPtcDeNXi5ltOksw7zWp9I5PCUql2+hSCmBSnsFo+4xSurJxBChu1OIX1
# DATA 2tmmECy306ewLF3inGq5gk5y6hRWyqXzq+VqsXH6FIJLd361XF0pnkEK640zruXjgPR0ErIgPZ3PPJDeSqVaLK8kQXppbJ5800yD
# DATA 9LrtlU41BunVmtVOveFAeq36RhtrdAfSW4F1XG6cO0hPwj+Xpln3y+UUn+4j76Ysiy7hEio2kqseWwhiY9Fli7Jn0OP8Uqnd2VxI
# DATA PDlF6Hu1g3m911zUtKed32VxfeuWt8D50vv35smyWJt1T23Zmu/izy17WedjIht4lLDcnWOBRwysL5yBYUvH3AKq5DmgxQ/nPc94
# DATA wbJ4PtOakrXByvC8EnVur+SHQ2VescxUw2b1VvkwUW1n8GsYVnG1tTIZuhfX8KJfJ1NWEdnWZrLrNSPj7J5eObIUYKufuIyKK+p4
# DATA 69EAAQwQwAABDBDAAAEMEMAAAQwQwAABDBDAAAEMEMBnDALItmAWiqtinS42eehzkRK+w0WRYcMxFikPOR22qq2l1/7Pq/xxia3l
# DATA qjxExSNWzfRmPiJt9xBks1hZrGGMBLwtNUKayxYW7O3u6qvyOtcQ53G+iPy3vh32Vs0d3qi3cLU/tZQIkLMzVpw+8x6dJT9YfeED
# DATA +wYdyfCNsXM/MMMZ/kd6nb/G2OXRMeATEyV5VQ4BW1tRCnQhlav+6gvIkBy/pDEq63Z2PzkHxyws68lPg/nDo2VUMhC8BTHnksvQ
# DATA d+bMeT8OFHGrBP5QJWT1lDHaozLwbuuhY2YBh1MVc+cyticWL5F7PzJvX1DLP79ujsjJ3mBzczuRk8Ue+jlbkWZJHnqPn++7KjBA
# DATA xcGqtEpr+49a1HlkdhcWNxM/vYpFBBr2AFMWhCpwjG9fK01eg7cVXsR5lSvwUF7dXN7EtTQWf84L1sSon+ephUXzQA1D59cL9mrI
# DATA 7MJr0ac8xm34sO4OkvcWitl7Ly0XakwQMgJ92b35TT7MftCrqaSHfSiWOa8UD9S8/jXYnc97Yh3VpBV4SwtTBBMJd5znH5eKwmwE
# DATA LqohVSqZt7/8pHFV2uKqt5BhTS+WC9yBUwAk3SgDaWsfmTWJKONbBKNtDh/Gbf+qaRof2T4gS+A9hhtJFa5dW32IUPzBw2U5VS7t
# DATA 8oO9X/zCfPmws/Feb8//SUeLawsQf4e0zPXhUFq3Hkn35mnmT4pI28EvfsH14No1JAhC9jjsq8XHcXqH82ROYz5mLwIOKu5EOj5q
# DATA R7n6kaz2/TLROtI0J82L7PF1FT1SBR5KH+opbhwchuNrz/ZNjDtuKZsz1Mn5uB7iLPYTgx6rzN2mU96Cl0o81NRCziO5x49b3KO8
# DATA +6RoX9Rer49Rn5o7VBu0bIKWTZ6WTfKgdRC1CaI2s4raTBQgPy+xm+vcd5HZlWoT/Y4v22KFbx6fgNpFqIyrKYCv7/KPaJ7VMbqM
# DATA 3RS4147Ssbb3usHJfeEkl41qeFoSWmNDjCZ0aZqEtT3mi2TLcV0qxu9zyJLyHohwBmpHNtC2dKdJqhMP0OuTBeP2k7yScD+KWSpb
# DATA 1lo2sgQqyJXJgrAenLgo3KVx1uXGYkrdevq7irO/q5gsZt5YOta7SrO/q5R4l9xYPta7yrO/q5x4l9xYOda7KrO/q5KRWn+heqx3
# DATA VWd/VzXxLrmxdqx31WZ/Vy3xLrmxfqx31Wd/Vz2j//5Cw73L6qu4PjxRXd1fvv4AxNTtVKFIF6tE5M02GPveU7QSj85gKacDmM6Q
# DATA XD0QmyyL9B1KLQ0TQ54+obgYlRejqkxHdVK04OkSHSlGEMijFSi840hgXsIwUeX7TyOOrwIz8GS/nLc9VpXCNMV1g1UE4yTIZ6rV
# DATA eHw9sBmkzJ9+MaEAbQ1Lp+lLp7BS+mGulI4LYn3ssqAS3BXHeZ0HwtOT3zxjbqcvXpoL65yIkxUNQTl56HqqclEoMz4FK/sEiKM+
# DATA JWKBM8qbR3HkoDWu1Gtp18t6Ygelg8U0VTSpkuQMrTWj0NocisgVHaMwhng3zCrYV8I/lb0XFWvd1WW8hHZRh5HrdIlqWuQNpqJi
# DATA 5UZZ0KOS4OsFgZORiEoF2iSbTOQn8XJh5FCXz4qhH78UafaJZmRKO/YiJdMfj6WUaJbBWArGUp6xlBiqgpv5mXczTzSyHr+mum35
# DATA aM5NkZXepwegj+skGCnWWN8dsmtSBjjVyTbHWB+Lq3nYMRrYGXlvdBenAO4pgw/MEl/aUMqxnLAasiLq7jrMq7Yby4yE2nX6ypw2
# DATA ocUZNR8Mem3Z/ewPeiNxiQ+tprYOBzF4PM6YVXSDEjem6KiLp6mI+kj2SfUoMSffbU3LSOIX+ZB9pwWOkWW8gR3VvfGeGm4iI0fm
# DATA d9sS4ZhisHWNzjb80DiVvLslDhiDj+sg2IFX836UAHWrOXzle+Jjd09TbI2+UYO3hXIHMTNiRoxi6eftAQNZ9kjz1QC83aZADb1h
# DATA zwL0IM7OwsSje7u7BrzNR4hLDlGRY9WuFvR2U6/y6zziGQmOxX2WjkW/a74lV4DoPejIzviU7N1s0q5RbvHmwKnO81sxt1ATNIu1
# DATA gi12HrWujRzaEAPs6j80+t7a/GWX3FaNNP1IC7HPuM7BuEUNGMGgq+8qPsQb500Z7g6ajqrixGcoy9Py84rI84tnjBs8GUDONiw6
# DATA WYJ0aC2qBWoU4QecpPZkCtuCyeAbluiTXDSIqTdS0xCXd3lCnV3BzYPaHIhDVEwAX/ReR+DzbHkoxh2tJCFPw7LcZFPeJokeiRn3
# DATA OTFzTwlOuXQm1Z46ihT0krZz2blierREtRTGaY8wky2TTSKQ1ht1l6zjmNPcRK/yNCdycqPE1cKUwov9yvLKU762qK/FL9qtXOc7
# DATA 29fIdol2mpiFpcwC6URn+zbZMLktNesa6x4HHW8QZk8527fK1gnjvid3zOQLL4+3T+mL/+GufmLEJd7WHgyGI59v+XsQI39NIOXh
# DATA b4U7+bEQLn95+OnBv5MoCfrk51nA5e+FYEk85S8jsCfxH4FZfg045a8jQV/+8vA3+OcTJVyaB+NFgrUEFBOP/tbSKwWMicu+JuXy
# DATA 88N/wG9fBYTlk79uu6MrLZwK3euoKcxNo8EYzjlh5KjMtJlesXNGdQ09RewWYuO+tV1gSnHWawq8VSd8sWBGunIjBoVmYVPOoE7l
# DATA V96RiAuMhTjV8S4sRjGiAskyXsPZUeCiMZa5FXN+QEtplyNv/WibqSKPkhezsbpLb5mWy+ntLGmWMFZFSMHsYWqsCbrEbiBZzlBb
# DATA Zw6yXDOhVfDMNveXHja334tJTTCrydsh/sdki7Zuq8njRphlh5RnM3gdwJ94mMxCo/oAkI9kAx7tcl/WBoaCxPPzuxmS5REtb7JZ
# DATA ktedHhfR8ohMBJ5lmONPM8dbmOVJp/ZnwjV7YdP6+czqM03qx5nTL2BK13aZUwJuQn+M/ec8CJc5WY2wDsVfwp5rmm1SzS5TuSj7
# DATA nE0We6/FeZY5luzmJVkCn83Nw4GCAnVs2uC+uaS3KWnrJ1B7s8AtE45uJslkw2l/iruboX4A9zVlD1iVD0ZKBYzeGsUmlM78sNwY
# DATA 5d1Fyno0BBRN2OvL3pKjXdLa6ekLjGeYlSYbWWseGtL4VqGe3BkiqLnDQDlJRTMS00QC7LqdQLsMtMtAuzxH2uUsU8xMS5qZbOKL
# DATA Nu9PYt2f2rgPyMuAvAzIy4C8DMjLgLwMyMuAvAzIy4C8DMjLgLwMyMuAvAzIy4C8DMjLgLwMyMuAvAzIy4C8DMjLgLwMyMuAvAzI
# DATA y4C8fGKQl6VKpVmtnRR52eisbHSfIuRlzs7zceGXlVJUqdUilFtULBe24bGNivXCjUq9EdUb26UGQIGNFNcS125kcZg7xRUwK1HQ
# DATA 1eJSA/9eiVZqS5XqUrG4BGJjqfo3b1SKeHajul0rw3NZjxr1CGS6pSouqSwBfVlcWSpVl8r1VJ0AzLbRzvIBy0h2/f1iFVRMOEYa
# DATA xaiwVwEUs/Cg3nitUk4+o9ZqtOul7DMalahaKby/VCoAuYlElSpLRZQFUlRlSpca9SPImi5xGY5esaGva/WGXC21pPprkoioJVVb
# DATA 1JY7VFBhIr3taqNSqZyAlift19LytCt4tLyNWrVTLs5Ay6u1OwlaXqferq5sxLS8ardG29rR8soblUYppuU16pVisXPutDxp9kvT
# DATA DQPx7qd806gqnr38yHuAtQ0S7DTNdBbnZso16//jP+jhV4/aQ8g3dibB37xUHk3h8yF7euPxIHuVLGQvfswxIHvWATmxjPySNgVq
# DATA MHam/fkeo5LYaWIMuElsQhiBnbvNBldhMvsuLtdFv6immBNHlIQj2gX4XIDPBfhcgM8F+FyAzwX4XIDPBfhcgM8F+FyAzz1D8DnJ
# DATA G08jLFmbB3l8cdqEJggiLSGRG8odTyNHH+NosL36wvx2hu9kcrxgB7IX8ZgP7uuy5l7EPxYubScbmbT8heV3sYeIB7yD/5EPddWZ
# DATA l+/M2WPncVqW9z5gub4z93LmRLp5wCX+bUlR11yEgn2qBT9ZtlJQCA8Hq6ccrA4Hqp+RA9XH1Qt/vAetxS8Zu9KyOKLthBbm5mDQ
# DATA 5tniSPyE7pitkCT4kCk624/7fPbTcEZR/n3GWu15B8nPWrU9/1x+rn77DMfkYz+t0w/vqEAda9vKTprG4TRm7mLbDS5+uGD6Rslb
# DATA m5qcgDfuNyGyqG5g8nx5fHJ8kTLIsDXjzi5rRuqZ0gOMU1x0TNsDzap7yIdrU5NXpA+fH0dEPNNM9EBuM7ZOHo9YzeM4zeruDwZV
# DATA MKhy1OjiBhUEa4JgzUntqIn22vkI2ciYbrsBLCnVrhANjK0BSNwIkNzyRMUfm27aGQAsMS+/bGRovNnrmJrFagzwIWcoWGzmfjuZ
# DATA wxkhhePN+XnKt2eiWvy2yHvr2IjWSIUUjnznIFz8Cm11eVEf2iEox2jUP3P5YBEtfr0Pd1dzT9XL9032HjKjOCxEOe4t2GbnIVs8
# DATA Fk2lPcudGYsGeKo3nO17q6o8TYnvdqQi9Haew/R3tu8S+uMteK9Fiok7VcK3V1kYYRstNRHQMhrvokN2zliNuh4PoikLGtXZJA9W
# DATA GSBqcJ+xRHSKNRkvy/SRScckbrJaQdHOvjM/dLRxOMoYAOkrqrvtoFhRnosDv/2YLrQfq0/phKYnjkYTpKVaBCxaXSlPl4qqQCIu
# DATA Fd2hwDeczAJegczOtpOf6hrqAcp+0SlkDczobCVNufG0b7WSZEU0HG9sUCRf6kWYxGwmCGYlvljnAdU4Go4p5BXZQnM6Xsa92dEX
# DATA uM3uptFNnQ31+MNZfngGRViAhAVIZgGStDDDEiQsQZJLkIkLi8etpWl4HcK02ELkMZcCTa4wfHHsUcfo7lkpyJRYpKB2rDqkQR91
# DATA dDHj6Tzu+QKQnCu3H5KfNFZcSFriUXvsGF0ZYxdq4UEnR+lxVrVNye0uyDHbcuDOpntjP14dCXd5Y4zzJE6LzyRGHI1Zt7E5POoB
# DATA 6C16W3f7BVjFv4yFZSwg+2MMz3bfiIrAlrBiZGTTzVmNXsHU7WUlCQE373UhBLRKzd8/1cAI83LvCjey+nf9dCAjbGz4cQ+ecyy6
# DATA jblObMuBceSmL8cC1RxmeFX+mnwldop3NiSh/GPydRiYBwzKwpXX9c/42suatxdSmHJra+puvG9qckaZYmgmapfBwNrtzRnp2HJG
# DATA 6LJbnkrwgy5UTTkmyyEF5pJIajccaGSBLmzHcnklem/HZSOdbleoVI4sv3C7J6ymdkdgQuitZfUS7EDdEnqaCr/kT7QSnRS77NUo
# DATA rwu7MToFdlQOk1GSCAo1eqJNhZ5b8VgBived1Cx6riyLrXvbSGFGtMyMdWgOal1sAdaOUYBvY028Lb57nOvAcjEuQq5RMTAQxeUP
# DATA dGaVQ08JhoV3TYgORrJrsksgtrHEVtJs3xls8BaMfh1t06gKxHfJppmhgEldnEVxeb3kmOW1MrW8XJfTAnuTkp/oF5sdV1T0Jsg1
# DATA yTJyCC4tyOXobcyZCKOmSl4PRti+8T8ZiBiGc6XEabSKusMsZx7ThmDcOu2zKCo38ByzoOpTC8qMYlpMr9GPo+Z8r++1Knk1GsRD
# DATA pHIkjpjmcNvsnlrfDJ0IDINrUqtWd7pkmc2f6f3b3I/9hR1uATImX8m5BI7JmCf9kJK6gq6Qix5rn6weo0/eIIiOYxr63RIyvaSQ
# DATA K9fa/K/R3ZRaZwrS23nrYM+Sm3uWCIdbYPOr9LCUp9oiI2K8vBX542xgxdLsLewGpDk4R27jsAHdBHEb28YvsYVjvLvq8MPqFl1Q
# DATA PHGxscYCwQgvDiu7iWo2RdXaojowT+QMTBuFtaIuKNIIh71WbrklJ2KNrfMnYveNFsMLkE82UXBWeVpMMBOdRqeIqUlDibblvXwU
# DATA Q+yH4oCIWWK7OO4GW9xHif03BYlFB18cPIoE60X617eHfwfm17cHX2YxYv8vUF9fLx18QwDY4a8IIPszcWGggX0OvNh3+Pdn+Pf3
# DATA B388+D4CS0yezkd/SejYo4NvDn938PXhJ/jvp3wTWWR4M57xCE94ZMFkoJEFmthTQIHu684P43haRqU+pkDvdga7wm8UwLpM7eh7
# DATA aiC2B1Q+F28jJxrPJW3EcOUqjtGxsLq8ASNITyXkxXk8lSr2Ks0lYbf39wNOzPehmIHgomliyQo5X4wYtuPiPdzrtpXaX7IsMUSX
# DATA 7XtjLD/qTNcZniVPrLmniAIcN8R0SgsWli42BAJObNZaO3Om2DVI1nDXsaMbYPsxoLq5I5H2sgWyLfskUZdLiUi4cCL353Y5SNLd
# DATA waE/Ln45l8g+IjRMhL4BT1ZnLwcjdmSjm2ydJPrS42OIHZmDwBELs/tZzO6WJ3bsSf2Z2BS5qAn9jOfzmTdDjjWbX9Bkri3SL4M4
# DATA 3Orxd53zQIn5eVXHsIngwJbpSDYfkhllDlwqbWVxk2hK1l8ng30b2n9CVZKs4fDeeyZWhQno9XlyjMf4TJHMhhIjwEin6gfkdRlY
# DATA UzsmO2mz0Wm9ZW0CwqcGDLSjTcC9Leit5NkFY+ou9Pby7AFjDQj4iHYAd69GcJHE6ejROS6tCe1rm1HajCEbw0WidTZAVMewPwoc
# DATA scARCxyxc+aIzTTTzHgCY0bj+MKM/JP5Hs/AxA80sUATCzSxQBMLNLFAEws0sUATCzSxQBMLNLFAEws0sUATCzSxQBMLNLFAEws0
# DATA sUATCzSxQBMLNLFAEws0sUATCzSxQBN7cmhirWopS7qalSbW7VY6jaeIJuZvOx8XI1aslqPySv39pXIBxK9aVAdOq1rbXqoQq1V8
# DATA v1gsLwGpBdhYsVCK6qUlsL+ICsMV8JcDA5YsunZ3ZaXezRDGCPiqFFaiEt5RqUeVlaUVfFGKgBvDI6tRlRgv4Mvw7BW+rrySfGy1
# DATA 1mg3ujlgrnLBA3OVVqoOzFUsJNvDRqVe6eQ8oFrxHlD2yF6NbJOo5JHBSvXj3u+VS7lcj8ooh1I1aoChhuzvlCpFlFHEwi1IEU/O
# DATA iF+LuLJSrW5V640U6czdkCGd1U7AKZOe4Thl0sk8ThnaUb3enIFT1uyWE5yybqldb9U8TtlKrVuPOWXtRquyUYk5ZaVGrVyrnzun
# DATA DEGaR1LKOL/Y62bAfHmOsrK4yZYbsj3GKW0hSwJzT7aYs8RKt1IFlgv/lKridEygubRE9QkmwbM51UyunGOt5Ja7qbeXKuILFDde
# DATA yrZRz9MUhJfN12IifVOm8MRl1gUWkF0B2RWQXQHZFZBdAdkVkF0B2RWQXQHZFZBdAdn1jCG7jMXhcbhwAmK0+ga8A8vYH8HChmbf
# DATA O3M8jIXcP0+T5rL5Ts5H8Uv9iGUWDVX0GrE+35lb28UC7wO6KDs4bgM0Fh99CaXSHatcmBwP63o6V+aslewikZRFpJY9zNU0h7Oo
# DATA QcZH6rGbphzS5gEVdwZL9f4CZSscOz7useNw3PiHetz4JHitJ+AYsrjvrL9rOmVLBaxcunOPKufwtZ6Uw8tP1Rm+8wBuJY9bnzFp
# DATA K9UYTorY8hyp8SFyU9IxFoTyjCogb1RXpLigO/eKLPBFV87q0EnzoVBo3+jN6UFY13weIsYJC6aHPO3c2cQhbcj3Wdm5HcqJDrpU
# DATA w2+Ph9JAm3CvGOl7cyZe3m0TsAbbGmey9cC7TYKlhKF4utwk3RAtzj36iSIJTlHLhFut25I36tlJX+CJyo0OXwznODxiG0548hk5
# DATA 6uk9I9hVwa6aItbmN66g6xJ0XY5rUE3BbZ2P3svP+uCfPNwyigMbzU3VWKPkhpnYihcvJ3YGdC3ZgTARIPa7hDa8LPTx7Vt96i10
# DATA jAyLc4tF8+9tLqRIQH3ZB4pBO+YRbpiynxM4JGQaQzL1ZBAXJ3EtyxyzMbJoSI4aR4zljH+cIGevfggCfXzBll2GuGKynz8yvfb+
# DATA eFy1X8QQrkYhL81+ihmu4yd5SoLFUyKUJrqrYx0bFtQRaTW3uqTazwlc2NR0FqekMkVQMvtL7K3G6aJq5NLUPUoSGxUU+SXW1KTT
# DATA 7DH6Wr7xVzq6QJVecoD51zBbL+sjTkeB8phNXv/2hY+MPr1BvDTZ7Z0+4HW6nvwOLB1atFI6H/RUxUWmO4441gX1/hijELXKR+NN
# DATA iJXQaicwQnYmzAAxGBJjQaiSqEpzFpaH9gmo2LY0LmWgiW/c9DsKqMCUH4s/HlVDPRgqBDc3HSOWClQ0Tkc6k7d7XZFO2VP9IVF2
# DATA jkwob8elR+XoKU0kychRJ4oliURWmZ5GJiZq7qLNcYKble30AzF2EzNYMHeDuTvR3M2YNsHiDRbvZBP2CVE4vCbqe9Qs7nKSgYdw
# DATA MJHvZPmysRQgQup6guhYnKS694oyBTPTjQibbY57beIM44kRT0N/bY8JIJTpLW0CJ6EJGYFDdx3mdcc0tb4nmerfEk4A57PhAFNH
# DATA c8/OuWKH76CDj2lCGTuguTnsWHxldso0+od4EsL491x26KrKTJwiDUhxGfEcdUQTDhtgbNBI8FWf2m7JkECnMDyK7+gRaoBSn7Ai
# DATA UIk3nG5ifJNhcFp+7q5leDGQU0EhH3SGgKd0UhBULXCpGBHt84QKjZcM/mVytmQYFW+aQLu2aHPJVQIwIbGS7robnT0ZZyUbNG2a
# DATA eyl/Gw+uucRGcriB7JNpeVyzcpRuvLeZfJurNsveMWM/VSYXVXPPgol4C/cfUdHbo0WhY4wctdMaXWom3eTDOFLu0wQzgZYyswxl
# DATA StqgpY1dyFZTa9DgM1mUmZbuYc4gqdcCgGlaLm/KkWJnfgm+xOZzTSI9zSGRMWQImwZFtGOrX5aPhpTTI/zEmK99KvEZ8U+PkSZZ
# DATA SipVQvex03lPKCF0ywrPg2Upl5pmYRUrE3wZ8Z8qN4Rqi3QQW0dxcySL2uYmznT2RhkyhxhiR+l83x1gYJLyjIcg6TXHJkWLT9vO
# DATA QWfCifbc3KYz0L0tTuxzIEO/weZr42DQXZtsuqr/bpcp50CJvpZwlrPPor6VLnsOpOgbvT1ZlSEWSYQgFQppmDUycqrA5DnAom9t
# DATA 6zs5QEpu484ly6z2OYCi1zAA2R7PUart9HWlSuktGrbPmJ38Q1+/eVwc3LU38rE4/0oIDjg2jwCp+e7wtwefR6DSPCLxBoCb78C+
# DATA +TRLxvm9oG7+IFCb5NUHXwklJ8JPHwOP8/nhP5in/CO5OPju+8Nf8w686lP88i1e+FV0+PcJ0o4H0wlonKeALCxgNqddq4wsen6J
# DATA 9FjUMFTlAndl2HpIKPdDY1HhGANtp/focFac8J5lJQpkVCZRMgQ3t6cTcLCR2ZW3BPxNYo0p/f2i6TdeZZwf+kazFg+L0na6sg5L
# DATA X8qZw10oS73h1v7e1s5Z4m4kyBbLni22+LasCIjck1BMXh6wN0fW2JnzbrjIHWxwjSntzHqsGSlilsMyviCwYsdsTcWLz95IXdGZ
# DATA GGrVTxfbVtcSqC2MYlzWwXShgzuDv5ne/iYbH3E/elzYm+kpD8SbMGkfY9K2YJvjzdXPhi/4Yubps5ymZ5qlZ5+kz3+O1ubnMu0m
# DATA 5IvrC+dBqnH5UULyKJ0RG38RBzGIPYHD+xYG49WJrnQxoXGywwlQZlQo6I5IMTKMZRzzGCqbIp5fbcb1KDtewrKSx8/GrTFL/MQc
# DATA 3HTOdTt7u3l7hAvb4+2ODYmULSx6FaPRLqjYHfg1bfpjdrFxtG731PUK/xcdtXv7CVegyYfgdAUTLSjglmYqmaEAqAmAmgCoOXtA
# DATA zdETx0xrjlns14uxv09ifp/W+g4wmgCjCTCaAKMJMJoAowkwmgCjCTCaAKMJMJoAowkwmgCjCTCaAKMJMJoAowkwmgCjCTCaAKMJ
# DATA MJoAowkwmgCjCTCaAKN5cmA05Uqn3D4pjKbYrT5VMBq33XxcEk251AAMpbAl+JkSECiV8mvlailZHK1uo1DN8k+wHYF76z8vlspp
# DATA /gm8d5VGHv9Eain5mPIKGDWV0n8oroDJUoJzo1SPVgDBqTYikFjqgOBUi3hXOSqtlN8vFWtLRVBrVkjMqSwVa7hkCZ9wUQUXFXFD
# DATA 5T+UALpplKIynlBuvF+kF7kSVXBNuZbIF7AqK7VCFhCjCQIRhnSexk6xgnLhi2oF4nlSeW2ttFearby8GvQMarEH88OwayqFasyu
# DATA qawUvAZc0Q/7Oa253erUWt0TsGOkITt2jPQJjx1TKdWb1fKR7JiNbrtbS7BjkJ5Ga8Njx5RrK/IgZcdgkFhpdjx2TLW6Ua6cOzsG
# DATA MS3dI+ExdBp9FF/qKC8ex8XkLuvYE+deCf9t/MQ3t+tiPsSPPBpJ4/NmJNhOY4vzUuFcV8s5+6ewsCJuVUY1/SfxtMhYNA4oI7Oo
# DATA G/0T5Bqt4lSO8UxaRlFV/3GuUc12g8aV788pens85hF1FFgR/5j/WgtTrFeZECfSamaoy2TRJdfYuQUx8UEBahOgNgFqE6A2AWoT
# DATA oDYBahOgNgFqE6A2AWoToDbPGNTGGoRW2mdu4cVps5nAb+yoL6cuzG2LHANzh9bI5MxrVKsv9OzotSomMTg46OfvzF2L1bx4WMWT
# DATA c+mjhI2mC5evSWaNO/kQzg2Hc8PeyZdwejicHj7q9PBErclzOVX8Elsulebih7uTxY9Vf+IM9NKpNcc3I4rhPTnhqH32hFpz8dxy
# DATA dmpznc62UeXe0F0SFIhVHzSO7nOQnbPnjQ24bRe12h5Sew6C2UjR/jlozr3e56HmPR1hR0Ypm/ZyNxaoPgfxubvi+jJ5hAliRnO0
# DATA CcwdS1S/bp+D7txtPUpMHyBMOZNlBxc4l3oV7bmbPGvddAJ07Hk6w9FkgXnJWChsM5yx+pzxwDjp+FiTMaEMEB9utRlxp2ZRYBwC
# DATA 9hIjiCdRH4vCqwQ8JVRTh/VlNFqO1TXbw31b0DGqobn9kNzCnY5IyPMSblTB0NjehtBpr+u6wyJxD9vZvmhUVPtMCiQ08SO2hjFK
# DATA b+/rnTK8AHukybFEIaNWK21QVd7Z2ejNVe1qLCq4xf7APAC9A8nU9rJF3+DQnIinTiZu7WJKmSQZYEvFHvfHMNnnyXcJM8B8IlIA
# DATA mKnTEj+pmep2h8cBzSluXbTqFTrvHC0b/5SfPA7IyWC/x/Z7sNh/cBb7cZGSj1EHSDbz3Ub0dI7kKz2RPzdwFIqeY+ONsbxTIJIX
# DATA LB/0xMtpnAcfMhY5Oms4pC8HdVIypBekYJdNt3msyjUHXfiJcIoRniqlKpJRDVqLJrqRxMaXhnozaQAMobPQxrUIQQ+9PrS/0Tit
# DATA TQSxoO0BRWx2EapEaXfOoVtGcR32F9TM39xQuX0YJgy6ppYStMM7BnMgPBv7dj8Zr9JAk6skMzYVN2kX4RFIHRovWo1ndonJJ+dH
# DATA OhKGsD+ilnpzJBLq2kOsxvMOJayH094vbugo8e5XtQeNYF6OZCt6GecTRnvW/lNxIWH/2FRfZQFp/yJ7ico3GK9pG1DYHsMImrrI
# DATA hqRT8kMXifFGhmCrBVvNnxmCs/XZdbZOZk4+TgnHN2Sz0rZnI8AmR689KCWl9QSO8IDabdp/YufNorgRBDApTjTrOFyObsVigDyF
# DATA oyptDu0jdShOg6anHyg+TfEddHstHCUaD1vOs7IhoWSxZqBqLs6oASk5VsdH3Pl1r48pgSzd0PKE5HAJ30OvT46RaM44ZmmXZp+b
# DATA jVT+Mn4y48myP8ZARPeNlDixIx15jt5t3E84LuHlIJcA6TbPpZno3z/VkADzcu8KN1D6d/10IANm7L7j7jNnzO1tuzXaoz90YKy5
# DATA 9OWwG6RXDR5OvmZTzB5BZslfk6/cEDtNNLKHaqXYKy9rruJy0PnYegt1B9r383FqmOIqnGozep5PhAg7J7xs+Ks73pSgVwIpkJRE
# DATA Brver1vp0oQQ/Cjl6zKQTrGW5a4YbNco4tgbUsiU7T42W2mvLRlNzkWVGF3iysxqkGIa28FpVPHj79GepeFnLThFKfnORDognVRn
# DATA R4SGrJG9F/0NJtxl3786oy81cmFyYmkks+KKxkqYEfDK7W7pRLjHc7qmbdljVU/c+I5ZQ3cm15BtxlpJd3bFB5usIXRjGUjU407s
# DATA C7UywTzqqhu0GWlbN1a/xw50eyC8X3dBVGp1QPVRLjlYu4xgNFbK6evGz8GTXzG3Zq2YW8Bciahsc3vHVsydQVdgrH3MaqKZ+pCL
# DATA PMygm8m1GaCmDwY9roxR9s6tv+i7vqVWoNrBxSLFR2WVyOXhqevDT/iF1Uc89h6zPv5qcn3YUVzr469gsGQGsnELIFlRk+UmoDlJ
# DATA aDqHXawalh5GKdlJ4HlsTBnL0WvoXYg3f8hg2wHiGkXleEdGMYCwVf4ZxsWOssTwU48l6PaLT19RcY6e/Gq6PWs13R5vbKTHs5dE
# DATA xNqMZp3+u4P9eASzYlzL0ds9LHfbcAtpb9qP5ZPtrlBs4ZGpjbIChFDpeKeuCz/ZT/4g9sqsg9hLvWFbIgb6dAChc/S9zrOlitdb
# DATA cGK1l7hRKBLjpj5k1hmJYU9poT1a5m83LZc63uf3eXusYTfa4UkwnkzYBLWQ6R46dT1lM3Si2krafxrG6Nt/7hste+xI24BDq8Gt
# DATA Jr9a3LL1L1DLJlYsLA5by2bj9HyYaE+1xytmoeFETSeBQvuvB384/OTgs8PfkVVGjBn+/hhosj+BYPY5aGbfKa2MsLMvD745/F0W
# DATA jPavglF7BJLZ9wd/BARNH3jw5SKeePAFPgn6DP/3PThr9iU+SQ0XfQtqGv4yHLU/kYrG9+t7vz/48+FvAxXtKYByuzAHCXkdQAnG
# DATA YFcdmZvixUpeXZSVkYRZdWjiWRYAoaF0J4iMDAYAhTNwAN0l3cAQXdGOh3sSM8b7urqF5ZwC9HRMJadRWZ5dQe38gE/zfX0yRFw0
# DATA PS1dIeeHUMNs0QTUIEZ8SYShvDzN4cZ+WDxMv9Lb8/AdZ8dQoyltzm2whQ50BpdiCPi0o2vrzPlpbygGHOeb4EOFoYZ1P+KgOm55
# DATA uWiNrNGAh6FYkDRkmU0OdyamlesbQxr/gCopnXhwEp0v7I52dDsS5xjpWRTCrD0msIMqUrwGJ6u9DFtterucbMSketnjAqxNT34A
# DATA rIX5/4znfwthO8G0/0xs713MlH/mM/5ME/4x5vvzn+61ISaz7mb5J6v7nAe3LZlxmSSlQBx0zOV6Y59PWtQzjMOxvkrTuqdAp9FO
# DATA kxtfbust0nFpA16vTR7349akZBoTdXxswSSv3es6thuyvR8ZksmMzLahMdckrIZHVmBQiF8C/jPOTQZNJm1MuVdyalgigZQ21xtJ
# DATA DBX2LrU1cGsWThY1FVguseVw1VDMSM/aG+MJO83+uMu/h76RYDyv9BOITTPchzZSQLYFZFtAtp0jsm2G2WWmhc4sJvEF2vUnMetP
# DATA a9UHcFsAtwVwWwC3BXBbALcFcFsAtwVwWwC3BXBbALcFcFsAtwVwWwC3BXBbALcFcFsAtwVwWwC3BXBbALcFcFsAtwVwWwC3PTHg
# DATA tmK13CoXTgpuq3Zrne5TBG5L7jkfl94GWxUEtsb7tepSuRY1wEQrl7bxn1IpalRBHMEvoJ6BoFaoLZXK27WVqFqLVuCGqL9fBtMM
# DATA N1fBs3qtWFx5f6mxVK5HpeJSNVWknZVuqb2Rgp6BslYrV/KgZyvZmgPTDdSzrWq99KBcew0fky9wz0pS2ErIQQm7yHXw3Ro7S5V6
# DATA VGmAI7VUrOMDcG61qNbAh5kTVixnUlYtEhJXf3+pjEpdYlnU3sADmNrtMr5I0OIkkjP5sk63XpuAuTMNuNUbygm7D7TRl2L0W7Eu
# DATA IDlRNagle4B7LB5AwybSuwss2khvbjSSzb7blc92/BU5VBF/LTfQbvCMY2LjpBtZbJz2SA8b16k2KtiATWDjcFGlVEtg41IgOcXG
# DATA gZYXY+MqrVq1Wo+xce1Wa6MbY+NW2uWVQufcsXHsf0dj48rWKFCTwN4zgR/HbKb8i1X4F/FPGf/Uqj/xH5Hixb2O0Dbs9zIUmOmN
# DATA bopiBz76KfeXSVXsAqadeeruWWzAmSe7ZBN2xEwyCK/a/XDWrYLlilcWUXmYfExk4ykSBolbLzGq2rr4rJczybQzhVTCP8WqNfnF
# DATA V9RDmFCvlQDZWR82xuVSBj9XmMyXc6W/6JfAFFPkiAyKlRA4coEjFzhygSMXOHKBIxc4coEjFzhygSMXOHKBI/eMceSMxZEcAHBs
# DATA HZqPtPfemdM+h4xf0s9UhJFiEBPznbm72M/omFsivZjd65J8gWbxCoPp5osLl1AarR2cUcVL17xT4tffSh7Dk5uhALq1LCv0eXnO
# DATA 83Dv8wnx8b6cQ+Ox8i2luNywb1Fz8bGVcIg6HKKe5RC1f7QpnKUOZ6mn6CU/3jPWejR40Z71zTlpfdudC9Q2sphUVnOHevXAqhFk
# DATA kbPEtKMfGh1mPcnbEZX9+PDkbnOfi2k9PEmtlb53cnJmDeRXVPV4QxlRbRKo+OqmG9A5EATd41l0j1vQc2ka2TT+NflKDqkoWl76
# DATA tv45+VoMsO3BQAr6Tf3zaVBAjsvimCKI1yaLINpSVRFEGGXD/TZ1iJr9B81RrIDIk5PoXlQQbw3EbTLe3eW5ZwYa8DAaTqKLLOSI
# DATA eA49zC5eMHQ1HIBGr+7x6HBKR0fmQ6iNwucDCIp0lNPrHqbycGESlV77OzvFUNeSjU41bQec+e9Tyd7WDfasttByOyKSyzPoeoS6
# DATA qXLVYubERgStStolimFgRW2Re8chIlamNnoOcjx8zPZBf+mGZZ6cSp06zsBTUDFvz1wxt9HUl+hW2acGuKccKgebIZ0LxVbpPdJt
# DATA bAcRkAwrDuMRO47VDeU5QipWUTEcgUS0DVngnpqGCg5wb0vnt9721mAs0qOn13dNZOXCaunEg9uNWQe3N3qMnKGGx3joKSNjgYI1
# DATA H6MCEbZju063N9yhOCmExkzFQERiZH9V9ZKHyBR0j3W4G3b4UXTDxv0tGFVUN/BlPE5TJYmUX1iNeJPkMavk7uQqcdOt1sldCLBv
# DATA q14KXDRxpeDzHo0T2m8DLeE2lj008tg0HQ1z2DTdwWhWEyZslWZiJYlY7E1FWKD8IWpvp66YZPKf/L5yZ9a+8rauSbFA7e2iCbuK
# DATA Yeum5Yylu4YI0bCWaVyWo1T12B3JfM9lPnm0DMw1yKyRaoYbkfA9EbVm7dJzeuqqSKX42dU6/iHIidjbg3creLdm8W75TSx4t4J3
# DATA a2Yv1kQn2Pl4t0R4ywHwmtHmYKCieNa39cTq107zffFIQ+R7wDJOLaWbMmDExCHb7xLeJrM9I2imPuPvZaFqNkrnWzsLxu1lO6Yu
# DATA SlmL+lR3vxvK4m+c66ck0bVDjtwcxXA+Q76VsGqE6/GDDeTt7Ero9XJxsoNMdpDYygemXnedalnST2YudCmzN2ZcU0VD6KXd074S
# DATA FbHRNNmPha0kcSDgYT0E0CJEspq4PuPLMhaWcxRq0A0ecd3KF6ZGWc9MYv0hCXK4yOZKo6980yX+Srt4T82zXcyHexqQflkfcUoD
# DATA SI0UTkZef/PVLO8O1f2qxFiOAxmV6G3Ra+xbL+2irhjEhhOvSHOz2dOoK4bEK0YKq4flyEHu4nYKbzMrbVEmPw/IIuKV8SOpVzmy
# DATA 1jFfR2tqF3vMW5YFBovYSRByQ1EU1HhojJKOcClL91RhviYVKP1dxNF4k/xaiRSI9zDNsrVvJShFrzKWnRyLhQoBQhsuYGPidsWG
# DATA sXhZFvUP3vCMp5pgegbTcxbTM9iaP1xbc6J1+ASqVcuJDne6IGuGbXtm6Ks0OyVVpJAPO7pNOLJWaHyTyC7J4PvkqVs/+ZKv8m89
# DATA p/PCTzGCpjuWPRbI57ojXA094eedWdQvmtvyKS3CnT6up90UQgs9naOwr9Zvqfnt9K+A0Uif9pMIPlRiRtzcu0s+SF5mEBaPj61Y
# DATA eywFB3+IHTouX6jn7Ayza7Jlp4ujvtsUpD8RG6e7u/u6vahrJ9IId+HIk1D46LZsZ+1ZC8pcY+wztkq6jNUZJwZPeq+ryf1wWGmW
# DATA 1jFTI0g3pusfQGmbLbr3AUPXdRtSm/eFwz0u3HiKMWVoUA8625tjDBc+rOz3h5+AB0YsGQliX8rf3xBdJtiwP5Ioxl8OP8lSyv4P
# DATA 9+PHB1+DLgYU2Z/liz+CVvYNvwKv7AvAyIgi+xU/8wJ53eFv8A9BZJ/hdQSZfYmfHwnK7Gs84Dv+dvhLPOZrwsoANcMzHuGL3/BL
# DATA otECu+ypsA6ZN1l60R8icuW29V4hkbQ5fI+7fM0+juzA7YFV6VDWjrtNXf5wksEKlUelZQ+JehnY65CHiTb5GIf/yUZFj25KNCcW
# DATA ls09haR2GKqPwWwqtUxh0h2dKAO0zLcVvQHjotFlqVo5P3IZDrnKOcyRu/Jl84001Ay9jPOeuxKNTlvi8IzhZbLOh7uQAQjsDhIZ
# DATA ZpMaCGaz1dqZU8zsYAN+L+9rbqtTaQSPUnusYSLbyo6n5IeAnGUUi0TtFaeXl+DWpK0NZ9XgIeNIrlpPr6Az1ArDRvq2ASn0+hyC
# DATA 1Qw0lpH2yW2Hb561aU42cZJd7XHhy6YmPtDLggVwZhaA5ZYdf+J/JhxEFznpn/WcP9OUf8wZ/9wnfG2Picz79LInovucB7cskWNA
# DATA jGSNPlKPlFC4o0E3GbcnxbC3hVRuyr4JO12PcZrOMhLEEQ6HSsb1tRyj9NwAWiepS9xqscgkjdeUGVfbfeTE2UYzYsuk5EyjiFAc
# DATA Y75OJ3wCQdRd9tAaBqiCEVMJtYCOsmnf68MnJ6cj2ia4lNgoRJfyemxDDcn+EgZVb6O3zaKidSegFcxHgpuisaAaCILncmcIDMgJ
# DATA Jyly4VOBYxY4ZoFjdo4csxlnmpmWPDPYxxdn4p/Ewj+lgR9AZgFkFkBmAWQWQGYBZBZAZgFkFkBmAWQWQGYBZBZAZgFkFkBmAWQW
# DATA QGYBZBZAZgFkFkBmAWQWQGYBZBZAZgFkFkBmAWT2xIDMSoAk1UsnBZl1u81u4SkCmSV2nI/LMauhTAqVrVqt8aC8UnmtlkaQlTq1
# DATA VjdbkoUiirKyVW3U5e8yIWPm7woKVv5uNABAqzwoVwo72FJZwn/N30X7dwrqhZJvd0t5UK9SI5OEUhVJKJTeL9bhJy4SwQaEWmGv
# DATA SLdx4yh8WL3arLdy31StZXBoxXqVXLKoXFpaAbqtViEErQicW7FYFvJbZeWI17XKtY18WpkHUVvicqBJgX5t0dFKDsgMaYlBZkiU
# DATA A5kpji3uAZVyt16auXxrOa8qFerxq8rF4jm+qqxENn1VqVY/x1dVS36uGoVzfFVNUHQ2V+UzLsBjQeVkSLNQOR0dPagc6HHlRjsJ
# DATA lUsj5HKhcp1ip96uxlC5arvWaZQdVK5Va3VaHlSujPc2aucOldPowiXdZrDTXFlWEJHdnXK2S0PNP/+eNBTu1Q4G815zMUt/q+TR
# DATA 3+j/rMP/WVP/p3kyAiVnc2vWp7k17fIsfmh6g8Q37239ZDybpmYSzxFxiwmurx9vNDCAtZNOr+PZYZG4a7lVNRkM5xXVFHsuk+bk
# DATA sugcrcPAmAuMucCYC4y5wJgLjLnAmAuMucCYC4y5wJgLjLlnjDHHtgDXNJ7XpBY7GthVh51bfeFDtybZHa1KO9FRSs4v89v7Xs/X
# DATA jr/6guv2ve78j+RW03EXPjRcOqtcRDFUPfMliKNdGarVuLz6kb66Pda951X/Qc8r7o5fxQg84dLplo5/7VJx4fli9VKxyuTYp72g
# DATA D9gYY73ISnUpE7lZUaDtdzo4YQbenb2HkDyVIRg57aVu56EOILt6Kk/FvvCVnGBMZIcFzVOMq9asH/LFWlS6+TQvC7qFZd18mJ9v
# DATA Lj5Y7KESmpeMof1g4fn5HrpG4cVa4UpxYbHAoC/p9dx/Wt1ZfWF+54XVYqVSePGduZtoknLEUp7KAjKGj5QTNluxZt25XCss/KRU
# DATA WcAKrC16VtgYe2euwKvlNnvPzk9wYfaiq3HL0SJnC5gfSapN06HzaFXSN8/cC2rwf/zyX1iwo6v85tJqXmXO936arMQXi9UrBVua
# DATA 8tSrHy0sv4sYAdwr4EJNtPnzUs4rIb3WG20ZUdRi1VYmT8uqw0UBiG/1qTKhOADeL9DD+VSDWbKtYsFvFug80o5csSwgkVelwlET
# DATA S3ZVgftfnGYySs9j54mf8yHnQRhD5tCxVc6w4hb2yZataBudW3fh4fY89PLeBxxnvDTqs+/YZ9qbMOHyWQ7TaA+iBaWIoBQxXSnC
# DATA O6YY9CKCXsSx9SIm6pSei47ErfFe3AEkastqeurM7kQlnkQZo4vQsVdjRWXch2rFpJTr+VWsW2+vd4OX+8IJvRdWrpgNcyNcP0GP
# DATA 3ky4oki/x5PlwkNywt7zZuY9SknfPcYlKf4mVtKvFPKk9Mu+lH69VPC19IvVyVL6nkHD5EvCsTDBqkqaVVJOP3GxV27+IzJq+ZKy
# DATA F8oFa39M1tWvSDor1aOvrMkzaznPzGjv2wOMyLccRHzBGMXKDGLPwaX6iymZmAnFRYPkKVlv1vGRLoREPb0Rz2cyFeoC5AXv61SF
# DATA nM1rb3PelB7vvzX+9nxeqgcf4TGHI6aVyG/qpxjvGdfLRDqCjmQGE/D0IhFu0L+nUjfGWLGWvK+c4TRm2ljQeXZ/YpAXM4jCH4lL
# DATA jAAvmrBoz1ByRvQ0BG4gYg6WQTBJgyYpOuNTwbL8r3xOmBZgYv3AmdDuUIhvy05BPgTsSL7B0y9ukbQwwrokrEuOWJck7M+wNAlL
# DATA k6NXHI9V4o5zPBu4TQQLZztWuXvFLUQUeCCaT66vofaaIxG5ouCUaI45EapFVU6Dv05mKCeEZsUa0ouLFHqBYTY+9lt5tL4BpnzN
# DATA t1V4rqOEWbpK2b+RGTTokVvSCKMLxTN6f8xkbspv4xF08l/vC9MLGdTBYtFAiHR5ZCdaAdLLcDF6zz50d2uwN9jE2RKZqnc7NKSN
# DATA vG9vKNJjmsXktIdzbcwWGBKqrGvmujTcVBHJnuWnuVVzxMOhyUDGse2hwSAzTNAMbOq75+7UQ6LIqQ+3pvw0xUog3sXDi9JDTsKA
# DATA SK3Rtzct9djToFU3NfFp41Fz4JACChEeOYIwVfz3HOi5JYJwBn9hNYljZT1l2Sa190y1bHDIVj6BN2o3tf1OydMaI+z7A5Jb09lS
# DATA MyHJjc2oKrqGDLPwFt375s0sV5htWyT4GmSDFoH8QGAvE8+95JbIttGoWWQj6mtWyLyj93YwHpnyMA+G9z9aezBAvB1rS1TaCFDQ
# DATA IsUENRBi7A6l1nblpJtEp+Qv6SXVP1OaiHGA66LMppkb6gnhari0ZRVGHbqdnUFbOzcrT752dRXZw3OQIqJP3dad1bDWOlyMdscb
# DATA sFC8+0R/TjohlAi59T6UNqyNFXOXwIvllRFJ7Jh0YGnDNz41i3eIBjdwrz1OIl4WSSjTF2Jk6FHbC8Md8rqL+yGVub1veCsmpeLG
# DATA GUlD1XzvJEiFoiyoYwJwakYdEQMkI0FRxcMt9kOtMI7xaUStGqY/PHs60MKCLT2zGnQwnX/QpvNxWWGPWR3aj/mfDgu7y5nAwi7F
# DATA qNL2Pp0W9uSoST8VkqpHESTiuH/L8jpLqFhSIfusmWJpxfFcpJhxv4maNytVotBgBGmLGKlZM9j23aHwPZpB7IWbol2iXDEsVUSf
# DATA WBdNeB9+5zWv9GLLmaMHJbP7tMuVRoZ2E1+rKxPatBqdPqCF16MU2b656PJge1L3VHuZdi6brywtmnkOxqmYELpiHck5oz9OC0xk
# DATA iHeHbNGjjutmquDcdMtVDbOBYb/Dq2DnJrytsLkpWuxroYulLUtILamxiJJbAzezz5ax9X5oVl6MNXvY2TDi1z7V7J+BFfvD0uGv
# DATA wQ4jZexLEMb+KHQx/HX4t4CUPfIJY0CK4Zss4Ozf+DUQZd8JpEwAZ58RQ4Y/H+E5IJMdfBbJNV8I4+wf9LrDTw3I7BFJangBaGiH
# DATA nxqQmaTnEdN0+PdkoAnvDJg1/IDrvwpss6fFltVOzo5nxddly8qRN7kPhDWcqovL4g3yNIwfHg6YRvTyt6iyKAx59R4NHoiXBz6B
# DATA UQ4Jkd1jKsrstXQyAs7Mt2njgeKiaWY5FXN+RDP1qYwyLzffpy/XCAJ39e3OCDNQSydsqaQzRpupe0n1/Ola0Y0/oRYEsNlMlXfm
# DATA XLO1yNM7j1cGrgXIpjGFdMbbQuHY2Oe/eZrCuOdIPdEEqp1z7dZbuF41zRctp8LGuziIidg/DwgvjvDldoZnNmPLnGzjZLvd46Kb
# DATA zZiVwDkL1sBJrQGLNTuZEfBMOLUu0AA4j/l/pun/eLP/BU7+2j4zJeGhzh5LDzoPslkmk0I3Q1GNsski40y3lbGBusGWekVBT4vR
# DATA a3fv3rqzaA6Wmp1hqRmJGYUQ1UB2diQbnKHplIhpSkNTl9bzYMvUzrmz4s1cU4hQ1lQGSxoAzFmvRcxZbAQkAWc4s9ymbyRpFPjG
# DATA wKJ0Uw4WEQ2MfsuYB2IVkEOl5qEipyT9I7wmppuJU2W0P5KjlOaajcA3C3yzwDc7V77ZbHPNTAufYxnIF2vxn8TgPzN7P2DPAvYs
# DATA YM8C9ixgzwL2LGDPAvYsYM8C9ixgzwL2LGDPAvYsYM8C9ixgzwL2LGDPAvYsYM8C9ixgzwL2LGDPAvYsYM8C9uzJwZ6tVFZqtZNi
# DATA zwAh6m48RdizzP7zTOgzKVxTeEIJU9pWpZQ4LFaslZKlXlaWkxZ7I1Fw7Uan2umm8E3lRrWqqK40vqmiReylQ9+t6VD2VZyOcvrQ
# DATA WilORiWNrcvjhdU8XlhxpeEYVAlC2o8r7UaxXs62nAZAZyuNLW1zXvaatY2VVjOXnzYteyUlpZ1T9koezWvm7OGmM8teWRlf55S9
# DATA srn7WNnDTafKXrlUeiI6SbncOL9OUq4VT9FJAJE7dSfxs3fmnSSRvWN3EmbvtJ3Ez96Zd5JE9o7dSZi903aSarHxRHSSarlyfp0E
# DATA qThFJ6nWa6fuJH72zryTJLJ37E7C7J22k/jZO/NOksjesTsJs3eyTuIDWwuNqFKtPqjUtkCafbBUqe0sFVdqUaUG8uwRANXJneAk
# DATA NEyxdB0NU4xmj4ZZ3qiVGtWT0DALnWa36NEwy6BhVhwNc6PVardbHg2zWNWfz5eGaYJ5dXXnOXvMtpvjY8qCHSa671RbkT32nLCJ
# DATA xFO5fs1ekw5VyG6ZNWTLbLnBUBndNEs81WyYT31yTXbPkrfZVWB+sGF8NVaTEHvbSezRHZVdc0/O9nz2ArtTnynz7NWxF3FShKS+
# DATA qKhVpK6AzEO41ZBFfZpml9wuWFlZoQfmePBO8Rjl5ErchhnfczZcaCL3M9A6A60z0DoDrTPQOgOtM9A6A60z0DoDrTPQOgOtM9A6
# DATA z4DWmUVzbvY2DECRu3M0PQ0c0zKo8M3lYqHSgNvnamLNYm6Tw8O8zSIOYZiPd/nNpSLvLFWuGjbmdXOMnfoBCNPFMWb7DkEkIiVo
# DATA V68wvn++JFjEV3svKVLxBs+Z6ynlXezlRRRsjsyL5F6TpEn3r0Wl6k/c22KhHV2XogwedATVOY80PM89/oW8J/ksQ++caRCECYIw
# DATA CUGY7KHjoA4T1GFOrg4zUUn5PFVj7GBNOQjtL6wuUXJgoI1E3ngSMk+OjtlFAA11qhTQh05kosIh3x4BErR3Job5UQLZRjdCLkiw
# DATA 6HEE5aKCvdLhBCfTBN10Tpag+ZvPFsGSXU6KNgvR/M96Lx0FRPQe57Lif+dyUz06L6VjZEOtDY4A9IqqSTD/xtHptfe5xLovvJTO
# DATA VugzptTaQdJPKZRIyZHYbsHQtQutm6O4k+4hMXgy/solvX5UymtTUj0R8ueGALtkkvnQVPJTD/3LI/05C7HjRj+OTGhjyvKQ7tF2
# DATA 8jq0DaRKmzuyBpDtGRGEMWvNFhZVohYtUBPGRmJ5A4A49ijovhhudrynmdLtgg4Lj8yQvg3eh8UVnBEj3mkFfoy/WlceI5HlFiUm
# DATA NKl9NZBFB9NvZxApGuyIWwxD36IR6+m3nf5TLLpkFnNtvaM5NLpIsS0TQ2Z3kC7sfNG3asSHZqAG/tCUYgLzJCwEJiwEgs3/TNj8
# DATA xyWdPClKkX6kxHTkyas9mTFVLVH2oykS1xfVHvStnc5U9snjk5d8utTVjlKXTsV4nAf4JCugedbwkzwd0lwASqLubEiMNuQ8wN8r
# DATA tOetiZB7hah6Tr3iJTWtnaFxTLlvQ/4TXGVPBAcJElGNT+ivS50bc3MWHOadeNlt8Yqv3X3jxmJ07c6dRTMPa3+RacFouRNiqesi
# DATA FVrcpUpo0yqpilIjasHJfvZG8brBgu2kg0O8EdP2FKLiHR0MNOBtOixyzUuEacQ2R2tUAu0beVRJnWQIGWt3SPODjCIVQfsdpM/o
# DATA sS6i9aK5btltNpVnTaqyTkVzJgeQI5JuBWfVmrbJNjBFMbjNAcOO+jMURkqzX7XvxYAe7htJTJPK5eiW5dQw5bI7ZgeyJsJGetvj
# DATA 4TSa5W19DDeuJvEsnyEL3B+vgw0ebPBcG9w0kuCJD574hHU30Xh/cvTbpU1zpo5xzs1IPYXOA6++mt6IgXsDmSST4uPWhZ6mn413
# DATA iRNcjn7OGPF9h2jBFfBWUURmh3OxkzZ2/nYhGou9M7OQe6xboN2TH3EwwRh+d3jMWzo29StGBoCtKw4zFvz0srMS93T03hvyTxXm
# DATA 5qta6qyHvTEcYA5Gx97KveAtndO7pDZPuORtmmzMpWpxi9g0L73Md16279fJKJ0MY6gaA85ZPPKmNuS5NThRWjDQyJhWuhj7B6gz
# DATA wX6iqe215UozR0ClXSbjRSu1Tc4dMcWjLX1u2yRrQjregDL6poKirRnmErMWS+Cnftck+Kabs79Qo4gJHal6vLO8jk7Iz3vDvTEV
# DATA 1UVK3EuDqWAx86S1iqS8jClw87rEvLkriiruAjRyyIRQJX1XJk8U0Pa2beojLz2XTUVdNo1uApd+Ovb7jrXz4rJXk6/Zhse9Z1c5
# DATA MdvHKokbUjuiIMbbbemXas72afkx8JxLK1VX1wpejsS+hAW8PdjfkUfAPifPuklxeE+Gniz6dwcbMnEaiflxX1iI5knTgOD9wUOj
# DATA V25NZ5zPscl/eyhy9mj3kYibqLNb9lus31iczrDG8Zim9TZzlMJgJ9fwB2GkxjYukVCELNrLZWFEUn2fDnZM552+vbZtWI/x3uC0
# DATA zLyhrmiTn6aK59Ov7tz7xrPOhNn9jJirADr9rhnPdMPTG4tEBh8T5SABVYAcxnusYR0x2fa4Z9nu7PAF/grLgBXwFF0PChaevcBf
# DATA mhk7xgefu/1Pts/ezowM8R+Wbf/RR/c/eqc/99xf/ND/h6LvbK9zwOj1x4Sq7u6f+Tu4d1mrVP7C7Bun/guB2mrpLwrx//6iUCzW
# DATA C7W/iAoXUQBj9jm8/i+ezf/95V/+5e2xEiKw59futWWeYaOYG0ks8pJgP+IGEl278TpGDdnmRP8ebLdlCx83LONZz6lUCmzbTTls
# DATA Yz+/C/vQ/j0YPSezFwf97d5GZL6+hY/2kqG7EZvCxj9jv+GRLE4H9vMYpstzz719e+3Wreu3GUA9Nzf3nJyxec4EWHY1rlqcTfNY
# DATA TLY7V7qjuQWJZuTJkDky+C5jVLxMqu9lRNRjBTN39TkNte6OllkOdPPdgcNxnjctRnNYrzfmvAjUOXEKLfHpS3FpIbbX+peWOx/0
# DATA 9uaLC1efS8d9JpMm58jWzU14A0bHh315c/ygToulhYBwk5j8d99ffC6KcExFT5FcKUq4A5SjPnhp3GXsY7FWblQW34OVeQcH6Jrb
# DATA V+buvP7qz16/cWNucbQH5fcr9+bwPaaHucW53d4u/2M+3/9owRSPCUxFSAemHoSAms8jeaD/hWyWa+Dr5CLRGOLVxGkte3+bc8He
# DATA wByrMOVvkyE3vigVtS8v4cEovv5HengIofJ3mt3O67CLNnlIgZcvs7yucSd7gVemvot+iiOOOV+/IKdtcvNgvzFpfUhDZt6kN/1G
# DATA XB+f2ko/KvroOTbi557DEppuynWhGyHcfrSLWXhdK10W/wtXWMUsAtlB51e0AeSPZbEmRlxCzc8t4YwTfkBk+7zeiIxUiyV+xzvh
# DATA 9GM8gYQRzw/n7q0t/afm0t8UllbWly9f+V+W7l+aS76Q/xs2uZT7OTN2ndU/P/d6/wFP+3gjidwztyD3mIl4VXp6IjMLNhN6iTQW
# DATA RHeP9tZ5UhcprUTPRwzoNf+ZngZ5LtA7Ldi6I11ImhTQ3hy2ORpwPFqW6Id58042nXXGV+OgUqJM4d6hD6jFpii3I4gBw4QrTvPt
# DATA AppdVJypdMxS12BMO0OTOvv9qk3nvcJ9/cFeyJhvvUgOJc693ka1zJnbO/0HPYh/7pjYcP86LOewuYFrP/xoQb+53n+gR4L8rKYb
# DATA QXOpixZw/8Na5SNc7FKxYBuNVzTey1PF4/2yYDrPaQqJp6H1gIt85GJdBw04OLxXxa/IVqNcv8ijt5LIOdh5vFsfI18M0198UCik
# DATA vlqdMzEr+l38vvxsvdUfjXc5XWF14SXTZIr/k9Oe68iZjhQSMTiP1+B030I6M/m9df2+123vP487eWr1qJTZAvebD+7zUiZFvozp
# DATA Ebsi5gCq668IvGcl85JlLDYwvMk5P9Y99yFQPHI3a75Urc3Qfa97ycjrwj/m3hIdG9GO4XjBq/EeT9fwP2h8uHG4L8unRV0vt6Q9
# DATA 8iQDK46DssL0YPovm0cyAgtjr6Hl0ZbhmlbofWaT6KrSz+iSsit/+qBFMpTLxREc+Yhc0u7qRr9VJLbfkS/VkWVMl+W7Hdou2LJ9
# DATA WYQFcWRChO16H6zO4cX9JpQZ9ryZnIM3lqpte3FcgKi1dWPFyKjqLlmILkdzfktzt1if+YDDyWC0TELYvH3OIr95c/3t22/evPHX
# DATA cFnLp2u3r6/dtR+u/8dr2AksDIj0cM+U3OHnblueFr8Cw9NDTTy6W6e5k2yN+p2ZKNkPl99Fxc2bJnNJumb8kj0/41LQhqe26lmJ
# DATA y6iw+XuJy/i/uba0Eg6Xehf/WlL3Lv90pb4cl/oqD3vRulzmvyqYkLY6HyxmH720ZJqEPN2OV1d4t/skb3PmtL4cy+yl9nCwu7pG
# DATA iyvvuSO7RQP7dLU/wHseLnHl2yNIZqRPQc0tsebmZERzFbmQ+0CmEk2Ed1qb1z7F9hp+ppliJ3z+zA/GwE4+Fqeg6RmF/2NdQyhX
# DATA 7w7H5uC1/VOtz9VyYVH3TeX7hWRFej3GVKo1ouingsRA4vLZpiv7zNQIOLGHzjZMiiUGVzp9Ynv+KKn2hbHo0+3Ra35ilGmhN/eg
# DATA Prvlp/V+ttby/jdrmRenFro5mZc0sGcv73faHxYXq2oZiA1NuxNn3c0nYydfOUbZeotMTVSmeEUOIH6J+7XLkI/t1PCAZLuCzSZj
# DATA ShUNd7R+MI21OsnqibSYVr27X77+85tv3bhxZM3hTqyS8u6M66tqq+sVCjgsmBUAZ6J504xlUcSR266wl9eGm+LVvyW/mKrTy3iW
# DATA b71pfscaYMkY3ciTjb3wGsake8SEz70Dl9EWMzfKf3jryCQiMWDLuY35eDHD65ZNehYj/SQLDGPNfkAMZ3Rd/kMhVvegH5sZ//LL
# DATA L0Wy7BwJGtQMtb7Dejl6k5M24hp4oC5i9FKfXsoW/K/oQjBqUobIHXHuX+cqbO7mgHHccYtsOR/6hnzf7Q0hJDPHOkJDW1+nObAO
# DATA +w3uhPV11tj6+pwmWqvvCXUlDnmKHftw5+D2m83/Vy5UK7W0/w9ewUrw/13E/378o8vj0fDyRq9/GaZDtLu/tzXol5+DK0+EO5RX
# DATA y80X3RjjHgN3fLldMdjtWOitDeC6bc2oSFZbENEdTvMKcpuiVrGfGNNk/8bODH2D9mOP+mBDzwl4cn+i7iC6j1tj7LK6T7KGcJ9G
# DATA 25O9kCgP55BsDn1/ZNo/ubc1VBie+wL9LeG8lNRDyQWJ10HUZgHfyToQY4zso0S6kB9rsevsGU+kZoZAea/5Yx2tayx/cPRNqshV
# DATA jBjt3FEZdt7tmK1Alo0uQEdSb/a9b+0i7rPd+TmFD+yLs2lxUxSKSWcuBpRBqmk0ij1HOtLmZMReZm4VGR9Wqb1PJ3/PcSMLHrnC
# DATA c97IIpQBonMSUAUPoXmeLjJ2xW1qPAAM+FnVlYy+Y48HY/bsWkoebVe6+hPciOuj/R3Gy8x7dqVkc+7gvxx8Hh18cfDo4M8HXx5+
# DATA fPjbg8/w9+cH30aHf4s/vjr4Jjr8+4PPD3+J776IDj8++PLgW1zy/cE3uJw/fHzw9eEnh/+In+Tub/jxSsR1BC17TYGZHk1y9Nzj
# DATA 8g6N+nn9MDI2oKxn1we+5Sdbp6vWX9Kd5BPpwPTQcm5j/3Nkf0PUNW3O5qjV66l9wpAzzrWrJbtYU58MhF04G4q6k1nw7rzH4WPX
# DATA rXKX42UuTAukfjWRoxz7IbXE5EuwtGSykhXOrfmHXEGuyupx0tKTT2ptoQXMm0Uok9kfzC9os1iYvE5lKeb+3EXA8VbKdOZrGKac
# DATA fkt81YDbCwIis6JVWs++zwfXSIHCwziHFVoyJ27Jv95teyv6RHmaZf3tl/1l/cuv375+7e6bt/86meTMMjuRD/9tyftybXBzr2Di
# DATA c+7N3KOZZc9blgY8kkJZyNTduC99UH40HVz3lo2DyrnF6Z0yimx0QZUnOLznX7wSO8/uJz4t3f+wsFgrfuT9vvDiO8sLl8wX9z8s
# DATA LdbKXAf5r/aGhf928DW6/7+jk/+KA8Sf0OO/xRDwXXTwBxkJDv6MIeF7/Pg9LuRo8GgR3+GbX+K7R9HBl7ziE/z9pXNjy1CojsJt
# DATA yqHM20LAROUiItc5fdjeS5eZV5RmSZfyXZoH35tjxOgIcvoce0y5ugewq8Nx0LuMd83dzy/nQrWQKYb//eBPHPowyj3i4IcBUbOH
# DATA nKJMZMhE/r/kbxwQfyOF8S3LCx8Pvjv4DkPi587XjWWq+IET3tLFuYQ/uxj9dNX4oOXyBX4uHVU/TM2XrJ0v+WK+/zMm89GsyY+H
# DATA eJ0LDj89/BWHdVd5xkfgebDF+6IebEmo79/bE40e+W9mcY586g+mESR2fFwdpnpP4pH3Glfu+4+zpbWvC3jfV5tXlSeuyK+8pb3V
# DATA +kl3yXv/+fL9Swvz6IyX4763vP6/Yjdq4fmFyy/OGWdvxj2uD2QYX5+iTpviTEbpfji3zIX98vLcRxoBHP8kt9wr3bctCaW2cETW
# DATA 0/m9kuja2njk5MdS3HYiuY+d+fCfDr5djEcA29ul5z/CxY/4IFyGkeHgM44BZnzAw21Zf3P4O7Sw79k82XLx+VOvVFXIMK8na16L
# DATA 99mTbb79IuSdvb5pqNML4Yi+IAXyDboWqjySTH1hjB2k+PB3sHL8FBtHlNlooLKhP9rpr3nDnGbreCPdsbq+q9bp2TVZ4airLsAj
# DATA RmK5mp9kPwuXsDNKwzQ1wLvcAMu2jGbJ72X7A5fJf1dXsyN01/5oLh5lJ6V/02wcfpJTa98dfoIykWbMaelP0rZ+p/02f/6S2elq
# DATA 4jc0YxTY51qQfHSmyR7+LtIr+KVrCaa6Jdl5tY1V6vweNDD7yfqdvIGN4eKd5emfMSr4j0yb9JryTziyI2drt15fijvjDA3C5Gh+
# DATA Dg709Vtv3r4LXzjU9/u3r79xc+3ttZ9fX7+1dvP6jXXoea4ajI1Yxw+hFnClTN2H/lyiF87FdyIx63ff/Nn1m7JZIZlQU/z1m3ev
# DATA 3765dmP9r96+u37nOrZw7solZv27LJeuY0NjvkzrPfn8d/p3b7915+76rdtv/se/xkmS/htrt//TS2s3129cf3Xt2l+v33j95s/W
# DATA r99ce+nG9ZdXRWtWNmq0trhyTVtheTUkvnrjQeb6xkjbWgNNJm+6DI1VgU+1arVczVTR73XsjAcbbZqHv9UWhhaMZ/FHvT9ZKfEL
# DATA bOo1IFjcebPkwliE91xjorFYmmINokVxQkSSaSR8jYbzHdL9Ocecbw8/Ncag+eWR9bXkGH4mvd4W33y8Q38laWp8+FF2s9xdPC1E
# DATA QGrj3v2Efc6t7/xtb9nCbjl5umkb2XHy7uGu+yJmJ/dNHPJtWOu62Wyb9/bWdjtwTGCNg0heyG9j5TcX+0JURVJcH3bndsDI4l5L
# DATA DxaIfoWLmbVjKJy8DCBWL4gYKXQHr6ZLjUGv2ZK7qe95g7toziDVB3BGxj1zyRWPSbd419yHH2WvzcxcX8ggi3kJLQdjzufa5P/p
# DATA 4F9kZOVXHGs5FP+Jrgh0BRggfOiSvRruBn+oTkzHUgmaBvnWlN8oWw4mx3c6e9xCH+UUxkjbkmmJpjPZB2bn5UiMxu/ErvmKiaP1
# DATA kJpUvjMZ4n/w2cQB0MxkP0KHh32BCY434XGcrVhgn8dVkl/uJqxjctpmKXkzFXyNtPyjzhsmEZls6QycrgBjittELLDlFDMLtT49
# DATA Xj2q7roLMY5lFvGuUa86j+J8/rhxb+7ltbtrL63duc7ZaO7+wrK919+UmYc+ufjsFqOM9zH1Pre7amrc/pQ70aKu2Ey/kZrj0C2D
# DATA 4edqgNBG45exLa0VCssSQ+cXUSLhsW1l0mH/dMtlt/CQVaQ3QHIsYf3LmJLopvzGxV1JjaR6gXxtHqHf8CBOx+8NtzWcBNchaIQF
# DATA Qu9cKqpB95ziTWm72cydts7kd91E9rzuy7yoQwnWtOzsM1fz3vWz91mEuaqSZ2aDVYp3Yo+ZmCXZPNzuifwPSl/+tFWjB7D4jSTY
# DATA pl5TtqY32YlpIeXGlNvUjflR3su4uUlX3Hy62CSmC8G227rE5vrPpic5aZl9CE23Blx46RNMgH2Ulx18L5mZe/3Wmj6AC9FXoSbf
# DATA 3H791oOa/TKVamTOtWHcbkvMWPfua5ukbMGbFk6pcnOg1zgZCSWAhDKLwzYv37EsCxheAkcbjO755+2DdG+AMV6c0kz/EYexXO6P
# DATA XeZJ4kiY7AyKe3H+ZCWD5MfqGMM64Wtxmn+ZOz3IDzoLXLV21GcyxP5Olnf+CBGpf+Jzz6vmTQiJbm9LJG+SMCVw8hmaCURR/BPt
# DATA 10mzw4TRzZsHbLL8kdYk+8QDbTKxuE4vcMX2OdeC3sS1HB38i868n0nSfyM/fGXy+oWp1a+kJmT9co0rDJevm9fvvv3m7Z+l7KW8
# DATA Ira4joHJr/k8kuDKeXP5AmNn1XBsqQm97s94KcPeGMUjma4yb4ptluyGCU9kLWTuUAN94k0SH3vluUzU0IcfJUZv5xXMMbWzUa1y
# DATA tQ592XHA1P0/R7IO1+Xp524j1w/9TLhs3CpKLKlfypr3y+hn1/969edrN966bv0k+CIVqSMrAce/9hcF6q/kGXrh63JhkBtshCdM
# DATA yUZuyr+TTbY/ibH1vXolPpaFure4Mr5Z9eZw4fXV3AyLEgl1tbnR4S4RNpZcr8QpnVrAqWUq/vzfzLJPvKVatF59ybepDODuX7uF
# DATA t42oR8r8jVN7piLeUH1ualx0InrbLL6Toe3eSpZGLovxCxni/t76iDLjmI7HzNP3mnVk6tOcVW3cbblTto6wWoQN+7lp9zZ5mnHV
# DATA Rggsm0sW4ihbb19YdsLmhhv5+4DsZK2tMbQPeDqeZjSQYBvt5hW7oycsBu/cATYHN+bS/nRN0bKeUZ6X5yXyZX6Hq0X/cns1ehJ1
# DATA nRnBlBpH7prFO+KTs1G9ZtdsW2ElOuTtqt0qPlsGNTMn3A+WOXqXW9a8AR85g+3GO4l3XltDyd1564078ahLL+NuYpd7hhMi6kHT
# DATA Jy/EiZFkzuQAkUYTb5LL7ok09M+0j2qDQkdwk7VuxTK7l/188DSExhAnms/CpTl4tS5pCi9JwH8qlbZOHogawbpWTVzuizqL9LnZ
# DATA Paen446uJgkQt4aUW1/gRLqYgpm0+1EMC+o2kUBo3+qeuFWCekD4q8S+LkTRfKp2Fhi+N3g4eaPEbgOIGc9k51o0E2vODlLfezaM
# DATA TBfGbXz4a84gn2DU+tYbbgXKuColeDlvH0J2gfOaov3BNGt8mxks2MDtPkduXv41nUpjoWkq6eif1gonuVe83EkxioFt82ZHBSN6
# DATA hfk+jhZf1nPYywy7MFHC0FFJfWlDvUfuG2PbJC501oprsuJ20lbrWx2aDkninHWASciH3WTdTjxEgg/o0kr36Lf67/V5Wt/Jvpo7
# DATA 5lKHi0y+f7qabmJe8xJXu62MZA3wK1sDOpennSZSaHam0/6VLceF/OKRnJkz+rxF1oZeViZn/6bInfAnkwAth7lkddv5Yc7C4ZfI
# DATA jhjO93TA7MnoTbUGOU8jD7pnq1cU5uCMWch/pJfdVAtZiNdruXfKVGAdBUzBPf/IiCk2tjPEaeDYpITwmkff19OffKsM+zZcIz48
# DATA Z5Jk8mCSlagJd8+kVjnlXm9IBIRETQKvIGa5M10a9HHcMxSROd2IEyyNLEL0JfcUOqK51+slDwgEvp8YXe0N2o7YOMQVdHug/MC0
# DATA DZHMtpzjlSYA5UG9IdV2Z+tQ/4+ZUM2Q/LcYuf4IoxhL5cO/i0cxdVViMJe1MqwzLEdpmmbGcRkD3QippnNyibWbmAWTWyBmtJeJ
# DATA MnmIzB/SmxvghZKn5hWQudM99zK/eG6mSQIW+WD7gZCCRuvQuEC44YPO+t7APydFQyBxrWypZo9aJUz6JWetTLHnf2sM4jgAUI34
# DATA z7jDKiUrjgzu3sti/OCPnHd01fJIyvszbxvRZtZ2GhmsstPh0QmWqetTPBurdVnjf8zhdHKCk2Z6sqyeMy2g3xlDhYZCEtoSrEcC
# DATA dq3TkqGKEMs/3puhmuBmn0d8laMEpDCcrhFJrlGzu0cdc0QXDyQOGYvFq0asRQ+hq9qKe5HbqckLsInHNztj2vuW95s72/5UGv+g
# DATA 3+uxkKWJ9038HT/fzzbiWFnncuT86umOMLGKc2JPc/2r5m3JfulVRLwM9FqW+BKlho54eiZC0NS+HAVBQlPHtzE+NZLntyVf8XqU
# DATA He7DOaueNHcFjpDYE2L3HN68M23LIZkKiU5Nl6z5eaJl+0gs2i+ld9KqdWHu1ucn1ga7ya9NoMi3dDN85jZ5zAbFZxPGW91p0+X7
# DATA n8Tnpm5LGYs/TzgikpEwcWXl7Ysa0SLb8zLrSGOV5S9RvMlTr5s2cz6XWDmY+S1vCpdE4pyOUbVVXSYjNAQYswS7uuI12l5Yzz9Q
# DATA ESUoijjVJmlOz6Xn1KOCsHMXKTTqxe3wt3Qow99qB8bM2lJP31t7wr7VhFDH/deUqFxkCy/H3MTBMlvm3E+LR06TK31b4iramrQN
# DATA 45cloyJi1QFnj0h8RLk8e2kkpp3JZWFdDd5Yam2iVAriV7so+onDj1pO/No3m2InYcK5lrW0rsxwOtE2Y2duS7yJyFgkzLzJztIj
# DATA AjUmFpmLUrZK1K5vJd+czoS9Ptea8X/MX/baK2Slom/SX9LldZxFcDaTM6x8k3XpUi7eDeEvYW4QHe/OvD2k4R3k3I61BswWknMf
# DATA 27qj65/LIX+36UOZwbrGmIOSAsUUrHvnIykUXjbBJ/UvyPEfZOtDN40e2TDVKGs+fZb1RlkgaLLxus49wyJATn3qLq1tLjzAP3El
# DATA 4PeO+N7cppP8Ob/xxNdISdmunU1yrjPlVpx9bxlsE6yHJe1ZH7mlo0LbKqM93vF9Qn5JytDqJS25GW8vPGronD3FJuaHAodNlBzE
# DATA B73x3k8kwKhNiaGebGB5yTOXp1aI9iFmJ3F6+z1BqVPbEPpcY+OcsdOtDLrJKAE7oPtpVnZPurqT56O0M+p3fuYmn5his0ueXDL/
# DATA iddeP0rYyPm+53e800NeD3ECAGWJv0u+SH3T8futF/zmmy9fX79zd+3udXce5vXrd6THmkFU5IE4w5rExPkSJ/ukwfWI6lFuUxIF
# DATA PBd7iTMjn90OlfaQ2J92e1Tp7UvvnJg5LgPtXYpVJ0+FqatvlL/BaO53C5LUuGHOKrEgU/sxJlVWFMadxvP3QbJFp2793MyvSgn8
# DATA z1Aeqdfr8YrYlbJ/QPx2R1UkjHIwVNIH0B57/Y21V68vQlZfwQiMB3zY8XDR/T3j+0Nn2aUapvdEVboDMnmAI3TvoklwYpeKfCjn
# DATA wocdFC222Xj6vCeqRaR3tc0qVo5ljHfj4+bmMKIOAYupnifhhPeTfdSuz5JX+t7BZGHKSnr2FaCdSOUuVKZJ2aQKkusWM2s2F0ML
# DATA 1eh1FZakX3ndWPPzmrVFLWWe+YfUnWDgvVBOozliBoT2Kpu0dRyYD56Lcl0fKT/4bgVdPcSsCRtB5Y68ohuyFXhDzcMeddqkTh82
# DATA Ib7l/Anc+53sEla3uhw2MdmZdl3G8PhnCcHwHT7f6O6onhR7ZDd5I7HSPsfi8xONjEl5iSROJHaP/+OEmMLUjq8pbKuElZCQy1OK
# DATA wzissGcOwqNfUBbrF+/8TznScH70fCK4RF2LTBeiWnQXm04oWNSykfRJTlGYBQsX3nKCJC9rD/RgsvDeXVWZLyfm3vyezH9elPol
# DATA HEHCkQH5cwEh63rYT++eJdM2/FODkT6W7Yv8rOo2UzZ/tm2txxlNNrdMXjN3mHjD5BSRLZT0fScsnfRjFmbdUNRtHr+kkkG/Oda3
# DATA 0S6RoDXdwDcRMxHGXFi784xowDp+d15EwRJh6cuYkngOCnEH8E1VFu5dqaTMND44UyrsE/rL1Pz9m4mK4DL7kTRhU93mvJHLGf1G
# DATA f1Jvksk4Yz+m7UBeVb89R4p/dyMGmtSvtTMlopD/ZBz7X+qBdPX42pYVa0GPkt3H/8VcjClwPXVDshnm3GMpO+lLzfdr/h2LmTfE
# DATA u0npdupd5MWsCHvAT6EZyRLPNNpE+C0Z2onYh9RbTLDklB4QHwpO7rlTfi+Oh3ChmolkpN4vG38omsRFbuWavjXdcdMlFxfKMTLp
# DATA pzVTFelHpdUxtUK9ypj9XeZeF3bEYrDfuRLwLspmyYtDzrTSvDcdIy4lEd2gZ7X/TnyIH+vZzNT4lNnA+dydJ0yPXMpWYHoF0JHo
# DATA fvzmjppXlCpOdp7Ej7r3bSwxDVqDTaQXOgNNortjT2qvb0sr3Vv839xD8b1L5YRSzpTnf0X5aBG46Ndv5GDhHzInOb6XIekT+Tf2
# DATA IY2Nc9yy3N2VqIp7CjsxsenYWnApl8C9zJ63aRGJk+xsf/rAuPmZz65hey1uYmsz92TK5v9Glv4ghysfYevgH8zgbcvHHmnI9br9
# DATA Wc+14AHGamDo9K+kxX6CJ32eNaO+dmdejMDL6oRTYybEHqcU9cCgJy5rDIVyyfqf9VHidq4UVmq2VFpb2m7kPRpfp/tu74iy2jsS
# DATA tSJyqvezpfLPiRxPaBS53uwvZeaTYET5wsvDJL+9CbGY4px3vu+JiygTHZk4V5cbunE/V5ZAnZHiuS/5I58JSTvCZ/lfvFO6aRPb
# DATA lst3pp39MuPHzAxd1pXpfFuWDGDyrt8nsi8JW8ysjkad6wzyvSVqkgsLbvdf7DOaYgyaXqboEaJsR/P3njfPMa+4798Cz8MeXcGz
# DATA 7S/bWD7f/Z7avXALaT79SibcbObN9RkmjqzrOP+gnUup9Xt/qFsjEoaqu3+MCFNn/pWcWLdM4l2Esh3yiXqXgkjsP8/BO/NgLi4b
# DATA i2rSYzfpRTZbqP61kDe3uFCjZHxt3C/0ar3VqpSqBnWyVG28strpcrk6LadE4GuO47D7mcSfj7PzIxXqxHYn7vGKVktuJU8JgXGJ
# DATA lVryd339AJc4MkYzm6jJ2JvjR2rlt/xk79OXLpxvT4h7AGwoHmqJY8AnlVci4uy8+gXGDxOKSe05bEp1dvmHcVR5kYKxQcWZfW7R
# DATA jvLmtDi9wz9azXw5KRRnQnzApzZI/jvZVuPkLsoUEc9Kocz+yGAcOS4aHxE//MRO7b5GgmcM5gTB5FtttvOv2lK5F3fw+5L3WLQi
# DATA v2uZyzOHYpIHUHxT5Vu3LTFptk+Y25PaSgc0C3EQIvHz1nN41HA1S47cg6flabK/hx++svkRO8/FsE6s/Xht8WhSdkW0mnXrkqcZ
# DATA 1O8T56yzR5D0oswZpMRzmdf5nNP7yQHdXJ5SBEgUp16iqesN4l2bZVMX3NTs/P/svftyY9d5J5q/+RTQxQHQAsBLs1sttCGZ6qYk
# DATA jtXdPCTbl1A0CiRANi2SoAGyL6GRsuXJOFN2JTWp1KmpVGVyUucF2oo7bjuW/ArWK5wnOd91rW9d9gbYaimZTDwTNbH32ut++dZ3
# DATA +f04lLZqJ3ATqQir+WDTToeuKIWb9yWuHaQi+T1HpOBk89FOEqkmITc5UA8DI5yuO92wwvmV9aUC7DcgEEUBFCdvNKLCnqERpTIY
# DATA 36LBAI1Va+TQiuhJc9HhF7U1jR0OUxahIcGvs4MRA4nr3z8SOHRgwsE/YEyRDAAxwUFGeUyOcuCjSk9AIAMwv4+rWevkH/+xcOXi
# DATA Yv8rmP0omP6cYrVgfH7HUaCqoarwCnqOC4WWCAWgYToC0/oJeVD+tb0z/cwMjIzDtnQgRnLRX3GC1ukQYn13z4FwBxpERgRj89l6
# DATA ADpTkX0OyRIFY4xwdejiROQAzsUDX4+ACpBN3Hhiqqxg8hshHyrYwwYKTCw2KOQVOIEaIQTnEQbvQIYnRHzg4scQrhgOxFbaQgvx
# DATA j+28uHIlF/AYS1+egALPUHNdasvlzYESVlG/X339dY1NdlPUnjK5XdeeH07bgZUyZilbxTRjusnv5OosVCCQlmGubD7iZMqfhXGz
# DATA pBjnk8Kow1ks0NrlvpsLA+qNnJxWOg2V152r8OjNbgzFHVUylukZEST+d3ZCuLEr7HNnchzR7qgp1+6Cxf7urdXu1vfXV3FYcTeD
# DATA FUIbGeP0DhlsH7xH+ucAdguIb5HWkP9XA6bCoylTT3ZhloSD/tT9udOpFGXh9qB6QQVMz0N/iG4US4JfZhHyKuSydOLXg8NW+gn1
# DATA CC/x2HVCjo+tfcoGvN8QTt0zEEufS3hw4D1VfvgyrC0tC4CrupnaRlKtaxA8ymYy50z7abEZ1fmvO2tw6KKV7gdtw3xDMmVmd4nm
# DATA 8JE7soNJ7PVnRr7ELwJtGT6YWVU2XfD8PCd4Pstj0pCZ+XcSoz9FuC7Zuqdt/1M2cr6KAdI038WCEku3BuhR953d0IknVl7k1tAr
# DATA BISTF1vK++jT4MaiYIYmiiK1zXvT7j/j2GSAK27qBP+93IrJOPiZSj1o+WNgvkvO+GjWX4Td2K7QfpM7/CdhIEV4OaZbrsUydfFT
# DATA uNF11IEjNe91WBveqFjdaGebLvOs+qvvuJdehdixCQzzVEbuNj7IBG+H6OqJ4dF+uYXJ7kMqkQ0KE67zRs9IJ17fWZBXvOQLvlh3
# DATA 0n107/S1n2p+p6jfG5Om+3t50lx2P67Cixtv9XZ3gif69yL7ybnC8tsMo3qUwnymgRFPK5c7H57R9v+UHSN+jngo6grg8dR/mURI
# DATA bBcMAArCvlk2dOLCeUq0K4sYvePU/+3Yb5RkCfbcFI2TzMGQ6cUFdKITlPsbPmbNGimmvCqLGaLQwautehaN9oUn3CqslqxaTCV/
# DATA NsKzetN7XmWXwkR9saZq8UkTrlC6DhKFfiZBHYWWEAPESxfNnC++ddtk9Mcbky3+4/rkz8RB/yONbaZq4SU3AgB3ZDypPjsTzqph
# DATA WXHAdBz1lQ/2KniK33L8a1K8j2lNYJV9xSNIpPBID8COPscTxekzyBEsZ8gB6OFP4e78Kzoe9PigdSX6V49J3WzaAJ8USqhwhH31
# DATA 0VfGciuNMwrpsOOTAMKxx/l4KDQjOYdBdCT0UxJ/Rd5OBExCEZzu3TiGXJvRE68wUuYP6LyDVrbCIzevxU5NjljJaeFANZOSm7JT
# DATA 9EniKx0aG1yP7CUAlaLEjkoJldmFLzMArLN00OccQENOXSIs/c5qtkvM1tZJffsKV8zvuiAzXPGNlV2X7Epp+KXxW0+ijxz7arEh
# DATA wcdPpBhAuCIkiykBOCE2kPozRJYR9nQQF0kx87PtHztVz+B/Ft6AT/kcLhkA8Rf7FJP7TSIIQiSIehfQDZSbRUtSzB/dEGSofBW/
# DATA 6JKYJdaC8oiiLNTgnAlcSyZQe+a42fzUYUt1Eq2ZBnlwpYylnx54Sz//nH1rmmbe/9TtXgw1Vzg7AlQd75ZOHRU6pE+3oRf6j1sG
# DATA ntR13Kfwkyvaoly0uca88mQL5B8S+2SWWkxvcgvnyNOh6l4htBMkcMBEQpdnzxsnTvtcCLouIpk5/qtu5NY1PCe5z+gxeClkcp01
# DATA 8gsECCRvv4wTmxG0+dFlMMy/xpUrGncFLBOhO7TF+gNKZ2eBrdVsoux6/il52TKGGnsal2yZ5b3Gq8rdTzCD1BnPCCY56T3h4LYu
# DATA d7GbWXQkB862O4Hgq7lcwjsdgZLJwV5wIfASF2vwps+TXCVyNmYetkBHhJ/tfEUGjgxgPuw7tJYmuZ1PHQAUE36A2QP0OIQgdXl7
# DATA 0kCumgS74GZ1qdD7EGmM/wlgxk48fDiW4RaElhfip8hiiKP2WObm2nAAvmTjY0yLIJLSJc9ppkmwmsrL3TsePEll9dmDNpNoOhdC
# DATA R72SidmMAahihCDf9GkoQQZ04KuscBJkOsPWmSASwY0qlEzCfTRpdKa5pctTh9W6Hu8UCVfpRJwtdPT/1LDR4jnDYaOi3O7RfDga
# DATA oKUYgnqRsvGkdzp+MDxLjd8W87n6EFzHjvW48e5UZ09OUcVUBfbPPpnLuNJtyzeIhn4ep3YlbJoIbS8Uus77rf8UJcIX0sVVQk/b
# DATA drj9OAdcSkdzsh1NUauR4z8m4baRDYOProlxkDo3b5aNxq/kutmlHZrol9WUxxXJ4Qryr7o5shSTlH/pMdg9ZxZQDYJSX0rA1RqA
# DATA glI4q9tzUx0vI3DZt8GDPNE0urv1CUzcEdCYqkMorGFw/mUeSZjYrLiXKsRuoOXMM29NfOQa/XTRa1JmvbhWGm/GEWYutkw+DKLL
# DATA Qt0XfvZGpbbQqEO8WW250pSLHzyvJx1NtpSaDa6cGsMZh20mTaiKp0vDN8Y5pqifTOJpNBe6KgXYzme9A0IklTxaIwPu3K5Gwq1i
# DATA KKNHE5NZweftFEhZMkuq6mfD9HGcK0RMrdbI+ix5vQF51SGLZu1h8rj+Dr14p9077l9f/nFvdHx9GR7SOXEQgTL53lHkUQeS7/VF
# DATA DYO1mryMxx/AkwiIuOYzD9lw/XNL/VerHjzYG7UOh55Hap69utyvdK7JsdEVAHXvzenEKVe0byihVHTiCZvzkfCQuDQYrtqpC9tc
# DATA 5DNz4T3OnA8a/dEEneTjJ9HPJl/qR9ZBzbi3pa5u3sONnd4myWz0aGIze9WggwVFo87miJF3wDGe7QGmDOWddd0gw3eI2Frm35G0
# DATA j6FC0FLsJSVRl6veXKeRk6LwFf0bmsVsskwdchVrZGubTRkVhecUSDRBLYO6TeyisVdqbjEydOAffAdlZhfpRFkmQGkNDnrxCTiO
# DATA IQ1YUvKx0/JbjicDdDDu1OoB6XTXwNGmJ22Yr2Xq6Ho+7+LvXPl6VHv0DydxmwoIkogXe00hCcrIZUK5yx3gnRLB1cT1s1fkuppk
# DATA 3tkuzEM2yJEw+ljAMbxf/+Omn6/SSzFjlVminEXiFR6gCuNa5HSpHcrOsNgPMG67ius2L2cAM1enpGNyH7pUVSeY+N0cXExP0B6d
# DATA nVKytftuDTZ2OeBnOLkKGilxXts5/Aat2c4srXVvZouLtWMcx8JDwsJ4ePxMwY7tm0Jo5VpxbK91D9GndT0CpRlwXWHM8CTjoNaH
# DATA 00/0sQ994LbbI36SavGo5HbGYX2mCVNYaj0ziy4/k8qXDNcvjrKacebssy8b79cBY6LRaPbRE/wow4gnrICxq633oOUPOfGHeb9c
# DATA kZasFAFtbbE7Qkv1OOMgDjzvdaTW23rsHprJz6fNhDRVdGZohHg0O/IEZtGQxhPzQmZBO+yVNZ4acJaLhNWWqk9SoXSG+IqZpmuu
# DATA AkHHXmpeRnWh2h/RMrZjMBwdEFGJn18tvoWFoC7lU93lfZi5qOvLeur2Hi+RSy0PDvlseLQyoCVD8xe7yeulHDe/oGNqaTMaiRSS
# DATA ClPVAB2FGXEEBOUZuVQ+BbmPlRChgFhLG9VIJJtUWAvLC70TKGb/d1QiyVJFUa/cQ9G8cJ4G0zQq8m+C06U5xD6v+vxtaUsaJDXq
# DATA HcKI3Odiv8OlEpayuL6GeDLWR1vZ7JG17b+zo3E77+r6lL7jLoAPG+KcRMYlfcszJXI3UAhjawB2XkaxjcUhMLnuanhDTU4lVWqN
# DATA yRlH5l+6aQQHy3/rdMG4qdostYo+JQidDwK868vB+xZiyvc0bDKvNc2iFogHPMMWfAWoBNXIgeNS6AtcuQTLI+tn4fCCjo5qkXtP
# DATA 4uUwFVYf3XOSGFbwIf/Ek8l7jFl+Y1CYvMFHJlsRmkLkWNK+FCapNaUTuctX6adJKIwI08Cg3hopx6R2bC44H8N5tfukApByR4ck
# DATA Y8lePOYzGgCDTXZDQns8hTt870wQHA8h80Owa5z1jlE6BmV8H9iVArzZVgqzEPqNzv9beo3OT/EZdXX+d+kyOsOccw0Qp1E/CJHP
# DATA 6HzOYzSEJbXQJOJCGq6GlgYIh3m1M7C7IbxBzk2rnUA3+GuFXUjikzw8gTvYUczwkJsagbZAPwzr4/MrrhEPf5p/hTdgQvHGgzqC
# DATA VGKnFcN1oHEpblPGeBQJyP0X5ydogqo/D7ja/oafXW5WuPa9MNKLbOgZQ3coMGSIoYzvYgnAgx6IoVNs8hTPkBRJyCa1j31in0Eu
# DATA 168TOEKOdzwEdQMsBhALNQPclNANKYvqxFPnc4OJUwyfUgIEEUYAPgsbEMt+7Sw8RCDeZT0haIcuTRHhiZgLu7/BpUXliN7iwrJp
# DATA ouJqfqUVKaUNbAXnlJOVfV1j4uccRpPzjLpCK08xml6IP6SEOyTyKFcnvpIt7SaBfzFvHJx/v4Gnv9X4uc9ZBouANOmRR8oNSD9i
# DATA j+GT/uBxw0mCAzIN9hxC9VTYnBwbztuVG1eQA4f+U+IY7mGjyOX7OUAmCAfsr7it8CCkryUXHDTeZFBylDujHdayUVE6inYlpcwQ
# DATA hjrsBEx5zBaVheH1hYVJYcMj1A6ok6pECcU76hIL6t2osDdFJ3HAr2f8iLOcGg2lpyqmmrARLzTkTr8BOVmnCZ2m011T9sX1RDKc
# DATA lLlSWEm0q+eSB6Tjc8kwgRJ+Ooi7nYAqY+qepw5cObMGeVEaS0DbbwrGSNHOOfKhvdTFz8lfPBWCaLECb0ovy6+6LRluZyjNA2wi
# DATA 7DUVpPd6ordSRiMHPyxoK3GmMpo7ZWrywt5vVVaJQAyFBfhsTKDv5AkG2OwMaX2KgB1UiEgU5NF91srDrKfy1jTvdrsW8nKoIGi/
# DATA lBtXfNuKZVVF/K8nKVKo/9n9850s9dL8k/Je/ybEWOi/VukfmG0BbXpAfGVXWD7bcN2ZjQCVYnoPB1/iEETIiC0WpoA0GgxjEDaL
# DATA VVrgSkC335rBtje6TbehCKa9Srs4mS2avbMX5M0LJqYrY0MQeXK6CcGp/CM30EtZHtyexIWKckXSJEf836cM4QRxGnmhS6iY9D95
# DATA 5AeQ2lEYFJyKn3hi+yJ5+a+d1oWq2sW1VJMfcgIMRx8zaHWoLJzdfNKSLFDD5xGcshpBSRmoA10FpAbgH1Pgy29Y7yvUcwyr9LyQ
# DATA 5KtQYmo2/TFXgICKD3acmVseiFw6Y7/wYdDlMzOGtmrEBePSqmlnAM6h6cKYaZx230BlyY8NEDUHrtRjRV85WXnQxQTNG4DNPqsY
# DATA FeD0Ls6oUhhXIw/JOxuXs7S3AC5Dl6J7bdFx8zolVQSljbVZI+WEz+tmIp9baGO8dP6E1vMvTOCMEEBE2lDSTQY15hK63179fmYZ
# DATA /L/5gp+xqhm5bblIuEbafALNwAVBBR33BBbAikFm107kQJmZ7J/Me2hbt5UIJiByUxbM28AVoF1xTnf+Mshuyfz3dnUNwA2ijIP7
# DATA dxuWDOexQ1I/qFIMUsD2zqSE/bodnvF4sz9cH4447OYU/vAATOT+vn5vgyCil+B/1dDPlTKQkxCqcDKGdXbsnKXyR6I4sgYuUo0Q
# DATA 3IARRqpV54mYBSix4uaXOj8FlP1Sp6DxNxF0lGJ/kwiJPY2XmgnSsBA8XTajanTpYHHY+TDmoK5y3jByLUbvQ/x5UdubrSfr0zuu
# DATA HW5+9TzIF/ljhH4Yk2JgtlI4tlpuO2V4r2S64eNEXK6VOIDWXxR4K9qLMyCGae1yX5ShGibuSi+KVJnFQfuKcCr/rfx/XxR21DG1
# DATA hAJuyrnN+tjfoYeBMxMCzBRYzJ8qgUuq9gzgnb4C6EDxXaaFHjptFeHv+SvX0HlWFqyvGuU+I16fcQF3ruvNIL1/bL40d1X43u13
# DATA hXUiCMBweyzH+gvTzhVMFRXjGZPPV6X9AotxKqDpJZZ//vBnmO/Sme79Vkpk1UARMRqegSDEfouwyNqaxTb84IBl+INNrkYyowuG
# DATA vJAPJsV5bxthhPZIvIyjsCKfFgss9Zz+JsWzziyWLDjm1MjlbbJ9t0x4TKeKWx86yXRQj+DbVJByJ1ugRWzK5I7qLDcQdFVjG/w+
# DATA regz3mTzld65RAPVfocDpw1itwwZ54b30nD10dNZR1wkIcg4p7gi8618ecm+h6hxeATmiysuh0lKqd4IlmOAoAVf16CuEDuIfv7g
# DATA vXTGIgf+1cX5FoqqYy+lalq0DQ9xZdX0iVo/x+NHTDjO6HvjFmOXAVNm7epSfc6RIpDclcPri76AKb5+b3Pr/Y3Vze76yubmd+9t
# DATA 3CbNPxcURU+YxPc3VzcoiMKclu7l7XfDV3EuEbjgvjln2/Pz+qN9odWYfMvv3v3d9rXlq0vzxbm/t3Hv7lZ39e7t7u17d1bWMHy/
# DATA +uDs7HQMeeNU8yNSXV+5u/qhT+bexFlu3n+3u37/3Q/XbvnEgYQF+IjgNW1H1Y88Lq3tG228ZX3w3bXbULOVdz9chdqtvrdy/0Mc
# DATA GhA/zgdpQ+6sbm2s3fJ93esfH5KTib7AEcuO7NJyPcntu6vvfnDv3rdlQnQ/WF25Tdlm54Vo6mGhYuSiTGYnQodLlCdcKj2DJhXA
# DATA UU4oAO8H2PGg0SZ46gGu/DpFzXVaV16vhgKd8kbK5w2qBVojW3eibVSqh5+c7/r0QuzXbVeSDUYz2z/qHYw7lGUJsS3l/0aHAFYh
# DATA h3S7eoNe2c0BP5HNgBAgcC/gDqaIz92BeubxD70ty6swAJKIkRT+NeZKwt+vAv7rRyeI+/rqpfz9CLDUKTxuonuP0ESJUtSfsMIu
# DATA ZSHZEagd/2Abo4h0gU3ntPcELdrQODRDtPBvtGqNB9eXW7vXl8XKpt2ieFAcaRR4UGdY4SRvOmk/rofwOfJu+2MRGMRDq3cLTN/r
# DATA g2NcOT98dLZ+vgv79rcFqh5qYl7jT3iDv2IkXXaH/Q6OO3vBBkaHmn8Bbr4QK09/JqNiO/bXqPITB0gCL1buxafELMAqQY8s9xSh
# DATA ZBAy9qfkaQwuOaSsZr0tQTg9zxOeyszcf9UJNp0Lnm+Tj058hTrVC0F0hTn9KszhzdUP39vcWl35sPvB1tb6Jn0JQ/rW8vLVOcpq
# DATA 5dYdyG9l6wN4Wp1/2BvNA6nzvLvJzvf2jgfNR4Pd0RBAB+buvr9293vduyvwzQcrm/QNGSRHpFMfk/Gzu3sO136xfkNE8k2Y3bC+
# DATA zHqi6xvaceDu1q+FEa4IooaD2BzswT+jarU6B3Nou9LcrGRqB6iz85Rbawy6hsrOTbQZMvwJPoAdsfP66+AiBL5ZeI+YPxmczZ+f
# DATA HD52i/QVNgEBYvk3xrhBvPr66/Lhq5UfV+BoOq00V38EPUOlbLd28C0AC5uCqPLHoOqdXkHRdc/B/x88HuxV5sWdi8Qy8pEEOu0K
# DATA pa80DxAWFILf4WKxv3+zOgddsWN7EUemS7TitRiIxmnlRrXI+Rl91IIhxR0cbuXw32g64OPRsOohcRAhgxFx5NukWHmeulwnpWr3
# DATA y+8E/aOmLxJWIvMFGU/ye+avyAEEPT6e4j095yON66G5sOh2UIVEk/yPP8bsyYUBnBWuXQPIU6xKSKV+DNEjCH0HLdbv2NVB2wfr
# DATA AQ60UW2Iql/Y7QYMPUw3Y/0Y3SIQtxgMzUO6gGMi7gabxHlOLCwtzdpoUSigde1p1H54MKUH9h5AkTVqvBo5H/XAa5+mAIliNY2C
# DATA BZ9cYNnuLC1IxfA4tDGcAaM2oWuAnHGH8I5YNwbHQr8HODlWKU2ZOBdMPGBFTa0ZsK7aQERHZQyO9tGn+IjSUUG53bCgwFzS0O6J
# DATA qbPAS+kFwFT8Nj1xmD1wah3u4wVkUMJTSIgikHI8j74Eew8gg9YpnG5Ot+9zSVYSVnWh8s0gTeShBI79i1cXF95cmnkpWVel9Bzj
# DATA mbXZ9OhhLs6XWFVQN2Nq431fRIU/6O2LQKjc403837urcPhUbq1ubK29t3YLkHjoaevKO/Qv3BSSd9WGFkmS52YwflhM0uB/SpuT
# DATA NEY0dcZIqGasx6eq/cBzEA6Cljg1jcdHrfXVO11sNiAWwqVhg/6uYSXgYlEHr6XDA/BvqJmOIrEYv4TzHH0aBNynKy/hVCPnAdzk
# DATA TXfWgxxagjpGonLlx5zfd1Y31t77fvd71xbegq0eugwm+a0P4D4UfAm3lMPj82PDQI7fbn24KVFE+OfDxe6SBMj0+jDncBLjZtCC
# DATA U2t4hi6/NTxfZH/g3eUBWpB5g8BtMEn+TZdZGGIlsjZqE/Dj7XaEsnqWc9BBeAyRBLQboX0n6IsEGpNadXHpzdYC/L/FqpPs/XYG
# DATA PVBbQvyOx7UWGAm1Ws24ysgo3huDbPmowM8GK6Hd+mjUO+1yjWrwBdswQH7STaPjLpyYJwhz56Mi5Yc/Y4K5xp/gPng6GIxomgHe
# DATA E/iqdNEoJwK6m2947OjELS4mZAZhYNqfoFNxABGIThkYQvdz5XSyaL8wXZq8XRDnx0+r9cLStAkQMdZHP+X96vurW7AJ4kqcX2wt
# DATA 4oXpA+gm8FTS3prgs1tuaEHzeIR+Vnizgv9D4ku6rtTrZT25BBzhsBkekuKcqwCb8MMaCLFq5KgDygvO0eWFhfLe4sOEwYuCm6G7
# DATA qcqd496mXDjs5WMNfTDj24e/mY3HgTtmeBLRYsApOj4CC2mtteSDiMKEPKDh9mZ55GU0f0IQ/8Dl6MGHP2NOYrzgYIDf1q118otC
# DATA ub31QxBjCSAJNqYGF1mvC+nLH4QQADfZXyrtS7rjolnkX5j1C8UVEnebbAtSSUSvEGiLrHldEFiRBqSdEzerK7i+RAzonu2d0uwn
# DATA fzORN7pHw+EpepJx6CDoe0Cw6aJlCI/fIJ5wml7v7AhIO/t90GaN2ZelijeN9vRbC+yrFbJldVFXOdwbHvlIPNegPGFNqIBwiYP7
# DATA d6axLE3Lt9PEIjdV9ilkFEercpH7ZKJ+24kzjDGAaUzcz0mU+H18un4eWLuCLlWFM9RjgTbthbZegbELYfLtV7fbcCwETwPxMOkH
# DATA vGoEXexCa4NpYxZhWCURFvf9QdIu6Bqqi5snRwT7h9dnWTD7VeYfoscXUsDkJl5J8fCTB+QUayug4aksGVwiZ/cNHz8zFsTKb6cR
# DATA 1PnvKXdauAXALblq0h+c90jZvQ8XWLXHv45v8OjxG3i9cnGhF9flpcWblYlzmoDkuCr5m7+4UvnBha3IBMp7p9Zmp9n6O6/nMkI1
# DATA AkvpvLCpf9wlzS75wG8gnRpeEIF1c2OhhECFblcSD/vcqe8AU/cT+vEruyxwX+Wo2V+KhM3LQs9ZsyR652cQGQyg1Kb/SaR1tQLV
# DATA Dpt99qu+d92iqJobi+uLEY4NzwTovDkzYXSl3ViIZ4xNRcuuIInIN6SYHpMqw6oolpeXb87BAM1NKT1XXJA/9YNvb2HZF35OTijL
# DATA IVt/Kn9R+cH8R61HgJvQJGwo1nzBZQt85oHPZT7E6X5da8oWdNiYL0L9idQgWJ6gUSTd8jyslsMTk+Bw3NvFEAi+uEFNzcszFNzI
# DATA sfH189FhpbO8sMwvZX24BsybeX914UZFrSUXbspMXh8NfgRaftA3jA5pXWDP+7XBkIeRiu8NP1HeqITz5CLdeKhPYa9zR9m4QveE
# DATA 1pL8e1VGBpKMBuSN+wC2W5BdPx64Zk+ZMrCmoylzEVegYE7Eg4+1sFfwzFkNOYe3bl9/82UXzQoFX4OC8SG8Dr+d0j04dktT+wOn
# DATA 3fz5eDQP3TcasEgx/+Ds+Ijfw7gPKZjHfzJAkbJL+Pcwjyrz8J+W+aDfB9MRhJaNKt9r3uKbcxP14M17bA4DCWQMQTKg0z96BFEX
# DATA yVcbiOM4AoXm+hC0809QAQlhZRJg1HwEGtPm3mg4HsuTIBs3j3/wF5X5x9gB6MQ/b9fZHkSNA4YIXMi6u8P+E9ZeLPilcjA63euy
# DATA OoGvcLAOFsbRe7xUlL1H6Zr+gqVTJsBRFUmAyy9HaMVHH7Vq77xithQ6moBU4AmGX97Mr+BoveN/5nnVy4LF9To3x0bPtfXvXO/e
# DATA Xd0Ci++38UxzVewenj683h2gbXVctYlv3bv73tr7aFimsqt9mJ3kdFrdhRgZRuUbnNB2BFkswwsRjM1TZF8nQdpm0R2eEvvVhXX9
# DATA A307usS0OO/WASwVGHHSZWpGEIB7Vp1IVg745yL0p8O0TWkNfLKIH4SMV9ReuQ+o36k17iNlFda/31B/XRt2MYNnqTTFOHpawGV9
# DATA y36RBdCtmijBkWPBYW394fU2k6txmIPakp4zSzJRVwuJi/APOG9rdjyLXEChBplpgg6oUhETM4vKbY6A0Jfb6bc7EWDV8FS9RfV7
# DATA Vr/aGZEhn63lUuPEkynIvE3ygxzRgvR2ejqEIw9qaf9X8u11/y3O5UzSxyhd9o64BeE74n+md7kio/ZNdxe105sbv1jNZSz9nXjY
# DATA Tl1mDV5mnDf+9SVyd10IG/EYxAmMRWbvy3MdOvoz2zMaLUSU2UEvKUeVJACFQRd1CukkZLaq6cmyoQ6yxp4TGQj3eFPWz/Pp11er
# DATA zyqIaH/mQnSLMPty9BiO3rCIHgNXzVfhgzwdyS0oVaYCzazYf5lc0miLLXKa5c63eUS3oegmxP1slEaIZFQQdiJ+8s9IK4WW+C/+
# DATA UgCoCKJqmgstXCV76FEaY/26fb1ewJ6tH2ZdBE2u7A9Jd0jjB6kJgu3RfWUunT4nyGpSXEpVTqQqlzWJQ4ayNY9Oo8ucSGJkTEl0
# DATA fRBf2HXZKTJ+Mt47S4GW5XFyhGRcNzlloZ+mL4CYzClKPSUyV04LSZ240aInSxTQC/PjI9q+P6JAt49aLYjb1fucbL3kJ0U6JTDV
# DATA CIgV7pIL1ZwGOXXNkuqob1a9bHnxCpKREAYk1/rUu5x44mLiYeeLrohAlvEoWUquvioMmGmdupOZ3sQlgOGOyc6dV6wnSzYVQi4m
# DATA BDmk9Rgb2EMadnmTc1w+VJ1KcAjqcxjEhfQrPWaLvj541C3PIF2Tmh7xsM5o2rvMvwlm3JQ5OK6D/zCpHWSQ79lLrPXf+voUxuDp
# DATA cZqTjbh7tn3Hoq8uGtgWGy7nks9sj5ov46amOeiEZEd0N04l09JvpNk+03MhuAToJ/4OkJSfk6kJwkObBXgb6CpiGgpPJnOBU3RG
# DATA qBdHai1nyrGeekm6FYvBBBlhai4zb/OFZWcUS1JI9gzT6ikZAMh6RMpRkKJ+yrYmggwkBBc9yXNbVsp9s+3PaexOrdhc0ZmTG720
# DATA 0Y3oNpjcousmfLX8ouXcl/AICbor/12tQAgRaY82XRP8loqPLfbnDU4L1+qyMZaxDSruK6DzjC/G7YiemyNRIpEpcLhPr+xI7HJ0
# DATA ePDgTK8GDTmuuqje6kgwPDnvwXNy4MPv5rEGGJjBLnIE+KCJB2d74lg3z28FWEm6AisAuh+gja0Bqs85hgzYQPDEj0ACkDgcT360
# DATA QAPkv0aAs1NoJYCXUb5iZURVr/4pLgWL14yrcmwANtlvcfrVx6fIGD5FNvOrCq2yvwwlZl5oeEVy1UWHkxAiT9pEI4V28q+wPCXG
# DATA kTLHZ31oZwsVhafg/OIGiOdAje7Z+z2MkEYpKiFuNVMFtGcuNfwNyWPZN8T8LGljPsKWy6Km+YLg/tkSt/K0jQ6aiL2bwlaKPJk2
# DATA tBqIjyoqCj6Vlot7RBWUiAQ8KcdOPatRykiERP/4l2zD/+Ozm9oylvoC/kx/lX0EOnPWD0mNtXT/Thc8DCgZwI3fuKw3iGc7Jefe
# DATA H9J/SS9BySkW8MHwkW2Oeva5/LbpL+oI/gt3Pn5JNCnn6v3XHzwUJ0vzkLjPIPtzBCIci0Og+xXgSHCmheo523lFk0UawVkZhUBU
# DATA cWNtdEPb4Xfb1IydeBIXs8u22t9qIh/S4jWktHL5vfjF7rcVOps/IQ+N/4qy3Rc/zTZMNQUzTuWiChXM1LQS0O0l1TBj7vwp6rxg
# DATA Rj3ombd4apg5zQo3vqKlbejt4T7dhW+5AUvV4h7dWGkSj+pPvvgrQv39JFZwnAxY20e3xVa6l7jCOkv+Avbrym06zkydZ1u0FfGx
# DATA Byc29uajboBlyMdj1cB74XpsooNYD+XX6sVFa5OsTi1x95tMEA2stnSjgQLqQj0JTYoj5m0hEpqclAdLfnTG+TYqV6/iRdxuYobL
# DATA S+f7Dx6+U/uo/0YdLCvmH8hNdhhpcMovwXkhw03I4EbPWwcwaU5RWkLfLumrolFuEp806w7j4ZVxWkVT3KCydOMN9GVSMKml1tWr
# DATA rcU3vHLeyC65c0m8/4ON1H5ijpaguSL0sEbw9PoZrsAxa7tJS148faX67qNkRd6s3F3Zkjn3zzjPUSVA3lssAcAvFclI6CqZnpnK
# DATA 7oOw8wiOlabyO/EefbIvTciv2+Lm6IcVyS/RNv5GmwAPn4WKkGcOvvxSi04cxLJIUyXKavctnnPusPQLSGRq/PNonFmrd9G+PUEM
# DATA etJqoZvq2IBOiRaaCsjafHJHdbZ0UDygr2iVOR/giLZQDg58JdTsF7CdFBmPxNY8g+HoNhuOppiLVun2hzMitPhMNxa5L2M7U5p0
# DATA rdQgdBkGFvnxAtnoMFE2BXPsf2eDUokkU2gSCEw87K/6jOL0PsWlS8mf44nt4DheAFj5ZiXI3mwMzvagtBcMVI/4hHoBjhnlsIs9
# DATA 92ee1Yy6RAAtMEoIDSlyMQexHLw+sPf4jAXPj2qBoZm2QpT4fk+eInCEnmgvwFcU2ki74c9QDsHwxk8s5vyvycktE6kYwQjlwIUl
# DATA xCVglgZf3XLyLSAyNrE+1GY8HLCB7fTmNZtLgLg2xBjd2WjYjMYi/90L1MN5JWeyUzXBLctykHEZd2oEF7jaqEAULDuRYywB+f4E
# DATA 7o2+E0+quTjZtEh06q4NOMvQAjPgEtNPBMba363/CibZr8jM4HryZqUY6Ty/ohjZ1dFkcp/3xhyn8pXUsWoB7yFCQIpDob2yAuun
# DATA XQ6HxwbmyC75xS/QYZbDeJ6QMgSqmMyivE8Kbyn7sL09qOWARp0p3SGtuRCTqot26VTBA2qBze6Pn3Qc8hLF+LGXO6WOoS4KcNqi
# DATA x+SIDyUsUgm0FmDr7xICgvrbc0Cwe8orgR6S8y0FYFadM3bVvuPswd1Vnx6e7EI4bF9e3OA3V+wnsbe/i2XMu/wf7kdV8dusrZKN
# DATA X8yHZuL8/VRmhoTQ+d03DC2zoZhB+YHzfi1kfWVIHzIPBdV9pTOlcn9H3kQUo87cD8YHmbTuSAsRuSXPeDTEpnxknZje1GAwXmZT
# DATA s/7YX1VTCgGXwjpHsa/OSmCWX2bECquUiVT07Ey/Jvq0Z6xVeSnV9VVzaDXbFIeSI2qSGKh4/WZWbsqKg4xOXARTOl3Nut1LbAqA
# DATA f66srzWC8XmO6BiMavq08r1R74kHbvhMiJwkKIVgGww0afkqzKIrFLDAzRhCI3dSz19grtZuPgYL0w5+xQU9Z+qfLi1w2S+rra8s
# DATA JJylYgUxDzNONJ7whRPPtYypFgziyvQYpq+581uVP/5tTLYU+I5JXAfOVLccW4btKzwrMzTfMSKwcq9Qqci0Bpe+7srtOxAxHeC+
# DATA zLbfef6WjIDvwbETnIcI77oYb7sYOOdoeHDAOokL45uM+gmGUMY7zali317AHeJxE93AMdHVBYJ/wUeUFB5dq4qPNeoFh0p1DnvY
# DATA CD2kQPt/hLdDwJWHOK4+aVe4eKQe5b8SBKZCF2XlVxBEyr6FEp4k2ZwfHQIFIudzMpT6AirxcB9rtriwfOPam9ehQuDZ3/cPJpPJ
# DATA bAjRcL9QZyduukiBHZEFAdKIsecJcdsPKSANwH0czCc7Wf0uhXN2toN4NwksapMkmf/s4fAITIHwoaBvNjkAml3r0Zneg3Iyqj/E
# DATA rcAoz0Mr5uVBQc5AzAGKvXF3eNKxoJH9XfFEB26oM2avUOM4xiocnT14Ai7kFk+SwUCnfzTJVoNfg88BiJYXVTDs4CBuV2/dud3c
# DATA /GD1ww9JCQ7wYpXm/niTojsgugD9/o9QKMeuW5znPIhzg2wC0Cfk675ACj+xINOkHjMUJlgTCeX5OkugAC0AfHmHwz6vhbEFxkz3
# DATA lASVEjGWTjHgj7ELq24DMTYoxCJBCKj81HIAcO3Ft1oo8r/gJGPPjgfHFN/RqUL09fEu56YQf9DHW3+Gzby/dQvH0c8vraGP2jDo
# DATA ryXFzTKApwfdwzEq3Z9Umvcrr79+EeDoTSrNfvDw9ruTZDCvThvLpYVJPYjQGxf0Na8YWTjtt1pLraVm7whITwbfYiCAdm+wsNy7
# DATA trB0dXCjv9ff27/eGwzeXL62vLTXu3pjsDi4BvvJW7u9/o0bNwZv7i7t77711t7S1aXd673rV3eXFtFUNuu6LepYscaY78mmJMYf
# DATA WHb4F//iSFo0rTCEFz+FvfwY7AOjJ81TiijidwNYkmfOiIRBOlwv/B1VTf6hOJ04OawWOjCAiohf4e6Gfy0UNqh4mnho4SaEKVF+
# DATA 4xnqc4qHzZebJQaB3GyBkAq6NNjiaFPUBZLd/OjfQOOeXvMjz137ngW4YgjF4i8pxlaj2OMXifNZ5tOOihToGJW8RkjhG2C2BI3A
# DATA pBDRWWVDe3Fg4zg7v/5OxCeH95a7NtBDJ98xpFsgfz1nWbGaxfsFF0eDcJw46+/k94J0jNLZy1JLB2BR+dttlWNo7hWGDbRzMQOZ
# DATA I7Bkp7ff666PkuE+cwgF73PrLidyJCOM0sdidtnmBYQXO+jLVz/dZgi5rprfPar7AzRivyrHv28P1n1eQ4pEDni13kKEudqo87b6
# DATA SoHFCdSOreHH7yy0wVDe2iObeK0epYBXRftXsMtcm7bLLC5lBIulULCQEwL3HlziyB0VcevqhmM2SL9bO+FuEjmkPWYnXNZHtgvW
# DATA Cr8tWBX8tr3UWlxsvSVHYyJFvA8x2+/efx8bdgzuJIdoV0eYkAWUKmTmVW9gADrWFraPNisV9c/58/5pmViRl4KTNXILq8oMMYS7
# DATA Ry6MVP959wrB+BrSI03s1PY8/tc/E5/Mef7XWiNM4UrkdWEyIsavKJuYBcwFSF5woJZnPalY5jD9E8eaC0TeOP7LODEjTQlDpOgQ
# DATA ZkaddfLbO8YdhOg5zCrOkAYHiWhJznwnsoFJnSqeWi8uw4os3QnkaKeJ8Td7aWOjZHKA8KDTIhuJXG1Ukm/g8joOPhoezI/PT3F0
# DATA CEk/V+V050Z71Dz2g0pfuWrItlfwNRAkDhxFQ+5zHMcw1U5etCFlKI5hbh7tJMquWHtKZwHD9pj39fQWpPN2R8FdkpYRFF/xkECk
# DATA Da7VogPegBkV7Vz0tg1gAIB1tei3rtz8nCsTu3Ngq2UzjTGJ2LPa70MMK0D+av158bujRLQjlW99L9h3l811+hK5ZIaPHj3SDHP4
# DATA CljHnUxMRKxkzQSiZedBZtYVQ7zGMGJuL7U5vujGPXkZLFm+rtN5shKirHRaZjjVUYaMqLTwV5x1TJVFzEcZnizuRJHhBKGzbfeR
# DATA OGNSpriEFocnyzrC1mVhP3n8hPvi8ZO0usy/1a6osaQKqBGDvqkpuVPoYNVnVAaKY4GVmu+PjsYpxVApAP6lroWWNPQiKHmdwo7F
# DATA 5SF8w21PhPuyxRtksIUAKfcRYpfn4Tn82cL/LIOHZBSRlSUz18VXegurZ6SOoL0W4LYTWjLY3KXgtR3WfgcGsTonWWODWJQqMJNN
# DATA MfC0c83FZB9Aqg1JRFMgcIYLz082wJZbYwJTrJrH6oXFh7C8WH7OFpPj6rAkc47Vw9IdIQpPzceJyOekbsFbzBiBOGtMh4hr8b98
# DATA d6sbMF7gj43V22v8F9E8WKIG/Fv5FyDYouLDuC9CMgxId3ttY/XWlv5KyCwaOTYKfOhZceBXQGITcjAp+Akq0frdjBaGnZMu6UlG
# DATA lAU+oaEHTVysnOsNOeJkKgDCDOleUIAW2oYTdFk9AqUuwvH2+nOpmxWbizv+I3Sz6dfKgJFJCtfo495RTEAg1XVFq3EauoQLo73Z
# DATA taYElbOgD8S1D5UCXRA18D7djfiSQhLEsfIdt3P+cmjrzu5NQjeY6ejO1Flg4gGkEiGvXjt14X0R/kTjAH0pDkU19V/CSzb2lXPs
# DATA YRoImwXcyAbD7sEeR9wVBRxqSq0eY3OUkqrNzJ2FiGwY4xdT/TQigp2JW8QBQXsiZVzYPWQyV4wqoHRZ2RD9w2k7LB8MStrletBv
# DATA idouTsmlwri5pMz9EcT0WUdvjcJOd0lPXPZKp1J6UBeKDQnxozns0gpiPTKp65eEKWAtsyMW98EDf8OxCH+QWITfkyvxT7KRzxR8
# DATA SG3Hq0nFBR6qe/ExcTTYGbc7gJGH/ba3f4byJBioh49SJzwFgM5tIRYma3jUx2voo2hacyH1QLlWoxKdR0NZCRbalkd38EhogJPR
# DATA D/Cqc5klLhH/07mOQmcKCu0MXd2uZAq33Ek4yaE/2nMzr5lkiU2Z5LP2WYa5LzcJERrjSBAQXum4Ts6vwS/beUFMLN1gyRmcSZ32
# DATA QDwH0WDQr23Xjnmk0WkZw7nl5+bwfLRnH9weYLAF7efm6cZ3q0ILTpFtwlB7h4qDHZRcxnXi8j16TPO362rEf/gZLL/N5MW+BFsI
# DATA cqBWAUe9L7ouEkmAr0MGWuqzeufuyq37m1vdjXv3aA8nNwani4DaehcZUodw5tikKlkJXdKmvhIvdeNCxfWRg863TLyE+C1hD2g7
# DATA LQSAPlNocvmAs3+tcg9j28DwAP83GuA5oU4tAFkK4Op9UQ1IicfgSbc7QARIQI6orIJp94kjy5QMKSUFyPd2D48IoUTY85gHi9c7
# DATA KbbgzCD7Ie62BO51NpQ97RDDk+aUcZTdg3iMviwnsbLUS77IKePdsLQwWozpfldKVU5xGdB0HAm6tPuuTzcCl9KMpmaAlI4U34Rz
# DATA zz+9umNjmWbfAvjrpR2dP3THgJvF1mqX7yz3NtZWN2fMb0zLVP3AOOvFSDE2GgDrHPhxoZhKyf0KaOk7gDblBaX86j4NSerJhxAt
# DATA OdO3oXAfMNRJrXBs0cdUHxCh5pgO/SUOIQ8Drj/yptImKdxoQTS3e819BKC+uLqE0ddhbgiAIHkFjxdJfMuPwLYO1E46Fukqpl9u
# DATA 3ppZxBt9sg/ktnc0ciN2GoGwk/G7EHoltPDd5eV7R+yfeK9/FyYrjAUZFG/1Tlf6ffnr9mhICADr4NoHCj90k9sJjtBIQvHSHnnd
# DATA p3lFiwn2GXvQqLwN1iziSemd1kFLA3YQmnzYdRjfcfgYcl4BpYCQjvdOqbToCoSME8lG47iS4awJAcpwELA2fOBIvfAff9jQL3PU
# DATA ZIiFtcUqF0lGHZc9sJRdGBvTZPadwBZBXVlcRvPSZUD+3MypfQcz1OzkxQmz/smpfOIzaDtpGQXk/CrzOLgFhoM2GRfwUi82hGrG
# DATA +oXUpMZKlk2Y2rnaePyb3wbRFs5aptmizSVVIZgwHwW1mdkpV+Lh3XvHpIaz2GQT59OCEKoHGTZEjG8J2JAqs7CvQXQUs1WyqzH5
# DATA 1oRhCaLaqF1SEVGfUeeARyGWEAAaCeygXvSpkKntRTyQn8Lsw0iLX5loEPWmTsAon+tD7IHP4f5nt1YnmUbttkKtoOTsHfVYcZDR
# DATA UJClg79U05L91FxVan0vWqcqLuJKtylok0DgGvMQJwsoWA+Y6ZT/sipXk7Q1YhCc6jzb1+Zp3Gbzn+Cq+6xMCVK6ZLjvalEs4Rid
# DATA mKhqIGl8TEomnUrALR7cRRKQIdev/HF9ivZJ5Wo8pwHJgU/yUHx0Ix1GM4pkTeCdNCr0QMBuqGzGT5B6hKB0TnKT8mXmy7UruNPa
# DATA BASiw6gMPK0ENYW+a+dlw5pdW34y6lLldOHqFSxgeRXZOx3JWkj4zp8Ez/QWWUYPXJTfZqYrarm+eCX6kG+y5IfIPWAUFrmpHuRJ
# DATA kB7iBMvXPlXLB2XAvZeDhvMgx4VKpoII1d+K0JfZldxuxqepzKW55Iqjc7RdAJObTFa/TjLTtl6Ml2eUq5nViDOTBWfNaye/xkv7
# DATA DZ09wX3zF4yFRIRU0CscP/YZYbDHHcVHgmz7dKQRuZHI0vB/3H1R1eqexqFTsSZvINLJ3jIwD2vUbAHRt4TawCwiFbI7NshGL39v
# DATA V9f65OlZaqknZlZ+jn/WyeJ/yr6A2+Kh57fWhhPL8xtsqljeGyIbIV3etzPbXMmBh5NJ9+KO3efCwc8ePgWp0fFcT6DAe0hrOWXf
# DATA dtubYM9hZ5iWFhzIFi00OJfV8nzB20q7orom3ZN5XGRHRL9NnkNtabHZ2nEqbOvI7fiMXUY6fj4Pk/UkQG3EvEAohbU9RjRdsN7i
# DATA PNzqjdZO9od4wqFrXEt+G3zFLtmpQXWpDLY1NBiD/hn4POH+a+EWh6Bggm6EihBTrqSA2nU9mYXm0t19ckY9toBDh1m2MEYkhCuX
# DATA h5W3IWhqafnKlSWaF1QMPLpeuaLPc1sAtlF0XFITT/KLtsFBf0zqsXFvf1ChEC7LzcRftAprjvSYWBGPc4hEMMg58riwg6hBaX9q
# DATA wlhgIy8/2Bl8xi5lVOjByTmE8R58NQVr5kWFj0EDMh4Uli1E65SowmwocLqwfRru76Q8Jh2nH67jw4ORymR8jSKvnr0zc5PqSkno
# DATA 0zfoHTfcUsDR6dJwAu6aTpCraNBAOhZ+sQjxbUpw/Oqrr76LHVNh4hvWvYKTJZgcjyjEQm6/lUcA4YtbHjheD2niEGADQkg8xEpD
# DATA NQYtyGwukDbp4mWPWl0ke7RXdioLc45XVNfgEFZ5Df8a7v6wo81jT8HRj6vU0kNYo514ERM0iHRLpL4cKOFq8pr3OKzLG8AdHKKl
# DATA 9pj6mTWClEWL7uCs84qVEJzL27ajcbmmX8MttbcL91jA9uOrarUF8HnIBttL2C/9DLp/Qgv1JF3VBCCKME5YMFejmkU5llocjvmS
# DATA rIKJe8yobRXXYfBIJne9pFZuEp/kNhzMJ62N5M+czYwGbh+9bWYxaGxozhTVwGxzya7mFlKFAmvDagS3Pj1tkWcQ+7N2hZWnuW60
# DATA F7dIe5u9KJVuyYMxqKVwB4Cp1s/exsIuk8HLmppNF5bBo98/cUK8l9ROe08QNC3aiaSWGSgw2wkhwfzCAiKkoIw6FgyUDN38VK0e
# DATA 7xOwJk2jioavxcV9mXrgcfvg/OzwCBkPPu6ej0GPpaMJcE8DnKZ2hr5Rub5cdPwadCpYHftAq4ZcX0iN9zFtsiBmHTPsdbSg7b6f
# DATA vX/qqSzHAa1XrlXaGv5GmAMuMSGV2Ry+PIb178Fw9X+vVVYf7x2djykxElHjAgLd80Ps6Ur/nL1VdO2P2asKJVE9QNgtay5Dbo1V
# DATA bgQjS2dB9fFulTZ3BvRrl07GvQcwAWo0/mZNkLffn1YWhouLi2xKWRheX8gQGbDhjkX7oqnnyb9d6vx62z1CUlxjLQIHMKTidp81
# DATA KtevXbt6vYDLWfYbyqWYorlwJB9BjwHa3AmORr+Ao5p7tIVDM6hRQfl0vluaHTIyFaSV/PZhfjyoZV6PW/vjJyd7NU0HnXgyVNBP
# DATA BxIFJ5hzBDl9kpN6jP5Yp02w98Lf7ElukFvRWuO9xtDtBC+hslDw+kSUr03xOM9ipa/TfMTM0XSOeN8d+3ZtfZWeA/RV/FykH9C+
# DATA I1YEmqR7aFYiePRRbRFDOjX5x4dHRyZ5y4GnOu9Wfk43Q+lkwgODJM5AGPgiJkDwJfJkCGfeCPQkxq1wlf7BpQ+zDKcgYAFGZUiV
# DATA 5GUOiJ6aaqZJBKVOxOfmdf+wdwC0jWeHe2MGJtXEUBQvrsXrV28sAyP8gCjSq+dn+80bGPmEVQGwLyH3rWZLxEziEl3IgaZ71IOw
# DATA RIXAXzL7h+yVGK91a3h+xJLVPlx8WVTGzYJkPNsGr2+M3gQsQ9SNiV8Rym1c5Ixwd2AbO6FLBxw6R09oYZmz56ZzdjBLBDZ1inLv
# DATA K0gd1SW9LbmJjlqnowHsNuv8QFaKej1j2IBppejesNAjO1lpcu+hrs3ODYPuD8YpeJM/2wpmln2VjKH4H5+AffDB0C4K0pJC/c9P
# DATA OiFhAvNpcKJOwR5lgdfOIlVGbJwQD5OViuC36LQ4Bi7ZsRyYCBxDHPAsuoFSpYfRrTQdfnQO4hLktTcA1yp4JPntDR8MSFmobWtV
# DATA NqDvCPTpY0DhY1E5M/JHvSfwX9iGh+dEpcItYcBcUjAjaYTdXD2YrjZUdXc7oKzjOGMWwmbll9DF5SsVYPu6yshm4dB7xa/IqN/W
# DATA +gJHG9esYt2IRVeOXW1NchvnJyckAyXGs390kOYO3fwzVKUWqp8/D+yEgqVk1LFEFyO6158VIRRxI6zneGQUFR2sSUzK0B1nK8Sf
# DATA eG8Rima+8NFDEaO9W9crVpcr2vsXcyLB7CPbt8EU/B1hDCjIVtbKGvXx0zIFf9X3ROZO4G4BxhnNUqYVrdRQzoAuxg+2VRcJs5y6
# DATA nB+GavFQJC/1VvKKX+x8UcgWuNVwfjtZb4LCXv0D8Tv8cobu83qcpBONczh2U1/YZs2mGayzREYLldSYQyFjy2uC5F4d+yvzSf8U
# DATA rul0o8ILxfnh+AHtgxVQq+BuB844PaJsxiCbMDM/nelAY9FqHuFT8DCFP+mWJiLLuFW5O0Be7vEj8uWh3RIu++jiEd+3Sk59Z5en
# DATA hrKkYYxqudeFXqz/kHLWBEb559nBNTadm+wMhYCdn5G9TOBqiXSXIKV/MgXpPq/B01VEyij0pVJ95BWZQ6ODo+FurXoFbBSR0yCo
# DATA 7lDCQh6AIxyzWnKZVVqBYMvCfqvpG+f2ETIQ1Ms6spQvhNC0/1ABGF/0jvhXdIb4NO3X57lFU6JSdFoNbDSMNfN+mxaKCo5vqEUa
# DATA RlLfWlOAUfQWNvifSsx8PCPA0AdowWImzDm+0ByjSUHO0uGGHHUANSi6iyeDpb1QejtHzyLnU5DbY0t2bzLdBts0Gfyn+TOBVYpC
# DATA BbxAMRoogOto4CABhIyrRSdKYB/UqGOUVbLfBGuGZTq8S+HCEfR0E7yGypXD4fkY62Uew06GapUnyYoi0RAlhprP2fok8Pu8jpjf
# DATA zeh6x4m7wmDFv6TK8IgNk6HS7vAAVDVRWgb5yqQu4AlS0eL68oQuFJhl+UKPTkKC09d9j2AxGQCTiXdhe/09e42i5ftXsrE6rNy/
# DATA QfjLZLqjk6DpDAqkpHh7Qsabh3fzjwGslfzo08dNJYqa8J1QR437hxmKaeLugqHmCPEYZ3aNtLV6ZfrUn0eVCHdpYY/+bdQtz7RT
# DATA PmfeERZnnyvT9KdMtGZOKXThIF8C7NBQzvvjU6IgwGx+Ts90GAz+KAJ+UkafolOaJ5MX2oNPQ+KToIL5CaYrVKaS2Ydh1eBfXZ6i
# DATA UToWj0u76h9mopgL+uZ/OLYWaDTRN8AL2X/lMLKT0DGwgWrNhZKdWK5PvFaSPg7kNJJIDpHY1iim0VUZIhke4b1vCBovuHqjaLUH
# DATA cJ1klgA/WpMZXxKM02Vl/XwXwgIekMjz6AFgbbnrppoOwfWlIroXjDpoGY0O53LIkMsG8R1FXyRSoIlrBQuS6r0wkZwrxgXCfiZR
# DATA OqZA4uHriHs1RfW1SbNJf4rvPOoukOZpwCaDdmyBoFAm0nJB95NuEMtr4K973Y3b9+5++H3waqZfKrm7B3fvvXfvww/vfTeckme5
# DATA zdepTX2REXNxrEQxX7JOy37J+g7S+Xbhpg+355ocOoLI305ukl8qPEgM5qdHwyfHHElaFAUdfXPcG31MF//qhmZc+f9+8nckiCix
# DATA vffpx7Wm4hossI9OBFRJYI80JNnf+AztaLHTrKMfDU3KjmDbsptqUewIE46GxoMTYbc/I2NiB3ytzmUkCeGDeNPi2Zr63/E5TJ3L
# DATA seGF6HbjFkQ6ER4QLxC/iIxpmumm/bjNUyLPXFIL3gmIVI7+Ky0196WgJiPhE/lV0eDDzPrj35PrGY42U018wi5oaQgxJv5/YAYg
# DATA bvTP9XZjThf9zpYfs78Rtomwh4kXXRu5F7arFfo62ZBsNRT7ZWcnlyscByE9OZxWn5N/3s9MwGF5YbyNuQ6t7wR0j+65CYOn/nwD
# DATA bSEVG/qF9xmS3Fkd9RmpraTBTbeOgFIzxOengwjHS2+Jug6JFpnIyPDYb4kVxZSOPUAf0goWv0QEuTcnG6CNCykAnZKQ6vfESvkT
# DATA VvgoeuXTtFxEuXwGGzhEeBz1EpAkcXUH5QfMDZASoHD5hNrSqHh/SaI4wcoR0QkGhxLUpYQQfUrTCXvhWUXZ5P74vJUWWOW56PHX
# DATA 3Td4p3oumTIn3VM/o9lfEdeE4gnW07b830Qr8xkBt/8iij8gL1jIMs2QgdTS3LCSz3haxrEMMDnTfEaDA7ju4P0h32herZgF+dru
# DATA 9bOLDh5WWH2sSAWVU4qxIluj7PW4tM5hRJseFCi/8HcysVweibCRge50iI0QYD8eQ9BXv3X2mIAcDXRYQ1G+GgzM1ZBebMhlDv9A
# DATA fK0w7ivc3NjnJ70iutXhYLKCYPhkk6R8TNADC10ib4jRvh6GcOOOrgXz9bVQkRKxMA5QEweqtY6Y0OqBGyptzLFuhamESM8AtwPL
# DATA go4L/L21D8GPFno4EXZ9c83hkrGOkNGdzNRhk9lYK70RHiuuUBwnEAfIu6dGnU7+sh/pRRwUdoPHU86cL37RwF3nLyveJd1tW0S8
# DATA kdvIq9UdS2Aqc5imJyNdKNhqYBGCa0bfu+P6BYfu1D4XpGuKlAkUDYpfmyuMWgv9Czf4keWQihlwHA4pLviT6MpEXYUbelATHkWf
# DATA RSDWFaFewVqHfn5K8MJPA9nNTwoSZgryrYeDXMjjSsepnuWUMwtjAauLL8NAC+l5zgH4O7EcNr12xTJR2qHYHf8rnEV4pM3cEwLi
# DATA GanhDsizO2qc3Q7vFHgd0Q5yMJhW43/i45nm/H/LAE23RZA5GMw0J8rnhUG0jjomKWDWyRFPkKSIzFzhwiKJz690WcFeXEvOzvkE
# DATA 4gWO5pZcamVV17fbV5fCk2XqGk5jsnj8s8tZBphnBGDJC0BCvzotUzMBknZcYrhnme/5YeWZnstzpqXuW124yE0TDbjzPMmuVob7
# DATA A2uw4rPiZ0LU9BPSTlHTKvTRM+UDBA6aRHzSUr6Z5vj2PBu1BNO4eWVexGicpxTgE8qWWQ7CPz5voDbK6e74K7DzsGafb03Pslq5
# DATA tLIoCEl//MsM8ijjccvs10t8meDJZNuE6OG6/SkXgl35K0n5ry4ONeD3ScXcfzIXjmdygwErPBneodI/F2vGb+QKQTcR30tyIVQb
# DATA Poj9qt3Mau9ATFDwgS/+Uu9CYnsntaGTUwwvp8gwulfkpReamF56YVUO4aPJqiWH7RE5ix7Q362V0cE5FrVOb5wmCFZspwsYPHvd
# DATA bt18iVd0cGHhT2rAUDQYaZgRBE2jXqQj+KyI0UiyMCoLh0KGAX5lJ2MkdCaIUJRxmiJu0zf2bwYQhV8USKDk6qBepD/RZaQpAetN
# DATA C03G4OsEbIV/HzD8Om9uVaIZGj9o8lISlvbD/SfmQbBlIUxo8lDIH5LnUnmu2vnpgbL7IiLx4VnTUMMjMRNq1c0jBY9vGgpqNFYZ
# DATA rwkqUFSn0WN1xbI+FiNx5XE5cXdjQU2pgO2sgtdS+fxLbQe/DTrjDBFK3Vh6UBw/7squzCpGdYbIzjKgUJEg1ZtFCTSgsjCBuiCV
# DATA FuPvjHY6R7J4cRkGRrKsFIfvV1zZY8JfLXzPA1/8XiYWs4OV1gXJL8YlOY3EwQmDIMFbr4NK9dK2wUwrqxiHp/rRKExp1nQziNYu
# DATA SO/XjVjLOtUpNaVZCJ81CX8FPuyRVQ1IWHFSd5mJu7RIgqEefvk8EFC2ecyoMn7aFRGv7pgmjiMWxKmlCPOPywBZHooHgb4TLN7k
# DATA U6KdnbFYRct90R7Cw6SpgL8vkAnv2eHkKGx13FDieyvfnjKHxozTMPiU1/1stQxl66TKiwtTNyE6Xv18U0rkKimFhK7J5chvp4/U
# DATA pXoaKbWK36JpzV88xWdf0tI/mHrs0V7wV8tJJB4wlI+aAvcL+siAx/qoZoc3EvHYm880SFnsY/QQsQ4xao/o6euRcsp85sxpMXo5
# DATA FbWGVUbM6PWVu6sfdtfWv3O9C8BE37238W2FbIoDr3Nk84KMIpujx47JVst4ltQjDnAiDK8MkF5uHIjSfIsCxd6nqu8mfzCD4Wqb
# DATA w/DwZLJX7fgz9B5TpPH8IBpx0g8iuml3HRj4uBYPZnmWInS0w35Qc2ecV6OSjPkMNTZCTzudWkmOMRdIHu4mrlo83sao1ts9ImUd
# DATA IkvMhglGyGMe/gq2ghUgBAywwgKDpvIo0tWYkUDs61MPfUbu+DH8ulsu2GVcX88MLfXPMiIF6AJBJRyuvW9Flp6EOSD7CAZGJJDY
# DATA urJW9hnNTRAaZutNdLXIcUvOuBuEgxj0nazJJzAjKAZEUvHqOhlWyyenvQH57uUHXXw54MiMlsfMKM0vvqZcarILnEcREJjIiYAU
# DATA I70lD+qy2UZVnLFrTRL1Q8UKlDczd/UyZ0omPOSSm0bpJc4oAiSZjSnRZGGzLzOI4a3V0OuOobCzrrzoypE8zh2C6a5JP+QTfzpO
# DATA JxHzOelwu+1CHvBcr9VnaVROS2DmaCGefWkT/Ty83METKQPsWsEXXXkRnMglg1rUx+WViPUP1rrEEnVQjcvsAxlFQbzHqA9K0QK2
# DATA WwKLXYQrItnNNvPoiRTnfGsFp5H1543IbuX3Gf+Zj/4JP5WpmBJQ+orQvbqe2cDkBtzNTSCLpR1sGYn7fFnTGpVpLYgcgtkpGpAN
# DATA zs8CHB3yQGp74yteQ9kZtx34PdLLvEzJEXJ+cy3ZfSkmxPD5FU2zMoVVwK9BqWaaQTMt2dLiZPXONl3jK8e0ZVqoXkvXLVcggFGn
# DATA pKYaNBgNswSlXlPs+4hlOKWjQl2qGQt63uXnl9pSnOq4XTZ7NFVtmrRgqLyy26iSYuDkntLWRF9bXkNJ3ZXUZTVN9xD6IV9OqZbX
# DATA r8dSWAOZQgiXSZPkpuZle1AIJeM6u+OafuphrTM/odQq3Ruyt+TM7f1mnukKL0DQ8Jt5RzyU/Z010RRrsbV3ZrssFx6LzspROkV4
# DATA 5UKyWtnKdHIvk7XxD4aZT/sWFVFT5kuquGrHtwxnW0oJ1PJFBlWsX6YCalmZsQ7Kwv2yqzF1rIKypg6Z2zxn0BlMLZqEfiyy2OWa
# DATA 40EduY6TVwyXWmkdhLnPj8E0gU34r8ZPPDIB/N1ib7ITvD/UFgyXRJf2VzArGph7DhuoJ3k6vrUQnXSeiTBLXB1MeM8sIM0Ylv07
# DATA cukkIvM0as9VpCWOEPSjBrzzwj8VTDb3ma8qB8mGGEM3zXsXDHftWkYRqdym+LOW7gAhs57bfXN0dt6O4DkDpt3I/EeO9q4TFaDP
# DATA gUbRcvOZZMHzeqIHmsbrB9de4vyhdI8Gu2gHr53GJwd0Z+CgaQ+PoknP9uX0vNSDht7XZhIgHOOoPRxLN2ymxzRdECQs2tTSIzT3
# DATA whZDp4sjG2gw5Kwr9GRo32XmTnae2YeWsLGRoUksni/pwE+fNC/hLA+zWEVwvHUMG2eu0CnZzCCv3HwxaUF9HEx0RBk5Uifk/NA8
# DATA BekJAczz98oMaWWZQYQSIfXerBR8FteAvitlcWK+8tJ78HRLRw7yLsdyB4XlCO2Kebg60uY8xtaU4aEv7TUxIS5LRO6ZhXFVnTv7
# DATA c5P4iaZwQJdVODH7gF+Ui3YgF+c/UKzsJ+jS/LycQSWhA3Dn6bSbfbWdTGihPMsdtvmTJPdBlg5dv8KNq02MTTUvLaWpeIN3FM9d
# DATA 9Luv2Vf1nIWjXTk8hbFB61nr8NTdAp1GFDcciOmymCNFnUQ4xgmNaGIW0qx3CmDKhagUCZtSlqaiALJYGIdd8iFbhx6iVoqDysow
# DATA 6DkHE3xWrPogf61L2GwjIma1HbcjBWmVTextc0JP0iETr5fiXUt2IEm3ktw4TSbTb49zc1Bul6ZSt0vN73Zxkna70gFB1Cd781kO
# DATA 1xTOC1HXCI2rXSak6xr/X4Dr8BzEZIqcKnANnRpHRMXBzoSyfQfFf4YqMWBpBD22+QTcVY5XHwPG1mLQiJrnn21Uvj14In8hyYD8
# DATA 6ZhqCefpv2zeu3ubgNxiztrXKmukyiTStsMTAKPsK44mMbGNgXWccFuo/aA6+yHDVnEkJwV1A55ABQtofcXdB26k/+jjvb/4JYM+
# DATA CQiPCztrhDhQv+B4ebMvcwRaSFf4xS8Qr/BSo/En/6H+B4sLrKJdgj1unT75SspApJXry8v0L/wv/nfh+tWr7m96vri4sLj8J5WF
# DATA r6MDzjEoC4r/k/8z/wdg47h+YFNkJwwNF6fwbGV7ZN30IQLRAlDzAFS0fUUlWGwttd5aas3NbT3AuA+bkAh/AdAAjgeCKJWgQgKW
# DATA PjxAkpsHg6NTil18QMzgAH4Lb4fnBw/mKJG7T1e2bq03GZl7H7ByzwVIBnEVfB3RuIBPH4AsCbUbYDQS+hsA8N4WIvjhMdWHk3QX
# DATA T1BEbzwZOieSPXs2EAz448HeOaPJIBojiqCMjDuH6OzTTqJk26huTWsPeBQEla5+TRtNENO598Pxv8H6f/P6tcV4/S8tXP3P9f91
# DATA /K96Ph6IXF29CcweIJudVS4qwMc4Pu7dOjokLQ7/qkwoCI6Wda36rVN6OL9HacA/Ub794aMzmwylENBDsSWu7krYvHVvnej27hG1
# DATA K6GD//mgts1UeWNaOW3lmIhjCMZtBBIFmVQCeZRhL4mjkvfjtsQ3FCdACR+y2cEa7gPaMy390QAgzOF0hGiSR3UhBhS8VnhS+dM/
# DATA xX9awpsY4GvYgihSqgqpvboTP4MLJnTQyhl9eoKi1I9/XAlevE3U2rdRUge3sfh7MOadQtwz7KsHCFgBmXCf6pMf/zgQxWf65o3K
# DATA orZKkopgOA6jHdvMyhRUSnJCkREc6fDrSuftbFb0uw49DfyGPURkqbgeh9vhw0O8gtR4djWI3kjJgXUMULn9yvwPtgHACmCsdi5u
# DATA TJru7+VJc9n9uAovbrzV290Jnujfi0uT1+dbQMNyVsNSsP+RA8h0HHLvDPeVmvgV1gwjGVAVE/Nj7btvVq4u1RGTGmYGjpsABq+d
# DATA 0H1dzyk+YOC7Piyawx7yFN5UhFaYNzyXymeSTa8+yHiZQlfPCncbOCccbuGKA8gbiHW6f3L4o3O47gGwEJyDwH1KvQrLeSKFz89X
# DATA NgBeGMom6k1AMsIDu0lXMcVxbKhLFRZHc/SJcv8hmwk2Z4j4t4D1M9yTcxRitQ4PHgAtrRs2V2GYZq+49aVP6zrC1PlxV4oSq0J7
# DATA CXgk9U7AZ/KmGvVJGnAsYgFIB8d3cFOZtgrwlWkJd3wPwoAWdCHh82P34V7UNjXkuYlj1qjoqm37RYv/AW3KoxpGmi0uALzg1evX
# DATA 4L83ri/TOYce0bQ0gE6r1WrxApIgz2BstlCEAvLVCniXQXP4WgY3f2g56NlBl4XM2IjceQ5iE4wDYdU7hE+AKyaRQnMbMqV3D2cP
# DATA BAgo0CehmQeDjDLYIc3TsydKQH84EjEoN6D690ybh+lHHomC3lddBc/dC+zzSYNG4kJ6z3TeZBIMs2zWcCS1UOKsXciQwZk3wmFr
# DATA 08aLOFlHGOi6sr5mtIKHPRjMO2id2wc1/Ig2UJ4K/RUiEEPUeaJtX6TBdB9CdQp2+HcqF4iS2kPbSBtpBQaTCkwoSJiUpB+nBU3q
# DATA lUnDuEHjJgQgS8CUfACQXGcPjqElH2yi/xHNoZJN9r0hUP7QtpTdbhFmGmibsfvtzps81AUFrGCHx+ObFjAfqsVPEXcaRoF9XHwW
# DATA vqgLV31cDtKAHWgALIU9BC2ErOavAApb/3B/n/G4yVpDuMuw5XwMM95vq0gfBmC2tBZ1CrcqEO87CSykUjeYuvwXOWLwWY5zAV/I
# DATA ESDvad/s2HPAnIC0vl7mqWQKDdaL3/9LV47d+nXnx7zatjVuxdh+CQSfuiN/Sw5nk487o31uk3QlTjnfabZyBUh8bLF5gDj++ucw
# DATA NLBJK4A8aAgfMmN6B/kmtH+4Xzh3BO+EdQNiyEU4KTM9OWTJEk1F50hYUmOZ950WZ/Ud1oy+02Jx953WGHSZcK9rVREzvfLOO0hB
# DATA 93an8iau8dRy0we8dmQdx/lYc7Ixob2BoWWeVO7cxPG8CtbyUfMUcNNbXJv1g3rtImu2gEacMNzlJk3MtusnOAhbt1e2Vt5d2Vzt
# DATA 3t/4EFjAeo/blaXGlHy2GEL+DlAAHMKSXFzoLiDw9yFAZ0avrvKrJL8J7kpj8Bw+7nHLofRaUbXA/2OA2NQQX92DKcUAG/QtDC10
# DATA b5Uiu/dwTwtLwh0UKelgtoM0kAG+oaLtfaYmY22nqu4xIYxgLIHcFgc1EHgOcZs5/HMWdFBEQlGEt7eKbVc1XRD1mjwr24htP3mn
# DATA FTC8bd7aWFvfWrt3t7t179urd7v376/dDpOvrK+LY0sjoegoyW5j9T5UmTL1CtAWShQ1lrhgHUXcIqyr57cSTG8+pS7VBUjLDHbX
# DATA 1oC7sgiEG3xQfo1OJwjyCT4nDhXl5wYHiQxqvyNucY8zkmCm5LXG/+OPf0c2uTxaaIxw1aK4O+070OTcIg+RyiIcS6alghwpbZWN
# DATA +HVyuKTlVOPbDq9wPNqHTIp34adAIzcbGnpPntyc+xr0P12/+l+qKrhc/7N47fpyrP+9uvTmf+p/vi797zrJUX7s1SuceIlQzQrr
# DATA lm4UifokuGWB+wnc9FA9KlYg3CmvL+svVATp38PxHDEHoO8bKGTVbIS+JJoEuI7UmASaV/e3I5DRJ6AnOsX7HWcIzj+QH4e9aq7o
# DATA EISH9ZzLmqNYBPaDXRDJ+5s89FmDu9+fBY5W0Wf977vvfnjv1rfrno8TUWf7TMbZRywIIWFjRk5jd2T8fsKoRfR+fh9RexmMSkzU
# DATA 2uyubW6svl+zCPABJLzy3iKhU47hyBsTQVFx9zsrH67dllMFcVNCTLQIGpmh8LQgFIuFguFigboKDvABPK3VJ1mM+oU336xPq5Gv
# DATA SfcOnlbvrnbXN9a+AwweAZECHU3SoZ7A6lpMYOUcTOeCwAceefpvwJ9GT2SKZBMHxETGZYDekqsCDcWR+yAdiCmDoAwsPF1biTut
# DATA VFqnMXtdMeSz3v2dd0xhdX1KrTGHlQo7iLRAf2MjlhaWb1Do9kcfERmXTYtBtOCRUNuroz7sKj6SnyClLy69ydGj9qv6LN3B0d0k
# DATA TVFq8Qyxfl0U4CkVwRsBxZWnjhHamYzlFQOK0Y0yxgO03EnSm7WLK1fEOUEdrigCKPW3miQr12cnff0C5En53oKdZ+VD7au7K99Z
# DATA Wftw5d1gGWuAOwdN21Lv8pvNwRkqcMa2/LtRVHycm6OVoO3Bwoe64rDp+Ey2iFoVbIWkkN8dHfYJygF8qsHXth5wRlAZrBCNawtP
# DATA 2WkbyU5wVSNte9zTWr8c51J1e6X5Z73mnyMHgv+z22ruwP4FE3VSZcXepTpdkAcKOt9PTwguBofN9jzxBDjEUgcRK1OUnKz0h3WF
# DATA c50hA4Ty/vq9DXJjZxAO579uPYtM+e5P5Nyheth1zAHShBcgddRXlBecp5CFnqp+a9BlCG9adHOz4w2ZEawUwRO4bQaT4lSgPoBn
# DATA +Ft1c/pbkWX1N6gzmEcLf+yPegckfLjEcOS6UglRnUujl3j4w96w8CJbTtiwVzraFheJL7OtLO8PtrbWNyXnjdX/6z6A2d+uBqeO
# DATA 09mO/LRuaNaw069v3Ht3FbcxELNYb6GE43CZWAH1L6jQ+E4KSsB34UIN2wxBCcbXv++ufGe1CzouPmngekEBA9lUricEvva7CF/r
# DATA ZjArpqQW29XvNeH28ghIDwZ9/IvcvKqwnloL8P8WqzfzKYHpEHbrnYrrVbwtRVpLnOokoGF53PbeLo0o3dBX8O9bDHV3hGgDDccT
# DATA OmYNKkJW8AWNvmvRfzHdDdSqwo1cVUOiWiPl+njg9Gv7A9w4pvSRwI3D9ikNRfIDcdSv0tUXJiXqooGLm6vBP1gLR4YtLbg1/Fjt
# DATA STJ/OEaqt4cVYL0Cql1RyOssIETN+cnHgFCzgy9wG+Zq17g59JYsMpr97rD/BDoTP3+jQ6/FlHXzcL+GT99evkJ8SPif+kXQaTcz
# DATA 9dKMoWYTrkvrFAls3z1HhW0L5fMaPYfL8MR1M7mTdciLjFnSJTm8Bf0BfzCut86GrNciaQ6EOd9d7NsJikHR1NJvMNVVh2RZJksd
# DATA J2q5IY1Suxfms2zXmybOuTUbZgEvJsokUbnYA2eZkU4+mo/Y9slcjSZ3rd55201mNXZ3eNhoZwfl4OE8G8PnnTEcNBIwQFJ/faqu
# DATA m9gCUU3XMw1wWEE3tVgxgKelFpnKzbeQ/bizMgLuHQgxon8FkWJcf0cN6/JvS/6Fb6Hyr4QfYT71XHVtkfAZpgNt6zusEZ+5xvPV
# DATA NyhUd3B/Y+2WhqZoZqJdhw0H1HJOZQXjEuurjC6JfRgNvI/Dtn+KUJZOO4WpPmNXRSYr+DU/zWqm6HAAH8ZfMzwm8vMwKxjrwnwB
# DATA hOJv8YKJfCzSfUGXxWqrzuJN3GXIf4muDJBgF7gyOC7G3wPkAiOHDuwrHIrfUAcrEYmKb1DpJUPKsDcMelR2WK6vvL/aXbuD/03l
# DATA Kbpa69W/tTXAiz0wNN3WQKMag8wgWbHyatKMoCY3+Qq+DxbVwSjg19AQPn5VF2gAVYlh1KGvsAhmrAIl+oNq5jzoWPGJdaSZ85dS
# DATA BWrUnMhek5EIaMheRHBP6HHIFpbJvPguwtf/WMqWP43ozwklb88km6Peosnl+XB3CGJtsEd04hjx2RQaAnKjPnlYdzNzG7PcUeBJ
# DATA TI7/JVEpwglKPO0Z2gQcF09IjDAtgQsNDOyo5hribyv12SovXAcADnnM/57C7YOuOgOBebVwjFyL4piUoj6g5zCgNMGqvhNkyWX7
# DATA Qn3Jnau4dSo3HM2b7s/YebxoyeKsX7l1a3Vzs/serFgUb5kjlO7pvO2gntAjFxFTT9HmIyXClrXBZy18D/sxqCIRNAtv9NonrH2E
# DATA 8PUHvRF7f1SYrgh2oCeGgxl3P+OozoRteIOY80yteUgxYUAMA6nEGR6E79ziB52Ab1k1s+4hATV4MqfMQ5iXrxRuOcQ6N65p3BxX
# DATA w2J507fSboYxU/yTbEZDsOiMCvMJ+dfkLg8KPfzIUzzZjmlhTsiNoZf8Vxypr/ZVAMpCtRCARIawuajSUEFnXEwmeoJwg9oRie52
# DATA EI6GFwbQxOhWnAtjE97UTCQbEARd4eGbZC7Lpus8uqHNmCFbLqrkMAVV1wldxbbDb/wHDKDJtGnInPFHZXxvhGe21vK+ywSG05cg
# DATA nJeqh7iDIe73727eX0f1gLtrppogZO2yYHEOCLERoCBSJF1O2dPwsPD6qZ0WaUAVU3Ph0cDSM7cUtTqkKdTlT+DJ/gBHfOFAy4MV
# DATA snomdyiZEvXlNoZ5acn+sOLnQQVe6UT7z4zdfeve3fcgJHIr0822dymS7QLOtjNUdBzBXGHOdi6+rd+Yfgey5B7uXghLks4Mwtyv
# DATA KvllyJZt+kEzkS4IW6Yv03pOygLVTMXQgbaGOdNFD74d17av+DKxk+v1ZDW7JlA4mKQOHEYI8oj3h52Ac482/Bq9aagPoEQGtufC
# DATA 3ctNTqZPk5lp9hYYC6RTJXtVa/f6slgO6LvtKkc6ILFeZFFgNgn2PiSlmXzAe8JOgazIdcIyG/oBre2dJDvh7/3a/P8l6vOlhwGV
# DATA 23+XlpbfXI7sv0vL/+n//7XZfzdBFQF37xM0FmJwCnvahJ7HoFcEwAhcQz3LccQueJ6IgeQrEviIWerxmbHuyhPhyFVj7P7eydmR
# DATA /kBYTfhCf7po4JdqQ8YL/4tYi7+9+n1UUKax73Mrm5tr79+9s3p3iyIfSBBBoqJR9Qe1d9rs7rFd+ehs5436O8nn9OJKp3Xl9Sru
# DATA Y607aNEDxzpAEL5Ny5GPGn/qOIoK6BfeEE8ApgqdkWTHKrT1yeFrr+G8NYqVj78GE9+1xSX2qxSnLCSM/mj80UffeOe1jx4vLDQ/
# DATA ery4/9HjN/d3qrKFJVY8W/UqN7QrqnU5HiMzguzRxh7BT1JjhImLLlTKz2hLEPAcNhcQxEsF0Nqz5onLNxC/5Ba6TFqsh6pVD/sn
# DATA oMjT8wSsWEgcLKbp4HYeBMTLnzXMLogK9pPD4BHh/EiP7VlrjyoBnBNUFlp9r5E1FxwetcOoffAI/4WG9ZnXDl0ikaOSuLn9X2Tw
# DATA i3jpUEUNHm8RMzmsmIXH6g37xo/xL1g3VYT+AqgBuUqMXA2MI2aSO6G3pCVsi90PSpI/yep3fXGib+rvzFTeC8x6YZdVW9V2u7m4
# DATA o9OYqQa1I8lyRbNf3+m4HKmrCg7L8gIPS6uqlyv8zVdAz1oXtH9eGg5mT2hsq/sXzZ034NF8/Kx+hbsdCQUv31IR4GiWsFHEONyo
# DATA S80pB40Ecpsl4KXC7W6WIdiVu6XHncGNAJ/MUme4Ha28h1f2rQ+qmeX3MtyAZI0i/M7d4dl7iP8TLVX0rpGeaOccWAPwGmrLV+pf
# DATA VLu8gxFYiCCwhf4xb08QcgxHYzGl1PapLu87tLSUvZjNNr7E/QkWk9hnyDQBonXqdrFh8nrYzBebWzKemB8shm9FEhEujiPUH7Jn
# DATA Srgc1Fel5QKecWP9uDrFW+27GzopwR94ZWvajG3onaNofvXeKJhfGbe0wsnmptKXG8VEjU2yJMbQAMQ3l9mQZ9i27ur3oLnm9913
# DATA E5Xou/gtKLjX7kVLtKB+99fB13u1++79ze8Hmk795Mnh4Kgv+56Mth1b9UoiqA50SRrXaDKWOia5qclYLp6CjxiZGFCfdSVENeAT
# DATA FbATFnf73Xtb3Tsrd0HHoZu60xeW0M/b7do9T/ds/yrYuH0JQZo8hOFlZgzKX8Ren4M/5dEgRCmTJgROm7Pbo1UwYcaCEaRSx2Ll
# DATA mx3aOuhlHX8tXi8ST6K8REDHwzsjuPABTY5Ki+CodMM5KoWeV1RsrkBTmLS3qOrymip/4wXnC+vgQUvrh1WZJ9ssCKQvjFhA8I+T
# DATA OQ83SHlNnHqHq8gcoVRZK/7Stmmz5zTxIeDEkZKNxQFMmoVKh0JiUrGWFIi9ygHvlPfhrXt31u9tRmrbzM6S3u5Ej8uRM6qer2fV
# DATA fZcs3otDOJzb2Fmor6NjLOwi/5J/z8WmBDc5s4wlWcsLtYimeGyzpBOH0+UMihHhqth4uzonA/YSfcG20u2dXFGB16zkk8UGi0va
# DATA dj/CfLFTGAWE3O8kTT6vzHyu0bfbDEC/E6l76Z2qu+kaQU9SKw+PqRaxoytCHwSCEKVFSejq0ovtByoAeUBQ2T2lM2UWqaUQ6kC3
# DATA fV5sTq1BKxdCokPAsVhYpl2T+p90015JQ4GRZNwlz5lIqVsPDjDJpLgUhZaThNtwn0OvErkldmA3W6xDmGLgfK7YcdttvPyhp+Kr
# DATA kO7V6qtmHv3ofEiiASdcsIxFfX1MDalRyoaKrKxdPzxyn2J6EGjbrgriKo3RiguiXqnabQXffbNC18oa5aTXSPxhKeyrr1XrM28s
# DATA 4eXQ9hxXc7EN5e5kFBaaDJVR1KlwDpIu7TVVPlFEI73rLNap801fWyctmVZKQlObNg29pwvVwE9HXjPp0bUTjm86R9UQ2pA5XGiS
# DATA cNTS3p9VPaqSFZzWjy8sytYclC5Hmc+vxfbIBBm6fMPmOyXIY9apPmeALdnPjV9JaJrNYZSi9pUU0FhmHmNU+4HTbMMXO95TyZJD
# DATA Bee7fhUrUecueazLVNTCWJtIeg2RnIGeHPWBouNuCStIfS4/L4T0PJgepjTOTsERHPeIKhgRcWK3irpa4p2LyqTp0eIseD/QHVVh
# DATA HHlf2K0eH47H5O8TLKaLKjUWRDhpNFxUOHQRHknNHgweawFKn8vpIeRc16G3O0jYCmN6dCgEQJC08CYkdw26OPnbgr+jppfm4K5S
# DATA sLolrMBdyTz/DiObdS6xUdj9kxuRrn3TgVxConOxwhxlYszVYJiVh3RN0iEgJylGqt3QMZjktC387Xaaegez4wpt+3HcmV1i/GDl
# DATA 7vuruY3drygtnOvM7HDRs3T2BeIuqAsQV67v5f8X3k7LttKI0lLE2bkix5iSzfEFpVqLCC1fZyfSVEn3Upt0LAqX7cW5/VjvjgUi
# DATA dXHVi0/K4raA1ea0BsXHoUKJ1Jz19kvzo4NC5ZDC9I4RMXZA4kyS78SngC6M/fNjoN5UDyGA5kBnot547/CQFd8YpYcgJZ0l5aSf
# DATA wW1RCqDNHPt/t1pNHBRyBymtgVfCmwRLL07QM6Ky2P+wsIJhLJx9UkGb2fkuBeVQbsnY86qPkuM0gy7pOMOffD1XNpPcPvJCDZJ6
# DATA 4z8uDAddcmVo4J+kUrlRQzcuzMKdyK/wjTktVPc2d3cOvotv/Jp6loPFMcmpQpEfjOdFPwh3yBy1TBMbhmZyco5fBvsknOZBRTif
# DATA UHPHz76cSlfyZRYQVBF3gOoDYUeY+WTMGqECxxrP5wYa9cN9lEKE6c17GG4H1cuStykxFz3EhfmYhl6o4YhK1OpBsudW5MfrCeEi
# DATA ScxkVLci00yFTBKBnWrbcMfc4AQg3RDstKaTxnfdTsREd0Yu0EbxkWrXfQE1f+jW8wVlRFYzfXImQBpZnEem3fkFehlZxBRa0J8F
# DATA ZeRnVi0/JwTQW3JPNApz5bn7zpz+pQyVsg+Geks1YoAf2yr9iXGAyRjq7BihGzog+dYkz8sOFaMymZ2rXSQrRD1fftCTLff8hFX9
# DATA c5c/2HN9O/PgeOOq2VTdNeBKcF/4j4EEHvj/HR8eCL7fS3UBLPf/u7p49c1rMf7L4tK1//T/+zr+99or8+fj0fzu4ck8Bk2cPoEY
# DATA 4pOrGCV27/SsCduEcBpj6Ch46zu4xwSXNICORCzOyCtQ3OnA8Zf87eacV+DpE/bGQ00Grlz1xNPfHMj753gb/NJugAl8DDIVKJIM
# DATA evlN9wu0XoRzL0zgloWiAahM6lI40XyMP+90R71d2PZSJIRbAoDsVWkfUsog5stabTkjZzVuccCS3gqVnqWFXtkwkF34lIEWFLAM
# DATA 386cjfnU34WnfKqhEv7TxJZsddAS32+a2MGg/wCMBEJJCI9kyeGR0BMLSQIP8Ez0tH16pdUmhzfcYnuAQ2+wzDcB6Y00J7btTsej
# DATA kLLrxYWrwWnGQeYbKVudBE5D7BaNsOudTVgMQPCLO1NN2Py8pFfU7rNnlGkdo1aTKnUcNZw0tiP/NnIxd8443xF1HAVT3YeV2cFV
# DATA aG8wdcXJ0XAaUEyBmDT2Cy0OOhtLRCUFXr4wWAo/drG0Gk7xpZazamGJWIh01eo/yiRDGu3g7zpXatoaQQzhxquxE2OhohS3724i
# DATA yIpJkuLhlGGxNKa37ANxihX2TQ8le4n9gb/acbd/VS0zkR87rQdO0cGt5mW4IBeCnlxEoCeTrxf0ZAZHQn5W81VvhM7KMqka3lUa
# DATA TYLgIB01uOP9rqmrbizUi60njqmoYLfg8WOWxLMhM3XX6L9mSqHCDMhCaKMOV2tDwrjLcXMa2fdUCtdcwh064UQKl0gu4JMmpds6
# DATA NWiiwFLtjUMScQG67aA8qBxFp/G6lmA3DbOV4AMo8b2Ne3e3uqt3b3syPjLjPqR6wmf1SVyjEykyqZOzkaFI1zVRgmR/ePFtcC4K
# DATA OhwPpL9fYEdFtHmQzCgovxbUk4t5DXQDuGUoJtpYfL96e6MhRFUQQ4EL9nYhbAChjoDne+RbScyfktkPEYYfX+knEmvLGATwnINg
# DATA dgco+LIvZ5/x0XvHuxA4OjwfS1yuRNGOxZMZv1INpe0MDJCnF5TePOvIfOSA9/zlWCD5ayYWv2byufSYFf2P6kezaZudGOKDVeKM
# DATA 9VBlm4mvVGbcclYWF3jsF7zOZde7JQtrP49KELpeu1bIHhq3RHaffExoov72qwyGyyFfuUJw60LQrIfF2F3ZrdstzKCN4lmqcOrj
# DATA ZKccm62ywzZpxvvvIg1A4HcPqwXCPr0ScDxgYEWopjdSe/Q6NqNJKZZAD3FBZxBs1ohhMJA6v0Vg2i6r4aMTMvhRlqCK50RtdqlZ
# DATA 2GGexwd7o9bhcP5oeIZ+1PM+XDiBgwmcXEwn8FTGsqaMLFArD4GVl+9RYaXmuVLNRef50w7bQpo097kTEdJKBiHP6evJ9NmHmc9+
# DATA fpLbmP8R65n9EE+d96DwRQe13B02iiCvJeADikeg90b3wAXOcyA5lpEah/UNDiSWIN2LEzh2M0TVab9Ph2K0ynDyq1oVcws8HsQb
# DATA g1NRNHPnCPaffo8KbmuLSqpfd17gDBWCwcYgdiPPJUkjHYO7AT/jNQmPIJ7afLTDhrAOx47vAVQ8GhUBZgo4HeXhGeNOdRZvLLhN
# DATA U9rJzUJFqO8gQy0qMf4s/gZ3Ciza2NpwDisHE3id0y1SMDLxz3OSfwUIBQKb+SfBoSgYCkG8TNDuItApxtuUiWfI94tqzeyMFO9k
# DATA gHiAjo6B+2sh4VEV+d0A9aNibgxICAnASZ8iThLgiwOK0k+JRRJJJz8FyCXghKwAhJMwSlYjqHl0of8YCF3AzeCoRy0WBKefEpOv
# DATA SB3ysUI/ETDTr6nYfwE6S4Bv4lIiIsq0LGQKQfebIcKenBwiYzEUaOChKoCV/pRQoZ598d8RxDzN41bvRCBGEcRIZRypaL8HvDA0
# DATA NPKA4Kws/tSzXJ6yR/TE1cmoeuj73xH18U+IePMTRLuCnsnzfcKLTEfXo5F1s5HssjgZmaGQ5z8bMngGwLTkV+46fHiik0gf4UQT
# DATA OC4LvqUd8Lyoqn9dsVPnj0+rMUeoXihSltnafvWPf88M0NAdAG6vpdUu3JIDTheeLr8hhC+s2F8RU/RTBMZvcK1+XblIlu+kjQ+x
# DATA /RNAFTM01AJoD7P6F5AhfozIYEh4+sUnoTOuX1ywWfhdipxEcMOpMUYPqVisa1YSC5JCykTOWrmgEDT0pho8ys+nA5eoB+GNUXob
# DATA R7eG3fuUWGORWfufp6OjFUz0QIW2HfvLnAZV0rjncHdkPRgFrVFfhAEk9R3bCy6p6tA0tBFf1OqBqS5Rr4XN/58B7e1v3Q70pTpC
# DATA ZoeDtGpUtDmCZsXrvikqnKzeMzoVo63EZOInDSvQvR4Wjjtk6abuIKAn7Q6GuByRK+t2tbkvX+K7+s6OYoWI9YLjlLpsDRRoLFIW
# DATA yiM28HbZC9GxYAvXae58hsKOBoPTDiNz458excouEm94yLEsYCSd/zVXCFTtay8LiWUtCVOymd9RC56PV0pDtHCFJYuVpCdJ60bM
# DATA p3SP2oHEF8/x0uApok7ppJtLfa4oyCaUlnjCCARa9QpPSRU+AExt2CTVwCnRFbhnCBFG+xDxufLjfXRNpDNLPERwhFHsio0VkRg3
# DATA F/nmBa7ZUegN3XUK1+zfwkr9lSxOPiTD1ZohNJlFYJmzmPi0i/ppXm8x1wGepiEa/jSI+cArFi12YEUfnOIf4tVWj1XmGQA1+XMn
# DATA SLotTPM7eqUK3pKrX3X3/PAIhR/v7ue/viQcWKjBiwHBpkO0+YJZS61lRhkfBUp7zPlw2HLXOlVhN5FtDPLP3AInc4H7Fg2k2aPq
# DATA qecWwVuiblrNpsQ8qJbT1vnZHg35Pj6pVb/x/W8cf6O/9Y0PvnHnG5t/xr5tWa+v7fYNUTRdwjWLEB8q6hGGDlkchUprjftRXCq4
# DATA 91jAMEGs2T5pVAJo/bYuQoxKtsGc4OSlU20yl3qEUOUargb1uTJHMq43T311JpvtSzVXhN/yL9nvVGsT9JR7anorLMOQ59nF96g3
# DATA 7o4YnhMy9CowxfU0XAnuYt6lUIVok+VbXLPZ4wtaswlsZUSf6/pbN8s4qMnm6zc+X4HMxh4gZvqbo83JbM5WoxK2N0AYLYQtlYAM
# DATA sU6AfzKBiHmfckMi4evv3Nj7DUN5YHBhVchNVqmY+y2+pWgNuu3IedlWxkLOpliZtjoRWmaBX2TBhAndqHy2RdaTDD5szgQSOaxq
# DATA rrEiJruBb2dz3LGxBH3obgCFgxCJKgImVV9/PfL2m6ntBVWz/FcWHDnT56xLddjIMq5GQdMuVvV4QYPtNDzy7aluraavon3FZZLB
# DATA MEmW2hRJPlFlFcjpGSWeF8M9SejOVLlN9xftmqQfsAWHZ12ptO7gZmi5i1LJvZ4bWQsfGPUbGTYg1cOsmNoIhXKqRj255LmMXqts
# DATA gsbrlFDSDhSJdsyPWkBkqpsXEWmBUmU0EHZZsizBXbxCoLXqTgU9+JhMwLffbSVjy5V2GjeSe8H/aux+qAyVgSG+AjOj2ecAYrup
# DATA kp51mz8njxu8wKWHgF3u5vPU77RLuhoM+qldX6jnA7Yzp5Jr2gueS0ERL/Uoio887rGLNPwKqCCOKHq7/JT6gJLZJ5jkfJx3Z57t
# DATA xGNDolQA1bW8b1X5yZPYnlCUf5H5hhy22eSDeHHFx0ZyYHgBm/KgXXW6U69cnv7BaVbxGiS6VQLXRyXHZ6jcY+3X53LH+g2p9mbi
# DATA k5yiMqnmbZW7sHQ/zg2Tjj3Yqs5PtNcpIK90/HTkWcXeh3sbK8thH+oXDVrUSf809TrpuQlA2/ivlMSSHHzxs8of/xnvnPRIuAiy
# DATA PUAKkNrSLGjrGdXVJ6Q1Bt0daitRcfx7VBl/TuryX0sD/uZSI1OgmZhh+86fwd2j3hNk8GDlzMvXqcjOAaRicrfwR/R7EriSa9Ik
# DATA FGpS0cFqvejvwC+nIE5AsxAoWnfs8iE7+5HqUXnDoJ3ouvFveGKxtz8rCvFqWXOQW+BegsxB6qzcWhkdnON2tk5vamrkhLZ3uoCa
# DATA uwdevuZLNDF2e/JJreq0/Azzj+qQDk4TYIcVIoAxiCtqMSN9pcoRrPUEDCnWcnLYFotPYpbFX2z1YxubaL4Y64bMcWpnpy226gKc
# DATA mnhFwZ/KCUOWZxKbyD5HBCzg5WU1ftnmNUlxQLUs6YRmk8JmMPoPPMA6jjCMDIod/Yb+wa/G/laJv1rGOAk7qeu7IpmZv6FuaVj3
# DATA iGAHoETs9AWneSTd0Utj/Q79JmhG6zUqX0cZUyOH89DH+xB9ysMVyFL0nPrMBUiKsWAB/W/N62+Sa65kH3uPJAdnbKDjg/IzMlDB
# DATA tn+pfTarrOYG+d3GJSzUVKNkxLXf9s3aKRtaIV+0e1pw2qja3ybmrPlCR3/LTY7+DgwA9MTdJeiXMwU4Jb+fPV1YJWjeh0Hrkt2j
# DATA 26UZ0O3iptLtVjOup7zdFHpJOmaObw+eTOflQDPCIEJ/HaGbEbAW0VH+jE/vGQ1CgRUS7co3KxmTqaicG2wYFY4iotXGE/3zL/4G
# DATA C8HM2KCKh/xvMXcsH0yV/0CmzU+EGImK/pS+/SlZ8kiGA5mARDqwfz6DnP+V6/cUZDfPGU41e45zl2xZVCYi0OJts4PhGew0YKbi
# DATA E6ZEqi3+xwjgepnxX3RRfenw7+XxX4sL1xavxfzfS0tLb/5n/Ne/bfzXhod5J6KOwYgROFi7n8R/AfkOONz0RruHZ0jFpU4OIu2N
# DATA Z4sBS1HjlT2xK/4JeaT4F48II/bFf/fxYZcyI1Md83GdHovf67YcsVvDOO9ZqakReMGLvHyIgBWHZ0/YgNsOIJ/DGHdAT1iotn44
# DATA RAd6jJ7Gi8zH6tPOHu1WrVg1DkVqdwWnWIeHEMTJb7eXlnccrvQeREyMLQwQBaF7j1amdTNwCA5fNbE2jasqfvJHpQCklhFGcA0A
# DATA /3Ztc2vj+9UQ38kiO3G+B0dDAMW4otiugWeyeoRkCr5M4cZjIBDUwuBxLQ/JJkmrkxngWWhz38fyb93buJ0SMmNOpVC0bsxSR0x2
# DATA l88MnYHGnXPtwEfelUad7N3zTIdmRVkTEZJi7to5s87KMC1oOuhu0tIsozi7Aj/qPRw0s/ZQhuvAhAi0L0ssW8H7sD0hT9AO2blx
# DATA +QNEBuF14VVmMksbvcD+pRpafhUQboiTwx8RhJTBeqUZjIEAmJmR9Cmp5S0KJy7bKQIUS/4kD2Np5/TWvXsIX/l9mtSboVsU56Fx
# DATA u3IdDTHI6Ajt9ZvkY+5drCGOmn1IWe9/TLYB2b01DAUufIPHoPiWGaukdbwNR4DgZQvBTfpu5FxG25F9ntvbJMxwYsouXiUhWKhJ
# DATA nZkdvvipENZF1QkuU7o3iNIe15LJPlhRSbHWpaBhFly1Pkn2L/o4G51hlP6H/bGxXgRGhQILhsY/1MMAhROYyWOm3riu4cwZHnug
# DATA ycCg4YvFpcb15Uk175iIOc26hQON2RZEka1uIGYnQCbdCw8SN5EvY0S5ghVgF37oHtbT+Qs+9Ad45xK2mx+A+YIdj4JBIeKjNGFO
# DATA P+5iRaYUcZmQkkkaFUvyBm1Wwa5l4i0KrBz+dLxEsEwmLAa99LlDjQpF4wjMRPX6KDMUM8X4ZOGBTJYt5LaDyZDGJW277HZsDGdk
# DATA OMgoRFQPUp8B6Nn2u9QoPY/YtcwFjFdzaHLZNooTY4HH81wOzoY8TMQLAP8RMX88yQIL+kWbUfnnLT+WMiWKTc7gWKccKuVoPEKN
# DATA B4eNY6HJtlLRSLfZ4HCFypGmFkQrZp2suacK2pFQiRYaMJOjzUE6EM8OApmMy5peKF6TjBsBl0VlA/WFcqFWT6wSOIUgJF4Wkbx7
# DATA Z7V6GVbirJQptRxnio015Z5h33t8nKRfBD1MvV4On1jeQfe+C0dInis55/07AzdxfUaQd97stkM5cCdwNZQwXRAIyCFsEksZnMXc
# DATA VLLkmdSzORlmbu7D1fdXbrFsyTTnm1/x+TfrEagYCmLvoEBdElMDIAVpSgG7nGd2neG0SntCAYLPT0/psjylEkU15aVQWMMQsHZq
# DATA TS8bblp3WBQHA6Os6Y4GIPbhXUFdI9rqjqhOE+UeePVUuvd4Ac4/bApEQXHgf+Q75my8FO2F5mQ6M8vK8q4dBg6hhKluhghnp8Dq
# DATA WmMeY0arRCHhzR5exoZhGE+dIlq0GRB4YlSmGQVpD6bjg5wcVXEY6lRPiXIyCdyRNosqKj6uvuwF5Su+nLzIxeRlX0riUPh9768T
# DATA CPNmobDPmvXpWesbDKsi4KdMF0FWM2AMhNPZ/3olqkUensfLAqmDzrTquTXAJUO8gMHj8m/rs0WqZ/f42XzPXiAi3e6gkWKSDotw
# DATA fRbI+NjH0aKcpSrTbhzJbeMSN43ZbxmBn/d2ykdzydtHevPAPjU/o/2MeQX4NpEH3H6Rq4TxDndaxlFt6uUiunfOcLX4kteKF7pS
# DATA zHqdmPEq8fKuEaWXg5dwx7j8/aLA789Pj7kZbyKz30IyKCEWScJfOYj/ItZNe0cueAlbaZHgjr5vg/74lhPHSJU5Ra6cvFwIi4br
# DATA Xq2yR7Vg+WwQi2Qu1jYNqWXB1VffSmteMzWT3BfhjIh8ov5QxD9aJl7QbLqz9v7GytbavbvdzXv3N26tVoNAW/VOkvCjU4a48Zs6
# DATA jK1Pz4/i8bK7/SnSbDAsVGC0pNMNM/d6dEkZmgXlYTLTX+nMsGsXdAAtJ0f/dmdt887K1q0PUgsi6talfNiXaXLzAaMuVzw6jAg7
# DATA ++jHDxpm6LGMTgLJgiXoPZFc7cT6omWTDrTrTTMB1lHK6MYfWWr0AkFoiaQgGqVZhFa+1d4O59OUUWfl5dhzGMRtaScyTmSBKs9z
# DATA 6mpA4jY2Iq9urN6uFuOWznJpipFwZum1zdWN76y5VfgaCRQA4Abxx9i8JiNDqeWLT/MxxsFBF4Ar/vDRmJTX4P05bs0lks12JnLp
# DATA Sm7h7CR0kjkN63Rm6hcw4ccCQcFZpVoYeKCceQLQ3AWZHCcBL4kUabUIxMNcNH1LZkS29Yx727KeqKYiWOlvhmyxC0C4AuZSSaUI
# DATA V8R0cifijI1d6xE0j3/s2ONB6kq0zmUzcuXOu2vv3793f5OHZGtl4/3VrerlOAJN2z1R4IIGwid7V8S1RYIDZ1GlEL12JkTPeQJ4
# DATA K5I8orvfxPnInKMgDKKAlAfEDbtOnUEWa9pHKgKMJhhsWPpNByuiiODg7ow4CmPCFCLEMVqUFMWGGiNntkaPI2LbdiI51UDKnlkr
# DATA 8b+JMiKwBL4MbYRZVold0RQmm/xMAWHYQxaUDfSMfQXUPts7Nalw1HaRL/PkwMP2rsPwwf2b1hYOLtZIEmGl5M+xQAcHhjkorOET
# DATA oPeXr3QJOCWWaCFAhV1kRwE/D/f3B6SeWVv3uR9jwCWCdQJYFdazVblLJwSIcziPeyfGXRE5QgcIV5jdJCIZMlrfXvuSLO+pqHhG
# DATA A1FcwDT1gQqkwe1CdhE5IyOhw7wkD8+OS5mKDj6ZraH5tHAPkwwunM+j6AScw2O0+HyuSagTkd6lgWdF1/ypgFROBzBd6zF5OQL0
# DATA a5Wt/7+9b31u47rynM/8KxA53kZLAEjq5QQO1qFI2mZCiRw+7HhIBAURIImYJLhoUBIjcSt2JrtJJZWpmdpPWzWTmt2t/aw4cSLb
# DATA sfMvUP/Rntd99u1GA6S8SYZILAL9uM9zzz33PH4H+KSeEFxg7OSj+KqaPtyvIAIZWe8g2e8dI2LtEcMdqYNWR/AnU5al0G5hj2pw
# DATA zzAPhHaOglhfaeNBIMM7xlG0MZ4XrAhELRYpFDQTmEUxAdLoVAaOp7b9iLGn5lt/dPL3cEr6rIT2DfbTsq70B56tUrflG2Pal/yi
# DATA PDnbIIJng4xmeBbGcR6vCwqiwjAVdceYXXgC7zqmvADk/ihgfLnowuykM5vZWSWYgvmyHR3Kl8r8h7OjcqvsXMluTFIRf2KE7CE+
# DATA jXmj2NvX9k28gLhneqHEPOUIZ7nu2nuUkkTSc5kXZu+f43z0FwGa5Fpylm1BK8iFTG1S6QRR/gwyIxZwPkrZTp2+ZUh5mKc31/Sh
# DATA J3VIT6UpVdIsXk8toXSYOfvVWq6v1qErow38SqhiI4Yp54gKmWQDvryjtnzlJWo5m6WMGwaKwSFWFyVGygliz1gSbuolUq1ZTp7Z
# DATA yAqUWtc8KJfRQ0RlPnZ7L3tOsEWjd56R/iSFvEhMLyu6QeBg234EMZ7thwyyEmXpoy/lOJmtpuZ2UfJEbmAkwdlw6WG/f2D7p+sj
# DATA SU55HL1c535CtMedu03Pf51KNc00t/KKNf4/mWR/FgBJ1afodudUIGE0yPJNhWmCYA2Sc5e2CMDY7Q8hy/UOZeWW5xmyax8BLVMP
# DATA fUcXEQLRCi+XsZeK6+fvng49z/61Lhl4zf30gomNtDEwTyMhucgVqfdzViaW5qGVBKHxM7rklJNuh7vuc5rhInfksWODBaqgMHLV
# DATA q3MLH2gfIdlVHQW2Dic3OmsTYW6EO8I5sOG1u9Ylxc0O+nCcLq6vXlldZGuIq7Yupmc3aA9Oi1VrM1rEAct5kgmiPrjCiSeRNN0K
# DATA KQif61PIEFQpFQCbPYk3YIPUiBM7/YP+IFCsbSe2SC6vrboVAlah0S0CbVQTpnQ+cVrUSo/mNxoy47agpbiSoioddGHv0paqbwgn
# DATA Ftb0oQZPza4GNyWj7RBDURBdsTeE50QdiFBUaELsHqPGhzKXKmXfKPngLxYD1oV+NRimIVRX26gSOHKph0faWcTMgdqC9aUH7yj4
# DATA VtLca32fTYqi7lqhOEa0XHXaB2gkEvETTYOEKEnzJGEtSa2ktLrD/fbQ0ivg1EuJFDOKVMAqiT1UhZGeATRyVUUQJqOjsrW0VTIc
# DATA Ioma4Fp2OqcE1ZypK8Cz0rx6jEUVaFWLIc4aCIIJ9yIlr/IMOF3iUDZ9KHeDCy0RgLebrs5wnxA/f5qybEuNrqsMuTepVgbCCZ17
# DATA RhXAy8YTm+wjNawnXmgN/xAKR8PS0+0jXs2UnVfGJHWerN+CwPntozM76/ghqOCHnFyJO7sl3WpyUx4B+R86Y0cLEhX3kqDI9pWt
# DATA ULY+ceXlAhC5RXZE1LFGmQmI5HkBoaE3GBRQBswtlchdyp3uDnem6blpQyCsokNy4C7GdooYTTXmO7qucLfcKTTwxxRMDLyrodIA
# DATA Y+VqXgy71SWqKb8UIjOUICtdCefygEG+QTtG26SUU4xB1cd+y0xmXSwhaXG687PYy5IlbzqHGcqN1D5U3lA24wpk787gYO/OrbcW
# DATA Flch+RjYQBQ/U9qcApDRWRnqOTe9FTVYDaMdh7PUj4FVrM+qY8AQ+3DDTROlStNlpqpuaX8XZRvFHGEngKDA6Fi8nSM2JHBvSE/W
# DATA gwPcm+KxpHZJsLg5/uqvuRk8SiJBlA4xUxkrVxI8BgAjbx+VrEGkfdgojTWfwFY36QS4q52mtqw8RPY84KhjMc3MYpRAg6VAEpZo
# DATA fIRlA+uT/1rx50fDMWe+6QIyu5BrvO9mhuQWUwNOENvLDv/tgxY3wI/ItZoVswVH/9Yeil4eJV2iDrTPCPE14b15xZnz6lOkirod
# DATA myvrzATl4hNncWj9nIk/GKKGdhxY6///ELeZJFIY8tawY8ol6EGdlC30ojCol4eLm7E6ckhZ4eZS0tBIZ/DutsRRy0fu0/OgYzXY
# DATA 86vTHnZTRBhsTsifzOa7BvBQSk0Z41KTHtRip4dfzsfXU1vhmOVw+io6PlDIeLpA2bkLULydbi1A/XEhwyME3qzA2Z20CqAHf3tp
# DATA 7f6iB77hLu665zrO693do903PCXoblgOCnmHU7bKFFJG01nKWn5Vtk1Jc5kLQeG3SL9M4rcyhKurkjtzr5vRRjauF6zKapxhDXE2
# DATA AKj1vGI5cW5iFW/4Uv7MGUsjGCurs8Y6QguCRnrnKVCNgSeEvhBnxtVKiQFSSrcds9eiLEGEbVO4dRsNQmkhtxkcddR75BFzeiM3
# DATA W5V4nWZhpVp7ZMXiSjZwBYOlaARN0nKrfUDpi0W9H8BVxaAdZqBhbj4KbzW4lm0WMs5QjFjfvnwxRi3OOHrl+ADBGaJJoArrqZMj
# DATA PminYjf4MOOiF0ggUcrgFYykyu2l9FTyTZDVwbNRZ/tchSMxRiq2xofGzQ3JsGFz8yFzcSR9mFw7lMBQvbaIoC6xU9DpVG39Fqes
# DATA p9J+acZYV2+70EhZYBxGIi4ojbteU75crkn0gghgts9/WlSP3XpE0WTjySuvd1WMFQcQQtjRkFfOM7bSwsjrtmsoZ4uyo46z5rIi
# DATA nNoolFchab04jiqCELBAOvCAXyiNNPwmfQ7hCe4o40AC02CyaWt1co5/ciqmNuWRU8gvIx53Yn3XbJVtS2yuTnBHsVWh4r9Ltisz
# DATA NBujvyM/FIQdxyB/tKYTZ4uRO8444DWOCMP4qwQCocBX9u6dO7fujuONvvjgPUsWMk6p6MnRQ0U0mBmiHwbCwBtlKzSg2ryxXcv/
# DATA HX+TM5rk6eswlqR2P4WYpB02G47Dpj1NnoOmu3lxxjSma5UPbH5zHTRbm/fW59eWVilEaG1xE1z8uG+oDuGigXFsH2mL3sXCYdju
# DATA 6YXA2PHsEpfkyOzu47GRitWldHrnv1ozTQHVIk9jOBdd0K6SZ2MXiAkDpGkfYHIH2lmdZKmwTPR+wHisYrj4QGJC7cTb1/f54+DX
# DATA i0VRFztlZgTIZYxNGpFDGrOlGgJ6Qm5A04OgdFeCEwZVEEljRE/gjPxgcV4W8t9vLq35p+WsNqScD3BqOkXAOlx9/9hZC/m1YM7C
# DATA XIHPSH7Xn8JRq67bTAevQCIt98SYgR4SzOFydpaTUy1zUjGZc4GFk3IeU4MFAgeg6raE17aEsSbpyGRmF5ULJBv0rTnZA58yD/jM
# DATA 5iz9cnpL2BICalq5eLSHgO9MpsZjkwfiPS6NiD6ADZ9OWh14TxbLAri1w8JfWGzdW16Z//7iAowW7HQorFOp6D+PpmP6MeXTeSi3
# DATA p7mfld0zg2LSdGHS6qnN3X8v8GhuCj/eBs3DshHE2RnixvIEJGnMXs08QHHF74puppViTjbYSXIGZpUeyhzJJ1vpFNlPiyWaKmLP
# DATA +wuy4eWv7gKL+FVYtSa3Uo1tD8uzar2irISv4V7MGU+TLswifDk4fZMOfVY4kYqGAQM3rnq62z84wPpK7FBQm/qrt/mELFqXZ0u8
# DATA fOvghNbJy7ElOtv/pdu+0lsvpHN+GvmmMIWUPWp3IpaZFmrMkQudM0ZZ1Ipnq5zc9jaBXSHXUvbK83gFnSJHJZ60nSLHs1+Nbxe7
# DATA iLmmsNEinVUvR/2eDqlIGxAce5l7L88AJ4VrwxqVU/z1LGPhWAOeYWK04OQvYDybzIykMgVKLV7G5dy8e5dhH5o0J9+VbSnHtvR1
# DATA JyzMZHR2vkKmq5OBq2H0BH0T+5eB4slPZeL3SPiF8g7xtZRlv7rYxB9abuch20H6REJgEFpHyi6xDXZKAQ/MRqSATaLRyCUF4UoE
# DATA lyKESTF1WWfGQkMvIZGOIcOFkSkQdYyM2B2HGjjy7vcHo504F0AHNo8IFuRDsnh/deMDE0fZU/AAY9gyHKuMluoUpITVGRD5CSAu
# DATA tkBZqZ4LtJlsJei0q2NkNOloH9xioTBrKz+wCmWStMLbVaxyOHDYbUvDeLWrnvrlZXV05T5EtvqqSrJbF0dwZU1672DI56QDjJ0G
# DATA 3LTDmuBJq4OnzCJZNdSMqjhfsqhZUyTAo+lTGPuZU3MOkstuRe7MKfQFmLnvAXW0Fn8AJtj1KLUUWXUjrCZb9cLsz9G79Had7qep
# DATA 3Pb4nTMxNYOu8ESAHIGc7o+6crKVssjtFmynO+D7KwnoLXXaa+DDS8AJXVNjD7PGgHcvx2F00ZjCiWMeDnDZGydfqS9LJaMbNqaL
# DATA tVV0IR1Nii3kgyR4V5Dt2dARgWImRdbykSpon1CDNq2O8CeOM5h5Pr/rFYbjavU/tEbCvLyzDy+W6b04BwPcSeUGj8jWYfT3AUV9
# DATA Y384PK5PG6B3CBjhULfQwzjNahkA8rmGCQ7pkNIW6ordbgeQ5qkbv2tFJ9bRswpoPqmiX+Zxl4MzQUwl9Qno2xx3EF1V7Cneo2PC
# DATA BYLndyOAm6vNwP9m60/x6hmFyPiaemY6+MZTDyyCxS3IinyQ5V7il9Tf2+PAZnBkGfQoHTEbKatKB9Q/VvrDp6BwfFJF0zs+NDtz
# DATA yDrIJ1Xpb3QrOvMr4JhTMFbvfEglAPYlDhyY0O4vkHQJVEc8lf7d7SKSwjWZdzMYOArTZGwFWXmay7wW14D7AFxH4z+rcHNKiTqo
# DATA 9T98a6Y+C+EjOwTMUI69J+CWICdAgSDRYNPvEJOXwGZzAXgbcim4AKAOJQ5UbUEAY6+PnnTRzZkkOjvL2lxxxLfUZMExbiSwBx7t
# DATA +KtroX6qgtxTTkQ8Lel55uh40zTZDvy2yWUVLCEQDDp1tqM2Yfuz88ZT/Qa04ky/hU3C7Dk4WcbfULogBZim+bJFlrLWWUgmrkqJ
# DATA 2ZPFncWpDloGdhV55jABvli/WZudrX0bRBSIHu1GBZiCNnji6LyzsrB4b/MdfPgQhq+H5zaALGvMRDSKih9E35qpf4sY3u3bt+rw
# DATA n/V1+qRzTFSsIuJC/MYME/mE1UORafVBX8uUVQyDrU/jv+Yaj0x9WvTAjvc6j5lqAo+UKUmRhV0OXTsbxZNZmKoqYQoOC756/9W4
# DATA 33ncy/UvrhOYSjlNKZ4J248CSM9LoHuxA1nBX84uANOT6RFoa9RylaGZev8CGtTOaI2COpy5us2gIqqwTezMj2xiZFEXUk7Qnil5
# DATA eV12+kFCoEIqqW9tbrB3gqt1le6UFfQdKgxaLZg9yHhrvVkD+m615RWI8lUR7kizjLrc2Iq0Pr1qYKAZpIXc+yOG8hnKoUc0Gcb+
# DATA AloSzZerkKhX7shpoIrA5LSDoVil927tT0lHFaAXgY+gk2RVglaJeYHfZBX5jvnFJbFs5GMeqK0whNnQzBmZahXJF57GKNzGKqnA
# DATA lAOMJV3aTvauA1FEEj0hB2Ym3HWGyB0P02PV196hm4aUi3pCZYpVhTvHBhQb7CHcQRRDjesx3EnIpE/P0h98OjGIU/ir5oIpBCnF
# DATA R5kgr7XOyeFxUg4CjFO5rOGgrxaeOf22+WT3CEItoWHJTq8nENMiyx/ktbAbOYpfMrrTw6xkgxkgVzBznR1zKXj6Eryc1LnUNmIB
# DATA eIzbgoqr7UJfTNJc+e2J9VzoVz0Lnhl6BRQ/aojlvEDftYWOX8p0mgx0asRc0LLOoQ4FAKZbO8mE+zwjpz4fvNkfJUvfxuMtypEJ
# DATA WmWxrZwGWXjBflvw4uQVGw5pA5iEPdALjoL8sggztx2Ku/u9V7rr8Wq1Fg0pYf2mWL7MWpVlDSRqPCI6rwboX4R0fCQylTPOgaUW
# DATA z++u2hStzMmi8E9NLDltdoouxPxqzQZc90RfNF3kVz0+IxrVFGfHT4Hoa2fojGbF2euE3Ss5tT3GtDl+lMHNNj6bYO2Y7TkNnJSy
# DATA S6R7oYdTmSjACT6/QksEyDpbWuSu/OYvY7aM+OV31aAaZc2TKtm2lCuErXySM5hbIOpCw1pkNmq1qEmtFq7DVktahHOc9PbAYkTT
# DATA jF/bB7X1pXcgacL9Ssn8fndz1U40z9f5T5kLqJQkFcv1FpzETo2uJe3/wrL31MTOnywurJ+Ct9XhItZiXDlRwwIwQeD5stt7kuP/
# DATA 6UL1Oml6NahhocSYgebBUTihjOg+2nO2VAMtOv+X0vmfX/7k/NPzP5x/Cf9+Vnr50cuP4cJz+Pni5X87/7SE119+DI+df3X++/PP
# DATA z794+euX/x0exfv/VDr/HO88p5e/OH9RK53/b3jmORT34uXH+Pbz899j+S8/cp4r4f+x4hfnn5w/hye/fPlLrPwf4ZHPzr8ogYN0
# DATA Fa5+BWVhTc/fxHb99OUvsCC4/gl8/zX8eg4t8Br8nBoM5Z//8fxP9DIVUPNP2azDnZsH0JX11ttzS8syIL+Bsr6CRn0Kfz/H0gr1
# DATA Wyr9M738GTzPlZbs4l7+ikbk3Y2N1fWqGZdKCR7/inrxUyjyS/n+K7jOr30EFf46PHrPcfRK9kB5w/Hyl6oDf4afH8FTOEX/CgPH
# DATA j2FjP9fNd8bs5S9TY0Yu6623Yaxa9zG25x4ajJbem9tYpKH7PxmTRx2Edv8Bf6pp/xJHAC4i5T3H/rKVhTqHjaBLVidn7s7MQNP/
# DATA lypWjTj9fg4Nhx6nGqwMkqbh1FCPRL86/+3LX8LcMg2OQ5Ylah4NGg3mn6RVv6X+fgpfZ++Wvt+7l9kwEx8QaFfW0vktfPkjtvOn
# DATA 8NyLCt2l6r9Awnyhfj+XYSQCrJdQv52Agps9jACt7PD4gLwBU40jCpWmOczif3AN0Cog1d8h8bgto8o+hdH8KVX8ETxMZcG8yatf
# DATA yHR98fJXSOl+AUSjf6ae/Or8j1DMZzQS7ZNh327lWTZTVmyQXKgMhwb54fzfoGScpufAJV6kGEdgpchk/pEoEFfiz3OWNXz959L5
# DATA H2BOfkK0/QXNxOfw1JdAPi/Of0d3uO5fIzuDsj6n6VVUBlztl1AkNAHvwj0gyo9ruGn83dXnL+8zPAAZ6PTV1gGWx5m7t2/TX/h4
# DATA f2/evD17V12T62/M3rz7d6WZr2MATlD1BlX+B51/CLSehxgqDsXulsRJCaVwyStrjN+sW+w+BjhJscQpRy8Ok6Cg7d4hnWeVNlj9
# DATA 5oJYl6eu4flJfe8nUxRHhNacg97DklzGw4V6ZKALMyKlvnKqvwILPcbzxRQXKNKxKpDP0hXHsNXii+AcSScaUXLDUeAoSQ7K1/Fg
# DATA UCGQUwnL3QXsWDy3CZNuRCCJfIo8EnjdT4gfKl64uggHAeS8wHNfvPxH4bbIqoVXijyGwgJtHF/hg7AzssjmyHAviNlCFR9jUfDU
# DATA 57S1P498ZHpL4IbOg2eO9AT9ELEvmMgRU6M1sEtwWGsfD7E3YCzAi2xx1KjWdyy3F8IRZ7sARGPnZZHzRiiApF1jjCvlzGgoEPww
# DATA waFiH5IMCZyHuVXh5EH21CXgIaj8Adn7Sr0p9hZ4G33Teo84QogOq1aRsahroGALMZ/Oc86rbow9OrHtEF4i7MzHHDVJvyEAfHuw
# DATA PRONVNHygYUEHyQS2aKVfAkiRYmEORQeUZwW8RFkDzovvHj5MyQGFDA/oVeAStJ5po8tJAnsVRoCYHbm5u3SdfozssH/nqY9EQ2E
# DATA gnXjUQRRjYe+VZXYSZLcC1u0BJnj5yhclu737ulUf2ugMSBPKIj28dkRTj2YPNA9Bp3D0YUWVIaMWatQjNH2gTRU0wTQYkKHOaZv
# DATA 6MUJV1k18fAUFf6xnmjnKgezCB+IntyZ+TYZ44766OeA38g3Axxn8Me37t4mBxtiFLpa1asVKGV9fVlFmyTgBYQZqwjTtJcQJgH6
# DATA Cg0FN/9NWCaoJoKJPPpxd9BXWQ04uESe5xWrE1Y9BDtMN2F8A3vZRMoRcmRPcO3AL7P43L4UDDa2UXlSnDJIRigx/h7ZIlKRJ5v/
# DATA DtcC0haf6J7nu25eRvmaD+A40CoP7BVlhwuZMSNbiHNPBe269p7LnKuLz9MYc+WegfEchBI+nzPxqPsJ7lLWiAI3gCvP6Qj0PHU2
# DATA KcApv5ZWSEIpliWSAyYBFB/QIOjID/Kbt8gfKwPXayWcJwXDAE6YfYiUW1ufowW7OL+wPvcmbFCSIucQXQTpLrj/nRz0CDPHYlfH
# DATA Jw8h9BQRjVNEALeAjTn0EOI3wswCJR2r1+GWoqfjNqY6YfNvktRVmYpfGodjq3HfaHiV5K7K36R0EWbfwO0ApuErkH0+JmHnY6Ub
# DATA I4VdSOh5+VPlh4nm2uBAmdVClvUOewl4YwVRRijIlFOpjKCsGj2Gkwzq6xbgKPcBXrlMFarkYA1ODjbbxNSTijBqR/3HZUUbtZPh
# DATA DrjawS9oxeFxeQTvInnv8xLp3T7jUZAjfkjww7P6L/C0/iWrN5+D7gdVEqCvcLMgBfZAHURyfDpa4LIsX1myl9lWJxPjZDq7aMpS
# DATA GCJeUMd0hGUkGg/JergwgtP5/+ShI5Hpd9SoxJO9iKNo2csSsrSqBwb4I6DhL0gr8lmUanrAJzjkBWy9kPIDxjFDui5HmCMLosJ6
# DATA 4LPePWT7Ue8RJuzEnyKgHHRMPirb/YNKsawnnIdS1TqNtx3Yk7HyFJ//X1J2fUqb66eOoIcCoCvP2iKhP6bw+p/ocKNHleRES56F
# DATA DiqE9GNHPuNWp6OGA2YTFx8QBUgYoB/DmqdBYs7g9bk97B/2dqQuf+B0OY4tRMwfxauFrvlhp3mzZCEWUllJRtTcsQpkkyxWLull
# DATA h5Kmun3s9dOPQnMfJp8k9bxKhqQSnzKqICZFkgM6rBPUdx7jGm9Q9B27zhMMMVigGlENlFPVKDCbBJfcT2q7HeT8ZbuS6PHDiAxL
# DATA wNK77UM/axZeE8NlqmPWE7sHJ8m+FwaI9SWnRztl9Qz04ahftqK5+4n2yedJpyB3XpcYqXhgdYG4G0mMmXMlPFrD5oG3Une43wdb
# DATA JeMgeAh8dopyfsCJLlOZyK0TIV5JHwrv3vrW7cBt5Gel/1Sa6c+88UYej114sG63uQ68ALbyP2hjh3X0Q2669GBJM44S2QiUrYTY
# DATA AphLIg9zzFYl1RhpRVwNDaSYwlCzX2XWgTs9ePREW52jpAlezDeom5Z3hpqv7gFlpMYkGNptFd7RPnrdAeAPcOg9wAXAndbOQf+k
# DATA s3vQRpP+cY+t3hEBBvC8sReCfkgS/vC7ezt9fk3e0lOX8apKAcHt5IQTfiO6h5LkKNA4FAOtRBR2b6xitTxk1YSSn37aSrb9iNxR
# DATA YESRxcmPgfzQ+Tu4kBolnBiVXwJ0JEAc2nDLVATbBSg/2LhChl7af34rBpAv5UAHNFjV6rPnbMnERyIPGc6G+1N9FXiewiLFvxJJ
# DATA gykLKkOL1UfGAPdT2vCsxeDUL+xukhAih+1yaRiiW/sRBPCUd6OnH56h/fwReumzK0rFGX6V3aNGsIqUe1d4DTqbW1IbUVClpNhO
# DATA AUEwpIRzqRitYK7zI9ViBYBaiUEHkQUNWbuxDeiQ3zVXajZ4ZPPpzQomDqXSRosvWSpbXjSGp0PATIf8myMJkODWRjfo742IYiGI
# DATA 6lVH7DSxNNsHiUEHdfdcU3jqcfV1+lF7MA0acZMKeBouTztyYdZDlqyo8gRpLspV31AzdYMCQKIb8NqNKB0H4oaRWXmHfG2H1Tco
# DATA OWF1dHHtiecjVrrRIJZyA7kYUzcVGxdtbnVk4iTLick+a9hBMsotntcInuYGKtUPLAQq3aToC5CwyaPS3jnsVreYeJtbGvEUoYKk
# DATA wNG8xiNa4Drk8vAnPCd+TMzuTw6zkzaxWMCNTceXG402PZGr0R5jMWkeSNbn39MR9UVpbv7+olb3JmT0hs0MHNLggAiTyDqTJ92d
# DATA dUpq819O+ujfWEKdSYd8HUEtSrqZZL8L8bRyn/UnIAi2j3kXo46YGMntbaShbfhEVuTkNb54zb72Ol57/XVpoUUfnJxKGix/o3ha
# DATA 0cKNSAURuglSo63No94QZI0FKxJiresa0jaW1+0z8vbR3C7IMg2J+Kr2UUTsioddScKlpbbto/fbuFsEnyXe5DRGQnKgPRsYSABC
# DATA UrLfh+c277eTDxtgen1j+0iPfuMaMDoe0xvRtW1UEslGBfbcCQaIFk+h4VEDYw0KrCsYtPYB9mlrA0uCt1aO5tsgh3fag8b1Kvyv
# DATA NHOrMnunPjNTRz7ldH0NCAv2zR93OwsQSny63t1p3LqLT62iUj7Bw0BjCHsslb/Els0mj263c++0QY1P9MB6YxEIjZkoKqZQQIzC
# DATA kuBIlmNS6dlyhgY6oPgLxDdh9d5wX8dqDpQka/mqblmhHLZWGn6K3tDxZeVdnQJZONObEyaSCFSgjhrDr9RpO9fFcToK5Ia2xqVv
# DATA KplWgicbKrNy+kmH84PXaxJ4C5VWx+HQEs8dVQ+45cbsa7vaNWVdbtccfVe7RhqvthvJjW2yfWBT7srHp47TtFLVja7GdlUfr06L
# DATA hKyqrRNou6aEQShZTqHtmi1Chwv2wlNZ0LR7IqKmXf7E3WDyrjuJeXHc9KYNX3knDDkKC5ikBW3NLs41hlVMnxUzSEbWnSuJvgae
# DATA sd1jslQq/KKS2orpxI05vY92Dk4Q7byEnhlgSogSiJ4ENAI5kCS1dJb0rWh4oIJIZVnWrcF0VjMHe0qnbGN4zQgFsSx551lcl/Yz
# DATA brpM3ghkmBwQyrCyiQVdKwnz8CAJ5HMX+QX9lBiwzeoJyS7OXWxzCOMpKLOweeGrlz/j4+PLf2bHDDpgknEeD5iwM3spgNgNHarc
# DATA chrTjN+0b2FLmgXcyEd4d4fdq3HrTnlaO4qRibyv0fr+IwYsoQSuoiJjkQxeftTD44rFD0zKQYVA0oWUD3s1z2UfvBYtxxYYUXDD
# DATA vGH5NRIkn8k92uW2m56LbjeyXWLEYZFcbEBPUDEOFfB/MbdjxC52pGGlUst2upz9j+iieLL7uLV30oa8I6/OCzDf/2/25p27N13/
# DATA v9mZW7MzV/5/X5P/30YXbdvtQe8AAR8SNLRg3lDBIdp8+32QYimbrmxHFda/Q84PSjqLlogBJ5g+zXMB3N05Gh6M4e+X7EMWCP0C
# DATA x8uM5wEovxG7SCm4yGGHI7xG+M2x21/YOw42f89R7vadfK8LiGdsQCg+WAgkshH21+X51twyuczPWwrfkX52a+zRaO1j6CP2e7Zq
# DATA ghHtV3YExAtlc6NwDPj3n/AivALT+mYpwE93Qeh6jDhVoFgFHxmKJ4AolWikDx+MWcvaDlU+EAVBuN8jM6U1yKtku3HQtVykX7Fe
# DATA 45u1x21g0Gqw79yeKQKoyW8OUVl9hC2KsxMKBCqZnUnB7FuN3+CnIKevi1ZnCvuwBxFqcVYteeY015DGp0yjYFJ2nEztdJo+8vXT
# DATA aIol6+vHpENHcvhCBwgBmRgL9wUsebDNBC15aFRj87ddPvW4mLXvb8vYN+hCxP+wpdhpGYatIioy8HCs4CIDiQasxqAbEpVLSvVb
# DATA xbFWJaAEBAGTw0amgib1IuHDGlWWoTyu91Jo73PHD6MgBUr9hdwrDtuDD0mzzi8x6guDZUSiedwgtDwY7io5eP2o/xAWOHQasfmO
# DATA +4/hpQPIx43Dd9D7sKsUlXAWgzSZkK4Mtz06WPqaRxjFi6sdhRPg1FWyVGQ0UbQIvd0bmgGjpnSI2B6tKrQVYiXMUwGowJSVdbi/
# DATA SH4UDZXeg0cw5rRWoBDL0hu6JdqaQwSVk1GBQq6VJGcu7IVtSHJuaRlXQaffmD5JBtMPe0fTg8NSdbeUaoZTTZaKjhChqid4ALLU
# DATA dJa2kjzirQUVcQp1IHs86iuVWOopbnLEa6lGec6deeJWYtoIEppUrcqfR7YyDvKtC3GOYAUklHc7aoOslDhoGZomYQhdGD44h8uv
# DATA x/u9nf0Gy0w1+lFRUpmdOAxeZ2RByj7F0pBspVQa3FTfEITR3dMZJ3j3MTxENUDSwd3HrpkBLqR2cCnQ3erFobnBY018TiHlNNP+
# DATA eHSjRq58CW4HnIjkJMG84jzkjoUip15pZ06JgfJCvO3fQyKVOD59JdHIvxcfKeBpbyrp2QrH+zPHAp9/KWOobCF6eOVCFcbIeQSI
# DATA 0n8ILrkzoQoTDYl+akS3JMLR49rKUfoT6haLlvoiOm76gcU8FtrxI90RMOW0B4ct5L/oQSGkSkTn7oFxaBMUyGpYjCXStAW2viB2
# DATA qbD+OeAxqnyVSg5lC9S5oQpDCcE1gHBFOQ44mEJJHSDqKvnxoqoCMNLFAd9iGR0f8nYH8pcIwFK1SrsxtY15exUMNlWmuQbhQhpG
# DATA B/doh8G0IqBaHJ425nYgGw9kVkPbxSxqy3jhmGzkilM142DqDLXSrBdwIqw3Rq2flGxjaTSpsXDuO4Txegz4kgI2L8FjoN+1NJfh
# DATA xritt02qOVyi4CrOInmzbMktXLyQfwKL9wWGv37i0vb5p2+W2D+JfJo/UxbYTBGG+IHcUBe/wiLQTIpO0eQB6YDR6pVRjt3xsrck
# DATA wQ6jNYAIddqm88ox2goikQXfFVqK8AwBB+yGbhHA0gLM9cLiWiHwLymGu5TU5OfWbL2psajUtfpsE9WuiLIP+nHSI9r3bZapShWW
# DATA ycFiUgwgpbhm81Gir3F6ew7+SR+R09uvA5bxz7WWP0658UXTMO2egI4+BGCXAExY/1yGjvAEYXIkJ0j4tdKaX1uc2yg94x9rC++v
# DATA qe8PVt5eWV5eed+RVBi9H8TGwckxQuEofJLdAZ5ePMdWwsr3wE+WHmzY2Cf5WChpPBSVBsC80Vp654GvtAWd98M+iEdLqqXlOB+S
# DATA ZaxWhRFarFERw/foYylOkzVmqACD0yZcLOM/FbmCwCoAVZ6jmU7JggaQ7OIWhtRg5oDFRFqIIQEH/qNw1jez+d9XhIbw8mcUccO8
# DATA MqyNilyzh72cLMPHePaMHLCbsMnBrlUbHWzbBQXz/oLUar/M1KEFOqgkiugvzcbAiWqq4BkFroivyASQq/+fnblz9/YtX///xsxV
# DATA /P/X8nntG/rgjRnIj0/BYHx0awr0+MuSuh0zATGVKCe1Gq4TSfXOadwpwwHBwWFeA7AW7O2TRKil5sKGgf12ggYB/fOwvcOWAgR+
# DATA IT0Gbjl8E/W+iMyyhjHByfBdYI0HlwEvACKk/o6uVkOuNtv4gDzDsTZQZeClAHXVBtw6Vac0toK3ceOY0g1g3mPVYhweCJs4eEcw
# DATA z6c4OzkZ1MVe3yJXf5DkrBwJU/PLS3hiojk/wAlmlYuSMKIpQNjaAEFscQ2xtjbWVpbpcVcMQWUq4ORHU+uLa+8tzS+6ZzABqSOK
# DATA 0WrEqc0HSxuttZWVDSPbhJzFplY31zCFByYizSiz+mgWat4AOLB1CpEiLYZkd+kA6jQpcihSipNMCgwtZ72IJLXnqbyAzhzgLZck
# DATA Alrb21V3doCcj+CFeOr+3A9ayyvvtO59sEFVWmHzWm3LKaQG/T0Y60Sy4wzUTANBIYYiodmD3uaRCY+BVbGK4ZPJPmgiT0hzB+Nw
# DATA zM8kFcnuoeRSJUYndExuPy4JGapIcFxjfH5jimugUhPA7cpyQZRRfOR2E2w4eVTJwwWXj0bMlhmfFrWJlU5QtDPiwgH1qSzmqhFK
# DATA /2AeylLYWOVB9ggJhJaJhlJoTExSH8mhxbPOOPJ4xAT9bko03yS6SWf3eWcNUNNcsdvrMOdIUfNKKgXVLy/nJoR9okUEI0Dxn3Lg
# DATA /K2KcUbYWA1E8kHk8wf94dtIDl40mVXA04hGifxzOLMG/SV1arczhxjf0CI8URMlIZI6gaQLlEtiQcnDOnnU65MuTlWwJaU3NXoB
# DATA vgTMApZUl9LQIA8CQk2UNgSBA9mrCQgWzYfGFwoX3mOQLxONVMBzWkMD8pMy1YQRtM5V1ag43fstqxfNLfUguj5BPo0ymANwKqp+
# DATA X8zINONUkTXmLNyWhoyo+1oDSuUXaRnTHKJTGoYobD+ZmaluP5nd3X7yxi58+fZuU1Km0bMxnEFvzjSn3E7IxGC7y4GrN0pbT6O2
# DATA mUcqCWH0mYnwg/Cb/p41460qgHj4dUgWwjnOMg8FTYUy91FOQ3kn5NPKpfjcjf276h7DSfMC1zGenktpasOpXoPrZfQC9XietVDd
# DATA E4Y+U9geVsqbKs5uY3ilE9nCdY+KvfWktRcAWifRVmbAjvcJJl28P+WRSAYYd3lO0K0b4rLeNFdNWbkx2wD6hueyeNlkoWtQXeJn
# DATA jiUdgVp+uElLkc6i9P33EKuVmTpwbvM2ndbVZR63LRq3ejOYptEMAbmjlGW5JyeHZV3oFhXYzC0bmEN5JI+I06lGyTlDN6JRmqkH
# DATA XT78uZJMYAdkUkTLi/aZA00fGP9OwQ0ZI+ramJuhdG2mJGAD12q+/0E+yVpegalUtiCqWqRsNo8UgaqNZAnHCvM2EVnfKM2qG/Mw
# DATA 9Mh3wBxe5nENZfAg0l0fUkYN51lJXCfkTwdsqsJP69QFhTDVMzszE3iHCYAbd52embZr8ZuUWNuitWTMZU6/oZhlPcxCvUIhhuA4
# DATA wRQnNFvwkkOVZase0JmDhMcVsTz0GIkw2BLavuJUDzAi/BAbsqaoy6pXXbK3+/SWcgbsfOcASMGRhywnS6UsBmJhxq8QPsCjU5i+
# DATA eDrInos5UzFVUSAjp+IqlPIinROyaHTl0hE53msELyjOlFIgGdt46ddEBrTTzejw+91OWL36/trKg+UPlE7VUbYu/mB+OVfZmkIo
# DATA 0KIY8sl0lsy6z1j18xiUi43HU4ITfeZPlZm8GsMVqbBLfdlJMMp+v+YOB48HAAfUM04C3SxUBBgRCEeGzDe7Hd8PyuJSRrW625G4
# DATA /jRdtoi6y3wAkrMVxnkMTRCoHI5Y2oHAb5QROK/ecLBLO3j0+gfV1w+rr3c2Xn+3/vr9+uvr/xCxa19t75D3eBIjmuSVwOcQTJmF
# DATA v7gq9pKIdERtdDLcrX4Lo1Gx5+BUIW4eSgaRNinPo3S3BI1JKK1rrU+XaApR5dzq6uKDBZ8UMx2s9HCjRpVbWvcd4DPGPxIIarYN
# DATA KVxxrZzGPFras4NvxkVLhhM4hkki4h4emfIpzGJinHdOoVulWJlaFplDTIOTyQmFAX69IyULBG85fFb4Vf7Q2OIsj5BSmli9I3c3
# DATA Y/G5JM7unMNRo7L5YO49GIa5e8uLUSYLVm1JT80o09fagr0KFN2b3w8I076Yo+FAwYpQ0JM7yxBl0xYIJPIbRMwMfi7gN+g5odTW
# DATA W0vra4vvlFUhCmsjM4qlwCiaE8DJ0U6bDxp2+QL14Si2XKMctz7pdj9UAk3q/ar7vtdFVE81VDl42ii7TwdoNNOAk99jDgamFzWG
# DATA g+q3XRK2B/5FY/KQnN7KD4lnb93kA4t+YquOjw1AauvIIygA80Po+i3lCHhYNqvPaQ046clJBgcZs82CHqGKH2TUiGhQal4XUPrS
# DATA 9xc/oFsRe56bcX4IeeyOjjIKurcIVs/CRSF6AbcJt3wC9DClo/KNbrKnBcgF3zF31TWPXmWgoi1AXZ+b31hcKFltaNIeDE9sSbmI
# DATA 7RSL+gKOP8CjEoNp5ax5uasAodLnWMegxafXLc5joo7f4yoA9PHJzr0MKjhVI2furGjOKHlZ1c9Aqj0RczgLocVT1SV16EetMlZF
# DATA uRPVzdreQf9hObqulBpb9bu3UV9ED+mngjUDAEn67Vs3DXQYV4nip1Seo00gEBdXlUDvpFidZWald/jIY4nxtK0H+J013uhGwmYN
# DATA KmLLer0Zx5d+UMaxMHuQJY33unlDEtyQQgmTJ9qeLrJFZe06mftVzjYk+ByAunDSnQoEulgprLP5f0H2aZ+OGC2VaLOGzBnPRcDt
# DATA fridXC+/Ve8+QePYdnIjfqsskDCtpoUe07wew4MNfLh2Pf6mm7UajTW1+3E9rPMxnJW5zzOkE8Ba6DwjvvJMpLxnJjDyGWIsvQUh
# DATA oM9wy0QlGcYsP0sg+fKzTkLQAdgZwI6kmpcyRlktMX74ZtPyeKMU3dvXtqMoDr4KDUeFCJUA2vVG6XY9M0DJ46n8jr+mUoJkasFw
# DATA MYQi0kdtRvkpt5/Qn+gb3hLuHuALzAZoA/KafkaYkQ24WlFIL3yit9Yi7zf4R/vUc10VaxNqqhgU2caVCr/8Vu8wLgM00T4s8R+T
# DATA KhEIZaveaDJxPQQC6A6ewUT2dmKkse11xKQZRNuzVtn2purXEEkdUNjWNeBZb20/dIgTrq8vgvpg49nq3Pr6+ytrC88o3csz2TZb
# DATA b8G++QweWFh8sLE0t/wMkrjwtbnNjXdX1pb+YQ7TIsV+oVKZ7ky89UMAdDlq3oii8TowWqjY2k6215vX34JaR4kyz74ZR5VM4SCv
# DATA GdsPu6ffszppQ0Bl/X4YuTSQV34ZYXng9ab8hTJuAM7UdUg5g0OXTH+33rxR528ARpUaw+/mt/7J7MPtra2Z6lvN61ul6jT8+93q
# DATA f1XWotR7CtILkJ7A6xcDrAmYR/+C9URPooLUvojxEcMI5TZgUuZtWky3bpbYx9G5AQokSBmfJ7JqgW5BjoslydmZcNR3G5TahORe
# DATA g8iarlbYOqo71lSi5whjtZNbRQ1h+EQedLXU6uQHR2H1lTP3Dlk3jG8g5IhqLF5S38/kcHuAiL3DlnZEaYmfStlY4NfYCA56+SF6
# DATA H5eW6RXCoK9gOyFwA9gaNhi9J9hJAH62hww8D3Bue5bpHfI69+SobKI9WeQBH9cHc/OYcmptEZwcljZW1j7gvMDDIaj/pzXqTVU3
# DATA 17efZWKjAZ1Pe7+RNnVzihnF1xaXF+fWF3W0pzLridNK2SieIpWICXa62h5IJScP0aV2mmqcfmoqPptWnkHTPBdvabeOFrluNJ76
# DATA XvpnlhM845QljacR+L7DPoRqEXTgwIAUxEd9dNSR6m+QRFvBzO1QbnVeDIR1FMghGzBciwIxutEmUGF1bk/yYpspsM8RkByb3rQc
# DATA P8V7p6ydPKyUGSiEge4dsm0n3dQJVK6zTASh7+JJgkdMPde4/cHjaBU3T0w0gTTyLpoJFmwTlbUN69y6iHo5CcXAUqA+UjGC6tHe
# DATA I6WWoeSyVys8IVu/+Ip4ZP5ouwM8Xf2DfLK950VrDtw6O4P2LtpaIMAPy6PUmqmHQGetU1M7T07SccnrgH1BL3Qn7EuuCUNST7J4
# DATA U8+YCVsgCo+KMyiw5dLf+C0YHrvkEZ14b3FtHaQGrXwb0Ll7eAKsG/Q+x4ioKuUp0HPM5GVQkgA2Dl9COp29/cbtb926e/sNtmTg
# DATA VdiJqMhJ2iJjx026UQINVAzroHwb1E4HpOXDck3YrONOU8+12ISPXUGfbtKEDzIAhUXjJwHCtJwRO/eOs4oJV1qh6hYaBjBhbmiq
# DATA EvnfWr0OIn+YaIovXrsuGXAqQ4ZVPCnGolRUShM/39xcWpBXSbygrwVX1t9vLq5vZLcL4GhPjm03lJaKmAcHyUT9kiS3Ggq4PsL7
# DATA TRwgAk5gUxbuNvx2TWTQ5zzdU3GF+OaD9bm3IRXl3Ma7kdOiYnZN9XDKqpn26jNjpinJDJYFzcrXSHvso2GZ57MBsSwi0UVVSE3l
# DATA WzKtivT3rZmmp/TjYFEyy9npwfUbMfN1sHa1+ChFYnUI4ws9ncHtijExGT7L1idpRY3TNyuEAvUQrsr1h6bWBh4hdhHh8+nd22dK
# DATA 0yAahnSXlCKAYHI5D5AFICtshJ9Gveutm7lEdH9pfX3pwTtqAGRXRi0FYr6CM3UNIBSlOA3/C0mw2Ou2otyva8l+GyQPksY6vT0U
# DATA /eKA71g23QOOlyhd61z9mYfirQpCmirbCzdO5TGQGbKkvsRGEBQXY40MvqUAB9E9kEK1zcyh8wqhjokjO3ASwQQsR48gsAtA+aHp
# DATA W46LoPaO3KLXWRVF3zB5E5fY2w0qV8rWEqAnhTlzHie8oGQkAk0k16+UAzaymKKlawVK2o1bNVZt5HXQi8/WbzbjpqXp0csQZg90
# DATA pCgRg3+4DfHIgHDCbGID+FhPVynu1S2ME4D7yKrOpkLeC7aXAW4VW6ohzVD0pkPvUlXr/srmgw2s+O3lpfmNQDI0Kd4z3NHsKb2X
# DATA qjVE6e7WohCBrQrUkJDe3faS1vkpshKoZ7yIK0h8+uosl6JPO7kIwqz0OgRHIE6WdTLnjpv3SaZOEoarQsCHCIdWfp6lAV8RcLfb
# DATA aclGShtD5+TwOCkre3SciWohAdvlEZivqCSAIz4SNuYqLpWZv5DeQLl1KnQLHwvXA6RIA94mPVRM2Bi3OgBGgl9K1Xtkere6xtEV
# DATA oX6RIwhHxNJL9ujgLdJxpBqF4B1YNdhlxDNh+0iuESytC8dbHOsiRLom8mK6JAEbFQk+96c2lTrSYAukoTIqjB9hiSD5r2sMDVAl
# DATA go8bfJHWjF3SgEcqswR1KCCAFJBgUSc/PBWB0ZJcLA0QAuAi5tkBcqxTnfcUeCFtam8qusOYTlB9DRE7hrfVLmgW2FdI64AyRUyd
# DATA eCB748xJQ+CImko2vZCAqbA1ua4AozJxGUZ6tMFecwUzdU1GHPaBri035olr0jDQVX6n4QpAYA2Y+fZdjVm+b2wKohtlHGNIPVEh
# DATA lyz8F9zzo2b8FyQ3qZQNaRlJ+2iSRqquY7JboMHsDVstaMLBLtuW7YhluFjLJjv9iDnimDfsc46ujkQuqivtCG+dI+wy/X3PKgyA
# DATA +KXdKdWEMyx55cm7XnyCCVlnfWkn3WYyaDf8VvsWd8kn73m791Rol0DPohCAXtoc4SSG/5K2m/NTwFpVa8LwEw7hPVjZaC09gIP4
# DATA MnqDmaqVmohL3orkdwCmI/WEGRZ06BKCUWpKdAOwz8Oj48U07hw604cyTqkDJg0sU07KByA3RuwSPJ2UfaCkpkXpb/2QLRiSKAeU
# DATA OK3fOJZgoAxFXKQPezdvY/oRfLyY61ZY3eEPauZqAwUmVEX9o6nxw1zCgy9D8aonwGtY/iwIHTtuiHqRWr6Ihq7JlyW91A2Qpxc5
# DATA WzugxBFWsbHjd40JcdixAIvwHJl8Jw/8IFhcsbnBordAXKeQrvAMySxBmW4cEIU5wpiddOkApgIe+YBnxR+BSlS/awcSzKDi8Y2b
# DATA MxlxKviOxL1RjQ0VPym+GA2gUADKWNtc3XA4k24y9QxKYdhxkKDquh2IFG4nFrAJD7piJzWQ7upzB9nD9lA1E3kA46MDJMNN0wFT
# DATA jnHxWIJTeM7PrO0qHV4tTBTspUdp7kk6YyIAQvZgEwIqjNs7jIkT5DDqJulMLcaZFcyVJ9etLqCDwL3N9Q9S/p+noUAq9h5Od7OG
# DATA iJcQvX8E7p32CuR+x6HJCJWyQH+yXDqzO2K5OrNPJ/so24u+xc6GPB3MmTUt6U1u3J3NhKrq4GJ1vlAoS9aRA2T2vQHYJAvs7dkc
# DATA nhhOkFNB10gJYY8/dxQkiv7jFsSMEW6ZA7WU6giGEKp2ErvACpm0wNAMxXXY5kXEOrIfqxBU1bq/9M4auZhQd5bWHJ6QuQbwZ8YK
# DATA 4FuvlP7Fm7zwzjl68VjqwFAMd0Z8TnrvbeTsvcGXDcukjVv/zPbqGlvk8BiEqn90xybYsNwCvF3rOzm71ljzX3zH0I5svvzFGwUG
# DATA 1HGYvZmHus16rMmtG2Hb6OvMqNixiNaY+Ho3d00GIra9/BqZFJuhSmEsxlykQtGpVQnmDcEALQBDG5pjz5Gyw1pIeE+DGBrVFheo
# DATA bwj60v32E1SCIQ3gA756jl66h8ofUspl1icgdbirGLGvItIpZsrqDqR+vNDrRIrRwiUUHfR+4miXHEePELGVJ8SqcghvhGAGx8W1
# DATA jZaOIBJ5qZEOdZoKu3vqnaWgqB54EBwC5eRTbT69dfdsWx4MRXWNQcIZS9zpsBdoooKhEKDWFRZwkh1ZYUIB4dJPhGOx5ok3MW9T
# DATA jusjDpjpbazI2ZGN/ikQA9SPCNPLEkGdy+ge6KmlVExbuSCVxn6BLdDWSfQTSSSjmSVH5xESign4s9YL5rYRN8RiCyJN3W67kKWE
# DATA WcCWPgY1BdUJfscBgSQzwpAWjVq7DXv4zM6l4b6tKbREjTh87Ltk0VWPvpFf1RiYtjRDcsilSLwXknwv/RxxIfEttHloMewiPJkd
# DATA owIRrjptPAO2boGLrOlbOv0q77hKVUm4NugTGjVzZpP8IaRgnsuscmlN2soF/b0Z3gk92eg6J30JywSn6FCAAwQRaw3rzYXF9x5s
# DATA Li/THZQL1PrjfFP6Z0iEeGN2ZiYsg+cs6/mV+6vLixu087tLuxg9GGgZJU+YTOljxlFNJuH0dm0mGCYnCZBnmIDRQ6TC5eG7EkEm
# DATA Eqxova+sLsp6DwocwpksUI9mAA+owBpzrC0nKX1mrlo9jP0TOGhlgIyQbvDujJ+4hvIBtFi7Kf1kdb27ftLA6ymdu4hTbiHu0LQp
# DATA qWFjhLG3lwg6untYwSY0zUq6E1sZkwicJ6h0wxrTBIf4PB0Qg0p8KjAAPeAdDC1EOLOHg/7jBJMTi9YCoWeQAobdg9NamFtmqUMy
# DATA D/zZNwtZWbIFN4c8ApYYGC5r6uu5biTOKhLYevFOKaBFRm2+WjYNi1Dj/Dqpy2RFdHendB6nk8FAIg/xHWMWHDNENM4qNqhLvn5d
# DATA cl5G7UfQeXJzqOuXxLVcnGt0k4zbjTyYPshqXDN4yAdhs2QsHpQz2+y3o849mGzKD5VjA/NyitrYzkyJHMHQDNHd3VBQLl2nOFGB
# DATA O2BXaeVo7dtwBQeUAMsraRByBzDHB8nBAb0RkFuCoruPsG3a6eFsQ21lwpTCsWHhwrr/4F6cqxULCuwqDxlWDKLW0kqGlskdv9zd
# DATA zRlmh+oCjUqfbmQun5DPAJVVKV1vhQNcTVVjt1jqX6bzpbOhaS298nVIn735Totc+SvWSdzEUpCjSSXzaD651jlD7TKKvYYN2aN0
# DATA uY6G4kL6zAkt7XkNzGzcKHTBiTqgHZt41tGdR822z7CLVYXuEw8W319c8yoCzFJA3lOYuiRo/AgcWDHdMvDj5GQXMhr1yLEL4/pU
# DATA jCKGaKHWAUcFTFgl8PIiUJtUKLoN1GVzPEFX0HiUCmahXpyHCbE7MF1b6AJloVzG9SpdkdKbmSHgF0f2ykf4KnhmyCg3R+muPV/5
# DATA wBRSpCvXV6Nt9/1ZhfWE+zSRIj5TEvl61O9Zqu6USj7sAFPJVMOP1Nl/Pap5Wyv/l6KCLyTjXqZCfoTzEgacOw+NpYbPJeDLUr5b
# DATA evdJNO6+3jprR7+w31khbPIcnXXvaLcf0sxLWGkeXLiJRGIEoMJlJPtj6rnxvm1CCGnXR5BcfCmKc2qFaM9Hk/AlK85bYRu9pdZk
# DATA KturF1THkabJqNhlyLodZr6iVqfWuLsSuYEh6TeskQ7v3xyl5meNtkAEwKdf4nEcLmqeEEHseyv3nH3SxiGgIGbwQH17pfU2LHAp
# DATA Dyk7zownCRQAoCRrH9glEGF7DlzeNPGejpNkcjhMjXX+d9enm4PBIj7TcztXxPlvTOIezu3zCaTmwrxcH+FPx4Mh41ykUgI2cmAm
# DATA CimeWbkNAgC2r6rC0j1duS68SRGFDYwqLBLyM1JjTbQs6mr6Htprv52lqjYgA8aUSPST8TR5pncMTMAW8wK9QMJISNodml8PF47m
# DATA OVa07l57TyWmMdP0VH89q0tim6eqwDMd4gGvyL3wAj7bPrqmQwCy2xHKKm1tTKkOgdeLPgoF643HcvVRCxMPSKBjWfggGqcpYx3L
# DATA JjieOQ72QgV6cgyr/EbDzN6Ejk42SEOgdmJTqSgbFAr0nVEno4mrf610j7XKWB+n2CVc/EOAhIfjFmVcakMKGMSNP+YsMSbPUm1q
# DATA pHZW07MMaCNMV0pFo55SZKCFXSoumw2+Iu78L4YZOznWMKtcHXN1Yp45SK8LORR5J1Wt5nQwxfiuOcEAtNe+HEl467KsmArgMcyN
# DATA bePg18WWM+nZX664hMLTPhZBCzYHmMLX789tzL8bXWSWJbESTvK/QVq9VLbUP1KmVEyn93NOIRiNmNSRx7UiJs9Rop5nds0X8sJF
# DATA Z+p8MrOdpJ1+8lMRxSOL97PnePkfrDQ6vsPm6HQ6+f4FYcuAm2gEQ+LsHEXBVp9liMsTGHZytVGv1Aj+GqGkydGDMWQwiLBEGvZO
# DATA 6eEpx5geA/zbsFZahUHAQOLSKilapo+6QzxkB0oVZQNGp/YrdL6BOiCe9RjzmmlFZ6fX3jvqQ0zMDqowh33eX3ZUWvSJTPYZ9viW
# DATA DWFfXA1qLYeRpq+JeVGK/Nm3WWpmHA6zKRUKr8/gaV9mMjaVtGzqMuk5RcukuOZJoQD89Q/WNxbvQyzw/PcxY4rybIKD4OrmRpTX
# DATA 02DeVGsNzNPOs+ouA1A205Oekf6NO3k10fiPythqbVMqYauceoMKq4nUezJwfsCblwh9Mv+QQhIUHqeU4v2wl8Ag7LngPymVUubT
# DATA OgfMUe/JOuEvlu0cl7WNfU6JuHe/92QJ9A3OTXqJeBW/qtIDEDBAa0ivJrZyBrWBaO2RFee7uMBucMTR4OAj2OnIek9OQOfMkSD6
# DATA xTjwDqK3yOm0fCdlkwyUreGjoO1lirmXtvCQSP7QcjitaGznHWB2CGgxCRQjqs6UedVZhIxIAIknVSwZLIEKYYh5bz3sd05dXA16
# DATA SJ84A/YIAC9pKVzBMj6V9RCDKQJqCkNoVhEQQ2XEVICKASVloAAHYrFCEIuEthAVrXq5e7Q3VBI3GrOw376/Kb1u3k5CvX9MhmkW
# DATA MagMZ8j3afKy6M8OjM8nKhsOwIhnjNtQBHk+ZIomWAEUTQFbuCVoAdQa6a3gI9igxAyRAP/cI0BiOvlQDXG2ZZf2PaK82zO3UMBS
# DATA 5q3o7ZW1e0sLACgcnRVQ8arThcpGij6a7wBWAnsV4R1WM2O+WJYjonx7uGnYTcQ043ETX7hwiGyB+jkdQYKCD6SYRSU3h/ZPZ/rZ
# DATA 5rVGa7GxaLbCemU2L7ele93Mhip0xoz28JtNBe80nY8LzviJeDq8+eoiyLLHlKon9HP+NjP5MDLBSTTv+K3hUPIL1u64I3MU7ES0
# DATA H4g8LtgyQCG5aNMOiCNrCrOYUAsTOKY591Yzl8SkPMaW1mGeDm/bGLSPkl3A313EzY1jBUX9Jm8DZYAODphjb2hUczOgK+3hwVw/
# DATA QypLFyT30ohZcD4tBESePdp3CPbTa0uc645hibBYskKEo/EZCl7oN9AFgvBOKC5ecMnWwAOD1AtnX/eSDREmtfSCxEmLb7q9w/GU
# DATA f5tUCXBAf0NEiTMWwHAwoWGvgjYNp5b4f2zQlmpLk8VoJ1ZIXTLtahYn+5sT7Q2ZRM5i4RV5/zWQt6vG/ZoI26bplG3mMug4W6Z2
# DATA Dge3ncMBmu7eBlTNBf9w8ErVok6Dvs0ePFoBhMvJ9i1lfc9t2Kfy1EimTxPokvx5tMai02+BPIjwcM4Z076PPCH8AKtVlGMOT1Pa
# DATA ax6f0oiA1isaqo9I2LoexgL0Xg5ZO/379LM8OmxZMAXXwXV+0aZyuzzHY5Q8bmzl01ApoNhFp6LUMIy5Tg/Vg8UqoOu7tmOCKKro
# DATA Tws8dTFZECVY7aE/vCTXRDpqtVCKabUilfV4kJAjB6w/+l6bG+ydIIzhKt3RmbbQQtoCGWin1YqtNzE/Wastr5SNiyM5b66SBlyA
# DATA hukXnM/6x8Np7bKpLDfBwuyddme/j8jGDQY5JvHQOE16yAYEk66CTmEoqgoJk55VoSXN3G6oOMjch1h5Hr+ZdR8iYsB+mn2fzGz5
# DATA VaA3aHYBpDbNuS/ovTlPCC6lNEKCWeVZ+oNPK/0ThqrSZtoFoHu2sc746JLr5Oa7+ATP4uA8y27m5FbCa1vDVmOuEKQVk1QBKqq5
# DATA obAmDmgqy7xBb7F5g77CgMk3mh35TjMh32nUFTp6uF6mIBtnEoH3/aok+Im+y0jLLxnV/EpS1OlAurkQrn7VhSqQFWGKJWxNU1Zc
# DATA I4dVNWz5hdlrLKdEgz9BF+lnr2PmJoRKz3ppv6h46u+uPlefq8/V5+pz9bn6XH2uPlefq8/V5+pz9bn6XH2uPlefq8/V5+pz9bn6
# DATA XH2uPlefq8/V5+pz9bn6XH2uPlefq8/VJ/T5fzcizwcAoA8A
# END_REMNACUST_HELPERS_V1
REMNACUST_INSTALLER_PAYLOAD_V1
if [[ $EUID == 0 ]]; then
    bash "$directory/installer.sh" "$@"
else
    sudo bash "$directory/installer.sh" "$@"
fi
