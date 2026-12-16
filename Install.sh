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
HELPER_BUNDLE_SHA256='e9193021d081da05a596aa4e3b9e19f17ef14e6343e01ae83670be2be1394e49'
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
# DATA asgPfyUDYurMf6K+fgWf/vLD//nhLz78+Ye/bgBd/E9Y/+UqnsxJ5M+WeL0saYjf8/2P/U67n6v/0xp0W7+r//N9/MMCZRvkyZZ0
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
# DATA zRfvEhU22o12c3vDu/N+8Lt/38r+Nwr4v8H9333QzvL2P+h2v7P//23r/36GtSKCma8OXSwk4U3K/2LpoGQ6XZHGUffT8ZhqpDE9
# DATA +WGK9wjeV/eXr+dU3+LFYpaqL5e/SObqM150M0lG6muS/ubFga9Wy2Si6wMHC/RT6K/xdG5/55LBmJ9wsrd/hrdelDnMKt7z4+Oz
# DATA gxNMzqh8M/uhf3Lw8mhv//Xp2fCLgxevDk5Oh1+2voFmB0fPqM0Pffg0XNdq72j/i+MTutGcXLV4Qmwx2qh+Oq39Mbccfvb66NmL
# DATA g+HpF3vAZncr9i0glR9t1Lznhy8OTjEdpZLf4BXO8xRVFb/Zbom807zsN0dNsC8vrhiLDd/RhizdHjlRn3KyRLe0bG/lwrctL2eg
# DATA nJ5bgHBujbxeByw81eoYoaXEUYK/O9YxTciS0HynZcEo0RMSA875bplS+Lv4yfCj9lhVat7LvZ8NT/a+wtLyfbeIBj3CBYdn7dyj
# DATA 3MmyqIqLreoaYmXuKA4BjqpTEUMiQ/RcXXEy4stN6kTgukyd3FZidSrvyrZtyBFfaoAZ1eqyXHlfpPfwTaxuW97x1halq1CtKfWf
# DATA 6qc7m9bpB/x+3ti8sH+qfVz7tKJipPeecZD7C4R5CVS6OBPm6w/xhoRYXechiZoY9lnS1ZHVyqY6REO5F+OEj4gtV3PYvFhjHEMr
# DATA GOGV0otYjyjJAB1Yz5Erx1RbXKeo5t1XfUCd3TTQqNKdjYru2llHhgHvpEn46NjCfgVv/UVcj9J0UjWdwq/WTHSpbCAV2nSCTpYI
# DATA uzaB8WO1irxDQ0xpqjKPrPk/8Vv3LcYzfTOfLMc4TZfxwpxREl6LRUdmTpiNvtalvS/nyWWqMni+7CG3bcSziLN3gC0/mGN8aG5n
# DATA KoNQLRSJw2QmD893NvFUD/Z/wSDh87ISyghWFR/aWUUoMp7tne35FamgaG8MfLi/t//FgW/LAdog6nunfUd7Afut1R5zsv71LH47
# DATA 53tDnFn6clWRWQ+cF4ssXSmHiYAyC+9d65dyIaPRMWSsYBaCAuHyI17OBV4ePq8yG/I/YX4k9KkgdmhU3s5BaJFy7bwpS1IdbVQ2
# DATA auetC80WqTiUZnc6oeWeAUCgQDflYnqD4G1WgDv3u/gZhqvbu8rUSQ5U9ZRp8DaZrqa7iskbDvlgwc380fIi/r9gbNNpB6wYhjkp
# DATA q0mwoJoO5oy/degcqZEHSOew7hUgvpofZNgsDqZmLLoCb1d+plMIVZkJ9NlyaIeEA3AFef4IeKnW2TJN/Qlm2rhUkpd1+roFrpNR
# DATA XQTWJQs4PP4Ao3fag/7WY3AlHRXGlxlb59ywZ33cORYxiXviXYWtWLpDW4RNHav4mzBcRdfquKPrSuHVc/XWxYP76vUsW83nlI2q
# DATA dpSCu1L715ewDJ2aycV3l7XlUDnarRrNQda3GpKFFl047lZ74Y4Z607JHqv0FD1Vladkv+HaksKtTxVySRR1tFO+IY3dD2ZerrAV
# DATA Val5bqqcUgH4VE4hbawcibh65oTo5gWsMfw0v/1T0PBrfypK55+yxvkNqJw1OTr6CHHoYBeBopo5BVlrYZGLVWgkIspIbZHNoXcA
# DATA OZd4BzxMF9iDqR7zbeFWObMu3JicVOWOGRbMyc7k3OFSwdX0f+w7jZAOFMP+lnBgoTyzG7LV1B3e0QGZAFTdDqQwsRIewceYttZx
# DATA UdwKliziSvGSUAZsrS5lyaRsoiMH3+Hq77AIo9PzujoTn9bRRc7obLkc4HlXbvbIZWOS9lis0mOfAXI4vN7Gd8rSkPvqqqIk0iTs
# DATA ykXCvp1edMVftlpIUmCdIlfNIP7MLfIKAjUv41f38wHX4YJ4chiCH6VcRA33QcURMcJqPtrVAkdj4v7zzEVtjy8WX8N6nJ6LLEhf
# DATA fmmLY2rNR1ZqhXrzcv8lQu7Su4XcQpvySlHrSV5dzTjF+0oBd9ZFp2uIX1+3VyAbYF/mPIdM/R4iM8Wj9UslybeFDnATWa/AJlC+
# DATA qDprLLW6vUGtpjR6LV8cQ0ohGhjW1D8zR7plJXGPfvyxzFzBsINj3BWXX59DdEF3jt9JyjSn19NiVy1aUWtdy7dXVeD6CKpo/dNR
# DATA HEU5rd9SqnN2o5wZz9mO+Qp89xiRddBfwUawLToxhnHQiBx8Fb7nEs2t88HORYlB6BiBtA3Wm3yOcqSGEeVCviLz768rrrpe6Cjc
# DATA lUifXyRyEp89tY1RvytWkQxZ1+Rq5euSfYAO3Mbn8B88vkz7Ph39fDdJG5/hOh8eV7nvWqnlACSVMxyU6ytvOIjm/giZd+BOMyuI
# DATA PaUCypllmoW4htnQKZkEDs+nC3Yrix02gyQD28AyRQyTK0hVHAQqlh+rBTYoD0hX7DzE1c5gDiCubvOLmOUcEdwpiUjuvtTlwM/A
# DATA bJRKv/rFhpTu1V5G80SJXsYe1hh5UjHjNHTlkW++yf/8OA8EXjNeIFHBYyV/0gWFizXChYXy+C356mlm3KTGlKVu6LgZarNuV7Sq
# DATA eTqvKj5XW8fd9WsOm1dXNRWfa5VqFsWLMpkSBiCk7Gp4D4mUdLWcr+jcgCHM2gM0zO8o0r1ZQ7mlMkBOOD4kCvJerdk45YNGBMxZ
# DATA sDiEX6pFfQ4bEr3V+SNCqD5ixMLfdbSFug+CoNuFP2XHcjC7n5Yc36/bCHKli8W3Nafj36rEyNAqW8RZVmW84QYmlRsrKhBUu01d
# DATA UVuEBgsKXbUNF/Uh++xB1x318m2tGnrJz9ljAuYnHIlizyEVRMHGDZm6cn1pF1v+TRFxRkzhjbyMyvME6PvtDv0XuXazeaG6YfuF
# DATA HuARqGB2GaN33JZkdXzBrSdpSXPoSEGBQTSlp3H9co5yiZ1C7e29tM5brR3VyrQztyzoghXaQ/lEf2qgA4ELbLD+UtPshGJ3Yv84
# DATA b1dKNDhFJjkDRrtTUN/VPX15cHJ6eHykBubKHg32iT7G1Se9SiExjmao30rMCi0Xc0adZc19KxPOxQTfHfQYI+4xrNB2E9tPFYng
# DATA zdpUaUOdZ3KqgK5ZYIdwiAxNWRVn1b9vTJHDSRAj6/dYMrHtXe2KxIQa443cUZ3m3ZI7a01dt+axLjQs+HhXKXSgmbjYejsOb7+7
# DATA VwA5rq/a3Z218arWbQ84yTq9gyFGda8Tsp/ZcretL3VXPE/KIRdcAGr9H+nit9wFumft7bdsEj61bRlA1rP7WUfNeY3gVDdCUmu1
# DATA RdhfILJjyGyRpZjy2RheJb6FNfxJkbdlbKrONZoeYf7SjWxc5mhRNVBZd7xRnPmbt80mR7pMmzV1gB4pAs1JNXVxku6XTeB7rv4S
# DATA TQns415PTvcpA9d0A4iz1t17qDBO4QS4aVwW0llbf/HRaLiMZ7G67MbL3bpa9Dnog9T3uhtU+UnX06DOAOpzf/ZhwJIzgFyC6xWo
# DATA WPHimgttRQFmhEQW0A1fKsX5lDiSwS69latuqB5mrjdJUsId9tSXHAa6ggHgBV0XlmpMRTSXJofJkEijpHxRfq2rtk/w/vpxou+t
# DATA J4UYc40C4jBUDkwlISFl4mcMy4+Tt7uVhhh4mxgFSRa71gaqraes39CZo2uOGzhFHjlMSPHtx7ynnTjdrtteNzXV/tWWu7d0Qprp
# DATA s/eqh/KiHUKbQppo98T4ofSmZnrSoMw05TR6R98aBwc/OzyFLSHfQIQfvHx19vXdPSVWCk9+6O/N6K4lK/iN1zfNV6NJkl3RNshQ
# DATA 1ps9oO4XvUqyku7mizQEKwUP41P5kCVsmXgFTIGv9PNVcEkldmDxB0nTK5v9b8KM7mdIQCnquHsJb+J6KIT7sgui/3VZVWl9DJy8
# DATA psP1BRKcZnk0mSdye4W5R+Ujm5NYvyvk6jeRnp3KMmb7Pxrn4kNR3j0gDWShkmlXUgmGkyMbi+lyEVubyfY1uKrHWk+GEAlteOd1
# DATA x4NrpynRCzpcD6Zl7bdSeCCdK1qzSwegdUD11DBGUKlrveuBggH5Ggb3NiYsPbq1BH8f3Rxp6tvBwwtSbP5AaQNVzUAjkqpFEAIN
# DATA WZK1pesOiBo9KX+VcW696xjzhU7sggdcskBpvdRU0oQsA01XPWB9lb9YGjGDxGpx7eFCGEyb/4ucMcin3n7/+f+tVq89KOT/t/q/
# DATA y///Pv5tbGycxFihys9Wc7qwJo6sysicwy21rAN0CmBCaASNQ1Q2xquJfTftPen+lK7/LZL0VyPRZ/Qvt/oj+lw97+Tg1fHp4dnx
# DATA ySFluvOBJCkBg/6Gy6tw0UjSJ5N0uQST/om5wFaXiSn8lL+2aX0fxcoyTn8lj/N9T1LQwMqgyj8oucWFO+MyN/fPVVXCKf6SH4Z+
# DATA h57vPL5xkZBq4fNquZxnO0+eXIIushqhV1wPd5KbxJ0zWQPmo7pgOO68w5d7n2P9wdw5CPEj7Zw3N7eDzTEn/9S8Zwd7z14cHmEO
# DATA PMVwVaBlnmYJVVPStyaY7L/K71eca+UK0WBz2bXkS/9+hYK/qhB6vtVCmu3oZgoM2GHBZIgluau8pTCdPF1SxkXxphddwse614he
# DATA Q3D5fSucoNO0MQqED7lg5GHENzXm4w4Kr1b0wXRBaqjVI99dwHA+cBOOc+Nq1QLkBBbhLLjMTAXRTwrPn5E1bZp4xXsUrTceeT1D
# DATA urikwJe5VqLBnchFllbt4Rv0np7DFKRY29i9b5CLPdq0RDXqbBZ0rhexUJAVfe1yeYPThaPc83bkGZg7H2UrWp3XLuwFBcDzxZYv
# DATA L6nom4yUsFM6D7w1SzrIxZvB3LN4l/OnkIxA0wHNUrKacCS6MtialR9MspSpnSzQTFxi8HsSZHHWyPW6d52CPRhkb7DnZ1R8ED03
# DATA 3AGePaP3oCP/55ihzL9H2HE8Gbudla9g6dw4gd7Fhzwtwd5FSXEtVcHS2jiYWo8nYZJw2UAxh+5mvPK5VrM9YxMd+1OUtbPmBtDS
# DATA tS+79XMtPOfmy4UbTeOX1BEeQnv1Y1SC6ySmh6wK53L7UOvlWx86TYRTM1znVnL96yZJ6cY0helinKBqXYKjuvrxrt/MO3LPuLSl
# DATA chkQ0xPtFDSNIKIkGlDuQXuPzF0y5PjYtbSGxmI1q55LQUss0ofTu6hzCpg4dcNgvsQLoGW6/CNGStRHBmV3Cup+p1k3gNecLBQ1
# DATA YraMoDXl4XQfn4gjVA9LAmsMz9BBFUeZnvMkmSZLNzfTyjDPjw0gWSvIS+K2kVUfId8H24hzR9XNe3zfFl8y6oRmpRlHZs10bpN4
# DATA EvFRKLyNAN7c4fc55itjYS3CIUstZdInVL5eSK+i6iwGXFhRFzJ3UqTUUrMsKlw+d7lIV3R/gpoZDGFf+ade1Hdny9hgOmLeY/4C
# DATA mXfvGkR7d5hY/DF17oLjrIju3b3wsGqVXuQan1JW900czwU4vPwAmKnaN/SbpcvkNxFitt0s4MJBsSJOa0jLtpaExsw9qkB+Z+sF
# DATA J254Xya37o8Z4IP5Ca/kPgKrqrrqAjlJwj5C+7bY/Mpx6qcqO26nQ2tY1l/i694jbaeho5AuU43woB7rU1PR8is16wJ1zckRAFzX
# DATA nQchj3Jga1JUAxia1L27nJnS7cqOG5bIoELvk/LdpiqdLoFzhrm95zI8a0g6zIc2+30sTuepiTGJcx+lqxlZmo4nUho4em/JxjbD
# DATA W1owHzbG++ZAEN6DUt7Ma/GpdIxdySkaO/pw3dEJZ99asVd+4/yu/smu3vQ7ZSU5T7TMFBQB48HNE+2sF47sid0FuxlZf7xYuN7e
# DATA EbR7c2840jUDSrj4g5eg/9DX4m0M7yPKNjEiwbZMFE9itGmfAk/xqQhvXbHDORAhpQ5K7XpX1yus7mJKdXj10tRyOhsv6Se7futx
# DATA QUpLjzjVH8vClrI8rKaYNZFZh+lqwtfnoRN+cqsU22S5bnG4v3FlHxcVQH4nsN/Z3hltKgsxPNXVg+nWdMVgc5RSqX0X1/q3LsJr
# DATA m0TfpqAvyx6Ma/JVTLvKcl3THlmtVZ6XFWDrdWVDPuDLVpLaLYsrLmF1Vxt9IZn9v55zWBdp+C2O8UD9l/ag1XH9v81Bb/C7+q/f
# DATA l//3S4mq6nxA4RxykRc7XcX2R4UFLHRmcPf5e3N1W+51/9b9V2CHvQKT++0ab7Dl+5V6LXb9CT7oTGqrnOVir8NuvgyFlRjN966R
# DATA pnv/QWZKTLpazd6Q720JPHESTEdRsOMcUbCsvRrWyMhHaBkipQhSf+6RI35eUiFDhbw5VLUMLoEfZWD7KOVHLm+m+ZgomZXObmn5
# DATA 1OCJKszCl4EUFf0JLG7pe5o/brKTYn0XVjarXK3JSYZcEYBOEDiPhfL4OczxPnXy/X95/0uu7a0Kef8d/PmXD3/54c/f/6NQ5ub7
# DATA X7//W7zC/v0/YCFwXclD4M+sg365K6jl8k/7TJ15JudTH1Fm/u7BGVCtcZkBlR7HAuS/fmAGlDhN2um74LxCad0XO35ARBoggTJp
# DATA 8Jz4s7lIKJCloCs4+Sah1RwXGJQDc1WfJQQlJ3pmIa6YHjRP0PGGNHPO+HDvKcdR+GdyRgjuHB8mB2wJNn0anC6USWZ2FnS6sFvi
# DATA jQ7J0mooPzx4FvD9/6XwyvXcCeu//vAXRFJYyR0+Yfn3D39BNeE//Cd4/PdUfv4f4aV/4iODJQX0hVgsEOkYAloCwNzUnbJMQME0
# DATA 6neRcILFFD7cPQjzf8HC879GIn//t0A1CMuvuSw+lqUHSrEK02O9+/f/CFP5S/j+V2vhJZIBCOsmskCwn+fgvijPCJPrzsZWYOmd
# DATA HuVu8x1s4rtNsEdWbzffYYd3DeDcjctfVHLpWHPlwhjfE8Syet55x1Dqwn8XajAeplKwYkzYgC7OoyVQJ5Osh2xMOOd7H5NlaXMj
# DATA WAhYhl+9/6cPf12yi/+mUis7d7XmzvVHouP3JRpW4avZ8yfizfT0hZvswPi2U2NG+zfv/x6+/PLDn/v4Bz8AmcHs7uVZjz/24kJs
# DATA qgDgbWnlFQBULHBtJ/RRRcK+9axhS/21T3vtf7D3tt1tZdeZYD7zV1zJvXJxVQBESipVGSpUNUtiVTGWSA1JuapMIRiQuBThAgEE
# DATA FxBF01zLiZNJZ8XTSXrmQ6+Z1dOTNfN11qpU7MSxXfZfkP7C/JI5++Wcs8/LvQApVbmnE3e6RNx77nk/e++zX579NQ6UskPQYzX2
# DATA n778jfp/Xy6x1kiKMbkL0m/sG7lkal5jb5Tg6onnIWItPSeavn/d2i/UAbjJ7LO42R+fjoCi38QjcTM4DPg5zczBdHyqrkRd/Ul3
# DATA Ph0yOaUuvGVOifiKpBMqp2cfCAzOc1lA9nKEGDniz5kQ/+TlP6m//+7l14ma4V9g+pGfYxYQ2Im/efnL5OPB7JP5gR/AXa6nFGOg
# DATA GFdE5MokggMW2afXiOCgwdRu3Lh9pfPCmwEG8JOKTcIioBZIdLiKWtPDWSj2OQl9gORlLV/iq5AZV0R+K+PUWsGPIqP8r8gQf86L
# DATA RDlVOAdKohaKzog6MwnWquhhQrW6oRS6u/tS9Or4RlRiTe0SzrQPvzkFLh8wSPhWC+ShfS0LdXDsWnIC4YQ3LrKGjrMe5zdu4Esn
# DATA KoY7YqQSzMCKgod5pwURLx5G9l0VJtabwqFr6Z0XPZLQBG7JlrtBNbAFWrQ4O1SN/mEKyBtjiKZxyq2oXmrxqdqCbkIXxTfOCAiF
# DATA gSbPedHh/KDms3HB5AKlgbRyb/1tKMIo+irPjEMrSDZTxUGKg/1IKX9+KrDJcFQL3AEcqZPH5MidS9UCeregmlAqjYz6P2Gv/1QN
# DATA 5G9AfFDyXSh6qkdfKbLyU+RDv/SmBMRX9dWrvxRHER46VyOkNwZ2cXB01uU4WQYak3tmELlai1Etg2Ky+8l6QxWK0T0heH+lVpJI
# DATA uyLyaVngMnUwnbaU/PiGw+zReoE+F/OT2gnFupvMrKLcu2W8oHwXv/wqOng1blir/4ByxW8SyLQFJFM9+O3LfxFyA9CowrFzLhnQ
# DATA z6K5o1Opicj4kFWCo/mg6PYOivFwPmNn9LTZRPcofAtAl0VJLL/moTUDIYBhAQInQIMKLC+AqQsNCpFqd6j5YvHzd7j9f5ZEJ/YX
# DATA aXRcegTFUk0Db/sKmBjkH1NH6a8gAxodp0s1ji2CztqLcQf7HDlRxKAJUqOT8PK0sjijvx5Pw10efKxhG6J+COUzr4iGU9EC4VaX
# DATA dczJNe5oeO506VAPVAAIo+8upgrtM8mh61mnc4nDhwTGyClADX8OzOHlP8JBExTU0Nyv4UaDx1KLMKUXGmJwSB3LcCbEwGw67WBN
# DATA ZUXRdS2p5+rLy/eZP1ej/kdisK/+J/X3LxestIV0El2WKBraqVLcCjz1qw4Rk2pOwVX0XW3xGv9nWFa4k6ll/XPSzNChvQK3wbFJ
# DATA GUroPW2IMjFHl32yTbnG/4K9V/LQ7yT3h0piGxxaIyhosAt0oaO2mMnes84QfaeUkelZPUyi7nA4PiUdoD9xdT2V5rbfMT6p7Lq6
# DATA 1rlwbPm67/ZEmke44dBbgS8K3PIS7kyYlfEf8bT9M5yusqOnBTXwhGg7La8E63Lui9DkTrHuCJ9KShgX5t12wRI6Hhr9VJ+hi/iy
# DATA Fr3neb9Gyn13Ra9fv34feoRro875vDdESt/newp7yY+0bWN23AONBUe3keOipa5gPHF5ggGf4lyvFo8olAXw+GsnhXKoFz0MRin6
# DATA cQXWi5Uqgtf/JlUY9ymY9rfaEhqpUurQKF34A/08rMBJBPzd11Qy2Hyk8tT9E+ZCBY2kOnJLKKjKBJbLAESVsqJS/xAwE4kVB1uB
# DATA K8WE9djTYsWNCpgnP3G826LF/U5Zako4Vpq25n7rFioJaunBcHxAiRDo6lPiAUMMcknYKW8mLss424sYpyurBOBYXOlKXMCETavF
# DATA OMMa+MGlRbXfi5jmCyx0f/eHwMzA2i1NjDy5NVcOolwOucxRXCCgXEI4+XYzeJPvjRNFqzWPeFJQgUlaRUJsc/zwUuSzbzK8dtZ7
# DATA Vu0zZAyiy9Vndezp7yMXuatuqyqp/eCWGxaqOpctrH1Dr5oGXQf80vekbY5sEqFxpkVy/Q+oCjJtR/2StZpXLBnh/0HosHkW5GPn
# DATA XsFRMZ1qxcFR/BTqgVI9noydHPoEIhGr9Suq83O082+5HbRDrtueVpb7E6fVk5F5i7l9+jOjT2/IXDw1In4Iu8tQpID3+nUTDSit
# DATA mUVxcpIcjJoHc0BtKam+yEvr0Tc1f2bMFVZPTFB1LJ+9hrCpS0BD8g4tARRh9opt4okKe0obBVCR8PtsgfcuMaPds0LdaDZeqPvd
# DATA 2hV9Dp1sRr8P/z8I/17187+t3rl959/8/74l/7+9aW9U0KFUF1rKgaUYGcT/FBzjANqEfKpusDbYW9EpkJzH8xmVRVwRVQR8xnvD
# DATA YvnUb4fjydnrJ3UbPFOdN79mvdnykeQ61dt0CCI3Ic+4z8CNGSyz2B9+hiNKbDlUs9Thr/kI/3ZTyMFBprwsI8UoZxBYBYcdb9Fd
# DATA 1KUpWcuiwTBsjCLVeqiUsk2Myst2BqQH/zBjG/IExnO3JWb6TxQN0LEKinvD6ihZ8hCUV8kjQx5I5rV00OpE1pP+oPdsNFaC9SHp
# DATA PJTsjLAzs3FSHI9PzUZBIocbBaXZOfeEAshwx7DtW31Mlid8VU/GE9qdTkwiAzjiFFKOL3mX0UlwXPUDfdO27p9NyjRkXlaizPmz
# DATA sYxWAbxF/pS9R/4FDHluqhM9MsqGsDB5T9iD/1tdFv4FNGxBQ2gCBDcV160tmtZHpxPScEc2Ztntj5kmOGKIKNkN9Bi3Xq/XlfYx
# DATA ax8FtwrSZ3/tu12o69jL37nOFdBnAxWrbmCzbg8BLKTXMB8Ik5dPbjKbvK8Lm7Nm3YfriY1tYJxjMUHkmqE+Rkjz3qy52918tP1g
# DATA o0ZIx7MuvLM+s1DwD5PVsWKL5dD04NTGXyvSAjfvMd5tc/VrmR3zv+Et9Us1j+pKSvfOX6GPzW9Bh/Q7sC/Dsqhr6K/VzAZ38t+8
# DATA +inZ3+H2/c/kh4gG+1+/+o+pCwTZ5bnmqyrPtuNkkcKjtGX3I8CBUixIKyH45xT1qvwz+TFMz9oaJmh8ru5aoNbl2VAP8IpJcBP6
# DATA qfrtJwGJ96tldalqQotDdQQG3CmU60YziAf3ALLnoFMRrrK5eoLa3hqXj0Nhc1YB2CNHY1Cra6JTMIkL5EdsyFUg8n7afbj1PXc/
# DATA Gd2pKbKz8XFYxLx9sLlT8XZ3+75Xf6nGdXkCCdsOqdKXsOl+Jbck2cjFpow7Elb0j6iXfESn6p13yMBRenguMbC/V/udlDv/gEP6
# DATA RfLqz4mogUtu9YDUcULv739i/109EfCRonRobwYF0q/Ag1c9Ipe3mmjg7qoSILxWfplA/g7j5NGbTIZnXZfa0T8Ql4UXeYed6ksK
# DATA FmmV5A1BOWIMOqRxQZYGKr9P57hTh+fb3Z0H21sPP1dnFX+p7bVxf297xzzY2v5o++HD7U8ZTFVeQvl8qGJHeDpsm46VseaceXHU
# DATA URNpOsUkolNP9BOiDh1nh4cEWVu8TEVMkkRFRJTiaaYuS3N/SV6C6Orza3Y3gF0BBJh9nYD0UnEhQzhutbiice1FQO9iswpTTth8
# DATA 9q0drp4AQnDAtsij35+PlSiuoqr8cKikS6dljuExVwr2VxSaDxBou4O+BHEPogtCvZrYTWRYpHTApHrJ+9wM1+3MpI32hjZ6I3Tn
# DATA 8laYMTQYnllbWm+ivo+sCHUtrZN5oqpoRimVbDSFC0puPgkGWQAcdI3HAAC0EZ8RR6KLjoIcq5zeMhP2eqU6HOuWGMlKULV6FdSt
# DATA nsnKncXUZ85TnS4h0fwnRSH/ASVAdB3UbcPnWmAMd0km5Tt74/DHiPNsO2lnmu2wEE0DUxPMoQkhghK0qeYjjfXaTw0Fyr0IJDKm
# DATA mJ/LyHNKKEMq8TVZIxLFmMCG8GtyoLZmE+Qq6Lr/j+hgiL6EKHpjLEkoMteph3VwhuW/UkBpJrkLn+ynoC/Y5YfGLZUxl7vH6lqo
# DATA b3EmnhZIhct1hKc2F1ZznwUyML7Dh+qeDbgXfO+mj9CK1rpJOWjoCQUdaU96uPi4N0VVQRO6iPZHNe3UxYp2+Zu5mgVtpYbfE3VZ
# DATA Ph1P++a3ukksXrm/tfEUfyqVJ66pCxnH17CiShz4M/KAJwbxE+QIv0lwIZUgwnFLIKq/+ks0Of1L+QXUgIxZlUWtBn3HWD29THUe
# DATA HuwF+OtP5jkgvcKfR9PesxObRsUBFypbCsYr0jhpqgB7pWisGAyQ7Oaj5zVQyXLybglQ80V+xk9N1bGotN5MdR4i06bpH9c+aOUv
# DATA YEX2k6ezzlvZB7APbKiNqpGjZ+D1jXbzxr9LJRmFdNk5KLlrXCuhBIEU1Xzk0VV4QYB1kCTAlKeQ0aTbgu4DDWmbragrOxr2nhVt
# DATA rLLCnsD1wz86E7JOhIzZVd4KG+BXDtSu+tykhlcXW1CBA0q0En4gUTf+t9A5Hg2Qtl6D+agvnVWOdGAeOnDgpw7YhTjaDBOMgCuB
# DATA hlxEzlGDOhoU/l7SoeCLEeGAyTA8MHRxuOPBYNRP8XIg3mswOCgBt1D6XZKE3fsWbQcwcymmBbWagPjqmVGKvPGtNNu/1fGfrHau
# DATA PHaOsIAIonMay0XrnGq6aE3HqS850nfjKa+sSIGzjGh7lL78r8xBwIn9Z8h/WWT9FagEFCEiwfYXie5FQle+uBfi1rPB6IWTrIj2
# DATA Gw5LbmJ8wbt4Mh2/OCMjDp0mh9XUky/UwrfTw16/f5Za7aGhELUP3rsmkuM2G53MJRFUHVGJ2gdBWbbTg8Ycuoq3Kr4xGU7IKko7
# DATA pyO1b8YIwk4frriYbiAHz0eWmIxi1ISHx4TEkJBN6dqoe6X/wvAMqPl9kTbLRYbj3QGzRgG8uCYtr4eWzsGknGR/XHta3MAcDlN0
# DATA QnhavJXV9v/4nqK4tXtZAIAqfHpoPJySE/9RHAEXgKaOHt1C5Ej6+3aH6GbMDqouFCjTrQq365GEFdJUSydkRGoq8I4A6gM8gwi1
# DATA JIS9JK8SytdIjOw7Di6oOGDcF9UZJB3peUrx1FQJPOK/dU3nuqYwp5MbIggoNUcUKih7Qt9H3KZGKKXyhFIVyDXOURuMVbmIBdjz
# DATA t4yfUBM3DTSQJQ3/4YWnosF51KiE8CML947MkVk4OnHeqYvlp78H0Qh0JCDn/BzF4F+AxIui7teoLPk5PfkKZOLfocfNV4oq/Y16
# DATA +hsUnaY5RPrkREHuyas4Ui24ilPAEapFzZtXf52WQyqapLEAC1VPhHIxuG2QYGXMG5aBABtvW62oOZLqMd+ToHKTIUvsfsrrFGSp
# DATA ClX8KJAZNo7dk1Xuq7Y6iAFs9LFBfjzMaN/ktKDYBDYfpFGDv8rPP0fInZDe1jMvGO3dO++8U94AphO4kCuieq/zw/YHOo7JrAdT
# DATA j5ac68iqrcRnxWg7WBTTDY2eI3geeHngdahuc8rYdI5z9uTFEiRGwIccnI7wt1U3oxBoz9S5T3854MT7dq+hzcJ2CO61+IHW3XnC
# DATA GjMVQsfDSSYORuCxngSu5Xdt2EMRfjAdj1CvQzOqbr8zyilfROT6kmAdnie4pqjPzcTv62soLAl6NAoNoiZ2fCXXhk3ZI3/69YtU
# DATA OMfgUqLkESwr9QVuHdAVm1uq4wZqLXdXEUcbIGao+6zBx3YjuUewkD6h9nbqKX8iX34n2TvOFcctZonedXCaevPZ8Xg6UKdu8Dzn
# DATA 8NlRfgqduseXMsqJRdbbCcAKz8bjMHPMkTayDkZlXUB94HTwDFGE2+7xwgURtiATnkrrXhd0zfdliowfGC92Yr+x1iHYX32VK7sW
# DATA 0vXJ3AVVi7qr0fue44IUpTPiRmtrOlfNtGjdLlx4Tbv85Vu0XEbnb/ad8h0MrYBq9SEFyxb2Cgg6o2Cahwbxl+iHxdBN+SARVKRi
# DATA mD9Uu76BodRWz8ePUQBkwEt+pA6HFxJtK7EnqM5BGuJMQXNHaZ1TxuleaooDHotwHHnSaTComeKBwBiTtuPegB3LRKiF6zXHLhE1
# DATA KKrHyl6T6Y3UBpRoyMyBkoWmk/GQfRrxmVqABnpzzNlJ1oGXlRpEHdsRwe7c5zT3WrlWT24IjSEYeAaH6ELBKD/ue3Q/39VkEgt0
# DATA vDaRdIbkV4Yx0Fglve0YxSdiOpoglQoqrgEKtSpeO+RBjD0umNAqwqcCFEO3s6/91g/G42FNIh7y3zTo3RmtgiEcnDZOzzZsFRRq
# DATA kHi3Et08ftZCZyQlz+QT+KNG20hapHWAvbFJux/Qa3+fT7kLLTMYO+CCR1xcCFkDOgnEkAVo+GkRZzV1pb3B2/ojXwz0pBnk/cHJ
# DATA AhnAyjlLf8IkocFtN89OhmnYv1pFBZi8tDl7AYeBXClw3Oju7ZfIgszJFX46kXEEPgcwnUZvkIOjVWh40jph1wRVB6eq7kmueKV+
# DATA AD4hKKPK38BU+PdghFC38hG5XCpOMc1Pe8Mho43f4G+H4/HkoHf4hawP9NfdaU6z6Bhtje7aijvkwFfTb2wqyrMJRqXKtg0rgUMF
# DATA TKdGCYCdQnxN1RaQa+3lDTP/h7qg+VogeREzlyzTFlzjUF2tSoEG24UUAZ8UupIB/MNfW1cquy7O3QD9ACJdxxRt9hNjeYKJBvqs
# DATA RR0k9sPxvH807CE6afrsEAhBtqRr2M8JtAt1+IALZcDefosm4H9I9h7ulgxKLfV42jcGGLZkLmEstYYnvTWXnhL7hZkRyLRQzPIe
# DATA 2uPgZtDvDdWXrzcDPyG/IrBc/Cnc0uEa749fO02ZLrnmMujzrnr3SEdXmH6a8dec82TG5xymrHI+sF1EOhIDXzzu/x2t+18SWBSO
# DATA +JO9vce7AIUDfzRw/D9HyxvCnEgbzZceoo7eHGD8/zk6Wf3MxBKVT14JBB+MdcnlXW51QVvyFduovq5a269CO9SXr/7C7zba6ZBU
# DATA CnoGP2uGrJqNTT98PUBkhzymLHp37txmEeDFtHcWbUTSapLF5e8FTW1SYW7tXducBmS2O7FdupHJTCHWAZfML63XDNvCT/Qwdjce
# DATA frS7t7H+sIs7rvt4e2dPS2tcpewGnbFIi7Ww03re7QOZ98N55Y1bnzUtu3nD+UQt+g4X0VKac0YrOxoeaXRR9dte7lh4LQhzIobk
# DATA Qx4dZ1OS/bs3GeBKgPxtd3Dd7rMLHwcDq0Pr1u3l3If+Kxl7X/11sv54s+6cLAAGYqSgL5PPVJOBc5nFBmLnMtdLJLY1YEaq9hTe
# DATA 7mEQy5qIqP92/mKVXlj3hH9mNCfhnGAo4a8ldWVKSPR11+MBPEB3d8DQ3l291ABs/9WHy/QxSuVNzHVx3JuSRWaBHxO7McZ8klBW
# DATA c+5IETcSqJV8aXwyIrKhYxyxL6T75fUVXpS2t3orcODAAu8re8mzA2ihrZQOxngIk1EzvhyOu4YdPcm1jORonTaW8AczvvXRqVzx
# DATA osisU4mYAFnpkymm0NhP1dj3VzuX60vQmpxlWKsHNMywLl5J8mgBwsUlMzeeQE2mK69XzEnVAIUEQAvkTst++EXHmYzqThkxa7Gc
# DATA 8Z8tElrc0FPp09RMXv49ih5/id6XX4Jt+hdYnMLIyWFM+9sAku7X+Ck9Z8H1S374KwMtR1PiXbnUQ7SBwEtaplTPgr2ntc1suHcW
# DATA I5w7YnssBD2cov8Ho87/TE4N+SYjjpx11if/IMECgNjPJ8Kzjx6QcyGfuIYDILwg1z19D4nrB9MaXotXx++ArzLFMxUyEYS6naMm
# DATA Bm/9FAGAAOZa04hUrCVvOKmaOvVE/Rfc/2n7t+xd3dW6kEa5lZxfYPpLuE2Zn6RgaSX7oFycHAP0eEv9QdoARIulgXC36Ed2IbDN
# DATA Ky7IrmBRi1/D4rcRmTyIJRgr7PoicbWo67keLhAzyYhmfRPyFzOnZSGZ6ziVBVUMjmJjuNb2645Ja1DMmRgvqBqVRVDFR7wCqWeo
# DATA DFsWKju3AxeB4STojepiRW/KeqTB/uHTD7Fj7aBqEhjXoWNtdyeQX8PRkfobLDJ8ZXC5wrU4ZefUUqHMgCt0bjrvsGV92tJoYlvp
# DATA 4qlhlIRW2lVFq2PllRBYqJ5WWpVltxw0P1bpDO9DMbKSejbsfca0Yt1u1CJgpjLjDBFcuQ4gDNvUSdZeQBk8Pw3yg6kGuKfRLLpu
# DATA UL18DS+1bNqNZjCk6klXEIKjaV4c1zTEhOl93ZfR6hXWU3+tDIALOVB3ic62XX2inu54lTg6OJKm25HXAkMQUwgs30P7JXobIprw
# DATA YNQs8hln/6mlnDeKrB4uzBX6PkVcFSl7Kjio4YVzri0KxhnRNY9jCcc8Tt+YFMDg1UpusKlpzhELZEIwblftkZvPe9Obw8GBxXu/
# DATA qQSFdPnApP/LaFWMEEBA7T+juJN/oGBQg0pT6q6393BXSU//RaptSFj6Bd65pBz2lXY5Vv/9jxIeEudY2zHOyRezxY6YoHEi30vi
# DATA svZMqtN+mE8hHbAqw/PfKp0aZO/aD5MvFgJGFYxuw8GP8n7XbJd93gTVC1rtr+INhtgibgCR1Pemprq8IZ0xB/tltSOHG9lOF9Vd
# DATA imzvqjEC7prYmx2RcxmihcREORWHE2qG7p6Xkt2saJeb/wM0ItykhZriBwanib14jeJS7yCeVxPy6H9nvHvhwmxf7lOFHc8tGGpA
# DATA diBLchXqbuOEky8Z+fVffF80jHz8C1T1fg0BGvpa86vKEDE+0vfIE811t+UogJK5dlJpvjizp2AR/d43VLQTrWL/FsGIORZTM2+Z
# DATA t5262vctMrOOOiq+RrzOnjNmiVkZzfsCyNxyGkwhaTb2frrLPXC3uGNRfoSDtWl0xFZ/kIOVCMWe6v3OKkbzITebBf6ihJKLvaSz
# DATA cKlIWxP4gza0nzl7BW60wAI4YiS+vXy0Q2fluF/Sy1X1WBwXzhxrhDM1peHbcrstC9FYeB2jClGsdyNYZV2+JNLv5/3HsEHxO+AD
# DATA Xgmy8quN5QqhUHp/gedEPRFSy+Do0gJcyartSPdTBoLzHFV1aoX/mSxonk4CIaoRKSHUdHy9DOv+JWPnuyB2gcHJGpYiI48N2H+j
# DATA hQD83NHPQkn2aLEr6O0Nqk07UggJ03uB9QT3Ey+kPgzMuIx/CjbtZW0p7d7rO6ugFM9bGv+y9xJ9MKXgVCNn/SZ4oiy4qYgLlXCF
# DATA At9Ng3YRKKmFXiO+bK4Z2dV4LHAAjv7vTdl3oBuLNpqplZUe1RqWKyhYXGdrnajV8Qc36+pk1VuJJMzSd0Bcb40PiaoxZxz1mIGn
# DATA Hdj36ksvjuuMUrISni4FZTbd97oZRZPS21I0Qk0PaOvjza3Pulvrjza6n6zvfpKFERiRbepQe8Sai5RzKxrmz3qHZ5eaSW1g6s4O
# DATA JyVAHaHlNKrhEg+NUEsdqnPHrjQ5i+KEg4grxVkw4sqPfPjSu9TdAzbBGAXMSl79nYlCBUOjU9xo1L9CUUQq0bVm3Q/H4FyOqMz/
# DATA JQrHfya9GSoW09FIGhugY8SM22sXmc7/27RuKkbvB7y7kLm8KGArNpJdU4h2Okg1tu2t49uyKt9lYjuMmTIgRJFndY/ERBSjeLHH
# DATA bbv4GuMkJ2DX3lSfOazEAzqHR/umZEfOFOw9PV3kI5yFyihiwIu1UShleuybuHeDougahMqNrFwsHsBU9VBzWRW8i7UrweVmPju8
# DATA ibXehIqa/Zurq5H6HbJt2yj1NB9IlDZsy2FYpJu2sYBFFyCtuwdzlN4RMmzt1rv3no4uodiKxJmidxklUuWsUeRzhRQoGmGqXjC9
# DATA owNX2UfvOsTaLKLLNTNJAob2ED0xq5bFWWwo3zjNDxjm2ND47Qcb3fX7isQ/Xt/7ZIEvA7YZWApD5Zuzh+Ej7pgNCIpybrcx2Avl
# DATA XYjvFHfWoGwsaJNpkgjkXSgU1ckQaClWurx+nrvgR2yYhmR0Kdlx+qGuA73D44InGevFbYjq2Hds/EBaHHO5E811nn60s721193Y
# DATA etB9sP1ofXMLlI3SN0KM/PH61sZDW0y/seoPsN7DNdfB5VAPvUmk4C4A11DEcYH/QydzaCu04F3a9KBDVwH2J/BJCvbyWntZxwR3
# DATA zvbT3Scfdh8/+fDh5n09FbohDKgNQSdCmbIsbG1/RPENZl72XaMXqvpHSPZQ9XPae543IpDfJvJtRQiqwV6NbBzh8RHdN1xQWx3l
# DATA daRNOHryDtOWjmqe+2LbOK6Vk56ShQ78+TqhaO7fvXXHJ+NJxCGwjhRlocMaaHfLZMCI7JhV9N91r5Tsv9S70uaWqPQijI7Wbc4f
# DATA rulZqLFyVFqleqtLK1p0g+PTUd53GowFKEmtmftFPX5MsrpjS+1k4iAsQN+6MgmLEaDOyhWo1LdJJs4j1KxVQcsu3KXmbRaQ0Eca
# DATA /7d04eOlIcy1hPrg2pGDjc3jIpDBWiuv38bihfomOJtLrEz7ZZ3kICZ2Nerso0cT/spwK9H3sVgrLrUSqKo1OaeAUd0DjPvlAGMB
# DATA mfbAeEgKZuFlniAWKuKNuU7ePuTZ1O8KnmQ8D8tOKAlW5guqh/za2ol0UyJjrVF2UhnoIIbdVIttvflsnPrBvq/vDSPrLQ0jkmlG
# DATA eVi2oPEJ80KJsGI9tmVCipCHlbqnc8Nt3eMrx2cE0Udfucncf3Gv7OakoTA8RVFq3fn0bkU5uo3/FTeetmPkV4yAA+noH5S+wVul
# DATA 7fuuhPBH+XQ2OAKaypu8XXPonTwM2YJta8hDZTO7Yl8V7bTO0CWlVNYSksz6CzqnqtQ1W1bzGHEKtdNI2EO1C+/rKttBIxitiCaG
# DATA NnfU89TGpqvHILXjSN3KJgWpoT8xMVKdeRXqPpIL340b/KlHtnAmpNO4DDaupUfz4fDwGJyAJvkJnKnJdPBcETj8mZVGxUY8TtRf
# DATA TtTk0r7lvvM7Obx2ywA9Y8iZ9EkIJmkqYhAX87sKy8WUJH+znrU6lYgDXA7NXwhEODvjtkv5dUYACxh26CnpCcKna4bkXp05u0HF
# DATA J1eUERZVdDVxoWz2YjfhMkFALmPHwnFxL6sDmO2X/oV5ibFeay/R/4hLK7VqYzjogWsK5VY9BNAI+NQXqD/xPDNFE/pHthLPXheX
# DATA ualiV+rWfbqa2L2kFSwunC9ejErR/TvJQ8SDo3Qe8wKgViDTKPGJIpnMD9SIkic7DxPCjKdMsgzrRhi9aoaneVE0l9NKUbj+sxwE
# DATA 0CFlKB0xCeDNSx75pZg1/NkCyORSyMIysztX62V4GvUnirdI+ih3hK4LvX60OX3j0db6p+vfB0Uq6MfU1FH8UEzvhMuiG8kcVFhF
# DATA GZYcUdlW5xEhkK75+9KO1/xlte91WKjjeSssdaQi1cClNDalLRftV8+hT1G9XiDfoG12ScTrGNy1YXmm0hLk6yiBNR9lJa79Pi23
# DATA H3RCfu3VhowEXNMNaBvje9iOfQfySiKujcXhQaO5OuGDqUVLYqGY4PdezBjmUnHuM6YDFpDJ1ANeKBTmA94h5nHDZIFxIEcGo37+
# DATA ghBHstg866GeThVNsHA8noO5TBtOdjIPc0gCaEnsoYVwO5SQkCESnL6YQaZ4FWEkdvjbQf+IFTOY1ZTekPNF5QXvDz39DvLGEqvK
# DATA vFOOFcPD9GpStKFRysFUDWbqzG3OUIiV32U+IFocvcd3utIBeAZ6ikT+uOcOSrJafyN0dJmLmsleTih444RwBpwwXXS8j2YArJH0
# DATA vbfIokFTDbdwftuJ5VkuYmSZN1yA9wRxXxODxHSYN9QhneYStKmfTwrz42A+GPYZ60pdL1CtAt56FUCmN2r7aaPPSRJ4mihChapE
# DATA 13DUgd6ghNBuLhlvggJuWzZbUemNmHivf1YFssR4lTnHQ+mAthrZBcphZzjr5z5kNctf5IfzWe9giFhZm2k0sRm4wxMmGO4s01Jz
# DATA onYerAy0T5ONlonGhLThSKDAEmEcL0vMEJRZkkydXEljalAFwjwjNi1cU00opoOsU6pdxuMByjKez9q3V1dZRU2pIMWHu+bPDTfn
# DATA 42VcdKWTJrnoSgic5OWvyP2joWP+X/006gNuAXR+qcFKKS8Te5f/EypywA/91+qoY144vC4y5VPyJBBGmQiJ4zPLExsQ1aPoyQ7d
# DATA w+HQDXNaSagz7zegWrqRc3BlFs0tw/XxHUUE0q2DeON+Ftmvkfg7mbRFHUxY1Y7ttherh83aSL3URJZlS/PwJQ0ski8L6CuON8VQ
# DATA t9fn0lfjvNMTOoGKC0o6mbomG0m0hn3MJ43j8BnZhzQiitd3cvfwdzcNoiDmJC6atF48llgOPMn0NbPmKrjSzFEOCfBNF2UyuM+Y
# DATA wC/rdUAVRKB5eRiMnWoT48R8MKje5nyEDu8ngwJudd3xF+1FUPGubEPV1AUAL2Puep2wWLx13b8TyndEZDuSEkqcOul5n9kkUbar
# DATA CwUkN7rbEoe2Sw4i0hs5XZC0xlxJ7cIu6pCXp0pBqzhi4JYLmhTho85J08EOJdyX2yMH7WxpR+OojOKIe4jGhKfQbULm9uIBCI0s
# DATA Y8Z9kZ/JjEmXJOQ2DY8IhzfzuAzoG0MsaKuBjkL8Z/T2BJb1HxzLwTd/Wq2eIUCw5gMqkbJdQGsuUK1p1Q1ca/tkYdkgsSB3p5MT
# DATA DJEtfrYoK1gzAVfUl18hGoR2DdVuu5C10YR9OFabKx8YR6C6DG1xPc2wC2wMRHUlmbg8QupnKmf7RxP0yd1Jb6BZZGAcQjZnH9YJ
# DATA lZkKOyiziwwcnjqKxEGbELck93f5sttk3yyQUephP6KTA/9Hyb5vMFFyjaedaJJzUS3rRJQe5I4wYwX4uZ7ylrcC9UTOAcfmIocX
# DATA j7OmCIRUX6g5lSUhpY4scRFcdJY/7Np1l1QLBkg7MsvOZhWNGLVElCnqXqFMVTdSnk3k6TCErORWpgHhr+n7fpwAhGJTVPxjsUgL
# DATA f9i1CNQ11RSgrWQLpsbKX2R3lHJX3fU/uGxVr1eHkUbdegKlkht25YibHc6aIMXB8qZ9ihYrSdV7cmYw4opB0CuQg+n/K76KXsfq
# DATA FjvMFeH1mFVscFoppG2kjgzvYgC3XEYf7W7m4wZfRHHcWTlrjmhIZlpl6Ousgo2BjZVi51PAhvjQQR1zPzPeAeVw7FSTP1Kjj/Mm
# DATA 1i8XrZaSp1P0lehniUG1bG5MLejYwT+uMFXup683WbquNzZdi89Zlbhdhtu+pLI0Il+YIMq2dgFvRW/LjPkOQdt4A9Z3Ykc7iLmo
# DATA 0MaB6mmsTv6h865Saau+xlgMLHXTBl9imV6/N5kxyr4XllmaSmwZbUNpXnNHV2uSm3N6SvxRE+xJ4uIY2Ymlq9AG44kpZVCf5Ryc
# DATA bx7kr8vxEWXdyd7UMpJ2w9V1QLFZ6iQvilyAg+0WarHSbBGEldZzBR7Ty3OtZfViRhpaXi2GEFWBVswV6Iyg6nOLqEgXk9ZERMWS
# DATA Sregpu6wdzaeY+S2I4SEbHJJWhKwylKpJHqXgiVdWW4Z+Ubxofp+A/9UXETcth0VrXsJN5mUDRtaKpXya0KMs0HtvBStzx7TVjSr
# DATA h7cgsYQGHqafwfwLYEGzpZy13gziJqo0vZ4pcvdI36eWcXklL846wxQ+6k3k9WlR0oRMZ9l9nk8HR2cYH8+kqLWMKotvumbZOp63
# DATA aUzV5aiAW+GW7ikZGem17YxkAlmF0t9y52uGO2s8n2hXnESOXp06V3V8jLSkIoOwE1DlMjb1oJbe7E0GNyE70k3K3ZGSlwG0Qfvi
# DATA pkYEnQDWGUUMDAcHzWn+J0pEnjXRjNiltzXvHbLsT9SMD9W7c50JqJ/3+pzCCqf2ZKwmYjwaHNZA1792izAWT48hdVNQ4D3zuVCX
# DATA +boTsMZxh5vwD/m/aYvX2xmoMhSrUzNXRO7ZbFOOrYwrdxrPkZJ7gli1wI1DTXD8o4Nx/8xN16N7ikq82trqrTvJjQT/UbNVniDK
# DATA S64G9QpkrMhbnfKVWoPDW1V635bkXTsoHo7V8VkH1y0waNURHaQioRSpjayGCRWFoN9Di96XJnk0uWUTys/Xr3768teE3vIVJoN+
# DATA +TuMvP8FKBEjdxJvDZgH8T5FhVQT7I9VGi5KKUawYEpqn+ZhsnV0WlOMUZVKIHV2WiRPnmw+aPqiY43Su6AnG2TaxfYPOajqzuqd
# DATA rIosLL/54oOube/iMOtiyuvuVKhh4GNfmusVNkgIj2QxzPNJ7RYzyrjWl5NCECrCbz1gHsLv0XpeXs2fvPwn9fffvfyaTcCQaYGw
# DATA +sIs3zHohV+b1JU6Wx+Za1/D7HtNyDmLTQP/q8Ud+sWrvwIACT+5JowuZq8POV253GWs0N+a4DUoJgCOhW4ENrE9+iQo+koKAQre
# DATA AC156mnN8bMmmdLwT0ddjU9AoWqDrSIV616mkY6b6qurMNPmGKpogyxZBdisGsTMhbneGvJENTRziJttkqNOC+SgqhT+3VyfPpvD
# DATA 9nmMb2pCvm13u/3xYbebiS+b4HPZ409qqelZCo4dY/Coae9ro5axaem8dtJrQbssiNGoX4PR0djAwsYaVLdMiuMH2Lr2Y9xkwOmV
# DATA GNeXltH4t1ZScbqL8gpfSv1YLnZarqxWSWANI3XaepeNSqquHG6LjRPqma27LKfMEnWh1092r6wMJ2ThYlibjgDukumvQF9i8/HJ
# DATA fDZXN9mzrjriw3kxeJ53n03H80kt/nG8U7qUGk7vEDdfSlqAmVpTgN1Volw7dTKgpEvWDz5hlU0cgdNVZRs8Wrj7M95IUQsTiS2e
# DATA etdjKjrUykrUULTaoeprN24HNnBjgBcim94B6EPqWaHYxJQ58TWxboAYbwN42E+Ny+I/ULqoZQ6NHo1dLPeaR9qAyWnCARIIEenK
# DATA jGjcZE6Mz5keN8cZQoJGcpxxe4mgDAk1UsFedCclptkAfLs5zx1+Qrd6dwz8mxaBf/Bln3/ZiEd+YFDe5G9yHMTfMntSmPQOhDh/
# DATA 7v0MeLZaCw0UyYdni7lIQeWsigI0NfmXJF+yAkH+ZQ5C0qYeHY5mQ0cEcdwRPH5J1zoi3GNgceOCLl6oLUTnSErBXkuVxAVnuw5F
# DATA trv3dzbW95If04+dB5/u6L+3tj/afvhw+9M6pb62zdDdrmge9bEB26oa0WmKVztowRVgcTTNI3hRg//U+cnD7fvf62585l4bXGkn
# DATA EihNew5vaP35iZLXpGJq0RbUKqZ6ko8KiFHoFYeDQZs9jcESOpq1b2UgQKiF7aJTabeLu7/bhd3b7abWQ7sYPBvNT3DB4c/esLm7
# DATA +fHexs6jemJ/f/LksfQupOf0T40qqCfD3slBv5fc6LYScnodzGr6cukIqiTRSLmyJq8T5o7xvfyMrhKRWxWJz7tniouebLwYzISr
# DATA gAfonFNlBt3nPod24D7nljwxPNMBpS//3l41zGXS3DsCb52o2+kCV1OEF5WQZwKa6XcAxqSo2R/82/9+j/876U1/dKBo0OTsm2tj
# DATA Vf3v7p07+K/6n/fv7dt33rmrn/Hzd965e/cPktVvYwLm4JSvmvxXuv7fuXZzXkxvHgxGN/PR82Rypjj86PbK9evXd/JeX9EO3B5p
# DATA gWCCiKaDIROoxSmS2bGSpp8dx8IUVfmmqmWF+aW+0+nfYB4FigXUrz/TT5/lM9Sl8E/AYxsODvRP4Cj673Gxgj5TcClXRTRbhluX
# DATA LjI1jSmKrf+ENvXfUrXjPXP66mptzdP5oE99YOKr+4BKBsUxxr2+YlKHQzWgxLgFkCbEqBnM1VcNmnUySn6B6GvFezgBsWpiAtEY
# DATA g7560RaxNuRBhcIEB/LZkJAV6aXsK8rpqczQBTytmPUHo+ag6M1mZ7XQz9MdQfqIfJkTEUKoqp0OIBCEpPzxCBOj9yiDzYn+vpW4
# DATA Mjp3iZe+yf/WaNjI72jkxLUGo8l8pl+a6d0aa7Oyr2IHJZt+x5p2HhpFfNGbLhevwd0Vb+1KApqA6QvE25PimZp+dRzUlq8no/xU
# DATA tbFwfqBhU7/644eIeHsPDg4elyMK6ENdJwRR2sGsTwa2h93uYDSYdbvcM1LUj79QGyF1sJGs4YFUJyaiFfrqxCg0i8NjJQ1oP99z
# DATA soAYqJILo2K1IbBgh23Cibe/YI1OwTsIf6nJm57Rn0fT3jPYDFHHV2+OnqhnPTsHKLuO5zNxBtR8m7p1zWl8PO22BpJBE5btvRno
# DATA 2q13mqvq/63BYIcQaw1l4EertZZeLNPjnfxkPGNaV2jtDkXo0NL2Eqw42d39JJnNRzAyOAxQIpVBfMOjJq4l/oULSivYnCpZbzDB
# DATA 1CG80u5XvA/Rg/Ozxkfj6Wlv2s/7jcfTMTjNJnY55Vv1F7yzM3BBc2dTFy4xQZxA6sLt0FKGL3FAQXS3508eOwMEg6ozMKKwQ7ua
# DATA wRN9A+AYCiccDWGpxbyAn/EEg6pFcPRNdse7cUPOo5Ob1S6Guxe47H66Plc9nA5+xFgUoGz+MFcX6ynSNPu5vfT1ZgDx6vuLoxGr
# DATA FDGTP6r5B5pd1uFjpIswLbQm4q6Fb7Mml83i47gP8cOjWWOPE2y4E/WicXp6CrE/Jw3TKmW4sS2GM+u4bSgekisKDdtqCnHJtdsC
# DATA IwlO6scbe2xZX8uW8PRWGyXcYTti98D8gAUXtw5MYBv+Y8h225BvB3QotIfh9Vnsa7qmI0PQ9tE7iwykGh2AwVwc8+TtW9o4KWyU
# DATA ZSZKyAbCFWXJ+4n/7SLLoU+8QITTvVGkZawutdNneYmjIrNlYWfVPYm5wV/KYGj8IEmCiFr6qizG7nGSNXr7y6sZaNydW9+tJ2+v
# DATA 3oL/3Ib/3LkgDFvesO8lt+JNS7OeoiH6g6x09QNsiEULg5s5OeoNhnm/hRwj0Q7gdhCZDN6MLEQtaq+sJ3u0eWPWy4rJ+73Pivpk
# DATA lKMumSfmHpiQwXnmRBU9TB5v7+7BrkCPWT+qFTqnbncnEwqTs4Y5oUDBN/WkhngVR2qjzzLHr6SYD+EQ92dNfWNB9Euv6joUgGc/
# DATA Uq0357PDmFqstLJBMQbC2ptRZU1G06ilPwDW+9bqamt11Quaobqasx+BVSoeemia47K6VvqmHe0wny/+olfoEjW/dNP2ObP95a6q
# DATA Tv9A2JhHz/OpkkML8IEv/mTe64NMN571UHncBkCe3mBENijjGg83P4fFEzABXjvJm0KLowLQhe8yUzWr8+EQ0xXVpun+euMHvcaP
# DATA Vhvf7TY657frt+9eqG+8uPlS+ZRE3v44J2Z9NJih9N63mZ8SmgdvY05z9SEGzK3o4Jt50T3pTVBAoTsRCCjr9/c2v7+BBhB181J3
# DATA J3AgSx9s7q5/+HDjAcphgxN1n8THDzcfbe7R0/zFBOyK8HTjs8ebO/R0POoeU45cW4XJWmvnjl2ZTDo127uFMzL6YjQ+HWm9QKJr
# DATA InMX9LQO7YCHPOiAbZPAjbtYgJAOV7O6VwI+686mvaOjwaEuI5d1NXmvTU3AH99dXX1n7bvfvfX2nXfurH73u2v61oKlsAeRQotG
# DATA tzlCz+2Ee6H27hxusIVZRPCRf3aGsllkZF3YvbOuLkaDSEdjep5mzflkomRhi8Kn6zM3lK3t7s7GrqK+ai0frH8O/3y6sfE9+PfR
# DATA 9tbeJ/DH5xvrO/KyUrZQhWptPIU4A2w+sd0i/7HeFA4dwjh0gh4BF8CGpBnfjN72856px4AvwGfJQX44BgAQU1AeA06tQztuH2Zy
# DATA X2/JTkfuVvsYO2R2tzV2+I1vb3U/2X74AOo/KxJ9Bu6hPfI5HVfga33WkJsbHKDd56eWjlgCRd4Vhkbh57jaEr3nB/l0rBhob1Qk
# DATA EOqNB5bheySpaCYbL4578wKDPw4PKWHEifqdUAMJH/Cmc8GFzfx+22/UHDg1m2tBagaaZ9xTlsJo8nERDw7EhTGFKmIPqNkGnTMX
# DATA mZu3yDW5RzzfQ3/JdvTc0qRDpXbf3LNgVcnRfDbHpRqBtbBI0AHb6pXk9Tq2Va01ELpdsYeeFOCxRmk8lUCT/Egt7j0lL8/UtZ66
# DATA eNI7S1SrI+IFvSHirCTFBAR+TTt6z9AtecVhxeeWbbXYa15v8RavgaHt63CBtXIGnQd6lVImQkuD+LG27NxSxK6xdqtxe23v1u3W
# DATA 299V//eDALYm5Z4+hNX8EEKfVXtMwp13u5pwtMzEgvcMsrBNoI+j3nAX+DrCj4G4irnhwcGvhvw+ywJgvVSYBMEX34xEkULGwk1j
# DATA nIu0z/1ub5YGYtq+frtOsO3+3IlvRXbnAcIU2Rb4WSrzR84FMW1DmEWNS2VJQ63p8yFENeOsjX9IvgvFca8/PoWo50IMw1ZzGfI9
# DATA Ac3O4XjYEmeBRS7UujIIGGmfhZuF/k5JXZhusq7j5iGWuGZ7Tf4X+POJWjjQO9XEULSmzw7wsX6CJeVQveJFYYu6SCm6b5r18XwG
# DATA mb7c+4JWeHPpfV0L+X/SKB0xGWqPRAtXa7RN36wa0kuPY7M121lzW9A9dU8DXUMyN2cA9PFdlG3UbZ9KwK/bt5bp82PdV6OPdURV
# DATA KaZyUJr6E0XVac7JuV3SyUeJhginKDAVBEsV79nWOAm3sNTsyoySQup3IJrKtdpWlhUOcV31XhOPrIkIuUKdqpE31Z/7jbWOv08q
# DATA rw1rd+t378C9QTWXLbMwEjuA1Lha39dLimMwE8GOIJ0xJ6ILvaZ5AsPlSbEK3HcY8Dw/CK9vdcPZjK8l5m/lmxjYZkb9vM+j+U5y
# DATA 3yxNooQitVlmqKLUHoxJ/lyN4fQ4p/pPUHODHLgHuHPgrAUSDF/I8f5IlGiQD/soZTpXNntwQrLiUg6kpnq0ll/WYwysjHN1DFFk
# DATA 1HvqlUOS+I2eF7Ii6G0G/rcg1ei3CMHv37dx8vHSavDko+x7HXPPXZMcytQriwRmO1u3mpzBsxGyo/NCzSztBFe1UTjZ6Qvyh0GU
# DATA QHN4okwcAYEv5IYCjmd7GP2og0RLd8sGpGny04VGa73JwLl6azKpnmutbg21TxAsC5E3aGa+eXDW0HsH43QcmgAimQkg7B3lYBiz
# DATA ZgIJXmRNnzI4w1hJnWylFuaFhqKWRe3BLvEYGoeJzwJcJnW0dOxVgXpmlBfBvoOWnf0OZXap41xaHj0+OipyoSZfrSdr5AXhVqox
# DATA /RbO1QdUY1trDukngoT9IQp35g1V7zI2lHHjQFb4ioB691P85ebtdl7g5sYvwuAYKGhVOIg0BZlllqOqOP3sfKCRj9VlDg3RuEL3
# DATA SBuoH/YSBAxN1L17MO6nXmwpuJsz4vE+96YThlmHKqeMYBp9M1F5vx/MyViSsyhGTWN4a4HQidAHk0ncC+rNR+DlWov1I7tHc6Hv
# DATA LvDDWVGQKbAEwgLgkrh9PlBC8Rc+K3QmBLopqnk/VkuZOkW7U+ph0xpZzi/qvRZ0L17pBlbBd1BQeudgnGKdBoZ3OKj+7N/UoJY1
# DATA JMc5D66lTytv3Bb14cKhGFhEAyUyVqTVJWPAJvmXzmeT+awsw3mZPZm8YUyXURsAa3AAtmRVz8EYvGmgNh6kLduONK7o2nj4XBv+
# DATA TFnGiCFk8oIhLtH5X4PR1RMfQGZwJL6Xg0IX6NFZTbxVvADqz5ZRqapxqRt8AnaCM7jIOBOgoymL5uGx6lBNEFnRNd5ObfCVoPHT
# DATA k67xdpCSryjmcCSwvwt3G8K2vv9kd6+7/nizu7f9vY0tIK47gBh/COsCFgkyDycmRbdWEbedqh6t7/zgw/Wt7pPdjR1I1osaPNaZ
# DATA 9vpKeFI1GJcekUjYiPHx6h6v7+5+ur3zQFanP4E+ickxTgX807AMkNAMz8C+3MSi5liwekL/Ke90LdPaBVvlkb+CTAB4CF2qiPgC
# DATA Xv0LDCi3CrAo4xqwKNGgTwCexrLn/XTgSRryMgLb0Mo/7bZ2PacvulihFXyo/myxGpg+p/L2RoXnBeoRI0rtNoCxumKCvneLTYz9
# DATA Q9aLGUYtCludLJUFCwv7VmTVbArbqIjqnfTOwFBbl6pd1/oSmRx+aPWd2g1b38nU3QKuZb7Vl8KG3NUlGU88qOs+Cdk/xAsxlUn5
# DATA S0Mp6kuLLmSqzJbmvYIS4FQSlB9Z+vuDo6McofvoRnAPGx2rOQNeoiRejxujvz4z2/OUu4LHguc+1ZOvHuo/ZZxVKzrciywIRnWH
# DATA 4cakat/xegIOHKVu5FgdbirbZe+A+wIFhEPkPczalixyOnd7qHWP2obCJJqmNb0oZdASrN2yZToRKfUeJg3/UE9woz7CHJn+zr3Q
# DATA Sj2wKx2xoNBKzq2QcQHSYa9/ph6qGywGG8/3r+sFuU451eYabgSKa90uZcQ5VOIJfbrgM1DUKbY9K7h56n52kcouovIGvQKZbFAG
# DATA HlVFyxj+/ey8cFywrkU07PE0Vz14djwzdnPJEdV9nYTnZrKDlo/ELoMbX9SfnnWV0OMHd6QP1Oqp5yZClAzzRAbDo+NiPpjYnzNF
# DATA WGHM5NSZ3peuxWjMnx2rQwJd+wB3eqI+ADaH9oUzUFj73boPG3RYPl4ILhSdYekDFPOsHQYVdgeVorzg+gFNI/6yGagQMoXXXV7U
# DATA kBiADZRSmTGZ6NzTZuwIWSyn6xa9tJrWWpfaCDJp9FJX6m7lSVAlwgMdVkuRg2qYlrl7M97ad5J165sE9hUl/w7Hit2yjikxID3k
# DATA gY6OxABgMzocAPI8QvMnB0pA7Q/P6A7YjDbkxOq//hTHp1lfezX34tdVzKv8KN/n8ZI2G+LgB7C/pzmcv4k557OxnY8o0ANsdWMF
# DATA STuaJ4RjolS2y3ddV23PTGXlMZe5xaxb3/YVG1JsxQwbyY7m1w5kWmzvlTBJPQA+450ou2RZOMIeBfeOMDhWhjKLo6ZKueHuJ+u3
# DATA 3r67++TRLvq1UDY9DoNoFsc99bI28dCKj/MX/cEzOJ6o5kmQeUwoFav6/XSUkjkIJWDUx4ub27Ph+KCW3mDSn2UuDyWK3GcuxtN0
# DATA nbfQ9Q6wOskZZSHznIpptzanDD2EApbr+GuxkNH1pqizJvPXvURMN+qVCmx6rh6D9Z1FL+ZTSvKjYzru46FKo7AEV0IkCIOsUR4C
# DATA h9rUhwW4FykuyE70m5JW3KvUUi2R5mDZBvDq0oCriwY6QM85Dj1vr6kbeqwRlNJCqADp+6V1h7Yy8bqsO0o8aRDIXyziPNaTMzQT
# DATA lEe3Bx/om1CDb0JVX+t482ioOey0NdSSu3dAePT26qqQH3TYuJ3sVrL2//7kf3kb/ADpvmlsipE7ncmOxBG6CyNlFwWwXvIuIqJc
# DATA 0X34j3a3tx4gpHrpVYUIztVuHOapITKYx4WkSpQvQW9DXnpNYeYSBACbV9IwoPWqKtocDqWazcqDctf+e4hd9bPxfPvxn+/curPm
# DATA xX+ura3duf1v8Z+/3/jP7dNRMh4pYXqG6F79PHk27037Cdor7iVf5PkEo5zggCkegmAP6JdyZn2gnqsDCcWjkaB4w+NMdiKEk58Q
# DATA YISJy1RHcTTWPwYTznP5+pGhx8P8hf0xnw2G5tesZ2I9bdInE0ean0yAVKys7IGLYaIzi4KemHAQcbbSlZ3t7T2tqScAYFOugZCK
# DATA BjUlW3mw8dH6k4d73e1PtzZ2uvxlenM8mdmP0pUnW5tejQUSpT7/W9ZAU0OiZSv3t7f2drYfdh/vbAOqpFvb/Oj0pkwq2ez7NcIS
# DATA TcfQ493NvY2r1lKQwH7/4ebG1t6VuzIcUEjgo/XPulBB98PP9zZ2wSnSBsqYl/BcidA4hd29jc9wftN0/8loMOusPBDSnFX649Zn
# DATA bRau6QqC4bZH+ex0PP0C5IMmewT1IcvFVM/zCuWSap8oWWaABmwut7LPKT07K8Az2+rCCNkoVzZe5Ie74HbYNmeSz2NStXFuYq8U
# DATA 7dbwxCvkUondBE7VVjLPyv4mYTt3Vj7tAa/78CzSMTUXekk3Ptr8DGZn387EFswExjp2nkJ+6CEknNGPFDM9gBV9OpJCMWFP9GkS
# DATA TQk4QUU71Uu//vgxtOQ1dB9XtkjtBuEuHaX75/bLC7cvtB+SvfuP4x3heFwuRmYL2yFr5LsRZoTDqDIHPpecI2KZ5FD24BA0oGZc
# DATA xWFvAj6sXZK56WFFymFqHf8rE9LpWwrvQCe6xbiaGhrZHEy6TknMqjcwGf1W3JASuFkPXgxzBBRaTTANAL4YFF3cMIe9YuY+nmPa
# DATA XrxB+bc1CV65nnCxQw753XwM9aj5G+Uz6WqUOuZXEAqprczk6VRLC8ZMVYkJoCfUVz1Qekd6ut7JYIiuwIPJXYxiTFspmf0tiutg
# DATA kso2j9RBILv8APp2jjT+Ijk/X0kwzTzLlvAbL0EgNYKa6ng81nKnEinHU/ChaqytqnsIWHHPcL9NZvfUV4PDkwl9mqvrUENHf/1w
# DATA rh5P1I2Hizy/W13o4kL3CH5ThwaDI7z7Xx+Or3OL6uk5zcNFUsC+SM5x9Bf2fX86nsj6jih2uGSM+m31KFVt6v+AqOiFozTBOLW1
# DATA 6XyYa2OcMCjBIUpHRzOKfaHwY/yAQPhyeIDroU+nu411TU1aSgz8w8QSZdUWqVuR+NDfzTsE9KD1cr0Rea9i0upE1U3VaVCg3qig
# DATA iyLEixyl/Rw9IcJt9ZSwp2MdxyNIOzQF5Q5Ombnd6eE0DvG/R/jflAmVaD8Lv6goyxnGDtVl8XQw6o9PaxACy38bb8F1pEd9M2rV
# DATA S/JGPhyOwYEfvQXVqO7nUyUaIsEAORLiyRMml8nhVF2nc05WTvPy2suPRaNLSDlZX2MPXG0fCKqipm1rnIxPwW+PZOkBmKWRLYNG
# DATA V/EJsjtrzl4o4jcATDqAKmtaQq0kjN4UvVT/+Glxw55/9ePpOehlcBLUBVbxC9DrNB8pqXLz4ebWRmnyzdjUFDjZ3qSnuDMYP3Lh
# DATA nLHaQ+ygmNOkiKR5MlGXeTyyCWWu4YlCGwvY0jVGBNEStKPOCjoYic6W1ZTAr2WbvuYioEESjYR88QTFN4NVdJCoILzusoR3Lzka
# DATA 9p4VmjXfUwTvqQiEp3rVAudw55j73IT4xOxwkvTxSvHvbWNEQWVdWXiIiaBgMCCdvQWLlcLWSN/F+MyLNH58ogslG1WzdLUWeY7g
# DATA z7W3T6gPmthIWF4WUdgZCaDtjKsVOnRXeVdJaWMnP5pTeHnC5XVoRL+Ot7fxtIc+VPom1zz5Am5PE1COt7Ep8pbCqFQlErXTJu7F
# DATA Rgye2EPdO+pbtD2o20Pbg9ZozCS6mbfG7cl0kGbCKWECeW0ZC02MsDLDM+cEjgvyhecchuY7z5SjinGeUltC5+JEbEdKy94FhIka
# DATA oox0F+WJRrkaRfZ3V+vn9puLNEjlrHMzTEXVjhwo7yVvcc1vqduxOkBPTQp37ChnH5Rd5L63r3BBrSc3qoYIPEfRBdlr7dkxGM2c
# DATA sFRbBH7dffvt229X7WDtSUHXK+E4qXoOfl2orWieHg8UJ0jVMzcKWj0oTbRMkxH49OnntO+D1xz84RVBt7/I10CIa5n6pztXY7iG
# DATA KFXqipmrXwvKY9TlHyar49Vbt6rm58kI3L2TJx99moh11PXK8BJqSKfwFKrufNZjsBVdiLrh8y942tztbu7ubHxc01/pvuJo5MOS
# DATA AfvfhWN8jXFyEJgdCNoI4epJaUz9SSBfE2fQ0C9jj1i75WU6LaujpsPPXMu3G02jvinU3TeviUOM8mxa+6ClSEP2wf5q47ud87X6
# DATA 2xd8oOs8pKySysOkcLcwv8B8dMIXfbIXFzFizaSHjqIXnUqciGqsX4bueYkmgGeqI0gw48Dt5hOdESymUElLv4ZsEUt8hTZ7uxRx
# DATA YCFbrUjtbcWIZdvi0EncC8wxlgHSdzoYdq7ypH4DIygdRdxLwdsZvDnf0JrLZAKsXDU5dOGeXid+d0U+ZtS1cBc4GT/PHQZ2VW7C
# DATA kLgtSyIqlDBaEGD/AwyhhUdZaB0FBwF6B79uaWdzZLKTGG/FryaGpVpnB6plGRaL6kmeJvosZB///XBLM9A4BzHrqS5gXb2mVXzg
# DATA vzWG6r9DpvY+8LRLsNr4JC1itcKKrhgfgu84UaVPfXX6fWrmqafF5qeOCvsxLgVbImrAMHuNo/XGR83Wzc5bmVZi1ywnVby1bn9l
# DATA H2Q+a/VXBXu5cI7Cyalkvf5O0tQBG9tf63i4RkCfSLCwH11rM22BCz5RkJPehDCbqJpbHR3dWwcvJvzCO/3Lj+YgH47BfX42Vh0Z
# DATA z47R/R61NNLlX9HcmNWCaa2FOFT3fhMIECG/DuO4UduPMLaOmBmdgFEyOzB3pjbKP52NkReOzlLDitR/M4G6iGYieXAXMl8cBvMi
# DATA HoWbtngBd/c4LYdn6uCjb4zxmnE74zA7Ky4c0vgC6WSRdBVWXzJVC6UPN5YbTXryOm/OBZreg1PSWrl0j7w5BgubmrmLyxIlNioY
# DATA exrcz+vsxAgHVt3uWZLJMnF3z1YuuZB2My6VwElvd0/ciswyS2DDvDeaT7oTzDhLiJLaYdJVb6h3Jo+7zJFFQZSkreodFOPhXE0v
# DATA ARM0m2x8IgXTrKhg2keaIXGP8KsWTPPs+EIgfZiU4wjtcWMKvtBFTnm7WGIoMtISdSoCiBBLrm1raw495s3zDLk5t8azj8DjI+LS
# DATA HcB2MCAR8vuHW9+rQTuG1y8g0MEUsJClZsH080LCc6CMZQIk7czg6QAl3dQupuyh6RULG2D6DE6s03UjbuhYpVrYGkY3yC5RuINT
# DATA iZmb7+99lmXxZv0qHBnqweaOO6fxSigO26uoFkhjTk0wXfoBUikY2Zp8ysKV636RZZdeV+S8cnFiK8zHFabWO6sIrkpnlcLcvQ45
# DATA BzY44BE+EE/Xgg1wMpbtrYef++lY7O+tDyF5ikOfKs6ND2xalcVlehBTLPPhhW/w1CJngf+MxrWsWv4uXXFxFJLozl92d0Swy5bb
# DATA ER6xE+jIRvKuUSi4g6PLoeVQNFu6+ftyJxp4XK8HvFB4teijT6u6Lc+OGu9awEveXIfHg2F/ypuG918lZ7EsWXKQUBzjLnCEqG7G
# DATA 4vjpvVPg8ZlS++hzq/i3g9wDvAOToAPfCN5KEGJuJAMgOuNMVRbG4czqnppIdTE4c5a1iKyrGYzmqNizppt1MZhE/ELOIn3FV+2j
# DATA McjI+mJeMPOOtDnNTVgn/nYWW5fwxQMlyPjIsqilYBCnEisAYY1cxgBguL81ATh5HNxuoQW0Fttw4FAY33B8phxiiu6HNwlvJ9fh
# DATA K2t3b797x8IDwGeBuO/TMujcpDeYFpjXuojB6wpMeQbpqWtMlhEG0YXbkuF6qIoldqLA4CCTMqWrx/hUX/tKIEsA8eMAYAUQSwbT
# DATA MnczEpPf1/gAcj50cehd8Jpp45/OEZdwPZSFHSF7ltkVYhS+w5R6xJsCnQ1I9K/B39MupN6y+xWN8+Z5VbMk6A/VMNROZE+tImk0
# DATA 8GvKfMnQDaeUDgBMec72w0MtOtG0knGwKy2OReZMsrfJV4R46ZggRAp2bHEH+4dKJPgZbNbUcf/SKgqsRSfh7GQG1WjWOzzuMg6l
# DATA GBGqZ2HNrzK/O1Qd1145w+He4XbRsy+Lm2DSfUIz6+xbVLPV+t1bF6nf7eptx8PW33iL/gYWnJQrhxgnS9XeJK+CVP3BrdKeQJEI
# DATA orOgMEbaqa41i+M0lOaMzs4hcVSDQ9VYVHsyGph4lSDIWC8Vd0AHCPVbUgdGYPmlMdBluhJRCpK4g86cipJ+C5/VwPdesapCRmrp
# DATA TpBOavkO6g7VgM9j9XhMbiPsD/zcb91CPKf91IsVOOgVx09H7CiUNPL50xGiBTm0FDYiVQMqOsRUBfkEIEvzwyQ1m9WUgXFRCdAM
# DATA ZJFMljSW6MRCkDDcatqmvv23Wxrrz9kQiFSCFgmIAGDlIX9uq1aviJZRIfivLgSKjGLwgh17J/PR4WxOYcOHx71p0U7v/eGP33u/
# DATA lqVebWBimeXFBPwgsVVVPdThlYJWcgSfRhd156YK/lk1LMawSTgUtpP4p5670Xkr5XQy0cthyf/wA2fZvsP4iv8OtRiEMQO//0fn
# DATA 97L1Q4fHU5C5epAnCgb0HqS5QKWGfmYqzvA5gynys8K/aZZuE2+r8EG3JO5yO00fIyW7SNjhmqFY6gIxLIBkoS+uegDH5pC8IT0c
# DATA MpsPV7/n7Lfqz8bbzbW15qr35FZTBwJeSCgtnhEQ0kkrQQ/2VztQve6yeLHWYXhrRS/SKBE6nYJYPEX8Rj8qAd3pNlPkOjVNhOdH
# DATA p10dkIB4IiYttpkeemqBfLgzLRgCt5chydGNMwKZHt57iSypbn63LkklaCJ1HGeij9C+rLblt2G6y59r6Fo9rXD+Dk26YH9Kl+kX
# DATA yIiUwAijThvwmwPN9ezCvw1QCQCbo3lUZGhWWhS9cbGsBnTUYNtqQc08cG95hKN+/iJpB3NM2+F4gG6MUOQ9uSgtF0cQpxOL4daj
# DATA kZHuCz59C4y2zpqKTWmK4ObET/edGn2MPirf5i7GrQhm4Pqa59SYxStcM0teLjXAahOHrvYW93iyB15IUp8DY6ebibNdw3KJjwJc
# DATA DPIo1LWbwWYMAOCAp7EUs41+yFO3W9QP9RxD6EzGan0QYZX0fseFCbQeeMD1XUaKxr3JgLzjWt/cLWGmGMYX6r5jK4/dAgzZcUpH
# DATA zTpBqfAC4cOzqgX7eE6hEUbqMo0DLClyZoFGbyoOo//iALCA5E+Iwc+iDQGyLt+IzC3CjyHUED+8KObqhMfQn5fo9f7KXemNAO5I
# DATA XcUHBKiHWg3doZSNTI/RB0PnJpG5pbUjCV3NnOIBpLO8IZH/DCKNan7CXibvWycTR7UzySj+wvMn0V8LHxZYPVvhIpOzyDIC85w4
# DATA Y3B0mHJ5HGS0GjVFOZp0IQ2lbnqJuv1IQVDpBgr6BVtYr5RFwyMPh+ggysYQS1KEzZIQzSSJthIvBeClKbYqjxC0e892aEywQOlK
# DATA tM5arNK08vgj9yiRYN3tbvrIiBV8lsUhwm7Sib8k3fm9zVvpFpBLbJK3IZ8gDUVxqAQTrZFaCXsZnzqXMmHE+T0wajPZAM+S0djb
# DATA Xp4elszWheY6whNbx0SejJ8D3oNRkRPIjHgAjp6+dkDGNtfBe0hrCCYE2tZ2NcGC2WAPoK/AeLPM0VC5CNO2r0aVNZiV+BiYZLVj
# DATA NHBD72u8WMgNQ0UYNlE7UDcRv3c6G6e6YdcdkmNGhxQD0DVxZtoRV1hdtJ7kI8xclbFBAX+QctbtcUBzaF20SObNeG2RO2eWVQp8
# DATA uMQmqwt70bOLj9jWZsRasIHvbur8jf2BwKFMQ4VjuEwcWuxtJjfKXWwnI2EOGD8s7lzi8D3OVIKJtvcOJ3QqELY98Kg11F93q524
# DATA 8dTLuWjEQL+8xfNHaJfPBmtn2VJgYN7SUSR4bO00lcXylWumHRPAz8tfGhcMIbI2/N1lFschWOHS+M5wvqbZRdGjDdq1/a+lJX6E
# DATA JR476UKFzFF6Ca+ehbWFW4rd9nhnxb1/wj2rB9wOJmGZDemvay1wmWOfqJjHXJlj3xW3sOdiGNnDNNs3F29lY4Ki8WpMucJni8Pe
# DATA qJQlap5ZF6xwCX66osPX/LRxgusENwVuKGjSMVAaaznce9goOR1PBsjmAK6jCfpHxLCq4U8Nb9fsy5RH4N+hGE9QK9clXZXjDrrT
# DATA fNg7azjetQ3wrm0CpGtKPlRNF9VQOs8m3Anj673INQp8SLUnbLlnFkM5+LAO/GdtMLE5OCG+NW2mKA2oH2hAnZAkMJgErlwx9WeZ
# DATA D5etDa8guh/ga8Zarzvo+jGBP1ETRSVEgtAmReBmi6YFV0GNlm3QR7ws54PJRRMCUVfCNMsOScfi9eTO6nfvyiEbwe0oNRAsT0cG
# DATA duXxuGDolQKULaqhpHFUDb3i9ksS2hB2wp8wRdXuevAT2rkRSPy0InS49kELo4d/zDgMWQDvYEOu1KpfJCEDUNXb0OM7d25zzHHC
# DATA hofk+vSwcdhTVajherU1VPHrDuUGw7aizc9700EPV6O2MO5ZbRPuKs/LReL2p4pnHaWHM6Y6mJSH/SQoXWflSNRKhd3HnKZdu5fg
# DATA FOnrNG93/dK/iTvkA6LZUoZpANqUna/V0cCqU2f7TdoJi2yOO6QwnaD0XXmcnB62295yOEmOZLPuIfQnwTFKDaKedni+JHfGjjgV
# DATA hZHPRRNwDhRT3KdK8AiFkmtFTyMMFpzHTnpT4KPg0U/0A7k98gWzx1qws3wtVXGsJvmQUBwOcgOxm17ienGkxAVoknhjlcGV+qO2
# DATA oQ7mHQ0C8gUMzve1oXLECxG6Srhx4axyT+B9JnJdwmcl10lXRAEMrMQXTsoM2sf5cOIY/B2XIWv/0b3n8mXKjhq9dy2NUWS6p6Nv
# DATA AJoOiAEUDnbZ9WpwN9UZtG7Q4KIVXAL+zaktix0cXqqSaV7yHkydXWKNo20KbzBHGi0V8lZW/r2H6CeF1OH40OA4MLLe0eFoNiQH
# DATA CPWyyy67un14loaubaaoyf4SOu+aMuzBe39nY31PO+zuPPh0Z5EzL1hR7morihs04jnf2vZ/3563rhv0ZV1wYcoAs1nPnPTXxHVq
# DATA HuEKSv9keg7z1d34zBY/A0e7OEQFoF6AndKZtriOr0vhKzpUpXA9rfTTqCX7CnGu5WA/HI2lD44IQy9a2NIAAuIMkfGuKHUtFcV6
# DATA XBnhfAM+lHKXumqY8CGaMkXxKVitFjO/tSkLnb3TtVev4q2mfaWr3NSubNZbqTB/SD2bUL4a6+JK8Mq/vl7GlfASGnm2qm6NpWNm
# DATA qIUPxYx7NrTli4EitqE3qgOR1K1XX97h1u+vcRZOWtl58n3d7iWsydkPhjYOrQ5mCLBTqW+dLOrrgB/XbQKO5e3H/mbt+04WEmLf
# DATA 9/yo1o1Y9/kYf1q0eao3UMUeqZrIyr3wmpNYPpHlkxnpRRnr93dlyXy74aeFDW8KKfXSWGxXI8/cE1QvlUXBjmopoewezoZImQeF
# DATA BqdrKIEOlYuL8XeFcCYAEdP0KgdV6r3AebwJus0v8rOiJjlkjGOUBuFGhtlTzY8a6l4FiWzcxm1AGfiwLdLV1b0ORfPP2PwU0xNU
# DATA o61E0sowyHxJTg+ZLamJ6NH6Rl/DX82Nre2Nrb16Yn7tbTx6vPe5ebDx2ebuXlWilnJSSQfAM8zSAipyTxHlxreGoOsMFL1OVORS
# DATA UAZlBBxAHYUtWXjdoIaQjp4YgD35/CAAshJothXgHb8HiCvVJEj8AaoG3kMcAKJKWwQVD8A1UKz2XknpegHmEMnItKp+4kqslZJt
# DATA 2nyaXqpN47H9fDCeF91IAEn0uiVxJlC9Gy9lJgdVixxZ42wPhK6QjZeZrITxi790LMvOqxWBrGRB3QI26L5uJ2icjvXGs1K7U6Yd
# DATA vGIfWk8vyKAjwhPwJCz3UaL9sugbZ9SgigukWc8Rjc5020UqdobwmkinQMbRBhPoAupJNHAL6HAnsJNgNS4KRDnG4hKnQSCljDGQ
# DATA 75wi1rFWH5FMRjdasLGwf9pzlbKtWCNogD/k4zg4+9PXivi1xWGXnCp8vITI3OPG6HbRSaLrnthAhjxnc2/LmCGt30grkUBj7tFs
# DATA ub1Sr+3ubYltexEHPEMByzmG7tSwKdo5f52IPtg/jG15YghdLjxnns9CFm3aK9QJzmxYpGRlnCOA9LU/P5mwZTPz15PUrkbBehV5
# DATA KCxJ7jCvIxYSTrYMWoiAXARilLfDhQgV6F9c1YSxdCACbxOjL2NQbHzAKpMLLi1xVlvTBUSJ7KJ/K5GTpjcMoyDLDVsKsO2bINTw
# DATA 95Fulg+w8kKwaMEjdH3ZHVfyqcSRc3KYYbqyKyUyw/deUiyKc3AyeaFoSoPGfcfjVxIvwrhonVTK1KrfINqHui1wOW+wIzp9B1wz
# DATA rYtwB/MDFYUYczaYiUYMxl2notsNbrSyCBLKxoSc98IEZ6sLP25oshpPFGarQuG7qjZ1W/c7AinN4oUHIzRzBB9UNRCo7MqmzYn1
# DATA 1EnOqGws0xnmJNPBNW2zoKGiBqUjyjeNIlJZtKSD/AYCfKs8LVe6wyKbl04i0i+5E2X6VroJydhp/FIIfK7IFIAucbSPFfvCIfl9
# DATA 8Y6BBCJxwo29nph03RTBu0RjGGjmHEg+p24MT7iGWIj8Qt0+ONED9F2lqnSREm2xIu2NKNMiqiy9vZvOhaHknhDGa2Sv6RXozh1D
# DATA 2GH03lFpLANKWtgSsrFVU6G1A8S3jG6Hf8bUctU71qO8Fgap8loaB6X2TX+QYOJo8AIClFSPG7SoArno+XjQL9A8dRNN1lPF+QtF
# DATA bqfjwqZUmBbNUmXCt3DB181eWv1w5b7BfAiDp2MzXdbo6Rg5PRgiqKgM2F6aAxlFLm4IjOwkEh7iPrX7hAMC8qlBBKnFNjAzQK2f
# DATA OtLFre0IgtPtbdEcOlSqWSYUnAcDvhucI1eZZj6zmNAuPPOCAxQnkpfSCvkk1GRaF/SsEh3DKDd8hic0HBgs5VAqVqxWErrWMrRX
# DATA u8deOR+drKza4CtmCQpKOPRy+GlPSeB6bdfjQWkVIJDR8taz9vXutNEth1Kzt9FEyoRg57s7HJV1kW0ezOiyLODNbfbKVPZ0xP3V
# DATA eiODXQw/WTbXpfFC0Y6Ua0azJSwUJeSHbmpvmu542gsS8r0Ah4ptivJp2cXP2zsyS1XAVEwVS2RA5qTH//ryv6I3G2zLbyj378L8
# DATA v2urt+6uvu3l/1299c6df8v/+238z0/Kq38Xs8vl5z0EhUMRzdYLSdPV9+bn7GR4yby99eTxfJo/BrydkjS++aGSJopo6t4z8xiS
# DATA pitScH99b/3h9sfdx+t7n2hJw6rsrek6NWejqySP3nD8jHwtwaVO16GTzd7iTLMy4eyj9a3NjzZ292xGWnDoxVdgan64Tk/v0iOM
# DATA fdQ5au/eCfPZQkoWUTuapze3PjbfqPfuC/3h3TuRzplSDzYe4zS8u7K7p3rU3Vp/hA6vTZMCiQj+yh9tP9nZWn8YKdAQ+QO5MEr9
# DATA karIfXNn4/7G5uM9U8DWdNA7/GI+4Uq2Hz7o7u49+RDMhOl71/pj3GS4gd5/D/6bDHujZ+3r+ej6++8B4D9iBhX5rH0dITnVUwyG
# DATA e59jPd67ST/fm+gncDuwnsDv3Zy8/95NrB4iOTYfbGztbX60ubFDYUKH45PJADgaQqlpHDWEUbvzzsXTH6it8cnGZ5GyR4jBf/cO
# DATA ldnb/t7GVmmp27eo1MZnextbu5vbW7toKWpCrzCy57Ao8N8f0j/F82f47+zFjB+jXJg2X3D50/xAHdXBkWL26YXa/YfDnroi76rJ
# DATA phulvVwaXXGhQ8m6IWyjD9m4EK6xGqqRtXemN+mDJ48fbt6HjfhHu9tb3e9tfO7YReLAjC4oI/cdZoIQYFtR66BQqBBe48HZLHCX
# DATA YWDMKNyrF+a2BP5jVwBAstBYk0hzLM/DyB/k4ulOfjjHsBBap4jHSzCPm1vfX3+4+QBnUV3tkLLiN3p6kMR56KUeZobNFpw5uVYA
# DATA 6oIxTtWvtXdRn5E+fYrhYfiiomNPtnbXP9roru/ubuwhCU4zB0tdEnqZHg9uFXFIdbizEsbtNY2uqgE+DMg6oHy87QOTQXh7DChx
# DATA vfEDjZVo/uw28aB/923ES+xNZ1EYNXgBk3BOoTnNZnpBEYHTmQC2a6bRj71u1D5oKVb748l09OPe/MWPR/PhjxW92F9T3frxcDLD
# DATA PzJV6GmzeSP7gHuF2T43wyvBEffChZ7PTLhiMT86GrxQ2/c0hwQ1fKG3RCi7wopGMGq7/TFK2pfed86y8t57P7n19u0ljsCD7Ufr
# DATA m1uxRGCGmGGNzSnkxZ7g+qjVosM+6I966qc++73icDBQv3miyiAjL3NCdffkGZWYjJz7moargWoq8D3VlpCs6e7ahX6Du0SxOmmU
# DATA KA+xg8mGspZ06xQrzTTLsstOfJRGgy4zwMF2nNLeQIIFvcnh3mdqaqqddjyeLrGvCZTCbuv/vydcgOl4poSlmSKb8AJsqTMSf+HZ
# DATA 4EBNZYGKCNBHv7izurqAZeME7X7+6OHm1vdcT9p4PoTq3AULGpOLsr51X4nX2ztuo7VxQQ6ncM1HjE4yTZQ3GXUjrMz0UJXBYZnZ
# DATA +nRnEz27SoZg560t5k342RbojfP6s4md2dre66oPN+6rfnx+6Y6gB8LVU0ks3UNV35OH6zt43SnNBtElwwxRFAy9wLZjSVsk7bGa
# DATA 2eBwm6PN0ao35BHvZEGma3uW49rO7knvi9zm4LApQxCi7+23nW7bP8uPFVI022pA1rBRHKtoyg44NoduD2nc0InSKUUzUZcmxaYb
# DATA oN+ed+G01F8IJ1YY1txhh45B6pjb1cYTz1mjqavqTfeo36YWAwW1HUjE+bws8wc3Ekn/YY5PaE2r6EelzhqsbpQLWgbXuZNS6dFV
# DATA GV1nd4U8AbwB/Fwq5QdHuB9RJvS2Nzua0YzBTdFOC7GX4PWHm1vrigTBy5j5sStysGBzmciGomS3vHcSQfw2QZlUYsmcKBp0WxAv
# DATA +8iNuLTPF2U78eka6ncebj7a3Avzm3BvyzKc9I5m+XTh6GJ5UNCN3vZ5MBrXvSHI3ycQXNMdESh4DVs1X5lf9JH5ab6pEK5w/Pc/
# DATA Wd/6eONBmFqlJGrYITEtbxObdO2OBV4LA9eMMNByQ1Jdg7CwScY3dPVxX6mmH0Sc9eYN7yOxWxpk+0Qxdn+t5QHf6mwptg24AGLl
# DATA hu7EIpErqUKUCmJLMdG1MuJZK1quKEmVJfW4jDBFS2w7d+kA5IDmMJMhJ4k3yP4q8k2JdrPFsVMl9PlyxsqF2yO0Mcoj7M63eBNh
# DATA p3TOAr4Z5eK8JqBl0zr5Wky9N+mdQRngVgTxJlT+TuRxoMuvTti1zL2eKBvX+Whzd3dz6+Pwdu90l4HW2rrfvqrRIr48nVLGBRd9
# DATA Z5ofDQCyO9XNgtYPfgcsDhuSMBv0rdGzcAE3CQOlXcUXCLHDT4H/LeByWhPgzMkD9a/MiqCKT3tDTA4NbSAKO3fL5G5g/CbAcCHE
# DATA 9l4xI9fTGn/P5zLNn/eGaVaBBGyraQKMZR2ruj/G14QNjMFuXrGmm9RJcds3MHTgbzwWHkUXuu+37WXInUxr8CGhDtNnb6Av0x54
# DATA y0DFRvclFd1xdfXu2WjWexHVUis+rKbx8grrSB8jmjFUjPVOM0a4cI7wsmdTCl4sdJHRACouUU2SZh9zNOGpyGcsXF0DK01xeJyf
# DATA 9LR3ekHKX9xNUGhfv+/44ZPuW+9gLTVTWoQanxZsrtjnPnRKRgJFBR62o9yHd6jbd2yVV+xSxGCk6se7tWrGhQEK++hNtnrCcz3o
# DATA Y7wcGPQoisAEMCC+I4Q+4/wHXCtsYx8q67gKZ2v8k0pWXRaLmV9WQxprT6trvTbBiOXla+KnTVJDG6Bx/Rw2+0nvxeBkflKWYkXm
# DATA U/FSqfCEc03GbKcrBD1mzUzn2iq4IdW8Wb19dzXrZNkViI2MGGf0SJw9WqYq3HaGFDCbAF7f1vuUAtz1RrUW9Mv0ED9wItqHfcQI
# DATA hO0W5mlx4qMIISkaIUX2NRcoUo9QPWweKvkLmoJYyJFulMcnhs+N2Y2SPn2xuooKbt0P3iX80yfe2QIMoMtPkEaDPD8n/f7FhdMd
# DATA LdjjKIXNCw3Y2bIyPVXdVYTn/sYn2w8fbOx0Ac5147M9ryc0cxCxUvPm1VUKp5jUg3qhzVu0FWFS76zeib+KUo/ztHcwns+MTR5/
# DATA 3RQNXDQHmLopR5cI3qZLaTp3Nv6HJ+py+UBJqh9v7Frx0UH8KXh3ekAQ4EcHgN1oDkV52YTQOmmG7BN9Hxl5ZlfctlrJSdYEWyfc
# DATA pJvpUqMBcVut28OHm2BEDA35hoJ2iCCUGoo8WV9nQD1XJKxlqJomauRBWMEfsgvJhbzbBAl66jx3rDoMPRiJGaH9MvCFgAlr6SNg
# DATA pXVxROrotqJRNKmaevIn8/GMHYMzQxqCQ2Oj7XOB5lhBlxhsWZJYTaUykzAK9oqxpi4mG64HPhsE9VwRf56fVFVY/f0V5LidjS2g
# DATA C1KMi+0dWj704zLzruZCLdFM66/pMch/bJ/mZZYylbdNDDAG16QJhyvTRMxX39va/nSLKKuWrNzOi/1W7OvqO2brGdPp2ehQKsKE
# DATA rqsd0XUtp6P41tTfgeYCFUkwpJjCIarfrlLayGBhEtkDpc0ltNmf7sjBOhE0G5/df/iNq7lZ9QORNyXKblb+0rDxQuK/OhrOi2MX
# DATA qKpqu7gWCE+37KuizNoFOmheDqIFfcftg3d7TUQwsN9HPioUN+qiq0WbE1wAResCqBHnWyxytaN6asmLdi2tA4FvpZnOdpUFN1ju
# DATA h/rgZHDIUys7U7IL4PSNp73pWULWT+kcKtwfcdobAPwLHqZN+M8dxUiO8xdsaKF1MbXV/RmJqIIrtHjLH+UFKkdeO82uRP/CpNvx
# DATA wPzY10wmBMUopoddhw6oQ1nMuiWkwVK2pnwV0AAmvtRmibGVYQdMObMT+EXUkOBM+JszbRqYxkqTpugYz15cBapOGtwjTS5nDlWl
# DATA UVB0WpBPHh6X55M3dpBpfqjukALhfzaeoX6OYksBDpYTCHJD6lYokgPy+5Z7o5pC3PsESS4XaE7Gk1rmbXhd1o2VcliSY69Zgow5
# DATA K0j1lx6YUv5H332jHBAS1w9yZjoFGuungrdhvnXxy88kxCMLh871tqI+gfASBebSUlLhRhsD84tGXNBBkYVL/H4Sepi3Sj3O4sLd
# DATA 3s5GaBr1zxQg+eOwk5s0Elyg+BDIXkWl0GKlvhyOT3VEcBFD4ZDpCGaD57lmA/p3dzauMZopxJCpvVfLyiaw2v0IF/N1vLLKLEBx
# DATA mBU7MFxRkzIltRHFdTPqrPx7fZT19yxx4S4Ac3X8y3KQlyXsVyXGRQF37AVANIh+tSpdHq+4CS11fKvtdKW0dH/wLC+AUnNUTLM4
# DATA 7t16+26tvP5vwrEiCrDzGs4Wsf9dwgGjZG3foFPGNXd50AdCPxiMxngEHZ8I+YX6mbUWeswu4+JQfg5tWl6355WfEcM1Hy/u4wEj
# DATA BEjnkhN13wWgxrt1W1O22EGY1wdrbC2V7/t1JsgeneZ8Aj5sNWx48Ud2ZhukM17iO1J4mQla+4YXfzlXnpKOfuuePG9y9AH7QfxA
# DATA y3nC4fAeUFcr+qsm45+jaoJSsekSTg8sIXsk21zitLqNxaMsk/0z+hoEuXEVNsaLXQKaOr7tMbwST1x3TJfSdy+MQcxcRRNir6pe
# DATA cd9Ib8Ddjb0z/a5d0Sr6xWBEWlnWaqFiFtVa1mYHr9XdJrTdXc2Oah9j4x1Ozu7ARyAogt9cZIj7tuPLWAv9T4KgH6NtxII8ER2c
# DATA NfdRxDBEBVi5a+c+GIKxlTkfRGxmpW3ganjj/WTjs3CgWG6pwBCKGNizqk+rxWb5aDBKnA6HRraYgS1ir8fqKjuPJS5l1JQ9X8Jp
# DATA ERhODm68k+H4DCDVYhpI+1bdZUz0rCMBY36jKQbDRjZw4/maTj/mKpKkLpSqCHycNpD8eJElYbSK5xqcQ3pHrA+3LP19WesiDDUN
# DATA Al4e51OEimRfkhKI7zjb+fDJ7uehz4hzq5eyrQRCqhKqIzq62AxJbcRoFsmbyrHoJ8Xzw+kseEuPMUxaySyu6ze9eqh2xocPIRnN
# DATA 2jIaugBZy7laLJPCRc2L+L31YbBY1Tjsl1mkq+eJ6aq+IHB6bZgfQRTk4NnxzGW0xVnRBEqsaM2Jk2hKMdj5izSLZ7gnXK3BAWuB
# DATA Ceagef/Bw4ecZWNe5F2EOxD4PkfzEeOQmC3FVRC6pdogvdktta0sBKTqpPmqLJGm7ZAu2uxNn2GPQBvHfTvsImCl+QXOH92JeLDg
# DATA 9Vy977itAFIMRN63nUpC/SjMPd4P4Y+u1vXqt7Qm8Br/6kaUqLrFmlMBCsas0ocXlH+z7lTjlsI3utgtTFG3WppAnQHS+2J8atVo
# DATA Ua2hDwtAaK/JF7D7+a5JFoA0zfzafry1vbf75PHji4o1pIPBh6d2iO6uoPlTfNQ8sSYUTP5ADpKgYClm6nDATDnaa/3e7kTNXEx5
# DATA Ty0s3sQ0w3HfjA1Qr6zvbW5vka5lV+TFXvqQRc7IwsNVenoWnqDoaNb3th9t3u9qY7Lit90nW+vfX998CO7k0ifoWzluyx654NjR
# DATA spNiBv8Mjp7cMFBM/O6WGI7MUfSqlMeMnYL5nIWVuqXlXuNP1nw0VxvSWnUcw1VdeIwM1FQpg0ZbFgqVsWO2ErLYq+0nMm/xzEmj
# DATA gHca2Z50TbtFN/116mpzufeJIRmEpYLwfUK8dA2fxoWFCIUAXYgiKJKpwVame3kzSam1IoW/jVAK1zmH3uj22qIS9KWk5yD2+5UX
# DATA bFjQpa33CL9fMoT7w/X733vyGHFaq0LSKXdSIKzHVQBjwIwES50id+B5hs5X4tvAEh1VDUx7p/qaXXJHcG4HFqfHcxupuvmHGRdE
# DATA pmqbYsWkYbDOT4e5krScDdSbHh6DXaBVpn/gAqqvEumnQiPxBnQKtoNGhVBnxLpvW5fAKEaBSoEv9bajWEO448pwSqohMtxrLR9i
# DATA x+lqX17UQ3WEnhCcsk6Q6bgW1Q5w6cXqAS6YZctrCOjEplKSsTvLngLnkkxhDP42lIVLDke0dBZJUGI2rEcLIGpAnm4kd73TkHyi
# DATA 2GKVPDwxi6QuJl+uUjVsQvAHT4VnYxtimgsKr5yCW03uHHbBRerJbPxFrkTI8bBfT0b5KSOe1plFSeQOvQ4x0rZi8yuUdJ0Cu0XT
# DATA jpgnWIQFUO7nz2FOxTfuy6VupTTHqA/7fHdv45GQAfX2cJpQm6Um0MvABQinSLg1eNH0XA1G+6+uupE9ZSsp1DjxLW0CVqIlXRps
# DATA tNaGiLaSNU1HW5X0rB4IX5KYtSKUTFPiFm6Z8HPa+63kdY7SReb7Dmn+pPcZOcs4PDQ9PT2lEDbYhIpsxXcqFFAvLhfHzAzRm1/c
# DATA F+pvPkIsL3HSHhAb5G6HLBnDPk+bkqfyU/U3HDhnCqHM7huYQa9WvSh8tlM63PAA/7iQMVhmNyFv1m68HvLhjeTWohk0X0hru/bX
# DATA c1ZOwhCSc2cU2IlkoqPBaFAcl9EzRw/KNwjhMZsfwOb3pS/cOTKX07OgiOMciCVilEFkAluGogRNR7WPLkVFvk27n0eTObka6JXu
# DATA CKpJVA2RkGJOPUnl6npqfP3jch1oQ47BU/EGZ6iicaPa4yrqNOtZJPKZbkQuo5HRi7zIdbv/gvSYRRHNprNoK1E1P1QnZIS+cqV7
# DATA VqokuXho/tMvrmwB5ArqJcfx9cVuImcuHWOqxQSrLuiTkcQtOXlzMvkSZjvsrCekIg5naMWiollcdheD7Wi4fLkLYpJ7eImOSdNL
# DATA CvRxZD9fwodV6NQT84MWISLyR2cLFm8JgR6LlV4iaJGXvkVwcdNqNO7KA7yzVFKip6Z63LrOy9w49nbWt3bX7+/ZaCUNhx4ziNtL
# DATA DUqlpbcn9+rAFZHqcxm+4W7MlcsIo5FPBduxIqLlLAu5Xv5iokRZjJAU+yDInu4sOoO/08UTzo2u5DXXpbuMemTRReRwPkUdVvu1
# DATA ZCi2Ez3X3AnadPhenX/b5c+0YRKSVEF540+CmRzi0xlcQ3X3zX3SnnebkWeIm8XOO77BmWnrDixU+9O8uqIuJfkURGelShCp0iXJ
# DATA 3eGIAZdQEXBdfTP3RrIxCtZS4iT0wNPBMwwGc4+W++mKaxQPx0W1ZNWb/pK3fXvGnuWOHKeXF2adcnDxRETtIOZGxCOVt6F4H6/Q
# DATA Tys2uq3UE/8A+KJ0/JjAfcMbJX/g7erysdttGbleY1dtoxEZF+XbiDAqeuqj7pWKo4Gpnto3dbob9xKdFBSoHp6HClpUjx4ZHDPO
# DATA u9xuCyZeLFGFhucyQ4kMQJJA7OByXIVtM/e3v7+x8zmElH/0cPP+XppV0S0z3MXHKxxWuJLh4pCts4RkmdNu+oTpl/jjhdSycsDf
# DATA Jm/kAtcMw3FTNZdzsaXQZyO8aXEWQR0FZmWJyiPK2ghbmtWfWanwI411OL9+S7oHfF2TFkJ/KfjSd853EFYaafYZ27tWv5Okz/JR
# DATA PsUtqT7U58TT+xhPxZYR2Izv4gJh5ELfktUleTboDSnaWp9Wxw2HH5bHoRmXjHjU12XinI3O4TKhzrqDbyjWy1HT6BiLy4d3kfnD
# DATA MAiGDACXq1jg1tFgikEmI0jPxCV8fwlt58ei5QmOvUXxv7ToihJgA66NYdPV3teBg4wXukXNLRu6FQsfeU0Y7BDA+H2yCTqRJdfI
# DATA 3VbnLsmWHGigzXMWHKQnMb9BYBTrtwxZrKgqFhK2XI8cQ3NZx5yxo1JP/wqUcaa39RBoL3vdEcTChZeJA6jyMQRQtnz6PObL68L5
# DATA aZ2Bz1Rd2+JKyWSwkjILKxQhuswM4M28ALuN6Rzo2EhGBQMCx8+LwD5iHBFryJtjBz7D4WeGc0mWwclaGZ9D3KB8rI52OlVEc3yC
# DATA 8SEYc67BAcRFTZogK1E9IHocFI5claFNkGwv4gqvO2HVYuYReQFQ18yNOxoQYFBHltZHARzQxq4BqbNr5jjsOAY3ezasKifiYs6X
# DATA MVt6WdW1Df8OtNdqVmKKaycEnabbxrlwbfDblwxMoSqpQhKm6PnEUvIq3y73jApsQ4S3CD0WopxzE1kR9mq/VZJFytz/dQDU85zV
# DATA P8sYq0yn9Hf+ZUVMcpR6L0EyCGEjoBjm7hUN55LkwvTODZhxaYIoJJ53JJkQRfhZ58KP9ZAb6sobaLlNdCm1Y4QPxK4ZkVHEVajl
# DATA YvPynSdtXWT/kpRFUwRvQTl87jRQFvq233Fd2urLfWUi/SqEh7r/uXnjhP+VdqByq8Tu+fCMUZycybjKVFeARhFy93hwSG7Eg776
# DATA cHA0yKdoyhE/GU1Kd7+2eJNY7E6QTOGJqK7dDvl4ZhWZRT7Uev3akvzeozfE/zkVY5OGWOOREryZYZltwTLxK/3GubnrHkWhtS4N
# DATA ryXBJx2MLd2OwNiysf1f5CBB+Lg+gf0/wmErvQB8GdZ3E2IlUZgSxP3ssqiUs95U3XkwABz6fTMJ8DKYlVFBA6lf2gEJb4SfmJ74
# DATA nq8WguvOHXcADOFhcevOefQ3JAoQAxYqwkuZxp/lzemz4figlt5Is+yiDsh/7WHv5KDfw2ItPwNcXedyoSHEdLU+hsooZ8VY6M5T
# DATA 4S7lRLi2zDa2sa4tLdvGA6M55rGlYQU9MlgG9Omo4xZvjIuy1tlhS/pmOKTUcfsxM1Ti+7OM8i7q++MYKowe51rER2TZ4HOpDb+s
# DATA o2PXsWCKR0EWSClfMV3sp0KOjHIfJIEp34Si4ljE865MPCvbfI70FRmTlbv0TEmxS2MpYsrw8LJGBetGtdi1rZXez6LQ7OHX5X4I
# DATA keJL36w+3tja2FkXBuVv9HJ11fuHtfOLHlGpzIus4KIibkQ2qiGml/Sg0JVhmM6l4ivSZa8+4HtUetPMnEtlVbm4h1QVpI/xJOg+
# DATA 3th64KLrWntHiZR8GdVOaNqIbFgc35JeE1zTUuO0+ztCCtlgTYJQuU0+5qpI8+J5jjjjNYW1yRD4tn4G/rTUoh7Ya1nDmR71u966
# DATA RH35+eJMjS/207ERS7IJf5Hc13K19Jj964PXY6e9hfKmjddaloXxprGWyLrXB+O97xz6ar5G37+m2sBVGXjT6Fw9vEkrcVzGOh0u
# DATA Z4cslQoIPR2wNtQQKhH2uZt/VMmLU3SVeoZ/N9enz+Yw2Y/xTU3ASrfTTWLgycF81FdsPFHkrzdMgMhqdlEgYRzPZwnOG2i+IAMD
# DATA 9LlomkTIUDMgmnd73FgtbTQkMhtoLtuPjSKh7AuSNivLCCQWNQk9NTNGzVr5Hc1eY0pun8v1hyUgYC+HNGEkTMzUxqluDeboCp/x
# DATA tlm6g5o8N8Qm0nwYIdj4O/wHvixww2TR9OLwugkdD84/HeBQKYDOFvgZdzxw28GXTvZN6xCg3sTYi19Gi6H6NyvJKy1zPGyKp7Xz
# DATA qsbyJ3PVmSIRuxOJYnQq62bvm60AvfD2aTBPjsjpTkDdma166STwm6gyNbTzL55nO2fLzZc/Ofx9z05hP5mP1N0MZhK2DFQ9LxRV
# DATA LZkTx2YSnRNtPMEf1nght0DVrEymA3UkBDQzNb0MNnMWsI7VRYauCHJI0IHzFEswU8G/4dIf9kfJxXDPbQMSQTFT1/lp0KE1RfLN
# DATA cTXpbUAZZ1O6iAQB5qR2VuJ2VqcKSBsAF1fEJ+p2UdXV7cJqdLvspwBdU/LtrIY8R03YH/z+/gfcCfeR1lI2J2dvuo1V9b+7d+7g
# DATA v+p/zr+31tZu37n9jn5Gz9fW3nnn7T9IVr+NCZgDSoVq/g/+df7Pzxh3fp3UXNdba/XrKLJcb+2fXx/0r7euo4A4U3RGHbnr9euY
# DATA W0M9fvm3r37y6i9e/vLVn738xctfvfqzVz999ZOXXyYvf5m8/J3667ev/lQ9U09efg1/vfzq5W/Vx0Jwgir+T/X6n1/+gyr8k5Kv
# DATA 6on69y9UC7959deqyMtfwyvVqCqqqvwVtKb+71fq6a9f/Ux146fq379RH1KNqvhvX/2Vevnzl79squZRFXa9dX5dZ35RnXjvWn+M
# DATA gBOYquP9p09H78EfyVBJau2nT6/nI/Wf9987znv99987yWc9zKtU5DN4iVo4fI9v4PDD4+eD/BQAmNSfWhMHj08H/dlxu6+k08O8
# DATA gT/q2ubQKJTQmLfXbF3Hs9mkAXziOXx6n2pp7EK2tcHsrPF4PBwcnnkNsDDXKKaHydO0yIdHT9N7CU25/3B2Nsy9Z4OTZ84TdMpr
# DATA 3UvGBz9Uy8+vRor5QeGDXpE3VF/EI4B/aZC4Zp+GsyM2gdf/9eT5oJij9DzLD8bjLxJMsqOk5WfHcLc5VgzpeDzsF8hSZ8dKwu4p
# DATA 9poUJyCA06UE8mQnoFdXzxV7O0nyXgGGkNkYmGsz2Z3N+/8fe2+75MhxXYu+Sjlkid0aAAMUvrtnhmf4JfGYpGgOJYZD5I8CUGiU
# DATA BkCBVUD3QOOJoCTbuifkuDrhG3EV1xH3OM6P+5+SxWMeSqIi7BfofgU/yd1r78ysrMJHo3u6e2Y4KZFsoFCVlR87c6/cmbnWkp+N
# DATA k0E0BcGT4qwlYAhoPgH1JOeaTf3e+4iZAyYNsU/F+1vvrxdROPeO4zFByDu35aY7vDMoCccoRtSXklF2h/h+O0jJXtLbuF5Jj4/w
# DATA G2NT3Duh5G/TxVuPJmN+q50St1I6CsP5uvTQBJV+ml7wMV5R1I9JU4Csf+WWn+AOTBDC5N6d23IjfeCegG4CkUI2EQ4m4XF7qODU
# DATA qbOMKUnO08NoZufmW3CDuOkB/YDWUXZw53YgvQ1vtZ7vYYKSK062iIhk8q1CaUyDY8I6UVAeBz2plneBv+hydBQo48MbNqT3g+Mw
# DATA QT/mtKy7UrKfKEzNfQ9mATqwp64Xb4cJmns/gD2exMlDbhu+9TblR1UqCiwQc4BHdf3cUYJSWVXMsKqEJ2Rkqt37cBRQE86Arc3R
# DATA OTJx+kyYb1qh5Gv37szottDDs9Q9lt4oOKYP8TGixNArHHEHgAAl/4zWYLgKS40rHj1L02/eeEeInnrbHF1sGS/QdHhYB7x016W3
# DATA zu7dGUTHWb5laEiLltFbzOeFDpNvitcIrOrX9EKaP4PZV1V0IRUsRMbTAfXqXHq7NNptyivsXGp7TbWrC1Lp/r0fJN4soowtZlRJ
# DATA NLQMF1QpcTxGdfuo7teDcX/BC5/DccyziDCQneQej/beIAlOMOJgByFqmNrLGIc3iENpykE4By8izUQIAy/QtyjjWGFmihymTOrH
# DATA BPUjBNOl1i9if6a8t2Fw9+4MaUoAS5zlexRZl10ViB7LbAPpZopXlB7deE+3fS4rmXwanrnPI/t3gsnsELj/OOgvkSHv3//Nu1D+
# DATA pdV0rm9jUEJ/Ur6cnH72Wuftnbc/z9uLWV7CyV+xj7+ciz/fw79ADv6K/ftO7v1i3v1GnLtYpF1849Cfnx7EA/75vpNG+jgNtQe9
# DATA r92mhAXpjezdtf+0iwxcE2TFjIfqqCWVncyKwzOqiVQV9KOEnS8HAgsVwdXDkEa74JTDcuMwSFg0YEJOmyxrXGIHTIWIJuHA6y2i
# DATA 8RwlwPiYSpEppz9M8QijLZ0/XQK8IfPofY0H0iIgEDgQT8fLivf2XGO4PtTJ4fFRceS2OGKdLY9rKBAM4GE4TMlZRKOUGRagr6cp
# DATA MyZ5D8Lwofcp2Qq2helFilE4nnHMC5n0guEQrQRAEgzD+dKU8G/iRZL5aFU0QjqplyymBmr2sK0qTCrem0rSCFWKcixmQCvAmdoK
# DATA YeMpYxi6AWINMUASDQ8p7gnGy3nUZ3RDZQuTOfYKHFERAuzj0JvokFZ/FPYfcuiUl4g4fJrLzH9+9v+kqqyIFvP+orQfzygdxpNW
# DATA m1W819H+Hq/vM7cGFWyJkqu08ASyeoxXhBNqqaFOlCO31NeDiMaicVhiHAi9FABlqdtplnPqE3NubHqG7jA14vERBGVYs3tvxCdT
# DATA gXmoSNnD1ieLwd64QtbETuWWFCCcskq9HCNcPxRDH8WpNC12LyYM8R+G4Szr1EG/D+w/jtEZ+n2+foSEInAxguKJK5O8B9JJK957
# DATA Md+34Faj28OEmwx1aXoUEp0hw6NQDxJkPu9itInmUgRK2u4uVGMLMm42c9Vbda8MHxFYRBFPKDFTFUOevOQa8m3KsdkAlYJGBPv+
# DATA BjLAeDjIQi2URPoE6yBAFiveaxh8ZA8DmiSBXwxpbFHmSu/BSTH+TUxKof1LT3N2czY7zXB2hMk3BvYvg/WvAOrnQRPh/e8+7sWP
# DATA CL78FEI5PbbSMl15goceE+KJx+NyL6S5cBQnB+mEkh49QbqPJ0FC1nBQPcRKyVGC0M/BcZDslcuzYBYm+4f9eEyPyCXCZfuHGL8O
# DATA au3Zo9u1SqvpyS9Ia/8Q+9lpyD8pnyTB7KBHFviwTGUbPAkeSzLRlDpIND+EikB5gU2qhPXCcjwcUoEOKr4fTp4EByOk85jvGUB1
# DATA hDtJmYy//3BKfffAnz16IkZSiqazxbwk+8BKeAK+5jFnUb1L31mRv48HUUpueEk/86uH4/DRIXmLo2mZtw4e9EOIWx/+hHpnNFyW
# DATA Vf/Sl2l+SqAFfvWg0Zg9OpwJODigmqAx06tVavh7KC1wUJs98lKa0gw8q/5WKhqDx3Ser2kqr76sWjMJBtEiVT/LlxLlQNqjfCJ5
# DATA ajWrhzSVSimdWcwq3YeFajzABEbVScV0MV072ZXHVjZpmJqmsvNqxRxUUj9mhIpd42k4uIvF608erxSUi28nICamkjigloFXGTyO
# DATA Z0GfZoMHlWZTl0bNAck4hgQQ0jLhwQgeSD2av8hGUbgmJlK4qA2meO9iQt1imb/6mLo2LOagXmhUvotsX37WtkxN80TyQeP13o95
# DATA isRunHrlJ/vWRTRl/Mn+ig3zTPqgVq1+O2d0LTK6DdaF1+/v3o8z04XlVtqW4Wpjq+tCFPJfsi5K/lV2feqahyqr/FmMuLw6iFC3
# DATA K6ejhL4cVJ/kkiOs/sljnbnqE1MhVi3UOlVKm4wt+ml4wMiJ3NQTnh+Z/n2URIPDIxqGKnUuWa6bVKtyd4WLZJ7ZNBhwMm2kUuz/
# DATA dqoNSnUIfQdq/8db20iXrlbxmzpVqUDKV3hEXvyxnXC7WjWPVL1Kgx55MqqVRn5pVC/N1BBensczenxUk9FPXof5FWCyJFSCPjT8
# DATA 3WS251caeHWpVWken5SaFXzZpxG92lA5VXWyfzgmJEQmgbArMiC/0pDAGh6lcqVab9Kjh5PgkSpDrdUfHapM9WLqnxMqaJ0z7e+W
# DATA uZoMp6U6Zc3nikfWap1zskZ58Zuozvy7+c11eTO9xFO1TinWiwnmn+Se8QQVrIvWavdHT6LJUSk9PjJWw5prh1Z/VQYSLObxE5kT
# DATA l3i/gnh01VUgTFfzq2TIJUyY9vCkV/ZaGNNNRsRJ2Smda6tFx8XhcvL985MwnLIl1yrNginXqk0zrJhqW2e5TyocvZC6bEtdNqQu
# DATA /dW61LXmV8kg1vohmkvkC8TjAqMH/Ec6nq9cK/99wuGQc2uh2E83vd0LxHOpqP5dQOBPitDjwCCVw0K3fFJBNOgxaBr4xmH0KBwc
# DATA /rTMMRgq9yE6ZbmGVj6EtgfVNCp6wxBthgWUk1MWF/QYqeDJJxWCNLEeHMuiTthC2+VHPfqP2fuGsXcxmaYHtWHi0b+bxjfuoJy+
# DATA VyHkQK/hsvIQq2FN1qSNJnUEuXsYHS2S0ADJ7Go/4GiolU6l4ydZ/0SpKh1+rZpKnG8LncLzNemjFQX4C1XTrGZmzXevt2n1MA9I
# DATA +Szs3JnsSqXhe2X4a9q55Bd5NBjm76KqQ8s93qEtk3BGs8K9eonsnBplr1qilqVhI8vRk0o/SAaPLc9ieZ0Wu/qiFaaLZIjD4ufg
# DATA i+1wVN7rzQ4w+y/3R9F4sFpMvqWC8HmpMlnQpPSxDRD4CiWE323j6UodnmB7v40Gumv71Hr43KRBtkH/1unfFqBVoZ3YPnMNwDG7
# DATA fHfZANSNg0EihdFQynwwnY+kTvb86b6ny7KpJfxV1PakYuKmRVunYYCKhUHC3OIpNCAVaBw/XCu8Pj4gRcQqLSfX7qBv81XPdn7t
# DATA Kq5TeaL5LjZKlalGHD285HoJy+c8qSC2YNCef512iTfxYs4qRNS+pSLw7QI90F/bAzkt2VT4ODdYCdyzx3lP2dwWG1AlY//RWDej
# DATA tPpCXYajkxEfy8RodUCTMh5FdY4OqCjzpSkje8KKbH/PYexKU6Nm1f18GVZ0LHIN0m7Ypase4q4yL+Cot2RxzHH0eAe4UZij0MhB
# DATA 86aoHz62q6Q4H9PdUXcP8bsVaRSaXh5ZIMpkvbqDm5BnvQDTDZoP7mAkOdvwzDcf34DpVjuE7VPy47VX3Q2g5XPpzSzHrH5KyblP
# DATA jx4X4gbUQYKjYnREoO0W2zQN5MskMsnbTKe1Oqnc0DV7QQHb6p604lsLuKA4hAsgUEl6MinEIwc1a55Va/BIKV0hq+hi8GYQpKMw
# DATA X8E/HkWDQTj9JNeB/kKECIPp/Al1t8cmDvaIobs9N8L8IHtf45yub1dlZ1PHLoTdgunyBGHoJ1gbkVYeBpNovDx4nSBWTH659PEr
# DATA 70Q9vYf+3Xgaf/xKaUJ/ON18n6e6HJAfjsapVU3+7vaoYimPC1GpYtCqgNf1O73c7Ja7sJpEndddD/PekXPsq4lPlmLddvfrQOcO
# DATA ALBo8p0sl1bvs2ygCf+qbsiFNXimslt8kkbsLFpdmIluMIfKLBqPy0l8cj7KVph6Hs5Mq+thtJH9hEHc9P+GGqDnCOFxesVe8IR/
# DATA 0g1HQ+Q4mKWEStQHewJtWyA75vmoNB/ItIzr4gC5yfnRnYxxvg1rPalQDsLHPJLLAH5Qu12usW+0YkQWaBDMEC/ms8WcTzYUK0vm
# DATA VLzbv4xlmzVoFsfcgnmcPNZudx2WFYvWA50x6Cf/ZRIOomDPgmgtGtb2H28MOtiRhnoLY6+KKuR7i8Ikq96JjUVOY2C6K9Vk2wzP
# DATA TzfOPwudso6Zq12V+fmkCbo0eazmudGFwJgGq5vzY798/RSyjsWG/Axxx2pZAQybp+X+UMcYmxZK0Q/es+dStnn6BfisYeyqXTTq
# DATA bBdchyWNcjfmh8MyEnphr97NGic3ofAlTKemmnn3sHvpdy4uDyJr5j88kJMpmXLPeEkzLSfhYNEPB+VJzM0iX6l3rFsT48S/W/ru
# DATA gWz6oA/BEP0mmEaTLGSU+flDXhSJ1vyisyGnfHRflG5Y0otRxYCH4GNuTQU/rJCvrNRZowKjADU37NH89KGZbRRvevIkt2Kod21h
# DATA hyD98R5NxlNe+8S+vIPbt09OTion9UqcHN32q9XqbbXBCxuIXosf4caqV/VaDfqHl31h8Z5sAKTvfNGTgSz7nvBzNR+fh+SCeM9U
# DATA vVofNLrY+HjvDtOe8G6hd2str9Yd1f3jzvf9xnGtOqL/dr5fa/009/DQH9aHdXkYWcyviqbkIcOnL2SHJvI0mecSxGO1v41vzDZj
# DATA keH2lviF981lu+vU5idz1V50Psh29Jg9AOGA18KXZgOeVSXdqtdoNL16t+H5zeq4XvW9WqderlfbXq1Rz1fMoDXohdXVWm3XvXqn
# DATA /qNauzX2/Vq52/T8Gj1e7RzT33eQdLPq55MKh8Ma1zFPFx5y+b/VaDarzTC7WDZNX195KVLt1I4bfm1SLfu1Bl5Z7nY5MyojXk2s
# DATA 4pJv8P2q5zdqxzW/Pq7Val6z8yO/2/npu41616vXyHz8zrhWbZcb7R/5rU6+eJ1+NwyClSTbTaqV7qjmVyflVpX+OcbHBl2uNzqj
# DATA Wo0uN5v0zzF9LOS81+pVG8N1OW9stFS1fZEM9QAnFB+rSPCBsvBDnt8fqM5yqKe2B99qNVu9Oi6Y6BM9wv87NIBm9Yp/8K2wFjbD
# DATA 9qGKsR18q9lttdvNQ0EYB9/qDfudPp7gsDP9PGjV/cGhLO8ffPzKg/AoDr0fvk3ThQ+DEWHP0n3ePpbSUFhOwyTCs3pI2+l2DE8V
# DATA 7LYkyJQN6QeCJj0/H3TuCBAwtxtvpOY33wupT0dBSZIuLM0dFgNhAGeldqVxfFJqSyCME1Y75XaZ3m+Nb9FMNZ9iMVBuwzzVMKsP
# DATA 6Bh63k/k7prlUKVATr4B/qcfYSfR4wssD2RrARIBLMAiCVpVLwZuPIRoixsx8lGB6kYwmyttaaVo54E7FdlbsTGGDdeJVJ6s9vWf
# DATA oKt//Ap279EgEfXnvJN8yhsgvb8EcZl3957ZAln5dBEmywe8LyBO9tJ9615z8/0kCZaVYRJP9tY/d388pketZ9Vevr8KlyB51M+g
# DATA h1ewHZByy3NL75b38SsHdgYn4QSnvEXg7N1gtseJGlVyJk5+GC5L3jAYj2Hc+95jEAfQfyUBIeTnPWUPJBPQvn6bqnrPytQtcJ3t
# DATA Hxr9YtZxoZcuxmPvVW9PclEZBSletk+X1BVKSq4cWBk48HD0UzgNmNb/0HuCI8/9EeVKveEiKeLxJ3ap+XC+FFuJ0j7Wj6fyuP7h
# DATA UNVFrvzphvKXJN+wkulRNFxqgSxTLdhis6YsQxwSX81ksNzD5HnfNEUIKty/3Pv4lW9J5PfjVyhpkBaFY4jBVnC3Op1BN+LbYSHJ
# DATA UXyyMU0BoxdOc7qY7EWD/aw07y0mvTDZ4zQ/Br0g/VrRtZl7dKA2ke4JLRwSF14MetPHr+DrberO0fRQH3ORMy6vZLlfJMj+Dz94
# DATA pyI7Ln/Ax0PoO1jgvNfAxfdjpPNJyXuMhJ+gMeTRwO5I8vSb45B5Nz5+JeBqCCrY/Qfum2SMbzq/6E2UY1zqj6P+Q+pT2Hr6YTQJ
# DATA 48V8b28ffRyZSsJjAhVZpigdKMwTflVVIVnB+oZuBcwm8HK7nuIpNjTvDacoONoGDzCh3gSEIW8eU6bfUZwtlEa66E0iasiSFx5z
# DATA s92jx/hjBewz9PcN2Zi1p5qaE6LpOE2FfgSdkGi+3Nun9Ke44YnK6l8iez+WAxfBcfgJZbJCD74Z9Ed7avMnv2hMoDkNhNSORxfK
# DATA EL4iPz/+RL3xL2QEjFL+u8c30Bv1cz/+RLcS1T92x4MBdF/Sl+tL5szk+yvkVcaLQZiqbGQDIv1K7zOb5Ob3NYk+Wtja+oasPeBO
# DATA u7cEL6h5Jm/8eOerZJgPpDg0wMhnnDd6cqizupc9vqZt2F7wPl2cq6gq/XmH6qACyF0Eqmlqu3eMXECl+K639vYD78eVCn8elNbd
# DATA YRqKEHCKYnI+eHi1CiOZzlURRrfsGVOtZh/6YjbQm8lzG/hVvb+mtr2v3+N+KM9IWrylPVXb2XEmlADFcVjhHv5E/s2bt1nwytt4
# DATA /CgzcL4l1c1GP5lKMQ9vbkJ5mNrQpIJGRCIrGODjV9bt5LOzxb9LxvijZICbQZLP7EF+1yOxfFtnonzyxrZRBUEyNl4Lv2zL9oHK
# DATA y8egAp0Q9hBrM1nYZDkb6lNnQFmP/kr4bnpEk0FAH49hvGfeSxcLVqZ7ywa7OjQHKtZbFswmsxtlO7p+AFeNh+ZvaiSXG8jr09yK
# DATA wRjfor8Xh3vpmm8LJ6qpfq5kZkLmlF+VWvT+9m8p1zAIGr8me/Qnfic+CZPXqfL2TBVTR0iZxE2/Mvc0oSQUnO0aJybovuqhZ3UI
# DATA VGre6OiCbRpM3ggSILpuD5r53GSWyGXZ977zHW9PZ+3uXZ0TZIoTMiZg6u3uXVUU2C9ukWU9evNfcBaku/HHfSnLrVvSUArsYOVQ
# DATA Vz9/yeAOvu3LHVmyUh8YHauZR1KMR9KGuMEkIr/tq3sK7kPSYivlHIYpOw5qed2iazoj9yP0RcsoUBzTjls7cO4hehHyqMyUKlkn
# DATA sp+3ONyoEMfe/t17jBk/fuUtcygM3eTWHmDfx69I16Pyf1e+8xyQu/s8fgvb6vb8/Vso8L//rvIx/W/6hp4lx/GcQ61eMPdqNGO5
# DATA JQnwYTNKgB5a/x4CT7fzt2bvqvG7/uM31oM6Qzs8159I55YZYHYg0x3MdgezzzuY7Q5kf6MPZHu57cbqHPRzfVDbRM7459wJwLF1
# DATA fPvBjFn34NmiAWRN9Ont7HbeVszn5J6v89wvyqnG84hb7EAp518izvfu0Ehb7IZ6kQzZMCsVHVnvslbw5EIw5m/5g+rFxSvp0v0Y
# DATA lStvWk77Ohsqjn3vBytrXwxTCQ8UDv5bz/AXLgdXwOweN+0BtTv4YKi9gIeS+RKbis3zM+ENSEcBn4jVFuWpDRc0LeTjyIse+TUP
# DATA UV0PcxBK81POB+9SiuKk4v1gFk75nO+Qz+7TQ+owPxurR2mNYHVkk55sQ2DBJ9xNb4ZWAyU0VbwBOzLveIUYt+YR4PPEnG1CCwSy
# DATA j3AuzdDw/BWOOcPgcLqblSG89xcm3OtNcZnZj+QdEf20mAE2pBUPWIp/TBlSxUMEeajHDIDUVLchuBwzBcBwkRCKWKyyIXwzD9ua
# DATA FBx6c+jtPPSWtzDHr+P4dS4K2zYCxOvi3XmALWwWHQReg9gmiPMMA8+z43jb5i6xu8+z6epySI7XPxh/YFFEbcnR17ixMQgJjuWY
# DATA gK5kFQXcm+zfkZio7oBTXo9CI0lq5jkzXGVXOCrG2z8qTd5EpLmwqfi8IQoXJwHvN2qqzSThjHcfVWRkv815LGRVohDGHPBth4zq
# DATA p0w+zQWTzXqldYXZlMgI/ayjNHzhjgRaVab0PSZT5qE7MQ/4WeZ8vPle7cCv3rkdK1RYvKep7mluuadWVTfRh+yu25KtrCgKq+va
# DATA VKtg9GDWDeY25RHBBn6CgUQyoffynmBVTrUaCu+lTTO7JCNPdMwvmpGfnksN3JYkMH9StSXrtHYq2SW9Q81cuWcBzgATMmsAsKmp
# DATA GDRKt19QqUD8YgDlu+QMaXwW0Kij1lb/h48Np9zzGSgaRxslgiMr3v3BwOMzsQoWpNp9ZhjSewdrKIrVExMB42kXoF+XQC+DUgHi
# DATA NOLgjdiFQW+bLcZj/nGBZVhy6lGiwf8P01CYd4TERnh/ol5EVSxU9ZpESts8FmxTzgLBEgALhtIYiTCviVJMC6lIUxn8NMsV4/Ux
# DATA CPStUQ4+sBcyXyZXGg/w0iTcGt981Gw7QAecHXA+DzgXAJJDzg45b4fDzwFj5Yf0Nu4cqXDmBQPVGzLYXOBshHMxPG/MiPgwnFOD
# DATA To+E2i5PvSjaYvEQfitWFJAZU6LwIRZBciE+i+2K0gpqy+KdUZ355zSRs+7slOO6hMwMSSUQDPYpgW8xkOwyGXY8HGL7F2j6eCxI
# DATA vVF8Qj971ELiLrmuK54CF6C0pNwdw+9inImHPDBwnVv0lRKz4uLknd484Gjm/QTuamw8nSmRXbR3OCgX9AnjgEjzhEasrGTwvGWe
# DATA MsiGaJZMDcYpbxcD0kERjwiLpXpUG1DjjWg041biYsopH0phyqTiCCMSdDqSuZOAGB0viyeEGueKXTAAKnjoaaaQLeV8I1jySLy9
# DATA oGhDCVWijXUZH6j44zAMqViDaMjUfjS7A1ADwSH2MGIfApnVXLZgsI4y/YKuiF8YAnofspyPxzqFSJCRFWvTIjBIpqgLYhBdb7EU
# DATA o17OYc/YJLqlkB+E6ZoCCqzImfAqoaoxdUKpHLc8ASs8jGyMLsheJwnXgVg0aUnjSCjFBYMIZ+/E0QlOVWSSZL0fgP9lQJVIuJCx
# DATA H4oPnLcgMMFPPJSIqw4ps9gZrHsi7xQ8qafSmup0GCUTXhxZN7flQn1IdSPzcWj9znCMlGCSYVunHmTQc7b4nUr8Wu6n+mBzJCig
# DATA pudBKliYRyfvXU3uSaMriz0wlFaS3yaGTJ3nIcNjTA0I+FJLB4t5hGEjSJina6KYJ5n9VAYU6EtJ2JgQAq6rKcXG0v7VND4R+0Qv
# DATA oS6CMRKErbrAb8Sc/hz7KlHb0hepQDOEEnhoZN8muMSKK6DzUytjS0M0NiJdCU8XEmpuqj7CSFRhUkJqchyQxo6MYIVBNjcM8xRh
# DATA uiyyyZr5hE0ra+F8wczfQLT/5EnJaOjMjyDymyxtBZ3/7+wXp78//fr0f51+oTRyvjj9E/3/87Nfe6f/Ck0b+uEz+vfXq9I5/4N+
# DATA +JJu+hL3s/jNn85+dfqFR19+a0R0vqJE5TJ/hdDOz89+VfLO/o6eo2dwG9RzvqY3/YFlfP6BfhBNnT+cfnn2S52ZP9MtvxehHojt
# DATA OC2dF2A2g0EZx5dowOnRn3mONPsojCmdJOprCFbx3nw0G4t/HvOIGMrYkI6iGY0WYysaoQdHrCLOwixmkM2F4vFY+Sd6qab53Sqq
# DATA g+VElZ7qKU5aJz+/0SPITQvrrGuZ65PXyUzH3ApIl10uPjAWvmlz9zvynT36FSvssF9Tbj1Wm1vhTJ3Azo7NdvUSO1h7Dxl9onFK
# DATA WYiRwS9qDwGZNAxzwHRE/oTrken20zlmqoXdylqaE0mYQynRfEVf53zz2xzQXNOznpXMzvnFcDo7DglcBxLQgjuXBAAvSXDzxpz/
# DATA tfj+nVz/RT3/zTh+Mc/Vesg0eJ6/3nUdYjxWDbAUT/7Va8q7KuRBr5vM1EqiajyqswQvVcI3oVRNquqm5CkKbC8ZLeejCaciB0y4
# DATA gnaV4FFNli1E0kA8ZnmZBVZqwZI+R23PVXxWjskNg+MYXkFpzegc4wUibsLulB7UiEGdqzvM8IIoFiH2AxhxEkzndlisH8+cxo7T
# DATA 2HEaO9epsbOrV9lpmrMrSr5hyH8ZxH8VgN+p7Ti1Hae249R2nNqOU9txajtObcep7Ti1Hae249R2nNqOU9txajtObcep7Ti1Hae2
# DATA 49R2nNqOU9txajtObcep7Ti1Hae249R2nie1Hb8ZXFZtpz1sDvsvkNrO6trzTpo7XLuq9rAr0+N3tVo5hrRmo1DrjVYnr5sThp2h
# DATA EjbC4UbKXp8TrbeYBqTPqfqSDFNl1BqtvIhPnSp8jTRSu+E1/KoHdZtaszuudaqe3yqo9rRqzWant6qU06h7jVr3R7VuY9ToHPt+
# DATA c1Jr17zqj2rV+qjRPq7X8lno+4NGr7emEM1ONStEze+aQtTzCfhdf9BcVeyhivUabX+katFSzzEPrKjntC6hnsMWa6nnkPHn1HOa
# DATA jU5wGfWc5iAc1jL1nJbfqrUHRj2n3+kNB91MPafVatY616+eo2y8zGZs/EJdFHS0u83dtC5QVWc/Uuoen5Q6jKRya0zN/uhwZ6Wd
# DATA 4ttUgNsObQnEUHfhaMHVyO3YKa7K7aiJZseAVbTxIe/kGAWD+OSg6iG6UfV0S+YEerhfr75Ch90NNG/L+kmu1gs35dbKxJ0XxHAO
# DATA N+wHWPVWSiVpXaRW1m23pKyGGuXadEfJLKNh8nd+KFWNGZtVfHKtfQ5GzFWe3ZiqMHryAhTiVHacyo5T2XEqO05lx6nsOJUdp7Lj
# DATA VHacyo5T2XEqOy+Xyk40FPyGdQ9Y/GP7m9jOXeUxleOS30psi/uHTyyZnsdSb6iMu5wMTh2ZZG7RE5Df+fiVW6vvUEZ9qB2Kesnq
# DATA jdkt6oAG3cU491CJBL2HY1zS8xnKj5d8Oke/tZilivc36gy8dSiND56hrcmgTBbK+gb64dVtHv+KqsJgZlNUXpyqzB/NszLT6Pjx
# DATA K+9YJ+9MMWi4VCWQiW7hnI87gu6OoO98BD1/IMydRXdn0VdPDW7k23wezqgXbDzXW2xyGo78MQEtjDnN2FIU8W00CIM0J93CJ6LB
# DATA bAnlIvY0KQ1nck5YM6nwVrrCadldz6BzEZifEb6cyfkUJSi9CiHUmfDx9Zh2EflbcxhU7bJa5a9X2BUmyJ8UG7wiDtc/Znzm5gpv
# DATA twX9Z8jpmOxFqVXVm1neDSBmanT5nOd4t+4ww6f91ApDOxAlDndiQJP7mNx1E6G7GlI5re+pz5vvluP1zHLHnzbfyWOuopnth5vv
# DATA k3Gby8+ftpDKy0FTTecuONRmc4eL2cLlnrMExM9tWtfsF0TreajT8wD5pOu8WGcFsk0O65tRQFA1W16y4Nr4z9/8d1OOYsat+p8x
# DATA RSnGnHEwy/hX1VIi70lLFqBIAEaLmYphCiZ45qIGW2lEVsiiTMFsRjbJ/Lo0MKP30SR2Opfj/+BjnYP/SPPQMlc1L35oktkTMm51
# DATA WFzFvOyemZ181l0jO1htAme4rIpiakYfvaQLHAtmS6F7LSGAImvrhZooM9SLNtDf/8/NDaSNXprnbTQDGXKqG+jDk5j6aEIDm6dP
# DATA +aUKgtCYtJgiEkkuaVbx3iYvD5AziY+FkILKwIQDIDY4CnlYRQPJ/mHVTqFmt1Ct9fStYkpwY+1ihoWLNss//o/NzaKGGGkVoQPt
# DATA xwlNRkzPmaqJsFzmaU6POV2ZV1k+ebMAHWsg0EEYfIc0hscnqonyOJKp2RkW5/ygdTmaA0Q/fSvZJbqxhsrG5QuPcL/e3FJ6jJem
# DATA +ihIJh7v7sqGuBNcE3GcwTG4sKlljqhheP0CY10o7n46ECqNkNljwTMdTiGCIy2gZgO9kJU7orlwcmB3rP0zq048fftkxbix1nka
# DATA D/R//+vuHuh1ONkwEZdg8YBPGFdTvpKHCmlzlwrGzF4eeJMF+Z9xkGCf3Az0yaho70cCHpWDIYgEDQPpNmjxp2+JXHZfhK7yT7t2
# DATA lQfxcO71YPYBWicb1uDje1RFE3DZgDOmT54HkwNmhA4GPwmwP0dZfIrGShiPR5NojPMGqCmwVBBS/3QRCVsNWBCZWEUaUDNCX0FX
# DATA yRXjUg2UB4ES0bRBoLki1X3vvVjHHjWnEM8+VEwwTkSVEQ465kFcN6wi/nka7aCXg9zFiXO7UNolQmkucvaSRM4uqtf9XLA75vZf
# DATA bpftljk3OdI5tmoSojzioNZG5e7nlAXyBSJNO48b2t73eB0q3qu95Mq1vNfSiG5S9F4tubrNsGNL8AWToIpXM5TYHEwqSexI2CBP
# DATA YhO4yIJMSrVPBYQnEOU2NH9ZQ5e8RSrypaAFpGSwM0KKkBa5sNdYjeLnZpvM+DQvxQX+HiJd0yOIBorAuPD2GCpwi1lQC98ozqwD
# DATA QycKWJ2RitpMoh7HTAixzqW1MO8B+vawERd8m8c5e5DNbFJZvF0VnKjTrMMLd6GuLdRw5WUCj3YSDj46+LgzfLRtza3DunXYp0SN
# DATA G0Hq9azDviu6nzZTdKZ4+GyUKm5CJZz3/sC8+NhgbplT/ZTJa6tbV9YLs4WkbHls09qivbxhr9Zsur8QaC8sJWx6Khf+zcW0Nz1R
# DATA DFMWw6ybnitGz4pRwY0rp7lW4E1WyCnMaRAN2B5koenVO5q+UjWLuhf65bLnVLTE1TlTrXReXATHIXOtv2cjKk/r3tOgbmMqCZnp
# DATA V++gIs6bCibLXAd6cSXEsdA0ZyXUGUb6VCHVeGy/JZxpfyIzTobgoZ5JGRFJ6j9mtWrBUIFSo2fw3Bt6IMHYYrtnTxGE8ATAQHb1
# DATA 1EdA4jL2yLrjQELLvK+ccgLibizQqCdux6sNl80b1weNM1vL9hZCx1OPUdTShRY+XwP8m4OSLXFApkKKJzltwP+uRPy+Pv0T/fvH
# DATA 0y8hw/elh28sy/c1tP7+dPoFRPlW1QH/5+mfWfHvd+ruL0+/8lgo8Lenfzj7P09/f/r52c/p2T+oRL9SEoJfnf0C1+i3r88+8+gL
# DATA FAlFCBDKhMiDPAfBQtYN/LMTA3wRUH9u7B6GJ4QdeBI9C0Bdq0QAMKpPhqCP6IGyS8uA0MCHVdn7SlY37rHmgRqee3rQ0mP2Ysav
# DATA QRfi9Ahk9CV+Es4Xs60SgPdBdeENFik2u1B/dgKAObyvR4mb1v9bbZbrU/9jhMUKK9mtOXsr6pnfDpfhLAoJbej731QXPLAMQUI7
# DATA Tq5YBpDZw1gSejFn/6/OaFEXc0qAuzbh1UsB0liDRXDq89NoiEGHxeBZxBnb5ZL4ETh0Qj67LFAegBVWSINbf44tDAum/pcfU7X5
# DATA RO890YYmIVVC4qxxg2lcdDRdkQXc3Sw3Y52VjvesxAF3L4wTCXQI4eoQgpYGvBQweDmCgDcGCq4BE+wECS6MCG4WEIiJFqvDwIDn
# DATA plddhySgVWq1/LUhi1pcjMMXD5feURIMFoES/Uuz1QfQGObX2FhqML8osZRNn1iaP+bQE9bamBYxnYV9eH4DxXYSBzR+nZm5qcCp
# DATA 7KOjChxCvowNsBwPyzBOHmfJhioeWGxxfDYQ5IAYHSvgqTwobTUUf5bQpZTXUlVrK/gmi4ScWb7RVF/Fey+EgJxckE17DxaAIUm8
# DATA OBp5iyk101zOsPOLUycj6GQEnYzgNcoI7uyGdpokXRRQ3+gc4TJThKucIThVQacq6FQFnaqgUxV0qoJOVdCpCjpVQacq6FQFnaqg
# DATA UxV0qoJOVdCpCjpVQacq6FQFnaqgUxV0qoJOVdCpCjpVQacq6FQFnargc6MqGLbDwbB2SVXBWscPG8ELpCpYXIHeSVMwL57XbVji
# DATA ee2qEc9r5+t10A8bg+Ea9b2Wb6vvNTL1vVZ3Y91mDTOpVTueX2t7tVrD67S9brNca/perVGj9qKrftvrdAqyfO1Wt9PrrJPly2WZ
# DATA 92Gu5pdeaEke1tomv828wGQ1bPXba573fT97vl7NJBM7uz1fl1eq+mr6WX3t9nyjaeW/btX3ju9vdizJx0a9fdH311p2e9ey/Nd3
# DATA zL9tL9K2/Hhjt8dbbbv4ttjjjtUvj6jit7oXfX++9qo7vP4iIpHSSbRIpIxllkhkvx0M2rW8SKR5xIhE+tV6r9nNiUT6vUa71cxE
# DATA IvvVQXUwNCKRjX6r02lkIpHD2qDVGV67SOQU43k5fbjM1jnkCOVxeAXrDr4V6tCYi/GDea1GhDnoIy+j2Qym9Wv2sKgKt5OpgLso
# DATA j++tVOw7NcrZTbEyl1G96KF0EaUF9T2qSh7vWmuVlqVq6NnVom7z9K6WfN3oWSv2yecCrQVBxy07FNR+BClHOaUfJuEBSC83qzSa
# DATA eigVirsF+hUbubS1vTiYYppM8OCKmQh88nepKU7BqUA6FUinAulUIJ0KpFOBdCqQTgXSqUA6FUinAulUIF8yFchVEcdJcHQXUI9G
# DATA dZwxoyLflq/6JAsqQUkuvmszCqBX3aKnyRbewobIvdr+rY9f+Y/fVFjx8P5angF+Zk/SD2Zy2ABvpGT2TTo+0vn3zyWd19Hj+fjS
# DATA JJguhgHz9MupLjmPSN15JkffcKgqEMmF8BHdyIc/CQ6k5NpyCom5Mzru9L07fX/O6fs1R7jcWXx3Fv9pzuJv5OO81jP6wogY80Hk
# DATA 7Li3uJVXDT/ns6ePuQmuTvF2oFE1WRjyAVmFOvcmk32lkqh76JQDIBmhn07CDGvmgmG0bDfzTJKTaCrrXlXFOsmrQIpvEvtt+NfN
# DATA eorGKdumctF8W4mYrNvXTO795rrM+1bWO7mMVyvNzVk3/t7Our6o7GhvEB4lIU3VzymBlZYpgX3NlKC1tvrrdu3X/C2Vv5GhU/cS
# DATA WLQMEC8qO6flcVkPke5MpDfrI+452Id503x9l6FXRTiy3ltmndy+gUn2hT5fmjtM5zKUyJMiz2hMIkuDb+4tRcoxNy5p3gHmr9Cp
# DATA 0ThCIFABRMz3ZgIbBhHmfvwYOISZUuMkWIrjkeZk359qYo2jRUAeZx6GTA2uiC0+pQGO4BeO1itSkDU52oHA85t3YL3gFR2ydsj6
# DATA HGRdAE0OVTtUnUPVm7WVnifmq3wvCEx9GfKrH0J/z7AdYRU74zpiPhmExEuGv0mki8NJlM6Ygsb70KirMHhn3pwQkbmTkJVZS57e
# DATA swGvFM6wjJ/QI7CfIqLOKziukF2Z+8j1vxUp6qNRnEQ/jQ3ljWLwD7w0GEJfJ0wIFDEFk2mVdBZnDOlMUcSkUWoWEQbpkj3vKJ6E
# DATA IOXh2QThvpLoZAgVD+4lb02ONQKE4MEqpdrCKoJiA8dWhQ1Thhy2GYQ67++AmCc/AGLrhGLtgR5kNiAaTLSYBgxsyK4q3mvRNIYN
# DATA 0TNaZlcDgWn4aM5AkpdUUEFqHI1ThK3UCKsgkJjAhF9mCYWuAxNry/ZXtjDCOD7SJfwAJ5ql3cSscnO2CAuyYP+IMrIio7sgFF7j
# DATA pWLL5xE/fSiWlvkNvSlS6F9T5n8dgqqdC6EZSVn0lOXCPD4LBrltVO883Vao94XOS3pFuFSUWfDUswkPYVJGYQUT+tle1h4cAMzA
# DATA aTA3hGGZP6K6IIOlMsqEU/EpUZVhl+sY+0vYlHGEJrENepkiNs65eUQJzAkcRgOowVa8N2LuknB/hpkMJHAKMA4x+CVWblYUkBhZ
# DATA ncv7avLSC1RjLywGfbOeYjRJzRVxEku5oEn21eQs/zz/mJ966cWp3LSqylMgNZ5lYxkrFojlZqL2imb/qd5XM8oT42CppMPzUCWl
# DATA kfBq3+mzC2W5nkE0kfHnat+AbYr33tO+A2WahdN+NL7at/Ae7jd1D9JLaPYIerXva4qAxTA0e4ao4zGWnFJvy7/r9mJ8bRq037z5
# DATA lVOidVOr3SmD3UTqGz+Ruqj07PNFIWz29F6Hhmmxsq9cwXQN0/H5+qXjnIKCcABzGDLPK7xFXvf54lF+ESlEd5Rb8HIbyzUIz+hW
# DATA pV7MZKOyMjnOpr0l7wgMzdmcBrMwL8AEGFutzDy0T1Ngmz9WWFsxaUrnhVlpFk0oRBI0/hYC3ZzVEno5Ds8nkoZNToKZFnLYqQ3W
# DATA tOj7ScgR9RwbdhqmqdYqfImgW6Zw1QsehklO3upfTr+A6tTZZ6d/UhpUv2eZq8/P/g+Wq/rf3tnfQ2bq9Ler4lb/DLUqFqSCjtVn
# DATA Z//onf7u7Fenfz794uyXlOiXJe/03+iWP9L3n+O7d/q1SQ2qWZsFr34OXSv6r9O0ehGUbMmG8TyCDWRgTIEdsNyzuAhCWxF7ggFC
# DATA E6ArV4MT5mQS0phy0ILHpaES5hnIpRhjnOyvFY08GjlSjnRtlbB6DRto0U9CDBZOwMoGoDII3LR6VbFFrk+7CpTQg8J710pWsYmZ
# DATA G99gg7sesSryejO16RdWik3C8SBY8j5Cso+HoROsOq/drlyn6jV0A26BWZjgrCgz1uM43pAFtuX0pUfYHVwmahXE2oKn1/tBln+U
# DATA hIMoRDQaGgU0poYJol3ZcooaF6MpwaGF1LA3WaQyngkMW4qqdz+ahSsqVrtY6mY8U+h6z0q9apdCON0qhwIujQK0TNUlnP9LEXm6
# DATA Icd/5X5/J7e/q9e/KacvxpgvvXHyz6qzXIf6VL6I3igcz4BOCHhAgtlkLitwMlrORxOsyErRD8TVgugdJ1zm/AHS0qgWWR2lARNq
# DATA Rm8TwA+OyU+mujoSoTbjrQdYk00WzKVI+Z9ERhdou/aU2h2BCFOIJeqQz3SJI+bcb3DmEuKwAAHLE7EvSAVClNH/Bzl4wfsA9SYK
# DATA JQXEL2ECBUhN0T/YUwGcp9fIF/MY9FB9VupyAlNOYMoJTF2fwNR5fmSnuczuUPcGUftlQPvVYHanJOWUpJySlFOSckpSTknKKUk5
# DATA JSmnJOWUpJySlFOSckpSTknKKUk5JSmnJOWUpJySlFOSckpSTknKKUk5JSmnJOWUpJySlFOSem6UpFr1RstvX1JJajgcNgf9F0hJ
# DATA Kr/yvJOOlF0pfsurtzuflhvlWqfj1ZqNsl/16W/Nq9E/ja5HX/M11A87vXpzVQ+q2/Z8qD7VvVq1MynXfPqnob4WhKCokqv93joh
# DATA qFpXEqbyR+S4tfRR3ZJeqjdbVtMrHSQRJcoLV4WNIGyGKxlttGue36FiN71a3Z/UO+Vao6m+reQz7PWGa/NZX7WvatNrNJujVrX2
# DATA bq3he41ObdTUfHGWBlaz4Yfrkly12FaDclqv/ajbmFQ9v1mmf2qdiU+voWbp4HPZ79CX1R8KL+10WnW/v+WlF5E6kh6ipY6ks1lS
# DATA R71qu+YP8lJHQ/6fLXVEX4NhNSd1NKwNhr1aJnXU7lFVBUbqaBD0m91mJnXUaTSrtea1Sx3xDpMyQw9bS0hlNj/7rMETevJf6ub2
# DATA ZMDWNJKZwTaRH/Zc2Zt3UB/KBeFaJggnS2+rAkVW2qsBefawsm2OHgof7ipOpJGGX0zAu4C/3vLYdue9UYTIakE7FugJhN5cnkLj
# DATA ttGqbdW0+frZXBynJOSUhJySkFMSckpCTknIKQk5JSGnJOSUhJySkFMSeumVhIZKR4iPXlGBSyd3h9+VS6PlQFYPIfZD4KaUmp/S
# DATA gBElX12aq8uQRmR1WasPvYV0WUFoeItq6Ij1gT6iHMrFk7wQkfr9ASXPP6drf357ClIkgAV6H9+3XHvfh/E8GMv5Pr7r3WA+qnDc
# DATA YG946+RWemupbrZ1hrKTLO6otDsqnT8qbZ1rcgem3YHpzVR+z8FBapxJHWZmHiy9AL/n6M3nzHwi9owWMBThsJsSfgZt3ngcn2w/
# DATA 6zuJHvHx41kSx0N9/hg846ajkv/FVpRFEqZPwW1OHjFZoihzqhKUTx+3vO+lixkG1XCgenSUGuUjQjZK2CghhwfrBJ3eOJpjESem
# DATA yUPKTNgiZNJPFpPeIbhhoimfx07Noeohgr3HfH73I4RwcwwmCXO6C4N22o9jfqK/mIFmW841b2PQfh0YIlnKPjqPXVRWtCFI1sEC
# DATA iCS5VadhOEj1cCblTeeJwGVqx1E8HvBZV+ScCktzYKYDR6sM8dsRZXm8ZKJwU22m7YRZh2nScSpds6JzGTCRG8dzFJ0u9eKTsReM
# DATA 05gPBm+lCH+LzJu7jhzbpreGidV4TNjcY7TJ1aVvjlJ9iv4Etojhmcl9xjjfi3G84jGjejaS97EhJQQ9ejTmk7k4G59WvNeZrZlt
# DATA 19MCNTAHyjxSRWmDATYCcVrmGKJi9Q/m55G6c81xnk/IkRheQWxHxfl3D0dp8DLqOsGEX0eOjltHUcL3F3NpXGyrmanTwMITb857
# DATA 48o4UipcMIufgqaexXFSw2j+UNKT+AqnSNBwbFdJZM5zB8nkcrzmrwkRNaqOOv+Fic3RCa+a2fwDVD4ab4jgtIxO10BonmlbCuER
# DATA moKBqJfxEVwDp7lhZmRQM1V9D8MsfN41UJzf52HfYCXFJnFzTODfnIPcWSJuRuFmFPkZRdGk3LTCTSt2nj5snH5c37TiAaoik8OR
# DATA 7OgpxXPPDXgTEqUSSKPLHPny9o7Ok8XUD5gBy1zI1DmqlxEkrW6W9cxCe3TL9/UXb+/b52XWftBkOHcxU/HsrMtzo2lluburgirH
# DATA G1mhZDzfIZfq9kziVX3PQaqVrNmVWc8rpG7JmgQ96edcVHKHTOoHTS7NhQzXVtrnZdTfltGNQqgyf4W3snrai6uGKl0tSvNkR4az
# DATA 9C0aW6h3eEdmLl7yWp1ve8ZuvQlB6tSrN9Q9J4hP0yyfJtLhUYKBkp/SklmYfotuFt/IwxF/VTxsMjM1IqcRs9VGfTPU4Y3hI1kz
# DATA 0VMGLINhUo+0ClRmTM9ljWWawDYVrTJ5WlYhMOnPpiWSO3X6INQsaDuonH5zsLdT33HYe3s03wHtbyTQvqjKzjMmQuUdwNkG2VUA
# DATA aovQMOlgoCPYhi9UirBZheaZ0qe+ELSC/N8r1jQqEL1etaLRClXuWj2jHchrrX3UGYUtvoUgroyDYcko6DDKWqQjBbAKdoqd4tKy
# DATA arf4nVH93ltJhHUb7FLkKCJdgkZ99AgYhqP/cp6L1Q6jPNyhCSRmgeG6ZRfFqilEpsJPqg4y8BYuBXnyAIampVZE1aAWk1073w+w
# DATA ZoWcE74r5Fxod82iCuWO1y9MnxCOUb0sozRIcZwM27Ot1SKmT+WlJ5xF3JJhdPsdc8vH2qYxq/9yfh9gJUgt0Onpc5gnRw3yC3u8
# DATA ZDI2q36URyU+iRUILIJtzii9bF29vjTcnZZyEAG3PnR4LO2gfzr94vQPp1+f/ez0S4j+nP7+7Fcs6gP1oJ+xhs9n9BvUhX69Kh60
# DATA 8vDpn85+Bbmhn53++eyz089Pf0c//pI1iL4qefTpi9OvyvTEl0ja43u+pnvoHSIttFFMiFLHWz6nN9CNTlDo+UfUPwR/Ga8T82ii
# DATA 1MKWJVkQxCUZaNXu1CQ8gv6ypnOWhX9lr8a5J0zanFOZptF4q4bQ66NAWA0synCnI2ShazUk3LSS0Lp2uT41Id4QMIpn5saP1IX1
# DATA mkLDKBum34rmJhJ8xWpCImrMeEFiRZaiz8uuI7RLi125mtB9T4TXIQReni96oWl5ieBH2EM78WQneMV7NyYLmBohRGrEY/C9g9ID
# DATA awTM4QFYFqjNLgE+j2XTR4Lw4YT1GCVYx+BLxBpBElsUD9pukptBzJp+9qykg7YXwYkGOU9/EU+vdYIu6eBfjtDZTTn3a/HtO7n2
# DATA i3n263fsYparNZBtdL253nIdQkFZyUCiRQmkq3meI+KGzZp685/O78KUnQ85sZyIbkAowET8O+ubYAmM1VbUllB+yySYUulSU24p
# DATA rUleZIYmMxrCpvOdZIOAr+Y4yI96oJSGCY12mdOPZLlfL2whGSaTYxEjowCUhFJVRhJ5KYLKJcvTx5D5iYciXYwXkSF6D+YodsQR
# DATA j2joUa96KGooJzRQYM8g+iBvMEhQdzog6tSDnHqQUw+6RvWg3XzKjqLm52PeGwbvl8HuTwvdnXaQ0w5y2kFOO8hpBzntIKcd5LSD
# DATA nHaQ0w5y2kFOO8hpBzntIKcd5LSDnHaQ0w5y2kFOO8hpBzntIKcd5LSDnHaQ0w5y2kFOO+i50Q4Kq8Pq0L+kdlCtU+83qy+QdtDq
# DATA uvNO+kFHpsi8izCvNTNohoNhdZPWzL07/SgB/hdhH18KooR92kzSwPQGtZpSGMrd3qo2zrnd0vmhtD26x6PfyrUu/a3Sv93m9+n6
# DATA uNat0rWW59cadK1VbnfLfsMfNbrv+hAsandG7cakVm+WG81Ra11OGv6mjCsBo9tHOQNq+DVkht4wKde86rFI9GypxnDY67bWSyRV
# DATA V8yT8tz0q6NWo/ouSt3oNo8b1Umj2ig3qvSpKEHUDdq91rqk/YurAYnNazUg6T6WGhAVo9+u59WAau16p9G11YD8aqPTHOTUgPxO
# DATA s94KMjWg3nDQGAyMGlCz3u51wkwNaDjsDzv961YDUqBkfeBDl7WAtZQnwsa18nYU4tHNcDvZvUXhHzNRWjcp0mE0zHVLjUqD9X98
# DATA 1v9ZXY9q5TOlwY01TAt24YJQjQdJ+QhTY+hZVAfhUclae7c/e3539qj0rXq12W71OOy3X9qcUveCSeksp7Owf1FVIo15ET1cgVTW
# DATA itzmxXG1FC4x4XJKP0zCg0GQPNysPZTVcMnO+mbMUYC9YkOMnZySkFMSckpCTknIKQk5JSGnJOSUhJySkFMSckpCTknopVUSUko/
# DATA H1rHurLz3PlzXEUZHtENklPeVEdaXQg7AtCNoM7Tn1RYzOf1eMIE6CuHvPl4G5aShK0qwEGVeKqOr2lC2vxBMemjMpHTJy3cGWd3
# DATA xjl31MYddXZHnS951Hkj+eD1HIF+K2KuCz5LyyHI4ulZfRT6eaPbuAk+buVcYDpkr4oyHKXc60/Oo2g2z5oBK7tiSJo7a7m5mzZJ
# DATA c61WzdM0N7dQXbPzA6WLGr34wh3BsoZFWe7JCK71Q3diHkxtCukWL/d8QGOfkhdiO7lzO1YkgWueaHF1kW/xbnvzJHzIXJHnPtbk
# DATA F9kwYAJAw/TJ+WdvS2l2IKp+U9snTNaDyb64LNXvhkG6AGk0Dtb2gyQjqH4wF0o+GknieC43yLFm0PoERyB7RjzqhHxWxfshO7dx
# DATA eExGgwEQg+pEpc3dWInTxIkhHkpigpMV7wNeABBoJA8w36Ii9iN3skRDU0NE8xx9NcS0csf25RyplyxwxhtHrgMcsAeHo/Hn4A8k
# DATA xEY2y42f0uxskc5C4T9kxuxguhjCESeYS0mC0EUaRMMhrix6zKcewU9TYiy7sw7rKRICKsJ8Z4Lrb8o5X0dv7eCrBV8dXn0p8OpF
# DATA ua2fMWUPr2tnC7Dbua3vkzdi0MgAknFsmlFRsI5CuoXj+qbJfl4IvovroLVetesrp7Zey+l0WXrrbNFfwzFBFAr7hFAWZZvLSK0Z
# DATA /iwJ0oigJi8F0esq3mvCG0SzJCGrCYMpIMpHIBESupcUzo1lRkXBkc0NMIpQV6SJnwnDxYR5CNQ9pDdoxZCLGc4PNBGLYXUy4fCX
# DATA i/EkVzMODDkwVBhTXTTPRfPyY+dGFPWMCQ1ZDxjCxfF4LDz7RcFu1U+CNKPwq3hviU43o6R19Hw5Lr9ZEvfDAdS4hYouTj5dhBLL
# DATA eRp97vuREXU2arxz8qBaE3ASzUVqWjypx1wunIMFd/KjYHFEXvMDcsNaLbDECQgskeUeJe+AASMYDhEU41BJFvI0fvrtKfz9XPRr
# DATA F0otIpz0wgFI0AZhLyGPLKrI7EKZBBA7lLZKWYv3z+gZRQ44IFNAHJQ5BRU0SDW6AHMc4jWJBEsV+TRhgME47AVJxXsH+AnZJCOl
# DATA yg2UENggwAADSYTeWIjXRkyMt47IkD+mFmuhhGRTqF5/Sg0fDcHzNgmx9hf1t4qRj5jVmo1nOkcEh6PIpsgfQZQjHg69I3JZuoiy
# DATA T9IbL6hS+wEYG9mOIa8enARLCUzpfKo2THVYh6uP/QAlo3JO9ZIKAzfiS8zCfahoDUGFmfDJAmW4xpxzwhpz2A/rjXg9ykC4Meqs
# DATA Ss2eRnwLaMJZHzwjqgbhlOlZBGNiKnwEZRKmf4rG9HNJx6G4AJnYTj9IkiUzN96nOgs4bqcSEoV5EY/TOj7HAVPyZZX0XhhxqSRO
# DATA rNgvEZI7iuOBFW6Xt8bU0cgbDqWv5ZvwcmLf6MtLZn2kMebVC4t9I29XLfYtuDySDq74C6MphOPDwTWIfr8GzXtFF6q2jlyDxvdH
# DATA BRbSa3kTi3u/g64hYwz5NdmWk4piztW+jU8BfWRUErFCNAuixHuIaHGwWrrrVBT/Zkx1LHGZOEgGR4it2/Iy/6+SkfmaRV2gDvOF
# DATA d/rl6b+efXb2q1U9mX+h+35/+luRfOG7WPkFqjBfn/6RPn7OWjJfljyjL/Pl6R9OP4dczZf4qayf+tKjr5/rpOg2euHPz36hxGUo
# DATA H2d/77HGzG+hTQMVGicq8wLINE61ZtdKLG4WxpCAVp57LgTTr+v5msQ9jnjbNpycEg1j7l6mF86Uu4zjo+xpV7iYDraqzNznW7I3
# DATA O42Z3GzOjAw3rTKz2i7XpzHDBTR3fQ9E4lTX42HxvgG4n42gF/b7zpNgeZXSMtQHUsLYiRCY00wDaIxnYmgIJy6zvamuXFXGDEKD
# DATA iGA8n9gTqEPwFU+B5D565LFdeB/w9gAJ2x5hf+S6TeWifQiOds30jTabhnPmNMfeD/Lh6YqGzDbL24xTVvrQs9KP2ZZ9px7jXPpT
# DATA uXQtJ3MpT/5yxGRvzotfgxPfyYfv6MKv24OLLRaLnW2bfIY95jokZYoFzZRlDOdElnOqzTBQEjMIvzHdACJdU2rSVFZrUQyjnyFu
# DATA FdITx1HCcjFoLC0rQyUPUlzEkXGjKIzVUHGsFxCRWQJtcWxXUjySbWaYJtDH3lgibkdJyOcBpNr1VjcVWyfvDyoE/n6uHskh/D9X
# DATA SWJhhrzMSJg4sRgnFuPEYq5RLOYcn7GbJPy5yPZG4fmldKqfCpw7fRinD+P0YZw+jNOHcfowTh/G6cM4fRinD+P0YZw+jNOHcfow
# DATA Th/G6cM4fRinD+P0YZw+jNOHcfowTh/G6cM4fRinD+P0YZw+zHOjD9NqN3qN6iX1YYbDoT8YvkD6MMU1553UYexqqVe9WrM9qrfr
# DATA x3638X36nq+RXrvdbgxWq7Ppe7VOlSq0few3Wt+n7/nnyDY7PaXLwm0pbSUNtxQdFj/HK9Ho5tu40ShkpBd228UEfb9+2QQH1a7f
# DATA bq0k2PGvNof1Ru1qc9gQ07m6HNqNQm15BXVoNcoFE9zQylajXEkO7Ua5khzajXIlObQbpS6JX11PuWCC5/eUK8mh3ShXkkO7Ua4k
# DATA h7lGaTautqdcMMHze8qV5DDXKFeRw1yjXEUOm77Vl7v5Vq7VCymqC4mq/aLzb4X1ghRXq9sIGmvF0taJjjWbdUt0TNJPjCSYBVJ0
# DATA qiv6aX7z6RJodrpWAs3uxRPIFaHbesoi7JbARfTMBKNpPTOBe5aeWdBoNephXs9syP+z9czoazcc5vTMws4g6A0yPbN2r9Vqtoye
# DATA 2aDVrwWdTM+s028E/rXrmamoh9rQYGZCEownLMkBCit6oRepzfyswyuVaxb98ykXdcy+FxKIjYKS5KSwF2VNcnYgkhd58qmrdd/z
# DATA s2GmL+t3yenbaXJ8FO62VNTcZXHaSrW46mzHTLSN5MPOvkzkV1YPa3VrkVjdW/PzURhtrrzHchQM4hNeiMGKW9XTNmfVbZcDFjwr
# DATA NrO5Dfvp9CRW1XZ1swaaXafnRDSs2irYJE+WfSeE5oTQnBCaE0JzQmhOCM0JoTkhNCeE5oTQnBCaE0J7uYXQHivrjqjh7iopM3ym
# DATA Qpe4SOoiju6hIuR2Yd28SwMb2cweTCu6Wz2M7vATh9GtW/uPcZFvO4yGeyfRlNAV4bDlbB6/ChD/AUQxJj/idPYf6x40u8tCaywE
# DATA stfwu41uq+13W7c5S/vf5T8qC727wIA/pNl73ZeBt7Z/OIgfyzuKr9jr7R8+YdrMvd6Pq5/cu0vv2j8Uyjdc+DYnfat2+CQksK64
# DATA 4Ky8iP4bJ7in8rFPdyv20dmCvJ4a9p5I9mAcd9XPP4mj6R6PVlSD0IdDZ7ilfpQF2r29oNSj5ghu9UqEHjMkr0o7ju5uRLPjCA0z
# DATA jmyDvCvdg9qN3iRlo5kjXssYX2YEOECOfj/DVoLpYG8c7R9KHeV/51VpmrirofherbqfvwEuWOXnddxbkdPTZGxPtGSdOfrpmFUc
# DATA s8oqs4o5DOzYVRy7ygXZVTaSYl8D68oHoOPSDCDjmPk+mLPLEK88WyKvm1CnYyhAVyUS5MVDLsw5snTqoWxEUt9zbLIrinQ1S5Cu
# DATA ZcvR1baI0TF8genjA+YfaIqCGJ26JxOj0w+taMS1JKlHApE2a8mxT3oT0fXz7qwJGzAh0PNuZIbdD0/CMQ2i59zrV9W9U4LAhXt3
# DATA l65j80Yv5xZ9YVXr/kprNIg/Sgk9hANDtWfodQhkGVocge9Fqh1WktuNtodJbLw0XiTQ8h2KnAr4twU1gsMh06eTqAWBxKmi8aEi
# DATA Lj116N6QxdA7V9hiRvV7Nv8PlalODTPWjcKIzK5Na6OuaoHxTmpz3wTGkMyXONDpQOcq6MzQhUOdDnWm5+LJZ8b194ClhjiTHOKG
# DATA 5CjM34BOI0g2ifpJbFHgLRihKv67gHrXtA91i1XuO+MUsx6lnKEWKWEquX48mYRJP9I+kJFrEmKlBRsXdub+45LN7j2QaFVviZhZ
# DATA iF0mcKNGQEm0f8mZYi/FGv4tdd5tFaKq8CwskT8pcKowh/4xA0DmCh98hnRayOmo/MlygxAO6syvxZ4m5gudIPU5jzytO8xAaT+1
# DATA AuwQNEVfgNaU3Bdtw4EanL/BAG7TXf0YihvUXY755tezr5ufYSPC3e/jwxZ0KY5ZIzwJodqQBE5iC7zLtTD2fEiHVkc7M0kHGpSM
# DATA dgdHrGV1R9WlXRcFOSDeDWP6uQSD2ZqSBd/u/+dn/1fLlKKYbVWzCoopqkoykGS+FDBG+I49EzR5NJJkJ0TTvjJw14Dni979wQDU
# DATA ePS0aAH10dnI+nmiyPrJ0F7Bgwz/xDuyIopWTAY2pbdUvNeCaaYKOB3IpFR+eguKMHhJvUpO1qgE6WMnl6rXgvVconobm6s3Z4tS
# DATA y8DLguGpIPNgrOv5PuvJkJOYlaTW9MSaay3AJoB5NAltUbbZeMGzZ5pfLgTRswKSiuh796MJ6mpIaC0dQayKoTcu1Xx8ncUpQ/SK
# DATA 9ybEF/GaQZT2FykaiFOSRcmrqGXT3y5av5vrVvVcXasY8WnoneODrtM3sLcn8Or/8Zs6tJIGVCdYPJhCz/wE8kFkWwuqO2oLmeKn
# DATA Xo0atIughay/9EOag1S892nIpqn3fTFsMV8oQLFOEp9X9BDeOPRes+/AGUIJl/BMWm3yqnjfp68hGzK1/5UZ8qWrePsIkavmj8jR
# DATA 0iSDkkh0HRs4O6SOXxY+p0wLDNyBZF8wppnUoaz4pDIWyN0wUsRpAiU9jgmhPPgeuEtxMjBl3tLAJBJMtShVSV5Gv2EJRfLGlX4U
# DATA CeUp9MiOo5h6iHo4kJHn+Rg8WhcaPP56EfHKp3beuhGkgsl+ycfBsNkAGQNpYCTTIVS7l46jGdUndw4eWyB0xtObHvOb6oggGFTh
# DATA 1YWJlYcm7yicS9NxFWIhMY0nIS4cLUIeOPB0NJWJCo1L8ysZPq7f+b3OfgmaSJExbTMsSlhjfhLLgCxVi9E4FQlNIUoOo4S82wlS
# DATA 0XbMNLaRYfil6Tq6fqJ6PmFBZnXGO2lowmlFGq2P1eSO0sYTkxgLuTx3wEjBshMyvACzFis3D1dk2diGK+aKVNY96mBqgVcTCYv/
# DATA FqhowVfqbiPueNIolfO0nr4JIZdstuVCLi7kskZBwUVZvvlRlo0BlOdKUSF3VGDVU45trQVvHM1xxJmZUFgSEyqWyptwCCZ7kM+T
# DATA cMU+awmG55mr/Dz9JOvgh6xK8tGXe3doIC32N330PXe8riNn+axz+XIhGMtwWJSTWDmSLv23H8M65G3LaV9nRbE8ZnE3m8ye22ON
# DATA MIf1HH/h8qiVmJF/7wFjcmMiEEEOpkuzavX9+ARyyEtlO696fGGB6BShqle91+n+kAZTgCGAkAwJv4pJWDRhg5umJzJ7mGOjncdL
# DATA x8y/HylFV61NBTHagLAZ9HHBXUbAqxc/Clf0ovLW8lbEgpkcgKTqWPTnVEhp9pdhycnWuYxZj9tWufxnlqX8X5CcPPu1B0XK09+d
# DATA fnX6+arCZeHOP2eCl7i/5J39jK59Sf/9+vQr7+yXZz8//QJP4N4vcfsfRAKTbv/69Hdn/w3ilR59+Ixu+6Pc6nQsXwDI5qUc90/U
# DATA AUQz1qPQPDnnkaDiyW55L13IhFU25LNurTzIHRg+g50JRwSmMo0aYsLKHQ5xMiwtjHjz/BYVy9eEBkykMpyEZR7CSae/aQHLQpNc
# DATA n3olcMCxNdwrw2MVdPmp+IQyQfPEB8okYYJTRMSuVNCSd0uMgpTjNZD+UYFyhWCcqOWuLXjl8pb3gUuPBKsY7egSD5sDBNi0QJAZ
# DATA swRovxENh1EfG/KxbVl23IRaA1zfOg0pDfo5kXD/iqLlTja4GZbke9ez0rXcqRBO4NL5+qfw9Vre8uIu/iWJ0NyQe79q776Tc7+w
# DATA b78x1y5mmauGTObymfWb6xC5zJURU/IgXzBsK5UCINnJbC6ucJZg6IFO3SjoRbzwN091q9ETR0dYYHlIZpDKPJ7sWC1zY7otntl4
# DATA 4HFEBonlL1H4S8H4l+wqcYlqNJqAmDZQ/sc01OMMG9ZAlLSjzj1ve12RlVSWVM6BBVkQ4lwyRQpSQR2iArDymZZnYVJmVEctsJjw
# DATA KHtowQTciCyXCbBthA1OA9NpYDoNzGvRwNzZwew0k7kAHr45aH8ZZH9FwN6JYzpxTCeO6cQxnTimE8d04phOHNOJYzpxTCeO6cQx
# DATA nTimE8d04phOHNOJYzpxTCeO6cQxnTimE8d04phOHNOJYzpxTCeO6cQxnxtxTL9VD1lz65LimN2w+wKJY+ZWnndSxrSk3mrNTGWx
# DATA nlcVaxcqvC6/S43nJcsanVa1vabCIbvZ8keNxqTcaHi1zkikzizhsaIaWSY8Vl8RfataeS1Iqq3ktdralNder9VpBit59X3Ka6d1
# DATA VXntWnltd7bmVYnZrc1ro9fhX/N5rdeqnk/2ezV5rXeuxAba/U4rqK3ktVG9ShtotK/EBgbtYNBatddG9yptoNm6Ehtotzq9dm8l
# DATA r83O09uAlRyl1mi1R6169bjW+n6nII9LA2q/eTkROxpLtYidDMuWiF2jRcNGZwcRu8GwmRexa4SNQTUTsWu2W81204jY9Tv9sNfP
# DATA ROzq3Wan7V+7iB32UJVldUN714alX2ep1XUYc2b3X0yXrhh0rWdLrS0JunLKfE5lt1hqa1ssVc8Js0RXV2VUrFlPMzBRUFOubnNF
# DATA HQ4xNSw4yX/q/LvRhYumZFNeR5ThxBgaeXU6ZTXrVPYupxgnKwZqEXdtE5jQXjFesFFszmqBLdh01WKcvpzTl3P6ck5fzunLOX05
# DATA py/n9OWcvpzTl3P6ck5fzunLGX05Zm9UUnIc86RCf1e+8uE9+npb/ypCcww2P37lTXX8b2BOQuKwHiuZsSZbP4zGe5w6K6sJf2Za
# DATA +Zj+N70/x22SrPpBCbCpbywOo9Md0ITb4xM8axK/XUyFk7EeTdkjGLkzx4PoDtpvPmjvDth/gw/YX5T98Lk5eJ8FtrazITLJG59m
# DATA nZKHImQBguURfd/Ghfhsz+m/YCdWz2PfyQKV18GNWGAhuGJixCKPwzmsiPeVQA+TIVCtUh9KOTFDLfT+AtEY3sHgHS0gCtYLWRss
# DATA sFi/wXtAk3X4ae8tuhqD5F6zHwpNFEs0KHYFsttYEzjLiXI2dUXegOrnM+U4h94Tg8DTsLnw0UymFYplush6uJVJqdDlEL22xS+Y
# DATA dftBTJ5upE6ry+ZXTb79XgC6RUPTn4QnQYID9YpQ9CQYy9H8QBmoN0ZBWCeBA+hRkAgxhWQ+fx56HjBJ6g8WcxTJHIIucpSv5lHX
# DATA slFtmEpLsIoNDxDYhOHhyyAMDJV6kDJLgyLWCliehk+rR/Mt2XsbqjcXyBxGEZMxi0hDGxIIMFNq/CBRAgbxOFV6jEZNh5NJHnon
# DATA GIU4vzhtvyWT78tr1lTiS3Ri3U7FYWSHkYsYuWBVjpbK0VJdBh1vROPXRlf1vYj7AIOEQBE9aQYbqrGHFnfVDXMi3oQ4sAR3WAQH
# DATA 6DEJUXNgqdwuD6wfM6OTuZAp3Daq50kE16sCZHdQCZaoEyR7TYCJL3FICC8/J8P6eZNhcyHLcHN9hiWPKsu1Yparm/PMoTHbdGFa
# DATA e/zi2xKZ2j+3mvMqzPp7lmd/bZ6bl82yDpjRDe+uj7mdk+MsAZNp65JV12uzbeVamY/OdDOX542CyK8tovHA8mgYLV5cXeR3xQ2L
# DATA dw9mfPSGF7D1XMoIJ/PoxadEFDuUFH9ED4XQ47rvDcMTDmlz4HhuIqrgwVpDJH+UMFGd8f/T8FhrXhkKsB+qcV0PhRBcCyCLjv2z
# DATA DMgr3t8QUhjwvIdGRmuYJdg/wM4gYV3TGpkSypaBlDsLlUjezNADUzqaZogOXDTfNGX7BoNw27s6EO5A+EqgegVtORzucPg2WP38
# DATA 0MYqZ6e7AcfA0BdsFnjI7ZCvMr3wOHN1iqK0lLGYsqsxBKfg68TeKngdJD4Tyk64VxVERJ8biiBKuohEZkYOg2ziXL20enL2Uu7Y
# DATA oMDvwSj0LIK888DpJ++inzzlGCqekGjq5jslnCxTCHzaopysw4pW8A8qts+/gnJWGxeUkfxws4SkrlcRkbyfi9wjpE0mA1HaJEQz
# DATA FQRTk/CIaszEZzkOK5JY9J8h5s6KfZYsMuUb6bbpPKIJs6xA8Fy54r0eJMkSpKzxNB8eTwLWbGTUOk+WKkrMpKzYA5lIxhAzj6c6
# DATA Tq4mD3YnzVZ/dBfJVpfMHkjx8luKb+pXsyjSBd7syx0zgMapmYk8lVZoZsoXbOY3Nzez7hSqmU3QP1uSkb0WPGLohn4HQyxATiCa
# DATA rAkhdr3KkVqS9cIFIEzRvPQiiafj+GS8FErohJmNMbjCF5mlHmpz3sCHAXJkRsWnasLtRbuxRsyNMhdsxw+2iBln45XusSI9oiiS
# DATA kxBarORypgNFBs4tqZXAsn46iAKaBU4YoA7D+ZL86QJ1HKngVaB7spIbM5N5XnQh75rpo6VmCYec7yPMSDnmxhEwLBBGIrj21H1z
# DATA W0FvrF0vPQY/2HkMJoOd0y2irht6U9beTh8uV8ZfrW0jzQpUI0TTDDJG4SRKZ8x97b3DI2bAUYJxkByBVhrMjNNU69SfxImMr9JX
# DATA ZHAdBpBIRljgSvrl+lI9/8Pq93ceVpXvInwFen0UNVCOahBoBWvTJWXdG8NlrMGi4FBEW/h0HMhx0JRK3zo6miLUIxNRjTARWGFq
# DATA cIDOZJYwXz2NutLMnI+r6Hs7FOyFGFrfuNDQqmndAUwGSXCCDsK7E8bR0FqoVsE1fYdCD2GAbaFUOaC9F7xj4xnMaLixNOTpL+YV
# DATA j0N+Zi1bbQ/oJ8EMdc5HQvV+Ch0he7p23VrCS7XozQp4P1WE9psfU8wkMPshefuon+YlML84++z089M/nn559kv6/DPoWUK28o/0
# DATA 52fQsTz7TF9cJ4v59ekf6P9fnH519g8sd3n2dyyK+UeRxOSkf0dXfsn6mV+xcqZ39ouzv4eA5tkvWB2T0j79w9k/UhK/oL+/pndS
# DATA CrjpZ/TD7+lnuudf6SVfnv7p7FdOJvOFCJRiWxqGKzUsKsvjpNMDiUWxC+vR9KDE34+w2R1R1D4k65RQy3HAkavATBFMzDXwEIXr
# DATA jyrem49mY8AXGkzRWMi1AjQZO/BW/czXx+S/pCcif05B046h6jHjphU0Vxrl+jQ02SjNXdhayGvqKgK4orhJph3F5vYH/NUDaddi
# DATA DJKwqxTQjFLJCqKHsrMxxJnfAPpBy3Du1DN3abtrUM7kVVJeLY8mmOoiNWMAaniah3xErQ875mP93rthkC7U8i3V2AKiUKyugJaj
# DATA sdLEnlPWGfLm0ThUIeuE4+UEkAaL8aqc5m4muRnpFPvas1LU3K0cTlLT4YLrwAVaa/MycOClWE69MShw9UhgJyBwIRxwczBA7LJQ
# DATA C7bc5vPWp65Dh7NQfC40wtSsXWgyUxTf1AzFWeUcI4gxVnqc9kEari1eejbMf5kAn34bKkNiOVq+Mn0YzvuIe+8qx5l5fAsxUObS
# DATA zP1PBCcMsC8PrFFgqKH8epIin6zJ4QFe+Ka8xYOyiuOjn6cp7yPzeA+XYBEdVCSvhOJKPEqpdfJGCQ5bBWYZzUlvOulNJ715LdKb
# DATA O/manaZAFwHNNzkFuMwM4KomAE5600lvOulNJ73ppDed9KaT3nTSm05600lvOulNJ73ppDed9KaT3nTSm05600lvOulNJ73ppDed
# DATA 9KaT3nTSm05600lvOulNJ7353Ehv1puNQcu/rPRma9gedl4g6c3C4vNO4puUekRu0esLzViX67K/FHXDblaxfkN4qPgXv5XXL+wO
# DATA hmFntZahCejXRzW/+Wm54zVrnl/zatUu/6k3y52GR/i43K2Xm+V2t1zzW57fLbd9r9amL/V8Y7Q6nWY3lHfk8+w3/CzP9L4szy0/
# DATA y7Ioi1qG0ay3wlUpy3bXqzXbo05nXK5VKXvtT7uU2Va97NMPrU65VuuU2+Vms1xrdAvWUgv7Ya2gedhrBcPAX6d52FhXlIbkvq9y
# DATA 3LZEGBtWUfI2Puj0+701ioy1jlf3O592WuUGlaTe9apUpo5X86uflqkt6g0qYc0rSCsGYbvRWpu3Zqed5Y0Stqq5a1lGNa8WWWv0
# DATA G61LKDVy19NKjdKLLaVGyku/u4tSY+4KlBr9sBMOLKXGoDVoDzKlxvbAHwSWUmOt2e/Ur12pEXvby9sgDTlcK8Yl2Ng8pJGMLUqI
# DATA Ug5rhRlxo/NtD/8S1PAYbmRJaH9rLTHKrwwnd4z6+1b+1s4lOEUQCtsx/yru5jmIhqaHFgDPhUJVu19MWFHCX5koZKFOmlQn9G9d
# DATA /s2tVjWaRjay3fz2WoVHAYtUZpnzZcul1gLWegnHjVKN5xqDxpPrrUAqxbebb+d0Ck3Ds9jCZMjpQDodSKcD6XQgnQ6k04F0OpBO
# DATA B9LpQDodSKcD6XQgnQ7kMEDnvlsri56ibDqG+COhGS35+ECfdz8JVTyT5R73lFwkLuAJSQqm+hY2+u3VWJKxPxHtx1wiaq5qpSJX
# DATA zk9GSGRBnqyO08tRe28Whf1Qn0bEGTnED3toj7wOZHbyxp0Od6fDdz4dXjyi5Q6Ku4Pi23m3n5sD5A+iR9KFSuSfpkss+UdyyNIW
# DATA vjFHHi3SVHSZsRzqxLMPV0894ygoj7zq7PQQqcjJzDQYhxekzzaslhJ65C5ON8cThEbtc96OOXsX5mzeUcKmiA+b78N4idt+RH+3
# DATA cGaTU5yL/OH78vFF4Ms2dXBBksjXNpNEqtoUgsjXcIpziGPdcEoZHyQ2y3iE3MlUcB4cp/Ohy0pTniUIPMfRUE4wx3NWgUjZNSEE
# DATA hWS8YUh2NAYgoglLLAePuSRaEeVpuDMvWyWv71glb2pOUPLJukJeC8bgFWCuXs4udSa+YM5cyxIO04p6Q0SX6WnUFC+Q8LwOmnPk
# DATA mvGHuiChv0hO5iOx6VVUjO4HF6yXH22uF+lRylIWA0YmmY1Mg4TmpN6U5rQexhkWBgV1KxYkQDOQif8A0bBJhVNRKAMhQco6IvR5
# DATA hvH+eKnBzTO0kf+6o428Hy+Yw+Ini6OsPjTb9EyzT8eTITaNQKaBBoEZplfoEKxmpGSMBgQ1yJn1qeLGo3iBE28V70NMCJhbgZkS
# DATA BNcdjYOfGqKOp2SfzYbCC9bP+1u4Z/WgKjVE82tvpi9JDb2fxMewASozzW6OQiMdy5vkyGiCRR8sHPen3mKK4uoRBgTBLIgKWaYx
# DATA mPdBFc2Ly8+w33ywY79ho1bMLZZkLTMyTOIF2McXYKoYC3hI+Iws4v1QxRoM9MgCpuVIhlKGZTYRbyDmQuN1sT5ulsr2ZWFoyGC2
# DATA m4S7SfjOk3A34/6Gz7g3Tqafa8o23sdidrSIKivvarl3hzp0sYX1/ksU12yr68hWSmtzqFwIxvytSH+2si9SDKYfY+eQvGw57euc
# DATA qJPG936wsq1ST/JX2eWsx/gLlybn38c5ZS+IT7DWCzOODcg8aQKv4wvZQ3x0mt3Nc8pb9yLROe1IbOuZLVVivjngYDZQbQFq//mb
# DATA f9Iwgl858oXKThCkNw/HY566KKEJYfT6HvBn6h0JygrmrBYxAAsbzVhGi0lPN1fgJaPlfDRRaJYBK88NjiL5WZAfk5Fh2gxSM4vz
# DATA y+M9jyDpUtTIJaqtJMwI5wwboF6BFpmhTLriJEhWOHXzDcqiRgY4smLVS0irZSXjUJtDbTujthV7c2snbu3kEohtIzi8TvJdFmga
# DATA Kh59JnNHXfNCfI6D99kTwm8DAjjn59lrLStLJ4IVGVsOctdyaxqy1E+X36Lxl89+8xVvrz85T+heP2qGM3PBrDDIAZGiZHwtL3Rv
# DATA S8ZXK7XN6y9qQ4GdWbm0S27Nwya72RWT3+5VZldtvKDf39X8v/N4njOJvW+fl22TiMl2duWcaq5a+a5vzbaCr2bBTHal8iqXmHzI
# DATA WzxMV0gtiShY2L07ciZY5VltT7aDatklGX8ikaqake9WIPa2JPGU4k+CrVhKKxsCbFbqH6Zmfwk6nwG370ow1TA1s+TwySgah9k4
# DATA EYGtdo69OglT3pqVDurNYUbezPTAaoUTEFc2rsjWN4K6BRPQO628gZLqM6OB5g7GkGqNPVSqxYTux/bgLB3mk+4HU3AHz6gAEc4p
# DATA BsmMF3o5cgwpcoQrT0ahAPhs4ELJQDTN4xovbBHoqHhKzA4lNETT6WJGQ4/iD86TS9/men9Z0LMlwsVzdJ5D2Dpcv2ENri/Ofi56
# DATA V1DO+vr0X5U0F8S5oMX1+aoC17/QbV9CoEuktU7/zUqHPrHA1h/oHi2y9aezX53+b6PSdfo53fglv+t3Z/+NFbpw0sE7/e3pF6f/
# DATA RkYTjJ3g1guB/xncW1s3IBWYxJB3nWCcYHszOIaVWlPQk9OQxOx9NDJOhfX7hHnDZelC026XlG7oETr7KOhhnJLZurBhs82A7LwX
# DATA YoawTWzrI7rLZMhJbeWgfzYy3LTaVqFVrk9rS9S+jf4Tb8m23mrd+ZOUmlvfmDewq5TYCkTYSosrqAVCKYyT1zqnua5cWuv9gEAn
# DATA fqZcN6ularXKXoMqgIaoivc+ORCDeljBgiddo2CGtWC9838e9A6RSZGjTo0IBZorfESOAGcLihpa55rbZpiS7zzPSjzr3AI43Szn
# DATA 3q/avWvNrIt79ZcjmHeDHv2qHfpO/nxnd34j3lysMVd0O0b3PPWh69DIyhWcJX5SpdluF5Mm3UGqFs0GWDTrAZkH2ElcooJGkPSh
# DATA ThNREcYRtKSmA/3aYRCNEa/sB9AqYm2hfLHgbQNT0RNycHqBOZqmMxQJIVLqIbuqZWUpM2dAKu+j/LNKE29FH5HNIbxCF/lMOZ82
# DATA 5/jGFCt8PIddsELULJAAbDxgySyBBak5K04lerAk8PYIkbJoEKiT7KEAwzDFPsQoHWEdM0BUoy+6KyhXNMQGxP4onAQe73xnFa4Z
# DATA +yInpeWktJyU1jVKaZ3rg3aa6uwIn29uFnCZScAVzAGcdJaTznLSWU46y0lnOeksJ53lpLOcdJaTznLSWU46y0lnOeksJ53lpLOc
# DATA dJaTznLSWU46y0lnOeksJ53lpLOcdJaTznLSWU4667mRzvIbjWrz0tJZjWF72H6BpLNyq847CWdxxXJeulxxIs1UreXoKFq1Tr7C
# DATA 693u5hqv1ruNVSGnrs+SVCopS1yqXe10u7114lJ1SaQfJUxBpV7WsrSl6pxPPjDXyatJDbr1dmvd883mTs93e91Wb93zncYuz3fC
# DATA XjuoFSth4jfqnu+3ymTYzS6btz+p15rlml/z+FpZrpVrtXq51miX222v1qnZSfOG0YI8V2fQGXTX1SDLhRUsv931GvUaGTxe7VVH
# DATA 3WohOVN3K8l1LyGBxV1IS2BJb7QksOqtVq/tX0YCqxp2w8CSwPIpoXYmgeUPqoNGJoHld1q1Vvf6JbBoJlSm33eatPs++cp83Crn
# DATA acTj6RQ9PiBndJ80hlPgUxdYJ5Do0Mq6RLzF+HEhZGL5gJW7gwLsN1C8o6B49oD22sV54Lo5n44SdjhKKKuDiBOuWWxr5QuRXwiQ
# DATA OaJnT3wUkMueMG5wzYpdUYZrbcRHG2o+wrBJtMsEj1V2EDe2pl/8/Zx6yr+oheJwXDG39WTz88ZPn/OaDVO4zbJexsB3kuPaZryb
# DATA p/UFY15nk4vxuZNLzoLT+XI6X07ny+l8OZ0vp/PldL6czpfT+XI6X07ny+l8vWQ6X7AFdUI+HBzaql9zLJlyRaB0d8XW40XSD2Eg
# DATA bFWH0ZBBpuqY95pVAJ75CGIFbyZJjDy+oZAXuhdBHhqjkyMZk81r7xbAtDUnYAhbwuSiJOpf2NbI7bAvmmMmEfpOQ8XHrzCuEXju
# DATA vZUd/SccvUzXjAX7h08Yoz/OcoOtlsNoStWhVM2YRlTxPhxbyb+OwYe6K0KqJZxjnARyhopbHW/tYY8yzS/5RVb+FKEuDTU4CfVe
# DATA bPCpd4Iziwp90m+cQTJrrn2c2inrH+mXV7fhDm5Dap+sXHezku0/zmVGyKhMHjRJo3oTTgMiH4L6D58YMP/xKybxCvJGbzUXbtFY
# DATA BRU2uka9PTsGeVtu1LXBZ4+K5VXFNca2tb9wOdc13m7J0GQOr6eEGC9Lne0Jhu7PkzFN+f72b+UrNgPS1/3vfEe+06NUpx+/8iZL
# DATA PLyy/3gD8lagm4bCdP6AEfueNKqjuHdsCpdiU3AsCt9sFoWLsts/U3YFE4CVEglZn8XkPg9gbvfe0zTcXFI+yLoAtWW0uSBv6LP7
# DATA GfOA5BIPbXvwAfdb3uaFRaGNT+WqQ8CC1feyp24jp5qHkI/GbiS4N0pMigqBevV2cvvnjmziBThczf+9YuWEPCnGVesmFLlG1qom
# DATA XJQl66MkUtAtmrJWI2E3gBnDkmV4QJi5LAUCPgGR2WQhHA5LjlOXDIG+GKMyHjYUeMlUGO0tTg9wHASM6OPhnMWVkpDD6KzApQS3
# DATA GOh7vDDIfOPT8BHHeBWzxrk6Rt+Mc/ImBQfuHLjbCdwVmHIcZ5bjzLoAqtsIHa+LS+ttIWwiw1ZzeRVEYDPPlH1umrHxJkjuVWRB
# DATA V64u+h29E0MzjuvbwJoukTJc5mBZjmCdKnI85og2CyBgrZi923cQYjrEmCafDtQFhajlW0n+cFhc3fbjWskv1T8hp6hztIFSXgXV
# DATA 6F1v8yc22bwEsbnFjK3ZQysKwD5LNpzEHm8l2SI83BDgDd3Dwp0rQsEbyeRNDCsznReXRx5THqGXUhhpHcXZwhCczaTXlBSF2X8N
# DATA joMHMsQqNjMorOgwKLqJqgfmezuZ5rnQhDUrgEiLHZJT/FjkMEF6JhJJ46UKhJruDoYrIeCip09wuotdJ3NOWeG/imeaCx6RMPKi
# DATA P18oFaZxNMFF3mgEwiqQxLHaBbi7Up2VgiFkUxEbJmdTC2mtfOgUc0u9wm9Ch2rOZyznfNr5bwZCzdyMg6gOou4EUW0s4gCqA6hb
# DATA geezJnt9L9dJpnB082iSiTI9kGVSJkAtWSqAUjrvTU2DCIJFHN/h6qLf0VUGMftq8HIyW2hwRPnClrPp0vBB7sjgytk1uRElKLIC
# DATA EDoKIKDOSv0+ZH5LDB5ronXqxPEapCp7FGBg/EmpAykko3/MwJW5wtQTkJwPOR2VO9lzY4alzVpFZuMDi/7I5zyutO4wQ6L91Apk
# DATA xM4BeEcMjHJftA1hokfqWPLmuyweW5FxNF+3pBym0RGX/Q3+tAW75rXBZSeBDViUmvkm2JhrY+yuls56CQF2XRsXFGB//GSzArtU
# DATA rCiwYxIXao10FbRfaiX2D7FllEqeLFLZ7sUWOGXuVEWkizkQlDn1CnSETRgBNlB4vQUBXcWYGvUr3hsRE6wumGjXm0Qpzx5lrwu2
# DATA K7GKKG8CkWvcW3llWJQYIEFEr0uUPttTS9sXLOiCFfyf//CHzTWcs0apaKZ0TUIh/kVcNepHcyN5z79k6kvMfUugWrhU45k+dT8n
# DATA a0uYxxeHV+eR4PP7Qz4UTnODSS86WkD3UYV+S3q4E6koUX8MCOwzhW804N9kwn4VNXpJW52ku9nqe8FETAFU1lnVibVgigMGW9nn
# DATA K6y24Kkeh3NIYsnuJvO0xzIeGL1Y6GMJaVlR65qCGRAdgtAfZYdGT2oKtUHBdJBnb35/fSHjE60zzj2V4tNFuAh1/b2DGRwmbTSB
# DATA zpiYT4KIgzl8QR03DyEA/YZ0SF6TEMNJM0PlhFH1Qxwt4PqkCpwihMQJzeUpyPSGUFEkV4lGuxLTM0P7BSvy7S22p5yE1GFxhdKb
# DATA J8Ex+c0TKoOuzA/UUYKRIsgOxCwTwjDhIFWggEa56ZyF45AWcInMT6gjT83IoEbVCY0aKc8lI1A8WsuqmbjcPFJ07iHNfzULN7Df
# DATA M63XD3et1w9Zgc9arsL5xqx3q+WwJDzCfnA5IEIFSZXLgLfJ2OsN5XnKsYoMGYbDIdewPQ4EvZTJq2mGxuEduUeZM0ZTQX0RBtuf
# DATA yG7WQoXmQYLsWbRBgrki1UO4Vu8u1BM7DraoXX80EPVHMfizAsRLqSV1Q7wUC2+2jB61RGgr6P3z6ddnf3f6xen/Pv3T2a+he3f2
# DATA M0ji0X+/Pv3t2a9EGu93p5+ffXb6Jf6e/un0y7Nfryrq2emwVt7PWI0Pz3599ks8dfoVXWS9PZHeo79/9OiWL87+gZ7789nPIaeH
# DATA HPSS8KRspPe+OvsF/f01fmbFvT86ab0XIVojlmbrzcuU82GEXjqVbcFQbPihic0I8z3gGCGGAZh+GCnI+gZ+f6i3kyRhP5opzJUu
# DATA MB5xb5/ETNa/VUnvdcmX1YGcmJ4dpUHt3LSO3mqbXJ+UnphOtpL4gZiSUJ4Ub8ZIZK05hifXopbNO6pn6tAFVYVMGPG2SThdOD29
# DATA HdrsyiX1BNbzWM5DD6LMEjfrEYDQo5vgeR7GPsyGJTLX+ESJ+miFc+ZZE+lfPnSARosmE5zRgZgQNbYRI76Q/W2RAS52qmclsXd+
# DATA IZzGnvPzT+nntaTepdz7S7IAcyOu/Ro8+06O/SJ+/WbcuphksQYsab1n2XWuQ0mvWFS9KCIh1YDpJgseMbVdIvK/4hNLIooli7Oy
# DATA xipMFsfhPJ7xM2HKB9pjgkvzUTxId5HJ+wB1KMtYxRxR9SJCwBt3qfiTCBtMYkJl2LMljj4zF3pnkC4SCIMFTDBKlczx/JIO2ych
# DATA +g+XaMktIzw4ogSIwAor1WljSIOxyH31EazWemZODc+p4Tk1vGtUw9vFe+w0V9kV7N4obr8MbL8K1O5U8ZwqnlPFc6p4ThXPqeI5
# DATA VTyniudU8ZwqnlPFc6p4ThXPqeI5VTyniudU8ZwqnlPFc6p4ThXPqeI5VTyniudU8ZwqnlPFc6p4z40qXrPl9+rty6riDYfdcPAC
# DATA qeIVV553EsbLqb7Vu5ZqXL1aN6pvtXY7rxs37He6qm4ogxF5VpNEPUui0ahmbeOL2p4cnvK7ufTaDb9f7680lN+seb7vj/x29bjW
# DATA aHxabnndWrlWb3pdn/5Uyx18KXf9NS23Ks3X9Cm1ZnXUaH3abnvtWrlBdlBrnKM6ZxJbkYnz22sroGMp91HmLeOsN7MKqOfe+61G
# DATA 32/VqytZrreqXq1Z+7RMZW2QtZTbtUmzQXn/tOx39ZVLF6DmX0LojnuFFrqTDmYJ3bUb9XqjsYPQ3WDYygvdBYNuv5EJ3bVbzW6r
# DATA aYTuBu1+tWcJ3bVr9VqjfQNCd+hS5e14w2P3Yt1a1If7XkijQBSUJOHCYt6KVFydF8yy5bJ80gq3rASpdA2tBCIL8X47rXUR+As5
# DATA VY9jb1UGTuoZtQS2tugmrLqaSQPL8xJyKm2Rrlu/VaCoaLcqs7a2Zozj06tf1W1qcDtYwXVBESft5qTdnLSbk3Zz0m5O2s1Juzlp
# DATA Nyft5qTdnLSbk3Z7yaTdbDE3KTYf2LorQmoDnHJ7Zf+78o2XHFmWS0mexfNgLPejR916N5iPKjyT3OOL+7eoBnAcld6jgmgzcMws
# DATA Znz7Xu4dt+Ub/ZjyKDKP38J2vL2ancpHcpjMSqT4zkIy/OzKkTOtICZTQHOkwx2idoeo1x2iLhzzccep3XHqix6n3kJ8e13HrKUX
# DATA MA4GX7ussppj1s+QyOMmVBcG6ni2sgx89faO9hWlre52Uw5gZATw6qlsbFLfM82CvBbDJGICuqaSbeDY///P3tv2OHJc+Z5+rU+R
# DATA MwOjqyySzSSZfFCrWrfV1tOMJPftblt719IKSTJZTDXJpJhkVZdlAbJ1584MxlgDuwMscHF3B4tdYN/sC409upZlS/Niv0DVV5hP
# DATA sud/TkRkJJ+KrOfuDtndTSYzI+M5TpyI+P9k0QlbLHgtquSvFr6V8RRSzGZYQzHgULXk/ynR1c+b+JoLJsJ+fVmEm1aEK5vHlwdV
# DATA UNo4HhxNunJKJNVDmW6v+p7jQCzE0Ldi2LQjmI/eSt7DfdWiIiMa9OziHu6zlcfDGAO8MDnRB5Lf6UFlE30IH8NPeaBD20vJLBkX
# DATA 2KdJrXQAr//gyIOSJipZDF6eGEXirRc6l9Q6PjdOzVCF2KUgKECYOX0dYCeB0aNC0sfBmT/BNTlKp1h35ykVSzAN2SK2RABwGpwV
# DATA GHkZtYuTZJ6s3dyxxQBgsqH3S5NhpDuid2n2coAZUp8BGNy+O9gdrBKEaGd9zemAhufnYLGDxDpLdr0l6+zW59xu3RYKe+3yQLxg
# DATA bi0ELxp9g5wkIFN/UhbdVvyDNh8jhSmylqF67apCz4gCx2VgUxcUkC6anLpETWo5PHUzJcS5+oestmkKLCL9+gRpVcM6q7ZnCtK8
# DATA p0dPhGapwKk0P5VtsQjzrO5RTtIl9LBRYjZU9hkqGH1II2UoITCpSXkDRaGT3+QbjFEyL8HNcX7IYq8S5YiyWMf4HTNRi3kOSFEV
# DATA PaNpPCmwMjvHRquy5yw0rXhv4wPYIEVQZAXgCMaaaD/Awtz6WD8CdEXFmrcpRV0d8Te0xFWXZreIDSWBc6/AU76Cd4TNsqLqhB5j
# DATA muxHULEqeZZRnbCy6NBjUIGivqyKrn7hYoxfIAEbu09ylqazNJdZmrlxynlMncf0NAP1+oUpJQapUlacJMmQVeq4QWTylIOBNJWl
# DATA IoklVc8L4qwoyGAE3Tk0I6xPMxWMPSuerN6pdsXLiNtRwN5kK0GpO0qbVMuNHCZ6vjFjN+ECDgfYwCAC2Q4KtgkUTCwu27Radafx
# DATA czPdRX9Zfb9W6eRcVZ9X361lPPPmx83HiGX5tyXHxX/Fr69GuejCEJTLT0YRdSZjdi0WcWRRW4ZY3/ADb99eyajUynRBuRE/iBSB
# DATA jKYg2Co3OCqQ3Y69v22qFz18nWK8RMjYQ5JizUNOdaTcQ8DYOgzTvmipagudLg0G6UVwcK4k/x4fJpx/XRqnxvncq5bzuVdrWrn3
# DATA iBdqkGzua1UmQbEUQOcpy1GKNKbcJX7hQQR8ETbreuoQrgiVXkBu5drg9hkWrM4wq0FLnr1FfSrF7s0JT2XHMoHJ8q0yV+uqjcDK
# DATA tylMKV4mY8MpHs2mGHIgWjrIT6x4xGBYD9U8ml0pCp6ZhB1gR+PgBuRdfYu8u48qMBFZiWx9MJd9c9WuWinPZV+Bp9Jsou5LUaQ0
# DATA TxWlVBD7pDViP3p3Eh5iK69eGmC92Wxp4Dx5ZvfhW2bZe6vzKxsNFMIveRJq61pn0pvMqRBuBNB9Qi88IJvDmOlk4T6hhjdQaKcu
# DATA qw4Pky6T/Lw+1oG9hyIUzEwrXDHLJ2ZVJqWBnnKdNXnRoi8i2+zBbOuaVlmdcdnAKBlnHAN5A03n4SNcVV6Xkec3qYZ1dV6FXrXO
# DATA e4aoomJbILsQaLqkHDFiuzFGnuta4u3PYsX3Ym6s8t6w2chbzm8qwut5cUhkGK9ePIXErM3x+r+Pvzn59fF3x1+DsfWNd/yvx787
# DATA /ub4vx9/zeitrxeBXf87/fQvx9+DsXXy97jFEyTX8b8d/4l++vbkVyf/WEA4FCaF9R399kfv5O/wU5Hu+IZ+/zW/6Zvj7+jNX598
# DATA wXgwILsUAezX9PWPFCD95Jhdz4JLJYP6ocsc2jwg6UPSGD5QapIaFziZdaasfi8dCmVYNBX44gGmf/FQXJDSbuFC7eH0OTgAUCjh
# DATA p8Bh5I2ovN2zozTyk3CwFuP1BlbGu+GRianjeNm+FtVBXDXIa0mpXB7JS9XCbMnokaqWg5jiOTmav19qo775nVwlvUiYF1yGKiai
# DATA hS878yMdLwf02qzoLpzp9SjKQAcZC2ICSKrusgyVg0vOS9HbYC+QyAgzVMGcIobn5whfS97bcVfPjql3k+m1OKdUShfIXqdXxtX2
# DATA zGIruy601+mpcGgvZw5cvDmgaV9nswJeiNWWq7IALsMA2Gj833L4v5rRXyrmQi5Y0K8b1qgugwO2kHxATbE2lDLnfX3KClwDoXrF
# DATA SZhP5ztTtTWCt0CwSEgcTsybdFCccllwQnEq18FGZLDH7OuFPwgbcFK43qJJOCgoS44GtLg7Q/FFXS5GGGsTqiG8htzNME8cYW0K
# DATA mB0jMA8oUHF5wDlFbRyumXhUpCxmELtH1sU0HkXaUcXLZwgdy9AwWwpis9CLxQ4xIChHCXOUMEcJuzxK2IZDzkZzoE1N56udBpxl
# DATA FnARkwBHCnOkMEcKc6QwRwpzpDBHCnOkMEcKc6QwRwpzpDBHCnOkMEcKc6QwRwpzpDBHCnOkMEcKc6QwRwpzpDBHCnOkMEcKc6Sw
# DATA G0MKq7WrXf75TKSwRi/otZ8hUtjC0vNGqDA7X/zAq/rNflBvzdGm6tQ7NqNltKlqU3KIy0jKoMaKlELK8v2cUs982VV8u/Dqufw3
# DATA 78yFHrT8Swy9Vc8Cr7VygUuqssD9at2GgOUCb/Wa7XZvPvB60Lrw0HOgt5qw2ARS5tcz0FvQzAUQBWHYrC40C3rc8/3mQS0YVJqe
# DATA 3ziFQLa6TjTOACDjxqYBZNJucwCyIGzVNwCQ5a4AQBZ0O71yBiCrd4KoWTYAsk6vU+lGFoAsqHVarUsHkOkGuhY+VfIDTSHL3W9G
# DATA R71AEGxCG8sHoXljWT+uc2rBkWk92saizJJnNl0WKNWVBVKxHQ+V0pI1YZ8Notybcx4FsQzwHM9fjDfJD8hOgEm1xCNZMR5JyZT5
# DATA ZZYlC33Bwgsqd/Rci3pvP7NL5qLfZHtuGRet1WrlaWhYZV5NKcuVW2GuLNZYO/kb53wPxn3oMGQOQ+YwZA5D5jBkDkPmMGQOQ+Yw
# DATA ZA5D5jBkDkP2gmHIUBcolO4gKkS8TNTdKxfY6c6fxmR2R+nezz8qwKF6EO2xBVtAR/sAP+2hSt4xFZpPl8E6muzsfhb3duSh3c90
# DATA 0NRCYYKEo05UGpGFultUr7pjB3+HVZ31wY0did7uHXQFH956nB1j6wpO7HNrjoN9hPr9Uoo49rHmvUg/PUVJZSUPmhhPdlRvBX1i
# DATA ST8lYNR9eW+sdu+nP4Jhd4fSh8Bfpd92P+On98Z3+EwGxYl+/Au+RvFYmppcgk3W3zEZfkdqHSb03OizGkZ5/qbSd6a8V0g4ffLH
# DATA KD97j3FIKn/+ckLRZ4IH5UecSPaJLX/n89WvY9JbJ4oHOzuU1CLSvHubTVtA3lSWUEwoyaZeUEPi1JfYjbv7WVZhrMsSd/s+yjib
# DATA i5fVIBVL5KrkkBoLdj/LMgxFh+KMKRvjVxU5jyXdkM745Zf1zaXxjEyTz1TMX5E7ccqO7itwRGhi/QFO3f37F/+kzjQCmxe/7O9S
# DATA F0ORWAi+6O+uCRvHI+2wH+K4JC9/LIb+eVYXPld1hCeTuk0uVmX1wJ1c7b8j9WwPM1hd9awbCpWgnG9Rk9lIpISF0MfVgVsZXXht
# DATA nYGbtXn11ARnSE97isvX7i6smp/lwFw/s65JPITKatYeVKIQFZ0kMwdcEi0+gxIPaD5k+lRdA81jMlbs5iJNwR7GI5ouLgsUK2n0
# DATA UDSXSY4Z43Qmzqgz4fQlnn99iW1JMjdBd4JXVnL++vU4mfdwCB5EDoiv6oPT4T5eNU2GyYRmZmuZMjdRtOLZOcJ9GaSZRY2Ni0bN
# DATA LBMxOSNrxsstEUmV5hW2u35ZSwMLZtPIidHL1C0Q8JR6kol82ELvT8gqK4jrSbTsEXljectqXjLGLBJwPWE99GeTKUt9xeq9Yxr5
# DATA R6KfkCipDyNiv0bo4zTl0efoiH6u4TgTyplQG5pQc/2rE+1yol3W8LvS+LoJYl6vz2IwtfKyVUbK6y3RhbKbEkaecZSgoR32k9wI
# DATA JQgBPYCVvHsQsUHRsaZOKHNhBR+LnlBzDAdxD4o3EN2G80EkpEZR1NWYsW35KSaiCvig5LQhrV5YoqTl4CmbwFOGiRQd692rz+uA
# DATA KBN2o4kEvnxefTd2+wg3+z5/Wn2nNncUX4g/PwvoFDv3tlTJb8JwXK2Tn5VFjmXBXj0tjs+zomxkw/g1SWb7/awxfMKwd5bw0Lik
# DATA 2YiMR9aiyjZMoz0fJDFrW3XYPPT0CXpYjTMWmxuzfC+MTYrDfjS9CMrAOfIv2C7/fhylTzx2tltoAWjjKriTSS9LxokrPGWeoW06
# DATA HIaDJ5RXWj6Qw8NtswEw3Yxq9KIRlwGLt+EUhNedTbS4Lg1SF8O0yJrhtnCGyvp8y1q15NvrNMbLvj9m6sxiU/uUbUV1LopWChli
# DATA 9WgEloXkJUvTyWJCquhdUToteX/DQIyo0x/Fn84io6BIlZQmdGAlTPuYdvRDronI16mquBeQm1k3tW1enlIHda8nOfkB1R1WQdRS
# DATA zQZDajKJ0shViC1UhRo1SHiycDtPIAU5Z8qq3AtZdlEh/waRmmRytisNOSPq3csPw9fVguvbteDXwwHbEWqqENksGhgHnCHpbIwJ
# DATA GCUwnLSP1NygIzqLstO55PFKDXKX5cgniu1GudaLIogoYqpFFkWUjqNOzERYUb+cHLGeoZmEj6LDi8hBe+zbtgKW12dhNpQq2Aoq
# DATA 18Rc1BRcmnYNuWtDZ69IPWYa1glB5aGMOiQDG6Y6dlB4fbIIUb+QZawCysKHVKmhA3mArWJqj82Nhao8R66NLAjn13B+jQ39Gvma
# DATA 5twazq1xxjWhlS6QS9MoV1U2R3+FKU7V3Hg3rp2Vsc67wUzGlRx73ujNyxzY/a1OLuprZtLLuxrskdNc0bNezqXsfCR2htC3pNcT
# DATA 0yDsil2Qc0jwrhb6mW0k0+vsqO0pu8ovolv4iDf04xUSKfW06Rn1dzPPr8rxTQwDEzLuyXjhM3e4OAyfyh1lOScXjflo3mrfCW+S
# DATA 4ZRYZbpxVNXTJqr6u4lq5dSo+s2NoyrbfhBZ/nRa3PTtWezMFRO/2rLo+Vb0Kmtip1YFjT9LzgXw9A+8vdu8T3FIJrbcyObHZHj3
# DATA VZFWyLIQx0LsOphdytW5MQ3uUzmOe1uCyCqy8c1Y7cNcWuHAEZOIJoNdy9TOKfz/J7JNO3qCShPzHkZJA9KRKcNhSMM7YDtjepQM
# DATA NMzAFBUom8VqIKWiE6rJllBSzd5fC2mJITkZFBlmyTu26C1d8DAToYnCi1LwuvEvfhFjSGH3ymiWQpA/PSLbNxmmmRfVjlk/GoxP
# DATA WTieK9Vs8dj2q2bLwJL/smeLHn+AD1mJnykw2coljTKaWtVHbFgusRfDKrdYh7MJ2cRk0tm0w//G8MKvQRvMMwhPfoO/F2mH//X4
# DATA K+YR/un4++Pfeyf/+eTL4++Ovz35L/Tk9/RJcQuZcQhioQTOIXsMRPwKGMWTL+iG3538Az30LW77/vhfKRz95O+Pvwcu8RvGIFKQ
# DATA jnn4LMwwTPXKJhZc4UE8QY7SMwXlr+QORyMxWDjJ0J0lwmQRPaBSFBoBDCtD8KCeVBs94zjq0Gx8Hdzwod7GQAMAo9Uc2tCaTOgC
# DATA u2q44UKpXB7aUNURfRs4G5q4w78s3I/tK1aH+yjpqT0tF4425AjkwIZxypXdYQ03K7YLxxq+8XQ8QC8TamfIMOnOBiHI68mUNXtK
# DATA 3gfo+7nvyvZ58eIXNsbTs2b/E8VhNuSeMpVtUHChJNNQr2WFI0HHLAANT6+Cq62W+ZZ1XTjD09PgcIZupD/HSK+5hWcZ4F8MT+GV
# DATA De4XP7ZvNLRvObJfzcAu1XIuDyxm4XW1nMuAE86lEisAIAEpzl/csRKrzznOJygUl6aCyoG2pjdRpyge3nwt24q1RDespBF7Refz
# DATA bUMiofGyZrFLp0mHVxx5PNaoOObHcS3p0lx7lJroR7NJ4oVDxr/xkB+R2RB3YiyN52yCnAUQPcXBYgTejeCNUjuq1VohWQ9UnO9F
# DATA YYoIsW3XmcIVI0Yie3WEUidr66qo27MjqV+OVuhohY5WeFm0wg2Hmo2mNptaxldp45/FxL8IC9+xCh2r0LEKHavQsQodq9CxCh2r
# DATA 0LEKHavQsQodq9CxCh2r0LEKHavQsQodq9CxCh2r0LEKHavQsQodq9CxCh2r0LEKHavwxrAKA79WCzpnZBVG3Z4fNZ4hVuHcwvPW
# DATA pMLA96p++aDYan3qN4rVhtcI6O9+Nah8Wmt5Fa9e8aqNg1Yrl0sdv13t9OYxdhRWfSnGrrZANpSTfgLwa+UBfkHVnyP41ZpZWcux
# DATA tYzgFzWjsLMITrT4gM0gF3yl2soH36quDN0kMxd6rRysCT04U+h2iTR9r1ZrHNRaQ+pai7XWQa21cU77izDChu8FfqNfD4K5UDpB
# DATA p93uLEVRbo8dlHajsYPSBC3sYL0bNBvdU7GDYa/dq+ewg136u1uxsIPdetAIDHaw3enU2jULO1gJas3qpWMHzTY1CP/vbzRfX8Pt
# DATA E/vWW7CLtDk+9zYzUKqp11sRdTdxWJD4LQUYBmolrrJA68PC4sIL5tzuttGoCyQ/7yZzz/NhB3h1+WOHydbpxjkUaNMJmSJGbj6o
# DATA u+G8oWJhA/ORtTcX6BFdLXuVl3l7ZTEln7QKfJ/8l/pjz7jXEwfnsrUwnydrzJa1SWZ7wgEHHXDQAQcdcNABBx1w0AEHHXDQAQcd
# DATA cNABBx1w8AUDDtp8N0m2eDGElMZHxRH93R81yy9XygWaWaqfDrkId2XKpjFfb8ghGT7ohkb2Mv8KLl1niIAj7//737xWGd+6UTQu
# DATA fUj/jUBbo3Dv7pVf+/DWB6ylzufoeKEGgdCPEkSJpzwUYQnLHL5BXLz2Ee5lOl7YThHirnkKn/hd79hH2SR1XpRO4UeOXvH+/df/
# DATA LyKzkPadaqX8slxlcU90DQhSo8wcQsyd7T7tbLc70/28n+nelhR2E856z7nY1mPC3kXTME+UvPdQ7W1tl6VwsGs9Hf7sHI28DArY
# DATA /GH2i2aALUoCnJUAlvfX6rP67zK1SyqCvKYXGV2bH8P1GHrdhH5ID/mM9gM4IVG1WAqoH8aTkvconrL7SQu+SwUU4fLZWI4nq8LN
# DATA Hd8PMymjMUQbkx6fRc5Ec+YUbhbK+UkEUzk0cjuwia5e6eaaTsFaLcgZQ84YmjeGFnpUJ3rjRG9OM6NuhhjOA6mvTLToJgZ/8UnS
# DATA Noo4D412AzXDeH+kyF9KQ03hIyc0LHQgbtHDzaIkkYbAr8I9qvE4vCGf5TtEhwZuyIGt3bJEM2Vj8NdjqM7AP5Yp2dg8GPZdiGqH
# DATA w31thvuipECfRCV9yq1mNeyL3Y4iC80fV9/L23O5Z3nMn54FeJeVF1tyVx6t4SfpXBXiyn20Cipdsa0EuPL4MBGxpmQGwZgQciwC
# DATA WRmipWiJRNTwkL1QIssk5iGNawfwIv8C8iyTYV69SFSKyPZLsvEuhCAM1Y5QNOp7bCjrM6fSaNTsYLmw86IAtFl4E5skS6DJMS3l
# DATA gLEBC8qcMfSAJQh9Pv7VmUvu4cYl91AOmIuVrovuXdgi6AhDZgNQcewr9e+USV/RmNVxFEsojw5D8bGkj6h9UxHIJPWe5jPCY6j2
# DATA RXFvOoimCiwwUXFJx8n0/EWWS9nVlVnWm2xZZj9ZRytT/ZKU2U8gQIR8bCcUIRsQxdJEeh1FC5rtCyOLcpc6cVxMemSNGJ5WLzoU
# DATA zSk9uE1FEh53yuIOl/Qh09+YuWIaHZd+e5Yenb+08ml6Borr/Y2L6/0Q4HZezKC+PuNRpX3R0jeNgXq9ffjDn0RHYu23Qyhoef1k
# DATA KA0Lk4MRh8YadSOPCmoCWhhQOeBVsQO+Fz8VfBxDE7LCnBd+O3+h5VN2ZYWWjcJbltnj1WWmx3PVK4pyIK5l5SX+COzDxzBATSgV
# DATA VuBAHDEsj9xR4wR747x7XL49xndRJwQRMox7Ynni2JQ3nvHhORZPGAHtcgH9Xhb3m18ilU1L5P1IKddh+JiqnxThUs4HRXqAkeYk
# DATA 1oYI9SUeH+9CCzgSQUIBA6pWw/0bz6wRAMxuHsriVBspKF3Rv7uANrOYkDMV09US5s6FMXkR/GxWEM7R5hxt8442u0o5H5vzsZ1x
# DATA sXGlT+6SBKdlSi4zPYyAqNywMY2L7RqhBpdEnst5svTeE9j7vMkay09N3jfDM2H1+ymgsywU011ZlzJq3Gmos/qGHLZD7S0z4C6e
# DATA F6hdezud4amAOwkgA9yp7xbgbik2zpfLGhxX3hhyJ7t54C7EB2GMCQUZKsWcV3MORPVA5j3UISz47Bplxn5hW7t3iIVM3l/UKK/2
# DATA 8vk+P/I4eoqeqGs9Rb+seazGj71Ndx/Zz9TKa9yEKxF12jTFblqy1KbPLqTOdt0d9ikU7xOyPEfRUcmWfFa6ztIJwCF0mHg+t7Rw
# DATA omBxesPamKZJynTHqjN1FhQnTK944KagjTteHBrct4jHXrn7tbo2v1htO/MYcEkFVq2Uud5ZLZz6qJmGX6o9uZ18TYXetJJhp1C0
# DATA CnuBLPyn0vWNKI4DmSqyavZ4NgHoXRa2k5T1Uy2B7A0gcs+J8Zwh5KgXiTqTsDe1EHLv6WvFk789/v7kVye/BkTu+PeL6Lh/Xop/
# DATA oy9f01Nfnnxx8itc9uifr+ni7/jvrwCOoyvfHn918ncGCffN8ddKIR0KX2Nop9KQ7TBxN97UZ8s89Eyd8f46PAi9N7qxnMUS0Xu1
# DATA r4Rnv71JHI261IHwt8NkMuga6x+e79lYfKdwJYjrbHDEdN0ELm2hiLLTIFugUD0PnoqeUkPrrkXIvQ4BDdaa8Phv4Uk4jlw2IzCd
# DATA wlVz5JYXzeXB5PoUHSYXZHBqrq/6+mkwufuhSIJfBlCON1+R7Uj/0pggriuM5mgwDii3WdFdOFBO8ixkM2eEzk3mVWY6pQ0bNZka
# DATA SgdFlouuKLzAR8Mb+l22tvdnITWKaUR924/j9EkB1g89ff/BT710HClSBo6/U9qUKsyMbSC4Fqcb0OaW19HVJs7SNnhTsHPLE+PQ
# DATA c856uCTrQWPpzmw0vBAuxKszGC7JXtjIXNjSWrg6Y0Eq6bLMMIbCzWxol0Gxs7IBoDksEnejMThUZMqYgdrkEM/mV2RLJxkOZ+iu
# DATA sYD3DmYQHXZYsKRISvnSiewRfxKxg0K8f8iwVG22p5Geioyv9+IJn6JN040JdwBppco3q2FilCEHZBFOxM+hfu3RXDnmAw68I+i9
# DATA 5BMa0TxOXocyMOlNS95DHW85oKBgYfNO4AW7Rc4KaASZ0bRgkhnyA7o4kA7uUybHHfEec9pH4q7hvZzRiDk6OCGP1gUQmaoSlKuO
# DATA eeeYd455d4nMuw1HrzMd7Fpnll/5TOMiPKpnnWc4AJ4D4DkAngPgOQCeA+A5AJ4D4DkAngPgOQCeA+A5AJ4D4DkAngPgOQCeA+A5
# DATA AJ4D4DkAngPgOQCeA+A5AJ4D4DkAngPg3RgAXsWvdquVswPwqs8UAG/ZCvRGFDyLF1fJcHRyGi3L98acQmnQzGVXLWg1gmiOrFap
# DATA UAHU1pDVrFe3zvzqZqVdqVfP/upK/cyvrjYb7Vr37K+uVs/86nqlVa01zv7qWvnayrrWuLayDmrXVtZ1/9rKOteuW82rzPBcu97u
# DATA 1efN8Fy73u7V583wXLve7tXnblzlayvrXLu+2rLOteurLetcu77asrbbdSWoX2WG2+16y1efN8Ptdr3lq8+b4Xa73vLV525c5Wsr
# DATA a7tdX3FZ2+36isvabtdXXNZ2u676tSs1FVpnfvV5M9xu11u++rwZbrfrLV997sZVvrayttv1FZe13a6vuKztdn0lZW27Hiplr9qo
# DATA 9IN6+aARvE1f806HRrse1DpLH6vVGvxYtb74WA2OjsY25piagFhweb+eC9JvVquVxZgE5cCrBEG/Uh5WA6/cr5TncqMdREG7sRTJ
# DATA 3jwTTb2a0dTFn2PR1JvlMArqeZq636r6lSBHU5/jq4Om3o5anV5GUw8q9XqtbWjqYavdC8sZTb3mB51K+dJp6uwMLrZ5k77xdMpi
# DATA u8aiZ97Wpjis7WfmgehmKW7ZspveqNHgDZrYnslM9MXdjnX4WeU1fBBss20ZdWtbxkqguxXqeta6FJdyWgZm2UXXCD6W0A+7yeEr
# DATA LfoRf8qeKsXPS/SqIVxgK5ZgKwvBrc/DLEBPbTXV+9dk2cr8Ol6y+0Ct9eoaZpYB1F7QzNNdmDtRkF/eLq+GrdsltcYdvqyusZOb
# DATA /eoOqu6g6g6q7qDqDqruoOoOqu6g6g6q7qDqDqruoOovGFQ9sxiVdsPOrrHvKNXeQ9H+yIQ/7gixirtstpUHR4wrF1GR4jDpRnuC
# DATA rqCLss0WjTq7JiITRdgge5UgqAd8FbM8kU1L9zQbnafGCnGufkOj1IB0RAwuiCmE2faaEng8VLCR7Je6vCCZdhEyFya+oJpz2yil
# DATA NFRHO+VCvbYL4wgHVXZu//xD9d8re3/1F/h3wsF8dHu/QOVqcdq5bL1FOD1UBfY+OwhH8WAQvlIpjAczmvanr1QLkIx7Jfj85xwV
# DATA nsaauHyk8fSPZvv7USrjIguQeQ/vvfeKwcZ3oniwgze8PJ89Pyr5TabJvxW/LtD611n+J9PhnQtFAhABHJrkIwjNjx/HApX3SxUd
# DATA JDpnxRLBqCCCF9DUE6FDfqGqM9DEm0Keb0rmsq5BoiQEyRYFpOdMyDRk6epr68wpzuC4t8KS/cxMNCCRNidPS09nlXz3DkYWOK7m
# DATA NHIg9qESACUXW/KGYywDwV8W8gIdTqfO6dRto1M3J+biFOucYt0SzZ/VLIubomTnjSdop6yhlY+TkbK7l5d0259BGhfCTKu02xTY
# DATA YgTebNyJVdCY37EaqxarYhrtvCRdHq21IEdn7utX7j7A0ERdi464eMO13NTPZNxWimkZ+Qo2cMKEemAAgbrBMk6RVfSnLFAvwaXQ
# DATA 8vVkzNdT3TsQi4XWlFKbA2LLs55knCeUrSjOEbTxKSkxjGvNIeQjf0mPoxM9BURNZL3QU5mHaaRapdTH6f6xsotYbi9TulVDo07/
# DATA I2NIedqQgmId8D6iVEzzYaGeqByKWcei5P0MI+fCI53+DLrFWn9MmSsljycNuYFW8MACQBVPbSFHFc4sCjIuodAnPTf6WMasxIgw
# DATA g4rpVeYsQbouR+6pLl5yRPXq3FhMbkyTsWIbcF1JJqwmB/WzdDbGCI0tx9BzprrWibpW/z8NnwhcAVYh2zOYfI2PVKHqwSU8DI8y
# DATA i0oGIIk9fNXe44gdmTpuDHYNLVOMQcT2kMN1K56uSza/H2/7JKFMa2MwDLnO0bxBJ/xdeFA8y7bXqoBMg8rrBQoNlUW7KEpY2Bpz
# DATA ybGUXNilLjw2ZBslKKcTIDJ0Gv6kJxiZoJxm3TCgM8xamTHVmGqnTTmVDdTnDJIj9vrOQ9ZEGez5FzjLRh1noDoDdRsD1ZmjL445
# DATA utLMvOHCyvYC/yLCbJCzU6XF0N/TPg9IsFWUhZo9wno9CoV1U+WXny010dOADtZWDsHN8RaZu69SBz3fUvVxtNwmr2Z5bpOXOmoW
# DATA DvjbsvayeExMWn8ngVtK3ng06ujoKPWluz9ZOGXGHnyyeVYIeVvP8hdO1xwETG+k0VrZryubsa+Vpzl/tDHGBtty8WZllWl5YOZ1
# DATA zMaWLWkYnDTYwx7V0wWD+cobmHlz1HLwzeEr5uvC67MYNX9Rb1sqxQKx61TCx0i9uEARmURkuoRtsroV4GOuveP0qzQFTQDuV+8+
# DATA Ggrwm3LT0JC5ubGWb6iIyAf5WQvLgIP6Po6S8YBa6Ae87oG8yOYfrGamiIsik5zTCc8bjtMQFVeD3oy1OI+U5iir0tPRVZM/Y+xj
# DATA 9qDLUzHTZIaBnRAy42QsCWYpqqtSpb0mYg8mZER2pusjdp/XG7wUFv+Rjp66KDNptsC9EFWJ8wg5eThh1ezkcERTNvopHkIOXVfW
# DATA pbG5L5O9xdi8gCLFjpvsrPizWvHzVc75mZ2f+dwG/MrpwuX5mQ1PfJ7HYbBqNxLzdRX8Zb3ySz+88XQs+3Z4FZxMmSiZpdrXegrP
# DATA OAvG9HvWJQPwbZ4GYPY3Bhobo/8D7gYRsTzAWN+QMZbNNGGeK6xW2fGbctyvZhCrdXiZ5vHH1fei1NlsY7/9GkbxYsp4Ld2kDt8Y
# DATA MaEM85234tdPRUxbweTzQF808aydVizBFpxpXvVX0D+KqlzAnhBqr5QJ6yNtHrew0/pKxps+LbrVTWPLGzmyDmxIHQP1HXNxxO4c
# DATA GzU+7eY54/LdxO6el5LFpJdp7KhuwKR+Q6OSuYOYRLxmoT3Tzy6g2qwVSAc8CGcjmg9hQSCd5hnVJv1dwGnY7OI1AosyhJ59AjIz
# DATA ENLSy5S8e7h8EJO9Yy+SsSUUPe2o1QxP1iPUUYeeomZig0coAJujFBvWeNbBMzYxonitQhlKkzBW9CawpMOx9NRz5Zk5UFTvmG0i
# DATA yWWs5R4xSJ5FLnJW7JJHczimJRwmXmGbBzEx06qbRIKPUjM/D5yoQ1QyygxGhnamCu9jRqHTOdnP26zJAmbP0rgDL0+cWMjs4/92
# DATA 8uXxH07+EVTr4z+d/Ob4u+OvTn7rgZ1NP/zr8Tcnv12kZ//T8ffHf6b7/v74u5Pf0t3Hf6CH/43u/dXJbwoeffqenvz98fcnvwZF
# DATA G0ELSftX9Pc3x98wR/sLeuRf6BaQtP/o0V3gdf+Ggv2Ggv0KTx//jqL1R36Sgvgd/f0dsNwnXzi69s2fEFInlgyjIshygsjS3Cnu
# DATA qzrUTAHCG/AyMK+WP1AjRKht2oIgwdg5RWbceBApXpiiXVHvN9FQe2aDZUbrWor2QzxEfVDk0Nm5+V7WPVw1PNsqkcsjZqtalVoz
# DATA Pb7AFTOdv7sdhVl3/Tp94crYjmisv0hUNoXL7OpYj2Rqa8XCpO4FZWVvUGgXTsq+30+gUx8CYk5j6kjbr5TB7HZSREnuTajcFvaA
# DATA i8+XLBbqpA6iwR3Etc/bpMi+S20vVZhKb6g3p2xT/1ZbMFlrui729amRd9hrN6yfc1jXeOvtRvMXw3N7hSP5RQ7kG43jWw3jVzKK
# DATA S000Sc92+15rU7kMQLVJo2wPXZU87ryVx4fLuSA7KSkN+yyVEU77koYeNkL2ZclWVp9peh4KmXbSP5r2h1mBWXshQ50bClmMoXgT
# DATA IvX7iWeiK+BdzVzm2IwST1rNcjhvybvHP7JAdypkYlZ0liUs1asioHSajMna6isK7jRsI8PkgJ1YD1mqDCCb8qsTp6JPobO0A2eE
# DATA 40s7vrTjS18iX3qjIWWj+cqGhu/V2O5nMd0vwHJ3IGkHknYgaQeSdiBpB5J2IGkHknYgaQeSdiBpB5J2IGkHknYgaQeSdiBpB5J2
# DATA IGkHknYgaQeSdiBpB5J2IGkHknYgaQeSvjEg6VqlGgbBGUHSvWqv3AueIZC0WXHeiB5t5wdcrEHQr5crB9Vq+W36/ov5fIyC1hK8
# DATA VdPzm7V+UKsfNIG3auYf6/jdRteff2zo1wKvQo9Wy0W/4VWq9MGrNou1mlel/9NvjWLTq1U9wLP8YrXJ1yq4PfCqLa/q425cLnst
# DATA r9YsVnz7rbwTMs+2qnaDsF5exrZaUjcCxKdx4FfmAW3tettvd5aFUluA8dmUtGoeGSzhWgCvelZ9q3mSeRQGjfZCDCuV+vljWPGr
# DATA WQyD6gXHsNW6gBg261kMG/WLjWG1UTl/DKvcJC6plGvUSM4dw1q1cnmlHPjN88cwKAeXV8pBy7+AGDaaF1zK24D0ZBDSID0ZzyyQ
# DATA XqsW+NVWHqQ3j83jK+E8SK/XbUVBBtKrh0HUaBqQXqfR7tIc3YD0WmQdV5uXDtLj7Z/FddZ9qTrHp/vcemiRRZdzCfnN/KxHZwLb
# DATA WHDZUt5j0+NOsdKN9ndzIc8R+t6KaFyPw4LEfd75XWXXtyx5M5xvfv1ehcyTtU3X1ErafGd/btVKOoLx9MajnOVuHAs4YqB94dgY
# DATA VtxyCai2zAHNfjgrPOUFW8TzqdqULw0UhuWVaGB5Zfl2qIVXlBBrslmtWT6ZqLox2CVMVnHQaa2G7mUlXLDLZM0sYrG2qeRa1Ug5
# DATA u9cXDk8FUOtXTqOygtpuPuoggA4C6CCADgLoIIAOAugggA4C6CCADgLoIIAOAviCQQBRF9REcY+t00KIQ58FSPhOCizDVr4j+cGn
# DATA w/aktsTd/2kPPxZRW+5wICIesaeGN/WV4vbzcqFSqBXq1EfGvfkeUt22u6sfN3ff4deZirgzKsTgv410t7ennrB6vd07o7W5BICc
# DATA HrGy+Kn3yCj5dO/uU/0G6cnoirJzn6rujP4Dvc6eY4xxdGxn97NcTt7hQ8DaVuQM3Z1L1WjvLiWIj1/CGOV5O5ofn4NDEkpy8lNh
# DATA /iho7pUUBG+Xzbn8NPTDW+q8HzqKrFbu0ajLErJyypjqozDwHsqhYyRhTB0sY+5MwqZs8QK59xfq7bti+S8vm1NSMk329we5lBRi
# DATA aueoRZIkDvTn+P6RKQIFVEz2uFZq2z/tQOcRyd0t7Od+eosmEVSxExqyIsqYUedICo1fQ28rv+Y3y69Uq+U7+6V9uhfG4s9wwz02
# DATA 6ndwaqGgApRt6Li8q++Ono6TEQTbwsHDcDh+nOSfLfuLz75cKtcRIUrIiIpoZx+B6S9yN5T04hGvbOJO9kDtyKdkvLMsxAYVkxTg
# DATA A8lMFkwE3HEHH172mdmY9LwmFyknXv/yw+Ydrot71kQGJV2olrECJwBIuFESrmufqzkJK+NrBKOuDp9ldf+Oqhqf6zbAU+Apthtx
# DATA Ed67v3cYj2hiVeJT5Vwvn05/+Ut18TBqP4mn9k/SW9zfnfZpnPbemEy4dsuRdGucRvo4i6Qe/PKXmA/eu08RCg/DmGZ/nH3op4cY
# DATA J5dU5i1bUTK2GpH0j9JQ7nzOs307T6SMJM5582Lx+LqIHokCD6QP5RR3O/Iimqbptkn9jpnKLunq+HxcPKBpXa7TQ5GZx2TI27Vi
# DATA SYGqUlgSJNb46RETlPUcZ+1r0uolGPGpmUO1TsvGadks07LJH7R2ojZO1GZTUZuVAuSXJXbzBtZdeHSF2sQosmVbtPDN9QmoXYXK
# DATA uJgCdPkxPng7KI709jAezabRaTrW+lnTOZkLRnJZqYbPS0LL3hClCV1ZJ2Gtj/lStPm4LhTjj9BlcX4nLJxBpcMLaH1ZaeLipADk
# DATA /nzGmPUkKyfMj2yW8pK15A1Pgcp8Zz4jtAcnywpza5Z0ftCfU7de/y5/83f5+WzGg5Wt3lXZ/F2V3Lv4wepW76pu/q5q7l38YG2r
# DATA d9U2f1dtQWr9brDVu4LN3xXk3sUP1rd6V33zd9Vz7+IHG1u9q7H5uxoL+u93m+ZdWl/FtOGV6ur29PU5EFPXQ4UgXbQSkTXaUN/3
# DATA RNBKODpDUznpwGSExOwB2GSepA8htTTJdXkSgl/wqgUv4OGoAYpWNGIhVQ87CDhoAQoPDQnMihgNVMv9px76V4YZWLJfxtueqUrR
# DATA MIV5g1YEwyCIMMVq3F4PbAMp82dfTMhBW93Uaf3Uyc2Uns+Z0rYg1muXBeXNXdk+r8tAeFrymxfM7bTFS5fCOlfiZFlDkE8empYq
# DATA XBTIjK/Byt4AcdRnRCxwQ3lzL9s5qI0r8Vrq+bKc2KHcock0VDShkmQMrXtKoTWcsMgVHKNkDOFpMqvIvmL+Ka+9iFjrWKbxvLUL
# DATA OoyYp/OupgIeUAWVKTfyhJ4KKR7QOw6wE1GoQPtgk7H8JL2cGTnQ5dNi6NvnIsw+1oyc0469Ssn067GUctXSGUvOWFpmLOW6Kudm
# DATA fuHdzCuNrOvXVNc1n6pzyLLSR/AAjOg+3oyUaayPJ2iakAGea2T7M5ofs6t5EikN7AV5b2ouRgHcUgZP1BSf69CcYzlnNSyKqJv7
# DATA aFzVzZhHJCpdo6+MYTPp9bzwIIm7vPo5SuKUXeITrakt3UEGHs8SphXdSt4jGqK9HoUmIuopr5PKUWIMvgOJS8r7FxHIkdECp55l
# DATA 1k6p0c+mYrixjByY311NhEOMS957SmfbG8adSTLuswNG4eOisMNueTxPOQDdanRfyz3xmbsnZFtjpNTgdaY8iqZiRqSZ9PMgwUaW
# DATA KWi+sgFvHDLU0Or2NECv5N1DZlLQ8XiswNsIgl1ydzwsbOMqo7dDucsucw9nJNAXj5A7Gv0u6eZUeYf0Nl4ZX5O890PYNcIt3k+M
# DATA 6jyusrlFJQGzWApYY+ep1KWST5NhMpkkh0rfW6o/r5LrouGq70kmjrCvM5l1oAHDGHTxXWWHeLO0CcPdQNOpqDDwKcryuvS8yfL8
# DATA 7BnDAs8CIGdAFh1PQSJYi2KBKkX4BIPUlIewPpkMtmFJbRKTBjb1UjEN6fYeTqijKZhxUKoDcIiCCcCLnkQMn0fNo2wcSiExeZos
# DATA y31U5QFI9BSZ2QgDM9aUknE6n0ixp04jBb0u9ZxXrhAfyVHJhdm8RxjR5sEmt5HW6nWL2nGMYW6lV3mdEzm/UGJKYU3mZX5lfuU5
# DATA X+vLa+kXaVam8V3sa3i5RBpNxsISZgE3oot9Gy+YPOSSNZV1ik7H6oTRUi72rbx0gn3fqxtm/oW3Z4Nz+uKf39lPhrikt3WTZJLa
# DATA fMt/Pv7+5G8BpDz5R+ZO/ooJl1+c/Pb4v4MoefzN8deLgMt/ZoIl8JRfeMff4h+GWX57/M3J33qMvvzi5O/pz5dCuFQB04sYa/kd
# DATA Bf718Z81vZLBmHTbt6Bcfn3yD/TbHx3C8ubP2x7JTGuSwEhiUxiLRslsvz9lRo7ITKvhdRBPoa4hp4jNRGw20rYLmVIY9UKGt8qA
# DATA zxZMKjM3YFBgFoZ8BnUtv/IR77igvjAeeJ+QxchGlCNZZnM43QtcNcZyacFcHtCS62VqzR91NRXkUf5mVFZz6wNVczG8XSTNkoxV
# DATA FlJQa5iy14SaxNiRLDcorQsHWd5TW6sG1DyOiofh4ElGaiKzGrwd4H9UsmDrdkIcN6JRdgJ5NoXXCbsYIQw0ahRFZORjAZ7q5RHP
# DATA DRQFCefnxwsky1Nq3mqzZFlzui6i5SmJcDxLN8afZ4zXMMuzDu0vhGv2yob1yxnVNxrUtxnTr2BIl3q5JAfMgH6N7ecyCJdLkurR
# DATA PJQ+MXsuVMukklzEssDrnCGyPe5gnEWKObnLoswbn9XDk0RAgdI3tbFuzvENOW6jHGpvE7hlztGNKKlkGO1Pdndjq593SHNsrAGL
# DATA 8kEqVEDvp2lmQsnIT5Ybdnn3KGYxDAFBE8YjXlsytEtYO7G8QHmGUWi8kHXPQkMq32o3ojFyGJPZcNiPOBahx6YJb7DrRY526WiX
# DATA jnZ5ibTLTYaYjaY0G9nEV23en8W6P7dx75CXDnnpkJcOeemQlw556ZCXDnnpkJcOeemQlw556ZCXDnnpkJcOeemQlw556ZCXDnnp
# DATA kJcOeemQlw556ZCXDnnpkJcOeXljkJeVWi0M6mdFXjajVrv3DCEvl6w8bwu/rFW8Wr3uUb55frU88MuB5zfK79YaTa/RHFSaFa/a
# DATA nONa0r3tRRzm0G9VvQpldOAXm/R3y2vVi7Wg6PvFCoUf/OK9mk9hN4NBvVr0yw2v2fD8SqMY0C21YpVe3ypWgmK1MVcmQdRodxf5
# DATA gFWKduNTPygXg7JXafpeeVqrNr3yQaP5dq2aD6PeaXYblcUwmjUvqJU/LVbKjWKTIlWpFX3KC4pRgJgWm41TyJomcgscPb8pr+vE
# DATA E8yWOlz8dY6E1+Gi9aXmTgRUmItvN2jWarUz0PK4/mpanjQFi5bXrgdR1d+AllfvRjlaXtToBq12RssLenXY1oaWV23XmpWMltds
# DATA 1Hw/unRaHlf74nrDgL37c75pKiqcvfzcCkDbBjl2miR6Eeem8nXR/4c/1MLvnLaGsNzYWQV/s2J5OoXPhuzJg9tB9mqLkL0smC0g
# DATA e9oBuTKP7JxWGaowdqr+2R6jCttpbAyYQWzFNgI9dqsFrvJq9l2WrwU7q9aYE6fkhCHaOficg885+JyDzzn4nIPPOficg885+JyD
# DATA zzn4nIPPvUDwOU4bTiMUtc1DaXxt3YDGCCLJIZYbWtqfeoY+ht5gsHd3Z7DAd1Ip3tUd2WsUzNOPZFrzcw8fdl8e5CsZ1/zd0idJ
# DATA PKIAPqT/wIe6Y8zLD2/pY+dZXErTp8jXD2/9eOFEugrgZXzWpKj7ZoeCDlWDnzRbySmEu4PVaw5WuwPVL8iB6m31wq/3oDX7JTNX
# DATA 2iKOaJDTwtxPki7OFnvsJzTHbJkkgUDW6Gxf9/nsZ+GMIv99wVrtyw6SX7Rq+/Jz+Uv12zc4Jp/5aY1+eCQCdShtLTupKofRmHkc
# DATA URTSZBhBCIaP1kpV4xPwyv3GRBbRDcyfL89Ojhcgg0y2ZtbYec4IPVN4gJNeD45pfaBZdA8RuFQ1fsX84fNtRMQXqokcyA0z6+R6
# DATA xGqu4zSred4ZVM6gWqJGl1UoJ1jjBGvOakettNcuR8iG+3TdDMiSEu0K1sDoJ9NkfxKO+5ao+LXppl0AwJLG5R8rGRpr9NpSs1iM
# DATA AQRygYLFauzXg/kwHHPmWGP+MuXbC1Et/oDlvaVvpNoIhRT0fJcgXPwmbHV+0ciLnlI+eunowuWDWbT4nVE6G4RTUS8/Usk7RELH
# DATA 1In3POrvBoPLkC2esabSVHNnZqwBPtcaLva9gShPQ+K764kIvR7naPi72Hcx/fFBNElZigkrVcy3F1kYZhsVw5gM+NmYGmR0wWrU
# DATA jawTnbOgqThD8GCFASIG9wVLRM+xJrNpmQSZd0zSQ1oryBseGfNDehuDo8wAkLaiulkOyhTlMTmw649qQkeZ+pQMaHLiKF0hLdUB
# DATA YFHrSlm6VFAFYnEp7xEEvqORx+CVUYcKSstP9RT1gPK+YBSyEtU7a0lTLDwdaa0knhFNZu02RPK5XJhJjGqSDBhfLOOAaBxNZhDy
# DATA 8nSmGR0v5d6M5AVmsTtUuqmboR6fn+mHZVC4CYibgCxMQPIWppuCuClIfgqycmJx3VqaitfBTIt+OGbYcIgZhi2OnUZKd09LQc6J
# DATA RTJqR6tDKvRRJJMZS+dxagtAYqwcHIKfNBNcyLzEo7TYGTVl6ruoFA6iJUqPm6ptcmrHd9/kpc0s3u2jbHbE3OX2LB50jRafigw7
# DATA GhfdxurwqAWg1+htWe1nYBU+KQtLWUD6xwyeba6wikCfWTHcs8nirOxeoaHbSkoeAq7ea7YQwCpVn1+VjRHq5dYdpme1n3o14R42
# DATA M/ywBo8xlpqNuo9ty0Q5cudvpwmqOszwFn9afWdnEA/bHFF8WH0fdcwJNmXRnW/Ix+ze25K2u3OYcm1rymq8bWpiRFljaOZKF5uB
# DATA pdmrM9KZ5RxOumZ6ypsfZKKq8jGfD3NgLt5JbboD2VkgE9sZ317zngxNMubjbTIVypHVuw9jZjV1I4YJUWutipdgmKTTwZGCX+In
# DATA WIlGip3XaoTXFY+mMgRGIoeJXZJpP1F6oqFAz7V4LAPFR0ZqllouT4u1e1tJYXqwzJR1qA5qXW0G1rfIwA9oTjxg33086dB0MctC
# DATA zFGpYwCKy+7o1CwHnhLqFj5RW3SoJ7vPqwRsG/PeSpjtw6SNR6j3i6ROU1E8SWXRTFHAuCwuIrusVrJlfrXW5pdpcpJhP4HkJ7WL
# DATA /chkFbwJfE8+jwyCSzKy5H1AY2bBY5W8mIywI+V/UhAx6s6FEie7VcQdpjnzNGwwxi3qXkRWmY5ny4xqrM0o1YtJNr0NP46Y8/HI
# DATA qlX8aqoQhxTLlB0x4WSgVk+1bwZOBGyDC6FVKytdPM3Gz/D+7R9l/sIIS4DYky/kXADHuM/jdghJXUZX8E3X2iaDLdrkuwDRoU+j
# DATA dlekRBcFcmVqm32ZmptQ61RGWitvUZgeYXFPE+HoEbL5RXqY81NskRQYL2tGfp0VzK9sXsPeTaiIaYwcREfsJsjq2IB+ySwc5d0V
# DATA hx/NbqkJsicuM9aQIdTDs8NKL6KqRVGxtqAOjBM5iaqjZK2ICwo0wkncWZpv+YFY9tbZA7G5Itlw9/1E74LTytNsgqndaXCKqJJU
# DATA lGid36XTGGLPiwMiY4mNoynQvDZK7P8SkJh3/IfjrzzGeoH+9eeT/3L81fGfj79ZxIj9P8dfH39bPP4TAGAnvwaA7N+ACzv5FV3/
# DATA 1+Pv6O/f0d/fH//++Hvv5EsJHUF/A+jYV8d/OvnN8bcnX9K/v8WbwCKjN1MYX1EIX2kw2Z+Pv3I0sWeAAj2SlR/s4+kolfqMAj2O
# DATA kjHzGxmwzkM7tT0xELsJlM/Z24iBxnJJKzFcvgt9dCaszm+gHiQWCXl2Hq+lir0Fc4nZ7aMjhxOzfSiqI7hqmli+QC4XIxaPrDXc
# DATA N3Qt1b8sssRGUxwCNH0svspIF00ukicWTgVR0A9TGk5hwZKlm/R6Die2aaldOFPsfjjoYNUxkgWwowxQHQ55pz0vgQx4ncTrYSrh
# DATA MReO5f7MKgdIusNhxJNfjCW8jhj/ImL6hteNo+kSjNiplW61dZJrS9fHEDs1BY4j5kb3ixjdNU9s60H9hVgUuaoB/YLH840XQ7Ya
# DATA za9oMJcaaedBtt3q+pvOZaDE7LSKY1jt4Ogn9BwWH/IJRQpMLHVhYZFoTdLfAYN9ME6FqsRJm4bpE7VXBRGIRzg5hmN8Kks2Q4kB
# DATA YCRD9QF4XQrW1M3ITlJtZFjvaJsA8KkEG+1gE2BtKyYDYYldMIPuQjxdZg8oa4DBR7ADsHqVPqHATDxiOMe5NlH9GmCXNvaQzaaT
# DATA WMosGXWiySh1HDHHEXMcsUvmiG000mx4AmND4/jKjPyz+R4vwMR3NDFHE3M0MUcTczQxRxNzNDFHE3M0MUcTczQxRxNzNDFHE3M0
# DATA MUcTczQxRxNzNDFHE3M0MUcTczQxRxNzNDFHE3M0MUcTuzk0sU5QWSRdbUoT6/VqUfMZoonZy87bYsT8oOpVW41Pi9Vy0af8aVSL
# DATA flAfFGvAavmf+n61GHh+reL55YrXqBQbHu7CHX4TGLB81nV7rVajt0AYA+CrVm55FXpHreHVWsUWXah4zTqCDLwAGC/PR9gtvK7a
# DATA ygcb1JvdZm8JmKtatsBclVZgwFx+OV8f2rVGLVoSQFCzAqhaZK/mYpWoLSODVRrbPm/lS7Xa8KqUD5XAaxbpL98fVmo+5ZGHzC1z
# DATA Fq9OiF2KdGctCPpBozlHOjMPLJDO6mfglHHLMJwybmQWp4zqUaMRbsApC3vVHKesV+k2OnWLU9aq9xoZp6zb7NTatYxTVmnWq/XG
# DATA pXPKxtH0VEoZxhd93waYL8tRVmU3WanJy2MY0nYXSWAmZI05y810a8EPvYD+VAJ2OubQXJKjEoKK8GZONZUq41irmOnu3NsrNfYF
# DATA shtvzrYRz9MahJdOVyEXvzVDeO427QJzyC6H7HLILofscsguh+xyyC6H7HLILofscsguh+x6wZBdyuKwOFzd8Cjdey+c9ku9QUIT
# DATA G5h9H97CYSxK/Y9g0txW1/h8FC7KV5pmwVClVsPW54e37o1pgvcULspocES58TKCfplypTcTuTA+HtazdK7UWSteRQIpC0gtfZgr
# DATA VIezoEGGIOXYTciHtHFAxZzBEr0/R9lyx463PXbsjhs/r8eNz4LXugHHkNl9p/1d6ylbImBl4r30qPISvtZNObz8TJ3huwzgVv64
# DATA 9QWTtuYqw1kRW5YjNTtErnI6w4JAnlEE5JXqCmdXv3r3TZ7gs66c1qHj6gOh0JHSm5ODsKb6HIb0RDs5xGnnaH82gHyflp0bQk40
# DATA 6UENvzubcAUNJ0Mtfa/OxPO7dQTukW0dk/HL22Z1FDQljLKnh0XSNmtxTuEn8nhzilgmWGodcNqgZ8dtAScq2xFe3CWbbDZpG+HJ
# DATA F+SopxWGs6ucXbVGrM2uXE7Xxem6bGtQrcFtXY7ey9+MkkN0/6I40A73RWMNkhtqYPOvXk7sAuhavAKhdoDoazlteJ7o09WfjqC3
# DATA ECkZFuMW83ae7O/OkYBGvA6UgXZUEKab0t9zOCRKNHXJ0JMZxixvWy6hz6aeRbbkiHGEvZzZjyvk7MUPAaCPLdgyxhZXGux3To2v
# DATA fj7rV/WFDMLVLC+Lsx1jbNexo7wmwuwpYUoT3NWZjg0y6pS4qkdNVPX3HC5sbTz9NbGcIyip9SW0VuV0ETVyruoWJQmV6u6rstdU
# DATA xVOtMdpavtkl6V3iA0kBjb+K2XpbgjgfBcpiNlnt2xY+Uvr0CvESotkbfcA34HqyGzA3aNZKiZ7GouLCwx16HO2C+nRGvRC0ytPZ
# DATA /n7EHmgAI3hlQnUQyQQYC0CVWFUaozAHOgKgYqBpXMJAY9+4ancQUCFTfsb+eCoa6MFAITjcN4xYKFDBOE1lJO/GPZZOmYr+ECs7
# DATA e2orb2TiI3L0kCbiaCxRJ8okiVhWGZ5GRMYLx1TnMMBtynZ6Tozd3AjmzF1n7q40dxdMG2fxOot3tQl7QxQO77P6HjSLexhk4hHL
# DATA mC3nO2m+bCYFOImGMSM6CqtU994UpuDCcMPCZvuzuAucYTYwUmjUXrszAAh5eJs3gfPQhAWBQ3MfjeuGaap9TzzU/5Q5ARjPJgkN
# DATA HeFUj7lshw+pgc9gQik7INyfRBpfuThkKv1DCqlLQ7VJDlxVCwMnSwNCXIY9RxFrwnnhFBWaInzHprZrMmT0lLdH4R0xoAaU6ytm
# DATA BCLxlhzw/ibF4NT83LFmeGEjp4BCnkaTToz9jjkIqmQ4FwyL9llChcpLVvLeAmeLu1H2pjG0qw+bi+9igAmIlXDXvRtNuZ/lZMC0
# DATA Cadz/jYcXDOR9fhwA9gn69J4T8tRmv5eJ/IDzNo0e0f1/VCZLIjmngYT4RGsP1JBD9IC0zFSQ+3URpeYSe8jMPSURzDB1EZLHlkm
# DATA PCS1YWlH3bgTSgkqfCaycqGmW5iz6CmNeYOjdal8n48UG/OL8SU6nfd4p6c6JDKbFOBJZoXxoS5+nj4qUk4M+IkyX0dQ4lPinxYj
# DATA jZOUV6oseY+i6AlTQuCWZZ4H8pJvVdVCK1bm+DLsPxVuCNQW4SDWjuIw5UltuD9K0jhdIHOwIXaazvfjhDomzs+sC+JWszUpmn3a
# DATA egy6EE605eZWjQHubXZiXwIZ+j1UX70PhppriKor+u96mnIJlOj7OWc52iyVt9BlL4EU/W485VnZhLotCEEKFFIxa7jnFIHJS4BF
# DATA PxjIO9FBcmqzxsXTrO4lgKLvUQekWzx6qa7R1+Uihbdo0r1gdvLzPn+zuDj01DS1sTj/FRCc4++Ovzr59fF3J/94/LV38gUQNfT1
# DATA a7r8zclvF8k4/8yom39hqE3+7uM/MiXHo59+dfy7469P/kGF8j+Di0PXvj/5WzxBr/ot/fJneuEfvZO/y5F2LJiOQ+M8A2RhBrMZ
# DATA 7VphZMHzC6RHQbahChe4x93WIaDch8qi2o9YMfgJHM6CE55qViJDRnkQBUNwf7CegPNuFPb4LQ5/k5tjcnu/avqNVRiXh76RpGXd
# DATA ItedHs/D5m/FyGFu5KnepH807Q8vEnfDm2xp2tNHje/yjADIPd6Kidsd9ubUErtw3g0muUkbc0yuZ9pjjZ0iajrM/csgnAzV0lQ2
# DATA +YxTcUUv7KEW/XS2bWUuQaVFvRimdWS6wMG9gL9ZX/9WGx9ZO7ou7M36mDvijRu0txi0Ndhmu7H6xfAFX804fZHD9Eaj9OaD9OWP
# DATA 0VL9TKLNgHx1beEySDUmPUJITucTovdfZJsY2J7oJ0MNg7HKRGa6NKBhsAu7nFCmoBsiRaoYy51kNhE2RTa+6oTLUXZ6CfKKg9+M
# DATA W6Om+LkxODTOdT16m3E7pRu7s0Gkt0TyEha8il46jjpxlBZM/DN2sXK0DmJxvUbU2Ya9aHqUcwWqdDBOlzHRjALuSKLyCXKAGgeo
# DATA cYCaiwfUnD5wbDTn2MR+vRr7+yzm93mtbwejcTAaB6NxMBoHo3EwGgejcTAaB6NxMBoHo3EwGgejcTAaB6NxMBoHo3EwGgejcTAa
# DATA B6NxMBoHo3EwGgejcTAaB6NxMJqbA6Op1qJq96wwGr8XPFMwGrPcvC2JplppetVauc/4mUrN82vVt6tBJZ8dnV6zHCzyT2qUgGqt
# DATA 8TO/Up3nn9SCTq25jH/CpZQPptpqeZVa5T/6rYpXqZTpT8Nr+Z/6QdNren6j4vmBT++qepVW9dOKXy/6VSpDEHNqRb9OtxTpG91U
# DATA o5t8eqD2HysterTiVSmEavNTH17kmleje6r1XLpqUbNVLy8CYiRCRTLhi77fHPo1yhe8qF4GnmcurZ1WtxV2lqVVoWeoFGMyPxS7
# DATA plYOMnZNrVW2KnBNvhwtqc3dTlTv9M7AjuGKbNgx3CYsdkyt0giD6qnsmHav26vn2DEUn2anbbFjqvUWByTsGOokWmFksWOCoF2t
# DATA XTo7ZkCt4FR4DJxGn2e3GsqLxXFRqVt07LFzr0L/Nn9om9sNNh+yIE9H0ti8Gd5sJ3uLl8XCuK5KS9ZPycLysFTp1eVPLjRPWTQG
# DATA KMOjqOn9c+QaKeK5FFOYsIy8QP4Y16gkuwnjyvbn+NYajwqiQRnm0x/1r7Yw2XrlAXElrWaDssxnXX6OvTQjVgbkoDYOauOgNg5q
# DATA 46A2DmrjoDYOauOgNg5q46A2DmrzgkFttEGopX1u7b62bjRj+I3u9fnUhXqsgD5wadfqqZRZlWrvbqx7rz02iXfvoJ1/eOt+puaF
# DATA wyqWnMuIclhpumD6mmfWmJMP7tywOzdsnXxxp4fd6eHTTg+v1Jq8lFPFr6PmQmkuC9ycLL5W/YkL0EuH1hzefBhFT/iEo7TZM2rN
# DATA ZWPLxanNRdFAqXK3ZZWEMkSrDypH9yXIzunzxgrcNqZS7U6gPefRHCkaHF2C5tw7IxxqnkoPmyqlbNjLvUyg+hLE5x6z60ulkUwQ
# DATA 1ZtTnaCxowj16+4l6M49lKPE8AGSKaeSbOACl1KurD33Ps5ah0aADi1PRjiYLGReYi/UbBJdsPqc8sAY6fhMkzGnDJAdbtUJMadm
# DATA KcPQBUxzPYglUZ+JwosEPCRU5w7rc29UytQ1u5MjndEZqiEcHIJbOIxYQh63YKGKDI3BoOS9G/dMcygA9zBYbItKRXWEqEy8Pv04
# DATA ibBgNTiSJ7l7OQxTiY4mCim1Wq6DovKOxgZvrmhX06QCS+wHKgBqHRRNqS99+AYn6kQ8dDLp0R4NKaskA3Su6OP+1E2OcPKdtxnQ
# DATA eMJSADRSz0v8zI1UDyMcB1SnuGXSKnfIuHO6bPwzfvLYISed/Z7Z785if+4s9m2RkteoA8SL+WYhej1H8s2Y5c8VHAWi5yOP9/Ku
# DATA gUhesXzQjZfTuAw+ZCZydNFwSFsO6qxkSGuTgp42PcSxKlMdZOLHwilKeKoyV5DY1SClqHY3gtj4+kQeBg0AW+g0tPGeN5gN41Ey
# DATA oymisYlGVMkTiNiMo8EA0u4YQ/tKcZ3sr1HJ+0lb5PbJMMGma2gp9ckkVZgD5tnot9vReAsGGt/FidGxeB92EQVBsaPKS7XGMrvY
# DATA 5OPzIxFvQzhKoaUepiyhLi1EazwPIWE9Wfd+dkN7uXe/JS0oJfMy5aXokvdekk61/SfiQsz+0bG+gwyS9gX2EpRvqL+GbQBhe+pG
# DATA qKqzbMh8TJ53kRirZ3C2mrPV7JHBOVtfXGfraubkdUo4vseLlbo+KwE2PnptQSkhrcdwhANot0n7yZw3BXYjMGCSnWjacVjyHmRi
# DATA gDiFIyptBu3DZchOg9DSD2SfJvsOenHHS2m63zGelTZvJcs0A0VzcUMNSE6xOD6yxi9rfYjJKJxMNE+ID5fgPfD6LDES1RnHRdql
# DATA WudGJeVPyk+mPFn6xwyIaK5wjgM7EnE48rRyPyWDgZWCpQRIs3jO1UQ+vypbAtTLrTtMR2k/9WrCHWbmvsPqM0bMwUAvjcbwhybK
# DATA mpu/newGblXJ4ep79tnsYWQWf1p9Z5vtNNbInoiVou+8LanK8kHGY+0tlBVo28+HoWGNq3CtzWh5PsNJ1zjhecFf3PEqB60cmANJ
# DATA 8c5g0/plKZ2r0GTGOXHPJGA+xpKXYzbY7kPEMZ5AyBT1PjNbYa8VlSZnQSRGi5iZaQ1SGsaGSTdiP/4U9iwMP23BCUrJdibCAWmk
# DATA OiMWGtJG9tT7BQ24Jdu/uqEv1TPb5NjSyCfFZI2WMAPgFcvd3IjoGcvpOm/LblU8WeXbsoQerS4hXY2lkB6N2QebLyFqxtyRiMcd
# DATA 2BdoZfbJ/hE3aOhJXVdWv8UONGsgeF5WQURqNYH6KKYcKF3sYFRWyvnLxk7BzS+YB5sWzINwMmBR2XAw1AXzKOkxjHVEoxprph5i
# DATA kkcj6H5+blby7h0kMWbGlPfGrV+wXd9cKmPqXzA566pZIqaH5y4PO+JXVh5Z37tlefz16vLQvbiUx1+TwbLQkc06ndmA1WSxCKhO
# DATA EqrGoSeriqVHvRSvJOA8Ng0ZJe9tal1HBSpCMkOSeCAqx0PuxZLhUOSfybgYCkuMfoqRg2a9+PwFlaXo5hfTw02L6eGs3Z7vz15n
# DATA EWvVm0WjT5KjrAfTYlwl74OYprvdGXX0+7IUZeST9apQZuGBqU151QlnQsc7d1nY0b75ndibm3Zir8eTLu8YGMEBRI1jZDWevihe
# DATA 92fDuFvEQiFLjKvy4FEnZcMe0kJTWOYfhJpLna3z27w9lLDp7SgkMp7UtgloIcM9dO5yWkzQmUorb//JNkbb/jNXJO/vvp/oDYda
# DATA g1tMfrG4eemfoZYhzViQHbqU1cLp5TDRnmmPV8ZCS/tJlEOh/R/H/3Ly5fHvTn4DVhkwZvT5V8dfH//r8Xf09+8Yj/ZHj2Fn3xz/
# DATA 6eQ3i2C0/8oYta+O/0TP/t6jvzjA428KFOLxH+gbo8/of98ff21eYpPU6KY/H3+NT4qj9q+gouH98t7vj//t5B8dFe0ZgHKbbQ68
# DATA 5TWZHmrsqiFzQ7xYyKsFnhnxNqsIJp5mAQAaCncCy8hQByBwBnSgY9ANFNGV6vFkynvG8FxPlrCMUwCejrXkNCjLoymIne/wabav
# DATA j7uIq6anzRfI5SHUaLQIB8l+hvjiHYb88nkO9+1enHXTb8ZTC99xcQw1mNLq3AZqaCIjOGeDw6edXloXzk97TzDgXpuMC+zoonl/
# DATA n8YdM70saCMrTXAYChkJQxbJRHen9rRifqNI40+hkhJlnRPrfBXIppLlyEnEnkUmzOpjAkMqIsFrYLCaLrDV1tfL1UbMXCu7LsDa
# DATA +ug7wJob/y94/NcQtjMM+y/E8t7VDPkXPuJvNOBvMd5f/nAvFTGfdDPK36zmcxnctnzCeZDkDDHQMZPq9hFCKsgZxslMXiVxnQrQ
# DATA KR2GWPgyS2+e9EvtKIVLK5pgaZITTQN1dmxBRa8b9wzbjZJ95CmSyYbMtoky13hbDY6skEHBfomo8wRjk0KTcR0T7hWfGuadQEKb
# DATA i1PeQ5VOhcbFS7NROhVTAfmSWQ53FMUM9KzpjEIYhqNZD58ntpGgPK/wE7BNMzkqJiOHbHPINodsu0Rk2wajy0YTnU1M4iu0689i
# DATA 1p/XqnfgNgduc+A2B25z4DYHbnPgNgduc+A2B25z4DYHbnPgNgduc+A2B25z4DYHbnPgNgduc+A2B25z4DYHbnPgNgduc+A2B267
# DATA MeA2P6h2quWzgtuCXj3qPUPgtvya87b0NrJVvWqt+Wk9KFbrXrNa9KuVAf1TqXjNwPPL9EvV8yv0qV6sVAf1lhfUvVbZqzQ+rdbo
# DATA qlcNvFrlbd9vfVpsFqsNr+IXg7ksjVq9Src9Bz3zG7V6tbYMetZaLLlK2auVg37QqBxU62/T1/wLTFh5CluFUlCpB17DL/rNYbHW
# DATA 8GpNr1Eu+g36UvNqda/epC8bR8yvLsQs8AGJa3xarFKhFpEX9fcoAMR2UKULOVoc7+TMvyzqNeorMHeqAnfiCZ+weyqVvpKh3/wG
# DATA g+RY1aCebwEmWAoAho0nT5eRtZ483Gzmq32vx991/8tyqCz+Wm1SvaEwtsTGcTPS2DhpkRY2LgqatSDIY+PoplqlnsPGzYHkBBvX
# DATA 6rYybFytUw+CRoaN63Y67V6GjWt1q61ydOnYOLS/07FxVW0UiEmgn1nBj0My5/yLwQ+9Gv2p0p968EM7iDle3DtDmkpMC9gKjPh6
# DATA 77NiB321Y25Pk4Jy+c68M0/cPYXmwWGBV8lWrIipaABeNf5s06WCUs3KC686yQfj6f0UOYPEzJewq1q7+LSXM8+0U5lUoT9+oE1+
# DATA 9hXFU7KwOjmQnfZhU79cWcDPlVfz5UzuF+wcWGOKnJJAthIcR85x5BxHznHkHEfOceQcR85x5BxHznHkHEfOceReMI6csjjyHUA8
# DATA ovD3YO99eEvaHCX8ZfkORRjOBjYxP7z1OJxAhZYf8eRmNK+X+QJVizexmW7H332ZcqMzLH1I/43uWafE3/hp/hgeP/xeOO2XeIa+
# DATA w+H8yC8FCCE73rfk0HimfAspLtPta9RcdmzFHaJ2h6g3OURtH21yZ6ndWeo1esnXe8ZajgYX9FnfJSetH5pzgVJHCnllNXOoVw6s
# DATA KkEWPksMO/pQ6TDLSd6IVfazw5Pj8AiTaTk8Ca2VkXVycmMN5DdF9bgtjKguCFR4dWg6dHQETvd4E93jTpjOQiWbhk+r70SXSlmL
# DATA Wz+Qj6vvpQ62mySc0T+Rj8+CAnKWF1uKIN5fLYKoc1VEEMkomxx1oUMUjg7CNFNAxMlJal5QEO8k7DaZjcc494yNBjiM5k1EFjIF
# DATA nkMOs7MXjJpaVPKoVcc4Ojyno8PjYXdyVPCiMD3ihnJ+3cO5NFyZRKVV/y5OMdTUZKVTDdthMoMZmZVNZ5b2qeZGLJKLM+hyhDoU
# DATA uWo2czIjAlYl7BLBMKCg+uDeoYvIlKmVngMfD5+hfsBf2tbMk3OpU2cJeAYK5oONC+YhVfUi3CpH0AC3lEP5YHOBSmQccevhZqMb
# DATA CINkUHDUH6HhaN1QnCOEYhUUw6Mx24bIcEtNQwQHsLYl41s86Cczlh49v75rLilXVkpn7tze3bRzey/GzhloeMwmljIyTVBozodd
# DATA gdNkrJtOL54MIU46G3uqYJIJS7Dxr6JeckiJmiRt6e4mEb6ybths1CejCuoGtozHeYokF/MrKxFrkNyySB6vLhIz3EqZPJ6E8UD0
# DATA UkIya0yh0PcpjBPYb4nkcJemPTDyUDUNDXMSquagNKsBE9ZKM5mSRCb2JiIsgyNRezt3weSjf/PbyqNN28oHMielCWo8pipsCga1
# DATA G5YzTd1lixAMax7GeToKVY9xyuM9pvng0WJjrkJmpaIZrkTCpyxqjdKF5/TcRTEX4xdX6/h5kBPRjzvvlvNubeLdsquY824579bG
# DATA XqyVTrDL8W6x8JYB4IXefpKIKJ72bd1Y/dp1vi8cafBsD9iCU0voptgwovYh62s5b5NanmE00wj773miqhZKdzrDXeX20g1TJqUo
# DATA RQnVPG+6suyKcf1UeHftBD03erFhzAZShbdVD0Pe8qo38kZj3npd8lc7yHgFCbU8UeU6NqpleT+ZutHETD+44JryFaEXdk/3Fc/3
# DATA OsPVfiy/FLADgQKLowndXQpy9y/4spSFZRyFsumGgnhDyxfO9bKWmYTyoyjw4SKdKtl9ZZsu2SVp4rGYZ2MaD6eyIf22BHFOA0iM
# DATA FAxGVnuz1SwfT8T9KsRY9AMLKtED1mscaS9tQWYMbMOxVyTcD2PZdYUt8YKRotlDyTOQu6yeljwutAIPfhaQhcUrsyChV5lq6xiv
# DATA gzU1jkeCsUKYZBEbCUIsKLKCGg6NQdKxfSTNU4T5QihQ2quI6Wwf/FreKZCtYapp60hLULJeZSY7OWML9cgz2wX0nrgx2zAaL4us
# DATA fu4Nz2yocaanMz03MT2drfn82porrcMbqFbNJzrM6YJFM2xgmaFvwezkWIFCPolkmTDVVmj2EMsuced789Stb77kK/8t53Tuvko9
# DATA 6HzD0scCEa45wtWUE37WmUW5EA7427wI9/xxPWmmnQSTBXnX0agj5rfRv7r7k4XTfryDjwpxQdzceoq/cFo2EBbPjq1oe2wODn4Y
# DATA HvH0BXrOxjC7z0t2MjkamUVB+BP3KaTxkSwvytwJNMJxeMBzl5L3kJezptqCUvco+wy1Ei5jccaxwTO/1hViPZysNE3r2KgSzFem
# DATA N56OBwg1jZ9i67osQ0r1vnK4x5UbTxmmjCrUQTTYn1F3YcPK/vnky5NfM5YMBLFv+POfgC5jbNjvQRTDLydfLlLK/lfz46+Ovz3+
# DATA Biiyf+MLvz/58vhPuFTwjv9w/BWjyH6N77iBX3fy9/QHILLf0esAMvuGfv6KUWbfUgDf4beTLyiYbwErO/nCozC+ogt/j4tAozl2
# DATA 2TNhHSJtPPWCP4TlynXtfQVE0nDyBKt84SgqwO1Bs9IJzx3HoUx/MMjQDBVHpXkNCXoZ3mzEgbE2+SweMBuVWnTIuzlpYhlOBZIa
# DATA Yas+dWZrqWUCk45koHTQMttWtDqMq0aXzZXK5ZHLurGcw0zNnT9WV7iiLtDLMO6ZO6nSSU2cXDC8jOf5ccobENAceGeYjqojmG1W
# DATA ahdOMdOdTS/m58KBOJXSTj/qzmSbyEDY8ZD8YJAz92Ieq716flAcxiPY2uGAKjf2kdzRnl5GZ4gVNokoYAEpxCN0wWIGKstI2uTA
# DATA 4Js3rZqrTZx8U7sufNnayDt6mbMALswC0Nyy7Qf+F8JBdJWD/kWP+RsN+VuO+Jc+4Et9zCXeppfdiOZzGdyyXIq9SOboqXikmMLt
# DATA Jb38vj3OhmmfYrnP6yZodDH2aRrLiBFHw3DMCZfXoo+ScwNUO0FdwlKLRibJfk0ecaXee0acLd0QW8Y5pyqFR9kxw+tkwAcQRNxl
# DATA h9owoCJIEUuviwM/ePmTUXIopyO6anMpsFHjiIu6n8wmYH8xgypuxwNkFaw7Bq3QeMS4KRgLooHAeC5zhkCBnEbJcviU45g5jpnj
# DATA mF0ix2zDkWajKc8G9vHVmfhnsfDPaeA7kJkDmTmQmQOZOZCZA5k5kJkDmTmQmQOZOZCZA5k5kJkDmTmQmQOZOZCZA5k5kJkDmTmQ
# DATA mQOZOZCZA5k5kJkDmTmQmQOZ3RiQWaVZCxqVs4LMer2wV36GQGa5FedtOWZ1ypNyrV+vNw+qrdrb9XkEWSWqd3qLOVn2KStr/aDZ
# DATA 4M9VQMbU5xplLH9uNj2fcrhaKw/9ZrlI/6rPvv48B/WinO/2KsugXpXmQhQqAUWhXPnUb5Q93weCzav45akPt3HzNHxYIwgbnaVv
# DATA CuoLODS/EYBL5lUrxVbN8+s1QND8gDLOrzL5rdY65XWdar29nFZmQdSKmA6EEOiXGu21loDMKC4ZyIwiZUBmgmPLWkCt2mtUNs7f
# DATA +pJXVcqN7FVV37/EV1WFyCavqtQbl/iqoGKnqlm+xFfVGUWnU1W94AzcCirHXZqGyknvaEHlapV6tdnNQ+XmEXJLoXKRHzW6QQaV
# DATA C7r1qFk1ULlOvRN1LKhcld7brF86VE52FxZlmUEPc1WeQXh6dcrYLk0x/+xn5qFwb0XUmcdhYZH+VltGf4P/s3FwWKiL/1OFPAw3
# DATA g7yVGuvcmnp6lgU6v0Bim/e6fBY8m6pkcuGwuMUK19dftZvUgXXzTq/t7DCP3bVYqloNhrOyao09txDn/LToEq1Dx5hzjDnHmHOM
# DATA OceYc4w5x5hzjDnHmHOMOceYc4y5F4wxh7oQT2mGPwmhxU4V7I7Bzu3d/czMScbpHtcT6aX4/DKufmS1fGn4e3dNs497O3/Bj6qG
# DATA u/uZ4tJp5SKIocqZL0YcjbmrFuPyzufy6u5M1p737IB+JLg7XMoQeMylkyUd+96iv/sjP3jZDxAdHdpdCaA9o/kiCtXEjOVmWYF2
# DATA FEXdFLw7/QwgeSJDkBrtpV50KB3IWE7lidgXXeITjLnkIKNxinFPm/UTvFiyShafdnhCt1uSxYednbBwUIipEMKXlaF9sPujnZia
# DATA Rvm1evkVf7dQxqYvbvVYf9ob7t3dGd7d82u18msf3nqfqiQfseRQkUHK8OF86g0SmrMOb9fLuz+s1HZpBtZlPaudSuHDW2XczY/p
# DATA Z4Y/pBsXb7qT1RzJctSAnZRjraoOnEd7HL8dpJ5Rg//+xT8hY9M7uPLy3rLC3IlfzRfia37wSlnnJod65/Pd0idJPKJnGVwokVYf
# DATA X17yyl48itO+EkX1A12YOC0rDhcBIP50BJUJwQHgeYYe7sxVmKKuFbt2taDGw/XIZMsuRfIOFziVRFHPKuj519aZjNzy0HiycD7D
# DATA OEjGkDp0rJUztLiFDlmzFXWlM/MuClyfhy5Nn6KfseIoYT/SYeqHaMBFWAbTqA+iOaUIpxSxXinCOqbo9CKcXsTWehErdUovRUfi
# DATA wWyaNQDetaU1PWVkN6ISN1HG6Cp07MVYERn3iVgxc8r1uJTp1uv7TedlLhih93LrFbVgroTrV+jRqwGXFemnOFnOPCQj7L2jRt7T
# DATA lPRNMCZK2ZVMSb9WXialX7Wl9BuVsq2l7werpfQtgwbR54jTxIRmVVyt8nL6uZutfLODWFDL55jdrZa1/bFaV7/G8awFp99Z5zDr
# DATA S8Jc0N7XBxgp3XwQ8a4yioUZhJZDt8ovKmcyJhQmDZymfLlpx8d8JuTK6b1sPOOhUCYgd63LcwVyMa99iHGTW7z91uzq5bxUDj56
# DATA NNBOqJvIvTn/U4b3zMplJR1BejKFCXh2kQjvwr8nUjfKWNGWvK2cYTRmujShs+z+XCfPZhCEP3K3KAFeqsKsPQPJGdbTYLgBizlo
# DATA BsEqDZq86IxNBVvkfy3nhEkG5uYPGAn1CgX7tvQQZEPATuUbPPviFnkLw81L3LzklHlJzv50UxM3NTl9xnGtEncY41HBdSSQOYNM
# DATA 5e5NMxER4AFrPpm2RqUXpixyBcEp1hwzIlQFUU4bhuK4NEJoWqxhfnIxh17ANhsb+y08WtsAE77mByI8FwlhFq5StG9KDFXo1Exp
# DATA mNFF2ZN+OkM09/m3WXpEY+6ImV6UQOksCgpCJNMjPdAykJ67i/SJDnTcT6bJ/iQc81A9jmBIK3nfeMLSY5LE/LA3DRmr/F4yEWVd
# DATA NdbNw00FkWxZfpJaMUcsHBp3ZOjbDhUGGdsEVccmvnusTh0CRQ59uHvCTxOsRD+08aLwkIMwwFJr8O2ti33cZatubeTnjUdJgUEK
# DATA CEQ4NQRhqPhPDei5w4JwCn+hNYkzZT1h2ea191SxtNFlC5/A6rVDqb9r0nQPO+xHCcit88kSMyHPjV1QVTQVmczCB3DvqzcjX8ls
# DATA 64Pgq5ANkgX8A4C9iDzWkjss2wajpoBKNJKkgHkH720yS1V+qIBjyod7B0ncZUlqVmkDQEGylAaohImxQ0itjfmkG+9OWT6l51j/
# DATA jdBElANcJmU6zlhQzwlXJz2ZhUGHbjhMutK4UXh82ZSVpw/PJb0efOq67LSGtZRhwRvP2mShWM+x/hw3wrALC8ibcB2WykpjF8OL
# DATA +ZUeSOw06JClnVKbXJfER0CDK7jXFIOIlUQQyuSF1DPE0Pai7o7SOqbne7PB4EjxVlRM2Y2TckWVdA9zpEJWFpQ+4bCfKHVE6iCx
# DATA E5SKeNJHO5QCQx8/j6gVw/T5s6cdLczZ0hurQTvT+bk2nbdlhV2zOrS95389LOwxRgINu2SjSur7elrYzVGTfiYkVU8jSGT7/jXL
# DATA 6yKhYnmF7Itmis0rji9Fiin3G6t5o1B5FxoZQVIjUjFrkoHtDo3GuhO7+z5rlwhXjKYqrE8skyZ6H/2Oe96MM8sZvQcks0ewy4VG
# DATA RvUmu1dmJrBpZXd6AgsvhhTZkbrpdjJY1TzFXoadi+rLU4twmYNxLSYErlhDcl7QH4cFxjLE4wlqdBqZZiYKzqGZrso2GzLsh7iL
# DATA 7Nyct5VsbogW21robGnzFFJyasai5NrAXVhnW7D1njcrL8OaHUZtJX5tU83+l+Ovj/+lePK3x98zZeyb4++Of890Mfp08p9Pvjj+
# DATA yiaMnXyJK4uAs/8Tl49/Rw9/zYiyrz368hVd/IYufwcy2fHvPL7nD8w4+we57+S3CmT2FUhq9IIv6d/fKpAZx+crxOnk78BAY97Z
# DATA 74+/px/o/j86ttmzYstKI0fD0+LrvGRlyJtYB6I5nKiL8+QtoeCmaPWII7Xyn0JlkRny4j1KDtjLE04yr5JFQkTzWIsye3s+Gg5n
# DATA Ztu0WUdx1TSzJQVzeUQz8amkCy9X1+dvlx0E5u6HUUojUEcGbC6kC0abiXtJ9PzhWpGFP6YWOLDZRoV34Vyze56ld57NDEwN4EVj
# DATA COnMBkzhaB/hb5ymUO45UE8kgmLn3H/wU7pfNM0LmlOh97sYiAnbPweAF3t0cbDAM9uwZq62cRab3XXRzTZMiuOcOWvgrNaAxpqd
# DATA zQh4IZxaV2gAXMb4v9Hwv93of4WDv9TPhZywUGfX0oIug2y2kEimm1FWpYvRAuNMlpU9qp6oqa8I6Kngvf348YNHBXWwVK0Mc8nw
# DATA ntEJ2Q+8ssPJwAgNp0RGU5qostSeB52neszdFG9mqoJHeQ1lsLwBgJTFHWDOMiMgDzgbT6IufCN5o8A2BgrcTNFZeDAwRh1lHrBV
# DATA AA6VmIeCnOL4p/SajG7GTpX0KOWjlOqetuObOb6Z45tdKt9ss7Fmo4nPVgby1Vr8ZzH4L8zed9gzhz1z2DOHPXPYM4c9c9gzhz1z
# DATA 2DOHPXPYM4c9c9gzhz1z2DOHPXPYM4c9c9gzhz1z2DOHPXPYM4c9c9gzhz1z2DOHPbs52LNWrVWvnxV7Vu01eu1nCHu2sP68EfqM
# DATA M1dlHlPChLZVq+QOi/n1Sj7Xq8Jykmxv5jKu24yCqDeHb6o2g0BQXfP4pppksRUPebfEQ9hXWTyq84fWKlk0avPYumW8sLrFC/Nb
# DATA TcOgyhHS/qrWbfqN6mLNadao6jT7Uues5IX1dqsTLuWnrUteRUhpl5S8ikXz2jh59NCFJa8qjK9LSl5VPb1V8uihcyWvWqnciEZS
# DATA rTYvr5FU6/45Gkm1WT53I7GTd+GNJJe8rRsJknfeRmIn78IbSS55WzcSJO+8jSTwmzeikQTV2uU1EorFORpJ0Kifu5HYybvwRpJL
# DATA 3taNBMk7byOxk3fhjSSXvK0bCZJ3tkZiA1vLTa8WBAe1er/aqh0Ua/Vh0W/VvVr9oHoaQHV1IzgLDZMtXUPDZKPZomFW2/VKMzgL
# DATA DbMchT3fomFW61GzZmiY7U6n2+1YNEw/kJ8vl4apNvPK7M5y9qhlN8PH5Ak7mei2U63Fa+xLtk3kQsX8dfGe+a0Ki0tmTV4yKzWx
# DATA VUYWzXKhqgXztSHXefUs/5ieBS7fbJjdTbPJ/Uk4zK3RnZZc9cyS5fnFG/RK/UKeL96deRFX7ZCUF/lSROIKWAgESw2LqE9V7fLL
# DATA Ba1WCx6Y7eCd7DFakip2Gy74nhe3C63kfjpap6N1Olqno3U6WqejdTpap6N1Olqno3U6WqejdTpa5wXQOhfRnPtxWwEUsToH01PB
# DATA MTWDiq7c9su1ZtCo38nNWdRjfHgYj2nEIRnmszGuvOzjyUrtjmJjvqGOsUM/YDTtD44M54oRiRQTqldvYn//ToWxiG/FrwtS8V2c
# DATA M5dTyuPBLPUg2OypF/GzKkqrnr/nVYIfmrdlQjsyL6U8OIgY1blDcfgR1vh3l4Vkswytc6ZOEMYJwuQEYRYPHTt1GKcOc3Z1mJVK
# DATA ypepGqM7a8hBSHtBcbGSAzba8M4bS0Lm5uiYXQXQUIZKBn3IQMYqHHz1FJCgfjLXzac5ZBvcCEtBgr7FEeSbyvpOgxNcTRM0wzlY
# DATA guozwmbBkjEGRZ0Eb+dv4tdPAyJawZmk2NdMaoLT01LZIhlibaAHgFdUTIKd906Pr37ORNZcsGK6WaZvGFNtB3E7hVAiJEcyu4W6
# DATA rnEcnVZdskAy8GR2yUS9cVrM62tivRLyZ7oAPWXi8VAV8jMP/VtG+jMWYmR6P/RMVMeE5cHNo2vkdWAbcJGGQ54D8PIMC8KouWaH
# DATA JlWsFs1QE+yNpOlNwTvsU+Uj43CyH1mhqdzt9aivbc8m8G3gOZpcTSIoNMVTLfCj/NUy80hZlpuVmKhKHYmBzDqYdj0refeTIbvF
# DATA qOsrKLGeUdfoP2WiS2oy15UnwonSRcpsmQwyO6R4zSbsW1XiQxtQA583pRjHPHETgRUTAWfzvxA2/7akk5uiFGnvlFiPPHkr5hFT
# DATA 1BJ5PRoicSNW7aG2NYzWsk+uT17y2VJXO01dem6Px2WATxYFNC8afrJMh3QpACVXdnpLjFTkZYC/N2HPaxNh6R2s6rn2jtfFtDaG
# DATA xpZy34r8x7jKmAUHARIRjc9wKmWuzM1NcJiPsmm3xiu+/fi9dwve/UePCmoclvbCw4LScgfEUuZFIrQ4hkpoqJVUWamRSsHIfsZp
# DATA Nm/QYDtu4PEUw/YaouIj6Qxkw9t6WOQ9KxKqEusU3YMS6EjJo3LsOEGUsG4Eml806kARdBRR/JQea4FqL1XXvl5mE3nWvCrrWjRn
# DATA vgM5JepacFasaR1tBVNkg1sdMIzEnyEwUpj9on3PBvTkSEliqliWvAeaU4OY8+qY7shCrxfGg9lkHc3yoQSDhatVPMsXyAK3+2tn
# DATA gzsbfKkNriqJ88Q7T3zOultpvN8c/Xau0xipM5xz6Imn0HjgxVcTp9i4l/AgmRcf1y70efrZbAycYMn7GfaIHxlEC93RnXUgIjPE
# DATA WGykjY2/nYnGbO9sLOSe6RZI88TXu69qw+8Rjnlzw4Z+RaoA2DLjUH3Bq7eNlTiV3ns6wUcR5sarOuKsJ3tjktAYTA27v/SGn8qY
# DATA 3gO1ecUtH8BkQypFi5vFpnHrbbzztn6/DEbz0VCGqjLgjMXDb+re/bHanMg1uOBhWOlR359QmTH2k6ratMt3qjGi4MlgXNBS2+Dc
# DATA AVOc9iXcrorWini8F46oTnVtW9BE5l4mgT/3u0TBNt2M/UUlOokg3s2LB9ryOj0iP4sn0xkU1VlK3IqDKmA287i2sqQ89ymTZGAi
# DATA 85MxK6qYG6iSR1NWSR/z4EkZNBjoqp5a8bmtCuq2qnQruPTrsd+PtJ2X5b2YfGF3SIO+nuVkbB+tJK5I7Wk/mQ263C7FnB3B8sPG
# DATA c0ytRF1dCrjksX1JFvAgORpyEGSfg2cdQhzekqEHi/6TpM0Dp5KYn42YhahCWgcEHyWHSq9cm87htK+j/8GE5eyp3nssbiLObl5v
# DATA 0X5jdjqTNU7BhNrbjF6KOju+Bz8wIzWzcYGEAmRR384TI5DqR3Cw03AejfS9XcV6zNYG1yXmPXFFq/SEIp4Pv7px7yvPOiKm1zMy
# DATA rkI/GoxVfyYLnlZfxDL4NFAmOajCOAqfoISlx0Tdw5plNxriBfYMS4EVKBSZDzIWHq3AnpopO8YGn5v1T9TPeLghQ/z5su0///yj
# DATA zz8c3XrpB8/7f5T10eBjdBjxaAao6vjowt+Btct6rfYDtW48969fDoLKD8rZfz8o+36jXP+BV76KDJihzdHrf/Bi/veXf/mXD2dC
# DATA iOhQBxJ3eZxBpbiV8l7kImM/sgri3X/3Heo1eJmT2ncy6PISPj1QorBeEqkUsm33+bCN/v4J2Yf6c5K+xKMXOv1B3PbU5Qf0Vd8y
# DATA MQ+ms7byz+grOJKF4UB/n5Hp8tJLHzy89+DBGw+xgfrWrVsv8Rmbl9QGy57sq2Zn0w5NJrvRK7301i7vZsTJkFtg8N2mXvE2qL63
# DATA O4OYZjC37rwkW617aQn5ADffo6NRZwcPFbxbNF9v3rJ2oN5ip1ARoRez3Lq1u6v9S6XoaTzd8XfvvDS/7zMfNT5H9rF6iN5AvePh
# DATA iN+cBRR1kFsF7+cqMsvf/VHhJc/zPpvKKZJXfN7uUBiGT1+f9bD30a9Xm7XCE7IyH8X7o3Dwyq1H77z1N++8++6tQjrtxskrP79F
# DATA 12l4uFW4NY7H+Ed9/+jzXZU9amNqNJnQ0PPLX+qNqikHaF/gxXLZ+Lo6S2QP8V7utJZ+vouxYJqoYxUq/3U0+MHXuKCO+CU4GIXX
# DATA /4UcHirF6aOwF71DdtE+Ding9hLy6z5Wsndx59w171WvvOzyXT5tszQN+oqK6yEMmR0V3/k30v3Zqa35oLzPX0IlfuklmkLDTfkx
# DATA 04124lE6plH4Yyl0nvzvvoIiRhbwCjouwQbgDyW2JlJMoXZuFW/t4odBNNqRBykhgV/BNTw5iUrYT8DbiHcmt35+r/g/hsVflIut
# DATA j0u3X/kPxY9evpV/If6bhJjK/QwJewPFv3PrndEBTvtYPQk/c2uXn1ED8R639FxidnUi5BauLDtU86cf46QuxbTm/cjDhl71z/o4
# DATA cLhe9LRDtm4qE0kVA9ibky56A/RHJd79sKPeiarzMfZX7+zu5vI0pZhOw1EHVZEfL3g4PWCyU13dpWrn+RvljprqKoxpNFGx09f3
# DATA dDx/Xv5IftA3Ys+33MSHEm+906ViuaUej0YH8SQZDdXecPs+ms714n2697PPd+XKG6MDORJkJ3W+EoTFHtWAjz6r1z6nm00sdnWl
# DATA sbLGevlc9li/7KrGc55MwmloOeDCXzFZl04jHtk5kL1isRj5/gKO3nIkb5Gdh6clGL4wmb/wtFyeu7R3S+1ZkWvZ+5Yn66ejdDbG
# DATA cEWzCyuaKlH4j097fkwpk56Cdwzu0GsKnr87n5jlrfXjj6xm+9GP6EmcWj0tZjrD7epDz1kx4ywv0fAYjbrqAKppr7PhDgoZt5Ro
# DATA skHdG5/zQ9ljHYKyh59GyVeC+gbN9w0rGsua8F9hbQmODW+oOF4/TjpPcLoG/1DlowcnRzx9Ksh8ucP1EScZUHDolAWmR6Z/SQWJ
# DATA HVjU9ypaHmwZzGmZ3qcWie4I/QwuKT3zhw+aJUMxXUz7IfZfSXM1vd8eRXYU8UVxZCnTpfQ4gu0STo5+zMKCyeSIhe3ip3u36MWj
# DATA sDPDgXIzkqPzpqlqV9+cZSCV2sfKiuFe1dyy6932btk1zTyifeYJupMkLYEQtqPDKeDKTz7+4OFP3n/3P3m/lG/3H75x77H+8sb/
# DATA cP/dgldOgPQwYXLq6Odel0PLXkHd06FEnppbFA7ztVGuqYES7bD0CRXcjqoyL3PTzF4ytRPOGa14anuWlViiAtv5ee42/Hery7UE
# DATA 3aU8hU9Fce/io8n1UpbrezjsBeuyhL9qNCD1o6eFxaCLRVUlOHTdX72Cp803fpsxp+XlNM0udifJeO8eLK5l4aZ6iYbs071RQu85
# DATA LGLmGwMkk0ooVHJFlNwt7tFMQe4uDRCxpCqCJ7XNq0PRrQbfYaboAR8/44sysPPBflSAs2A6m0QfyxbKvceTmTp4rT+K9blXLRdk
# DATA 3ZSv7+YL0moxqlC1EQU/1Xgnf/tmw5UOc64HXNlCN+sm2RLzYvaJTe1eUuwLZdHP10er+rFRJpkeTqdhp2/H9aP/n723X27juvJF
# DATA 528+RdvxmQYkAPyULEOBPbTExBzLEi9J2clQDAokmiRiEEDQgCQOjSk7nkxyblzJzVTq1q2pmpmTOvcBZMWKFcd2XkF6hfskd33t
# DATA 790AqMSZufeMZyKiu3fv3h9rr73W2mv9Vjhrsf/mHfPlqYMukXmugD3/eN9rny9XrrBkQDI0yp29UUmuRE6uX2BsLSWTGxUML8EB
# DATA mI/op0fo8tH12AM0Ww9s2IwpUzQ85fmBbewwc6cn4WFqWG/f3Hj39t1bt2bOHLwJWlLsTTNfV9R0fQcBHMqiAeBOVBIyJqUIObfS
# DATA sGvrw2Oy6m/RE5k6LoaxfM2WPAcdoCpCN/RJ+V5YhFH0Donw0TegGMpi8iL9wVdzaYTDsCluo2SUGSxXk/ZUEr4iBUOk2YeYhjPZ
# DATA oD8IxKor+pbs+Is330xI7cwpNaiwWttgXUvu4KbdSih1T4LeSz20Uh4msD+1BiDUeILIDhn3N1ALS2/30Y/bUOShtqEf0P2jzvA0
# DATA a6c4R0BozSaKA02Q3xpJ2mzijDWbKTeap+8/qSlxiFHsp9k3Yfabz/63CgLh1WXP/odWwf+y//0l/vvWS4vjfLh40OktguiQDM5G
# DATA J/3e6sLLL79MwB2crxYPX/hgDM8Y8MQXjyv6g0wlvVUOXNtKjEpI2+p2gS1MsQriMcXVNXWFPk3q90krR9uguuwgPtjQMgK+uD2R
# DATA TxD15cl41OnqK9Ih9FXeLbZCwnhog2RraNsjffvk6GTIyfD0DVhvjvGSWj8edqHxzERVF+Ae6YHAY+gcJWFFfszDzrun2Uhlh4Dx
# DATA Xrd5HUrXoP4kB2c0RXpiSGjHE5Vh9sNMjgJxbFgBzWne1HfvDo6HrXb2LgIfqA+HbdFbFAwT71zoUFYCNSk3liPmtJGOqGLyKsH4
# DATA 4JSq93jztww3pPBQCct4Q0ooOoim5FCVllV9rGQMyGwqFgB0+GmwJsPfGGFgzEjpUlS10nT5Ua2TN/OzU/SXKVlyJXUzffavz54k
# DATA zz5/9ujZH589ff7R858/ewy/nzz7Mnn+j/Dj98/+kDz/6bMnzz+Ee58nzz969vTZl1Dk62d/gOL44KNnXzz/+Pkv4BG9/Qe8rCeo
# DATA R6Bkzy2Q7VGaw3GPtVMU6kt8kYsMSPpss29LfnR02lD2kqMim0gGogePc3t8OsjVs6yH55zNVn7Y6bB8gi5nuNc2VpSyxjaZdoWU
# DATA Y0J3EoX39H1kHwOt5daMmguiBbS+4fQoIj94KiZ+BFRLbJY74Xg0/wA1yAZpj0WqJ9Z0eAIUUBIlFJvZ65fKTBblYj0VRzH6+Kg7
# DATA RiSa4DPopux/xZTq4/ECJSJToFU8z7bNB8rQgL4EwgVoaG5PtMrfPGpbGr0znqLWb9+01fqbm9sbN3bvbH/fbXKgZjv9sL/mvheV
# DATA weVdShMfeTd4hzuLK69GBJzToJSDuRv3aA3SQ1ngfLYsBiptFkfrlCCyoQlqtcDgXXqjboxn+85Vdf98qXJ1eWI9L79xr1a+LDf2
# DATA z1cqV1dRD7I/bbGF//nsC1j+v4NF/mNkEJ/Biv8SWMBXybNPiRM8+yOwhK/h4ddQELnBowrcgzsfwr1HybOnWOJj+P1Um7GJFbKh
# DATA sItwKCU1CLBRaY/IJm4favWiycwaSlHpPNulVLyXosdoXl9cRN4j46orwKW+2Bp0FuFb6X58nJeuLAXD8H88+wxZH3C5R8j8gCFy
# DATA 96CnMCbEMqH/T/EZMsSf0WB8ieMFl8++evYVsMQn2tYNairZgR1raSV17NnLybcbYoOm4mW8Xpk1P9iapzg7T/HD+P3H2MxH8zbf
# DATA sHjeC57/8vmPka3ryRMbgWXBJusLW7CpobZ9b0QYPfQ3UM6hn/xAiMA58dFz6K0ep8q9a/V9uzo1WmeswNu22thUvvBE/t5S7RXW
# DATA j78k936wuH+5XILFuGjWXq35D1W4e6m8+EYqxt7APM4VohtfD0GdjsmYDKN7ntZQsa/V0gl7AJtH9Mreyr6iJBi18oyu+/2tO0ub
# DATA iYciP6qGdhJ6Dxfz8189+7JiOIBa7bTyH0HhR1gRFAPO8Owx8gDhD1C5Gus/PP8EKOxrJE+kXLj+pTWqDGQYW8nc1+V9XMmq3/YQ
# DATA 4pudnhDq9EGYsRZoQP4ASwumPKFOfS7CDrT4+Scg5dgtFkOUHDQgsqHN7fhpjM1xty7G6S609PW0Tu+udAW5LpsAZ3BiKo1XdJ4F
# DATA RXAxEmHKDOBbmsEiLQNZ4n06/oBi9LfRCDn0kXoohfNwU/oNd+P5x5FZ++r5xzAmRMa4LX1GtPUJr9v4/kW703XnGZAxDNgTHkis
# DATA OiDZ558kXAJvakqQ6aZmx2YbtNTSqP9+1nPnt/gAG9jFvdr0a+AKdpW+SM8t/xg5O/RsfWuzahbjHAQhPSql61tbza0727uN1aXl
# DATA pXu97Y13bq+/t/7uRnNr/fbGrebd7VsNSWND0vGD1v2svoq4D73UWYWpeRMa09y98/bGbTqsoE6wKL55e3dj+/b6rebfvrfb3Nm4
# DATA sb2xS0VE/61R0eZJ9rC0itK7W/+93u723Z3d5tb2ne99v7F8r/fO+vbfvbl+u3lr47vrN77fvLV5++3mxu31N29t3GwQ1iwd1PBs
# DATA oebqS2GxGSJbvViQUb8RaFsloNHmjSZDkSrg6uqVK6tXgin6d+adhtkwaT7/OVMYUDDUhQ/5fXdSzAdU69khmMx58/RCJMI9TUwo
# DATA LK5MkQaBonBDhCajkPAFEM5X0O4nyHO+fP5LEQblySNla4kIftJe64ivZE7o666ocT4JD8t14WkuAjQbe/uOfI5H3/FjbzrCPtTw
# DATA dNMOsk3z9uCtfQKzo/cKWb5ya23KYVvJOlsbZNkwBx3nfjYcdkCnT1NjC2EUSTJ9qJPbPnoWdw45sIDwK7TPrOKhyUGGDsRsBSEh
# DATA Bc3BDX/U0Ok1HLnb/J138BRNC6RcAe7I8E7qajzSbrKu6YuXwrLBzvU5MVnYl4BygOc8YZL/1bNfE2fFW8hrkRV/hqYIWAoggGCl
# DATA VVX6+S8cVu1sxzQJ3Aa6K+OXh+MgPd7JRniEnkcGI2daEkqUxaQqDPflhITGr0iu+T02DqUHb1P5SjqEf+Ba/ABQzMR1BAse5AvY
# DATA 4PAlqA53KxywJ2ZK4uMubh3FbZtn5GUr+ALa8gveN6QRQbd4B/YnQERx1YgyUs5yoKj10OLVQdRdXRD4WKDEa6JuaItiKc439tKb
# DATA 67vrb67vbOBulO6Xa+pd+1Cm9HZ2Rja7ShJYH73v6dNVmXH1KLrRwlwhmf6BZg5ZNzHDJyyAoIyGN40szRMKkiWwzs8Tp+FGtpJ2
# DATA qJ9aXdaKB2mRFoNEXoLzTzzFWaZ4R/td0Yx4q4BuSxV8BwNxMns1bLM7CZTr5DQgaJ3zvBr4zMkcSqvDZjxpy4q/dRu6Zy1f7Asb
# DATA lECappN97FXJKj//mi3XOozkGRyw0vAWrpjCLtHhYbdD8D8w+vRTTQ0HYOEdarBqPbdsnV9SG1PZM2PSa2zGnMQ+hoebaIor+cNG
# DATA Pl1pudZlFRv1P9Ued9OScwhuNztcWO2jNAGqKqs7cJ86k25urXMFqIh+t9s/aHU3t+5fVTe9VkPnNA3D62rERLrXt1WTwoEXCkeo
# DATA cgnoFSMjJiUol2k4FHnZhmVSYLBIbdwDobt0SVXEZwPo44VbmqwfMhhTcZt3SU1kSCg2BplVHN+siEl+xIYx0BO+IKP50+j2QA94
# DATA F7iu5KjHxGI/IfXO5hAJ2yeeWFY1a0Nwlr0akdgmISPw4js0NhCG4lcovxbtDgXczdoHVLNsTivNfmFG6zYWynEBPWxPUBe0Nq5a
# DATA 8uzXvPM+pqb/jB78Xvr6uczq72kmSH+5gRqG7tftjd337my/7clLsSFW6Tr60l+5zsm5siTFy+g7y4LjIYvQTXvH8wR7EYpz2q6C
# DATA LxmZJTwwwYiscvAGC+iFL5F/bH0h8Bo6nzjcW1sFI6J26NVKpZn1hXxA5v6fE9LDWT19og9ybddPx2SjtSiSpD4knfdp8vbG9xvv
# DATA rt+6u6HsJHDD89QhTUDnv7aVArZXYgw95ddFxSDqbAQ1TOlGtOVf0SHbZyRsfc1WiY9IUbeUK7HNsjUHFa/fp3MoJeTqqnrD7M5x
# DATA G3P1FdPSqQPsqanw838XtY+spTy01nzRXa8D8PZPtOKtPOqhZfbBqYqpMAeqC1P9oh3vbVG+Xdd2S5NFIReH8XNicT9VNqKAjzE/
# DATA xj59zV2HTv0yotWaZYsnZc38pLVy5ardm3bnGKMZG8pDoCZFysbL1joXppOwdHgQPwfERXZ4Mu69j4uMxOhu6/Sg3aqrEz3KxWDF
# DATA HZQryUHq29O5RTWOUS5RfU6/5PlJ9pB/6bMajkRtYkdgSzWeu6K89/uj0KtXTs26nKyEWd6A5Vay2aJTM/YEz4Npjx7gkTW+AJe4
# DATA gw3MSeLOW+swcjt339kxXBetjAPnlHuOCBG2oHHNZdMYauZcBhAiGnNITqcnROiPeY0yQcFC0Js1H8VidxftfmA0BPsQO+RTvpwm
# DATA SXqZW3iZHP69Vqo5uU9oBE2eGjPuFd5FenjYnXJ03OxpIgdxJUhp/WLYf0CiYNB224uhzGYTcoS2pe7CoxKYh1b1iHxfy0lS8man
# DATA jO57/QfFByXqGIDEeGx2VKIpnDnFpL62ZBjaLsRs/PwnuIN8DFzrS4vdUlLGBo3gYuwcgk6BY6SoHghZw92AWSCBq3OOaF/+xW+l
# DATA SGjcSjT0T6PCIvOK1TsaRhKwVd8UVxDQK9jvjbd4jeOwa+h2IV7Co8y/qVy9c31HZBunoJZWNMmS2Ymp1pY6uB3UxFQZwMjlQx2y
# DATA dp1KyPkATVr+ir7be7+H0foa9lXeSL3gIun3txs+iVnkRaZ2NRnuDOAtNQO8l/tGExo0tdPx+grHsRwfHuqZxOjjK6QbWl0p7v5t
# DATA gjvBR9IAHofUnW61P6QqOXwVc0cMSx1mmB3i3ojWQPE0VNGeml5CmEv3y+V4lVZ3PQopG30t+iZtBcpQgC3Ys0NGZNiQzo460LIh
# DATA ufBK1fsc/YlfJbav3DVM8Jw0SfogzXJmQr9TRJVT3rVYYq9zxCKBNRDzvOmPBto49iSLSMoHcZSWhpQQ/sgeJx3h3nN56kPWTvcd
# DATA 7qpeYDpC4iBT0Haf8wf6MoTbbYrjJRKoDuUFj3bnW1D/t2yowpL/ETjXb0EoBlX5+T8ZLsamSmDmpCuDdAbqKIqmAR8nHqg5JIvO
# DATA roo1cHZB9whEuD1tlG4Qmc3SWwd5v4v51KwBkjd1vYt4Y2GuTQIk8n73PmUKypvDrNsade5nzVHfjpNCQcApS0eqYaiVI9JXtbQy
# DATA RZ7/uQjExgGQhfjHeMJKI0uGDDy9J2X82W9x32Gt5RGN92PrGFF1Vi0aYlbhdji7wbR1/RLqBm2ddPyPkJ0WN9gV092xWhAK6GXj
# DATA 0bCFQBJMCcoiAXKtxpJBFCEcf3M2g2iCxz0M8eU8St3WWTbME8zkmrSORohj3u9RAlnyE70uYC0chM5oK/pD+qQm5mBj+JvaMdV7
# DATA tbPWadfeSs0Dvs9hIdXC9wqfw+P9kIgNss5iou3q/kIonOKI72nUvipfc9elNRFGDbQoi2yJNEMzag88BGX2KRQEGuqFbwN/uubG
# DATA b1O/jD6KC+48VehJaT05nxhLiDpzuLMz7cjBbQV5p/ojK48LJdtHJNE+pdWJUq12c1c2P5I2cJn8RBxFvkQzw2N9yCMHFI8L+C2f
# DATA tLH6/hnZ3NhsSbz4iWOIcD1hzGTFzkUFtEitvECPFKksrqJYmyeXm7ZzLjiag+xvsS2cGpl8KxFUW8ZlEqChTq9Kzq56eAXbC/T5
# DATA +wyi1O+2NWoTkdOCv6fOcsKOKiko1JPZ4R/RoPz8x6oB1UC35Oh7JU+or4oLtVm/MqJUSA1eRNzcS/WY43ma4ZzSK/6aUwplTZQN
# DATA zcdcrwiDOqDlEfKPWF2dfzScbad4LJSpweKlSibyWmA+rb3oC9kPS0542xabjJHQMa6FklZ9juhERcZa3CZ/E4KxcMS8YmPpDEeN
# DATA wiHTXsoKiVqvLffLfidU+ag0Yz+Mq72qBGkq/CV+4o/XRZTgsJNzaL7uXOqWk3WD8i/B3kA43llJBWlYgZxdgzUgR0jafKzmDk3/
# DATA qA7Zp03ntIMdiTBXSZoIpqDMOxMaFCxWYJP6NfT4Uzr64EOjR8pNNQnFp8ehNUolBHWJVy/uOZQAivrkU1pFLhjAX6gJ2KvDvBsl
# DATA HfdxnHhMGRoptbTDJkeNKVum+5YarBrMwZIq1odeyRhom2G0x6e2TcgeSWKtVtPcw3hVcBbrnL/F4vODAIctGLkTEDVNPXYjh53T
# DATA FvlQFwtYVvOkuKchqkrkJHE6/b7AqCO2YauXjMU4o7ZbYrqul4Bi6HabOXePP91ufBQvRr5nd644YgrJzo1ckj9G93rJkZHjtud7
# DATA VvSQtUI0AMAq+d+5H2LbtPm+soLfvnNzo7mzu767oeNhNjd2aMUKEyV4INxhpTGmX2RkL2KuM6aH8za5qYBTYyUOOJ86DiV6cM6n
# DATA 9RmVf3xpxYlJuMxpJ0ewajcqjE19efyAUd7XConHNyRWCQfSO4+RVilQGB2NZ5+DhEPHZv1o5xs0An+dLPVfffVVoxHrUbYDxLcz
# DATA RpEQ5ODsfqc/zpPNd9a/u1FJxjknRkB/wAeZlS66NxLbHyyWAaJhWjUy0l3yo3F/1Ep+CCSBGztN5AOKCx9mMLTjjKLPO4RahNm7
# DATA 2qLFUljGeGDCzSUYkVlAxVt55E64765RpZ+5JW3roDuYpEnPrwGqjZTegsmUlhVNEJWrBDqb9qHttnpNBpZEu3JTpPkSd63Co4wx
# DATA /4cnHUoDb7lyCuaIMIR2A0laGQ7kwjJRNrlKemCbFVh7MLkmlAeVDnmFZYhUYLGaBx3EaaM5fdAato09Ac9+i03CbFanYBPpzrRy
# DATA geDxz+SCYRt8/sCnoxwp9kgd8iYkpT0B5fNj9ozxrETkJ2LM478o8Cn0TnxlsBUSlgMhF0OKAz7MyZ6RCecfICzWB/deiUDD2d7z
# DATA jnMJmxaxXU+ffc6n2GiEAomaDpI+jgyFKCyoeFMESaxr9zkwmfK966mSm4W9l+du/2Ne6pdLb9Tv1fhn+Xy5wsF+/PY8nVbun+yM
# DATA 9BEdX8S7ysdMYf8UbTVNR11yC/oavCH+hu4WEQ6K/94Ljo5fTXneA0U+5rFHynX6jUjfgl1CTmt8gC8eMwnwXJB2S+jRAHr8oESg
# DATA YI5beg22JIyD2lvaTy4la+W9+ponpmHFwajgmuAnU/v3G/GKQDX7EZGwTLfEG+meod3oM7YmScfR92PaCeR1ttsjp/id5hhAUj/h
# DATA xeR4IX8mhv2nHJDOFl9FWQYLOneXj/1ECsMW2PRecMkw8o7KsuMXlfvr9huV4AvmNMmnU6uQ5bNCuQfsFgonc+oUbCJ45rp29s78
# DATA r4iz5JQVYIKC3TN3hN8z/hDaVdNphvd9OviDoXEKac3Vf9VfuP7ImUG5QCfttgZT4Vflo2PyhFqTMf+35F3tdoTDoO7pEbAKhV2y
# DATA /JADKo196QJ+KY53A8dq/xPZED/i2EyPPwUHOE90PKHPuTi3AraXEnQ4yw/v7LB4hVDF7uJxHvLZt0hi7LQGMhEX1AIaeXcbS2qn
# DATA p0bLXy32M10p3NetLBjlYDz/DcaHh0B7v/6BAgs/DSI5viaW9DH9++Nnj0XGuehYDgbkVbHHyU7EN73RMC0nx73gzFsowolkR/rj
# DATA Cg35ybUmbIviCqlN3gnG5n9Alz6l4MpHz3/x/L8L81bjo0Iaola3P3JcC1QgUgO6Tv+YKPZjqOlJKEZ9oWNeBOClURA1Ji72W1sS
# DATA MGiBy4qgsLqi7M9cFZmd15Zeu6pG5fCE6Ya+w/51fO52j5DV7pHXCsGp7oej8s9OjwuIImrNfko7Hzkj0g2rD0V2e3GxmGKc17bv
# DATA QiVKvCOduLqo68Z+FJaAjZFkuV+xOZ+4pM2wWf6rFaXri9hqXL4SOvswsGMGrEuZMrVtS2UGkL7zfaf71LBKoB3l2QY6+W4RmmS5
# DATA rE//ST5DUQydpmsIevR+dpaX9i5JPfKJffuVWvZwhKbg+c6XlS+fbX73Ti+0Io211wN3s7kP1+fYOELTcTzQTrdU2b3P+WiE3FD5
# DATA 9A89wtiYX4/4ugWN1x7KiuVjqncaCOf8Oa0BH0jN2KhUTRx24yvZSKH8qxzbW7Srketfa9YFl+ZXFUopY1C7o6r8lVlOp+JstJzi
# DATA gc89Nm73c4E/X+TkhyZUg+0WnvESVkt0kqe4wOjG0izZp762g4vxjOHOOjNprDm2p1ac8t3Vxx8tf7MrwawAkKEwqMX4gBeNl+Nx
# DATA 9k2tC+Af4oqJ2HO1dpYN8IcYqixPQSNQ4c6eVhSXl2hxtA6/1AhuFrniFPgH/FI5yX9Fx2q4uRMyRYKxUjBmv0VnHAoXNSHizz9W
# DATA W7uNkWAJgxEnmLjUphZ/Q43Knlng+9R3A1oRX1pSPAiKcQNQbFHlS30sUbTbO+J2Ea1kR0cZGQih8SVlOZzFrubpka54Wp+K7T14
# DATA 8XvVH5LztA9r4ewb3eJRUXcJtBrnVjePO8j3nTjrMASJCwUxSE692NdSJHrfZehS3EMEcIaTi3DrOn1zalOTucBDzYxDaVObgKuY
# DATA ijCNB5s2GqSiFDLvC6gdZCL5kiNSkNhMtJNEqknITQzUw4IRDtedYlgufUV9qYYZ0H8HBVAkXm9GJXuGiiiVyfgbmoy9pf3aUKMV
# DATA 0Z3qssYvqqsy9nRY3yI0JLgaHQ8ZSFz9/pHAobc7dBvmFJMBICY4yCgPyVGu1W7THRDIsqPO+2n0dPLZvxeuXFzsPwPqR8H0pxSr
# DATA BfPzBUeBKgtVwivoKS4UWiIUgIblCEzrQ/Kg/IWtM31sTYzMw54MIEZy0S+/QG3QH5TSg3Gni4k06BDBOvPZPenkwkIQJwSPEPoE
# DATA V4cuTpQcQLt44OPhoN/lI27cMZWsYNU3xHyoWQ/pg4GJ5QwK8wr0oEUIwdnF4B2osEeJD3T8GMIVw4ZYC3toQ/xjP88vXYoFPPrS
# DATA l0lAgXuopS7VRXnToIQp2vfTV15RscmaRO1dJsZ17f1DWzuwUdaxlN3EsGLS5PdjbZZUIFCWYa7sesTJlF9z42bJMM47hWUOZ7FA
# DATA tS723oIbUG/JyWGjw1B5xbkKt94oYygeqClzGe4RTuH/ZDuEnrvCMddHjkPijqrk5u2d3fXbNzaau9/f2sBpRW4GK4QYGeP09hls
# DATA //Aka4+72TCd+FZD/q900O93Z5CecGGWhJ3xVPy50UiKqtA8qFzQAGvkYTzENopfgitrEfIq5G8pwi87m62ME9oR/ozbrhZyTGzt
# DATA Iz7A+5xw6p6AWPpUwoMd76npmy/D2tKyuJyk18OzkdDq6gSP8jGZdqZ9XHyMqv3X9Wmw66IV8oO6lfmGZMoId/FouKu3bIeIjf3M
# DATA ki/xDcdahjfmNpXNFjy/jgmeT+KYNHTM/IXE6M8Qrqew7lnsfwYjZ1XssNtiXcz54lTWACOq37MZOuWJlQexNfQSAeHExZbpY/TY
# DATA 0VgUmKEVRRGezZuj3d/i3ESAK64rAv9StGI6HPxKST148sfAfBekeI/qz91hrCfEb2Kb/8QNpHCVY9JybSxTHT+FjK6hHDjC470G
# DATA W8MriW0bbeyRMs+mv/K+fmhMiA27gJV5KiJ3Wz7IBG+H6OrBwaP95i4WuwulRDYoLLjFjJ6RToy9s6Auf8kXvLGlpXtP7zStn3n8
# DATA TlG/1yZV/XttUl3TF6vw4NprrYN95476vcx+cvpjcTbDqB5TYT7DwIhHycX2hyfE/h+xY8RPEQ9FuQIYPPVPggiJvYIJQEHYdMsO
# DATA nTjXnhL1ZBmjd7T5v+77jZIswZ6bYnESGnQzveiATnSC0r/hZbaskWHKmLI4QxQ6eNWVnUVF+8Id7hU2S1YtlpKfFXev3jGeV9Gl
# DATA MFG+WDOt+GQJV1C6GhKFLoOgjsKTEAuIlxTNmC++7bbJ6I/XJrv84+rk78RB/56KbaZmoZLrAYDrZDyhPTsSzqrCsvyAaT/qKx7s
# DATA VXAX3+X41+DzJqY1gFU2Dfcgkdwt3QE7+hp3FG3PIEew2EFOHfYD0J0/pe1BbR+0rsT+ajCpq1U7wCeEEiqcYdN89JWxcyvlEYO0
# DATA O/BBAGFucD7uS5qRmMMgOhIaksQrz9uJgEkoglM/y33ItTk98QojZf6Izjt4yla45cat2OGRIzZyVjhQySrJXdkveiXwlXYPG/SI
# DATA HAYAlWLE9r7iGrMLH0YAWOcZoK85gIacukRY+sK2bE85trad1PcuccMM1wWZ4ZLprHBdOlcKwy8tv/Ug+khnXy0+SDDxEyEGEK4I
# DATA qWJGAI6LDaT8GbyTEfZ0EBdJOebns38cVLUH/1byBjzmfXjKBIi/2GMsbpiEE4RIEPU6oPu0MypaknL80XRBhqav4hddEvPEWlAd
# DATA XpSFOnCOBK4FBFSfO242Tjp8Uh1Ea4ZBHtwo66SfbpiTfr6cnzXNOt5/rLkXQ80VUoeDqmPc0mmgXIf02Wfohf7jdgae0HXclDDE
# DATA 5bEoHW2uYl6Z2Bz5h8Q+oVIb05vcwjnytK9sr6etHkjg7QTNHlbeOHHa54+g6yImM8e/yo3cdg2PSe5zegxeCJlcUY1cgQCBydsv
# DATA 4sRmCdp86yIY5n/BlSsWdwVYJkK3exZrNihFnQVnrRYTZdfzx+Rlyxhq7Gk8hWVOHzVeVVo/wQpCZzxLMIlJ70EObtvlzncz87Zk
# DATA x9l23xF8VS0X8E5HoGRysBdcCFTifAvebDqJNSJ2xszT5tiI8LX9b+iAIwKYD3yH1tIkxvmUA4DChM+w+qyJgVxNZk8qkKskwS7I
# DATA rC4Ueu8ijfEfB2asZ+DD8Rt6Qajvufgpshj8qD2Wubk1HIAv1ZgY0yKIpHDJc5lZEqwqZeTufQOepGT1+YM2g2g6HUJHoxKJ2fQB
# DATA qHyEINP1WShBFujAN9ngIMh0DtYZIBKBRuVKJi4fDTod6e7U5amm1XY93i8SrkJCnC909H/VsNFimuGwUTFut4geuhmeFPcf9DBl
# DATA Y681yE/6o/Dw28Z8Tu/3u+NTtd0Yd6rR2QBNTOlBp9em4zJudN3ON4gH/TxP9cTtmghtLxS6zvzWvIoS4QvZ4hLX07bush/tgEvl
# DATA iCbrHonaFjn+MXHZRjQM3lMT/SB17t48jMas5LLFpTWa6J9qKfcbEsMV5KuytWUpTFK+Uttgc8xZQFUQlPKlHGbdrJVnkrO6vjDT
# DATA 8dIDl309WVsKLI1at+4B4Q47h9ohFNZw/37GeSSBsNlwL03w3UCnZ555bWIi1+hSR6/JN8vFrVLxZhxhpmPL5EUnusy1feFrl5PS
# DATA UqWcXEpKa0lVFD+4Xw4Gms5SSnZw5cwYTj9sM+hCKp4uFdMZ7Zii/GQCT6MF11XJwXYetY4JkVTqqA0tcOd66gm3CkMZPZo4mRW8
# DATA Xg+BlKWyoKmGGmbP40IhYmpaotNnqesy1FWGKqql+8Ht8hv04I1667R9de2D1vD06hrcpH3i2ANlMqOjkEc1SL6xF1UsrNXgoT//
# DATA 4wEDEZdM5W42XHPfTv1XSo9PDoe1Tt/kkVpkry59FdKabBtNAVA33pxanNKfNh0llIqGT7AxHwkDiUuToZsdurAteD4z58bjTPug
# DATA 0Y/qYNh/eOZdVlmpH9oOapZ7W+jqZjzc2OltElCjQROb26sGHSwoGnU+R4y4A47l2e5gylDdUdcNOvh2EVun+XcE/WOoEDwpNpKS
# DATA mMuV3VyRkZai8BH9dY/F7GKRNsQaVom2NlrS+xTuUyDROK102jaxF42tUnOPMUMH/mAdlDO7yCDKMmnl6KDn74C5D2nAkpKJnZZr
# DATA 2Z4soIO8USo7SaebFhxtuNO69dqZOpomn3fxe/r7aqs26B9a4rYaIEgiRuy1PhKgjFwklHu6A7w2IuiW6HE2hlzdksgzewjjkA2y
# DATA JQzfF3AM49f/sGroVUbJz1hlLVGuIvAKd1CFcS1yufAcyqYw3w/Q77sS1+269AGYpToFAxN7UZdKtWBiuPmg0+vheXSUpIS1m2F1
# DATA GLts8HPsXAWdlDivvRh+g2rZ/jy91U/mi4u159iPhYeChfHw+JoCO7afFEIrl4pje233EHW3rLZA6QaoK4wZHlTstLoze0fPTegD
# DATA 993e4iehFY++XI84rM9FMIVfLUeo6OKUNH3JcPv8KKs5KeeIfdmYXzsZEy2LZhs9wbuRjHiSFdB3tTUetPwiF74V98sVacmWIqCv
# DATA NXZHqCk7Tu7Egce9jtTpbdl3D43UZ8pGQpoSRRkqQtyjjngCM29KfcI8Fyqou6OyyaQBe7lIWHVp+iQUSueIr5iLXGMNcAb2QnTp
# DATA tYVa36VlbM9Bf3hMiUoMfdVYC3NBXaaTuq67E1HU1cNy6PbuL5ELLQ8O+awYtLITIKBeRdzklVKOzM8ZmFLYjUoghYTCVOqgo3BG
# DATA HAFBeUIulY9A7mMjhCsglsJOVQLJJhTW3O+53gkUs/8FfZFkqaKoVx4hjy60p8Esi4r8DXC6VA2+z6u6/7r0JQySGrY6MCN3+bPv
# DATA 8lcJS1lcX108GdtHW2Wzx6xt/50djetxV9dH9B4PAbxYEeckOlxST5lSPHcDBWFsHwBrLyP/jEUjMOnhqpiDmphJauppTOxwZPHP
# DATA fjSCk2Xe1bZgZKp2laqJpiQInScO3vXF4H0LMeVbKmwybjWNohaIBzzDFnwDqASp58BxIfQFblyA5RH1s9B4Qd1uyXPvCbwcZsLq
# DATA o3tOEMP6/BcYyaaSyRuMWX5ioTCZAx8htiI0Bc+xpH4hTFL7KJ2Su3yTfpqEwogwDQzqrSLlOKkdHxeMc9ivDs6SrDXsdkjGEl6c
# DATA 8x6dtdpWdX1CexyADt8aCYJjByrvnGbw1ilKx/lJq91/4OLN1kKYBddvdPE/0mt0cYbPqG7zf0qX0TloTndAnEbNJHg+o4sxj1EX
# DATA ltSGJhEXUnc11FSAsFtXPQK768IbxNy06gF0g1Er7IUkPsn9HuhgXT/DQ4w0HGuBetFtj6mvuEU8/WH9CTNgQvHGjdqDVGKnFSvX
# DATA gYpL0UwZ41EkIPd32k/QCqr+2snV9ku+dzGq0P17YaQXYeiRg25XYIgkhrJ8F6cAPKgN0XWKDe7iHhIiCdlF7dumsKkgVutfEjhC
# DATA tnfcBBUDLAYQcy0D3BXXDSmK6sSk87WFiVMMnzIFCMKNAHzidsCX/epReAhHvIt6QhCHnlrCwxOxFHajwYWfiiV68z8WLeN9rmRW
# DATA WpFR2oKt4JpisrJpq5/4OYbRpD2jLtHKUxhNL5Q/ZEruEM+jXDnxTWFp1wn8i/PGwf73Odz9vYqf+5plMA9Ik24ZpFwn6YfvMdxr
# DATA Zw8rWhLM6GiwpRGqZ8LmxLLhvJ5cu4Q5cOifKY7hBjaKXL6fPv+ZygH7KfcVbrjpa8kFBw9vIig5KndG3W1lJVHpKOpJmDJDMtTh
# DATA IGDJUz5RWepfXVqaFHbcQ+2ANimTKKF4e0Nig3pXEvamaAQO+OWIH3E0p0ZFpacqTjVhR7zQlGv7BtRkO00oMp3tmnIkridS4WSa
# DATA K4UtiTbVvmQA6XhfsjKBEn46iLsNJ1XGTJ6nHLhixxrkRWmdBNQNU7AOKeoxRz48L9Xxc/KLScGJFivwpjSy/IZmyaCdoTSfJ8hr
# DATA Ekzvdaa0UkYjbw3R2Eg5UxnNnSq16sLRryUblEAMhQV4LSfQd/IE67YF0nqAgB30EZEoyKN7VIvDrIfy1izvdnstxOVQQdD+s2hc
# DATA vrbly6oK8b8clAih/uf3z9ey1J/NPynu9W+FGEv6rw36A9TmpE13El/ZKyxerbvuLEaARjGlh/dGHoiQJbbYMAVk0WAYA7dbbNJq
# DATA d3LSfksWtr1l29QMRTDtlbSLxGyj2evzgvjxghXTFTlDEHly9hGCNvl7bqAXOnnQPIk/KsYVKRNs8f8SZggniFPPC11CxWT8ySPf
# DATA gdT2wqBgV/yxSWxfJC//QltdqKlNXEsluZAdoD98n0GrXWPh/McnNakCLXwGwSlqEZSSjjlQN0BakC6mBb78Vtb7hEaOYZWeFib5
# DATA KpSYqlWzzRUgoOKNfX3MLTdELp1zXHgzaPKe6UNbVfwP49IqqcFYTAbWEPqZxon7OiZLvm0BUXPgStk39E1PVu4MMUHzOmCzTxLL
# DATA BDh7iCOmFMbViEPyzpfLWfpbAJehlqJ+bKPjxm1KyhAUdtauGlNOmLquB/K5DW2MSueHtJ5/bgXOSAIIzxpKtkmnxfyF5tsb348s
# DATA g/8Z//ATNjVjblv+JKiRdj2OZeCcoIJOWwILYItBFtcO5EChTPZPZh5aV2zFgwnw3JQF89ZxBagn2unOKIPslsy/99LNNghhbsWO
# DATA /l2HJcN17JPUPxq2LKSAvf3JlOzXdXePR82+s9UfctjNAH4YACZyf9+6s00Q0SvwX+r6uVIFshNCE3o5rLNT7SwV3xLFkdVxkaq4
# DATA 4AaMMJKm2hMxClBii5t/0v4poOwX2gUtfxNBRyn2N/GQ2MN4qbkgDQvB04UZpZ7SweKw9mGMQV3FvGFELUbvQ7w8Lx3ON5Ll2QNX
# DATA d5lfOQ7yRf4Yrh/GpBiYbSocWynGThneKyA3vB2Iy6UpDqDlFwXe8nhxBMQwbF3sjWmohoG70osiVUZx0L4hnMr/KP/fF4Ud1Zla
# DATA XAE3zLnN9tgv0MNAHxP+6tmvK4lgrEXNng680zcAHSi+y7TQXaetIvw9o3L1tWdlwfoqUe1z4vVZLuDadb3qlDe3rTctXRXe1/yu
# DATA sE0EAeiyx+lYf27ZhQJSUWI8Y/KZptRfYDHOBDS9wPKPb/4M8z2V0o3fyhRZ1TFEDPsjEITYbxEWWV1VsQcXHLAMP/jI1ZLMSMGQ
# DATA B/LCpLjuPUsYIR6JyjgKK/JqscBSjtlvQjzryGKJgmPOjFzeo7PvmhUe00iR9aGTTAPtCKZPBSX3ox+0EZsitaM5S08EqWp8Bn9E
# DATA K3rETDbe6P0LdFCd3+HEqQ6xW4bMc8V4aej2qN1ZzbhIQlBxzHBFx7fy5gXH/vzSJbhVSS5d0jVMwpTqFWc5Ogha8HYJ2jrokp//
# DATA CWwhLHLgrybSmyuq5kZKVWXxbLiPK6uk7qjTzzx/wAnHGX0vrzF22Un2sLS6Ul7QSRFI7orh9XlvAIlv3dnZ/e72xk5za31n5707
# DATA 2zfJ8s8f8qInrMJ3dza2KYjC2i31w5tvuo/8WjxwwSNrn60vLqqL+rlqxuRvDPduH9SvrK2uLBbX/p3tO7d3mxu3bzZv3nlnfRPD
# DATA 99OT0WiQQ91IamZG0q312xu3TDH9xK9y5+6bza27b97avGEKOxLWeNjNS86smpnHpbV3rY5a1lvvbd6Elq2/eWsDWrfxnfW7t3Bq
# DATA QPwYZ2FH3tnY3d68Yca61T7tkJOJeoAzFp3ZlbVyUNt7G2++defO20IQzbc21m9StVG6EEs9LFSMXBRi1iK0u0SZ4ELpedAajbJh
# DATA jwLwfoADP8xqBE+d4covU9Rco3bpldQV6FTeSHm9Qq3A08jaOx4blebhK+MDU14S+zXrScBgVGVH3dZx3qAqpyS2pfovNwhgFWoI
# DATA 2dVlemQzB3xFmAEhQCAv4AGmiM+DTHnm8YXSluWRGwBJiZEU/KufKwmvX07vDe/1EPf15Qv5+xFgqTZ4XEf3HkkTJUZRs8NKdikb
# DATA kh2B2vEHnzGKSOec6QxaZ3iiDZ3DY4ga/sZTrTy7ulY7uLomp2xqWBQeFEcaOR7UkaxwUjfttO+XXfgcebb3vggM4qHVupENR1vZ
# DATA Ka6cHz4YbY0PgG+/LVD10BLrMV7CE7zykXTZHfZdnHf2gnUOHUrmQSXZPRvwz2BW7IH9DE1+4gBJ4MUq9+IjyizAJkGDLPcIoWQQ
# DATA MvYj8jT+8bOnZKxmuy1BOD2NJzwVyjx6WQs2jXOmt8m9nmlQIz0XRFeg6ZeBhnc2bn1nZ3dj/Vbzrd3drR16E6b0tbW11QWqav3G
# DATA O1Df+u5bcDddvN8aLnY7B4tak11sHZ5m1QfZwbDfH6ULt7+7eft7zdvr8M5b6zv0Dh1IDsmmntPhZ/NgDGq/nH5fWV65DtQN68ta
# DATA T6S+4TkO6G7tkhvhiiBqOInV7BD+DNM0XQAa2kuqO0mkdcNxb5Fqq+X9w/eT/et4ZsjwJ3gDOGLjlVdKsL8ni6hHLPay0eK413mo
# DATA F+lLfAR0lKT/LUcG8fIrr8iLLycfJLA1DZLqxo9gZOgre7V9fPrKK6n1IWr8aVKtzm6g2LoX4P+zh9lhsijuXCSWkY9kLT9JqHxS
# DATA PUZY0Oy0D4rF0dH1dAGGYt8eRZyZJqUVL/lANNoqNyx5zs/oo+ZMKXJw0MrhX48c8PawnxpIHETIYEQceTf4rNwPXa6Dr6rhl+sA
# DATA /aOkHgRZiaw36PAkzjM/JQcQ9Ph4hHp6zEca10N1aVlzUAWJJvWfvo/VkwvDUv/VK1cqCTXFTaV+mo1aCH0HPVbvsauD6h+sB9jQ
# DATA hqU+mn6B22UMPUyasXoZ3SIQt/glUDRJAcdCPAx2Ee05sbSyMm+nxaCAp2uPvP7DjRkjcHgCnyxR59Uh54NWZ8QkQKJYSUXBdk6z
# DATA /njUWFmShuF2aMdwOhm1CV0D5Ix3CO+IbWOwLbRbXVBRLaM0VaJdMHGDFTO1qoBt1RZEtPeNrHuEPsVdKkcfinHDgg/Girrnnlg6
# DATA CrwUKgBWw2/SHY3ZA7tW5wgVkGxKnkJCFIGS+SL6EhyeQAW1Aexu2rZvaglWEjZ1Kfm2U8bzUPp2I1leXV56dWXupWS7KoX7GFPW
# DATA TtWgh+k4X8qqgrYZqzXG90VM+FnrSARClXu8iv+9uQGbT3JjY3t38zubN9Z3N+hu7dIb9Bc0heBZWlGfJMlzx5k//EzQ4d+E3Qk6
# DATA I5Y665BQHWM9HCjrB+6DsBHUxKkpz7u1rY13mtjt5qgPSsM2/S5hI0CxKJdr7c5xlqshoFaTWIxvwn6OPg0C7tOUh7CrkfMAMnlr
# DATA OMtODTVBHSNROfmA63t3Y3vzO99vfu/K0mvA6mHIgMhvvAX6kPMmaCmd0/GplYEc3929tSNRRPjz/nJzRQJkWm2gOSRiZAY12LX6
# DATA I3T5LeH+IvyBucsJniAzg0A2GBT/tq7MDbESWRutCfjyXt1DWR3FHHQQHkMkATWM0L8e+iL1e6VSurzyam0J/m851ZK9YWcwAqUV
# DATA xO94WKotV3Szqn6TMaN4KwfZ8kGBnw02Qg3rg2Fr0OQWleANPsMA+UkxjYZWOLFOEObGwyLjh9ljHFrjV5APDrJsSGR20Om1hkAF
# DATA /eGpCOia3nDbUYRb/Bk3MwgD036ITsUORCA6ZWAI3U9VTicb7RfIpcrsgnJ+fJSWC7+mupBnuCt0S0fpdzd2gQniSlxcri2jwvQW
# DATA DFM9OVejNcF7N/TU1pPDLvpZoWYF/8PEl6SulMvTRnJlaQmZYYcM59wEYML3SyDEqkOO8t7yPtLo2tLS9NHizYTBixzNUGuqonPc
# DATA 2RGFw1Y+NtEH09c+jGaW5447prsT0WJAEs27WTYo1VZMEJFbkCfUZW92HnmZzQ8J4v8PiQU+/BXnJEYFBwP8dm9skV8Uyu21H4IY
# DATA SwBJwJgq/MlyWZK+/FESAiCT/USlfQk5Lh6L/I6zfqG4QuJulc+ClCSiVAg8iywZW1DeQecv+Ka4WV3C9SViQHN0OCDqJ38zkTea
# DATA 3X5/gJ5kHDpYSVCwaeLJEG6/TjzhLLveqJs3W+32MMtz9mVJUdOoz9ZagK8mdJbVRFtl/7DfNZF4ukPxhDWuAUIXdvTvSGdZmpZ3
# DATA Z4lFmlSOKGQUZys5j70yUX7bgTOMdQCmYuJ+SqLEl/7u+rVz2uUMqTI4QzuWiGkv1ZUKjEMIxHeU7tVhW3DuOuJhMA6oajhDrENr
# DATA HbKxFqHbJBEWj8xGUi8YGmqLppMuwf6h+iwL5ijl/EN0+1w+MLmOKilufnKDnGLtBqjwVJYMLlCzfoe3nzk/xMZvbRFU9G9S7tSQ
# DATA BYCWnFrlj8ctMnYfgQKrzuNfwSe49RgGXk7Oz5XiurayfD2ZaKcJKI6rkt/5h0vJD87thkzge2+U6uw0W37jlVhFaEZgKZ0XNo2P
# DATA VtLsJe/4DYSkYQQRWDfXlqYkUCHtSuJhn2rz3aOEMqM8wQSGThYhiZr9RCRsXhZqn7WWRGs8OukPO6Mza/xJpNWtWltb5WOfo9SM
# DATA rl4UqaWx6LEY4twwJcDgLVgEo1batSWfYuxStOwKioh8Q4bpnEwZtolibW3t+gJM0MKMr8c+59RP42D6W/jtc0OTE6qyz6c/yT8k
# DATA P1i8V3uQdbtVwoZiyxcoW91u1jvOFl2c7ldUS/kEHRjzuWs/kRY4y/NskJFteRFWS6dnFejkrQMMgWDFDVpqPRyh4EaOja+Mh52k
# DATA sba0xg9lfegOLFp0v7p0LVGnJeeaZCavDLMfjTO0Nww7tC5w5M3aYMhDz8R32RDK5cSlk/OQ8dCYAq/TW1mekJ5QW5G/qzIzUGSY
# DATA kTfuCbBbkF3fz3S3Z5AMrGmPZM79BhTQhD/52ApbBY/s1VCzq3Wb9ltvNvFYoeDtwbBzHx67784YHpy7lZnjgWS3OM6HizB8w4xF
# DATA isWT0WmXn8O89ymYx7ySoUjZJPx7oKNkEf6pWS+0280T0HJgUL9XvcGacxXt4NU7fBwGEkje6xwdJa3ug9ZZHry1jTiOw2xY3ep3
# DATA O4dnaIDsHI4kwKj64CTrVQ+H/TyXO041mo5/8A/J4kMcAHTiX7TX2WG3gxgioJA1D/rtM7ZeLJmlcjwcHDbZnMAqHKyDpdx7jkrF
# DATA tOcoXdMvWDrTBDhqIglw8eUIvbh3r1Z64yWLpdDW1M56Zxh+eT2+gr31jv8s8qqXBYvrdWGBDz03t9692ry9sfvene23cU/TTWx2
# DATA BvevNjM8W81Tu/CNO7e/s/ldPFimb6dtoE5yOk0Php02o/JlPWJHUMUaPBDB2LqL2ddJkLaraPYHlP3q3Hb962UjdImpcd21Y1gq
# DATA MONky1QVpb3WKJ1IVRr459z1p8OyVekNvLKML7gZr6i/og8ov1P7cB9TVmH72xXlr2uHXczhWSpdsRw9bcBl9ZT9IgugW1WhAEeO
# DATA BYfNrftX65xcjcMc1FnSU86STKmrJYmL5B/Q3tbseOa5gEILImSCDqjSECtmFo3bHAGhHu6F7+57gFX9gfIWVe+z+dWmiEjy2VKs
# DATA NBKekCDnbZILckRzytvkqRGODKil/d+Ud6+ad5GWI0UfonTZ6nIP3GeU/5mexT7p9W+2u6hN3tz55TRWsYx34GE7c5lVeJlx3fjr
# DATA T6hdDyEw4hzECYxFZu/LsZo6+hkdGRUtRCmznVFSOaqkwOUkbaJNISRCzlY1u1g01EHW2FNKBsIjXpX183S2+mrbswoi2p/oEN0i
# DATA zL5Yegyd3rAoPQaumm/CB3k2kpvzVSEFoizff5lc0ojFFjnN8uDbdXjakKcJ8ThbRiNEMioIOxE/+SdklcKT+Oc/EQAqgqia5UIL
# DATA qmQLPUp9rF/N18sF2bPVi1EXQatW9ockHdLyg1QFHPao37KUTlMTVDUp/koqO1LK35r4IUPRlnu70UV2JDlkDJPomiA+d+iiJJKf
# DATA 5YejEGhZbgdbSMR1k0sW+mmaD1Amc4pSDxOZq5wWUjpwo0VPFi+gF+jjHrHvexTodq9Wu3yvpvQ5Yb3kJ0U2pdFQYeAjl1xKYxbk
# DATA 0DVLmqN8s8rTlhevIJkJyYCkex96l1OeOD/xsPZFV4hAdsajYCnp9iphwCLr0J3MGk1cAhjuGHDuuGE9WLKhEHI+Icgh1Y7cgj2k
# DATA aZcnMcfljrKpOJugug+TuBS+pbbZorePHzSnVxCuSVUe8bBGRPa68m8nS5HMwX4bzItB66CC+MheYK3/3rSnMAZPbacx2YiHZ88M
# DATA LPrq4gHbckXXPOU1e0StN/2uhjUogmRHdD1PU8jSMNLomKl9wVEC1CtGBwi+H5OpCcJDdaueLKGriNVRuDNZcJyiI0K9OFKr78zY
# DATA 1kMvSb1iMZggIkwtROg2/rEoRbEkhcmegawe0QEAnR6RcRSkqI/4rIkgAwnBRe3kMZYV5r7ZM/s0Dqdq2ELRnhObvbDTFU8bDLTo
# DATA shW+Ol3R0u5LuIU4wxV/r1QghIi0R0zXCn4Lxcca+/M6u4Xu9bQ5lrl1Gm4aoOiMFeO6l56bI1E8kclxuA9Vdkzs0u0cn4yUalCR
# DATA 7aqJ5q2GBMOT8x7cJwc+fG8RW4CBGewiR4APqnA2OhTHukV+KsBKMhTYgP54NBiPSq3h8RhDBuxA8MCPQAKQOBxPLmrDcc+8jQBn
# DATA A+hl1uR65ZQRTb3qp7gULF+xXJX9A2Cr+l0uv/FwgBnDZ8hmZlXhqewnrsTMCw1VJN1cdDhxIfKkTzRTeE7+DX5PJcaRb+ajNvSz
# DATA hobCQam8oCeIaaBEevZRCyOkUYoKErdapJIsJro0/IbivuzrYn5O6WM8wpa/RV0zHwL9syZu5WEfNTQReze5vRR5Muxo6oiPSlQU
# DATA fCr1XeQRaavLwJOy7ZSjFqWIREjpH3/CZ/jPnlxXPWOpz8mfaVTZB61hm+1D0mL1dfNMLXiYUDoAt/zGZb3tpZ0BOff+kP4luwQV
# DATA p1jAk/4DuzvKs0/Xt0e/aCD4F3I+fkhpUsbK+6+d3RcnS+sm5T6D6scIRJiLQ6C+cnAkuNJC85w9eEXEIp3gqiyDgNdw67RRT22D
# DATA n+1RN/Z9Ii7OLlur/00V8yEtX8GUVrq+F1fsfp/Q3vxj8tD4R5Ttnn8U7ZiyFMxJykUNKqDUsBEw7FOaYc259qco84IZtmBkXmPS
# DATA sGiaDW6sooV9aB0in27Cu9yBlbR4RLfXq5RH9cPnPyPU3x/7Bo5extY+0hZrIS/RH2usGAXss+QmbWdWm+dbtIn42FcS8eajYYBl
# DATA yNtjasF74XqsooNYC+XX9Py8tkOnTjVx95tMEA2stHKtggLqUjkITfIj5u2PSGhy8D1Y8sMR11tJVldREbeZmJXLS9H7D+6/UbrX
# DATA vly+V7P/QG3CYaTDYX4Jrgsz3LgZ3Oh+7RiIZoDSEvp2yVgVzXKV8kmz7dCfXpmnDTyKy5KVa5fRl0mBSa3UVldry5eNcd6SXWL7
# DATA knj/O4zUfsXaWpzuitDDFsHB1RGuwJyt3WQlLyZfab5+KViR15Pb67tCc79FOkeTAHlvsQQAV0okI6FrCnlGGnsEws4D2FaqKr8T
# DATA 8+jekXQhvm6Lu6NeTKS+wNr4ueoC3HziGkKeaPjyCy06cRCLIk1NMVbrd3Gf05ulWUAiU+PPbh5Zq7fxfHuCGPRk1UI31dwCnRIr
# DATA NH0geuYT26qjX+/0cvQVTTnnA2zRNpSDBl9xLfsF2U6KDo/krHmOg6ObfHA047hog7Q/pAj3xGf2YZF+0z9nCotuTj0QukgGFrl4
# DATA gWrUNFE1BTT2/+UDpSmSTOGRgHPEw/6qTyhO7zEuXSr+FHdsDcfxAsDK1xOneosx6LMHlfaCgeoRn1ApwH5GORxik/szntWMhkQA
# DATA LTBKCA9SRDEHsXw86uPo8R7bPzpKCw6aiRWixPcleYrAFtpTowBvUWgjccOPUQ7B8MYf25jzn5GTWyRS0YMRioELS4iLk1m6klya
# DATA nnxrb79sxfpQn3FzwA7WQ81rPpcAcW3wMbqj0bARi0X8vRdoh/ZKjlSnzAQ37CwHEZdxbUbQgauV5O3sjJ3IMZaAfH8c90YziL00
# DATA FicbfhKduksZV+mewGT8xfAVgbE2uvXPgMg+pWMGPZLXk2Kk8/iKYmRXnSaTx7yVc5zKN9LG1Aa8741K8jkU2pN1WD/16XB4fMDs
# DATA nUs+/zk6zHIYzxkZQ6CJARXFfVKYpRwBezspxYBG9VG6RlrTISapjnZppKtLS0t87P7wrKGRlyjGj73cqbQPdVGA0+bdJkd8+MIy
# DATA fYHWArD+JiEgKH97DgjWd3kl0E1yvqUAzFQ7Y6f2M65+bW1V3e30DvrjXlseXOMnl+xXfG9/HcsYd/nvHHlNMWzWbpIdvxgPzUT6
# DATA fSyUISF0hvu6oWV2KKbzfcd5v+RmfWVIHzoecpr7UmNG435N3kQUo865HywfZLK6Y1oIzy15zq3BP8rHrBOzu+pMxp+zq1F/7G+q
# DATA K4WAS26bvdhXfUpgLb/IjBU2KRKpaLIzfUbp056wVeXP0lzTNI1Ws0dxKLFETRID5a/fyMoNs+JgRif+BKd0Wo263UtsyvOfJ+tb
# DATA mxVnfp4iOgajmj5KvjdsnRnghq8kkZMEpRBsgwVNOn0VRtEVCrLAzRlCIzqpyV9gqdaaHp2FaU9+ooOeI+0Pl9a1pamtNY2FgvM0
# DATA rCDmYU5CY4IvJDzdM061YCGuzI5h+gsPfi159s9+siXHd0ziOpBS9XKsWdm+3L0ykubbRwRWuVfoq5hpDZS+5vrNdzZvu7gv8/E7
# DATA k78lIuAbcOwA58HDuy7G2y4Gzun2j4/ZJnFu+SajfYIhlFGnGSjs23PQIR5W0Q0cC60uEfwL3qKicOtKKj7WaBfsq1TnwMOG6CGV
# DATA jntd1A7zUX8wyNpkXeHPY+pR/hUgMBW6KKv8CoJI2bahhCdBNeNu57QjDtO9vrT3PM37R9iy5aW1a1devQoNOmkN2+bGZDKZDyEa
# DATA 9Avl7MRdFymwIbJg1rvP2POEuG2mdDHBWNn7aXk/at+lcM7GnhPvJoFFdZIk46/d73fHp5gxQNA3qxwAza716ExvQDkZ1T+vL8Is
# DATA L0IvFuVGQc3tDAPw8ma/17BBI9sH4oneaxM4HqWVlyy0J7BARydn6cTBk2Qw0NkvTaLN4MeHJxmIlufpCCgM0ZfTG+/crO68tXHr
# DATA FhnBx8NuUj3Kdyi6o764iH7/XRTKceiWF7kOyrlBZwIwJuTrvkQGPzlBJqLOGQpzNOwQyvNVlkCHo+YgG3b6bV4LuQ2MGfKUAJUS
# DATA MZYGGPDH2IWpZiDWGRRikSAEVJy0NABcffm1Gor8L0hk7NlxckrxHY30yvLK6QHXpiD+YIx3/w67eXf3Bs6joS/VQhO1YaG/Tvnc
# DATA PBM4OG52cjS6nyXVu8krr5w7OHqTpNp2bt58cxJM5uqsuVxZmpSdCL28YKx5xcjCqb9WW6mtVFvdQaeX/Q0DAdRb2dJa68rSymp2
# DATA rX3YPjy62sqyV9eurK0ctlavZcvZFeAnrx202teuXctePVg5OnjttcOV1ZWDq62rqwcry3hUNu+6LRpYOY2x3qczJTn8gWWHv/iK
# DATA I2nxaIUhvPgu8PLT7BRopjqgiCJ+lsGSHOlDJAzS4Xbhtdc0+UNxOn5xWC20Ybz66qv8CLkb/loq7FAxmRho4ephl4Buq/kc7Rng
# DATA ZvOnUYmFQG6xQCgFQ+qwOGKKaoFEmR/9dSzuoZrvee7az1mAK4ZQLH6TYmxVFLv/IHA+i7zaUCIFOkYFjxFS+NpSBUNjJ4WIzko2
# DATA tBUHPhxn59cvRHzSeG8xtYFuavmOId0c+espy4ppFO8337MRjgNn/f04LwjnKKRelloa55cu8bt7So4h2isMG6jHYgYiW+AUTm+/
# DATA r7g+SoZHnEPIeR5bdzGRI5hhlD6Wo8s2LiC82EY/ffWTNkPIdWmce6RHGR5ivyzbv+kPtn1RhRSJHPByuYYIc6Vh43XlK5U97IxK
# DATA w1r//TeW6svlcu2QzsRLZa8EPCriXw6XuTKLyyyvRASLFVewkB0CeQ8uccwd5eXWVQzHYpCGW2vhbuI5pD1kJ1y2R9YL1go/LVgV
# DATA /LS+Ulterr0mW2MgRXz3zs2NN+9+Fzt2Ou6OOniujjAhSyhVCOWl1zAAHVsL7KPORkX1c3HcHkwTK+JScLBGbmBTOUMM4e6RCyO1
# DATA f1E/QjC+ioxIFQe1voj/mnvik7nIf+3TCOvjKpHXuVURZfzyqvGzgOkAyXMO1DJZTxI7c5j6iXPNH8S8cfzLcmLGNCUMkaKmMDLr
# DATA bJPf27fcQSg9h7WKI0mDnUK0JOfWiezApEaKu9aLy7AiSzccOVpbYoxmL32sTCEOEB4UWUQjkdNKErwDymvuvNQ/XszHA5wdQtKP
# DATA NTnk3HgetYjjoKSvWDOE7RW8fdgfZjpFQ+x1nEe31H5ctCFjKM5hjI72A2OXbz2lvYBhe6zn5VALUnS7r8Bdgp4RFF/xlIy6Oa7V
# DATA og3eAjMq4lz0tL5cW10G5mVYV4w+F6aJ3TGw1WmUxphE7Flt+BDDCpC/WntR/O6oEHGk6azvBcfuorXOXiIXrPDBgweqwhi+ArZx
# DATA PxIT4RtZI4FoUTqIUF0xxKsPI6Z5qV3jizLuyZ8jS5Zp6+w8WUGirJAsIznVUYb0UmnhlV+1nyqLMh9F8mTxIIoMJwiddZuP+BWT
# DATA MUUXtHF4ollH+HRZsp88POOxeHgWNpfzb9UTdViS9h/0srbVUnKnUJNVntMYKI4FttR8d9jNwxRDUwHwL6QW2klDz50vb1HYsbg8
# DATA uE+474FwP23xOhXsIkDKXYTYZTocw88a/rNWKpe9iKxoMnO1+KZqYeWI1OH01wa4bbgnGXzcpcBrG2z9dg7Eylxkkw/EvFLOMdmM
# DATA A556rLtY7C0otS2FiAQcZzh3/+QD2OmnMc5RrDoeKxd+3oXlxe/HzmJiuTrsJHM6q4ed7ghReEomTkReJ3MLajE5AnGWOB0irsW/
# DATA fW+36WS8wIvtjZub/IvSPNiJGvC3yr+QlskpScK4z91kGFDu5ub2xo1ddRUks6jEslHgTZMVB66cJDZuDiYFfkLKaBO2ONTjml6e
# DATA Hjf5Xq7y7NZjflp4xhpdE7YzudTkJmWrh/6fL5J8z/KevVACPnVOfAEXS9/RSqeeUlGUUbSGaCTlISwQSnxQkIBL5eX2gR2mZuSa
# DATA O/ESwnlhgJifJ6biZWeZaF9CJ7t3sEWd2wQ4WSgOSVe5lqLx3Z1Zy5O5isr4pEfQrCfVLy7JX4V500U5cYQTEOYa83T+ZuOj/Ut2
# DATA +f6juHx/SR6bH0YDTCnGiwgCJcBEx3cpL85TgsK354ZTp1eS1tEIt+1Wt9t/4Ps6SWP73TaK8g+82eUayo6BokTVle2MLTg6UEN9
# DATA Ye7BDuYGXucw6JcQ6+fBzLF89n9p5zsYJ8HxnGMUrYEjxRzFWPII5cwuh7BHww6QtUt7pVNeDui5iDGdcrnTHw8P7Rs3M/S4pnVp
# DATA 3d1+L5XcwBTeImkq36HPwUogv1E18ixM5zQBTd0i/mGmQK6t0ce1N+x3MRFietDptUXhpePvfl6TcZf2bLxze/3G3Z3d5vadO7QW
# DATA 6SxTKyTQWnNOTjoRV45dSumowCSHV4/EVdXyo+D2CMMyPRNXAX5KAciqn3YcsLqn8InlBa7+W8kdDHAZnWTwv2GG612dbA+6rR7I
# DATA o6IfyBdPW2fJQYYwcFm7lmzczyhtNmfMkwqpJEXJtg46XYIpkBRanAyHXD5Yu4W1T4cIKAYSws+oLyuugzEKXrZunqM/NTFpNIW3
# DATA TlEhHyPEonDBTs1XTM7Z0HWcCZLczdCH61KXtGZTVYB53SjIAWnP3F3dtwMaIhn8YpgZ6lN7K/uKfkjQAPFid6PJgsud7c2NnTnr
# DATA y2mZKmcQrnrZ046HWReW7X1KQ0vFzQqoqWfNUZ8XlEqybKf+xv3Lf7GTN+d6l7Y2x1VYp6mSVuHcoqOZukFZ9XLyK1rhOFI36vKe
# DATA OS+pktZNC6K616oeIQrt+eoKhmC6tWEUtNTl3F6mbTg+A3tqovbDuQhXMV1purWoiBl9wAdi7J3yf3/CXkEUFlGMv+Ca+W/z8n1H
# DATA DkFQuH8TiBXmgk4VbrQG6+22/Lo57FMY8Nawcx+0fvSV2Xd2NG//NLkqyfU2rMtbTMBn7I1GyU315JySJbQGZVDVBtmQiA+HDp28
# DATA Ow+h5nXQDCTzcIvSxJc8URZh5wNGoxOmwl7johThJGBreMORduEfs9nQlbXVRLKLqh4Ln1QVNXT1yQcguhlD82R+TmB/goay+BvV
# DATA C38D6uduzhw7oFCLkxcXjDophvKJqaCuZTkU3+KrzIBhFlgP62RhRA1LDIlpxASO+QktU3m0YGjsruP2b11bsJaw13KuHWIusWTq
# DATA fv6l+T3zJChWP9fplJCKrWr8emqt3uFJJCUaOrk7KVGSeVIwPf9YUtaxvyEdsLu+yXKaU7qgQlmeU3f0ErLzEHsJ3OkjM/uLoABO
# DATA lnbph3KpDBDpnqqbOAJfg3Zis1YtmXr9toVagco47LZYAYxomlaid2Vftl+1NIdS24jW5SCcihIm2yWISSB6hXUTiWXUGh5zukP+
# DATA ZdtdrKK1ISNhpItsZF+keZvvEJWbbqqyviBflwqPdCuKJRzLtiEqNxT1t0mppJE4CYYdXSRAGtHjyi+XZ1gRlFyN+/TDUYl3cld8
# DATA 1DPthjSJZE0IfjQrdEMQL+jbHEQt7XCRqbTkJt8Xyhe1y1Ex7QKEpMGh2UxWAp1A79XjsmHJXluGGNVS5XLu6hVAUHnkHXroTEtu
# DATA 1md+xbmntMhpOUKL6tuJDEUpNhYveS+yJkvOSDwCVpadGKk7dVJcv3jCsdqngN+cb4Dey5GDcaTTQhNIQZja70Xoi3Alzc14NxVa
# DATA WghUHEWj9QKszIBYzTqJkG25GDTLMpJFViNlNCfBWdW1H1/jU8cNPb6efwjb1mOVzQhFYw4i+YqAmP2B4i1B2D5taZThRGRp+B8P
# DATA n9e0ssFybyT2uVcpjWsZWId9slE7ySSfJVIRmQL1tkEHdfJ7L91sk7vX1OM6Ss/I9/FnmY79BuwQtCduOoa1VrRYHmewoYHwsI8p
# DATA yUh534uwuSkbHhKT4sUNm8+5kx/dfApKo/ep2oEcFwLVyhl8W7M3AaDCwbB6WrAh25CBzr6sjp/Oma3UE2VrUjyZ50U4IjpvMQ3V
# DATA pccWa0dS2FMzt28q1hWp+TN1WFVPHOg2rAuEUljbOUJqtrMdpMPd1nCzd9THHQ79Y2pybYGsNemwKgM1VNJYlvDUqJJgUj/Qf23M
# DATA tf6ohcY1aAily5QS0LqmQbRXtTQPzkY0Yks4dVhlDR3FXcxiuZm8niwvraxdurRCdEGfgVtXk0vqfowFYB/FxiUtMZk+MRw7a+dk
# DATA HstbR1lCcRx2ghZ+o1bYcsyRhw0xYGeYDQITDzwsHCDqUDieqqAvsJGrD3AGU7Eu6X30uDfu9nvH38yHVeVFH88HrWGeFX5bsi1T
# DATA oYRTIsDuwnm1QX8n4zHZOM10nXaOh0omYzWKjvYPR5Ym1ZQvoWNP1jqt6KWAs9Ok6WysaAJZRYs85mTgB8tL8J+08eWXX34TBybh
# DATA 7Bdse+32jzuHQGVELKz9Jg+GHcJZ6fRGfSIcitrGOPL72GhoRlaDyhYcaZMUL3urVYvkkHhlI1la0MkF1Rrswyov4a/+wQ8bqnvs
# DATA LjT8IKWedmCNNvxFTPgAMiye+TJTWReDx8zjsC2XG8myC5nY4vyvbBGkKmqkg7PNyzdCcC2v2wONyzV8G7TU1gHoseNRxqpqWqul
# DATA lBKyFaTAMxR0t0cLtReuakIRRCwX/DA3I41CnUorOjkryUow0bcZuinRAwa3hLjLU1qlibgXYzhYT9gaqZ8TtzIksH3rdYuKkyrT
# DATA TFELLDYXcDW9kBKKrnOb4Wh9arfFZGM4nqVLbDyNDaOtuHnW26iiNJUlZ/lha4AcAEitHdXG3CGTyYtiUVtDOA0j+W5PC/FGUpOE
# DATA 9R4nklZG8IDsQXCzTC8tIUwCyqi5ACFEck7PtOoxn4A1aXWqaPpq/Lk/pR243Z6MR50uwp6/3xznreNMzWbtCM+Pvu1Q6OXk6lrR
# DATA 9mtB1MDqODrqHGLCH8yP9T4xWRCzThn71lvQNt+P6p9qV5btgNYrtyrsDb8j8OEXIEiV3hjePIX1bxAx1X/fSjYeHnbHORXGbLS4
# DATA gAbD7D6OdNIes9eBWvs5Y5ygJKo2EHYzWohkuMUmV5yZpb0gfXiQEnNnVK/6VGLUCb+Xlqw1ofOOLy8v81HKUv/qUgTNnA/uWLQv
# DATA Ij2TAViXjq+3gy5mxrROi1qgI3bwhEZeqyRXr1xZvVqQ0FX4DdVSnKe1cCYfwIiNhuMezka7IFEtj2gNpyYr0Yfi5cywVBt0yFRQ
# DATA Vuo7Avo4KUUe57Wj/Kx3WFLlYBB7fYX8p5FiYAfTbgqDs5jUY9mPFdk4vBd+szupBd84SC27MzlFoBIqCwXVJ8r7WBW30yhg8hbR
# DATA I1aOR+cI+tuwn25ubdD9bDj074v00zmlgHE8km7hsRJhJA9LyxjXpYq/3+l2reI1jaCoXdz4PmmGMsgECgRF9AGhg/sUoEFPkSdd
# DATA TOOKYyexkJw26A8ufaAyJMHx0DdHSZPkYQyNmrpqkYmHp0zZj63H7U7ruNeHpX6YMzqhKgyf4sW1fHX12lq51s4oT3I6Hh1Vr2H4
# DATA AzYlB/GRM3ym0S9iJf4Xtd+xKveg1RmVFA72isU/hFdi0MaN/rjLktVRB3ODn7Dcn5CMZ/fB2Bu9J06qERpGK2+ukdv4k3NiXqU3
# DATA Wj1SOmDT6Z7RwrL2nuva2cFaIsDUKdS1rZCqqC2htqQJHa1O3Qy4zRbfkJWiXB/Rd9jqpdje8KNdm1iJuA/R1mbThgXxPegj1cT3
# DATA tgLKsh8Fc8isJu+1BvlJ314UZCWF9o97DRc1nUH1uVCjgEfZ6Esjz5ThH06Ih8l6IiAOiixOW++DvsgbJqJHUCJoFt0oG3onYyr6
# DATA 0RjEJajrMOsM0H1G6jvsn2RkLFR9qyXbMHaE/PJ+lg1YVI7MfLd1Bv8CG+6PKZ8C94RRM8nAjMjxNnM1iJqqo8p2t79fYf9OEcLm
# DATA BZlXi8s0ygH41I0RZqEhPMWvyDK/bbYFk9JvWWK7g4qtHIfaPpLbHvd6JAMFh2f/rnGNNcQxZRQvND9/7ZwTCqCKZY6lnBFie/24
# DATA CKaEO2GMn/v+oajYYK3CZAzd12eFeIl6i+RpZYWPbooYbdy6XrJtuWK9fzEnEqzeO/u2gMW+oEBjhbQTPWX1xvjRNAN/akYiohNo
# DATA LcByRrPzJhWtVFfOgCHGF/aULRKonIacb7pmcVckn+qtZAy/OPhikC1wq+H69qPeBIWj+kcCef9kjuEzdpxgEC0nXxymtqSctJim
# DATA s84CGc01UmMNhWkbviVwzmluVOZeewBqOmlUqFCMO/kJ8cGkdZAjt+tmxy3K24qe9m5lhpxpQ2PRahExFHAzhZ+kpYnIkteS2xkm
# DATA 580fkC8Pccsu5euu+frWlF1fn8tTR1nSsA7VYo8LvVj/NUxc4RzKP41OrnWmc52doRC17ys6LxPMSsq8SbiyH86Au45b8NQqImMU
# DATA +lIpe+QloaHhcbd/UEovpWWPYtGWhxIWgoF3cc5KgTKrsMUdloXjVlJPtNuHC0NenjaQU5MGEKTuH5Pn/0jeEX9AZ4jH4bg+jS2a
# DATA KSZFbdXATsNcc/Jfq4digmMNtcjCSOZb+yjAMvQWdvg3U475mCIeP//585+pY8KY4wvRGBEFOUu7DNkbAOqQp4sHk6VGYap2jp5F
# DATA 2qcgxmOncG86unXYNB34z/JnKldIsrQclYeZQnEcZjouWDLy1GhHcc4HVeghyirRd5w1wzId6lK4cARC2YIRRuNKpz/OsV3WbeBk
# DATA aFY5C1YUiYYoMZRMzbZPAj+P24j52Zyud1y4KWls+EqaDLf4YNI12nWOs3zklWWkn0jpgmQhSrS4ujYhhQKrnL7QvZ2QMLUV3yNs
# DATA PEbB4+ybwF6/ZK9RPPn+VBirBsz8JWLgBeSOToLWYFA0FQXdEjzWIjxbfDhsEfJP5HZVZYuZsE6oZo3Hh9OUEuEejHvtLoKyze0a
# DATA abfqpdmkv4gmER7SwhH9Z29YnqhB+ZqTD7A4+1Slm33M2ZasXQpdOMiXAAfUlfOePSIccqzmp3RPTYMFQoiof1TRY3RKMxmlBfv8
# DATA sZv9wGlgnMDUChVSsvgwrBr81WQS9cqxeDx1qP51rjxTztj8SqdsgE4Thjs8EP4rm5FNhDoNUz8nAZvRZe2Ef6hWkj0O5DSSSDqY
# DATA 3dIyTKOrcjLoP0C9r5/nGKCEotVha8jHEr3sgVUZKwmW02WyNT7ogghGIs+Dkz58Qamb6uiw1TtLxPaCUQc1y6LDtXQYd9WCfUbR
# DATA F9HUiXBtwYKkeiNMBPuK5QJhvyZROtYHKRlXQ9yrKTqrTpZN+im+82i7wFwvGR8Z1P0TCIqpJSsXDD/ZBvF7Fby609y+eef2re8n
# DATA H/CVktz1jdt3vnPn1q0777kkOYoxX202NZ/00pf6RhTrTbZp2W+yvYNsvk3Q9EF7LsmmI7Dc9UCT/JPCg+TAfNDtn51yRCDVKaF8
# DATA U3TZ09bwfVL8021VcfL/fPhrEkRUdmvj049rTYlrsMDu9QRZRbBPVHyo0fis3IPFTrM6B6F7pKyz7NopDtWn2BHGnQ2O/2Ot0doj
# DATA fXR3fKycy0gSwhs+02JqDf3veB+mwWX04kKIq7zWajMoCC8Qs4iso2nOOWvmbZEKmfQFJeeZIMnEcgCFX429KdCpmPWF/Kpo8oGy
# DATA nv0LuZ7hbDPe/I/ZBS0MBcXC/wMoAMFjf6q0G2t3Ue/Z3/dTQBHAgaQQEi+6OgKw76UJvR0wJLsZCgBifz9WK2wHbo5i2K2+Jv+8
# DATA j62Aw+kfYzamB7S87+R80/etcGYaz8t4FpLYoV+oz5Dkzuaor8hsJR2u6nX05LoH0k0bEc6X0hLjWeZrcopifR1HgF6kFSx+iYh0
# DATA be1stUQhg9MuCaW+pNR0H7LBR0HYPQq/i1B3T4CB50m12wqQUsTV/Y9Q8FOUEuDj8gr1pZIYf0nKc4CNo2wHGBxKeHcSQvSYyOkr
# DATA ThiuUoU/rYUfTJkWDQizfgd1qqdSKSememQomv0VcU0oULFy2Jf/k3JLfEXozT/34g/ICxaqDCtkNKWwNmzkEyZLP5YBiDOsZ5gd
# DATA g7qD+kO807xasQrytT1sRxcd3EzYfKwizpMBxVjRWaPwelxaY5jRqkEGiS/8/Ugsl4Ejq0Tw+zRsW3XQyvMH/WG7NnpIaG4WflBF
# DATA Qf1UGJ2nIqNYEWUOfyDIjhv35TI39vkJVUS9OjRWjhOqHTBJqscKemChS+QNObQvuxHVyNHVh1l9LTSkeKnYMrTEdXrHDTlCKztu
# DATA qMSYfdsK5xMhOwNoB3YqZFzg39m8tbGDIxwIu6a71uYSOR2hQ3c6pna7zIe1MhrutqI/ivME4gB595Ro0Mlf9p5SxDu9dvZwxp7z
# DATA /OcV5Do/SYxLumZbhL4fY+Rpum9nMRQaJvJkxAKFuOicCIGa0TbuuGbBoTu1qQVztnjGBIoGxbctFUadFpoHevK9k0P6TMZxOGS4
# DATA 4Fc8lYmGChm60xKeRVOFI9YVQd/AWodxfkQYo48c2c0QBQkzBfWW3UkuTOZI26nay6lmFsac1A7mG1amKrWfcwD+vi+HzW5dsUwU
# DATA DigOx7+5VIRb2twjIUh+nhnumDy7vc7Z7PCdAq8j4iDH2awW/4a3Z6L5f4qgzdZFkDnO5qKJ6XRhwdp6AxN8YF7i8Akk+ESEVvhj
# DATA nsRnVrqsYCOuBXvnYgDIBFtzTZRaleh7r7664u4sM9dwGJPF8x9dzjLBTBHjngJIaKezKrUIIOjHBaZ7HnqPTytTeqzOuZa66XXh
# DATA Ire6aCG8LpLsastwf2QLlr9XfCzZWj4k6xR1LaGXnqikYM+ehjKj+sq3wxpfX+RDLQE2rV5aFDEa6ZQCfFzZMpqI7NnTClqjtO2O
# DATA 33r67HO27LPW9CRqlQsbi4KQjMfv5pBHGZRXqF8p8dMET864S4geetgf8UdwKD+Vkn/QcahOko9QzP2NpXA8EQ3mMbTtM0qegx3n
# DATA nCmiQpAmYkZJFEJ1hg9iv7JuRq13ICYo8IHnP6mZvNzEB9BsqOUUKzmfyDCKV8SlFyJMI72wKYcAQWXVksP2kJxFj+l3bV1S2G/R
# DATA E20JghXbaDZBBm82y9abqKI3Vdb7UtofZEMVZnR40ke7SENAGhGojWRhNBb2BRF/NGz1cszqSjiBKONURdymd+zfjCKIydcxkEBl
# DATA WG4NSawml5GqBKxXbYgpRmAmBCX8fcwYzMzcUso1kp9UeSlJqubO0Zl1w2FZiBUY3BQE+OC+NJ6bNh4cqxSfCEvaGVWt/NCYnQWt
# DATA 6tYthSBdtfLQ4mGV5TVBHxTTqXdbuWLZPhZDceXRNfFw44eq0gB7sAoeS+PjD1U/+KkzGCOEKdRzaUBxzLyrFKtsYlTOEFEqq1ZV
# DATA vO71ogIqoLKwgHJBmvoZozPa5OzJ4sXfMBvR1K9onLbixp4SCGPhc5744udCWJwiaGpbEAE/n1LTUBycMAhyeJw30Kg+tW9AadMa
# DATA xuGpZjYKS1pruupEaxeUN+tGTssa6YyWEhXCa1XCX4EXW3Sq1kiJqJucjnfqJwmLtv+n14GoktVTRpUxZFeUfXHf6mLupUKb+RVJ
# DATA /6ErQKj34kmg9wSQM3iVck/O+VkFmfmiI4SbSVWhfr5AJcyzXeIo7LXfUUr6NJ09RTaNOcnQeZXX/XytdGXroMnLSzOZEG2vht5U
# DATA XtRUZf12KI2fzp6pC4005tUpfopHa0bxFJ99KUt/sLSVAh6valoiMcCPvNUUuF/QS4wZ6kU1a7wRL5m19ZoKUpbzMbqJAIYYtUc5
# DATA qsueccp6TR+n+RDG9KlNbDICx4Y5zhVkkx94Hcs4LcgowhwNdky0WZZnSdlLBExZgyXRuCNKsxZVSgnahuzd5A9mYXHa3WGMaDqy
# DATA V9bxJ+g9puCG45NoiZNmEtFNu6kRgfOSP5nTqxSho+6Ogzru9OuqJMGcz9FiS+iph6QV1OgnBIjD3fhN8+fbOlTDhPNorENkifkw
# DATA wQh5zMBfAStYv3XLxQpzDjRVMjVSjRkJxH48MNBn5I7vYzDr5YJDxu016WGl/dG0KA66gNMIDW5tehHNUcCJ4NoIBkaZ4LB303rZ
# DATA ZjQ3QWiYbzTR1SKWYG5ObuBOojN2sibPgCIoBkRK8erq9dPpxGlrQGZ4+UYTH2YcmVEzmBlT6/PVlAsRu8B5FAGBiZzYBLmH35cb
# DATA ZWG2XhPnHFqriPJDxQZM72ZM9bL2lEh4yAWZxlQlzjIESDE7pkQVc7t9kUl0tVYrx2YOHxs15UFTtuQ8tgmGXJMu5BWzO87OJGRq
# DATA UtOt2YXcYFovlefpVMxKYNFoIbj41C4aOrzYxuMZA+y1gg+a8sDZkadMatEYT2+Eb3+wT5dYonaacRE+EDEU+DxG+aAULWCbJbDY
# DATA RbgiUt18lEd35HPat1ZwGtl+XvHOrQyfMa+Z6B/3VSHFMAudaQjp1eUIAxMNuBkjIBva2mEZgfv8tK5Vklk98ByC2Sm60xuMRw6O
# DATA Dnkg1c3hK6qh7Ixbd/we6WFcpuQIOcNcp3BfigmxknoVkdk0g5WTrZ1KzUVBcy3ZqZ+T1Tsfufoqx6xlWmheC9ctN8DJLkJFrWbQ
# DATA ZFSsJSjtmnG+j1iGMwbKtaVac0H3m3z/QixFm47r06hHlSrNkhasfD5RNqqSGyBxz+hrYK+d3kIp3ZTS01oa8hC6kDdnNMvY130p
# DATA rIIZHwiXSRWJkeZFR1Cyyvlt1ts1XarNWlF+kFdnKm+IaskR7f16PN0NKkDQ8etxRzyU/fVpovVZG1t7fz5luXBb1KccU0mEVy4U
# DATA K01bmVru5YxNfMEw8+HYoiFqBr2Ehqu6r2Xos6Uwi1L8k04TyxdpgDpZmbMNKhXvn7sZM+fK+dbMKdPMcw6bwcxPk9CPnyx2ueZ4
# DATA UJ0kRcsrVkKlqW2Q9F1mDmYJbJ1TSkCcnxlkAvhdY2+yHuoPpSUrl0ST+Guzaa0xiS0uB3XqpEsuOukiZ8Ob4upghffMA9KMYdlf
# DATA kEsnZTMOo/Z0Q2riCEEXpUFFJVx0iE2/ZprKQbIuxtB167kOhrtyJWKIVAkO8bIUcgA3vZbmvrGcVuYcweQMmKWRmZd07quG9wF1
# DATA v5I4CbqsYs79cmAHmpXcC9ReykhD5R5kB3gOXhr4OwcMp+OgaW8eRUTP58vhfqk2GnpemkuA0GkH7c1xKsPmHHnWEDgFi5haJBt2
# DATA 5IH9GdpddLKBCkPO6o/2+vazCO1E6cy+aWdtq0RypRXTSzjxs4nmz7CXu1VsIDjeFoaNc8LAGdXMIa9cfzFpQfk4OKpFkIopENPm
# DATA FuCUuVWfWVYpp00aGPyf/cb4uZNzq6R7R2fWp9NzZwRA8JqTztLp0nrAFyTHbYzNxnlI7IVoNlz1FpJsnXL1lMw+GZbipa0zfDbR
# DATA 47pkPyrHbNv1pDOAEcZzk1pnoOV/bQtDUusAyVtoE0WDRAi2C37AUHAgoKreLwCophcrlKonzM9TFDrki2GwPu7zucB9tEdwONE0
# DATA 9HGuwQo7KlZ6yVPnAqd1Xh5OdWpY90xjKR+u1i3ePAmnTPwdbESlaJZHKbce6BpWJbP1hoUF+G6TSKnZpO43m0ikzaYMgBPvx35c
# DATA CxbMVgjkhHhbhMNUnyaeqTX+b89/Bov3U46ZKXAKnBlBQp8D/kIZxFHwY5AKCyaLQKd2zvJRdrrxsDMqLTudKL2LVEGtryRvZ2fy
# DATA C+Hl5eedHflBCD9/u3Pn9k2C8KK7ZTuWdZOMWJSuq9M77I7bCkGRcnDl9aRHiB3U/2SY/ZABiziGj8J5x91ugh+ofcPDV0ue/buJ
# DATA 9H3+CcP9CPyKDjiquAhAP+dIaYsvc+yRm6ju+c8Rqe5Cs/FX///6D1bXQRd3TFg+tcHZN/INBNm4urZGf+E//+/S1dVV/ZvuLy8v
# DATA La/9VbL0lxiAMcbjwOf/6n/N/15++WVcQMAV+fxdRQpTZK5K9MdmyQ5ikA6zbtbKETWNA9KXayu111ZqCwu7J+jybxeknJ3J6AT2
# DATA B0KnlHgywhTuHGN+k5OsO6CwtRNkG4h7Ck/74+OTBSqkValk98ZWlUGZj7IWgp7R2TeG1Js2Skr75KR1P4PWZRiIgkfN7Rq0LRtS
# DATA tH4bttID3EIRuK/X1/4Dh/bmQAjQD7PDMQOJIBAfSpIMirqAwNyztqKAb6S7s/pzApuR3ej0L8RpnHC+wx/m/wHr/9WrV5b99b+y
# DATA tPpf6/8v8V86zjMRrNPrCwuwEPJRcp5sDTv5aetGt0MKPF8lE4p/omVdSv9mQDcXD6lMWr4u7/7wwcguhmLIg+yAD2HK+gs7N+5s
# DATA Uaa1O5TVk4Ch/z4r7XGWtJxWTl2lF/Ddx/M6YkiCUCoxHCq5WhBCI8/zuri2FxdAER+q2ccWHo17jPQzzMY57o6lYf9BWXLCqRzk
# DATA /QfJX/81/qlJyjwHWsH+EAXJpFDaWLrwtezhAAZofUSv9lCW+uCDxHnwOqUFvomierkcvJ8fgjKQ14CvHiNWAVTCY6rufPCBI4vP
# DATA 9c7lZFn1SoqKZJi7gW51TsjjNEpqQpnxrERvJ43Xo1XRdRlGerKw0EIwjkSPOKiH9zuog5SYuiqU2UblhVVzgHbNlxZ/sLdUfa1V
# DATA Pdo/vzap6t9rk+qavliFB9deax3sO3fU7+WVySuLtVGWj0r4FRx/TP9iDRymXekfqay0L7FREPPApFiYb6ux+3ayulJGOGKgDJw3
# DATA wYrd7JHCrvYp3mDgvTYsmk4LU9RdV+CcQDeS8HwqJdnllfspalPo5ZfwsNVag84urri8hhB6d3udH41B30se4D5Yh+VN/Z0kE/n4
# DATA 4mKyneVj+DZlXUxatGFXSRdTEH4V5U2DnyMaPVNp3zCRBXanj9Cnw+x+/1D20aNk2Dk+GeU1PW26wUBmL+n1pe6W1QzT4PtDKZ57
# DATA CfGS5PCk1TvO2tfVeS5JAzqBlIPPwK793FXOWNSF6cTaG2YEYUILhpCg2XH4kBfVrRYybeKcVRK1autm0eI/tV7/QQmDjJaXkkvJ
# DATA 6tUr8O+1q2u0z6EzLC2NerJXq9V4AUl8nzM3uyhC9bvt5HjYgu6wXgaqP/R80MdELJgUGUEbxyA2wTwQTLkGd6zB3KJIoWrrczbn
# DATA FlJP61BjPBKQtTPJKIN1iE5HPNXURxGDYhOqfs/FPKxx5JkoGH1lrGDaPccxn1RoJs5l9KzBm0ycaRZmDVtSDSXO0rlMGex5Q5y2
# DATA OjFehEjqYozj+tamFe7WacFkvoMHM0fdfn9IDJRJob1OuaMQcJwydi/TZOoXoTkFHP6N5BwBMltoFq8jonw2SYCgoGDwJfVy+KFJ
# DATA OZlULA9YZEIVWNOt7nEfFuzJKfTkrR10PSEamsJkv9MfbjJbirJbRBjutcnYaHPe4KZaUIfdVuc0v25jpUOz+C5CDsMssHuDqcJ8
# DATA 6lw3H5eDdGAfOgBL4RDx6qCqxUvJetLuHB0xFDMZ6glyF1jO+0Dxhq1i5qgc2BiuRUXCteTSYjJxDsekbUC6/IvO4HkvR1rAB7IF
# DATA yHPimw17H7B2QFpff85dyfqos14M/5+6cmzWrzg/1lW3e6NXjD0ujuBT1nm/gs3Zqkfv0aa2SbgSZ+zvRK3cABIfa5zvldK7tccw
# DATA NcCkFXZ4a3h8n5NlNzDVgBofHheuHXEbYd2AGHLuEmVkJPssWSLw/xhzVZRY5n2jxlW9y6bRN2os7r5Rywdd1OtqKcJlJ2+8gdnH
# DATA Xm8kr+IaD2zCIMUORphwGumxpGVjAvpqDQaLZHPnLuaLSrCWl6qD47Rc49ZsHZdL59EDSOhEj5EOd4gw63qcYCOs3VzfXX9zfWej
# DATA eXf7VgU0/If1ZKUyo55dRg9/p9MF2bgOrKe5hJjPnXY38x6t8qOgvglypfzwJDttcc/h66WiZpVreYawxFutYQtIirEV6F2YWhje
# DATA lIJ6D5GnuV9CDorZyIDaQRqIYJ7Qp219piRzbZOq4jEugpwvgdwU3yQQeDrIZjp/z4IOikgoijB7S+x+peGCKJfk3jRGbI+T8VfY
# DATA ufvmzo3tza3dzTu3m7t33t643bx7d/OmW3x9a0t8GipBdoYp1W1v3IUmU6XGAlpDiaLEEhesIy+tBBvr+anEUVuv0pCqBUjLDLhr
# DATA LeOhLMJffvY53iIwR3Q30IAYP7UgcOhE7QtKK20gJgK4jLjZ+FfPfk2HcnGgSB/cqEYhV2rsHnZGN8g5IFmGbcnqqYAGSl+FEb9C
# DATA vna0nEqs7fAKx629z/nQzg0JVGLUUFF68uT6wl/A/tM0q//Pagqebv9ZvnJ1zbf/rq68+l/2n7+U/XeL5Cgz98ohmFLSoJkV1i1p
# DATA FIH5xNGysjZoYJS3UI6BkFNeXVNXaAhSv/v5AoHGo9tTt3Ogzo3QjUAVGWbqF57/6d86d4i6M8pOB6jfcYXjIWxJBxzxqGpFXxDc
# DATA rBd01RzAIIgP7H1Gjr/knM0W3KP2PEikCnjUXN9+89adG2+XTSpGBBxtcx7GNsIASP4tTsZoHTwydDvBkyJwOz/3sjpZ8IRYqLbT
# DATA 3NzZ3vhuyQb/dtDAVcpTzOUTS25jThNL6ebtd9dvbd6UXQUhM1w4LA8Vl1HQ1IdQLBb0/fMlGirYwDO4WypPovDkS6++Wp7VItOS
# DATA 5ju4W7250dza3nx3fXfDwdCnrUkG1OQuuuLnLtK+hQuOzzvPPP3rpM6iO0Ii0cJOThrLZ4Cekq8CTUVXvxBOxIxJUMk3mFxrgSel
# DATA NFqRMTvcMNqv0v21k0thc01J1WKOKJTEENIDdY2dWFlau0ZRu/fuUR4muyzGT/aH7dJhGe1hq3hLLkFKX155lQMH7bfK8wwHB/aS
# DATA NEWlxTXEztJFsX3SENQIKKQ49IxQg8kwTj6WFGmUPhScnTZHRrN0fumSeCeogFMK/giDiifByjXVqSTuF8+bEx8t4Dzrt9RY3V5/
# DATA d33z1vqbzjJWsc0cL2t/9TY/2clGaMDJ7e/f9gKi/dp0RgFiDzZypP4cdh3vCYsopSf9nAzyB8NOm6L40x66WZaddAH0DTaI+q2F
# DATA u+yvi3kucFVjxm5/pFX7Yul20r316t+1qn+P8PfmZ7NW3Qf+BYQ6Sdmwd6FBl6DzgsE35Jmk6KtXXySIeA1WqdFBhUTJy0pd2B5t
# DATA ejBkglDe37qzTR7MjL+gXZdt1yLr+/onpluhdtjrmGNjKVRc2qgeUV2wn0IValc1rEEtQ3hSI83Nnm+ojBCFKDJdsxksiqRAYwD3
# DATA 8FrZ5tS1AhVV1z8aZ5xCCS+Ohq1jEj50Ydhy9VcJTJu/Rg9x8wfesPQiLMft2EsN1RcdhC3UNq3ut3Z3t3ak5u2N/+3u5vbGzdTZ
# DATA dbTNdmjIuqKqBk6/tX3nzQ1kYyBmsd1C5ZoGZWJ9PDrpD0UnrSfpm6BQA5shFDlf/Xtv/d2N5vrWJu80oF6Qr3i0lB4JQS59D5FL
# DATA NQWzYUpasZd+rwray4PWsJ218Rf5eaWwnmpL8H/L6fV4ya1hH7j1fqJHFbUlz2qJpE4CGn6P+946oBklDX0df99glLMuBppXdIrI
# DATA nC2oiFbAChq9V6N/sdw1tKqCRq5MQ2JaI+N6nmn72lGGjGPGGAnSNLBP6Sji3ouPdkqqLxAl2qJb3To3gy/YCkcHW+rDtf776jxJ
# DATA 6IfDY1qH2AC2K6DZFYW8xhKik4x77+eNvX18gGyYm13i7tBTOpFR1R/022cwmPj65QY9lqOs652jEt59fe0SpcLBf8rnzqBdj7RL
# DATA VQwtm3BbagPMXfrmGA22NZTPS3QflOGJHmbyJ2uQGxknyJbi8PQQ5GCuqFwb9dmuRdIcCHNmuNi584MPlKWWrl9qNNI+nSzTSR0X
# DATA qukp9UrrB9Zr0aG3urig16xbBTyYqCQCyflhF9agIj6iR+z7ZKFExF0qN17XxKwOuxs8bcTZF1uDziIfhi/qw/Dydeh4Sdqv7irf
# DATA TeyBmKbLkQ5omJjr6rNyAB5+teio3HoXqs8b68Nh66zWyemvgBHk5TfUwbr8rclfeBca/5L7EtZTjjXX/iS8huX2lvbfYIv43C1e
# DATA TC9TlGZ2d3vzhopKUJWJdR0YTrlU1iYrmBffXmXZktiJ0UJ20bDmjxDFUFunsNRX7KvIOPWf8d2oZYo2h0oCZQgZEVOzcEIotoWZ
# DATA DxCAuw0VS3mnPNsXDJlvtmosX0cuQ/5LpDJAgYOsJCERRg8QBUY2HeArHIVdUQ5WIhIVa1ChkiHfsDUMujVts9xa/+5Gc/Md/DeU
# DATA p0i1Vqp/bTdDxb41PLupYkxKjC+CeWpVSkWiCOpylVXwo34XGLSTWkFFb/GjskSFK5MYBpyZBotgxiZQQr5PI/tBwxaf2EYa2X+p
# DATA lGNGjYnsJZkJJwPViwjuQWYUOguLVF6si7D670vZ8tMS/bmg1G2SiMayLhFxmVSo+4SulR1SJmkM9qsKAj35UffulzVl7mGV+wpz
# DATA EIvjvyQqeRAxgas9o1r0czIhOD0BhQYmdljSHTHaSnm+xgvMfbXKCJ7V6gC0D1J1MkH4tJH4uBXF0WVFY0D3YUKJwFIzCLLkomOh
# DATA nMm1r7jtVW6l593RP33v8aIli1S/fuPGxs5O8zuwYlG85fSQpKcz20E7oQGtoSQtRcxHvggsa5v3Wngf+HHWRhv7fdTo1Ziw9fF6
# DATA kp+0huz9kXCmGuBAZ1b6XeR+lqc65+pCDWLBJOmMo0lJ8jsXPUq84UH4ji3+tG71LI2seyhAHZ4sqKQzWJdpFLIcSjiWl1TIFDfD
# DATA hnGmd6XfjGCloC+iFfVHJ4jLX1CPm3pLdPlKQi+Z7D72wNSwJkyLoJT8l3Q+VzVWDh4HtUKw8Ri95DylqYLBOJ9M1A7CHap7+VP3
# DATA UhuZBhWG80uXFCtWkAS2riwpM1VOIf0qWhouXeLpm0SUZWvoDLCdXTGjdZyn5DAFTVcEnWLf4Rr/TCpJQDYVoRmzVfp6I9yzWy3P
# DATA m5y7bvYShP1S2SHewejmu7d37m6heUDrmqElCBM22ThhGgPv/23v3Zvbuq480f6bn+JYjucAEgA+RMkOHLRDkbDMjkRySCqJG0RQ
# DATA IAGSiEEAwQEkMTKnYmd6Ol1JJTVd949bU9Xd1ffeun8rjp04dux8BeobzV6P/d7n4ICi3emM1R0TONhnP9dee+31+K2SBYCHAXEh
# DATA ZU9JI4LLV02y8COqKCsTHA0kPdNIQauDmkK5/RE3Vx/gAC1raXmgQ6aeSR1KRovyxwbEecmW9WFFz60OvFJz+E/O6V7f3nr7web6
# DATA fmCazdnFULZn4mybgKKjL2iF0nVT81X5jjHv7cmkDdwLECl8ykC49VjmPbQTJRvzICvhKbBHJn/0+3mRFalmdAwcaAtQM170xLtJ
# DATA oXFTtwmTXCx6u1kNAePBuLTlMIJoN8Qfmla6NWT4BfylJH0AOTSwumBzL0WclDmLKdPgLWItIJMm2qsqh3dX2XKA7zViinSAnGqO
# DATA RYESCZD3ISrN+AXiCc0UWZH6BG2W5Au4t5tedZy69Wvz/+ewz2sPA8q2/66srL6+6th/V1a/8f//2uy/e+eDI3H3HoCxEIJTyNPG
# DATA 9jwejnsnPcyq2zbT25ALnsbgR/kKBT5MKvR0Ylh3+QmnR5XG2OOjwaQvvwCionhDflXhwNdqQ4YL/1Wsxd+rvwsKyr1H91o7j+4J
# DATA Rt/a2H64trkVL6zt7W3e33pY39rHyAcURCBHzTj+UeGtKrl7NKKDSfNW8S3vdfzhZq1y81sx8LHKQ7DoHfXbSRJt4Hako0afOio7
# DATA gZgXYoiD4fgMnJGYY6Xa+vjwNa/hxBrZykdvR38b3VleIb9KdsqCXMEHycHBa2+9evB0aal88HT5+ODp68fNmFmYZ8Uzux7TQFus
# DATA Wufj0TEjMI827BH0xDdGGIHRqUr5nLYExk0hcwGie0Srq7eD5on5Bwhv0ghVJRXSQxXiXmfQjtV5Uqz0IWcsm6at27kVEc8fC1Cd
# DATA FRasicOAogH68I/tvL0HlQDQBLYFVt87aM2NK7GcMByfeAR/xcA6lNIMXCIhPSGmZdaf0ODnpCQDFXW/X3CSUosds/RUesPeeh8+
# DATA iX0TA+rTeFLkq8RY9cBwxPRqR+AOv4UG2/1ES/wRrX53ly/kL8W3crV3BarnxKLSVtWolpebkowpy5ycSLRcIfXL3+S69KWrCizL
# DATA 6hItSyWWlyv4TldAnbDMGv8iD3yt/PdisJXWfys3b4lHi+6z4k2adsglN/9IWYBDKiGjiOFwI11qRhQ0YsltZu5VbNzkZoHcqny3
# DATA 1JAjwAjgSZ4+i9vR2ttwZd9/Jw5sv+twA+I9CsgrW8PJ2wD94mxV8K7hmaiGHFiVk4May1fqX1SY38FoaWU1ukl/jF8HgDYFq7Hs
# DATA Z1PWpeb3HVpZCV7M8q0vpn1sT9quz5AxhFvRctHcbFC8aA/zarTF6wn1ic3wXUcigs3RB/0heabY20H6qlRUwDMw1vfiGd5qP9iV
# DATA RLm+W1/bn0WxJXnnSKOv9q0U+gq4paUSmyKll1tFT42NsiTE0By9x22W+BmMrVX/oRiu8X3rnqcSvQfv9gYnm9vOFk3p36OdjbX9
# DATA euveo713LU2nfOW81+13mO/xaptrK72SEKsDXJKSAhJjpmOSIk0Cc9HZ1zAZD2Gpk64EUeZ1oZTEdOnTvrW933q4trV2X6mOlL4w
# DATA I/O4ya51bnuPZ+ufLMatW7DKhNHr5qEYkL8wcXkI+ZJWA4GhjDI2ZtaCyR5NBRNUzCBBUupYjr5TQ9aBPxbh2/LdNPHEqYsFdDi8
# DATA A4ILHdDoqLRcWl55Qzkq2Z5X2GyoQaMxHm9a1/ln7PwbV6QXmS3+mV5WmXSwSoKA/4MhFiDy38WCRprDui502nnsIqWHxM6a4i+y
# DATA TbN6KuMeAkocyWAsClvQ2Kh4KHgmFdOS8mjQCyHvZM/h+vbDne09R20b4Cz+7Y71uBQ5I9XzxaC6b87mtTgEy9mAyQJ9HR5j9hTp
# DATA H+n7gmtKUMQZTFYRtLzgiJDEXZslnjhULmRQdHJtso23JWnSSlwhfyBbaaMZasrymuV6guBgbksN9cWuFyaFUEDQ/c5LOG/WFaDn
# DATA Ar7bIOzxpqPuxd+kuhuvEfjEt/LQmsommnJHyAeWIIRlQRK6vXI1fiAFII0FydyTJ5OpSFoKRR/wtk+bTak1cOf2EgdxzBWWkWvi
# DATA /KNuWitpMDASjbvoOeModYvWAcaVpLciseW4YEPc58CrhG+JNcHNlouN5ablfC7B4xpVuPyBp+INUe5GfMOgo59MhygaUMElM1lN
# DATA Rz7GgRSwZEmKrKRd7/XVq1BeCLRV1QV2lYZoxSVWr8QmW4HfvhPhtbKANclrJHwxs5fHr8bF3IzFvhyaM0fdXK6KdpsBhYUsBsoo
# DATA nFRxDqIu7VWpfMKIRvyttlzEyTfm2nTSYrKS+UcKs8hQe7pgDzQ50p7xj66mvb4+jUpDaIlpONUkYSSel5cj6VHl7WC/f3RhkYl6
# DATA rdb5KNP1Vcge6YECZzNsulNCAnjDqT5kgM3g54ZfiW2a9Vs6jkD7igpoaLMadJOQ80BlGuKNpvZUMvMCWee7fMtVoi7MeawzKcrG
# DATA SJuIeg2WnE+6qA9kHXeFE0IUF8J0wfmuLfIwWqPqJDiCSjshFYyAOHEYg64WU445bSJ5VKgK4geSo0ocR+ILh/FZL0nQ38faTM9i
# DATA HKwQ4XjQ4qJCoYviEffstPtUNiAzp1L5XudC7kNtd+CwFcL0qGEIACNpwU2I7xp4cdK3BX1H9S/N1l0lZXdzWIG6kunUK4RsVpuD
# DATA UZj8kwbh731jAqkFT+diCnNYiWGuTroTfojXJLkE6CQ1QsiTXbkGFyFtC73b8Es3oTrqUEOvYzO/xPjO2tb9eoix6x0lG6c+U2Iw
# DATA 55lPfZa4ezbsAK5cR8v/V2anWazUyWbI4uxCmmNMBnO8olRrdFa+HSSkmZLuXEzaFYWzeHGIH8u7Y4pInd719JMyfSyV0XBUEM27
# DATA oUKe1Bz09vPrw4NCyiGp5VUyPNcBiSrx3mOfArwwdqZno0S5vHUHCTgTtZOjXo8U3xClByAltRWZjjyH2yI3gMwc5v8wjj0HhdBB
# DATA invgFfsmQdKLEvQMUZntf9BYyjKmUh930KxseohBOVibt/a0653iQGZiSmrK8MdvL2RRkuIjVxoQ9xv+qDAccMnlpRF/vE6FVg3c
# DATA uKAKdSK/Qjdmv1HJ29Td2XrPvfHL0nkOFpVETCoU6UGyyPpBcYcMZRUpw8DATI7O8auFIpzmVkeoHltzR89eTqXL9VICCFAR15aG
# DATA rwPsCCW9SEgjlOJYo1N5nbUHvWOQQjjJl/YwbFjdC+btkjmZ8CFszKe49JwVDLNImnqQ4Lnl+PHqXGCOJGZUVDRFplyNXHgCO/a2
# DATA pI657mB6hmCnBUk0euqaThKyCbpAG4oPX7uuGyjoQ7cYbiggshrkEzIB4soCHRnjDm/QeWQRo9GU+UxpI0xZhTBNMKI31+5pFBay
# DATA a9eTOftNXiqZeM7WW0ojRjvp1vEjxAF6ayipYwxu6ImQm7nOeZeKUJkMzlVNkxWcmc8+6NGWOx2Qqn9h/oM9NLe5F0cbVw2mqq4B
# DATA N637wl8HFLjl/3fWO2F8v2t1Acz2/7u9fPv1Oy7+y/LKnW/8/76Of6++sjhNxouHvcEiBE2Mzienw8FtiBLbHk3Kgk1wOlsIHW0P
# DATA NFymh0tqQUcCFqfjFcjudO3xCfrbLSivwNE5eeOBJgN2rvTEk98pkPencBt8aTdADz4GUhVIJBnw8pvtF2h6ES5cOXdXEIqm06Up
# DATA FSeajvEnTtdvHwq25yMhrDMAslalPcCSVsyXabWlipTVuEIBS/JWKPOzVMArWyxkS7xKQAsSsAx+zV2N8aq+C894VYZK6Fc9W7Kp
# DATA g+b4fmOINQj6t8BITttjxCNZUXgk+MSEJBEP4EzUGdvklVYO2b7hptsDFHqDmfrGynrDw3Ftu7PxKLjtYnrj0uCUc5HpRkpWJ4bT
# DATA YLtFyZ56ZRNmA5D4RpMpTdj0PGNWpN3nyFCm1Qy1GnepprKC8WBr/LcUirlTxvkaq+MwmOqR2Jk12IXmDaYocXJkOE273xNiUqI3
# DATA mht0lnBEJQZeXhkshR6rWFoZTvFS21lqYTGzEOqqpf8oZRmS0Q76rnOzIEfDiCE0eGnshFgop8TG1h6ArBhFfDycLCyW0uyRvcNO
# DATA sZx4UUPJzsEf6K2muv1L1TLlcCOndcsp2rrVXIcLciroyTMH9OTi6wU9yeFISM8Kuusl21mZiaqkXaXBJLi6etsZcE37XeNUvbFU
# DATA TLeeqFRFKdyC1o8S5E2GlKS5gP81SAoUZo/FDACjtndricO4s3FzSsHfsRXqOYc71GxCsrdIKOATiVKxThk0kWKp1sYhjrioRc+s
# DATA 9kTnMDqN9jUHu8kwWw4+EC2+vbu9td+qb23IZ2zifYz9hAz3F26PBtyk1ydlIwORrmVECaL94epscMEJOky6PN9X4KiANi8kMwzK
# DATA L1j9pGZejTaQZUhMtIR9v9pH42GSRJihQAV7qxC2yRABz4/QtxKTPnJlPwYYfvhJvsKxtoRBIJ5TEMxhFwRf8uXsED56++ywdzId
# DATA ThOOy+Uo2oQ9meEtqaE0JwMC5PEHLG88qzE9UsB7+HLMkPwFIxa/YNQz95ql/cP+ITU1yInBPVg5zlgeqmQz0Z0KrFvIyqICj/WG
# DATA l7SsZjdjYx2HUQls12s1Cuah7kiY+4RjQj31t95lYrkU8pVqBFgXgGY9TsfuCrJutTGtMbJnqYRTTzxOmRisskY2acL7b0EaAMvv
# DATA XuyWaX+ilYBJl4AVRTe1kVqj15EZjVsxM+gBLmgOwWYTUwxaUud3EUxbVTV8MkCDH1ZZGXOhKrnULDUp0ePp0bjSGy72hxPwo17U
# DATA 4cIeHIzl5GJMApEytDVjZcddIYD0+B5ld2qROlVeVp4/VXssqElTrysRwe+kFfLs/3wxm/qg8vznJ7qN6S+unlkv8Uy6n3TPwEEt
# DATA dId1IsgLHviAxCOQ90b1QAXOUyA5tOEbh+UvsJDQAk8vELDrZgiq004HD0VnlwHxS7Uq1GZ5PLA3BpXCaOZaX/CfThsbrsoRZXS/
# DATA qLzACSoEgo2F2A2JLlEaqRm4G+KruyfFo0LjpvFSkwxhNYodP2qPIItYazidjKby4YRwp2rLbywppsnjpGGBIlRPkJFblGP8Sfy1
# DATA 7hTQtGFrAxqWOZiieIS3SMbIhI9TlH8ZCCWZDOkrwqFIMBSEeLkAuwtDpxjeppR4Bn2/sNeUnhHjnQwgnm47IeD+gp3wKIb8btOj
# DATA 08i4MUBGyBc/u/wIcJKiyy9ffPjiA0wjCVknP3rxc0gKGV1+JFNKxg7UPLjQvzcQrCI67rdxxIzg9AGm8mWpg1+W0E8IzPQxNvv7
# DATA y08BvolacTJR+m1BphBwvxkC7Mmg1+1ggwY8VHT5B/H+nzG/5T8BiLlfx3p7wBCjAGIkZRzuaKfdPUPzWMwPEM7KxJ/6JFQn84g2
# DATA uzoZqh58/zPMffwzzLz5IaBdiZkJJ/wUPwQmuuisrKJGtMsCMVKGQqJ/MmQQBQiypJ/Udbg3kEQkHwGhMRyXCb4lJ+DTtK7+OjJJ
# DATA 5/J57CYJlRcKP81s4Ti+/F+UAlpMx8eXz2VrhWdqy10UmVz+gAhf0LFfYKro5wCMX6JefRw987bvRRUewvgvKpGZh5oB7QVV/1JU
# DATA CC8DMhhkPH3xoe2MqzeXYBaaS6GTCDCcAmH0oIrFdM3yYkF8SBnHWSsUFAKGXl+Dh/Xpcu3B0al9Y+TZhtUtwPQ+x7SxkFr7d7PR
# DATA 0VII3VKhNVx/mZHVJRn3bHNH0oNh0BrOhR1AUmyas6CKSh2aDG2EHwpFy1Tnqdfs4f/fVt7bPyoO9FITwdShIK1KkRwOo1nRvi+z
# DATA Cieo93RORYeVGJVooiEFutbDiuMO0nTjdCDQk5wOgrgcoytrIy4f85vwW7HZlFghbL2gOKUWWQMZGguVhfyIDLwt8kJUabA512no
# DATA fBaN9bvdUY2QueGjRrEyN4k2PISyLEAknf62kApUrXvPG4lkLQ5TMit/KC14Ol7JD9GCHeZtVpSeuKxaMV1SPapaEp9L45nBU5g6
# DATA peYzl+JCWpCNLS0RwTAEWnyTSFIKH+XyYFhG1cAI0xWoZwARhnwI87nS42NwTcQziz1EYIVB7HKNFY4Yt+D45lmu2U7oDd51Uvfs
# DATA P4ud+lvenHRI2rs1kNAkj8CyYGLiIxfVZF6sUK4DOE1tNPxZEPOWVyxY7CodQfHwgb3aiq7KPACgxh+bVtEGp5pvyiuV9Su6+sWH
# DATA 014fhB/t7qffnhMOzNbguYBgsyHadMOkpZZtOhX3LaU91NwbVtS1Tqqwy5BtTNQfuAVeLFjuW7iQBo8q+p5bCG8JumlpNsXMg9Jy
# DATA WplOjnDJj+FJIX7t3dfOXuvsv/bOaw9f2/t78m0Len01qm+womkO1yxEfIikRxg4ZFEUKu41mkd2qaDZIwHDCGINzkkpsqD1q3IT
# DATA QlSyGcxZjRSpXSz4HiHYuZLqQXEhy5GM+k2kL53J8r0pzRX2u/SN+Z3U2lgzpZ4as2W3YSTPMzffk3bSGhM8p6hQq8AkrqeRK0Fd
# DATA zFsYquAwWbrFlcttuqCVyz+Z9jB9rppvySzdoCazXs34dAcCjN1CzNQ3R7MmgzmbGhV7vBbCaCpsKQdksHVi8JhAxLRPuZFEQvdf
# DATA ubF3SkbKAwMXVgq53i5lc7+Jb8lag1bVcV42O2NCzvpYmWZ3HLTMFL/IFIKx3ah0tWnWkwA+bMgE4jisylpdRUyQgTeCNTbNWIKO
# DATA mO5Rv30kmBgAJsXf+pbj7Zdr7CldM/NfmeDIgTknXarCRuZ1NRQ01XRVjxY0yE5DK1+d6dZqzJXDV1QlAQwTb6vNkOQ9VVaKnB5Q
# DATA 4mkxXCcJbc6U2yR/kVPjzQOMoDdpcaclBzeWlqbIl9yLoZU14QOdeUPDhij1OCimlmyhHLtR9C55qqJXo73JcDRClLQTiUSb0KNK
# DATA tBZJ5oWJtHqJ6DNnl0XLkriLRwhaK92pxAw+RRPwxr2Kt7bUaaVxQ7m305WcXHyRMlQAhvimoIxyhwKITaaKetYGvY4eN3CB8w8B
# DATA c7sbr/t+py3U1UDQT+HuUjEcsB04ldTQrnguWU1c61HkHnk0Y8/88KvTbruP0dvZp9Q7WMx8AkWmSdidOd+JR4ZE7gCoa4lvxfTk
# DATA 3LUnpNWfZr5Bh20y+QBeXPqx4R0YWsDGOpCrznbq5cvTvyjNKlyDWLeK4Pqg5PgClHuk/fqS71h/QNVernySM1QmcdhWeSi27nuh
# DATA ZZJrXxN7cyBnHQPyMtdPrjyp2Dvi3kbKcsGHOmmL5kzSv8+8TurcBC9+AbrGyNSMXn724ufR5e/gzomPOBdBcAZQAVJYyYO2HlBd
# DATA fYha488vvwRtJSiO/wQq4y9RXf4xD+A3c61MimYiB/sOn8GtfvscMniQcub6dSrMOW7elHcLfUS/zYEroSFd2EKNLzqYWi/8bPnl
# DATA pMQJyCoYilYdu3TI5j9SNSqvHbTjXDf+A08s8vYnRSFcLQsKcmucYOYg6axcWRufTIGd7eAvBWnkFGOvtVri2Gi1isabYGJstfmV
# DATA Qqy0/ATzD+qQGpBJcjTkRACJEFekxQz1lVKOIK1nt98hLSeFbZH4xGZZ+EZWP7KxseaLsG7QHCft7MhiYxXgVIYrCnyVOWHQ8oxi
# DATA E9rnMAHLdNw3NX7B4ZVRcYC9zJiEchnDZiD673zUramEYWhQrMl38A+8lehbJXyrGMZJwUnV3KXJzPQOTkvJdI+wOAAWIqcvcZo7
# DATA 0h3+aFi/bb8JpGh5jQr3kdfUkMNp6V0+hK/SclmyFD7HOVMBkmwsWAL/W+Pn76BrLlfveo94B6droKOD8gs0UAm2PxefDSqraUCa
# DATA 26iCqZpqkIyo9w09rGbW0nLyRZOnWaeNVPubhalqutDhZ77J4WfLAIBP1F0CvylTgFLya+ppiV0C5n2xaC20e7RaSAGtFjCVVisO
# DATA uJ4Su0n1klSZOb7XPZ+dlwPMCF0H/XUMbkbx5b/hUf4Jnd45DUKWFRLsym9GAZMpq5xLZBjlHEWYVhtO9C9f/AYagcrIoAqH/B+h
# DATA dmi/EglKfM69gcRI2PRH+O4HaMlDGU7IBCjSlSLx2geUaAl05f9o5AzHnn0KtIu2LGwTEGjhtlmD8AxyGjBI8ZxSIhWW/zoCuK4z
# DATA /gsvqtcO/54d/7W8dGf5jpv/e2Vl5fVv4r/+Y+O/djXMOybq6I4JgYO0+178V/KmOJwEszzsTSAVl3RyYGkvyRcD5qPGy+yJLfZP
# DATA CCPFXz0iDLMv/sXHh81lRsY+huM6NRa/1m2pxG4lw3nPlJpKlhc8y8s9AKzoTc7JgFu1IJ/tGPdCfLAUV348BAd6iJ6Gi8x70qed
# DATA PNpNtWJsOBRJu2uxqJGNrDj5RnVltalwpY+GY0BQ1TBAGISuPVoprZsBh6DwVT1rUxJL8ZNeygQgNTPCMK7Bbv3+5t7+7ruxje9k
# DATA IjtRvSf94WEhvimxXS3PZOkREmh4nsYNjwFLULODx2V7kGwStTqBBc6TNvc+tL++vbvhJ2SGmjKhaNWa+Y6Y5C4fWDoDGndBjQMe
# DATA aVca6WSvngcmNCjKGhEhPuauSTM7pAyTDc0G3fVGGswoTq7AT9qPu+WgPZTgOqAgAO3zFgt28JFgT5AnqIl2btj+7QHhdcFV5iLP
# DATA GLXA/lIDzb4KcG6IQe8nCCFlYL0iBUMgAFRmSPpY1MxbZBMu2SksFEt6JQxjadL0/vY2wFe+i0S9Z7tFUR0ybpevozYGGR6h7U4Z
# DATA fcy1i/XwOCIfUtL7n6FtgLm3DEMRF77u0/aRpFiZtI7YsAMInrURFNG3HOcyZEfm8xBv4zDDC6Pt9F1ig4UapQPUoZufCWGd1h3r
# DATA MiV5AyvtYS8Z1Vs7ymvWdCkoGRsuLl54/AtfDkZnGEr/XicxrBeWUSHFgiHjH4p2gMJAUHJCqTfuynDmQB77dvkYgoafLa+U7q5e
# DATA xGHHRKgpLwtf397aX9vcqu8CZmd9a3/bPkgUIc9jRLkJHSAXfjE9pKfTF3wxH8MnhO2mF2AxheNhMGhvuJhZMKQfV7EiM5qYJ6Tk
# DATA wo+KRXkDmZXFtYx4ixQrhz4d5wiWCYTFgJc+TaihQpFxBAahan2UsRS5YnyC8EBGlRXIbSeIwY9LaqjqmmYMp2M4CChEpB6kmAPo
# DATA 2Zx37pF/HpFrmQoYj0NocsExshNjisfzQgjOBj1M2AsA/rCYn1wEgQX1pg2o/MOWHzNlihObHMCx9nOoZKPxcGo8cdioLDTBUUo0
# DATA 0gYZHG5iOzzUlGjFoJM1zVTKOLxUoqkGTO9oU5AOmGcHgEySrKGnitco4zrAZU7bw6Qic6HGA1MJ7EMQYl4Wlrzbk0IxCysxb8qU
# DATA QihnihlrSjNDvvfw2Cu/vLS0VCxmwydmT9D2D8QREs6VHPL+zZGbuJgT5J2YXcOWA5uWqyGH6QqBAB3CLlwpg6pYmJksOZd6NiTD
# DATA LCw8qN9fWyfZktKc733F51/eI1BiKLC9AwN1UUy1gBR4KCnZ5XRm1xynlT8TEiB4OhrhZXlGJ9J6SlshtYc2YO3Mns4bblpUWBQn
# DATA XUNZ0xp3hdgHdwXpGlGV7ojSaSLbA6/oS/caL0D5h82AKEgP/Hd8x5SNF6O9wJyMZ2ZWW9q1w4BDyMhUlyPCWSmwWqYxjzCjpUTB
# DATA 4c0aXsYMwzA8ddLSouVA4HFRmXIK0hpMRwc5qVTFdqhT0U+UEyigjrQ8qij3uHrZC8pXfDm5ysXkui8lbij8sfbXsYR5Y6OQz5rp
# DATA 07PZMTCs0oCfAlMkqsqBMWCTs/72itOLMDyPlgV8B51Z3VN7gFrudUw8Lv1rMV+kepDH5/M9u0JEuslBHcUkHhb2/kyR8WGOnU2Z
# DATA pyuzbhzebWOOm0b+W4bl593w89HMefvwbx4wp8ZXh59RXgG6TYQBt69ylTC8w5WWcVyYeblw7p05rhYvea240pUi73Ui51Xi+q4R
# DATA mZeDa7hjzH+/SPH70+SxkPMmkv8WEkAJMZEk9JUD81+4umntyCV+FKw0TXAH37duJ1lX4hiqMmfIlRfXC2FRUtMru6xRLUg+67oi
# DATA mYq19UNqSXDV3TelNa2ZyiX3OTgjLJ9IfyjMP5olXiA1Pdy8v7u2v7m91drbfrS7Xo+tQFvpncThRyOCuNFMXaytLk+P3PUyuf0I
# DATA 0mwQLJRltMTTDSrXenQuaZsF+aFH6a/UcnDtlAnA7aTSvz3c3Hu4tr/+jm9BBN06ty/4MhI3HTDS5YpWhxBh86+++6BkLD20UfMg
# DATA WaAFeU9EVzu2vsi2UQfa0qYZC+vIz+hGL5mp0VMEoRWUgnCV8gitdKvdsOlpxqqT8jLROQzcsVQ9GcexQGXXOXM3QOI2MiLXd+sb
# DATA cTpuaZ5Lk4uEk2fW9uq7399Uu/BVFCiSSJz/aPYqEzKUtHzRaZ5AHJyYguhwPHySoPJ6NJ0klQVPsmkEIpduhjZO00snGdKwzs5M
# DATA fQUTvisQpJxVUgsjHsiceQzQ3BIyORABbQkfaTUNxMO4aOqR5ES21Rn3GryfsKcsWMnvBNlibgDOFbDgSyppuCLGJNecnLGuaz2A
# DATA 5tGXpnk8cF8xrXMWRa49vLd5/9H2oz1akv213fv1/Xi+HIHG2HWiwCUZCO/xLifXFgoOVEWMIXrVQIie8gTQViR+hHe/C+UjMwVB
# DATA WIgC3N5genao1BlosUY+EjEwGmOwQetvKlgRiQg+6o4BRyFBTCFEHMNNiVFsoDFSZmvwOMJs20okxx5w27m1Ev9JlBGWJfA6tBHG
# DATA tvLsikZjzORzBYTBDJmgbBUhq0pA7cnRyCgFq3YI+TIHJxq2d0csn7h/496CxYUecSHoFH9MGDrYMsyJxkq6AHh/6U5ngFNCiyYE
# DATA KGcXaUrAz97xcRfVM5s7uvYzCLgEsM6ojf2sRFt4QghxDui4PTDcFSFHaBfgCoNMwpEhnf2ttS/e9p6JimdoINIbmKU+kAKpdbtg
# DATA LsJnpCN0GD+ih2dNlfRFB13M7KHxaioP4wqeKZ9H1gkoh0dn8+lavVAnTHrnB56lXfNnAlIpHcBsrcfF9QjQr0b7gk+qBYENRk4+
# DATA kq/K5YPz6nEXWe84Oe2NALF2QHBH8qLVYfxJz7IUOi3MWQ2eGbpA6OTIifXlGw8CGd4hjqIN8bytyRCpxSCFnGYCvSmugDS6kILj
# DATA qWw/bOypuNYflfw9nJI+LaF9jfy0jCfDsWOrVH15ZU77kluVI2drRPB0kNEUz8JiMYvXBQVRZpiSuouQXfgK3nVEeQHI/VnA+PzQ
# DATA htnxM5uZWSWIgumxGR1Kjwr0h7KjUq/MXMl2TFIef2KA7EE+DXmjyNvX9E18CXFPj0KKedIRznDdNc8oKYn4a5kVZu/e41z0Fwaa
# DATA pFYytm1OK8hLmdq40StE+RPIDFvA6SplOnW6liHpYe4frv6lx7uke2lKpTQLz70t5IeZk1+t4fpqXLpS+kCvhBrWYph0jiihSTbg
# DATA yzvryJdeooazmWfc0FAMFrHaKDFcTxB7xpBwvZdQtWY4eaYjK2BqXV2QH4OHiMx8bI+ez5xgj2afPDP9SXJ5kehRllSH4umg/bjd
# DATA 67cPCWQlTtNHX8t1Ml1NTf3C5InUwZiDs8Wjw+Gwb/qnqytJRn0UvVylcTaq4oLXdPzXsVbdTf1TVrXa/yeV7C8CIKnqFt3unDMk
# DATA jAJZXpGYJgDWwDl38Yg4Gwp+Nxz0jjArN5cnyK5TALT0Cn1HVREC0Qpvl7m3iu3nb98OHc/+3S4aePXv/oYpamljrEsDIdnIFd77
# DATA GTsTanPQSoLQ+ClDsurx+2Hv+4xu2MgdWexYY4FKKIxM9eraxrvKR4hPVUuBrcLJtc5aR5hr4Q5xDkx47a7xSHKz/lBcp/Prq7d3
# DATA 6mQNsdXW+fTsGu3B6rHsbUqPKGA5SzIB1AdbOHEkkqbdIAbhU3sSGQIbxQrEYY/izfLSkkKcOBr2h+NAtaad2CC5rL6qXjBYhUK3
# DATA CPRRLpjU+RR9UcufzVdqvOKmoCW5kqQqFXRhntKGqm8ibiyk6QMNnlxdBW6KRtsJhKIAumJvIsqxOhCgqMCE2B2Bxgczl0pl3yz5
# DATA 4C8WA9aGftUYpiFUV9OoErhyycIz7Sxs5gBtwd7m1n0J34qae6XvM0mR1V3bGMcIlqtOuw9GIhY/wTSIiJK4ThzWklQiqdWdnLYn
# DATA hl4Blp5rxJhRoAJSSZyAKgz1DJMnw7IkCJ3RUdpa2jIZDpJEhXEtO51zhGpO1RXAXWldFiNRRfSqRRBnNQDBFL/FUl6lFbCGRKFs
# DATA 6lJuBxcaIgAdN12V4T5Bfv7Ms2xzi7arDLo3yV4Gwgmt37QqgLaNIzaZV2qxn2ij1dxLqLgaRs8OBrSbMTsvz4l3n6zeXlpeOhhc
# DATA mFnHz4biUkrJlWiwDR5Wk7ryWJD/mTV3uCFBcc8Jikxf2RJm62NXXqoAkFv4RAQda5yagIjLMwgNvkGggDxhdq1I7lzvYndytIjl
# DATA FjWBkIoOyIGGWDRTxCiq0Z/BdYWGZS+hhj/GYGLBu2oyDTA0LtdFs1tVo1zyayEyTQm806VwzgU08g3YMdo6pZxkDLI98lsmMutC
# DATA DUmL0p1fFJ0sWfymdZnB3EjtM+kNZTKuQPbuFA72ztpea6O+U9/aqG/tS34mtTk5IKPTMtRTbnojarAcRjsOZ6mfA6tY3VXngCF2
# DATA 4YabOkoVl0svVdXQ/tb5GIUcYdN2n9Gx6DgHbEjBvYfizikucG+yx5I8JSMxQ6a/+qt2Bo+IJYjoDDKVkXIlgWuAYOTtQWRMIp7D
# DATA Wmms+AT0uok3wGPlNNUw8hCZ6wCzDtU0U6uRAg3UEg+G8fwIyxrWJ/u1/OVnwzGnvmkDMtuQa3Tupobk5lMDXiG2lxz+2/0WdcCN
# DATA yDW6VSQLjvquPBSdPEqqRhVonxLiq8N7s6rT99VnQBVVMzaX95kOyoUSF8XQ/rlgfzBADe1YsNb/8RC3qSSSG/JWs2PMJehAnRQM
# DATA 9KIwqJeDi5uyOzJIWeLmYtLQWGXw7rbYUctF7lProGI1yPOr0550PSIMdifkT2byXQ14yLV6xjhv0YNabH/6+X580zsK56yH0lfh
# DATA 9QFDxv0K+eTOQfFmurUA9RdzGR536w+3xd0dtQrr21tvb+4+rDvgG/bmrjqu47Tf7TPafsNRgh6H5aCQdzhmq/SQMprWVlbyq7Rt
# DATA cprLTAgKt0fqZRS/pSFcPuXcmSfdlD6ScT1nU0bnNGsopgOAGuUlyylmJlZxps/zZ07ZGsFYWZU11hJaADTSuU/FQi4et9WDYmpc
# DATA LdcYICW/75C9FmQJJGyTwo2fwSDkC7nN4KyD3iOLmP2DXB9V7HWahpVqnJElgyuZwBUElqIQNFHLLc8BqS9m9X4AVxWCdoiBhrn5
# DATA LLzV4F42Wcg8UzFjf7vyxRytWPPo1OMCBKeIJoEmjFLTAV20vdgNuszY6AUcSOQZvIKRVJmj5JFyvgm0Ojg26nSfq3AkxkzF1vzQ
# DATA uJkhGSZsbjZkLsykC5NrhhJoqlcWEdAldnI6ncqj3+CUVS/tl2KMVfm2DY2UBsahJeKc0rjtNeXK5YpEXxIBzPT590X1ot0OK5pM
# DATA PHnp9S6rMeIAQgg7CvLKKmMqLbS8brqGUrYoM+o4bS1LzKm1QnmnnSTsOCoJgsEC8cJzJL7DTIvvqM9BPMEjaRxIxDLobNpKnZzh
# DATA n+zF1HoeObn8MorzLqzrmi2zbbHN1QruyLcrZPx3ZLoyi25D9HfshoKQ49jgsaYT64jhX6x5gGcUEQbxV0nvp93ob6O7d+7cvjuP
# DATA N3p96/uGLKSdUsGToweK6H5hHP8oEAZeKxihAeXmrYNK9vfityijSZa+DmJJKg89xCTlsFmzHDbNZXIcNO3DizKmEV3LfGDrj/b2
# DATA W3uP7u2t727uYIjQbv3RXp3HBuoQqlowjoOBsui9XDgM2T2dEBgznp3jkiyZ3S5e1FKxfOSnd/5Pa6bJoVqkZQznogvaVbJs7Awx
# DATA oYE0zQtM5kRbuxMtFYaJ3g0YL8oYLrqQ6FA79vZ1ff4o+PXloqjz3TJTAuRS5sZH5ODONGRHmg3uQNOBoLR3ghUGlRNJY8ZIxB15
# DATA q77OG/m/PtrcdW/LaX3wnA9gaTp5wDpsff/cWQvptWDOwkyBT0t+N5+Jq1ZV9RkvXoFEWvaNMQU9JJjD5eIiI6da6qJCMuccG8dz
# DATA HpOTJQSO7njSYl7bYsaa+JHJxC5KL5Fs0LXmpE+8Zx5wmc2F/7J/JDSYgJpGLh7lIeA6k8n5eEQT8X2qDYk+gA3vJ60OvMebZWP7
# DATA B1ti42/UW/cebK9/r74hZkucdCCsY63gPw+mY/yy4NJ5KLen/j0tu2cKxfh0odPqycPdfS9QNDOFHx2DujAfBMX0DHFzeQKiNGbu
# DATA ZpqgYskdiuqmkWKOD9ir5AxMqz2UOZJutjwotJ/mSzSVx573F2TDy97dOTbxV2HVurqVam57WJZV6yvKSvgqnMWU8TTpilUUH/rn
# DATA b+KlzwgnktEwSRfis+nXYb8P7UXkUFBZ+E9v8wlZtK7Plnj91sErWievx5ZoHf/Xbvvyj96bNwvPYtcUJpGyZ51OyDJ9oUZfucA5
# DATA Y5ZFLX+2yqvb3q5gV8i0lH3lebyCTpGzEk+aTpHz2a/mt4u9jLkmt9HCz6qXoX73Qyp8A4JlL7N/yzLAceXKsIb15H89zVg414Sn
# DATA mBgNOPmXMJ5dzYwkMwVyK07G5cy8e9dhH7pqTr5vbEsZtqWvO2FhKqMz8xUSXU3HtobREfR17F8KiieVSsXv4fAL6R3iaikLbnNF
# DATA HX9ouJ2HbAf+jQTBIJSOlFxia+SUMnx6XoslsEk8G7kkJ1wJ41KEMCkWruvOmGvqOSTSMmTYMDI5oo6BEdvzUGkPjk6H49lOnBub
# DATA u/V1QLBAH5L6w539d3UcZU/CA8xhy7CsMkqqk5ASxmCEyI8AcUUDlBXbeYk+o60EnHZVjIwiHeWDmy8UZnf7h0alRJJGeLuMVQ4H
# DATA Dtt9qWmvdjlSt760gW4/XNv0VJVot86P4Eqa9F5/QvekPsRO10QFFcaTlhdPXkW0asgVlXG+aFEzloiBR/1bGPmZY3f6yXX3InPl
# DATA JPqCWLm/E9TRqv9wc29/L/a2IqlumNWkq16I/Vl6l96xNXyfyk2P3zUdUzPuMk+M2uOj097jLt9suS50u42Gg6PumzIBvaFOezWa
# DATA DhA4oatb7EHWmPaA4zC6YEyhxDGHY9j22smX20tTyaiOzelibVSdS0fjsYVskATnCbA9EzoiUM1VkbVcpAo8J+SkLcor/NRyBtPl
# DATA s4deIjiu1vA9Yyb0y0en4sUCvlfMwAC3UrmJInx0aP19QFFfO51MRtVFDfRevb1EoW6hwrDMchtUxhomOKRD8i3UJbPfFiDNMzt+
# DATA 14hOrIJnlaD5pAx+maMuBWcKMRXVJ9WoYbmDqKaKjuI9HiEukCh/HC+vvF5ZEv+3XH0GTy8wRMbV1BPTgTeeOWARJG6Vx8N+mnuJ
# DATA W9Pw5IQCm5/FnXEP0xGTkbIsdUDDkdQfPovP2k/LYHqHQstLZ6SDfFrm8ca34wu3AYo5PTrtHr2HNUzE3MFQ4/WHGyhdCqpDnor/
# DATA Pe4CksINXnc9GTALi2hsFbLyItV5o1gR3GdQGNf+VoabY0rUcWX43ltL1eVisXKEwAyFolNC/MTICaJCIdFA1+8gk+fAZv1A8Dbg
# DATA UuLB8goFo44nrVF33BuCJ128spTEFxdphyvMeEMulrjGzQT2gKsdfbQt1M9kkLvnRETL4q8zRcfrrvFx4PaNH8tgCYZgUKmzLbUJ
# DATA 2Z+tN56pN0QvLtRb0CXIngOLpf0NeQhcge6aK1ukKWutjaTjqqSYfbW4s6I3QMPALiPPLCZAD6srleXlyreFiDLqDbpxDqagDJ4w
# DATA O/e3N+r3Ht2Hwmdi+npwb5scjWpLMc6i5AfxG0vVN5Dhra7eror/GR8Xp50RUrGMiAvxGz1N6BNWDUWmVcdDJVOWIQy2ugj/1c9o
# DATA ZqqLrAe2vNdpzmQXaKZ0TZIszHrw2cUsnkzCVFkKU+Ky4Kr3vxr3O4d72f7FVQRTKfiU4piw3SgAf10CwytakBX04eIlYHpSPQJN
# DATA jVqmMjRV759Dg9qZrVGQlzNbtxlUROW2iV24kU2ELGpDyjHaMyYvr/JJP04QVEgm9a2sjU+msFt38JeChL4DhUGrJVav1Soab1YE
# DATA fbfa/EohVhHuQLOEulxrxEqfXtYw0ATSgu79MUH5TPjSw5oMbX+ZjruKL5en4z7/wreBMgCT4wkGYpU6u5U/JV5VBL0wfATeJMsc
# DATA tIrMa5p0y8B39DeqiWQjF/NAHoUhzIZmxsyUy0C+ojRE4dZ2UAUmHWAM6dJ0srcdiGKU6BE5MDXhrjVF9nzoEcux9s7sNKRU1VOs
# DATA k60qNDgyoJhgD+EBghiqXY/FLwma9LEs/oHSiUacgm8VG0whSCkuygR6rXWmZ6OkEAQYx3pJw4EfDTxz/G7yye4gEeTVaidHvR5D
# DATA TLMs38/qYTe2FL9odMfCpGQTK4CuYPo5OeZi8PQ1eDnJe6lpxKpFTg9KtrYLfDFRc+X2p6jWQr3qWPD01Eug+FlTzPcF/KwsdPRS
# DATA qtNkYFAz1gK3dQZ1SAAw1durLLjLMzLac8Gb3Vky9G0036wcuUKvDLaV0SEDL9jtCzy8esOaQ5oAJmEP9JyzwN8Mwszsh+Tu7uil
# DATA 7nq+Vo1Ng0pYtyuGL7NSZRkTCRqPGO+rAfpnIR2KxLpxwjkw1OLZw5WHopE5mRX+3sKi02Yn70bMblYfwFVH9AXTRXbT8zOiWV2x
# DATA TnwPRF85Q6d0q5i+T8i9klLbQ0yb5UcZPGyLF1fYO/p49oGTPLuEPwo1ndJE0VhqZjdoiABpd0uD3KXf/HWslha/3KFqVKO0dZI1
# DATA m5ZyibCVTXIac0uIuqJjLTQbtVrYpVYL9mGrxT2CNU56J4MpAisW4GO7X9nbvL9f331YivT3dx7tmInm6Tn9KVAFpYhTsdxsiZvY
# DATA uda1+P4vJHsvXNn5k8SFvfNE0GodWtGunKBhGT7ujsbd497TDP9PG6rXStOrQA1zJcYMdE9chRPMiO6iPadLNaJHl/8cXf75xc8u
# DATA P7n8/eUX4r9/jF588OJD8eC5+Prpi/9x+UkEz198KIpdfnn58eVnl5+/+PWLfxRF4fffRJefwS/P8eXPLz+tRJf/ryjzXFT36YsP
# DATA 4e3nlx9D/S8+sMpF8P/Q8KeXH10+FyW/ePFLaPy/iyJ/vPw8WtvZLIunX4q6oKXnb0K/fv7in6Ai8fwj8fnX4ttz0QOnw8+xw6L+
# DATA yz9c/glfxgoq7i2bdLhr6+v1vb3W22ubD3hC/k3U9aXo1Cfi72dQW65xc6N/xpf/KMpTo5FZ3Ytf4Yy8s7+/s1fW81KKRPEvcRQ/
# DATA F1V+wZ9/JZ7Tax+IBn8dnr3nMHuROVHOdLz4pRzAn8XXD0QpWKJ/ERNHxaCzn6nuW3P24pfenKHLeuttMVethxDbcw8MRpvfX9uv
# DATA 49T9fymLhwMU/f49fJXL/gXMgHgIlPccxktWFhwcdAIfGYNcuru0JLr+/8hq5Yzj9+ei42LEXoelQVJ3HDvqkOiXl7998UuxtkSD
# DATA 85BlhN3DScPJ/BP36rc43k/Ex+W70fd691I7puMDAv1K2zq/FR/+AP38uSj3aQl/xeY/B8L8VH5/ztOIBFiNQL+dVBfZ57D7tH02
# DATA 6qM3oNc5pFDumsUs/i9qQfRKkOrvgHjsnmFjn4jZ/Dk2/IEojHWJdeNXP+fl+vzFr4DS3QqQRv+MI/nV5R9ENX/EmWhPJ0Ozlxfp
# DATA TFmyQXSh0hxayA+X/ypqhmV6LrjEpx7jCOwUXsw/IAXCTvxFxrYWH/9ndPl7sSY/Q9r+HFfiM1HqC0E+n17+Dn+htn8N7EzU9Rku
# DATA r6QywdV+KaoUXYBfxW+CKD+swKHxN9/8+8v7N+kLGej8q21jSfy7u7qKf8U/5+/KyuryXfmMn7++vHL3b6Klr2MCpqB6E03+H7r+
# DATA N27cWO+OJxSK3Y3YSQmkcM4rq43fpFvsPol2pSVOOnpRmAQGbffO8D4rtcHyO1VEujz5DO5P8vMwWcA4IrDm9HuHET+Gy4UsMlaV
# DATA aZFSPTlXHwULHcH9YoEqZOlYVkh36ZJl2GrRw6QU4Y2GldziKjBIkn7hJlwMSghyymG5x+1eH+5tzKRrsZBEPgEeKXjdz5AfSl64
# DATA UxcXAeC8gud++uK/M7cFVs28kuUxEBbw4PgSCoqTkUQ2S4b7FJmtaOJDqEqU+gyP9uexi0xvCNxi8IVGzCMBP0QYCyRyhNRoNRiS
# DATA uKy1RxMYzXA6gYdkcVSo1ncMtxfEESe7wNGwk5VFzpmhAJJ2hTCupDOjpsDWqN0bF06HyYThPPRPJUoeZC5dUouVPyB5X8k32d4i
# DATA 3gbftN5jihDCy6pRZZHVNaJiAzEf73PWq3aMPTixHSFeojiZRxQ1id/jg8HB+GApnqmipQsLCj5AJHxES/lSiBQRCnMgPII4zeKj
# DATA kD3wvvDpi38AYgAB8yN8RVCJn2d6ZCBJwKh8CIDlpZXV6Cb+mdnhf/dpj0UDpmDVeRBBZOfF2MpS7ERJ7lNTtBQyxy9AuIwe9u6p
# DATA VH+73XYHPaGiZOiyI1j67k+m4B4DzuHgQjtNGLNWohiD7QNoqKIIoEWELtYYP4EXp3hKqonDc1D4F9VCW08pmIX5QPz0ztK30Rg3
# DATA GIKfA3xC34zuAE0qb9xdRQcbZBSqWTmqbVHL3t4DGW2SRB3MWIWYpr0EMQnAV2jCuPlvim0CaiKxkIOfdsdDmdWAgku4PO1YlbDq
# DATA MO4MuwnhG5jbJpaOkDNHAntHfNObzx5LzmBjE5XH45RBMgKJ8WNgi0BFjmz+O9gLQFt0o3ue7bp5HfUrPgDzgLs8cFYULC6k5wxt
# DATA IdZvMmjXtvdc51q9/DrNsVb2HRjuQSDh0z0TrrofwSllzKjgBuLJc7wCPffuJjk45dfSC04oRbJE0icSAPEBDIKW/MDf6Yj8qTRw
# DATA vRrBOkkYhiQ6HE5Oo929Ndyw9fWNvbU3xQHFKXLOwEUQfz0bdqb9HmLmGOxqND3s944A0dgjAvGTYGMWPYT4DTOzQE0j+br4SdLT
# DATA qA2pTsj8myRVWafkl9rh2OjcKzWnkcxd+W+eLkKfG3AciGX4Usg+H6Kw86HUjaHCLiT0vPi59MMEc21wovRuQct6h7wEnLmqdLog
# DATA yBS8VEairgoWg0VuTYatRBQcdJICNiiTg9UoOdhyE1JPSsKoDIZPCpI2KtPJUbEC30QvzkaFGbwL5b3PItS7/ZFmga/4IcEP7ur/
# DATA BLf1L0i9+fzFP6JK4oMXv7GzIAXOQBVEMjqfLXAZlq802Usfq1cT43g5u2DKkhgiTlDHYgx1JAoPySicG8Hp8n/R1KHI9DvsVOLI
# DATA XshRlOxlCFlK1SMm+ANBw5+jVuSPsdf1gE9wyAvYeMHzA4Y5A7ouxJAj6+hUnDiVUfeM7Ee9x5CwE76ygNLv6HxUpvsH1mJYTygP
# DATA pWx1EX62YE/mylN8+f+jsusTPFw/sQQ9EABtedYUCd05Fa//CS83alZRTjTkWTFAiZA+suQz6rUfNRwwm9j4gCBAign6qdjzOEnE
# DATA GZwxtyfDs94Rt+VOnKrHsoWw+SN/s2Jobthp1ioZiIVYV5ISNTeSgWycxcomvfRQUm/YI2ecbhSaXRh9kmR5mQxJJj4lVEFIisQX
# DATA dLFPQN85gj1ew+g7cp1HGOLj3tNaXJn0k3IcWE2ESx4mleMOcP6C2Uj85DBGw5Jg6d32mZs1C56x4dIbmFHiuD9NTp0wQGgvOR8c
# DATA FWQZMYbBsGBEcw8T5ZNPi45B7rQvIVKxbwwBuRtKjKlrxTxaweYlhbPu5HTYKTEOgoPAZ6YopwJWdJnMRG7cCOGJfym8e/uN1cDP
# DATA wM+i/xItDZdefz2Lx25s7Zl9rgpeII7y3ytjh3H1A266ubWpGEeENgJpK0G2cFfcqRzMMVOVVCGkFXY11JBiEkPNfJVYB5z0g5NC
# DATA 3OgMkubBIL6FwzS8M+R6dfuYkRqSYCi3VfGO8tHrjs96Ewq9LzyDX1pH/eG0c9xvg0l/1COrd4yAAbRu5IWgCnHCH3r35GhIr/Fb
# DATA aulSXpUpIKiflHDC7UT3jJMcBToHYqCRiMIcjVGtkoeMlkDyU6WNZNuP0R1FzCiwOP4y5i8qfwdVUsGEE7PyS1z+MxCHMtwSFYnj
# DATA 4sU/kAD/ORp68fz5LRtAvuALnaDBslKfPSdLJhSJHWQ4E+5PjpXheXKLFP+CJP3J5R9EY2Cx+kAb4H6OB56xGaz2md1dJYTIYrtU
# DATA G4ToVn487A0Kx/Gz9y7Afv4YvPTJFaVkTb/M7lFBWEXMvcu8BpzNDakNKagUSbaTQxAMKeFsKgYrmO38iK0YAaBGYtBxbEBDVm4d
# DATA lJu3vqufVEzwyOazlRIkDsXaZosvaSpb2jSap58KzoD+zTEHSFBv41v491aMsRBI9XIgZppYXO1+otFB7TNXV+4Vlx8XH7fHi/3e
# DATA oU4FvCgeL1pyYVohQ1aUeYIUF6Wmb8mVuoUBIPEt8dqt2I8DscPIjLxDrrbDGJuoOSF1dH7tieMjFt2qIUu5BVyMqBurLebtbnlm
# DATA 4iTDicm8a5hBMtItnvYI3ObGMtWP2AhYu07RFyBhnUelfXTWLTeIeJsNhXgKUEFc4Wxe4xCt4Dro8vAnuCd+iMzuTxaz4z6RWECd
# DATA 9ePLtUYbS2RqtOfYTIoHovX5Y7yifhqtrT+sK3VvgkZvcZiNukfigigWkXQmT7tHe5jU5ifTIfg3RqAz6aCv49GEdDPJabffl7+T
# DATA /kQIgu0RnWI4EB0jeXAANHQg/sVG5OQNenjDfPYaPHvtNe6hQR+UnIo7zH/j4qKkhVuxDCK0E6TGjUeD3kTIGhtGJMRu1zak7T/Y
# DATA M+/IB4O1YyHL1DjiqzwEEbHLHnYRh0tzaweDH7ThtAiWRd5kdYZDckR/9iGQQAhJyelQlHv0sJ28V1sS0t3BQM1+7YZgdDSnt+Ib
# DATA B6Ak4oPq7urqFSYIN0+u6ZETY0yK2Fdi0tp9GFNjH2oSb20P1ttCDu+0x7WbZfF/0dLt0vKd6tJSFfiUNfRdQVji3Pxpt7PR7bfP
# DATA 97pHtdt3odQOKOUTuAzUJuKMxfo3ybLZpNntdu6d17DziZpYZy4CoTFXiorJFRAjsSQokmWEKj1TzlBABxh/AfgmpN6bnKpYzbGU
# DATA ZA1f1YYRymFqpcVX1htavqx0qmMgC2V6s8JEEoYKVFFj8BEHbea6GPlRILeUNc7/Ucq0HDxZk5mV/ZIW55+OcVLct0BpNQqHljju
# DATA qGrCDTdmV9vVrkjrcrti6bvaFdR4te1IbuiT6QPruSuPzi2naamqm92M6ao+X5sGCRlNGzfQdkUKg6JmvoW2K6YIHa7YCU8lQdMc
# DATA CYuaZv1XHgaRd9VKzAvzpg5t8ZFOwpCjMINJGtDW5OJcIVhF/66YQjK872xJ9NXoe93uCC2VEr8okkcx3rghp/fgqD8FtPMIPDMO
# DATA h5M4ifqARsAXkqTiZ0lvxJO+DCLlbVk1JtPazRTsyYMyjeEVLRQUectbZWFfmmXsdJl0EPA0WSCUYWUTCbpGEuZJPwnkc2f5BfyU
# DATA CLDNGAnKLtav0OcQxlNQZiHzwpcv/oGujy/+Jzlm4AUTjfNwwRQns5MCiNzQRZMNqzPN4pvmT9CTZg438hne3WH3aji6PU9rSzFy
# DATA Je9rsL7/mABLMIErq8hIJBMvP+7BdcXgBzrloEQg6Ub94UnFcdmPL//VcGwRM1oVFyjDrxEh+XTu0S71XY+cdbux6RLDDovoYrO5
# DATA tVnSDhXi/9ncDhG7MJCakUot3ely+f9EF8Xp8ZPWybQ97nyFXoDZ/n/LK3furtj+f8tLt5eXvvH/+5r8//a7YNtuj3t9AHxIwNAC
# DATA eUMZh+jR2z8QUixm0+XjqET6996Aks6CJWJMCabPs1wAj48Gk/4c/n7J6XTSUy9QvMx8HoD8HbCLpIILHXYowmuG3xy5/YW948Th
# DATA 7zjKrd7J9rroDh7Xnt28OUxkkgBxvj5Yb609QJf5dUPhO9PPbpc8Go1zDHzEPiar5osP4LatIyA+lTY3DMcQ//0NPBSviGV9Mwrw
# DATA 02MhdD0BnKrLj8BHBuMJfv7i1/FMHz4xZy3jOJT5QCQE4WkPzZTGJO+g7cZC17KRftl6DW9WnrQFg5aTfWd1KQ+gJr05AWX1AHpU
# DATA TE8oEGhkecmD2Tc6v0+l6k9HNlqdruy9Xr/vAknqVrLMabYhjW6ZWsEk7Tip2mmfPrL102CKRevrh6hDB3L4XAUICTLRFu6XsOSJ
# DATA YyZoyQOjGpm/zfpxxPmsfX9dxr5x93A4nLQkOy2IaSuxiuxoIq5HYpMJiWbYF5JMjVUunuq3DHMtawAJaDroTWqpChrvRcSH1aos
# DATA TXnU7rXQ3meWH0ZOCuT2c7lXnLXH76FmnV4i1BcCy4hZ87iPaHliusvo4PXj4aHY4GLQgM03Gj4RL/WHSQLT1++915WKSnEXm4zb
# DATA g6QHxx5eLF3No5jFl1c7MieApSulqchwoXATOqe36IaYNalDhP4oVaGpEIsgT0WnR1lZJ6d19KOoyfQeNINFSmt1MEjVG9o1mppD
# DATA AJXjWRGV3Ig4Z644C9uH/a6hZdwZJpPa4jQZLx72Bovjs6h8HHndsJpJU9EhIlR5ChcgQ01naCvRI97YUDGlUBdkD1d9qRLzSlGX
# DATA Y9pLFcxzbq0T9RLSRqDQJFuV/jx8lFGQb5WJcwYrQKG825EHZCmioGXRNQ5D6IrpE/dw/vbktHd0WiOZqYJfSlIqMxOHidcJWRCz
# DATA T5E0xEcp1iZ+lJ8AhNE+0wkn+PiJKIQtFGLxxTYziAfeCc4V2kc9OzTXaK6Rz0mknKbvj4c/VNCVL4HjgBKRTBPIK05TblkoMtrl
# DATA fmbUGKgvxNv+PSRSsePTlxyN/DH7SAme9qaUno1wvD9TLPDlFzyH0haippcflMUcWUUEUbqFxCN7JWRlrCFRpWYMiyMcHa4tHaU/
# DATA wmGRaKkeguOmG1hMc6EcP/yBdHpJe3zWAv4LHhRMqkh09hlYDB2CDFktNmOEmrbA0RfELmXWvyZ4jKxfppID2QJ0bqDCkEJwJVqL
# DATA QI4THEyipI4BdRX9eEFV0Y967IBvsIyOC3l7NOz3GWCpXMbTGPtGvL1cFuyHaK6GuJCa0Ynf8ISBtCIjQT3ntbWjo+m4fYS2i2XQ
# DATA ltHG0dnIJadqFoOpM+ROM16AhTDemLV/PNnG0GhiZ8W970zM15PT7oDB5jl4rN3rG5rLcGfs3psm1QwukXMXp5G83rboFs5eyD8T
# DATA m/dTCH/9yKbty0/ejMg/CX2a/ygtsKkiDPID/kE+/BKqADMpOEWjB6QFRqt2RqFoz5d5JDF2GO4BQKhTNp2vHKMtJxJZ8F2mpRju
# DATA EOKCXVM92q0DzPVGfTcX+BdXQ0NKKvy1sVxtKiwq+ay63AS1K6Dsx03SI5q/myxT1sosk4LFuJqlpmM2nyX6aqe355e/RQd3oCLf
# DATA Mv6Z0vIXPTe+eFEsuyOggw9BpT88es+7l4EjPEKYDPgGKb5tt9Z362v70fv0ZXfjB7vy89b229sPHmz/wJJUCL1fiI3j6QigcCQ+
# DATA yfEYbi+OYyti5TvgJ5tb+yb2STYWio+HItMA6Ddam/e3XKXt97rnh0MhHm3KnhaK2ZAsc/UqjNBizAobvmdfS2GZjDkDBZi4bYqH
# DATA BfhPiZ8AsEqr/sMMzbQnC2pAspe3MHiTmQEWEyshBgUc8T8MZ30znf99iWgIL/4BI26IV4a1UbFt9jC3k2H4mM+ekQF2EzY5mK0q
# DATA o4Npu8Bg3n9CtdovU3VogQFKiSL+S7MxUKKacvsEXBG/IhNApv5/eenO3dXbrv7/9aVv4v+/ln+vvqIu3pCBfHQ+OR0Obi/cuHHj
# DATA Aaduh0xARCXSSa0C+4RTvVMad8xwgHBwkNdgPJyenKJEqKTm3IaB03YCBgH19ax9RJYCAH5BPQYcOfQj6H0BmWUXYoKTyTuCNfav
# DATA A15AiJDqM7haTajZdOMD8AzL2oCNTcd90VZlTL2TbXJnS/AzHBwLqgPEe4xWtMMDYhMHf2HM8wXKTo4GdbbXt9DVX0hyRo6EhfUH
# DATA m3BjwjXvwwKTykVKGPHC+vbWvhDE6ruAtbW/u/0Ai9tiCChTx8N+vLBX3/3+5nrdvoMxSB1SjFIjLjza2txv7W5v72vZJuQstrDz
# DATA aBdSeEAi0pQ6y4+XRcv7a/frexgihVoMzu7SGT4ZoCIHI6UoySTD0FLWi5hTe57zC+DM0RuIpWTQ2t6x/OVIkPNAvFBceLj2w9aD
# DATA 7fute+/uY5NG2LxS21IKqfHwRMx1wtlxxnKlBUEBhiKi2Zei7mMdHiN2xQ6ETyan0SGY2MQ+EvMwojJJibN7SLlUitEJXpPbTyIm
# DATA QxkJDnuM7m9EcTVQarZ6kPERH7Ayiq7cdoINK48qerjA9lGI2bzii6w2MdIJsnaGXThEezKLueyE1D/oQmkKG6O+k64MhOaFFrXg
# DATA nOikPpxDi1adcOThitnt+JqbR0g3fnaf+7v1vT1b7HYGTDlS5LqiSkGOy8m5ORiCWgwjQOE/hcD9W1ZjzbC2GrDkA8jnW8PJ20AO
# DATA TjSZUcGzGGcJ/XMoswb+RXVqt7MGGN+iR3CjRkoCJHUESWcol8SAkhf75HFviLo42UCDa28q9AJ4STALsaW6mIYGeJAg1ERqQwA4
# DATA kLyaBMGC+VD7QsHGeyLky0QhFdCaVsCA/LSALUEErfVUdqroj75hjKLZkAXB9ems/bSwVMKlKLtj0TPTLHpVVoizUF9qPKP2azVR
# DATA K72I2xjXEJzSIETh4OnSUvng6fLxwdPXj8WHbx83OWUali2KO+jKUnPBHgQvDPS7EHh6K2o8i9t6HbEmgNEnJkIFxXf8e9EsNsor
# DATA q1W3Dc5CuEZZ5kVFC6HMfZjTkN8J+bRSLS53I/+uqsNwfF5gO8ZjOU9TG071Gtwvszeow/OMjWrfMNSdwvSwkt5UxfQ+hnc6kq14
# DATA 7lCxs5+U9mLU73K0lZ6w0SnCpLP3JxeJeYLhlKcE3aojNuv1uapn5YZsA+Abnsni+ZAVQxPNJW7mWNQRyO0HhzRXaW1K138PsFqJ
# DATA qQvOrd/G27p8TPPWwHmrNoNpGvUUoDtKgbd7Mj0rqEobWGEzs27BHAozeUTRTzWKzhmqE7VoqRp0+XDXijOB9dGkCJYX5TPX6SWj
# DATA fvs8amNEXRtyM0Q3liIGG7hRcf0PsknW8Ar0UtkKUdUgZX14eAQqD5JNmCvI24RkfStalj+si6kHvtPvDgo0r6EMHki6exPMqGGV
# DATA 5cR1TP54wcYm3LRO3fER8bflpaXAO0QA1LmbWGbRbMXtUmIci8aW0Y8p/YZkltUwC3Uq7fbbowRSnOBqiZcsqiwY7RwLckhOqSGS
# DATA h54AEQZ7gsdX0RsBRISfQUd2JXUZ7cpH5nHvHykXgp0f9QUpWPKQ4WQplcWCWIjxS4SP/vCEmT57OvCZCzlTIVVRICOn5CqY8sLP
# DATA CZk3unJzgI73CsFLVKdryZGMbb70aywDmulmVPj9cSesXv3B7vbWg3elTtVSttZ/uP4gU9nqIRQoUQz4pJ8ls+oyVlUegnKh83BL
# DATA sKLP3KXSi1chuCIZdqkeWwlGye9X/0LB4wHAAVnGSqCbhoogZuSoDymMjzuuH5TBpbRq9bjDcf0+XbaQugt0AeK7FcR5THQQKF+O
# DATA SNopxA2QESiv3mR8jCd4/Nq75dfOyq919l97p/raw+pre38fk2tf5eSMzngUI5rolUD3EEiZBd+oKfKSiFVEbTydHJffgGhUGHlS
# DATA i9nNQ8og3CfpeeQPi9GYmNK6xv60iSYXVa7t7NS3NlxSTHWwUtMNGlXqadV1gE+Z/5ghqMk2JHHFlXIa8mgpzw76sZi3ZnEDhzBJ
# DATA QNyDK1M2hRlMjPLOSXQrj5XJbZE6xTg5qZyQGeDXO1O8QeAni88yv8qeGlOcpRmSShNjdOjupi0+18TZrXs4aFQeba19X0zD2r0H
# DATA 9TiVBcu++Eszy/S1u2HuAkn3+vsWYtrnczQcS1gRDHqyV/lM8ACGQEK/QcDMoHIBv0HHCaWy19rc263fL8hKJNZGahRLjlnUN4Dp
# DATA 4KhNFw2zfob6sBRbtlGOep90u+9JgcZ7v2y/7wwR1FM1WQ/cNgp26QCNphpwskdMwcD4osJwkOM2a4L+iP+CMXmCTm+FQ+TZjRW6
# DATA sKgSjSoUGwuprcNFQACmQuD6zfUweFg6q8/oTXfQ4ZsMTDJkmy2M4zL8A0YNiAZR8yaD0kffq7+LP8Xkea7n+bB70hsMUiq6V7+/
# DATA uZW7KkAvoD7BkY+AHrp2UL7hj+RpIeSC7+hf5TOHXnmi4sZufWNtfb++ERl9aOIZLEo0uF7Adiqy+kJcfwSPSjSmlbXn+VcJCOXf
# DATA Yy2DFt1eG5THRF6/51UAqOuTmXu5Fj2TLVLmzpLijJyXVX4NpNpjMYeyEBo8VT6Sl37QKkNTmDtR/lg56Q8PC/FNqdRoVO+ugr4I
# DATA C6lSwZYTIaF4b99e0dBh1CSIn9x4hjYBQVxsVQK+47E6w8yK79CVxxDj8VgP8DtjvsGNhMwaWEXDeL1ZLF77RRnmQp9BhjTe62ZN
# DATA SfBACiVMvtLx9DJHVNqpk3peZRxDjM8x6Q2m3YVAoIuRwjqd/+dkn+btiNBSkTYrwJzhXiS43Y8OkpuFt6rdp2AcO0huFd8qMCRM
# DATA q2mgxzRvFkXBGhSu3Cx+y85aDcaaysNiNazz0ZyVuM/7QCdPBKm/j3zlfZby3teBke8DxtJb73XP34cjE5RkELP8ftLuT97vJAgd
# DATA AINpLDex5c2UWZZbjAqvNA2PN0zRfXDjII6LwVdFx0EhgjUUo7+tRavV1AAlh6fSO+6e8gRJb8NQNYgiMgRtRuEZ9R/Rn/AT/MTc
# DATA PcAXiA3gAeR0/QIxI2viaUkivdCN3tiLdN7AH+VTT22VjEOoKWNQ+BiXKvzCW72zYqE9nZyKLf5TVCUKQmlUa00irkNBAN3x+2Ih
# DATA e0dFoLGDPcCkGccHy0bd5qHqthBzG6Kyxg3Bs946OLSIUzzfq6/v1vff31nb2/vB9u7G+5ju5X0+NltviXPzfVFgo761v7n24P21
# DATA nU16tvZo/53t3c2/X4O0SEW3Um5MDabY+NHB+GDQvBXH8w1gtlDROEgO9po33xKtzhJl3v9WMS6lCgdZ3Tg47J7/nTFIEwIq7fth
# DATA bNNAVv0FgOURrzf5r6jjVqXcvFldXISpSxa/W23eqtKn5q3venP43ezeP10+PGg0lspvNW82ovKi+O93y/9NWou89ySk19Fpe9w+
# DATA ggBrBOZR38R+wpKgIDUfQnzEJAa5TTAp/TZuptsrEfk4Wj+8UouWV17PElmVQLfB18WIc3YmFPXdTiaE5F6J9k+7SmFrqe5IUwme
# DATA I4TVjm4VFYDhY3nQ1lLLm5+4CsuPlLl3QrpheAMgR2Rn4ZH8fMGX2z4g9k5ayhGlxX4qBW2B3yUjeHQ2nYD3cfQAX0EM+hL0cyDY
# DATA 0QQ7DN4T5CQgvrYnBDwfTdonhul9NEx6fFXW0Z4k8uzWH26trUPKqd36zvbe5v727ruUF3gyOWsPFhXqTVl117WfpWKjCTpfdL4D
# DATA baru5DOK79Yf1Nf26iraU5r12GmloBVPsUzEJE66yomQSqaH4FK7iC0uPtMNXyxKz6BFWou3lFtHC103as9cL/0LwwmecMqS2rN4
# DATA 7QjOIVCLgAMHBKQAPurjQYebv4USbQkyt4t6y+tsIKyCQF4+gmdxIEY3fiSosLx2wnmx9RKY94j4gt40HD/Ze6egnDyMlBkghI27
# DATA yWg4SLreDZSfk0y0cucue5LAFVOtNRx/ojhYxXWJKy0gzryNZgIVm0RlHMMqty6gXl6FYsRWwDFiNYzq0T5BpZam5ILTqijBRz/7
# DATA ijhk/vigI3i6/A/wyfaJE605ttvsjNvHYGvpJVgfptb0Co3EiS5TU1slrzJwzusAYwEvdCvsi58xQ5IlSbyppqyEKRCFZ8WaFHHk
# DATA 4t/iW2J6zJpnDOL79d09ITUo5dsY792TqWDdhbP2CBBVuT4Jeg6ZvDRK0uC8AC8BnS6vvr76xu27q6+TJQOeipMIq7xKX3juqEu3
# DATA osJSqSj2QWE1KuPuoHp12KzlTlPNtNiEr11Bn27UhI9TAIVZ48cBwridATv3jrWLEVdaourmmoa9fUhEyFTF8r+xey1E/jDR5N+8
# DATA Zls84VgHTyt7UsxFqaCURn7+6NHmBr+K4gV+zLmz/uuj+t5+er8S8WhkuqG0ZMT8mTh15DdOcquggKszvN/YASLgBLZg4G6L77aJ
# DATA TIw5S/eUXyH+aGtv7e16a2dt/53Y6lE+u6Ys7Fk1fa8+PWeKkvRkGdCs9Ay1xy4ali6fDohlEImqqoRqKteSaTSkPjeWmo7Sj4JF
# DATA 0SxnpgdXbxSJr6/t7LToKoVidQjjCzydaxGNhOGzTH2SUtRYYzNCKEAPYatcf6RbrcEV4hgQPp/dXb2QmgbWMPhDkooAhMmlPEAG
# DATA gCyzESoNetfbK5lE9HBzb29z676cAD6VQUsBmK9n7aPKoPuEq1Pwv6WIvW5L0v26kpy2heSB0lindwKiXzHgO5ZO9yUhvpPStUrN
# DATA Xzgo3rIioKmCuXGLXh4DXiFD6ktMBEF2MVbI4A0JOAjugRiqrVcOnFcQdYwd2QUnYUzAQvx42J+edcERuGG5CCrvyAa+Tqoo/ATJ
# DATA m6jG3nFQuVIwtgCWZOZMeZzggZSREDQRXb88B2xgMXlrVwoU341bdlYe5NW4KKSSlWaxaWh61DYUq3c+gotXfNgbmBCPBAjHzKao
# DATA AR+rfpPsXt2COAHxO7Cqi4WQ94LpZQBHRUN2pBmK3rTonZtqPdx+tLUPDb/9YHN9P5AMjat3DHe4elLvJVsNUbp9tEhEYKMBOSWo
# DATA dze9pFV+irQE6ikvwg5in74qyaXg044ugmJVeh2EI2Anyyqac+fN+8RLxwnDZSVRjJpY/nrhA74C4G630+KDFA+GzvRslBSkPbqY
# DATA imrBAduFGZivoCQQV3wgbMhVHBWIv6DeQLp1SnQLFwvXAaTwAW+THigmTIxbFQDDwS9R+R6a3o2hUXRFaFzoCEIRsfiSOTvwE+o4
# DATA vE4BeAc0PRyU2TPhYMDPEJbWhuPNj3URIl0debEYccBGiYPP3aX1UkdqbAEfKqNE+BGGCJL9usLQiMvlwfCJ+MC9mbumMc1Uag3y
# DATA UoAAKUKCBZ385JwFRkNyMTRAAIALmGd94FjnKu+p4IV4qL0p6Q5iOtudaALYMXSsdtviyMbpVjqgVBFTJR5IPzgz0hBYoqaUTV9K
# DATA wJTYmtRWgFHpuAwtPZpgr5mCmXzGMy7Oga4pN2aJa9yx2yvRd2q2AFSLVpe+fVdhlp9qmwLrRgnH+GCMEDuoDwL3/LhZ/AuSm2TK
# DATA Bl9GUj6aqJGqqpjsVqsndmyrJbrQPybbshmxLB5W0slOFdFXHP2Gec9RzaHIhW35jvDGPcKs0z33jMraj7vcb081YU1LVn38rhOf
# DATA oEPWSV/a8fuMBu2a22vX4s755B1v954M7WLoWRACwEubIpzY8B8puzmVEqxV9iYMP2ER3tb2fmtzS1zEH4A3mG5aqomo5kbM3wMw
# DATA HV4JPS3g0MUEI9WU4AZg3odnx4sp3Dlwpg9lnJIXTJxYohzPByAzRuwaPJ2kfSCSyyL1t27IlpiSOAOU2NdvjDgYKEURF6vL3soq
# DATA pB+B4vlct8LqDndSU3dbIYamcHy4NG6YS3jyeSq+6gVwOpa9CkzHlhui2qSGL6Kma/Rl8be6BvJ0ImcrfUwcYVRbtPyuISEOORZA
# DATA FY4jk+vkAf8ALC7f2kDVDSGuY0hXeIV4lUSddhwQhjmKOZt28QImAx7pgmfEH0Vl/a4ZSLAEisfXV5ZS4lTgHY57wxZrMn6SfTFq
# DATA gkL367u7j3b2Lc6kuowjE7UQ7LiQoKqqH4AUbiYWMAlPDMVMasDDVfcOtIedgGomdgDGZwdIhrumAqYs4+KIg1NozS+M48oPr2Ym
# DATA enTaHvjcE3XGSACI7EEmBFAYt48IEyfIYeSPqDM1GGdaMFeWXLezAQ4C9x7tvev5f56HAqnIe9gfZgUQL0+F+Nb7adfcgTTuYmgx
# DATA QrVs4J80l870gRiuzuTTST7K5qZvkbMhLQdxZkVL6pCb92TToaoquFjeLyTKknHlEDL7ybjd6eY429M5PDKcIKcSQ0MlhDn/NFAh
# DATA UQyftDq9BHHLLKglbyAQQij7iewCGiTSOmsPRHUdsnkhsc4cx87a/Xrr4eb9XXQxweFs7lo8IXUPwNeUHUA/faX0z97kuU/O2ZvH
# DATA UAeGYrhT4nP8s7eWcfYGX9YsEw9u9TXdq2tukcNhELL92QO7woFlV+CcWt/JOLXmWv/8J4ZyZHPlLzooIKCOwuz1OlRN1mMsblUL
# DATA 21pfp2fFjEU05sTVu9l7MhCx7eTXSKXYFFUKYTFmIhWyTq2MMG8ABmgAGJrQHCeWlB3WQor3FIihVm1RheoHRl962H4KSjCgASjg
# DATA qufwpXug/EGlXGp7DFIHp4oW+0osnUKmrO6Y24cHvU4sGa14BKKDOk8s7ZLl6BEitsIVsaoswpshmInr4u5+S0UQsbxU80OdFsLu
# DATA nupkySmqBwqO4zLffMrNZ7fvXhxwwVBU1xwknLLFrQE7gSYyGAoAam1hARbZkhWuKCBc+41wLtZ85UPMOZSL1RkXTP8Yy3N3JKO/
# DATA B2IA+hFmemkiqPUY3AMdtZSMaSvkpNKiW2HraNzl6CeUSGYzS4rOQyQUHfBn7BfIbcNuiPk2hE/ddr+ApYRZQENdg5qM6iS+FwMC
# DATA SWqEIW4auXdr5vTpk0vBfRtLaIgaxfC175pFVzX7Wn6Vc6D70gzJIdci8b6U5Hvt94iXEt9Ch4cSw16GJ5NjVCDCVaWNJ8DWxvqD
# DATA TT02P/0qnbhSVYm4NuATGjczVhP9IbhiWsu0enFPmsoF9bkZPgkd2egmJX0JywTn4FAAE9TpDWrGmxv17289evAAfwG5QO4/yjel
# DATA voZEiNeXl5bCMnjGtl7ffrjzoL6PJ7+9tfPRg4aWkfKEzpQ+ZxzV1SSc3rHJBMPkxAHyBBMwe4pkuLz4LEWQKwlWuN+3d+q834MC
# DATA B3MmA9SjGcADyrHHLGvL1NNnZqrVw9g/gYtWCsgI6gbvLrmJazAfQIu0mzxOUtfb+8cHXvd07ixO2ZXYU9PGpIa1GcbeXsLo6PZl
# DATA BbrQ1DvpTtHImITgPEGlG7ToExzg83SEGBTRrUAD9PS7bdFDgDM7HA+fJJCcmLUWAD0DFDDp9s8rYW6Zpg5JvfCn/5jLypIuuFnk
# DATA EbDEiOkylr6a6UZi7SKGrWfvlBxaZNDmy21TMwi1mN0mDhmtiPbp5Odxmo7HHHkI72iz4JwhosW0aoO65Js3Oedl3H4sBo9uDlX1
# DATA EruWs3ON6pJ2u+GC/kVW4ZqJQi4ImyFj0aRcmGa/I3nvgWRTbqgcGZgfeNRGdmZM5NhqFXqDQTcUlIvPMU6U4Q7IVVo6Wrs2XMYB
# DATA RcDykg9CbgHmuCA5MKG3AnJLUHR3EbZ1Px2cbdFaATGlYG5IuDB+37pXzNSKBQV2mYcMGhai1uZ2ipbJnr/M082aZovqAp3ybze8
# DATA lk/RZwDrKkU3W+EAV93U3D3m9h/g/dI60JSWXvo6+Hdv+qWFrvwl4yauYynQ0aSUejW/utY5Re0yi72GDdmzdLmWhuKl9JlXtLRn
# DATA dTC1c7PQBa80AOXYRKsO7jxytV2Gna8pcJ/Yqv+gvus09Gq0PegqTF0UNH48FANt94EfJ9Pj495RDx27IK5PxihCiBZoHWBW2uIC
# DATA d9pLENTGC0U3gbpMjsfoCgqPUsIsVPPzMCZ2C6arAS5QBsplsVrGJ1x7MzUE/OWRvbIRvnLeGVLqzVC6K89XujCFFOnS9VVr211/
# DATA VmY94TFdSRGfKol8Per3NFW3p5IPO8CUUtXwM3X2X49q3tTK/6Wo4HPJuNepkJ/hvAQB51ahudTwmQR8Xcp3Q+9+FY27q7dOO9Ff
# DATA 2u8sFzZ5hs66NzgehjTzHFaaBReuI5EIASh3HcnpnHpu+N00IYS06zNIrngtinPsBWvPZ5PwNSvOW2EbvaHWJCo7qeZUx6GmSavY
# DATA ecq6HWK+rFbH3tinErqBAenXjJkOn98UpeZmjTZABLa39zkex+KiugQLYn+3fc86J00cAgxibm1uvb3deltscK4PKLuYGk8SqKC+
# DATA tb/7rlkDErbjwOUsE53psEg6h8PCXPd/e3/aORgM4tMjN3NFXP6bTtxDuX0+evFLzMv1AXy1PBhS7kUyJWAtA2Yil+KZlNtCAID+
# DATA lWVYuqMrV5U3MaKwBlGFeUJ+ZmqskZZZXY2fQ2ftt9NU1RpkQJsSkX5SSqNnekfDBDSIF6gNEkZCUu7Q9Hq4cjDPkaL1+Mb3ZWIa
# DATA vUzP1MeLKie2eSYrvFAhHuIV/i28gS8OBjdUCEB6P0JZpY2DyRtQ9B19FQq2W5zL1UduTLgg7dbXNt6N5+nKXNeyK1zPLAd7pgK1
# DATA OJpVvlLTq3dFRycTpCHQOrIpL8oGhAL1y6yb0ZWbfzW6R1plaI9S7CIu/ln7HK5bmHGpHQ26gBs/oiwxOs9SZWGmdlbRM09oLUxX
# DATA UkUjS0kyUMIuVpfOBr8i7vzPmhlbOdYgq1wVcnVCnrlPLj9/8auITlLZa0oHk4/v6hvMYVtIViXj6DKsmBLgMcyNTePg18WWU+nZ
# DATA 3a6whcLLPhdBMzZH6+Hm3sO1/fV34pdZZU6sBIv8r5e/9bOl/gEzpUI6vV9QCsF4xqLOvK7lMXnOEvUcs2u2kBeuOlXnQ+0Gsp34
# DATA Tj/ZqYiKM6t3s+c4+R+MNDquw+bsdDrZ/gVhy4CdaARC4swcRcFeX6SIy1cw7GRqo75SI/iriJLGVw/CkIEgwgg17J3o8JxiTEfD
# DATA 3mBSiXbEJEAgcbSDipbFQXcCl+xAraxsgOjUYQnvN6KN6Gg4grxmStHZ6bVPBsNk0jsCFeZkSOfLkUyLfiWTfYo9vmVC2OdXgxrb
# DATA Yabp68q8yCN/8m3mlgmHQx9KucLrU3jaF6mMTSYtW7hOevZoGRXXtCgYgL/37t5+/WFrZ239e5AxRXo2iYvgzqP9OGukwbypxh5Y
# DATA x5Nnx94Ggw4RgGOkf/1OVks4/7MythrHlEzYyrfeoMLqSuo9njg34M1JhH41/5BcEhRcp6Ti/ayXiEk4scF/PJVSammVA2bQe7qH
# DATA +IsFM8dlZf+UUiKePOw93RyUrASYFXwJeRW9KtMDIDBAa4KvJqZyBrSBYO3hHee6uIjTYEDR4KWo3enwfk+mI9ErjARRLxYD7wB6
# DATA C99OC3c8m2SgbgUfJfpewJh77gtNCecPLYTTihbNvAPEDs9EnaIaVnV65lVrExIiwah/LmPJxBYoIYaY89bhsHNu42pgIXXjDNgj
# DATA uoNOS+IKFqBUWiECUyzE6wShWQZADJkRUwIqBpSUgQosiMUSQiwi2kKct+kH3cHJRErcYMyCcbv+pvi6fjsJjf4JGqZJxMA6rCk/
# DATA xcVLoz8zMD6bqEw4AC2eEW5DHuT5kCkaYQVANG2Puy1GC8De8GgZH8EEJSaIBPGfewhIjDcfbKGYbtnFcw8pb3XpNghY0rwVv729
# DATA e29zY6O+FV/kUPHK24XMRgo+mvfr++Rti7+QmhnyxZIcEWfbw3XHVgDTjOaNfeHCIbI52qd0BAkIPoV4EZTcFNq/mOpnm9UbpcWG
# DATA qskK69TZvN6ennRTOyrRGVP6Q282JbzTYjYuOOEnwu1w5auLIEufU2we0c/p09LVp5EIjqN55+8NhZK/ZOuWOzJFwV6J9gORxzl7
# DATA trO997Jd6yNHVhRmMKEWJHD0OXejmUliXB9hS6swT4u37Y/bg+S4Oy7X4XCjWEFWv/HbgjIqvUQwx95Eq+aWou/AraWgy6DK0gbJ
# DATA vTZiZpxPAwGRVg/PHYT9dPpSzHTHMERYqFkiwuH8TBgv9BVwgUC8E4yLZ1yy3e7jHqoXLr7uLRsiTOzpSxInbr7F9hHFU/51UuXK
# DATA nbt/RUQJKxbAcNChYV8FbWpOzfH/0KGG7EuTxGgrVkg+0v1q5if7lSudDalETmLhN+T9n4G8bTXu10TYJk17tpnroON0mdq6HKxa
# DATA lwMw3b29/Whrw70cfKVqUatD3yYPHqUAgu1k+paSvmdVnFNZaiQ9pivoktx1NOaiM2wJeRDg4aw7pvk78IRwAVKrSMccWibfax5K
# DATA KURA4xUF1YckbDwPYwE6L4esne7v+LUwO2yZMQX3tte/Vzep3KzP8hhFjxtT+TSRCihy0SlJNQxhrmOharBaCXR913RMYEUV/mkd
# DATA DzFZECZY7YE/PCfXBDpqtUCKabVimfV4nKAjh9h/+LmyNj6ZAozhDv6iMm2BhbQlZKCjVqtovAn5yVptfqWgXRzReXMHNeAMNIzf
# DATA xP1sOJosKpdNabkJVmaetEenQ0A2rhHIMYqH2mnSQTZAmHQZdCqmoiyRMLGsDC1pZg5DxkFmFiLlefHNtN/77cNuP+N3NLNlNwHe
# DATA oOkVoNo043dG780owbiU3AkOZuWy+AdKS/0ThKriYdqd9tjGuuSiS+6hm2/9KdzFd6eU74bcSmhvK9hqyBUCtKKTKoiGKnYorI4D
# DATA Wkgzb+BbZN7Aj2LC+BOuDn/GleDPOOsSHT3cLlGQiTMJwPtuUxz8hJ95pvkbz2p2Ix51WpBuNoSr23SuBnhH6GoRW1PXVaygw6qc
# DATA tuzKzD2WUaPGn8CH+LXX0WsTQqUnvbRbVXHhb775982/b/598++r+Pe/AYhm0JIAeA8A
# END_REMNACUST_HELPERS_V1
REMNACUST_INSTALLER_PAYLOAD_V1
if [[ $EUID == 0 ]]; then
    bash "$directory/installer.sh" "$@"
else
    sudo bash "$directory/installer.sh" "$@"
fi
