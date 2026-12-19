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
HELPER_BUNDLE_SHA256='564d4d54d95c806d78076c89feef8cce847bc161c7f7425f2c18b88807c929c2'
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
# DATA JyRG+nrNN+8SFTbajXYH6PvO+8Hv/n0b+98o4P8G93/3QTvL2/+t39n//9b1fz/DWhHBzFeHLhaS8Cblf7F0UDKdrkjhqPvpeEw1
# DATA 0pie/DDFewTvq/vL13Oqb/FiMUvVl8tfJHP1GS+6mSQj9TVJf/PiwFerZTLR9YGDBfop9Nd4Ore/c8lgzE842ds/w1svyhxmFe/5
# DATA 8fHZwQkmZ1S+mf3QPzl4ebS3//r0bPjFwYtXByenwy9b30Czg6Nn1OaHPnwarmu1d7T/xfEJ3WhOrlo8IbYYbVQ/ndb+mFsOP3t9
# DATA 9OzFwfD0iz3gsrsV+xaQyo82at7zwxcHp5iOUslv8ArneYqqit9st0TeaV72m6Ml2JcXV4zFhu9oQ5Zuj5yoTzlRoltatrdy4duW
# DATA lzNQTs0tQDi3Rl6vAhaeam2M0FLiKMHfHeuYJmQJaL7TsmCU6AmJAed8t0wp/F38ZPhRe6wqNe/l3s+GJ3tfYWn5vltEgx7hgsOz
# DATA du5R7mRZVMXFVnUNsTJ3FIcAR9WpiCGRIXqurjgZ8eUmdSJwXaZObiuxOpV3Zds25IgvNcCManVZrrwvwnv4Jla3Le94a4vSVajW
# DATA lPpP9dOdTev0A34/b2xe2D/VPq59WlEx0nvPOMj9BcK8BCpdnAnz9Yd4Q0KsrvOQRE0M+yzp6shqZVMdoqHci3HCR8SWqzlsXqwx
# DATA jqEVjPBK6UWsR5RkgA6s58iVY6otrlNU8+6rPqDObhpoVOnORkV37awjw4B30iR8dGxhv4K3/iKuR2k6qZpO4VdrJrpUNpAKbTpB
# DATA J0uEXZvA+LFaRd6hIaY0VZlH1vyf+K37FuOZvplPlmOcpst4Yc4oCa/FoiMzJ8xGX+vS3pfz5DJVGTxf9pDbNuJZxNk7wJYfzDE+
# DATA NLczlUGoForEYTKTh+c7m3iqB/u/YJDweVkJZQSrig/trCIUGc/2zvb8ilRQtDcGPtzf2//iwLflAG0Q9b3TvqO9gP3Wao85Wf96
# DATA Fr+d870hzix9uarIrAfOi0WWrpTDRECZhfeu9Uu5kNHoGDJWMAtBgXD5ES/nAi8Pn1eZDfmfMD8S+lQQOzQqb+cgtEi5dt6UJamO
# DATA NiobtfPWhWaLVBxKszud0HLPACBQoJtyMb1B8DYrwJ37XfwMw9XtXWXqJAeqeso0eJtMV9NdxeQNh3yw4Gb+aHkR/18wtum0A1YM
# DATA w5yU1SRYUE0Hc8bfOnSO1MgDpHNY9woQX80PMmwWB1MzFl2Btys/0ymEqswE+mw5tEPCAbiCPH8EvFTrbJmm/gQzbVwqycs6fd0C
# DATA 18moLgLrkgUcHn+A0TvtQX/rMbiSjgrjy4ytc27Ysz7uHIuYxD3xrsJGLN2hLcKmjlX8TRiuomt13NF1pfDquXrr4sF99XqWreZz
# DATA ykZVO0rBXan960tYhk7N5OK7y9pyqBztVo3mIOtbDclCiy4cd6u9cMeMdadkj1V6ip6qylOy33BtSeHWpwq5JIo62infkMbuBzMv
# DATA V9iKqtQ8N1VOqQB8KqeQNlaORFw9c0J08wLWGH6a3/4paPi1PxWl809Z4/wGVM6aHB19hDh0sItAUc2cgqy1sMjFKjQSEWWktsjm
# DATA 0DuAfEu8Ax6mC+zBVI/5tnCrnFkXbkxOqnLHDAvmZGdy7nCp4Gr6P/adRkgHimF/SziwUJ7ZDdlq6g7v6IBMAKpuB1KYWAmP4GNM
# DATA W+u4KG4FSxZxpXhJKAO2VpeyZFI20ZGD73D1d1iE0el5XZ2JT+voImd0tlwO8LwrN3vksjFJeyxW6bHPADkcXm/jO2VpyH11VVES
# DATA aRJ25SJh304vuuIvWy0kKbBOkatmEH/mFnkFgZqX8av7+YDrcEE8OQzBj1Iuoob7oOKIGGE1H+1qgaMxcf955qK2xxeLr2E9Ts9F
# DATA FqQvv7TFMbXmIyu1Qr15uf8SIXfp3UJuoU15paj1JK+uZpzifaWAO+ui0zXEr6/bK5ANsC9znkOmfg+RmeLR+qWS5NtCB7iJrFdg
# DATA EyhfVJ01llrd3qBWUxq9li+OIaUQDQxr6p+ZI92ykrhHP/5YZq5g2MEx7orLr88huqA7x+8kZZrT62mxqxatqLWu5durKnB9BFW0
# DATA /ukojqKc1m8p1Tm7Uc6M52zHfAW+e4zIOuivYCPYFp0YwzhoRA6+Ct9ziebW+WDnosQgdIxA2gbrTT5HOVLDiHIhX5H599cVV10v
# DATA dBTuSqTPLxI5ic+e2sao3xWrSIasa3K18nXJPkAHbuNz+A8eX6Z9n45+vpukjc9wnQ+Pq9x3rdRyAJLKGQ7K9ZU3HERzf4TMO3Cn
# DATA mRXEnlIB5cwyzUJcw2zolEwCh+fTBbuVxQ6bQZKBbWCZIobJFaQqDgIVy4/VAhuUB6Qrdh7iamcwBxBXt/lFzHKOCO6URCR3X+py
# DATA 4GdgNkqlX/1iQ0r3ai+jeaJEL2MPa4w8qZhxGrryyDff5H9+nAcCrxkvkKjgsZI/6YLCxRrhwkJ5/JZ89TQzblJjylI3dNwMtVm3
# DATA K1rVPJ1XFZ+rrePu+jWHzaurmorPtUo1i+JFmUwJAxBSdjW8h0RKulrOV3RuwBBm7QEa5ncU6d6sodxSGSAnHB8SBXmv1myc8kEj
# DATA AuYsWBzCL9WiPocNid7q/BEhVB8xYuHvOtpC3QdB0O3Cn7JjOZjdT0uO79dtBLnSxeLbmtPxb1ViZGiVLeIsqzLecAOTyo0VFQiq
# DATA 3aauqC1CgwWFrtqGi/qQffag6456+bZWDb3k5+wxAfMTjkSx55AKomDjhkxdub60iy3/pog4I6bwRl5G5XkC9P12h/6LXLvZvFDd
# DATA sP1CD/AIVDC7jNE7bkuyOr7g1pO0pDl0pKDAIJrS07h+OUe5xE6h9vZeWuet1o5qZdqZWxZ0wQrtoXyiPzXQgcAFNlh/qWl2QrE7
# DATA sX+ctyslGpwik5wBo90pqO/qnr48ODk9PD5SA3Nljwb7RB/j6pNepZAYRzPUbyVmhZaLOaPOsua+lQnnYoLvDnqMEfcYVmi7ie2n
# DATA ikTwZm2qtKHOMzlVQNcssEM4RIamrIqz6t83psjhJIiR9Xssmdj2rnZFYj6N8UbuqE7zbsmdtaauW/NYFxoWfLyrFDrQTFxsvR2H
# DATA t9/dK4Ac11ft7s7aeFXrtgecZJ3ewRCjutcJ2c9sudvWl7orniflkAsuALX+j3TxW+4C3bP29ls2CZ/atgwg69n9rKPmvEZwqhsh
# DATA qbXaIuwvENkxZLbIUkz5bAyvEt/CGv6kyNsyNlXnGk2PMH/pRjYuc7SoGqisO94ozvzN22aTI12mzZo6QI8Ugeakmro4SffLJvA9
# DATA V3+JpgT2ca8np/uUgWu6AcRZ6+49VBincALcNC4L6aytv/hoNFzGs1hdduPlbl0t+hz0Qep73Q2q/KTraVBnAPW5P/swYMkZQC7B
# DATA 9QpUrHhxzYW2ogAzQiIL6IYvleJ8ShzJYJfeylU3VA8z15skKeEOe+pLDgNdwQDwgq4LSzWmIppLk8NkSKRRUr4ov9ZV2yd4f/04
# DATA 0ffWk0KMuUYBcRgqB6aSkJAy8TOG5cfJ291KQwy8TYyCJItdawPV1lPWb+jM0TXHDZwijxwmpPj2Y97TTpxu122vm5pq/2rL3Vs6
# DATA Ic302XvVQ3nRDqFNIU20e2L8UHpTMz1pUGaachq9o2+Ng4OfHZ7ClpBvIMIPXr46+/runhIrhSc/9PdmdNeSFfzG65vmq9Ekya5o
# DATA G2Qo680eUPeLXiVZSXfzRRqClYKH8al8yBK2TLwCpsBX+vkquKQSO7D4g6Tplc3+N2FG9zMkoBR13L2EN3E9FMJ92QXR/7qsqrQ+
# DATA Bk5e0+H6AglOszyazBO5vcLco/KRzUms3xVy9ZtIz05lGbP9H41z8aEo7x6QBrJQybQrqQTDyZGNxXS5iK3NZPsaXNVjrSdDiIQ2
# DATA vPO648G105ToBR2uB9Oy9lspPJDOFa3ZpQPQOqB6ahgjqNS13vVAwYB8DYN7GxOWHt1agr+Pbo409e3g4QUpNn+gtIGqZqARSdUi
# DATA CIGGLMna0nUHRI2elL/KOLfedYz5Qid2wQMuWaC0XmoqaUKWgaarHrC+yl8sjZhBYrW49nAhDKbN/0WOGORTb7///P9Wq1c8/99q
# DATA 9X+X//99/NvY2DiJsUKVn63mdGFNHFmVkTmHW2pZB+gUwITQCBqHqGyMVxP7btp70v0pXf9bJOmvRqLP6F9u9Uf0uXreycGr49PD
# DATA s+OTQ8p05/NIUgIG/Q2XV+GikaRPJulyCSb9E3OBrS4TU/gpf23T+j6KlWWc/koe5/uepKCBlUGVf1Byiwt3xmVu7p+rqoRT/CU/
# DATA DP0OPd95fOMiIdXC59VyOc92njy5BF1kNUKvuB7uJDeJO2eyBsxHdcFw3HmHL/c+x/qDuXMQ4kfaOW9ubgebY07+qXnPDvaevTg8
# DATA whx4iuGqQMs8zRKqpqRvTTDZf5XfrzjXyhWiweaya8mX/v0KBX9VIfR8q4U029HNFBiww4LJEEtyV3lLYTp5uqSMi+JNL7qEj3Wv
# DATA Eb2G4PL7VjhBp2ljFAgfcsHIw4hvaszHHRRereiD6YLUUKtHvruA4XzgJhznxtWqBcgJLMJZcJmZCqKfFJ4/I2vaNPGK9yhabzzy
# DATA eoZ0cUmBL3OtRIM7kYssrdrDN+g9PYcpSLG2sXvfIBd7tGmJatTZLOhcL2KhICv62uXyBqcLR7nn7cgzMHc+yla0Oq9d2AsKgOeL
# DATA LV9eUtE3GSlhp3QeeGuWdJCLN4O5Z/Eu508hGYGmA5qlZDXhSHRlsDUrP5hkKVM7WaCZuMTg9yTI4qyR63XvOgV7MMjeYM/PqPgg
# DATA em64Azx7Ru9BR/7PMUOZf4+w43gydjsrX8HSuXECvYsPeVqCvYuS4lqqgqW1cTC1Hk/CJOGygWIO3c145XOtZnvGJjr2pyhrZ80N
# DATA oKVrX3br51p4zs2XCzeaxi+pIzyE9urHqATXSUwPWRXO5fah1su3PnSaCKdmuM6t5PrXTZLSjWkK08U4QdW6BEd19eNdv5l35J5x
# DATA aUvlMiCmJ9opaBpBREk0oNyD9h6Zu2TI8bFraQ2NxWpWPZeCllikD6d3UecUMHHqhsF8iRdAy3T5R4yUqI8Myu4U1P1Os24ArzlZ
# DATA KGrEbBlBa8rD6T4+EUeoHpYE1hieoYMqjjI950kyTZZubqaVYZ4fG0CyVpCXxG0jqz5Cvg+2EeeOqpv3+L4tvmTUCc1KM47Mmunc
# DATA JvEk4qNQeBsBvLnD73PMV8bCWoRDllrKpE+ofL2QXkXVWQy4sKIuZO6kSKmlZllUuHzucpGu6P4ENTMYwr7yT72o786WscF0xLzH
# DATA /AUy7941iPbuMLH4Y+rcBcdZEd27e+Fh1Sq9yDU+pazumzieC3B4+QEwU7Vv6DdLl8lvIsRsu1nAhYNiRZzWkJZtLQmNmXtUgfzO
# DATA 1gtO3PC+TG7dHzPAB/MTXsl9BFZVddUFcpKEfYT2bbH5lePUT1V23E6H1rCsv8TXvUfaTkNHIV2mGuFBPdanpqLlV2rWBeqakyMA
# DATA uK47D0Ie5cDWpKgGMDSpe3c5M6XblR03LJFBhd4n5btNVTpdAucMc3vPZXjWkHSYD232+1iczlMTYxLnPkpXM7I0HU+kNHD03pKN
# DATA bYa3tGA+bIz3zYEgvAelvJnX4lPpGLuSUzR29OG6oxPOvrVir/zG+V39k1296XfKSnKeaJkpKALGg5sn2lkvHNkTuwt2M7L+eLFw
# DATA vb0jaPfm3nCkawaUcPEHL0H/oa/F2xjeR5RtYkSCbZkonsRo0z4FnuJTEd66YodzIEJKHZTa9a6uV1jdxZTq8OqlqeV0Nl7ST3b9
# DATA 1uOClJYecao/loUtZXlYTTFrIrMO09WEr89DJ/zkVim2yXLd4nB/48o+LiqA/E5gv7O9M9pUFmJ4qqsH063pisHmKKVS+y6u9W9d
# DATA hNc2ib5NQV+WPRjX5KuYdpXluqY9slqrPC8rwNbryoZ8wJetJLVbFldcwuquNvpCMvt/PeewLtLwWxzjgfov7UGr4/p/m4PeoPU7
# DATA /+/35P/9UqKqOh9QOIdc5MVOV7H9UWEBC50Z3H3+3lzdlnvdv3X/Fdhhr8DkfrvGG2z5fqVei11/gg86k9oqZ7nY67CbL0NhJUbz
# DATA vWuk6d5/kJkSk65Wszfke1sCT5wE01EU7DhHFCxrr4Y1MvIRWoZIKYLUn3vkiJ+XVMhQIW8OVS2DS+BHGdg+SvmRy5tpPiZKZqWz
# DATA W1o+NXiiCrPwZSBFRX8Ci1v6nuaPm+ykWN+Flc0qV2tykiFXBKATBM5joTx+DnO8T518/1/e/5Jre6tC3n8Hf/7lw19++PP3/yiU
# DATA ufn+1+//Fq+wf/8PWAhcV/IQ+DProF/uCmq5/NM+U2eeyfnUR5SZv3twBlRrXGZApcexAPmvH5gBJU6TdvouOK9QWvfFjh8QkQZI
# DATA oEwaPCf+bC4SCmQp6ApOvkloNccFBuXAXNVnCUHJiZ5ZiCumB80TdLwhzZwzPtx7ynEU/pmcEYI7x4fJAVuCTZ8GpwtlkpmdBZ0u
# DATA 7JZ4o0OytBrKDw+eBXz/fym8cj13wvqvP/wFkRRWcodPWP79w19QTfgP/wke/z2Vn/9HeOmf+MhgSQF9IRYLRDqGgJYAMDd1pywT
# DATA UDCN+l0knGAxhQ93D8L8X7Dw/K+RyN//LVANwvJrLouPZemBUqzC9Fjv/v0/wlT+Er7/1Vp4iWQAwrqJLBDs5zm4L8ozwuS6s7EV
# DATA WHqnR7nbfAeb+G4T7JHV28132OFdAzh34/IXlVw61ly5MMb3BLGsnnfeMZS67t+FGoyHqRSsGBM2oIvzaAnUySTrIRsTzvnex2RZ
# DATA 2twIFgKW4Vfv/+nDX5fs4r+p1MrOXa25c/2R6Ph9iYZV+Gr2/Il4Mz194SY7ML7t1JjR/s37v4cvv/zw5z7+wQ9AZjC7e3nW44+9
# DATA uBCbKgB4W9r/YO9tu9vKrjPBfOavuJJ75eKqQIiUVKoyVKhqlsSqYiyRGpJyVZlCMCAAinCBAIILiKJpruXEyaSz4ukkPfOh18zq
# DATA yWTNfJ21KhU7cWyX/RekvzC/ZM5+Oefs83IvLilVuac77nSJuPfc83723me/PDuOAKBtgYWV4J/aEnbpUasj9TcJnrWvcaCUHYIe
# DATA q7H/9OVv1P/7ssJaIynG5C5Iv7Fv5JKpeY29UYKrJ56HiLX0nGj6wXVrv1AH4Cazz/xmf3I6Bop+E4/EzeAw4Oc0M4ezyam6EnX0
# DATA J53FbMTklLrwljkl4iuSTqicnn0gMDjPRQHZ1QgxcsSfMyH+yct/Vn//3cuvEzXDv8D0Iz/HLCCwE3/z8pfJx8P5J4tDP4C7WE8p
# DATA xkAxrojIlUkEByxyQK8RwUGDqd24cftK54U3AwzgJyWbhEVALZDocBW1pr15KPY5CX2A5GVNX+IrkRlXRH4r49Rawo8io/x7ZIg/
# DATA 50WinCqcAyVRC0VnRJ2ZBGtV9DChWt1QCt3dAyl6tX0jKrGmVgFnOoDfnAKXDxgkfKsF8tCBloXaOHYtOYFwwhsXWUPbWY/zGzfw
# DATA pRMVwx0xUglmYEXBw7zTgogXDyP7rgoT603h0DX1zoseSWgCt2TT3aAa2AItWpwdqkb/MAXkjTFC0zjlVlQvtfhUbkE3oYviG2cE
# DATA hMJAk+e8aHN+UPPZJGdygdJAWrq3/jYUYRR9lWfGoRUkm6niIMXBfqSUPz8V2GQ4qiXuAI7UyWNy5M5KtYDeLagmlEojo/5P2Os/
# DATA VQP5GxAflHwXip7q0VeKrPwU+dAvvSkB8VV99eovxVGEh87VCOmNgV0cHp11OE6WgcbknhlGrtZiVFVQTPY+2VhVhWJ0TwjeX6mV
# DATA JNKuiHxaFLhMHUxnTSU/vuEwe7ReoM/F4qR2QrHuJjOrKPduES8o3sUvv4oOXo0b1uo/oFzxmwQybQHJVA9++/JfhdwANCp37JwV
# DATA A/pZNHd0KjURGR+ySnA0H+ad7mE+GS3m7IyeNhroHoVvAegyL4jl1zy0ZiAEMCxA4ARoUIHqApi60KAQqXaHmi8WP3+H2/9nSXRi
# DATA f5FGx6VHkFdqGnjbV8DEIP+YOkp/BRnQ6DhdqnFsEXTWXow72OfIiSIGTZAanYSXp5XFGf31ZBbu8uBjDdsQ9UMonnlFNJyKlgi3
# DATA uqxjTq5xR8Nzp0uHeqAcQBh9dzFV6IBJDl3P2u1LHD4kMEZOAWr4c2AOL/8JDpqgoIbmfg03GjyWWoQpvNAQg0PqWIQzIQZm02kH
# DATA ayoriq5rQT1XX16+z/y5GvU/EYN99T+pv3+5ZKUtpJPoskTR0E6V4lbgqV91iJhUcwquou9qy9f4P8Oywp1MLeufk2aGDu0VuA2O
# DATA TcpQQu9pQ5SJObrsk23KNf4X7L2Sh34nuT9SEtuwZ42goMHO0YWO2mIme886Q/SdUkamZ/Uwibqj0eSUdID+xNX1VJrbftv4pLLr
# DATA 6nr7wrHl677bE2ke4YZDbwW+KHDLFdyZMCvjP+Fp+xc4XUVHTwtq4AnRclpeCdbl3BehyZ1iwxE+lZQwyc27nZwldDw0+qk+Qxfx
# DATA Zc27zwf9Gin33RW9fv36fegRro0654vuCCl9n+8p7CU/1raN+XEXNBYc3UaOi5a6gvHE5QkGfIpzvVo8olAWwOOvnRSKoV70MBil
# DATA 6MclWC9Wqghe/5tUYdynYNrfaklopFKpQ6N04Q/087ACJxHwd19TyWDzkcpT98+YCxU0kurIVVBQFQkslwGIKmRFhf4hYCYSKw62
# DATA AleKCeuxp8WKGyUwT37ieLdFi/udstSUcKw0bc2D5i1UEtTSw9HkkBIh0NWnwAOGGGRF2ClvJi7LOFvLGKcrqwTgWFzpSlzAhE2r
# DATA xTjDGvjBpUW134uY5gssdH/3h8DMwNotTYw8uTWXDqJYDrnMUVwioFxCOPl2M3iT740TRas1j3hSUIFJWkVCbHP88FLks28yvHbe
# DATA fVbuM2QMotXqszr29PeRi9xVt5WV1H5w1YaFqs6qhbVv6FXToOuAX/qetM2RTSI0zrRIrv8BVUGm7ahfslbziiUj/D8IHTbPgnzs
# DATA 3Cs4KqZTzTg4ip9CPVCqx5Oxk0OfQCRitX5JdX6Odv4tt4N2yHXb08pyf+K0ejIybzG3T39m9OkNmYunRsQPYXcZihTwXr9uogGF
# DATA NbMoTk6Sw3HjcAGoLQXV54PCevRNzZ8Zc4XVExNUHctnryFs6hLQkLxDCwBFmL1im3iiwp7SRgFUJPw+W+K9S8xo7yxXN5rNF+p+
# DATA t35Fn0Mnm9Hvw/8Pwr/X/Pxva3du3/k3/79vyf9vf9Yd53Qo1YWWcmApRgbxPznHOIA2YTBTN1gb7K3oFEjOk8WcyiKuiCoCPuPd
# DATA UV499VtvMj17/aRuw2eq8+bXvDuvHkmuU73NRiByE/KM+wzcmMEyi/3hZziixJZDNUsd/lqM8W83hRwcZMrLMlaMcg6BVXDY8Rbd
# DATA QV2akrUsGgzDxihSrYdKKdvEqLxsZ0B68A8zthFPYDx3W2Km/0TRAB2roLg3rI6SJXugvEoeGfJAMq+lg1YnspH0h91n44kSrHuk
# DATA 81CyM8LOzCdJfjw5NRsFiRxuFJRmF9wTCiDDHcO2b/UxWZ7wVT2ZTGl3OjGJDOCIU0g5vuRdRifBcdUP9E3Lun82KNOQeVmKMufP
# DATA RhWtAniL/Cl7j/wrGPLcVCd6ZJQNYWnynrAH/7e6LPwraNiChtAECG4qrltbNK2PTiek4Y5szLLbHzNNcMQQUbIT6DFuvV6vS+1j
# DATA 1j4KbhWkz/7ad7tQ17GXv3OdK6DPBipW3cDmnS4CWEivYT4QJi+f3GQ2eV8HNmfNug/XExvbwDjHYoLINUN9jJDm3Xljr7P1aOfB
# DATA Zo2QjucdeGd9ZqHgHyZrE8UWi6HpwamNv1akBW7eE7zbDtSvKjvmf8Nb6pdqHtWVlO6dv0Ifm9+CDul3YF+GZVHX0F+rmQ3u5L95
# DATA 9VOyv8Pt+1/IDxEN9r9+9R9TFwiyw3PNV1WebcfJIoVHadPuR4ADpViQZkLwzynqVfln8mOYnvV1TND4XN21QK3Ls6Ee4BWT4Cb0
# DATA U/XbTwIS71fT6lLVhOY9dQSG3CmU68ZziAf3ALIXoFMRrrID9QS1vTUuH4fC5qwCsEeOJqBW10QnZxIXyI/YkKtA5P2093D7e+5+
# DATA MrpTU2R38+OwiHn7YGu35O3ezn2v/kKNa3UCCdsOqdKXsOl+Jbck2cjFpow7Epb0j6iXfESn6p13yMBReHguMbB/UPudlDv/iEP6
# DATA RfLqz4mogUtu+YDUcULv739m/109EfCRonRobwYF0q/Ag1c9Ipe3mmjg7poSILxWfplA/g7j5NGdTkdnHZfa0T8Ql4UXeYed6ksK
# DATA FmkW5A1BOWICOqRJTpYGKn9A57hdh+c7nd0HO9sPP1dnFX+p7bV5f39n1zzY3vlo5+HDnU8ZTFVeQvl8qGJHeDpsm46VseaceXHU
# DATA URNpOsUkol1P9BOiDm1nh4cEWVu8TEVMkkRFRJTiaaYuS3N/SV6C6Orza3Y3gF0BBJh9nYD0UnEhQzhutbiice1FQO9iswpTTth8
# DATA 9q0drp4AQnDAtsij35+PlSiuoqq8N1LSpdMyx/CYKwX7KwrNBwi0nWFfgrgH0QWhXk3sJjIsUjpgUr0M+twM1+3MpI32hja6Y3Tn
# DATA 8laYMTQYnllbWm+ivo+sCHUtrZN5oqxoRimVbDSFC0puPgkGmQMcdI3HAAC0EZ8RR6KLjoIcq5zeMhP2eqU6HOuWGMlKULV6FdSt
# DATA nsnKncXUZ85TnVaQaP6TopD/iBIgug7qtuFzLTCGuyST8p29cfhjxHm2nbQzzXZYiKaBqQnm0IQQQQnaVIuxxnrtp4YCDbwIJDKm
# DATA mJ9V5DkllCGV+JqsEYliTGBD+DU5UFuzCXIVdN3/J3QwRF9CFL0xliQUmevUwzo4w/JfKaA0k9yFTw5S0Bfs8UPjlsqYy51jdS3U
# DATA tzgTTwukwuU6wlObC6u5zwIZGN/hQ3XPBtwLvnfTR2hFa96kHDT0hIKOtCc9XHzcm6KqoAFdRPujmnbqYkm7/M1CzYK2UsPvqbos
# DATA n05mffNb3SSWr9zf2niKP5XKE9fUhYzja1hRJQ78GXnAE4P4CXKE3yS4kEoQ4bglENVf/SWanP61+AJqQMasyqJWg75jrJ5epjoP
# DATA D/YC/PUniwEgvcKfR7PusxObRsUBFypaCsYr0jhpqgB7pWisGAyQ7AzGz2ugkuXk3RKg5ovBGT81Vcei0rpz1XmITJulf1z7oDl4
# DATA AStykDydt9/KPoB9YENtVI0cPQOvb7QaN/5dKskopMsegJK7xrUSShBIUY1HHl2FFwRYB0kCTHkKGU06Teg+0JCW2Yq6sqNR91ne
# DATA wipL7AlcP/yjMyHrRMiYXeWtsAF+5UDtqs9Nanh1sQUVOKBEK+EHEnXjf3Od49EAaes1WIz70lnlSAfmoQMHfuqAXYijzTDBCLgS
# DATA aMhF5Bw1qKNB4e+KDgVfjAkHTIbhgaGLwx0Ph+N+ipcD8V6DwUEJuIXS74Ik7N63aDuAmUsxLajVBMRXz4xS5I1vptnBrbb/ZK19
# DATA 5bFzhAVEEJ3TWC6a51TTRXM2SX3Jkb6bzHhlRQqcKqLtUfry75mDgBP7z5D/ssj6K1AJKEJEgu0vEt2LhK58cS/E7WfD8QsnWRHt
# DATA NxyW3MT4gnfxdDZ5cUZGHDpNDqupJ1+ohW+lvW6/f5Za7aGhELUP3rsmkuM2VtuZSyKoOqIStQ+CsmynB405dBVvVXxjMpyQVZR2
# DATA Tsdq30wQhJ0+XHEx3UAOXowtMRnHqAkPjwmJISFb0rVR90r/heEZUPP7Im2WiwzHuwNmjQJ4cU2aXg8tnYNJOcn+uPY0v4E5HGbo
# DATA hPA0fyurHfzxPUVxa/eyAABV+PTQeDglJ/6jOAIuAE0dPbqFyJH09+020c2YHVRdKFCmWxNu12MJK6Splk7IiNRU4B0B1Ad4BhFq
# DATA SQh7SV4llK+RGNl3HFxQccC4L6ozSDrS85TiqakSeMR/65rOdU1hTic3RBBQao4oVFD2hL6PuE2NUUrlCaUqkGucozYYq3IRC7Dn
# DATA bxk/oQZuGmggS1b9hxeeigbnUaMSwo8s3DsyR2bu6MR5py6Xn/4BRCPQkYCc83MUg38BEi+Kul+jsuTn9OQrkIl/hx43Xymq9Dfq
# DATA 6W9QdJoNINJnQBTknryKI9WCqzgFHKFa1Lx59ddpMaSiSRoLsFD1RCgXg9sGCVbGvGEZCLDxltWKmiOpHvM9CSo3GbLE7qe8TkGW
# DATA qlDFjwKZYePYPVnlgWqrjRjARh8b5MfDjPYNTguKTWDzQRo1+Kv4/HOE3AnpbT3zgtHevfPOO8UNYDqBC7kiqvc6P2x/qOOYzHow
# DATA 9WjKuY6s2kp8Voy2g0Ux3dD4OYLngZcHXofqNqeMTee4YE9eLEFiBHzIwekIf1t2MwqB9kydB/SXA058YPca2ixsh+Beix9o3Z0n
# DATA rDFTIXQ8nGTiYAQe60ngWn7Xhj0U4YezyRj1OjSj6vY7p5zyeUSuLwjW4XmCa4r63Ez8gb6GwpKgR6PQIGpix1dybdiUPfKnX79I
# DATA hXMMLiVKHsGyUl/g1gFdsbml2m6gVrW7ijjaADFD3WcNPrYbyT2ChfQJtbdTT/kT+fI7yf7xQHHcfJ7oXQenqbuYH09mQ3Xqhs8H
# DATA HD47HpxCp+7xpYxyYpH1dgqwwvPJJMwcc6SNrMNxURdQHzgbPkMU4ZZ7vHBBhC3IhKfSutcFXfN9mSLjB8aLnThYXW8T7K++yhVd
# DATA C+n6ZO6CqkXd1eh9z3FBitIZcaO1NZ2rZpq0bhcuvKZd/uItWiyj8zcHTvk2hlZAtfqQgmULewUEnVEwzUOD+Ev0w2LopnyQCCpS
# DATA Mcwfql2/iqHUVs/Hj1EAZMBLfqQOhxcSbSuxJ6jOQRriTEFzR2mdU8bpXmqKAx6LcBx50mkwqJnigcAYk5bj3oAdy0Sohes1xy4R
# DATA NSiqx8pek+mN1AaUaMjMoZKFZtPJiH0a8ZlagFX05liwk6wDLys1iDq2I4LdecBp7rVyrZ7cEBpDMPAMe+hCwSg/7nt0P9/TZBIL
# DATA tL02kXSG5FeGMdBYJb1tG8UnYjqaIJUSKq4BCrUqXjvkQYw9LpjQKsKnAhRDt3Og/dYPJ5NRTSIe8t806L05rYIhHJw2Ts82bBUU
# DATA apB4NxPdPH7WRGckJc8MpvBHjbaRtEjrAHtjk3Y/oNf+Pp9xF5pmMHbAOY84vxCyBnQSiCEL0PDTIs5q6kp7g7f1R74Y6EkzyPuD
# DATA kwUygJVzKn/CJGGV226cnYzSsH+1kgoweWlj/gIOA7lS4LjR3dsvkQWZk0v8dCLjCHwOYDqN3mAAjlah4UnrhF0TVB2cqjonA8Ur
# DATA 9QPwCUEZVf4GpsK/h2OEupWPyOVScYrZ4LQ7GjHa+A3+djSZTA+7vS9kfaC/7swGNIuO0dborq24Qw58Nf3GpqI8m2JUqmzbsBI4
# DATA VMB0apQA2CnE11RtAbnWqm6Y+T/UBc3XAsmLmLlkmbbgGofqalUKNNgupAj4pNCVDOAf/tq6Utl1ce4G6AcQ6TqmaLOfGMsTTDTQ
# DATA Zy3qILEfTRb9o1EX0UnTZz0gBFlF17CfE2gX6vABF8qAvf0WTcD/mOw/3CsYlFrqyaxvDDBsyaxgLLWGJ701K0+J/cLMCGRayOeD
# DATA Ltrj4GbQ747Ul683Az8hvyKwXPwp3NLhGu+PXztNmS655jLo855690hHV5h+mvHXnPNkxuccpqx0PrBdRDoSA18+7v8drftfElgU
# DATA jviT/f3HewCFA3+s4vh/jpY3hDmRNpovPUQdvTnA+P9zdLL6mYklKp68Agg+GGvF5a22uqAt+YptVF+Xre1XoR3qy1d/4Xcb7XRI
# DATA KgU9g581Q1bNxqYfvh4gskMeUxa9O3duswjwYtY9izYiaTXJ4vL3kqa2qDC39q5tTgMy253YKtzIZKYQ64BL5pfWa4Zt4Sd6GHub
# DATA Dz/a29/ceNjBHdd5vLO7r6U1rlJ2g85YpMVa2Gk97/aBzPvhvPLGrc+alt284XyiFn2Xi2gpzTmjpR0NjzS6qPptVzsWXgvCnIgh
# DATA +ZBHx9mUZP/uToe4EiB/2x1ct/vswsfBwOrQunW7mvvQ35Ox99VfJxuPt+rOyQJgIEYK+jL5TDUZOJdZbCB2LnO9RGJbA2akbE/h
# DATA 7R4GUdVERP238xer9MK6J/wLozkJ5wRDCX8tqStTQqKvex4P4AG6uwOG9u7apQZg+68+rNLHKJU3Mdf5cXdGFpklfkzsxhjzSUJZ
# DATA zbkjRdxIoFbypfHJiMiGjnHEvpDul9dXeFHa3uqtwIEDC7yv7CXPDqCJtlI6GJMRTEbN+HI47hp29CTXMpKjddqo4A9mfOujU7ni
# DATA RZFZpxIxAbLSJzNMoXGQqrEfrLUv15egNTnLsFYPaJhhXbyS5NEChItLZm48gZpMV14vmZOyAQoJgBbInZaD8Iu2MxnlnTJi1nI5
# DATA 4z9bJLS4oafUp6mRvPwHFD3+Er0vvwTb9C+wOIWRk8OY9rcBJN2v8VN6zoLrl/zwVwZajqbEu3Kph2gDgZe0TKmeBXtPa5nZcO8s
# DATA Rjh3xPZYCHo4Rf8PRp3/mZwa8k1GHDnrrE/+QYIFALFfTIVnHz0g50I+casOgPCSXPf0PSSuH85qeC1em7wDvsoUz5TLRBDqdo6a
# DATA GLz1UwQAAphrTSNSsaa84aRq6tQT9V9w/6ft37R3dVfrQhrlZnJ+gekv4TZlfpKCpZkcgHJxegzQ4031B2kDEC2WBsLdoh/ZhcA2
# DATA L7kgu4JFLX4Ni99GZPIglmCssOuLxOWirud6uETMJCOa9U0YvJg7LQvJXMepLKlieBQbw7WWX3dMWoNizsR4QdWoLIIqPuIVSD1D
# DATA ZdiyUNm5HbgIDCdBb1QXS3pT1CMN9g+ffogdawVVk8C4AR1ruTuB/BqOjtTfYJHhK4PLFa7FKTunlgplBlyhc9N5hy3r05ZGE9tK
# DATA F08NoyS00q4qWh0rr4TAQvW00qosu+Wg+bFMZ3gfipGV1LNhHzCmFet2oxYBM5UZZ4jgynUAYdimTrL2Asrg+VklP5hygHsazbLr
# DATA BtXL1/BCy6bdaAZDqp50BCE4mg3y45qGmDC9r/syWr3EeuqvlQFwIQfqDtHZlqtP1NMdrxJHB0fSdDvyWmAIYgqB6j20X6K3IaIJ
# DATA D8eNfDDn7D+1lPNGkdXDhblC36eIqyJlTwUHNbxwLrRFwTgjuuZxLOGYx+kbkwIYvFrJDTY1zTligUwIxu2qPXLzeXd2czQ8tHjv
# DATA N5WgkFYPTPq/jFbFCAEE1P4zijv5RwoGNag0he56+w/3lPT0X6TahoSlX+CdS8phX2mXY/Xf/yjhIXGOtR3jnHwxm+yICRon8r0k
# DATA LmvPpDrtvcEM0gGrMjz/zcKpQfau/TD5YiFgVMHoNhr+aNDvmO1ywJugfEHL/VW8wRBbxA0gkvre1FSXN6Qz5mC/rLXlcCPb6aK8
# DATA S5HtXTZGwF0Te7Mtci5DtJCYKKficELN0N3zUrCbFe1y83+ARoSbtFBT/MDgNLEXr1Fc6h3E82pCHv3vjHcvXJjtywOqsO25BUMN
# DATA yA5kSa5C3W2ccPKKkV//xfdFw8jHv0BV79cQoKGvNb8qDRHjI32PPNFcd1uOAiiYayeV5oszewqW0e8DQ0Xb0SoObhGMmGMxNfOW
# DATA edupo33fIjPrqKPia8Tr7DljFpiV0bwvgMwtp8EUkmZjH6R73AN3izsW5Uc4WJtGR2z1BwOwEqHYU77fWcVoPuRms8BflFBysZd0
# DATA Fi4VaWsCf9CG9jNnr8CNFlgAR4zEt5ePduisHPdLermqHovjwpljjXCmpjR8W2y3ZSEaC29gVCGK9W4Eq6zLl0T6/UH/MWxQ/A74
# DATA gFeCrPxqY7lCKJQ+WOI5UU+E1DI8urQAV7Bqu9L9lIHgPEdVnVrhfyYLmqeTQIhqREoINR1fV2Hdv2TsfBfELjA4WcNSZOSxAftv
# DATA tBCAnzv6WSjJHi12Bb29QbVpRwohYXovsJ7gfuKF1IeBGZfxT8Gmvawthd17fWcVlOJ5S+Nf9l6iD6YUnGrkrN8AT5QlNxVxoRKu
# DATA UOC7adAuAiW10GvEl801I7sajyUOwNH/vSn7DnRj2UYztbLSo1zDcgUFi+tsrRO1Ov7gZl2drHorkYRZ+g6I663xIVE15oyjHjPw
# DATA tAL7Xr3y4rjOKAUr4elSUGbTfa+bUTQovS1FI9T0gLY/3tr+rLO98Wiz88nG3idZGIER2aYOtUesuUg5t6LR4Fm3d3apmdQGps68
# DATA Ny0A6ggtp1ENl3hohFrqUJ07dqXJWRYnHERcKc6CEVd+5MOX3qXuHrAJxihgVvLq70wUKhganeJGo/4ViiJSia416344BudyRGX+
# DATA L1E4/jPpzVCymI5G0tgAHSNm3F67zHT+X6d1UzF6P+DdhczlRQFbsZHsGkK000GqsW1vHd+qqnyrxHYYM2VAiCLP6h6JiShG8WKP
# DATA 23b5NcZJTsCuvak+c1iJB3QOjw5MybacKdh7errIRzgLlVHEgJdro1DK9Ng3ce9ViqJbJVRuZOVi8QCmqouay7LgXaxdCS43B/Pe
# DATA Taz1JlTU6N9cW4vU75Bt20ahp/lQorRhWw7DIt20jQXMOwBp3TlcoPSOkGHrt96993R8CcVWJM4UvcsokSpnjSKfK6RA0QhT9YLp
# DATA HR240j561yHWZhFdrplJEjC0PfTELFsWZ7Gh/Orp4JBhjg2N33mw2dm4r0j84439T5b4MmCbgaUwVL45exg+4o7ZgKAo53Ybg71Q
# DATA 3IX4TnFnDcrGgjaZJolA3qVCUZ0MgZZipdX189wFP2LDNCSjS8mO0w91HegdHhc8yVgvbkNUx4Fj4wfS4pjLnWiu8/Sj3Z3t/c7m
# DATA 9oPOg51HG1vboGyUvhFi5I83tjcf2mL6jVV/gPUerrkOLod66E0iBXcBuIYijkv8H9qZQ1uhBe/SpgcdugqwP4FPUrCX11pVHRPc
# DATA OTtI95582Hn85MOHW/f1VOiGMKA2BJ0IZcqisLWDMcU3mHk5cI1eqOofI9lD1c9p9/lgNQL5bSLfVoSgGuzVyMYRHh/RfcMFtdVR
# DATA XkdahKMn7zAt6ajmuS+2jONaMekpWOjAn68diub+3Vt3fDqZRhwC60hRljqsgXa3SAaMyI5ZSf9d90rJ/gu9K21uiVIvwuho3eb8
# DATA 4ZqehRorR6VVqLe6tKJFNzg5HQ/6ToOxACWpNXO/qMePSVZ3bKntTByEJehbVyZhMQLUXrkClfo2ycR5hJo1S2jZhbvUvM0CEvpI
# DATA 4/8WLny8NIS5FlAfXDtysLF5XAQyWHPl9dtYvlDfBGdziZVpv6iTHMTErkbtA/Rowl8ZbiX6PhZrxaVWAlW1JucUMKp7gHG/HGAs
# DATA INMeGA9JwSy8zBPEQkW8MdfJ24c8m/odwZOM52HRCSXBynxB9ZBfWyuRbkpkrDXKTioDHcSwm3KxrbuYT1I/2Pf1vWFkvYVhRDLN
# DATA KA/LFjQ+YV4oEVasx1YlpAh5WKF7Ojfc0j2+cnxGEH30lZvM/Rf3im5OGgrDUxSl1p1P71aUo1v4X3HjaTlGfsUIOJCO/kHpG7xV
# DATA Wr7vSgh/NJjNh0dAU3mTt2oOvZOHIVuybQ15KG1mT+yrvJXWGbqkkMpaQpJZf0HnVBW6ZstqHiNOoXYaCXuoduF9XWUraASjFdHE
# DATA 0OKOep7a2HT5GKR2HKlb0aQgNfQnJkaqM69C3Udy4btxgz/1yBbOhHQal8HGtfRoMRr1jsEJaDo4gTM1nQ2fKwKHP7PCqNiIx4n6
# DATA y4marOxb7ju/k8NrpwjQM4acSZ+EYJKmIgZxMb/LsFxMSfI361qrU4E4wOXQ/IVAhPMzbruQX2cEsIBhh56SniB8OmZI7tWZsxuU
# DATA fHJFGWFZRVcTF4pmL3YTLhIE5DK2LRwX97I8gNl+6V+YK4z1WqtC/yMurdSqjeGgB64plFv1EEAj4FNfoP7E88wUTegf2Uo8e11c
# DATA 5qaKXalb9+lqYndFK1hcOF++GKWi+3eSh4gHR+k8FjlArUCmUeITeTJdHKoRJU92HyaEGU+ZZBnWjTB61QzPBnneqKaVonD9ZwMQ
# DATA QEeUoXTMJIA3L3nkF2LW8GdLIJMLIQuLzO5crZfhadyfKt4i6aPcEbou9PrR5vTNR9sbn258HxSpoB9TU0fxQzG9Ey6LbiRzUGEV
# DATA Zag4oqKtziNCIF3z96Udr/nLct/rsFDb81aodKQi1cClNDalTRftV8+hT1G9XiDfoG12ScTrGNy1YXmm0gLk6yiBNR9lBa79Pi23
# DATA H7RDfu3VhowEXNMNaBvje9iOfQfySiKujcXhQaO5OuHDmUVLYqGY4PdezBnmUnHuM6YDFpDJ1ANeKBTmA94h5vGqyQLjQI4Mx/3B
# DATA C0IcyWLzrId6OlM0wcLxeA7mMm042ck8zCEJoCWxh5bC7VBCQoZIcPpiBpniVYSR2OFvB/0jVsxgVlN6Q84XNch5f+jpd5A3Kqwq
# DATA 8045VgwP06tJ0YZGKQdTNZyrM7c1RyFWfpf5gGhx9B7f6UoH4BnoKRL54547KMlq/Y3Q0WUuaiZ7OaHgjRPCGXDCdNHxPpoBsEbS
# DATA 994iiwZNNdzC+W07lmc5j5Fl3nAB3hPEfU0NElNvsKoO6WwgQZv6g2lufhwuhqM+Y12p6wWqVcBbrwTI9EbtIF3tc5IEniaKUKEq
# DATA 0TUcdaA3KCG0m0vGm6CA2xbNVlR6Iybe7Z+VgSwxXuWA46F0QFuN7ALFsDOc9fMAspoNXgx6i3n3cIRYWVtpNLEZuMMTJhjuLNNS
# DATA Y6p2HqwMtE+TjZaJ1Slpw5FAgSXCOF4WmCEosySZOrmS1ZlBFQjzjNi0cA01oZgOsk6pdhmPByjLZDFv3V5bYxU1pYIUH+6ZPzfd
# DATA nI+XcdGVTprkoishcJKXvyL3j1Ud8//qp1EfcAug80sNVkp5mdi7/J9RkQN+6L9WRx3zwuF1kSmfkieBMMpESByfWZzYgKgeRU+2
# DATA 6R4Oh240oJWEOgf9VaiWbuQcXJlFc8twfXxHEYF0GyDeuJ9F9msk/k4mbVEHE1a1bbvtxephszZSLzWRZVllHl7RwCL5soC+4nhT
# DATA DHV7fS59Nc47O6ETqLigpJOpa7KRRGvUx3zSOA6fkX1II6J4fSd3D3930yAKYk7ivEHrxWOJ5cCTTF8za66CK80c5ZAA33RRJoP7
# DATA jAn8sl4HVEEEmpeHwdipNjFOzAeD6m0sxujwfjLM4VbXmXzRWgYV78o2VE1dAPAy5q7XCYvFW9f9O6F8R0S2IymhxKmTnveZTRJl
# DATA u7pUQHKjuy1xaLnkICK9kdMFSWvMldQu7KAOuTpVClrFEQO3XNKkCB91TpoOdijgvtweOWhnlR2NozKKI+4hGhOeQrcJmduLByA0
# DATA sowZ98XgTGZMuiQht2l4RDi8mccqoG8MsaCtBjoK8V/Q2xNY1n9wLAff/Gm1eoYAwZoPqETKdgGtuUC5plU3cK3lk4WqQWJB7k4n
# DATA JxgiW/xsWVawRgKuqC+/QjQI7Rqq3XYha6MJ+3CsNlc+MI5AdRna4nqaYRfYGIjqSjJxeYTUz1TO9o8G6JM70+5Qs8jAOIRszj6s
# DATA EyozFXZQZpcZODx1FImDNiFuQe7v4mW3yb5ZIKPUw35EJwf+j5MD32Ci5BpPO9Eg56Ja1o4oPcgdYc4K8HM95U1vBeqJnAOOzUUO
# DATA Lx5nDREIqb5QcypLQkodWeIiuOhUP+zadZdUCwZIOzLLzmYVjRi1RJQp6l6hTFU3Up5N5OkwhKzgVqYB4a/p+36cAIRiU1T8Y7FI
# DATA C3/YtQjUNdUUoK1kS6bGyl9kd5RyV931P7hsVa9Xh5FG3XoCpZIbduWIm23OmiDFweKmfYoWK0nVe3JmMOKSQdArkIPp/yu+il7H
# DATA 6hY7GijC6zGr2OC0UkjbSB0Z3sUAbrqMPtrdzMcNvojiuLNy1hzRkMw0i9DXWQUbAxsrxM6ngA3xoYM65n5mvAOK4dipJn+kRh/n
# DATA TaxfLlotJU+n6CvRzwKDatHcmFrQsYN/XGGq3E9fb7J0XW9supafszJxuwi3vaKyNCJfmCDKlnYBb0Zvy4z5DkHbeAPWd2JHO4i5
# DATA qNDGgepprE7+ofOuUmmrvsZYDCx10wZfYpluvzudM8q+F5ZZmEqsirahMK+5o6s1yc05PSX+qAn2JHFxjOzE0lVog/HElCKoz2IO
# DATA zjcP8tfl+Iii7mRvahlJu+HqOqDYPHWSF0UuwMF2C7VYabYMwkrruQKP6epcq6pezEhD1dViCFEVaMVcgc4Iqj63iIp0MWlNRFRU
# DATA VLoFNXVG3bPJAiO3HSEkZJMVaUnAKgulkuhdCpZ0pdoy8o3iQ/X9Jv6puIi4bTsqWvcSbjIpGzZUKZXya0KMs0HtvBCtzx7TZjSr
# DATA h7cgsYQGHqafwfwLYEGzSs5abwZxE1WaXs8UuXuk71NVXF7Ji7POMIWPulN5fVqWNCHTWXafD2bDozOMj2dS1KyiyuKbrlm2tudt
# DATA GlN1OSrgZrilu0pGRnptOyOZQFai9Lfc+ZrhzhrPJ9oVJ5GjV6fOVR0fIy2pyCDsBFS5jE09qKU3u9PhTciOdJNyd6TkZQBt0L64
# DATA qRFBp4B1RhEDo+FhYzb4EyUizxtoRuzQ25r3Dln2J2rGR+rduc4E1B90+5zCCqf2ZKImYjIe9mqg61+/RRiLp8eQuiko8J75XKjL
# DATA fN0JWOO4ww34h/zftMXr7QxUGYrVqZnLI/dstinHVsaVO43nSME9Qaxa4MahJjj+0eGkf+am69E9RSVebX3t1p3kRoL/qNkqThDl
# DATA JVeDegUyVuStTvlKrcHhLSt9YEvyrh3mDyfq+GyA6xYYtOqIDlKSUIrURlbDhIpC0O+hRe9Lkzya3LIJ5efrVz99+WtCb/kKk0G/
# DATA /B1G3v8ClIiRO4m3BsyDeJ+iQqoB9scyDRelFCNYMCW1zwZhsnV0WlOMUZVKIHV2midPnmw9aPiiY43Su6AnG2TaxfZ7HFR1Z+1O
# DATA VkYWqm+++KBrO3s4zLqY8ro7FWoY+NiX5rq5DRLCI5mPBoNp7RYzyrjWl5NCECrCbz1gHsLv0XpeXs2fvPxn9fffvfyaTcCQaYGw
# DATA +sIs3zHohV+b1JU6Wx+Za1/D7HtNyDnLTQP/q8Ud+sWrvwIACT+5JowuZq8POV2x3GWs0N+a4DXMpwCOhW4ENrE9+iQo+koKAQre
# DATA AC156mnN8bMGmdLwT0ddjU9AoWqDrSIV616mkY6b6surMNPmGKpog1SsAmxWq8TMhbneGvJENTRziJttkqPOcuSgqhT+3diYPVvA
# DATA 9nmMb2pCvm11Ov1Jr9PJxJcN8Lns8ie11PQsBceOCXjUtA60UcvYtHReO+m1oF0WxGjUr+H4aGJgYWMNqlsmxfEDbF3rMW4y4PRK
# DATA jOtLy2j8WyupON1FeYUvpX4sFzstl1arJLBVI3XaeqtGJZVXDrfF1RPqma27KKdMhbrQ6ye7V1SGE7JwMaxNRwB3yPSXoy+x+fhk
# DATA MV+om+xZRx3x0SIfPh90ns0mi2kt/nG8U7qUGk63h5svJS3AXK0pwO4qUa6VOhlQ0or1g09YaRNH4HRV2gaPFu7+jDeS18JEYsun
# DATA 3vWYig61tBI1FK12KPvajduBDbw6xAuRTe8A9CH1rFBsYsqc+JpYN0CMtwE87KfGZfEfKJ3XModGjyculnvNI23A5DThAAmEiHRp
# DATA RjRuckCMz5keN8cZQoJGcpxxe4mgDAk1UsJedCclptkQfLs5zx1+Qrd6dwz8mxaBf/Bln3/ZiEd+YFDe5G9yHMTfMntSmPQOhDh/
# DATA 7v0MeLZaCw0UyYdni7lIQcWsigI0NfmXJF+yAkH+ZQ5C0qYe9cbzkSOCOO4IHr+kax0R7gmwuElOFy/UFqJzJKVgr6VK4oKzXYci
# DATA O537u5sb+8mP6cfug0939d/bOx/tPHy482mdUl/bZuhulzeO+tiAbVWN6DTFqx204AqwOJrGEbyowX/q/OThzv3vdTY/c68NrrQT
# DATA CZSmPYc3tP7iRMlrUjG1bAtqFVM9GYxziFHo5r3hsMWexmAJHc9btzIQINTCdtCptNPB3d/pwO7tdFLroZ0Pn40XJ7jg8Gd31Njb
# DATA +nh/c/dRPbG/P3nyWHoX0nP6p0YV1JNR9+Sw301udJoJOb0O5zV9uXQEVZJopFxZk9cJc8f43uCMrhKRWxWJz3tniouebL4YzoWr
# DATA gAfoPKDKDLrPfQ7twH3OLXlieKYDSl/+g71qmMukuXcE3jpRt9MlrqYILyohzwQ00+8AjElRsz/4t//9Hv930p396FDRoOnZN9fG
# DATA mvrf3Tt38F/1P+/f27fvvHNXP+Pn77xz9+4fJGvfxgQswClfNfnf6fp/59rNRT67eTgc3xyMnyfTM8Xhx7dXrl+/vjvo9hXtwO2R
# DATA 5ggmiGg6GDKBWpw8mR8rafrZcSxMUZVvqFpWmF/qO53+DeZRoFhA/fpz/fTZYI66FP4JeGyj4aH+CRxF/z3JV9BnCi7lqohmy3Dr
# DATA 0kVmpjFFsfWf0Kb+W6p2vGdOX12trXm6GPapD0x8dR9QyaA4xqTbV0yqN1IDSoxbAGlCjJrBXH3VoFkno+QXiL5WvIcTEKsmphCN
# DATA MeyrFy0Ra0MeVChMcCCfDQlZkV7KvqKcnsoMXcDT8nl/OG4M8+58flYL/TzdEaSPyJc5ESGEqtrZEAJBSMqfjDExepcy2Jzo75uJ
# DATA K6Nzl3jpG/xvjYaN/I5GTlxrOJ4u5vqlmd7tiTYr+yp2ULLpd6xp56FRxBe96XDxGtxd8dauJKApmL5AvD3Jn6npV8dBbfl6Mh6c
# DATA qjaWzg80bOpXf/wQEW/vwcHB43JEAX2o64QgSjuYjenQ9rDTGY6H806He0aK+skXaiOkDjaSNTyQ6sREtEJfnRiFRt47VtKA9vM9
# DATA JwuIgSq5MCpWGwILdtgGnHj7C9boFLyD8JeavNkZ/Xk06z6DzRB1fPXm6Il61rVzgLLrZDEXZ0DNt6lb15zGx9NqaSAZNGHZ3puB
# DATA rt96p7Gm/t86DHYEsdZQBn40m+vpRZUe7w5OJnOmdbnW7lCEDi1tN8GKk729T5L5Ygwjg8MAJVIZxDc6auBa4l+4oLSCjZmS9YZT
# DATA TB3CK+1+xfsQPTg/W/1oMjvtzvqD/urj2QScZhO7nPKt+gve2Rm4oLmzqQsrTBAnkLpwO1TJ8CUOKIju9vzJY2eAYFB1BkYUdmhX
# DATA M3iibwAcQ+GEoyEstZgX8DOeYlC1CI6+ye54N27IeXRys9rFcPcClz1INxaqh7PhjxiLApTNHw7UxXqGNM1+bi993TlAvPr+4mjE
# DATA KkTM5I9q/oFml3X4GOkiTAutibhr4duswWWz+DjuQ/zweL66zwk23Il6sXp6egqxPyerplXKcGNbDGfWcdtQPGSgKDRsqxnEJddu
# DATA C4wkOKkfb+6zZX09q+DprTZKuMN2xe6B+QELLm4dmMAW/MeQ7ZYh3w7oUGgPw+uz2Nd0TUeGoO2jd5YZSDU6AIO5OObJ27e0cVLY
# DATA KItMlJANhCvKkvcT/9tllkOfeIEIp3ujSMtEXWpnzwYFjorMloWdVfck5gZ/KYOh8YMkCSJq6SuzGLvHSdbo7S+vZqBxd259t568
# DATA vXYL/nMb/nPngjBsecO+l9yKNy3NeoqG6A+ywtUPsCGWLQxu5uSoOxwN+k3kGIl2ALeDyGTwZmQhalF7ZT3Zp80bs16WTN7vfVbU
# DATA J+MB6pJ5Yu6BCRmcZ05U0V7yeGdvH3YFesz6Ua3QOXW7O5lSmJw1zAkFCr6pJzXEqzhSG32eOX4l+WIEh7g/b+gbC6JfelXXoQA8
# DATA +5FqvbGY92JqscLKhvkECGt3TpU1GE2jlv4AWO9ba2vNtTUvaIbqasx/BFapeOihaY7L6lrpm1a0w3y++IturkvU/NIN2+fM9pe7
# DATA qjr9A2FjHj8fzJQcmoMPfP4ni24fZLrJvIvK4xYA8nSHY7JBGdd4uPk5LJ6ACfDaSd4UWhwVgC58l5mpWV2MRpiuqDZLDzZWf9Bd
# DATA /dHa6nc7q+3z2/Xbdy/UN17cfKF8SiJvfzIgZn00nKP03reZnxKaB29jzgbqQwyYW9HBN4u8c9KdooBCdyIQUDbu7299fxMNIOrm
# DATA pe5O4ECWPtja2/jw4eYDlMOGJ+o+iY8fbj3a2qengxdTsCvC083PHm/t0tPJuHNMOXJtFSZrrZ07dmUy6dRs75bOyPiL8eR0rPUC
# DATA ia6JzF3Q0zq0Ax7yoAO2TQI37mABQjpcy+peCfisM591j46GPV1GLuta8l6LmoA/vru29s76d7976+0779xZ++531/WtBUthDyKF
# DATA lo1ua4ye2wn3Qu3dBdxgc7OI4CP/7Axls8jIOrB75x1djAaRjif0PM0ai+lUycIWhU/XZ24o2zud3c09RX3VWj7Y+Bz++XRz83vw
# DATA 76Od7f1P4I/PNzd25WWlaKFy1dpkBnEG2Hxiu0X+Y90ZHDqEcWgHPQIugA1JM74Zve3nPVOPAV+Az5LDQW8CACCmoDwGnFqHdtwB
# DATA zOSB3pLtttyt9jF2yOxua+zwG9/Z7nyy8/AB1H+WJ/oM3EN75HM6rsDX+qwhNzc4QLsfnFo6YgkUeVcYGoWf42pL9J4fDGYTxUC7
# DATA 4zyBUG88sAzfI0lFI9l8cdxd5Bj80etRwogT9TuhBhI+4A3nggub+f2W36g5cGo214PUDDTPuKcshdHk4yIeHIgLYwqVxB5Qs6t0
# DATA zlxkbt4i1+Qe8XwP/SXb1XNLkw6V2n1zz4JVJUeL+QKXagzWwjxBB2yrV5LX69hWtdZA6HbJHnqSg8capfFUAk3yI7W495S8PFfX
# DATA euriSfcsUa2OiRd0R4izkuRTEPg17eg+Q7fkFYcVn1u21WSveb3Fm7wGhrZvwAXWyhl0HuhVSpkILQ3ix9qyc0sRu9X1W6u31/dv
# DATA 3W6+/V31fz8IYGtS7ulDWM0PIfRZtcck3Hm3pwlH00wseM8gC9sC+jjujvaAryP8GIirmBseHPxqyO+zLADWS4VJEHzxzUgUKWQs
# DATA 3DTGuUj73O9052kgph3otxsE2+7PnfhWZHceIkyRbYGfpTJ/5EIQ0xaEWdS4VJasqjV9PoKoZpy1yQ/JdyE/7vYnpxD1nIth2Gou
# DATA Q76noNnpTUZNcRZY5EKtK4OAkfZZuFno75TUhekm6zpuHmKJa7bX5H+BP5+ohQO9U00MRWv67AAf6ydYUg7VK57ntqiLlKL7plkf
# DATA z2eQ6cu9L2iFN5c+0LWQ/yeN0hGTofZItHC5Rtv0zaohvfQ4NluznTW3Bd1T9zTQNSRzcwZAH99F2Ubd9qkE/Lp9q0qfH+u+Gn2s
# DATA I6pKMZWD0tSfKKrOBpyc2yWdfJRoiHCKAlNBsFTxnm1PknALS82uzCgppH4HoqlYq21lWeEQ11HvNfHIGoiQK9SpGnlT/Xmwut72
# DATA 90nptWH9bv3uHbg3qOayKgsjsQNIjav1fd0kPwYzEewI0hlzIrrQa5onMFyeFKvAfYcBz4vD8PpWN5zN+Fpi/la+iYFtZtwf9Hk0
# DATA 30num6VJlFCkNsscVZTagzEZPFdjOD0eUP0nqLlBDtwF3Dlw1gIJhi/keH8kSjQcjPooZTpXNntwQrLiUg6kpnq0ll/WYwysiHO1
# DATA DVFk1HvqlUOS+I2eF7Ii6G0G/rcg1ei3CMHv37dx8vHSavDko+x7A3PPXZMcytQriwRmO1u3mpzhszGyo/NczSztBFe1kTvZ6XPy
# DATA h0GUQHN4okwcAYEv5IYCjmd7GP2ojURLd8sGpGny04FGa93p0Ll6azKpnmutbg21TxAsC5E3aGa+eXi2qvcOxuk4NAFEMhNA2D0a
# DATA gGHMmgkkeJE1fcrgDGMldbKVWpgXGopaFrUHO8RjaBwmPgtwmdTR0rFXOeqZUV4E+w5adg7alNmljnNpefTk6CgfCDX5Wj1ZJy8I
# DATA t1KN6bd0rj6gGltac0g/ESTsD1G4M2+oepexoYwbB7LCVwTUe5DiLzdvt/MCNzd+EQbHQEGrwkGkKcgsU42q4vSz84FGPlaXOTRE
# DATA 4wrdI22gfthNEDA0Uffu4aSferGl4G7OiMcH3Jt2GGYdqpwygmn0zUTF/X6wIGPJgEUxahrDW3OEToQ+mEziXlDvYAxerrVYP7J7
# DATA NBf67gI/nBUFmQJLICwALonb50MlFH/hs0JnQqCbopr3Y7UUqVO0O6UeNq2R5fyi3mtB9+KVbmIVfAcFpfcAjFOs08DwDgfVn/2b
# DATA VqllDclxzoNr6tPKG7dJfbhwKAYW0UCJjBVpdckYsEn+pYv5dDEvynBeZE8mbxjTZdQGwBocgi1Z1XM4AW8aqI0Hacu2Io0rujYZ
# DATA PdeGP1OWMWIImTxniEt0/tdgdPXEB5AZHonv5aDQBXp8VhNvFS+A+rMqKlU1LnWDT8BOcAYXGWcCdDRl3ugdqw7VBJEVXePt1AJf
# DATA CRo/PekYbwcp+YpiDkcC+7twtyFs6/tP9vY7G4+3Ovs739vcBuK6C4jxPVgXsEiQeTgxKbq1irjlVPVoY/cHH25sd57sbe5Csl7U
# DATA 4LHOtNtXwpOqwbj0iETCRoyPV/d4Y2/v053dB7I6/Qn0SUyOcSrgn4ZlgIRmeAb25SYWNceC1RP6T3mna5rWLtgqj/wVZALAQ+hQ
# DATA RcQX8OqfY0C5VYBFGdeQRYlV+gTgaSx7PkiHnqQhLyOwDa3802pp13P6ooMVWsGH6s+Wq4Hpcypvb1R4XqAeMaLUbgMYqysm6Hu3
# DATA 2MTYP2S9mGHUorDVyVKZs7BwYEVWzaawjZKo3mn3DAy1danada0vkcnhh1bfqd2w9Z1M3S3gWuZbfSlsyF1dkvHEg7ruk5D9Q7wQ
# DATA U5mUvzSUor606EKmyqwy7xWUAKeSoPzI0t8fHh0NELqPbgT3sNGJmjPgJUri9bgx+uszsz1PuSt4LHjuUz356qH+U8ZZNaPDvciC
# DATA YFR3GG5MqvYdryfgwFHoRo7V4aayXfYOuC9QQDjEoItZ25JlTuduD7XuUdtQmETTtKYXhQxagrVbtkwnIqXew6ThH+oJbtRHmCPT
# DATA 37kXWqkHdqUjFhSaybkVMi5AOuz2z9RDdYPFYOPFwXW9INcpp9pCw41Aca3bpYw4PSWe0KdLPgNFnWLb85ybp+5nF6nsIipv0CuQ
# DATA yQZl4FFVNI3h38/OC8cF61pGwx7PBqoHz47nxm4uOaK6r5Pw3Eh20fKR2GVw44v6s7OOEnr84I70gVo99dxEiJJhnshgeHRczAcT
# DATA +3OmCCuMmZw60/vStRiN+fNjdUigax/gTk/UB8Dm0L5wBgprv1v3YYOOiscLwYWiMyx9gGKetcOgwm6jUpQXXD+gacRfNgMVQqbw
# DATA usuLGhIDsIFSKjMmE+172owdIYvFdN2il5bTWutSG0EmjV7qCt2tPAmqQHigw2opclAN0zJ3b8Zb+06yYX2TwL6i5N/RRLFb1jEl
# DATA BqSHPNDRkRgAbMa9ISDPIzR/cqgE1P7ojO6AjWhDTqz+609xfJr1tVdzL35dxryKj/J9Hi9psyEOfgj7ezaA8zc153w+sfMRBXqA
# DATA rW6sIGlb84RwTJTKtnrXddX2zJRWHnOZW8669W1fsSHFVsywkexofu1ApsX2XgGT1APgM96OskuWhSPsUXDvCINjZSizOGqqkBvu
# DATA fbJx6+27e08e7aFfC2XT4zCIRn7cVS9rUw+t+Hjwoj98BscT1TwJMo8ppWJVv5+OUzIHoQSM+nhxc3s2mhzW0htM+rPM5aFEkfvM
# DATA xXiarvMWut4GVic5oyxknlMx7dbmlKGHUMByHX8tljK67gx11mT+upeI6Ua9Uo5NL9RjsL6z6MV8Skl+dEwnfTxUaRSW4EqIBGGQ
# DATA NcpD4FCb+rAA9yLFBdmJflPQinuVqtQSaQ6qNoBXl1W4umigA/Sc49Dz1rq6occaQSkthAqQvl9ad2grE6+LuqPEk1UC+YtFnMd6
# DATA coZmguLo9uADfRNa5ZtQ2dc63jwaag47bR215O4dEB69vbYm5AcdNm4nu5ms/78/+V/eBj9Aum8am2LkTmeyI3GE7tJI2WUBrJe8
# DATA i4goV3Qf/qO9ne0HCKleeFUhgnO1G4d5aogM5nEhqRLlS9DbkJdeQ5i5BAHA5pU0DGi9qooWh0OpZrPioNz1/xZiV/1sPN9+/Oc7
# DATA t+/eWnPjP9fX1++s/1v85+83/nPndJxMxkqYniO6V3+QPFt0Z/0E7RX3ki8GgylGOcEBUzwEwR7QL+XM+kA9VwcSikcjQfGGx5ns
# DATA RAgnPyHACBOXqY7ieKJ/DKec5/L1I0OPR4MX9sdiPhyZX/OuifW0SZ9MHOngZAqkYmVlH1wME51ZFPTEhIOIs5Wu7O7s7GtNPQEA
# DATA m3KrCKloUFOylQebH208ebjf2fl0e3O3w1+mNyfTuf0oXXmyveXVmCNR6vO/RQ00NCRatnJ/Z3t/d+dh5/HuDqBKurUtjk5vyqSS
# DATA jb5fIyzRbAI93tva37xqLTkJ7Pcfbm1u71+5K6MhhQQ+2visAxV0Pvx8f3MPnCJtoIx5Cc+VCI1T2Nnf/AznN00PnoyH8/bKAyHN
# DATA WaU/bn3WZuGariAYbms8mJ9OZl+AfNBgj6A+ZLmY6XleoVxSrRMlywzRgM3lVg44pWd7BXhmS10YIRvlyuaLQW8P3A5b5kzyeUzK
# DATA Ns5N7JWi3RqeeIVcKrGbwKlaSuZZOdgibOf2yqdd4HUfnkU6puZCL+nmR1ufwewc2JnYhpnAWMf2U8gPPYKEM/qRYqaHsKJPx1Io
# DATA JuyJPk2iKQEnKG+leuk3Hj+GlryG7uPK5qndINylo/Tg3H554faF9kOyf/9xvCMcj8vFyGxhO2SNfDfCjHAYVebA55JzRCyTHMoe
# DATA HIIG1Iyr6HWn4MPaIZmbHpakHKbW8b8yIZ2+pfAOdKJbjKupoZGN4bTjlMSsekOT0W/FDSmBm/XwxWiAgEJrCaYBwBfDvIMbptfN
# DATA 5+7jBabtxRuUf1uT4JUbCRfrccjv1mOoR83feDCXrkapY34FoZDaykyeTrW0YMxUldTBHwIxhpyURwwCq8eNv9nronsyHKFn8HB6
# DATA F4Ma02ZKXgAW1HU4TY0WlKsPrBM1uP3U9OtMvx9SDmIr7Ovv1d9333779ttZ2Rxp7TmeFxBbhb0capotRuivmqZ+36zXSs06OaRK
# DATA tu9Nkz4WOtfFL5Lh8AjVA9dHk+t4CKbzpzKCs+i7c5q9iySHzZWc45xdXKaG/mwy1QWdZT5StIdcIYawHc6RraoWz1dA9YOOWSDO
# DATA w2+8d4KgDprB48lEi/pKip/MwG1tdX1NXf3AcH7Gfbu3cm6m70Kta+9kSrUM1GV0Vcfe/XChHk/VfXOFijy/W17o4kJ3Dn5T3yJT
# DATA q56WTpx6D9Mi6zuiyO2C4eq3pQOG2tT/AUnXx4aSNOMs13AqeC8Kcx6QsHR8NKfIIwr+xg8IAnEAD3BpNG10iYiuqUGrimGXmNaj
# DATA qNo8dSsSH/rnZJdgNrRWtDum44YpwxNVN1WnIZm645yu6RCtc5T2B+iHEu6wp4T8Hes4EkAiCCmo1nDKzN1aD2e1h/89wv+mzCZE
# DATA +1n4RUlZzu/WU1f10+G4PzmtQQAy/218NTeQG/TNqFUvyRe8N5pA+AT6aqpR3R/MlGCOBAmkeIjmT5hZJb1ZNz8ecKp4mpfXXn4s
# DATA Gl1Cyoj7GnvgavtAEBg1bduTZHIKXpN0kxmCUwAKRaBPV1yarP5arsoV6xkCIiAAxTUsm1TyXXeGPsJ//DS/Yc+/+vH0HLRiOAn5
# DATA vK+4NWjVGo+UTL/1cGt7szD1aWxqcpxsb9JT3BmM3rl0zljpJHZQzGVVxDE9mT6bdfHIJpQ3iCcKLVzgyaAROoiWoBV7ntPBSHSu
# DATA soaE3S3a9DUXfw5SmCTkCSmIvxmsooNEBeF1h+Xre8nRqPss14LRPUXwJAuietUCD+DGt/AZC7EMy6P+vW0sZGdZeIiJoGAoJp29
# DATA JYuVwtZI38Xo2Is0fnyiCyUbVbN0tRZ5juDP9bdPqA+a2EhQZBYQ2RUMgAWNoxu605f5tkk5ZndwtKDg/oTL68CUfh3vzpNZFz3Y
# DATA 9D26cfIF3F2nYJpoYVPkq4YxwUogbaUN3IurMXBoD/PwqG+xDqFuD+sQWqMxk+Bs3hqnM9NBmgmnhAmjtmUsMDSC+ozOnBM4ySkS
# DATA gTNImu88Q5oqxllibQmdCRWRNWcTTKYN+B41xHjpLMvSjbcavDC9u1Y/t99cpEEibZ0ZYyaqdsQzeSt8i2t+K0lvqgMEB0V0lHM/
# DATA yi5y31tXUA/UkxtlQwSeA2K46HVEEMegYFvEiOJVJHG63AoxXPUcvOpQV9Q4PR4qTpCqZ24MunpQmOaaJiPwqNTPad8Hrzn0xiuC
# DATA TpeRr4EQ1zL1T2ehxnANMcLUBX+gfi0pjzGvf5isTdZu3SqbnydjcLZPnnz0aSLWUdcrg3uoIZ1AVRgaBvMuQ93oQtQNn3/B08Ze
# DATA Z2tvd/Pjmv5K9xVHIx8WDNj/Lhzja4yTQ/DsQNBCCxd/SiLrTwJ5+jiDhn4Za9D6LS/PbFEdNR385/oduLFM6pu811WnRBxilGfT
# DATA 2gdNRRqyDw7WVr/bPl+vv33BB7rOQ8pKqTxMCncLszssxiesZiFrfR4j1kx66Ch6scHEiajG+mXonpfmA3imOoIE8g7cbjHV+dhi
# DATA 6qy08GvI1VHhK/SYsEsRh3Wy1YrE6laMqNoWB67iXmCOUSWNgdPBsHOlJ/UbGEHhKOI+It7O4M35htZcpnJg1bbJYEw6JuR3V+Rj
# DATA RlkOd4GTyfOBw8Cuyk0YkLhpSUSJzksLAuz9gQHM8CgLbdPgnkHv4Nct7eqPTHZaqOSaGpZqXU2olsrKLp4m+ixkH//tcEsz0DgH
# DATA MeupLmAdvaZlfOC/Nobqv0Om9j7wtEuw2vgkLWO1wodBMT6EPnJiep/6xoz71MxTz4bATx0DwmNcCrYD1YBhdlePNlY/ajRvtt/K
# DATA tAmhZjmp4q11+yv7IPNZq78q2MulcxROTinr9XeSpg7Y2MF620OVAvpEgoX96FqLaQtc8ImCnHSnhJhF1dxq69jqOviQ4Rfe6a8+
# DATA msPBaALBC/OJ6shkfozBD6ilkQEXiubGbEZMay3ApLr3mzCMCPl1GMeN2kGEsbXFzOj0l5LZgbE5tRgL6XyCvHB8lhpWpP6bCcxL
# DATA NNLJg7uU+eIwmBfxKNyk0Uu4u8dpOThWh359Y4zXjNsZh9lZceGQxhdIJ8ukq7D6gqlaKn24kfRoUJXXeXMu0PEhOCXNlUv3yJtj
# DATA sG+qmbu4LFFio4KxZsL9vM4upHBg1e2eJZksE3f3bOWSC2k3Y6X0WXq7e+JWZJZZAhsNuuPFtDPFfL+E56ndVV31hnqn3QWcDGUU
# DATA wkraqu5hPhkt1PQSLESjwbY+UjDN8xKmfaQZEvcIv2rCNM+PLwTOikn4jsAqN2bgiZ4PKGsaSwx5Rlqidkn4FiL5tWxtjZHHvHme
# DATA ITPq9mT+EfjbRBzqA9AUhoNCfv9w+3s1aMfw+iUEOpgCFrLULJh+XkhwFJSxTHiqnRk8HaCkm9nFlD00vWJhAwzPwYl1um7EDR0p
# DATA Vgtbw9gS2SUKNnEqMXPz/f3PsizerF+FI0M92Np15zReCUXBexXVAmnMqQmmSz9AKgUjW5dPWbhynV+y7NLripxXLk5shfm4wtR6
# DATA ZxWhbemsEsiA1yHnwAYHPMIH4slysAFOhbOz/fBzPxmO/b39IaSucehTybnxYWXLcujMDmOKZT688A2eWuQs8J/xpJaVy9+FKy6O
# DATA QhLd+VV3RwQ5rtqO8IidwKY2kneNAvEdFGMO7IeiWeXm78udaMCJvR7wQuHVoo8exeq2PD9afdfCjfLm6h0PR/0Zbxref6WcxbJk
# DATA yUFCcYy7wPG5uhmLoqj3To7HZ0bto8ez4t8ObhLwDkxBD3wjeCshoLmRDGAAjStbURCNM6v7aiLVxeDMWdY8sq5mMJqjYs8abs7L
# DATA YBLxCzmL9BVftY8mICPri3nOzDvS5mxggmrxt7PYuoQvHihBxsf1RS0FQ2gVWAEI6eUyBgDD/a0JwMmi4XYLLaC12IYDd874huMz
# DATA 5RBTdP68SWhHAx08tH739rt3LDgDfBaI+z4tg85Nu8NZjlnF8xi4sUD0Z4ikukbEGWMIY7gtGSyJqqiwEwUCCpmUcVwUHexrXwni
# DATA CgCWHPixAODKIIoO3HzQ5HU3OYSMGx0cege8Zlr4p3PEJVjSHJOtImBSlV0hRuG7q6lHvCnQ2YBE/xr8PetA4jO7X9E4b56XNUuC
# DATA /kgNQ+1E9pPLk9VV/JryjjJwxiklYwBTnrP98FCLTjSsZBzsSosikjmT7G3yFSFeOiYI2rQYWo4t7mL/UIkEP4PNmqZyBrWKAmvR
# DATA KVDbmcGUmnd7xx1GARUjQvUsrPlV5neXquPaS2c43DvcLvpVZnETTHpAWHLtA4spt1a/e+si9btdvu142Pobb9HfwIKTcqWHUcpU
# DATA 7U3yKkjVH9wq7QkUiSA2DgpjnKPqWiM/TkNpzujsHBJHNThUjUW1J+OhiRYKQrz1UnEHdHhWvyl1YJSqoDACvUhXIkoploWellSU
# DATA 9Fv4rAaRD4pV5TJOTneCdFLVO6g7VAM+j9XjMbmNoEvw86B5C9G0DlIvUuOwmx8/HbOjULI6WDwdI1aTQ0thI1I1oKJDRFuQTwAw
# DATA dtBLUrNZTRkYF5UAzUAWySNKY4lOLIRow62mZeo7eLupkRadDYE4MWiRgPgLVh7y57Zq9YpoGRWC/+pCoMjIhy/YrXq6GPfmCwra
# DATA 7h13Z3krvfeHP37v/VqWerWBiWU+yKfgB4mtquqhDq8UtDJA6G/0tXVuquCfVcNiDFqFQ2E7iX/quRvtt1JO5hO9HBb8Dz9wlu07
# DATA jG7571CLQQg/8Pt/dH5XrR86PJmBzNWFLF0woPcgyQgqNfQzU3GGzxnKkp/l/k2zcJt4W4UPuiVxl9tp+hgp2UWCPtcMxVIXiFEO
# DATA JAt9cdUDODY98ob0UOBsNmL9nnMPqz9X326srzfWvCe3GjoM80ICmfGMgJBOWgl6cLDWhup1l8WL9TaDiyt6kUaJ0OkMxOIZomf6
# DATA MSHoTreVItepaSK8ODrt6HAQRHMxScnN9NBTC6PEnWnCELi9DEmObpzx3/Tw3ktkSXXzu3VJKkETqaNoE32EDmS1Tb8N013+XAMH
# DATA 62mF89czyZr9Ka3SL5ARKX0Uxvyuwm8O89ezC/+ugkoA2BzNoyJD88Ki6I2LZTWcpoY6Vwtq5oF7yyMc9wcvklYwx7QdjofoxghF
# DATA 3pOL0nRRHHE6sRhuPRoZ6b7g07fAaOusqdiUpghuTvz0wKnRR0ik8i3uYtyKYAaur3lOjVm8wnWz5MVSA6w2cehyb3GPJ3vQkST1
# DATA OSCCupk42zUsl/gogPUgj0JduxlsxvALDnQdSzE76Ic8c7tF/VDPMYDR5AvXBxFWSe93XJhA64EHXN9lpGhswlSa39wtYa4Yxhfq
# DATA vmMrj90CDNlxSkfNOkGp8ALhg+OqBft4QaERRuoyjQMoLHJmkQvAVBzGXsbhdyGPAuE1P4s2BLjGfCMytwg/gjMSWmTCioJ5iV7v
# DATA r9yV7hjAptRVfDi38UW6QykbmR6jD4bODCMze2tHErqaOcUDQG15QyL/GcR51fyEvUzet04mjmpnmlH8hedPor8WPiywerbCZSZn
# DATA keMF5jlxxuDoMIsjv6gpypClC2kge9NL1O1HCoJKN1DQL9nCeqUsFiF5OEQHUTSGWIoobJaEaCZJtJV4KQCtTrFVeYSg3Xu2QxMC
# DATA ZUpXonXWYpWmpccfuUeBBOtud9NHxgvhsywOEXaTTvwl6c7vbd4Kt4BcYpM6D/kEaSjynhJMtEZqJexlfOpcyoTx/vfAqM1kAzxL
# DATA xhNve3l6WDJb55rrCE9sHZF6MnkOaBtGRU4QP+IBOHr62gEZWV4H7yGtIZgSZF7L1QQLZoM9gL4C480yR0Pl4nvbvhpV1nBe4GNg
# DATA UgVP0MANva/xYiE3DBVhFIx5qG4ifu90LlR1w647JMeMDikGYJvizLQirrC6aD0ZjDFvWMYGBfxBylm3xwHNoXXRIpk347Vl7pxZ
# DATA Virw4RKbnDrsRc8uPmJbmxFrwQa+u6mzZ/aHAgU0DRWO4TJxYLe3mVyMAbGdjIQ5ZPS2uHOJw/c4TwymOd/vTelUIGh+4FFrqL/u
# DATA Vitxo9mruWjEINe8xfNHaJfPhspnWSUoNm/pKA4/tnaaymL50jXTjgng5+UvjQtFEVkb/u4yi+MQrHBpfGc4X9PsYhjSBu3Y/tfS
# DATA Aj/CAo+ddKlC5ii9hFfP0trCLcVue7yz4t4/4Z7VA24Fk1BlQ/rrWgtc5tgnKuYxV+TYd8Ut7LkYRvYwzfbN5VvZmKBovBrRL/fZ
# DATA 4qg7LmSJmmfWBSuswE9XdPian7RPcJ3gpsANBU06BkpjLYd7DxslZ5PpENkcgKU0QP+ICGI1/KnBBRt9mXAK/DsU4wlq5bqkq3Lc
# DATA QXc2GHXPVh3v2lXwrm0AoG5KPlQNF1NSOs8m3Anj673MNQp8SLUnbLFnFgNp+KAa/GdtOLUZUCG+NW2kKA2oH2hAnZIkMJwGrlwx
# DATA 9WeRD5etDa8guh/ga8Zarzvo+jGFP1ETRSVEetYGReBmy6YFV0GNlm3QR7ws58PpRQMCUVfCJNcOScfi9eTO2nfvyiEbwe0oNQA4
# DATA T8cG9ObxJGfgmxyULaqhZPWoHPjG7ZeDPxGgfPgTpqjaXQ/tQzs3AomflYQO1z5oYvTwjxmHIQvgHWzIlVr1iyRkAKp6G3p8585t
# DATA jjlO2PCQXJ/1VntdVYUarlfbqip+3aHcYNhWtPl5dzbs4mrUlsY9q23CXeV5uUjc/pTxrKO0N2eqgymR2E+CkqWWjkStVNh9zCjb
# DATA sXsJTpG+TvN21y/9m7hDPiCaLWWYBqBN2fl6HQ2sOnG536SdsMjmuEMK0ylK36XHyelhq+Uth5NiSjbrHkJ/Ehyj1DDqaYfnS3Jn
# DATA 7IhTURj5nDcA50AxxQOqBI9QKLmW9DTCYMF57KQ7Az4KHv1EP5DbI18we6wJO8vXUuXHapJ7hOJwODAAx+klrhdHSlyAJok3lhlc
# DATA qT9qG+pg3vEwIF/A4HxfGypHvBCBw4QbF84q9wTeZyLTKHxWcJ10RRRAIEt84aTIoH08GE0dg7/jMmTtP7r3XL5I2VGj966lMYoL
# DATA +HT8DQADAjGAwsEuu14Orac6g9YNGly0gkuA7zm1ZbGDw0tVMM0V78HU2QprHG1TeIO54ElFQt7Kyr/38BSlkDqa9AyOA+MaHvXG
# DATA 8xE5QKiXHXbZ1e3DszR0bTNFTe6d0HnXlGEP3vu7mxv72mF398Gnu8ucecGKcldbUdygEc/51rb/+/a8dd2gL+uCC1MGiNl65qS/
# DATA Jq5T4whXUPon03OYr87mZ7b4GTjaxSEqAPUC7JTOtMV1fB0KX9GhKrnraaWfRi3ZV4hzLQb74WgsfXBEGHrexJaGEBBniIx3Ralr
# DATA qSjW49II5xvwoZS71FXDhA/RlCmKT8FqtZj5rUU5AO2drrV2FW817Std5qZ2ZbNeGfCd1LMJ5auxLq4Er/zr62VcCS+hkWer6vZE
# DATA OmaGWvhQzLhnQ1u+GCpiG3qjOhBJnXr55R1u/f4aZ+GkFZ0n39ftXsKanINgaJPQ6mCGADuV+tbOor4O+HHdpj+pbj/2N2vfd7KQ
# DATA CQ58z49y3Yh1n4/xp2Wbp3wDleyRsoks3QuvOYnFE1k8mZFeFLF+f1cWzLcbfprb8KaQUlfGYrsaeeaeoHqpKAp2XEsJ47g3HyFl
# DATA HuYanG5VCXSoXFyOfiyEMwGImKZXOahS7wXO4w3QbX4xOMtrkkPGOEZhEG5kmF3V/HhV3asgjZDbuA0oAx+2Zbq6utehaPYfmx1k
# DATA doJqtJVIUh+G+C/IqCJzVTUQu1vf6Gv4q7G5vbO5vV9PzK/9zUeP9z83DzY/29rbL0uTU0wq6QB4hllaQEXuKaLc+NYQdJ1JBKDT
# DATA RLkUlEEZAQdQR2FLFl43qCGkoycGYE8+PwiArOjxJfFrfw+IV6pJuAAEIBt4LXHwiEpNE1Q8wNpAKdt7JYXtJRBEJDLTIvtZRLFW
# DATA ynxqk5t6eU+NA/fz4WSRdyLxJNHbl4SdQG1vvJSZHNQ0cqCNs1sQyUI2XmTBErYw/tIxNDuvVgTQksV4C7ii+7qVoK061hvPaO1O
# DATA mfb3in1oHb8gnZGIVsCDUe2jRLtp0TfOqEEzFwi3nl+akRzjranX6CyQFSMq66crWkOco+kihkLtzs1rIqoCu0BbT6BzqCfRADGg
# DATA 9+3AHoPVuGgTxViOFY6ZQGSZYMDgOUXGY60+8pmMorSgZmH/tIcs5dSxxtYA58jHi3A2vq998WuLwzs5Vfi4DJG5xx3X6aAzRscl
# DATA BYGses5m5aYxd1r/lGYiAc3cM990e6Ve22PRdMRKs4ObZhdexNHWULpzDr07X2wHd057O6KM9o9+S55PgrYLz5nnMJFFm/YKtYMz
# DATA GxYpWC7nXCA17y9OpmxWzfxFJp2v0e5eRRgLS5IvzuvIpATSLSMmIggbgQznbXshvwXKH1cvYswsCP/bwNDPGA4cn7rSvJKVxd1y
# DATA U77AR5Fd9K9EctL0hmEIZrlhC9G9ffuHGv4BEtPiAZbeRpYteITYV91xBZ9KEDsnfR1mqrtSDjt87+VDoyALJ4kbysU0aNx3PH4l
# DATA biOGjFaIpUzC+qtEEFGxBv7uq+wFT98BU03rItbC/EAtJQa8DeeiEQOw1y7p9io3WloECeXqlDwHw9x2a0s/XtVkNZ4jzlaFon5Z
# DATA bYqQ+x2BbHbxwsMx2liCD8oaCPSFRdPmBJrq/HZUNpbkDtPR6ciellnQUEuEwhOlGsfLTVGopgM7B9eFZnFGtnSXBUQvk0ikX3In
# DATA ysy9dO+Sgdv4pRAvXTkqQHziUCN7YQuH5PfFOwYSBcWJdfZ6YjK1U/hwhcYwys05kHxO3QCicA2xEDmlun1wQhfou1I97TIN3nIt
# DATA 3hvR5EX0aHp7N5zrScGtJAwWyV7TJdGdO8bPw9DBo8JACpS0sCVkY2umQmuEiG8Z3Q7/jOkEy3esR3ktBlPpJTiOiO3bHSG7xdHw
# DATA BURHqR6v0qIK2KTnk2E/R9vYTbSXzxTnzxW5nU1ym89hljcKVRffgjpBN3tpZceV+wbzIaytjsG2qsXVsbB6GEhQURGqvrRFMoRd
# DATA 3AoZ2UkkPMQdeg8IhATkUwNHUottYGaAWht2pItbwxVExtsrpDl0qNGzTCg4Dwb5NzhHribPfGYeCb2e02MPM3rJwYoTz0vppnzS
# DATA CjPi07lSyA6jYvEZodCzYASXQ8FY21tKAJtVaLL22b1yikJZWbkVWswSFJQY7cWY2J5GwXUlr8cj5UqQKaPlrbuvU6wxnUyt/qqe
# DATA WKmy4DZJQpfn7Z5F8D4ve4mO7mUU070dLBJEBEfNPVKoiwzPVbihq/KcN3eKCg0nlqb42+CNDHY52GbRXBdGR0U7Uqz4zSrYYwro
# DATA Gl0N3zRBq7DB60lM2Vu2eVFMLrp/ejtKZuoKeJupokIObk67/XvJ/wxb5RvK/bw0//P62q27a297+Z/Xbr1z59/yP38b//OTMuvf
# DATA +fxy+Zl7oHXIo9maj7s5JGI2P+cno0vmba4njxezwWNA/ClI4zzoKdEhj6ZuPjOPF0oIVwfx/sb+xsOdjzuPN/Y/0WKFVeZb43lq
# DATA zkZHiRnd0eQZeXuCU5+uQycbvsWZhmXC4Ucb21sfbe7t24zE4FKMr8DY/XCDnt6lRxh9qXMU370T5jOGpDCidjSQb21/bL5R790X
# DATA +sO7dyKdM6UebD7GaXh3ZW9f9aizvfEIXW4bJgkTEeGVP9p5sru98TBSYFVkMOTCKPpHqiIH0t3N+5tbj/dNAVvTYbf3xWLKlew8
# DATA fNDZ23/yIVgm0/eu9Se4yXADvf8e/DcZdcfPWtcH4+vvvwcpBxC1KB/MW9cRFFQ9xXC89zna5L2b9PO9qX4CVwTri/zezen7793E
# DATA 6iGWZOvB5vb+1kdbm7sUqNSbnEyHwGUQzE0juSGQ2513Lp7+QG2NTzY/i5Q9wiwAd+9Qmf2d721uF5a6fYtKbX62v7m9t7WzvYc2
# DATA pAb0CmOLenmO//6Q/smfP8N/5y/m/BhltbTxgsufDg7VUR0eKQacXqjd3xt11T15T002XSvtDdMojHMdzNYJgSN90MilgJHlYJGs
# DATA wjO9SR88efxw6z5sxD/a29nufG/zc8c4EoeGdGEhue8wE4RB24zaDYVWhRAjD8/mgcMOQ3NGAWe9QLsKCJQdAUHJglxNYt2xjA0j
# DATA fzAQT3cHvQUGptA6RXxugnnc2v7+xsOtBziL6h6HlBW/0dODJM7DT/VQO2y26MzJ9gJgG4yyqn6tv4tKjfTpUwxQwxclHXuyvbfx
# DATA 0WZnY29vcx9JcJo5aO6S0MsEfSDpx0Hd4YJKKLvXNL6rhhgxMO+AM/K2D40GAfYxqMaN1R9otEbzZ6eBB/27byNiY3c2jwK5wQuY
# DATA hHMKDmo00guKSZzNBbReI41+7HWj9kFTsdofT2fjH3cXL348Xox+rOjFwbrq1o9H0zn+kalCTxuNG9kH3CvMN7oViulH3AsX/D4z
# DATA AZP54uho+EJt39MBpMjh27slQtkVVjSCktvpT1DOvfS+c5aV9977ya23b1c4Ag92Hm1sbcdSkRlihjU2ZpAXfYrro1aLDvuwP+6q
# DATA n/rsd/PecKh+80QVgVZe5oTq7skzKlEhOfc5DVdD5ZQgjKotIVnT3fUL/QZ3iWJ10jJRHOQHkw1lLenWSV4aaZZll534KI0GhWaA
# DATA xO34wb2BFA96k8Oty9TUUDvteDKrsK8JFsNu6/+/p3yA6VB34e5ckU14AQbVOYm/8Gx4qKYyR+UAKKVf3FlbW8KycYL2Pn/0cGv7
# DATA e64vbzwjQ3n2hCWNyUXZ2L6vxOudXbfR2iQnl1e4ZCNKKNknipuMei6W5pooyyFRZbY+3d1Cn6+CIdh5a4l5E56+ObrkvP5sYme2
# DATA d/Y76sPN+6ofn1+6I+iGcPVkFpV7qOp78nBjF687hfkoOmSdIYqCwR/YdixtjKQ9Vg0bHG5ztDle9oY84u0syLVtz3JcA9k56X4x
# DATA sFlAbNISBAl8+22n2/bP4mOFFM22GpA1bBTHKpqyA47NodtDGjd0onBK0VbUoUmxCQ/ot+d3OCt0GsKJFdY1d9ihd5A65na18cRz
# DATA 3mrqqnrTOeq3qMVAaWwHEnF/L8o9wo1EEpCY4xOa1Er6UapHBtMbZaOW4X3upJS6dZXG99ldIU8AbwA/m0vxwRE+SJSLveXNjmY0
# DATA E3BgtNNC7CV4/eHW9oYiQfAyZoPsiCww2Fwm8rEo2W3QPYlgjpuwUCpRMSuLhv0WxMs+cmM+7fNl+VZ8uob6nYdbj7b2wwwr3Nui
# DATA HCvdo/lgtnR0sUws6Llv+zwcT+reEOTvEwjv6YwJlryGrZqvzC/6yPw035QIVzj++59sbH+8+SBM7lIQt+yQmKa3iU3CeMcMr4WB
# DATA a0YYaLpBsa5VWBgg4xu6/LivlNMPIs5684b3kdgtDfKNohh7sN70oHd1vhbbBlwAsXJDd2Kx0KVUIUoFsaWY6Foac60VLVeUpIrS
# DATA ilxGmKIltp27dAh0QHOYyZCnxBtkfyUZr0S72fLorQL6fDkD4tLtEdr95BF251u8ibBTOmcB34xycV4T0LJpnXwtpt6bds+gDHAr
# DATA ApkTKn8n9jnQ5ZenDKtyryfKxnU+2trb29r+OLzdO91lqLeW7revarSYM09nlPPBxf+ZDY6GABqe6mZB6we/AxaHDUmgD/rW6Fm4
# DATA gJsGghK/4gsE+eGnwP+WcDmtCXDm5IH6V+ZlUMVn3RGmp4Y2EAeeu2WyRzCCFKDIEGZ8N5+T/2mNv+dzmQ6ed0dpVoJFbKtpAJBm
# DATA Hau6P8HXhE6M8XVesYabVkpx2zcwdOBvPBYeRQe677ft5eidzmrwIeEe02dvoC+zLrjGQMVG9yUV3XF19d7ZeN59EdVSKz6spvHy
# DATA CutIHyOaMVSMdU8zxthwjnDVsykFLxa6yGgAFReoJkmzj1mi8FQM5ixcXQMrTd47Hpx0tYt6Tspf3E1Q6EC/b/sRm+5b72BVmikt
# DATA Qk1OczZXHHAf2gUjgaICkdtR7sM71O07tsordiliMFL1491aNeMCEYV99CZbPeG5HvYxkg4MehRKYKIYEGESgq9x/gOuFbZxAJW1
# DATA XYWzNf5JJasui8XML6shjbWn1bVem2DE8jJG8dMGqaEN1Ll+Dpv9pPtieLI4KUryIjO6eMlceMK5JmO20xWCHrNmpnN9DVyDat6s
# DATA 3r67lrWz7ArERsasM34lzh4tUxlyPIMamE0Ar2/rfUoh9nqjWgv6ZXqIHzgx9aM+ohTCdgszxThBUoTRFA2TIvuaC1WpR6geNnpK
# DATA /oKmIEpyrBvl8Ynhc2N2o6RPX6ytoYJb94N3Cf/0iXe2BIXo8hOk8SjPz0m/f3HhdEcL9jhKYfNCA3ZWVaanqjuK8Nzf/GTn4YPN
# DATA 3Q4Aym5+tu/1hGYOwlZq3ry6SuEU04pQL7R5i7YiTOqdtTvxV1HqcZ52DyeLubHJ46+booGLxhCTRw3QJYK3aSVN5+7m//BEXS4f
# DATA KEn14809Kz46mEM5704PigK82AAyHM2hKC+b4Fon0ZF9ou8jY8/sittWKznJmmDrhJt0I600GhC31bo9fLgFRsTQkG8oaJsIQqGh
# DATA yJP1dQ7Wc0XCmoaqaaJG/nsl/CG7kFzIu02QoKfOc9uqw9CrkJgR2i8DXwiYsKY+AlZaF0ekjm4rGseTqqknf7KYzNkLODOkITg0
# DATA NsB/IPAkS+gSwz1LEqupVGZSVsFeMdbU5WTDdcNng6CeK+LPi5OyCsu/v4Ict7u5DXRBinGxvUPLh35cZt7VXKglmmv9NT0G+Y/t
# DATA 07zMUqbytonB4uCaNOFwZZqI+ep72zufbhNl1ZKV23mx3/IDXX3bbD1jOj0b96QiTOi6WhFdVzUdxbem/g40F6hIgiHFFA5R/XaZ
# DATA 0kZGDJPIHihtLqHN/nRXDtYJo9n87P7Db1zNzaofCL8pUHaz8peGjRcS/9XRaJEfu1BZZdvFtUB4umVfFWXWLtBB83IQLeg7bh+8
# DATA 22siqoD9PgbjXHGjDrpatDjFBlC0DsAqccbHfKB2VFcted6qpXUg8M000/m2suAGy/1QH5wMezy1sjMFuwBO32TWnZ0lZP2UzqHC
# DATA /RGnfRWgh8HDtAH/uaMYyfHgBRtaaF1MbXV/RiKq4BItXvWjvETlyGun2ZXoX5j2Ox6dH/uayYSgGPms13HogDqU+bxTQBosZWvI
# DATA VwENYOJLbRYYWxl7wJQzO4FfRA0JzoS/OdOmAYosNWmKjvHsxVWg6qTBPdJkk+Z4VRoFhagFGe3hcXFGe2MHmQ166g4pcgzMJ3PU
# DATA z1GAKQDScgpDbkjdCkV6Qn7fdG9UMwh+nyLJ5QIYvZR5G16XdQOjHJbk2GsqkDFnBan+wgNTyP/ou2+UA6q3s+GAmU6OxvqZ4G2Y
# DATA 8V388nMZ8cjCoXO9zahPILxEgbmwlFS40cbADKcRF3RQZOESv5+EHubNQo+zuHC3v7sZmkb9MwW5BHDYyU0aCS5QfAhkr6JSaLFS
# DATA X44mpzosOI9BcciECPPh84FmA/p3Zz6pMZ4qxHWpvVfLiiaw3P0IF/N1vLKKLEBxrBU7MFxRk7QltWHFdTPqrPh7fZT19yxx4S4A
# DATA c3X8y2Kklwr2qwLjogBc9gIgVol+NUtdHq+4CS11fKvldKWwdH/4bJADpeaomEZ+3L319t1acf3fhGNFFGXnNZwtYv+7hANGwdq+
# DATA QaeMa+7yoA+EfjAcT/AIOj4R8gv1M2su9Zit4uJQfA5tYmC356WfEcM1Hy/v4yHDBEjnkhN13wVsyLt1W1O23EGY1wdrbFbKOP46
# DATA E2SPTmMxBR+2Gja8/CM7s6ukM67wHSm8zAStf8OLX82Vp6Cj37onz5scfcB+EFnQcp5wOLwH1NWK/qrJQN6omqBQbLqE0wNLyB7J
# DATA Npc4rW5j8SjLZP+MvgaRblyFjfFilxiqjm97DLTEE9cd06X03QtjEDNX0YRwr6pX3DfSG3B3Y+9Mv2tXtIp+MRyTVpa1WqiYRbWW
# DATA tdnBa3W3CW13V7Oj2sfYeJvTwztYEQhU4DcXGeKB7XgVa6H/SRD0Y7SNWJAnoo2z5j6KGIaoACt37dwHQzC2MueDiM2ssA1cDW+8
# DATA n2x+Fg4Uy1UKDKGIgX2r+rRabJaPhuPE6XBoZIsZ2CL2eqyutPNY4lJGTdnzCk6LwHAG4MY7HU3OAFctpoG0b9VdxkTPOhIwZlia
# DATA YTBsZAOvPl/XCdBcRZLUhVIVgY/TJpIfL7IkjFbxXIMHkGAS68MtS39f1roIQ02DgJfHgxniRbIvSQHIeJztfPhk7/PQZ8S51UvZ
# DATA VqIhlQnVER1dbIakNmI8j2Ru5Vj0k/x5bzYP3tJjDJNWMovr+k2vHqqd8eFDSIezXkVDF8BrOVeLKklk1LyI39sfBotVjgR/mUW6
# DATA eqaajuoLQrfXRoMjiIIcPjueu4w2P8sbQIkVrTlxUl0pBrt4kYYcFo8egWsND1kLTDAHjfsPHj7kPB+LfNBBuAMB5nO0GDMKiNlS
# DATA XAVBXKoN0p3fchB7VCfNV0WpPG2HdNFGd/YMewTaOO5br4OoleYXOH90puLBktcL9b7ttgLoLRB533IqCfWjMPd4P4Q/OlrXq9/S
# DATA msBr/KsTUaLqFmtOBSgYs0ofXlAG0LpTjVsK3+hitzBJ3lphCnfGZO+L8alVo0W1hj4sAKG9JmPB3ud7Jl0B0jTza+fx9s7+3pPH
# DATA jy9K1pAOBh+eWg/dXUHzp/ioeWJNKJh+ghwkQcGSz9XhgJlytNf6vd2JmrmY8p5aWLyJaYbjvhmboF7Z2N/a2SZdy57IzF35kEXO
# DATA yNLDVXh6lp6g6Gg29ncebd3vaGOy4redJ9sb39/Yegju5NIn6Fs5blWPXHDsaNlJMYN/BkdPbhgoJn53CgxH5ih6Vcpjxk7BfM7C
# DATA St3Scq/xJ+s+pKsNaS07juGqLj1GBuipkEGjLQuFytgxWwlZ7NX2E5m3eOakUcA7jWxPuqbdohv+OnW0udz7xJAMwlJBrD4hXrqG
# DATA T+PCQoRCgC5EYRTJ1GAr0728maTUWp7C30YoheucQ290ey1RCfpS0nMQ+/3KczYs6NLWe4TfVwzh/nDj/veePEaw1rKQdMreFAjr
# DATA cRXABIAjwVKnyB14nqHzlfg2sERHVQOz7qm+ZhfcEZzbgcXp8dxGym7+YS4GkSvbZnUxCRqs81NvoCQtZwN1Z71jsAs0i/QPXED1
# DATA VSL9lGgk3oBOwXbQqBDqjCL3besSGMUoUCnwpd52FGsId1wRTkk5RIZ7reVD7DhdHciLeqiO0BOCU9YOci3XotoBLr1cPcAFs6y6
# DATA hoBObColGbuz7ClwLskUxuBvQ1m44HBES2eR1CVmw3q0AKIG5OlGctc9Dcknii1WycMTs0zqYvLlKlXDJgR/8FR4NrYhprmg8MoZ
# DATA uNUMnMMuuEg9mU++GCgRcjLq15Px4JShFevMoiRyh16HGGlbsUkWCrpOgd2iaUfMEyzCoij3B89hTsU37stKt1KaY9SHfb63v/lI
# DATA yIB6ezhNqM1SE+hl4AKEUyTcGrxoeq4Go/3X1tzInqKVFGqc+JY2ASvRki4NNlprQ0Sbybqmo81SelYPhC9JzJoRSqYpcRO3TPg5
# DATA 7f1m8jpH6SLzfYc0f9L7jJxlHB6anp6eUggbbEJFtuI7FQqoF5eLY2aG6M0v7gv1Nx8hlpc4nQ+IDXK3Q6qMUZ+nTclTg1P1Nxw4
# DATA ZwqhzN4bmEGvVr0ofLZTOtzwAP+4kDFYZjchb9ZuvB7y4Y3k1rIZNF9Ia7v213NWTsIQknNnFNiJZKKj4XiYHxfRM0cPyjcI4TE7
# DATA OITN70tfuHNklqdnQRHHORBLxCiDyBFWhaIETUe1jy5FRb5Nu59HkzkJG+iV7giqSVQNkZBiTn5J5ep6anz9Y7UOtCCt4al4gzNU
# DATA 0rhR7XEVdZr1LBL5TDcil9HI6EVe5Lrdf0GCzjyPptRZtpWomh+qEzJGX7nCPStVklw8NP/pF1e2AHIF9YLj+PpiN5Ezl44x1WKC
# DATA VRf0yUjilpy8OZm8gtkOO+sJqYjDGVqxqGgWl93FYNsaG1/ugpjkHl6iY9J0RYE+juznS/iwCu16Yn7QIkRE/uhsweJVEOixWOEl
# DATA gha58i2Ci5tWo3FXHuCdpZISPTXV49Z1XubGsb+7sb23cX/fRitpiPKYQdxealAqLbw9uVcHrohUn1X4hrsxVy4jjEY+FWzHioiW
# DATA syzleoMXUyXKYoSk2AdB/nZn0RmQnS6ecG50Ja+5Lp0q6pFlF5HeYoY6rNZryVBsJ3quuRO06fC9Ov+2y59pwyRkqoLyxp8EsyvE
# DATA pzO4hurum/ukPe82Lc8IN4udd3yDM9PSHViq9qd5dUVdSv8piM5KmSBSpkuSu8MRAy6hIuC6+mbujWRjFKyFxEnogWfDZxgM5h4t
# DATA 99MV1ygejotqyco3/SVv+/aMPRs4cpxeXph1SsTFExG1g5gbEY9U3obifbxCP63Y6LZST/wD4IvS8WMC9w1vlPyBt6uLx263ZeR6
# DATA jV21jUZkXJRvI8Ko6KmPulcojgamemrf1Olu3Et0UlCgengeSmhRPXpkcMw473K7LZl4sUQlGp7LDCUyAEkCsYPVuArbZu7vfH9z
# DATA 93MIKf/o4db9/TQro1tmuMuPVziscCXDxSFbZwHJMqfd9AlzLfHHS6ll6YC/Td7IBa4ZhuMmcS7mYpXQZyO8aXkqQR0FZmWJ0iPK
# DATA 2ghbmtWfWaHwI411OL9+S7oHfF2TFkJ/KfjSd853EFYaafYZ27tWv5OkzwbjwQy3pPpQnxNP72M8FZtGYDO+i0uEkQt9S1aX5Pmw
# DATA O6Joa31aHTccflgch2ZcMuJRX5eJczY6h8uEOusOvqFYL0dNo2MsLh/eReYPwyAYMgBcrmKBW0fDGQaZjCFlEpeI5QcDOz8WLc5y
# DATA 7C2K/6VFV5QAG3BtDJsu974OHGS80C1qrmroVix85DVhsEMA4/fJJuhEllwjd1uduySrONBAm+csOEhPYn6DwCjWbxmyWFJVLCSs
# DATA Wo8cQ3NRx5yxo1JP/wqUcaa39RBoL3vdEcTChavEAZT5GAIo22D2PObL68L5aZ2Bz1Rd2+JKwWSwkjILKxQhuswM4M0iB7uN6Rzo
# DATA 2EhGBQMCx8+LwD5iHBFryJtjBz7D4WeGc0mWwRlbGZ9D3KB8rI5WOlNEc3KC8SEYc67BAcRFTZogS1E9IHocFI5claFNkAAv4gqv
# DATA O2HVYuYReQFQ18yNOxoQYFBHKuujAA5oc8+A1Nk1cxx2HIObPRtWlRNxMefLmC1dVXVtw78D7bWalZji2glBp+m2cS5cG/z2JQNT
# DATA qEyqkIQpej6xlLzKt4o9owLbEOEtQo+FKOfcRFaEvdpvlWSRIvd/HQD1fMDqnyrGKtMp/Z1/WRGTHKXeFUgGIWwEFMPcvaLhXJJc
# DATA mN65ATMuTRCFxPO2JBOiCD9rX/ixHnJDXXkDVdtEl1I7RvhA7JoRGUVchVosNlfvPGnrIvuXpCyaIngLyuFzp4Gi0LeDtuvSVq/2
# DATA lYn0KxEe6v7n5o0T/lfYgdKtErvnwzNGcXIm4ypTXQIaRcjdk2GP3IiHffXh8Gg4mKEpR/xkNCnd/dryTWKxO0EyhSeiulYr5OOZ
# DATA VWTmg5HW69cq8nuP3hD/51SMDRpijUdK8GaGZbYEy8Sv9Bvn5q57FIXWujS8lgSfdDC2dDsCY8vG9n8xAAnCx/UJ7P8RDlvqBeDL
# DATA sL6bECuJwpQg7meXRaWcd2fqzoMB4NDvm0mAl8GsjAoaSP3CDkh4I/zE9MT3fLUQXHfuuANgCA+LW3fOo78hUYAYsFARXkor/mzQ
# DATA mD0bTQ5r6Y00yy7qgPzXGnVPDvtdLNb0M8DVdS4XGkJMV+tjqIwHrBgL3XlK3KWcCNem2cY21rWpZdt4YDTHPDY1rKBHBouAPh11
# DATA 3PKNcVHUOjtsSd8Mh5Q6bj9mhgp8f6oo76K+P46hwuhxrkV8RKoGn0tt+GUdHTuOBVM8CrJASvmK6WI/FXJklPsgCUz5JhQVxyKe
# DATA d0XiWdHmc6SvyJis3KVnSopdGksR03iHlzUqWDeqxY5trfB+FoVmD78u9kOIFK98s/p4c3tzd0MYlL/Ry9VV7x/Wzi96RKUyL7KC
# DATA i4q4Edmohpiu6EGhK8MwnUvFV6RVrz7ge1R408ycS2VZubiHVBmkj/Ek6Dze3H7goutae0eBlHwZ1U5o2ohsWBxfRa8JrqnSOO3+
# DATA jpBCNliTIFRsk4+5KtK8eJ4jznhNYW0yBL6tn4E/LbWoB/Za1nCmR/2Oty5RX36+OFPjy/10bMSSbMJfJPe1XC09Zv/64PXYaW+p
# DATA vGnjtaqyMN401hJZ9/pgvPedQ1/O1+j711QbuCoDbxqdq4c3aQWOy1inw+XskKVSAaGnA9aGGkIlwj53848qeXGGrlLP8O/GxuzZ
# DATA Aib7Mb6pCVjpVrpFDDw5XIz7io0nivx1RwkQWc0uciSMk8U8wXkDzRdkYIA+5w2TCBlqBkTzTpcbq6WrqxKZDTSXrcdGkVD0BUmb
# DATA pWUEEouahK6aGaNmLf2OZm91Rm6f1frDEhCwlx5NGAkTc7VxyluDObrCZ7xtKndQk+dVsYk0H0YINv4O/4Evc9wwWTS9OLxuQMeD
# DATA 808HOFQKoLMFfsYdD9x28KWTfdM6BKg3Mfbil9FiqP7NSvJSyxwPm+Jp7byqsfzJQnUmT8TuRKIYncq62ftmK0AvvH0azJMjcroT
# DATA UHdmq144CfwmqkwN7fzL59nOWbX58ieHv+/aKewni7G6m8FMwpaBqhe5oqoFc+LYTKJzoo0n+MMaL+QWKJuV6WyojoSAZqamq2Az
# DATA ZwHrWFtm6IoghwQdOE+xBDMV/Bsu/WF/lFwM99wWIBHkc3WdnwUdWlck3xxXk94GlHE2pYtIEGBOanslbmd1qoC0AXBxRXyiTgdV
# DATA XZ0OrEanw34K0DUl385ryHPUhP3B7+9/wJ1wH2ktZWN69qbbWFP/u3vnDv6r/uf8e2t9/fad2+/oZ/R8ff2dd97+g2Tt25iABaBU
# DATA qOb/4L/P//kZ486vk5rrenO9fh1FluvNg/Prw/715nUUEOeKzqgjd71+HXNrqMcv//bVT179xctfvvqzl794+atXf/bqp69+8vLL
# DATA 5OUvk5e/U3/99tWfqmfqycuv4a+XX738rfpYCE5Qxf+pXv/Ly39UhX9S8FU9Uf/+hWrhN6/+WhV5+Wt4pRpVRVWVv4LW1P/9Sj39
# DATA 9aufqW78VP37N+pDqlEV/+2rv1Ivf/7ylw3VPKrCrjfPr+vML6oT713rTxBwAlN1vP/06fg9+CMZKUmt9fTp9cFY/ef9944H3f77
# DATA 750M5l3Mq5QP5vAStXD4Ht/A4YfHz4eDUwBgUn9qTRw8Ph3258etvpJOe4NV/FHXNofVXAmNg9a6ret4Pp+uAp94Dp/ep1pW9yDb
# DATA 2nB+tvp4Mhr2zrwGWJhbzWe95GmaD0ZHT9N7CU25/3B+Nhp4z4Ynz5wn6JTXvJdM/j/23nXJkeM6F32VcsgSu0UAAxTu3TPDPbxJ
# DATA 3CYpmkOJ4RD5owAUGqUBUGAV0D3QeCIoybbODjmOdvhEHMVxxNmO/eP8p2Rxm5uSqAj7BbpfwU9y1rdWZlZW4dLonu6eW0okGyhU
# DATA ZeVlZa4vV2Z+X+8n1Pzqpyk5P9zcC9KwTHmxLoH+pSxwLbu6WjuWERTyf887jtIFo+d52IvjBx6L7BBaPhphbjMihzSKx4OUXep8
# DATA RAg7IPfqpRMAcJmUQCfbQ1ydrpN7m3hhkGIhZB7DuVa8+/PFYMnPxskgmoLgSXHWEjAENJ+AepJzzaZ+9wPEzAGThtin4v2t99eL
# DATA KJx7x/GYIOTtW3LTbd4ZlIRjFCPqS8kou0N8vxWkZC/pLVyvpMdH+I2xKe6dUPK36OKrDydjfqudErdSOgrD+br00ASVfppe8DFe
# DATA UdSPSVOArH/llp/gDkwQwuTu7VtyI33gnoBuApFCNhEOJuFxe6jg1KmzjClJztODaGbn5ltwg7jpPv2A1lF2cPtWIL0Nb7We72GC
# DATA kitOtoiIZPKtQmlMg2PCOlFQHgc9qZb3gL/ocnQUKOPDGzak94PjMEE/5rSsu1KynyhMzX33ZwE6sKeuF2+HCZp7P4Q9nsTJA24b
# DATA vvUW5UdVKgosEHOAR3X93FaCUllVzLCqhCdkZKrd/WgUUBPOgK3N0TkycfpMmG9aoeRrd2/P6LbQw7PUPZbeKDimD/ExosTQKxxx
# DATA B4AAJf+M1mC4CkuNKx49S9Nv3nhHiJ562xxdbBkv0HR4WAe8dNelt87u3h5Ex1m+ZWhIi5bRW8znhQ6Tb4rXCazq1/RCmj+D2VdV
# DATA dCEVLETG0wH16lx6uzTaLcor7Fxqe021qwtS6f7dHyTeLKKMLWZUSTS0DBdUKXE8RnX7qO43gnF/wQufw3HMs4gwkJ3kHo/23iAJ
# DATA TjDiYAchapjayxiHN4hDacpBOAcvIs1ECAMv0Lco41hhZoocpkzqxwT1IwTTpdYvYn+mvLdgcHdvD2lKAEuc5XsUWZddFYgey2wD
# DATA 6WaKV5Qe3XhXt30uK5l8Gp65xyP7d4LJ7BC4/zjoL5Eh79//zbtQ/qXVdK5vYVBCf1K+nJx+9lrn7Z23P8/bi1lewslfsY+/nIs/
# DATA 38M/Rw7+iv37Tu79Yt79Rpy7WKRdfOPQn50exAP++b6TRvo4DbUHvafdpoQF6Y3s3bX/tIsMXBNkxYyH6qgllZ3MisMzqolUFfSj
# DATA hJ0vBwILFcHVw5BGu+CUw3LjMEhYNGBCTpssa1xiB0yFiCbhwOstovEcJcD4mEqRKac/TPEIoy2dP10CvCHz6H2NB9IiIBA4EE/H
# DATA y4r3zlxjuD7UyeHxUXHktjhinS2PaygQDOBhOEzJWUSjlBkWoK+nKTMmeffD8IH3GdkKtoXpRYpROJ5xzAuZ9ILhEK0EQBIMw/nS
# DATA lPBv4kWS+WhVNEI6qZcspgZq9rCtKkwq3ltK0ghVinIsZkArwJnaCmHjKWMYugFiDTFAEg0PKe4Jxst51Gd0Q2ULkzn2ChxREQLs
# DATA 49Cb6JBWfxT2H3DolJeIOHyay8x/fv7/pKqsiBbz/qK0H88oHcaTVptVvDfQ/h6v7zO3BhVsiZKrtPAEsnqMV4QTaqmhTpQjt9TX
# DATA g4jGonFYYhwIvRQAZanbaZZz6hNzbmx6hu4wNeLxEQRlWLO7b8YnU4F5qEjZw9Yni8HeuELWxE7llhQgnLJKvRwjXD8UQx/FqTQt
# DATA di8mDPEfhOEs69RBvw/sP47RGfp9vn6EhCJwMYLiiSuTvAfSSSve+zHft+BWo9vDhJsMdWl6FBKdIcOjUA8SZD7vYbSJ5lIEStru
# DATA LlRjCzJuNnPVW3WvDB8SWEQRTygxUxVDnrzkGvIdyrHZAJWCRgT7/gYywHg4yEItlET6BOsgQBYr3usYfGQPA5okgV8MaWxR5krv
# DATA wUkx/k1MSqH9S09zdnM2O81wdoTJNwb2L4P1rwDq50ET4f3vPurFDwm+/BRCOT220jJdeYyHHhHiicfjci+kuXAUJwfphJIePUa6
# DATA jyZBQtZwUD3ESslRgtDPwXGQ7JXLs2AWJvuH/XhMj8glwmX7hxi/Dmrt2cNbtUqr6ckvSGv/EPvZacg/KZ8kweygRxb4oExlGzwO
# DATA Hkky0ZQ6SDQ/hIpAeYFNqoT1wnI8HFKBDiq+H04eBwcjpPOI7xlAdYQ7SZmMv/9gSn33wJ89fCxGUoqms8W8JPvASngCvuYRZ1G9
# DATA S99Zkb+PBlFKbnhJP/Orh+Pw4SF5i6NpmbcOHvRDiFsf/oR6ZzRcllX/0pdpfkqgBX71oNGYPTycCTg4oJqgMdOrVWr4eygtcFCb
# DATA PfRSmtIMPKv+Vioag8d0nq9pKq++rFozCQbRIlU/y5cS5UDao3wieWo1q4c0lUopnVnMKt2HhWo8wARG1UnFdDFdO9mVR1Y2aZia
# DATA prLzasUcVFI/ZoSKXeNpOLiDxetPH60UlItvJyAmppI4oJaBVxk8imdBn2aDB5VmU5dGzQHJOIYEENIy4cEIHkg9mr/IRlG4JiZS
# DATA uKgNpnjvYkLdYpm/+oi6NizmoF5oVL6LbF9+1rZMTfNY8kHj9d6PeYrEbpx65af71kU0Zfzp/ooN80z6oFatfjtndC0yug3Whdfv
# DATA 796PM9OF5VbaluFqY6vrQhTyX7IuSv5Vdn3qmocqq/xZjLi8OohQtyuno4S+HFQf55IjrP7pI5256mNTIVYt1DpVSpuMLfppeMDI
# DATA idzUY54fmf59lESDwyMahip1Llmum1SrcneFi2Se2TQYcDJtpFLs/3aqDUp1CH0Hav9HW9tIl65W8Zs6ValAyld4RF78kZ1wu1o1
# DATA j1S9SoMeeTyqlUZ+aVQvzdQQXp7HM3p8VJPRT16H+RVgsiRUgj40/N1ktudXGnh1qVVpHp+UmhV82acRvdpQOVV1sn84JiREJoGw
# DATA KzIgv9KQwBoepXKlWm/So4eT4KEqQ63VHx2qTPVi6p8TKmidM+3vlrmaDKelOmXN54pH1mqdc7JGefGbqM78u/nNdXkzvcRTtU4p
# DATA 1osJ5p/knvEYFayL1mr3R4+jyVEpPT4yVsOaa4dWf1UGEizm8WOZE5d4v4J4dNVVIExX86tkyCVMmPbwpFf2WhjTTUbESdkpnWur
# DATA RcfF4XLy/fOTMJyyJdcqzYIp16pNM6yYaltnuY8rHL2QumxLXTakLv3VutS15lfJINb6IZpL5AvE4wKjB/xHOp6vXCv/fczhkHNr
# DATA odhPN73dC8Rzqaj+HUDgT4vQ48AglcNCt3xcQTToEWga+MZh9DAcHP60zDEYKvchOmW5hlY+hLYH1TQqesMQbYYFlJNTFhf0CKng
# DATA yccVgjSxHhzLok7YQtvlRz36j9n7hrF3MZmmB7Vh4tG/m8Y37qCcvlch5ECv4bLyEKthTdakjSZ1BLl7GB0tktAAyexqP+BoqJVO
# DATA peMnWf9EqSodfq2aSpxvC53C8zXpoxUF+AtV06xmZs13r7dp9TAPSPks7NyZ7Eql4Xtl+GvaueQXeTQY5u+iqkPLPdqhLZNwRrPC
# DATA vXqJ7JwaZa9aopalYSPL0eNKP0gGjyzPYnmdFrv6ohWmi2SIw+Ln4IvtcFTe680OMPsv90fReLBaTL6lgvB5qTJZ0KT0kQ0Q+Aol
# DATA hN9t4+lKHZ5ge7+NBrpr+9R6+NykQbZB/9bp3xagVaGd2D5zDcAxu3x32QDUjYNBIoXRUMp8MJ2PpE72/Om+p8uyqSX8VdT2uGLi
# DATA pkVbp2GAioVBwtziKTQgFWgcP1wrvD4+IEXEKi0n1+6gb/NVz3Z+7SquU3mi+S42SpWpRhw9vOR6CcvnPK4gtmDQnn+ddok38WLO
# DATA KkTUvqUi8O0CPdBf2wM5LdlU+Cg3WAncs8d5T9ncFhtQJWP/0Vg3o7T6Ql2Go5MRH8vEaHVAkzIeRXWODqgo86UpI3vCimx/z2Hs
# DATA SlOjZtX9fBlWdCxyDdJu2KWrHuKuMi/gqLdkccxx9GgHuFGYo9DIQfOmqB8+squkOB/T3VF3D/G7FWkUml4eWSDKZL26g5uQZ70A
# DATA 0w2aD+5gJDnb8Mw3H9+A6VY7hO1T8uO1V90NoOVz6c0sx6x+Ssm5T48eFeIG1EGCo2J0RKDtFts0DeTLJDLJ20yntTqp3NA1e0EB
# DATA 2+qetOJbC7igOIQLIFBJejIpxCMHNWueVWvwSCldIavoYvBmEKSjMF/BPx5Fg0E4/TTXgf5ChAiD6fwxdbdHJg72kKG7PTfC/CB7
# DATA X+Ocrm9XZWdTxy6E3YLp8gRh6MdYG5FWHgaTaLw8eIMgVkx+ufTJK+9GPb2H/r14Gn/ySmlCfzjdfJ+nuhyQH47GqVVN/u72qGIp
# DATA jwpRqWLQqoDX9Tu93OyWu7CaRJ3XXQ/z3pFz7KuJT5Zi3Xb360DnDgCwaPKdLJdW77NsoAn/qm7IhTV4prJbfJJG7CxaXZiJbjCH
# DATA yiwaj8tJfHI+ylaYeh7OTKvrYbSR/YRB3PT/hhqg5wjhcXrFXvCYf9INR0PkOJilhErUB3sCbVsgO+b5qDQfyLSM6+IAucn50Z2M
# DATA cb4Naz2uUA7CRzySywB+ULtVrrFvtGJEFmgQzBAv5rPFnE82FCtL5lS827+MZZs1aBbH3IJ5nDzSbncdlhWL1gOdMejH/2USDqJg
# DATA z4JoLRrW9h9tDDrYkYZ6C2Oviirke4vCJKveiY1FTmNguivVZNsMz083zj8LnbKOmatdlfn5pAm6NHms5rnRhcCYBqub82O/fP0U
# DATA so7FhvwMccdqWQEMm6fl/lDHGJsWStEP3rXnUrZ5+gX4rGHsql006mwXXIcljXI35ofDMhJ6Ya/ezRonN6HwJUynppp597B76Xcu
# DATA Lg8ia+Y/PJCTKZlyz3hJMy0n4WDRDwflSczNIl+pd6xbE+PEv1v67oFs+qAPwRD9JphGkyxklPn5Q14Uidb8orMhp3x0X5RuWNKL
# DATA UcWAh+Bjbk0FP6yQr6zUWaMCowA1N+zR/PSBmW0Ub3r8OLdiqHdtYYcg/fEeTsZTXvvEvryDW7dOTk4qJ/VKnBzd8qvV6i21wQsb
# DATA iF6PH+LGqlf1Wg36h5d9YfGebACk73zRk4Es+57wczUfn4fkgnjPVL1aHzS62Ph49zbTnvBuofdqLa/WHdX94873/cZxrTqi/3a+
# DATA X2v9NPfw0B/Wh3V5GFnMr4qm5CHDJy9khybyNJnnEsRjtb+Nb8w2Y5Hh9pb4hffNZbvr1OYnc9VedD7IdvSYPQDhgNfCl2YDnlUl
# DATA 3arXaDS9erfh+c3quF71vVqnXq5X216tUc9XzKA16IXV1Vpt1716p/6jWrs19v1audv0/Bo9Xu0c0993kXSz6ueTCofDGtcxTxce
# DATA cPm/1Wg2q80wu1g2TV9feSlS7dSOG35tUi37tQZeWe52OTMqI15NrOKSb/D9quc3asc1vz6u1Wpes/Mjv9v56XuNeter18h8/M64
# DATA Vm2XG+0f+a1OvnidfjcMgpUk202qle6o5lcn5VaV/jnGxwZdrjc6o1qNLjeb9M8xfSzkvNfqVRvDdTlvbLRUtX2RDPUAJxQfqUjw
# DATA gbLwQ57fH6jOcqintgffajVbvToumOgTPcL/OzSAZvWKf/CtsBY2w/ahirEdfKvZbbXbzUNBGAff6g37nT6e4LAz/Txo1f3BoSzv
# DATA H3zyyv3wKA69H75D04WPghFhz9I93j6W0lBYTsMkwrN6SNvpdgxPFey2JMiUDekHgiY9Px907ggQMLcbb6TmN98LqU9HQUmSLizN
# DATA HRYDYQBnpXalcXxSaksgjBNWO+V2md5vjW/RTDWfYjFQbsM81TCrD+gYet5P5O6a5VClQE6+Af6nH2En0aMLLA9kawESASzAIgla
# DATA VS8GbjyEaIsbMfJRgepGMJsrbWmlaOeBOxXZW7Exhg3XiVQer/b1n6Crf/IKdu/RIBH157yTfMobIL2/BHGZd+eu2QJZ+WwRJsv7
# DATA vC8gTvbSfetec/O9JAmWlWEST/bWP3dvPKZHrWfVXr6/CpcgedTPoIdXsB2QcstzS+9V75NXDuwMTsIJTnmLwNl7wWyPEzWq5Eyc
# DATA /CBclrxhMB7DuPe9RyAOoP9KAkLIz3vK7ksmoH39DlX1npWpV8F1tn9o9ItZx4VeuhiPvde8PclFZRSkeNk+XVJXKCm5cmBl4MDD
# DATA 0U/hNGBa/0PvMY4890eUK/WGi6SIxx/bpebD+VJsJUr7SD+eyuP6h0NVF7nypxvKX5J8w0qmR9FwqQWyTLVgi82asgxxSHw1k8Fy
# DATA D5PnfdMUIahw/3Lvk1e+JZHfT16hpEFaFI4hBlvB3ep0Bt2Ib4eFJEfxycY0BYxeOM3pYrIXDfaz0ry/mPTCZI/T/AT0gvRrRddm
# DATA 7tGB2kS6J7RwSFx4MehNn7yCr7eoO0fTQ33MRc64vJLlfpEg+z/88N2K7Lj8AR8Poe9ggfNeBxffj5HOpyXvERJ+jMaQRwO7I8nT
# DATA b41D5t345JWAqyGoYPcfuG+SMb7p/KI3UY5xqT+O+g+oT2Hr6UfRJIwX8729ffRxZCoJjwlUZJmidKAwT/hVVYVkBesbuhUwm8DL
# DATA 7XqKp9jQvDecouBoGzzAhHoTEIa8dUyZfldxtlAa6aI3iaghS154zM12lx7jjxWwz9DfN2Vj1p5qak6IpuM0FfoRdEKi+XJvn9Kf
# DATA 4obHKqt/iez9WA5cBMfhp5TJCj34VtAf7anNn/yiMYHmNBBSOx5dKEP4ivz8+FP1xr+QETBK+e8e30Bv1M/9+FPdSlT/2B0PBtB9
# DATA SV+uL5kzk++vkFcZLwZhqrKRDYj0K73PbJKb39Mk+mhha+sbsnafO+3eEryg5pm88eOdr5Fh3pfi0AAjn3He6PGhzupe9viatmF7
# DATA wft0ca6iqvTnHaqDCiB3Eaimqe3eMXIBleI73trbD7wfVyr8eVBad4dpKELAKYrJ+eDh1SqMZDpXRRjdsmdMtZp96IvZQG8mz23g
# DATA V/X+utr2vn6P+6E8I2nxlvZUbWfHmVACFMdhhXv4Y/k3b95mwStv4/HDzMD5llQ3G/1kKsU8vLkJ5WFqQ5MKGhGJrGCAT15Zt5PP
# DATA zhb/Lhnjj5IBbgZJPrMH+V2PxPJtnYnyyRvbRhUEydh4LfyyLdsHKi+fgAp0QthDrM1kYZPlbKhPnQFlPfor4bvpEU0GAX08hvGe
# DATA eS9dLFiZ7i0b7OrQHKhYb1kwm8xulO3o+gFcNR6av6mRXG4gr09zKwZjfIv+XhzupWu+I5yopvq5kpkJmVN+TWrR+9u/pVzDIGj8
# DATA muzRn/jd+CRM3qDK2zNVTB0hZRI3/crc04SSUHC2a5yYoPuqh57VIVCpeaOjC7ZpMHkjSIDouj1o5nOTWSKXZd/7zne8PZ21O3d0
# DATA TpApTsiYgKm3O3dUUWC/uEWW9ejNf8FZkO7GH/elLK++Kg2lwA5WDnX185cM7uDbvtyRJSv1gdGxmnkkxXgkbYgbTCLy2766p+A+
# DATA JC22Us5hmLLjoJbXLbqmM3I/Ql+0jALFMe24tQPnHqIXIY/KTKmSdSL7eYvDjQpx7O3fucuY8ZNX3jaHwtBNXt0D7PvkFel6VP7v
# DATA yneeA3J3n8dvY1vdnr//Kgr877+rfEL/m76pZ8lxPOdQqxfMvRrNWF6VBPiwGSVAD61/D4GnW/lbs3fV+F3/8RvrQZ2hHZ7rT6Rz
# DATA ywwwO5DpDma7g9nnHcx2B7Jf6APZXm67sToH/Uwf1DaRM/45dwJwbB3fvj9j1j14tmgAWRN9eju7nbcV8zm5Z+s89/NyqvE84hY7
# DATA UMr5l4jz3ds00ha7oV4kQzbMSkVH1rusFTy5EIz5W/6genHxSrp0P0blypuW077Ohopj3/3BytoXw1TCA4WD/9Yz/IXLwRUwu8tN
# DATA e0DtDj4Yai/goWS+xKZi8/xMeAPSUcAnYrVFeWrDBU0L+Tjyokd+zUNU18MchNL8jPPBu5SiOKl4P5iFUz7nO+Sz+/SQOszPxupR
# DATA WiNYHdmkJ9sQWPAJd9ObodVACU0Vb8COzDteIcateQT4PDFnm9ACgewjnEszNDx/hWPOMDic7mZlCO+DhQn3elNcZvYjeUdEPy1m
# DATA gA1pxQOW4h9ThlTxEEEe6jEDIDXVbQgux0wBMFwkhCIWq2wIL+ZhW5OCQ28OvZ2H3vIW5vh1HL/ORWHbRoB4Xbw797GFzaKDwGsQ
# DATA 2wRxnmHgeXocb9vcJXb3eTZdXQ7J8foH4w8siqgtOfoaNzYGIcGxHBPQlayigHuT/dsSE9UdcMrrUWgkSc08Z4ar7ApHxXj7R6XJ
# DATA m4g0FzYVnzdE4eIk4P1GTbWZJJzx7qOKjOy3OI+FrEoUwpgDvu2QUf2Uyae5YLJZr7SuMJsSGaGfdZSGL9yWQKvKlL7HZMo8dDvm
# DATA AT/LnI83360d+NXbt2KFCov3NNU9zS331KrqJvqQ3XVLspUVRWF1XZtqFYwezLrB3KY8ItjATzCQSCb0Xt4TrMqpVkPhvbRpZpdk
# DATA 5ImO+UUz8tNzqYFbkgTmT6q2ZJ3WTiW7pHeomSt3LcAZYEJmDQA2NRWDRun2CyoViF8MoHyPnCGNzwIaddTa6v/wseGUez4DReNo
# DATA o0RwZMW7Nxh4fCZWwYJUu88MQ3rvYg1FsXpiImA87QL06xLoZVAqQJxGHLwRuzDobbPFeMw/LrAMS049SjT4/2EaCvOOkNgI70/U
# DATA i6iKhapek0hpm8eCbcpZIFgCYMFQGiMR5jVRimkhFWkqg59muWK8PgaBvjXKwQf2QubL5ErjAV6ahFvjxUfNtgN0wNkB5/OAcwEg
# DATA OeTskPN2OPwMMFZ+RG/jzpEKZ14wUL0hg80FzkY4F8PzxoyID8I5Nej0SKjt8tSLoi0WD+G3YkUBmTElCh9iESQX4rPYriitoLYs
# DATA 3h7VmX9OEznrzk45rkvIzJBUAsFgnxL4FgPJLpNhx8Mhtn+Bpo/HgtQbxSf0s0ctJO6S67riKXABSkvK3TH8LsaZeMgDA9e5RV8p
# DATA MSsuTt7pzQOOZt5L4K7GxtOZEtlFe5eDckGfMA6INE9oxMpKBs9b5imDbIhmydRgnPJ2MSAdFPGIsFiqR7UBNd6IRjNuJS6mnPKh
# DATA FKZMKo4wIkGnI5k7CYjR8bJ4QqhxrtgFA6CCB55mCtlSzjeDJY/E2wuKNpRQJdpYl/G+ij8Ow5CKNYiGTO1HszsANRAcYg8j9iGQ
# DATA Wc1lCwbrKNMv6Ir4hSGg9xHL+XisU4gEGVmxNi0Cg2SKuiAG0fUWSzHq5Rz2jE2iWwr5YZiuKaDAipwJrxKqGlMnlMpxyxOwwsPI
# DATA xuiC7HWScB2IRZOWNI6EUlwwiHD2Thyd4FRFJknW+yH4XwZUiYQLGfuh+MB5CwIT/MQDibjqkDKLncG6J/JOwZN6Kq2pTodRMuHF
# DATA kXVzWy7UR1Q3Mh+H1u8Mx0gJJhm2depBBj1ni9+pxK/lfqoPNkeCAmp6HqSChXl08t7T5J40urLYA0NpJfltYsjUeR4wPMbUgIAv
# DATA tXSwmEcYNoKEebominmS2U9lQIG+lISNCSHguppSbCztX03jE7FP9BLqIhgjQdiqC/xmzOnPsa8StS19kQo0QyiBh0b2bYJLrLgC
# DATA Oj+1MrY0RGMj0pXwdCGh5qbqI4xEFSYlpCbHAWnsyAhWGGRzwzBPEabLIpusmU/YtLIWzhfM/AKi/cePS0ZDZ34Ekd9kaSvo/H9n
# DATA vzj9/ek3p//r9EulkfPl6Z/o/1+c/do7/Vdo2tAPn9O/v16Vzvkf9MNXdNNXuJ/Fb/509qvTLz368lsjovM1JSqX+SuEdn5+9quS
# DATA d/Z39Bw9g9ugnvMNvekPLOPzD/SDaOr84fSrs1/qzPyZbvm9CPVAbMdp6TwHsxkMyji+RANOj/7Mc6TZR2FM6SRRX0OwivfWw9lY
# DATA /POYR8RQxoZ0FM1otBhb0Qg9OGIVcRZmMYNsLhSPx8o/0Us1ze9WUR0sJ6r0VE9x0jr5+Y0eQW5aWGddy1yfvE5mOuZWQLrscvGB
# DATA sfBNm7vfle/s0a9YYYf9mnLrsdrcCmfqBHZ2bLarl9jB2nvI6BONU8pCjAx+UXsIyKRhmAOmI/InXI9Mt5/OMVMt7FbW0pxIwhxK
# DATA ieYr+jrnm9/mgOaanvW0ZHbOL4bT2XFI4DqQgBbcuSQAeEmCmzfm/K/F9+/k+i/q+W/G8Yt5rtZDpsHz7PWu6xDjsWqApXjyr15T
# DATA 3lUhD3rdZKZWElXjUZ0leKkSvgmlalJVNyVPUWB7yWg5H004FTlgwhW0qwSParJsIZIG4jHLyyywUguW9Dlqe67is3JMbhgcx/AK
# DATA SmtG5xgvEHETdqf0oEYM6lzdYYYXRLEIsR/AiJNgOrfDYv145jR2nMaO09i5To2dXb3KTtOcXVHyDUP+yyD+qwD8Tm3Hqe04tR2n
# DATA tuPUdpzajlPbcWo7Tm3Hqe04tR2ntuPUdpzajlPbcWo7Tm3Hqe04tR2ntuPUdpzajlPbcWo7Tm3Hqe04tR2ntvMsqe34zeCyajvt
# DATA YXPYf47UdlbXnnfS3OHaVbWHXZkev6vVyjGkNRuFWm+0OnndnDDsDJWwEQ43Uvb6nGi9xTQgfU7Vl2SYKqPWaOVFfOpU4WukkdoN
# DATA r+FXPajb1Jrdca1T9fxWQbWnVWs2O71VpZxG3WvUuj+qdRujRufY95uTWrvmVX9Uq9ZHjfZxvZbPQt8fNHq9NYVodqpZIWp+1xSi
# DATA nk/A7/qD5qpiD1Ws12j7I1WLlnqOeWBFPad1CfUctlhLPYeMP6ee02x0gsuo5zQH4bCWqee0/FatPTDqOf1ObzjoZuo5rVaz1rl+
# DATA 9Rxl42U2Y+MX6qKgo91t7qZ1gao6+5FS9/ik1GEklVtjavZHhzsr7RTfpgLcdmhLIIa6C0cLrkZux05xVW5HTTQ7BqyijQ95J8co
# DATA GMQnB1UP0Y2qp1syJ9DD/Xr1FTrsbqB5W9ZPcrVeuCm3VibuvCCGc7hhP8Cqt1IqSesitbJuuyVlNdQo16Y7SmYZDZO/80OpaszY
# DATA rOKTa+1zMGKu8uzGVIXRkxegEKey41R2nMqOU9lxKjtOZcep7DiVHaey41R2nMqOU9l5uVR2oqHgN6x7wOIf2d/Edu4oj6kcl/xW
# DATA YlvcP3xsyfQ8knpDZdzhZHDqyCTzKj0B+Z1PXnl19R3KqA+1Q1EvWb0xu0Ud0KC7GOceKpGg93GMS3o+Q/nxkk/n6LcWs1Tx/kad
# DATA gbcOpfHBM7Q1GZTJQlnfQD+8ts3jX1FVGMxsisqLU5X5w3lWZhodP3nlXevknSkGDZeqBDLRLZzzcUfQ3RH0nY+g5w+EubPo7iz6
# DATA 6qnBjXybz8IZ9YKN53qLTU7DkT8moIUxpxlbiiK+jQZhkOakW/hENJgtoVzEnial4UzOCWsmFd5KVzgtu+sZdC4C8zPClzM5n6IE
# DATA pVchhDoTPr4e0y4if2sOg6pdVqv89Qq7wgT5k2KDV8Th+seMz9xc4e22oP8MOR2TvSi1qnozy7sBxEyNLp/zHO/WHWb4tJ9aYWgH
# DATA osThTgxoch+Tu24idFdDKqf1PfV5891yvJ5Z7vjT5jt5zFU0s/1w830ybnP5+dMWUnk5aKrp3AWH2mzucDFbuNxzloD4uU3rmv2C
# DATA aD0PdXoeIJ90nRfrrEC2yWF9MwoIqmbLSxZcG//5m/9uylHMuFX/M6YoxZgzDmYZ/6paSuQ9ackCFAnAaDFTMUzBBM9c1GArjcgK
# DATA WZQpmM3IJplflwZm9D6axE7ncvwffKxz8B9pHlrmqubFD00ye0LGrQ6Lq5iX3TOzk8+6a2QHq03gDJdVUUzN6KOXdIFjwWwpdK8l
# DATA BFBkbb1QE2WGetEG+vv/ubmBtNFL87yDZiBDTnUDfXQSUx9NaGDz9Cm/VEEQGpMWU0QiySXNKt475OUBcibxsRBSUBmYcADEBkch
# DATA D6toINk/rNop1OwWqrWevFVMCW6sXcywcNFm+cf/sblZ1BAjrSJ0oP04ocmI6TlTNRGWyzzN6TGnK/MqyydvFqBjDQQ6CIPvkMbw
# DATA +EQ1UR5HMjU7w+KcH7QuR3OA6CdvJbtEN9ZQ2bh84RHu15tbSo/x0lQfB8nE491d2RB3gmsijjM4Bhc2tcwRNQyvX2CsC8XdTwdC
# DATA pREyeyx4psMpRHCkBdRsoBeyckc0F04O7I61f2bViSdvn6wYN9Y6T+KB/u9/3d0DvQEnGybiEiwe8AnjaspX8kAhbe5SwZjZywNv
# DATA siD/Mw4S7JObgT4ZFe39SMCjcjAEkaBhIN0GLf7kLZHL7vPQVf5p165yPx7OvR7MPkDrZMMafHyPqmgCLhtwxvTJ82BywIzQweAn
# DATA AfbnKItP0VgJ4/FoEo1x3gA1BZYKQuqfLSJhqwELIhOrSANqRugr6Cq5YlyqgfIgUCKaNgg0V6S6774f69ij5hTi2YeKCcaJqDLC
# DATA Qcc8iOuGVcQ/T6Id9HKQuzhxbhdKu0QozUXOXpLI2UX1up8Jdsfc/svtst0y5yZHOsdWTUKURxzU2qjc/YyyQD5HpGnncUPb+x6v
# DATA Q8V7tZdcuZb3WhrRTYreqyVXtxl2bAm+YBJU8WqGEpuDSSWJHQkb5ElsAhdZkEmp9qmA8ASi3IbmL2vokrdIRb4UtICUDHZGSBHS
# DATA Ihf2GqtR/Nxskxmf5qW4wN9HpGt6BNFAERgX3h5DBW4xC2rhG8WZdWDoRAGrM1JRm0nU45gJIda5tBbmPUDfHjbigm/zOGcPsplN
# DATA Kou3q4ITdZp1eOEu1LWFGq68TODRTsLBRwcfd4aPtq25dVi3DvuEqHEjSL2eddj3RPfTZorOFA+fjlLFTaiE894fmBcfG8wtc6qf
# DATA MnltdevKemG2kJQtj21aW7SXN+zVmk33FwLthaWETU/lwr+5mPamJ4phymKYddNzxehZMSq4ceU01wq8yQo5hTkNogHbgyw0vXZb
# DATA 01eqZlH3Qr9c9pyKlrg6Z6qVzouL4DhkrvX3bETlad17GtRtTCUhM/3qHVTEeVPBZJnrQM+vhDgWmuashDrDSJ8qpBqP7beEM+1P
# DATA ZMbJEDzUMykjIkn9x6xWLRgqUGr0DJ57Uw8kGFts9+wpghCeABjIrp76GEhcxh5ZdxxIaJn3lVNOQNyNBRr1xK14teGyeeP6oHFm
# DATA a9neQuh46jGKWrrQwudrgL84KNkSB2QqpHiS0wb870rE75vTP9G/fzz9CjJ8X3n4xrJ830Dr70+nX0KUb1Ud8H+e/pkV/36n7v7q
# DATA 9GuPhQJ/e/qHs//z9PenX5z9nJ79g0r0ayUh+PXZL3CNfvvm7HOPvkCRUIQAoUyIPMhzECxk3cA/OzHA5wH158buYXhC2IEn0bMA
# DATA 1LVKBACj+mQI+ogeKLu0DAgNfFiVvadkdeMeax6o4bmnBy09Zi9m/Bp0IU6PQEZf4ifhfDHbKgF4D1QX3mCRYrML9WcnAJjD+3qU
# DATA uGn9v9VmuT71P0ZYrLCS3Zqzt6Ke+a1wGc6ikNCGvv8tdcEDyxAktOPkimUAmT2MJaEXc/b/6owWdTGnBLhrE169FCCNNVgEpz4/
# DATA jYYYdFgMnkWcsV0uiR+CQyfks8sC5QFYYYU0uPXn2MKwYOp/+TFVm0/03hNtaBJSJSTOGjeYxkVH0xVZwN3NcjPWWel4T0sccPfC
# DATA OJFAhxCuDiFoacBLAYOXIwh4Y6DgGjDBTpDgwojgZgGBmGixOgwMeGZ61XVIAlqlVstfG7KoxcU4fPFg6R0lwWARKNG/NFt9AI1h
# DATA fo2NpQbzixJL2fSJpfljDj1hrY1pEdNZ2IfnN1BsJ3FA49eZmZsKnMo+OqrAIeTL2ADL8bAM4+Rxlmyo4oHFFsdnA0EOiNGxAp7K
# DATA g9JWQ/FnCV1KeS1VtbaCb7JIyJnlG031Vbz3QwjIyQXZtHd/ARiSxIujkbeYUjPN5Qw7vzh1MoJORtDJCF6jjODObminSdJFAfWN
# DATA zhEuM0W4yhmCUxV0qoJOVdCpCjpVQacq6FQFnaqgUxV0qoJOVdCpCjpVQacq6FQFnaqgUxV0qoJOVdCpCjpVQacq6FQFnaqgUxV0
# DATA qoJOVdCpCj4zqoJhOxwMa5dUFax1/LARPEeqgsUV6J00BfPied2GJZ7XrhrxvHa+Xgf9sDEYrlHfa/m2+l4jU99rdTfWbdYwk1q1
# DATA 4/m1tlerNbxO2+s2y7Wm79UaNWovuuq3vU6nIMvXbnU7vc46Wb5clnkf5mp+6YWW5GGtbfLbzAtMVsNWv73med/3s+fr1UwysbPb
# DATA 83V5paqvpp/V127PN5pW/utWfe/4/mbHknxs1NsXfX+tZbd3Lct/fcf82/YibcuPN3Z7vNW2i2+LPe5Y/fKIKn6re9H352uvusPr
# DATA LyISKZ1Ei0TKWGaJRPbbwaBdy4tEmkeMSKRfrfea3ZxIpN9rtFvNTCSyXx1UB0MjEtnotzqdRiYSOawNWp3htYtETjGel9MHy2yd
# DATA Q45QHodXsO7gW6EOjbkYP5jXakSYgz7yMprNYFq/Zg+LqnA7mQq4i/L43krFvlOjnN0UK3MZ1YseShdRWlDfo6rk0a61VmlZqoae
# DATA XS3qNk/vasnXjZ61Yp98LtBaEHTcskNB7UeQcpRT+mESHoD0crNKo6mHUqG4W6BfsZFLW9uLgymmyQQPrpiJwCd/l5riFJwKpFOB
# DATA dCqQTgXSqUA6FUinAulUIJ0KpFOBdCqQTgXyJVOBXBVxnARHdwD1aFTHGTMq8i35qk+yoBKU5OJ7NqMAetWr9DTZwtvYELlX23/1
# DATA k1f+4zcVVjy8t5ZngJ/Zk/SDmRw2wBspmX2Tjo90/v0LSecN9Hg+vjQJpothwDz9cqpLziNSd57J0TccqgpEciF8SDfy4U+CAym5
# DATA tpxCYu6Mjjt9707fn3P6fs0RLncW353Ff5Kz+Bv5OK/1jL4wIsZ8EDk77i1u5TXDz/n06WNugqtTvB1oVE0WhnxAVqHOvclkX6kk
# DATA 6h465QBIRuinkzDDmrlgGC3bzTyT5CSayrpXVbFO8iqQ4pvEfhv+dbOeonHKtqlcNN9WIibr9jWTe7+5LvO+lfVOLuPVSnNz1o2/
# DATA t7OuLyo72huER0lIU/VzSmClZUpgXzMlaK2t/rpd+zV/S+VvZOjUvQQWLQPE88rOaXlc1kOkOxPpzfqIew72Yd40X99l6FURjqz3
# DATA llknt29gkn2hz5fmDtO5DCXypMgzGpPI0uCbe0uRcsyNS5p3gPkrdGo0jhAIVAAR872ZwIZBhLkfPwYOYabUOAmW4nikOdn3p5pY
# DATA 42gRkMeZhyFTgytii89ogCP4haP1ihRkTY52IPB88Q6sF7yiQ9YOWZ+DrAugyaFqh6pzqHqzttKzxHyV7wWBqS9DfvVD6O8ZtiOs
# DATA YmdcR8wng5B4yfA3iXRxOInSGVPQeB8ZdRUG78ybEyIydxKyMmvJ03s24JXCGZbxE3oE9lNE1HkFxxWyK3Mfuf63I0V9NIqT6Kex
# DATA obxRDP6BlwZD6OuECYEipmAyrZLO4owhnSmKmDRKzSLCIF2y5x3FkxCkPDybINxXEp0MoeLBveStybFGgBA8WKVUW1hFUGzg2Kqw
# DATA YcqQwzaDUOf9XRDz5AdAbJ1QrD3Qg8wGRIOJFtOAgQ3ZVcV7PZrGsCF6RsvsaiAwDR/OGUjykgoqSI2jcYqwlRphFQQSE5jwyyyh
# DATA 0HVgYm3Z/soWRhjHR7qEH+JEs7SbmFVuzhZhQRbsH1FGVmR0F4TCa7xUbPk84qcPxNIyv6E3RQr9a8r8r0NQtXMhNCMpi56yXJjH
# DATA Z8Egt43qnafbCvWB0HlJrwiXijILnno24SFMyiisYEI/28vagwOAGTgN5oYwLPNHVBdksFRGmXAqPiWqMuxyHWN/CZsyjtAktkEv
# DATA U8TGOTcPKYE5gcNoADXYivdmzF0S7s8wk4EETgHGIQa/xMrNigISI6tzeV9NXnqBauyFxaBv1lOMJqm5Ik5iKRc0yb6anOWf5x/z
# DATA Uy+9OJWbVlV5CqTGs2wsY8UCsdxM1F7R7D/R+2pGeWIcLJV0eB6qpDQSXu07fXahLNcziCYy/lztG7BN8e772negTLNw2o/GV/sW
# DATA 3sP9lu5BegnNHkGv9n1NEbAYhmbPEHU8xpJT6m35d91ajK9Ng/bFm185JVo3tdqdMthNpF74idRFpWefLQphs6f3OjRMi5V95Qqm
# DATA a5iOz9cvHecUFIQDmMOQeV7hLfK6zxaP8vNIIbqj3IKX21iuQXhGtyr1YiYblZXJcTbtLXlHYGjO5jSYhXkBJsDYamXmoX2aAtv8
# DATA scLaiklTOi/MSrNoQiGSoPG3EOjmrJbQy3F4PpE0bHISzLSQw05tsKZFP0hCjqjn2LDTME21VuFLBN0yhate8CBMcvJW/3L6JVSn
# DATA zj4//ZPSoPo9y1x9cfZ/sFzV//bO/h4yU6e/XRW3+meoVbEgFXSsPj/7R+/0d2e/Ov3z6Zdnv6REvyp5p/9Gt/yRvv8c373Tb0xq
# DATA UM3aLHj1c+ha0X+dptXzoGRLNoznEWwgA2MK7IDlnsVFENqK2BMMEJoAXbkanDAnk5DGlIMWPC4NlTDPQC7FGONkf61o5NHIkXKk
# DATA a6uE1evYQIt+EmKwcAJWNgCVQeCm1auKLXJ92lWghB4U3rtWsopNzNz4Jhvc9YhVkdebqU2/sFJsEo4HwZL3EZJ9PAidYNV57Xbl
# DATA OlWvoxtwC8zCBGdFmbEex/GGLLAtpy89wu7gMlGrINYWPL3eD7L8oyQcRCGi0dAooDE1TBDtypZT1LgYTQkOLaSGvckilfFMYNhS
# DATA VL370SxcUbHaxVI345lC13ta6lW7FMLpVjkUcGkUoGWqLuH8X4rI0w05/iv3+zu5/V29/k05fTHGfOmNk39aneU61KfyRfRG4XgG
# DATA dELAAxLMJnNZgZPRcj6aYEVWin4grhZE7zjhMucPkJZGtcjqKA2YUDN6hwB+cEx+MtXVkQi1GW89wJpssmAuRcr/JDK6QNu1p9Tu
# DATA CESYQixRh3ymSxwx536DM5cQhwUIWJ6IfUEqEKKM/j/IwQveB6g3USgpIH4JEyhAaor+wZ4K4Dy9Rr6Yx6CH6rNSlxOYcgJTTmDq
# DATA +gSmzvMjO81ldoe6N4jaLwParwazOyUppyTllKSckpRTknJKUk5JyilJOSUppyTllKSckpRTknJKUk5JyilJOSUppyTllKSckpRT
# DATA knJKUk5JyilJOSUppyTllKScktQzoyTVqjdafvuSSlLD4bA56D9HSlL5leeddKTsSvFbXr3d+azcKNc6Ha/WbJT9qk9/a16N/ml0
# DATA Pfqar6F+2OnVm6t6UN2250P1qe7Vqp1JuebTPw31tSAERZVc7ffWCUHVupIwlT8ix62lj+qW9FK92bKaXukgiShRXrgqbARhM1zJ
# DATA aKNd8/wOFbvp1er+pN4p1xpN9W0ln2GvN1ybz/qqfVWbXqPZHLWqtfdqDd9rdGqjpuaLszSwmg0/XJfkqsW2GpTTeu1H3cak6vnN
# DATA Mv1T60x8eg01Swefy36Hvqz+UHhpp9Oq+/0tL72I1JH0EC11JJ3NkjrqVds1f5CXOhry/2ypI/oaDKs5qaNhbTDs1TKpo3aPqiow
# DATA UkeDoN/sNjOpo06jWa01r13qiHeYlBl62FpCKrP52WcNntCT/1I3tycDtqaRzAy2ifyw58revIP6UC4I1zJBOFl6WxUostJeDciz
# DATA h5Vtc/RQ+GBXcSKNNPxiAt4F/PWWx7Y7740iRFYL2rFATyD05vIUGreNVm2rps3Xz+biOCUhpyTklISckpBTEnJKQk5JyCkJOSUh
# DATA pyTklIScktBLryQ0VDpCfPSKClw6uTP8rlwaLQeyegixHwI3pdT8lAaMKPnq0lxdhjQiq8tafehtpMsKQsNXqYaOWB/oY8qhXDzJ
# DATA CxGp3+9T8vxzuvbnd6YgRQJYoPfxfcu1930Uz4OxnO/ju94L5qMKxw32hq+evJq+ulQ32zpD2UkWd1TaHZXOH5W2zjW5A9PuwPRm
# DATA Kr9n4CA1zqQOMzMPll6A33P05nNmPhF7RgsYinDYTQk/gzZvPI5Ptp/1nUQP+fjxLInjoT5/DJ5x01HJ/2IryiIJ0yfgNiePmCxR
# DATA lDlVCcqnj1ve89LFDINqOFA9OkqN8hEhGyVslJDDg3WCTm8czbGIE9PkIWUmbBEy6SeLSe8Q3DDRlM9jp+ZQ9RDB3mM+v/sxQrg5
# DATA BpOEOd2FQTvtxzE/0V/MQLMt55q3MWi/AQyRLGUfnccuKivaECTrYAFEktyq0zAcpHo4k/Km80TgMrXjKB4P+Kwrck6FpTkw04Gj
# DATA VYb47YiyPF4yUbipNtN2wqzDNOk4la5Z0bkMmMiN4zmKTpd68cnYC8ZpzAeDt1KEv03mzV1Hjm3TW8PEajwmbO4x2uTq0jdHqT5F
# DATA fwJbxPDM5D5jnO/FOF7xmFE9G8n72JASgh49GvPJXJyNTyveG8zWzLbraYEamANlHqmitMEAG4E4LXMMUbH6B/PzSN255jjPJ+RI
# DATA DK8gtqPi/LuHozR4GXWdYMKvI0fHraMo4fuLuTQuttXM1Glg4Yk3571xZRwpFS6YxU9BU8/iOKlhNH8g6Ul8hVMkaDi2qyQy57mD
# DATA ZHI5XvPXhYgaVUed/8LE5uiEV81s/iEqH403RHBaRqdrIDTPtC2F8AhNwUDUy/gIroHT3DAzMqiZqr6HYRY+7xoozu/xsG+wkmKT
# DATA uDkm8BfnIHeWiJtRuBlFfkZRNCk3rXDTip2nDxunH9c3rbiPqsjkcCQ7ekrxzHMD3oREqQTS6DJHvry9o/NkMfUDZsAyFzJ1jupl
# DATA BEmrm2U9s9Ae3fJ9/cXb+/Z5mbUfNBnOXcxUPDvr8txoWlnu7qqgyvFGVigZz3fIpbo9k3hV33OQaiVrdmXW8wqpW7ImQU/6OReV
# DATA 3CGT+kGTS3Mhw7WV9nkZ9bdldKMQqsxf4a2snvb8qqFKV4vSPNmR4Sx9m8YW6h3ekZmLl7xW59uesVtvQpA69eoNdc8J4tM0y6eJ
# DATA dHiUYKDkp7RkFqbfopvFN/JwxF8VD5vMTI3IacRstVHfDHV4Y/hQ1kz0lAHLYJjUI60ClRnTc1ljmSawTUWrTJ6WVQhM+rNpieRO
# DATA nT4INQvaDiqnLw72duo7Dntvj+Y7oP1CAu2Lquw8ZSJU3gGcbZBdBaC2CA2TDgY6gm34QqUIm1Vonip96nNBK8j/vWJNowLR61Ur
# DATA Gq1Q5a7VM9qBvNbaR51R2OJbCOLKOBiWjIIOo6xFOlIAq2Cn2CkuLat2i98e1e++nURYt8EuRY4i0iVo1EcPgWE4+i/nuVjtMMrD
# DATA HZpAYhYYrlt2UayaQmQq/KTqIANv4VKQJw9gaFpqRVQNajHZtfN9H2tWyDnhu0LOhXbXLKpQ7nj9wvQJ4RjVyzJKgxTHybA921ot
# DATA YvpUXnrCWcQtGUa33zG3fKxtGrP6L+f3PlaC1AKdnj6HeXLUIL+wx0smY7PqR3lU4pNYgcAi2OaM0svW1etLw91pKQcRcOtDh8fS
# DATA Dvqn0y9P/3D6zdnPTr+C6M/p789+xaI+UA/6GWv4fE6/QV3o16viQSsPn/7p7FeQG/rZ6Z/PPj/94vR39OMvWYPo65JHn748/bpM
# DATA T3yFpD2+5xu6h94h0kIbxYQodbzlC3oD3egEhZ59RP1D8JfxOjGPJkotbFmSBUFckoFW7U5NwiPoL2s6Z1n4V/ZqnHvCpM05lWka
# DATA jbdqCL0xCoTVwKIMdzpCFrpWQ8JNKwmta5frUxPiDQGjeGZu/FhdWK8pNIyyYfrtaG4iwVesJiSixowXJFZkKfq87DpCu7TYlasJ
# DATA 3fNEeB1C4OX5ohealpcIfoQ9tBNPdoJXvPdisoCpEUKkRjwG3zsoPbBGwBwegGWB2uwS4PNYNn0kCB9OWI9RgnUMvkSsESSxRfGg
# DATA 7Sa5GcSs6WdPSzpoexGcaJDz9Bfx9Fon6JIO/uUInd2Uc78W376Ta7+YZ79+xy5muVoD2UbXm+st1yEUlJUMJFqUQLqa5zkibtis
# DATA qTf/6fwuTNn5kBPLiegGhAJMxL+zvgmWwFhtRW0J5bdMgimVLjXlltKa5EVmaDKjIWw630k2CPhqjoP8qAdKaZjQaJc5/UiW+/XC
# DATA FpJhMjkWMTIKQEkoVWUkkZciqFyyPH0MmZ94KNLFeBEZond/jmJHHPGIhh71qgeihnJCAwX2DKIP8gaDBHWnA6JOPcipBzn1oGtU
# DATA D9rNp+woan4+5r1h8H4Z7P6k0N1pBzntIKcd5LSDnHaQ0w5y2kFOO8hpBzntIKcd5LSDnHaQ0w5y2kFOO8hpBzntIKcd5LSDnHaQ
# DATA 0w5y2kFOO8hpBzntIKcd5LSDnhntoLA6rA79S2oH1Tr1frP6HGkHra4776QfdGSKzLsI81ozg2Y4GFY3ac3cvd2PEuB/EfbxpSBK
# DATA 2KfNJA1Mb1CrKYWh3O2tauOc2y2dH0rbo3s8+q1c69LfKv3bbX6fro9r3Spda3l+rUHXWuV2t+w3/FGj+54PwaJ2Z9RuTGr1ZrnR
# DATA HLXW5aThb8q4EjC6dZQzoIZfQ2boDZNyzasei0TPlmoMh71ua71EUnXFPCnPTb86ajWq76HUjW7zuFGdNKqNcqNKn4oSRN2g3Wut
# DATA S9q/uBqQ2LxWA5LuY6kBUTH67XpeDajWrncaXVsNyK82Os1BTg3I7zTrrSBTA+oNB43BwKgBNevtXifM1ICGw/6w079uNSAFStYH
# DATA PnRZC1hLeSJsXCtvRyEe3Qy3k91bFP4xE6V1kyIdRsNct9SoNFj/x2f9n9X1qFY+UxrcWMO0YBcuCNV4kJSPMDWGnkV1EB6VrLV3
# DATA +7Pnd2cPS9+qV5vtVo/DfvulzSl1L5iUznI6C/sXVSXSmBfRwxVIZa3IbV4cV0vhEhMup/TDJDwYBMmDzdpDWQ2X7KxvxhwF2Cs2
# DATA xNjJKQk5JSGnJOSUhJySkFMSckpCTknIKQk5JSGnJOSUhF5aJSGl9PORdawrO8+dP8dVlOER3SA55U11pNWFsCMA3QjqPP1JhcV8
# DATA 3ognTIC+csibj7dhKUnYqgIcVImn6viaJqTNHxSTPioTOX3Swp1xdmecc0dt3FFnd9T5kkedN5IPXs8R6Lcj5rrgs7QcgiyentVH
# DATA oZ81uo2b4ONWzgWmQ/aqKMNRyr3+5DyKZvOsGbCyK4akubOWm7tpkzTXatU8TXNzC9U1Oz9QuqjRiy/cFixrWJTlnozgWj90O+bB
# DATA 1KaQbvFyz4c09il5IbaT27diRRK45okWVxf5Fu+WN0/CB8wVee5jTX6RDQMmADRMn5x/9paUZgei6re0fcJkPZjs88tS/V4YpAuQ
# DATA RuNgbT9IMoLq+3Oh5KORJI7ncoMcawatT3AEsmfEo07IZ1W8H7JzG4fHZDQYADGoTlTa3I2VOE2cGOKhJCY4WfE+5AUAgUbyAPMt
# DATA KmI/cidLNDQ1RDTP0VdDTCt3bF/OkXrJAme8ceQ6wAF7cDgafw7+QEJsZLPc+CnNzhbpLBT+Q2bMDqaLIRxxgrmUJAhdpEE0HOLK
# DATA osd86hH8NCXGsjvrsJ4iIaAizHcmuH5Rzvk6emsHXy346vDqS4FXL8pt/ZQpe3hdO1uA3c5tfY+8EYNGBpCMY9OMioJ1FNItHNc3
# DATA TfbzXPBdXAet9apdXzm19VpOp8vSW2eL/hqOCaJQ2CeEsijbXEZqzfBnSZBGBDV5KYheV/FeF94gmiUJWU0YTAFRPgaJkNC9pHBu
# DATA LDMqCo5sboBRhLoiTfxMGC4mzEOg7gG9QSuGXMxwfqCJWAyrkwmHv1yMJ7macWDIgaHCmOqieS6alx87N6Kop0xoyHrAEC6Ox2Ph
# DATA 2S8Kdqt+EqQZhV/Fe1t0uhklraPny3H5zZK4Hw6gxi1UdHHy2SKUWM6T6HPfi4yos1HjnZMH1ZqAk2guUtPiST3mcuEcLLiTHwWL
# DATA I/KaH5Ib1mqBJU5AYIks9yh5BwwYwXCIoBiHSrKQp/HT70zh7+eiX7tQahHhpBcOQII2CHsJeWRRRWYXyiSA2KG0VcpavH9Gzyhy
# DATA wAGZAuKgzCmooEGq0QWY4xCvSSRYqsinCQMMxmEvSCreu8BPyCYZKVVuoITABgEGGEgi9MZCvDZiYrx1RIb8MbVYCyUkm0L1+jNq
# DATA +GgInrdJiLW/qL9VjHzErNZsPNM5IjgcRTZF/hiiHPFw6B2Ry9JFlH2S3nhBldoPwNjIdgx59eAkWEpgSudTtWGqwzpcfewHKBmV
# DATA c6qXVBi4EV9iFu5DRWsIKsyETxYowzXmnBPWmMN+WG/E61EGwo1RZ1Vq9jTiW0ATzvrgGVE1CKdMzyIYE1PhIyiTMP1TNKafSzoO
# DATA xQXIxHb6QZIsmbnxHtVZwHE7lZAozIt4nNbxOQ6Yki+rpPfDiEslcWLFfomQ3FEcD6xwu7w1po5G3nAofS3fhJcT+0ZfXjLrI40x
# DATA r11Y7Bt5u2qxb8HlkXRwxV8YTSEcHw6uQfT7dWjeK7pQtXXkGjS+Py6wkF7Lm1jc+110DRljyK/JtpxUFHOu9m18Cuhjo5KIFaJZ
# DATA ECXeA0SLg9XSXaei+Isx1bHEZeIgGRwhtm7Ly/y/SkbmGxZ1gTrMl97pV6f/evb52a9W9WT+he77/elvRfKF72LlF6jCfHP6R/r4
# DATA BWvJfFXyjL7MV6d/OP0CcjVf4aeyfuorj75+oZOi2+iFPz/7hRKXoXyc/b3HGjO/hTYNVGicqMxzINM41ZpdK7G4WRhDAlp57rkQ
# DATA TL+h52sS9zjibdtwcko0jLl7mV44U+4yjo+yp13hYjrYqjJzj2/J3uw0ZnKzOTMy3LTKzGq7XJ/GDBfQ3PU9EIlTXY+HxfsG4H42
# DATA gl7Y7ztPguVVSstQH0gJYydCYE4zDaAxnomhIZy4zPamunJVGTMIDSKC8XxiT6AOwVc8BZL76KHHduF9yNsDJGx7hP2R6zaVi/Yh
# DATA ONo10zfabBrOmdMcez/Ih6crGjLbLG8zTlnpQ09LP2Zb9p16jHPpT+TStZzMpTz5yxGTvTkvfg1OfCcfvqMLv24PLrZYLHa2bfIp
# DATA 9pjrkJQpFjRTljGcE1nOqTbDQEnMIPzGdAOIdE2pSVNZrUUxjH6GuFVITxxHCcvFoLG0rAyVPEhxEUfGjaIwVkPFsV5ARGYJtMWx
# DATA XUnxSLaZYZpAH3tjibgdJSGfB5Bq11vdVGydvD+oEPj7uXokh/D/XCWJhRnyMiNh4sRinFiME4u5RrGYc3zGbpLw5yLbG4Xnl9Kp
# DATA fiJw7vRhnD6M04dx+jBOH8bpwzh9GKcP4/RhnD6M04dx+jBOH8bpwzh9GKcP4/RhnD6M04dx+jBOH8bpwzh9GKcP4/RhnD6M04dx
# DATA +jDPjD5Mq93oNaqX1IcZDof+YPgc6cMU15x3Uoexq6Ve9WrN9qjerh/73cb36Xu+RnrtdrsxWK3Opu/VOlWq0Pax32h9n77nnyPb
# DATA 7PSULgu3pbSVNNxSdFj8HK9Eo5tv40ajkJFe2G0XE/T9+mUTHFS7fru1kmDHv9oc1hu1q81hQ0zn6nJoNwq15RXUodUoF0xwQytb
# DATA jXIlObQb5UpyaDfKleTQbpS6JH51PeWCCZ7fU64kh3ajXEkO7Ua5khzmGqXZuNqecsEEz+8pV5LDXKNcRQ5zjXIVOWz6Vl/u5lu5
# DATA Vi+kqC4kqvaLzr8V1gtSXK1uI2isFUtbJzrWbNYt0TFJPzGSYBZI0amu6Kf5zSdLoNnpWgk0uxdPIFeEbusJi7BbAhfRMxOMpvXM
# DATA BO5ZemZBo9Woh3k9syH/z9Yzo6/dcJjTMws7g6A3yPTM2r1Wq9kyemaDVr8WdDI9s06/EfjXrmemoh5qQ4OZCUkwnrAkByis6IVe
# DATA pDbzsw6vVK5Z9M+nXNQx+15IIDYKSpKTwl6UNcnZgUhe5MmnrtZ9z8+Gmb6s3yWnb6fJ8VG421JRc5fFaSvV4qqzHTPRNpIPO/sy
# DATA kV9ZPazVrUVidW/Nz0dhtLnyHstRMIhPeCEGK25VT9ucVbddDljwrNjM5jbsp9OTWFXb1c0aaHadnhPRsGqrYJM8WfadEJoTQnNC
# DATA aE4IzQmhOSE0J4TmhNCcEJoTQnNCaE4I7eUWQnukrDuihrujpMzwmQpd4iKpizi6h4qQ24V18w4NbGQzezCt6E71MLrNTxxGr766
# DATA /wgX+bbDaLh3Ek0JXREOW87m8WsA8R9CFGPyI05n/5HuQbM7LLTGQiB7Db/b6Lbafrd1i7O0/13+o7LQuwMM+EOavdd9GXhr+4eD
# DATA +JG8o/iKvd7+4WOmzdzr/bj66d079K79Q6F8w4Vvc9Kv1g4fhwTWFReclRfRf+ME91Q+9uluxT46W5DXU8PeY8kejOOO+vkncTTd
# DATA 49GKahD6cOgMr6ofZYF2by8o9ag5gld7JUKPGZJXpR1Hdzai2XGEhhlHtkHeke5B7UZvkrLRzBGvZYwvMwIcIEe/n2ErwXSwN472
# DATA D6WO8r/zqjRN3NVQfLdW3c/fABes8vMG7q3I6Wkytsdass4c/XTMKo5ZZZVZxRwGduwqjl3lguwqG0mxr4F15UPQcWkGkHHMfB/M
# DATA 2WWIV54ukddNqNMxFKCrEgny4iEX5hxZOvVQNiKp7zk22RVFupolSNey5ehqW8ToGL7A9PEB8w80RUGMTt2TidHph1Y04lqS1EOB
# DATA SJu15NgnvYXo+nl31oQNmBDoeTcyw+5HJ+GYBtFz7vWr6t4pQeDCvbtL17F5o5dziz63qnV/pTUaxB+lhB7CgaHaM/Q6BLIMLY7A
# DATA 9yLVDivJ7UbbwyQ2XhovEmj5DkVOBfzbghrB4ZDp00nUgkDiVNH4UBGXnjp0b8hi6J0rbDGj+l2b/4fKVKeGGetGYURm16a1UVe1
# DATA wHgntbkXgTEk8yUOdDrQuQo6M3ThUKdDnem5ePKpcf3dZ6khziSHuCE5CvM3oNMIkk2ifhJbFHgLRqiK/y6g3jXtQ91ilfvOOMWs
# DATA RylnqEVKmEquH08mYdKPtA9k5JqEWGnBxoWduf+4ZLO79yVa1VsiZhZilwncqBFQEu1fcqbYS7GGf0udd1uFqCo8C0vkTwqcKsyh
# DATA f8wAkLnCB58hnRZyOip/stwghIM682uxp4n5QidIfc4jT+sOM1DaT60AOwRN0RegNSX3RdtwoAbnbzKA23RXP4biBnWXY775jezr
# DATA 5mfYiHD3B/iwBV2KY9YIT0KoNiSBk9gC73ItjD0f0qHV0c5M0oEGJaPdwRFrWd1RdWnXRUEOiHfDmH4uwWC2pmTBt/v/+fn/1TKl
# DATA KGZb1ayCYoqqkgwkmS8FjBG+Y88ETR6NJNkJ0bSvDNw14Pmid28wADUePS1aQH10NrJ+niiyfjK0V/Agwz/xjqyIohWTgU3pLRXv
# DATA 9WCaqQJOBzIplZ/ehiIMXlKvkpM1KkH62Mml6rVgPZeo3sbm6s3ZotQy8LJgeCrIPBjrer7HejLkJGYlqTU9seZaC7AJYB5NQluU
# DATA bTZe8OyZ5pcLQfSsgKQi+t69aIK6GhJaS0cQq2LojUs1H19nccoQveK9BfFFvGYQpf1FigbilGRR8ipq2fS3i9bv5rpVPVfXKkZ8
# DATA Gnrn+KDr9E3s7Qm8+n/8pg6tpAHVCRYPptAzP4F8ENnWguqO2kKm+KlXowbtImgh6y/9kOYgFe8DGrJp6n1PDFvMFwpQrJPE5xU9
# DATA hDcOvdftO3CGUMIlPJNWm7wq3vfpa8iGTO1/ZYZ86SrePkLkqvljcrQ0yaAkEl3HBs4OqeOXhc8p0wIDdyDZF4xpJnUoKz6pjAVy
# DATA N4wUcZpASY9jQigPvg/uUpwMTJm3NDCJBFMtSlWSl9FvWEKRvHGlH0VCeQo9suMoph6iHg5k5Hk2Bo/WhQaPv15EvPKpnbduBKlg
# DATA sl/ycTBsNkDGQBoYyXQI1e6l42hG9cmdg8cWCJ3x9KbH/KY6IggGVXh1YWLlock7CufSdFyFWEhM40mIC0eLkAcOPB1NZaJC49L8
# DATA SoaP63d+b7BfgiZSZEzbDIsS1pifxDIgS9ViNE5FQlOIksMoIe92glS0HTONbWQYfmm6jq6fqJ5PWJBZnfFOGppwWpFG62M1uaO0
# DATA 8cQkxkIuzx0wUrDshAwvwKzFys3DFVk2tuGKuSKVdZc6mFrg1UTC4r8FKlrwlbrbiDueNErlPK2nFyHkks22XMjFhVzWKCi4KMuL
# DATA H2XZGEB5phQVckcFVj3l2NZa8MbRHEecmQmFJTGhYqm8CYdgsgf5PAlX7NOWYHiWucrP00+yDn7IqiQffbl7mwbSYn/TR99zx+s6
# DATA cpbPOpcvF4KxDIdFOYmVI+nSf/sxrEPetpz2dVYUy2MWd7PJ7Lk91ghzWM/xFy6PWokZ+XfvMyY3JgIR5GC6NKtW349PIIe8VLbz
# DATA mscXFohOEap6zXuD7g9pMAUYAgjJkPBrmIRFEza4aXois4c5Ntp5vHTM/PuRUnTV2lQQow0Im0EfF9xlBLx68cNwRS8qby1vRyyY
# DATA yQFIqo5Ff06FlGZ/GZacbJ3LmPW4bZXLf2ZZyv8FycmzX3tQpDz93enXp1+sKlwW7vxzJniJ+0ve2c/o2lf0329Ov/bOfnn289Mv
# DATA 8QTu/Qq3/0EkMOn2b05/d/bfIF7p0YfP6bY/yq1Ox/I5gGxeynH/RB1ANGM9Cs2Tcx4JKp7slvfShUxYZUM+69bKg9yB4TPYmXBE
# DATA YCrTqCEmrNzhECfD0sKIN89vUbF8XWjARCrDSVjmIZx0+psWsCw0yfWpVwIHHFvDvTI8VkGXn4pPKBM0T3yoTBImOEVE7EoFLXm3
# DATA xChIOV4D6R8VKFcIxola7tqCVy5veQ+49EiwitGOLvGwOUCATQsEmTFLgPab0XAY9bEhH9uWZcdNqDXA9a3TkNKgnxMJ968oWu5k
# DATA g5thSb53PS1dy50K4QQuna9/Al+v5S0v7uJfkgjNDbn3q/buOzn3C/v2G3PtYpa5ashkLp9av7kOkctcGTElD/IFw7ZSKQCSnczm
# DATA 4gpnCYYe6NSNgl7EC3/zVLcaPXF0hAWWB2QGqczjyY7VMjem2+KZjQceR2SQWP4Shb8UjH/JrhKXqEajCYhpA+V/TEM9zrBhDURJ
# DATA O+rc87bXFVlJZUnlHFiQBSHOJVOkIBXUISoAK59peRYmZUZ11AKLCY+yhxZMwI3IcpkA20bY4DQwnQam08C8Fg3MnR3MTjOZC+Dh
# DATA m4P2l0H2VwTsnTimE8d04phOHNOJYzpxTCeO6cQxnTimE8d04phOHNOJYzpxTCeO6cQxnTimE8d04phOHNOJYzpxTCeO6cQxnTim
# DATA E8d04phOHPOZEcf0W/WQNbcuKY7ZDbvPkThmbuV5J2VMS+qt1sxUFut5VbF2ocLr8rvUeF6yrNFpVdtrKhyymy1/1GhMyo2GV+uM
# DATA ROrMEh4rqpFlwmP1FdG3qpXXgqTaSl6rrU157fVanWawklffp7x2WleV166V13Zna16VmN3avDZ6Hf41n9d6rer5ZL9Xk9d650ps
# DATA oN3vtILaSl4b1au0gUb7Smxg0A4GrVV7bXSv0gaarSuxgXar02v3VvLa7Dy5DVjJUWqNVnvUqlePa63vdwryuDSg9puXE7GjsVSL
# DATA 2MmwbInYNVo0bHR2ELEbDJt5EbtG2BhUMxG7ZrvVbDeNiF2/0w97/UzErt5tdtr+tYvYYQ9VWVY3tHdtWPp1llpdhzFndv/FdOmK
# DATA Qdd6ttTakqArp8znVHaLpba2xVL1nDBLdHVVRsWa9TQDEwU15eo2V9ThEFPDgpP8p86/G124aEo25XVEGU6MoZFXp1NWs05l73KK
# DATA cbJioBZx1zaBCe0V4wUbxeasFtiCTVctxunLOX05py/n9OWcvpzTl3P6ck5fzunLOX05py/n9OWcvpzRl2P2RiUlxzFPKvR35Ssf
# DATA 3qOvt/SvIjTHYPOTV95Sx/8G5iQkDuuxkhlrsvXDaLzHqbOymvBnppVP6H/Te3PcJsmqH5QAm/rG4jA63QFNuD0+wbMm8VvFVDgZ
# DATA 69GUPYKRO3M8iO6g/eaD9u6A/Qt8wP6i7IfPzMH7LLC1nQ2RSd74NOuUPBQhCxAsj+j7Ni7Ep3tO/zk7sXoe+04WqLwObsQCC8EV
# DATA EyMWeRzOYUW8pwR6mAyBapX6UMqJGWqhDxaIxvAOBu9oAVGwXsjaYIHF+g3eA5qsw097b9PVGCT3mv1QaKJYokGxK5DdxprAWU6U
# DATA s6kr8gZUP58pxzn0nhgEnobNhQ9nMq1QLNNF1sOtTEqFLofotS1+wazb92PydCN1Wl02v2ry7fcD0C0amv4kPAkSHKhXhKInwViO
# DATA 5gfKQL0xCsI6CRxAj4JEiCkk8/nz0POASVJ/sJijSOYQdJGjfDWPupaNasNUWoJVbHiAwCYMD18GYWCo1IOUWRoUsVbA8jR8Wj2a
# DATA b8neO1C9uUDmMIqYjFlEGtqQQICZUuMHiRIwiMep0mM0ajqcTPLAO8EoxPnFafstmfxAXrOmEl+iE+t2Kg4jO4xcxMgFq3K0VI6W
# DATA 6jLoeCMavza6qu9F3AcYJASK6Ekz2FCNPbC4q26YE/EmxIEluMMiOECPSYiaA0vldnlg/ZgZncyFTOG2UT1PIrheFSC7g0qwRJ0g
# DATA 2WsCTHyJQ0J4+TkZ1s+bDJsLWYab6zMseVRZrhWzXN2cZw6N2aYL09rjF9+SyNT+udWcV2HW37M8+2vz3LxslnXAjG54b33M7Zwc
# DATA ZwmYTFuXrLpem20r18p8dKabuTxvFER+fRGNB5ZHw2jx/OoivyduWLx7MOOjN7yAredSRjiZRy8+JaLYoaT4I3oohB7XPW8YnnBI
# DATA mwPHcxNRBQ/WGiL5o4SJ6oz/n4bHWvPKUID9UI3reiiE4FoAWXTsn2VAXvH+hpDCgOc9NDJawyzB/gF2BgnrmtbIlFC2DKTcWahE
# DATA 8maGHpjS0TRDdOCi+aYp2wsMwm3v6kC4A+ErgeoVtOVwuMPh22D1s0Mbq5yd7gYcA0NfsFngIbdDvsr0wuPM1SmK0lLGYsquxhCc
# DATA gq8Te6vgdZD4TCg74V5VEBF9biiCKOkiEpkZOQyyiXP10urJ2Uu5Y4MCvwej0LMI8s4Dp5+8i37ylGOoeEKiqZvvlHCyTCHwaYty
# DATA sg4rWsE/qNg++wrKWW1cUEbyo80SkrpeRUTyXi5yj5A2mQxEaZMQzVQQTE3CI6oxE5/lOKxIYtF/hpg7K/ZZssiUb6TbpvOIJsyy
# DATA AsFz5Yr3RpAkS5CyxtN8eDwJWLORUes8WaooMZOyYg9kIhlDzDye6ji5mjzYnTRb/dFdJFtdMnsgxctvKb6pX82iSBd4sy93zAAa
# DATA p2Ym8kRaoZkpX7CZ39rczLpTqGY2Qf9sSUb2WvCIoRv6XQyxADmBaLImhNj1KkdqSdYLF4AwRfPSiySejuOT8VIooRNmNsbgCl9k
# DATA lnqozXkDHwbIkRkVn6gJtxftxhoxN8pcsB0/3CJmnI1XuseK9IiiSE5CaLGSy5kOFBk4t6RWAsv66SAKaBY4YYA6DOdL8qcL1HGk
# DATA gleB7slKbsxM5nnRhbxrpo+WmiUccr4PMSPlmBtHwLBAGIng2hP3zW0FvbF2vfQYfH/nMZgMdk63iLpu6E1Zezt9sFwZf7W2jTQr
# DATA UI0QTTPIGIWTKJ0x97X3Lo+YAUcJxkFyBFppMDNOU61TfxInMr5KX5HBdRhAIhlhgSvpl+tL9ewPq9/feVhVvovwFej1UdRAOapB
# DATA oBWsTZeUdW8Ml7EGi4JDEW3h03Egx0FTKn3r6GiKUI9MRDXCRGCFqcEBOpNZwnz1NOpKM3M+rqLv7VCw52JoffNCQ6umdQcwGSTB
# DATA CToI704YR0NroVoF1/QdCj2EAbaFUuWA9l7wjo1nMKPhxtKQp7+YVzwO+Zm1bLU9oJ8EM9Q5HwnV+yl0hOzJ2nVrCS/Vojcr4P1E
# DATA EdoXP6aYSWD2Q/L2UT/NS2B+efb56Renfzz96uyX9Pln0LOEbOUf6c/PoGN59rm+uE4W85vTP9D/vzz9+uwfWO7y7O9YFPOPIonJ
# DATA Sf+OrvyS9TO/ZuVM7+wXZ38PAc2zX7A6JqV9+oezf6QkfkF/f03vpBRw08/oh9/Tz3TPv9JLvjr909mvnEzmcxEoxbY0DFdqWFSW
# DATA x0mnBxKLYhfWo+lBib8fYbM7oqh9SNYpoZbjgCNXgZkimJhr4CEK1x9VvLcezsaALzSYorGQawVoMnbgrfqZb4zJf0lPRP6cgqYd
# DATA Q9Vjxk0raK40yvVpaLJRmruwtZDX1FUEcEVxk0w7is3t9/mrB9KuxRgkYVcpoBmlkhVED2VnY4gzvwH0g5bh3Kln7tJ216Ccyauk
# DATA vFoeTTDVRWrGANTwNA/5iFofdszH+r33wiBdqOVbqrEFRKFYXQEtR2OliT2nrDPkzaNxqELWCcfLCSANFuNVOc3dTHIz0in2tael
# DATA qLlbOZykpsMF14ELtNbmZeDAS7GcemNQ4OqRwE5A4EI44OZggNhloRZsuc1nrU9dhw5nofhcaISpWbvQZKYovqkZirPKOUYQY6z0
# DATA OO2DNFxbvPRsmP8yAT79NlSGxHK0fGX6IJz3EffeVY4z8/gWYqDMpZn7nwhOGGBfHlijwFBD+fUkRT5Zk8MDvPBNeYsHZRXHRz9P
# DATA U95H5vEeLsEiOqhIXgnFlXiUUuvkjRIctgrMMpqT3nTSm05681qkN3fyNTtNgS4Cmm9yCnCZGcBVTQCc9KaT3nTSm05600lvOulN
# DATA J73ppDed9KaT3nTSm05600lvOulNJ73ppDed9KaT3nTSm05600lvOulNJ73ppDed9KaT3nTSm05685mR3qw3G4OWf1npzdawPew8
# DATA R9KbhcXnncQ3KfWI3KLXF5qxLtdlfynqht2sYv2G8FDxL34rr1/YHQzDzmotQxPQr49qfvOzcsdr1jy/5tWqXf5Tb5Y7DY/wcblb
# DATA LzfL7W655rc8v1tu+16tTV/q+cZodTrNbijvyOfZb/hZnul9WZ5bfpZlURa1DKNZb4WrUpbtrldrtkedzrhcq1L22p91KbOtetmn
# DATA H1qdcq3WKbfLzWa51ugWrKUW9sNaQfOw1wqGgb9O87CxrigNyX1f5bhtiTA2rKLkbXzQ6fd7axQZax2v7nc+67TKDSpJvetVqUwd
# DATA r+ZXPytTW9QbVMKaV5BWDMJ2o7U2b81OO8sbJWxVc9eyjGpeLbLW6Ddal1Bq5K6nlRqlF1tKjZSXfncXpcbcFSg1+mEnHFhKjUFr
# DATA 0B5kSo3tgT8ILKXGWrPfqV+7UiP2tpe3QRpyuFaMS7CxeUgjGVuUEKUc1goz4kbn2x7+JajhMdzIktD+1lpilF8ZTu4Y9fet/K2d
# DATA S3CKIBS2Y/5V3M1zEA1NDy0AnguFqna/mLCihL8yUchCnTSpTujfuvybW61qNI1sZLv57bUKjwIWqcwy58uWS60FrPUSjhulGs81
# DATA Bo0n11uBVIpvN9/O6RSahmexhcmQ04F0OpBOB9LpQDodSKcD6XQgnQ6k04F0OpBOB9LpQDodyGGAzn2nVhY9Rdl0DPFHQjNa8vG+
# DATA Pu9+Eqp4Jss97im5SFzAE5IUTPVtbPTbq7EkY38i2o+5RNRc1UpFrpyfjJDIgjxZHaeXo/beLAr7oT6NiDNyiB/20B55Hcjs5I07
# DATA He5Oh+98Orx4RMsdFHcHxbfzbj8zB8jvRw+lC5XIP02XWPKP5JClLXxjjjxapKnoMmM51IlnH6yeesZRUB551dnpIVKRk5lpMA4v
# DATA SJ9tWC0l9MhdnG6OJwiN2ue8HXP2LszZvKOETREfNt+H8RK3/Yj+buHMJqc4F/nDD+Tj88CXberggiSRr28miVS1KQSRr+MU5xDH
# DATA uuGUMj5IbJbxCLmTqeA8OE7nQ5eVpjxLEHiOo6GcYI7nrAKRsmtCCArJeMOQ7GgMQEQTllgOHnNJtCLKk3BnXrZK3tixSt7SnKDk
# DATA k3WFvB6MwSvAXL2cXepMfMGcuZYlHKYV9YaILtPTqCleIOF5HTTnyDXjD3VBQn+RnMxHYtOrqBjdDy5YLz/aXC/So5SlLAaMTDIb
# DATA mQYJzUm9Kc1pPYwzLAwK6lYsSIBmIBP/AaJhkwqnolAGQoKUdUTo8wzj/fFSg5unaCP/dUcb+SBeMIfFTxZHWX1otumZZp+OJ0Ns
# DATA GoFMAw0CM0yv0CFYzUjJGA0IapAz61PFjUfxAifeKt5HmBAwtwIzJQiuOxoHPzVEHU/IPpsNhResnw+2cM/qQVVqiObX3kxfkhr6
# DATA IImPYQNUZprdHIVGOpY3yZHRBIs+WDjuTb3FFMXVIwwIglkQFbJMYzDvgyqaF5efYr/5cMd+w0atmFssyVpmZJjEC7CPL8BUMRbw
# DATA kPAZWcT7oYo1GOiRBUzLkQylDMtsIt5AzIXG62J93CyV7cvC0JDBbDcJd5PwnSfhbsb9gs+4N06mn2nKNt7HYna0iCor72q5e5s6
# DATA dLGF9f5LFNdsq+vIVkprc6hcCMb8rUh/trIvUgymH2PnkLxsOe3rnKiTxnd/sLKtUk/yV9nlrMf4C5cm59/HOWUviE+w1gszjg3I
# DATA PGkCr+ML2UN8dJrdzTPKW/c80TntSGzrmS1VYr454GA2UG0Bav/5m3/SMIJfOfKFyk4QpDcPx2OeuiihCWH0+h7wZ+odCcoK5qwW
# DATA MQALG81YRotJTzdX4CWj5Xw0UWiWASvPDY4i+VmQH5ORYdoMUjOL88vjPY8g6VLUyCWqrSTMCOcMG6BegRaZoUy64iRIVjh18w3K
# DATA okYGOLJi1UtIq2Ul41CbQ207o7YVe3NrJ27t5BKIbSM4vE7yXRZoGioefSZzR13zQnyOg/fpE8JvAwI45+fZay0rSyeCFRlbDnLX
# DATA cmsastRPl9+m8ZfPfvMVb68/OU/oXj9qhjNzwawwyAGRomR8LS90b0vGVyu1zesvakOBnVm5tEtuzcMmu9kVk9/uVWZXbbyg39/T
# DATA /L/zeJ4zib1vn5dtk4jJdnblnGquWvmub822gq9mwUx2pfIql5h8yFs8TFdILYkoWNjd23ImWOVZbU+2g2rZJRl/IpGqmpHvViD2
# DATA liTxhOJPgq1YSisbAmxW6h+mZn8JOp8Bt+9JMNUwNbPk8MkoGofZOBGBrXaOvToJU96alQ7qzWFG3sz0wGqFExBXNq7I1jeCugUT
# DATA 0DutvIGS6jOjgeYOxpBqjT1UqsWE7sf24Cwd5pPuB1NwB8+oABHOKQbJjBd6OXIMKXKEK09GoQD4bOBCyUA0zeMaL2wR6Kh4SswO
# DATA JTRE0+liRkOP4g/Ok0vf4np/WdCzJcLFc3SeQ9g6XL9hDa4vz34ueldQzvrm9F+VNBfEuaDF9cWqAte/0G1fQaBLpLVO/81Khz6x
# DATA wNYf6B4tsvWns1+d/m+j0nX6Bd34Fb/rd2f/jRW6cNLBO/3t6Zen/0ZGE4yd4NZzgf8Z3FtbNyAVmMSQd51gnGB7MziGlVpT0JPT
# DATA kMTsfTQyToX1+4R5w2XpQtNul5Ru6BE6+yjoYZyS2bqwYbPNgOy8F2KGsE1s62O6y2TISW3loH82Mty02lahVa5Pa0vUvo3+E2/J
# DATA tt5q3fmTlJpb35g3sKuU2ApE2EqLK6gFQimMk9c6p7muXFrrg4BAJ36mXDerpWq1yl6DKoCGqIr3ATkQg3pYwYInXaNghrVgvfN/
# DATA HvQOkUmRo06NCAWaK3xIjgBnC4oaWuea22aYku88T0s869wCON0s596v2r1rzayLe/WXI5h3gx79qh36Tv58Z3d+I95crDFXdDtG
# DATA 9yz1oevQyMoVnCV+UqXZbheTJt1BqhbNBlg06wGZB9hJXKKCRpD0oU4TURHGEbSkpgP92mEQjRGv7AfQKmJtoXyx4G0DU9ETcnB6
# DATA gTmapjMUCSFS6iG7qmVlKTNnQCrvo/yzShNvRR+RzSG8Qhf5TDmfNuf4xhQrfDyHXbBC1CyQAGw8YMksgQWpOStOJbq/JPD2EJGy
# DATA aBCok+yhAMMwxT7EKB1hHTNAVKMvuisoVzTEBsT+KJwEHu98ZxWuGfsiJ6XlpLSclNY1Smmd64N2mursCJ9vbhZwmUnAFcwBnHSW
# DATA k85y0llOOstJZznpLCed5aSznHSWk85y0llOOstJZznpLCed5aSznHSWk85y0llOOstJZznpLCed5aSznHSWk85y0llOOuuZkc7y
# DATA G41q89LSWY1he9h+jqSzcqvOOwlnccVyXrpccSLNVK3l6ChatU6+wuvd7uYar9a7jVUhp67PklQqKUtcql3tdLu9deJSdUmkHyVM
# DATA QaVe1rK0peqcTz4w18mrSQ269XZr3fPN5k7Pd3vdVm/d853GLs93wl47qBUrYeI36p7vt8pk2M0um7c/qdea5Zpf8/haWa6Va7V6
# DATA udZol9ttr9ap2UnzhtGCPFdn0Bl019Ugy4UVLL/d9Rr1Ghk8Xu1VR91qITlTdyvJdS8hgcVdSEtgSW+0JLDqrVav7V9GAqsadsPA
# DATA ksDyKaF2JoHlD6qDRiaB5XdatVb3+iWwaCZUpt93mrT7PvnKfNwq52nE4+kUPT4gZ3SfNIZT4FMXWCeQ6NDKukS8xfhRIWRi+YCV
# DATA u4MC7DdQvKOgePaA9trFeeC6OZ+OEnY4Siirg4gTrllsa+ULkV8IkDmiZ098FJDLnjBucM2KXVGGa23ERxtqPsKwSbTLBI9VdhA3
# DATA tqZf/P2cesq/qIXicFwxt/Vk8/PGT5/zmg1TuM2yXsbAd5Lj2ma8m6f1BWNeZ5OL8bmTS86C0/lyOl9O58vpfDmdL6fz5XS+nM6X
# DATA 0/lyOl9O58vpfL1kOl+wBXVCPhwc2qpfcyyZckWgdHfE1uNF0g9hIGxVh9GQQabqmHebVQCe+QhiBW8lSYw8vqmQF7oXQR4ao5Mj
# DATA GZPNa+8UwLQ1J2AIW8LkoiTqX9jWyO2wL5pjJhH6TkPFJ68wrhF47r2dHf0nHL1M14wF+4ePGaM/ynKDrZbDaErVoVTNmEZU8T4c
# DATA W8m/gcGHuitCqiWcY5wEcoaKWx1v7WGPMs0v+UVW/hShLg01OAn1fmzwqXeCM4sKfdJvnEEya659nNop6x/pl9e24Q5uQ2qfrFx3
# DATA spLtP8plRsioTB40SaN6E04DIh+C+g8fGzD/ySsm8QryRm81F16lsQoqbHSNent2DPKW3Khrg88eFcurimuMbWt/4XKua7zdkqHJ
# DATA HF5PCTFeljrbEwzdnydjmvL97d/KV2wGpK/73/mOfKdHqU4/eeUtlnh4Zf/RBuStQDcNhen8PiP2PWlUR3Hv2BQuxabgWBRebBaF
# DATA i7LbP1V2BROAlRIJWZ/F5D4PYG5339c03FxSPsi6ALVltLkgb+qz+xnzgOQSD2178D73W97mhUWhjU/lqkPAgtX3sqduIaeah5CP
# DATA xm4kuDdKTIoKgXr1dnL7Z45s4jk4XM3/vWLlhDwpxlXrJhS5RtaqJlyUJevjJFLQLZqyViNhN4AZw5JleECYuSwFAj4BkdlkIRwO
# DATA S45TlwyBvhijMh42FHjJVBjtLU4PcBwEjOjj4ZzFlZKQw+iswKUEtxjoe7wwyHzj0/Ahx3gVs8a5OkYvxjl5k4IDdw7c7QTuCkw5
# DATA jjPLcWZdANVthI7XxaX1jhA2kWGrubwKIrCZZ8o+N83YeBMk9yqyoCtXF/223omhGcf1bWBNl0gZLnOwLEewThU5HnNEmwUQsFbM
# DATA 3u07CDEdYkyTTwfqgkLU8q0kfzgsrm77ca3kl+qfklPUOdpAKa+CavSud/gTm2xegtjcYsbW7KEVBWCfJRtOYo+3kmwRHm4I8Ibu
# DATA YeHOFaHgjWTyJoaVmc7zyyOPKY/QSymMtI7ibGEIzmbSa0qKwuy/BsfBfRliFZsZFFZ0GBTdRNUD872dTPNcaMKaFUCkxQ7JKX4s
# DATA cpggPROJpPFSBUJNdwfDlRBw0dMnON3FrpM5p6zwX8UzzQWPSBh50Z8vlArTOJrgIm80AmEVSOJY7QLcXanOSsEQsqmIDZOzqYW0
# DATA Vj50irmlXuE3oUM15zOWcz7t/IuBUDM34yCqg6g7QVQbiziA6gDqVuD5tMle3891kikc3TyaZKJM92WZlAlQS5YKoJTOe0vTIIJg
# DATA Ecd3uLrod3SVQcy+GryczBYaHFG+sOVsujR8kDsyuHJ2TW5ECYqsAISOAgios1K/D5nfEoPHmmidOnG8BqnKHgUYGH9S6kAKyegf
# DATA M3BlrjD1BCTnQ05H5U723JhhabNWkdn4wKI/8jmPK607zJBoP7UCGbFzAN4RA6PcF21DmOiROpa8+S6Lx1ZkHM3XLSmHaXTEZX+T
# DATA P23BrnltcNlJYAMWpWa+CTbm2hi7q6WzXkKAXdfGBQXYHz3erMAuFSsK7JjEhVojXQXtl1qJ/SNsGaWSJ4tUtnuxBU6ZO1UR6WIO
# DATA BGVOvQIdYRNGgA0UXm9BQFcxpkb9ivdmxASrCyba9SZRyrNH2euC7UqsIsqbQOQa91ZeGRYlBkgQ0esSpc/2xNL2BQu6YAX/5z/8
# DATA YXMN56xRKpopXZNQiH8RV4360dxI3vMvmfoSc98SqBYu1XimT93PydoS5vHF4dV5JPj83pAPhdPcYNKLjhbQfVSh35Ie7kQqStQf
# DATA AwL7TOEbDfg3mbBfRY1e0lYn6W62+n4wEVMAlXVWdWItmOKAwVb2+QqrLXiqx+Eckliyu8k87bGMB0YvFvpYQlpW1LqmYAZEhyD0
# DATA R9mh0ZOaQm1QMB3k6ZvfX1/I+ETrjHNPpfhsES5CXX/vYgaHSRtNoDMm5pMg4mAOX1DHzUMIQL8pHZLXJMRw0sxQOWFU/RBHC7g+
# DATA qQKnCCFxQnN5CjK9IVQUyVWi0a7E9MzQfsGKfGeL7SknIXVYXKH05klwTH7zhMqgK/NDdZRgpAiyAzHLhDBMOEgVKKBRbjpn4Tik
# DATA BVwi8xPqyFMzMqhRdUKjRspzyQgUj9ayaiYuN48UnXtI81/Nwg3s91Tr9aNd6/UjVuCzlqtwvjHr3Wo5LAmPsB9cDohQQVLlMuBt
# DATA MvZ6Q3mecqwiQ4bhcMg1bI8DQS9l8mqaoXF4R+5R5ozRVFBfhMH2J7KbtVCheZAgexZtkGCuSPUQrtW7C/XEjoMtatcfDUT9UQz+
# DATA rADxUmpJ3RAvxcKbLaNHLRHaCnr/fPrN2d+dfnn6v0//dPZr6N6d/QySePTfb05/e/Yrkcb73ekXZ5+ffoW/p386/ers16uKenY6
# DATA rJX3M1bjw7PfnP0ST51+TRdZb0+k9+jvHz265cuzf6Dn/nz2c8jpIQe9JDwpG+m9r89+QX9/jZ9Zce+PTlrveYjWiKXZevMy5XwQ
# DATA oZdOZVswFBt+aGIzwnwPOEaIYQCmH0YKsr6B3x/o7SRJ2I9mCnOlC4xH3NsnMZP1b1XSe0PyZXUgJ6ZnR2lQOzeto7faJtcnpSem
# DATA k60kfiimJJQnxZsxEllrjuHJtahl847qmTp0QVUhE0a8bRJOF05Pb4c2u3JJPYH1PJbz0IMos8TNegQg9OgmeJ6HsY+yYYnMNT5R
# DATA oj5a4Zx51kT6lw8doNGiyQRndCAmRI1txIgvZH9bZICLneppSeydXwinsef8/BP6eS2pdyn3/pIswNyIa78Gz76TY7+IX78Zty4m
# DATA WawBS1rvaXad61DSKxZVL4pISDVgusmCR0xtl4j8r/jEkohiyeKsrLEKk8VxOI9n/EyY8oH2mODSfBQP0l1k8j5EHcoyVjFHVL2I
# DATA EPDGXSr+JMIGk5hQGfZsiaPPzIXeGaSLBMJgAROMUiVzPL+kw/ZJiP7DJVpyywgPjigBIrDCSnXaGNJgLHJffQSrtZ6ZU8NzanhO
# DATA De8a1fB28R47zVV2Bbs3itsvA9uvArU7VTyniudU8ZwqnlPFc6p4ThXPqeI5VTyniudU8ZwqnlPFc6p4ThXPqeI5VTyniudU8Zwq
# DATA nlPFc6p4ThXPqeI5VTyniudU8Zwq3jOjitds+b16+7KqeMNhNxw8R6p4xZXnnYTxcqpv9a6lGlev1o3qW63dzuvGDfudrqobymBE
# DATA ntUkUc+SaDSqWdv4orYnh6f8bi69dsPv1/srDeU3a57v+yO/XT2uNRqflVtet1au1Zte16c/1XIHX8pdf03LrUrzNX1KrVkdNVqf
# DATA tdteu1ZukB3UGueozpnEVmTi/PbaCuhYyn2Uecs4682sAuq5936r0fdb9epKluutqldr1j4rU1kbZC3ldm3SbFDePyv7XX3l0gWo
# DATA +ZcQuuNeoYXupINZQnftRr3eaOwgdDcYtvJCd8Gg229kQnftVrPbahqhu0G7X+1ZQnftWr3WaN+A0B26VHk73vDYvVi3FvXhvhfS
# DATA KBAFJUm4sJi3IhVX5wWzbLksn7TCLStBKl1DK4HIQrzfTmtdBP5CTtXj2FuVgZN6Ri2BrS26CauuZtLA8ryEnEpbpOvWbxUoKtqt
# DATA yqytrRnj+PTqV3WbGtwOVnBdUMRJuzlpNyft5qTdnLSbk3Zz0m5O2s1JuzlpNyft5qTdXjJpN1vMTYrNB7buiJDaAKfcXtn/rnzj
# DATA JUeW5VKSZ/E8GMv96FGvvhfMR5X/n723bXLjuPI9/VqfomYmHOw2ARAFoPAgqqlL0XqakWRekrb2rqV1FIBCo0QABaGAbrZlRcj2
# DATA nTszMY51xO5EbMSNuzuxsRuxb/aFxh5dy7KlebFfoPsrzCfZ8z8nMysLTw30M8mUTRIoVGXlc548mfn/8Uxyhy/u3qYcwHFUeo9y
# DATA oo2hMTMb8+07uXfckW/0Y8q9yDR5C9vxdnw7lA/lMJkVyPw754LhZxeOnGmCmEwBzZEOd4jaHaJedoh67piPO07tjlNve5x6jfDt
# DATA ZR2zllbAdjD02mWV1RyzvkYhj6ugLnTV8WxVM/DV29nfVZK2utmN2IGRCcCrp7K+SX3PmAV5FsMwZgG6QGEb2Pcvi07YYsFrUSV/
# DATA tfCtjKeQYjbDGooBh6ol/0+Jrn7exNdcMBH268si3LQiXNk8vjyogtLG8eBo0pVTIqkeynR71fccB2Ihhr4Vw6YdwXz0VvIeHqgW
# DATA FRnRoOcX9/CArTwexhjghcmJPpD8bg8qm+hD+Bh+ygMd2l5KZsm4wD5NaqUDeP0HRx6UNFHJYvDyxCgSb73QuaTW8blxaoYqxC4F
# DATA QQHCzOnrADsJjB4Vkj4OzvwJrslROsW6O0+pWIJpyBaxJQKA0+CswMjLqF2cJPNk7eauLQYAkw29X5oMI90RvUezlwPMkPoMwOD2
# DATA 3cHuYJUgRDvra04HNLw4B4sdJNZZsustWWe3vuB267ZQ2GuXB+IFc2sheNHoG+QkAZn6k7LotuIftPkYKUyRtQzVa1cVek4UOC4D
# DATA m7qggHTR5NQlalLL4ambKSHO1T9ktU1TYBHpNyZIqxrWWbU9U5DmPT16IjRLBU6l+alsi0WYZ3WPcpIuoYeNErOhss9QwehDGilD
# DATA CYFJTcobKAqd/BbfYIySeQlujvMjFnuVKEeUxTrG75qJWsxzQIqq6BlN40mBldk5NlqVPWehacV7Gx/ABimCIisARzDWRPshFubW
# DATA x/oxoCsq1rxNKerqiL+pJa66NLtFbCgJnHsFnvIVvCNslhVVJ/QY02Q/gopVybOM6oSVRYcegwoU9WVVdPULF2P8EgnY2H2SszSd
# DATA pbnM0syNU85j6jympxmo1y9MKTFIlbLiJEmGrFLHDSKTpxwMpKksFUksqXpeEGdFQQYj6M6hGWF9mqlg7FnxZPVOtSteRtyOAvYW
# DATA WwlK3VHapFpu5DDR840ZuwkXcDjABgYRyHZQsE2gYGJx2abVqjuNn5vpLvrL6vu1Sifnqvq8+m4t45k3P24+RizLvy05Lv6rfn01
# DATA ykUXhqBcfjSKqDMZs2uxiCOL2jLE+oYfePv2SkalVqYLyo34YaQIZDQFwVa5wVGB7Hbs/W1Tvejh6xTjJULGHpIUax5yqiPlHgLG
# DATA 1mGY9kVLVVvodGkwSC+Cg3Ml+ffkMOH869I4Nc7nXrWcz71a08q9x7xQg2RzX6syCYqlADpPWY5SpDHlLvELDyLgi7BZ11OHcEWo
# DATA 9AJyK9cGt8+wYHWGWQ1a8uxt6lMpdm9NeCo7lglMlm+VuVpXbQRWvk1hSvEyGRtO8Wg2xZAD0dJBfmLFIwbDeqjm0exKUfDMJOwA
# DATA OxoHNyDv6lvk3QNUgYnISmTrg7nsm6t21Up5LvsKPJVmE3VfiiKleaoopYLYJ60R+9G7k/AQW3n10gDrzWZLA+fJM7sP3zLL3l+d
# DATA X9looBB+ydNQW9c6k95iToVwI4DuE3rhAdkcxkwnC/cpNbyBQjt1WXV4mHSZ5Of1sQ7sPRKhYGZa4YpZPjGrMikN9JTrrMmLFn0R
# DATA 2WYPZlvXtMrqjMsGRsk44xjIG2g6Dx/jqvK6jDy/STWsq/Mq9Kp13jNEFRXbAtmFQNMl5YgR240x8lzXEm9/Fiu+F3NjlfeGzUbe
# DATA cn5TEV4vikMiw3j14ikkZm2O1/99/PXJr46/Pf4KjK2vveN/Pf7d8dfH//34K0ZvfbUI7Prf6ad/Of4OjK2Tv8ctniC5jv/t+E/0
# DATA 0zcnvzz5xwLCoTAprG/ptz96J3+Hn4p0x9f0+6/4TV8ff0tv/urkC8aDAdmlCGC/oq9/pADpJ8fseh5cKhnUD13m0OYBSR+SxvCB
# DATA UpPUuMDJrDNl9XvpUCjDoqnAFw8w/YuH4oKUdgsXag+nz8EBgEIJPwUOI29E5e2eHaWRn4SDtRivN7Ey3g2PTEwdx8v2tagO4qpB
# DATA XktK5fJIXqoWZktGj1W1HMQUz8nR/P1SG/XN7+Yq6UXCvOAyVDERLXzZmR/peDmg12ZFd+FMr8dRBjrIWBATQFJ1l2WoHFxyXore
# DATA BnuBREaYoQrmFDE8P0f4WvLeibt6dky9m0yvxTmlUrpA9jq9Mq62ZxZb2XWhvU5PhUN7OXPg4s0BTfs6mxXwUqy2XJUFcBkGwEbj
# DATA /5bD/9WM/lIxF3LBgn7dsEZ1GRywheQDaoq1oZQ57+tTVuAaCNUrTsJ8Ot+dqq0RvAWCRULicGLepIPilMuCE4pTuQ42IoM9YV8v
# DATA /EHYgJPC9RZNwkFBWXI0oMXdGYov6nIxwlibUA3hNeRuhnniCGtTwOwYgXlAgYrLA84pauNwzcSjImUxg9g9si6m8SjSjipePkPo
# DATA WIaG2VIQm4VeLHaIAUE5SpijhDlK2OVRwjYccjaaA21qOl/tNOAss4CLmAQ4UpgjhTlSmCOFOVKYI4U5UpgjhTlSmCOFOVKYI4U5
# DATA UpgjhTlSmCOFOVKYI4U5UpgjhTlSmCOFOVKYI4U5UpgjhTlSmCOF3RhSWK1d7fLPZyKFNXpBr/0ckcIWlp43QoXZ+eIHXtVv9oN6
# DATA a442VafesRkto01Vm5JDXEZSBjVWpBRSlu/nlHrmy67i24VXz+W/eWcu9KDlX2LorXoWeK2VC1xSlQXuV+s2BCwXeKvXbLd784HX
# DATA g9aFh54DvdWExSaQMr+egd6CZi6AKAjDZnWhWdDjnu83D2rBoNL0/MYpBLLVdaJxBgAZNzYNIJN2mwOQBWGrvgGALHcFALKg2+mV
# DATA MwBZvRNEzbIBkHV6nUo3sgBkQa3Tal06gEw30LXwqZIfaApZ7n4zOuoFgmAT2lg+CM0by/pxnVMLjkzr0TYWZZY8s+myQKmuLJCK
# DATA 7XiolJasCftsEOXenPMoiGWA53j+YrxJfkB2AkyqJR7JivFISqbML7MsWegLFl5QuavnWtR7+5ldMhf9Jttzy7horVYrT0PDKvNq
# DATA Slmu3ApzZbHG2snfOOd7MO5DhyFzGDKHIXMYMochcxgyhyFzGDKHIXMYMochcxiylwxDhrpAoXQHUSHiZaLuXrnATnf+NCazO0r3
# DATA fvpxAQ7Vg2iPLdgCOtqH+GkPVfKuqdB8ugzW0WRn97O4tyMP7X6mg6YWChMkHHWi0ogs1N2ietVdO/i7rOqsD27sSPR276Ir+OjW
# DATA k+wYW1dwYp9bcxzsI9Tvl1LEsY8170X66SlKKit50MR4sqN6K+gTS/opAaPu7b2x2r2f/gCG3V1KHwJ/jX7b/Yyf3hvf5TMZFCf6
# DATA 8S/4GsVjaWpyCTZZf9dk+F2pdZjQc6PPahjl+VtK35nyXiHh9Mkfo/zsPcEhqfz5ywlFnwkelB9xItkntvzdz1e/jklvnSge7OxQ
# DATA UotI8+4dNm0BeVNZQjGhJJt6QQ2JU19iN+7uZ1mFsS5L3O37KONsLl5Wg1QskauSQ2os2P0syzAUHYozpmyMX1PkPJZ0Qzrj27f1
# DATA zaXxjEyTz1TMX5U7ccqO7itwRGhi/SFO3f37F/+kzjQCmxff9nepi6FILARf9HfXhI3jkXbYj3Bckpc/FkP/PKsLn6s6wpNJ3SYX
# DATA q7J64G6u9t+VeraHGayuetYNhUpQzreoyWwkUsJC6OPqwK2MLry+zsDN2rx6aoIzpKc9xeVrdxdWzc9yYK6fWdckHkFlNWsPKlGI
# DATA ik6SmQMuiRafQYkHNB8yfaqugeYxGSt2c5GmYA/jEU0XlwWKlTR6KJrLJMeMcToTZ9SZcPoSL76+xLYkmZugO8ErKzl//XqczPs4
# DATA BA8iB8RX9cHpcB+vmibDZEIzs7VMmZsoWvH8HOG+DNLMosbGRaNmlomYnJE14+WWiKRK8wrbPb+spYEFs2nkxOhl6hYIeEo9yUQ+
# DATA bKH3p2SVFcT1JFr2iLyxvGU1LxljFgm4nrAe+rPJlKW+YvXeMY38I9FPSJTUhxGxXyP0cZry6At0RD/XcJwJ5UyoDU2ouf7ViXY5
# DATA 0S5r+F1pfN0EMa83ZjGYWnnZKiPl9bboQtlNCSPPOErQ0A77SW6EEoSAHsBK3n2I2KDoWFMnlLmwgo9FT6k5hoO4B8UbiG7D+SAS
# DATA UqMo6mrM2Lb8FBNRBXxQctqQVi8sUdJy8JRN4CnDRIqO9e7V53VAlAm70UQCXz6vvhu7fYSb/YA/rb5TmzuKL8Sfnwd0ip17W6rk
# DATA N2E4rtbJz8oix7Jgr54Wx+dZUTayYfyaJLP9ftYYPmHYO0t4aFzSbETGI2tRZRum0Z4Pkpi1rTpsHnr6BD2sxhmLzY1ZvhfGJsVh
# DATA P5peBGXgHPkXbJd/P4zSpx472y20ALRxFdzJpJcl48QVnjLP0DYdDsPBU8orLR/I4eG22QCYbkY1etGIy4DF23AKwuvOJlpclwap
# DATA i2FaZM1wWzhDZX2+Za1a8u0NGuNl3x8zdWaxqX3KtqI6F0UrhQyxejQCy0LykqXpZDEhVfSuKJ2WvL9hIEbU6Y/iT2eRUVCkSkoT
# DATA OrASpn1MO/oh10Tk61RV3AvIzayb2jYvT6mDuteTnPyQ6g6rIGqpZoMhNZlEaeQqxBaqQo0aJDxZuJ2nkIKcM2VV7oUsu6iQf4NI
# DATA TTI525WGnBH17uWH4etqwfXtWvAb4YDtCDVViGwWDYwDzpB0NsYEjBIYTtpHam7QEZ1F2elc8nilBrnLcuQTxXajXOtFEUQUMdUi
# DATA iyJKx1EnZiKsqF9OjljP0EzCR9HhReSgPfZtWwHL67MwG0oVbAWVa2IuagouTbuG3LWhs1ekHjMN64Sg8lBGHZKBDVMdOyi8PlmE
# DATA qF/IMlYBZeFDqtTQgTzAVjG1x+bGQlVeINdGFoTzazi/xoZ+jXxNc24N59Y445rQShfIpWmUqyqbo7/CFKdqbrwb187KWOfdYCbj
# DATA So49b/TmZQ7s/lYnF/U1M+nlXQ32yGmu6Fkv51J2PhI7Q+hb0uuJaRB2xS7IOSR4Vwv9zDaS6XV21PaUXeUX0S18xBv68QqJlHra
# DATA 9Iz6u5nnV+X4JoaBCRn3ZLzwmTtcHIbP5I6ynJOLxnw0b7XvhDfJcEqsMt04quppE1X93US1cmpU/ebGUZVtP4gsfzotbvr2LHbm
# DATA iolfbVn0fCt6lTWxU6uCxp8l5wJ4+gfe3h3epzgkE1tuZPNjMrz3mkgrZFmIYyF2Hcwu5ercmAb3qRzHvSNBZBXZ+Gas9mEurXDg
# DATA iElEk8GuZWrnFP7/E9mmHT1BpYl5D6OkAenIlOEwpOEdsJ0xPUoGGmZgigqUzWI1kFLRCdVkSyipZu+vhbTEkJwMigyz5B1b9JYu
# DATA eJiJ0EThRSl43fjnP48xpLB7ZTRLIcifHpHtmwzTzItqx6wfDcanLBzPlWq2eGz7VbNlYMl/2bNFjz/Eh6zEzxSYbOWSRhlNreoj
# DATA NiyX2MthlVusw9mEbGIy6Wza4X9jeOFXoA3mGYQnv8Hfi7TD/3r8JfMI/3T83fHvvZP/fPLr42+Pvzn5L/Tkd/RJcQuZcQhioQTO
# DATA IXsMRPwSGMWTL+iG3538Az30DW777vhfKRz95O+PvwMu8WvGIFKQjnn4PMwwTPXKJhZc4UE8QY7SMwXlr+QORyMxWDjJ0J0lwmQR
# DATA PaRSFBoBDCtD8KCeVBs94zjq0Gx8Hdzwkd7GQAMAo9Uc2tCaTOgCu2q44UKpXB7aUNURfRs4G5q4w78s3I/tK1aH+zjpqT0tF442
# DATA 5AjkwIZxypXdYQ03K7YLxxq++Ww8QC8TamfIMOnOBiHI68mUNXtK3ofo+7nvyvZ58eIXNsbTs2b/E8VhNuSeMpVtUHChJNNQr2WF
# DATA I0HHLAANT6+Cq62W+ZZ1XTjD09PgcIZupD/HSK+5hWcZ4F8OT+GVDe4XP7ZvNLRvObJfzcAu1XIuDyxm4XW1nMuAE86lEisAIAEp
# DATA zl/csRKrzznOJygUl6aCyoG2pjdRpyge3nwt24q1RDespBF7RefzbUMiofGyZrFLp0mHVxx5PNaoOObHcS3p0lx7lJroR7NJ4oVD
# DATA xr/xkB+R2RB3YiyN52yCnAUQPcPBYgTejeCNUjuq1VohWQ9UnO9HYYoIsW3XmcIVI0Yie3WEUidr66qo27MjqV+OVuhohY5WeFm0
# DATA wg2Hmo2mNptaxldp45/FxL8IC9+xCh2r0LEKHavQsQodq9CxCh2r0LEKHavQsQodq9CxCh2r0LEKHavQsQodq9CxCh2r0LEKHavQ
# DATA sQodq9CxCh2r0LEKHavwxrAKA79WCzpnZBVG3Z4fNZ4jVuHcwvPWpMLA96p++aDYan3qN4rVhtcI6O9+Nah8Wmt5Fa9e8aqNg1Yr
# DATA l0sdv13t9OYxdhRWfSnGrrZANpSTfgLwa+UBfkHVnyP41ZpZWcuxtYzgFzWjsLMITrT4gM0gF3yl2soH36quDN0kMxd6rRysCT04
# DATA U+h2iTR9r1ZrHNRaQ+pai7XWQa21cU77izDChu8FfqNfD4K5UDpBp93uLEVRbo8dlHajsYPSBC3sYL0bNBvdU7GDYa/dq+ewg136
# DATA u1uxsIPdetAIDHaw3enU2jULO1gJas3qpWMHzTY1CP/vbzRfX8PtE/vWW7CLtDk+9zYzUKqp19sRdTdxWJD4LQUYBmolrrJA68PC
# DATA 4sIL5tzuttGoCyQ/7yZzz/NhB3h1+WOHydbpxjkUaNMJmSJGbj6oe+G8oWJhA/ORtTcX6BFdLXuVl3l7ZTEln7QKfJ/8l/pjz7jX
# DATA EwfnsrUwnydrzJa1SWZ7wgEHHXDQAQcdcNABBx1w0AEHHXDQAQcdcNABBx1w8CUDDtp8N0m2eDGElMZHxRH93R80y7cr5QLNLNVP
# DATA h1yEuzJl05ivN+WQDB90QyO7zb+CS9cZIuDI+//+N69VxrduFI1LH9F/I9DWKNx7e+XXP7r1IWup8zk6XqhBIPSjBFHiKQ9FWMIy
# DATA h28QF699hHuZjhe2U4S4a57CJ37Xu/ZRNkmdF6VT+JGjV71//9X/i8gspH2nWinflqss7omuAUFqlJlDiLmz3aed7XZnul/0M93b
# DATA ksJuwlnvORfbekzYe2ga5omS9z6qva3tshQOdq2nw5+fo5GXQQGbP8x+0QywRUmAsxLA8v5afVb/PaZ2SUWQ1/Qio2vzQ7geQ6+b
# DATA 0A/pIZ/RfggnJKoWSwH1w3hS8h7HU3Y/acF3qYAiXD4by/FkVbi54/thJmU0hmhj0uOzyJlozpzCzUI5P41gKodGbgc20dUr3VzT
# DATA KVirBTljyBlD88bQQo/qRG+c6M1pZtTNEMN5KPWViRbdxOAvPknaRhHnkdFuoGYY748U+UtpqCl85ISGhQ7ELXq4WZQk0hD4VbhH
# DATA NR6HN+SzfIfo0MANObC1W5ZopmwM/noC1Rn4xzIlG5sHw74LUe1wuK/NcF+UFOiTqKRPudWshn2x21Fkofnj6nt5ey73LE/40/MA
# DATA 77LyYkvuyuM1/CSdq0JceYBWQaUrtpUAV54cJiLWlMwgGBNCjkUgK0O0FC2RiBoeshdKZJnEPKRx7QBe5J9DnmUyzKsXiUoR2X5J
# DATA Nt6FEISh2hGKRn2PDWV95lQajZodLBd2XhSANgtvYpNkCTQ5pqUcMDZgQZkzhh6wBKHPx786c8k92rjkHskBc7HSddG9B1sEHWHI
# DATA bAAqjn2l/p0y6SsaszqOYgnl0WEoPpb0EbVvKgKZpN7XfEZ4DNW+KO5NB9FUgQUmKi7pOJmev8hyKbu6Mst6ky3L7EfraGWqX5Iy
# DATA +xEEiJCP7YQiZAOiWJpIr6NoQbN9YWRR7lInjotJj6wRw9PqRYeiOaUHt6lIwuNOWdzhkj5k+hszV0yj49Jvz9Kj85dWPk3PQXF9
# DATA sHFxfRAC3M6LGdTXZzyqtC9a+qYxUK+3D3/40+hIrP12CAUtr58MpWFhcjDi0FijbuRRQU1ACwMqB7wqdsD34meCj2NoQlaY88Jv
# DATA 5y+0fMqurNCyUXjLMnuyusz0eK56RVEOxLWsvMQfgX34GAaoCaXCChyII4blkTtqnGBvnHefy7fH+C7qhCBChnFPLE8cm/LGMz48
# DATA x+IJI6BdLqDfy+J+80uksmmJfBAp5ToMH1P1kyJcyvmgSA8w0pzE2hChvsTj411oAUciSChgQNVquH/jmTUCgNnNQ1mcaiMFpSv6
# DATA dxfQZhYTcqZiulrC3LkwJi+Dn80KwjnanKNt3tFmVynnY3M+tjMuNq70yV2S4LRMyWWmhxEQlRs2pnGxXSPU4JLIczlPlt57Anuf
# DATA N1lj+anJ+2Z4Jqx+PwV0loViuivrUkaNOw11Vt+Qw3aovWUG3MXzArVrb6czPBVwJwFkgDv13QLcLcXG+XJZg+PKG0PuZDcP3IX4
# DATA IIwxoSBDpZjzas6BqB7IvIc6hAWfXaPM2C9sa/cOsZDJ+4sa5dVePt/nR55Ez9ATda2n6Jc1j9X4sXfo7iP7mVp5jZtwJaJOm6bY
# DATA TUuW2vT5hdTZrrvDPoXifUKW5yg6KtmSz0rXWToBOIQOE8/nlhZOFCxOb1gb0zRJme5YdabOguKE6RUP3BS0cceLQ4P7FvHYK3e/
# DATA VtfmF6ttZx4DLqnAqpUy1zurhVMfNdPwS7Unt5OvqdCbVjLsFIpWYS+Qhf9Mur4RxXEgU0VWzR7PJgC9y8J2krJ+qiWQvQFE7gUx
# DATA njOEHPUiUWcS9qYWQu59fa148rfH35388uRXgMgd/34RHffPS/Fv9OUreurXJ1+c/BKXPfrnK7r4O/77S4Dj6Mo3x1+e/J1Bwn19
# DATA /JVSSIfC1xjaqTRkO0zcjTf12TIPPVNnvL8OD0LvzW4sZ7FE9F7tK+HZb28SR6MudSD87TCZDLrG+ofnezYW3ylcCeI6GxwxXTeB
# DATA S1soouw0yBYoVM+Dp6Jn1NC6axFyb0BAg7UmPP5beBKOI5fNCEyncNUcueVFc3kwuT5Fh8kFGZya66u+fhpM7kEokuCXAZTjzVdk
# DATA O9K/NCaI6wqjORqMA8ptVnQXDpSTPAvZzBmhc5N5lZlOacNGTaaG0kGR5aIrCi/w0fCGfpet7f1ZSI1iGlHf9sM4fVqA9UNPP3j4
# DATA Yy8dR4qUgePvlDalCjNjGwiuxekGtLnldXS1ibO0Dd4U7NzyxDj0nLMeLsl60Fi6MxsNL4UL8eoMhkuyFzYyF7a0Fq7OWJBKuiwz
# DATA jKFwMxvaZVDsrGwAaA6LxN1oDA4VmTJmoDY5xLP5FdnSSYbDGbprLOC9ixlEhx0WLCmSUr50InvEn0TsoBDvHzIsVZvtaaSnIuPr
# DATA vXjCp2jTdGPCHUBaqfLNapgYZcgBWYQT8XOoX3s0V475gAPvCHo/+YRGNI+T16EMTHrTkvdIx1sOKChY2LwTeMFukbMCGkFmNC2Y
# DATA ZIb8gC4OpIP7lMlxR7zHnPaRuGt4L2c0Yo4OTsijdQFEpqoE5apj3jnmnWPeXSLzbsPR60wHu9aZ5Vc+07gIj+pZ5xkOgOcAeA6A
# DATA 5wB4DoDnAHgOgOcAeA6A5wB4DoDnAHgOgOcAeA6A5wB4DoDnAHgOgOcAeA6A5wB4DoDnAHgOgOcAeA6A5wB4NwaAV/Gr3Wrl7AC8
# DATA 6nMFwFu2Ar0RBc/ixVUyHJ2cRsvyvTGnUBo0c9lVC1qNIJojq1UqVAC1NWQ169WtM7+6WWlX6tWzv7pSP/Orq81Gu9Y9+6ur1TO/
# DATA ul5pVWuNs7+6Vr62sq41rq2sg9q1lXXdv7ayzrXrVvMqMzzXrrd79XkzPNeut3v1eTM81663e/W5G1f52so6166vtqxz7fpqyzrX
# DATA rq+2rO12XQnqV5nhdrve8tXnzXC7XW/56vNmuN2ut3z1uRtX+drK2m7XV1zWdru+4rK22/UVl7Xdrqt+7UpNhdaZX33eDLfb9Zav
# DATA Pm+G2+16y1efu3GVr62s7XZ9xWVtt+srLmu7XV9JWduuh0rZqzYq/aBePmgE79DXvNOh0a4Htc7Sx2q1Bj9WrS8+VoOjo7GNOaYm
# DATA IBZc3q/ngvSb1WplMSZBOfAqQdCvlIfVwCv3K+W53GgHUdBuLEWyN89EU69mNHXx51g09WY5jIJ6nqbut6p+JcjR1Of46qCpt6NW
# DATA p5fR1INKvV5rG5p62Gr3wnJGU6/5QadSvnSaOjuDi23epG88nbLYrrHombe1KQ5r+5l5ILpZilu27KY3ajR4gya2ZzITfXG3Yx1+
# DATA VnkNHwTbbFtG3dqWsRLoboW6nrUuxaWcloFZdtE1go8l9MNucvhqi37En7KnSvHzEr1qCBfYiiXYykJw6/MwC9BTW031/jVZtjK/
# DATA jpfsPlBrvbqGmWUAtRc083QX5k4U5Je3y6th63ZJrXGHL6tr7ORmv7qDqjuouoOqO6i6g6o7qLqDqjuouoOqO6i6g6o7qPpLBlXP
# DATA LEal3bCza+w7SrX3SLQ/MuGPu0Ks4i6bbeXBEePKRVSkOEy60Z6gK+iibLNFo86uichEETbIXiUI6gFfxSxPZNPSPc1G56mxQpyr
# DATA 39AoNSAdEYMLYgphtr2mBB4PFWwk+6UuL0imXYTMhYkvqObcNkopDdXRTrlQr+3COMJBlZ07P/1I/ffq3l/9Bf6dcDAf39kvULla
# DATA nHYuW28RTg9Vgb3PDsJRPBiEr1YK48GMpv3pq9UCJONeDT7/KUeFp7EmLh9rPP3j2f5+lMq4yAJk3qP7779qsPGdKB7s4A2357Pn
# DATA ByW/yTT5t+M3BFr/Bsv/ZDq8c6FIACKAQ5N8BKH58eNYoPJ+qaKDROesWCIYFUTwApp6InTIL1R1Bpp4U8jzTclc1jVIlIQg2aKA
# DATA 9JwJmYYsXX19nTnFGRz3Vliyn5mJBiTS5uRp6emsku/excgCx9WcRg7EPlQCoORiS95wjGUg+MtCXqDD6dQ5nbptdOrmxFycYp1T
# DATA rFui+bOaZXFTlOy88QTtlDW08nEyUnb385Ju+zNI40KYaZV2mwJbjMCbjTuxChrzO1Zj1WJVTKOdl6TLo7UW5OjMff3KvYcYmqhr
# DATA 0REXb7iWm/qJjNtKMS0jX8EGTphQDwwgUDdYximyiv6UBeoluBRavp6M+XqqexdisdCaUmpzQGx51pOM84SyFcU5gjY+JSWGca05
# DATA hHzkL+lxdKJngKiJrBd6KvMwjVSrlPo43T9UdhHL7WVKt2po1Ol/bAwpTxtSUKwD3keUimk+LNQTlUMx61iUvJ9g5Fx4pNOfQbdY
# DATA 648pc6Xk8aQhN9AKHlgAqOKpLeSowplFQcYlFPqk50Yfy5iVGBFmUDG9ypwlSNflyH3VxUuOqF6dG4vJjWkyVmwDrivJhNXkoH6W
# DATA zsYYobHlGHrOVNc6Udfq/6fhU4ErwCpkewaTr/GRKlQ9uISH4VFmUckAJLGHr9p7ErEjU8eNwa6hZYoxiNgecrhuxdN1yeb3422f
# DATA JJRpbQyGIdc5mjfohL8HD4pn2fZaFZBpUHm9QKGhsmgXRQkLW2MuOZaSC7vUhceGbKME5XQCRIZOw5/0BCMTlNOsGwZ0hlkrM6Ya
# DATA U+20KaeygfqcQXLEXt95yJoog734AmfZqOMMVGegbmOgOnP05TFHV5qZN1xY2V7gX0SYDXJ2qrQY+nva5wEJtoqyULNHWK9HobBu
# DATA qvzy86UmehrQwdrKIbg53iJz7zXqoOdbqj6Oltvk1SzPbfJSR83CAX9b1l4Wj4lJ6+8kcEvJG49GHR0dpb5070cLp8zYg082zwoh
# DATA b+tZ/sLpmoOA6Y00Wiv7DWUz9rXyNOePNsbYYFsu3qysMi0PzLyO2diyJQ2DkwZ72KN6umAwX3kDM2+OWg6+OXzFfF14Yxaj5i/q
# DATA bUulWCB2nUr4GKkXFygik4hMl7BNVrcCfMy1d5x+laagCcD96r3HQwF+U24aGjI3N9byDRUR+SA/a2EZcFDfx1EyHlAL/ZDXPZAX
# DATA 2fyD1cwUcVFkknM64XnDcRqi4mrQm7EW55HSHGVVejq6avJnjH3MHnR5KmaazDCwE0JmnIwlwSxFdVWqtNdE7OGEjMjOdH3EHvB6
# DATA g5fC4j/S0VMXZSbNFrgXoipxHiEnDyesmp0cjmjKRj/FQ8ih68q6NDYPZLK3GJuXUKTYcZOdFX9WK36+yjk/s/Mzn9uAXzlduDw/
# DATA s+GJz/M4DFbtRmK+roK/rFd+6Yc3n41l3w6vgpMpEyWzVPtaT+EZZ8GYfs+6ZAC+zdMAzP7GQGNj9H/I3SAilgcY6xsyxrKZJsxz
# DATA hdUqO35TjvvVDGK1Di/TPP64+l6UOptt7LdfwyheTBmvpZvU4RsjJpRhvvN2/MapiGkrmHwe6IsmnrXTiiXYgjPNq/4K+kdRlQvY
# DATA E0LtlTJhfaTN4xZ2Wl/JeNOnRbe6aWx5I0fWgQ2pY6C+Yy6O2J1jo8an3TxnXL6b2N33UrKY9DKNHdUNmNRvalQydxCTiNcstGf6
# DATA +QVUm7UC6YAH4WxE8yEsCKTTPKPapL8LOA2bXbxGYFGG0LNPQGYGQlp6mZJ3H5cPYrJ37EUytoSiZx21muHJeoQ66tBT1Exs8AgF
# DATA YHOUYsMazzp4xiZGFK9VKENpEsaK3gSWdDiWnnquPDMHiuods00kuYy13CMGybPIRc6KXfJoDse0hMPEK2zzICZmWnWTSPBRaubn
# DATA gRN1iEpGmcHI0M5U4X3MKHQ6J/tFmzVZwOxZGnfg5YkTC5l9/N9Ofn38h5N/BNX6+E8nvzn+9vjLk996YGfTD/96/PXJbxfp2f90
# DATA /N3xn+m+vz/+9uS3dPfxH+jhf6N7f3nym4JHn76jJ39//N3Jr0DRRtBC0v4l/f318dfM0f6CHvkXugUk7T96dBd43b+hYL+mYL/E
# DATA 08e/o2j9kZ+kIH5Hf38LLPfJF46uffMnhNSJJcOoCLKcILI0d4r7qg41U4DwBrwMzKvlD9UIEWqbtiBIMHZOkRk3HkSKF6ZoV9T7
# DATA TTTUntlgmdG6lqL9CA9RHxQ5dHZuvpd1D1cNz7ZK5PKI2apWpdZMjy9wxUzn725HYdZdv0FfuDK2IxrrLxKVTeEyuzrWI5naWrEw
# DATA qXtJWdkbFNqFk7If9BPo1IeAmNOYOtL2K2Uwu50UUZJ7Eyq3hT3g4vMli4U6qYNocBdx7fM2KbLvUttLFabSG+rNKdvUv9UWTNaa
# DATA rot9fWrkHfbaDevnHNY13nq70fzl8Nxe4Uh+kQP5RuP4VsP4lYziUhNN0rPdvtfaVC4DUG3SKNtDVyWPO2/l8eFyLshOSkrDPktl
# DATA hNO+pKGHjZB9WbKV1WeanodCpp30j6b9YVZg1l7IUOeGQhZjKN6ESP1B4pnoCnhXM5c5NqPEk1azHM5b8u7zjyzQnQqZmBWdZQlL
# DATA 9aoIKJ0mY7K2+oqCOw3byDA5YCfWQ5YqA8im/OrEqehT6CztwBnh+NKOL+340pfIl95oSNlovrKh4Xs1tvtZTPcLsNwdSNqBpB1I
# DATA 2oGkHUjagaQdSNqBpB1I2oGkHUjagaQdSNqBpB1I2oGkHUjagaQdSNqBpB1I2oGkHUjagaQdSNqBpB1I2oGkbwxIulaphkFwRpB0
# DATA r9or94LnCCRtVpw3okfb+QEXaxD06+XKQbVafoe+/3w+H6OgtQRv1fT8Zq0f1OoHTeCtmvnHOn630fXnHxv6tcCr0KPVctFveJUq
# DATA ffCqzWKt5lXp//Rbo9j0alUP8Cy/WG3ytQpuD7xqy6v6uBuXy17LqzWLFd9+K++EzLOtqt0grJeXsa2W1I0A8Wkc+JV5QFu73vbb
# DATA nWWh1BZgfDYlrZpHBku4FsCrnlXfap5kHoVBo70Qw0qlfv4YVvxqFsOgesExbLUuIIbNehbDRv1iY1htVM4fwyo3iUsq5Ro1knPH
# DATA sFatXF4pB37z/DEMysHllXLQ8i8gho3mBZfyNiA9GYQ0SE/GMwuk16oFfrWVB+nNY/P4SjgP0ut1W1GQgfTqYRA1mgak12m0uzRH
# DATA NyC9FlnH1ealg/R4+2dxnXVfqs7x6T63Hlpk0eVcQn4zP+vRmcA2Fly2lPfY9LhTrHSj/d1cyHOEvrcjGtfjsCBxn3d+V9n1LUve
# DATA DOebX79XIfNkbdM1tZI239mfW7WSjmA8vfEoZ7kbxwKOGGhfODaGFbdcAqotc0CzH84KT3nBFvF8qjblSwOFYXklGlheWb4dauEV
# DATA JcSabFZrlk8mqm4MdgmTVRx0Wquhe1kJF+wyWTOLWKxtKrlWNVLO7vWFw1MB1PqV06isoLabjzoIoIMAOgiggwA6CKCDADoIoIMA
# DATA OgiggwA6CKCDAL5kEEDUBTVR3GPrtBDi0GcBEr6TAsuwle9KfvDpsD2pLXH3f9rDj0XUlrsciIhH7KnhTX2luP20XKgUaoU69ZFx
# DATA b76HVLft7urHzd13+XWmIu6MCjH4byPd7e2pJ6xeb/fuaG0uASCnR6wsfuo9Mko+27v3TL9BejK6ouzcZ6o7o/9Ar7PnGGMcHdvZ
# DATA /SyXk3f5ELC2FTlDd+dSNdq7Rwni45cwRnnejubH5+CQhJKc/FSYPwqaeyUFwdtlcy4/Df3oljrvh44iq5V7NOqyhKycMqb6KAy8
# DATA R3LoGEkYUwfLmDuTsClbvEDu/YV6+65Y/svL5pSUTJP9/UEuJYWY2jlqkSSJA/0pvn9sikABFZM9rpXa9k870HlEcncL+7mf3qZJ
# DATA BFXshIasiDJm1DmSQuPX0NvKr/vN8qvVavnufmmf7oWx+BPccJ+N+h2cWiioAGUbOi7v6rujZ+NkBMG2cPAoHI6fJPlny/7is7dL
# DATA 5ToiRAkZURHt7CMw/UXuhpJePOKVTdzJHqgd+ZSMd5aF2KBikgJ8KJnJgomAO+7gw22fmY1Jz2tykXLi9S/fb97lurhnTWRQ0oVq
# DATA GStwAoCEGyXhuva5mpOwMr5GMOrq8FlW9++qqvG5bgM8BZ5iuxEX4f0He4fxiCZWJT5VzvXy2fQXv1AXD6P203hq/yS9xYPdaZ/G
# DATA ae/NyYRrtxxJt8ZppI+zSOrBL36B+eD9BxSh8DCMafbH2Yd+eohxckll3rIVJWOrEUn/KA3l7uc827fzRMpI4pw3LxaPr4vokSjw
# DATA QPpQTnG3Iy+iaZpum9TvmKnskq6Oz8fFA5rW5To9FJl5TIa8XSuWFKgqhSVBYo2fHjFBWc9x1r4urV6CEZ+aOVTrtGycls0yLZv8
# DATA QWsnauNEbTYVtVkpQH5ZYjdvYt2FR1eoTYwiW7ZFC99cn4DaVaiMiylAl5/gg7eD4kjvDOPRbBqdpmOtnzWdk7lgJJeVavi8JLTs
# DATA DVGa0JV1Etb6mC9Fm4/rQjH+CF0W53fCwhlUOryA1peVJi5OCkDuz2eMWU+ycsL8yGYpL1lL3vAUqMx35jNCe3CyrDC3ZknnB/05
# DATA dev17/I3f5efz2Y8WNnqXZXN31XJvYsfrG71rurm76rm3sUP1rZ6V23zd9UWpNbvBVu9K9j8XUHuXfxgfat31Td/Vz33Ln6wsdW7
# DATA Gpu/q7Gg/36vad6l9VVMG16prm5PX18AMXU9VAjSRSsRWaMN9X1PBa2EozM0lZMOTEZIzB6ATeZJ+hBSS5Nclych+AWvWvACHo4a
# DATA oGhFIxZS9bCDgIMWoPDQkMCsiNFAtdx/6qF/ZZiBJftlvO2ZqhQNU5g3aEUwDIIIU6zG7fXANpAyf/7FhBy01U2d1k+d3EzpxZwp
# DATA bQtivXZZUN7cle3zugyEpyW/ecHcTlu8dCmscyVOljUE+eShaanCRYHM+Bqs7A0QR31OxAI3lDf3sp2D2rgSr6WeL8uJHcodmkxD
# DATA RRMqScbQuq8UWsMJi1zBMUrGEJ4ms4rsK+af8tqLiLWOZRrPW7ugw4h5Ou9qKuABVVCZciNP6KmQ4gG94wA7EYUKtA82GctP0suZ
# DATA kQNdPi2Gvn0uwuxjzcg57dirlEy/HkspVy2dseSMpWXGUq6rcm7ml97NvNLIun5NdV3zqTqHLCt9BA/AiO7jzUiZxvp4gqYJGeC5
# DATA RrY/o/kxu5onkdLAXpD3puZiFMAtZfBETfG5Ds05lnNWw6KIurmPxlXdjHlEotI1+soYNpNezwsPkrjLq5+jJE7ZJT7RmtrSHWTg
# DATA 8SxhWtGt5D2mIdrrUWgiop7yOqkcJcbgO5C4pLx/EYEcGS1w6llm7ZQa/WwqhhvLyIH53dVEOMS45L2vdLa9YdyZJOM+O2AUPi4K
# DATA O+yWx/OUA9CtRve13BOfuXtCtjVGSg1eZ8rjaCpmRJpJPw8SbGSZguYrG/DGIUMNrW5PA/RK3n1kJgUdj8cKvI0g2CV318PCNq4y
# DATA ejuUu+wy93BGAn3xCLmj0e+Sbk6Vd0hv45XxNcn7IIRdI9zi/cSozuMqm1tUEjCLpYA1dp5KXSr5NBkmk0lyqPS9pfrzKrkuGq76
# DATA nmTiCPs6k1kHGjCMQRffVXaIN0ubMNwNNJ2KCgOfoiyvS89bLM/PnjEs8CwAcgZk0fEUJIK1KBaoUoRPMEhNeQjrk8lgG5bUJjFp
# DATA YFMvFdOQbu/hhDqaghkHpToAhyiYALzoacTwedQ8ysahFBKTp8my3EdVHoBET5GZjTAwY00pGafziRR76jRS0BtSz3nlCvGRHJVc
# DATA mM17hBFtHmxyG2mtXreoHccY5lZ6ldc5kfMLJaYU1mRe5lfmV57ztb68ln6RZmUa38W+hpdLpNFkLCxhFnAjuti38YLJIy5ZU1mn
# DATA 6HSsThgt5WLfyksn2Pe9umHmX3hnNjinL/7Fnf1kiEt6WzdJJqnNt/zn4+9O/hZAypN/ZO7kL5lw+cXJb4//O4iSx18ff7UIuPxn
# DATA JlgCT/mFd/wN/mGY5TfHX5/8rcfoyy9O/p7+/FoIlypgehFjLb+lwL86/rOmVzIYk277BpTLr07+gX77o0NY3vx522OZaU0SGEls
# DATA CmPRKJnt96fMyBGZaTW8DuIp1DXkFLGZiM1G2nYhUwqjXsjwVhnw2YJJZeYGDArMwpDPoK7lVz7mHRfUF8YD7xOyGNmIciTLbA6n
# DATA e4GrxlguLZjLA1pyvUyt+aOupoI8yt+MympufahqLoa3i6RZkrHKQgpqDVP2mlCTGDuS5QaldeEgy/tqa9WAmsdR8TAcPM1ITWRW
# DATA g7cD/I9KFmzdTojjRjTKTiDPpvA6YRcjhIFGjaKIjHwswFO9POK5gaIg4fz8eIFkeUrNW22WLGtO10W0PCURjmfpxvjzjPEaZnnW
# DATA of2lcM1e2bB+OaP6RoP6NmP6FQzpUi+X5IAZ0K+x/VwG4XJJUj2ah9InZs+FaplUkotYFnidM0S2xx2Ms0gxJ3dZlHnjs3p4kggo
# DATA UPqmNtbNOb4hx22UQ+1tArfMOboRJZUMo/3J7m5s9fMOaY6NNWBRPkiFCuj9OM1MKBn5yXLDLu8exSyGISBownjEa0uGdglrJ5YX
# DATA KM8wCo0Xsu5baEjlW+1GNEYOYzIbDvsRxyL02DThDXa9yNEuHe3S0S4vkXa5yRCz0ZRmI5v4qs37s1j35zbuHfLSIS8d8tIhLx3y
# DATA 0iEvHfLSIS8d8tIhLx3y0iEvHfLSIS8d8tIhLx3y0iEvHfLSIS8d8tIhLx3y0iEvHfLSIS8d8tIhL28M8rJSq4VB/azIy2bUavee
# DATA I+TlkpXnbeGXtYpXq9c9yjfPr5YHfjnw/Eb5vVqj6TWag0qz4lWbc1xLure9iMMc+q2qV6GMDvxik/5uea16sRYUfb9YofCDn79f
# DATA 8ynsZjCoV4t+ueE1G55faRQDuqVWrNLrW8VKUKw25sokiBrt7iIfsErRbnzqB+ViUPYqTd8rT2vVplc+aDTfqVXzYdQ7zW6jshhG
# DATA s+YFtfKnxUq5UWxSpCq1ok95QTEKENNis3EKWdNEboGj5zfldZ14gtlSh4u/zpHwOly0vtTciYAKc/HtBs1arXYGWh7XX03Lk6Zg
# DATA 0fLa9SCq+hvQ8urdKEfLixrdoNXOaHlBrw7b2tDyqu1as5LR8pqNmu9Hl07L42pfXG8YsHd/zjdNRYWzl59bAWjbIMdOk0Qv4txU
# DATA vi76//CHWvjd09YQlhs7q+BvVixPp/DZkD15cDvIXm0RspcFswVkTzsgV+aRndMqQxXGTtU/22NUYTuNjQEziK3YRqDHbrXAVV7N
# DATA vsvytWBn1Rpz4pScMEQ7B59z8DkHn3PwOQefc/A5B59z8DkHn3PwOQefc/C5lwg+x2nDaYSitnkoja+vG9AYQSQ5xHJDS/tTz9DH
# DATA 0BsM9u7tDBb4TirFu7oje52CefaxTGt+6uHD7u1BvpJxzd8tfZLEIwrgI/oPfKi7xrz86JY+dp7FpTR9hnz96NYPF06kqwBu47Mm
# DATA RT0wOxR0qBr8pNlKTiHcHaxec7DaHah+SQ5Ub6sXfr0HrdkvmbnSFnFEg5wW5n6SdHG22GM/oTlmyyQJBLJGZ/u6z2c/D2cU+e8L
# DATA 1mpfdpD8olXbl5/LX6rfvsEx+cxPa/TDIxGoQ2lr2UlVOYzGzJOIopAmwwhCMHy0Vqoan4BX7jcmsohuYP58eXZyvAAZZLI1s8bO
# DATA c0bomcIDnPR6cEzrA82ie4jAparxK+YPn28jIr5QTeRAbphZJ9cjVnMdp1nN886gcgbVEjW6rEI5wRonWHNWO2qlvXY5Qjbcp+tm
# DATA QJaUaFewBkY/mSb7k3Dct0TFr0037QIAljQu/1DJ0Fij15aaxWIMIJALFCxWY78ezIfhmDPHGvOXKd9eiGrxhyzvLX0j1UYopKDn
# DATA uwTh4rdgq/OLRl70jPLRS0cXLh/MosXvjtLZIJyKevmRSt4hEjqmTrznUX83GFyGbPGMNZWmmjszYw3wudZwse8NRHkaEt9dT0To
# DATA 9ThHw9/Fvovpjw+jScpSTFipYr69yMIw26gYxmTAz8bUIKMLVqNuZJ3onAVNxRmCBysMEDG4L1gieo41mU3LJMi8Y5Ie0lpB3vDI
# DATA mB/S2xgcZQaAtBXVzXJQpiiPyYFdf1QTOsrUp2RAkxNH6QppqQ4Ai1pXytKlgioQi0t5jyHwHY08Bq+MOlRQWn6qp6gHlPcFo5CV
# DATA qN5ZS5pi4elIayXxjGgya7chks/lwkxiVJNkwPhiGQdE42gyg5CXpzPN6Hgp92YkLzCL3aHSTd0M9fjiTD8sg8JNQNwEZGECkrcw
# DATA 3RTETUHyU5CVE4vr1tJUvA5mWvTDMcOGQ8wwbHHsNFK6e1oKck4sklE7Wh1SoY8imcxYOo9TWwASY+XgEPykmeBC5iUepcXOqClT
# DATA 30WlcBAtUXrcVG2TUzu+9xYvbWbxbh9lsyPmLrdn8aBrtPhUZNjRuOg2VodHLQC9Rm/Laj8Dq/BJWVjKAtI/ZvBsc4VVBPrMiuGe
# DATA TRZnZfcKDd1WUvIQcPVes4UAVqn6/JpsjFAvt+4wPav91GsJ97CZ4Yc1eIyx1GzUfWxbJsqRO387TVDVYYa3+dPqOzuDeNjmiOLD
# DATA 6vuoY06wKYvufFM+ZvfekbTdm8OUa1tTVuNtUxMjyhpDM1e62AwszV6dkc4s53DSNdNT3vwgE1WVj/l8mANz8U5q0x3IzgKZ2M74
# DATA 9pr3dGiSMR9vk6lQjqzeexQzq6kbMUyIWmtVvATDJJ0OjhT8Ej/BSjRS7LxWI7yueDSVITASOUzskkz7idITDQV6rsVjGSg+MlKz
# DATA 1HJ5Wqzd20oK04NlpqxDdVDrajOwvkUGfkhz4gH77uNJh6aLWRZijkodA1BcdkenZjnwlFC38InaokM92QNeJWDbmPdWwmwfJm08
# DATA Qr1fJHWaiuJpKotmigLGZXER2WW1ki3zq7U2v0yTkwz7ESQ/qV3sRyar4E3ge/J5ZBBckpEl70MaMwseq+TFZIQdKf+TgohRdy6U
# DATA ONmtIu4wzZmnYYMxblH3IrLKdDxbZlRjbUapXkyy6R34ccScj0dWreJXU4U4pFim7IgJJwO1eqp9M3AiYBtcCK1aWeniaTZ+hvdv
# DATA /yjzF0ZYAsSefCHnAjjGfR63Q0jqMrqCb7rWNhls0SbfA4gOfRq1uyIluiiQK1Pb7MvU3IRapzLSWnmLwvQIi3uaCEePkM0v0sOc
# DATA n2KLpMB4WTPy66xgfmXzGvZeQkVMY+QgOmI3QVbHBvRLZuEo7644/Gh2S02QPXGZsYYMoR6eHVZ6EVUtioq1BXVgnMhJVB0la0Vc
# DATA UKARTuLO0nzLD8Syt84eiM0VyYZ7HyR6F5xWnmYTTO1Og1NElaSiROv8Lp3GEHtRHBAZS2wcTYHmtVFi/5eAxLzjPxx/6THWC/Sv
# DATA P5/8l+Mvj/98/PUiRuz/Of7q+Jvi8Z8AADv5FQBk/wZc2Mkv6fq/Hn9Lf/+O/v7u+PfH33knv5bQEfTXgI59efynk98cf3Pya/r3
# DATA t3gTWGT0ZgrjSwrhSw0m+/Pxl44m9hxQoEey8oN9PB2lUp9RoMdRMmZ+IwPWeWinticGYjeB8jl7GzHQWC5pJYbLd6GPzoTV+Q3U
# DATA g8QiIc/O47VUsbdhLjG7fXTkcGK2D0V1BFdNE8sXyOVixOKRtYb7pq6l+pdFlthoikOApo/FVxnposlF8sTCqSAK+mFKwyksWLJ0
# DATA k17P4cQ2LbULZ4o9CAcdrDpGsgB2lAGqwyHvtOclkAGvk3g9TCU85sKx3J9Z5QBJdziMePKLsYTXEeOfR0zf8LpxNF2CETu10q22
# DATA TnJt6foYYqemwHHE3Oh+EaO75oltPai/FIsiVzWgX/B4vvFiyFaj+RUN5lIj7TzItltdf9O5DJSYnVZxDKsdHP2EnsPiQz6hSIGJ
# DATA pS4sLBKtSfq7YLAPxqlQlThp0zB9qvaqIALxCCfHcIxPZclmKDEAjGSoPgCvS8GauhnZSaqNDOsdbRMAPpVgox1sAqxtxWQgLLEL
# DATA ZtBdiKfL7AFlDTD4CHYAVq/SpxSYiUcM5zjXJqpfA+zSxh6y2XQSS5klo040GaWOI+Y4Yo4jdskcsY1Gmg1PYGxoHF+ZkX823+MF
# DATA mPiOJuZoYo4m5mhijibmaGKOJuZoYo4m5mhijibmaGKOJuZoYo4m5mhijibmaGKOJuZoYo4m5mhijibmaGKOJuZoYo4m5mhiN4cm
# DATA 1gkqi6SrTWlivV4taj5HNDF72XlbjJgfVL1qq/FpsVou+pQ/jWrRD+qDYg1YLf9T368WA8+vVTy/XPEalWLDw124w28CA5bPum6v
# DATA 1Wr0FghjAHzVyi2vQu+oNbxaq9iiCxWvWUeQgRcA4+X5CLuF11Vb+WCDerPb7C0Bc1XLFpir0goMmMsv5+tDu9aoRUsCCGpWAFWL
# DATA 7NVcrBK1ZWSwSmPb5618qVYbXpXyoRJ4zSL95fvDSs2nPPKQuWXO4tUJsUuR7qwFQT9oNOdIZ+aBBdJZ/QycMm4ZhlPGjczilFE9
# DATA ajTCDThlYa+a45T1Kt1Gp25xylr1XiPjlHWbnVq7lnHKKs16td64dE7ZOJqeSinD+KLv2wDzZTnKquwmKzV5eQxD2u4iCcyErDFn
# DATA uZluLfi+F9CfSsBOxxyaS3JUQlAR3sypplJlHGsVM92de3ulxr5AduPN2TbieVqD8NLpKuTit2YIz92mXWAO2eWQXQ7Z5ZBdDtnl
# DATA kF0O2eWQXQ7Z5ZBdDtnlkF0vGbJLWRwWh6sbHqV774fTfqk3SGhiA7Pvo1s4jEWp/wFMmjvqGp+PwkX5StMsGKrUatj6/OjW/TFN
# DATA 8J7BRRkNjig3biPo25QrvZnIhfHxsJ6lc6XOWvEqEkhZQGrpw1yhOpwFDTIEKcduQj6kjQMq5gyW6P05ypY7drztsWN33PhFPW58
# DATA FrzWDTiGzO477e9aT9kSASsT76VHlZfwtW7K4eXn6gzfZQC38setL5i0NVcZzorYshyp2SFyldMZFgTyjCIgr1RXOLv61Xtv8QSf
# DATA deW0Dh1XHwiFjpTenByENdXnMKQn2skhTjtH+7MB5Pu07NwQcqJJD2r43dmEK2g4GWrpe3Umnt+tI3CfbOuYjF/eNqujoClhlD09
# DATA LJK2WYtzCj+Rx5tTxDLBUuuA0wY9O24LOFHZjvDiLtlks0nbCE++JEc9rTCcXeXsqjVibXblcrouTtdlW4NqDW7rcvRe/maUHKL7
# DATA F8WBdrgvGmuQ3FADm3/1cmIXQNfiFQi1A0Rfy2nD80Sfrv54BL2FSMmwGLeYt/N0f3eOBDTidaAMtKOCMN2U/p7DIVGiqUuGnsww
# DATA Znnbcgl9NvUssiVHjCPs5cx+XCFnL34IAH1swZYxtrjSYL9zanz181m/qi9kEK5meVmc7Rhju44d5TURZk8JU5rgrs50bJBRp8RV
# DATA PWqiqr/ncGFr4+mvieUcQUmtL6G1KqeLqJFzVbcoSahU916TvaYqnmqN0dbyzS5J7xIfSApo/FXM1jsSxPkoUBazyWrftvCR0qdX
# DATA iJcQzd7oA74J15PdgLlBs1ZK9CwWFRce7tDjaBfUpzPqhaBVns729yP2QAMYwSsTqoNIJsBYAKrEqtIYhTnQEQAVA03jEgYa+8ZV
# DATA u4OACpnyM/bHU9FADwYKweG+YcRCgQrGaSojeTfusXTKVPSHWNnZU1t5IxMfkaOHNBFHY4k6USZJxLLK8DQiMl44pjqHAW5TttML
# DATA YuzmRjBn7jpzd6W5u2DaOIvXWbyrTdgbonD4gNX3oFncwyATj1jGbDnfSfNlMynASTSMGdFRWKW695YwBReGGxY225/FXeAMs4GR
# DATA QqP22p0BQMjD27wJnIcmLAgcmvtoXDdMU+174qH+x8wJwHg2SWjoCKd6zGU7fEgNfAYTStkB4f4k0vjKxSFT6R9SSF0aqk1y4Kpa
# DATA GDhZGhDiMuw5ilgTzgunqNAU4bs2tV2TIaNnvD0K74gBNaBcXzEjEIm35ID3NykGp+bnjjXDCxs5BRTyLJp0Yux3zEFQJcO5YFi0
# DATA zxIqVF6ykvc2OFvcjbI3jaFdfdhcfBcDTECshLvuvWjK/SwnA6ZNOJ3zt+Hgmomsx4cbwD5Zl8b7Wo7S9Pc6kR9i1qbZO6rvh8pk
# DATA QTT3NJgIj2D9kQp6kBaYjpEaaqc2usRM+gCBoac8ggmmNlryyDLhIakNSzvqxp1QSlDhM5GVCzXdwpxFz2jMGxytS+UHfKTYmF+M
# DATA L9HpvM87PdUhkdmkAE8yK4wPdfHz9FGRcmLAT5T5OoISnxL/tBhpnKS8UmXJexxFT5kSArcs8zyQl3yrqhZasTLHl2H/qXBDoLYI
# DATA B7F2FIcpT2rD/VGSxukCmYMNsdN0vp8k1DFxfmZdELearUnR7NPWY9CFcKItN7dqDHBvsxP7EsjQ76P66n0w1FxDVF3Rf9fTlEug
# DATA RD/IOcvRZqm8hS57CaTo9+Ipz8om1G1BCFKgkIpZwz2nCExeAiz64UDeiQ6SU5s1Lp5mdS8BFH2fOiDd4tFLdY2+LhcpvEWT7gWz
# DATA k1/0+ZvFxaGnpqmNxfmvgOAcf3v85cmvjr89+cfjr7yTL4Cooa9f0eWvT367SMb5Z0bd/AtDbfJ3H/+RKTke/fTL498df3XyDyqU
# DATA /xlcHLr23cnf4gl61W/plz/TC//onfxdjrRjwXQcGuc5IAszmM1o1wojC55fID0Ksg1VuMA97rYOAeU+VBbVfsSKwU/hcBac8FSz
# DATA EhkyyoMoGIL7g/UEnPeisMdvcfib3ByT2/tV02+swrg89I0kLesWue70eB42fytGDnMjT/Um/aNpf3iRuBveZEvTnj5qfJdnBEDu
# DATA 8VZM3O6wN6eW2IXzbjDJTdqYY3I90x5r7BRR02HuXwbhZKiWprLJZ5yKK3phD7Xop7NtK3MJKi3qxTCtI9MFDu4F/M36+rfa+Mja
# DATA 0XVhb9bH3BFv3KC9xaCtwTbbjdUvhy/4asbpixymNxqlNx+kL3+MlupnEm0G5KtrC5dBqjHpEUJyOp8Qvf8i28TA9kQ/GWoYjFUm
# DATA MtOlAQ2DXdjlhDIF3RApUsVY7iSzibApsvFVJ1yOstNLkFcc/GbcGjXFz43BoXGu69HbjNsp3didDSK9JZKXsOBV9NJx1ImjtGDi
# DATA n7GLlaN1EIvrNaLONuxF06OcK1Clg3G6jIlmFHBHEpVPkAPUOECNA9RcPKDm9IFjoznHJvbr1djfZzG/z2t9OxiNg9E4GI2D0TgY
# DATA jYPROBiNg9E4GI2D0TgYjYPROBiNg9E4GI2D0TgYjYPROBiNg9E4GI2D0TgYjYPROBiNg9E4GI2D0dwcGE21FlW7Z4XR+L3guYLR
# DATA mOXmbUk01UrTq9bKfcbPVGqeX6u+Uw0q+ezo9JrlYJF/UqMEVGuNn/iV6jz/pBZ0as1l/BMupXww1VbLq9Qq/9FvVbxKpUx/Gl7L
# DATA /9QPml7T8xsVzw98elfVq7Sqn1b8etGvUhmCmFMr+nW6pUjf6KYa3eTTA7X/WGnRoxWvSiFUm5/68CLXvBrdU63n0lWLmq16eREQ
# DATA IxEqkglf9P3m0K9RvuBF9TLwPHNp7bS6rbCzLK0KPUOlGJP5odg1tXKQsWtqrbJVgWvy5WhJbe52onqndwZ2DFdkw47hNmGxY2qV
# DATA RhhUT2XHtHvdXj3HjqH4NDttix1Trbc4IGHHUCfRCiOLHRME7Wrt0tkxA2oFp8Jj4DT6PLvVUF4sjotK3aJjj517Ffq3+X3b3G6w
# DATA +ZAFeTqSxubN8GY72Vu8LBbGdVVasn5KFpaHpUqvLn9yoXnKojFAGR5FTe+fI9dIEc+lmMKEZeQF8se4RiXZTRhXtj/Ht9Z4VBAN
# DATA yjCf/qh/tYXJ1isPiCtpNRuUZT7r8nPspRmxMiAHtXFQGwe1cVAbB7VxUBsHtXFQGwe1cVAbB7VxUJuXDGqjDUIt7XNr9/V1oxnD
# DATA b3Svz6cu1GMF9IFLu1ZPpcyqVHv3Yt177bFJvHsX7fyjWw8yNS8cVrHkXEaUw0rTBdPXPLPGnHxw54bduWHr5Is7PexOD592enil
# DATA 1uSlnCp+AzUXSnNZ4OZk8bXqT1yAXjq05vDmwyh6yiccpc2eUWsuG1suTm0uigZKlbstqySUIVp9UDm6L0F2Tp83VuC2MZVqdwLt
# DATA OY/mSNHg6BI0594d4VDzVHrYVCllw17uZQLVlyA+94RdXyqNZIKo3pzqBI0dRahfdy9Bd+6RHCWGD5BMOZVkAxe4lHJl7bkPcNY6
# DATA NAJ0aHkywsFkIfMSe6Fmk+iC1eeUB8ZIx2eajDllgOxwq06IOTVLGYYuYJrrQSyJ+kwUXiTgIaE6d1ife6NSpq7ZnRzpjM5QDeHg
# DATA ENzCYcQS8rgFC1VkaAwGJe+9uGeaQwG4h8FiW1QqqiNEZeL16cdJhAWrwZE8yd3LYZhKdDRRSKnVch0UlXc0NnhzRbuaJhVYYj9Q
# DATA AVDroGhKfenDNzhRJ+Khk0mP9mhIWSUZoHNFH/enbnKEk++8zYDGE5YCoJF6XuJnbqR6FOE4oDrFLZNWuUPGndNl45/zk8cOOens
# DATA 98x+dxb7C2exb4uUvEYdIF7MNwvR6zmSb8Usf67gKBA9H3m8l3cNRPKK5YNuvJzGZfAhM5Gji4ZD2nJQZyVDWpsU9LTpEY5Vmeog
# DATA Ez8WTlHCU5W5gsSuBilFtbsRxMY3JvIwaADYQqehjfe9wWwYj5IZTRGNTTSiSp5AxGYcDQaQdscY2leK62R/jUrej9oit0+GCTZd
# DATA Q0upTyapwhwwz0a/3Y7G2zDQ+C5OjI7FB7CLKAiKHVVeqjWW2cUmH58fiXgbwlEKLfUwZQl1aSFa43kICevJuvezG9rLvfttaUEp
# DATA mZcpL0WXvPeTdKrtPxEXYvaPjvVdZJC0L7CXoHxD/TVsAwjbUzdCVZ1lQ+Zj8qKLxFg9g7PVnK1mjwzO2fryOltXMyevU8LxfV6s
# DATA 1PVZCbDx0WsLSglpPYYjHEC7TdpP5rwpsBuBAZPsRNOOw5L3MBMDxCkcUWkzaB8uQ3YahJZ+IPs02XfQizteStP9jvGstHkrWaYZ
# DATA KJqLG2pAcorF8ZE1flnrQ0xG4WSieUJ8uATvgddniZGozjgu0i7VOjcqKX9SfjLlydI/ZkBEc4VzHNiRiMORp5X7KRkMrBQsJUCa
# DATA xXOuJvL5NdkSoF5u3WE6Svup1xLuMDP3HVafMWIOBnppNIY/NFHW3PztZDdwq0oOV9+zz2YPI7P40+o722ynsUb2RKwUfecdSVWW
# DATA DzIea2+hrEDbfj4MDWtchWttRsvzGU66xgnPC/7ijlc5aOXAHEiKdwab1i9L6VyFJjPOifsmAfMxlrwcs8H2ACKO8QRCpqj3mdkK
# DATA e62oNDkLIjFaxMxMa5DSMDZMuhH78aewZ2H4aQtOUEq2MxEOSCPVGbHQkDayp97PacAt2f7VDX2pntkmx5ZGPikma7SEGQCvWO7m
# DATA RkTPWE7XeVt2q+LJKt+WJfR4dQnpaiyF9HjMPth8CVEz5o5EPO7AvkArs0/2j7hBQ0/qurL6LXagWQPB87IKIlKrCdRHMeVA6WIH
# DATA o7JSzl82dgpufsE83LRgHoaTAYvKhoOhLpjHSY9hrCMa1Vgz9RCTPBpB9/Nzs5J3/yCJMTOmvDdu/YLt+uZSGVP/gslZV80SMT08
# DATA d3nYEb+y8sj63i3L469Xl4fuxaU8/poMloWObNbpzAasJotFQHWSUDUOPVlVLD3qpXglAeexacgoee9Q6zoqUBGSGZLEA1E5HnIv
# DATA lgyHIv9MxsVQWGL0U4wcNOvF5y+oLEU3v5gebVpMj2bt9nx/9gaLWKveLBp9khxlPZgW4yp5H8Y03e3OqKPfl6UoI5+sV4UyCw9M
# DATA bcqrTjgTOt65y8KO9s3vxN7atBN7I550ecfACA4gahwjq/H0RfG6PxvG3SIWClliXJUHjzopG/aQFprCMv8w1FzqbJ3f5u2hhE1v
# DATA RyGR8aS2TUALGe6hc5fTYoLOVFp5+0+2Mdr2n7kieX/vg0RvONQa3GLyi8XNS/8MtQxpxoLs0KWsFk4vh4n2XHu8MhZa2k+iHArt
# DATA /zj+l5NfH//u5DdglQFjRp9/efzV8b8ef0t//47xaH/0GHb29fGfTn6zCEb7r4xR+/L4T/Ts7z36iwM8/rpAIR7/gb4x+oz+993x
# DATA V+YlNkmNbvrz8Vf4pDhq/woqGt4v7/3u+N9O/tFR0Z4DKLfZ5sBbXpPpocauGjI3xIuFvFrgmRFvs4pg4mkWAKChcCewjAx1AAJn
# DATA QAc6Bt1AEV2pHk+mvGcMz/VkCcs4BeDpWEtOg7I8moLY+Q6fZvv6uIu4anrafIFcHkKNRotwkOxniC/eYcgvn+dw3+nFWTf9Vjy1
# DATA 8B0Xx1CDKa3ObaCGJjKCczY4fNrppXXh/LT3BQPutcm4wI4umvf3adwx08uCNrLSBIehkJEwZJFMdHdqTyvmN4o0/gwqKVHWObHO
# DATA V4FsKlmOnETsWWTCrD4mMKQiErwGBqvpAlttfb1cbcTMtbLrAqytj74DrLnx/4LHfw1hO8Ow/1Is713NkH/hI/5GA/4W4/3lD/dS
# DATA EfNJN6P8zWo+l8FtyyecB0nOEAMdM6luHyGkgpxhnMzkVRLXqQCd0mGIhS+z9OZJv9SOUri0ogmWJjnRNFBnxxZU9Lpxz7DdKNlH
# DATA niKZbMhsmyhzjbfV4MgKGRTsl4g6TzE2KTQZ1zHhXvGpYd4JJLS5OOU9VOlUaFy8NBulUzEVkC+Z5XBXUcxAz5rOKIRhOJr18Hli
# DATA GwnK8wo/Ads0k6NiMnLINodsc8i2S0S2bTC6bDTR2cQkvkK7/ixm/Xmtegduc+A2B25z4DYHbnPgNgduc+A2B25z4DYHbnPgNgdu
# DATA c+A2B25z4DYHbnPgNgduc+A2B25z4DYHbnPgNgduc+A2B25z4LYbA27zg2qnWj4ruC3o1aPecwRuy685b0tvI1vVq9aan9aDYrXu
# DATA NatFv1oZ0D+VitcMPL9Mv1Q9v0Kf6sVKdVBveUHda5W9SuPTao2uetXAq1Xe8f3Wp8VmsdrwKn4xmMvSqNWrdNtz0DO/UatXa8ug
# DATA Z63FkquUvVo56AeNykG1/g59zb/AhJWnsFUoBZV64DX8ot8cFmsNr9b0GuWi36AvNa9W9+pN+rJxxPzqQswCH5C4xqfFKhVqEXlR
# DATA f58CQGwHVbqQo8XxTs78y6Jeo74Cc6cqcCee8Am7Z1LpKxn6zW8wSI5VDer5FmCCpQBg2HjydBlZ68nDzWa+2vd6/F33vyyHyuKv
# DATA 1SbVGwpjS2wcNyONjZMWaWHjoqBZC4I8No5uqlXqOWzcHEhOsHGtbivDxtU69SBoZNi4bqfT7mXYuFa32ipHl46NQ/s7HRtX1UaB
# DATA mAT6mRX8OCRzzr8YfN+r0Z8q/akH37eDmOPFvTukqcS0gK3AiK/3ASt20Fc75vY0KSiX784788TdU2geHBZ4lWzFipiKBuBV4882
# DATA XSoo1ay88KqTfDCe3k+RM0jMfAm7qrWLT3s580w7lUkV+uMH2uRnX1E8JQurkwPZaR829cuVBfxceTVfzuR+wc6BNabIKQlkK8Fx
# DATA 5BxHznHkHEfOceQcR85x5BxHznHkHEfOceQcR+4l48gpiyPfAcQjCn8P9t5Ht6TNUcJvy3cownA2sIn50a0n4QQqtPyIJzejed3m
# DATA C1Qt3sJmuh1/9zblRmdY+oj+G923Tom/+eP8MTx++P1w2i/xDH2Hw/mBXwoQQna8b8mh8Uz5FlJcptvXqLns2Io7RO0OUW9yiNo+
# DATA 2uTOUruz1Gv0kq/3jLUcDS7os75LTlo/MucCpY4U8spq5lCvHFhVgix8lhh29KHSYZaTvBGr7GeHJ8fhESbTcngSWisj6+TkxhrI
# DATA b4nqcVsYUV0QqPDq0HTo6Aic7vEmusedMJ2FSjYNn1bfiS6Vsha3figfV99LHWw3STijfyQfnwcF5CwvthRBfLBaBFHnqoggklE2
# DATA OepChygcHYRppoCIk5PUvKAg3knYbTIbj3HuGRsNcBjNm4gsZAo8hxxmZy8YNbWo5FGrjnF0eE5Hh8fD7uSo4EVhesQN5fy6h3Np
# DATA uDKJSqv+XZxiqKnJSqcatsNkBjMyK5vOLO1TzY1YJBdn0OUIdShy1WzmZEYErErYJYJhQEH1wb1DF5EpUys9Bz4ePkP9gL+0rZkn
# DATA 51KnzhLwHBTMhxsXzCOq6kW4VY6gAW4ph/LB5gKVyDji1sPNRjcQBsmg4Kg/QsPRuqE4RwjFKiiGR2O2DZHhlpqGCA5gbUvGt3jQ
# DATA T2YsPXp+fddcUq6slM7cub23aef2foydM9DwmE0sZWSaoNCcD7sCp8lYN51ePBlCnHQ29lTBJBOWYONfRb3kkBI1SdrS3U0ifGXd
# DATA sNmoT0YV1A1sGY/zFEku5ldWItYguWWRPFldJGa4lTJ5MgnjgeilhGTWmEKh71MYJ7DfEsnhLk17YOShahoa5iRUzUFpVgMmrJVm
# DATA MiWJTOxNRFgGR6L2du6CyUf/5reVx5u2lQ9lTkoT1HhMVdgUDGo3LGeaussWIRjWPIzzdBSqHuOUx3tM88GjxcZchcxKRTNciYRP
# DATA WdQapQvP6bmLYi7GL6/W8YsgJ6Ifd94t593axLtlVzHn3XLerY29WCudYJfj3WLhLQPAC739JBFRPO3burH6tet8XzjS4NkesAWn
# DATA ltBNsWFE7UPW13LeJrU8w2imEfbf80RVLZTudIa7yu2lG6ZMSlGKEqp53nRl2RXj+qnw7toJem70YsOYDaQKb6sehrzlVW/kjca8
# DATA 9brkr3aQ8QoSanmiynVsVMvyfjJ1o4mZfnDBNeUrQi/snu6rnu91hqv9WH4pYAcCBRZHE7q7FOTuX/BlKQvLOApl0w0F8aaWL5zr
# DATA ZS0zCeVHUeDDRTpVsvvKNl2yS9LEYzHPxjQeTmVD+h0J4pwGkBgpGIys9marWT6ZiPtViLHoBxZUoges1zjSXtqCzBjYhmOvSLgf
# DATA xrLrClviBSNFs4eSZyB3WT0teVxoBR78LCALi1dmQUKvMtXWMV4Ha2ocjwRjhTDJIjYShFhQZAU1HBqDpGP7SJqnCPOFUKC0VxHT
# DATA 2T74tbxTIFvDVNPWkZagZL3KTHZyxhbqkWe2C+g9cWO2YTReFln9whue2VDjTE9nem5iejpb88W1NVdahzdQrZpPdJjTBYtm2MAy
# DATA Q9+G2cmxAoV8EskyYaqt0Owhll3izvfmqVvffMlX/lvO6dx7jXrQ+YaljwUiXHOEqykn/Kwzi3IhHPC3eRHu+eN60kw7CSYL8q6j
# DATA UUfMb6N/de9HC6f9eAcfFeKCuLn1FH/htGwgLJ4dW9H22Bwc/DA84ukL9JyNYfaAl+xkcjQyi4LwJ+5TSOMjWV6UuRNohOPwgOcu
# DATA Je8RL2dNtQWl7lH2GWolXMbijGODZ36tK8R6OFlpmtaxUSWYr0xvPhsPEGoaP8PWdVmGlOp95XCPKzeeMkwZVaiDaLA/o+7ChpX9
# DATA 88mvT37FWDIQxL7mz38CuoyxYb8HUQy/nPx6kVL2v5off3n8zfHXQJH9G1/4/cmvj/+ESwXv+A/HXzKK7Ff4jhv4dSd/T38AIvsd
# DATA vQ4gs6/p5y8ZZfYNBfAtfjv5goL5BrCyky88CuNLuvD3uAg0mmOXPRfWIdLGUy/4Q1iuXNfeV0EkDSdPscoXjqIC3B40K53w3HEc
# DATA yvQHgwzNUHFUmteQoJfhzUYcGGuTz+IBs1GpRYe8m5MmluFUIKkRtupTZ7aWWiYw6UgGSgcts21Fq8O4anTZXKlcHrmsG8s5zNTc
# DATA +UN1hSvqAr0M4565kyqd1MTJBcPLeJ4fp7wBAc2Bd4bpqDqC2WalduEUM93Z9GJ+LhyIUynt9KPuTLaJDIQdD8kPBjlzL+ax2qvn
# DATA B8VhPIKtHQ6ocmMfyV3t6WV0hlhhk4gCFpBCPEIXLGagsoykTQ4MvnnTqrnaxMk3tevCl62NvKOXOQvgwiwAzS3bfuB/KRxEVzno
# DATA X/SYv9GQv+WIf+kDvtTHXOJtetmNaD6XwS3LpdiLZI6eikeKKdxe0svv2+NsmPYplvu8boJGF2OfprGMGHE0DMeccHkt+ig5N0C1
# DATA E9QlLLVoZJLs1+QRV+q9Z8TZ0g2xZZxzqlJ4lB0zvE4GfABBxF12qA0DKoIUsfS6OPCDlz8dJYdyOqKrNpcCGzWOuKj7yWwC9hcz
# DATA qOJ2PEBWwbpj0AqNR4ybgrEgGgiM5zJnCBTIaZQsh085jpnjmDmO2SVyzDYcaTaa8mxgH1+diX8WC/+cBr4DmTmQmQOZOZCZA5k5
# DATA kJkDmTmQmQOZOZCZA5k5kJkDmTmQmQOZOZCZA5k5kJkDmTmQmQOZOZCZA5k5kJkDmTmQmQOZOZDZjQGZVZq1oFE5K8is1wt75ecI
# DATA ZJZbcd6WY1anPCnX+vV686Daqr1Tn0eQVaJ6p7eYk2WfsrLWD5oN/lwFZEx9rlHG8udm0/Mph6u18tBvlov0r/rs689zUC/K+W6v
# DATA sgzqVWkuRKESUBTKlU/9RtnzfSDYvIpfnvpwGzdPw4c1grDRWfqmoL6AQ/MbAbhkXrVSbNU8v14DBM0PKOP8KpPfaq1TXtep1tvL
# DATA aWUWRK2I6UAIgX6p0V5rCciM4pKBzChSBmQmOLasBdSqvUZl4/ytL3lVpdzIXlX1/Ut8VVWIbPKqSr1xia8KKnaqmuVLfFWdUXQ6
# DATA VdULzsCtoHLcpWmonPSOFlSuVqlXm908VG4eIbcUKhf5UaMbZFC5oFuPmlUDlevUO1HHgspV6b3N+qVD5WR3YVGWGfQwV+UZhKdX
# DATA p4zt0hTzz35mHgr3dkSdeRwWFulvtWX0N/g/GweHhbr4P1XIw3AzyFupsc6tqadnWaDzCyS2ea/LZ8GzqUomFw6LW6xwff1Vu0kd
# DATA WDfv9NrODvPYXYulqtVgOCur1thzC3HOT4su0Tp0jDnHmHOMOceYc4w5x5hzjDnHmHOMOceYc4w5x5h7yRhzqAvxlGb4kxBa7FTB
# DATA 7hrs3N69z8ycZJzucT2RXorPL+Pqx1bLl4a/d880+7i38xf8qGq4u58pLp1WLoIYqpz5YsTRmLtqMS7vfi6v7s5k7XnPDugHgrvD
# DATA pQyBx1w6WdKx7y36uz/wg9t+gOjo0O5JAO0ZzRdRqCZmLDfLCrSjKOqm4N3pZwDJExmC1Ggv9aJD6UDGcipPxL7oEp9gzCUHGY1T
# DATA jHvarJ/gxZJVsvi0wxO63ZIsPuzshIWDQkyFEN5WhvbB7g92Ymoa5dfr5Vf93UIZm7641WP9aW+4d29neG/Pr9XKr3906wOqknzE
# DATA kkNFBinDh/OpN0hozjq8Uy/vfr9S26UZWJf1rHYqhY9ulXE3P6afGX6fbly86W5WcyTLUQN2Uo61qjpwHu1x/HaQekYN/vsX/4SM
# DATA Te/iyu29ZYW5E7+WL8TX/eDVss5NDvXu57ulT5J4RM8yuFAirT7eXvLKXjyK074SRfUDXZg4LSsOFwEg/ngElQnBAeB5hh7uzFWY
# DATA oq4Vu3a1oMbD9chkyy5F8i4XOJVEUc8q6PnX15mM3PLQeLJwPsM4SMaQOnSslTO0uIUOWbMVdaUz8y4KXJ+HLk2foZ+x4ihhP9Zh
# DATA 6odowEVYBtOoD6I5pQinFLFeKcI6puj0IpxexNZ6ESt1Si9FR+LhbJo1AN61pTU9ZWQ3ohI3UcboKnTsxVgRGfeJWDFzyvW4lOnW
# DATA 6/tN52UuGKH3cutVtWCuhOtX6NGrAZcV6ac4Wc48JCPsvaNG3tOU9E0wJkrZlUxJv1ZeJqVftaX0G5WyraXvB6ul9C2DBtHniNPE
# DATA hGZVXK3ycvq5m618s4NYUMvnmN2rlrX9sVpXv8bxrAWn31nnMOtLwlzQ3tcHGCndfBDxnjKKhRmElkO3yi8qZzImFCYNnKZ8uWnH
# DATA x3wm5Mrp/Ww846FQJiD3rMtzBXIxr32EcZNbvP3W7OrlvFQOPno00E6om8i9Of9ThvfMymUlHUF6MoUJeH6RCO/BvydSN8pY0Za8
# DATA rZxhNGa6NKGz7P5cJ89mEIQ/crcoAV6qwqw9A8kZ1tNguAGLOWgGwSoNmrzojE0FW+R/LeeESQbm5g8YCfUKBfu29BBkQ8BO5Rs8
# DATA /+IWeQvDzUvcvOSUeUnO/nRTEzc1OX3Gca0SdxjjUcF1JJA5g0zl7i0zERHgAWs+mbZGpRemLHIFwSnWHDMiVAVRThuG4rg0Qmha
# DATA rGF+cjGHXsA2Gxv7LTxa2wATvuaHIjwXCWEWrlK0b0oMVejUTGmY0UXZk346QzT3+bdZekRj7oiZXpRA6SwKCkIk0yM90DKQnruL
# DATA 9KkOdNxPpsn+JBzzUD2OYEgred94wtJjksT8sDcNGav8fjIRZV011s3DTQWRbFl+kloxRywcGndk6NsOFQYZ2wRVxya+e6xOHQJF
# DATA Dn24+8JPE6xEP7TxovCQgzDAUmvw7a2Lfdxlq25t5OeNR0mBQQoIRDg1BGGo+E8N6LnDgnAKf6E1iTNlPWHZ5rX3VLG00WULn8Dq
# DATA tUOpv2vSdB877EcJyK3zyRIzIc+NXVBVNBWZzMKHcO+rNyNfyWzrg+CrkA2SBfwDgL2IPNaSOyzbBqOmgEo0kqSAeQfvbTJLVX6o
# DATA gGPKh/sHSdxlSWpWaQNAQbKUBqiEibFDSK2N+aQb705ZPqXnWP+N0ESUA1wmZTrOWFDPCVcnPZmFQYduOEy60rhReHzZlJWnD88l
# DATA vR586rrstIa1lGHBG8/aZKFYz7H+HDfCsAsLyJtwHZbKSmMXw4v5lR5I7DTokKWdUptcl8THQIMruNcUg4iVRBDK5IXUM8TQ9qLu
# DATA jtI6pud7s8HgSPFWVEzZjZNyRZV0D3OkQlYWlD7hsJ8odUTqILETlIp40kc7lAJDHz+PqBXD9MWzpx0tzNnSG6tBO9P5hTadt2WF
# DATA XbM6tL3nfz0s7AlGAg27ZKNK6vt6WtjNUZN+LiRVTyNIZPv+NcvrIqFieYXsi2aKzSuOL0WKKfcbq3mjUHkXGhlBUiNSMWuSge0O
# DATA jca6E7v3AWuXCFeMpiqsTyyTJnof/Y573oozyxm9BySzR7DLhUZG9Sa7V2YmsGlld3oCCy+GFNmRuulOMljVPMVehp2L6stTi3CZ
# DATA g3EtJgSuWENyXtAfhwXGMsTjCWp0GplmJgrOoZmuyjYbMuyHuIvs3Jy3lWxuiBbbWuhsafMUUnJqxqLk2sBdWGdbsPVeNCsvw5od
# DATA Rm0lfm1Tzf6X46+O/6V48rfH3zFl7Ovjb49/z3Qx+nTyn0++OP7SJoyd/BpXFgFn/ycuH/+OHv6KEWVfefTlS7r4NV3+FmSy4995
# DATA fM8fmHH2D3LfyW8VyOxLkNToBb+mf3+rQGYcny8Rp5O/AwONeWe/P/6OfqD7/+jYZs+LLSuNHA1Pi6/zkpUhb2IdiOZwoi7Ok7eE
# DATA gpui1SOO1Mp/DJVFZsiL9yg5YC9POMm8ShYJEc1jLcrsnfloOJyZbdNmHcVV08yWFMzlEc3Ep5IuvFxdn79ddhCYux9FKY1AHRmw
# DATA uZAuGG0m7iXR84drRRb+mFrgwGYbFd6Fc83ue5beeTYzMDWAF40hpDMbMIWjfYS/cZpCuedAPZEIip3z4OGP6X7RNC9oToXe72Ig
# DATA Jmz/HABe7NHFwQLPbMOaudrGWWx210U32zApjnPmrIGzWgMaa3Y2I+ClcGpdoQFwGeP/RsP/dqP/FQ7+Uj8XcsJCnV1LC7oMstlC
# DATA IpluRlmVLkYLjDNZVvaoeqKmviqgp4L3zpMnDx8X1MFStTLMJcN7RidkP/DKDicDIzScEhlNaaLKUnsedJ7qMXdTvJmpCh7lNZTB
# DATA 8gYAUhZ3gDnLjIA84Gw8ibrwjeSNAtsYKHAzRWfhwcAYdZR5wFYBOFRiHgpyiuOf0msyuhk7VdKjlI9Sqnvajm/m+GaOb3apfLPN
# DATA xpqNJj5bGchXa/GfxeC/MHvfYc8c9sxhzxz2zGHPHPbMYc8c9sxhzxz2zGHPHPbMYc8c9sxhzxz2zGHPHPbMYc8c9sxhzxz2zGHP
# DATA HPbMYc8c9sxhzxz27OZgz1q1Vr1+VuxZtdfotZ8j7NnC+vNG6DPOXJV5TAkT2latkjss5tcr+VyvCstJsr2Zy7huMwqi3hy+qdoM
# DATA AkF1zeObapLFVjzk3RIPYV9l8ajOH1qrZNGozWPrlvHC6hYvzG81DYMqR0j7q1q36TeqizWnWaOq0+xLnbOSF9bbrU64lJ+2LnkV
# DATA IaVdUvIqFs1r4+TRQxeWvKowvi4peVX19FbJo4fOlbxqpXIjGkm12ry8RlKt++doJNVm+dyNxE7ehTeSXPK2biRI3nkbiZ28C28k
# DATA ueRt3UiQvPM2ksBv3ohGElRrl9dIKBbnaCRBo37uRmIn78IbSS55WzcSJO+8jcRO3oU3klzytm4kSN7ZGokNbC03vVoQHNTq/Wqr
# DATA dlCs1YdFv1X3avWD6mkA1dWN4Cw0TLZ0DQ2TjWaLhllt1yvN4Cw0zHIU9nyLhlmtR82aoWG2O51ut2PRMP1Afr5cGqbazCuzO8vZ
# DATA o5bdDB+TJ+xkottOtRavsS/ZNpELFfPXxXvmtyosLpk1ecms1MRWGVk0y4WqFszXhlzn1bP8Y3oWuHyzYXY3zSb3J+Ewt0Z3WnLV
# DATA M0uW5xdv0Cv1C3m+eHfmRVy1Q1Je5EsRiStgIRAsNSyiPlW1yy8XtFoteGC2g3eyx2hJqthtuOB7XtwutJL76WidjtbpaJ2O1ulo
# DATA nY7W6WidjtbpaJ2O1ulonY7W6WidF0DrXERz7sdtBVDE6hxMTwXH1AwqunLHL9eaQaN+NzdnUY/x4WE8phGHZJjPxrhy28eTldpd
# DATA xcZ8Ux1jh37AaNofHBnOFSMSKSZUr97C/v6dCmMR347fEKTiezhnLqeUx4NZ6kGw2VMv4mdVlFY9f9+rBN83b8uEdmReSnlwEDGq
# DATA c4fi8AOs8e8uC8lmGVrnTJ0gjBOEyQnCLB46duowTh3m7OowK5WUL1M1RnfWkIOQ9oLiYiUHbLThnTeWhMzN0TG7CqChDJUM+pCB
# DATA jFU4+OopIEH9ZK6bT3PINrgRloIEfYsjyDeV9Z0GJ7iaJmiGc7AE1WeEzYIlYwyKOgnezt/Eb5wGRLSCM0mxr5nUBKenpbJFMsTa
# DATA QA8Ar6iYBDvvnx5f/ZyJrLlgxXSzTN8wptoO4nYKoURIjmR2C3Vd4zg6rbpkgWTgyeySiXrjtJjX18R6JeTPdAF6ysTjoSrk5x76
# DATA t4z0ZyzEyPR+6JmojgnLg5tH18jrwDbgIg2HPAfg5RkWhFFzzQ5NqlgtmqEm2BtJ05uCd9inykfG4WQ/skJTudvrUV/bnk3g28Bz
# DATA NLmaRFBoiqda4Ef5q2XmkbIsNysxUZU6EgOZdTDtelbyHiRDdotR11dQYj2jrtF/ykSX1GSuK0+EE6WLlNkyGWR2SPGaTdi3qsSH
# DATA NqAGvmhKMY554iYCKyYCzuZ/KWz+bUknN0Up0t4psR558nbMI6aoJfJ6NETiRqzaQ21rGK1ln1yfvOTzpa52mrr03B6PywCfLApo
# DATA XjT8ZJkO6VIASq7s9JYYqcjLAH9vwZ7XJsLSO1jVc+0db4hpbQyNLeW+FfmPcZUxCw4CJCIan+FUylyZm5vgMB9n026NV3znyfvv
# DATA FbwHjx8X1Dgs7YWHBaXlDoilzItEaHEMldBQK6myUiOVgpH9jNNs3qDBdtzA4ymG7TVExcfSGciGt/WwyPtWJFQl1im6DyXQkZJH
# DATA 5dhxgihh3Qg0v2jUgSLoKKL4KT3WAtVeqq59vcwm8qx5Vda1aM58B3JK1LXgrFjTOtoKpsgGtzpgGIk/Q2CkMPtF+54N6MmRksRU
# DATA sSx5DzWnBjHn1THdkYVeL4wHs8k6muUjCQYLV6t4li+RBW73184Gdzb4UhtcVRLniXee+Jx1t9J4vzn67VynMVJnOOfQE0+h8cCL
# DATA ryZOsXEv4UEyLz6uXejz9LPZGDjBkvcT7BE/MogWuqM760BEZoix2EgbG387E43Z3tlYyD3TLZDmia/3XtOG32Mc8+aGDf2KVAGw
# DATA Zcah+oLX7hgrcSq993SCjyLMjVd1xFlP9sYkoTGYGnZ/6Q0/ljG9B2rzils+hMmGVIoWN4tN49Y7eOcd/X4ZjOajoQxVZcAZi4ff
# DATA 1L33Q7U5kWtwwcOw0qO+P6EyY+wnVbVpl+9UY0TBk8G4oKW2wbkDpjjtS7hdFa0V8Xg/HFGd6tq2oInM/UwCf+53iYJtuhn7i0p0
# DATA EkG8mxcPtOV1ekR+Ek+mMyiqs5S4FQdVwGzmcW1lSXnuUybJwETmR2NWVDE3UCWPpqySPubBkzJoMNBVPbXic0cV1B1V6VZw6ddj
# DATA vx9rOy/LezH5wu6QBn09y8nYPlpJXJHa034yG3S5XYo5O4Llh43nmFqJuroUcMlj+5Is4EFyNOQgyD4HzzqEOLwlQw8W/SdJmwdO
# DATA JTE/GzELUYW0Dgg+Sg6VXrk2ncNpX0f/wwnL2VO991jcRJzdvN6i/cbsdCZrnIIJtbcZvRR1dnwPfmBGambjAgkFyKK+nSdGINWP
# DATA 4GCn4Twa6Xu7ivWYrQ2uS8z74opW6QlFPB9+dePeV551REyvZ2RchX40GKv+TBY8rb6IZfBpoExyUIVxFD5FCUuPibqHNctuNMQL
# DATA 7BmWAitQKDIfZCw8WoE9NVN2jA0+N+ufqJ/xcEOG+Itl23/++ceffzS69cr3XvT/KOujwc/QYcSjGaCq46MLfwfWLuu12vfUuvHc
# DATA v345CCrfK2f/fa/s+41y/Xte+SoyYIY2R6//3sv531/+5V8+mgkhokMdSNzlcQaV4lbKe5GLjP3IKoj34L13qdfgZU5q38mgy0v4
# DATA 9ECJwnpFpFLItt3nwzb6+ydkH+rPSfoKj17o9Adx21OXH9JXfcvEPJjO2so/o6/gSBaGA/19RqbLK698+Oj+w4dvPsIG6lu3br3C
# DATA Z2xeURsse7Kvmp1NOzSZ7Eav9tJbu7ybESdDboHBd4d6xTug+t7pDGKawdy6+4pste6lJeQD3HyPj0adHTxU8G7RfL15y9qBeoud
# DATA QkWEXsxy69burvYvlaJn8XTH3737yvy+z3zU+BzZz9RD9AbqHQ9H/OYsoKiD3Cp4P1WRWf7ujwuveJ732VROkbzq83aHwjB89sas
# DATA h72Pfr3arBWekpX5ON4fhYNXbz1+9+2/efe9924V0mk3Tl796S26TsPDrcKtcTzGP+r7x5/vquxRG1OjyYSGnl/8Qm9UTTlA+wIv
# DATA lsvG19VZInuI93KntfTzXYwF00Qdq1D5r6PBD77OBXXEL8HBKLz+L+TwUClOH4e96F2yi/ZxSAG3l5BfD7CSvYs75655r3nlZZfv
# DATA 8WmbpWnQV1RcD2HI7Kj4zr+R7s9Obc0H5X3+CirxK6/QFBpuyp8x3WgnHqVjGoV/JoXOk//dV1HEyAJeQccl2AD8ocTWRIop1M6t
# DATA 4q1d/DCIRjvyICUk8Cu4hicnUQn7CXgb8c7k1k/vF//HsPjzcrH1s9KdV/9D8ePbt/IvxH+TEFO5nyBhb6L4d269OzrAaR+rJ+Fn
# DATA bu3yM2og3uOWnkvMrk6E3MKVZYdq/vRnOKlLMa15P/CwoVf9sz4OHK4XPeuQrZvKRFLFAPbmpIveAP1RiXc/7Kh3our8DPurd3Z3
# DATA c3maUkyn4aiDqsiPFzycHjDZqa7uUrXz/I1yR011FcY0mqjY6et7Op4/LX8sP+gbsedbbuJDibfe7VKx3FKPR6ODeJKMhmpvuH0f
# DATA Ted68T7d+9nnu3LlzdGBHAmykzpfCcJij2rAx5/Va5/TzSYWu7rSWFljvXwue6xfdlXjOU8m4TS0HHDhr5isS6cRj+wcyF6xWIx8
# DATA fwFHbzmSt8jOw9MSDF+YzF94Vi7PXdq7pfasyLXsfcuT9eNROhtjuKLZhRVNlSj8x6c9f0Ypk56Cdwzu0GsKnr87n5jlrfVnH1vN
# DATA 9uMf0JM4tXpazHSG29WHnrNixlleouExGnXVAVTTXmfDHRQybinRZIO6Nz7nh7LHOgRlDz+Nkq8E9Q2a75tWNJY14b/C2hIcG95Q
# DATA cbx+mHSe4nQN/qHKRw9Ojnj6VJD5cofrI04yoODQKQtMj0z/kgoSO7Co71W0PNgymNMyvU8tEt0V+hlcUnrmDx80S4Ziupj2Q+y/
# DATA kuZqer89iuwo4oviyFKmS+lJBNslnBz9kIUFk8kRC9vFz/Zu0YtHYWeGA+VmJEfnTVPVrr45y0AqtZ8pK4Z7VXPLrnfHu2XXNPOI
# DATA 9pkn6E6StARC2I4Op4ArP/rZh49+9MF7/8n7hXx78OjN+0/0lzf/hwfvFbxyAqSHCZNTRz/3uhxa9grqng4l8tTconCYr41yTQ2U
# DATA aIelT6jgdlSVuc1NM3vJ1E44Z7Tiqe1ZVmKJCmznp7nb8N+tLtcSdJfyFD4Vxb2LjybXS1mu7+GwF6zLEv6q0YDUj54VFoMuFlWV
# DATA 4NB1f/Uqnjbf+G3GnJaX0zS72J0k4737sLiWhZvqJRqyT/dGCb3nsIiZbwyQTPr/s/fuy21dZ75g/82n2HZ8egMSLrxJlqHAblpi
# DATA YrZliUNSdtIUgwKJTRIxCCDYgCQ2zS5fOp2cSSqZdKWmprqqu0/qzAPIihUrju28gvQK8yTz3dZ9bQBU4nTPnM45bRF7r73u61vf
# DATA 9fdxLbByVVy5lCiaXshytELsJWwR/FLxvKoWdWrwN7Ip6sLH1/hDGGy32r0KKgvGk1HWYhfK5s5oIoHX6k/mPpsrixW2m9LzsruQ
# DATA 1omRRVVMFOqphiW3+HzXlarTo4CFJ3Q+MkmcWNIlndjYppLMXwhH7+9Ha/sRU8aT3h6P2wfHdl/3wlWL/W/eOV+aOukSmecy2PPP
# DATA 973O2VLlCnMGxEMj39kfl+SX8MmNC8ytJWRyp4LpJTgA04h+e4guHz2PPEC39cSG3ZiyRKMTXh+4xg4yd3kSnqam9fXN9Xdv3711
# DATA a+bKwZcgJcW+NOt1RS3XdxDAoSwSAN5EJdnGJBQh5VYSdm1tdERa/U16I0vHxTCWr9WW9yADVIXphjEp3wtrYxR9Qyx89AsohryY
# DATA fEj/4Ke5dMIh2BS3UTLCDJarSX8qCf8iAUO42YeYhjNZp38QiFVX9C258es330xI7MwpNaiQWlthXUvu4KXdTih1T4LeS33UUh4k
# DATA cD+1h8DUeIzINin311EKS28P0I/b7MgDrUPfp+eH3dFJ1klxjWCjtVrIDrSAf2smaauFK9ZqpdxpXr7/pKrEEUaxn2TfhNpvPv3f
# DATA yuKV1au+/m9xcWn1v/R/f4n/feul+iQf1fe7/TqwDsnwdHw86K8svPzyywTcwflq0fjChjG0MaDFF80Vg2Gmkt4qB64txUYlJG31
# DATA ekAWpmgF0UxxdVX9Qp8m9fdxO0fdoPrZRXywkaUEfHF9IlsQ9c/jybjb079IhtC/8l6xFhLmQysk2yNbH+nrJ8fHI06Gpx/AeXOU
# DATA l9T7yagHnWciqoYAz0gOBBpDdpSEBfkJTzvfnuYilRsC5nvNpnXIXYP4k+yf0hLphSGmHS0qo+yHmZgCcW5YAM1p3VS7d4dHo3Yn
# DATA exeBD1TDYV/0FQXTxDcXOpSVQEzKjeaIKW1kIKqYfEowPrik6ju+/C3FDQk8VMJS3pAQig6iKTlUpWVVHwsZQ1KbigYAHX6aLMlw
# DATA G2MMjBkrWYqqVpIuv6p181Z+eoL+MiWLr6Rhps/+9dmT5Nnnzx49++Ozp88/ev6zZ4/h7yfPvkye/yP88ftnf0ie/+TZk+cfwrPP
# DATA k+cfPXv67Eso8vWzP0BxfPHRsy+ef/L8F/CKvv4D/mwkKEcgZ889kOtRusNxj7UTZOpL/CMXHpDk2dbA5vzIdNpU+pLDIp1IBqwH
# DATA z3NncjLM1busj3bOVjs/6HaZP0GXM7xrm8tKWGOdTKdCwjGhO4nAe/I+ko+hlnJrRswF1gJ633RGFOEfPBETGwHRErvlLjia5h+g
# DATA BNkk6bFI9MSaDo5hB5RECMVu9gelMm+LcrGcirMYfX3YmyASTdAMuin7rZhSAzQvUCIyBVrF62zrfKAMTehLwFyAhOaORIv8rcOO
# DATA JdE78yli/dZNW6y/ubG1fmPnztb33S4HYrYzDrs197soDy7fUpr4yLfBNzxYPHk12sA5TUo5WLtJn84gvZQDzrZlUVBptThqpwSR
# DATA DVVQKwUK79IbDaM823N+VffOFitXl86t9+U37tXKl+XB3tly5eoKykF20xZZ+J/PvoDj/zs45B8jgfgMTvyXQAK+Sp59SpTg2R+B
# DATA JHwNL7+GgkgNHlXgGTz5EJ49Sp49xRKfwN9PtRqbSCErCnsIh1JSkwAXlfaIbOH1oU4vqsysqRSRztNdSsW7KXqM5o16HWmPzKuu
# DATA AI96vT3s1qGtdC8+z4tXFoNp+D+efYakD6jcIyR+QBB5eDBSmBMimTD+p/gOCeJPaTK+xPmCn8++evYVkMQnWtcNYirpgR1taSV1
# DATA 9NlLybebooOm4mX8vTxrfbA3T3F1nmLD2P5j7OajebtvSDzfBc9/+fxjJOt68URHYGmwSfvCGmzqqK3fGxNGD/0bCOcwTn4hm8Cx
# DATA +Og19E6PU+XutcaeXZ2arVMW4G1dbWwpX3ghf2+J9grrxz+Suz+o710ul+Aw1s3Zq7X+oQpPL5Xrb6Si7A3U41whuvH1EdTpiJTJ
# DATA MLtnaQ0F+1otPWcPYPOKPtld3lM7CWatPGPo/ngbztHmzUORH1WzdxL6Dg/z8189+7JiKIA67XTyH0HhR1gRFAPK8Owx0gChD1C5
# DATA mus/PP857LCvcXvizoXfv7RmlYEMYyeZx7q0hydZjdueQvyy25eNOn0SZpwFmpA/wNGCJU9oUJ8LswM9fv5z4HLsHosiSgwNiGxo
# DATA Uzt+GyNzPKyLUboLHX29rNOHK0NBqssqwBmUmErjL7JnQRE8jLQxZQXwK01gcS/DtsTnZP6AYvRvsxlS6EP1Ugrn4aX0Gx7G808i
# DATA q/bV809gTmgb47X0Ge2tn/O5jd9fdDtdd97BNoYJe8ITiVUHW/b5zxMugQ/1TpDlpm7HVhuk1NJ48H7Wd9e32IAN5OJebfpvoAp2
# DATA lT5Lzz3/BCk7jGxtc6NqDuMcG0JGVErXNjdbm3e2dpori0uL9/pb6+/cXntv7d311uba7fVbrbtbt5qSxoa44wft+1ljBXEf+qlz
# DATA ClPzJXSmtXPn7fXbZKygQTArvnF7Z33r9tqt1t++t9PaXr+xtb5DRUT+rVHR1nH2sLSC3Ltb/73+ztbd7Z3W5tad732/uXSv/87a
# DATA 1t+9uXa7dWv9u2s3vt+6tXH77db67bU3b63fbBLWLBlqeLVQcvW5sNgKka5eNMgo3wi0rWLQ6PJGlaFwFfDr6pUrK1eCJfp3pp2G
# DATA 2PDWfP4z3mGwg6EufMnfu4tiGlC9Z4dgUufNMwrhCHf1ZkJmcXkKNwg7Ci9E6DIyCV/AxvkK+v0Eac6Xz38pzKC8eaR0LRHGT/pr
# DATA mfhKxkLfcFmNs/PQWK4LT3MRoNXY3XP4czR9x83eZMI+0PB00wzZpnu78NUegdnRd4UkX7m1tsTYVrJsa8MsG+Ug49zPRqMuyPRp
# DATA anQhjCJJqg9luR2gZ3H3gAMLCL9C+8wqGprsZ+hAzFoQYlJQHdz0Zw2dXsOZu83tvINWNM2QcgV4I8M3qSvxSL9Ju6Z/vBSWDW6u
# DATA z4nIwr0EOwdozhPe8r969muirPgIaS2S4s9QFQFHARgQrLSqSj//hUOqneuYFoH7QE9l/vJwHmTE29kYTeh5ZDJy3kuyE+UwqQrD
# DATA ezkhpvEr4mt+j51D7sG7VL6SAeE/8Fv8AJDNxHMEBx74C7jg8COoDm8rnLAnZkni8y5uHcV9m2fm5Sr4AvryC743pBPBsPgG9hdA
# DATA WHHViTLunKVAUOujxquLqLu6INCxQIjXm7qpNYqlON3YTW+u7ay9uba9jrdRuleuqW9to0zp7eyUdHaVJNA+eu1p66qsuHoVvWhh
# DATA rXCb/oFWDkk3EcMnzIAgj4YPDS/NCwqcJZDOzxOn44a3kn6oP7W4rAUPkiItAom0BNefaIpzTPGJ9ruiFfFOAT2WKvgJBuJk9mnY
# DATA YncSKNfNaUJQO+d5NbDNyRillbEZLW1ZcVu3YXjW8cWxsEIJuGmy7OOoSlb5+c9sudZlJM/AwErTW3hiCodExsNel+B/YPbpT7U0
# DATA HICFT6jDqvfcszX+SF1MZU+NSZ+xGvM81hgaN1EVV/KnjXy60nKtxyI2yn+qP+6lJXYI7jc7XFj9ozQBqiprOPCcBpNubK5xBSiI
# DATA frc32G/3NjbvX1UPvV7D4PQehs/VjAl3rx+rLoUTLzscocoloFeUjJiUoFym6VDby1YskwCDRWqTPjDdpUuqIrYNoI8XXmlyfkhh
# DATA TMVt2iU1kSKhWBlkTnH8siIi+RErxkBO+IKU5k+j1wO94FvguuKjHhOJ/TmJdzaFSFg/8cTSqlkXgnPs1YzELgmZgRe/obGDMBW/
# DATA Qv616HYooG7WPaC6ZVNa6fYLE1q3s1COC+hpe4KyoHVx1ZJnv+ab9zF1/af04vcy1s9lVX9PK0Hyyw2UMPS4bq/vvHdn622PX4pN
# DATA sUrXMZDxyu+cnCtLUryMvrPMOB4wC92ybzyPsRemOKfrKmjJ8CyhwQQjssrBF8ygF35E/rGNhcBr6Ozcod5aKxhhtUOvVirNpC+k
# DATA A7L2/5yQHM7i6RNtyLVdPx2VjZaiiJP6kGTep8nb699vvrt26+660pPAA89ThyQBnf/aFgpYX4kx9JRfFwWDqLMR1DBlGNGef0VG
# DATA ts+I2fqatRIfkaBuCVeim2VtDgpev0/nEErI1VWNhsmd4zbmyiump1Mn2BNT4c//XcQ+0pby1FrrRU+9AcDXP9aCt/Koh57ZhlMV
# DATA U2EMqgtT/aId720Rvl3XdkuSRSYXp/FzInE/UTqigI4xPcYxfc1Dh0H9MiLVmmOLlrJWftxevnLVHk2ne4TRjE3lIVCTImXjZWvZ
# DATA hckSlo7243ZAPGQHx5P++3jIiI3utU/2O+2GsuhRLgYr7qBcSfZTX5/OPapxjHKJ6nPGJe+Ps4f8l7bVcCRqCwcCV6rx3BXhfTAY
# DATA h169YjXrcbISJnlD5ltJZ4tOzTgStAfTHT1EkzV+AD/xBhsaS+L2W2swc9t339k2VBe1jEPHyj1HhAhr0LjmsukMdXMuBQhtGmMk
# DATA J+sJbfTHfEZ5Q8FB0Jc1m2JxuHV7HBgNwT7EzvYpX06TJL3MPbxMDv9eL9Wa3Cc0ghYvjZn3Ct8ifTR2pxwdN3uZyEFcMVJavhgN
# DATA HhArGPTd9mIos9qEHKFtrrvQVALr0K4eku9rOUlK3uqU0X1v8KDYUKLMAMTGY7ejHE3hyiki9bXFw9B1IWrj5z/GG+QToFpfWuSW
# DATA kjI2aQbrMTsEWYFjW1G9kG0NTwNigRtc2TmiY/kXv5fCoXEvUdE/bRcWqVes0dE0EoOtxqaogoBewX1vvMVrHIddQ7cL8RIeZ/5D
# DATA 5eqd6yfC2zgFNbeityypnXjX2lwH94O6mCoFGLl8KCNrz6mEnA9QpeWf6Lv99/sYra9hX+WL1AsuknF/u+lvMWt7kapdLYa7AvhI
# DATA rQDf5b7ShCZN3XR8vsJ5LMenh0YmMfr4CcmG1lCKh3+b4E7wlXSA5yF1l1vdD6lKDl/F3BGjUpcJZpeoN6I1UDwNVbSrlpcQ5tK9
# DATA cjlepTVcb4eUjbwW/ZKuAqUowB7s2iEjMm24zw670LMRufBK1Xsc/YmtEtlX7homeE66JGOQbjkrob8p2pVTvrVIYr97yCyBNRHz
# DATA fOnPBuo4diWLSMqGOEpLQ0IIN7LLSUd49FyexpB10j2HuqoPeB/h5iBV0NaA8wf6PIQ7bIrjpS1QHckH3t6d70D933KhCkn+R6Bc
# DATA vwWmGETl5/9kqBirKoGYk6wM3BmIo8iaBnScaKCmkMw6uyLW0LkFXROIUHu6KN0gMpukt/fzQQ/zqVkTJF/qeuv4YGGuSwI48kHv
# DATA PmUKylujrNced+9nrfHAjpNCRsApSybVMNTKYemrmluZws//TBhi4wDITPxjtLDSzJIiA633JIw/+y3eOyy1PKL5fmyZEdVg1aEh
# DATA YhVeh7M7TFfXL6FukNZJxv8IyWlxh1023Z2rBdkB/WwyHrURSIJ3gtJIAF+rsWQQRQjn39hmEE3wqI8hvpxHqdc+zUZ5gplck/bh
# DATA GHHMB31KIEt+otcFrIWD0BltRTekLTUxBxtD39SNqb6rnbZPevZVal7wcw4LqRZ+V/geXu+Fm9gg69QTrVf3D0LhEkd8T6P6VWnN
# DATA PZfWQhgx0NpZpEukFZpRe+AhKKtPoSDQUS98G+jTNTd+m8Zl5FE8cGepQk9KG8nZudGEKJvDne1pJge3F+Sd6s+svC7kbB8RR/uU
# DATA TidytdrNXen8iNvAY/JjcRT5EtUMj7WRRwwUjwvoLVvaWHz/jHRurLYkWvzEUUS4njBmsWJ2UQEtUicvkCOFK4uLKNblyeWm3ZwL
# DATA juQg91vsCqdOJt9KBNWWcZkEaKjbr5Kzq55ewfYCef4+gygNeh2N2kTbacG/U2c5YUeFFGTqSe3wj6hQfv6x6kA1kC05+l7xE6pV
# DATA caE251dmlAqpyYuwm7upnnO0pxnKKaPi1pxSyGsib2gac70iDOqA5kfIP2JlZf7ZcK6d4rlQqgaLliqeyOuBaVp70ReSH+ac8LHN
# DATA NhkloaNcCzmtxhzRiWoba3ab/E0IxsJh84qVpTMcNQqnTHspKyRqfbbclv1BqPJRbsZ+GRd7VQmSVLglfuPP10WE4HCQc0i+7lrq
# DATA npN2g/Ivwd1AON5ZSQVpWIGcPYM1ICYkrT5Wa4eqfxSHbGvTGd1gh8LMVZIWgiko9c45TQoWK9BJ/RpG/CmZPtho9Ei5qSYh+/Q4
# DATA 1EaphKDu5tWHew4hgKI+2UqrtgsG8BdKAvbpMN9Gt477Or55TBmaKXW0wy5HlSmbZviWGKw6zMGSKtaHPskYaJthtCcntk7Inkki
# DATA rVbXXGO8KjiLdM7fY/H5QYDDNszcMbCaph67k6PuSZt8qIsZLKt7UtyTEFUlYkmcvn9fYNYR27DdTyainFHXLRFd10tAEXS7z5y7
# DATA x19uNz6KDyM/swdXHDGF286NXJJ/jOz1ksMjx3XP96zoIeuEaACAFfK/cxti3bRpX2nBb9+5ud7a3lnbWdfxMBvr23RihYgSPBDe
# DATA sNIZMy5SshcR1xnLw3mb3FTAqdESB5RPmUNpPzj2aW2j8s2XVpyYhMucdHMEq3ajwljVl8cNjPK9Fkg8uiGxSjiRnj1GeqVAYXQ0
# DATA nm0HCaeO1frRwTdpBv46WRy8+uqrRiLWs2wHiG9ljCIhyMHZ/e5gkicb76x9d72STHJOjID+gA8yK110fyy6PzgsQ0TDtGpkpLvk
# DATA R5PBuJ38ELYEXuy0kA8oLnyUwdROMoo+7xJqEWbv6ogUS2EZk6EJN5dgRCYBFe/kkTvhnntGlXzmlrS1g+5kkiQ9vwSoLlL6ChZT
# DATA ela0QFSuEshs2oe21+63GFgS9cot4eZLPLQKzzLG/B8cdykNvOXKKZgjQhA6TdzSSnEgPywVZYurpBe2WoGlB5NrQnlQ6ZBXOIa4
# DATA CyxS86CLOG20pg/ao47RJ6Dtt1glzGp1CjaR4UwrFzAe/0wuGLbC5w9sHeVIsUfKyJsQl/YEhM9P2DPG0xKRn4hRj/+iwKfQs/jK
# DATA ZCskLAdCLoYUB3SYkz0jEc4/QFisD+69EoGGs73nHecSVi1iv54++5yt2KiEAo6aDEmfRKZCBBYUvCmCJDa0+xyYTPne9VLJw8LR
# DATA y3t3/DEv9culNxr3avxn+WypwsF+/PU8g1bun+yM9BGZL+JDZTNTOD61t1pmoO52C8YafCH+hu4VEU6K/90Lzo5fTXlegyKbeeyZ
# DATA cp1+I9y3YJeQ0xob8MVjJgGaC9xuCT0aQI4flggUzHFLr8GVhHFQu4t7yaVktbzbWPXYNKw4mBU8E/xm6vh+I14RKGY/oi0syy3x
# DATA RnpkqDf6jLVJMnD0/ZhmgbzOenukFL/TFAO21I/5MDleyJ+JYv8pB6SzxlftLIMFnbvHx34jheEKbHkfuNsw8o3KsuMXledr9heV
# DATA oAVjTfL3qVXI8lmh3AN2D4WSOXUKNhG8c107+6d+K+IsOeUEmKBg1+aO8HvGH0K7ajrd8Nonwx9MjVNIS67+p/7B9WfOTMoFBmn3
# DATA NVgKvyofHZMX1FqM+duSb7XbEU6DeqZnwCoUDsnyQw52aaylC/ilON4NHKv9T6RD/IhjMz36FBhwnuh4Qp9ycW4F7C8l6HCOHz7Z
# DATA ZvYKoYrdw+O8ZNu3cGLstAY8ERfUDBp5dxtNarevZss/LfY7XSk8170smOVgPv8N5oenQHu//oECCz8NIjm+JpL0Cf3342ePhce5
# DATA 6FwOh+RVscvJTsQ3vdk0PSfHvcDmLTvCiWTH/ccVmu0nv/XGtnZc4W6Tb4K5+R8wpE8puPLR8188/+9CvNX8qJCGqNbtjxzXAhUI
# DATA 14Cu0x/Tjv0EanoSslFf6JgXAXhpFkSNiYv95qYEDFrgssIorCwr/TNXRWrn1cXXrqpZOTjmfUPtsH8d293uEbLaPfJaITjVvXBW
# DATA /tkZccGmiGqzn9LNR86I9MAaQ5HeXlwspijnte67UIgS70gnri7qurEXhSVgZSRp7pdtyicuaTN0lv9qRen6LLaal69kn30Y6DED
# DATA 0qVUmVq3pTIDyNj5uTN86lglkI7ybB2dfDcJTbJc1tZ/4s+QFUOn6RqCHr2fneal3UtSjzSxZ39Syx6OURU8n31Z+fLZ6nfPeqEF
# DATA aay9EbibzW1cn+PiCFXH8UA73VOl9z5j0wi5obL1Dz3CWJnfiPi6BZ3XHsqK5GOqd5oIx/6c1oAOpGZuVKomDrvxhWzcofxXOXa3
# DATA aFcj17/WnAsuzZ8qlFLGoHZnVfkrM59OxVlpOcUDn0ds3O7nAn++iOWHFlSD7RbaeAmrJbrIU1xgdGdplWyrr+3gYjxjeLDOShpt
# DATA ju2pFd/57unjRsvf7EkwJwB4KAxqMT7gRfPleJx9U+cC6Ie4YiL2XK2TZUP8QxRVlqegYajwZk8rispLtDhqh19qBg+LXHEK/AN+
# DATA qZzkvyKzGl7uhEyRYKwUzNlv0RmHwkVNiPjzT9TVbmMkWMxgxAkmzrWpw99Us7JrDvgejd2AVsSPlhQPgmLcABSbVflSmyWKbnuH
# DATA 3S7aK9nhYUYKQuh8SWkOZ5GreUakK542pmJ9D/74vRoP8Xnah7Vw9Y1s8ahouARajWuru8cD5OdOnHUYgsSFghgkp14caykSve8S
# DATA dCnuIQI408lFuHfdgbHa1GQt0KiZcShtam/gKqYiTOPBps0miSiFxPsCYgepSL7kiBTcbCbaSSLVJOQmBuphwQiH504RLHd/RX2p
# DATA Rhns/y4yoLh5vRWV7BkqolQW429oMXYX92ojjVZET6pLGr+oocrYy2G1RWhI8Gt8NGIgcfX3jwQOvdOlx7CmmAwAMcGBR3lIjnLt
# DATA ToeeAEOWHXbfT6PWyWf/Xnhy8bD/FHY/MqY/oVgtWJ8vOApUaagSPkFP8aDQEaEANCxHYFofkgflL2yZ6RNrYWQddmUCMZKL/vIL
# DATA 1IaDYSndn3R7mEiDjAiWzWfnuJsLCUGcEDQhDAiuDl2cKDmAdvHA16PhoMcmbrwxFa9g1TfCfKhZH/cHAxOLDQrzCvShRwjB2cPg
# DATA HaiwT4kPdPwYwhXDhVgLR2hD/OM4zy5digU8+tyXSUCBd6glLjVEeNOghCnq99NXXlGxyXqL2rdMjOra94fWdmCnLLOU3cWwYpLk
# DATA 92J9llQgUJZhrux6xMmUP3PjZkkxzjeFpQ5ntkD1LvbdghtQb/HJYafDUHlFuQqv3ihhKJ6oKWsZ3hFO4f9kN4Reu8I51ybHEVFH
# DATA VXLj9vbO2u0b662d72+u47IiNYMTQoSMcXoHDLZ/cJx1Jr1slJ77WkP+X2l/MOjN2HpChZkTduZT0edmMymqQtOgckEHrJmH+RDd
# DATA KLYEv6xDyKeQ21Ibv+xctjJPqEf4M167mskxsbWP2ID3OeHUPQG29KmEBzveU9MvX4a1pWNxOUmvh7aRUOvqBI+ymUw70z4uNqNq
# DATA /3VtDXZdtEJ60LAy3xBPGaEu3h7u6Svb2cRGf2bxl/iFoy3DB3OrymYznl/HGM8ncUwaMjN/ITH6M5jrKaR7FvmfQchZFDvotVkW
# DATA c1qcShpgRvV3NkGnPLHyInaGXiIgnDjbMn2OHjsSiwIztKIoQtu8Me3+FtcmAlxxXW3wL0UqJuPgV4rrQcsfA/NdcMd7u/7MncZG
# DATA QvQmdvmfu4EUrnBMUq6NZarjp5DQNZUDR2jea7I2vJLYutHmLgnzrPor7+mXRoXYtAtYmacifLflg0zwdoiuHhge7S93sNhdKCW8
# DATA QWHBTSb0jHRi9J0FdflHvuCLTc3de3Kn6f1M8ztF/V47r+q/V8+rq/rHCry49lp7f895ov5eYj853ViczDCqx1SYzzAw4lFysfvh
# DATA CZH/R+wY8RPEQ1GuAAZP/edBhMRuwQIgI2yGZYdOnGlPiUayhNE7Wv3f8P1GiZdgz03ROMkedDO96IBOdILSf8PHrFkjxZRRZXGG
# DATA KHTwaig9i4r2hSc8KuyWnFosJX9W3Lt623heRY/CufLFmqnFJ024gtLVkCj0MwjqKLSEWEC8JGjGfPFtt01Gf7x2vsN/XD3/O3HQ
# DATA v6dim6lbKOR6AOA6GU+oz46Es6qwLD9g2o/6igd7FTzFbzn+NWjexLQGsMqm4x4kknulO2BHX+ONovUZ5AgWM+Q04D4A2flTuh7U
# DATA 9UHnSvSvBpO6WrUDfEIoocIVNt1HXxk7t1IeUUi7Ex8EEOYG5+O+pBmJOQyiI6HZkvjL83YiYBKK4NTvch9ybU5PvMJImT+i8w5a
# DATA 2Qqv3LgWOzQ5YidnhQOVrJI8lL2iTwJfadfYoGfkIACoFCW214qrzC58GQFgnWeCvuYAGnLqEmbpC1uzPcVsbTup717ijhmqCzzD
# DATA JTNYobpkVwrDLy2/9SD6SGdfLTYkmPiJEAMIT4RUMSMAx8UGUv4MnmWEPR3ERVLM/Gz7x0lVd/BvJW/AY76HpyyA+Is9xuKGSDhB
# DATA iARRrwO6T7rjoiMp5o+WCzI0/RS/6JGYJ9aC6vCiLJTBORK4Fmygxtxxs/Gtw5bqIFozDPLgTlmWfnpgLP38c37SNMu8/1hTL4aa
# DATA K9wdDqqOcUuniXId0mfb0Av9x+0MPKHruClhNpdHonS0uYp55c3m8D/E9skutTG9yS2cI08HSvd60u4DB95JUO1h5Y0Tp31uBF0X
# DATA MZk5/qvcyG3X8BjnPqfH4IWQydWukV/AQGDy9os4sVmMNj+6CIb5X/DkisZdAZYJ0+3aYs0FpXZnga3VIqLsev6YvGwZQ409jaeQ
# DATA zOmzxqdKyydYQeiMZzEmMe49yMFtu9z5bmbelew42+45jK+q5QLe6QiUTA72gguBQpyvwZu9T2KdiNmYedkcHRF+tvcNGTgigPlA
# DATA d+gsnccon3IAUJjwGVaftTCQq8XkSQVylSTYBYnVhULvXaQx/seBGesb+HBsQx8I1Z6LnyKHwY/aY56be8MB+FKNiTEtgkgKjzyX
# DATA mcXBqlKG794z4EmKV58/aDOIptMhdDQrkZhNH4DKRwgyQ5+FEmSBDnyTHQ6CTOcgnQEiEUhULmfi0tFg0JHhTj2eallt1+O9IuYq
# DATA 3IjzhY7+rxo2WrxnOGxUlNtt2g+9DC3Fgwd9TNnYbw/z48E4NH7bmM/p/UFvcqKuG+NONT4dooop3e/2O2Qu40437HyDaOjndWok
# DATA 7tCEaXuh0HWmt+ZT5AhfSBeXuJ62DZf8aAdcKkd7suFtUVsjx3+cu2QjGgbviYl+kDoPbx5CY05y2aLSGk30T9WU+x2J4Qryr7J1
# DATA ZSlMUv6lrsHWhLOAqiAo5Us5ynpZO88kZ3VjYabjpQcu+3qyuhhoGrVs3YeNO+oeaIdQOMOD+xnnkYSNzYp76YLvBjo988xr5yZy
# DATA jX7q6DVps1zcKxVvxhFmOrZMPnSiy1zdF352OSktVsrJpaS0mlRF8IPn5WCiyZZSsoMrZ8Zw+mGbwRBS8XSpmMFoxxTlJxN4Gi24
# DATA rkoOtvO4fUSIpFJHbWSBOzdSj7lVGMro0cTJrODzRgikLJUFXTW7YfY6LhQipqYlsj5LXZehrjJUUS3dDx6X36AXbzTaJ52rqx+0
# DATA RydXV+Eh3RNHHiiTmR2FPKpB8o2+qGJhrQYv/fWfDBmIuGQqd7Phmud26r9SenR8MKp1ByaPVJ29uvSvcK/JtdESAHXjzanZKd20
# DATA GSihVDT9DRvzkTCQuLQYutuhC9uC5zNzZjzOtA8a/VEdjgYPT72fVRbqR7aDmuXeFrq6GQ83dno7D3ajQROb26sGHSwoGnU+R4y4
# DATA A47l2e5gylDdUdcNMny7iK3T/DuC8TFUCFqKDack6nKlN1fbSHNR+Ir+dc1idrFIH2Idq0R7Gy3pNYX3FHA0Ti+dvp3bh8YWqXnE
# DATA mKED/2AZlDO7yCTKMWnn6KDn34C5D2nAnJKJnZbfcj1ZQAd5s1R2kk63LDja8KZ167UzdbRMPu/i73T76qo26B+a47Y6IEgihu21
# DATA GglQRi4Syj3dAV4rEXRP9DwbRa7uSeSdPYVxyAa5EkbvCziG8et/WDX7VWbJz1hlHVGuIvAKd1CF8SxyudAOZe8w3w/QH7ti1+26
# DATA tAHMEp2CiYl9qEulmjEx1HzY7ffRHh3dUkLazbQ6hF0u+DluroJBSpzXbgy/QfVsb57R6jfzxcXaa+zHwkPBwnh4/EyBHdtvCqGV
# DATA S8WxvbZ7iHpaVlegDAPEFcYMDyp2et2dfaPnJvSBx25f8eehFo9abkQc1ufaMIWtliO76OI7afqR4f75UVZz7pxD9mVjeu1kTLQ0
# DATA mh30BO9FMuJJVkDf1dZ40PKHXPhW3C9XuCWbi4Cx1tgdoab0OLkTBx73OlLW27LvHhqpz5SNhDQlameoCHFvd8QTmHlL6m/MM9kF
# DATA DXdWNnhrwF0uHFZDun4eMqVzxFfMtV1jHXAm9kL70usL9b5Hx9heg8HoiBKVmP1VYynMBXWZvtV13d2IoK5elkO3d/+IXOh4cMhn
# DATA xaCVHcMG6lfETV4J5Uj8nIkphcOoBFxIyEylDjoKZ8QREJQn5FL5CPg+VkK4DGIpHFQl4GxCZs1tz/VOoJj9L6hF4qWKol55hrx9
# DATA oT0NZmlU5N8Ap0vV4Pu8quevy1jCIKlRuwsrcpebfZdbJSxlcX118WRsH22VzR6ztv13djRuxF1dH9F3PAXwYUWck8i4pN7yTvHc
# DATA DRSEsW0A1l5Gvo1FIzDp6aoYQ01MJTXVGhMzjtT/7KYRXCzzrdYFI1G1q1RdNCWB6Tx28K4vBu9biCnfVmGTca1pFLVAPOAZtuAb
# DATA QCVIPQeOC6EvcOcCLI+on4XGC+r1Sp57T+DlMBNWH91zghjW57/ASDaVTN5gzPIbC4XJGHxksxWhKXiOJY0LYZLapnRK7vJN+mkS
# DATA CiPCNDCot4qU46R2bC6Y5HBf7Z8mWXvU6xKPJbQ45zs6a3es6gaE9jgEGb49FgTHLlTePcngqxPkjvPjdmfwwMWbrYUwC67faP0/
# DATA 0mu0PsNnVPf5P6XL6Bx7Tg9AnEbNIng+o/WYx6gLS2pDk4gLqXsaaipA2K2rEYHddeENYm5ajQC6wYgV9kESn+RBH2Swnp/hIbY1
# DATA HG2B+tDtj6mvuEe8/GH9CRNgQvHGi9qDVGKnFSvXgYpL0UQZ41EkIPd32k/QCqr+2snV9kt+drFdocf3wkgvQtAjhm6XYYgkhrJ8
# DATA F6cAPKgL0XWKDZ7iHRIiCdlF7cemsKkgVutfEjhCrne8BBUBLAYQczUDPBTXDSmK6sRb52sLE6cYPmUKEIQbAfjEHYDP+zWi8BAO
# DATA exf1hCAKPbWEhydiCexGggubiiV68xuLlvGaK5mTVqSUtmAruKYYr2z66id+jmE0ac+oS3TyFEbTC+UPmZI7xPMoV058U0jadQL/
# DATA 4rxxcP99Dk9/r+LnvmYezAPSpEcGKddJ+uF7DPc72cOK5gQzMg22NUL1TNicWDac15NrlzAHDv1nimO4gY0il++nz3+qcsB+ymOF
# DATA B276WnLBQeNNBCVH5c5ouL2sJCodRSMJU2ZIhjqcBCx5whaVxcHVxcXzwoF7qB3QJ6USJRRvb0psUO9Kwt4UzcABvxzxI47m1Kio
# DATA 9FTFqSbsiBdacq3fgJpspwm1TWe7phyK64lUeD7NlcLmRFvqXjKAdHwvWZlACT8d2N2mkypjJs1TDlwxswZ5UVqWgIYhCpaRohFz
# DATA 5EN7qY6fk794KzjRYgXelIaXX9ckGaQz5ObzBGlNgum9TpVUymjk7REqGylnKqO5U6VWXTj7tWSdEoghswCf5QT6Tp5gvY5AWg8R
# DATA sIMaEY6CPLrHtTjMeshvzfJut89CnA8VBO0/i8TlS1s+r6oQ/8tBiRDqf37/fM1L/dn8k+Je/1aIsaT/Wqd/YLc5adOdxFf2CYtX
# DATA 6547ixCgUkzJ4f2xByJksS02TAFpNBjGwB0Wq7Q63Zyk35KFbW/pNjVBEUx7xe3iZrbR7LW9IG5esGK6IjYE4SdnmxC0yt9zA72Q
# DATA 5UHTJG5UlCtSJrji/yXMEE4Qp54XuoSKyfyTR74Dqe2FQcGt+LFJbF/EL/9Ca12oqy08SyX5ITfAYPQ+g1a7ysL5zSc1qQI1fAbB
# DATA KaoRlJKOOlB3QHqQ1tMCX34r631CM8ewSk8Lk3wVckzVqrnmChBQ8cGeNnPLA+FL55wXvgxafGf60FYVv2E8WiU1GfVkaE2hn2mc
# DATA qK+jsuTHFhA1B66UfUXf9GTlzhQTNK8DNvsksVSAs6c4okphXI04JO98uZxlvAVwGeoo6tc2Om5cp6QUQeFg7aox5YSp63rAn9vQ
# DATA xih0fkjn+WdW4IwkgPC0oaSbdHrMLbTeXv9+5Bj8z3jDT1jVjLltuUkQI+16HM3AGUEFnbQFFsBmgyyqHfCBsjPZP5lpaEORFQ8m
# DATA wHNTFsxbxxWgkWinOyMMslsy/72bbnSACXMrduTvBhwZrmOPuP7xqG0hBezunU/Jft1w73iU7LubgxGH3QzhDwPARO7vm3e2CCJ6
# DATA Gf6Xun6uVIHchNCFfg7n7EQ7S8WvRHFkdVykKi64ASOMpKn2RIwClNjs5p90fwoo+4VuQcvfRNBRiv1NPCT2MF5qLkjDQvB0IUap
# DATA J3QwO6x9GGNQVzFvGBGL0fsQf56VDuabyfLsiWu4xK8cB/kifwzXD+O8GJhtKhxbKUZOGd4r2G74OGCXS1McQMsvCrzl0eIIiGHY
# DATA u9gX01ANA3elF0WqjOKgfUM4lf9R/r8vCjuqM7W4DG6Yc5v1sV+gh4E2E/7q2a8riWCsRdWeDrzTNwAdKL7LdNBdp60i/D0jcg20
# DATA Z2XB+SpR7XPi9Vku4Np1veqUN4+tLy1ZFb7X9K6wTwQB6JLH6Vh/btmFgq2i2HjG5DNdabzAYZwJaHqB4x+//Bnme+pON34rU3hV
# DATA RxExGoyBEWK/RThkDVXFLvzggGX4g02uFmdGAoa8kA/Oi+vetZgRopEojCOzIp8WMyzlmP4mxLOOHJYoOObMyOVdsn3XrPCYZoqk
# DATA D51kmqhHMGMqKLkXbdBGbIrUjuosvRAkqrEN/pBO9JiJbLzTexcYoLLf4cKpAbFbhqxzxXhp6P6o21mtuHBCUHFMcUXmW/nygnN/
# DATA dukSPKokly7pGs7DlOoV5zg6CFrwdQn6OuyRn/8xXCHMcuBfLdxvLquaGy5VlUXb8ABPVkk9UdbPPH/ACccZfS+vMXbZcfawtLJc
# DATA XtBJEYjviuH1eV/AFt+8s73z3a317dbm2vb2e3e2bpLmnxvyoieswne317coiMK6LfXLm2+6r/xaPHDBQ+uebdTr6kfjTHXj/G8M
# DATA 9e7sN66srizXi2v/ztad2zut9ds3WzfvvLO2geH76fF4PMyhbtxqZkXSzbXb67dMMf3Gr3L77putzbtv3tq4YQo7HNZk1MtLzqqa
# DATA lcejtXutgVLWW+9t3ISerb15ax16t/6dtbu3cGmA/Zhk4UDeWd/Z2rhh5rrdOemSk4l6gSsWXdnl1XJQ23vrb751587bsiFab62v
# DATA 3aRqo/tCNPVwUDFyUTazZqHdI8obLuSeh+3xOBv1KQDvBzjxo6xG8NQZnvwyRc01a5deSV2GTuWNlM8r1Au0Rtbe8ciodA8/meyb
# DATA 8pLYr9VIAgKjKjvstY/yJlU5JbEt1X+5SQCrUENIri7TK5s44CdCDAgBAmkBTzBFfO5nyjOPfyhpWV65AZCUGEnBv/q5kvD3y+m9
# DATA 0b0+4r6+fCF/PwIs1QqP6+jeI2miRClqbljJLmVDsiNQO/7BNkZh6RybzrB9ihZtGByaIWr4N1q18uzqam3/6qpY2dS0KDwojjRy
# DATA PKgjWeGkbrpp3y+78Dnybvd9YRjEQ6t9IxuNN7MTPDk/fDDenOwD3X5boOqhJ9Zr/Alv8JePpMvusO/iurMXrGN0KJkXlWTndMh/
# DATA BqtiT+xnqPITB0gCL1a5Fx9RZgFWCRpkuUcIJYOQsR+Rp/HHz56Sspr1tgTh9DSe8FR25uHLmrFpnvF+O7/XNx1qpmeC6Ap7+mXY
# DATA w9vrt76zvbO+dqv11s7O5jZ9CUv62urqygJVtXbjHahvbecteJrW77dH9V53v64l2Xr74CSrPsj2R4PBOF24/d2N299r3V6Db95a
# DATA 26ZvyCA5Ip16TsbP1v4ExH6xfl9ZWr4OuxvOl3WeSHxDOw7Ibp2SG+GKIGq4iNXsAP4ZpWm6AHtoN6luJ5HejSb9OtVWywcH7yd7
# DATA 19FmyPAn+AAoYvOVV0pwvyd1lCPq/Wxcn/S7D/UhfYlNQIdJ+t9yJBAvv/KKfPhy8kECV9Mwqa7/CGaGWtmt7eHbV15JrYao8ydJ
# DATA tTq7g6LrXoD/nz3MDpK6uHMRW0Y+krX8OKHySfUIYUGzkwEIFoeH19MFmIo9exZxZVqUVrzkA9Fordyo5Dk/o4+as6RIwUEqh/96
# DATA 2wEfjwapgcRBhAxGxJFvg2bleehyHbSqpl9+B+gfJfUiyEpkfUHGkzjN/JQcQNDj4xHK6TEfaTwP1cUlTUEVJJrUf/I+Vk8uDIuD
# DATA V69cqSTUFTeV+kk2biP0HYxYfceuDmp8cB7gQhuVBqj6BWqXMfQwScbqY3SLQNzil0DQJAEcC/E02EW058Ti8vK8gxaFAlrXHnnj
# DATA hwczZuDgGJos0eCVkfNBuzvmLUCsWElFwXZPssFk3FxelI7hdWjHcDoZtQldA/iMdwjviHVjcC102j0QUS2lNFWiXTDxghU1taqA
# DATA ddUWRLTXRtY7RJ/iHpWjhmLUsKDBWFHX7omlo8BLoQBgdfwmPdGYPXBrdQ9RAMmm5CkkRBEomdfRl+DgGCqoDeF207p9U0twkrCr
# DATA i8m3nTKeh9K3m8nSytLiq8tzHyXbVSm8x3hnbVcNepiO86WsKqibsXpjfF9EhZ+1D4UhVLnHq/i/N9fh8klurG/tbHxn48bazjo9
# DATA rV16g/4FSSF4l1ZUk8R5bjvrh80EA/5NOJxgMKKps4yEyoz1cKi0H3gPwkVQE6emPO/VNtffaeGwW+MBCA1b9HcJOwGCRblc63SP
# DATA slxNAfWa2GL8Eu5z9GkQcJ+WvIRbjZwHkMhb01l2aqgJ6hixyskHXN+761sb3/l+63tXFl8DUg9TBpv8xlsgDzlfgpTSPZmcWBnI
# DATA 8dudW9sSRYR/3l9qLUuATLsDew43MRKDGtxagzG6/JbwfhH6wNTlGC3ITCCQDAbFv60rc0OshNdGbQJ+vNvwUFbHMQcdhMcQTkBN
# DATA I4yvj75Ig36plC4tv1pbhP+3lGrO3pAzmIHSMuJ3PCzVliq6W1W/y5hRvJ0Db/mgwM8GO6Gm9cGoPWxxj0rwBdswgH9SRKOpBU6s
# DATA E5i5yahI+WHuGGev8SdIB4dZNqJttt/tt0ewCwajE2HQ9X7Da0dt3OJm3MwgDEz7IToVOxCB6JSBIXQ/UTmdbLRf2C5VJheU8+Oj
# DATA tFzYmhpCnuGt0Csdpt9d3wEiiCexvlRbQoHpLZimRnKmZuscn93QS9tIDnroZ4WSFfwfJr4kcaVcnjaTy4uLSAy7pDjnLgARvl8C
# DATA JlYZOcq7S3u4R1cXF6fPFl8mDF7kSIZaUhWZ4862CBy28LGBPpi+9GEkszx33DHdm4gOA27RvJdlw1Jt2QQRuQV5QV3yZueRl9X8
# DATA kCD+/5BY4MNfcU5iFHAwwG/nxib5RSHfXvshsLEEkASEqcJNlsuS9OWPkhAAiezPVdqXkOKiWeR3nPUL2RVid6tsC1KciBIh0BZZ
# DATA MrqgvIvOX9CmuFldwvMlbEBrfDCk3U/+ZsJvtHqDwRA9yTh0sJIgY9NCyxBev0484Sy93riXt9qdzijLc/ZlSVHSaMyWWoCuJmTL
# DATA aqGucnAw6JlIPD2geMIaVwGhCzvyd2SwzE3Lt7PYIr1VDilkFFcrOYt9cq78tgNnGMsApmLifkKsxJf+7fq1Y+1yplQpnKEfi0S0
# DATA FxtKBMYphM13mO424FpwnjrsYTAPKGo4U6xDa51tYx1Ct0vCLB6ai6RRMDXUF71PegT7h+KzHJjDlPMP0eMzaeD8OoqkePnJA3KK
# DATA tTugwlOZM7hAzfobvn7mbIiV31ojqPa/SblTQxIAUnJqlT+atEnZfQgCrLLHv4Jv8OoxBLycnJ0pwXV1eel6cq6dJqA4nkr+5h8u
# DATA JT84sztyDu29UWqw02z5jVdiFaEagbl0Ptg0P1pIs4+84zcQbg3DiMC5ubY4JYEKSVcSD/tUq+8eJZQZ5QkmMHSyCEnU7M+Fw+Zj
# DATA oe5Z60i0J+Pjwag7PrXmn1ha3avV1RU2+xymZnb1oUgtiUXPxQjXhncCTN6CtWHUSbu26O8YuxQdu4Iiwt+QYjonVYatolhdXb2+
# DATA AAu0MKP1WHNO/TQPZryFbZ+ZPXlOVQ7Y+pP8Q/KD+r3ag6zXqxI2FGu+QNjq9bL+UVZ3cbpfUT1lCzoQ5jNXfyI9cI7n6TAj3XId
# DATA Tku3bxXo5u19DIFgwQ16ar0cI+NGjo2vTEbdpLm6uMov5XzoAdStfb+yeC1R1pIzvWXOXxllP5pkqG8Ydelc4Mybs8GQh56K77LZ
# DATA KJcTd5+chYSH5hRonb7K8oTkhNqy/LsiKwNFRhl54x4DuQXe9f1MD3vGloEz7W2ZM78DBXvCX3zshS2CR+5qqNmVuk3/rS9baFYo
# DATA +Ho46t6H1+63M6YH12555nzgtqtP8lEdpm+UMUtRPx6f9Pg9rPuAgnnMJxmylC3Cv4d9lNThPzXrg06ndQxSDkzq96o3WHKuoh68
# DATA eofNYcCB5P3u4WHS7j1on+bBV1uI4zjKRtXNQa97cIoKyO7BWAKMqg+Os371YDTIc3niVKP38Q/+Iak/xAlAJ/66fc4Oel3EEAGB
# DATA rLU/6Jyy9mLRHJWj0fCgxeoEFuHgHCzm3nsUKqa9R+6a/oKjM42Boy4SAxc/jjCKe/dqpTdeskgKXU2drH+K4ZfX4yfYO+/4nzqf
# DATA ejmweF4XFtjoubH57tXW7fWd9+5svY13mu5iqzu8f7WVoW01T+3CN+7c/s7Gd9GwTG2nHdid5HSa7o+6HUbly/pEjqCKVXghjLH1
# DATA FLOvEyNtV9EaDCn71Znt+tfPxugSU+O6a0dwVGDFSZepKkr77XF6LlVp4J8z158Oy1ZlNPDJEn7gZryi8Yo8oPxObeM+pqzC/ncq
# DATA yl/XDruYw7NUhmI5etqAy+ot+0UWQLeqQgGOHDMOG5v3rzY4uRqHOShb0lPOkkypqyWJi+Qf0N7W7HjmuYBCDyLbBB1QpSNWzCwq
# DATA tzkCQr3cDb/d8wCrBkPlLaq+Z/WrvSMiyWdLsdK48WQLct4m+UGOaE55e3tqhCMDamn/b8q3V823uJcjRR8id9nu8Qjcd5T/md7F
# DATA mvTGN9td1N7ePPilNFaxzHfgYTvzmFX4mHHd+NefULueQiDEObATGIvM3pcTtXT0Z3RmVLQQpcx2ZknlqJICl5O0hTqFcBNytqrZ
# DATA xaKhDnLGnlIyEJ7xqpyfp7PFV1ufVRDR/kSH6BZh9sXSY+j0hkXpMfDUfBM+yLOR3JxWZSvQzvL9l8kljUhskdMsT75dhycNeZIQ
# DATA z7OlNEIko4KwE/GTf0JaKbTEP/+xAFARRNUsF1oQJdvoUepj/Wq6Xi7Inq0+jLoIWrWyPyTJkJYfpCrgkEf9lSV0mpqgqvPiVlK5
# DATA kVJu69wPGYr23LuNLnIjiZExTKJrgvjcqYtukfw0PxiHQMvyOLhCIq6bXLLQT9M0QJnMKUo9TGSuclpI6cCNFj1ZvIBe2B/3iHzf
# DATA o0C3e7Xa5Xs1Jc8J6SU/KdIpjUcKAx+p5GIa0yCHrlnSHeWbVZ52vPgEyUpIBiQ9+tC7nPLE+YmHtS+6QgSyMx4FR0n3VzED1rYO
# DATA 3cms2cQjgOGOAeWOK9aDIxsyIWfnBDmk+pFbsIe07PIm5rjcVToV5xJUz2ERF8Ov1DVb9PXRg9b0CsIzqcojHtaYtr2u/NvJYiRz
# DATA sN8H82HQO6ggPrMXOOu/N/0pjMFT12mMN+Lp2TUTi766aGBbquiap3xmz6j1pT/UsAa1IdkRXa/TlG1pCGl0ztS94AgB6hMjAwTt
# DATA x3hqgvBQw2oki+gqYg0UnpwvOE7REaZeHKlVOzOu9dBLUp9YDCaIMFMLkX0bbyy6o5iTwmTPsK0ekQGArEekHAUu6iO2NRFkICG4
# DATA qJs8RrLC3De75p7G6VQdWyi6c2KrFw664kmDgRRdtsJXpwta2n0JrxBnuuLflQqYEOH2iOhawW8h+1hjf17nttCjnrbGsrZOx00H
# DATA 1D5jwbjhpefmSBSPZXIc7kORHRO79LpHx2MlGlTkumqheqspwfDkvAfPyYEPv6tjDzAwg13kCPBBFc7GB+JYV+e3AqwkU4EdGEzG
# DATA w8m41B4dTTBkwA4ED/wIJACJw/HkR2006ZuvEeBsCKPMWlyvWBlR1av+FJeCpSuWq7JvALaq3+Hy6w+HmDF8Bm9mThVaZX/ucsx8
# DATA 0FBE0t1FhxMXIk/GRCuFdvJvsD2VGEfazMcdGGcNFYXDUnlBLxDvgRLJ2YdtjJBGLipI3GptlaSe6NLwNxT3eV8X83PKGOMRttwW
# DATA Dc00BPJnTdzKwzFqaCL2bnJHKfxkONDUYR8Vqyj4VKpdpBFpu8fAk3LtlKMapQhHSOkff8w2/GdPrquRMdfn5M80ouyD9qjD+iHp
# DATA sWrdvFMHHhaUDOCW37ict920OyTn3h/Sf0kvQcUpFvB48MAejvLs0/Xt0l80EfwXUj5+SWlSJsr7r5PdFydL6yHlPoPqJwhEmItD
# DATA oP7l4EhwpYXqOXvyijaLDIKrshQCXscta6Ne2ia/26Vh7PmbuDi7bK3xN1XMh7R0BVNa6fpeXLD7fUJ388fkofGPyNs9/yg6MKUp
# DATA mHMrF3WoYKeGnYBpn9INa821P0WZD8yoDTPzGm8Na0+zwo1FtHAM7QOk0y34lgewnBbP6NZalfKofvj8p4T6+7Gv4OhnrO0jabEW
# DATA 0hLdWHPZCGCfJTfpOrP6PN+hTcTHvpKINx9NAxxDvh5TC94Lz2MVHcTayL+mZ2e1bbI61cTd7/wc0cBKy9cqyKAuloPQJD9i3m5E
# DATA QpOD9uDIj8ZcbyVZWUFB3CZiVi4vtd9/cP+N0r3O5fK9mv0P1CYURgYc5pfgujDDjZvBjZ7XjmDTDJFbQt8umauiVa5SPmnWHfrL
# DATA K+u0jqa4LFm+dhl9mRSY1HJtZaW2dNko5y3eJXYvife/Q0jtT6yrxRmuMD2sERxeHeMJzFnbTVry4u0r3dcfBSfyenJ7bUf23G9x
# DATA n6NKgLy3mAOAX4olI6ZryvaMdPYQmJ0HcK1UVX4nptH9QxlC/NwWD0d9mEh9gbbxczUEePjEVYQ80fDlFzp04iAWRZqaoqzW3+I9
# DATA py9Lc4CEp8Y/e3nkrN5G+/Y5YtCTVgvdVHMLdEq00NRA1OYTu6qjrXf7OfqKppzzAa5oG8pBg6+4mv2CbCdFxiOxNc9hOLrJhqMZ
# DATA 5qJ1kv5wR7gWn9nGIv2lb2cKi25MNQhdJAOL/HiBatQyUTUFe+z/ywalKZxMoUnAMfGwv+oTitN7jEeXij/FG1vDcbwAsPL1xKne
# DATA Igza9qDSXjBQPeITKgHYzyiHU2xyf8azmtGUCKAFRgmhIUUEc2DLJ+MBzh7fsYPDw7TA0EykEDm+L8lTBK7QvpoF+IpCG4kafoJ8
# DATA CIY3fmxjzn9GTm6RSEUPRigGLiwhLk5m6UpyaXryrd29shXrQ2PGywEH2Aglr/lcAsS1wcfojkbDRjQW8e9eoB/aKzlSnVIT3LCz
# DATA HERcxrUaQQeuVpK3s1N2IsdYAvL9cdwbzST201icbNgkOnWXMq7StcBk3GL4icBYG9n6p7DJPiUzg57J60kx0nn8RDGyq06TyXPe
# DATA zjlO5RvpY2oD3vfHJWkOmfZkDc5PYzocHhuYPbvk85+hwyyH8ZySMgS6GOyiuE8Kk5RDIG/HpRjQqDala6Q1HWKS6miXZrqyuLjI
# DATA ZveHp02NvEQxfuzlTqV9qIsCnDbvMTniQwtL1AKdBSD9LUJAUP72HBCsn/JJoIfkfEsBmKl2xk7td1z96uqKetrt7w8m/Y68uMZv
# DATA Ltmf+N7+OpYx7vLfPfS6Ysis3SU7fjEemon797HsDAmhM9TXDS2zQzGd9h3n/ZKb9ZUhfcg85HT3peaMzv2avIkoRp1zP1g+yKR1
# DATA x7QQnlvynFeDb8rHrBOzh+osxp9zqFF/7G9qKIWAS26fvdhXbSWwjl9kxQq7FIlUNNmZPqP0aU9Yq/Jn6a7pmkar2aU4lFiiJomB
# DATA 8s9v5OSGWXEwoxM3wSmdVqJu9xKb8vxnydrmRsVZn6eIjsGopo+S743apwa44StJ5CRBKQTbYEGTTj+FUXSFgixwc4bQiExq8hdY
# DATA orXej87BtBc/0UHPkf6HR+va4tTems5CwXk6VhDzMOdG4w1fuPH0yDjVgoW4MjuG6S88+bXk2T/7yZYc3zGJ68Cdqo9jzcr25d6V
# DATA kTTfPiKwyr1CrWKmNRD6Wms339m47eK+zEfvTP6WCINvwLEDnAcP77oYb7sYOKc3ODpincSZ5ZuM+gmGUEaZZqiwb89AhnhYRTdw
# DATA LLSySPAv+IiKwqMrqfhYo15woFKdAw0boYdUOun3UDrMx4PhMOuQdoWbx9Sj/FeAwFTooqzyKwgiZceGEj4Pqpn0uiddcZjuD6S/
# DATA Z2k+OMSeLS2uXrvy6lXo0HF71DEPzs/P50OIBvlCOTvx0IULbAovmPXvM/Y8IW6bJa0nGCt7Py3vRfW7FM7Z3HXi3SSwqEGcZPyz
# DATA +4Pe5AQzBgj6ZpUDoNm1Hp3pDSgno/rnjTqsch1GUZcHBTV3MgzAy1uDftMGjezsiyd6v0PgeJRWXrLQHsMBHR+fpucOniSDgc7+
# DATA 6DzaDX59cJwBa3mWjmGHIfpyeuOdm9Xtt9Zv3SIl+GTUS6qH+TZFdzTqdfT77yFTjlO3VOc6KOcG2QRgTsjXfZEUfmJBpk2dMxTm
# DATA eNQllOerzIGOxq1hNuoOOnwWchsYM6QpASolYiwNMeCPsQtTTUAsGxRikSAEVHxraQC4xtJrNWT5X3CTsWfH8QnFdzTTK0vLJ/tc
# DATA m4L4gzne+Tsc5t2dG7iOZn+pHpqoDQv9dUpz8yzg8KjVzVHpfppU7yavvHLm4OidJ9WO8/Dmm+fBYq7MWsvlxfOyE6GXF8w1nxg5
# DATA OI3Xasu15Wq7N+z2s79hIIBGO1tcbV9ZXF7JrnUOOgeHV9tZ9urqldXlg/bKtWwpuwL05LX9dufatWvZq/vLh/uvvXawvLK8f7V9
# DATA dWV/eQlNZfOe26KJFWuM9T3ZlMT4A8cO/+JfHEmLphWG8OKnQMtPshPYM9UhRRTxuwyO5FgbkTBIh/uFv72uyT8Up+MXh9NCF8ar
# DATA r77Kr5C64V+LhQMq3iYGWrh60COg22o+R3+GeNn8abvEQiC3SCCUgil1SBwRRXVAosSP/nU07qGY73nu2u+ZgSuGUCz+kmJsVRS7
# DATA /yJwPot82lQsBTpGBa8RUvjaYgVDY88LEZ0Vb2gLDmwcZ+fXL4R90nhvMbGBHmr+jiHdHP7rKfOKaRTvN9+1EY4DZ/29OC0I1yjc
# DATA vcy1NM8uXeJvdxUfQ3uvMGygEYsZiFyBUyi9/b2i+sgZHnIOIed97NzFWI5ghZH7WIoe2ziD8GIX/fTTT9IMIdelceqRHmZoxH5Z
# DATA rn8zHux7XYUUCR/wcrmGCHOlUfN15SuVPeyOS6Pa4P03FhtL5XLtgGzipbJXAl4V0S+HylyZRWWWliOMxbLLWMgNgbQHjzjmjvJy
# DATA 6yqCYxFIQ601c3fuOaQ9ZCdc1kc2Cs4Kvy04Ffy2sVxbWqq9JldjwEV8987N9TfvfhcHdjLpjbtoV0eYkEXkKmTnpdcwAB17C+Sj
# DATA wUpF9Wd90hlOYyviXHBwRm5gVzlDDOHukQsj9b+uXyEYX0VmpIqT2qjjf80z8cms87+2NcJqXCXyOrMqooxfXjV+FjAdIHnGgVom
# DATA 60liZw5Tf+Jac4OYN47/spyYMU0JQ6SoJYysOuvkd/csdxBKz2Gd4kjSYKcQHcm5ZSI7MKmZ4q314jys8NJNh4/Wmhgj2csYK1M2
# DATA BzAPaltEI5HTShJ8A8Jr7nw0OKrnkyGuDiHpx7ocUm60R9VxHhT3FeuGkL2Crw8Go0ynaIh9juvoltqLszakDMU1jO2jvUDZ5WtP
# DATA 6S5g2B7rfTmUgtS+3VPgLsHICIqveEnGvRzPatEFb4EZFVEuettYqq0sAfEypCu2Pxemsd0xsNVpO40xidiz2tAhhhUgf7VOXfzu
# DATA qBBRpOmk7wXn7qK1zj4iF6zwwYMHqsIYvgL2cS8SE+ErWSOBaNF9ENl1xRCvPoyYpqV2jS9KuM//HFmyTF9n58kKEmWF2zKSUx15
# DATA SC+VFv7yq/ZTZVHmo0ieLJ5E4eEEobNh0xG/YlKm6II2Dk806whblyX7ycNTnouHp2F3Of9WI1HGknTwoJ91rJ6SO4VarPKcykBx
# DATA LLC55rujXh6mGJoKgH8hsdBOGnrmtLxJYcfi8uC+4bEHzP20w+tUsIMAKXcRYpf34QT+rOF/VkvlsheRFU1mrg7fVCmsHOE6nPHa
# DATA ALdN15LB5i4FXttk7bdjECtzkQ02iHmlHDPZDANPIzZcLPYWlNqSQrQFHGc49/5kA+x0a4xjilXmsXJh8y4sL7Yfs8XEcnXYSeZ0
# DATA Vg873RGi8JRMnIh8TuoWlGJyBOIscTpEPIt/+95Oy8l4gT+21m9u8F+U5sFO1IB/q/wLaZmckiSM+8xNhgHlbm5srd/YUb+CZBaV
# DATA WDYKfGiy4sAvJ4mNm4NJgZ+gEq3Timhh2Dnpgp5klLLAFLTSgwYuVtr1hhxxIh0AZoZ0L8hAS9qGPrqs9rp/nyEcb7uzELpZsbm4
# DATA aT5CN5tOaRowMnHhKvq43fMTEEh3ddPKOA1Two0RbdajmYLKWTAH4tqHSoEWsBooT7e8fEluEsRc5TtuxPzl0NYdpU2SbjAy0c2Z
# DATA u8CKB5BOuHn1GqEL74vkT7QcoC+UQ1GZ+i/gJev7yunsYSoQNgq4EQ2GPQAaR7krCnKoqdTqPjbH1KRqc+fOQkQ2jPHzU/1UvAQ7
# DATA 5/oQOwnaAy7jzKYh5wvFqAIqXVY0RL87i8LyxaCSdukZNCRRjYtLcquwbroo5/5wYvpsR28VhR1SSZO47KVmMvWiLmQbgsSP1mUX
# DATA dhD7ESldviBMAWuZdWJxEzzwS45F+KPEInxJrsQfRiOfKfiQxo6iSaIDD5V78QnlaLB33H4GKw/0tn04Rn6y3esNHoROeAoAOkZC
# DATA bJisQa+DYugDb1tzI2VHuVaiFrVHw7QWbGhbXt3sgaQBDlbfwauOVRa4RPxf2nUUJlNQaOeY6kYSadzOnYSbHOajsTD3mQmO2IxN
# DATA Pu+cRTL3xTYhQmP0BAHhpaae5PgZ/FMnz4mJJQmWnME5qdMBsOfAGmSd0m7phFcanZYxnFt+bg8mowP7wc0Mgy2InltPt95LJS04
# DATA RbZJhtp3qDmgoOQyrjYuy9E57d+W7hH/YXaw/LY2L87laNDDHKjpfrffEV0XsSSDvCYLLf1Zf+f22o272zutrTt3iIaTG4PWRUBv
# DATA jYsMqUO4chxSSlZCXbSqXomXuuVCxf2Ri86MTLyE+C1hD6hx2hAA6pmCJpcPuPpvJXcwtm18nMH/jTK8J5RTy7DX7oMoKqoBafGk
# DATA fZrsZ4gAmXVqyfr9DAR2lSxTKqSSFCDf3u/2CKFEsudxHiw+76TYgjuD7IdIbQncazwQmtbF8KQFlXGU3YN4jf7UnMQqS73Uizll
# DATA jBuWaowOY0jvpqYqp7gMGDquBAntZupDQqBLWqupKsCUjhTfhHvPPF3Zs2OZ5icB/PXynto/JGOAZLGz3mKZ5c7Wxvr2nPXldEyV
# DATA HxhXveQpxkZZD47tfcpATcXNCaipd63xgA+Uyq9uyhCnHnzYzVtzfesy906GOukVri36mKoHlFAzp0t/mUPI3YDre8ZUWiWFGx2I
# DATA 6m67eogA1Gcryxh97daGAAhSl/N4idi3+ArsqoXaC9ciPMX0S+9baxcxoQ/oQIy8o5EbsdMIhJ2M34XQK66F7zYf33fE/oly/Zuw
# DATA WWEtyKB4oz1c63Tkr5ujASEAbI6697u9DN3k9pwr1ONQDLdHXvdhXd5hAjpjXzSK324kZ5QnpT0s1ybDYTaizYdTh/Ed3YdQ89pm
# DATA SyUdbw+pNU8EwowTAaHRuZLhrnEBynARsDd84Ui/8B9z2dAv66qJJBZWI1Z8kVTU1NUnHwDLb2xM5/NTArsJmsriNqoXbgPq52HO
# DATA nDvYoRYlLy4Y9U8O+RNTQUNzy8ggx0+ZwcEtMBw0yLiAQr3YENKI9QtTk1pWsmjB0M7VwOvf+m0h2sJdy2m2iLiEKgQrzEeB2szt
# DATA lCvx8Pq9zqSGu9iqxq+n1u4fHEeyIWJ8i5MNKZkn+9rzTyRbJbsak2+NG5Ygqo3SBRUR5Tl1DngVYgsOoJHADipBnxqZOV7EA/kI
# DATA dh9GWnxqRYMob+oAjPKpeogz8DXIfzZp1ZypN26bqRWUnINemxUHEQ0FWTr4S2Vasj+1RJVSx7DWoYqLcqXbJYhIIHCN9RA3y7g9
# DATA OuJMp/yXrXK1itZGDIKT1tm+Vqd1m89/grtuqrJakNalwkPdi2IOx9KJiaoGivrXpFTSTJzc4o4sEoAM6Xnlj8sztE+Kr8Z7+uG4
# DATA xDe5yz7qlXajGYWzJvBOWhV6IGA31DbjJ0g/XFA6zblJ+7LzRexyZFq7AIHoMCoDbytBTaHvGnHesGSfLbMZ1VHlcu7pFSxgeeXZ
# DATA O3WSNTfhO3/iPFNS5LT0wEX1bUemohSbi5e8D1mSJT9EngFLYRHb6k6dBOkhTrAs9im1vNMGyL0cNBwHOS5UMhVEqP5emL4IVdLU
# DATA jG9T2UsLgYij9mijACY32KzmnES2bbkYL89SrkZOI+5MZpxVXXvxMz513tDZ8/mHcG09VonMkDXm+LGvCIPdnyi+EoTs05VGyY2E
# DATA l4b/4+nzulY2aRyaiW3yLqVxKQPrsI2ateNMUtniLiIVsr42yEYvf++mGx3y9JxqqafMrPwc/yyTxX/IvoC74qFnSGtFs+VxAhsq
# DATA lg8GmI2QhPfdCJmbcuHhZlK0uGnTOXfxo5dPQWl0PFc3kOM9pHo5g25r8ibYczgZ1kgLLmQbLdS5l5Xl+YzJSiNRuiZFk3ldhCKi
# DATA 3ybvoYaM2CLtuBV21crtmYp1RWr9TB1W1ecOaiPWBUwpnO0c0XQ72Tbuw532aKN/OMAbDl3javLbwldskZ06AzFUMtiW0GBcSTCf
# DATA J8i/NtziYNxG5Rp0hDLlSgnoXcsks1C1tPZPxzRji7h0WGUNY0RcuHJ5mLyeLC0ur166tEz7gpqBR1eTS+p5jATgGEXHJT0xSX7R
# DATA Nph1clKP5e3DLKEQLjs3E39RK+w5psfEjhicQ0wEgzlHHhZOEA0onE9V0GfYyMsPKIOpWJf0Gj3qT3qD/tE307CqvKjxfNge5Vlh
# DATA 25JonQolnA0Fbhe2T4P8Tspj0nGa5TrpHo0UT8ZiFHn1HIwtSaolLaFPX9Y+qeijgKvTouVsLusNsoIGDUzHwi+WFuF/0seXX375
# DATA TZyYhBPfsO61NzjqHsAuo83C0m/yYNQliKVufzygjUOADQghcR87Dd3IalDZgsNtkuBlX7XqkBwQrWwmiws6r6g6gwM45SX8a7D/
# DATA w6YaHnsKjj5IaaRdOKNN/xATNIhMi6e+zFTC1eA10zjsy+VmsuSipbY59TNrBKmKGsngrPPylRBcy+v2RONxDb8GKbW9D3LsZJyx
# DATA qJrWaillg20H2S/NDrrbp4PaD081AYgijBM2zN1IoyjH0otuzkKyYkz0Y0ZtS/SEwSPZ3OUpvdKbuB8jOFhP2Bupn3M2Mxq4/eh1
# DATA axcnVd4zRT2wyFxA1fRBSiiw1u2GI/Wp2xbzDOJ8li6x8jQ2jbbg5mlvo4LSVJKc5QftIVIA2GqdqDTmTpksXtTUbE3hNHj0u33N
# DATA xBtObdg+RdA0jxJJLyNQYPYkuAnmFxcRIQV51FwwUCLp5mdq9ZhOwJm0BlW0fDVu7k/pB163x5Nxt4cZD95vTfL2UaZWs3aI9qNv
# DATA Ozv0cnJ1tej6tdCp4HQcHnYPMNcXpsZ7n4gssFknDHvtHWib7kflT3Ury3VA55V7FY6Gv5HMARfYkCqzOXx5AuffgOGq/30rWX94
# DATA 0JvkVBgTUeMBGo6y+zjTSWfC3irq7OfsVYWcqLpA2C1rIZLcGrtccVaW7oL04X5KxJ0B/RpTN+PBMWyAEq2/dSbI2++vk8XB0tIS
# DATA m1IWB1cXI4kM2HDHrH3R1jPJv3Xp+Hnb72FSXMta1AYZsYsWGvmskly9cmXlakEuZ6E3VEtxiubClXwAMzYeTfq4Gp2CHNU8ozVc
# DATA mqxEDcXLmWmpNsnIVFBW6juE/XFcirzOa4f5af+gpMrBJPYHCvRTg0TBDaYdQYanMa7H0h+rbePQXvibPckt5Fa01hivMXQ7QSFU
# DATA DgqKT5TytSoe51Gs9E3aj1g5ms4R77tpv93YXKfn2WjkPxfup3tCWBFokm6jWYng0UelJQzpVMXf7/Z6VvGaBk/V3q38nCRDmWTC
# DATA A4Mi2kDo+CIGQPBT+EkXzrzi6Ekst8J1+gePPuwy3IKTka+Oki7JyxgQPQ3V2iYelDolPrded7rto/4AjvpBzsCkqjA0xYdr6erK
# DATA tdVyrZNRivR0Mj6sXsPIJ+xKDuwjJ/dNoy1iJX6LOuRAlXvQ7o5LCgJ/2aIfQisxXuvGYNJjzuoQBF9mlZFYEI9nj8HoG703TpYh
# DATA msbArwj5Nm5yTri79Ea7T0IHXDq9UzpY1t1zXTs7WEcEiDpFuXcUSB31JZSW9EZHrVMvA2qzyQ/kpCivZwwbsEYpujdstGdvVtrc
# DATA B6hrs/eGhe4/HOCuid9tBTvLfhWsofgf99vD/HhgHwrSkkL/J/2mmzCB82lwoWYBjbKB18aeKsM3ToiHyVoi+C1qW5y03wd5kS9M
# DATA BI6hHPDMuu3DvGF0K22HH02AXYK6DrLuEN1npL6DwXFGykI1tlqyBXNHoE/vZ9mQWeXIyvfap/BfIMODCaVS4ZEwYC4pmDFphE1c
# DATA DZiuGqjS3e3tVdilWJiwefNLqMNlOuVg++rOCLHQ6L3iV2Sp3zY6Akfr9yyx3YhFV45TbZvktib9PvFAgfHs3zWkuUY3/wpVqYXq
# DATA 568dO6FgKVnqWEoXI7rXT4oQingQtue4ZxQVHaxVmJShe9pWiD9RbpEUzSzw0UNho41b10u2Lle09y/mRILVe7ZvC1PwC8IYUCBb
# DATA USurN8ePpin4UzMTEZlASwGWM5qdMq3opLp8BkwxfrCrdJGwy2nK+aGrFndZ8qneSkbxi5MvCtkCtxquby/qTVA4q3+k/A4/n2P6
# DATA jB4nmETLORynqSPZZi2i6ZyzgEdzldRYQ2HGlm8JknuaG5G53xmCmE4SFQoUk25+THQwae/nSO162VGbUjZjkI1bmdnOdKExa1VH
# DATA +BS8TOFPktKEZclrye0M83LnD8iXh6glCPvo4uHLW1NufW2Xp4Eyp2EZ1WKvC71Y/zXMWeMY5Z9GF9ey6VxnZygE7PyK7GUCV0tJ
# DATA dwlS+sMZSPdxDZ46RaSMQl8qpY+8JHtodNQb7JfSS2nZ27Goy0MOC/MA9HDNSoEwq9IKOCQL562k3mi3DzcDQXnaRE7NF0Jo2n9M
# DATA nv8jeUf8AZ0hHofz+jR2aKaoFLVWAwcNa815v60RigqOJdQiDSOpb21TgKXoLRzwb6aY+XhHPH7+s+c/VWbCmOML7THaFOQs7RJk
# DATA bwJoQJ4sHiyWmoWp0jl6FmmfghiNnUK9yXTrkGky+M/yZypXiLO0HJVHmQJwHWUaEkCScdXoRnHsgyrqGHmV6DfOmWGeDmUpPDiC
# DATA nm4Fr6FypTuY5Ngv6zFQMlSrnAYnilhD5BhKpmbbJ4Hfx3XE/G5O1zsu3JIMVvxLugyP2DDpKu26R1k+9soyyFekdEGeIMVaXF09
# DATA J4ECq5x+0L2bkOD0Fd0jWEwGwOTEu0Bev2SvUbR8fyqEVWPl/hLhL4Ptjk6C1mRQICXF2xMyXh3e1R+O2gT6FXlcVYmizlkmVKvG
# DATA 88MZimnj7k/6nR7iMc7tGmn36qXZW7+OKhGe0sIZ/WdvWp6oSfma844wO/tUZZp+zInWrFsKXTjIlwAn1OXznj2iFARYzU/omVoG
# DATA C38UAT+posfolGaSyUvag8du4hOng/ENpk6obCWLDsOpwb9avEW9csweT52qf50rxZwzN7/S2Vpg0JS+AV4I/ZXLyN6EOgPbIK/p
# DATA ULK+nesTxUrSxwGfRhxJFxPbWoppdFVOhoMHKPcN8hzjxpC1OmiP2CzRzx5YlbGQYDldJpuT/R6wYMTyPDgeQAtK3FSmw3b/NBHd
# DATA C0Yd1CyNDtfSZchlC/EdWV9MpEAb12YsiKs3zERwr1guEPZnEqVjNUh5+JriXk1RfQ3SbNKf4juPugtM85SxyaDhWyAolIm0XDD9
# DATA pBvE9ir4605r6+ad27e+n3zAvxTnrh/cvvOdO7du3XnP3ZLjGPHValPTpJe52FeiWF+yTsv+kvUdpPNtgaQP0nNJLh1B5G8EkuSf
# DATA FB4kBvNhb3B6wpGkRVHQ3jcn7dH7JPinW6ri5P/58NfEiKjE9sanH8+aYtfggN3rC6iSwB6pkGQj8VlpR4udZnX6UdekrBNs29lN
# DATA VVPsCOOuhooHp4Td5o70Ezvga+VcRpwQPvCJFu/W0P+O72GaXI4NL0S3y2vtDuMB8QExh8gyTXO6abNudSpkMpeUnHcCIhVL/xW2
# DATA GvtSUJMx4RP5VdHiw8569i/keoarzakmPmYXtDCEGAv/D9gBiBv9EyXdWLeL+s5u38/+Rtgmkj1MvOgamHthN03o64Ag2d1Q2C97
# DATA e7Fa4Tpw05PDbfU1+ed9YgUcTm+MyZie0PKek+5RP7fC4Gk+L6MtJLFDv1CeIc6d1VFfkdpKBlzV5+jJdQ+fny4iXC8lJapzSGmR
# DATA KRkZXvs1saJYreMM0Id0gsUvEUHurZutlqikAHRLQqkvKSvlh6zwUeiVj8J2EeXyCRDwPKn22gFIkri6/xEKfopcAjQun9BYKonx
# DATA l6QUJ9g5SnSCwaEEdSkhRI9pO+EsPElUNrlnT2thgynvRYO/rr9BmeqpVMo56R6ZHc3+ingmFJ5gORzL/0lpZb4i4PafefEH5AUL
# DATA VYYVMpBaWBt28glvSz+WATZnWM8oOwJxB+WH+KD5tGIV5Gt70IkeOniYsPpYIRUkQ4qxIluj0Ho8WhNY0aoBBYof/L1ILJdBIqxE
# DATA oDs1YmN12M7zB4NRpzZ+SECOFnRYRaF8VRiYqyKzWBFhDv9AfC037sslbuzzE4qI+nRomCwnGD4gklSPFfTATJfwG2K0L7sh3EjR
# DATA VcMsvhYqUrwsjBlq4rr9o6aY0MqOGyoRZl+3wqmESM8A0oGdBR0P+Hc2bq1v4wwHzK4ZrnW5RKwjZHQnM7U7ZDbWymy414puFNcJ
# DATA 2AHy7inRpJO/7D0liHf7nezhjDvn+c8qSHV+nBiXdE22KPFGjJCn6Z6dwFT2MG1PRrpQYKuORQjEjI5xxzUHDt2pTS2YrslTJlA0
# DATA KH5tiTDKWmhe6MX3LIfUTMZxOKS44E88kYmmCgm60xNeRVOFw9YVoV7BWYd5fkTwwo8c3s1sCmJmCuotu4tcmMeVrlN1l1PNzIw5
# DATA WV1MGxa0kLrPOQB/z+fDZveumCcKJxSn49/cXYRX2twzISCenhruiDy7vcHZ5PCdAq8joiBH2awe/4avZ9rz/xQBmm4II3OUzbUn
# DATA pu8LC9Ham5iggXk3h79BgiYie4Ub8zg+c9LlBBt2Lbg76wHEC1zNNRFq5VSXdxsry+7NMvMMhzFZvP7R4ywLzDti0lcACZ10VqXW
# DATA BgjGcYHlnme/x5eVd3qszrmOuhl14SG3hmiBO9eJd7V5uD+yBsu/Kz6RRE0fknaKhpbQR09UPsBnT0OeUbXy7bDG1+ts1BJM4+ql
# DATA urDRuE8pwMflLaM5CJ89raA2Suvu+Kunzz5nzT5LTU+iWrmws8gIyXz8bg5+lPG4ZfcrIX4a48nJtgnRQ0/7I24Ep/JTKfkHHYfq
# DATA 5PcJ2dzfWALHE5FgHkPfPqO8WThwTpckIgRJImaWRCBUNnxg+5V2M6q9AzZBgQ88/7GShcT2TmpDzadYeTmFh1G0Is690MY03Aur
# DATA cggfTU4tOWyPyFn0iP6urY2OJtjUJr3RmiA4sc1WC3jwVqtsfYkieqstn5TSwTAbqTCjg+MB6kWags+KGI3EC6OycCDJMMajdj/H
# DATA hM4EEYo8TlXYbfrG/psBROEXBRKo5OrtEbHV5DJSlYD1qg1NxuDrBGyFfx8x/DoTt5TSDOXHVT5KkqW9e3hqPXBIFsKEBg8l+UPw
# DATA XDrPXZsMj1R2X0Qk7o6rVmp4TMyEWnXrkQKPr1opqNFYZXlNUIOiOvUeK1cs28diJK48uiaebmyoKh2wJ6vgtXQ+/lKNg986kzFG
# DATA hFK9lgYUx6y7yq7MKkblDBHdZdWqite9XlRABVQWFlAuSFObMTKjvZ09Xry4DQtGclorGt+vuLMnhL9a+J4Xvvi9bCzODja1L5j8
# DATA Ip9S00gcnDAIcnSUN1GpPnVssNOmdYzDU81qFJa0znTVidYuKG/OjVjLmumMntIuhM+qhL8CH7bJqtZMaVO3OBP31CYJhnrwp9eB
# DATA gLLVE0aVMduuKPHqnjXE3MuCOLMVyfyjK8AsD8WLQN8JFm/wKaWdnbNZhZb7ojOEl0lVAf6+QCVMs93NUThqf6CU7206eYpcGnNu
# DATA Q+dTPvfz9dLlrYMuLy3OJEJ0vZr9plIip6QUknRNukZ+O3ulLjTTmFKr+C2a1ozgKT77Upb+wdK5QXvBXzXNkRjAUL5qCtwv6CML
# DATA PNZENWu8ES+PvfWZClIW+xg9RKxDjNqj9PRlTzllfabNaT56OTW1gV1GzOjNtdvrt1obm+9ebd1e33nvztbbCrLJD7yOJZsXZBQh
# DATA jgY7Jtoty7Ok7OUAp4ThSYbp5XKHlWYpqpQStA3pu8kfzMJwtYfD8PBkslfa8SfoPaaQxuOLaLGTZhHRTbulwcDzkr+Y06sUpqPh
# DATA zoMyd/p1VZJgzefoscX0NMKtFdTo5wKJw934XfPX2zKqtfd7pKxDZIn5MMEIeczAXwEpWLt1y8UKcwyaKo8iicaMBGK/HhroM3LH
# DATA 9+HX9XHBKeP+mszQ0v9oRiQHXcDphMa1N6OIpifhHJAdBAOjJJA4ummj7DCamyA0zDeb6GoRyy05JzVwF9GZOzmTp7AjKAZESvHp
# DATA 6g/S6ZvTloDM9PKDFr7MODKjZjAzptbniykX2uwC51EEBCZ8Ygv4Hv5eHpSF2HpdnHNqrSLKDxU7MH2YMdHLulMi4SEXJBpThThL
# DATA ESDF7JgSVcwd9kUW0ZVarfS6OTQ2bsmLllzJeewSDKkm/ZBPzO04O4mYqUkttyYX8oD3eqk8z6BiWgJrjxbi2U8dotmHF7t4PGWA
# DATA fVbwRUteODfylEUtmuPpnfD1D7Z1iTlqpxsXoQMRRYFPY5QPStEBtkkCs12EKyLVzbfz6Ik0p31rBaeR9ecVz25l6Iz5zET/uJ/K
# DATA VgwTUJqOkFxdjhAwkYBbsQ1kY2k7JCNwn582tEoyawSeQzA7RXf7w8nYwdEhD6SGMb6iGMrOuA3H75FexnlKjpAzxHUK9aWYECuf
# DATA X9E2m6awcvJrUKm5dtBcR3Zqc3J659uuvsgx65gWqtfCc8sdcGDUqajVDVqMinUEpV8z7PuIZThjolxdqrUW9LzFzy9EUrTquDFt
# DATA 96hSpVncgpXKK0pGVVIM3Nwzxhroa6f3UEq3pPS0noY0hH7IlzO6ZfTrPhdWwUwhhMukisS25kVnUBJK+n3W1zX9VJe12vlBSq2p
# DATA tCEqJUek9+vxTFcoAMHAr8cd8ZD319ZEq1kbW3tvPmG58FrUVo6pW4RPLhQrTTuZmu/lZG38g2Hmw7lFRdSM/RIqrhq+lKFtS2EC
# DATA tXiTThfLF+mAsqzM2QeVhfvP3Y2Za+W0NXPJNPGcQ2cws2li+rHJYpdrjgfVyXU0v2LlUpvaB8ncZ9ZgFsMm+a/yU4NMAH/X2Jus
# DATA j/JDadHKJdEi+tpqWWdMYovLQZ0635qLTlrnRJhTXB2s8J55QJoxLPsLcumkROZh1J7uSE0cIehHaVhRuVadzaY/M13lIFkXY+i6
# DATA 9V4Hw125ElFEqtym+LMUUgA3s56mvrF0dsaOYHIGzJLIzEc67V3Ta0A9ryRObj6rmPO8HOiBZuX1A7GXcv5QuQfZPtrBS0P/5oDp
# DATA dBw07cujaNOzfTm8L9VFQ+9LczEQOuOofTlOJdicHtOaAqdgEVELr9DYC7sZul10soEKQ87qRvsD+11k70T3mf3QTthYiaRJLN4v
# DATA 4cLP3jR/hrvcrWIdwfE2MWycc4XOqGYOfuX6i3ELysfBio6Ylhyp6eb8UHUK0hMCmMflykjSymkGESqEqffmTcFn4xrQd1OzOHG+
# DATA 8qly8GxLRwzyLpblDhqLJbQrzsPVlDHHMbZmLA99aYuJQeKygOWemxlXqnNtf65SfqIZOaCndTgw+zz7jYl2IBfnP1Ks7Mfo0vx0
# DATA egaVIB2Avk9nSfZpI9jQkvIsdtnGb5LYB9F06OorJFwNythUMtxSWIoJvE7x3EK/+5L9qhyzcDSS7hDWBq1nte5QS4FaI4oEpwuE
# DATA z8IcKZokwjEO0ogGZiFV9V4BTLkkKsWETWGWpqIAMp8ZByp5n61D91ErxUFl0zDouQYr+KxY9UH+Whew2XqJmJXtuOEpSFM2sTes
# DATA G/o8XDLxeimmWkKBpNxaIHFalcyWHhcWoN0WbaVWi4bfauEmbbVkApyoT/bms3O4hnBeiLpGaFyNaUy6OuP/9vyncHg/5cipAtfQ
# DATA mXFE1BxQJuTtm8j+M1SJBZZG0GPbp/k4O1l/2B2XlpxBlEz+2UrydnYqf2GSAflTZ6olnKe/3b5z+yYBufk5a7+VbJAqk5K2dfsH
# DATA vUlH4WhSJra8kfQJt4XGn4yyHzJsFUdyUlD3pNdLsIHaNzx9teTZv5t47+c/Z9AnAeHRYWcVFwfqZxwvb9FljkBz0xU+/xniFV5o
# DATA Nf7q/1f/g8O138OrFk5PbXj6jbSBSCtXV1fpX/if/+/i1ZUV/Tc9X1paXFr9q2TxLzEBEwzKgub/6n/N/7388st4foAoshOGChen
# DATA 8GyV7ZF1010Eoh1lvaydI3QeoxIs1ZZrry3XFhZ2jjHuwy5ICX+T8TFcDwRRKkGFBCzdPcIkN8dZb0ixi8eUGfx+hm8Hk6PjBSqk
# DATA 5elk58ZmlZG5D7M2It8R1464CqaPaFzAp8fAS0LvMoxGQn+DTg36lo0IsqEDN+k+3qCI3tgfaCeSA/tuIBjwh9nBhNFkEI0RWVBG
# DATA xl1AdPZZN1FANtKdWeM5hrvI7nT6FyI0TkznwQ/z/4Dz/+rVK0v++V9eXPmv8/+X+F86yTPhq9PrCwtwEPJxcpZsjrr5SftGr0ta
# DATA HP6VnFMQHB3rUvo3Q3pYP6Ayafm6fPvDB2O7GHIhD7J9tsSVdQvbN+5sUrq9O5TaldDB/z4r7XKqvJxOTkPlmPBjCPIGAokCTyqB
# DATA PCrDXhBHJe/zhsQ3FBdADh+q2cMeHk76DPc0yiY53o6l0eBBWRIDCl4rPEn++q/xn5rkTXTwNeyGKFIqhdJG3YmfgYAJE7Q2pk/7
# DATA yEp98EHivHidUmvfRE69XA6+zw9AFshrQFePELACKuE5VU8++MBhxef65nKypEYlRYUxzN1oxwZnZXI6JTUhy3haoq+T5uvRquh3
# DATA GWb6fGGhjYgsiZ5xkA7vd1EEKfHuqlB6I5UcWK0BKrdfqv9gd7H6Wrt6uHd27byq/149r67qHyvw4tpr7f0954n6e2n5/JV6bZzl
# DATA 4xK2gvOPOYCsicPcO4NDlZr4JdYMYzKgFAvzYzV3305WlsuISQ07A9dNAIM3+iSvq3uKLxj4rgOHptvGPIXXFUIr7BveS9N3kl1e
# DATA +SCjMIWunglPW6097O7gictriKN4t9/90QTEveQB3oMNON403vPkXBqv15OtLJ9A25R6M2nThV0lUUzhOFaUSxU2R3v0VOX+w2wm
# DATA OJwB4t+OsvuDA7lHD5NR9+h4nNf0sukOwzZ7SZ8v9bSsVpgm359KUWIlREuSg+N2/yjrXFdGfeIGdBYxB6SD4zt4qJy2qgfLibU3
# DATA zQzCghZMIeHz4/QhLWpYPeS9iWtWSdSpbZhDi/+p9QcPShhptrSYXEpWrl6B/167ukr3HHpE09FoJLu1Wo0PkAR5OmuzgyzUoNdJ
# DATA jkZtGA6LZSD5w8iHA8zGg5mxEblzAmwTrANh1WuEzxqsLbIUqrYBp/Ru4+5pH2igT0IzdxYZebAu7dPxqUpA3x0JGxRbUPX3XMTD
# DATA mkdeiYLZV7oK3rtnOOfnFVqJM5k9a/LOz51lFmINV1INOc7SmSwZ3HkjXLYGEV7EyephoOva5oalFey2YTHfQevcYW8wGBEB5a3Q
# DATA WaMEYog6T2nbl2gx9YfQnQIK/0ZyhiipbbSNNDCtQHaewIaCgkFL6uOwofNycl6x3KCRCFXgTLd7RwM4sMcnMJK3ttH/iPbQFCL7
# DATA ncFog8lSlNwizHS/Q7pGm/IGD9WBOui1uyf5dRswH7rFTxF3GlaBfVxMFaapM919PA4ygD0YAByFAwQthKrql5K1pNM9PGQ8brLW
# DATA EO4ykJz3Yccbsorpw3IgY3gW1RauJZfqybljIZW+wdblv8gRg+9y3Av4Qq4AeU90s2nfA9YNSOfrz3krWY0658XQ/6knxyb9ivJj
# DATA XQ17NPrE2PPiMD5lnfwtuJytevQdbWo7D0/ijPuddit3gNjHGpsHKMdfZwJLA0RaAci3R0f3OWN6E/NNqPnheeHaEbwTzg2wIWfu
# DATA pozM5IA5SzQVTTBhSYl53jdqXNW7rBl9o8bs7hu1fNhDua6WImZ68sYbmILu9WbyKp7x0HLTaQ/HmHUc92NJ88aE9tYeDuukcuch
# DATA 5nXFWMtH1eFRWq5xbzaPyqWzqNkCBtFnuMtt2pgNPU9wEdZuru2svbm2vd66u3WrAhL+w0ayXJlRzw5DyL/T7QFv3ADS01pE4O9u
# DATA p5d5r1b4VVDfOVKl/OA4O2nzyKH1UlG3yrU8Q2zqzfaoDVuKATboW1hamN6UIrsPkKa5LSEFxZR0sNuBG4gA31DTtjxTkrW2t6qi
# DATA MS6MoM+B3BQHNWB4ukhmun/PjA6ySMiKMHlL7HGl4YEol+TZNEJsz5NxWtm+++b2ja2NzZ2NO7dbO3feXr/dunt346ZbfG1zUxxb
# DATA KkGKjinVba3fhS5TpUYBWkOOosQcF5wjL7cI6+r5rQTTW5/SlKoDSMcMqGst46ksAuF+9jk+IkRP9DnRqCg/sXCQyKD2BeUWNzgj
# DATA AWZKXGv8q2e/JptcHC3UR7iqUdydmruH3fEN8hBJluBaskYqyJEyViHEr5DDJR2nEks7fMLxah9wUrwzswUqsd1QUXLy+fWFv4D+
# DATA p2VO/59VFTxd/7N05eqqr/9dWX71v/Q/fyn97ybxUWbtlVc45SVCNSucW5IoAvWJI2VlHZDAKHmlWIGQUl5dVb9QEaT+HuQLlDkA
# DATA fd963X1lNkJfElVklKm/0Pyn/9YJZNSTcXYyRPmOK5yM4Era57BXVSs6BOFlvaCr5igWgf1gF0Ty/iYPfdbgHnbmgaNV6LPm9+03
# DATA b9258XbZ5ONE1NkOJ+PsIBaEJGHjjJyW3ZHx+wmjFtH7+b2X2svCqMRCte3WxvbW+ndLNgK8Awmv8t5iQqdYhiNjTCylG7ffXbu1
# DATA cVNuFcRNcTHRPGhkhsJTDSFbLCkYzhZpquACz+BpqXwexahffPXV8qwemZ603sHb6s311ubWxrtrO+tOIgW6mmRCTQKrK34CK+1g
# DATA uuAEPvDK03+d/Gn0RLZItLCTmMhyGaC35KpAS9HTH4QLMWMRVAYW3q61wJ1WOq22MXtdMeSzkv21d0xhd01J1WMOK5XsIDIC9RsH
# DATA sby4eo1Ct+/do2RcdlkMoh2MOqWDMurDVvCR/AQufWn5VY4etb8qzzMdHN1N3BSVFs8Q26+LAjylIygRUFx56BihJpOxvHxAMZIo
# DATA fTxAO3eSzGbp7NIlcU5QDlcUART6W50HJ9dUJ3P9AsmT4rMFlGftlpqr22vvrm3cWnvTOcYqwJ2Dpu1Wb/Ob7WyMCpzcbv+2FxXv
# DATA 16bTShB5sOFDdXM4dHwmJKKUHg9yUsjvj7odgnJI++hrW3ZyRlAbrBD1ewtP2Wkbk53gqca07f5Mq/7Fci6lu2vVv2tX/x5zIJg/
# DATA W7XqHtAv2KjnKSv2LjTpgjxQMPlmeyYpOmw26pQnQCOWaohY2aLkZKV+2K5wejJkgZDf37yzRW7sDMKh/ddtzyKrff0n5tyhftjn
# DATA mAOkCS9A+qheUV1wn0IV6lY1pEEdQ3hTI8nNXm+ojGClCJ5AkxksiluB5gCe4W+lm1O/FbKs+v2jScZ5tPDH4ah9RMyHLgxXrm6V
# DATA ENW5NXqJlz/QhsUXITnuwF5qqrHoSHzZbdPqfmtnZ3Nbat5a/9/ubmyt30ydW0frbEdmW1dU1UDpN7fuvLmOZAzYLNZbqITjIEys
# DATA TcbHg5HIpI0kfRMEaiAzBCXoi3/vrb273lrb3OCbBsQLChiIltIzIfC17yF8rd7BrJiSXuym36uC9PKgPepkHfyL3LxSOE+1Rfh/
# DATA S+n1eMnN0QCo9V6iZxWlJU9riVudGDRsj8fe3qcVJQl9Df++wVB3PUQbqOg8oTlrUBGyggU0+q5G/8Vy11CrChK5Ug2Jao2U63mm
# DATA 9WuHGRKOGXMkcONAPmWgmPxAHPVTEn1hU6Iuut1rcDf4B2vhyLClGq4N3lf2JNk/HCPVPsAOsF4B1a7I5DUXEaJm0n8/b+7u4Qsk
# DATA w9ztEg+H3pJFRlW/P+icwmTi55eb9FpMWde7hyV8+vrqJcqHhP8pnzmTdj3SL1Ux9Oyc+1IbYgLbNyeosK0hf16i5yAMn+tpJney
# DATA JnmRcZZ0KQ5vD4AP5orKtfGA9VrEzQEzZ6aLfTs/+EBpaun3S81mOiDLMlnquFBNL6lXWr+wPotOvTXEBX1m3SrgxbnKJJGcHfTg
# DATA DKrNR/sRx36+UKLNXSo3X9ebWRm7m7xsRNnr7WG3zsbwujaGl6/DwEvSf/VUuW7iCEQ1XY4MQGMFXVfNigE8bLXIVG59C9XnzbXR
# DATA qH1a6+b0ryBS5OU3lGFd/q3Jv/AtdP4l9yOspxzrrt0kfIbldhf33mCN+Nw9rqeXKVQ3u7u1cUOFpqjKRLsOBKdcKmuVFayLr6+y
# DATA dEnsw2jB+2hs+0cIZam1U1jqK3ZV5GQFn/HTqGaKLodKAmUIHhPz83BWMNaFmQYIxd/GC6bkY57uC6bMV1s1l64jlSH/JRIZoMB+
# DATA VpK4GCMHiAAjlw7QFQ7FrygHK2GJiiWoUMiQNmwJgx5Nuyw317673tp4B/8b8lMkWivRv7aToWDfHp3eVIFGJQaZwWTFKq8m7Qga
# DATA cpVF8MNBDwi0k19DhfDxq7JAAyiVGEYdmg4LY8YqUEp/kEbug6bNPrGONHL/UilHjRpj2UuyEk4ashdh3IP0OGQLi1ReLIuw+O9z
# DATA 2fKnxfr/v+29e3Nb15Un2n/zUxzL8RyAAsCHHnbgoB2KgmV2JJJDUnHcIIICCZBEDAIIDiiJoTkVO9PT6Uoqqem6f9yaqu6uvvfW
# DATA /Vtx7NixY+crUN9o9nrs9z4HBxTtTmeIxCJwHvu59tprr8dv0YNcts4kG0q9hcSl8+E2EWKtu4/pxCHis8xpCNCNevCkqCizAUU2
# DATA JfAkPA7/oqjk4AR5nvYEbTJMUIVg9UQcaMTEjguqI/q0UszXeM51UC4TjGu5PBKnDzzqdBnm1YRjpFakx6SkjQFeFxOKBBbrQeAl
# DATA FxwL6UuuXMVNp3IjR/O2+uo6j6ctWaD6ldXV+vZ2622xYkG8pRyheE4ntgN6Qo1chJl60pgP1yhY1hbtteJ9wY+7HdCxP4ETvRwT
# DATA 0j6+GSVH7TF5f0SUrkhwoFMjBzNwP8NRnRK2wQliTmdqDUOKcQZEO5CKneGF8B1a/HHV6FkcWPfiAezw+ZzMPARl6UYBy8Gsc0lB
# DATA xs1RM0wsb3yX+00wZhL/JFjQcHIEyRlSyrHzr/FZvhThSzrFkzkwFSgJcmPIQ/4rKqmvHCsLlAVbwQCJBGFzFuNUicE4Oz+XOwh1
# DATA qOok0W1Y4WhwYDibn5esOBTGxnlTA5FspWh+nqbvPHBYNoZOoxuaBRNky1mMDlOi6ZKgY+i7+A1/zkuRRzYlphm9VbrnRnHNbDXf
# DATA b1ECw+lLUOyXUg/xCELcH69vP94E9YA6a/qaIMjaZYLFKSDEkoWCiJF0IWVPScPCy1dNsvADqig1F2wNJD1TT0Grg5pCufwRPFlv
# DATA 4IAvbGl5oEGmnkltSkaN8mYDwrxkzXqzoutWA16pOfwn53Cvbqy//XBtdScwzOboYiTbmdjbJqDo6AtaoZztVH1VvmOMe3syaQP3
# DATA AlgSnzIQcz+WyS/tbNnGOMhCeAjsnsmbfjvPswLVjIaBA20BSsaDnng3KTTmdZ0wyMWit5pVFzAcjJ+2HEYQ8oj4Q9PKuYcMv4B3
# DATA StIHkCMDq3M291LESenTmDIN3iLmAtKpor2qsnf3NlsO8L1GTJEOkFjPsShQNgnyPkSlGb9APKGZIitSm6DOknwB13bTK47z935r
# DATA /v8c9XnlYUDZ9t/l5duv33bsv8u3r/3/vzX77/bpYF+cvQdgLITgFPK0sT2Ph+PeYQ9TK7fNHEfkgqcTMaB8hQIfZpZ6NjGsu3yF
# DATA c+RKY+zB/mDSlz8AVlO8IX+qaOArtSHDgf8y1uIf1N8DBaUf+z63sr299mD9UX19ByMfUBCBREXj+MeFt6rk7tGIdifNm8W3vNfx
# DATA xnytMv+dGPhY5RFY9Pb77SSJ7uNypK1G7zoqRYUYF2KIg+H4GJyRmGOl2vp48zWP4cQa2cpHb0d/G91ZWia/SnbKgoTRu8nu7mtv
# DATA vbr7bHGxvPts6WD32esHzZhZmGfFM5seU0dbrFrn7dExIzCPNuwRdMU3Rhhx0alK+Zy2BAbPIXMBQrxEt2/fCponZu8gvEk9VIVU
# DATA SA9ViHudQTtW+0mx0ofEwWyatk7nVkA8fy1AcVZUsCYOA48I6MPftvO2HlQCQBNYF1h976A1N67EcsCwf+IS/BUd61BeO3CJhByV
# DATA mJtbf0ODn5OXDlTU/X7ByUwuVsziM+kNe/MD+CbWTQzQX+NJkY8SY9UCwxHTKx3RW/waGmz3EzXxV7T63V06l3eKb+Wq7xJUz9ll
# DATA pa2qUS0vNSUZU6pBOZBouULql/fkvPSlqwpMy+1FmpZKLA9X8JuOgDprndX/Be74SvnvRWcrrf9Wbt4Ulxbca8V5GnZIKDh7T1mA
# DATA Qyoho4jhcCNdakYUNGLJbWYCXqzc5GaBBLt8ttS4M8AI4EqeNovT0crbcGTfeScOLL+rcAPiNQrwO+vDyduA/+MsVfCu4ZGohhxY
# DATA LfAa7Ms36l9UmN3BaHH5djRPf4y7A4Acg9lY8lNq66dm9x1aXg4ezPLNL+b+bE/ars+Q0YWb0VLRXGzweNHu5uVoi+cTyhOL4fuO
# DATA RASLow/6Q/JMsZeD9FWpqIBnYKzvx1O81d7dkkS5ulVf2ZlGsSV55kijr/bNFPoKuKWlEpsipZebRU+NjbIkxNDsv891lvga9K1V
# DATA /5HorvF7/Z6nEr0H7/YGh2sbzhJNad/jzfsrO/XWvcfb71maTvnKaa/b7zDf49k251Z6JSFUB7gkJQUkxkzHJEWahOWiU/BhRiYC
# DATA 1CddCaYa0A+lZCdMH/b1jZ3Wo5X1lQdKdaT0hRnp5012ra77PFvfshi3rsF6JgxhOAvFgPyF2etD8Kc0G4goZTxjA6fNmezRVDBB
# DATA wYwRJKWOpeh7NWQdeLMIv5bupoknTlksoMPmHRBcaINGR6Wl0tLyG8pRyfa8wmpDFRqVcX/Tms63sfFvXJJeSAdfi870tMrMk1US
# DATA BPwbhliA8I/ncxpuEMs6V+odaiLlCMXGmuIvsk2zeHrG3QSUOJLBWBTApLFQcVPwTCqmJeXxoBcC3skew9WNR5sb247aNsBZ/NMd
# DATA 63Epckaq54tBdd+M1WtxCKazAYMF+jrcxuwh0jfp95xrSlDEGcxYErS8YI+QxF2bJe449FzIoOgkXGUbb0vSpJW9RN4gW2mjGarK
# DATA 8prlcoLYYG5NDfXDLhcGhVBA0P2OnwmXFaDnAr7bIAD6pqPuxXtS3Y3HCLziW3loTmUVTbki5AVLEMJnQRK6tXw5fiAFIA0IytyT
# DATA B5OpSFoKRRvwtE+LTak1cOX2EgdwzBWWkWvi+KNuWitpMDASjbvoOeModYvWBsaFpNcioeX4wYY4z4FXCZ8Sa4KbLRUbS03L+Vxi
# DATA xzWqcPgDT8Ub4rkb8Q2Djn56MkTRgB5cNDMWdeRl7EgBnyxJkZW0672+ehWeFwJtVTWBXaUhWnGR1SuxyVbg3vciPFYWsCR5jIQf
# DATA Zgr7+NW4mJux2IdDc+SomUtVUW8zoLCQj4EyCgdV7IOoS3tVKp8wohHv1ZaKOPjGWJtOWkxWMglNYRoZak8XbIEmR1oz/tbVtOfX
# DATA p1FpCC0xDaeaJFRqae3PKj2qvBXst48OLDJbs1U7b2W6vArZIz1k6GyGTWdKIY+ZTvUhA2wGPzf8SmzTbAijFLSvqICGOsMYo3Ic
# DATA 6JmGeKOpPZXM5FDW/i7fcpWoczNu60yKsjLSJqJegyXnwy7qA1nHXeGsIMW5MF1w0nOLPIzaqDgJjqByj0gFIyBO7MWgq8W8c06d
# DATA SB4VKoL4geSoEsaR+MJefNxLEvT3sRbTWYydFSIcd1ocVCh0UVzilh11n8kKZPpcer7XOZfrUNsdOGyFMD1qGALASFpwEuKzBh6c
# DATA 9GlBn1H9Q7N1VklZ3RxWoI5kOv8OIZvVZmAUJv+kTvhr3xhAqsHTuZjCHBZimKuT7oQv4jFJTgE6SRFS7Zacg/OQtoXebfhPN6E4
# DATA alBDz2Mzv8T4zsr6g3qIsesVJSunNlN2OOeaT32WuHs87ACuXEfL/5dmp1ms1ElpyeLsXJpjTAZzvKRUayJC89tBQpoq6c7EpF1R
# DATA OIsXh/ixPDumiNTpTU/fKdP7UhkNRwVRvRsq5EnNQW8/vzzcKKQckvq8yojoOiBRId577FOAB8bOyfEoUS5v3UECzkTtZL/XI8U3
# DATA ROkBSEltWeakz+G2yBUgM4fx34tjz0EhtJHiGnjFPkmQ9KIEPUNUZvsfVJYyjanUxw00CzvZw6AcLM2be1r1zuNAZmJIasrwx2/P
# DATA ZVGS4iOX6hC3G/6oMBxwyeWpEX+8RoVmDdy4oAi1I79CJ2a/Usnb1NnZes898cun82wsKpOcVCjShWSB9YPiDBlKLVOGjoGZHJ3j
# DATA bxeKsJtbDaFybM0dXXs5lS6XS1lAQEVcWxy+DrAjlPkkIY1QimONzud23B70DkAK4Uxv2sOwYTUvmLxNJubCi7Awn+HUc2o4TCVq
# DATA 6kGC+5bjx6sTwjmSmFFQ0RSZclVy7gns2NqS2ua6g5NjBDstSKLRQ9d0MtFN0AXaUHz42nVdQUFvusVwRQGR1SCfkAkQZxboyOh3
# DATA eIHOIosYlaaMZ0odYcoqhGmCAb25dE+jMJdduh7M6W/yVMnsg7beUhox2km3jl8hDtCbQ0kdY3BDT4TczGXOOlWEymRwrmqarOCM
# DATA fPZGj7bckwGp+udm39hDY5t7crRx1WCq6hgwb50X/jqQwC3/v+PeIeP7XakLYLb/362lW6/fcfFflpbvXPv/fRufV19ZOEnGC3u9
# DATA wQIETYxOJ0fDwS2IEtsYTcqCTXBOYwgdbQ80XKaHS2pBRwIWp+MVyO507fEh+tvNKa/A0Sl544EmA1au9MSTvymQ92dwGnxpN0AP
# DATA PgYyFUgkGfDym+4XaHoRzl06gVsQiqbTpSEVO5qO8SdO12/vCbbnIyGsMgCyVqU9xCetmC/TaksFKatxhQKW5KlQpmepgFe2mMiW
# DATA eJWAFiRgGdzNXYzxqj4LT3lVhkroVz1bsqmD5vh+o4s1CPq3wEiO2mPEI1lWeCR4xYQkERdgT9Rp++SRVnbZPuGm2wMUeoOZ+cZK
# DATA esPdcW270/EouO5ieuXS4JRzkulESlYnhtNgu0XJHnplE2YDkPhFgylN2HQ9Y1Sk3WffUKbVDLUaN6mmUsNxZ2v8txSKuVPG+Rqr
# DATA 4zCY6rFYmTVYheYJpihxcmQ4TbvfE2JSoheaG3SWcEQlBl5eGiyFLqtYWhlO8VLLWWphMbEQ6qql/yglGZLRDvqsM1+QvWHEEOq8
# DATA NHZCLJTzxP31bQBZMR7x8XCysFhK03v2DjvFcvZNDSU7A3+gt5rq9C9Vy5TIj5zWLado61RzFS7IqaAnZw7oyfm3C3qSw5GQrhV0
# DATA 00u2szITVUm7SoNJ8PbtW06Ha9rvGofqjcViuvVEZSpK4RY0f5QlcTKkTN0F/NcgKVCYPREjAIzaXq0lDuPOxs0pBe9jLdRyDneo
# DATA 2YRkL5FQwCcSpWKdMmgixVKtjUMccVGLzqz6ROMwOo3WNQe7yTBbDj4QNb69tbG+06qv39fJ+NCM+wTbKV4rnrstGnCVXpuUjQxE
# DATA upYRJYj2h8uzwTkn6DDp8nhfgqMC2ryQzDAov2C1k6p5NbqPLENioiXs+9XeHw+TJMIMBSrYW4WwTYYIeL6PvpWY+ZML+wnA8MMt
# DATA +QrH2hIGgbhOQTB7XRB8yZezQ/jo7eO93uHJ8CThuFyOok3YkxnekhpKczAgQB5v4PPGtRrTIwW8hw/HDMlfMGLxC0Y5M89Z2gfb
# DATA h9TUICcGd2PlOGO5qZLNRDcqMG8hK4sKPNYLXtKyGt2MhXUQRiWwXa9VL5iHuj1h7hOOCfXU33qVielSyFeqEmBdAJr1JB27K8i6
# DATA 1cK0+siepRJOPfE4ZWKwyhrZpAnvvwVpACy/e7FaTvoTrQRMugSsKJqpjdQavY7MaFyLmUAPcEFzCDZrmGHQkjq/j2Daqqjh0wEa
# DATA /LDIypgfqpJLzWKT8jwe7Y8rveFCfzgBP+oFHS7swcFYTi7GIBApQ11TZnbcFQJIj89RdqMWqFHlJeX5U7X7gpo09boSEfxGWiHP
# DATA /u3z6dQHheffP9FtTP9w9cx6iqfS/aR7DA5qoTOsE0Fe8MAHJB6BPDeqCypwngLJoQ7fOCzvwERCDTy8QMCumyGoTjsd3BSdVQbE
# DATA L9WqUJrl8cDeGPQURjPX+oL/dNpYcVX2KKP5ReUFTlAhEGwsxG7Ic4nSSM3A3RA/3TUpLhUa88ZLTTKE1Sh2fL89gixireHJZHQi
# DATA L04Id6q29MaiYprcT+oWKEL1ABmpRTnGn8Rf60wBVRu2NqBhmYMpikd4imSMTPh6gvIvA6EkkyH9RDgUCYaCEC/nYHdh6BTD25QS
# DATA z6DvF7aasjNivJMBxNNtJwTcX7ATHsWQ3+1k/ygyTgyQEPLFzy8+Bpyk6OLrFx+9+BCzSELSyY9f/AJyQkYXH8uMkrEDNQ8u9O8P
# DATA BKuIDvpt7DEjOH2ImXxZ6uCXJfQTAjN9gtX+4eJzgG+iWpxElH5dkCkE3G+GAHsy6EHGYlGhAQ8VXXwm3v8zprf8JwAx98tYbQ8Y
# DATA YhRAjKSMww3ttLvHaB6L+QLCWZn4U5+GymQe0WZXJ0PVg+9/gamPf46JNz8CtCsxMuF8n+JGYKCLzswqakS7LBAjZSgk+idDBlGA
# DATA IEu6pY7DvYEkInkJCI3huEzwLTkAn6c19TeRSToXz2M3R6g8UPhZZgsH8cX/ogzQYjg+uXguayucqSV3XmRy+QwRvqBhv8RM0c8B
# DATA GL9ErfokOvOW73kVLkL/zyuRmYaaAe0FVf9KFAgvAzIYJDx98ZHtjKsXl2AWmkuhkwgwnAJh9KCKxXTN8mJBfEgZx1krFBQChl5f
# DATA g4fl6efag/0j+8TIow2zW4DhfY5ZYyGz9u+no6OlELqlQmu4/jIjq0ky7tnmjqQHw6A1HAs7gKTYNEdBPSp1aDK0EW4UipapzlOv
# DATA 2d3/v620t39UHOilBoKpQ0FalSLZHUazonVfZhVOUO/p7IoOKzEK0URDCnSthxXbHWTpxuFAoCc5HARxOUZX1kZcPuA34V6x2ZRY
# DATA IWy9oDilFlkDGRoLlYV8iQy8LfJCVFmwOddpaH8WlfW73VGNkLnhq0axMheJNjyEsixAJJ3+NZcKVK1bzwuJZC0OUzILfyQteDpe
# DATA yQ/RghXmLVaUnvhZNWP6SXWpakl8Lo1nBk9h6pSaz1yKc2lBNra0RATDEGjxPJGkFD7K5cGwjKqBEaYrUNcAIgz5EOZzpcsH4JqI
# DATA exZ7iMAMg9jlGiscMW7O8c2zXLOd0Bs866Su2X8WK/V3vDhpk7RXayChSR6BZc7ExEcuqsm8WKFcB7Cb2mj40yDmLa9YsNhVOoLi
# DATA 4Qt7tRVdlXkAQI2/Nq1HG5xpvimPVNZddPWL9056fRB+tLuffntGODBbg+cCgk2HaNMVk5Za1ukU3LeU9lByb1hRxzqpwi5DtjFR
# DATA fuAUeD5nuW/hRBo8quh7biG8JeimpdkUMw9Ky2nlZLKPU34AVwrxa++9dvxaZ+e1d1579Nr235NvW9Drq1F9gxVNM7hmIeJDJD3C
# DATA wCGLolBxrdE4sksFjR4JGEYQa3BMSpEFrV+VixCiks1gzmqkSO18zvcIwcaVVAuKc1mOZNRuIn3pTJbvTWmusN+lX8zvpNbGGil1
# DATA 1Rgtuw4jeZ65+J62k9aY4DlFgVoFJnE9jVwJ6mDewlAFh8nSKa5cbtMBrVz+6UkP0+eq8ZbM0g1qMsvVjE83IMDYLcRMfXI0SzKY
# DATA s6lRsftrIYymwpZyQAZbJwZPCERM+5QbSSR0+5Ube6dkpDwwcGGlkOutUjb3m/iWrDVoVR3nZbMxJuSsj5VpNsdBy0zxi0whGNuN
# DATA ShebZj0J4MOGTCCOw6os1VXEBBl4I1hi04wl6IjhHvXb+4KJAWBS/J3vON5+ufqe0jQz/5UJjhwYc9KlKmxknldDQVNNV/VoQYPs
# DATA NDTz1alurcZYOXxFFRLAMPGW2hRJ3lNlpcjpASWeFsN1ktDmVLlN8hc5NN44QA96kxY3WnJwY2ppiHzJvRiaWRM+0Bk3NGyIp54E
# DATA xdSSLZRjM4reIU8V9Gq0PRmORoiSdiiRaBO6VIlWIsm8MJFWLxFt5uyyaFkSZ/EIQWulO5UYwWdoAr5/r+LNLTVaadxQ7u10JScX
# DATA P6QMFYAhnheUUe5QALHJVFHP2qDX0eMGDnD+JmAud+N13++0hboaCPop3F0shgO2A7uS6tol9yWriivditwtj0bszA+/Ouq2+xi9
# DATA nb1LvYOPmVfgkZMk7M6cb8cjQyI3ANS1xLdiunLq2hPSyk8z36DDNpl8AC8ufdvwNgwtYGMZyFWnO/Xy4elflGYVjkGsW0VwfVBy
# DATA fAXKPdJ+fc1nrM9QtZcrn+QUlUkctlXuiaX7fmia5NzXxNocyFHHgLzM+ZMzTyr2jji3kbJc8KFO2qQ5g/TvU4+TOjfBi1+CrjEy
# DATA NaMXX7z4RXTxezhz4iXORRAcAVSAFJbzoK0HVFcfodb4y4uvQVsJiuM/gcr4a1SXf8Id+O1MM5OimcjBvsN7cKvfPoUMHqScuXqd
# DATA CnOO+Xl5ttBb9NscuBLq0rkt1Piig6n1wu+WX05KnIAsgqFo1bZLm2z+LVWj8tpBO85x4z9wxyJvf1IUwtGyoCC3xglmDpLOypWV
# DATA 8eEJsLNNvFOQRk7R91qrJbaNVqtovAkmxlabXynESstPMP+gDqkBmST7Q04EkAhxRVrMUF8p5QjSenb7HdJyUtgWiU9sloVfZPUj
# DATA GxtrvgjrBs1x0s6OLDZWAU5lOKLAT5kTBi3PKDahfQ4TsJyM+6bGL9i9MioOsJUZg1AuY9gMRP+djro1lTAMDYo1+Q7+gbcSfaqE
# DATA XxXDOCk4qRq7NJmZ3sFhKZnuERYHwIfI6Uvs5o50hzcN67ftN4EULY9R4TbynBpyOE29y4fwVZouS5bC6zhmKkCSjQWL4H9r3P4e
# DATA uuZy8a73iLdxugY62ii/QgOVYPsz8dmgspo6pLmNejBVUw2SEbW+obvVzJpaTr5o8jRrt5Fqf/NhKpoOdPidT3L43TIA4BV1lsBf
# DATA yhSglPyaelpilYB5X0xaC+0erRZSQKsFTKXVigOup8RuUr0kVWaOH3RPp+flADNC10F/HYObUXzxb7iVf0q7d06DkGWFBLvym1HA
# DATA ZMoq5xIZRjlHEabVhh396xe/hUqgMDKowib/Rygd6q9EghKfc2sgMRJW/TG++yFa8lCGEzIBinSlSLz2ISVaAl35Pxo5w7FlnwPt
# DATA oi0L6wQEWjht1iA8g5wGDFI8pZRIhaW/jgCuq4z/woPqlcO/Z8d/LS3eWbrj5v9eXl5+/Tr+6z82/mtLw7xjoo7umBA4SLvvxX8l
# DATA b4rNSTDLvd4EUnFJJweW9pJ8MWA+arzMnthi/4QwUvzlI8Iw++JffHzYTGZkbGM4rlNj8WvdlkrsVjKc90ypqWR5wbO83APAit7k
# DATA lAy4VQvy2Y5xL8S7i3HlJ0NwoIfoaTjIvC992smj3VQrxoZDkbS7Fosa2ciKk29Ul283Fa70/nAMCKoaBgiD0LVHK6V1M+AQFL6q
# DATA Z21KYil+0kuZAKRmRhjGNdiqP1jb3tl6L7bxnUxkJyr3sD/cK8TzEtvV8kyWHiGBimep3PAYsAQ1O3hc1gfJJlGrE5jgPGlzH0D9
# DATA qxtb9/2EzFBSJhStmjPfEZPc5QNTZ0Djzql+wCXtSiOd7NX1wIAGRVkjIsTH3DVpZpOUYbKi6aC7Xk+DGcXJFfhp+0m3HLSHElwH
# DATA PAhA+7zEgg18LNgT5Alqop0bln97QHhdcJQ5z9NHLbC/VEezjwKcG2LQ+ylCSBlYr0jBEAgAhRmSPj5q5i2yCZfsFBaKJb0ShrE0
# DATA aXpnYwPgK99Dot623aKoDBm3y8dRG4MMt9B2p4w+5trFengQkQ8p6f2P0TbA3FuGoYgDX/dZe19SrExaR2zYAQTPWgiK6FuOcxmy
# DATA I/N6iLdxmOG5UXf6KrHBQo2nA9Shq58KYZ3WHOswJXkDK+1hLRnFWyvKq9Z0KSgZCy4unnv8C18ORmcYSv9eJzGsF5ZRIcWCIeMf
# DATA inaAwkBQckKpN+7KcOZAHvt2+QCChs+Wlkt3b5/HYcdEKCkvC1/dWN9ZWVuvbwFmZ319Z8PeSBQhz2JEmYcGkAu/GB7S0+kDvhiP
# DATA 4VPCdtMTsJDC8TAYtDdcyHwwpB9XsSJTqpglpOTcj4pFeQOZlcW1jHiLFCuH3h1nCJYJhMWAlz4NqKFCkXEEBqFqfZQxFblifILw
# DATA QEaRFchtJ4jBj0tqqOKaZgynYzgIKESkHqSYA+jZHHdukb8fkWuZChiPQ2hywT6yE2OKx/NcCM4GPUzYCwD+sJifnAeBBfWiDaj8
# DATA w5YfM2WKE5scwLH2c6hko/Fwajyx2agsNMFeSjTSBhkc5rEe7mpKtGLQyZpGKqUfXirRVAOmt7UpSAfMswNAJklW11PFa5RxHeAy
# DATA p+5hUpG5UOOBqQT2IQgxLwtL3u1JoZiFlZg3ZUohlDPFjDWlkSHfe7jsPb+0uLhYLGbDJ2YP0Ma7YgsJ50oOef/myE1czAnyTsyu
# DATA YcuBTcvVkMN0hUCADmHnrpRBRcxNTZacSz0bkmHm5h7WH6yskmxJac63v+H9L+8WKDEU2N6BgbooplpACtyVlOxyOrNrjt3KHwkJ
# DATA EHwyGuFheUoj0lpKSyG1hTZg7dSWzhpuWlRYFIddQ1nTGneF2AdnBekaUZXuiNJpItsDr+hL9xovQPmHTYEoSA/8d3zHlI0Xo73A
# DATA nIx7ZlZd2rXDgEPIyFSXI8JZKbBapjGPMKOlRMHhzRpexgzDMDx10tKi5UDgcVGZcgrSGkxHBzmpVMV2qFPRT5QTeEBtaXlUUe52
# DATA 9bIHlG/4cHKZg8lVH0rcUPgD7a9jCfPGQiGfNdOnZ61jYFilAT8FhkgUlQNjwCZn/esVpxVheB4tC/gOOtOap9YA1dzrmHhc+m4x
# DATA X6R6kMfn8z27RES6yUEdxSRuFvb6TJHxYYydRZmnKdNOHN5pY4aTRv5ThuXn3fDz0cx4+vBPHjCmxk+Hn1FeATpNhAG3L3OUMLzD
# DATA lZZxXJh6uHDOnTmOFi95rLjUkSLvcSLnUeLqjhGZh4MrOGPMfr5I8fvT5DGX8ySS/xQSQAkxkST0kQPzX7i6ae3IJW4KVpomuIPv
# DATA W7eTrCpxDFWZU+TK86uFsCip4ZVN1qgWJJ91XZFMxdr6IbUkuOrmm9Ka1kzlkvscnBGWT6Q/FOYfzRIvkJoerT3YWtlZ21hvbW88
# DATA 3lqtx1agrfRO4vCjEUHcaKYu5lY/T5fc+TK5/QjSbBAslGW0xN0NCtd6dH7SNgvyRY/SX6nl4NopA4DLSaV/e7S2/WhlZ/Ud34II
# DATA unWuX/BlJG7aYKTLFc0OIcLmn333QsmYeqij5kGyQA3ynIiudmx9kXWjDrSlTTMW1pGf0Y1eMlOjpwhCyygF4SzlEVrpVHvfpqcp
# DATA s07Ky0TnMHD7UvVkHMcClV3m1NUAidvIiFzfqt+P03FL8xyaXCScPKO2Xd/64Zpaha+iQJFEYv9Hs1eZkKGk5Yt28wTi4MQQRHvj
# DATA 4dMEldejk0lSmfMkm0Ygcmk+tHCaXjrJkIZ1embqS5jwXYEgZa+SWhhxQebMY4DmlpDJgQhoSfhIq2kgHsZBU/ckJ7KtzrjX4PWE
# DATA LWXBSv4myBZzAXCugDlfUknDFTEGuebkjHVd6wE0j340ze2B24ppnbMocuXRvbUHjzceb9OU7KxsPajvxLPlCDT6rhMFLspAeI93
# DATA Obm2UHCgImIM0asGQvSUJ4C2IvElPPudKx+ZExCEhSjA9Q1OjveUOgMt1shHIgZGYww2qP1NBSsiEcFH3THgKCSIKYSIY7goMYoN
# DATA NEbKbA0eR5htW4nk2AKuO7dW4j+JMsKyBF6FNsJYVp5d0aiMmXyugDAYIROUrSJkVQmoPdkfGU/BrO1BvszBoYbt3RTTJ87fuLZg
# DATA cqFF/BA0ir8mDB1sGeZEZSX9AHh/6UZngFNCjSYEKGcXaUrAz97BQRfVM2ubuvRjCLgEsM6oje2sROu4QwhxDui4PTDcFSFHaBfg
# DATA CoNMwpEhnfWttS/e8p6KimdoINIrmKY+kAKpdbpgLsJ7pCN0GDfRw7OmnvRFB/2Y2ULj1VQexgWcKZ9H1gkoh0dn8elSvVAnTHrn
# DATA B56lHfOnAlIpHcB0rcf51QjQr0Y7gk+qCYEFRk4+kq/K6YP96kkXWe84OeqNALF2QHBH8qDVYfxJz7IU2i3MUQ3uGfqB0M6RE+vL
# DATA Nx4EMrxDHEUb4nlbkyFSi0EKOc0EelFcAml0LgXHU9l+2NhTca0/Kvl7OCV9WkL7GvlpGVeGY8dWqdryyoz2JbcoR87WiODpIKMp
# DATA noXFYhavCwqizDAldRchu/AlvOuI8gKQ+9OA8fmiDbPjZzYzs0oQBdNlMzqULhXoD2VHpVaZuZLtmKQ8/sQA2YN8GvJGkbev6Zv4
# DATA EuKe7oUU86QjnOG6a+5RUhLx5zIrzN49x7noLww0SbVkLNucVpCXMrVxpZeI8ieQGbaA01HKdOp0LUPSw9zfXP1Dj3dI99KUSmkW
# DATA rntLyA8zJ79aw/XVOHSltIFeCVWsxTDpHFFCk2zAl3fali+9RA1nM8+4oaEYLGK1UWK4nCD2jCHhei+has1w8kxHVsDUuvpBvgwe
# DATA IjLzsd173nOCLZq+80z1J8nlRaJ7WVINik8G7SftXr+9RyArcZo++kqOk+lqamoXJk+kBsYcnC0u7Q2HfdM/XR1JMsqj6OUq9bNR
# DATA FQe8puO/jqXqZupbWcVq/59Usj8PgKSqU3S7c8qQMApkeVlimgBYA+fcxS3ieCj43XDQ28es3Pw8QXYdAaCl99D3VBEhEK3wcpl5
# DATA qdh+/vbp0PHs3+qigVff9xdMUUsbY/00EJKNXOG9n7EyoTQHrSQIjZ/SJascvx32us9oho3ckcWONRaohMLIVK+u3H9P+Qjxrmop
# DATA sFU4udZZ6whzLdwhzoEJr901Lklu1h+K43R+ffXGZp2sIbbaOp+eXaM9WC2WrU1pEQUsZ0kmgPpgCyeORNK0K8QgfKpPIkNgpViA
# DATA 2OxRvFlaXFSIE/vD/nAcKNa0Exskl9VW1QoGq1DoFoE2ygmTOp+iL2r5o/lKjWfcFLQkV5JUpYIuzF3aUPVNxImFNH2gwZOzq8BN
# DATA 0Wg7gVAUQFfsTcRzrA4EKCowIXZHoPHBzKVS2TdNPviLxYC1oV81hmkI1dU0qgSOXPLhqXYWNnOAtmB7bf2BhG9Fzb3S95mkyOqu
# DATA DYxjBMtVp90HIxGLn2AaRERJnCcOa0kqkdTqTo7aE0OvAFPPJWLMKFABqSQOQRWGeobJ02FZEoTO6ChtLW2ZDAdJosK4lp3OKUI1
# DATA p+oK4Ky0Kh8jUUW0qkUQZzUAwRT3Yimv0gxYXaJQNnUot4MLDRGAtpuuynCfID8/8yzbXKPtKoPuTbKVgXBC655WBdCyccQm80gt
# DATA 1hMttJp7CBVHw+hsd0CrGbPz8ph458nqrcWlxd3BuZl1/HgoDqWUXIk62+BuNakpTwT5H1tjhwsSFPecoMj0lS1htj525aUCALmF
# DATA d0TQscapCYj4eQahwTcIFJAHzC4VyZ3LXehO9hfwuQVNIKSiA3KgLhbNFDGKavR3cF2hbtlTqOGPMZhY8K6aTAMMlct50exWlSin
# DATA /EqITFMCr3QpnPMDGvkG7BhtnVJOMgZZH/ktE5l1oYSkRenOz4tOlix+0zrMYG6k9rH0hjIZVyB7dwoHe2dlu3W/vllfv19f35H8
# DATA TGpzckBGp2Wop9z0RtRgOYx2HM5SPwNWsTqrzgBD7MINN3WUKk6Xnqqqof2t8zYKOcJO2n1Gx6LtHLAhBfceijOnOMC9yR5LcpeM
# DATA xAiZ/uqv2hk8IpYgomPIVEbKlQSOAYKRtweRMYi4D2ulseIT0OomngAPlNNUw8hDZM4DjDoU00wtRgo0UEo8GMazIyxrWJ/s1/I/
# DATA Px2OOfVNG5DZhlyjfTc1JDefGvASsb3k8N/ut6gBbkSu0awiWXDUb+Wh6ORRUiWqQPuUEF8d3ptVnD6vngFVVM3YXF5nOigXnjgv
# DATA htbPOfuDAWpox4K1/o+HuE0lkdyQt5odYy5BB+qkYKAXhUG9HFzclNWRQcoSNxeThsYqg3e3xY5aLnKfmgcVq0GeX532pOsRYbA5
# DATA IX8yk+9qwEMu1TPGeZMe1GL7w8/n43lvK5yxHEpfhccHDBn3C+SdOwfFm+nWAtRfzGV43Ko/2hBnd9QqrG6sv7229ajugG/Yi7vq
# DATA uI7Terf3aPsNRwl6EJaDQt7hmK3SQ8poWktZya/StslpLjMhKNwWqZdR/JaGcHmVc2cedlPaSMb1nFUZjdOsoZgOAGo8L1lOMTOx
# DATA ijN8nj9zytIIxsqqrLGW0AKgkc55KhZy8bitLhRT42q5xAAp+W2H7LUgSyBhmxRu3AaDkC/kNoOjDnqPLGL2N3K9VbHXaRpWqrFH
# DATA lgyuZAJXEFiKQtBELbfcB6S+mNX7AVxVCNohBhrm5tPwVoNr2WQhswzFlPXtyhcz1GKNo1OOCxCcIpoEqjCeOhnQQduL3aDDjI1e
# DATA wIFEnsErGEmV2UvuKeebQKuDY6NO97kKR2JMVWzNDo2bGZJhwuZmQ+bCSLowuWYogaZ6ZREBXWInp9Op3PoNTln10n4pxliVb9vQ
# DATA SGlgHFoizimN215TrlyuSPQlEcBMn39fVC/a9bCiycSTl17vshgjDiCEsKMgr6xnTKWFltdN11DKFmVGHafNZYk5tVYob7aThB1H
# DATA JUEwWCAeePbFbxhp8Rv1OYgnuC+NA4mYBp1NW6mTM/yTvZhazyMnl19GcdaJdV2zZbYttrlawR35VoWM/45MV2bRbIj+jt1QEHIc
# DATA GzzRdGJtMXzHGge4RhFhEH+V9H7Wjf42unvnzq27s3ij19d/aMhC2ikVPDl6oIjuF8bxjwNh4LWCERpQbt7crWT/Ln6HMppk6esg
# DATA lqTyyENMUg6bNcth05wmx0HT3rwoYxrRtcwHtvp4e6e1/fje9urW2iaGCG3VH2/XuW+gDqGiBePYHSiL3suFw5Dd0wmBMePZOS7J
# DATA ktntx4taKpaX/PTO/2nNNDlUizSN4Vx0QbtKlo2dISY0kKZ5gMkcaGt1oqXCMNG7AeNFGcNFBxIdasfevq7PHwW/vlwUdb5TZkqA
# DATA XMrY+Igc3JiGbEizwQ1oOhCU9kqwwqByImlM6Yk4I6/XV3kh/9fHa1vuaTmtDZ7zAUxNJw9Yh63vnzlrIb0WzFmYKfBpyW/+TBy1
# DATA qqrNePAKJNKyT4wp6CHBHC7n5xk51VInFZI551g4nvOYHCwhcHTHkxbz2hYz1sSPTCZ2UXqJZIOuNSd94D3zgMtszv2X/S2hwQTU
# DATA NHLxKA8B15lMjsdjGogfUmlI9AFseD9pdeA9Xiz3N95dFwv/fr117+HG6g/q98VoiZ0OhHUsFfznwXSMP+ZcOg/l9tT307J7plCM
# DATA Txc6rZ7c3N33Ao9mpvCjbVA/zBtBMT1D3EyegCiNmauZBqhYcruimmmkmOMN9jI5A9NKD2WOpJMtdwrtp/kSTeWx5/0F2fCyV3eO
# DATA RfxNWLUub6Wa2R6WZdX6hrISvgp7MWU8TbpiFsWX/umbeOgzwolkNEzShfhsujvs96G+iBwKKnP/6W0+IYvW1dkSr946eEnr5NXY
# DATA Eq3t/8ptX/7WOz9fOItdU5hEyp62OyHL9IUafeQC54xpFrX82Sovb3u7hF0h01L2jefxCjpFTks8aTpFzma/mt0u9jLmmtxGCz+r
# DATA Xob63Q+p8A0Ilr3MvpdlgOPClWENy8n/epqxcKYBTzExGnDyL2E8u5wZSWYK5FqcjMuZefeuwj502Zx817alDNvSt52wMJXRmfkK
# DATA ia5OxraG0RH0dexfCoonPZWK38PhF9I7xNVSFtzqijr+0HA7D9kO/BMJgkEoHSm5xNbIKWX47LQWS2CTeDpySU64EsalCGFSzF3V
# DATA mTHX0HNIpGXIsGFkckQdAyO2x6HSHuwfDcfTnTjvr23VVwHBAn1I6o82d97TcZQ9CQ8wgy3DssooqU5CShidESI/AsQVDVBWrOcl
# DATA 2oy2EnDaVTEyinSUD26+UJitjR8ZhRJJGuHtMlY5HDhst6WmvdplT93y0jq68WhlzVNVot06P4IradJ7/Qmdk/oQO10TBVQYT1oe
# DATA PHkW0aohZ1TG+aJFzZgiBh71T2HkZ47N6SdX3YrMmZPoC2Lm/k5QR6v+o7Xtne3YW4qkumFWk656IfZn6V16B1b3fSo3PX5XdEzN
# DATA uMs8MWqP9496T7p8suWy0O02Gg72u2/KBPSGOu3V6GSAwAldXWMPssa0BxyH0QVjCiWO2RvDstdOvlxfmkpGNWxGF2uj6Fw6Go8t
# DATA ZIMkOFeA7ZnQEYFiLous5SJV4D4hB21BHuFPLGcw/Xx210sEx9Uavm+MhH55/0i8WMD3ihkY4FYqN/EIbx1afx9Q1NeOJpNRdUED
# DATA vVdvLVKoW+hhmGa5DCpjDRMc0iH5FuqS2W4LkObMjt81ohOr4FklaD4pg1/mqEvBmUJMRfVJNWpY7iCqqqKjeI9HiAsknj+Il5Zf
# DATA ryyK/y1Vz+DqOYbIuJp6YjrwxpkDFkHiVnk87Ke5l7glDQ8PKbD5LO6Me5iOmIyUZakDGo6k/vAsPm4/K4PpHR5aWjwmHeSzMvc3
# DATA vhWfuxVQzOn+UXf/fSxhIsYOuhqvPrqP0qWgOuSp+O9BF5AUbvC868GAUVhAY6uQlReozBvFiuA+g8K49rcy3BxToo4rw/ffWqwu
# DATA FYuVfQRmKBSdJ8QtRk4QBQqJBpp+B5k8BzbrC4K3AZcSF5aWKRh1PGmNuuPeEDzp4uXFJD4/T9tcYcQbcrLEMW4qsAcc7eirbaE+
# DATA k0HunhMRTYs/zxQdr5vG24HbNr4sgyUYgkGlzrbUJmR/tt44U2+IVpyrt6BJkD0HJkv7G3IXuADdNFe2SFPWWgtJx1VJMftycWdF
# DATA r4OGgV1GnllMgC5WlytLS5XvChFl1Bt04xxMQRk8YXQebNyv33v8AB4+FsPXg3PbZH9UW4xxFCU/iN9YrL6BDO/27VtV8Z/xdeGk
# DATA M0IqlhFxIX6jhwl9wqqhyLTqeKhkyjKEwVYX4F99jUamusB6YMt7ncZMNoFGSpckycIsB6+dT+PJJEyVpTAlDguuev+bcb9zuJft
# DATA X1xFMJWCTymOCduNAvDnJdC9ogVZQV/OXwKmJ9Uj0NSoZSpDU/X+OTSonekaBXk4s3WbQUVUbpvYuRvZRMiiNqQcoz1j8vIq7/Tj
# DATA BEGFZFLfysr48ARW6ybeKUjoO1AYtFpi9lqtovFmRdB3q82vFGIV4Q40S6jLtUas9OllDQNNIC3o3h8TlM+EDz2sydD2l5NxV/Hl
# DATA 8sm4z3f4NFAGYHLcwUCsUnu38qfEo4qgF4aPwJNkmYNWkXmdJN0y8B39i0oi2cjFPJBbYQizoZkxMuUykK94GqJwa5uoApMOMIZ0
# DATA aTrZ2w5EMUr0iByYmnDXGiJ7PHSPZV97x3YaUirqGZbJVhXqHBlQTLCHcAdBDNWux+JOgiZ9fBb/wNOJRpyCXxUbTCFIKS7KBHqt
# DATA dU6OR0khCDCO5ZKGA78aeOb42+ST3UEiyKvVTvZ7PYaYZlm+n9XCbmwpftHojg+Tkk3MALqC6evkmIvB01fg5STPpaYRqxY5LSjZ
# DATA 2i7wxUTNldueopoL9apjwdNDL4Hipw0xnxfwu7LQ0UupTpOBTk2ZC1zWGdQhAcBUay8z4S7PyKjPBW92R8nQt9F4s3LkEq0y2FZG
# DATA gwy8YLctcPHyFWsOaQKYhD3Qc44C/zIIM7Mdkru7vZe669lqNRYNKmHdphi+zEqVZQwkaDxiPK8G6J+FdHgk1pUTzoGhFs/urtwU
# DATA jczJrPD3JhadNjt5F2J2tXoDrjqiL5gusquenRFNa4q143sg+soZOqVZxfR1Qu6VlNoeYtosP8rgZls8v8Ta0duzD5zk2SX8Xqjh
# DATA lCaKxmIzu0JDBEg7WxrkLv3mr2K2tPjldlWjGqXNkyzZtJRLhK1sktOYW0LUFQ1rodmo1cImtVqwDlstbhHMcdI7HJwgsGIBvrb7
# DATA le21Bzv1rUelSP9+5/GmmWiertOfAhVQijgVy3xLnMROta7F938h2Xvu0s6fJC5snyaCVutQi3blBA3L8El3NO4e9J5l+H/aUL1W
# DATA ml4FapgrMWageeIonGBGdBftOV2qES26+Ofo4s8vfn7x6cUfLr4S//4xevHhi4/Ehefi5+cv/sfFpxFcf/GReOzi64tPLr64+PLF
# DATA b178o3gU7v82uvgC7jzHl7+8+LwSXfy/4pnnorjPX3wEbz+/+ATKf/Gh9VwE/4eKP7/4+OK5ePKrF7+Cyv+7eOSPF19GK5trZXH1
# DATA a1EW1PT8TWjXL178ExQkrn8svv9G/HouWuA0+Dk2WJR/8dnFn/BlLKDinrJJh7uyulrf3m69vbL2kAfk30RZX4tGfSr+fgGl5eo3
# DATA V/pnfPmP4nmqNDKLe/FrHJF3dnY2t8t6XEqRePxr7MUvRJFf8fdfi+v02oeiwt+ER+85jF5kDpQzHC9+JTvwZ/HzQ/EUTNG/iIGj
# DATA x6CxX6jmW2P24lfemKHLeuttMVatRxDbcw8MRms/XNmp49D9fymThx0U7f4D/JTT/hWMgLgIlPcc+ktWFuwcNAIvGZ1cvLu4KJr+
# DATA /8hi5Yjj7+ei4aLHXoOlQVI3HBvqkOjXF7978Ssxt0SDs5BlhM3DQcPB/BO36nfY30/F16W70Q9691IbpuMDAu1KWzq/E18+g3b+
# DATA Qjz3eQnvYvVfAmF+Ln8/52FEAqxGoN9Oqgvsc9h91j4e9dEb0GscUig3zWIW/xfVIFolSPX3QDx2y7CyT8Vo/gIr/lA8jGWJeeNX
# DATA v+Tp+vLFr4HS3QKQRv+MPfn1xWeimD/iSLRPJkOzlefpTFmyQXSh0hxayA8X/ypKhml6LrjE5x7jCKwUnszPkAJhJf4yY1mLr/8z
# DATA uviDmJOfI21/iTPxhXjqK0E+n1/8Hu9Q3b8BdibK+gKnV1KZ4Gq/EkWKJsBdcU8Q5UcV2DT+5vrzl/eZ9IUMdPrN1rEoPndv38a/
# DATA 4uP8XV6+vXRXXuPrry8t3/2baPHbGIATUL2JKv8Pnf8bN26sdscTCsXuRuykBFI455XVxm/SLXafRlvSEicdvShMAoO2e8d4npXa
# DATA YPmbCiJdnrwG5yf5fZjMYRwRWHP6vb2IL8PhQj4yVoVpkVJdOVVfBQsdwflijgpk6VgWSGfpkmXYatHFpBThiYaV3OIoMEiSfmEe
# DATA DgYlBDnlsNyDdq8P5zZm0rVYSCKfAo8UvO7nyA8lL9ysi4MAcF7Bcz9/8d+Z2wKrZl7J8hgIC7hxfA0Pip2RRDZLhvscma2o4iMo
# DATA Sjz1BW7tz2MXmd4QuEXnC42YewJ+iNAXSOQIqdFq0CVxWGuPJtCb4ckELpLFUaFa3zHcXhBHnOwC+8NOVhY5Z4QCSNoVwriSzoya
# DATA Alujdm9cOBomE4bz0LdKlDzInLqkFit/QPK+km+yvUW8Db5pvScUIYSHVaPIIqtrRMEGYj6e56xX7Rh7cGLbR7xEsTOPKGoSf8e7
# DATA g93x7mI8VUVLBxYUfIBIeIuW8qUQKSIU5kB4BHGaxUche+B54fMX/wDEAALmx/iKoBI/z/TIQJKAXvkQAEuLy7ejefwztcH/7tMe
# DATA iwZMwarxIILIxou+laXYiZLc56ZoKWSOX4JwGT3q3VOp/ra67Q56QkXJ0GVHMPXdn56Aeww4h4ML7UnCmLUSxRhsH0BDFUUALSJ0
# DATA Mcf4Dbw4xVVSTeydgsK/qCbaukrBLMwH4md3Fr+LxrjBEPwc4Bv6ZnQHaFJ54+5tdLBBRqGqlb3aEKVsbz+U0SZJ1MGMVYhp2ksQ
# DATA kwB8hSaMm/+mWCagJhITOfhZdzyUWQ0ouISfpxWrElbtxZ1hNyF8A3PZxNIRcmpPYO2IX3rx2X3JGWxsovJ4nDJIRiAxfgJsEajI
# DATA kc1/D2sBaItOdM+zXTevonzFB2AccJUH9oqCxYX0mKEtxLong3Zte89VztXLz9MMc2WfgeEcBBI+nTPhqPsx7FLGiApuIK48xyPQ
# DATA c+9skoNTfiut4IRSJEskfSIBEB/AIGjJD/ybtsifSQPXqxHMk4RhSKK94eQo2tpewQVbX72/vfKm2KA4Rc4xuAji3eNh56TfQ8wc
# DATA g12NTvb6vX1ANPaIQNwSbMyihxC/YWYWKGkkXxe3JD2N2pDqhMy/SVKVZUp+qR2Ojca9UnMqyVyV/+bpIvS+AduBmIavhezzEQo7
# DATA H0ndGCrsQkLPi19IP0ww1wYHSq8WtKx3yEvAGatKpwuCTMFLZSTKquBjMMmtybCViAcHnaSAFcrkYDVKDrbUhNSTkjAqg+HTgqSN
# DATA yslkv1iBX6IVx6PCFN6F8t4XEerd/kijwEf8kOAHZ/V/gtP6V6TefP7iH1El8eGL39pZkAJ7oAoiGZ1OF7gMy1ea7KW31cuJcTyd
# DATA XTBlSQwRJ6hjIYYyEoWHZDycG8Hp4n/R0KHI9HtsVOLIXshRlOxlCFlK1SMG+ENBw1+iVuSPsdf0gE9wyAvYeMHzA4YxA7ouxJAj
# DATA a/9I7DiVUfeY7Ee9J5CwE36ygNLv6HxUpvsHlmJYTygPpax1AW5bsCcz5Sm++P9R2fUpbq6fWoIeCIC2PGuKhO6Yitf/hIcbNaoo
# DATA JxryrOigREgfWfIZtdqPGg6YTWx8QBAgxQD9TKx5HCTiDE6f25PhcW+f63IHTpVj2ULY/JG/WtE1N+w0a5YMxEIsK0mJmhvJQDbO
# DATA YmWTXnooqdftkdNPNwrNfhh9kuTzMhmSTHxKqIKQFIkP6GKdgL5zBGu8htF35DqPMMQHvWe1uDLpJ+U4MJsIlzxMKgcd4PwFs5L4
# DATA 6V6MhiXB0rvtYzdrFlxjw6XXMeOJg/5JcuSEAUJ9yelgvyCfEX0YDAtGNPcwUT75NOkY5E7rEiIV+0YXkLuhxJg6V8yjFWxeUjju
# DATA To6GnRLjIDgIfGaKcnrAii6TmciNEyFc8Q+Fd2+9cTtwG/hZ9F+ixeHi669n8dj769tmm6uCF4it/A/K2GEc/YCbrq2vKcYRoY1A
# DATA 2kqQLdwVZyoHc8xUJVUIaYVdDTWkmMRQM18l1gE7/eCwEDc6g6S5O4hvYjcN7ww5X90+ZqSGJBjKbVW8o3z0uuPj3oRC7wtncKe1
# DATA 3x+edA76bTDpj3pk9Y4RMIDmjbwQ1EOc8IfePdwf0mv8lpq6lFdlCghqJyWccBvRPeYkR4HGgRhoJKIwe2MUq+QhoyaQ/NTTRrLt
# DATA J+iOIkYUWBz/GPMPlb+DCqlgwolp+SUu/hmIQxluiYrEdvHiH0iA/xINvbj//I4NIF/xgU7QYFmpz56TJRMeiR1kOBPuT/aV4Xly
# DATA ixT/giT96cVnojKwWH2oDXC/wA3PWAxW/czuLhNCZLFdKg1CdCs/GfYGhYP47P1zsJ8/AS99ckUpWcMvs3tUEFYRc+8yrwFnc0Nq
# DATA QwoqRZLt5BAEQ0o4m4rBCmY7P2ItRgCokRh0HBvQkJWbu+Xmze/rKxUTPLJ5tlyCxKFY2nTxJU1lS4tG8/QjwRnQvznmAAlqbXwT
# DATA /96MMRYCqV52xEwTi7PdTzQ6qL3n6sK9x+XXhSft8UK/t6dTAS+IywuWXJj2kCEryjxBiotS1TflTN3EAJD4pnjtZuzHgdhhZEbe
# DATA IVfbYfRNlJyQOjq/9sTxEYtu1pCl3AQuRtSNxRbzNrc8NXGS4cRknjXMIBnpFk9rBE5zY5nqRywELF2n6AuQsM6j0t4/7pYbRLzN
# DATA hkI8BaggLnA6r3GIVnAddHn4E5wTP0Jm9yeL2XGbSCygxvrx5VqjjU9karRnWEyKB6L1+RM8on4eraw+qit1b4JGb7GZjbr74oAo
# DATA JpF0Js+6+9uY1OanJ0Pwb4xAZ9JBX8f9CelmkqNuvy/vk/5ECILtEe1i2BEdI7m7CzS0Kz6xETl5gy7eMK+9Btdee41baNAHJafi
# DATA BvPfuLggaeFmLIMI7QSpcePxoDcRssZ9IxJiq2sb0nYebptn5N3ByoGQZWoc8VUegojYZQ+7iMOlubbdwbtt2C2CzyJvshrDITmi
# DATA PTsQSCCEpORoKJ57/KidvF9bFNLd7kCNfu2GYHQ0pjfjG7ugJOKN6u7t25cYIFw8uYZHDowxKGJdiUFr96FPjR0oSby1MVhtCzm8
# DATA 0x7X5svif9HirdLSneriYhX4lNX1LUFYYt/8Wbdzv9tvn25392u37sJTm6CUT+AwUJuIPRbLXyPLZpNGt9u5d1rDxidqYJ2xCITG
# DATA XCoqJldAjMSSoEiWEar0TDlDAR1g/AXgm5B6b3KkYjXHUpI1fFUbRiiHqZUWP1lvaPmy0q6OgSyU6c0KE0kYKlBFjcFX7LSZ62Lk
# DATA R4HcVNY4/6aUaTl4siYzK/tPWpz/ZIyD4r4FSqtROLTEcUdVA264MbvarnZFWpfbFUvf1a6gxqttR3JDm0wfWM9deXRqOU1LVd30
# DATA akxX9dnqNEjIqNo4gbYrUhgUJfMptF0xRehwwU54KgmaZk9Y1DTLv3Q3iLyrVmJeGDe1aYuvtBOGHIUZTNKAtiYX5wrBKvpnxRSS
# DATA 4XVnS6KvRj/odkdoqZT4RZHcivHEDTm9B/v9E0A7j8AzY284iZOoD2gEfCBJKn6W9EY86csgUl6WVWMwrdVMwZ7cKdMYXtFCQZGX
# DATA vPUsrEvzGTtdJm0EPEwWCGVY2USCrpGEedJPAvncWX4BPyUCbDN6grKLdRfaHMJ4CsosZF74+sU/0PHxxf8kxww8YKJxHg6YYmd2
# DATA UgCRG7qosmE1pll807wFLWnmcCOf4t0ddq+GrdvztLYUI5fyvgbr+08IsAQTuLKKjEQy8fKTHhxXDH6gUw5KBJJu1B8eVhyX/fji
# DATA Xw3HFjGiVXGAMvwaEZJP5x7tUtt1z1m3G5suMeywiC42a+trJe1QIf7P5naI2IWO1IxUaulOl0v/J7oonhw8bR2etMedb9ALMNv/
# DATA b2n5zt1l2/9vafHW0uK1/9+35P+30wXbdnvc6wPgQwKGFsgbyjhEj99+V0ixmE2Xt6MS6d97A0o6C5aIMSWYPs1yATzYH0z6M/j7
# DATA JUcnk556geJlZvMA5N+AXSQVXOiwQxFeU/zmyO0v7B0nNn/HUe72nWyvi+7gSe1sfn6YyCQBYn99uNpaeYgu86uGwneqn90WeTQa
# DATA +xj4iH1CVs0XH8JpW0dAfC5tbhiOIf79LVwUr4hpfTMK8NMDIXQ9BZyqi4/BRwbjCX7x4jfxVB8+MWYtYzuU+UAkBOFRD82UxiBv
# DATA ou3GQteykX7Zeg1vVp62BYOWg33n9mIeQE16cwLK6gG0qJieUCBQydKiB7NvNH6Hnqo/G9lodbqw93v9vgskqWvJMqfZhjQ6ZWoF
# DATA k7TjpGqnffrI1k+DKRatrx+hDh3I4UsVICTIRFu4X8KSJ7aZoCUPjGpk/jbLxx7ns/b9dRn7xt294XDSkuy0IIatxCqy/Yk4HolF
# DATA JiSaYV9IMjVWuXiq3zKMtSwBJKCTQW9SS1XQeC8iPqxWZWnKo3qvhPa+sPwwclIg15/LveK4PX4fNev0EqG+EFhGzJrHHUTLE8Nd
# DATA Rgevnwz3xAIXnQZsvtHwqXipP0wSGL5+7/2uVFSKs9hk3B4kPdj28GDpah7FKL682pE5AUxdKU1FhhOFi9DZvUUzxKhJHSK0R6kK
# DATA TYVYBHkqOj3Kyjo5qqMfRU2m96ARLFJaq91Bqt7QLtHUHAKoHI+KKORGxDlzxV7Y3ut3DS3j5jCZ1BZOkvHCXm+wMD6OygeR1wyr
# DATA mjQVHSJClU/gAGSo6QxtJXrEGwsqphTqguzhqC9VYt5T1OSY1lIF85xb80SthLQRKDTJWqU/D29lFORbZeKcwgpQKO925AZZiiho
# DATA WTSNwxC6YvjEOZx/PT3q7R/VSGaq4I+SlMrMxGHidUIWxOxTJA3xVoqliZvyG4Aw2ns64QQfPBUPYQ2FWPywzQzigreDc4H2Vs8O
# DATA zTUaa+RzEimn6fvj4Y0KuvIlsB1QIpKTBPKK05BbFoqMermdGSUGygvxtn8PiVTs+PQ1RyN/wj5Sgqe9KaVnIxzvzxQLfPEVj6G0
# DATA hajh5QtlMUbWI4Io3YfEJXsmZGGsIVFPTekWRzg6XFs6Sn+M3SLRUl0Ex003sJjGQjl++B3p9JL2+LgF/Bc8KJhUkejsPbAY2gQZ
# DATA slosxgg1bYGtL4hdyqx/RfAYWb5MJQeyBejcQIUhheBKtBKBHCc4mERJHQPqKvrxgqqiH/XYAd9gGR0X8nZ/2O8zwFK5jLsxto14
# DATA e7ks2A/RXA1xITWjE/dwh4G0IiNBPae1lf39k3F7H20XS6Ato4Wjs5FLTtUsBlNnyJVmvAATYbwxbf14so2h0cTGinPfsRivp0fd
# DATA AYPNc/BYu9c3NJfhxtitN02qGVwi5ypOI3m9bNEtnL2Qfy4W7+cQ/vqxTdsXn74ZkX8S+jT/UVpgU0UY5Ad8Q178GooAMyk4RaMH
# DATA pAVGq1ZGoWiPl7klMXYYrgFAqFM2nW8coy0nElnwXaalGM4Q4oBdUy3aqgPM9f36Vi7wLy6GupRU+GdjqdpUWFTyWnWpCWpXQNmP
# DATA m6RHNO+bLFOWyiyTgsW4mMWmYzafJvpqp7fnF79DB3egIt8y/oXS8hc9N754QUy7I6CDD0GlP9x/3zuXgSM8QpgM+AQpfm20Vrfq
# DATA KzvRB/Rj6/67W/L7+sbbGw8fbrxrSSqE3i/ExvHJCKBwJD7JwRhOL45jK2LlO+Ana+s7JvZJNhaKj4ci0wDoN1prD9Zdpe0Puqd7
# DATA QyEercmWForZkCwztSqM0GKMChu+px9LYZqMMQMFmDhtiosF+KfEVwBYpVX/UYZm2pMFNSDZy1sYvMHMAIuJlRCDAo74D8NZ30zn
# DATA f18jGsKLf8CIG+KVYW1UbJs9zOVkGD5ms2dkgN2ETQ5mrcroYNouMJj3n1Ct9qtUHVqgg1KiiP/SbAyUqKbcPgRXxG/IBJCp/19a
# DATA vHP39i1X///64nX8/7fyefUVdfCGDOSj08nRcHBr7saNGw85dTtkAiIqkU5qFVgnnOqd0rhjhgOEg4O8BuPhyeERSoRKas5tGDhq
# DATA J2AQUD+P2/tkKQDgF9RjwJZDN0HvC8gsWxATnEzeEayxfxXwAkKEVN/B1WpC1aYbH4BnWNYGrOxk3Bd1VcbUOlknN7YEt2HjmFMN
# DATA IN5j1KIdHhCbOHiHMc/nKDs5GtTZXt9CV38hyRk5EuZWH67BiQnnvA8TTCoXKWHEc6sb6ztCEKtvAdbWztbGQ3zcFkNAmToe9uO5
# DATA 7frWD9dW6/YZjEHqkGKUGnHu8fraTmtrY2NHyzYhZ7G5zcdbkMIDEpGmlFl+siRq3ll5UN/GECnUYnB2l87w6QAVORgpRUkmGYaW
# DATA sl7EnNrzlF8AZ47eQEwlg9b2DuSdfUHOA/FCce7Ryo9aDzcetO69t4NVGmHzSm1LKaTGw0Mx1glnxxnLmRYEBRiKiGZfirpPdHiM
# DATA WBWbED6ZHEV7YGIT60iMw4ieSUqc3UPKpVKMTvCY3H4aMRnKSHBYY3R+I4qrgVKz1YOMj3iBlVF05LYTbFh5VNHDBZaPQszmGV9g
# DATA tYmRTpC1M+zCIeqTWcxlI6T+QT+UprAxyjvsykBonmhRCo6JTurDObRo1glHHo6Y3Y6vuXmMdONn93mwVd/etsVup8OUI0XOK6oU
# DATA ZL+cnJuDIajFMAIU/ikEzt+yGGuEtdWAJR9APl8fTt4GcnCiyYwCzmIcJfTPocwa+BfVqd3OCmB8ixbBiRopCZDUESSdoVwSA0pe
# DATA rJMnvSHq4mQFDS69qdAL4CXBLMSS6mIaGuBBglATqQ0B4EDyahIEC+ZD7QsFC++pkC8ThVRAc1oBA/KzAtYEEbTWVdmoot/7htGL
# DATA ZkM+CK5Px+1nhcUSTkXZ7YsemWbRK7JCnIXaUuMRtV+riVLpRVzGOIfglAYhCrvPFhfLu8+WDnafvX4gvnz3oMkp0/DZojiDLi82
# DATA 5+xO8MRAuwuBqzejxlnc1vOIJQGMPjERelD8xr/nzWKjvHy76tbBWQhXKMu8KGgulLkPcxryOyGfVirF5W7k31V1GI7PC2zHeHzO
# DATA 09SGU70G18v0BerwPGOh2icMdaYwPaykN1UxvY3hlY5kK647VOysJ6W9GPW7HG2lB2x0hDDp7P3Jj8Q8wLDLU4Ju1RCb9fpc1bNy
# DATA Q7YB8A3PZPG8yYquieoSN3Ms6gjk8oNNmou0FqXrvwdYrcTUBefWb+NpXV6mcWvguFWbwTSNegjQHaXAyz05OS6oQhtYYDOzbMEc
# DATA ClN5RNFPNYrOGaoRtWixGnT5cOeKM4H10aQIlhflM9fpJaN++zRqY0RdG3IzRDcWIwYbuFFx/Q+ySdbwCvRS2QpR1SBlvXl4BCo3
# DATA kjUYK8jbhGR9M1qSN1bF0APf6XcHBRrXUAYPJN3tCWbUsJ7lxHVM/njAxirctE7d8T7xt6XFxcA7RADUuHl8ZsGsxW1SYmyLxpLR
# DATA lyn9hmSW1TALdQrt9tujBFKc4GyJlyyqLBj1HAhySI6oIpKHngIRBluC21fR6wFEhB9DQ7YkdRn1ykvmdu9vKeeCne/3BSlY8pDh
# DATA ZCmVxYJYiPFLhI/+8JCZPns68J4LOVMhVVEgI6fkKpjyws8JmTe6cm2AjvcKwUsUp0vJkYxttvRrLAOa6WZU+P1BJ6xefXdrY/3h
# DATA e1Knailb6z9afZipbPUQCpQoBnzSz5JZdRmreh6CcqHxcEqwos/cqdKTVyG4Ihl2qS5bCUbJ71ffoeDxAOCAfMZKoJuGiiBGZL8P
# DATA KYwPOq4flMGltGr1oMNx/T5dtpC6C3QA4rMVxHlMdBAoH45I2inEDZARKK/eZHyAO3j82nvl147Lr3V2Xnun+tqj6mvbfx+Ta1/l
# DATA 8Jj2eBQjmuiVQOcQSJkFv6gq8pKIVURtfDI5KL8B0ajQ86QWs5uHlEG4TdLzyO8WozExpXWN9WkTTS6qXNncrK/fd0kx1cFKDTdo
# DATA VKmlVdcBPmX8Y4agJtuQxBVXymnIo6U8O+hmMW/J4gQOYZKAuAdHpmwKM5gY5Z2T6FYeK5PLInWIcXBSOSEzwG93pHiBwC2LzzK/
# DATA yh4aU5ylEZJKE6N36O6mLT5XxNmtczhoVB6vr/xQDMPKvYf1OJUFy7b4UzPN9LV131wFku7173XEtM/naDiWsCIY9GTP8rHgAQyB
# DATA hH6DgJlBzwX8Bh0nlMp2a217q/6gIAuRWBupUSw5RlGfAE4G+206aJjlM9SHpdiyjXLU+qTbfV8KNN77Zft9p4ugnqrJcuC0UbCf
# DATA DtBoqgEnu8cUDIwvKgwH2W+zJGiP+BeMyRN0eivsIc9uLNOBRT3RqMJjYyG1dfgREIDpIXD95nIYPCyd1We0pjvo8EkGBhmyzRbG
# DATA cRk+wKgB0SBqzjMoffSD+nt4KybPcz3Oe93D3mCQUtC9+oO19dxFAXoBtQm2fAT00KWD8g1vkqeFkAu+p+/Kaw698kDFja36/ZXV
# DATA nfr9yGhDE/dg8USDywVspyKrL8TxR/CoRGNaWWue70pAKP8caxm06PTaoDwm8vg9qwJAHZ/M3Mu16EzWSJk7S4ozcl5W+TOQao/F
# DATA HMpCaPBUeUke+kGrDFVh7kR5s3LYH+4V4nmp1GhU794GfRE+pJ4K1pwICcV7+9ayhg6jKkH85MoztAkI4mKrEvAdj9UZZlZ8h448
# DATA hhiP23qA3xnjDW4kZNbAIhrG681i8coPyjAWeg8ypPFeN2tIghtSKGHypbanl9mi0nad1P0qYxtifI5Jb3DSnQsEuhgprNP5f072
# DATA aZ6OCC0VabMCzBnORYLb/Xg3mS+8Ve0+A+PYbnKz+FaBIWFaTQM9pjlfFA/W4OHKfPE7dtZqMNZUHhWrYZ2P5qzEfT4AOnkqSP0D
# DATA 5CsfsJT3gQ6M/AAwlt56v3v6AWyZoCSDmOUPknZ/8kEnQegA6ExjqYk1r6WMslxi9PBy0/B4wxTduzd247gYfFU0HBQiWEIx+tta
# DATA dLuaGqDk8FR6x11TniDpLRgqBlFEhqDNKJxR+xH9Cb/BLebuAb5AbAA3IKfp54gZWRNXSxLphU70xlqk/Qb+KJ96qqtkbEJNGYPC
# DATA 27hU4Rfe6h0XC+2TyZFY4j9DVaIglEa11iTi2hME0B1/ICayt18EGtvdBkyacby7ZJRtbqpuDTHXIQpr3BA8663dPYs4xfXt+upW
# DATA feeDzZXt7Xc3tu5/gOlePuBts/WW2Dc/EA/cr6/vrK08/GBlc42urTzeeWdja+3vVyAtUtEtlCtTnSk2frw73h00b8bxbB2YLlQ0
# DATA dpPd7eb8W6LWaaLMB98pxqVU4SCrGbt73dO/MzppQkCl/d6LbRrIKr8AsDzi9Sb/FWXcrJSb89WFBRi6ZOH71ebNKn1r3vy+N4bf
# DATA z279s6W93UZjsfxWc74RlRfEv98v/zdpLfLek5Be+0ftcXsfAqwRmEf9EusJnwQFqXkR4iMmMchtgknpt3Ex3VqOyMfRuvFKLVpa
# DATA fj1LZFUC3X0+LkacszOhqO92MiEk90q0c9RVCltLdUeaSvAcIax2dKuoAAwfy4O2llqe/MRRWH6lzL0T0g3DGwA5IhsLl+T3cz7c
# DATA 9gGxd9JSjigt9lMpaAv8FhnBo+OTCXgfRw/xFcSgL0E7B4IdTbDB4D1BTgLiZ3tCwPPRpH1omN5Hw6THR2Ud7Ukiz1b90frKKqSc
# DATA 2qpvbmyv7WxsvUd5gSeT4/ZgQaHelFVzXftZKjaaoPMF5zfQpmpOPqP4Vv1hfWW7rqI9pVmPnVYKWvEUy0RMYqerHAqp5GQPXGoX
# DATA sMaFM13x+YL0DFqguXhLuXW00HWjduZ66Z8bTvCEU5bUzuKVfdiHQC0CDhwQkAL4qE8GHa7+Jkq0JcjcLsotr7KBsAoCeXkfrsWB
# DATA GN34saDC8soh58XWU2CeI+JzetNw/GTvnYJy8jBSZoAQNu4mo+Eg6XonUL5OMtHynbvsSQJHTDXXsP2Jx8Eqrp+41ATiyNtoJlCw
# DATA SVTGNqxy6wLq5WUoRiwF7CMWw6ge7UNUamlKLji1iid462dfEYfMn+x2BE+X/wCfbB860Zpju87OuH0AtpZeguVhak3voZHY0WVq
# DATA auvJy3Sc8zpAX8AL3Qr74mvMkOSTJN5UU2bCFIjCo2INithy8W/xLTE8ZslTOvHD+ta2kBqU8m2M5+7JiWDdheP2CBBVuTwJeg6Z
# DATA vDRK0uC0AC8BnS7dfv32G7fu3n6dLBlwVexEWORl2sJjR026GRUWS0WxDgq3ozKuDipXh81a7jTVTItN+NgV9OlGTfg4BVCYNX4c
# DATA IIzLGbBz71irGHGlJapurmHY3oFEhExVLP8bq9dC5A8TTf7Fa9bFA45l8LCyJ8VMlApKaeTnjx+v3edXUbzArzlX1n99XN/eSW9X
# DATA Ii6NTDeUloyYPxa7jvzFSW4VFHB1ivcbO0AEnMDmDNxt8ds2kYk+Z+me8ivEH69vr7xdb22u7LwTWy3KZ9eUD3tWTd+rT4+ZoiQ9
# DATA WAY0K11D7bGLhqWfTwfEMohEFVVCNZVryTQqUt8bi01H6UfBomiWM9ODqzeKxNdXNjdbdJRCsTqE8QWezrWIesLwWaY+SSlqrL4Z
# DATA IRSgh7BVrj/WtdbgCHEACJ9nd2+fS00Daxj8LklFAMLkUh4gA0CW2Qg9DXrXW8uZRPRobXt7bf2BHADelUFLAZivx+39yqD7lItT
# DATA 8L+liL1uS9L9upIctYXkgdJYp3cIol8x4DuWTvclIb6T0rVK1Z87KN6yIKCpgrlwi14eA54hQ+pLTARBdjFWyOANCTgI7oEYqq1n
# DATA DpxXEHWMHdkFJ2FMwEL8ZNg/Oe6CI3DDchFU3pENfJ1UUfgNkjdRib2DoHKlYCwBfJKZM+VxggtSRkLQRHT98hywgcXkLV0pUHw3
# DATA btlYuZFX46KQSpabxaah6VHLUMze6QgOXvFeb2BCPBIgHDObogZ8rPpVsnt1C+IExH1gVedzIe8F08sAtoqGbEgzFL1p0TtX1Xq0
# DATA 8Xh9Byp+++Ha6k4gGRoX7xjucPak3kvWGqJ0e2uRiMBGBXJIUO9uekmr/BRpCdRTXoQVxD59VZJLwacdXQTFrPQ6CEfATpZVNOfO
# DATA mveJp44ThstCohg1sfzz3Ad8BcDdbqfFGyluDJ2T41FSkPboYiqqBQdsF6ZgvoKSQBzxgbAhV3FUIP6CegPp1inRLVwsXAeQwge8
# DATA TXqgmDAxblUADAe/ROV7aHo3ukbRFaF+oSMIRcTiS+bowC3UcXiNAvAOqHo4KLNnwu6AryEsrQ3Hmx/rIkS6OvJiIeKAjRIHn7tT
# DATA 66WO1NgCPlRGifAjDBEk+3WFoRGXy4PhU/GFWzNzSWMaqdQS5KEAAVKEBAs6+ckpC4yG5GJogAAAFzDP+sCxTlXeU8ELcVN7U9Id
# DATA xHS2O9EEsGNoW+22xZaNw610QKkipko8kL5xZqQhsERNKZu+lIApsTWprgCj0nEZWno0wV4zBTN5jUdc7ANdU27MEte4YbeWo+/V
# DATA bAGoFt1e/O5dhVl+pG0KrBslHOPdMULsoD4I3PPjZvEvSG6SKRt8GUn5aKJGqqpislutnlixrZZoQv+AbMtmxLK4WEknO/WIPuLo
# DATA N8xzjqoORS6sy3eEN84RZpnuvmcU1n7S5XZ7qglrWLLK43ed+AQdsk760o7fZjRo19xWuxZ3zifveLv3ZGgXQ8+CEABe2hThxIb/
# DATA SNnN6SnBWmVrwvATFuGtb+y01tbFQfwheIPpqqWaiEpuxPw7ANPhPaGHBRy6mGCkmhLcAMzz8PR4MYU7B870oYxT8oCJA0uU4/kA
# DATA ZMaIXYGnk7QPRHJapP7WDdkSQxJngBL7+o0RBwOlKOJiddhbvg3pR+DxfK5bYXWHO6ipq60QQ1XYP5waN8wlPPg8FN/0BDgNy54F
# DATA pmPLDVEtUsMXUdM1+rL4S10DeTqRs5U+Jo4wii1afteQEIccC6AIx5HJdfKAD4DF5ZsbKLohxHUM6QrPEM+SKNOOA8IwRzFmJ108
# DATA gMmARzrgGfFHUVm/awYSLILi8fXlxZQ4FXiH496wxpqMn2RfjJqg0J361tbjzR2LM6kmY89EKQQ7LiSoqmoHIIWbiQVMwhNdMZMa
# DATA cHfVuQPtYYegmokdgPHpAZLhpqmAKcu4OOLgFJrzc2O78sOrmYnuH7UHPvdEnTESACJ7kAkBFMbtfcLECXIYeRN1pgbjTAvmypLr
# DATA Nu+Dg8C9x9vvef6fp6FAKvIe9rtZAcTLIyG+9X7WNVcg9bsYmoxQKffxT5pLZ3pHDFdn8ukkH2Vz0bfI2ZCmgzizoiW1yc26s+lQ
# DATA VRVcLM8XEmXJOHIImf1w3O50c+zt6RweGU6QU4muoRLCHH/qqJAohk9bnV6CuGUW1JLXEQghlO1EdgEVEmkdtweiuA7ZvJBYp/Zj
# DATA c+VBvfVo7cEWuphgd9a2LJ6QugbgZ8oKoFvfKP2zN3nunXP64jHUgaEY7pT4HH/vrWXsvcGXNcvEjVv9TPfqmlnkcBiErH96xy6x
# DATA YdkFOLvW9zJ2rZnmP/+OoRzZXPmLNgoIqKMwez0PVZP1GJNb1cK21tfpUTFjEY0xcfVu9poMRGw7+TVSKTZFlUJYjJlIhaxTKyPM
# DATA G4ABGgCGJjTHoSVlh7WQ4j0FYqhVW1SgusHoS4/az0AJBjQAD7jqOXzpHih/UCmXWh+D1MGuosW+EkunkCmrO+b64UKvE0tGKy6B
# DATA 6KD2E0u7ZDl6hIitcEmsKovwpghm4ri4tdNSEUQsL9X8UKe5sLun2llyiuqBB8dxmU8+5ebZrbvnu/xgKKprBhJOWeJWh51AExkM
# DATA BQC1trAAk2zJCpcUEK78RDgTa770JuZsysXqlAOmv43lOTuS0d8DMQD9CDO9NBHUugzugY5aSsa0FXJSadEtsLU/7nL0E0ok05kl
# DATA RechEooO+DPWC+S2YTfEfAvCp267XcBSwiygoY5BTUZ1Er+LAYEkNcIQF41cuzVz+PTOpeC+jSk0RI1i+Nh3xaKrGn0tv8ox0G1p
# DATA huSQK5F4X0ryvfJzxEuJb6HNQ4lhL8OTyTEqEOGq0sYTYGtj9eGa7puffpV2XKmqRFwb8AmNmxmzif4QXDDNZVq5uCZN5YL63gzv
# DATA hI5sNE9JX8IywSk4FMAAdXqDmvHm/foP1x8/fIh3QC6Q64/yTamfIRHi9aXFxbAMnrGsVzcebT6s7+DOby/tfPSgoWWkPKEzpc8Y
# DATA R3U5Cad3YDLBMDlxgDzBBEwfIhkuL75LEeRSghWu943NOq/3oMDBnMkA9WgG8IByrDHL2nLi6TMz1eph7J/AQSsFZAR1g3cX3cQ1
# DATA mA+gRdpN7iep6+314wOvezp3FqfsQuyhaWNSw9oUY28vYXR0+7ACTWjqlXSnaGRMQnCeoNINavQJDvB5OkIMiuhUoAF6+t22aCHA
# DATA me2Nh08TSE7MWguAngEKmHT7p5Uwt0xTh6Qe+NNv5rKypAtuFnkELDFiuIypr2a6kViriGHr2TslhxYZtPly2dQMQi1m14ldRiui
# DATA vTv5eZxOxmOOPIR3tFlwxhDRYlqxQV3y/DznvIzbT0Tn0c2hql5i13J2rlFN0m43/KB/kFW4ZuIhF4TNkLFoUM5Ns9++PPdAsik3
# DATA VI4MzA89aiM7MyZybLUKvcGgGwrKxesYJ8pwB+QqLR2tXRsu44AiYHnJByG3AHNckBwY0JsBuSUoursI27qdDs62qK2AmFIwNiRc
# DATA GPfX7xUztWJBgV3mIYOKhai1tpGiZbLHL3N3s4bZorpAo/zTDc/lM/QZwLJK0XwrHOCqq5q5xVz/QzxfWhua0tJLXwf/7E13WujK
# DATA XzJO4jqWAh1NSqlH88trnVPULtPYa9iQPU2Xa2koXkqfeUlLe1YDUxs3DV3wUh1Qjk006+DOI2fbZdj5qgL3ifX6u/Utp6JXo41B
# DATA V2HqoqDxk6HoaLsP/Dg5OTjo7ffQsQvi+mSMIoRogdYBRqUtDnBHvQRBbbxQdBOoy+R4jK6g8CglzEI1Pw9jYrdguhrgAmWgXBar
# DATA ZbzCpTdTQ8BfHtkrG+Er55khpdwMpbvyfKUDU0iRLl1ftbbd9Wdl1hPu06UU8amSyLejfk9TdXsq+bADTClVDT9VZ//tqOZNrfxf
# DATA igo+l4x7lQr5Kc5LEHBuPTSTGj6TgK9K+W7o3S+jcXf11mk7+kv7neXCJs/QWfcGB8OQZp7DSrPgwnUkEiEA5S4jOZpRzw33TRNC
# DATA SLs+heSKV6I4x1aw9nw6CV+x4rwVttEbak2issNqTnUcapq0ip2HrNsh5stqdWyNvSuhGxiQfs0Y6fD+TVFqbtZoA0RgY2OH43Es
# DATA LqqfYEHs7zbuWfukiUOAQcyttfW3N1pviwXO5QFlF1PjSQIF1Nd3tt4zS0DCdhy4nGmiPR0mSedwmJvp/G+vTzsHg0F8uudmroiL
# DATA f9OJeyi3z8cvfoV5uT6En5YHQ8q5SKYErGXATORSPJNyWwgA0L6yDEt3dOWq8CZGFNYgqjBPyM9UjTXSMqur8Xtor/1umqpagwxo
# DATA UyLST8rT6Jne0TABDeIFaoGEkZCUOzS9Hi4czHOkaD248UOZmEZP05n6el7lxDZnssBzFeIhXuF74QV8vju4oUIA0tsRyiptbExe
# DATA h6Lv6aNQsN7iTK4+cmHCAWmrvnL/vXiWpsx0LLvE8cxysGcqUJOjWeUrNT17l3R0MkEaArUjm/KibEAoUHemnYwuXf2r0T3SKkN9
# DATA lGIXcfGP26dw3MKMS+1o0AXc+BFlidF5lipzU7Wzip55QGthupIqGvmUJAMl7GJx6WzwG+LO/6yZsZVjDbLKVSFXJ+SZ+/Tiyxe/
# DATA jmgnla2mdDD5+K4+wey1hWRVMrYuw4opAR7D3Ng0Dn5bbDmVnt3lCksoPO0zETRjc7QerW0/WtlZfSd+mVnmxEowyf968Ts/W+pn
# DATA mCkV0un9klIIxlMmdepxLY/Jc5qo55hds4W8cNGpOh+qN5DtxHf6yU5FVJxavJs9x8n/YKTRcR02p6fTyfYvCFsG7EQjEBJn5igK
# DATA tvo8RVy+hGEnUxv1jRrBX0WUND56EIYMBBFGqGHvRHunFGM6GvYGk0q0KQYBAomjTVS0LAy6EzhkB0plZQNEpw5LeL4RdUT7wxHk
# DATA NVOKzk6vfTgYJpPePqgwJ0PaX/ZlWvRLmexT7PEtE8I+vxrUWA5TTV+X5kUe+ZNvM9dMOBx6U8oVXp/C075KZWwyadncVdKzR8uo
# DATA uKZJwQD87fe2d+qPWpsrqz+AjCnSs0kcBDcf78RZPQ3mTTXWwCruPJv2Mhh0iAAcI/3rd7JqwvGflrHV2KZkwlY+9QYVVpdS7/HA
# DATA uQFvTiL0y/mH5JKg4DglFe/HvUQMwqEN/uOplFKfVjlgBr1n24i/WDBzXFZ2jigl4uGj3rO1QclKgFnBl5BX0asyPQACA7Qm+Gpi
# DATA KmdAGwjWHl5xrouL2A0GFA1eitqdDq/35GQkWoWRIOrFYuAdQG/h02nhjmeTDJSt4KNE2wsYc89toSHh/KGFcFrRopl3gNjhsShT
# DATA FMOqTs+8ai1CQiQY9U9lLJlYAiXEEHPe2ht2Tm1cDXxInTgD9ojuoNOSuIIFeCrtIQJTLMSrBKFZBkAMmRFTAioGlJSBAiyIxRJC
# DATA LCLaQpy36ofdweFEStxgzIJ+u/6m+Lp+Own1/ikapknEwDKsIT/CyUujPzMwPpuoTDgALZ4RbkMe5PmQKRphBUA0bY+7LUYLwNZw
# DATA bxkfwQQlJogE8c89BCTGkw/WUEy37OK+h5R3e/EWCFjSvBW/vbF1b+3+/fp6fJ5DxStPFzIbKfhoPqjvkLct3iE1M+SLJTkizraH
# DATA 64YtA6YZjRv7woVDZHPUT+kIEhB8CvECKLkptH8h1c82qzVKiw1FkxXWKbN5tS097KY2VKIzprSH3mxKeKeFbFxwwk+E0+HyNxdB
# DATA lj6mWD2in9O3xcsPIxEcR/PO3hoKJX/J2i13ZIqCvRTtByKPc7Zsc2P7ZZvWR46sKMxgQi1I4Ohz7kYzk8S4PMKWVmGeFm/bGbcH
# DATA yUF3XK7D5kaxgqx+47cFZVR6iWCOvYlWzS1G34NTS0E/gypLGyT3yoiZcT4NBESaPdx3EPbTaUsx0x3DEGGhZIkIh+MzYbzQV8AF
# DATA AvFOMC6eccm2uk96qF44/7aXbIgwsaUvSZy4+Bba+xRP+ddJlct37v4VESXMWADDQYeGfRO0qTk1x/9DgxqyLU0So61YIXlJt6uZ
# DATA n+yXL7U3pBI5iYXX5P2fgbxtNe63RNgmTXu2maug43SZ2joc3LYOB2C6e3vj8fp993DwjapFrQZ9lzx4lAIIlpPpW0r6nttin8pS
# DATA I+k+XUKX5M6jMRadYUvIgwAPZ50xzfvAE8IPkFpFOubQNPle8/CUQgQ0XlFQfUjCxvUwFqDzcsja6d7Hn4XpYcuMKbi9sfqDuknl
# DATA ZnmWxyh63JjKp4lUQJGLTkmqYQhzHR+qBouVQNd3TccEVlThn9bBEJMFYYLVHvjDc3JNoKNWC6SYViuWWY/HCTpyiPWH3ysr48MT
# DATA gDHcxDsq0xZYSFtCBtpvtYrGm5CfrNXmVwraxRGdNzdRA85Aw/hLnM+Go8mCctmUlptgYeZOu380BGTjGoEco3ionSYdZAOESZdB
# DATA p2IoyhIJE5+VoSXNzG7IOMjMh0h5Xnwz7X6/vdftZ9xHM1t2FeANml4Aqk0z7jN6b8YTjEvJjeBgVn4W/8DTUv8Eoaq4mXZPemxj
# DATA XXTRJbfRzbf+DM7iWyeU74bcSmhtK9hqyBUCtKKTKoiKKnYorI4Dmkszb+BbZN7Ar2LA+BvODn/HmeDvOOoSHT1cL1GQiTMJwPtu
# DATA VRz8hN95pPkXj2p2JR51WpBuNoSrW3WuCnhF6GIRW1OXVaygw6octuzCzDWWUaLGn8CL+LPX0XMTQqUnvbRbVHHub64/15/rz/Xn
# DATA +nP9uf5cf64/15/rz/Xn+nP9uf5cf64/15/rz/Xn+nP9uf5cf64/15/rz/Xn+nP9uf5cf64/15/rz/Un9PnfeAaj1wCgDwA=
# END_REMNACUST_HELPERS_V1
REMNACUST_INSTALLER_PAYLOAD_V1
if [[ $EUID == 0 ]]; then
    bash "$directory/installer.sh" "$@"
else
    sudo bash "$directory/installer.sh" "$@"
fi
