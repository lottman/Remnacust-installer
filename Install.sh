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
HELPER_BUNDLE_SHA256='b40502d8750fdbb5a7a66491b7c55ecafce10e73f25685d9910a60567e8e3778'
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
# DATA es0X7xIVNtqNdhPo+8773u//fSP73yjg/wb3f/dAOyva/6Db/d7+/7et//sp1ooIZr46dJFJwpuU/8XSQcl0uiSNo+6n4zHVSGN6
# DATA 8sMU7xG8r+4vX8+pvsVZNkvVl8ufJ3P1GS+6mSQj9TVJf/viwFfLRTLR9YGDDP0U+ms8ndvfuWQw5iec7O2f4a0XZQ6zivf8+Pjs
# DATA 4ASTMypfz77vnxy8PNrbf316Nvz84MWrg5PT4Retr6HZwdEzavN9Hz4N17XaO9r//PiEbjQnVy2eEMtGG9VPprU/5ZbDT18fPXtx
# DATA MDz9fA/Y7G7FvgWk8oONmvf88MXBKaajVIobvMJ5nqKq4jfbLVF0mpf95qgJ9uXFFWOx4TvakKXbIyfqU0GW6JaW7a1c+Lbl5QxU
# DATA 0HNXIJxbI6/XAVeeanWM0FLiKMHfHeuYJmRJaL7TcsUo0RMSA875bplS+Lv4yfCj9lhVat7LvZ8OT/a+xNLyPbeIBj3CBYdn7cKj
# DATA wsmyqIqLreoaYmXuKA4BjqpTEUMiQ/RcXXEy4stN6kTgukyd3FZidSrvyrZtyBFfaoAZ1eqyXHlfpPfwTaxuW97x1halq1CtKfWf
# DATA 6ic7m9bpB/x+3ti8sH+qfVz7pKJipPeecZD7C4R5CVS6OBPm6w/xhoRYXechiZoY9lnQ1ZHVyqY6REO5F+OEj4gtlnPYvFhjHEMr
# DATA GOGV0otYjyjJAR1Yz5Erx1RbXKeo5t1XfUCd3TTQqNKdjYru2llHhgHvpEn46Fhmv4K3/iKuR2k6qZpO4VdrJrpUNpAKbTpBJ0uE
# DATA XZvA+LFaRd6hIaY0VZlH1vwf+637FuOZvplPlmOcpos4M2eUhNdi0ZGZE2ajr3Vp78t5cpmqDF4se8htG/Es4uwdYMsP5hgfmtuZ
# DATA yiBUC0XiMJnJw/OdTTzVg/1fMEj4vKyEMoJVxYd2VhGKjGd7Z3t+RSoo2hsDH+7v7X9+4NtygDaI+r7VvqO9gP3Wao85Wf96Fr+d
# DATA 870hzix9uarIrAfOi0WWrpTDRECZhfeu9Uu5kNHoGDJWMAtBgXD5ES9nhpeHz6vMhvwfMj8S+lQQOzQqbxcgtEi5dt6UJamONiob
# DATA tfPWhWaLVBxKszud0HLPACBQoJtyMb1B8DYrwJ17HfwMw9XtXWXqJAeqeso0eJtMl9NdxeQNh3yw4GbxaPkq/j9nbNNpB6wYhjkp
# DATA y0mQUU0Hc8bfOnSO1MgDpHNY9woQX80PcmwWB1MzFl2Btys/0ymEqswE+mw5tEPCAbiCPH8EvFTrbJGm/gQzbVwqKco6fd0C18mo
# DATA ZoF1yQIOjz/A6Fvtfm/7MbiSjlbGlxlb59ywZ33cORYxiXviXYWtWLpDW4RNHav4mzBcRdfquKPrSuHVc/XWxYP76vUsX87nlI2q
# DATA dpSCu1L715ewDJ2aycW3l7XlUDnarRrNQdY3GpKFFl047lZ74Y4Z607JHqv0FD1Vladkv+HaksKtTxVySRR1tFO+IY3dD2ZRrrAV
# DATA Val5bqqcUgH4VM5K2lg5EnH1zAnRzQtYY/hpfvvnoOHX/lyUzj9njfNrUDlrcnT0EeLQwS4CRTVzVmSthUUuVqGRiCgjtUU2h94B
# DATA 5FziHfAwXWAPpnrMN4Vb5cy6cGNyUpU7ZlgwJzuXc4cLBVfT/5HvNEI6UAz7G8KBhfLMbsiXU3d4RwdkAlB1O5DCxEp4BB9j2lrH
# DATA RXErWLKIK8VLQhmwtbqUJZOyiY4cfIerv8MijE7P6+pMfFpHFzmjs+VygOddudkjl41J2uNqlR77DJDD4fU2vlOWhtxXVxUlkSZh
# DATA Vy4S9u30oiv+stVCkgLrFLlqBvFnblFUEKh5Gb+6nw+4DhfEk8MQ/CjlImq4DyqOiBFW89GuFjgaE/efZ17V9vhi8TWsx+l5lQXp
# DATA yy9tcUyt+chKbaXevNx/iZC79G4hd6VNeaWo9SSvrmac4n2lgDvrotM1xK+v21shG2Bf5jyHTP0eIjPFo/VLJcm3Kx3gJrJegU2g
# DATA fFF11lhqdXuDWk1p9FqxOIaUQjQwrKl/Zo50y0riHv34Y5m5gmEHx7hbXX59DtEF3Tl+JynTnF5Pi121aEWtda3YXlWB6yGoovVP
# DATA R3EUFbR+S6ku2I1yZrxgOxYr8N1jRNZBfwUbwbboxBjGQSNy8FX4nks0t877OxclBqFjBNI2WG/yOcqRGkaUC/mKzL+3rrjqeqGj
# DATA cFcifX6eyEl89tQ2Rr2OWEUyZF2Tq5WvS/YBOnAbn8F/8Pgy7ft09LPdJG18iut8eFzlvmullgOQVMFwUK6vouEgmvsjZN6BO818
# DATA RewpFVDOLNMsxDXMhk7JJHB4Pl2wW8l22AySDGwDyxQxTK4gVXEQqFh+rK6wQXlAuuLWQ1ztDOYA4uq2uIh5wRHBnZKI5O5LXQ78
# DATA DMxGqfSrX2xI6V7tZTRPlOhl7GGNkScVM05DVx75+uviz4/zQOA14yskKnisFE+6oHCxRriwUB6/JV89zYyb1Jiy1A0dN0Nt1u2K
# DATA VjVP51XF52rruLt+zWHz6qqm1edapZpFcVYmU8IAhJRdDe8hkZIuF/MlnRswhFl7gIb5HUW6N2sot1QGyAnHh0RB0as1G6d80IiA
# DATA OQuyQ/iluqrPYUOitzp/RAjVR4xY+LuOtlD3QRB0OvCn7FgOZvfTkuP7dRtBrnSx+LbmdPxblRgZWmVZnOdVxhtuYFK5saICQbXb
# DATA 1BW1RWiwoNBV23BRH7LPHnTdUS/f1Kqhl/yCPSZg/pAjUew5pIIo2LghU1euL+1iK74pIs6IKbyRl1F5ngB9v92h/yLXbjYvVDds
# DATA v9ADPAIVzC5j9I7bkqyOL7j1JC1pDh0pKDCIpvQ0rl/OUS6xU6i9vZfWeau1o1qZduaWBV2wQnson+hPDXQgcIEN1l9qmp1Q7E7s
# DATA H+ftSokGp8ikYMBodwrqu7qnLw5OTg+Pj9TAXNmjwT7Rx7j6pFcpJMbRDPVbiVmh5WLBqLOsuW9kwrmY4LuDHmPEPYYV2m5i+6ki
# DATA EbxZmyptqPNMThXQNQvsEA6RoSmr4qz6d40pcjgJYmT9Hksmtr2rXZGYUGO8kTuq06JbcmetqevWPNaFhgUf7yorHWgmLrbejsPb
# DATA 7+4VQI7rq3Z3Z228qnXbA06yTu9giFHd64TsZ7bYbetL3RXPk3LIKy4Atf6PdPFb7gLds/b2WzYJn9q2DCDr2f2so+a8RnCqGyGp
# DATA tdoi7C8Q2TFktshSTPlsDK8S38Ia/qTI2zI2VecaTY8wf+lGNi5zlFUNVNYdbxRn/vpts8mRLtNmTR2gR4pAc1JNXZyk+2UT+J6r
# DATA v0RTAvu425XTfcrANd0A4qx19x4qjLNyAtw0LgvprK2/+Gg0XMazWF124xVuXV31OeiD1Pe6G1T5SdfToM4A6nN/9mHAkjOAXILr
# DATA FahYcXbNhbaiADNCIgvohi+V4nxKHMlhl97KVTdUD7PQmyQp4Q576ksOA13BAPCCrgtLNaYimguTw2RIpFFSvqi41lXbJ3h//TjR
# DATA 99aTQoy5RgFxGCoHppKQkDLxM4blx8nb3UpDDLxNjIIk2a61gWrrKeu3dObomuMGTpFHDhNSfPsx72knTqfjttdNTbV/teXuLZ2Q
# DATA 5vrsveqhvGiH0KaQJto9MX4ovamZnjQoM005jd7Rt8bBwU8PT2FLyDcQ4QcvX519dXdPiZWVJ9/392Z015IV/Mbrm+bL0STJr2gb
# DATA 5CjrzR5Q94teJXlJd/MsDcFKwcP4VD5kAVsmXgJT4Cv9fBVcUokdWPxB0vTKZv/bMKP7GRJQijruXsKbuB4K4b7sguh/XVZVWh8D
# DATA J6/pcH2BBKdZEU3midxeYe5R+cjmJNbvCrn6TaRnp7KM2f6Pxrn4UJR3D0gDWahk2pVUguHkyEY2XWSxtZlsX4Oreqz1ZAiR0IZ3
# DATA Xnc8uHaaEr2gw/VgWtZ+J4UH0rmiNbt0AFoHVE8NYwSVuta7HigYUKxhcG9jwtKjW0vw99HNkaa+GTy8IKvNHyhtoKoZaERStQhC
# DATA oCFLsrZ03QFRoyflrzLOrXcdY36lE7vgAZcsUFovNZU0IctA01UPWF/lL5ZGzCCxWlx7uBAG0+b/ImcMiqm3333+f6vVbfdX8v9b
# DATA vd/n/38X/zY2Nk5irFDl58s5XVgTR1ZlZM7hllrWAToFMCE0gsYhKhvj5cS+m/aedH9K1/8GSfrLkegz+pdb/RF9rp53cvDq+PTw
# DATA 7PjkkDLd+UCSlIBBf8PlVZg1kvTJJF0swKR/Yi6w1WViVn4qXtu0vo/VyjJOfyWPi31PUtDAyqAqPii5xYU74zI3989VVcJZ/aU4
# DATA DP0OPd95fOMiIdXC59ViMc93njy5BF1kOUKvuB7upDCJO2eyBsxHdcFw3HmHL/c+w/qDhXMQ4kfaOW9uDoLNMSf/1LxnB3vPXhwe
# DATA YQ48xXBVoGWe5glVU9K3Jpjsv8ofVpxr5Vaiweaya8mX/sMKBX9VIfRiq0ya7ehmCgzYYcFkiCW5q7ylMJ08XVDGxepNL7qEj3Wv
# DATA Eb2G4PL7VjhBp2ljFAgfcsHIw4hvaizGHRRereiD6YLUUKtHvruA4XzgJhznxtWqBcgJLMJZcJmbCqI/XHn+jKxp08RbvUfReuOR
# DATA 1zOk2SUFvsy1Eg3uRC6ytGoP36D39BymIMXaxu59g1zs0aYlqlFns6BzvYgrBVnR1y6XNzhdOMo9b0eegbnzUbai1Xntwl5QALxY
# DATA bPnykoq+yUgJO6WLwFuzpINcvBnMPYt3BX8KyQg0HdAsJasJR6Irg61Z+cEkT5nayQLNxSUGvydBHueNQq971ynYg0H+Bnt+RsUH
# DATA 0XPDHeDZM3oPOvJ/hhnK/HuEHceTsdtZ+QqWzo0T6F18yNMS7F2UFNdSFSytjYOp9XgSJgkXDRRz6G7GK59rNdszNtGxP0VZO2tu
# DATA AC1d+7JbP9fCc26+XLjRNH5JHeEhtFc/RiW4TmJ6yKpwIbcPtV6+9WGriXBqhuvcSq5/3SQp3ZimMF2ME1StS3BUVz/a9ZtFR+4Z
# DATA l7ZULgNieqKdgqYRRJREA8o9aO+RuUuGHB+7ltbQyJaz6rkUtMQifTi9izqngIlTNwzmC7wAWqbLP2KkRH1kUHanoO5vNesG8JqT
# DATA haJGzBcRtKY8nM7jE3GE6mFJYI3hGTqo4ijXc54k02Th5mZaGebFsQEkawV5Sdw2suoj5PtgG3HuqLp5j+/b4ktGndCsNOPIrJnO
# DATA bRJPIj4KhbcRwJs7/D7HfGUsrEU4ZKmlTPqEytcL6VVUncWACyvqQuZOipRaapZFK5fPXWbpku5PUDODIewr/9SL+u5sGRtMR8x7
# DATA LF4g8+5dg2jvDhOLP6bOXXCcFdG9uxceVq3Si1zjU8rqvonjuQCHlx8AM1X7hn6zdJniJkLMtpsruHBQrIjTGtKyrSWhMXePKpDf
# DATA 2XrBiRvel8mt+2MG+GB+wiu5j8Cqqq66QE6SsI/Qvi22uHKc+qnKjtvp0BqW9Zf4uvdI22noKKTLVCM8qMf61FS0/ErNukBdc3IE
# DATA ANd150HIowLYmhTVAIYmde8uZ6Z0u7LjhiUyaKX3SfluU5VOF8A5w8LecxmeNSQd5kOb/T4Wp/PUxJjEuY/S5YwsTccTKQ0cvbdk
# DATA Y5vhLS2YDxvjfXMgCO9BKW/mtfhUOsau5BSNHX247uiEs2+s2Cu/cXFX/3hXb/qdspKcJ1pmCoqA8eDmiXbWC0f2xO6C3YysP84y
# DATA 19s7gnZv7g1HumZACRd/8BL07/tavI3hfUTZJkYk2JaJ4kmMNu1T4Ck+FeGtK3Y4ByKk1EGpXe/qeiurm02pDq9emlpBZ+Ml/eGu
# DATA 33pckNLSI071x7KwpSwPqylmTWTWYbqc8PV56ISf3CrFNlmsWxzub1zZx0UFkN8J7He2d0abykIMT3X1YLo1XTHYAqVUat/Gtf6N
# DATA i/DaJtE3KejLsgfjmnwV066yXNe0R1ZrledlBdh6XdmQD/iylaR2y+KKS1jd1UZfSGb/r+cc1kUafodjPFD/pd1vbbn+32a/2/99
# DATA /dfvyv/7hURVdT6gcA65yIudrmL7o8ICFjozuPv8vYW6Lfe6f+v+K7DDXoHJ/XaNN9jy/Uq9Frv+BB90JrVVznKx12G3WIbCSozm
# DATA e9dI073/IDMlJl0tZ2/I97YAnjgJpqMo2HGOKFjWXg1rZBQjtAyRUgSpP/fIET8vqZChQt4cqloEl8CPcrB9lPIjlzfTfEyUzEpn
# DATA t7R8avBEFWbhy0BWFf0JLG7pe5o/brKTYn0XVjarXK3JSYZcEYBOEDiPhfL4OczxPnXy/X95/0uu7a0Kef89/PmXD7/48Jfv/0ko
# DATA c/P9b97/HV5h//4fsRC4ruQh8OfWQb/CFdRy+ad9ps48k/Opjygzf/fgDKjWuMyASo9jAfLfPDADSpwm7fRdcF6htO6LHT8gIg2Q
# DATA QJk0eE782VwkFMhS0BWcfJPQco4LDMqBuarPEoKSEz2zELeaHjRP0PGGNHPO+HDvKcdR+GdyRgjuHB8mB2wJNn0anC6USWZ2FnSa
# DATA 2S3xRodkYTWUHx48C/j+/1J45XruhPXffPgrIims5A6fsPz7h7+imvAf/hM8/gcqP/9P8NI/85HBkgL6QiwWiHQMAS0BYG7qTlkm
# DATA oGAa9TpIOEE2hQ93D8L8X7Dw/G+QyN//HVANwvIbLouPZemBUqzC9Fjv/v0/wVR+Ad//ei28RDIAYd1EFgj28wLcF+UZYXLd2dgK
# DATA LL3To9xtvoNNfLcJ9sjy7eY77PCuAZy7cfnzSiEda65cGON7glhWzzvvGEpd+O9CDcbDVFasGBM2oIvzaAnUySTrIRsTzvnex2RZ
# DATA 2twIFgKW4Vfv//nD35Ts4r+t1MrOXa25c/2R6PhDiYZV+Gr24ol4Mz194SY7ML7p1JjR/u37f4Avv/zwlz7+wQ9AZjC7e3nW44+9
# DATA uBCbKgB4W1p5BQAVC1zbCX1UkbBvPGvYUn/j0177NU2Ub4fgn2Huv3j/z/B//4O9d+9uK7vuBPM3P8WV3CsXVwWCpKRS2ZBQ1SyJ
# DATA VcW2RKpJylVlCsGAxKUICwQQXEAUTXMtJ04mnRVPJ+mZP3r1rJ6erJ5/Z61KxU4qtsv+CtJXmE8yZz/OOfs87gVIqcr9iDtdIu49
# DATA 97zP3vvsx29/scBaIynG5C5Iv7Fv5JKpeY29UYKrJ56HiLX0nGj6/nVrv1AHYIXZZ7HSG50OgaKv4JFYCQ4Dfk4zczAZnaorUUd/
# DATA 0plNBkxOqQvvmFMiviLphMrp2QcCg/NcFpC9GCFGjvgLJsQ/ffWP6u+/ffV1omb4l5h+5BeYBQR24m9efZV83J9+MjvwA7jL9ZRi
# DATA DBTjiohcmURwwCL79BoRHDSY2o0bt650XngzwAB+WrFJWATUAokOV1FrejgNxT4noQ+QvKzpS3wVMuOSyG9lnFor+FFklP8FGeIv
# DATA eJEopwrnQEnUQtEZUWcmwVoVPUyoVjeUQnd3X4pebd+ISqypVcKZ9uE3p8DlAwYJ32qBPLSvZaE2jl1LTiCc8MZF1tB21uP8xg18
# DATA 6UTFcEeMVIIZWFHwMO+0IOLFw8i+q8LEelM4dE2986JHEprALdl0N6gGtkCLFmeHqtE/TAF5YwzQNE65FdVLLT5VW9BN6KL4xhkB
# DATA oTDQ5Dkv2pwf1Hw2KphcoDSQVu6tvwlFGEVf5ZlxaAXJZqo4SHGwHynlz88ENhmOao47gCN18pgcuXOhWkDvFlQTSqWRUf8H7PWf
# DATA qIH8NYgPSr4LRU/16EtFVn6GfOgrb0pAfFVfvf4LcRThoXM1QnpjYBf7R2cdjpNloDG5Z/qRq7UY1SIoJrufrC+rQjG6JwTvL9VK
# DATA EmlXRD4tC1ymDqaTppIf33KYPVov0OdidlI7oVh3k5lVlPtuGS8o38WvvowOXo0b1urfoVzxmwQybQHJVA9+++qfhdwANKpw7JwL
# DATA BvSzaO7oVGoiMj5kleBo3i863YNiNJhN2Rk9bTTQPQrfAtBlURLLr3lozUAIYFiAwAnQoAKLC2DqQoNCpNodar5Y/Pwdbv+fJ9GJ
# DATA /WUaHZceQbFQ08DbvgQmBvnH1FH6S8iARsfpUo1ji6Cz9mLcwT5HThQxaILU6CS8PK0szuivR5Nwlwcfa9iGqB9C+cwrouFUNEe4
# DATA 1WUdc3KNOxqeO1061AMVAMLou4upQvtMcuh61m5f4vAhgTFyClDDXwBzePUPcNAEBTU092u40eCx1CJM6YWGGBxSxzKcCTEwm047
# DATA WFNZUXRdS+q5+vLyfebP1Kj/gRjs6/9V/f3VnJW2kE6iyxJFQztViluBp37VIWJSzSm4ir6rzV/j/wjLCncytax/RpoZOrRX4DY4
# DATA NilDCb2nDVEm5uiyT7Yp1/hfsPdKHvqd5P5ASWz9Q2sEBQ12gS501BYz2bvWGaLnlDIyPauHSdQdDEanpAP0J66up9Lc9tvGJ5Vd
# DATA V9faF44tX/fdnkjzCDcceivwRYFbXsCdCbMy/gOetn+C01V29LSgBp4QLaflpWBdzn0Rmtwp1h3hU0kJo8K82y5YQsdDo5/qM3QR
# DATA X9ai+yLv1Ui5767o9evX70OPcG3UOZ91B0jpe3xPYS/5obZtTI+7oLHg6DZyXLTUFYwnLk8w4FOc69XiEYWyAB5/7aRQDvWih8Eo
# DATA RT+pwHqxUkXw+l+kCuM+BdP+TktCI1VKHRqlC3+gn4cVOImAf/cNlQw2H6k8df+IuVBBI6mO3AIKqjKB5TIAUaWsqNQ/BMxEYsXB
# DATA VuBKMWE99rRYcaMC5slPHO+2aHG/U5aaEo6Vpq2537yJSoJaejAYHVAiBLr6lHjAEINcEHbKm4nLMs7WPMbpyioBOBZXuhQXMGHT
# DATA ajHOsAZ+cGlR7fcipvkCC93f/SEwM7B2SxMjT27NlYMol0MucxTnCCiXEE6+3Qze5HvjRNFqzSOeFFRgklaRENscP7wU+ezbDK+d
# DATA dp9V+wwZg+hi9Vkde/r7yEXuqtuqSmo/uMWGharORQtr39CrpkHXAb/0PWmbI5tEaJxpkVz/A6qCTNtRv2St5hVLRvh/EDpsngX5
# DATA 2LlXcFRMp5pxcBQ/hXqgVI8nYyeHPoFIxGr9iur8HO38W24H7ZDrtqeV5f7EafVkZN5ibp/+zOjTGzIXT42IH8LuMhQp4L1+3UQD
# DATA SmtmUZycJPvDxsEMUFtKqi/y0nr0Tc2fGXOF1RMTVB3LZ68hbOoS0JC8Q0sARZi9Ypt4osKe0kYBVCT8PpvjvUvMaPesUDeajZfq
# DATA frd2RZ9DJ5vR78P/b23t1loQ/716+/bqv/j/fUv+f3uT7rCgQ6kutJQDSzEyiP8pOMYBtAn5RN1gbbC3olMgOY9mUyqLuCKqCPiM
# DATA dwfF4qnfDkfjszdP6tZ/pjpvfk2708UjyXWqt8kARG5CnnGfgRszWGaxP/wMR5TYcqhmqcNfsyH+7aaQg4NMeVmGilFOIbAKDjve
# DATA ojuoS1OylkWDYdgYRar1UCllmxiVl+0MSA/+YcY24AmM525LzPSfKBqgYxUU94bVUbLkISivkkeGPJDMa+mg1YmsJ71+99lwpATr
# DATA Q9J5KNkZYWemo6Q4Hp2ajYJEDjcKSrMz7gkFkOGOYdu3+pgsT/iqnozGtDudmEQGcMQppBxf8i6jk+C46gf6pmXdPxuUaci8rESZ
# DATA 82djEa0CeIv8CXuP/DMY8txUJ3pklA1hbvKesAf/j7os/DNo2IKG0AQIbiquW1s0rY9OJ6ThjmzMstsfM01wxBBRshPoMW6+Wa8r
# DATA 7WPWPgpuFaTP/tp3u1DXsVe/c50roM8GKlbdwKadLgJYSK9hPhAmL5/cZDZ5Xwc2Z826D9cTG9vAOMdigsg1Q32MkObdaWO3s/lo
# DATA +8FGjZCOpx14Z31moeAfJqsjxRbLoenBqY2/VqQFbt4jvNvm6tciO+Y/4S31CzWP6kpK985foY/Nb0GH9DuwL8OyqGvor9XMBnfy
# DATA 37z+Gdnf4fb9T+SHiAb7X7/+96kLBNnhuearKs+242SRwqO0afcjwIFSLEgzIfjnFPWq/DP5CUzP2homaHyh7lqg1uXZUA/wiklw
# DATA E/qp+u0nAYn3q2l1qWpCi0N1BPrcKZTrhlOIB/cAsmegUxGusrl6gtreGpePQ2FzVgHYI0cjUKtrolMwiQvkR2zIVSDyftp9uPV9
# DATA dz8Z3akpsrPxcVjEvH2wuVPxdnf7vld/qcZ1cQIJ2w6p0hew6X4ltyTZyMWmjDsSVvSPqJd8RKfqvffIwFF6eC4xsL9T+52UO3+P
# DATA Q/pl8vrPiKiBS271gNRxQu/vf2T/XT0R8JGidGhvBgXSr8CDVz0il7eaaODOqhIgvFa+SiB/h3Hy6I7Hg7OOS+3oH4jLwou8w071
# DATA JQWLNEvyhqAcMQId0qggSwOV36dz3K7D8+3OzoPtrYefq7OKv9T22ri/t71jHmxtf7T98OH2pwymKi+hfD5UsSM8HbZNx8pYc868
# DATA OOqoiTSdYhLRrif6CVGHtrPDQ4KsLV6mIiZJoiIiSvE0U5eluV+RlyC6+vya3Q1gVwABZl8nIL1UXMgQjlstrmhcexHQu9iswpQT
# DATA Np99a4erJ4AQHLAt8uj352MpiquoKj8cKOnSaZljeMyVgv0VheYDBNpOvydB3IPoglCvJnYTGRYpHTCpXvIeN8N1OzNpo72hje4Q
# DATA 3bm8FWYMDYZn1pbWFdT3kRWhrqV1Mk9UFc0opZKNpnBByc0nwSALgIOu8RgAgDbiM+JIdNFRkGOV01tmwl6vVIdj3RIjWQqqVq+C
# DATA utUzWbmzmPrMearTBSSa/6Ao5N+jBIiug7pt+FwLjOEuyaR8Z28c/hhxnm0n7UyzHRaiaWBqgjk0IURQgjbVbKixXnupoUC5F4FE
# DATA xhTzcxF5TgllSCW+JmtEohgT2BB+TQ7U1myCXAVd9/8BHQzRlxBFb4wlCUXmOvWwDs6w/FcKKM0kd+GT/RT0Bbv80LilMuZy51hd
# DATA C/UtzsTTAqlwuY7w1ObCau6zQAbGd/hQ3bMB94Lv3fQRWtGaK5SDhp5Q0JH2pIeLj3tTVBU0oItof1TTTl2saJe/malZ0FZq+D1W
# DATA l+XT0aRnfqubxPyV+xsbT/EnUnnimrqQcXwNK6rEgT8lD3hiED9FjvCbBBdSCSIctwSi+uu/QJPTP5dfQA3ImFVZ1GrQd4zV08tU
# DATA 5+HBXoC//niWA9Ir/Hk06T47sWlUHHChsqVgvCKNk6YKsFeKxorBAMlOPnxRA5UsJ++WADXP8zN+aqqORaV1p6rzEJk2Sf+o9kEz
# DATA fwkrsp88nbbfyT6AfWBDbVSNHD0Dr2+0Gjf+VSrJKKTLzkHJXeNaCSUIpKjGI4+uwgsCrIMkAaY8hYwmnSZ0H2hIy2xFXdnRoPus
# DATA aGGVFfYErh/+0ZmQdSJkzK7yTtgAv3KgdtXnPOHjyejlGam/qR/OIa0nz/vDXis97PZ6Z6nVu5i5rX1w75pIK9pYbmfu5FJ1NL+1
# DATA D4KybOEEXSN4NKE8yrKmoSE1P4H7cDREtDT94ZKLhgUSxGxol2EYWwceHi+BmfxN6RSme6X/Qsd2qPl9kXDIxdTiLQOzRqGPz/pD
# DATA x+ddHzreITApJ9kf1Z4WNxD9foLm26fFO1lt/4/uqr1au5sF0JHCG4LGw8kM8R91lnABaOro0U3E3KO/b7Vpx8UsSEoUQ264KhxW
# DATA hxKQxc9tjvtQIMUASAL4VBDeQwgYSPZ4ynRHJOA7DqKiOHXcF9UZvM2l5ylFolIl8Ij/1jWd65rCbDhucBXgexxRkJXsCX0fcTgZ
# DATA In/nCaUq8Lydox4Nq3JjvbHn7xgPiwZuGmggS5b9hxfe5RbnUeO5Ybb2cO/I7IKFo03knTqf8/wdMBW4XQKH+AUKEL8EWQGFhK/x
# DATA mvkLevIlSBO/Q1+FL5VE8dfq6W+Q6UxyiJHIiYLclZcYvMjAJYZCNVChZN68/qu0HIzOpNsEQJ16ItQygZxGLMkohq0SDghgy+qT
# DATA zJFUj1nChMpNbqEgZXmQ3ydUjiIrM/o47J6scl+11Ub0VKPJCjKLYS5wnWYem8DmgwRU8Ff5+efYohPSeHmKWaP3eO+998obQCD2
# DATA C7kiqvc6s2avryNAzHow9WjKuY6s2lJ8Vsw9kZmYbmj4AmHHwD6OgmTdZuOwifBm7AOJJUhqhg85rBeBQ6tkyhCizNS5T385sK77
# DATA dq+httd2CG4E+IHWeniwYsxUCFcMJ5k4GMFuerKLlny0SQSFn/5kNMQbMc2oujdMKRt3EZGISsIceJ5AwFOfm4nf1wI8LAn6ggnd
# DATA iyZ2fJnRJiHZI3/69YtUuBXgUqKWM1hW6gvIa9AVm5Wn7Ya4LCbliaMN4BzUfdZ9YruRrA1YSJ9QK9d71+bIl99J9o5zxXGLaaJ3
# DATA HZym7mx6PJr01anrv8g58HCYn0Kn7rI4S9mEyO41BkDW6WgU5tw40uap/rCsC6hJmfSfIf5qyz1euCBCi24C+2jd64Ku+V4gkfED
# DATA 48VO7C+vtQkwVQvBZQI1CZ5GilYt6q5GJWXHeSNKZ8RdwNZ0rppp0rpduMCEdvnLt6gkf253+Jt9p3wbndKhWn1IwSaAvQKCzviB
# DATA 5qGbB12gj6Z8kAhkTzHMH6ldv4xBqFZDwo9RAGSoQH6kDocXTGorsSeozu7t4kxBc0dpnZNt6V5qigO+XnAcedJpMHin54HAGJOW
# DATA YxjGjmXCSd31N2Jjcg2K6rGyv1l6I7Wu+BpssK9kocl4NGBvMHymFmAZ7eAzdi90gDml7kV7xUdQD/c5QbhWS9STG0LXAqrx/iEa
# DATA nxkfxX2Pjru7mkxigbbXJpLOkPxKB3Aaq6S3baMyQjQ8495fQcU1tJtWYmpXJohOxgUT+hj4VMAJ6Hb2tcfvwWg0qEmsOP6bBr07
# DATA pVUwhIMTbunZhq2CQg0S72aim8fPmujGoeSZfAx/1GgbSVueDk021jz3A3rt7/MJd6FpBmMHXPCIiwsha0AngRiyAA0/LVanpq60
# DATA N3hbf+SLgZ40g7w/OFkgA1g5Z+FPmCQsc9uNs5NBGvavVlEBpn1sTF/CYSAjNI4bHWX9ElmQc7bCwyEyjsBaC9Np9AY5uKiEKnut
# DATA TXOV93VwR+mc5IpX6gdgTUcZVf4GpsK/+0MECZWPyFlNcYpJftodDBin+QZ/OxiNxgfdw+eyPtD8dSY5zaJj7jJaPyvukOtTTb+x
# DATA SfzOxhjPJ9s2rAQOFTCdGqVOdQrxNVXrjq+1Fldp/1/qgvYrMKm//gs2DP3SuYiZS5ZpC65xqOhTpUD354IxgDWfrmQQOP9X1gnF
# DATA rotzN0ALaqTrmNzKfmJ09jDRQJ+1qIPEfjCa9Y4GXcR1TJ8dAiHIFnSq+QXBHaH2ExB1DEzWb9F49vfJ3sPdkkGppR5NekZ1zTag
# DATA BcxMVmWvt+bCU2K/MDMCGPXFNO+iJQNuBr3uQH35ZjPwU/LIAJ3vn8AtHa7x/vi1u4npkmtogD7vqnePtF+66acZf805T2Z8zmHK
# DATA KucD20WMGDHw+eP+P9Eu+gXB7OCIP9nbe7wLICLwxzKO/xdos0CACKnd/sLDItGbA8ymv0D3lJ+bKIzyySsBL4OxLri8i60uaEu+
# DATA ZO3+11Vr+2Wowf/i9Z/73UYLB5JKQc/gZ82QVbOx6YevB4jskMeUf+z27VssArycdM+ijUhaTbK4/D2nqU0qzK191zanoWztTmyV
# DATA bmTCsxPrgEvml9Zrhm3hJ3oYuxsPP9rd21h/2MEd13m8vbOnpTWuUnaDzlikxVrYaT3v9oHMmOC88satz5qW3bzhfKIWfYeLaCnN
# DATA OaOVHQ2PNDr3+W0vdiy8FoQhBoOZIQOJsynJctgd93ElQP62O7hu99mFjyCA1aGB9NZijhf/hcxkr/8qWX+8WXdOFkCqMMbKF8ln
# DATA qsnALceiqrBbjmtfj20NzKtesafwdg+DWKT7R6b/dv5ilV5Yw+4/MQ6OMOsaSvhrSV2ZEhJ93fV4AA/Q3R0wtO+uXmoAtv/qw0X6
# DATA GKXyJlq1OO5OyCIzxwOEHcBi3hwoqzl3pIgBHmolLwSfjIg80hiB6Qvpfnl9hRel7a3eChw4sMBvxV7y7ACa6G9KB2M0gMmoGSu4
# DATA Y+i2oye5ljHwrLl7AU8a45UcncolL/7GmuPFBMhKn0ww+cB+qsa+v9q+XF+C1uQsw1o9oGGGdfFKki8AEC4umbme2GoyXXm9Yk6q
# DATA BigkAFogd1r2wy/azmRUd8qIWfPljP9oMaTihp5Kb5BG8urvUPT4C/Rb+wJcDn6JxSkAl1xttKcCYJB+jZ/ScxZcv+CHvzKgXDQl
# DATA 3pVLPUQbCLykZUr1LNh7WsvMhntnMcK5I7bHgnfDKfp/MV73T+XUkFcnInBZN2fyrBAsAIj9bCx8ougBuWXxiVt2oFfnZAmn7zkZ
# DATA vc43D16eMjG9NaugJgZv/eQ7jdDPWtOIVKwpbzipmjr1RP0XHKdp+zftXd3VupBGuZmcX2DiQLhNmZ+kYGkm+6BcHB8DaHNT/UHa
# DATA AMTZpIFwt+hHdiFQoSsuyK5gUYtfw+K3EZl2hSUYK+z6InG1qOs5bc0RM8mIZn0T8pdTp2UhmWsP/zlV9I9iY7jW8uuOSWtQzJkY
# DATA LxwVlUVQxUe8AqlnqAxbFio7twMXgeEk6I3qYkVvynqkYdLh0w+xY62gahIY16FjLXcnkF/D0ZH6GywyfGVwucK1OGXnpDyhzIAr
# DATA dG4677BlfdrSaEpQ6RynAWiEVtpVRatj5ZUQKJKeVlqVZbccND9W6QzvQzGykno27H1GA2LdbtQiYKYyY2x9rlyHXoVt6vRUL6EM
# DATA np9l8oOphgan0cy7blC9fA0vtWzajWbQd+pJRxCCo0leHNd0cL7pfd2X0eoV1lN/rQz0BbmedojOtlx9op7ueJU4OjiSptuR1wJ9
# DATA DcHXF++h/RK8TwgGvz9sFPmU86bUUs64Q1YPFyAIfZ8ApQc/9vNOQvZ2vHDOtEWBnqWZZx7HEo55nL4xyVPBH5AcCFPTnCMWyFRK
# DATA 3K7aIysvupOVQf/AImWvKEEhXTyk478arYoRAgji+ufksf/3FEZn8DyMb76vqN17uKukp/8s1TYkLP0S71xSDvtSO2uq//57CayH
# DATA c6ztGOcp6KCByBz0Mc1NyilMicvaM6lO+2E+gUSqqgzPf7N0apC9d3ud0XBwpi8WAoASjG6D/o/zXsdsl33eBNULWu2v4g2G2CJu
# DATA AJEOdUVTXd6QzpiD/bLalsONbKeL6i5FtnfVGAGxSuzNtshWC3EWYqKcisMJNUN3z0vJbla0y82cABoRbtKC9PADg3CDk20jWswO
# DATA 4nk1wWL+dzpJLl6Y7ct9qhBxkXgB9SUR2YEsyVWou40TiLtgzMx/9n3RMGbsz1HV+zW4tutrza8qg2v4SN8lT7TfMkbwz+mWQv7T
# DATA JXPtJCF8eWZPwTz6vW+oaDtaxf5NAmByLKZm3jJvO3W071tkZh11VHyNeJ09Z8wSszKa9wUEtOU0mHzPbOz9dJd74G5xx6L8CAdr
# DATA E5CIrf4gBysRij3V+51VjOZDbjYL/EUJXxR7SWfhUjGKJmQCbWg/d/YK3GiBBbCvfXx7+Thxzspxv6SXq+qxOC6cc9MIZ2pKw7fl
# DATA dlsWorHwOsZjoVjvxv7JunxJpNfLe49hg+J3wAe8EmTlVxvLFUKh9P4cz4l6IqSW/tGlBbiSVduR7qcMoeU5qmpQ+v+NLGieTgLB
# DATA fTHGPNR0fL0I6/6KUcdd+K/A4GQNS5GRxwbsv9FCAH7u6GehJHu02BX09gbVph0phITpvcB6gvuJF4wcBiRcxj8Fm/byXZR2782d
# DATA VVCK5y2Nf9l7iT6YUnCqkbN+AzxR5txUxIVKuEKB76bBCQiU1EKvEV8214zsajzmOABH/3d5+04wiMB/ZJENZ1pgBUi1tuUKyhbH
# DATA 8Vq26PqHm3V28pOVpR/S90LcAxptD9VlznjqMaNPK7D51S+1YK6TSskKmQCB/Fn38AwhKaYxa2N0jd3MoK2S4Qadjo5fm4o608Nx
# DATA CViBaUkkUzJSIg1gce78n2Jw1Yqsb0HX/bCDL7wb1V2g0RxazXT89d+a4Dmw8jnFjTr7S5QDpAZbq7X9WAhOQYea9K9QMv1T14hm
# DATA VX7GyOZYCeMG0Xm26f82zYeKk/qxuC6aJ088GGON6NQQ86Xj52Lb03qWLapTXSR4wtgBg1MdeVb3zmpE84g3Z9ya8+8JDm46+86m
# DATA WkDASjwMZni0b0q25UwBzdbTRU64njLBL9w9PMnpPiJCG0IFETHF+RoilHEJmXef0FCOdMY+51IdXQ6ZNq9Ea4QlHK0RY6iUaI2o
# DATA ZVvQOVFb2w82Ouv3H210Hq/vfeKsgxkHXjz0j2v64tNe7O76X5k8aT2SFChReHROhXuBRRv46to8Uzz5G1L/3E65uiP8lS1V6ul1
# DATA fWErlS1QdmrZgisg8mkWMaZz+XOdmI496+niqmPugh9MYBqSgY9kYuiF13B0XI4rocmOLAR1qmPfMT/DoXQsuU6g0Xn60c721l5n
# DATA Y+tB58H2o/XNLdCDSbO9GPnj9a2Nh7aYfmNv5mBYhvPmBNurh94kUtwRRMyrczHHNN/OnNMALXj3CT3o0IrNpm5fGsBeXmstajN3
# DATA 52w/3X3yYefxkw8fbt7XU6EbwljPMJLcxb2uiqjaH5LrvZmXfdceg/RkiNYi1Eqcdl/kyxEcXxOUtWSQTiN7NbJxhDNCdN9wQW0Q
# DATA k9Jxi8CxpEjdkj5Unmddy/hUlZOVkoUOXM0CHUF4LdQdH4/GEV+1OnLmub5UoHgsk54it5Wsov+u559knKWOfxYwvtLBLTpatzl/
# DATA uKZnoTLF0baUqlQurQPQDY5Oh3nPaTAWOyMVOu4X9fgxyeqOma+diYMwB1LnyiQsRoDaS1egUt8mmTiPULNmBS27cJeat1lAQh9p
# DATA UM/ShY+XhgjMEuqDa0e+HzY5g4D7aS69eRvzF+qb4GwusTLtl3WS42vYC6a9j842+CvDrUTfx8KAuNRSoEXV5JxiGXUPMCSVY18F
# DATA DtID47wnmIUHJ08sVITCcp0XJhm82n+9juBJximu7ISSYGW+oHrI5aqVSA8asiMaPRyVgQ5iREi12NadTUepH4f65o4ast7SCBeZ
# DATA O5CHZQsadyUvygUr1mNbJNoFeVip5zQ33NI9vnLoQBAY86WbofmXd0vSfhmUBk+NklpPM71bUY5u4X+Fw0TLsT8rRsAxXvQPSt/g
# DATA SNHy3SrC9Cn5ZNo/AprKm7xVc+idPAzZnG1ryENlM7tiXxWttM6oGqVU1hKSzLqyOaeq1GtYVvOY8oyzP0PYQ7UL7+sqW0EjGEiH
# DATA 2u8Wd9RzIsamq8cgneWQupVNClJDf2JipDrzKtR9JO+yGzf4U49s4UxIf2YZB1tLIdH34TH4p4zzEzhT40n/hSJw+DMrDdiMOEOo
# DATA v5yAvoXdnn2/bPLF7JSh9MXg8OiTECHOVMT4IuZ3FcyIKUkK3a41iJSIA1wOLTOILjY947ZL+XVGsf8YEefZeghdpmOG5F6dGbK8
# DATA 4pMrygjzKrqauFA2e7GbcJkgIJexbZGiuJfVsbX2S//CvMBYr7UW6H/E25JateEF9MC10nGrHqxfBBfpOepPPKdB0YT+kS3FU1LF
# DATA ZW6q2JW6dZ+uJnYvaIyJC+fzF6NSdP9O8hChygijf1aAMhHSBxKfKJLx7ECNKHmy8zAhIGhKD8mIYwS8qWZ4khdFYzGtFEWSQ97y
# DATA ST6gtINDJgG8eclZvBROhT+bg4NamtStzCLM1XoWuGFvrHiLpI9yR+i60CFFW3o3Hm2tf7r+A9Ddgn5MTR2FtsT0TrgsupHMgXpU
# DATA lGHBEZVtdR4RomOavy/tE8xfVrsFh4XaniF9oSMVqQYupbEpbboQnnoOfYrq9QL5Bm2zS8LYxjBsDcszlZbA2UYJrPkoK/E692m5
# DATA /aAd8muvNmQk4DVt8MQYesJ27DuQLA4hVyxETIGoecd5f2KBfFgoJmS4l1NGYFSc+4zpgMUKMvWAgwRFoIDjgnm8bFI7OGgY/WEv
# DATA f0lgGFlsnvVQTyeKJlikGM/3WeYCJguTB4cjsZ0kLM5cJBjKMsbR+05fzCBTvIowvDL87QBTxIoZIFrKWcZJYPKC94eefgcUYoFV
# DATA Zd4px4qRS3o1KRDOKOVgqvpTdeY2pyjEyu8yH6srDizj+wNpZwyDikQif9ypBCVZrb8ROrrMBXRkBxwUvHFCOK1FmAM23kczANZI
# DATA +o5FZNGgqYZbOL9tx5KnFjGyzBsugCKCkKSxAQk6zJfVIZ3kEk+ol48L8+Ng1h/0GIZJXS9QrQKOZBUYmzdq++lyj5HPeZooeIKq
# DATA RK9l1IHeoCyvboIIb4ICbls2W1HpjZh4t3dWhf/DUIo5h+roWKsa2QXKEVE4ld8+pCrKX+aHs2n3YIAwTptpNFsReGoTXBXuLNNS
# DATA Y6x2HqwMtE+TjZaJ5TFpw5FAgSXC+ASWmCEoXRyZMbmS5YkJeA+TB9hcTw01oZjjrU75MxkqBijLaDZt3VpdZRU15XcTH+6aPzfc
# DATA RG6X8R6V5l7yHpXoLMmrX5HjxLIOR3/9s6h7ssV2+UrjaFKyFXZ8/kdU5ICL9K/VUcdkT3hdZMqn5EkgjDK7CYcOlqOVE9WjwL42
# DATA 3cPh0A1yWkmoM+8tQ7V0I+e4vyyaMILr4zuKiPFaB/HG/SyyXyOhYTITgzqYsKpt220vjAybtUFkqQl6yhbm4QsaWCRfFqhMHAqJ
# DATA UVhvzqWvxnknJ3QCFReUdDJ1TTaSaA16mCQWx+Ezsg9pRBRK7iTk4O9WDNgdJhotGrRePJZYYivJ9DWz5iq40sxRDglcSBcAMbjP
# DATA mJgk63VAFURQY3kYDOtps10UEaxAqrcxG6Iv9km/gFtdZ/Tcqy60irqyDVVTF9iwDAfrdcLCxNZ1/04oiQmR7UieF3HqpFN4ZjO/
# DATA 2K7OFZDcwGNLHFouOYhIb+R0QdIacyW1CzuoQ16cKgWt4oiBW85pUkQ2OidN++GXcF9uj3yHM6MLnEcHojKKI+4hUBCeQrcJmbCH
# DATA ByA0sgxn9jw/k2lQLknIbW4NEalt5nERPDKO/tdWA+3Y9E/oCwks6985loNv/rRaPUMArswHVII4u1jLXKBa06obuNbyycKi8UtB
# DATA Qj4n0Q+CLvx8XqqfRgJOnK++pMTi2g2VnVohFZuJSHCsNlc+MI5AdRna4rqYYRfYGIjqSjJxeYR0EvEDng4g+fEYXLb6mkUGxiFk
# DATA c/ZhnQCDqbADgDrPwOE7hKM4aLNcliT0LV92m8GXBTLKJ+oHG3JM+jDZ9w0mSq7xtBMNci6qZe2I0oPcEaasAD/XU970VqCeyDng
# DATA sFHk8OJx1hAxeuoLNaeyJOTJkCUugovO4oddO72SasFgPEdm2dmsohGjlogyRd0rlKnqRsqz2fkchpCV3Mo0Vvk1fd+PE4BQbIqK
# DATA fywWaeEPuxZBYaaaAiCQbM7UWPmL7I5S7qq7/geXrerN6jDSqFtPoFRyI4IccbPNgP5SHCxv2qdosZJUvSdnBiOuGAS9AjmY/r/i
# DATA q5jAQ91iB7kivB6zig1OK4W0jdSR4V142qbL6KPdzXxI24soxDgrZ80RDclMswwYnFWwMRysUlh3CnUQHzqAWO5nxjugHCmcavJH
# DATA avRx3sT65aLVUkZkCgIS/SwxqJbNjakFHTv4xxWmyv30zSZL1/XWpmv+OasSt8sgxRdUlkbkCxPf19Iu4M3obZnhyCGeGG/A+k7s
# DATA aAcxSgBtHKiexurkHzqZIpW26uuVfHq4gqVWbFwglun2uuMpA8B7EYPx++GC2obSZMWOrtZkLOacc/ijJtiThGwxshNLV6ENxhNT
# DATA ylAoyzk43zzIX/c0PwDjUFl3sre1jKTdcHUdUGyaOnl1IhfgYLuFWqw0m4eupPVcgcf04lxrUb2YkYYWV4shelKgFXMFOiOo+twi
# DATA KtLFpDURUbGg0i2oqTPono1mGFTsCCEhm1yQlgSsslQqid6lYEmXFltGvlF8qL7fwD8VFxG3bUdF617CTXpUw4YWyo/6hujXJi93
# DATA GZCcPabNaMIJb0FiWPse3JyBowsQK7OFnLXeDhgkqjS9nily90jfpxZxeSUvzjoj6D3qjuX1aR6ef2aylOeT/tEZhm4zKWouosri
# DATA m65ZtrbnbRpTdTkq4Ga4pbtKRkZ6bTsjmUBWofS33Pma4c4aaibaFSfHoFenTkAbHyMtqUgL6gRUuYxNPailK91xfwUS96xQWomU
# DATA vAygDdoXKxqscgwwXBQxMOgfNCb5HysRedpAM2KH3ta8d8iyP1EzPlDvznWSml7e7XF2JZzak5GaiNGwf1gDXf/aTYL/Oz2GrEJB
# DATA gXvmc6Eu83UnlLgeu0SZudH/TVu83sUc9orVqZkrIvdsEeDvr4wrdxrPkZJ7gli1wI1DTXD8o4NR78zNJKN7ikq82trqzdvJjQT/
# DATA UbNVnrvIy/sF9QrQpshb2nu6NTi8VaX3bUnetf3i4Ugdn3Vw3QKDVh2BKypyHZHayGqYUFEI+j206H1hMsKSWzYB0Hz9+mevfk3A
# DATA Il9ihtdXv8O49F+CEjFyJ/HWgHkQ71NUSDXA/lil4aJsV4RYpaT2SR5mUEanNcUYVakE8uGmRfLkyeaDhi861ijzCHqyKTpE7R9y
# DATA UNXt1dtZFVlYfPPFB13b3sVh1sWU192pUMPAx7401y1skBAeyWKQ5+PaTWaUca0v5ysgzIDfepgxBC2j9by8mj999Y/q77999TWb
# DATA gCEJAMHIhal7Y8AEvzZZFXUiOTLXvoHZ95qQc+abBv4PC4nzy9d/CfAKft5HGF3MXh9yunK5y1ihvzXBq1+MIfgZ3Qhstmr0SVD0
# DATA lRQCFLwBWvLU05rjZw0ypeGfjroan4BC1QZbRSrWvUwjHTfVV1dhps0xVNEGWbAKsFktEzMX5npryBPV0MwhpLPJ2zkpkIOqUvh3
# DATA Y33ybAbb5zG+qQn5ttXp9EaHnU4mvmyAz2WXP6mlpmcpOHaMwKOmta+NWsampVOuSa8F7bIgRqN+9YdHI4NYGmtQ3TIBZLmOSYBa
# DATA j3GTAadXYlxPWkbj31pJxemuk9++HhNqq7ukJLBlI3XaeheNSqquHG6LyyfUM1t3WbqTBepCr5/sblkZzhXCxbA2HQHcIdNfgb7E
# DATA 5uOT2XSmbrJnHXXEB7Oi/yLvPJuMZuNa/ON4p3QpNZzuIW6+lLQAU7WmgAirRLlW6iTnSBesH3zCKps4AqeryjZ4tHD3Z9iNohbm
# DATA uJo/9a7HVHSolZWooWi1Q9XXbtwObODlPl6IbOYBoA+pZ4ViE5OTtj3aDRDjbQAP+6lxWfwHShe1zKHRw5ELM17zSBswOU04QAIh
# DATA Il2ZrIubzInxOdPjpt9CtMpI+i1uLxGUIaFGKtiL7qSEOO+DbzenYMNP6FbvjoF/0yLwD77s8y8b8cgPDACZ/E2Og/hbJvYJ87GB
# DATA EOfPvZ+czVZrQXUiqdpsMRdjp5xVUYCmJv+S5EtWIMi/TI9H2tSjw+F04IggjjuCxy/pWkeEewQsblTQxQu1hegcSdnBa6mSuOBs
# DATA 16HIduf+zsb6XvIT+rHz4NMd/ffW9kfbDx9uf1qnrMy2GbrbFY2jHjZgW1UjOk3xagctuAIsjqZxBC9q8J86P3m4ff/7nY3P3GuD
# DATA K+1EAqVpz+ENrTc7UfKaVEzN24JaxVRP8mEBMQrd4rDfb7GnMVhCh9PWzQwECLWwHXQq7XRw93c6sHs7ndR6aBf9Z8PZCS44/Nkd
# DATA NHY3P97b2HlUT+zvT548lt6F9Jz+qVEF9WTQPTnodZMbnWZCTq/9aU1fLh1BlSQaKVfW5HXC3DG+n5/RVSJyqyLxefdMcdGTjZf9
# DATA qXAV8KGOqLKaFnDvc2gH7nNuyRPDMx1Q+urv7FXDXCbNvSPw1om6nc5xNUXkSwkWxtBpEGD8u1dfIYz1H/zL//77+N9Jd/LjA0Wu
# DATA xmffXBur6n93bt/Gf9X/vH9v3br93h39jJ+/996dO3+QrH4bEzAD/33V5P+k6/+dayuzYrJy0B+u5MMXyfhMCQPDW0vXr1/fybs9
# DATA RWZwe6QFIvYh8A5GV6DCp0imx0rwfnYci2hU5RuqliVmrfr6p3+DJRWIGxDK3lQ/fZZPUe3CP9Xt/3jQP9A/gfnov0fFErpXwf1d
# DATA FdEcHC5ousjENKaIu/4T2tR/Sy2Q98zpq6vgNU9n/R71gem07gPqIxRzGXV7ip8dDtSAEuNBQEoTo5Ewt2Q1aFbfKFEHArUVm+I0
# DATA uqqJMQRu9HvqRUuE5ZCzFcodHPNno0eWpEOzr1MXee9ZZwrsr5j2+sNGv+hOp2e10CXUHUH6iNyeExFtqKqd9CFmhC4EoyGm9+5S
# DATA HpYT/X0zccV57hIvfYP/rdGwkTXSyInB9Yfj2VS/NNO7NdIWaF8bD/o4/Y6V8jw0Cg6jNx0uXoNrLl7wlbA0BisZSMInxTM1/eo4
# DATA qC1fT4b5qWpj7vxAw6Z+9cePEAX1LhwcPC5HFPuHalGIt7SDWR/3bQ87nf6wP+10uGek0x89VxshdWCUrI2CtCwm+BX66oQzNIrD
# DATA YyU4aJfgczKWGFSTC6ONtdGyYLJtwIm3v2CNTsGRCH+pyZuc0Z9Hk+4z2AxRH1lvjp6oZ107ByjmjmZTcQbUfJu6dc1pfDytlsac
# DATA QWuX7b0Z6NrN9xqr6v+twWAHEJYNZeBHs7mWXizS4538ZDRlWldoRRAF89DSdhOsONnd/SSZzoYwMjgMUCKV8X6DowauJf6FC0or
# DATA 2JgosbA/xgQYvNLuV7wP0dnzs+WPRpPT7qSX95YfT0bgX5vY5ZRv1V/wzs7ABc2dTcC3wARxGqQLt0ML2cjEAQUp354/eewMZgxq
# DATA 2cDewr7vagZP9GWBwy2cyDUEURbzAi7JY4y/FnHUK+y5d+OGnEcnw6hdDHcvcNn9dH2mejjp/5hhK0Av/WGu7uATpGn2c3s/7E67
# DATA qpTvWo72rigYkfio5h9o9m6Hj5EuwrTQmohrGb7NGlw2i4/jPoQaD6fLe5wmwp2ol8unp6cQJnSybFqlPC22xXBmHQ8PxUNyRaFh
# DATA W00ghLl2S8ApwUn9eGOPjfBr2QJO4WqjhDtsR+wemB8w9uLWgQlswX8M2W4Z8u3gE4WmM7xpi31NN3pkCNqUenueLVUDCTDui2PJ
# DATA vHVT2zGFObPMmgk5LbiiLHk/8b+dZ2T0iReIcLo3irSM1P138iwv8WlktixMsronMY/5S9kWjcskSRBRo2CVcTlEgHfhusz+8moG
# DATA Gnf75vfqyburN+E/t+A/ty+wmN6w95Kb8aalBVDREP1BVrr6AYzEvIXBzZwcdfuDvNdEjpFoX3E7iEzGeUYWohY1bdaTPdq8MUNn
# DATA xeT93mdFfTLMUe3ME3MXrM3gZ3Oiih4mj7d392BXoHOtHwALnVO3u5MxRdRZG57QteCbelJDaIsjtdGnmeOCUswGcIh704a+sSBQ
# DATA pld1HQrAsx+r1huz6WFMg1ZaWb8YAWHtTqmyBgNv1NIfAut9Z3W1ubrqxddQXY3pj8GAFY9SNM1xWV0rfdOKdpjPF3/RLXSJml+6
# DATA Yfuc2f5yV1WnfyjM0cMX+UTJoQW4yxd/POv2QKYbTbuoZ24Bdk+3PyRzlfGih5ufw+IJwwCvneR4ocVRgf3Cd5mJmtXZYIDI1bVJ
# DATA ur++/MPu8o9Xl7/XWW6f36rfunOhvvFC7EvlUxJ5e6OcmPVRf4rSe8/mL0poHryNOcnVhxhbp7PIT2dF56Q7RgGF7kQgoKzf39v8
# DATA wQbaStTNS92dwNcsfbC5u/7hw40HKIf1T9R9Eh8/3Hy0uUdP85djMEHC043PHm/u0NPRsHNMmV5tFSb3qp079noyScFs7+bOyPD5
# DATA cHQ61HqBRNdEljHoaR3aAWd6UBfbJoEbd7AAgSKuZnWvBHzWmU66R0f9Q11GLutqcq9FTcAf31tdfW/te9+7+e7t926vfu97a/rW
# DATA gqWwB5FC80a3OUQn74R7ofbuDG6whVlEcKd/doayWWRkHdi9044uRoNIhyN6nmaN2XisZGEL2KfrMzeUre3Ozsauor5qLR+sfw7/
# DATA fLqx8X3499H21t4n8MfnG+s78rJStlCFam00gZAEbD6x3SJXs+4EDh0iPrSDHgEXwIakxd+M3vbzrqnH4DTAZ8lBfjgCrBBTUB4D
# DATA TgpDO24fZnJfb8l2W+5W+xg7ZHa3tYv4jW9vdT7ZfvgA6j8rEn0G7qLp8gUdV+BrPVammxscIOLnp5aOWAJFjhiGRuHnuNoS6OeH
# DATA +WSkGGh3WCQQFY4HlpF+JKloJBsvj7uzAuNEDg8pJcKJ+p1QAwkf8IZzwYXN/H7Lb9QcODWba77LFc8z7ilLYTT5uIjHEeLCmEIV
# DATA YQrU7DKdMxfEm7fINblHPDdFf8l29NzSpEOldt/ctbhWydFsOsOlGoJhsUjQV9vqleT1OrZVreEQul2xh54U4NxGySiVQJP8WC3u
# DATA XSUvT9W1nrp40j1LVKtD4gXdAUKyJMUYBH5NO7rP0IN5yWHF55ZtNdnBXm/xJq+Boe3rcIG1cgadB3qVUj49S4P4sTYC3VTEbnnt
# DATA 5vKttb2bt5rvfk/93w8DhJuUe/oQVvNDiJJW7TEJd97tasLRNBMLjjbIwjaBPg67g13g64hUBuIqZjgHX8Aa8vssCzD4UmE9BLd9
# DATA MxJFChk2N41xLtI+9zrdaRqIafv67TohvPtzJ74VOYr7iGhkW+BnqcyCOBPEtAURGTUulSXLak1fDCAAGmdt9CNycyiOu73RKQRI
# DATA F2IYtprLkO8xaHYOR4OmOAsscqHWlfHCSPssPDL0d0rqwqSJdR1iD2HHNdtrctXAn0/UwoHeqSaGojV9doCP9RMsKYfqFS8KW9QF
# DATA VdF906yP59MP3/LuC1rhzaX3dS3kKkqjzPycZZHA4mqNtumbVUO6KkeRc9jOmtuC7ql7GugakrnpBaCP30XZRt32qQT8unVzkT4/
# DATA 1n01+lhHVJViKsevqT9RVJ3knGLaJZ18lGiIcIoCU0GwVPGebY2ScAtLza7MiyikfgfNqVyrbWVZ4TvXUe818cgaCKYr1KkapFP9
# DATA ub+81vb3SeW1Ye1O/c5tuDeo5rJFFkbCDJAaV+v7uklxDGYi2BGkM+aUbqGDNU9guDwpVoH7DmOjZwfh9a1uOJtxy8QspHwTA9vM
# DATA sJf3eDTfSe6bpUmUUKQ2yxRVlNrZMclfqDGcHudU/wlqbpADdwGiDvy6QILhCzneH4kS9fNBD6VM58pmD05IVlzKgdRUj9byy3qM
# DATA gZVxrrYhigyQT71ySBK/0fNCVgS9zcBVF6Qa/RbR+v37Nk4+XloN9HyUfa9jgrdrkkOZemWRwGxn61aT0382RHZ0XqiZpZ3gqjYK
# DATA J1tWQa4zCChoDk+UiSN28IXcUMDxbA+jH7WRaOlu2dg1TX460GitO+47V29NJtVzrdWtofYJ4mohSAfNzCsHZ8t672BIj0MTQCQz
# DATA sYbdoxwMY9ZMIHGOrOlTxnEYK6mTc9MiwtBQ1LKoPdghHkPjMKFcAOGkjpYO0ypQz4zyIth30LKz36YkMHWcS8ujR0dHRS7U5Kv1
# DATA ZI28INxKNfzf3Ln6gGpsac0h/UQ8sT9E4c68oepdxoYybhzzCl8Rpu9+ir/c7NPOC9zc+EUYRwMFrQoHQakgCc1iVBWnn50PNEiy
# DATA usyhIRpX6C5pA/XDboLYoom6d/dHvdQLQwXPdAZH3ufetMOI7FDllBGio28mKu/3gxkZS3IWxahpjIQtEGUR+mDyYXvxv/kQHGJr
# DATA sX5kd2ku9N0FfmR+hngsgQgCuCRunw+UUPzcZ4XOhEA3RTXvx2opU6doz0s9bFojy/lFvdeC7sUr3cAq+A4KSu8cjFOs08BIECcB
# DATA APs3LVPLGr3jnAfX1KeVN26T+nDhUAwsojEVGVbS6pIxtpNcUWfT8Wxalqe7zJ5M3jCmy6gNgDU4AFuyqudgBN40UBsP0pZtRRpX
# DATA dG00eKENf6Ysw8kQiHnBaJgYJ6Bx6+qJjzXTPxLfy0Ght/TwrCbeKl4A9WeLqFTVuNQNPgE7wRlcZJwJ0IGXRePwWHWoJois6Bpv
# DATA pxb4StD46UnHeDtIyVcUczgS2N+Fuw3BYN9/srvXWX+82dnb/v7GFhDXHZ2QHn2gyDycmETTWkXccqp6tL7zww/XtzpPdjd2ttYf
# DATA ofpF60y7PSU8qRqMS49IomvE+Hh1j9d3dz/d3nkgq9OfQJ/E5BinAv5pWAZIaIZnYF9WsKg5Fqye0H/KO13TtHbBVnnkryATAHRC
# DATA hyoivoBX/wJjz60CLMq4+ixKLNMngGRj2fN+2vckDXkZgW1o5Z9WS3up0xcdrNAKPlR/Nl8NTJ9TeXujwvMC9YgRpXYbwFhdMUHf
# DATA u8Umxv4h6+0U/R8LXMU6WSoLFhb2rciq2RS2UREAPO6egaG2LlW7rvUlMjn80Oo7tce2vpOpuwVcy3yrL0UYuatLMp54UNd9ErJ/
# DATA CC1iKpPyl5PhVF1adCFTZbYw7xWUAKeSUP/I0t/rHx3liPJHN4K72OhIzRnwEiXxetwYXfuZ2Z6n3BU8Fjz3qZ589VD/KUOymtHh
# DATA ChR9bcd1h+GGr2o383oCDhylHudYHW4q22XvgPsCBURO5F1M8JbM8093e6h1j9qGwiSapjW9KGXQEtfdsmU6ESn1HiYN/1BPcKNi
# DATA dvimv3MvtFIP7EpHLCg0k3MrZFyAdNjtnamH6gaLccmz/et6Qa5T+rWZRiaB4lq3S8lzDpV4Qp/O+QwUdYptTwtunrqfXaSyi6i8
# DATA odzoRDYoWY+qomkM/zazluHJVNc8GvZ4kqsePDueGru55Ijqvk7CcyPZQctHYpfBDUXqTc46Sujx40DSB2r11HMTTEqGeSKD4dFx
# DATA 4SFMmNCZIqwwZnLqTO9L12I05k+P1SGBrn2AOz1RHwCbQ/vCGSis/W7dhw06KB8vxCGKzrD0AYp51g6DCruNSlFecP2AphF/2WRV
# DATA iK7C6y4vakgMwAZKWc+YTLTvajN2hCyW03ULdFpNa61LbQTENHqpK3W38iSoEuGBDqulyEE1TMvcvRlv7TvJuvVNAvuKkn8HI8Vu
# DATA WceUGDwf8kBHR2LAuhke9gGkHlH8kwMloPYGZ3QHbEQbcsL633yK49Osr72ae/HrKuZVfpTv83hJmw0h833Y35Mczt/YnPPpyM5H
# DATA FBMCtrqxgqRtzRPCMVHW28W7rqu2Z6ay8pjL3HzWrW/7ig0ptmKGjWRH82sHXS2290qYpB4An/F2lF2yLBxhj4J7RxgcK0OZxVFT
# DATA pdxw95P1m+/e2X3yaBf9WijxHodBNIrjrnpZG3vAxsf5y17/GRxPVPMkyDzGlLVV/X46TMkchBIw6uPFze3ZYHRQS28w6c8yl4cS
# DATA Re4xF+Npus5b6HobWJ3kjLKQeU7FtFubU4YeQgHLdfy1mMvouhPUWZP5624iphv1SgU2PVOPwfrOohfzKSX50TEd9fBQpVEEgyuB
# DATA F4Tx2CgPgUNt6iMI3I0UF2Qn+k1JK+5VaqGWSHOwaAN4dVmGq4vGREDPOY5Sb62pG3qsEZTSQlQB6fuldYe2MvG6rDtKPFkmPMBY
# DATA cHqsJ2doJigPhA8+0DehZb4JVX2tQ9OjUemw09ZQS+7eAeHRu6urQn7QEeZ2spvJ2v/30//9XfADpPumsSlG7nQmkRIH884Nqp0X
# DATA 63rJu4gIiEX34X+zu731ANHXS68qRHCuduMwTw2RwZQvJFWifAl6G/LSawgzlyAA2LyShgHYV1XR4nAo1WxWHr+79j9CmKufuOfb
# DATA j/98b+292++68Z9ra2u33/uX+M/fb/zn9ukwGQ2VMD1FILBenjybdSe9BO0Vd5PneT7GKCc4YIqHIC4E+qWcWR+oF+pAQvFoJCje
# DATA 8DjpnQjh5CeELWHiMtVRHI70j/6YU2K+eWTo8SB/aX/Mpv2B+TXtmlhPmx/KxJHmJ2MgFUtLe+BimOgkpKAnJshEnK10aWd7e09r
# DATA 6gkr2JRbRvRFA7CSLT3Y+Gj9ycO9zvanWxs7Hf4yXRmNp/ajdOnJ1qZXY4FEqcf/ljXQ0Ohp2dL97a29ne2Hncc72wBA6dY2Ozpd
# DATA kfknGz2/RliiyQh6vLu5t3HVWgoS2O8/3NzY2rtyVwZ9Cgl8tP5ZByrofPj53sYuOEXaQBnzEp4rERqnsLO38RnOb5ruPxn2p+2l
# DATA B0Kas0p/3PqszcI1XULc3NYwn56OJs9BPmiwR1APEmJM9DwvUdqp1omSZfpowOZyS/uc/bO9BDyzpS6MkLhyaeNlfrgLboctcyb5
# DATA PCZVG2cFe6Vot0YyXiKXSuwmcKqWknmW9jcJBrq99GkXeN2HZ5GOqbnQS7rx0eZnMDv7dia2YCYw1rH9FFJJDyA3jX6kmOkBrOjT
# DATA oRSKCaaiR5NoSsAJKlqpXvr1x4+hJa+h+7iyRWo3CHfpKN0/t19euH2h/ZDs3X8c7wjH43IxMlvYDlkj340weRxGlTlIu+QcEUs6
# DATA h7IHh6ABNeMqDrtj8GHtkMxNDyuyE1Pr+F+Zu07fUngHOtEtxtXU0MhGf9xxSmICvr5J/rfkhpTAzbr/cpAj9tBqghkD8EW/6OCG
# DATA OewWU/fxDDP84g3Kv61JnMv1hIsdcsjv5mOoR83fMJ9KV6PUMb+CUEhtZSalp1paMGaqSkwAPQHE6oHSO9LTdU/6A3QF7o/vYBRj
# DATA 2kzJ7G8BX/vjVLZ5pA4C2eX70LdzpPEXyfn5UoIZ6Vm2hN94CQKpEdRUx6ORljuVSDmagA/V8tqquoeAFfcM99t4eld91T88GdOn
# DATA uboOLevorx/N1OOxuvFwkRd3qgtdXOgewW/qUL9/hHf/64PRdW5RPT2nebhICtgXyTmO/sK+701GY1nfEcUOl4xRv60epapN/R8Q
# DATA Fb1wlFEYp7Y2mQ1ybYwTBiU4ROnwaEqxLxR+jB8QXl8OD3A99Ol0t7GuqUFLiYF/mIOirNoidSsSH/q7eYeAHrRerjsk71XMb52o
# DATA uqk6jR/UHRZ0UYR4kaO0l6MnRLitnhJMdazjeARph6ag3MEpM7c7PZzlQ/zvEf43ZUIl2s/CLyrKcjKyQ3VZPO0Pe6PTGoTA8t/G
# DATA W3Ad6VHPjFr1kryRDwcjcOBHb0E1qvv5RImGSDBAjoR48oTJZXI4UdfpnPOa07y88fJj0egSUvrWN9gDV9sHgqqoadsaJaNT8Nsj
# DATA WboPZmlky6DRVXyC7M6asxeK+PUBvg5QzRqWUCsJoztBL9U/elrcsOdf/Xh6DnoZnAR1gVX8AvQ6jUdKqtx8uLm1UZqnMzY1BU62
# DATA N+kp7gyGmpw7Z6z2EDso5jQpImmejNVlHo9sQklueKLQxgK2dI0RQbQE7ajTgg5GohNrNSRGbNmmr7lgaZBvIyFfPEHxzWAVHSQq
# DATA CK87LOHdTY4G3WeFZs13FcF7KgLhqV61wDncOWY+NyE+MT0cJz28Uvxr2xhRUFlXFh5iIigYDEhnb85ipbA10u9ifOZFGj8+0YWS
# DATA japZulqLPEfw59q7J9QHTWwkgi+LKOyMBCh4xtUKHbqrvKuktLGTH80ovDzh8jo0olfH29to0kUfKn2Ta5w8h9vTGJTjLWyKvKUw
# DATA KlWJRK20gXtxOYZk7AH0HfUsMB/U7QHzQWs0ZhLdzFvj9mQ6SDPhlDCBvLaMRTFGWJnBmXMCRwX5wnO6Q/OdZ8pRxTilqS2h03Yi
# DATA DCRlcO8AwkQNUUY681JKo1yNIvt3V+vn9puLNMj6rNM4TETVjhwo7yXvcM3vqNuxOkBPTbZ37CgnKpRd5L63rnBBrSc3qoYIPEfR
# DATA Bdlr7dnRH06dsFRbBH7deffdW+9W7WDtSUHXK+E4qXoOfl2orWicHvcVJ0jVMzcKWj0ozclMkxH49OnntO+D1xz84RVBt7/I10CI
# DATA a5n6pzNTY7iGKFXqipmrX3PKY9TlHyaro9WbN6vm58kQ3L2TJx99moh11PXK8BJqSGf7FKrufNplsBVdiLrh8y942tjtbO7ubHxc
# DATA 01/pvuJo5MOSAfvfhWN8g3FyEJgdCNoI4epJGU/9SSBfE2fQ0C9jj1i76SVFLaujpsPPXMu3G02jvinU3TeviUOM8mxa+6CpSEP2
# DATA wf7q8vfa52v1dy/4QNd5SFkllYdJ4W5hKoLZ8IQv+mQvLmLEmkkPHUUvOpU4EdVYvwzd83JSAM9UR5AQyYHbzcY6eVhMoZKWfg2J
# DATA JRb4Cm32diniwEK2WpEF3IoRi7bFoZO4F5hjLIK573Qw7FzlSf0GRlA6iriXgrczeHO+pTWXeQdYuWrS7cI9vU787op8zKhr4S5w
# DATA MnqROwzsqtyE0XOblkRUKGG0IMD+BxhCC4+y0DoKDgL0Dn7d1M7myGTHMd6KX40NS7XODlTLIiwW1ZM8TfRZyD7+x+GWZqBxDmLW
# DATA U13AOnpNq/jAf2sM1X+HTO194GmXYLXxSZrHaoUVXTE+BN9xokqf+ur0+9TMU0+LzU8dFfZjXAq2RNSAYXaXj9aXP2o0V9rvZFqJ
# DATA XbOcVPHWuv2VfZD5rNVfFezl3DkKJ6eS9fo7SVMHbGx/re3hGgF9IsHCfnStxbQFLvhEQU66Y8JsomputnV0bx28mPAL7/QvPpqD
# DATA fDAC9/npSHVkND1G93vU0kiXf0VzY1YLprUW4lDd+00gQIT8OozjRm0/wtjaYmZ0rkbJ7MDcmdoo/3Q6Ql44PEsNK1L/zQTqIpqJ
# DATA 5MGdy3xxGMyLeBRuhuM53N3jtByeqYOPvjHGa8btjMPsrLhwSOMLpJN50lVYfclUzZU+3FhuNOnJ67w5F2h6D05Jc+nSPfLmGCxs
# DATA auYuLkuU2Khg7GlwP6+zEyMcWHW7Z0kmy8TdPVu65ELazbhQrie93T1xKzLLLIEN8u5wNu6MMTktIUpqh0lXvaHemZTvMp0WBVGS
# DATA tqp7UIwGMzW9BEzQaLDxiRRM06KCaR9phsQ9wq+aMM3T4wuB9GGykyO0x40J+EIXOaX4YomhyEhL1K4IIEIsuZatrTHwmDfPM6Tx
# DATA 3BpNPwKPj4hLdwDbwYBEyO8fbn2/Bu0YXj+HQAdTwEKWmgXTzwsJz4EylgmQtDODpwOUdBO7mLKHplcsbIDpMzixTteNuKFjlWph
# DATA axjdILtE4Q5OJWZufrD3WZbFm/WrcGSoB5s77pzGK6E4bK+iWiCNOTXBdOkHSKVgZGvyKQtXrvtFll16XZHzysWJrTAfV5ha76wi
# DATA uCqdVQpz9zrkHNjggEf4QDyzCzbAeVu2tx5+7mdusb+3PoQ8Kw59qjg3PrBpVcKXyUFMscyHF77BU4ucBf4zHNWyavm7dMXFUUii
# DATA O3/R3RHBLltsR3jETqAjG8m7RqHgDo4uh5ZD0Wzh5u/LnWjgcb0e8ELh1aKHPq3qtjw9Wv6uBbzkzXV43B/0JrxpeP9VchbLkiUH
# DATA CcUx7gJHiOpmLI6f3jsFHp8JtY8+t4p/O8g9wDswXzrwjeCtBCHmRjIAojPOVGVhHM6s7qmJVBeDM2dZi8i6msFojoo9a7gJGoNJ
# DATA xC/kLNJXfNU+GoGMrC/mBTPvSJuT3IR14m9nsXUJXzxQgoyPLItaCgZxKrECENbIZQwAhvtbE4CTx8HtFlpAa7ENBw6F8Q3HZ8oh
# DATA puh+uEJ4O7kOX1m7c+u7ty08AHwWiPs+LYPOjbv9SYEpsIsYvK7AlGeQnrrGZBliEF24LRmuh6pYYCcKDA4yKVNme4xP9bWvBLIE
# DATA ED8OAFYAsWQwLXM3eTH5fY0OIOdDB4feAa+ZFv7pHHEJ10MJ2xGyZ5FdIUbhO0ypR7wp0NmARP8a/D3pQJYuu1/ROG+eVzVLgv5A
# DATA DUPtRPbUKpLlZfyakmQydMMppQMAU56z/fBQi040rGQc7EqLY5E5k+xt8iUhXjomCJGtHVvcwf6hEgl+Bps1ddy/tIoCa9H5OtuZ
# DATA QTWadg+PO4xDKUaE6llY86vM7w5Vx7VXznC4d7hd9OzL4iaYdJ/QzNr7FtVstX7n5kXqd7t62/Gw9Tfeor+FBSflyiHGyVK1K+RV
# DATA kKo/uFXaEygSQXQWFMZIO9W1RnGchtKc0dk5JI5qcKgai2pPhn0TrxIEGeul4g7oAKFeU+rACCy/NAa6TFciSkG+d9CZU1HSb+Gz
# DATA GvjeK1ZVyEgt3QnSSS3eQd2hGvB5rB6PyS2E/YGf+82biOe0n3qxAgfd4vjpkB2FkuV89nSIaEEOLYWNSNWAig4xVUE+AcjS/DBJ
# DATA zWY1ZWBcVAI0A1kk6SWNJTqxECQMt5qWqW//3abG+nM2BCKVoEUCIgBYecif26rVK6JlVAj+qwuBIqPov2TH3vFseDidUdjw4XF3
# DATA UrTSu3/4k3vv17LUqw1MLNO8GIMfJLaqqoc6vFLQSo7g0+ii7txUwT+rhsUYNgmHwnYS/9RzN9rvpJxOJno5LPkffuAs23cYX/Ff
# DATA oRaDMGbg9//i/F60fujwaAIyVxfyRMGA7kGaC1Rq6Gem4gyfM5giPyv8m2bpNvG2Ch90S+IuudPYr5H4nKFT6towKFb4JZ4U/tuS
# DATA buo2nqqWOlX8vs7kywl4tc2RCxKiKPqxAejUtpki7a9pUjg7Ou3osABE9TB5rE136Sn4gfk98HuKFjnsQIaUgP6+3HyB/EPJeTCi
# DATA chl+cxC17jP8uwzXXSDh1Dt1xKalRdHTFMtqsEINJB2bVhrUsJfDLIoR0ZXpuI/eefD2Hr7lzdV04fFwPrBYG3YgDYpUOvDpO2CL
# DATA lJ/jO/kZFMF1x0/3nRp96Dkq30puVijHzZj17cWpMYtXuKYXuIIZwjoT46l2gvZYjYfJR8KMg86mm4lzE8NJiD0ACgqSXlQhm8Fm
# DATA HNfuYIIxc95G99qJ2y3qh3qOkWEmZ/PpBGZtgquk+SIuTHCZxxOjRXQp8XXHfXL6an5zwu9U0cHnSoy3lceEW3NqndJRa0VQKpSL
# DATA fdRRtWAfz8jj3wgTpnFA20SGI0DWTcVhUFsc1xQA6gkI91m0IQCMZUHfCMd+aJxGruFFMTcCPIb+vERvrVfuSncIKD7qhtknnDi8
# DATA rOsOpWw7eYyuBTrlhsyurP0j6MbhFA+QiqXgT24hCKCpgRrZeeJ96zvhaCzGGYUVeG4S+mvhmgGrZyucZ0kVyTNgnhNnDI5qTi6P
# DATA A/hVo6Yo9ZAupBHCTS9RZR0pCJrKQO88ZwvrlbIgb2S4jw6ibAyx3DvYLMmGTJJoK/FSAAyYEm7kEYJ279oOjQjtJl2K1lmLVZpW
# DATA Hn/kHiWCmbvdTR8ZiIHPsjhE2E068ZekO7+3eSvdAnKJTU4y5BN08S4OlUyiFS1LYS/jU+dSJgykvgu2WiYb4DAxHHnby1MvkjW2
# DATA 0FxHOBjrUL+T0QuAMTCaX8JOEQ/Af9G/9MqQ3To4xeiL75iwyFquglMwG+wB9BUYb5Y5ihcXONn21Who+tMS07nJwTpCuy30vsaL
# DATA hdww1O9gE7UDJWr7vdNJJtXFse6QHDM6pBgAGokz04p4eOqikKseEzJlrCfHH6RzdHsc0BxaFy2SeTNem+elmGWVAh8usUlWws7h
# DATA 7LkitrUZsRZs4LsVnZaw1xfwimmoRwuXiSNmvc3kBm+L7WQkzD7DYsV9Jhy+xwk4MH/03uGYTgWikQeOoob66261EjdMeDHPgxiW
# DATA lbd4/gjt8tkY5CxbCOPKWzoKcI6tnaayWL5yzbS9HdyX/KVxY/wja8PfXWZxHIIVLo3v4+UrUF1wONqgHdv/WlriHlfiiJLO1TMc
# DATA pZdwVplbW7il2BuNd1bcqSXcs3rArWASFtmQ/rrWAk8wdvWJOYKV+atdcQt7nnORPUyzvTJ/KxvLCo1XQ6UVPlscdIelLFHzzLpg
# DATA hQvw0yUdleVnQxNcJ7gpcENBk47dzRiB4d7DtrbJaNxHNgcoFA1QqyE0Uw1/atS2Rk9m8gG3BcV4glq5LumBG/c7neSD7tmy4zS6
# DATA DE6jDUAqTck1qOGC9Umf0IQ7YVyY53n8gGukdvAsdzhihAIfrYD/rPXHNrUkKKrSRorSgPqBdsExp4QfBx5KMa1emWuSrQ2vILof
# DATA 4EIFYTbqVnEbPRrG8CcqoaiEyHvZoMDSbN604Cqo0bJp9YiX5bw/vmhAfOVSmD3YIelYvJ7cXv3eHTlkI7gdpQZZ5OnQoIk8HhWM
# DATA KFKAskU1lCwfVSOKuP2ShDZEU/AnTFG1Ox6qgvbZAxI/qYiIrX3QxKDYnzC8QBagFthIIrXqF0nIAFT1NqL29u1bHEqbsD49uT45
# DATA XD7sqirUcL3allXx6w7lBnutos0vupN+F1ejNjecV20T7irPy0Xi9qeKZx2lh1OmOphrhs3/lIWyciRqpcLuY6rOjt1LcIr0dZq3
# DATA u37p38Qd8gFBWimjDwBtys7X6mg31Bmh/SbthEU2x21SmI5R+q48Tk4PWy1vOZzcPbJZ9xD6k+DYWvpRBzI8X5I7Y0ecisKA3qIB
# DATA 4fuKKe5TJXiEQsm1oqcRBgs+USfdCfBRcFQn+oHcHvmC2WNN2Fm+lqo4VpN8SOAEB7lBjk0vcb04UuICNEm8scqOSP1R21DHqA77
# DATA AfkCBue7kFA54oWIyCS8k3BWuSfwPhMpHOGzkuukK6IAtFPiCydldtrjfDB27NiOJ4w1qOjec/kyZUeN3rsGtCjg2tPhN4C4BsQA
# DATA Cge77Ho1ZpnqDFo3aHDRCi6BaubUlsUODi9VyTQveA+mzi6wxtE2hZOTI42WCnlLS//aA6qTQupgdGjgCRgw7uhwOB2QXV+97LAn
# DATA qm4fnqWhx5YpapKahD6ppgw7pt7f2Vjf036oOw8+3ZnnowpWlDvaiuLGQng+pbb937dDqevde1nPUpgygCLWMyfdEHGdGke4gtLt
# DATA lp7DfHU2PrPFz8B/LI68AGAOYKJ0pi2u4+tQVIaOwChcByL9NGoZvkL4ZjmGDQcZ6YMjoquLJrbUhzgvQ2S8K0pdS0WxHlcG7t6A
# DATA D6Xcpa4aJiqGpkxRfIrBqsXMby1KrmbvdK3VqzhhaRfgKu+rK5v1lirMH1LPJpSvxrq4FLzyr6+X8ZC7hEaerapbI+lvGGrhQzHj
# DATA ro3YeN5XxDZ0snSQfzr16ss73Pr9Nc7CSSs7T74L192ENTn7wdBGodXBDAF2KvWtnUXdHPDjus0rsbj92N+sPd+/QiLH+84o1boR
# DATA 6xUe40/zNk/1BqrYI1UTWbkX3nASyyeyfDIjvShj/f6uLJlvN6qysFE7IaVeGGLsauSZe4LqpbLgzmEtJfDYw+kAKXO/0Jhry0qg
# DATA Q+XifFhZIZwJnL80vcpBlXov8IlugG7zeX5W1CSHjHGM0tjSyDC7qvnhsrpXQX4Wt3EbJ6V6UJunq6t7HYqmVbFpFyYnqEZbimRL
# DATA Yez0klQVMglQA0GR9Y2+hr8aG1vbG1t79cT82tt49Hjvc/Ng47PN3b2q/CPlpJIOgGeYpQVU5J4CpY1vDSGyGYR1nX/HpaCMNQjw
# DATA djq4WLLwugHDIB09MQB78vlBgM8kQForMCl+D8hNqkmQ+AOwCLyHOLg6lbYIKh5gRqBY7b2S0vUcKB2SkWlV/XyMWCvlkLRpIr0M
# DATA ksYR+UV/NCs6kbiI6HVLwiegejdeykwOqhY5YMTZHojIIBsvM1kJ4xd/6ViWnVdLAjDIYpUFbNB93UrQOB3rjWeldqdMO3jFPrSe
# DATA XpAYRnjd40lY7KNE+2XRN86oQRUXSLOeIxqd6ZYLwOsM4Q0BPIGMow0m0AXUk2g8EtDhdmAnwWpccINy6MAFToMAABlhfNo5BWJT
# DATA hnkPaEsG7VkMrbB/2mmVkohYI2gAq+PDEzj709eK+LXF0YScKnwYgMjc48bodNBJouOe2ECGPGdzb9OYIa3fSDOR+Fnu0Wy6vVKv
# DATA 7e5tim17EcfxQgHLOYbu1LAp2jl/7Yg+2D+MLXliCDQtPGeez0IWbdor1A7ObFikZGWcI4D0tTc7GbNlM/PXk9SuRsF6FXkoLEnu
# DATA MG8iFhL8s/TFj2A3BGKUt8OFCBXoX1zVhLF0ILBsA4MKYwhjfMAqc+YtLHFWW9MF8obson8rkZOmNwyD+8oNW4ob7Zsg1PD3kW6W
# DATA D7DyQjBvwSN0fdEdV/KphEdzUnNhFq4r5efC916uJ0LAdhJUoWhKg8Z9x+NXEi+ik2idVMrUqrdMtA91W+ByvsyO6PQdcM20LiId
# DATA zA9UFGIoVX8qGjHQbe2Kbi9zo5VFkFAuj8l5L8zbtTr342VNVuP5r2xVKHxX1aZu635HIFNXvHB/iGaO4IOqBgKVXdm0OSGMOncX
# DATA lY0l8MJUWxrSvWUWNFTUoHREaZRRRCoLAnQAzUCAb5Znm0p3WGTzsiRE+iV3osxKSjchGRJMqeOtwOeKTAGWEAf6WLEvHJLfF+8Y
# DATA SHwNJ4rW64nJQk2BqQs0Bjdg90DyOXVjeMI1xELkF+r2wYkeoO8qVaXzlGjzFWlvRZkWUWXp7d1wLgwl94QwXiN7Q69Ad+4YmW1/
# DATA te0leXNiGVDSwpaQja2aCq0dIL5ldDv8M6aWq96xHuW16D6V19I41rJv+oO8CUf9lxCgpHq8TIsqAHlejPq9As1TK2iynijOXyhy
# DATA OxkVNlPApGiUKhO+hQu+bvbS6ocr9w3mQxg8HZvpokZPx8jpoetARWV47dIcyOBocUNgZCeR8BD3qd0neAuQTw3QRS22gZkBav3U
# DATA kS5ubUcQc21vi+bQoVLNMqHgPBhM2eAcuco085mFOnZRh+ccoDiRvJRWyCehJoG4oGeVoA9GueEzPKHhwGAph1KxYrWS0DUXob3a
# DATA PfbKadZkZdUGXzFLUFCifJejKntKAtdrux4PSqvANoyWt561b3anjW45lJq9jSYyAQQ7393hqKyLbPNgRhdlAW9vs1dmaKcj7q/W
# DATA WxnsfFTFsrkujReKdqRcM5otYKEoIT90U3vbdMfTXpCQ7wU4VGxTlE/LLn7e3pHJlwKmYqpYILEv5/Kdl/8V1u8byv06N//r2urN
# DATA O6t+/tfVm+/d/pf8r9/G//ykrPp3Mb1cftZDuJkX0WytnL7e/JyeDC6Zt7WePJ5N8seAt1KSxjU/VGy3iKZuPTOPIWm2OjP31/fW
# DATA H25/3Hm8vveJZslWt21tvKk5Gx3ForuD0TNySgTfM12HTjZ6kzONyoSjj9a3Nj/a2N2zGUnB8xVfgU324To9vUOPMEhQ5yi9czvM
# DATA ZwopOUTtaMfd3PrYfKPeuy/0h3duRzpnSj3YeIzT8N2l3T3Vo87W+iP0DG2YFDhEGZf+zfaTna31h5ECyyJ/HBdG8ThSFfk57mzc
# DATA 39h8vGcK2JoOuofPZ2OuZPvhg87u3pMPwZ6W3rvWG+Emww30/j34bzLoDp+1rufD6+/fA8B3xIwp8mnrOkIyqqcYNfY+B0XcW6Gf
# DATA 98b6CYjR1mX23sr4/XsrWD2EPGw+2Nja2/xoc2OH4mkORyfjPpB+hNLSOFoIo3X7vYunP1Rb45ONzyJljxCD/c5tKrO3/f2NrdJS
# DATA t25SqY3P9ja2dje3t3bRpNKAXmEIzGFR4L8/on+KF8/w3+nLKT9GASptvOTyp/mBOqr9I8UV0wu1+w8HXXWX3FWTTVcvewszStVC
# DATA x1x1Qtg+H7JvLlxfNVQfq7lMb9IHTx4/3LwPGxGyxne+v/G5Y0CIA/O5oHzcd5gJQgBtRs1oQvNAeH0HZ9PAr4SBEaNwn1482AL4
# DATA fx0BAMjSVU0ijbHgCyN/kIunO/nhDOMnOO996BoSzOPm1g/WH24+wFlUdyCkrPiNnh4kcR56pQcuYbPFZk6uDcCEYIxL9Wvtu3jx
# DATA T58+xTgqfFHRsSdbu+sfbXTWd3c39pAEp5mDpS0JvUyPBuJ3HFIbLneEcXpNo2tqJAwDsg1wGO/6wFQQBx4Dyltf/qHGyjN/dhp4
# DATA 0L/3LuLldSfTKIwWvIBJOKcYlkYjvaDQuclUAJs10ujHXjdqHzQVq/3JeDL8SXf28ifD2eAnil7sr6lu/WQwnuIfmSr0tNG4kX3A
# DATA vcJsj5uh7HzEvXChxzMT11fMjo76L9X2Pc0hQQnffC0Ryq6wohGM0k5vhCLppfeds6y8995Pbr57a4Ej8GD70frmViwRlCFmWGNj
# DATA AnmRx7g+arXosPd7w676qc9+tzjs99VvnqgyyMDLnFDdPXlGJSYf5z6m4WpElwp8R7UlJGu6s3ah3+AuUaxOau/LY9FgsqGsJd06
# DATA xUYjzbLsshMfpdGg9AtwkB3vrbcAsK83OVyQTE0NtdOOR5MF9jWhN9ht/d874D5Mh7pwd6eKbMILMDpOSfyFZ/0DNZUF3thBcfvy
# DATA 9urqHJaNE7T7+aOHm1vfd11O43j41dj1cxqTi7K+dV+J19s7bqO1UUGemXAfRoxG0uGXNxn1t6tE+q9C8F9ktj7d2UQXqJIh2Hlr
# DATA iXkTDqkFuq28+WxiZ7a29zrqw437qh+fX7ojaKq/eiqBhXuo6nvycH0Hrzul2QA6ZMEgioIxCth2LGmHpD1WhRkcbnO0Oazzhjzi
# DATA 7SzIdGzPclwt2DnpPs9tDgabMgKx7N591+m2/bP8WCFFs60GZA0bxbGKpuyAY3Po9pDGDZ0onVK0p3RoUizcPP323PAmpY41OLHC
# DATA AuUOO/SgUcfcrjaeeM4aTF1VbzpHvRa1GGhy7UAiXtplmR+4kUj6B3N8QrNTRT8qlbtgnqJcwDIKzZ2UStenyjA0uyvkCeAN4OfS
# DATA KD84wk+HMmG3vNnRjGYE/nx2Woi9BK8/3NxaVyQIXsbsdB2RgwOby0Q2DCW75d2TCOKziV6kEgvmxNCgy4J42UduaKJ9Pi/bhU/X
# DATA UL/zcPPR5l6Y34J7W5bhons0zSdzRxfLg4H+5rbP/eGo7g1B/j6BKJTOkECha9iq+cr8oo/MT/NNhXCF47//yfrWxxsPwtQaJeG1
# DATA DolpepvYpOt2TNVaGLhmhIGmG7vpWk6F8S6+oauP+1I1/SDirDdveB+J3dIg2yOKsftrTQ8hVmfLsG3ABRArN3QnFrJbSRWiVBBb
# DATA iomulaHBWtFyRUmqLKnDZYQpWmLbuUtH6gY0J5Ka/q2wv4p8Q6LdbH6QUQl9vpxVb+72CI1x8gi78y3eRNgpnbOAb0a5OK8JaNm0
# DATA Tr4WU++Nu2dQBrgVYaEJlb8Tohvo8qsTNi1yryfKxnU+2tzd3dz6OLzdO91lRLKW7revarTQKE8nhLjvwtRocPBUNwtaP/gdsDhs
# DATA SOJRMAq21rNwAReEn9Ju4gvEouGnwP/mcDmtCXDm5IH6V6Liq+KT7gCTA0Mb+wKc22D3M9ARgJ2gIRQMVOSjWePv+Vym+YvuIM0q
# DATA IHNtNQ3Ae6xjVfdH+JpAdDEqzCvWcJP6KG77FoYO/I3HwqPoQPf9tr0MqeNJDT4keF767C30ZdIFtxKo2Oi+pKI7rq7ePRtOuy+j
# DATA WmrFh9U0Xl5hHeljRDOGirHuacZQEM4RXvRsSsGLhS4yGkDFJapJ0uxjjh48FfmUhatrYKUpDo/zk6524y5I+Yu7CQrt6/dtP87Q
# DATA fesdrIVmSotQo9OCzRX73Id2yUigqACOdpT78A51+46t8opdihiMVP14t1bNuHg5YR+9yVZPeK77PQwsA4MeudsbT38EQoQYYZz/
# DATA gGuFbexDZW1X4WyNf1LJqstiMfPLakhj7Wl1rdcmGLG8fD38tEFqaIPIrZ/DZj/pvuyfzE7KUmzIfBpeKg2ecK7JmO10haDHrJnp
# DATA XFsFf52aN6u37qxm7Sy7ArGRodUMs4izR8tUBXDOsfdmE8DrW3qfUiS43qjWgn6ZHuIHTuj3oIdgerDd3IhwkldEIBFBCUVDici+
# DATA 5iIq6hGqh41DJX9BUxA0ONSN8vjE8Lkxu1HSpy9XV1HBrfvBu4R/+sQ7mwOWc/kJ0rCJ5+ek37+4cLqjBXscpbB5oQE7W1Smp6o7
# DATA ivDc3/hk++GDjZ0O4J5ufLbn9YRmDkI7at68ukrhFLNfUC+0eYu2Ikzq7dXb8VdR6nGedg9Gs6mxyeOvFdHARaOPqXtydIngbbqQ
# DATA pnNn498+UZfLB0pS/Xhj14qPDjROwbvTQ0wAhzNAtkZzKMrLJtbUbF/3ib6PDD2zK25breQka4KtE27SjXSh0YC4rdbt4cNNMCKG
# DATA hnxDQdtEEEoNRZ6srzNgnisS1jRUTRM1crWr4A/ZheRC3m2CBD11nttWHYaufsSM0H4Z+ELAhDX1EbDSujgidXRb0XCTVE09+ePZ
# DATA aMoetJkhDcGhsWHpuYA9rKBLjEosSaymUpwrh/eKsabOJxuuqzobBPVcEX+enVRVWP39FeS4nY0toAtSjIvtHVo+9OMy867mQi3R
# DATA VOuv6THIf2yf5mWWMpW3TQyCBNekCYcr00TMV9/f2v50iyirlqzczov9Vuzr6ttm6xnT6dnwUCrChK6rFdF1Laaj+NbU34HmAhVJ
# DATA MKSYwiGq365S2sioWhLZA6XNJbTZn+7IwTqhJhuf3X/4jau5WfUDISolym5W/tKw8ULivzoazIpjF9Gparu4FghPt+yroszaBTpo
# DATA Xg6iBT3H7YN3e024+rPfRz4sFDfqoKtFizNBAEXrAPoP59srcrWjumrJi1YtrQOBb6aZTguVBTdY7of64KR/yFMrO1OyC+D0jSZd
# DATA zCSPJ0A4hwr3R5z2ZUDIBQ/TBvzntmIkxzlnF+PtaGqr+zMSUQVXaPEWP8pzVI68dppdif6FSZfjEeyxr5lMCIpRTA47Dh1Qh7KY
# DATA dkpIg6VsDfkqoAFMfKnNEmMrx+ebcmYn8IuoIcGZ8Ldn2jR4hpUmTdExnr24ClSdNLhHmly+HNNJo6AwriCfODwuzydu7CCT/FDd
# DATA IQUU/nQ0Rf0cBWECbion2eOG1K1QZNHj9033RjWBAPExklwu0BiPxrXM2/C6rBtU5LAkx16zABlzVpDqLz0wpfyPvvtGOSDnX6dG
# DATA de520RnIty1++Sl3eGTh0KN53RfL/u5lgeeNYZLAey7ooMjCJX4/CT3Mm6UeZ3Hhbm9nIzSN+mcKIO9x2MkKjQQXKD4EsldRKbRY
# DATA xXPDx6OOciWD9V/kmg3o353pqMawnxBspfZeLSubwGr3I1zMN/HKKrMAxfFI7MBwRU1ukdSG3tbNqLPy7/VR1t+zxIW7AMzV8S/L
# DATA 0VAWsF+VGBcFLrAXALFM9KtZ6fJ4xU1oqeM7LacrpaV7/Wd5AZSao2IaxXH35rt3auX1fxOOFVEkmjdwtoj97xIOGCVr+xadMq65
# DATA y4M+EPpBfzjCI+j4RMgv1M+sOddjdhEXh/JzaFPXuj2v/IwYrvl4fh8POJReOpecqPsuIBreqduasvkOwrw+WGNzoXzPbzJB9ug0
# DATA ZmPwYathw/M/sjO7TDrjBb4jhZeZoLVvePEXc+Up6ei37snzNkcfsB8E2rOcJxwO7wF1taK/ajJQOKomKBWbLuH0wBKyR7LNJU6r
# DATA 21g8yjLZP6OvQTQYV2FjvNgl8qfj2x4D9vDEdcd0KX33whjEzFU0IUip6hX3jfQG3N3YO9Pv2hWtos/7Q9LKslYLFbOo1rI2O3it
# DATA 7jah7e5qdlT7GBvHhz6CGaIH+M1FhrhvO76ItdD/JAj6MdpGLMgT0cZZcx9FDENUgJW7du6DIRhbmfNBxGZW2gauhjfeTzY+CweK
# DATA 5RYKDKGIgT2r+rRabJaP+sPE6XBoZIsZ2CL2eqyusvNY4lJGTdnzBZwWgeHk4MY7HozOAHsspoG0b9VdxkTPOhIwJgKaYDBsZAMv
# DATA v1jTebpcRZLUhVIVgY/TBpIfL7IkjFbxXINzyIOI9eGWpb8va12EoaZBwMvjfIKYiuxLUoKFHWc7Hz7Z/Tz0GXFu9VK2lYhBVUJ1
# DATA REcXmyGpjRhOIwlGORb9pHhxOJkGb+kxhkkrmcV1/aZXD9XO+PAhZG1ZW0RDF0BQOVeLRXKdqHkRv7c+DBarGrD8Mot09YQqHdUX
# DATA RBivDfIjiILsPzueuoy2OCsaQIkVrTlxMjIpBjt7mWbxVPAEQNU/YC0wwRw07j94+JDTUcyKvINwBwII52g2ZMAOs6W4CoKBVBuk
# DATA O72ptpXFSlSdNF9V5qZ3Gmh0J8+wR6CN474ddhDZ0fwC54/OWDyY83qm3rfdVgBSBSLvW04loX4U5h7vh/BHR+t69VtaE3iNf3Ui
# DATA SlTdYs2pAAVjVunDC0pUWXeqcUvhG13sJiW8L800zkjiPTE+tWq0qNbQhwUgtNcA6+9+vmtQ9ZGmmV/bj7e293afPH58UbGGdDD4
# DATA 8NQO0d0VNH+Kj5on1oSCWRLIQRIULMVUHQ6YKUd7rd/bnaiZiynvqYXFm5hmOO6bsQHqlfW9ze0t0rXsigTSCx+yyBmZe7hKT8/c
# DATA ExQdzfre9qPN+x1tTFb8tvNka/0H65sPwZ1c+gR9K8dt0SMXHDtadlLM4J/B0ZMbBoqJ350Sw5E5il6V8pixUzCfs7BSt7Tca/zJ
# DATA mg97akNaq45juKpzj5HBZCpl0GjLQqEydsyWQhZ7tf1E5i2eOWkU8E4j25Ouabfohr9OHW0u9z4xJIOwVBDnToiXruHTuLAQoRCg
# DATA C1GoQTI12Mp0L1eSlForUvjbCKVwnXPojW6vJSpBX0p6DmK/X3nBhgVd2nqP8PsFQ7g/XL///SePEdC0KiSdkgwFwnpcBTACcEWw
# DATA 1ClyB55n6Hwlvg0s0VHVwKR7qq/ZJXcE53ZgcXo8t5Gqm3+YmkCkdLa5SEy+Auv8dJgrScvZQN3J4THYBZpl+gcuoPoqkX4qNBJv
# DATA QadgO2hUCHWGdvu2dQmMYhSoFPhSbzuKNYQ7rgynpBoiw73W8iF2nK725UU9VEfoCcEpawcpgWtR7QCXnq8e4IJZtriGgE5sKiUZ
# DATA u7PsKXAuyRTG4G9DWbjkcERLZ5FMHmbDerQAogbk6UZy1z0NySeKLVbJwxMzT+pi8uUqVcMmBH/wVHg2tiGmuaDwygm41eTOYRdc
# DATA pJ5MR89zJUKOBr16MsxPGRq0zixKInfodYiRtiWbiKCk6xTYLZp2xDzBIizScC9/AXMqvnFfLnQrpTlGfdjnu3sbj4QMqLeH04Ta
# DATA LDWBXgYuQDhFwq3Bi6bnajDaf3XVjewpW0mhxolvaROwEi3p0mCjtTZEtJmsaTrarKRn9UD4ksSsGaFkmhI3ccuEn9PebyZvcpQu
# DATA Mt93SPMnvc/IWcbhoenp6SmFsMEmVGQrvlOhgHpxuThmZoje/OK+UH/zEWJ5ibPbgNggdzukkxj0eNqUPJWfqr/hwDlTCGV238IM
# DATA erXqReGzndLhhgf4x4WMwTK7CXmzduP1kA9vJDfnzaD5Qlrbtb+es3IShpCcO6PATiQTHfWH/eK4jJ45elC+QQiP2fwANr8vfeHO
# DATA kUmPngVFHOdALBGjDCJl1iIUJWg6qn10KSrybdr9PJrMSWpAr3RHUE2iaoiEFHOORipX11Pj6x8X60ALkvGdijc4QxWNG9UeV1Gn
# DATA Wc8ikc90I3IZjYxe5EWu2/0X5JEsimjamXlbiar5kTohQ/SVK92zUiXJxUPzn35xZQsgV1AvOY5vLnYTOXPpGFMtJlh1QZ+MJG7J
# DATA yduTyRcw22FnPSEVcThDKxYVzeKyuxhsW+PKy10Qk9zDS3RMml5QoI8j+/kSPqxCu56YH7QIEZE/OluweAsI9Fis9BJBi7zwLYKL
# DATA m1ajcVce4J2lkhI9NdXj1nVe5saxt7O+tbt+f89GK2nc8JhB3F5qUCotvT25VweuiFSfi/ANd2MuXUYYjXwq2I4VES1nmcv18pdj
# DATA JcpihKTYB0GacWfRGSWdLp5wbnQlb7gunUXUI/MuIoezCeqwWm8kQ7Gd6IXmTtCmw/fq/Nsuf6YNk5DNCcobfxJMeRCfzuAaqrtv
# DATA 7pP2vNvUNQPcLHbe8Q3OTEt3YK7an+bVFXUpG6YgOktVgkiVLknuDkcMuISKgOvqmbk3ko1RsJYSJ6EHnvSfYTCYe7TcT5dco3g4
# DATA Lqolq970l7zt2zP2LHfkOL28MOuUrIonImoHMTciHqm8DcX7eIV+WrHRbaWe+AfAF6XjxwTuG94o+QNvV5eP3W7LyPUau2objci4
# DATA KN9GhFHRUx91r1QcDUz11L6p0924l+ikoED18DxU0KJ69MjgmHHe5XabM/FiiSo0PJcZSmQAkgRiBxfjKmybub/9g42dzyGk/KOH
# DATA m/f30qyKbpnhzj9e4bDClQwXh2ydJSTLnHbTJ8xTxB/PpZaVA/42eSMXuGYYjpvTuJyLLYQ+G+FN89Pt6SgwK0tUHlHWRtjSrP7M
# DATA SoUfaazD+fVb0j3g65q0EPpLwZe+c76DsNJIs8/Y3rX6nSR9lg/zCW5J9aE+J57ex3gqNo3AZnwX5wgjF/qWrC7J0353QNHW+rQ6
# DATA bjj8sDwOzbhkxKO+LhPnbHQOlwl11h18S7FejppGx1hcPryLzB+GQTBkALhcxQK3jvoTDDIZQh4jLuH7S2g7PxYtzwTsLYr/pUVX
# DATA lAAbcG0Mm672vg4cZLzQLWpu0dCtWPjIG8JghwDG75NN0IksuUbutjp3SbbgQANtnrPgID2J+Q0Co1i/ZchiRVWxkLDFeuQYmss6
# DATA 5owdlXr6V6CMM72th0B72ZuOIBYuvEgcQJWPIYCy5ZMXMV9eF85P6wx8puraFpdKJoOVlFlYoQjRZWYAb2YF2G1M50DHRjIqGBA4
# DATA fl4E9hHjiFhD3h478BkOPzOcS7IMzmrK+BziBuVjdbTSiSKaoxOMD8GYcw0OIC5q0gRZieoB0eOgcOSqDG2CrHQRV3jdCasWM4/I
# DATA C4C6Zm7c0YAAgzqysD4K4IA2dg1InV0zx2HHMbjZs2FVOREXc76M2dKLqq5t+HegvVazElNcOyHoNN02zoVrg9++ZGAKVUkVkjBF
# DATA zyeWklf5VrlnVGAbIrxF6LEQ5ZybyJKwV/utkixS5v6vA6Be5Kz+WcRYZTqlv/MvK2KSo9R7AZJBCBsBxTB3r2g4lyQXpnduwIxL
# DATA E0Qh8bwtyYQows/aF36sh9xQV95Ai22iS6kdI3wgds2IjCKuQi0XmxfvPGnrIvuXpCyaIngLyuFzp4Gy0Lf9tuvSVl/sKxPpVyE8
# DATA 1P3PzRsn/K+0A5VbJXbPh2eM4uRMxlWmugI0ipC7R/1DciPu99SH/aN+PkFTjvjJaFK6+7X5m8Rid4JkCk9Eda1WyMczq8gs8oHW
# DATA 69cW5PcevSH+z6kYGzTEGo+U4M0My2wJlolf6TfOzV33KAqtdWl4LQk+6WBs6XYExpaN7X+egwTh4/oE9v8Ih630AvBlWN9NiJVE
# DATA YUoQ97PLolJOuxN158EAcOj3ShLgZTAro4IGUr+0AxLeCD8xPfE9Xy0E1+3b7gAYwsPi1p3z6G9IFCAGLFSEl1JyP8sbk2eD0UEt
# DATA vZFm2UUdkP9ag+7JQa+LxZp+Bri6zuVCQ4jpan0MlWHOirHQnafCXcqJcG2abWxjXZtato0HRnPMY1PDCnpksAzo01HHzd8YF2Wt
# DATA s8OW9M1wSKnj9mNmqMT3ZxHlXdT3xzFUGD3OtYiPyKLB51IbfllHx45jwRSPgiyQUr5iuthLhRwZ5T5IAlO+CUXFsYjnXZl4Vrb5
# DATA HOkrMiYrd+mZkmKXxlLE3NrhZY0K1o1qsWNbK72fRaHZw6/L/RAixRe+WX28sbWxsy4Myt/o5eqq9w9r5xc9olKZF1nBRUXciGxU
# DATA Q0wv6EGhK8MwnUvFV6SLXn3A96j0ppk5l8qqcnEPqSpIH+NJ0Hm8sfXARde19o4SKfkyqp3QtBHZsDi+Bb0muKaFxmn3d4QUssGa
# DATA BKFym3zMVZHmxfMcccZrCmuTIfBt/Qz8aalFPbA3soYzPep1vHWJ+vLzxZkan++nYyOWZBP+Irmv5WrpMfvXB6/HTntz5U0br7Uo
# DATA C+NNYy2Rda8PxnvfOfTVfI2+f0O1gasy8KbRuXp4k1biuIx1OlzODlkqFRB6OmBtqCFUIuwLN/+okhcn6Cr1DP9urE+ezWCyH+Ob
# DATA moCVbqWbxMCTg9mwp9h4oshfd5AAkdXsokDCOJpNE5w30HxBBgboc9EwiZChZkA073S5sVq6vCyR2UBz2XpsFAllX5C0WVlGILGo
# DATA SeiqmTFq1srvaPaWJ+T2uVh/WAIC9nJIE0bCxFRtnOrWYI6u8Blvm4U7qMnzsthEmg8jBBt/h//AlwVumCyaXhxeN6DjwfmnAxwq
# DATA BdDZAj/jjgduO/jSyb5pHQLUmxh78ctoMVT/ZiV5pWWOh03xtHZe1Vj+eKY6UyRidyJRjE5l3ex9sxWgF94+DebJETndCag7s1Uv
# DATA nQR+E1Wmhnb++fNs52yx+fInh7/v2insJbOhupvBTMKWgapnhaKqJXPi2Eyic6KNJ/jDGi/kFqialfGkr46EgGamphfBZs4C1rE6
# DATA z9AVQQ4JOnCeYglmKvg3XPrD/ii5GO65LUAiKKbqOj8JOrSmSL45ria9DSjjbEoXkSDAnNT2UtzO6lQBaQPg4or4RJ0Oqro6HViN
# DATA Tof9FKBrSr6d1pDnqAn7g9/f/4A74T7SWsrG+Oxtt7Gq/nfn9m38V/3P+ffm2tqt27fe08/o+drae++9+wfJ6rcxATNAqVDN/8H/
# DATA nP/zM8adXyc11/XmWv06iizXm/vn1/u9683rKCBOFZ1RR+56/Trm1lCPX/3N65++/vNXX73+01e/fPWr13/6+mevf/rqi+TVV8mr
# DATA 36m/fvv6T9Qz9eTV1/DXqy9f/VZ9LAQnqOL/Vq//6dXfq8I/Lfmqnqh//1y18JvXf6WKvPo1vFKNqqKqyl9Ba+r/fqWe/vr1z1U3
# DATA fqb+/Wv1IdWoiv/29V+ql7949VVDNY+qsOvN8+s684vqxL1rvRECTmCqjvefPh3egz+SgZLUWk+fXs+H6j/v3zvOu733753k0y7m
# DATA VSryKbxELRy+xzdw+OHxi35+CgBM6k+tiYPHp/3e9LjVU9LpYb6MP+ra5rBcKKExb63Zuo6n0/Ey8IkX8Ol9qmV5F7Kt9adny49H
# DATA g/7hmdcAC3PLxeQweZoW+eDoaXo3oSn3H07PBrn3rH/yzHmCTnnNu8no4Edq+fnVUDE/KHzQLfJl1RfxCOBflklcs0/D2RGbwOv/
# DATA evKiX8xQep7mB6PR8wST7Chp+dkx3G2OFUM6Hg16BbLU6bGSsLuKvSbFCQjgdCmBPNkJ6NXVc8XeTpK8W4AhZDoC5tpIdqez3hl+
# DATA O5r0+kMAeGLMWiUYgmh+AtCT2Gvc6u8/Bp05iElH4KeS/CT5t7N+Pk1ejAZKhLy3QoXuoWfQJB/AMPqHNDLV3SP4vdIt1H4pVuB5
# DATA o3jxDN6hbAplT1T1K+rhOy9PBtiqrAlXqTjO82msPliCxmFRXPIztCjqz2gpAKw/KPIjKAEXhHzy/r0VKqj+wJMAxwSSFOIWQWUS
# DATA fC5JBdauDstAVYl9et4fy958B9ggFNpVL2B1eB/cW+nSaYNWxfcHcEFxhmONiFCNuyqqjmH3hZJ1+t3lQfeApuURyF/qcf9Zlzcf
# DATA tFBS3/aLfALnGOsSpQq1f/p5YcrtjrtwgBN+7heHLWjK7sB+PB1NnuPaYNEV1R+eVBgwiZg9+FTPzz1OKGWnYgxWJfiCKNPa+3vH
# DATA XbWEY5CtTeic2uLqbyXzDRuq+rX3741VsTyBb9XxOEuOuy/UH6MXoCWGfIXHeAAgASW+htVAcRV26qiR/P/sveuSI8d1Lvoq5ZAl
# DATA dmsADFC4d3OGe3iTuE1S3BxKDIfIHwWg0CgNgAKrgO6BxhNBSbZ1dshxtMMn4iiOI8527B/nPyWL2zQlURH2C3S/gp/krG+tzKys
# DATA wqXRPd09t5RINlCoysrLylxfrsz8PnqWpt+88Y4QPfW2ObrYMl6g6fCwDnjprktvnd19dRAdZ/mWoSEtWkZvMZ8XOky+KV4nsKpf
# DATA 0wtp/gxmX1XRhVSwEBlPB9Src+nt0mi3Ka+wc6ntNdWuLkil+3d/kHiziDK2mFEl0dAyXFClxPEY1e2jut8Ixv0FL3wOxzHPIsJA
# DATA dpJ7PNp7gyQ4wYiDHYSoYWovYxzeIA6lKQfhHLyINBMhDLxA36KMY4WZKXKYMqkfE9SPEEyXWr+I/Zny3obB3X11SFMCWOIs36PI
# DATA uuyqQPRYZhtIN1O8ovToxru67XNZyeTT8Mw9Htm/E0xmh8D9x0F/iQx5//6v3oXyL62mc30bgxL6k/Ll5PSz1zpv77z9ed5ezPIS
# DATA Tv6KffzlXPz5Hv45cvBX7N93cu8X8+434tzFIu3iG4f+7PQgHvDP95000sdpqD3oPe02JSxIb2Tvrv2nXWTgmiArZjxURy2p7GRW
# DATA HJ5RTaSqoB8l7Hw5EFioCK4ehjTaBacclhuHQcKiARNy2mRZ4xI7YCpENAkHXm8RjecoAcbHVIpMOf1hikcYben86RLgDZlH72s8
# DATA kBYBgcCBeDpeVrx35hrD9aFODo+PiiO3xRHrbHlcQ4FgAA/DYUrOIhqlzLAAfT1NmTHJux+GD7zPyFawLUwvUozC8YxjXsikFwyH
# DATA aCUAkmAYzpemhH8dL5LMR6uiEdJJvWQxNVCzh21VYVLx3lKSRqhSlGMxA1oBztRWCBtPGcPQDRBriAGSaHhIcU8wXs6jPqMbKluY
# DATA zLFX4IiKEGAfh95Eh7T6o7D/gEOnvETE4dNcZv7z8/8nVWVFtJj3F6X9eEbpMJ602qzivYH293h9n7k1qGBLlFylhSeQ1WO8IpxQ
# DATA Sw11ohy5pb4eRDQWjcMS40DopQAoS91Os5xTn5hzY9MzdIepEY+PICjDmt19Mz6ZCsxDRcoetj5ZDPbGFbImdiq3pADhlFXq5Rjh
# DATA +qEY+ihOpWmxezFhiP8gDGdZpw76fWD/cYzO0O/z9SMkFIGLERRPXJnkPZBOWvHej/m+Bbca3R4m3GSoS9OjkOgMGR6FepAg83kP
# DATA o000lyJQ0nZ3oRpbkHGzmaveqntl+JDAIop4QomZqhjy5CXXkO9Qjs0GqBQ0Itj3N5ABxsNBFmqhJNInWAcBsljxXsfgI3sY0CQJ
# DATA /GJIY4syV3oPTorxb2JSCu1fepqzm7PZaYazI0y+MbB/Gax/BVA/D5oI73/3US9+SPDlpxDK6bGVlunKYzz0iBBPPB6XeyHNhaM4
# DATA OUgnlPToMdJ9NAkSsoaD6iFWSo4ShH4OjoNkr1yeBbMw2T/sx2N6RC4RLts/xPh1UGvPHt6uVVpNT35BWvuH2M9OQ/5J+SQJZgc9
# DATA ssAHZSrb4HHwSJKJptRBovkhVATKC2xSJawXluPhkAp0UPH9cPI4OBghnUd8zwCqI9xJymT8/QdT6rsH/uzhYzGSUjSdLeYl2QdW
# DATA whPwNY84i+pd+s6K/H00iFJyw0v6mV89HIcPD8lbHE3LvHXwoB9C3PrwJ9Q7o+GyrPqXvkzzUwIt8KsHjcbs4eFMwMEB1QSNmV6t
# DATA UsPfQ2mBg9rsoZfSlGbgWfW3UtEYPKbzfE1TefVl1ZpJMIgWqfpZvpQoB9Ie5RPJU6tZPaSpVErpzGJW6T4sVOMBJjCqTiqmi+na
# DATA ya48srJJw9Q0lZ1XK+agkvoxI1TsGk/DwR0sXn/6aKWgXHw7ATExlcQBtQy8yuBRPAv6NBs8qDSbujRqDkjGMSSAkJYJD0bwQOrR
# DATA /EU2isI1MZHCRW0wxXsXE+oWy/zVR9S1YTEH9UKj8l1k+/KztmVqmseSDxqv937MUyR249QrP923LqIp40/3V2yYZ9IHtWr12zmj
# DATA a5HRbbAuvH5/936cmS4st9K2DFcbW10XopD/knVR8q+y61PXPFRZ5c9ixOXVQYS6XTkdJfTloPo4lxxh9U8f6cxVH5sKsWqh1qlS
# DATA 2mRs0U/DA0ZO5KYe8/zI9O+jJBocHtEwVKlzyXLdpFqVuytcJPPMpsGAk2kjlWL/t1NtUKpD6DtQ+z/a2ka6dLWK39SpSgVSvsIj
# DATA 8uKP7ITb1ap5pOpVGvTI41GtNPJLo3pppobw8jye0eOjmox+8jrMrwCTJaES9KHh7yazPb/SwKtLrUrz+KTUrODLPo3o1YbKqaqT
# DATA /cMxISEyCYRdkQH5lYYE1vAolSvVepMePZwED1UZaq3+6FBlqhdT/5xQQeucaX+3zNVkOC3VKWs+VzyyVuuckzXKi99EdebfzW+u
# DATA y5vpJZ6qdUqxXkww/yT3jMeoYF20Vrs/ehxNjkrp8ZGxGtZcO7T6qzKQYDGPH8ucuMT7FcSjq64CYbqaXyVDLmHCtIcnvbLXwphu
# DATA MiJOyk7pXFstOi4Ol5Pvn5+E4ZQtuVZpFky5Vm2aYcVU2zrLfVzh6IXUZVvqsiF16a/Wpa41v0oGsdYP0VwiXyAeFxg94D/S8Xzl
# DATA WvnvYw6HnFsLxX666e1eIJ5LRfXvAAJ/WoQeBwapHBa65eMKokGPQNPANw6jh+Hg8KdljsFQuQ/RKcs1tPIhtD2oplHRG4ZoMyyg
# DATA nJyyuKBHSAVPPq4QpIn14FgWdcIW2i4/6tF/zN43jL2LyTQ9qA0Tj/7dNL5xB+X0vQohB3oNl5WHWA1rsiZtNKkjyN3D6GiRhAZI
# DATA Zlf7AUdDrXQqHT/J+idKVenwa9VU4nxb6BSer0kfrSjAX6iaZjUza757vU2rh3lAymdh585kVyoN3yvDX9POJb/Io8EwfxdVHVru
# DATA 0Q5tmYQzmhXu1Utk59Qoe9UStSwNG1mOHlf6QTJ4ZHkWy+u02NUXrTBdJEMcFj8HX2yHo/Jeb3aA2X+5P4rGg9Vi8i0VhM9LlcmC
# DATA JqWPbIDAVygh/G4bT1fq8ATb+2000F3bp9bD5yYNsg36t07/tgCtCu3E9plrAI7Z5bvLBqBuHAwSKYyGUuaD6XwkdbLnT/c9XZZN
# DATA LeGvorbHFRM3Ldo6DQNULAwS5hZPoQGpQOP44Vrh9fEBKSJWaTm5dgd9m696tvNrV3GdyhPNd7FRqkw14ujhJddLWD7ncQWxBYP2
# DATA /Ou0S7yJF3NWIaL2LRWBbxfogf7aHshpyabCR7nBSuCePc57yua22IAqGfuPxroZpdUX6jIcnYz4WCZGqwOalPEoqnN0QEWZL00Z
# DATA 2RNWZPt7DmNXmho1q+7ny7CiY5FrkHbDLl31EHeVeQFHvSWLY46jRzvAjcIchUYOmjdF/fCRXSXF+Zjujrp7iN+tSKPQ9PLIAlEm
# DATA 69Ud3IQ86wWYbtB8cAcjydmGZ775+AZMt9ohbJ+SH6+96m4ALZ9Lb2Y5ZvVTSs59evSoEDegDhIcFaMjAm232KZpIF8mkUneZjqt
# DATA 1Unlhq7ZCwrYVvekFd9awAXFIVwAgUrSk0khHjmoWfOsWoNHSukKWUUXgzeDIB2F+Qr+8SgaDMLpp7kO9BciRBhM54+puz0ycbCH
# DATA DN3tuRHmB9n7Gud0fbsqO5s6diHsFkyXJwhDP8baiLTyMJhE4+XBGwSxYvLLpU9eeTfq6T3078XT+JNXShP6w+nm+zzV5YD8cDRO
# DATA rWryd7dHFUt5VIhKFYNWBbyu3+nlZrfchdUk6rzuepj3jpxjX018shTrtrtfBzp3AIBFk+9kubR6n2UDTfhXdUMurMEzld3ikzRi
# DATA Z9Hqwkx0gzlUZtF4XE7ik/NRtsLU83BmWl0Po43sJwzipv831AA9RwiP0yv2gsf8k244GiLHwSwlVKI+2BNo2wLZMc9HpflApmVc
# DATA FwfITc6P7mSM821Y63GFchA+4pFcBvCD2u1yjX2jFSOyQINghngxny3mfLKhWFkyp+Ld/mUs26xBszjmFszj5JF2u+uwrFi0HuiM
# DATA QT/+L5NwEAV7FkRr0bC2/2hj0MGONNRbGHtVVCHfWxQmWfVObCxyGgPTXakm22Z4frpx/lnolHXMXO2qzM8nTdClyWM1z40uBMY0
# DATA WN2cH/vl66eQdSw25GeIO1bLCmDYPC33hzrG2LRQin7wrj2Xss3TL8BnDWNX7aJRZ7vgOixplLsxPxyWkdALe/Vu1ji5CYUvYTo1
# DATA 1cy7h91Lv3NxeRBZM//hgZxMyZR7xkuaaTkJB4t+OChPYm4W+Uq9Y92aGCf+3dJ3D2TTB30Ihug3wTSaZCGjzM8f8qJItOYXnQ05
# DATA 5aP7onTDkl6MKgY8BB9zayr4YYV8ZaXOGhUYBai5YY/mpw/MbKN40+PHuRVDvWsLOwTpj/dwMp7y2if25R3cvn1yclI5qVfi5Oi2
# DATA X61Wb6sNXthA9Hr8EDdWvarXatA/vOwLi/dkAyB954ueDGTZ94Sfq/n4PCQXxHum6tX6oNHFxse7rzLtCe8Weq/W8mrdUd0/7nzf
# DATA bxzXqiP6b+f7tdZPcw8P/WF9WJeHkcX8qmhKHjJ88kJ2aCJPk3kuQTxW+9v4xmwzFhlub4lfeN9ctrtObX4yV+1F54NsR4/ZAxAO
# DATA eC18aTbgWVXSrXqNRtOrdxue36yO61Xfq3Xq5Xq17dUa9XzFDFqDXlhdrdV23at36j+qtVtj36+Vu03Pr9Hj1c4x/X0XSTerfj6p
# DATA cDiscR3zdOEBl/9bjWaz2gyzi2XT9PWVlyLVTu244dcm1bJfa+CV5W6XM6My4tXEKi75Bt+ven6jdlzz6+NareY1Oz/yu52fvteo
# DATA d716jczH74xr1Xa50f6R3+rki9fpd8MgWEmy3aRa6Y5qfnVSblXpn2N8bNDleqMzqtXocrNJ/xzTx0LOe61etTFcl/PGRktV2xfJ
# DATA UA9wQvGRigQfKAs/5Pn9geosh3pqe/CtVrPVq+OCiT7RI/y/QwNoVq/4B98Ka2EzbB+qGNvBt5rdVrvdPBSEcfCt3rDf6eMJDjvT
# DATA z4NW3R8cyvL+wSev3A+P4tD74Ts0XfgoGBH2LN3j7WMpDYXlNEwiPKuHtJ1ux/BUwW5LgkzZkH4gaNLz80HnjgABc7vxRmp+872Q
# DATA +nQUlCTpwtLcYTEQBnBWalcaxyeltgTCOGG1U26X6f3W+BbNVPMpFgPlNsxTDbP6gI6h5/1E7q5ZDlUK5OQb4H/6EXYSPbrA8kC2
# DATA FiARwAIskqBV9WLgxkOItrgRIx8VqG4Es7nSllaKdh64U5G9FRtj2HCdSOXxal//Cbr6J69g9x4NElF/zjvJp7wB0vtLEJd5d+6a
# DATA LZCVzxZhsrzP+wLiZC/dt+41N99LkmBZGSbxZG/9c/fGY3rUelbt5furcAmSR/0MengF2wEptzy39G55n7xyYGdwEk5wylsEzt4L
# DATA ZnucqFElZ+LkB+Gy5A2D8RjGve89AnEA/VcSEEJ+3lN2XzIB7et3qKr3rEzdAtfZ/qHRL2YdF3rpYjz2XvP2JBeVUZDiZft0SV2h
# DATA pOTKgZWBAw9HP4XTgGn9D73HOPLcH1Gu1BsukiIef2yXmg/nS7GVKO0j/Xgqj+sfDlVd5Mqfbih/SfINK5keRcOlFsgy1YItNmvK
# DATA MsQh8dVMBss9TJ73TVOEoML9y71PXvmWRH4/eYWSBmlROIYYbAV3q9MZdCO+HRaSHMUnG9MUMHrhNKeLyV402M9K8/5i0guTPU7z
# DATA E9AL0q8VXZu5RwdqE+me0MIhceHFoDd98gq+3qbuHE0P9TEXOePySpb7RYLs//DDdyuy4/IHfDyEvoMFznsdXHw/RjqflrxHSPgx
# DATA GkMeDeyOJE+/NQ6Zd+OTVwKuhqCC3X/gvknG+Kbzi95EOcal/jjqP6A+ha2nH0WTMF7M9/b20ceRqSQ8JlCRZYrSgcI84VdVFZIV
# DATA rG/oVsBsAi+36ymeYkPz3nCKgqNt8AAT6k1AGPLWMWX6XcXZQmmki94kooYseeExN9tdeow/VsA+Q3/flI1Ze6qpOSGajtNU6EfQ
# DATA CYnmy719Sn+KGx6rrP4lsvdjOXARHIefUiYr9OBbQX+0pzZ/8ovGBJrTQEjteHShDOEr8vPjT9Ub/0JGwCjlv3t8A71RP/fjT3Ur
# DATA Uf1jdzwYQPclfbm+ZM5Mvr9CXmW8GISpykY2INKv9D6zSW5+T5Poo4WtrW/I2n3utHtL8IKaZ/LGj3e+RoZ5X4pDA4x8xnmjx4c6
# DATA q3vZ42vahu0F79PFuYqq0p93qA4qgNxFoJqmtnvHyAVUiu94a28/8H5cqfDnQWndHaahCAGnKCbng4dXqzCS6VwVYXTLnjHVavah
# DATA L2YDvZk8t4Ff1fvratv7+j3uh/KMpMVb2lO1nR1nQglQHIcV7uGP5d+8eZsFr7yNxw8zA+dbUt1s9JOpFPPw5iaUh6kNTSpoRCSy
# DATA ggE+eWXdTj47W/y7ZIw/Sga4GST5zB7kdz0Sy7d1Jsonb2wbVRAkY+O18Mu2bB+ovHwCKtAJYQ+xNpOFTZazoT51BpT16K+E76ZH
# DATA NBkE9PEYxnvmvXSxYGW6t2ywq0NzoGK9ZcFsMrtRtqPrB3DVeGj+pkZyuYG8Ps2tGIzxLfp7cbiXrvmOcKKa6udKZiZkTvk1qUXv
# DATA b/6Gcg2DoPFrskd/4nfjkzB5gypvz1QxdYSUSdz0K3NPE0pCwdmucWKC7qseelaHQKXmjY4u2KbB5I0gAaLr9qCZz01miVyWfe87
# DATA 3/H2dNbu3NE5QaY4IWMCpt7u3FFFgf3iFlnWozf/BWdBuht/3Jey3LolDaXADlYOdfXzlwzu4Nu+3JElK/WB0bGaeSTFeCRtiBtM
# DATA IvLbvrqn4D4kLbZSzmGYsuOgltctuqYzcj9CX7SMAsUx7bi1A+ceohchj8pMqZJ1Ivt5i8ONCnHs7d+5y5jxk1feNofC0E1u7QH2
# DATA ffKKdD0q/3flO88BubvP47exrW7P37+FAv/77yqf0P+mb+pZchzPOdTqBXOvRjOWW5IAHzajBOih9e8h8HQ7f2v2rhq/6z9+Yz2o
# DATA M7TDc/2JdG6ZAWYHMt3BbHcw+7yD2e5A9gt9INvLbTdW56Cf6YPaJnLGP+dOAI6t49v3Z8y6B88WDSBrok9vZ7fztmI+J/dsned+
# DATA Xk41nkfcYgdKOf8Scb77Ko20xW6oF8mQDbNS0ZH1LmsFTy4EY/6WP6heXLySLt2PUbnypuW0r7Oh4th3f7Cy9sUwlfBA4eC/9Qx/
# DATA 4XJwBczuctMeULuDD4baC3gomS+xqdg8PxPegHQU8IlYbVGe2nBB00I+jrzokV/zENX1MAehND/jfPAupShOKt4PZuGUz/kO+ew+
# DATA PaQO87OxepTWCFZHNunJNgQWfMLd9GZoNVBCU8UbsCPzjleIcWseAT5PzNkmtEAg+wjn0gwNz1/hmDMMDqe7WRnC+2Bhwr3eFJeZ
# DATA /UjeEdFPixlgQ1rxgKX4x5QhVTxEkId6zABITXUbgssxUwAMFwmhiMUqG8KLedjWpODQm0Nv56G3vIU5fh3Hr3NR2LYRIF4X7859
# DATA bGGz6CDwGsQ2QZxnGHieHsfbNneJ3X2eTVeXQ3K8/sH4A4siakuOvsaNjUFIcCzHBHQlqyjg3mT/VYmJ6g445fUoNJKkZp4zw1V2
# DATA haNivP2j0uRNRJoLm4rPG6JwcRLwfqOm2kwSznj3UUVG9tucx0JWJQphzAHfdsiofsrk01ww2axXWleYTYmM0M86SsMXXpVAq8qU
# DATA vsdkyjz0aswDfpY5H2++Wzvwq6/ejhUqLN7TVPc0t9xTq6qb6EN2123JVlYUhdV1bapVMHow6wZzm/KIYAM/wUAimdB7eU+wKqda
# DATA DYX30qaZXZKRJzrmF83IT8+lBm5LEpg/qdqSdVo7leyS3qFmrty1AGeACZk1ANjUVAwapdsvqFQgfjGA8j1yhjQ+C2jUUWur/8PH
# DATA hlPu+QwUjaONEsGRFe/eYODxmVgFC1LtPjMM6b2LNRTF6omJgPG0C9CvS6CXQakAcRpx8EbswqC3zRbjMf+4wDIsOfUo0eD/h2ko
# DATA zDtCYiO8P1EvoioWqnpNIqVtHgu2KWeBYAmABUNpjESY10QppoVUpKkMfprlivH6GAT61igHH9gLmS+TK40HeGkSbo0XHzXbDtAB
# DATA ZweczwPOBYDkkLNDztvh8DPAWPkRvY07RyqcecFA9YYMNhc4G+FcDM8bMyI+COfUoNMjobbLUy+Ktlg8hN+KFQVkxpQofIhFkFyI
# DATA z2K7orSC2rL46qjO/HOayFl3dspxXUJmhqQSCAb7lMC3GEh2mQw7Hg6x/Qs0fTwWpN4oPqGfPWohcZdc1xVPgQtQWlLujuF3Mc7E
# DATA Qx4YuM4t+kqJWXFx8k5vHnA0814CdzU2ns6UyC7auxyUC/qEcUCkeUIjVlYyeN4yTxlkQzRLpgbjlLeLAemgiEeExVI9qg2o8UY0
# DATA mnErcTHllA+lMGVScYQRCTodydxJQIyOl8UTQo1zxS4YABU88DRTyJZyvhkseSTeXlC0oYQq0ca6jPdV/HEYhlSsQTRkaj+a3QGo
# DATA geAQexixD4HMai5bMFhHmX5BV8QvDAG9j1jOx2OdQiTIyIq1aREYJFPUBTGIrrdYilEv57BnbBLdUsgPw3RNAQVW5Ex4lVDVmDqh
# DATA VI5bnoAVHkY2Rhdkr5OE60AsmrSkcSSU4oJBhLN34ugEpyoySbLeD8H/MqBKJFzI2A/FB85bEJjgJx5IxFWHlFnsDNY9kXcKntRT
# DATA aU11OoySCS+OrJvbcqE+orqR+Ti0fmc4RkowybCtUw8y6Dlb/E4lfi33U32wORIUUNPzIBUszKOT954m96TRlcUeGEoryW8TQ6bO
# DATA 84DhMaYGBHyppYPFPMKwESTM0zVRzJPMfioDCvSlJGxMCAHX1ZRiY2n/ahqfiH2il1AXwRgJwlZd4DdjTn+OfZWobemLVKAZQgk8
# DATA NLJvE1xixRXQ+amVsaUhGhuRroSnCwk1N1UfYSSqMCkhNTkOSGNHRrDCIJsbhnmKMF0W2WTNfMKmlbVwvmDmFxDtP35cMho68yOI
# DATA /CZLW0Hn/zv7xenvT785/d+nXyqNnC9P/0T//+Ls197pv0DThn74nP799ap0zv+kH76im77C/Sx+86ezX51+6dGX3xoRna8pUbnM
# DATA XyG08/OzX5W8s7+l5+gZ3Ab1nG/oTX9gGZ+/px9EU+cPp1+d/VJn5s90y+9FqAdiO05L5zmYzWBQxvElGnB69GeeI80+CmNKJ4n6
# DATA GoJVvLcezsbin8c8IoYyNqSjaEajxdiKRujBEauIszCLGWRzoXg8Vv6JXqppfreK6mA5UaWneoqT1snPb/QIctPCOuta5vrkdTLT
# DATA MbcC0mWXiw+MhW/a3P2ufGePfsUKO+zXlFuP1eZWOFMnsLNjs129xA7W3kNGn2icUhZiZPCL2kNAJg3DHDAdkT/hemS6/XSOmWph
# DATA t7KW5kQS5lBKNF/R1znf/DYHNNf0rKcls3N+MZzOjkMC14EEtODOJQHASxLcvDHnfy2+fyfXf1HPfzOOX8xztR4yDZ5nr3ddhxiP
# DATA VQMsxZN/9Zryrgp50OsmM7WSqBqP6izBS5XwTShVk6q6KXmKAttLRsv5aMKpyAETrqBdJXhUk2ULkTQQj1leZoGVWrCkz1HbcxWf
# DATA lWNyw+A4hldQWjM6x3iBiJuwO6UHNWJQ5+oOM7wgikWI/QBGnATTuR0W68czp7HjNHacxs51auzs6lV2mubsipJvGPJfBvFfBeB3
# DATA ajtObcep7Ti1Hae249R2nNqOU9txajtObcep7Ti1Hae249R2nNqOU9txajtObcep7Ti1Hae249R2nNqOU9txajtObcep7Ti1nWdJ
# DATA bcdvBpdV22kPm8P+c6S2s7r2vJPmDteuqj3syvT4Xa1WjiGt2SjUeqPVyevmhGFnqISNcLiRstfnROstpgHpc6q+JMNUGbVGKy/i
# DATA U6cKXyON1G54Db/qQd2m1uyOa52q57cKqj2tWrPZ6a0q5TTqXqPW/VGt2xg1Ose+35zU2jWv+qNatT5qtI/rtXwW+v6g0eutKUSz
# DATA U80KUfO7phD1fAJ+1x80VxV7qGK9RtsfqVq01HPMAyvqOa1LqOewxVrqOWT8OfWcZqMTXEY9pzkIh7VMPaflt2rtgVHP6Xd6w0E3
# DATA U89ptZq1zvWr5ygbL7MZG79QFwUd7W5zN60LVNXZj5S6xyelDiOp3BpTsz863Flpp/g2FeC2Q1sCMdRdOFpwNXI7doqrcjtqotkx
# DATA YBVtfMg7OUbBID45qHqIblQ93ZI5gR7u16uv0GF3A83bsn6Sq/XCTbm1MnHnBTGcww37AVa9lVJJWheplXXbLSmroUa5Nt1RMsto
# DATA mPydH0pVY8ZmFZ9ca5+DEXOVZzemKoyevACFOJUdp7LjVHacyo5T2XEqO05lx6nsOJUdp7LjVHacys7LpbITDQW/Yd0DFv/I/ia2
# DATA c0d5TOW45LcS2+L+4WNLpueR1Bsq4w4ng1NHJplb9ATkdz555dbqO5RRH2qHol6yemN2izqgQXcxzj1UIkHv4xiX9HyG8uMln87R
# DATA by1mqeL9tToDbx1K44NnaGsyKJOFsr6Bfnhtm8e/oqowmNkUlRenKvOH86zMNDp+8sq71sk7UwwaLlUJZKJbOOfjjqC7I+g7H0HP
# DATA HwhzZ9HdWfTVU4Mb+TafhTPqBRvP9RabnIYjf0xAC2NOM7YURXwbDcIgzUm38IloMFtCuYg9TUrDmZwT1kwqvJWucFp21zPoXATm
# DATA Z4QvZ3I+RQlKr0IIdSZ8fD2mXUT+1hwGVbusVvnrFXaFCfInxQaviMP1jxmfubnC221B/xlyOiZ7UWpV9WaWdwOImRpdPuc53q07
# DATA zPBpP7XC0A5EicOdGNDkPiZ33UToroZUTut76vPmu+V4PbPc8afNd/KYq2hm++Hm+2Tc5vLzpy2k8nLQVNO5Cw612dzhYrZwuecs
# DATA AfFzm9Y1+wXReh7q9DxAPuk6L9ZZgWyTw/pmFBBUzZaXLLg2/vM3/8OUo5hxq/5nTFGKMWcczDL+VbWUyHvSkgUoEoDRYqZimIIJ
# DATA nrmowVYakRWyKFMwm5FNMr8uDczofTSJnc7l+D/4WOfgP9I8tMxVzYsfmmT2hIxbHRZXMS+7Z2Ynn3XXyA5Wm8AZLquimJrRRy/p
# DATA AseC2VLoXksIoMjaeqEmygz1og30d/9rcwNpo5fmeQfNQIac6gb66CSmPprQwObpU36pgiA0Ji2miESSS5pVvHfIywPkTOJjIaSg
# DATA MjDhAIgNjkIeVtFAsn9YtVOo2S1Uaz15q5gS3Fi7mGHhos3yD/9zc7OoIUZaRehA+3FCkxHTc6ZqIiyXeZrTY05X5lWWT94sQMca
# DATA CHQQBt8hjeHxiWqiPI5kanaGxTk/aF2O5gDRT95KdolurKGycfnCI9yvN7eUHuOlqT4OkonHu7uyIe4E10QcZ3AMLmxqmSNqGF6/
# DATA wFgXirufDoRKI2T2WPBMh1OI4EgLqNlAL2TljmgunBzYHWv/zKoTT94+WTFurHWexAP93/+yuwd6A042TMQlWDzgE8bVlK/kgULa
# DATA 3KWCMbOXB95kQf5nHCTYJzcDfTIq2vuRgEflYAgiQcNAug1a/MlbIpfd56Gr/OOuXeV+PJx7PZh9gNbJhjX4+B5V0QRcNuCM6ZPn
# DATA weSAGaGDwU8C7M9RFp+isRLG49EkGuO8AWoKLBWE1D9bRMJWAxZEJlaRBtSM0FfQVXLFuFQD5UGgRDRtEGiuSHXffT/WsUfNKcSz
# DATA DxUTjBNRZYSDjnkQ1w2riH+eRDvo5SB3ceLcLpR2iVCai5y9JJGzi+p1PxPsjrn9l9tlu2XOTY50jq2ahCiPOKi1Ubn7GWWBfI5I
# DATA 087jhrb3PV6HivdqL7lyLe+1NKKbFL1XS65uM+zYEnzBJKji1QwlNgeTShI7EjbIk9gELrIgk1LtUwHhCUS5Dc1f1tAlb5GKfClo
# DATA ASkZ7IyQIqRFLuw1VqP4udkmMz7NS3GBv49I1/QIooEiMC68PYYK3GIW1MI3ijPrwNCJAlZnpKI2k6jHMRNCrHNpLcx7gL49bMQF
# DATA 3+Zxzh5kM5tUFm9XBSfqNOvwwl2oaws1XHmZwKOdhIOPDj7uDB9tW3PrsG4d9glR40aQej3rsO+J7qfNFJ0pHj4dpYqbUAnnvT8w
# DATA Lz42mFvmVD9l8trq1pX1wmwhKVse27S2aC9v2Ks1m+4vBNoLSwmbnsqFf3Mx7U1PFMOUxTDrpueK0bNiVHDjymmuFXiTFXIKcxpE
# DATA A7YHWWh67VVNX6maRd0L/XLZcypa4uqcqVY6Ly6C45C51t+zEZWnde9pULcxlYTM9Kt3UBHnTQWTZa4DPb8S4lhomrMS6gwjfaqQ
# DATA ajy23xLOtD+RGSdD8FDPpIyIJPUfs1q1YKhAqdEzeO5NPZBgbLHds6cIQngCYCC7eupjIHEZe2TdcSChZd5XTjkBcTcWaNQTt+PV
# DATA hsvmjeuDxpmtZXsLoeOpxyhq6UILn68B/uKgZEsckKmQ4klOG/B/KBG/b07/RP/+8fQryPB95eEby/J9A62/P51+CVG+VXXA/3X6
# DATA Z1b8+526+6vTrz0WCvzt6R/O/s/T359+cfZzevYPKtGvlYTg12e/wDX67Zuzzz36AkVCEQKEMiHyIM9BsJB1A//sxACfB9SfG7uH
# DATA 4QlhB55EzwJQ1yoRAIzqkyHoI3qg7NIyIDTwYVX2npLVjXuseaCG554etPSYvZjxa9CFOD0CGX2Jn4TzxWyrBOA9UF14g0WKzS7U
# DATA n50AYA7v61HipvX/Vpvl+tT/GGGxwkp2a87einrmt8NlOItCQhv6/rfUBQ8sQ5DQjpMrlgFk9jCWhF7M2f+rM1rUxZwS4K5NePVS
# DATA gDTWYBGc+vw0GmLQYTF4FnHGdrkkfggOnZDPLguUB2CFFdLg1p9jC8OCqf/lx1RtPtF7T7ShSUiVkDhr3GAaFx1NV2QBdzfLzVhn
# DATA peM9LXHA3QvjRAIdQrg6hKClAS8FDF6OIOCNgYJrwAQ7QYILI4KbBQRiosXqMDDgmelV1yEJaJVaLX9tyKIWF+PwxYOld5QEg0Wg
# DATA RP/SbPUBNIb5NTaWGswvSixl0yeW5o859IS1NqZFTGdhH57fQLGdxAGNX2dmbipwKvvoqAKHkC9jAyzHwzKMk8dZsqGKBxZbHJ8N
# DATA BDkgRscKeCoPSlsNxZ8ldCnltVTV2gq+ySIhZ5ZvNNVX8d4PISAnF2TT3v0FYEgSL45G3mJKzTSXM+z84tTJCDoZQScjeI0ygju7
# DATA oZ0mSRcF1Dc6R7jMFOEqZwhOVdCpCjpVQacq6FQFnaqgUxV0qoJOVdCpCjpVQacq6FQFnaqgUxV0qoJOVdCpCjpVQacq6FQFnaqg
# DATA UxV0qoJOVdCpCjpVQacq+MyoCobtcDCsXVJVsNbxw0bwHKkKFlegd9IUzIvndRuWeF67asTz2vl6HfTDxmC4Rn2v5dvqe41Mfa/V
# DATA 3Vi3WcNMatWO59faXq3W8Dptr9ss15q+V2vUqL3oqt/2Op2CLF+71e30Outk+XJZ5n2Yq/mlF1qSh7W2yW8zLzBZDVv99prnfd/P
# DATA nq9XM8nEzm7P1+WVqr6aflZfuz3faFr5r1v1veP7mx1L8rFRb1/0/bWW3d61LP/1HfNv24u0LT/e2O3xVtsuvi32uGP1yyOq+K3u
# DATA Rd+fr73qDq+/iEikdBItEiljmSUS2W8Hg3YtLxJpHjEikX613mt2cyKRfq/RbjUzkch+dVAdDI1IZKPf6nQamUjksDZodYbXLhI5
# DATA xXheTh8ss3UOOUJ5HF7BuoNvhTo05mL8YF6rEWEO+sjLaDaDaf2aPSyqwu1kKuAuyuN7KxX7To1ydlOszGVUL3ooXURpQX2PqpJH
# DATA u9ZapWWpGnp2tajbPL2rJV83etaKffK5QGtB0HHLDgW1H0HKUU7ph0l4ANLLzSqNph5KheJugX7FRi5tbS8OppgmEzy4YiYCn/xd
# DATA aopTcCqQTgXSqUA6FUinAulUIJ0KpFOBdCqQTgXSqUA6FciXTAVyVcRxEhzdAdSjUR1nzKjIt+WrPsmCSlCSi+/ZjALoVbfoabKF
# DATA t7Ehcq+2f+uTV/7jNxVWPLy3lmeAn9mT9IOZHDbAGymZfZOOj3T+/QtJ5w30eD6+NAmmi2HAPP1yqkvOI1J3nsnRNxyqCkRyIXxI
# DATA N/LhT4IDKbm2nEJi7oyOO33vTt+fc/p+zREudxbfncV/krP4G/k4r/WMvjAixnwQOTvuLW7lNcPP+fTpY26Cq1O8HWhUTRaGfEBW
# DATA oc69yWRfqSTqHjrlAEhG6KeTMMOauWAYLdvNPJPkJJrKuldVsU7yKpDim8R+G/51s56iccq2qVw031YiJuv2NZN7v7ku876V9U4u
# DATA 49VKc3PWjb+3s64vKjvaG4RHSUhT9XNKYKVlSmBfMyVora3+ul37NX9L5W9k6NS9BBYtA8Tzys5peVzWQ6Q7E+nN+oh7DvZh3jRf
# DATA 32XoVRGOrPeWWSe3b2CSfaHPl+YO07kMJfKkyDMak8jS4Jt7S5FyzI1LmneA+St0ajSOEAhUABHzvZnAhkGEuR8/Bg5hptQ4CZbi
# DATA eKQ52fenmljjaBGQx5mHIVODK2KLz2iAI/iFo/WKFGRNjnYg8HzxDqwXvKJD1g5Zn4OsC6DJoWqHqnOoerO20rPEfJXvBYGpL0N+
# DATA 9UPo7xm2I6xiZ1xHzCeDkHjJ8DeJdHE4idIZU9B4Hxl1FQbvzJsTIjJ3ErIya8nTezbglcIZlvETegT2U0TUeQXHFbIrcx+5/rcj
# DATA RX00ipPop7GhvFEM/oGXBkPo64QJgSKmYDKtks7ijCGdKYqYNErNIsIgXbLnHcWTEKQ8PJsg3FcSnQyh4sG95K3JsUaAEDxYpVRb
# DATA WEVQbODYqrBhypDDNoNQ5/1dEPPkB0BsnVCsPdCDzAZEg4kW04CBDdlVxXs9msawIXpGy+xqIDANH84ZSPKSCipIjaNxirCVGmEV
# DATA BBITmPDLLKHQdWBibdn+yhZGGMdHuoQf4kSztJuYVW7OFmFBFuwfUUZWZHQXhMJrvFRs+Tzipw/E0jK/oTdFCv1ryvyvQ1C1cyE0
# DATA IymLnrJcmMdnwSC3jeqdp9sK9YHQeUmvCJeKMgueejbhIUzKKKxgQj/by9qDA4AZOA3mhjAs80dUF2SwVEaZcCo+Jaoy7HIdY38J
# DATA mzKO0CS2QS9TxMY5Nw8pgTmBw2gANdiK92bMXRLuzzCTgQROAcYhBr/Eys2KAhIjq3N5X01eeoFq7IXFoG/WU4wmqbkiTmIpFzTJ
# DATA vpqc5Z/nH/NTL704lZtWVXkKpMazbCxjxQKx3EzUXtHsP9H7akZ5YhwslXR4HqqkNBJe7Tt9dqEs1zOIJjL+XO0bsE3x7vvad6BM
# DATA s3Daj8ZX+xbew/2W7kF6Cc0eQa/2fU0RsBiGZs8QdTzGklPqbfl33V6Mr02D9sWbXzklWje12p0y2E2kXviJ1EWlZ58tCmGzp/c6
# DATA NEyLlX3lCqZrmI7P1y8d5xQUhAOYw5B5XuEt8rrPFo/y80ghuqPcgpfbWK5BeEa3KvViJhuVlclxNu0teUdgaM7mNJiFeQEmwNhq
# DATA ZeahfZoC2/yxwtqKSVM6L8xKs2hCIZKg8bcQ6OasltDLcXg+kTRschLMtJDDTm2wpkU/SEKOqOfYsNMwTbVW4UsE3TKFq17wIExy
# DATA 8lb/fPolVKfOPj/9k9Kg+j3LXH1x9n+wXNW/eWd/B5mp09+uilv9E9SqWJAKOlafn/2Dd/q7s1+d/vn0y7NfUqJflbzTf6Vb/kjf
# DATA f47v3uk3JjWoZm0WvPo5dK3ov07T6nlQsiUbxvMINpCBMQV2wHLP4iIIbUXsCQYITYCuXA1OmJNJSGPKQQsel4ZKmGcgl2KMcbK/
# DATA VjTyaORIOdK1VcLqdWygRT8JMVg4ASsbgMogcNPqVcUWuT7tKlBCDwrvXStZxSZmbnyTDe56xKrI683Upl9YKTYJx4NgyfsIyT4e
# DATA hE6w6rx2u3KdqtfRDbgFZmGCs6LMWI/jeEMW2JbTlx5hd3CZqFUQawueXu8HWf5REg6iENFoaBTQmBomiHZlyylqXIymBIcWUsPe
# DATA ZJHKeCYwbCmq3v1oFq6oWO1iqZvxTKHrPS31ql0K4XSrHAq4NArQMlWXcP4vReTphhz/lfv9ndz+rl7/ppy+GGO+9MbJP63Och3q
# DATA U/kieqNwPAM6IeABCWaTuazAyWg5H02wIitFPxBXC6J3nHCZ8wdIS6NaZHWUBkyoGb1DAD84Jj+Z6upIhNqMtx5gTTZZMJci5X8S
# DATA GV2g7dpTancEIkwhlqhDPtMljphzv8GZS4jDAgQsT8S+IBUIUUb/H+TgBe8D1JsolBQQv4QJFCA1Rf9gTwVwnl4jX8xj0EP1WanL
# DATA CUw5gSknMHV9AlPn+ZGd5jK7Q90bRO2XAe1Xg9mdkpRTknJKUk5JyilJOSUppyTllKSckpRTknJKUk5JyilJOSUppyTllKSckpRT
# DATA knJKUk5JyilJOSUppyTllKSckpRTknJKUk5J6plRkmrVGy2/fUklqeFw2Bz0nyMlqfzK8046Unal+C2v3u58Vm6Ua52OV2s2yn7V
# DATA p781r0b/NLoefc3XUD/s9OrNVT2obtvzofpU92rVzqRc8+mfhvpaEIKiSq72e+uEoGpdSZjKH5Hj1tJHdUt6qd5sWU2vdJBElCgv
# DATA XBU2grAZrmS00a55foeK3fRqdX9S75Rrjab6tpLPsNcbrs1nfdW+qk2v0WyOWtXae7WG7zU6tVFT88VZGljNhh+uS3LVYlsNymm9
# DATA 9qNuY1L1/GaZ/ql1Jj69hpqlg89lv0NfVn8ovLTTadX9/paXXkTqSHqIljqSzmZJHfWq7Zo/yEsdDfl/ttQRfQ2G1ZzU0bA2GPZq
# DATA mdRRu0dVFRipo0HQb3abmdRRp9Gs1prXLnXEO0zKDD1sLSGV2fzsswZP6Ml/qZvbkwFb00hmBttEfthzZW/eQX0oF4RrmSCcLL2t
# DATA ChRZaa8G5NnDyrY5eih8sKs4kUYafjEB7wL+estj2533RhEiqwXtWKAnEHpzeQqN20artlXT5utnc3GckpBTEnJKQk5JyCkJOSUh
# DATA pyTklISckpBTEnJKQk5J6KVXEhoqHSE+ekUFLp3cGX5XLo2WA1k9hNgPgZtSan5KA0aUfHVpri5DGpHVZa0+9DbSZQWh4S2qoSPW
# DATA B/qYcigXT/JCROr3+5Q8/5yu/fmdKUiRABbofXzfcu19H8XzYCzn+/iu94L5qMJxg73hrZNb6a2lutnWGcpOsrij0u6odP6otHWu
# DATA yR2YdgemN1P5PQMHqXEmdZiZebD0AvyeozefM/OJ2DNawFCEw25K+Bm0eeNxfLL9rO8kesjHj2dJHA/1+WPwjJuOSv4XW1EWSZg+
# DATA Abc5ecRkiaLMqUpQPn3c8p6XLmYYVMOB6tFRapSPCNkoYaOEHB6sE3R642iORZyYJg8pM2GLkEk/WUx6h+CGiaZ8Hjs1h6qHCPYe
# DATA 8/ndjxHCzTGYJMzpLgzaaT+O+Yn+YgaabTnXvI1B+w1giGQp++g8dlFZ0YYgWQcLIJLkVp2G4SDVw5mUN50nApepHUfxeMBnXZFz
# DATA KizNgZkOHK0yxG9HlOXxkonCTbWZthNmHaZJx6l0zYrOZcBEbhzPUXS61ItPxl4wTmM+GLyVIvxtMm/uOnJsm94aJlbjMWFzj9Em
# DATA V5e+OUr1KfoT2CKGZyb3GeN8L8bxiseM6tlI3seGlBD06NGYT+bibHxa8d5gtma2XU8L1MAcKPNIFaUNBtgIxGmZY4iK1T+Yn0fq
# DATA zjXHeT4hR2J4BbEdFeffPRylwcuo6wQTfh05Om4dRQnfX8ylcbGtZqZOAwtPvDnvjSvjSKlwwSx+Cpp6FsdJDaP5A0lP4iucIkHD
# DATA sV0lkTnPHSSTy/Gavy5E1Kg66vwXJjZHJ7xqZvMPUflovCGC0zI6XQOheaZtKYRHaAoGol7GR3ANnOaGmZFBzVT1PQyz8HnXQHF+
# DATA j4d9g5UUm8TNMYG/OAe5s0TcjMLNKPIziqJJuWmFm1bsPH3YOP24vmnFfVRFJocj2dFTimeeG/AmJEolkEaXOfLl7R2dJ4upHzAD
# DATA lrmQqXNULyNIWt0s65mF9uiW7+sv3t63z8us/aDJcO5ipuLZWZfnRtPKcndXBVWON7JCyXi+Qy7V7ZnEq/qeg1QrWbMrs55XSN2S
# DATA NQl60s+5qOQOmdQPmlyaCxmurbTPy6i/LaMbhVBl/gpvZfW051cNVbpalObJjgxn6ds0tlDv8I7MXLzktTrf9ozdehOC1KlXb6h7
# DATA ThCfplk+TaTDowQDJT+lJbMw/RbdLL6RhyP+qnjYZGZqRE4jZquN+maowxvDh7JmoqcMWAbDpB5pFajMmJ7LGss0gW0qWmXytKxC
# DATA YNKfTUskd+r0QahZ0HZQOX1xsLdT33HYe3s03wHtFxJoX1Rl5ykTofIO4GyD7CoAtUVomHQw0BFswxcqRdisQvNU6VOfC1pB/u8V
# DATA axoViF6vWtFohSp3rZ7RDuS11j7qjMIW30IQV8bBsGQUdBhlLdKRAlgFO8VOcWlZtVv81VH97ttJhHUb7FLkKCJdgkZ99BAYhqP/
# DATA cp6L1Q6jPNyhCSRmgeG6ZRfFqilEpsJPqg4y8BYuBXnyAIampVZE1aAWk1073/exZoWcE74r5Fxod82iCuWO1y9MnxCOUb0sozRI
# DATA cZwM27Ot1SKmT+WlJ5xF3JJhdPsdc8vH2qYxq/9yfu9jJUgt0Onpc5gnRw3yC3u8ZDI2q36URyU+iRUILIJtzii9bF29vjTcnZZy
# DATA EAG3PnR4LO2gfzz98vQPp9+c/ez0K4j+nP7+7Fcs6gP1oJ+xhs/n9BvUhX69Kh608vDpn85+Bbmhn53++ezz0y9Of0c//pI1iL4u
# DATA efTpy9Ovy/TEV0ja43u+oXvoHSIttFFMiFLHW76gN9CNTlDo2UfUPwR/Ga8T82ii1MKWJVkQxCUZaNXu1CQ8gv6ypnOWhX9lr8a5
# DATA J0zanFOZptF4q4bQG6NAWA0synCnI2ShazUk3LSS0Lp2uT41Id4QMIpn5saP1YX1mkLDKBum347mJhJ8xWpCImrMeEFiRZaiz8uu
# DATA I7RLi125mtA9T4TXIQReni96oWl5ieBH2EM78WQneMV7LyYLmBohRGrEY/C9g9IDawTM4QFYFqjNLgE+j2XTR4Lw4YT1GCVYx+BL
# DATA xBpBElsUD9pukptBzJp+9rSkg7YXwYkGOU9/EU+vdYIu6eBfjtDZTTn3a/HtO7n2i3n263fsYparNZBtdL253nIdQkFZyUCiRQmk
# DATA q3meI+KGzZp685/O78KUnQ85sZyIbkAowET8O+ubYAmM1VbUllB+yySYUulSU24prUleZIYmMxrCpvOdZIOAr+Y4yI96oJSGCY12
# DATA mdOPZLlfL2whGSaTYxEjowCUhFJVRhJ5KYLKJcvTx5D5iYciXYwXkSF69+codsQRj2joUa96IGooJzRQYM8g+iBvMEhQdzog6tSD
# DATA nHqQUw+6RvWg3XzKjqLm52PeGwbvl8HuTwrdnXaQ0w5y2kFOO8hpBzntIKcd5LSDnHaQ0w5y2kFOO8hpBzntIKcd5LSDnHaQ0w5y
# DATA 2kFOO8hpBzntIKcd5LSDnHaQ0w5y2kFOO+iZ0Q4Kq8Pq0L+kdlCtU+83q8+RdtDquvNO+kFHpsi8izCvNTNohoNhdZPWzN1X+1EC
# DATA /C/CPr4URAn7tJmkgekNajWlMJS7vVVtnHO7pfNDaXt0j0e/lWtd+lulf7vN79P1ca1bpWstz6816Fqr3O6W/YY/anTf8yFY1O6M
# DATA 2o1Jrd4sN5qj1rqcNPxNGVcCRrePcgbU8GvIDL1hUq551WOR6NlSjeGw122tl0iqrpgn5bnpV0etRvU9lLrRbR43qpNGtVFuVOlT
# DATA UYKoG7R7rXVJ+xdXAxKb12pA0n0sNSAqRr9dz6sB1dr1TqNrqwH51UanOcipAfmdZr0VZGpAveGgMRgYNaBmvd3rhJka0HDYH3b6
# DATA 160GpEDJ+sCHLmsBaylPhI1r5e0oxKOb4Xaye4vCP2aitG5SpMNomOuWGpUG6//4rP+zuh7VymdKgxtrmBbswgWhGg+S8hGmxtCz
# DATA qA7Co5K19m5/9vzu7GHpW/Vqs93qcdhvv7Q5pe4Fk9JZTmdh/6KqRBrzInq4AqmsFbnNi+NqKVxiwuWUfpiEB4MgebBZeyir4ZKd
# DATA 9c2YowB7xYYYOzklIack5JSEnJKQUxJySkJOScgpCTklIack5JSEnJLQS6skpJR+PrKOdWXnufPnuIoyPKIbJKe8qY60uhB2BKAb
# DATA QZ2nP6mwmM8b8YQJ0FcOefPxNiwlCVtVgIMq8VQdX9OEtPmDYtJHZSKnT1q4M87ujHPuqI076uyOOl/yqPNG8sHrOQL9dsRcF3yW
# DATA lkOQxdOz+ij0s0a3cRN83Mq5wHTIXhVlOEq515+cR9FsnjUDVnbFkDR31nJzN22S5lqtmqdpbm6humbnB0oXNXrxhVcFyxoWZbkn
# DATA I7jWD70a82BqU0i3eLnnQxr7lLwQ28mrt2NFErjmiRZXF/kW77Y3T8IHzBV57mNNfpENAyYANEyfnH/2tpRmB6Lqt7R9wmQ9mOzz
# DATA y1L9XhikC5BG42BtP0gygur7c6Hko5EkjudygxxrBq1PcASyZ8SjTshnVbwfsnMbh8dkNBgAMahOVNrcjZU4TZwY4qEkJjhZ8T7k
# DATA BQCBRvIA8y0qYj9yJ0s0NDVENM/RV0NMK3dsX86ReskCZ7xx5DrAAXtwOBp/Dv5AQmxks9z4Kc3OFuksFP5DZswOposhHHGCuZQk
# DATA CF2kQTQc4sqix3zqEfw0JcayO+uwniIhoCLMdya4flHO+Tp6awdfLfjq8OpLgVcvym39lCl7eF07W4Ddzm19j7wRg0YGkIxj04yK
# DATA gnUU0i0c1zdN9vNc8F1cB631ql1fObX1Wk6ny9JbZ4v+Go4JolDYJ4SyKNtcRmrN8GdJkEYENXkpiF5X8V4X3iCaJQlZTRhMAVE+
# DATA BomQ0L2kcG4sMyoKjmxugFGEuiJN/EwYLibMQ6DuAb1BK4ZczHB+oIlYDKuTCYe/XIwnuZpxYMiBocKY6qJ5LpqXHzs3oqinTGjI
# DATA esAQLo7HY+HZLwp2q34SpBmFX8V7W3S6GSWto+fLcfnNkrgfDqDGLVR0cfLZIpRYzpPoc9+LjKizUeOdkwfVmoCTaC5S0+JJPeZy
# DATA 4RwsuJMfBYsj8pofkhvWaoElTkBgiSz3KHkHDBjBcIigGIdKspCn8dPvTOHv56Jfu1BqEeGkFw5AgjYIewl5ZFFFZhfKJIDYobRV
# DATA ylq8f0bPKHLAAZkC4qDMKaigQarRBZjjEK9JJFiqyKcJAwzGYS9IKt67wE/IJhkpVW6ghMAGAQYYSCL0xkK8NmJivHVEhvwxtVgL
# DATA JSSbQvX6M2r4aAiet0mItb+ov1WMfMSs1mw80zkiOBxFNkX+GKIc8XDoHZHL0kWUfZLeeEGV2g/A2Mh2DHn14CRYSmBK51O1YarD
# DATA Olx97AcoGZVzqpdUGLgRX2IW7kNFawgqzIRPFijDNeacE9aYw35Yb8TrUQbCjVFnVWr2NOJbQBPO+uAZUTUIp0zPIhgTU+EjKJMw
# DATA /VM0pp9LOg7FBcjEdvpBkiyZufEe1VnAcTuVkCjMi3ic1vE5DpiSL6uk98OISyVxYsV+iZDcURwPrHC7vDWmjkbecCh9Ld+ElxP7
# DATA Rl9eMusjjTGvXVjsG3m7arFvweWRdHDFXxhNIRwfDq5B9Pt1aN4rulC1deQaNL4/LrCQXsubWNz7XXQNGWPIr8m2nFQUc672bXwK
# DATA 6GOjkogVolkQJd4DRIuD1dJdp6L4izHVscRl4iAZHCG2bsvL/L9KRuYbFnWBOsyX3ulXp/9y9vnZr1b1ZP6Z7vv96W9F8oXvYuUX
# DATA qMJ8c/pH+vgFa8l8VfKMvsxXp384/QJyNV/hp7J+6iuPvn6hk6Lb6IU/P/uFEpehfJz9nccaM7+FNg1UaJyozHMg0zjVml0rsbhZ
# DATA GEMCWnnuuRBMv6HnaxL3OOJt23BySjSMuXuZXjhT7jKOj7KnXeFiOtiqMnOPb8ne7DRmcrM5MzLctMrMartcn8YMF9Dc9T0QiVNd
# DATA j4fF+wbgfjaCXtjvO0+C5VVKy1AfSAljJ0JgTjMNoDGeiaEhnLjM9qa6clUZMwgNIoLxfGJPoA7BVzwFkvvoocd24X3I2wMkbHuE
# DATA /ZHrNpWL9iE42jXTN9psGs6Z0xx7P8iHpysaMtssbzNOWelDT0s/Zlv2nXqMc+lP5NK1nMylPPnLEZO9OS9+DU58Jx++owu/bg8u
# DATA tlgsdrZt8in2mOuQlCkWNFOWMZwTWc6pNsNAScwg/MZ0A4h0TalJU1mtRTGMfoa4VUhPHEcJy8WgsbSsDJU8SHERR8aNojBWQ8Wx
# DATA XkBEZgm0xbFdSfFItplhmkAfe2OJuB0lIZ8HkGrXW91UbJ28P6gQ+Pu5eiSH8P9cJYmFGfIyI2HixGKcWIwTi7lGsZhzfMZukvDn
# DATA ItsbheeX0ql+InDu9GGcPozTh3H6ME4fxunDOH0Ypw/j9GGcPozTh3H6ME4fxunDOH0Ypw/j9GGcPozTh3H6ME4fxunDOH0Ypw/j
# DATA 9GGcPozTh3H6MM+MPkyr3eg1qpfUhxkOh/5g+BzpwxTXnHdSh7GrpV71as32qN6uH/vdxvfpe75Geu12uzFYrc6m79U6VarQ9rHf
# DATA aH2fvuefI9vs9JQuC7eltJU03FJ0WPwcr0Sjm2/jRqOQkV7YbRcT9P36ZRMcVLt+u7WSYMe/2hzWG7WrzWFDTOfqcmg3CrXlFdSh
# DATA 1SgXTHBDK1uNciU5tBvlSnJoN8qV5NBulLokfnU95YIJnt9TriSHdqNcSQ7tRrmSHOYapdm42p5ywQTP7ylXksNco1xFDnONchU5
# DATA bPpWX+7mW7lWL6SoLiSq9ovOvxXWC1JcrW4jaKwVS1snOtZs1i3RMUk/MZJgFkjRqa7op/nNJ0ug2elaCTS7F08gV4Ru6wmLsFsC
# DATA F9EzE4ym9cwE7ll6ZkGj1aiHeT2zIf/P1jOjr91wmNMzCzuDoDfI9MzavVar2TJ6ZoNWvxZ0Mj2zTr8R+NeuZ6aiHmpDg5kJSTCe
# DATA sCQHKKzohV6kNvOzDq9Urln0z6dc1DH7XkggNgpKkpPCXpQ1ydmBSF7kyaeu1n3Pz4aZvqzfJadvp8nxUbjbUlFzl8VpK9XiqrMd
# DATA M9E2kg87+zKRX1k9rNWtRWJ1b83PR2G0ufIey1EwiE94IQYrblVP25xVt10OWPCs2MzmNuyn05NYVdvVzRpodp2eE9GwaqtgkzxZ
# DATA 9p0QmhNCc0JoTgjNCaE5ITQnhOaE0JwQmhNCc0JoTgjt5RZCe6SsO6KGu6OkzPCZCl3iIqmLOLqHipDbhXXzDg1sZDN7MK3oTvUw
# DATA epWfOIxu3dp/hIt822E03DuJpoSuCIctZ/P4NYD4DyGKMfkRp7P/SPeg2R0WWmMhkL2G3210W22/27rNWdr/Lv9RWejdAQb8Ic3e
# DATA 674MvLX9w0H8SN5RfMVeb//wMdNm7vV+XP307h161/6hUL7hwrc56Vu1w8chgXXFBWflRfTfOME9lY99uluxj84W5PXUsPdYsgfj
# DATA uKN+/kkcTfd4tKIahD4cOsMt9aMs0O7tBaUeNUdwq1ci9JgheVXacXRnI5odR2iYcWQb5B3pHtRu9CYpG80c8VrG+DIjwAFy9PsZ
# DATA thJMB3vjaP9Q6ij/O69K08RdDcV3a9X9/A1wwSo/b+DeipyeJmN7rCXrzNFPx6zimFVWmVXMYWDHruLYVS7IrrKRFPsaWFc+BB2X
# DATA ZgAZx8z3wZxdhnjl6RJ53YQ6HUMBuiqRIC8ecmHOkaVTD2UjkvqeY5NdUaSrWYJ0LVuOrrZFjI7hC0wfHzD/QFMUxOjUPZkYnX5o
# DATA RSOuJUk9FIi0WUuOfdJbiK6fd2dN2IAJgZ53IzPsfnQSjmkQPedev6runRIELty7u3Qdmzd6Obfoc6ta91dao0H8UUroIRwYqj1D
# DATA r0Mgy9DiCHwvUu2wktxutD1MYuOl8SKBlu9Q5FTAvy2oERwOmT6dRC0IJE4VjQ8VcempQ/eGLIbeucIWM6rftfl/qEx1apixbhRG
# DATA ZHZtWht1VQuMd1KbexEYQzJf4kCnA52roDNDFw51OtSZnosnnxrX332WGuJMcogbkqMwfwM6jSDZJOonsUWBt2CEqvjvAupd0z7U
# DATA LVa574xTzHqUcoZapISp5PrxZBIm/Uj7QEauSYiVFmxc2Jn7j0s2u3tfolW9JWJmIXaZwI0aASXR/iVnir0Ua/i31Hm3VYiqwrOw
# DATA RP6kwKnCHPrHDACZK3zwGdJpIaej8ifLDUI4qDO/FnuamC90gtTnPPK07jADpf3UCrBD0BR9AVpTcl+0DQdqcP4mA7hNd/VjKG5Q
# DATA dznmm9/Ivm5+ho0Id3+AD1vQpThmjfAkhGpDEjiJLfAu18LY8yEdWh3tzCQdaFAy2h0csZbVHVWXdl0U5IB4N4zp5xIMZmtKFny7
# DATA /5+f/18tU4pitlXNKiimqCrJQJL5UsAY4Tv2TNDk0UiSnRBN+8rAXQOeL3r3BgNQ49HTogXUR2cj6+eJIusnQ3sFDzL8E+/Iiiha
# DATA MRnYlN5S8V4Pppkq4HQgk1L56W0owuAl9So5WaMSpI+dXKpeC9ZzieptbK7enC1KLQMvC4angsyDsa7ne6wnQ05iVpJa0xNrrrUA
# DATA mwDm0SS0Rdlm4wXPnml+uRBEzwpIKqLv3YsmqKshobV0BLEqht64VPPxdRanDNEr3lsQX8RrBlHaX6RoIE5JFiWvopZNf7to/W6u
# DATA W9Vzda1ixKehd44Puk7fxN6ewKv/x2/q0EoaUJ1g8WAKPfMTyAeRbS2o7qgtZIqfejVq0C6CFrL+0g9pDlLxPqAhm6be98SwxXyh
# DATA AMU6SXxe0UN449B73b4DZwglXMIzabXJq+J9n76GbMjU/ldmyJeu4u0jRK6aPyZHS5MMSiLRdWzg7JA6fln4nDItMHAHkn3BmGZS
# DATA h7Lik8pYIHfDSBGnCZT0OCaE8uD74C7FycCUeUsDk0gw1aJUJXkZ/YYlFMkbV/pRJJSn0CM7jmLqIerhQEaeZ2PwaF1o8Phvi4hX
# DATA PrXz1o0gFUz2Sz4Ohs0GyBhIAyOZDqHavXQczag+uXPw2AKhM57e9JjfVEcEwaAKry5MrDw0eUfhXJqOqxALiWk8CXHhaBHywIGn
# DATA o6lMVGhcml/J8HH9zu8N9kvQRIqMaZthUcIa85NYBmSpWozGqUhoClFyGCXk3U6QirZjprGNDMMvTdfR9RPV8wkLMqsz3klDE04r
# DATA 0mh9rCZ3lDaemMRYyOW5A0YKlp2Q4QWYtVi5ebgiy8Y2XDFXpLLuUgdTC7yaSFj8t0BFC75Sdxtxx5NGqZyn9fQihFyy2ZYLubiQ
# DATA yxoFBRdlefGjLBsDKM+UokLuqMCqpxzbWgveOJrjiDMzobAkJlQslTfhEEz2IJ8n4Yp92hIMzzJX+Xn6SdbBD1mV5KMvd1+lgbTY
# DATA 3/TR99zxuo6c5bPO5cuFYCzDYVFOYuVIuvTffgzrkLctp32dFcXymMXdbDJ7bo81whzWc/yFy6NWYkb+3fuMyY2JQAQ5mC7NqtX3
# DATA 4xPIIS+V7bzm8YUFolOEql7z3qD7QxpMAYYAQjIk/BomYdGEDW6ansjsYY6Ndh4vHTP/fqQUXbU2FcRoA8Jm0McFdxkBr178MFzR
# DATA i8pby9sRC2ZyAJKqY9GfUyGl2V+GJSdb5zJmPW5b5fKfWJbyf0Ny8uzXHhQpT393+vXpF6sKl4U7/5wJXuL+knf2M7r2Ff33m9Ov
# DATA vbNfnv389Es8gXu/wu1/EAlMuv2b09+d/XeIV3r04XO67Y9yq9OxfA4gm5dy3D9RBxDNWI9C8+ScR4KKJ7vlvXQhE1bZkM+6tfIg
# DATA d2D4DHYmHBGYyjRqiAkrdzjEybC0MOLN81tULF8XGjCRynASlnkIJ53+pgUsC01yfeqVwAHH1nCvDI9V0OWn4hPKBM0THyqThAlO
# DATA ERG7UkFL3i0xClKO10D6RwXKFYJxopa7tuCVy1veAy49EqxitKNLPGwOEGDTAkFmzBKg/WY0HEZ9bMjHtmXZcRNqDXB96zSkNOjn
# DATA RML9K4qWO9ngZliS711PS9dyp0I4gUvn65/A12t5y4u7+JckQnND7v2qvftOzv3Cvv3GXLuYZa4aMpnLp9ZvrkPkMldGTMmDfMGw
# DATA rVQKgGQns7m4wlmCoQc6daOgF/HC3zzVrUZPHB1hgeUBmUEq83iyY7XMjem2eGbjgccRGSSWv0ThLwXjX7KrxCWq0WgCYtpA+R/T
# DATA UI8zbFgDUdKOOve87XVFVlJZUjkHFmRBiHPJFClIBXWICsDKZ1qehUmZUR21wGLCo+yhBRNwI7JcJsC2ETY4DUyngek0MK9FA3Nn
# DATA B7PTTOYCePjmoP1lkP0VAXsnjunEMZ04phPHdOKYThzTiWM6cUwnjunEMZ04phPHdOKYThzTiWM6cUwnjunEMZ04phPHdOKYThzT
# DATA iWM6cUwnjunEMZ04phPHfGbEMf1WPWTNrUuKY3bD7nMkjplbed5JGdOSeqs1M5XFel5VrF2o8Lr8LjWelyxrdFrV9poKh+xmyx81
# DATA GpNyo+HVOiOROrOEx4pqZJnwWH1F9K1q5bUgqbaS12prU157vVanGazk1fcpr53WVeW1a+W13dmaVyVmtzavjV6Hf83ntV6rej7Z
# DATA 79Xktd65Ehto9zutoLaS10b1Km2g0b4SGxi0g0Fr1V4b3au0gWbrSmyg3er02r2VvDY7T24DVnKUWqPVHrXq1eNa6/udgjwuDaj9
# DATA 5uVE7Ggs1SJ2MixbInaNFg0bnR1E7AbDZl7ErhE2BtVMxK7ZbjXbTSNi1+/0w14/E7Grd5udtn/tInbYQ1WW1Q3tXRuWfp2lVtdh
# DATA zJndfzFdumLQtZ4ttbYk6Mop8zmV3WKprW2xVD0nzBJdXZVRsWY9zcBEQU25us0VdTjE1LDgJP+p8+9GFy6akk15HVGGE2No5NXp
# DATA lNWsU9m7nGKcrBioRdy1TWBCe8V4wUaxOasFtmDTVYtx+nJOX87pyzl9Oacv5/TlnL6c05dz+nJOX87pyzl9OacvZ/TlmL1RSclx
# DATA zJMK/V35yof36Ott/asIzTHY/OSVt9Txv4E5CYnDeqxkxpps/TAa73HqrKwm/Jlp5RP63/TeHLdJsuoHJcCmvrE4jE53QBNuj0/w
# DATA rEn8djEVTsZ6NGWPYOTOHA+iO2i/+aC9O2D/Ah+wvyj74TNz8D4LbG1nQ2SSNz7NOiUPRcgCBMsj+r6NC/HpntN/zk6snse+kwUq
# DATA r4MbscBCcMXEiEUeh3NYEe8pgR4mQ6BapT6UcmKGWuiDBaIxvIPBO1pAFKwXsjZYYLF+g/eAJuvw097bdDUGyb1mPxSaKJZoUOwK
# DATA ZLexJnCWE+Vs6oq8AdXPZ8pxDr0nBoGnYXPhw5lMKxTLdJH1cCuTUqHLIXpti18w6/b9mDzdSJ1Wl82vmnz7/QB0i4amPwlPggQH
# DATA 6hWh6EkwlqP5gTJQb4yCsE4CB9CjIBFiCsl8/jz0PGCS1B8s5iiSOQRd5ChfzaOuZaPaMJWWYBUbHiCwCcPDl0EYGCr1IGWWBkWs
# DATA FbA8DZ9Wj+ZbsvcOVG8ukDmMIiZjFpGGNiQQYKbU+EGiBAzicar0GI2aDieTPPBOMApxfnHafksmP5DXrKnEl+jEup2Kw8gOIxcx
# DATA csGqHC2Vo6W6DDreiMavja7qexH3AQYJgSJ60gw2VGMPLO6qG+ZEvAlxYAnusAgO0GMSoubAUrldHlg/ZkYncyFTuG1Uz5MIrlcF
# DATA yO6gEixRJ0j2mgATX+KQEF5+Tob18ybD5kKW4eb6DEseVZZrxSxXN+eZQ2O26cK09vjFtyUytX9uNedVmPX3LM/+2jw3L5tlHTCj
# DATA G95bH3M7J8dZAibT1iWrrtdm28q1Mh+d6WYuzxsFkV9fROOB5dEwWjy/usjviRsW7x7M+OgNL2DruZQRTubRi0+JKHYoKf6IHgqh
# DATA x3XPG4YnHNLmwPHcRFTBg7WGSP4oYaI64/+n4bHWvDIUYD9U47oeCiG4FkAWHftnGZBXvL8mpDDgeQ+NjNYwS7B/gJ1BwrqmNTIl
# DATA lC0DKXcWKpG8maEHpnQ0zRAduGi+acr2AoNw27s6EO5A+EqgegVtORzucPg2WP3s0MYqZ6e7AcfA0BdsFnjI7ZCvMr3wOHN1iqK0
# DATA lLGYsqsxBKfg68TeKngdJD4Tyk64VxVERJ8biiBKuohEZkYOg2ziXL20enL2Uu7YoMDvwSj0LIK888DpJ++inzzlGCqekGjq5jsl
# DATA nCxTCHzaopysw4pW8A8qts++gnJWGxeUkfxos4SkrlcRkbyXi9wjpE0mA1HaJEQzFQRTk/CIaszEZzkOK5JY9J8h5s6KfZYsMuUb
# DATA 6bbpPKIJs6xA8Fy54r0RJMkSpKzxNB8eTwLWbGTUOk+WKkrMpKzYA5lIxhAzj6c6Tq4mD3YnzVZ/dBfJVpfMHkjx8luKb+pXsyjS
# DATA Bd7syx0zgMapmYk8kVZoZsoXbOa3Njez7hSqmU3QP1uSkb0WPGLohn4XQyxATiCarAkhdr3KkVqS9cIFIEzRvPQiiafj+GS8FEro
# DATA hJmNMbjCF5mlHmpz3sCHAXJkRsUnasLtRbuxRsyNMhdsxw+3iBln45XusSI9oiiSkxBarORypgNFBs4tqZXAsn46iAKaBU4YoA7D
# DATA +ZL86QJ1HKngVaB7spIbM5N5XnQh75rpo6VmCYec70PMSDnmxhEwLBBGIrj2xH1zW0FvrF0vPQbf33kMJoOd0y2irht6U9beTh8s
# DATA V8ZfrW0jzQpUI0TTDDJG4SRKZ8x97b3LI2bAUYJxkByBVhrMjNNU69SfxImMr9JXZHAdBpBIRljgSvrl+lI9+8Pq93ceVpXvInwF
# DATA en0UNVCOahBoBWvTJWXdG8NlrMGi4FBEW/h0HMhx0JRK3zo6miLUIxNRjTARWGFqcIDOZJYwXz2NutLMnI+r6Hs7FOy5GFrfvNDQ
# DATA qmndAUwGSXCCDsK7E8bR0FqoVsE1fYdCD2GAbaFUOaC9F7xj4xnMaLixNOTpL+YVj0N+Zi1bbQ/oJ8EMdc5HQvV+Ch0he7J23VrC
# DATA S7XozQp4P1GE9sWPKWYSmP2QvH3UT/MSmF+efX76xekfT786+yV9/hn0LCFb+Uf68zPoWJ59ri+uk8X85vQP9P8vT78++3uWuzz7
# DATA WxbF/KNIYnLSv6Mrv2T9zK9ZOdM7+8XZ30FA8+wXrI5JaZ/+4ewfKIlf0N9f0zspBdz0M/rh9/Qz3fMv9JKvTv909isnk/lcBEqx
# DATA LQ3DlRoWleVx0umBxKLYhfVoelDi70fY7I4oah+SdUqo5TjgyFVgpggm5hp4iML1RxXvrYezMeALDaZoLORaAZqMHXirfuYbY/Jf
# DATA 0hORP6egacdQ9Zhx0wqaK41yfRqabJTmLmwt5DV1FQFcUdwk045ic/t9/uqBtGsxBknYVQpoRqlkBdFD2dkY4sxvAP2gZTh36pm7
# DATA tN01KGfyKimvlkcTTHWRmjEANTzNQz6i1ocd87F+770wSBdq+ZZqbAFRKFZXQMvRWGlizynrDHnzaByqkHXC8XICSIPFeFVOczeT
# DATA 3Ix0in3taSlq7lYOJ6npcMF14AKttXkZOPBSLKfeGBS4eiSwExC4EA64ORggdlmoBVtu81nrU9ehw1koPhcaYWrWLjSZKYpvaobi
# DATA rHKOEcQYKz1O+yAN1xYvPRvmv0yAT78NlSGxHC1fmT4I533EvXeV48w8voUYKHNp5v4nghMG2JcH1igw1FB+PUmRT9bk8AAvfFPe
# DATA 4kFZxfHRz9OU95F5vIdLsIgOKpJXQnElHqXUOnmjBIetArOM5qQ3nfSmk968FunNnXzNTlOgi4Dmm5wCXGYGcFUTACe96aQ3nfSm
# DATA k9500ptOetNJbzrpTSe96aQ3nfSmk9500ptOetNJbzrpTSe96aQ3nfSmk9500ptOetNJbzrpTSe96aQ3nfSmk958ZqQ3683GoOVf
# DATA VnqzNWwPO8+R9GZh8Xkn8U1KPSK36PWFZqzLddlfirphN6tYvyE8VPyL38rrF3YHw7CzWsvQBPTro5rf/Kzc8Zo1z695tWqX/9Sb
# DATA 5U7DI3xc7tbLzXK7W675Lc/vltu+V2vTl3q+MVqdTrMbyjvyefYbfpZnel+W55afZVmURS3DaNZb4aqUZbvr1ZrtUaczLteqlL32
# DATA Z13KbKte9umHVqdcq3XK7XKzWa41ugVrqYX9sFbQPOy1gmHgr9M8bKwrSkNy31c5blsijA2rKHkbH3T6/d4aRcZax6v7nc86rXKD
# DATA SlLvelUqU8er+dXPytQW9QaVsOYVpBWDsN1orc1bs9PO8kYJW9XctSyjmleLrDX6jdYllBq562mlRunFllIj5aXf3UWpMXcFSo1+
# DATA 2AkHllJj0Bq0B5lSY3vgDwJLqbHW7Hfq167UiL3t5W2QhhyuFeMSbGwe0kjGFiVEKYe1woy40fm2h38JangMN7IktL+1lhjlV4aT
# DATA O0b9fSt/a+cSnCIIhe2YfxV38xxEQ9NDC4DnQqGq3S8mrCjhr0wUslAnTaoT+rcu/+ZWqxpNIxvZbn57rcKjgEUqs8z5suVSawFr
# DATA vYTjRqnGc41B48n1ViCV4tvNt3M6habhWWxhMuR0IJ0OpNOBdDqQTgfS6UA6HUinA+l0IJ0OpNOBdDqQTgdyGKBz36mVRU9RNh1D
# DATA /JHQjJZ8vK/Pu5+EKp7Jco97Si4SF/CEJAVTfRsb/fZqLMnYn4j2Yy4RNVe1UpEr5ycjJLIgT1bH6eWovTeLwn6oTyPijBzihz20
# DATA R14HMjt5406Hu9PhO58OLx7RcgfF3UHx7bzbz8wB8vvRQ+lCJfJP0yWW/CM5ZGkL35gjjxZpKrrMWA514tkHq6eecRSUR151dnqI
# DATA VORkZhqMwwvSZxtWSwk9chenm+MJQqP2OW/HnL0LczbvKGFTxIfN92G8xG0/or9bOLPJKc5F/vAD+fg88GWbOrggSeTrm0kiVW0K
# DATA QeTrOMU5xLFuOKWMDxKbZTxC7mQqOA+O0/nQZaUpzxIEnuNoKCeY4zmrQKTsmhCCQjLeMCQ7GgMQ0YQlloPHXBKtiPIk3JmXrZI3
# DATA dqyStzQnKPlkXSGvB2PwCjBXL2eXOhNfMGeuZQmHaUW9IaLL9DRqihdIeF4HzTlyzfhDXZDQXyQn85HY9CoqRveDC9bLjzbXi/Qo
# DATA ZSmLASOTzEamQUJzUm9Kc1oP4wwLg4K6FQsSoBnIxH+AaNikwqkolIGQIGUdEfo8w3h/vNTg5inayH/d0UY+iBfMYfGTxVFWH5pt
# DATA eqbZp+PJEJtGINNAg8AM0yt0CFYzUjJGA4Ia5Mz6VHHjUbzAibeK9xEmBMytwEwJguuOxsFPDVHHE7LPZkPhBevngy3cs3pQlRqi
# DATA +bU305ekhj5I4mPYAJWZZjdHoZGO5U1yZDTBog8WjntTbzFFcfUIA4JgFkSFLNMYzPugiubF5afYbz7csd+wUSvmFkuylhkZJvEC
# DATA 7OMLMFWMBTwkfEYW8X6oYg0GemQB03IkQynDMpuINxBzofG6WB83S2X7sjA0ZDDbTcLdJHznSbibcb/gM+6Nk+lnmrKN97GYHS2i
# DATA ysq7Wu6+Sh262MJ6/yWKa7bVdWQrpbU5VC4EY/5WpD9b2RcpBtOPsXNIXrac9nVO1Enjuz9Y2VapJ/mr7HLWY/yFS5Pz7+OcshfE
# DATA J1jrhRnHBmSeNIHX8YXsIT46ze7mGeWte57onHYktvXMliox3xxwMBuotgC1//zNP2oYwa8c+UJlJwjSm4fjMU9dlNCEMHp9D/gz
# DATA 9Y4EZQVzVosYgIWNZiyjxaSnmyvwktFyPpooNMuAlecGR5H8LMiPycgwbQapmcX55fGeR5B0KWrkEtVWEmaEc4YNUK9Ai8xQJl1x
# DATA EiQrnLr5BmVRIwMcWbHqJaTVspJxqM2htp1R24q9ubUTt3ZyCcS2ERxeJ/kuCzQNFY8+k7mjrnkhPsfB+/QJ4bcBAZzz8+y1lpWl
# DATA E8GKjC0HuWu5NQ1Z6qfLb9P4y2e/+Yq315+cJ3SvHzXDmblgVhjkgEhRMr6WF7q3JeOrldrm9Re1ocDOrFzaJbfmYZPd7IrJb/cq
# DATA s6s2XtDv72n+33k8z5nE3rfPy7ZJxGQ7u3JONVetfNe3ZlvBV7NgJrtSeZVLTD7kLR6mK6SWRBQs7O6rciZY5VltT7aDatklGX8i
# DATA kaqake9WIPa2JPGE4k+CrVhKKxsCbFbqH6Zmfwk6nwG370kw1TA1s+TwySgah9k4EYGtdo69OglT3pqVDurNYUbezPTAaoUTEFc2
# DATA rsjWN4K6BRPQO628gZLqM6OB5g7GkGqNPVSqxYTux/bgLB3mk+4HU3AHz6gAEc4pBsmMF3o5cgwpcoQrT0ahAPhs4ELJQDTN4xov
# DATA bBHoqHhKzA4lNETT6WJGQ4/iD86TS9/men9Z0LMlwsVzdJ5D2Dpcv2ENri/Pfi56V1DO+ub0X5Q0F8S5oMX1xaoC1z/TbV9BoEuk
# DATA tU7/1UqHPrHA1h/oHi2y9aezX53+m1HpOv2CbvyK3/W7s//OCl046eCd/vb0y9N/JaMJxk5w67nA/wzura0bkApMYsi7TjBOsL0Z
# DATA HMNKrSnoyWlIYvY+Ghmnwvp9wrzhsnShabdLSjf0CJ19FPQwTslsXdiw2WZAdt4LMUPYJrb1Md1lMuSktnLQPxsZblptq9Aq16e1
# DATA JWrfRv+Jt2Rbb7Xu/ElKza1vzBvYVUpsBSJspcUV1AKhFMbJa53TXFcurfVBQKATP1Oum9VStVplr0EVQENUxfuAHIhBPaxgwZOu
# DATA UTDDWrDe+T8PeofIpMhRp0aEAs0VPiRHgLMFRQ2tc81tM0zJd56nJZ51bgGcbpZz71ft3rVm1sW9+ssRzLtBj37VDn0nf76zO78R
# DATA by7WmCu6HaN7lvrQdWhk5QrOEj+p0my3i0mT7iBVi2YDLJr1gMwD7CQuUUEjSPpQp4moCOMIWlLTgX7tMIjGiFf2A2gVsbZQvljw
# DATA toGp6Ak5OL3AHE3TGYqEECn1kF3VsrKUmTMglfdR/lmlibeij8jmEF6hi3ymnE+bc3xjihU+nsMuWCFqFkgANh6wZJbAgtScFacS
# DATA 3V8SeHuISFk0CNRJ9lCAYZhiH2KUjrCOGSCq0RfdFZQrGmIDYn8UTgKPd76zCteMfZGT0nJSWk5K6xqltM71QTtNdXaEzzc3C7jM
# DATA JOAK5gBOOstJZznpLCed5aSznHSWk85y0llOOstJZznpLCed5aSznHSWk85y0llOOstJZznpLCed5aSznHSWk85y0llOOstJZznp
# DATA LCed9cxIZ/mNRrV5aemsxrA9bD9H0lm5VeedhLO4YjkvXa44kWaq1nJ0FK1aJ1/h9W53c41X693GqpBT12dJKpWUJS7Vrna63d46
# DATA cam6JNKPEqagUi9rWdpSdc4nH5jr5NWkBt16u7Xu+WZzp+e7vW6rt+75TmOX5zthrx3UipUw8Rt1z/dbZTLsZpfN25/Ua81yza95
# DATA fK0s18q1Wr1ca7TL7bZX69TspHnDaEGeqzPoDLrrapDlwgqW3+56jXqNDB6v9qqjbrWQnKm7leS6l5DA4i6kJbCkN1oSWPVWq9f2
# DATA LyOBVQ27YWBJYPmUUDuTwPIH1UEjk8DyO61aq3v9Elg0EyrT7ztN2n2ffGU+bpXzNOLxdIoeH5Azuk8awynwqQusE0h0aGVdIt5i
# DATA /KgQMrF8wMrdQQH2GyjeUVA8e0B77eI8cN2cT0cJOxwllNVBxAnXLLa18oXILwTIHNGzJz4KyGVPGDe4ZsWuKMO1NuKjDTUfYdgk
# DATA 2mWCxyo7iBtb0y/+fk495V/UQnE4rpjberL5eeOnz3nNhincZlkvY+A7yXFtM97N0/qCMa+zycX43MklZ8HpfDmdL6fz5XS+nM6X
# DATA 0/lyOl9O58vpfDmdL6fz5XS+XjKdL9iCOiEfDg5t1a85lky5IlC6O2Lr8SLphzAQtqrDaMggU3XMu80qAM98BLGCt5IkRh7fVMgL
# DATA 3YsgD43RyZGMyea1dwpg2poTMIQtYXJREvUvbGvkdtgXzTGTCH2noeKTVxjXCDz33s6O/hOOXqZrxoL9w8eM0R9lucFWy2E0pepQ
# DATA qmZMI6p4H46t5N/A4EPdFSHVEs4xTgI5Q8Wtjrf2sEeZ5pf8Iit/ilCXhhqchHo/NvjUO8GZRYU+6TfOIJk11z5O7ZT1j/TLa9tw
# DATA B7chtU9WrjtZyfYf5TIjZFQmD5qkUb0JpwGRD0H9h48NmP/kFZN4BXmjt5oLt2isggobXaPenh2DvC036trgs0fF8qriGmPb2l+4
# DATA nOsab7dkaDKH11NCjJelzvYEQ/fnyZimfH/zN/IVmwHp6/53viPf6VGq009eeYslHl7Zf7QBeSvQTUNhOr/PiH1PGtVR3Ds2hUux
# DATA KTgWhRebReGi7PZPlV3BBGClRELWZzG5zwOY2933NQ03l5QPsi5AbRltLsib+ux+xjwgucRD2x68z/2Wt3lhUWjjU7nqELBg9b3s
# DATA qdvIqeYh5KOxGwnujRKTokKgXr2d3P6ZI5t4Dg5X83+vWDkhT4px1boJRa6RtaoJF2XJ+jiJFHSLpqzVSNgNYMawZBkeEGYuS4GA
# DATA T0BkNlkIh8OS49QlQ6AvxqiMhw0FXjIVRnuL0wMcBwEj+ng4Z3GlJOQwOitwKcEtBvoeLwwy3/g0fMgxXsWsca6O0YtxTt6k4MCd
# DATA A3c7gbsCU47jzHKcWRdAdRuh43Vxab0jhE1k2Gour4IIbOaZss9NMzbeBMm9iizoytVFf1XvxNCM4/o2sKZLpAyXOViWI1inihyP
# DATA OaLNAghYK2bv9h2EmA4xpsmnA3VBIWr5VpI/HBZXt/24VvJL9U/JKeocbaCUV0E1etc7/IlNNi9BbG4xY2v20IoCsM+SDSexx1tJ
# DATA tggPNwR4Q/ewcOeKUPBGMnkTw8pM5/nlkceUR+ilFEZaR3G2MARnM+k1JUVh9l+D4+C+DLGKzQwKKzoMim6i6oH53k6meS40Yc0K
# DATA INJih+QUPxY5TJCeiUTSeKkCoaa7g+FKCLjo6ROc7mLXyZxTVviv4pnmgkckjLzozxdKhWkcTXCRNxqBsAokcax2Ae6uVGelYAjZ
# DATA VMSGydnUQlorHzrF3FKv8JvQoZrzGcs5n3b+xUComZtxENVB1J0gqo1FHEB1AHUr8HzaZK/v5zrJFI5uHk0yUab7skzKBKglSwVQ
# DATA Sue9pWkQQbCI4ztcXfQ7usogZl8NXk5mCw2OKF/YcjZdGj7IHRlcObsmN6IERVYAQkcBBNRZqd+HzG+JwWNNtE6dOF6DVGWPAgyM
# DATA Pyl1IIVk9I8ZuDJXmHoCkvMhp6NyJ3tuzLC0WavIbHxg0R/5nMeV1h1mSLSfWoGM2DkA74iBUe6LtiFM9EgdS958l8VjKzKO5uuW
# DATA lMM0OuKyv8mftmDXvDa47CSwAYtSM98EG3NtjN3V0lkvIcCua+OCAuyPHm9WYJeKFQV2TOJCrZGugvZLrcT+EbaMUsmTRSrbvdgC
# DATA p8ydqoh0MQeCMqdegY6wCSPABgqvtyCgqxhTo37FezNigtUFE+16kyjl2aPsdcF2JVYR5U0gco17K68MixIDJIjodYnSZ3tiafuC
# DATA BV2wgv/z7/+wuYZz1igVzZSuSSjEv4irRv1obiTv+ZdMfYm5bwlUC5dqPNOn7udkbQnz+OLw6jwSfH5vyIfCaW4w6UVHC+g+qtBv
# DATA SQ93IhUl6o8BgX2m8I0G/JtM2K+iRi9pq5N0N1t9P5iIKYDKOqs6sRZMccBgK/t8hdUWPNXjcA5JLNndZJ72WMYDoxcLfSwhLStq
# DATA XVMwA6JDEPqj7NDoSU2hNiiYDvL0ze+/Xcj4ROuMc0+l+GwRLkJdf+9iBodJG02gMybmkyDiYA5fUMfNQwhAvykdktckxHDSzFA5
# DATA YVT9EEcLuD6pAqcIIXFCc3kKMr0hVBTJVaLRrsT0zNB+wYp8Z4vtKSchdVhcofTmSXBMfvOEyqAr80N1lGCkCLIDMcuEMEw4SBUo
# DATA oFFuOmfhOKQFXCLzE+rIUzMyqFF1QqNGynPJCBSP1rJqJi43jxSde0jzX83CDez3VOv1o13r9SNW4LOWq3C+MevdajksCY+wH1wO
# DATA iFBBUuUy4G0y9npDeZ5yrCJDhuFwyDVsjwNBL2XyapqhcXhH7lHmjNFUUF+EwfYnspu1UKF5kCB7Fm2QYK5I9RCu1bsL9cSOgy1q
# DATA 1x8NRP1RDP6sAPFSakndEC/Fwpsto0ctEdoKev90+s3Z355+efpvp386+zV0785+Bkk8+u83p789+5VI4/3u9Iuzz0+/wt/TP51+
# DATA dfbrVUU9Ox3WyvsZq/Hh2W/OfomnTr+mi6y3J9J79PePHt3y5dnf03N/Pvs55PSQg14SnpSN9N7XZ7+gv7/Gz6y490cnrfc8RGvE
# DATA 0my9eZlyPojQS6eyLRiKDT80sRlhvgccI8QwANMPIwVZ38DvD/R2kiTsRzOFudIFxiPu7ZOYyfq3Kum9IfmyOpAT07OjNKidm9bR
# DATA W22T65PSE9PJVhI/FFMSypPizRiJrDXH8ORa1LJ5R/VMHbqgqpAJI942CacLp6e3Q5tduaSewHoey3noQZRZ4mY9AhB6dBM8z8PY
# DATA R9mwROYanyhRH61wzjxrIv3Lhw7QaNFkgjM6EBOixjZixBeyvy0ywMVO9bQk9s4vhNPYc37+Cf28ltS7lHt/SRZgbsS1X4Nn38mx
# DATA X8Sv34xbF5Ms1oAlrfc0u851KOkVi6oXRSSkGjDdZMEjprZLRP5XfGJJRLFkcVbWWIXJ4jicxzN+Jkz5QHtMcGk+igfpLjJ5H6IO
# DATA ZRmrmCOqXkQIeOMuFX8SYYNJTKgMe7bE0WfmQu8M0kUCYbCACUapkjmeX9Jh+yRE/+ESLbllhAdHlAARWGGlOm0MaTAWua8+gtVa
# DATA z8yp4Tk1PKeGd41qeLt4j53mKruC3RvF7ZeB7VeB2p0qnlPFc6p4ThXPqeI5VTyniudU8ZwqnlPFc6p4ThXPqeI5VTyniudU8Zwq
# DATA nlPFc6p4ThXPqeI5VTyniudU8ZwqnlPFc6p4ThXvmVHFa7b8Xr19WVW84bAbDp4jVbziyvNOwng51bd611KNq1frRvWt1m7ndeOG
# DATA /U5X1Q1lMCLPapKoZ0k0GtWsbXxR25PDU343l1674ffr/ZWG8ps1z/f9kd+uHtcajc/KLa9bK9fqTa/r059quYMv5a6/puVWpfma
# DATA PqXWrI4arc/aba9dKzfIDmqNc1TnTGIrMnF+e20FdCzlPsq8ZZz1ZlYB9dx7v9Xo+616dSXL9VbVqzVrn5WprA2ylnK7Nmk2KO+f
# DATA lf2uvnLpAtT8Swjdca/QQnfSwSyhu3ajXm80dhC6GwxbeaG7YNDtNzKhu3ar2W01jdDdoN2v9iyhu3atXmu0b0DoDl2qvB1veOxe
# DATA rFuL+nDfC2kUiIKSJFxYzFuRiqvzglm2XJZPWuGWlSCVrqGVQGQh3m+ntS4CfyGn6nHsrcrAST2jlsDWFt2EVVczaWB5XkJOpS3S
# DATA deu3ChQV7VZl1tbWjHF8evWruk0NbgcruC4o4qTdnLSbk3Zz0m5O2s1JuzlpNyft5qTdnLSbk3Zz0m4vmbSbLeYmxeYDW3dESG2A
# DATA U26v7H9XvvGSI8tyKcmzeB6M5X70qFvvBfNRhWeSe3xx/xbVAI6j0ntUEG0GjpnFjG/fy73jtnyjH1MeRebx29iOt1ezU/lYDpNZ
# DATA iRTfWUiGn105cqYVxGQKaI50uEPU7hD1ukPUhWM+7ji1O0590ePUW4hvr+uYtfQCxsHga5dVVnPM+ikSedyE6sJAHc9WloGv3t7R
# DATA vqK01d1uygGMjABePZWNTep7plmQ12KYRExA11SyDRz7l0UnbLHgtahKbTPxrfhTUDEbt4ZmwKFqqf9zsqufN/k1F0yGa611Ge5Y
# DATA GfZ3zy87Vai0cT44m3TlnEyqhzLeXvU9pwOxksOalcOOncF89jbqPbyhelRoSIOeX7mHNxjlsRtjAS9MTvSB5HeGYNnEGMLH8FN2
# DATA dOh7KcGSWYljmtRLx4j6j5cemDRhZBH08gQUSbRe1LnE6vjcOHVDleKAkqAEAXNGOsF+DNCjUtLHwVl/gi05TOdYd+cpFVMwTRgR
# DATA WyQAOA3ODIy8jDrASTJP1m4ObTIAQDaMfmk8CfVA9C7NXo4xQxqxAAb37z52B6sCIdvZWHO+QMOLc7DYicQ6JLsdyTrc+oLj1ouK
# DATA wj51eiBeMLcWgldB3zhHCciqPymTbiv9gx4fIwUU2aqh+tRZhZ4TBo7rkE1dYUC6auXUNWxS68VTd2NCLNgfqtpWU2AS6dcTlFW5
# DATA dWZtzxikeU+PnggtUhGn0vqpjMVCzLMGyxylS+Bho8RiovAZDIw+pKECSkhMLCkPUJR08tt8gwElRQpuzvOHTPYqWQ6pinWO3zET
# DATA tYjngJRV4TOaR0mJmdk5N5qVPYfQNOO9LR/AgBRJEQrAEYwt2f4AC3Pbc30foisq17xNKRzojL+lKa4GNLtFbv5/9t61yY3jzPf0
# DATA a32Ksh0OdlsAiAJQuIhq6lDUdUYXHpK29qylVRSAQqNEAAWhgG62ZUXI1pkzMzGOdcTuRGzEibM7sbEbsW/2hca2jmXZ0rzYL9D9
# DATA FeaT7PN/nsysLNwa6BubZMomCRSqsvKeTz6Z+f9REjj3CjzlK3hH2Cwrqk7oMabJfgQVq5JnGdUJK4sOPQYVKOrLqujqFy7G+DkS
# DATA sLH7JGdpOktzmaWZG6ecx9R5TE8zUJ+8MKXEIFXKipMkGbJKHTeITJ5yMJCmslQksaTqeUGcFQUZjKA7h2aE9WmmgrFnxZPVO9Wu
# DATA eBlxOwrYG2wlKHVHaZNquZHDRM83ZuwmXMDhABsYRCDbQcE2gYKJxWWbVqvuNH5uprvoL6vv1yqdnKvq8+q7tYxn3vy4/hixLP+2
# DATA 5Lj4L/n11SgXXRiCcnl/FFFnMmbXYhFHFrVliPUNP/D27ZWMSq1MF5Qb8YNIEchoCoKtcoOjAtnt2PvbpnrRw9cpxkuEjD0kKdY8
# DATA 5FRHyj0EjK3DMO2Llqq20OnSYJBeBAfnSvLv4WHC+delcWqcz71qOZ97taaVew94oQbJ5r5WZRIUSwF0nrIcpUhjyl3iFx5EwBdh
# DATA s66nDuGKUOkF5FauDW6fYcHqDLMatOTZm9SnUuzemPBUdiwTmCzfKnO1rtoIrHybwpTiZTI2nOLRbIohB6Klg/zEikcMhvVQzaPZ
# DATA laLgmUnYAXY0Dq5B3tW3yLu7qAITkZXI1gdz2TdX7aqV8lz2FXgqzSbqvhRFSvNUUUoFsU9aI/ajdyfhIbby6qUB1pvNlgbOk2d2
# DATA H75llr27Or+y0UAh/JJHobaudSa9wZwK4UYA3Sf0wgOyOYyZThbuI2p4A4V26rLq8DDpMsnP62Md2LsvQsHMtMIVs3xiVmVSGugp
# DATA 11mTFy36IrLNHsy2rmmV1RmXDYySccYxkDfQdB4+wFXldRl5fpNqWFfnVehV67xniCoqtgWyC4GmS8oRI7YbY+S5riXe/ixWfC/m
# DATA xirvDZuNvOX8uiK8nhWHRIbx6sVTSMzaHK//+/ibk98cf3f8NRhb33jHfzz+/fE3x//9+GtGb329COz63+mnfz3+Hoytk3/ALZ4g
# DATA uY7/7fgv9NO3J78++acCwqEwKazv6Lc/eyd/j5+KdMc39Ptv+E3fHH9Hb/765AvGgwHZpQhgv6Gvf6YA6SfH7HoaXCoZ1A9d5tDm
# DATA AUkfksbwgVKT1LjAyawzZfV76VAow6KpwBcPMP2Lh+KClHYLF2oPp8/BAYBCCT8FDiNvROXtnh2lkZ+Eg7UYr9exMt4Nj0xMHcfL
# DATA 9rWoDuKqQV5LSuXySF6qFmZLRg9UtRzEFM/J0fz9Uhv1zW/nKulFwrzgMlQxES182Zkf6Xg5oNdmRXfhTK8HUQY6yFgQE0BSdZdl
# DATA qBxccl6K3gZ7gURGmKEK5hQxPD9H+Fry3oq7enZMvZtMr8U5pVK6QPY6vTKutmcWW9mTQnudngqH9nLmwMWbA5r2dTYr4LlYbbkq
# DATA C+AyDICNxv8th/+rGf2lYi7kggX9umaN6jI4YAvJB9QUa0Mpc97Xp6zANRCqV5yE+XS+PVVbI3gLBIuExOHEvEkHxSmXBScUp3Id
# DATA bEQGe8i+XviDsAEnhestmoSDgrLkaECLuzMUX9TlYoSxNqEawmvI3QzzxBHWpoDZMQLzgAIVlwecU9TG4ZqJR0XKYgaxe2RdTONR
# DATA pB1VvHyG0LEMDbOlIDYLvVjsEAOCcpQwRwlzlLDLo4RtOORsNAfa1HS+2mnAWWYBFzEJcKQwRwpzpDBHCnOkMEcKc6QwRwpzpDBH
# DATA CnOkMEcKc6QwRwpzpDBHCnOkMEcKc6QwRwpzpDBHCnOkMEcKc6QwRwpzpDBHCrs2pLBau9rln89ECmv0gl77KSKFLSw9b4QKs/PF
# DATA D7yq3+wH9dYcbapOvWMzWkabqjYlh7iMpAxqrEgppCzfzyn1zJddxbcLr57Lf/POXOhBy7/E0Fv1LPBaKxe4pCoL3K/WbQhYLvBW
# DATA r9lu9+YDrwetCw89B3qrCYtNIGV+PQO9Bc1cAFEQhs3qQrOgxz3fbx7UgkGl6fmNUwhkq+tE4wwAMm5sGkAm7TYHIAvCVn0DAFnu
# DATA CgBkQbfTK2cAsnoniJplAyDr9DqVbmQByIJap9W6dACZbqBr4VMlP9AUstz9ZnTUCwTBJrSxfBCaN5b14zqnFhyZ1qNtLMoseWbT
# DATA ZYFSXVkgFdvxUCktWRP22SDKvTnnURDLAM/x/MV4k/yA7ASYVEs8khXjkZRMmV9mWbLQFyy8oHJLz7Wo9/Yzu2Qu+k2255Zx0Vqt
# DATA Vp6GhlXm1ZSyXLkV5spijbWTv3HO92Dchw5D5jBkDkPmMGQOQ+YwZA5D5jBkDkPmMGQOQ+YwZM8Zhgx1gULpDqJCxMtE3b1ygZ3u
# DATA /GlMZneU7v3iowIcqgfRHluwBXS09/DTHqrkLVOh+XQZrKPJzu5ncW9HHtr9TAdNLRQmSDjqRKURWai7RfWqW3bwt1jVWR/c2JHo
# DATA 7d5CV/DhjYfZMbau4MQ+t+Y42Eeo3y+liGMfa96L9NNTlFRW8qCJ8WRH9VbQJ5b0UwJG3Rf3xmr3fvpTGHa3KH0I/GX6bfczfnpv
# DATA fIvPZFCc6Mcf8jWKx9LU5BJssv6WyfBbUuswoedGn9UwyvM3lL4z5b1CwumTP0b52XuIQ1L585cTij4TPCg/4kSyT2z5W5+vfh2T
# DATA 3jpRPNjZoaQWkebdm2zaAvKmsoRiQkk29YIaEqe+xG7c3c+yCmNdlrjb91HG2Vy8rAapWCJXJYfUWLD7WZZhKDoUZ0zZGL+syHks
# DATA 6YZ0xi++qG8ujWdkmnymYv6S3IlTdnRfgSNCE+sPcOru37/4Z3WmEdi8+EV/l7oYisRC8EV/d03YOB5ph30fxyV5+WMx9M+zuvC5
# DATA qiM8mdRtcrEqqwdu5Wr/Lalne5jB6qpn3VCoBOV8i5rMRiIlLIQ+rg7cyujCK+sM3KzNq6cmOEN62lNcvnZ3YdX8LAfm+pl1TeI+
# DATA VFaz9qAShajoJJk54JJo8RmUeEDzIdOn6hpoHpOxYjcXaQr2MB7RdHFZoFhJo4eiuUxyzBinM3FGnQmnL/Hs60tsS5K5DroTvLKS
# DATA 89evx8m8i0PwIHJAfFUfnA738appMkwmNDNby5S5jqIVT88R7ssgzSxqbFw0amaZiMkZWTNebolIqjSvsN32y1oaWDCbRk6MXqZu
# DATA gYCn1JNM5MMWen9EVllBXE+iZY/IG8tbVvOSMWaRgOsJ66E/m0xZ6itW7x3TyD8S/YRESX0YEfs1Qh+nKY8+Q0f0cw3HmVDOhNrQ
# DATA hJrrX51olxPtsobflcbXdRDzenUWg6mVl60yUl5vii6U3ZQw8oyjBA3tsJ/kRihBCOgBrOTdgYgNio41dUKZCyv4WPSImmM4iHtQ
# DATA vIHoNpwPIiE1iqKuxoxty08xEVXAByWnDWn1whIlLQdP2QSeMkyk6FjvXn1eB0SZsBtNJPDl8+q7sdtHuNl3+dPqO7W5o/hC/Plp
# DATA QKfYubelSn4ThuNqnfysLHIsC/bqaXF8nhVlIxvGr0ky2+9njeEThr2zhIfGJc1GZDyyFlW2YRrt+SCJWduqw+ahp0/Qw2qcsdjc
# DATA mOV7YWxSHPaj6UVQBs6Rf8F2+fdalD7y2NluoQWgjavgTia9LBknrvCUeYa26XAYDh5RXmn5QA4Pt80GwHQzqtGLRlwGLN6GUxBe
# DATA dzbR4ro0SF0M0yJrhtvCGSrr8y1r1ZJvr9IYL/v+mKkzi03tU7YV1bkoWilkiNWjEVgWkpcsTSeLCamid0XptOT9LQMxok5/FH86
# DATA i4yCIlVSmtCBlTDtY9rRD7kmIl+nquJeQG5m3dS2eXlKHdS9nuTkB1R3WAVRSzUbDKnJJEojVyG2UBVq1CDhycLtPIIU5Jwpq3Iv
# DATA ZNlFhfwbRGqSydmuNOSMqHcvPww/qRZc364FvxoO2I5QU4XIZtHAOOAMSWdjTMAogeGkfaTmBh3RWZSdziWPV2qQuyxHPlFsN8q1
# DATA XhRBRBFTLbIoonQcdWImwor65eSI9QzNJHwUHV5EDtpj37YVsLw+C7OhVMFWULkm5qKm4NK0a8hdGzp7Reox07BOCCoPZdQhGdgw
# DATA 1bGDwuuTRYj6hSxjFVAWPqRKDR3IA2wVU3tsri1U5RlybWRBOL+G82ts6NfI1zTn1nBujTOuCa10gVyaRrmqsjn6K0xxqubGu/HE
# DATA WRnrvBvMZFzJseeN3rzMgd3f6uSivmYmvbyrwR45zRU96+Vcys5HYmcIfUt6PTENwq7YBTmHBO9qoZ/ZRjK9zo7anrKr/CK6hY94
# DATA Qz9eIZFST5ueUX838/yqHN/EMDAh456MFz5zh4vD8LHcUZZzctGYj+at9p3wJhlOiVWmG0dVPW2iqr+bqFZOjarf3Diqsu0HkeVP
# DATA p8VN357Fzlwx8asti55vRa+yJnZqVdD4s+RcAE//wNu7yfsUh2Riy41sfkyGt18WaYUsC3EsxK6D2aVcnRvT4D6V47g3JYisIhvf
# DATA jNU+zKUVDhwxiWgy2LVM7ZzC/38i27SjJ6g0Me9hlDQgHZkyHIY0vAO2M6ZHyUDDDExRgbJZrAZSKjqhmmwJJdXs/bWQlhiSk0GR
# DATA YZa8Y4ve0gUPMxGaKLwoBa8b//KXMYYUdq+MZikE+dMjsn2TYZp5Ue2Y9aPB+JSF47lSzRaPbb9qtgws+S97tujxe/iQlfiZApOt
# DATA XNIoo6lVfcSG5RJ7Pqxyi3U4m5BNTCadTTv8bwwv/Bq0wTyD8OS3+HuRdvhfj79iHuFfjr8//oN38p9Pvjz+7vjbk/9CT35PnxS3
# DATA kBmHIBZK4Byyx0DEr4BRPPmCbvj9yT/SQ9/itu+P/0jh6Cf/cPw9cInfMAaRgnTMw6dhhmGqVzax4AoP4glylJ4pKH8ldzgaicHC
# DATA SYbuLBEmi+gelaLQCGBYGYIH9aTa6BnHUYdm4+vghvf1NgYaABit5tCG1mRCF9hVww0XSuXy0IaqjujbwNnQxB3+ZeF+bF+xOtwH
# DATA SU/tablwtCFHIAc2jFOu7A5ruFmxXTjW8PXH4wF6mVA7Q4ZJdzYIQV5PpqzZU/I+QN/PfVe2z4sXv7Axnp41+58oDrMh95SpbIOC
# DATA CyWZhnotKxwJOmYBaHh6FVxttcy3rCeFMzw9DQ5n6Eb6c4z0mlt4lgH++fAUXtngfvFj+0ZD+5Yj+9UM7FIt5/LAYhY+qZZzGXDC
# DATA uVRiBQAkIMX5iztWYvU5x/kEheLSVFA50Nb0JuoUxcObr2VbsZbohpU0Yq/ofL5tSCQ0XtYsduk06fCKI4/HGhXH/DiuJV2aa49S
# DATA E/1oNkm8cMj4Nx7yIzIb4k6MpfGcTZCzAKLHOFiMwLsRvFFqR7VaKyTrgYrz3ShMESG27TpTuGLESGSvjlDqZG1dFXV7diT1y9EK
# DATA Ha3Q0Qovi1a44VCz0dRmU8v4Km38s5j4F2HhO1ahYxU6VqFjFTpWoWMVOlahYxU6VqFjFTpWoWMVOlahYxU6VqFjFTpWoWMVOlah
# DATA YxU6VqFjFTpWoWMVOlahYxU6VqFjFV4bVmHg12pB54yswqjb86PGU8QqnFt43ppUGPhe1S8fFFutT/1GsdrwGgH93a8GlU9rLa/i
# DATA 1StetXHQauVyqeO3q53ePMaOwqovxdjVFsiGctJPAH6tPMAvqPpzBL9aMytrObaWEfyiZhR2FsGJFh+wGeSCr1Rb+eBb1ZWhm2Tm
# DATA Qq+VgzWhB2cK3S6Rpu/Vao2DWmtIXWux1jqotTbOaX8RRtjwvcBv9OtBMBdKJ+i0252lKMrtsYPSbjR2UJqghR2sd4Nmo3sqdjDs
# DATA tXv1HHawS393KxZ2sFsPGoHBDrY7nVq7ZmEHK0GtWb107KDZpgbh//2N5utruH1i33oLdpE2x+feZgZKNfV6M6LuJg4LEr+lAMNA
# DATA rcRVFmh9WFhceMGc2902GnWB5OfdZO55PuwAry5/7DDZOt04hwJtOiFTxMjNB3U7nDdULGxgPrL25gI9oqtlr/Iyb68spuSTVoHv
# DATA k/9Sf+wZ93ri4Fy2FubzZI3ZsjbJbE844KADDjrgoAMOOuCgAw464KADDjrgoAMOOuCgAw4+Z8BBm+8myRYvhpDS+Kg4or/702b5
# DATA xUq5QDNL9dMhF+GuTNk05ut1OSTDB93QyF7kX8Gl6wwRcOT9f/+b1yrjWzeKxqUP6b8RaGsU7u298isf3viAtdT5HB0v1CAQ+lGC
# DATA KPGUhyIsYZnDN4iL1z7CvUzHC9spQtw1T+ETv+tt+yibpM6L0in8yNFL3r//5v9FZBbSvlOtlF+Uqyzuia4BQWqUmUOIubPdp53t
# DATA dme6n/Uz3duSwq7DWe85F9t6TNg7aBrmiZL3Lqq9re2yFA72RE+HPz1HIy+DAjZ/mP2iGWCLkgBnJYDl/bX6rP47TO2SiiCv6UVG
# DATA 1+Y1uB5Dr5vQD+khn9G+ByckqhZLAfXDeFLyHsRTdj9pwXepgCJcPhvL8WRVuLnj+2EmZTSGaGPS47PImWjOnMLNQjk/imAqh0Zu
# DATA BzbR1SvdPKFTsFYLcsaQM4bmjaGFHtWJ3jjRm9PMqOshhnNP6isTLbqJwV98krSNIs59o91AzTDeHynyl9JQU/jICQ0LHYhb9HCz
# DATA KEmkIfCrcI9qPA5vyGf5DtGhgRtyYGu3LNFM2Rj89RCqM/CPZUo2Ng+GfRei2uFwX5vhvigp0CdRSZ9yq1kN+2K3o8hC88fV9/L2
# DATA XO5ZHvKnpwHeZeXFltyVB2v4STpXhbhyF62CSldsKwGuPDxMRKwpmUEwJoQci0BWhmgpWiIRNTxkL5TIMol5SOPaAbzIv4Q8y2SY
# DATA Vy8SlSKy/ZJsvAshCEO1IxSN+h4byvrMqTQaNTtYLuy8KABtFt7EJskSaHJMSzlgbMCCMmcMPWAJQp+Pf3Xmkru/ccndlwPmYqXr
# DATA onsHtgg6wpDZAFQc+0r9O2XSVzRmdRzFEsqjw1B8LOkjat9UBDJJvaP5jPAYqn1R3JsOoqkCC0xUXNJxMj1/keVSdnVllvUmW5bZ
# DATA ++toZapfkjJ7HwJEyMd2QhGyAVEsTaTXUbSg2b4wsih3qRPHxaRH1ojhafWiQ9Gc0oPbVCThcacs7nBJHzL9jZkrptFx6bdn6dH5
# DATA SyufpqeguN7buLjeCwFu58UM6uszHlXaFy190xio19uHP/xRdCTWfjuEgpbXT4bSsDA5GHForFE38qigJqCFAZUDXhU74HvxY8HH
# DATA MTQhK8x54bfzF1o+ZVdWaNkovGWZPVxdZno8V72iKAfiWlZe4o/APnwMA9SEUmEFDsQRw/LIHTVOsDfOu8Pl22N8F3VCECHDuCeW
# DATA J45NeeMZH55j8YQR0C4X0O9lcb/+JVLZtETei5RyHYaPqfpJES7lfFCkBxhpTmJtiFBf4vHxLrSAIxEkFDCgajXcv/HMGgHA7Oah
# DATA LE61kYLSFf27C2gziwk5UzFdLWHuXBiT58HPZgXhHG3O0TbvaLOrlPOxOR/bGRcbV/rkLklwWqbkMtPDCIjKDRvTuNieINTgkshz
# DATA OU+W3nsCe583WWP5qcn7ZngmrH4/BXSWhWK6K+tSRo07DXVW35DDdqi9ZQbcxfMCtWtvpzM8FXAnAWSAO/XdAtwtxcb5clmD48ob
# DATA Q+5kNw/chfggjDGhIEOlmPNqzoGoHsi8hzqEBZ9do8zYL2xr9w6xkMn7ixrl1V4+3+dHHkaP0RN1rafolzWP1fixt+juI/uZWnmN
# DATA m3Alok6bpthNS5ba9OmF1Nmuu8M+heJ9QpbnKDoq2ZLPStdZOgE4hA4Tz+eWFk4ULE5vWBvTNEmZ7lh1ps6C4oTpFQ/cFLRxx4tD
# DATA g/sW8dgrd79W1+YXq21nHgMuqcCqlTLXO6uFUx810/BLtSe3k6+p0JtWMuwUilZhL5CF/1i6vhHFcSBTRVbNHs8mAL3LwnaSsn6q
# DATA JZC9AUTuGTGeM4Qc9SJRZxL2phZC7l19rXjyd8ffn/z65DeAyB3/YREd9y9L8W/05Wt66suTL05+jcse/fM1Xfw9//0VwHF05dvj
# DATA r07+3iDhvjn+WimkQ+FrDO1UGrIdJu7am/psmYeeqTPe34QHofd6N5azWCJ6r/aV8Oy3N4mjUZc6EP52mEwGXWP9w/M9G4vvFK4E
# DATA cZ0Njpium8ClLRRRdhpkCxSq58FT0WNqaN21CLlXIaDBWhMe/y08CceRy2YEplO4ao7c8qK5PJhcn6LD5IIMTs31VV8/DSZ3NxRJ
# DATA 8MsAyvHmK7Id6V8aE8R1hdEcDcYB5TYrugsHykmehWzmjNC5ybzKTKe0YaMmU0PpoMhy0RWFF/hoeEO/y9b2/iykRjGNqG97LU4f
# DATA FWD90NN37/3MS8eRImXg+DulTanCzNgGgmtxugFtbnkdXW3iLG2D1wU7tzwxDj3nrIdLsh40lu7MRsNz4UK8OoPhkuyFjcyFLa2F
# DATA qzMWpJIuywxjKFzPhnYZFDsrGwCawyJxNxqDQ0WmjBmoTQ7xbH5FtnSS4XCG7hoLeG9jBtFhhwVLiqSUL53IHvEnETsoxPuHDEvV
# DATA Znsa6anI+HovnvAp2jTdmHAHkFaqfLMaJkYZckAW4UT8HOrXHs2VYz7gwDuC3k0+oRHN4+R1KAOT3rTk3dfxlgMKChY27wResFvk
# DATA rIBGkBlNCyaZIT+giwPp4D5lctwR7zGnfSTuGt7LGY2Yo4MT8mhdAJGpKkG56ph3jnnnmHeXyLzbcPQ608GudWb5lc80LsKjetZ5
# DATA hgPgOQCeA+A5AJ4D4DkAngPgOQCeA+A5AJ4D4DkAngPgOQCeA+A5AJ4D4DkAngPgOQCeA+A5AJ4D4DkAngPgOQCeA+A5AN61AeBV
# DATA /Gq3Wjk7AK/6VAHwlq1Ab0TBs3hxlQxHJ6fRsnxvzCmUBs1cdtWCViOI5shqlQoVQG0NWc16devMr25W2pV69eyvrtTP/Opqs9Gu
# DATA dc/+6mr1zK+uV1rVWuPsr66Vn1hZ1xpPrKyD2hMr67r/xMo6165bzavM8Fy73u7V583wXLve7tXnzfBcu97u1eduXOUnVta5dn21
# DATA ZZ1r11db1rl2fbVlbbfrSlC/ygy32/WWrz5vhtvtestXnzfD7Xa95avP3bjKT6ys7XZ9xWVtt+srLmu7XV9xWdvtuurXrtRUaJ35
# DATA 1efNcLtdb/nq82a43a63fPW5G1f5iZW13a6vuKztdn3FZW236yspa9v1UCl71UalH9TLB43gLfqadzo02vWg1ln6WK3W4Meq9cXH
# DATA anB0NLYxx9QExILL+/VckH6zWq0sxiQoB14lCPqV8rAaeOV+pTyXG+0gCtqNpUj25plo6tWMpi7+HIum3iyHUVDP09T9VtWvBDma
# DATA +hxfHTT1dtTq9DKaelCp12ttQ1MPW+1eWM5o6jU/6FTKl05TZ2dwsc2b9I2nUxbbNRY987Y2xWFtPzMPRDdLccuW3fRGjQZv0MT2
# DATA TGaiL+52rMPPKq/hg2CbbcuoW9syVgLdrVDXs9aluJTTMjDLLrpG8LGEfthNDl9q0Y/4U/ZUKX5eolcN4QJbsQRbWQhufR5mAXpq
# DATA q6nevybLVubX8ZLdB2qtV9cwswyg9oJmnu7C3ImC/PJ2eTVs3S6pNe7wZXWNndzsV3dQdQdVd1B1B1V3UHUHVXdQdQdVd1B1B1V3
# DATA UHUHVX/OoOqZxai0G3Z2jX1Hqfbui/ZHJvxxS4hV3GWzrTw4Yly5iIoUh0k32hN0BV2UbbZo1Nk1EZkowgbZqwRBPeCrmOWJbFq6
# DATA p9noPDVWiHP1GxqlBqQjYnBBTCHMtteUwOOhgo1kv9TlBcm0i5C5MPEF1ZzbRimloTraKRfqtV0YRziosnPzFx+q/17a+/EP8e+E
# DATA g/no5n6BytXitHPZeotweqgK7H12EI7iwSB8qVIYD2Y07U9fqhYgGfdS8PkvOCo8jTVx+Ujj6R/M9vejVMZFFiDz7t959yWDje9E
# DATA 8WAHb3hxPnt+WvKbTJN/M35VoPWvsvxPpsM7F4oEIAI4NMlHEJofP44FKu+XKjpIdM6KJYJRQQQvoKknQof8QlVnoIk3hTzflMxl
# DATA XYNESQiSLQpIz5mQacjS1VfWmVOcwXFvhSX7mZloQCJtTp6Wns4q+e4tjCxwXM1p5EDsQyUASi625A3HWAaCHxXyAh1Op87p1G2j
# DATA Uzcn5uIU65xi3RLNn9Usi+uiZOeNJ2inrKGVj5ORsruTl3Tbn0EaF8JMq7TbFNhiBN5s3IlV0JjfsRqrFqtiGu28JF0erbUgR2fu
# DATA 61du38PQRF2Ljrh4w7Xc1M9l3FaKaRn5CjZwwoR6YACBusEyTpFV9KcsUC/BpdDy9WTM11PdWxCLhdaUUpsDYsuznmScJ5StKM4R
# DATA tPEpKTGMa80h5CN/SY+jEz0GRE1kvdBTmYdppFql1Mfpfk3ZRSy3lyndqqFRp/+BMaQ8bUhBsQ54H1EqpvmwUE9UDsWsY1Hyfo6R
# DATA c+GRTn8G3WKtP6bMlZLHk4bcQCt4YAGgiqe2kKMKZxYFGZdQ6JOeG30sY1ZiRJhBxfQqc5YgXZcjd1QXLzmienVuLCY3pslYsQ24
# DATA riQTVpOD+lk6G2OExpZj6DlTXetEXav/n4aPBK4Aq5DtGUy+xkeqUPXgEh6GR5lFJQOQxB6+au9hxI5MHTcGu4aWKcYgYnvI4boV
# DATA T9clm9+Pt32SUKa1MRiGXOdo3qAT/g48KJ5l22tVQKZB5fUChYbKol0UJSxsjbnkWEou7FIXHhuyjRKU0wkQGToNf9ITjExQTrNu
# DATA GNAZZq3MmGpMtdOmnMoG6nMGyRF7fecha6IM9uwLnGWjjjNQnYG6jYHqzNHnxxxdaWZec2Fle4F/EWE2yNmp0mLo72mfByTYKspC
# DATA zR5hvR6Fwrqu8stPl5roaUAHayuH4OZ4i8ztl6mDnm+p+jhabpNXszy3yUsdNQsH/G1Ze1k8Jiatv5PALSVvPBp1dHSU+tLt9xdO
# DATA mbEHn2yeFULe1rP8hdM1BwHTG2m0Vvarymbsa+Vpzh9tjLHBtly8WVllWh6YeR2zsWVLGgYnDfawR/V0wWC+8gZm3hy1HHxz+Ir5
# DATA uvDqLEbNX9TblkqxQOw6lfAxUi8uUEQmEZkuYZusbgX4mGvvOP0qTUETgPvV2w+GAvym3DQ0ZG5urOUbKiLyQX7WwjLgoL6Po2Q8
# DATA oBb6Aa97IC+y+QermSniosgk53TC84bjNETF1aA3Yy3OI6U5yqr0dHTV5M8Y+5g96PJUzDSZYWAnhMw4GUuCWYrqqlRpr4nYvQkZ
# DATA kZ3p+ojd5fUGL4XFf6Sjpy7KTJotcC9EVeI8Qk4eTlg1Ozkc0ZSNfoqHkEPXlXVpbO7KZG8xNs+hSLHjJjsr/qxW/HyVc35m52c+
# DATA twG/crpweX5mwxOf53EYrNq1xHxdBX9Zr/zSD68/Hsu+HV4FJ1MmSmap9rWewjPOgjH9nnXJAHybpwGY/Y2Bxsbo/4C7QUQsDzDW
# DATA N2SMZTNNmOcKq1V2/KYc96sZxGodXqZ5/HH1vSh1NtvYb7+GUbyYMl5LN6nDN0ZMKMN858341VMR01Yw+TzQF008a6cVS7AFZ5pX
# DATA /RX0j6IqF7AnhNorZcL6SJvHLey0vpLxpk+LbnXT2PJGjqwDG1LHQH3HXByxO8dGjU+7ec64fDexu+OlZDHpZRo7qhswqV/XqGTu
# DATA ICYRr1loz/TTC6g2awXSAQ/C2YjmQ1gQSKd5RrVJfxdwGja7eI3AogyhZ5+AzAyEtPQyJe8OLh/EZO/Yi2RsCUWPO2o1w5P1CHXU
# DATA oaeomdjgEQrA5ijFhjWedfCMTYwoXqtQhtIkjBW9CSzpcCw99Vx5Zg4U1Ttmm0hyGWu5RwySZ5GLnBW75NEcjmkJh4lX2OZBTMy0
# DATA 6iaR4KPUzM8DJ+oQlYwyg5GhnanC+5hR6HRO9rM2a7KA2bM07sDLEycWMvv4v518efynk38C1fr4Lye/Pf7u+KuT33lgZ9MPfzz+
# DATA 5uR3i/Tsfz7+/vivdN8/HH938ju6+/hP9PC/0b2/PvltwaNP39OTfzj+/uQ3oGgjaCFp/5r+/ub4G+Zof0GP/CvdApL2nz26C7zu
# DATA 31Kw31CwX+Hp499TtP7MT1IQv6e/vwOW++QLR9e+/hNC6sSSYVQEWU4QWZo7xX1Vh5opQHgDXgbm1fJ7aoQItU1bECQYO6fIjBsP
# DATA IsULU7Qr6v0mGmrPbLDMaF1L0b6Ph6gPihw6Ozffy7qHq4ZnWyVyecRsVatSa6bHF7hipvN3t6Mw665fpS9cGdsRjfUXicqmcJld
# DATA HeuRTG2tWJjUPaes7A0K7cJJ2Xf7CXTqQ0DMaUwdafuVMpjdToooyb0JldvCHnDx+ZLFQp3UQTS4hbj2eZsU2Xep7aUKU+kN9eaU
# DATA berfagsma01Pin19auQd9toN6+cc1jXeervR/Pnw3F7hSH6RA/lG4/hWw/iVjOJSE03Ss92+T7SpXAag2qRRtoeuSh533srjw+Vc
# DATA kJ2UlIZ9lsoIp31JQw8bIfuyZCurzzQ9D4VMO+kfTfvDrMCsvZChzg2FLMZQvAmR+r3EM9EV8K5mLnNsRoknrWY5nLfk3eEfWaA7
# DATA FTIxKzrLEpbqVRFQOk3GZG31FQV3GraRYXLATqyHLFUGkE351YlT0afQWdqBM8LxpR1f2vGlL5EvvdGQstF8ZUPD92ps97OY7hdg
# DATA uTuQtANJO5C0A0k7kLQDSTuQtANJO5C0A0k7kLQDSTuQtANJO5C0A0k7kLQDSTuQtANJO5C0A0k7kLQDSTuQtANJO5C0A0lfG5B0
# DATA rVINg+CMIOletVfuBU8RSNqsOG9Ej7bzAy7WIOjXy5WDarX8Fn3/5Xw+RkFrCd6q6fnNWj+o1Q+awFs18491/G6j688/NvRrgVeh
# DATA R6vlot/wKlX64FWbxVrNq9L/6bdGsenVqh7gWX6x2uRrFdweeNWWV/VxNy6XvZZXaxYrvv1W3gmZZ1tVu0FYLy9jWy2pGwHi0zjw
# DATA K/OAtna97bc7y0KpLcD4bEpaNY8MlnAtgFc9q77VPMk8CoNGeyGGlUr9/DGs+NUshkH1gmPYal1ADJv1LIaN+sXGsNqonD+GVW4S
# DATA l1TKNWok545hrVq5vFIO/Ob5YxiUg8sr5aDlX0AMG80LLuVtQHoyCGmQnoxnFkivVQv8aisP0pvH5vGVcB6k1+u2oiAD6dXDIGo0
# DATA DUiv02h3aY5uQHotso6rzUsH6fH2z+I6675UnePTfW49tMiiy7mE/GZ+1qMzgW0suGwp77HpcadY6Ub7u7mQ5wh9b0Y0rsdhQeI+
# DATA 7/yusutblrwZzje/fq9C5snapmtqJW2+sz+3aiUdwXh641HOcjeOBRwx0L5wbAwrbrkEVFvmgGY/nBWe8oIt4vlUbcqXBgrD8ko0
# DATA sLyyfDvUwitKiDXZrNYsn0xU3RjsEiarOOi0VkP3shIu2GWyZhaxWNtUcq1qpJzd6wuHpwKo9SunUVlBbTcfdRBABwF0EEAHAXQQ
# DATA QAcBdBBABwF0EEAHAXQQQAcBfM4ggKgLaqK4x9ZpIcShzwIkfCcFlmEr35L84NNhe1Jb4u7/tIcfi6gttzgQEY/YU8Ob+kpx+0W5
# DATA UCnUCnXqI+PefA+pbtvd1Y+bu2/x60xF3BkVYvDfRrrb21NPWL3e7q3R2lwCQE6PWFn81HtklHy8d/uxfoP0ZHRF2bmPVXdG/4Fe
# DATA Z88xxjg6trP7WS4nb/EhYG0rcobuzqVqtHebEsTHL2GM8rwdzY/PwSEJJTn5qTB/FDT3SgqCt8vmXH4a+uENdd4PHUVWK/do1GUJ
# DATA WTllTPVRGHj35dAxkjCmDpYxdyZhU7Z4gdz7oXr7rlj+y8vmlJRMk/39QS4lhZjaOWqRJIkD/QW+f2SKQAEVkz2uldr2TzvQeURy
# DATA dwv7uZ/epEkEVeyEhqyIMmbUOZJC49fQ28qv+M3yS9Vq+dZ+aZ/uhbH4c9xwh436HZxaKKgAZRs6Lu/qu6PH42QEwbZwcD8cjh8m
# DATA +WfL/uKzL5bKdUSIEjKiItrZR2D6i9wNJb14xCubuJM9UDvyKRnvLAuxQcUkBXhPMpMFEwF33MGHF31mNiY9r8lFyonXv/ykeYvr
# DATA 4p41kUFJF6plrMAJABJulITr2udqTsLK+BrBqKvDZ1ndv6Wqxue6DfAUeIrtRlyEd+7uHcYjmliV+FQ518vH01/9Sl08jNqP4qn9
# DATA k/QWd3enfRqnvdcnE67dciTdGqeRPs4iqQe/+hXmg3fuUoTCwzCm2R9nH/rpIcbJJZV5y1aUjK1GJP2jNJRbn/Ns384TKSOJc968
# DATA WDy+LqJHosAD6UM5xd2OvIimabptUr9jprJLujo+HxcPaFqX6/RQZOYxGfJ2rVhSoKoUlgSJNX56xARlPcdZ+4q0eglGfGrmUK3T
# DATA snFaNsu0bPIHrZ2ojRO12VTUZqUA+WWJ3byOdRceXaE2MYps2RYtfPPkBNSuQmVcTAG6/BAfvB0UR3pzGI9m0+g0HWv9rOmczAUj
# DATA uaxUw+cloWVviNKErqyTsNbHfCnafFwXivFH6LI4vxMWzqDS4QW0vqw0cXFSAHJ/PmPMepKVE+ZHNkt5yVryhqdAZb4znxHag5Nl
# DATA hbk1Szo/6M+pW69/l7/5u/x8NuPBylbvqmz+rkruXfxgdat3VTd/VzX3Ln6wttW7apu/q7YgtX472OpdwebvCnLv4gfrW72rvvm7
# DATA 6rl38YONrd7V2PxdjQX999tN8y6tr2La8Ep1dXv6+gyIqeuhQpAuWonIGm2o73skaCUcnaGpnHRgMkJi9gBsMk/Sh5BamuS6PAnB
# DATA L3jVghfwcNQARSsasZCqhx0EHLQAhYeGBGZFjAaq5f5TD/0rwwws2S/jbc9UpWiYwrxBK4JhEESYYjVurwe2gZT50y8m5KCtbuq0
# DATA furkZkrP5kxpWxDrE5cF5c1d2T6vy0B4WvKbF8zttMVLl8I6V+JkWUOQTx6alipcFMiMr8HKXgNx1KdELHBDeXMv2zmojSvxWur5
# DATA spzYodyhyTRUNKGSZAytO0qhNZywyBUco2QM4Wkyq8i+Yv4pr72IWOtYpvG8tQs6jJin866mAh5QBZUpN/KEngopHtA7DrATUahA
# DATA +2CTsfwkvZwZOdDl02Lo2+cizD7WjJzTjr1KyfQnYynlqqUzlpyxtMxYynVVzs383LuZVxpZT15TXdd8qs4hy0ofwQMwovt4M1Km
# DATA sT6eoGlCBniuke3PaH7MruZJpDSwF+S9qbkYBXBLGTxRU3yuQ3OO5ZzVsCiibu6jcVU3Yx6RqHSNvjKGzaTX88KDJO7y6ucoiVN2
# DATA iU+0prZ0Bxl4PEuYVnQreQ9oiPZ6FJqIqKe8TipHiTH4DiQuKe9fRCBHRgucepZZO6VGP5uK4cYycmB+dzURDjEuee8qnW1vGHcm
# DATA ybjPDhiFj4vCDrvl8TzlAHSr0X0t98Rn7p6QbY2RUoPXmfIgmooZkWbSz4MEG1mmoPnKBrxxyFBDq9vTAL2SdweZSUHH47ECbyMI
# DATA dsnd8rCwjauM3g7lLrvMPZyRQF88Qu5o9Lukm1PlHdLbeGV8TfLeC2HXCLd4PzGq87jK5haVBMxiKWCNnadSl0o+TYbJZJIcKn1v
# DATA qf68Sq6Lhqu+J5k4wr7OZNaBBgxj0MV3lR3izdImDHcDTaeiwsCnKMvr0vMGy/OzZwwLPAuAnAFZdDwFiWAtigWqFOETDFJTHsL6
# DATA ZDLYhiW1SUwa2NRLxTSk23s4oY6mYMZBqQ7AIQomAC96FDF8HjWPsnEohcTkabIs91GVByDRU2RmIwzMWFNKxul8IsWeOo0U9KrU
# DATA c165QnwkRyUXZvMeYUSbB5vcRlqr1y1qxzGGuZVe5XVO5PxCiSmFNZmX+ZX5led8rS+vpV+kWZnGd7Gv4eUSaTQZC0uYBdyILvZt
# DATA vGByn0vWVNYpOh2rE0ZLudi38tIJ9n2vbpj5F96cDc7pi392Zz8Z4pLe1k2SSWrzLf/l+PuTvwOQ8uSfmDv5ayZcfnHyu+P/DqLk
# DATA 8TfHXy8CLv+FCZbAU37hHX+Lfxhm+e3xNyd/5zH68ouTf6A/XwrhUgVML2Ks5XcU+NfHf9X0SgZj0m3fgnL59ck/0m9/dgjL6z9v
# DATA eyAzrUkCI4lNYSwaJbP9/pQZOSIzrYbXQTyFuoacIjYTsdlI2y5kSmHUCxneKgM+WzCpzNyAQYFZGPIZ1LX8yge844L6wnjgfUIW
# DATA IxtRjmSZzeF0L3DVGMulBXN5QEuul6k1f9TVVJBH+ZtRWc2t91TNxfB2kTRLMlZZSEGtYcpeE2oSY0ey3KC0LhxkeUdtrRpQ8zgq
# DATA HoaDRxmpicxq8HaA/1HJgq3bCXHciEbZCeTZFF4n7GKEMNCoURSRkY8FeKqXRzw3UBQknJ8fL5AsT6l5q82SZc3pSREtT0mE41m6
# DATA Mf48Y7yGWZ51aH8uXLNXNqxfzqi+0aC+zZh+BUO61MslOWAG9CfYfi6DcLkkqR7NQ+kTs+dCtUwqyUUsC7zOGSLb4w7GWaSYk7ss
# DATA yrzxWT08SQQUKH1TG+vmHN+Q4zbKofY2gVvmHN2IkkqG0f5kdze2+nmHNMfGGrAoH6RCBfR+lmYmlIz8ZLlhl3ePYhbDEBA0YTzi
# DATA tSVDu4S1E8sLlGcYhcYLWXcsNKTyrXYjGiOHMZkNh/2IYxF6bJrwBrte5GiXjnbpaJeXSLvcZIjZaEqzkU181eb9Waz7cxv3Dnnp
# DATA kJcOeemQlw556ZCXDnnpkJcOeemQlw556ZCXDnnpkJcOeemQlw556ZCXDnnpkJcOeemQlw556ZCXDnnpkJcOeemQl9cGeVmp1cKg
# DATA flbkZTNqtXtPEfJyycrztvDLWsWr1ese5ZvnV8sDvxx4fqP8Tq3R9BrNQaVZ8arNOa4l3dtexGEO/VbVq1BGB36xSX+3vFa9WAuK
# DATA vl+sUPjBL9+t+RR2MxjUq0W/3PCaDc+vNIoB3VIrVun1rWIlKFYbc2USRI12d5EPWKVoNz71g3IxKHuVpu+Vp7Vq0ysfNJpv1ar5
# DATA MOqdZrdRWQyjWfOCWvnTYqXcKDYpUpVa0ae8oBgFiGmx2TiFrGkit8DR85vyuk48wWypw8Vf50h4HS5aX2ruRECFufh2g2atVjsD
# DATA LY/rr6blSVOwaHntehBV/Q1oefVulKPlRY1u0GpntLygV4dtbWh51XatWcloec1GzfejS6flcbUvrjcM2Ls/55umosLZy8+tALRt
# DATA kGOnSaIXcW4qXxf9f/hDLfzWaWsIy42dVfA3K5anU/hsyJ48uB1kr7YI2cuC2QKypx2QK/PIzmmVoQpjp+qf7TGqsJ3GxoAZxFZs
# DATA I9Bjt1rgKq9m32X5WrCzao05cUpOGKKdg885+JyDzzn4nIPPOficg885+JyDzzn4nIPPOfjccwSf47ThNEJR2zyUxlfWDWiMIJIc
# DATA Yrmhpf2pZ+hj6A0Ge7d3Bgt8J5XiXd2RvULBPP5IpjW/8PBh98VBvpJxzd8tfZLEIwrgQ/oPfKhbxrz88IY+dp7FpTR9jHz98MZr
# DATA CyfSVQAv4rMmRd01OxR0qBr8pNlKTiHcHaxec7DaHah+Tg5Ub6sX/mQPWrNfMnOlLeKIBjktzP0k6eJsscd+QnPMlkkSCGSNzvaT
# DATA Pp/9NJxR5L8vWKt92UHyi1ZtX34uf6l++wbH5DM/rdEPj0SgDqWtZSdV5TAaMw8jikKaDCMIwfDRWqlqfAJeud+YyCK6gfnz5dnJ
# DATA 8QJkkMnWzBo7zxmhZwoPcNLrwTGtDzSL7iECl6rGr5g/fL6NiPhCNZEDuWFmnTwZsZoncZrVPO8MKmdQLVGjyyqUE6xxgjVntaNW
# DATA 2muXI2TDfbpuBmRJiXYFa2D0k2myPwnHfUtU/Inppl0AwJLG5deUDI01em2pWSzGAAK5QMFiNfbrwXwYjjlzrDF/mfLthagWf8Dy
# DATA 3tI3Um2EQgp6vksQLn4Dtjq/aORFjykfvXR04fLBLFr89iidDcKpqJcfqeQdIqFj6sR7HvV3g8FlyBbPWFNpqrkzM9YAn2sNF/ve
# DATA QJSnIfHd9USEXo9zNPxd7LuY/ngvmqQsxYSVKubbiywMs42KYUwG/GxMDTK6YDXqRtaJzlnQVJwheLDCABGD+4IloudYk9m0TILM
# DATA OybpIa0V5A2PjPkhvY3BUWYASFtR3SwHZYrymBzY9Uc1oaNMfUoGNDlxlK6QluoAsKh1pSxdKqgCsbiU9wAC39HIY/DKqEMFpeWn
# DATA eop6QHlfMApZieqdtaQpFp6OtFYSz4gms3YbIvlcLswkRjVJBowvlnFANI4mMwh5eTrTjI6Xcm9G8gKz2B0q3dTNUI/PzvTDMijc
# DATA BMRNQBYmIHkL001B3BQkPwVZObF40lqaitfBTIt+OGbYcIgZhi2OnUZKd09LQc6JRTJqR6tDKvRRJJMZS+dxagtAYqwcHIKfNBNc
# DATA yLzEo7TYGTVl6ruoFA6iJUqPm6ptcmrHt9/gpc0s3u2jbHbE3OX2LB50jRafigw7GhfdxurwqAWg1+htWe1nYBU+KQtLWUD6xwye
# DATA ba6wikCfWTHcs8nirOxeoaHbSkoeAq7ea7YQwCpVn1+WjRHq5dYdpme1n3o54R42M/ywBo8xlpqNuo9ty0Q5cudvpwmqOszwJn9a
# DATA fWdnEA/bHFF8WH0fdcwJNmXRna/Lx+zem5K223OYcm1rymq8bWpiRFljaOZKF5uBpdmrM9KZ5RxOumZ6ypsfZKKq8jGfD3NgLt5J
# DATA bboD2VkgE9sZ317zHg1NMubjbTIVypHV2/djZjV1I4YJUWutipdgmKTTwZGCX+InWIlGip3XaoTXFY+mMgRGIoeJXZJpP1F6oqFA
# DATA z7V4LAPFR0ZqllouT4u1e1tJYXqwzJR1qA5qXW0G1rfIwA9oTjxg33086dB0MctCzFGpYwCKy+7o1CwHnhLqFj5RW3SoJ7vLqwRs
# DATA G/PeSpjtw6SNR6j3i6ROU1E8SmXRTFHAuCwuIrusVrJlfrXW5pdpcpJh70Pyk9rFfmSyCt4EviefRwbBJRlZ8j6gMbPgsUpeTEbY
# DATA kfI/KYgYdedCiZPdKuIO05x5GjYY4xZ1LyKrTMezZUY11maU6sUkm96CH0fM+Xhk1Sp+NVWIQ4plyo6YcDJQq6faNwMnArbBhdCq
# DATA lZUunmbjZ3j/9o8yf2GEJUDsyRdyLoBj3OdxO4SkLqMr+KYn2iaDLdrkOwDRoU+jdlekRBcFcmVqm32ZmptQ61RGWitvUZgeYXFP
# DATA E+HoEbL5RXqY81NskRQYL2tG/iQrmF/ZvIa9k1AR0xg5iI7YTZDVsQH9klk4yrsrDj+a3VITZE9cZqwhQ6iHZ4eVXkRVi6JibUEd
# DATA GCdyElVHyVoRFxRohJO4szTf8gOx7K2zB2JzRbLh9nuJ3gWnlafZBFO70+AUUSWpKNE6v0unMcSeFQdExhIbR1OgeW2U2P8lIDHv
# DATA +E/HX3mM9QL9668n/+X4q+O/Hn+ziBH7f46/Pv62ePwXAMBOfgMA2b8BF3bya7r+x+Pv6O/f09/fH//h+Hvv5EsJHUF/A+jYV8d/
# DATA Ofnt8bcnX9K/v8ObwCKjN1MYX1EIX2kw2V+Pv3I0saeAAj2SlR/s4+kolfqMAj2OkjHzGxmwzkM7tT0xELsJlM/Z24iBxnJJKzFc
# DATA vgt9dCaszm+gHiQWCXl2Hq+lir0Jc4nZ7aMjhxOzfSiqI7hqmli+QC4XIxaPrDXc13Ut1b8sssRGUxwCNH0svspIF00ukicWTgVR
# DATA 0A9TGk5hwZKlm/R6Die2aaldOFPsbjjoYNUxkgWwowxQHQ55pz0vgQx4ncTrYSrhMReO5f7MKgdIusNhxJNfjCW8jhj/MmL6hteN
# DATA o+kSjNiplW61dZJrS0+OIXZqChxHzI3uFzG6a57Y1oP6c7EoclUD+gWP5xsvhmw1ml/RYC410s6DbLvVk286l4ESs9MqjmG1g6Of
# DATA 0HNYfMgnFCkwsdSFhUWiNUl/Gwz2wTgVqhInbRqmj9ReFUQgHuHkGI7xqSzZDCUGgJEM1QfgdSlYUzcjO0m1kWG9o20CwKcSbLSD
# DATA TYC1rZgMhCV2wQy6C/F0mT2grAEGH8EOwOpV+ogCM/GI4Rzn2kT1a4Bd2thDNptOYimzZNSJJqPUccQcR8xxxC6ZI7bRSLPhCYwN
# DATA jeMrM/LP5nu8ABPf0cQcTczRxBxNzNHEHE3M0cQcTczRxBxNzNHEHE3M0cQcTczRxBxNzNHEHE3M0cQcTczRxBxNzNHEHE3M0cQc
# DATA TczRxBxN7PrQxDpBZZF0tSlNrNerRc2niCZmLztvixHzg6pXbTU+LVbLRZ/yp1Et+kF9UKwBq+V/6vvVYuD5tYrnlyteo1JseLgL
# DATA d/hNYMDyWdfttVqN3gJhDICvWrnlVegdtYZXaxVbdKHiNesIMvACYLw8H2G38LpqKx9sUG92m70lYK5q2QJzVVqBAXP55Xx9aNca
# DATA tWhJAEHNCqBqkb2ai1WitowMVmls+7yVL9Vqw6tSPlQCr1mkv3x/WKn5lEceMrfMWbw6IXYp0p21IOgHjeYc6cw8sEA6q5+BU8Yt
# DATA w3DKuJFZnDKqR41GuAGnLOxVc5yyXqXb6NQtTlmr3mtknLJus1Nr1zJOWaVZr9Ybl84pG0fTUyllGF/0fRtgvixHWZXdZKUmL49h
# DATA SNtdJIGZkDXmLDfTrQU/8QL6UwnY6ZhDc0mOSggqwps51VSqjGOtYqa7c2+v1NgXyG68OdtGPE9rEF46XYVc/NYM4bnbtAvMIbsc
# DATA ssshuxyyyyG7HLLLIbscssshuxyyyyG7HLLrOUN2KYvD4nB1w6N0791w2i/1BglNbGD2fXgDh7Eo9T+FSXNTXePzUbgoX2maBUOV
# DATA Wg1bnx/euDOmCd5juCijwRHlxosI+kXKld5M5ML4eFjP0rlSZ614FQmkLCC19GGuUB3OggYZgpRjNyEf0sYBFXMGS/T+HGXLHTve
# DATA 9tixO278rB43Pgte6xocQ2b3nfZ3radsiYCViffSo8pL+FrX5fDyU3WG7zKAW/nj1hdM2pqrDGdFbFmO1OwQucrpDAsCeUYRkFeq
# DATA K5xd/ertN3iCz7pyWoeOqw+EQkdKb04OwprqcxjSE+3kEKedo/3ZAPJ9WnZuCDnRpAc1/O5swhU0nAy19L06E8/v1hG4Q7Z1TMYv
# DATA b5vVUdCUMMqeHhZJ26zFOYWfyOPNKWKZYKl1wGmDnh23BZyobEd4cZdsstmkbYQnn5OjnlYYzq5ydtUasTa7cjldF6frsq1BtQa3
# DATA dTl6L387Sg7R/YviQDvcF401SG6ogc2/ejmxC6Br8QqE2gGir+W04XmiT1d/NoLeQqRkWIxbzNt5tL87RwIa8TpQBtpRQZhuSn/P
# DATA 4ZAo0dQlQ09mGLO8bbmEPpt6FtmSI8YR9nJmP66Qsxc/BIA+tmDLGFtcabDfOTW++vmsX9UXMghXs7wsznaMsV3HjvKaCLOnhClN
# DATA cFdnOjbIqFPiqh41UdXfc7iwtfH018RyjqCk1pfQWpXTRdTIuapblCRUqtsvy15TFU+1xmhr+WaXpHeJDyQFNP4qZutNCeJ8FCiL
# DATA 2WS1b1v4SOnTK8RLiGZv9AFfh+vJbsDcoFkrJXoci4oLD3focbQL6tMZ9ULQKk9n+/sRe6ABjOCVCdVBJBNgLABVYlVpjMIc6AiA
# DATA ioGmcQkDjX3jqt1BQIVM+Rn746looAcDheBw3zBioUAF4zSVkbwb91g6ZSr6Q6zs7KmtvJGJj8jRQ5qIo7FEnSiTJGJZZXgaERkv
# DATA HFOdwwC3KdvpGTF2cyOYM3edubvS3F0wbZzF6yze1SbsNVE4vMvqe9As7mGQiUcsY7ac76T5spkU4CQaxozoKKxS3XtDmIILww0L
# DATA m+3P4i5whtnASKFRe+3OACDk4W3eBM5DExYEDs19NK4bpqn2PfFQ/zPmBGA8myQ0dIRTPeayHT6kBj6DCaXsgHB/Eml85eKQqfQP
# DATA KaQuDdUmOXBVLQycLA0IcRn2HEWsCeeFU1RoivAtm9quyZDRY94ehXfEgBpQrq+YEYjEW3LA+5sUg1Pzc8ea4YWNnAIKeRxNOjH2
# DATA O+YgqJLhXDAs2mcJFSovWcl7E5wt7kbZm8bQrj5sLr6LASYgVsJd90405X6WkwHTJpzO+dtwcM1E1uPDDWCfrEvjHS1Hafp7ncgP
# DATA MGvT7B3V90NlsiCaexpMhEew/kgFPUgLTMdIDbVTG11iJr2HwNBTHsEEUxsteWSZ8JDUhqUddeNOKCWo8JnIyoWabmHOosc05g2O
# DATA 1qXyPT5SbMwvxpfodN7hnZ7qkMhsUoAnmRXGh7r4efqoSDkx4CfKfB1BiU+Jf1qMNE5SXqmy5D2IokdMCYFblnkeyEu+VVULrViZ
# DATA 48uw/1S4IVBbhINYO4rDlCe14f4oSeN0gczBhthpOt8PE+qYOD+zLohbzdakaPZp6zHoQjjRlptbNQa4t9mJfQlk6HdRffU+GGqu
# DATA Iaqu6L/racolUKLv5pzlaLNU3kKXvQRS9DvxlGdlE+q2IAQpUEjFrOGeUwQmLwEWfW8g70QHyanNGhdPs7qXAIq+Qx2QbvHopbpG
# DATA X5eLFN6iSfeC2cnP+vzN4uLQU9PUxuL8V0Bwjr87/urkN8ffnfzT8dfeyRdA1NDXr+nyNye/WyTj/Aujbv6VoTb5u4//zJQcj376
# DATA 9fHvj78++UcVyv8MLg5d+/7k7/AEvep39Mtf6YV/9k7+PkfasWA6Do3zFJCFGcxmtGuFkQXPL5AeBdmGKlzgHndbh4ByHyqLaj9i
# DATA xeBHcDgLTniqWYkMGeVBFAzB/cF6As47Udjjtzj8TW6Oye39quk3VmFcHvpGkpZ1i1x3ejwPm78VI4e5kad6k/7RtD+8SNwNb7Kl
# DATA aU8fNb7LMwIg93grJm532JtTS+zCeTeY5CZtzDG5nmmPNXaKqOkw9y+DcDJUS1PZ5DNOxRW9sIda9NPZtpW5BJUW9WKY1pHpAgf3
# DATA Av5mff1bbXxk7ehJYW/Wx9wRb9ygvcWgrcE2243Vz4cv+GrG6YscpjcapTcfpC9/jJbqZxJtBuSrawuXQaox6RFCcjqfEL3/ItvE
# DATA wPZEPxlqGIxVJjLTpQENg13Y5YQyBd0QKVLFWO4ks4mwKbLxVSdcjrLTS5BXHPxm3Bo1xc+NwaFxruvR24zbKd3YnQ0ivSWSl7Dg
# DATA VfTScdSJo7Rg4p+xi5WjdRCL6zWizjbsRdOjnCtQpYNxuoyJZhRwRxKVT5AD1DhAjQPUXDyg5vSBY6M5xyb269XY32cxv89rfTsY
# DATA jYPROBiNg9E4GI2D0TgYjYPROBiNg9E4GI2D0TgYjYPROBiNg9E4GI2D0TgYjYPROBiNg9E4GI2D0TgYjYPROBiNg9FcHxhNtRZV
# DATA u2eF0fi94KmC0Zjl5m1JNNVK06vWyn3Gz1Rqnl+rvlUNKvns6PSa5WCRf1KjBFRrjZ/7leo8/6QWdGrNZfwTLqV8MNVWy6vUKv/R
# DATA b1W8SqVMfxpey//UD5pe0/MbFc8PfHpX1au0qp9W/HrRr1IZgphTK/p1uqVI3+imGt3k0wO1/1hp0aMVr0ohVJuf+vAi17wa3VOt
# DATA 59JVi5qtenkRECMRKpIJX/T95tCvUb7gRfUy8Dxzae20uq2wsyytCj1DpRiT+aHYNbVykLFraq2yVYFr8uVoSW3udqJ6p3cGdgxX
# DATA ZMOO4TZhsWNqlUYYVE9lx7R73V49x46h+DQ7bYsdU623OCBhx1An0Qojix0TBO1q7dLZMQNqBafCY+A0+jy71VBeLI6LSt2iY4+d
# DATA exX6t/kT29xusPmQBXk6ksbmzfBmO9lbvCwWxnVVWrJ+ShaWh6VKry5/cqF5yqIxQBkeRU3vnyPXSBHPpZjChGXkBfLHuEYl2U0Y
# DATA V7Y/x7fWeFQQDcown/6of7WFydYrD4graTUblGU+6/Jz7KUZsTIgB7VxUBsHtXFQGwe1cVAbB7VxUBsHtXFQGwe1cVCb5wxqow1C
# DATA Le1zY/eVdaMZw290r8+nLtRjBfSBS7tWT6XMqlR7t2Pde+2xSbx7C+38wxt3MzUvHFax5FxGlMNK0wXT1zyzxpx8cOeG3blh6+SL
# DATA Oz3sTg+fdnp4pdbkpZwqfhU1F0pzWeDmZPET1Z+4AL10aM3hzYdR9IhPOEqbPaPWXDa2XJzaXBQNlCp3W1ZJKEO0+qBydF+C7Jw+
# DATA b6zAbWMq1e4E2nMezZGiwdElaM69PcKh5qn0sKlSyoa93MsEqi9BfO4hu75UGskEUb051QkaO4pQv+5egu7cfTlKDB8gmXIqyQYu
# DATA cCnlytpz7+GsdWgE6NDyZISDyULmJfZCzSbRBavPKQ+MkY7PNBlzygDZ4VadEHNqljIMXcA014NYEvWZKLxIwENCde6wPvdGpUxd
# DATA szs50hmdoRrCwSG4hcOIJeRxCxaqyNAYDEreO3HPNIcCcA+DxbaoVFRHiMrE69OPkwgLVoMjeZK7l8MwlehoopBSq+U6KCrvaGzw
# DATA 5op2NU0qsMR+oAKg1kHRlPrSh29wok7EQyeTHu3RkLJKMkDnij7uT93kCCffeZsBjScsBUAj9bzEz9xIdT/CcUB1ilsmrXKHjDun
# DATA y8Y/5SePHXLS2e+Z/e4s9mfOYt8WKfkEdYB4Md8sRK/nSL4Rs/y5gqNA9Hzk8V7eNRDJK5YPuvZyGpfBh8xEji4aDmnLQZ2VDGlt
# DATA UtDTpvs4VmWqg0z8WDhFCU9V5goSuxqkFNXuRhAbX53Iw6ABYAudhjbe8QazYTxKZjRFNDbRiCp5AhGbcTQYQNodY2hfKa6T/TUq
# DATA ee+3RW6fDBNsuoaWUp9MUoU5YJ6NfrsdjTdhoPFdnBgdi/dgF1EQFDuqvFRrLLOLTT4+PxLxNoSjFFrqYcoS6tJCtMbzEBLWk3Xv
# DATA Zze0l3v3m9KCUjIvU16KLnnvJulU238iLsTsHx3rW8ggaV9gL0H5hvpr2AYQtqduhKo6y4bMx+RZF4mxegZnqzlbzR4ZnLP1+XW2
# DATA rmZOPkkJx3d5sVLXZyXAxkevLSglpPUYjnAA7TZpP5nzpsBuBAZMshNNOw5L3r1MDBCncESlzaB9uAzZaRBa+oHs02TfQS/ueClN
# DATA 9zvGs9LmrWSZZqBoLm6oAckpFsdH1vhlrQ8xGYWTieYJ8eESvAdenyVGojrjuEi7VOvcqKT8SfnJlCdL/5gBEc0VznFgRyIOR55W
# DATA 7qdkMLBSsJQAaRbPuZrI55dlS4B6uXWH6Sjtp15OuMPM3HdYfcaIORjopdEY/tBEWXPzt5PdwK0qOVx9zz6bPYzM4k+r72yzncYa
# DATA 2ROxUvSdNyVVWT7IeKy9hbICbfv5MDSscRWutRktz2c46RonPC/4izte5aCVA3MgKd4ZbFq/LKVzFZrMOCfumATMx1jycswG212I
# DATA OMYTCJmi3mdmK+y1otLkLIjEaBEzM61BSsPYMOlG7Mefwp6F4actOEEp2c5EOCCNVGfEQkPayJ56v6QBt2T7Vzf0pXpmmxxbGvmk
# DATA mKzREmYAvGK5mxsRPWM5Xedt2a2KJ6t8W5bQg9UlpKuxFNKDMftg8yVEzZg7EvG4A/sCrcw+2T/iBg09qevK6rfYgWYNBM/LKohI
# DATA rSZQH8WUA6WLHYzKSjl/2dgpuP4Fc2/TgrkXTgYsKhsOhrpgHiQ9hrGOaFRjzdRDTPJoBN3Pz81K3p2DJMbMmPLeuPULtuubS2VM
# DATA /QsmZ101S8T08NzlYUf8ysoj63u3LI+/WV0euheX8vgbMlgWOrJZpzMbsJosFgHVSULVOPRkVbH0qJfilQScx6Yho+S9Ra3rqEBF
# DATA SGZIEg9E5XjIvVgyHIr8MxkXQ2GJ0U8xctCsF5+/oLIUXf9iur9pMd2ftdvz/dmrLGKterNo9ElylPVgWoyr5H0Q03S3O6OOfl+W
# DATA oox8sl4Vyiw8MLUprzrhTOh45y4LO9rXvxN7Y9NO7NV40uUdAyM4gKhxjKzG0xfF6/5sGHeLWChkiXFVHjzqpGzYQ1poCsv8g1Bz
# DATA qbN1fpu3hxI2vR2FRMaT2jYBLWS4h85dTosJOlNp5e0/2cZo23/miuT97fcSveFQa3CLyS8WNy/9M9QypBkLskOXslo4vRwm2lPt
# DATA 8cpYaGk/iXIotP/j+F9Pvjz+/clvwSoDxow+//r46+M/Hn9Hf/+e8Wh/9hh29s3xX05+uwhG+6+MUfvq+C/07B88+osDPP6mQCEe
# DATA /4m+MfqM/vf98dfmJTZJjW766/HX+KQ4an8EFQ3vl/d+f/xvJ//kqGhPAZTbbHPgLa/J9FBjVw2ZG+LFQl4t8MyIt1lFMPE0CwDQ
# DATA ULgTWEaGOgCBM6ADHYNuoIiuVI8nU94zhud6soRlnALwdKwlp0FZHk1B7HyHT7N9fdxFXDU9bb5ALg+hRqNFOEj2M8QX7zDkl89z
# DATA uG/24qybfiOeWviOi2OowZRW5zZQQxMZwTkbHD7t9NK6cH7au4IB99pkXGBHF837+zTumOllQRtZaYLDUMhIGLJIJro7tacV8xtF
# DATA Gn8MlZQo65xY56tANpUsR04i9iwyYVYfExhSEQleA4PVdIGttr5erjZi5lrZkwKsrY++A6y58f+Cx38NYTvDsP9cLO9dzZB/4SP+
# DATA RgP+FuP95Q/3UhHzSTej/PVqPpfBbcsnnAdJzhADHTOpbh8hpIKcYZzM5FUS16kAndJhiIUvs/TmSb/UjlK4tKIJliY50TRQZ8cW
# DATA VPS6cc+w3SjZR54imWzIbJsoc4231eDIChkU7JeIOo8wNik0Gdcx4V7xqWHeCSS0uTjlPVTpVGhcvDQbpVMxFZAvmeVwS1HMQM+a
# DATA ziiEYTia9fB5YhsJyvMKPwHbNJOjYjJyyDaHbHPItktEtm0wumw00dnEJL5Cu/4sZv15rXoHbnPgNgduc+A2B25z4DYHbnPgNgdu
# DATA c+A2B25z4DYHbnPgNgduc+A2B25z4DYHbnPgNgduc+A2B25z4DYHbnPgNgduc+C2awNu84Nqp1o+K7gt6NWj3lMEbsuvOW9LbyNb
# DATA 1avWmp/Wg2K17jWrRb9aGdA/lYrXDDy/TL9UPb9Cn+rFSnVQb3lB3WuVvUrj02qNrnrVwKtV3vL91qfFZrHa8Cp+MZjL0qjVq3Tb
# DATA c9Azv1GrV2vLoGetxZKrlL1aOegHjcpBtf4Wfc2/wISVp7BVKAWVeuA1/KLfHBZrDa/W9Brlot+gLzWvVvfqTfqyccT86kLMAh+Q
# DATA uManxSoVahF5UX+XAkBsB1W6kKPF8U7O/MuiXqO+AnOnKnAnnvAJu8dS6SsZ+s1vMEiOVQ3q+RZggqUAYNh48nQZWevJw81mvtr3
# DATA evxd978sh8rir9Um1RsKY0tsHDcjjY2TFmlh46KgWQuCPDaObqpV6jls3BxITrBxrW4rw8bVOvUgaGTYuG6n0+5l2LhWt9oqR5eO
# DATA jUP7Ox0bV9VGgZgE+pkV/Dgkc86/GPzEq9GfKv2pBz+xg5jjxb09pKnEtICtwIiv9x4rdtBXO+b2NCkol2/NO/PE3VNoHhwWeJVs
# DATA xYqYigbgVePPNl0qKNWsvPCqk3wwnt5PkTNIzHwJu6q1i097OfNMO5VJFfrjB9rkZ19RPCULq5MD2WkfNvXLlQX8XHk1X87kfsHO
# DATA gTWmyCkJZCvBceQcR85x5BxHznHkHEfOceQcR85x5BxHznHkHEfuOePIKYsj3wHEIwp/D/behzekzVHCX5TvUIThbGAT88MbD8MJ
# DATA VGj5EU9uRvN6kS9QtXgDm+l2/N0XKTc6w9KH9N/ojnVK/PWf5Y/h8cPvhtN+iWfoOxzOT/1SgBCy431LDo1nyreQ4jLdvkbNZcdW
# DATA 3CFqd4h6k0PU9tEmd5banaVeo5f8ZM9Yy9Hggj7ru+Sk9X1zLlDqSCGvrGYO9cqBVSXIwmeJYUcfKh1mOckbscp+dnhyHB5hMi2H
# DATA J6G1MrJOTm6sgfyGqB63hRHVBYEKrw5Nh46OwOkeb6J73AnTWahk0/Bp9Z3oUilrcesH8nH1vdTBdpOEM/p9+fg0KCBnebGlCOLd
# DATA 1SKIOldFBJGMsslRFzpE4eggTDMFRJycpOYFBfFOwm6T2XiMc8/YaIDDaN5EZCFT4DnkMDt7waipRSWPWnWMo8NzOjo8HnYnRwUv
# DATA CtMjbijn1z2cS8OVSVRa9e/iFENNTVY61bAdJjOYkVnZdGZpn2puxCK5OIMuR6hDkatmMyczImBVwi4RDAMKqg/uHbqITJla6Tnw
# DATA 8fAZ6gf8pW3NPDmXOnWWgKegYD7YuGDuU1Uvwq1yBA1wSzmUDzYXqETGEbcebja6gTBIBgVH/REajtYNxTlCKFZBMTwas22IDLfU
# DATA NERwAGtbMr7Fg34yY+nR8+u75pJyZaV05s7tnU07t3dj7JyBhsdsYikj0wSF5nzYFThNxrrp9OLJEOKks7GnCiaZsAQb/yrqJYeU
# DATA qEnSlu5uEuEr64bNRn0yqqBuYMt4nKdIcjG/shKxBskti+Th6iIxw62UycNJGA9ELyUks8YUCn2fwjiB/ZZIDndp2gMjD1XT0DAn
# DATA oWoOSrMaMGGtNJMpSWRibyLCMjgStbdzF0w++te/rTzYtK18IHNSmqDGY6rCpmBQu2E509RdtgjBsOZhnKejUPUYpzzeY5oPHi02
# DATA 5ipkViqa4UokfMqi1ihdeE7PXRRzMX5+tY6fBTkR/bjzbjnv1ibeLbuKOe+W825t7MVa6QS7HO8WC28ZAF7o7SeJiOJp39a11a9d
# DATA 5/vCkQbP9oAtOLWEbooNI2ofsr6W8zap5RlGM42w/54nqmqhdKcz3FVuL90wZVKKUpRQzfOmK8uuGNdPhXfXTtBzoxcbxmwgVXhb
# DATA 9TDkLa96I2805q3XJX+1g4xXkFDLE1WuY6NalveTqRtNzPSDC64pXxF6Yfd0X/J8rzNc7cfySwE7ECiwOJrQ3aUgd/+CL0tZWMZR
# DATA KJtuKIjXtXzhXC9rmUkoP4oCHy7SqZLdV7bpkl2SJh6LeTam8XAqG9JvShDnNIDESMFgZLU3W83y4UTcr0KMRT+woBI9YL3GkfbS
# DATA FmTGwDYce0XC/TCWXVfYEi8YKZo9lDwDucvqacnjQivw4GcBWVi8MgsSepWpto7xOlhT43gkGCuESRaxkSDEgiIrqOHQGCQd20fS
# DATA PEWYL4QCpb2KmM72wa/lnQLZGqaato60BCXrVWaykzO2UI88s11A74kbsw2j8bLI6mfe8MyGGmd6OtNzE9PT2ZrPrq250jq8hmrV
# DATA fKLDnC5YNMMGlhn6JsxOjhUo5JNIlglTbYVmD7HsEne+10/d+vpLvvLfck7n9svUg843LH0sEOGaI1xNOeFnnVmUC+GAv82LcM8f
# DATA 15Nm2kkwWZB3HY06Yn4b/avb7y+c9uMdfFSIC+Lm1lP8hdOygbB4dmxF22NzcPDD8IinL9BzNobZXV6yk8nRyCwKwp+4TyGNj2R5
# DATA UeZOoBGOwwOeu5S8+7ycNdUWlLpH2WeolXAZizOODZ75ta4Q6+FkpWlax0aVYL4yvf54PECoafwYW9dlGVKq95XDPa7ceMowZVSh
# DATA DqLB/oy6CxtW9i8nX578hrFkIIh9w5//AnQZY8P+AKIYfjn5cpFS9r+aH399/O3xN0CR/Rtf+MPJl8d/waWCd/yn468YRfYbfMcN
# DATA /LqTf6A/AJH9nl4HkNk39PNXjDL7lgL4Dr+dfEHBfAtY2ckXHoXxFV34B1wEGs2xy54K6xBp46kX/CEsV65r70sgkoaTR1jlC0dR
# DATA AW4PmpVOeO44DmX6g0GGZqg4Ks1rSNDL8GYjDoy1yWfxgNmo1KJD3s1JE8twKpDUCFv1qTNbSy0TmHQkA6WDltm2otVhXDW6bK5U
# DATA Lo9c1o3lHGZq7nxNXeGKukAvw7hn7qRKJzVxcsHwMp7nxylvQEBz4J1hOqqOYLZZqV04xUx3Nr2YnwsH4lRKO/2oO5NtIgNhx0Py
# DATA g0HO3It5rPbq+UFxGI9ga4cDqtzYR3JLe3oZnSFW2CSigAWkEI/QBYsZqCwjaZMDg2/etGquNnHyTe1J4cvWRt7Ry5wFcGEWgOaW
# DATA bT/wPxcOoqsc9C96zN9oyN9yxL/0AV/qYy7xNr3sWjSfy+CW5VLsRTJHT8UjxRRuL+nl9+1xNkz7FMt9XjdBo4uxT9NYRow4GoZj
# DATA Tri8Fn2UnBug2gnqEpZaNDJJ9mvyiCv13jPibOmG2DLOOVUpPMqOGV4nAz6AIOIuO9SGARVBilh6XRz4wcsfjZJDOR3RVZtLgY0a
# DATA R1zU/WQ2AfuLGVRxOx4gq2DdMWiFxiPGTcFYEA0ExnOZMwQK5DRKlsOnHMfMccwcx+wSOWYbjjQbTXk2sI+vzsQ/i4V/TgPfgcwc
# DATA yMyBzBzIzIHMHMjMgcwcyMyBzBzIzIHMHMjMgcwcyMyBzBzIzIHMHMjMgcwcyMyBzBzIzIHMHMjMgcwcyMyBzBzI7NqAzCrNWtCo
# DATA nBVk1uuFvfJTBDLLrThvyzGrU56Ua/16vXlQbdXeqs8jyCpRvdNbzMmyT1lZ6wfNBn+uAjKmPtcoY/lzs+n5lMPVWnnoN8tF+ld9
# DATA 9vXnOagX5Xy3V1kG9ao0F6JQCSgK5cqnfqPs+T4QbF7FL099uI2bp+HDGkHY6Cx9U1BfwKH5jQBcMq9aKbZqnl+vAYLmB5RxfpXJ
# DATA b7XWKa/rVOvt5bQyC6JWxHQghEC/1GivtQRkRnHJQGYUKQMyExxb1gJq1V6jsnH+1pe8qlJuZK+q+v4lvqoqRDZ5VaXeuMRXBRU7
# DATA Vc3yJb6qzig6narqBWfgVlA57tI0VE56RwsqV6vUq81uHio3j5BbCpWL/KjRDTKoXNCtR82qgcp16p2oY0HlqvTeZv3SoXKyu7Ao
# DATA ywx6mKvyDMLTq1PGdmmK+Wc/Mw+FezOizjwOC4v0t9oy+hv8n42Dw0Jd/J8q5GG4GeSt1Fjn1tTTsyzQ+QUS27zX5bPg2VQlkwuH
# DATA xS1WuL5+3G5SB9bNO722s8M8dtdiqWo1GM7KqjX23EKc89OiS7QOHWPOMeYcY84x5hxjzjHmHGPOMeYcY84x5hxjzjHmnjPGHOpC
# DATA PKUZ/iSEFjtVsFsGO7d3+zMzJxmne1xPpJfi88u4+pHV8qXh7902zT7u7fyQH1UNd/czxaXTykUQQ5UzX4w4GnNXLcblrc/l1d2Z
# DATA rD3v2QH9VHB3uJQh8JhLJ0s69r1Ff/enfvCiHyA6OrTbEkB7RvNFFKqJGcvNsgLtKIq6KXh3+hlA8kSGIDXaS73oUDqQsZzKE7Ev
# DATA usQnGHPJQUbjFOOeNusneLFklSw+7fCEbrckiw87O2HhoBBTIYQvKkP7YPenOzE1jfIr9fJL/m6hjE1f3Oqx/rQ33Lu9M7y959dq
# DATA 5Vc+vPEeVUk+YsmhIoOU4cP51BskNGcd3qyXd39Sqe3SDKzLelY7lcKHN8q4mx/Tzwx/Qjcu3nQrqzmS5agBOynHWlUdOI/2OH47
# DATA SD2jBv/9i39Gxqa3cOXFvWWFuRO/nC/EV/zgpbLOTQ711ue7pU+SeETPMrhQIq0+vrjklb14FKd9JYrqB7owcVpWHC4CQPzZCCoT
# DATA ggPA8ww93JmrMEVdK3btakGNh+uRyZZdiuQtLnAqiaKeVdDzr6wzGbnlofFk4XyGcZCMIXXoWCtnaHELHbJmK+pKZ+ZdFLg+D12a
# DATA PkY/Y8VRwn6gw9QP0YCLsAymUR9Ec0oRTilivVKEdUzR6UU4vYit9SJW6pReio7Evdk0awC8a0tresrIbkQlrqOM0VXo2IuxIjLu
# DATA E7Fi5pTrcSnTrdf3m87LXDBC7+XWS2rBXAnXr9CjVwMuK9JPcbKceUhG2HtHjbynKembYEyUsiuZkn6tvExKv2pL6TcqZVtL3w9W
# DATA S+lbBg2izxGniQnNqrha5eX0czdb+WYHsaCWzzG7XS1r+2O1rn6N41kLTr+zzmHWl4S5oL2vDzBSuvkg4m1lFAszCC2HbpVfVM5k
# DATA TChMGjhN+XLTjo/5TMiV07vZeMZDoUxAbluX5wrkYl57H+Mmt3j7rdnVy3mpHHz0aKCdUDeRe3P+pwzvmZXLSjqC9GQKE/D0IhHe
# DATA gX9PpG6UsaIteVs5w2jMdGlCZ9n9uU6ezSAIf+RuUQK8VIVZewaSM6ynwXADFnPQDIJVGjR50RmbCrbI/1rOCZMMzM0fMBLqFQr2
# DATA bekhyIaAnco3ePrFLfIWhpuXuHnJKfOSnP3ppiZuanL6jOOJStxhjEcF15FA5gwylbs3zEREgAes+WTaGpVemLLIFQSnWHPMiFAV
# DATA RDltGIrj0gihabGG+cnFHHoB22xs7LfwaG0DTPiaH4jwXCSEWbhK0b4pMVShUzOlYUYXZU/66QzR3OffZukRjbkjZnpRAqWzKCgI
# DATA kUyP9EDLQHruLtJHOtBxP5km+5NwzEP1OIIhreR94wlLj0kS88PeNGSs8rvJRJR11Vg3DzcVRLJl+UlqxRyxcGjckaFvO1QYZGwT
# DATA VB2b+O6xOnUIFDn04e4IP02wEv3QxovCQw7CAEutwbe3LvZxl626tZGfNx4lBQYpIBDh1BCEoeI/NaDnDgvCKfyF1iTOlPWEZZvX
# DATA 3lPF0kaXLXwCq9cOpf6uSdMd7LAfJSC3zidLzIQ8N3ZBVdFUZDIL78G9r96MfCWzrQ+Cr0I2SBbwDwD2IvJYS+6wbBuMmgIq0UiS
# DATA AuYdvLfJLFX5oQKOKR/uHCRxlyWpWaUNAAXJUhqgEibGDiG1NuaTbrw7ZfmUnmP9t0ITUQ5wmZTpOGNBPSdcnfRkFgYduuEw6Urj
# DATA RuHxZVNWnj48l/R68KnrstMa1lKGBW88a5OFYj3H+nPcCMMuLCBvwnVYKiuNXQwv5ld6ILHToEOWdkptcl0SHwANruBeUwwiVhJB
# DATA KJMXUs8QQ9uLujtK65ie780GgyPFW1ExZTdOyhVV0j3MkQpZWVD6hMN+otQRqYPETlAq4kkf7VAKDH38PKJWDNNnz552tDBnS2+s
# DATA Bu1M52fadN6WFfaE1aHtPf/rYWEPMRJo2CUbVVLf19PCro+a9FMhqXoaQSLb969ZXhcJFcsrZF80U2xecXwpUky531jNG4XKu9DI
# DATA CJIakYpZkwxsd2g01p3Y7fdYu0S4YjRVYX1imTTR++h33PNGnFnO6D0gmT2CXS40Mqo32b0yM4FNK7vTE1h4MaTIjtRNN5PBquYp
# DATA 9jLsXFRfnlqEyxyMazEhcMUakvOC/jgsMJYhHk9Qo9PINDNRcA7NdFW22ZBhP8RdZOfmvK1kc0O02NZCZ0ubp5CSUzMWJdcG7sI6
# DATA 24Kt96xZeRnW7DBqK/Frm2r2vxx/ffyvxZO/O/6eKWPfHH93/Aemi9Gnk/988sXxVzZh7ORLXFkEnP2fuHz8e3r4a0aUfe3Rl6/o
# DATA 4jd0+TuQyY5/7/E9f2LG2T/KfSe/UyCzr0BSoxd8Sf/+ToHMOD5fIU4nfw8GGvPO/nD8Pf1A9//Zsc2eFltWGjkanhZf5yUrQ97E
# DATA OhDN4URdnCdvCQU3RatHHKmV/wwqi8yQF+9RcsBennCSeZUsEiKax1qU2Vvz0XA4M9umzTqKq6aZLSmYyyOaiU8lXXi5uj5/u+wg
# DATA MHffj1IagToyYHMhXTDaTNxLoucP14os/DG1wIHNNiq8C+ea3fEsvfNsZmBqAC8aQ0hnNmAKR/sIf+M0hXLPgXoiERQ75+69n9H9
# DATA omle0JwKvd/FQEzY/jkAvNiji4MFntmGNXO1jbPY7J4U3WzDpDjOmbMGzmoNaKzZ2YyA58KpdYUGwGWM/xsN/9uN/lc4+Ev9XMgJ
# DATA C3X2RFrQZZDNFhLJdDPKqnQxWmCcybKyR9UTNfUlAT0VvLcePrz3oKAOlqqVYS4Z3jM6IfuBV3Y4GRih4ZTIaEoTVZba86DzVI+5
# DATA m+LNTFXwKK+hDJY3AJCyuAPMWWYE5AFn40nUhW8kbxTYxkCBmyk6Cw8GxqijzAO2CsChEvNQkFMc/5Rek9HN2KmSHqV8lFLd03Z8
# DATA M8c3c3yzS+WbbTbWbDTx2cpAvlqL/ywG/4XZ+w575rBnDnvmsGcOe+awZw575rBnDnvmsGcOe+awZw575rBnDnvmsGcOe+awZw57
# DATA 5rBnDnvmsGcOe+awZw575rBnDnvmsGfXB3vWqrXq9bNiz6q9Rq/9FGHPFtafN0KfceaqzGNKmNC2apXcYTG/XsnnelVYTpLtzVzG
# DATA dZtREPXm8E3VZhAIqmse31STLLbiIe+WeAj7KotHdf7QWiWLRm0eW7eMF1a3eGF+q2kYVDlC2o9r3abfqC7WnGaNqk6zL3XOSl5Y
# DATA b7c64VJ+2rrkVYSUdknJq1g0r42TRw9dWPKqwvi6pORV1dNbJY8eOlfyqpXKtWgk1Wrz8hpJte6fo5FUm+VzNxI7eRfeSHLJ27qR
# DATA IHnnbSR28i68keSSt3UjQfLO20gCv3ktGklQrV1eI6FYnKORBI36uRuJnbwLbyS55G3dSJC88zYSO3kX3khyydu6kSB5Z2skNrC1
# DATA 3PRqQXBQq/errdpBsVYfFv1W3avVD6qnAVRXN4Kz0DDZ0jU0TDaaLRpmtV2vNIOz0DDLUdjzLRpmtR41a4aG2e50ut2ORcP0A/n5
# DATA cmmYajOvzO4sZ49adjN8TJ6wk4luO9VavMa+ZNtELlTMXxfvmd+qsLhk1uQls1ITW2Vk0SwXqlowXxtynVfP8o/pWeDyzYbZ3TSb
# DATA 3J+Ew9wa3WnJVc8sWZ5fvEGv1C/k+eLdmRdx1Q5JeZEvRSSugIVAsNSwiPpU1S6/XNBqteCB2Q7eyR6jJalit+GC73lxu9BK7qej
# DATA dTpap6N1Olqno3U6WqejdTpap6N1Olqno3U6WqejdV4ArXMRzbkftxVAEatzMD0VHFMzqOjKTb9cawaN+q3cnEU9xoeH8ZhGHJJh
# DATA Phvjyos+nqzUbik25uvqGDv0A0bT/uDIcK4YkUgxoXr1Bvb371QYi/hm/KogFd/BOXM5pTwezFIPgs2eehE/q6K06vk7XiX4iXlb
# DATA JrQj81LKg4OIUZ07FIefYo1/d1lINsvQOmfqBGGcIExOEGbx0LFTh3HqMGdXh1mppHyZqjG6s4YchLQXFBcrOWCjDe+8sSRkro+O
# DATA 2VUADWWoZNCHDGSswsFXTwEJ6idz3XyaQ7bBjbAUJOhbHEG+qazvNDjB1TRBM5yDJag+I2wWLBljUNRJ8Hb+Nn71NCCiFZxJin3N
# DATA pCY4PS2VLZIh1gZ6AHhFxSTYeff0+OrnTGTNBSumm2X6hjHVdhC3UwglQnIks1uo6xrH0WnVJQskA09ml0zUG6fFvL4m1ishf6YL
# DATA 0FMmHg9VIT/10L9lpD9jIUam90PPRHVMWB7cPLpGXge2ARdpOOQ5AC/PsCCMmmt2aFLFatEMNcHeSJreFLzDPlU+Mg4n+5EVmsrd
# DATA Xo/62vZsAt8GnqPJ1SSCQlM81QI/yl8tM4+UZblZiYmq1JEYyKyDadezknc3GbJbjLq+ghLrGXWN/lMmuqQmc115IpwoXaTMlskg
# DATA s0OK12zCvlUlPrQBNfBZU4pxzBM3EVgxEXA2/3Nh829LOrkuSpH2Ton1yJM3Yx4xRS2R16MhEjdi1R5qW8NoLfvkyclLPl3qaqep
# DATA S8/t8bgM8MmigOZFw0+W6ZAuBaDkyk5viZGKvAzw9wbseW0iLL2DVT3X3vGqmNbG0NhS7luR/xhXGbPgIEAiovEZTqXMlbm5CQ7z
# DATA QTbt1njFtx6++07Bu/vgQUGNw9JeeFhQWu6AWMq8SIQWx1AJDbWSKis1UikY2c84zeYNGmzHDTyeYtheQ1R8IJ2BbHhbD4u8Y0VC
# DATA VWKdojtQAh0peVSOHSeIEtaNQPOLRh0ogo4iip/SYy1Q7aXq2tfLbCLPmldlXYvmzHcgp0RdC86KNa2jrWCKbHCrA4aR+DMERgqz
# DATA X7Tv2YCeHClJTBXLkndPc2oQc14d0x1Z6PXCeDCbrKNZ3pdgsHC1imf5HFngdn/tbHBngy+1wVUlcZ5454nPWXcrjffro9/OdRoj
# DATA dYZzDj3xFBoPvPhq4hQb9xIeJPPi49qFPk8/m42BEyx5P8ce8SODaKE7urMORGSGGIuNtLHxtzPRmO2djYXcM90CaZ74evtlbfg9
# DATA wDFvbtjQr0gVAFtmHKovePmmsRKn0ntPJ/gowtx4VUec9WRvTBIag6lh95fe8DMZ03ugNq+45QOYbEilaHGz2DRuvYl33tTvl8Fo
# DATA PhrKUFUGnLF4+E3d26+pzYlcgwsehpUe9f0JlRljP6mqTbt8pxojCp4MxgUttQ3OHTDFaV/C7aporYjHu+GI6lTXtgVNZO5kEvhz
# DATA v0sUbNPN2F9UopMI4t28eKAtr9Mj8vN4Mp1BUZ2lxK04qAJmM49rK0vKc58ySQYmMu+PWVHF3ECVPJqySvqYB0/KoMFAV/XUis9N
# DATA VVA3VaVbwaVfj/1+oO28LO/F5Au7Qxr09SwnY/toJXFFak/7yWzQ5XYp5uwIlh82nmNqJerqUsAlj+1LsoAHydGQgyD7HDzrEOLw
# DATA lgw9WPSfJG0eOJXE/GzELEQV0jog+Cg5VHrl2nQOp30d/Q8mLGdP9d5jcRNxdvN6i/Ybs9OZrHEKJtTeZvRS1NnxPfiBGamZjQsk
# DATA FCCL+naeGIFUP4KDnYbzaKTv7SrWY7Y2uC4x74orWqUnFPF8+NWNe1951hExvZ6RcRX60WCs+jNZ8LT6IpbBp4EyyUEVxlH4CCUs
# DATA PSbqHtYsu9EQL7BnWAqsQKHIfJCx8GgF9tRM2TE2+Nysf6J+xsMNGeLPlm3/+ecfff7h6MYLP3jW/6OsjwYfo8OIRzNAVcdHF/4O
# DATA rF3Wa7UfqHXjuX/9chBUflDO/vtB2fcb5foPvPJVZMAMbY5e/4Pn878f/ehH92dCiOhQBxJ3eZxBpbiR8l7kImM/sgri3X3nbeo1
# DATA eJmT2ncy6PISPj1QorBeEKkUsm33+bCN/v4J2Yf6c5K+wKMXOv1B3PbU5Xv0Vd8yMQ+ms7byz+grOJKF4UB/n5Hp8sILH9y/c+/e
# DATA 6/exgfrGjRsv8BmbF9QGy57sq2Zn0w5NJrvRS730xi7vZsTJkBtg8N2kXvEmqL43O4OYZjA3br0gW617aQn5ADffg6NRZwcPFbwb
# DATA NF9v3rB2oN5gp1ARoRez3Lqxu6v9S6XocTzd8XdvvTC/7zMfNT5H9rF6iN5AvePhiN+cBRR1kFsF7xcqMsvf/VHhBc/zPpvKKZKX
# DATA fN7uUBiGj1+d9bD30a9Xm7XCI7IyH8T7o3Dw0o0Hb7/5t2+/886NQjrtxslLv7hB12l4uFG4MY7H+Ed9/+jzXZU9amNqNJnQ0POr
# DATA X+mNqikHaF/gxXLZ+Lo6S2QP8V7utJZ+vouxYJqoYxUq/3U0+MFXuKCO+CU4GIXX/1AOD5Xi9EHYi94mu2gfhxRwewn5dRcr2bu4
# DATA c+6a97JXXnb5Np+2WZoGfUXF9RCGzI6K7/wb6f7s1NZ8UN7nL6ASv/ACTaHhpvyY6UY78Sgd0yj8sRQ6T/53X0IRIwt4BR2XYAPw
# DATA hxJbEymmUDs3ijd28cMgGu3Ig5SQwK/gGp6cRCXsJ+BtxDuTG7+4U/wfw+Ivy8XWx6WbL/2H4kcv3si/EP9NQkzlfo6EvY7i37nx
# DATA 9ugAp32snoSfubHLz6iBeI9bei4xuzoRcgtXlh2q+dOPcVKXYlrzfuphQ6/6Z30cOFwvetwhWzeViaSKAezNSRe9AfqjEu9+2FHv
# DATA RNX5GPurd3Z3c3maUkyn4aiDqsiPFzycHjDZqa7uUrXz/I1yR011FcY0mqjY6et7Op6/KH8kP+gbsedbbuJDiTfe7lKx3FCPR6OD
# DATA eJKMhmpvuH0fTed68T7d+9nnu3Ll9dGBHAmykzpfCcJij2rAR5/Va5/TzSYWu7rSWFljvXwue6xfdlXjOU8m4TS0HHDhr5isS6cR
# DATA j+wcyF6xWIx8fwFHbzmSN8jOw9MSDF+YzF94XC7PXdq7ofasyLXsfcuT9bNROhtjuKLZhRVNlSj8x6c9P6aUSU/BOwZ36DUFz9+d
# DATA T8zy1vrxR1az/ein9CROrZ4WM53hdvWh56yYcZaXaHiMRl11ANW019lwB4WMW0o02aDujc/5oeyxDkHZw0+j5CtBfYPm+7oVjWVN
# DATA +MdYW4JjwxsqjtdrSecRTtfgH6p89ODkiKdPBZkvd7g+4iQDCg6dssD0yPQvqSCxA4v6XkXLgy2DOS3T+9Qi0S2hn8ElpWf+8EGz
# DATA ZCimi2k/xP4raa6m99ujyI4iviiOLGW6lB5GsF3CydFrLCyYTI5Y2C5+vHeDXjwKOzMcKDcjOTpvmqp29c1ZBlKpfaysGO5VzS27
# DATA 3k3vhl3TzCPaZ56gO0nSEghhOzqcAq68//EH999/753/5P1Kvt29//qdh/rL6//D3XcKXjkB0sOEyamjn3tdDi17BXVPhxJ5am5R
# DATA OMzXRrmmBkq0w9InVHA7qsq8yE0ze8nUTjhntOKp7VlWYokKbOcXudvw340u1xJ0l/IUPhXFvYuPJtdLWa7v4bAXrMsS/qrRgNSP
# DATA HhcWgy4WVZXg0HV/9RKeNt/4bcaclpfTNLvYnSTjvTuwuJaFm+olGrJP90YJveewiJlvDJBMKqFQyRVRcje4RzMFubs0QMSSqgie
# DATA 1DavDkW3GnyHmaIHfPyML8rAzgf7UQHOgulsEn0sWyj3Hk5m6uC1/ijW5161XJB1U76+my9Iq8WoQtVGFPxU45387ZsNVzrMuR5w
# DATA ZQvdrJtkS8yL2Sc2tXtJsS+URT9fH63qx0aZZHo4nYadvh3XjxZLbdl/m+a5vzbT1cm8vIG9eX5/2P3MLwRiGbANDbtzNN1R35Sd
# DATA /NIWeWtNMiVSC9nLcgDZS8yvPWz5GMx1DxRtk7GL0VhTRJOhlA8NY50oXzyeZNOe9fRrr//8vZ+9886pJUdP0ixp2ZNZeQW6uN6A
# DATA gMOumgFgJNpR1ZgnRei59Qy7dGeyz179e/yLKjq5DWf5Pg7V7zQHKCqjm9Kk915YFWPVM2zCL32CboMtph7kf/BoqiKR67D53MZO
# DATA NpnBfSUVn4In33iCoazZx8Bweq/zPxBiNQH9WI34N1971eNpZ8poUNXV2g7rkvc+Bu3QY3SPh91LI3gpOx6NT+GYjJo5Q+QBO/df
# DATA xyzsxnsJ9nFnNbJjfOhtvt6LJ8OoewNlRBXt449hDnxM9tued+Pjj1FiH398QyItxXdNXYkTnGIfRpfh9tvM/1ctV6rZb8r/B6+g
# DATA 8/9dxX8//uHNWTq52Y5HN8l08MZH034yqr7wox/9iIU7hFeLxRdZGMMaA1Z8sVyRjCMNvdUbuO5rM8rj2dZg8P+z9+7LbV1nvuD5
# DATA m0+x7fb0BiQAvEqWocBuWmJstnXhkJTdaYpBgcQmiRgEEGxAEptGlx13OjkTVzLdlZqa6qo+fVJnHkBRrLbi2M4rSK8wTzLfbd3X
# DATA BkDFTp+p0zmnLWLvtdd9feu7/j4gC1O0gmimuLqmfqFPk/r7pJWjblD97CA+2NBSAr68PpEtiPrnyXjU6epfJEPoX3m3WAsJ86EV
# DATA kq2hrY/09ZOjkyEnw9MP4Lw5ykvq/XjYhc4zEVVDgGckBwKNITtKwoL8mKedb09zkcoNAfO9btM65K5B/EkOzmiJ9MIQ044WlWH2
# DATA o0xMgTg3LIDmtG6q3XuD42Grnb2PwAeq4bAv+oqCaeKbCx3KSiAm5UZzxJQ2MhBVTD4lGB9cUvUdX/6W4oYEHiphKW9ICEUH0ZQc
# DATA qtKyqo+FjAGpTUUDgA4/DZZkuI0RBsaMlCxFVStJl1/VOnkzPztFf5mSxVfSMNPn//r8afL8i+ePn//x+bMXn7z4xfMn8PfT518l
# DATA L/4B/vj98z8kL372/OmLj+HZF8mLT54/e/4VFPnm+R+gOL745PmXLz598Ut4RV//AX/WE5QjkLPnHsj1KN3huMfaKTL1Jf6RCw9I
# DATA 8myzb3N+ZDptKH3JUZFOJAPWg+e5PT4d5Opd1kM7Z7OVH3Y6zJ+gyxnetY0VJayxTqZdIeGY0J1E4D39EMnHQEu5NSPmAmsBvW84
# DATA I4rwD56IiY2AaIndchccTfMPUYJskPRYJHpiTYcnsANKIoRiN3v9Upm3RblYTsVZjL4+6o4RiSZoBt2U/VZMqT6aFygRmQKt4nW2
# DATA dT5Qhib0FWAuQEJzR6JF/uZR25LonfkUsX77pi3W39zc3rixe3f7B26XAzHbGYfdmvtdlAeXbylNfOTb4BseLJ68Gm3gnCalHKzd
# DATA uEdnkF7KAWfbsiiotFoctVOCyIYqqNUChXfprbpRnu07v6r750uVq8sT6335rfu18mV5sH++Urm6inKQ3bRFFv7H8y/h+P87HPKf
# DATA IIH4HE78V0ACvk6e/5YowfM/Akn4Bl5+AwWRGjyuwDN48jE8e5w8f4YlPoW/n2k1NpFCVhR2EQ6lpCYBLirtEdnE60OdXlSZWVMp
# DATA Ip2nu5SK91L0GM3ri4tIe2RedQV41Bdbg84itJXux+d56cpSMA3/5/PPkfQBlXuMxA8IIg8PRgpzQiQTxv8M3yFB/DlNxlc4X/Dz
# DATA +dfPvwaS+FTrukFMJT2woy2tpI4+ezn5XkN00FS8jL9XZq0P9uYZrs4zbBjbf4LdfDxv9w2J57vgxa9e/ATJul480RFYGmzSvrAG
# DATA mzpq6/dGhNFD/wbCOYyTX8gmcCw+eg290+NUuXetvm9Xp2brjAV4W1cbW8qXXsjfW6K9wvrxj+TeDxf3L5dLcBgXzdmrNf++Ck8v
# DATA lRffSkXZG6jHuUJ04+shqNMxKZNhds/TGgr2tVo6YQ9g84o+2VvZVzsJZq08Y+j+eOvO0ebNQ5EfVbN3EvoOD/OLf3r+VcVQAHXa
# DATA 6eQ/hsKPsSIoBpTh+ROkAUIfoHI113948RnssG9we+LOhd+/smaVgQxjJ5nHuryPJ1mN255C/LLTk406fRJmnAWakD/A0YIlT2hQ
# DATA XwizAz1+8RlwOXaPRRElhgZENrSpHb+NkTke1sUo3YWOvl7W6cOVoSDVZRXgDEpMpfEX2bOgCB5G2piyAviVJrC4l2Fb4nMyf0Ax
# DATA +rfRCCn0kXophfPwUvoND+PFp5FV+/rFpzAntI3xWvqc9tZnfG7j9xfdTtedd7CNYcKe8kRi1cGWffFZwiXwod4JstzU7dhqg5Ra
# DATA GvU/zHru+hYbsIFc3K9N/w1Uwa7SZ+m5558iZYeRrW9tVs1hnGNDyIhK6frWVnPr7vZuY3Vpeel+b3vj9p31D9bf32hurd/ZuNW8
# DATA t32rIWlsiDt+2HqQ1VcR96GXOqcwNV9CZ5q7d9/buEPGChoEs+Kbd3Y3tu+s32r+9Qe7zZ2NG9sbu1RE5N8aFW2eZI9Kq8i9u/Xf
# DATA 7+1u39vZbW5t3/2bHzSW7/dur2//7dvrd5q3Nt5Zv/GD5q3NO+81N+6sv31r42aDsGbJUMOrhZKrz4XFVoh09aJBRvlGoG0Vg0aX
# DATA N6oMhauAX1evXFm9EizRvzHtNMSGt+aLX/AOgx0MdeFL/t5dFNOA6j07BJM6b55RCEe4pzcTMosrU7hB2FF4IUKXkUn4EjbO19Dv
# DATA p0hzvnrxK2EG5c1jpWuJMH7SX8vEVzIW+rrLapxPQmO5LjzNRYBWY2/f4c/R9B03e5MJ+1DD000zZJvu7cFX+wRmR98Vknzl1toU
# DATA Y1vJsq0NsmyYg4zzIBsOOyDTp6nRhTCKJKk+lOW2j57FnUMOLCD8Cu0zq2hocpChAzFrQYhJQXVww581dHoNZ+4Ot3MbrWiaIeUK
# DATA 8EaGb1JX4pF+k3ZN/3glLBvcXF8QkYV7CXYO0JynvOX/6fmvibLiI6S1SIo/R1UEHAVgQLDSqir94pcOqXauY1oE7gM9lfnLw3mQ
# DATA Ee9kIzSh55HJyHkvyU6Uw6QqDO/lhJjGr4mv+T12DrkH71L5WgaE/8Bv8QNANhPPERx44C/ggsOPoDq8rXDCnpolic+7uHUU922e
# DATA mZer4Evoyy/53pBOBMPiG9hfAGHFVSfKuHOWA0GthxqvDqLu6oJAxwIhXm/qhtYoluJ0Yy+9ub67/vb6zgbeRul+uaa+tY0ypfey
# DATA M9LZVZJA++i1p62rsuLqVfSihbXCbfoHWjkk3UQMnzIDgjwaPjS8NC8ocJZAOr9InI4b3kr6of7U4rIWPEiKtAgk0hJcf6IpzjHF
# DATA J9rvilbEOwX0WKrgJxiIk9mnYZvdSaBcJ6cJQe2c59XANidjlFbGZrS0ZcVt3YHhWccXx8IKJeCmybKPoypZ5ec/s+Vah5E8AwMr
# DATA TW/hiSkcEhkPux2C/4HZpz/V0nAAFj6hDqvec8/W+SN1MZU9NSZ9xmrMSawxNG6iKq7kTxv5dKXlWpdFbJT/VH/cS0vsENxvdriw
# DATA +kdpAlRV1nDgOQ0m3dxa5wpQEH2n2z9odTe3HlxVD71ew+D0HobP1YwJd68fqy6FEy87HKHKJaBXlIyYlKBcpulQ28tWLJMAg0Vq
# DATA 4x4w3aVLqiK2DaCPF15pcn5IYUzFbdolNZEioVgZZE5x/LIiIvkJK8ZATviSlObPotcDveBb4Lrio54Qif2MxDubQiSsn3hqadWs
# DATA C8E59mpGYpeEzMDL39DYQZiKf0L+teh2KKBu1j2gumVTWun2SxNat7NQjgvoaXuKsqB1cdWS57/mm/cJdf3n9OL3MtYvZFV/TytB
# DATA 8ssNlDD0uO5s7H5wd/s9j1+KTbFK19GX8crvnJwrS1K8jL6zzDgeMgvdtG88j7EXpjin6ypoyfAsocEEI7LKwRfMoBd+RP6x9YXA
# DATA a+h84lBvrRWMsNqhVyuVZtIX0gFZ+39OSA5n8fSpNuTarp+OykZLUcRJfUwy77PkvY0fNN5fv3VvQ+lJ4IHnqUOSgM5/bQsFrK/E
# DATA GHrKr4uCQdTZCGqYMoxoz78mI9vnxGx9w1qJT0hQt4Qr0c2yNgcFr9+ncwgl5OqqRsPkznEbc+UV09OpE+yJqfDn/yFiH2lLeWqt
# DATA 9aKn3gDg659qwVt51EPPbMOpiqkwBtWFqX7Rjve2CN+ua7slySKTi9P4BZG4nykdUUDHmB7jmL7hocOgfhWRas2xRUtZMz9prVy5
# DATA ao+m3TnGaMaG8hCoSZGy8bK17MJkCUuHB3E7IB6yw5Nx70M8ZMRGd1unB+1WXVn0KBeDFXdQriQHqa9P5x7VOEa5RPU545L3J9kj
# DATA /kvbajgStYkDgSvVeO6K8N7vj0KvXrGadTlZCZO8AfOtpLNFp2YcCdqD6Y4eoMkaP4CfeIMNjCVx5911mLmde7d3DNVFLePAsXLP
# DATA ESHCGjSuuWw6Q92cSwFCm8YYycl6Qhv9CZ9R3lBwEPRlzaZYHO6iPQ6MhmAfYmf7lC+nSZJe5h5eJod/r5dqTR4QGkGTl8bMe4Vv
# DATA kR4au1OOjpu9TOQgrhgpLV8M+w+JFQz6bnsxlFltQo7QNtddaCqBdWhVj8j3tZwkJW91yui+139YbChRZgBi47HbUY6mcOUUkfrG
# DATA 4mHouhC18Yuf4g3yKVCtryxyS0kZGzSDizE7BFmBY1tRvZBtDU8DYoEbXNk5omP5F7+XwqFxL1HRP20XFqlXrNHRNBKDrcamqIKA
# DATA XsF9b7zFaxyHXUO3C/ESHmX+Q+Xqnesnwts4BTW3orcsqZ1419pcB/eDupgqBRi5fCgja9ephJwPUKXln+h7vQ97GK2vYV/li9QL
# DATA LpJxf6/hbzFre5GqXS2GuwL4SK0A3+W+0oQmTd10fL7CeSzHp4dGJjH6+AnJhtZQiod/h+BO8JV0gOchdZdb3Q+pSg5fxdwRw1KH
# DATA CWaHqDeiNVA8DVW0p5aXEObS/XI5XqU1XG+HlI28Fv2SrgKlKMAe7NkhIzJtuM+OOtCzIbnwStX7HP2JrRLZV+4aJnhOuiRjkG45
# DATA K6G/KdqVU761SGKvc8QsgTUR83zpzwbqOPYki0jKhjhKS0NCCDeyx0lHePRcnsaQtdN9h7qqD3gf4eYgVdB2n/MH+jyEO2yK46Ut
# DATA UB3KB97ene9A/T9yoQpJ/gegXL8DphhE5Rf/aKgYqyqBmJOsDNwZiKPImgZ0nGigppDMOrsi1sC5BV0TiFB7uijdIDKbpLcO8n4X
# DATA 86lZEyRf6noX8cHCXJcEcOT97gPKFJQ3h1m3Neo8yJqjvh0nhYyAU5ZMqmGolcPSVzW3MoWf/4UwxMYBkJn4J2hhpZklRQZa70kY
# DATA f/47vHdYanlM8/3EMiOqwapDQ8QqvA5nd5iurl9B3SCtk4z/CZLT4g67bLo7VwuyA3rZeDRsIZAE7wSlkQC+VmPJIIoQzr+xzSCa
# DATA 4HEPQ3w5j1K3dZYN8wQzuSatoxHimPd7lECW/ESvC1gLB6Ez2opuSFtqYg42hr6pG1N9VztrnXbtq9S84OccFlIt/K7wPbzeDzex
# DATA QdZZTLRe3T8IhUsc8T2N6lelNfdcWgthxEBrZ5EukVZoRu2Bh6CsPoWCQEe98G2gT9fc+G0al5FH8cCdpwo9Ka0n5xOjCVE2h7s7
# DATA 00wObi/IO9WfWXldyNk+Jo72GZ1O5Gq1m7vS+RG3gcfkp+Io8hWqGZ5oI48YKJ4U0Fu2tLH4/jnp3FhtSbT4qaOIcD1hzGLF7KIC
# DATA WqROXiBHClcWF1Gsy5PLTbs5FxzJQe632BVOnUz+IhFUW8ZlEqChTq9Kzq56egXbC+T5Bwyi1O+2NWoTbacF/06d5YQdFVKQqSe1
# DATA wz+gQvnFT1QHqoFsydH3ip9QrYoLtTm/MqNUSE1ehN3cS/Wcoz3NUE4ZFbfmlEJeE3lD05jrFWFQBzQ/Qv4Rq6vzz4Zz7RTPhVI1
# DATA WLRU8UReD0zT2ou+kPww54SPbbbJKAkd5VrIadXniE5U21iz2+RvQjAWDptXrCyd4ahROGXaS1khUeuz5bbsD0KVj3Iz9su42KtK
# DATA kKTCLfEbf74uIgSHg5xD8nXXUvectBuUfwnuBsLxzkoqSMMK5OwarAExIWn1sVo7VP2jOGRbm87pBjsSZq6SNBFMQal3JjQpWKxA
# DATA J/VrGPFvyfTBRqPHyk01CdmnJ6E2SiUEdTevPtxzCAEU9clWWrVdMIC/UBKwT4f5Nrp13NfxzWPK0Eypox12OapM2TLDt8Rg1WEO
# DATA llSxPvRJxkDbDKM9PrV1QvZMEmm1uuYa41XBWaRz/h6Lzw8CHLZg5k6A1TT12J0cdk5b5ENdzGBZ3ZPinoSoKhFL4vT9+xKzjtiG
# DATA rV4yFuWMum6J6LpeAoqg233m3D3+crvxUXwY+Zk9uOKIKdx2buSS/GNkr1ccHjmue75vRQ9ZJ0QDAKyS/53bEOumTftKC37n7s2N
# DATA 5s7u+u6GjofZ3NihEytElOCB8IaVzphxkZK9iLjOWB7O2+SmAk6NljigfMocSvvBsU9rG5VvvrTixCRc5rSTI1i1GxXGqr48bmCU
# DATA 77VA4tENiVXCifTsMdIrBQqjo/FsO0g4dazWjw6+QTPwl8lS//XXXzcSsZ5lO0B8O2MUCUEOzh50+uM82by9/s5GJRnnnBgB/QEf
# DATA Zla66N5IdH9wWAaIhmnVyEh3yY/H/VEr+RFsCbzYaSEfUlz4MIOpHWcUfd4h1CLM3tUWKZbCMsYDE24uwYhMAireySN3wn33jCr5
# DATA zC1pawfdySRJen4JUF2k9BUspvSsaIGoXCWQ2bQPbbfVazKwJOqVm8LNl3hoFZ5ljPk/POlQGnjLlVMwR4QgtBu4pZXiQH5YKsom
# DATA V0kvbLUCSw8m14TyoNIhr3AMcRdYpOZhB3HaaE0ftoZto09A22+xSpjV6hRsIsOZVi5gPP6ZXDBshc8f2DrKkWKPlZE3IS7tKQif
# DATA n7JnjKclIj8Rox7/ZYFPoWfxlclWSFgOhFwMKQ7oMCd7RiKcf4SwWB/dfy0CDWd7zzvOJaxaxH49e/4FW7FRCQUcNRmSPo1MhQgs
# DATA KHhTBElsaA84MJnyveulkoeFo5f37vhjXuqXS2/V79f4z/L5coWD/fjreQat3D/ZGekTMl/Eh8pmpnB8am81zUDd7RaMNfhC/A3d
# DATA KyKcFP+7l5wdv5ryvAZFNvPYM+U6/Ua4b8EuIac1NuCLx0wCNBe43RJ6NIAcPygRKJjjll6DKwnjoPaW9pNLyVp5r77msWlYcTAr
# DATA eCb4zdTx/Ua8IlDMfkxbWJZb4o30yFBv9Dlrk2Tg6PsxzQJ5nfX2SCn+XVMM2FI/5cPkeCF/Lor9ZxyQzhpftbMMFnTuHh/7jRSG
# DATA K7DpfeBuw8g3KsuOX1Ser9tfVIIWjDXJ36dWIctnhXIP2D0USubUKdhE8M517eyd+a2Is+SUE2CCgl2bO8LvGX8I7arpdMNrnwx/
# DATA MDVOIS25+p/6B9efOTMpFxik3ddgKfyqfHRMXlBrMeZvS77Vbkc4DeqZngGrUDgkyw852KWxli7gl+J4N3Cs9j+SDvETjs306FNg
# DATA wHmq4wl9ysW5FbC/lKDDOX74ZIfZK4Qqdg+P85Jt38KJsdMa8ERcUDNo5N1tNKmdnpot/7TY73Sl8Fz3smCWg/n8bzA/PAXa+/UP
# DATA FFj42yCS4xsiSZ/Sf3/y/InwOBedy8GAvCr2ONmJ+KY3Gqbn5LgX2LxlRziR7Lj/uEKz/eS33tjWjivcbfJNMDf/HYb0WwqufPzi
# DATA ly/+qxBvNT8qpCGqdfsjx7VABcI1oOv0T2jHfgo1PQ3ZqC91zIsAvDQKosbExX5rSwIGLXBZYRRWV5T+masitfPa0htX1awcnvC+
# DATA oXbYv47tbvcJWe0+ea0QnOp+OCv/7Iy4YFNEtdnP6OYjZ0R6YI2hSG8vLhZTlPNa910oRIl3pBNXF3Xd2I/CErAykjT3KzblE5e0
# DATA GTrLf7WidH0WW83L17LPPg70mAHpUqpMrdtSmQFk7PzcGT51rBJIR3m2gU6+W4QmWS5r6z/xZ8iKodN0DUGPPszO8tLeJalHmti3
# DATA P6llj0aoCp7Pvqx8+Wz1u2e90II01l4P3M3mNq7PcXGEquN4oJ3uqdJ7n7NphNxQ2fqHHmGszK9HfN2CzmsPZUXyMdU7TYRjf05r
# DATA QAdSMzcqVROH3fhCNu5Q/qscu1u0q5HrX2vOBZfmTxVKKWNQu7Oq/JWZT6firLSc4oHPIzZu93OBP1/E8kMLqsF2C228hNUSXeQp
# DATA LjC6s7RKttXXdnAxnjE8WGcljTbH9tSK73z39HGj5e/2JJgTADwUBrUYH/Ci+XI8zr6rcwH0Q1wxEXuu1s6yAf4hiirLU9AwVHiz
# DATA pxVF5SVaHLXDrzSCh0WuOAX+Ab9STvJfk1kNL3dCpkgwVgrm7HfojEPhoiZE/MWn6mq3MRIsZjDiBBPn2tThb6hZ2TMHfJ/GbkAr
# DATA 4kdLigdBMW4Ais2qfKXNEkW3vcNuF+2V7OgoIwUhdL6kNIezyNU8I9IVTxtTsb4Hf/xejYf4PO3DWrj6RrZ4XDRcAq3GtdXd4wHy
# DATA cyfOOgxB4kJBDJJTL461FInedwm6FPcQAZzp5CLcu07fWG1qshZo1Mw4lDa1N3AVUxGm8WDTRoNElELifQGxg1QkX3FECm42E+0k
# DATA kWoSchMD9bBghMNzpwiWu7+ivlTDDPZ/BxlQ3Lzeikr2DBVRKovxV7QYe0v7taFGK6In1WWNX1RXZezlsNoiNCT4NToeMpC4+vvH
# DATA Aofe7tBjWFNMBoCY4MCjPCJHuVa7TU+AIcuOOh+mUevk838rPLl42H8Oux8Z059RrBasz5ccBao0VAmfoGd4UOiIUAAaliMwrY/J
# DATA g/KXtsz0qbUwsg57MoEYyUV/+QVqg/6glB6MO11MpEFGBMvms3vSyYWEIE4ImhD6BFeHLk6UHEC7eODr4aDfZRM33piKV7DqG2I+
# DATA 1KyH+4OBicUGhXkFetAjhODsYvAOVNijxAc6fgzhiuFCrIUjtCH+cZznly7FAh597sskoMA71BKX6iK8aVDCFPX76WuvqdhkvUXt
# DATA WyZGde37Q2s7sFOWWcruYlgxSfL7sT5LKhAoyzBXdj3iZMqfuXGzpBjnm8JShzNboHoX+27BDai3+OSw02GovKJchVdvlDAUT9SU
# DATA tQzvCKfw/2Q3hF67wjnXJschUUdVcvPOzu76nRsbzd0fbG3gsiI1gxNChIxxevsMtn94krXH3WyYTnytIf+vdNDvd2dsPaHCzAk7
# DATA 86noc6ORFFWhaVC5oAPWzMN8iG4UW4Jf1iHkU8htqY1fdi5bmSfUI3yL165mckxs7WM24H1BOHVPgS19JuHBjvfU9MuXYW3pWFxO
# DATA 0uuhbSTUujrBo2wm0860T4rNqNp/XVuDXRetkB7Urcw3xFNGqIu3h7v6ynY2sdGfWfwlfuFoy/DB3Kqy2YznNzHG82kck4bMzF9K
# DATA jP4M5noK6Z5F/mcQchbFDrstlsWcFqeSBphR/Z1N0ClPrLyInaFXCAgnzrZMn6MnjsSiwAytKIrQNm9Mu7/DtYkAV1xXG/wrkYrJ
# DATA OPi14nrQ8sfAfBfc8d6uP3ensZ4QvYld/hM3kMIVjknKtbFMdfwUErqGcuAIzXsN1oZXEls32tgjYZ5Vf+V9/dKoEBt2ASvzVITv
# DATA tnyQCd4O0dUDw6P95S4WuwelhDcoLLjFhJ6RToy+s6Au/8gXfLGluXtP7jS9n2l+p6jfa5Oq/nttUl3TP1bhxbU3Wgf7zhP19zL7
# DATA yenG4mSGUT2mwnyGgRGPk4vdD0+J/D9mx4ifIR6KcgUweOqfBRESewULgIywGZYdOnGuPSXqyTJG72j1f933GyVegj03ReMke9DN
# DATA 9KIDOtEJSv8NH7NmjRRTRpXFGaLQwauu9Cwq2hee8KiwW3JqsZT8WXHv6h3jeRU9ChPlizVTi0+acAWlqyFR6GcQ1FFoCbGAeEnQ
# DATA jPni226bjP54bbLLf1yd/K046N9Xsc3ULRRyPQBwnYwn1GdHwllVWJYfMO1HfcWDvQqe4rcc/xo0b2JaA1hl03EPEsm90h2wo2/w
# DATA RtH6DHIEixly6nAfgOz8W7oe1PVB50r0rwaTulq1A3xCKKHCFTbdR18ZO7dSHlFIuxMfBBDmBufjgaQZiTkMoiOh2ZL4y/N2ImAS
# DATA iuDU73Ifcm1OT7zCSJk/ovMOWtkKr9y4Fjs0OWInZ4UDlaySPJT9ok8CX2nX2KBn5DAAqBQltteKq8wufBkBYJ1ngr7hABpy6hJm
# DATA 6Utbsz3FbG07qe9d4o4Zqgs8wyUzWKG6ZFcKwy8tv/Ug+khnXy02JJj4iRADCE+EVDEjAMfFBlL+DJ5lhD0dxEVSzPxs+8dJVXfw
# DATA 7yRvwBO+h6csgPiLPcHihkg4QYgEUa8Duk87o6IjKeaPpgsyNP0Uv+yRmCfWgurwoiyUwTkSuBZsoPrccbPxrcOW6iBaMwzy4E5Z
# DATA ln56YCz9/HN+0jTLvP9EUy+GmivcHQ6qjnFLp4lyHdJn29AL/cftDDyh67gpYTaXR6J0tLmKeeXN5vA/xPbJLrUxvcktnCNP+0r3
# DATA etrqAQfeTlDtYeWNE6d9bgRdFzGZOf6r3Mht1/AY5z6nx+CFkMnVrpFfwEBg8vaLOLFZjDY/ugiG+Z/x5IrGXQGWCdPt2mLNBaV2
# DATA Z4Gt1SKi7Hr+hLxsGUONPY2nkMzps8anSssnWEHojGcxJjHuPcjBbbvc+W5m3pXsONvuO4yvquUC3ukIlEwO9oILgUKcr8GbvU9i
# DATA nYjZmHnZHB0Rfrb/HRk4IoD5QHfoLE1ilE85AChM+Ayrz5oYyNVk8qQCuUoS7ILE6kKh9y7SGP/jwIz1DHw4tqEPhGrPxU+Rw+BH
# DATA 7THPzb3hAHypxsSYFkEkhUeey8ziYFUpw3fvG/AkxavPH7QZRNPpEDqalUjMpg9A5SMEmaHPQgmyQAe+yw4HQaZzkM4AkQgkKpcz
# DATA celoMOjIcKceT7WstuvxfhFzFW7E+UJH/1cNGy3eMxw2KsrtFu2HboaW4v7DHqZs7LUG+Ul/FBq/bczn9EG/Oz5V141xpxqdDVDF
# DATA lB50em0yl3Gn63a+QTT08zrVE3dowrS9VOg601vzKXKEL6WLS1xP27pLfrQDLpWjPVn3tqitkeM/Ji7ZiIbBe2KiH6TOw5uH0JiT
# DATA XLaotEYT/VM15X5HYriC/KtsXVkKk5R/qWuwOeYsoCoISvlSDrNu1sozyVldX5jpeOmBy76ZrC0FmkYtW/dg4w47h9ohFM5w/0HG
# DATA eSRhY7PiXrrgu4FOzzzzxsRErtFPHb0mbZaLe6XizTjCTMeWyYdOdJmr+8LPLielpUo5uZSU1pKqCH7wvBxMNNlSSnZw5cwYTj9s
# DATA MxhCKp4uFTMY7Zii/GQCT6MF11XJwXYetY4JkVTqqA0tcOd66jG3CkMZPZo4mRV8Xg+BlKWyoKtmN8xex4VCxNS0RNZnqesy1FWG
# DATA KqqlB8Hj8lv04q1667R9de2j1vD06ho8pHvi2ANlMrOjkEc1SL7RF1UsrNXgpb/+4wEDEZdM5W42XPPcTv1XSo9PDoe1Tt/kkVpk
# DATA ry79K9xrcm00BUDdeHNqdko3bQZKKBUNf8PGfCQMJC4thu526MK24PnMnBuPM+2DRn9UB8P+ozPvZ5WF+qHtoGa5t4WubsbDjZ3e
# DATA JsFuNGhic3vVoIMFRaPO54gRd8CxPNsdTBmqO+q6QYZvF7F1mn9HMD6GCkFLseGURF2u9OZqG2kuCl/Rv65ZzC4W6UOsY5Vob6Ml
# DATA vabwngKOxuml07eJfWhskZpHjBk68A+WQTmzi0yiHJNWjg56/g2Y+5AGzCmZ2Gn5LdeTBXSQN0plJ+l004KjDW9at147U0fT5PMu
# DATA /k63r65qg/6hOW6rA4IkYtheq5EAZeQiodzTHeC1EkH3RM+zUeTqnkTe2VMYh2yQK2H4oYBjGL/+R1WzX2WW/IxV1hHlKgKvcAdV
# DATA GM8ilwvtUPYO8/0A/bErdt2uSxvALNEpmJjYh7pUqhkTQ80HnV4P7dHRLSWk3UyrQ9jlgp/j5ioYpMR57cXwG1TP9ucZrX4zX1ys
# DATA vcZ+LDwULIyHx88U2LH9phBauVQc22u7h6inZXUFyjBAXGHM8KBip9ed2Td6bkIfeOz2FT8JtXjUcj3isD7XhilstRzZRRffSdOP
# DATA DPfPj7Kac+ccsS8b02snY6Kl0WyjJ3g3khFPsgL6rrbGg5Y/5MK34n65wi3ZXASMtcbuCDWlx8mdOPC415Gy3pZ999BIfaZsJKQp
# DATA UTtDRYh7uyOewMxbUn9jnssuqLuzsslbA+5y4bDq0vVJyJTOEV8x13aNdcCZ2AvtS68v1PsuHWN7DfrDY0pUYvZXjaUwF9Rl+lbX
# DATA dXcigrp6WQ7d3v0jcqHjwSGfFYNWdgIbqFcRN3kllCPxcyamFA6jEnAhITOVOugonBFHQFCekkvlY+D7WAnhMoilcFCVgLMJmTW3
# DATA Pdc7gWL2v6QWiZcqinrlGfL2hfY0mKVRkX8DnC5Vg+/zqp6/KWMJg6SGrQ6syD1u9n1ulbCUxfXVxZOxfbRVNnvM2vZf2dG4Hnd1
# DATA fUzf8RTAhxVxTiLjknrLO8VzN1AQxrYBWHsZ+TYWjcCkp6tiDDUxldRUa0zMOLL4rZtGcLHMt1oXjETVrlJ10ZQEpvPEwbu+GLxv
# DATA IaZ8S4VNxrWmUdQC8YBn2ILvAJUg9Rw4LoS+wJ0LsDyifhYaL6jbLXnuPYGXw0xYfXTPCWJYX/wSI9lUMnmDMctvLBQmY/CRzVaE
# DATA puA5ltQvhElqm9Ipuct36adJKIwI08Cg3ipSjpPasblgnMN9dXCWZK1ht0M8ltDinO/orNW2qusT2uMAZPjWSBAcO1B55zSDr06R
# DATA O85PWu3+QxdvthbCLLh+o4v/kV6jizN8RnWf/6d0GZ1jz+kBiNOoWQTPZ3Qx5jHqwpLa0CTiQuqehpoKEHbrqkdgd114g5ibVj2A
# DATA bjBihX2QxCe53wMZrOtneIhtDUdboD50+2PqK+4RL39Yf8IEmFC88aL2IJXYacXKdaDiUjRRxngUCcj9d+0naAVVf+PkavsVP7vY
# DATA rtDje2mkFyHoEUO3yzBEEkNZvotTAB7Uheg6xQZP8Q4JkYTsovZjU9hUEKv1zwkcIdc7XoKKABYDiLmaAR6K64YURXXirfONhYlT
# DATA DJ8yBQjCjQB86g7A5/3qUXgIh72LekIQhZ5awsMTsQR2I8GFTcUSvfmNRct4zZXMSStSSluwFVxTjFc2ffUTP8cwmrRn1CU6eQqj
# DATA 6aXyh0zJHeJ5lCsnvikk7TqBf3HeOLj/voCnv1fxc98wD+YBadIjg5TrJP3wPYZ77exRRXOCGZkGWxqheiZsTiwbzpvJtUuYA4f+
# DATA M8Ux3MBGkcv3sxc/Vzlgf8tjhQdu+lpywUHjTQQlR+XOqLu9rCQqHUU9CVNmSIY6nAQsecoWlaX+1aWlSeHAPdQO6JNSiRKKtzcl
# DATA Nqh3JWFvikbggF+O+BFHc2pUVHqq4lQTdsQLLbnWb0BNttOE2qazXVOOxPVEKpxMc6WwOdGmupcMIB3fS1YmUMJPB3a34aTKmEnz
# DATA lANXzKxBXpSWJaBuiIJlpKjHHPnQXqrj5+Qv3gpOtFiBN6Xh5Tc0SQbpDLn5PEFak2B6rzMllTIaeWuIykbKmcpo7lSpVRfOfi3Z
# DATA oARiyCzAZzmBvpMnWLctkNYDBOygRoSjII/uUS0Osx7yW7O82+2zEOdDBUH7W5G4fGnL51UV4n85KBFC/c/vn695qW/NPynu9W+F
# DATA GEv6rw36B3abkzbdSXxln7B4te65swgBKsWUHN4beSBCFttiwxSQRoNhDNxhsUqr3clJ+i1Z2PaWblMTFMG0V9wubmYbzV7bC+Lm
# DATA BSumK2JDEH5ytglBq/w9N9ALWR40TeJGRbkiZYIr/l/CDOEEcep5oUuomMw/eeQ7kNpeGBTcij8xie2L+OVfaq0LdbWJZ6kkP+QG
# DATA 6A8/ZNBqV1k4v/mkJlWghs8gOEU1glLSUQfqDkgP0sW0wJffynqf0MwxrNKzwiRfhRxTtWquuQIEVHywr83c8kD40jnnhS+DJt+Z
# DATA PrRVxW8Yj1ZJTcZiMrCm0M80TtTXUVnyYwuImgNXyr6ib3qycmeKCZrXAZt9mlgqwNlTHFGlMK5GHJJ3vlzOMt4CuAx1FPVrGx03
# DATA rlNSiqBwsHbVmHLC1HU94M9taGMUOj+m8/wLK3BGEkB42lDSTTo95haa7238IHIM/ke84aesasbcttwkiJF2PY5m4Jyggk5bAgtg
# DATA s0EW1Q74QNmZ7J/MNLSuyIoHE+C5KQvmreMKUE+0050RBtktmf/eSzfbwIS5FTvydx2ODNexT1z/aNiykAL29idTsl/X3TseJfvO
# DATA Vn/IYTcD+MMAMJH7+9bdbYKIXoH/pa6fK1UgNyF0oZfDOTvVzlLxK1EcWR0XqYoLbsAII2mqPRGjACU2u/kn3Z8Cyn6hW9DyNxF0
# DATA lGJ/Ew+JPYyXmgvSsBA8XYhR6gkdzA5rH8YY1FXMG0bEYvQ+xJ/npcP5ZrI8e+LqLvErx0G+yB/D9cOYFAOzTYVjK8XIKcN7BdsN
# DATA HwfscmmKA2j5ZYG3PFocATEMexf7YhqqYeCu9LJIlVEctO8Ip/I/yv/3ZWFHdaYWl8ENc26zPvZL9DDQZsJ/ev7rSiIYa1G1pwPv
# DATA 9B1AB4rvMh1012mrCH/PiFx97VlZcL5KVPuceH2WC7h2Xa865c1j60tLVoXvNb0r7BNBALrkcTrWn1t2oWCrKDaeMflMV+ovcRhn
# DATA Appe4PjHL3+G+Z66043fyhRe1VFEDPsjYITYbxEOWV1VsQc/OGAZ/mCTq8WZkYAhL+SDSXHdexYzQjQShXFkVuTTYoalHNPfhHjW
# DATA kcMSBcecGbm8R7bvmhUe00iR9KGTTAP1CGZMBSX3ow3aiE2R2lGdpReCRDW2wR/RiR4xkY13ev8CA1T2O1w4NSB2y5B1rhgvDd0f
# DATA dTurFRdOCCqOKa7IfCtfXnDuzy9dgkeV5NIlXcMkTKlecY6jg6AFX5egr4Mu+fmfwBXCLAf+1cT95rKqueFSVVm0DffxZJXUE2X9
# DATA zPOHnHCc0ffyGmOXnWSPSqsr5QWdFIH4rhhen/cFbPGtuzu772xv7DS31nd2Pri7fZM0/9yQFz1hFb63s7FNQRTWbalf3nzbfeXX
# DATA 4oELHln3bH1xUf2on6tuTP7KUO/2Qf3K2urKYnHt39++e2e3uXHnZvPm3dvrmxi+n56MRoMc6satZlYk3Vq/s3HLFNNv/Cp37r3d
# DATA 3Lr39q3NG6aww2GNh9285KyqWXk8WnvX6ihlvfvB5k3o2frbtzagdxvfX793C5cG2I9xFg7k9sbu9uYNM9et9mmHnEzUC1yx6Mqu
# DATA rJWD2j7YePvdu3ffkw3RfHdj/SZVG90XoqmHg4qRi7KZNQvtHlHecCH3PGiNRtmwRwF4P8SJH2Y1gqfO8OSXKWquUbv0WuoydCpv
# DATA pHxeoV6gNbJ22yOj0j38ZHxgyktiv2Y9CQiMquyo2zrOG1TllMS2VP/lBgGsQg0hubpMr2zigJ8IMSAECKQFPMEU8XmQKc88/qGk
# DATA ZXnlBkBSYiQF/+rnSsLfr6b3h/d7iPv66oX8/QiwVCs8rqN7j6SJEqWouWElu5QNyY5A7fgH2xiFpXNsOoPWGVq0YXBohqjh32jV
# DATA yrOra7WDq2tiZVPTovCgONLI8aCOZIWTuumm/bDswufIu70PhWEQD63WjWw42spO8eT86OFoa3wAdPs9gaqHnliv8Se8wV8+ki67
# DATA w76P685esI7RoWReVJLdswH/GayKPbGfo8pPHCAJvFjlXnxMmQVYJWiQ5R4jlAxCxn5CnsY/ef6MlNWstyUIp2fxhKeyM49e1YxN
# DATA 45z32+R+z3SokZ4Loivs6VdhD+9s3Pr+zu7G+q3mu7u7Wzv0JSzpG2trqwtU1fqN21Df+u678DRdfNAaLnY7B4takl1sHZ5m1YfZ
# DATA wbDfH6X2oSAZDI0xIIC1S26YKiKh4UpUs0P4Z5im6QJshL2kupNEmhiOe4tUWy3vH36Y7F9Hwx9jmOADIGuN114rwSWdLKIwsNjL
# DATA RovjXueRPmmvsB3nKEn/txxP+auvvSYfvpp8lMD9MkiqGz+G4VEre7V9fPvaa6nVEHX+NKlWZ3dQFNYL8P+zR9lhsig+WcRbkaNj
# DATA LT9JqHxSPUZsz+y0D9LB0dH1dAGmYt+eRZzeJuUGL/loMlq1Nix5HszoaOasC5JhEK3hv96a4uNhPzW4NghzwbA28m3QrDwP/aaD
# DATA VtX0y+8AwqOkXgSphawvyAISJ3y/JS8OdNt4jMJ2zNEZN3V1aVmTQYVrJvWffojVkx/CUv/1K1cqCXXFzYd+mo1aiF8HI1bfsb+C
# DATA Gt9JK4dbaVjqo/4WSFbG+MEk3qqP0bcBwYdfAWmRpGgsxNNgF9HuD0srK/MOWrQCaCJ77I0fHsyYgcMTaLJEg1eWyoetzoi3APFT
# DATA JRXK2jnN+uNRY2VJOoZ3mh2I6aTFJogMYBZuE2gRK7iAtrdbXZAzLc0yVaL9KPGWFF2zqoAVzhbOs9dG1j1Cx+AulaOGYiStoMFY
# DATA Udd4iaWj6EkhF291/CY90cA7cPV0jlCKyKYkGyRYECiZL6JDwOEJVFAbwBWlFfSmluAkYVeXku85ZTw3o+81kuXV5aXXV+Y+Sra/
# DATA UXgZ8c7aqRoIMB2sS6lRUMFi9cY4sIgePmsdCVenEohX8X9vb7yzeSe5sbG9u/n9zRvruxv0tHbpLfoX2P3gXVpRTRL7uOOsHzYT
# DATA DPg34XCCwYi6zbL0KVvUo4FSYaAnD1wENfFMyvNubWvjdhOH3Rz1gfPfpr9L2AmQDsrlWrtznOVqCqjXxNvil3Apo2OCIPQ05SXc
# DATA auQBgETems6yU0NNoMOI300+4vre39je/P4Pmn9zZekNIPUwZbDJb7wLQo3zJYgandPxqZVGHL/dvbUjoUD454Pl5opEubTasOdw
# DATA EyMxqMGt1R+h324J7xehD0xdTtAMzAQCyWBQ/Hu6MjdOShhmVAngx3t1Dyp1FPOyQYwL4QTUNML4euhQ1O+VSunyyuu1Jfh/y6lm
# DATA zw05gxkorSAIx6NSbbmiu1X1u4xpwVs5MIgPC5xlsBNqWh8OW4Mm96gEX7AhIhs2FdFoaKkR6wSObDws0mCYO8bZa/wJ0sFBlg1p
# DATA mx10eq0h7IL+8FS4bL3f8NpRG7e4GTe9B6PLfoyewQ7OH3pWYBzcz1RiJhuyF7ZLlckFJe74JC0XtqaGkGd4K3RLR+k7G7tABPEk
# DATA Li7XllHqeRemqZ6cq9ma4LMbemnryWEXnaVQPIL/w+yVJHOUy9NmcmVpCYlhh7Tf3AUgwg9KV5ZXlKWivLe8j3t0bWlp+mzxZcII
# DATA RI54p8VNERzu7ojUYEsQm+hI6YsQRrzKc8en0r2J6DDgFs27WTYo1VZMJJBbkBfUJW92MnhZzY8Jp/8PiYUg/DUnFkYpBaP0dm9s
# DATA kXMT8u21HwEbSyhHQJgq3GS5LJlb/iio/khkP1O5W0KKi7aNf+fUXciuELtbZYOO4kSUCIEGxZJR6OQd9OCCNsVX6hKeL2EDmqPD
# DATA Ae1+choTfqPZ7fcH6A7G8X+VBBmbJpp38Pp1ggJnKedG3bzZareHWZ6zQ0qKkkZ9ttQCdDUhg1QTFY79w37XhNPpAcWzzrhaBF3Y
# DATA EaIjg2VuWr6dxRbprXJEcZ+4Wsl57JOJcr4OPFosK5YKbPsZsRJf+bfrN47JyplSpTWGfiwR0V6qKzkWpxA231G6V4drwXnqsIfB
# DATA PKCo4Uyxjo91to11CN0uCbN4ZC6SesHUUF/0PukSdh/KzXJgjlJOIkSPz6WByXUUSfHykwfk2Wp3QMWYMmdwgZr1N3z9zNkQa7C1
# DATA Wk/tf5M3p4YkAKTk1Cp/PG6RxvoIBFhlVH8N3+DVYwh4OTk/V4Lr2sry9WSiPR+gOJ5K/ubvLyU/PLc7MoH23irV2fO1/NZrsYpQ
# DATA jcBcOh9smh8tpNlH3jH+h1vDMCJwbq4tTcmCQtKVBLU+0zq4xwmlN3mKWQidVEAS+vqZcNh8LNQ9ax2J1nh00h92RmfW/BNLq3u1
# DATA trbKtpuj1MyuPhSpJbHouRji2vBOgMlbsDaMOmnXlvwdY5eiY1dQRPgb0i7npMqwVRRra2vXF2CBFma0HmvOqZ/mwYy3sO1zsycn
# DATA VGWfTTjJ3yc/XLxfe5h1u1UCeGL1FQhb3W7WO84WXbDt11RP2QwOhPnc1Z9ID5zjeTbISEG8CKel07MKdPLWAcYxsOAGPbVejpBx
# DATA I+/E18bDTtJYW1rjl3I+9AAWrX2/unQtUSaPc71lJq8Nsx+PM9Q3DDt0LnDmzdkQ85Zsi8uJuyvOQzJDMwiUTV9ceUJSQW1F/l2V
# DATA dYAiw4wcaE+AuAKn+mGmBzljg8AJ9jbIud+Bgh3gLzX2wha4Izcz1OzK2Kb/1pdNtAQUfD0Ydh7Aa/fbGdODK7Uycz5wky2O8+Ei
# DATA TN8wYwZi8WR02uX3sMp9ir8xn2TIQDYJsh52TbII/6lZH7TbzROQaWBS/6Z6g+XkKqquq3fZggX8Rt7rHB0lre7D1lkefLWN0IvD
# DATA bFjd6nc7h2eobuwcjiQmqPrwJOtVD4f9PJcnTjV61/7w75PFRzgB6He/aJ+qw24HYT9A/Goe9NtnrKtYMgfjeDg4bLLygAU22PVL
# DATA ufceRYhp75GXpr/goExj16iLxK7FDx+M4v79WumtVywCQhdRO+udYcTk9fh59U43/meRz7gcTzydCwtsp9zcev9q887G7gd3t9/D
# DATA G0x3sdkZPLjazNAcmqd24Rt373x/8x20BVPbaRt2J/mJpgfDTpuB9LIeER+oYg1eCBtsPcWE6cQ221U0+wNKWHVue+v1shF6sdS4
# DATA 7toxHBVYcdJcqorSXmuUTqQqjdVz7rrAYdmqjAY+WcYP3CRVNF7h/pWrqG2PxyxT2P92RbnY2pEScziDylAs30wbI1m9ZVfGArRV
# DATA VSiAfmM2YXPrwdU650PjyARl/nnGiY0p27TkXZGUAdpBmn3FPK9N6EFkm6DPqHTECnNFVTYHLaiXe+G3+x7GVH+gHDzV96xstXdE
# DATA JF9sKVYaN55sQU61JD/Id8wpb29PDUpkcCjt/0359qr5FvdypOgj5CVbXR6B+45SNtO7WJPe+GZ7eNrbmwe/nMYqlvkOnGJnHrMK
# DATA HzOuG//6E2rXUwiEOAfmAcOH2WFyrJaO/ozOjArwoSzXziyptFJS4HKSNlGDEG5CTjA1u1g0OkHO2DPK38EzXpXz82y2sGprrwqC
# DATA 0J/qqNoimL1YRgudkbAoowWemu/CbXg2+JrTqmwF2lm+yzF5kRGJLfJz5cm36/BkH0/u4Xm2VEQIPlQQKSKu7U9JB4XG8xc/Fcwo
# DATA QpWa5fUKgmMLnUB9eF5N18sFCa/Vh1GvPqtWdmEkidFyXVQFHPKov7JETFMTVDUpbiWVGynltiZ+lE+0595tdJEbSUyKYd5bE3fn
# DATA Tl10i+Rn+eEoxEaWx8EVEvG25JKFrpWmAUo+ToHlYe5xlYZCSgeer+h84sXgwv64T+T7PsWm3a/VLt+vKelNSC+5NpEGaTRUsPVI
# DATA JZfSmL449KaS7ih3qvK048UnSFZCkhbp0YcO4ZTazc8VrN3HFYiPnaQoOEq6v4oZsLZ16AFmzSYeAYxQDCh3XI0eHNmQCTmfEEqQ
# DATA 6kduIRXSssubmK9xR2lQnEtQPYdFXAq/Utds0dfHD5vTKwjPpCqPEFYj2va68u8lS5Fkv34fzIdB76CC+Mxe4Kz/3vSnMGxOXacx
# DATA 3oinZ89MLLrXojltuaJrnvKZPaPWl/5QwxrUhmTfcb1OU7alIaTROVP3giMEqE+MDBC0H+OpCXVDDaueLKFjiDVQeDJZcPyYI0y9
# DATA +D6rdmZc66Fjoz6x6P8fYaYWIvs23lh0RzEnhfmZYVs9JnU/2YpIFQpc1CdsWSKUPwJdUTd5jGSF6Wr2zD2N06k6tlB058RWLxx0
# DATA xZMGAym6bEWcThe0tLMSXiHOdMW/KxUwIcLtEdG14tVC9rHGLrjObaFHPW2NZW2djpsOqH3GgnHdy6jNwSMey+T4yIciO+Zi6XaO
# DATA T0ZKNKjIddVE9VZD4tfJVQ+ek7sefreIPcBYCnaII4wGVTgbHYob3SK/FSwkmQrsQH88GoxHpdbweIxe/nbsduA1IDFDHEEnP2rD
# DATA cc98jZhkAxhl1uR6xaaIil31pzgQLF+xvIt9c69V/S6X33g0wCTfM3gzc6rQBvuZyzHzQUMRSXcX3UtcVDsZE60UWsW/w/ZULhtp
# DATA Mx+1YZw1VBQOSuUFvUC8B0okZx+1MKgZuagg16q1VZLFRJeGv6G4z/u6MJ1TxhgPiuW2aGimIZA/a+IJHo5RowmxL5M7SuEnw4Gm
# DATA DvuoWEWBlFLtIo1IW13GipRrpxzVKEU4QsrY+FO22D9/el2NjLk+J+WlEWUftoZt1g9Jj1Xr5p068LCgZO62XL3lvO2lnQG58v6I
# DATA /kt6CSpO4Xsn/Yf2cJQfn65vj/6iieC/kPLxS8psMla+fu3sgbhUWg8pXRlUP0bswFzc//QvB/qBKy1Uz9mTV7RZZBBclaUQ8Dpu
# DATA 2Rb10jb43R4NY9/fxMUJYWv1v6piCqPlK5iFStf38oLd7xO6m39C/hj/gLzdi0+iA1Oagjm3clGHCnZq2AmY9indsNZce0+U+cAM
# DATA WzAzb/DWsPY0K9xYRAvH0DpEOt2Eb3kAK2nxjG6vVyn16ccvfk5AvT/xFRy9jLV9JC3WQlqiG2usGAHs8+QmXWdWn+c7tIl41FcS
# DATA 8d2jaYBjyNdjaiFy4XmsojtYC/nX9Py8tkNWp5o4900mCOBVWrlWQQZ1qRxEE/lB7nYjEk0ctAdHfjjieivJ6ioK4jYRs9Jvqf3+
# DATA wwdvle63L5fv1+x/oDahMDLgMCUE14VJadyka/S8dgybZoDcEnpyyVwVrXKVUkCz7tBfXlmnDTTFZcnKtcvouaTwn1Zqq6u15ctG
# DATA OW/xLrF7SXz9HUJqf2JdLc5whelhjeDg6ghPYM7abtKSF29f6b7+KDiR15M767uy536H+xxVAuSrxRwA/FIsGTFdU7ZnpLNHwOw8
# DATA hGulqlIyMY3uHckQ4ue2eDjqw0TqC7SNX6ghwMOnriLkqUYcv9ChE3ewKDjUFGW1/hbvOX1ZmgMkPDX+2c0jZ/UO2rcnCBtPWi10
# DATA Ss0tnCjRQlMDUZtP7KqOtt7p5egZmnKaBriibfQFjZfiavYLEpQUGY/E1jyH4egmG45mmIs2SPrDHeFafGYbi/SXvp0pLLo51SB0
# DATA kaQp8uMlqlHLRNUU7LH/PxuUpnAyhSYBx8TD3qlPKbTuCR5dKv4Mb2yNoPESWMjXE6d6izBo24PKVMHY8ggpqARgPwkcTrFJ1xlP
# DATA REZTIhgUGBOEhhQRzIEtH4/6OHt8x/aPjtICQzORQuT4viJPEbhCe2oW4CuKRiRq+CnyIRiR+BMbJv5zcmmLBBd6yD8xPGAJaHGS
# DATA QVeSS9PzZe3tl63IHhozXg44wHooec3nEiCuDT6sdjSANaKxiH/3Ev3QPsiR6pSa4IadmCDiIK7VCDrWtJK8l52xyzhGDpDvj+PM
# DATA aCaxl8ZCW8Mm0YW7lHGVrgUm4xbDTwR52sjWP4dN9lsyM+iZvJ4Ug5PHTxSDserMljznrZyjUr6TPqY2Rn1vVJLmkGlP1uH81Kcj
# DATA 2LGB2bNLvvgFusdy0M4ZKUOgi8EuivukMEk5AvJ2Uophg2pTugZH0wElqY5taaSrS0tLbHZ/dNbQYEkU0cc+7VTaR6cogFbzHpPb
# DATA PbSwTC3QWQDS3yTQAuVdz+G/+imfBHpIrrYUbplq1+vUfsfVr62tqqed3kF/3GvLi2v85pL9ie/bryMX4w7+nSOvK4bM2l2yoxXj
# DATA gZi4f5/IzpCAOUN93UAyO/DSad9x1S+5iVoZhYfMQ053X2nM6NyvyZuIwso5XYPlcUxad8zk4Dkhz3k1+KZ8TBQxe6jOYnybQ416
# DATA X39XQynESHL77EW6aiuBdfwiK1bYpUhcokmo9DllPHvKWpVvpbumaxpgZo+iTmK5lSTiyT+/kZMbJrLBJEzcBGdhWo062Uskyotf
# DATA JOtbmxVnfZ4hoAUDkT5O/mbYOjNYC19L7iUJQSGkBQtNdPopjAIiFCRumzNgRmRSk3LAEq31fnQOpr34iQ5xjvQ/PFrXlqb21nQW
# DATA Cs7TsYIIhzk3Gm/4wo2nR8bZESyQlNkRS3/mya8lz//Zz4/k+I5JFAfuVH0ca1aCLveujGTm9kF8VboUahWTo4HQ11y/eXvzjgvV
# DATA Mh+9MylXIgy+wbMOUB08iOpiiOxirJtu//iYdRLnlm8y6icY9RhlmoGCqz0HGeJRFd3AsdDqEiG24CMqCo+upOJjjXrBvspOTtnu
# DATA 8fW410XpMB/1B4OsTdoVbh6zhfJfAWhSoYuySokgIJJtG/13ElQz7nZOO+Iw3etLf8/TvH+EPVteWrt25fWr0KGT1rBtHkwmk/lA
# DATA nUG+UM5OPHThAhvCC2a9BwwXTyDZZkkXE4yMfZCW96P6XQrebOw50W0SRlQnTjL+2YN+d3yKIP8CmFnlcGd2rUdneoOjyUD8eX0R
# DATA VnkRRrEoDwpqbmcYbpc3+72GjfPYPhBP9F6b8OwoE7wkjj2BAzo6OUsnDgQk43fO/mgS7Qa/PjzJgLU8T0ewwxAwOb1x+2Z1592N
# DATA W7dICT4edpPqUb5D0R31xUX0++8iU45Tt7zIdVCaDLIJwJyQr/sSKfzEgkybOmf0ytGwQ8DMV5kDHY6ag2zY6bf5LOQ2lmVIUwIg
# DATA SYRFGmB4H8MNppqAWDYoRB5B1Kb41tKYbfXlN2rI8r/kJmPPjpNTiu9opFeWV04PuDaFygdzvPu3OMx7uzdwHc3+Uj00URsWYOuU
# DATA 5uZZwMFxs5Oj0v0sqd5LXnvt3IG+myTVtvPw5tuTYDFXZ63lytKk7MTj5QVzzSdGDk79jdpKbaXa6g46veyvOOy/3sqW1lpXllZW
# DATA s2vtw/bh0dVWlr2+dmVt5bC1ei1bzq4APXnjoNW+du1a9vrBytHBG28crqyuHFxtXV09WFlGU9m857ZoYsUaY31PNiUx/sCxw7/4
# DATA F8fNommFUbf4KdDy0+wU9kx1QBFF/C6DIznSRiQM0uF+4W+va/IPxen4xeG00IXx+uuv8yukbvjXUuGAireJQQOuHnYJm7aaz9Gf
# DATA AV42f9ousUDDLRIIpWBKHRJHRFEdkCjxo38djXso5nueu/Z7ZuCKUQ+Lv6SIWhWz7r8InM8inzYUS4GOUcFrRAG+tlTBQNhJIQiz
# DATA 4g1twYGN4+z8+qWwTxqiLSY20EPN3zEKm8N/PWNeMY1C9OZ7Nihx4Ky/H6cF4RqFu5e5lsb5pUv87Z7iY2jvFYYN1GMxA5ErcAql
# DATA t79XVB85wyNO++O8j527GMsRrDByH8vRYxtnEF7uop9++kmaIZy6NE490qMMjdivyvVvxoN9X1QhRcIHvFquIZ5cadh4U/lKZY86
# DATA o9Kw1v/wraX6crlcOySbeKnslYBXRfTLoTJXZlGZ5ZUIY7HiMhZyQyDtwSOO6Z68dLiK4FgE0lBrzdxNPIe0R+yEy/rIesFZ4bcF
# DATA p4Lf1ldqy8u1N+RqDLiId+7e3Hj73js4sNNxd9RBuzqCgiwhVyE7L72G4ebYWyAfdVYqqj8Xx+3BNLYizgUHZ+QGdpWTuhDKHrkw
# DATA Uv8X9SuE3qvIjFRxUuuL+F/zTHwyF/lf2xphNa5yb51bFVGSLq8aP3GXDpA850Atk6gksZN9qT9xrblBTPXGf1lOzJhZhAFR1BJG
# DATA Vp118nv7ljsIZdSwTnEkz69TiI7k3DKRHZjUSPHWenkeVnjphsNHa02MkexljJUpmwOYB7UtopHIaSUJvgHhNXc+6h8v5uMBrg6B
# DATA 38e6HFJutEct4jwo7ivWDSF7BV8f9oeZzqoQ+xzX0S21H2dtSBmKaxjbR/uBssvXntJdwCA91vtyKAWpfbuvoFyCkRHwXvGSjLo5
# DATA ntWiC96CLiqiXPS2vlxbXQbiZUhXbH8uTGO7Y9Cq03YaIxCxZ7WhQwwrQP5q7UXxu6NCRJGmk76XnLuL1jr7iFywwocPH6oKY/gK
# DATA 2Mf9SEyEr2SNBKJF90Fk1xUDuvqgYZqW2jW+LOGefBuJrUxfZ6e2CnJbhdsykgYdeUgv+xX+8qv2s1tRsqJIaiueROHhBI+zbtMR
# DATA v2JSpuiCNupONFEIW5clYcmjM56LR2dhdzllVj1RxpK0/7CXta2ekjuFWqzynMpAcSywueZ7w24eZgWaill/IbHQzvN57rS8RWHH
# DATA 4vLgvuGxB8z9tMPrVLCLACn3EFCX9+EY/qzhf9ZK5bIXkRXNP64O31QprBzhOpzx2nC2DdeSweYuBVXbYO23YxArc5FNNoh5pRwz
# DATA 2QwDTz02XCz2LpTalkK0BRxnOPf+ZAPsdGuMY4pV5rFyYfMuCC+2H7PFxNJr2HnhdCIOO0MRovCUTJyIfE7qFpRicoTdLHEGQzyL
# DATA f/3BbtNJUoE/tjdubvJflJnBzq2Af6uUCWmZnJIkjPvczV8B5W5ubm/c2FW/gvwTlVgCCXxoEtnALyfvjJs2SYGfkDDahCsO5bim
# DATA l1rHzZeXq9S49ZifFtpYo2fCdiaXmtw8avXQ//Nl8uVZ3rMXypmn7MQXcLH0Ha10tigVRRlFa4hGUh7CAaFcBQU5s1QqbR/YYWoS
# DATA rblzJSF4FwaI+aldKl5ClYn2JXQScgdX1Lm9AScLxSHpKj1SNL67M+t4MlVRSZr0DJrzpMbFJblVWDddlHM9OAFhrjJPp1w2Ptq/
# DATA YpfvP4rL91fksflxNMCUYrxoQyAHmOj4LuXFeUrA9/bacLbzStI6GuG13ep2+w99XyfpbL/bRlb+obe6XEPZUVCUqLqynWQFZwdq
# DATA qC/MPdnB2sDnHAb9CmL9PJw5l8//b+18B/MkqJ1zzKI1cSSYIxtLHqGcjOUQ7mi4AbJ2aa90yscBPRcxplN+7vTHw0P7wc0MPa7p
# DATA XFpPtz9IJZ0vhbdIZsnb1BycBPIbVTPPzHROC9DUPeI/zBLIb2v28ewN+13MXZgedHptEXjJ/N3PazLv0p+N23fWb9zb2W1u371L
# DATA Z5FsmVoggd4aOznJRFw5DiklU4HJ565eiauq5UfB/RGCZUYmrgL8lgKQ1TjtOGD1TKERywdc/V8kdzHAZXSSwf8NMzzvyrI96LZ6
# DATA wI+KfCAtnrbOkoMMYeCydi3ZeJBRpmtOcicVUkmKkm0ddLoEUyBZrzh/Dbl8sHQLZ5+MCMgGEsLPqC8nroMxCl6CbV6jPzWXaDTr
# DATA tk5IIY0RYlF4YKemGCbnbBg6rgRx7mbqw3OpS1qrqSrAVGwU5IB7zzxd3bcDGiJJ92KYGaqpvZV9tX+I0QD2YnejyYzL3e3NjZ05
# DATA 68vpmCpnEK562ZOOh1kXju0DyhxLxc0JqKl3zVGfD5TKi2xn68b7y/+wkzfn+pauNsdVWGeWkl7h2qKjmXpAifBy8ita4ThSN+ry
# DATA vrGXVEnqpgNR3WtVjxBz9nx1BUMw3dowClrqch4v0zUcX4E9tVD74VqEp5h+6X1r7SIm9AEdiJF3Stn9GXsFUVhEMf6Cq+a/w8f3
# DATA thhBkLl/GzYrrAVZFW60Buvttvx1c9inMOCtYecBSP3oK7Pv3Gje/WnSS5LrbViXd5iAztgXjeKb6sk5pUZoDcogqg2yIW0+nDp0
# DATA 8u48gprXQTKQZMEtyuxe8lhZBJkPCI3OcQp3jYtShIuAveELR/qF/5jLhn5ZV00kIagasdBJVVFDV598BKybUTRP5qcEdhM0lcVt
# DATA VC/cBtTPw5w5d7BDLUpeXDDqpBjyJ6aCuublkH2LnzIDhlmgPayThhElLFEkphEVOKYUtFTl0YKhsruO17/124K1hLuWM+sQcYnl
# DATA P/ezLc3vmSdBsfq9Tp6Eu9iqxq+n1uodnkSymKGTu5MAJZkn4dKLTyXLHPsbkoHd9U0Wa07pggJleU7Z0cuhzlPs5VynRmaOF0EB
# DATA nMTqMg7lUhkg0j1TD3EGvgHpxCatmjP1xm0ztQKVcdhtsQAYkTSt3OxKv2x/akkOpbZhrctBOBXlOLZLEJFA9ArrIW6WUWt4zBkK
# DATA +S9b72IVrQ0ZCSNdZCX7Iq3bfEZU7rqpympBWpcKj3QvijkcS7chIjcU9a9JqaSRODmBHVkkQBrR88ofl2doERRfjff0o1GJb3KX
# DATA fdQr7YY0CWdNCH60KvRAEC+obQ6iln64yFSac5P2ZeeL2OWImHYBQtLg0GzeVgKdQN/V47xhyT5bZjOqo8rl3NMrgKDyyjN66LxK
# DATA bqJm/sR5pqTIaWk9i+rbiUxFKTYXr3gfsiRLzkg8A1ZOndhWd+qkuH7xhGOxTwG/OW2A3MuRg3Gk00IVSEGY2u+F6YtQJU3N+DaV
# DATA vbQQiDhqj9YLsDKDzWrOSWTblotBsywlWeQ0UhJyYpxVXfvxMz513tDj68XHcG09UbmLkDXmIJKvCYjZnyi+EoTs05VG+UyEl4b/
# DATA 4+nzulY2WO6NxLZ7ldK4lIF12JaN2kkm2StxF5EqUF8bZKiTv/fSzTa5e00111EyRn6Of5bJ7Ddgh6A9cdMxpLWi2fI4gQ0VhId9
# DATA TEBGwvtehMxNufBwMyla3LDpnLv40cunoDR6n6obyHEhUL2cQbc1eRMAKpwMa6QFF7INGejcy8r8dM5kpZ4oXZOiybwuQhHReYv3
# DATA UF1GbJF23Ap7auX2TcW6IrV+pg6r6okD3YZ1AVMKZztHSM12toP7cLc13Owd9fGGQ/+Ymvy2QNaaZKzKQAyVpJUltBpVEkzhB/Kv
# DATA jbnWH7VQuQYdoeSYUgJ61zSI9qqW5sHZiGZsCZcOq6yho7iLWSwPkzeT5aWVtUuXVmhfUDPw6GpyST2PkQAco+i4pCcmryeGY2ft
# DATA nNRjeesoSyiOw07Hwl/UCnuOGfGwIwbsDLNBYOKBR4UTRAMK51MV9Bk2cvUBymAq1iW9Ro97426/d/zdNKwqL2o8H7SGeVbYtiRI
# DATA pkIJp0SA24VTYYP8Tspj0nGa5TrtHA8VT8ZiFJn2D0eWJNWUltCxJ2udVvRRwNVp0nI2VvQGWUWNPOZk4BfLS/A/6eOrr776Nk5M
# DATA wtkvWPfa7R93DmGX0WZh6Td5OOwQzkqnN+rTxqGobYwjf4Cdhm5kNahsweE2SfCyr1p1SA6JVjaSpQWdSlCdwT6c8hL+1T/4UUMN
# DATA j92Fhh+lNNIOnNGGf4gJH0CmxVNfZirHYvCaaRz25XIjWXYhE1uc7ZU1glRFjWRw1nn5Sgiu5U17ovG4hl+DlNo6ADl2PMpYVE1r
# DATA tZQSQLaChHdmB93r0UHthaeaUAQRywUb5m6kUahT6UUnZyFZMSb6MUM3JXrC4JFs7vKUXulN3IsRHKwn7I3Uz2laGRLYfvSmtYuT
# DATA Ku+Zoh5YZC6gavogJRRd53bDkfrUbYupxXA+S5dYeRqbRltw87S3UUFpKknO8sPWACkAbLV2VBpzp0wWL4pFbU3hNIzkez3NxBtO
# DATA TeW2dymR9DKCB2RPgptTemkJYRKQR80FCCGSYXqmVo/pBJxJa1BFy1fj5v6UfuB1ezIedboIe/5hc5y3jjO1mrUjtB99z9mhl5Or
# DATA a0XXrwVRA6fj6KhziAl/MBvWh0Rkgc06Zexb70DbdD8qf6pbWa4DOq/cq3A0/I3Ah19gQ6pkxvDlKZx/g4ip/vcXycajw+44p8KY
# DATA exYP0GCYPcCZTtpj9jpQZz9njBPkRNUFwm5GC5F8ttjlirOydBekjw5SIu6M6lWfuhl1eu+lJetM6Czjy8vLbEpZ6l9diqCZs+GO
# DATA WfuirWfy/erS8fN20MU8mJa1qAUyYgctNPJZJbl65crq1YL0rUJvqJbirKyFK/kQZmw0HPdwNdoFaWl5Rmu4NFmJGoqXM9NSbZCR
# DATA qaCs1HcE++OkFHmd147ys95hSZWDSez1FfKfRoqBG0y7KQzOYlyPpT9W28ahvfA3u5Na8I2D1NI7k1MECqFyUFB8oiyPVXE7jQIm
# DATA b9F+xMrRdI6gvw377ebWBj3PhkP/uXA/nVMKGEeTdAvNSoSRPCwtY1yXKv5hp9u1itc0gqJ2cePnJBnKJBMoEBTRBkIH9ylAg57C
# DATA T7qYxhVHT2IhOW3QP3j0YZfhFhwPfXWUdElextCoaajWNvHwlCnXsfW63Wkd9/pw1A9zRidUhaEpPlzLV1evrZVr7YyyIqfj0VH1
# DATA GoY/YFdyYB85n2cabREr8VvUfseq3MNWZ1RSONgrFv0QWolBGzf64y5zVkcdzAR+wnx/QjyePQajb/TeOKlGaBqtLLmGb+Mm58S8
# DATA Sm+0eiR0wKXTPaODZd0917Wzg3VEgKhTqGtbIVVRX0JpSW901Dp1M6A2W/xATopyfUTfYWuUonvDRrv2ZqXNfYi6NntvWBDfgz7u
# DATA mvjdVrCz7FfBGjKpyXutQX7Stw8FaUmh/+New0VNZ1B9LtQooFE2+tLIU2X4xgnxMFlPBMRBbYvT1ocgL/KFiegRlPaZWTfKfd7J
# DATA eBf9eAzsEtR1mHUG6D4j9R32TzJSFqqx1ZJtmDtCfvkwywbMKkdWvts6g/8CGe6PKZ8Cj4RRM0nBjMjxNnE1iJpqoEp3t79fYf9O
# DATA YcLmBZlXh8t0ygH41J0RYqEhPMWvyFK/bbYFk9LvWWK7g4quHKfaNsltj3s94oEC49m/aVxjDXFM+cML1c/fOHZCAVSx1LGUM0J0
# DATA r58WwZTwIIzyc983iooO1ipMytB9bSvEnyi3SFZWFvjoobDRxq3rFVuXK9r7l3Miweo927cFLPYlBRorpJ2oldWb48fTFPypmYmI
# DATA TKClAMsZzc6bVHRSXT4Dphg/2FO6SNjlNOX80FWLuyz5VG8lo/jFyReFbIFbDde3H/UmKJzVPxLI+2dzTJ/R4wSTaDn54jS1JeWk
# DATA RTSdcxbwaK6SGmsoTNvwFwLnnOZGZO61ByCmk0SFAsW4k58QHUxaBzlSu2523KK8rehp71ZmtjNdaMxaLSKGAl6m8CdJacKy5LXk
# DATA TobJefOH5MtD1LJL2blrvrw15dbXdnkaKHMallEt9rrQi/Vfw8QVjlH+WXRxLZvOdXaGQtS+r8leJpiVlHmTcGU/ngF3HdfgqVNE
# DATA yij0pVL6yEuyh4bH3f5BKb2Ulr0di7o85LAQDLyLa1YKhFmFLe6QLJy3knqj3T5cGPLytImcmjSAIHX/mLz4B/KO+AM6QzwJ5/VZ
# DATA 7NBMUSlqrQYOGtaak/9aIxQVHEuoRRpGUt/apgBL0Vs44N9MMfPxjnjy4hcvfq7MhDHHF9pjtCnIWdolyN4E0IA8WTxYLDULU6Vz
# DATA 9CzSPgUxGjuFepPp1iHTZPCf5c9UrhBnaTkqDzOF4jjMdFywZOSp0Y3i2AdV6CHyKtFvnDPDPB3KUnhwBELZghFG5UqnP86xX9Zj
# DATA oGSoVjkLThSxhsgxlEzNtk8Cv4/riPndnK53XLgpaWz4l3QZHrFh0lXadY6zfOSVZaSfSOmCZCGKtbi6NiGBAqucftC9m5AwtRXd
# DATA I2w8RsHj7JtAXr9ir1G0fP9WCKsGzPwVYuAF2x2dBK3JoGgqCroleKxFeLf4aNgi5J/I46rKFjNhmVCtGs8PpymljXsw7rW7CMo2
# DATA t2uk3atXZm/9RVSJ8JQWzug/e9PyVE3KN5x8gNnZZyrd7BPOtmTdUujCQb4EOKEun/f8MeGQYzU/o2dqGSwQQkT9o4qeoFOaySgt
# DATA 2OdP3OwHTgfjG0ydUNlKFh2GU4N/NXmLeuWYPZ46Vf86V54pZ27+SadsgEEThju8EPorl5G9CXUapn5ODDajy9oJ/1CsJH0c8GnE
# DATA kXQwu6WlmEZX5WTQf4hyXz/PMUAJWavD1pDNEr3soVUZCwmW02WyNT7oAgtGLM/Dkz60oMRNZTps9c4S0b1g1EHN0uhwLR3GXbVg
# DATA n5H1RTR12rg2Y0FcvWEmgnvFcoGwP5MoHatBSsbVEPdqis6qk2aT/hTfedRdYK6XjE0Gdd8CQTG1pOWC6SfdILZXwV93m9s37965
# DATA 9YPkI/6lOHf94M7d79+9devuB+6WHMWIr1abmia99KW+EsX6knVa9pes7yCdbxMkfZCeS3LpCCx3PZAk/6TwIDGYD7r9s1OOCKQ6
# DATA JZRviix72hp+SIJ/uq0qTv7fj39NjIjKbm18+vGsKXYNDtj9niCrCPaJig81Ep+Ve7DYaVbnIHRNyjrLrp3iUDXFjjDuanD8H0uN
# DATA 1h3po7vja+VcRpwQPvCJFu/W0P+O72GaXEYvLoS4ymutNoOC8AExh8gyTXPOWbNui1TIpC8oOe8ESSaWAyhsNfalQKdi1hfyq6LF
# DATA h531/F/I9QxXm/Hmf8IuaGEoKBb+77ADEDz2Z0q6sW4X9Z3dvp8CigAOJIWQeNHVEYB9L03o64Ag2d1QABD7+7Fa4TpwcxTDbfUN
# DATA +ed9agUcTm+MyZie0PK+k/NNP7fCmWk+L6MtJLFDv1CeIc6d1VFfk9pKBlzV5+jpdQ+kmy4iXC8lJcazzNfEimK1jjNAH9IJFr9E
# DATA RLq2brZaopDB6ZaEUl9RarqPWeGjIOweh+0i1N1TIOB5Uu22AqQUcXX/IxT8LXIJ0Lh8QmOpJMZfkvIcYOco2wEGhxLenYQQPaHt
# DATA 9DUnDFepwp/VwgZT3osGhFl/gzLVM6mUE1M9Njua/RXxTChQsXI4lv+Lckt8TejNv/DiD8gLFqoMK2Q0pbA27ORT3pZ+LANszrCe
# DATA YXYM4g7KD/FB82nFKsjX9rAdPXTwMGH1sYo4TwYUY0W2RqH1eLTGsKJVgwwSP/j7kVguA0dWieD3adi26qCV5w/7w3Zt9IjQ3Cz8
# DATA oIqC+qkwOk9FZrEiwhz+gSA7btyXS9zY5ycUEfXp0Fg5Tqh2QCSpHivogZku4TfEaF92I6qRoquGWXwtVKR4qdgy1MR1escNMaGV
# DATA HTdUIsy+boXziZCeAaQDOxUyHvDvb97a2MEZDphdM1zrcolYR8joTmZqd8hsrJXZcK8V3SiuE7AD5N1Tokknf9n7ShDv9NrZoxl3
# DATA zotfVJDq/DQxLumabBH6foyQp+m+ncVQ9jBtT0YsUIiLjkUIxIy2ccc1Bw7dqU0tmLPFUyZQNCh+bYkwylpoXujF9yyH1EzGcTik
# DATA uOBPPJGJpgoJutMTXkVThcPWFUHfwFmHeX5MGKOPHd7NbApiZgrqLbuLXJjMka5TdZdTzcyMOakdTBtWpip1n3MA/r7Ph83uXTFP
# DATA FE4oTsd/c3cRXmlzz4Qg+XlquGPy7PYGZ5PD2wVeR0RBjrNZPf4NX8+05/8xgjZbF0bmOJtrT0zfFxasrTcxQQPzbg5/gwRNRPYK
# DATA N+ZxfOakywk27Fpwdy4GgExwNddEqFWJvvfqqyvuzTLzDIcxWbz+0eMsC8w7YtxTAAntdFal1gYIxnGB5Z5nv8eXlXd6rM65jroZ
# DATA deEht4ZoIbwuEu9q83B/ZA2Wf1d8KtlaPibtFA0toY+eqqRgz5+FPKNq5XthjW8uslFLgE2rlxaFjcZ9SgE+Lm8ZTUT2/FkFtVFa
# DATA d8dfPXv+BWv2WWp6GtXKhZ1FRkjm49/n4EcZlFd2vxLipzGenHGXED30tD/mRnAqfysl/6DjUJ0kHyGb+xtL4HgqEswT6NvnlDwH
# DATA B845U0SEIEnEzJIIhMqGD2y/0m5GtXfAJijwgRc/rZm83EQHUG2o+RQrOZ/wMIpWxLkX2piGe2FVDgGCyqklh+0hOYse09+1dUlh
# DATA v0VvtCYITmyj2QQevNksW1+iiN5UWe9LaX+QDVWY0eFJH/UiDQFpRKA24oVRWdgXRPzRsNXLMasr4QQij1MVdpu+sf9mFEFMvo6B
# DATA BCrDcmtIbDW5jFQlYL1qQ0wxAjMhKOHfx4zBzMQtpVwj+UmVj5Kkau4cnVkPHJKFWIHBQ0GAD55L57lr48GxSvGJsKSdUdXKD43Z
# DATA WVCrbj1SCNJVKw8tGqssrwlqUFSn3mPlimX7WAzFlUfXxNONDVWlA/ZkFbyWzsdfqnHwW2cyRghTqNfSgOKYdVcpVlnFqJwhorus
# DATA WlXxuteLCqiAysICygVpajNGZrS3s8eLF7dhLqKprWictuLOnhIIY+F7Xvji97KxOEXQ1L4gAn4+paahODhhEOTwOG+gUn3q2GCn
# DATA TesYh6ea1SgsaZ3pqhOtXVDenBuxljXSGT2lXQifVQl/BT5skVWtkdKmbnI63qlNEhZt/0+vA1Elq6eMKmO2XVH2xX1riLmXCm1m
# DATA K5L+Q1eAUO/Fi0DfCSBn8CnlnpyzWQWZ+bIzhJdJVaF+vkQlTLPdzVE4an+glPRpOnmKXBpzbkPnUz738/XS5a2DLi8vzSRCdL2a
# DATA /abyoqYq67ez0/jt7JW60ExjXp3it2haM4Kn+OxLWfoHS1sp4PFXTXMkBviRr5oC9wv6iDFDvahmjTfiJbO2PlNBymIfo4cIYIhR
# DATA e5Sjuuwpp6zPtDnNhzCmpjaxywgcG+Y4V5BNfuB1LOO0IKMIcTTYMdFuWZ4lZS8RMGUNlkTjDivNUlQpJWgb0neTP5iFxWkPhzGi
# DATA yWSvtONP0XtMwQ3HF9FiJ80iopt2UyMC5yV/MadXKUxH3Z0HZe7066okwZrP0WOL6amHWyuo0U8IEIe78bvmr7dlVMOE86isQ2SJ
# DATA +TDBCHnMwF8BKVi/dcvFCnMMmiqZGonGjARivx4Y6DNyx/cxmPVxwSnj/pr0sNL/aFoUB13A6YQGtzajiOYo4ERwbQQDo0xwOLpp
# DATA o2wzmpsgNMw3m+hqEUswNyc1cBfRmTs5k2ewIygGRErx6er10+mb05aAzPTygya+zDgyo2YwM6bW54spF9rsAudRBAQmfGIT+B7+
# DATA Xh6Uhdh6XZxzaq0iyg8VOzB9mDHRy7pTIuEhFyQaU4U4SxEgxeyYElXMHfZFFtGVWq0cmzk0NmrKi6ZcyXnsEgypJv2QT8ztODuT
# DATA kKlJLbcmF/KA93qpPM+gYloCa48WgotPHaLZhxe7eDxlgH1W8EVTXjg38pRFLZrj6Z3w9Q+2dYk5aqcbF6EDEUWBT2OUD0rRAbZJ
# DATA ArNdhCsi1c238+iJNKd9awWnkfXnFc9uZeiM+cxE/7ifylYMs9CZjpBcXY4QMJGAm7ENZENbOyQjcJ+fNrRKMmsEnkMwO0V3eoPx
# DATA yMHRIQ+kujG+ohjKzrh1x++RXsZ5So6QM8R1CvWlmBArqVfRNpumsHKytVOpuXbQXEd2anNyeufbrr7IMeuYFqrXwnPLHXCyi1BR
# DATA qxu0GBXrCEq/Ztj3EctwxkS5ulRrLeh5k59fiKRo1XF92u5RpUqzuAUrn0+UjKrkBri5Z4w10NdO76GUbkrpaT0NaQj9kC9ndMvo
# DATA 130urIIZHwiXSRWJbc2LzqBklfP7rK9r+qkua7Xzg7w6U2lDVEqOSO/X4+luUACCgV+PO+Ih76+tiVazNrb2/nzCcuG1qK0cU7cI
# DATA n1woVpp2MjXfyxmb+AfDzIdzi4qoGfslVFzVfSlD25bCLErxJp0uli/SAWVZmbMPKhXvt92NmWvltDVzyTTxnENnMLNpYvqxyWKX
# DATA a44H1UlSNL9iJVSa2gdJ32XWYBbD1jmlBMT5mUEmgL9r7E3WQ/mhtGTlkmgSfW02rTMmscXloE6ddMlFJ13kbHhTXB2s8J55QJox
# DATA LPtLcumkbMZh1J7uSE0cIehHaVBRCRedzaY/M13lIFkXY+i69V4Hw125ElFEqgSH+LMUUgA3vZamvrGcVsaOYHIGzJLIzEc691XD
# DATA a0A9ryROgi6rmPO8HOiBZiX3ArGXMtJQuYfZAdrBSwP/5oDpdBw07cujaNOzfTm8L9VFQ+9LczEQOu2gfTlOJdicI8+aAqdgEVGL
# DATA ZMOOvLCbodtFJxuoMOSsbrTXt99F9k50n9kP7axtlUiutOL9Ei787E3zLdzlbhUbCI63hWHjnDBwRjVz8CvXX45bUD4OjmgRpGIK
# DATA 2LS5GTilbtU2yyrltEkDhf/z3xg/d3JulXTv6Mz6bHrujAAIXlPSWTJdWg/oguS4jZHZOA2JfRDNhqu+wi1bp1w9JXNPhqX4aOsM
# DATA n030uC7Zr8ox3XY96QxghtFuUusMNP+vdWG41Tqw5S20iaJJIgTbBT9gKDAIqKr3CwCq6cMKpeoJ8/MUhQ75bBicjwdsF3iA+ggO
# DATA J5qGPs41WGFHxUIveepcwFrn5eFUVsO6pxpL2bhat2jzJFwy8XewEZWiWR6l3Hoga1iVzJYbFhag3SZtpWaTht9s4iZtNmUCnHg/
# DATA 9uNasGC2QiAnxNsiHKb6NPZMnfH/9uLncHh/yzEzBU6BMyNIqDmgL5RBHBk/BqmwYLIIdGrnLB9lpxuPOqPSsjOI0vu4K6j3leS9
# DATA 7Ez+Qnh5+fPujvxBCD9/vXP3zk2C8KKnZTuWdZOUWJSuq9M77I7bCkGRcnDl9aRHiB00/mSY/YgBiziGj8J5x91ugg3UvuPpqyXP
# DATA /81E+r74jOF+BH5FBxxVXASgX3CktEWXOfbITVT34heIVHeh1fgv//m/wv/BUT3o4vULZ7E2OPtO2kDEjqtra/Qv/M//d+nq6qr+
# DATA m54vLy8tr/2XZOnPMQFjDO6B5v8XXf9XX30VTyOQWDbmq7BjCvNVWQNZx9lBQNNh1s1aOUKwcXT7cm2l9sZKbWFh9wTjB+yClAA0
# DATA GZ3AZUNQlxKcRgDFnWNMlnKSdQcUA3eCNAhBVOFtf3x8skCFtFyW7N7YqjLC81HWQgQ1MqRjfL7pIyqp8elJ60EGvcswqgXt1u0a
# DATA 9C0bUuh/G+7lA7yPEQWw19fOCIf2TUNw0o+ywzGjkiCqH7KljLC6gCjfs+61gAilu7PGcwI3m93p9M9EtpzYwMMf5f8B5//1q1eW
# DATA /fO/srT6n+f/z/G/dJxnwqWn1xcW4CDko+Q82Rp28tPWjW6HtAH8K5lQMBUd61L6VwN6uHhIZdLydfn2Rw9HdjHkaR5mB2zRKesW
# DATA dm7c3aK0bXcpRSihTP9dVtrjlGs5nZy6ylXg+6LndQSkBA5XAkJUprYgHkfe53Xxky8ugPICVLOPPTwa9xg2aJiNc7wdS8P+w7Ik
# DATA mFMJzfsPk7/8S/ynJvn3HJwGuyGKuEmhtFGb4WfZowFM0PqIPu0hY/bRR4nz4k3KMXwT+f5yOfg+PwTJIq8BXT1G4AOohOdUPfno
# DATA I4exn+uby8myGpUUFTYzd6Pm6pzdx+mU1IQM6FmJvk4ab0arot9lmOnJwkILkT0SPeMgaz7ooEBT4t1VoTQ5KsmsWgNUkr6y+MO9
# DATA peobrerR/vm1SVX/vTaprukfq/Di2hutg33nifp7eWXy2mJtlOWjEraC84+5ZKyJwxwu/SOV4vYV1jBiUpkUC/NjNXffS1ZXyoht
# DATA DDsD102AZzd7JP2re4ovGPiuDYem08J8d9cV0ifsG8mePnUn2eWVLyuKZugymPC01VqDzi6euLyGeHz3ep0fj0F4TB7iPViH403j
# DATA nSQTaXxxMdnO8jG0TSkckxZd2FUS7BQeYEW55mBztEfPVA45zIqBw+kjjuowe9A/lHv0KBl2jk9GeU0vm+4wbLNX9PlST8tqhWny
# DATA /akUN8CEaElyeNLqHWft68o4TNyAzkblgD1wnAAPldMfdWE5sfaGmUFY0IIpJJx3nD6kRXWrh7w3cc0qiTq1dXNo8T+1Xv9hCSOW
# DATA lpeSS8nq1Svw32tX1+ieQ89aOhr1ZK9Wq/EBkmBBZ212kYXqd9vJ8bAFw2Eh77A/hJEP+pjVBTMsIwLkGNgmWAfCPNdIkTVYW2Qp
# DATA VG19Tg3dwt3TOtSAkYSK7Swy8mAd2qcjXmoao7BBsQVVf89FPKx55JUomH2l+eC9e45zPqnQSpzL7FmTN5k4yyzEGq6kGnKcpXNZ
# DATA MrjzhrhsdSK8iLfUxYDJ9a1NK3au04LFvI1WnqNuvz8kAspbob1OiagQvZzSfy/TYuoPoTsFFP6t5BzRNluoY68jPH02SWBDQcGg
# DATA JfVx2NCknEwqljstEqEKnOlW97gPB/bkFEby7g76sdAemkJkv98fbjJZipJbhCvutUlzaVPe4KE6UIfdVuc0v24Dr0O3+CniF8Mq
# DATA sK+EqcI0da67j8dBBrAPA4CjcIjgd1DV4qVkPWl3jo4Y15m0/oTfCyTnQ9jxhqxiGqocyBieRbWFa8mlxWTiWNqkb7B1+S8y6PNd
# DATA jnsBX8gVIO+Jbjbse8C6Ael8fZu3ktWoc14M/Z96cmzSryg/1lW3R6NPjD0vDuNT1knEgsvZqkff0aa2SXgSZ9zvtFu5A8Q+1jh5
# DATA LOWKa49haYBIKyDy1vD4AWfebmDeAjU/PC9cO4JAwrkBNuTc3ZSRmewzZ4lZBMaY+KLEPO9bNa7qfdazvlVjdvetWj7oolxXSxF7
# DATA O3nrLUxl9mYjeR3PeKBgBi52MMLs1bgfS5o3JtSw1mCwSAp8HmK+qBhr+ag6OE7LNe7N1nG5dB61ZsIgegybuEMbs67nCS7C2s31
# DATA 3fW313c2mve2b1VAwn9UT1YqM+rZZSjy250u8MZ1ID3NJQSQ7rS7mfdqlV8F9U2QKuWHJ9lpi0cOrZeKulWu5RliHG+1hi3YUgzU
# DATA QN/C0sL0phQhfIg0zW0JKSimNoPdDtxABECFmrblmZKstb1VFY1x4eh8DuSmODoBw9NBMtP5O2Z0kEVCVoTJW2KPKw0PRLkkz6YR
# DATA YnuejPPDzr23d25sb27tbt6909y9+97Gnea9e5s33eLrW1viIFEJUj1MqW574x50mSo16tQachQl5rjgHHk5Kljzz28lKNv6lKZU
# DATA HUA6ZkBdaxlPZRGY8/Mv8BEhQ6LvgkbX+JmFp0PmuS8pR7XBqwiwN+I66H96/muy8MVRJ32kpBrFb6m5e9QZ3SBPg2QZriVrpIJA
# DATA KGMVQvwaOe7RcSqxtMMnHK/2PidXOzdboBLbDRUlJ0+uL/wZ9D9Nc/q/VVXwdP3P8pWra77+d3Xl9f/U//y59L9bxEeZtVfexZTf
# DATA BtWscG5JogjUJ46UlbVBAqMkiGJTQkp5dU39QkWQ+rufLxACPfpQdTsHygiFPgmqyDBTf6ExUf+tE5GoJ6PsdIDyHVc4HsKVdMDh
# DATA k6pWdCzBy3pBV83REAIfwa5s5EVMnt6swT1qzwNrqlBMze87b9+6e+O9ssnriOilbU7q2EZMAUnmxZkdLSsm48AT1imiwPN7L0WU
# DATA hXWIhWo7zc2d7Y13SjaSuAMtrvKnYmKgWKYcY5ospZt33l+/tXlTbhXE33CxtTyIXYZUUw0hWyxQ/udLNFVwgWfwtFSeRLHOl15/
# DATA vTyrR6Ynzdt4W7290dza3nx/fXfDAeSnq0km1CRCuuInQtKOiguOAz2vPP3XycNFT2SLRAs7CW4sBwR6S44PtBRd/UG4EDMWQWXy
# DATA 4O1aC9wypdNqG7P3DkMHK9lfe8wUdteUVD3m8ETJMiEjUL9xECtLa9coBPj+fUrqZJfFYMz+sF06LKM+bBUfyU/g0pdXXucoRPur
# DATA 8jzTwVHCxE1RafEzsVN+UaCgdAQlAopPDt0s1GQyJpQPTEUSpY8rZ+fgkdksnV+6JK4OKnqVIknCCOVJcHJNdSoj/MWT8MRnCyjP
# DATA +i01V3fW31/fvLX+tnOMVaA0B9/ard7hNzvZCBU4ud3+HS+62q9Npycg8mDDUOrmcOj4TEhEKT3p56SQPxh22gQJkPbQZ7Ps5B6g
# DATA Nlgh6vcWnrLzLybNwFON6b/9mVb9i+XuSffWq3/bqv4dYumbP5u16j7QL9iok5QVexeadIlgL5h8sz2TFB3/6ouEN6+RLzXUqGxR
# DATA ctlSP2z3OD0ZskDI72/d3SZ3aAZz0H7Qtp+S1b7+E3O3UD/sc8yBthR3Ln1Ur6guuE+hCnWrGtKgjiG8qZHkZq83VEbwRBTmrskM
# DATA FsWtQHMAz/C30s2p3wqhVP3+8TjjfEz442jYOibmQxeGK1e3Ssjc3Bq9xMsfaMPSy5Acd2CvNNRYdES37LZpdb+7u7u1IzVvb/zv
# DATA 9za3N26mzq2jdbZDs60rqmqg9Fvbd9/eQDIGbBbrLVTiahAm1sejk/5QZNJ6kr4NAjWQGYKk88W/D9bf32iub23yTQPiBTmeR0vp
# DATA mRAY1A8QBlXvYFZMSS/20r+pgvTysDVsZ238i5zGUjhPtSX4f8vp9XjJrWEfqPV+omcVpSVPa4lbnRg0bI/H3jqgFSUJfR3/vsGQ
# DATA aV2MWq/ofJM5a1AR+oAFNPquRv/FctdQqwoSuVINiWqNlOt5pvVrRxkSjhlzJLDVQD5loAiiLw7fKYm+sClRF93q1rkb/IO1cGTY
# DATA Ug3X+h8qe5LsH461aR1iB1ivgGpXZPIaSwh1Mu59mDf29vEFkmHudomHQ2/JIqOqP+i3z2Ay8fPLDXotpqzrnaMSPn1z7RLl1cH/
# DATA lM+dSbse6ZeqGHo24b7UBpgI9e0xKmxryJ+X6DkIwxM9zeSc1iCfNM62LcXh7SHwwVxRuTbqs16LuDlg5sx0safoRx8pTS39fqXR
# DATA SPtkWSZLHReq6SX1SusX1mfRqbeGuKDPrFsFvJiojATJ+WEXzqDafLQfceyThRJt7lK58abezMrY3eBlI8q+2Bp0FtkYvqiN4eXr
# DATA MPCS9F89VY6gOAJRTZcjA9CYM9dVs2IAD1stMpVb30L1eWN9OGyd1To5/SvIBnn5LWVYl39r8i98C51/xf0I6ynHums3CZ9hub2l
# DATA /bdYIz53jxfTyxTymd3b3ryhQhxUZaJdB4JTLpW1ygrWxddXWbok9oi0YGI0RvpjhETU2iks9TU7PjLo/ef8NKqZosuhkkAZglnE
# DATA PC+cXYp1YaYBQoO3cWcpiZWn+4Ip89VWjeXrSGXIf4lEBihwkJUkvsLIASLAyKUDdIVDuivKwUpYomIJKhQypA1bwqBH0y7LrfV3
# DATA Npqbt/G/IT9ForUS/Wu7GQr2reHZTRWwUmKwEkx6q/Iz0o6gIVdZBD/qd4FAO3kaVCgYvypLiLlSiWH0mumwMGasAiUY/TRyHzRs
# DATA 9ol1pJH7l0o5atQYy16SlXDSWb0M4x6kWSFbWKTyYlmExX+fy5Y/LdafC0rdJiNpLIUTbS6TV3WfoLqyQ0pLjZGDVYGzJ6fs3oOy
# DATA 3pl7WOW+AjDE4vhfYpU8vJnAb58hMvo5qRCckYBAAws7LOmBGGmlPF/nBTO/WmU40Gp1ANIHiTqZwIXasH7ci+JQtaI5oOewoLTB
# DATA UjMJcuSic6E807Xjue2ibuX63dF/+q7oRUcWd/36jRsbOzvN78OJRfaWc02SnM5kB/WEBgGHMr4UER9pEUjWNt+18D3Q46yNOvYH
# DATA KNGrOWHt4/UkP2kN2fsj4bQ3QIHOrFy+SP0st3dO/IUSxILJ+BmHppJMei4UlbjWA/MdO/xp3RpZGjn3UIAGPFlQGWywLtMpJDmU
# DATA vSwvqfgr7oaNCU3fyrgZDkvhaEQr6o9OEOS/oB43j5fI8pWEPjKpguyJqWFNmGNBCfmv6OSwaq4ccA/qhQDtMRTKeUpLBZNxPpmo
# DATA G4QHVPeSse6lNswNCgznly4pUqzwDWxZWfJvqgRF+lPUNFy6xMs3iQjL1tQZlDy7Yob+OE/JYQq6rjZ0imOH3/jPpJIE26Yie8Zc
# DATA lb7cCM/sXsv7JifCm30E4b5UeojbGCp9787OvS1UD2hZM9QEYfYnG3RMA+pVHDQ9iq6LKXsqBl5cfWpvizA8i1M84dXA3DOPFLU6
# DATA pClUx59AeM0Fjji1jpYHO2TrmfSlZLWoXu5h0Jhq2VxW/NzpwCsNj/7MOd037t75/q3NG7uRabZnl+LizuFuG6Giowt7hXN/c/N1
# DATA 9Y01763RqIXUC+Etwp1B2O2pSqLoZl225kFVIlPgjky9DPs5mRb2ZnUMHWhLWDMJevBtXtq7ZNrESS6Xg9Osh0DBZVLacRgh6Bym
# DATA D/tO7jYi+CV6U1E+gBJnWF9wqZfenJyGS3amRVtgLTAtJ9mragdX18RyQN/tpRzpgAnaPIsCZyVg70NSmskHTBP2C3hF7hO2WVEf
# DATA 0NneD6qTPLB/Nv9/iSH91sOAptt/V1bWXl/z7L8ra//p//9ns//unPUOQfbuobEQg1PY08b1PO4PO8cdStHbsnPlsAueAfQn/ooY
# DATA PspQ9GhkWXflieRaVcbYo8PeqKt+IDwjfKF+6tjib9WGjAL/y1iL39v4ASood+693dy69zYQ+ubNu7fXN++kC+s7O5vv3Lm9cWeX
# DATA Ih+IEcGEN8P0h6W36uzusZfcH+1fLr8VfE4vLjVql15LkY7VbqNF77DbyvPkJh1HvmrMraNTHfx/7b17c2PXdSeav/kpjlrRHKAb
# DATA AB/9kAwZkdkk1GLcTXJItmUFRFAgAZKwQADGAbqbbnHKkicTp+yya1L3j1tTlaRy7637d1uWbFmy5K9AfqPZ67Hf+xwcsCnF8agT
# DATA i8DBPvu59tprr8dviXkhhjgYjk/BGYk5Vqqtjw9f8xpOrJGtfPR29DfR3eUV8qtkpyxIPLyf7O+/9tar+8+Wlsr7z5aP9p+9ftSM
# DATA mYV5Vjyz6zENtMWqdT4eHTMC82jDHkFPfGOEEWWdqpTPaUtgEBYyFyBUSHTnzu2geWL+AcKbNEJVSYX0UIW41xm0Y3WeFCt9SEDL
# DATA pmnrdm6F1/PHAlRnxRhr4jBwbYA+/GM7b+9BJQA0gW2B1fcuWnPjSiwnDMcnHsFfMbAO5UcDl0jIdYg5nvUnNPg5+c1ARd3vF5wM
# DATA 12LHLD2T3rC3PoBPYt/EACE1nhT5KjFWPTAcMb3aEQXEb6HBdj/REn9Eq9+95XP5S/GtXO1dgeo5S6m0VTWq5eWmJGNKWScnEi1X
# DATA SP3yN7kufemqAstyZ4mWpRLLyxV8pyugzn5mjX+RB75a/jsx2Errv5Wbt8SjRfdZ8SZNOySmm3+kLMAhlZBRxHC4kS41IwoaseQ2
# DATA M5ErNm5ys0CiVr5bavwSYATwJE+fxe1o9W24su+9Ewe233W4AfEeBRiXzeHkbcCRcbYqeNfwTFRDDqzKyUGN5Wv1LyrM72C0tHIn
# DATA ukl/jF8HAF0Fq7Hsp2bWpeb3HVpZCV7M8q0v5pBsT9quz5AxhFvRctHcbFC8aA/zarTF6wn1ic3wPUcigs3RB/0heabY20H6qlRU
# DATA wDMw1vfjGd5q7+5Iolzbqa/uzaLYkrxzpNFX+1YKfQXc0lKJTZHSy62ip8ZGWRJiaA7f5zZL/AzG1qr/UAzX+L5531OJ3od3e4Pj
# DATA jS1ni6b07/H2+upevXX/8e57lqZTvnLW6/Y7zPd4tc21lV5JCPwBLklJAYkx0zFJkSYhw+hUbpjZh4DZSVeCkPW6UEqWu/Rp39za
# DATA az1a3Vx9oFRHSl+YkcbcZNfquc+z9U8W49YtWGXCUHjzUAzIX5gFPQSjSauBKFNGGRuAa8Fkj6aCCSpmxCEpdSxH360h68Afi/Bt
# DATA +V6aeOLUxQI6HN4BwYUOaHRUWi4tr7yhHJVszytsNtSg0RiPN63r/DN2/o0r0otMPf9cL6vMYFglQcD/wRALEEbwfEHD1mFd5zqH
# DATA PXaRck1iZ03xF9mmWT2VcQ8BJY5kMBYFVGhsVDwUPJOKaUl5POiFYHyy53Bt69H21q6jtg1wFv92x3pcipyR6vliUN03Z/NaHILl
# DATA bMBkgb4OjzF7ivSP9H3BNSUo4gxmvghaXnBESOKuzRJPHCoXMig6iTvZxtuSNGllwZA/kK200Qw1ZXnNcj1BpDG3pYb6YtcLk0Io
# DATA IOh+52WvN+sK0HMB320QkHnTUffib1LdjdcIfOJbeWhNZRNNuSPkA0sQwrIgCd1euRo/kAKQBpZk7smTyVQkLYWiD3jbp82m1Bq4
# DATA c3uJA1/mCsvINXH+UTetlTQYGInGXfSccZS6ResA40rSW5FAdVywIe5z4FXCt8Sa4GbLxcZy03I+l0h0jSpc/sBT8YYodyO+YdDR
# DATA j6dDFA2o4JKZ+aYjH+NACliyJEVW0q73+upVKC8E2qrqArtKQ7TiEqtXYpOtwG/fjfBaWcCa5DUSvpip0ONX42JuxmJfDs2Zo24u
# DATA V0W7zYDCQhYDZRROqjgHUZf2qlQ+YUQj/lZbLuLkG3NtOmkxWclkJoVZZKg9XbAHmhxpz/hHV9NeX59GpSG0xDScapIwstjLy5H0
# DATA qPJ2sN8/urDIrL9W63yU6foqZI/0EIazGTbdKSGbvOFUHzLAZvBzw6/ENs36LR1FoH1FBTS0WQ26Sch5oDIN8UZTeyqZSYas812+
# DATA 5SpRF+Y81pkUZWOkTUS9BkvOx13UB7KOu8LZJYoLYbrg5NkWeRitUXUSHEHlsJAKRkCcOIhBV4v5y5w2kTwqVAXxA8lRJSgk8YWD
# DATA +LSXJOjvY22m5zEOVohwPGhxUaHQRfGIe3bSfSYbkGlYqXyvcy73obY7cNgKYXrUMASAkbTgJsR3Dbw46duCvqP6l2brrpKyuzms
# DATA QF3JdB4XQjarzcEoTP5Jg/D3vjGB1IKnczGFOazEMFcn3Qk/xGuSXAJ0khoh5MmOXIPzkLaF3m34pZtQHXWoodexmV9ifGd180E9
# DATA xNj1jpKNU58py5jzzKc+S9w9HXYAV66j5f8rs9MsVuqkRmRxdiHNMSaDOV5RqjU6K98OEtJMSXcuJu2Kwlm8OMSP5d0xRaRO73r6
# DATA SZk+lspoOCqI5t1QIU9qDnr7+fXhQSHlkNTyKrOe64BElXjvsU8BXhg709NRolzeuoMEnInayWGvR4pviNIDkJLaisxtnsNtkRtA
# DATA Zg7zfxDHnoNC6CDFPfCKfZMg6UUJeoaozPY/aCxlGVOpjztoVjY9wKAcrM1be9r1TnEgMzElNWX447cXsihJ8ZErDYj7DX9UGA64
# DATA 5PLSiD9ep0KrBm5cUIU6kV+hG7PfqORt6u5svefe+GXpPAeLykgmFYr0IFlk/aC4Q4ZSlJRhYGAmR+f4O4UinOZWR6geW3NHz15O
# DATA pcv1UjYJUBHXloavA+wIZdBISCOU4lij84Kdtge9I5BCOGOY9jBsWN0LJgGTCZ7wIWzMZ7j0nGIMU1KaepDgueX48erEYo4kZlRU
# DATA NEWmXI2cewI79rakjrnuYHqKYKcFSTR66ppORrMJukAbig9fu64bKOhDtxhuKCCyGuQTMgHiygIdGeMOb9B5ZBGj0ZT5TGkjTFmF
# DATA ME0wPDjX7mkUFrJr15M5+01eKpnFztZbSiNGO+nW8SPEAXprKKljDG7oiZCbuc55l4pQmQzOVU2TFZyZzz7o0ZY7HZCqf2H+gz00
# DATA t7kXRxtXDaaqrgE3rfvCXwauuOX/d9o7Zny/a3UBzPb/u718+/W7Lv7L8srdb/3/vol/r76yOE3Giwe9wSIETYzOJifDwW2IEtsa
# DATA TcqCTXBuXAgdbQ80XKaHS2pBRwIWp+MVyO507fEx+tstKK/A0Rl544EmA3au9MST3ymQ9ydwG3xpN0APPgbyHkgkGfDym+0XaHoR
# DATA Llw5EVgQiqbTpSkVJ5qO8SdO128fCLbnIyGsMQCyVqU9xJJWzJdptaWKlNW4QgFL8lYok71UwCtbLGRLvEpACxKwDH7NXY3xqr4L
# DATA z3hVhkroVz1bsqmD5vh+Y4g1CPq3wEhO2mPEI1lReCT4xIQkEQ/gTNTp3+SVVg7ZvuGm2wMUeoOZR8dKocPDcW27s/EouO1ieuPS
# DATA 4JRzkelGSlYnhtNgu0XJnnplE2YDkPhGkylN2PQ8Y1ak3efQUKbVDLUad6mmUozxYGv8txSKuVPG+Rqr4zCY6rHYmTXYheYNpihx
# DATA cmQ4TbvfE2JSojeaG3SWcEQlBl5eGSyFHqtYWhlO8VLbWWphMU0R6qql/yilLJLRDvquc7MgR8OIITR4aeyEWCinxPrmLoCsGEV8
# DATA PJwsLJbS7JG9w06xnMVRQ8nOwR/oraa6/UvVMiWEI6d1yynautVchwtyKujJcwf05PybBT3J4UhIzwq66yXbWZmJqqRdpcEkeOfO
# DATA bWfANe13jVP1xlIx3Xqi8h6lcAtaP8q2NxlSxucC/tcgKVCYPREzAIza3q0lDuPOxs0pBX/HVqjnHO5QswnJ3iKhgE8kSsU6ZdBE
# DATA iqVaG4c44qIWPbfaE53D6DTa1xzsJsNsOfhAtPj2ztbmXqu+uS6fsYn3CfZTvFY8d3s04Ca9PikbGYh0LSNKEO0PV2eDC07QYdLl
# DATA +b4CRwW0eSGZYVB+weonNfNqtI4sQ2KiJez71T4cD5MkwgwFKthbhbBNhgh4foi+lZhBkiv7EcDww0/yFY61JQwC8ZyCYA66IPiS
# DATA L2eH8NHbpwe94+lwmnBcLkfRJuzJDG9JDaU5GRAgjz9geeNZjemRAt7Dl2OG5C8YsfgFo5651yztH/YPqalBTgzuwcpxxvJQJZuJ
# DATA 7lRg3UJWFhV4rDe8pGU1uxkb6yiMSmC7XqtRMA91R8LcJxwT6qm/9S4Ty6WQr1QjwLoANOtJOnZXkHWrjWmNkT1LJZx64nHKxGCV
# DATA NbJJE95/C9IAWH73YrdM+xOtBEy6BKwouqmN1Bq9jsxo3IqZjg9wQXMINhuYr9CSOr+HYNqqquHTARr8sMrKmAtVyaVmqUlZI08O
# DATA x5XecLE/nIAf9aIOF/bgYCwnF2MSiJShrRkrO+4KAaTH9yi7U4vUqfKy8vyp2mNBTZp6XYkIfietkGf/5/PZ1AeV5z8/0W1Mf3H1
# DATA zHqJZ9L9pHsKDmqhO6wTQV7wwAckHoG8N6oHKnCeAsmhDd84LH+BhYQWeHqBgF03Q1Cddjp4KDq7DIhfqlWhNsvjgb0xqBRGM9f6
# DATA gv902thwVY4oo/tF5QVOUCEQbCzEbsiaidJIzcDdEF/dPSkeFRo3jZeaZAirUez4YXsEWcRaw+lkNJUPJ4Q7VVt+Y0kxTR4nDQsU
# DATA oXqCjESlHONP4q91p4CmDVsb0LDMwRTFI7xFMkYmfJyi/MtAKMlkSF8RDkWCoSDEyznYXRg6xfA2pcQz6PuFvaZcjxjvZADxdNsJ
# DATA AfcX7IRHMeR3mx6eRMaNAdJLXv704mPASYouvrr86PJDzEkJKSw/vvwZZJiMLj6W+SljB2oeXOjfHwhWER312zhiRnD6EPMCs9TB
# DATA L0voJwRm+gSb/d3FZwDfRK04aS39tiBTCLjfDAH2ZNDrdrBBAx4quvi9eP9PmCzznwDE3K9jrT1giFEAMZIyDne00+6eonks5gcI
# DATA Z2XiT30aqpN5RJtdnQxVD77/OSZS/imm8fwI0K7EzISzh4ofAhNddFZWUSPaZYEYKUMh0T8ZMogCBFnST+o63BtIIpKPgNAYjssE
# DATA 35IT8FlaV38VmaRz8SJ2M47KC4Wfs7ZwFF/8L8onLabjk4sXsrXCc7XlzotMLr9HhC/o2M8x7/QLAMYvUa8+iZ572/e8Cg9h/OeV
# DATA yExqzYD2gqp/ISqElwEZDNKnXn5kO+PqzSWYheZS6CQCDKdAGD2oYjFds7xYEB9SxnHWCgWFgKHX1+Bhfbpce3B4Yt8YebZhdQsw
# DATA vS8wBy3k6f7tbHS0FEK3VGgN119mZHVJxj3b3JH0YBi0hnNhB5AUm+YsqKJShyZDG+GHQtEy1XnqNXv4/7eVRPcPigO91EQwdShI
# DATA q1Ikh8NoVrTvy6zCCeo9nVPRYSVGJZpoSIGu9bDiuIOc3zgdCPQkp4MgLsfoytqIy0f8JvxWbDYlVghbLyhOqUXWQIbGQmUhPyID
# DATA b4u8EFVObc51GjqfRWP9bndUI2Ru+KhRrMxNog0PoSwLEEmnvy2kAlXr3vNGIlmLw5TMyh9JC56OV/JDtGCHeZsVpScuq1ZMl1SP
# DATA qpbE59J4ZvAUpk6p+cyluJAWZGNLS0QwDIEW3ySSlMJHuTwYllE1MMJ0BeoZQIQhH8J8rvT4CFwT8cxiDxFYYRC7XGOFI8YtOL55
# DATA lmu2E3qDd53UPfvPYqf+hjcnHZL2bg0kNMkjsCyYmPjIRTWZFyuU6wBOUxsNfxbEvOUVCxa7SkdQPHxgr7aiqzIPAKjxx6ZVtMF5
# DATA 65vySmX9iq5+8cG01wfhR7v76bfnhAOzNXguINhsiDbdMGmpZZtOxX1LaQ8194YVda2TKuwyZBsT9QdugecLlvsWLqTBo4q+5xbC
# DATA W4JuWppNMfOgtJxWppNDXPIjeFKIX3vvtdPXOnuvvfPao9d2/45824JeX43qG6xomsM1CxEfIukRBg5ZFIWKe43mkV0qaPZIwDCC
# DATA WINzUoosaP2q3IQQlWwGc1YjRWrnC75HCHaupHpQXMhyJKN+E+lLZ7J8b0pzhf0ufWN+J7U21kypp8Zs2W0YyfPMzfe0nbTGBM8p
# DATA KtQqMInraeRKUBfzFoYqOEyWbnHlcpsuaOXyj6c9TJ+r5lsySzeoyaxXMz7dgQBjtxAz9c3RrMlgzqZGxR6vhTCaClvKARlsnRg8
# DATA IRAx7VNuJJHQ/Vdu7J2SkfLAwIWVQq63S9ncb+JbstagVXWcl83OmJCzPlam2R0HLTPFLzKFYGw3Kl1tmvUkgA8bMoE4DquyVlcR
# DATA E2TgjWCNTTOWoCOme9RvHwomBoBJ8V//tePtl2vsKV0z81+Z4MiBOSddqsJG5nU1FDTVdFWPFjTITkMrX53p1mrMlcNXVCUBDBNv
# DATA q82Q5D1VVoqcHlDiaTFcJwltzpTbJH+RU+PNA4ygN2lxpyUHN5aWpsiX3IuhlTXhA515Q8OGKPUkKKaWbKEcu1H0Lnmqolej3clw
# DATA NEKUtGOJRJvQo0q0GknmhYm0eonoM2eXRcuSuItHCFor3anEDD5DE/D6/Yq3ttRppXFDubfTlZxcfJEyVACG+KagjHKHAohNpop6
# DATA 1ga9jh43cIHzDwFzuxuv+36nLdTVQNBP4d5SMRywHTiV1NCueC5ZTVzrUeQeeTRjz/3wq5Nuu4/R29mn1DtYzHwCRaZJ2J0534lH
# DATA hkTuAKhriW/F9OTMtSek1Z9mvkGHbTL5AF5c+rHhHRhawMY6kKvOdurly9O/KM0qXINYt4rg+qDk+BKUe6T9+orvWL9H1V6ufJIz
# DATA VCZx2FZ5ILbu+6FlkmtfE3tzIGcdA/Iy10+uPKnYO+LeRspywYc6aYvmTNK/z7xO6twElz8HXWNkakYvPr/8WXTxW7hz4iPORRCc
# DATA AVSAFFbyoK0HVFcfodb4i4uvQFsJiuM/gsr4K1SXf8ID+PVcK5OimcjBvsNncKvfPoMMHqScuX6dCnOOmzfl3UIf0W9z4EpoSOe2
# DATA UOOLDqbWCz9bfjkpcQKyCoaiVccuHbL5j1SNymsH7TjXjf/AE4u8/UlRCFfLgoLcGieYOUg6K1dWx8dTYGfb+EtBGjnF2Gutljg2
# DATA Wq2i8SaYGFttfqUQKy0/wfyDOqQGZJIcDjkRQCLEFWkxQ32llCNI69ntd0jLSWFbJD6xWRa+kdWPbGys+SKsGzTHSTs7sthYBTiV
# DATA 4YoCX2VOGLQ8o9iE9jlMwDId902NX3B4ZVQcYC8zJqFcxrAZiP47G3VrKmEYGhRr8h38A28l+lYJ3yqGcVJwUjV3aTIzvYPTUjLd
# DATA IywOgIXI6Uuc5o50hz8a1m/bbwIpWl6jwn3kNTXkcFp6lw/hq7RcliyFz3HOVIAkGwuWwP/W+Pm76JrL1bveI97B6Rro6KD8Eg1U
# DATA gu3PxWeDymoakOY2qmCqphokI+p9Qw+rmbW0nHzR5GnWaSPV/mZhqpoudPiZb3L42TIA4BN1l8BvyhSglPyaelpil4B5XyxaC+0e
# DATA rRZSQKsFTKXVigOup8RuUr0kVWaO73fPZuflADNC10F/HYObUXzxb3iUf0qnd06DkGWFBLvym1HAZMoq5xIZRjlHEabVhhP9q8tf
# DATA QyNQGRlU4ZD/A9QO7VciQYkvuDeQGAmb/hjf/RAteSjDCZkARbpSJF77kBItga78H42c4dizz4B20ZaFbQICLdw2axCeQU4DBime
# DATA UUqkwvJfRgDXdcZ/4UX12uHfs+O/lpfuLt9183+vrKy8/m38139s/NeOhnnHRB3dMSFwkHbfi/9K3hSHk2CWB70JpOKSTg4s7SX5
# DATA YsB81HiZPbHF/glhpPirR4Rh9sU/+/iwuczI2MdwXKfG4te6LZXYrWQ475lSU8nygmd5uQeAFb3JGRlwqxbksx3jXoj3l+LKj4bg
# DATA QA/R03CReV/6tJNHu6lWjA2HIml3LRY1spEVJ9+ortxpKlzpw+EYEFQ1DBAGoWuPVkrrZsAhKHxVz9qUxFL8pJcyAUjNjDCMa7BT
# DATA f7Cxu7fzXmzjO5nITlTvcX94UIhvSmxXyzNZeoQEGp6nccNjwBLU7OBx2R4km0StTmCB86TNfQDtr23trPsJmaGmTChatWa+Iya5
# DATA yweWzoDGXVDjgEfalUY62avngQkNirJGRIiPuWvSzDYpw2RDs0F3vZEGM4qTK/DT9pNuOWgPJbgOKAhA+7zFgh18LNgT5Alqop0b
# DATA tn97QHhdcJU5zzNGLbC/1ECzrwKcG2LQ+zFCSBlYr0jBEAgAlRmSPhY18xbZhEt2CgvFkl4Jw1iaNL23tQXwle8hUe/ablFUh4zb
# DATA 5euojUGGR2i7U0Yfc+1iPTyKyIeU9P6naBtg7i3DUMSFr/usfSgpViatIzbsAIJnbQRF9C3HuQzZkfk8xNs4zPDcaDt9l9hgoUbp
# DATA AHXo5mdCWKd1x7pMSd7ASnvYS0b11o7ymjVdCkrGhouL5x7/wpeD0RmG0r/XSQzrhWVUSLFgyPiHoh2gMBCUnFDqjXsynDmQx75d
# DATA PoKg4efLK6V7d87jsGMi1JSXha9tbe6tbmzWdwCzs765t2UfJIqQ5zGi3IQOkAu/mB7S0+kLvpiP4VPCdtMLsJjC8TAYtDdczCwY
# DATA 0o+rWJEZTcwTUnLuR8WivIHMyuJaRrxFipVDn45zBMsEwmLAS58m1FChyDgCg1C1PspYilwxPkF4IKPKCuS2E8TgxyU1VHVNM4bT
# DATA MRwEFCJSD1LMAfRszjv3yD+PyLVMBYzHITS54BjZiTHF43khBGeDHibsBQB/WMxPzoPAgnrTBlT+YcuPmTLFiU0O4Fj7OVSy0Xg4
# DATA NZ44bFQWmuAoJRppgwwON7EdHmpKtGLQyZpmKmUcXirRVAOmd7QpSAfMswNAJknW0FPFa5RxHeAyp+1hUpG5UOOBqQT2IQgxLwtL
# DATA 3u1JoZiFlZg3ZUohlDPFjDWlmSHfe3jslV9eWloqFrPhE7MnaOtdcYSEcyWHvH9z5CYu5gR5J2bXsOXApuVqyGG6QiBAh7BzV8qg
# DATA KhZmJkvOpZ4NyTALCw/rD1bXSLakNOe7X/P5l/cIlBgKbO/AQF0UUy0gBR5KSnY5ndk1x2nlz4QECJ6ORnhZntGJtJ7SVkjtoQ1Y
# DATA O7On84abFhUWxXHXUNa0xl0h9sFdQbpGVKU7onSayPbAK/rSvcYLUP5hMyAK0gP/Hd8xZePFaC8wJ+OZmdWWdu0w4BAyMtXliHBW
# DATA CqyWacwjzGgpUXB4s4aXMcMwDE+dtLRoORB4XFSmnIK0BtPRQU4qVbEd6lT0E+UECqgjLY8qyj2uXvaC8jVfTq5yMbnuS4kbCn+k
# DATA /XUsYd7YKOSzZvr0bHQMDKs04KfAFImqcmAM2OSsv73i9CIMz6NlAd9BZ1b31B6glnsdE49L/1rMF6ke5PH5fM+uEJFuclBHMYmH
# DATA hb0/U2R8mGNnU+bpyqwbh3fbmOOmkf+WYfl5N/x8NHPePvybB8yp8dXhZ5RXgG4TYcDtq1wlDO9wpWUcF2ZeLpx7Z46rxUteK650
# DATA pch7nch5lbi+a0Tm5eAa7hjz3y9S/P40eSzkvInkv4UEUEJMJAl95cD8F65uWjtyiR8FK00T3MH3rdtJ1pQ4hqrMGXLl+fVCWJTU
# DATA 9Moua1QLks+6rkimYm39kFoSXHX3TWlNa6ZyyX0OzgjLJ9IfCvOPZokXSE2PNh7srO5tbG22drce76zVYyvQVnoncfjRiCBuNFMX
# DATA a6vL0yN3vUxuP4I0GwQLZRkt8XSDyrUenUvaZkF+6FH6K7UcXDtlAnA7qfRvjzZ2H63urb3jWxBBt87tC76MxE0HjHS5otUhRNj8
# DATA q+8+KBlLD23UPEgWaEHeE9HVjq0vsm3Ugba0acbCOvIzutFLZmr0FEFoBaUgXKU8Qivdatdtepqx6qS8THQOA3csVU/GcSxQ2XXO
# DATA 3A2QuI2MyPWd+nqcjlua59LkIuHkmbXd+s4PNtQufBUFiiQS5z+avcqEDCUtX3SaJxAHJ6YgOhgPnyaovB5NJ0llwZNsGoHIpZuh
# DATA jdP00kmGNKyzM1NfwYTvCgQpZ5XUwogHMmceAzS3hEwOREBbwkdaTQPxMC6aeiQ5kW11xr0G7yfsKQtW8jtBtpgbgHMFLPiSShqu
# DATA iDHJNSdnrOtaD6B59KVpHg/cV0zrnEWRq4/ubzx4vPV4l5Zkb3XnQX0vni9HoDF2nShwSQbCe7zLybWFggNVEWOIXjUQoqc8AbQV
# DATA iR/h3e9c+chMQRAWogC3N5ieHih1BlqskY9EDIzGGGzQ+psKVkQigo+6Y8BRSBBTCBHHcFNiFBtojJTZGjyOMNu2EsmxB9x2bq3E
# DATA fxJlhGUJvA5thLGtPLui0Rgz+VwBYTBDJihbRciqElB7cjgySsGqHUC+zMGxhu3dFssn7t+4t2BxoUdcCDrFHxOGDrYMc6Kxki4A
# DATA 3l+60xnglNCiCQHK2UWaEvCzd3TURfXMxrau/RQCLgGsM2pjPyvRJp4QQpwDOm4PDHdFyBHaBbjCIJNwZEhnf2vti7e9Z6LiGRqI
# DATA 9AZmqQ+kQGrdLpiL8BnpCB3Gj+jhWVMlfdFBFzN7aLyaysO4gufK55F1Asrh0dl8ulYv1AmT3vmBZ2nX/JmAVEoHMFvrcX49AvSr
# DATA 0Z7gk2pBYIORk4/kq3L54Lx60kXWO05OeiNArB0Q3JG8aHUYf9KzLIVOC3NWg2eGLhA6OXJiffnGg0CGd4ijaEM8b2syRGoxSCGn
# DATA mUBviisgjS6k4Hgq2w8beyqu9Uclfw+npE9LaF8jPy3jyXDs2CpVX16Z077kVuXI2RoRPB1kNMWzsFjM4nVBQZQZpqTuImQXvoJ3
# DATA HVFeAHJ/FjA+P7RhdvzMZmZWCaJgemxGh9KjAv2h7KjUKzNXsh2TlMefGCB7kE9D3ijy9jV9E19C3NOjkGKedIQzXHfNM0pKIv5a
# DATA ZoXZu/c4F/2FgSaplYxtm9MK8lKmNm70ClH+BDLDFnC6SplOna5lSHqY+4erf+nxLulemlIpzcJzbwv5YebkV2u4vhqXrpQ+0Cuh
# DATA hrUYJp0jSmiSDfjyzjrypZeo4WzmGTc0FINFrDZKDNcTxJ4xJFzvJVStGU6e6cgKmFpXF+TH4CEiMx/bo+czJ9ij2SfPTH+SXF4k
# DATA epQl1aF4Omg/aff67QMCWYnT9NHXcp1MV1NTvzB5InUw5uBs8ehgOOyb/unqSpJRH0UvV2mcjaq44DUd/3WsVXdT/5RVrfb/SSX7
# DATA 8wBIqrpFtztnDAmjQJZXJKYJgDVwzl08Ik6Hgt8NB71DzMrN5Qmy6wQALb1C31VVhEC0wttl7q1i+/nbt0PHs3+niwZe/bu/YYpa
# DATA 2hjr0kBINnKF937GzoTaHLSSIDR+ypCsevx+2Ps+oxs2ckcWO9ZYoBIKI1O9urr+nvIR4lPVUmCrcHKts9YR5lq4Q5wDE167azyS
# DATA 3Kw/FNfp/Prqre06WUNstXU+PbtGe7B6LHub0iMKWM6STAD1wRZOHImkaTeIQfjUnkSGwEaxAnHYo3izvLSkECcOh/3hOFCtaSc2
# DATA SC6rr6oXDFah0C0CfZQLJnU+RV/U8mfzlRqvuCloSa4kqUoFXZintKHqm4gbC2n6QIMnV1eBm6LRdgKhKICu2JuIcqwOBCgqMCF2
# DATA R6DxwcylUtk3Sz74s8WAtaFfNYZpCNXVNKoErlyy8Ew7C5s5QFuwu7H5QMK3ouZe6ftMUmR11xbGMYLlqtPug5GIxU8wDSKiJK4T
# DATA h7UklUhqdScn7YmhV4Cl5xoxZhSogFQSx6AKQz3D5OmwLAlCZ3SUtpa2TIaDJFFhXMtO5wyhmlN1BXBXWpPFSFQRvWoRxFkNQDDF
# DATA b7GUV2kFrCFRKJu6lNvBhYYIQMdNV2W4T5CfP/cs29yi7SqD7k2yl4FwQus3rQqgbeOITeaVWuwn2mg19xIqrobR8/0B7WbMzstz
# DATA 4t0nq7eXlpf2B+dm1vHTobiUUnIlGmyDh9WkrjwR5H9qzR1uSFDcc4Ii01e2hNn62JWXKgDkFj4RQccapyYg4vIMQoNvECggT5hd
# DATA K5I717vYnRwuYrlFTSCkogNyoCEWzRQximr0Z3BdoWHZS6jhjzGYWPCumkwDDI3LddHsVtUol/xaiExTAu90KZxzAY18A3aMtk4p
# DATA JxmDbI/8lonMulBD0qJ05+dFJ0sWv2ldZjA3UvtUekOZjCuQvTuFg72zuttar2/XN9frm3uSn0ltTg7I6LQM9ZSb3ogaLIfRjsNZ
# DATA 6ufAKlZ31TlgiF244aaOUsXl0ktVNbS/dT5GIUfYtN1ndCw6zgEbUnDvobhzigvcm+yxJE/JSMyQ6a/+qp3BI2IJIjqFTGWkXEng
# DATA GiAYeXsQGZOI57BWGis+Ab1u4g3wSDlNNYw8ROY6wKxDNc3UaqRAA7XEg2E8P8KyhvXJfi1/+dlwzKlv2oDMNuQanbupIbn51IBX
# DATA iO0lh/92v0UdcCNyjW4VyYKjvisPRSePkqpRBdqnhPjq8N6s6vR99TlQRdWMzeV9poNyocR5MbR/ztkfDFBDOxas9X88xG0qieSG
# DATA vNXsGHMJOlAnBQO9KAzq5eDipuyODFKWuLmYNDRWGby7LXbUcpH71DqoWA3y/Oq0J12PCIPdCfmTmXxXAx5yrZ4xzlv0oBbbn36+
# DATA H9/0jsI566H0VXh9wJBxv0I+uXNQvJluLUD9xVyGx536oy1xd0etwtrW5tsbO4/qDviGvbmrjus47Xf7jLbfcJSgR2E5KOQdjtkq
# DATA PaSMprWVlfwqbZuc5jITgsLtkXoZxW9pCJdPOXfmcTelj2Rcz9mU0TnNGorpAKBGeclyipmJVZzp8/yZU7ZGMFZWZY21hBYAjXTu
# DATA U7GQi8dt9aCYGlfLNQZIye87ZK8FWQIJ26Rw42cwCPlCbjM466D3yCJm/yDXRxV7naZhpRpnZMngSiZwBYGlKARN1HLLc0Dqi1m9
# DATA H8BVhaAdYqBhbj4LbzW4l00WMs9UzNjfrnwxRyvWPDr1uADBKaJJoAmj1HRAF20vdoMuMzZ6AQcSeQavYCRV5ih5pJxvAq0Ojo06
# DATA 3ecqHIkxU7E1PzRuZkiGCZubDZkLM+nC5JqhBJrqlUUEdImdnE6n8ug3OGXVS/ulGGNVvm1DI6WBcWiJOKc0bntNuXK5ItGXRAAz
# DATA ff59Ub1ot8OKJhNPXnq9y2qMOIAQwo6CvLLKmEoLLa+brqGULcqMOk5byxJzaq1Q3m4nCTuOSoJgsEC88ByK7zDT4jvqcxBP8FAa
# DATA BxKxDDqbtlInZ/gnezG1nkdOLr+M4rwL67pmy2xbbHO1gjvy7QoZ/x2Zrsyi2xD9HbuhIOQ4Nnii6cQ6YvgXax7gGUWEQfxV0vtJ
# DATA N/qb6N7du7fvzeONXt/8gSELaadU8OTogSK6XxjHfx8IA68VjNCAcvPWfiX7e/GvKaNJlr4OYkkqjzzEJOWwWbMcNs1lchw07cOL
# DATA MqYRXct8YGuPd/dau4/v767tbGxjiNBO/fFunccG6hCqWjCO/YGy6L1cOAzZPZ0QGDOeneOSLJndLl7UUrF85Kd3/k9rpsmhWqRl
# DATA DOeiC9pVsmzsDDGhgTTNC0zmRFu7Ey0VhoneDRgvyhguupDoUDv29nV9/ij49eWiqPPdMlMC5FLmxkfk4M40ZEeaDe5A04GgtHeC
# DATA FQaVE0ljxkjEHXmzvsYb+b8+3thxb8tpffCcD2BpOnnAOmx9/9xZC+m1YM7CTIFPS343n4urVlX1GS9egURa9o0xBT0kmMPl/Dwj
# DATA p1rqokIy5xwbx3Mek5MlBI7ueNJiXttixpr4kcnELkovkWzQteakT7xnHnCZzbn/sn8kNJiAmkYuHuUh4DqTyfl4TBPxA6oNiT6A
# DATA De8nrQ68x5tlfevdTbHx1+ut+w+31r5fXxezJU46ENaxVvCfB9Mxfllw6TyU21P/npbdM4VifLrQafXk4e6+FyiamcKPjkFdmA+C
# DATA YnqGuLk8AVEaM3czTVCx5A5FddNIMccH7FVyBqbVHsocSTdbHhTaT/Mlmspjz/szsuFl7+4cm/jrsGpd3Uo1tz0sy6r1NWUlfBXO
# DATA Ysp4mnTFKooP/bM38dJnhBPJaJikC/HZ9Ouw34f2InIoqCz8p7f5hCxa12dLvH7r4BWtk9djS7SO/2u3fflH782bheexawqTSNmz
# DATA Tidkmb5Qo69c4Jwxy6KWP1vl1W1vV7ArZFrKvvY8XkGnyFmJJ02nyPnsV/PbxV7GXJPbaOFn1ctQv/shFb4BwbKX2b9lGeC4cmVY
# DATA w3ryv55mLJxrwlNMjAac/EsYz65mRpKZArkVJ+NyZt6967APXTUn37e2pQzb0jedsDCV0Zn5ComupmNbw+gI+jr2LwXFk0ql4vdw
# DATA +IX0DnG1lAW3uaKOPzTczkO2A/9GgmAQSkdKLrE1ckoZPjurxRLYJJ6NXJITroRxKUKYFAvXdWfMNfUcEmkZMmwYmRxRx8CI7Xmo
# DATA tAeHJ8PxbCfO9Y2d+hogWKAPSf3R9t57Oo6yJ+EB5rBlWFYZJdVJSAljMELkR4C4ogHKiu28RJ/RVgJOuypGRpGO8sHNFwqzs/VD
# DATA o1IiSSO8XcYqhwOH7b7UtFe7HKlbX9pAtx6tbniqSrRb50dwJU16rz+he1IfYqdrooIK40nLiyevIlo15IrKOF+0qBlLxMCj/i2M
# DATA /MyxO/3kunuRuXISfUGs3N8K6mjVf7ixu7cbe1uRVDfMatJVL8T+LL1L78gavk/lpsfvqo6pGXeZJ0bt8eFJ70mXb7ZcF7rdRsPB
# DATA YfdNmYDeUKe9Gk0HCJzQ1S32IGtMe8BxGF0wplDimIMxbHvt5MvtpalkVMfmdLE2qs6lo/HYQjZIgvME2J4JHRGo5qrIWi5SBZ4T
# DATA ctIW5RV+ajmD6fLZQy8RHFdr+L4xE/rlwxPxYgHfK2ZggFup3EQRPjq0/j6gqK+dTCaj6qIGeq/eXqJQt1BhWGa5DSpjDRMc0iH5
# DATA FuqS2W8LkOa5Hb9rRCdWwbNK0HxSBr/MUZeCM4WYiuqTatSw3EFUU0VH8R6PEBdIlD+Kl1deryyJ/1uuPoen5xgi42rqienAG88d
# DATA sAgSt8rjYT/NvcStaXh8TIHNz+POuIfpiMlIWZY6oOFI6g+fx6ftZ2UwvUOh5aVT0kE+K/N449vxudsAxZwennQP38caJmLuYKjx
# DATA 2qN1lC4F1SFPxf8edQFJ4Qavu54MmIVFNLYKWXmR6rxRrAjuMyiMa38jw80xJeq4Mnz/raXqcrFYOURghkLRKSF+YuQEUaGQaKDr
# DATA d5HJc2CzfiB4G3Ap8WB5hYJRx5PWqDvuDcGTLl5ZSuLz87TDFWa8IRdLXONmAnvA1Y4+2hbq5zLI3XMiomXx15mi43XX+Dhw+8aP
# DATA ZbAEQzCo1NmW2oTsz9Ybz9Ubohfn6i3oEmTPgcXS/oY8BK5Ad82VLdKUtdZG0nFVUsy+WtxZ0RugYWCXkWcWE6CH1ZXK8nLlO0JE
# DATA GfUG3TgHU1AGT5idB1vr9fuPH0DhUzF9Pbi3TQ5HtaUYZ1Hyg/iNpeobyPDu3LldFf8zPi5OOyOkYhkRF+I3eprQJ6waikyrjodK
# DATA pixDGGx1Ef6rn9HMVBdZD2x5r9OcyS7QTOmaJFmY9eCz81k8mYSpshSmxGXBVe9/Pe53Dvey/YurCKZS8CnFMWG7UQD+ugSGV7Qg
# DATA K+jD+UvA9KR6BJoatUxlaKreP4cGtTNboyAvZ7ZuM6iIym0TO3cjmwhZ1IaUY7RnTF5e5ZN+nCCokEzqW1kdH09ht27jLwUJfQcK
# DATA g1ZLrF6rVTTerAj6brX5lUKsItyBZgl1udaIlT69rGGgCaQF3ftjgvKZ8KWHNRna/jIddxVfLk/Hff6FbwNlACbHEwzEKnV2K39K
# DATA vKoIemH4CLxJljloFZnXNOmWge/ob1QTyUYu5oE8CkOYDc2MmSmXgXxFaYjCrW2jCkw6wBjSpelkbzsQxSjRI3JgasJda4rs+dAj
# DATA lmPtndppSKmqZ1gnW1VocGRAMcEewgMEMVS7HotfEjTpY1n8A6UTjTgF3yo2mEKQUlyUCfRa60xPR0khCDCO9ZKGAz8aeOb43eST
# DATA 3UEiyKvVTg57PYaYZlm+n9XDbmwpftHojoVJySZWAF3B9HNyzMXg6WvwcpL3UtOIVYucHpRsbRf4YqLmyu1PUa2FetWx4Ompl0Dx
# DATA s6aY7wv4WVno6KVUp8nAoGasBW7rDOqQAGCqt1dZcJdnZLTngje7s2To22i+WTlyhV4ZbCujQwZesNsXeHj1hjWHNAFMwh7oOWeB
# DATA vxmEmdkPyd3d0Uvd9XytGpsGlbBuVwxfZqXKMiYSNB4x3lcD9M9COhSJdeOEc2CoxbOHKw9FI3MyK/y9hUWnzU7ejZjdrD6Aq47o
# DATA C6aL7KbnZ0SzumKd+B6IvnKGTulWMX2fkHslpbaHmDbLjzJ42BbPr7B39PHsAyd5dgl/FGo6pYmisdTMbtAQAdLulga5S7/561gt
# DATA LX65Q9WoRmnrJGs2LeUSYSub5DTmlhB1RcdaaDZqtbBLrRbsw1aLewRrnPSOB1MEVizAx3a/srvxYK++86gU6e/vPN42E83Tc/pT
# DATA oApKEadiudkSN7EzrWvx/V9I9l64svMniQu7Z4mg1Tq0ol05QcMyfNIdjbtHvWcZ/p82VK+VpleBGuZKjBnonrgKJ5gR3UV7Tpdq
# DATA RI8u/jm6+NPlTy8+vfjdxZfiv3+ILj+8/Eg8eCG+fnb5Py4+jeD55Uei2MVXF59cfH7xxeWvLv9RFIXffx1dfA6/vMCXv7j4rBJd
# DATA /L+izAtR3WeXH8HbLy4+gfovP7TKRfD/0PBnFx9fvBAlv7z8BTT+30WRP1x8Ea1ub5TF069EXdDSizehXz+7/CeoSDz/WHz+lfj2
# DATA QvTA6fAL7LCo/+L3F3/El7GCinvLJh3u6tpafXe39fbqxkOekH8TdX0lOvWp+Ps51JZr3Nzon/DlP4jy1GhkVnf5S5yRd/b2tnfL
# DATA el5KkSj+FY7iZ6LKL/nzL8Vzeu1D0eCvwrP3AmYvMifKmY7LX8gB/El8/VCUgiX6FzFxVAw6+7nqvjVnl7/w5gxd1ltvi7lqPYLY
# DATA nvtgMNr4wepeHafu/0tZPByg6Pfv4Ktc9i9hBsRDoLwXMF6ysuDgoBP4yBjk0r2lJdH1/0dWK2ccv78QHRcj9josDZK649hRh0S/
# DATA uvjN5S/E2hINzkOWEXYPJw0n84/cq9/geD8VH5fvRd/v3U/tmI4PCPQrbev8Rnz4PfTzZ6LcZyX8FZv/AgjzM/n9BU8jEmA1Av12
# DATA Ul1kn8Pus/bpqI/egF7nkEK5axaz+L+oBdErQaq/BeKxe4aNfSpm82fY8IeiMNYl1o1f/YKX64vLXwKluxUgjf4JR/LLi9+Lav6A
# DATA M9GeToZmL8/TmbJkg+hCpTm0kB8u/lXUDMv0QnCJzzzGEdgpvJi/RwqEnfjzjG0tPv7P6OJ3Yk1+irT9Ba7E56LUl4J8Prv4Lf5C
# DATA bf8K2Jmo63NcXkllgqv9QlQpugC/it8EUX5UgUPjr7799+f3b9IXMtDZ19vGkvh3784d/Cv+OX9XVu4s35PP+Pnryyv3/ipa+iYm
# DATA YAqqN9Hk/6Hrf+PGjbXueEKh2N2InZRACue8str4TbrF7tNoR1ripKMXhUlg0HbvFO+zUhssv1NFpMuTz+D+JD8PkwWMIwJrTr93
# DATA EPFjuFzIImNVmRYp1ZMz9VGw0BHcLxaoQpaOZYV0ly5Zhq0WPUxKEd5oWMktrgKDJOkXbsLFoIQgpxyWe9Tu9eHexky6FgtJ5FPg
# DATA kYLX/RT5oeSF23VxEQDOK3juZ5f/nbktsGrmlSyPgbCAB8dXUFCcjCSyWTLcZ8hsRRMfQVWi1Od4tL+IXWR6Q+AWgy80Yh4J+CHC
# DATA WCCRI6RGq8GQxGWtPZrAaIbTCTwki6NCtb5ruL0gjjjZBQ6Hnawscs4MBZC0K4RxJZ0ZNQW2Ru3euHAyTCYM56F/KlHyIHPpklqs
# DATA /AHJ+0q+yfYW8Tb4pvWeUIQQXlaNKousrhEVG4j5eJ+zXrVj7MGJ7RDxEsXJPKKoSfwe7w/2x/tL8UwVLV1YUPABIuEjWsqXQqSI
# DATA UJgD4RHEaRYfheyB94XPLv8BiAEEzI/xFUElfp7pkYEkAaPyIQCWl1buRDfxz8wO/7tPeywaMAWrzoMIIjsvxlaWYidKcp+ZoqWQ
# DATA OX4OwmX0qHdfpfrb6bY76AkVJUOXHcHSd388BfcYcA4HF9ppwpi1EsUYbB9AQxVFAC0idLHG+Am8OMVTUk0cnIHCv6gW2npKwSzM
# DATA B+Jnd5e+g8a4wRD8HOAT+mZ0B2hSeePeHXSwQUahmpWj2hK17O4+lNEmSdTBjFWIadpLEJMAfIUmjJv/ptgmoCYSCzn4SXc8lFkN
# DATA KLiEy9OOVQmrDuLOsJsQvoG5bWLpCDlzJLB3xDe9+eyx5Aw2NlF5PE4ZJCOQGD8BtghU5Mjmv4W9ALRFN7oX2a6b11G/4gMwD7jL
# DATA A2dFweJCes7QFmL9JoN2bXvPda7Vy6/THGtl34HhHgQSPt0z4ar7MZxSxowKbiCevMAr0AvvbpKDU34jveCEUiRLJH0iARAfwCBo
# DATA yQ/8nY7In0gD16sRrJOEYUiig+HkJNrZXcUNW19b3119UxxQnCLnFFwE8dfTYWfa7yFmjsGuRtODfu8QEI09IhA/CTZm0UOI3zAz
# DATA C9Q0kq+LnyQ9jdqQ6oTMv0lSlXVKfqkdjo3OvVJzGsnclf/m6SL0uQHHgViGr4Ts8xEKOx9J3Rgq7EJCz+XPpB8mmGuDE6V3C1rW
# DATA O+Ql4MxVpdMFQabgpTISdVWwGCxyazJsJaLgoJMUsEGZHKxGycGWm5B6UhJGZTB8WpC0UZlODosV+CZ6cToqzOBdKO99HqHe7Q80
# DATA C3zFDwl+cFf/J7itf0nqzReX/4gqiQ8vf21nQQqcgSqIZHQ2W+AyLF9pspc+Vq8mxvFydsGUJTFEnKCOxRjqSBQeklE4N4LTxf+i
# DATA qUOR6bfYqcSRvZCjKNnLELKUqkdM8IeChr9ArcgfYq/rAZ/gkBew8YLnBwxzBnRdiCFH1uGJOHEqo+4p2Y96TyBhJ3xlAaXf0fmo
# DATA TPcPrMWwnlAeStnqIvxswZ7Mlaf44v9HZdeneLh+agl6IADa8qwpErpzKl7/I15u1KyinGjIs2KAEiF9ZMln1Gs/ajhgNrHxAUGA
# DATA FBP0E7HncZKIMzhjbk+Gp71DbsudOFWPZQth80f+ZsXQ3LDTrFUyEAuxriQlam4kA9k4i5VNeumhpN6wR8443Sg0uzD6JMnyMhmS
# DATA THxKqIKQFIkv6GKfgL5zBHu8htF35DqPMMRHvWe1uDLpJ+U4sJoIlzxMKkcd4PwFs5H46UGMhiXB0rvtUzdrFjxjw6U3MKPEUX+a
# DATA nDhhgNBecjY4LMgyYgyDYcGI5h4myiefFh2D3GlfQqRi3xgCcjeUGFPXinm0gs1LCqfdycmwU2IcBAeBz0xRTgWs6DKZidy4EcIT
# DATA /1J47/YbdwI/Az+L/ku0NFx6/fUsHru+uWv2uSp4gTjKf6eMHcbVD7jpxuaGYhwR2gikrQTZwj1xp3Iwx0xVUoWQVtjVUEOKSQw1
# DATA 81ViHXDSD44LcaMzSJr7g/gWDtPwzpDr1e1jRmpIgqHcVsU7ykevOz7tTSj0vvAcfmkd9ofTzlG/DSb9UY+s3jECBtC6kReCKsQJ
# DATA f+jd48MhvcZvqaVLeVWmgKB+UsIJtxPdU05yFOgciIFGIgpzNEa1Sh4yWgLJT5U2km0/QXcUMaPA4vjLmL+o/B1USQUTTszKL3Hx
# DATA z0AcynBLVCSOi8t/IAH+CzT04vnzGzaAfMkXOkGDZaU+e0GWTCgSO8hwJtyfHCvD8+QWKf4FSfrTi9+LxsBi9aE2wP0MDzxjM1jt
# DATA M7u7SgiRxXapNgjRrfxo2BsUjuLn75+D/fwJeOmTK0rJmn6Z3aOCsIqYe5d5DTibG1IbUlApkmwnhyAYUsLZVAxWMNv5EVsxAkCN
# DATA xKDj2ICGrNzaLzdvfU8/qZjgkc3nKyVIHIq1zRZf0lS2tGk0Tz8RnAH9m2MOkKDexrfw760YYyGQ6uVAzDSxuNr9RKOD2meurtwr
# DATA Lj8uPmmPF/u9A50KeFE8XrTkwrRChqwo8wQpLkpN35IrdQsDQOJb4rVbsR8HYoeRGXmHXG2HMTZRc0Lq6PzaE8dHLLpVQ5ZyC7gY
# DATA UTdWW8zb3fLMxEmGE5N51zCDZKRbPO0RuM2NZaofsRGwdp2iL0DCOo9K+/C0W24Q8TYbCvEUoIK4wtm8xiFawXXQ5eGPcE/8CJnd
# DATA Hy1mx30isYA668eXa402lsjUaM+xmRQPROvzJ3hF/SxaXXtUV+reBI3e4jAbdQ/FBVEsIulMnnUPdzGpzY+nQ/BvjEBn0kFfx8MJ
# DATA 6WaSk26/L38n/YkQBNsjOsVwIDpGcn8faGhf/IuNyMkb9PCG+ew1ePbaa9xDgz4oORV3mP/GxUVJC7diGURoJ0iNG48HvYmQNdaN
# DATA SIidrm1I23u4a96R9werR0KWqXHEV3kIImKXPewiDpfm1vYH77bhtAiWRd5kdYZDckR/9iCQQAhJyclQlHv8qJ28X1sS0t3+QM1+
# DATA 7YZgdDSnt+Ib+6Ak4oPq3p07V5gg3Dy5pkdOjDEpYl+JSWv3YUyNPahJvLU1WGsLObzTHtdulsX/RUu3S8t3q0tLVeBT1tB3BGGJ
# DATA c/Mn3c56t98+2+0e1m7fg1LboJRP4DJQm4gzFuvfIMtmk2a327l/VsPOJ2pinbkIhMZcKSomV0CMxJKgSJYRqvRMOUMBHWD8BeCb
# DATA kHpvcqJiNcdSkjV8VRtGKIeplRZfWW9o+bLSqY6BLJTpzQoTSRgqUEWNwUcctJnrYuRHgdxS1jj/RynTcvBkTWZW9ktanH86xklx
# DATA 3wKl1SgcWuK4o6oJN9yYXW1XuyKty+2Kpe9qV1Dj1bYjuaFPpg+s5648OrOcpqWqbnYzpqv6fG0aJGQ0bdxA2xUpDIqa+Rbarpgi
# DATA dLhiJzyVBE1zJCxqmvVfeRhE3lUrMS/Mmzq0xUc6CUOOwgwmaUBbk4tzhWAV/btiCsnwvrMl0Vej73e7I7RUSvyiSB7FeOOGnN6D
# DATA w/4U0M4j8Mw4GE7iJOoDGgFfSJKKnyW9EU/6MoiUt2XVmExrN1OwJw/KNIZXtFBQ5C1vlYV9aZax02XSQcDTZIFQhpVNJOgaSZgn
# DATA /SSQz53lF/BTIsA2YyQou1i/Qp9DGE9BmYXMC19d/gNdHy//Jzlm4AUTjfNwwRQns5MCiNzQRZMNqzPN4pvmT9CTZg438hne3WH3
# DATA aji6PU9rSzFyJe9rsL7/iABLMIErq8hIJBMvP+nBdcXgBzrloEQg6Ub94XHFcdmPL/7VcGwRM1oVFyjDrxEh+XTu0S71XY+cdbux
# DATA 6RLDDovoYrOxuVHSDhXi/9ncDhG7MJCakUot3ely+f9EF8Xp0dPW8bQ97nyNXoDZ/n/LK3fvrdj+f8tLt5eXvvX/+4b8//a6YNtu
# DATA j3t9AHxIwNACeUMZh+jx2+8KKRaz6fJxVCL9e29ASWfBEjGmBNNnWS6AR4eDSX8Of7/kZDrpqRcoXmY+D0D+DthFUsGFDjsU4TXD
# DATA b47c/sLeceLwdxzl7tzN9rroDp7Unt+8OUxkkgBxvj5ca60+RJf5NUPhO9PPboc8Go1zDHzEPiGr5uWHcNvWERCfSZsbhmOI//4a
# DATA HopXxLK+GQX46ZEQup4CTtXFx+Ajg/EEP7v8VTzTh0/MWcs4DmU+EAlBeNJDM6Uxydtou7HQtWykX7Zew5uVp23BoOVk372zlAdQ
# DATA k96cgLJ6AD0qpicUCDSyvOTB7Bud36NS9WcjG61OV/Z+r993gSR1K1nmNNuQRrdMrWCSdpxU7bRPH9n6aTDFovX1I9ShAzl8oQKE
# DATA BJloC/dLWPLEMRO05IFRjczfZv044nzWvr8sY9+4ezAcTlqSnRbEtJVYRXY4EdcjscmERDPsC0mmxioXT/VbhrmWNYAENB30JrVU
# DATA BY33IuLDalWWpjxq91po73PLDyMnBXL7udwrTtvj91GzTi8R6guBZcSsedxDtDwx3WV08PrR8EBscDFowOYbDZ+Kl/rDJIHp6/fe
# DATA 70pFpbiLTcbtQdKDYw8vlq7mUcziy6sdmRPA0pXSVGS4ULgJndNbdEPMmtQhQn+UqtBUiEWQp6LTo6ysk5M6+lHUZHoPmsEipbXa
# DATA H6TqDe0aTc0hgMrxrIhKbkScM1eche2DftfQMm4Pk0ltcZqMFw96g8XxaVQ+irxuWM2kqegQEao8hQuQoaYztJXoEW9sqJhSqAuy
# DATA h6u+VIl5pajLMe2lCuY5t9aJeglpI1Bokq1Kfx4+yijIt8rEOYMVoFDe7cgDshRR0LLoGochdMX0iXs4f3t60js8qZHMVMEvJSmV
# DATA mYnDxOuELIjZp0ga4qMUaxM/yk8Awmif6YQTfPRUFMIWCrH4YpsZxAPvBOcK7aOeHZprNNfI5yRSTtP3x8MfKujKl8BxQIlIpgnk
# DATA FacptywUGe1yPzNqDNQX4m3/HhKp2PHpK45G/oR9pARPe1NKz0Y43p8oFvjiS55DaQtR08sPymKOrCKCKN1C4pG9ErIy1pCoUjOG
# DATA xRGODteWjtIf47BItFQPwXHTDSymuVCOH/5AOr2kPT5tAf8FDwomVSQ6+wwshg5BhqwWmzFCTVvg6AtilzLrXxU8RtYvU8mBbAE6
# DATA N1BhSCG4Eq1GIMcJDiZRUseAuop+vKCq6Ec9dsA3WEbHhbw9HPb7DLBULuNpjH0j3l4uC/ZDNFdDXEjN6MRveMJAWpGRoJ6z2urh
# DATA 4XTcPkTbxTJoy2jj6GzkklM1i8HUGXKnGS/AQhhvzNo/nmxjaDSxs+Ledyrm6+lJd8Bg8xw81u71Dc1luDN2702TagaXyLmL00he
# DATA b1t0C2cv5J+KzfsZhL9+bNP2xadvRuSfhD7Nf5AW2FQRBvkB/yAffgVVgJkUnKLRA9ICo1U7o1C058s8khg7DPcAINQpm87XjtGW
# DATA E4ks+C7TUgx3CHHBrqke7dQB5nq9vpML/IuroSElFf7aWK42FRaVfFZdboLaFVD24ybpEc3fTZYpa2WWScFiXM1S0zGbzxJ9tdPb
# DATA i4vfoIM7UJFvGf9cafmLnhtfvCiW3RHQwYeg0h8evu/dy8ARHiFMBnyDFN+2Wms79dW96AP6srP+7o78vLn19tbDh1vvWpIKofcL
# DATA sXE8HQEUjsQnORrD7cVxbEWsfAf8ZGNzz8Q+ycZC8fFQZBoA/UZr48Gmq7T9fvfsYCjEow3Z00IxG5Jlrl6FEVqMWWHD9+xrKSyT
# DATA MWegABO3TfGwAP8p8RMAVmnVf5ihmfZkQQ1I9vIWBm8yM8BiYiXEoIAj/ofhrG+m87+vEA3h8h8w4oZ4ZVgbFdtmD3M7GYaP+ewZ
# DATA GWA3YZOD2aoyOpi2Cwzm/SdUq/0iVYcWGKCUKOI/NxsDJaopt4/BFfFrMgFk6v+Xl+7eu3Pb1f+/vvRt/P838u/VV9TFGzKQj84m
# DATA J8PB7YUbN2485NTtkAmIqEQ6qVVgn3Cqd0rjjhkOEA4O8hqMh9PjE5QIldSc2zBw0k7AIKC+nrYPyVIAwC+ox4Ajh34EvS8gs+xA
# DATA THAyeUewxv51wAsIEVJ9BlerCTWbbnwAnmFZG7Cx6bgv2qqMqXeyTe5sCX6Gg2NBdYB4j9GKdnhAbOLgL4x5vkDZydGgzvb6Frr6
# DATA C0nOyJGwsPZwA25MuOZ9WGBSuUgJI15Y29rcE4JYfQewtvZ2th5icVsMAWXqeNiPF3brOz/YWKvbdzAGqUOKUWrEhcebG3utna2t
# DATA PS3bhJzFFrYf70AKD0hEmlJn+cmyaHlv9UF9F0OkUIvB2V06w6cDVORgpBQlmWQYWsp6EXNqzzN+AZw5egOxlAxa2zuSvxwKch6I
# DATA F4oLj1Z/2Hq49aB1/709bNIIm1dqW0ohNR4ei7lOODvOWK60ICjAUEQ0+1LUfaLDY8Su2IbwyeQkOgATm9hHYh5GVCYpcXYPKZdK
# DATA MTrBa3L7acRkKCPBYY/R/Y0orgZKzVYPMj7iA1ZG0ZXbTrBh5VFFDxfYPgoxm1d8kdUmRjpB1s6wC4doT2Yxl52Q+gddKE1hY9R3
# DATA 3JWB0LzQohacE53Uh3No0aoTjjxcMbsdX3PzGOnGz+7zYKe+u2uL3c6AKUeKXFdUKchxOTk3B0NQi2EEKPynELh/y2qsGdZWA5Z8
# DATA APl8czh5G8jBiSYzKnge4yyhfw5l1sC/qE7tdlYB41v0CG7USEmApI4g6QzlkhhQ8mKfPOkNURcnG2hw7U2FXgAvCWYhtlQX09AA
# DATA DxKEmkhtCAAHkleTIFgwH2pfKNh4T4V8mSikAlrTChiQnxWwJYigtZ7KThX90TeMUTQbsiC4Pp22nxWWSrgUZXcsemaaRa/KCnEW
# DATA 6kuNZ9R+rSZqpRdxG+MaglMahCjsP1taKu8/Wz7af/b6kfjwnaMmp0zDskVxB11Zai7Yg+CFgX4XAk9vRY3ncVuvI9YEMPrERKig
# DATA +I5/z5vFRnnlTtVtg7MQrlKWeVHRQihzH+Y05HdCPq1Ui8vdyL+r6jAcnxfYjvFYztPUhlO9BvfL7A3q8Dxjo9o3DHWnMD2spDdV
# DATA Mb2P4Z2OZCueO1Ts7CelvRj1uxxtpSdsdIIw6ez9yUVinmA45SlBt+qIzXp9rupZuSHbAPiGZ7J4PmTF0ERziZs5FnUEcvvBIc1V
# DATA WpvS9d8DrFZi6oJz67fxti4f07w1cN6qzWCaRj0F6I5S4O2eTE8LqtIGVtjMrFswh8JMHlH0U42ic4bqRC1aqgZdPty14kxgfTQp
# DATA guVF+cx1esmo3z6L2hhR14bcDNGNpYjBBm5UXP+DbJI1vAK9VLZCVDVIWR8eHoHKg2QD5gryNiFZ34qW5Q9rYuqB7/S7gwLNayiD
# DATA B5Lu7gQzalhlOXEdkz9esLEJN61Td3xI/G15aSnwDhEAde4mllk0W3G7lBjHorFl9GNKvyGZZTXMQp1Ku/32KIEUJ7ha4iWLKgtG
# DATA O0eCHJITaojkoadAhMGe4PFV9EYAEeGn0JEdSV1Gu/KRedz7R8q5YOeHfUEKljxkOFlKZbEgFmL8EuGjPzxmps+eDnzmQs5USFUU
# DATA yMgpuQqmvPBzQuaNrtwYoOO9QvAS1elaciRjmy/9GsuAZroZFX5/1AmrV9/d2dp8+J7UqVrK1voP1x5mKls9hAIligGf9LNkVl3G
# DATA qspDUC50Hm4JVvSZu1R68SoEVyTDLtVjK8Eo+f3qXyh4PAA4IMtYCXTTUBHEjBz2IYXxUcf1gzK4lFatHnU4rt+nyxZSd4EuQHy3
# DATA gjiPiQ4C5csRSTuFuAEyAuXVm4yP8ASPX3uv/Npp+bXO3mvvVF97VH1t9+9icu2rHJ/SGY9iRBO9EugeAimz4Bs1RV4SsYqojaeT
# DATA o/IbEI0KI09qMbt5SBmE+yQ9j/xhMRoTU1rX2J820eSiytXt7frmukuKqQ5WarpBo0o9rboO8CnzHzMENdmGJK64Uk5DHi3l2UE/
# DATA FvPWLG7gECYJiHtwZcqmMIOJUd45iW7lsTK5LVKnGCcnlRMyA/xmZ4o3CPxk8VnmV9lTY4qzNENSaWKMDt3dtMXnmji7dQ8Hjcrj
# DATA zdUfiGlYvf+wHqeyYNkXf2lmmb521s1dIOlef99ETPt8joZjCSuCQU/2Kp8KHsAQSOg3CJgZVC7gN+g4oVR2Wxu7O/UHBVmJxNpI
# DATA jWLJMYv6BjAdHLbpomHWz1AflmLLNspR75Nu930p0Hjvl+33nSGCeqom64HbRsEuHaDRVANO9ogpGBhfVBgOctxmTdAf8V8wJk/Q
# DATA 6a1wgDy7sUIXFlWiUYViYyG1dbgICMBUCFy/uR4GD0tn9Rm96Q46fJOBSYZss4VxXIZ/wKgB0SBq3mRQ+uj79ffwp5g8z/U8H3SP
# DATA e4NBSkX36w82NnNXBegF1Cc48hHQQ9cOyjf8kTwthFzwXf2rfObQK09U3Nipr6+u7dXXI6MPTTyDRYkG1wvYTkVWX4jrj+BRica0
# DATA svY8/yoBofx7rGXQottrg/KYyOv3vAoAdX0ycy/XoueyRcrcWVKckfOyyq+BVHss5lAWQoOnykfy0g9aZWgKcyfKHyvH/eFBIb4p
# DATA lRqN6r07oC/CQqpUsOVESCje27dXNHQYNQniJzeeoU1AEBdblYDveKzOMLPiO3TlMcR4PNYD/M6Yb3AjIbMGVtEwXm8Wi9d+UYa5
# DATA 0GeQIY33ullTEjyQQgmTr3Q8vcwRlXbqpJ5XGccQ43NMeoNpdyEQ6GKksE7n/znZp3k7IrRUpM0KMGe4Fwlu9/f7yc3CW9XuMzCO
# DATA 7Se3im8VGBKm1TTQY5o3i6JgDQpXbhb/2s5aDcaayqNiNazz0ZyVuM8HQCdPBal/gHzlA5byPtCBkR8AxtJb73fPPoAjE5RkELP8
# DATA QdLuTz7oJAgdAINpLDex5Y2UWZZbjAqvNA2PN0zRvX9jP46LwVdFx0EhgjUUo7+pRXeqqQFKDk+ld9w95QmS3oahahBFZAjajMJz
# DATA 6j+iP+En+Im5e4AvEBvAA8jp+jliRtbE05JEeqEbvbEX6byBP8qnntoqGYdQU8ag8DEuVfiFt3qnxUJ7OjkRW/wnqEoUhNKo1ppE
# DATA XAeCALrjD8RC9g6LQGP7u4BJM473l426zUPVbSHmNkRljRuCZ721f2ARp3i+W1/bqe99sL26u/vu1s76B5ju5QM+NltviXPzA1Fg
# DATA vb65t7H68IPV7Q16tvp4752tnY2/W4W0SEW3Um5MDabY+Pv98f6geSuO5xvAbKGisZ/s7zZvviVanSXKfPDXxbiUKhxkdWP/oHv2
# DATA t8YgTQiotO8HsU0DWfUXAJZHvN7kv6KOW5Vy82Z1cRGmLln8XrV5q0qfmre+583h97J7/2z5YL/RWCq/1bzZiMqL4r/fK/83aS3y
# DATA 3pOQXocn7XH7EAKsEZhHfRP7CUuCgtR8CPERkxjkNsGk9Nu4mW6vROTjaP3wSi1aXnk9S2RVAt06XxcjztmZUNR3O5kQknsl2jvp
# DATA KoWtpbojTSV4jhBWO7pVVACGj+VBW0stb37iKiw/UubeCemG4Q2AHJGdhUfy8zlfbvuA2DtpKUeUFvupFLQFfoeM4NHpdALex9FD
# DATA fAUx6EvQz4FgRxPsMHhPkJOA+NqeEPB8NGkfG6b30TDp8VVZR3uSyLNTf7S5ugYpp3bq21u7G3tbO+9RXuDJ5LQ9WFSoN2XVXdd+
# DATA loqNJuh80fkOtKm6k88ovlN/WF/dratoT2nWY6eVglY8xTIRkzjpKsdCKpkegEvtIra4+Fw3fL4oPYMWaS3eUm4dLXTdqD13vfTP
# DATA DSd4wilLas/j1UM4h0AtAg4cEJAC+KhPBh1u/hZKtCXI3C7qLa+xgbAKAnn5EJ7FgRjd+LGgwvLqMefF1ktg3iPic3rTcPxk752C
# DATA cvIwUmaAEDbuJqPhIOl6N1B+TjLRyt177EkCV0y11nD8ieJgFdclrrSAOPM2mglUbBKVcQyr3LqAenkVihFbAceI1TCqR/sYlVqa
# DATA kgtOq6IEH/3sK+KQ+ZP9juDp8j/AJ9vHTrTm2G6zM24fga2ll2B9mFrTKzQSJ7pMTW2VvMrAOa8DjAW80K2wL37GDEmWJPGmmrIS
# DATA pkAUnhVrUsSRi3+Lb4npMWueMYgf1Hd2hdSglG9jvHdPpoJ1F07bI0BU5fok6Dlk8tIoSYOzArwEdLp85/U7b9y+d+d1smTAU3ES
# DATA YZVX6QvPHXXpVlRYKhXFPijcicq4O6heHTZrudNUMy024WtX0KcbNeHjFEBh1vhxgDBuZ8DOvWvtYsSVlqi6uaZhdw8SETJVsfxv
# DATA 7F4LkT9MNPk3r9kWTzjWwdPKnhRzUSoopZGfP368sc6voniBH3PurP/6uL67l96vRDwamW4oLRkxfypOHfmNk9wqKODqDO83doAI
# DATA OIEtGLjb4rttIhNjztI95VeIP97cXX273tpe3XsntnqUz64pC3tWTd+rT8+ZoiQ9WQY0Kz1D7bGLhqXLpwNiGUSiqiqhmsq1ZBoN
# DATA qc+Npaaj9KNgUTTLmenB1RtF4uur29stukqhWB3C+AJP51pEI2H4LFOfpBQ11tiMEArQQ9gq17/XrdbgCnEECJ/P7905l5oG1jD4
# DATA Q5KKAITJpTxABoAssxEqDXrX2yuZRPRoY3d3Y/OBnAA+lUFLAZivp+3DyqD7lKtT8L+liL1uS9L9upKctIXkgdJYp3cMol8x4DuW
# DATA TvclIb6T0rVKzZ87KN6yIqCpgrlxi14eA14hQ+pLTARBdjFWyOANCTgI7oEYqq1XDpxXEHWMHdkFJ2FMwEL8ZNifnnbBEbhhuQgq
# DATA 78gGvk6qKPwEyZuoxt5RULlSMLYAlmTmTHmc4IGUkRA0EV2/PAdsYDF5a1cKFN+NW3ZWHuTVuCikkpVmsWloetQ2FKt3NoKLV3zQ
# DATA G5gQjwQIx8ymqAEfq36T7F7dgjgB8TuwqvOFkPeC6WUAR0VDdqQZit606J2baj3aery5Bw2//XBjbS+QDI2rdwx3uHpS7yVbDVG6
# DATA fbRIRGCjATklqHc3vaRVfoq0BOopL8IOYp++Ksml4NOOLoJiVXodhCNgJ8sqmnPnzfvES8cJw2UlUYyaWP567gO+AuBut9PigxQP
# DATA hs70dJQUpD26mIpqwQHbhRmYr6AkEFd8IGzIVRwViL+g3kC6dUp0CxcL1wGk8AFvkx4oJkyMWxUAw8EvUfk+mt6NoVF0RWhc6AhC
# DATA EbH4kjk78BPqOLxOAXgHND0clNkzYX/AzxCW1objzY91ESJdHXmxGHHARomDz92l9VJHamwBHyqjRPgRhgiS/brC0IjL5cHwqfjA
# DATA vZm7pjHNVGoN8lKAAClCggWd/OSMBUZDcjE0QACAC5hnfeBYZyrvqeCFeKi9KekOYjrbnWgC2DF0rHbb4sjG6VY6oFQRUyUeSD84
# DATA M9IQWKKmlE1fSsCU2JrUVoBR6bgMLT2aYK+Zgpl8xjMuzoGuKTdmiWvcsdsr0XdrtgBUi+4sfeeewiw/0TYF1o0SjvH+GCF2UB8E
# DATA 7vlxs/hnJDfJlA2+jKR8NFEjVVUx2a1WT+zYVkt0oX9EtmUzYlk8rKSTnSqirzj6DfOeo5pDkQvb8h3hjXuEWad77hmVtZ90ud+e
# DATA asKalqz6+F0nPkGHrJO+tOP3GQ3aNbfXrsWd88k73u49GdrF0LMgBICXNkU4seE/UnZzKiVYq+xNGH7CIrzNrb3Wxqa4iD8EbzDd
# DATA tFQTUc2NmL8HYDq8EnpawKGLCUaqKcENwLwPz44XU7hz4EwfyjglL5g4sUQ5ng9AZozYNXg6SftAJJdF6m/dkC0xJXEGKLGv3xhx
# DATA MFCKIi5Wl72VO5B+BIrnc90KqzvcSU3dbYUYmsLx4dK4YS7hyeep+LoXwOlY9iowHVtuiGqTGr6Imq7Rl8Xf6hrI04mcrfQxcYRR
# DATA bdHyu4aEOORYAFU4jkyukwf8A7C4fGsDVTeEuI4hXeEV4lUSddpxQBjmKOZs2sULmAx4pAueEX8UlfW7ZiDBEigeX19ZSolTgXc4
# DATA 7g1brMn4SfbFqAkK3avv7Dze3rM4k+oyjkzUQrDjQoKqqn4AUriZWMAkPDEUM6kBD1fdO9AedgyqmdgBGJ8dIBnumgqYsoyLIw5O
# DATA oTU/N44rP7yamejhSXvgc0/UGSMBILIHmRBAYdw+JEycIIeRP6LO1GCcacFcWXLd9jo4CNx/vPue5/95FgqkIu9hf5gVQLw8EeJb
# DATA 7yddcwfSuIuhxQjVso5/0lw60wdiuDqTTyf5KJubvkXOhrQcxJkVLalDbt6TTYeqquBieb+QKEvGlUPI7Mfjdqeb42xP5/DIcIKc
# DATA SgwNlRDm/NNAhUQxfNrq9BLELbOglryBQAih7CeyC2iQSOu0PRDVdcjmhcQ6cxzbqw/qrUcbD3bQxQSHs7Fj8YTUPQBfU3YA/fS1
# DATA 0j97k+c+OWdvHkMdGIrhTonP8c/eWsbZG3xZs0w8uNXXdK+uuUUOh0HI9mcP7AoHll2Bc2p9N+PUmmv9858YypHNlb/ooICAOgqz
# DATA 1+tQNVmPsbhVLWxrfZ2eFTMW0ZgTV+9m78lAxLaTXyOVYlNUKYTFmIlUyDq1MsK8ARigAWBoQnMcW1J2WAsp3lMghlq1RRWqHxh9
# DATA 6VH7GSjBgAaggKuew5fug/IHlXKp7TFIHZwqWuwrsXQKmbK6Y24fHvQ6sWS04hGIDuo8sbRLlqNHiNgKV8SqsghvhmAmros7ey0V
# DATA QcTyUs0PdVoIu3uqkyWnqB4oOI7LfPMpN5/fvne+zwVDUV1zkHDKFrcG7ASayGAoAKi1hQVYZEtWuKKAcO03wrlY85UPMedQLlZn
# DATA XDD9YyzP3ZGM/h6IAehHmOmliaDWY3APdNRSMqatkJNKi26FrcNxl6OfUCKZzSwpOg+RUHTAn7FfILcNuyHm2xA+ddv9ApYSZgEN
# DATA dQ1qMqqT+F4MCCSpEYa4aeTerZnTp08uBfdtLKEhahTD175rFl3V7Gv5Vc6B7kszJIdci8T7UpLvtd8jXkp8Cx0eSgx7GZ5MjlGB
# DATA CFeVNp4AWxtrDzf02Pz0q3TiSlUl4tqAT2jczFhN9Ifgimkt0+rFPWkqF9TnZvgkdGSjm5T0JSwTnIFDAUxQpzeoGW+u13+w+fjh
# DATA Q/wF5AK5/yjflPoaEiFeX15aCsvgGdt6bevR9sP6Hp789tbORw8aWkbKEzpT+pxxVFeTcHpHJhMMkxMHyBNMwOwpkuHy4rMUQa4k
# DATA WOF+39qu834PChzMmQxQj2YADyjHHrOsLVNPn5mpVg9j/wQuWikgI6gbvLfkJq7BfAAt0m7yOEldb+8fH3jd07mzOGVXYk9NG5Ma
# DATA 1mYYe3sJo6PblxXoQlPvpLtFI2MSgvMElW7Qok9wgM/TEWJQRLcCDdDT77ZFDwHO7GA8fJpAcmLWWgD0DFDApNs/q4S5ZZo6JPXC
# DATA n/5jLitLuuBmkUfAEiOmy1j6aqYbibWLGLaevVNyaJFBmy+3Tc0g1GJ2mzhktCLap5Ofx2k6HnPkIbyjzYJzhogW06oN6pJv3uSc
# DATA l3H7iRg8ujlU1UvsWs7ONapL2u2GC/oXWYVrJgq5IGyGjEWTcm6a/Q7lvQeSTbmhcmRgfuhRG9mZMZFjq1XoDQbdUFAuPsc4UYY7
# DATA IFdp6Wjt2nAZBxQBy0s+CLkFmOOC5MCE3grILUHR3UXY1v10cLZFawXElIK5IeHC+H3zfjFTKxYU2GUeMmhYiFobWylaJnv+Mk83
# DATA a5otqgt0yr/d8Fo+Q58BrKsU3WyFA1x1U3P3mNt/iPdL60BTWnrp6+DfvemXFrryl4ybuI6lQEeTUurV/Opa5xS1yyz2GjZkz9Ll
# DATA WhqKl9JnXtHSntXB1M7NQhe80gCUYxOtOrjzyNV2GXa+psB9YrP+bn3HaejVaGvQVZi6KGj8aCgG2u4DP06mR0e9wx46dkFcn4xR
# DATA hBAt0DrArLTFBe6klyCojReKbgJ1mRyP0RUUHqWEWajm52FM7BZMVwNcoAyUy2K1jE+49mZqCPjLI3tlI3zlvDOk1JuhdFeer3Rh
# DATA CinSpeur1ra7/qzMesJjupIiPlUS+WbU72mqbk8lH3aAKaWq4Wfq7L8Z1byplf9zUcHnknGvUyE/w3kJAs6tQnOp4TMJ+LqU74be
# DATA /Soad1dvnXaiv7TfWS5s8gyddW9wNAxp5jmsNAsuXEciEQJQ7jqSkzn13PC7aUIIaddnkFzxWhTn2AvWns8m4WtWnLfCNnpDrUlU
# DATA dlzNqY5DTZNWsfOUdTvEfFmtjr2xTyV0AwPSrxkzHT6/KUrNzRptgAhsbe1xPI7FRXUJFsT+duu+dU6aOAQYxNza2Hx7q/W22OBc
# DATA H1B2MTWeJFBBfXNv5z2zBiRsx4HLWSY602GRdA6Hhbnu//b+tHMwGMSnR27mirj4N524h3L7fHz5C8zL9SF8tTwYUu5FMiVgLQNm
# DATA IpfimZTbQgCA/pVlWLqjK1eVNzGisAZRhXlCfmZqrJGWWV2Nn0Nn7XfSVNUaZECbEpF+UkqjZ3pHwwQ0iBeoDRJGQlLu0PR6uHIw
# DATA z5Gi9ejGD2RiGr1Mz9XH8yontnkuKzxXIR7iFf4tvIHP9wc3VAhAej9CWaWNg8kbUPRdfRUKtlucy9VHbky4IO3UV9ffi+fpylzX
# DATA sitczywHe6YCtTiaVb5S06t3RUcnE6Qh0DqyKS/KBoQC9cusm9GVm381uk9aZWiPUuwiLv5p+wyuW5hxqR0NuoAbP6IsMTrPUmVh
# DATA pnZW0TNPaC1MV1JFI0tJMlDCLlaXzga/Ju78z5oZWznWIKtcFXJ1Qp65Ty++uPxlRCep7DWlg8nHd/UN5qAtJKuScXQZVkwJ8Bjm
# DATA xqZx8Jtiy6n07G5X2ELhZZ+LoBmbo/VoY/fR6t7aO/HLrDInVoJF/teL3/jZUn+PmVIhnd7PKYVgPGNRZ17X8pg8Z4l6jtk1W8gL
# DATA V52q86F2A9lOfKef7FRExZnVu9lznPwPRhod12FzdjqdbP+CsGXATjQCIXFmjqJgr89TxOUrGHYytVFfqxH8VURJ46sHYchAEGGE
# DATA GvZOdHBGMaajYW8wqUTbYhIgkDjaRkXL4qA7gUt2oFZWNkB06rCE9xvRRnQ4HEFeM6Xo7PTax4NhMukdggpzMqTz5VCmRb+SyT7F
# DATA Ht8yIezzq0GN7TDT9HVlXuSRP/k2c8uEw6EPpVzh9Sk87ctUxiaTli1cJz17tIyKa1oUDMDffW93r/6otb269n3ImCI9m8RFcPvx
# DATA Xpw10mDeVGMPrOHJs21vg0GHCMAx0r9+N6slnP9ZGVuNY0ombOVbb1BhdSX1Hk+cG/DmJEK/mn9ILgkKrlNS8X7aS8QkHNvgP55K
# DATA KbW0ygEz6D3bRfzFgpnjsrJ3QikRjx/1nm0MSlYCzAq+hLyKXpXpARAYoDXBVxNTOQPaQLD28I5zXVzEaTCgaPBS1O50eL8n05Ho
# DATA FUaCqBeLgXcAvYVvp4W7nk0yULeCjxJ9L2DMPfeFpoTzhxbCaUWLZt4BYoenok5RDas6PfOqtQkJkWDUP5OxZGILlBBDzHnrYNg5
# DATA s3E1sJC6cQbsEd1BpyVxBQtQKq0QgSkW4jWC0CwDIIbMiCkBFQNKykAFFsRiCSEWEW0hztv0w+7geCIlbjBmwbhdf1N8Xb+dhEb/
# DATA FA3TJGJgHdaUn+DipdGfGRifTVQmHIAWzwi3IQ/yfMgUjbACIJq2x90WowVgb3i0jI9gghITRIL4z30EJMabD7ZQTLfs4rmHlHdn
# DATA 6TYIWNK8Fb+9tXN/Y329vhmf51DxytuFzEYKPpoP6nvkbYu/kJoZ8sWSHBFn28N1x1YA04zmjX3hwiGyOdqndAQJCD6FeBGU3BTa
# DATA v5jqZ5vVG6XFhqrJCuvU2bzenh53Uzsq0RlT+kNvNiW802I2LjjhJ8LtcOXriyBLn1NsHtHP6dPS1aeRCI6jeefvDYWSv2Trljsy
# DATA RcFeifYDkcc5e7a9tfuyXesjR1YUZjChFiRw9Dl3o5lJYlwfYUurME+Lt+2N24PkqDsu1+Fwo1hBVr/x24IyKr1EMMfeRKvmlqLv
# DATA wq2loMugytIGyb02YmacTwMBkVYPzx2E/XT6Usx0xzBEWKhZIsLh/EwYL/QVcIFAvBOMi2dcsp3ukx6qF86/6S0bIkzs6UsSJ26+
# DATA xfYhxVP+ZVLlyt17f0FECSsWwHDQoWFfB21qTs3x/9ChhuxLk8RoK1ZIPtL9auYn+5UrnQ2pRE5i4bfk/Z+BvG017jdE2CZNe7aZ
# DATA 66DjdJnauhzcsS4HYLp7e+vx5rp7Ofha1aJWh75DHjxKAQTbyfQtJX3PHXFOZamR9JiuoEty19GYi86wJeRBgIez7pjm78ATwgVI
# DATA rSIdc2iZfK95KKUQAY1XFFQfkrDxPIwF6Lwcsna6v+PXwuywZcYU3N1a+37dpHKzPstjFD1uTOXTRCqgyEWnJNUwhLmOharBaiXQ
# DATA 9T3TMYEVVfindTTEZEGYYLUH/vCcXBPoqNUCKabVimXW43GCjhxi/+Hnyur4eAowhtv4i8q0BRbSlpCBDlutovEm5CdrtfmVgnZx
# DATA ROfNbdSAM9AwfhP3s+FosqhcNqXlJliZedIengwB2bhGIMcoHmqnSQfZAGHSZdCpmIqyRMLEsjK0pJk5DBkHmVmIlOfFN9N+77cP
# DATA uv2M39HMlt0EeIOmV4Bq04zfGb03owTjUnInOJiVy+IfKC31TxCqiodpd9pjG+uSiy65i26+9WdwF9+ZUr4bciuhva1gqyFXCNCK
# DATA TqogGqrYobA6DmghzbyBb5F5Az+KCeNPuDr8GVeCP+OsS3T0cLtEQSbOJADvu01x8BN+5pnmbzyr2Y141GlButkQrm7TuRrgHaGr
# DATA RWxNXVexgg6rctqyKzP3WEaNGn8CH+LXXkevTQiVnvTSblXFhb/69t+3/7799+2/b/99++/bf9/++/bft/+u69//BgzborEAeA8A
# END_REMNACUST_HELPERS_V1
REMNACUST_INSTALLER_PAYLOAD_V1
if [[ $EUID == 0 ]]; then
    bash "$directory/installer.sh" "$@"
else
    sudo bash "$directory/installer.sh" "$@"
fi
