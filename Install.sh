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
HELPER_BUNDLE_SHA256='092b9735d1f8920590eb9fa47c91a91330f0e984f444055a20d51d76b16c9002'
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
# DATA es0X7xIVNtoN2HMb3p33vd//+0b2v1HA/w3u/+6Bdla0/0G3+739/29b//dTrBURzHx16CKThDcp/4ulg5LpdEkaR91Px2Oqkcb0
# DATA 5Icp3iN4X91fvp5TfYuzbJaqL5c/T+bqM150M0lG6muS/vbFga+Wi2Si6wMHGfop9Nd4Ore/c8lgzE842ds/w1svyhxmFe/58fHZ
# DATA wQkmZ1S+nn3fPzl4ebS3//r0bPj5wYtXByenwy9aX0Ozg6Nn1Ob7Pnwarmu1d7T/+fEJ3WhOrlo8IZaNNqqfTGt/yi2Hn74+evbi
# DATA YHj6+R6w2d2KfQtI5QcbNe/54YuDU0xHqRQ3eIXzPEVVxW+2W6LoNC/7zVET7MuLK8Ziw3e0IUu3R07Up4Is0S0t21u58G3Lyxmo
# DATA oOeuQDi3Rl6vA6481eoYoaXEUYK/O9YxTciS0Hyn5YpRoickBpzz3TKl8Hfxk+FH7bGq1LyXez8dnux9iaXle24RDXqECw7P2oVH
# DATA hZNlURUXW9U1xMrcURwCHFWnIoZEhui5uuJkxJeb1InAdZk6ua3E6lTelW3bkCO+1AAzqtVlufK+SO/hm1jdtrzjrS1KV6FaU+o/
# DATA 1U92Nq3TD/j9vLF5Yf9U+7j2SUXFSO894yD3FwjzEqh0cSbM1x/iDQmxus5DEjUx7LOgqyOrlU11iIZyL8YJHxFbLOewebHGOIZW
# DATA MMIrpRexHlGSAzqwniNXjqm2uE5Rzbuv+oA6u2mgUaU7GxXdtbOODAPeSZPw0bHMfgVv/UVcj9J0UjWdwq/WTHSpbCAV2nSCTpYI
# DATA uzaB8WO1irxDQ0xpqjKPrPk/9lv3LcYzfTOfLMc4TRdxZs4oCa/FoiMzJ8xGX+vS3pfz5DJVGbxY9pDbNuJZxNk7wJYfzDE+NLcz
# DATA lUGoForEYTKTh+c7m3iqB/u/YJDweVkJZQSrig/trCIUGc/2zvb8ilRQtDcGPtzf2//8wLflAG0Q9X2rfUd7Afut1R5zsv71LH47
# DATA 53tDnFn6clWRWQ+cF4ssXSmHiYAyC+9d65dyIaPRMWSsYBaCAuHyI17ODC8Pn1eZDfk/ZH4k9KkgdmhU3i5AaJFy7bwpS1IdbVQ2
# DATA auetC80WqTiUZnc6oeWeAUCgQDflYnqD4G1WgDv3OvgZhqvbu8rUSQ5U9ZRp8DaZLqe7iskbDvlgwc3i0fJV/H/O2KbTDlgxDHNS
# DATA lpMgo5oO5oy/degcqZEHSOew7hUgvpof5NgsDqZmLLoCb1d+plMIVZkJ9NlyaIeEA3AFef4IeKnW2SJN/Qlm2rhUUpR1+roFrpNR
# DATA zQLrkgUcHn+A0bfa/d72Y3AlHa2MLzO2zrlhz/q4cyxiEvfEuwpbsXSHtgibOlbxN2G4iq7VcUfXlcKr5+qtiwf31etZvpzPKRtV
# DATA 7SgFd6X2ry9hGTo1k4tvL2vLoXK0WzWag6xvNCQLLbpw3K32wh0z1p2SPVbpKXqqKk/JfsO1JYVbnyrkkijqaKd8Qxq7H8yiXGEr
# DATA qlLz3FQ5pQLwqZyVtLFyJOLqmROimxewxvDT/PbPQcOv/bkonX/OGufXoHLW5OjoI8Shg10EimrmrMhaC4tcrEIjEVFGaotsDr0D
# DATA yLnEO+BhusAeTPWYbwq3ypl14cbkpCp3zLBgTnYu5w4XCq6m/yPfaYR0oBj2N4QDC+WZ3ZAvp+7wjg7IBKDqdiCFiZXwCD7GtLWO
# DATA i+JWsGQRV4qXhDJga3UpSyZlEx05+A5Xf4dFGJ2e19WZ+LSOLnJGZ8vlAM+7crNHLhuTtMfVKj32GSCHw+ttfKcsDbmvripKIk3C
# DATA rlwk7NvpRVf8ZauFJAXWKXLVDOLP3KKoIFDzMn51Px9wHS6IJ4ch+FHKRdRwH1QcESOs5qNdLXA0Ju4/z7yq7fHF4mtYj9PzKgvS
# DATA l1/a4pha85GV2kq9ebn/EiF36d1C7kqb8kpR60leXc04xftKAXfWRadriF9ft7dCNsC+zHkOmfo9RGaKR+uXSpJvVzrATWS9AptA
# DATA +aLqrLHU6vYGtZrS6LVicQwphWhgWFP/zBzplpXEPfrxxzJzBcMOjnG3uvz6HKILunP8TlKmOb2eFrtq0Ypa61qxvaoC10NQReuf
# DATA juIoKmj9llJdsBvlzHjBdixW4LvHiKyD/go2gm3RiTGMg0bk4KvwPZdobp33dy5KDELHCKRtsN7kc5QjNYwoF/IVmX9vXXHV9UJH
# DATA 4a5E+vw8kZP47KltjHodsYpkyLomVytfl+wDdOA2PoP/4PFl2vfp6Ge7Sdr4FNf58LjKfddKLQcgqYLhoFxfRcNBNPdHyLwDd5r5
# DATA ithTKqCcWaZZiGuYDZ2SSeDwfLpgt5LtsBkkGdgGlilimFxBquIgULH8WF1hg/KAdMWth7jaGcwBxNVtcRHzgiOCOyURyd2Xuhz4
# DATA GZiNUulXv9iQ0r3ay2ieKNHL2MMaI08qZpyGrjzy9dfFnx/ngcBrxldIVPBYKZ50QeFijXBhoTx+S756mhk3qTFlqRs6bobarNsV
# DATA rWqezquKz9XWcXf9msPm1VVNq8+1SjWL4qxMpoQBCCm7Gt5DIiVdLuZLOjdgCLP2AA3zO4p0b9ZQbqkMkBOOD4mColdrNk75oBEB
# DATA cxZkh/BLdVWfw4ZEb3X+iBCqjxix8HcdbaHugyDodOBP2bEczO6nJcf36zaCXOli8W3N6fi3KjEytMqyOM+rjDfcwKRyY0UFgmq3
# DATA qStqi9BgQaGrtuGiPmSfPei6o16+qVVDL/kFe0zA/CFHothzSAVRsHFDpq5cX9rFVnxTRJwRU3gjL6PyPAH6frtD/0Wu3WxeqG7Y
# DATA fqEHeAQqmF3G6B23JVkdX3DrSVrSHDpSUGAQTelpXL+co1xip1B7ey+t81ZrR7Uy7cwtC7pghfZQPtGfGuhA4AIbrL/UNDuh2J3Y
# DATA P87blRINTpFJwYDR7hTUd3VPXxycnB4eH6mBubJHg32ij3H1Sa9SSIyjGeq3ErNCy8WCUWdZc9/IhHMxwXcHPcaIewwrtN3E9lNF
# DATA InizNlXaUOeZnCqgaxbYIRwiQ1NWxVn17xpT5HASxMj6PZZMbHtXuyIxocZ4I3dUp0W35M5aU9eteawLDQs+3lVWOtBMXGy9HYe3
# DATA 390rgBzXV+3uztp4Veu2B5xknd7BEKO61wnZz2yx29aXuiueJ+WQV1wAav0f6eK33AW6Z+3tt2wSPrVtGUDWs/tZR815jeBUN0JS
# DATA a7VF2F8gsmPIbJGlmPLZGF4lvoU1/EmRt2Vsqs41mh5h/tKNbFzmKKsaqKw73ijO/PXbZpMjXabNmjpAjxSB5qSaujhJ98sm8D1X
# DATA f4mmBPZxtyun+5SBa7oBxFnr7j1UGGflBLhpXBbSWVt/8dFouIxnsbrsxivcurrqc9AHqe91N6jyk66nQZ0B1Of+7MOAJWcAuQTX
# DATA K1Cx4uyaC21FAWaERBbQDV8qxfmUOJLDLr2Vq26oHmahN0lSwh321JccBrqCAeAFXReWakxFNBcmh8mQSKOkfFFxrau2T/D++nGi
# DATA 760nhRhzjQLiMFQOTCUhIWXiZwzLj5O3u5WGGHibGAVJsl1rA9XWU9Zv6czRNccNnCKPHCak+PZj3tNOnE7Hba+bmmr/asvdWzoh
# DATA zfXZe9VDedEOoU0hTbR7YvxQelMzPWlQZppyGr2jb42Dg58ensKWkG8gwg9evjr76u6eEisrT77v783oriUr+I3XN82Xo0mSX9E2
# DATA yFHWmz2g7he9SvKS7uZZGoKVgofxqXzIArZMvASmwFf6+Sq4pBI7sPiDpOmVzf63YUb3MySgFHXcvYQ3cT0Uwn3ZBdH/uqyqtD4G
# DATA Tl7T4foCCU6zIprME7m9wtyj8pHNSazfFXL1m0jPTmUZs/0fjXPxoSjvHpAGslDJtCupBMPJkY1sushiazPZvgZX9VjryRAioQ3v
# DATA vO54cO00JXpBh+vBtKz9TgoPpHNFa3bpALQOqJ4axggqda13PVAwoFjD4N7GhKVHt5bg76ObI019M3h4QVabP1DaQFUz0IikahGE
# DATA QEOWZG3pugOiRk/KX2WcW+86xvxKJ3bBAy5ZoLReaippQpaBpqsesL7KXyyNmEFitbj2cCEMps3/Rc4YFFNvv/v8/1ar2+6v5P+3
# DATA er/P//8u/m1sbJzEWKHKz5dzurAmjqzKyJzDLbWsA3QKYEJoBI1DVDbGy4l9N+096f6Urv8NkvSXI9Fn9C+3+iP6XD3v5ODV8enh
# DATA 2fHJIWW684EkKQGD/obLqzBrJOmTSbpYgEn/xFxgq8vErPxUvLZpfR+rlWWc/koeF/uepKCBlUFVfFByiwt3xmVu7p+rqoSz+ktx
# DATA GPoder7z+MZFQqqFz6vFYp7vPHlyCbrIcoRecT3cSWESd85kDZiP6oLhuPMOX+59hvUHC+cgxI+0c97cHASbY07+qXnPDvaevTg8
# DATA whx4iuGqQMs8zROqpqRvTTDZf5U/rDjXyq1Eg81l15Iv/YcVCv6qQujFVpk029HNFBiww4LJEEtyV3lLYTp5uqCMi9WbXnQJH+te
# DATA I3oNweX3rXCCTtPGKBA+5IKRhxHf1FiMOyi8WtEH0wWpoVaPfHcBw/nATTjOjatVC5ATWISz4DI3FUR/uPL8GVnTpom3eo+i9cYj
# DATA r2dIs0sKfJlrJRrciVxkadUevkHv6TlMQYq1jd37BrnYo01LVKPOZkHnehFXCrKir10ub3C6cJR73o48A3Pno2xFq/Pahb2gAHix
# DATA 2PLlJRV9k5ESdkoXgbdmSQe5eDOYexbvCv4UkhFoOqBZSlYTjkRXBluz8oNJnjK1kwWai0sMfk+CPM4bhV73rlOwB4P8Dfb8jIoP
# DATA oueGO8CzZ/QedOT/DDOU+fcIO44nY7ez8hUsnRsn0Lv4kKcl2LsoKa6lKlhaGwdT6/EkTBIuGijm0N2MVz7XarZnbKJjf4qydtbc
# DATA AFq69mW3fq6F59x8uXCjafySOsJDaK9+jEpwncT0kFXhQm4far1868NWE+HUDNe5lVz/uklSujFNYboYJ6hal+Corn606zeLjtwz
# DATA Lm2pXAbE9EQ7BU0jiCiJBpR70N4jc5cMOT52La2hkS1n1XMpaIlF+nB6F3VOAROnbhjMF3gBtEyXf8RIifrIoOxOQd3fatYN4DUn
# DATA C0WNmC8iaE15OJ3HJ+II1cOSwBrDM3RQxVGu5zxJpsnCzc20MsyLYwNI1grykrhtZNVHyPfBNuLcUXXzHt+3xZeMOqFZacaRWTOd
# DATA 2ySeRHwUCm8jgDd3+H2O+cpYWItwyFJLmfQJla8X0quoOosBF1bUhcydFCm11CyLVi6fu8zSJd2foGYGQ9hX/qkX9d3ZMjaYjpj3
# DATA WLxA5t27BtHeHSYWf0ydu+A4K6J7dy88rFqlF7nGp5TVfRPHcwEOLz8AZqr2Df1m6TLFTYSYbTdXcOGgWBGnNaRlW0tCY+4eVSC/
# DATA s/WCEze8L5Nb98cM8MH8hFdyH4FVVV11gZwkYR+hfVtsceU49VOVHbfToTUs6y/xde+RttPQUUiXqUZ4UI/1qalo+ZWadYG65uQI
# DATA AK7rzoOQRwWwNSmqAQxN6t5dzkzpdmXHDUtk0Ervk/LdpiqdLoBzhoW95zI8a0g6zIc2+30sTuepiTGJcx+lyxlZmo4nUho4em/J
# DATA xjbDW1owHzbG++ZAEN6DUt7Ma/GpdIxdySkaO/pw3dEJZ99YsVd+4+Ku/vGu3vQ7ZSU5T7TMFBQB48HNE+2sF47sid0FuxlZf5xl
# DATA rrd3BO3e3BuOdM2AEi7+4CXo3/e1eBvD+4iyTYxIsC0TxZMYbdqnwFN8KsJbV+xwDkRIqYNSu97V9VZWN5tSHV69NLWCzsZL+sNd
# DATA v/W4IKWlR5zqj2VhS1keVlPMmsisw3Q54evz0Ak/uVWKbbJYtzjc37iyj4sKIL8T2O9s74w2lYUYnurqwXRrumKwBUqp1L6Na/0b
# DATA F+G1TaJvUtCXZQ/GNfkqpl1lua5pj6zWKs/LCrD1urIhH/BlK0ntlsUVl7C6q42+kMz+X885rIs0/A7HeKD+S7vf2nL9v81+t//7
# DATA +q/flf/3C4mq6nxA4RxykRc7XcX2R4UFLHRmcPf5ewt1W+51/9b9V2CHvQKT++0ab7Dl+5V6LXb9CT7oTGqrnOVir8NusQyFlRjN
# DATA 966Rpnv/QWZKTLpazt6Q720BPHESTEdRsOMcUbCsvRrWyChGaBkipQhSf+6RI35eUiFDhbw5VLUILoEf5WD7KOVHLm+m+ZgomZXO
# DATA bmn51OCJKszCl4GsKvoTWNzS9zR/3GQnxfourGxWuVqTkwy5IgCdIHAeC+Xxc5jjferk+//y/pdc21sV8v57+PMvH37x4S/f/5NQ
# DATA 5ub737z/O7zC/v0/YiFwXclD4M+tg36FK6jl8k/7TJ15JudTH1Fm/u7BGVCtcZkBlR7HAuS/eWAGlDhN2um74LxCad0XO35ARBog
# DATA gTJp8Jz4s7lIKJCloCs4+Sah5RwXGJQDc1WfJQQlJ3pmIW41PWieoOMNaeac8eHeU46j8M/kjBDcOT5MDtgSbPo0OF0ok8zsLOg0
# DATA s1vijQ7JwmooPzx4FvD9/6XwyvXcCeu/+fBXRFJYyR0+Yfn3D39FNeE//Cd4/A9Ufv6f4KV/5iODJQX0hVgsEOkYAloCwNzUnbJM
# DATA QME06nWQcIJsCh/uHoT5v2Dh+d8gkb//O6AahOU3XBYfy9IDpViF6bHe/ft/gqn8Ar7/9Vp4iWQAwrqJLBDs5wW4L8ozwuS6s7EV
# DATA WHqnR7nbfAeb+G4T7JHl28132OFdAzh34/LnlUI61ly5MMb3BLGsnnfeMZS68N+FGoyHqaxYMSZsQBfn0RKok0nWQzYmnPO9j8my
# DATA tLkRLAQsw6/e//OHvynZxX9bqZWdu1pz5/oj0fGHEg2r8NXsxRPxZnr6wk12YHzTqTGj/dv3/wBffvnhL338gx+AzGB29/Ksxx97
# DATA cSE2VQDwtrTyCgAqFri2E/qoImHfeNawpf7Gp732a5oo3w7BP8Pcf/H+n+H//gd7797dVnbdCeZvfooruVcurgoESUmlsiGhqlkS
# DATA q4ptiVSTlKvKFIIBiUsRFggguIAomuZaTpxMOiueTtIzf/TqWT09WT3/zlqVip1UbJf9FaSvMJ9kzn6cc/Z53AuQUpX7EXe6RNx7
# DATA 7nmfvffZj9/+YoG1RlKMyV2QfmPfyCVT8xp7owRXTzwPEWvpOdH0/evWfqEOwAqzz2KlNzodAkVfwSOxEhwG/Jxm5mAyOlVXoo7+
# DATA pDObDJicUhfeMadEfEXSCZXTsw8EBue5LCB7MUKMHPEXTIh/+uof1d9/++rrRM3wLzH9yC8wCwjsxN+8+ir5uD/9ZHbgB3CX6ynF
# DATA GCjGFRG5MonggEX26TUiOGgwtRs3bl3pvPBmgAH8tGKTsAioBRIdrqLW9HAain1OQh8geVnTl/gqZMYlkd/KOLVW8KPIKP8LMsRf
# DATA 8CJRThXOgZKohaIzos5MgrUqephQrW4ohe7uvhS92r4RlVhTq4Qz7cNvToHLBwwSvtUCeWhfy0JtHLuWnEA44Y2LrKHtrMf5jRv4
# DATA 0omK4Y4YqQQzsKLgYd5pQcSLh5F9V4WJ9aZw6Jp650WPJDSBW7LpblANbIEWLc4OVaN/mALyxhigaZxyK6qXWnyqtqCb0EXxjTMC
# DATA QmGgyXNetDk/qPlsVDC5QGkgrdxbfxOKMIq+yjPj0AqSzVRxkOJgP1LKn58JbDIc1Rx3AEfq5DE5cudCtYDeLagmlEojo/4P2Os/
# DATA UQP5axAflHwXip7q0ZeKrPwM+dBX3pSA+Kq+ev0X4ijCQ+dqhPTGwC72j846HCfLQGNyz/QjV2sxqkVQTHY/WV9WhWJ0TwjeX6qV
# DATA JNKuiHxaFrhMHUwnTSU/vuUwe7ReoM/F7KR2QrHuJjOrKPfdMl5QvotffRkdvBo3rNW/Q7niNwlk2gKSqR789tU/C7kBaFTh2DkX
# DATA DOhn0dzRqdREZHzIKsHRvF90ugfFaDCbsjN62migexS+BaDLoiSWX/PQmoEQwLAAgROgQQUWF8DUhQaFSLU71Hyx+Pk73P4/T6IT
# DATA +8s0Oi49gmKhpoG3fQlMDPKPqaP0l5ABjY7TpRrHFkFn7cW4g32OnChi0ASp0Ul4eVpZnNFfjybhLg8+1rANUT+E8plXRMOpaI5w
# DATA q8s65uQadzQ8d7p0qAcqAITRdxdThfaZ5ND1rN2+xOFDAmPkFKCGvwDm8Oof4KAJCmpo7tdwo8FjqUWY0gsNMTikjmU4E2JgNp12
# DATA sKayoui6ltRz9eXl+8yfqVH/AzHY1/+r+vurOSttIZ1ElyWKhnaqFLcCT/2qQ8SkmlNwFX1Xm7/G/xGWFe5kaln/jDQzdGivwG1w
# DATA bFKGEnpPG6JMzNFln2xTrvG/YO+VPPQ7yf2Bktj6h9YIChrsAl3oqC1msnetM0TPKWVkelYPk6g7GIxOSQfoT1xdT6W57beNTyq7
# DATA rq61Lxxbvu67PZHmEW449FbgiwK3vIA7E2Zl/Ac8bf8Ep6vs6GlBDTwhWk7LS8G6nPsiNLlTrDvCp5ISRoV5t12whI6HRj/VZ+gi
# DATA vqxF90Xeq5Fy313R69ev34ce4dqocz7rDpDS9/iewl7yQ23bmB53QWPB0W3kuGipKxhPXJ5gwKc416vFIwplATz+2kmhHOpFD4NR
# DATA in5SgfVipYrg9b9IFcZ9Cqb9nZaERqqUOjRKF/5APw8rcBIB/+4bKhlsPlJ56v4Rc6GCRlIduQUUVGUCy2UAokpZUal/CJiJxIqD
# DATA rcCVYsJ67Gmx4kYFzJOfON5t0eJ+pyw1JRwrTVtzv3kTlQS19GAwOqBECHT1KfGAIQa5IOyUNxOXZZyteYzTlVUCcCyudCkuYMKm
# DATA 1WKcYQ384NKi2u9FTPMFFrq/+0NgZmDtliZGntyaKwdRLodc5ijOEVAuIZx8uxm8yffGiaLVmkc8KajAJK0iIbY5fngp8tm3GV47
# DATA 7T6r9hkyBtHF6rM69vT3kYvcVbdVldR+cIsNC1WdixbWvqFXTYOuA37pe9I2RzaJ0DjTIrn+B1QFmbajfslazSuWjPD/IHTYPAvy
# DATA sXOv4KiYTjXj4Ch+CvVAqR5Pxk4OfQKRiNX6FdX5Odr5t9wO2iHXbU8ry/2J0+rJyLzF3D79mdGnN2QunhoRP4TdZShSwHv9uokG
# DATA lNbMojg5SfaHjYMZoLaUVF/kpfXom5o/M+YKqycmqDqWz15D2NQloCF5h5YAijB7xTbxRIU9pY0CqEj4fTbHe5eY0e5ZoW40Gy/V
# DATA /W7tij6HTjaj34f/39rarbUg/nv19u3Vf/H/+5b8//Ym3WFBh1JdaCkHlmJkEP9TcIwDaBPyibrB2mBvRadAch7NplQWcUVUEfAZ
# DATA 7w6KxVO/HY7GZ2+e1K3/THXe/Jp2p4tHkutUb5MBiNyEPOM+AzdmsMxif/gZjiix5VDNUoe/ZkP8200hBweZ8rIMFaOcQmAVHHa8
# DATA RXdQl6ZkLYsGw7AxilTroVLKNjEqL9sZkB78w4xtwBMYz92WmOk/UTRAxyoo7g2ro2TJQ1BeJY8MeSCZ19JBqxNZT3r97rPhSAnW
# DATA h6TzULIzws5MR0lxPDo1GwWJHG4UlGZn3BMKIMMdw7Zv9TFZnvBVPRmNaXc6MYkM4IhTSDm+5F1GJ8Fx1Q/0Tcu6fzYo05B5WYky
# DATA 58/GIloF8Bb5E/Ye+Wcw5LmpTvTIKBvC3OQ9YQ/+H3VZ+GfQsAUNoQkQ3FRct7ZoWh+dTkjDHdmYZbc/ZprgiCGiZCfQY9x8s15X
# DATA 2sesfRTcKkif/bXvdqGuY69+5zpXQJ8NVKy6gU07XQSwkF7DfCBMXj65yWzyvg5szpp1H64nNraBcY7FBJFrhvoYIc2708ZuZ/PR
# DATA 9oONGiEdTzvwzvrMQsE/TFZHii2WQ9ODUxt/rUgL3LxHeLfN1a9Fdsx/wlvqF2oe1ZWU7p2/Qh+b34IO6XdgX4ZlUdfQX6uZDe7k
# DATA v3n9M7K/w+37n8gPEQ32v37971MXCLLDc81XVZ5tx8kihUdp0+5HgAOlWJBmQvDPKepV+WfyE5ietTVM0PhC3bVArcuzoR7gFZPg
# DATA JvRT9dtPAhLvV9PqUtWEFofqCPS5UyjXDacQD+4BZM9ApyJcZXP1BLW9NS4fh8LmrAKwR45GoFbXRKdgEhfIj9iQq0Dk/bT7cOv7
# DATA 7n4yulNTZGfj47CIeftgc6fi7e72fa/+Uo3r4gQSth1SpS9g0/1KbkmykYtNGXckrOgfUS/5iE7Ve++RgaP08FxiYH+n9jspd/4e
# DATA h/TL5PWfEVEDl9zqAanjhN7f/8j+u3oi4CNF6dDeDAqkX4EHr3pELm810cCdVSVAeK18lUD+DuPk0R2PB2cdl9rRPxCXhRd5h53q
# DATA SwoWaZbkDUE5YgQ6pFFBlgYqv0/nuF2H59udnQfbWw8/V2cVf6nttXF/b3vHPNja/mj74cPtTxlMVV5C+XyoYkd4OmybjpWx5px5
# DATA cdRRE2k6xSSiXU/0E6IObWeHhwRZW7xMRUySREVElOJppi5Lc78iL0F09fk1uxvArgACzL5OQHqpuJAhHLdaXNG49iKgd7FZhSkn
# DATA bD771g5XTwAhOGBb5NHvz8dSFFdRVX44UNKl0zLH8JgrBfsrCs0HCLSdfk+CuAfRBaFeTewmMixSOmBSveQ9bobrdmbSRntDG90h
# DATA unN5K8wYGgzPrC2tK6jvIytCXUvrZJ6oKppRSiUbTeGCkptPgkEWAAdd4zEAAG3EZ8SR6KKjIMcqp7fMhL1eqQ7HuiVGshRUrV4F
# DATA datnsnJnMfWZ81SnC0g0/0FRyL9HCRBdB3Xb8LkWGMNdkkn5zt44/DHiPNtO2plmOyxE08DUBHNoQoigBG2q2VBjvfZSQ4FyLwKJ
# DATA jCnm5yLynBLKkEp8TdaIRDEmsCH8mhyordkEuQq67v8DOhiiLyGK3hhLEorMdephHZxh+a8UUJpJ7sIn+ynoC3b5oXFLZczlzrG6
# DATA FupbnImnBVLhch3hqc2F1dxngQyM7/ChumcD7gXfu+kjtKI1VygHDT2hoCPtSQ8XH/emqCpoQBfR/qimnbpY0S5/M1OzoK3U8Hus
# DATA Lsuno0nP/FY3ifkr9zc2nuJPpPLENXUh4/gaVlSJA39KHvDEIH6KHOE3CS6kEkQ4bglE9dd/gSanfy6/gBqQMauyqNWg7xirp5ep
# DATA zsODvQB//fEsB6RX+PNo0n12YtOoOOBCZUvBeEUaJ00VYK8UjRWDAZKdfPiiBipZTt4tAWqe52f81FQdi0rrTlXnITJtkv5R7YNm
# DATA /hJWZD95Om2/k30A+8CG2qgaOXoGXt9oNW78q1SSUUiXnYOSu8a1EkoQSFGNRx5dhRcEWAdJAkx5ChlNOk3oPtCQltmKurKjQfdZ
# DATA 0cIqK+wJXD/8ozMh60TImF3lnbABfuVA7arPecLHk9HLM1J/Uz+cQ1pPnveHvVZ62O31zlKrdzFzW/vg3jWRVrSx3M7cyaXqaH5r
# DATA HwRl2cIJukbwaEJ5lGVNQ0NqfgL34WiIaGn6wyUXDQskiNnQLsMwtg48PF4CM/mb0ilM90r/hY7tUPP7IuGQi6nFWwZmjUIfn/WH
# DATA js+7PnS8Q2BSTrI/qj0tbiD6/QTNt0+Ld7La/h/dVXu1djcLoCOFNwSNh5MZ4j/qLOEC0NTRo5uIuUd/32rTjotZkJQohtxwVTis
# DATA DiUgi5/bHPehQIoBkATwqSC8hxAwkOzxlOmOSMB3HERFceq4L6ozeJtLz1OKRKVK4BH/rWs61zWF2XDc4CrA9ziiICvZE/o+4nAy
# DATA RP7OE0pV4Hk7Rz0aVuXGemPP3zEeFg3cNNBAliz7Dy+8yy3Oo8Zzw2zt4d6R2QULR5vIO3U+5/k7YCpwuwQO8QsUIH4JsgIKCV/j
# DATA NfMX9ORLkCZ+h74KXyqJ4q/V098g05nkECOREwW5Ky8xeJGBSwyFaqBCybx5/VdpORidSbcJgDr1RKhlAjmNWJJRDFslHBDAltUn
# DATA mSOpHrOECZWb3EJByvIgv0+oHEVWZvRx2D1Z5b5qq43oqUaTFWQWw1zgOs08NoHNBwmo4K/y88+xRSek8fIUs0bv8d5775U3gEDs
# DATA F3JFVO91Zs1eX0eAmPVg6tGUcx1ZtaX4rJh7IjMx3dDwBcKOgX0cBcm6zcZhE+HN2AcSS5DUDB9yWC8Ch1bJlCFEmalzn/5yYF33
# DATA 7V5Dba/tENwI8AOt9fBgxZipEK4YTjJxMILd9GQXLflokwgKP/3JaIg3YppRdW+YUjbuIiIRlYQ58DyBgKc+NxO/rwV4WBL0BRO6
# DATA F03s+DKjTUKyR/706xepcCvApUQtZ7Cs1BeQ16ArNitP2w1xWUzKE0cbwDmo+6z7xHYjWRuwkD6hVq73rs2RL7+T7B3niuMW00Tv
# DATA OjhN3dn0eDTpq1PXf5Fz4OEwP4VO3WVxlrIJkd1rDICs09EozLlxpM1T/WFZF1CTMuk/Q/zVlnu8cEGEFt0E9tG61wVd871AIuMH
# DATA xoud2F9eaxNgqhaCywRqEjyNFK1a1F2NSsqO80aUzoi7gK3pXDXTpHW7cIEJ7fKXb1FJ/tzu8Df7Tvk2OqVDtfqQgk0AewUEnfED
# DATA zUM3D7pAH035IBHInmKYP1K7fhmDUK2GhB+jAMhQgfxIHQ4vmNRWYk9Qnd3bxZmC5o7SOifb0r3UFAd8veA48qTTYPBOzwOBMSYt
# DATA xzCMHcuEk7rrb8TG5BoU1WNlf7P0Rmpd8TXYYF/JQpPxaMDeYPhMLcAy2sFn7F7oAHNK3Yv2io+gHu5zgnCtlqgnN4SuBVTj/UM0
# DATA PjM+ivseHXd3NZnEAm2vTSSdIfmVDuA0Vklv20ZlhGh4xr2/gopraDetxNSuTBCdjAsm9DHwqYAT0O3sa4/fg9FoUJNYcfw3DXp3
# DATA SqtgCAcn3NKzDVsFhRok3s1EN4+fNdGNQ8kz+Rj+qNE2krY8HZpsrHnuB/Ta3+cT7kLTDMYOuOARFxdC1oBOAjFkARp+WqxOTV1p
# DATA b/C2/sgXAz1pBnl/cLJABrByzsKfMElY5rYbZyeDNOxfraICTPvYmL6Ew0BGaBw3Osr6JbIg52yFh0NkHIG1FqbT6A1ycFEJVfZa
# DATA m+Yq7+vgjtI5yRWv1A/Amo4yqvwNTIV/94cIEiofkbOa4hST/LQ7GDBO8w3+djAajQ+6h89lfaD560xymkXH3GW0flbcIdenmn5j
# DATA k/idjTGeT7ZtWAkcKmA6NUqd6hTia6rWHV9rLa7S/r/UBe1XYFJ//RdsGPqlcxEzlyzTFlzjUNGnSoHuzwVjAGs+XckgcP6vrBOK
# DATA XRfnboAW1EjXMbmV/cTo7GGigT5rUQeJ/WA06x0NuojrmD47BEKQLehU8wuCO0LtJyDqGJis36Lx7O+TvYe7JYNSSz2a9Izqmm1A
# DATA C5iZrMpeb82Fp8R+YWYEMOqLad5FSwbcDHrdgfryzWbgp+SRATrfP4FbOlzj/fFrdxPTJdfQAH3eVe8eab90008z/ppznsz4nMOU
# DATA Vc4HtosYMWLg88f9f6Jd9AuC2cERf7K393gXQETgj2Uc/y/QZoEAEVK7/YWHRaI3B5hNf4HuKT83URjlk1cCXgZjXXB5F1td0JZ8
# DATA ydr9r6vW9stQg//F6z/3u40WDiSVgp7Bz5ohq2Zj0w9fDxDZIY8p/9jt27dYBHg56Z5FG5G0mmRx+XtOU5tUmFv7rm1OQ9nandgq
# DATA 3ciEZyfWAZfML63XDNvCT/QwdjcefrS7t7H+sIM7rvN4e2dPS2tcpewGnbFIi7Ww03re7QOZMcF55Y1bnzUtu3nD+UQt+g4X0VKa
# DATA c0YrOxoeaXTu89te7Fh4LQhDDAYzQwYSZ1OS5bA77uNKgPxtd3Dd7rMLH0EAq0MD6a3FHC/+C5nJXv9Vsv54s+6cLIBUYYyVL5LP
# DATA VJOBW45FVWG3HNe+HtsamFe9Yk/h7R4GsUj3j0z/7fzFKr2wht1/YhwcYdY1lPDXkroyJST6uuvxAB6guztgaN9dvdQAbP/Vh4v0
# DATA MUrlTbRqcdydkEVmjgcIO4DFvDlQVnPuSBEDPNRKXgg+GRF5pDEC0xfS/fL6Ci9K21u9FThwYIHfir3k2QE00d+UDsZoAJNRM1Zw
# DATA x9BtR09yLWPgWXP3Ap40xis5OpVLXvyNNceLCZCVPplg8oH9VI19f7V9ub4ErclZhrV6QMMM6+KVJF8AIFxcMnM9sdVkuvJ6xZxU
# DATA DVBIALRA7rTsh1+0ncmo7pQRs+bLGf/RYkjFDT2V3iCN5NXfoejxF+i39gW4HPwSi1MALrnaaE8FwCD9Gj+l5yy4fsEPf2VAuWhK
# DATA vCuXeog2EHhJy5TqWbD3tJaZDffOYoRzR2yPBe+GU/T/Yrzun8qpIa9OROCybs7kWSFYABD72Vj4RNEDcsviE7fsQK/OyRJO33My
# DATA ep1vHrw8ZWJ6a1ZBTQze+sl3GqGftaYRqVhT3nBSNXXqifovOE7T9m/au7qrdSGNcjM5v8DEgXCbMj9JwdJM9kG5OD4G0Oam+oO0
# DATA AYizSQPhbtGP7EKgQldckF3Boha/hsVvIzLtCkswVtj1ReJqUddz2pojZpIRzfom5C+nTstCMtce/nOq6B/FxnCt5dcdk9agmDMx
# DATA XjgqKougio94BVLPUBm2LFR2bgcuAsNJ0BvVxYrelPVIw6TDpx9ix1pB1SQwrkPHWu5OIL+GoyP1N1hk+MrgcoVrccrOSXlCmQFX
# DATA 6Nx03mHL+rSl0ZSg0jlOA9AIrbSrilbHyishUCQ9rbQqy245aH6s0hneh2JkJfVs2PuMBsS63ahFwExlxtj6XLkOvQrb1OmpXkIZ
# DATA PD/L5AdTDQ1Oo5l33aB6+Rpeatm0G82g79STjiAER5O8OK7p4HzT+7ovo9UrrKf+WhnoC3I97RCdbbn6RD3d8SpxdHAkTbcjrwX6
# DATA GoKvL95D+yV4nxAMfn/YKPIp502ppZxxh6weLkAQ+j4BSg9+7OedhOzteOGcaYsCPUszzzyOJRzzOH1jkqeCPyA5EKamOUcskKmU
# DATA uF21R1ZedCcrg/6BRcpeUYJCunhIx381WhUjBBDE9c/JY//vKYzO4HkY33xfUbv3cFdJT/9Zqm1IWPol3rmkHPaldtZU//33ElgP
# DATA 51jbMc5T0EEDkTnoY5qblFOYEpe1Z1Kd9sN8AolUVRme/2bp1CB77/Y6o+HgTF8sBAAlGN0G/R/nvY7ZLvu8CaoXtNpfxRsMsUXc
# DATA ACId6oqmurwhnTEH+2W1LYcb2U4X1V2KbO+qMQJildibbZGtFuIsxEQ5FYcTaobunpeS3axol5s5ATQi3KQF6eEHBuEGJ9tGtJgd
# DATA xPNqgsX873SSXLww25f7VCHiIvEC6ksisgNZkqtQdxsnEHfBmJn/7PuiYczYn6Oq92twbdfXml9VBtfwkb5Lnmi/ZYzgn9Mthfyn
# DATA S+baSUL48syegnn0e99Q0Xa0iv2bBMDkWEzNvGXedupo37fIzDrqqPga8Tp7zpglZmU07wsIaMtpMPme2dj76S73wN3ijkX5EQ7W
# DATA JiARW/1BDlYiFHuq9zurGM2H3GwW+IsSvij2ks7CpWIUTcgE2tB+7uwVuNECC2Bf+/j28nHinJXjfkkvV9VjcVw456YRztSUhm/L
# DATA 7bYsRGPhdYzHQrHejf2TdfmSSK+X9x7DBsXvgA94JcjKrzaWK4RC6f05nhP1REgt/aNLC3Alq7Yj3U8ZQstzVNWg9P8bWdA8nQSC
# DATA +2KMeajp+HoR1v0Vo4678F+BwckaliIjjw3Yf6OFAPzc0c9CSfZosSvo7Q2qTTtSCAnTe4H1BPcTLxg5DEi4jH8KNu3luyjt3ps7
# DATA q6AUz1sa/7L3En0wpeBUI2f9BniizLmpiAuVcIUC302DExAoqYVeI75srhnZ1XjMcQCO/u/y9p1gEIH/yCIbzrTACpBqbcsVlC2O
# DATA 47Vs0fUPN+vs5CcrSz+k74W4BzTaHqrLnPHUY0afVmDzq19qwVwnlZIVMgEC+bPu4RlCUkxj1sboGruZQVslww06HR2/NhV1pofj
# DATA ErAC05JIpmSkRBrA4tz5P8XgqhVZ34Ku+2EHX3g3qrtAozm0mun46781wXNg5XOKG3X2lygHSA22Vmv7sRCcgg416V+hZPqnrhHN
# DATA qvyMkc2xEsYNovNs0/9tmg8VJ/VjcV00T554MMYa0akh5kvHz8W2p/UsW1SnukjwhLEDBqc68qzundWI5hFvzrg1598THNx09p1N
# DATA tYCAlXgYzPBo35Rsy5kCmq2ni5xwPWWCX7h7eJLTfUSENoQKImKK8zVEKOMSMu8+oaEc6Yx9zqU6uhwybV6J1ghLOFojxlAp0RpR
# DATA y7agc6K2th9sdNbvP9roPF7f+8RZBzMOvHjoH9f0xae92N31vzJ50nokKVCi8OicCvcCizbw1bV5pnjyN6T+uZ1ydUf4K1uq1NPr
# DATA +sJWKlug7NSyBVdA5NMsYkzn8uc6MR171tPFVcfcBT+YwDQkAx/JxNALr+HouBxXQpMdWQjqVMe+Y36GQ+lYcp1Ao/P0o53trb3O
# DATA xtaDzoPtR+ubW6AHk2Z7MfLH61sbD20x/cbezMGwDOfNCbZXD71JpLgjiJhX52KOab6dOacBWvDuE3rQoRWbTd2+NIC9vNZa1Gbu
# DATA ztl+uvvkw87jJx8+3Lyvp0I3hLGeYSS5i3tdFVG1PyTXezMv+649BunJEK1FqJU47b7IlyM4viYoa8kgnUb2amTjCGeE6L7hgtog
# DATA JqXjFoFjSZG6JX2oPM+6lvGpKicrJQsduJoFOoLwWqg7Ph6NI75qdeTMc32pQPFYJj1FbitZRf9dzz/JOEsd/yxgfKWDW3S0bnP+
# DATA cE3PQmWKo20pValcWgegGxydDvOe02AsdkYqdNwv6vFjktUdM187EwdhDqTOlUlYjAC1l65Apb5NMnEeoWbNClp24S41b7OAhD7S
# DATA oJ6lCx8vDRGYJdQH1458P2xyBgH301x68zbmL9Q3wdlcYmXaL+skx9ewF0x7H51t8FeGW4m+j4UBcamlQIuqyTnFMuoeYEgqx74K
# DATA HKQHxnlPMAsPTp5YqAiF5TovTDJ4tf96HcGTjFNc2Qklwcp8QfWQy1UrkR40ZEc0ejgqAx3EiJBqsa07m45SPw71zR01ZL2lES4y
# DATA dyAPyxY07kpelAtWrMe2SLQL8rBSz2luuKV7fOXQgSAw5ks3Q/Mv75ak/TIoDZ4aJbWeZnq3ohzdwv8Kh4mWY39WjIBjvOgflL7B
# DATA kaLlu1WE6VPyybR/BDSVN3mr5tA7eRiyOdvWkIfKZnbFvipaaZ1RNUqprCUkmXVlc05VqdewrOYx5Rlnf4awh2oX3tdVtoJGMJAO
# DATA td8t7qjnRIxNV49BOsshdSubFKSG/sTESHXmVaj7SN5lN27wpx7ZwpmQ/swyDraWQqLvw2PwTxnnJ3CmxpP+C0Xg8GdWGrAZcYZQ
# DATA fzkBfQu7Pft+2eSL2SlD6YvB4dEnIUKcqYjxRczvKpgRU5IUul1rECkRB7gcWmYQXWx6xm2X8uuMYv8xIs6z9RC6TMcMyb06M2R5
# DATA xSdXlBHmVXQ1caFs9mI34TJBQC5j2yJFcS+rY2vtl/6FeYGxXmst0P+ItyW1asML6IFrpeNWPVi/CC7Sc9SfeE6Dogn9I1uKp6SK
# DATA y9xUsSt16z5dTexe0BgTF87nL0al6P6d5CFClRFG/6wAZSKkDyQ+USTj2YEaUfJk52FCQNCUHpIRxwh4U83wJC+KxmJaKYokh7zl
# DATA k3xAaQeHTAJ485KzeCmcCn82Bwe1NKlbmUWYq/UscMPeWPEWSR/ljtB1oUOKtvRuPNpa/3T9B6C7Bf2YmjoKbYnpnXBZdCOZA/Wo
# DATA KMOCIyrb6jwiRMc0f1/aJ5i/rHYLDgu1PUP6QkcqUg1cSmNT2nQhPPUc+hTV6wXyDdpml4SxjWHYGpZnKi2Bs40SWPNRVuJ17tNy
# DATA +0E75NdebchIwGva4Ikx9ITt2HcgWRxCrliImAJR847z/sQC+bBQTMhwL6eMwKg49xnTAYsVZOoBBwmKQAHHBfN42aR2cNAw+sNe
# DATA /pLAMLLYPOuhnk4UTbBIMZ7vs8wFTBYmDw5HYjtJWJy5SDCUZYyj952+mEGmeBVheGX42wGmiBUzQLSUs4yTwOQF7w89/Q4oxAKr
# DATA yrxTjhUjl/RqUiCcUcrBVPWn6sxtTlGIld9lPlZXHFjG9wfSzhgGFYlE/rhTCUqyWn8jdHSZC+jIDjgoeOOEcFqLMAdsvI9mAKyR
# DATA 9B2LyKJBUw23cH7bjiVPLWJkmTdcAEUEIUljAxJ0mC+rQzrJJZ5QLx8X5sfBrD/oMQyTul6gWgUcySowNm/U9tPlHiOf8zRR8ARV
# DATA iV7LqAO9QVle3QQR3gQF3LZstqLSGzHxbu+sCv+HoRRzDtXRsVY1sguUI6JwKr99SFWUv8wPZ9PuwQBhnDbTaLYi8NQmuCrcWaal
# DATA xljtPFgZaJ8mGy0Ty2PShiOBAkuE8QksMUNQujgyY3IlyxMT8B4mD7C5nhpqQjHHW53yZzJUDFCW0WzaurW6yipqyu8mPtw1f264
# DATA idwu4z0qzb3kPSrRWZJXvyLHiWUdjv76Z1H3ZIvt8pXG0aRkK+z4/I+oyAEX6V+ro47JnvC6yJRPyZNAGGV2Ew4dLEcrJ6pHgX1t
# DATA uofDoRvktJJQZ95bhmrpRs5xf1k0YQTXx3cUEeO1DuKN+1lkv0ZCw2QmBnUwYVXbttteGBk2a4PIUhP0lC3Mwxc0sEi+LFCZOBQS
# DATA o7DenEtfjfNOTugEKi4o6WTqmmwk0Rr0MEksjsNnZB/SiCiU3EnIwd+tGLA7TDRaNGi9eCyxxFaS6WtmzVVwpZmjHBK4kC4AYnCf
# DATA MTFJ1uuAKoigxvIwGNbTZrsoIliBVG9jNkRf7JN+Abe6zui5V11oFXVlG6qmLrBhGQ7W64SFia3r/p1QEhMi25E8L+LUSafwzGZ+
# DATA sV2dKyC5gceWOLRcchCR3sjpgqQ15kpqF3ZQh7w4VQpaxREDt5zTpIhsdE6a9sMv4b7cHvkOZ0YXOI8ORGUUR9xDoCA8hW4TMmEP
# DATA D0BoZBnO7Hl+JtOgXJKQ29waIlLbzOMieGQc/a+tBtqx6Z/QFxJY1r9zLAff/Gm1eoYAXJkPqARxdrGWuUC1plU3cK3lk4VF45eC
# DATA hHxOoh8EXfj5vFQ/jQScOF99SYnFtRsqO7VCKjYTkeBYba58YByB6jK0xXUxwy6wMRDVlWTi8gjpJOIHPB1A8uMxuGz1NYsMjEPI
# DATA 5uzDOgEGU2EHAHWegcN3CEdx0Ga5LEnoW77sNoMvC2SUT9QPNuSY9GGy7xtMlFzjaSca5FxUy9oRpQe5I0xZAX6up7zprUA9kXPA
# DATA YaPI4cXjrCFi9NQXak5lSciTIUtcBBedxQ+7dnol1YLBeI7MsrNZRSNGLRFlirpXKFPVjZRns/M5DCEruZVprPJr+r4fJwCh2BQV
# DATA /1gs0sIfdi2Cwkw1BUAg2ZypsfIX2R2l3FV3/Q8uW9Wb1WGkUbeeQKnkRgQ54mabAf2lOFjetE/RYiWpek/ODEZcMQh6BXIw/X/F
# DATA VzGBh7rFDnJFeD1mFRucVgppG6kjw7vwtE2X0Ue7m/mQthdRiHFWzpojGpKZZhkwOKtgYzhYpbDuFOogPnQAsdzPjHdAOVI41eSP
# DATA 1OjjvIn1y0WrpYzIFAQk+lliUC2bG1MLOnbwjytMlfvpm02WruutTdf8c1YlbpdBii+oLI3IFya+r6VdwJvR2zLDkUM8Md6A9Z3Y
# DATA 0Q5ilADaOFA9jdXJP3QyRSpt1dcr+fRwBUut2LhALNPtdcdTBoD3Igbj98MFtQ2lyYodXa3JWMw55/BHTbAnCdliZCeWrkIbjCem
# DATA lKFQlnNwvnmQv+5pfgDGobLuZG9rGUm74eo6oNg0dfLqRC7AwXYLtVhpNg9dSeu5Ao/pxbnWonoxIw0trhZD9KRAK+YKdEZQ9blF
# DATA VKSLSWsiomJBpVtQU2fQPRvNMKjYEUJCNrkgLQlYZalUEr1LwZIuLbaMfKP4UH2/gX8qLiJu246K1r2Em/Sohg0tlB/1DdGvTV7u
# DATA MiA5e0yb0YQT3oLEsPY9uDkDRxcgVmYLOWu9HTBIVGl6PVPk7pG+Ty3i8kpenHVG0HvUHcvr0zw8/8xkKc8n/aMzDN1mUtRcRJXF
# DATA N12zbG3P2zSm6nJUwM1wS3eVjIz02nZGMoGsQulvufM1w5011Ey0K06OQa9OnYA2PkZaUpEW1AmochmbelBLV7rj/gok7lmhtBIp
# DATA eRlAG7QvVjRY5RhguChiYNA/aEzyP1Yi8rSBZsQOva1575Blf6JmfKDeneskNb282+PsSji1JyM1EaNh/7AGuv61mwT/d3oMWYWC
# DATA AvfM50Jd5utOKHE9dokyc6P/m7Z4vYs57BWrUzNXRO7ZIsDfXxlX7jSeIyX3BLFqgRuHmuD4Rwej3pmbSUb3FJV4tbXVm7eTGwn+
# DATA o2arPHeRl/cL6hWgTZG3tPd0a3B4q0rv25K8a/vFw5E6PuvgugUGrToCV1TkOiK1kdUwoaIQ9Hto0fvCZIQlt2wCoPn69c9e/ZqA
# DATA Rb7EDK+vfodx6b8EJWLkTuKtAfMg3qeokGqA/bFKw0XZrgixSkntkzzMoIxOa4oxqlIJ5MNNi+TJk80HDV90rFHmEfRkU3SI2j/k
# DATA oKrbq7ezKrKw+OaLD7q2vYvDrIspr7tToYaBj31prlvYICE8ksUgz8e1m8wo41pfzldAmAG/9TBjCFpG63l5NX/66h/V33/76ms2
# DATA AUMSAIKRC1P3xoAJfm2yKupEcmSufQOz7zUh58w3DfwfFhLnl6//EuAV/LyPMLqYvT7kdOVyl7FCf2uCV78YQ/AzuhHYbNXok6Do
# DATA KykEKHgDtOSppzXHzxpkSsM/HXU1PgGFqg22ilSse5lGOm6qr67CTJtjqKINsmAVYLNaJmYuzPXWkCeqoZlDSGeTt3NSIAdVpfDv
# DATA xvrk2Qy2z2N8UxPybavT6Y0OO51MfNkAn8suf1JLTc9ScOwYgUdNa18btYxNS6dck14L2mVBjEb96g+PRgaxNNagumUCyHIdkwC1
# DATA HuMmA06vxLietIzGv7WSitNdJ799PSbUVndJSWDLRuq09S4alVRdOdwWl0+oZ7busnQnC9SFXj/Z3bIynCuEi2FtOgK4Q6a/An2J
# DATA zccns+lM3WTPOuqID2ZF/0XeeTYZzca1+MfxTulSajjdQ9x8KWkBpmpNARFWiXKt1EnOkS5YP/iEVTZxBE5XlW3waOHuz7AbRS3M
# DATA cTV/6l2PqehQKytRQ9Fqh6qv3bgd2MDLfbwQ2cwDQB9SzwrFJiYnbXu0GyDG2wAe9lPjsvgPlC5qmUOjhyMXZrzmkTZgcppwgARC
# DATA RLoyWRc3mRPjc6bHTb+FaJWR9FvcXiIoQ0KNVLAX3UkJcd4H325OwYaf0K3eHQP/pkXgH3zZ51824pEfGAAy+ZscB/G3TOwT5mMD
# DATA Ic6fez85m63WgupEUrXZYi7GTjmrogBNTf4lyZesQJB/mR6PtKlHh8PpwBFBHHcEj1/StY4I9whY3KigixdqC9E5krKD11IlccHZ
# DATA rkOR7c79nY31veQn9GPnwac7+u+t7Y+2Hz7c/rROWZltM3S3KxpHPWzAtqpGdJri1Q5acAVYHE3jCF7U4D91fvJw+/73OxufudcG
# DATA V9qJBErTnsMbWm92ouQ1qZiatwW1iqme5MMCYhS6xWG/32JPY7CEDqetmxkIEGphO+hU2ung7u90YPd2Oqn10C76z4azE1xw+LM7
# DATA aOxufry3sfOontjfnzx5LL0L6Tn9U6MK6smge3LQ6yY3Os2EnF7705q+XDqCKkk0Uq6syeuEuWN8Pz+jq0TkVkXi8+6Z4qInGy/7
# DATA U+Eq4EMdUWU1LeDe59AO3OfckieGZzqg9NXf2auGuUyae0fgrRN1O53jaorIlxIsjKHTIMD4d6++QhjrP/iX//338b+T7uTHB4pc
# DATA jc++uTZW1f/u3L6N/6r/ef/eunX7vTv6GT9/7707d/4gWf02JmAG/vuqyf9J1/8711ZmxWTloD9cyYcvkvGZEgaGt5auX7++k3d7
# DATA iszg9kgLROxD4B2MrkCFT5FMj5Xg/ew4FtGoyjdULUvMWvX1T/8GSyoQNyCUval++iyfotqFf6rb//Ggf6B/AvPRf4+KJXSvgvu7
# DATA KqI5OFzQdJGJaUwRd/0ntKn/llog75nTV1fBa57O+j3qA9Np3QfURyjmMur2FD87HKgBJcaDgJQmRiNhbslq0Ky+UaIOBGorNsVp
# DATA dFUTYwjc6PfUi5YIyyFnK5Q7OObPRo8sSYdmX6cu8t6zzhTYXzHt9YeNftGdTs9qoUuoO4L0Ebk9JyLaUFU76UPMCF0IRkNM792l
# DATA PCwn+vtm4orz3CVe+gb/W6NhI2ukkROD6w/Hs6l+aaZ3a6Qt0L42HvRx+h0r5XloFBxGbzpcvAbXXLzgK2FpDFYykIRPimdq+tVx
# DATA UFu+ngzzU9XG3PmBhk396o8fIQrqXTg4eFyOKPYP1aIQb2kHsz7u2x52Ov1hf9rpcM9Ipz96rjZC6sAoWRsFaVlM8Cv01QlnaBSH
# DATA x0pw0C7B52QsMagmF0Yba6NlwWTbgBNvf8EanYIjEf5Skzc5oz+PJt1nsBmiPrLeHD1Rz7p2DlDMHc2m4gyo+TZ165rT+HhaLY05
# DATA g9Yu23sz0LWb7zVW1f9bg8EOICwbysCPZnMtvVikxzv5yWjKtK7QiiAK5qGl7SZYcbK7+0kynQ1hZHAYoEQq4/0GRw1cS/wLF5RW
# DATA sDFRYmF/jAkweKXdr3gforPnZ8sfjSan3Ukv7y0/nozAvzaxyynfqr/gnZ2BC5o7m4BvgQniNEgXbocWspGJAwpSvj1/8tgZzBjU
# DATA soG9hX3f1Qye6MsCh1s4kWsIoizmBVySxxh/LeKoV9hz78YNOY9OhlG7GO5e4LL76fpM9XDS/zHDVoBe+sNc3cEnSNPs5/Z+2J12
# DATA VSnftRztXVEwIvFRzT/Q7N0OHyNdhGmhNRHXMnybNbhsFh/HfQg1Hk6X9zhNhDtRL5dPT08hTOhk2bRKeVpsi+HMOh4eiofkikLD
# DATA tppACHPtloBTgpP68cYeG+HXsgWcwtVGCXfYjtg9MD9g7MWtAxPYgv8Yst0y5NvBJwpNZ3jTFvuabvTIELQp9fY8W6oGEmDcF8eS
# DATA eeumtmMKc2aZNRNyWnBFWfJ+4n87z8joEy8Q4XRvFGkZqfvv5Fle4tPIbFmYZHVPYh7zl7ItGpdJkiCiRsEq43KIAO/CdZn95dUM
# DATA NO72ze/Vk3dXb8J/bsF/bl9gMb1h7yU3401LC6CiIfqDrHT1AxiJeQuDmzk56vYHea+JHCPRvuJ2EJmM84wsRC1q2qwne7R5Y4bO
# DATA isn7vc+K+mSYo9qZJ+YuWJvBz+ZEFT1MHm/v7sGuQOdaPwAWOqdudydjiqizNjyha8E39aSG0BZHaqNPM8cFpZgN4BD3pg19Y0Gg
# DATA TK/qOhSAZz9WrTdm08OYBq20sn4xAsLanVJlDQbeqKU/BNb7zupqc3XVi6+huhrTH4MBKx6laJrjsrpW+qYV7TCfL/6iW+gSNb90
# DATA w/Y5s/3lrqpO/1CYo4cv8omSQwtwly/+eNbtgUw3mnZRz9wC7J5uf0jmKuNFDzc/h8UThgFeO8nxQoujAvuF7zITNauzwQCRq2uT
# DATA dH99+Yfd5R+vLn+vs9w+v1W/dedCfeOF2JfKpyTy9kY5Meuj/hSl957NX5TQPHgbc5KrDzG2TmeRn86Kzkl3jAIK3YlAQFm/v7f5
# DATA gw20laibl7o7ga9Z+mBzd/3DhxsPUA7rn6j7JD5+uPloc4+e5i/HYIKEpxufPd7coaejYeeYMr3aKkzuVTt37PVkkoLZ3s2dkeHz
# DATA 4eh0qPUCia6JLGPQ0zq0A870oC62TQI37mABAkVczepeCfisM510j476h7qMXNbV5F6LmoA/vre6+t7a9753893b791e/d731vSt
# DATA BUthDyKF5o1uc4hO3gn3Qu3dGdxgC7OI4E7/7Axls8jIOrB7px1djAaRDkf0PM0as/FYycIWsE/XZ24oW9udnY1dRX3VWj5Y/xz+
# DATA +XRj4/vw76Ptrb1P4I/PN9Z35GWlbKEK1dpoAiEJ2Hxiu0WuZt0JHDpEfGgHPQIugA1Ji78Zve3nXVOPwWmAz5KD/HAEWCGmoDwG
# DATA nBSGdtw+zOS+3pLtttyt9jF2yOxuaxfxG9/e6nyy/fAB1H9WJPoM3EXT5Qs6rsDXeqxMNzc4QMTPTy0dsQSKHDEMjcLPcbUl0M8P
# DATA 88lIMdDusEggKhwPLCP9SFLRSDZeHndnBcaJHB5SSoQT9TuhBhI+4A3nggub+f2W36g5cGo213yXK55n3FOWwmjycRGPI8SFMYUq
# DATA whSo2WU6Zy6IN2+Ra3KPeG6K/pLt6LmlSYdK7b65a3GtkqPZdIZLNQTDYpGgr7bVK8nrdWyrWsMhdLtiDz0pwLmNklEqgSb5sVrc
# DATA u0penqprPXXxpHuWqFaHxAu6A4RkSYoxCPyadnSfoQfzksOKzy3barKDvd7iTV4DQ9vX4QJr5Qw6D/QqpXx6lgbxY20EuqmI3fLa
# DATA zeVba3s3bzXf/Z76vx8GCDcp9/QhrOaHECWt2mMS7rzb1YSjaSYWHG2QhW0CfRx2B7vA1xGpDMRVzHAOvoA15PdZFmDwpcJ6CG77
# DATA ZiSKFDJsbhrjXKR97nW60zQQ0/b123VCePfnTnwrchT3EdHItsDPUpkFcSaIaQsiMmpcKkuW1Zq+GEAANM7a6Efk5lAcd3ujUwiQ
# DATA LsQwbDWXId9j0OwcjgZNcRZY5EKtK+OFkfZZeGTo75TUhUkT6zrEHsKOa7bX5KqBP5+ohQO9U00MRWv67AAf6ydYUg7VK14UtqgL
# DATA qqL7plkfz6cfvuXdF7TCm0vv61rIVZRGmfk5yyKBxdUabdM3q4Z0VY4i57CdNbcF3VP3NNA1JHPTC0Afv4uyjbrtUwn4devmIn1+
# DATA rPtq9LGOqCrFVI5fU3+iqDrJOcW0Szr5KNEQ4RQFpoJgqeI92xol4RaWml2ZF1FI/Q6aU7lW28qywneuo95r4pE1EExXqFM1SKf6
# DATA c395re3vk8prw9qd+p3bcG9QzWWLLIyEGSA1rtb3dZPiGMxEsCNIZ8wp3UIHa57AcHlSrAL3HcZGzw7C61vdcDbjlolZSPkmBraZ
# DATA YS/v8Wi+k9w3S5MooUhtlimqKLWzY5K/UGM4Pc6p/hPU3CAH7gJEHfh1gQTDF3K8PxIl6ueDHkqZzpXNHpyQrLiUA6mpHq3ll/UY
# DATA AyvjXG1DFBkgn3rlkCR+o+eFrAh6m4GrLkg1+i2i9fv3bZx8vLQa6Pko+17HBG/XJIcy9coigdnO1q0mp/9siOzovFAzSzvBVW0U
# DATA TrasglxnEFDQHJ4oE0fs4Au5oYDj2R5GP2oj0dLdsrFrmvx0oNFad9x3rt6aTKrnWqtbQ+0TxNVCkA6amVcOzpb13sGQHocmgEhm
# DATA Yg27RzkYxqyZQOIcWdOnjOMwVlIn56ZFhKGhqGVRe7BDPIbGYUK5AMJJHS0dplWgnhnlRbDvoGVnv01JYOo4l5ZHj46OilyoyVfr
# DATA yRp5QbiVavi/uXP1AdXY0ppD+ol4Yn+Iwp15Q9W7jA1l3DjmFb4iTN/9FH+52aedF7i58YswjgYKWhUOglJBEprFqCpOPzsfaJBk
# DATA dZlDQzSu0F3SBuqH3QSxRRN17+6PeqkXhgqe6QyOvM+9aYcR2aHKKSNER99MVN7vBzMyluQsilHTGAlbIMoi9MHkw/bif/MhOMTW
# DATA Yv3I7tJc6LsL/Mj8DPFYAhEEcEncPh8oofi5zwqdCYFuimrej9VSpk7Rnpd62LRGlvOLeq8F3YtXuoFV8B0UlN45GKdYp4GRIE4C
# DATA APZvWqaWNXrHOQ+uqU8rb9wm9eHCoRhYRGMqMqyk1SVjbCe5os6m49m0LE93mT2ZvGFMl1EbAGtwALZkVc/BCLxpoDYepC3bijSu
# DATA 6Npo8EIb/kxZhpMhEPOC0TAxTkDj1tUTH2umfyS+l4NCb+nhWU28VbwA6s8WUamqcakbfAJ2gjO4yDgToAMvi8bhsepQTRBZ0TXe
# DATA Ti3wlaDx05OO8XaQkq8o5nAksL8LdxuCwb7/ZHevs/54s7O3/f2NLSCuOzohPfpAkXk4MYmmtYq45VT1aH3nhx+ub3We7G7sbK0/
# DATA QvWL1pl2e0p4UjUYlx6RRNeI8fHqHq/v7n66vfNAVqc/gT6JyTFOBfzTsAyQ0AzPwL6sYFFzLFg9of+Ud7qmae2CrfLIX0EmAOiE
# DATA DlVEfAGv/gXGnlsFWJRx9VmUWKZPAMnGsuf9tO9JGvIyAtvQyj+tlvZSpy86WKEVfKj+bL4amD6n8vZGhecF6hEjSu02gLG6YoK+
# DATA d4tNjP1D1tsp+j8WuIp1slQWLCzsW5FVsylsoyIAeNw9A0NtXap2XetLZHL4odV3ao9tfSdTdwu4lvlWX4owcleXZDzxoK77JGT/
# DATA EFrEVCblLyfDqbq06EKmymxh3isoAU4lof6Rpb/XPzrKEeWPbgR3sdGRmjPgJUri9bgxuvYzsz1PuSt4LHjuUz356qH+U4ZkNaPD
# DATA FSj62o7rDsMNX9Vu5vUEHDhKPc6xOtxUtsveAfcFCoicyLuY4C2Z55/u9lDrHrUNhUk0TWt6UcqgJa67Zct0IlLqPUwa/qGe4EbF
# DATA 7PBNf+deaKUe2JWOWFBoJudWyLgA6bDbO1MP1Q0W45Jn+9f1glyn9GszjUwCxbVul5LnHCrxhD6d8xko6hTbnhbcPHU/u0hlF1F5
# DATA Q7nRiWxQsh5VRdMY/m1mLcOTqa55NOzxJFc9eHY8NXZzyRHVfZ2E50ayg5aPxC6DG4rUm5x1lNDjx4GkD9TqqecmmJQM80QGw6Pj
# DATA wkOYMKEzRVhhzOTUmd6XrsVozJ8eq0MCXfsAd3qiPgA2h/aFM1BY+926Dxt0UD5eiEMUnWHpAxTzrB0GFXYblaK84PoBTSP+ssmq
# DATA EF2F111e1JAYgA2Usp4xmWjf1WbsCFksp+sW6LSa1lqX2giIafRSV+pu5UlQJcIDHVZLkYNqmJa5ezPe2neSdeubBPYVJf8ORord
# DATA so4pMXg+5IGOjsSAdTM87ANIPaL4JwdKQO0NzugO2Ig25IT1v/kUx6dZX3s19+LXVcyr/Cjf5/GSNhtC5vuwvyc5nL+xOefTkZ2P
# DATA KCYEbHVjBUnbmieEY6Kst4t3XVdtz0xl5TGXufmsW9/2FRtSbMUMG8mO5tcOulps75UwST0APuPtKLtkWTjCHgX3jjA4VoYyi6Om
# DATA Srnh7ifrN9+9s/vk0S76tVDiPQ6DaBTHXfWyNvaAjY/zl73+MzieqOZJkHmMKWur+v10mJI5CCVg1MeLm9uzweiglt5g0p9lLg8l
# DATA itxjLsbTdJ230PU2sDrJGWUh85yKabc2pww9hAKW6/hrMZfRdSeosybz191ETDfqlQpseqYeg/WdRS/mU0ryo2M66uGhSqMIBlcC
# DATA LwjjsVEeAofa1EcQuBspLshO9JuSVtyr1EItkeZg0Qbw6rIMVxeNiYCecxyl3lpTN/RYIyilhagC0vdL6w5tZeJ1WXeUeLJMeICx
# DATA 4PRYT87QTFAeCB98oG9Cy3wTqvpah6ZHo9Jhp62hlty9A8Kjd1dXhfygI8ztZDeTtf/vp//7u+AHSPdNY1OM3OlMIiUO5p0bVDsv
# DATA 1vWSdxEREIvuw/9md3vrAaKvl15ViOBc7cZhnhoigylfSKpE+RL0NuSl1xBmLkEAsHklDQOwr6qixeFQqtmsPH537X+EMFc/cc+3
# DATA H//53tp7t9914z/X1tZuv/cv8Z+/3/jP7dNhMhoqYXqKQGC9PHk26056Cdor7ibP83yMUU5wwBQPQVwI9Es5sz5QL9SBhOLRSFC8
# DATA 4XHSOxHCyU8IW8LEZaqjOBzpH/0xp8R888jQ40H+0v6YTfsD82vaNbGeNj+UiSPNT8ZAKpaW9sDFMNFJSEFPTJCJOFvp0s729p7W
# DATA 1BNWsCm3jOiLBmAlW3qw8dH6k4d7ne1PtzZ2OvxlujIaT+1H6dKTrU2vxgKJUo//LWugodHTsqX721t7O9sPO493tgGA0q1tdnS6
# DATA IvNPNnp+jbBEkxH0eHdzb+OqtRQksN9/uLmxtXflrgz6FBL4aP2zDlTQ+fDzvY1dcIq0gTLmJTxXIjROYWdv4zOc3zTdfzLsT9tL
# DATA D4Q0Z5X+uPVZm4VruoS4ua1hPj0dTZ6DfNBgj6AeJMSY6HleorRTrRMly/TRgM3llvY5+2d7CXhmS10YIXHl0sbL/HAX3A5b5kzy
# DATA eUyqNs4K9krRbo1kvEQuldhN4FQtJfMs7W8SDHR76dMu8LoPzyIdU3Ohl3Tjo83PYHb27UxswUxgrGP7KaSSHkBuGv1IMdMDWNGn
# DATA QykUE0xFjybRlIATVLRSvfTrjx9DS15D93Fli9RuEO7SUbp/br+8cPtC+yHZu/843hGOx+ViZLawHbJGvhth8jiMKnOQdsk5IpZ0
# DATA DmUPDkEDasZVHHbH4MPaIZmbHlZkJ6bW8b8yd52+pfAOdKJbjKupoZGN/rjjlMQEfH2T/G/JDSmBm3X/5SBH7KHVBDMG4It+0cEN
# DATA c9gtpu7jGWb4xRuUf1uTOJfrCRc75JDfzcdQj5q/YT6VrkapY34FoZDaykxKT7W0YMxUlZgAegKI1QOld6Sn6570B+gK3B/fwSjG
# DATA tJmS2d8CvvbHqWzzSB0Essv3oW/nSOMvkvPzpQQz0rNsCb/xEgRSI6ipjkcjLXcqkXI0AR+q5bVVdQ8BK+4Z7rfx9K76qn94MqZP
# DATA c3UdWtbRXz+aqcdjdePhIi/uVBe6uNA9gt/UoX7/CO/+1wej69yienpO83CRFLAvknMc/YV935uMxrK+I4odLhmjfls9SlWb+j8g
# DATA KnrhKKMwTm1tMhvk2hgnDEpwiNLh0ZRiXyj8GD8gvL4cHuB66NPpbmNdU4OWEgP/MAdFWbVF6lYkPvR38w4BPWi9XHdI3quY3zpR
# DATA dVN1Gj+oOyzoogjxIkdpL0dPiHBbPSWY6ljH8QjSDk1BuYNTZm53ejjLh/jfI/xvyoRKtJ+FX1SU5WRkh+qyeNof9kanNQiB5b+N
# DATA t+A60qOeGbXqJXkjHw5G4MCP3oJqVPfziRINkWCAHAnx5AmTy+Rwoq7TOec1p3l54+XHotElpPStb7AHrrYPBFVR07Y1Skan4LdH
# DATA snQfzNLIlkGjq/gE2Z01Zy8U8esDfB2gmjUsoVYSRneCXqp/9LS4Yc+/+vH0HPQyOAnqAqv4Beh1Go+UVLn5cHNrozRPZ2xqCpxs
# DATA b9JT3BkMNTl3zljtIXZQzGlSRNI8GavLPB7ZhJLc8EShjQVs6RojgmgJ2lGnBR2MRCfWakiM2LJNX3PB0iDfRkK+eILim8EqOkhU
# DATA EF53WMK7mxwNus8KzZrvKoL3VATCU71qgXO4c8x8bkJ8Yno4Tnp4pfjXtjGioLKuLDzERFAwGJDO3pzFSmFrpN/F+MyLNH58ogsl
# DATA G1WzdLUWeY7gz7V3T6gPmthIBF8WUdgZCVDwjKsVOnRXeVdJaWMnP5pReHnC5XVoRK+Ot7fRpIs+VPom1zh5DrenMSjHW9gUeUth
# DATA VKoSiVppA/ficgzJ2APoO+pZYD6o2wPmg9ZozCS6mbfG7cl0kGbCKWECeW0Zi2KMsDKDM+cEjgryhed0h+Y7z5SjinFKU1tCp+1E
# DATA GEjK4N4BhIkaoox05qWURrkaRfbvrtbP7TcXaZD1WadxmIiqHTlQ3kve4ZrfUbdjdYCemmzv2FFOVCi7yH1vXeGCWk9uVA0ReI6i
# DATA C7LX2rOjP5w6Yam2CPy68+67t96t2sHak4KuV8JxUvUc/LpQW9E4Pe4rTpCqZ24UtHpQmpOZJiPw6dPPad8Hrzn4wyuCbn+Rr4EQ
# DATA 1zL1T2emxnANUarUFTNXv+aUx6jLP0xWR6s3b1bNz5MhuHsnTz76NBHrqOuV4SXUkM72KVTd+bTLYCu6EHXD51/wtLHb2dzd2fi4
# DATA pr/SfcXRyIclA/a/C8f4BuPkIDA7ELQRwtWTMp76k0C+Js6goV/GHrF200uKWlZHTYefuZZvN5pGfVOou29eE4cY5dm09kFTkYbs
# DATA g/3V5e+1z9fq717wga7zkLJKKg+Twt3CVASz4Qlf9MleXMSINZMeOopedCpxIqqxfhm65+WkAJ6pjiAhkgO3m4118rCYQiUt/RoS
# DATA SyzwFdrs7VLEgYVstSILuBUjFm2LQydxLzDHWARz3+lg2LnKk/oNjKB0FHEvBW9n8OZ8S2su8w6wctWk24V7ep343RX5mFHXwl3g
# DATA ZPQidxjYVbkJo+c2LYmoUMJoQYD9DzCEFh5loXUUHAToHfy6qZ3NkcmOY7wVvxoblmqdHaiWRVgsqid5muizkH38j8MtzUDjHMSs
# DATA p7qAdfSaVvGB/9YYqv8Omdr7wNMuwWrjkzSP1QorumJ8CL7jRJU+9dXp96mZp54Wm586KuzHuBRsiagBw+wuH60vf9RorrTfybQS
# DATA u2Y5qeKtdfsr+yDzWau/KtjLuXMUTk4l6/V3kqYO2Nj+WtvDNQL6RIKF/ehai2kLXPCJgpx0x4TZRNXcbOvo3jp4MeEX3ulffDQH
# DATA +WAE7vPTkerIaHqM7veopZEu/4rmxqwWTGstxKG695tAgAj5dRjHjdp+hLG1xczoXI2S2YG5M7VR/ul0hLxweJYaVqT+mwnURTQT
# DATA yYM7l/niMJgX8SjcDMdzuLvHaTk8UwcffWOM14zbGYfZWXHhkMYXSCfzpKuw+pKpmit9uLHcaNKT13lzLtD0HpyS5tKle+TNMVjY
# DATA 1MxdXJYosVHB2NPgfl5nJ0Y4sOp2z5JMlom7e7Z0yYW0m3GhXE96u3viVmSWWQIb5N3hbNwZY3JaQpTUDpOuekO9MynfZTotCqIk
# DATA bVX3oBgNZmp6CZig0WDjEymYpkUF0z7SDIl7hF81YZqnxxcC6cNkJ0dojxsT8IUuckrxxRJDkZGWqF0RQIRYci1bW2PgMW+eZ0jj
# DATA uTWafgQeHxGX7gC2gwGJkN8/3Pp+DdoxvH4OgQ6mgIUsNQumnxcSngNlLBMgaWcGTwco6SZ2MWUPTa9Y2ADTZ3Bina4bcUPHKtXC
# DATA 1jC6QXaJwh2cSszc/GDvsyyLN+tX4chQDzZ33DmNV0Jx2F5FtUAac2qC6dIPkErByNbkUxauXPeLLLv0uiLnlYsTW2E+rjC13llF
# DATA cFU6qxTm7nXIObDBAY/wgXhmF2yA87Zsbz383M/cYn9vfQh5Vhz6VHFufGDTqoQvk4OYYpkPL3yDpxY5C/xnOKpl1fJ36YqLo5BE
# DATA d/6iuyOCXbbYjvCInUBHNpJ3jULBHRxdDi2HotnCzd+XO9HA43o94IXCq0UPfVrVbXl6tPxdC3jJm+vwuD/oTXjT8P6r5CyWJUsO
# DATA Eopj3AWOENXNWBw/vXcKPD4Tah99bhX/dpB7gHdgvnTgG8FbCULMjWQARGecqcrCOJxZ3VMTqS4GZ86yFpF1NYPRHBV71nATNAaT
# DATA iF/IWaSv+Kp9NAIZWV/MC2bekTYnuQnrxN/OYusSvnigBBkfWRa1FAziVGIFIKyRyxgADPe3JgAnj4PbLbSA1mIbDhwK4xuOz5RD
# DATA TNH9cIXwdnIdvrJ259Z3b1t4APgsEPd9WgadG3f7kwJTYBcxeF2BKc8gPXWNyTLEILpwWzJcD1WxwE4UGBxkUqbM9hif6mtfCWQJ
# DATA IH4cAKwAYslgWuZu8mLy+xodQM6HDg69A14zLfzTOeISrocStiNkzyK7QozCd5hSj3hToLMBif41+HvSgSxddr+icd48r2qWBP2B
# DATA GobaieypVSTLy/g1Jclk6IZTSgcApjxn++GhFp1oWMk42JUWxyJzJtnb5EtCvHRMECJbO7a4g/1DJRL8DDZr6rh/aRUF1qLzdbYz
# DATA g2o07R4edxiHUowI1bOw5leZ3x2qjmuvnOFw73C76NmXxU0w6T6hmbX3LarZav3OzYvU73b1tuNh62+8RX8LC07KlUOMk6VqV8ir
# DATA IFV/cKu0J1AkgugsKIyRdqprjeI4DaU5o7NzSBzV4FA1FtWeDPsmXiUIMtZLxR3QAUK9ptSBEVh+aQx0ma5ElIJ876Azp6Kk38Jn
# DATA NfC9V6yqkJFauhOkk1q8g7pDNeDzWD0ek1sI+wM/95s3Ec9pP/ViBQ66xfHTITsKJcv57OkQ0YIcWgobkaoBFR1iqoJ8ApCl+WGS
# DATA ms1qysC4qARoBrJI0ksaS3RiIUgYbjUtU9/+u02N9edsCEQqQYsERACw8pA/t1WrV0TLqBD8VxcCRUbRf8mOvePZ8HA6o7Dhw+Pu
# DATA pGild//wJ/fer2WpVxuYWKZ5MQY/SGxVVQ91eKWglRzBp9FF3bmpgn9WDYsxbBIOhe0k/qnnbrTfSTmdTPRyWPI//MBZtu8wvuK/
# DATA Qi0GYczA7//F+b1o/dDh0QRkri7kiYIB3YM0F6jU0M9MxRk+ZzBFflb4N83SbeJtFT7olsRdcqexXyPxOUOn1LVhUKzwSzwp/Lcl
# DATA 3dRtPFUtdar4fZ3JlxPwapsjFyREUfRjA9CpbTNF2l/TpHB2dNrRYQGI6mHyWJvu0lPwA/N74PcULXLYgQwpAf19ufkC+YeS82BE
# DATA 5TL85iBq3Wf4dxmuu0DCqXfqiE1Li6KnKZbVYIUaSDo2rTSoYS+HWRQjoivTcR+98+DtPXzLm6vpwuPhfGCxNuxAGhSpdODTd8AW
# DATA KT/Hd/IzKILrjp/uOzX60HNUvpXcrFCOmzHr24tTYxavcE0vcAUzhHUmxlPtBO2xGg+Tj4QZB51NNxPnJoaTEHsAFBQkvahCNoPN
# DATA OK7dwQRj5ryN7rUTt1vUD/UcI8NMzubTCczaBFdJ80VcmOAyjydGi+hS4uuO++T01fzmhN+pooPPlRhvK48Jt+bUOqWj1oqgVCgX
# DATA +6ijasE+npHHvxEmTOOAtokMR4Csm4rDoLY4rikA1BMQ7rNoQwAYy4K+EY790DiNXMOLYm4EeAz9eYneWq/cle4QUHzUDbNPOHF4
# DATA WdcdStl28hhdC3TKDZldWftH0I3DKR4gFUvBn9xCEEBTAzWy88T71nfC0ViMMwor8Nwk9NfCNQNWz1Y4z5IqkmfAPCfOGBzVnFwe
# DATA B/CrRk1R6iFdSCOEm16iyjpSEDSVgd55zhbWK2VB3shwHx1E2RhiuXewWZINmSTRVuKlABgwJdzIIwTt3rUdGhHaTboUrbMWqzSt
# DATA PP7IPUoEM3e7mz4yEAOfZXGIsJt04i9Jd35v81a6BeQSm5xkyCfo4l0cKplEK1qWwl7Gp86lTBhIfRdstUw2wGFiOPK2l6deJGts
# DATA obmOcDDWoX4noxcAY2A0v4SdIh6A/6J/6ZUhu3VwitEX3zFhkbVcBadgNtgD6Csw3ixzFC8ucLLtq9HQ9KclpnOTg3WEdlvofY0X
# DATA C7lhqN/BJmoHStT2e6eTTKqLY90hOWZ0SDEANBJnphXx8NRFIVc9JmTKWE+OP0jn6PY4oDm0Llok82a8Ns9LMcsqBT5cYpOshJ3D
# DATA 2XNFbGszYi3YwHcrOi1hry/gFdNQjxYuE0fMepvJDd4W28lImH2GxYr7TDh8jxNwYP7ovcMxnQpEIw8cRQ31191qJW6Y8GKeBzEs
# DATA K2/x/BHa5bMxyFm2EMaVt3QU4BxbO01lsXzlmml7O7gv+UvjxvhH1oa/u8ziOAQrXBrfx8tXoLrgcLRBO7b/tbTEPa7EESWdq2c4
# DATA Si/hrDK3tnBLsTca76y4U0u4Z/WAW8EkLLIh/XWtBZ5g7OoTcwQr81e74hb2POcie5hme2X+VjaWFRqvhkorfLY46A5LWaLmmXXB
# DATA Chfgp0s6KsvPhia4TnBT4IaCJh27mzECw72HbW2T0biPbA5QKBqgVkNophr+1KhtjZ7M5ANuC4rxBLVyXdIDN+53OskH3bNlx2l0
# DATA GZxGG4BUmpJrUMMF65M+oQl3wrgwz/P4AddI7eBZ7nDECAU+WgH/WeuPbWpJUFSljRSlAfUD7YJjTgk/DjyUYlq9MtckWxteQXQ/
# DATA wIUKwmzUreI2ejSM4U9UQlEJkfeyQYGl2bxpwVVQo2XT6hEvy3l/fNGA+MqlMHuwQ9KxeD25vfq9O3LIRnA7Sg2yyNOhQRN5PCoY
# DATA UaQAZYtqKFk+qkYUcfslCW2IpuBPmKJqdzxUBe2zByR+UhERW/ugiUGxP2F4gSxALbCRRGrVL5KQAajqbUTt7du3OJQ2YX16cn1y
# DATA uHzYVVWo4Xq1Lavi1x3KDfZaRZtfdCf9Lq5GbW44r9om3FWel4vE7U8VzzpKD6dMdTDXDJv/KQtl5UjUSoXdx1SdHbuX4BTp6zRv
# DATA d/3Sv4k75AOCtFJGHwDalJ2v1dFuqDNC+03aCYtsjtukMB2j9F15nJwetlrecji5e2Sz7iH0J8GxtfSjDmR4viR3xo44FYUBvUUD
# DATA wvcVU9ynSvAIhZJrRU8jDBZ8ok66E+Cj4KhO9AO5PfIFs8easLN8LVVxrCb5kMAJDnKDHJte4npxpMQFaJJ4Y5UdkfqjtqGOUR32
# DATA A/IFDM53IaFyxAsRkUl4J+Gsck/gfSZSOMJnJddJV0QBaKfEF07K7LTH+WDs2LEdTxhrUNG95/Jlyo4avXcNaFHAtafDbwBxDYgB
# DATA FA522fVqzDLVGbRu0OCiFVwC1cypLYsdHF6qkmle8B5MnV1gjaNtCicnRxotFfKWlv61B1QnhdTB6NDAEzBg3NHhcDogu7562WFP
# DATA VN0+PEtDjy1T1CQ1CX1STRl2TL2/s7G+p/1Qdx58ujPPRxWsKHe0FcWNhfB8Sm37v2+HUte797KepTBlAEWsZ066IeI6NY5wBaXb
# DATA LT2H+epsfGaLn4H/WBx5AcAcwETpTFtcx9ehqAwdgVG4DkT6adQyfIXwzXIMGw4y0gdHRFcXTWypD3Fehsh4V5S6lopiPa4M3L0B
# DATA H0q5S101TFQMTZmi+BSDVYuZ31qUXM3e6VqrV3HC0i7AVd5XVzbrLVWYP6SeTShfjXVxKXjlX18v4yF3CY08W1W3RtLfMNTCh2LG
# DATA XRux8byviG3oZOkg/3Tq1Zd3uPX7a5yFk1Z2nnwXrrsJa3L2g6GNQquDGQLsVOpbO4u6OeDHdZtXYnH7sb9Ze75/hUSO951RqnUj
# DATA 1is8xp/mbZ7qDVSxR6omsnIvvOEklk9k+WRGelHG+v1dWTLfblRlYaN2Qkq9MMTY1cgz9wTVS2XBncNaSuCxh9MBUuZ+oTHXlpVA
# DATA h8rF+bCyQjgTOH9pepWDKvVe4BPdAN3m8/ysqEkOGeMYpbGlkWF2VfPDZXWvgvwsbuM2Tkr1oDZPV1f3OhRNq2LTLkxOUI22FMmW
# DATA wtjpJakqZBKgBoIi6xt9DX81Nra2N7b26on5tbfx6PHe5+bBxmebu3tV+UfKSSUdAM8wSwuoyD0FShvfGkJkMwjrOv+OS0EZaxDg
# DATA 7XRwsWThdQOGQTp6YgD25PODAJ9JgLRWYFL8HpCbVJMg8QdgEXgPcXB1Km0RVDzAjECx2nslpes5UDokI9Oq+vkYsVbKIWnTRHoZ
# DATA JI0j8ov+aFZ0InER0euWhE9A9W68lJkcVC1ywIizPRCRQTZeZrISxi/+0rEsO6+WBGCQxSoL2KD7upWgcTrWG89K7U6ZdvCKfWg9
# DATA vSAxjPC6x5Ow2EeJ9suib5xRgyoukGY9RzQ60y0XgNcZwhsCeAIZRxtMoAuoJ9F4JKDD7cBOgtW44Abl0IELnAYBADLC+LRzCsSm
# DATA DPMe0JYM2rMYWmH/tNMqJRGxRtAAVseHJ3D2p68V8WuLowk5VfgwAJG5x43R6aCTRMc9sYEMec7m3qYxQ1q/kWYi8bPco9l0e6Ve
# DATA 293bFNv2Io7jhQKWcwzdqWFTtHP+2hF9sH8YW/LEEGhaeM48n4Us2rRXqB2c2bBIyco4RwDpa292MmbLZuavJ6ldjYL1KvJQWJLc
# DATA Yd5ELCT4Z+mLH8FuCMQob4cLESrQv7iqCWPpQGDZBgYVxhDG+IBV5sxbWOKstqYL5A3ZRf9WIidNbxgG95UbthQ32jdBqOHvI90s
# DATA H2DlhWDegkfo+qI7ruRTCY/mpObCLFxXys+F771cT4SA7SSoQtGUBo37jsevJF5EJ9E6qZSpVW+ZaB/qtsDlfJkd0ek74JppXUQ6
# DATA mB+oKMRQqv5UNGKg29oV3V7mRiuLIKFcHpPzXpi3a3Xux8uarMbzX9mqUPiuqk3d1v2OQKaueOH+EM0cwQdVDQQqu7Jpc0IYde4u
# DATA KhtL4IWptjSke8ssaKioQemI0iijiFQWBOgAmoEA3yzPNpXusMjmZUmI9EvuRJmVlG5CMiSYUsdbgc8VmQIsIQ70sWJfOCS/L94x
# DATA kPgaThSt1xOThZoCUxdoDG7A7oHkc+rG8IRriIXIL9TtgxM9QN9VqkrnKdHmK9LeijItosrS27vhXBhK7glhvEb2hl6B7twxMtv+
# DATA attL8ubEMqCkhS0hG1s1FVo7QHzL6Hb4Z0wtV71jPcpr0X0qr6VxrGXf9Ad5E476LyFASfV4mRZVAPK8GPV7BZqnVtBkPVGcv1Dk
# DATA djIqbKaASdEoVSZ8Cxd83eyl1Q9X7hvMhzB4OjbTRY2ejpHTQ9eBisrw2qU5kMHR4obAyE4i4SHuU7tP8BYgnxqgi1psAzMD1Pqp
# DATA I13c2o4g5treFs2hQ6WaZULBeTCYssE5cpVp5jMLdeyiDs85QHEieSmtkE9CTQJxQc8qQR+McsNneELDgcFSDqVixWoloWsuQnu1
# DATA e+yV06zJyqoNvmKWoKBE+S5HVfaUBK7Xdj0elFaBbRgtbz1r3+xOG91yKDV7G01kAgh2vrvDUVkX2ebBjC7KAt7eZq/M0E5H3F+t
# DATA tzLY+aiKZXNdGi8U7Ui5ZjRbwEJRQn7opva26Y6nvSAh3wtwqNimKJ+WXfy8vSOTLwVMxVSxQGJfzuU7L/8rrN83lPt1bv7XtdWb
# DATA d1b9/K+rN9+7/S/5X7+N//lJWfXvYnq5/KyHcDMvotlaOX29+Tk9GVwyb2s9eTyb5I8Bb6UkjWt+qNhuEU3demYeQ9JsdWbur++t
# DATA P9z+uPN4fe8TzZKtbtvaeFNzNjqKRXcHo2fklAi+Z7oOnWz0JmcalQlHH61vbX60sbtnM5KC5yu+Apvsw3V6eoceYZCgzlF653aY
# DATA zxRScoja0Y67ufWx+Ua9d1/oD+/cjnTOlHqw8Rin4btLu3uqR52t9UfoGdowKXCIMi79m+0nO1vrDyMFlkX+OC6M4nGkKvJz3Nm4
# DATA v7H5eM8UsDUddA+fz8ZcyfbDB53dvScfgj0tvXetN8JNhhvo/Xvw32TQHT5rXc+H19+/B4DviBlT5NPWdYRkVE8xaux9Doq4t0I/
# DATA 7431ExCjrcvsvZXx+/dWsHoIedh8sLG1t/nR5sYOxdMcjk7GfSD9CKWlcbQQRuv2exdPf6i2xicbn0XKHiEG+53bVGZv+/sbW6Wl
# DATA bt2kUhuf7W1s7W5ub+2iSaUBvcIQmMOiwH9/RP8UL57hv9OXU36MAlTaeMnlT/MDdVT7R4orphdq9x8Ouuouuasmm65e9hZmlKqF
# DATA jrnqhLB9PmTfXLi+aqg+VnOZ3qQPnjx+uHkfNiJkje98f+Nzx4AQB+ZzQfm47zAThADajJrRhOaB8PoOzqaBXwkDI0bhPr14sAXw
# DATA /zoCAJClq5pEGmPBF0b+IBdPd/LDGcZPcN770DUkmMfNrR+sP9x8gLOo7kBIWfEbPT1I4jz0Sg9cwmaLzZxcG4AJwRiX6tfad/Hi
# DATA nz59inFU+KKiY0+2dtc/2uis7+5u7CEJTjMHS1sSepkeDcTvOKQ2XO4I4/SaRtfUSBgGZBvgMN71gakgDjwGlLe+/EONlWf+7DTw
# DATA oH/vXcTL606mURgteAGTcE4xLI1GekGhc5OpADZrpNGPvW7UPmgqVvuT8WT4k+7s5U+Gs8FPFL3YX1Pd+slgPMU/MlXoaaNxI/uA
# DATA e4XZHjdD2fmIe+FCj2cmrq+YHR31X6rte5pDghK++VoilF1hRSMYpZ3eCEXSS+87Z1l5772f3Hz31gJH4MH2o/XNrVgiKEPMsMbG
# DATA BPIij3F91GrRYe/3hl31U5/9bnHY76vfPFFlkIGXOaG6e/KMSkw+zn1Mw9WILhX4jmpLSNZ0Z+1Cv8Fdolid1N6Xx6LBZENZS7p1
# DATA io1GmmXZZSc+SqNB6RfgIDveW28BYF9vcrggmZoaaqcdjyYL7GtCb7Db+r93wH2YDnXh7k4V2YQXYHSckvgLz/oHaioLvLGD4vbl
# DATA 7dXVOSwbJ2j380cPN7e+77qcxvHwq7Hr5zQmF2V9674Sr7d33EZro4I8M+E+jBiNpMMvbzLqb1eJ9F+F4L/IbH26s4kuUCVDsPPW
# DATA EvMmHFILdFt589nEzmxt73XUhxv3VT8+v3RH0FR/9VQCC/dQ1ffk4foOXndKswF0yIJBFAVjFLDtWNIOSXusCjM43OZoc1jnDXnE
# DATA 21mQ6die5bhasHPSfZ7bHAw2ZQRi2b37rtNt+2f5sUKKZlsNyBo2imMVTdkBx+bQ7SGNGzpROqVoT+nQpFi4efrtueFNSh1rcGKF
# DATA BcodduhBo465XW088Zw1mLqq3nSOei1qMdDk2oFEvLTLMj9wI5H0D+b4hGanin5UKnfBPEW5gGUUmjspla5PlWFodlfIE8AbwM+l
# DATA UX5whJ8OZcJuebOjGc0I/PnstBB7CV5/uLm1rkgQvIzZ6ToiBwc2l4lsGEp2y7snEcRnE71IJRbMiaFBlwXxso/c0ET7fF62C5+u
# DATA oX7n4eajzb0wvwX3tizDRfdomk/mji6WBwP9zW2f+8NR3RuC/H0CUSidIYFC17BV85X5RR+Zn+abCuEKx3//k/WtjzcehKk1SsJr
# DATA HRLT9DaxSdftmKq1MHDNCANNN3bTtZwK4118Q1cf96Vq+kHEWW/e8D4Su6VBtkcUY/fXmh5CrM6WYduACyBWbuhOLGS3kipEqSC2
# DATA FBNdK0ODtaLlipJUWVKHywhTtMS2c5eO1A1oTiQ1/VthfxX5hkS72fwgoxL6fDmr3tztERrj5BF251u8ibBTOmcB34xycV4T0LJp
# DATA nXwtpt4bd8+gDHArwkITKn8nRDfQ5VcnbFrkXk+Ujet8tLm7u7n1cXi7d7rLiGQt3W9f1WihUZ5OCHHfhanR4OCpbha0fvA7YHHY
# DATA kMSjYBRsrWfhAi4IP6XdxBeIRcNPgf/N4XJaE+DMyQP1r0TFV8Un3QEmB4Y29gU4t8HuZ6AjADtBQygYqMhHs8bf87lM8xfdQZpV
# DATA QObaahqA91jHqu6P8DWB6GJUmFes4Sb1Udz2LQwd+BuPhUfRge77bXsZUseTGnxI8Lz02Vvoy6QLbiVQsdF9SUV3XF29ezacdl9G
# DATA tdSKD6tpvLzCOtLHiGYMFWPd04yhIJwjvOjZlIIXC11kNICKS1STpNnHHD14KvIpC1fXwEpTHB7nJ13txl2Q8hd3ExTa1+/bfpyh
# DATA +9Y7WAvNlBahRqcFmyv2uQ/tkpFAUQEc7Sj34R3q9h1b5RW7FDEYqfrxbq2acfFywj56k62e8Fz3exhYBgY9crc3nv4IhAgxwjj/
# DATA AdcK29iHytquwtka/6SSVZfFYuaX1ZDG2tPqWq9NMGJ5+Xr4aYPU0AaRWz+HzX7Sfdk/mZ2UpdiQ+TS8VBo84VyTMdvpCkGPWTPT
# DATA ubYK/jo1b1Zv3VnN2ll2BWIjQ6sZZhFnj5apCuCcY+/NJoDXt/Q+pUhwvVGtBf0yPcQPnNDvQQ/B9GC7uRHhJK+IQCKCEoqGEpF9
# DATA zUVU1CNUDxuHSv6CpiBocKgb5fGJ4XNjdqOkT1+urqKCW/eDdwn/9Il3Ngcs5/ITpGETz89Jv39x4XRHC/Y4SmHzQgN2tqhMT1V3
# DATA FOG5v/HJ9sMHGzsdwD3d+GzP6wnNHIR21Lx5dZXCKWa/oF5o8xZtRZjU26u346+i1OM87R6MZlNjk8dfK6KBi0YfU/fk6BLB23Qh
# DATA TefOxr99oi6XD5Sk+vHGrhUfHWicgnenh5gADmeAbI3mUJSXTayp2b7uE30fGXpmV9y2WslJ1gRbJ9ykG+lCowFxW63bw4ebYEQM
# DATA DfmGgraJIJQaijxZX2fAPFckrGmomiZq5GpXwR+yC8mFvNsECXrqPLetOgxd/YgZof0y8IWACWvqI2CldXFE6ui2ouEmqZp68sez
# DATA 0ZQ9aDNDGoJDY8PScwF7WEGXGJVYklhNpThXDu8VY02dTzZcV3U2COq5Iv48O6mqsPr7K8hxOxtbQBekGBfbO7R86Mdl5l3NhVqi
# DATA qdZf02OQ/9g+zcssZSpvmxgECa5JEw5XpomYr76/tf3pFlFWLVm5nRf7rdjX1bfN1jOm07PhoVSECV1XK6LrWkxH8a2pvwPNBSqS
# DATA YEgxhUNUv12ltJFRtSSyB0qbS2izP92Rg3VCTTY+u//wG1dzs+oHQlRKlN2s/KVh44XEf3U0mBXHLqJT1XZxLRCebtlXRZm1C3TQ
# DATA vBxEC3qO2wfv9ppw9We/j3xYKG7UQVeLFmeCAIrWAfQfzrdX5GpHddWSF61aWgcC30wznRYqC26w3A/1wUn/kKdWdqZkF8DpG026
# DATA mEkeT4BwDhXujzjty4CQCx6mDfjPbcVIjnPOLsbb0dRW92ckogqu0OItfpTnqBx57TS7Ev0Lky7HI9hjXzOZEBSjmBx2HDqgDmUx
# DATA 7ZSQBkvZGvJVQAOY+FKbJcZWjs835cxO4BdRQ4Iz4W/PtGnwDCtNmqJjPHtxFag6aXCPNLl8OaaTRkFhXEE+cXhcnk/c2EEm+aG6
# DATA Qwoo/Oloivo5CsIE3FROsscNqVuhyKLH75vujWoCAeJjJLlcoDEejWuZt+F1WTeoyGFJjr1mATLmrCDVX3pgSvkfffeNckDOv06N
# DATA 6tztojOQb1v88lPu8MjCoUfzui+W/d3LAs8bwySB91zQQZGFS/x+EnqYN0s9zuLC3d7ORmga9c8UQN7jsJMVGgkuUHwIZK+iUmix
# DATA iueGj0cd5UoG67/INRvQvzvTUY1hPyHYSu29WlY2gdXuR7iYb+KVVWYBiuOR2IHhiprcIqkNva2bUWfl3+ujrL9niQt3AZir41+W
# DATA o6EsYL8qMS4KXGAvAGKZ6Fez0uXxipvQUsd3Wk5XSkv3+s/yAig1R8U0iuPuzXfv1Mrr/yYcK6JING/gbBH73yUcMErW9i06ZVxz
# DATA lwd9IPSD/nCER9DxiZBfqJ9Zc67H7CIuDuXn0KaudXte+RkxXPPx/D4ecCi9dC45UfddQDS8U7c1ZfMdhHl9sMbmQvme32SC7NFp
# DATA zMbgw1bDhud/ZGd2mXTGC3xHCi8zQWvf8OIv5spT0tFv3ZPnbY4+YD8ItGc5Tzgc3gPqakV/1WSgcFRNUCo2XcLpgSVkj2SbS5xW
# DATA t7F4lGWyf0Zfg2gwrsLGeLFL5E/Htz0G7OGJ647pUvruhTGImatoQpBS1SvuG+kNuLuxd6bftStaRZ/3h6SVZa0WKmZRrWVtdvBa
# DATA 3W1C293V7Kj2MTaOD30EM0QP8JuLDHHfdnwRa6H/SRD0Y7SNWJAnoo2z5j6KGIaoACt37dwHQzC2MueDiM2stA1cDW+8n2x8Fg4U
# DATA yy0UGEIRA3tW9Wm12Cwf9YeJ0+HQyBYzsEXs9VhdZeexxKWMmrLnCzgtAsPJwY13PBidAfZYTANp36q7jImedSRgTAQ0wWDYyAZe
# DATA frGm83S5iiSpC6UqAh+nDSQ/XmRJGK3iuQbnkAcR68MtS39f1roIQ02DgJfH+QQxFdmXpAQLO852Pnyy+3noM+Lc6qVsKxGDqoTq
# DATA iI4uNkNSGzGcRhKMciz6SfHicDIN3tJjDJNWMovr+k2vHqqd8eFDyNqytoiGLoCgcq4Wi+Q6UfMifm99GCxWNWD5ZRbp6glVOqov
# DATA iDBeG+RHEAXZf3Y8dRltcVY0gBIrWnPiZGRSDHb2Ms3iqeAJgKp/wFpggjlo3H/w8CGno5gVeQfhDgQQztFsyIAdZktxFQQDqTZI
# DATA d3pTbSuLlag6ab6qzE3vNNDoTp5hj0Abx3077CCyo/kFzh+dsXgw5/VMvW+7rQCkCkTet5xKQv0ozD3eD+GPjtb16re0JvAa/+pE
# DATA lKi6xZpTAQrGrNKHF5Sosu5U45bCN7rYTUp4X5ppnJHEe2J8atVoUa2hDwtAaK8B1t/9fNeg6iNNM7+2H29t7+0+efz4omIN6WDw
# DATA 4akdorsraP4UHzVPrAkFsySQgyQoWIqpOhwwU472Wr+3O1EzF1PeUwuLNzHNcNw3YwPUK+t7m9tbpGvZFQmkFz5kkTMy93CVnp65
# DATA Jyg6mvW97Ueb9zvamKz4befJ1voP1jcfgju59An6Vo7bokcuOHa07KSYwT+Doyc3DBQTvzslhiNzFL0q5TFjp2A+Z2Glbmm51/iT
# DATA NR/21Ia0Vh3HcFXnHiODyVTKoNGWhUJl7JgthSz2avuJzFs8c9Io4J1Gtidd027RDX+dOtpc7n1iSAZhqSDOnRAvXcOncWEhQiFA
# DATA F6JQg2RqsJXpXq4kKbVWpPC3EUrhOufQG91eS1SCvpT0HMR+v/KCDQu6tPUe4fcLhnB/uH7/+08eI6BpVUg6JRkKhPW4CmAE4Ipg
# DATA qVPkDjzP0PlKfBtYoqOqgUn3VF+zS+4Izu3A4vR4biNVN/8wNYFI6WxzkZh8Bdb56TBXkpazgbqTw2OwCzTL9A9cQPVVIv1UaCTe
# DATA gk7BdtCoEOoM7fZt6xIYxShQKfCl3nYUawh3XBlOSTVEhnut5UPsOF3ty4t6qI7QE4JT1g5SAtei2gEuPV89wAWzbHENAZ3YVEoy
# DATA dmfZU+BckimMwd+GsnDJ4YiWziKZPMyG9WgBRA3I043krnsakk8UW6yShydmntTF5MtVqoZNCP7gqfBsbENMc0HhlRNwq8mdwy64
# DATA SD2Zjp7nSoQcDXr1ZJifMjRonVmURO7Q6xAjbUs2EUFJ1ymwWzTtiHmCRVik4V7+AuZUfOO+XOhWSnOM+rDPd/c2HgkZUG8Ppwm1
# DATA WWoCvQxcgHCKhFuDF03P1WC0/+qqG9lTtpJCjRPf0iZgJVrSpcFGa22IaDNZ03S0WUnP6oHwJYlZM0LJNCVu4pYJP6e930ze5Chd
# DATA ZL7vkOZPep+Rs4zDQ9PT01MKYYNNqMhWfKdCAfXicnHMzBC9+cV9of7mI8TyEme3AbFB7nZIJzHo8bQpeSo/VX/DgXOmEMrsvoUZ
# DATA 9GrVi8JnO6XDDQ/wjwsZg2V2E/Jm7cbrIR/eSG7Om0HzhbS2a389Z+UkDCE5d0aBnUgmOuoP+8VxGT1z9KB8gxAes/kBbH5f+sKd
# DATA I5MePQuKOM6BWCJGGUTKrEUoStB0VPvoUlTk27T7eTSZk9SAXumOoJpE1RAJKeYcjVSurqfG1z8u1oEWJOM7FW9whioaN6o9rqJO
# DATA s55FIp/pRuQyGhm9yItct/svyCNZFNG0M/O2ElXzI3VChugrV7pnpUqSi4fmP/3iyhZArqBechzfXOwmcubSMaZaTLDqgj4ZSdyS
# DATA k7cnky9gtsPOekIq4nCGViwqmsVldzHYtsaVl7sgJrmHl+iYNL2gQB9H9vMlfFiFdj0xP2gRIiJ/dLZg8RYQ6LFY6SWCFnnhWwQX
# DATA N61G4648wDtLJSV6aqrHreu8zI1jb2d9a3f9/p6NVtK44TGDuL3UoFRaentyrw5cEak+F+Eb7sZcuowwGvlUsB0rIlrOMpfr5S/H
# DATA SpTFCEmxD4I0486iM0o6XTzh3OhK3nBdOouoR+ZdRA5nE9Rhtd5IhmI70QvNnaBNh+/V+bdd/kwbJiGbE5Q3/iSY8iA+ncE1VHff
# DATA 3Cftebepawa4Wey84xucmZbuwFy1P82rK+pSNkxBdJaqBJEqXZLcHY4YcAkVAdfVM3NvJBujYC0lTkIPPOk/w2Aw92i5ny65RvFw
# DATA XFRLVr3pL3nbt2fsWe7IcXp5YdYpWRVPRNQOYm5EPFJ5G4r38Qr9tGKj20o98Q+AL0rHjwncN7xR8gferi4fu92Wkes1dtU2GpFx
# DATA Ub6NCKOipz7qXqk4GpjqqX1Tp7txL9FJQYHq4XmooEX16JHBMeO8y+02Z+LFElVoeC4zlMgAJAnEDi7GVdg2c3/7Bxs7n0NI+UcP
# DATA N+/vpVkV3TLDnX+8wmGFKxkuDtk6S0iWOe2mT5iniD+eSy0rB/xt8kYucM0wHDencTkXWwh9NsKb5qfb01FgVpaoPKKsjbClWf2Z
# DATA lQo/0liH8+u3pHvA1zVpIfSXgi9953wHYaWRZp+xvWv1O0n6LB/mE9yS6kN9Tjy9j/FUbBqBzfguzhFGLvQtWV2Sp/3ugKKt9Wl1
# DATA 3HD4YXkcmnHJiEd9XSbO2egcLhPqrDv4lmK9HDWNjrG4fHgXmT8Mg2DIAHC5igVuHfUnGGQyhDxGXML3l9B2fixangnYWxT/S4uu
# DATA KAE24NoYNl3tfR04yHihW9TcoqFbsfCRN4TBDgGM3yeboBNZco3cbXXukmzBgQbaPGfBQXoS8xsERrF+y5DFiqpiIWGL9cgxNJd1
# DATA zBk7KvX0r0AZZ3pbD4H2sjcdQSxceJE4gCofQwBlyycvYr68Lpyf1hn4TNW1LS6VTAYrKbOwQhGiy8wA3swKsNuYzoGOjWRUMCBw
# DATA /LwI7CPGEbGGvD124DMcfmY4l2QZnNWU8TnEDcrH6milE0U0RycYH4Ix5xocQFzUpAmyEtUDosdB4chVGdoEWekirvC6E1YtZh6R
# DATA FwB1zdy4owEBBnVkYX0UwAFt7BqQOrtmjsOOY3CzZ8OqciIu5nwZs6UXVV3b8O9Ae61mJaa4dkLQabptnAvXBr99ycAUqpIqJGGK
# DATA nk8sJa/yrXLPqMA2RHiL0GMhyjk3kSVhr/ZbJVmkzP1fB0C9yFn9s4ixynRKf+dfVsQkR6n3AiSDEDYCimHuXtFwLkkuTO/cgBmX
# DATA JohC4nlbkglRhJ+1L/xYD7mhrryBFttEl1I7RvhA7JoRGUVchVouNi/eedLWRfYvSVk0RfAWlMPnTgNloW/7bdelrb7YVybSr0J4
# DATA qPufmzdO+F9pByq3SuyeD88YxcmZjKtMdQVoFCF3j/qH5Ebc76kP+0f9fIKmHPGT0aR092vzN4nF7gTJFJ6I6lqtkI9nVpFZ5AOt
# DATA 168tyO89ekP8n1MxNmiINR4pwZsZltkSLBO/0m+cm7vuURRa69LwWhJ80sHY0u0IjC0b2/88BwnCx/UJ7P8RDlvpBeDLsL6bECuJ
# DATA wpQg7meXRaWcdifqzoMB4NDvlSTAy2BWRgUNpH5pByS8EX5ieuJ7vloIrtu33QEwhIfFrTvn0d+QKEAMWKgIL6XkfpY3Js8Go4Na
# DATA eiPNsos6IP+1Bt2Tg14XizX9DHB1ncuFhhDT1foYKsOcFWOhO0+Fu5QT4do029jGuja1bBsPjOaYx6aGFfTIYBnQp6OOm78xLspa
# DATA Z4ct6ZvhkFLH7cfMUInvzyLKu6jvj2OoMHqcaxEfkUWDz6U2/LKOjh3HgikeBVkgpXzFdLGXCjkyyn2QBKZ8E4qKYxHPuzLxrGzz
# DATA OdJXZExW7tIzJcUujaWIubXDyxoVrBvVYse2Vno/i0Kzh1+X+yFEii98s/p4Y2tjZ10YlL/Ry9VV7x/Wzi96RKUyL7KCi4q4Edmo
# DATA hphe0INCV4ZhOpeKr0gXvfqA71HpTTNzLpVV5eIeUlWQPsaToPN4Y+uBi65r7R0lUvJlVDuhaSOyYXF8C3pNcE0LjdPu7wgpZIM1
# DATA CULlNvmYqyLNi+c54ozXFNYmQ+Db+hn401KLemBvZA1netTreOsS9eXnizM1Pt9Px0YsySb8RXJfy9XSY/avD16Pnfbmyps2XmtR
# DATA Fsabxloi614fjPe+c+ir+Rp9/4ZqA1dl4E2jc/XwJq3EcRnrdLicHbJUKiD0dMDaUEOoRNgXbv5RJS9O0FXqGf7dWJ88m8FkP8Y3
# DATA NQEr3Uo3iYEnB7NhT7HxRJG/7iABIqvZRYGEcTSbJjhvoPmCDAzQ56JhEiFDzYBo3ulyY7V0eVkis4HmsvXYKBLKviBps7KMQGJR
# DATA k9BVM2PUrJXf0ewtT8jtc7H+sAQE7OWQJoyEianaONWtwRxd4TPeNgt3UJPnZbGJNB9GCDb+Dv+BLwvcMFk0vTi8bkDHg/NPBzhU
# DATA CqCzBX7GHQ/cdvClk33TOgSoNzH24pfRYqj+zUrySsscD5viae28qrH88Ux1pkjE7kSiGJ3Kutn7ZitAL7x9GsyTI3K6E1B3Zqte
# DATA Ogn8JqpMDe388+fZztli8+VPDn/ftVPYS2ZDdTeDmYQtA1XPCkVVS+bEsZlE50QbT/CHNV7ILVA1K+NJXx0JAc1MTS+CzZwFrGN1
# DATA nqErghwSdOA8xRLMVPBvuPSH/VFyMdxzW4BEUEzVdX4SdGhNkXxzXE16G1DG2ZQuIkGAOantpbid1akC0gbAxRXxiTodVHV1OrAa
# DATA nQ77KUDXlHw7rSHPURP2B7+//wF3wn2ktZSN8dnbbmNV/e/O7dv4r/qf8+/NtbVbt2+9p5/R87W199579w+S1W9jAmaAUqGa/4P/
# DATA Of/nZ4w7v05qruvNtfp1FFmuN/fPr/d715vXUUCcKjqjjtz1+nXMraEev/qb1z99/eevvnr9p69++epXr//09c9e//TVF8mrr5JX
# DATA v1N//fb1n6hn6smrr+GvV1+++q36WAhOUMX/rV7/06u/V4V/WvJVPVH//rlq4Tev/0oVefVreKUaVUVVlb+C1tT//Uo9/fXrn6tu
# DATA /Ez9+9fqQ6pRFf/t679UL3/x6quGah5VYdeb59d15hfViXvXeiMEnMBUHe8/fTq8B38kAyWptZ4+vZ4P1X/ev3ecd3vv3zvJp13M
# DATA q1TkU3iJWjh8j2/g8MPjF/38FACY1J9aEwePT/u96XGrp6TTw3wZf9S1zWG5UEJj3lqzdR1Pp+Nl4BMv4NP7VMvyLmRb60/Plh+P
# DATA Bv3DM68BFuaWi8lh8jQt8sHR0/RuQlPuP5yeDXLvWf/kmfMEnfKad5PRwY/U8vOroWJ+UPigW+TLqi/iEcC/LJO4Zp+GsyM2gdf/
# DATA 9eRFv5ih9DzND0aj5wkm2VHS8rNjuNscK4Z0PBr0CmSp02MlYXcVe02KExDA6VICebIT0Kur54q9nSR5twBDyHQEzLWR7E5nvTP8
# DATA djTp9YcA8MSYtUowBNH8BKAnsde41d9/DDpzEJOOwE8l+Unyb2f9fJq8GA2UCHlvhQrdQ8+gST6AYfQPaWSqu0fwe6VbqP1SrMDz
# DATA RvHiGbxD2RTKnqjqV9TDd16eDLBVWROuUnGc59NYfbAEjcOiuORnaFHUn9FSAFh/UORHUAIuCPnk/XsrVFD9gScBjgkkKcQtgsok
# DATA +FySCqxdHZaBqhL79Lw/lr35DrBBKLSrXsDq8D64t9Kl0watiu8P4ILiDMcaEaEad1VUHcPuCyXr9LvLg+4BTcsjkL/U4/6zLm8+
# DATA aKGkvu0X+QTOMdYlShVq//TzwpTbHXfhACf83C8OW9CU3YH9eDqaPMe1waIrqj88qTBgEjF78Kmen3ucUMpOxRisSvAFUaa19/eO
# DATA u2oJxyBbm9A5tcXV30rmGzZU9Wvv3xurYnkC36rjcZYcd1+oP0YvQEsM+QqP8QBAAkp8DauB4irs1FEj+f/Ze9clR47rXPRVyiFL
# DATA 7NYAGKBw7+YM9/AmcZukuDmUGA6RPwpAoVEaAAVWAd0DjSeCkmzr7JDjaIdPxFEcR5zt2D/Of0oWt2lKoiLsF+h+BT/JWd9amVlZ
# DATA hUuje7p7bimRbKBQlZWXlbm+XJn5ffQsTb954x0heuptc3SxZbxA0+FhHfDSXZfeOrv76iA6zvItQ0NatIzeYj4vdJh8U7xOYFW/
# DATA phfS/BnMvqqiC6lgITKeDqhX59LbpdFuU15h51Lba6pdXZBK9+/+IPFmEWVsMaNKoqFluKBKieMxqttHdb8RjPsLXvgcjmOeRYSB
# DATA 7CT3eLT3BklwghEHOwhRw9Rexji8QRxKUw7COXgRaSZCGHiBvkUZxwozU+QwZVI/JqgfIZgutX4R+zPlvQ2Du/vqkKYEsMRZvkeR
# DATA ddlVgeixzDaQbqZ4RenRjXd12+eyksmn4Zl7PLJ/J5jMDoH7j4P+Ehny/v1fvQvlX1pN5/o2BiX0J+XLyelnr3Xe3nn787y9mOUl
# DATA nPwV+/jLufjzPfxz5OCv2L/v5N4v5t1vxLmLRdrFNw792elBPOCf7ztppI/TUHvQe9ptSliQ3sjeXftPu8jANUFWzHiojlpS2cms
# DATA ODyjmkhVQT9K2PlyILBQEVw9DGm0C045LDcOg4RFAybktMmyxiV2wFSIaBIOvN4iGs9RAoyPqRSZcvrDFI8w2tL50yXAGzKP3td4
# DATA IC0CAoED8XS8rHjvzDWG60OdHB4fFUduiyPW2fK4hgLBAB6Gw5ScRTRKmWEB+nqaMmOSdz8MH3ifka1gW5hepBiF4xnHvJBJLxgO
# DATA 0UoAJMEwnC9NCf86XiSZj1ZFI6STesliaqBmD9uqwqTivaUkjVClKMdiBrQCnKmtEDaeMoahGyDWEAMk0fCQ4p5gvJxHfUY3VLYw
# DATA mWOvwBEVIcA+Dr2JDmn1R2H/AYdOeYmIw6e5zPzn5/9PqsqKaDHvL0r78YzSYTxptVnFewPt7/H6PnNrUMGWKLlKC08gq8d4RTih
# DATA lhrqRDlyS309iGgsGoclxoHQSwFQlrqdZjmnPjHnxqZn6A5TIx4fQVCGNbv7ZnwyFZiHipQ9bH2yGOyNK2RN7FRuSQHCKavUyzHC
# DATA 9UMx9FGcStNi92LCEP9BGM6yTh30+8D+4xidod/n60dIKAIXIyieuDLJeyCdtOK9H/N9C241uj1MuMlQl6ZHIdEZMjwK9SBB5vMe
# DATA RptoLkWgpO3uQjW2IONmM1e9VffK8CGBRRTxhBIzVTHkyUuuId+hHJsNUCloRLDvbyADjIeDLNRCSaRPsA4CZLHivY7BR/YwoEkS
# DATA +MWQxhZlrvQenBTj38SkFNq/9DRnN2ez0wxnR5h8Y2D/Mlj/CqB+HjQR3v/uo178kODLTyGU02MrLdOVx3joESGeeDwu90KaC0dx
# DATA cpBOKOnRY6T7aBIkZA0H1UOslBwlCP0cHAfJXrk8C2Zhsn/Yj8f0iFwiXLZ/iPHroNaePbxdq7SanvyCtPYPsZ+dhvyT8kkSzA56
# DATA ZIEPylS2wePgkSQTTamDRPNDqAiUF9ikSlgvLMfDIRXooOL74eRxcDBCOo/4ngFUR7iTlMn4+w+m1HcP/NnDx2IkpWg6W8xLsg+s
# DATA hCfgax5xFtW79J0V+ftoEKXkhpf0M796OA4fHpK3OJqWeevgQT+EuPXhT6h3RsNlWfUvfZnmpwRa4FcPGo3Zw8OZgIMDqgkaM71a
# DATA pYa/h9ICB7XZQy+lKc3As+pvpaIxeEzn+Zqm8urLqjWTYBAtUvWzfClRDqQ9yieSp1azekhTqZTSmcWs0n1YqMYDTGBUnVRMF9O1
# DATA k115ZGWThqlpKjuvVsxBJfVjRqjYNZ6GgztYvP700UpBufh2AmJiKokDahl4lcGjeBb0aTZ4UGk2dWnUHJCMY0gAIS0THozggdSj
# DATA +YtsFIVrYiKFi9pgivcuJtQtlvmrj6hrw2IO6oVG5bvI9uVnbcvUNI8lHzRe7/2Yp0jsxqlXfrpvXURTxp/ur9gwz6QPatXqt3NG
# DATA 1yKj22BdeP3+7v04M11YbqVtGa42trouRCH/Jeui5F9l16eueaiyyp/FiMurgwh1u3I6SujLQfVxLjnC6p8+0pmrPjYVYtVCrVOl
# DATA tMnYop+GB4ycyE095vmR6d9HSTQ4PKJhqFLnkuW6SbUqd1e4SOaZTYMBJ9NGKsX+b6faoFSH0Heg9n+0tY106WoVv6lTlQqkfIVH
# DATA 5MUf2Qm3q1XzSNWrNOiRx6NaaeSXRvXSTA3h5Xk8o8dHNRn95HWYXwEmS0Il6EPD301me36lgVeXWpXm8UmpWcGXfRrRqw2VU1Un
# DATA +4djQkJkEgi7IgPyKw0JrOFRKleq9SY9ejgJHqoy1Fr90aHKVC+m/jmhgtY50/5umavJcFqqU9Z8rnhkrdY5J2uUF7+J6sy/m99c
# DATA lzfTSzxV65RivZhg/knuGY9RwbporXZ/9DiaHJXS4yNjNay5dmj1V2UgwWIeP5Y5cYn3K4hHV10FwnQ1v0qGXMKEaQ9PemWvhTHd
# DATA ZESclJ3SubZadFwcLiffPz8Jwylbcq3SLJhyrdo0w4qptnWW+7jC0Qupy7bUZUPq0l+tS11rfpUMYq0forlEvkA8LjB6wH+k4/nK
# DATA tfLfxxwOObcWiv1009u9QDyXiurfAQT+tAg9DgxSOSx0y8cVRIMegaaBbxxGD8PB4U/LHIOhch+iU5ZraOVDaHtQTaOiNwzRZlhA
# DATA OTllcUGPkAqefFwhSBPrwbEs6oQttF1+1KP/mL1vGHsXk2l6UBsmHv27aXzjDsrpexVCDvQaLisPsRrWZE3aaFJHkLuH0dEiCQ2Q
# DATA zK72A46GWulUOn6S9U+UqtLh16qpxPm20Ck8X5M+WlGAv1A1zWpm1nz3eptWD/OAlM/Czp3JrlQavleGv6adS36RR4Nh/i6qOrTc
# DATA ox3aMglnNCvcq5fIzqlR9qolalkaNrIcPa70g2TwyPIsltdpsasvWmG6SIY4LH4OvtgOR+W93uwAs/9yfxSNB6vF5FsqCJ+XKpMF
# DATA TUof2QCBr1BC+N02nq7U4Qm299tooLu2T62Hz00aZBv0b53+bQFaFdqJ7TPXAByzy3eXDUDdOBgkUhgNpcwH0/lI6mTPn+57uiyb
# DATA WsJfRW2PKyZuWrR1GgaoWBgkzC2eQgNSgcbxw7XC6+MDUkSs0nJy7Q76Nl/1bOfXruI6lSea72KjVJlqxNHDS66XsHzO4wpiCwbt
# DATA +ddpl3gTL+asQkTtWyoC3y7QA/21PZDTkk2Fj3KDlcA9e5z3lM1tsQFVMvYfjXUzSqsv1GU4OhnxsUyMVgc0KeNRVOfogIoyX5oy
# DATA siesyPb3HMauNDVqVt3Pl2FFxyLXIO2GXbrqIe4q8wKOeksWxxxHj3aAG4U5Co0cNG+K+uEju0qK8zHdHXX3EL9bkUah6eWRBaJM
# DATA 1qs7uAl51gsw3aD54A5GkrMNz3zz8Q2YbrVD2D4lP1571d0AWj6X3sxyzOqnlJz79OhRIW5AHSQ4KkZHBNpusU3TQL5MIpO8zXRa
# DATA q5PKDV2zFxSwre5JK761gAuKQ7gAApWkJ5NCPHJQs+ZZtQaPlNIVsoouBm8GQToK8xX841E0GITTT3Md6C9EiDCYzh9Td3tk4mAP
# DATA GbrbcyPMD7L3Nc7p+nZVdjZ17ELYLZguTxCGfoy1EWnlYTCJxsuDNwhixeSXS5+88m7U03vo34un8SevlCb0h9PN93mqywH54Wic
# DATA WtXk726PKpbyqBCVKgatCnhdv9PLzW65C6tJ1Hnd9TDvHTnHvpr4ZCnWbXe/DnTuAACLJt/Jcmn1PssGmvCv6oZcWINnKrvFJ2nE
# DATA zqLVhZnoBnOozKLxuJzEJ+ejbIWp5+HMtLoeRhvZTxjETf9vqAF6jhAep1fsBY/5J91wNESOg1lKqER9sCfQtgWyY56PSvOBTMu4
# DATA Lg6Qm5wf3ckY59uw1uMK5SB8xCO5DOAHtdvlGvtGK0ZkgQbBDPFiPlvM+WRDsbJkTsW7/ctYtlmDZnHMLZjHySPtdtdhWbFoPdAZ
# DATA g378XybhIAr2LIjWomFt/9HGoIMdaai3MPaqqEK+tyhMsuqd2FjkNAamu1JNts3w/HTj/LPQKeuYudpVmZ9PmqBLk8dqnhtdCIxp
# DATA sLo5P/bL108h61hsyM8Qd6yWFcCweVruD3WMsWmhFP3gXXsuZZunX4DPGsau2kWjznbBdVjSKHdjfjgsI6EX9urdrHFyEwpfwnRq
# DATA qpl3D7uXfufi8iCyZv7DAzmZkin3jJc003ISDhb9cFCexNws8pV6x7o1MU78u6XvHsimD/oQDNFvgmk0yUJGmZ8/5EWRaM0vOhty
# DATA ykf3RemGJb0YVQx4CD7m1lTwwwr5ykqdNSowClBzwx7NTx+Y2UbxpsePcyuGetcWdgjSH+/hZDzltU/syzu4ffvk5KRyUq/EydFt
# DATA v1qt3lYbvLCB6PX4IW6selWv1aB/eNkXFu/JBkD6zhc9Gciy7wk/V/PxeUguiPdM1av1QaOLjY93X2XaE94t9F6t5dW6o7p/3Pm+
# DATA 3ziuVUf03873a62f5h4e+sP6sC4PI4v5VdGUPGT45IXs0ESeJvNcgnis9rfxjdlmLDLc3hK/8L65bHed2vxkrtqLzgfZjh6zByAc
# DATA 8Fr40mzAs6qkW/UajaZX7zY8v1kd16u+V+vUy/Vq26s16vmKGbQGvbC6Wqvtulfv1H9Ua7fGvl8rd5ueX6PHq51j+vsukm5W/XxS
# DATA 4XBY4zrm6cIDLv+3Gs1mtRlmF8um6esrL0Wqndpxw69NqmW/1sAry90uZ0ZlxKuJVVzyDb5f9fxG7bjm18e1Ws1rdn7kdzs/fa9R
# DATA 73r1GpmP3xnXqu1yo/0jv9XJF6/T74ZBsJJku0m10h3V/Oqk3KrSP8f42KDL9UZnVKvR5WaT/jmmj4Wc91q9amO4LueNjZaqti+S
# DATA oR7ghOIjFQk+UBZ+yPP7A9VZDvXU9uBbrWarV8cFE32iR/h/hwbQrF7xD74V1sJm2D5UMbaDbzW7rXa7eSgI4+BbvWG/08cTHHam
# DATA nwetuj84lOX9g09euR8exaH3w3douvBRMCLsWbrH28dSGgrLaZhEeFYPaTvdjuGpgt2WBJmyIf1A0KTn54POHQEC5nbjjdT85nsh
# DATA 9ekoKEnShaW5w2IgDOCs1K40jk9KbQmEccJqp9wu0/ut8S2aqeZTLAbKbZinGmb1AR1Dz/uJ3F2zHKoUyMk3wP/0I+wkenSB5YFs
# DATA LUAigAVYJEGr6sXAjYcQbXEjRj4qUN0IZnOlLa0U7TxwpyJ7KzbGsOE6kcrj1b7+E3T1T17B7j0aJKL+nHeST3kDpPeXIC7z7tw1
# DATA WyArny3CZHmf9wXEyV66b91rbr6XJMGyMkziyd765+6Nx/So9azay/dX4RIkj/oZ9PAKtgNSbnlu6d3yPnnlwM7gJJzglLcInL0X
# DATA zPY4UaNKzsTJD8JlyRsG4zGMe997BOIA+q8kIIT8vKfsvmQC2tfvUFXvWZm6Ba6z/UOjX8w6LvTSxXjsvebtSS4qoyDFy/bpkrpC
# DATA ScmVAysDBx6OfgqnAdP6H3qPceS5P6JcqTdcJEU8/tguNR/Ol2IrUdpH+vFUHtc/HKq6yJU/3VD+kuQbVjI9ioZLLZBlqgVbbNaU
# DATA ZYhD4quZDJZ7mDzvm6YIQYX7l3ufvPItifx+8golDdKicAwx2AruVqcz6EZ8OywkOYpPNqYpYPTCaU4Xk71osJ+V5v3FpBcme5zm
# DATA J6AXpF8rujZzjw7UJtI9oYVD4sKLQW/65BV8vU3dOZoe6mMucsbllSz3iwTZ/+GH71Zkx+UP+HgIfQcLnPc6uPh+jHQ+LXmPkPBj
# DATA NIY8GtgdSZ5+axwy78YnrwRcDUEFu//AfZOM8U3nF72JcoxL/XHUf0B9CltPP4omYbyY7+3to48jU0l4TKAiyxSlA4V5wq+qKiQr
# DATA WN/QrYDZBF5u11M8xYbmveEUBUfb4AEm1JuAMOStY8r0u4qzhdJIF71JRA1Z8sJjbra79Bh/rIB9hv6+KRuz9lRTc0I0Haep0I+g
# DATA ExLNl3v7lP4UNzxWWf1LZO/HcuAiOA4/pUxW6MG3gv5oT23+5BeNCTSngZDa8ehCGcJX5OfHn6o3/oWMgFHKf/f4Bnqjfu7Hn+pW
# DATA ovrH7ngwgO5L+nJ9yZyZfH+FvMp4MQhTlY1sQKRf6X1mk9z8nibRRwtbW9+QtfvcafeW4AU1z+SNH+98jQzzvhSHBhj5jPNGjw91
# DATA Vveyx9e0DdsL3qeLcxVVpT/vUB1UALmLQDVNbfeOkQuoFN/x1t5+4P24UuHPg9K6O0xDEQJOUUzOBw+vVmEk07kqwuiWPWOq1exD
# DATA X8wGejN5bgO/qvfX1bb39XvcD+UZSYu3tKdqOzvOhBKgOA4r3MMfy7958zYLXnkbjx9mBs63pLrZ6CdTKebhzU0oD1MbmlTQiEhk
# DATA BQN88sq6nXx2tvh3yRh/lAxwM0jymT3I73oklm/rTJRP3tg2qiBIxsZr4Zdt2T5QefkEVKATwh5ibSYLmyxnQ33qDCjr0V8J302P
# DATA aDII6OMxjPfMe+liwcp0b9lgV4fmQMV6y4LZZHajbEfXD+Cq8dD8TY3kcgN5fZpbMRjjW/T34nAvXfMd4UQ11c+VzEzInPJrUove
# DATA 3/wN5RoGQePXZI/+xO/GJ2HyBlXenqli6ggpk7jpV+aeJpSEgrNd48QE3Vc99KwOgUrNGx1dsE2DyRtBAkTX7UEzn5vMErks+953
# DATA vuPt6azduaNzgkxxQsYETL3duaOKAvvFLbKsR2/+C86CdDf+uC9luXVLGkqBHawc6urnLxncwbd9uSNLVuoDo2M180iK8UjaEDeY
# DATA ROS3fXVPwX1IWmylnMMwZcdBLa9bdE1n5H6EvmgZBYpj2nFrB849RC9CHpWZUiXrRPbzFocbFeLY279zlzHjJ6+8bQ6FoZvc2gPs
# DATA ++QV6XpU/u/Kd54Dcnefx29jW92ev38LBf7331U+of9N39Sz5Diec6jVC+ZejWYstyQBPmxGCdBD699D4Ol2/tbsXTV+13/8xnpQ
# DATA Z2iH5/oT6dwyA8wOZLqD2e5g9nkHs92B7Bf6QLaX226szkE/0we1TeSMf86dABxbx7fvz5h1D54tGkDWRJ/ezm7nbcV8Tu7ZOs/9
# DATA vJxqPI+4xQ6Ucv4l4nz3VRppi91QL5IhG2aloiPrXdYKnlwIxvwtf1C9uHglXbofo3LlTctpX2dDxbHv/mBl7YthKuGBwsF/6xn+
# DATA wuXgCpjd5aY9oHYHHwy1F/BQMl9iU7F5fia8Aeko4BOx2qI8teGCpoV8HHnRI7/mIarrYQ5CaX7G+eBdSlGcVLwfzMIpn/Md8tl9
# DATA ekgd5mdj9SitEayObNKTbQgs+IS76c3QaqCEpoo3YEfmHa8Q49Y8AnyemLNNaIFA9hHOpRkanr/CMWcYHE53szKE98HChHu9KS4z
# DATA +5G8I6KfFjPAhrTiAUvxjylDqniIIA/1mAGQmuo2BJdjpgAYLhJCEYtVNoQX87CtScGhN4fezkNveQtz/DqOX+eisG0jQLwu3p37
# DATA 2MJm0UHgNYhtgjjPMPA8PY63be4Su/s8m64uh+R4/YPxBxZF1JYcfY0bG4OQ4FiOCehKVlHAvcn+qxIT1R1wyutRaCRJzTxnhqvs
# DATA CkfFePtHpcmbiDQXNhWfN0Th4iTg/UZNtZkknPHuo4qM7Lc5j4WsShTCmAO+7ZBR/ZTJp7lgslmvtK4wmxIZoZ91lIYvvCqBVpUp
# DATA fY/JlHno1ZgH/CxzPt58t3bgV1+9HStUWLynqe5pbrmnVlU30YfsrtuSrawoCqvr2lSrYPRg1g3mNuURwQZ+goFEMqH38p5gVU61
# DATA GgrvpU0zuyQjT3TML5qRn55LDdyWJDB/UrUl67R2KtklvUPNXLlrAc4AEzJrALCpqRg0SrdfUKlA/GIA5XvkDGl8FtCoo9ZW/4eP
# DATA Dafc8xkoGkcbJYIjK969wcDjM7EKFqTafWYY0nsXayiK1RMTAeNpF6Bfl0Avg1IB4jTi4I3YhUFvmy3GY/5xgWVYcupRosH/D9NQ
# DATA mHeExEZ4f6JeRFUsVPWaRErbPBZsU84CwRIAC4bSGIkwr4lSTAupSFMZ/DTLFeP1MQj0rVEOPrAXMl8mVxoP8NIk3BovPmq2HaAD
# DATA zg44nwecCwDJIWeHnLfD4WeAsfIjeht3jlQ484KB6g0ZbC5wNsK5GJ43ZkR8EM6pQadHQm2Xp14UbbF4CL8VKwrIjClR+BCLILkQ
# DATA n8V2RWkFtWXx1VGd+ec0kbPu7JTjuoTMDEklEAz2KYFvMZDsMhl2PBxi+xdo+ngsSL1RfEI/e9RC4i65riueAhegtKTcHcPvYpyJ
# DATA hzwwcJ1b9JUSs+Li5J3ePOBo5r0E7mpsPJ0pkV20dzkoF/QJ44BI84RGrKxk8LxlnjLIhmiWTA3GKW8XA9JBEY8Ii6V6VBtQ441o
# DATA NONW4mLKKR9KYcqk4ggjEnQ6krmTgBgdL4snhBrnil0wACp44GmmkC3lfDNY8ki8vaBoQwlVoo11Ge+r+OMwDKlYg2jI1H40uwNQ
# DATA A8Eh9jBiHwKZ1Vy2YLCOMv2CrohfGAJ6H7Gcj8c6hUiQkRVr0yIwSKaoC2IQXW+xFKNezmHP2CS6pZAfhumaAgqsyJnwKqGqMXVC
# DATA qRy3PAErPIxsjC7IXicJ14FYNGlJ40goxQWDCGfvxNEJTlVkkmS9H4L/ZUCVSLiQsR+KD5y3IDDBTzyQiKsOKbPYGax7Iu8UPKmn
# DATA 0prqdBglE14cWTe35UJ9RHUj83Fo/c5wjJRgkmFbpx5k0HO2+J1K/Frup/pgcyQooKbnQSpYmEcn7z1N7kmjK4s9MJRWkt8mhkyd
# DATA 5wHDY0wNCPhSSweLeYRhI0iYp2uimCeZ/VQGFOhLSdiYEAKuqynFxtL+1TQ+EftEL6EugjEShK26wG/GnP4c+ypR29IXqUAzhBJ4
# DATA aGTfJrjEiiug81MrY0tDNDYiXQlPFxJqbqo+wkhUYVJCanIckMaOjGCFQTY3DPMUYbosssma+YRNK2vhfMHMLyDaf/y4ZDR05kcQ
# DATA +U2WtoLO/3f2i9Pfn35z+r9Pv1QaOV+e/on+/8XZr73Tf4GmDf3wOf3761XpnP9JP3xFN32F+1n85k9nvzr90qMvvzUiOl9TonKZ
# DATA v0Jo5+dnvyp5Z39Lz9EzuA3qOd/Qm/7AMj5/Tz+Ips4fTr86+6XOzJ/plt+LUA/EdpyWznMwm8GgjONLNOD06M88R5p9FMaUThL1
# DATA NQSreG89nI3FP495RAxlbEhH0YxGi7EVjdCDI1YRZ2EWM8jmQvF4rPwTvVTT/G4V1cFyokpP9RQnrZOf3+gR5KaFdda1zPXJ62Sm
# DATA Y24FpMsuFx8YC9+0uftd+c4e/YoVdtivKbceq82tcKZOYGfHZrt6iR2svYeMPtE4pSzEyOAXtYeATBqGOWA6In/C9ch0++kcM9XC
# DATA bmUtzYkkzKGUaL6ir3O++W0OaK7pWU9LZuf8YjidHYcErgMJaMGdSwKAlyS4eWPO/1p8/06u/6Ke/2Ycv5jnaj1kGjzPXu+6DjEe
# DATA qwZYiif/6jXlXRXyoNdNZmolUTUe1VmClyrhm1CqJlV1U/IUBbaXjJbz0YRTkQMmXEG7SvCoJssWImkgHrO8zAIrtWBJn6O25yo+
# DATA K8fkhsFxDK+gtGZ0jvECETdhd0oPasSgztUdZnhBFIsQ+wGMOAmmczss1o9nTmPHaew4jZ3r1NjZ1avsNM3ZFSXfMOS/DOK/CsDv
# DATA 1Hac2o5T23FqO05tx6ntOLUdp7bj1Hac2o5T23FqO05tx6ntOLUdp7bj1Hac2o5T23FqO05tx6ntOLUdp7bj1Hac2o5T23FqO8+S
# DATA 2o7fDC6rttMeNof950htZ3XteSfNHa5dVXvYlenxu1qtHENas1Go9Uark9fNCcPOUAkb4XAjZa/PidZbTAPS51R9SYapMmqNVl7E
# DATA p04VvkYaqd3wGn7Vg7pNrdkd1zpVz28VVHtatWaz01tVymnUvUat+6NatzFqdI59vzmptWte9Ue1an3UaB/Xa/ks9P1Bo9dbU4hm
# DATA p5oVouZ3TSHq+QT8rj9orir2UMV6jbY/UrVoqeeYB1bUc1qXUM9hi7XUc8j4c+o5zUYnuIx6TnMQDmuZek7Lb9XaA6Oe0+/0hoNu
# DATA pp7TajVrnetXz1E2XmYzNn6hLgo62t3mbloXqKqzHyl1j09KHUZSuTWmZn90uLPSTvFtKsBth7YEYqi7cLTgauR27BRX5XbURLNj
# DATA wCra+JB3coyCQXxyUPUQ3ah6uiVzAj3cr1dfocPuBpq3Zf0kV+uFm3JrZeLOC2I4hxv2A6x6K6WStC5SK+u2W1JWQ41ybbqjZJbR
# DATA MPk7P5SqxozNKj651j4HI+Yqz25MVRg9eQEKcSo7TmXHqew4lR2nsuNUdpzKjlPZcSo7TmXHqew4lZ2XS2UnGgp+w7oHLP6R/U1s
# DATA 547ymMpxyW8ltsX9w8eWTM8jqTdUxh1OBqeOTDK36AnI73zyyq3VdyijPtQORb1k9cbsFnVAg+5inHuoRILexzEu6fkM5cdLPp2j
# DATA 31rMUsX7a3UG3jqUxgfP0NZkUCYLZX0D/fDaNo9/RVVhMLMpKi9OVeYP51mZaXT85JV3rZN3phg0XKoSyES3cM7HHUF3R9B3PoKe
# DATA PxDmzqK7s+irpwY38m0+C2fUCzae6y02OQ1H/piAFsacZmwpivg2GoRBmpNu4RPRYLaEchF7mpSGMzknrJlUeCtd4bTsrmfQuQjM
# DATA zwhfzuR8ihKUXoUQ6kz4+HpMu4j8rTkMqnZZrfLXK+wKE+RPig1eEYfrHzM+c3OFt9uC/jPkdEz2otSq6s0s7wYQMzW6fM5zvFt3
# DATA mOHTfmqFoR2IEoc7MaDJfUzuuonQXQ2pnNb31OfNd8vxema540+b7+QxV9HM9sPN98m4zeXnT1tI5eWgqaZzFxxqs7nDxWzhcs9Z
# DATA AuLnNq1r9gui9TzU6XmAfNJ1XqyzAtkmh/XNKCComi0vWXBt/Odv/ocpRzHjVv3PmKIUY844mGX8q2opkfekJQtQJACjxUzFMAUT
# DATA PHNRg600IitkUaZgNiObZH5dGpjR+2gSO53L8X/wsc7Bf6R5aJmrmhc/NMnsCRm3OiyuYl52z8xOPuuukR2sNoEzXFZFMTWjj17S
# DATA BY4Fs6XQvZYQQJG19UJNlBnqRRvo7/7X5gbSRi/N8w6agQw51Q300UlMfTShgc3Tp/xSBUFoTFpMEYkklzSreO+QlwfImcTHQkhB
# DATA ZWDCARAbHIU8rKKBZP+waqdQs1uo1nryVjEluLF2McPCRZvlH/7n5mZRQ4y0itCB9uOEJiOm50zVRFgu8zSnx5yuzKssn7xZgI41
# DATA EOggDL5DGsPjE9VEeRzJ1OwMi3N+0LoczQGin7yV7BLdWENl4/KFR7hfb24pPcZLU30cJBOPd3dlQ9wJrok4zuAYXNjUMkfUMLx+
# DATA gbEuFHc/HQiVRsjsseCZDqcQwZEWULOBXsjKHdFcODmwO9b+mVUnnrx9smLcWOs8iQf6v/9ldw/0BpxsmIhLsHjAJ4yrKV/JA4W0
# DATA uUsFY2YvD7zJgvzPOEiwT24G+mRUtPcjAY/KwRBEgoaBdBu0+JO3RC67z0NX+cddu8r9eDj3ejD7AK2TDWvw8T2qogm4bMAZ0yfP
# DATA g8kBM0IHg58E2J+jLD5FYyWMx6NJNMZ5A9QUWCoIqX+2iIStBiyITKwiDagZoa+gq+SKcakGyoNAiWjaINBckeq++36sY4+aU4hn
# DATA HyomGCeiyggHHfMgrhtWEf88iXbQy0Hu4sS5XSjtEqE0Fzl7SSJnF9XrfibYHXP7L7fLdsucmxzpHFs1CVEecVBro3L3M8oC+RyR
# DATA pp3HDW3ve7wOFe/VXnLlWt5raUQ3KXqvllzdZtixJfiCSVDFqxlKbA4mlSR2JGyQJ7EJXGRBJqXapwLCE4hyG5q/rKFL3iIV+VLQ
# DATA AlIy2BkhRUiLXNhrrEbxc7NNZnyal+ICfx+RrukRRANFYFx4ewwVuMUsqIVvFGfWgaETBazOSEVtJlGPYyaEWOfSWpj3AH172IgL
# DATA vs3jnD3IZjapLN6uCk7UadbhhbtQ1xZquPIygUc7CQcfHXzcGT7atubWYd067BOixo0g9XrWYd8T3U+bKTpTPHw6ShU3oRLOe39g
# DATA XnxsMLfMqX7K5LXVrSvrhdlCUrY8tmlt0V7esFdrNt1fCLQXlhI2PZUL/+Zi2pueKIYpi2HWTc8Vo2fFqODGldNcK/AmK+QU5jSI
# DATA BmwPstD02quavlI1i7oX+uWy51S0xNU5U610XlwExyFzrb9nIypP697ToG5jKgmZ6VfvoCLOmwomy1wHen4lxLHQNGcl1BlG+lQh
# DATA 1XhsvyWcaX8iM06G4KGeSRkRSeo/ZrVqwVCBUqNn8NybeiDB2GK7Z08RhPAEwEB29dTHQOIy9si640BCy7yvnHIC4m4s0Kgnbser
# DATA DZfNG9cHjTNby/YWQsdTj1HU0oUWPl8D/MVByZY4IFMhxZOcNuD/UCJ+35z+if794+lXkOH7ysM3luX7Blp/fzr9EqJ8q+qA/+v0
# DATA z6z49zt191enX3ssFPjb0z+c/Z+nvz/94uzn9OwfVKJfKwnBr89+gWv02zdnn3v0BYqEIgQIZULkQZ6DYCHrBv7ZiQE+D6g/N3YP
# DATA wxPCDjyJngWgrlUiABjVJ0PQR/RA2aVlQGjgw6rsPSWrG/dY80ANzz09aOkxezHj16ALcXoEMvoSPwnni9lWCcB7oLrwBosUm12o
# DATA PzsBwBze16PETev/rTbL9an/McJihZXs1py9FfXMb4fLcBaFhDb0/W+pCx5YhiChHSdXLAPI7GEsCb2Ys/9XZ7SoizklwF2b8Oql
# DATA AGmswSI49flpNMSgw2LwLOKM7XJJ/BAcOiGfXRYoD8AKK6TBrT/HFoYFU//Lj6nafKL3nmhDk5AqIXHWuME0LjqarsgC7m6Wm7HO
# DATA Ssd7WuKAuxfGiQQ6hHB1CEFLA14KGLwcQcAbAwXXgAl2ggQXRgQ3CwjERIvVYWDAM9OrrkMS0Cq1Wv7akEUtLsbhiwdL7ygJBotA
# DATA if6l2eoDaAzza2wsNZhflFjKpk8szR9z6AlrbUyLmM7CPjy/gWI7iQMav87M3FTgVPbRUQUOIV/GBliOh2UYJ4+zZEMVDyy2OD4b
# DATA CHJAjI4V8FQelLYaij9L6FLKa6mqtRV8k0VCzizfaKqv4r0fQkBOLsimvfsLwJAkXhyNvMWUmmkuZ9j5xamTEXQygk5G8BplBHd2
# DATA QztNki4KqG90jnCZKcJVzhCcqqBTFXSqgk5V0KkKOlVBpyroVAWdqqBTFXSqgk5V0KkKOlVBpyroVAWdqqBTFXSqgk5V0KkKOlVB
# DATA pyroVAWdqqBTFXSqgk5V8JlRFQzb4WBYu6SqYK3jh43gOVIVLK5A76QpmBfP6zYs8bx21YjntfP1OuiHjcFwjfpey7fV9xqZ+l6r
# DATA u7Fus4aZ1Kodz6+1vVqt4XXaXrdZrjV9r9aoUXvRVb/tdToFWb52q9vpddbJ8uWyzPswV/NLL7QkD2ttk99mXmCyGrb67TXP+76f
# DATA PV+vZpKJnd2er8srVX01/ay+dnu+0bTyX7fqe8f3NzuW5GOj3r7o+2stu71rWf7rO+bfthdpW368sdvjrbZdfFvsccfql0dU8Vvd
# DATA i74/X3vVHV5/EZFI6SRaJFLGMkskst8OBu1aXiTSPGJEIv1qvdfs5kQi/V6j3WpmIpH96qA6GBqRyEa/1ek0MpHIYW3Q6gyvXSRy
# DATA ivG8nD5YZusccoTyOLyCdQffCnVozMX4wbxWI8Ic9JGX0WwG0/o1e1hUhdvJVMBdlMf3Vir2nRrl7KZYmcuoXvRQuojSgvoeVSWP
# DATA dq21SstSNfTsalG3eXpXS75u9KwV++RzgdaCoOOWHQpqP4KUo5zSD5PwAKSXm1UaTT2UCsXdAv2KjVza2l4cTDFNJnhwxUwEPvm7
# DATA 1BSn4FQgnQqkU4F0KpBOBdKpQDoVSKcC6VQgnQqkU4F0KpAvmQrkqojjJDi6A6hHozrOmFGRb8tXfZIFlaAkF9+zGQXQq27R02QL
# DATA b2ND5F5t/9Ynr/zHbyqseHhvLc8AP7Mn6QczOWyAN1Iy+yYdH+n8+xeSzhvo8Xx8aRJMF8OAefrlVJecR6TuPJOjbzhUFYjkQviQ
# DATA buTDnwQHUnJtOYXE3Bkdd/renb4/5/T9miNc7iy+O4v/JGfxN/JxXusZfWFEjPkgcnbcW9zKa4af8+nTx9wEV6d4O9ComiwM+YCs
# DATA Qp17k8m+UknUPXTKAZCM0E8nYYY1c8EwWrabeSbJSTSVda+qYp3kVSDFN4n9NvzrZj1F45RtU7lovq1ETNbtayb3fnNd5n0r651c
# DATA xquV5uasG39vZ11fVHa0NwiPkpCm6ueUwErLlMC+ZkrQWlv9dbv2a/6Wyt/I0Kl7CSxaBojnlZ3T8rish0h3JtKb9RH3HOzDvGm+
# DATA vsvQqyIcWe8ts05u38Ak+0KfL80dpnMZSuRJkWc0JpGlwTf3liLlmBuXNO8A81fo1GgcIRCoACLmezOBDYMIcz9+DBzCTKlxEizF
# DATA 8Uhzsu9PNbHG0SIgjzMPQ6YGV8QWn9EAR/ALR+sVKciaHO1A4PniHVgveEWHrB2yPgdZF0CTQ9UOVedQ9WZtpWeJ+SrfCwJTX4b8
# DATA 6ofQ3zNsR1jFzriOmE8GIfGS4W8S6eJwEqUzpqDxPjLqKgzemTcnRGTuJGRl1pKn92zAK4UzLOMn9Ajsp4io8wqOK2RX5j5y/W9H
# DATA ivpoFCfRT2NDeaMY/AMvDYbQ1wkTAkVMwWRaJZ3FGUM6UxQxaZSaRYRBumTPO4onIUh5eDZBuK8kOhlCxYN7yVuTY40AIXiwSqm2
# DATA sIqg2MCxVWHDlCGHbQahzvu7IObJD4DYOqFYe6AHmQ2IBhMtpgEDG7Krivd6NI1hQ/SMltnVQGAaPpwzkOQlFVSQGkfjFGErNcIq
# DATA CCQmMOGXWUKh68DE2rL9lS2MMI6PdAk/xIlmaTcxq9ycLcKCLNg/ooysyOguCIXXeKnY8nnETx+IpWV+Q2+KFPrXlPlfh6Bq50Jo
# DATA RlIWPWW5MI/PgkFuG9U7T7cV6gOh85JeES4VZRY89WzCQ5iUUVjBhH62l7UHBwAzcBrMDWFY5o+oLshgqYwy4VR8SlRl2OU6xv4S
# DATA NmUcoUlsg16miI1zbh5SAnMCh9EAarAV782YuyTcn2EmAwmcAoxDDH6JlZsVBSRGVufyvpq89ALV2AuLQd+spxhNUnNFnMRSLmiS
# DATA fTU5yz/PP+anXnpxKjetqvIUSI1n2VjGigViuZmovaLZf6L31YzyxDhYKunwPFRJaSS82nf67EJZrmcQTWT8udo3YJvi3fe170CZ
# DATA ZuG0H42v9i28h/st3YP0Epo9gl7t+5oiYDEMzZ4h6niMJafU2/Lvur0YX5sG7Ys3v3JKtG5qtTtlsJtIvfATqYtKzz5bFMJmT+91
# DATA aJgWK/vKFUzXMB2fr186zikoCAcwhyHzvMJb5HWfLR7l55FCdEe5BS+3sVyD8IxuVerFTDYqK5PjbNpb8o7A0JzNaTAL8wJMgLHV
# DATA ysxD+zQFtvljhbUVk6Z0XpiVZtGEQiRB428h0M1ZLaGX4/B8ImnY5CSYaSGHndpgTYt+kIQcUc+xYadhmmqtwpcIumUKV73gQZjk
# DATA 5K3++fRLqE6dfX76J6VB9XuWufri7P9guap/887+DjJTp79dFbf6J6hVsSAVdKw+P/sH7/R3Z786/fPpl2e/pES/Knmn/0q3/JG+
# DATA /xzfvdNvTGpQzdosePVz6FrRf52m1fOgZEs2jOcRbCADYwrsgOWexUUQ2orYEwwQmgBduRqcMCeTkMaUgxY8Lg2VMM9ALsUY42R/
# DATA rWjk0ciRcqRrq4TV69hAi34SYrBwAlY2AJVB4KbVq4otcn3aVaCEHhTeu1ayik3M3PgmG9z1iFWR15upTb+wUmwSjgfBkvcRkn08
# DATA CJ1g1XntduU6Va+jG3ALzMIEZ0WZsR7H8YYssC2nLz3C7uAyUasg1hY8vd4PsvyjJBxEIaLR0CigMTVMEO3KllPUuBhNCQ4tpIa9
# DATA ySKV8Uxg2FJUvfvRLFxRsdrFUjfjmULXe1rqVbsUwulWORRwaRSgZaou4fxfisjTDTn+K/f7O7n9Xb3+TTl9McZ86Y2Tf1qd5TrU
# DATA p/JF9EbheAZ0QsADEswmc1mBk9FyPppgRVaKfiCuFkTvOOEy5w+Qlka1yOooDZhQM3qHAH5wTH4y1dWRCLUZbz3AmmyyYC5Fyv8k
# DATA MrpA27Wn1O4IRJhCLFGHfKZLHDHnfoMzlxCHBQhYnoh9QSoQooz+P8jBC94HqDdRKCkgfgkTKEBqiv7BngrgPL1GvpjHoIfqs1KX
# DATA E5hyAlNOYOr6BKbO8yM7zWV2h7o3iNovA9qvBrM7JSmnJOWUpJySlFOSckpSTknKKUk5JSmnJOWUpJySlFOSckpSTknKKUk5JSmn
# DATA JOWUpJySlFOSckpSTknKKUk5JSmnJOWUpJyS1DOjJNWqN1p++5JKUsPhsDnoP0dKUvmV5510pOxK8Vtevd35rNwo1zodr9ZslP2q
# DATA T39rXo3+aXQ9+pqvoX7Y6dWbq3pQ3bbnQ/Wp7tWqnUm55tM/DfW1IARFlVzt99YJQdW6kjCVPyLHraWP6pb0Ur3Zsppe6SCJKFFe
# DATA uCpsBGEzXMloo13z/A4Vu+nV6v6k3inXGk31bSWfYa83XJvP+qp9VZteo9kctaq192oN32t0aqOm5ouzNLCaDT9cl+SqxbYalNN6
# DATA 7UfdxqTq+c0y/VPrTHx6DTVLB5/Lfoe+rP5QeGmn06r7/S0vvYjUkfQQLXUknc2SOupV2zV/kJc6GvL/bKkj+hoMqzmpo2FtMOzV
# DATA Mqmjdo+qKjBSR4Og3+w2M6mjTqNZrTWvXeqId5iUGXrYWkIqs/nZZw2e0JP/Uje3JwO2ppHMDLaJ/LDnyt68g/pQLgjXMkE4WXpb
# DATA FSiy0l4NyLOHlW1z9FD4YFdxIo00/GIC3gX89ZbHtjvvjSJEVgvasUBPIPTm8hQat41WbaumzdfP5uI4JSGnJOSUhJySkFMSckpC
# DATA TknIKQk5JSGnJOSUhJyS0EuvJDRUOkJ89IoKXDq5M/yuXBotB7J6CLEfAjel1PyUBowo+erSXF2GNCKry1p96G2kywpCw1tUQ0es
# DATA D/Qx5VAunuSFiNTv9yl5/jld+/M7U5AiASzQ+/i+5dr7PornwVjO9/Fd7wXzUYXjBnvDWye30ltLdbOtM5SdZHFHpd1R6fxRaetc
# DATA kzsw7Q5Mb6byewYOUuNM6jAz82DpBfg9R28+Z+YTsWe0gKEIh92U8DNo88bj+GT7Wd9J9JCPH8+SOB7q88fgGTcdlfwvtqIskjB9
# DATA Am5z8ojJEkWZU5WgfPq45T0vXcwwqIYD1aOj1CgfEbJRwkYJOTxYJ+j0xtEcizgxTR5SZsIWIZN+spj0DsENE035PHZqDlUPEew9
# DATA 5vO7HyOEm2MwSZjTXRi0034c8xP9xQw023KueRuD9hvAEMlS9tF57KKyog1Bsg4WQCTJrToNw0GqhzMpbzpPBC5TO47i8YDPuiLn
# DATA VFiaAzMdOFpliN+OKMvjJROFm2ozbSfMOkyTjlPpmhWdy4CJ3Dieo+h0qRefjL1gnMZ8MHgrRfjbZN7cdeTYNr01TKzGY8LmHqNN
# DATA ri59c5TqU/QnsEUMz0zuM8b5XozjFY8Z1bORvI8NKSHo0aMxn8zF2fi04r3BbM1su54WqIE5UOaRKkobDLARiNMyxxAVq38wP4/U
# DATA nWuO83xCjsTwCmI7Ks6/ezhKg5dR1wkm/DpydNw6ihK+v5hL42JbzUydBhaeeHPeG1fGkVLhgln8FDT1LI6TGkbzB5KexFc4RYKG
# DATA Y7tKInOeO0gml+M1f12IqFF11PkvTGyOTnjVzOYfovLReEMEp2V0ugZC80zbUgiP0BQMRL2Mj+AaOM0NMyODmqnqexhm4fOugeL8
# DATA Hg/7BispNombYwJ/cQ5yZ4m4GYWbUeRnFEWTctMKN63YefqwcfpxfdOK+6iKTA5HsqOnFM88N+BNSJRKII0uc+TL2zs6TxZTP2AG
# DATA LHMhU+eoXkaQtLpZ1jML7dEt39dfvL1vn5dZ+0GT4dzFTMWzsy7PjaaV5e6uCqocb2SFkvF8h1yq2zOJV/U9B6lWsmZXZj2vkLol
# DATA axL0pJ9zUckdMqkfNLk0FzJcW2mfl1F/W0Y3CqHK/BXeyuppz68aqnS1KM2THRnO0rdpbKHe4R2ZuXjJa3W+7Rm79SYEqVOv3lD3
# DATA nCA+TbN8mkiHRwkGSn5KS2Zh+i26WXwjD0f8VfGwyczUiJxGzFYb9c1QhzeGD2XNRE8ZsAyGST3SKlCZMT2XNZZpAttUtMrkaVmF
# DATA wKQ/m5ZI7tTpg1CzoO2gcvriYG+nvuOw9/ZovgPaLyTQvqjKzlMmQuUdwNkG2VUAaovQMOlgoCPYhi9UirBZheap0qc+F7SC/N8r
# DATA 1jQqEL1etaLRClXuWj2jHchrrX3UGYUtvoUgroyDYcko6DDKWqQjBbAKdoqd4tKyarf4q6P63beTCOs22KXIUUS6BI366CEwDEf/
# DATA 5TwXqx1GebhDE0jMAsN1yy6KVVOITIWfVB1k4C1cCvLkAQxNS62IqkEtJrt2vu9jzQo5J3xXyLnQ7ppFFcodr1+YPiEco3pZRmmQ
# DATA 4jgZtmdbq0VMn8pLTziLuCXD6PY75paPtU1jVv/l/N7HSpBaoNPT5zBPjhrkF/Z4yWRsVv0oj0p8EisQWATbnFF62bp6fWm4Oy3l
# DATA IAJufejwWNpB/3j65ekfTr85+9npVxD9Of392a9Y1AfqQT9jDZ/P6TeoC/16VTxo5eHTP539CnJDPzv989nnp1+c/o5+/CVrEH1d
# DATA 8ujTl6dfl+mJr5C0x/d8Q/fQO0RaaKOYEKWOt3xBb6AbnaDQs4+ofwj+Ml4n5tFEqYUtS7IgiEsy0KrdqUl4BP1lTecsC//KXo1z
# DATA T5i0OacyTaPxVg2hN0aBsBpYlOFOR8hC12pIuGkloXXtcn1qQrwhYBTPzI0fqwvrNYWGUTZMvx3NTST4itWERNSY8YLEiixFn5dd
# DATA R2iXFrtyNaF7ngivQwi8PF/0QtPyEsGPsId24slO8Ir3XkwWMDVCiNSIx+B7B6UH1giYwwOwLFCbXQJ8HsumjwThwwnrMUqwjsGX
# DATA iDWCJLYoHrTdJDeDmDX97GlJB20vghMNcp7+Ip5e6wRd0sG/HKGzm3Lu1+Lbd3LtF/Ps1+/YxSxXayDb6HpzveU6hIKykoFEixJI
# DATA V/M8R8QNmzX15j+d34UpOx9yYjkR3YBQgIn4d9Y3wRIYq62oLaH8lkkwpdKlptxSWpO8yAxNZjSETec7yQYBX81xkB/1QCkNExrt
# DATA MqcfyXK/XthCMkwmxyJGRgEoCaWqjCTyUgSVS5anjyHzEw9FuhgvIkP07s9R7IgjHtHQo171QNRQTmigwJ5B9EHeYJCg7nRA1KkH
# DATA OfUgpx50jepBu/mUHUXNz8e8NwzeL4PdnxS6O+0gpx3ktIOcdpDTDnLaQU47yGkHOe0gpx3ktIOcdpDTDnLaQU47yGkHOe0gpx3k
# DATA tIOcdpDTDnLaQU47yGkHOe0gpx3ktIOcdtAzox0UVofVoX9J7aBap95vVp8j7aDVdeed9IOOTJF5F2Fea2bQDAfD6iatmbuv9qME
# DATA +F+EfXwpiBL2aTNJA9Mb1GpKYSh3e6vaOOd2S+eH0vboHo9+K9e69LdK/3ab36fr41q3Stdanl9r0LVWud0t+w1/1Oi+50OwqN0Z
# DATA tRuTWr1ZbjRHrXU5afibMq4EjG4f5Qyo4deQGXrDpFzzqsci0bOlGsNhr9taL5FUXTFPynPTr45ajep7KHWj2zxuVCeNaqPcqNKn
# DATA ogRRN2j3WuuS9i+uBiQ2r9WApPtYakBUjH67nlcDqrXrnUbXVgPyq41Oc5BTA/I7zXoryNSAesNBYzAwakDNervXCTM1oOGwP+z0
# DATA r1sNSIGS9YEPXdYC1lKeCBvXyttRiEc3w+1k9xaFf8xEad2kSIfRMNctNSoN1v/xWf9ndT2qlc+UBjfWMC3YhQtCNR4k5SNMjaFn
# DATA UR2ERyVr7d3+7Pnd2cPSt+rVZrvV47DffmlzSt0LJqWznM7C/kVViTTmRfRwBVJZK3KbF8fVUrjEhMsp/TAJDwZB8mCz9lBWwyU7
# DATA 65sxRwH2ig0xdnJKQk5JyCkJOSUhpyTklISckpBTEnJKQk5JyCkJOSWhl1ZJSCn9fGQd68rOc+fPcRVleEQ3SE55Ux1pdSHsCEA3
# DATA gjpPf1JhMZ834gkToK8c8ubjbVhKEraqAAdV4qk6vqYJafMHxaSPykROn7RwZ5zdGefcURt31Nkddb7kUeeN5IPXcwT67Yi5Lvgs
# DATA LYcgi6dn9VHoZ41u4yb4uJVzgemQvSrKcJRyrz85j6LZPGsGrOyKIWnurOXmbtokzbVaNU/T3NxCdc3OD5QuavTiC68KljUsynJP
# DATA RnCtH3o15sHUppBu8XLPhzT2KXkhtpNXb8eKJHDNEy2uLvIt3m1vnoQPmCvy3Mea/CIbBkwAaJg+Of/sbSnNDkTVb2n7hMl6MNnn
# DATA l6X6vTBIFyCNxsHafpBkBNX350LJRyNJHM/lBjnWDFqf4Ahkz4hHnZDPqng/ZOc2Do/JaDAAYlCdqLS5GytxmjgxxENJTHCy4n3I
# DATA CwACjeQB5ltUxH7kTpZoaGqIaJ6jr4aYVu7Yvpwj9ZIFznjjyHWAA/bgcDT+HPyBhNjIZrnxU5qdLdJZKPyHzJgdTBdDOOIEcylJ
# DATA ELpIg2g4xJVFj/nUI/hpSoxld9ZhPUVCQEWY70xw/aKc83X01g6+WvDV4dWXAq9elNv6KVP28Lp2tgC7ndv6HnkjBo0MIBnHphkV
# DATA BesopFs4rm+a7Oe54Lu4DlrrVbu+cmrrtZxOl6W3zhb9NRwTRKGwTwhlUba5jNSa4c+SII0IavJSEL2u4r0uvEE0SxKymjCYAqJ8
# DATA DBIhoXtJ4dxYZlQUHNncAKMIdUWa+JkwXEyYh0DdA3qDVgy5mOH8QBOxGFYnEw5/uRhPcjXjwJADQ4Ux1UXzXDQvP3ZuRFFPmdCQ
# DATA 9YAhXByPx8KzXxTsVv0kSDMKv4r3tuh0M0paR8+X4/KbJXE/HECNW6jo4uSzRSixnCfR574XGVFno8Y7Jw+qNQEn0VykpsWTeszl
# DATA wjlYcCc/ChZH5DU/JDes1QJLnIDAElnuUfIOGDCC4RBBMQ6VZCFP46ffmcLfz0W/dqHUIsJJLxyABG0Q9hLyyKKKzC6USQCxQ2mr
# DATA lLV4/4yeUeSAAzIFxEGZU1BBg1SjCzDHIV6TSLBUkU8TBhiMw16QVLx3gZ+QTTJSqtxACYENAgwwkETojYV4bcTEeOuIDPljarEW
# DATA Skg2her1Z9Tw0RA8b5MQa39Rf6sY+YhZrdl4pnNEcDiKbIr8MUQ54uHQOyKXpYso+yS98YIqtR+AsZHtGPLqwUmwlMCUzqdqw1SH
# DATA dbj62A9QMirnVC+pMHAjvsQs3IeK1hBUmAmfLFCGa8w5J6wxh/2w3ojXowyEG6POqtTsacS3gCac9cEzomoQTpmeRTAmpsJHUCZh
# DATA +qdoTD+XdByKC5CJ7fSDJFkyc+M9qrOA43YqIVGYF/E4reNzHDAlX1ZJ74cRl0rixIr9EiG5ozgeWOF2eWtMHY284VD6Wr4JLyf2
# DATA jb68ZNZHGmNeu7DYN/J21WLfgssj6eCKvzCaQjg+HFyD6Pfr0LxXdKFq68g1aHx/XGAhvZY3sbj3u+gaMsaQX5NtOako5lzt2/gU
# DATA 0MdGJRErRLMgSrwHiBYHq6W7TkXxF2OqY4nLxEEyOEJs3ZaX+X+VjMw3LOoCdZgvvdOvTv/l7POzX63qyfwz3ff709+K5Avfxcov
# DATA UIX55vSP9PEL1pL5quQZfZmvTv9w+gXkar7CT2X91Fceff1CJ0W30Qt/fvYLJS5D+Tj7O481Zn4LbRqo0DhRmedApnGqNbtWYnGz
# DATA MIYEtPLccyGYfkPP1yTuccTbtuHklGgYc/cyvXCm3GUcH2VPu8LFdLBVZeYe35K92WnM5GZzZmS4aZWZ1Xa5Po0ZLqC563sgEqe6
# DATA Hg+L9w3A/WwEvbDfd54Ey6uUlqE+kBLGToTAnGYaQGM8E0NDOHGZ7U115aoyZhAaRATj+cSeQB2Cr3gKJPfRQ4/twvuQtwdI2PYI
# DATA +yPXbSoX7UNwtGumb7TZNJwzpzn2fpAPT1c0ZLZZ3macstKHnpZ+zLbsO/UY59KfyKVrOZlLefKXIyZ7c178Gpz4Tj58Rxd+3R5c
# DATA bLFY7Gzb5FPsMdchKVMsaKYsYzgnspxTbYaBkphB+I3pBhDpmlKTprJai2IY/Qxxq5CeOI4SlotBY2lZGSp5kOIijowbRWGshopj
# DATA vYCIzBJoi2O7kuKRbDPDNIE+9sYScTtKQj4PINWut7qp2Dp5f1Ah8Pdz9UgO4f+5ShILM+RlRsLEicU4sRgnFnONYjHn+IzdJOHP
# DATA RbY3Cs8vpVP9RODc6cM4fRinD+P0YZw+jNOHcfowTh/G6cM4fRinD+P0YZw+jNOHcfowTh/G6cM4fRinD+P0YZw+jNOHcfowTh/G
# DATA 6cM4fRinD+P0YZ4ZfZhWu9FrVC+pDzMcDv3B8DnShymuOe+kDmNXS73q1ZrtUb1dP/a7je/T93yN9NrtdmOwWp1N36t1qlSh7WO/
# DATA 0fo+fc8/R7bZ6SldFm5LaStpuKXosPg5XolGN9/GjUYhI72w2y4m6Pv1yyY4qHb9dmslwY5/tTmsN2pXm8OGmM7V5dBuFGrLK6hD
# DATA q1EumOCGVrYa5UpyaDfKleTQbpQryaHdKHVJ/Op6ygUTPL+nXEkO7Ua5khzajXIlOcw1SrNxtT3lggme31OuJIe5RrmKHOYa5Spy
# DATA 2PStvtzNt3KtXkhRXUhU7RedfyusF6S4Wt1G0FgrlrZOdKzZrFuiY5J+YiTBLJCiU13RT/ObT5ZAs9O1Emh2L55Argjd1hMWYbcE
# DATA LqJnJhhN65kJ3LP0zIJGq1EP83pmQ/6frWdGX7vhMKdnFnYGQW+Q6Zm1e61Ws2X0zAatfi3oZHpmnX4j8K9dz0xFPdSGBjMTkmA8
# DATA YUkOUFjRC71IbeZnHV6pXLPon0+5qGP2vZBAbBSUJCeFvShrkrMDkbzIk09drfuenw0zfVm/S07fTpPjo3C3paLmLovTVqrFVWc7
# DATA ZqJtJB929mUiv7J6WKtbi8Tq3pqfj8Joc+U9lqNgEJ/wQgxW3KqetjmrbrscsOBZsZnNbdhPpyexqrarmzXQ7Do9J6Jh1VbBJnmy
# DATA 7DshNCeE5oTQnBCaE0JzQmhOCM0JoTkhNCeE5oTQnBDayy2E9khZd0QNd0dJmeEzFbrERVIXcXQPFSG3C+vmHRrYyGb2YFrRneph
# DATA 9Co/cRjdurX/CBf5tsNouHcSTQldEQ5bzubxawDxH0IUY/IjTmf/ke5BszsstMZCIHsNv9vottp+t3Wbs7T/Xf6jstC7Awz4Q5q9
# DATA 130ZeGv7h4P4kbyj+Iq93v7hY6bN3Ov9uPrp3Tv0rv1DoXzDhW9z0rdqh49DAuuKC87Ki+i/cYJ7Kh/7dLdiH50tyOupYe+xZA/G
# DATA cUf9/JM4mu7xaEU1CH04dIZb6kdZoN3bC0o9ao7gVq9E6DFD8qq04+jORjQ7jtAw48g2yDvSPajd6E1SNpo54rWM8WVGgAPk6Pcz
# DATA bCWYDvbG0f6h1FH+d16Vpom7Gorv1qr7+RvgglV+3sC9FTk9Tcb2WEvWmaOfjlnFMausMquYw8COXcWxq1yQXWUjKfY1sK58CDou
# DATA zQAyjpnvgzm7DPHK0yXyugl1OoYCdFUiQV485MKcI0unHspGJPU9xya7okhXswTpWrYcXW2LGB3DF5g+PmD+gaYoiNGpezIxOv3Q
# DATA ikZcS5J6KBBps5Yc+6S3EF0/786asAETAj3vRmbY/egkHNMges69flXdOyUIXLh3d+k6Nm/0cm7R51a17q+0RoP4o5TQQzgwVHuG
# DATA XodAlqHFEfhepNphJbndaHuYxMZL40UCLd+hyKmAf1tQIzgcMn06iVoQSJwqGh8q4tJTh+4NWQy9c4UtZlS/a/P/UJnq1DBj3SiM
# DATA yOzatDbqqhYY76Q29yIwhmS+xIFOBzpXQWeGLhzqdKgzPRdPPjWuv/ssNcSZ5BA3JEdh/gZ0GkGySdRPYosCb8EIVfHfBdS7pn2o
# DATA W6xy3xmnmPUo5Qy1SAlTyfXjySRM+pH2gYxckxArLdi4sDP3H5dsdve+RKt6S8TMQuwygRs1Akqi/UvOFHsp1vBvqfNuqxBVhWdh
# DATA ifxJgVOFOfSPGQAyV/jgM6TTQk5H5U+WG4RwUGd+LfY0MV/oBKnPeeRp3WEGSvupFWCHoCn6ArSm5L5oGw7U4PxNBnCb7urHUNyg
# DATA 7nLMN7+Rfd38DBsR7v4AH7agS3HMGuFJCNWGJHASW+BdroWx50M6tDramUk60KBktDs4Yi2rO6ou7booyAHxbhjTzyUYzNaULPh2
# DATA /z8//79aphTFbKuaVVBMUVWSgSTzpYAxwnfsmaDJo5EkOyGa9pWBuwY8X/TuDQagxqOnRQuoj85G1s8TRdZPhvYKHmT4J96RFVG0
# DATA YjKwKb2l4r0eTDNVwOlAJqXy09tQhMFL6lVyskYlSB87uVS9FqznEtXb2Fy9OVuUWgZeFgxPBZkHY13P91hPhpzErCS1pifWXGsB
# DATA NgHMo0loi7LNxguePdP8ciGInhWQVETfuxdNUFdDQmvpCGJVDL1xqebj6yxOGaJXvLcgvojXDKK0v0jRQJySLEpeRS2b/nbR+t1c
# DATA t6rn6lrFiE9D7xwfdJ2+ib09gVf/j9/UoZU0oDrB4sEUeuYnkA8i21pQ3VFbyBQ/9WrUoF0ELWT9pR/SHKTifUBDNk2974lhi/lC
# DATA AYp1kvi8oofwxqH3un0HzhBKuIRn0mqTV8X7Pn0N2ZCp/a/MkC9dxdtHiFw1f0yOliYZlESi69jA2SF1/LLwOWVaYOAOJPuCMc2k
# DATA DmXFJ5WxQO6GkSJOEyjpcUwI5cH3wV2Kk4Ep85YGJpFgqkWpSvIy+g1LKJI3rvSjSChPoUd2HMXUQ9TDgYw8z8bg0brQ4PHfFhGv
# DATA fGrnrRtBKpjsl3wcDJsNkDGQBkYyHUK1e+k4mlF9cufgsQVCZzy96TG/qY4IgkEVXl2YWHlo8o7CuTQdVyEWEtN4EuLC0SLkgQNP
# DATA R1OZqNC4NL+S4eP6nd8b7JegiRQZ0zbDooQ15iexDMhStRiNU5HQFKLkMErIu50gFW3HTGMbGYZfmq6j6yeq5xMWZFZnvJOGJpxW
# DATA pNH6WE3uKG08MYmxkMtzB4wULDshwwswa7Fy83BFlo1tuGKuSGXdpQ6mFng1kbD4b4GKFnyl7jbijieNUjlP6+lFCLlksy0XcnEh
# DATA lzUKCi7K8uJHWTYGUJ4pRYXcUYFVTzm2tRa8cTTHEWdmQmFJTKhYKm/CIZjsQT5PwhX7tCUYnmWu8vP0k6yDH7IqyUdf7r5KA2mx
# DATA v+mj77njdR05y2edy5cLwViGw6KcxMqRdOm//RjWIW9bTvs6K4rlMYu72WT23B5rhDms5/gLl0etxIz8u/cZkxsTgQhyMF2aVavv
# DATA xyeQQ14q23nN4wsLRKcIVb3mvUH3hzSYAgwBhGRI+DVMwqIJG9w0PZHZwxwb7TxeOmb+/UgpumptKojRBoTNoI8L7jICXr34Ybii
# DATA F5W3lrcjFszkACRVx6I/p0JKs78MS062zmXMety2yuU/sSzl/4bk5NmvPShSnv7u9OvTL1YVLgt3/jkTvMT9Je/sZ3TtK/rvN6df
# DATA e2e/PPv56Zd4Avd+hdv/IBKYdPs3p787++8Qr/Tow+d02x/lVqdj+RxANi/luH+iDiCasR6F5sk5jwQVT3bLe+lCJqyyIZ91a+VB
# DATA 7sDwGexMOCIwlWnUEBNW7nCIk2FpYcSb57eoWL4uNGAileEkLPMQTjr9TQtYFprk+tQrgQOOreFeGR6roMtPxSeUCZonPlQmCROc
# DATA IiJ2pYKWvFtiFKQcr4H0jwqUKwTjRC13bcErl7e8B1x6JFjFaEeXeNgcIMCmBYLMmCVA+81oOIz62JCPbcuy4ybUGuD61mlIadDP
# DATA iYT7VxQtd7LBzbAk37uelq7lToVwApfO1z+Br9fylhd38S9JhOaG3PtVe/ednPuFffuNuXYxy1w1ZDKXT63fXIfIZa6MmJIH+YJh
# DATA W6kUAMlOZnNxhbMEQw906kZBL+KFv3mqW42eODrCAssDMoNU5vFkx2qZG9Nt8czGA48jMkgsf4nCXwrGv2RXiUtUo9EExLSB8j+m
# DATA oR5n2LAGoqQdde552+uKrKSypHIOLMiCEOeSKVKQCuoQFYCVz7Q8C5MyozpqgcWER9lDCybgRmS5TIBtI2xwGphOA9NpYF6LBubO
# DATA DmanmcwF8PDNQfvLIPsrAvZOHNOJYzpxTCeO6cQxnTimE8d04phOHNOJYzpxTCeO6cQxnTimE8d04phOHNOJYzpxTCeO6cQxnTim
# DATA E8d04phOHNOJYzpxTCeO+cyIY/qtesiaW5cUx+yG3edIHDO38ryTMqYl9VZrZiqL9byqWLtQ4XX5XWo8L1nW6LSq7TUVDtnNlj9q
# DATA NCblRsOrdUYidWYJjxXVyDLhsfqK6FvVymtBUm0lr9XWprz2eq1OM1jJq+9TXjutq8pr18pru7M1r0rMbm1eG70O/5rPa71W9Xyy
# DATA 36vJa71zJTbQ7ndaQW0lr43qVdpAo30lNjBoB4PWqr02uldpA83WldhAu9XptXsreW12ntwGrOQotUarPWrVq8e11vc7BXlcGlD7
# DATA zcuJ2NFYqkXsZFi2ROwaLRo2OjuI2A2GzbyIXSNsDKqZiF2z3Wq2m0bErt/ph71+JmJX7zY7bf/aReywh6osqxvauzYs/TpLra7D
# DATA mDO7/2K6dMWgaz1bam1J0JVT5nMqu8VSW9tiqXpOmCW6uiqjYs16moGJgppydZsr6nCIqWHBSf5T59+NLlw0JZvyOqIMJ8bQyKvT
# DATA KatZp7J3OcU4WTFQi7hrm8CE9orxgo1ic1YLbMGmqxbj9OWcvpzTl3P6ck5fzunLOX05py/n9OWcvpzTl3P6ck5fzujLMXujkpLj
# DATA mCcV+rvylQ/v0dfb+lcRmmOw+ckrb6njfwNzEhKH9VjJjDXZ+mE03uPUWVlN+DPTyif0v+m9OW6TZNUPSoBNfWNxGJ3ugCbcHp/g
# DATA WZP47WIqnIz1aMoewcidOR5Ed9B+80F7d8D+BT5gf1H2w2fm4H0W2NrOhsgkb3yadUoeipAFCJZH9H0bF+LTPaf/nJ1YPY99JwtU
# DATA Xgc3YoGF4IqJEYs8DuewIt5TAj1MhkC1Sn0o5cQMtdAHC0RjeAeDd7SAKFgvZG2wwGL9Bu8BTdbhp7236WoMknvNfig0USzRoNgV
# DATA yG5jTeAsJ8rZ1BV5A6qfz5TjHHpPDAJPw+bChzOZViiW6SLr4VYmpUKXQ/TaFr9g1u37MXm6kTqtLptfNfn2+wHoFg1NfxKeBAkO
# DATA 1CtC0ZNgLEfzA2Wg3hgFYZ0EDqBHQSLEFJL5/HnoecAkqT9YzFEkcwi6yFG+mkddy0a1YSotwSo2PEBgE4aHL4MwMFTqQcosDYpY
# DATA K2B5Gj6tHs23ZO8dqN5cIHMYRUzGLCINbUggwEyp8YNECRjE41TpMRo1HU4meeCdYBTi/OK0/ZZMfiCvWVOJL9GJdTsVh5EdRi5i
# DATA 5IJVOVoqR0t1GXS8EY1fG13V9yLuAwwSAkX0pBlsqMYeWNxVN8yJeBPiwBLcYREcoMckRM2BpXK7PLB+zIxO5kKmcNuonicRXK8K
# DATA kN1BJViiTpDsNQEmvsQhIbz8nAzr502GzYUsw831GZY8qizXilmubs4zh8Zs04Vp7fGLb0tkav/cas6rMOvvWZ79tXluXjbLOmBG
# DATA N7y3PuZ2To6zBEymrUtWXa/NtpVrZT46081cnjcKIr++iMYDy6NhtHh+dZHfEzcs3j2Y8dEbXsDWcykjnMyjF58SUexQUvwRPRRC
# DATA j+ueNwxPOKTNgeO5iaiCB2sNkfxRwkR1xv9Pw2OteWUowH6oxnU9FEJwLYAsOvbPMiCveH9NSGHA8x4aGa1hlmD/ADuDhHVNa2RK
# DATA KFsGUu4sVCJ5M0MPTOlomiE6cNF805TtBQbhtnd1INyB8JVA9Qracjjc4fBtsPrZoY1Vzk53A46BoS/YLPCQ2yFfZXrhcebqFEVp
# DATA KWMxZVdjCE7B14m9VfA6SHwmlJ1wryqIiD43FEGUdBGJzIwcBtnEuXpp9eTspdyxQYHfg1HoWQR554HTT95FP3nKMVQ8IdHUzXdK
# DATA OFmmEPi0RTlZhxWt4B9UbJ99BeWsNi4oI/nRZglJXa8iInkvF7lHSJtMBqK0SYhmKgimJuER1ZiJz3IcViSx6D9DzJ0V+yxZZMo3
# DATA 0m3TeUQTZlmB4LlyxXsjSJIlSFnjaT48ngSs2ciodZ4sVZSYSVmxBzKRjCFmHk91nFxNHuxOmq3+6C6SrS6ZPZDi5bcU39SvZlGk
# DATA C7zZlztmAI1TMxN5Iq3QzJQv2MxvbW5m3SlUM5ugf7YkI3steMTQDf0uhliAnEA0WRNC7HqVI7Uk64ULQJiieelFEk/H8cl4KZTQ
# DATA CTMbY3CFLzJLPdTmvIEPA+TIjIpP1ITbi3ZjjZgbZS7Yjh9uETPOxivdY0V6RFEkJyG0WMnlTAeKDJxbUiuBZf10EAU0C5wwQB2G
# DATA 8yX50wXqOFLBq0D3ZCU3ZibzvOhC3jXTR0vNEg4534eYkXLMjSNgWCCMRHDtifvmtoLeWLteegy+v/MYTAY7p1tEXTf0pqy9nT5Y
# DATA roy/WttGmhWoRoimGWSMwkmUzpj72nuXR8yAowTjIDkCrTSYGaep1qk/iRMZX6WvyOA6DCCRjLDAlfTL9aV69ofV7+88rCrfRfgK
# DATA 9PooaqAc1SDQCtamS8q6N4bLWINFwaGItvDpOJDjoCmVvnV0NEWoRyaiGmEisMLU4ACdySxhvnoadaWZOR9X0fd2KNhzMbS+eaGh
# DATA VdO6A5gMkuAEHYR3J4yjobVQrYJr+g6FHsIA20KpckB7L3jHxjOY0XBjacjTX8wrHof8zFq22h7QT4IZ6pyPhOr9FDpC9mTturWE
# DATA l2rRmxXwfqII7YsfU8wkMPshefuon+YlML88+/z0i9M/nn519kv6/DPoWUK28o/052fQsTz7XF9cJ4v5zekf6P9fnn599vcsd3n2
# DATA tyyK+UeRxOSkf0dXfsn6mV+zcqZ39ouzv4OA5tkvWB2T0j79w9k/UBK/oL+/pndSCrjpZ/TD7+lnuudf6CVfnf7p7FdOJvO5CJRi
# DATA WxqGKzUsKsvjpNMDiUWxC+vR9KDE34+w2R1R1D4k65RQy3HAkavATBFMzDXwEIXrjyreWw9nY8AXGkzRWMi1AjQZO/BW/cw3xuS/
# DATA pCcif05B046h6jHjphU0Vxrl+jQ02SjNXdhayGvqKgK4orhJph3F5vb7/NUDaddiDJKwqxTQjFLJCqKHsrMxxJnfAPpBy3Du1DN3
# DATA abtrUM7kVVJeLY8mmOoiNWMAaniah3xErQ875mP93nthkC7U8i3V2AKiUKyugJajsdLEnlPWGfLm0ThUIeuE4+UEkAaL8aqc5m4m
# DATA uRnpFPva01LU3K0cTlLT4YLrwAVaa/MycOClWE69MShw9UhgJyBwIRxwczBA7LJQC7bc5rPWp65Dh7NQfC40wtSsXWgyUxTf1AzF
# DATA WeUcI4gxVnqc9kEari1eejbMf5kAn34bKkNiOVq+Mn0QzvuIe+8qx5l5fAsxUObSzP1PBCcMsC8PrFFgqKH8epIin6zJ4QFe+Ka8
# DATA xYOyiuOjn6cp7yPzeA+XYBEdVCSvhOJKPEqpdfJGCQ5bBWYZzUlvOulNJ715LdKbO/manaZAFwHNNzkFuMwM4KomAE5600lvOulN
# DATA J73ppDed9KaT3nTSm05600lvOulNJ73ppDed9KaT3nTSm05600lvOulNJ73ppDed9KaT3nTSm05600lvOulNJ735zEhv1puNQcu/
# DATA rPRma9gedp4j6c3C4vNO4puUekRu0esLzViX67K/FHXDblaxfkN4qPgXv5XXL+wOhmFntZahCejXRzW/+Vm54zVrnl/zatUu/6k3
# DATA y52GR/i43K2Xm+V2t1zzW57fLbd9r9amL/V8Y7Q6nWY3lHfk8+w3/CzP9L4szy0/y7Ioi1qG0ay3wlUpy3bXqzXbo05nXK5VKXvt
# DATA z7qU2Va97NMPrU65VuuU2+Vms1xrdAvWUgv7Ya2gedhrBcPAX6d52FhXlIbkvq9y3LZEGBtWUfI2Puj0+701ioy1jlf3O591WuUG
# DATA laTe9apUpo5X86uflakt6g0qYc0rSCsGYbvRWpu3Zqed5Y0Stqq5a1lGNa8WWWv0G61LKDVy19NKjdKLLaVGyku/u4tSY+4KlBr9
# DATA sBMOLKXGoDVoDzKlxvbAHwSWUmOt2e/Ur12pEXvby9sgDTlcK8Yl2Ng8pJGMLUqIUg5rhRlxo/NtD/8S1PAYbmRJaH9rLTHKrwwn
# DATA d4z6+1b+1s4lOEUQCtsx/yru5jmIhqaHFgDPhUJVu19MWFHCX5koZKFOmlQn9G9d/s2tVjWaRjay3fz2WoVHAYtUZpnzZcul1gLW
# DATA egnHjVKN5xqDxpPrrUAqxbebb+d0Ck3Ds9jCZMjpQDodSKcD6XQgnQ6k04F0OpBOB9LpQDodSKcD6XQgnQ7kMEDnvlMri56ibDqG
# DATA +COhGS35eF+fdz8JVTyT5R73lFwkLuAJSQqm+jY2+u3VWJKxPxHtx1wiaq5qpSJXzk9GSGRBnqyO08tRe28Whf1Qn0bEGTnED3to
# DATA j7wOZHbyxp0Od6fDdz4dXjyi5Q6Ku4Pi23m3n5kD5Pejh9KFSuSfpkss+UdyyNIWvjFHHi3SVHSZsRzqxLMPVk894ygoj7zq7PQQ
# DATA qcjJzDQYhxekzzaslhJ65C5ON8cThEbtc96OOXsX5mzeUcKmiA+b78N4idt+RH+3cGaTU5yL/OEH8vF54Ms2dXBBksjXN5NEqtoU
# DATA gsjXcYpziGPdcEoZHyQ2y3iE3MlUcB4cp/Ohy0pTniUIPMfRUE4wx3NWgUjZNSEEhWS8YUh2NAYgoglLLAePuSRaEeVJuDMvWyVv
# DATA 7Fglb2lOUPLJukJeD8bgFWCuXs4udSa+YM5cyxIO04p6Q0SX6WnUFC+Q8LwOmnPkmvGHuiChv0hO5iOx6VVUjO4HF6yXH22uF+lR
# DATA ylIWA0YmmY1Mg4TmpN6U5rQexhkWBgV1KxYkQDOQif8A0bBJhVNRKAMhQco6IvR5hvH+eKnBzVO0kf+6o418EC+Yw+Ini6OsPjTb
# DATA 9EyzT8eTITaNQKaBBoEZplfoEKxmpGSMBgQ1yJn1qeLGo3iBE28V7yNMCJhbgZkSBNcdjYOfGqKOJ2SfzYbCC9bPB1u4Z/WgKjVE
# DATA 82tvpi9JDX2QxMewASozzW6OQiMdy5vkyGiCRR8sHPem3mKK4uoRBgTBLIgKWaYxmPdBFc2Ly0+x33y4Y79ho1bMLZZkLTMyTOIF
# DATA 2McXYKoYC3hI+Iws4v1QxRoM9MgCpuVIhlKGZTYRbyDmQuN1sT5ulsr2ZWFoyGC2m4S7SfjOk3A3437BZ9wbJ9PPNGUb72MxO1pE
# DATA lZV3tdx9lTp0sYX1/ksU12yr68hWSmtzqFwIxvytSH+2si9SDKYfY+eQvGw57eucqJPGd3+wsq1ST/JX2eWsx/gLlybn38c5ZS+I
# DATA T7DWCzOODcg8aQKv4wvZQ3x0mt3NM8pb9zzROe1IbOuZLVVivjngYDZQbQFq//mbf9Qwgl858oXKThCkNw/HY566KKEJYfT6HvBn
# DATA 6h0JygrmrBYxAAsbzVhGi0lPN1fgJaPlfDRRaJYBK88NjiL5WZAfk5Fh2gxSM4vzy+M9jyDpUtTIJaqtJMwI5wwboF6BFpmhTLri
# DATA JEhWOHXzDcqiRgY4smLVS0irZSXjUJtDbTujthV7c2snbu3kEohtIzi8TvJdFmgaKh59JnNHXfNCfI6D9+kTwm8DAjjn59lrLStL
# DATA J4IVGVsOctdyaxqy1E+X36bxl89+8xVvrz85T+heP2qGM3PBrDDIAZGiZHwtL3RvS8ZXK7XN6y9qQ4GdWbm0S27Nwya72RWT3+5V
# DATA ZldtvKDf39P8v/N4njOJvW+fl22TiMl2duWcaq5a+a5vzbaCr2bBTHal8iqXmHzIWzxMV0gtiShY2N1X5UywyrPanmwH1bJLMv5E
# DATA IlU1I9+tQOxtSeIJxZ8EW7GUVjYE2KzUP0zN/hJ0PgNu35NgqmFqZsnhk1E0DrNxIgJb7Rx7dRKmvDUrHdSbw4y8memB1QonIK5s
# DATA XJGtbwR1Cyagd1p5AyXVZ0YDzR2MIdUae6hUiwndj+3BWTrMJ90PpuAOnlEBIpxTDJIZL/Ry5BhS5AhXnoxCAfDZwIWSgWiaxzVe
# DATA 2CLQUfGUmB1KaIim08WMhh7FH5wnl77N9f6yoGdLhIvn6DyHsHW4fsMaXF+e/Vz0rqCc9c3pvyhpLohzQYvri1UFrn+m276CQJdI
# DATA a53+q5UOfWKBrT/QPVpk609nvzr9N6PSdfoF3fgVv+t3Z/+dFbpw0sE7/e3pl6f/SkYTjJ3g1nOB/xncW1s3IBWYxJB3nWCcYHsz
# DATA OIaVWlPQk9OQxOx9NDJOhfX7hHnDZelC026XlG7oETr7KOhhnJLZurBhs82A7LwXYoawTWzrY7rLZMhJbeWgfzYy3LTaVqFVrk9r
# DATA S9S+jf4Tb8m23mrd+ZOUmlvfmDewq5TYCkTYSosrqAVCKYyT1zqnua5cWuuDgEAnfqZcN6ularXKXoMqgIaoivcBORCDeljBgidd
# DATA o2CGtWC9838e9A6RSZGjTo0IBZorfEiOAGcLihpa55rbZpiS7zxPSzzr3AI43Szn3q/avWvNrIt79ZcjmHeDHv2qHfpO/nxnd34j
# DATA 3lysMVd0O0b3LPWh69DIyhWcJX5SpdluF5Mm3UGqFs0GWDTrAZkH2ElcooJGkPShThNREcYRtKSmA/3aYRCNEa/sB9AqYm2hfLHg
# DATA bQNT0RNycHqBOZqmMxQJIVLqIbuqZWUpM2dAKu+j/LNKE29FH5HNIbxCF/lMOZ825/jGFCt8PIddsELULJAAbDxgySyBBak5K04l
# DATA ur8k8PYQkbJoEKiT7KEAwzDFPsQoHWEdM0BUoy+6KyhXNMQGxP4onAQe73xnFa4Z+yInpeWktJyU1jVKaZ3rg3aa6uwIn29uFnCZ
# DATA ScAVzAGcdJaTznLSWU46y0lnOeksJ53lpLOcdJaTznLSWU46y0lnOeksJ53lpLOcdJaTznLSWU46y0lnOeksJ53lpLOcdJaTznLS
# DATA WU4665mRzvIbjWrz0tJZjWF72H6OpLNyq847CWdxxXJeulxxIs1UreXoKFq1Tr7C693u5hqv1ruNVSGnrs+SVCopS1yqXe10u711
# DATA 4lJ1SaQfJUxBpV7WsrSl6pxPPjDXyatJDbr1dmvd883mTs93e91Wb93zncYuz3fCXjuoFSth4jfqnu+3ymTYzS6btz+p15rlml/z
# DATA +FpZrpVrtXq51miX222v1qnZSfOG0YI8V2fQGXTX1SDLhRUsv931GvUaGTxe7VVH3WohOVN3K8l1LyGBxV1IS2BJb7QksOqtVq/t
# DATA X0YCqxp2w8CSwPIpoXYmgeUPqoNGJoHld1q1Vvf6JbBoJlSm33eatPs++cp83CrnacTj6RQ9PiBndJ80hlPgUxdYJ5Do0Mq6RLzF
# DATA +FEhZGL5gJW7gwLsN1C8o6B49oD22sV54Lo5n44SdjhKKKuDiBOuWWxr5QuRXwiQOaJnT3wUkMueMG5wzYpdUYZrbcRHG2o+wrBJ
# DATA tMsEj1V2EDe2pl/8/Zx6yr+oheJwXDG39WTz88ZPn/OaDVO4zbJexsB3kuPaZrybp/UFY15nk4vxuZNLzoLT+XI6X07ny+l8OZ0v
# DATA p/PldL6czpfT+XI6X07ny+l8vWQ6X7AFdUI+HBzaql9zLJlyRaB0d8TW40XSD2EgbFWH0ZBBpuqYd5tVAJ75CGIFbyVJjDy+qZAX
# DATA uhdBHhqjkyMZk81r7xTAtDUnYAhbwuSiJOpf2NbI7bAvmmMmEfpOQ8UnrzCuEXjuvZ0d/SccvUzXjAX7h48Zoz/KcoOtlsNoStWh
# DATA VM2YRlTxPhxbyb+BwYe6K0KqJZxjnARyhopbHW/tYY8yzS/5RVb+FKEuDTU4CfV+bPCpd4Iziwp90m+cQTJrrn2c2inrH+mX17bh
# DATA Dm5Dap+sXHeyku0/ymVGyKhMHjRJo3oTTgMiH4L6Dx8bMP/JKybxCvJGbzUXbtFYBRU2uka9PTsGeVtu1LXBZ4+K5VXFNca2tb9w
# DATA Odc13m7J0GQOr6eEGC9Lne0Jhu7PkzFN+f7mb+QrNgPS1/3vfEe+06NUp5+88hZLPLyy/2gD8lagm4bCdH6fEfueNKqjuHdsCpdi
# DATA U3AsCi82i8JF2e2fKruCCcBKiYSsz2Jynwcwt7vvaxpuLikfZF2A2jLaXJA39dn9jHlAcomHtj14n/stb/PCotDGp3LVIWDB6nvZ
# DATA U7eRU81DyEdjNxLcGyUmRYVAvXo7uf0zRzbxHByu5v9esXJCnhTjqnUTilwja1UTLsqS9XESKegWTVmrkbAbwIxhyTI8IMxclgIB
# DATA n4DIbLIQDoclx6lLhkBfjFEZDxsKvGQqjPYWpwc4DgJG9PFwzuJKSchhdFbgUoJbDPQ9XhhkvvFp+JBjvIpZ41wdoxfjnLxJwYE7
# DATA B+52AncFphzHmeU4sy6A6jZCx+vi0npHCJvIsNVcXgUR2MwzZZ+bZmy8CZJ7FVnQlauL/qreiaEZx/VtYE2XSBkuc7AsR7BOFTke
# DATA c0SbBRCwVsze7TsIMR1iTJNPB+qCQtTyrSR/OCyubvtxreSX6p+SU9Q52kApr4Jq9K53+BObbF6C2NxixtbsoRUFYJ8lG05ij7eS
# DATA bBEebgjwhu5h4c4VoeCNZPImhpWZzvPLI48pj9BLKYy0juJsYQjOZtJrSorC7L8Gx8F9GWIVmxkUVnQYFN1E1QPzvZ1M81xowpoV
# DATA QKTFDskpfixymCA9E4mk8VIFQk13B8OVEHDR0yc43cWukzmnrPBfxTPNBY9IGHnRny+UCtM4muAibzQCYRVI4ljtAtxdqc5KwRCy
# DATA qYgNk7OphbRWPnSKuaVe4TehQzXnM5ZzPu38i4FQMzfjIKqDqDtBVBuLOIDqAOpW4Pm0yV7fz3WSKRzdPJpkokz3ZZmUCVBLlgqg
# DATA lM57S9MggmARx3e4uuh3dJVBzL4avJzMFhocUb6w5Wy6NHyQOzK4cnZNbkQJiqwAhI4CCKizUr8Pmd8Sg8eaaJ06cbwGqcoeBRgY
# DATA f1LqQArJ6B8zcGWuMPUEJOdDTkflTvbcmGFps1aR2fjAoj/yOY8rrTvMkGg/tQIZsXMA3hEDo9wXbUOY6JE6lrz5LovHVmQczdct
# DATA KYdpdMRlf5M/bcGueW1w2UlgAxalZr4JNubaGLurpbNeQoBd18YFBdgfPd6swC4VKwrsmMSFWiNdBe2XWon9I2wZpZIni1S2e7EF
# DATA Tpk7VRHpYg4EZU69Ah1hE0aADRReb0FAVzGmRv2K92bEBKsLJtr1JlHKs0fZ64LtSqwiyptA5Br3Vl4ZFiUGSBDR6xKlz/bE0vYF
# DATA C7pgBf/n3/9hcw3nrFEqmildk1CIfxFXjfrR3Eje8y+Z+hJz3xKoFi7VeKZP3c/J2hLm8cXh1Xkk+PzekA+F09xg0ouOFtB9VKHf
# DATA kh7uRCpK1B8DAvtM4RsN+DeZsF9FjV7SVifpbrb6fjARUwCVdVZ1Yi2Y4oDBVvb5CqsteKrH4RySWLK7yTztsYwHRi8W+lhCWlbU
# DATA uqZgBkSHIPRH2aHRk5pCbVAwHeTpm99/u5DxidYZ555K8dkiXIS6/t7FDA6TNppAZ0zMJ0HEwRy+oI6bhxCAflM6JK9JiOGkmaFy
# DATA wqj6IY4WcH1SBU4RQuKE5vIUZHpDqCiSq0SjXYnpmaH9ghX5zhbbU05C6rC4QunNk+CY/OYJlUFX5ofqKMFIEWQHYpYJYZhwkCpQ
# DATA QKPcdM7CcUgLuETmJ9SRp2ZkUKPqhEaNlOeSESgerWXVTFxuHik695Dmv5qFG9jvqdbrR7vW60eswGctV+F8Y9a71XJYEh5hP7gc
# DATA EKGCpMplwNtk7PWG8jzlWEWGDMPhkGvYHgeCXsrk1TRD4/CO3KPMGaOpoL4Ig+1PZDdroULzIEH2LNogwVyR6iFcq3cX6okdB1vU
# DATA rj8aiPqjGPxZAeKl1JK6IV6KhTdbRo9aIrQV9P7p9Juzvz398vTfTv909mvo3p39DJJ49N9vTn979iuRxvvd6Rdnn59+hb+nfzr9
# DATA 6uzXq4p6djqslfczVuPDs9+c/RJPnX5NF1lvT6T36O8fPbrly7O/p+f+fPZzyOkhB70kPCkb6b2vz35Bf3+Nn1lx749OWu95iNaI
# DATA pdl68zLlfBChl05lWzAUG35oYjPCfA84RohhAKYfRgqyvoHfH+jtJEnYj2YKc6ULjEfc2ycxk/VvVdJ7Q/JldSAnpmdHaVA7N62j
# DATA t9om1yelJ6aTrSR+KKYklCfFmzESWWuO4cm1qGXzjuqZOnRBVSETRrxtEk4XTk9vhza7ckk9gfU8lvPQgyizxM16BCD06CZ4noex
# DATA j7Jhicw1PlGiPlrhnHnWRPqXDx2g0aLJBGd0ICZEjW3EiC9kf1tkgIud6mlJ7J1fCKex5/z8E/p5Lal3Kff+kizA3IhrvwbPvpNj
# DATA v4hfvxm3LiZZrAFLWu9pdp3rUNIrFlUvikhINWC6yYJHTG2XiPyv+MSSiGLJ4qyssQqTxXE4j2f8TJjygfaY4NJ8FA/SXWTyPkQd
# DATA yjJWMUdUvYgQ8MZdKv4kwgaTmFAZ9myJo8/Mhd4ZpIsEwmABE4xSJXM8v6TD9kmI/sMlWnLLCA+OKAEisMJKddoY0mAscl99BKu1
# DATA nplTw3NqeE4N7xrV8HbxHjvNVXYFuzeK2y8D268CtTtVPKeK51TxnCqeU8VzqnhOFc+p4jlVPKeK51TxnCqeU8VzqnhOFc+p4jlV
# DATA PKeK51TxnCqeU8VzqnhOFc+p4jlVPKeK51TxnCreM6OK12z5vXr7sqp4w2E3HDxHqnjFleedhPFyqm/1rqUaV6/Wjepbrd3O68YN
# DATA +52uqhvKYESe1SRRz5JoNKpZ2/iitieHp/xuLr12w+/X+ysN5Tdrnu/7I79dPa41Gp+VW163Vq7Vm17Xpz/Vcgdfyl1/TcutSvM1
# DATA fUqtWR01Wp+12167Vm6QHdQa56jOmcRWZOL89toK6FjKfZR5yzjrzawC6rn3fqvR91v16kqW662qV2vWPitTWRtkLeV2bdJsUN4/
# DATA K/tdfeXSBaj5lxC6416hhe6kg1lCd+1Gvd5o7CB0Nxi28kJ3waDbb2RCd+1Ws9tqGqG7Qbtf7VlCd+1avdZo34DQHbpUeTve8Ni9
# DATA WLcW9eG+F9IoEAUlSbiwmLciFVfnBbNsuSyftMItK0EqXUMrgchCvN9Oa10E/kJO1ePYW5WBk3pGLYGtLboJq65m0sDyvIScSluk
# DATA 69ZvFSgq2q3KrK2tGeP49OpXdZsa3A5WcF1QxEm7OWk3J+3mpN2ctJuTdnPSbk7azUm7OWk3J+3mpN1eMmk3W8xNis0Htu6IkNoA
# DATA p9xe2f+ufOMlR5blUpJn8TwYy/3oUbfeC+ajCs8k9/ji/i2qARxHpfeoINoMHDOLGd++l3vHbflGP6Y8iszjt7Edb69mp/KxHCaz
# DATA Eim+s5AMP7ty5EwriMkU0BzpcIeo3SHqdYeoC8d83HFqd5z6oseptxDfXtcxa+kFjIPB1y6rrOaY9VMk8rgJ1YWBOp6tLANfvb2j
# DATA fUVpq7vdlAMYGQG8eiobm9T3TLMgr8UwiZiArqlkGzj2L4tO2GLBa1GV2mbiW/GnoGI2bg3NgEPVUv/nZFc/b/JrLpgM11rrMtyx
# DATA Muzvnl92qlBp43xwNunKOZlUD2W8vep7TgdiJYc1K4cdO4P57G3Ue3hD9ajQkAY9v3IPbzDKYzfGAl6YnOgDye8MwbKJMYSP4afs
# DATA 6ND3UoIlsxLHNKmXjhH1Hy89MGnCyCLo5Qkokmi9qHOJ1fG5ceqGKsUBJUEJAuaMdIL9GKBHpaSPg7P+BFtymM6x7s5TKqZgmjAi
# DATA tkgAcBqcGRh5GXWAk2SerN0c2mQAgGwY/dJ4EuqB6F2avRxjhjRiAQzu333sDlYFQrazseZ8gYYX52CxE4l1SHY7knW49QXHrRcV
# DATA hX3q9EC8YG4tBK+CvnGOEpBVf1Im3Vb6Bz0+RgooslVD9amzCj0nDBzXIZu6woB01cqpa9ik1oun7saEWLA/VLWtpsAk0q8nKKty
# DATA 68zanjFI854ePRFapCJOpfVTGYuFmGcNljlKl8DDRonFROEzGBh9SEMFlJCYWFIeoCjp5Lf5BgNKihTcnOcPmexVshxSFescv2Mm
# DATA ahHPASmrwmc0j5ISM7NzbjQrew6hacZ7Wz6AASmSIhSAIxhbsv0BFua25/o+RFdUrnmbUjjQGX9LU1wNaHaL3Pz/7L1rkxvHme/p
# DATA 1/oUZTsc7LYAEAWgcBHV1KGo64wuPCRt7VlLqygAhUaJAApCAd1sy4qQrTNnZmIc64jdidiIE2d3YmM3Yt/sC41tHcuypXmxX6D7
# DATA K8wn2ef/PJlZWbg10Dc2yZRNEihUZeU9n3wy8/+jJHDuFXjKV/COsFlWVJ3QY0yT/QgqViXPMqoTVhYdegwqUNSXVdHVL1yM8XMk
# DATA YGP3Sc7SdJbmMkszN045j6nzmJ5moD55YUqJQaqUFSdJMmSVOm4QmTzlYCBNZalIYknV84I4KwoyGEF3Ds0I69NMBWPPiierd6pd
# DATA 8TLidhSwN9hKUOqO0ibVciOHiZ5vzNhNuIDDATYwiEC2g4JtAgUTi8s2rVbdafzcTHfRX1bfr1U6OVfV59V3axnPvPlx/TFiWf5t
# DATA yXHxX/Lrq1EuujAE5fL+KKLOZMyuxSKOLGrLEOsbfuDt2ysZlVqZLig34geRIpDRFARb5QZHBbLbsfe3TfWih69TjJcIGXtIUqx5
# DATA yKmOlHsIGFuHYdoXLVVtodOlwSC9CA7OleTfw8OE869L49Q4n3vVcj73ak0r9x7wQg2SzX2tyiQolgLoPGU5SpHGlLvELzyIgC/C
# DATA Zl1PHcIVodILyK1cG9w+w4LVGWY1aMmzN6lPpdi9MeGp7FgmMFm+VeZqXbURWPk2hSnFy2RsOMWj2RRDDkRLB/mJFY8YDOuhmkez
# DATA K0XBM5OwA+xoHFyDvKtvkXd3UQUmIiuRrQ/msm+u2lUr5bnsK/BUmk3UfSmKlOapopQKYp+0RuxH707CQ2zl1UsDrDebLQ2cJ8/s
# DATA PnzLLHt3dX5lo4FC+CWPQm1d60x6gzkVwo0Auk/ohQdkcxgznSzcR9TwBgrt1GXV4WHSZZKf18c6sHdfhIKZaYUrZvnErMqkNNBT
# DATA rrMmL1r0RWSbPZhtXdMqqzMuGxgl44xjIG+g6Tx8gKvK6zLy/CbVsK7Oq9Cr1nnPEFVUbAtkFwJNl5QjRmw3xshzXUu8/Vms+F7M
# DATA jVXeGzYbecv5dUV4PSsOiQzj1YunkJi1OV7/9/E3J785/u74azC2vvGO/3j8++Nvjv/78deM3vp6Edj1v9NP/3r8PRhbJ/+AWzxB
# DATA ch3/2/Ff6KdvT3598k8FhENhUljf0W9/9k7+Hj8V6Y5v6Pff8Ju+Of6O3vz1yReMBwOySxHAfkNf/0wB0k+O2fU0uFQyqB+6zKHN
# DATA A5I+JI3hA6UmqXGBk1lnyur30qFQhkVTgS8eYPoXD8UFKe0WLtQeTp+DAwCFEn4KHEbeiMrbPTtKIz8JB2sxXq9jZbwbHpmYOo6X
# DATA 7WtRHcRVg7yWlMrlkbxULcyWjB6oajmIKZ6To/n7pTbqm9/OVdKLhHnBZahiIlr4sjM/0vFyQK/Niu7CmV4Pogx0kLEgJoCk6i7L
# DATA UDm45LwUvQ32AomMMEMVzClieH6O8LXkvRV39eyYejeZXotzSqV0gex1emVcbc8strInhfY6PRUO7eXMgYs3BzTt62xWwHOx2nJV
# DATA FsBlGAAbjf9bDv9XM/pLxVzIBQv6dc0a1WVwwBaSD6gp1oZS5ryvT1mBayBUrzgJ8+l8e6q2RvAWCBYJicOJeZMOilMuC04oTuU6
# DATA 2IgM9pB9vfAHYQNOCtdbNAkHBWXJ0YAWd2covqjLxQhjbUI1hNeQuxnmiSOsTQGzYwTmAQUqLg84p6iNwzUTj4qUxQxi98i6mMaj
# DATA SDuqePkMoWMZGmZLQWwWerHYIQYE5ShhjhLmKGGXRwnbcMjZaA60qel8tdOAs8wCLmIS4EhhjhTmSGGOFOZIYY4U5khhjhTmSGGO
# DATA FOZIYY4U5khhjhTmSGGOFOZIYY4U5khhjhTmSGGOFOZIYY4U5khhjhTmSGGOFHZtSGG1drXLP5+JFNboBb32U0QKW1h63ggVZueL
# DATA H3hVv9kP6q052lSdesdmtIw2VW1KDnEZSRnUWJFSSFm+n1PqmS+7im8XXj2X/+adudCDln+JobfqWeC1Vi5wSVUWuF+t2xCwXOCt
# DATA XrPd7s0HXg9aFx56DvRWExabQMr8egZ6C5q5AKIgDJvVhWZBj3u+3zyoBYNK0/MbpxDIVteJxhkAZNzYNIBM2m0OQBaErfoGALLc
# DATA FQDIgm6nV84AZPVOEDXLBkDW6XUq3cgCkAW1Tqt16QAy3UDXwqdKfqApZLn7zeioFwiCTWhj+SA0byzrx3VOLTgyrUfbWJRZ8sym
# DATA ywKlurJAKrbjoVJasibss0GUe3POoyCWAZ7j+YvxJvkB2QkwqZZ4JCvGIymZMr/MsmShL1h4QeWWnmtR7+1ndslc9Jtszy3jorVa
# DATA rTwNDavMqylluXIrzJXFGmsnf+Oc78G4Dx2GzGHIHIbMYcgchsxhyByGzGHIHIbMYcgchsxhyJ4zDBnqAoXSHUSFiJeJunvlAjvd
# DATA +dOYzO4o3fvFRwU4VA+iPbZgC+ho7+GnPVTJW6ZC8+kyWEeTnd3P4t6OPLT7mQ6aWihMkHDUiUojslB3i+pVt+zgb7Gqsz64sSPR
# DATA 272FruDDGw+zY2xdwYl9bs1xsI9Qv19KEcc+1rwX6aenKKms5EET48mO6q2gTyzppwSMui/ujdXu/fSnMOxuUfoQ+Mv02+5n/PTe
# DATA +BafyaA40Y8/5GsUj6WpySXYZP0tk+G3pNZhQs+NPqthlOdvKH1nynuFhNMnf4zys/cQh6Ty5y8nFH0meFB+xIlkn9jytz5f/Tom
# DATA vXWieLCzQ0ktIs27N9m0BeRNZQnFhJJs6gU1JE59id24u59lFca6LHG376OMs7l4WQ1SsUSuSg6psWD3syzDUHQozpiyMX5ZkfNY
# DATA 0g3pjF98Ud9cGs/INPlMxfwluROn7Oi+AkeEJtYf4NTdv3/xz+pMI7B58Yv+LnUxFImF4Iv+7pqwcTzSDvs+jkvy8sdi6J9ndeFz
# DATA VUd4Mqnb5GJVVg/cytX+W1LP9jCD1VXPuqFQCcr5FjWZjURKWAh9XB24ldGFV9YZuFmbV09NcIb0tKe4fO3uwqr5WQ7M9TPrmsR9
# DATA qKxm7UElClHRSTJzwCXR4jMo8YDmQ6ZP1TXQPCZjxW4u0hTsYTyi6eKyQLGSRg9Fc5nkmDFOZ+KMOhNOX+LZ15fYliRzHXQneGUl
# DATA 569fj5N5F4fgQeSA+Ko+OB3u41XTZJhMaGa2lilzHUUrnp4j3JdBmlnU2Lho1MwyEZMzsma83BKRVGleYbvtl7U0sGA2jZwYvUzd
# DATA AgFPqSeZyIct9P6IrLKCuJ5Eyx6RN5a3rOYlY8wiAdcT1kN/Npmy1Fes3jumkX8k+gmJkvowIvZrhD5OUx59ho7o5xqOM6GcCbWh
# DATA CTXXvzrRLifaZQ2/K42v6yDm9eosBlMrL1tlpLzeFF0ouylh5BlHCRraYT/JjVCCENADWMm7AxEbFB1r6oQyF1bwsegRNcdwEPeg
# DATA eAPRbTgfREJqFEVdjRnblp9iIqqAD0pOG9LqhSVKWg6esgk8ZZhI0bHevfq8DogyYTeaSODL59V3Y7ePcLPv8qfVd2pzR/GF+PPT
# DATA gE6xc29LlfwmDMfVOvlZWeRYFuzV0+L4PCvKRjaMX5Nktt/PGsMnDHtnCQ+NS5qNyHhkLapswzTa80ESs7ZVh81DT5+gh9U4Y7G5
# DATA Mcv3wtikOOxH04ugDJwj/4Lt8u+1KH3ksbPdQgtAG1fBnUx6WTJOXOEp8wxt0+EwHDyivNLygRwebpsNgOlmVKMXjbgMWLwNpyC8
# DATA 7myixXVpkLoYpkXWDLeFM1TW51vWqiXfXqUxXvb9MVNnFpvap2wrqnNRtFLIEKtHI7AsJC9Zmk4WE1JF74rSacn7WwZiRJ3+KP50
# DATA FhkFRaqkNKEDK2Hax7SjH3JNRL5OVcW9gNzMuqlt8/KUOqh7PcnJD6jusAqilmo2GFKTSZRGrkJsoSrUqEHCk4XbeQQpyDlTVuVe
# DATA yLKLCvk3iNQkk7NdacgZUe9efhh+Ui24vl0LfjUcsB2hpgqRzaKBccAZks7GmIBRAsNJ+0jNDTqisyg7nUser9Qgd1mOfKLYbpRr
# DATA vSiCiCKmWmRRROk46sRMhBX1y8kR6xmaSfgoOryIHLTHvm0rYHl9FmZDqYKtoHJNzEVNwaVp15C7NnT2itRjpmGdEFQeyqhDMrBh
# DATA qmMHhdcnixD1C1nGKqAsfEiVGjqQB9gqpvbYXFuoyjPk2siCcH4N59fY0K+Rr2nOreHcGmdcE1rpArk0jXJVZXP0V5jiVM2Nd+OJ
# DATA szLWeTeYybiSY88bvXmZA7u/1clFfc1MenlXgz1ymit61su5lJ2PxM4Q+pb0emIahF2xC3IOCd7VQj+zjWR6nR21PWVX+UV0Cx/x
# DATA hn68QiKlnjY9o/5u5vlVOb6JYWBCxj0ZL3zmDheH4WO5oyzn5KIxH81b7TvhTTKcEqtMN46qetpEVX83Ua2cGlW/uXFUZdsPIsuf
# DATA Toubvj2Lnbli4ldbFj3fil5lTezUqqDxZ8m5AJ7+gbd3k/cpDsnElhvZ/JgMb78s0gpZFuJYiF0Hs0u5OjemwX0qx3FvShBZRTa+
# DATA Gat9mEsrHDhiEtFksGuZ2jmF//9EtmlHT1BpYt7DKGlAOjJlOAxpeAdsZ0yPkoGGGZiiAmWzWA2kVHRCNdkSSqrZ+2shLTEkJ4Mi
# DATA wyx5xxa9pQseZiI0UXhRCl43/uUvYwwp7F4ZzVII8qdHZPsmwzTzotox60eD8SkLx3Olmi0e237VbBlY8l/2bNHj9/AhK/EzBSZb
# DATA uaRRRlOr+ogNyyX2fFjlFutwNiGbmEw6m3b43xhe+DVog3kG4clv8fci7fC/Hn/FPMK/HH9//Afv5D+ffHn83fG3J/+FnvyePilu
# DATA ITMOQSyUwDlkj4GIXwGjePIF3fD7k3+kh77Fbd8f/5HC0U/+4fh74BK/YQwiBemYh0/DDMNUr2xiwRUexBPkKD1TUP5K7nA0EoOF
# DATA kwzdWSJMFtE9KkWhEcCwMgQP6km10TOOow7NxtfBDe/rbQw0ADBazaENrcmELrCrhhsulMrloQ1VHdG3gbOhiTv8y8L92L5idbgP
# DATA kp7a03LhaEOOQA5sGKdc2R3WcLNiu3Cs4euPxwP0MqF2hgyT7mwQgryeTFmzp+R9gL6f+65snxcvfmFjPD1r9j9RHGZD7ilT2QYF
# DATA F0oyDfVaVjgSdMwC0PD0KrjaaplvWU8KZ3h6GhzO0I305xjpNbfwLAP88+EpvLLB/eLH9o2G9i1H9qsZ2KVazuWBxSx8Ui3nMuCE
# DATA c6nECgBIQIrzF3esxOpzjvMJCsWlqaByoK3pTdQpioc3X8u2Yi3RDStpxF7R+XzbkEhovKxZ7NJp0uEVRx6PNSqO+XFcS7o01x6l
# DATA JvrRbJJ44ZDxbzzkR2Q2xJ0YS+M5myBnAUSPcbAYgXcjeKPUjmq1VkjWAxXnu1GYIkJs23WmcMWIkcheHaHUydq6Kur27Ejql6MV
# DATA OlqhoxVeFq1ww6Fmo6nNppbxVdr4ZzHxL8LCd6xCxyp0rELHKnSsQscqdKxCxyp0rELHKnSsQscqdKxCxyp0rELHKnSsQscqdKxC
# DATA xyp0rELHKnSsQscqdKxCxyp0rELHKrw2rMLAr9WCzhlZhVG350eNp4hVOLfwvDWpMPC9ql8+KLZan/qNYrXhNQL6u18NKp/WWl7F
# DATA q1e8auOg1crlUsdvVzu9eYwdhVVfirGrLZAN5aSfAPxaeYBfUPXnCH61ZlbWcmwtI/hFzSjsLIITLT5gM8gFX6m28sG3qitDN8nM
# DATA hV4rB2tCD84Uul0iTd+r1RoHtdaQutZirXVQa22c0/4ijLDhe4Hf6NeDYC6UTtBptztLUZTbYwel3WjsoDRBCztY7wbNRvdU7GDY
# DATA a/fqOexgl/7uVizsYLceNAKDHWx3OrV2zcIOVoJas3rp2EGzTQ3C//sbzdfXcPvEvvUW7CJtjs+9zQyUaur1ZkTdTRwWJH5LAYaB
# DATA WomrLND6sLC48II5t7ttNOoCyc+7ydzzfNgBXl3+2GGydbpxDgXadEKmiJGbD+p2OG+oWNjAfGTtzQV6RFfLXuVl3l5ZTMknrQLf
# DATA J/+l/tgz7vXEwblsLcznyRqzZW2S2Z5wwEEHHHTAQQccdMBBBxx0wEEHHHTAQQccdMBBBxx8zoCDNt9Nki1eDCGl8VFxRH/3p83y
# DATA i5VygWaW6qdDLsJdmbJpzNfrckiGD7qhkb3Iv4JL1xki4Mj7//43r1XGt24UjUsf0n8j0NYo3Nt75Vc+vPEBa6nzOTpeqEEg9KME
# DATA UeIpD0VYwjKHbxAXr32Ee5mOF7ZThLhrnsInftfb9lE2SZ0XpVP4kaOXvH//zf+LyCykfadaKb8oV1ncE10DgtQoM4cQc2e7Tzvb
# DATA 7c50P+tnurclhV2Hs95zLrb1mLB30DTMEyXvXVR7W9tlKRzsiZ4Of3qORl4GBWz+MPtFM8AWJQHOSgDL+2v1Wf13mNolFUFe04uM
# DATA rs1rcD2GXjehH9JDPqN9D05IVC2WAuqH8aTkPYin7H7Sgu9SAUW4fDaW48mqcHPH98NMymgM0cakx2eRM9GcOYWbhXJ+FMFUDo3c
# DATA Dmyiq1e6eUKnYK0W5IwhZwzNG0MLPaoTvXGiN6eZUddDDOee1FcmWnQTg7/4JGkbRZz7RruBmmG8P1LkL6WhpvCRExoWOhC36OFm
# DATA UZJIQ+BX4R7VeBzekM/yHaJDAzfkwNZuWaKZsjH46yFUZ+Afy5RsbB4M+y5EtcPhvjbDfVFSoE+ikj7lVrMa9sVuR5GF5o+r7+Xt
# DATA udyzPORPTwO8y8qLLbkrD9bwk3SuCnHlLloFla7YVgJceXiYiFhTMoNgTAg5FoGsDNFStEQianjIXiiRZRLzkMa1A3iRfwl5lskw
# DATA r14kKkVk+yXZeBdCEIZqRyga9T02lPWZU2k0anawXNh5UQDaLLyJTZIl0OSYlnLA2IAFZc4YesAShD4f/+rMJXd/45K7LwfMxUrX
# DATA RfcObBF0hCGzAag49pX6d8qkr2jM6jiKJZRHh6H4WNJH1L6pCGSSekfzGeExVPuiuDcdRFMFFpiouKTjZHr+Isul7OrKLOtNtiyz
# DATA 99fRylS/JGX2PgSIkI/thCJkA6JYmkivo2hBs31hZFHuUieOi0mPrBHD0+pFh6I5pQe3qUjC405Z3OGSPmT6GzNXTKPj0m/P0qPz
# DATA l1Y+TU9Bcb23cXG9FwLczosZ1NdnPKq0L1r6pjFQr7cPf/ij6Eis/XYIBS2vnwylYWFyMOLQWKNu5FFBTUALAyoHvCp2wPfix4KP
# DATA Y2hCVpjzwm/nL7R8yq6s0LJReMsye7i6zPR4rnpFUQ7Etay8xB+BffgYBqgJpcIKHIgjhuWRO2qcYG+cd4fLt8f4LuqEIEKGcU8s
# DATA Txyb8sYzPjzH4gkjoF0uoN/L4n79S6SyaYm8FynlOgwfU/WTIlzK+aBIDzDSnMTaEKG+xOPjXWgBRyJIKGBA1Wq4f+OZNQKA2c1D
# DATA WZxqIwWlK/p3F9BmFhNypmK6WsLcuTAmz4OfzQrCOdqco23e0WZXKedjcz62My42rvTJXZLgtEzJZaaHERCVGzamcbE9QajBJZHn
# DATA cp4svfcE9j5vssbyU5P3zfBMWP1+CugsC8V0V9aljBp3GuqsviGH7VB7ywy4i+cFatfeTmd4KuBOAsgAd+q7Bbhbio3z5bIGx5U3
# DATA htzJbh64C/FBGGNCQYZKMefVnANRPZB5D3UICz67RpmxX9jW7h1iIZP3FzXKq718vs+PPIweoyfqWk/RL2seq/Fjb9HdR/YztfIa
# DATA N+FKRJ02TbGbliy16dMLqbNdd4d9CsX7hCzPUXRUsiWfla6zdAJwCB0mns8tLZwoWJzesDamaZIy3bHqTJ0FxQnTKx64KWjjjheH
# DATA Bvct4rFX7n6trs0vVtvOPAZcUoFVK2Wud1YLpz5qpuGXak9uJ19ToTetZNgpFK3CXiAL/7F0fSOK40CmiqyaPZ5NAHqXhe0kZf1U
# DATA SyB7A4jcM2I8Zwg56kWiziTsTS2E3Lv6WvHk746/P/n1yW8AkTv+wyI67l+W4t/oy9f01JcnX5z8Gpc9+udruvh7/vsrgOPoyrfH
# DATA X538vUHCfXP8tVJIh8LXGNqpNGQ7TNy1N/XZMg89U2e8vwkPQu/1bixnsUT0Xu0r4dlvbxJHoy51IPztMJkMusb6h+d7NhbfKVwJ
# DATA 4jobHDFdN4FLWyii7DTIFihUz4OnosfU0LprEXKvQkCDtSY8/lt4Eo4jl80ITKdw1Ry55UVzeTC5PkWHyQUZnJrrq75+GkzubiiS
# DATA 4JcBlOPNV2Q70r80JojrCqM5GowDym1WdBcOlJM8C9nMGaFzk3mVmU5pw0ZNpobSQZHloisKL/DR8IZ+l63t/VlIjWIaUd/2Wpw+
# DATA KsD6oafv3vuZl44jRcrA8XdKm1KFmbENBNfidAPa3PI6utrEWdoGrwt2bnliHHrOWQ+XZD1oLN2ZjYbnwoV4dQbDJdkLG5kLW1oL
# DATA V2csSCVdlhnGULieDe0yKHZWNgA0h0XibjQGh4pMGTNQmxzi2fyKbOkkw+EM3TUW8N7GDKLDDguWFEkpXzqRPeJPInZQiPcPGZaq
# DATA zfY00lOR8fVePOFTtGm6MeEOIK1U+WY1TIwy5IAswon4OdSvPZorx3zAgXcEvZt8QiOax8nrUAYmvWnJu6/jLQcUFCxs3gm8YLfI
# DATA WQGNIDOaFkwyQ35AFwfSwX3K5Lgj3mNO+0jcNbyXMxoxRwcn5NG6ACJTVYJy1THvHPPOMe8ukXm34eh1poNd68zyK59pXIRH9azz
# DATA DAfAcwA8B8BzADwHwHMAPAfAcwA8B8BzADwHwHMAPAfAcwA8B8BzADwHwHMAPAfAcwA8B8BzADwHwHMAPAfAcwA8B8BzALxrA8Cr
# DATA +NVutXJ2AF71qQLgLVuB3oiCZ/HiKhmOTk6jZfnemFMoDZq57KoFrUYQzZHVKhUqgNoaspr16taZX92stCv16tlfXamf+dXVZqNd
# DATA 65791dXqmV9dr7SqtcbZX10rP7GyrjWeWFkHtSdW1nX/iZV1rl23mleZ4bl2vd2rz5vhuXa93avPm+G5dr3dq8/duMpPrKxz7fpq
# DATA yzrXrq+2rHPt+mrL2m7XlaB+lRlut+stX33eDLfb9ZavPm+G2+16y1efu3GVn1hZ2+36isvabtdXXNZ2u77isrbbddWvXamp0Drz
# DATA q8+b4Xa73vLV581wu11v+epzN67yEytru11fcVnb7fqKy9pu11dS1rbroVL2qo1KP6iXDxrBW/Q173RotOtBrbP0sVqtwY9V64uP
# DATA 1eDoaGxjjqkJiAWX9+u5IP1mtVpZjElQDrxKEPQr5WE18Mr9SnkuN9pBFLQbS5HszTPR1KsZTV38ORZNvVkOo6Cep6n7rapfCXI0
# DATA 9Tm+Omjq7ajV6WU09aBSr9fahqYettq9sJzR1Gt+0KmUL52mzs7gYps36RtPpyy2ayx65m1tisPafmYeiG6W4pYtu+mNGg3eoInt
# DATA mcxEX9ztWIefVV7DB8E225ZRt7ZlrAS6W6GuZ61LcSmnZWCWXXSN4GMJ/bCbHL7Uoh/xp+ypUvy8RK8awgW2Ygm2shDc+jzMAvTU
# DATA VlO9f02Wrcyv4yW7D9Rar65hZhlA7QXNPN2FuRMF+eXt8mrYul1Sa9zhy+oaO7nZr+6g6g6q7qDqDqruoOoOqu6g6g6q7qDqDqru
# DATA oOoOqv6cQdUzi1FpN+zsGvuOUu3dF+2PTPjjlhCruMtmW3lwxLhyERUpDpNutCfoCroo22zRqLNrIjJRhA2yVwmCesBXMcsT2bR0
# DATA T7PReWqsEOfqNzRKDUhHxOCCmEKYba8pgcdDBRvJfqnLC5JpFyFzYeILqjm3jVJKQ3W0Uy7Ua7swjnBQZefmLz5U/7209+Mf4t8J
# DATA B/PRzf0ClavFaeey9Rbh9FAV2PvsIBzFg0H4UqUwHsxo2p++VC1AMu6l4PNfcFR4Gmvi8pHG0z+Y7e9HqYyLLEDm3b/z7ksGG9+J
# DATA 4sEO3vDifPb8tOQ3mSb/ZvyqQOtfZfmfTId3LhQJQARwaJKPIDQ/fhwLVN4vVXSQ6JwVSwSjggheQFNPhA75harOQBNvCnm+KZnL
# DATA ugaJkhAkWxSQnjMh05Clq6+sM6c4g+PeCkv2MzPRgETanDwtPZ1V8t1bGFnguJrTyIHYh0oAlFxsyRuOsQwEPyrkBTqcTp3TqdtG
# DATA p25OzMUp1jnFuiWaP6tZFtdFyc4bT9BOWUMrHycjZXcnL+m2P4M0LoSZVmm3KbDFCLzZuBOroDG/YzVWLVbFNNp5Sbo8WmtBjs7c
# DATA 16/cvoehiboWHXHxhmu5qZ/LuK0U0zLyFWzghAn1wAACdYNlnCKr6E9ZoF6CS6Hl68mYr6e6tyAWC60ppTYHxJZnPck4TyhbUZwj
# DATA aONTUmIY15pDyEf+kh5HJ3oMiJrIeqGnMg/TSLVKqY/T/Zqyi1huL1O6VUOjTv8DY0h52pCCYh3wPqJUTPNhoZ6oHIpZx6Lk/Rwj
# DATA 58Ijnf4MusVaf0yZKyWPJw25gVbwwAJAFU9tIUcVziwKMi6h0Cc9N/pYxqzEiDCDiulV5ixBui5H7qguXnJE9ercWExuTJOxYhtw
# DATA XUkmrCYH9bN0NsYIjS3H0HOmutaJulb/Pw0fCVwBViHbM5h8jY9UoerBJTwMjzKLSgYgiT181d7DiB2ZOm4Mdg0tU4xBxPaQw3Ur
# DATA nq5LNr8fb/skoUxrYzAMuc7RvEEn/B14UDzLtteqgEyDyusFCg2VRbsoSljYGnPJsZRc2KUuPDZkGyUopxMgMnQa/qQnGJmgnGbd
# DATA MKAzzFqZMdWYaqdNOZUN1OcMkiP2+s5D1kQZ7NkXOMtGHWegOgN1GwPVmaPPjzm60sy85sLK9gL/IsJskLNTpcXQ39M+D0iwVZSF
# DATA mj3Cej0KhXVd5ZefLjXR04AO1lYOwc3xFpnbL1MHPd9S9XG03CavZnluk5c6ahYO+Nuy9rJ4TExafyeBW0reeDTq6Ogo9aXb7y+c
# DATA MmMPPtk8K4S8rWf5C6drDgKmN9JorexXlc3Y18rTnD/aGGODbbl4s7LKtDww8zpmY8uWNAxOGuxhj+rpgsF85Q3MvDlqOfjm8BXz
# DATA deHVWYyav6i3LZVigdh1KuFjpF5coIhMIjJdwjZZ3QrwMdfecfpVmoImAPertx8MBfhNuWloyNzcWMs3VETkg/yshWXAQX0fR8l4
# DATA QC30A173QF5k8w9WM1PERZFJzumE5w3HaYiKq0FvxlqcR0pzlFXp6eiqyZ8x9jF70OWpmGkyw8BOCJlxMpYEsxTVVanSXhOxexMy
# DATA IjvT9RG7y+sNXgqL/0hHT12UmTRb4F6IqsR5hJw8nLBqdnI4oikb/RQPIYeuK+vS2NyVyd5ibJ5DkWLHTXZW/Fmt+Pkq5/zMzs98
# DATA bgN+5XTh8vzMhic+z+MwWLVrifm6Cv6yXvmlH15/PJZ9O7wKTqZMlMxS7Ws9hWecBWP6PeuSAfg2TwMw+xsDjY3R/wF3g4hYHmCs
# DATA b8gYy2aaMM8VVqvs+E057lcziNU6vEzz+OPqe1HqbLax334No3gxZbyWblKHb4yYUIb5zpvxq6cipq1g8nmgL5p41k4rlmALzjSv
# DATA +ivoH0VVLmBPCLVXyoT1kTaPW9hpfSXjTZ8W3eqmseWNHFkHNqSOgfqOuThid46NGp9285xx+W5id8dLyWLSyzR2VDdgUr+uUcnc
# DATA QUwiXrPQnumnF1Bt1gqkAx6EsxHNh7AgkE7zjGqT/i7gNGx28RqBRRlCzz4BmRkIaellSt4dXD6Iyd6xF8nYEooed9RqhifrEeqo
# DATA Q09RM7HBIxSAzVGKDWs86+AZmxhRvFahDKVJGCt6E1jS4Vh66rnyzBwoqnfMNpHkMtZyjxgkzyIXOSt2yaM5HNMSDhOvsM2DmJhp
# DATA 1U0iwUepmZ8HTtQhKhllBiNDO1OF9zGj0Omc7Gdt1mQBs2dp3IGXJ04sZPbxfzv58vhPJ/8EqvXxX05+e/zd8Vcnv/PAzqYf/nj8
# DATA zcnvFunZ/3z8/fFf6b5/OP7u5Hd09/Gf6OF/o3t/ffLbgkefvqcn/3D8/clvQNFG0ELS/jX9/c3xN8zR/oIe+Ve6BSTtP3t0F3jd
# DATA v6Vgv6Fgv8LTx7+naP2Zn6Qgfk9/fwcs98kXjq59/SeE1Iklw6gIspwgsjR3ivuqDjVTgPAGvAzMq+X31AgRapu2IEgwdk6RGTce
# DATA RIoXpmhX1PtNNNSe2WCZ0bqWon0fD1EfFDl0dm6+l3UPVw3Ptkrk8ojZqlal1kyPL3DFTOfvbkdh1l2/Sl+4MrYjGusvEpVN4TK7
# DATA OtYjmdpasTCpe05Z2RsU2oWTsu/2E+jUh4CY05g60vYrZTC7nRRRknsTKreFPeDi8yWLhTqpg2hwC3Ht8zYpsu9S20sVptIb6s0p
# DATA 29S/1RZM1pqeFPv61Mg77LUb1s85rGu89Xaj+fPhub3CkfwiB/KNxvGthvErGcWlJpqkZ7t9n2hTuQxAtUmjbA9dlTzuvJXHh8u5
# DATA IDspKQ37LJURTvuShh42QvZlyVZWn2l6HgqZdtI/mvaHWYFZeyFDnRsKWYyheBMi9XuJZ6Ir4F3NXObYjBJPWs1yOG/Ju8M/skB3
# DATA KmRiVnSWJSzVqyKgdJqMydrqKwruNGwjw+SAnVgPWaoMIJvyqxOnok+hs7QDZ4TjSzu+tONLXyJfeqMhZaP5yoaG79XY7mcx3S/A
# DATA cncgaQeSdiBpB5J2IGkHknYgaQeSdiBpB5J2IGkHknYgaQeSdiBpB5J2IGkHknYgaQeSdiBpB5J2IGkHknYgaQeSdiBpB5K+NiDp
# DATA WqUaBsEZQdK9aq/cC54ikLRZcd6IHm3nB1ysQdCvlysH1Wr5Lfr+y/l8jILWErxV0/ObtX5Qqx80gbdq5h/r+N1G159/bOjXAq9C
# DATA j1bLRb/hVar0was2i7WaV6X/02+NYtOrVT3As/xitcnXKrg98Kotr+rjblwuey2v1ixWfPutvBMyz7aqdoOwXl7GtlpSNwLEp3Hg
# DATA V+YBbe162293loVSW4Dx2ZS0ah4ZLOFaAK96Vn2reZJ5FAaN9kIMK5X6+WNY8atZDIPqBcew1bqAGDbrWQwb9YuNYbVROX8Mq9wk
# DATA LqmUa9RIzh3DWrVyeaUc+M3zxzAoB5dXykHLv4AYNpoXXMrbgPRkENIgPRnPLJBeqxb41VYepDePzeMr4TxIr9dtRUEG0quHQdRo
# DATA GpBep9Hu0hzdgPRaZB1Xm5cO0uPtn8V11n2pOsen+9x6aJFFl3MJ+c38rEdnAttYcNlS3mPT406x0o32d3MhzxH63oxoXI/DgsR9
# DATA 3vldZde3LHkznG9+/V6FzJO1TdfUStp8Z39u1Uo6gvH0xqOc5W4cCzhioH3h2BhW3HIJqLbMAc1+OCs85QVbxPOp2pQvDRSG5ZVo
# DATA YHll+XaohVeUEGuyWa1ZPpmoujHYJUxWcdBprYbuZSVcsMtkzSxisbap5FrVSDm71xcOTwVQ61dOo7KC2m4+6iCADgLoIIAOAugg
# DATA gA4C6CCADgLoIIAOAugggA4C+JxBAFEX1ERxj63TQohDnwVI+E4KLMNWviX5wafD9qS2xN3/aQ8/FlFbbnEgIh6xp4Y39ZXi9oty
# DATA oVKoFerUR8a9+R5S3ba7qx83d9/i15mKuDMqxOC/jXS3t6eesHq93VujtbkEgJwesbL4qffIKPl47/Zj/QbpyeiKsnMfq+6M/gO9
# DATA zp5jjHF0bGf3s1xO3uJDwNpW5AzdnUvVaO82JYiPX8IY5Xk7mh+fg0MSSnLyU2H+KGjulRQEb5fNufw09MMb6rwfOoqsVu7RqMsS
# DATA snLKmOqjMPDuy6FjJGFMHSxj7kzCpmzxArn3Q/X2XbH8l5fNKSmZJvv7g1xKCjG1c9QiSRIH+gt8/8gUgQIqJntcK7Xtn3ag84jk
# DATA 7hb2cz+9SZMIqtgJDVkRZcyocySFxq+ht5Vf8Zvll6rV8q390j7dC2Px57jhDhv1Ozi1UFAByjZ0XN7Vd0ePx8kIgm3h4H44HD9M
# DATA 8s+W/cVnXyyV64gQJWRERbSzj8D0F7kbSnrxiFc2cSd7oHbkUzLeWRZig4pJCvCeZCYLJgLuuIMPL/rMbEx6XpOLlBOvf/lJ8xbX
# DATA xT1rIoOSLlTLWIETACTcKAnXtc/VnISV8TWCUVeHz7K6f0tVjc91G+Ap8BTbjbgI79zdO4xHNLEq8alyrpePp7/6lbp4GLUfxVP7
# DATA J+kt7u5O+zROe69PJly75Ui6NU4jfZxFUg9+9SvMB+/cpQiFh2FMsz/OPvTTQ4yTSyrzlq0oGVuNSPpHaSi3PufZvp0nUkYS57x5
# DATA sXh8XUSPRIEH0odyirsdeRFN03TbpH7HTGWXdHV8Pi4e0LQu1+mhyMxjMuTtWrGkQFUpLAkSa/z0iAnKeo6z9hVp9RKM+NTMoVqn
# DATA ZeO0bJZp2eQPWjtRGydqs6mozUoB8ssSu3kd6y48ukJtYhTZsi1a+ObJCahdhcq4mAJ0+SE+eDsojvTmMB7NptFpOtb6WdM5mQtG
# DATA clmphs9LQsveEKUJXVknYa2P+VK0+bguFOOP0GVxficsnEGlwwtofVlp4uKkAOT+fMaY9SQrJ8yPbJbykrXkDU+BynxnPiO0ByfL
# DATA CnNrlnR+0J9Tt17/Ln/zd/n5bMaDla3eVdn8XZXcu/jB6lbvqm7+rmruXfxgbat31TZ/V21Bav12sNW7gs3fFeTexQ/Wt3pXffN3
# DATA 1XPv4gcbW72rsfm7Ggv677eb5l1aX8W04ZXq6vb09RkQU9dDhSBdtBKRNdpQ3/dI0Eo4OkNTOenAZITE7AHYZJ6kDyG1NMl1eRKC
# DATA X/CqBS/g4agBilY0YiFVDzsIOGgBCg8NCcyKGA1Uy/2nHvpXhhlYsl/G256pStEwhXmDVgTDIIgwxWrcXg9sAynzp19MyEFb3dRp
# DATA /dTJzZSezZnStiDWJy4Lypu7sn1el4HwtOQ3L5jbaYuXLoV1rsTJsoYgnzw0LVW4KJAZX4OVvQbiqE+JWOCG8uZetnNQG1fitdTz
# DATA ZTmxQ7lDk2moaEIlyRhad5RCazhhkSs4RskYwtNkVpF9xfxTXnsRsdaxTON5axd0GDFP511NBTygCipTbuQJPRVSPKB3HGAnolCB
# DATA 9sEmY/lJejkzcqDLp8XQt89FmH2sGTmnHXuVkulPxlLKVUtnLDljaZmxlOuqnJv5uXczrzSynrymuq75VJ1DlpU+ggdgRPfxZqRM
# DATA Y308QdOEDPBcI9uf0fyYXc2TSGlgL8h7U3MxCuCWMniipvhch+YcyzmrYVFE3dxH46puxjwiUekafWUMm0mv54UHSdzl1c9REqfs
# DATA Ep9oTW3pDjLweJYwrehW8h7QEO31KDQRUU95nVSOEmPwHUhcUt6/iECOjBY49SyzdkqNfjYVw41l5MD87moiHGJc8t5VOtveMO5M
# DATA knGfHTAKHxeFHXbL43nKAehWo/ta7onP3D0h2xojpQavM+VBNBUzIs2knwcJNrJMQfOVDXjjkKGGVrenAXol7w4yk4KOx2MF3kYQ
# DATA 7JK75WFhG1cZvR3KXXaZezgjgb54hNzR6HdJN6fKO6S38cr4muS9F8KuEW7xfmJU53GVzS0qCZjFUsAaO0+lLpV8mgyTySQ5VPre
# DATA Uv15lVwXDVd9TzJxhH2dyawDDRjGoIvvKjvEm6VNGO4Gmk5FhYFPUZbXpecNludnzxgWeBYAOQOy6HgKEsFaFAtUKcInGKSmPIT1
# DATA yWSwDUtqk5g0sKmXimlIt/dwQh1NwYyDUh2AQxRMAF70KGL4PGoeZeNQConJ02RZ7qMqD0Cip8jMRhiYsaaUjNP5RIo9dRop6FWp
# DATA 57xyhfhIjkouzOY9wog2Dza5jbRWr1vUjmMMcyu9yuucyPmFElMKazIv8yvzK8/5Wl9eS79IszKN72Jfw8sl0mgyFpYwC7gRXezb
# DATA eMHkPpesqaxTdDpWJ4yWcrFv5aUT7Pte3TDzL7w5G5zTF//szn4yxCW9rZskk9TmW/7L8fcnfwcg5ck/MXfy10y4/OLkd8f/HUTJ
# DATA 42+Ov14EXP4LEyyBp/zCO/4W/zDM8tvjb07+zmP05Rcn/0B/vhTCpQqYXsRYy+8o8K+P/6rplQzGpNu+BeXy65N/pN/+7BCW13/e
# DATA 9kBmWpMERhKbwlg0Smb7/SkzckRmWg2vg3gKdQ05RWwmYrORtl3IlMKoFzK8VQZ8tmBSmbkBgwKzMOQzqGv5lQ94xwX1hfHA+4Qs
# DATA RjaiHMkym8PpXuCqMZZLC+bygJZcL1Nr/qirqSCP8jejsppb76mai+HtImmWZKyykIJaw5S9JtQkxo5kuUFpXTjI8o7aWjWg5nFU
# DATA PAwHjzJSE5nV4O0A/6OSBVu3E+K4EY2yE8izKbxO2MUIYaBRoygiIx8L8FQvj3huoChIOD8/XiBZnlLzVpsly5rTkyJanpIIx7N0
# DATA Y/x5xngNszzr0P5cuGavbFi/nFF9o0F9mzH9CoZ0qZdLcsAM6E+w/VwG4XJJUj2ah9InZs+FaplUkotYFnidM0S2xx2Ms0gxJ3dZ
# DATA lHnjs3p4kggoUPqmNtbNOb4hx22UQ+1tArfMOboRJZUMo/3J7m5s9fMOaY6NNWBRPkiFCuj9LM1MKBn5yXLDLu8exSyGISBownjE
# DATA a0uGdglrJ5YXKM8wCo0Xsu5YaEjlW+1GNEYOYzIbDvsRxyL02DThDXa9yNEuHe3S0S4vkXa5yRCz0ZRmI5v4qs37s1j35zbuHfLS
# DATA IS8d8tIhLx3y0iEvHfLSIS8d8tIhLx3y0iEvHfLSIS8d8tIhLx3y0iEvHfLSIS8d8tIhLx3y0iEvHfLSIS8d8tIhL68N8rJSq4VB
# DATA /azIy2bUaveeIuTlkpXnbeGXtYpXq9c9yjfPr5YHfjnw/Eb5nVqj6TWag0qz4lWbc1xLure9iMMc+q2qV6GMDvxik/5uea16sRYU
# DATA fb9YofCDX75b8ynsZjCoV4t+ueE1G55faRQDuqVWrNLrW8VKUKw25sokiBrt7iIfsErRbnzqB+ViUPYqTd8rT2vVplc+aDTfqlXz
# DATA YdQ7zW6jshhGs+YFtfKnxUq5UWxSpCq1ok95QTEKENNis3EKWdNEboGj5zfldZ14gtlSh4u/zpHwOly0vtTciYAKc/HtBs1arXYG
# DATA Wh7XX03Lk6Zg0fLa9SCq+hvQ8urdKEfLixrdoNXOaHlBrw7b2tDyqu1as5LR8pqNmu9Hl07L42pfXG8YsHd/zjdNRYWzl59bAWjb
# DATA IMdOk0Qv4txUvi76//CHWvit09YQlhs7q+BvVixPp/DZkD15cDvIXm0RspcFswVkTzsgV+aRndMqQxXGTtU/22NUYTuNjQEziK3Y
# DATA RqDHbrXAVV7NvsvytWBn1Rpz4pScMEQ7B59z8DkHn3PwOQefc/A5B59z8DkHn3PwOQefc/C55wg+x2nDaYSitnkoja+sG9AYQSQ5
# DATA xHJDS/tTz9DH0BsM9m7vDBb4TirFu7oje4WCefyRTGt+4eHD7ouDfCXjmr9b+iSJRxTAh/Qf+FC3jHn54Q197DyLS2n6GPn64Y3X
# DATA Fk6kqwBexGdNirprdijoUDX4SbOVnEK4O1i95mC1O1D9nByo3lYv/MketGa/ZOZKW8QRDXJamPtJ0sXZYo/9hOaYLZMkEMgane0n
# DATA fT77aTijyH9fsFb7soPkF63avvxc/lL99g2OyWd+WqMfHolAHUpby06qymE0Zh5GFIU0GUYQguGjtVLV+AS8cr8xkUV0A/Pny7OT
# DATA 4wXIIJOtmTV2njNCzxQe4KTXg2NaH2gW3UMELlWNXzF/+HwbEfGFaiIHcsPMOnkyYjVP4jSred4ZVM6gWqJGl1UoJ1jjBGvOaket
# DATA tNcuR8iG+3TdDMiSEu0K1sDoJ9NkfxKO+5ao+BPTTbsAgCWNy68pGRpr9NpSs1iMAQRygYLFauzXg/kwHHPmWGP+MuXbC1Et/oDl
# DATA vaVvpNoIhRT0fJcgXPwGbHV+0ciLHlM+eunowuWDWbT47VE6G4RTUS8/Usk7RELH1In3POrvBoPLkC2esabSVHNnZqwBPtcaLva9
# DATA gShPQ+K764kIvR7naPi72Hcx/fFeNElZigkrVcy3F1kYZhsVw5gM+NmYGmR0wWrUjawTnbOgqThD8GCFASIG9wVLRM+xJrNpmQSZ
# DATA d0zSQ1oryBseGfNDehuDo8wAkLaiulkOyhTlMTmw649qQkeZ+pQMaHLiKF0hLdUBYFHrSlm6VFAFYnEp7wEEvqORx+CVUYcKSstP
# DATA 9RT1gPK+YBSyEtU7a0lTLDwdaa0knhFNZu02RPK5XJhJjGqSDBhfLOOAaBxNZhDy8nSmGR0v5d6M5AVmsTtUuqmboR6fnemHZVC4
# DATA CYibgCxMQPIWppuCuClIfgqycmLxpLU0Fa+DmRb9cMyw4RAzDFscO42U7p6WgpwTi2TUjlaHVOijSCYzls7j1BaAxFg5OAQ/aSa4
# DATA kHmJR2mxM2rK1HdRKRxES5QeN1Xb5NSOb7/BS5tZvNtH2eyIucvtWTzoGi0+FRl2NC66jdXhUQtAr9HbstrPwCp8UhaWsoD0jxk8
# DATA 21xhFYE+s2K4Z5PFWdm9QkO3lZQ8BFy912whgFWqPr8sGyPUy607TM9qP/Vywj1sZvhhDR5jLDUbdR/bloly5M7fThNUdZjhTf60
# DATA +s7OIB62OaL4sPo+6pgTbMqiO1+Xj9m9NyVtt+cw5drWlNV429TEiLLG0MyVLjYDS7NXZ6QzyzmcdM30lDc/yERV5WM+H+bAXLyT
# DATA 2nQHsrNAJrYzvr3mPRqaZMzH22QqlCOrt+/HzGrqRgwTotZaFS/BMEmngyMFv8RPsBKNFDuv1QivKx5NZQiMRA4TuyTTfqL0REOB
# DATA nmvxWAaKj4zULLVcnhZr97aSwvRgmSnrUB3UutoMrG+RgR/QnHjAvvt40qHpYpaFmKNSxwAUl93RqVkOPCXULXyituhQT3aXVwnY
# DATA Nua9lTDbh0kbj1DvF0mdpqJ4lMqimaKAcVlcRHZZrWTL/GqtzS/T5CTD3ofkJ7WL/chkFbwJfE8+jwyCSzKy5H1AY2bBY5W8mIyw
# DATA I+V/UhAx6s6FEie7VcQdpjnzNGwwxi3qXkRWmY5ny4xqrM0o1YtJNr0FP46Y8/HIqlX8aqoQhxTLlB0x4WSgVk+1bwZOBGyDC6FV
# DATA KytdPM3Gz/D+7R9l/sIIS4DYky/kXADHuM/jdghJXUZX8E1PtE0GW7TJdwCiQ59G7a5IiS4K5MrUNvsyNTeh1qmMtFbeojA9wuKe
# DATA JsLRI2Tzi/Qw56fYIikwXtaM/ElWML+yeQ17J6EipjFyEB2xmyCrYwP6JbNwlHdXHH40u6UmyJ64zFhDhlAPzw4rvYiqFkXF2oI6
# DATA ME7kJKqOkrUiLijQCCdxZ2m+5Qdi2VtnD8TmimTD7fcSvQtOK0+zCaZ2p8EpokpSUaJ1fpdOY4g9Kw6IjCU2jqZA89oosf9LQGLe
# DATA 8Z+Ov/IY6wX6119P/svxV8d/Pf5mESP2/xx/ffxt8fgvAICd/AYAsn8DLuzk13T9j8ff0d+/p7+/P/7D8ffeyZcSOoL+BtCxr47/
# DATA cvLb429PvqR/f4c3gUVGb6YwvqIQvtJgsr8ef+VoYk8BBXokKz/Yx9NRKvUZBXocJWPmNzJgnYd2antiIHYTKJ+ztxEDjeWSVmK4
# DATA fBf66ExYnd9APUgsEvLsPF5LFXsT5hKz20dHDidm+1BUR3DVNLF8gVwuRiweWWu4r+taqn9ZZImNpjgEaPpYfJWRLppcJE8snAqi
# DATA oB+mNJzCgiVLN+n1HE5s01K7cKbY3XDQwapjJAtgRxmgOhzyTnteAhnwOonXw1TCYy4cy/2ZVQ6QdIfDiCe/GEt4HTH+ZcT0Da8b
# DATA R9MlGLFTK91q6yTXlp4cQ+zUFDiOmBvdL2J01zyxrQf152JR5KoG9AsezzdeDNlqNL+iwVxqpJ0H2XarJ990LgMlZqdVHMNqB0c/
# DATA oeew+JBPKFJgYqkLC4tEa5L+Nhjsg3EqVCVO2jRMH6m9KohAPMLJMRzjU1myGUoMACMZqg/A61Kwpm5GdpJqI8N6R9sEgE8l2GgH
# DATA mwBrWzEZCEvsghl0F+LpMntAWQMMPoIdgNWr9BEFZuIRwznOtYnq1wC7tLGHbDadxFJmyagTTUap44g5jpjjiF0yR2yjkWbDExgb
# DATA GsdXZuSfzfd4ASa+o4k5mpijiTmamKOJOZqYo4k5mpijiTmamKOJOZqYo4k5mpijiTmamKOJOZqYo4k5mpijiTmamKOJOZqYo4k5
# DATA mpijiTma2PWhiXWCyiLpalOaWK9Xi5pPEU3MXnbeFiPmB1Wv2mp8WqyWiz7lT6Na9IP6oFgDVsv/1PerxcDzaxXPL1e8RqXY8HAX
# DATA 7vCbwIDls67ba7UavQXCGABftXLLq9A7ag2v1iq26ELFa9YRZOAFwHh5PsJu4XXVVj7YoN7sNntLwFzVsgXmqrQCA+byy/n60K41
# DATA atGSAIKaFUDVIns1F6tEbRkZrNLY9nkrX6rVhlelfKgEXrNIf/n+sFLzKY88ZG6Zs3h1QuxSpDtrQdAPGs050pl5YIF0Vj8Dp4xb
# DATA huGUcSOzOGVUjxqNcANOWdir5jhlvUq30albnLJWvdfIOGXdZqfWrmWcskqzXq03Lp1TNo6mp1LKML7o+zbAfFmOsiq7yUpNXh7D
# DATA kLa7SAIzIWvMWW6mWwt+4gX0pxKw0zGH5pIclRBUhDdzqqlUGcdaxUx3595eqbEvkN14c7aNeJ7WILx0ugq5+K0ZwnO3aReYQ3Y5
# DATA ZJdDdjlkl0N2OWSXQ3Y5ZJdDdjlkl0N2OWTXc4bsUhaHxeHqhkfp3rvhtF/qDRKa2MDs+/AGDmNR6n8Kk+amusbno3BRvtI0C4Yq
# DATA tRq2Pj+8cWdME7zHcFFGgyPKjRcR9IuUK72ZyIXx8bCepXOlzlrxKhJIWUBq6cNcoTqcBQ0yBCnHbkI+pI0DKuYMluj9OcqWO3a8
# DATA 7bFjd9z4WT1ufBa81jU4hszuO+3vWk/ZEgErE++lR5WX8LWuy+Hlp+oM32UAt/LHrS+YtDVXGc6K2LIcqdkhcpXTGRYE8owiIK9U
# DATA Vzi7+tXbb/AEn3XltA4dVx8IhY6U3pwchDXV5zCkJ9rJIU47R/uzAeT7tOzcEHKiSQ9q+N3ZhCtoOBlq6Xt1Jp7frSNwh2zrmIxf
# DATA 3jaro6ApYZQ9PSyStlmLcwo/kcebU8QywVLrgNMGPTtuCzhR2Y7w4i7ZZLNJ2whPPidHPa0wnF3l7Ko1Ym125XK6Lk7XZVuDag1u
# DATA 63L0Xv52lByi+xfFgXa4LxprkNxQA5t/9XJiF0DX4hUItQNEX8tpw/NEn67+bAS9hUjJsBi3mLfzaH93jgQ04nWgDLSjgjDdlP6e
# DATA wyFRoqlLhp7MMGZ523IJfTb1LLIlR4wj7OXMflwhZy9+CAB9bMGWMba40mC/c2p89fNZv6ovZBCuZnlZnO0YY7uOHeU1EWZPCVOa
# DATA 4K7OdGyQUafEVT1qoqq/53Bha+Ppr4nlHEFJrS+htSqni6iRc1W3KEmoVLdflr2mKp5qjdHW8s0uSe8SH0gKaPxVzNabEsT5KFAW
# DATA s8lq37bwkdKnV4iXEM3e6AO+DteT3YC5QbNWSvQ4FhUXHu7Q42gX1Kcz6oWgVZ7O9vcj9kADGMErE6qDSCbAWACqxKrSGIU50BEA
# DATA FQNN4xIGGvvGVbuDgAqZ8jP2x1PRQA8GCsHhvmHEQoEKxmkqI3k37rF0ylT0h1jZ2VNbeSMTH5GjhzQRR2OJOlEmScSyyvA0IjJe
# DATA OKY6hwFuU7bTM2Ls5kYwZ+46c3elubtg2jiL11m8q03Ya6JweJfV96BZ3MMgE49Yxmw530nzZTMpwEk0jBnRUViluveGMAUXhhsW
# DATA NtufxV3gDLOBkUKj9tqdAUDIw9u8CZyHJiwIHJr7aFw3TFPte+Kh/mfMCcB4Nklo6AinesxlO3xIDXwGE0rZAeH+JNL4ysUhU+kf
# DATA UkhdGqpNcuCqWhg4WRoQ4jLsOYpYE84Lp6jQFOFbNrVdkyGjx7w9Cu+IATWgXF8xIxCJt+SA9zcpBqfm5441wwsbOQUU8jiadGLs
# DATA d8xBUCXDuWBYtM8SKlRespL3Jjhb3I2yN42hXX3YXHwXA0xArIS77p1oyv0sJwOmTTid87fh4JqJrMeHG8A+WZfGO1qO0vT3OpEf
# DATA YNam2Tuq74fKZEE09zSYCI9g/ZEKepAWmI6RGmqnNrrETHoPgaGnPIIJpjZa8sgy4SGpDUs76sadUEpQ4TORlQs13cKcRY9pzBsc
# DATA rUvle3yk2JhfjC/R6bzDOz3VIZHZpABPMiuMD3Xx8/RRkXJiwE+U+TqCEp8S/7QYaZykvFJlyXsQRY+YEgK3LPM8kJd8q6oWWrEy
# DATA x5dh/6lwQ6C2CAexdhSHKU9qw/1RksbpApmDDbHTdL4fJtQxcX5mXRC3mq1J0ezT1mPQhXCiLTe3agxwb7MT+xLI0O+i+up9MNRc
# DATA Q1Rd0X/X05RLoETfzTnL0WapvIUuewmk6HfiKc/KJtRtQQhSoJCKWcM9pwhMXgIs+t5A3okOklObNS6eZnUvARR9hzog3eLRS3WN
# DATA vi4XKbxFk+4Fs5Of9fmbxcWhp6apjcX5r4DgHH93/NXJb46/O/mn46+9ky+AqKGvX9Plb05+t0jG+RdG3fwrQ23ydx//mSk5Hv30
# DATA 6+PfH3998o8qlP8ZXBy69v3J3+EJetXv6Je/0gv/7J38fY60Y8F0HBrnKSALM5jNaNcKIwueXyA9CrINVbjAPe62DgHlPlQW1X7E
# DATA isGP4HAWnPBUsxIZMsqDKBiC+4P1BJx3orDHb3H4m9wck9v7VdNvrMK4PPSNJC3rFrnu9HgeNn8rRg5zI0/1Jv2jaX94kbgb3mRL
# DATA 054+anyXZwRA7vFWTNzusDenltiF824wyU3amGNyPdMea+wUUdNh7l8G4WSolqayyWeciit6YQ+16KezbStzCSot6sUwrSPTBQ7u
# DATA BfzN+vq32vjI2tGTwt6sj7kj3rhBe4tBW4Ntthurnw9f8NWM0xc5TG80Sm8+SF/+GC3VzyTaDMhX1xYug1Rj0iOE5HQ+IXr/RbaJ
# DATA ge2JfjLUMBirTGSmSwMaBruwywllCrohUqSKsdxJZhNhU2Tjq064HGWnlyCvOPjNuDVqip8bg0PjXNejtxm3U7qxOxtEekskL2HB
# DATA q+il46gTR2nBxD9jFytH6yAW12tEnW3Yi6ZHOVegSgfjdBkTzSjgjiQqnyAHqHGAGgeouXhAzekDx0Zzjk3s16uxv89ifp/X+nYw
# DATA GgejcTAaB6NxMBoHo3EwGgejcTAaB6NxMBoHo3EwGgejcTAaB6NxMBoHo3EwGgejcTAaB6NxMBoHo3EwGgejcTAaB6O5PjCaai2q
# DATA ds8Ko/F7wVMFozHLzduSaKqVpletlfuMn6nUPL9WfasaVPLZ0ek1y8Ei/6RGCajWGj/3K9V5/kkt6NSay/gnXEr5YKqtllepVf6j
# DATA 36p4lUqZ/jS8lv+pHzS9puc3Kp4f+PSuqldpVT+t+PWiX6UyBDGnVvTrdEuRvtFNNbrJpwdq/7HSokcrXpVCqDY/9eFFrnk1uqda
# DATA z6WrFjVb9fIiIEYiVCQTvuj7zaFfo3zBi+pl4Hnm0tppdVthZ1laFXqGSjEm80Oxa2rlIGPX1FplqwLX5MvRktrc7UT1Tu8M7Biu
# DATA yIYdw23CYsfUKo0wqJ7Kjmn3ur16jh1D8Wl22hY7plpvcUDCjqFOohVGFjsmCNrV2qWzYwbUCk6Fx8Bp9Hl2q6G8WBwXlbpFxx47
# DATA 9yr0b/MntrndYPMhC/J0JI3Nm+HNdrK3eFksjOuqtGT9lCwsD0uVXl3+5ELzlEVjgDI8ipreP0eukSKeSzGFCcvIC+SPcY1Kspsw
# DATA rmx/jm+t8aggGpRhPv1R/2oLk61XHhBX0mo2KMt81uXn2EszYmVADmrjoDYOauOgNg5q46A2DmrjoDYOauOgNg5q46A2zxnURhuE
# DATA Wtrnxu4r60Yzht/oXp9PXajHCugDl3atnkqZVan2bse699pjk3j3Ftr5hzfuZmpeOKxiybmMKIeVpgumr3lmjTn54M4Nu3PD1skX
# DATA d3rYnR4+7fTwSq3JSzlV/CpqLpTmssDNyeInqj9xAXrp0JrDmw+j6BGfcJQ2e0atuWxsuTi1uSgaKFXutqySUIZo9UHl6L4E2Tl9
# DATA 3liB28ZUqt0JtOc8miNFg6NL0Jx7e4RDzVPpYVOllA17uZcJVF+C+NxDdn2pNJIJonpzqhM0dhShft29BN25+3KUGD5AMuVUkg1c
# DATA 4FLKlbXn3sNZ69AI0KHlyQgHk4XMS+yFmk2iC1afUx4YIx2faTLmlAGyw606IebULGUYuoBprgexJOozUXiRgIeE6txhfe6NSpm6
# DATA ZndypDM6QzWEg0NwC4cRS8jjFixUkaExGJS8d+KeaQ4F4B4Gi21RqaiOEJWJ16cfJxEWrAZH8iR3L4dhKtHRRCGlVst1UFTe0djg
# DATA zRXtappUYIn9QAVArYOiKfWlD9/gRJ2Ih04mPdqjIWWVZIDOFX3cn7rJEU6+8zYDGk9YCoBG6nmJn7mR6n6E44DqFLdMWuUOGXdO
# DATA l41/yk8eO+Sks98z+91Z7M+cxb4tUvIJ6gDxYr5ZiF7PkXwjZvlzBUeB6PnI4728ayCSVywfdO3lNC6DD5mJHF00HNKWgzorGdLa
# DATA pKCnTfdxrMpUB5n4sXCKEp6qzBUkdjVIKardjSA2vjqRh0EDwBY6DW284w1mw3iUzGiKaGyiEVXyBCI242gwgLQ7xtC+Ulwn+2tU
# DATA 8t5vi9w+GSbYdA0tpT6ZpApzwDwb/XY7Gm/CQOO7ODE6Fu/BLqIgKHZUeanWWGYXm3x8fiTibQhHKbTUw5Ql1KWFaI3nISSsJ+ve
# DATA z25oL/fuN6UFpWReprwUXfLeTdKptv9EXIjZPzrWt5BB0r7AXoLyDfXXsA0gbE/dCFV1lg2Zj8mzLhJj9QzOVnO2mj0yOGfr8+ts
# DATA Xc2cfJISju/yYqWuz0qAjY9eW1BKSOsxHOEA2m3SfjLnTYHdCAyYZCeadhyWvHuZGCBO4YhKm0H7cBmy0yC09APZp8m+g17c8VKa
# DATA 7neMZ6XNW8kyzUDRXNxQA5JTLI6PrPHLWh9iMgonE80T4sMleA+8PkuMRHXGcZF2qda5UUn5k/KTKU+W/jEDIpornOPAjkQcjjyt
# DATA 3E/JYGClYCkB0iyeczWRzy/LlgD1cusO01HaT72ccIeZue+w+owRczDQS6Mx/KGJsubmbye7gVtVcrj6nn02exiZxZ9W39lmO401
# DATA sidipeg7b0qqsnyQ8Vh7C2UF2vbzYWhY4ypcazNans9w0jVOeF7wF3e8ykErB+ZAUrwz2LR+WUrnKjSZcU7cMQmYj7Hk5ZgNtrsQ
# DATA cYwnEDJFvc/MVthrRaXJWRCJ0SJmZlqDlIaxYdKN2I8/hT0Lw09bcIJSsp2JcEAaqc6IhYa0kT31fkkDbsn2r27oS/XMNjm2NPJJ
# DATA MVmjJcwAeMVyNzciesZyus7bslsVT1b5tiyhB6tLSFdjKaQHY/bB5kuImjF3JOJxB/YFWpl9sn/EDRp6UteV1W+xA80aCJ6XVRCR
# DATA Wk2gPoopB0oXOxiVlXL+srFTcP0L5t6mBXMvnAxYVDYcDHXBPEh6DGMd0ajGmqmHmOTRCLqfn5uVvDsHSYyZMeW9cesXbNc3l8qY
# DATA +hdMzrpqlojp4bnLw474lZVH1vduWR5/s7o8dC8u5fE3ZLAsdGSzTmc2YDVZLAKqk4SqcejJqmLpUS/FKwk4j01DRsl7i1rXUYGK
# DATA kMyQJB6IyvGQe7FkOBT5ZzIuhsISo59i5KBZLz5/QWUpuv7FdH/TYro/a7fn+7NXWcRa9WbR6JPkKOvBtBhXyfsgpulud0Yd/b4s
# DATA RRn5ZL0qlFl4YGpTXnXCmdDxzl0WdrSvfyf2xqad2KvxpMs7BkZwAFHjGFmNpy+K1/3ZMO4WsVDIEuOqPHjUSdmwh7TQFJb5B6Hm
# DATA Umfr/DZvDyVsejsKiYwntW0CWshwD527nBYTdKbSytt/so3Rtv/MFcn72+8lesOh1uAWk18sbl76Z6hlSDMWZIcuZbVwejlMtKfa
# DATA 45Wx0NJ+EuVQaP/H8b+efHn8+5PfglUGjBl9/vXx18d/PP6O/v4949H+7DHs7Jvjv5z8dhGM9l8Zo/bV8V/o2T949BcHePxNgUI8
# DATA /hN9Y/QZ/e/746/NS2ySGt301+Ov8Ulx1P4IKhreL+/9/vjfTv7JUdGeAii32ebAW16T6aHGrhoyN8SLhbxa4JkRb7OKYOJpFgCg
# DATA oXAnsIwMdQACZ0AHOgbdQBFdqR5PprxnDM/1ZAnLOAXg6VhLToOyPJqC2PkOn2b7+riLuGp62nyBXB5CjUaLcJDsZ4gv3mHIL5/n
# DATA cN/sxVk3/UY8tfAdF8dQgymtzm2ghiYygnM2OHza6aV14fy0dwUD7rXJuMCOLpr392ncMdPLgjay0gSHoZCRMGSRTHR3ak8r5jeK
# DATA NP4YKilR1jmxzleBbCpZjpxE7Flkwqw+JjCkIhK8Bgar6QJbbX29XG3EzLWyJwVYWx99B1hz4/8Fj/8awnaGYf+5WN67miH/wkf8
# DATA jQb8Lcb7yx/upSLmk25G+evVfC6D25ZPOA+SnCEGOmZS3T5CSAU5wziZyaskrlMBOqXDEAtfZunNk36pHaVwaUUTLE1yommgzo4t
# DATA qOh1455hu1GyjzxFMtmQ2TZR5hpvq8GRFTIo2C8RdR5hbFJoMq5jwr3iU8O8E0hoc3HKe6jSqdC4eGk2SqdiKiBfMsvhlqKYgZ41
# DATA nVEIw3A06+HzxDYSlOcVfgK2aSZHxWTkkG0O2eaQbZeIbNtgdNloorOJSXyFdv1ZzPrzWvUO3ObAbQ7c5sBtDtzmwG0O3ObAbQ7c
# DATA 5sBtDtzmwG0O3ObAbQ7c5sBtDtzmwG0O3ObAbQ7c5sBtDtzmwG0O3ObAbQ7c5sBt1wbc5gfVTrV8VnBb0KtHvacI3JZfc96W3ka2
# DATA qletNT+tB8Vq3WtWi361MqB/KhWvGXh+mX6pen6FPtWLleqg3vKCutcqe5XGp9UaXfWqgVervOX7rU+LzWK14VX8YjCXpVGrV+m2
# DATA 56BnfqNWr9aWQc9aiyVXKXu1ctAPGpWDav0t+pp/gQkrT2GrUAoq9cBr+EW/OSzWGl6t6TXKRb9BX2pere7Vm/Rl44j51YWYBT4g
# DATA cY1Pi1Uq1CLyov4uBYDYDqp0IUeL452c+ZdFvUZ9BeZOVeBOPOETdo+l0lcy9JvfYJAcqxrU8y3ABEsBwLDx5OkystaTh5vNfLXv
# DATA 9fi77n9ZDpXFX6tNqjcUxpbYOG5GGhsnLdLCxkVBsxYEeWwc3VSr1HPYuDmQnGDjWt1Who2rdepB0Miwcd1Op93LsHGtbrVVji4d
# DATA G4f2dzo2rqqNAjEJ9DMr+HFI5px/MfiJV6M/VfpTD35iBzHHi3t7SFOJaQFbgRFf7z1W7KCvdsztaVJQLt+ad+aJu6fQPDgs8CrZ
# DATA ihUxFQ3Aq8afbbpUUKpZeeFVJ/lgPL2fImeQmPkSdlVrF5/2cuaZdiqTKvTHD7TJz76ieEoWVicHstM+bOqXKwv4ufJqvpzJ/YKd
# DATA A2tMkVMSyFaC48g5jpzjyDmOnOPIOY6c48g5jpzjyDmOnOPIOY7cc8aRUxZHvgOIRxT+Huy9D29Im6OEvyjfoQjD2cAm5oc3HoYT
# DATA qNDyI57cjOb1Il+gavEGNtPt+LsvUm50hqUP6b/RHeuU+Os/yx/D44ffDaf9Es/Qdzicn/qlACFkx/uWHBrPlG8hxWW6fY2ay46t
# DATA uEPU7hD1Joeo7aNN7iy1O0u9Ri/5yZ6xlqPBBX3Wd8lJ6/vmXKDUkUJeWc0c6pUDq0qQhc8Sw44+VDrMcpI3YpX97PDkODzCZFoO
# DATA T0JrZWSdnNxYA/kNUT1uCyOqCwIVXh2aDh0dgdM93kT3uBOms1DJpuHT6jvRpVLW4tYP5OPqe6mD7SYJZ/T78vFpUEDO8mJLEcS7
# DATA q0UQda6KCCIZZZOjLnSIwtFBmGYKiDg5Sc0LCuKdhN0ms/EY556x0QCH0byJyEKmwHPIYXb2glFTi0oeteoYR4fndHR4POxOjgpe
# DATA FKZH3FDOr3s4l4Yrk6i06t/FKYaamqx0qmE7TGYwI7Oy6czSPtXciEVycQZdjlCHIlfNZk5mRMCqhF0iGAYUVB/cO3QRmTK10nPg
# DATA 4+Ez1A/4S9uaeXIudeosAU9BwXywccHcp6pehFvlCBrglnIoH2wuUImMI2493Gx0A2GQDAqO+iM0HK0binOEUKyCYng0ZtsQGW6p
# DATA aYjgANa2ZHyLB/1kxtKj59d3zSXlykrpzJ3bO5t2bu/G2DkDDY/ZxFJGpgkKzfmwK3CajHXT6cWTIcRJZ2NPFUwyYQk2/lXUSw4p
# DATA UZOkLd3dJMJX1g2bjfpkVEHdwJbxOE+R5GJ+ZSViDZJbFsnD1UVihlspk4eTMB6IXkpIZo0pFPo+hXEC+y2RHO7StAdGHqqmoWFO
# DATA QtUclGY1YMJaaSZTksjE3kSEZXAkam/nLph89K9/W3mwaVv5QOakNEGNx1SFTcGgdsNypqm7bBGCYc3DOE9HoeoxTnm8xzQfPFps
# DATA zFXIrFQ0w5VI+JRFrVG68JyeuyjmYvz8ah0/C3Ii+nHn3XLerU28W3YVc94t593a2Iu10gl2Od4tFt4yALzQ208SEcXTvq1rq1+7
# DATA zveFIw2e7QFbcGoJ3RQbRtQ+ZH0t521SyzOMZhph/z1PVNVC6U5nuKvcXrphyqQUpSihmudNV5ZdMa6fCu+unaDnRi82jNlAqvC2
# DATA 6mHIW171Rt5ozFuvS/5qBxmvIKGWJ6pcx0a1LO8nUzeamOkHF1xTviL0wu7pvuT5Xme42o/llwJ2IFBgcTShu0tB7v4FX5aysIyj
# DATA UDbdUBCva/nCuV7WMpNQfhQFPlykUyW7r2zTJbskTTwW82xM4+FUNqTflCDOaQCJkYLByGpvtprlw4m4X4UYi35gQSV6wHqNI+2l
# DATA LciMgW049oqE+2Esu66wJV4wUjR7KHkGcpfV05LHhVbgwc8CsrB4ZRYk9CpTbR3jdbCmxvFIMFYIkyxiI0GIBUVWUMOhMUg6to+k
# DATA eYowXwgFSnsVMZ3tg1/LOwWyNUw1bR1pCUrWq8xkJ2dsoR55ZruA3hM3ZhtG42WR1c+84ZkNNc70dKbnJqanszWfXVtzpXV4DdWq
# DATA +USHOV2waIYNLDP0TZidHCtQyCeRLBOm2grNHmLZJe58r5+69fWXfOW/5ZzO7ZepB51vWPpYIMI1R7iacsLPOrMoF8IBf5sX4Z4/
# DATA rifNtJNgsiDvOhp1xPw2+le331847cc7+KgQF8TNraf4C6dlA2Hx7NiKtsfm4OCH4RFPX6DnbAyzu7xkJ5OjkVkUhD9xn0IaH8ny
# DATA osydQCMchwc8dyl593k5a6otKHWPss9QK+EyFmccGzzza10h1sPJStO0jo0qwXxlev3xeIBQ0/gxtq7LMqRU7yuHe1y58ZRhyqhC
# DATA HUSD/Rl1Fzas7F9Ovjz5DWPJQBD7hj//Begyxob9AUQx/HLy5SKl7H81P/76+Nvjb4Ai+ze+8IeTL4//gksF7/hPx18xiuw3+I4b
# DATA +HUn/0B/ACL7Pb0OILNv6OevGGX2LQXwHX47+YKC+RawspMvPArjK7rwD7gINJpjlz0V1iHSxlMv+ENYrlzX3pdAJA0nj7DKF46i
# DATA AtweNCud8NxxHMr0B4MMzVBxVJrXkKCX4c1GHBhrk8/iAbNRqUWHvJuTJpbhVCCpEbbqU2e2llomMOlIBkoHLbNtRavDuGp02Vyp
# DATA XB65rBvLOczU3PmausIVdYFehnHP3EmVTmri5ILhZTzPj1PegIDmwDvDdFQdwWyzUrtwipnubHoxPxcOxKmUdvpRdybbRAbCjofk
# DATA B4OcuRfzWO3V84PiMB7B1g4HVLmxj+SW9vQyOkOssElEAQtIIR6hCxYzUFlG0iYHBt+8adVcbeLkm9qTwpetjbyjlzkL4MIsAM0t
# DATA 237gfy4cRFc56F/0mL/RkL/liH/pA77Ux1zibXrZtWg+l8Ety6XYi2SOnopHiincXtLL79vjbJj2KZb7vG6CRhdjn6axjBhxNAzH
# DATA nHB5LfooOTdAtRPUJSy1aGSS7NfkEVfqvWfE2dINsWWcc6pSeJQdM7xOBnwAQcRddqgNAyqCFLH0ujjwg5c/GiWHcjqiqzaXAhs1
# DATA jrio+8lsAvYXM6jidjxAVsG6Y9AKjUeMm4KxIBoIjOcyZwgUyGmULIdPOY6Z45g5jtklcsw2HGk2mvJsYB9fnYl/Fgv/nAa+A5k5
# DATA kJkDmTmQmQOZOZCZA5k5kJkDmTmQmQOZOZCZA5k5kJkDmTmQmQOZOZCZA5k5kJkDmTmQmQOZOZCZA5k5kJkDmTmQ2bUBmVWataBR
# DATA OSvIrNcLe+WnCGSWW3HelmNWpzwp1/r1evOg2qq9VZ9HkFWieqe3mJNln7Ky1g+aDf5cBWRMfa5RxvLnZtPzKYertfLQb5aL9K/6
# DATA 7OvPc1Avyvlur7IM6lVpLkShElAUypVP/UbZ830g2LyKX576cBs3T8OHNYKw0Vn6pqC+gEPzGwG4ZF61UmzVPL9eAwTNDyjj/CqT
# DATA 32qtU17Xqdbby2llFkStiOlACIF+qdFeawnIjOKSgcwoUgZkJji2rAXUqr1GZeP8rS95VaXcyF5V9f1LfFVViGzyqkq9cYmvCip2
# DATA qprlS3xVnVF0OlXVC87AraBy3KVpqJz0jhZUrlapV5vdPFRuHiG3FCoX+VGjG2RQuaBbj5pVA5Xr1DtRx4LKVem9zfqlQ+Vkd2FR
# DATA lhn0MFflGYSnV6eM7dIU889+Zh4K92ZEnXkcFhbpb7Vl9Df4PxsHh4W6+D9VyMNwM8hbqbHOramnZ1mg8wsktnmvy2fBs6lKJhcO
# DATA i1uscH39uN2kDqybd3ptZ4d57K7FUtVqMJyVVWvsuYU456dFl2gdOsacY8w5xpxjzDnGnGPMOcacY8w5xpxjzDnGnGPMPWeMOdSF
# DATA eEoz/EkILXaqYLcMdm7v9mdmTjJO97ieSC/F55dx9SOr5UvD37ttmn3c2/khP6oa7u5nikunlYsghipnvhhxNOauWozLW5/Lq7sz
# DATA WXveswP6qeDucClD4DGXTpZ07HuL/u5P/eBFP0B0dGi3JYD2jOaLKFQTM5abZQXaURR1U/Du9DOA5IkMQWq0l3rRoXQgYzmVJ2Jf
# DATA dIlPMOaSg4zGKcY9bdZP8GLJKll82uEJ3W5JFh92dsLCQSGmQghfVIb2we5Pd2JqGuVX6uWX/N1CGZu+uNVj/WlvuHd7Z3h7z6/V
# DATA yq98eOM9qpJ8xJJDRQYpw4fzqTdIaM46vFkv7/6kUtulGViX9ax2KoUPb5RxNz+mnxn+hG5cvOlWVnMky1EDdlKOtao6cB7tcfx2
# DATA kHpGDf77F/+MjE1v4cqLe8sKcyd+OV+Ir/jBS2Wdmxzqrc93S58k8YieZXChRFp9fHHJK3vxKE77ShTVD3Rh4rSsOFwEgPizEVQm
# DATA BAeA5xl6uDNXYYq6Vuza1YIaD9cjky27FMlbXOBUEkU9q6DnX1lnMnLLQ+PJwvkM4yAZQ+rQsVbO0OIWOmTNVtSVzsy7KHB9Hro0
# DATA fYx+xoqjhP1Ah6kfogEXYRlMoz6I5pQinFLEeqUI65ii04twehFb60Ws1Cm9FB2Je7Np1gB415bW9JSR3YhKXEcZo6vQsRdjRWTc
# DATA J2LFzCnX41KmW6/vN52XuWCE3sutl9SCuRKuX6FHrwZcVqSf4mQ585CMsPeOGnlPU9I3wZgoZVcyJf1aeZmUftWW0m9UyraWvh+s
# DATA ltK3DBpEnyNOExOaVXG1ysvp52628s0OYkEtn2N2u1rW9sdqXf0ax7MWnH5nncOsLwlzQXtfH2CkdPNBxNvKKBZmEFoO3Sq/qJzJ
# DATA mFCYNHCa8uWmHR/zmZArp3ez8YyHQpmA3LYuzxXIxbz2PsZNbvH2W7Orl/NSOfjo0UA7oW4i9+b8TxneMyuXlXQE6ckUJuDpRSK8
# DATA A/+eSN0oY0Vb8rZyhtGY6dKEzrL7c508m0EQ/sjdogR4qQqz9gwkZ1hPg+EGLOagGQSrNGjyojM2FWyR/7WcEyYZmJs/YCTUKxTs
# DATA 29JDkA0BO5Vv8PSLW+QtDDcvcfOSU+YlOfvTTU3c1OT0GccTlbjDGI8KriOBzBlkKndvmImIAA9Y88m0NSq9MGWRKwhOseaYEaEq
# DATA iHLaMBTHpRFC02IN85OLOfQCttnY2G/h0doGmPA1PxDhuUgIs3CVon1TYqhCp2ZKw4wuyp700xmiuc+/zdIjGnNHzPSiBEpnUVAQ
# DATA Ipke6YGWgfTcXaSPdKDjfjJN9ifhmIfqcQRDWsn7xhOWHpMk5oe9achY5XeTiSjrqrFuHm4qiGTL8pPUijli4dC4I0PfdqgwyNgm
# DATA qDo28d1jdeoQKHLow90RfppgJfqhjReFhxyEAZZag29vXezjLlt1ayM/bzxKCgxSQCDCqSEIQ8V/akDPHRaEU/gLrUmcKesJyzav
# DATA vaeKpY0uW/gEVq8dSv1dk6Y72GE/SkBunU+WmAl5buyCqqKpyGQW3oN7X70Z+UpmWx8EX4VskCzgHwDsReSxltxh2TYYNQVUopEk
# DATA Bcw7eG+TWaryQwUcUz7cOUjiLktSs0obAAqSpTRAJUyMHUJqbcwn3Xh3yvIpPcf6b4UmohzgMinTccaCek64OunJLAw6dMNh0pXG
# DATA jcLjy6asPH14Lun14FPXZac1rKUMC9541iYLxXqO9ee4EYZdWEDehOuwVFYauxhezK/0QGKnQYcs7ZTa5LokPgAaXMG9phhErCSC
# DATA UCYvpJ4hhrYXdXeU1jE935sNBkeKt6Jiym6clCuqpHuYIxWysqD0CYf9RKkjUgeJnaBUxJM+2qEUGPr4eUStGKbPnj3taGHOlt5Y
# DATA DdqZzs+06bwtK+wJq0Pbe/7Xw8IeYiTQsEs2qqS+r6eFXR816adCUvU0gkS271+zvC4SKpZXyL5opti84vhSpJhyv7GaNwqVd6GR
# DATA ESQ1IhWzJhnY7tBorDux2++xdolwxWiqwvrEMmmi99HvuOeNOLOc0XtAMnsEu1xoZFRvsntlZgKbVnanJ7DwYkiRHambbiaDVc1T
# DATA 7GXYuai+PLUIlzkY12JC4Io1JOcF/XFYYCxDPJ6gRqeRaWai4Bya6apssyHDfoi7yM7NeVvJ5oZosa2FzpY2TyElp2YsSq4N3IV1
# DATA tgVb71mz8jKs2WHUVuLXNtXsfzn++vhfiyd/d/w9U8a+Of7u+A9MF6NPJ//55Ivjr2zC2MmXuLIIOPs/cfn49/Tw14wo+9qjL1/R
# DATA xW/o8ncgkx3/3uN7/sSMs3+U+05+p0BmX4GkRi/4kv79nQKZcXy+QpxO/h4MNOad/eH4e/qB7v+zY5s9LbasNHI0PC2+zktWhryJ
# DATA dSCaw4m6OE/eEgpuilaPOFIr/xlUFpkhL96j5IC9POEk8ypZJEQ0j7Uos7fmo+FwZrZNm3UUV00zW1Iwl0c0E59KuvBydX3+dtlB
# DATA YO6+H6U0AnVkwOZCumC0mbiXRM8frhVZ+GNqgQObbVR4F841u+NZeufZzMDUAF40hpDObMAUjvYR/sZpCuWeA/VEIih2zt17P6P7
# DATA RdO8oDkVer+LgZiw/XMAeLFHFwcLPLMNa+ZqG2ex2T0putmGSXGcM2cNnNUa0FizsxkBz4VT6woNgMsY/zca/rcb/a9w8Jf6uZAT
# DATA FursibSgyyCbLSSS6WaUVelitMA4k2Vlj6onaupLAnoqeG89fHjvQUEdLFUrw1wyvGd0QvYDr+xwMjBCwymR0ZQmqiy150HnqR5z
# DATA N8WbmargUV5DGSxvACBlcQeYs8wIyAPOxpOoC99I3iiwjYECN1N0Fh4MjFFHmQdsFYBDJeahIKc4/im9JqObsVMlPUr5KKW6p+34
# DATA Zo5v5vhml8o322ys2Wjis5WBfLUW/1kM/guz9x32zGHPHPbMYc8c9sxhzxz2zGHPHPbMYc8c9sxhzxz2zGHPHPbMYc8c9sxhzxz2
# DATA zGHPHPbMYc8c9sxhzxz2zGHPHPbMYc+uD/asVWvV62fFnlV7jV77KcKeLaw/b4Q+48xVmceUMKFt1Sq5w2J+vZLP9aqwnCTbm7mM
# DATA 6zajIOrN4ZuqzSAQVNc8vqkmWWzFQ94t8RD2VRaP6vyhtUoWjdo8tm4ZL6xu8cL8VtMwqHKEtB/Xuk2/UV2sOc0aVZ1mX+qclbyw
# DATA 3m51wqX8tHXJqwgp7ZKSV7FoXhsnjx66sORVhfF1Scmrqqe3Sh49dK7kVSuVa9FIqtXm5TWSat0/RyOpNsvnbiR28i68keSSt3Uj
# DATA QfLO20js5F14I8klb+tGguSdt5EEfvNaNJKgWru8RkKxOEcjCRr1czcSO3kX3khyydu6kSB5520kdvIuvJHkkrd1I0HyztZIbGBr
# DATA uenVguCgVu9XW7WDYq0+LPqtulerH1RPA6iubgRnoWGypWtomGw0WzTMarteaQZnoWGWo7DnWzTMaj1q1gwNs93pdLsdi4bpB/Lz
# DATA 5dIw1WZemd1Zzh617Gb4mDxhJxPddqq1eI19ybaJXKiYvy7eM79VYXHJrMlLZqUmtsrIolkuVLVgvjbkOq+e5R/Ts8Dlmw2zu2k2
# DATA uT8Jh7k1utOSq55Zsjy/eINeqV/I88W7My/iqh2S8iJfikhcAQuBYKlhEfWpql1+uaDVasEDsx28kz1GS1LFbsMF3/PidqGV3E9H
# DATA 63S0TkfrdLROR+t0tE5H63S0TkfrdLROR+t0tE5H67wAWucimnM/biuAIlbnYHoqOKZmUNGVm3651gwa9Vu5OYt6jA8P4zGNOCTD
# DATA fDbGlRd9PFmp3VJszNfVMXboB4ym/cGR4VwxIpFiQvXqDezv36kwFvHN+FVBKr6Dc+ZySnk8mKUeBJs99SJ+VkVp1fN3vErwE/O2
# DATA TGhH5qWUBwcRozp3KA4/xRr/7rKQbJahdc7UCcI4QZicIMzioWOnDuPUYc6uDrNSSfkyVWN0Zw05CGkvKC5WcsBGG955Y0nIXB8d
# DATA s6sAGspQyaAPGchYhYOvngIS1E/muvk0h2yDG2EpSNC3OIJ8U1nfaXCCq2mCZjgHS1B9RtgsWDLGoKiT4O38bfzqaUBEKziTFPua
# DATA SU1weloqWyRDrA30APCKikmw8+7p8dXPmciaC1ZMN8v0DWOq7SBupxBKhORIZrdQ1zWOo9OqSxZIBp7MLpmoN06LeX1NrFdC/kwX
# DATA oKdMPB6qQn7qoX/LSH/GQoxM74eeieqYsDy4eXSNvA5sAy7ScMhzAF6eYUEYNdfs0KSK1aIZaoK9kTS9KXiHfap8ZBxO9iMrNJW7
# DATA vR71te3ZBL4NPEeTq0kEhaZ4qgV+lL9aZh4py3KzEhNVqSMxkFkH065nJe9uMmS3GHV9BSXWM+oa/adMdElN5rryRDhRukiZLZNB
# DATA ZocUr9mEfatKfGgDauCzphTjmCduIrBiIuBs/ufC5t+WdHJdlCLtnRLrkSdvxjxiiloir0dDJG7Eqj3UtobRWvbJk5OXfLrU1U5T
# DATA l57b43EZ4JNFAc2Lhp8s0yFdCkDJlZ3eEiMVeRng7w3Y89pEWHoHq3quveNVMa2NobGl3Lci/zGuMmbBQYBEROMznEqZK3NzExzm
# DATA g2zarfGKbz18952Cd/fBg4Iah6W98LCgtNwBsZR5kQgtjqESGmolVVZqpFIwsp9xms0bNNiOG3g8xbC9hqj4QDoD2fC2HhZ5x4qE
# DATA qsQ6RXegBDpS8qgcO04QJawbgeYXjTpQBB1FFD+lx1qg2kvVta+X2USeNa/KuhbNme9ATom6FpwVa1pHW8EU2eBWBwwj8WcIjBRm
# DATA v2jfswE9OVKSmCqWJe+e5tQg5rw6pjuy0OuF8WA2WUezvC/BYOFqFc/yObLA7f7a2eDOBl9qg6tK4jzxzhOfs+5WGu/XR7+d6zRG
# DATA 6gznHHriKTQeePHVxCk27iU8SObFx7ULfZ5+NhsDJ1jyfo494kcG0UJ3dGcdiMgMMRYbaWPjb2eiMds7Gwu5Z7oF0jzx9fbL2vB7
# DATA gGPe3LChX5EqALbMOFRf8PJNYyVOpfeeTvBRhLnxqo4468nemCQ0BlPD7i+94WcypvdAbV5xywcw2ZBK0eJmsWncehPvvKnfL4PR
# DATA fDSUoaoMOGPx8Ju6t19TmxO5Bhc8DCs96vsTKjPGflJVm3b5TjVGFDwZjAtaahucO2CK076E21XRWhGPd8MR1amubQuayNzJJPDn
# DATA fpco2Kabsb+oRCcRxLt58UBbXqdH5OfxZDqDojpLiVtxUAXMZh7XVpaU5z5lkgxMZN4fs6KKuYEqeTRllfQxD56UQYOBruqpFZ+b
# DATA qqBuqkq3gku/Hvv9QNt5Wd6LyRd2hzTo61lOxvbRSuKK1J72k9mgy+1SzNkRLD9sPMfUStTVpYBLHtuXZAEPkqMhB0H2OXjWIcTh
# DATA LRl6sOg/Sdo8cCqJ+dmIWYgqpHVA8FFyqPTKtekcTvs6+h9MWM6e6r3H4ibi7Ob1Fu03ZqczWeMUTKi9zeilqLPje/ADM1IzGxdI
# DATA KEAW9e08MQKpfgQHOw3n0Ujf21Wsx2xtcF1i3hVXtEpPKOL58Ksb977yrCNiej0j4yr0o8FY9Wey4Gn1RSyDTwNlkoMqjKPwEUpY
# DATA ekzUPaxZdqMhXmDPsBRYgUKR+SBj4dEK7KmZsmNs8LlZ/0T9jIcbMsSfLdv+888/+vzD0Y0XfvCs/0dZHw0+RocRj2aAqo6PLvwd
# DATA WLus12o/UOvGc//65SCo/KCc/feDsu83yvUfeOWryIAZ2hy9/gfP538/+tGP7s+EENGhDiTu8jiDSnEj5b3IRcZ+ZBXEu/vO29Rr
# DATA 8DInte9k0OUlfHqgRGG9IFIpZNvu82Eb/f0Tsg/15yR9gUcvdPqDuO2py/foq75lYh5MZ23ln9FXcCQLw4H+PiPT5YUXPrh/5969
# DATA 1+9jA/WNGzde4DM2L6gNlj3ZV83Oph2aTHajl3rpjV3ezYiTITfA4LtJveJNUH1vdgYxzWBu3HpBtlr30hLyAW6+B0ejzg4eKng3
# DATA aL7evGHtQL3BTqEiQi9muXVjd1f7l0rR43i64+/eemF+32c+anyO7GP1EL2BesfDEb85CyjqILcK3i9UZJa/+6PCC57nfTaVUyQv
# DATA +bzdoTAMH78662Hvo1+vNmuFR2RlPoj3R+HgpRsP3n7zb99+550bhXTajZOXfnGDrtPwcKNwYxyP8Y/6/tHnuyp71MbUaDKhoedX
# DATA v9IbVVMO0L7Ai+Wy8XV1lsge4r3caS39fBdjwTRRxypU/uto8IOvcEEd8UtwMAqv/6EcHirF6YOwF71NdtE+Ding9hLy6y5Wsndx
# DATA 59w172WvvOzybT5tszQN+oqK6yEMmR0V3/k30v3Zqa35oLzPX0AlfuEFmkLDTfkx04124lE6plH4Yyl0nvzvvoQiRhbwCjouwQbg
# DATA DyW2JlJMoXZuFG/s4odBNNqRBykhgV/BNTw5iUrYT8DbiHcmN35xp/g/hsVfloutj0s3X/oPxY9evJF/If6bhJjK/RwJex3Fv3Pj
# DATA 7dEBTvtYPQk/c2OXn1ED8R639FxidnUi5BauLDtU86cf46QuxbTm/dTDhl71z/o4cLhe9LhDtm4qE0kVA9ibky56A/RHJd79sKPe
# DATA iarzMfZX7+zu5vI0pZhOw1EHVZEfL3g4PWCyU13dpWrn+RvljprqKoxpNFGx09f3dDx/Uf5IftA3Ys+33MSHEm+83aViuaEej0YH
# DATA 8SQZDdXecPs+ms714n2697PPd+XK66MDORJkJ3W+EoTFHtWAjz6r1z6nm00sdnWlsbLGevlc9li/7KrGc55MwmloOeDCXzFZl04j
# DATA Htk5kL1isRj5/gKO3nIkb5Cdh6clGL4wmb/wuFyeu7R3Q+1ZkWvZ+5Yn62ejdDbGcEWzCyuaKlH4j097fkwpk56Cdwzu0GsKnr87
# DATA n5jlrfXjj6xm+9FP6UmcWj0tZjrD7epDz1kx4ywv0fAYjbrqAKppr7PhDgoZt5RoskHdG5/zQ9ljHYKyh59GyVeC+gbN93UrGsua
# DATA 8I+xtgTHhjdUHK/Xks4jnK7BP1T56MHJEU+fCjJf7nB9xEkGFBw6ZYHpkelfUkFiBxb1vYqWB1sGc1qm96lFoltCP4NLSs/84YNm
# DATA yVBMF9N+iP1X0lxN77dHkR1FfFEcWcp0KT2MYLuEk6PXWFgwmRyxsF38eO8GvXgUdmY4UG5GcnTeNFXt6puzDKRS+1hZMdyrmlt2
# DATA vZveDbummUe0zzxBd5KkJRDCdnQ4BVx5/+MP7r//3jv/yfuVfLt7//U7D/WX1/+Hu+8UvHICpIcJk1NHP/e6HFr2CuqeDiXy1Nyi
# DATA cJivjXJNDZRoh6VPqOB2VJV5kZtm9pKpnXDOaMVT27OsxBIV2M4vcrfhvxtdriXoLuUpfCqKexcfTa6Xslzfw2EvWJcl/FWjAakf
# DATA PS4sBl0sqirBoev+6iU8bb7x24w5LS+naXaxO0nGe3dgcS0LN9VLNGSf7o0Ses9hETPfGCCZVEKhkiui5G5wj2YKcndpgIglVRE8
# DATA qW1eHYpuNfgOM0UP+PgZX5SBnQ/2owKcBdPZJPpYtlDuPZzM1MFr/VGsz71quSDrpnx9N1+QVotRhaqNKPipxjv52zcbrnSYcz3g
# DATA yha6WTfJlpgXs09saveSYl8oi36+PlrVj40yyfRwOg07fTuuHy2W2rL/Ns1zf22mq5N5eQN78/z+sPuZXwjEMmAbGnbnaLqjvik7
# DATA +aUt8taaZEqkFrKX5QCyl5hfe9jyMZjrHijaJmMXo7GmiCZDKR8axjpRvng8yaY96+nXXv/5ez97551TS46epFnSsiez8gp0cb0B
# DATA AYddNQPASLSjqjFPitBz6xl26c5kn7369/gXVXRyG87yfRyq32kOUFRGN6VJ772wKsaqZ9iEX/oE3QZbTD3I/+DRVEUi12HzuY2d
# DATA bDKD+0oqPgVPvvEEQ1mzj4Hh9F7nfyDEagL6sRrxb772qsfTzpTRoKqrtR3WJe99DNqhx+geD7uXRvBSdjwan8IxGTVzhsgDdu6/
# DATA jlnYjfcS7OPOamTH+NDbfL0XT4ZR9wbKiCraxx/DHPiY7Lc978bHH6PEPv74hkRaiu+auhInOMU+jC7D7beZ/69arlSz35T/D15B
# DATA 5/+7iv9+/MObs3Rysx2PbpLp4I2Ppv1kVH3hRz/6EQt3CK8Wiy+yMIY1Bqz4YrkiGUcaeqs3cN3XZpTHs63B4P9n792X27rOfMHz
# DATA N59i2+3pDUgAeJUsQ4HdtMTYbOvCISm70xSDAolNEjEIINiAJDaNLjvudHImrmS6KzU11VV9+qTOPICiWG3FsZ1XkF5hnmS+27qv
# DATA DYCKnT5Tp3NOW8Tea6/7+tZ3/X1AFqZoBdFMcXVN/UKfJvX3SStH3aD62UF8sKGlBHx5fSJbEPXPk/Go09W/SIbQv/JusRYS5kMr
# DATA JFtDWx/p6ydHJ0NOhqcfwHlzlJfU+/GwC51nIqqGAM9IDgQaQ3aUhAX5MU87357mIpUbAuZ73aZ1yF2D+JMcnNES6YUhph0tKsPs
# DATA R5mYAnFuWADNad1Uu/cGx8NWO3sfgQ9Uw2Ff9BUF08Q3FzqUlUBMyo3miCltZCCqmHxKMD64pOo7vvwtxQ0JPFTCUt6QEIoOoik5
# DATA VKVlVR8LGQNSm4oGAB1+GizJcBsjDIwZKVmKqlaSLr+qdfJmfnaK/jIli6+kYabP//X50+T5F88fP//j82cvPnnxi+dP4O+nz79K
# DATA XvwD/PH7539IXvzs+dMXH8OzL5IXnzx/9vwrKPLN8z9AcXzxyfMvX3z64pfwir7+A/6sJyhHIGfPPZDrUbrDcY+1U2TqS/wjFx6Q
# DATA 5Nlm3+b8yHTaUPqSoyKdSAasB89ze3w6yNW7rId2zmYrP+x0mD9BlzO8axsrSlhjnUy7QsIxoTuJwHv6IZKPgZZya0bMBdYCet9w
# DATA RhThHzwRExsB0RK75S44muYfogTZIOmxSPTEmg5PYAeURAjFbvb6pTJvi3KxnIqzGH191B0jEk3QDLop+62YUn00L1AiMgVaxets
# DATA 63ygDE3oK8BcgITmjkSL/M2jtiXRO/MpYv32TVusv7m5vXFj9+72D9wuB2K2Mw67Nfe7KA8u31Ka+Mi3wTc8WDx5NdrAOU1KOVi7
# DATA cY/OIL2UA862ZVFQabU4aqcEkQ1VUKsFCu/SW3WjPNt3flX3z5cqV5cn1vvyW/dr5cvyYP98pXJ1FeUgu2mLLPyP51/C8f93OOQ/
# DATA QQLxOZz4r4AEfJ08/y1Rgud/BJLwDbz8BgoiNXhcgWfw5GN49jh5/gxLfAp/P9NqbCKFrCjsIhxKSU0CXFTaI7KJ14c6vagys6ZS
# DATA RDpPdykV76XoMZrXFxeR9si86grwqC+2Bp1FaCvdj8/z0pWlYBr+z+efI+kDKvcYiR8QRB4ejBTmhEgmjP8ZvkOC+HOajK9wvuDn
# DATA 86+ffw0k8anWdYOYSnpgR1taSR199nLyvYbooKl4GX+vzFof7M0zXJ1n2DC2/wS7+Xje7hsSz3fBi1+9+AmSdb14oiOwNNikfWEN
# DATA NnXU1u+NCKOH/g2Ecxgnv5BN4Fh89Bp6p8epcu9afd+uTs3WGQvwtq42tpQvvZC/t0R7hfXjH8m9Hy7uXy6X4DAumrNXa/59FZ5e
# DATA Ki++lYqyN1CPc4XoxtdDUKdjUibD7J6nNRTsa7V0wh7A5hV9sreyr3YSzFp5xtD98dado82bhyI/qmbvJPQdHuYX//T8q4qhAOq0
# DATA 08l/DIUfY0VQDCjD8ydIA4Q+QOVqrv/w4jPYYd/g9sSdC79/Zc0qAxnGTjKPdXkfT7Iatz2F+GWnJxt1+iTMOAs0IX+AowVLntCg
# DATA vhBmB3r84jPgcuweiyJKDA2IbGhTO34bI3M8rItRugsdfb2s04crQ0GqyyrAGZSYSuMvsmdBETyMtDFlBfArTWBxL8O2xOdk/oBi
# DATA 9G+jEVLoI/VSCufhpfQbHsaLTyOr9vWLT2FOaBvjtfQ57a3P+NzG7y+6na4772Abw4Q95YnEqoMt++KzhEvgQ70TZLmp27HVBim1
# DATA NOp/mPXc9S02YAO5uF+b/huogl2lz9Jzzz9Fyg4jW9/arJrDOMeGkBGV0vWtrebW3e3dxurS8tL93vbG7TvrH6y/v9HcWr+zcat5
# DATA b/tWQ9LYEHf8sPUgq68i7kMvdU5har6EzjR37763cYeMFTQIZsU37+xubN9Zv9X86w92mzsbN7Y3dqmIyL81Kto8yR6VVpF7d+u/
# DATA 39vdvrez29zavvs3P2gs3+/dXt/+27fX7zRvbbyzfuMHzVubd95rbtxZf/vWxs0GYc2SoYZXCyVXnwuLrRDp6kWDjPKNQNsqBo0u
# DATA b1QZClcBv65eubJ6JViif2PaaYgNb80Xv+AdBjsY6sKX/L27KKYB1Xt2CCZ13jyjEI5wT28mZBZXpnCDsKPwQoQuI5PwJWycr6Hf
# DATA T5HmfPXiV8IMypvHStcSYfykv5aJr2Qs9HWX1TifhMZyXXiaiwCtxt6+w5+j6Ttu9iYT9qGGp5tmyDbd24Ov9gnMjr4rJPnKrbUp
# DATA xraSZVsbZNkwBxnnQTYcdkCmT1OjC2EUSVJ9KMttHz2LO4ccWED4FdpnVtHQ5CBDB2LWghCTgurghj9r6PQaztwdbuc2WtE0Q8oV
# DATA 4I0M36SuxCP9Ju2a/vFKWDa4ub4gIgv3EuwcoDlPecv/0/NfE2XFR0hrkRR/jqoIOArAgGClVVX6xS8dUu1cx7QI3Ad6KvOXh/Mg
# DATA I97JRmhCzyOTkfNekp0oh0lVGN7LCTGNXxNf83vsHHIP3qXytQwI/4Hf4geAbCaeIzjwwF/ABYcfQXV4W+GEPTVLEp93ceso7ts8
# DATA My9XwZfQl1/yvSGdCIbFN7C/AMKKq06UcecsB4JaDzVeHUTd1QWBjgVCvN7UDa1RLMXpxl56c313/e31nQ28jdL9ck19axtlSu9l
# DATA Z6SzqySB9tFrT1tXZcXVq+hFC2uF2/QPtHJIuokYPmUGBHk0fGh4aV5Q4CyBdH6ROB03vJX0Q/2pxWUteJAUaRFIpCW4/kRTnGOK
# DATA T7TfFa2IdwrosVTBTzAQJ7NPwza7k0C5Tk4Tgto5z6uBbU7GKK2MzWhpy4rbugPDs44vjoUVSsBNk2UfR1Wyys9/Zsu1DiN5BgZW
# DATA mt7CE1M4JDIedjsE/wOzT3+qpeEALHxCHVa9556t80fqYip7akz6jNWYk1hjaNxEVVzJnzby6UrLtS6L2Cj/qf64l5bYIbjf7HBh
# DATA 9Y/SBKiqrOHAcxpMurm1zhWgIPpOt3/Q6m5uPbiqHnq9hsHpPQyfqxkT7l4/Vl0KJ152OEKVS0CvKBkxKUG5TNOhtpetWCYBBovU
# DATA xj1gukuXVEVsG0AfL7zS5PyQwpiK27RLaiJFQrEyyJzi+GVFRPITVoyBnPAlKc2fRa8HesG3wHXFRz0hEvsZiXc2hUhYP/HU0qpZ
# DATA F4Jz7NWMxC4JmYGXv6GxgzAV/4T8a9HtUEDdrHtAdcumtNLtlya0bmehHBfQ0/YUZUHr4qolz3/NN+8T6vrP6cXvZaxfyKr+nlaC
# DATA 5JcbKGHocd3Z2P3g7vZ7Hr8Um2KVrqMv45XfOTlXlqR4GX1nmXE8ZBa6ad94HmMvTHFO11XQkuFZQoMJRmSVgy+YQS/8iPxj6wuB
# DATA 19D5xKHeWisYYbVDr1YqzaQvpAOy9v+ckBzO4ulTbci1XT8dlY2WooiT+phk3mfJexs/aLy/fuvehtKTwAPPU4ckAZ3/2hYKWF+J
# DATA MfSUXxcFg6izEdQwZRjRnn9NRrbPidn6hrUSn5CgbglXoptlbQ4KXr9P5xBKyNVVjYbJneM25sorpqdTJ9gTU+HP/0PEPtKW8tRa
# DATA 60VPvQHA1z/VgrfyqIee2YZTFVNhDKoLU/2iHe9tEb5d13ZLkkUmF6fxCyJxP1M6ooCOMT3GMX3DQ4dB/Soi1Zpji5ayZn7SWrly
# DATA 1R5Nu3OM0YwN5SFQkyJl42Vr2YXJEpYOD+J2QDxkhyfj3od4yIiN7rZOD9qturLoUS4GK+6gXEkOUl+fzj2qcYxyiepzxiXvT7JH
# DATA /Je21XAkahMHAleq8dwV4b3fH4VevWI163KyEiZ5A+ZbSWeLTs04ErQH0x09QJM1fgA/8QYbGEvizrvrMHM7927vGKqLWsaBY+We
# DATA I0KENWhcc9l0hro5lwKENo0xkpP1hDb6Ez6jvKHgIOjLmk2xONxFexwYDcE+xM72KV9OkyS9zD28TA7/Xi/VmjwgNIImL42Z9wrf
# DATA Ij00dqccHTd7mchBXDFSWr4Y9h8SKxj03fZiKLPahByhba670FQC69CqHpHvazlJSt7qlNF9r/+w2FCizADExmO3oxxN4copIvWN
# DATA xcPQdSFq4xc/xRvkU6BaX1nklpIyNmgGF2N2CLICx7aieiHbGp4GxAI3uLJzRMfyL34vhUPjXqKif9ouLFKvWKOjaSQGW41NUQUB
# DATA vYL73niL1zgOu4ZuF+IlPMr8h8rVO9dPhLdxCmpuRW9ZUjvxrrW5Du4HdTFVCjBy+VBG1q5TCTkfoErLP9H3eh/2MFpfw77KF6kX
# DATA XCTj/l7D32LW9iJVu1oMdwXwkVoBvst9pQlNmrrp+HyF81iOTw+NTGL08ROSDa2hFA//DsGd4CvpAM9D6i63uh9SlRy+irkjhqUO
# DATA E8wOUW9Ea6B4GqpoTy0vIcyl++VyvEpruN4OKRt5LfolXQVKUYA92LNDRmTacJ8ddaBnQ3Lhlar3OfoTWyWyr9w1TPCcdEnGIN1y
# DATA VkJ/U7Qrp3xrkcRe54hZAmsi5vnSnw3UcexJFpGUDXGUloaEEG5kj5OO8Oi5PI0ha6f7DnVVH/A+ws1BqqDtPucP9HkId9gUx0tb
# DATA oDqUD7y9O9+B+n/kQhWS/A9AuX4HTDGIyi/+0VAxVlUCMSdZGbgzEEeRNQ3oONFATSGZdXZFrIFzC7omEKH2dFG6QWQ2SW8d5P0u
# DATA 5lOzJki+1PUu4oOFuS4J4Mj73QeUKShvDrNua9R5kDVHfTtOChkBpyyZVMNQK4elr2puZQo//wthiI0DIDPxT9DCSjNLigy03pMw
# DATA /vx3eO+w1PKY5vuJZUZUg1WHhohVeB3O7jBdXb+CukFaJxn/EySnxR122XR3rhZkB/Sy8WjYQiAJ3glKIwF8rcaSQRQhnH9jm0E0
# DATA weMehvhyHqVu6ywb5glmck1aRyPEMe/3KIEs+YleF7AWDkJntBXdkLbUxBxsDH1TN6b6rnbWOu3aV6l5wc85LKRa+F3he3i9H25i
# DATA g6yzmGi9un8QCpc44nsa1a9Ka+65tBbCiIHWziJdIq3QjNoDD0FZfQoFgY564dtAn6658ds0LiOP4oE7TxV6UlpPzidGE6JsDnd3
# DATA ppkc3F6Qd6o/s/K6kLN9TBztMzqdyNVqN3el8yNuA4/JT8VR5CtUMzzRRh4xUDwpoLdsaWPx/XPSubHakmjxU0cR4XrCmMWK2UUF
# DATA tEidvECOFK4sLqJYlyeXm3ZzLjiSg9xvsSucOpn8RSKotozLJEBDnV6VnF319Aq2F8jzDxhEqd9ta9Qm2k4L/p06ywk7KqQgU09q
# DATA h39AhfKLn6gOVAPZkqPvFT+hWhUXanN+ZUapkJq8CLu5l+o5R3uaoZwyKm7NKYW8JvKGpjHXK8KgDmh+hPwjVlfnnw3n2imeC6Vq
# DATA sGip4om8HpimtRd9Iflhzgkf22yTURI6yrWQ06rPEZ2otrFmt8nfhGAsHDavWFk6w1GjcMq0l7JCotZny23ZH4QqH+Vm7JdxsVeV
# DATA IEmFW+I3/nxdRAgOBzmH5Ouupe45aTco/xLcDYTjnZVUkIYVyNk1WANiQtLqY7V2qPpHcci2Np3TDXYkzFwlaSKYglLvTGhSsFiB
# DATA TurXMOLfkumDjUaPlZtqErJPT0JtlEoI6m5efbjnEAIo6pOttGq7YAB/oSRgnw7zbXTruK/jm8eUoZlSRzvsclSZsmWGb4nBqsMc
# DATA LKlifeiTjIG2GUZ7fGrrhOyZJNJqdc01xquCs0jn/D0Wnx8EOGzBzJ0Aq2nqsTs57Jy2yIe6mMGyuifFPQlRVSKWxOn79yVmHbEN
# DATA W71kLMoZdd0S0XW9BBRBt/vMuXv85Xbjo/gw8jN7cMURU7jt3Mgl+cfIXq84PHJc93zfih6yTogGAFgl/zu3IdZNm/aVFvzO3Zsb
# DATA zZ3d9d0NHQ+zubFDJ1aIKMED4Q0rnTHjIiV7EXGdsTyct8lNBZwaLXFA+ZQ5lPaDY5/WNirffGnFiUm4zGknR7BqNyqMVX153MAo
# DATA 32uBxKMbEquEE+nZY6RXChRGR+PZdpBw6litHx18g2bgL5Ol/uuvv24kYj3LdoD4dsYoEoIcnD3o9Md5snl7/Z2NSjLOOTEC+gM+
# DATA zKx00b2R6P7gsAwQDdOqkZHukh+P+6NW8iPYEnix00I+pLjwYQZTO84o+rxDqEWYvastUiyFZYwHJtxcghGZBFS8k0fuhPvuGVXy
# DATA mVvS1g66k0mS9PwSoLpI6StYTOlZ0QJRuUogs2kf2m6r12RgSdQrN4WbL/HQKjzLGPN/eNKhNPCWK6dgjghBaDdwSyvFgfywVJRN
# DATA rpJe2GoFlh5MrgnlQaVDXuEY4i6wSM3DDuK00Zo+bA3bRp+Att9ilTCr1SnYRIYzrVzAePwzuWDYCp8/sHWUI8UeKyNvQlzaUxA+
# DATA P2XPGE9LRH4iRj3+ywKfQs/iK5OtkLAcCLkYUhzQYU72jEQ4/whhsT66/1oEGs72nnecS1i1iP169vwLtmKjEgo4ajIkfRqZChFY
# DATA UPCmCJLY0B5wYDLle9dLJQ8LRy/v3fHHvNQvl96q36/xn+Xz5QoH+/HX8wxauX+yM9InZL6ID5XNTOH41N5qmoG62y0Ya/CF+Bu6
# DATA V0Q4Kf53Lzk7fjXleQ2KbOaxZ8p1+o1w34JdQk5rbMAXj5kEaC5wuyX0aAA5flAiUDDHLb0GVxLGQe0t7SeXkrXyXn3NY9Ow4mBW
# DATA 8Ezwm6nj+414RaCY/Zi2sCy3xBvpkaHe6HPWJsnA0fdjmgXyOuvtkVL8u6YYsKV+yofJ8UL+XBT7zzggnTW+amcZLOjcPT72GykM
# DATA V2DT+8DdhpFvVJYdv6g8X7e/qAQtGGuSv0+tQpbPCuUesHsolMypU7CJ4J3r2tk781sRZ8kpJ8AEBbs2d4TfM/4Q2lXT6YbXPhn+
# DATA YGqcQlpy9T/1D64/c2ZSLjBIu6/BUvhV+eiYvKDWYszflnyr3Y5wGtQzPQNWoXBIlh9ysEtjLV3AL8XxbuBY7X8kHeInHJvp0afA
# DATA gPNUxxP6lItzK2B/KUGHc/zwyQ6zVwhV7B4e5yXbvoUTY6c14Im4oGbQyLvbaFI7PTVb/mmx3+lK4bnuZcEsB/P532B+eAq09+sf
# DATA KLDwt0EkxzdEkj6l//7k+RPhcS46l4MBeVXscbIT8U1vNEzPyXEvsHnLjnAi2XH/cYVm+8lvvbGtHVe42+SbYG7+OwzptxRc+fjF
# DATA L1/8VyHean5USENU6/ZHjmuBCoRrQNfpn9CO/RRqehqyUV/qmBcBeGkURI2Ji/3WlgQMWuCywiisrij9M1dFaue1pTeuqlk5POF9
# DATA Q+2wfx3b3e4Tstp98lohONX9cFb+2RlxwaaIarOf0c1Hzoj0wBpDkd5eXCymKOe17rtQiBLvSCeuLuq6sR+FJWBlJGnuV2zKJy5p
# DATA M3SW/2pF6fostpqXr2WffRzoMQPSpVSZWrelMgPI2Pm5M3zqWCWQjvJsA518twhNslzW1n/iz5AVQ6fpGoIefZid5aW9S1KPNLFv
# DATA f1LLHo1QFTyffVn58tnqd896oQVprL0euJvNbVyf4+IIVcfxQDvdU6X3PmfTCLmhsvUPPcJYmV+P+LoFndceyorkY6p3mgjH/pzW
# DATA gA6kZm5UqiYOu/GFbNyh/Fc5drdoVyPXv9acCy7NnyqUUsagdmdV+Sszn07FWWk5xQOfR2zc7ucCf76I5YcWVIPtFtp4CaslushT
# DATA XGB0Z2mVbKuv7eBiPGN4sM5KGm2O7akV3/nu6eNGy9/tSTAnAHgoDGoxPuBF8+V4nH1X5wLoh7hiIvZcrZ1lA/xDFFWWp6BhqPBm
# DATA TyuKyku0OGqHX2kED4tccQr8A36lnOS/JrMaXu6ETJFgrBTM2e/QGYfCRU2I+ItP1dVuYyRYzGDECSbOtanD31CzsmcO+D6N3YBW
# DATA xI+WFA+CYtwAFJtV+UqbJYpue4fdLtor2dFRRgpC6HxJaQ5nkat5RqQrnjamYn0P/vi9Gg/xedqHtXD1jWzxuGi4BFqNa6u7xwPk
# DATA 506cdRiCxIWCGCSnXhxrKRK97xJ0Ke4hAjjTyUW4d52+sdrUZC3QqJlxKG1qb+AqpiJM48GmjQaJKIXE+wJiB6lIvuKIFNxsJtpJ
# DATA ItUk5CYG6mHBCIfnThEsd39FfamGGez/DjKguHm9FZXsGSqiVBbjr2gx9pb2a0ONVkRPqssav6iuytjLYbVFaEjwa3Q8ZCBx9feP
# DATA BQ693aHHsKaYDAAxwYFHeUSOcq12m54AQ5YddT5Mo9bJ5/9WeHLxsP8cdj8ypj+jWC1Yny85ClRpqBI+Qc/woNARoQA0LEdgWh+T
# DATA B+UvbZnpU2thZB32ZAIxkov+8gvUBv1BKT0Yd7qYSIOMCJbNZ/ekkwsJQZwQNCH0Ca4OXZwoOYB28cDXw0G/yyZuvDEVr2DVN8R8
# DATA qFkP9wcDE4sNCvMK9KBHCMHZxeAdqLBHiQ90/BjCFcOFWAtHaEP84zjPL12KBTz63JdJQIF3qCUu1UV406CEKer309deU7HJeova
# DATA t0yM6tr3h9Z2YKcss5TdxbBikuT3Y32WVCBQlmGu7HrEyZQ/c+NmSTHON4WlDme2QPUu9t2CG1Bv8clhp8NQeUW5Cq/eKGEonqgp
# DATA axneEU7h/8luCL12hXOuTY5Doo6q5Oadnd31Ozc2mrs/2NrAZUVqBieECBnj9PYZbP/wJGuPu9kwnfhaQ/5f6aDf787YekKFmRN2
# DATA 5lPR50YjKapC06ByQQesmYf5EN0otgS/rEPIp5DbUhu/7Fy2Mk+oR/gWr13N5JjY2sdswPuCcOqeAlv6TMKDHe+p6Zcvw9rSsbic
# DATA pNdD20iodXWCR9lMpp1pnxSbUbX/urYGuy5aIT2oW5lviKeMUBdvD3f1le1sYqM/s/hL/MLRluGDuVVlsxnPb2KM59M4Jg2Zmb+U
# DATA GP0ZzPUU0j2L/M8g5CyKHXZbLIs5LU4lDTCj+juboFOeWHkRO0OvEBBOnG2ZPkdPHIlFgRlaURShbd6Ydn+HaxMBrriuNvhXIhWT
# DATA cfBrxfWg5Y+B+S64471df+5OYz0hehO7/CduIIUrHJOUa2OZ6vgpJHQN5cARmvcarA2vJLZutLFHwjyr/sr7+qVRITbsAlbmqQjf
# DATA bfkgE7wdoqsHhkf7y10sdg9KCW9QWHCLCT0jnRh9Z0Fd/pEv+GJLc/ee3Gl6P9P8TlG/1yZV/ffapLqmf6zCi2tvtA72nSfq72X2
# DATA k9ONxckMo3pMhfkMAyMeJxe7H54S+X/MjhE/QzwU5Qpg8NQ/CyIk9goWABlhMyw7dOJce0rUk2WM3tHq/7rvN0q8BHtuisZJ9qCb
# DATA 6UUHdKITlP4bPmbNGimmjCqLM0Shg1dd6VlUtC884VFht+TUYin5s+Le1TvG8yp6FCbKF2umFp804QpKV0Oi0M8gqKPQEmIB8ZKg
# DATA GfPFt902Gf3x2mSX/7g6+Vtx0L+vYpupWyjkegDgOhlPqM+OhLOqsCw/YNqP+ooHexU8xW85/jVo3sS0BrDKpuMeJJJ7pTtgR9/g
# DATA jaL1GeQIFjPk1OE+ANn5t3Q9qOuDzpXoXw0mdbVqB/iEUEKFK2y6j74ydm6lPKKQdic+CCDMDc7HA0kzEnMYREdCsyXxl+ftRMAk
# DATA FMGp3+U+5NqcnniFkTJ/ROcdtLIVXrlxLXZocsROzgoHKlkleSj7RZ8EvtKusUHPyGEAUClKbK8VV5ld+DICwDrPBH3DATTk1CXM
# DATA 0pe2ZnuK2dp2Ut+7xB0zVBd4hktmsEJ1ya4Uhl9afutB9JHOvlpsSDDxEyEGEJ4IqWJGAI6LDaT8GTzLCHs6iIukmPnZ9o+Tqu7g
# DATA 30negCd8D09ZAPEXe4LFDZFwghAJol4HdJ92RkVHUswfTRdkaPopftkjMU+sBdXhRVkog3MkcC3YQPW542bjW4ct1UG0ZhjkwZ2y
# DATA LP30wFj6+ef8pGmWef+Jpl4MNVe4OxxUHeOWThPlOqTPtqEX+o/bGXhC13FTwmwuj0TpaHMV88qbzeF/iO2TXWpjepNbOEee9pXu
# DATA 9bTVAw68naDaw8obJ0773Ai6LmIyc/xXuZHbruExzn1Oj8ELIZOrXSO/gIHA5O0XcWKzGG1+dBEM8z/jyRWNuwIsE6bbtcWaC0rt
# DATA zgJbq0VE2fX8CXnZMoYaexpPIZnTZ41PlZZPsILQGc9iTGLce5CD23a5893MvCvZcbbddxhfVcsFvNMRKJkc7AUXAoU4X4M3e5/E
# DATA OhGzMfOyOToi/Gz/OzJwRADzge7QWZrEKJ9yAFCY8BlWnzUxkKvJ5EkFcpUk2AWJ1YVC712kMf7HgRnrGfhwbEMfCNWei58ih8GP
# DATA 2mOem3vDAfhSjYkxLYJICo88l5nFwapShu/eN+BJilefP2gziKbTIXQ0K5GYTR+AykcIMkOfhRJkgQ58lx0OgkznIJ0BIhFIVC5n
# DATA 4tLRYNCR4U49nmpZbdfj/SLmKtyI84WO/q8aNlq8ZzhsVJTbLdoP3Qwtxf2HPUzZ2GsN8pP+KDR+25jP6YN+d3yqrhvjTjU6G6CK
# DATA KT3o9NpkLuNO1+18g2jo53WqJ+7QhGl7qdB1prfmU+QIX0oXl7ietnWX/GgHXCpHe7LubVFbI8d/TFyyEQ2D98REP0idhzcPoTEn
# DATA uWxRaY0m+qdqyv2OxHAF+VfZurIUJin/Utdgc8xZQFUQlPKlHGbdrJVnkrO6vjDT8dIDl30zWVsKNI1atu7Bxh12DrVDKJzh/oOM
# DATA 80jCxmbFvXTBdwOdnnnmjYmJXKOfOnpN2iwX90rFm3GEmY4tkw+d6DJX94WfXU5KS5VycikprSVVEfzgeTmYaLKllOzgypkxnH7Y
# DATA ZjCEVDxdKmYw2jFF+ckEnkYLrquSg+08ah0TIqnUURta4M711GNuFYYyejRxMiv4vB4CKUtlQVfNbpi9jguFiKlpiazPUtdlqKsM
# DATA VVRLD4LH5bfoxVv11mn76tpHreHp1TV4SPfEsQfKZGZHIY9qkHyjL6pYWKvBS3/9xwMGIi6Zyt1suOa5nfqvlB6fHA5rnb7JI7XI
# DATA Xl36V7jX5NpoCoC68ebU7JRu2gyUUCoa/oaN+UgYSFxaDN3t0IVtwfOZOTceZ9oHjf6oDob9R2fezyoL9UPbQc1ybwtd3YyHGzu9
# DATA TYLdaNDE5vaqQQcLikadzxEj7oBjebY7mDJUd9R1gwzfLmLrNP+OYHwMFYKWYsMpibpc6c3VNtJcFL6if12zmF0s0odYxyrR3kZL
# DATA ek3hPQUcjdNLp28T+9DYIjWPGDN04B8sg3JmF5lEOSatHB30/Bsw9yENmFMysdPyW64nC+ggb5TKTtLppgVHG960br12po6myedd
# DATA /J1uX13VBv1Dc9xWBwRJxLC9ViMByshFQrmnO8BrJYLuiZ5no8jVPYm8s6cwDtkgV8LwQwHHMH79j6pmv8os+RmrrCPKVQRe4Q6q
# DATA MJ5FLhfaoewd5vsB+mNX7LpdlzaAWaJTMDGxD3WpVDMmhpoPOr0e2qOjW0pIu5lWh7DLBT/HzVUwSInz2ovhN6ie7c8zWv1mvrhY
# DATA e439WHgoWBgPj58psGP7TSG0cqk4ttd2D1FPy+oKlGGAuMKY4UHFTq87s2/03IQ+8NjtK34SavGo5XrEYX2uDVPYajmyiy6+k6Yf
# DATA Ge6fH2U15845Yl82ptdOxkRLo9lGT/BuJCOeZAX0XW2NBy1/yIVvxf1yhVuyuQgYa43dEWpKj5M7ceBxryNlvS377qGR+kzZSEhT
# DATA onaGihD3dkc8gZm3pP7GPJddUHdnZZO3BtzlwmHVpeuTkCmdI75iru0a64AzsRfal15fqPddOsb2GvSHx5SoxOyvGkthLqjL9K2u
# DATA 6+5EBHX1shy6vftH5ELHg0M+Kwat7AQ2UK8ibvJKKEfi50xMKRxGJeBCQmYqddBROCOOgKA8JZfKx8D3sRLCZRBL4aAqAWcTMmtu
# DATA e653AsXsf0ktEi9VFPXKM+TtC+1pMEujIv8GOF2qBt/nVT1/U8YSBkkNWx1YkXvc7PvcKmEpi+uriydj+2irbPaYte2/sqNxPe7q
# DATA +pi+4ymADyvinETGJfWWd4rnbqAgjG0DsPYy8m0sGoFJT1fFGGpiKqmp1piYcWTxWzeN4GKZb7UuGImqXaXqoikJTOeJg3d9MXjf
# DATA Qkz5lgqbjGtNo6gF4gHPsAXfASpB6jlwXAh9gTsXYHlE/Sw0XlC3W/LcewIvh5mw+uieE8SwvvglRrKpZPIGY5bfWChMxuAjm60I
# DATA TcFzLKlfCJPUNqVTcpfv0k+TUBgRpoFBvVWkHCe1Y3PBOIf76uAsyVrDbod4LKHFOd/RWattVdcntMcByPCtkSA4dqDyzmkGX50i
# DATA d5yftNr9hy7ebC2EWXD9Rhf/I71GF2f4jOo+/0/pMjrHntMDEKdRswiez+hizGPUhSW1oUnEhdQ9DTUVIOzWVY/A7rrwBjE3rXoA
# DATA 3WDECvsgiU9yvwcyWNfP8BDbGo62QH3o9sfUV9wjXv6w/oQJMKF440XtQSqx04qV60DFpWiijPEoEpD779pP0Aqq/sbJ1fYrfnax
# DATA XaHH99JIL0LQI4Zul2GIJIayfBenADyoC9F1ig2e4h0SIgnZRe3HprCpIFbrnxM4Qq53vAQVASwGEHM1AzwU1w0piurEW+cbCxOn
# DATA GD5lChCEGwH41B2Az/vVo/AQDnsX9YQgCj21hIcnYgnsRoILm4olevMbi5bxmiuZk1aklLZgK7imGK9s+uonfo5hNGnPqEt08hRG
# DATA 00vlD5mSO8TzKFdOfFNI2nUC/+K8cXD/fQFPf6/i575hHswD0qRHBinXSfrhewz32tmjiuYEMzINtjRC9UzYnFg2nDeTa5cwBw79
# DATA Z4pjuIGNIpfvZy9+rnLA/pbHCg/c9LXkgoPGmwhKjsqdUXd7WUlUOop6EqbMkAx1OAlY8pQtKkv9q0tLk8KBe6gd0CelEiUUb29K
# DATA bFDvSsLeFI3AAb8c8SOO5tSoqPRUxakm7IgXWnKt34CabKcJtU1nu6YcieuJVDiZ5kphc6JNdS8ZQDq+l6xMoISfDuxuw0mVMZPm
# DATA KQeumFmDvCgtS0DdEAXLSFGPOfKhvVTHz8lfvBWcaLECb0rDy29okgzSGXLzeYK0JsH0XmdKKmU08tYQlY2UM5XR3KlSqy6c/Vqy
# DATA QQnEkFmAz3ICfSdPsG5bIK0HCNhBjQhHQR7do1ocZj3kt2Z5t9tnIc6HCoL2tyJx+dKWz6sqxP9yUCKE+p/fP1/zUt+af1Lc698K
# DATA MZb0Xxv0D+w2J226k/jKPmHxat1zZxECVIopObw38kCELLbFhikgjQbDGLjDYpVWu5OT9FuysO0t3aYmKIJpr7hd3Mw2mr22F8TN
# DATA C1ZMV8SGIPzkbBOCVvl7bqAXsjxomsSNinJFygRX/L+EGcIJ4tTzQpdQMZl/8sh3ILW9MCi4FX9iEtsX8cu/1FoX6moTz1JJfsgN
# DATA 0B9+yKDVrrJwfvNJTapADZ9BcIpqBKWkow7UHZAepItpgS+/lfU+oZljWKVnhUm+CjmmatVccwUIqPhgX5u55YHwpXPOC18GTb4z
# DATA fWirit8wHq2SmozFZGBNoZ9pnKivo7LkxxYQNQeulH1F3/Rk5c4UEzSvAzb7NLFUgLOnOKJKYVyNOCTvfLmcZbwFcBnqKOrXNjpu
# DATA XKekFEHhYO2qMeWEqet6wJ/b0MYodH5M5/kXVuCMJIDwtKGkm3R6zC0039v4QeQY/I94w09Z1Yy5bblJECPtehzNwDlBBZ22BBbA
# DATA ZoMsqh3wgbIz2T+ZaWhdkRUPJsBzUxbMW8cVoJ5opzsjDLJbMv+9l262gQlzK3bk7zocGa5jn7j+0bBlIQXs7U+mZL+uu3c8Svad
# DATA rf6Qw24G8IcBYCL396272wQRvQL/S10/V6pAbkLoQi+Hc3aqnaXiV6I4sjouUhUX3IARRtJUeyJGAUpsdvNPuj8FlP1Ct6DlbyLo
# DATA KMX+Jh4SexgvNRekYSF4uhCj1BM6mB3WPowxqKuYN4yIxeh9iD/PS4fzzWR59sTVXeJXjoN8kT+G64cxKQZmmwrHVoqRU4b3CrYb
# DATA Pg7Y5dIUB9DyywJvebQ4AmIY9i72xTRUw8Bd6WWRKqM4aN8RTuV/lP/vy8KO6kwtLoMb5txmfeyX6GGgzYT/9PzXlUQw1qJqTwfe
# DATA 6TuADhTfZTrortNWEf6eEbn62rOy4HyVqPY58fosF3Dtul51ypvH1peWrArfa3pX2CeCAHTJ43SsP7fsQsFWUWw8Y/KZrtRf4jDO
# DATA BDS9wPGPX/4M8z11pxu/lSm8qqOIGPZHwAix3yIcsrqqYg9+cMAy/MEmV4szIwFDXsgHk+K69yxmhGgkCuPIrMinxQxLOaa/CfGs
# DATA I4clCo45M3J5j2zfNSs8ppEi6UMnmQbqEcyYCkruRxu0EZsitaM6Sy8EiWpsgz+iEz1iIhvv9P4FBqjsd7hwakDsliHrXDFeGro/
# DATA 6nZWKy6cEFQcU1yR+Va+vODcn1+6BI8qyaVLuoZJmFK94hxHB0ELvi5BXwdd8vM/gSuEWQ78q4n7zWVVc8OlqrJoG+7jySqpJ8r6
# DATA mecPOeE4o+/lNcYuO8kelVZXygs6KQLxXTG8Pu8L2OJbd3d239ne2Glure/sfHB3+yZp/rkhL3rCKnxvZ2Obgiis21K/vPm2+8qv
# DATA xQMXPLLu2friovpRP1fdmPyVod7tg/qVtdWVxeLav799985uc+POzebNu7fXNzF8Pz0ZjQY51I1bzaxIurV+Z+OWKabf+FXu3Hu7
# DATA uXXv7VubN0xhh8MaD7t5yVlVs/J4tPau1VHKeveDzZvQs/W3b21A7za+v37vFi4NsB/jLBzI7Y3d7c0bZq5b7dMOOZmoF7hi0ZVd
# DATA WSsHtX2w8fa7d+++Jxui+e7G+k2qNrovRFMPBxUjF2UzaxbaPaK84ULuedAajbJhjwLwfogTP8xqBE+d4ckvU9Rco3bptdRl6FTe
# DATA SPm8Qr1Aa2TttkdGpXv4yfjAlJfEfs16EhAYVdlRt3WcN6jKKYltqf7LDQJYhRpCcnWZXtnEAT8RYkAIEEgLeIIp4vMgU555/ENJ
# DATA y/LKDYCkxEgK/tXPlYS/X03vD+/3EPf11Qv5+xFgqVZ4XEf3HkkTJUpRc8NKdikbkh2B2vEPtjEKS+fYdAatM7Row+DQDFHDv9Gq
# DATA lWdX12oHV9fEyqamReFBcaSR40EdyQonddNN+2HZhc+Rd3sfCsMgHlqtG9lwtJWd4sn50cPR1vgA6PZ7AlUPPbFe4094g798JF12
# DATA h30f1529YB2jQ8m8qCS7ZwP+M1gVe2I/R5WfOEASeLHKvfiYMguwStAgyz1GKBmEjP2EPI1/8vwZKatZb0sQTs/iCU9lZx69qhmb
# DATA xjnvt8n9nulQIz0XRFfY06/CHt7ZuPX9nd2N9VvNd3d3t3boS1jSN9bWVheoqvUbt6G+9d134Wm6+KA1XOx2Dha1JLvYOjzNqg+z
# DATA g2G/P0rtQ0EyGBpjQABrl9wwVURCw5WoZofwzzBN0wXYCHtJdSeJNDEc9xaptlreP/ww2b+Ohj/GMMEHQNYar71Wgks6WURhYLGX
# DATA jRbHvc4jfdJeYTvOUZL+bzme8ldfe00+fDX5KIH7ZZBUN34Mw6NW9mr7+Pa111KrIer8aVKtzu6gKKwX4P9nj7LDZFF8soi3IkfH
# DATA Wn6SUPmkeozYntlpH6SDo6Pr6QJMxb49izi9TcoNXvLRZLRqbVjyPJjR0cxZFyTDIFrDf701xcfDfmpwbRDmgmFt5NugWXke+k0H
# DATA rarpl98BhEdJvQhSC1lfkAUkTvh+S14c6LbxGIXtmKMzburq0rImgwrXTOo//RCrJz+Epf7rV65UEuqKmw/9NBu1EL8ORqy+Y38F
# DATA Nb6TVg630rDUR/0tkKyM8YNJvFUfo28Dgg+/AtIiSdFYiKfBLqLdH5ZWVuYdtGgF0ET22Bs/PJgxA4cn0GSJBq8slQ9bnRFvAeKn
# DATA SiqUtXOa9cejxsqSdAzvNDsQ00mLTRAZwCzcJtAiVnABbW+3uiBnWpplqkT7UeItKbpmVQErnC2cZ6+NrHuEjsFdKkcNxUhaQYOx
# DATA oq7xEktH0ZNCLt7q+E16ooF34OrpHKEUkU1JNkiwIFAyX0SHgMMTqKA2gCtKK+hNLcFJwq4uJd9zynhuRt9rJMury0uvr8x9lGx/
# DATA o/Ay4p21UzUQYDpYl1KjoILF6o1xYBE9fNY6Eq5OJRCv4v/e3nhn805yY2N7d/P7mzfWdzfoae3SW/QvsPvBu7SimiT2ccdZP2wm
# DATA GPBvwuEEgxF1m2XpU7aoRwOlwkBPHrgIauKZlOfd2tbG7SYOuznqA+e/TX+XsBMgHZTLtXbnOMvVFFCvibfFL+FSRscEQehpyku4
# DATA 1cgDAIm8NZ1lp4aaQIcRv5t8xPW9v7G9+f0fNP/mytIbQOphymCT33gXhBrnSxA1OqfjUyuNOH67e2tHQoHwzwfLzRWJcmm1Yc/h
# DATA JkZiUINbqz9Cv90S3i9CH5i6nKAZmAkEksGg+Pd0ZW6clDDMqBLAj/fqHlTqKOZlgxgXwgmoaYTx9dChqN8rldLllddrS/D/llPN
# DATA nhtyBjNQWkEQjkel2nJFd6vqdxnTgrdyYBAfFjjLYCfUtD4ctgZN7lEJvmBDRDZsKqLR0FIj1gkc2XhYpMEwd4yz1/gTpIODLBvS
# DATA Njvo9FpD2AX94alw2Xq/4bWjNm5xM256D0aX/Rg9gx2cP/SswDi4n6nETDZkL2yXKpMLStzxSVoubE0NIc/wVuiWjtJ3NnaBCOJJ
# DATA XFyuLaPU8y5MUz05V7M1wWc39NLWk8MuOkuheAT/h9krSeYol6fN5MrSEhLDDmm/uQtAhB+UriyvKEtFeW95H/fo2tLS9Nniy4QR
# DATA iBzxToubIjjc3RGpwZYgNtGR0hchjHiV545PpXsT0WHALZp3s2xQqq2YSCC3IC+oS97sZPCymh8TTv8fEgtB+GtOLIxSCkbp7d7Y
# DATA Iucm5NtrPwI2llCOgDBVuMlyWTK3/FFQ/ZHIfqZyt4QUF20b/86pu5BdIXa3ygYdxYkoEQINiiWj0Mk76MEFbYqv1CU8X8IGNEeH
# DATA A9r95DQm/Eaz2+8P0B2M4/8qCTI2TTTv4PXrBAXOUs6Nunmz1W4Pszxnh5QUJY36bKkF6GpCBqkmKhz7h/2uCafTA4pnnXG1CLqw
# DATA I0RHBsvctHw7iy3SW+WI4j5xtZLz2CcT5XwdeLRYViwV2PYzYiW+8m/XbxyTlTOlSmsM/Vgior1UV3IsTiFsvqN0rw7XgvPUYQ+D
# DATA eUBRw5liHR/rbBvrELpdEmbxyFwk9YKpob7ofdIl7D6Um+XAHKWcRIgen0sDk+sokuLlJw/Is9XugIoxZc7gAjXrb/j6mbMh1mBr
# DATA tZ7a/yZvTg1JAEjJqVX+eNwijfURCLDKqP4avsGrxxDwcnJ+rgTXtZXl68lEez5AcTyV/M3fX0p+eG53ZALtvVWqs+dr+a3XYhWh
# DATA GoG5dD7YND9aSLOPvGP8D7eGYUTg3FxbmpIFhaQrCWp9pnVwjxNKb/IUsxA6qYAk9PUz4bD5WKh71joSrfHopD/sjM6s+SeWVvdq
# DATA bW2VbTdHqZldfShSS2LRczHEteGdAJO3YG0YddKuLfk7xi5Fx66giPA3pF3OSZVhqyjW1tauL8ACLcxoPdacUz/NgxlvYdvnZk9O
# DATA qMo+m3CSv09+uHi/9jDrdqsE8MTqKxC2ut2sd5wtumDbr6meshkcCPO5qz+RHjjH82yQkYJ4EU5Lp2cV6OStA4xjYMENemq9HCHj
# DATA Rt6Jr42HnaSxtrTGL+V86AEsWvt+delaokwe53rLTF4bZj8eZ6hvGHboXODMm7Mh5i3ZFpcTd1ech2SGZhAom7648oSkgtqK/Lsq
# DATA 6wBFhhk50J4AcQVO9cNMD3LGBoET7G2Qc78DBTvAX2rshS1wR25mqNmVsU3/rS+baAko+How7DyA1+63M6YHV2pl5nzgJlsc58NF
# DATA mL5hxgzE4snotMvvYZX7FH9jPsmQgWwSZD3smmQR/lOzPmi3mycg08Ck/k31BsvJVVRdV++yBQv4jbzXOTpKWt2HrbM8+GoboReH
# DATA 2bC61e92Ds9Q3dg5HElMUPXhSdarHg77eS5PnGr0rv3h3yeLj3AC0O9+0T5Vh90Own6A+NU86LfPWFexZA7G8XBw2GTlAQtssOuX
# DATA cu89ihDT3iMvTX/BQZnGrlEXiV2LHz4Yxf37tdJbr1gEhC6idtY7w4jJ6/Hz6p1u/M8in3E5nng6FxbYTrm59f7V5p2N3Q/ubr+H
# DATA N5juYrMzeHC1maE5NE/twjfu3vn+5jtoC6a20zbsTvITTQ+GnTYD6WU9Ij5QxRq8EDbYeooJ04lttqto9geUsOrc9tbrZSP0Yqlx
# DATA 3bVjOCqw4qS5VBWlvdYonUhVGqvn3HWBw7JVGQ18sowfuEmqaLzC/StXUdsej1mmsP/tinKxtSMl5nAGlaFYvpk2RrJ6y66MBWir
# DATA qlAA/cZswubWg6t1zofGkQnK/POMExtTtmnJuyIpA7SDNPuKeV6b0IPINkGfUemIFeaKqmwOWlAv98Jv9z2Mqf5AOXiq71nZau+I
# DATA SL7YUqw0bjzZgpxqSX6Q75hT3t6eGpTI4FDa/5vy7VXzLe7lSNFHyEu2ujwC9x2lbKZ3sSa98c328LS3Nw9+OY1VLPMdOMXOPGYV
# DATA PmZcN/71J9SupxAIcQ7MA4YPs8PkWC0d/RmdGRXgQ1munVlSaaWkwOUkbaIGIdyEnGBqdrFodIKcsWeUv4NnvCrn59lsYdXWXhUE
# DATA oT/VUbVFMHuxjBY6I2FRRgs8Nd+F2/Bs8DWnVdkKtLN8l2PyIiMSW+TnypNv1+HJPp7cw/NsqYgQfKggUkRc25+SDgqN5y9+KphR
# DATA hCo1y+sVBMcWOoH68LyarpcLEl6rD6NefVat7MJIEqPluqgKOORRf2WJmKYmqGpS3EoqN1LKbU38KJ9oz73b6CI3kpgUw7y3Ju7O
# DATA nbroFsnP8sNRiI0sj4MrJOJtySULXStNA5R8nALLw9zjKg2FlA48X9H5xIvBhf1xn8j3fYpNu1+rXb5fU9KbkF5ybSIN0mioYOuR
# DATA Si6lMX1x6E0l3VHuVOVpx4tPkKyEJC3Sow8dwim1m58rWLuPKxAfO0lRcJR0fxUzYG3r0APMmk08AhihGFDuuBo9OLIhE3I+IZQg
# DATA 1Y/cQiqkZZc3MV/jjtKgOJegeg6LuBR+pa7Zoq+PHzanVxCeSVUeIaxGtO115d9LliLJfv0+mA+D3kEF8Zm9wFn/velPYdicuk5j
# DATA vBFPz56ZWHSvRXPackXXPOUze0atL/2hhjWoDcm+43qdpmxLQ0ijc6buBUcIUJ8YGSBoP8ZTE+qGGlY9WULHEGug8GSy4PgxR5h6
# DATA 8X1W7cy41kPHRn1i0f8/wkwtRPZtvLHojmJOCvMzw7Z6TOp+shWRKhS4qE/YskQofwS6om7yGMkK09XsmXsap1N1bKHozomtXjjo
# DATA iicNBlJ02Yo4nS5oaWclvEKc6Yp/VypgQoTbI6JrxauF7GONXXCd20KPetoay9o6HTcdUPuMBeO6l1Gbg0c8lsnxkQ9FdszF0u0c
# DATA n4yUaFCR66qJ6q2GxK+Tqx48J3c9/G4Re4CxFOwQRxgNqnA2OhQ3ukV+K1hIMhXYgf54NBiPSq3h8Ri9/O3Y7cBrQGKGOIJOftSG
# DATA 4575GjHJBjDKrMn1ik0RFbvqT3EgWL5ieRf75l6r+l0uv/FogEm+Z/Bm5lShDfYzl2Pmg4Yiku4uupe4qHYyJloptIp/h+2pXDbS
# DATA Zj5qwzhrqCgclMoLeoF4D5RIzj5qYVAzclFBrlVrqySLiS4Nf0Nxn/d1YTqnjDEeFMtt0dBMQyB/1sQTPByjRhNiXyZ3lMJPhgNN
# DATA HfZRsYoCKaXaRRqRtrqMFSnXTjmqUYpwhJSx8adssX/+9LoaGXN9TspLI8o+bA3brB+SHqvWzTt14GFBydxtuXrLedtLOwNy5f0R
# DATA /Zf0ElScwvdO+g/t4Sg/Pl3fHv1FE8F/IeXjl5TZZKx8/drZA3GptB5SujKofozYgbm4/+lfDvQDV1qonrMnr2izyCC4Kksh4HXc
# DATA si3qpW3wuz0axr6/iYsTwtbqf1XFFEbLVzALla7v5QW73yd0N/+E/DH+AXm7F59EB6Y0BXNu5aIOFezUsBMw7VO6Ya259p4o84EZ
# DATA tmBm3uCtYe1pVrixiBaOoXWIdLoJ3/IAVtLiGd1er1Lq049f/JyAen/iKzh6GWv7SFqshbREN9ZYMQLY58lNus6sPs93aBPxqK8k
# DATA 4rtH0wDHkK/H1ELkwvNYRXewFvKv6fl5bYesTjVx7ptMEMCrtHKtggzqUjmIJvKD3O1GJJo4aA+O/HDE9VaS1VUUxG0iZqXfUvv9
# DATA hw/eKt1vXy7fr9n/QG1CYWTAYUoIrguT0rhJ1+h57Rg2zQC5JfTkkrkqWuUqpYBm3aG/vLJOG2iKy5KVa5fRc0nhP63UVldry5eN
# DATA ct7iXWL3kvj6O4TU/sS6WpzhCtPDGsHB1RGewJy13aQlL96+0n39UXAiryd31ndlz/0O9zmqBMhXizkA+KVYMmK6pmzPSGePgNl5
# DATA CNdKVaVkYhrdO5IhxM9t8XDUh4nUF2gbv1BDgIdPXUXIU404fqFDJ+5gUXCoKcpq/S3ec/qyNAdIeGr8s5tHzuodtG9PEDaetFro
# DATA lJpbOFGihaYGojaf2FUdbb3Ty9EzNOU0DXBF2+gLGi/F1ewXJCgpMh6JrXkOw9FNNhzNMBdtkPSHO8K1+Mw2FukvfTtTWHRzqkHo
# DATA IklT5MdLVKOWiaop2GP/fzYoTeFkCk0CjomHvVOfUmjdEzy6VPwZ3tgaQeMlsJCvJ071FmHQtgeVqYKx5RFSUAnAfhI4nGKTrjOe
# DATA iIymRDAoMCYIDSkimANbPh71cfb4ju0fHaUFhmYihcjxfUWeInCF9tQswFcUjUjU8FPkQzAi8Sc2TPzn5NIWCS70kH9ieMAS0OIk
# DATA g64kl6bny9rbL1uRPTRmvBxwgPVQ8prPJUBcG3xY7WgAa0RjEf/uJfqhfZAj1Sk1wQ07MUHEQVyrEXSsaSV5Lztjl3GMHCDfH8eZ
# DATA 0UxiL42FtoZNogt3KeMqXQtMxi2GnwjytJGtfw6b7LdkZtAzeT0pBiePnygGY9WZLXnOWzlHpXwnfUxtjPreqCTNIdOerMP5qU9H
# DATA sGMDs2eXfPELdI/loJ0zUoZAF4NdFPdJYZJyBOTtpBTDBtWmdA2OpgNKUh3b0khXl5aW2Oz+6KyhwZIooo992qm0j05RAK3mPSa3
# DATA e2hhmVqgswCkv0mgBcq7nsN/9VM+CfSQXG0p3DLVrtep/Y6rX1tbVU87vYP+uNeWF9f4zSX7E9+3X0cuxh38O0deVwyZtbtkRyvG
# DATA AzFx/z6RnSEBc4b6uoFkduCl077jql9yE7UyCg+Zh5zuvtKY0blfkzcRhZVzugbL45i07pjJwXNCnvNq8E35mChi9lCdxfg2hxr1
# DATA vv6uhlKIkeT22Yt01VYC6/hFVqywS5G4RJNQ6XPKePaUtSrfSndN1zTAzB5FncRyK0nEk39+Iyc3TGSDSZi4Cc7CtBp1spdIlBe/
# DATA SNa3NivO+jxDQAsGIn2c/M2wdWawFr6W3EsSgkJICxaa6PRTGAVEKEjcNmfAjMikJuWAJVrr/egcTHvxEx3iHOl/eLSuLU3treks
# DATA FJynYwURDnNuNN7whRtPj4yzI1ggKbMjlv7Mk19Lnv+znx/J8R2TKA7cqfo41qwEXe5dGcnM7YP4qnQp1ComRwOhr7l+8/bmHReq
# DATA ZT56Z1KuRBh8g2cdoDp4ENXFENnFWDfd/vEx6yTOLd9k1E8w6jHKNAMFV3sOMsSjKrqBY6HVJUJswUdUFB5dScXHGvWCfZWdnLLd
# DATA 4+txr4vSYT7qDwZZm7Qr3DxmC+W/AtCkQhdllRJBQCTbNvrvJKhm3O2cdsRhuteX/p6nef8Ie7a8tHbtyutXoUMnrWHbPJhMJvOB
# DATA OoN8oZydeOjCBTaEF8x6DxgunkCyzZIuJhgZ+yAt70f1uxS82dhzotskjKhOnGT8swf97vgUQf4FMLPK4c7sWo/O9AZHk4H48/oi
# DATA rPIijGJRHhTU3M4w3C5v9nsNG+exfSCe6L024dlRJnhJHHsCB3R0cpZOHAhIxu+c/dEk2g1+fXiSAWt5no5ghyFgcnrj9s3qzrsb
# DATA t26REnw87CbVo3yHojvqi4vo999FphynbnmR66A0GWQTgDkhX/clUviJBZk2dc7olaNhh4CZrzIHOhw1B9mw02/zWchtLMuQpgRA
# DATA kgiLNMDwPoYbTDUBsWxQiDyCqE3xraUx2+rLb9SQ5X/JTcaeHSenFN/RSK8sr5wecG0KlQ/mePdvcZj3dm/gOpr9pXpoojYswNYp
# DATA zc2zgIPjZidHpftZUr2XvPbauQN9N0mqbefhzbcnwWKuzlrLlaVJ2YnHywvmmk+MHJz6G7WV2kq11R10etlfcdh/vZUtrbWuLK2s
# DATA Ztfah+3Do6utLHt97craymFr9Vq2nF0BevLGQat97dq17PWDlaODN944XFldObjaurp6sLKMprJ5z23RxIo1xvqebEpi/IFjh3/x
# DATA L46bRdMKo27xU6Dlp9kp7JnqgCKK+F0GR3KkjUgYpMP9wt9e1+QfitPxi8NpoQvj9ddf51dI3fCvpcIBFW8TgwZcPewSNm01n6M/
# DATA A7xs/rRdYoGGWyQQSsGUOiSOiKI6IFHiR/86GvdQzPc8d+33zMAVox4Wf0kRtSpm3X8ROJ9FPm0olgIdo4LXiAJ8bamCgbCTQhBm
# DATA xRvaggMbx9n59UthnzREW0xsoIeav2MUNof/esa8YhqF6M33bFDiwFl/P04LwjUKdy9zLY3zS5f42z3Fx9DeKwwbqMdiBiJX4BRK
# DATA b3+vqD5yhkec9sd5Hzt3MZYjWGHkPpajxzbOILzcRT/99JM0Qzh1aZx6pEcZGrFflevfjAf7vqhCioQPeLVcQzy50rDxpvKVyh51
# DATA RqVhrf/hW0v15XK5dkg28VLZKwGviuiXQ2WuzKIyyysRxmLFZSzkhkDag0cc0z156XAVwbEIpKHWmrmbeA5pj9gJl/WR9YKzwm8L
# DATA TgW/ra/Ulpdrb8jVGHAR79y9ufH2vXdwYKfj7qiDdnUEBVlCrkJ2XnoNw82xt0A+6qxUVH8ujtuDaWxFnAsOzsgN7CondSGUPXJh
# DATA pP4v6lcIvVeRGanipNYX8b/mmfhkLvK/tjXCalzl3jq3KqIkXV41fuIuHSB5zoFaJlFJYif7Un/iWnODmOqN/7KcmDGzCAOiqCWM
# DATA rDrr5Pf2LXcQyqhhneJInl+nEB3JuWUiOzCpkeKt9fI8rPDSDYeP1poYI9nLGCtTNgcwD2pbRCOR00oSfAPCa+581D9ezMcDXB0C
# DATA v491OaTcaI9axHlQ3FesG0L2Cr4+7A8znVUh9jmuo1tqP87akDIU1zC2j/YDZZevPaW7gEF6rPflUApS+3ZfQbkEIyPgveIlGXVz
# DATA PKtFF7wFXVREuehtfbm2ugzEy5Cu2P5cmMZ2x6BVp+00RiBiz2pDhxhWgPzV2ovid0eFiCJNJ30vOXcXrXX2EblghQ8fPlQVxvAV
# DATA sI/7kZgIX8kaCUSL7oPIrisGdPVBwzQttWt8WcI9+TYSW5m+zk5tFeS2CrdlJA068pBe9iv85VftZ7eiZEWR1FY8icLDCR5n3aYj
# DATA fsWkTNEFbdSdaKIQti5LwpJHZzwXj87C7nLKrHqijCVp/2Eva1s9JXcKtVjlOZWB4lhgc833ht08zAo0FbP+QmKhnefz3Gl5i8KO
# DATA xeXBfcNjD5j7aYfXqWAXAVLuIaAu78Mx/FnD/6yVymUvIiuaf1wdvqlSWDnCdTjjteFsG64lg81dCqq2wdpvxyBW5iKbbBDzSjlm
# DATA shkGnnpsuFjsXSi1LYVoCzjOcO79yQbY6dYYxxSrzGPlwuZdEF5sP2aLiaXXsPPC6UQcdoYiROEpmTgR+ZzULSjF5Ai7WeIMhngW
# DATA //qD3aaTpAJ/bG/c3OS/KDODnVsB/1YpE9IyOSVJGPe5m78Cyt3c3N64sat+BfknKrEEEvjQJLKBX07eGTdtkgI/IWG0CVccynFN
# DATA L7WOmy8vV6lx6zE/LbSxRs+E7UwuNbl51Oqh/+fL5MuzvGcvlDNP2Ykv4GLpO1rpbFEqijKK1hCNpDyEA0K5CgpyZqlU2j6ww9Qk
# DATA WnPnSkLwLgwQ81O7VLyEKhPtS+gk5A6uqHN7A04WikPSVXqkaHx3Z9bxZKqikjTpGTTnSY2LS3KrsG66KOd6cALCXGWeTrlsfLR/
# DATA xS7ffxSX76/IY/PjaIApxXjRhkAOMNHxXcqL85SA7+214WznlaR1NMJru9Xt9h/6vk7S2X63jaz8Q291uYayo6AoUXVlO8kKzg7U
# DATA UF+Ye7KDtYHPOQz6FcT6eThzLp//39r5DuZJUDvnmEVr4kgwRzaWPEI5Gcsh3NFwA2Tt0l7plI8Dei5iTKf83OmPh4f2g5sZelzT
# DATA ubSebn+QSjpfCm+RzJK3qTk4CeQ3qmaememcFqCpe8R/mCWQ39bs49kb9ruYuzA96PTaIvCS+buf12TepT8bt++s37i3s9vcvnuX
# DATA ziLZMrVAAr01dnKSibhyHFJKpgKTz129EldVy4+C+yMEy4xMXAX4LQUgq3HaccDqmUIjlg+4+r9I7mKAy+gkg/8bZnjelWV70G31
# DATA gB8V+UBaPG2dJQcZwsBl7Vqy8SCjTNec5E4qpJIUJds66HQJpkCyXnH+GnL5YOkWzj4ZEZANJISfUV9OXAdjFLwE27xGf2ou0WjW
# DATA bZ2QQhojxKLwwE5NMUzO2TB0XAni3M3Uh+dSl7RWU1WAqdgoyAH3nnm6um8HNESS7sUwM1RTeyv7av8QowHsxe5GkxmXu9ubGztz
# DATA 1pfTMVXOIFz1sicdD7MuHNsHlDmWipsTUFPvmqM+HyiVF9nO1o33l/9hJ2/O9S1dbY6rsM4sJb3CtUVHM/WAEuHl5Fe0wnGkbtTl
# DATA fWMvqZLUTQeiuteqHiHm7PnqCoZgurVhFLTU5Txepms4vgJ7aqH2w7UITzH90vvW2kVM6AM6ECPvlLL7M/YKorCIYvwFV81/h4/v
# DATA bTGCIHP/NmxWWAuyKtxoDdbbbfnr5rBPYcBbw84DkPrRV2bfudG8+9OklyTX27Au7zABnbEvGsU31ZNzSo3QGpRBVBtkQ9p8OHXo
# DATA 5N15BDWvg2QgyYJblNm95LGyCDIfEBqd4xTuGhelCBcBe8MXjvQL/zGXDf2yrppIQlA1YqGTqqKGrj75CFg3o2iezE8J7CZoKovb
# DATA qF64Daifhzlz7mCHWpS8uGDUSTHkT0wFdc3LIfsWP2UGDLNAe1gnDSNKWKJITCMqcEwpaKnKowVDZXcdr3/rtwVrCXctZ9Yh4hLL
# DATA f+5nW5rfM0+CYvV7nTwJd7FVjV9PrdU7PIlkMUMndycBSjJPwqUXn0qWOfY3JAO765ss1pzSBQXK8pyyo5dDnafYy7lOjcwcL4IC
# DATA OInVZRzKpTJApHumHuIMfAPSiU1aNWfqjdtmagUq47DbYgEwImlaudmVftn+1JIcSm3DWpeDcCrKcWyXICKB6BXWQ9wso9bwmDMU
# DATA 8l+23sUqWhsyEka6yEr2RVq3+Yyo3HVTldWCtC4VHuleFHM4lm5DRG4o6l+TUkkjcXICO7JIgDSi55U/Ls/QIii+Gu/pR6MS3+Qu
# DATA +6hX2g1pEs6aEPxoVeiBIF5Q2xxELf1wkak05ybty84XscsRMe0ChKTBodm8rQQ6gb6rx3nDkn22zGZUR5XLuadXAEHllWf00HmV
# DATA 3ETN/InzTEmR09J6FtW3E5mKUmwuXvE+ZEmWnJF4BqycOrGt7tRJcf3iCcdinwJ+c9oAuZcjB+NIp4UqkIIwtd8L0xehSpqa8W0q
# DATA e2khEHHUHq0XYGUGm9Wck8i2LReDZllKsshppCTkxDiruvbjZ3zqvKHH14uP4dp6onIXIWvMQSRfExCzP1F8JQjZpyuN8pkILw3/
# DATA x9Pnda1ssNwbiW33KqVxKQPrsC0btZNMslfiLiJVoL42yFAnf++lm21y95pqrqNkjPwc/yyT2W/ADkF74qZjSGtFs+VxAhsqCA/7
# DATA mICMhPe9CJmbcuHhZlK0uGHTOXfxo5dPQWn0PlU3kONCoHo5g25r8iYAVDgZ1kgLLmQbMtC5l5X56ZzJSj1RuiZFk3ldhCKi8xbv
# DATA obqM2CLtuBX21Mrtm4p1RWr9TB1W1RMHug3rAqYUznaOkJrtbAf34W5ruNk76uMNh/4xNfltgaw1yViVgRgqSStLaDWqJJjCD+Rf
# DATA G3OtP2qhcg06QskxpQT0rmkQ7VUtzYOzEc3YEi4dVllDR3EXs1geJm8my0sra5curdC+oGbg0dXkknoeIwE4RtFxSU9MXk8Mx87a
# DATA OanH8tZRllAch52Ohb+oFfYcM+JhRwzYGWaDwMQDjwoniAYUzqcq6DNs5OoDlMFUrEt6jR73xt1+7/i7aVhVXtR4PmgN86ywbUmQ
# DATA TIUSTokAtwunwgb5nZTHpOM0y3XaOR4qnozFKDLtH44sSaopLaFjT9Y6reijgKvTpOVsrOgNsooaeczJwC+Wl+B/0sdXX331bZyY
# DATA hLNfsO612z/uHMIuo83C0m/ycNghnJVOb9SnjUNR2xhH/gA7Dd3IalDZgsNtkuBlX7XqkBwSrWwkSws6laA6g3045SX8q3/wo4Ya
# DATA HrsLDT9KaaQdOKMN/xATPoBMi6e+zFSOxeA10zjsy+VGsuxCJrY42ytrBKmKGsngrPPylRBcy5v2RONxDb8GKbV1AHLseJSxqJrW
# DATA aiklgGwFCe/MDrrXo4PaC081oQgilgs2zN1Io1Cn0otOzkKyYkz0Y4ZuSvSEwSPZ3OUpvdKbuBcjOFhP2Bupn9O0MiSw/ehNaxcn
# DATA Vd4zRT2wyFxA1fRBSii6zu2GI/Wp2xZTi+F8li6x8jQ2jbbg5mlvo4LSVJKc5YetAVIA2GrtqDTmTpksXhSL2prCaRjJ93qaiTec
# DATA mspt71Ii6WUED8ieBDen9NISwiQgj5oLEEIkw/RMrR7TCTiT1qCKlq/Gzf0p/cDr9mQ86nQR9vzD5jhvHWdqNWtHaD/6nrNDLydX
# DATA 14quXwuiBk7H0VHnEBP+YDasD4nIApt1yti33oG26X5U/lS3slwHdF65V+Fo+BuBD7/AhlTJjOHLUzj/BhFT/e8vko1Hh91xToUx
# DATA 9yweoMEwe4AznbTH7HWgzn7OGCfIiaoLhN2MFiL5bLHLFWdl6S5IHx2kRNwZ1as+dTPq9N5LS9aZ0FnGl5eX2ZSy1L+6FEEzZ8Md
# DATA s/ZFW8/k+9Wl4+ftoIt5MC1rUQtkxA5aaOSzSnL1ypXVqwXpW4XeUC3FWVkLV/IhzNhoOO7harQL0tLyjNZwabISNRQvZ6al2iAj
# DATA U0FZqe8I9sdJKfI6rx3lZ73DkioHk9jrK+Q/jRQDN5h2UxicxbgeS3+sto1De+Fvdie14BsHqaV3JqcIFELloKD4RFkeq+J2GgVM
# DATA 3qL9iJWj6RxBfxv2282tDXqeDYf+c+F+OqcUMI4m6RaalQgjeVhaxrguVfzDTrdrFa9pBEXt4sbPSTKUSSZQICiiDYQO7lOABj2F
# DATA n3QxjSuOnsRCctqgf/Dowy7DLTge+uoo6ZK8jKFR01CtbeLhKVOuY+t1u9M67vXhqB/mjE6oCkNTfLiWr65eWyvX2hllRU7Ho6Pq
# DATA NQx/wK7kwD5yPs802iJW4reo/Y5VuYetzqikcLBXLPohtBKDNm70x13mrI46mAn8hPn+hHg8ewxG3+i9cVKN0DRaWXIN38ZNzol5
# DATA ld5o9UjogEune0YHy7p7rmtnB+uIAFGnUNe2QqqivoTSkt7oqHXqZkBttviBnBTl+oi+w9YoRfeGjXbtzUqb+xB1bfbesCC+B33c
# DATA NfG7rWBn2a+CNWRSk/dag/ykbx8K0pJC/8e9houazqD6XKhRQKNs9KWRp8rwjRPiYbKeCIiD2hanrQ9BXuQLE9EjKO0zs26U+7yT
# DATA 8S768RjYJajrMOsM0H1G6jvsn2SkLFRjqyXbMHeE/PJhlg2YVY6sfLd1Bv8FMtwfUz4FHgmjZpKCGZHjbeJqEDXVQJXubn+/wv6d
# DATA woTNCzKvDpfplAPwqTsjxEJDeIpfkaV+22wLJqXfs8R2BxVdOU61bZLbHvd6xAMFxrN/07jGGuKY8ocXqp+/ceyEAqhiqWMpZ4To
# DATA Xj8tginhQRjl575vFBUdrFWYlKH72laIP1FukaysLPDRQ2GjjVvXK7YuV7T3L+dEgtV7tm8LWOxLCjRWSDtRK6s3x4+nKfhTMxMR
# DATA mUBLAZYzmp03qeikunwGTDF+sKd0kbDLacr5oasWd1nyqd5KRvGLky8K2QK3Gq5vP+pNUDirfySQ98/mmD6jxwkm0XLyxWlqS8pJ
# DATA i2g65yzg0VwlNdZQmLbhLwTOOc2NyNxrD0BMJ4kKBYpxJz8hOpi0DnKkdt3suEV5W9HT3q3MbGe60Ji1WkQMBbxM4U+S0oRlyWvJ
# DATA nQyT8+YPyZeHqGWXsnPXfHlryq2v7fI0UOY0LKNa7HWhF+u/hokrHKP8s+jiWjad6+wMhah9X5O9TDArKfMm4cp+PAPuOq7BU6eI
# DATA lFHoS6X0kZdkDw2Pu/2DUnopLXs7FnV5yGEhGHgX16wUCLMKW9whWThvJfVGu324MOTlaRM5NWkAQer+MXnxD+Qd8Qd0hngSzuuz
# DATA 2KGZolLUWg0cNKw1J/+1RigqOJZQizSMpL61TQGWordwwL+ZYubjHfHkxS9e/FyZCWOOL7THaFOQs7RLkL0JoAF5sniwWGoWpkrn
# DATA 6FmkfQpiNHYK9SbTrUOmyeA/y5+pXCHO0nJUHmYKxXGY6bhgychToxvFsQ+q0EPkVaLfOGeGeTqUpfDgCISyBSOMypVOf5xjv6zH
# DATA QMlQrXIWnChiDZFjKJmabZ8Efh/XEfO7OV3vuHBT0tjwL+kyPGLDpKu06xxn+cgry0g/kdIFyUIUa3F1bUICBVY5/aB7NyFhaiu6
# DATA R9h4jILH2TeBvH7FXqNo+f6tEFYNmPkrxMALtjs6CVqTQdFUFHRL8FiL8G7x0bBFyD+Rx1WVLWbCMqFaNZ4fTlNKG/dg3Gt3EZRt
# DATA btdIu1evzN76i6gS4SktnNF/9qblqZqUbzj5ALOzz1S62Secbcm6pdCFg3wJcEJdPu/5Y8Ihx2p+Rs/UMlgghIj6RxU9Qac0k1Fa
# DATA sM+fuNkPnA7GN5g6obKVLDoMpwb/avIW9coxezx1qv51rjxTztz8k07ZAIMmDHd4IfRXLiN7E+o0TP2cGGxGl7UT/qFYSfo44NOI
# DATA I+lgdktLMY2uysmg/xDlvn6eY4ASslaHrSGbJXrZQ6syFhIsp8tka3zQBRaMWJ6HJ31oQYmbynTY6p0lonvBqIOapdHhWjqMu2rB
# DATA PiPri2jqtHFtxoK4esNMBPeK5QJhfyZROlaDlIyrIe7VFJ1VJ80m/Sm+86i7wFwvGZsM6r4FgmJqScsF00+6QWyvgr/uNrdv3r1z
# DATA 6wfJR/xLce76wZ27379769bdD9wtOYoRX602NU166Ut9JYr1Jeu07C9Z30E63yZI+iA9l+TSEVjueiBJ/knhQWIwH3T7Z6ccEUh1
# DATA SijfFFn2tDX8kAT/dFtVnPy/H/+aGBGV3dr49ONZU+waHLD7PUFWEewTFR9qJD4r92Cx06zOQeialHWWXTvFoWqKHWHc1eD4P5Ya
# DATA rTvSR3fH18q5jDghfOATLd6tof8d38M0uYxeXAhxlddabQYF4QNiDpFlmuacs2bdFqmQSV9Qct4JkkwsB1DYauxLgU7FrC/kV0WL
# DATA Dzvr+b+Q6xmuNuPN/4Rd0MJQUCz832EHIHjsz5R0Y90u6ju7fT8FFAEcSAoh8aKrIwD7XprQ1wFBsruhACD292O1wnXg5iiG2+ob
# DATA 8s/71Ao4nN4YkzE9oeV9J+ebfm6FM9N8XkZbSGKHfqE8Q5w7q6O+JrWVDLiqz9HT6x5IN11EuF5KSoxnma+JFcVqHWeAPqQTLH6J
# DATA iHRt3Wy1RCGD0y0Jpb6i1HQfs8JHQdg9DttFqLunQMDzpNptBUgp4ur+Ryj4W+QSoHH5hMZSSYy/JOU5wM5RtgMMDiW8OwkhekLb
# DATA 6WtOGK5ShT+rhQ2mvBcNCLP+BmWqZ1IpJ6Z6bHY0+yvimVCgYuVwLP8X5Zb4mtCbf+HFH5AXLFQZVshoSmFt2MmnvC39WAbYnGE9
# DATA w+wYxB2UH+KD5tOKVZCv7WE7eujgYcLqYxVxngwoxopsjULr8WiNYUWrBhkkfvD3I7FcBo6sEsHv07Bt1UErzx/2h+3a6BGhuVn4
# DATA QRUF9VNhdJ6KzGJFhDn8A0F23Lgvl7ixz08oIurTobFynFDtgEhSPVbQAzNdwm+I0b7sRlQjRVcNs/haqEjxUrFlqInr9I4bYkIr
# DATA O26oRJh93QrnEyE9A0gHdipkPODf37y1sYMzHDC7ZrjW5RKxjpDRnczU7pDZWCuz4V4rulFcJ2AHyLunRJNO/rL3lSDe6bWzRzPu
# DATA nBe/qCDV+WliXNI12SL0/RghT9N9O4uh7GHanoxYoBAXHYsQiBlt445rDhy6U5taMGeLp0ygaFD82hJhlLXQvNCL71kOqZmM43BI
# DATA ccGfeCITTRUSdKcnvIqmCoetK4K+gbMO8/yYMEYfO7yb2RTEzBTUW3YXuTCZI12n6i6nmpkZc1I7mDasTFXqPucA/H2fD5vdu2Ke
# DATA KJxQnI7/5u4ivNLmnglB8vPUcMfk2e0NziaHtwu8joiCHGezevwbvp5pz/9jBG22LozMcTbXnpi+LyxYW29iggbm3Rz+BgmaiOwV
# DATA bszj+MxJlxNs2LXg7lwMAJngaq6JUKsSfe/VV1fcm2XmGQ5jsnj9o8dZFph3xLinABLa6axKrQ0QjOMCyz3Pfo8vK+/0WJ1zHXUz
# DATA 6sJDbg3RQnhdJN7V5uH+yBos/674VLK1fEzaKRpaQh89VUnBnj8LeUbVyvfCGt9cZKOWAJtWLy0KG437lAJ8XN4ymojs+bMKaqO0
# DATA 7o6/evb8C9bss9T0NKqVCzuLjJDMx7/PwY8yKK/sfiXET2M8OeMuIXroaX/MjeBU/lZK/kHHoTpJPkI29zeWwPFUJJgn0LfPKXkO
# DATA DpxzpogIQZKImSURCJUNH9h+pd2Mau+ATVDgAy9+WjN5uYkOoNpQ8ylWcj7hYRStiHMvtDEN98KqHAIElVNLDttDchY9pr9r65LC
# DATA foveaE0QnNhGswk8eLNZtr5EEb2pst6X0v4gG6owo8OTPupFGgLSiEBtxAujsrAviPijYauXY1ZXwglEHqcq7DZ9Y//NKIKYfB0D
# DATA CVSG5daQ2GpyGalKwHrVhphiBGZCUMK/jxmDmYlbSrlG8pMqHyVJ1dw5OrMeOCQLsQKDh4IAHzyXznPXxoNjleITYUk7o6qVHxqz
# DATA s6BW3XqkEKSrVh5aNFZZXhPUoKhOvcfKFcv2sRiKK4+uiacbG6pKB+zJKngtnY+/VOPgt85kjBCmUK+lAcUx665SrLKKUTlDRHdZ
# DATA tarida8XFVABlYUFlAvS1GaMzGhvZ48XL27DXERTW9E4bcWdPSUQxsL3vPDF72VjcYqgqX1BBPx8Sk1DcXDCIMjhcd5ApfrUscFO
# DATA m9YxDk81q1FY0jrTVSdau6C8OTdiLWukM3pKuxA+qxL+CnzYIqtaI6VN3eR0vFObJCza/p9eB6JKVk8ZVcZsu6Lsi/vWEHMvFdrM
# DATA ViT9h64Aod6LF4G+E0DO4FPKPTlnswoy82VnCC+TqkL9fIlKmGa7m6Nw1P5AKenTdPIUuTTm3IbOp3zu5+uly1sHXV5emkmE6Ho1
# DATA +03lRU1V1m9np/Hb2St1oZnGvDrFb9G0ZgRP8dmXsvQPlrZSwOOvmuZIDPAjXzUF7hf0EWOGelHNGm/ES2ZtfaaClMU+Rg8RwBCj
# DATA 9ihHddlTTlmfaXOaD2FMTW1ilxE4NsxxriCb/MDrWMZpQUYR4miwY6LdsjxLyl4iYMoaLInGHVaapahSStA2pO8mfzALi9MeDmNE
# DATA k8leacefoveYghuOL6LFTppFRDftpkYEzkv+Yk6vUpiOujsPytzp11VJgjWfo8cW01MPt1ZQo58QIA5343fNX2/LqIYJ51FZh8gS
# DATA 82GCEfKYgb8CUrB+65aLFeYYNFUyNRKNGQnEfj0w0Gfkju9jMOvjglPG/TXpYaX/0bQoDrqA0wkNbm1GEc1RwIng2ggGRpngcHTT
# DATA RtlmNDdBaJhvNtHVIpZgbk5q4C6iM3dyJs9gR1AMiJTi09Xrp9M3py0BmenlB018mXFkRs1gZkytzxdTLrTZBc6jCAhM+MQm8D38
# DATA vTwoC7H1ujjn1FpFlB8qdmD6MGOil3WnRMJDLkg0pgpxliJAitkxJaqYO+yLLKIrtVo5NnNobNSUF025kvPYJRhSTfohn5jbcXYm
# DATA IVOTWm5NLuQB7/VSeZ5BxbQE1h4tBBefOkSzDy928XjKAPus4IumvHBu5CmLWjTH0zvh6x9s6xJz1E43LkIHIooCn8YoH5SiA2yT
# DATA BGa7CFdEqptv59ETaU771gpOI+vPK57dytAZ85mJ/nE/la0YZqEzHSG5uhwhYCIBN2MbyIa2dkhG4D4/bWiVZNYIPIdgdoru9Abj
# DATA kYOjQx5IdWN8RTGUnXHrjt8jvYzzlBwhZ4jrFOpLMSFWUq+ibTZNYeVka6dSc+2guY7s1Obk9M63XX2RY9YxLVSvheeWO+BkF6Gi
# DATA VjdoMSrWEZR+zbDvI5bhjIlydanWWtDzJj+/EEnRquP6tN2jSpVmcQtWPp8oGVXJDXBzzxhroK+d3kMp3ZTS03oa0hD6IV/O6JbR
# DATA r/tcWAUzPhAukyoS25oXnUHJKuf3WV/X9FNd1mrnB3l1ptKGqJQckd6vx9PdoAAEA78ed8RD3l9bE61mbWzt/fmE5cJrUVs5pm4R
# DATA PrlQrDTtZGq+lzM28Q+GmQ/nFhVRM/ZLqLiq+1KGti2FWZTiTTpdLF+kA8qyMmcfVCreb7sbM9fKaWvmkmniOYfOYGbTxPRjk8Uu
# DATA 1xwPqpOkaH7FSqg0tQ+SvsuswSyGrXNKCYjzM4NMAH/X2Jush/JDacnKJdEk+tpsWmdMYovLQZ066ZKLTrrI2fCmuDpY4T3zgDRj
# DATA WPaX5NJJ2YzDqD3dkZo4QtCP0qCiEi46m01/ZrrKQbIuxtB1670OhrtyJaKIVAkO8WcppABuei1NfWM5rYwdweQMmCWRmY907quG
# DATA 14B6XkmcBF1WMed5OdADzUruBWIvZaShcg+zA7SDlwb+zQHT6Tho2pdH0aZn+3J4X6qLht6X5mIgdNpB+3KcSrA5R541BU7BIqIW
# DATA yYYdeWE3Q7eLTjZQYchZ3Wivb7+L7J3oPrMf2lnbKpFcacX7JVz42ZvmW7jL3So2EBxvC8PGOWHgjGrm4Feuvxy3oHwcHNEiSMUU
# DATA sGlzM3BK3aptllXKaZMGCv/nvzF+7uTcKune0Zn12fTcGQEQvKaks2S6tB7QBclxGyOzcRoS+yCaDVd9hVu2Trl6SuaeDEvx0dYZ
# DATA PpvocV2yX5Vjuu160hnADKPdpNYZaP5f68Jwq3Vgy1toE0WTRAi2C37AUGAQUFXvFwBU04cVStUT5ucpCh3y2TA4Hw/YLvAA9REc
# DATA TjQNfZxrsMKOioVe8tS5gLXOy8OprIZ1TzWWsnG1btHmSbhk4u9gIypFszxKufVA1rAqmS03LCxAu03aSs0mDb/ZxE3abMoEOPF+
# DATA 7Me1YMFshUBOiLdFOEz1aeyZOuP/7cXP4fD+lmNmCpwCZ0aQUHNAXyiDODJ+DFJhwWQR6NTOWT7KTjcedUalZWcQpfdxV1DvK8l7
# DATA 2Zn8hfDy8ufdHfmDEH7+eufunZsE4UVPy3Ys6yYpsShdV6d32B23FYIi5eDK60mPEDto/Mkw+xEDFnEMH4XzjrvdBBuofcfTV0ue
# DATA /5uJ9H3xGcP9CPyKDjiquAhAv+BIaYsuc+yRm6juxS8Qqe5Cq/Ff/vN/hf+Do3rQxesXzmJtcPadtIGIHVfX1uhf+J//79LV1VX9
# DATA Nz1fXl5aXvsvydKfYwLGGNwDzf8vuv6vvvoqnkYgsWzMV2HHFOarsgayjrODgKbDrJu1coRg4+j25dpK7Y2V2sLC7gnGD9gFKQFo
# DATA MjqBy4agLiU4jQCKO8eYLOUk6w4oBu4EaRCCqMLb/vj4ZIEKabks2b2xVWWE56OshQhqZEjH+HzTR1RS49OT1oMMepdhVAvards1
# DATA 6Fs2pND/NtzLB3gfIwpgr6+dEQ7tm4bgpB9lh2NGJUFUP2RLGWF1AVG+Z91rARFKd2eN5wRuNrvT6Z+JbDmxgYc/yv8Dzv/rV68s
# DATA ++d/ZWn1P8//n+N/6TjPhEtPry8swEHIR8l5sjXs5KetG90OaQP4VzKhYCo61qX0rwb0cPGQyqTl6/Ltjx6O7GLI0zzMDtiiU9Yt
# DATA 7Ny4u0Vp2+5SilBCmf67rLTHKddyOjl1lavA90XP6whICRyuBISoTG1BPI68z+viJ19cAOUFqGYfe3g07jFs0DAb53g7lob9h2VJ
# DATA MKcSmvcfJn/5l/hPTfLvOTgNdkMUcZNCaaM2w8+yRwOYoPURfdpDxuyjjxLnxZuUY/gm8v3lcvB9fgiSRV4DunqMwAdQCc+pevLR
# DATA Rw5jP9c3l5NlNSopKmxm7kbN1Tm7j9MpqQkZ0LMSfZ003oxWRb/LMNOThYUWInskesZB1nzQQYGmxLurQmlyVJJZtQaoJH1l8Yd7
# DATA S9U3WtWj/fNrk6r+e21SXdM/VuHFtTdaB/vOE/X38srktcXaKMtHJWwF5x9zyVgThzlc+kcqxe0rrGHEpDIpFubHau6+l6yulBHb
# DATA GHYGrpsAz272SPpX9xRfMPBdGw5Np4X57q4rpE/YN5I9fepOsssrX1YUzdBlMOFpq7UGnV08cXkN8fju9To/HoPwmDzEe7AOx5vG
# DATA O0km0vjiYrKd5WNom1I4Ji26sKsk2Ck8wIpyzcHmaI+eqRxymBUDh9NHHNVh9qB/KPfoUTLsHJ+M8ppeNt1h2Gav6POlnpbVCtPk
# DATA +1MpboAJ0ZLk8KTVO87a15VxmLgBnY3KAXvgOAEeKqc/6sJyYu0NM4OwoAVTSDjvOH1Ii+pWD3lv4ppVEnVq6+bQ4n9qvf7DEkYs
# DATA LS8ll5LVq1fgv9eurtE9h561dDTqyV6tVuMDJMGCztrsIgvV77aT42ELhsNC3mF/CCMf9DGrC2ZYRgTIMbBNsA6Eea6RImuwtshS
# DATA qNr6nBq6hbundagBIwkV21lk5ME6tE9HvNQ0RmGDYguq/p6LeFjzyCtRMPtK88F79xznfFKhlTiX2bMmbzJxllmINVxJNeQ4S+ey
# DATA ZHDnDXHZ6kR4EW+piwGT61ubVuxcpwWLeRutPEfdfn9IBJS3QnudElEhejml/16mxdQfQncKKPxbyTmibbZQx15HePpsksCGgoJB
# DATA S+rjsKFJOZlULHdaJEIVONOt7nEfDuzJKYzk3R30Y6E9NIXIfr8/3GSyFCW3CFfca5Pm0qa8wUN1oA67rc5pft0GXodu8VPEL4ZV
# DATA YF8JU4Vp6lx3H4+DDGAfBgBH4RDB76CqxUvJetLuHB0xrjNp/Qm/F0jOh7DjDVnFNFQ5kDE8i2oL15JLi8nEsbRJ32Dr8l9k0Oe7
# DATA HPcCvpArQN4T3WzY94B1A9L5+jZvJatR57wY+j/15NikX1F+rKtuj0afGHteHManrJOIBZezVY++o01tk/AkzrjfabdyB4h9rHHy
# DATA WMoV1x7D0gCRVkDkreHxA8683cC8BWp+eF64dgSBhHMDbMi5uykjM9lnzhKzCIwx8UWJed63alzV+6xnfavG7O5btXzQRbmuliL2
# DATA dvLWW5jK7M1G8jqe8UDBDFzsYITZq3E/ljRvTKhhrcFgkRT4PMR8UTHW8lF1cJyWa9ybreNy6TxqzYRB9Bg2cYc2Zl3PE1yEtZvr
# DATA u+tvr+9sNO9t36qAhP+onqxUZtSzy1Dktztd4I3rQHqaSwgg3Wl3M+/VKr8K6psgVcoPT7LTFo8cWi8VdatcyzPEON5qDVuwpRio
# DATA gb6FpYXpTSlC+BBpmtsSUlBMbQa7HbiBCIAKNW3LMyVZa3urKhrjwtH5HMhNcXQChqeDZKbzd8zoIIuErAiTt8QeVxoeiHJJnk0j
# DATA xPY8GeeHnXtv79zY3tza3bx7p7l7972NO8179zZvusXXt7bEQaISpHqYUt32xj3oMlVq1Kk15ChKzHHBOfJyVLDmn99KULb1KU2p
# DATA OoB0zIC61jKeyiIw5+df4CNChkTfBY2u8TMLT4fMc19SjmqDVxFgb8R10P/0/Ndk4YujTvpISTWK31Jz96gzukGeBskyXEvWSAWB
# DATA UMYqhPg1ctyj41RiaYdPOF7tfU6udm62QCW2GypKTp5cX/gz6H+a5vR/q6rg6fqf5StX13z97+rK6/+p//lz6X+3iI8ya6+8iym/
# DATA DapZ4dySRBGoTxwpK2uDBEZJEMWmhJTy6pr6hYog9Xc/XyAEevSh6nYOlBEKfRJUkWGm/kJjov5bJyJRT0bZ6QDlO65wPIQr6YDD
# DATA J1Wt6FiCl/WCrpqjIQQ+gl3ZyIuYPL1Zg3vUngfWVKGYmt933r5198Z7ZZPXEdFL25zUsY2YApLMizM7WlZMxoEnrFNEgef3Xooo
# DATA C+sQC9V2mps72xvvlGwkcQdaXOVPxcRAsUw5xjRZSjfvvL9+a/Om3CqIv+Fia3kQuwypphpCtlig/M+XaKrgAs/gaak8iWKdL73+
# DATA enlWj0xPmrfxtnp7o7m1vfn++u6GA8hPV5NMqEmEdMVPhKQdFRccB3peefqvk4eLnsgWiRZ2EtxYDgj0lhwfaCm6+oNwIWYsgsrk
# DATA wdu1FrhlSqfVNmbvHYYOVrK/9pgp7K4pqXrM4YmSZUJGoH7jIFaW1q5RCPD9+5TUyS6LwZj9Ybt0WEZ92Co+kp/ApS+vvM5RiPZX
# DATA 5Xmmg6OEiZui0uJnYqf8okBB6QhKBBSfHLpZqMlkTCgfmIokSh9Xzs7BI7NZOr90SVwdVPQqRZKEEcqT4OSa6lRG+Isn4YnPFlCe
# DATA 9Vtqru6sv7++eWv9becYq0BpDr61W73Db3ayESpwcrv9O150tV+bTk9A5MGGodTN4dDxmZCIUnrSz0khfzDstAkSIO2hz2bZyT1A
# DATA bbBC1O8tPGXnX0yagaca03/7M636F8vdk+6tV/+2Vf07xNI3fzZr1X2gX7BRJykr9i406RLBXjD5ZnsmKTr+1RcJb14jX2qoUdmi
# DATA 5LKlftjucXoyZIGQ39+6u03u0AzmoP2gbT8lq339J+ZuoX7Y55gDbSnuXPqoXlFdcJ9CFepWNaRBHUN4UyPJzV5vqIzgiSjMXZMZ
# DATA LIpbgeYAnuFvpZtTvxVCqfr943HG+Zjwx9GwdUzMhy4MV65ulZC5uTV6iZc/0IallyE57sBeaaix6Ihu2W3T6n53d3drR2re3vjf
# DATA 721ub9xMnVtH62yHZltXVNVA6be27769gWQM2CzWW6jE1SBMrI9HJ/2hyKT1JH0bBGogMwRJ54t/H6y/v9Fc39rkmwbEC3I8j5bS
# DATA MyEwqB8gDKrewayYkl7spX9TBenlYWvYztr4FzmNpXCeakvw/5bT6/GSW8M+UOv9RM8qSkue1hK3OjFo2B6PvXVAK0oS+jr+fYMh
# DATA 07oYtV7R+SZz1qAi9AELaPRdjf6L5a6hVhUkcqUaEtUaKdfzTOvXjjIkHDPmSGCrgXzKQBFEXxy+UxJ9YVOiLrrVrXM3+Adr4ciw
# DATA pRqu9T9U9iTZPxxr0zrEDrBeAdWuyOQ1lhDqZNz7MG/s7eMLJMPc7RIPh96SRUZVf9Bvn8Fk4ueXG/RaTFnXO0clfPrm2iXKq4P/
# DATA KZ87k3Y90i9VMfRswn2pDTAR6ttjVNjWkD8v0XMQhid6msk5rUE+aZxtW4rD20Pgg7micm3UZ70WcXPAzJnpYk/Rjz5Smlr6/Uqj
# DATA kfbJskyWOi5U00vqldYvrM+iU28NcUGfWbcKeDFRGQmS88MunEG1+Wg/4tgnCyXa3KVy4029mZWxu8HLRpR9sTXoLLIxfFEbw8vX
# DATA YeAl6b96qhxBcQSimi5HBqAxZ66rZsUAHrZaZCq3voXq88b6cNg6q3Vy+leQDfLyW8qwLv/W5F/4Fjr/ivsR1lOOddduEj7DcntL
# DATA +2+xRnzuHi+mlynkM7u3vXlDhTioykS7DgSnXCprlRWsi6+vsnRJ7BFpwcRojPTHCImotVNY6mt2fGTQ+8/5aVQzRZdDJYEyBLOI
# DATA eV44uxTrwkwDhAZv485SEitP9wVT5qutGsvXkcqQ/xKJDFDgICtJfIWRA0SAkUsH6AqHdFeUg5WwRMUSVChkSBu2hEGPpl2WW+vv
# DATA bDQ3b+N/Q36KRGsl+td2MxTsW8OzmypgpcRgJZj0VuVnpB1BQ66yCH7U7wKBdvI0qFAwflWWEHOlEsPoNdNhYcxYBUow+mnkPmjY
# DATA 7BPrSCP3L5Vy1Kgxlr0kK+Gks3oZxj1Is0K2sEjlxbIIi/8+ly1/Wqw/F5S6TUbSWAon2lwmr+o+QXVlh5SWGiMHqwJnT07ZvQdl
# DATA vTP3sMp9BWCIxfG/xCp5eDOB3z5DZPRzUiE4IwGBBhZ2WNIDMdJKeb7OC2Z+tcpwoNXqAKQPEnUygQu1Yf24F8WhakVzQM9hQWmD
# DATA pWYS5MhF50J5pmvHc9tF3cr1u6P/9F3Ri44s7vr1Gzc2dnaa34cTi+wt55okOZ3JDuoJDQIOZXwpIj7SIpCsbb5r4Xugx1kbdewP
# DATA UKJXc8Lax+tJftIasvdHwmlvgAKdWbl8kfpZbu+c+AsliAWT8TMOTSWZ9FwoKnGtB+Y7dvjTujWyNHLuoQANeLKgMthgXaZTSHIo
# DATA e1leUvFX3A0bE5q+lXEzHJbC0YhW1B+dIMh/QT1uHi+R5SsJfWRSBdkTU8OaMMeCEvJf0clh1Vw54B7UCwHaYyiU85SWCibjfDJR
# DATA NwgPqO4lY91LbZgbFBjOL11SpFjhG9iysuTfVAmK9Keoabh0iZdvEhGWrakzKHl2xQz9cZ6SwxR0XW3oFMcOv/GfSSUJtk1F9oy5
# DATA Kn25EZ7ZvZb3TU6EN/sIwn2p9BC3MVT63p2de1uoHtCyZqgJwuxPNuiYBtSrOGh6FF0XU/ZUDLy4+tTeFmF4Fqd4wquBuWceKWp1
# DATA SFOojj+B8JoLHHFqHS0PdsjWM+lLyWpRvdzDoDHVsrms+LnTgVcaHv2Zc7pv3L3z/VubN3Yj02zPLsXFncPdNkJFRxf2Cuf+5ubr
# DATA 6htr3lujUQupF8JbhDuDsNtTlUTRzbpszYOqRKbAHZl6GfZzMi3szeoYOtCWsGYS9ODbvLR3ybSJk1wuB6dZD4GCy6S04zBC0DlM
# DATA H/ad3G1E8Ev0pqJ8ACXOsL7gUi+9OTkNl+xMi7bAWmBaTrJX1Q6uronlgL7bSznSARO0eRYFzkrA3oekNJMPmCbsF/CK3Cdss6I+
# DATA oLO9H1QneWD/bP7/EkP6rYcBTbf/rqysvb7m2X9X1v7T///PZv/dOesdguzdQ2MhBqewp43redwfdo47lKK3ZefKYRc8A+hP/BUx
# DATA fJSh6NHIsu7KE8m1qoyxR4e9UVf9QHhG+EL91LHF36oNGQX+l7EWv7fxA1RQ7tx7u7l1720g9M2bd2+vb95JF9Z3djbfuXN7484u
# DATA RT4QI4IJb4bpD0tv1dndYy+5P9q/XH4r+JxeXGrULr2WIh2r3UaL3mG3lefJTTqOfNWYW0enOvj/2nv35sau6040f/NTHLWiOUA3
# DATA AD76IRkyIrNJqMW4m+SQbMsKiKBAAiRhgQCMA3Q33eKUJU8mTtll16TuH7emKknl3lv377Ys2bJkyV+B/Eaz12O/9zk4YFOK41En
# DATA FoGDffZz7bXXXo/fEvNCDHEwHJ+CMxJzrFRbHx++5jWcWCNb+ejt6G+iu8sr5FfJTlmQeHg/2d9/7a1X958tLZX3ny0f7T97/agZ
# DATA MwvzrHhm12MaaItV63w8OmYE5tGGPYKe+MYII8o6VSmf05bAICxkLkCokOjOndtB88T8A4Q3aYSqkgrpoQpxrzNox+o8KVb6kICW
# DATA TdPW7dwKr+ePBajOijHWxGHg2gB9+Md23t6DSgBoAtsCq+9dtObGlVhOGI5PPIK/YmAdyo8GLpGQ6xBzPOtPaPBz8puBirrfLzgZ
# DATA rsWOWXomvWFvfQCfxL6JAUJqPCnyVWKsemA4Ynq1IwqI30KD7X6iJf6IVr97y+fyl+Jbudq7AtVzllJpq2pUy8tNScaUsk5OJFqu
# DATA kPrlb3Jd+tJVBZblzhItSyWWlyv4TldAnf3MGv8iD3y1/HdisJXWfys3b4lHi+6z4k2adkhMN/9IWYBDKiGjiOFwI11qRhQ0Yslt
# DATA ZiJXbNzkZoFErXy31PglwAjgSZ4+i9vR6ttwZd97Jw5sv+twA+I9CjAum8PJ24Aj42xV8K7hmaiGHFiVk4May9fqX1SY38FoaeVO
# DATA dJP+GL8OALoKVmPZT82sS83vO7SyEryY5VtfzCHZnrRdnyFjCLei5aK52aB40R7m1WiL1xPqE5vhe45EBJujD/pD8kyxt4P0Vamo
# DATA gGdgrO/HM7zV3t2RRLm2U1/dm0WxJXnnSKOv9q0U+gq4paUSmyKll1tFT42NsiTE0By+z22W+BmMrVX/oRiu8X3zvqcSvQ/v9gbH
# DATA G1vOFk3p3+Pt9dW9euv+4933LE2nfOWs1+13mO/xaptrK72SEPgDXJKSAhJjpmOSIk1ChtGp3DCzDwGzk64EIet1oZQsd+nTvrm1
# DATA 13q0urn6QKmOlL4wI425ya7Vc59n658sxq1bsMqEofDmoRiQvzALeghGk1YDUaaMMjYA14LJHk0FE1TMiENS6liOvltD1oE/FuHb
# DATA 8r008cSpiwV0OLwDggsd0OiotFxaXnlDOSrZnlfYbKhBozEeb1rX+Wfs/BtXpBeZev65XlaZwbBKgoD/gyEWIIzg+YKGrcO6znUO
# DATA e+wi5ZrEzpriL7JNs3oq4x4CShzJYCwKqNDYqHgoeCYV05LyeNALwfhkz+Ha1qPtrV1HbRvgLP7tjvW4FDkj1fPFoLpvzua1OATL
# DATA 2YDJAn0dHmP2FOkf6fuCa0pQxBnMfBG0vOCIkMRdmyWeOFQuZFB0EneyjbcladLKgiF/IFtpoxlqyvKa5XqCSGNuSw31xa4XJoVQ
# DATA QND9zsteb9YVoOcCvtsgIPOmo+7F36S6G68R+MS38tCayiaackfIB5YghGVBErq9cjV+IAUgDSzJ3JMnk6lIWgpFH/C2T5tNqTVw
# DATA 5/YSB77MFZaRa+L8o25aK2kwMBKNu+g54yh1i9YBxpWktyKB6rhgQ9znwKuEb4k1wc2Wi43lpuV8LpHoGlW4/IGn4g1R7kZ8w6Cj
# DATA H0+HKBpQwSUz801HPsaBFLBkSYqspF3v9dWrUF4ItFXVBXaVhmjFJVavxCZbgd++G+G1soA1yWskfDFTocevxsXcjMW+HJozR91c
# DATA rop2mwGFhSwGyiicVHEOoi7tVal8wohG/K22XMTJN+badNJispLJTAqzyFB7umAPNDnSnvGPrqa9vj6NSkNoiWk41SRhZLGXlyPp
# DATA UeXtYL9/dGGRWX+t1vko0/VVyB7pIQxnM2y6U0I2ecOpPmSAzeDnhl+JbZr1WzqKQPuKCmhosxp0k5DzQGUa4o2m9lQykwxZ57t8
# DATA y1WiLsx5rDMpysZIm4h6DZacj7uoD2Qdd4WzSxQXwnTBybMt8jBao+okOILKYSEVjIA4cRCDrhbzlzltInlUqAriB5KjSlBI4gsH
# DATA 8WkvSdDfx9pMz2McrBDheNDiokKhi+IR9+yk+0w2INOwUvle51zuQ2134LAVwvSoYQgAI2nBTYjvGnhx0rcFfUf1L83WXSVld3NY
# DATA gbqS6TwuhGxWm4NRmPyTBuHvfWMCqQVP52IKc1iJYa5OuhN+iNckuQToJDVCyJMduQbnIW0LvdvwSzehOupQQ69jM7/E+M7q5oN6
# DATA iLHrHSUbpz5TljHnmU99lrh7OuwArlxHy/9XZqdZrNRJjcji7EKaY0wGc7yiVGt0Vr4dJKSZku5cTNoVhbN4cYgfy7tjikid3vX0
# DATA kzJ9LJXRcFQQzbuhQp7UHPT28+vDg0LKIanlVWY91wGJKvHeY58CvDB2pqejRLm8dQcJOBO1k8NejxTfEKUHICW1FZnbPIfbIjeA
# DATA zBzm/yCOPQeF0EGKe+AV+yZB0osS9AxRme1/0FjKMqZSH3fQrGx6gEE5WJu39rTrneJAZmJKasrwx28vZFGS4iNXGhD3G/6oMBxw
# DATA yeWlEX+8ToVWDdy4oAp1Ir9CN2a/Ucnb1N3Zes+98cvSeQ4WlZFMKhTpQbLI+kFxhwylKCnDwMBMjs7xdwpFOM2tjlA9tuaOnr2c
# DATA SpfrpWwSoCKuLQ1fB9gRyqCRkEYoxbFG5wU7bQ96RyCFcMYw7WHYsLoXTAImEzzhQ9iYz3DpOcUYpqQ09SDBc8vx49WJxRxJzKio
# DATA aIpMuRo59wR27G1JHXPdwfQUwU4Lkmj01DWdjGYTdIE2FB++dl03UNCHbjHcUEBkNcgnZALElQU6MsYd3qDzyCJGoynzmdJGmLIK
# DATA YZpgeHCu3dMoLGTXridz9pu8VDKLna23lEaMdtKt40eIA/TWUFLHGNzQEyE3c53zLhWhMhmcq5omKzgzn33Qoy13OiBV/8L8B3to
# DATA bnMvjjauGkxVXQNuWveFvwxcccv/77R3zPh+1+oCmO3/d3v59ut3XfyX5ZW73/r/fRP/Xn1lcZqMFw96g0UImhidTU6Gg9sQJbY1
# DATA mpQFm+DcuBA62h5ouEwPl9SCjgQsTscrkN3p2uNj9LdbUF6BozPyxgNNBuxc6Yknv1Mg70/gNvjSboAefAzkPZBIMuDlN9sv0PQi
# DATA XLhyIrAgFE2nS1MqTjQd40+crt8+EGzPR0JYYwBkrUp7iCWtmC/TaksVKatxhQKW5K1QJnupgFe2WMiWeJWAFiRgGfyauxrjVX0X
# DATA nvGqDJXQr3q2ZFMHzfH9xhBrEPRvgZGctMeIR7Ki8EjwiQlJIh7AmajTv8krrRyyfcNNtwco9AYzj46VQoeH49p2Z+NRcNvF9Mal
# DATA wSnnItONlKxODKfBdouSPfXKJswGIPGNJlOasOl5xqxIu8+hoUyrGWo17lJNpRjjwdb4bykUc6eM8zVWx2Ew1WOxM2uwC80bTFHi
# DATA 5Mhwmna/J8SkRG80N+gs4YhKDLy8MlgKPVaxtDKc4qW2s9TCYpoi1FVL/1FKWSSjHfRd52ZBjoYRQ2jw0tgJsVBOifXNXQBZMYr4
# DATA eDhZWCyl2SN7h51iOYujhpKdgz/QW011+5eqZUoIR07rllO0dau5DhfkVNCT5w7oyfk3C3qSw5GQnhV010u2szITVUm7SoNJ8M6d
# DATA 286Aa9rvGqfqjaViuvVE5T1K4Ra0fpRtbzKkjM8F/K9BUqAweyJmABi1vVtLHMadjZtTCv6OrVDPOdyhZhOSvUVCAZ9IlIp1yqCJ
# DATA FEu1Ng5xxEUtem61JzqH0Wm0rznYTYbZcvCBaPHtna3NvVZ9c10+YxPvE+yneK147vZowE16fVI2MhDpWkaUINofrs4GF5ygw6TL
# DATA 830Fjgpo80Iyw6D8gtVPaubVaB1ZhsRES9j3q304HiZJhBkKVLC3CmGbDBHw/BB9KzGDJFf2I4Dhh5/kKxxrSxgE4jkFwRx0QfAl
# DATA X84O4aO3Tw96x9PhNOG4XI6iTdiTGd6SGkpzMiBAHn/A8sazGtMjBbyHL8cMyV8wYvELRj1zr1naP+wfUlODnBjcg5XjjOWhSjYT
# DATA 3anAuoWsLCrwWG94SctqdjM21lEYlcB2vVajYB7qjoS5Tzgm1FN/610mlkshX6lGgHUBaNaTdOyuIOtWG9MaI3uWSjj1xOOUicEq
# DATA a2STJrz/FqQBsPzuxW6Z9idaCZh0CVhRdFMbqTV6HZnRuBUzHR/gguYQbDYwX6EldX4PwbRVVcOnAzT4YZWVMReqkkvNUpOyRp4c
# DATA jiu94WJ/OAE/6kUdLuzBwVhOLsYkEClDWzNWdtwVAkiP71F2pxapU+Vl5flTtceCmjT1uhIR/E5aIc/+z+ezqQ8qz39+otuY/uLq
# DATA mfUSz6T7SfcUHNRCd1gngrzggQ9IPAJ5b1QPVOA8BZJDG75xWP4CCwkt8PQCAbtuhqA67XTwUHR2GRC/VKtCbZbHA3tjUCmMZq71
# DATA Bf/ptLHhqhxRRveLygucoEIg2FiI3ZA1E6WRmoG7Ib66e1I8KjRuGi81yRBWo9jxw/YIsoi1htPJaCofTgh3qrb8xpJimjxOGhYo
# DATA QvUEGYlKOcafxF/rTgFNG7Y2oGGZgymKR3iLZIxM+DhF+ZeBUJLJkL4iHIoEQ0GIl3OwuzB0iuFtSoln0PcLe025HjHeyQDi6bYT
# DATA Au4v2AmPYsjvNj08iYwbA6SXvPzpxceAkxRdfHX50eWHmJMSUlh+fPkzyDAZXXws81PGDtQ8uNC/PxCsIjrqt3HEjOD0IeYFZqmD
# DATA X5bQTwjM9Ak2+7uLzwC+iVpx0lr6bUGmEHC/GQLsyaDX7WCDBjxUdPF78f6fMFnmPwGIuV/HWnvAEKMAYiRlHO5op909RfNYzA8Q
# DATA zsrEn/o0VCfziDa7OhmqHnz/c0yk/FNM4/kRoF2JmQlnDxU/BCa66Kysoka0ywIxUoZCon8yZBAFCLKkn9R1uDeQRCQfAaExHJcJ
# DATA viUn4LO0rv4qMknn4kXsZhyVFwo/Z23hKL74X5RPWkzHJxcvZGuF52rLnReZXH6PCF/QsZ9j3ukXAIxfol59Ej33tu95FR7C+M8r
# DATA kZnUmgHtBVX/QlQILwMyGKRPvfzIdsbVm0swC82l0EkEGE6BMHpQxWK6ZnmxID6kjOOsFQoKAUOvr8HD+nS59uDwxL4x8mzD6hZg
# DATA el9gDlrI0/3b2ehoKYRuqdAarr/MyOqSjHu2uSPpwTBoDefCDiApNs1ZUEWlDk2GNsIPhaJlqvPUa/bw/28rie4fFAd6qYlg6lCQ
# DATA VqVIDofRrGjfl1mFE9R7Oqeiw0qMSjTRkAJd62HFcQc5v3E6EOhJTgdBXI7RlbURl4/4Tfit2GxKrBC2XlCcUousgQyNhcpCfkQG
# DATA 3hZ5Iaqc2pzrNHQ+i8b63e6oRsjc8FGjWJmbRBseQlkWIJJOf1tIBarWveeNRLIWhymZlT+SFjwdr+SHaMEO8zYrSk9cVq2YLqke
# DATA VS2Jz6XxzOApTJ1S85lLcSEtyMaWlohgGAItvkkkKYWPcnkwLKNqYITpCtQzgAhDPoT5XOnxEbgm4pnFHiKwwiB2ucYKR4xbcHzz
# DATA LNdsJ/QG7zqpe/afxU79DW9OOiTt3RpIaJJHYFkwMfGRi2oyL1Yo1wGcpjYa/iyIecsrFix2lY6gePjAXm1FV2UeAFDjj02raIPz
# DATA 1jfllcr6FV394oNprw/Cj3b302/PCQdma/BcQLDZEG26YdJSyzadivuW0h5q7g0r6lonVdhlyDYm6g/cAs8XLPctXEiDRxV9zy2E
# DATA twTdtDSbYuZBaTmtTCeHuORH8KQQv/bea6evdfZee+e1R6/t/h35tgW9vhrVN1jRNIdrFiI+RNIjDByyKAoV9xrNI7tU0OyRgGEE
# DATA sQbnpBRZ0PpVuQkhKtkM5qxGitTOF3yPEOxcSfWguJDlSEb9JtKXzmT53pTmCvtd+sb8TmptrJlST43ZstswkueZm+9pO2mNCZ5T
# DATA VKhVYBLX08iVoC7mLQxVcJgs3eLK5TZd0MrlH097mD5Xzbdklm5Qk1mvZny6AwHGbiFm6pujWZPBnE2Nij1eC2E0FbaUAzLYOjF4
# DATA QiBi2qfcSCKh+6/c2DslI+WBgQsrhVxvl7K538S3ZK1Bq+o4L5udMSFnfaxMszsOWmaKX2QKwdhuVLraNOtJAB82ZAJxHFZlra4i
# DATA JsjAG8Eam2YsQUdM96jfPhRMDACT4r/+a8fbL9fYU7pm5r8ywZEDc066VIWNzOtqKGiq6aoeLWiQnYZWvjrTrdWYK4evqEoCGCbe
# DATA VpshyXuqrBQ5PaDE02K4ThLanCm3Sf4ip8abBxhBb9LiTksObiwtTZEvuRdDK2vCBzrzhoYNUepJUEwt2UI5dqPoXfJURa9Gu5Ph
# DATA aIQoaccSiTahR5VoNZLMCxNp9RLRZ84ui5YlcRePELRWulOJGXyGJuD1+xVvbanTSuOGcm+nKzm5+CJlqAAM8U1BGeUOBRCbTBX1
# DATA rA16HT1u4ALnHwLmdjde9/1OW6irgaCfwr2lYjhgO3AqqaFd8VyymrjWo8g98mjGnvvhVyfddh+jt7NPqXewmPkEikyTsDtzvhOP
# DATA DIncAVDXEt+K6cmZa09Iqz/NfIMO22TyAby49GPDOzC0gI11IFed7dTLl6d/UZpVuAaxbhXB9UHJ8SUo90j79RXfsX6Pqr1c+SRn
# DATA qEzisK3yQGzd90PLJNe+JvbmQM46BuRlrp9ceVKxd8S9jZTlgg910hbNmaR/n3md1LkJLn8OusbI1IxefH75s+jit3DnxEeciyA4
# DATA A6gAKazkQVsPqK4+Qq3xFxdfgbYSFMd/BJXxV6gu/4QH8Ou5ViZFM5GDfYfP4Fa/fQYZPEg5c/06FeYcN2/Ku4U+ot/mwJXQkM5t
# DATA ocYXHUytF362/HJS4gRkFQxFq45dOmTzH6kaldcO2nGuG/+BJxZ5+5OiEK6WBQW5NU4wc5B0Vq6sjo+nwM628ZeCNHKKsddaLXFs
# DATA tFpF400wMbba/EohVlp+gvkHdUgNyCQ5HHIigESIK9JihvpKKUeQ1rPb75CWk8K2SHxisyx8I6sf2dhY80VYN2iOk3Z2ZLGxCnAq
# DATA wxUFvsqcMGh5RrEJ7XOYgGU67psav+Dwyqg4wF5mTEK5jGEzEP13NurWVMIwNCjW5Dv4B95K9K0SvlUM46TgpGru0mRmegenpWS6
# DATA R1gcAAuR05c4zR3pDn80rN+23wRStLxGhfvIa2rI4bT0Lh/CV2m5LFkKn+OcqQBJNhYsgf+t8fN30TWXq3e9R7yD0zXQ0UH5JRqo
# DATA BNufi88GldU0IM1tVMFUTTVIRtT7hh5WM2tpOfmiydOs00aq/c3CVDVd6PAz3+Tws2UAwCfqLoHflClAKfk19bTELgHzvli0Fto9
# DATA Wi2kgFYLmEqrFQdcT4ndpHpJqswc3++ezc7LAWaEroP+OgY3o/ji3/Ao/5RO75wGIcsKCXblN6OAyZRVziUyjHKOIkyrDSf6V5e/
# DATA hkagMjKowiH/B6gd2q9EghJfcG8gMRI2/TG++yFa8lCGEzIBinSlSLz2ISVaAl35Pxo5w7FnnwHtoi0L2wQEWrht1iA8g5wGDFI8
# DATA o5RIheW/jACu64z/wovqtcO/Z8d/LS/dXb7r5v9eWVl5/dv4r//Y+K8dDfOOiTq6Y0LgIO2+F/+VvCkOJ8EsD3oTSMUlnRxY2kvy
# DATA xYD5qPEye2KL/RPCSPFXjwjD7It/9vFhc5mRsY/huE6Nxa91WyqxW8lw3jOlppLlBc/ycg8AK3qTMzLgVi3IZzvGvRDvL8WVHw3B
# DATA gR6ip+Ei8770aSePdlOtGBsORdLuWixqZCMrTr5RXbnTVLjSh8MxIKhqGCAMQtcerZTWzYBDUPiqnrUpiaX4SS9lApCaGWEY12Cn
# DATA /mBjd2/nvdjGdzKRnaje4/7woBDflNiulmey9AgJNDxP44bHgCWo2cHjsj1INolancAC50mb+wDaX9vaWfcTMkNNmVC0as18R0xy
# DATA lw8snQGNu6DGAY+0K410slfPAxMaFGWNiBAfc9ekmW1ShsmGZoPueiMNZhQnV+Cn7SfdctAeSnAdUBCA9nmLBTv4WLAnyBPURDs3
# DATA bP/2gPC64CpznmeMWmB/qYFmXwU4N8Sg92OEkDKwXpGCIRAAKjMkfSxq5i2yCZfsFBaKJb0ShrE0aXpvawvgK99Dot613aKoDhm3
# DATA y9dRG4MMj9B2p4w+5trFengUkQ8p6f1P0TbA3FuGoYgLX/dZ+1BSrExaR2zYAQTP2giK6FuOcxmyI/N5iLdxmOG50Xb6LrHBQo3S
# DATA AerQzc+EsE7rjnWZkryBlfawl4zqrR3lNWu6FJSMDRcXzz3+hS8HozMMpX+vkxjWC8uokGLBkPEPRTtAYSAoOaHUG/dkOHMgj327
# DATA fARBw8+XV0r37pzHYcdEqCkvC1/b2txb3dis7wBmZ31zb8s+SBQhz2NEuQkdIBd+MT2kp9MXfDEfw6eE7aYXYDGF42EwaG+4mFkw
# DATA pB9XsSIzmpgnpOTcj4pFeQOZlcW1jHiLFCuHPh3nCJYJhMWAlz5NqKFCkXEEBqFqfZSxFLlifILwQEaVFchtJ4jBj0tqqOqaZgyn
# DATA YzgIKESkHqSYA+jZnHfukX8ekWuZChiPQ2hywTGyE2OKx/NCCM4GPUzYCwD+sJifnAeBBfWmDaj8w5YfM2WKE5scwLH2c6hko/Fw
# DATA ajxx2KgsNMFRSjTSBhkcbmI7PNSUaMWgkzXNVMo4vFSiqQZM72hTkA6YZweATJKsoaeK1yjjOsBlTtvDpCJzocYDUwnsQxBiXhaW
# DATA vNuTQjELKzFvypRCKGeKGWtKM0O+9/DYK7+8tLRULGbDJ2ZP0Na74ggJ50oOef/myE1czAnyTsyuYcuBTcvVkMN0hUCADmHnrpRB
# DATA VSzMTJacSz0bkmEWFh7WH6yukWxJac53v+bzL+8RKDEU2N6BgbooplpACjyUlOxyOrNrjtPKnwkJEDwdjfCyPKMTaT2lrZDaQxuw
# DATA dmZP5w03LSosiuOuoaxpjbtC7IO7gnSNqEp3ROk0ke2BV/Sle40XoPzDZkAUpAf+O75jysaL0V5gTsYzM6st7dphwCFkZKrLEeGs
# DATA FFgt05hHmNFSouDwZg0vY4ZhGJ46aWnRciDwuKhMOQVpDaajg5xUqmI71KnoJ8oJFFBHWh5VlHtcvewF5Wu+nFzlYnLdlxI3FP5I
# DATA ++tYwryxUchnzfTp2egYGFZpwE+BKRJV5cAYsMlZf3vF6UUYnkfLAr6DzqzuqT1ALfc6Jh6X/rWYL1I9yOPz+Z5dISLd5KCOYhIP
# DATA C3t/psj4MMfOpszTlVk3Du+2McdNI/8tw/Lzbvj5aOa8ffg3D5hT46vDzyivAN0mwoDbV7lKGN7hSss4Lsy8XDj3zhxXi5e8Vlzp
# DATA SpH3OpHzKnF914jMy8E13DHmv1+k+P1p8ljIeRPJfwsJoISYSBL6yoH5L1zdtHbkEj8KVpomuIPvW7eTrClxDFWZM+TK8+uFsCip
# DATA 6ZVd1qgWJJ91XZFMxdr6IbUkuOrum9Ka1kzlkvscnBGWT6Q/FOYfzRIvkJoebTzYWd3b2Nps7W493lmrx1agrfRO4vCjEUHcaKYu
# DATA 1laXp0fuepncfgRpNggWyjJa4ukGlWs9Ope0zYL80KP0V2o5uHbKBOB2UunfHm3sPlrdW3vHtyCCbp3bF3wZiZsOGOlyRatDiLD5
# DATA V999UDKWHtqoeZAs0IK8J6KrHVtfZNuoA21p04yFdeRndKOXzNToKYLQCkpBuEp5hFa61a7b9DRj1Ul5megcBu5Yqp6M41igsuuc
# DATA uRsgcRsZkes79fU4Hbc0z6XJRcLJM2u79Z0fbKhd+CoKFEkkzn80e5UJGUpavug0TyAOTkxBdDAePk1QeT2aTpLKgifZNAKRSzdD
# DATA G6fppZMMaVhnZ6a+ggnfFQhSziqphREPZM48BmhuCZkciIC2hI+0mgbiYVw09UhyItvqjHsN3k/YUxas5HeCbDE3AOcKWPAllTRc
# DATA EWOSa07OWNe1HkDz6EvTPB64r5jWOYsiVx/d33jweOvxLi3J3urOg/pePF+OQGPsOlHgkgyE93iXk2sLBQeqIsYQvWogRE95Amgr
# DATA Ej/Cu9+58pGZgiAsRAFubzA9PVDqDLRYIx+JGBiNMdig9TcVrIhEBB91x4CjkCCmECKO4abEKDbQGCmzNXgcYbZtJZJjD7jt3FqJ
# DATA /yTKCMsSeB3aCGNbeXZFozFm8rkCwmCGTFC2ipBVJaD25HBklIJVO4B8mYNjDdu7LZZP3L9xb8HiQo+4EHSKPyYMHWwZ5kRjJV0A
# DATA vL90pzPAKaFFEwKUs4s0JeBn7+ioi+qZjW1d+ykEXAJYZ9TGflaiTTwhhDgHdNweGO6KkCO0C3CFQSbhyJDO/tbaF297z0TFMzQQ
# DATA 6Q3MUh9IgdS6XTAX4TPSETqMH9HDs6ZK+qKDLmb20Hg1lYdxBc+VzyPrBJTDo7P5dK1eqBMmvfMDz9Ku+TMBqZQOYLbW4/x6BOhX
# DATA oz3BJ9WCwAYjJx/JV+XywXn1pIusd5yc9EaAWDsguCN50eow/qRnWQqdFuasBs8MXSB0cuTE+vKNB4EM7xBH0YZ43tZkiNRikEJO
# DATA M4HeFFdAGl1IwfFUth829lRc649K/h5OSZ+W0L5GflrGk+HYsVWqvrwyp33JrcqRszUieDrIaIpnYbGYxeuCgigzTEndRcgufAXv
# DATA OqK8AOT+LGB8fmjD7PiZzcysEkTB9NiMDqVHBfpD2VGpV2auZDsmKY8/MUD2IJ+GvFHk7Wv6Jr6EuKdHIcU86QhnuO6aZ5SURPy1
# DATA zAqzd+9xLvoLA01SKxnbNqcV5KVMbdzoFaL8CWSGLeB0lTKdOl3LkPQw9w9X/9LjXdK9NKVSmoXn3hbyw8zJr9ZwfTUuXSl9oFdC
# DATA DWsxTDpHlNAkG/DlnXXkSy9Rw9nMM25oKAaLWG2UGK4niD1jSLjeS6haM5w805EVMLWuLsiPwUNEZj62R89nTrBHs0+emf4kubxI
# DATA 9ChLqkPxdNB+0u712wcEshKn6aOv5TqZrqamfmHyROpgzMHZ4tHBcNg3/dPVlSSjPopertI4G1VxwWs6/utYq+6m/imrWu3/k0r2
# DATA 5wGQVHWLbnfOGBJGgSyvSEwTAGvgnLt4RJwOBb8bDnqHmJWbyxNk1wkAWnqFvquqCIFohbfL3FvF9vO3b4eOZ/9OFw28+nd/wxS1
# DATA tDHWpYGQbOQK7/2MnQm1OWglQWj8lCFZ9fj9sPd9Rjds5I4sdqyxQCUURqZ6dXX9PeUjxKeqpcBW4eRaZ60jzLVwhzgHJrx213gk
# DATA uVl/KK7T+fXVW9t1sobYaut8enaN9mD1WPY2pUcUsJwlmQDqgy2cOBJJ024Qg/CpPYkMgY1iBeKwR/FmeWlJIU4cDvvDcaBa005s
# DATA kFxWX1UvGKxCoVsE+igXTOp8ir6o5c/mKzVecVPQklxJUpUKujBPaUPVNxE3FtL0gQZPrq4CN0Wj7QRCUQBdsTcR5VgdCFBUYELs
# DATA jkDjg5lLpbJvlnzwZ4sBa0O/agzTEKqraVQJXLlk4Zl2FjZzgLZgd2PzgYRvRc290veZpMjqri2MYwTLVafdByMRi59gGkRESVwn
# DATA DmtJKpHU6k5O2hNDrwBLzzVizChQAakkjkEVhnqGydNhWRKEzugobS1tmQwHSaLCuJadzhlCNafqCuCutCaLkagietUiiLMagGCK
# DATA 32Ipr9IKWEOiUDZ1KbeDCw0RgI6brspwnyA/f+5ZtrlF21UG3ZtkLwPhhNZvWhVA28YRm8wrtdhPtNFq7iVUXA2j5/sD2s2YnZfn
# DATA xLtPVm8vLS/tD87NrOOnQ3EppeRKNNgGD6tJXXkiyP/UmjvckKC45wRFpq9sCbP1sSsvVQDILXwigo41Tk1AxOUZhAbfIFBAnjC7
# DATA ViR3rnexOzlcxHKLmkBIRQfkQEMsmiliFNXoz+C6QsOyl1DDH2MwseBdNZkGGBqX66LZrapRLvm1EJmmBN7pUjjnAhr5BuwYbZ1S
# DATA TjIG2R75LROZdaGGpEXpzs+LTpYsftO6zGBupPap9IYyGVcge3cKB3tndbe1Xt+ub67XN/ckP5PanByQ0WkZ6ik3vRE1WA6jHYez
# DATA 1M+BVazuqnPAELtww00dpYrLpZeqamh/63yMQo6wabvP6Fh0nAM2pODeQ3HnFBe4N9ljSZ6SkZgh01/9VTuDR8QSRHQKmcpIuZLA
# DATA NUAw8vYgMiYRz2GtNFZ8AnrdxBvgkXKaahh5iMx1gFmHapqp1UiBBmqJB8N4foRlDeuT/Vr+8rPhmFPftAGZbcg1OndTQ3LzqQGv
# DATA ENtLDv/tfos64EbkGt0qkgVHfVceik4eJVWjCrRPCfHV4b1Z1en76nOgiqoZm8v7TAflQonzYmj/nLM/GKCGdixY6/94iNtUEskN
# DATA eavZMeYSdKBOCgZ6URjUy8HFTdkdGaQscXMxaWisMnh3W+yo5SL3qXVQsRrk+dVpT7oeEQa7E/InM/muBjzkWj1jnLfoQS22P/18
# DATA P77pHYVz1kPpq/D6gCHjfoV8cuegeDPdWoD6i7kMjzv1R1vi7o5ahbWtzbc3dh7VHfANe3NXHddx2u/2GW2/4ShBj8JyUMg7HLNV
# DATA ekgZTWsrK/lV2jY5zWUmBIXbI/Uyit/SEC6fcu7M425KH8m4nrMpo3OaNRTTAUCN8pLlFDMTqzjT5/kzp2yNYKysyhprCS0AGunc
# DATA p2IhF4/b6kExNa6WawyQkt93yF4LsgQStknhxs9gEPKF3GZw1kHvkUXM/kGujyr2Ok3DSjXOyJLBlUzgCgJLUQiaqOWW54DUF7N6
# DATA P4CrCkE7xEDD3HwW3mpwL5ssZJ6pmLG/XflijlaseXTqcQGCU0STQBNGqemALtpe7AZdZmz0Ag4k8gxewUiqzFHySDnfBFodHBt1
# DATA us9VOBJjpmJrfmjczJAMEzY3GzIXZtKFyTVDCTTVK4sI6BI7OZ1O5dFvcMqql/ZLMcaqfNuGRkoD49AScU5p3PaacuVyRaIviQBm
# DATA +vz7onrRbocVTSaevPR6l9UYcQAhhB0FeWWVMZUWWl43XUMpW5QZdZy2liXm1FqhvN1OEnYclQTBYIF44TkU32GmxXfU5yCe4KE0
# DATA DiRiGXQ2baVOzvBP9mJqPY+cXH4ZxXkX1nXNltm22OZqBXfk2xUy/jsyXZlFtyH6O3ZDQchxbPBE04l1xPAv1jzAM4oIg/irpPeT
# DATA bvQ30b27d2/fm8cbvb75A0MW0k6p4MnRA0V0vzCO/z4QBl4rGKEB5eat/Ur29+JfU0aTLH0dxJJUHnmIScphs2Y5bJrL5Dho2ocX
# DATA ZUwjupb5wNYe7+61dh/f313b2djGEKGd+uPdOo8N1CFUtWAc+wNl0Xu5cBiyezohMGY8O8clWTK7XbyopWL5yE/v/J/WTJNDtUjL
# DATA GM5FF7SrZNnYGWJCA2maF5jMibZ2J1oqDBO9GzBelDFcdCHRoXbs7ev6/FHw68tFUee7ZaYEyKXMjY/IwZ1pyI40G9yBpgNBae8E
# DATA KwwqJ5LGjJGIO/JmfY038n99vLHj3pbT+uA5H8DSdPKAddj6/rmzFtJrwZyFmQKflvxuPhdXrarqM168Aom07BtjCnpIMIfL+XlG
# DATA TrXURYVkzjk2juc8JidLCBzd8aTFvLbFjDXxI5OJXZReItmga81Jn3jPPOAym3P/Zf9IaDABNY1cPMpDwHUmk/PxmCbiB1QbEn0A
# DATA G95PWh14jzfL+ta7m2Ljr9db9x9urX2/vi5mS5x0IKxjreA/D6Zj/LLg0nkot6f+PS27ZwrF+HSh0+rJw919L1A0M4UfHYO6MB8E
# DATA xfQMcXN5AqI0Zu5mmqBiyR2K6qaRYo4P2KvkDEyrPZQ5km62PCi0n+ZLNJXHnvdnZMPL3t05NvHXYdW6upVqbntYllXra8pK+Cqc
# DATA xZTxNOmKVRQf+mdv4qXPCCeS0TBJF+Kz6ddhvw/tReRQUFn4T2/zCVm0rs+WeP3WwStaJ6/Hlmgd/9du+/KP3ps3C89j1xQmkbJn
# DATA nU7IMn2hRl+5wDljlkUtf7bKq9vermBXyLSUfe15vIJOkbMST5pOkfPZr+a3i72MuSa30cLPqpehfvdDKnwDgmUvs3/LMsBx5cqw
# DATA hvXkfz3NWDjXhKeYGA04+Zcwnl3NjCQzBXIrTsblzLx712EfumpOvm9tSxm2pW86YWEqozPzFRJdTce2htER9HXsXwqKJ5VKxe/h
# DATA 8AvpHeJqKQtuc0Udf2i4nYdsB/6NBMEglI6UXGJr5JQyfHZWiyWwSTwbuSQnXAnjUoQwKRau686Ya+o5JNIyZNgwMjmijoER2/NQ
# DATA aQ8OT4bj2U6c6xs79TVAsEAfkvqj7b33dBxlT8IDzGHLsKwySqqTkBLGYITIjwBxRQOUFdt5iT6jrQScdlWMjCId5YObLxRmZ+uH
# DATA RqVEkkZ4u4xVDgcO232paa92OVK3vrSBbj1a3fBUlWi3zo/gSpr0Xn9C96Q+xE7XRAUVxpOWF09eRbRqyBWVcb5oUTOWiIFH/VsY
# DATA +Zljd/rJdfcic+Uk+oJYub8V1NGq/3Bjd2839rYiqW6Y1aSrXoj9WXqX3pE1fJ/KTY/fVR1TM+4yT4za48OT3pMu32y5LnS7jYaD
# DATA w+6bMgG9oU57NZoOEDihq1vsQdaY9oDjMLpgTKHEMQdj2PbayZfbS1PJqI7N6WJtVJ1LR+OxhWyQBOcJsD0TOiJQzVWRtVykCjwn
# DATA 5KQtyiv81HIG0+Wzh14iOK7W8H1jJvTLhyfixQK+V8zAALdSuYkifHRo/X1AUV87mUxG1UUN9F69vUShbqHCsMxyG1TGGiY4pEPy
# DATA LdQls98WIM1zO37XiE6sgmeVoPmkDH6Zoy4FZwoxFdUn1ahhuYOopoqO4j0eIS6QKH8UL6+8XlkS/7dcfQ5PzzFExtXUE9OBN547
# DATA YBEkbpXHw36ae4lb0/D4mAKbn8edcQ/TEZORsix1QMOR1B8+j0/bz8pgeodCy0unpIN8Vubxxrfjc7cBijk9POkevo81TMTcwVDj
# DATA tUfrKF0KqkOeiv896gKSwg1edz0ZMAuLaGwVsvIi1XmjWBHcZ1AY1/5GhptjStRxZfj+W0vV5WKxcojADIWiU0L8xMgJokIh0UDX
# DATA 7yKT58Bm/UDwNuBS4sHyCgWjjietUXfcG4InXbyylMTn52mHK8x4Qy6WuMbNBPaAqx19tC3Uz2WQu+dERMvirzNFx+uu8XHg9o0f
# DATA y2AJhmBQqbMttQnZn603nqs3RC/O1VvQJcieA4ul/Q15CFyB7porW6Qpa62NpOOqpJh9tbizojdAw8AuI88sJkAPqyuV5eXKd4SI
# DATA MuoNunEOpqAMnjA7D7bW6/cfP4DCp2L6enBvmxyOaksxzqLkB/EbS9U3kOHduXO7Kv5nfFycdkZIxTIiLsRv9DShT1g1FJlWHQ+V
# DATA TFmGMNjqIvxXP6OZqS6yHtjyXqc5k12gmdI1SbIw68Fn57N4MglTZSlMicuCq97/etzvHO5l+xdXEUyl4FOKY8J2owD8dQkMr2hB
# DATA VtCH85eA6Un1CDQ1apnK0FS9fw4Name2RkFezmzdZlARldsmdu5GNhGyqA0px2jPmLy8yif9OEFQIZnUt7I6Pp7Cbt3GXwoS+g4U
# DATA Bq2WWL1Wq2i8WRH03WrzK4VYRbgDzRLqcq0RK316WcNAE0gLuvfHBOUz4UsPazK0/WU67iq+XJ6O+/wL3wbKAEyOJxiIVersVv6U
# DATA eFUR9MLwEXiTLHPQKjKvadItA9/R36gmko1czAN5FIYwG5oZM1MuA/mK0hCFW9tGFZh0gDGkS9PJ3nYgilGiR+TA1IS71hTZ86FH
# DATA LMfaO7XTkFJVz7BOtqrQ4MiAYoI9hAcIYqh2PRa/JGjSx7L4B0onGnEKvlVsMIUgpbgoE+i11pmejpJCEGAc6yUNB3408Mzxu8kn
# DATA u4NEkFernRz2egwxzbJ8P6uH3dhS/KLRHQuTkk2sALqC6efkmIvB09fg5STvpaYRqxY5PSjZ2i7wxUTNldufoloL9apjwdNTL4Hi
# DATA Z00x3xfws7LQ0UupTpOBQc1YC9zWGdQhAcBUb6+y4C7PyGjPBW92Z8nQt9F8s3LkCr0y2FZGhwy8YLcv8PDqDWsOaQKYhD3Qc84C
# DATA fzMIM7Mfkru7o5e66/laNTYNKmHdrhi+zEqVZUwkaDxivK8G6J+FdCgS68YJ58BQi2cPVx6KRuZkVvh7C4tOm528GzG7WX0AVx3R
# DATA F0wX2U3Pz4hmdcU68T0QfeUMndKtYvo+IfdKSm0PMW2WH2XwsC2eX2Hv6OPZB07y7BL+KNR0ShNFY6mZ3aAhAqTdLQ1yl37z17Fa
# DATA Wvxyh6pRjdLWSdZsWsolwlY2yWnMLSHqio610GzUamGXWi3Yh60W9wjWOOkdD6YIrFiAj+1+ZXfjwV5951Ep0t/febxtJpqn5/Sn
# DATA QBWUIk7FcrMlbmJnWtfi+7+Q7L1wZedPEhd2zxJBq3VoRbtygoZl+KQ7GnePes8y/D9tqF4rTa8CNcyVGDPQPXEVTjAjuov2nC7V
# DATA iB5d/HN08afLn158evG7iy/Ff/8QXX54+ZF48EJ8/ezyf1x8GsHzy49EsYuvLj65+Pzii8tfXf6jKAq//zq6+Bx+eYEvf3HxWSW6
# DATA +H9FmReius8uP4K3X1x8AvVffmiVi+D/oeHPLj6+eCFKfnn5C2j8v4sif7j4Ilrd3iiLp1+JuqClF29Cv352+U9QkXj+sfj8K/Ht
# DATA heiB0+EX2GFR/8XvL/6IL2MFFfeWTTrc1bW1+u5u6+3VjYc8If8m6vpKdOpT8fdzqC3XuLnRP+HLfxDlqdHIrO7ylzgj7+ztbe+W
# DATA 9byUIlH8KxzFz0SVX/LnX4rn9NqHosFfhWfvBcxeZE6UMx2Xv5AD+JP4+qEoBUv0L2LiqBh09nPVfWvOLn/hzRm6rLfeFnPVegSx
# DATA PffBYLTxg9W9Ok7d/5eyeDhA0e/fwVe57F/CDIiHQHkvYLxkZcHBQSfwkTHIpXtLS6Lr/4+sVs44fn8hOi5G7HVYGiR1x7GjDol+
# DATA dfGby1+ItSUanIcsI+weThpO5h+5V7/B8X4qPi7fi77fu5/aMR0fEOhX2tb5jfjwe+jnz0S5z0r4Kzb/BRDmZ/L7C55GJMBqBPrt
# DATA pLrIPofdZ+3TUR+9Ab3OIYVy1yxm8X9RC6JXglR/C8Rj9wwb+1TM5s+w4Q9FYaxLrBu/+gUv1xeXvwRKdytAGv0TjuSXF78X1fwB
# DATA Z6I9nQzNXp6nM2XJBtGFSnNoIT9c/KuoGZbpheASn3mMI7BTeDF/jxQIO/HnGdtafPyf0cXvxJr8FGn7C1yJz0WpLwX5fHbxW/yF
# DATA 2v4VsDNR1+e4vJLKBFf7hahSdAF+Fb8JovyoAofGX33778/v36QvZKCzr7eNJfHv3p07+Ff8c/6urNxZvief8fPXl1fu/VW09E1M
# DATA wBRUb6LJ/0PX/8aNG2vd8YRCsbsROymBFM55ZbXxm3SL3afRjrTESUcvCpPAoO3eKd5npTZYfqeKSJcnn8H9SX4eJgsYRwTWnH7v
# DATA IOLHcLmQRcaqMi1Sqidn6qNgoSO4XyxQhSwdywrpLl2yDFstepiUIrzRsJJbXAUGSdIv3ISLQQlBTjks96jd68O9jZl0LRaSyKfA
# DATA IwWv+ynyQ8kLt+viIgCcV/Dczy7/O3NbYNXMK1keA2EBD46voKA4GUlks2S4z5DZiiY+gqpEqc/xaH8Ru8j0hsAtBl9oxDwS8EOE
# DATA sUAiR0iNVoMhictaezSB0QynE3hIFkeFan3XcHtBHHGyCxwOO1lZ5JwZCiBpVwjjSjozagpsjdq9ceFkmEwYzkP/VKLkQebSJbVY
# DATA +QOS95V8k+0t4m3wTes9oQghvKwaVRZZXSMqNhDz8T5nvWrH2IMT2yHiJYqTeURRk/g93h/sj/eX4pkqWrqwoOADRMJHtJQvhUgR
# DATA oTAHwiOI0yw+CtkD7wufXf4DEAMImB/jK4JK/DzTIwNJAkblQwAsL63ciW7in5kd/nef9lg0YApWnQcRRHZejK0sxU6U5D4zRUsh
# DATA c/wchMvoUe++SvW302130BMqSoYuO4Kl7/54Cu4x4BwOLrTThDFrJYox2D6AhiqKAFpE6GKN8RN4cYqnpJo4OAOFf1EttPWUglmY
# DATA D8TP7i59B41xgyH4OcAn9M3oDtCk8sa9O+hgg4xCNStHtSVq2d19KKNNkqiDGasQ07SXICYB+ApNGDf/TbFNQE0kFnLwk+54KLMa
# DATA UHAJl6cdqxJWHcSdYTchfANz28TSEXLmSGDviG9689ljyRlsbKLyeJwySEYgMX4CbBGoyJHNfwt7AWiLbnQvsl03r6N+xQdgHnCX
# DATA B86KgsWF9JyhLcT6TQbt2vae61yrl1+nOdbKvgPDPQgkfLpnwlX3YziljBkV3EA8eYFXoBfe3SQHp/xGesEJpUiWSPpEAiA+gEHQ
# DATA kh/4Ox2RP5EGrlcjWCcJw5BEB8PJSbSzu4obtr62vrv6pjigOEXOKbgI4q+nw86030PMHINdjaYH/d4hIBp7RCB+EmzMoocQv2Fm
# DATA FqhpJF8XP0l6GrUh1QmZf5OkKuuU/FI7HBude6XmNJK5K//N00XocwOOA7EMXwnZ5yMUdj6SujFU2IWEnsufST9MMNcGJ0rvFrSs
# DATA d8hLwJmrSqcLgkzBS2Uk6qpgMVjk1mTYSkTBQScpYIMyOViNkoMtNyH1pCSMymD4tCBpozKdHBYr8E304nRUmMG7UN77PEK92x9o
# DATA FviKHxL84K7+T3Bb/5LUmy8u/xFVEh9e/trOghQ4A1UQyehstsBlWL7SZC99rF5NjOPl7IIpS2KIOEEdizHUkSg8JKNwbgSni/9F
# DATA U4ci02+xU4kjeyFHUbKXIWQpVY+Y4A8FDX+BWpE/xF7XAz7BIS9g4wXPDxjmDOi6EEOOrMMTceJURt1Tsh/1nkDCTvjKAkq/o/NR
# DATA me4fWIthPaE8lLLVRfjZgj2ZK0/xxf+Pyq5P8XD91BL0QAC05VlTJHTnVLz+R7zcqFlFOdGQZ8UAJUL6yJLPqNd+1HDAbGLjA4IA
# DATA KSboJ2LP4yQRZ3DG3J4MT3uH3JY7caoeyxbC5o/8zYqhuWGnWatkIBZiXUlK1NxIBrJxFiub9NJDSb1hj5xxulFodmH0SZLlZTIk
# DATA mfiUUAUhKRJf0MU+AX3nCPZ4DaPvyHUeYYiPes9qcWXST8pxYDURLnmYVI46wPkLZiPx04MYDUuCpXfbp27WLHjGhktvYEaJo/40
# DATA OXHCAKG95GxwWJBlxBgGw4IRzT1MlE8+LToGudO+hEjFvjEE5G4oMaauFfNoBZuXFE67k5Nhp8Q4CA4Cn5minApY0WUyE7lxI4Qn
# DATA /qXw3u037gR+Bn4W/Zdoabj0+utZPHZ9c9fsc1XwAnGU/04ZO4yrH3DTjc0NxTgitBFIWwmyhXviTuVgjpmqpAohrbCroYYUkxhq
# DATA 5qvEOuCkHxwX4kZnkDT3B/EtHKbhnSHXq9vHjNSQBEO5rYp3lI9ed3zam1DofeE5/NI67A+nnaN+G0z6ox5ZvWMEDKB1Iy8EVYgT
# DATA /tC7x4dDeo3fUkuX8qpMAUH9pIQTbie6p5zkKNA5EAONRBTmaIxqlTxktASSnyptJNt+gu4oYkaBxfGXMX9R+TuokgomnJiVX+Li
# DATA n4E4lOGWqEgcF5f/QAL8F2joxfPnN2wA+ZIvdIIGy0p99oIsmVAkdpDhTLg/OVaG58ktUvwLkvSnF78XjYHF6kNtgPsZHnjGZrDa
# DATA Z3Z3lRAii+1SbRCiW/nRsDcoHMXP3z8H+/kT8NInV5SSNf0yu0cFYRUx9y7zGnA2N6Q2pKBSJNlODkEwpISzqRisYLbzI7ZiBIAa
# DATA iUHHsQENWbm1X27e+p5+UjHBI5vPV0qQOBRrmy2+pKlsadNonn4iOAP6N8ccIEG9jW/h31sxxkIg1cuBmGlicbX7iUYHtc9cXblX
# DATA XH5cfNIeL/Z7BzoV8KJ4vGjJhWmFDFlR5glSXJSaviVX6hYGgMS3xGu3Yj8OxA4jM/IOudoOY2yi5oTU0fm1J46PWHSrhizlFnAx
# DATA om6stpi3u+WZiZMMJybzrmEGyUi3eNojcJsby1Q/YiNg7TpFX4CEdR6V9uFpt9wg4m02FOIpQAVxhbN5jUO0guugy8Mf4Z74ETK7
# DATA P1rMjvtEYgF11o8v1xptLJGp0Z5jMykeiNbnT/CK+lm0uvaortS9CRq9xWE26h6KC6JYRNKZPOse7mJSmx9Ph+DfGIHOpIO+jocT
# DATA 0s0kJ91+X/5O+hMhCLZHdIrhQHSM5P4+0NC++BcbkZM36OEN89lr8Oy117iHBn1QciruMP+Ni4uSFm7FMojQTpAaNx4PehMha6wb
# DATA kRA7XduQtvdw17wj7w9Wj4QsU+OIr/IQRMQue9hFHC7Nre0P3m3DaREsi7zJ6gyH5Ij+7EEggRCSkpOhKPf4UTt5v7YkpLv9gZr9
# DATA 2g3B6GhOb8U39kFJxAfVvTt3rjBBuHlyTY+cGGNSxL4Sk9buw5gae1CTeGtrsNYWcninPa7dLIv/i5Zul5bvVpeWqsCnrKHvCMIS
# DATA 5+ZPup31br99tts9rN2+B6W2QSmfwGWgNhFnLNa/QZbNJs1ut3P/rIadT9TEOnMRCI25UlRMroAYiSVBkSwjVOmZcoYCOsD4C8A3
# DATA IfXe5ETFao6lJGv4qjaMUA5TKy2+st7Q8mWlUx0DWSjTmxUmkjBUoIoag484aDPXxciPArmlrHH+j1Km5eDJmsys7Je0OP90jJPi
# DATA vgVKq1E4tMRxR1UTbrgxu9qudkVal9sVS9/VrqDGq21HckOfTB9Yz115dGY5TUtV3exmTFf1+do0SMho2riBtitSGBQ18y20XTFF
# DATA 6HDFTngqCZrmSFjUNOu/8jCIvKtWYl6YN3Voi490EoYchRlM0oC2JhfnCsEq+nfFFJLhfWdLoq9G3+92R2iplPhFkTyK8cYNOb0H
# DATA h/0poJ1H4JlxMJzESdQHNAK+kCQVP0t6I570ZRApb8uqMZnWbqZgTx6UaQyvaKGgyFveKgv70ixjp8ukg4CnyQKhDCubSNA1kjBP
# DATA +kkgnzvLL+CnRIBtxkhQdrF+hT6HMJ6CMguZF766/Ae6Pl7+T3LMwAsmGufhgilOZicFELmhiyYbVmeaxTfNn6AnzRxu5DO8u8Pu
# DATA 1XB0e57WlmLkSt7XYH3/EQGWYAJXVpGRSCZeftKD64rBD3TKQYlA0o36w+OK47IfX/yr4dgiZrQqLlCGXyNC8unco13qux4563Zj
# DATA 0yWGHRbRxWZjc6OkHSrE/7O5HSJ2YSA1I5VautPl8v+JLorTo6et42l73PkavQCz/f+WV+7eW7H9/5aXbi8vfev/9w35/+11wbbd
# DATA Hvf6APiQgKEF8oYyDtHjt98VUixm0+XjqET6996Aks6CJWJMCabPslwAjw4Hk/4c/n7JyXTSUy9QvMx8HoD8HbCLpIILHXYowmuG
# DATA 3xy5/YW948Th7zjK3bmb7XXRHTypPb95c5jIJAHifH241lp9iC7za4bCd6af3Q55NBrnGPiIfUJWzcsP4batIyA+kzY3DMcQ//01
# DATA PBSviGV9Mwrw0yMhdD0FnKqLj8FHBuMJfnb5q3imD5+Ys5ZxHMp8IBKC8KSHZkpjkrfRdmOha9lIv2y9hjcrT9uCQcvJvntnKQ+g
# DATA Jr05AWX1AHpUTE8oEGhkecmD2Tc6v0el6s9GNlqdruz9Xr/vAknqVrLMabYhjW6ZWsEk7Tip2mmfPrL102CKRevrR6hDB3L4QgUI
# DATA CTLRFu6XsOSJYyZoyQOjGpm/zfpxxPmsfX9Zxr5x92A4nLQkOy2IaSuxiuxwIq5HYpMJiWbYF5JMjVUunuq3DHMtawAJaDroTWqp
# DATA ChrvRcSH1aosTXnU7rXQ3ueWH0ZOCuT2c7lXnLbH76NmnV4i1BcCy4hZ87iHaHliusvo4PWj4YHY4GLQgM03Gj4VL/WHSQLT1++9
# DATA 35WKSnEXm4zbg6QHxx5eLF3No5jFl1c7MieApSulqchwoXATOqe36IaYNalDhP4oVaGpEIsgT0WnR1lZJyd19KOoyfQeNINFSmu1
# DATA P0jVG9o1mppDAJXjWRGV3Ig4Z644C9sH/a6hZdweJpPa4jQZLx70Bovj06h8FHndsJpJU9EhIlR5ChcgQ01naCvRI97YUDGlUBdk
# DATA D1d9qRLzSlGXY9pLFcxzbq0T9RLSRqDQJFuV/jx8lFGQb5WJcwYrQKG825EHZCmioGXRNQ5D6IrpE/dw/vb0pHd4UiOZqYJfSlIq
# DATA MxOHidcJWRCzT5E0xEcp1iZ+lJ8AhNE+0wkn+OipKIQtFGLxxTYziAfeCc4V2kc9OzTXaK6Rz0mknKbvj4c/VNCVL4HjgBKRTBPI
# DATA K05TblkoMtrlfmbUGKgvxNv+PSRSsePTVxyN/An7SAme9qaUno1wvD9RLPDFlzyH0haippcflMUcWUUEUbqFxCN7JWRlrCFRpWYM
# DATA iyMcHa4tHaU/xmGRaKkeguOmG1hMc6EcP/yBdHpJe3zaAv4LHhRMqkh09hlYDB2CDFktNmOEmrbA0RfELmXWvyp4jKxfppID2QJ0
# DATA bqDCkEJwJVqNQI4THEyipI4BdRX9eEFV0Y967IBvsIyOC3l7OOz3GWCpXMbTGPtGvL1cFuyHaK6GuJCa0Ynf8ISBtCIjQT1ntdXD
# DATA w+m4fYi2i2XQltHG0dnIJadqFoOpM+ROM16AhTDemLV/PNnG0GhiZ8W971TM19OT7oDB5jl4rN3rG5rLcGfs3psm1QwukXMXp5G8
# DATA 3rboFs5eyD8Vm/czCH/92Kbti0/fjMg/CX2a/yAtsKkiDPID/kE+/AqqADMpOEWjB6QFRqt2RqFoz5d5JDF2GO4BQKhTNp2vHaMt
# DATA JxJZ8F2mpRjuEOKCXVM92qkDzPV6fScX+BdXQ0NKKvy1sVxtKiwq+ay63AS1K6Dsx03SI5q/myxT1sosk4LFuJqlpmM2nyX6aqe3
# DATA Fxe/QQd3oCLfMv650vIXPTe+eFEsuyOggw9BpT88fN+7l4EjPEKYDPgGKb5ttdZ26qt70Qf0ZWf93R35eXPr7a2HD7fetSQVQu8X
# DATA YuN4OgIoHIlPcjSG24vj2IpY+Q74ycbmnol9ko2F4uOhyDQA+o3WxoNNV2n7/e7ZwVCIRxuyp4ViNiTLXL0KI7QYs8KG79nXUlgm
# DATA Y85AASZum+JhAf5T4icArNKq/zBDM+3JghqQ7OUtDN5kZoDFxEqIQQFH/A/DWd9M539fIRrC5T9gxA3xyrA2KrbNHuZ2Mgwf89kz
# DATA MsBuwiYHs1VldDBtFxjM+0+oVvtFqg4tMEApUcR/bjYGSlRTbh+DK+LXZALI1P8vL929d+e2q/9/fenb+P9v5N+rr6iLN2QgH51N
# DATA ToaD2ws3btx4yKnbIRMQUYl0UqvAPuFU75TGHTMcIBwc5DUYD6fHJygRKqk5t2HgpJ2AQUB9PW0fkqUAgF9QjwFHDv0Iel9AZtmB
# DATA mOBk8o5gjf3rgBcQIqT6DK5WE2o23fgAPMOyNmBj03FftFUZU+9km9zZEvwMB8eC6gDxHqMV7fCA2MTBXxjzfIGyk6NBne31LXT1
# DATA F5KckSNhYe3hBtyYcM37sMCkcpESRrywtrW5JwSx+g5gbe3tbD3E4rYYAsrU8bAfL+zWd36wsVa372AMUocUo9SIC483N/ZaO1tb
# DATA e1q2CTmLLWw/3oEUHpCINKXO8pNl0fLe6oP6LoZIoRaDs7t0hk8HqMjBSClKMskwtJT1IubUnmf8Ajhz9AZiKRm0tnckfzkU5DwQ
# DATA LxQXHq3+sPVw60Hr/nt72KQRNq/UtpRCajw8FnOdcHacsVxpQVCAoYho9qWo+0SHx4hdsQ3hk8lJdAAmNrGPxDyMqExS4uweUi6V
# DATA YnSC1+T204jJUEaCwx6j+xtRXA2Umq0eZHzEB6yMoiu3nWDDyqOKHi6wfRRiNq/4IqtNjHSCrJ1hFw7RnsxiLjsh9Q+6UJrCxqjv
# DATA uCsDoXmhRS04JzqpD+fQolUnHHm4YnY7vubmMdKNn93nwU59d9cWu50BU44Uua6oUpDjcnJuDoagFsMIUPhPIXD/ltVYM6ytBiz5
# DATA APL55nDyNpCDE01mVPA8xllC/xzKrIF/UZ3a7awCxrfoEdyokZIASR1B0hnKJTGg5MU+edIboi5ONtDg2psKvQBeEsxCbKkupqEB
# DATA HiQINZHaEAAOJK8mQbBgPtS+ULDxngr5MlFIBbSmFTAgPytgSxBBaz2VnSr6o28Yo2g2ZEFwfTptPysslXApyu5Y9Mw0i16VFeIs
# DATA 1Jcaz6j9Wk3USi/iNsY1BKc0CFHYf7a0VN5/tny0/+z1I/HhO0dNTpmGZYviDrqy1FywB8ELA/0uBJ7eihrP47ZeR6wJYPSJiVBB
# DATA 8R3/njeLjfLKnarbBmchXKUs86KihVDmPsxpyO+EfFqpFpe7kX9X1WE4Pi+wHeOxnKepDad6De6X2RvU4XnGRrVvGOpOYXpYSW+q
# DATA YnofwzsdyVY8d6jY2U9KezHqdznaSk/Y6ARh0tn7k4vEPMFwylOCbtURm/X6XNWzckO2AfANz2TxfMiKoYnmEjdzLOoI5PaDQ5qr
# DATA tDal678HWK3E1AXn1m/jbV0+pnlr4LxVm8E0jXoK0B2lwNs9mZ4WVKUNrLCZWbdgDoWZPKLopxpF5wzViVq0VA26fLhrxZnA+mhS
# DATA BMuL8pnr9JJRv30WtTGirg25GaIbSxGDDdyouP4H2SRreAV6qWyFqGqQsj48PAKVB8kGzBXkbUKyvhUtyx/WxNQD3+l3BwWa11AG
# DATA DyTd3Qlm1LDKcuI6Jn+8YGMTblqn7viQ+Nvy0lLgHSIA6txNLLNotuJ2KTGORWPL6MeUfkMyy2qYhTqVdvvtUQIpTnC1xEsWVRaM
# DATA do4EOSQn1BDJQ0+BCIM9weOr6I0AIsJPoSM7krqMduUj87j3j5Rzwc4P+4IULHnIcLKUymJBLMT4JcJHf3jMTJ89HfjMhZypkKoo
# DATA kJFTchVMeeHnhMwbXbkxQMd7heAlqtO15EjGNl/6NZYBzXQzKvz+qBNWr767s7X58D2pU7WUrfUfrj3MVLZ6CAVKFAM+6WfJrLqM
# DATA VZWHoFzoPNwSrOgzd6n04lUIrkiGXarHVoJR8vvVv1DweABwQJaxEuimoSKIGTnsQwrjo47rB2VwKa1aPepwXL9Ply2k7gJdgPhu
# DATA BXEeEx0EypcjknYKcQNkBMqrNxkf4Qkev/Ze+bXT8mudvdfeqb72qPra7t/F5NpXOT6lMx7FiCZ6JdA9BFJmwTdqirwkYhVRG08n
# DATA R+U3IBoVRp7UYnbzkDII90l6HvnDYjQmprSusT9toslFlavb2/XNdZcUUx2s1HSDRpV6WnUd4FPmP2YIarINSVxxpZyGPFrKs4N+
# DATA LOatWdzAIUwSEPfgypRNYQYTo7xzEt3KY2VyW6ROMU5OKidkBvjNzhRvEPjJ4rPMr7KnxhRnaYak0sQYHbq7aYvPNXF26x4OGpXH
# DATA m6s/ENOwev9hPU5lwbIv/tLMMn3trJu7QNK9/r6JmPb5HA3HElYEg57sVT4VPIAhkNBvEDAzqFzAb9BxQqnstjZ2d+oPCrISibWR
# DATA GsWSYxb1DWA6OGzTRcOsn6E+LMWWbZSj3ifd7vtSoPHeL9vvO0ME9VRN1gO3jYJdOkCjqQac7BFTMDC+qDAc5LjNmqA/4r9gTJ6g
# DATA 01vhAHl2Y4UuLKpEowrFxkJq63AREICpELh+cz0MHpbO6jN60x10+CYDkwzZZgvjuAz/gFEDokHUvMmg9NH36+/hTzF5nut5Puge
# DATA 9waDlIru1x9sbOauCtALqE9w5COgh64dlG/4I3laCLngu/pX+cyhV56ouLFTX19d26uvR0YfmngGixINrhewnYqsvhDXH8GjEo1p
# DATA Ze15/lUCQvn3WMugRbfXBuUxkdfveRUA6vpk5l6uRc9li5S5s6Q4I+dllV8DqfZYzKEshAZPlY/kpR+0ytAU5k6UP1aO+8ODQnxT
# DATA KjUa1Xt3QF+EhVSpYMuJkFC8t2+vaOgwahLET248Q5uAIC62KgHf8VidYWbFd+jKY4jxeKwH+J0x3+BGQmYNrKJhvN4sFq/9ogxz
# DATA oc8gQxrvdbOmJHgghRImX+l4epkjKu3UST2vMo4hxueY9AbT7kIg0MVIYZ3O/3OyT/N2RGipSJsVYM5wLxLc7u/3k5uFt6rdZ2Ac
# DATA 209uFd8qMCRMq2mgxzRvFkXBGhSu3Cz+tZ21Gow1lUfFaljnozkrcZ8PgE6eClL/APnKByzlfaADIz8AjKW33u+efQBHJijJIGb5
# DATA g6Tdn3zQSRA6AAbTWG5iyxspsyy3GBVeaRoeb5iie//GfhwXg6+KjoNCBGsoRn9Ti+5UUwOUHJ5K77h7yhMkvQ1D1SCKyBC0GYXn
# DATA 1H9Ef8JP8BNz9wBfIDaAB5DT9XPEjKyJpyWJ9EI3emMv0nkDf5RPPbVVMg6hpoxB4WNcqvALb/VOi4X2dHIitvhPUJUoCKVRrTWJ
# DATA uA4EAXTHH4iF7B0Wgcb2dwGTZhzvLxt1m4eq20LMbYjKGjcEz3pr/8AiTvF8t762U9/7YHt1d/fdrZ31DzDdywd8bLbeEufmB6LA
# DATA en1zb2P14Qer2xv0bPXx3jtbOxt/twppkYpupdyYGkyx8ff74/1B81YczzeA2UJFYz/Z323efEu0OkuU+eCvi3EpVTjI6sb+Qffs
# DATA b41BmhBQad8PYpsGsuovACyPeL3Jf0Udtyrl5s3q4iJMXbL4vWrzVpU+NW99z5vD72X3/tnywX6jsVR+q3mzEZUXxX+/V/5v0lrk
# DATA vSchvQ5P2uP2IQRYIzCP+ib2E5YEBan5EOIjJjHIbYJJ6bdxM91eicjH0frhlVq0vPJ6lsiqBLp1vi5GnLMzoajvdjIhJPdKtHfS
# DATA VQpbS3VHmkrwHCGsdnSrqAAMH8uDtpZa3vzEVVh+pMy9E9INwxsAOSI7C4/k53O+3PYBsXfSUo4oLfZTKWgL/A4ZwaPT6QS8j6OH
# DATA +Api0JegnwPBjibYYfCeICcB8bU9IeD5aNI+Nkzvo2HS46uyjvYkkWen/mhzdQ1STu3Ut7d2N/a2dt6jvMCTyWl7sKhQb8qqu679
# DATA LBUbTdD5ovMdaFN1J59RfKf+sL66W1fRntKsx04rBa14imUiJnHSVY6FVDI9AJfaRWxx8blu+HxRegYt0lq8pdw6Wui6UXvueumf
# DATA G07whFOW1J7Hq4dwDoFaBBw4ICAF8FGfDDrc/C2UaEuQuV3UW15jA2EVBPLyITyLAzG68WNBheXVY86LrZfAvEfE5/Sm4fjJ3jsF
# DATA 5eRhpMwAIWzcTUbDQdL1bqD8nGSilbv32JMErphqreH4E8XBKq5LXGkBceZtNBOo2CQq4xhWuXUB9fIqFCO2Ao4Rq2FUj/YxKrU0
# DATA JRecVkUJPvrZV8Qh8yf7HcHT5X+AT7aPnWjNsd1mZ9w+AltLL8H6MLWmV2gkTnSZmtoqeZWBc14HGAt4oVthX/yMGZIsSeJNNWUl
# DATA TIEoPCvWpIgjF/8W3xLTY9Y8YxA/qO/sCqlBKd/GeO+eTAXrLpy2R4CoyvVJ0HPI5KVRkgZnBXgJ6HT5zut33rh9787rZMmAp+Ik
# DATA wiqv0heeO+rSraiwVCqKfVC4E5Vxd1C9OmzWcqepZlpswteuoE83asLHKYDCrPHjAGHczoCde9faxYgrLVF1c03D7h4kImSqYvnf
# DATA 2L0WIn+YaPJvXrMtnnCsg6eVPSnmolRQSiM/f/x4Y51fRfECP+bcWf/1cX13L71fiXg0Mt1QWjJi/lScOvIbJ7lVUMDVGd5v7AAR
# DATA cAJbMHC3xXfbRCbGnKV7yq8Qf7y5u/p2vbW9uvdObPUon11TFvasmr5Xn54zRUl6sgxoVnqG2mMXDUuXTwfEMohEVVVCNZVryTQa
# DATA Up8bS01H6UfBomiWM9ODqzeKxNdXt7dbdJVCsTqE8QWezrWIRsLwWaY+SSlqrLEZIRSgh7BVrn+vW63BFeIIED6f37tzLjUNrGHw
# DATA hyQVAQiTS3mADABZZiNUGvSut1cyiejRxu7uxuYDOQF8KoOWAjBfT9uHlUH3KVen4H9LEXvdlqT7dSU5aQvJA6WxTu8YRL9iwHcs
# DATA ne5LQnwnpWuVmj93ULxlRUBTBXPjFr08BrxChtSXmAiC7GKskMEbEnAQ3AMxVFuvHDivIOoYO7ILTsKYgIX4ybA/Pe2CI3DDchFU
# DATA 3pENfJ1UUfgJkjdRjb2joHKlYGwBLMnMmfI4wQMpIyFoIrp+eQ7YwGLy1q4UKL4bt+ysPMircVFIJSvNYtPQ9KhtKFbvbAQXr/ig
# DATA NzAhHgkQjplNUQM+Vv0m2b26BXEC4ndgVecLIe8F08sAjoqG7EgzFL1p0Ts31Xq09XhzDxp+++HG2l4gGRpX7xjucPWk3ku2GqJ0
# DATA +2iRiMBGA3JKUO9uekmr/BRpCdRTXoQdxD59VZJLwacdXQTFqvQ6CEfATpZVNOfOm/eJl44ThstKohg1sfz13Ad8BcDdbqfFByke
# DATA DJ3p6SgpSHt0MRXVggO2CzMwX0FJIK74QNiQqzgqEH9BvYF065ToFi4WrgNI4QPeJj1QTJgYtyoAhoNfovJ9NL0bQ6PoitC40BGE
# DATA ImLxJXN24CfUcXidAvAOaHo4KLNnwv6AnyEsrQ3Hmx/rIkS6OvJiMeKAjRIHn7tL66WO1NgCPlRGifAjDBEk+3WFoRGXy4PhU/GB
# DATA ezN3TWOaqdQa5KUAAVKEBAs6+ckZC4yG5GJogAAAFzDP+sCxzlTeU8EL8VB7U9IdxHS2O9EEsGPoWO22xZGN0610QKkipko8kH5w
# DATA ZqQhsERNKZu+lIApsTWprQCj0nEZWno0wV4zBTP5jGdcnANdU27MEte4Y7dXou/WbAGoFt1Z+s49hVl+om0KrBslHOP9MULsoD4I
# DATA 3PPjZvHPSG6SKRt8GUn5aKJGqqpislutntixrZboQv+IbMtmxLJ4WEknO1VEX3H0G+Y9RzWHIhe25TvCG/cIs0733DMqaz/pcr89
# DATA 1YQ1LVn18btOfIIOWSd9acfvMxq0a26vXYs755N3vN17MrSLoWdBCAAvbYpwYsN/pOzmVEqwVtmbMPyERXibW3utjU1xEX8I3mC6
# DATA aakmopobMX8PwHR4JfS0gEMXE4xUU4IbgHkfnh0vpnDnwJk+lHFKXjBxYolyPB+AzBixa/B0kvaBSC6L1N+6IVtiSuIMUGJfvzHi
# DATA YKAURVysLnsrdyD9CBTP57oVVne4k5q62woxNIXjw6Vxw1zCk89T8XUvgNOx7FVgOrbcENUmNXwRNV2jL4u/1TWQpxM5W+lj4gij
# DATA 2qLldw0JccixAKpwHJlcJw/4B2Bx+dYGqm4IcR1DusIrxKsk6rTjgDDMUczZtIsXMBnwSBc8I/4oKut3zUCCJVA8vr6ylBKnAu9w
# DATA 3Bu2WJPxk+yLURMUulff2Xm8vWdxJtVlHJmohWDHhQRVVf0ApHAzsYBJeGIoZlIDHq66d6A97BhUM7EDMD47QDLcNRUwZRkXRxyc
# DATA Qmt+bhxXfng1M9HDk/bA556oM0YCQGQPMiGAwrh9SJg4QQ4jf0SdqcE404K5suS67XVwELj/ePc9z//zLBRIRd7D/jArgHh5IsS3
# DATA 3k+65g6kcRdDixGqZR3/pLl0pg/EcHUmn07yUTY3fYucDWk5iDMrWlKH3Lwnmw5VVcHF8n4hUZaMK4eQ2Y/H7U43x9mezuGR4QQ5
# DATA lRgaKiHM+aeBColi+LTV6SWIW2ZBLXkDgRBC2U9kF9AgkdZpeyCq65DNC4l15ji2Vx/UW482HuygiwkOZ2PH4gmpewC+puwA+ulr
# DATA pX/2Js99cs7ePIY6MBTDnRKf45+9tYyzN/iyZpl4cKuv6V5dc4scDoOQ7c8e2BUOLLsC59T6bsapNdf65z8xlCObK3/RQQEBdRRm
# DATA r9eharIeY3GrWtjW+jo9K2YsojEnrt7N3pOBiG0nv0YqxaaoUgiLMROpkHVqZYR5AzBAA8DQhOY4tqTssBZSvKdADLVqiypUPzD6
# DATA 0qP2M1CCAQ1AAVc9hy/dB+UPKuVS22OQOjhVtNhXYukUMmV1x9w+POh1YsloxSMQHdR5YmmXLEePELEVrohVZRHeDMFMXBd39loq
# DATA gojlpZof6rQQdvdUJ0tOUT1QcByX+eZTbj6/fe98nwuGorrmIOGULW4N2Ak0kcFQAFBrCwuwyJascEUB4dpvhHOx5isfYs6hXKzO
# DATA uGD6x1ieuyMZ/T0QA9CPMNNLE0Gtx+Ae6KilZExbISeVFt0KW4fjLkc/oUQym1lSdB4ioeiAP2O/QG4bdkPMtyF86rb7BSwlzAIa
# DATA 6hrUZFQn8b0YEEhSIwxx08i9WzOnT59cCu7bWEJD1CiGr33XLLqq2dfyq5wD3ZdmSA65Fon3pSTfa79HvJT4Fjo8lBj2MjyZHKMC
# DATA Ea4qbTwBtjbWHm7osfnpV+nElapKxLUBn9C4mbGa6A/BFdNaptWLe9JULqjPzfBJ6MhGNynpS1gmOAOHApigTm9QM95cr/9g8/HD
# DATA h/gLyAVy/1G+KfU1JEK8vry0FJbBM7b12taj7Yf1PTz57a2djx40tIyUJ3Sm9DnjqK4m4fSOTCYYJicOkCeYgNlTJMPlxWcpglxJ
# DATA sML9vrVd5/0eFDiYMxmgHs0AHlCOPWZZW6aePjNTrR7G/glctFJARlA3eG/JTVyD+QBapN3kcZK63t4/PvC6p3NnccquxJ6aNiY1
# DATA rM0w9vYSRke3LyvQhabeSXeLRsYkBOcJKt2gRZ/gAJ+nI8SgiG4FGqCn322LHgKc2cF4+DSB5MSstQDoGaCASbd/VglzyzR1SOqF
# DATA P/3HXFaWdMHNIo+AJUZMl7H01Uw3EmsXMWw9e6fk0CKDNl9um5pBqMXsNnHIaEW0Tyc/j9N0PObIQ3hHmwXnDBEtplUb1CXfvMk5
# DATA L+P2EzF4dHOoqpfYtZyda1SXtNsNF/QvsgrXTBRyQdgMGYsm5dw0+x3Kew8km3JD5cjA/NCjNrIzYyLHVqvQGwy6oaBcfI5xogx3
# DATA QK7S0tHateEyDigClpd8EHILMMcFyYEJvRWQW4Kiu4uwrfvp4GyL1gqIKQVzQ8KF8fvm/WKmViwosMs8ZNCwELU2tlK0TPb8ZZ5u
# DATA 1jRbVBfolH+74bV8hj4DWFcputkKB7jqpubuMbf/EO+X1oGmtPTS18G/e9MvLXTlLxk3cR1LgY4mpdSr+dW1zilql1nsNWzInqXL
# DATA tTQUL6XPvKKlPauDqZ2bhS54pQEoxyZadXDnkavtMux8TYH7xGb93fqO09Cr0dagqzB1UdD40VAMtN0HfpxMj456hz107IK4Phmj
# DATA CCFaoHWAWWmLC9xJL0FQGy8U3QTqMjkeoysoPEoJs1DNz8OY2C2Yrga4QBkol8VqGZ9w7c3UEPCXR/bKRvjKeWdIqTdD6a48X+nC
# DATA FFKkS9dXrW13/VmZ9YTHdCVFfKok8s2o39NU3Z5KPuwAU0pVw8/U2X8zqnlTK//nooLPJeNep0J+hvMSBJxbheZSw2cS8HUp3w29
# DATA +1U07q7eOu1Ef2m/s1zY5Bk6697gaBjSzHNYaRZcuI5EIgSg3HUkJ3PqueF304QQ0q7PILnitSjOsResPZ9NwtesOG+FbfSGWpOo
# DATA 7LiaUx2HmiatYucp63aI+bJaHXtjn0roBgakXzNmOnx+U5SamzXaABHY2trjeByLi+oSLIj97dZ965w0cQgwiLm1sfn2VuttscG5
# DATA PqDsYmo8SaCC+ubezntmDUjYjgOXs0x0psMi6RwOC3Pd/+39aedgMIhPj9zMFXHxbzpxD+X2+fjyF5iX60P4ankwpNyLZErAWgbM
# DATA RC7FMym3hQAA/SvLsHRHV64qb2JEYQ2iCvOE/MzUWCMts7oaP4fO2u+kqao1yIA2JSL9pJRGz/SOhgloEC9QGySMhKTcoen1cOVg
# DATA niNF69GNH8jENHqZnquP51VObPNcVniuQjzEK/xbeAOf7w9uqBCA9H6EskobB5M3oOi7+ioUbLc4l6uP3JhwQdqpr66/F8/Tlbmu
# DATA ZVe4nlkO9kwFanE0q3ylplfvio5OJkhDoHVkU16UDQgF6pdZN6MrN/9qdJ+0ytAepdhFXPzT9hlctzDjUjsadAE3fkRZYnSepcrC
# DATA TO2somee0FqYrqSKRpaSZKCEXawunQ1+Tdz5nzUztnKsQVa5KuTqhDxzn158cfnLiE5S2WtKB5OP7+obzEFbSFYl4+gyrJgS4DHM
# DATA jU3j4DfFllPp2d2usIXCyz4XQTM2R+vRxu6j1b21d+KXWWVOrASL/K8Xv/Gzpf4eM6VCOr2fUwrBeMaizryu5TF5zhL1HLNrtpAX
# DATA rjpV50PtBrKd+E4/2amIijOrd7PnOPkfjDQ6rsPm7HQ62f4FYcuAnWgEQuLMHEXBXp+niMtXMOxkaqO+ViP4q4iSxlcPwpCBIMII
# DATA Neyd6OCMYkxHw95gUom2xSRAIHG0jYqWxUF3ApfsQK2sbIDo1GEJ7zeijehwOIK8ZkrR2em1jwfDZNI7BBXmZEjny6FMi34lk32K
# DATA Pb5lQtjnV4Ma22Gm6evKvMgjf/Jt5pYJh0MfSrnC61N42pepjE0mLVu4Tnr2aBkV17QoGIC/+97uXv1Ra3t17fuQMUV6NomL4Pbj
# DATA vThrpMG8qcYeWMOTZ9veBoMOEYBjpH/9blZLOP+zMrYax5RM2Mq33qDC6krqPZ44N+DNSYR+Nf+QXBIUXKek4v20l4hJOLbBfzyV
# DATA UmpplQNm0Hu2i/iLBTPHZWXvhFIiHj/qPdsYlKwEmBV8CXkVvSrTAyAwQGuCryamcga0gWDt4R3nuriI02BA0eClqN3p8H5PpiPR
# DATA K4wEUS8WA+8AegvfTgt3PZtkoG4FHyX6XsCYe+4LTQnnDy2E04oWzbwDxA5PRZ2iGlZ1euZVaxMSIsGofyZjycQWKCGGmPPWwbBz
# DATA ZuNqYCF14wzYI7qDTkviChagVFohAlMsxGsEoVkGQAyZEVMCKgaUlIEKLIjFEkIsItpCnLfph93B8URK3GDMgnG7/qb4un47CY3+
# DATA KRqmScTAOqwpP8HFS6M/MzA+m6hMOAAtnhFuQx7k+ZApGmEFQDRtj7stRgvA3vBoGR/BBCUmiATxn/sISIw3H2yhmG7ZxXMPKe/O
# DATA 0m0QsKR5K357a+f+xvp6fTM+z6HilbcLmY0UfDQf1PfI2xZ/ITUz5IslOSLOtofrjq0AphnNG/vChUNkc7RP6QgSEHwK8SIouSm0
# DATA fzHVzzarN0qLDVWTFdaps3m9PT3upnZUojOm9IfebEp4p8VsXHDCT4Tb4crXF0GWPqfYPKKf06elq08jERxH887fGwolf8nWLXdk
# DATA ioK9Eu0HIo9z9mx7a/dlu9ZHjqwozGBCLUjg6HPuRjOTxLg+wpZWYZ4Wb9sbtwfJUXdcrsPhRrGCrH7jtwVlVHqJYI69iVbNLUXf
# DATA hVtLQZdBlaUNknttxMw4nwYCIq0enjsI++n0pZjpjmGIsFCzRITD+ZkwXugr4AKBeCcYF8+4ZDvdJz1UL5x/01s2RJjY05ckTtx8
# DATA i+1Diqf8y6TKlbv3/oKIElYsgOGgQ8O+DtrUnJrj/6FDDdmXJonRVqyQfKT71cxP9itXOhtSiZzEwm/J+z8Dedtq3G+IsE2a9mwz
# DATA 10HH6TK1dTm4Y10OwHT39tbjzXX3cvC1qkWtDn2HPHiUAgi2k+lbSvqeO+KcylIj6TFdQZfkrqMxF51hS8iDAA9n3THN34EnhAuQ
# DATA WkU65tAy+V7zUEohAhqvKKg+JGHjeRgL0Hk5ZO10f8evhdlhy4wpuLu19v26SeVmfZbHKHrcmMqniVRAkYtOSaphCHMdC1WD1Uqg
# DATA 63umYwIrqvBP62iIyYIwwWoP/OE5uSbQUasFUkyrFcusx+MEHTnE/sPPldXx8RRgDLfxF5VpCyykLSEDHbZaReNNyE/WavMrBe3i
# DATA iM6b26gBZ6Bh/CbuZ8PRZFG5bErLTbAy86Q9PBkCsnGNQI5RPNROkw6yAcKky6BTMRVliYSJZWVoSTNzGDIOMrMQKc+Lb6b93m8f
# DATA dPsZv6OZLbsJ8AZNrwDVphm/M3pvRgnGpeROcDArl8U/UFrqnyBUFQ/T7rTHNtYlF11yF91868/gLr4zpXw35FZCe1vBVkOuEKAV
# DATA nVRBNFSxQ2F1HNBCmnkD3yLzBn4UE8afcHX4M64Ef8ZZl+jo4XaJgkycSQDed5vi4Cf8zDPN33hWsxvxqNOCdLMhXN2mczXAO0JX
# DATA i9iauq5iBR1W5bRlV2busYwaNf4EPsSvvY5emxAqPeml3aqKC3/17b9v/33779t/3/779t+3/7799+2/b/9d17//De0bttMAeA8A
# END_REMNACUST_HELPERS_V1
REMNACUST_INSTALLER_PAYLOAD_V1
if [[ $EUID == 0 ]]; then
    bash "$directory/installer.sh" "$@"
else
    sudo bash "$directory/installer.sh" "$@"
fi
