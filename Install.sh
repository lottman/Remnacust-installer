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
HELPER_BUNDLE_SHA256='76dedfd0c49880bba84698636523f804be69a6761624a819c02b3c666f632ebc'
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
# DATA H4sIAAAAAAAC/+y9a3MjyXUgqs/1K2oohQHMgGi8QbJFjTls9gytbrJNsmc05tDYQlWBLDWAglEA2VSbEX7s3nsjvHH9C/Y+4v4B
# DATA 22tde72W/Be6/9GeV76qCiRnZI1j12pbQwCVlXny5MnzzpMvDvcPjk4PfvDb/NeEf/1ul/7CP/dvq9lutfvqN/m9P+h1f+A3f/A9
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
# DATA J8o8MVyKPfz+Z8BRDlRpgyKymFlheU5gcdRTrVSg0Nglm+1e3Yqs9DL41dxcnko4Y6aCGUvVyvv/98NfvP+bD3/24a/e/9J//0/v
# DATA f/3+X97/4/t/5I+/+vAf4ct//fCXH/4M2vxv/OBf3v8Svv7y/a/g75/j3w9/xQlYSF7KI+VEqVS9RomwT+JgtpoPjbGWd2g6wZ5C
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
# DATA YFcqydHh8MRQLrOGSoSQ7nM0WsySoJd4Ffl9HYjz1stCXarAxJMf0Y+dIPL/vP+b93/7/tcf/vf3//j+v2FeyN9gxsj7//7+1+//
# DATA Kyd+SNnM4vEYEYZVo1DW/eNT+fDT+JY+FTzrp7cw4enBWzyA+v7/e/8vMPafffjr938vMPwdDP4r+PtL/8N/hI//jSD5Ox/zUfz3
# DATA /wC//B0mqHz4PyhF5dcN//3//eHPsAX9+p8Bdmj2L/AT9QRff/Xhr3Be/z9lufwKZ/bUf/+PH/4cB37/3z/85/f/8OEvoa9/pgwZ
# DATA NeSHv5IBMXXmP1Ff/wif/vLD//nhLz78+Ye/bgBd/E9Y/+UqnsxJ5M+WeL0saYjf8/2P/U67n6v/0xp0W7+r//N9/MMCZRvkyZZ0
# DATA vI0dfyPaGrVbna2gG0TN5lY3jEZb41G81YvboyDaDgdRd9DrNVv9XmswHnSC7a1w1BuP+qNxFA6ao268gfmPG+Q03lAX9WzIfYob
# DATA 5uaeDaqmCD90OluDLZUzuWHg6A62YYQIqCEYRUEzjMb9TjSKm9uDoD9GCAfbYa/X2e5F4+agOxh14kEzbvXjUdDpj4Oot6Fuv6F+
# DATA 9VWnZSAMtjslAPTjuBV0giAOR4CTwWgriLYGcTTqt9vbIcx/1IqibtBq9VutFpayCqJ2txN0x2Ez7G9FW5ELgH3XXhkMW71BrwSI
# DATA eDAadLtBG0bZGoy243Ev6PfD7aAdd7qA7zjqtnud0RiwH4Rb21vNKNgOtzrb20F31Om2tkc5IEoKfpUB0xrAHixDSbQFSx/326Mx
# DATA LEpn0B31o37c7/S6ne4YL1mKmsG42QacdbZbgIj2GHAVR61WpzOIx2HoQsPsZziiKzbXQdLqlVLHdgcoY7vZ6cZRvx30eqNBsxtt
# DATA tTqApnY/aIXtrc540O5vjfr9IOr0YsBMt93vRtuDQWs7jDouJHTP3VCE8BpIutu9MpQ0e60OzL7dbG/hXgg6YSvox91+qz+AJemN
# DATA 4+3tbh/w0x61AdSwG4+aUdiPt5tdWC6gqxJAsjUQbPdLSSQK42Y4am/3xuE4CGHn9sLmVh9oYbA1ajYH/VGrFY/GYa/fhg0dbDW3
# DATA gFTD5mAwGg0G270wt1FAVQYQ6LhoORSw43rdEjCCTjMc9IJuF+DoNdujATCMqL0VDYIoGHeCETzrbDe3261w0BoAYnrtKIrifmsQ
# DATA DwC1gwIYi1+Mgtk6qui2uu0SGNpRb9wZjUZBv9cPm81twP643R20x2GrOe52x1u9MB4Eg+Zge3s8Ho+2g+329mCru9WBFWu2+20X
# DATA Brp9bwxazg3Y0WsgaW9v9/slkISjQb8TtDvIDgb9YDAIO7AoW9EYsL7db3daW1HYgj+9Tr+7HQbjdtjv94GMW6Mt2FRhtwSSDKyu
# DATA dWvSbW2VEWcMS9wb97dHnSgCEHrbA+CSY2TgIWyfFsC4PW4FAMSo1UPWGo+3ms1wK+7iYkbBOiiGITCzSXq5BhqgtO1SSm2BlNge
# DATA 93pxM4himCgw/q0R8M2oEzaD/qi7Hbd6PeAho6gJpLodb/UH3WY/6I1GrTCIW00XHFL4h5KUmSxv1+3bbq+MgUTbUQsYQ9iC/8H+
# DATA 7ALOu3GvG4zjfm/Q7MWtCHjreLvViwdRGEXt1la83W22tjqDdivejnKwKNN4zcbd7nfKJExzawB8sb3dGgVjWIewF4wjZCdAoFv9
# DATA zjaI09bWVm/U3eqPgDzaW61x0Bl0+r1x1Gy3W+3AhYGrlw5Jnq/DRauMSmA3dHsw7nYY9jpxuN0H1t5qxlutLuyMZrcLAj4cjLfb
# DATA MHAzbje3xp2tGPh6JxzgTXR5XmqbXeuEXRdWt5Spt1HIxjBwGPQ7IeyfsL/djQJglYN+FG/3YN/2Qb53+91guwPCrg+cL0ZGshWH
# DATA rd56QIbmHss1qAGcl5HsdrMVNONga6sVjLrdFvCzEEijB+vS2u6NwhZgBEh0tAX8BbhaEI6b/bAPKkgb+DtS8T0gRSma2OtIptcp
# DATA Y3Ct7nazB+iIRyHQbz8CMdxuAXsFYRO2W8A4gv52v9kH6EBS91vA+BDquNsatJuwj+5ZKlPAcB3P7TR7ZUQM3AM2R3vcanZjUBqB
# DATA agYo2wbR1hb8twlcthsNxgFw+HjQCqLuVm97tAXLGY4BX6NgdA9I83uEIeocvVJ5DP/XiXq93iDows7eCmJQmUZbUdzr94CYO+Oo
# DATA PQKo2r1m1OlHo2YYRr3tOAia20DfYd8FZzlZK4xhV5axldb2AIgC5C3I1lGr3QOyCcOwEyPnB8kTjrdAgwQCGXejdhyMtrdBbd7u
# DATA gEQe9ZuDTo5eVuOb4eUqWETrOC2QQ5maBvK21YEt2wthEwWtcW8LVJ4g6LdC4PnN8bg/DrdAl+/E7W4LFLpwG1TpcKvXgn3Va+Z1
# DATA EnYSbcJarNcJeqCBly0GiDaQPT0YC2QcyJygBxyjDbJ/OwDm0ekHgJX2KAQ2vwWsFSg4BlVtELXGQCJRvLWhbz4gYDb4ZickRvp6
# DATA zRfvEhU22g0wCja8O+8Hv/v3rex/o4D/G9z/3QftLG//g273O/v/37b+72dYKyKY+erQxUIS3qT8L5YOSqbTFWkcdT8dj6lGGtOT
# DATA H6Z4j+B9dX/5ek71LV4sZqn6cvmLZK4+40U3k2Skvibpb14c+Gq1TCa6PnCwQD+F/hpP5/Z3LhmM+Qkne/tneOtFmcOs4j0/Pj47
# DATA OMHkjMo3sx/6Jwcvj/b2X5+eDb84ePHq4OR0+GXrG2h2cPSM2vzQh0/Dda32jva/OD6hG83JVYsnxBajjeqn09ofc8vhZ6+Pnr04
# DATA GJ5+sQdsdrdi3wJS+dFGzXt++OLgFNNRKvkNXuE8T1FV8Zvtlsg7zct+c9QE+/LiirHY8B1tyNLtkRP1KSdLdEvL9lYufNvycgbK
# DATA 6bkFCOfWyOt1wMJTrY4RWkocJfi7Yx3ThCwJzXdaFowSPSEx4JzvlimFv4ufDD9qj1Wl5r3c+9nwZO8rLC3fd4to0CNccHjWzj3K
# DATA nSyLqrjYqq4hVuaO4hDgqDoVMSQyRM/VFScjvtykTgSuy9TJbSVWp/KubNuGHPGlBphRrS7LlfdFeg/fxOq25R1vbVG6CtWaUv+p
# DATA frqzaZ1+wO/njc0L+6fax7VPKypGeu8ZB7m/QJiXQKWLM2G+/hBvSIjVdR6SqIlhnyVdHVmtbKpDNJR7MU74iNhyNYfNizXGMbSC
# DATA EV4pvYj1iJIM0IH1HLlyTLXFdYpq3n3VB9TZTQONKt3ZqOiunXVkGPBOmoSPji3sV/DWX8T1KE0nVdMp/GrNRJfKBlKhTSfoZImw
# DATA axMYP1aryDs0xJSmKvPImv8Tv3XfYjzTN/PJcozTdBkvzBkl4bVYdGTmhNnoa13a+3KeXKYqg+fLHnLbRjyLOHsH2PKDOcaH5nam
# DATA MgjVQpE4TGby8HxnE0/1YP8XDBI+LyuhjGBV8aGdVYQi49ne2Z5fkQqK9sbAh/t7+18c+LYcoA2ivnfad7QXsN9a7TEn61/P4rdz
# DATA vjfEmaUvVxWZ9cB5scjSlXKYCCiz8N61fikXMhodQ8YKZiEoEC4/4uVc4OXh8yqzIf8T5kdCnwpih0bl7RyEFinXzpuyJNXRRmWj
# DATA dt660GyRikNpdqcTWu4ZAAQKdFMupjcI3mYFuHO/i59huLq9q0yd5EBVT5kGb5PparqrmLzhkA8W3MwfLS/i/wvGNp12wIphmJOy
# DATA mgQLqulgzvhbh86RGnmAdA7rXgHiq/lBhs3iYGrGoivwduVnOoVQlZlAny2Hdkg4AFeQ54+Al2qdLdPUn2CmjUsleVmnr1vgOhnV
# DATA RWBdsoDD4w8weqc96G89BlfSUWF8mbF1zg171sedYxGTuCfeVdiKpTu0RdjUsYq/CcNVdK2OO7quFF49V29dPLivXs+y1XxO2ahq
# DATA Rym4K7V/fQnL0KmZXHx3WVsOlaPdqtEcZH2rIVlo0YXjbrUX7pix7pTssUpP0VNVeUr2G64tKdz6VCGXRFFHO+Ub0tj9YOblCltR
# DATA lZrnpsopFYBP5RTSxsqRiKtnTohuXsAaw0/z2z8FDb/2p6J0/ilrnN+AylmTo6OPEIcOdhEoqplTkLUWFrlYhUYioozUFtkcegeQ
# DATA c4l3wMN0gT2Y6jHfFm6VM+vCjclJVe6YYcGc7EzOHS4VXE3/x77TCOlAMexvCQcWyjO7IVtN3eEdHZAJQNXtQAoTK+ERfIxpax0X
# DATA xa1gySKuFC8JZcDW6lKWTMomOnLwHa7+DoswOj2vqzPxaR1d5IzOlssBnnflZo9cNiZpj8UqPfYZIIfD6218pywNua+uKkoiTcKu
# DATA XCTs2+lFV/xlq4UkBdYpctUM4s/cIq8gUPMyfnU/H3AdLognhyH4UcpF1HAfVBwRI6zmo10tcDQm7j/PXNT2+GLxNazH6bnIgvTl
# DATA l7Y4ptZ8ZKVWqDcv918i5C69W8gttCmvFLWe5NXVjFO8rxRwZ110uob49XV7BbIB9mXOc8jU7yEyUzxav1SSfFvoADeR9QpsAuWL
# DATA qrPGUqvbG9RqSqPX8sUxpBSigWFN/TNzpFtWEvfoxx/LzBUMOzjGXXH59TlEF3Tn+J2kTHN6PS121aIVtda1fHtVBa6PoIrWPx3F
# DATA UZTT+i2lOmc3ypnxnO2Yr8B3jxFZB/0VbATbohNjGAeNyMFX4Xsu0dw6H+xclBiEjhFI22C9yecoR2oYUS7kKzL//rriquuFjsJd
# DATA ifT5RSIn8dlT2xj1u2IVyZB1Ta5Wvi7ZB+jAbXwO/8Hjy7Tv09HPd5O08Rmu8+FxlfuulVoOQFI5w0G5vvKGg2juj5B5B+40s4LY
# DATA UyqgnFmmWYhrmA2dkkng8Hy6YLey2GEzSDKwDSxTxDC5glTFQaBi+bFaYIPygHTFzkNc7QzmAOLqNr+IWc4RwZ2SiOTuS10O/AzM
# DATA Rqn0q19sSOle7WU0T5ToZexhjZEnFTNOQ1ce+eab/M+P80DgNeMFEhU8VvInXVC4WCNcWCiP35KvnmbGTWpMWeqGjpuhNut2Raua
# DATA p/Oq4nO1ddxdv+aweXVVU/G5VqlmUbwokylhAELKrob3kEhJV8v5is4NGMKsPUDD/I4i3Zs1lFsqA+SE40OiIO/Vmo1TPmhEwJwF
# DATA i0P4pVrU57Ah0VudPyKE6iNGLPxdR1uo+yAIul34U3YsB7P7acnx/bqNIFe6WHxbczr+rUqMDK2yRZxlVcYbbmBSubGiAkG129QV
# DATA tUVosKDQVdtwUR+yzx503VEv39aqoZf8nD0mYH7CkSj2HFJBFGzckKkr15d2seXfFBFnxBTeyMuoPE+Avt/u0H+RazebF6obtl/o
# DATA AR6BCmaXMXrHbUlWxxfcepKWNIeOFBQYRFN6Gtcv5yiX2CnU3t5L67zV2lGtTDtzy4IuWKE9lE/0pwY6ELjABusvNc1OKHYn9o/z
# DATA dqVEg1NkkjNgtDsF9V3d05cHJ6eHx0dqYK7s0WCf6GNcfdKrFBLjaIb6rcSs0HIxZ9RZ1ty3MuFcTPDdQY8x4h7DCm03sf1UkQje
# DATA rE2VNtR5JqcK6JoFdgiHyNCUVXFW/fvGFDmcBDGyfo8lE9ve1a5ITKgx3sgd1WneLbmz1tR1ax7rQsOCj3eVQgeaiYutt+Pw9rt7
# DATA BZDj+qrd3Vkbr2rd9oCTrNM7GGJU9zoh+5ktd9v6UnfF86QccsEFoNb/kS5+y12ge9befssm4VPblgFkPbufddSc1whOdSMktVZb
# DATA hP0FIjuGzBZZiimfjeFV4ltYw58UeVvGpupco+kR5i/dyMZljhZVA5V1xxvFmb9522xypMu0WVMH6JEi0JxUUxcn6X7ZBL7n6i/R
# DATA lMA+7vXkdJ8ycE03gDhr3b2HCuMUToCbxmUhnbX1Fx+Nhst4FqvLbrzcratFn4M+SH2vu0GVn3Q9DeoMoD73Zx8GLDkDyCW4XoGK
# DATA FS+uudBWFGBGSGQB3fClUpxPiSMZ7NJbueqG6mHmepMkJdxhT33JYaArGABe0HVhqcZURHNpcpgMiTRKyhfl17pq+wTvrx8n+t56
# DATA Uogx1yggDkPlwFQSElImfsaw/Dh5u1tpiIG3iVGQZLFrbaDaesr6DZ05uua4gVPkkcOEFN9+zHvaidPtuu11U1PtX225e0snpJk+
# DATA e696KC/aIbQppIl2T4wfSm9qpicNykxTTqN39K1xcPCzw1PYEvINRPjBy1dnX9/dU2Kl8OSH/t6M7lqygt94fdN8NZok2RVtgwxl
# DATA vdkD6n7RqyQr6W6+SEOwUvAwPpUPWcKWiVfAFPhKP18Fl1RiBxZ/kDS9stn/JszofoYElKKOu5fwJq6HQrgvuyD6X5dVldbHwMlr
# DATA OlxfIMFplkeTeSK3V5h7VD6yOYn1u0KufhPp2aksY7b/o3EuPhTl3QPSQBYqmXYllWA4ObKxmC4XsbWZbF+Dq3qs9WQIkdCGd153
# DATA PLh2mhK9oMP1YFrWfiuFB9K5ojW7dABaB1RPDWMElbrWux4oGJCvYXBvY8LSo1tL8PfRzZGmvh08vCDF5g+UNlDVDDQiqVoEIdCQ
# DATA JVlbuu6AqNGT8lcZ59a7jjFf6MQueMAlC5TWS00lTcgy0HTVA9ZX+YulETNIrBbXHi6EwbT5v8gZg3zq7fef/99q9dqDQv5/q/+7
# DATA /P/v49/GxsZJjBWq/Gw1pwtr4siqjMw53FLLOkCnACaERtA4RGVjvJrYd9Pek+5P6frfIkl/NRJ9Rv9yqz+iz9XzTg5eHZ8enh2f
# DATA HFKmOx9IkhIw6G+4vAoXjSR9MkmXSzDpn5gLbHWZmMJP+Wub1vdRrCzj9FfyON/3JAUNrAyq/IOSW1y4My5zc/9cVSWc4i/5Yeh3
# DATA 6PnO4xsXCakWPq+Wy3m28+TJJegiqxF6xfVwJ7lJ3DmTNWA+qguG4847fLn3OdYfzJ2DED/SznlzczvYHHPyT817drD37MXhEebA
# DATA UwxXBVrmaZZQNSV9a4LJ/qv8fsW5Vq4QDTaXXUu+9O9XKPirCqHnWy2k2Y5upsCAHRZMhliSu8pbCtPJ0yVlXBRvetElfKx7jeg1
# DATA BJfft8IJOk0bo0D4kAtGHkZ8U2M+7qDwakUfTBekhlo98t0FDOcDN+E4N65WLUBOYBHOgsvMVBD9pPD8GVnTpolXvEfReuOR1zOk
# DATA i0sKfJlrJRrciVxkadUevkHv6TlMQYq1jd37BrnYo01LVKPOZkHnehELBVnR1y6XNzhdOMo9b0eegbnzUbai1Xntwl5QADxfbPny
# DATA koq+yUgJO6XzwFuzpINcvBnMPYt3OX8KyQg0HdAsJasJR6Irg61Z+cEkS5nayQLNxCUGvydBFmeNXK971ynYg0H2Bnt+RsUH0XPD
# DATA HeDZM3oPOvJ/jhnK/HuEHceTsdtZ+QqWzo0T6F18yNMS7F2UFNdSFSytjYOp9XgSJgmXDRRz6G7GK59rNdszNtGxP0VZO2tuAC1d
# DATA +7JbP9fCc26+XLjRNH5JHeEhtFc/RiW4TmJ6yKpwLrcPtV6+9aHTRDg1w3VuJde/bpKUbkxTmC7GCarWJTiqqx/v+s28I/eMS1sq
# DATA lwExPdFOQdMIIkqiAeUetPfI3CVDjo9dS2toLFaz6rkUtMQifTi9izqngIlTNwzmS7wAWqbLP2KkRH1kUHanoO53mnUDeM3JQlEj
# DATA ZssIWlMeTvfxiThC9bAksMbwDB1UcZTpOU+SabJ0czOtDPP82ACStYK8JG4bWfUR8n2wjTh3VN28x/dt8SWjTmhWmnFk1kznNokn
# DATA ER+FwtsI4M0dfp9jvjIW1iIcstRSJn1C5euF9CqqzmLAhRV1IXMnRUotNcuiwuVzl4t0RfcnqJnBEPaVf+pFfXe2jA2mI+Y95i+Q
# DATA efeuQbR3h4nFH1PnLjjOiuje3QsPq1bpRa7xKWV138TxXIDDyw+Amap9Q79Zukx+EyFm280CLhwUK+K0hrRsa0lozNyjCuR3tl5w
# DATA 4ob3ZXLr/pgBPpif8EruI7CqqqsukJMk7CO0b4vNrxynfqqy43Y6tIZl/SW+7j3Sdho6Cuky1QgP6rE+NRUtv1KzLlDXnBwBwHXd
# DATA eRDyKAe2JkU1gKFJ3bvLmSndruy4YYkMKvQ+Kd9tqtLpEjhnmNt7LsOzhqTDfGiz38fidJ6aGJM491G6mpGl6XgipYGj95ZsbDO8
# DATA pQXzYWO8bw4E4T0o5c28Fp9Kx9iVnKKxow/XHZ1w9q0Ve+U3zu/qn+zqTb9TVpLzRMtMQREwHtw80c564cie2F2wm5H1x4uF6+0d
# DATA Qbs394YjXTOghIs/eAn6D30t3sbwPqJsEyMSbMtE8SRGm/Yp8BSfivDWFTucAxFS6qDUrnd1vcLqLqZUh1cvTS2ns/GSfrLrtx4X
# DATA pLT0iFP9sSxsKcvDaopZE5l1mK4mfH0eOuEnt0qxTZbrFof7G1f2cVEB5HcC+53tndGmshDDU109mG5NVww2RymV2ndxrX/rIry2
# DATA SfRtCvqy7MG4Jl/FtKss1zXtkdVa5XlZAbZeVzbkA75sJandsrjiElZ3tdEXktn/6zmHdZGG3+IYD9R/aQ9aHdf/2xz0Br+r//p9
# DATA +X+/lKiqzgcUziEXebHTVWx/VFjAQmcGd5+/N1e35V73b91/BXbYKzC5367xBlu+X6nXYtef4IPOpLbKWS72Ouzmy1BYidF87xpp
# DATA uvcfZKbEpKvV7A353pbAEyfBdBQFO84RBcvaq2GNjHyEliFSiiD15x454uclFTJUyJtDVcvgEvhRBraPUn7k8maaj4mSWenslpZP
# DATA DZ6owix8GUhR0Z/A4pa+p/njJjsp1ndhZbPK1ZqcZMgVAegEgfNYKI+fwxzvUyff/5f3v+Ta3qqQ99/Bn3/58Jcf/vz9Pwllbr7/
# DATA 9fu/xSvs3/8DFgLXlTwE/sw66Je7glou/7TP1Jlncj71EWXm7x6cAdUalxlQ6XEsQP7rB2ZAidOknb4LziuU1n2x4wdEpAESKJMG
# DATA z4k/m4uEAlkKuoKTbxJazXGBQTkwV/VZQlByomcW4orpQfMEHW9IM+eMD/eechyFfyZnhODO8WFywJZg06fB6UKZZGZnQacLuyXe
# DATA 6JAsrYbyw4NnAd//XwqvXM+dsP7rD39BJIWV3OETln//8BdUE/7Df4LHf0/l5/8JXvpnPjJYUkBfiMUCkY4hoCUAzE3dKcsEFEyj
# DATA fhcJJ1hM4cPdgzD/Fyw8/2sk8vd/C1SDsPyay+JjWXqgFKswPda7f/9PMJW/hO9/tRZeIhmAsG4iCwT7eQ7ui/KMMLnubGwFlt7p
# DATA Ue4238EmvtsEe2T1dvMddnjXAM7duPxFJZeONVcujPE9QSyr5513DKUu/HehBuNhKgUrxoQN6OI8WgJ1Msl6yMaEc773MVmWNjeC
# DATA hYBl+Mf3//zhr0t28d9UamXnrtbcuf5IdPy+RMMqfDV7/kS8mZ6+cJMdGN92asxo/+b938OXX374cx//4AcgM5jdvTzr8cdeXIhN
# DATA FQC8La28AoCKBa7thD6qSNi3njVsqb/2aa/9iib6P9h72+62sutMMJ/5K67kXrm4KgAiJZWqDBWqmiWxqhhLpIakXFWmEAxIXIpw
# DATA gQCCC4iiaa7lxMmks+LpJD3zodfM6unJmvk6a1UqduLYLvsvSH9hfsmc/XLO2eflXoCUqtzTiTtdIu4997yfvffZL8+m7BD0WI39
# DATA py9/o/7fl0usNZJiTO6C9Bv7Ri6ZmtfYGyW4euJ5iFhLz4mm71+39gt1AG4y+yxu9senI6DoN/FI3AwOA35OM3MwHZ+qK1FXf9Kd
# DATA T4dMTqkLb5lTIr4i6YTK6dkHAoPzXBaQvRwhRo74cybEP3n5T+rvv3v5daJm+BeYfuTnmAUEduJvXv4y+Xgw+2R+4Adwl+spxRgo
# DATA xhURuTKJ4IBF9uk1IjhoMLUbN25f6bzwZoAB/KRik7AIqAUSHa6i1vRwFop9TkIfIHlZy5f4KmTGFZHfyji1VvCjyCj/KzLEn/Mi
# DATA UU4VzoGSqIWiM6LOTIK1KnqYUK1uKIXu7r4UvTq+EZVYU7uEM+3Db06BywcMEr7VAnloX8tCHRy7lpxAOOGNi6yh46zH+Y0b+NKJ
# DATA iuGOGKkEM7Ci4GHeaUHEi4eRfVeFifWmcOhaeudFjyQ0gVuy5W5QDWyBFi3ODlWjf5gC8sYYommcciuql1p8qragm9BF8Y0zAkJh
# DATA oMlzXnQ4P6j5bFwwuUBpIK3cW38bijCKvsoz49AKks1UcZDiYD9Syp+fCmwyHNUCdwBH6uQxOXLnUrWA3i2oJpRKI6P+T9jrP1UD
# DATA +RsQH5R8F4qe6tFXiqz8FPnQL70pAfFVffXqL8VRhIfO1QjpjYFdHByddTlOloHG5J4ZRK7WYlTLoJjsfrLeUIVidE8I3l+plSTS
# DATA roh8Wha4TB1Mpy0lP77hMHu0XqDPxfykdkKx7iYzqyj3bhkvKN/FL7+KDl6NG9bqP6Bc8ZsEMm0ByVQPfvvyX4TcADSqcOycSwb0
# DATA s2ju6FRqIjI+ZJXgaD4our2DYjycz9gZPW020T0K3wLQZVESy695aM1ACGBYgMAJ0KACywtg6kKDQqTaHWq+WPz8HW7/nyXRif1F
# DATA Gh2XHkGxVNPA274CJgb5x9RR+ivIgEbH6VKNY4ugs/Zi3ME+R04UMWiC1OgkvDytLM7or8fTcJcHH2vYhqgfQvnMK6LhVLRAuNVl
# DATA HXNyjTsanjtdOtQDFQDC6LuLqUL7THLoetbpXOLwIYExcgpQw58Dc3j5j3DQBAU1NPdruNHgsdQiTOmFhhgcUscynAkxMJtOO1hT
# DATA WVF0XUvqufry8n3mz9Wo/5EY7Kv/Sf39ywUrbSGdRJclioZ2qhS3Ak/9qkPEpJpTcBV9V1u8xv8ZlhXuZGpZ/5w0M3Ror8BtcGxS
# DATA hhJ6TxuiTMzRZZ9sU67xv2DvlTz0O8n9oZLYBofWCAoa7AJd6KgtZrL3rDNE3yllZHpWD5OoOxyOT0kH6E9cXU+lue13jE8qu66u
# DATA dS4cW77uuz2R5hFuOPRW4IsCt7yEOxNmZfxHPG3/DKer7OhpQQ08IdpOyyvBupz7IjS5U6w7wqeSEsaFebddsISOh0Y/1WfoIr6s
# DATA Re953q+Rct9d0evXr9+HHuHaqHM+7w2R0vf5nsJe8iNt25gd90BjwdFt5LhoqSsYT1yeYMCnONerxSMKZQE8/tpJoRzqRQ+DUYp+
# DATA XIH1YqWK4PW/SRXGfQqm/a22hEaqlDo0Shf+QD8PK3ASAX/3NZUMNh+pPHX/hLlQQSOpjtwSCqoygeUyAFGlrKjUPwTMRGLFwVbg
# DATA SjFhPfa0WHGjAubJTxzvtmhxv1OWmhKOlaatud+6hUqCWnowHB9QIgS6+pR4wBCDXBJ2ypuJyzLO9iLG6coqATgWV7oSFzBh02ox
# DATA zrAGfnBpUe33Iqb5Agvd3/0hMDOwdksTI09uzZWDKJdDLnMUFwgolxBOvt0M3uR740TRas0jnhRUYJJWkRDbHD+8FPnsmwyvnfWe
# DATA VfsMGYPocvVZHXv6+8hF7qrbqkpqP7jlhoWqzmULa9/Qq6ZB1wG/9D1pmyObRGicaZFc/wOqgkzbUb9kreYVS0b4fxA6bJ4F+di5
# DATA V3BUTKdacXAUP4V6oFSPJ2Mnhz6BSMRq/Yrq/Bzt/FtuB+2Q67anleX+xGn1ZGTeYm6f/szo0xsyF0+NiB/C7jIUKeC9ft1EA0pr
# DATA ZlGcnCQHo+bBHFBbSqov8tJ69E3NnxlzhdUTE1Qdy2evIWzqEtCQvENLAEWYvWKbeKLCntJGAVQk/D5b4L1LzGj3rFA3mo0X6n63
# DATA dkWfQyeb0e/D/w/Cv1f9/G+rd27f+Tf/v2/J/29v2hsVdCjVhZZyYClGBvE/Bcc4gDYhn6obrA32VnQKJOfxfEZlEVdEFQGf8d6w
# DATA WD712+F4cvb6Sd0Gz1Tnza9Zb7Z8JLlO9TYdgshNyDPuM3BjBsss9oef4YgSWw7VLHX4az7Cv90UcnCQKS/LSDHKGQRWwWHHW3QX
# DATA dWlK1rJoMAwbo0i1HiqlbBOj8rKdAenBP8zYhjyB8dxtiZn+E0UDdKyC4t6wOkqWPATlVfLIkAeSeS0dtDqR9aQ/6D0bjZVgfUg6
# DATA DyU7I+zMbJwUx+NTs1GQyOFGQWl2zj2hADLcMWz7Vh+T5Qlf1ZPxhHanE5PIAI44hZTjS95ldBIcV/1A37St+2eTMg2Zl5Uoc/5s
# DATA LKNVAG+RP2XvkX8BQ56b6kSPjLIhLEzeE/bg/1aXhX8BDVvQEJoAwU3FdWuLpvXR6YQ03JGNWXb7Y6YJjhgiSnYDPcat1+t1pX3M
# DATA 2kfBrYL02V/7bhfqOvbyd65zBfTZQMWqG9is20MAC+k1zAfC5OWTm8wm7+vC5qxZ9+F6YmMbGOdYTBC5ZqiPEdK8N2vudjcfbT/Y
# DATA qBHS8awL76zPLBT8w2R1rNhiOTQ9OLXx14q0wM17jHfbXP1aZsf8b3hL/VLNo7qS0r3zV+hj81vQIf0O7MuwLOoa+ms1s8Gd/Dev
# DATA fkr2d7h9/zP5IaLB/tev/mPqAkF2ea75qsqz7ThZpPAobdn9CHCgFAvSSgj+OUW9Kv9MfgzTs7aGCRqfq7sWqHV5NtQDvGIS3IR+
# DATA qn77SUDi/WpZXaqa0OJQHYEBdwrlutEM4sE9gOw56FSEq2yunqC2t8bl41DYnFUA9sjRGNTqmugUTOIC+REbchWIvJ92H259z91P
# DATA RndqiuxsfBwWMW8fbO5UvN3dvu/VX6pxXZ5AwrZDqvQlbLpfyS1JNnKxKeOOhBX9I+olH9GpeucdMnCUHp5LDOzv1X4n5c4/4JB+
# DATA kbz6cyJq4JJbPSB1nND7+5/Yf1dPBHykKB3am0GB9Cvw4FWPyOWtJhq4u6oECK+VXyaQv8M4efQmk+FZ16V29A/EZeFF3mGn+pKC
# DATA RVoleUNQjhiDDmlckKWByu/TOe7U4fl2d+fB9tbDz9VZxV9qe23c39veMQ+2tj/afvhw+1MGU5WXUD4fqtgRng7bpmNlrDlnXhx1
# DATA 1ESaTjGJ6NQT/YSoQ8fZ4SFB1hYvUxGTJFEREaV4mqnL0txfkpcguvr8mt0NYFcAAWZfJyC9VFzIEI5bLa5oXHsR0LvYrMKUEzaf
# DATA fWuHqyeAEBywLfLo9+djJYqrqCo/HCrp0mmZY3jMlYL9FYXmAwTa7qAvQdyD6IJQryZ2ExkWKR0wqV7yPjfDdTszaaO9oY3eCN25
# DATA vBVmDA2GZ9aW1puo7yMrQl1L62SeqCqaUUolG03hgpKbT4JBFgAHXeMxAABtxGfEkeiioyDHKqe3zIS9XqkOx7olRrISVK1eBXWr
# DATA Z7JyZzH1mfNUp0tINP9JUch/QAkQXQd12/C5FhjDXZJJ+c7eOPwx4jzbTtqZZjssRNPA1ARzaEKIoARtqvlIY732U0OBci8CiYwp
# DATA 5ucy8pwSypBKfE3WiEQxJrAh/JocqK3ZBLkKuu7/IzoYoi8hit4YSxKKzHXqYR2cYfmvFFCaSe7CJ/sp6At2+aFxS2XM5e6xuhbq
# DATA W5yJpwVS4XId4anNhdXcZ4EMjO/wobpnA+4F37vpI7SitW5SDhp6QkFH2pMeLj7uTVFV0IQuov1RTTt1saJd/mauZkFbqeH3RF2W
# DATA T8fTvvmtbhKLV+5vbTzFn0rliWvqQsbxNayoEgf+jDzgiUH8BDnCbxJcSCWIcNwSiOqv/hJNTv9SfgE1IGNWZVGrQd8xVk8vU52H
# DATA B3sB/vqTeQ5Ir/Dn0bT37MSmUXHAhcqWgvGKNE6aKsBeKRorBgMku/noeQ1Uspy8WwLUfJGf8VNTdSwqrTdTnYfItGn6x7UPWvkL
# DATA WJH95Oms81b2AewDG2qjauToGXh9o9288e9SSUYhXXYOSu4a10ooQSBFNR95dBVeEGAdJAkw5SlkNOm2oPtAQ9pmK+rKjoa9Z0Ub
# DATA q6ywJ3D98I/OhKwTIWN2lbfCBviVA7WrPjep4dXFFlTggBKthB9I1I3/LXSORwOkrddgPupLZ5UjHZiHDhz4qQN2IY42wwQj4Eqg
# DATA IReRc9SgjgaFv5d0KPhiRDhgMgwPDF0c7ngwGPVTvByI9xoMDkrALZR+lyRh975F2wHMXIppQa0mIL56ZpQib3wrzfZvdfwnq50r
# DATA j50jLCCC6JzGctE6p5ouWtNx6kuO9N14yisrUuAsI9oepS//K3MQcGL/GfJfFll/BSoBRYhIsP1FonuR0JUv7oW49WwweuEkK6L9
# DATA hsOSmxhf8C6eTMcvzsiIQ6fJYTX15Au18O30sNfvn6VWe2goRO2D966J5LjNRidzSQRVR1Si9kFQlu30oDGHruKtim9MhhOyitLO
# DATA 6UjtmzGCsNOHKy6mG8jB85ElJqMYNeHhMSExJGRTujbqXum/MDwDan5fpM1ykeF4d8CsUQAvrknL66GlczApJ9kf154WNzCHwxSd
# DATA EJ4Wb2W1/T++pyhu7V4WAKAKnx4aD6fkxH8UR8AFoKmjR7cQOZL+vt0huhmzg6oLBcp0q8LteiRhhTTV0gkZkZoKvCOA+gDPIEIt
# DATA CWEvyauE8jUSI/uOgwsqDhj3RXUGSUd6nlI8NVUCj/hvXdO5rinM6eSGCAJKzRGFCsqe0PcRt6kRSqk8oVQFco1z1AZjVS5iAfb8
# DATA LeMn1MRNAw1kScN/eOGpaHAeNSoh/MjCvSNzZBaOTpx36mL56e9BNAIdCcg5P0cx+Bcg8aKo+zUqS35OT74Cmfh36HHzlaJKf6Oe
# DATA /gZFp2kOkT45UZB78iqOVAuu4hRwhGpR8+bVX6flkIomaSzAQtUToVwMbhskWBnzhmUgwMbbVitqjqR6zPckqNxkyBK7n/I6BVmq
# DATA QhU/CmSGjWP3ZJX7qq0OYgAbfWyQHw8z2jc5LSg2gc0HadTgr/LzzxFyJ6S39cwLRnv3zjvvlDeA6QQu5Iqo3uv8sP2BjmMy68HU
# DATA oyXnOrJqK/FZMdoOFsV0Q6PnCJ4HXh54HarbnDI2neOcPXmxBIkR8CEHpyP8bdXNKATaM3Xu018OOPG+3Wtos7AdgnstfqB1d56w
# DATA xkyF0PFwkomDEXisJ4Fr+V0b9lCEH0zHI9Tr0Iyq2++McsoXEbm+JFiH5wmuKepzM/H7+hoKS4IejUKDqIkdX8m1YVP2yJ9+/SIV
# DATA zjG4lCh5BMtKfYFbB3TF5pbquIFay91VxNEGiBnqPmvwsd1I7hEspE+ovZ16yp/Il99J9o5zxXGLWaJ3HZym3nx2PJ4O1KkbPM85
# DATA fHaUn0Kn7vGljHJikfV2ArDCs/E4zBxzpI2sg1FZF1AfOB08QxThtnu8cEGELciEp9K61wVd832ZIuMHxoud2G+sdQj2V1/lyq6F
# DATA dH0yd0HVou5q9L7nuCBF6Yy40dqazlUzLVq3Cxde0y5/+RYtl9H5m32nfAdDK6BafUjBsoW9AoLOKJjmoUH8JfphMXRTPkgEFakY
# DATA 5g/Vrm9gKLXV8/FjFAAZ8JIfqcPhhUTbSuwJqnOQhjhT0NxRWueUcbqXmuKAxyIcR550GgxqpnggMMak7bg3YMcyEWrhes2xS0QN
# DATA iuqxstdkeiO1ASUaMnOgZKHpZDxkn0Z8phaggd4cc3aSdeBlpQZRx3ZEsDv3Oc29Vq7VkxtCYwgGnsEhulAwyo/7Ht3PdzWZxAId
# DATA r00knSH5lWEMNFZJbztG8YmYjiZIpYKKa4BCrYrXDnkQY48LJrSK8KkAxdDt7Gu/9YPxeFiTiIf8Nw16d0arYAgHp43Tsw1bBYUa
# DATA JN6tRDePn7XQGUnJM/kE/qjRNpIWaR1gb2zS7gf02t/nU+5CywzGDrjgERcXQtaATgIxZAEaflrEWU1daW/wtv7IFwM9aQZ5f3Cy
# DATA QAawcs7SnzBJaHDbzbOTYRr2r1ZRASYvbc5ewGEgVwocN7p7+yWyIHNyhZ9OZByBzwFMp9Eb5OBoFRqetE7YNUHVwamqe5IrXqkf
# DATA gE8IyqjyNzAV/j0YIdStfEQul4pTTPPT3nDIaOM3+NvheDw56B1+IesD/XV3mtMsOkZbo7u24g458NX0G5uK8myCUamybcNK4FAB
# DATA 06lRAmCnEF9TtQXkWnt5w8z/oS5ovhZIXsTMJcu0Bdc4VFerUqDBdiFFwCeFrmQA//DX1pXKrotzN0A/gEjXMUWb/cRYnmCigT5r
# DATA UQeJ/XA87x8Ne4hOmj47BEKQLeka9nMC7UIdPuBCGbC336IJ+B+SvYe7JYNSSz2e9o0Bhi2ZSxhLreFJb82lp8R+YWYEMi0Us7yH
# DATA 9ji4GfR7Q/Xl683AT8ivCCwXfwq3dLjG++PXTlOmS665DPq8q9490tEVpp9m/DXnPJnxOYcpq5wPbBeRjsTAF4/7f0fr/pcEFoUj
# DATA /mRv7/EuQOHAHw0c/8/R8oYwJ9JG86WHqKM3Bxj/f45OVj8zsUTlk1cCwQdjXXJ5l1td0JZ8xTaqr6vW9qvQDvXlq7/wu412OiSV
# DATA gp7Bz5ohq2Zj0w9fDxDZIY8pi96dO7dZBHgx7Z1FG5G0mmRx+XtBU5tUmFt71zanAZntTmyXbmQyU4h1wCXzS+s1w7bwEz2M3Y2H
# DATA H+3ubaw/7OKO6z7e3tnT0hpXKbtBZyzSYi3stJ53+0Dm/XBeeePWZ03Lbt5wPlGLvsNFtJTmnNHKjoZHGl1U/baXOxZeC8KciCH5
# DATA kEfH2ZRk/+5NBrgSIH/bHVy3++zCx8HA6tC6dXs596H/SsbeV3+drD/erDsnC4CBGCnoy+Qz1WTgXGaxgdi5zPUSiW0NmJGqPYW3
# DATA exjEsiYi6r+dv1ilF9Y94Z8ZzUk4JxhK+GtJXZkSEn3d9XgAD9DdHTC0d1cvNQDbf/XhMn2MUnkTc10c96ZkkVngx8RujDGfJJTV
# DATA nDtSxI0EaiVfGp+MiGzoGEfsC+l+eX2FF6Xtrd4KHDiwwPvKXvLsAFpoK6WDMR7CZNSML4fjrmFHT3ItIzlap40l/MGMb310Kle8
# DATA KDLrVCImQFb6ZIopNPZTNfb91c7l+hK0JmcZ1uoBDTOsi1eSPFqAcHHJzI0nUJPpyusVc1I1QCEB0AK507IfftFxJqO6U0bMWixn
# DATA /GeLhBY39FT6NDWTl3+Posdfovfll2Cb/gUWpzBychjT/jaApPs1fkrPWXD9kh/+ykDL0ZR4Vy71EG0g8JKWKdWzYO9pbTMb7p3F
# DATA COeO2B4LQQ+n6P/BqPM/k1NDvsmII2ed9ck/SLAAIPbzifDsowfkXMgnruEACC/IdU/fQ+L6wbSG1+LV8Tvgq0zxTIVMBKFu56iJ
# DATA wVs/RQAggLnWNCIVa8kbTqqmTj1R/wX3f9r+LXtXd7UupFFuJecXmP4SblPmJylYWsk+KBcnxwA93lJ/kDYA0WJpINwt+pFdCGzz
# DATA iguyK1jU4tew+G1EJg9iCcYKu75IXC3qeq6HC8RMMqJZ34T8xcxpWUjmOk5lQRWDo9gYrrX9umPSGhRzJsYLqkZlEVTxEa9A6hkq
# DATA w5aFys7twEVgOAl6o7pY0ZuyHmmwf/j0Q+xYO6iaBMZ16Fjb3Qnk13B0pP4GiwxfGVyucC1O2Tm1VCgz4Aqdm847bFmftjSa2Fa6
# DATA eGoYJaGVdlXR6lh5JQQWqqeVVmXZLQfNj1U6w/tQjKykng17nzGtWLcbtQiYqcw4QwRXrgMIwzZ1krUXUAbPT4P8YKoB7mk0i64b
# DATA VC9fw0stm3ajGQypetIVhOBomhfHNQ0xYXpf92W0eoX11F8rA+BCDtRdorNtV5+opzteJY4OjqTpduS1wBDEFALL99B+id6GiCY8
# DATA GDWLfMbZf2op540iq4cLc4W+TxFXRcqeCg5qeOGca4uCcUZ0zeNYwjGP0zcmBTB4tZIbbGqac8QCmRCM21V75Obz3vTmcHBg8d5v
# DATA KkEhXT4w6f8yWhUjBBBQ+88o7uQfKBjUoNKUuuvtPdxV0tN/kWobEpZ+gXcuKYd9pV2O1X//o4SHxDnWdoxz8sVssSMmaJzI95K4
# DATA rD2T6rQf5lNIB6zK8Py3SqcG2bv2w+SLhYBRBaPbcPCjvN8122WfN0H1glb7q3iDIbaIG0Ak9b2pqS5vSGfMwX5Z7cjhRrbTRXWX
# DATA Itu7aoyAuyb2ZkfkXIZoITFRTsXhhJqhu+elZDcr2uXm/wCNCDdpoab4gcFpYi9eo7jUO4jn1YQ8+t8Z7164MNuX+1Rhx3MLhhqQ
# DATA HciSXIW62zjh5EtGfv0X3xcNIx//AlW9X0OAhr7W/KoyRIyP9D3yRHPdbTkKoGSunVSaL87sKVhEv/cNFe1Eq9i/RTBijsXUzFvm
# DATA baeu9n2LzKyjjoqvEa+z54xZYlZG874AMrecBlNImo29n+5yD9wt7liUH+FgbRodsdUf5GAlQrGner+zitF8yM1mgb8ooeRiL+ks
# DATA XCrS1gT+oA3tZ85egRstsACOGIlvLx/t0Fk57pf0clU9FseFM8ca4UxNafi23G7LQjQWXseoQhTr3QhWWZcvifT7ef8xbFD8DviA
# DATA V4Ks/GpjuUIolN5f4DlRT4TUMji6tABXsmo70v2UgeA8R1WdWuF/Jguap5NAiGpESgg1HV8vw7p/ydj5LohdYHCyhqXIyGMD9t9o
# DATA IQA/d/SzUJI9WuwKenuDatOOFELC9F5gPcH9xAupDwMzLuOfgk17WVtKu/f6ziooxfOWxr/svUQfTCk41chZvwmeKAtuKuJCJVyh
# DATA wHfToF0ESmqh14gvm2tGdjUeCxyAo/97U/Yd6MaijWZqZaVHtYblCgoW19laJ2p1/MHNujpZ9VYiCbP0HRDXW+NDomrMGUc9ZuBp
# DATA B/a9+tKL4zqjlKyEp0tBmU33vW5G0aT0thSNUNMD2vp4c+uz7tb6o43uJ+u7n2RhBEZkmzrUHrHmIuXciob5s97h2aVmUhuYurPD
# DATA SQlQR2g5jWq4xEMj1FKH6tyxK03OojjhIOJKcRaMuPIjH770LnX3gE0wRgGzkld/Z6JQwdDoFDca9a9QFJFKdK1Z98MxOJcjKvN/
# DATA icLxn0lvhorFdDSSxgboGDHj9tpFpvP/Nq2bitH7Ae8uZC4vCtiKjWTXFKKdDlKNbXvr+LasyneZ2A5jpgwIUeRZ3SMxEcUoXuxx
# DATA 2y6+xjjJCdi1N9VnDivxgM7h0b4p2ZEzBXtPTxf5CGehMooY8GJtFEqZHvsm7t2gKLoGoXIjKxeLBzBVPdRcVgXvYu1KcLmZzw5v
# DATA Yq03oaJm/+bqaqR+h2zbNko9zQcSpQ3bchgW6aZtLGDRBUjr7sEcpXeEDFu79e69p6NLKLYicaboXUaJVDlrFPlcIQWKRpiqF0zv
# DATA 6MBV9tG7DrE2i+hyzUySgKE9RE/MqmVxFhvKN07zA4Y5NjR++8FGd/2+IvGP1/c+WeDLgG0GlsJQ+ebsYfiIO2YDgqKc220M9kJ5
# DATA F+I7xZ01KBsL2mSaJAJ5FwpFdTIEWoqVLq+f5y74ERumIRldSnacfqjrQO/wuOBJxnpxG6I69h0bP5AWx1zuRHOdpx/tbG/tdTe2
# DATA HnQfbD9a39wCZaP0jRAjf7y+tfHQFtNvrPoDrPdwzXVwOdRDbxIpuAvANRRxXOD/0Mkc2goteJc2PejQVYD9CXySgr281l7WMcGd
# DATA s/1098mH3cdPPny4eV9PhW4IA2pD0IlQpiwLW9sfUXyDmZd91+iFqv4Rkj1U/Zz2nueNCOS3iXxbEYJqsFcjG0d4fET3DRfUVkd5
# DATA HWkTjp68w7Slo5rnvtg2jmvlpKdkoQN/vk4omvt3b93xyXgScQisI0VZ6LAG2t0yGTAiO2YV/XfdKyX7L/WutLklKr0Io6N1m/OH
# DATA a3oWaqwclVap3urSihbd4Ph0lPedBmMBSlJr5n5Rjx+TrO7YUjuZOAgL0LeuTMJiBKizcgUq9W2SifMINWtV0LILd6l5mwUk9JHG
# DATA /y1d+HhpCHMtoT64duRgY/O4CGSw1srrt7F4ob4JzuYSK9N+WSc5iIldjTr76NGEvzLcSvR9LNaKS60EqmpNzilgVPcA4345wFhA
# DATA pj0wHpKCWXiZJ4iFinhjrpO3D3k29buCJxnPw7ITSoKV+YLqIb+2diLdlMhYa5SdVAY6iGE31WJbbz4bp36w7+t7w8h6S8OIZJpR
# DATA HpYtaHzCvFAirFiPbZmQIuRhpe7p3HBb9/jK8RlB9NFXbjL3X9wruzlpKAxPUZRadz69W1GObuN/xY2n7Rj5FSPgQDr6B6Vv8FZp
# DATA +74rIfxRPp0NjoCm8iZv1xx6Jw9DtmDbGvJQ2cyu2FdFO60zdEkplbWEJLP+gs6pKnXNltU8RpxC7TQS9lDtwvu6ynbQCEYroomh
# DATA zR31PLWx6eoxSO04UreySUFq6E9MjFRnXoW6j+TCd+MGf+qRLZwJ6TQug41r6dF8ODw8BiegSX4CZ2oyHTxXBA5/ZqVRsRGPE/WX
# DATA EzW5tG+57/xODq/dMkDPGHImfRKCSZqKGMTF/K7CcjElyd+sZ61OJeIAl0PzFwIRzs647VJ+nRHAAoYdekp6gvDpmiG5V2fOblDx
# DATA yRVlhEUVXU1cKJu92E24TBCQy9ixcFzcy+oAZvulf2FeYqzX2kv0P+LSSq3aGA564JpCuVUPATQCPvUF6k88z0zRhP6RrcSz18Vl
# DATA bqrYlbp1n64mdi9pBYsL54sXo1J0/07yEPHgKJ3HvACoFcg0SnyiSCbzAzWi5MnOw4Qw4ymTLMO6EUavmuFpXhTN5bRSFK7/LAcB
# DATA dEgZSkdMAnjzkkd+KWYNf7YAMrkUsrDM7M7VehmeRv2J4i2SPsodoetCrx9tTt94tLX+6fr3QZEK+jE1dRQ/FNM74bLoRjIHFVZR
# DATA hiVHVLbVeUQIpGv+vrTjNX9Z7XsdFup43gpLHalINXApjU1py0X71XPoU1SvF8g3aJtdEvE6BndtWJ6ptAT5OkpgzUdZiWu/T8vt
# DATA B52QX3u1ISMB13QD2sb4HrZj34G8kohrY3F40GiuTvhgatGSWCgm+L0XM4a5VJz7jOmABWQy9YAXCoX5gHeIedwwWWAcyJHBqJ+/
# DATA IMSRLDbPeqinU0UTLByP52Au04aTnczDHJIAWhJ7aCHcDiUkZIgEpy9mkCleRRiJHf520D9ixQxmNaU35HxRecH7Q0+/g7yxxKoy
# DATA 75RjxfAwvZoUbWiUcjBVg5k6c5szFGLld5kPiBZH7/GdrnQAnoGeIpE/7rmDkqzW3wgdXeaiZrKXEwreOCGcASdMFx3voxkAayR9
# DATA 7y2yaNBUwy2c33ZieZaLGFnmDRfgPUHc18QgMR3mDXVIp7kEbernk8L8OJgPhn3GulLXC1SrgLdeBZDpjdp+2uhzkgSeJopQoSrR
# DATA NRx1oDcoIbSbS8aboIDbls1WVHojJt7rn1WBLDFeZc7xUDqgrUZ2gXLYGc76uQ9ZzfIX+eF81jsYIlbWZhpNbAbu8IQJhjvLtNSc
# DATA qJ0HKwPt02SjZaIxIW04EiiwRBjHyxIzBGWWJFMnV9KYGlSBMM+ITQvXVBOK6SDrlGqX8XiAsozns/bt1VVWUVMqSPHhrvlzw835
# DATA eBkXXemkSS66EgInefkrcv9o6Jj/Vz+N+oBbAJ1farBSysvE3uX/hIoc8EP/tTrqmBcOr4tM+ZQ8CYRRJkLi+MzyxAZE9Sh6skP3
# DATA cDh0w5xWEurM+w2olm7kHFyZRXPLcH18RxGBdOsg3rifRfZrJP5OJm1RBxNWtWO77cXqYbM2Ui81kWXZ0jx8SQOL5MsC+orjTTHU
# DATA 7fW59NU47/SETqDigpJOpq7JRhKtYR/zSeM4fEb2IY2I4vWd3D383U2DKIg5iYsmrRePJZYDTzJ9zay5Cq40c5RDAnzTRZkM7jMm
# DATA 8Mt6HVAFEWheHgZjp9rEODEfDKq3OR+hw/vJoIBbXXf8RXsRVLwr21A1dQHAy5i7XicsFm9d9++E8h0R2Y6khBKnTnreZzZJlO3q
# DATA QgHJje62xKHtkoOI9EZOFyStMVdSu7CLOuTlqVLQKo4YuOWCJkX4qHPSdLBDCffl9shBO1va0TgqozjiHqIx4Sl0m5C5vXgAQiPL
# DATA mHFf5GcyY9IlCblNwyPC4c08LgP6xhAL2mqgoxD/Gb09gWX9B8dy8M2fVqtnCBCs+YBKpGwX0JoLVGtadQPX2j5ZWDZILMjd6eQE
# DATA Q2SLny3KCtZMwBX15VeIBqFdQ7XbLmRtNGEfjtXmygfGEaguQ1tcTzPsAhsDUV1JJi6PkPqZytn+0QR9cnfSG2gWGRiHkM3Zh3VC
# DATA ZabCDsrsIgOHp44icdAmxC3J/V2+7DbZNwtklHrYj+jkwP9Rsu8bTJRc42knmuRcVMs6EaUHuSPMWAF+rqe85a1APZFzwLG5yOHF
# DATA 46wpAiHVF2pOZUlIqSNLXAQXneUPu3bdJdWCAdKOzLKzWUUjRi0RZYq6VyhT1Y2UZxN5OgwhK7mVaUD4a/q+HycAodgUFf9YLNLC
# DATA H3YtAnVNNQVoK9mCqbHyF9kdpdxVd/0PLlvV69VhpFG3nkCp5IZdOeJmh7MmSHGwvGmfosVKUvWenBmMuGIQ9ArkYPr/iq+i17G6
# DATA xQ5zRXg9ZhUbnFYKaRupI8O7GMAtl9FHu5v5uMEXURx3Vs6aIxqSmVYZ+jqrYGNgY6XY+RSwIT50UMfcz4x3QDkcO9Xkj9To47yJ
# DATA 9ctFq6Xk6RR9JfpZYlAtmxtTCzp28I8rTJX76etNlq7rjU3X4nNWJW6X4bYvqSyNyBcmiLKtXcBb0dsyY75D0DbegPWd2NEOYi4q
# DATA tHGgehqrk3/ovKtU2qqvMRYDS920wZdYptfvTWaMsu+FZZamEltG21Ca19zR1Zrk5pyeEn/UBHuSuDhGdmLpKrTBeGJKGdRnOQfn
# DATA mwf563J8RFl3sje1jKTdcHUdUGyWOsmLIhfgYLuFWqw0WwRhpfVcgcf08lxrWb2YkYaWV4shRFWgFXMFOiOo+twiKtLFpDURUbGk
# DATA 0i2oqTvsnY3nGLntCCEhm1ySlgSsslQqid6lYElXlltGvlF8qL7fwD8VFxG3bUdF617CTSZlw4aWSqX8mhDjbFA7L0Xrs8e0Fc3q
# DATA 4S1ILKGBh+lnMP8CWNBsKWetN4O4iSpNr2eK3D3S96llXF7Ji7POMIWPehN5fVqUNCHTWXaf59PB0RnGxzMpai2jyuKbrlm2judt
# DATA GlN1OSrgVrile0pGRnptOyOZQFah9Lfc+ZrhzhrPJ9oVJ5GjV6fOVR0fIy2pyCDsBFS5jE09qKU3e5PBTciOdJNyd6TkZQBt0L64
# DATA qRFBJ4B1RhEDw8FBc5r/iRKRZ000I3bpbc17hyz7EzXjQ/XuXGcC6ue9Pqewwqk9GauJGI8GhzXQ9a/dIozF02NI3RQUeM98LtRl
# DATA vu4ErHHc4Sb8Q/5v2uL1dgaqDMXq1MwVkXs225RjK+PKncZzpOSeIFYtcONQExz/6GDcP3PT9eieohKvtrZ6605yI8F/1GyVJ4jy
# DATA kqtBvQIZK/JWp3yl1uDwVpXetyV51w6Kh2N1fNbBdQsMWnVEB6lIKEVqI6thQkUh6PfQovelSR5NbtmE8vP1q5++/DWht3yFyaBf
# DATA /g4j738BSsTIncRbA+ZBvE9RIdUE+2OVhotSihEsmJLap3mYbB2d1hRjVKUSSJ2dFsmTJ5sPmr7oWKP0LujJBpl2sf1DDqq6s3on
# DATA qyILy2+++KBr27s4zLqY8ro7FWoY+NiX5nqFDRLCI1kM83xSu8WMMq715aQQhIrwWw+Yh/B7tJ6XV/MnL/9J/f13L79mEzBkWiCs
# DATA vjDLdwx64dcmdaXO1kfm2tcw+14Tcs5i08D/anGHfvHqrwBAwk+uCaOL2etDTlcudxkr9LcmeA2KCYBjoRuBTWyPPgmKvpJCgII3
# DATA QEueelpz/KxJpjT801FX4xNQqNpgq0jFupdppOOm+uoqzLQ5hiraIEtWATarBjFzYa63hjxRDc0c4mab5KjTAjmoKoV/N9enz+aw
# DATA fR7jm5qQb9vdbn982O1m4ssm+Fz2+JNaanqWgmPHGDxq2vvaqGVsWjqvnfRa0C4LYjTq12B0NDawsLEG1S2T4vgBtq79GDcZcHol
# DATA xvWlZTT+rZVUnO6ivMKXUj+Wi52WK6tVEljDSJ223mWjkqorh9ti44R6ZusuyymzRF3o9ZPdKyvDCVm4GNamI4C7ZPor0JfYfHwy
# DATA n83VTfasq474cF4MnufdZ9PxfFKLfxzvlC6lhtM7xM2XkhZgptYUYHeVKNdOnQwo6ZL1g09YZRNH4HRV2QaPFu7+jDdS1MJEYoun
# DATA 3vWYig61shI1FK12qPrajduBDdwY4IXIpncA+pB6Vig2MWVOfE2sGyDG2wAe9lPjsvgPlC5qmUOjR2MXy73mkTZgcppwgARCRLoy
# DATA Ixo3mRPjc6bHzXGGkKCRHGfcXiIoQ0KNVLAX3UmJaTYA327Oc4ef0K3eHQP/pkXgH3zZ51824pEfGJQ3+ZscB/G3zJ4UJr0DIc6f
# DATA ez8Dnq3WQgNF8uHZYi5SUDmrogBNTf4lyZesQJB/mYOQtKlHh6PZ0BFBHHcEj1/StY4I9xhY3LigixdqC9E5klKw11IlccHZrkOR
# DATA 7e79nY31veTH9GPnwac7+u+t7Y+2Hz7c/rROqa9tM3S3K5pHfWzAtqpGdJri1Q5acAVYHE3zCF7U4D91fvJw+/73uhufudcGV9qJ
# DATA BErTnsMbWn9+ouQ1qZhatAW1iqme5KMCYhR6xeFg0GZPY7CEjmbtWxkIEGphu+hU2u3i7u92Yfd2u6n10C4Gz0bzE1xw+LM3bO5u
# DATA fry3sfOontjfnzx5LL0L6Tn9U6MK6smwd3LQ7yU3uq2EnF4Hs5q+XDqCKkk0Uq6syeuEuWN8Lz+jq0TkVkXi8+6Z4qInGy8GM+Eq
# DATA 4AE651SZQfe5z6EduM+5JU8Mz3RA6cu/t1cNc5k0947AWyfqdrrA1RThRSXkmYBm+h2AMSlq9gf/9r/f4/9OetMfHSgaNDn75tpY
# DATA Vf+7e+cO/qv+5/17+/add+7qZ/z8nXfu3v2DZPXbmIA5OOWrJv+Vrv93rt2cF9ObB4PRzXz0PJmcKQ4/ur1y/fr1nbzXV7QDt0da
# DATA IJggoulgyARqcYpkdqyk6WfHsTBFVb6pallhfqnvdPo3mEeBYgH168/002f5DHUp/BPw2IaDA/0TOIr+e1ysoM8UXMpVEc2W4dal
# DATA i0xNY4pi6z+hTf23VO14z5y+ulpb83Q+6FMfmPjqPqCSQXGMca+vmNThUA0oMW4BpAkxagZz9VWDZp2Mkl8g+lrxHk5ArJqYQDTG
# DATA oK9etEWsDXlQoTDBgXw2JGRFein7inJ6KjN0AU8rZv3BqDkoerPZWS3083RHkD4iX+ZEhBCqaqcDCAQhKX88wsToPcpgc6K/byWu
# DATA jM5d4qVv8r81GjbyOxo5ca3BaDKf6ZdmerfG2qzsq9hByabfsaadh0YRX/Smy8VrcHfFW7uSgCZg+gLx9qR4pqZfHQe15evJKD9V
# DATA bSycH2jY1K/++CEi3t6Dg4PH5YgC+lDXCUGUdjDrk4HtYbc7GA1m3S73jBT14y/URkgdbCRreCDViYlohb46MQrN4vBYSQPaz/ec
# DATA LCAGquTCqFhtCCzYYZtw4u0vWKNT8A7CX2rypmf059G09ww2Q9Tx1ZujJ+pZz84Byq7j+UycATXfpm5dcxofT7utgWTQhGV7bwa6
# DATA duud5qr6f2sw2CHEWkMZ+NFqraUXy/R4Jz8Zz5jWFVq7QxE6tLS9BCtOdnc/SWbzEYwMDgOUSGUQ3/CoiWuJf+GC0go2p0rWG0ww
# DATA dQivtPsV70P04Pys8dF4etqb9vN+4/F0DE6ziV1O+Vb9Be/sDFzQ3NnUhUtMECeQunA7tJThSxxQEN3t+ZPHzgDBoOoMjCjs0K5m
# DATA 8ETfADiGwglHQ1hqMS/gZzzBoGoRHH2T3fFu3JDz6ORmtYvh7gUuu5+uz1UPp4MfMRYFKJs/zNXFeoo0zX5uL329GUC8+v7iaMQq
# DATA Rczkj2r+gWaXdfgY6SJMC62JuGvh26zJZbP4OO5D/PBo1tjjBBvuRL1onJ6eQuzPScO0ShlubIvhzDpuG4qH5IpCw7aaQlxy7bbA
# DATA SIKT+vHGHlvW17IlPL3VRgl32I7YPTA/YMHFrQMT2Ib/GLLdNuTbAR0K7WF4fRb7mq7pyBC0ffTOIgOpRgdgMBfHPHn7ljZOChtl
# DATA mYkSsoFwRVnyfuJ/u8hy6BMvEOF0bxRpGatL7fRZXuKoyGxZ2Fl1T2Ju8JcyGBo/SJIgopa+Kouxe5xkjd7+8moGGnfn1nfrydur
# DATA t+A/t+E/dy4Iw5Y37HvJrXjT0qynaIj+ICtd/QAbYtHC4GZOjnqDYd5vIcdItAO4HUQmgzcjC1GL2ivryR5t3pj1smLyfu+zoj4Z
# DATA 5ahL5om5ByZkcJ45UUUPk8fbu3uwK9Bj1o9qhc6p293JhMLkrGFOKFDwTT2pIV7Fkdros8zxKynmQzjE/VlT31gQ/dKrug4F4NmP
# DATA VOvN+ewwphYrrWxQjIGw9mZUWZPRNGrpD4D1vrW62lpd9YJmqK7m7EdglYqHHprmuKyulb5pRzvM54u/6BW6RM0v3bR9zmx/uauq
# DATA 0z8QNubR83yq5NACfOCLP5n3+iDTjWc9VB63AZCnNxiRDcq4xsPNz2HxBEyA107yptDiqAB04bvMVM3qfDjEdEW1abq/3vhBr/Gj
# DATA 1cZ3u43O+e367bsX6hsvbr5UPiWRtz/OiVkfDWYovfdt5qeE5sHbmNNcfYgBcys6+GZedE96ExRQ6E4EAsr6/b3N72+gAUTdvNTd
# DATA CRzI0gebu+sfPtx4gHLY4ETdJ/Hxw81Hm3v0NH8xAbsiPN347PHmDj0dj7rHlCPXVmGy1tq5Y1cmk07N9m7hjIy+GI1PR1ovkOia
# DATA yNwFPa1DO+AhDzpg2yRw4y4WIKTD1azulYDPurNp7+hocKjLyGVdTd5rUxPwx3dXV99Z++53b7195507q9/97pq+tWAp7EGk0KLR
# DATA bY7QczvhXqi9O4cbbGEWEXzkn52hbBYZWRd276yri9Eg0tGYnqdZcz6ZKFnYovDp+swNZWu7u7Oxq6ivWssH65/DP59ubHwP/n20
# DATA vbX3Cfzx+cb6jryslC1UoVobTyHOAJtPbLfIf6w3hUOHMA6doEfABbAhacY3o7f9vGfqMeAL8FlykB+OAQDEFJTHgFPr0I7bh5nc
# DATA 11uy05G71T7GDpndbY0dfuPbW91Pth8+gPrPikSfgXtoj3xOxxX4Wp815OYGB2j3+amlI5ZAkXeFoVH4Oa62RO/5QT4dKwbaGxUJ
# DATA hHrjgWX4HkkqmsnGi+PevMDgj8NDShhxon4n1EDCB7zpXHBhM7/f9hs1B07N5lqQmoHmGfeUpTCafFzEgwNxYUyhitgDarZB58xF
# DATA 5uYtck3uEc/30F+yHT23NOlQqd039yxYVXI0n81xqUZgLSwSdMC2eiV5vY5tVWsNhG5X7KEnBXisURpPJdAkP1KLe0/JyzN1racu
# DATA nvTOEtXqiHhBb4g4K0kxAYFf047eM3RLXnFY8bllWy32mtdbvMVrYGj7OlxgrZxB54FepZSJ0NIgfqwtO7cUsWus3WrcXtu7dbv1
# DATA 9nfV//0ggK1JuacPYTU/hNBn1R6TcOfdriYcLTOx4D2DLGwT6OOoN9wFvo7wYyCuYm54cPCrIb/PsgBYLxUmQfDFNyNRpJCxcNMY
# DATA 5yLtc7/bm6WBmLav364TbLs/d+Jbkd15gDBFtgV+lsr8kXNBTNsQZlHjUlnSUGv6fAhRzThr4x+S70Jx3OuPTyHquRDDsNVchnxP
# DATA QLNzOB62xFlgkQu1rgwCRtpn4Wahv1NSF6abrOu4eYglrtlek/8F/nyiFg70TjUxFK3pswN8rJ9gSTlUr3hR2KIuUorum2Z9PJ9B
# DATA pi/3vqAV3lx6X9dC/p80SkdMhtoj0cLVGm3TN6uG9NLj2GzNdtbcFnRP3dNA15DMzRkAfXwXZRt126cS8Ov2rWX6/Fj31ehjHVFV
# DATA iqkclKb+RFF1mnNybpd08lGiIcIpCkwFwVLFe7Y1TsItLDW7MqOkkPodiKZyrbaVZYVDXFe918QjayJCrlCnauRN9ed+Y63j75PK
# DATA a8Pa3frdO3BvUM1lyyyMxA4gNa7W9/WS4hjMRLAjSGfMiehCr2mewHB5UqwC9x0GPM8Pwutb3XA242uJ+Vv5Jga2mVE/7/NovpPc
# DATA N0uTKKFIbZYZqii1B2OSP1djOD3Oqf4T1NwgB+4B7hw4a4EEwxdyvD8SJRrkwz5Kmc6VzR6ckKy4lAOpqR6t5Zf1GAMr41wdQxQZ
# DATA 9Z565ZAkfqPnhawIepuB/y1INfotQvD7922cfLy0Gjz5KPtex9xz1ySHMvXKIoHZztatJmfwbITs6LxQM0s7wVVtFE52+oL8YRAl
# DATA 0ByeKBNHQOALuaGA49keRj/qINHS3bIBaZr8dKHRWm8ycK7emkyq51qrW0PtEwTLQuQNmplvHpw19N7BOB2HJoBIZgIIe0c5GMas
# DATA mUCCF1nTpwzOMFZSJ1uphXmhoahlUXuwSzyGxmHiswCXSR0tHXtVoJ4Z5UWw76BlZ79DmV3qOJeWR4+PjopcqMlX68kaeUG4lWpM
# DATA v4Vz9QHV2NaaQ/qJIGF/iMKdeUPVu4wNZdw4kBW+IqDe/RR/uXm7nRe4ufGLMDgGCloVDiJNQWaZ5agqTj87H2jkY3WZQ0M0rtA9
# DATA 0gbqh70EAUMTde8ejPupF1sK7uaMeLzPvemEYdahyikjmEbfTFTe7wdzMpbkLIpR0xjeWiB0IvTBZBL3gnrzEXi51mL9yO7RXOi7
# DATA C/xwVhRkCiyBsAC4JG6fD5RQ/IXPCp0JgW6Kat6P1VKmTtHulHrYtEaW84t6rwXdi1e6gVXwHRSU3jkYp1ingeEdDqo/+zc1qGUN
# DATA yXHOg2vp08obt0V9uHAoBhbRQImMFWl1yRiwSf6l89lkPivLcF5mTyZvGNNl1AbAGhyALVnVczAGbxqojQdpy7YjjSu6Nh4+14Y/
# DATA U5YxYgiZvGCIS3T+12B09cQHkBkcie/loNAFenRWE28VL4D6s2VUqmpc6gafgJ3gDC4yzgToaMqieXisOlQTRFZ0jbdTG3wlaPz0
# DATA pGu8HaTkK4o5HAns78LdhrCt7z/Z3euuP97s7m1/b2MLiOsOIMYfwrqARYLMw4lJ0a1VxG2nqkfrOz/4cH2r+2R3YweS9aIGj3Wm
# DATA vb4SnlQNxqVHJBI2Yny8usfru7ufbu88kNXpT6BPYnKMUwH/NCwDJDTDM7AvN7GoORasntB/yjtdy7R2wVZ55K8gEwAeQpcqIr6A
# DATA V/8CA8qtAizKuAYsSjToE4Cnsex5Px14koa8jMA2tPJPu61dz+mLLlZoBR+qP1usBqbPqby9UeF5gXrEiFK7DWCsrpig791iE2P/
# DATA kPVihlGLwlYnS2XBwsK+FVk1m8I2KqJ6J70zMNTWpWrXtb5EJocfWn2ndsPWdzJ1t4BrmW/1pbAhd3VJxhMP6rpPQvYP8UJMZVL+
# DATA 0lCK+tKiC5kqs6V5r6AEOJUE5UeW/v7g6ChH6D66EdzDRsdqzoCXKInX48bor8/M9jzlruCx4LlP9eSrh/pPGWfVig73IguCUd1h
# DATA uDGp2ne8noADR6kbOVaHm8p22TvgvkAB4RB5D7O2JYuczt0eat2jtqEwiaZpTS9KGbQEa7dsmU5ESr2HScM/1BPcqI8wR6a/cy+0
# DATA Ug/sSkcsKLSScytkXIB02OufqYfqBovBxvP963pBrlNOtbmGG4HiWrdLGXEOlXhCny74DBR1im3PCm6eup9dpLKLqLxBr0AmG5SB
# DATA R1XRMoZ/PzsvHBesaxENezzNVQ+eHc+M3VxyRHVfJ+G5meyg5SOxy+DGF/WnZ10l9PjBHekDtXrquYkQJcM8kcHw6LiYDyb250wR
# DATA VhgzOXWm96VrMRrzZ8fqkEDXPsCdnqgPgM2hfeEMFNZ+t+7DBh2WjxeCC0VnWPoAxTxrh0GF3UGlKC+4fkDTiL9sBiqETOF1lxc1
# DATA JAZgA6VUZkwmOve0GTtCFsvpukUvraa11qU2gkwavdSVult5ElSJ8ECH1VLkoBqmZe7ejLf2nWTd+iaBfUXJv8OxYresY0oMSA95
# DATA oKMjMQDYjA4HgDyP0PzJgRJQ+8MzugM2ow05sfqvP8XxadbXXs29+HUV8yo/yvd5vKTNhjj4AezvaQ7nb2LO+Wxs5yMK9ABb3VhB
# DATA 0o7mCeGYKJXt8l3XVdszU1l5zGVuMevWt33FhhRbMcNGsqP5tQOZFtt7JUxSD4DPeCfKLlkWjrBHwb0jDI6VocziqKlSbrj7yfqt
# DATA t+/uPnm0i34tlE2PwyCaxXFPvaxNPLTi4/xFf/AMjieqeRJkHhNKxap+Px2lZA5CCRj18eLm9mw4PqilN5j0Z5nLQ4ki95mL8TRd
# DATA 5y10vQOsTnJGWcg8p2Larc0pQw+hgOU6/losZHS9Keqsyfx1LxHTjXqlApueq8dgfWfRi/mUkvzomI77eKjSKCzBlRAJwiBrlIfA
# DATA oTb1YQHuRYoLshP9pqQV9yq1VEukOVi2Aby6NODqooEO0HOOQ8/ba+qGHmsEpbQQKkD6fmndoa1MvC7rjhJPGgTyF4s4j/XkDM0E
# DATA 5dHtwQf6JtTgm1DV1zrePBpqDjttDbXk7h0QHr29uirkBx02bie7laz9vz/5X94GP0C6bxqbYuROZ7IjcYTuwkjZRQGsl7yLiChX
# DATA dB/+o93trQcIqV56VSGCc7Ubh3lqiAzmcSGpEuVL0NuQl15TmLkEAcDmlTQMaL2qijaHQ6lms/Kg3LX/HmJX/Ww833785zu37qx5
# DATA 8Z9ra2t3bv9b/OfvN/5z+3SUjEdKmJ4hulc/T57Ne9N+gvaKe8kXeT7BKCc4YIqHINgD+qWcWR+o5+pAQvFoJCje8DiTnQjh5CcE
# DATA GGHiMtVRHI31j8GE81y+fmTo8TB/YX/MZ4Oh+TXrmVhPm/TJxJHmJxMgFSsre+BimOjMoqAnJhxEnK10ZWd7e09r6gkA2JRrIKSi
# DATA QU3JVh5sfLT+5OFed/vTrY2dLn+Z3hxPZvajdOXJ1qZXY4FEqc//ljXQ1JBo2cr97a29ne2H3cc724Aq6dY2Pzq9KZNKNvt+jbBE
# DATA 0zH0eHdzb+OqtRQksN9/uLmxtXflrgwHFBL4aP2zLlTQ/fDzvY1dcIq0gTLmJTxXIjROYXdv4zOc3zTdfzIazDorD4Q0Z5X+uPVZ
# DATA m4VruoJguO1RPjsdT78A+aDJHkF9yHIx1fO8Qrmk2idKlhmgAZvLrexzSs/OCvDMtrowQjbKlY0X+eEuuB22zZnk85hUbZyb2CtF
# DATA uzU88Qq5VGI3gVO1lcyzsr9J2M6dlU97wOs+PIt0TM2FXtKNjzY/g9nZtzOxBTOBsY6dp5AfeggJZ/QjxUwPYEWfjqRQTNgTfZpE
# DATA UwJOUNFO9dKvP34MLXkN3ceVLVK7QbhLR+n+uf3ywu0L7Ydk7/7jeEc4HpeLkdnCdsga+W6EGeEwqsyBzyXniFgmOZQ9OAQNqBlX
# DATA cdibgA9rl2RueliRcphax//KhHT6lsI70IluMa6mhkY2B5OuUxKz6g1MRr8VN6QEbtaDF8McAYVWE0wDgC8GRRc3zGGvmLmP55i2
# DATA F29Q/m1NgleuJ1zskEN+Nx9DPWr+RvlMuhqljvkVhEJqKzN5OtXSgjFTVWIC6An1VQ+U3pGerncyGKIr8GByF6MY01ZKZn+L4jqY
# DATA pLLNI3UQyC4/gL6dI42/SM7PVxJMM8+yJfzGSxBIjaCmOh6PtdypRMrxFHyoGmur6h4CVtwz3G+T2T311eDwZEKf5uo61NDRXz+c
# DATA q8cTdePhIs/vVhe6uNA9gt/UocHgCO/+14fj69yienpO83CRFLAvknMc/YV935+OJ7K+I4odLhmjfls9SlWb+j8gKnrhKE0wTm1t
# DATA Oh/m2hgnDEpwiNLR0YxiXyj8GD8gEL4cHuB66NPpbmNdU5OWEgP/MLFEWbVF6lYkPvR38w4BPWi9XG9E3quYtDpRdVN1GhSoNyro
# DATA ogjxIkdpP0dPiHBbPSXs6VjH8QjSDk1BuYNTZm53ejiNQ/zvEf43ZUIl2s/CLyrKcoaxQ3VZPB2M+uPTGoTA8t/GW3Ad6VHfjFr1
# DATA kryRD4djcOBHb0E1qvv5VImGSDBAjoR48oTJZXI4VdfpnJOV07y89vJj0egSUk7W19gDV9sHgqqoadsaJ+NT8NsjWXoAZmlky6DR
# DATA VXyC7M6asxeK+A0Akw6gypqWUCsJozdFL9U/flrcsOdf/Xh6DnoZnAR1gVX8AvQ6zUdKqtx8uLm1UZp8MzY1BU62N+kp7gzGj1w4
# DATA Z6z2EDso5jQpImmeTNRlHo9sQplreKLQxgK2dI0RQbQE7aizgg5GorNlNSXwa9mmr7kIaJBEIyFfPEHxzWAVHSQqCK+7LOHdS46G
# DATA vWeFZs33FMF7KgLhqV61wDncOeY+NyE+MTucJH28Uvx72xhRUFlXFh5iIigYDEhnb8FipbA10ncxPvMijR+f6ELJRtUsXa1FniP4
# DATA c+3tE+qDJjYSlpdFFHZGAmg742qFDt1V3lVS2tjJj+YUXp5weR0a0a/j7W087aEPlb7JNU++gNvTBJTjbWyKvKUwKlWJRO20iXux
# DATA EYMn9lD3jvoWbQ/q9tD2oDUaM4lu5q1xezIdpJlwSphAXlvGQhMjrMzwzDmB44J84TmHofnOM+WoYpyn1JbQuTgR25HSsncBYaKG
# DATA KCPdRXmiUa5Gkf3d1fq5/eYiDVI569wMU1G1IwfKe8lbXPNb6nasDtBTk8IdO8rZB2UXue/tK1xQ68mNqiECz1F0QfZae3YMRjMn
# DATA LNUWgV9333779ttVO1h7UtD1SjhOqp6DXxdqK5qnxwPFCVL1zI2CVg9KEy3TZAQ+ffo57fvgNQd/eEXQ7S/yNRDiWqb+6c7VGK4h
# DATA SpW6Yubq14LyGHX5h8nqePXWrar5eTICd+/kyUefJmIddb0yvIQa0ik8hao7n/UYbEUXom74/AueNne7m7s7Gx/X9Fe6rzga+bBk
# DATA wP534RhfY5wcBGYHgjZCuHpSGlN/EsjXxBk09MvYI9ZueZlOy+qo6fAz1/LtRtOobwp1981r4hCjPJvWPmgp0pB9sL/a+G7nfK3+
# DATA 9gUf6DoPKauk8jAp3C3MLzAfnfBFn+zFRYxYM+mho+hFpxInohrrl6F7XqIJ4JnqCBLMOHC7+URnBIspVNLSryFbxBJfoc3eLkUc
# DATA WMhWK1J7WzFi2bY4dBL3AnOMZYD0nQ6Gnas8qd/ACEpHEfdS8HYGb843tOYymQArV00OXbin14nfXZGPGXUt3AVOxs9zh4FdlZsw
# DATA JG7LkogKJYwWBNj/AENo4VEWWkfBQYDewa9b2tkcmewkxlvxq4lhqdbZgWpZhsWiepKniT4L2cd/P9zSDDTOQcx6qgtYV69pFR/4
# DATA b42h+u+Qqb0PPO0SrDY+SYtYrbCiK8aH4DtOVOlTX51+n5p56mmx+amjwn6MS8GWiBowzF7jaL3xUbN1s/NWppXYNctJFW+t21/Z
# DATA B5nPWv1VwV4unKNwcipZr7+TNHXAxvbXOh6uEdAnEizsR9faTFvggk8U5KQ3IcwmquZWR0f31sGLCb/wTv/yoznIh2Nwn5+NVUfG
# DATA s2N0v0ctjXT5VzQ3ZrVgWmshDtW93wQCRMivwzhu1PYjjK0jZkYnYJTMDsydqY3yT2dj5IWjs9SwIvXfTKAuoplIHtyFzBeHwbyI
# DATA R+GmLV7A3T1Oy+GZOvjoG2O8ZtzOOMzOiguHNL5AOlkkXYXVl0zVQunDjeVGk568zptzgab34JS0Vi7dI2+OwcKmZu7iskSJjQrG
# DATA ngb38zo7McKBVbd7lmSyTNzds5VLLqTdjEslcNLb3RO3IrPMEtgw743mk+4EM84SoqR2mHTVG+qdyeMuc2RRECVpq3oHxXg4V9NL
# DATA wATNJhufSME0KyqY9pFmSNwj/KoF0zw7vhBIHyblOEJ73JiCL3SRU94ulhiKjLREnYoAIsSSa9vamkOPefM8Q27OrfHsI/D4iLh0
# DATA B7AdDEiE/P7h1vdq0I7h9QsIdDAFLGSpWTD9vJDwHChjmQBJOzN4OkBJN7WLKXtoesXCBpg+gxPrdN2IGzpWqRa2htENsksU7uBU
# DATA Yubm+3ufZVm8Wb8KR4Z6sLnjzmm8EorD9iqqBdKYUxNMl36AVApGtiafsnDlul9k2aXXFTmvXJzYCvNxhan1ziqCq9JZpTB3r0PO
# DATA gQ0OeIQPxNO1YAOcjGV76+HnfjoW+3vrQ0ie4tCninPjA5tWZXGZHsQUy3x44Rs8tchZ4D+jcS2rlr9LV1wchSS685fdHRHssuV2
# DATA hEfsBDqykbxrFAru4OhyaDkUzZZu/r7ciQYe1+sBLxReLfro06puy7OjxrsW8JI31+HxYNif8qbh/VfJWSxLlhwkFMe4Cxwhqpux
# DATA OH567xR4fKbUPvrcKv7tIPcA78Ak6MA3grcShJgbyQCIzjhTlYVxOLO6pyZSXQzOnGUtIutqBqM5Kvas6WZdDCYRv5CzSF/xVfto
# DATA DDKyvpgXzLwjbU5zE9aJv53F1iV88UAJMj6yLGopGMSpxApAWCOXMQAY7m9NAE4eB7dbaAGtxTYcOBTGNxyfKYeYovvhTcLbyXX4
# DATA ytrd2+/esfAA8Fkg7vu0DDo36Q2mBea1LmLwugJTnkF66hqTZYRBdOG2ZLgeqmKJnSgwOMikTOnqMT7V174SyBJA/DgAWAHEksG0
# DATA zN2MxOT3NT6AnA9dHHoXvGba+KdzxCVcD2VhR8ieZXaFGIXvMKUe8aZAZwMS/Wvw97QLqbfsfkXjvHle1SwJ+kM1DLUT2VOrSBoN
# DATA /JoyXzJ0wymlAwBTnrP98FCLTjStZBzsSotjkTmT7G3yFSFeOiYIkYIdW9zB/qESCX4GmzV13L+0igJr0Uk4O5lBNZr1Do+7jEMp
# DATA RoTqWVjzq8zvDlXHtVfOcLh3uF307MviJph0n9DMOvsW1Wy1fvfWRep3u3rb8bD1N96iv4EFJ+XKIcbJUrU3yasgVX9wq7QnUCSC
# DATA 6CwojJF2qmvN4jgNpTmjs3NIHNXgUDUW1Z6MBiZeJQgy1kvFHdABQv2W1IERWH5pDHSZrkSUgiTuoDOnoqTfwmc18L1XrKqQkVq6
# DATA E6STWr6DukM14PNYPR6T2wj7Az/3W7cQz2k/9WIFDnrF8dMROwoljXz+dIRoQQ4thY1I1YCKDjFVQT4ByNL8MEnNZjVlYFxUAjQD
# DATA WSSTJY0lOrEQJAy3mrapb//tlsb6czYEIpWgRQIiAFh5yJ/bqtUromVUCP6rC4Eioxi8YMfeyXx0OJtT2PDhcW9atNN7f/jj996v
# DATA ZalXG5hYZnkxAT9IbFVVD3V4paCVHMGn0UXduamCf1YNizFsEg6F7ST+qedudN5KOZ1M9HJY8j/8wFm27zC+4r9DLQZhzMDv/9H5
# DATA vWz90OHxFGSuHuSJggG9B2kuUKmhn5mKM3zOYIr8rPBvmqXbxNsqfNAtibvcTtPHSMkuEna4ZiiWukAMCyBZ6IurHsCxOSRvSA+H
# DATA zObD1e85+636s/F2c22tueo9udXUgYAXEkqLZwSEdNJK0IP91Q5Ur7ssXqx1GN5a0Ys0SoROpyAWTxG/0Y9KQHe6zRS5Tk0T4fnR
# DATA aVcHJCCeiEmLbaaHnlogH+5MC4bA7WVIcnTjjECmh/deIkuqm9+tS1IJmkgdx5noI7Qvq235bZju8ucaulZPK5y/Q5Mu2J/SZfoF
# DATA MiIlMMKo0wb85kBzPbvwbwNUAsDmaB4VGZqVFkVvXCyrAR012LZaUDMP3Fse4aifv0jawRzTdjgeoBsjFHlPLkrLxRHE6cRiuPVo
# DATA ZKT7gk/fAqOts6ZiU5oiuDnx032nRh+jj8q3uYtxK4IZuL7mOTVm8QrXzJKXSw2w2sShq73FPZ7sgReS1OfA2Olm4mzXsFziowAX
# DATA gzwKde1msBkDADjgaSzFbKMf8tTtFvVDPccQOpOxWh9EWCW933FhAq0HHnB9l5GicW8yIO+41jd3S5gphvGFuu/YymO3AEN2nNJR
# DATA s05QKrxA+PCsasE+nlNohJG6TOMAS4qcWaDRm4rD6L84ACwg+RNi8LNoQ4Csyzcic4vwYwg1xA8virk64TH05yV6vb9yV3ojgDtS
# DATA V/EBAeqhVkN3KGUj02P0wdC5SWRuae1IQlczp3gA6SxvSOQ/g0ijmp+wl8n71snEUe1MMoq/8PxJ9NfChwVWz1a4yOQssozAPCfO
# DATA GBwdplweBxmtRk1RjiZdSEOpm16ibj9SEFS6gYJ+wRbWK2XR8MjDITqIsjHEkhRhsyREM0mircRLAXhpiq3KIwTt3rMdGhMsULoS
# DATA rbMWqzStPP7IPUokWHe7mz4yYgWfZXGIsJt04i9Jd35v81a6BeQSm+RtyCdIQ1EcKsFEa6RWwl7Gp86lTBhxfg+M2kw2wLNkNPa2
# DATA l6eHJbN1obmO8MTWMZEn4+eA92BU5AQyIx6Ao6evHZCxzXXwHtIaggmBtrVdTbBgNtgD6Csw3ixzNFQuwrTtq1FlDWYlPgYmWe0Y
# DATA DdzQ+xovFnLDUBGGTdQO1E3E753Oxqlu2HWH5JjRIcUAdE2cmXbEFVYXrSf5CDNXZWxQwB+knHV7HNAcWhctknkzXlvkzplllQIf
# DATA LrHJ6sJe9OziI7a1GbEWbOC7mzp/Y38gcCjTUOEYLhOHFnubyY1yF9vJSJgDxg+LO5c4fI8zlWCi7b3DCZ0KhG0PPGoN9dfdaidu
# DATA PPVyLhox0C9v8fwR2uWzwdpZthQYmLd0FAkeWztNZbF85ZppxwTw8/KXxgVDiKwNf3eZxXEIVrg0vjOcr2l2UfRog3Zt/2tpiR9h
# DATA icdOulAhc5RewqtnYW3hlmK3Pd5Zce+fcM/qAbeDSVhmQ/rrWgtc5tgnKuYxV+bYd8Ut7LkYRvYwzfbNxVvZmKBovBpTrvDZ4rA3
# DATA KmWJmmfWBStcgp+u6PA1P22c4DrBTYEbCpp0DJTGWg73HjZKTseTAbI5gOtogv4RMaxq+FPD2zX7MuUR+HcoxhPUynVJV+W4g+40
# DATA H/bOGo53bQO8a5sA6ZqSD1XTRTWUzrMJd8L4ei9yjQIfUu0JW+6ZxVAOPqwD/1kbTGwOTohvTZspSgPqBxpQJyQJDCaBK1dM/Vnm
# DATA w2VrwyuI7gf4mrHW6w66fkzgT9REUQmRILRJEbjZomnBVVCjZRv0ES/L+WBy0YRA1JUwzbJD0rF4Pbmz+t27cshGcDtKDQTL05GB
# DATA XXk8Lhh6pQBli2ooaRxVQ6+4/ZKENoSd8CdMUbW7HvyEdm4EEj+tCB2ufdDC6OEfMw5DFsA72JArteoXScgAVPU29PjOndscc5yw
# DATA 4SG5Pj1sHPZUFWq4Xm0NVfy6Q7nBsK1o8/PedNDD1agtjHtW24S7yvNykbj9qeJZR+nhjKkOJuVhPwlK11k5ErVSYfcxp2nX7iU4
# DATA Rfo6zdtdv/Rv4g75gGi2lGEagDZl52t1NLDq1Nl+k3bCIpvjDilMJyh9Vx4np4fttrccTpIj2ax7CP1JcIxSg6inHZ4vyZ2xI05F
# DATA YeRz0QScA8UU96kSPEKh5FrR0wiDBeexk94U+Ch49BP9QG6PfMHssRbsLF9LVRyrST4kFIeD3EDsppe4XhwpcQGaJN5YZXCl/qht
# DATA qIN5R4OAfAGD831tqBzxQoSuEm5cOKvcE3ifiVyX8FnJddIVUQADK/GFkzKD9nE+nDgGf8dlyNp/dO+5fJmyo0bvXUtjFJnu6egb
# DATA gKYDYgCFg112vRrcTXUGrRs0uGgFl4B/c2rLYgeHl6pkmpe8B1Nnl1jjaJvCG8yRRkuFvJWVf+8h+kkhdTg+NDgOjKx3dDiaDckB
# DATA Qr3sssuubh+epaFrmylqsr+EzrumDHvw3t/ZWN/TDrs7Dz7dWeTMC1aUu9qK4gaNeM63tv3ft+et6wZ9WRdcmDLAbNYzJ/01cZ2a
# DATA R7iC0j+ZnsN8dTc+s8XPwNEuDlEBqBdgp3SmLa7j61L4ig5VKVxPK/00asm+QpxrOdgPR2PpgyPC0IsWtjSAgDhDZLwrSl1LRbEe
# DATA V0Y434APpdylrhomfIimTFF8ClarxcxvbcpCZ+907dWreKtpX+kqN7Urm/VWKswfUs8mlK/GurgSvPKvr5dxJbyERp6tqltj6ZgZ
# DATA auFDMeOeDW35YqCIbeiN6kAkdevVl3e49ftrnIWTVnaefF+3ewlrcvaDoY1Dq4MZAuxU6lsni/o64Md1m4Bjefuxv1n7vpOFhNj3
# DATA PT+qdSPWfT7GnxZtnuoNVLFHqiayci+85iSWT2T5ZEZ6Ucb6/V1ZMt9u+Glhw5tCSr00FtvVyDP3BNVLZVGwo1pKKLuHsyFS5kGh
# DATA wekaSqBD5eJi/F0hnAlAxDS9ykGVei9wHm+CbvOL/KyoSQ4Z4xilQbiRYfZU86OGuldBIhu3cRtQBj5si3R1da9D0fwzNj/F9ATV
# DATA aCuRtDIMMl+S00NmS2oierS+0dfwV3Nja3tja6+emF97G48e731uHmx8trm7V5WopZxU0gHwDLO0gIrcU0S58a0h6DoDRa8TFbkU
# DATA lEEZAQdQR2FLFl43qCGkoycGYE8+PwiArASabQV4x+8B4ko1CRJ/gKqB9xAHgKjSFkHFA3ANFKu9V1K6XoA5RDIyraqfuBJrpWSb
# DATA Np+ml2rTeGw/H4znRTcSQBK9bkmcCVTvxkuZyUHVIkfWONsDoStk42UmK2H84i8dy7LzakUgK1lQt4ANuq/bCRqnY73xrNTulGkH
# DATA r9iH1tMLMuiI8AQ8Cct9lGi/LPrGGTWo4gJp1nNEozPddpGKnSG8JtIpkHG0wQS6gHoSDdwCOtwJ7CRYjYsCUY6xuMRpEEgpYwzk
# DATA O6eIdazVRyST0Y0WbCzsn/ZcpWwr1gga4A/5OA7O/vS1In5tcdglpwofLyEy97gxul10kui6JzaQIc/Z3NsyZkjrN9JKJNCYezRb
# DATA bq/Ua7t7W2LbXsQBz1DAco6hOzVsinbOXyeiD/YPY1ueGEKXC8+Z57OQRZv2CnWCMxsWKVkZ5wggfe3PTyZs2cz89SS1q1GwXkUe
# DATA CkuSO8zriIWEky2DFiIgF4EY5e1wIUIF+hdXNWEsHYjA28ToyxgUGx+wyuSCS0uc1dZ0AVEiu+jfSuSk6Q3DKMhyw5YCbPsmCDX8
# DATA faSb5QOsvBAsWvAIXV92x5V8KnHknBxmmK7sSonM8L2XFIviHJxMXiia0qBx3/H4lcSLMC5aJ5Uyteo3iPahbgtczhvsiE7fAddM
# DATA 6yLcwfxARSHGnA1mohGDcdep6HaDG60sgoSyMSHnvTDB2erCjxuarMYThdmqUPiuqk3d1v2OQEqzeOHBCM0cwQdVDQQqu7Jpc2I9
# DATA dZIzKhvLdIY5yXRwTdssaKioQemI8k2jiFQWLekgv4EA3ypPy5XusMjmpZOI9EvuRJm+lW5CMnYavxQCnysyBaBLHO1jxb5wSH5f
# DATA vGMggUiccGOvJyZdN0XwLtEYBpo5B5LPqRvDE64hFiK/ULcPTvQAfVepKl2kRFusSHsjyrSIKktv76ZzYSi5J4TxGtlregW6c8cQ
# DATA dhi9d1Qay4CSFraEbGzVVGjtAPEto9vhnzG1XPWO9SivhUGqvJbGQal90x8kmDgavIAAJdXjBi2qQC56Ph70CzRP3UST9VRx/kKR
# DATA 2+m4sCkVpkWzVJnwLVzwdbOXVj9cuW8wH8Lg6dhMlzV6OkZOD4YIKioDtpfmQEaRixsCIzuJhIe4T+0+4YCAfGoQQWqxDcwMUOun
# DATA jnRxazuC4HR7WzSHDpVqlgkF58GA7wbnyFWmmc8sJrQLz7zgAMWJ5KW0Qj4JNZnWBT2rRMcwyg2f4QkNBwZLOZSKFauVhK61DO3V
# DATA 7rFXzkcnK6s2+IpZgoISDr0cftpTErhe2/V4UFoFCGS0vPWsfb07bXTLodTsbTSRMiHY+e4OR2VdZJsHM7osC3hzm70ylT0dcX+1
# DATA 3shgF8NPls11abxQtCPlmtFsCQtFCfmhm9qbpjue9oKEfC/AoWKbonxadvHz9o7MUhUwFVPFEhmQOenxv778r+jNBtvyG8r9uzD/
# DATA 79rqrburb3v5f1dvvXPn3/L/fhv/85Py6t/F7HL5eQ9B4VBEs/VC0nT1vfk5OxleMm9vPXk8n+aPAW+nJI1vfqikiSKauvfMPIak
# DATA 6YoU3F/fW3+4/XH38freJ1rSsCp7a7pOzdnoKsmjNxw/I19LcKnTdehks7c406xMOPtofWvzo43dPZuRFhx68RWYmh+u09O79Ahj
# DATA H3WO2rt3wny2kJJF1I7m6c2tj8036r37Qn94906kc6bUg43HOA3vruzuqR51t9YfocNr06RAIoK/8kfbT3a21h9GCjRE/kAujFJ/
# DATA pCpy39zZuL+x+XjPFLA1HfQOv5hPuJLthw+6u3tPPgQzYfretf4YNxluoPffg/8mw97oWft6Prr+/nsA+I+YQUU+a19HSE71FIPh
# DATA 3udYj/du0s/3JvoJ3A6sJ/B7Nyfvv3cTq4dIjs0HG1t7mx9tbuxQmNDh+GQyAI6GUGoaRw1h1O68c/H0B2prfLLxWaTsEWLw371D
# DATA Zfa2v7exVVrq9i0qtfHZ3sbW7ub21i5aiprQK4zsOSwK/PeH9E/x/Bn+O3sx48coF6bNF1z+ND9QR3VwpJh9eqF2/+Gwp67Iu2qy
# DATA 6UZpL5dGV1zoULJuCNvoQzYuhGushmpk7Z3pTfrgyeOHm/dhI/7R7vZW93sbnzt2kTgwowvKyH2HmSAE2FbUOigUKoTXeHA2C9xl
# DATA GBgzCvfqhbktgf/YFQCQLDTWJNIcy/Mw8ge5eLqTH84xLITWKeLxEszj5tb31x9uPsBZVFc7pKz4jZ4eJHEeeqmHmWGzBWdOrhWA
# DATA umCMU/Vr7V3UZ6RPn2J4GL6o6NiTrd31jza667u7G3tIgtPMwVKXhF6mx4NbRRxSHe6shHF7TaOraoAPA7IOKB9v+8BkEN4eA0pc
# DATA b/xAYyWaP7tNPOjffRvxEnvTWRRGDV7AJJxTaE6zmV5QROB0JoDtmmn0Y68btQ9aitX+eDId/bg3f/Hj0Xz4Y0Uv9tdUt348nMzw
# DATA j0wVetps3sg+4F5hts/N8EpwxL1woeczE65YzI+OBi/U9j3NIUENX+gtEcqusKIRjNpuf4yS9qX3nbOsvPfeT269fXuJI/Bg+9H6
# DATA 5lYsEZghZlhjcwp5sSe4Pmq16LAP+qOe+qnPfq84HAzUb56oMsjIy5xQ3T15RiUmI+e+puFqoJoKfE+1JSRrurt2od/gLlGsThol
# DATA ykPsYLKhrCXdOsVKM82y7LITH6XRoMsMcLAdp7Q3kGBBb3K495mammqnHY+nS+xrAqWw2/r/7wkXYDqeKWFppsgmvABb6ozEX3g2
# DATA OFBTWaAiAvTRL+6sri5g2ThBu58/eri59T3XkzaeD6E6d8GCxuSirG/dV+L19o7baG1ckMMpXPMRo5NME+VNRt0IKzM9VGVwWGa2
# DATA Pt3ZRM+ukiHYeWuLeRN+tgV647z+bGJntrb3uurDjfuqH59fuiPogXD1VBJL91DV9+Th+g5ed0qzQXTJMEMUBUMvsO1Y0hZJe6xm
# DATA Njjc5mhztOoNecQ7WZDp2p7luLaze9L7Irc5OGzKEIToe/ttp9v2z/JjhRTNthqQNWwUxyqasgOOzaHbQxo3dKJ0StFM1KVJsekG
# DATA 6LfnXTgt9RfCiRWGNXfYoWOQOuZ2tfHEc9Zo6qp60z3qt6nFQEFtBxJxPi/L/MGNRNJ/mOMTWtMq+lGpswarG+WClsF17qRUenRV
# DATA RtfZXSFPAG8AP5dK+cER7keUCb3tzY5mNGNwU7TTQuwleP3h5ta6IkHwMmZ+7IocLNhcJrKhKNkt751EEL9NUCaVWDInigbdFsTL
# DATA PnIjLu3zRdlOfLqG+p2Hm48298L8JtzbsgwnvaNZPl04ulgeFHSjt30ejMZ1bwjy9wkE13RHBApew1bNV+YXfWR+mm8qhCsc//1P
# DATA 1rc+3ngQplYpiRp2SEzL28QmXbtjgdfCwDUjDLTckFTXICxskvENXX3cV6rpBxFnvXnD+0jslgbZPlGM3V9recC3OluKbQMugFi5
# DATA oTuxSORKqhClgthSTHStjHjWipYrSlJlST0uI0zREtvOXToAOaA5zGTISeINsr+KfFOi3Wxx7FQJfb6csXLh9ghtjPIIu/Mt3kTY
# DATA KZ2zgG9GuTivCWjZtE6+FlPvTXpnUAa4FUG8CZW/E3kc6PKrE3Ytc68nysZ1Ptrc3d3c+ji83TvdZaC1tu63r2q0iC9Pp5RxwUXf
# DATA meZHA4DsTnWzoPWD3wGLw4YkzAZ9a/QsXMBNwkBpV/EFQuzwU+B/C7ic1gQ4c/JA/SuzIqji094Qk0NDG4jCzt0yuRsYvwkwXAix
# DATA vVfMyPW0xt/zuUzz571hmlUgAdtqmgBjWceq7o/xNWEDY7CbV6zpJnVS3PYNDB34G4+FR9GF7vttexlyJ9MafEiow/TZG+jLtAfe
# DATA MlCx0X1JRXdcXb17Npr1XkS11IoPq2m8vMI60seIZgwVY73TjBEunCO87NmUghcLXWQ0gIpLVJOk2cccTXgq8hkLV9fASlMcHucn
# DATA Pe2dXpDyF3cTFNrX7zt++KT71jtYS82UFqHGpwWbK/a5D52SkUBRgYftKPfhHer2HVvlFbsUMRip+vFurZpxYYDCPnqTrZ7wXA/6
# DATA GC8HBj2KIjABDIjvCKHPOP8B1wrb2IfKOq7C2Rr/pJJVl8Vi5pfVkMba0+par00wYnn5mvhpk9TQBmhcP4fNftJ7MTiZn5SlWJH5
# DATA VLxUKjzhXJMx2+kKQY9ZM9O5tgpuSDVvVm/fXc06WXYFYiMjxhk9EmePlqkKt50hBcwmgNe39T6lAHe9Ua0F/TI9xA+ciPZhHzEC
# DATA YbuFeVqc+ChCSIpGSJF9zQWK1CNUD5uHSv6CpiAWcqQb5fGJ4XNjdqOkT1+srqKCW/eDdwn/9Il3tgAD6PITpNEgz89Jv39x4XRH
# DATA C/Y4SmHzQgN2tqxMT1V3FeG5v/HJ9sMHGztdgHPd+GzP6wnNHESs1Lx5dZXCKSb1oF5o8xZtRZjUO6t34q+i1OM87R2M5zNjk8df
# DATA N0UDF80Bpm7K0SWCt+lSms6djf/hibpcPlCS6scbu1Z8dBB/Ct6dHhAE+NEBYDeaQ1FeNiG0Tpoh+0TfR0ae2RW3rVZykjXB1gk3
# DATA 6Wa61GhA3Fbr9vDhJhgRQ0O+oaAdIgilhiJP1tcZUM8VCWsZqqaJGnkQVvCH7EJyIe82QYKeOs8dqw5DD0ZiRmi/DHwhYMJa+ghY
# DATA aV0ckTq6rWgUTaqmnvzJfDxjx+DMkIbg0Nho+1ygOVbQJQZbliRWU6nMJIyCvWKsqYvJhuuBzwZBPVfEn+cnVRVWf38FOW5nYwvo
# DATA ghTjYnuHlg/9uMy8q7lQSzTT+mt6DPIf26d5maVM5W0TA4zBNWnC4co0EfPV97a2P90iyqolK7fzYr8V+7r6jtl6xnR6NjqUijCh
# DATA 62pHdF3L6Si+NfV3oLlARRIMKaZwiOq3q5Q2MliYRPZAaXMJbfanO3KwTgTNxmf3H37jam5W/UDkTYmym5W/NGy8kPivjobz4tgF
# DATA qqraLq4FwtMt+6oos3aBDpqXg2hB33H74N1eExEM7PeRjwrFjbroatHmBBdA0boAasT5Fotc7aieWvKiXUvrQOBbaaazXWXBDZb7
# DATA oT44GRzy1MrOlOwCOH3jaW96lpD1UzqHCvdHnPYGAP+Ch2kT/nNHMZLj/AUbWmhdTG11f0YiquAKLd7yR3mBypHXTrMr0b8w6XY8
# DATA MD/2NZMJQTGK6WHXoQPqUBazbglpsJStKV8FNICJL7VZYmxl2AFTzuwEfhE1JDgT/uZMmwamsdKkKTrGsxdXgaqTBvdIk8uZQ1Vp
# DATA FBSdFuSTh8fl+eSNHWSaH6o7pED4n41nqJ+j2FKAg+UEgtyQuhWK5ID8vuXeqKYQ9z5BkssFmpPxpJZ5G16XdWOlHJbk2GuWIGPO
# DATA ClL9pQemlP/Rd98oB4TE9YOcmU6Bxvqp4G2Yb1388jMJ8cjCoXO9rahPILxEgbm0lFS40cbA/KIRF3RQZOESv5+EHuatUo+zuHC3
# DATA t7MRmkb9MwVI/jjs5CaNBBcoPgSyV1EptFipL4fjUx0RXMRQOGQ6gtngea7ZgP7dnY1rjGYKMWRq79Wysgmsdj/CxXwdr6wyC1Ac
# DATA ZsUODFfUpExJbURx3Yw6K/9eH2X9PUtcuAvAXB3/shzkZQn7VYlxUcAdewEQDaJfrUqXxytuQksd32o7XSkt3R88ywug1BwV0yyO
# DATA e7fevlsrr/+bcKyIAuy8hrNF7H+XcMAoWds36JRxzV0e9IHQDwajMR5BxydCfqF+Zq2FHrPLuDiUn0ObltfteeVnxHDNx4v7eMAI
# DATA AdK55ETddwGo8W7d1pQtdhDm9cEaW0vl+36dCbJHpzmfgA9bDRte/JGd2QbpjJf4jhReZoLWvuHFX86Vp6Sj37onz5scfcB+ED/Q
# DATA cp5wOLwH1NWK/qrJ+OeomqBUbLqE0wNLyB7JNpc4rW5j8SjLZP+MvgZBblyFjfFil4Cmjm97DK/EE9cd06X03QtjEDNX0YTYq6pX
# DATA 3DfSG3B3Y+9Mv2tXtIp+MRiRVpa1WqiYRbWWtdnBa3W3CW13V7Oj2sfYeIeTszvwEQiK4DcXGeK+7fgy1kL/kyDox2gbsSBPRAdn
# DATA zX0UMQxRAVbu2rkPhmBsZc4HEZtZaRu4Gt54P9n4LBwollsqMIQiBvas6tNqsVk+GowSp8OhkS1mYIvY67G6ys5jiUsZNWXPl3Ba
# DATA BIaTgxvvZDg+A0i1mAbSvlV3GRM960jAmN9oisGwkQ3ceL6m04+5iiSpC6UqAh+nDSQ/XmRJGK3iuQbnkN4R68MtS39f1roIQ02D
# DATA gJfH+RShItmXpATiO852Pnyy+3noM+Lc6qVsK4GQqoTqiI4uNkNSGzGaRfKmciz6SfH8cDoL3tJjDJNWMovr+k2vHqqd8eFDSEaz
# DATA toyGLkDWcq4Wy6RwUfMifm99GCxWNQ77ZRbp6nliuqovCJxeG+ZHEAU5eHY8cxltcVY0gRIrWnPiJJpSDHb+Is3iGe4JV2twwFpg
# DATA gjlo3n/w8CFn2ZgXeRfhDgS+z9F8xDgkZktxFYRuqTZIb3ZLbSsLAak6ab4qS6RpO6SLNnvTZ9gj0MZx3w67CFhpfoHzR3ciHix4
# DATA PVfvO24rgBQDkfdtp5JQPwpzj/dD+KOrdb36La0JvMa/uhElqm6x5lSAgjGr9OEF5d+sO9W4pfCNLnYLU9StliZQZ4D0vhifWjVa
# DATA VGvowwIQ2mvyBex+vmuSBSBNM7+2H29t7+0+efz4omIN6WDw4akdorsraP4UHzVPrAkFkz+QgyQoWIqZOhwwU472Wr+3O1EzF1Pe
# DATA UwuLNzHNcNw3YwPUK+t7m9tbpGvZFXmxlz5kkTOy8HCVnp6FJyg6mvW97Ueb97vamKz4bffJ1vr31zcfgju59An6Vo7bskcuOHa0
# DATA 7KSYwT+Doyc3DBQTv7slhiNzFL0q5TFjp2A+Z2Glbmm51/iTNR/N1Ya0Vh3HcFUXHiMDNVXKoNGWhUJl7JithCz2avuJzFs8c9Io
# DATA 4J1Gtidd027RTX+dutpc7n1iSAZhqSB8nxAvXcOncWEhQiFAF6IIimRqsJXpXt5MUmqtSOFvI5TCdc6hN7q9tqgEfSnpOYj9fuUF
# DATA GxZ0aes9wu+XDOH+cP3+9548RpzWqpB0yp0UCOtxFcAYMCPBUqfIHXieofOV+DawREdVA9Peqb5ml9wRnNuBxenx3Eaqbv5hxgWR
# DATA qdqmWDFpGKzz02GuJC1nA/Wmh8dgF2iV6R+4gOqrRPqp0Ei8AZ2C7aBRIdQZse7b1iUwilGgUuBLve0o1hDuuDKckmqIDPday4fY
# DATA cbralxf1UB2hJwSnrBNkOq5FtQNcerF6gAtm2fIaAjqxqZRk7M6yp8C5JFMYg78NZeGSwxEtnUUSlJgN69ECiBqQpxvJXe80JJ8o
# DATA tlglD0/MIqmLyZerVA2bEPzBU+HZ2IaY5oLCK6fgVpM7h11wkXoyG3+RKxFyPOzXk1F+yoindWZRErlDr0OMtK3Y/AolXafAbtG0
# DATA I+YJFmEBlPv5c5hT8Y37cqlbKc0x6sM+393beCRkQL09nCbUZqkJ9DJwAcIpEm4NXjQ9V4PR/qurbmRP2UoKNU58S5uAlWhJlwYb
# DATA rbUhoq1kTdPRViU9qwfClyRmrQgl05S4hVsm/Jz2fit5naN0kfm+Q5o/6X1GzjIOD01PT08phA02oSJb8Z0KBdSLy8UxM0P05hf3
# DATA hfqbjxDLS5y0B8QGudshS8awz9Om5Kn8VP0NB86ZQiiz+wZm0KtVLwqf7ZQONzzAPy5kDJbZTcibtRuvh3x4I7m1aAbNF9Larv31
# DATA nJWTMITk3BkFdiKZ6GgwGhTHZfTM0YPyDUJ4zOYHsPl96Qt3jszl9Cwo4jgHYokYZRCZwJahKEHTUe2jS1GRb9Pu59FkTq4GeqU7
# DATA gmoSVUMkpJhTT1K5up4aX/+4XAfakGPwVLzBGapo3Kj2uIo6zXoWiXymG5HLaGT0Ii9y3e6/ID1mUUSz6SzaSlTND9UJGaGvXOme
# DATA lSpJLh6a//SLK1sAuYJ6yXF8fbGbyJlLx5hqMcGqC/pkJHFLTt6cTL6E2Q476wmpiMMZWrGoaBaX3cVgOxouX+6CmOQeXqJj0vSS
# DATA An0c2c+X8GEVOvXE/KBFiIj80dmCxVtCoMdipZcIWuSlbxFc3LQajbvyAO8slZToqaket67zMjeOvZ31rd31+3s2WknDoccM4vZS
# DATA g1Jp6e3JvTpwRaT6XIZvuBtz5TLCaORTwXasiGg5y0Kul7+YKFEWIyTFPgiypzuLzuDvdPGEc6Mrec116S6jHll0ETmcT1GH1X4t
# DATA GYrtRM81d4I2Hb5X5992+TNtmIQkVVDe+JNgJof4dAbXUN19c5+0591m5BniZrHzjm9wZtq6AwvV/jSvrqhLST4F0VmpEkSqdEly
# DATA dzhiwCVUBFxX38y9kWyMgrWUOAk98HTwDIPB3KPlfrriGsXDcVEtWfWmv+Rt356xZ7kjx+nlhVmnHFw8EVE7iLkR8UjlbSjexyv0
# DATA 04qNbiv1xD8AvigdPyZw3/BGyR94u7p87HZbRq7X2FXbaETGRfk2IoyKnvqoe6XiaGCqp/ZNne7GvUQnBQWqh+ehghbVo0cGx4zz
# DATA LrfbgokXS1Sh4bnMUCIDkCQQO7gcV2HbzP3t72/sfA4h5R893Ly/l2ZVdMsMd/HxCocVrmS4OGTrLCFZ5rSbPmH6Jf54IbWsHPC3
# DATA yRu5wDXDcNxUzeVcbCn02QhvWpxFUEeBWVmi8oiyNsKWZvVnVir8SGMdzq/fku4BX9ekhdBfCr70nfMdhJVGmn3G9q7V7yTps3yU
# DATA T3FLqg/1OfH0PsZTsWUENuO7uEAYudC3ZHVJng16Q4q21qfVccPhh+VxaMYlIx71dZk4Z6NzuEyos+7gG4r1ctQ0Osbi8uFdZP4w
# DATA DIIhA8DlKha4dTSYYpDJCNIzcQnfX0Lb+bFoeYJjb1H8Ly26ogTYgGtj2HS193XgIOOFblFzy4ZuxcJHXhMGOwQwfp9sgk5kyTVy
# DATA t9W5S7IlBxpo85wFB+lJzG8QGMX6LUMWK6qKhYQt1yPH0FzWMWfsqNTTvwJlnOltPQTay153BLFw4WXiAKp8DAGULZ8+j/nyunB+
# DATA WmfgM1XXtrhSMhmspMzCCkWILjMDeDMvwG5jOgc6NpJRwYDA8fMisI8YR8Qa8ubYgc9w+JnhXJJlcLJWxucQNygfq6OdThXRHJ9g
# DATA fAjGnGtwAHFRkybISlQPiB4HhSNXZWgTJNuLuMLrTli1mHlEXgDUNXPjjgYEGNSRpfVRAAe0sWtA6uyaOQ47jsHNng2ryom4mPNl
# DATA zJZeVnVtw78D7bWalZji2glBp+m2cS5cG/z2JQNTqEqqkIQpej6xlLzKt8s9owLbEOEtQo+FKOfcRFaEvdpvlWSRMvd/HQD1PGf1
# DATA zzLGKtMp/Z1/WRGTHKXeS5AMQtgIKIa5e0XDuSS5ML1zA2ZcmiAKiecdSSZEEX7WufBjPeSGuvIGWm4TXUrtGOEDsWtGZBRxFWq5
# DATA 2Lx850lbF9m/JGXRFMFbUA6fOw2Uhb7td1yXtvpyX5lIvwrhoe5/bt444X+lHajcKrF7PjxjFCdnMq4y1RWgUYTcPR4ckhvxoK8+
# DATA HBwN8imacsRPRpPS3a8t3iQWuxMkU3giqmu3Qz6eWUVmkQ+1Xr+2JL/36A3xf07F2KQh1nikBG9mWGZbsEz8Sr9xbu66R1ForUvD
# DATA a0nwSQdjS7cjMLZsbP8XOUgQPq5PYP+PcNhKLwBfhvXdhFhJFKYEcT+7LCrlrDdVdx4MAId+30wCvAxmZVTQQOqXdkDCG+Enpie+
# DATA 56uF4Lpzxx0AQ3hY3LpzHv0NiQLEgIWK8FKm8Wd5c/psOD6opTfSLLuoA/Jfe9g7Oej3sFjLzwBX17lcaAgxXa2PoTLKWTEWuvNU
# DATA uEs5Ea4ts41trGtLy7bxwGiOeWxpWEGPDJYBfTrquMUb46KsdXbYkr4ZDil13H7MDJX4/iyjvIv6/jiGCqPHuRbxEVk2+Fxqwy/r
# DATA 6Nh1LJjiUZAFUspXTBf7qZAjo9wHSWDKN6GoOBbxvCsTz8o2nyN9RcZk5S49U1Ls0liKmDI8vKxRwbpRLXZta6X3syg0e/h1uR9C
# DATA pPjSN6uPN7Y2dtaFQfkbvVxd9f5h7fyiR1Qq8yIruKiIG5GNaojpJT0odGUYpnOp+Ip02asP+B6V3jQz51JZVS7uIVUF6WM8CbqP
# DATA N7YeuOi61t5RIiVfRrUTmjYiGxbHt6TXBNe01Djt/o6QQjZYkyBUbpOPuSrSvHieI854TWFtMgS+rZ+BPy21qAf2WtZwpkf9rrcu
# DATA UV9+vjhT44v9dGzEkmzCXyT3tVwtPWb/+uD12Glvobxp47WWZWG8aawlsu71wXjvO4e+mq/R96+pNnBVBt40OlcPb9JKHJexTofL
# DATA 2SFLpQJCTwesDTWESoR97uYfVfLiFF2lnuHfzfXpszlM9mN8UxOw0u10kxh4cjAf9RUbTxT56w0TILKaXRRIGMfzWYLzBpovyMAA
# DATA fS6aJhEy1AyI5t0eN1ZLGw2JzAaay/Zjo0go+4KkzcoyAolFTUJPzYxRs1Z+R7PXmJLb53L9YQkI2MshTRgJEzO1capbgzm6wme8
# DATA bZbuoCbPDbGJNB9GCDb+Dv+BLwvcMFk0vTi8bkLHg/NPBzhUCqCzBX7GHQ/cdvClk33TOgSoNzH24pfRYqj+zUrySsscD5viae28
# DATA qrH8yVx1pkjE7kSiGJ3Kutn7ZitAL7x9GsyTI3K6E1B3ZqteOgn8JqpMDe38i+fZztly8+VPDn/fs1PYT+YjdTeDmYQtA1XPC0VV
# DATA S+bEsZlE50QbT/CHNV7ILVA1K5PpQB0JAc1MTS+DzZwFrGN1kaErghwSdOA8xRLMVPBvuPSH/VFyMdxz24BEUMzUdX4adGhNkXxz
# DATA XE16G1DG2ZQuIkGAOamdlbid1akC0gbAxRXxibpdVHV1u7Aa3S77KUDXlHw7qyHPURP2B7+//wF3wn2ktZTNydmbbmNV/e/unTv4
# DATA r/qf8++ttbXbd26/o5/R87W1d955+w+S1W9jAuaAUqGa/4N/nf/zM8adXyc11/XWWv06iizXW/vn1wf9663rKCDOFJ1RR+56/Trm
# DATA 1lCPX/7tq5+8+ouXv3z1Zy9/8fJXr/7s1U9f/eTll8nLXyYvf6f++u2rP1XP1JOXX8NfL796+Vv1sRCcoIr/U73+55f/oAr/pOSr
# DATA eqL+/QvVwm9e/bUq8vLX8Eo1qoqqKn8Fran/+5V6+utXP1Pd+Kn692/Uh1SjKv7bV3+lXv785S+bqnlUhV1vnV/XmV9UJ9671h8j
# DATA 4ASm6nj/6dPRe/BHMlSSWvvp0+v5SP3n/feO817//fdO8lkP8yoV+QxeohYO3+MbOPzw+PkgPwUAJvWn1sTB49NBf3bc7ivp9DBv
# DATA 4I+6tjk0CiU05u01W9fxbDZpAJ94Dp/ep1oau5BtbTA7azweDweHZ14DLMw1iulh8jQt8uHR0/ReQlPuP5ydDXPv2eDkmfMEnfJa
# DATA 95LxwQ/V8vOrkWJ+UPigV+QN1RfxCOBfGiSu2afh7IhN4PV/PXk+KOYoPc/yg/H4iwST7Chp+dkx3G2OFUM6Hg/7BbLU2bGSsHuK
# DATA vSbFCQjgdCmBPNkJ6NXVc8XeTpK8V4AhZDYG5tpMdmfz/hl++/+x97ZLjhzXteirlEOW2K0BMEDhu3tmeIZfEo9JiuZQYjhE/igA
# DATA hUZpABRYBXQPNJ4ISrKte0KOqxO+EVdxHXGP4/y4/ylZPOahJCrCfoHuV/CT3L32zszKKnw0uqe7Z4aTEskGClVZ+bEz98qdmWvF
# DATA ySCaguBJcdYSMAQ0n4B6knPNpn7vfcTMAZOG2Kfi/a3314sonHvH8Zgg5J3bctMd3hmUhGMUI+pLySi7Q3y/HaRkL+ltXK+kx0f4
# DATA jbEp7p1Q8rfp4q1HkzG/1U6JWykdheF8XXpogko/TS/4GK8o6sekKUDWv3LLT3AHJghhcu/ObbmRPnBPQDeBSCGbCAeT8Lg9VHDq
# DATA 1FnGlCTn6WE0s3PzLbhB3PSAfkDrKDu4czuQ3oa3Ws/3MEHJFSdbREQy+VahNKbBMWGdKCiPg55Uy7vAX3Q5OgqU8eENG9L7wXGY
# DATA oB9zWtZdKdlPFKbmvgezAB3YU9eLt8MEzb0fwB5P4uQhtw3fepvyoyoVBRaIOcCjun7uKEGprCpmWFXCEzIy1e59OAqoCWfA1ubo
# DATA HJk4fSbMN61Q8rV7d2Z0W+jhWeoeS28UHNOH+BhRYugVjrgDQICSf0ZrMFyFpcYVj56l6TdvvCNET71tji62jBdoOjysA16669Jb
# DATA Z/fuDKLjLN8yNKRFy+gt5vNCh8k3xWsEVvVreiHNn8Hsqyq6kAoWIuPpgHp1Lr1dGu025RV2LrW9ptrVBal0/94PEm8WUcYWM6ok
# DATA GlqGC6qUOB6jun1U9+vBuL/ghc/hOOZZRBjITnKPR3tvkAQnGHGwgxA1TO1ljMMbxKE05SCcgxeRZiKEgRfoW5RxrDAzRQ5TJvVj
# DATA gvoRgulS6xexP1Pe2zC4e3eGNCWAJc7yPYqsy64KRI9ltoF0M8UrSo9uvKfbPpeVTD4Nz9znkf07wWR2CNx/HPSXyJD37//mXSj/
# DATA 0mo617cxKKE/KV9OTj97rfP2ztuf5+3FLC/h5K/Yx1/OxZ/v4V8gB3/F/n0n934x734jzl0s0i6+cejPTw/iAf9830kjfZyG2oPe
# DATA 125TwoL0Rvbu2n/aRQauCbJixkN11JLKTmbF4RnVRKoK+lHCzpcDgYWK4OphSKNdcMphuXEYJCwaMCGnTZY1LrEDpkJEk3Dg9RbR
# DATA eI4SYHxMpciU0x+meITRls6fLgHekHn0vsYDaREQCByIp+NlxXt7rjFcH+rk8PioOHJbHLHOlsc1FAgG8DAcpuQsolHKDAvQ19OU
# DATA GZO8B2H40PuUbAXbwvQixSgczzjmhUx6wXCIVgIgCYbhfGlK+DfxIsl8tCoaIZ3USxZTAzV72FYVJhXvTSVphCpFORYzoBXgTG2F
# DATA sPGUMQzdALGGGCCJhocU9wTj5TzqM7qhsoXJHHsFjqgIAfZx6E10SKs/CvsPOXTKS0QcPs1l5j8/+39SVVZEi3l/UdqPZ5QO40mr
# DATA zSre62h/j9f3mVuDCrZEyVVaeAJZPcYrwgm11FAnypFb6utBRGPROCwxDoReCoCy1O00yzn1iTk3Nj1Dd5ga8fgIgjKs2b034pOp
# DATA wDxUpOxh65PFYG9cIWtip3JLChBOWaVejhGuH4qhj+JUmha7FxOG+A/DcJZ16qDfB/Yfx+gM/T5fP0JCEbgYQfHElUneA+mkFe+9
# DATA mO9bcKvR7WHCTYa6ND0Kic6Q4VGoBwkyn3cx2kRzKQIlbXcXqrEFGTebueqtuleGjwgsoognlJipiiFPXnIN+Tbl2GyASkEjgn1/
# DATA AxlgPBxkoRZKIn2CdRAgixXvNQw+socBTZLAL4Y0tihzpffgpBj/Jial0P6lpzm7OZudZjg7wuQbA/uXwfpXAPXzoInw/ncf9+JH
# DATA BF9+CqGcHltpma48wUOPCfHE43G5F9JcOIqTg3RCSY+eIN3HkyAhazioHmKl5ChB6OfgOEj2yuVZMAuT/cN+PKZH5BLhsv1DjF8H
# DATA tfbs0e1apdX05BektX+I/ew05J+UT5JgdtAjC3xYprINngSPJZloSh0kmh9CRaC8wCZVwnphOR4OqUAHFd8PJ0+CgxHSecz3DKA6
# DATA wp2kTMbffzilvnvgzx49ESMpRdPZYl6SfWAlPAFf85izqN6l76zI38eDKCU3vKSf+dXDcfjokLzF0bTMWwcP+iHErQ9/Qr0zGi7L
# DATA qn/pyzQ/JdACv3rQaMweHc4EHBxQTdCY6dUqNfw9lBY4qM0eeSlNaQaeVX8rFY3BYzrP1zSVV19WrZkEg2iRqp/lS4lyIO1RPpE8
# DATA tZrVQ5pKpZTOLGaV7sNCNR5gAqPqpGK6mK6d7MpjK5s0TE1T2Xm1Yg4qqR8zQsWu8TQc3MXi9SePVwrKxbcTEBNTSRxQy8CrDB7H
# DATA s6BPs8GDSrOpS6PmgGQcQwIIaZnwYAQPpB7NX2SjKFwTEylc1AZTvHcxoW6xzF99TF0bFnNQLzQq30W2Lz9rW6ameSL5oPF678c8
# DATA RWI3Tr3yk33rIpoy/mR/xYZ5Jn1Qq1a/nTO6FhndBuvC6/d378eZ6cJyK23LcLWx1XUhCvkvWRcl/yq7PnXNQ5VV/ixGXF4dRKjb
# DATA ldNRQl8Oqk9yyRFW/+Sxzlz1iakQqxZqnSqlTcYW/TQ8YOREbuoJz49M/z5KosHhEQ1DlTqXLNdNqlW5u8JFMs9sGgw4mTZSKfZ/
# DATA O9UGpTqEvgO1/+OtbaRLV6v4TZ2qVCDlKzwiL/7YTrhdrZpHql6lQY88GdVKI780qpdmaggvz+MZPT6qyegnr8P8CjBZEipBHxr+
# DATA bjLb8ysNvLrUqjSPT0rNCr7s04hebaicqjrZPxwTEiKTQNgVGZBfaUhgDY9SuVKtN+nRw0nwSJWh1uqPDlWmejH1zwkVtM6Z9nfL
# DATA XE2G01KdsuZzxSNrtc45WaO8+E1UZ/7d/Oa6vJle4qlapxTrxQTzT3LPeIIK1kVrtfujJ9HkqJQeHxmrYc21Q6u/KgMJFvP4icyJ
# DATA S7xfQTy66ioQpqv5VTLkEiZMe3jSK3stjOkmI+Kk7JTOtdWi4+JwOfn++UkYTtmSa5VmwZRr1aYZVky1rbPcJxWOXkhdtqUuG1KX
# DATA /mpd6lrzq2QQa/0QzSXyBeJxgdED/iMdz1eulf8+4XDIubVQ7Keb3u4F4rlUVP8uIPAnRehxYJDKYaFbPqkgGvQYNA184zB6FA4O
# DATA f1rmGAyV+xCdslxDKx9C24NqGhW9YYg2wwLKySmLC3qMVPDkkwpBmlgPjmVRJ2yh7fKjHv3H7H3D2LuYTNOD2jDx6N9N4xt3UE7f
# DATA qxByoNdwWXmI1bAma9JGkzqC3D2MjhZJaIBkdrUfcDTUSqfS8ZOsf6JUlQ6/Vk0lzreFTuH5mvTRigL8happVjOz5rvX27R6mAek
# DATA fBZ27kx2pdLwvTL8Ne1c8os8Ggzzd1HVoeUe79CWSTijWeFevUR2To2yVy1Ry9KwkeXoSaUfJIPHlmexvE6LXX3RCtNFMsRh8XPw
# DATA xXY4Ku/1ZgeY/Zf7o2g8WC0m31JB+LxUmSxoUvrYBgh8hRLC77bxdKUOT7C930YD3bV9aj18btIg26B/6/RvC9Cq0E5sn7kG4Jhd
# DATA vrtsAOrGwSCRwmgoZT6YzkdSJ3v+dN/TZdnUEv4qantSMXHToq3TMEDFwiBhbvEUGpAKNI4frhVeHx+QImKVlpNrd9C3+apnO792
# DATA FdepPNF8FxulylQjjh5ecr2E5XOeVBBbMGjPv067xJt4MWcVImrfUhH4doEe6K/tgZyWbCp8nBusBO7Z47ynbG6LDaiSsf9orJtR
# DATA Wn2hLsPRyYiPZWK0OqBJGY+iOkcHVJT50pSRPWFFtr/nMHalqVGz6n6+DCs6FrkGaTfs0lUPcVeZF3DUW7I45jh6vAPcKMxRaOSg
# DATA eVPUDx/bVVKcj+nuqLuH+N2KNApNL48sEGWyXt3BTcizXoDpBs0HdzCSnG145puPb8B0qx3C9in58dqr7gbQ8rn0ZpZjVj+l5Nyn
# DATA R48LcQPqIMFRMToi0HaLbZoG8mUSmeRtptNanVRu6Jq9oIBtdU9a8a0FXFAcwgUQqCQ9mRTikYOaNc+qNXiklK6QVXQxeDMI0lGY
# DATA r+Afj6LBIJx+kutAfyFChMF0/oS622MTB3vE0N2eG2F+kL2vcU7Xt6uys6ljF8JuwXR5gjD0E6yNSCsPg0k0Xh68ThArJr9c+viV
# DATA d6Ke3kP/bjyNP36lNKE/nG6+z1NdDsgPR+PUqiZ/d3tUsZTHhahUMWhVwOv6nV5udstdWE2izuuuh3nvyDn21cQnS7Fuu/t1oHMH
# DATA AFg0+U6WS6v3WTbQhH9VN+TCGjxT2S0+SSN2Fq0uzEQ3mENlFo3H5SQ+OR9lK0w9D2em1fUw2sh+wiBu+n9DDdBzhPA4vWIveMI/
# DATA 6YajIXIczFJCJeqDPYG2LZAd83xUmg9kWsZ1cYDc5PzoTsY434a1nlQoB+FjHsllAD+o3S7X2DdaMSILNAhmiBfz2WLOJxuKlSVz
# DATA Kt7tX8ayzRo0i2NuwTxOHmu3uw7LikXrgc4Y9JP/MgkHUbBnQbQWDWv7jzcGHexIQ72FsVdFFfK9RWGSVe/ExiKnMTDdlWqybYbn
# DATA pxvnn4VOWcfM1a7K/HzSBF2aPFbz3OhCYEyD1c35sV++fgpZx2JDfoa4Y7WsAIbN03J/qGOMTQul6Afv2XMp2zz9AnzWMHbVLhp1
# DATA tguuw5JGuRvzw2EZCb2wV+9mjZObUPgSplNTzbx72L30OxeXB5E18x8eyMmUTLlnvKSZlpNwsOiHg/Ik5maRr9Q71q2JceLfLX33
# DATA QDZ90IdgiH4TTKNJFjLK/PwhL4pEa37R2ZBTProvSjcs6cWoYsBD8DG3poIfVshXVuqsUYFRgJob9mh++tDMNoo3PXmSWzHUu7aw
# DATA Q5D+eI8m4ymvfWJf3sHt2ycnJ5WTeiVOjm771Wr1ttrghQ1Er8WPcGPVq3qtBv3Dy76weE82ANJ3vujJQJZ9T/i5mo/PQ3JBvGeq
# DATA Xq0PGl1sfLx3h2lPeLfQu7WWV+uO6v5x5/t+47hWHdF/O9+vtX6ae3joD+vDujyMLOZXRVPykOHTF7JDE3mazHMJ4rHa38Y3Zpux
# DATA yHB7S/zC++ay3XVq85O5ai86H2Q7eswegHDAa+FLswHPqpJu1Ws0ml692/D8ZnVcr/perVMv16ttr9ao5ytm0Br0wupqrbbrXr1T
# DATA /1Gt3Rr7fq3cbXp+jR6vdo7p7ztIuln180mFw2GN65inCw+5/N9qNJvVZphdLJumr6+8FKl2ascNvzaplv1aA68sd7ucGZURryZW
# DATA cck3+H7V8xu145pfH9dqNa/Z+ZHf7fz03Ua969VrZD5+Z1yrtsuN9o/8VidfvE6/GwbBSpLtJtVKd1Tzq5Nyq0r/HONjgy7XG51R
# DATA rUaXm03655g+FnLea/WqjeG6nDc2WqravkiGeoATio9VJPhAWfghz+8PVGc51FPbg2+1mq1eHRdM9Ike4f8dGkCzesU/+FZYC5th
# DATA +1DF2A6+1ey22u3moSCMg2/1hv1OH09w2Jl+HrTq/uBQlvcPPn7lQXgUh94P36bpwofBiLBn6T5vH0tpKCynYRLhWT2k7XQ7hqcK
# DATA dlsSZMqG9ANBk56fDzp3BAiY2403UvOb74XUp6OgJEkXluYOi4EwgLNSu9I4Pim1JRDGCaudcrtM77fGt2immk+xGCi3YZ5qmNUH
# DATA dAw97ydyd81yqFIgJ98A/9OPsJPo8QWWB7K1AIkAFmCRBK2qFwM3HkK0xY0Y+ahAdSOYzZW2tFK088Cdiuyt2BjDhutEKk9W+/pP
# DATA 0NU/fgW792iQiPpz3kk+5Q2Q3l+CuMy7e89sgax8ugiT5QPeFxAne+m+da+5+X6SBMvKMIkne+ufuz8e06PWs2ov31+FS5A86mfQ
# DATA wyvYDki55bmld8v7+JUDO4OTcIJT3iJw9m4w2+NEjSo5Eyc/DJclbxiMxzDufe8xiAPov5KAEPLznrIHkgloX79NVb1nZeoWuM72
# DATA D41+Meu40EsX47H3qrcnuaiMghQv26dL6golJVcOrAwceDj6KZwGTOt/6D3Bkef+iHKl3nCRFPH4E7vUfDhfiq1EaR/rx1N5XP9w
# DATA qOoiV/50Q/lLkm9YyfQoGi61QJapFmyxWVOWIQ6Jr2YyWO5h8rxvmiIEFe5f7n38yrck8vvxK5Q0SIvCMcRgK7hbnc6gG/HtsJDk
# DATA KD7ZmKaA0QunOV1M9qLBflaa9xaTXpjscZofg16Qfq3o2sw9OlCbSPeEFg6JCy8GvenjV/D1NnXnaHqoj7nIGZdXstwvEmT/hx+8
# DATA U5Edlz/g4yH0HSxw3mvg4vsx0vmk5D1Gwk/QGPJoYHckefrNcci8Gx+/EnA1BBXs/gP3TTLGN51f9CbKMS71x1H/IfUpbD39MJqE
# DATA 8WK+t7ePPo5MJeExgYosU5QOFOYJv6qqkKxgfUO3AmYTeLldT/EUG5r3hlMUHG2DB5hQbwLCkDePKdPvKM4WSiNd9CYRNWTJC4+5
# DATA 2e7RY/yxAvYZ+vuGbMzaU03NCdF0nKZCP4JOSDRf7u1T+lPc8ERl9S+RvR/LgYvgOPyEMlmhB98M+qM9tfmTXzQm0JwGQmrHowtl
# DATA CF+Rnx9/ot74FzICRin/3eMb6I36uR9/oluJ6h+748EAui/py/Ulc2by/RXyKuPFIExVNrIBkX6l95lNcvP7mkQfLWxtfUPWHnCn
# DATA 3VuCF9Q8kzd+vPNVMswHUhwaYOQzzhs9OdRZ3cseX9M2bC94ny7OVVSV/rxDdVAB5C4C1TS13TtGLqBSfNdbe/uB9+NKhT8PSuvu
# DATA MA1FCDhFMTkfPLxahZFM56oIo1v2jKlWsw99MRvozeS5Dfyq3l9T297X73E/lGckLd7Snqrt7DgTSoDiOKxwD38i/+bN2yx45W08
# DATA fpQZON+S6majn0ylmIc3N6E8TG1oUkEjIpEVDPDxK+t28tnZ4t8lY/xRMsDNIMln9iC/65FYvq0zUT55Y9uogiAZG6+FX7Zl+0Dl
# DATA 5WNQgU4Ie4i1mSxsspwN9akzoKxHfyV8Nz2iySCgj8cw3jPvpYsFK9O9ZYNdHZoDFestC2aT2Y2yHV0/gKvGQ/M3NZLLDeT1aW7F
# DATA YIxv0d+Lw710zbeFE9VUP1cyMyFzyq9KLXp/+7eUaxgEjV+TPfoTvxOfhMnrVHl7poqpI6RM4qZfmXuaUBIKznaNExN0X/XQszoE
# DATA KjVvdHTBNg0mbwQJEF23B818bjJL5LLse9/5jrens3b3rs4JMsUJGRMw9Xb3rioK7Be3yLIevfkvOAvS3fjjvpTl1i1pKAV2sHKo
# DATA q5+/ZHAH3/bljixZqQ+MjtXMIynGI2lD3GASkd/21T0F9yFpsZVyDsOUHQe1vG7RNZ2R+xH6omUUKI5px60dOPcQvQh5VGZKlawT
# DATA 2c9bHG5UiGNv/+49xowfv/KWORSGbnJrD7Dv41ek61H5vyvfeQ7I3X0ev4VtdXv+/i0U+N9/V/mY/jd9Q8+S43jOoVYvmHs1mrHc
# DATA kgT4sBklQA+tfw+Bp9v5W7N31fhd//Eb60GdoR2e60+kc8sMMDuQ6Q5mu4PZ5x3Mdgeyv9EHsr3cdmN1Dvq5PqhtImf8c+4E4Ng6
# DATA vv1gxqx78GzRALIm+vR2djtvK+Zzcs/Xee4X5VTjecQtdqCU8y8R53t3aKQtdkO9SIZsmJWKjqx3WSt4ciEY87f8QfXi4pV06X6M
# DATA ypU3Lad9nQ0Vx773g5W1L4aphAcKB/+tZ/gLl4MrYHaPm/aA2h18MNRewEPJfIlNxeb5mfAGpKOAT8Rqi/LUhguaFvJx5EWP/JqH
# DATA qK6HOQil+Snng3cpRXFS8X4wC6d8znfIZ/fpIXWYn43Vo7RGsDqySU+2IbDgE+6mN0OrgRKaKt6AHZl3vEKMW/MI8HlizjahBQLZ
# DATA RziXZmh4/grHnGFwON3NyhDe+wsT7vWmuMzsR/KOiH5azAAb0ooHLMU/pgyp4iGCPNRjBkBqqtsQXI6ZAmC4SAhFLFbZEL6Zh21N
# DATA Cg69OfR2HnrLW5jj13H8OheFbRsB4nXx7jzAFjaLDgKvQWwTxHmGgefZcbxtc5fY3efZdHU5JMfrH4w/sCiituToa9zYGIQEx3JM
# DATA QFeyigLuTfbvSExUd8Apr0ehkSQ185wZrrIrHBXj7R+VJm8i0lzYVHzeEIWLk4D3GzXVZpJwxruPKjKy3+Y8FrIqUQhjDvi2Q0b1
# DATA Uyaf5oLJZr3SusJsSmSEftZRGr5wRwKtKlP6HpMp89CdmAf8LHM+3nyvduBX79yOFSos3tNU9zS33FOrqpvoQ3bXbclWVhSF1XVt
# DATA qlUwejDrBnOb8ohgAz/BQCKZ0Ht5T7Aqp1oNhffSppldkpEnOuYXzchPz6UGbksSmD+p2pJ1WjuV7JLeoWau3LMAZ4AJmTUA2NRU
# DATA DBql2y+oVCB+MYDyXXKGND4LaNRRa6v/w8eGU+75DBSNo40SwZEV7/5g4PGZWAULUu0+MwzpvYM1FMXqiYmA8bQL0K9LoJdBqQBx
# DATA GnHwRuzCoLfNFuMx/7jAMiw59SjR4P+HaSjMO0JiI7w/US+iKhaqek0ipW0eC7YpZ4FgCYAFQ2mMRJjXRCmmhVSkqQx+muWK8foY
# DATA BPrWKAcf2AuZL5MrjQd4aRJujW8+arYdoAPODjifB5wLAMkhZ4ect8Ph54Cx8kN6G3eOVDjzgoHqDRlsLnA2wrkYnjdmRHwYzqlB
# DATA p0dCbZenXhRtsXgIvxUrCsiMKVH4EIsguRCfxXZFaQW1ZfHOqM78c5rIWXd2ynFdQmaGpBIIBvuUwLcYSHaZDDseDrH9CzR9PBak
# DATA 3ig+oZ89aiFxl1zXFU+BC1BaUu6O4XcxzsRDHhi4zi36SolZcXHyTm8ecDTzfgJ3NTaezpTILto7HJQL+oRxQKR5QiNWVjJ43jJP
# DATA GWRDNEumBuOUt4sB6aCIR4TFUj2qDajxRjSacStxMeWUD6UwZVJxhBEJOh3J3ElAjI6XxRNCjXPFLhgAFTz0NFPIlnK+ESx5JN5e
# DATA ULShhCrRxrqMD1T8cRiGVKxBNGRqP5rdAaiB4BB7GLEPgcxqLlswWEeZfkFXxC8MAb0PWc7HY51CJMjIirVpERgkU9QFMYiut1iK
# DATA US/nsGdsEt1SyA/CdE0BBVbkTHiVUNWYOqFUjluegBUeRjZGF2Svk4TrQCyatKRxJJTigkGEs3fi6ASnKjJJst4PwP8yoEokXMjY
# DATA D8UHzlsQmOAnHkrEVYeUWewM1j2Rdwqe1FNpTXU6jJIJL46sm9tyoT6kupH5OLR+ZzhGSjDJsK1TDzLoOVv8TiV+LfdTfbA5EhRQ
# DATA 0/MgFSzMo5P3rib3pNGVxR4YSivJbxNDps7zkOExpgYEfKmlg8U8wrARJMzTNVHMk8x+KgMK9KUkbEwIAdfVlGJjaf9qGp+IfaKX
# DATA UBfBGAnCVl3gN2JOf459laht6YtUoBlCCTw0sm8TXGLFFdD5qZWxpSEaG5GuhKcLCTU3VR9hJKowKSE1OQ5IY0dGsMIgmxuGeYow
# DATA XRbZZM18wqaVtXC+YOZvINp/8qRkNHTmRxD5TZa2gs7/d/aL09+ffn36v06/UBo5X5z+if7/+dmvvdN/haYN/fAZ/fvrVemc/0E/
# DATA fEk3fYn7WfzmT2e/Ov3Coy+/NSI6X1Gicpm/Qmjn52e/Knlnf0fP0TO4Deo5X9Ob/sAyPv9AP4imzh9Ovzz7pc7Mn+mW34tQD8R2
# DATA nJbOCzCbwaCM40s04PTozzxHmn0UxpROEvU1BKt4bz6ajcU/j3lEDGVsSEfRjEaLsRWN0IMjVhFnYRYzyOZC8Xis/BO9VNP8bhXV
# DATA wXKiSk/1FCetk5/f6BHkpoV11rXM9cnrZKZjbgWkyy4XHxgL37S5+x35zh79ihV22K8ptx6rza1wpk5gZ8dmu3qJHay9h4w+0Til
# DATA LMTI4Be1h4BMGoY5YDoif8L1yHT76Rwz1cJuZS3NiSTMoZRovqKvc775bQ5orulZz0pm5/xiOJ0dhwSuAwlowZ1LAoCXJLh5Y87/
# DATA Wnz/Tq7/op7/Zhy/mOdqPWQaPM9f77oOMR6rBliKJ//qNeVdFfKg101maiVRNR7VWYKXKuGbUKomVXVT8hQFtpeMlvPRhFORAyZc
# DATA QbtK8KgmyxYiaSAes7zMAiu1YEmfo7bnKj4rx+SGwXEMr6C0ZnSO8QIRN2F3Sg9qxKDO1R1meEEUixD7AYw4CaZzOyzWj2dOY8dp
# DATA 7DiNnevU2NnVq+w0zdkVJd8w5L8M4r8KwO/UdpzajlPbcWo7Tm3Hqe04tR2ntuPUdpzajlPbcWo7Tm3Hqe04tR2ntuPUdpzajlPb
# DATA cWo7Tm3Hqe04tR2ntuPUdpzajlPbcWo7z5Pajt8MLqu20x42h/0XSG1nde15J80drl1Ve9iV6fG7Wq0cQ1qzUaj1RquT180Jw85Q
# DATA CRvhcCNlr8+J1ltMA9LnVH1Jhqkyao1WXsSnThW+Rhqp3fAaftWDuk2t2R3XOlXPbxVUe1q1ZrPTW1XKadS9Rq37o1q3MWp0jn2/
# DATA Oam1a171R7VqfdRoH9dr+Sz0/UGj11tTiGanmhWi5ndNIer5BPyuP2iuKvZQxXqNtj9StWip55gHVtRzWpdQz2GLtdRzyPhz6jnN
# DATA Rie4jHpOcxAOa5l6Tstv1doDo57T7/SGg26mntNqNWud61fPUTZeZjM2fqEuCjra3eZuWheoqrMfKXWPT0odRlK5NaZmf3S4s9JO
# DATA 8W0qwG2HtgRiqLtwtOBq5HbsFFfldtREs2PAKtr4kHdyjIJBfHJQ9RDdqHq6JXMCPdyvV1+hw+4Gmrdl/SRX64Wbcmtl4s4LYjiH
# DATA G/YDrHorpZK0LlIr67ZbUlZDjXJtuqNkltEw+Ts/lKrGjM0qPrnWPgcj5irPbkxVGD15AQpxKjtOZcep7DiVHaey41R2nMqOU9lx
# DATA KjtOZcep7DiVnZdLZScaCn7Dugcs/rH9TWznrvKYynHJbyW2xf3DJ5ZMz2OpN1TGXU4Gp45MMrfoCcjvfPzKrdV3KKM+1A5FvWT1
# DATA xuwWdUCD7mKce6hEgt7DMS7p+Qzlx0s+naPfWsxSxfsbdQbeOpTGB8/Q1mRQJgtlfQP98Oo2j39FVWEwsykqL05V5o/mWZlpdPz4
# DATA lXesk3emGDRcqhLIRLdwzscdQXdH0Hc+gp4/EObOoruz6KunBjfybT4PZ9QLNp7rLTY5DUf+mIAWxpxmbCmK+DYahEGak27hE9Fg
# DATA toRyEXualIYzOSesmVR4K13htOyuZ9C5CMzPCF/O5HyKEpRehRDqTPj4eky7iPytOQyqdlmt8tcr7AoT5E+KDV4Rh+sfMz5zc4W3
# DATA 24L+M+R0TPai1KrqzSzvBhAzNbp8znO8W3eY4dN+aoWhHYgShzsxoMl9TO66idBdDamc1vfU5813y/F6ZrnjT5vv5DFX0cz2w833
# DATA ybjN5edPW0jl5aCppnMXHGqzucPFbOFyz1kC4uc2rWv2C6L1PNTpeYB80nVerLMC2SaH9c0oIKiaLS9ZcG3852/+uylHMeNW/c+Y
# DATA ohRjzjiYZfyraimR96QlC1AkAKPFTMUwBRM8c1GDrTQiK2RRpmA2I5tkfl0amNH7aBI7ncvxf/CxzsF/pHlomauaFz80yewJGbc6
# DATA LK5iXnbPzE4+666RHaw2gTNcVkUxNaOPXtIFjgWzpdC9lhBAkbX1Qk2UGepFG+jv/+fmBtJGL83zNpqBDDnVDfThSUx9NKGBzdOn
# DATA /FIFQWhMWkwRiSSXNKt4b5OXB8iZxMdCSEFlYMIBEBschTysooFk/7Bqp1CzW6jWevpWMSW4sXYxw8JFm+Uf/8fmZlFDjLSK0IH2
# DATA 44QmI6bnTNVEWC7zNKfHnK7MqyyfvFmAjjUQ6CAMvkMaw+MT1UR5HMnU7AyLc37QuhzNAaKfvpXsEt1YQ2Xj8oVHuF9vbik9xktT
# DATA fRQkE493d2VD3AmuiTjO4Bhc2NQyR9QwvH6BsS4Udz8dCJVGyOyx4JkOpxDBkRZQs4FeyMod0Vw4ObA71v6ZVSeevn2yYtxY6zyN
# DATA B/q//3V3D/Q6nGyYiEuweMAnjKspX8lDhbS5SwVjZi8PvMmC/M84SLBPbgb6ZFS09yMBj8rBEESChoF0G7T407dELrsvQlf5p127
# DATA yoN4OPd6MPsArZMNa/DxPaqiCbhswBnTJ8+DyQEzQgeDnwTYn6MsPkVjJYzHo0k0xnkD1BRYKgipf7qIhK0GLIhMrCINqBmhr6Cr
# DATA 5IpxqQbKg0CJaNog0FyR6r73Xqxjj5pTiGcfKiYYJ6LKCAcd8yCuG1YR/zyNdtDLQe7ixLldKO0SoTQXOXtJImcX1et+Ltgdc/sv
# DATA t8t2y5ybHOkcWzUJUR5xUGujcvdzygL5ApGmnccNbe97vA4V79VecuVa3mtpRDcpeq+WXN1m2LEl+IJJUMWrGUpsDiaVJHYkbJAn
# DATA sQlcZEEmpdqnAsITiHIbmr+soUveIhX5UtACUjLYGSFFSItc2GusRvFzs01mfJqX4gJ/D5Gu6RFEA0VgXHh7DBW4xSyohW8UZ9aB
# DATA oRMFrM5IRW0mUY9jJoRY59JamPcAfXvYiAu+zeOcPchmNqks3q4KTtRp1uGFu1DXFmq48jKBRzsJBx8dfNwZPtq25tZh3TrsU6LG
# DATA jSD1etZh3xXdT5spOlM8fDZKFTehEs57f2BefGwwt8ypfsrktdWtK+uF2UJStjy2aW3RXt6wV2s23V8ItBeWEjY9lQv/5mLam54o
# DATA himLYdZNzxWjZ8Wo4MaV01wr8CYr5BTmNIgGbA+y0PTqHU1fqZpF3Qv9ctlzKlri6pypVjovLoLjkLnW37MRlad172lQtzGVhMz0
# DATA q3dQEedNBZNlrgO9uBLiWGiasxLqDCN9qpBqPLbfEs60P5EZJ0PwUM+kjIgk9R+zWrVgqECp0TN47g09kGBssd2zpwhCeAJgILt6
# DATA 6iMgcRl7ZN1xIKFl3ldOOQFxNxZo1BO349WGy+aN64PGma1lewuh46nHKGrpQgufrwH+zUHJljggUyHFk5w24H9XIn5fn/6J/v3j
# DATA 6ZeQ4fvSwzeW5fsaWn9/Ov0Conyr6oD/8/TPrPj3O3X3l6dfeSwU+NvTP5z9n6e/P/387Of07B9Uol8pCcGvzn6Ba/Tb12efefQF
# DATA ioQiBAhlQuRBnoNgIesG/tmJAb4IqD83dg/DE8IOPImeBaCuVSIAGNUnQ9BH9EDZpWVAaODDqux9Jasb91jzQA3PPT1o6TF7MePX
# DATA oAtxegQy+hI/CeeL2VYJwPuguvAGixSbXag/OwHAHN7Xo8RN6/+tNsv1qf8xwmKFlezWnL0V9cxvh8twFoWENvT9b6oLHliGIKEd
# DATA J1csA8jsYSwJvZiz/1dntKiLOSXAXZvw6qUAaazBIjj1+Wk0xKDDYvAs4oztckn8CBw6IZ9dFigPwAorpMGtP8cWhgVT/8uPqdp8
# DATA oveeaEOTkCohcda4wTQuOpquyALubpabsc5Kx3tW4oC7F8aJBDqEcHUIQUsDXgoYvBxBwBsDBdeACXaCBBdGBDcLCMREi9VhYMBz
# DATA 06uuQxLQKrVa/tqQRS0uxuGLh0vvKAkGi0CJ/qXZ6gNoDPNrbCw1mF+UWMqmTyzNH3PoCWttTIuYzsI+PL+BYjuJAxq/zszcVOBU
# DATA 9tFRBQ4hX8YGWI6HZRgnj7NkQxUPLLY4PhsIckCMjhXwVB6UthqKP0voUsprqaq1FXyTRULOLN9oqq/ivRdCQE4uyKa9BwvAkCRe
# DATA HI28xZSaaS5n2PnFqZMRdDKCTkbwGmUEd3ZDO02SLgqob3SOcJkpwlXOEJyqoFMVdKqCTlXQqQo6VUGnKuhUBZ2qoFMVdKqCTlXQ
# DATA qQo6VUGnKuhUBZ2qoFMVdKqCTlXQqQo6VUGnKuhUBZ2qoFMVdKqCTlXwuVEVDNvhYFi7pKpgreOHjeAFUhUsrkDvpCmYF8/rNizx
# DATA vHbViOe18/U66IeNwXCN+l7Lt9X3Gpn6Xqu7sW6zhpnUqh3Pr7W9Wq3hddpet1muNX2v1qhRe9FVv+11OgVZvnar2+l11sny5bLM
# DATA +zBX80svtCQPa22T32ZeYLIatvrtNc/7vp89X69mkomd3Z6vyytVfTX9rL52e77RtPJft+p7x/c3O5bkY6Pevuj7ay27vWtZ/us7
# DATA 5t+2F2lbfryx2+Ottl18W+xxx+qXR1TxW92Lvj9fe9UdXn8RkUjpJFokUsYySySy3w4G7VpeJNI8YkQi/Wq91+zmRCL9XqPdamYi
# DATA kf3qoDoYGpHIRr/V6TQykchhbdDqDK9dJHKK8bycPlxm6xxyhPI4vIJ1B98KdWjMxfjBvFYjwhz0kZfRbAbT+jV7WFSF28lUwF2U
# DATA x/dWKvadGuXspliZy6he9FC6iNKC+h5VJY93rbVKy1I19OxqUbd5eldLvm70rBX75HOB1oKg45YdCmo/gpSjnNIPk/AApJebVRpN
# DATA PZQKxd0C/YqNXNraXhxMMU0meHDFTAQ++bvUFKfgVCCdCqRTgXQqkE4F0qlAOhVIpwLpVCCdCqRTgXQqkC+ZCuSqiOMkOLoLqEej
# DATA Os6YUZFvy1d9kgWVoCQX37UZBdCrbtHTZAtvYUPkXm3/1sev/MdvKqx4eH8tzwA/syfpBzM5bIA3UjL7Jh0f6fz755LO6+jxfHxp
# DATA EkwXw4B5+uVUl5xHpO48k6NvOFQViORC+Ihu5MOfBAdScm05hcTcGR13+t6dvj/n9P2aI1zuLL47i/80Z/E38nFe6xl9YUSM+SBy
# DATA dtxb3Mqrhp/z2dPH3ARXp3g70KiaLAz5gKxCnXuTyb5SSdQ9dMoBkIzQTydhhjVzwTBatpt5JslJNJV1r6pineRVIMU3if02/Otm
# DATA PUXjlG1TuWi+rURM1u1rJvd+c13mfSvrnVzGq5Xm5qwbf29nXV9UdrQ3CI+SkKbq55TASsuUwL5mStBaW/11u/Zr/pbK38jQqXsJ
# DATA LFoGiBeVndPyuKyHSHcm0pv1Efcc7MO8ab6+y9CrIhxZ7y2zTm7fwCT7Qp8vzR2mcxlK5EmRZzQmkaXBN/eWIuWYG5c07wDzV+jU
# DATA aBwhEKgAIuZ7M4ENgwhzP34MHMJMqXESLMXxSHOy7081scbRIiCPMw9DpgZXxBaf0gBH8AtH6xUpyJoc7UDg+c07sF7wig5ZO2R9
# DATA DrIugCaHqh2qzqHqzdpKzxPzVb4XBKa+DPnVD6G/Z9iOsIqdcR0xnwxC4iXD3yTSxeEkSmdMQeN9aNRVGLwzb06IyNxJyMqsJU/v
# DATA 2YBXCmdYxk/oEdhPEVHnFRxXyK7MfeT634oU9dEoTqKfxobyRjH4B14aDKGvEyYEipiCybRKOoszhnSmKGLSKDWLCIN0yZ53FE9C
# DATA kPLwbIJwX0l0MoSKB/eStybHGgFC8GCVUm1hFUGxgWOrwoYpQw7bDEKd93dAzJMfALF1QrH2QA8yGxANJlpMAwY2ZFcV77VoGsOG
# DATA 6Bkts6uBwDR8NGcgyUsqqCA1jsYpwlZqhFUQSExgwi+zhELXgYm1ZfsrWxhhHB/pEn6AE83SbmJWuTlbhAVZsH9EGVmR0V0QCq/x
# DATA UrHl84ifPhRLy/yG3hQp9K8p878OQdXOhdCMpCx6ynJhHp8Fg9w2qneebivU+0LnJb0iXCrKLHjq2YSHMCmjsIIJ/Wwvaw8OAGbg
# DATA NJgbwrDMH1FdkMFSGWXCqfiUqMqwy3WM/SVsyjhCk9gGvUwRG+fcPKIE5gQOowHUYCveGzF3Sbg/w0wGEjgFGIcY/BIrNysKSIys
# DATA zuV9NXnpBaqxFxaDvllPMZqk5oo4iaVc0CT7anKWf55/zE+99OJUblpV5SmQGs+ysYwVC8RyM1F7RbP/VO+rGeWJcbBU0uF5qJLS
# DATA SHi17/TZhbJczyCayPhztW/ANsV772nfgTLNwmk/Gl/tW3gP95u6B+klNHsEvdr3NUXAYhiaPUPU8RhLTqm35d91ezG+Ng3ab978
# DATA yinRuqnV7pTBbiL1jZ9IXVR69vmiEDZ7eq9Dw7RY2VeuYLqG6fh8/dJxTkFBOIA5DJnnFd4ir/t88Si/iBSiO8oteLmN5RqEZ3Sr
# DATA Ui9mslFZmRxn096SdwSG5mxOg1mYF2ACjK1WZh7apymwzR8rrK2YNKXzwqw0iyYUIgkafwuBbs5qCb0ch+cTScMmJ8FMCzns1AZr
# DATA WvT9JOSIeo4NOw3TVGsVvkTQLVO46gUPwyQnb/Uvp19Aderss9M/KQ2q37PM1edn/wfLVf1v7+zvITN1+ttVcat/hloVC1JBx+qz
# DATA s3/0Tn939qvTP59+cfZLSvTLknf6b3TLH+n7z/HdO/3apAbVrM2CVz+HrhX912lavQhKtmTDeB7BBjIwpsAOWO5ZXAShrYg9wQCh
# DATA CdCVq8EJczIJaUw5aMHj0lAJ8wzkUowxTvbXikYejRwpR7q2Sli9hg206CchBgsnYGUDUBkEblq9qtgi16ddBUroQeG9ayWr2MTM
# DATA jW+wwV2PWBV5vZna9AsrxSbheBAseR8h2cfD0AlWndduV65T9Rq6AbfALExwVpQZ63Ecb8gC23L60iPsDi4TtQpibcHT6/0gyz9K
# DATA wkEUIhoNjQIaU8ME0a5sOUWNi9GU4NBCatibLFIZzwSGLUXVux/NwhUVq10sdTOeKXS9Z6VetUshnG6VQwGXRgFapuoSzv+liDzd
# DATA kOO/cr+/k9vf1evflNMXY8yX3jj5Z9VZrkN9Kl9EbxSOZ0AnBDwgwWwylxU4GS3nowlWZKXoB+JqQfSOEy5z/gBpaVSLrI7SgAk1
# DATA o7cJ4AfH5CdTXR2JUJvx1gOsySYL5lKk/E8iowu0XXtK7Y5AhCnEEnXIZ7rEEXPuNzhzCXFYgIDlidgXpAIhyuj/gxy84H2AehOF
# DATA kgLilzCBAqSm6B/sqQDO02vki3kMeqg+K3U5gSknMOUEpq5PYOo8P7LTXGZ3qHuDqP0yoP1qMLtTknJKUk5JyilJOSUppyTllKSc
# DATA kpRTknJKUk5JyilJOSUppyTllKSckpRTknJKUk5JyilJOSUppyTllKSckpRTknJKUk5JyilJPTdKUq16o+W3L6kkNRwOm4P+C6Qk
# DATA lV953klHyq4Uv+XV251Py41yrdPxas1G2a/69Lfm1eifRtejr/ka6oedXr25qgfVbXs+VJ/qXq3amZRrPv3TUF8LQlBUydV+b50Q
# DATA VK0rCVP5I3LcWvqobkkv1Zstq+mVDpKIEuWFq8JGEDbDlYw22jXP71Cxm16t7k/qnXKt0VTfVvIZ9nrDtfmsr9pXtek1ms1Rq1p7
# DATA t9bwvUanNmpqvjhLA6vZ8MN1Sa5abKtBOa3XftRtTKqe3yzTP7XOxKfXULN08Lnsd+jL6g+Fl3Y6rbrf3/LSi0gdSQ/RUkfS2Syp
# DATA o161XfMHeamjIf/Pljqir8GwmpM6GtYGw14tkzpq96iqAiN1NAj6zW4zkzrqNJrVWvPapY54h0mZoYetJaQym5991uAJPfkvdXN7
# DATA MmBrGsnMYJvID3uu7M07qA/lgnAtE4STpbdVgSIr7dWAPHtY2TZHD4UPdxUn0kjDLybgXcBfb3lsu/PeKEJktaAdC/QEQm8uT6Fx
# DATA 22jVtmrafP1sLo5TEnJKQk5JyCkJOSUhpyTklISckpBTEnJKQk5JyCkJvfRKQkOlI8RHr6jApZO7w+/KpdFyIKuHEPshcFNKzU9p
# DATA wIiSry7N1WVII7K6rNWH3kK6rCA0vEU1dMT6QB9RDuXiSV6ISP3+gJLnn9O1P789BSkSwAK9j+9brr3vw3gejOV8H9/1bjAfVThu
# DATA sDe8dXIrvbVUN9s6Q9lJFndU2h2Vzh+Vts41uQPT7sD0Ziq/5+AgNc6kDjMzD5ZegN9z9OZzZj4Re0YLGIpw2E0JP4M2bzyOT7af
# DATA 9Z1Ej/j48SyJ46E+fwyecdNRyf9iK8oiCdOn4DYnj5gsUZQ5VQnKp49b3vfSxQyDajhQPTpKjfIRIRslbJSQw4N1gk5vHM2xiBPT
# DATA 5CFlJmwRMukni0nvENww0ZTPY6fmUPUQwd5jPr/7EUK4OQaThDndhUE77ccxP9FfzECzLeeatzFovw4MkSxlH53HLior2hAk62AB
# DATA RJLcqtMwHKR6OJPypvNE4DK14ygeD/isK3JOhaU5MNOBo1WG+O2IsjxeMlG4qTbTdsKswzTpOJWuWdG5DJjIjeM5ik6XevHJ2AvG
# DATA acwHg7dShL9F5s1dR45t01vDxGo8JmzuMdrk6tI3R6k+RX8CW8TwzOQ+Y5zvxThe8ZhRPRvJ+9iQEoIePRrzyVycjU8r3uvM1sy2
# DATA 62mBGpgDZR6porTBABuBOC1zDFGx+gfz80jdueY4zyfkSAyvILaj4vy7h6M0eBl1nWDCryNHx62jKOH7i7k0LrbVzNRpYOGJN+e9
# DATA cWUcKRUumMVPQVPP4jipYTR/KOlJfIVTJGg4tqskMue5g2RyOV7z14SIGlVHnf/CxObohFfNbP4BKh+NN0RwWkanayA0z7QthfAI
# DATA TcFA1Mv4CK6B09wwMzKomaq+h2EWPu8aKM7v87BvsJJik7g5JvBvzkHuLBE3o3AzivyMomhSblrhphU7Tx82Tj+ub1rxAFWRyeFI
# DATA dvSU4rnnBrwJiVIJpNFljnx5e0fnyWLqB8yAZS5k6hzVywiSVjfLemahPbrl+/qLt/ft8zJrP2gynLuYqXh21uW50bSy3N1VQZXj
# DATA jaxQMp7vkEt1eybxqr7nINVK1uzKrOcVUrdkTYKe9HMuKrlDJvWDJpfmQoZrK+3zMupvy+hGIVSZv8JbWT3txVVDla4WpXmyI8NZ
# DATA +haNLdQ7vCMzFy95rc63PWO33oQgderVG+qeE8SnaZZPE+nwKMFAyU9pySxMv0U3i2/k4Yi/Kh42mZkakdOI2Wqjvhnq8MbwkayZ
# DATA 6CkDlsEwqUdaBSozpueyxjJNYJuKVpk8LasQmPRn0xLJnTp9EGoWtB1UTr852Nup7zjsvT2a74D2NxJoX1Rl5xkTofIO4GyD7CoA
# DATA tUVomHQw0BFswxcqRdisQvNM6VNfCFpB/u8VaxoViF6vWtFohSp3rZ7RDuS11j7qjMIW30IQV8bBsGQUdBhlLdKRAlgFO8VOcWlZ
# DATA tVv8zqh+760kwroNdilyFJEuQaM+egQMw9F/Oc/FaodRHu7QBBKzwHDdsoti1RQiU+EnVQcZeAuXgjx5AEPTUiuialCLya6d7wdY
# DATA s0LOCd8Vci60u2ZRhXLH6xemTwjHqF6WURqkOE6G7dnWahHTp/LSE84ibskwuv2OueVjbdOY1X85vw+wEqQW6PT0OcyTowb5hT1e
# DATA MhmbVT/KoxKfxAoEFsE2Z5Retq5eXxruTks5iIBbHzo8lnbQP51+cfqH06/Pfnb6JUR/Tn9/9isW9YF60M9Yw+cz+g3qQr9eFQ9a
# DATA efj0T2e/gtzQz07/fPbZ6eenv6Mff8kaRF+VPPr0xelXZXriSyTt8T1f0z30DpEW2igmRKnjLZ/TG+hGJyj0/CPqH4K/jNeJeTRR
# DATA amHLkiwI4pIMtGp3ahIeQX9Z0znLwr+yV+PcEyZtzqlM02i8VUPo9VEgrAYWZbjTEbLQtRoSblpJaF27XJ+aEG8IGMUzc+NH6sJ6
# DATA TaFhlA3Tb0VzEwm+YjUhETVmvCCxIkvR52XXEdqlxa5cTei+J8LrEAIvzxe90LS8RPAj7KGdeLITvOK9G5MFTI0QIjXiMfjeQemB
# DATA NQLm8AAsC9RmlwCfx7LpI0H4cMJ6jBKsY/AlYo0giS2KB203yc0gZk0/e1bSQduL4ESDnKe/iKfXOkGXdPAvR+jsppz7tfj2nVz7
# DATA xTz79Tt2McvVGsg2ut5cb7kOoaCsZCDRogTS1TzPEXHDZk29+U/nd2HKzoecWE5ENyAUYCL+nfVNsATGaitqSyi/ZRJMqXSpKbeU
# DATA 1iQvMkOTGQ1h0/lOskHAV3Mc5Ec9UErDhEa7zOlHstyvF7aQDJPJsYiRUQBKQqkqI4m8FEHlkuXpY8j8xEORLsaLyBC9B3MUO+KI
# DATA RzT0qFc9FDWUExoosGcQfZA3GCSoOx0QdepBTj3IqQddo3rQbj5lR1Hz8zHvDYP3y2D3p4XuTjvIaQc57SCnHeS0g5x2kNMOctpB
# DATA TjvIaQc57SCnHeS0g5x2kNMOctpBTjvIaQc57SCnHeS0g5x2kNMOctpBTjvIaQc57SCnHfTcaAeF1WF16F9SO6jWqfeb1RdIO2h1
# DATA 3Xkn/aAjU2TeRZjXmhk0w8Gwuklr5t6dfpQA/4uwjy8FUcI+bSZpYHqDWk0pDOVub1Ub59xu6fxQ2h7d49Fv5VqX/lbp327z+3R9
# DATA XOtW6VrL82sNutYqt7tlv+GPGt13fQgWtTujdmNSqzfLjeaotS4nDX9TxpWA0e2jnAE1/BoyQ2+YlGte9VgkerZUYzjsdVvrJZKq
# DATA K+ZJeW761VGrUX0XpW50m8eN6qRRbZQbVfpUlCDqBu1ea13S/sXVgMTmtRqQdB9LDYiK0W/X82pAtXa90+jaakB+tdFpDnJqQH6n
# DATA WW8FmRpQbzhoDAZGDahZb/c6YaYGNBz2h53+dasBKVCyPvChy1rAWsoTYeNaeTsK8ehmuJ3s3qLwj5korZsU6TAa5rqlRqXB+j8+
# DATA 6/+srke18pnS4MYapgW7cEGoxoOkfISpMfQsqoPwqGStvdufPb87e1T6Vr3abLd6HPbbL21OqXvBpHSW01nYv6gqkca8iB6uQCpr
# DATA RW7z4rhaCpeYcDmlHybhwSBIHm7WHspquGRnfTPmKMBesSHGTk5JyCkJOSUhpyTklISckpBTEnJKQk5JyCkJOSUhpyT00ioJKaWf
# DATA D61jXdl57vw5rqIMj+gGySlvqiOtLoQdAehGUOfpTyos5vN6PGEC9JVD3ny8DUtJwlYV4KBKPFXH1zQhbf6gmPRRmcjpkxbujLM7
# DATA 45w7auOOOrujzpc86ryRfPB6jkC/FTHXBZ+l5RBk8fSsPgr9vNFt3AQft3IuMB2yV0UZjlLu9SfnUTSbZ82AlV0xJM2dtdzcTZuk
# DATA uVar5mmam1uortn5gdJFjV584Y5gWcOiLPdkBNf6oTsxD6Y2hXSLl3s+oLFPyQuxndy5HSuSwDVPtLi6yLd4t715Ej5krshzH2vy
# DATA i2wYMAGgYfrk/LO3pTQ7EFW/qe0TJuvBZF9clup3wyBdgDQaB2v7QZIRVD+YCyUfjSRxPJcb5FgzaH2CI5A9Ix51Qj6r4v2Qnds4
# DATA PCajwQCIQXWi0uZurMRp4sQQDyUxwcmK9wEvAAg0kgeYb1ER+5E7WaKhqSGieY6+GmJauWP7co7USxY4440j1wEO2IPD0fhz8AcS
# DATA YiOb5cZPaXa2SGeh8B8yY3YwXQzhiBPMpSRB6CINouEQVxY95lOP4KcpMZbdWYf1FAkBFWG+M8H1N+Wcr6O3dvDVgq8Or74UePWi
# DATA 3NbPmLKH17WzBdjt3Nb3yRsxaGQAyTg2zagoWEch3cJxfdNkPy8E38V10Fqv2vWVU1uv5XS6LL11tuiv4ZggCoV9QiiLss1lpNYM
# DATA f5YEaURQk5eC6HUV7zXhDaJZkpDVhMEUEOUjkAgJ3UsK58Yyo6LgyOYGGEWoK9LEz4ThYsI8BOoe0hu0YsjFDOcHmojFsDqZcPjL
# DATA xXiSqxkHhhwYKoypLprnonn5sXMjinrGhIasBwzh4ng8Fp79omC36idBmlH4Vby3RKebUdI6er4cl98sifvhAGrcQkUXJ58uQonl
# DATA PI0+9/3IiDobNd45eVCtCTiJ5iI1LZ7UYy4XzsGCO/lRsDgir/kBuWGtFljiBASWyHKPknfAgBEMhwiKcagkC3kaP/32FP5+Lvq1
# DATA C6UWEU564QAkaIOwl5BHFlVkdqFMAogdSlulrMX7Z/SMIgcckCkgDsqcggoapBpdgDkO8ZpEgqWKfJowwGAc9oKk4r0D/IRskpFS
# DATA 5QZKCGwQYICBJEJvLMRrIybGW0dkyB9Ti7VQQrIpVK8/pYaPhuB5m4RY+4v6W8XIR8xqzcYznSOCw1FkU+SPIMoRD4feEbksXUTZ
# DATA J+mNF1Sp/QCMjWzHkFcPToKlBKZ0PlUbpjqsw9XHfoCSUTmnekmFgRvxJWbhPlS0hqDCTPhkgTJcY845YY057If1RrweZSDcGHVW
# DATA pWZPI74FNOGsD54RVYNwyvQsgjExFT6CMgnTP0Vj+rmk41BcgExspx8kyZKZG+9TnQUct1MJicK8iMdpHZ/jgCn5skp6L4y4VBIn
# DATA VuyXCMkdxfHACrfLW2PqaOQNh9LX8k14ObFv9OUlsz7SGPPqhcW+kberFvsWXB5JB1f8hdEUwvHh4BpEv1+D5r2iC1VbR65B4/uj
# DATA AgvptbyJxb3fQdeQMYb8mmzLSUUx52rfxqeAPjIqiVghmgVR4j1EtDhYLd11Kop/M6Y6lrhMHCSDI8TWbXmZ/1fJyHzNoi5Qh/nC
# DATA O/3y9F/PPjv71aqezL/Qfb8//a1IvvBdrPwCVZivT/9IHz9nLZkvS57Rl/ny9A+nn0Ou5kv8VNZPfenR1891UnQbvfDnZ79Q4jKU
# DATA j7O/91hj5rfQpoEKjROVeQFkGqdas2slFjcLY0hAK889F4Lp1/V8TeIeR7xtG05OiYYxdy/TC2fKXcbxUfa0K1xMB1tVZu7zLdmb
# DATA ncZMbjZnRoabVplZbZfr05jhApq7vgcicarr8bB43wDcz0bQC/t950mwvEppGeoDKWHsRAjMaaYBNMYzMTSEE5fZ3lRXripjBqFB
# DATA RDCeT+wJ1CH4iqdAch898tguvA94e4CEbY+wP3LdpnLRPgRHu2b6RptNwzlzmmPvB/nwdEVDZpvlbcYpK33oWenHbMu+U49xLv2p
# DATA XLqWk7mUJ385YrI358WvwYnv5MN3dOHX7cHFFovFzrZNPsMecx2SMsWCZsoyhnMiyznVZhgoiRmE35huAJGuKTVpKqu1KIbRzxC3
# DATA CumJ4yhhuRg0lpaVoZIHKS7iyLhRFMZqqDjWC4jILIG2OLYrKR7JNjNME+hjbywRt6Mk5PMAUu16q5uKrZP3BxUCfz9Xj+QQ/p+r
# DATA JLEwQ15mJEycWIwTi3FiMdcoFnOOz9hNEv5cZHuj8PxSOtVPBc6dPozTh3H6ME4fxunDOH0Ypw/j9GGcPozTh3H6ME4fxunDOH0Y
# DATA pw/j9GGcPozTh3H6ME4fxunDOH0Ypw/j9GGcPozTh3H6ME4f5rnRh2m1G71G9ZL6MMPh0B8MXyB9mOKa807qMHa11Kterdke1dv1
# DATA Y7/b+D59z9dIr91uNwar1dn0vVqnShXaPvYbre/T9/xzZJudntJl4baUtpKGW4oOi5/jlWh0823caBQy0gu77WKCvl+/bIKDatdv
# DATA t1YS7PhXm8N6o3a1OWyI6VxdDu1Goba8gjq0GuWCCW5oZatRriSHdqNcSQ7tRrmSHNqNUpfEr66nXDDB83vKleTQbpQryaHdKFeS
# DATA w1yjNBtX21MumOD5PeVKcphrlKvIYa5RriKHTd/qy918K9fqhRTVhUTVftH5t8J6QYqr1W0EjbViaetEx5rNuiU6JuknRhLMAik6
# DATA 1RX9NL/5dAk0O10rgWb34gnkitBtPWURdkvgInpmgtG0npnAPUvPLGi0GvUwr2c25P/Zemb0tRsOc3pmYWcQ9AaZnlm712o1W0bP
# DATA bNDq14JOpmfW6TcC/9r1zFTUQ21oMDMhCcYTluQAhRW90IvUZn7W4ZXKNYv++ZSLOmbfCwnERkFJclLYi7ImOTsQyYs8+dTVuu/5
# DATA 2TDTl/W75PTtNDk+CndbKmrusjhtpVpcdbZjJtpG8mFnXybyK6uHtbq1SKzurfn5KIw2V95jOQoG8QkvxGDFreppm7PqtssBC54V
# DATA m9nchv10ehKraru6WQPNrtNzIhpWbRVskifLvhNCc0JoTgjNCaE5ITQnhOaE0JwQmhNCc0JoTgjNCaG93EJoj5V1R9Rwd5WUGT5T
# DATA oUtcJHURR/dQEXK7sG7epYGNbGYPphXdrR5Gd/iJw+jWrf3HuMi3HUbDvZNoSuiKcNhyNo9fBYj/AKIYkx9xOvuPdQ+a3WWhNRYC
# DATA 2Wv43Ua31fa7rducpf3v8h+Vhd5dYMAf0uy97svAW9s/HMSP5R3FV+z19g+fMG3mXu/H1U/u3aV37R8K5RsufJuTvlU7fBISWFdc
# DATA cFZeRP+NE9xT+dinuxX76GxBXk8Ne08kezCOu+rnn8TRdI9HK6pB6MOhM9xSP8oC7d5eUOpRcwS3eiVCjxmSV6UdR3c3otlxhIYZ
# DATA R7ZB3pXuQe1Gb5Ky0cwRr2WMLzMCHCBHv59hK8F0sDeO9g+ljvK/86o0TdzVUHyvVt3P3wAXrPLzOu6tyOlpMrYnWrLOHP10zCqO
# DATA WWWVWcUcBnbsKo5d5YLsKhtJsa+BdeUD0HFpBpBxzHwfzNlliFeeLZHXTajTMRSgqxIJ8uIhF+YcWTr1UDYiqe85NtkVRbqaJUjX
# DATA suXoalvE6Bi+wPTxAfMPNEVBjE7dk4nR6YdWNOJaktQjgUibteTYJ72J6Pp5d9aEDZgQ6Hk3MsPuhyfhmAbRc+71q+reKUHgwr27
# DATA S9exeaOXc4u+sKp1f6U1GsQfpYQewoGh2jP0OgSyDC2OwPci1Q4rye1G28MkNl4aLxJo+Q5FTgX824IaweGQ6dNJ1IJA4lTR+FAR
# DATA l546dG/IYuidK2wxo/o9m/+HylSnhhnrRmFEZtemtVFXtcB4J7W5bwJjSOZLHOh0oHMVdGbowqFOhzrTc/HkM+P6e8BSQ5xJDnFD
# DATA chTmb0CnESSbRP0ktijwFoxQFf9dQL1r2oe6xSr3nXGKWY9SzlCLlDCVXD+eTMKkH2kfyMg1CbHSgo0LO3P/cclm9x5ItKq3RMws
# DATA xC4TuFEjoCTav+RMsZdiDf+WOu+2ClFVeBaWyJ8UOFWYQ/+YASBzhQ8+Qzot5HRU/mS5QQgHdebXYk8T84VOkPqcR57WHWagtJ9a
# DATA AXYImqIvQGtK7ou24UANzt9gALfprn4MxQ3qLsd88+vZ183PsBHh7vfxYQu6FMesEZ6EUG1IAiexBd7lWhh7PqRDq6OdmaQDDUpG
# DATA u4Mj1rK6o+rSrouCHBDvhjH9XILBbE3Jgm/3//Oz/6tlSlHMtqpZBcUUVSUZSDJfChgjfMeeCZo8GkmyE6JpXxm4a8DzRe/+YABq
# DATA PHpatID66Gxk/TxRZP1kaK/gQYZ/4h1ZEUUrJgOb0lsq3mvBNFMFnA5kUio/vQVFGLykXiUna1SC9LGTS9VrwXouUb2NzdWbs0Wp
# DATA ZeBlwfBUkHkw1vV8n/VkyEnMSlJremLNtRZgE8A8moS2KNtsvODZM80vF4LoWQFJRfS9+9EEdTUktJaOIFbF0BuXaj6+zuKUIXrF
# DATA exPii3jNIEr7ixQNxCnJouRV1LLpbxet3811q3qurlWM+DT0zvFB1+kb2NsTePX/+E0dWkkDqhMsHkyhZ34C+SCyrQXVHbWFTPFT
# DATA r0YN2kXQQtZf+iHNQSre+zRk09T7vhi2mC8UoFgnic8reghvHHqv2XfgDKGES3gmrTZ5Vbzv09eQDZna/8oM+dJVvH2EyFXzR+Ro
# DATA aZJBSSS6jg2cHVLHLwufU6YFBu5Asi8Y00zqUFZ8UhkL5G4YKeI0gZIex4RQHnwP3KU4GZgyb2lgEgmmWpSqJC+j37CEInnjSj+K
# DATA hPIUemTHUUw9RD0cyMjzfAwerQsNHn+9iHjlUztv3QhSwWS/5ONg2GyAjIE0MJLpEKrdS8fRjOqTOwePLRA64+lNj/lNdUQQDKrw
# DATA 6sLEykOTdxTOpem4CrGQmMaTEBeOFiEPHHg6mspEhcal+ZUMH9fv/F5nvwRNpMiYthkWJawxP4llQJaqxWicioSmECWHUULe7QSp
# DATA aDtmGtvIMPzSdB1dP1E9n7AgszrjnTQ04bQijdbHanJHaeOJSYyFXJ47YKRg2QkZXoBZi5WbhyuybGzDFXNFKusedTC1wKuJhMV/
# DATA C1S04Ct1txF3PGmUynlaT9+EkEs223IhFxdyWaOg4KIs3/woy8YAynOlqJA7KrDqKce21oI3juY44sxMKCyJCRVL5U04BJM9yOdJ
# DATA uGKftQTD88xVfp5+knXwQ1Yl+ejLvTs0kBb7mz76njte15GzfNa5fLkQjGU4LMpJrBxJl/7bj2Ed8rbltK+zolges7ibTWbP7bFG
# DATA mMN6jr9wedRKzMi/94AxuTERiCAH06VZtfp+fAI55KWynVc9vrBAdIpQ1ave63R/SIMpwBBASIaEX8UkLJqwwU3TE5k9zLHRzuOl
# DATA Y+bfj5Siq9amghhtQNgM+rjgLiPg1YsfhSt6UXlreStiwUwOQFJ1LPpzKqQ0+8uw5GTrXMasx22rXP4zy1L+L0hOnv3agyLl6e9O
# DATA vzr9fFXhsnDnnzPBS9xf8s5+Rte+pP9+ffqVd/bLs5+ffoEncO+XuP0PIoFJt399+ruz/wbxSo8+fEa3/VFudTqWLwBk81KO+yfq
# DATA AKIZ61FonpzzSFDxZLe8ly5kwiob8lm3Vh7kDgyfwc6EIwJTmUYNMWHlDoc4GZYWRrx5fouK5WtCAyZSGU7CMg/hpNPftIBloUmu
# DATA T70SOODYGu6V4bEKuvxUfEKZoHniA2WSMMEpImJXKmjJuyVGQcrxGkj/qEC5QjBO1HLXFrxyecv7wKVHglWMdnSJh80BAmxaIMiM
# DATA WQK034iGw6iPDfnYtiw7bkKtAa5vnYaUBv2cSLh/RdFyJxvcDEvyvetZ6VruVAgncOl8/VP4ei1veXEX/5JEaG7IvV+1d9/JuV/Y
# DATA t9+YaxezzFVDJnP5zPrNdYhc5sqIKXmQLxi2lUoBkOxkNhdXOEsw9ECnbhT0Il74m6e61eiJoyMssDwkM0hlHk92rJa5Md0Wz2w8
# DATA 8Dgig8Tylyj8pWD8S3aVuEQ1Gk1ATBso/2Ma6nGGDWsgStpR5563va7ISipLKufAgiwIcS6ZIgWpoA5RAVj5TMuzMCkzqqMWWEx4
# DATA lD20YAJuRJbLBNg2wgangek0MJ0G5rVoYO7sYHaayVwAD98ctL8Msr8iYO/EMZ04phPHdOKYThzTiWM6cUwnjunEMZ04phPHdOKY
# DATA ThzTiWM6cUwnjunEMZ04phPHdOKYThzTiWM6cUwnjunEMZ04phPHdOKYz404pt+qh6y5dUlxzG7YfYHEMXMrzzspY1pSb7VmprJY
# DATA z6uKtQsVXpffpcbzkmWNTqvaXlPhkN1s+aNGY1JuNLxaZyRSZ5bwWFGNLBMeq6+IvlWtvBYk1VbyWm1tymuv1+o0g5W8+j7ltdO6
# DATA qrx2rby2O1vzqsTs1ua10evwr/m81mtVzyf7vZq81jtXYgPtfqcV1Fby2qhepQ002ldiA4N2MGit2muje5U20GxdiQ20W51eu7eS
# DATA 12bn6W3ASo5Sa7Tao1a9elxrfb9TkMelAbXfvJyIHY2lWsROhmVLxK7RomGjs4OI3WDYzIvYNcLGoJqJ2DXbrWa7aUTs+p1+2Otn
# DATA Inb1brPT9q9dxA57qMqyuqG9a8PSr7PU6jqMObP7L6ZLVwy61rOl1pYEXTllPqeyWyy1tS2WqueEWaKrqzIq1qynGZgoqClXt7mi
# DATA DoeYGhac5D91/t3owkVTsimvI8pwYgyNvDqdspp1KnuXU4yTFQO1iLu2CUxorxgv2Cg2Z7XAFmy6ajFOX87pyzl9Oacv5/TlnL6c
# DATA 05dz+nJOX87pyzl9Oacv5/TljL4cszcqKTmOeVKhvytf+fAefb2tfxWhOQabH7/ypjr+NzAnIXFYj5XMWJOtH0bjPU6dldWEPzOt
# DATA fEz/m96f4zZJVv2gBNjUNxaH0ekOaMLt8QmeNYnfLqbCyViPpuwRjNyZ40F0B+03H7R3B+y/wQfsL8p++NwcvM8CW9vZEJnkjU+z
# DATA TslDEbIAwfKIvm/jQny25/RfsBOr57HvZIHK6+BGLLAQXDExYpHH4RxWxPtKoIfJEKhWqQ+lnJihFnp/gWgM72DwjhYQBeuFrA0W
# DATA WKzf4D2gyTr8tPcWXY1Bcq/ZD4UmiiUaFLsC2W2sCZzlRDmbuiJvQPXzmXKcQ++JQeBp2Fz4aCbTCsUyXWQ93MqkVOhyiF7b4hfM
# DATA uv0gJk83UqfVZfOrJt9+LwDdoqHpT8KTIMGBekUoehKM5Wh+oAzUG6MgrJPAAfQoSISYQjKfPw89D5gk9QeLOYpkDkEXOcpX86hr
# DATA 2ag2TKUlWMWGBwhswvDwZRAGhko9SJmlQRFrBSxPw6fVo/mW7L0N1ZsLZA6jiMmYRaShDQkEmCk1fpAoAYN4nCo9RqOmw8kkD70T
# DATA jEKcX5y235LJ9+U1ayrxJTqxbqfiMLLDyEWMXLAqR0vlaKkug443ovFro6v6XsR9gEFCoIieNIMN1dhDi7vqhjkRb0IcWII7LIID
# DATA 9JiEqDmwVG6XB9aPmdHJXMgUbhvV8ySC61UBsjuoBEvUCZK9JsDElzgkhJefk2H9vMmwuZBluLk+w5JHleVaMcvVzXnm0JhtujCt
# DATA PX7xbYlM7Z9bzXkVZv09y7O/Ns/Ny2ZZB8zohnfXx9zOyXGWgMm0dcmq67XZtnKtzEdnupnL80ZB5NcW0XhgeTSMFi+uLvK74obF
# DATA uwczPnrDC9h6LmWEk3n04lMiih1Kij+ih0Locd33huEJh7Q5cDw3EVXwYK0hkj9KmKjO+P9peKw1rwwF2A/VuK6HQgiuBZBFx/5Z
# DATA BuQV728IKQx43kMjozXMEuwfYGeQsK5pjUwJZctAyp2FSiRvZuiBKR1NM0QHLppvmrJ9g0G47V0dCHcgfCVQvYK2HA53OHwbrH5+
# DATA aGOVs9PdgGNg6As2CzzkdshXmV54nLk6RVFaylhM2dUYglPwdWJvFbwOEp8JZSfcqwoios8NRRAlXUQiMyOHQTZxrl5aPTl7KXds
# DATA UOD3YBR6FkHeeeD0k3fRT55yDBVPSDR1850STpYpBD5tUU7WYUUr+AcV2+dfQTmrjQvKSH64WUJS16uISN7PRe4R0iaTgShtEqKZ
# DATA CoKpSXhENWbisxyHFUks+s8Qc2fFPksWmfKNdNt0HtGEWVYgeK5c8V4PkmQJUtZ4mg+PJwFrNjJqnSdLFSVmUlbsgUwkY4iZx1Md
# DATA J1eTB7uTZqs/uotkq0tmD6R4+S3FN/WrWRTpAm/25Y4ZQOPUzESeSis0M+ULNvObm5tZdwrVzCbony3JyF4LHjF0Q7+DIRYgJxBN
# DATA 1oQQu17lSC3JeuECEKZoXnqRxNNxfDJeCiV0wszGGFzhi8xSD7U5b+DDADkyo+JTNeH2ot1YI+ZGmQu24wdbxIyz8Ur3WJEeURTJ
# DATA SQgtVnI504EiA+eW1EpgWT8dRAHNAicMUIfhfEn+dIE6jlTwKtA9WcmNmck8L7qQd8300VKzhEPO9xFmpBxz4wgYFggjEVx76r65
# DATA raA31q6XHoMf7DwGk8HO6RZR1w29KWtvpw+XK+Ov1raRZgWqEaJpBhmjcBKlM+a+9t7hETPgKME4SI5AKw1mxmmqdepP4kTGV+kr
# DATA MrgOA0gkIyxwJf1yfame/2H1+zsPq8p3Eb4CvT6KGihHNQi0grXpkrLujeEy1mBRcCiiLXw6DuQ4aEqlbx0dTRHqkYmoRpgIrDA1
# DATA OEBnMkuYr55GXWlmzsdV9L0dCvZCDK1vXGho1bTuACaDJDhBB+HdCeNoaC1Uq+CavkOhhzDAtlCqHNDeC96x8QxmNNxYGvL0F/OK
# DATA xyE/s5attgf0k2CGOucjoXo/hY6QPV27bi3hpVr0ZgW8nypC+82PKWYSmP2QvH3UT/MSmF+cfXb6+ekfT788+yV9/hn0LCFb+Uf6
# DATA 8zPoWJ59pi+uk8X8+vQP9P8vTr86+weWuzz7OxbF/KNIYnLSv6Mrv2T9zK9YOdM7+8XZ30NA8+wXrI5JaZ/+4ewfKYlf0N9f0zsp
# DATA Bdz0M/rh9/Qz3fOv9JIvT/909isnk/lCBEqxLQ3DlRoWleVx0umBxKLYhfVoelDi70fY7I4oah+SdUqo5TjgyFVgpggm5hp4iML1
# DATA RxXvzUezMeALDaZoLORaAZqMHXirfubrY/Jf0hORP6egacdQ9Zhx0wqaK41yfRqabJTmLmwt5DV1FQFcUdwk045ic/sD/uqBtGsx
# DATA BknYVQpoRqlkBdFD2dkY4sxvAP2gZTh36pm7tN01KGfyKimvlkcTTHWRmjEANTzNQz6i1ocd87F+790wSBdq+ZZqbAFRKFZXQMvR
# DATA WGlizynrDHnzaByqkHXC8XICSIPFeFVOczeT3Ix0in3tWSlq7lYOJ6npcMF14AKttXkZOPBSLKfeGBS4eiSwExC4EA64ORggdlmo
# DATA BVtu83nrU9ehw1koPhcaYWrWLjSZKYpvaobirHKOEcQYKz1O+yAN1xYvPRvmv0yAT78NlSGxHC1fmT4M533EvXeV48w8voUYKHNp
# DATA 5v4nghMG2JcH1igw1FB+PUmRT9bk8AAvfFPe4kFZxfHRz9OU95F5vIdLsIgOKpJXQnElHqXUOnmjBIetArOM5qQ3nfSmk968FunN
# DATA nXzNTlOgi4Dmm5wCXGYGcFUTACe96aQ3nfSmk9500ptOetNJbzrpTSe96aQ3nfSmk9500ptOetNJbzrpTSe96aQ3nfSmk9500ptO
# DATA etNJbzrpTSe96aQ3nfSmk958bqQ3683GoOVfVnqzNWwPOy+Q9GZh8Xkn8U1KPSK36PWFZqzLddlfirphN6tYvyE8VPyL38rrF3YH
# DATA w7CzWsvQBPTro5rf/LTc8Zo1z695tWqX/9Sb5U7DI3xc7tbLzXK7W675Lc/vltu+V2vTl3q+MVqdTrMbyjvyefYbfpZnel+W55af
# DATA ZVmURS3DaNZb4aqUZbvr1ZrtUaczLteqlL32p13KbKte9umHVqdcq3XK7XKzWa41ugVrqYX9sFbQPOy1gmHgr9M8bKwrSkNy31c5
# DATA blsijA2rKHkbH3T6/d4aRcZax6v7nU87rXKDSlLvelUqU8er+dVPy9QW9QaVsOYVpBWDsN1orc1bs9PO8kYJW9XctSyjmleLrDX6
# DATA jdYllBq562mlRunFllIj5aXf3UWpMXcFSo1+2AkHllJj0Bq0B5lSY3vgDwJLqbHW7Hfq167UiL3t5W2QhhyuFeMSbGwe0kjGFiVE
# DATA KYe1woy40fm2h38JangMN7IktL+1lhjlV4aTO0b9fSt/a+cSnCIIhe2YfxV38xxEQ9NDC4DnQqGq3S8mrCjhr0wUslAnTaoT+rcu
# DATA /+ZWqxpNIxvZbn57rcKjgEUqs8z5suVSawFrvYTjRqnGc41B48n1ViCV4tvNt3M6habhWWxhMuR0IJ0OpNOBdDqQTgfS6UA6HUin
# DATA A+l0IJ0OpNOBdDqQTgdyGKBz362VRU9RNh1D/JHQjJZ8fKDPu5+EKp7Jco97Si4SF/CEJAVTfQsb/fZqLMnYn4j2Yy4RNVe1UpEr
# DATA 5ycjJLIgT1bH6eWovTeLwn6oTyPijBzihz20R14HMjt5406Hu9PhO58OLx7RcgfF3UHx7bzbz80B8gfRI+lCJfJP0yWW/CM5ZGkL
# DATA 35gjjxZpKrrMWA514tmHq6eecRSUR151dnqIVORkZhqMwwvSZxtWSwk9chenm+MJQqP2OW/HnL0LczbvKGFTxIfN92G8xG0/or9b
# DATA OLPJKc5F/vB9+fgi8GWbOrggSeRrm0kiVW0KQeRrOMU5xLFuOKWMDxKbZTxC7mQqOA+O0/nQZaUpzxIEnuNoKCeY4zmrQKTsmhCC
# DATA QjLeMCQ7GgMQ0YQlloPHXBKtiPI03JmXrZLXd6ySNzUnKPlkXSGvBWPwCjBXL2eXOhNfMGeuZQmHaUW9IaLL9DRqihdIeF4HzTly
# DATA zfhDXZDQXyQn85HY9CoqRveDC9bLjzbXi/QoZSmLASOTzEamQUJzUm9Kc1oP4wwLg4K6FQsSoBnIxH+AaNikwqkolIGQIGUdEfo8
# DATA w3h/vNTg5hnayH/d0UbejxfMYfGTxVFWH5pteqbZp+PJEJtGINNAg8AM0yt0CFYzUjJGA4Ia5Mz6VHHjUbzAibeK9yEmBMytwEwJ
# DATA guuOxsFPDVHHU7LPZkPhBevn/S3cs3pQlRqi+bU305ekht5P4mPYAJWZZjdHoZGO5U1yZDTBog8WjvtTbzFFcfUIA4JgFkSFLNMY
# DATA zPugiubF5WfYbz7Ysd+wUSvmFkuylhkZJvEC7OMLMFWMBTwkfEYW8X6oYg0GemQB03IkQynDMpuINxBzofG6WB83S2X7sjA0ZDDb
# DATA TcLdJHznSbibcX/DZ9wbJ9PPNWUb72MxO1pElZV3tdy7Qx262MJ6/yWKa7bVdWQrpbU5VC4EY/5WpD9b2RcpBtOPsXNIXrac9nVO
# DATA 1Enjez9Y2VapJ/mr7HLWY/yFS5Pz7+OcshfEJ1jrhRnHBmSeNIHX8YXsIT46ze7mOeWte5HonHYktvXMliox3xxwMBuotgC1//zN
# DATA P2kYwa8c+UJlJwjSm4fjMU9dlNCEMHp9D/gz9Y4EZQVzVosYgIWNZiyjxaSnmyvwktFyPpooNMuAlecGR5H8LMiPycgwbQapmcX5
# DATA 5fGeR5B0KWrkEtVWEmaEc4YNUK9Ai8xQJl1xEiQrnLr5BmVRIwMcWbHqJaTVspJxqM2htp1R24q9ubUTt3ZyCcS2ERxeJ/kuCzQN
# DATA FY8+k7mjrnkhPsfB++wJ4bcBAZzz8+y1lpWlE8GKjC0HuWu5NQ1Z6qfLb9H4y2e/+Yq315+cJ3SvHzXDmblgVhjkgEhRMr6WF7q3
# DATA JeOrldrm9Re1ocDOrFzaJbfmYZPd7IrJb/cqs6s2XtDv72r+33k8z5nE3rfPy7ZJxGQ7u3JONVetfNe3ZlvBV7NgJrtSeZVLTD7k
# DATA LR6mK6SWRBQs7N4dOROs8qy2J9tBteySjD+RSFXNyHcrEHtbknhK8SfBViyllQ0BNiv1D1OzvwSdz4DbdyWYapiaWXL4ZBSNw2yc
# DATA iMBWO8denYQpb81KB/XmMCNvZnpgtcIJiCsbV2TrG0HdggnonVbeQEn1mdFAcwdjSLXGHirVYkL3Y3twlg7zSfeDKbiDZ1SACOcU
# DATA g2TGC70cOYYUOcKVJ6NQAHw2cKFkIJrmcY0Xtgh0VDwlZocSGqLpdDGjoUfxB+fJpW9zvb8s6NkS4eI5Os8hbB2u37AG1xdnPxe9
# DATA KyhnfX36r0qaC+Jc0OL6fFWB61/oti8h0CXSWqf/ZqVDn1hg6w90jxbZ+tPZr07/t1HpOv2cbvyS3/W7s//GCl046eCd/vb0i9N/
# DATA I6MJxk5w64XA/wzura0bkApMYsi7TjBOsL0ZHMNKrSnoyWlIYvY+Ghmnwvp9wrzhsnShabdLSjf0CJ19FPQwTslsXdiw2WZAdt4L
# DATA MUPYJrb1Ed1lMuSktnLQPxsZblptq9Aq16e1JWrfRv+Jt2Rbb7Xu/ElKza1vzBvYVUpsBSJspcUV1AKhFMbJa53TXFcurfV+QKAT
# DATA P1Oum9VStVplr0EVQENUxXufHIhBPaxgwZOuUTDDWrDe+T8PeofIpMhRp0aEAs0VPiJHgLMFRQ2tc81tM0zJd55nJZ51bgGcbpZz
# DATA 71ft3rVm1sW9+ssRzLtBj37VDn0nf76zO78Rby7WmCu6HaN7nvrQdWhk5QrOEj+p0my3i0mT7iBVi2YDLJr1gMwD7CQuUUEjSPpQ
# DATA p4moCOMIWlLTgX7tMIjGiFf2A2gVsbZQvljwtoGp6Ak5OL3AHE3TGYqEECn1kF3VsrKUmTMglfdR/lmlibeij8jmEF6hi3ymnE+b
# DATA c3xjihU+nsMuWCFqFkgANh6wZJbAgtScFacSPVgSeHuESFk0CNRJ9lCAYZhiH2KUjrCOGSCq0RfdFZQrGmIDYn8UTgKPd76zCteM
# DATA fZGT0nJSWk5K6xqltM71QTtNdXaEzzc3C7jMJOAK5gBOOstJZznpLCed5aSznHSWk85y0llOOstJZznpLCed5aSznHSWk85y0llO
# DATA OstJZznpLCed5aSznHSWk85y0llOOstJZznpLCed9dxIZ/mNRrV5aemsxrA9bL9A0lm5VeedhLO4YjkvXa44kWaq1nJ0FK1aJ1/h
# DATA 9W53c41X693GqpBT12dJKpWUJS7Vrna63d46cam6JNKPEqagUi9rWdpSdc4nH5jr5NWkBt16u7Xu+WZzp+e7vW6rt+75TmOX5zth
# DATA rx3UipUw8Rt1z/dbZTLsZpfN25/Ua81yza95fK0s18q1Wr1ca7TL7bZX69TspHnDaEGeqzPoDLrrapDlwgqW3+56jXqNDB6v9qqj
# DATA brWQnKm7leS6l5DA4i6kJbCkN1oSWPVWq9f2LyOBVQ27YWBJYPmUUDuTwPIH1UEjk8DyO61aq3v9Elg0EyrT7ztN2n2ffGU+bpXz
# DATA NOLxdIoeH5Azuk8awynwqQusE0h0aGVdIt5i/LgQMrF8wMrdQQH2GyjeUVA8e0B77eI8cN2cT0cJOxwllNVBxAnXLLa18oXILwTI
# DATA HNGzJz4KyGVPGDe4ZsWuKMO1NuKjDTUfYdgk2mWCxyo7iBtb0y/+fk495V/UQnE4rpjberL5eeOnz3nNhincZlkvY+A7yXFtM97N
# DATA 0/qCMa+zycX43MklZ8HpfDmdL6fz5XS+nM6X0/lyOl9O58vpfDmdL6fz5XS+XjKdL9iCOiEfDg5t1a85lky5IlC6u2Lr8SLphzAQ
# DATA tqrDaMggU3XMe80qAM98BLGCN5MkRh7fUMgL3YsgD43RyZGMyea1dwtg2poTMIQtYXJREvUvbGvkdtgXzTGTCH2noeLjVxjXCDz3
# DATA 3sqO/hOOXqZrxoL9wyeM0R9nucFWy2E0pepQqmZMI6p4H46t5F/H4EPdFSHVEs4xTgI5Q8Wtjrf2sEeZ5pf8Iit/ilCXhhqchHov
# DATA NvjUO8GZRYU+6TfOIJk11z5O7ZT1j/TLq9twB7chtU9WrrtZyfYf5zIjZFQmD5qkUb0JpwGRD0H9h08MmP/4FZN4BXmjt5oLt2is
# DATA ggobXaPenh2DvC036trgs0fF8qriGmPb2l+4nOsab7dkaDKH11NCjJelzvYEQ/fnyZimfH/7t/IVmwHp6/53viPf6VGq049feZMl
# DATA Hl7Zf7wBeSvQTUNhOn/AiH1PGtVR3Ds2hUuxKTgWhW82i8JF2e2fKbuCCcBKiYSsz2Jynwcwt3vvaRpuLikfZF2A2jLaXJA39Nn9
# DATA jHlAcomHtj34gPstb/PCotDGp3LVIWDB6nvZU7eRU81DyEdjNxLcGyUmRYVAvXo7uf1zRzbxAhyu5v9esXJCnhTjqnUTilwja1UT
# DATA LsqS9VESKegWTVmrkbAbwIxhyTI8IMxclgIBn4DIbLIQDoclx6lLhkBfjFEZDxsKvGQqjPYWpwc4DgJG9PFwzuJKSchhdFbgUoJb
# DATA DPQ9XhhkvvFp+IhjvIpZ41wdo2/GOXmTggN3DtztBO4KTDmOM8txZl0A1W2EjtfFpfW2EDaRYau5vAoisJlnyj43zdh4EyT3KrKg
# DATA K1cX/Y7eiaEZx/VtYE2XSBkuc7AsR7BOFTkec0SbBRCwVsze7TsIMR1iTJNPB+qCQtTyrSR/OCyubvtxreSX6p+QU9Q52kApr4Jq
# DATA 9K63+RObbF6C2NxixtbsoRUFYJ8lG05ij7eSbBEebgjwhu5h4c4VoeCNZPImhpWZzovLI48pj9BLKYy0juJsYQjOZtJrSorC7L8G
# DATA x8EDGWIVmxkUVnQYFN1E1QPzvZ1M81xowpoVQKTFDskpfixymCA9E4mk8VIFQk13B8OVEHDR0yc43cWukzmnrPBfxTPNBY9IGHnR
# DATA ny+UCtM4muAibzQCYRVI4ljtAtxdqc5KwRCyqYgNk7OphbRWPnSKuaVe4TehQzXnM5ZzPu38NwOhZm7GQVQHUXeCqDYWcQDVAdSt
# DATA wPNZk72+l+skUzi6eTTJRJkeyDIpE6CWLBVAKZ33pqZBBMEiju9wddHv6CqDmH01eDmZLTQ4onxhy9l0afggd2Rw5eya3IgSFFkB
# DATA CB0FEFBnpX4fMr8lBo810Tp14ngNUpU9CjAw/qTUgRSS0T9m4MpcYeoJSM6HnI7Kney5McPSZq0is/GBRX/kcx5XWneYIdF+agUy
# DATA YucAvCMGRrkv2oYw0SN1LHnzXRaPrcg4mq9bUg7T6IjL/gZ/2oJd89rgspPABixKzXwTbMy1MXZXS2e9hAC7ro0LCrA/frJZgV0q
# DATA VhTYMYkLtUa6CtovtRL7h9gySiVPFqls92ILnDJ3qiLSxRwIypx6BTrCJowAGyi83oKArmJMjfoV742ICVYXTLTrTaKUZ4+y1wXb
# DATA lVhFlDeByDXurbwyLEoMkCCi1yVKn+2ppe0LFnTBCv7Pf/jD5hrOWaNUNFO6JqEQ/yKuGvWjuZG8518y9SXmviVQLVyq8Uyfup+T
# DATA tSXM44vDq/NI8Pn9IR8Kp7nBpBcdLaD7qEK/JT3ciVSUqD8GBPaZwjca8G8yYb+KGr2krU7S3Wz1vWAipgAq66zqxFowxQGDrezz
# DATA FVZb8FSPwzkksWR3k3naYxkPjF4s9LGEtKyodU3BDIgOQeiPskOjJzWF2qBgOsizN7+/vpDxidYZ555K8ekiXIS6/t7BDA6TNppA
# DATA Z0zMJ0HEwRy+oI6bhxCAfkM6JK9JiOGkmaFywqj6IY4WcH1SBU4RQuKE5vIUZHpDqCiSq0SjXYnpmaH9ghX59hbbU05C6rC4QunN
# DATA k+CY/OYJlUFX5gfqKMFIEWQHYpYJYZhwkCpQQKPcdM7CcUgLuETmJ9SRp2ZkUKPqhEaNlOeSESgerWXVTFxuHik695Dmv5qFG9jv
# DATA mdbrh7vW64eswGctV+F8Y9a71XJYEh5hP7gcEKGCpMplwNtk7PWG8jzlWEWGDMPhkGvYHgeCXsrk1TRD4/CO3KPMGaOpoL4Ig+1P
# DATA ZDdroULzIEH2LNogwVyR6iFcq3cX6okdB1vUrj8aiPqjGPxZAeKl1JK6IV6KhTdbRo9aIrQV9P759Ouzvzv94vR/n/7p7NfQvTv7
# DATA GSTx6L9fn/727Fcijfe708/PPjv9En9P/3T65dmvVxX17HRYK+9nrMaHZ78++yWeOv2KLrLenkjv0d8/enTLF2f/QM/9+eznkNND
# DATA DnpJeFI20ntfnf2C/v4aP7Pi3h+dtN6LEK0RS7P15mXK+TBCL53KtmAoNvzQxGaE+R5wjBDDAEw/jBRkfQO/P9TbSZKwH80U5koX
# DATA GI+4t09iJuvfqqT3uuTL6kBOTM+O0qB2blpHb7VNrk9KT0wnW0n8QExJKE+KN2MkstYcw5NrUcvmHdUzdeiCqkImjHjbJJwunJ7e
# DATA Dm125ZJ6Aut5LOehB1FmiZv1CEDo0U3wPA9jH2bDEplrfKJEfbTCOfOsifQvHzpAo0WTCc7oQEyIGtuIEV/I/rbIABc71bOS2Du/
# DATA EE5jz/n5p/TzWlLvUu79JVmAuRHXfg2efSfHfhG/fjNuXUyyWAOWtN6z7DrXoaRXLKpeFJGQasB0kwWPmNouEflf8YklEcWSxVlZ
# DATA YxUmi+NwHs/4mTDlA+0xwaX5KB6ku8jkfYA6lGWsYo6oehEh4I27VPxJhA0mMaEy7NkSR5+ZC70zSBcJhMECJhilSuZ4fkmH7ZMQ
# DATA /YdLtOSWER4cUQJEYIWV6rQxpMFY5L76CFZrPTOnhufU8Jwa3jWq4e3iPXaaq+wKdm8Ut18Gtl8FaneqeE4Vz6niOVU8p4rnVPGc
# DATA Kp5TxXOqeE4Vz6niOVU8p4rnVPGcKp5TxXOqeE4Vz6niOVU8p4rnVPGcKp5TxXOqeE4Vz6niOVW850YVr9nye/X2ZVXxhsNuOHiB
# DATA VPGKK887CePlVN/qXUs1rl6tG9W3Wrud140b9jtdVTeUwYg8q0miniXRaFSztvFFbU8OT/ndXHrtht+v91caym/WPN/3R367elxr
# DATA ND4tt7xurVyrN72uT3+q5Q6+lLv+mpZbleZr+pRaszpqtD5tt712rdwgO6g1zlGdM4mtyMT57bUV0LGU+yjzlnHWm1kF1HPv/Vaj
# DATA 77fq1ZUs11tVr9asfVqmsjbIWsrt2qTZoLx/Wva7+sqlC1DzLyF0x71CC91JB7OE7tqNer3R2EHobjBs5YXugkG338iE7tqtZrfV
# DATA NEJ3g3a/2rOE7tq1eq3RvgGhO3Sp8na84bF7sW4t6sN9L6RRIApKknBhMW9FKq7OC2bZclk+aYVbVoJUuoZWApGFeL+d1roI/IWc
# DATA qsextyoDJ/WMWgJbW3QTVl3NpIHleQk5lbZI163fKlBUtFuVWVtbM8bx6dWv6jY1uB2s4LqgiJN2c9JuTtrNSbs5aTcn7eak3Zy0
# DATA m5N2c9JuTtrNSbu9ZNJutpibFJsPbN0VIbUBTrm9sv9d+cZLjizLpSTP4nkwlvvRo269G8xHFZ5J7vHF/VtUAziOSu9RQbQZOGYW
# DATA M759L/eO2/KNfkx5FJnHb2E73l7NTuUjOUxmJVJ8ZyEZfnblyJlWEJMpoDnS4Q5Ru0PU6w5RF475uOPU7jj1RY9TbyG+va5j1tIL
# DATA GAeDr11WWc0x62dI5HETqgsDdTxbWQa+entH+4rSVne7KQcwMgJ49VQ2NqnvmWZBXothEjEBXVPJNnDsXxadsMXi/2fvbXscOa58
# DATA T7/Wp8iZgdFVFslmkkw+qFWt22rraUaS+3a3rb1raYUkmSymmmRSTLKqy7IA2bpzZwZjrIHdARa4uLuDxS6wb/aFxh5dy7KlebFf
# DATA oOorzCfZ8z8nIjKST0XWc3eH7O4mk5mR8RwnTkT8f7wWVfJXC9/KeAopZjOsoRhwqFry/5To6udNfM0FE2G/vizCTSvClc3jy4Mq
# DATA KG0cD44mXTklkuqhTLdXfc9xIBZi6FsxbNoRzEdvJe/hvmpRkRENenZxD/fZyuNhjAFemJzoA8nv9KCyiT6Ej+GnPNCh7aVklowL
# DATA 7NOkVjqA139w5EFJE5UsBi9PjCLx1gudS2odnxunZqhC7FIQFCDMnL4OsJPA6FEh6ePgzJ/gmhylU6y785SKJZiGbBFbIgA4Dc4K
# DATA jLyM2sVJMk/Wbu7YYgAw2dD7pckw0h3RuzR7OcAMqc8ADG7fHewOVglCtLO+5nRAw/NzsNhBYp0lu96SdXbrc263bguFvXZ5IF4w
# DATA txaCF42+QU4SkKk/KYtuK/5Bm4+RwhRZy1C9dlWhZ0SB4zKwqQsKSBdNTl2iJrUcnrqZEuJc/UNW2zQFFpF+fYK0qmGdVdszBWne
# DATA 06MnQrNU4FSan8q2WIR5VvcoJ+kSetgoMRsq+wwVjD6kkTKUEJjUpLyBotDJb/INxiiZl+DmOD9ksVeJckRZrGP8jpmoxTwHpKiK
# DATA ntE0nhRYmZ1jo1XZcxaaVry38QFskCIosgJwBGNNtB9gYW59rB8BuqJizduUoq6O+Bta4qpLs1vEhpLAuVfgKV/BO8JmWVF1Qo8x
# DATA TfYjqFiVPMuoTlhZdOgxqEBRX1ZFV79wMcYvkICN3Sc5S9NZmssszdw45TymzmN6moF6/cKUEoNUKStOkmTIKnXcIDJ5ysFAmspS
# DATA kcSSqucFcVYUZDCC7hyaEdanmQrGnhVPVu9Uu+JlxO0oYG+ylaDUHaVNquVGDhM935ixm3ABhwNsYBCBbAcF2wQKJhaXbVqtutP4
# DATA uZnuor+svl+rdHKuqs+r79Yynnnz4+ZjxLL825Lj4r/i11ejXHRhCMrlJ6OIOpMxuxaLOLKoLUOsb/iBt2+vZFRqZbqg3IgfRIpA
# DATA RlMQbJUbHBXIbsfe3zbVix6+TjFeImTsIUmx5iGnOlLuIWBsHYZpX7RUtYVOlwaD9CI4OFeSf48PE86/Lo1T43zuVcv53Ks1rdx7
# DATA xAs1SDb3tSqToFgKoPOU5ShFGlPuEr/wIAK+CJt1PXUIV4RKLyC3cm1w+wwLVmeY1aAlz96iPpVi9+aEp7JjmcBk+VaZq3XVRmDl
# DATA 2xSmFC+TseEUj2ZTDDkQLR3kJ1Y8YjCsh2oeza4UBc9Mwg6wo3FwA/KuvkXe3UcVmIisRLY+mMu+uWpXrZTnsq/AU2k2UfelKFKa
# DATA p4pSKoh90hqxH707CQ+xlVcvDbDebLY0cJ48s/vwLbPsvdX5lY0GCuGXPAm1da0z6U3mVAg3Aug+oRcekM1hzHSycJ9QwxsotFOX
# DATA VYeHSZdJfl4f68DeQxEKZqYVrpjlE7Mqk9JAT7nOmrxo0ReRbfZgtnVNq6zOuGxglIwzjoG8gabz8BGuKq/LyPObVMO6Oq9Cr1rn
# DATA PUNUUbEtkF0INF1Sjhix3Rgjz3Ut8fZnseJ7MTdWeW/YbOQt5zcV4fW8OCQyjFcvnkJi1uZ4/d/H35z8+vi746/B2PrGO/7X498d
# DATA f3P834+/ZvTW14vArv+dfvqX4+/B2Dr5e9ziCZLr+N+O/0Q/fXvyq5N/LCAcCpPC+o5++6N38nf4qUh3fEO//5rf9M3xd/Tmr0++
# DATA YDwYkF2KAPZr+vpHCpB+csyuZ8GlkkH90GUObR6Q9CFpDB8oNUmNC5zMOlNWv5cOhTIsmgp88QDTv3goLkhpt3Ch9nD6HBwAKJTw
# DATA U+Aw8kZU3u7ZURr5SThYi/F6Ayvj3fDIxNRxvGxfi+ogrhrktaRULo/kpWphtmT0SFXLQUzxnBzN3y+1Ud/8Tq6SXiTMCy5DFRPR
# DATA wped+ZGOlwN6bVZ0F870ehRloIOMBTEBJFV3WYbKwSXnpehtsBdIZIQZqmBOEcPzc4SvJe/tuKtnx9S7yfRanFMqpQtkr9Mr42p7
# DATA ZrGVXRfa6/RUOLSXMwcu3hzQtK+zWQEvxGrLVVkAl2EAbDT+bzn8X83oLxVzIRcs6NcNa1SXwQFbSD6gplgbSpnzvj5lBa6BUL3i
# DATA JMyn852p2hrBWyBYJCQOJ+ZNOihOuSw4oTiV62AjMthj9vXCH4QNOClcb9EkHBSUJUcDWtydofiiLhcjjLUJ1RBeQ+5mmCeOsDYF
# DATA zI4RmAcUqLg84JyiNg7XTDwqUhYziN0j62IajyLtqOLlM4SOZWiYLQWxWejFYocYEJSjhDlKmKOEXR4lbMMhZ6M50Kam89VOA84y
# DATA C7iISYAjhTlSmCOFOVKYI4U5UpgjhTlSmCOFOVKYI4U5UpgjhTlSmCOFOVKYI4U5UpgjhTlSmCOFOVKYI4U5UpgjhTlSmCOFOVLY
# DATA jSGF1drVLv98JlJYoxf02s8QKWxh6XkjVJidL37gVf1mP6i35mhTdeodm9Ey2lS1KTnEZSRlUGNFSiFl+X5OqWe+7Cq+XXj1XP6b
# DATA d+ZCD1r+JYbeqmeB11q5wCVVWeB+tW5DwHKBt3rNdrs3H3g9aF146DnQW01YbAIp8+sZ6C1o5gKIgjBsVheaBT3u+X7zoBYMKk3P
# DATA b5xCIFtdJxpnAJBxY9MAMmm3OQBZELbqGwDIclcAIAu6nV45A5DVO0HULBsAWafXqXQjC0AW1Dqt1qUDyHQDXQufKvmBppDl7jej
# DATA o14gCDahjeWD0LyxrB/XObXgyLQebWNRZskzmy4LlOrKAqnYjodKacmasM8GUe7NOY+CWAZ4jucvxpvkB2QnwKRa4pGsGI+kZMr8
# DATA MsuShb5g4QWVO3quRb23n9klc9Fvsj23jIvWarXyNDSsMq+mlOXKrTBXFmusnfyNc74H4z50GDKHIXMYMochcxgyhyFzGDKHIXMY
# DATA MochcxgyhyF7wTBkqAsUSncQFSJeJurulQvsdOdPYzK7o3Tv5x8V4FA9iPbYgi2go32An/ZQJe+YCs2ny2AdTXZ2P4t7O/LQ7mc6
# DATA aGqhMEHCUScqjchC3S2qV92xg7/Dqs764MaORG/3DrqCD289zo6xdQUn9rk1x8E+Qv1+KUUc+1jzXqSfnqKkspIHTYwnO6q3gj6x
# DATA pJ8SMOq+vDdWu/fTH8Gwu0PpQ+Cv0m+7n/HTe+M7fCaD4kQ//gVfo3gsTU0uwSbr75gMvyO1DhN6bvRZDaM8f1PpO1PeKyScPvlj
# DATA lJ+9xzgklT9/OaHoM8GD8iNOJPvElr/z+erXMemtE8WDnR1KahFp3r3Npi0gbypLKCaUZFMvqCFx6kvsxt39LKsw1mWJu30fZZzN
# DATA xctqkIolclVySI0Fu59lGYaiQ3HGlI3xq4qcx5JuSGf88sv65tJ4RqbJZyrmr8idOGVH9xU4IjSx/gCn7v79i39SZxqBzYtf9nep
# DATA i6FILARf9HfXhI3jkXbYD3Fckpc/FkP/PKsLn6s6wpNJ3SYXq7J64E6u9t+ReraHGayuetYNhUpQzreoyWwkUsJC6OPqwK2MLry2
# DATA zsDN2rx6aoIzpKc9xeVrdxdWzc9yYK6fWdckHkJlNWsPKlGIik6SmQMuiRafQYkHNB8yfaqugeYxGSt2c5GmYA/jEU0XlwWKlTR6
# DATA KJrLJMeMcToTZ9SZcPoSz7++xLYkmZugO8ErKzl//XqczHs4BA8iB8RX9cHpcB+vmibDZEIzs7VMmZsoWvHsHOG+DNLMosbGRaNm
# DATA lomYnJE14+WWiKRK8wrbXb+spYEFs2nkxOhl6hYIeEo9yUQ+bKH3J2SVFcT1JFr2iLyxvGU1LxljFgm4nrAe+rPJlKW+YvXeMY38
# DATA I9FPSJTUhxGxXyP0cZry6HN0RD/XcJwJ5UyoDU2ouf7ViXY50S5r+F1pfN0EMa/XZzGYWnnZKiPl9ZboQtlNCSPPOErQ0A77SW6E
# DATA EoSAHsBK3j2I2KDoWFMnlLmwgo9FT6g5hoO4B8UbiG7D+SASUqMo6mrM2Lb8FBNRBXxQctqQVi8sUdJy8JRN4CnDRIqO9e7V53VA
# DATA lAm70UQCXz6vvhu7fYSbfZ8/rb5TmzuKL8SfnwV0ip17W6rkN2E4rtbJz8oix7Jgr54Wx+dZUTayYfyaJLP9ftYYPmHYO0t4aFzS
# DATA bETGI2tRZRum0Z4Pkpi1rTpsHnr6BD2sxhmLzY1ZvhfGJsVhP5peBGXgHPkXbJd/P47SJx472y20ALRxFdzJpJcl48QVnjLP0DYd
# DATA DsPBE8orLR/I4eG22QCYbkY1etGIy4DF23AKwuvOJlpclwapi2FaZM1wWzhDZX2+Za1a8u11GuNl3x8zdWaxqX3KtqI6F0UrhQyx
# DATA ejQCy0LykqXpZDEhVfSuKJ2WvL9hIEbU6Y/iT2eRUVCkSkoTOrASpn1MO/oh10Tk61RV3AvIzayb2jYvT6mDuteTnPyA6g6rIGqp
# DATA ZoMhNZlEaeQqxBaqQo0aJDxZuJ0nkIKcM2VV7oUsu6iQf4NITTI525WGnBH17uWH4etqwfXtWvDr4YDtCDVViGwWDYwDzpB0NsYE
# DATA jBIYTtpHam7QEZ1F2elc8nilBrnLcuQTxXajXOtFEUQUMdUiiyJKx1EnZiKsqF9OjljP0EzCR9HhReSgPfZtWwHL67MwG0oVbAWV
# DATA a2IuagouTbuG3LWhs1ekHjMN64Sg8lBGHZKBDVMdOyi8PlmEqF/IMlYBZeFDqtTQgTzAVjG1x+bGQlWeI9dGFoTzazi/xoZ+jXxN
# DATA c24N59Y445rQShfIpWmUqyqbo7/CFKdqbrwb187KWOfdYCbjSo49b/TmZQ7s/lYnF/U1M+nlXQ32yGmu6Fkv51J2PhI7Q+hb0uuJ
# DATA aRB2xS7IOSR4Vwv9zDaS6XV21PaUXeUX0S18xBv68QqJlHra9Iz6u5nnV+X4JoaBCRn3ZLzwmTtcHIZP5Y6ynJOLxnw0b7XvhDfJ
# DATA cEqsMt04quppE1X93US1cmpU/ebGUZVtP4gsfzotbvr2LHbmiolfbVn0fCt6lTWxU6uCxp8l5wJ4+gfe3m3epzgkE1tuZPNjMrz7
# DATA qkgrZFmIYyF2Hcwu5ercmAb3qRzHvS1BZBXZ+Gas9mEurXDgiElEk8GuZWrnFP7/E9mmHT1BpYl5D6OkAenIlOEwpOEdsJ0xPUoG
# DATA GmZgigqUzWI1kFLRCdVkSyipZu+vhbTEkJwMigyz5B1b9JYueJiJ0EThRSl43fgXv4gxpLB7ZTRLIcifHpHtmwzTzItqx6wfDcan
# DATA LBzPlWq2eGz7VbNlYMl/2bNFjz/Ah6zEzxSYbOWSRhlNreojNiyX2IthlVusw9mEbGIy6Wza4X9jeOHXoA3mGYQnv8Hfi7TD/3r8
# DATA FfMI/3T8/fHvvZP/fPLl8XfH3578F3rye/qkuIXMOASxUALnkD0GIn4FjOLJF3TD707+gR76Frd9f/yvFI5+8vfH3wOX+A1jEClI
# DATA xzx8FmYYpnplEwuu8CCeIEfpmYLyV3KHo5EYLJxk6M4SYbKIHlApCo0AhpUheFBPqo2ecRx1aDa+Dm74UG9joAGA0WoObWhNJnSB
# DATA XTXccKFULg9tqOqIvg2cDU3c4V8W7sf2FavDfZT01J6WC0cbcgRyYMM45crusIabFduFYw3feDoeoJcJtTNkmHRngxDk9WTKmj0l
# DATA 7wP0/dx3Zfu8ePELG+PpWbP/ieIwG3JPmco2KLhQkmmo17LCkaBjFoCGp1fB1VbLfMu6Lpzh6WlwOEM30p9jpNfcwrMM8C+Gp/DK
# DATA BveLH9s3Gtq3HNmvZmCXajmXBxaz8LpazmXACedSiRUAkIAU5y/uWInV5xznExSKS1NB5UBb05uoUxQPb76WbcVaohtW0oi9ovP5
# DATA tiGR0HhZs9il06TDK448HmtUHPPjuJZ0aa49Sk30o9kk8cIh4994yI/IbIg7MZbGczZBzgKInuJgMQLvRvBGqR3Vaq2QrAcqzvei
# DATA MEWE2LbrTOGKESORvTpCqZO1dVXU7dmR1C9HK3S0QkcrvCxa4YZDzUZTm00t46u08c9i4l+Ehe9YhY5V6FiFjlXoWIWOVehYhY5V
# DATA 6FiFjlXoWIWOVehYhY5V6FiFjlXoWIWOVehYhY5V6FiFjlXoWIWOVehYhY5V6FiFjlV4Y1iFgV+rBZ0zsgqjbs+PGs8Qq3Bu4Xlr
# DATA UmHge1W/fFBstT71G8Vqw2sE9He/GlQ+rbW8ileveNXGQauVy6WO3652evMYOwqrvhRjV1sgG8pJPwH4tfIAv6DqzxH8as2srOXY
# DATA Wkbwi5pR2FkEJ1p8wGaQC75SbeWDb1VXhm6SmQu9Vg7WhB6cKXS7RJq+V6s1DmqtIXWtxVrroNbaOKf9RRhhw/cCv9GvB8FcKJ2g
# DATA 0253lqIot8cOSrvR2EFpghZ2sN4Nmo3uqdjBsNfu1XPYwS793a1Y2MFuPWgEBjvY7nRq7ZqFHawEtWb10rGDZpsahP/3N5qvr+H2
# DATA iX3rLdhF2hyfe5sZKNXU662Iups4LEj8lgIMA7USV1mg9WFhceEFc25322jUBZKfd5O55/mwA7y6/LHDZOt04xwKtOmETBEjNx/U
# DATA 3XDeULGwgfnI2psL9Iiulr3Ky7y9spiST1oFvk/+S/2xZ9zriYNz2VqYz5M1ZsvaJLM94YCDDjjogIMOOOiAgw446ICDDjjogIMO
# DATA OOiAgw44+IIBB22+myRbvBhCSuOj4oj+7o+a5Zcr5QLNLNVPh1yEuzJl05ivN+SQDB90QyN7mX8Fl64zRMCR9//9b16rjG/dKBqX
# DATA PqT/RqCtUbh398qvfXjrA9ZS53N0vFCDQOhHCaLEUx6KsIRlDt8gLl77CPcyHS9spwhx1zyFT/yud+yjbJI6L0qn8CNHr3j//uv/
# DATA F5FZSPtOtVJ+Wa6yuCe6BgSpUWYOIebOdp92ttud6X7ez3RvSwq7CWe951xs6zFh76JpmCdK3nuo9ra2y1I42LWeDn92jkZeBgVs
# DATA /jD7RTPAFiUBzkoAy/tr9Vn9d5naJRVBXtOLjK7Nj+F6DL1uQj+kh3xG+wGckKhaLAXUD+NJyXsUT9n9pAXfpQKKcPlsLMeTVeHm
# DATA ju+HmZTRGKKNSY/PImeiOXMKNwvl/CSCqRwauR3YRFevdHNNp2CtFuSMIWcMzRtDCz2qE71xojenmVE3QwzngdRXJlp0E4O/+CRp
# DATA G0Wch0a7gZphvD9S5C+loabwkRMaFjoQt+jhZlGSSEPgV+Ee1Xgc3pDP8h2iQwM35MDWblmimbIx+OsxVGfgH8uUbGweDPsuRLXD
# DATA 4b42w31RUqBPopI+5VazGvbFbkeRheaPq+/l7bncszzmT88CvMvKiy25K4/W8JN0rgpx5T5aBZWu2FYCXHl8mIhYUzKDYEwIORaB
# DATA rAzRUrREImp4yF4okWUS85DGtQN4kX8BeZbJMK9eJCpFZPsl2XgXQhCGakcoGvU9NpT1mVNpNGp2sFzYeVEA2iy8iU2SJdDkmJZy
# DATA wNiABWXOGHrAEoQ+H//qzCX3cOOSeygHzMVK10X3LmwRdIQhswGoOPaV+nfKpK9ozOo4iiWUR4eh+FjSR9S+qQhkknpP8xnhMVT7
# DATA org3HURTBRaYqLik42R6/iLLpezqyizrTbYss5+so5WpfknK7CcQIEI+thOKkA2IYmkivY6iBc32hZFFuUudOC4mPbJGDE+rFx2K
# DATA 5pQe3KYiCY87ZXGHS/qQ6W/MXDGNjku/PUuPzl9a+TQ9A8X1/sbF9X4IcDsvZlBfn/Go0r5o6ZvGQL3ePvzhT6IjsfbbIRS0vH4y
# DATA lIaFycGIQ2ONupFHBTUBLQyoHPCq2AHfi58KPo6hCVlhzgu/nb/Q8im7skLLRuEty+zx6jLT47nqFUU5ENey8hJ/BPbhYxigJpQK
# DATA K3AgjhiWR+6ocYK9cd49Lt8e47uoE4IIGcY9sTxxbMobz/jwHIsnjIB2uYB+L4v7zS+RyqYl8n6klOswfEzVT4pwKeeDIj3ASHMS
# DATA a0OE+hKPj3ehBRyJIKGAAVWr4f6NZ9YIAGY3D2Vxqo0UlK7o311Am1lMyJmK6WoJc+fCmLwIfjYrCOdoc462eUebXaWcj8352M64
# DATA 2LjSJ3dJgtMyJZeZHkZAVG7YmMbFdo1Qg0siz+U8WXrvCex93mSN5acm75vhmbD6/RTQWRaK6a6sSxk17jTUWX1DDtuh9pYZcBfP
# DATA C9SuvZ3O8FTAnQSQAe7UdwtwtxQb58tlDY4rbwy5k908cBfigzDGhIIMlWLOqzkHonog8x7qEBZ8do0yY7+wrd07xEIm7y9qlFd7
# DATA +XyfH3kcPUVP1LWeol/WPFbjx96mu4/sZ2rlNW7ClYg6bZpiNy1ZatNnF1Jnu+4O+xSK9wlZnqPoqGRLPitdZ+kE4BA6TDyfW1o4
# DATA UbA4vWFtTNMkZbpj1Zk6C4oTplc8cFPQxh0vDg3uW8Rjr9z9Wl2bX6y2nXkMuKQCq1bKXO+sFk591EzDL9We3E6+pkJvWsmwUyha
# DATA hb1AFv5T6fpGFMeBTBVZNXs8mwD0LgvbScr6qZZA9gYQuefEeM4QctSLRJ1J2JtaCLn39LXiyd8ef3/yq5NfAyJ3/PtFdNw/L8W/
# DATA 0Zev6akvT744+RUue/TP13Txd/z3VwDH0ZVvj786+TuDhPvm+GulkA6FrzG0U2nIdpi4G2/qs2UeeqbOeH8dHoTeG91YzmKJ6L3a
# DATA V8Kz394kjkZd6kD422EyGXSN9Q/P92wsvlO4EsR1Njhium4Cl7ZQRNlpkC1QqJ4HT0VPqaF11yLkXoeABmtNePy38CQcRy6bEZhO
# DATA 4ao5csuL5vJgcn2KDpMLMjg111d9/TSY3P1QJMEvAyjHm6/IdqR/aUwQ1xVGczQYB5TbrOguHCgneRaymTNC5ybzKjOd0oaNmkwN
# DATA pYMiy0VXFF7go+EN/S5b2/uzkBrFNKK+7cdx+qQA64eevv/gp146jhQpA8ffKW1KFWbGNhBci9MNaHPL6+hqE2dpG7wp2LnliXHo
# DATA OWc9XJL1oLF0ZzYaXggX4tUZDJdkL2xkLmxpLVydsSCVdFlmGEPhZja0y6DYWdkA0BwWibvRGBwqMmXMQG1yiGfzK7KlkwyHM3TX
# DATA WMB7BzOIDjssWFIkpXzpRPaIP4nYQSHeP2RYqjbb00hPRcbXe/GET9Gm6caEO4C0UuWb1TAxypADsggn4udQv/ZorhzzAQfeEfRe
# DATA 8gmNaB4nr0MZmPSmJe+hjrccUFCwsHkn8ILdImcFNILMaFowyQz5AV0cSAf3KZPjjniPOe0jcdfwXs5oxBwdnJBH6wKITFUJylXH
# DATA vHPMO8e8u0Tm3Yaj15kOdq0zy698pnERHtWzzjMcAM8B8BwAzwHwHADPAfAcAM8B8BwAzwHwHADPAfAcAM8B8BwAzwHwHADPAfAc
# DATA AM8B8BwAzwHwHADPAfAcAM8B8BwAzwHwbgwAr+JXu9XK2QF41WcKgLdsBXojCp7Fi6tkODo5jZble2NOoTRo5rKrFrQaQTRHVqtU
# DATA qABqa8hq1qtbZ351s9Ku1Ktnf3WlfuZXV5uNdq179ldXq2d+db3SqtYaZ391rXxtZV1rXFtZB7VrK+u6f21lnWvXreZVZniuXW/3
# DATA 6vNmeK5db/fq82Z4rl1v9+pzN67ytZV1rl1fbVnn2vXVlnWuXV9tWdvtuhLUrzLD7Xa95avPm+F2u97y1efNcLtdb/nqczeu8rWV
# DATA td2ur7is7XZ9xWVtt+srLmu7XVf92pWaCq0zv/q8GW636y1ffd4Mt9v1lq8+d+MqX1tZ2+36isvabtdXXNZ2u76SsrZdD5WyV21U
# DATA +kG9fNAI3qaveadDo10Pap2lj9VqDX6sWl98rAZHR2Mbc0xNQCy4vF/PBek3q9XKYkyCcuBVgqBfKQ+rgVfuV8pzudEOoqDdWIpk
# DATA b56Jpl7NaOriz7Fo6s1yGAX1PE3db1X9SpCjqc/x1UFTb0etTi+jqQeVer3WNjT1sNXuheWMpl7zg06lfOk0dXYGF9u8Sd94OmWx
# DATA XWPRM29rUxzW9jPzQHSzFLds2U1v1GjwBk1sz2Qm+uJuxzr8rPIaPgi22baMurUtYyXQ3Qp1PWtdiks5LQOz7KJrBB9L6Ifd5PCV
# DATA Fv2IP2VPleLnJXrVEC6wFUuwlYXg1udhFqCntprq/WuybGV+HS/ZfaDWenUNM8sAai9o5ukuzJ0oyC9vl1fD1u2SWuMOX1bX2MnN
# DATA fnUHVXdQdQdVd1B1B1V3UHUHVXdQdQdVd1B1B1V3UPUXDKqeWYxKu2Fn19h3lGrvoWh/ZMIfd4RYxV0228qDI8aVi6hIcZh0oz1B
# DATA V9BF2WaLRp1dE5GJImyQvUoQ1AO+ilmeyKale5qNzlNjhThXv6FRakA6IgYXxBTCbHtNCTweKthI9ktdXpBMuwiZCxNfUM25bZRS
# DATA GqqjnXKhXtuFcYSDKju3f/6h+u+Vvb/6C/w74WA+ur1foHK1OO1ctt4inB6qAnufHYSjeDAIX6kUxoMZTfvTV6oFSMa9Enz+c44K
# DATA T2NNXD7SePpHs/39KJVxkQXIvIf33nvFYOM7UTzYwRtens+eH5X8JtPk34pfF2j96yz/k+nwzoUiAYgADk3yEYTmx49jgcr7pYoO
# DATA Ep2zYolgVBDBC2jqidAhv1DVGWjiTSHPNyVzWdcgURKCZIsC0nMmZBqydPW1deYUZ3DcW2HJfmYmGpBIm5OnpaezSr57ByMLHFdz
# DATA GjkQ+1AJgJKLLXnDMZaB4C8LeYEOp1PndOq20ambE3NxinVOsW6J5s9qlsVNUbLzxhO0U9bQysfJSNndy0u67c8gjQthplXabQps
# DATA MQJvNu7EKmjM71iNVYtVMY12XpIuj9ZakKMz9/Urdx9gaKKuRUdcvOFabupnMm4rxbSMfAUbOGFCPTCAQN1gGafIKvpTFqiX4FJo
# DATA +Xoy5uup7h2IxUJrSqnNAbHlWU8yzhPKVhTnCNr4lJQYxrXmEPKRv6TH0YmeAqImsl7oqczDNFKtUurjdP9Y2UUst5cp3aqhUaf/
# DATA kTGkPG1IQbEOeB9RKqb5sFBPVA7FrGNR8n6GkXPhkU5/Bt1irT+mzJWSx5OG3EAreGABoIqntpCjCmcWBRmXUOiTnht9LGNWYkSY
# DATA QcX0KnOWIF2XI/dUFy85onp1biwmN6bJWLENuK4kE1aTg/pZOhtjhMaWY+g5U13rRF2r/5+GTwSuAKuQ7RlMvsZHqlD14BIehkeZ
# DATA RSUDkMQevmrvccSOTB03BruGlinGIGJ7yOG6FU/XJZvfj7d9klCmtTEYhlznaN6gE/4uPCieZdtrVUCmQeX1AoWGyqJdFCUsbI25
# DATA 5FhKLuxSFx4bso0SlNMJEBk6DX/SE4xMUE6zbhjQGWatzJhqTLXTppzKBupzBskRe33nIWuiDPb8C5xlo44zUJ2Buo2B6szRF8cc
# DATA XWlm3nBhZXuBfxFhNsjZqdJi6O9pnwck2CrKQs0eYb0ehcK6qfLLz5aa6GlAB2srh+DmeIvM3Vepg55vqfo4Wm6TV7M8t8lLHTUL
# DATA B/xtWXtZPCYmrb+TwC0lbzwadXR0lPrS3Z8snDJjDz7ZPCuEvK1n+Qunaw4CpjfSaK3s15XN2NfK05w/2hhjg225eLOyyrQ8MPM6
# DATA ZmPLljQMThrsYY/q6YLBfOUNzLw5ajn45vAV83Xh9VmMmr+oty2VYoHYdSrhY6ReXKCITCIyXcI2Wd0K8DHX3nH6VZqCJgD3q3cf
# DATA DQX4TblpaMjc3FjLN1RE5IP8rIVlwEF9H0fJeEAt9ANe90BeZPMPVjNTxEWRSc7phOcNx2mIiqtBb8ZanEdKc5RV6enoqsmfMfYx
# DATA e9DlqZhpMsPATgiZcTKWBLMU1VWp0l4TsQcTMiI70/URu8/rDV4Ki/9IR09dlJk0W+BeiKrEeYScPJywanZyOKIpG/0UDyGHrivr
# DATA 0tjcl8neYmxeQJFix012VvxZrfj5Kuf8zM7PfG4DfuV04fL8zIYnPs/jMFi1G4n5ugr+sl75pR/eeDqWfTu8Ck6mTJTMUu1rPYVn
# DATA nAVj+j3rkgH4Nk8DMPsbA42N0f8Bd4OIWB5grG/IGMtmmjDPFVar7PhNOe5XM4jVOrxM8/jj6ntR6my2sd9+DaN4MWW8lm5Sh2+M
# DATA mFCG+c5b8eunIqatYPJ5oC+aeNZOK5ZgC840r/or6B9FVS5gTwi1V8qE9ZE2j1vYaX0l402fFt3qprHljRxZBzakjoH6jrk4YneO
# DATA jRqfdvOccfluYnfPS8li0ss0dlQ3YFK/oVHJ3EFMIl6z0J7pZxdQbdYKpAMehLMRzYewIJBO84xqk/4u4DRsdvEagUUZQs8+AZkZ
# DATA CGnpZUrePVw+iMnesRfJ2BKKnnbUaoYn6xHqqENPUTOxwSMUgM1Rig1rPOvgGZsYUbxWoQylSRgrehNY0uFYeuq58swcKKp3zDaR
# DATA 5DLWco8YJM8iFzkrdsmjORzTEg4Tr7DNg5iYadVNIsFHqZmfB07UISoZZQYjQztThfcxo9DpnOznbdZkAbNnadyBlydOLGT28X87
# DATA +fL4Dyf/CKr18Z9OfnP83fFXJ7/1wM6mH/71+JuT3y7Ss//p+PvjP9N9f3/83clv6e7jP9DD/0b3/urkNwWPPn1PT/7++PuTX4Oi
# DATA jaCFpP0r+vub42+Yo/0FPfIvdAtI2n/06C7wun9DwX5DwX6Fp49/R9H6Iz9JQfyO/v4OWO6TLxxd++ZPCKkTS4ZREWQ5QWRp7hT3
# DATA VR1qpgDhDXgZmFfLH6gRItQ2bUGQYOycIjNuPIgUL0zRrqj3m2ioPbPBMqN1LUX7IR6iPihy6OzcfC/rHq4anm2VyOURs1WtSq2Z
# DATA Hl/gipnO392Owqy7fp2+cGVsRzTWXyQqm8JldnWsRzK1tWJhUveCsrI3KLQLJ2Xf7yfQqQ8BMacxdaTtV8pgdjspoiT3JlRuC3vA
# DATA xedLFgt1UgfR4A7i2udtUmTfpbaXKkylN9SbU7apf6stmKw1XRf7+tTIO+y1G9bPOaxrvPV2o/mL4bm9wpH8IgfyjcbxrYbxKxnF
# DATA pSaapGe7fa+1qVwGoNqkUbaHrkoed97K48PlXJCdlJSGfZbKCKd9SUMPGyH7smQrq880PQ+FTDvpH037w6zArL2Qoc4NhSzGULwJ
# DATA kfr9xDPRFfCuZi5zbEaJJ61mOZy35N3jH1mgOxUyMSs6yxKW6lURUDpNxmRt9RUFdxq2kWFywE6shyxVBpBN+dWJU9Gn0FnagTPC
# DATA 8aUdX9rxpS+RL73RkLLRfGVDw/dqbPezmO4XYLk7kLQDSTuQtANJO5C0A0k7kLQDSTuQtANJO5C0A0k7kLQDSTuQtANJO5C0A0k7
# DATA kLQDSTuQtANJO5C0A0k7kLQDSTuQtANJ3xiQdK1SDYPgjCDpXrVX7gXPEEjarDhvRI+28wMu1iDo18uVg2q1/DZ9/8V8PkZBawne
# DATA qun5zVo/qNUPmsBbNfOPdfxuo+vPPzb0a4FXoUer5aLf8CpV+uBVm8VazavS/+m3RrHp1aoe4Fl+sdrkaxXcHnjVllf1cTcul72W
# DATA V2sWK779Vt4JmWdbVbtBWC8vY1stqRsB4tM48CvzgLZ2ve23O8tCqS3A+GxKWjWPDJZwLYBXPau+1TzJPAqDRnshhpVK/fwxrPjV
# DATA LIZB9YJj2GpdQAyb9SyGjfrFxrDaqJw/hlVuEpdUyjVqJOeOYa1aubxSDvzm+WMYlIPLK+Wg5V9ADBvNCy7lbUB6MghpkJ6MZxZI
# DATA r1UL/GorD9Kbx+bxlXAepNfrtqIgA+nVwyBqNA1Ir9Nod2mObkB6LbKOq81LB+nx9s/iOuu+VJ3j031uPbTIosu5hPxmftajM4Ft
# DATA LLhsKe+x6XGnWOlG+7u5kOcIfW9FNK7HYUHiPu/8rrLrW5a8Gc43v36vQubJ2qZraiVtvrM/t2olHcF4euNRznI3jgUcMdC+cGwM
# DATA K265BFRb5oBmP5wVnvKCLeL5VG3KlwYKw/JKNLC8snw71MIrSog12azWLJ9MVN0Y7BImqzjotFZD97ISLthlsmYWsVjbVHKtaqSc
# DATA 3esLh6cCqPUrp1FZQW03H3UQQAcBdBBABwF0EEAHAXQQQAcBdBBABwF0EEAHAXzBIICoC2qiuMfWaSHEoc8CJHwnBZZhK9+R/ODT
# DATA YXtSW+Lu/7SHH4uoLXc4EBGP2FPDm/pKcft5uVAp1Ap16iPj3nwPqW7b3dWPm7vv8OtMRdwZFWLw30a629tTT1i93u6d0dpcAkBO
# DATA j1hZ/NR7ZJR8unf3qX6D9GR0Rdm5T1V3Rv+BXmfPMcY4Oraz+1kuJ+/wIWBtK3KG7s6larR3lxLExy9hjPK8Hc2Pz8EhCSU5+akw
# DATA fxQ090oKgrfL5lx+GvrhLXXeDx1FViv3aNRlCVk5ZUz1URh4D+XQMZIwpg6WMXcmYVO2eIHc+wv19l2x/JeXzSkpmSb7+4NcSgox
# DATA tXPUIkkSB/pzfP/IFIECKiZ7XCu17Z92oPOI5O4W9nM/vUWTCKrYCQ1ZEWXMqHMkhcavobeVX/Ob5Veq1fKd/dI+3Qtj8We44R4b
# DATA 9Ts4tVBQAco2dFze1XdHT8fJCIJt4eBhOBw/TvLPlv3FZ18uleuIECVkREW0s4/A9Be5G0p68YhXNnEne6B25FMy3lkWYoOKSQrw
# DATA gWQmCyYC7riDDy/7zGxMel6Ti5QTr3/5YfMO18U9ayKDki5Uy1iBEwAk3CgJ17XP1ZyElfE1glFXh8+yun9HVY3PdRvgKfAU2424
# DATA CO/d3zuMRzSxKvGpcq6XT6e//KW6eBi1n8RT+yfpLe7vTvs0TntvTCZcu+VIujVOI32cRVIPfvlLzAfv3acIhYdhTLM/zj7000OM
# DATA k0sq85atKBlbjUj6R2kodz7n2b6dJ1JGEue8ebF4fF1Ej0SBB9KHcoq7HXkRTdN026R+x0xll3R1fD4uHtC0LtfpocjMYzLk7Vqx
# DATA pEBVKSwJEmv89IgJynqOs/Y1afUSjPjUzKFap2XjtGyWadnkD1o7URsnarOpqM1KAfLLErt5A+suPLpCbWIU2bItWvjm+gTUrkJl
# DATA XEwBuvwYH7wdFEd6exiPZtPoNB1r/azpnMwFI7msVMPnJaFlb4jShK6sk7DWx3wp2nxcF4rxR+iyOL8TFs6g0uEFtL6sNHFxUgBy
# DATA fz5jzHqSlRPmRzZLecla8oanQGW+M58R2oOTZYW5NUs6P+jPqVuvf5e/+bv8fDbjwcpW76ps/q5K7l38YHWrd1U3f1c19y5+sLbV
# DATA u2qbv6u2ILV+N9jqXcHm7wpy7+IH61u9q775u+q5d/GDja3e1dj8XY0F/fe7TfMura9i2vBKdXV7+vociKnroUKQLlqJyBptqO97
# DATA ImglHJ2hqZx0YDJCYvYAbDJP0oeQWprkujwJwS941YIX8HDUAEUrGrGQqocdBBy0AIWHhgRmRYwGquX+Uw/9K8MMLNkv423PVKVo
# DATA mMK8QSuCYRBEmGI1bq8HtoGU+bMvJuSgrW7qtH7q5GZKz+dMaVsQ67XLgvLmrmyf12UgPC35zQvmdtripUthnStxsqwhyCcPTUsV
# DATA LgpkxtdgZW+AOOozIha4oby5l+0c1MaVeC31fFlO7FDu0GQaKppQSTKG1j2l0BpOWOQKjlEyhvA0mVVkXzH/lNdeRKx1LNN43toF
# DATA HUbM03lXUwEPqILKlBt5Qk+FFA/oHQfYiShUoH2wyVh+kl7OjBzo8mkx9O1zEWYfa0bOacdepWT69VhKuWrpjCVnLC0zlnJdlXMz
# DATA v/Bu5pVG1vVrquuaT9U5ZFnpI3gARnQfb0bKNNbHEzRNyADPNbL9Gc2P2dU8iZQG9oK8NzUXowBuKYMnaorPdWjOsZyzGhZF1M19
# DATA NK7qZswjEpWu0VfGsJn0el54kMRdXv0cJXHKLvGJ1tSW7iADj2cJ04puJe8RDdFej0ITEfWU10nlKDEG34HEJeX9iwjkyGiBU88y
# DATA a6fU6GdTMdxYRg7M764mwiHGJe89pbPtDePOJBn32QGj8HFR2GG3PJ6nHIBuNbqv5Z74zN0Tsq0xUmrwOlMeRVMxI9JM+nmQYCPL
# DATA FDRf2YA3DhlqaHV7GqBX8u4hMynoeDxW4G0EwS65Ox4WtnGV0duh3GWXuYczEuiLR8gdjX6XdHOqvEN6G6+Mr0ne+yHsGuEW7ydG
# DATA dR5X2dyikoBZLAWssfNU6lLJp8kwmUySQ6XvLdWfV8l10XDV9yQTR9jXmcw60IBhDLr4rrJDvFnahOFuoOlUVBj4FGV5XXreZHl+
# DATA 9oxhgWcBkDMgi46nIBGsRbFAlSJ8gkFqykNYn0wG27CkNolJA5t6qZiGdHsPJ9TRFMw4KNUBOETBBOBFTyKGz6PmUTYOpZCYPE2W
# DATA 5T6q8gAkeorMbISBGWtKyTidT6TYU6eRgl6Xes4rV4iP5KjkwmzeI4xo82CT20hr9bpF7TjGMLfSq7zOiZxfKDGlsCbzMr8yv/Kc
# DATA r/XltfSLNCvT+C72NbxcIo0mY2EJs4Ab0cW+jRdMHnLJmso6RadjdcJoKRf7Vl46wb7v1Q0z/8Lbs8E5ffHP7+wnQ1zS27pJMklt
# DATA vuU/H39/8rcAUp78I3Mnf8WEyy9Ofnv830GUPP7m+OtFwOU/M8ESeMovvONv8Q/DLL89/ubkbz1GX35x8vf050shXKqA6UWMtfyO
# DATA Av/6+M+aXslgTLrtW1Auvz75B/rtjw5hefPnbY9kpjVJYCSxKYxFo2S2358yI0dkptXwOoinUNeQU8RmIjYbaduFTCmMeiHDW2XA
# DATA ZwsmlZkbMCgwC0M+g7qWX/mId1xQXxgPvE/IYmQjypEsszmc7gWuGmO5tGAuD2jJ9TK15o+6mgryKH8zKqu59YGquRjeLpJmScYq
# DATA CymoNUzZa0JNYuxIlhuU1oWDLO+prVUDah5HxcNw8CQjNZFZDd4O8D8qWbB1OyGOG9EoO4E8m8LrhF2MEAYaNYoiMvKxAE/18ojn
# DATA BoqChPPz4wWS5Sk1b7VZsqw5XRfR8pREOJ6lG+PPM8ZrmOVZh/YXwjV7ZcP65YzqGw3q24zpVzCkS71ckgNmQL/G9nMZhMslSfVo
# DATA HkqfmD0XqmVSSS5iWeB1zhDZHncwziLFnNxlUeaNz+rhSSKgQOmb2lg35/iGHLdRDrW3Cdwy5+hGlFQyjPYnu7ux1c87pDk21oBF
# DATA +SAVKqD30zQzoWTkJ8sNu7x7FLMYhoCgCeMRry0Z2iWsnVheoDzDKDReyLpnoSGVb7Ub0Rg5jMlsOOxHHIvQY9OEN9j1Ike7dLRL
# DATA R7u8RNrlJkPMRlOajWziqzbvz2Ldn9u4d8hLh7x0yEuHvHTIS4e8dMhLh7x0yEuHvHTIS4e8dMhLh7x0yEuHvHTIS4e8dMhLh7x0
# DATA yEuHvHTIS4e8dMhLh7x0yEuHvLwxyMtKrRYG9bMiL5tRq917hpCXS1aet4Vf1iperV73KN88v1oe+OXA8xvld2uNptdoDirNildt
# DATA znEt6d72Ig5z6LeqXoUyOvCLTfq75bXqxVpQ9P1ihcIPfvFezaewm8GgXi365YbXbHh+pVEM6JZasUqvbxUrQbHamCuTIGq0u4t8
# DATA wCpFu/GpH5SLQdmrNH2vPK1Vm175oNF8u1bNh1HvNLuNymIYzZoX1MqfFivlRrFJkarUij7lBcUoQEyLzcYpZE0TuQWOnt+U13Xi
# DATA CWZLHS7+OkfC63DR+lJzJwIqzMW3GzRrtdoZaHlcfzUtT5qCRctr14Oo6m9Ay6t3oxwtL2p0g1Y7o+UFvTpsa0PLq7ZrzUpGy2s2
# DATA ar4fXTotj6t9cb1hwN79Od80FRXOXn5uBaBtgxw7TRK9iHNT+bro/8MfauF3TltDWG7srIK/WbE8ncJnQ/bkwe0ge7VFyF4WzBaQ
# DATA Pe2AXJlHdk6rDFUYO1X/bI9Rhe00NgbMILZiG4Eeu9UCV3k1+y7L14KdVWvMiVNywhDtHHzOweccfM7B5xx8zsHnHHzOweccfM7B
# DATA 5xx8zsHnXiD4HKcNpxGK2uahNL62bkBjBJHkEMsNLe1PPUMfQ28w2Lu7M1jgO6kU7+qO7DUK5ulHMq35uYcPuy8P8pWMa/5u6ZMk
# DATA HlEAH9J/4EPdMeblh7f0sfMsLqXpU+Trh7d+vHAiXQXwMj5rUtR9s0NBh6rBT5qt5BTC3cHqNQer3YHqF+RA9bZ64dd70Jr9kpkr
# DATA bRFHNMhpYe4nSRdniz32E5pjtkySQCBrdLav+3z2s3BGkf++YK32ZQfJL1q1ffm5/KX67Rsck8/8tEY/PBKBOpS2lp1UlcNozDyO
# DATA KAppMowgBMNHa6Wq8Ql45X5jIovoBubPl2cnxwuQQSZbM2vsPGeEnik8wEmvB8e0PtAsuocIXKoav2L+8Pk2IuIL1UQO5IaZdXI9
# DATA YjXXcZrVPO8MKmdQLVGjyyqUE6xxgjVntaNW2muXI2TDfbpuBmRJiXYFa2D0k2myPwnHfUtU/Np00y4AYEnj8o+VDI01em2pWSzG
# DATA AAK5QMFiNfbrwXwYjjlzrDF/mfLthagWf8Dy3tI3Um2EQgp6vksQLn4Ttjq/aORFTykfvXR04fLBLFr8ziidDcKpqJcfqeQdIqFj
# DATA 6sR7HvV3g8FlyBbPWFNpqrkzM9YAn2sNF/veQJSnIfHd9USEXo9zNPxd7LuY/vggmqQsxYSVKubbiywMs42KYUwG/GxMDTK6YDXq
# DATA RtaJzlnQVJwheLDCABGD+4IloudYk9m0TILMOybpIa0V5A2PjPkhvY3BUWYASFtR3SwHZYrymBzY9Uc1oaNMfUoGNDlxlK6QluoA
# DATA sKh1pSxdKqgCsbiU9wgC39HIY/DKqEMFpeWneop6QHlfMApZieqdtaQpFp6OtFYSz4gms3YbIvlcLswkRjVJBowvlnFANI4mMwh5
# DATA eTrTjI6Xcm9G8gKz2B0q3dTNUI/Pz/TDMijcBMRNQBYmIHkL001B3BQkPwVZObG4bi1NxetgpkU/HDNsOMQMwxbHTiOlu6elIOfE
# DATA Ihm1o9UhFfooksmMpfM4tQUgMVYODsFPmgkuZF7iUVrsjJoy9V1UCgfREqXHTdU2ObXju2/y0mYW7/ZRNjti7nJ7Fg+6RotPRYYd
# DATA jYtuY3V41ALQa/S2rPYzsAqflIWlLCD9YwbPNldYRaDPrBju2WRxVnav0NBtJSUPAVfvNVsIYJWqz6/Kxgj1cusO07PaT72acA+b
# DATA GX5Yg8cYS81G3ce2ZaIcufO30wRVHWZ4iz+tvrMziIdtjig+rL6POuYEm7LozjfkY3bvbUnb3TlMubY1ZTXeNjUxoqwxNHOli83A
# DATA 0uzVGenMcg4nXTM95c0PMlFV+ZjPhzkwF++kNt2B7CyQie2Mb695T4YmGfPxNpkK5cjq3Ycxs5q6EcOEqLVWxUswTNLp4EjBL/ET
# DATA rEQjxc5rNcLrikdTGQIjkcPELsm0nyg90VCg51o8loHiIyM1Sy2Xp8Xava2kMD1YZso6VAe1rjYD61tk4Ac0Jx6w7z6edGi6mGUh
# DATA 5qjUMQDFZXd0apYDTwl1C5+oLTrUk93nVQK2jXlvJcz2YdLGI9T7RVKnqSiepLJopihgXBYXkV1WK9kyv1pr88s0Ocmwn0Dyk9rF
# DATA fmSyCt4EviefRwbBJRlZ8j6gMbPgsUpeTEbYkfI/KYgYdedCiZPdKuIO05x5GjYY4xZ1LyKrTMezZUY11maU6sUkm96GH0fM+Xhk
# DATA 1Sp+NVWIQ4plyo6YcDJQq6faNwMnArbBhdCqlZUunmbjZ3j/9o8yf2GEJUDsyRdyLoBj3OdxO4SkLqMr+KZrbZPBFm3yXYDo0KdR
# DATA uytSoosCuTK1zb5MzU2odSojrZW3KEyPsLiniXD0CNn8Ij3M+Sm2SAqMlzUjv84K5lc2r2HvJlTENEYOoiN2E2R1bEC/ZBaO8u6K
# DATA w49mt9QE2ROXGWvIEOrh2WGlF1HVoqhYW1AHxomcRNVRslbEBQUa4STuLM23/EAse+vsgdhckWy4+36id8Fp5Wk2wdTuNDhFVEkq
# DATA SrTO79JpDLHnxQGRscTG0RRoXhsl9n8JSMw7/sPxVx5jvUD/+vPJfzn+6vjPx98sYsT+n+Ovj78tHv8JALCTXwNA9m/AhZ38iq7/
# DATA 6/F39Pfv6O/vj39//L138qWEjqC/AXTsq+M/nfzm+NuTL+nf3+JNYJHRmymMryiErzSY7M/HXzma2DNAgR7Jyg/28XSUSn1GgR5H
# DATA yZj5jQxY56Gd2p4YiN0EyufsbcRAY7mklRgu34U+OhNW5zdQDxKLhDw7j9dSxd6CucTs9tGRw4nZPhTVEVw1TSxfIJeLEYtH1hru
# DATA G7qW6l8WWWKjKQ4Bmj4WX2WkiyYXyRMLp4Io6IcpDaewYMnSTXo9hxPbtNQunCl2Pxx0sOoYyQLYUQaoDoe8056XQAa8TuL1MJXw
# DATA mAvHcn9mlQMk3eEw4skvxhJeR4x/ETF9w+vG0XQJRuzUSrfaOsm1petjiJ2aAscRc6P7RYzumie29aD+QiyKXNWAfsHj+caLIVuN
# DATA 5lc0mEuNtPMg2251/U3nMlBidlrFMax2cPQTeg6LD/mEIgUmlrqwsEi0JunvgME+GKdCVeKkTcP0idqrggjEI5wcwzE+lSWbocQA
# DATA MJKh+gC8LgVr6mZkJ6k2Mqx3tE0A+FSCjXawCbC2FZOBsMQumEF3IZ4usweUNcDgI9gBWL1Kn1BgJh4xnONcm6h+DbBLG3vIZtNJ
# DATA LGWWjDrRZJQ6jpjjiDmO2CVzxDYaaTY8gbGhcXxlRv7ZfI8XYOI7mpijiTmamKOJOZqYo4k5mpijiTmamKOJOZqYo4k5mpijiTma
# DATA mKOJOZqYo4k5mpijiTmamKOJOZqYo4k5mpijiTmamKOJ3RyaWCeoLJKuNqWJ9Xq1qPkM0cTsZedtMWJ+UPWqrcanxWq56FP+NKpF
# DATA P6gPijVgtfxPfb9aDDy/VvH8csVrVIoND3fhDr8JDFg+67q9VqvRWyCMAfBVK7e8Cr2j1vBqrWKLLlS8Zh1BBl4AjJfnI+wWXldt
# DATA 5YMN6s1us7cEzFUtW2CuSiswYC6/nK8P7VqjFi0JIKhZAVQtsldzsUrUlpHBKo1tn7fypVpteFXKh0rgNYv0l+8PKzWf8shD5pY5
# DATA i1cnxC5FurMWBP2g0ZwjnZkHFkhn9TNwyrhlGE4ZNzKLU0b1qNEIN+CUhb1qjlPWq3QbnbrFKWvVe42MU9ZtdmrtWsYpqzTr1Xrj
# DATA 0jll42h6KqUM44u+bwPMl+Uoq7KbrNTk5TEMabuLJDATssac5Wa6teCHXkB/KgE7HXNoLslRCUFFeDOnmkqVcaxVzHR37u2VGvsC
# DATA 2Y03Z9uI52kNwkunq5CL35ohPHebdoE5ZJdDdjlkl0N2OWSXQ3Y5ZJdDdjlkl0N2OWSXQ3a9YMguZXFYHK5ueJTuvRdO+6XeIKGJ
# DATA Dcy+D2/hMBal/kcwaW6ra3w+ChflK02zYKhSq2Hr88Nb98Y0wXsKF2U0OKLceBlBv0y50puJXBgfD+tZOlfqrBWvIoGUBaSWPswV
# DATA qsNZ0CBDkHLsJuRD2jigYs5gid6fo2y5Y8fbHjt2x42f1+PGZ8Fr3YBjyOy+0/6u9ZQtEbAy8V56VHkJX+umHF5+ps7wXQZwK3/c
# DATA +oJJW3OV4ayILcuRmh0iVzmdYUEgzygC8kp1hbOrX737Jk/wWVdO69Bx9YFQ6EjpzclBWFN9DkN6op0c4rRztD8bQL5Py84NISea
# DATA 9KCG351NuIKGk6GWvldn4vndOgL3yLaOyfjlbbM6CpoSRtnTwyJpm7U4p/ATebw5RSwTLLUOOG3Qs+O2gBOV7Qgv7pJNNpu0jfDk
# DATA C3LU0wrD2VXOrloj1mZXLqfr4nRdtjWo1uC2Lkfv5W9GySG6f1EcaIf7orEGyQ01sPlXLyd2AXQtXoFQO0D0tZw2PE/06epPR9Bb
# DATA iJQMi3GLeTtP9nfnSEAjXgfKQDsqCNNN6e85HBIlmrpk6MkMY5a3LZfQZ1PPIltyxDjCXs7sxxVy9uKHANDHFmwZY4srDfY7p8ZX
# DATA P5/1q/pCBuFqlpfF2Y4xtuvYUV4TYfaUMKUJ7upMxwYZdUpc1aMmqvp7Dhe2Np7+mljOEZTU+hJaq3K6iBo5V3WLkoRKdfdV2Wuq
# DATA 4qnWGG0t3+yS9C7xgaSAxl/FbL0tQZyPAmUxm6z2bQsfKX16hXgJ0eyNPuAbcD3ZDZgbNGulRE9jUXHh4Q49jnZBfTqjXgha5els
# DATA fz9iDzSAEbwyoTqIZAKMBaBKrCqNUZgDHQFQMdA0LmGgsW9ctTsIqJApP2N/PBUN9GCgEBzuG0YsFKhgnKYyknfjHkunTEV/iJWd
# DATA PbWVNzLxETl6SBNxNJaoE2WSRCyrDE8jIuOFY6pzGOA2ZTs9J8ZubgRz5q4zd1eauwumjbN4ncW72oS9IQqH91l9D5rFPQwy8Yhl
# DATA zJbznTRfNpMCnETDmBEdhVWqe28KU3BhuGFhs/1Z3AXOMBsYKTRqr90ZAIQ8vM2bwHlowoLAobmPxnXDNNW+Jx7qf8qcAIxnk4SG
# DATA jnCqx1y2w4fUwGcwoZQdEO5PIo2vXBwylf4hhdSlodokB66qhYGTpQEhLsOeo4g14bxwigpNEb5jU9s1GTJ6ytuj8I4YUAPK9RUz
# DATA ApF4Sw54f5NicGp+7lgzvLCRU0AhT6NJJ8Z+xxwEVTKcC4ZF+yyhQuUlK3lvgbPF3Sh70xja1YfNxXcxwATESrjr3o2m3M9yMmDa
# DATA hNM5fxsOrpnIeny4AeyTdWm8p+UoTX+vE/kBZm2avaP6fqhMFkRzT4OJ8AjWH6mgB2mB6RipoXZqo0vMpPcRGHrKI5hgaqMljywT
# DATA HpLasLSjbtwJpQQVPhNZuVDTLcxZ9JTGvMHRulS+z0eKjfnF+BKdznu801MdEplNCvAks8L4UBc/Tx8VKScG/ESZryMo8SnxT4uR
# DATA xknKK1WWvEdR9IQpIXDLMs8Decm3qmqhFStzfBn2nwo3BGqLcBBrR3GY8qQ23B8laZwukDnYEDtN5/txQh0T52fWBXGr2ZoUzT5t
# DATA PQZdCCfacnOrxgD3NjuxL4EM/R6qr94HQ801RNUV/Xc9TbkESvT9nLMcbZbKW+iyl0CKfjee8qxsQt0WhCAFCqmYNdxzisDkJcCi
# DATA HwzkneggObVZ4+JpVvcSQNH3qAPSLR69VNfo63KRwls06V4wO/l5n79ZXBx6apraWJz/CgjO8XfHX538+vi7k388/to7+QKIGvr6
# DATA NV3+5uS3i2Scf2bUzb8w1CZ/9/EfmZLj0U+/Ov7d8dcn/6BC+Z/BxaFr35/8LZ6gV/2WfvkzvfCP3snf5Ug7FkzHoXGeAbIwg9mM
# DATA dq0wsuD5BdKjINtQhQvc427rEFDuQ2VR7UesGPwEDmfBCU81K5EhozyIgiG4P1hPwHk3Cnv8Foe/yc0xub1fNf3GKozLQ99I0rJu
# DATA ketOj+dh87di5DA38lRv0j+a9ocXibvhTbY07emjxnd5RgDkHm/FxO0Oe3NqiV047waT3KSNOSbXM+2xxk4RNR3m/mUQToZqaSqb
# DATA fMapuKIX9lCLfjrbtjKXoNKiXgzTOjJd4OBewN+sr3+rjY+sHV0X9mZ9zB3xxg3aWwzaGmyz3Vj9YviCr2acvshheqNRevNB+vLH
# DATA aKl+JtFmQL66tnAZpBqTHiEkp/MJ0fsvsk0MbE/0k6GGwVhlIjNdGtAw2IVdTihT0A2RIlWM5U4ymwibIhtfdcLlKDu9BHnFwW/G
# DATA rVFT/NwYHBrnuh69zbid0o3d2SDSWyJ5CQteRS8dR504Sgsm/hm7WDlaB7G4XiPqbMNeND3KuQJVOhiny5hoRgF3JFH5BDlAjQPU
# DATA OEDNxQNqTh84NppzbGK/Xo39fRbz+7zWt4PROBiNg9E4GI2D0TgYjYPROBiNg9E4GI2D0TgYjYPROBiNg9E4GI2D0TgYjYPROBiN
# DATA g9E4GI2D0TgYjYPROBiNg9E4GM3NgdFUa1G1e1YYjd8LnikYjVlu3pZEU600vWqt3Gf8TKXm+bXq29Wgks+OTq9ZDhb5JzVKQLXW
# DATA +Jlfqc7zT2pBp9Zcxj/hUsoHU221vEqt8h/9VsWrVMr0p+G1/E/9oOk1Pb9R8fzAp3dVvUqr+mnFrxf9KpUhiDm1ol+nW4r0jW6q
# DATA 0U0+PVD7j5UWPVrxqhRCtfmpDy9yzavRPdV6Ll21qNmqlxcBMRKhIpnwRd9vDv0a5QteVC8DzzOX1k6r2wo7y9Kq0DNUijGZH4pd
# DATA UysHGbum1ipbFbgmX46W1OZuJ6p3emdgx3BFNuwYbhMWO6ZWaYRB9VR2TLvX7dVz7BiKT7PTttgx1XqLAxJ2DHUSrTCy2DFB0K7W
# DATA Lp0dM6BWcCo8Bk6jz7NbDeXF4rio1C069ti5V6F/mz+0ze0Gmw9ZkKcjaWzeDG+2k73Fy2JhXFelJeunZGF5WKr06vInF5qnLBoD
# DATA lOFR1PT+OXKNFPFciilMWEZeIH+Ma1SS3YRxZftzfGuNRwXRoAzz6Y/6V1uYbL3ygLiSVrNBWeazLj/HXpoRKwNyUBsHtXFQGwe1
# DATA cVAbB7VxUBsHtXFQGwe1cVAbB7V5waA22iDU0j63dl9bN5ox/Eb3+nzqQj1WQB+4tGv1VMqsSrV3N9a91x6bxLt30M4/vHU/U/PC
# DATA YRVLzmVEOaw0XTB9zTNrzMkHd27YnRu2Tr6408Pu9PBpp4dXak1eyqni11FzoTSXBW5OFl+r/sQF6KVDaw5vPoyiJ3zCUdrsGbXm
# DATA srHl4tTmomigVLnbskpCGaLVB5Wj+xJk5/R5YwVuG1OpdifQnvNojhQNji5Bc+6dEQ41T6WHTZVSNuzlXiZQfQnic4/Z9aXSSCaI
# DATA 6s2pTtDYUYT6dfcSdOceylFi+ADJlFNJNnCBSylX1p57H2etQyNAh5YnIxxMFjIvsRdqNokuWH1OeWCMdHymyZhTBsgOt+qEmFOz
# DATA lGHoAqa5HsSSqM9E4UUCHhKqc4f1uTcqZeqa3cmRzugM1RAODsEtHEYsIY9bsFBFhsZgUPLejXumORSAexgstkWlojpCVCZen36c
# DATA RFiwGhzJk9y9HIapREcThZRaLddBUXlHY4M3V7SraVKBJfYDFQC1Doqm1Jc+fIMTdSIeOpn0aI+GlFWSATpX9HF/6iZHOPnO2wxo
# DATA PGEpABqp5yV+5kaqhxGOA6pT3DJplTtk3DldNv4ZP3nskJPOfs/sd2exP3cW+7ZIyWvUAeLFfLMQvZ4j+WbM8ucKjgLR85HHe3nX
# DATA QCSvWD7oxstpXAYfMhM5umg4pC0HdVYypLVJQU+bHuJYlakOMvFj4RQlPFWZK0jsapBSVLsbQWx8fSIPgwaALXQa2njPG8yG8SiZ
# DATA 0RTR2EQjquQJRGzG0WAAaXeMoX2luE7216jk/aQtcvtkmGDTNbSU+mSSKswB82z02+1ovAUDje/ixOhYvA+7iIKg2FHlpVpjmV1s
# DATA 8vH5kYi3IRyl0FIPU5ZQlxaiNZ6HkLCerHs/u6G93LvfkhaUknmZ8lJ0yXsvSafa/hNxIWb/6FjfQQZJ+wJ7Cco31F/DNoCwPXUj
# DATA VNVZNmQ+Js+7SIzVMzhbzdlq9sjgnK0vrrN1NXPyOiUc3+PFSl2flQAbH722oJSQ1mM4wgG026T9ZM6bArsRGDDJTjTtOCx5DzIx
# DATA QJzCEZU2g/bhMmSnQWjpB7JPk30HvbjjpTTd7xjPSpu3kmWagaK5uKEGJKdYHB9Z45e1PsRkFE4mmifEh0vwHnh9lhiJ6ozjIu1S
# DATA rXOjkvIn5SdTniz9YwZENFc4x4EdiTgceVq5n5LBwErBUgKkWTznaiKfX5UtAerl1h2mo7SfejXhDjNz32H1GSPmYKCXRmP4QxNl
# DATA zc3fTnYDt6rkcPU9+2z2MDKLP62+s812GmtkT8RK0XfellRl+SDjsfYWygq07efD0LDGVbjWZrQ8n+Gka5zwvOAv7niVg1YOzIGk
# DATA eGewaf2ylM5VaDLjnLhnEjAfY8nLMRts9yHiGE8gZIp6n5mtsNeKSpOzIBKjRczMtAYpDWPDpBuxH38KexaGn7bgBKVkOxPhgDRS
# DATA nRELDWkje+r9ggbcku1f3dCX6pltcmxp5JNiskZLmAHwiuVubkT0jOV0nbdltyqerPJtWUKPVpeQrsZSSI/G7IPNlxA1Y+5IxOMO
# DATA 7Au0Mvtk/4gbNPSkriur32IHmjUQPC+rICK1mkB9FFMOlC52MCor5fxlY6fg5hfMg00L5kE4GbCobDgY6oJ5lPQYxjqiUY01Uw8x
# DATA yaMRdD8/Nyt59w6SGDNjynvj1i/Yrm8ulTH1L5icddUsEdPDc5eHHfErK4+s792yPP56dXnoXlzK46/JYFnoyGadzmzAarJYBFQn
# DATA CVXj0JNVxdKjXopXEnAem4aMkvc2ta6jAhUhmSFJPBCV4yH3YslwKPLPZFwMhSVGP8XIQbNefP6CylJ084vp4abF9HDWbs/3Z6+z
# DATA iLXqzaLRJ8lR1oNpMa6S90FM093ujDr6fVmKMvLJelUos/DA1Ka86oQzoeOduyzsaN/8TuzNTTux1+NJl3cMjOAAosYxshpPXxSv
# DATA +7Nh3C1ioZAlxlV58KiTsmEPaaEpLPMPQs2lztb5bd4eStj0dhQSGU9q2wS0kOEeOnc5LSboTKWVt/9kG6Nt/5krkvd330/0hkOt
# DATA wS0mv1jcvPTPUMuQZizIDl3KauH0cphoz7THK2Ohpf0kyqHQ/o/jfzn58vh3J78BqwwYM/r8q+Ovj//1+Dv6+3eMR/ujx7Czb47/
# DATA dPKbRTDaf2WM2lfHf6Jnf+/RXxzg8TcFCvH4D/SN0Wf0v++PvzYvsUlqdNOfj7/GJ8VR+1dQ0fB+ee/3x/928o+OivYMQLnNNgfe
# DATA 8ppMDzV21ZC5IV4s5NUCz4x4m1UEE0+zAAANhTuBZWSoAxA4AzrQMegGiuhK9Xgy5T1jeK4nS1jGKQBPx1pyGpTl0RTEznf4NNvX
# DATA x13EVdPT5gvk8hBqNFqEg2Q/Q3zxDkN++TyH+3YvzrrpN+Ophe+4OIYaTGl1bgM1NJERnLPB4dNOL60L56e9Jxhwr03GBXZ00by/
# DATA T+OOmV4WtJGVJjgMhYyEIYtkortTe1oxv1Gk8adQSYmyzol1vgpkU8ly5CRizyITZvUxgSEVkeA1MFhNF9hq6+vlaiNmrpVdF2Bt
# DATA ffQdYM2N/xc8/msI2xmG/Rdiee9qhvwLH/E3GvC3GO8vf7iXiphPuhnlb1bzuQxuWz7hPEhyhhjomEl1+wghFeQM42Qmr5K4TgXo
# DATA lA5DLHyZpTdP+qV2lMKlFU2wNMmJpoE6O7agoteNe4btRsk+8hTJZENm20SZa7ytBkdWyKBgv0TUeYKxSaHJuI4J94pPDfNOIKHN
# DATA xSnvoUqnQuPipdkonYqpgHzJLIc7imIGetZ0RiEMw9Gsh88T20hQnlf4CdimmRwVk5FDtjlkm0O2XSKybYPRZaOJziYm8RXa9Wcx
# DATA 689r1TtwmwO3OXCbA7c5cJsDtzlwmwO3OXCbA7c5cJsDtzlwmwO3OXCbA7c5cJsDtzlwmwO3OXCbA7c5cJsDtzlwmwO3OXCbA7fd
# DATA GHCbH1Q71fJZwW1Brx71niFwW37NeVt6G9mqXrXW/LQeFKt1r1kt+tXKgP6pVLxm4Pll+qXq+RX6VC9WqoN6ywvqXqvsVRqfVmt0
# DATA 1asGXq3ytu+3Pi02i9WGV/GLwVyWRq1epdueg575jVq9WlsGPWstllyl7NXKQT9oVA6q9bfpa/4FJqw8ha1CKajUA6/hF/3msFhr
# DATA eLWm1ygX/QZ9qXm1uldv0peNI+ZXF2IW+IDENT4tVqlQi8iL+nsUAGI7qNKFHC2Od3LmXxb1GvUVmDtVgTvxhE/YPZVKX8nQb36D
# DATA QXKsalDPtwATLAUAw8aTp8vIWk8ebjbz1b7X4++6/2U5VBZ/rTap3lAYW2LjuBlpbJy0SAsbFwXNWhDksXF0U61Sz2Hj5kBygo1r
# DATA dVsZNq7WqQdBI8PGdTuddi/DxrW61VY5unRsHNrf6di4qjYKxCTQz6zgxyGZc/7F4Idejf5U6U89+KEdxBwv7p0hTSWmBWwFRny9
# DATA 91mxg77aMbenSUG5fGfemSfunkLz4LDAq2QrVsRUNACvGn+26VJBqWblhVed5IPx9H6KnEFi5kvYVa1dfNrLmWfaqUyq0B8/0CY/
# DATA +4riKVlYnRzITvuwqV+uLODnyqv5cib3C3YOrDFFTkkgWwmOI+c4co4j5zhyjiPnOHKOI+c4co4j5zhyjiPnOHIvGEdOWRz5DiAe
# DATA Ufh7sPc+vCVtjhL+snyHIgxnA5uYH956HE6gQsuPeHIzmtfLfIGqxZvYTLfj775MudEZlj6k/0b3rFPib/w0fwyPH34vnPZLPEPf
# DATA 4XB+5JcChJAd71tyaDxTvoUUl+n2NWouO7biDlG7Q9SbHKK2jza5s9TuLPUaveTrPWMtR4ML+qzvkpPWD825QKkjhbyymjnUKwdW
# DATA lSALnyWGHX2odJjlJG/EKvvZ4clxeITJtByehNbKyDo5ubEG8puietwWRlQXBCq8OjQdOjoCp3u8ie5xJ0xnoZJNw6fVd6JLpazF
# DATA rR/Ix9X3UgfbTRLO6J/Ix2dBATnLiy1FEO+vFkHUuSoiiGSUTY660CEKRwdhmikg4uQkNS8oiHcSdpvMxmOce8ZGAxxG8yYiC5kC
# DATA zyGH2dkLRk0tKnnUqmMcHZ7T0eHxsDs5KnhRmB5xQzm/7uFcGq5MotKqfxenGGpqstKphu0wmcGMzMqmM0v7VHMjFsnFGXQ5Qh2K
# DATA XDWbOZkRAasSdolgGFBQfXDv0EVkytRKz4GPh89QP+AvbWvmybnUqbMEPAMF88HGBfOQqnoRbpUjaIBbyqF8sLlAJTKOuPVws9EN
# DATA hEEyKDjqj9BwtG4ozhFCsQqK4dGYbUNkuKWmIYIDWNuS8S0e9JMZS4+eX981l5QrK6Uzd27vbtq5vRdj5ww0PGYTSxmZJig058Ou
# DATA wGky1k2nF0+GECedjT1VMMmEJdj4V1EvOaRETZK2dHeTCF9ZN2w26pNRBXUDW8bjPEWSi/mVlYg1SG5ZJI9XF4kZbqVMHk/CeCB6
# DATA KSGZNaZQ6PsUxgnst0RyuEvTHhh5qJqGhjkJVXNQmtWACWulmUxJIhN7ExGWwZGovZ27YPLRv/lt5dGmbeUDmZPSBDUeUxU2BYPa
# DATA DcuZpu6yRQiGNQ/jPB2Fqsc45fEe03zwaLExVyGzUtEMVyLhUxa1RunCc3ruopiL8Yurdfw8yInox513y3m3NvFu2VXMebecd2tj
# DATA L9ZKJ9jleLdYeMsA8EJvP0lEFE/7tm6sfu063xeONHi2B2zBqSV0U2wYUfuQ9bWct0ktzzCaaYT99zxRVQulO53hrnJ76YYpk1KU
# DATA ooRqnjddWXbFuH4qvLt2gp4bvdgwZgOpwtuqhyFvedUbeaMxb70u+asdZLyChFqeqHIdG9WyvJ9M3Whiph9ccE35itALu6f7iud7
# DATA neFqP5ZfCtiBQIHF0YTuLgW5+xd8WcrCMo5C2XRDQbyh5QvnelnLTEL5URT4cJFOley+sk2X7JI08VjMszGNh1PZkH5bgjinASRG
# DATA CgYjq73ZapaPJ+J+FWIs+oEFlegB6zWOtJe2IDMGtuHYKxLuh7HsusKWeMFI0eyh5BnIXVZPSx4XWoEHPwvIwuKVWZDQq0y1dYzX
# DATA wZoaxyPBWCFMsoiNBCEWFFlBDYfGIOnYPpLmKcJ8IRQo7VXEdLYPfi3vFMjWMNW0daQlKFmvMpOdnLGFeuSZ7QJ6T9yYbRiNl0VW
# DATA P/eGZzbUONPTmZ6bmJ7O1nx+bc2V1uENVKvmEx3mdMGiGTawzNC3YHZyrEAhn0SyTJhqKzR7iGWXuPO9eerWN1/ylf+Wczp3X6Ue
# DATA dL5h6WOBCNcc4WrKCT/rzKJcCAf8bV6Ee/64njTTToLJgrzraNQR89voX939ycJpP97BR4W4IG5uPcVfOC0bCItnx1a0PTYHBz8M
# DATA j3j6Aj1nY5jd5yU7mRyNzKIg/In7FNL4SJYXZe4EGuE4POC5S8l7yMtZU21BqXuUfYZaCZexOOPY4Jlf6wqxHk5WmqZ1bFQJ5ivT
# DATA G0/HA4Saxk+xdV2WIaV6Xznc48qNpwxTRhXqIBrsz6i7sGFl/3zy5cmvGUsGgtg3/PlPQJcxNuz3IIrhl5MvFyll/6v58VfH3x5/
# DATA AxTZv/GF3598efwnXCp4x384/opRZL/Gd9zArzv5e/oDENnv6HUAmX1DP3/FKLNvKYDv8NvJFxTMt4CVnXzhURhf0YW/x0Wg0Ry7
# DATA 7JmwDpE2nnrBH8Jy5br2vgIiaTh5glW+cBQV4PagWemE547jUKY/GGRohoqj0ryGBL0MbzbiwFibfBYPmI1KLTrk3Zw0sQynAkmN
# DATA sFWfOrO11DKBSUcyUDpomW0rWh3GVaPL5krl8shl3VjOYabmzh+rK1xRF+hlGPfMnVTppCZOLhhexvP8OOUNCGgOvDNMR9URzDYr
# DATA tQunmOnOphfzc+FAnEpppx91Z7JNZCDseEh+MMiZezGP1V49PygO4xFs7XBAlRv7SO5oTy+jM8QKm0QUsIAU4hG6YDEDlWUkbXJg
# DATA 8M2bVs3VJk6+qV0Xvmxt5B29zFkAF2YBaG7Z9gP/C+EguspB/6LH/I2G/C1H/Esf8KU+5hJv08tuRPO5DG5ZLsVeJHP0VDxSTOH2
# DATA kl5+3x5nw7RPsdzndRM0uhj7NI1lxIijYTjmhMtr0UfJuQGqnaAuYalFI5NkvyaPuFLvPSPOlm6ILeOcU5XCo+yY4XUy4AMIIu6y
# DATA Q20YUBGkiKXXxYEfvPzJKDmU0xFdtbkU2KhxxEXdT2YTsL+YQRW34wGyCtYdg1ZoPGLcFIwF0UBgPJc5Q6BATqNkOXzKccwcx8xx
# DATA zC6RY7bhSLPRlGcD+/jqTPyzWPjnNPAdyMyBzBzIzIHMHMjMgcwcyMyBzBzIzIHMHMjMgcwcyMyBzBzIzIHMHMjMgcwcyMyBzBzI
# DATA zIHMHMjMgcwcyMyBzBzIzIHMbgzIrNKsBY3KWUFmvV7YKz9DILPcivO2HLM65Um51q/XmwfVVu3t+jyCrBLVO73FnCz7lJW1ftBs
# DATA 8OcqIGPqc40ylj83m55POVytlYd+s1ykf9VnX3+eg3pRznd7lWVQr0pzIQqVgKJQrnzqN8qe7wPB5lX88tSH27h5Gj6sEYSNztI3
# DATA BfUFHJrfCMAl86qVYqvm+fUaIGh+QBnnV5n8Vmud8rpOtd5eTiuzIGpFTAdCCPRLjfZaS0BmFJcMZEaRMiAzwbFlLaBW7TUqG+dv
# DATA fcmrKuVG9qqq71/iq6pCZJNXVeqNS3xVULFT1Sxf4qvqjKLTqapecAZuBZXjLk1D5aR3tKBytUq92uzmoXLzCLmlULnIjxrdIIPK
# DATA Bd161KwaqFyn3ok6FlSuSu9t1i8dKie7C4uyzKCHuSrPIDy9OmVsl6aYf/Yz81C4tyLqzOOwsEh/qy2jv8H/2Tg4LNTF/6lCHoab
# DATA Qd5KjXVuTT09ywKdXyCxzXtdPgueTVUyuXBY3GKF6+uv2k3qwLp5p9d2dpjH7losVa0Gw1lZtcaeW4hzflp0idahY8w5xpxjzDnG
# DATA nGPMOcacY8w5xpxjzDnGnGPMOcbcC8aYQ12IpzTDn4TQYqcKdsdg5/bufmbmJON0j+uJ9FJ8fhlXP7JavjT8vbum2ce9nb/gR1XD
# DATA 3f1Mcem0chHEUOXMFyOOxtxVi3F553N5dXcma897dkA/EtwdLmUIPObSyZKOfW/R3/2RH7zsB4iODu2uBNCe0XwRhWpixnKzrEA7
# DATA iqJuCt6dfgaQPJEhSI32Ui86lA5kLKfyROyLLvEJxlxykNE4xbinzfoJXixZJYtPOzyh2y3J4sPOTlg4KMRUCOHLytA+2P3RTkxN
# DATA o/xavfyKv1soY9MXt3qsP+0N9+7uDO/u+bVa+bUPb71PVZKPWHKoyCBl+HA+9QYJzVmHt+vl3R9Wars0A+uyntVOpfDhrTLu5sf0
# DATA M8Mf0o2LN93Jao5kOWrATsqxVlUHzqM9jt8OUs+owX//4p+QsekdXHl5b1lh7sSv5gvxNT94paxzk0O98/lu6ZMkHtGzDC6USKuP
# DATA Ly95ZS8exWlfiaL6gS5MnJYVh4sAEH86gsqE4ADwPEMPd+YqTFHXil27WlDj4XpksmWXInmHC5xKoqhnFfT8a+tMRm55aDxZOJ9h
# DATA HCRjSB061soZWtxCh6zZirrSmXkXBa7PQ5emT9HPWHGUsB/pMPVDNOAiLINp1AfRnFKEU4pYrxRhHVN0ehFOL2JrvYiVOqWXoiPx
# DATA YDbNGgDv2tKanjKyG1GJmyhjdBU69mKsiIz7RKyYOeV6XMp06/X9pvMyF4zQe7n1ilowV8L1K/To1YDLivRTnCxnHpIR9t5RI+9p
# DATA SvomGBOl7EqmpF8rL5PSr9pS+o1K2dbS94PVUvqWQYPoc8RpYkKzKq5WeTn93M1WvtlBLKjlc8zuVsva/litq1/jeNaC0++sc5j1
# DATA JWEuaO/rA4yUbj6IeFcZxcIMQsuhW+UXlTMZEwqTBk5Tvty042M+E3Ll9F42nvFQKBOQu9bluQK5mNc+xLjJLd5+a3b1cl4qBx89
# DATA Gmgn1E3k3pz/KcN7ZuWyko4gPZnCBDy7SIR34d8TqRtlrGhL3lbOMBozXZrQWXZ/rpNnMwjCH7lblAAvVWHWnoHkDOtpMNyAxRw0
# DATA g2CVBk1edMamgi3yv5ZzwiQDc/MHjIR6hYJ9W3oIsiFgp/INnn1xi7yF4eYlbl5yyrwkZ3+6qYmbmpw+47hWiTuM8ajgOhLInEGm
# DATA cvemmYgI8IA1n0xbo9ILUxa5guAUa44ZEaqCKKcNQ3FcGiE0LdYwP7mYQy9gm42N/RYerW2ACV/zAxGei4QwC1cp2jclhip0aqY0
# DATA zOii7Ek/nSGa+/zbLD2iMXfETC9KoHQWBQUhkumRHmgZSM/dRfpEBzruJ9NkfxKOeageRzCklbxvPGHpMUliftibhoxVfi+ZiLKu
# DATA Guvm4aaCSLYsP0mtmCMWDo07MvRthwqDjG2CqmMT3z1Wpw6BIoc+3D3hpwlWoh/aeFF4yEEYYKk1+PbWxT7uslW3NvLzxqOkwCAF
# DATA BCKcGoIwVPynBvTcYUE4hb/QmsSZsp6wbPPae6pY2uiyhU9g9dqh1N81abqHHfajBOTW+WSJmZDnxi6oKpqKTGbhA7j31ZuRr2S2
# DATA 9UHwVcgGyQL+AcBeRB5ryR2WbYNRU0AlGklSwLyD9zaZpSo/VMAx5cO9gyTusiQ1q7QBoCBZSgNUwsTYIaTWxnzSjXenLJ/Sc6z/
# DATA RmgiygEukzIdZyyo54Srk57MwqBDNxwmXWncKDy+bMrK04fnkl4PPnVddlrDWsqw4I1nbbJQrOdYf44bYdiFBeRNuA5LZaWxi+HF
# DATA /EoPJHYadMjSTqlNrkviI6DBFdxrikHESiIIZfJC6hliaHtRd0dpHdPzvdlgcKR4Kyqm7MZJuaJKuoc5UiErC0qfcNhPlDoidZDY
# DATA CUpFPOmjHUqBoY+fR9SKYfr82dOOFuZs6Y3VoJ3p/Fybztuywq5ZHdre878eFvYYI4GGXbJRJfV9PS3s5qhJPxOSqqcRJLJ9/5rl
# DATA dZFQsbxC9kUzxeYVx5cixZT7jdW8Uai8C42MIKkRqZg1ycB2h0Zj3YndfZ+1S4QrRlMV1ieWSRO9j37HPW/GmeWM3gOS2SPY5UIj
# DATA o3qT3SszE9i0sjs9gYUXQ4rsSN10Oxmsap5iL8PORfXlqUW4zMG4FhMCV6whOS/oj8MCYxni8QQ1Oo1MMxMF59BMV2WbDRn2Q9xF
# DATA dm7O20o2N0SLbS10trR5Cik5NWNRcm3gLqyzLdh6z5uVl2HNDqO2Er+2qWb/y/HXx/9SPPnb4++ZMvbN8XfHv2e6GH06+c8nXxx/
# DATA ZRPGTr7ElUXA2f+Jy8e/o4e/ZkTZ1x59+YoufkOXvwOZ7Ph3Ht/zB2ac/YPcd/JbBTL7CiQ1esGX9O9vFciM4/MV4nTyd2CgMe/s
# DATA 98ff0w90/x8d2+xZsWWlkaPhafF1XrIy5E2sA9EcTtTFefKWUHBTtHrEkVr5T6GyyAx58R4lB+zlCSeZV8kiIaJ5rEWZvT0fDYcz
# DATA s23arKO4aprZkoK5PKKZ+FTShZer6/O3yw4Cc/fDKKURqCMDNhfSBaPNxL0kev5wrcjCH1MLHNhso8K7cK7ZPc/SO89mBqYG8KIx
# DATA hHRmA6ZwtI/wN05TKPccqCcSQbFz7j/4Kd0vmuYFzanQ+10MxITtnwPAiz26OFjgmW1YM1fbOIvN7rroZhsmxXHOnDVwVmtAY83O
# DATA ZgS8EE6tKzQALmP832j43270v8LBX+rnQk5YqLNraUGXQTZbSCTTzSir0sVogXEmy8oeVU/U1FcE9FTw3n78+MGjgjpYqlaGuWR4
# DATA z+iE7Ade2eFkYISGUyKjKU1UWWrPg85TPeZuijczVcGjvIYyWN4AQMriDjBnmRGQB5yNJ1EXvpG8UWAbAwVupugsPBgYo44yD9gq
# DATA AIdKzENBTnH8U3pNRjdjp0p6lPJRSnVP2/HNHN/M8c0ulW+22Viz0cRnKwP5ai3+sxj8F2bvO+yZw5457JnDnjnsmcOeOeyZw545
# DATA 7JnDnjnsmcOeOeyZw5457JnDnjnsmcOeOeyZw5457JnDnjnsmcOeOeyZw5457JnDnt0c7Fmr1qrXz4o9q/YavfYzhD1bWH/eCH3G
# DATA masyjylhQtuqVXKHxfx6JZ/rVWE5SbY3cxnXbUZB1JvDN1WbQSCornl8U02y2IqHvFviIeyrLB7V+UNrlSwatXls3TJeWN3ihfmt
# DATA pmFQ5Qhpf1XrNv1GdbHmNGtUdZp9qXNW8sJ6u9UJl/LT1iWvIqS0S0pexaJ5bZw8eujCklcVxtclJa+qnt4qefTQuZJXrVRuRCOp
# DATA VpuX10iqdf8cjaTaLJ+7kdjJu/BGkkve1o0EyTtvI7GTd+GNJJe8rRsJknfeRhL4zRvRSIJq7fIaCcXiHI0kaNTP3Ujs5F14I8kl
# DATA b+tGguSdt5HYybvwRpJL3taNBMk7WyOxga3lplcLgoNavV9t1Q6Ktfqw6LfqXq1+UD0NoLq6EZyFhsmWrqFhstFs0TCr7XqlGZyF
# DATA hlmOwp5v0TCr9ahZMzTMdqfT7XYsGqYfyM+XS8NUm3lldmc5e9Sym+Fj8oSdTHTbqdbiNfYl2yZyoWL+unjP/FaFxSWzJi+ZlZrY
# DATA KiOLZrlQ1YL52pDrvHqWf0zPApdvNszuptnk/iQc5tboTkuuembJ8vziDXqlfiHPF+/OvIirdkjKi3wpInEFLASCpYZF1Keqdvnl
# DATA glarBQ/MdvBO9hgtSRW7DRd8z4vbhVZyPx2t09E6Ha3T0TodrdPROh2t09E6Ha3T0TodrdPROh2t8wJonYtozv24rQCKWJ2D6ang
# DATA mJpBRVdu++VaM2jU7+TmLOoxPjyMxzTikAzz2RhXXvbxZKV2R7Ex31DH2KEfMJr2B0eGc8WIRIoJ1as3sb9/p8JYxLfi1wWp+C7O
# DATA mcsp5fFglnoQbPbUi/hZFaVVz9/zKsEPzdsyoR2Zl1IeHESM6tyhOPwIa/y7y0KyWYbWOVMnCOMEYXKCMIuHjp06jFOHObs6zEol
# DATA 5ctUjdGdNeQgpL2guFjJARtteOeNJSFzc3TMrgJoKEMlgz5kIGMVDr56CkhQP5nr5tMcsg1uhKUgQd/iCPJNZX2nwQmupgma4Rws
# DATA QfUZYbNgyRiDok6Ct/M38eunARGt4ExS7GsmNcHpaalskQyxNtADwCsqJsHOe6fHVz9nImsuWDHdLNM3jKm2g7idQigRkiOZ3UJd
# DATA 1ziOTqsuWSAZeDK7ZKLeOC3m9TWxXgn5M12AnjLxeKgK+ZmH/i0j/RkLMTK9H3omqmPC8uDm0TXyOrANuEjDIc8BeHmGBWHUXLND
# DATA kypWi2aoCfZG0vSm4B32qfKRcTjZj6zQVO72etTXtmcT+DbwHE2uJhEUmuKpFvhR/mqZeaQsy81KTFSljsRAZh1Mu56VvPvJkN1i
# DATA 1PUVlFjPqGv0nzLRJTWZ68oT4UTpImW2TAaZHVK8ZhP2rSrxoQ2ogc+bUoxjnriJwIqJgLP5Xwibf1vSyU1RirR3SqxHnrwV84gp
# DATA aom8Hg2RuBGr9lDbGkZr2SfXJy/5bKmrnaYuPbfH4zLAJ4sCmhcNP1mmQ7oUgJIrO70lRiryMsDfm7DntYmw9A5W9Vx7x+tiWhtD
# DATA Y0u5b0X+Y1xlzIKDAImIxmc4lTJX5uYmOMxH2bRb4xXffvzeuwXv/qNHBTUOS3vhYUFpuQNiKfMiEVocQyU01EqqrNRIpWBkP+M0
# DATA mzdosB038HiKYXsNUfGRdAay4W09LPKeFQlViXWK7kEJdKTkUTl2nCBKWDcCzS8adaAIOooofkqPtUC1l6prXy+ziTxrXpV1LZoz
# DATA 34GcEnUtOCvWtI62gimywa0OGEbizxAYKcx+0b5nA3pypCQxVSxL3gPNqUHMeXVMd2Sh1wvjwWyyjmb5UILBwtUqnuULZIHb/bWz
# DATA wZ0NvtQGV5XEeeKdJz5n3a003m+OfjvXaYzUGc459MRTaDzw4quJU2zcS3iQzIuPaxf6PP1sNgZOsOT9DHvEjwyihe7ozjoQkRli
# DATA LDbSxsbfzkRjtnc2FnLPdAukeeLr3Ve14fcIx7y5YUO/IlUAbJlxqL7g1dvGSpxK7z2d4KMIc+NVHXHWk70xSWgMpobdX3rDT2VM
# DATA 74HavOKWD2CyIZWixc1i07j1Nt55W79fBqP5aChDVRlwxuLhN3Xv/lhtTuQaXPAwrPSo70+ozBj7SVVt2uU71RhR8GQwLmipbXDu
# DATA gClO+xJuV0VrRTzeC0dUp7q2LWgicy+TwJ/7XaJgm27G/qISnUQQ7+bFA215nR6Rn8WT6QyK6iwlbsVBFTCbeVxbWVKe+5RJMjCR
# DATA +cmYFVXMDVTJoymrpI958KQMGgx0VU+t+NxWBXVbVboVXPr12O9H2s7L8l5MvrA7pEFfz3Iyto9WElek9rSfzAZdbpdizo5g+WHj
# DATA OaZWoq4uBVzy2L4kC3iQHA05CLLPwbMOIQ5vydCDRf9J0uaBU0nMz0bMQlQhrQOCj5JDpVeuTedw2tfR/2DCcvZU7z0WNxFnN6+3
# DATA aL8xO53JGqdgQu1tRi9FnR3fgx+YkZrZuEBCAbKob+eJEUj1IzjYaTiPRvrermI9ZmuD6xLznriiVXpCEc+HX92495VnHRHT6xkZ
# DATA V6EfDcaqP5MFT6svYhl8GiiTHFRhHIVPUMLSY6LuYc2yGw3xAnuGpcAKFIrMBxkLj1ZgT82UHWODz836J+pnPNyQIf582faff/7R
# DATA 5x+Obr30g+f9P8r6aPAxOox4NANUdXx04e/A2mW9VvuBWjee+9cvB0HlB+Xsvx+Ufb9Rrv/AK19FBszQ5uj1P3gx//vLv/zLhzMh
# DATA RHSoA4m7PM6gUtxKeS9ykbEfWQXx7r/7DvUavMxJ7TsZdHkJnx4oUVgviVQK2bb7fNhGf/+E7EP9OUlf4tELnf4gbnvq8gP6qm+Z
# DATA mAfTWVv5Z/QVHMnCcKC/z8h0eemlDx7ee/DgjYfYQH3r1q2X+IzNS2qDZU/2VbOzaYcmk93olV56a5d3M+JkyC0w+G5Tr3gbVN/b
# DATA nUFMM5hbd16Srda9tIR8gJvv0dGos4OHCt4tmq83b1k7UG+xU6iI0ItZbt3a3dX+pVL0NJ7u+Lt3Xprf95mPGp8j+1g9RG+g3vFw
# DATA xG/OAoo6yK2C93MVmeXv/qjwkud5n03lFMkrPm93KAzDp6/Petj76NerzVrhCVmZj+L9UTh45dajd976m3feffdWIZ124+SVn9+i
# DATA 6zQ83CrcGsdj/KO+f/T5rsoetTE1mkxo6PnlL/VG1ZQDtC/wYrlsfF2dJbKHeC93Wks/38VYME3UsQqV/zoa/OBrXFBH/BIcjMLr
# DATA /0IOD5Xi9FHYi94hu2gfhxRwewn5dR8r2bu4c+6a96pXXnb5Lp+2WZoGfUXF9RCGzI6K7/wb6f7s1NZ8UN7nL6ESv/QSTaHhpvyY
# DATA 6UY78Sgd0yj8sRQ6T/53X0ERIwt4BR2XYAPwhxJbEymmUDu3ird28cMgGu3Ig5SQwK/gGp6cRCXsJ+BtxDuTWz+/V/wfw+IvysXW
# DATA x6Xbr/yH4kcv38q/EP9NQkzlfoaEvYHi37n1zugAp32snoSfubXLz6iBeI9bei4xuzoRcgtXlh2q+dOPcVKXYlrzfuRhQ6/6Z30c
# DATA OFwvetohWzeViaSKAezNSRe9AfqjEu9+2FHvRNX5GPurd3Z3c3maUkyn4aiDqsiPFzycHjDZqa7uUrXz/I1yR011FcY0mqjY6et7
# DATA Op4/L38kP+gbsedbbuJDibfe6VKx3FKPR6ODeJKMhmpvuH0fTed68T7d+9nnu3LljdGBHAmykzpfCcJij2rAR5/Va5/TzSYWu7rS
# DATA WFljvXwue6xfdlXjOU8m4TS0HHDhr5isS6cRj+wcyF6xWIx8fwFHbzmSt8jOw9MSDF+YzF94Wi7PXdq7pfasyLXsfcuT9dNROhtj
# DATA uKLZhRVNlSj8x6c9P6aUSU/BOwZ36DUFz9+dT8zy1vrxR1az/ehH9CROrZ4WM53hdvWh56yYcZaXaHiMRl11ANW019lwB4WMW0o0
# DATA 2aDujc/5oeyxDkHZw0+j5CtBfYPm+4YVjWVN+K+wtgTHhjdUHK8fJ50nOF2Df6jy0YOTI54+FWS+3OH6iJMMKDh0ygLTI9O/pILE
# DATA DizqexUtD7YM5rRM71OLRHeEfgaXlJ75wwfNkqGYLqb9EPuvpLma3m+PIjuK+KI4spTpUnocwXYJJ0c/ZmHBZHLEwnbx071b9OJR
# DATA 2JnhQLkZydF501S1q2/OMpBK7WNlxXCvam7Z9W57t+yaZh7RPvME3UmSlkAI29HhFHDlJx9/8PAn77/7n7xfyrf7D9+491h/eeN/
# DATA uP9uwSsnQHqYMDl19HOvy6Flr6Du6VAiT80tCof52ijX1ECJdlj6hApuR1WZl7lpZi+Z2gnnjFY8tT3LSixRge38PHcb/rvV5VqC
# DATA 7lKewqeiuHfx0eR6Kcv1PRz2gnVZwl81GpD60dPCYtDFoqoSHLrur17B0+Ybv82Y0/JymmYXu5NkvHcPFteycFO9REP26d4oofcc
# DATA FjHzjQGSSSUUKrkiSu4W92imIHeXBohYUhXBk9rm1aHoVoPvMFP0gI+f8UUZ2PlgPyrAWTCdTaKPZQvl3uPJTB281h/F+tyrlguy
# DATA bsrXd/MFabUYVajaiIKfaryTv32z4UqHOdcDrmyhm3WTbIl5MfvEpnYvKfaFsujn66NV/dgok0wPp9Ow07fj+tFiqS377/9n7+2X
# DATA 27qufMH+m09x7Pj2ASQA/JQsQ4HdtMTEbMsSh6TspCkGBRKHJGIQQHAASWwaXXbc6eROXMmkKzU11VXdfVN3HkBWrFhxbOcVpFeY
# DATA J5n1tb/3AUAlTvfM7dzbFnHO3vvsj7XXXmvttX5r3jlfnjrpEpnnCtjzz/e99vly5QpLBiRDo9zZG5Xkl8jJ9QvMraVkcqeC6SU4
# DATA APMR/fYIXT66HnuAbuuJDbsxZYmGp7w+cIwdZu7yJDxNDav2zY13b9+9dWvmykFN0JJiNc16XVHL9R0EcCiLBoAnUUnImJQi5NxK
# DATA w66tD4/Jqr9Fb2TpuBjG8jVb8h50gKoI3TAm5XthEUZRHRLhozWgGMpiUpH+waq5dMJh2BS3UTLKDJarSX8qCf8iBUOk2YeYhjPZ
# DATA oH8QiFU39C058RdvvpmQ2plTalBhtbbBupbcwUO7lVDqngS9l3popTxM4HxqDUCo8QSRHTLub6AWlt7uox+3ochDbUM/oOdHneFp
# DATA 1k5xjYDQmk0UB5ogvzWStNnEFWs2U+40L99/UlPiEKPYT7Nvwuw3n/1vFQTCq8ue/Q+tgv9l//tL/O9bLy2O8+HiQae3CKJDMjgb
# DATA nfR7qwsvv/wyAXdwvlq8fOGLMbxjwBtfvK7oDzKV9FY5cG0rMSohbavbBbYwxSqI1xRX19Qv9GlSf5+0crQNqp8dxAcbWkbAF7cn
# DATA 8g2i/nkyHnW6+hfpEPpX3i22QsJ8aINka2jbI3375OhkyMnw9APYb47xkno/Hnah88xE1RDgGemBwGPoHiVhRX7M086npzlI5YSA
# DATA +V63eR1K16D+JAdntER6YUhoxxuVYfbDTK4CcW5YAc1p3dR37w6Oh6129i4CH6gPh33RRxRME59c6FBWAjUpN5Yj5rSRgahiUpVg
# DATA fHBJVT0+/C3DDSk8VMIy3pASig6iKTlUpWXVHisZAzKbigUAHX4arMnwN0YYGDNSuhQ1rTRdflXr5M387BT9ZUqWXEnDTJ/967Mn
# DATA ybPPnz169sdnT59/9Pznzx7D30+efZk8/0f44/fP/pA8/+mzJ88/hGefJ88/evb02ZdQ5Otnf4Di+OKjZ188//j5L+AV1f4D/qwn
# DATA qEegZM89kONRusNxj7VTFOpL/CMXGZD02Wbflvzo6rSh7CVHRTaRDEQPnuf2+HSQq3dZD+85m638sNNh+QRdzvCsbawoZY1tMu0K
# DATA KceE7iQK7+n7yD4GWsutGTUXRAvofcMZUUR+8FRM/Aioltgtd8Hxav4BapAN0h6LVE9s6fAEKKAkSih2s9cvlZksysV6Ks5i9PVR
# DATA d4xINMFn0E3Z/4op1cfrBUpEpkCreJ1tmw+UoQl9CYQL0NDckWiVv3nUtjR6Zz5Frd++aav1Nze3N27s3tn+vtvlQM12xmF/za0X
# DATA lcGlLqWJj9QN6vBgcefViIBzmpRysHbjHu1BeikbnO+WxUClzeJonRJENjRBrRYYvEtv1I3xbN/5Vd0/X6pcXZ5Y78tv3KuVL8uD
# DATA /fOVytVV1IPsT1ts4X8++wK2/+9gk/8YGcRnsOO/BBbwVfLsU+IEz/4ILOFrePk1FERu8KgCz+DJh/DsUfLsKZb4GP5+qs3YxArZ
# DATA UNhFOJSSmgQ4qLRHZBOPD7V70WRmTaWodJ7tUhreS9FjNK8vLiLvkXnVDeBWX2wNOovwrXQ/Ps9LV5aCafg/nn2GrA+43CNkfsAQ
# DATA eXgwUpgTYpkw/qf4Dhniz2gyvsT5gp/Pvnr2FbDEJ9rWDWoq2YEda2kldezZy8m3G2KDpuJl/L0ya32wN09xdZ7ih/H7j7Gbj+bt
# DATA vmHxfBY8/+XzHyNb14snNgLLgk3WF7ZgU0dt+96IMHro30A5h3HyCyEC58ZHr6G3e5wm967V9+3m1GydsQJv22pjS/nCC/l7S7VX
# DATA WD/+ltz7weL+5XIJNuOi2Xu15j9U4eml8uIbqRh7A/M4N4hufD0EdTomYzLM7nlaQ8W+Vksn7AFsXlGVvZV9RUkwa+UZQ/fHW3e2
# DATA NhMPRX5UDe0kVA838/NfPfuyYjiA2u208x9B4UfYEBQDzvDsMfIA4Q/QuJrrPzz/BCjsayRPpFz4/UtrVhnIMLaTeazL+7iT1bjt
# DATA KcSanZ4Q6vRJmLEXaEL+AFsLljyhQX0uwg70+PknIOXYPRZDlFw0ILKhze34bYzN8bAuxukutPX1sk4frgwFuS6bAGdwYiqNv+g+
# DATA C4rgZiTClBXAWprBIi0DWeJzuv6AYvRvoxFy6CP1Ugrn4aH0Gx7G848jq/bV849hToiM8Vj6jGjrE9638fOLTqfrzjsgY5iwJzyR
# DATA 2HRAss8/SbgEPtSUIMtN3Y6tNmippVH//aznrm/xBTawi3u16b+BK9hN+iI99/xj5OwwsvWtzarZjHMQhIyolK5vbTW37mzvNlaX
# DATA lpfu9bY33rm9/t76uxvNrfXbG7ead7dvNSSNDUnHD1r3s/oq4j70UmcXpqYmdKa5e+ftjdt0WUGDYFF88/buxvbt9VvNv31vt7mz
# DATA cWN7Y5eKiP5bo6LNk+xhaRWld7f9e73d7bs7u82t7Tvf+35j+V7vnfXtv3tz/Xbz1sZ31298v3lr8/bbzY3b62/e2rjZIKxZuqjh
# DATA 1ULN1ZfCYitEtnqxIKN+I9C2SkCjwxtNhiJVwK+rV66sXgmW6N+Zdxpmw6T5/OdMYUDB0Ba+5PruopgPqN6zQzCZ8+YZhUiEe5qY
# DATA UFhcmSINAkXhgQhdRiHhCyCcr6DfT5DnfPn8lyIMyptHytYSEfykv9YVX8nc0NddUeN8El6W68LTXARoNfb2Hfkcr77j1950hX2o
# DATA 4emmXWSb7u1BrX0Cs6N6hSxfubU25bKtZN2tDbJsmIOOcz8bDjug06epsYUwiiSZPtTNbR89izuHHFhA+BXaZ1bx0OQgQwditoKQ
# DATA kILm4IY/a+j0Gs7cbf7OO3iLpgVSbgBPZKiTuhqP9Jusa/rHS2HZ4OT6nJgsnEtAOcBznjDJ/+rZr4mz4iPktciKP0NTBGwFEECw
# DATA 0aoq/fwXDqt2jmNaBO4DPZX5y8N5kBHvZCO8Qs8jk5EzLQklymZSDYbnckJC41ck1/weO4fSg3eofCUDwn/gt/gBoJiJ+wg2PMgX
# DATA cMBhJWgOTyucsCdmSeLzLm4dxX2bZ+blKPgC+vILPjekE8Gw+AT2F0BEcdWJMlLOcqCo9dDi1UHUXV0Q+FigxGuibmiLYinON/bS
# DATA m+u762+u72zgaZTul2uqrn0pU3o7OyObXSUJrI/e9/Ttqqy4ehU9aGGtkEz/QCuHrJuY4RMWQFBGw4dGluYFBckSWOfnidNxI1tJ
# DATA P9SfWl3WigdpkRaDRF6C6088xdmm+ET7XdGKeLuAHksT/AQDcTJ7N2yzOwmU6+Q0IWid87wa+M7JXEqry2a8acuKv3UbhmdtXxwL
# DATA G5RAmqabfRxVySo//54t1zqM5BlcsNL0Fu6YwiHR5WG3Q/A/MPv0p1oaDsDCJ9Rh1Xvu2TpXUgdT2TNjUjU2Y05iH8PLTTTFlfxp
# DATA I5+utFzrsoqN+p/qj3toyT0E95sdLqz+UZoA1ZQ1HHhOg0k3t9a5AVREv9vtH7S6m1v3r6qHXq9hcJqGobqaMZHu9WPVpXDihcIR
# DATA qlwCesXIiEkJymWaDkVetmGZFBgsUhv3QOguXVIN8d0A+njhkSb7hwzGVNzmXdISGRKKjUFmF8cPK2KSH7FhDPSEL8ho/jR6PNAL
# DATA PgWuKznqMbHYT0i9szlEwvaJJ5ZVzToQnG2vZiR2SMgMvPgJjR2EqfgVyq9Fp0MBd7POAdUtm9NKt1+Y0bqdhXJcQE/bE9QFrYOr
# DATA ljz7NZ+8j6nrP6MXv5exfi6r+ntaCdJfbqCGocd1e2P3vTvbb3vyUmyKVbqOvoxXfufkXFmS4mX0nWXB8ZBF6KZ94nmCvQjFOR1X
# DATA wZeMzBJemGBEVjmowQJ6YSXyj60vBF5D5xOHe2urYETUDr1aqTSzvpAPyNr/c0J6OKunT/RFru366ZhstBZFktSHpPM+Td7e+H7j
# DATA 3fVbdzeUnQQeeJ46pAno/Ne2UsD2Soyhp/y6qBhEnY2ghSnDiPb8K7pk+4yEra/ZKvERKeqWciW2WbbmoOL1+3QOpYRcXdVomN05
# DATA bmOuvmJ6OnWCPTUV/vzfRe0jaylPrbVe9NQbANT+iVa8lUc99My+OFUxFeZCdWGqX7TjvS3Kt+vabmmyKOTiNH5OLO6nykYU8DHm
# DATA xzimr3noMKhfRrRas23xpqyZn7RWrly1R9PuHGM0Y0N5CNSkSNl42Vr3wnQTlg4P4veAuMkOT8a993GTkRjdbZ0etFt1daNHuRis
# DATA uINyJTlIfXs696jGMcolas8Zl7w/yR7yX/quhiNRmzgQOFKN564o7/3+KPTqlVuzLicrYZY3YLmVbLbo1IwjwftgOqMHeGWNFeAn
# DATA nmADc5O489Y6zNzO3Xd2DNdFK+PAueWeI0KELWjcctl0hro5lwGEiMZcktPtCRH6Y96jTFCwEfRhzVexONxFexwYDcE+xA75lC+n
# DATA SZJe5h5eJod/r5dqTe4TGkGTl8bMe4VPkR5edqccHTd7mchBXAlSWr8Y9h+QKBj03fZiKLPZhByhbam78KoE1qFVPSLf13KSlLzV
# DATA KaP7Xv9B8UWJugYgMR67HZVoCldOMamvLRmGjgsxGz//CZ4gHwPX+tJit5SUsUEzuBi7h6Bb4BgpqhdC1vA0YBZI4OqeIzqWf/F7
# DATA KRIa9xIN/dOosMi8Yo2OppEEbDU2xRUE9ArOe+MtXuM47Bq6XYiX8CjzHypX71w/EdnGKailFU2yZHZiqrWlDu4HdTFVBjBy+VCX
# DATA rF2nEXI+QJOWv6Pv9t7vYbS+hn2VGqkXXCTj/nbDJzGLvMjUrhbDXQF8pFaAz3LfaEKTpk463l/hPJbj00Mjkxh9rEK6oTWU4uHf
# DATA JrgTfCUd4HlI3eVW50OqksNXMXfEsNRhhtkh7o1oDRRPQw3tqeUlhLl0v1yON2kN16OQstHXojXpKFCGAuzBnh0yItOGdHbUgZ4N
# DATA yYVXmt7n6E/8KrF95a5hguekSzIG6ZazErpOEVVOqWuxxF7niEUCayLmqenPBto49iSLSMoXcZSWhpQQ/sgeJx3h0XN5GkPWTvcd
# DATA 7qoqMB0hcZApaLvP+QN9GcIdNsXxEglUh1LBo935NtT/LQeqsOR/BM71WxCKQVV+/k+Gi7GpEpg56cognYE6iqJpwMeJB2oOyaKz
# DATA q2INnFPQvQIRbk8HpRtEZrP01kHe72I+NWuCpKZudxEfLMx1SIBE3u/ep0xBeXOYdVujzv2sOerbcVIoCDhl6Uo1DLVyRPqqllam
# DATA yPM/F4HYOACyEP8Yb1hpZsmQgbf3pIw/+y2eO6y1PKL5fmxdI6rBqk1DzCo8Dmd3mI6uX0LboK2Tjv8RstPiDrtiujtXC0IBvWw8
# DATA GrYQSIIpQVkkQK7VWDKIIoTzb+5mEE3wuIchvpxHqds6y4Z5gplck9bRCHHM+z1KIEt+otcFrIWD0BltRX9I39TEHGwMf1MnpqpX
# DATA O2uddu2j1Lzg5xwWUi2sV/geXu+HRGyQdRYTbVf3N0LhEkd8T6P2Vfmauy+thTBqoEVZZEukFZrReuAhKKtPoSDQUS98G/jTNTd+
# DATA m8Zl9FHccOepQk9K68n5xFhC1J3DnZ1pVw5uL8g71Z9ZeV0o2T4iifYp7U6UarWbu7L5kbSB2+Qn4ijyJZoZHutLHrmgeFzAb/mm
# DATA jdX3z8jmxmZL4sVPHEOE6wljFit2LyqgRWrnBXqkSGVxFcU6PLnctJNzwdEc5HyLHeHUyeRbiaDaMi6TAA11elVydtXTK9heoM/f
# DATA ZxClfretUZuInBb8M3WWE3ZUSUGhnswO/4gG5ec/Vh2oBrolR98reUJ9VVyozf6VGaVCavIi4uZequcc79MM55RR8decUihromxo
# DATA PuZ6RRjUAS2PkH/E6ur8s+EcO8VzoUwNFi9VMpHXA/Np7UVfyH5YcsLHtthkjISOcS2UtOpzRCcqMtbiNvmbEIyFI+YVG0tnOGoU
# DATA Tpn2UlZI1HpvuV/2B6HKR6UZ+2Vc7VUlSFPhL/Ebf74uogSHg5xD83XXUvecrBuUfwnOBsLxzkoqSMMK5OwarAG5QtLmY7V2aPpH
# DATA dci+bTqnE+xIhLlK0kQwBWXemdCkYLECm9SvYcSf0tUHXxo9Um6qSSg+PQ6tUSohqEu8enPPoQRQ1Cff0ipywQD+Qk3A3h2mbpR0
# DATA 3Ndx4jFlaKbU1g67HDWmbJnhW2qw6jAHS6pYH6qSMdA2w2iPT22bkD2TxFqtrrmX8argLNY5f4/F5wcBDlswcycgapp27E4OO6ct
# DATA 8qEuFrCs7klxT0NUjchN4nT6fYFZR2zDVi8Zi3FGHbfEdF0vAcXQ7T5z7h5/ud34KN6M/MweXHHEFJKdG7kk/xjd6yVHRo7bnu9Z
# DATA 0UPWDtEAAKvkf+d+iG3T5vvKCn77zs2N5s7u+u6GjofZ3NihHStMlOCB8ISVzphxkZG9iLnOWB7O2+SmAk6NlTjgfOo6lOjBuZ/W
# DATA d1T+9aUVJybhMqedHMGq3agwNvXl8QtGqa8VEo9vSKwSTqR3HyO9UqAwOhrPvgcJp47N+tHBN2gG/jpZ6r/66qtGI9azbAeIb2eM
# DATA IiHIwdn9Tn+cJ5vvrH93o5KMc06MgP6ADzIrXXRvJLY/2CwDRMO0WmSku+RH4/6olfwQSAIPdlrIBxQXPsxgascZRZ93CLUIs3e1
# DATA RYulsIzxwISbSzAis4CKt/PInXDf3aNKP3NL2tZBdzJJk55fA1QHKdWCxZSeFS0QlasEOpv2oe22ek0GlkS7clOk+RIPrcKzjDH/
# DATA hycdSgNvuXIK5ogwhHYDSVoZDuSHZaJscpP0wjYrsPZgck0oDyod8grbEKnAYjUPOojTRmv6oDVsG3sC3v0Wm4TZrE7BJjKcaeUC
# DATA weOfyQXDNvj8gW9HOVLskbrkTUhKewLK58fsGeNZichPxJjHf1HgU+jd+MpkKyQsB0IuhhQHfJiTPSMTzj9AWKwP7r0SgYazvecd
# DATA 5xI2LWK/nj77nG+x0QgFEjVdJH0cmQpRWFDxpgiS2NDuc2Ay5XvXSyUPC0cv793xx7zUL5feqN+r8Z/l8+UKB/tx7XkGrdw/2Rnp
# DATA I7q+iA+Vr5nC8SnaapqBuuQWjDWoIf6G7hERTopf7wVnx2+mPO+FIl/z2DPlOv1GpG/BLiGnNb7AF4+ZBHguSLsl9GgAPX5QIlAw
# DATA xy29BkcSxkHtLe0nl5K18l59zRPTsOFgVnBP8Jup4/uNeEWgmv2ISFiWW+KN9MjQbvQZW5Nk4Oj7Me0G8jrb7ZFT/E5zDCCpn/Bm
# DATA cryQPxPD/lMOSGeLr6IsgwWdu9vHfiOF4QhsehVcMozUUVl2/KLyfN2uUQm+YG6TfDq1Clk+K5R7wO6hcDKnTcEmgneua2fvzP+K
# DATA OEtO2QEmKNi9c0f4PeMPoV01nW5436eLP5gap5DWXP2q/sb1Z85MygUGafc1WAq/KR8dkxfUWoz5vyV1tdsRToN6pmfAKhQOyfJD
# DATA Dqg09qUL+KU43g0cq/1PZEP8iGMzPf4UXOA80fGEPufi3ArYX0rQ4Ww/fLLD4hVCFbubx3nJd98iibHTGshEXFALaOTdbSypnZ6a
# DATA LX+32O90o/Bc97JgloP5/DeYH54C7f36Bwos/DSI5PiaWNLH9N8fP3ssMs5F53IwIK+KPU52Ir7pjYbpOTnuBXfeQhFOJDvSHzdo
# DATA yE9+a8K2KK6Q2qROMDf/A4b0KQVXPnr+i+f/XZi3mh8V0hC1uv2R41qgAZEa0HX6x0SxH0NLT0Ix6gsd8yIAL42CqDFxsd/akoBB
# DATA C1xWBIXVFWV/5qbI7Ly29NpVNSuHJ0w39B32r+N7t3uErHaPvFYITnU/nJV/dkZcQBRRa/ZTOvnIGZEeWGMostuLi8UU47y2fRcq
# DATA UeId6cTVRV039qOwBGyMJMv9is35xCVths3yX60oXV/EVvPyldDZh4EdM2BdypSpbVsqM4CMnZ87w6eOVQLtKM820Ml3i9Aky2V9
# DATA +0/yGYpi6DRdQ9Cj97OzvLR3SdqRT+zbVWrZwxGague7X1a+fLb53bu90Io0tl4P3M3mvlyf4+AITcfxQDvdU2X3PuerEXJD5ds/
# DATA 9AhjY3494usWdF57KCuWj6neaSKc++e0BnwgNXOjUjVx2I2vZCOF8l/l2NmiXY1c/1qzL7g0V1UopYxB7c6q8ldmOZ2Ks9Fyigc+
# DATA j9i43c8F/nyRmx9aUA22W3jHS1gt0UWe4gKjO0urZN/62g4uxjOGB+uspLHm2J5accp3dx9/tPzN7gSzA0CGwqAW4wNeNF+Ox9k3
# DATA tS+Af4grJmLP1dpZNsA/xFBleQoagQpP9rSiuLxEi6N1+KVG8LDIFafAP+CXykn+K7pWw8OdkCkSjJWCOfstOuNQuKgJEX/+sTra
# DATA bYwESxiMOMHEpTa1+RtqVvbMBt+nsRvQivjWkuJBUIwbgGKLKl/qa4mi094Rt4toJTs6yshACJ0vKcvhLHY1z4h0w9PGVGzvwR+/
# DATA V+MhOU/7sBauvtEtHhUNl0CrcW1193iA/NyJsw5DkLhQEIPktItjLUWi912GLsU9RABnOrkI967TN7c2NVkLvNTMOJQ2tQm4iqkI
# DATA 03iwaaNBKkoh876A2kEmki85IgWJzUQ7SaSahNzEQD0sGOFw3ymG5dJX1JdqmAH9d1AAReL1VlSyZ6iIUlmMv6HF2Fvarw01WhE9
# DATA qS5r/KK6KmMvh/UtQkOCX6PjIQOJq79/JHDo7Q49hjXFZACICQ4yykNylGu12/QEBLLsqPN+Gr2dfPbvhTsXN/vPgPpRMP0pxWrB
# DATA +nzBUaDKQpXwDnqKG4W2CAWgYTkC0/qQPCh/YetMH1sLI+uwJxOIkVz0l1+gNugPSunBuNPFRBp0iWDd+eyedHJhIYgTglcIfYKr
# DATA QxcnSg6gXTzw9XDQ7/IVN56YSlaw2htiPtSsh/TBwMRyB4V5BXrQI4Tg7GLwDjTYo8QHOn4M4YrhQKyFI7Qh/nGc55cuxQIefenL
# DATA JKDAM9RSl+qivGlQwhTt++krr6jYZE2i9ikT47r2+aGtHdgp61rK7mLYMGny+7E+SyoQKMswV3Y74mTK1dy4WTKM80lhmcNZLFC9
# DATA i9VbcAPqLTk57HQYKq84V+HRG2UMxRM1ZS3DM8Ip/J/shNBrVzjn+spxSNxRldy8vbO7fvvGRnP3+1sbuKzIzWCHECNjnN4+g+0f
# DATA nmTtcTcbphPfasj/Kx30+90ZpCdcmCVhZz4Vf240kqImNA8qF3TAmnmYD7GN4pfgl7UJeRfytxThl53DVuYJ7Qh/xmNXCzkmtvYR
# DATA X+B9Tjh1T0AsfSrhwY731PTDl2FtaVtcTtLr4d1IaHV1gkf5mkw70z4uvkbV/uv6Nth10Qr5Qd3KfEMyZYS7eDTc1Ue2Q8TGfmbJ
# DATA l1jDsZbhg7lNZbMFz69jgueTOCYNXTN/ITH6M4TrKax7FvufwchZFTvstlgXc744lTXAjOp6NkOnPLHyIraHXiIgnLjYMn2OHjsa
# DATA iwIztKIowrt5c7X7W1ybCHDFdUXgX4pWTJeDXympB2/+GJjvghTvUf25O431hPhN7PCfuIEUrnJMWq6NZarjp5DRNZQDR3i912Br
# DATA eCWxbaONPVLm2fRX3tcvjQmxYRewMk9F5G7LB5ng7RBdPbh4tGvuYrG7UEpkg8KCW8zoGenE2DsL2vK3fEGNLS3de3qn6f3M63eK
# DATA +r02qeq/1ybVNf1jFV5ce611sO88UX8vs5+c/liczTCqx1SYzzAw4lFysfPhCbH/R+wY8VPEQ1GuAAZP/ZMgQmKvYAFQEDbDskMn
# DATA zrWnRD1Zxugdbf6v+36jJEuw56ZYnIQG3UwvOqATnaD031CZLWtkmDKmLM4QhQ5edWVnUdG+8IRHhd2SXYul5M+Ke1bvGM+r6FaY
# DATA KF+smVZ8soQrKF0NiUI/g6COwpsQC4iXFM2YL77ttsnoj9cmu/zH1cnfiYP+PRXbTN1CJdcDANfJeEJ7diScVYVl+QHTftRXPNir
# DATA 4CnW5fjX4PMmpjWAVTYd9yCR3CPdATv6Gk8Ubc8gR7DYRU4dzgPQnT+l40EdH7SvxP5qMKmrVTvAJ4QSKlxh0330lbFzK+URg7Q7
# DATA 8UEAYW5wPu5LmpGYwyA6EhqSxF+etxMBk1AEp36X+5Brc3riFUbK/BGdd/CWrfDIjVuxwytH7OSscKCSVZKHsl9UJfCVdi8b9Iwc
# DATA BgCVYsT2vuIaswtfRgBY55mgrzmAhpy6RFj6wrZsT7m2tp3U9y5xxwzXBZnhkhmscF26VwrDLy2/9SD6SGdfLb5IMPETIQYQ7ghp
# DATA YkYAjosNpPwZvJsR9nQQF0m55ue7f5xUdQb/VvIGPOZzeMoCiL/YYyxumIQThEgQ9Tqg+7QzKtqScv3RdEGGpu/iF90S88RaUBte
# DATA lIW6cI4ErgUEVJ87bjZOOnxTHURrhkEe3Cnrpp8emJt+/jk/a5p1vf9Ycy+GmiukDgdVx7il00S5Dumz79AL/cftDDyh67gpYYjL
# DATA Y1E62lzFvDKxOfIPiX1CpTamN7mFc+RpX9leT1s9kMDbCZo9rLxx4rTPH0HXRUxmjv8qN3LbNTwmuc/pMXghZHJFNfILBAhM3n4R
# DATA JzZL0OZHF8Ew/wvuXLG4K8AyEbrdu1hzQCnqLLhrtZgou54/Ji9bxlBjT+MpLHP6rPGu0voJNhA641mCSUx6D3Jw2y53vpuZdyQ7
# DATA zrb7juCrWrmAdzoCJZODveBCoBLnW/Bm00msE7E7Zl42x0aE1fa/oQuOCGA+8B3aS5MY51MOAAoTPsPmsyYGcjWZPalArpIEuyCz
# DATA ulDovYs0xv84MGM9Ax+O39AbQn3PxU+RzeBH7bHMzb3hAHxpxsSYFkEkhVuey8ySYFUpI3fvG/AkJavPH7QZRNPpEDqalUjMpg9A
# DATA 5SMEmaHPQgmyQAe+yQ4HQaZzsM4AkQg0KlcycfloMOjIcKduT7WstuvxfpFwFRLifKGj/6uGjRbTDIeNinG7RfTQzfCmuP+ghykb
# DATA e61BftIfhZffNuZzer/fHZ+q48a4U43OBmhiSg86vTZdl3Gn63a+Qbzo53WqJ+7QRGh7odB15remKkqEL2SLS1xP27rLfrQDLpUj
# DATA mqx7JGpb5PiPics2omHwnproB6nz8OZhNGYnly0urdFE/1RLud+RGK4g/ypbR5bCJOVf6hhsjjkLqAqCUr6Uw6ybtfJMclbXF2Y6
# DATA Xnrgsq8na0uBpVHr1j0g3GHnUDuEwh7u3884jyQQNhvupQu+G+j0zDOvTUzkGv3U0WvyzXJxr1S8GUeY6dgyqehEl7m2L6x2OSkt
# DATA VcrJpaS0llRF8YPn5WCi6S6lZAdXzozh9MM2gyGk4ulSMYPRjinKTybwNFpwXZUcbOdR65gQSaWN2tACd66nnnCrMJTRo4mTWUH1
# DATA egikLI0FXTXUMHsdFwoRU9MS3T5LW5ehrTI0US3dDx6X36AXb9Rbp+2rax+0hqdX1+AhnRPHHiiTmR2FPKpB8o29qGJhrQYv/fUf
# DATA DxiIuGQad7Phmud26r9SenxyOKx1+iaP1CJ7delfIa3JsdEUAHXjzanFKf1pM1BCqWj4BBvzkTCQuLQYutuhC9uC5zNzbjzOtA8a
# DATA /VEdDPsPz7yfVVbqh7aDmuXeFrq6GQ83dnqbBNRo0MTm9qpBBwuKRp3PESPugGN5tjuYMtR21HWDLr5dxNZp/h3B+BgqBG+KjaQk
# DATA 5nJlN1dkpKUofEX/utdidrFIH2Idq0R7Gy3pfQrPKZBonF46fZvYm8ZWqXnEmKED/2AdlDO7yCTKNmnl6KDnn4C5D2nAkpKJnZbf
# DATA cjxZQAd5o1R2kk43LTja8KR127UzdTRNPu/ievr76qg26B9a4rY6IEgiRuy1PhKgjFwklHu6A7w2Iuie6Hk2hlzdk8g7ewrjkA1y
# DATA JAzfF3AM49f/sGroVWbJz1hlbVFuIvAKd1CFcS9yufAeyqYw3w/QH7sS1+229AWYpToFExOrqEulWjAx3HzQ6fXwPjpKUsLazbQ6
# DATA jF0O+DlOroJBSpzXXgy/QfVsf57R6jfzxcXaa+zHwkPBwnh4rKbAju03hdDKpeLYXts9RD0tqyNQhgHqCmOGBw07ve7MPtFzE/rA
# DATA Y7eP+EloxaMv1yMO63MRTOFXyxEqujglTd8y3D8/ympOyjliXzbm107GRMui2UZP8G4kI55kBfRdbY0HLVfkwrfifrkiLdlSBIy1
# DATA xu4INWXHyZ048LjXkbq9LfvuoZH2TNlISFOiKENFiHvUEU9g5i2pT5jnQgV1d1Y2mTTgLBcJqy5dn4RC6RzxFXORa6wDzsReiC69
# DATA vlDvu7SN7TXoD48pUYmhrxprYS6oy3RS1213Ioq6elkO3d79LXKh7cEhnxWDVnYCBNSriJu8UsqR+TkTUwqHUQmkkFCYSh10FM6I
# DATA IyAoT8il8hHIfWyEcAXEUjioSiDZhMKa+z3XO4Fi9r+gL5IsVRT1yjPk0YX2NJhlUZF/A5wu1YLv86qevy5jCYOkhq0OrMhd/uy7
# DATA /FXCUhbXVxdPxvbRVtnsMWvbf2dH43rc1fUR1eMpgIoVcU6iyyX1linFczdQEMb2BbD2MvLvWDQCk56uirmoiZmkpt7GxC5HFv/s
# DATA VyO4WKautgUjU7WbVF00JUHoPHHwri8G71uIKd9SYZNxq2kUtUA84Bm24BtAJUg9B44LoS9w5wIsj6ifhcYL6nZLnntP4OUwE1Yf
# DATA 3XOCGNbnv8BINpVM3mDM8hsLhclc+AixFaEpeI4l9QthktpX6ZTc5Zv00yQURoRpYFBvFSnHSe34umCcw3l1cJZkrWG3QzKW8OKc
# DATA z+is1baa6xPa4wB0+NZIEBw70HjnNINapygd5yetdv+BizdbC2EWXL/Rxf9Ir9HFGT6jus//KV1G56A5PQBxGjWL4PmMLsY8Rl1Y
# DATA UhuaRFxI3d1QUwHCblv1COyuC28Qc9OqB9ANRq2wN5L4JPd7oIN1/QwPMdJwrAWqotsf015xj3j5w/YTZsCE4o0HtQepxE4rVq4D
# DATA FZeimTLGo0hA7u+0n6AVVP21k6vtl/zsYlShx/fCSC/C0CMX3a7AEEkMZfkuTgF4UAei6xQbPMUzJEQSsovaj01h00Cs1b8kcIQc
# DATA 73gIKgZYDCDmWgZ4KK4bUhTViUnnawsTpxg+ZQoQhBsB+MQdgC/71aPwEI54F/WEIA49tYSHJ2Ip7EaDCz8VS/Tmfyxaxvtcyey0
# DATA IqO0BVvBLcVkZdNXP/FzDKNJe0Zdop2nMJpeKH/IlNwhnke5cuKbwtKuE/gX542D8+9zePp7FT/3NctgHpAmPTJIuU7SD99juNfO
# DATA Hla0JJjR1WBLI1TPhM2JZcN5Pbl2CXPg0H+mOIYb2Chy+X76/GcqB+ynPFZ44KavJRccvLyJoOSo3Bl1t5eVRKWjqCdhygzJUIeT
# DATA gCVP+UZlqX91aWlSOHAPtQP6pEyihOLtTYkN6l1J2JuiETjglyN+xNGcGhWVnqo41YQd8UJLru0b0JLtNKHIdLZrypG4nkiDk2mu
# DATA FLYk2lTnkgGk43PJygRK+Okg7jacVBkzeZ5y4Ipda5AXpXUTUDdMwbqkqMcc+fC+VMfPyV9MCk60WIE3pZHlNzRLBu0Mpfk8QV6T
# DATA YHqvM6WVMhp5a4jGRsqZymju1KjVFs5+LdmgBGIoLEC1nEDfyROs2xZI6wECdtBHRKIgj+5RLQ6zHspbs7zb7b0Ql0MFQfvPonH5
# DATA 2pYvqyrE/3JQIoT6n98/X8tSfzb/pLjXvxViLOm/NugfoDYnbbqT+MreYfFm3X1nMQI0iik9vDfyQIQsscWGKSCLBsMYuMNik1a7
# DATA k5P2W7Kw7S3bpmYogmmvpF0kZhvNXt8XxK8XrJiuyB2CyJOzrxC0yd9zA73QzYPmSfxRMa5ImeCI/5cwQzhBnHpe6BIqJvNPHvkO
# DATA pLYXBgWn4o9NYvsiefkX2upCXW3iXirJDzkB+sP3GbTaNRbOf31SkybQwmcQnKIWQSnpmAN1B6QH6WJa4MtvZb1PaOYYVulpYZKv
# DATA QompWjXHXAECKj7Y19fc8kDk0jnnhQ+DJp+ZPrRVxf8wbq2SmozFZGBNoZ9pnLivY7LkxxYQNQeulH1D3/Rk5c4UEzSvAzb7JLFM
# DATA gLOnOGJKYVyNOCTvfLmcZbwFcBlqK+rXNjpu3KakDEHhYO2mMeWEaet6IJ/b0MaodH5I+/nnVuCMJIDwrKFkm3R6zF9ovr3x/cg2
# DATA +J/xDz9hUzPmtuVPghppt+NYBs4JKui0JbAAthhkce1ADhTKZP9k5qF1xVY8mADPTVkwbx1XgHqine6MMshuyfz3XrrZBiHMbdjR
# DATA v+uwZbiNfZL6R8OWhRSwtz+Zkv267p7xqNl3tvpDDrsZwB8GgInc37fubBNE9Ar8L3X9XKkBOQmhC70c9tmpdpaKH4niyOq4SFVc
# DATA cANGGElT7YkYBSixxc0/6fwUUPYLnYKWv4mgoxT7m3hI7GG81FyQhoXg6cKMUk/pYHFY+zDGoK5i3jCiFqP3If48Lx3ON5Pl2RNX
# DATA d5lfOQ7yRf4Yrh/GpBiYbSocWynGThneKyA3fByIy6UpDqDlFwXe8nhxBMQw7F2sxjRUw8Bd6UWRKqM4aN8QTuV/lP/vi8KO6kwt
# DATA roAb5txme+wX6GGgrwl/9ezXlUQw1qJmTwfe6RuADhTfZdrortNWEf6eUbn62rOyYH+VqPU58fosF3Dtul51ypvHVk1LV4X6mt8V
# DATA 9okgAF32OB3rzy27UEAqSoxnTD7TlfoLbMaZgKYX2P7xw59hvqdSuvFbmSKrOoaIYX8EghD7LcImq6sm9uAHByzDH3zlaklmpGDI
# DATA C6kwKW57zxJGiEeiMo7CilQtFljKMftNiGcd2SxRcMyZkct7dPdds8JjGimyPnSSaaAdwYypoOR+9IM2YlOkdTRn6YUgVY3v4I9o
# DATA R4+YycY7vX+BAar7O1w4NSB2y5B1rhgvDd0fdTqrFRdJCBqOGa7o+lZqXnDuzy9dgkeV5NIl3cIkTKlecbajg6AFtUvQ10GX/PxP
# DATA 4AhhkQP/aiK9uaJqbqRUVRbvhvu4s0rqibr9zPMHnHCc0ffyGmOXnWQPS6sr5QWdFIHkrhhen1cDSHzrzs7ud7c3dppb6zs7793Z
# DATA vkmWf/6QFz1hFb67s7FNQRTWaalf3nzTfeW34oELHlnnbH1xUf2on6tuTP7GcO/2Qf3K2urKYnHr39m+c3u3uXH7ZvPmnXfWNzF8
# DATA Pz0ZjQY5tI2kZlYk3Vq/vXHLFNNv/CZ37r7Z3Lr75q3NG6awI2GNh9285KyqWXncWnvX6qhlvfXe5k3o2fqbtzagdxvfWb97C5cG
# DATA xI9xFg7knY3d7c0bZq5b7dMOOZmoF7hi0ZVdWSsHrb238eZbd+68LQTRfGtj/SY1G6ULsdTDRsXIRSFmLUK7W5QJLpSeB63RKBv2
# DATA KADvBzjxw6xG8NQZ7vwyRc01apdeSV2BTuWNlOoV6gXeRtbe8diodA+rjA9MeUns16wnAYNRjR11W8d5g5qcktiW2r/cIIBVaCFk
# DATA V5fplc0csIowA0KAQF7AE0wRnweZ8szjH0pbllduACQlRlLwr36uJPz9cnpveK+HuK8vX8jfjwBLtcHjOrr3SJooMYqaE1ayS9mQ
# DATA 7AjUjn/wHaOIdM6dzqB1hjfaMDi8hqjh33irlWdX12oHV9fklk1Ni8KD4kgjx4M6khVO2qaT9v2yC58j7/beF4FBPLRaN7LhaCs7
# DATA xZ3zwwejrfEB8O23BaoeemK9xp/wBn/5SLrsDvsurjt7wTqXDiXzopLsng34z2BV7In9DE1+4gBJ4MUq9+IjyizAJkGDLPcIoWQQ
# DATA MvYj8jT+8bOnZKxmuy1BOD2NJzwVyjx6WQs2jXOmt8m9nulQIz0XRFeg6ZeBhnc2bn1nZ3dj/Vbzrd3drR2qCUv62tra6gI1tX7j
# DATA HWhvffcteJou3m8NF7udg0WtyS62Dk+z6oPsYNjvj9KF29/dvP295u11qPPW+g7VoQvJIdnUc7r8bB6MQe2X2+8ryyvXgbphf1n7
# DATA idQ3vMcB3a1dciNcEUQNF7GaHcI/wzRNF4CG9pLqThLp3XDcW6TWann/8P1k/zreGTL8CT4Ajth45ZUSnO/JIuoRi71stDjudR7q
# DATA TfoSXwEdJel/y5FBvPzKK1Lx5eSDBI6mQVLd+BHMDH1lr7aPb195JbU+RJ0/TarV2R0UW/cC/P/sYXaYLIo7F4ll5CNZy08SKp9U
# DATA jxEWNDvtg2JxdHQ9XYCp2LdnEVemSWnFSz4QjbbKDUue8zP6qDlLihwctHL4r0cO+HjYTw0kDiJkMCKO1A0+K89Dl+vgq2r65XeA
# DATA /lFSL4KsRFYNujyJ88xPyQEEPT4eoZ4e85HG/VBdWtYcVEGiSfun72Pz5MKw1H/1ypVKQl1xU6mfZqMWQt/BiFU9dnVQ44P9AAfa
# DATA sNRH0y9wu4yhh0kzVpXRLQJxi18CRZMUcCzE02AX0Z4TSysr8w5aDAp4u/bIGz88mDEDhyfwyRINXl1yPmh1RkwCJIqVVBRs5zTr
# DATA j0eNlSXpGB6Hdgynk1Gb0DVAzniH8I7YNgbHQrvVBRXVMkpTI9oFEw9YMVOrBthWbUFEe9/IukfoU9ylcvShGDcs+GCsqHvviaWj
# DATA wEuhAmB1/CY90Zg9cGp1jlAByabkKSREESiZL6IvweEJNFAbwOmmbfumlWAnYVeXkm87ZTwPpW83kuXV5aVXV+beSrarUniOMWXt
# DATA VA16mI7zpawqaJuxemN8X8SEn7WORCBUucer+L83N+DwSW5sbO9ufmfzxvruBj2tXXqD/gVNIXiXVtQnSfLccdYPPxMM+DfhcILB
# DATA iKXOuiRU11gPB8r6gecgHAQ1cWrK825ta+OdJg67OeqD0rBNf5ewE6BYlMu1duc4y9UUUK9JLMaacJ6jT4OA+zTlJZxq5DyATN6a
# DATA zrLTQk1Qx0hUTj7g9t7d2N78zveb37uy9BqwepgyIPIbb4E+5NQELaVzOj61MpBj3d1bOxJFhH/eX26uSIBMqw00h0SMzKAGp1Z/
# DATA hC6/JTxfhD8wdznBG2RmEMgGg+Lf1o25IVYia6M1ASvv1T2U1VHMQQfhMUQSUNMI4+uhL1K/Vyqlyyuv1pbg/y2nWrI37AxmoLSC
# DATA +B0PS7Xliu5W1e8yZhRv5SBbPijws8FOqGl9MGwNmtyjEtTgOwyQnxTTaGiFE9sEYW48LDJ+mDPGoTWugnxwkGVDIrODTq81BCro
# DATA D09FQNf0hseOItziz7iZQRiY9kN0KnYgAtEpA0PofqpyOtlov0AuVWYXlPPjo7Rc+DU1hDzDU6FbOkq/u7ELTBB34uJybRkVprdg
# DATA murJuZqtCT67oZe2nhx20c8KNSv4P0x8SepKuTxtJleWlpAZdshwzl0AJny/BEKsuuQo7y3vI42uLS1Nny0+TBi8yNEMtaYqOsed
# DATA HVE4bOVjE30wfe3DaGZ57rhjuicRbQYk0bybZYNSbcUEEbkFeUFd9mbnkZfV/JAg/v+QWODDX3FOYlRwMMBv98YW+UWh3F77IYix
# DATA BJAEjKnCnyyXJenLHyUhADLZT1Tal5Dj4rXI7zjrF4orJO5W+S5ISSJKhcC7yJKxBeUddP6Cb4qb1SXcXyIGNEeHA6J+8jcTeaPZ
# DATA 7fcH6EnGoYOVBAWbJt4M4fHrxBPOsuuNunmz1W4PszxnX5YUNY36bK0F+GpCd1lNtFX2D/tdE4mnBxRPWOMaIHRhR/+ODJalaak7
# DATA SyzSpHJEIaO4Wsl5rMpE+W0HzjDWBZiKifspiRJf+qfr185tlzOlyuAM/Vgipr1UVyowTiEQ31G6V4djwXnqiIfBPKCq4UyxDq11
# DATA yMbahG6XRFg8MgdJvWBqqC+aTroE+4fqs2yYo5TzD9Hjc/nA5DqqpHj4yQNyirU7oMJTWTK4QMu6Dh8/c36Ijd/aIqjo36TcqSEL
# DATA AC05tcofj1tk7D4CBVbdx7+Cb/DoMQy8nJyfK8V1bWX5ejLRThNQHHcl1/mHS8kPzu2OTOB7b5Tq7DRbfuOVWENoRmApnTc2zY9W
# DATA 0uwt7/gNhKRhBBHYN9eWpiRQIe1K4mGfavPdo4QyozzBBIZOFiGJmv1EJGzeFuqctbZEazw66Q87ozNr/kmk1b1aW1vla5+j1Myu
# DATA 3hSppbHouRji2jAlwOQtWASjdtq1JZ9i7FK07QqKiHxDhumcTBm2iWJtbe36AizQwoyvxz7ntE/zYMZb+O1zQ5MTarLPtz/JPyQ/
# DATA WLxXe5B1u1XChmLLFyhb3W7WO84WXZzuV1RP+QYdGPO5az+RHjjb82yQkW15EXZLp2cV6OStAwyBYMUNemq9HKHgRo6Nr4yHnaSx
# DATA trTGL2V/6AEsWnS/unQtUbcl55pkJq8Msx+NM7Q3DDu0L3Dmzd5gyEPPxHfZEMrlxKWT85Dx0JwCr9NHWZ6QnlBbkX9XZWWgyDAj
# DATA b9wTYLcgu76f6WHPIBnY0x7JnPsdKKAJf/GxF7YKHjmroWVX6zb9t2o28VqhoPZg2LkPr926M6YH125l5nwg2S2O8+EiTN8wY5Fi
# DATA 8WR02uX3sO59CuYxVTIUKZuEfw90lCzCf2pWhXa7eQJaDkzq96o3WHOuoh28eoevw0ACyXudo6Ok1X3QOsuDWtuI4zjMhtWtfrdz
# DATA eIYGyM7hSAKMqg9Osl71cNjPc3niNKPp+Af/kCw+xAlAJ/5Fe58ddjuIIQIKWfOg3z5j68WS2SrHw8Fhk80JrMLBPljKvfeoVEx7
# DATA j9I1/QVbZ5oAR10kAS6+HWEU9+7VSm+8ZLEUOpraWe8Mwy+vx3ewt9/xP4u862XD4n5dWOBLz82td682b2/svndn+20803QXm53B
# DATA /avNDO9W89QufOPO7e9sfhcvlunbaRuok5xO04Nhp82ofFmP2BE0sQYvRDC2nmL2dRKk7Saa/QFlvzq3Xf962QhdYmrcdu0Ytgqs
# DATA ONkyVUNprzVKJ9KUBv45d/3psGxVRgNVlrGCm/GKxiv6gPI7tS/3MWUV9r9dUf66dtjFHJ6lMhTL0dMGXFZv2S+yALpVFQpw5Fhw
# DATA 2Ny6f7XOydU4zEHdJT3lLMmUulqSuEj+Ae1tzY5nngso9CBCJuiAKh2xYmbRuM0REOrlXlh33wOs6g+Ut6iqz+ZXmyIiyWdLsdJI
# DATA eEKCnLdJfpAjmlPeJk+NcGRALe3/Tal71dRFWo4UfYjSZavLI3DfUf5nehf7pDe+2e6iNnnz4JfTWMMy34GH7cxtVuFtxm3jX39C
# DATA 63oKgRHnIE5gLDJ7X47V0tGf0ZlR0UKUMtuZJZWjSgpcTtIm2hRCIuRsVbOLRUMdZI89pWQgPONV2T9PZ6uvtj2rIKL9iQ7RLcLs
# DATA i6XH0OkNi9Jj4K75JnyQZyO5OV8VUiDK8v2XySWNWGyR0yxPvt2Gpw15mhDPs2U0QiSjgrAT8ZN/QlYpvIl//hMBoCKIqlkutKBK
# DATA ttCj1Mf61Xy9XJA9W1WMugharbI/JOmQlh+kKuCwR13LUjpNS9DUpPgrqZxIKX9r4ocMRXvunUYXOZHkkjFMomuC+Nypi5JIfpYf
# DATA jkKgZXkcHCER100uWeinaT5AmcwpSj1MZK5yWkjpwI0WPVm8gF6gj3vEvu9RoNu9Wu3yvZrS54T1kp8U2ZRGQ4WBj1xyKY1ZkEPX
# DATA LOmO8s0qT9tevINkJSQDkh596F1OeeL8xMPaF10hAtkZj4KtpPurhAGLrEN3Mms2cQtguGPAueOG9WDLhkLI+YQgh1Q/cgv2kJZd
# DATA 3sQclzvKpuIcguo5LOJSWEsds0W1jx80pzcQ7klVHvGwRkT2uvFvJ0uRzMF+H0zFoHfQQHxmL7DXf2/6UxiDp47TmGzE07NnJhZ9
# DATA dfGCbbmiW55SzZ5Rq6Y/1LAFRZDsiK7XaQpZGkYanTN1LjhKgKpidIDg+zGZmiA81LDqyRK6ilgDhSeTBccpOiLUiyO1+s6MYz30
# DATA ktQ7FoMJIsLUQoRu4x+LUhRLUpjsGcjqEV0A0O0RGUdBivqI75oIMpAQXNRJHmNZYe6bPXNO43Sqji0UnTmx1QsHXfG0wUCLLlvh
# DATA q9MVLe2+hEeIM13xeqUCIUSkPWK6VvBbKD7W2J/XOS30qKetsayt03HTAUVnrBjXvfTcHIniiUyOw32osmNil27n+GSkVIOKHFdN
# DATA NG81JBienPfgOTnwYb1F7AEGZrCLHAE+qMLZ6FAc6xb5rQAryVRgB/rj0WA8KrWGx2MMGbADwQM/AglA4nA8+VEbjnumNgKcDWCU
# DATA WZPblVtGNPWqP8WlYPmK5arsXwBbze9y+Y2HA8wYPkM2M7sKb2U/cSVm3mioIunuosOJC5EnY6KVwnvyb/B7KjGOfDMftWGcNTQU
# DATA DkrlBb1ATAMl0rOPWhghjVJUkLjVIpVkMdGl4W8o7su+LubnlDHGI2z5WzQ08yHQP2viVh6OUUMTsXeTO0qRJ8OBpo74qERFwadS
# DATA 30Uekba6DDwpx045alGKSISU/vEnfIf/7Ml1NTKW+pz8mUaVfdAattk+JD1WXzfv1IaHBaULcMtvXPbbXtoZkHPvD+m/ZJeg4hQL
# DATA eNJ/YA9Hefbp9vboL5oI/gs5H7+kNClj5f3Xzu6Lk6X1kHKfQfNjBCLMxSFQ/3JwJLjRQvOcPXlFxCKD4KYsg4DXceu2US9tg9/t
# DATA 0TD2fSIuzi5bq/9NFfMhLV/BlFa6vRdX7H6f0Nn8Y/LQ+EeU7Z5/FB2YshTMScpFHSqg1LATMO1TumGtufanKPOGGbZgZl5j0rBo
# DATA mg1urKKFY2gdIp9uQl0ewEpaPKPb61XKo/rh858R6u+PfQNHL2NrH2mLtZCX6I81VowC9llyk44zq8/zbdpEfOwriXjz0TTANuTj
# DATA MbXgvXA/VtFBrIXya3p+XtuhW6eauPtNJogGVlq5VkEBdakchCb5EfP2RyQ0OfgebPnhiNutJKurqIjbTMzK5aXo/Qf33yjda18u
# DATA 36vZ/0BrwmFkwGF+CW4LM9y4Gdzoee0YiGaA0hL6dslcFa1ylfJJs+3QX15Zpw28isuSlWuX0ZdJgUmt1FZXa8uXjXHekl1i55J4
# DATA /zuM1K5iHS3OcEXoYYvg4OoId2DO1m6ykheTr3RfVwp25PXk9vqu0Nxvkc7RJEDeWywBwC8lkpHQNYU8I509AmHnARwrVZXfiXl0
# DATA 70iGEN+3xcNRFRNpL7A2fq6GAA+fuIaQJxq+/EKbThzEokhTU4zVui6ec/qwNBtIZGr8s5tH9uptvN+eIAY9WbXQTTW3QKfECk0f
# DATA iN75xI7q6Nc7vRx9RVPO+QBHtA3loMFXXMt+QbaTossjuWue4+LoJl8czbgu2iDtDynCvfGZfVmka/r3TGHRzakXQhfJwCI/XqAZ
# DATA tUzUTAGN/X/5QmmKJFN4JeBc8bC/6hOK03uMW5eKP8UTW8NxvACw8vXEad5iDPruQaW9YKB6xCdUCrCfUQ6n2OT+jGc1oykRQAuM
# DATA EsKLFFHMQSwfj/o4e3zG9o+O0oKLZmKFKPF9SZ4icIT21CxALQptJG74McohGN74Yxtz/jNycotEKnowQjFwYQlxcTJLV5JL05Nv
# DATA 7e2XrVgfGjMeDjjAeqh5zecSIK4NPkZ3NBo2YrGI13uBfmiv5Ehzykxww85yEHEZ12YEHbhaSd7OztiJHGMJyPfHcW80k9hLY3Gy
# DATA 4SfRqbuUcZPuDUzGXwyrCIy10a1/BkT2KV0z6Jm8nhQjncd3FCO76jSZPOetnONUvpE+pjbgfW9Uks+h0J6sw/6pT4fD4wtm717y
# DATA +c/RYZbDeM7IGAJdDKgo7pPCLOUI2NtJKQY0qq/SNdKaDjFJdbRLI11dWlria/eHZw2NvEQxfuzlTqV9qIsCnDbvMTniwxeW6Qu0
# DATA F4D1NwkBQfnbc0Cwfso7gR6S8y0FYKbaGTu133Hza2ur6mmnd9Af99ry4hq/uWRX8b39dSxj3OW/c+R1xbBZu0t2/GI8NBPp97FQ
# DATA hoTQGe7rhpbZoZjO9x3n/ZKb9ZUhfeh6yOnuS40Znfs1eRNRjDrnfrB8kMnqjmkhPLfkOY8G/yofs07MHqqzGH/OoUb9sb+poRQC
# DATA Lrl99mJf9S2Btf0iK1bYpUikosnO9BmlT3vCVpU/S3dN1zRazR7FocQSNUkMlL9/Izs3zIqDGZ34E5zSaTXqdi+xKc9/nqxvbVac
# DATA 9XmK6BiMavoo+d6wdWaAG76SRE4SlEKwDRY06fRdGEVXKMgCN2cIjeikJn+BpVprenQ2pr34iQ56jvQ/3FrXlqb21nQWCs7TsYKY
# DATA hzkJjQm+kPD0yDjVgoW4MjuG6S88+bXk2T/7yZYc3zGJ60BK1duxZmX7cs/KSJpvHxFY5V6hr2KmNVD6mus339m87eK+zMfvTP6W
# DATA iIBvwLEDnAcP77oYb7sYOKfbPz5mm8S55ZuM9gmGUEadZqCwb89Bh3hYRTdwLLS6RPAv+IiKwqMrqfhYo12wr1KdAw8boodUOu51
# DATA UTvMR/3BIGuTdYU/j6lH+a8AganQRVnlVxBEyrYNJTwJmhl3O6cdcZju9aW/52neP8KeLS+tXbvy6lXo0Elr2DYPJpPJfAjRoF8o
# DATA ZyceukiBDZEFs959xp4nxG2zpIsJxsreT8v7UfsuhXM29px4NwksqpMkGa92v98dn2LGAEHfrHIANLvWozO9AeVkVP+8vgirvAij
# DATA WJQHBS23MwzAy5v9XsMGjWwfiCd6r03geJRWXrLQnsAGHZ2cpRMHT5LBQGdXmkS7wa8PTzIQLc/TEVAYoi+nN965Wd15a+PWLTKC
# DATA j4fdpHqU71B0R31xEf3+uyiU49QtL3IblHOD7gRgTsjXfYkMfnKDTESdMxTmaNghlOerLIEOR81BNuz027wXchsYM+QpASolYiwN
# DATA MOCPsQtTzUCsOyjEIkEIqDhpaQC4+vJrNRT5X5DI2LPj5JTiOxrpleWV0wNuTUH8wRzv/h0O8+7uDVxHQ1+qhyZqw0J/nfK5eRZw
# DATA cNzs5Gh0P0uqd5NXXjl3cPQmSbXtPLz55iRYzNVZa7myNCk7EXp5wVzzjpGNU3+ttlJbqba6g04v+xsGAqi3sqW11pWlldXsWvuw
# DATA fXh0tZVlr65dWVs5bK1ey5azK8BPXjtota9du5a9erBydPDaa4crqysHV1tXVw9WlvGqbN59WzSxchtj1ac7Jbn8gW2Hf/EvjqTF
# DATA qxWG8OKnwMtPs1OgmeqAIor4XQZbcqQvkTBIh/uFv72uyT8Up+MXh91CB8arr77Kr5C74V9LhQMqJhMDLVw97BLQbTWfoz8DPGz+
# DATA NCqxEMgtFgilYEodFkdMUW2QKPOjfx2Le6jme5679nsW4IohFItrUoytimL3XwTOZ5GqDSVSoGNU8Bohha8tVTA0dlKI6KxkQ1tx
# DATA 4Mtxdn79QsQnjfcWUxvooZbvGNLNkb+esqyYRvF+8z0b4Thw1t+P84JwjULqZamlcX7pEtfdU3IM0V5h2EA9FjMQOQKncHq7vuL6
# DATA KBkecQ4h531s38VEjmCFUfpYjm7buIDwYgf99N1P2gwh16Vx7pEeZXiJ/bIc/2Y82PdFFVIkcsDL5RoizJWGjdeVr1T2sDMqDWv9
# DATA 999Yqi+Xy7VDuhMvlb0S8KqIfzlc5sosLrO8EhEsVlzBQk4I5D24xTF3lJdbVzEci0Eabq2Fu4nnkPaQnXDZHlkv2Cv8tmBX8Nv6
# DATA Sm15ufaaHI2BFPHdOzc33rz7XRzY6bg76uC9OsKELKFUIZSXXsMAdOwtsI86GxXVn4vj9mCaWBGXgoM9cgO7yhliCHePXBip/4v6
# DATA FYLxVWRGqjip9UX8r3kmPpmL/K99G2F9XCXyOrcaooxfXjN+FjAdIHnOgVom60liZw5Tf+Ja8wcxbxz/ZTkxY5oShkhRSxhZdbbJ
# DATA 7+1b7iCUnsPaxZGkwU4h2pJz60R2YFIjxVPrxWVYkaUbjhytLTFGs5cxVqYQBwgPiiyikchpJQnqgPKaO5X6x4v5eICrQ0j6sS6H
# DATA nBvvoxZxHpT0FeuGsL2C2of9YaZTNMSq4zq6pfbjog0ZQ3ENY3S0Hxi7fOspnQUM22O9L4dakKLbfQXuEoyMoPiKl2TUzXGvFh3w
# DATA FphREeeit/Xl2uoyMC/DumL0uTBN7I6BrU6jNMYkYs9qw4cYVoD81dqL4ndHhYgjTWd9Lzh3F2119ha5YIMPHjxQDcbwFbCP+5GY
# DATA CN/IGglEi9JBhOqKIV59GDHNS+0WX5RxT/4cWbJMX2fnyQoSZYVkGcmpjjKkl0oLf/lN+6myKPNRJE8WT6LIcILQWbf5iN8wGVN0
# DATA QRuHJ5p1hG+XJfvJwzOei4dnYXc5/1Y9UZclaf9BL2tbPSV3CrVY5TmNgeJYYEvNd4fdPEwxNBUA/0JqoZ009Nz58haFHYvLg/uG
# DATA xx4I99M2r9PALgKk3EWIXabDMfxZw/+slcplLyIrmsxcbb6pWlg5InU447UBbhvuTQZfdynw2gZbv50LsTIX2eQLMa+Uc00244Kn
# DATA HhsuFnsLSm1LISIBxxnOPT/5Anb6bYxzFauux8qFn3dhefH7sbuYWK4OO8mczuphpztCFJ6SiROR6mRuQS0mRyDOEqdDxL34t+/t
# DATA Np2MF/hje+PmJv9FaR7sRA34t8q/kJbJKUnCuM/dZBhQ7ubm9saNXfUrSGZRiWWjwIcmKw78cpLYuDmYFPgJKaNNOOJQj2t6eXrc
# DATA 5Hu5yrNbj/lp4R1rdE/YzuTSkpuUrR76f75I8j3Le/ZCCfjUPfEFXCx9RyudekpFUUbRGqKRlIewQSjxQUECLpWX2wd2mJqRa+7E
# DATA SwjnhQFifp6YipedZaJ9CZ3s3sERdW4T4GShOCRd5VqKxnd3Zm1P5ioq45OeQbOf1Li4JH8V1k0X5cQRTkCYa8zT+ZuNj/Yv2eX7
# DATA j+Ly/SV5bH4YDTClGC8iCJQAEx3fpbw4TwkK314bTp1eSVpHIzy2W91u/4Hv6ySd7XfbKMo/8FaXWyg7BooSNVe2M7bg7EAL9YW5
# DATA JztYG6jOYdAvIdbPg5lz+ez/0s53ME+C4znHLFoTR4o5irHkEcqZXQ7hjIYTIGuX9kqnvB3QcxFjOuXnTn88PLQf3MzQ45r2pfV0
# DATA +71UcgNTeIukqXyHPgc7gfxG1cyzMJ3TAjR1j/gPswTy25p93HvDfhcTIaYHnV5bFF66/u7nNZl36c/GO7fXb9zd2W1u37lDe5Hu
# DATA MrVCAr019+SkE3HjOKSUrgpMcnj1SlxVLT8K7o8wLDMycRXgtxSArMZpxwGrZwqfWCpw899K7mCAy+gkg/8bZrjf1c32oNvqgTwq
# DATA +oF88bR1lhxkCAOXtWvJxv2M0mZzxjxpkEpSlGzroNMlmAJJocXJcMjlg7Vb2Pt0iYBiICH8jPqy4zoYo+Bl6+Y1+lMTk0ZTeOsU
# DATA FfIxQiwKN+zUfMXknA1Dx5Ugyd1MfbgvdUlrNVUDmNeNghyQ9szT1X07oCGSwS+GmaE+tbeyr+iHBA0QL3Y3miy43Nne3NiZs72c
# DATA tqlyBuGmlz3teJh1YdvepzS0VNzsgJp61xz1eUOpJMt26m88v/yKnbw5V1062hxXYZ2mSnqFa4uOZuoBZdXLya9oheNI3ajLe+a+
# DATA pEpaN22I6l6reoQotOerKxiC6baGUdDSlvN4mY7h+ArsqYXaD9ci3MX0S9OtRUXM6AM+EGPvlP/7E/YKorCIYvwF18x/m7fvO3IJ
# DATA gsL9m0CssBZ0q3CjNVhvt+Wvm8M+hQFvDTv3QetHX5l950Tzzk+Tq5Jcb8O2vM0EfMY+aJTcVE/OKVlCa1AGVW2QDYn4cOrQybvz
# DATA EFpeB81AMg+3KE18yRNlEXY+YDQ6YSqcNS5KES4C9oYPHOkX/mMOG/plHTWR7KJqxMInVUMN3XzyAYhuxtA8mZ8T2J+gqSz+RvXC
# DATA 34D2eZgz5w4o1OLkxQWjToqhfGIaqGtZDsW3+C4zYJgF1sM6WRhRwxJDYhoxgWN+QstUHi0YGrvrePxbvy1YSzhrOdcOMZdYMnU/
# DATA /9L8nnkSFKvf63RKSMVWM347tVbv8CSSEg2d3J2UKMk8KZiefywp69jfkC7YXd9kuc0pXVChLM+pO3oJ2XmKvQTu9JGZ40VQACdL
# DATA u4xDuVQGiHRP1UOcga9BO7FZq5ZMvXHbQq1AZRx2W6wARjRNK9G7si/bVS3NodQ2onU5CKeihMl2CWISiF5hPURiGbWGx5zukP+y
# DATA 7S5W0dqQkTDSRTayL9K6zXeJyl03TVlfkK9Lg0e6F8USjmXbEJUbivrHpDTSSJwEw44uEiCN6HnlyuUZVgQlV+M5/XBU4pPcFR/1
# DATA SrshTSJZE4IfrQo9EMQL+jYHUUs/XGQqLbnJ94XyRe1yVEy7ACFpcGg2k5VAJ1C9elw2LNl7yxCj2qpczt29Aggqr7xLD51pyc36
# DATA zFWcZ0qLnJYjtKi9nchUlGJz8ZJXkTVZckbiGbCy7MRI3WmT4vrFE47VPgX85nwD9F6OHIwjnRaaQArC1H4vQl+EK2luxqep0NJC
# DATA oOIoGq0XYGUGxGr2SYRsy8WgWZaRLLIbKaM5Cc6qrf34Hp86b+jx9fxDOLYeq2xGKBpzEMlXBMTsTxQfCcL26UijDCciS8P/8fR5
# DATA XSsbLPdGYt97ldK4loFt2DcbtZNM8lkiFZEpUB8bdFEnf++lm21y95p6XUfpGfk5/lmma78BOwTtiZuOYa0VLZbHGWxoIDzsY0oy
# DATA Ut73ImxuyoGHxKR4ccPmc+7iRw+fgtLofapOIMeFQPVyBt/W7E0AqHAyrJEWHMg2ZKBzLqvrp3NmK/VE2ZoUT+Z1EY6IzltMQ3UZ
# DATA scXakRT21Mrtm4Z1Q2r9TBtW0xMHug3bAqEU9naOkJrtbAfpcLc13Owd9fGEQ/+Ymvy2QNaadFmVgRoqaSxLeGtUSTCpH+i/NuZa
# DATA f9RC4xp0hNJlSgnoXdMg2qtWmgdnI5qxJVw6bLKGjuIuZrE8TF5PlpdW1i5dWiG6oM/Ao6vJJfU8xgJwjGLjkp6YTJ8Yjp21czKP
# DATA 5a2jLKE4DjtBC9eoFfYcc+RhRwzYGWaDwMQDDwsniAYUzqcq6Ats5OoDnME0rEt6Hz3ujbv93vE382HVeNHH80FrmGeF35Zsy1Qo
# DATA 4ZQIcLpwXm3Q38l4TDZOs1ynneOhkslYjaKr/cORpUk15Uvo2JO1Tit6K+DqNGk5GyuaQFbRIo85GfjF8hL8T/r48ssvv4kTk3D2
# DATA C7a9dvvHnUOgMiIW1n6TB8MO4ax0eqM+EQ5FbWMc+X3sNHQjq0FjC460SYqXfdSqTXJIvLKRLC3o5IJqD/Zhl5fwr/7BDxtqeOwu
# DATA NPwgpZF2YI82/E1M+AAyLZ75MlNZF4PXzOOwL5cbybILmdji/K9sEaQmaqSDs83LN0JwK6/bE43bNawNWmrrAPTY8ShjVTWt1VJK
# DATA CdkKUuAZCrrbo43aC3c1oQgilgt+mLuRRqFOpRednJVkJZjoxwzdlOgJg0dC3OUpvdJE3IsxHGwn7I20z4lbGRLYfvS6RcVJlWmm
# DATA qAcWmwu4mt5ICUXXud1wtD512mKyMZzP0iU2nsam0VbcPOttVFGaypKz/LA1QA4ApNaOamPulMniRbGorSmchpF8t6eFeCOpScJ6
# DATA jxNJLyN4QPYkuFmml5YQJgFl1FyAECI5p2da9ZhPwJ60BlW0fDX+3J/SDzxuT8ajThdhz99vjvPWcaZWs3aE90ffdij0cnJ1rej4
# DATA tSBqYHccHXUOMeEP5sd6n5gsiFmnjH3rbWib70f1T3Uqy3FA+5V7FY6G6wh8+AUIUqU3hpqnsP8NIqb637eSjYeH3XFOhTEbLW6g
# DATA wTC7jzOdtMfsdaD2fs4YJyiJqgOE3YwWIhluscsVZ2XpLEgfHqTE3BnVqz6VGHXC76Ula0/ovOPLy8t8lbLUv7oUQTPnizsW7YtI
# DATA z2QA1qXj++2gi5kxrduiFuiIHbyhkWqV5OqVK6tXCxK6Cr+hVorztBau5AOYsdFw3MPVaBckquUZreHSZCX6ULycmZZqgy6ZCspK
# DATA e0dAHyelyOu8dpSf9Q5LqhxMYq+vkP80UgycYNpNYXAWk3os+7EiG4f3wt/sTmrBNw5Sy+5MThGohMpGQfWJ8j5Wxe00Cpi8RfSI
# DATA jePVOYL+Nuy3m1sb9DwbDv3nIv10TilgHK+kW3itRBjJw9IyxnWp4u93ul2reE0jKGoXN35OmqFMMoECQRF9QejgPgVo0FPkSRfT
# DATA uOLYSSwkpw36B7c+UBmS4Hjom6OkS/IyhkZNQ7XIxMNTpuzH1ut2p3Xc68NWP8wZnVAVhk/x5lq+unptrVxrZ5QnOR2PjqrXMPwB
# DATA u5KD+MgZPtPoF7ER/4va71iVe9DqjEoKB3vF4h/CKzFo40Z/3GXJ6qiDucFPWO5PSMazx2Dsjd4bJ9UITaOVN9fIbfzJOTGv0hut
# DATA HikdcOh0z2hjWWfPde3sYG0RYOoU6tpWSFXUl1Bb0oSOVqduBtxmix/ITlGuj+g7bI1SbG/40a5NrETch2hrs2nDgvge9JFq4mdb
# DATA AWXZr4I1ZFaT91qD/KRvbwqykkL/x72Gi5rOoPpcqFHAo2z0pZFnyvAvJ8TDZD0REAdFFqet90Ff5AMT0SMoETSLbpQNvZMxFf1o
# DATA DOIStHWYdQboPiPtHfZPMjIWqrHVkm2YO0J+eT/LBiwqR1a+2zqD/wIb7o8pnwKPhFEzycCMyPE2czWImmqgyna3v19h/04RwuYF
# DATA mVeby3TKAfjUnRFmoSE8xa/IMr9ttgWT0u9ZYruDiq0cp9q+ktse93okAwWXZ/+ucY01xDFlFC80P3/t3BMKoIpljqWcEWJ7/bgI
# DATA poQHYYyf+/6lqNhgrcJkDN3Xd4X4E/UWydPKCh89FDHauHW9ZNtyxXr/Yk4k2Lx3920Bi31BgcYKaSd6y+rN8aNpBv7UzEREJ9Ba
# DATA gOWMZudNKtqprpwBU4wV9pQtEqicppwfumZxVySf6q1kDL84+WKQLXCr4fb2o94EhbP6RwJ5/2SO6TN2nGASLSdfnKa2pJy0mKaz
# DATA zwIZzTVSYwuFaRu+JXDOaW5U5l57AGo6aVSoUIw7+QnxwaR1kCO362bHLcrbip72bmOGnOlAY9FqETEU8DCFP0lLE5ElryW3M0zO
# DATA mz8gXx7ill3K113z9a0pp76+l6eBsqRhXarFXhd6sf5rmLjCuZR/Gl1c607nOjtDIWrfV3RfJpiVlHmTcGU/nAF3HbfgqV1Exij0
# DATA pVL2yEtCQ8Pjbv+glF5Kyx7Foi0PJSwEA+/impUCZVZhizssC+etpN5otw8Xhrw8bSKnJg0gSN0/Js//kbwj/oDOEI/DeX0a2zRT
# DATA TIraqoGDhrXm5L/WCMUExxpqkYWRzLf2VYBl6C0c8G+mXPMxRTx+/vPnP1PXhDHHF6IxIgpylnYZsjcBNCBPFw8WS83CVO0cPYu0
# DATA T0GMx07h3nR167BpuvCf5c9UrpBkaTkqDzOF4jjMdFywZOSp0Yni3A+q0EOUVaJ1nD3DMh3qUrhxBELZghFG40qnP86xX9Zj4GRo
# DATA VjkLdhSJhigxlEzLtk8Cv4/biPndnK53XLgpaWz4l3QZHvHFpGu06xxn+cgry0g/kdIFyUKUaHF1bUIKBTY5faN7JyFhaiu+R9h4
# DATA jILH2TeBvX7JXqN48/2pMFYNmPlLxMALyB2dBK3JoGgqCroleKxFeLf4cNgi5J/I46rKFjNhnVCtGs8Ppyklwj0Y99pdBGWb2zXS
# DATA 7tVLs0l/EU0iPKWFM/rP3rQ8UZPyNScfYHH2qUo3+5izLVmnFLpwkC8BTqgr5z17RDjk2MxP6ZlaBguEEFH/qKHH6JRmMkoL9vlj
# DATA N/uB08E4gakdKqRk8WHYNfhXk0nUK8fi8dSp+te58kw5c/MrnbIBBk0Y7vBC+K8cRjYR6jRM/ZwEbEaXtRP+oVpJ9jiQ00gi6WB2
# DATA S8swja7KyaD/APW+fp5jgBKKVoetIV9L9LIHVmOsJFhOl8nW+KALIhiJPA9O+vAFpW6qq8NW7ywR2wtGHdQsiw630mHcVQv2GUVf
# DATA RFMnwrUFC5LqjTARnCuWC4RdTaJ0rA9SMq6GuFdTdFadLJv0p/jOo+0Cc71kfGVQ928gKKaWrFww/WQbxO9V8Ned5vbNO7dvfT/5
# DATA gH8pyV0/uH3nO3du3brznkuSoxjz1WZT80kvfalvRLFqsk3Lrsn2DrL5NkHTB+25JIeOwHLXA03yTwoPkgvzQbd/dsoRgdSmhPJN
# DATA 0WVPW8P3SfFPt1XDyf/z4a9JEFHZrY1PP+41Ja7BBrvXE2QVwT5R8aFG47NyDxY7zeochO6Vss6ya6c4VJ9iRxh3NTj+j7VG64z0
# DATA 0d3xtXIuI0kIH/hMi6k19L/jc5gml9GLCyGu8lqrzaAgvEHMJrKupjnnrFm3RSpk0heUnHeCJBPLARR+NVZToFMx6wv5VdHiA2U9
# DATA +xdyPcPVZrz5H7MLWhgKioX/B1AAgsf+VGk31umi6tnf91NAEcCBpBASL7o6ArDvpQnVDhiS3Q0FALG/H2sVjgM3RzGcVl+Tf97H
# DATA VsDh9I8xG9MTWt53cr7p51Y4M83nZbwLSezQL9RnSHJnc9RXZLaSAVf1Pnpy3QPppoMI10tpifEs8zW5RbG+jjNAFWkHi18iIl1b
# DATA J1stUcjgdEpCqS8pNd2HbPBREHaPwu8i1N0TYOB5Uu22AqQUcXX/IxT8FKUE+LhUobFUEuMvSXkOsHOU7QCDQwnvTkKIHhM5fcUJ
# DATA w1Wq8Ke18IMp06IBYdZ1UKd6Ko1yYqpHhqLZXxH3hAIVK4dj+T8pt8RXhN78cy/+gLxgocmwQUZTClvDTj5hsvRjGYA4w3aG2TGo
# DATA O6g/xAfNuxWbIF/bw3Z008HDhM3HKuI8GVCMFd01Cq/HrTWGFa0aZJD4xt+PxHIZOLJKBL9Pw7ZVB608f9Aftmujh4TmZuEHVRTU
# DATA T4XReSoyixVR5vAPBNlx475c5sY+P6GKqHeHxspxQrUDJkntWEEPLHSJvCGX9mU3oho5uvowq6+FhhQvFVuGlrhO77ghV2hlxw2V
# DATA GLNvW+F8ImRnAO3AToWMG/w7m7c2dnCGA2HXDNc6XCK3I3TpTtfU7pD5slZmwz1W9EdxnUAcIO+eEk06+cveU4p4p9fOHs44c57/
# DATA vIJc5yeJcUnXbIvQ92OMPE337SyGQsNEnoxYoBAXnRshUDPaxh3XbDh0pzatYM4Wz5hA0aBY21Jh1G2heaEX37s5pM9kHIdDhguu
# DATA 4qlMNFXI0J2e8CqaJhyxrgj6BvY6zPMjwhh95MhuhihImClot+wucmEyRzpO1VlOLbMw5qR2MN+wMlWp85wD8Pd9OWx274plonBC
# DATA cTr+zaUiPNLmnglB8vPMcMfk2e0NzmaH7xR4HREHOc5m9fg3fDwTzf9TBG22LoLMcTYXTUynCwvW1puY4APzEodPIMEnIrTCH/Mk
# DATA PrPTZQcbcS04OxcDQCY4mmui1KpE33v11RX3ZJm5h8OYLF7/6HaWBWaKGPcUQEI7ndWoRQDBOC6w3PPQe3xZmdJjbc611c2oCze5
# DATA NUQL4XWRZFdbhvsjW7D8s+JjydbyIVmnaGgJVXqikoI9exrKjOor3w5bfH2RL7UE2LR6aVHEaKRTCvBxZctoIrJnTytojdK2O671
# DATA 9NnnbNlnrelJ1CoXdhYFIZmP380hjzIor1C/UuKnCZ6ccZcQPfS0P+KP4FR+KiX/oONQnSQfoZj7G0vheCIazGPo22eUPAcHzjlT
# DATA RIUgTcTMkiiE6g4fxH5l3Yxa70BMUOADz39SM3m5iQ+g2VDLKVZyPpFhFK+ISy9EmEZ6YVMOAYLKriWH7SE5ix7T37V1SWG/RW+0
# DATA JQh2bKPZBBm82SxbNVFFb6qs96W0P8iGKszo8KSPdpGGgDQiUBvJwmgs7Asi/mjY6uWY1ZVwAlHGqYq4TXXsvxlFEJOvYyCByrDc
# DATA GpJYTS4jVQlYr9oQU4zATAhK+PcxYzAzc0sp10h+UuWtJKmaO0dn1gOHZSFWYPBQEOCD59J57tp4cKxSfCIsaWdUtfJDY3YWtKpb
# DATA jxSCdNXKQ4uXVZbXBH1QTKfeY+WKZftYDMWVR7fE040fqkoH7MkqeC2dj79U4+C3zmSMEKZQr6UBxTHrrlKssolROUNEqaxaVfG6
# DATA 14sKqIDKwgLKBWnqZ4zOaJOzJ4sXf8McRFO/onHaijt7SiCMhe954YvfC2FxiqCpfUEE/HxKS0NxcMIgyOFx3kCj+tSxAaVN6xiH
# DATA p5rVKCxp7emqE61dUN7sG7kta6QzekpUCNWqhL8CFVt0q9ZIiaibnI536icJi7b/p7eBqJLVU0aVMWRXlH1x3xpi7qVCm/kVSf+h
# DATA G0Co9+JFoHoCyBlUpdyTc35WQWa+6AzhYVJVqJ8v0AjzbJc4CkftD5SSPk1nT5FDY04ydKryvp+vl65sHXR5eWkmE6Lj1dCbyoua
# DATA qqzfDqXx29krdaGZxrw6xW/xas0onuKzL2XpHyxtpYDHXzUtkRjgRz5qCtwvqBJjhnpRzRpvxEtmbVVTQcpyP0YPEcAQo/YoR3XZ
# DATA M05Z1fR1mg9hTJ/axC4jcGyY41xBNvmB17GM04KMIszRYMdEu2V5lpS9RMCUNVgSjTuiNGtRpZSgbcjeTf5gFhanPRzGiKYre2Ud
# DATA f4LeYwpuOL6IljhpFhHdtJsaETgv+Ys5vUkROuruPKjrTr+tShKs+Rw9toSeekhaQYt+QoA43I3fNX+9rUs1TDiPxjpElpgPE4yQ
# DATA xwz8FbCC9Vu3XKww50JTJVMj1ZiRQOzXAwN9Ru74Pgaz3i44Zdxfkx5W+h9Ni+KgCzid0ODWZhTRHAWcCK6NYGCUCQ5HN22UbUZz
# DATA E4SG+WYTXS1iCebm5AbuIjpzJ3vyDCiCYkCkFO+uXj+dTpy2BmSmlx808WXGkRk1g5kxtT1fTbkQsQucRxEQmMiJTZB7uL48KAuz
# DATA 9bo459RaRZQfKnZg+jBjqpd1pkTCQy7INKYqcZYhQIrZMSWqmDvsiyyiq7VaOTZz+NioKS+aciTnsUMw5Jr0Q6qY03F2JiHTklpu
# DATA zS7kAdN6qTzPoGJWAotGC8HFpw7R0OHFDh7PGGDvFXzRlBfOiTxlUYvmeHonfPuDfbvEErXTjYvwgYihwOcxygelaAPbLIHFLsIV
# DATA kebmozx6Ip/TvrWC08j284p3b2X4jKlmon/cqkKKYRY60xHSq8sRBiYacDNGQDa0tcMyAvf5aUOrJLNG4DkEs1N0pzcYjxwcHfJA
# DATA qpvLV1RD2Rm37vg90su4TMkRcoa5TuG+FBNiJfUqIrNpBisnWzuVmouC5tqyUz8nu3c+cvVVjlnbtNC8Fu5b7oCTXYSKWt2gxahY
# DATA W1D6NeN+H7EMZ0yUa0u11oKeN/n5hViKNh3Xp1GPKlWaJS1Y+XyibFQlN0DinjHWwF47vYdSuimlp/U05CH0Q2rO6Jaxr/tSWAUz
# DATA PhAukyoSI82LzqBklfP7rI9r+qkOa0X5QV6dqbwhqiVHtPfr8XQ3qADBwK/HHfFQ9te3idZnbWzt/fmU5cJjUd9yTCUR3rlQrDRt
# DATA Z2q5lzM28Q+GmQ/nFg1RM+glNFzVfS1D3y2FWZTin3S6WL5IB9TNypx9UKl4/9zdmLlWzrdmLplmnnPYDGZ+moR+/GSxyzXHg+ok
# DATA KVpesRIqTe2DpO8yazBLYOucUgLi/MwgE8DfNfYm66H+UFqyckk0ib82m9Yek9jictCmTrrkopMucja8Ka4OVnjPPCDNGJb9Bbl0
# DATA UjbjMGpPd6QmjhD0ozSoqISLDrHpaqarHCTrYgxdt97rYLgrVyKGSJXgEH+WQg7gptfS3DeW08rcI5icAbM0MlNJ575qeB9QzyuJ
# DATA k6DLKuY8Lwd2oFnJvUDtpYw0VO5BdoD34KWBf3LAdDoOmvbhUUT0fL8cnpfqoKH3pbkECJ120D4cpzJszpFnTYFTsIipRbJhR17Y
# DATA n6HTRScbqDDkrP5or2+/i9BOlM7sh3bWtkokV1oxvYQLP5to/gxnudvEBoLjbWHYOCcMnNHMHPLK9ReTFpSPg6NaBKmYAjFtbgFO
# DATA mVv1nWWVctqkgcH/2W+Mnzs5t0q6d3RmfTo9d0YABK856SydLq0HfEFy3MbYbJyHxCpEs+GqWkiydcrVUzLnZFiKt7bO8NlEj+uS
# DATA /aocs23Xk84AZhjvTWqdgZb/tS0MSa0DJG+hTRRNEiHYLvgBQ8GFgGp6vwCgmipWKFVPmJ+nKHTIF8Ngf9zne4H7aI/gcKJp6OPc
# DATA ghV2VKz0kqfOBW7rvDyc6taw7pnGUr5crVu8eRIumfg72IhK0SyPUm490DWsRmbrDQsL8N0mkVKzScNvNpFIm02ZACfej/24FiyY
# DATA rRDICfG2CIepPk08U3v8357/DDbvpxwzU+AUODOChD4H/IUyiKPgxyAVFkwWgU7tnOWj7HTjYWdUWnYGUXoXqYJ6X0nezs7kL4SX
# DATA lz/v7MgfhPDztzt3bt8kCC96WrZjWTfJiEXpujq9w+64rRAUKQdXXk96hNhB40+G2Q8ZsIhj+Cicd9ztJviB2jc8fbXk2b+bSN/n
# DATA nzDcj8Cv6ICjiosA9HOOlLb4MsceuYnqnv8ckeoutBp/9f+v/8HuOujiiQnbpzY4+0a+gSAbV9fW6F/4n//v0tXVVf03PV9eXlpe
# DATA +6tk6S8xAWOMx4HP/9X/mv97+eWXcQMBV+T7dxUpTJG5KtEfmyU7iEE6zLpZK0fUNA5IX66t1F5bqS0s7J6gy79dkHJ2JqMTOB8I
# DATA nVLiyQhTuHOM+U1Osu6AwtZOkG0g7im87Y+PTxaokFalkt0bW1UGZT7KWgh6RnffGFJv+igp7ZOT1v0MepdhIApeNbdr0LdsSNH6
# DATA bThKD/AIReC+Xl/7DxzahwMhQD/MDscMJIJAfChJMijqAgJzzzqKAr6R7s4azwkcRnan078Qp3HC+Q5/mP8H7P9Xr15Z9vf/ytLq
# DATA f+3/v8T/0nGeiWCdXl9YgI2Qj5LzZGvYyU9bN7odUuD5VzKh+Cfa1qX0bwb0cPGQyqTl61L3hw9GdjEUQx5kB3wJU9Zf2LlxZ4sy
# DATA rd2hrJ4EDP33WWmPs6TltHPqKr2A7z6e1xFDEoRSieFQydWCEBp5n9fFtb24AIr40Mw+9vBo3GOkn2E2zvF0LA37D8qSE07lIO8/
# DATA SP76r/GfmqTMc6AV7A9RkEwKpY2lC6tlDwcwQesjqtpDWeqDDxLnxeuUFvgmiurlclA/PwRlIK8BXz1GrAJohOdUPfngA0cWn6vO
# DATA 5WRZjUqKimSYu4FudU7I43RKWkKZ8axEtZPG69Gm6HcZZnqysNBCMI5Ezzioh/c7qIOUmLoqlNlG5YVVa4B2zZcWf7C3VH2tVT3a
# DATA P782qeq/1ybVNf1jFV5ce611sO88UX8vr0xeWayNsnxUwq/g/GP6F2viMO1K/0hlpX2JjYKYBybFwvxYzd23k9WVMsIRA2XguglW
# DATA 7GaPFHZ1TvEBA/XasGk6LUxRd12BcwLdSMLzqZRkl1fup6hNoZdfwtNWaw06u7jj8hpC6N3tdX40Bn0veYDnYB22N413kkzk44uL
# DATA yXaWj+HblHUxadGBXSVdTEH4VZQ3DX6OaPRMpX3DRBY4nD5Cnw6z+/1DOUePkmHn+GSU1/Sy6Q4Dmb2k95d6WlYrTJPvT6V47iXE
# DATA S5LDk1bvOGtfV/e5JA3oBFIOPgO79vNQOWNRF5YTW2+YGYQFLZhCgmbH6UNeVLd6yLSJa1ZJ1K6tm02L/6n1+g9KGGS0vJRcSlav
# DATA XoH/Xru6RuccOsPS1qgne7VajTeQxPc5a7OLIlS/206Ohy0YDutloPrDyAd9TMSCSZERtHEMYhOsA8GUa3DHGqwtihSqtT5nc24h
# DATA 9bQONcYjAVk7i4wyWIfodMRLTWMUMSi2oOrvuZiHNY+8EgWzr4wVTLvnOOeTCq3EucyeNXmTibPMwqzhSKqhxFk6lyWDM2+Iy1Yn
# DATA xosQSV2McVzf2rTC3TotWMx38GLmqNvvD4mBMim01yl3FAKOU8buZVpMXRG6U8Dh30jOESCzhWbxOiLKZ5MECAoKBl9SlcMPTcrJ
# DATA pGJ5wCITqsCebnWP+7BhT05hJG/toOsJ0dAUJvud/nCT2VKU3SLCcK9Nxkab8wYP1YY67LY6p/l1GysdusVPEXIYVoHdG0wT5lPn
# DATA uvu4HWQA+zAA2AqHiFcHTS1eStaTdufoiKGYyVBPkLvAct4HijdsFTNH5cDGcC8qEq4llxaTiXM5Jn0D0uW/6A6ez3KkBXwhR4C8
# DATA J77ZsM8B6wSk/fXnPJWsjzr7xfD/qTvHZv2K82NbdXs0esfY8+IIPmWd9ys4nK129BltWpuEO3HG+U7Uyh0g8bHG+V4pvVt7DEsD
# DATA TFphh7eGx/c5WXYDUw2o+eF54dYRtxH2DYgh5y5RRmayz5IlAv+PMVdFiWXeN2rc1LtsGn2jxuLuG7V80EW9rpYiXHbyxhuYfez1
# DATA RvIq7vHAJgxS7GCECaeRHktaNiagr9ZgsEg2dx5ivqgEa6lUHRyn5Rr3Zuu4XDqPXkDCIHqMdLhDhFnX8wQHYe3m+u76m+s7G827
# DATA 27cqoOE/rCcrlRnt7DJ6+DudLsjGdWA9zSXEfO60u5n3apVfBe1NkCvlhyfZaYtHDl8vFXWrXMszhCXeag1bQFKMrUB1YWlhelMK
# DATA 6j1EnuZ+CTkoZiMDagdpIIJ5Qp+29ZmSrLVNqorHuAhyvgRyU3yTQODpIJvp/D0LOigioSjC7C2xx5WGG6JckmfTGLE9T8ZfYefu
# DATA mzs3tje3djfv3G7u3nl743bz7t3Nm27x9a0t8WmoBNkZpjS3vXEXukyNGgtoDSWKEktcsI+8tBJsrOe3EkdtVaUpVRuQthlw11rG
# DATA U1mEv/zsc3xEYI7obqABMX5qQeDQjdoXlFbaQEwEcBlxs/Gvnv2aLuXiQJE+uFGNQq7U3D3sjG6Qc0CyDMeSNVIBDZSxCiN+hXzt
# DATA aDuVWNvhHY5He5/zoZ0bEqjEqKGi9OTJ9YW/gP2naXb/n9UUPN3+s3zl6ppv/11defW/7D9/KfvvFslRZu2VQzClpEEzK+xb0igC
# DATA 84mjZWVt0MAob6FcAyGnvLqmfqEhSP3dzxcINB7dnrqdA3VvhG4EqsgwU3/h/Z/+W+cOUU9G2ekA9TtucDyEI+mAIx5Vq+gLgof1
# DATA gm6aAxgE8YG9z8jxl5yz2YJ71J4HiVQBj5rft9+8defG22WTihEBR9uch7GNMACSf4uTMVoXjwzdTvCkCNzO772sThY8IRaq7TQ3
# DATA d7Y3vluywb8dNHCV8hRz+cSS25jbxFK6efvd9VubN+VUQcgMFw7LQ8VlFDT1IRSLBX3/fImmCg7wDJ6WypMoPPnSq6+WZ/XI9KT5
# DATA Dp5Wb240t7Y3313f3XAw9Olokgk1uYuu+LmLtG/hguPzzitP/3VSZ9ETIZFoYScnjeUzQG/JV4GWoqsrhAsxYxFU8g0m11rgSSmd
# DATA VmTMDjeM9qt0f+3kUthdU1L1mCMKJTGEjED9xkGsLK1do6jde/coD5NdFuMn+8N26bCM9rBVfCQ/QUpfXnmVAwftWuV5poMDe0ma
# DATA otLiGmJn6aLYPukIagQUUhx6RqjJZBgnH0uKNEofCs5OmyOzWTq/dEm8E1TAKQV/hEHFk2DnmuZUEveL582JzxZwnvVbaq5ur7+7
# DATA vnlr/U1nG6vYZo6Xtb96m9/sZCM04OT29297AdF+azqjALEHGzlSfw6Hjs+ERZTSk35OBvmDYadNUfxpD90sy066APoGG0T93sJT
# DATA 9tfFPBe4qzFjtz/Tqn+xdDvp3nr171rVv0f4e/Nns1bdB/4FhDpJ2bB3oUmXoPOCyTfkmaToq1dfJIh4DVap0UGFRMnLSv2wPdr0
# DATA ZMgCoby/dWebPJgZf0G7LtuuRdb39Z+YboX6Ye9jjo2lUHHpo3pFbcF5Ck2oU9WwBrUN4U2NNDd7vaExQhSiyHTNZrAokgLNATzD
# DATA 38o2p34rUFH1+0fjjFMo4Y+jYeuYhA9dGI5c/VUC0+av0Us8/IE3LL0Iy3EH9lJDjUUHYQu1TWv7rd3drR1peXvjf7u7ub1xM3VO
# DATA HW2zHRqyrqimgdNvbd95cwPZGIhZbLdQuaZBmVgfj076Q9FJ60n6JijUwGYIRc5X/95bf3ejub61yScNqBfkKx4tpWdCkEvfQ+RS
# DATA TcFsmJJe7KXfq4L28qA1bGdt/Iv8vFLYT7Ul+H/L6fV4ya1hH7j1fqJnFbUlz2qJpE4CGn6Px946oBUlDX0d/77BKGddDDSv6BSR
# DATA OVtQEa2AFTSqV6P/YrlraFUFjVyZhsS0Rsb1PNP2taMMGceMORKkaWCfMlDEvRcf7ZRUXyBKtEW3unXuBv9gKxxdbKkP1/rvq/sk
# DATA oR8Oj2kdYgfYroBmVxTyGkuITjLuvZ839vbxBbJh7naJh0Nv6UZGNX/Qb5/BZGL1yw16LVdZ1ztHJXz6+tolSoWD/ymfO5N2PdIv
# DATA 1TD0bMJ9qQ0wd+mbYzTY1lA+L9FzUIYneprJn6xBbmScIFuKw9tDkIO5oXJt1Ge7FklzIMyZ6WLnzg8+UJZa+v1So5H26WaZbuq4
# DATA UE0vqVdav7CqRafeGuKC3rNuE/BiopIIJOeHXdiDiviIHnHsk4USEXep3HhdE7O67G7wshFnX2wNOot8Gb6oL8PL12HgJem/eqp8
# DATA N3EEYpouRwagYWKuq8/KBXj41aKrcqsuNJ831ofD1lmtk9O/AkaQl99QF+vyb03+hbrQ+ZfcSthOOdZd+5NQDcvtLe2/wRbxuXu8
# DATA mF6mKM3s7vbmDRWVoBoT6zownHKprE1WsC6+vcqyJbETo4XsomHNHyGKobZOYamv2FeRceo/46dRyxQdDpUEyhAyIqZm4YRQbAsz
# DATA HyAAdxsqlvJOebYvmDLfbNVYvo5chvyXSGWAAgdZSUIijB4gCowcOsBXOAq7ohysRCQq1qBCJUO+YWsY9GjaYbm1/t2N5uY7+N9Q
# DATA niLVWqn+td0MFfvW8OymijEpMb4I5qlVKRWJImjIVVbBj/pdYNBOagUVvcWvyhIVrkxiGHBmOiyCGZtACfk+jZwHDVt8Yhtp5Pyl
# DATA Uo4ZNSayl2QlnAxULyK4B5lR6C4s0nixLsLqvy9ly5+W6M8FpW2TRDSWdYmIy6RC3Sd0reyQMkljsF9VEOjJj7p3v6wpcw+b3FeY
# DATA g1gc/0uikgcRE7jaM6pFPycTgjMSUGhgYYclPRCjrZTn67zA3FerjOBZrQ5A+yBVJxOETxuJj3tRHF1WNAf0HBaUCCw1kyBbLjoX
# DATA yplc+4rbXuVWet4d/afvPV60ZZHq12/c2NjZaX4HdiyKt5wekvR0ZjtoJzSgNZSkpYj5yBeBZW3zWQv1gR9nbbSx30eNXs0JWx+v
# DATA J/lJa8jeHwlnqgEOdGal30XuZ3mqc64u1CAWTJLOOJqUJL9z0aPEGx6E79jmT+vWyNLIvocCNODJgko6g22ZTiHLoYRjeUmFTHE3
# DATA bBhnqivjZgQrBX0Rbag/OkFc/oJ23NRbostXEqpksvvYE1PDljAtglLyX9L5XNVcOXgc1AvBxmP0kvOUlgom43wyUScID6ju5U/d
# DATA S21kGlQYzi9dUqxYQRLYurKkzFQ5hXRVtDRcusTLN4koy9bUGWA7u2FG6zhPyWEKuq4IOsWxw2/8Z1JJArKpCM2Yo9LXG+GZ3Wt5
# DATA 3+TcdbO3IJyXyg7xDkY33729c3cLzQNa1wwtQZiwycYJ0xh4FQcA7/9t792b27quPNH+m5/iWI7nABIAPkTJDhy0Q5GwzI5Eckgq
# DATA iRtEUCABkohBAMEBJDEyp2JnejpdSSU1XfePW1PV3dX33rp/K46dOHbsfAXqG81ej/3e5+CAot3pjNUdEzjYZz/XXnvt9fgtDIgL
# DATA KXtKGhFcvmqShR9RRVmZ4Ggg6ZlGClod1BTK7Y+4ufoAB2hZS8sDHTL1TOpQMlqUPzYgzku2rA8rem514JWaw39yTvf69tbbDzbX
# DATA 9wPTbM4uhrI9E2fbBBQdfUErlK6bmq/Kd4x5b08mbeBegEjhUwbCrccy76GdKNmYB1kJT4E9Mvmj38+LrEg1o2PgQFuAmvGiJ95N
# DATA Co2buk2Y5GLR281qCBgPxqUthxFEuyH+0LTSrSHDL+AvJekDyKGB1QWbeynipMxZTJkGbxFrAZk00V5VOby7ypYDfK8RU6QD5FRz
# DATA LAqUSIC8D1Fpxi8QT2imyIrUJ2izJF/Avd30quPUrV+b/z+HfV57GFC2/XdlZfX1Vcf+u7L6jf//12b/3TsfHIm79wCMhRCcQp42
# DATA tufxcNw76WFW3baZ3oZc8DQGP8pXKPBhUqGnE8O6y084Pao0xh4fDSZ9+QUQFcUb8qsKB75WGzJc+K9iLf5e/V1QUO49utfaeXRP
# DATA MPrWxvbDtc2teGFtb2/z/tbD+tY+Rj6gIAI5asbxjwpvVcndoxEdTJq3im95r+MPN2uVm9+KgY9VHoJF76jfTpJoA7cjHTX61FHZ
# DATA CcS8EEMcDMdn4IzEHCvV1seHr3kNJ9bIVj56O/rb6M7yCvlVslMW5Ao+SA4OXnvr1YOnS0vlg6fLxwdPXz9uxszCPCue2fWYBtpi
# DATA 1Tofj44ZgXm0YY+gJ74xwgiMTlXK57QlMG4KmQsQ3SNaXb0dNE/MP0B4k0aoKqmQHqoQ9zqDdqzOk2KlDzlj2TRt3c6tiHj+WIDq
# DATA rLBgTRwGFA3Qh39s5+09qASAJrAtsPreQWtuXInlhOH4xCP4KwbWoZRm4BIJ6QkxLbP+hAY/JyUZqKj7/YKTlFrsmKWn0hv21vvw
# DATA SeybGFCfxpMiXyXGqgeGI6ZXOwJ3+C002O4nWuKPaPW7u3whfym+lau9K1A9JxaVtqpGtbzclGRMWebkRKLlCqlf/ibXpS9dVWBZ
# DATA VpdoWSqxvFzBd7oC6oRl1vgXeeBr5b8Xg620/lu5eUs8WnSfFW/StEMuuflHygIcUgkZRQyHG+lSM6KgEUtuM3OvYuMmNwvkVuW7
# DATA pYYcAUYAT/L0WdyO1t6GK/v+O3Fg+12HGxDvUUBe2RpO3gboF2ergncNz0Q15MCqnBzUWL5S/6LC/A5GSyur0U36Y/w6ALQpWI1l
# DATA P5uyLjW/79DKSvBilm99Me1je9J2fYaMIdyKlovmZoPiRXuYV6MtXk+oT2yG7zoSEWyOPugPyTPF3g7SV6WiAp6Bsb4Xz/BW+8Gu
# DATA JMr13fra/iyKLck7Rxp9tW+l0FfALS2V2BQpvdwqempslCUhhuboPW6zxM9gbK36D8Vwje9b9zyV6D14tzc42dx2tmhK/x7tbKzt
# DATA 11v3Hu29a2k65SvnvW6/w3yPV9tcW+mVhFgd4JKUFJAYMx2TFGkSmIvOvobJeAhLnXQliDKvC6Ukpkuf9q3t/dbDta21+0p1pPSF
# DATA GZnHTXatc9t7PFv/ZDFu3YJVJoxeNw/FgPyFictDyJe0GggMZZSxMbMWTPZoKpigYgYJklLHcvSdGrIO/LEI35bvpoknTl0soMPh
# DATA HRBc6IBGR6Xl0vLKG8pRyfa8wmZDDRqN8XjTus4/Y+ffuCK9yGzxz/SyyqSDVRIE/B8MsQCR/y4WNNIc1nWh085jFyk9JHbWFH+R
# DATA bZrVUxn3EFDiSAZjUdiCxkbFQ8EzqZiWlEeDXgh5J3sO17cf7mzvOWrbAGfxb3esx6XIGameLwbVfXM2r8UhWM4GTBbo6/AYs6dI
# DATA /0jfF1xTgiLOYLKKoOUFR4Qk7tos8cShciGDopNrk228LUmTVuIK+QPZShvNUFOW1yzXEwQHc1tqqC92vTAphAKC7ndewnmzrgA9
# DATA F/DdBmGPNx11L/4m1d14jcAnvpWH1lQ20ZQ7Qj6wBCEsC5LQ7ZWr8QMpAGksSOaePJlMRdJSKPqAt33abEqtgTu3lziIY66wjFwT
# DATA 5x9101pJg4GRaNxFzxlHqVu0DjCuJL0ViS3HBRviPgdeJXxLrAlutlxsLDct53MJHteowuUPPBVviHI34hsGHf1kOkTRgAoumclq
# DATA OvIxDqSAJUtSZCXteq+vXoXyQqCtqi6wqzREKy6xeiU22Qr89p0Ir5UFrEleI+GLmb08fjUu5mYs9uXQnDnq5nJVtNsMKCxkMVBG
# DATA 4aSKcxB1aa9K5RNGNOJvteUiTr4x16aTFpOVzD9SmEWG2tMFe6DJkfaMf3Q17fX1aVQaQktMw6kmCSPxvLwcSY8qbwf7/aMLi0zU
# DATA a7XOR5mur0L2SA8UOJth050SEsAbTvUhA2wGPzf8SmzTrN/ScQTaV1RAQ5vVoJuEnAcq0xBvNLWnkpkXyDrf5VuuEnVhzmOdSVE2
# DATA RtpE1Guw5HzSRX0g67grnBCiuBCmC853bZGH0RpVJ8ERVNoJqWAExInDGHS1mHLMaRPJo0JVED+QHFXiOBJfOIzPekmC/j7WZnoW
# DATA 42CFCMeDFhcVCl0Uj7hnp92nsgGZOZXK9zoXch9quwOHrRCmRw1DABhJC25CfNfAi5O+Leg7qn9ptu4qKbubwwrUlUynXiFks9oc
# DATA jMLknzQIf+8bE0gteDoXU5jDSgxzddKd8EO8JsklQCepEUKe7Mo1uAhpW+jdhl+6CdVRhxp6HZv5JcZ31rbu10OMXe8o2Tj1mRKD
# DATA Oc986rPE3bNhB3DlOlr+vzI7zWKlTjZDFmcX0hxjMpjjFaVao7Py7SAhzZR052LSriicxYtD/FjeHVNE6vSup5+U6WOpjIajgmje
# DATA DRXypOagt59fHx4UUg5JLa+S4bkOSFSJ9x77FOCFsTM9GyXK5a07SMCZqJ0c9Xqk+IYoPQApqa3IdOQ53Ba5AWTmMP+Hcew5KIQO
# DATA UtwDr9g3CZJelKBniMps/4PGUpYxlfq4g2Zl00MMysHavLWnXe8UBzITU1JThj9+eyGLkhQfudKAuN/wR4XhgEsuL43443UqtGrg
# DATA xgVVqBP5Fbox+41K3qbuztZ77o1fls5zsKgkYlKhSA+SRdYPijtkKKtIGQYGZnJ0jl8tFOE0tzpC9diaO3r2cipdrpcSQICKuLY0
# DATA fB1gRyjpRUIaoRTHGp3K66w96B2DFMJJvrSHYcPqXjBvl8zJhA9hYz7FpeesYJhF0tSDBM8tx49X5wJzJDGjoqIpMuVq5MIT2LG3
# DATA JXXMdQfTMwQ7LUii0VPXdJKQTdAF2lB8+Np13UBBH7rFcEMBkdUgn5AJEFcW6MgYd3iDziOLGI2mzGdKG2HKKoRpghG9uXZPo7CQ
# DATA XbuezNlv8lLJxHO23lIaMdpJt44fIQ7QW0NJHWNwQ0+E3Mx1zrtUhMpkcK5qmqzgzHz2QY+23OmAVP0L8x/sobnNvTjauGowVXUN
# DATA uGndF/46oMAt/7+z3gnj+12rC2C2/9/t5duv33HxX5ZX7nzj//d1/Hv1lcVpMl487A0WIWhidD45HQ5uQ5TY9mhSFmyC09lC6Gh7
# DATA oOEyPVxSCzoSsDgdr0B2p2uPT9DfbkF5BY7OyRsPNBmwc6UnnvxOgbw/hdvgS7sBevAxkKpAIsmAl99sv0DTi3Dhyrm7glA0nS5N
# DATA qTjRdIw/cbp++1CwPR8JYZ0BkLUq7QGWtGK+TKstVaSsxhUKWJK3QpmfpQJe2WIhW+JVAlqQgGXwa+5qjFf1XXjGqzJUQr/q2ZJN
# DATA HTTH9xtDrEHQvwVGctoeIx7JisIjwScmJIl4AGeiztgmr7RyyPYNN90eoNAbzNQ3VtYbHo5r252NR8FtF9MblwannItMN1KyOjGc
# DATA BtstSvbUK5swG4DEN5pMacKm5xmzIu0+R4YyrWao1bhLNZUVjAdb47+lUMydMs7XWB2HwVSPxM6swS40bzBFiZMjw2na/Z4QkxK9
# DATA 0dygs4QjKjHw8spgKfRYxdLKcIqX2s5SC4uZhVBXLf1HKcuQjHbQd52bBTkaRgyhwUtjJ8RCOSU2tvYAZMUo4uPhZGGxlGaP7B12
# DATA iuXEixpKdg7+QG811e1fqpYphxs5rVtO0dat5jpckFNBT545oCcXXy/oSQ5HQnpW0F0v2c7KTFQl7SoNJsHV1dvOgGva7xqn6o2l
# DATA Yrr1RKUqSuEWtH6UIG8ypCTNBfyvQVKgMHssZgAYtb1bSxzGnY2bUwr+jq1QzzncoWYTkr1FQgGfSJSKdcqgiRRLtTYOccRFLXpm
# DATA tSc6h9FptK852E2G2XLwgWjx7d3trf1WfWtDPmMT72PsJ2S4v3B7NOAmvT4pGxmIdC0jShDtD1dngwtO0GHS5fm+AkcFtHkhmWFQ
# DATA fsHqJzXzarSBLENioiXs+9U+Gg+TJMIMBSrYW4WwTYYIeH6EvpWY9JEr+zHA8MNP8hWOtSUMAvGcgmAOuyD4ki9nh/DR22eHvZPp
# DATA cJpwXC5H0SbsyQxvSQ2lORkQII8/YHnjWY3pkQLew5djhuQvGLH4BaOeudcs7R/2D6mpQU4M7sHKccbyUCWbie5UYN1CVhYVeKw3
# DATA vKRlNbsZG+s4jEpgu16rUTAPdUfC3CccE+qpv/UuE8ulkK9UI8C6ADTrcTp2V5B1q41pjZE9SyWceuJxysRglTWySRPefwvSAFh+
# DATA 92K3TPsTrQRMugSsKLqpjdQavY7MaNyKmUEPcEFzCDabmGLQkjq/i2DaqqrhkwEa/LDKypgLVcmlZqlJiR5Pj8aV3nCxP5yAH/Wi
# DATA Dhf24GAsJxdjEoiUoa0ZKzvuCgGkx/cou1OL1KnysvL8qdpjQU2ael2JCH4nrZBn/+eL2dQHlec/P9FtTH9x9cx6iWfS/aR7Bg5q
# DATA oTusE0Fe8MAHJB6BvDeqBypwngLJoQ3fOCx/gYWEFnh6gYBdN0NQnXY6eCg6uwyIX6pVoTbL44G9MagURjPX+oL/dNrYcFWOKKP7
# DATA ReUFTlAhEGwsxG5IdInSSM3A3RBf3T0pHhUaN42XmmQIq1Hs+FF7BFnEWsPpZDSVDyeEO1VbfmNJMU0eJw0LFKF6gozcohzjT+Kv
# DATA daeApg1bG9CwzMEUxSO8RTJGJnycovzLQCjJZEhfEQ5FgqEgxMsF2F0YOsXwNqXEM+j7hb2m9IwY72QA8XTbCQH3F+yERzHkd5se
# DATA nUbGjQEyQr742eVHgJMUXX754sMXH2AaScg6+dGLn0NSyOjyI5lSMnag5sGF/r2BYBXRcb+NI2YEpw8wlS9LHfyyhH5CYKaPsdnf
# DATA X34K8E3UipOJ0m8LMoWA+80QYE8GvW4HGzTgoaLLP4j3/4z5Lf8JQMz9OtbbA4YYBRAjKeNwRzvt7hmax2J+gHBWJv7UJ6E6mUe0
# DATA 2dXJUPXg+59h7uOfYebNDwHtSsxMOOGn+CEw0UVnZRU1ol0WiJEyFBL9kyGDKECQJf2krsO9gSQi+QgIjeG4TPAtOQGfpnX115FJ
# DATA OpfPYzdJqLxQ+GlmC8fx5f+iFNBiOj6+fC5bKzxTW+6iyOTyB0T4go79AlNFPwdg/BL16uPombd9L6rwEMZ/UYnMPNQMaC+o+pei
# DATA QngZkMEg4+mLD21nXL25BLPQXAqdRIDhFAijB1UspmuWFwviQ8o4zlqhoBAw9PoaPKxPl2sPjk7tGyPPNqxuAab3OaaNhdTav5uN
# DATA jpZC6JYKreH6y4ysLsm4Z5s7kh4Mg9ZwLuwAkmLTnAVVVOrQZGgj/FAoWqY6T71mD///tvLe/lFxoJeaCKYOBWlViuRwGM2K9n2Z
# DATA VThBvadzKjqsxKhEEw0p0LUeVhx3kKYbpwOBnuR0EMTlGF1ZG3H5mN+E34rNpsQKYesFxSm1yBrI0FioLORHZOBtkReiSoPNuU5D
# DATA 57NorN/tjmqEzA0fNYqVuUm04SGUZQEi6fS3hVSgat173kgka3GYkln5Q2nB0/FKfogW7DBvs6L0xGXViumS6lHVkvhcGs8MnsLU
# DATA KTWfuRQX0oJsbGmJCIYh0OKbRJJS+CiXB8MyqgZGmK5APQOIMORDmM+VHh+DayKeWewhAisMYpdrrHDEuAXHN89yzXZCb/Cuk7pn
# DATA /1ns1N/y5qRD0t6tgYQmeQSWBRMTH7moJvNihXIdwGlqo+HPgpi3vGLBYlfpCIqHD+zVVnRV5gEANf7YtIo2ONV8U16prF/R1S8+
# DATA nPb6IPxodz/99pxwYLYGzwUEmw3RphsmLbVs06m4byntoebesKKudVKFXYZsY6L+wC3wYsFy38KFNHhU0ffcQnhL0E1LsylmHpSW
# DATA 08p0coRLfgxPCvFr77529lpn/7V3Xnv42t7fk29b0OurUX2DFU1zuGYh4kMkPcLAIYuiUHGv0TyySwXNHgkYRhBrcE5KkQWtX5Wb
# DATA EKKSzWDOaqRI7WLB9wjBzpVUD4oLWY5k1G8ifelMlu9Naa6w36VvzO+k1saaKfXUmC27DSN5nrn5nrST1pjgOUWFWgUmcT2NXAnq
# DATA Yt7CUAWHydItrlxu0wWtXP7JtIfpc9V8S2bpBjWZ9WrGpzsQYOwWYqa+OZo1GczZ1KjY47UQRlNhSzkgg60Tg8cEIqZ9yo0kErr/
# DATA yo29UzJSHhi4sFLI9XYpm/tNfEvWGrSqjvOy2RkTctbHyjS746BlpvhFphCM7Ualq02zngTwYUMmEMdhVdbqKmKCDLwRrLFpxhJ0
# DATA xHSP+u0jwcQAMCn+1rccb79cY0/pmpn/ygRHDsw56VIVNjKvq6GgqaarerSgQXYaWvnqTLdWY64cvqIqCWCYeFtthiTvqbJS5PSA
# DATA Ek+L4TpJaHOm3Cb5i5wabx5gBL1JizstObixtDRFvuReDK2sCR/ozBsaNkSpx0ExtWQL5diNonfJUxW9Gu1NhqMRoqSdSCTahB5V
# DATA orVIMi9MpNVLRJ85uyxalsRdPELQWulOJWbwKZqAN+5VvLWlTiuNG8q9na7k5OKLlKECMMQ3BWWUOxRAbDJV1LM26HX0uIELnH8I
# DATA mNvdeN33O22hrgaCfgp3l4rhgO3AqaSGdsVzyWriWo8i98ijGXvmh1+ddtt9jN7OPqXewWLmEygyTcLuzPlOPDIkcgdAXUt8K6Yn
# DATA 5649Ia3+NPMNOmyTyQfw4tKPDe/A0AI21oFcdbZTL1+e/kVpVuEaxLpVBNcHJccXoNwj7deXfMf6A6r2cuWTnKEyicO2ykOxdd8L
# DATA LZNc+5rYmwM56xiQl7l+cuVJxd4R9zZSlgs+1ElbNGeS/n3mdVLnJnjxC9A1RqZm9PKzFz+PLn8Hd058xLkIgjOACpDCSh609YDq
# DATA 6kPUGn9++SVoK0Fx/CdQGX+J6vKPeQC/mWtlUjQTOdh3+Axu9dvnkMGDlDPXr1NhznHzprxb6CP6bQ5cCQ3pwhZqfNHB1HrhZ8sv
# DATA JyVOQFbBULTq2KVDNv+RqlF57aAd57rxH3hikbc/KQrhallQkFvjBDMHSWflytr4ZArsbAd/KUgjpxh7rdUSx0arVTTeBBNjq82v
# DATA FGKl5SeYf1CH1IBMkqMhJwJIhLgiLWaor5RyBGk9u/0OaTkpbIvEJzbLwjey+pGNjTVfhHWD5jhpZ0cWG6sApzJcUeCrzAmDlmcU
# DATA m9A+hwlYpuO+qfELDq+MigPsZcYklMsYNgPRf+ejbk0lDEODYk2+g3/grUTfKuFbxTBOCk6q5i5NZqZ3cFpKpnuExQGwEDl9idPc
# DATA ke7wR8P6bftNIEXLa1S4j7ymhhxOS+/yIXyVlsuSpfA5zpkKkGRjwRL43xo/fwddc7l613vEOzhdAx0dlF+ggUqw/bn4bFBZTQPS
# DATA 3EYVTNVUg2REvW/oYTWzlpaTL5o8zTptpNrfLExV04UOP/NNDj9bBgB8ou4S+E2ZApSSX1NPS+wSMO+LRWuh3aPVQgpotYCptFpx
# DATA wPWU2E2ql6TKzPG97vnsvBxgRug66K9jcDOKL/8Nj/JP6PTOaRCyrJBgV34zCphMWeVcIsMo5yjCtNpwon/54jfQCFRGBlU45P8I
# DATA tUP7lUhQ4nPuDSRGwqY/wnc/QEseynBCJkCRrhSJ1z6gREugK/9HI2c49uxToF20ZWGbgEALt80ahGeQ04BBiueUEqmw/NcRwHWd
# DATA 8V94Ub12+Pfs+K/lpTvLd9z83ysrK69/E//1Hxv/tath3jFRR3dMCByk3ffiv5I3xeEkmOVhbwKpuKSTA0t7Sb4YMB81XmZPbLF/
# DATA Qhgp/uoRYZh98S8+PmwuMzL2MRzXqbH4tW5LJXYrGc57ptRUsrzgWV7uAWBFb3JOBtyqBflsx7gX4oOluPLjITjQQ/Q0XGTekz7t
# DATA 5NFuqhVjw6FI2l2LRY1sZMXJN6orq02FK300HAOCqoYBwiB07dFKad0MOASFr+pZm5JYip/0UiYAqZkRhnENduv3N/f2d9+NbXwn
# DATA E9mJ6j3pDw8L8U2J7Wp5JkuPkEDD8zRueAxYgpodPC7bg2STqNUJLHCetLn3of317d0NPyEz1JQJRavWzHfEJHf5wNIZ0LgLahzw
# DATA SLvSSCd79TwwoUFR1ogI8TF3TZrZIWWYbGg26K430mBGcXIFftJ+3C0H7aEE1wEFAWift1iwg48Ee4I8QU20c8P2bw8IrwuuMhd5
# DATA xqgF9pcaaPZVgHNDDHo/QQgpA+sVKRgCAaAyQ9LHombeIptwyU5hoVjSK2EYS5Om97e3Ab7yXSTqPdstiuqQcbt8HbUxyPAIbXfK
# DATA 6GOuXayHxxH5kJLe/wxtA8y9ZRiKuPB1n7aPJMXKpHXEhh1A8KyNoIi+5TiXITsyn4d4G4cZXhhtp+8SGyzUKB2gDt38TAjrtO5Y
# DATA lynJG1hpD3vJqN7aUV6zpktBydhwcfHC41/4cjA6w1D69zqJYb2wjAopFgwZ/1C0AxQGgpITSr1xV4YzB/LYt8vHEDT8bHmldHf1
# DATA Ig47JkJNeVn4+vbW/trmVn0XMDvrW/vb9kGiCHkeI8pN6AC58IvpIT2dvuCL+Rg+IWw3vQCLKRwPg0F7w8XMgiH9uIoVmdHEPCEl
# DATA F35ULMobyKwsrmXEW6RYOfTpOEewTCAsBrz0aUINFYqMIzAIVeujjKXIFeMThAcyqqxAbjtBDH5cUkNV1zRjOB3DQUAhIvUgxRxA
# DATA z+a8c4/884hcy1TAeBxCkwuOkZ0YUzyeF0JwNuhhwl4A8IfF/OQiCCyoN21A5R+2/JgpU5zY5ACOtZ9DJRuNh1PjicNGZaEJjlKi
# DATA kTbI4HAT2+GhpkQrBp2saaZSxuGlEk01YHpHm4J0wDw7AGSSZA09VbxGGdcBLnPaHiYVmQs1HphKYB+CEPOysOTdnhSKWViJeVOm
# DATA FEI5U8xYU5oZ8r2Hx1755aWlpWIxGz4xe4K2fyCOkHCu5JD3b47cxMWcIO/E7Bq2HNi0XA05TFcIBOgQduFKGVTFwsxkybnUsyEZ
# DATA ZmHhQf3+2jrJlpTmfO8rPv/yHoESQ4HtHRioi2KqBaTAQ0nJLqczu+Y4rfyZkADB09EIL8szOpHWU9oKqT20AWtn9nTecNOiwqI4
# DATA 6RrKmta4K8Q+uCtI14iqdEeUThPZHnhFX7rXeAHKP2wGREF64L/jO6ZsvBjtBeZkPDOz2tKuHQYcQkamuhwRzkqB1TKNeYQZLSUK
# DATA Dm/W8DJmGIbhqZOWFi0HAo+LypRTkNZgOjrISaUqtkOdin6inEABdaTlUUW5x9XLXlC+4svJVS4m130pcUPhj7W/jiXMGxuFfNZM
# DATA n57NjoFhlQb8FJgiUVUOjAGbnPW3V5xehOF5tCzgO+jM6p7aA9Ryr2Picelfi/ki1YM8Pp/v2RUi0k0O6igm8bCw92eKjA9z7GzK
# DATA PF2ZdePwbhtz3DTy3zIsP++Gn49mztuHf/OAOTW+OvyM8grQbSIMuH2Vq4ThHa60jOPCzMuFc+/McbV4yWvFla4Uea8TOa8S13eN
# DATA yLwcXMMdY/77RYrfnyaPhZw3kfy3kABKiIkkoa8cmP/C1U1rRy7xo2ClaYI7+L51O8m6EsdQlTlDrry4XgiLkppe2WWNakHyWdcV
# DATA yVSsrR9SS4Kr7r4prWnNVC65z8EZYflE+kNh/tEs8QKp6eHm/d21/c3trdbe9qPd9XpsBdpK7yQOPxoRxI1m6mJtdXl65K6Xye1H
# DATA kGaDYKEsoyWeblC51qNzSdssyA89Sn+lloNrp0wAbieV/u3h5t7Dtf31d3wLIujWuX3Bl5G46YCRLle0OoQIm3/13QclY+mhjZoH
# DATA yQItyHsiutqx9UW2jTrQljbNWFhHfkY3eslMjZ4iCK2gFISrlEdopVvthk1PM1adlJeJzmHgjqXqyTiOBSq7zpm7ARK3kRG5vlvf
# DATA iNNxS/NcmlwknDyztlff/f6m2oWvokCRROL8R7NXmZChpOWLTvME4uDEFESH4+GTBJXXo+kkqSx4kk0jELl0M7Rxml46yZCGdXZm
# DATA 6iuY8F2BIOWskloY8UDmzGOA5paQyYEIaEv4SKtpIB7GRVOPJCeyrc641+D9hD1lwUp+J8gWcwNwroAFX1JJwxUxJrnm5Ix1XesB
# DATA NI++NM3jgfuKaZ2zKHLt4b3N+4+2H+3Rkuyv7d6v78fz5Qg0xq4TBS7JQHiPdzm5tlBwoCpiDNGrBkL0lCeAtiLxI7z7XSgfmSkI
# DATA wkIU4PYG07NDpc5AizXykYiB0RiDDVp/U8GKSETwUXcMOAoJYgoh4hhuSoxiA42RMluDxxFm21YiOfaA286tlfhPooywLIHXoY0w
# DATA tpVnVzQaYyafKyAMZsgEZasIWVUCak+ORkYpWLVDyJc5ONGwvTti+cT9G/cWLC70iAtBp/hjwtDBlmFONFbSBcD7S3c6A5wSWjQh
# DATA QDm7SFMCfvaOj7uontnc0bWfQcAlgHVGbexnJdrCE0KIc0DH7YHhrgg5QrsAVxhkEo4M6exvrX3xtvdMVDxDA5HewCz1gRRIrdsF
# DATA cxE+Ix2hw/gRPTxrqqQvOuhiZg+NV1N5GFfwTPk8sk5AOTw6m0/X6oU6YdI7P/As7Zo/E5BK6QBmaz0urkeAfjXaF3xSLQhsMHLy
# DATA kXxVLh+cV4+7yHrHyWlvBIi1A4I7khetDuNPepal0GlhzmrwzNAFQidHTqwv33gQyPAOcRRtiOdtTYZILQYp5DQT6E1xBaTRhRQc
# DATA T2X7YWNPxbX+qOTv4ZT0aQnta+SnZTwZjh1bperLK3Pal9yqHDlbI4Kng4ymeBYWi1m8LiiIMsOU1F2E7MJX8K4jygtA7s8CxueH
# DATA NsyOn9nMzCpBFEyPzehQelSgP5QdlXpl5kq2Y5Ly+BMDZA/yacgbRd6+pm/iS4h7ehRSzJOOcIbrrnlGSUnEX8usMHv3HueivzDQ
# DATA JLWSsW1zWkFeytTGjV4hyp9AZtgCTlcp06nTtQxJD3P/cPUvPd4l3UtTKqVZeO5tIT/MnPxqDddX49KV0gd6JdSwFsOkc0QJTbIB
# DATA X95ZR770EjWczTzjhoZisIjVRonheoLYM4aE672EqjXDyTMdWQFT6+qC/Bg8RGTmY3v0fOYEezT75JnpT5LLi0SPsqQ6FE8H7cft
# DATA Xr99SCArcZo++lquk+lqauoXJk+kDsYcnC0eHQ6HfdM/XV1JMuqj6OUqjbNRFRe8puO/jrXqbuqfsqrV/j+pZH8RAElVt+h255wh
# DATA YRTI8orENAGwBs65i0fE2VDwu+Ggd4RZubk8QXadAqClV+g7qooQiFZ4u8y9VWw/f/t26Hj273bRwKt/9zdMUUsbY10aCMlGrvDe
# DATA z9iZUJuDVhKExk8ZklWP3w9732d0w0buyGLHGgtUQmFkqlfXNt5VPkJ8qloKbBVOrnXWOsJcC3eIc2DCa3eNR5Kb9YfiOp1fX729
# DATA UydriK22zqdn12gPVo9lb1N6RAHLWZIJoD7YwokjkTTtBjEIn9qTyBDYKFYgDnsUb5aXlhTixNGwPxwHqjXtxAbJZfVV9YLBKhS6
# DATA RaCPcsGkzqfoi1r+bL5S4xU3BS3JlSRVqaAL85Q2VH0TcWMhTR9o8OTqKnBTNNpOIBQF0BV7E1GO1YEARQUmxO4IND6YuVQq+2bJ
# DATA B3+xGLA29KvGMA2huppGlcCVSxaeaWdhMwdoC/Y2t+5L+FbU3Ct9n0mKrO7axjhGsFx12n0wErH4CaZBRJTEdeKwlqQSSa3u5LQ9
# DATA MfQKsPRcI8aMAhWQSuIEVGGoZ5g8GZYlQeiMjtLW0pbJcJAkKoxr2emcI1Rzqq4A7krrshiJKqJXLYI4qwEIpvgtlvIqrYA1JApl
# DATA U5dyO7jQEAHouOmqDPcJ8vNnnmWbW7RdZdC9SfYyEE5o/aZVAbRtHLHJvFKL/UQbreZeQsXVMHp2MKDdjNl5eU68+2T19tLy0sHg
# DATA wsw6fjYUl1JKrkSDbfCwmtSVx4L8z6y5ww0JintOUGT6ypYwWx+78lIFgNzCJyLoWOPUBERcnkFo8A0CBeQJs2tFcud6F7uTo0Us
# DATA t6gJhFR0QA40xKKZIkZRjf4Mris0LHsJNfwxBhML3lWTaYChcbkumt2qGuWSXwuRaUrgnS6Fcy6gkW/AjtHWKeUkY5Dtkd8ykVkX
# DATA akhalO78ouhkyeI3rcsM5kZqn0lvKJNxBbJ3p3Cwd9b2Whv1nfrWRn1rX/Izqc3JARmdlqGectMbUYPlMNpxOEv9HFjF6q46Bwyx
# DATA Czfc1FGquFx6qaqG9rfOxyjkCJu2+4yORcc5YEMK7j0Ud05xgXuTPZbkKRmJGTL91V+1M3hELEFEZ5CpjJQrCVwDBCNvDyJjEvEc
# DATA 1kpjxSeg1028AR4rp6mGkYfIXAeYdaimmVqNFGiglngwjOdHWNawPtmv5S8/G4459U0bkNmGXKNzNzUkN58a8AqxveTw3+63qANu
# DATA RK7RrSJZcNR35aHo5FFSNapA+5QQXx3em1Wdvq8+A6qomrG5vM90UC6UuCiG9s8F+4MBamjHgrX+j4e4TSWR3JC3mh1jLkEH6qRg
# DATA oBeFQb0cXNyU3ZFByhI3F5OGxiqDd7fFjloucp9aBxWrQZ5fnfak6xFhsDshfzKT72rAQ67VM8Z5ix7UYvvTz/fjm95ROGc9lL4K
# DATA rw8YMu5XyCd3Doo3060FqL+Yy/C4W3+4Le7uqFVY3956e3P3Yd0B37A3d9VxHaf9bp/R9huOEvQ4LAeFvMMxW6WHlNG0trKSX6Vt
# DATA k9NcZkJQuD1SL6P4LQ3h8innzjzppvSRjOs5mzI6p1lDMR0A1CgvWU4xM7GKM32eP3PK1gjGyqqssZbQAqCRzn0qFnLxuK0eFFPj
# DATA arnGACn5fYfstSBLIGGbFG78DAYhX8htBmcd9B5ZxOwf5PqoYq/TNKxU44wsGVzJBK4gsBSFoIlabnkOSH0xq/cDuKoQtEMMNMzN
# DATA Z+GtBveyyULmmYoZ+9uVL+ZoxZpHpx4XIDhFNAk0YZSaDuii7cVu0GXGRi/gQCLP4BWMpMocJY+U802g1cGxUaf7XIUjMWYqtuaH
# DATA xs0MyTBhc7Mhc2EmXZhcM5RAU72yiIAusZPT6VQe/QanrHppvxRjrMq3bWikNDAOLRHnlMZtrylXLlck+pIIYKbPvy+qF+12WNFk
# DATA 4slLr3dZjREHEELYUZBXVhlTaaHlddM1lLJFmVHHaWtZYk6tFco77SRhx1FJEAwWiBeeI/EdZlp8R30O4gkeSeNAIpZBZ9NW6uQM
# DATA /2QvptbzyMnll1Gcd2Fd12yZbYttrlZwR75dIeO/I9OVWXQbor9jNxSEHMcGjzWdWEcM/2LNAzyjiDCIv0p6P+1GfxvdvXPn9t15
# DATA vNHrW983ZCHtlAqeHD1QRPcL4/hHgTDwWsEIDSg3bx1Usr8Xv0UZTbL0dRBLUnnoISYph82a5bBpLpPjoGkfXpQxjeha5gNbf7S3
# DATA 39p7dG9vfXdzB0OEduuP9uo8NlCHUNWCcRwMlEXv5cJhyO7phMCY8ewcl2TJ7HbxopaK5SM/vfN/WjNNDtUiLWM4F13QrpJlY2eI
# DATA CQ2kaV5gMifa2p1oqTBM9G7AeFHGcNGFRIfasbev6/NHwa8vF0Wd75aZEiCXMjc+Igd3piE70mxwB5oOBKW9E6wwqJxIGjNGIu7I
# DATA W/V13sj/9dHmrntbTuuD53wAS9PJA9Zh6/vnzlpIrwVzFmYKfFryu/lMXLWqqs948Qok0rJvjCnoIcEcLhcXGTnVUhcVkjnn2Die
# DATA 85icLCFwdMeTFvPaFjPWxI9MJnZReolkg641J33iPfOAy2wu/Jf9I6HBBNQ0cvEoDwHXmUzOxyOaiO9TbUj0AWx4P2l14D3eLBvb
# DATA P9gSG3+j3rr3YHv9e/UNMVvipANhHWsF/3kwHeOXBZfOQ7k99e9p2T1TKManC51WTx7u7nuBopkp/OgY1IX5ICimZ4ibyxMQpTFz
# DATA N9MEFUvuUFQ3jRRzfMBeJWdgWu2hzJF0s+VBof00X6KpPPa8vyAbXvbuzrGJvwqr1tWtVHPbw7KsWl9RVsJX4SymjKdJV6yi+NA/
# DATA fxMvfUY4kYyGSboQn02/Dvt9aC8ih4LKwn96m0/IonV9tsTrtw5e0Tp5PbZE6/i/dtuXf/TevFl4FrumMImUPet0QpbpCzX6ygXO
# DATA GbMsavmzVV7d9nYFu0Kmpewrz+MVdIqclXjSdIqcz341v13sZcw1uY0Wfla9DPW7H1LhGxAse5n9W5YBjitXhjWsJ//racbCuSY8
# DATA xcRowMm/hPHsamYkmSmQW3EyLmfm3bsO+9BVc/J9Y1vKsC193QkLUxmdma+Q6Go6tjWMjqCvY/9SUDypVCp+D4dfSO8QV0tZcJsr
# DATA 6vhDw+08ZDvwbyQIBqF0pOQSWyOnlOHT81osgU3i2cglOeFKGJcihEmxcF13xlxTzyGRliHDhpHJEXUMjNieh0p7cHQ6HM924tzY
# DATA 3K2vA4IF+pDUH+7sv6vjKHsSHmAOW4ZllVFSnYSUMAYjRH4EiCsaoKzYzkv0GW0l4LSrYmQU6Sgf3HyhMLvbPzQqJZI0wttlrHI4
# DATA cNjuS017tcuRuvWlDXT74dqmp6pEu3V+BFfSpPf6E7on9SF2uiYqqDCetLx48iqiVUOuqIzzRYuasUQMPOrfwsjPHLvTT667F5kr
# DATA J9EXxMr9naCOVv2Hm3v7e7G3FUl1w6wmXfVC7M/Su/SOreH7VG56/K7pmJpxl3li1B4fnfYed/lmy3Wh2200HBx135QJ6A112qvR
# DATA dIDACV3dYg+yxrQHHIfRBWMKJY45HMO2106+3F6aSkZ1bE4Xa6PqXDoajy1kgyQ4T4DtmdARgWquiqzlIlXgOSEnbVFe4aeWM5gu
# DATA nz30EsFxtYbvGTOhXz46FS8W8L1iBga4lcpNFOGjQ+vvA4r62ulkMqouaqD36u0lCnULFYZlltugMtYwwSEdkm+hLpn9tgBpntnx
# DATA u0Z0YhU8qwTNJ2Xwyxx1KThTiKmoPqlGDcsdRDVVdBTv8QhxgUT543h55fXKkvi/5eozeHqBITKupp6YDrzxzAGLIHGrPB7209xL
# DATA 3JqGJycU2Pws7ox7mI6YjJRlqQMajqT+8Fl81n5aBtM7FFpeOiMd5NMyjze+HV+4DVDM6dFp9+g9rGEi5g6GGq8/3EDpUlAd8lT8
# DATA 73EXkBRu8LrryYBZWERjq5CVF6nOG8WK4D6Dwrj2tzLcHFOijivD995aqi4Xi5UjBGYoFJ0S4idGThAVCokGun4HmTwHNusHgrcB
# DATA lxIPllcoGHU8aY26494QPOnilaUkvrhIO1xhxhtyscQ1biawB1zt6KNtoX4mg9w9JyJaFn+dKTped42PA7dv/FgGSzAEg0qdbalN
# DATA yP5svfFMvSF6caHegi5B9hxYLO1vyEPgCnTXXNkiTVlrbSQdVyXF7KvFnRW9ARoGdhl5ZjEBelhdqSwvV74tRJRRb9CNczAFZfCE
# DATA 2bm/vVG/9+g+FD4T09eDe9vkaFRbinEWJT+I31iqvoEMb3X1dlX8z/i4OO2MkIplRFyI3+hpQp+waigyrToeKpmyDGGw1UX4r35G
# DATA M1NdZD2w5b1Ocya7QDOla5JkYdaDzy5m8WQSpspSmBKXBVe9/9W43zncy/YvriKYSsGnFMeE7UYB+OsSGF7RgqygDxcvAdOT6hFo
# DATA atQylaGpev8cGtTObI2CvJzZus2gIiq3TezCjWwiZFEbUo7RnjF5eZVP+nGCoEIyqW9lbXwyhd26g78UJPQdKAxaLbF6rVbReLMi
# DATA 6LvV5lcKsYpwB5ol1OVaI1b69LKGgSaQFnTvjwnKZ8KXHtZkaPvLdNxVfLk8Hff5F74NlAGYHE8wEKvU2a38KfGqIuiF4SPwJlnm
# DATA oFVkXtOkWwa+o79RTSQbuZgH8igMYTY0M2amXAbyFaUhCre2gyow6QBjSJemk73tQBSjRI/IgakJd60psudDj1iOtXdmpyGlqp5i
# DATA nWxVocGRAcUEewgPEMRQ7XosfknQpI9l8Q+UTjTiFHyr2GAKQUpxUSbQa60zPRslhSDAONZLGg78aOCZ43eTT3YHiSCvVjs56vUY
# DATA Yppl+X5WD7uxpfhFozsWJiWbWAF0BdPPyTEXg6evwctJ3ktNI1YtcnpQsrVd4IuJmiu3P0W1FupVx4Knp14Cxc+aYr4v4GdloaOX
# DATA Up0mA4OasRa4rTOoQwKAqd5eZcFdnpHRngve7M6SoW+j+WblyBV6ZbCtjA4ZeMFuX+Dh1RvWHNIEMAl7oOecBf5mEGZmPyR3d0cv
# DATA ddfztWpsGlTCul0xfJmVKsuYSNB4xHhfDdA/C+lQJNaNE86BoRbPHq48FI3Myazw9xYWnTY7eTdidrP6AK46oi+YLrKbnp8RzeqK
# DATA deJ7IPrKGTqlW8X0fULulZTaHmLaLD/K4GFbvLjC3tHHsw+c5Nkl/FGo6ZQmisZSM7tBQwRIu1sa5C795q9jtbT45Q5VoxqlrZOs
# DATA 2bSUS4StbJLTmFtC1BUda6HZqNXCLrVasA9bLe4RrHHSOxlMEVixAB/b/cre5v39+u7DUqS/v/Nox0w0T8/pT4EqKEWciuVmS9zE
# DATA zrWuxfd/Idl74crOnyQu7J0nglbr0Ip25QQNy/BxdzTuHveeZvh/2lC9VppeBWqYKzFmoHviKpxgRnQX7TldqhE9uvzn6PLPL352
# DATA +cnl7y+/EP/9Y/TigxcfigfPxddPX/yPy08ieP7iQ1Hs8svLjy8/u/z8xa9f/KMoCr//Jrr8DH55ji9/fvlpJbr8f0WZ56K6T198
# DATA CG8/v/wY6n/xgVUugv+Hhj+9/OjyuSj5xYtfQuP/XRT54+Xn0drOZlk8/VLUBS09fxP69fMX/wQViecfic+/Ft+eix44HX6OHRb1
# DATA X/7h8k/4MlZQcW/ZpMNdW1+v7+213l7bfMAT8m+iri9Fpz4Rfz+D2nKNmxv9M778R1GeGo3M6l78Cmfknf39nb2ynpdSJIp/iaP4
# DATA uajyC/78K/GcXvtANPjr8Ow9h9mLzIlypuPFL+UA/iy+fiBKwRL9i5g4Kgad/Ux135qzF7/05gxd1ltvi7lqPYTYnntgMNr8/tp+
# DATA Hafu/0tZPByg6Pfv4atc9i9gBsRDoLznMF6ysuDgoBP4yBjk0t2lJdH1/0dWK2ccvz8XHRcj9josDZK649hRh0S/vPzti1+KtSUa
# DATA nIcsI+weThpO5p+4V7/F8X4iPi7fjb7Xu5faMR0fEOhX2tb5rfjwB+jnz0W5T0v4Kzb/ORDmp/L7c55GJMBqBPrtpLrIPofdp+2z
# DATA UR+9Ab3OIYVy1yxm8X9RC6JXglR/B8Rj9wwb+0TM5s+x4Q9EYaxLrBu/+jkv1+cvfgWU7laANPpnHMmvLv8gqvkjzkR7OhmavbxI
# DATA Z8qSDaILlebQQn64/FdRMyzTc8ElPvUYR2Cn8GL+ASkQduIvMra1+Pg/o8vfizX5GdL257gSn4lSXwjy+fTyd/gLtf1rYGeirs9w
# DATA eSWVCa72S1Gl6AL8Kn4TRPlhBQ6Nv/nm31/ev0lfyEDnX20bS+Lf3dVV/Cv+OX9XVlaX78pn/Pz15ZW7fxMtfR0TMAXVm2jy/9D1
# DATA v3Hjxnp3PKFQ7G7ETkoghXNeWW38Jt1i90m0Ky1x0tGLwiQwaLt3hvdZqQ2W36ki0uXJZ3B/kp+HyQLGEYE1p987jPgxXC5kkbGq
# DATA TIuU6sm5+ihY6AjuFwtUIUvHskK6S5csw1aLHialCG80rOQWV4FBkvQLN+FiUEKQUw7LPW73+nBvYyZdi4Uk8gnwSMHrfob8UPLC
# DATA nbq4CADnFTz30xf/nbktsGrmlSyPgbCAB8eXUFCcjCSyWTLcp8hsRRMfQlWi1Gd4tD+PXWR6Q+AWgy80Yh4J+CHCWCCRI6RGq8GQ
# DATA xGWtPZrAaIbTCTwki6NCtb5juL0gjjjZBY6Gnawscs4MBZC0K4RxJZ0ZNQW2Ru3euHA6TCYM56F/KlHyIHPpklqs/AHJ+0q+yfYW
# DATA 8Tb4pvUeU4QQXlaNKousrhEVG4j5eJ+zXrVj7MGJ7QjxEsXJPKKoSfweHwwOxgdL8UwVLV1YUPABIuEjWsqXQqSIUJgD4RHEaRYf
# DATA heyB94VPX/wDEAMImB/hK4JK/DzTIwNJAkblQwAsL62sRjfxz8wO/7tPeywaMAWrzoMIIjsvxlaWYidKcp+aoqWQOX4BwmX0sHdP
# DATA pfrb7bY76AkVJUOXHcHSd38yBfcYcA4HF9ppwpi1EsUYbB9AQxVFAC0idLHG+Am8OMVTUk0cnoPCv6gW2npKwSzMB+Knd5a+jca4
# DATA wRD8HOAT+mZ0B2hSeePuKjrYIKNQzcpRbYta9vYeyGiTJOpgxirENO0liEkAvkITxs1/U2wTUBOJhRz8tDseyqwGFFzC5WnHqoRV
# DATA h3Fn2E0I38DcNrF0hJw5Etg74pvefPZYcgYbm6g8HqcMkhFIjB8DWwQqcmTz38FeANqiG93zbNfN66hf8QGYB9zlgbOiYHEhPWdo
# DATA C7F+k0G7tr3nOtfq5ddpjrWy78BwDwIJn+6ZcNX9CE4pY0YFNxBPnuMV6Ll3N8nBKb+WXnBCKZIlkj6RAIgPYBC05Af+TkfkT6WB
# DATA 69UI1knCMCTR4XByGu3ureGGra9v7K29KQ4oTpFzBi6C+OvZsDPt9xAzx2BXo+lhv3cEiMYeEYifBBuz6CHEb5iZBWoaydfFT5Ke
# DATA Rm1IdULm3ySpyjolv9QOx0bnXqk5jWTuyn/zdBH63IDjQCzDl0L2+RCFnQ+lbgwVdiGh58XPpR8mmGuDE6V3C1rWO+Ql4MxVpdMF
# DATA QabgpTISdVWwGCxyazJsJaLgoJMUsEGZHKxGycGWm5B6UhJGZTB8UpC0UZlOjooV+CZ6cTYqzOBdKO99FqHe7Y80C3zFDwl+cFf/
# DATA J7itf0Hqzecv/hFVEh+8+I2dBSlwBqogktH5bIHLsHylyV76WL2aGMfL2QVTlsQQcYI6FmOoI1F4SEbh3AhOl/+Lpg5Fpt9hpxJH
# DATA 9kKOomQvQ8hSqh4xwR8IGv4ctSJ/jL2uB3yCQ17AxgueHzDMGdB1IYYcWUen4sSpjLpnZD/qPYaEnfCVBZR+R+ejMt0/sBbDekJ5
# DATA KGWri/CzBXsyV57iy/8flV2f4OH6iSXogQBoy7OmSOjOqXj9T3i5UbOKcqIhz4oBSoT0kSWfUa/9qOGA2cTGBwQBUkzQT8Wex0ki
# DATA zuCMuT0ZnvWOuC134lQ9li2EzR/5mxVDc8NOs1bJQCzEupKUqLmRDGTjLFY26aWHknrDHjnjdKPQ7MLokyTLy2RIMvEpoQpCUiS+
# DATA oIt9AvrOEezxGkbfkes8whAf957W4sqkn5TjwGoiXPIwqRx3gPMXzEbiJ4cxGpYES++2z9ysWfCMDZfewIwSx/1pcuqEAUJ7yfng
# DATA qCDLiDEMhgUjmnuYKJ98WnQMcqd9CZGKfWMIyN1QYkxdK+bRCjYvKZx1J6fDTolxEBwEPjNFORWwostkJnLjRghP/Evh3dtvrAZ+
# DATA Bn4W/Zdoabj0+utZPHZja8/sc1XwAnGU/14ZO4yrH3DTza1NxTgitBFIWwmyhbviTuVgjpmqpAohrbCroYYUkxhq5qvEOuCkH5wU
# DATA 4kZnkDQPBvEtHKbhnSHXq9vHjNSQBEO5rYp3lI9ed3zWm1DofeEZ/NI66g+nneN+G0z6ox5ZvWMEDKB1Iy8EVYgT/tC7J0dDeo3f
# DATA UkuX8qpMAUH9pIQTbie6Z5zkKNA5EAONRBTmaIxqlTxktASSnyptJNt+jO4oYkaBxfGXMX9R+TuokgomnJiVX+Lyn4E4lOGWqEgc
# DATA Fy/+gQT4z9HQi+fPb9kA8gVf6AQNlpX67DlZMqFI7CDDmXB/cqwMz5NbpPgXJOlPLv8gGgOL1QfaAPdzPPCMzWC1z+zuKiFEFtul
# DATA 2iBEt/LjYW9QOI6fvXcB9vPH4KVPrigla/pldo8Kwipi7l3mNeBsbkhtSEGlSLKdHIJgSAlnUzFYwWznR2zFCAA1EoOOYwMasnLr
# DATA oNy89V39pGKCRzafrZQgcSjWNlt8SVPZ0qbRPP1UcAb0b445QIJ6G9/Cv7dijIVAqpcDMdPE4mr3E40Oap+5unKvuPy4+Lg9Xuz3
# DATA DnUq4EXxeNGSC9MKGbKizBOkuCg1fUuu1C0MAIlvidduxX4ciB1GZuQdcrUdxthEzQmpo/NrTxwfsehWDVnKLeBiRN1YbTFvd8sz
# DATA EycZTkzmXcMMkpFu8bRH4DY3lql+xEbA2nWKvgAJ6zwq7aOzbrlBxNtsKMRTgAriCmfzGodoBddBl4c/wT3xQ2R2f7KYHfeJxALq
# DATA rB9frjXaWCJToz3HZlI8EK3PH+MV9dNobf1hXal7EzR6i8Ns1D0SF0SxiKQzedo92sOkNj+ZDsG/MQKdSQd9HY8mpJtJTrv9vvyd
# DATA 9CdCEGyP6BTDgegYyYMDoKED8S82Iidv0MMb5rPX4Nlrr3EPDfqg5FTcYf4bFxclLdyKZRChnSA1bjwa9CZC1tgwIiF2u7Yhbf/B
# DATA nnlHPhisHQtZpsYRX+UhiIhd9rCLOFyaWzsY/KANp0WwLPImqzMckiP6sw+BBEJISk6Hotyjh+3kvdqSkO4OBmr2azcEo6M5vRXf
# DATA OAAlER9Ud1dXrzBBuHlyTY+cGGNSxL4Sk9buw5ga+1CTeGt7sN4WcninPa7dLIv/i5Zul5bvVJeWqsCnrKHvCsIS5+ZPu52Nbr99
# DATA vtc9qt2+C6V2QCmfwGWgNhFnLNa/SZbNJs1ut3PvvIadT9TEOnMRCI25UlRMroAYiSVBkSwjVOmZcoYCOsD4C8A3IfXe5FTFao6l
# DATA JGv4qjaMUA5TKy2+st7Q8mWlUx0DWSjTmxUmkjBUoIoag484aDPXxciPArmlrHH+j1Km5eDJmsys7Je0OP90jJPivgVKq1E4tMRx
# DATA R1UTbrgxu9qudkVal9sVS9/VrqDGq21HckOfTB9Yz115dG45TUtV3exmTFf1+do0SMho2riBtitSGBQ18y20XTFF6HDFTngqCZrm
# DATA SFjUNOu/8jCIvKtWYl6YN3Voi490EoYchRlM0oC2JhfnCsEq+nfFFJLhfWdLoq9G3+t2R2iplPhFkTyK8cYNOb0HR/0poJ1H4Jlx
# DATA OJzESdQHNAK+kCQVP0t6I570ZRApb8uqMZnWbqZgTx6UaQyvaKGgyFveKgv70ixjp8ukg4CnyQKhDCubSNA1kjBP+kkgnzvLL+Cn
# DATA RIBtxkhQdrF+hT6HMJ6CMguZF7588Q90fXzxP8kxAy+YaJyHC6Y4mZ0UQOSGLppsWJ1pFt80f4KeNHO4kc/w7g67V8PR7XlaW4qR
# DATA K3lfg/X9xwRYgglcWUVGIpl4+XEPrisGP9ApByUCSTfqD08qjst+fPmvhmOLmNGquEAZfo0Iyadzj3ap73rkrNuNTZcYdlhEF5vN
# DATA rc2SdqgQ/8/mdojYhYHUjFRq6U6Xy/8nuihOj5+0Tqbtcecr9ALM9v9bXrlzd8X2/1teur289I3/39fk/7ffBdt2e9zrA+BDAoYW
# DATA yBvKOESP3v6BkGIxmy4fRyXSv/cGlHQWLBFjSjB9nuUCeHw0mPTn8PdLTqeTnnqB4mXm8wDk74BdJBVc6LBDEV4z/ObI7S/sHScO
# DATA f8dRbvVOttdFd/C49uzmzWEikwSI8/XBemvtAbrMrxsK35l+drvk0WicY+Aj9jFZNV98ALdtHQHxqbS5YTiG+O9v4KF4RSzrm1GA
# DATA nx4LoesJ4FRdfgQ+MhhP8PMXv45n+vCJOWsZx6HMByIhCE97aKY0JnkHbTcWupaN9MvWa3iz8qQtGLSc7DurS3kANenNCSirB9Cj
# DATA YnpCgUAjy0sezL7R+X0qVX86stHqdGXv9fp9F0hSt5JlTrMNaXTL1AomacdJ1U779JGtnwZTLFpfP0QdOpDD5ypASJCJtnC/hCVP
# DATA HDNBSx4Y1cj8bdaPI85n7fvrMvaNu4fD4aQl2WlBTFuJVWRHE3E9EptMSDTDvpBkaqxy8VS/ZZhrWQNIQNNBb1JLVdB4LyI+rFZl
# DATA acqjdq+F9j6z/DByUiC3n8u94qw9fg816/QSob4QWEbMmsd9RMsT011GB68fDw/FBheDBmy+0fCJeKk/TBKYvn7vva5UVIq72GTc
# DATA HiQ9OPbwYulqHsUsvrzakTkBLF0pTUWGC4Wb0Dm9RTfErEkdIvRHqQpNhVgEeSo6PcrKOjmtox9FTab3oBksUlqrg0Gq3tCu0dQc
# DATA Aqgcz4qo5EbEOXPFWdg+7HcNLePOMJnUFqfJePGwN1gcn0Xl48jrhtVMmooOEaHKU7gAGWo6Q1uJHvHGhoophboge7jqS5WYV4q6
# DATA HNNeqmCec2udqJeQNgKFJtmq9Ofho4yCfKtMnDNYAQrl3Y48IEsRBS2LrnEYQldMn7iH87cnp72j0xrJTBX8UpJSmZk4TLxOyIKY
# DATA fYqkIT5KsTbxo/wEIIz2mU44wcdPRCFsoRCLL7aZQTzwTnCu0D7q2aG5RnONfE4i5TR9fzz8oYKufAkcB5SIZJpAXnGacstCkdEu
# DATA 9zOjxkB9Id727yGRih2fvuRo5I/ZR0rwtDel9GyE4/2ZYoEvv+A5lLYQNb38oCzmyCoiiNItJB7ZKyErYw2JKjVjWBzh6HBt6Sj9
# DATA EQ6LREv1EBw33cBimgvl+OEPpNNL2uOzFvBf8KBgUkWis8/AYugQZMhqsRkj1LQFjr4gdimz/jXBY2T9MpUcyBagcwMVhhSCK9Fa
# DATA BHKc4GASJXUMqKvoxwuqin7UYwd8g2V0XMjbo2G/zwBL5TKextg34u3lsmA/RHM1xIXUjE78hicMpBUZCeo5r60dHU3H7SO0XSyD
# DATA tow2js5GLjlVsxhMnSF3mvECLITxxqz948k2hkYTOyvufWdivp6cdgcMNs/BY+1e39Bchjtj9940qWZwiZy7OI3k9bZFt3D2Qv6Z
# DATA 2LyfQvjrRzZtX37yZkT+SejT/EdpgU0VYZAf8A/y4ZdQBZhJwSkaPSAtMFq1MwpFe77MI4mxw3APAEKdsul85RhtOZHIgu8yLcVw
# DATA hxAX7Jrq0W4dYK436ru5wL+4GhpSUuGvjeVqU2FRyWfV5SaoXQFlP26SHtH83WSZslZmmRQsxtUsNR2z+SzRVzu9Pb/8LTq4AxX5
# DATA lvHPlJa/6LnxxYti2R0BHXwIKv3h0XvevQwc4RHCZMA3SPFtu7W+W1/bj96nL7sbP9iVn7e2395+8GD7B5akQuj9QmwcT0cAhSPx
# DATA SY7HcHtxHFsRK98BP9nc2jexT7KxUHw8FJkGQL/R2ry/5Sptv9c9PxwK8WhT9rRQzIZkmatXYYQWY1bY8D37WgrLZMwZKMDEbVM8
# DATA LMB/SvwEgFVa9R9maKY9WVADkr28hcGbzAywmFgJMSjgiP9hOOub6fzvS0RDePEPGHFDvDKsjYpts4e5nQzDx3z2jAywm7DJwWxV
# DATA GR1M2wUG8/4TqtV+mapDCwxQShTxX5qNgRLVlNsn4Ir4FZkAMvX/y0t37q7edvX/ry99E///tfx79RV18YYM5KPzyelwcHvhxo0b
# DATA Dzh1O2QCIiqRTmoV2Cec6p3SuGOGA4SDg7wG4+H05BQlQiU15zYMnLYTMAior2ftI7IUAPAL6jHgyKEfQe8LyCy7EBOcTN4RrLF/
# DATA HfACQoRUn8HVakLNphsfgGdY1gZsbDrui7YqY+qdbJM7W4Kf4eBYUB0g3mO0oh0eEJs4+Atjni9QdnI0qLO9voWu/kKSM3IkLKw/
# DATA 2IQbE655HxaYVC5SwogX1re39oUgVt8FrK393e0HWNwWQ0CZOh7244W9+u73N9fr9h2MQeqQYpQaceHR1uZ+a3d7e1/LNiFnsYWd
# DATA R7uQwgMSkabUWX68LFreX7tf38MQKdRicHaXzvDJABU5GClFSSYZhpayXsSc2vOcXwBnjt5ALCWD1vaO5S9HgpwH4oXiwsO1H7Ye
# DATA bN9v3Xt3H5s0wuaV2pZSSI2HJ2KuE86OM5YrLQgKMBQRzb4UdR/r8BixK3YgfDI5jQ7BxCb2kZiHEZVJSpzdQ8qlUoxO8JrcfhIx
# DATA GcpIcNhjdH8jiquBUrPVg4yP+ICVUXTlthNsWHlU0cMFto9CzOYVX2S1iZFOkLUz7MIh2pNZzGUnpP5BF0pT2Bj1nXRlIDQvtKgF
# DATA 50Qn9eEcWrTqhCMPV8xux9fcPEK68bP73N+t7+3ZYrczYMqRItcVVQpyXE7OzcEQ1GIYAQr/KQTu37Iaa4a11YAlH0A+3xpO3gZy
# DATA cKLJjAqexThL6J9DmTXwL6pTu501wPgWPYIbNVISIKkjSDpDuSQGlLzYJ497Q9TFyQYaXHtToRfAS4JZiC3VxTQ0wIMEoSZSGwLA
# DATA geTVJAgWzIfaFwo23hMhXyYKqYDWtAIG5KcFbAkiaK2nslNFf/QNYxTNhiwIrk9n7aeFpRIuRdkdi56ZZtGrskKchfpS4xm1X6uJ
# DATA WulF3Ma4huCUBiEKB0+XlsoHT5ePD56+fiw+fPu4ySnTsGxR3EFXlpoL9iB4YaDfhcDTW1HjWdzW64g1AYw+MREqKL7j34tmsVFe
# DATA Wa26bXAWwjXKMi8qWghl7sOchvxOyKeVanG5G/l3VR2G4/MC2zEey3ma2nCq1+B+mb1BHZ5nbFT7hqHuFKaHlfSmKqb3MbzTkWzF
# DATA c4eKnf2ktBejfpejrfSEjU4RJp29P7lIzBMMpzwl6FYdsVmvz1U9KzdkGwDf8EwWz4esGJpoLnEzx6KOQG4/OKS5SmtTuv57gNVK
# DATA TF1wbv023tblY5q3Bs5btRlM06inAN1RCrzdk+lZQVXawAqbmXUL5lCYySOKfqpRdM5QnahFS9Wgy4e7VpwJrI8mRbC8KJ+5Ti8Z
# DATA 9dvnURsj6tqQmyG6sRQx2MCNiut/kE2yhlegl8pWiKoGKevDwyNQeZBswlxB3iYk61vRsvxhXUw98J1+d1CgeQ1l8EDS3ZtgRg2r
# DATA LCeuY/LHCzY24aZ16o6PiL8tLy0F3iECoM7dxDKLZitulxLjWDS2jH5M6Tcks6yGWahTabffHiWQ4gRXS7xkUWXBaOdYkENySg2R
# DATA PPQEiDDYEzy+it4IICL8DDqyK6nLaFc+Mo97/0i5EOz8qC9IwZKHDCdLqSwWxEKMXyJ89IcnzPTZ04HPXMiZCqmKAhk5JVfBlBd+
# DATA Tsi80ZWbA3S8VwheojpdS45kbPOlX2MZ0Ew3o8Lvjzth9eoPdre3HrwrdaqWsrX+w/UHmcpWD6FAiWLAJ/0smVWXsaryEJQLnYdb
# DATA ghV95i6VXrwKwRXJsEv12EowSn6/+hcKHg8ADsgyVgLdNFQEMSNHfUhhfNxx/aAMLqVVq8cdjuv36bKF1F2gCxDfrSDOY6KDQPly
# DATA RNJOIW6AjEB59SbjYzzB49feLb92Vn6ts//aO9XXHlZf2/v7mFz7KidndMajGNFErwS6h0DKLPhGTZGXRKwiauPp5Lj8BkSjwsiT
# DATA WsxuHlIG4T5JzyN/WIzGxJTWNfanTTS5qHJtZ6e+teGSYqqDlZpu0KhST6uuA3zK/McMQU22IYkrrpTTkEdLeXbQj8W8NYsbOIRJ
# DATA AuIeXJmyKcxgYpR3TqJbeaxMbovUKcbJSeWEzAC/3pniDQI/WXyW+VX21JjiLM2QVJoYo0N3N23xuSbObt3DQaPyaGvt+2Ia1u49
# DATA qMepLFj2xV+aWaav3Q1zF0i619+3ENM+n6PhWMKKYNCTvcpnggcwBBL6DQJmBpUL+A06TiiVvdbm3m79fkFWIrE2UqNYcsyivgFM
# DATA B0dtumiY9TPUh6XYso1y1Puk231PCjTe+2X7fWeIoJ6qyXrgtlGwSwdoNNWAkz1iCgbGFxWGgxy3WRP0R/wXjMkTdHorHCLPbqzQ
# DATA hUWVaFSh2FhIbR0uAgIwFQLXb66HwcPSWX1Gb7qDDt9kYJIh22xhHJfhHzBqQDSImjcZlD76Xv1d/Ckmz3M9z4fdk95gkFLRvfr9
# DATA za3cVQF6AfUJjnwE9NC1g/INfyRPCyEXfEf/Kp859MoTFTd26xtr6/v1jcjoQxPPYFGiwfUCtlOR1Rfi+iN4VKIxraw9z79KQCj/
# DATA HmsZtOj22qA8JvL6Pa8CQF2fzNzLteiZbJEyd5YUZ+S8rPJrINUeizmUhdDgqfKRvPSDVhmawtyJ8sfKSX94WIhvSqVGo3p3FfRF
# DATA WEiVCracCAnFe/v2ioYOoyZB/OTGM7QJCOJiqxLwHY/VGWZWfIeuPIYYj8d6gN8Z8w1uJGTWwCoaxuvNYvHaL8owF/oMMqTxXjdr
# DATA SoIHUihh8pWOp5c5otJOndTzKuMYYnyOSW8w7S4EAl2MFNbp/D8n+zRvR4SWirRZAeYM9yLB7X50kNwsvFXtPgXj2EFyq/hWgSFh
# DATA Wk0DPaZ5sygK1qBw5WbxW3bWajDWVB4Wq2Gdj+asxH3eBzp5Ikj9feQr77OU974OjHwfMJbeeq97/j4cmaAkg5jl95N2f/J+J0Ho
# DATA ABhMY7mJLW+mzLLcYlR4pWl4vGGK7oMbB3FcDL4qOg4KEayhGP1tLVqtpgYoOTyV3nH3lCdIehuGqkEUkSFoMwrPqP+I/oSf4Cfm
# DATA 7gG+QGwADyCn6xeIGVkTT0sS6YVu9MZepPMG/iifemqrZBxCTRmDwse4VOEX3uqdFQvt6eRUbPGfoipREEqjWmsScR0KAuiO3xcL
# DATA 2TsqAo0d7AEmzTg+WDbqNg9Vt4WY2xCVNW4InvXWwaFFnOL5Xn19t77//s7a3t4Ptnc33sd0L+/zsdl6S5yb74sCG/Wt/c21B++v
# DATA 7WzSs7VH++9s727+/RqkRSq6lXJjajDFxo8OxgeD5q04nm8As4WKxkFysNe8+ZZodZYo8/63inEpVTjI6sbBYff874xBmhBQad8P
# DATA Y5sGsuovACyPeL3Jf0Udtyrl5s3q4iJMXbL43WrzVpU+NW9915vD72b3/uny4UGjsVR+q3mzEZUXxX+/W/5v0lrkvSchvY5O2+P2
# DATA EQRYIzCP+ib2E5YEBan5EOIjJjHIbYJJ6bdxM91eicjH0frhlVq0vPJ6lsiqBLoNvi5GnLMzoajvdjIhJPdKtH/aVQpbS3VHmkrw
# DATA HCGsdnSrqAAMH8uDtpZa3vzEVVh+pMy9E9INwxsAOSI7C4/k5wu+3PYBsXfSUo4oLfZTKWgL/C4ZwaOz6QS8j6MH+Api0JegnwPB
# DATA jibYYfCeICcB8bU9IeD5aNI+MUzvo2HS46uyjvYkkWe3/nBrbR1STu3Wd7b3Nve3d9+lvMCTyVl7sKhQb8qqu679LBUbTdD5ovMd
# DATA aFN1J59RfLf+oL62V1fRntKsx04rBa14imUiJnHSVU6EVDI9BJfaRWxx8Zlu+GJRegYt0lq8pdw6Wui6UXvmeulfGE7whFOW1J7F
# DATA a0dwDoFaBBw4ICAF8FEfDzrc/C2UaEuQuV3UW15nA2EVBPLyETyLAzG68SNBheW1E86LrZfAvEfEF/Sm4fjJ3jsF5eRhpMwAIWzc
# DATA TUbDQdL1bqD8nGSilTt32ZMErphqreH4E8XBKq5LXGkBceZtNBOo2CQq4xhWuXUB9fIqFCO2Ao4Rq2FUj/YJKrU0JRecVkUJPvrZ
# DATA V8Qh88cHHcHT5X+AT7ZPnGjNsd1mZ9w+BltLL8H6MLWmV2gkTnSZmtoqeZWBc14HGAt4oVthX/yMGZIsSeJNNWUlTIEoPCvWpIgj
# DATA F/8W3xLTY9Y8YxDfr+/uCalBKd/GeO+eTAXrLpy1R4CoyvVJ0HPI5KVRkgbnBXgJ6HR59fXVN27fXX2dLBnwVJxEWOVV+sJzR126
# DATA FRWWSkWxDwqrURl3B9Wrw2Ytd5pqpsUmfO0K+nSjJnycAijMGj8OEMbtDNi5d6xdjLjSElU31zTs7UMiQqYqlv+N3Wsh8oeJJv/m
# DATA NdviCcc6eFrZk2IuSgWlNPLzR482N/hVFC/wY86d9V8f1ff20/uViEcj0w2lJSPmz8SpI79xklsFBVyd4f3GDhABJ7AFA3dbfLdN
# DATA ZGLMWbqn/ArxR1t7a2/XWztr++/EVo/y2TVlYc+q6Xv16TlTlKQny4BmpWeoPXbRsHT5dEAsg0hUVSVUU7mWTKMh9bmx1HSUfhQs
# DATA imY5Mz24eqNIfH1tZ6dFVykUq0MYX+DpXItoJAyfZeqTlKLGGpsRQgF6CFvl+iPdag2uEMeA8Pns7uqF1DSwhsEfklQEIEwu5QEy
# DATA AGSZjVBp0LveXskkooebe3ubW/flBPCpDFoKwHw9ax9VBt0nXJ2C/y1F7HVbku7XleS0LSQPlMY6vRMQ/YoB37F0ui8J8Z2UrlVq
# DATA /sJB8ZYVAU0VzI1b9PIY8AoZUl9iIgiyi7FCBm9IwEFwD8RQbb1y4LyCqGPsyC44CWMCFuLHw/70rAuOwA3LRVB5RzbwdVJF4SdI
# DATA 3kQ19o6DypWCsQWwJDNnyuMED6SMhKCJ6PrlOWADi8lbu1Kg+G7csrPyIK/GRSGVrDSLTUPTo7ahWL3zEVy84sPewIR4JEA4ZjZF
# DATA DfhY9Ztk9+oWxAmI34FVXSyEvBdMLwM4KhqyI81Q9KZF79xU6+H2o619aPjtB5vr+4FkaFy9Y7jD1ZN6L9lqiNLto0UiAhsNyClB
# DATA vbvpJa3yU6QlUE95EXYQ+/RVSS4Fn3Z0ERSr0usgHAE7WVbRnDtv3ideOk4YLiuJYtTE8tcLH/AVAHe7nRYfpHgwdKZno6Qg7dHF
# DATA VFQLDtguzMB8BSWBuOIDYUOu4qhA/AX1BtKtU6JbuFi4DiCFD3ib9EAxYWLcqgAYDn6JyvfQ9G4MjaIrQuNCRxCKiMWXzNmBn1DH
# DATA 4XUKwDug6eGgzJ4JBwN+hrC0NhxvfqyLEOnqyIvFiAM2Shx87i6tlzpSYwv4UBklwo8wRJDs1xWGRlwuD4ZPxAfuzdw1jWmmUmuQ
# DATA lwIESBESLOjkJ+csMBqSi6EBAgBcwDzrA8c6V3lPBS/EQ+1NSXcQ09nuRBPAjqFjtdsWRzZOt9IBpYqYKvFA+sGZkYbAEjWlbPpS
# DATA AqbE1qS2AoxKx2Vo6dEEe80UzOQznnFxDnRNuTFLXOOO3V6JvlOzBaBatLr07bsKs/xU2xRYN0o4xgdjhNhBfRC458fN4l+Q3CRT
# DATA NvgykvLRRI1UVcVkt1o9sWNbLdGF/jHZls2IZfGwkk52qoi+4ug3zHuOag5FLmzLd4Q37hFmne65Z1TWftzlfnuqCWtasurjd534
# DATA BB2yTvrSjt9nNGjX3F67FnfOJ+94u/dkaBdDz4IQAF7aFOHEhv9I2c2plGCtsjdh+AmL8La291ubW+Ii/gC8wXTTUk1ENTdi/h6A
# DATA 6fBK6GkBhy4mGKmmBDcA8z48O15M4c6BM30o45S8YOLEEuV4PgCZMWLX4Okk7QORXBapv3VDtsSUxBmgxL5+Y8TBQCmKuFhd9lZW
# DATA If0IFM/nuhVWd7iTmrrbCjE0hePDpXHDXMKTz1PxVS+A07HsVWA6ttwQ1SY1fBE1XaMvi7/VNZCnEzlb6WPiCKPaouV3DQlxyLEA
# DATA qnAcmVwnD/gHYHH51gaqbghxHUO6wivEqyTqtOOAMMxRzNm0ixcwGfBIFzwj/igq63fNQIIlUDy+vrKUEqcC73DcG7ZYk/GT7ItR
# DATA ExS6X9/dfbSzb3Em1WUcmaiFYMeFBFVV/QCkcDOxgEl4YihmUgMerrp3oD3sBFQzsQMwPjtAMtw1FTBlGRdHHJxCa35hHFd+eDUz
# DATA 0aPT9sDnnqgzRgJAZA8yIYDCuH1EmDhBDiN/RJ2pwTjTgrmy5LqdDXAQuPdo713P//M8FEhF3sP+MCuAeHkqxLfeT7vmDqRxF0OL
# DATA EaplA/+kuXSmD8RwdSafTvJRNjd9i5wNaTmIMytaUofcvCebDlVVwcXyfiFRlowrh5DZT8btTjfH2Z7O4ZHhBDmVGBoqIcz5p4EK
# DATA iWL4pNXpJYhbZkEteQOBEELZT2QX0CCR1ll7IKrrkM0LiXXmOHbW7tdbDzfv76KLCQ5nc9fiCal7AL6m7AD66Sulf/Ymz31yzt48
# DATA hjowFMOdEp/jn721jLM3+LJmmXhwq6/pXl1zixwOg5Dtzx7YFQ4suwLn1PpOxqk11/rnPzGUI5srf9FBAQF1FGav16Fqsh5jcata
# DATA 2Nb6Oj0rZiyiMSeu3s3ek4GIbSe/RirFpqhSCIsxE6mQdWplhHkDMEADwNCE5jixpOywFlK8p0AMtWqLKlQ/MPrSw/ZTUIIBDUAB
# DATA Vz2HL90D5Q8q5VLbY5A6OFW02Fdi6RQyZXXH3D486HViyWjFIxAd1HliaZcsR48QsRWuiFVlEd4MwUxcF3f3WyqCiOWlmh/qtBB2
# DATA 91QnS05RPVBwHJf55lNuPrt99+KAC4aiuuYg4ZQtbg3YCTSRwVAAUGsLC7DIlqxwRQHh2m+Ec7HmKx9izqFcrM64YPrHWJ67Ixn9
# DATA PRAD0I8w00sTQa3H4B7oqKVkTFshJ5UW3QpbR+MuRz+hRDKbWVJ0HiKh6IA/Y79Abht2Q8y3IXzqtvsFLCXMAhrqGtRkVCfxvRgQ
# DATA SFIjDHHTyL1bM6dPn1wK7ttYQkPUKIavfdcsuqrZ1/KrnAPdl2ZIDrkWifelJN9rv0e8lPgWOjyUGPYyPJkcowIRriptPAG2NtYf
# DATA bOqx+elX6cSVqkrEtQGf0LiZsZroD8EV01qm1Yt70lQuqM/N8EnoyEY3KelLWCY4B4cCmKBOb1Az3tyof3/r0YMH+AvIBXL/Ub4p
# DATA 9TUkQry+vLQUlsEztvX69sOdB/V9PPntrZ2PHjS0jJQndKb0OeOoribh9I5NJhgmJw6QJ5iA2VMkw+XFZymCXEmwwv2+vVPn/R4U
# DATA OJgzGaAezQAeUI49Zllbpp4+M1OtHsb+CVy0UkBGUDd4d8lNXIP5AFqk3eRxkrre3j8+8Lqnc2dxyq7Enpo2JjWszTD29hJGR7cv
# DATA K9CFpt5Jd4pGxiQE5wkq3aBFn+AAn6cjxKCIbgUaoKffbYseApzZ4Xj4JIHkxKy1AOgZoIBJt39eCXPLNHVI6oU//cdcVpZ0wc0i
# DATA j4AlRkyXsfTVTDcSaxcxbD17p+TQIoM2X26bmkGoxew2cchoRbRPJz+P03Q85shDeEebBecMES2mVRvUJd+8yTkv4/ZjMXh0c6iq
# DATA l9i1nJ1rVJe02w0X9C+yCtdMFHJB2AwZiyblwjT7Hcl7DySbckPlyMD8wKM2sjNjIsdWq9AbDLqhoFx8jnGiDHdArtLS0dq14TIO
# DATA KAKWl3wQcgswxwXJgQm9FZBbgqK7i7Ct++ngbIvWCogpBXNDwoXx+9a9YqZWLCiwyzxk0LAQtTa3U7RM9vxlnm7WNFtUF+iUf7vh
# DATA tXyKPgNYVym62QoHuOqm5u4xt/8A75fWgaa09NLXwb970y8tdOUvGTdxHUuBjial1Kv51bXOKWqXWew1bMiepcu1NBQvpc+8oqU9
# DATA q4OpnZuFLnilASjHJlp1cOeRq+0y7HxNgfvEVv0H9V2noVej7UFXYeqioPHjoRhouw/8OJkeH/eOeujYBXF9MkYRQrRA6wCz0hYX
# DATA uNNegqA2Xii6CdRlcjxGV1B4lBJmoZqfhzGxWzBdDXCBMlAui9UyPuHam6kh4C+P7JWN8JXzzpBSb4bSXXm+0oUppEiXrq9a2+76
# DATA szLrCY/pSor4VEnk61G/p6m6PZV82AGmlKqGn6mz/3pU86ZW/i9FBZ9Lxr1OhfwM5yUIOLcKzaWGzyTg61K+G3r3q2jcXb112on+
# DATA 0n5nubDJM3TWvcHxMKSZ57DSLLhwHYlECEC560hO59Rzw++mCSGkXZ9BcsVrUZxjL1h7PpuEr1lx3grb6A21JlHZSTWnOg41TVrF
# DATA zlPW7RDzZbU69sY+ldANDEi/Zsx0+PymKDU3a7QBIrC9vc/xOBYX1SVYEPu77XvWOWniEGAQc2tz6+3t1ttig3N9QNnF1HiSQAX1
# DATA rf3dd80akLAdBy5nmehMh0XSORwW5rr/2/vTzsFgEJ8euZkr4vLfdOIeyu3z0YtfYl6uD+Cr5cGQci+SKQFrGTATuRTPpNwWAgD0
# DATA ryzD0h1duaq8iRGFNYgqzBPyM1NjjbTM6mr8HDprv52mqtYgA9qUiPSTUho90zsaJqBBvEBtkDASknKHptfDlYN5jhStxze+LxPT
# DATA 6GV6pj5eVDmxzTNZ4YUK8RCv8G/hDXxxMLihQgDS+xHKKm0cTN6Aou/oq1Cw3eJcrj5yY8IFabe+tvFuPE9X5rqWXeF6ZjnYMxWo
# DATA xdGs8pWaXr0rOjqZIA2B1pFNeVE2IBSoX2bdjK7c/KvRPdIqQ3uUYhdx8c/a53DdwoxL7WjQBdz4EWWJ0XmWKgsztbOKnnlCa2G6
# DATA kioaWUqSgRJ2sbp0NvgVced/1szYyrEGWeWqkKsT8sx9cvn5i19FdJLKXlM6mHx8V99gDttCsioZR5dhxZQAj2FubBoHvy62nErP
# DATA 7naFLRRe9rkImrE5Wg839x6u7a+/E7/MKnNiJVjkf738rZ8t9Q+YKRXS6f2CUgjGMxZ15nUtj8lzlqjnmF2zhbxw1ak6H2o3kO3E
# DATA d/rJTkVUnFm9mz3Hyf9gpNFxHTZnp9PJ9i8IWwbsRCMQEmfmKAr2+iJFXL6CYSdTG/WVGsFfRZQ0vnoQhgwEEUaoYe9Eh+cUYzoa
# DATA 9gaTSrQjJgECiaMdVLQsDroTuGQHamVlA0SnDkt4vxFtREfDEeQ1U4rOTq99Mhgmk94RqDAnQzpfjmRa9CuZ7FPs8S0Twj6/GtTY
# DATA DjNNX1fmRR75k28zt0w4HPpQyhVen8LTvkhlbDJp2cJ10rNHy6i4pkXBAPy9d/f26w9bO2vr34OMKdKzSVwEdx7tx1kjDeZNNfbA
# DATA Op48O/Y2GHSIABwj/et3slrC+Z+VsdU4pmTCVr71BhVWV1Lv8cS5AW9OIvSr+YfkkqDgOiUV72e9REzCiQ3+46mUUkurHDCD3tM9
# DATA xF8smDkuK/unlBLx5GHv6eagZCXArOBLyKvoVZkeAIEBWhN8NTGVM6ANBGsP7zjXxUWcBgOKBi9F7U6H93syHYleYSSIerEYeAfQ
# DATA W/h2Wrjj2SQDdSv4KNH3Asbcc19oSjh/aCGcVrRo5h0gdngm6hTVsKrTM69am5AQCUb9cxlLJrZACTHEnLcOh51zG1cDC6kbZ8Ae
# DATA 0R10WhJXsACl0goRmGIhXicIzTIAYsiMmBJQMaCkDFRgQSyWEGIR0RbivE0/6A5OJlLiBmMWjNv1N8XX9dtJaPRP0DBNIgbWYU35
# DATA KS5eGv2ZgfHZRGXCAWjxjHAb8iDPh0zRCCsAoml73G0xWgD2hkfL+AgmKDFBJIj/3ENAYrz5YAvFdMsunntIeatLt0HAkuat+O3t
# DATA 3XubGxv1rfgih4pX3i5kNlLw0bxf3ydvW/yF1MyQL5bkiDjbHq47tgKYZjRv7AsXDpHN0T6lI0hA8CnEi6DkptD+xVQ/26zeKC02
# DATA VE1WWKfO5vX29KSb2lGJzpjSH3qzKeGdFrNxwQk/EW6HK19dBFn6nGLziH5On5auPo1EcBzNO39vKJT8JVu33JEpCvZKtB+IPM7Z
# DATA s53tvZftWh85sqIwgwm1IIGjz7kbzUwS4/oIW1qFeVq8bX/cHiTH3XG5DocbxQqy+o3fFpRR6SWCOfYmWjW3FH0Hbi0FXQZVljZI
# DATA 7rURM+N8GgiItHp47iDsp9OXYqY7hiHCQs0SEQ7nZ8J4oa+ACwTinWBcPOOS7XYf91C9cPF1b9kQYWJPX5I4cfMtto8onvKvkypX
# DATA 7tz9KyJKWLEAhoMODfsqaFNzao7/hw41ZF+aJEZbsULyke5XMz/Zr1zpbEglchILvyHv/wzkbatxvybCNmnas81cBx2ny9TW5WDV
# DATA uhyA6e7t7UdbG+7l4CtVi1od+jZ58CgFEGwn07eU9D2r4pzKUiPpMV1Bl+SuozEXnWFLyIMAD2fdMc3fgSeEC5BaRTrm0DL5XvNQ
# DATA SiECGq8oqD4kYeN5GAvQeTlk7XR/x6+F2WHLjCm4t73+vbpJ5WZ9lscoetyYyqeJVECRi05JqmEIcx0LVYPVSqDru6ZjAiuq8E/r
# DATA eIjJgjDBag/84Tm5JtBRqwVSTKsVy6zH4wQdOcT+w8+VtfHJFGAMd/AXlWkLLKQtIQMdtVpF403IT9Zq8ysF7eKIzps7qAFnoGH8
# DATA Ju5nw9FkUblsSstNsDLzpD06HQKycY1AjlE81E6TDrIBwqTLoFMxFWWJhIllZWhJM3MYMg4ysxApz4tvpv3ebx92+xm/o5ktuwnw
# DATA Bk2vANWmGb8zem9GCcal5E5wMCuXxT9QWuqfIFQVD9PutMc21iUXXXIP3XzrT+EuvjulfDfkVkJ7W8FWQ64QoBWdVEE0VLFDYXUc
# DATA 0EKaeQPfIvMGfhQTxp9wdfgzrgR/xlmX6OjhdomCTJxJAN53m+LgJ/zMM83feFazG/Go04J0syFc3aZzNcA7QleL2Jq6rmIFHVbl
# DATA tGVXZu6xjBo1/gQ+xK+9jl6bECo96aXdqooLf/PNv2/+ffPvm39fxb//Dd+njWEAeA8A
# END_REMNACUST_HELPERS_V1
REMNACUST_INSTALLER_PAYLOAD_V1
if [[ $EUID == 0 ]]; then
    bash "$directory/installer.sh" "$@"
else
    sudo bash "$directory/installer.sh" "$@"
fi
