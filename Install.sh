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
HELPER_BUNDLE_SHA256='c0c820c09098bedf943b02d2ea8a5b4682d29ce1549def8dff2b36f558e0820c'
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
# DATA JyRG+nrNN+8SFTbaDdC/N7w77we/+/dt7H+jgP8b3P/dB+0sb/+3fmf//1vX//0Ma0UEM18dulhIwpuU/8XSQcl0uiKFo+6n4zHV
# DATA SGN68sMU7xG8r+4vX8+pvsWLxSxVXy5/kczVZ7zoZpKM1Nck/c2LA1+tlslE1wcOFuin0F/j6dz+ziWDMT/hZG//DG+9KHOYVbzn
# DATA x8dnByeYnFH5ZvZD/+Tg5dHe/uvTs+EXBy9eHZycDr9sfQPNDo6eUZsf+vBpuK7V3tH+F8cndKM5uWrxhNhitFH9dFr7Y245/Oz1
# DATA 0bMXB8PTL/aAy+5W7FtAKj/aqHnPD18cnGI6SiW/wSuc5ymqKn6z3RJ5p3nZb46WYF9eXDEWG76jDVm6PXKiPuVEiW5p2d7KhW9b
# DATA Xs5AOTW3AOHcGnm9Clh4qrUxQkuJowR/d6xjmpAloPlOy4JRoickBpzz3TKl8Hfxk+FH7bGq1LyXez8bnux9haXl+24RDXqECw7P
# DATA 2rlHuZNlURUXW9U1xMrcURwCHFWnIoZEhui5uuJkxJeb1InAdZk6ua3E6lTelW3bkCO+1AAzqtVlufK+CO/hm1jdtrzjrS1KV6Fa
# DATA U+o/1U93Nq3TD/j9vLF5Yf9U+7j2aUXFSO894yD3FwjzEqh0cSbM1x/iDQmxus5DEjUx7LOkqyOrlU11iIZyL8YJHxFbruawebHG
# DATA OIZWMMIrpRexHlGSATqwniNXjqm2uE5Rzbuv+oA6u2mgUaU7GxXdtbOODAPeSZPw0bGF/Qre+ou4HqXppGo6hV+tmehS2UAqtOkE
# DATA nSwRdm0C48dqFXmHhpjSVGUeWfN/4rfuW4xn+mY+WY5xmi7jhTmjJLwWi47MnDAbfa1Le1/Ok8tUZfB82UNu24hnEWfvAFt+MMf4
# DATA 0NzOVAahWigSh8lMHp7vbOKpHuz/gkHC52UllBGsKj60s4pQZDzbO9vzK1JB0d4Y+HB/b/+LA9+WA7RB1PdO+472AvZbqz3mZP3r
# DATA Wfx2zveGOLP05aoisx44LxZZulIOEwFlFt671i/lQkajY8hYwSwEBcLlR7ycC7w8fF5lNuR/wvxI6FNB7NCovJ2D0CLl2nlTlqQ6
# DATA 2qhs1M5bF5otUnEoze50Qss9A4BAgW7KxfQGwdusAHfud/EzDFe3d5Wpkxyo6inT4G0yXU13FZM3HPLBgpv5o+VF/H/B2KbTDlgx
# DATA DHNSVpNgQTUdzBl/69A5UiMPkM5h3StAfDU/yLBZHEzNWHQF3q78TKcQqjIT6LPl0A4JB+AK8vwR8FKts2Wa+hPMtHGpJC/r9HUL
# DATA XCejugisSxZwePwBRu+0B/2tx+BKOiqMLzO2zrlhz/q4cyxiEvfEuwobsXSHtgibOlbxN2G4iq7VcUfXlcKr5+qtiwf31etZtprP
# DATA KRtV7SgFd6X2ry9hGTo1k4vvLmvLoXK0WzWag6xvNSQLLbpw3K32wh0z1p2SPVbpKXqqKk/JfsO1JYVbnyrkkijqaKd8Qxq7H8y8
# DATA XGErqlLz3FQ5pQLwqZxC2lg5EnH1zAnRzQtYY/hpfvunoOHX/lSUzj9ljfMbUDlrcnT0EeLQwS4CRTVzCrLWwiIXq9BIRJSR2iKb
# DATA Q+8A8i3xDniYLrAHUz3m28KtcmZduDE5qcodMyyYk53JucOlgqvp/9h3GiEdKIb9LeHAQnlmN2SrqTu8owMyAai6HUhhYiU8go8x
# DATA ba3jorgVLFnEleIloQzYWl3KkknZREcOvsPV32ERRqfndXUmPq2ji5zR2XI5wPOu3OyRy8Yk7bFYpcc+A+RweL2N75SlIffVVUVJ
# DATA pEnYlYuEfTu96Iq/bLWQpMA6Ra6aQfyZW+QVBGpexq/u5wOuwwXx5DAEP0q5iBrug4ojYoTVfLSrBY7GxP3nmYvaHl8svob1OD0X
# DATA WZC+/NIWx9Saj6zUCvXm5f5LhNyldwu5hTbllaLWk7y6mnGK95UC7qyLTtcQv75ur0A2wL7MeQ6Z+j1EZopH65dKkm8LHeAmsl6B
# DATA TaB8UXXWWGp1e4NaTWn0Wr44hpRCNDCsqX9mjnTLSuIe/fhjmbmCYQfHuCsuvz6H6ILuHL+TlGlOr6fFrlq0ota6lm+vqsD1EVTR
# DATA +qejOIpyWr+lVOfsRjkznrMd8xX47jEi66C/go1gW3RiDOOgETn4KnzPJZpb54OdixKD0DECaRusN/kc5UgNI8qFfEXm319XXHW9
# DATA 0FG4K5E+v0jkJD57ahujflesIhmyrsnVytcl+wAduI3P4T94fJn2fTr6+W6SNj7DdT48rnLftVLLAUgqZzgo11fecBDN/REy78Cd
# DATA ZlYQe0oFlDPLNAtxDbOhUzIJHJ5PF+xWFjtsBkkGtoFlihgmV5CqOAhULD9WC2xQHpCu2HmIq53BHEBc3eYXMcs5IrhTEpHcfanL
# DATA gZ+B2SiVfvWLDSndq72M5okSvYw9rDHypGLGaejKI998k//5cR4IvGa8QKKCx0r+pAsKF2uECwvl8Vvy1dPMuEmNKUvd0HEz1Gbd
# DATA rmhV83ReVXyuto6769ccNq+uaio+1yrVLIoXZTIlDEBI2dXwHhIp6Wo5X9G5AUOYtQdomN9RpHuzhnJLZYCccHxIFOS9WrNxygeN
# DATA CJizYHEIv1SL+hw2JHqr80eEUH3EiIW/62gLdR8EQbcLf8qO5WB2Py05vl+3EeRKF4tva07Hv1WJkaFVtoizrMp4ww1MKjdWVCCo
# DATA dpu6orYIDRYUumobLupD9tmDrjvq5dtaNfSSn7PHBMxPOBLFnkMqiIKNGzJ15frSLrb8myLijJjCG3kZlecJ0PfbHfovcu1m80J1
# DATA w/YLPcAjUMHsMkbvuC3J6viCW0/SkubQkYICg2hKT+P65RzlEjuF2tt7aZ23WjuqlWlnblnQBSu0h/KJ/tRABwIX2GD9pabZCcXu
# DATA xP5x3q6UaHCKTHIGjHanoL6re/ry4OT08PhIDcyVPRrsE32Mq096lUJiHM1Qv5WYFVou5ow6y5r7Viaciwm+O+gxRtxjWKHtJraf
# DATA KhLBm7Wp0oY6z+RUAV2zwA7hEBmasirOqn/fmCKHkyBG1u+xZGLbu9oVifk0xhu5ozrNuyV31pq6bs1jXWhY8PGuUuhAM3Gx9XYc
# DATA 3n53rwByXF+1uztr41Wt2x5wknV6B0OM6l4nZD+z5W5bX+queJ6UQy64ANT6P9LFb7kLdM/a22/ZJHxq2zKArGf3s46a8xrBqW6E
# DATA pNZqi7C/QGTHkNkiSzHlszG8SnwLa/iTIm/L2FSdazQ9wvylG9m4zNGiaqCy7nijOPM3b5tNjnSZNmvqAD1SBJqTauriJN0vm8D3
# DATA XP0lmhLYx72enO5TBq7pBhBnrbv3UGGcwglw07gspLO2/uKj0XAZz2J12Y2Xu3W16HPQB6nvdTeo8pOup0GdAdTn/uzDgCVnALkE
# DATA 1ytQseLFNRfaigLMCIksoBu+VIrzKXEkg116K1fdUD3MXG+SpIQ77KkvOQx0BQPAC7ouLNWYimguTQ6TIZFGSfmi/FpXbZ/g/fXj
# DATA RN9bTwox5hoFxGGoHJhKQkLKxM8Ylh8nb3crDTHwNjEKkix2rQ1UW09Zv6EzR9ccN3CKPHKYkOLbj3lPO3G6Xbe9bmqq/astd2/p
# DATA hDTTZ+9VD+VFO4Q2hTTR7onxQ+lNzfSkQZlpymn0jr41Dg5+dngKW0K+gQg/ePnq7Ou7e0qsFJ780N+b0V1LVvAbr2+ar0aTJLui
# DATA bZChrDd7QN0vepVkJd3NF2kIVgoexqfyIUvYMvEKmAJf6eer4JJK7MDiD5KmVzb734QZ3c+QgFLUcfcS3sT1UAj3ZRdE/+uyqtL6
# DATA GDh5TYfrCyQ4zfJoMk/k9gpzj8pHNiexflfI1W8iPTuVZcz2fzTOxYeivHtAGshCJdOupBIMJ0c2FtPlIrY2k+1rcFWPtZ4MIRLa
# DATA 8M7rjgfXTlOiF3S4HkzL2m+l8EA6V7Rmlw5A64DqqWGMoFLXetcDBQPyNQzubUxYenRrCf4+ujnS1LeDhxek2PyB0gaqmoFGJFWL
# DATA IAQasiRrS9cdEDV6Uv4q49x61zHmC53YBQ+4ZIHSeqmppAlZBpquesD6Kn+xNGIGidXi2sOFMJg2/xc5YpBPvf3+8/9brV7x/H+r
# DATA 1f9d/v/38W9jY+MkxgpVfraa04U1cWRVRuYcbqllHaBTABNCI2gcorIxXk3su2nvSfendP1vkaS/Gok+o3+51R/R5+p5Jwevjk8P
# DATA z45PDinTnc8jSQkY9DdcXoWLRpI+maTLJZj0T8wFtrpMTOGn/LVN6/soVpZx+it5nO97koIGVgZV/kHJLS7cGZe5uX+uqhJO8Zf8
# DATA MPQ79Hzn8Y2LhFQLn1fL5TzbefLkEnSR1Qi94nq4k9wk7pzJGjAf1QXDcecdvtz7HOsP5s5BiB9p57y5uR1sjjn5p+Y9O9h79uLw
# DATA CHPgKYarAi3zNEuompK+NcFk/1V+v+JcK1eIBpvLriVf+vcrFPxVhdDzrRbSbEc3U2DADgsmQyzJXeUthenk6ZIyLoo3vegSPta9
# DATA RvQagsvvW+EEnaaNUSB8yAUjDyO+qTEfd1B4taIPpgtSQ60e+e4ChvOBm3CcG1erFiAnsAhnwWVmKoh+Unj+jKxp08Qr3qNovfHI
# DATA 6xnSxSUFvsy1Eg3uRC6ytGoP36D39BymIMXaxu59g1zs0aYlqlFns6BzvYiFgqzoa5fLG5wuHOWetyPPwNz5KFvR6rx2YS8oAJ4v
# DATA tnx5SUXfZKSEndJ54K1Z0kEu3gzmnsW7nD+FZASaDmiWktWEI9GVwdas/GCSpUztZIFm4hKD35Mgi7NGrte96xTswSB7gz0/o+KD
# DATA 6LnhDvDsGb0HHfk/xwxl/j3CjuPJ2O2sfAVL58YJ9C4+5GkJ9i5KimupCpbWxsHUejwJk4TLBoo5dDfjlc+1mu0Zm+jYn6KsnTU3
# DATA gJaufdmtn2vhOTdfLtxoGr+kjvAQ2qsfoxJcJzE9ZFU4l9uHWi/f+tBpIpya4Tq3kutfN0lKN6YpTBfjBFXrEhzV1Y93/WbekXvG
# DATA pS2Vy4CYnminoGkEESXRgHIP2ntk7pIhx8eupTU0FqtZ9VwKWmKRPpzeRZ1TwMSpGwbzJV4ALdPlHzFSoj4yKLtTUPc7zboBvOZk
# DATA oagRs2UErSkPp/v4RByhelgSWGN4hg6qOMr0nCfJNFm6uZlWhnl+bADJWkFeEreNrPoI+T7YRpw7qm7e4/u2+JJRJzQrzTgya6Zz
# DATA m8STiI9C4W0E8OYOv88xXxkLaxEOWWopkz6h8vVCehVVZzHgwoq6kLmTIqWWmmVR4fK5y0W6ovsT1MxgCPvKP/WivjtbxgbTEfMe
# DATA 8xfIvHvXINq7w8Tij6lzFxxnRXTv7oWHVav0Itf4lLK6b+J4LsDh5QfATNW+od8sXSa/iRCz7WYBFw6KFXFaQ1q2tSQ0Zu5RBfI7
# DATA Wy84ccP7Mrl1f8wAH8xPeCX3EVhV1VUXyEkS9hHat8XmV45TP1XZcTsdWsOy/hJf9x5pOw0dhXSZaoQH9VifmoqWX6lZF6hrTo4A
# DATA 4LruPAh5lANbk6IawNCk7t3lzJRuV3bcsEQGFXqflO82Vel0CZwzzO09l+FZQ9JhPrTZ72NxOk9NjEmc+yhdzcjSdDyR0sDRe0s2
# DATA thne0oL5sDHeNweC8B6U8mZei0+lY+xKTtHY0Yfrjk44+9aKvfIb53f1T3b1pt8pK8l5omWmoAgYD26eaGe9cGRP7C7Yzcj648XC
# DATA 9faOoN2be8ORrhlQwsUfvAT9h74Wb2N4H1G2iREJtmWieBKjTfsUeIpPRXjrih3OgQgpdVBq17u6XmF1F1Oqw6uXppbT2XhJP9n1
# DATA W48LUlp6xKn+WBa2lOVhNcWsicw6TFcTvj4PnfCTW6XYJst1i8P9jSv7uKgA8juB/c72zmhTWYjhqa4eTLemKwabo5RK7bu41r91
# DATA EV7bJPo2BX1Z9mBck69i2lWW65r2yGqt8rysAFuvKxvyAV+2ktRuWVxxCau72ugLyez/9ZzDukjDb3GMB+q/tAetjuv/bQ56g9bv
# DATA /L/fk//3S4mq6nxA4RxykRc7XcX2R4UFLHRmcPf5e3N1W+51/9b9V2CHvQKT++0ab7Dl+5V6LXb9CT7oTGqrnOVir8NuvgyFlRjN
# DATA 966Rpnv/QWZKTLpazd6Q720JPHESTEdRsOMcUbCsvRrWyMhHaBkipQhSf+6RI35eUiFDhbw5VLUMLoEfZWD7KOVHLm+m+ZgomZXO
# DATA bmn51OCJKszCl4EUFf0JLG7pe5o/brKTYn0XVjarXK3JSYZcEYBOEDiPhfL4OczxPnXy/X95/0uu7a0Kef8d/PmXD3/54c/f/6NQ
# DATA 5ub7X7//W7zC/v0/YCFwXclD4M+sg365K6jl8k/7TJ15JudTH1Fm/u7BGVCtcZkBlR7HAuS/fmAGlDhN2um74LxCad0XO35ARBog
# DATA gTJp8Jz4s7lIKJCloCs4+Sah1RwXGJQDc1WfJQQlJ3pmIa6YHjRP0PGGNHPO+HDvKcdR+GdyRgjuHB8mB2wJNn0anC6USWZ2FnS6
# DATA sFvijQ7J0mooPzx4FvD9/6XwyvXcCeu//vAXRFJYyR0+Yfn3D39BNeE//Cd4/PdUfv4f4aV/4iODJQX0hVgsEOkYAloCwNzUnbJM
# DATA QME06neRcILFFD7cPQjzf8HC879GIn//t0A1CMuvuSw+lqUHSrEK02O9+/f/CFP5S/j+V2vhJZIBCOsmskCwn+fgvijPCJPrzsZW
# DATA YOmdHuVu8x1s4rtNsEdWbzffYYd3DeDcjctfVHLpWHPlwhjfE8Syet55x1Dqun8XajAeplKwYkzYgC7OoyVQJ5Osh2xMOOd7H5Nl
# DATA aXMjWAhYhl+9/6cPf12yi/+mUis7d7XmzvVHouP3JRpW4avZ8yfizfT0hZvswPi2U2NG+zfv/x6+/PLDn/v4Bz8AmcHs7uVZjz/2
# DATA 4kJsqgDgbWn/g7237W4ru84E85m/4krulYurAiFSUqnKUKGqWRKrirFEakjKVWUKwYAAKMIFAgguIIqmuZYTJ5POiqeT9MyHXjOr
# DATA J5M183XWqlTsxLFd9l+Q/sL8kjn75Zyzz8u9uKRU5Z7uuNMl4t5zz/vZe5/98uw4AoC2BRZWgn9qS9ilR62O1N8keNa+xoFSdgh6
# DATA rMb+05e/Uf/vywprjaQYk7sg/ca+kUum5jX2RgmunngeItbSc6LpB9et/UIdgJvMPvOb/cnpGCj6TTwSN4PDgJ/TzBzOJqfqStTR
# DATA n3QWsxGTU+rCW+aUiK9IOqFyevaBwOA8FwVkVyPEyBF/zoT4Jy//Wf39dy+/TtQM/wLTj/wcs4DATvzNy18mHw/nnywO/QDuYj2l
# DATA GAPFuCIiVyYRHLDIAb1GBAcNpnbjxu0rnRfeDDCAn5RsEhYBtUCiw1XUmvbmodjnJPQBkpc1fYmvRGZcEfmtjFNrCT+KjPLvkSH+
# DATA nBeJcqpwDpRELRSdEXVmEqxV0cOEanVDKXR3D6To1faNqMSaWgWc6QB+cwpcPmCQ8K0WyEMHWhZq49i15ATCCW9cZA1tZz3Ob9zA
# DATA l05UDHfESCWYgRUFD/NOCyJePIzsuypMrDeFQ9fUOy96JKEJ3JJNd4NqYAu0aHF2qBr9wxSQN8YITeOUW1G91OJTuQXdhC6Kb5wR
# DATA EAoDTZ7zos35Qc1nk5zJBUoDaene+ttQhFH0VZ4Zh1aQbKaKgxQH+5FS/vxUYJPhqJa4AzhSJ4/JkTsr1QJ6t6CaUCqNjPo/Ya//
# DATA VA3kb0B8UPJdKHqqR18psvJT5EO/9KYExFf11au/FEcRHjpXI6Q3BnZxeHTW4ThZBhqTe2YYuVqLUVVBMdn7ZGNVFYrRPSF4f6VW
# DATA kki7IvJpUeAydTCdNZX8+IbD7NF6gT4Xi5PaCcW6m8ysoty7RbygeBe//Co6eDVuWKv/gHLFbxLItAUkUz347ct/FXID0KjcsXNW
# DATA DOhn0dzRqdREZHzIKsHRfJh3uof5ZLSYszN62migexS+BaDLvCCWX/PQmoEQwLAAgROgQQWqC2DqQoNCpNodar5Y/Pwdbv+fJdGJ
# DATA /UUaHZceQV6paeBtXwETg/xj6ij9FWRAo+N0qcaxRdBZezHuYJ8jJ4oYNEFqdBJenlYWZ/TXk1m4y4OPNWxD1A+heOYV0XAqWiLc
# DATA 6rKOObnGHQ3PnS4d6oFyAGH03cVUoQMmOXQ9a7cvcfiQwBg5Bajhz4E5vPwnOGiCghqa+zXcaPBYahGm8EJDDA6pYxHOhBiYTacd
# DATA rKmsKLquBfVcfXn5PvPnatT/RAz21f+k/v7lkpW2kE6iyxJFQztViluBp37VIWJSzSm4ir6rLV/j/wzLCncytax/TpoZOrRX4DY4
# DATA NilDCb2nDVEm5uiyT7Yp1/hfsPdKHvqd5P5ISWzDnjWCggY7Rxc6aouZ7D3rDNF3ShmZntXDJOqORpNT0gH6E1fXU2lu+23jk8qu
# DATA q+vtC8eWr/tuT6R5hBsOvRX4osAtV3BnwqyM/4Sn7V/gdBUdPS2ogSdEy2l5JViXc1+EJneKDUf4VFLCJDfvdnKW0PHQ6Kf6DF3E
# DATA lzXvPh/0a6Tcd1f0+vXr96FHuDbqnC+6I6T0fb6nsJf8WNs25sdd0FhwdBs5LlrqCsYTlycY8CnO9WrxiEJZAI+/dlIohnrRw2CU
# DATA oh+XYL1YqSJ4/W9ShXGfgml/qyWhkUqlDo3ShT/Qz8MKnETA331NJYPNRypP3T9jLlTQSKojV0FBVSSwXAYgqpAVFfqHgJlIrDjY
# DATA ClwpJqzHnhYrbpTAPPmJ490WLe53ylJTwrHStDUPmrdQSVBLD0eTQ0qEQFefAg8YYpAVYae8mbgs42wtY5yurBKAY3GlK3EBEzat
# DATA FuMMa+AHlxbVfi9imi+w0P3dHwIzA2u3NDHy5NZcOohiOeQyR3GJgHIJ4eTbzeBNvjdOFK3WPOJJQQUmaRUJsc3xw0uRz77J8Np5
# DATA 91m5z5AxiFarz+rY099HLnJX3VZWUvvBVRsWqjqrFta+oVdNg64Dful70jZHNonQONMiuf4HVAWZtqN+yVrNK5aM8P8gdNg8C/Kx
# DATA c6/gqJhONePgKH4K9UCpHk/GTg59ApGI1fol1fk52vm33A7aIddtTyvL/YnT6snIvMXcPv2Z0ac3ZC6eGhE/hN1lKFLAe/26iQYU
# DATA 1syiODlJDseNwwWgthRUnw8K69E3NX9mzBVWT0xQdSyfvYawqUtAQ/IOLQAUYfaKbeKJCntKGwVQkfD7bIn3LjGjvbNc3Wg2X6j7
# DATA 3foVfQ6dbEa/D/8/CP9e8/O/rd25feff/P++Jf+//Vl3nNOhVBdayoGlGBnE/+Qc4wDahMFM3WBtsLeiUyA5TxZzKou4IqoI+Ix3
# DATA R3n11G+9yfTs9ZO6DZ+pzptf8+68eiS5TvU2G4HITcgz7jNwYwbLLPaHn+GIElsO1Sx1+Gsxxr/dFHJwkCkvy1gxyjkEVsFhx1t0
# DATA B3VpStayaDAMG6NItR4qpWwTo/KynQHpwT/M2EY8gfHcbYmZ/hNFA3SsguLesDpKluyB8ip5ZMgDybyWDlqdyEbSH3afjSdKsO6R
# DATA zkPJzgg7M58k+fHk1GwUJHK4UVCaXXBPKIAMdwzbvtXHZHnCV/VkMqXd6cQkMoAjTiHl+JJ3GZ0Ex1U/0Dct6/7ZoExD5mUpypw/
# DATA G1W0CuAt8qfsPfKvYMhzU53okVE2hKXJe8Ie/N/qsvCvoGELGkITILipuG5t0bQ+Op2QhjuyMctuf8w0wRFDRMlOoMe49Xq9LrWP
# DATA WfsouFWQPvtr3+1CXcde/s51roA+G6hYdQObd7oIYCG9hvlAmLx8cpPZ5H0d2Jw16z5cT2xsA+Mciwki1wz1MUKad+eNvc7Wo50H
# DATA mzVCOp534J31mYWCf5isTRRbLIamB6c2/lqRFrh5T/BuO1C/quyY/w1vqV+qeVRXUrp3/gp9bH4LOqTfgX0ZlkVdQ3+tZja4k//m
# DATA 1U/J/g63738hP0Q02P/61X9MXSDIDs81X1V5th0nixQepU27HwEOlGJBmgnBP6eoV+WfyY9hetbXMUHjc3XXArUuz4Z6gFdMgpvQ
# DATA T9VvPwlIvF9Nq0tVE5r31BEYcqdQrhvPIR7cA8hegE5FuMoO1BPU9ta4fBwKm7MKwB45moBaXROdnElcID9iQ64CkffT3sPt77n7
# DATA yehOTZHdzY/DIubtg63dkrd7O/e9+gs1rtUJJGw7pEpfwqb7ldySZCMXmzLuSFjSP6Je8hGdqnfeIQNH4eG5xMD+Qe13Uu78Iw7p
# DATA F8mrPyeiBi655QNSxwm9v/+Z/Xf1RMBHitKhvRkUSL8CD171iFzeaqKBu2tKgPBa+WUC+TuMk0d3Oh2ddVxqR/9AXBZe5B12qi8p
# DATA WKRZkDcE5YgJ6JAmOVkaqPwBneN2HZ7vdHYf7Gw//FydVfylttfm/f2dXfNge+ejnYcPdz5lMFV5CeXzoYod4emwbTpWxppz5sVR
# DATA R02k6RSTiHY90U+IOrSdHR4SZG3xMhUxSRIVEVGKp5m6LM39JXkJoqvPr9ndAHYFEGD2dQLSS8WFDOG41eKKxrUXAb2LzSpMOWHz
# DATA 2bd2uHoCCMEB2yKPfn8+VqK4iqry3khJl07LHMNjrhTsryg0HyDQdoZ9CeIeRBeEejWxm8iwSOmASfUy6HMzXLczkzbaG9rojtGd
# DATA y1thxtBgeGZtab2J+j6yItS1tE7mibKiGaVUstEULii5+SQYZA5w0DUeAwDQRnxGHIkuOgpyrHJ6y0zY65XqcKxbYiQrQdXqVVC3
# DATA eiYrdxZTnzlPdVpBovlPikL+I0qA6Dqo24bPtcAY7pJMynf2xuGPEefZdtLONNthIZoGpiaYQxNCBCVoUy3GGuu1nxoKNPAikMiY
# DATA Yn5WkeeUUIZU4muyRiSKMYEN4dfkQG3NJshV0HX/n9DBEH0JUfTGWJJQZK5TD+vgDMt/pYDSTHIXPjlIQV+wxw+NWypjLneO1bVQ
# DATA 3+JMPC2QCpfrCE9tLqzmPgtkYHyHD9U9G3Av+N5NH6EVrXmTctDQEwo60p70cPFxb4qqggZ0Ee2PatqpiyXt8jcLNQvaSg2/p+qy
# DATA fDqZ9c1vdZNYvnJ/a+Mp/lQqT1xTFzKOr2FFlTjwZ+QBTwziJ8gRfpPgQipBhOOWQFR/9ZdocvrX4guoARmzKotaDfqOsXp6meo8
# DATA PNgL8NefLAaA9Ap/Hs26z05sGhUHXKhoKRivSOOkqQLslaKxYjBAsjMYP6+BSpaTd0uAmi8GZ/zUVB2LSuvOVechMm2W/nHtg+bg
# DATA BazIQfJ03n4r+wD2gQ21UTVy9Ay8vtFq3Ph3qSSjkC57AEruGtdKKEEgRTUeeXQVXhBgHSQJMOUpZDTpNKH7QENaZivqyo5G3Wd5
# DATA C6sssSdw/fCPzoSsEyFjdpW3wgb4lQO1qz43qeHVxRZU4IASrYQfSNSN/811jkcDpK3XYDHuS2eVIx2Yhw4c+KkDdiGONsMEI+BK
# DATA oCEXkXPUoI4Ghb8rOhR8MSYcMBmGB4YuDnc8HI77KV4OxHsNBgcl4BZKvwuSsHvfou0AZi7FtKBWExBfPTNKkTe+mWYHt9r+k7X2
# DATA lcfOERYQQXROY7lonlNNF83ZJPUlR/puMuOVFSlwqoi2R+nLv2cOAk7sP0P+yyLrr0AloAgRCba/SHQvErryxb0Qt58Nxy+cZEW0
# DATA 33BYchPjC97F09nkxRkZceg0OaymnnyhFr6V9rr9/llqtYeGQtQ+eO+aSI7bWG1nLomg6ohK1D4IyrKdHjTm0FW8VfGNyXBCVlHa
# DATA OR2rfTNBEHb6cMXFdAM5eDG2xGQcoyY8PCYkhoRsSddG3Sv9F4ZnQM3vi7RZLjIc7w6YNQrgxTVpej20dA4m5ST749rT/AbmcJih
# DATA E8LT/K2sdvDH9xTFrd3LAgBU4dND4+GUnPiP4gi4ADR19OgWIkfS37fbRDdjdlB1oUCZbk24XY8lrJCmWjohI1JTgXcEUB/gGUSo
# DATA JSHsJXmVUL5GYmTfcXBBxQHjvqjOIOlIz1OKp6ZK4BH/rWs61zWFOZ3cEEFAqTmiUEHZE/o+4jY1RimVJ5SqQK5xjtpgrMpFLMCe
# DATA v2X8hBq4aaCBLFn1H154KhqcR41KCD+ycO/IHJm5oxPnnbpcfvoHEI1ARwJyzs9RDP4FSLwo6n6NypKf05OvQCb+HXrcfKWo0t+o
# DATA p79B0Wk2gEifAVGQe/IqjlQLruIUcIRqUfPm1V+nxZCKJmkswELVE6FcDG4bJFgZ84ZlIMDGW1Yrao6kesz3JKjcZMgSu5/yOgVZ
# DATA qkIVPwpkho1j92SVB6qtNmIAG31skB8PM9o3OC0oNoHNB2nU4K/i888Rciekt/XMC0Z798477xQ3gOkELuSKqN7r/LD9oY5jMuvB
# DATA 1KMp5zqyaivxWTHaDhbFdEPj5wieB14eeB2q25wyNp3jgj15sQSJEfAhB6cj/G3ZzSgE2jN1HtBfDjjxgd1raLOwHYJ7LX6gdXee
# DATA sMZMhdDxcJKJgxF4rCeBa/ldG/ZQhB/OJmPU69CMqtvvnHLK5xG5viBYh+cJrinqczPxB/oaCkuCHo1Cg6iJHV/JtWFT9siffv0i
# DATA Fc4xuJQoeQTLSn2BWwd0xeaWaruBWtXuKuJoA8QMdZ81+NhuJPcIFtIn1N5OPeVP5MvvJPvHA8Vx83midx2cpu5ifjyZDdWpGz4f
# DATA cPjseHAKnbrHlzLKiUXW2ynACs8nkzBzzJE2sg7HRV1AfeBs+AxRhFvu8cIFEbYgE55K614XdM33ZYqMHxgvduJgdb1NsL/6Kld0
# DATA LaTrk7kLqhZ1V6P3PccFKUpnxI3W1nSummnSul248Jp2+Yu3aLGMzt8cOOXbGFoB1epDCpYt7BUQdEbBNA8N4i/RD4uhm/JBIqhI
# DATA xTB/qHb9KoZSWz0fP0YBkAEv+ZE6HF5ItK3EnqA6B2mIMwXNHaV1Thmne6kpDngswnHkSafBoGaKBwJjTFqOewN2LBOhFq7XHLtE
# DATA 1KCoHit7TaY3UhtQoiEzh0oWmk0nI/ZpxGdqAVbRm2PBTrIOvKzUIOrYjgh25wGnudfKtXpyQ2gMwcAz7KELBaP8uO/R/XxPk0ks
# DATA 0PbaRNIZkl8ZxkBjlfS2bRSfiOloglRKqLgGKNSqeO2QBzH2uGBCqwifClAM3c6B9ls/nExGNYl4yH/ToPfmtAqGcHDaOD3bsFVQ
# DATA qEHi3Ux08/hZE52RlDwzmMIfNdpG0iKtA+yNTdr9gF77+3zGXWiawdgB5zzi/ELIGtBJIIYsQMNPizirqSvtDd7WH/lioCfNIO8P
# DATA ThbIAFbOqfwJk4RVbrtxdjJKw/7VSirA5KWN+Qs4DORKgeNGd2+/RBZkTi7x04mMI/A5gOk0eoMBOFqFhietE3ZNUHVwquqcDBSv
# DATA 1A/AJwRlVPkbmAr/Ho4R6lY+IpdLxSlmg9PuaMRo4zf429FkMj3s9r6Q9YH+ujMb0Cw6Rluju7biDjnw1fQbm4rybIpRqbJtw0rg
# DATA UAHTqVECYKcQX1O1BeRaq7ph5v9QFzRfCyQvYuaSZdqCaxyqq1Up0GC7kCLgk0JXMoB/+GvrSmXXxbkboB9ApOuYos1+YixPMNFA
# DATA n7Wog8R+NFn0j0ZdRCdNn/WAEGQVXcN+TqBdqMMHXCgD9vZbNAH/Y7L/cK9gUGqpJ7O+McCwJbOCsdQanvTWrDwl9gszI5BpIZ8P
# DATA umiPg5tBvztSX77eDPyE/IrAcvGncEuHa7w/fu00Zbrkmsugz3vq3SMdXWH6acZfc86TGZ9zmLLS+cB2EelIDHz5uP93tO5/SWBR
# DATA OOJP9vcf7wEUDvyxiuP/OVreEOZE2mi+9BB19OYA4//P0cnqZyaWqHjyCiD4YKwVl7fa6oK25Cu2UX1dtrZfhXaoL1/9hd9ttNMh
# DATA qRT0DH7WDFk1G5t++HqAyA55TFn07ty5zSLAi1n3LNqIpNUki8vfS5raosLc2ru2OQ3IbHdiq3Ajk5lCrAMumV9arxm2hZ/oYext
# DATA Pvxob39z42EHd1zn8c7uvpbWuErZDTpjkRZrYaf1vNsHMu+H88obtz5rWnbzhvOJWvRdLqKlNOeMlnY0PNLoouq3Xe1YeC0IcyKG
# DATA 5EMeHWdTkv27Ox3iSoD8bXdw3e6zCx8HA6tD69btau5Df0/G3ld/nWw83qo7JwuAgRgp6MvkM9Vk4FxmsYHYucz1EoltDZiRsj2F
# DATA t3sYRFUTEfXfzl+s0gvrnvAvjOYknBMMJfy1pK5MCYm+7nk8gAfo7g4Y2rtrlxqA7b/6sEofo1TexFznx90ZWWSW+DGxG2PMJwll
# DATA NeeOFHEjgVrJl8YnIyIbOsYR+0K6X15f4UVpe6u3AgcOLPC+spc8O4Am2krpYExGMBk148vhuGvY0ZNcy0iO1mmjgj+Y8a2PTuWK
# DATA F0VmnUrEBMhKn8wwhcZBqsZ+sNa+XF+C1uQsw1o9oGGGdfFKkkcLEC4umbnxBGoyXXm9ZE7KBigkAFogd1oOwi/azmSUd8qIWcvl
# DATA jP9skdDihp5Sn6ZG8vIfUPT4S/S+/BJs07/A4hRGTg5j2t8GkHS/xk/pOQuuX/LDXxloOZoS78qlHqINBF7SMqV6Fuw9rWVmw72z
# DATA GOHcEdtjIejhFP0/GHX+Z3JqyDcZceSssz75BwkWAMR+MRWeffSAnAv5xK06AMJLct3T95C4fjir4bV4bfIO+CpTPFMuE0Go2zlq
# DATA YvDWTxEACGCuNY1IxZryhpOqqVNP1H/B/Z+2f9Pe1V2tC2mUm8n5Baa/hNuU+UkKlmZyAMrF6TFAjzfVH6QNQLRYGgh3i35kFwLb
# DATA vOSC7AoWtfg1LH4bkcmDWIKxwq4vEpeLup7r4RIxk4xo1jdh8GLutCwkcx2nsqSK4VFsDNdaft0xaQ2KORPjBVWjsgiq+IhXIPUM
# DATA lWHLQmXnduAiMJwEvVFdLOlNUY802D98+iF2rBVUTQLjBnSs5e4E8ms4OlJ/g0WGrwwuV7gWp+ycWiqUGXCFzk3nHbasT1saTWwr
# DATA XTw1jJLQSruqaHWsvBICC9XTSquy7JaD5scyneF9KEZWUs+GfcCYVqzbjVoEzFRmnCGCK9cBhGGbOsnaCyiD52eV/GDKAe5pNMuu
# DATA G1QvX8MLLZt2oxkMqXrSEYTgaDbIj2saYsL0vu7LaPUS66m/VgbAhRyoO0RnW64+UU93vEocHRxJ0+3Ia4EhiCkEqvfQfonehogm
# DATA PBw38sGcs//UUs4bRVYPF+YKfZ8iroqUPRUc1PDCudAWBeOM6JrHsYRjHqdvTApg8GolN9jUNOeIBTIhGLer9sjN593ZzdHw0OK9
# DATA 31SCQlo9MOn/MloVIwQQUPvPKO7kHykY1KDSFLrr7T/cU9LTf5FqGxKWfoF3LimHfaVdjtV//6OEh8Q51naMc/LFbLIjJmicyPeS
# DATA uKw9k+q09wYzSAesyvD8NwunBtm79sPki4WAUQWj22j4o0G/Y7bLAW+C8gUt91fxBkNsETeASOp7U1Nd3pDOmIP9staWw41sp4vy
# DATA LkW2d9kYAXdN7M22yLkM0UJiopyKwwk1Q3fPS8FuVrTLzf8BGhFu0kJN8QOD08RevEZxqXcQz6sJefS/M969cGG2Lw+owrbnFgw1
# DATA IDuQJbkKdbdxwskrRn79F98XDSMf/wJVvV9DgIa+1vyqNESMj/Q98kRz3W05CqBgrp1Umi/O7ClYRr8PDBVtR6s4uEUwYo7F1Mxb
# DATA 5m2njvZ9i8yso46KrxGvs+eMWWBWRvO+ADK3nAZTSJqNfZDucQ/cLe5YlB/hYG0aHbHVHwzASoRiT/l+ZxWj+ZCbzQJ/UULJxV7S
# DATA WbhUpK0J/EEb2s+cvQI3WmABHDES314+2qGzctwv6eWqeiyOC2eONcKZmtLwbbHdloVoLLyBUYUo1rsRrLIuXxLp9wf9x7BB8Tvg
# DATA A14JsvKrjeUKoVD6YInnRD0RUsvw6NICXMGq7Ur3UwaC8xxVdWqF/5ksaJ5OAiGqESkh1HR8XYV1/5Kx810Qu8DgZA1LkZHHBuy/
# DATA 0UIAfu7oZ6Eke7TYFfT2BtWmHSmEhOm9wHqC+4kXUh8GZlzGPwWb9rK2FHbv9Z1VUIrnLY1/2XuJPphScKqRs34DPFGW3FTEhUq4
# DATA QoHvpkG7CJTUQq8RXzbXjOxqPJY4AEf/96bsO9CNZRvN1MpKj3INyxUULK6ztU7U6viDm3V1suqtRBJm6TsgrrfGh0TVmDOOeszA
# DATA 0wrse/XKi+M6oxSshKdLQZlN971uRtGg9LYUjVDTA9r+eGv7s872xqPNzicbe59kYQRGZJs61B6x5iLl3IpGg2fd3tmlZlIbmDrz
# DATA 3rQAqCO0nEY1XOKhEWqpQ3Xu2JUmZ1mccBBxpTgLRlz5kQ9fepe6e8AmGKOAWcmrvzNRqGBodIobjfpXKIpIJbrWrPvhGJzLEZX5
# DATA v0Th+M+kN0PJYjoaSWMDdIyYcXvtMtP5f53WTcXo/YB3FzKXFwVsxUayawjRTgepxra9dXyrqvKtEtthzJQBIYo8q3skJqIYxYs9
# DATA btvl1xgnOQG79qb6zGElHtA5PDowJdtypmDv6ekiH+EsVEYRA16ujUIp02PfxL1XKYpulVC5kZWLxQOYqi5qLsuCd7F2JbjcHMx7
# DATA N7HWm1BRo39zbS1Sv0O2bRuFnuZDidKGbTkMi3TTNhYw7wCkdedwgdI7Qoat33r33tPxJRRbkThT9C6jRKqcNYp8rpACRSNM1Qum
# DATA d3TgSvvoXYdYm0V0uWYmScDQ9tATs2xZnMWG8qung0OGOTY0fufBZmfjviLxjzf2P1niy4BtBpbCUPnm7GH4iDtmA4KinNttDPZC
# DATA cRfiO8WdNSgbC9pkmiQCeZcKRXUyBFqKlVbXz3MX/IgN05CMLiU7Tj/UdaB3eFzwJGO9uA1RHQeOjR9Ii2Mud6K5ztOPdne29zub
# DATA 2w86D3YebWxtg7JR+kaIkT/e2N58aIvpN1b9AdZ7uOY6uBzqoTeJFNwF4BqKOC7xf2hnDm2FFrxLmx506CrA/gQ+ScFeXmtVdUxw
# DATA 5+wg3XvyYefxkw8fbt3XU6EbwoDaEHQilCmLwtYOxhTfYOblwDV6oap/jGQPVT+n3eeD1Qjkt4l8WxGCarBXIxtHeHxE9w0X1FZH
# DATA eR1pEY6evMO0pKOa577YMo5rxaSnYKEDf752KJr7d2/d8elkGnEIrCNFWeqwBtrdIhkwIjtmJf133Ssl+y/0rrS5JUq9CKOjdZvz
# DATA h2t6FmqsHJVWod7q0ooW3eDkdDzoOw3GApSk1sz9oh4/JlndsaW2M3EQlqBvXZmExQhQe+UKVOrbJBPnEWrWLKFlF+5S8zYLSOgj
# DATA jf9buPDx0hDmWkB9cO3IwcbmcRHIYM2V129j+UJ9E5zNJVam/aJOchATuxq1D9CjCX9luJXo+1isFZdaCVTVmpxTwKjuAcb9coCx
# DATA gEx7YDwkBbPwMk8QCxXxxlwnbx/ybOp3BE8ynodFJ5QEK/MF1UN+ba1EuimRsdYoO6kMdBDDbsrFtu5iPkn9YN/X94aR9RaGEck0
# DATA ozwsW9D4hHmhRFixHluVkCLkYYXu6dxwS/f4yvEZQfTRV24y91/cK7o5aSgMT1GUWnc+vVtRjm7hf8WNp+UY+RUj4EA6+gelb/BW
# DATA afm+KyH80WA2Hx4BTeVN3qo59E4ehmzJtjXkobSZPbGv8lZaZ+iSQiprCUlm/QWdU1Xomi2reYw4hdppJOyh2oX3dZWtoBGMVkQT
# DATA Q4s76nlqY9PlY5DacaRuRZOC1NCfmBipzrwKdR/Jhe/GDf7UI1s4E9JpXAYb19KjxWjUOwYnoOngBM7UdDZ8rggc/swKo2IjHifq
# DATA LydqsrJvue/8Tg6vnSJAzxhyJn0SgkmaihjExfwuw3IxJcnfrGutTgXiAJdD8xcCEc7PuO1Cfp0RwAKGHXpKeoLw6ZghuVdnzm5Q
# DATA 8skVZYRlFV1NXCiavdhNuEgQkMvYtnBc3MvyAGb7pX9hrjDWa60K/Y+4tFKrNoaDHrimUG7VQwCNgE99gfoTzzNTNKF/ZCvx7HVx
# DATA mZsqdqVu3aerid0VrWBx4Xz5YpSK7t9JHiIeHKXzWOQAtQKZRolP5Ml0cahGlDzZfZgQZjxlkmVYN8LoVTM8G+R5o5pWisL1nw1A
# DATA AB1RhtIxkwDevOSRX4hZw58tgUwuhCwsMrtztV6Gp3F/qniLpI9yR+i60OtHm9M3H21vfLrxfVCkgn5MTR3FD8X0TrgsupHMQYVV
# DATA lKHiiIq2Oo8IgXTN35d2vOYvy32vw0Jtz1uh0pGKVAOX0tiUNl20Xz2HPkX1eoF8g7bZJRGvY3DXhuWZSguQr6ME1nyUFbj2+7Tc
# DATA ftAO+bVXGzIScE03oG2M72E79h3IK4m4NhaHB43m6oQPZxYtiYVigt97MWeYS8W5z5gOWEAmUw94oVCYD3iHmMerJguMAzkyHPcH
# DATA LwhxJIvNsx7q6UzRBAvH4zmYy7ThZCfzMIckgJbEHloKt0MJCRkiwemLGWSKVxFGYoe/HfSPWDGDWU3pDTlf1CDn/aGn30HeqLCq
# DATA zDvlWDE8TK8mRRsapRxM1XCuztzWHIVY+V3mA6LF0Xt8pysdgGegp0jkj3vuoCSr9TdCR5e5qJns5YSCN04IZ8AJ00XH+2gGwBpJ
# DATA 33uLLBo01XAL57ftWJ7lPEaWecMFeE8Q9zU1SEy9wao6pLOBBG3qD6a5+XG4GI76jHWlrheoVgFvvRIg0xu1g3S1z0kSeJooQoWq
# DATA RNdw1IHeoITQbi4Zb4ICbls0W1HpjZh4t39WBrLEeJUDjofSAW01sgsUw85w1s8DyGo2eDHoLebdwxFiZW2l0cRm4A5PmGC4s0xL
# DATA janaebAy0D5NNlomVqekDUcCBZYI43hZYIagzJJk6uRKVmcGVSDMM2LTwjXUhGI6yDql2mU8HqAsk8W8dXttjVXUlApSfLhn/tx0
# DATA cz5exkVXOmmSi66EwEle/orcP1Z1zP+rn0Z9wC2Azi81WCnlZWLv8n9GRQ74of9aHXXMC4fXRaZ8Sp4EwigTIXF8ZnFiA6J6FD3Z
# DATA pns4HLrRgFYS6hz0V6FaupFzcGUWzS3D9fEdRQTSbYB4434W2a+R+DuZtEUdTFjVtu22F6uHzdpIvdRElmWVeXhFA4vkywL6iuNN
# DATA MdTt9bn01Tjv7IROoOKCkk6mrslGEq1RH/NJ4zh8RvYhjYji9Z3cPfzdTYMoiDmJ8watF48llgNPMn3NrLkKrjRzlEMCfNNFmQzu
# DATA Mybwy3odUAURaF4eBmOn2sQ4MR8MqrexGKPD+8kwh1tdZ/JFaxlUvCvbUDV1AcDLmLteJywWb13374TyHRHZjqSEEqdOet5nNkmU
# DATA 7epSAcmN7rbEoeWSg4j0Rk4XJK0xV1K7sIM65OpUKWgVRwzcckmTInzUOWk62KGA+3J75KCdVXY0jsoojriHaEx4Ct0mZG4vHoDQ
# DATA yDJm3BeDM5kx6ZKE3KbhEeHwZh6rgL4xxIK2GugoxH9Bb09gWf/BsRx886fV6hkCBGs+oBIp2wW05gLlmlbdwLWWTxaqBokFuTud
# DATA nGCIbPGzZVnBGgm4or78CtEgtGuodtuFrI0m7MOx2lz5wDgC1WVoi+tphl1gYyCqK8nE5RFSP1M52z8aoE/uTLtDzSID4xCyOfuw
# DATA TqjMVNhBmV1m4PDUUSQO2oS4Bbm/i5fdJvtmgYxSD/sRnRz4P04OfIOJkms87USDnItqWTui9CB3hDkrwM/1lDe9Fagncg44Nhc5
# DATA vHicNUQgpPpCzaksCSl1ZImL4KJT/bBr111SLRgg7cgsO5tVNGLUElGmqHuFMlXdSHk2kafDELKCW5kGhL+m7/txAhCKTVHxj8Ui
# DATA Lfxh1yJQ11RTgLaSLZkaK3+R3VHKXXXX/+CyVb1eHUYadesJlEpu2JUjbrY5a4IUB4ub9ilarCRV78mZwYhLBkGvQA6m/6/4Knod
# DATA q1vsaKAIr8esYoPTSiFtI3VkeBcDuOky+mh3Mx83+CKK487KWXNEQzLTLEJfZxVsDGysEDufAjbEhw7qmPuZ8Q4ohmOnmvyRGn2c
# DATA N7F+uWi1lDydoq9EPwsMqkVzY2pBxw7+cYWpcj99vcnSdb2x6Vp+zsrE7SLc9orK0oh8YYIoW9oFvBm9LTPmOwRt4w1Y34kd7SDm
# DATA okIbB6qnsTr5h867SqWt+hpjMbDUTRt8iWW6/e50zij7XlhmYSqxKtqGwrzmjq7WJDfn9JT4oybYk8TFMbITS1ehDcYTU4qgPos5
# DATA ON88yF+X4yOKupO9qWUk7Yar64Bi89RJXhS5AAfbLdRipdkyCCut5wo8pqtzrap6MSMNVVeLIURVoBVzBTojqPrcIirSxaQ1EVFR
# DATA UekW1NQZdc8mC4zcdoSQkE1WpCUBqyyUSqJ3KVjSlWrLyDeKD9X3m/in4iLitu2oaN1LuMmkbNhQpVTKrwkxzga180K0PntMm9Gs
# DATA Ht6CxBIaeJh+BvMvgAXNKjlrvRnETVRpej1T5O6Rvk9VcXklL846wxQ+6k7l9WlZ0oRMZ9l9PpgNj84wPp5JUbOKKotvumbZ2p63
# DATA aUzV5aiAm+GW7ioZGem17YxkAlmJ0t9y52uGO2s8n2hXnESOXp06V3V8jLSkIoOwE1DlMjb1oJbe7E6HNyE70k3K3ZGSlwG0Qfvi
# DATA pkYEnQLWGUUMjIaHjdngT5SIPG+gGbFDb2veO2TZn6gZH6l35zoTUH/Q7XMKK5zak4maiMl42KuBrn/9FmEsnh5D6qagwHvmc6Eu
# DATA 83UnYI3jDjfgH/J/0xavtzNQZShWp2Yuj9yz2aYcWxlX7jSeIwX3BLFqgRuHmuD4R4eT/pmbrkf3FJV4tfW1W3eSGwn+o2arOEGU
# DATA l1wN6hXIWJG3OuUrtQaHt6z0gS3Ju3aYP5yo47MBrltg0KojOkhJQilSG1kNEyoKQb+HFr0vTfJocssmlJ+vX/305a8JveUrTAb9
# DATA 8ncYef8LUCJG7iTeGjAP4n2KCqkG2B/LNFyUUoxgwZTUPhuEydbRaU0xRlUqgdTZaZ48ebL1oOGLjjVK74KebJBpF9vvcVDVnbU7
# DATA WRlZqL754oOu7ezhMOtiyuvuVKhh4GNfmuvmNkgIj2Q+GgymtVvMKONaX04KQagIv/WAeQi/R+t5eTV/8vKf1d9/9/JrNgFDpgXC
# DATA 6guzfMegF35tUlfqbH1krn0Ns+81IecsNw38rxZ36Bev/goAJPzkmjC6mL0+5HTFcpexQn9rgtcwnwI4FroR2MT26JOg6CspBCh4
# DATA A7Tkqac1x88aZErDPx11NT4BhaoNtopUrHuZRjpuqi+vwkybY6iiDVKxCrBZrRIzF+Z6a8gT1dDMIW62SY46y5GDqlL4d2Nj9mwB
# DATA 2+cxvqkJ+bbV6fQnvU4nE182wOeyy5/UUtOzFBw7JuBR0zrQRi1j09J57aTXgnZZEKNRv4bjo4mBhY01qG6ZFMcPsHWtx7jJgNMr
# DATA Ma4vLaPxb62k4nQX5RW+lPqxXOy0XFqtksBWjdRp660alVReOdwWV0+oZ7buopwyFepCr5/sXlEZTsjCxbA2HQHcIdNfjr7E5uOT
# DATA xXyhbrJnHXXER4t8+HzQeTabLKa1+MfxTulSajjdHm6+lLQAc7WmALurRLlW6mRASSvWDz5hpU0cgdNVaRs8Wrj7M95IXgsTiS2f
# DATA etdjKjrU0krUULTaoexrN24HNvDqEC9ENr0D0IfUs0KxiSlz4mti3QAx3gbwsJ8al8V/oHReyxwaPZ64WO41j7QBk9OEAyQQItKl
# DATA GdG4yQExPmd63BxnCAkayXHG7SWCMiTUSAl70Z2UmGZD8O3mPHf4Cd3q3THwb1oE/sGXff5lIx75gUF5k7/JcRB/y+xJYdI7EOL8
# DATA ufcz4NlqLTRQJB+eLeYiBRWzKgrQ1ORfknzJCgT5lzkISZt61BvPR44I4rgjePySrnVEuCfA4iY5XbxQW4jOkZSCvZYqiQvOdh2K
# DATA 7HTu725u7Cc/ph+7Dz7d1X9v73y08/Dhzqd1Sn1tm6G7Xd446mMDtlU1otMUr3bQgivA4mgaR/CiBv+p85OHO/e/19n8zL02uNJO
# DATA JFCa9hze0PqLEyWvScXUsi2oVUz1ZDDOIUahm/eGwxZ7GoMldDxv3cpAgFAL20Gn0k4Hd3+nA7u300mth3Y+fDZenOCCw5/dUWNv
# DATA 6+P9zd1H9cT+/uTJY+ldSM/pnxpVUE9G3ZPDfje50Wkm5PQ6nNf05dIRVEmikXJlTV4nzB3je4MzukpEblUkPu+dKS56svliOBeu
# DATA Ah6g84AqM+g+9zm0A/c5t+SJ4ZkOKH35D/aqYS6T5t4ReOtE3U6XuJoivKiEPBPQTL8DMCZFzf7g3/73e/zfSXf2o0NFg6Zn31wb
# DATA a+p/d+/cwX/V/7x/b9++885d/Yyfv/PO3bt/kKx9GxOwAKd81eR/p+v/nWs3F/ns5uFwfHMwfp5MzxSHH99euX79+u6g21e0A7dH
# DATA miOYIKLpYMgEanHyZH6spOlnx7EwRVW+oWpZYX6p73T6N5hHgWIB9evP9dNngznqUvgn4LGNhof6J3AU/fckX0GfKbiUqyKaLcOt
# DATA SxeZmcYUxdZ/Qpv6b6na8Z45fXW1tubpYtinPjDx1X1AJYPiGJNuXzGp3kgNKDFuAaQJMWoGc/VVg2adjJJfIPpa8R5OQKyamEI0
# DATA xrCvXrRErA15UKEwwYF8NiRkRXop+4pyeiozdAFPy+f94bgxzLvz+Vkt9PN0R5A+Il/mRIQQqmpnQwgEISl/MsbE6F3KYHOiv28m
# DATA rozOXeKlb/C/NRo28jsaOXGt4Xi6mOuXZnq3J9qs7KvYQcmm37GmnYdGEV/0psPFa3B3xVu7koCmYPoC8fYkf6amXx0HteXryXhw
# DATA qtpYOj/QsKlf/fFDRLy9BwcHj8sRBfShrhOCKO1gNqZD28NOZzgezjsd7hkp6idfqI2QOthI1vBAqhMT0Qp9dWIUGnnvWEkD2s/3
# DATA nCwgBqrkwqhYbQgs2GEbcOLtL1ijU/AOwl9q8mZn9OfRrPsMNkPU8dWboyfqWdfOAcquk8VcnAE136ZuXXMaH0+rpYFk0IRle28G
# DATA un7rncaa+n/rMNgRxFpDGfjRbK6nF1V6vDs4mcyZ1uVau0MROrS03QQrTvb2PknmizGMDA4DlEhlEN/oqIFriX/hgtIKNmZK1htO
# DATA MXUIr7T7Fe9D9OD8bPWjyey0O+sP+quPZxNwmk3scsq36i94Z2fggubOpi6sMEGcQOrC7VAlw5c4oCC62/Mnj50BgkHVGRhR2KFd
# DATA zeCJvgFwDIUTjoaw1GJewM94ikHVIjj6Jrvj3bgh59HJzWoXw90LXPYg3VioHs6GP2IsClA2fzhQF+sZ0jT7ub30decA8er7i6MR
# DATA qxAxkz+q+QeaXdbhY6SLMC20JuKuhW+zBpfN4uO4D/HD4/nqPifYcCfqxerp6SnE/pysmlYpw41tMZxZx21D8ZCBotCwrWYQl1y7
# DATA LTCS4KR+vLnPlvX1rIKnt9oo4Q7bFbsH5gcsuLh1YAJb8B9DtluGfDugQ6E9DK/PYl/TNR0ZgraP3llmINXoAAzm4pgnb9/Sxklh
# DATA oywyUUI2EK4oS95P/G+XWQ594gUinO6NIi0TdamdPRsUOCoyWxZ2Vt2TmBv8pQyGxg+SJIiopa/MYuweJ1mjt7+8moHG3bn13Xry
# DATA 9tot+M9t+M+dC8Kw5Q37XnIr3rQ06ykaoj/IClc/wIZYtjC4mZOj7nA06DeRYyTaAdwOIpPBm5GFqEXtlfVknzZvzHpZMnm/91lR
# DATA n4wHqEvmibkHJmRwnjlRRXvJ4529fdgV6DHrR7VC59Tt7mRKYXLWMCcUKPimntQQr+JIbfR55viV5IsRHOL+vKFvLIh+6VVdhwLw
# DATA 7Eeq9cZi3oupxQorG+YTIKzdOVXWYDSNWvoDYL1vra0119a8oBmqqzH/EVil4qGHpjkuq2ulb1rRDvP54i+6uS5R80s3bJ8z21/u
# DATA qur0D4SNefx8MFNyaA4+8PmfLLp9kOkm8y4qj1sAyNMdjskGZVzj4ebnsHgCJsBrJ3lTaHFUALrwXWamZnUxGmG6otosPdhY/UF3
# DATA 9Udrq9/trLbPb9dv371Q33hx84XyKYm8/cmAmPXRcI7Se99mfkpoHryNORuoDzFgbkUH3yzyzkl3igIK3YlAQNm4v7/1/U00gKib
# DATA l7o7gQNZ+mBrb+PDh5sPUA4bnqj7JD5+uPVoa5+eDl5Mwa4ITzc/e7y1S08n484x5ci1VZistXbu2JXJpFOzvVs6I+MvxpPTsdYL
# DATA JLomMndBT+vQDnjIgw7YNgncuIMFCOlwLat7JeCzznzWPToa9nQZuaxryXstagL++O7a2jvr3/3urbfvvHNn7bvfXde3FiyFPYgU
# DATA Wja6rTF6bifcC7V3F3CDzc0igo/8szOUzSIj68DunXd0MRpEOp7Q8zRrLKZTJQtbFD5dn7mhbO90djf3FPVVa/lg43P459PNze/B
# DATA v492tvc/gT8+39zYlZeVooXKVWuTGcQZYPOJ7Rb5j3VncOgQxqEd9Ai4ADYkzfhm9Laf90w9BnwBPksOB70JAICYgvIYcGod2nEH
# DATA MJMHeku223K32sfYIbO7rbHDb3xnu/PJzsMHUP9ZnugzcA/tkc/puAJf67OG3NzgAO1+cGrpiCVQ5F1haBR+jqst0Xt+MJhNFAPt
# DATA jvMEQr3xwDJ8jyQVjWTzxXF3kWPwR69HCSNO1O+EGkj4gDecCy5s5vdbfqPmwKnZXA9SM9A8456yFEaTj4t4cCAujClUEntAza7S
# DATA OXORuXmLXJN7xPM99JdsV88tTTpUavfNPQtWlRwt5gtcqjFYC/MEHbCtXkler2Nb1VoDodsle+hJDh5rlMZTCTTJj9Ti3lPy8lxd
# DATA 66mLJ92zRLU6Jl7QHSHOSpJPQeDXtKP7DN2SVxxWfG7ZVpO95vUWb/IaGNq+ARdYK2fQeaBXKWUitDSIH2vLzi1F7FbXb63eXt+/
# DATA dbv59nfV//0ggK1JuacPYTU/hNBn1R6TcOfdniYcTTOx4D2DLGwL6OO4O9oDvo7wYyCuYm54cPCrIb/PsgBYLxUmQfDFNyNRpJCx
# DATA cNMY5yLtc7/TnaeBmHag324QbLs/d+Jbkd15iDBFtgV+lsr8kQtBTFsQZlHjUlmyqtb0+QiimnHWJj8k34X8uNufnELUcy6GYau5
# DATA DPmegmanNxk1xVlgkQu1rgwCRtpn4Wahv1NSF6abrOu4eYglrtlek/8F/nyiFg70TjUxFK3pswN8rJ9gSTlUr3ie26IuUorum2Z9
# DATA PJ9Bpi/3vqAV3lz6QNdC/p80SkdMhtoj0cLlGm3TN6uG9NLj2GzNdtbcFnRP3dNA15DMzRkAfXwXZRt126cS8Ov2rSp9fqz7avSx
# DATA jqgqxVQOSlN/oqg6G3Bybpd08lGiIcIpCkwFwVLFe7Y9ScItLDW7MqOkkPodiKZirbaVZYVDXEe918QjayBCrlCnauRN9efB6nrb
# DATA 3yel14b1u/W7d+DeoJrLqiyMxA4gNa7W93WT/BjMRLAjSGfMiehCr2mewHB5UqwC9x0GPC8Ow+tb3XA242uJ+Vv5Jga2mXF/0OfR
# DATA fCe5b5YmUUKR2ixzVFFqD8Zk8FyN4fR4QPWfoOYGOXAXcOfAWQskGL6Q4/2RKNFwMOqjlOlc2ezBCcmKSzmQmurRWn5ZjzGwIs7V
# DATA NkSRUe+pVw5J4jd6XsiKoLcZ+N+CVKPfIgS/f9/GycdLq8GTj7LvDcw9d01yKFOvLBKY7WzdanKGz8bIjs5zNbO0E1zVRu5kp8/J
# DATA HwZRAs3hiTJxBAS+kBsKOJ7tYfSjNhIt3S0bkKbJTwcarXWnQ+fqrcmkeq61ujXUPkGwLETeoJn55uHZqt47GKfj0AQQyUwAYfdo
# DATA AIYxayaQ4EXW9CmDM4yV1MlWamFeaChqWdQe7BCPoXGY+CzAZVJHS8de5ahnRnkR7Dto2TloU2aXOs6l5dGTo6N8INTka/Vknbwg
# DATA 3Eo1pt/SufqAamxpzSH9RJCwP0Thzryh6l3GhjJuHMgKXxFQ70GKv9y83c4L3Nz4RRgcAwWtCgeRpiCzTDWqitPPzgca+Vhd5tAQ
# DATA jSt0j7SB+mE3QcDQRN27h5N+6sWWgrs5Ix4fcG/aYZh1qHLKCKbRNxMV9/vBgowlAxbFqGkMb80ROhH6YDKJe0G9gzF4udZi/cju
# DATA 0Vzouwv8cFYUZAosgbAAuCRunw+VUPyFzwqdCYFuimrej9VSpE7R7pR62LRGlvOLeq8F3YtXuolV8B0UlN4DME6xTgPDOxxUf/Zv
# DATA WqWWNSTHOQ+uqU8rb9wm9eHCoRhYRAMlMlak1SVjwCb5ly7m08W8KMN5kT2ZvGFMl1EbAGtwCLZkVc/hBLxpoDYepC3bijSu6Npk
# DATA 9Fwb/kxZxoghZPKcIS7R+V+D0dUTH0BmeCS+l4NCF+jxWU28VbwA6s+qqFTVuNQNPgE7wRlcZJwJ0NGUeaN3rDpUE0RWdI23Uwt8
# DATA JWj89KRjvB2k5CuKORwJ7O/C3Yawre8/2dvvbDze6uzvfG9zG4jrLiDG92BdwCJB5uHEpOjWKuKWU9Wjjd0ffLix3Xmyt7kLyXpR
# DATA g8c6025fCU+qBuPSIxIJGzE+Xt3jjb29T3d2H8jq9CfQJzE5xqmAfxqWARKa4RnYl5tY1BwLVk/oP+Wdrmlau2CrPPJXkAkAD6FD
# DATA FRFfwKt/jgHlVgEWZVxDFiVW6ROAp7Hs+SAdepKGvIzANrTyT6ulXc/piw5WaAUfqj9brgamz6m8vVHheYF6xIhSuw1grK6YoO/d
# DATA YhNj/5D1YoZRi8JWJ0tlzsLCgRVZNZvCNkqieqfdMzDU1qVq17W+RCaHH1p9p3bD1ncydbeAa5lv9aWwIXd1ScYTD+q6T0L2D/FC
# DATA TGVS/tJQivrSoguZKrPKvFdQApxKgvIjS39/eHQ0QOg+uhHcw0Ynas6AlyiJ1+PG6K/PzPY85a7gseC5T/Xkq4f6Txln1YwO9yIL
# DATA glHdYbgxqdp3vJ6AA0ehGzlWh5vKdtk74L5AAeEQgy5mbUuWOZ27PdS6R21DYRJN05peFDJoCdZu2TKdiJR6D5OGf6gnuFEfYY5M
# DATA f+deaKUe2JWOWFBoJudWyLgA6bDbP1MP1Q0Wg40XB9f1glynnGoLDTcCxbVulzLi9JR4Qp8u+QwUdYptz3NunrqfXaSyi6i8Qa9A
# DATA JhuUgUdV0TSGfz87LxwXrGsZDXs8G6gePDueG7u55Ijqvk7CcyPZRctHYpfBjS/qz846SujxgzvSB2r11HMTIUqGeSKD4dFxMR9M
# DATA 7M+ZIqwwZnLqTO9L12I05s+P1SGBrn2AOz1RHwCbQ/vCGSis/W7dhw06Kh4vBBeKzrD0AYp51g6DCruNSlFecP2AphF/2QxUCJnC
# DATA 6y4vakgMwAZKqcyYTLTvaTN2hCwW03WLXlpOa61LbQSZNHqpK3S38iSoAuGBDqulyEE1TMvcvRlv7TvJhvVNAvuKkn9HE8VuWceU
# DATA GJAe8kBHR2IAsBn3hoA8j9D8yaESUPujM7oDNqINObH6rz/F8WnW117Nvfh1GfMqPsr3ebykzYY4+CHs79kAzt/UnPP5xM5HFOgB
# DATA trqxgqRtzRPCMVEq2+pd11XbM1Naecxlbjnr1rd9xYYUWzHDRrKj+bUDmRbbewVMUg+Az3g7yi5ZFo6wR8G9IwyOlaHM4qipQm64
# DATA 98nGrbfv7j15tId+LZRNj8MgGvlxV72sTT204uPBi/7wGRxPVPMkyDymlIpV/X46TskchBIw6uPFze3ZaHJYS28w6c8yl4cSRe4z
# DATA F+Npus5b6HobWJ3kjLKQeU7FtFubU4YeQgHLdfy1WMroujPUWZP5614iphv1Sjk2vVCPwfrOohfzKSX50TGd9PFQpVFYgishEoRB
# DATA 1igPgUNt6sMC3IsUF2Qn+k1BK+5VqlJLpDmo2gBeXVbh6qKBDtBzjkPPW+vqhh5rBKW0ECpA+n5p3aGtTLwu6o4ST1YJ5C8WcR7r
# DATA yRmaCYqj24MP9E1olW9CZV/rePNoqDnstHXUkrt3QHj09tqakB902Lid7Gay/v/+5H95G/wA6b5pbIqRO53JjsQRuksjZZcFsF7y
# DATA LiKiXNF9+I/2drYfIKR64VWFCM7VbhzmqSEymMeFpEqUL0FvQ156DWHmEgQAm1fSMKD1qipaHA6lms2Kg3LX/1uIXfWz8Xz78Z/v
# DATA 3L57a82N/1xfX7+z/m/xn7/f+M+d03EyGStheo7oXv1B8mzRnfUTtFfcS74YDKYY5QQHTPEQBHtAv5Qz6wP1XB1IKB6NBMUbHmey
# DATA EyGc/IQAI0xcpjqK44n+MZxynsvXjww9Hg1e2B+L+XBkfs27JtbTJn0ycaSDkymQipWVfXAxTHRmUdATEw4izla6sruzs6819QQA
# DATA bMqtIqSiQU3JVh5sfrTx5OF+Z+fT7c3dDn+Z3pxM5/ajdOXJ9pZXY45Eqc//FjXQ0JBo2cr9ne393Z2Hnce7O4Aq6da2ODq9KZNK
# DATA Nvp+jbBEswn0eG9rf/OqteQksN9/uLW5vX/lroyGFBL4aOOzDlTQ+fDz/c09cIq0gTLmJTxXIjROYWd/8zOc3zQ9eDIeztsrD4Q0
# DATA Z5X+uPVZm4VruoJguK3xYH46mX0B8kGDPYL6kOVipud5hXJJtU6ULDNEAzaXWznglJ7tFeCZLXVhhGyUK5svBr09cDtsmTPJ5zEp
# DATA 2zg3sVeKdmt44hVyqcRuAqdqKZln5WCLsJ3bK592gdd9eBbpmJoLvaSbH219BrNzYGdiG2YCYx3bTyE/9AgSzuhHipkewoo+HUuh
# DATA mLAn+jSJpgScoLyV6qXfePwYWvIauo8rm6d2g3CXjtKDc/vlhdsX2g/J/v3H8Y5wPC4XI7OF7ZA18t0IM8JhVJkDn0vOEbFMcih7
# DATA cAgaUDOuotedgg9rh2RueliScphax//KhHT6lsI70IluMa6mhkY2htOOUxKz6g1NRr8VN6QEbtbDF6MBAgqtJZgGAF8M8w5umF43
# DATA n7uPF5i2F29Q/m1NglduJFysxyG/W4+hHjV/48FcuhqljvkVhEJqKzN5OtXSgjFTVVIHfwjEGHJSHjEIrB43/mavi+7JcISewcPp
# DATA XQxqTJspeQFYUNfhNDVaUK4+sE7U4PZT068z/X5IOYitsK+/V3/fffvt229nZXOkted4XkBsFfZyqGm2GKG/apr6fbNeKzXr5JAq
# DATA 2b43TfpY6FwXv0iGwyNUD1wfTa7jIZjOn8oIzqLvzmn2LpIcNldyjnN2cZka+rPJVBd0lvlI0R5yhRjCdjhHtqpaPF8B1Q86ZoE4
# DATA D7/x3gmCOmgGjycTLeorKX4yA7e11fU1dfUDw/kZ9+3eyrmZvgu1rr2TKdUyUJfRVR1798OFejxV980VKvL8bnmhiwvdOfhNfYtM
# DATA rXpaOnHqPUyLrO+IIrcLhqvflg4YalP/ByRdHxtK0oyzXMOp4L0ozHlAwtLx0Zwijyj4Gz8gCMQBPMCl0bTRJSK6pgatKoZdYlqP
# DATA omrz1K1IfOifk12C2dBa0e6YjhumDE9U3VSdhmTqjnO6pkO0zlHaH6AfSrjDnhLyd6zjSACJIKSgWsMpM3drPZzVHv73CP+bMpsQ
# DATA 7WfhFyVlOb9bT13VT4fj/uS0BgHI/Lfx1dxAbtA3o1a9JF/w3mgC4RPoq6lGdX8wU4I5EiSQ4iGaP2FmlfRm3fx4wKniaV5ee/mx
# DATA aHQJKSPua+yBq+0DQWDUtG1PkskpeE3STWYITgEoFIE+XXFpsvpruSpXrGcIiIAAFNewbFLJd90Z+gj/8dP8hj3/6sfTc9CK4STk
# DATA 877i1qBVazxSMv3Ww63tzcLUp7GpyXGyvUlPcWcweufSOWOlk9hBMZdVEcf0ZPps1sUjm1DeIJ4otHCBJ4NG6CBaglbseU4HI9G5
# DATA yhoSdrdo09dc/DlIYZKQJ6Qg/mawig4SFYTXHZav7yVHo+6zXAtG9xTBkyyI6lULPIAb38JnLMQyLI/697axkJ1l4SEmgoKhmHT2
# DATA lixWClsjfRejYy/S+PGJLpRsVM3S1VrkOYI/198+oT5oYiNBkVlAZFcwABY0jm7oTl/m2yblmN3B0YKC+xMurwNT+nW8O09mXfRg
# DATA 0/foxskXcHedgmmihU2RrxrGBCuBtJU2cC+uxsChPczDo77FOoS6PaxDaI3GTIKzeWuczkwHaSacEiaM2paxwNAI6jM6c07gJKdI
# DATA BM4gab7zDGmqGGeJtSV0JlRE1pxNMJk24HvUEOOlsyxLN95q8ML07lr93H5zkQaJtHVmjJmo2hHP5K3wLa75rSS9qQ4QHBTRUc79
# DATA KLvIfW9dQT1QT26UDRF4DojhotcRQRyDgm0RI4pXkcTpcivEcNVz8KpDXVHj9HioOEGqnrkx6OpBYZprmozAo1I/p30fvObQG68I
# DATA Ol1GvgZCXMvUP52FGsM1xAhTF/yB+rWkPMa8/mGyNlm7datsfp6Mwdk+efLRp4lYR12vDO6hhnQCVWFoGMy7DHWjC1E3fP4FTxt7
# DATA na293c2Pa/or3VccjXxYMGD/u3CMrzFODsGzA0ELLVz8KYmsPwnk6eMMGvplrEHrt7w8s0V11HTwn+t34MYyqW/yXledEnGIUZ5N
# DATA ax80FWnIPjhYW/1u+3y9/vYFH+g6DykrpfIwKdwtzO6wGJ+wmoWs9XmMWDPpoaPoxQYTJ6Ia65ehe16aD+CZ6ggSyDtwu8VU52OL
# DATA qbPSwq8hV0eFr9Bjwi5FHNbJVisSq1sxompbHLiKe4E5RpU0Bk4Hw86VntRvYASFo4j7iHg7gzfnG1pzmcqBVdsmgzHpmJDfXZGP
# DATA GWU53AVOJs8HDgO7KjdhQOKmJRElOi8tCLD3BwYww6MstE2Dewa9g1+3tKs/MtlpoZJraliqdTWhWioru3ia6LOQffy3wy3NQOMc
# DATA xKynuoB19JqW8YH/2hiq/w6Z2vvA0y7BauOTtIzVCh8GxfgQ+siJ6X3qGzPuUzNPPRsCP3UMCI9xKdgOVAOG2V092lj9qNG82X4r
# DATA 0yaEmuWkirfW7a/sg8xnrf6qYC+XzlE4OaWs199JmjpgYwfrbQ9VCugTCRb2o2stpi1wwScKctKdEmIWVXOrrWOr6+BDhl94p7/6
# DATA aA4HowkEL8wnqiOT+TEGP6CWRgZcKJobsxkxrbUAk+reb8IwIuTXYRw3agcRxtYWM6PTX0pmB8bm1GIspPMJ8sLxWWpYkfpvJjAv
# DATA 0UgnD+5S5ovDYF7Eo3CTRi/h7h6n5eBYHfr1jTFeM25nHGZnxYVDGl8gnSyTrsLqC6ZqqfThRtKjQVVe5825QMeH4JQ0Vy7dI2+O
# DATA wb6pZu7iskSJjQrGmgn38zq7kMKBVbd7lmSyTNzds5VLLqTdjJXSZ+nt7olbkVlmCWw06I4X084U8/0Snqd2V3XVG+qddhdwMpRR
# DATA CCtpq7qH+WS0UNNLsBCNBtv6SME0z0uY9pFmSNwj/KoJ0zw/vhA4KybhOwKr3JiBJ3o+oKxpLDHkGWmJ2iXhW4jk17K1NUYe8+Z5
# DATA hsyo25P5R+BvE3GoD0BTGA4K+f3D7e/VoB3D65cQ6GAKWMhSs2D6eSHBUVDGMuGpdmbwdICSbmYXU/bQ9IqFDTA8ByfW6boRN3Sk
# DATA WC1sDWNLZJco2MSpxMzN9/c/y7J4s34Vjgz1YGvXndN4JRQF71VUC6QxpyaYLv0AqRSMbF0+ZeHKdX7JskuvK3JeuTixFebjClPr
# DATA nVWEtqWzSiADXoecAxsc8AgfiCfLwQY4Fc7O9sPP/WQ49vf2h5C6xqFPJefGh5Uty6EzO4wplvnwwjd4apGzwH/Gk1pWLn8Xrrg4
# DATA Ckl051fdHRHkuGo7wiN2ApvaSN41CsR3UIw5sB+KZpWbvy93ogEn9nrAC4VXiz56FKvb8vxo9V0LN8qbq3c8HPVnvGl4/5VyFsuS
# DATA JQcJxTHuAsfn6mYsiqLeOzkenxm1jx7Pin87uEnAOzAFPfCN4K2EgOZGMoABNK5sRUE0zqzuq4lUF4MzZ1nzyLqawWiOij1ruDkv
# DATA g0nEL+Qs0ld81T6agIysL+Y5M+9Im7OBCarF385i6xK+eKAEGR/XF7UUDKFVYAUgpJfLGAAM97cmACeLhtsttIDWYhsO3DnjG47P
# DATA lENM0fnzJqEdDXTw0Prd2+/eseAM8Fkg7vu0DDo37Q5nOWYVz2PgxgLRnyGS6hoRZ4whjOG2ZLAkqqLCThQIKGRSxnFRdLCvfSWI
# DATA KwBYcuDHAoArgyg6cPNBk9fd5BAybnRw6B3wmmnhn84Rl2BJc0y2ioBJVXaFGIXvrqYe8aZAZwMS/Wvw96wDic/sfkXjvHle1iwJ
# DATA +iM1DLUT2U8uT1ZX8WvKO8rAGaeUjAFMec72w0MtOtGwknGwKy2KSOZMsrfJV4R46ZggaNNiaDm2uIv9QyUS/Aw2a5rKGdQqCqxF
# DATA p0BtZwZTat7tHXcYBVSMCNWzsOZXmd9dqo5rL53hcO9wu+hXmcVNMOkBYcm1Dyym3Fr97q2L1O92+bbjYetvvEV/AwtOypUeRilT
# DATA tTfJqyBVf3CrtCdQJILYOCiMcY6qa438OA2lOaOzc0gc1eBQNRbVnoyHJlooCPHWS8Ud0OFZ/abUgVGqgsII9CJdiSilWBZ6WlJR
# DATA 0m/hsxpEPihWlcs4Od0J0klV76DuUA34PFaPx+Q2gi7Bz4PmLUTTOki9SI3Dbn78dMyOQsnqYPF0jFhNDi2FjUjVgIoOEW1BPgHA
# DATA 2EEvSc1mNWVgXFQCNANZJI8ojSU6sRCiDbealqnv4O2mRlp0NgTixKBFAuIvWHnIn9uq1SuiZVQI/qsLgSIjH75gt+rpYtybLyho
# DATA u3fcneWt9N4f/vi992tZ6tUGJpb5IJ+CHyS2qqqHOrxS0MoAob/R19a5qYJ/Vg2LMWgVDoXtJP6p526030o5mU/0cljwP/zAWbbv
# DATA MLrlv0MtBiH8wO//0fldtX7o8GQGMlcXsnTBgN6DJCOo1NDPTMUZPmcoS36W+zfNwm3ibRU+6JbEXW6n6WOkZBcJ+lwzFEtdIEY5
# DATA kCz0xVUP4Nj0yBvSQ4Gz2Yj1e849rP5cfbuxvt5Y857caugwzAsJZMYzAkI6aSXowcFaG6rXXRYv1tsMLq7oRRolQqczEItniJ7p
# DATA x4SgO91Wilynponw4ui0o8NBEM3FJCU300NPLYwSd6YJQ+D2MiQ5unHGf9PDey+RJdXN79YlqQRNpI6iTfQROpDVNv02THf5cw0c
# DATA rKcVzl/PJGv2p7RKv0BGpPRRGPO7Cr85zF/PLvy7CioBYHM0j4oMzQuLojcultVwmhrqXC2omQfuLY9w3B+8SFrBHNN2OB6iGyMU
# DATA eU8uStNFccTpxGK49WhkpPuCT98Co62zpmJTmiK4OfHTA6dGHyGRyre4i3Erghm4vuY5NWbxCtfNkhdLDbDaxKHLvcU9nuxBR5LU
# DATA 54AI6mbibNewXOKjANaDPAp17WawGcMvONB1LMXsoB/yzO0W9UM9xwBGky9cH0RYJb3fcWECrQcecH2XkaKxCVNpfnO3hLliGF+o
# DATA +46tPHYLMGTHKR016wSlwguED46rFuzjBYVGGKnLNA6gsMiZRS4AU3EYexmH34U8CoTX/CzaEOAa843I3CL8CM5IaJEJKwrmJXq9
# DATA v3JXumMAm1JX8eHcxhfpDqVsZHqMPhg6M4zM7K0dSehq5hQPALXlDYn8ZxDnVfMT9jJ53zqZOKqdaUbxF54/if5a+LDA6tkKl5mc
# DATA RY4XmOfEGYOjwyyO/KKmKEOWLqSB7E0vUbcfKQgq3UBBv2QL65WyWITk4RAdRNEYYimisFkSopkk0VbipQC0OsVW5RGCdu/ZDk0I
# DATA lCldidZZi1Walh5/5B4FEqy73U0fGS+Ez7I4RNhNOvGXpDu/t3kr3AJyiU3qPOQTpKHIe0ow0RqplbCX8alzKRPG+98DozaTDfAs
# DATA GU+87eXpYclsnWuuIzyxdUTqyeQ5oG0YFTlB/IgH4OjpawdkZHkdvIe0hmBKkHktVxMsmA32APoKjDfLHA2Vi+9t+2pUWcN5gY+B
# DATA SRU8QQM39L7Gi4XcMFSEUTDmobqJ+L3TuVDVDbvukBwzOqQYgG2KM9OKuMLqovVkMMa8YRkbFPAHKWfdHgc0h9ZFi2TejNeWuXNm
# DATA WanAh0tscuqwFz27+IhtbUasBRv47qbOntkfChTQNFQ4hsvEgd3eZnIxBsR2MhLmkNHb4s4lDt/jPDGY5ny/N6VTgaD5gUetof66
# DATA W63EjWav5qIRg1zzFs8foV0+GyqfZZWg2Lylozj82NppKovlS9dMOyaAn5e/NC4URWRt+LvLLI5DsMKl8Z3hfE2zi2FIG7Rj+19L
# DATA C/wICzx20qUKmaP0El49S2sLtxS77fHOinv/hHtWD7gVTEKVDemvay1wmWOfqJjHXJFj3xW3sOdiGNnDNNs3l29lY4Ki8WpEv9xn
# DATA i6PuuJAlap5ZF6ywAj9d0eFrftI+wXWCmwI3FDTpGCiNtRzuPWyUnE2mQ2RzAJbSAP0jIojV8KcGF2z0ZcIp8O9QjCeoleuSrspx
# DATA B93ZYNQ9W3W8a1fBu7YBgLop+VA1XExJ6TybcCeMr/cy1yjwIdWesMWeWQyk4YNq8J+14dRmQIX41rSRojSgfqABdUqSwHAauHLF
# DATA 1J9FPly2NryC6H6Arxlrve6g68cU/kRNFJUQ6VkbFIGbLZsWXAU1WrZBH/GynA+nFw0IRF0Jk1w7JB2L15M7a9+9K4dsBLej1ADg
# DATA PB0b0JvHk5yBb3JQtqiGktWjcuAbt18O/kSA8uFPmKJqdz20D+3cCCR+VhI6XPugidHDP2YchiyAd7AhV2rVL5KQAajqbejxnTu3
# DATA OeY4YcNDcn3WW+11VRVquF5tq6r4dYdyg2Fb0ebn3dmwi6tRWxr3rLYJd5Xn5SJx+1PGs47S3pypDqZEYj8JSpZaOhK1UmH3MaNs
# DATA x+4lOEX6Os3bXb/0b+IO+YBotpRhGoA2ZefrdTSw6sTlfpN2wiKb4w4pTKcofZceJ6eHrZa3HE6KKdmsewj9SXCMUsOopx2eL8md
# DATA sSNORWHkc94AnAPFFA+oEjxCoeRa0tMIgwXnsZPuDPgoePQT/UBuj3zB7LEm7CxfS5Ufq0nuEYrD4cAAHKeXuF4cKXEBmiTeWGZw
# DATA pf6obaiDecfDgHwBg/N9bagc8UIEDhNuXDir3BN4n4lMo/BZwXXSFVEAgSzxhZMig/bxYDR1DP6Oy5C1/+jec/kiZUeN3ruWxigu
# DATA 4NPxNwAMCMQACge77Ho5tJ7qDFo3aHDRCi4BvufUlsUODi9VwTRXvAdTZyuscbRN4Q3mgicVCXkrK//ew1OUQupo0jM4DoxreNQb
# DATA z0fkAKFedthlV7cPz9LQtc0UNbl3QuddU4Y9eO/vbm7sa4fd3Qef7i5z5gUryl1tRXGDRjznW9v+79vz1nWDvqwLLkwZIGbrmZP+
# DATA mrhOjSNcQemfTM9hvjqbn9niZ+BoF4eoANQLsFM60xbX8XUofEWHquSup5V+GrVkXyHOtRjsh6Ox9MERYeh5E1saQkCcITLeFaWu
# DATA paJYj0sjnG/Ah1LuUlcNEz5EU6YoPgWr1WLmtxblALR3utbaVbzVtK90mZvalc16ZcB3Us8mlK/GurgSvPKvr5dxJbyERp6tqtsT
# DATA 6ZgZauFDMeOeDW35YqiIbeiN6kAkderll3e49ftrnIWTVnSefF+3ewlrcg6CoU1Cq4MZAuxU6ls7i/o64Md1m/6kuv3Y36x938lC
# DATA JjjwPT/KdSPWfT7Gn5ZtnvINVLJHyiaydC+85iQWT2TxZEZ6UcT6/V1ZMN9u+Gluw5tCSl0Zi+1q5Jl7guqloijYcS0ljOPefISU
# DATA eZhrcLpVJdChcnE5+rEQzgQgYppe5aBKvRc4jzdAt/nF4CyvSQ4Z4xiFQbiRYXZV8+NVda+CNEJu4zagDHzYlunq6l6Hotl/bHaQ
# DATA 2Qmq0VYiSX0Y4r8go4rMVdVA7G59o6/hr8bm9s7m9n49Mb/2Nx893v/cPNj8bGtvvyxNTjGppAPgGWZpARW5p4hy41tD0HUmEYBO
# DATA E+VSUAZlBBxAHYUtWXjdoIaQjp4YgD35/CAAsqLHl8Sv/T0gXqkm4QIQgGzgtcTBIyo1TVDxAGsDpWzvlRS2l0AQkchMi+xnEcVa
# DATA KfOpTW7q5T01DtzPh5NF3onEk0RvXxJ2ArW98VJmclDTyIE2zm5BJAvZeJEFS9jC+EvH0Oy8WhFASxbjLeCK7utWgrbqWG88o7U7
# DATA ZdrfK/ahdfyCdEYiWgEPRrWPEu2mRd84owbNXCDcen5pRnKMt6Zeo7NAVoyorJ+uaA1xjqaLGAq1OzeviagK7AJtPYHOoZ5EA8SA
# DATA 3rcDewxW46JNFGM5VjhmApFlggGD5xQZj7X6yGcyitKCmoX90x6ylFPHGlsDnCMfL8LZ+L72xa8tDu/kVOHjMkTmHndcp4POGB2X
# DATA FASy6jmblZvG3Gn9U5qJBDRzz3zT7ZV6bY9F0xErzQ5uml14EUdbQ+nOOfTufLEd3Dnt7Ygy2j/6LXk+CdouPGeew0QWbdor1A7O
# DATA bFikYLmcc4HUvL84mbJZNfMXmXS+Rrt7FWEsLEm+OK8jkxJIt4yYiCBsBDKct+2F/BYof1y9iDGzIPxvA0M/YzhwfOpK80pWFnfL
# DATA TfkCH0V20b8SyUnTG4YhmOWGLUT39u0favgHSEyLB1h6G1m24BFiX3XHFXwqQeyc9HWYqe5KOezwvZcPjYIsnCRuKBfToHHf8fiV
# DATA uI0YMlohljIJ668SQUTFGvi7r7IXPH0HTDWti1gL8wO1lBjwNpyLRgzAXruk26vcaGkRJJSrU/IcDHPbrS39eFWT1XiOOFsVivpl
# DATA tSlC7ncEstnFCw/HaGMJPihrINAXFk2bE2iq89tR2ViSO0xHpyN7WmZBQy0RCk+UahwvN0Whmg7sHFwXmsUZ2dJdFhC9TCKRfsmd
# DATA KDP30r1LBm7jl0K8dOWoAPGJQ43shS0ckt8X7xhIFBQn1tnricnUTuHDFRrDKDfnQPI5dQOIwjXEQuSU6vbBCV2g70r1tMs0eMu1
# DATA eG9EkxfRo+nt3XCuJwW3kjBYJHtNl0R37hg/D0MHjwoDKVDSwpaQja2ZCq0RIr5ldDv8M6YTLN+xHuW1GEyll+A4IrZvd4TsFkfD
# DATA FxAdpXq8SosqYJOeT4b9HG1jN9FePlOcP1fkdjbJbT6HWd4oVF18C+oE3eyllR1X7hvMh7C2OgbbqhZXx8LqYSBBRUWo+tIWyRB2
# DATA cStkZCeR8BB36D0gEBKQTw0cSS22gZkBam3YkS5uDVcQGW+vkObQoUbPMqHgPBjk3+AcuZo885l5JPR6To89zOglBytOPC+lm/JJ
# DATA K8yIT+dKITuMisVnhELPghFcDgVjbW8pAWxWocnaZ/fKKQplZeVWaDFLUFBitBdjYnsaBdeVvB6PlCtBpoyWt+6+TrHGdDK1+qt6
# DATA YqXKgtskCV2et3sWwfu87CU6updRTPd2sEgQERw190ihLjI8V+GGrspz3twpKjScWJrib4M3MtjlYJtFc10YHRXtSLHiN6tgjymg
# DATA a3Q1fNMErcIGrycxZW/Z5kUxuej+6e0omakr4G2migo5uDnt9u8l/zNslW8o9/PS/M/ra7furr3t5X9eu/XOnX/L//xt/M9Pyqx/
# DATA 5/PL5WfugdYhj2ZrPu7mkIjZ/JyfjC6Zt7mePF7MBo8B8acgjfOgp0SHPJq6+cw8XighXB3E+xv7Gw93Pu483tj/RIsVVplvjeep
# DATA ORsdJWZ0R5Nn5O0JTn26Dp1s+BZnGpYJhx9tbG99tLm3bzMSg0sxvgJj98MNenqXHmH0pc5RfPdOmM8YksKI2tFAvrX9sflGvXdf
# DATA 6A/v3ol0zpR6sPkYp+Hdlb191aPO9sYjdLltmCRMRIRX/mjnye72xsNIgVWRwZALo+gfqYocSHc3729uPd43BWxNh93eF4spV7Lz
# DATA 8EFnb//Jh2CZTN+71p/gJsMN9P578N9k1B0/a10fjK+//x6kHEDUonwwb11HUFD1FMPx3udok/du0s/3pvoJXBGsL/J7N6fvv3cT
# DATA q4dYkq0Hm9v7Wx9tbe5SoFJvcjIdApdBMDeN5IZAbnfeuXj6A7U1Ptn8LFL2CLMA3L1DZfZ3vre5XVjq9i0qtfnZ/ub23tbO9h7a
# DATA kBrQK4wt6uU5/vtD+id//gz/nb+Y82OU1dLGCy5/OjhUR3V4pBhweqF2f2/UVffkPTXZdK20N0yjMM51MFsnBI70QSOXAkaWg0Wy
# DATA Cs/0Jn3w5PHDrfuwEf9ob2e7873Nzx3jSBwa0oWF5L7DTBAGbTNqNxRaFUKMPDybBw47DM0ZBZz1Au0qIFB2BAQlC3I1iXXHMjaM
# DATA /MFAPN0d9BYYmELrFPG5CeZxa/v7Gw+3HuAsqnscUlb8Rk8PkjgPP9VD7bDZojMn2wuAbTDKqvq1/i4qNdKnTzFADV+UdOzJ9t7G
# DATA R5udjb29zX0kwWnmoLlLQi8T9IGkHwd1hwsqoexe0/iuGmLEwLwDzsjbPjQaBNjHoBo3Vn+g0RrNn50GHvTvvo2Ijd3ZPArkBi9g
# DATA Es4pOKjRSC8oJnE2F9B6jTT6sdeN2gdNxWp/PJ2Nf9xdvPjxeDH6saIXB+uqWz8eTef4R6YKPW00bmQfcK8w3+hWKKYfcS9c8PvM
# DATA BEzmi6Oj4Qu1fU8HkCKHb++WCGVXWNEISm6nP0E599L7zllW3nvvJ7fevl3hCDzYebSxtR1LRWaIGdbYmEFe9Cmuj1otOuzD/rir
# DATA fuqz3817w6H6zRNVBFp5mROquyfPqESF5NznNFwNlVOCMKq2hGRNd9cv9BvcJYrVSctEcZAfTDaUtaRbJ3lppFmWXXbiozQaFJoB
# DATA ErfjB/cGUjzoTQ63LlNTQ+2048mswr4mWAy7rf//nvIBpkPdhbtzRTbhBRhU5yT+wrPhoZrKHJUDoJR+cWdtbQnLxgna+/zRw63t
# DATA 77m+vPGMDOXZE5Y0JhdlY/u+Eq93dt1Ga5OcXF7hko0ooWSfKG4y6rlYmmuiLIdEldn6dHcLfb4KhmDnrSXmTXj65uiS8/qziZ3Z
# DATA 3tnvqA8376t+fH7pjqAbwtWTWVTuoarvycONXbzuFOaj6JB1higKBn9g27G0MZL2WDVscLjN0eZ42RvyiLezINe2PctxDWTnpPvF
# DATA wGYBsUlLECTw7bedbts/i48VUjTbakDWsFEcq2jKDjg2h24PadzQicIpRVtRhybFJjyg357f4azQaQgnVljX3GGH3kHqmNvVxhPP
# DATA eaupq+pN56jfohYDpbEdSMT9vSj3CDcSSUBijk9oUivpR6keGUxvlI1ahve5k1Lq1lUa32d3hTwBvAH8bC7FB0f4IFEu9pY3O5rR
# DATA TMCB0U4LsZfg9Ydb2xuKBMHLmA2yI7LAYHOZyMeiZLdB9ySCOW7CQqlExawsGvZbEC/7yI35tM+X5Vvx6Rrqdx5uPdraDzOscG+L
# DATA cqx0j+aD2dLRxTKxoOe+7fNwPKl7Q5C/TyC8pzMmWPIatmq+Mr/oI/PTfFMiXOH473+ysf3x5oMwuUtB3LJDYpreJjYJ4x0zvBYG
# DATA rhlhoOkGxbpWYWGAjG/o8uO+Uk4/iDjrzRveR2K3NMg3imLswXrTg97V+VpsG3ABxMoN3YnFQpdShSgVxJZiomtpzLVWtFxRkipK
# DATA K3IZYYqW2Hbu0iHQAc1hJkOeEm+Q/ZVkvBLtZsujtwro8+UMiEu3R2j3k0fYnW/xJsJO6ZwFfDPKxXlNQMumdfK1mHpv2j2DMsCt
# DATA CGROqPyd2OdAl1+eMqzKvZ4oG9f5aGtvb2v74/B273SXod5aut++qtFizjydUc4HF/9nNjgaAmh4qpsFrR/8DlgcNiSBPuhbo2fh
# DATA Am4aCEr8ii8Q5IefAv9bwuW0JsCZkwfqX5mXQRWfdUeYnhraQBx47pbJHsEIUoAiQ5jx3XxO/qc1/p7PZTp43h2lWQkWsa2mAUCa
# DATA dazq/gRfEzoxxtd5xRpuWinFbd/A0IG/8Vh4FB3ovt+2l6N3OqvBh4R7TJ+9gb7MuuAaAxUb3ZdUdMfV1Xtn43n3RVRLrfiwmsbL
# DATA K6wjfYxoxlAx1j3NGGPDOcJVz6YUvFjoIqMBVFygmiTNPmaJwlMxmLNwdQ2sNHnveHDS1S7qOSl/cTdBoQP9vu1HbLpvvYNVaaa0
# DATA CDU5zdlcccB9aBeMBIoKRG5HuQ/vULfv2Cqv2KWIwUjVj3dr1YwLRBT20Zts9YTnetjHSDow6FEogYliQIRJCL7G+Q+4VtjGAVTW
# DATA dhXO1vgnlay6LBYzv6yGNNaeVtd6bYIRy8sYxU8bpIY2UOf6OWz2k+6L4cnipCjJi8zo4iVz4QnnmozZTlcIesyamc71NXANqnmz
# DATA evvuWtbOsisQGxmzzviVOHu0TGXI8QxqYDYBvL6t9ymF2OuNai3ol+khfuDE1I/6iFII2y3MFOMESRFGUzRMiuxrLlSlHqF62Ogp
# DATA +QuagijJsW6UxyeGz43ZjZI+fbG2hgpu3Q/eJfzTJ97ZEhSiy0+QxqM8Pyf9/sWF0x0t2OMohc0LDdhZVZmequ4ownN/85Odhw82
# DATA dzsAKLv52b7XE5o5CFupefPqKoVTTCtCvdDmLdqKMKl31u7EX0Wpx3naPZws5sYmj79uigYuGkNMHjVAlwjeppU0nbub/8MTdbl8
# DATA oCTVjzf3rPjoYA7lvDs9KArwYgPIcDSHorxsgmudREf2ib6PjD2zK25breQka4KtE27SjbTSaEDcVuv28OEWGBFDQ76hoG0iCIWG
# DATA Ik/W1zlYzxUJaxqqpoka+e+V8IfsQnIh7zZBgp46z22rDkOvQmJGaL8MfCFgwpr6CFhpXRyROrqtaBxPqqae/MliMmcv4MyQhuDQ
# DATA 2AD/gcCTLKFLDPcsSaymUplJWQV7xVhTl5MN1w2fDYJ6rog/L07KKiz//gpy3O7mNtAFKcbF9g4tH/pxmXlXc6GWaK711/QY5D+2
# DATA T/MyS5nK2yYGi4Nr0oTDlWki5qvvbe98uk2UVUtWbufFfssPdPVts/WM6fRs3JOKMKHrakV0XdV0FN+a+jvQXKAiCYYUUzhE9dtl
# DATA ShsZMUwie6C0uYQ2+9NdOVgnjGbzs/sPv3E1N6t+IPymQNnNyl8aNl5I/FdHo0V+7EJllW0X1wLh6ZZ9VZRZu0AHzctBtKDvuH3w
# DATA bq+JqAL2+xiMc8WNOuhq0eIUG0DROgCrxBkf84HaUV215HmrltaBwDfTTOfbyoIbLPdDfXAy7PHUys4U7AI4fZNZd3aWkPVTOocK
# DATA 90ec9lWAHgYP0wb8545iJMeDF2xooXUxtdX9GYmogku0eNWP8hKVI6+dZleif2Ha73h0fuxrJhOCYuSzXsehA+pQ5vNOAWmwlK0h
# DATA XwU0gIkvtVlgbGXsAVPO7AR+ETUkOBP+5kybBiiy1KQpOsazF1eBqpMG90iTTZrjVWkUFKIWZLSHx8UZ7Y0dZDboqTukyDEwn8xR
# DATA P0cBpgBIyykMuSF1KxTpCfl9071RzSD4fYoklwtg9FLmbXhd1g2McliSY6+pQMacFaT6Cw9MIf+j775RDqjezoYDZjo5Gutngrdh
# DATA xnfxy89lxCMLh871NqM+gfASBebCUlLhRhsDM5xGXNBBkYVL/H4Sepg3Cz3O4sLd/u5maBr1zxTkEsBhJzdpJLhA8SGQvYpKocVK
# DATA fTmanOqw4DwGxSETIsyHzweaDejfnfmkxniqENel9l4tK5rAcvcjXMzX8coqsgDFsVbswHBFTdKW1IYV182os+Lv9VHW37PEhbsA
# DATA zNXxL4uRXirYrwqMiwJw2QuAWCX61Sx1ebziJrTU8a2W05XC0v3hs0EOlJqjYhr5cffW23drxfV/E44VUZSd13C2iP3vEg4YBWv7
# DATA Bp0yrrnLgz4Q+sFwPMEj6PhEyC/Uz6y51GO2iotD8Tm0iYHdnpd+RgzXfLy8j4cMEyCdS07UfRewIe/WbU3ZcgdhXh+ssVkp4/jr
# DATA TJA9Oo3FFHzYatjw8o/szK6SzrjCd6TwMhO0/g0vfjVXnoKOfuuePG9y9AH7QWRBy3nC4fAeUFcr+qsmA3mjaoJCsekSTg8sIXsk
# DATA 21zitLqNxaMsk/0z+hpEunEVNsaLXWKoOr7tMdAST1x3TJfSdy+MQcxcRRPCvapecd9Ib8Ddjb0z/a5d0Sr6xXBMWlnWaqFiFtVa
# DATA 1mYHr9XdJrTdXc2Oah9j421OD+9gRSBQgd9cZIgHtuNVrIX+J0HQj9E2YkGeiDbOmvsoYhiiAqzctXMfDMHYypwPIjazwjZwNbzx
# DATA frL5WThQLFcpMIQiBvat6tNqsVk+Go4Tp8OhkS1mYIvY67G60s5jiUsZNWXPKzgtAsMZgBvvdDQ5A1y1mAbSvlV3GRM960jAmGFp
# DATA hsGwkQ28+nxdJ0BzFUlSF0pVBD5Om0h+vMiSMFrFcw0eQIJJrA+3LP19WesiDDUNAl4eD2aIF8m+JAUg43G28+GTvc9DnxHnVi9l
# DATA W4mGVCZUR3R0sRmS2ojxPJK5lWPRT/Lnvdk8eEuPMUxaySyu6ze9eqh2xocPIR3OehUNXQCv5VwtqiSRUfMifm9/GCxWORL8ZRbp
# DATA 6plqOqovCN1eGw2OIApy+Ox47jLa/CxvACVWtObESXWlGOziRRpyWDx6BK41PGQtMMEcNO4/ePiQ83ws8kEH4Q4EmM/RYswoIGZL
# DATA cRUEcak2SHd+y0HsUZ00XxWl8rQd0kUb3dkz7BFo47hvvQ6iVppf4PzRmYoHS14v1Pu22wqgt0DkfcupJNSPwtzj/RD+6Ghdr35L
# DATA awKv8a9ORImqW6w5FaBgzCp9eEEZQOtONW4pfKOL3cIkeWuFKdwZk70vxqdWjRbVGvqwAIT2mowFe5/vmXQFSNPMr53H2zv7e08e
# DATA P74oWUM6GHx4aj10dwXNn+Kj5ok1oWD6CXKQBAVLPleHA2bK0V7r93YnauZiyntqYfEmphmO+2ZsgnplY39rZ5t0LXsiM3flQxY5
# DATA I0sPV+HpWXqCoqPZ2N95tHW/o43Jit92nmxvfH9j6yG4k0ufoG/luFU9csGxo2UnxQz+GRw9uWGgmPjdKTAcmaPoVSmPGTsF8zkL
# DATA K3VLy73Gn6z7kK42pLXsOIaruvQYGaCnQgaNtiwUKmPHbCVksVfbT2Te4pmTRgHvNLI96Zp2i27469TR5nLvE0MyCEsFsfqEeOka
# DATA Po0LCxEKAboQhVEkU4OtTPfyZpJSa3kKfxuhFK5zDr3R7bVEJehLSc9B7Pcrz9mwoEtb7xF+XzGE+8ON+9978hjBWstC0il7UyCs
# DATA x1UAEwCOBEudInfgeYbOV+LbwBIdVQ3Muqf6ml1wR3BuBxanx3MbKbv5h7kYRK5sm9XFJGiwzk+9gZK0nA3UnfWOwS7QLNI/cAHV
# DATA V4n0U6KReAM6BdtBo0KoM4rct61LYBSjQKXAl3rbUawh3HFFOCXlEBnutZYPseN0dSAv6qE6Qk8ITlk7yLVci2oHuPRy9QAXzLLq
# DATA GgI6samUZOzOsqfAuSRTGIO/DWXhgsMRLZ1FUpeYDevRAogakKcbyV33NCSfKLZYJQ9PzDKpi8mXq1QNmxD8wVPh2diGmOaCwitn
# DATA 4FYzcA674CL1ZD75YqBEyMmoX0/Gg1OGVqwzi5LIHXodYqRtxSZZKOg6BXaLph0xT7AIi6LcHzyHORXfuC8r3UppjlEf9vne/uYj
# DATA IQPq7eE0oTZLTaCXgQsQTpFwa/Ci6bkajPZfW3Mje4pWUqhx4lvaBKxES7o02GitDRFtJuuajjZL6Vk9EL4kMWtGKJmmxE3cMuHn
# DATA tPebyescpYvM9x3S/EnvM3KWcXhoenp6SiFssAkV2YrvVCigXlwujpkZoje/uC/U33yEWF7idD4gNsjdDqkyRn2eNiVPDU7V33Dg
# DATA nCmEMntvYAa9WvWi8NlO6XDDA/zjQsZgmd2EvFm78XrIhzeSW8tm0Hwhre3aX89ZOQlDSM6dUWAnkomOhuNhflxEzxw9KN8ghMfs
# DATA 4BA2vy994c6RWZ6eBUUc50AsEaMMIkdYFYoSNB3VProUFfk27X4eTeYkbKBXuiOoJlE1REKKOfkllavrqfH1j9U60IK0hqfiDc5Q
# DATA SeNGtcdV1GnWs0jkM92IXEYjoxd5ket2/wUJOvM8mlJn2Vaian6oTsgYfeUK96xUSXLx0PynX1zZAsgV1AuO4+uL3UTOXDrGVIsJ
# DATA Vl3QJyOJW3Ly5mTyCmY77KwnpCIOZ2jFoqJZXHYXg21rbHy5C2KSe3iJjknTFQX6OLKfL+HDKrTriflBixAR+aOzBYtXQaDHYoWX
# DATA CFrkyrcILm5ajcZdeYB3lkpK9NRUj1vXeZkbx/7uxvbexv19G62kIcpjBnF7qUGptPD25F4duCJSfVbhG+7GXLmMMBr5VLAdKyJa
# DATA zrKU6w1eTJUoixGSYh8E+dudRWdAdrp4wrnRlbzmunSqqEeWXUR6ixnqsFqvJUOxnei55k7QpsP36vzbLn+mDZOQqQrKG38SzK4Q
# DATA n87gGqq7b+6T9rzbtDwj3Cx23vENzkxLd2Cp2p/m1RV1Kf2nIDorZYJImS5J7g5HDLiEioDr6pu5N5KNUbAWEiehB54Nn2EwmHu0
# DATA 3E9XXKN4OC6qJSvf9Je87dsz9mzgyHF6eWHWKREXT0TUDmJuRDxSeRuK9/EK/bRio9tKPfEPgC9Kx48J3De8UfIH3q4uHrvdlpHr
# DATA NXbVNhqRcVG+jQijoqc+6l6hOBqY6ql9U6e7cS/RSUGB6uF5KKFF9eiRwTHjvMvttmTixRKVaHguM5TIACQJxA5W4ypsm7m/8/3N
# DATA 3c8hpPyjh1v399OsjG6Z4S4/XuGwwpUMF4dsnQUky5x20yfMtcQfL6WWpQP+NnkjF7hmGI6bxLmYi1VCn43wpuWpBHUUmJUlSo8o
# DATA ayNsaVZ/ZoXCjzTW4fz6Leke8HVNWgj9peBL3znfQVhppNlnbO9a/U6SPhuMBzPckupDfU48vY/xVGwagc34Li4RRi70LVldkufD
# DATA 7oiirfVpddxw+GFxHJpxyYhHfV0mztnoHC4T6qw7+IZivRw1jY6xuHx4F5k/DINgyABwuYoFbh0NZxhkMoaUSVwilh8M7PxYtDjL
# DATA sbco/pcWXVECbMC1MWy63Ps6cJDxQreouaqhW7HwkdeEwQ4BjN8nm6ATWXKN3G117pKs4kADbZ6z4CA9ifkNAqNYv2XIYklVsZCw
# DATA aj1yDM1FHXPGjko9/StQxpne1kOgvex1RxALF64SB1DmYwigbIPZ85gvrwvnp3UGPlN1bYsrBZPBSsosrFCE6DIzgDeLHOw2pnOg
# DATA YyMZFQwIHD8vAvuIcUSsIW+OHfgMh58ZziVZBmdsZXwOcYPysTpa6UwRzckJxodgzLkGBxAXNWmCLEX1gOhxUDhyVYY2QQK8iCu8
# DATA 7oRVi5lH5AVAXTM37mhAgEEdqayPAjigzT0DUmfXzHHYcQxu9mxYVU7ExZwvY7Z0VdW1Df8OtNdqVmKKaycEnabbxrlwbfDblwxM
# DATA oTKpQhKm6PnEUvIq3yr2jApsQ4S3CD0WopxzE1kR9mq/VZJFitz/dQDU8wGrf6oYq0yn9Hf+ZUVMcpR6VyAZhLARUAxz94qGc0ly
# DATA YXrnBsy4NEEUEs/bkkyIIvysfeHHesgNdeUNVG0TXUrtGOEDsWtGZBRxFWqx2Fy986Sti+xfkrJoiuAtKIfPnQaKQt8O2q5LW73a
# DATA VybSr0R4qPufmzdO+F9hB0q3SuyeD88YxcmZjKtMdQloFCF3T4Y9ciMe9tWHw6PhYIamHPGT0aR092vLN4nF7gTJFJ6I6lqtkI9n
# DATA VpGZD0Zar1+ryO89ekP8n1MxNmiINR4pwZsZltkSLBO/0m+cm7vuURRa69LwWhJ80sHY0u0IjC0b2//FACQIH9cnsP9HOGypF4Av
# DATA w/puQqwkClOCuJ9dFpVy3p2pOw8GgEO/byYBXgazMipoIPULOyDhjfAT0xPf89VCcN254w6AITwsbt05j/6GRAFiwEJFeCmt+LNB
# DATA Y/ZsNDmspTfSLLuoA/Jfa9Q9Oex3sVjTzwBX17lcaAgxXa2PoTIesGIsdOcpcZdyIlybZhvbWNemlm3jgdEc89jUsIIeGSwC+nTU
# DATA ccs3xkVR6+ywJX0zHFLquP2YGSrw/amivIv6/jiGCqPHuRbxEakafC614Zd1dOw4FkzxKMgCKeUrpov9VMiRUe6DJDDlm1BUHIt4
# DATA 3hWJZ0Wbz5G+ImOycpeeKSl2aSxFTOMdXtaoYN2oFju2tcL7WRSaPfy62A8hUrzyzerjze3N3Q1hUP5GL1dXvX9YO7/oEZXKvMgK
# DATA LiriRmSjGmK6ogeFrgzDdC4VX5FWvfqA71HhTTNzLpVl5eIeUmWQPsaToPN4c/uBi65r7R0FUvJlVDuhaSOyYXF8Fb0muKZK47T7
# DATA O0IK2WBNglCxTT7mqkjz4nmOOOM1hbXJEPi2fgb+tNSiHthrWcOZHvU73rpEffn54kyNL/fTsRFLsgl/kdzXcrX0mP3rg9djp72l
# DATA 8qaN16rKwnjTWEtk3euD8d53Dn05X6PvX1Nt4KoMvGl0rh7epBU4LmOdDpezQ5ZKBYSeDlgbagiVCPvczT+q5MUZuko9w78bG7Nn
# DATA C5jsx/imJmClW+kWMfDkcDHuKzaeKPLXHSVAZDW7yJEwThbzBOcNNF+QgQH6nDdMImSoGRDNO11urJaurkpkNtBcth4bRULRFyRt
# DATA lpYRSCxqErpqZoyatfQ7mr3VGbl9VusPS0DAXno0YSRMzNXGKW8N5ugKn/G2qdxBTZ5XxSbSfBgh2Pg7/Ae+zHHDZNH04vC6AR0P
# DATA zj8d4FApgM4W+Bl3PHDbwZdO9k3rEKDexNiLX0aLofo3K8lLLXM8bIqntfOqxvInC9WZPBG7E4lidCrrZu+brQC98PZpME+OyOlO
# DATA QN2ZrXrhJPCbqDI1tPMvn2c7Z9Xmy58c/r5rp7CfLMbqbgYzCVsGql7kiqoWzIljM4nOiTae4A9rvJBboGxWprOhOhICmpmaroLN
# DATA nAWsY22ZoSuCHBJ04DzFEsxU8G+49If9UXIx3HNbgESQz9V1fhZ0aF2RfHNcTXobUMbZlC4iQYA5qe2VuJ3VqQLSBsDFFfGJOh1U
# DATA dXU6sBqdDvspQNeUfDuvIc9RE/YHv7//AXfCfaS1lI3p2ZtuY0397+6dO/iv+p/z76319dt3br+jn9Hz9fV33nn7D5K1b2MCFoBS
# DATA oZr/g/8+/+dnjDu/Tmqu6831+nUUWa43D86vD/vXm9dRQJwrOqOO3PX6dcytoR6//NtXP3n1Fy9/+erPXv7i5a9e/dmrn776ycsv
# DATA k5e/TF7+Tv3121d/qp6pJy+/hr9efvXyt+pjIThBFf+nev0vL/9RFf5JwVf1RP37F6qF37z6a1Xk5a/hlWpUFVVV/gpaU//3K/X0
# DATA 169+prrxU/Xv36gPqUZV/Lev/kq9/PnLXzZU86gKu948v64zv6hOvHetP0HACUzV8f7Tp+P34I9kpCS11tOn1wdj9Z/33zsedPvv
# DATA v3cymHcxr1I+mMNL1MLhe3wDhx8ePx8OTgGASf2pNXHw+HTYnx+3+ko67Q1W8Udd2xxWcyU0Dlrrtq7j+Xy6CnziOXx6n2pZ3YNs
# DATA a8P52erjyWjYO/MaYGFuNZ/1kqdpPhgdPU3vJTTl/sP52WjgPRuePHOeoFNe814y+f/Ye9clR47rXPRVyiFL7BYBDFC4d88M9/Am
# DATA cZukaA4lhkPkjwJQaJQGQIFVQPdA44mgJNs6O+Q42uETcRTHEWc79o/zn5LFbW5KoiLsF+h+BT/JWd9amVlZhUuje7p7bimRbKBQ
# DATA lZWXlbm+XJn5fb2fUPOrn6bk/HBzL0jDMuXFugT6l7LAtezqau1YRlDI/z3vOEoXjJ7nYS+OH3gsskNo+WiEuc2IHNIoHg9Sdqnz
# DATA ESHsgNyrl04AwGVSAp1sD3F1uk7ubeKFQYqFkHkM51rx7s8XgyU/GyeDaAqCJ8VZS8AQ0HwC6knONZv63Q8QMwdMGmKfive33l8v
# DATA onDuHcdjgpC3b8lNt3lnUBKOUYyoLyWj7A7x/VaQkr2kt3C9kh4f4TfGprh3QsnfoouvPpyM+a12StxK6SgM5+vSQxNU+ml6wcd4
# DATA RVE/Jk0Bsv6VW36COzBBCJO7t2/JjfSBewK6CUQK2UQ4mITH7aGCU6fOMqYkOU8Popmdm2/BDeKm+/QDWkfZwe1bgfQ2vNV6vocJ
# DATA Sq442SIiksm3CqUxDY4J60RBeRz0pFreA/6iy9FRoIwPb9iQ3g+OwwT9mNOy7krJfqIwNffdnwXowJ66XrwdJmju/RD2eBInD7ht
# DATA +NZblB9VqSiwQMwBHtX1c1sJSmVVMcOqEp6Qkal296NRQE04A7Y2R+fIxOkzYb5phZKv3b09o9tCD89S91h6o+CYPsTHiBJDr3DE
# DATA HQAClPwzWoPhKiw1rnj0LE2/eeMdIXrqbXN0sWW8QNPhYR3w0l2X3jq7e3sQHWf5lqEhLVpGbzGfFzpMvileJ7CqX9MLaf4MZl9V
# DATA 0YVUsBAZTwfUq3Pp7dJotyivsHOp7TXVri5Ipft3f5B4s4gytphRJdHQMlxQpcTxGNXto7rfCMb9BS98DscxzyLCQHaSezzae4Mk
# DATA OMGIgx2EqGFqL2Mc3iAOpSkH4Ry8iDQTIQy8QN+ijGOFmSlymDKpHxPUjxBMl1q/iP2Z8t6Cwd29PaQpASxxlu9RZF12VSB6LLMN
# DATA pJspXlF6dONd3fa5rGTyaXjmHo/s3wkms0Pg/uOgv0SGvH//N+9C+ZdW07m+hUEJ/Un5cnL62Wudt3fe/jxvL2Z5CSd/xT7+ci7+
# DATA fA//HDn4K/bvO7n3i3n3G3HuYpF28Y1Df3Z6EA/45/tOGunjNNQe9J52mxIWpDeyd9f+0y4ycE2QFTMeqqOWVHYyKw7PqCZSVdCP
# DATA Ena+HAgsVARXD0Ma7YJTDsuNwyBh0YAJOW2yrHGJHTAVIpqEA6+3iMZzlADjYypFppz+MMUjjLZ0/nQJ8IbMo/c1HkiLgEDgQDwd
# DATA LyveO3ON4fpQJ4fHR8WR2+KIdbY8rqFAMICH4TAlZxGNUmZYgL6epsyY5N0PwwfeZ2Qr2BamFylG4XjGMS9k0guGQ7QSAEkwDOdL
# DATA U8K/iRdJ5qNV0QjppF6ymBqo2cO2qjCpeG8pSSNUKcqxmAGtAGdqK4SNp4xh6AaINcQASTQ8pLgnGC/nUZ/RDZUtTObYK3BERQiw
# DATA j0NvokNa/VHYf8ChU14i4vBpLjP/+fn/k6qyIlrM+4vSfjyjdBhPWm1W8d5A+3u8vs/cGlSwJUqu0sITyOoxXhFOqKWGOlGO3FJf
# DATA DyIai8ZhiXEg9FIAlKVup1nOqU/MubHpGbrD1IjHRxCUYc3uvhmfTAXmoSJlD1ufLAZ74wpZEzuVW1KAcMoq9XKMcP1QDH0Up9K0
# DATA 2L2YMMR/EIazrFMH/T6w/zhGZ+j3+foREorAxQiKJ65M8h5IJ61478d834JbjW4PE24y1KXpUUh0hgyPQj1IkPm8h9EmmksRKGm7
# DATA u1CNLci42cxVb9W9MnxIYBFFPKHETFUMefKSa8h3KMdmA1QKGhHs+xvIAOPhIAu1UBLpE6yDAFmseK9j8JE9DGiSBH4xpLFFmSu9
# DATA ByfF+DcxKYX2Lz3N2c3Z7DTD2REm3xjYvwzWvwKonwdNhPe/+6gXPyT48lMI5fTYSst05TEeekSIJx6Py72Q5sJRnBykE0p69Bjp
# DATA PpoECVnDQfUQKyVHCUI/B8dBslcuz4JZmOwf9uMxPSKXCJftH2L8Oqi1Zw9v1Sqtpie/IK39Q+xnpyH/pHySBLODHlnggzKVbfA4
# DATA eCTJRFPqINH8ECoC5QU2qRLWC8vxcEgFOqj4fjh5HByMkM4jvmcA1RHuJGUy/v6DKfXdA3/28LEYSSmazhbzkuwDK+EJ+JpHnEX1
# DATA Ln1nRf4+GkQpueEl/cyvHo7Dh4fkLY6mZd46eNAPIW59+BPqndFwWVb9S1+m+SmBFvjVg0Zj9vBwJuDggGqCxkyvVqnh76G0wEFt
# DATA 9tBLaUoz8Kz6W6loDB7Teb6mqbz6smrNJBhEi1T9LF9KlANpj/KJ5KnVrB7SVCqldGYxq3QfFqrxABMYVScV08V07WRXHlnZpGFq
# DATA msrOqxVzUEn9mBEqdo2n4eAOFq8/fbRSUC6+nYCYmErigFoGXmXwKJ4FfZoNHlSaTV0aNQck4xgSQEjLhAcjeCD1aP4iG0XhmphI
# DATA 4aI2mOK9iwl1i2X+6iPq2rCYg3qhUfkusn35WdsyNc1jyQeN13s/5ikSu3HqlZ/uWxfRlPGn+ys2zDPpg1q1+u2c0bXI6DZYF16/
# DATA v3s/zkwXlltpW4arja2uC1HIf8m6KPlX2fWpax6qrPJnMeLy6iBC3a6cjhL6clB9nEuOsPqnj3Tmqo9NhVi1UOtUKW0ytuin4QEj
# DATA J3JTj3l+ZPr3URINDo9oGKrUuWS5blKtyt0VLpJ5ZtNgwMm0kUqx/9upNijVIfQdqP0fbW0jXbpaxW/qVKUCKV/hEXnxR3bC7WrV
# DATA PFL1Kg165PGoVhr5pVG9NFNDeHkez+jxUU1GP3kd5leAyZJQCfrQ8HeT2Z5faeDVpValeXxSalbwZZ9G9GpD5VTVyf7hmJAQmQTC
# DATA rsiA/EpDAmt4lMqVar1Jjx5OgoeqDLVWf3SoMtWLqX9OqKB1zrS/W+ZqMpyW6pQ1nyseWat1zska5cVvojrz7+Y31+XN9BJP1Tql
# DATA WC8mmH+Se8ZjVLAuWqvdHz2OJkel9PjIWA1rrh1a/VUZSLCYx49lTlzi/Qri0VVXgTBdza+SIZcwYdrDk17Za2FMNxkRJ2WndK6t
# DATA Fh0Xh8vJ989PwnDKllyrNAumXKs2zbBiqm2d5T6ucPRC6rItddmQuvRX61LXml8lg1jrh2gukS8QjwuMHvAf6Xi+cq389zGHQ86t
# DATA hWI/3fR2LxDPpaL6dwCBPy1CjwODVA4L3fJxBdGgR6Bp4BuH0cNwcPjTMsdgqNyH6JTlGlr5ENoeVNOo6A1DtBkWUE5OWVzQI6SC
# DATA Jx9XCNLEenAsizphC22XH/XoP2bvG8bexWSaHtSGiUf/bhrfuINy+l6FkAO9hsvKQ6yGNVmTNprUEeTuYXS0SEIDJLOr/YCjoVY6
# DATA lY6fZP0Tpap0+LVqKnG+LXQKz9ekj1YU4C9UTbOamTXfvd6m1cM8IOWzsHNnsiuVhu+V4a9p55Jf5NFgmL+Lqg4t92iHtkzCGc0K
# DATA 9+olsnNqlL1qiVqWho0sR48r/SAZPLI8i+V1Wuzqi1aYLpIhDoufgy+2w1F5rzc7wOy/3B9F48FqMfmWCsLnpcpkQZPSRzZA4CuU
# DATA EH63jacrdXiC7f02Guiu7VPr4XOTBtkG/Vunf1uAVoV2YvvMNQDH7PLdZQNQNw4GiRRGQynzwXQ+kjrZ86f7ni7LppbwV1Hb44qJ
# DATA mxZtnYYBKhYGCXOLp9CAVKBx/HCt8Pr4gBQRq7ScXLuDvs1XPdv5tau4TuWJ5rvYKFWmGnH08JLrJSyf87iC2IJBe/512iXexIs5
# DATA qxBR+5aKwLcL9EB/bQ/ktGRT4aPcYCVwzx7nPWVzW2xAlYz9R2PdjNLqC3UZjk5GfCwTo9UBTcp4FNU5OqCizJemjOwJK7L9PYex
# DATA K02NmlX382VY0bHINUi7YZeueoi7yryAo96SxTHH0aMd4EZhjkIjB82bon74yK6S4nxMd0fdPcTvVqRRaHp5ZIEok/XqDm5CnvUC
# DATA TDdoPriDkeRswzPffHwDplvtELZPyY/XXnU3gJbPpTezHLP6KSXnPj16VIgbUAcJjorREYG2W2zTNJAvk8gkbzOd1uqkckPX7AUF
# DATA bKt70opvLeCC4hAugEAl6cmkEI8c1Kx5Vq3BI6V0hayii8GbQZCOwnwF/3gUDQbh9NNcB/oLESIMpvPH1N0emTjYQ4bu9twI84Ps
# DATA fY1zur5dlZ1NHbsQdgumyxOEoR9jbURaeRhMovHy4A2CWDH55dInr7wb9fQe+vfiafzJK6UJ/eF0832e6nJAfjgap1Y1+bvbo4ql
# DATA PCpEpYpBqwJe1+/0crNb7sJqEnVedz3Me0fOsa8mPlmKddvdrwOdOwDAosl3slxavc+ygSb8q7ohF9bgmcpu8UkasbNodWEmusEc
# DATA KrNoPC4n8cn5KFth6nk4M62uh9FG9hMGcdP/G2qAniOEx+kVe8Fj/kk3HA2R42CWEipRH+wJtG2B7Jjno9J8INMyrosD5CbnR3cy
# DATA xvk2rPW4QjkIH/FILgP4Qe1Wuca+0YoRWaBBMEO8mM8Wcz7ZUKwsmVPxbv8ylm3WoFkccwvmcfJIu911WFYsWg90xqAf/5dJOIiC
# DATA PQuitWhY23+0MehgRxrqLYy9KqqQ7y0Kk6x6JzYWOY2B6a5Uk20zPD/dOP8sdMo6Zq52Vebnkybo0uSxmudGFwJjGqxuzo/98vVT
# DATA yDoWG/IzxB2rZQUwbJ6W+0MdY2xaKEU/eNeeS9nm6Rfgs4axq3bRqLNdcB2WNMrdmB8Oy0johb16N2uc3ITClzCdmmrm3cPupd+5
# DATA uDyIrJn/8EBOpmTKPeMlzbSchINFPxyUJzE3i3yl3rFuTYwT/27puwey6YM+BEP0m2AaTbKQUebnD3lRJFrzi86GnPLRfVG6YUkv
# DATA RhUDHoKPuTUV/LBCvrJSZ40KjALU3LBH89MHZrZRvOnx49yKod61hR2C9Md7OBlPee0T+/IObt06OTmpnNQrcXJ0y69Wq7fUBi9s
# DATA IHo9fogbq17VazXoH172hcV7sgGQvvNFTway7HvCz9V8fB6SC+I9U/VqfdDoYuPj3dtMe8K7hd6rtbxad1T3jzvf9xvHteqI/tv5
# DATA fq3109zDQ39YH9blYWQxvyqakocMn7yQHZrI02SeSxCP1f42vjHbjEWG21viF943l+2uU5ufzFV70fkg29Fj9gCEA14LX5oNeFaV
# DATA dKteo9H06t2G5zer43rV92qderlebXu1Rj1fMYPWoBdWV2u1XffqnfqPau3W2Pdr5W7T82v0eLVzTH/fRdLNqp9PKhwOa1zHPF14
# DATA wOX/VqPZrDbD7GLZNH195aVItVM7bvi1SbXs1xp4Zbnb5cyojHg1sYpLvsH3q57fqB3X/Pq4Vqt5zc6P/G7np+816l2vXiPz8Tvj
# DATA WrVdbrR/5Lc6+eJ1+t0wCFaSbDepVrqjml+dlFtV+ucYHxt0ud7ojGo1utxs0j/H9LGQ816rV20M1+W8sdFS1fZFMtQDnFB8pCLB
# DATA B8rCD3l+f6A6y6Ge2h58q9Vs9eq4YKJP9Aj/79AAmtUr/sG3wlrYDNuHKsZ28K1mt9VuNw8FYRx8qzfsd/p4gsPO9POgVfcHh7K8
# DATA f/DJK/fDozj0fvgOTRc+CkaEPUv3ePtYSkNhOQ2TCM/qIW2n2zE8VbDbkiBTNqQfCJr0/HzQuSNAwNxuvJGa33wvpD4dBSVJurA0
# DATA d1gMhAGcldqVxvFJqS2BME5Y7ZTbZXq/Nb5FM9V8isVAuQ3zVMOsPqBj6Hk/kbtrlkOVAjn5BviffoSdRI8usDyQrQVIBLAAiyRo
# DATA Vb0YuPEQoi1uxMhHBaobwWyutKWVop0H7lRkb8XGGDZcJ1J5vNrXf4Ku/skr2L1Hg0TUn/NO8ilvgPT+EsRl3p27Zgtk5bNFmCzv
# DATA 876AONlL9617zc33kiRYVoZJPNlb/9y98ZgetZ5Ve/n+KlyC5FE/gx5ewXZAyi3PLb1XvU9eObAzOAknOOUtAmfvBbM9TtSokjNx
# DATA 8oNwWfKGwXgM4973HoE4gP4rCQghP+8puy+ZgPb1O1TVe1amXgXX2f6h0S9mHRd66WI89l7z9iQXlVGQ4mX7dEldoaTkyoGVgQMP
# DATA Rz+F04Bp/Q+9xzjy3B9RrtQbLpIiHn9sl5oP50uxlSjtI/14Ko/rHw5VXeTKn24of0nyDSuZHkXDpRbIMtWCLTZryjLEIfHVTAbL
# DATA PUye901ThKDC/cu9T175lkR+P3mFkgZpUTiGGGwFd6vTGXQjvh0WkhzFJxvTFDB64TSni8leNNjPSvP+YtILkz1O8xPQC9KvFV2b
# DATA uUcHahPpntDCIXHhxaA3ffIKvt6i7hxND/UxFznj8kqW+0WC7P/ww3crsuPyB3w8hL6DBc57HVx8P0Y6n5a8R0j4MRpDHg3sjiRP
# DATA vzUOmXfjk1cCroaggt1/4L5Jxvim84veRDnGpf446j+gPoWtpx9FkzBezPf29tHHkakkPCZQkWWK0oHCPOFXVRWSFaxv6FbAbAIv
# DATA t+spnmJD895wioKjbfAAE+pNQBjy1jFl+l3F2UJppIveJKKGLHnhMTfbXXqMP1bAPkN/35SNWXuqqTkhmo7TVOhH0AmJ5su9fUp/
# DATA ihseq6z+JbL3YzlwERyHn1ImK/TgW0F/tKc2f/KLxgSa00BI7Xh0oQzhK/Lz40/VG/9CRsAo5b97fAO9UT/34091K1H9Y3c8GED3
# DATA JX25vmTOTL6/Ql5lvBiEqcpGNiDSr/Q+s0lufk+T6KOFra1vyNp97rR7S/CCmmfyxo93vkaGeV+KQwOMfMZ5o8eHOqt72eNr2obt
# DATA Be/TxbmKqtKfd6gOKoDcRaCaprZ7x8gFVIrveGtvP/B+XKnw50Fp3R2moQgBpygm54OHV6swkulcFWF0y54x1Wr2oS9mA72ZPLeB
# DATA X9X762rb+/o97ofyjKTFW9pTtZ0dZ0IJUByHFe7hj+XfvHmbBa+8jccPMwPnW1LdbPSTqRTz8OYmlIepDU0qaEQksoIBPnll3U4+
# DATA O1v8u2SMP0oGuBkk+cwe5Hc9Esu3dSbKJ29sG1UQJGPjtfDLtmwfqLx8AirQCWEPsTaThU2Ws6E+dQaU9eivhO+mRzQZBPTxGMZ7
# DATA 5r10sWBlurdssKtDc6BivWXBbDK7Ubaj6wdw1Xho/qZGcrmBvD7NrRiM8S36e3G4l675jnCimurnSmYmZE75NalF72//lnINg6Dx
# DATA a7JHf+J345MweYMqb89UMXWElEnc9CtzTxNKQsHZrnFigu6rHnpWh0Cl5o2OLtimweSNIAGi6/agmc9NZolcln3vO9/x9nTW7tzR
# DATA OUGmOCFjAqbe7txRRYH94hZZ1qM3/wVnQbobf9yXsrz6qjSUAjtYOdTVz18yuINv+3JHlqzUB0bHauaRFOORtCFuMInIb/vqnoL7
# DATA kLTYSjmHYcqOg1pet+iazsj9CH3RMgoUx7Tj1g6ce4hehDwqM6VK1ons5y0ONyrEsbd/5y5jxk9eedscCkM3eXUPsO+TV6TrUfm/
# DATA K995DsjdfR6/jW11e/7+qyjwv/+u8gn9b/qmniXH8ZxDrV4w92o0Y3lVEuDDZpQAPbT+PQSebuVvzd5V43f9x2+sB3WGdniuP5HO
# DATA LTPA7ECmO5jtDmafdzDbHch+oQ9ke7ntxuoc9DN9UNtEzvjn3AnAsXV8+/6MWffg2aIBZE306e3sdt5WzOfknq3z3M/LqcbziFvs
# DATA QCnnXyLOd2/TSFvshnqRDNkwKxUdWe+yVvDkQjDmb/mD6sXFK+nS/RiVK29aTvs6GyqOffcHK2tfDFMJDxQO/lvP8BcuB1fA7C43
# DATA 7QG1O/hgqL2Ah5L5EpuKzfMz4Q1IRwGfiNUW5akNFzQt5OPIix75NQ9RXQ9zEErzM84H71KK4qTi/WAWTvmc75DP7tND6jA/G6tH
# DATA aY1gdWSTnmxDYMEn3E1vhlYDJTRVvAE7Mu94hRi35hHg88ScbUILBLKPcC7N0PD8FY45w+BwupuVIbwPFibc601xmdmP5B0R/bSY
# DATA ATakFQ9Yin9MGVLFQwR5qMcMgNRUtyG4HDMFwHCREIpYrLIhvJiHbU0KDr059HYeestbmOPXcfw6F4VtGwHidfHu3McWNosOAq9B
# DATA bBPEeYaB5+lxvG1zl9jd59l0dTkkx+sfjD+wKKK25Ohr3NgYhATHckxAV7KKAu5N9m9LTFR3wCmvR6GRJDXznBmusiscFePtH5Um
# DATA byLSXNhUfN4QhYuTgPcbNdVmknDGu48qMrLf4jwWsipRCGMO+LZDRvVTJp/mgslmvdK6wmxKZIR+1lEavnBbAq0qU/oekynz0O2Y
# DATA B/wscz7efLd24Fdv34oVKize01T3NLfcU6uqm+hDdtctyVZWFIXVdW2qVTB6MOsGc5vyiGADP8FAIpnQe3lPsCqnWg2F99KmmV2S
# DATA kSc65hfNyE/PpQZuSRKYP6naknVaO5Xskt6hZq7ctQBngAmZNQDY1FQMGqXbL6hUIH4xgPI9coY0Pgto1FFrq//Dx4ZT7vkMFI2j
# DATA jRLBkRXv3mDg8ZlYBQtS7T4zDOm9izUUxeqJiYDxtAvQr0ugl0GpAHEacfBG7MKgt80W4zH/uMAyLDn1KNHg/4dpKMw7QmIjvD9R
# DATA L6IqFqp6TSKlbR4LtilngWAJgAVDaYxEmNdEKaaFVKSpDH6a5Yrx+hgE+tYoBx/YC5kvkyuNB3hpEm6NFx812w7QAWcHnM8DzgWA
# DATA 5JCzQ87b4fAzwFj5Eb2NO0cqnHnBQPWGDDYXOBvhXAzPGzMiPgjn1KDTI6G2y1MvirZYPITfihUFZMaUKHyIRZBciM9iu6K0gtqy
# DATA eHtUZ/45TeSsOzvluC4hM0NSCQSDfUrgWwwku0yGHQ+H2P4Fmj4eC1JvFJ/Qzx61kLhLruuKp8AFKC0pd8fwuxhn4iEPDFznFn2l
# DATA xKy4OHmnNw84mnkvgbsaG09nSmQX7V0OygV9wjgg0jyhESsrGTxvmacMsiGaJVODccrbxYB0UMQjwmKpHtUG1HgjGs24lbiYcsqH
# DATA UpgyqTjCiASdjmTuJCBGx8viCaHGuWIXDIAKHniaKWRLOd8MljwSby8o2lBClWhjXcb7Kv44DEMq1iAaMrUfze4A1EBwiD2M2IdA
# DATA ZjWXLRiso0y/oCviF4aA3kcs5+OxTiESZGTF2rQIDJIp6oIYRNdbLMWol3PYMzaJbinkh2G6poACK3ImvEqoakydUCrHLU/ACg8j
# DATA G6MLstdJwnUgFk1a0jgSSnHBIMLZO3F0glMVmSRZ74fgfxlQJRIuZOyH4gPnLQhM8BMPJOKqQ8osdgbrnsg7BU/qqbSmOh1GyYQX
# DATA R9bNbblQH1HdyHwcWr8zHCMlmGTY1qkHGfScLX6nEr+W+6k+2BwJCqjpeZAKFubRyXtPk3vS6MpiDwylleS3iSFT53nA8BhTAwK+
# DATA 1NLBYh5h2AgS5umaKOZJZj+VAQX6UhI2JoSA62pKsbG0fzWNT8Q+0Uuoi2CMBGGrLvCbMac/x75K1Lb0RSrQDKEEHhrZtwkuseIK
# DATA 6PzUytjSEI2NSFfC04WEmpuqjzASVZiUkJocB6SxIyNYYZDNDcM8RZgui2yyZj5h08paOF8w8wuI9h8/LhkNnfkRRH6Tpa2g8/+d
# DATA /eL096ffnP6v0y+VRs6Xp3+i/39x9mvv9F+haUM/fE7//npVOud/0A9f0U1f4X4Wv/nT2a9Ov/Toy2+NiM7XlKhc5q8Q2vn52a9K
# DATA 3tnf0XP0DG6Des439KY/sIzPP9APoqnzh9Ovzn6pM/NnuuX3ItQDsR2npfMczGYwKOP4Eg04Pfozz5FmH4UxpZNEfQ3BKt5bD2dj
# DATA 8c9jHhFDGRvSUTSj0WJsRSP04IhVxFmYxQyyuVA8Hiv/RC/VNL9bRXWwnKjSUz3FSevk5zd6BLlpYZ11LXN98jqZ6ZhbAemyy8UH
# DATA xsI3be5+V76zR79ihR32a8qtx2pzK5ypE9jZsdmuXmIHa+8ho080TikLMTL4Re0hIJOGYQ6YjsifcD0y3X46x0y1sFtZS3MiCXMo
# DATA JZqv6Oucb36bA5pretbTktk5vxhOZ8chgetAAlpw55IA4CUJbt6Y878W37+T67+o578Zxy/muVoPmQbPs9e7rkOMx6oBluLJv3pN
# DATA eVeFPOh1k5laSVSNR3WW4KVK+CaUqklV3ZQ8RYHtJaPlfDThVOSACVfQrhI8qsmyhUgaiMcsL7PASi1Y0ueo7bmKz8oxuWFwHMMr
# DATA KK0ZnWO8QMRN2J3SgxoxqHN1hxleEMUixH4AI06C6dwOi/XjmdPYcRo7TmPnOjV2dvUqO01zdkXJNwz5L4P4rwLwO7Udp7bj1Hac
# DATA 2o5T23FqO05tx6ntOLUdp7bj1Hac2o5T23FqO05tx6ntOLUdp7bj1Hac2o5T23FqO05tx6ntOLUdp7bj1Hac2s6zpLbjN4PLqu20
# DATA h81h/zlS21lde95Jc4drV9UedmV6/K5WK8eQ1mwUar3R6uR1c8KwM1TCRjjcSNnrc6L1FtOA9DlVX5Jhqoxao5UX8alTha+RRmo3
# DATA vIZf9aBuU2t2x7VO1fNbBdWeVq3Z7PRWlXIada9R6/6o1m2MGp1j329Oau2aV/1RrVofNdrH9Vo+C31/0Oj11hSi2almhaj5XVOI
# DATA ej4Bv+sPmquKPVSxXqPtj1QtWuo55oEV9ZzWJdRz2GIt9Rwy/px6TrPRCS6jntMchMNapp7T8lu19sCo5/Q7veGgm6nntFrNWuf6
# DATA 1XOUjZfZjI1fqIuCjna3uZvWBarq7EdK3eOTUoeRVG6NqdkfHe6stFN8mwpw26EtgRjqLhwtuBq5HTvFVbkdNdHsGLCKNj7knRyj
# DATA YBCfHFQ9RDeqnm7JnEAP9+vVV+iwu4HmbVk/ydV64abcWpm484IYzuGG/QCr3kqpJK2L1Mq67ZaU1VCjXJvuKJllNEz+zg+lqjFj
# DATA s4pPrrXPwYi5yrMbUxVGT16AQpzKjlPZcSo7TmXHqew4lR2nsuNUdpzKjlPZcSo7TmXn5VLZiYaC37DuAYt/ZH8T27mjPKZyXPJb
# DATA iW1x//CxJdPzSOoNlXGHk8GpI5PMq/QE5Hc+eeXV1Xcooz7UDkW9ZPXG7BZ1QIPuYpx7qESC3scxLun5DOXHSz6do99azFLF+xt1
# DATA Bt46lMYHz9DWZFAmC2V9A/3w2jaPf0VVYTCzKSovTlXmD+dZmWl0/OSVd62Td6YYNFyqEshEt3DOxx1Bd0fQdz6Cnj8Q5s6iu7Po
# DATA q6cGN/JtPgtn1As2nustNjkNR/6YgBbGnGZsKYr4NhqEQZqTbuET0WC2hHIRe5qUhjM5J6yZVHgrXeG07K5n0LkIzM8IX87kfIoS
# DATA lF6FEOpM+Ph6TLuI/K05DKp2Wa3y1yvsChPkT4oNXhGH6x8zPnNzhbfbgv4z5HRM9qLUqurNLO8GEDM1unzOc7xbd5jh035qhaEd
# DATA iBKHOzGgyX1M7rqJ0F0NqZzW99TnzXfL8XpmueNPm+/kMVfRzPbDzffJuM3l509bSOXloKmmcxccarO5w8Vs4XLPWQLi5zata/YL
# DATA ovU81Ol5gHzSdV6sswLZJof1zSggqJotL1lwbfznb/67KUcx41b9z5iiFGPOOJhl/KtqKZH3pCULUCQAo8VMxTAFEzxzUYOtNCIr
# DATA ZFGmYDYjm2R+XRqY0ftoEjudy/F/8LHOwX+keWiZq5oXPzTJ7AkZtzosrmJeds/MTj7rrpEdrDaBM1xWRTE1o49e0gWOBbOl0L2W
# DATA EECRtfVCTZQZ6kUb6O//5+YG0kYvzfMOmoEMOdUN9NFJTH00oYHN06f8UgVBaExaTBGJJJc0q3jvkJcHyJnEx0JIQWVgwgEQGxyF
# DATA PKyigWT/sGqnULNbqNZ68lYxJbixdjHDwkWb5R//x+ZmUUOMtIrQgfbjhCYjpudM1URYLvM0p8ecrsyrLJ+8WYCONRDoIAy+QxrD
# DATA 4xPVRHkcydTsDItzftC6HM0Bop+8lewS3VhDZePyhUe4X29uKT3GS1N9HCQTj3d3ZUPcCa6JOM7gGFzY1DJH1DC8foGxLhR3Px0I
# DATA lUbI7LHgmQ6nEMGRFlCzgV7Iyh3RXDg5sDvW/plVJ568fbJi3FjrPIkH+r//dXcP9AacbJiIS7B4wCeMqylfyQOFtLlLBWNmLw+8
# DATA yYL8zzhIsE9uBvpkVLT3IwGPysEQRIKGgXQbtPiTt0Quu89DV/mnXbvK/Xg493ow+wCtkw1r8PE9qqIJuGzAGdMnz4PJATNCB4Of
# DATA BNifoyw+RWMljMejSTTGeQPUFFgqCKl/toiErQYsiEysIg2oGaGvoKvkinGpBsqDQIlo2iDQXJHqvvt+rGOPmlOIZx8qJhgnosoI
# DATA Bx3zIK4bVhH/PIl20MtB7uLEuV0o7RKhNBc5e0kiZxfV634m2B1z+y+3y3bLnJsc6RxbNQlRHnFQa6Ny9zPKAvkckaadxw1t73u8
# DATA DhXv1V5y5Vrea2lENyl6r5Zc3WbYsSX4gklQxasZSmwOJpUkdiRskCexCVxkQSal2qcCwhOIchuav6yhS94iFflS0AJSMtgZIUVI
# DATA i1zYa6xG8XOzTWZ8mpfiAn8fka7pEUQDRWBceHsMFbjFLKiFbxRn1oGhEwWszkhFbSZRj2MmhFjn0lqY9wB9e9iIC77N45w9yGY2
# DATA qSzergpO1GnW4YW7UNcWarjyMoFHOwkHHx183Bk+2rbm1mHdOuwTosaNIPV61mHfE91Pmyk6Uzx8OkoVN6ESznt/YF58bDC3zKl+
# DATA yuS11a0r64XZQlK2PLZpbdFe3rBXazbdXwi0F5YSNj2VC//mYtqbniiGKYth1k3PFaNnxajgxpXTXCvwJivkFOY0iAZsD7LQ9Npt
# DATA TV+pmkXdC/1y2XMqWuLqnKlWOi8uguOQudbfsxGVp3XvaVC3MZWEzPSrd1AR500Fk2WuAz2/EuJYaJqzEuoMI32qkGo8tt8SzrQ/
# DATA kRknQ/BQz6SMiCT1H7NatWCoQKnRM3juTT2QYGyx3bOnCEJ4AmAgu3rqYyBxGXtk3XEgoWXeV045AXE3FmjUE7fi1YbL5o3rg8aZ
# DATA rWV7C6HjqccoaulCC5+vAf7ioGRLHJCpkOJJThvwvysRv29O/0T//vH0K8jwfeXhG8vyfQOtvz+dfglRvlV1wP95+mdW/Puduvur
# DATA 0689Fgr87ekfzv7P09+ffnH2c3r2DyrRr5WE4Ndnv8A1+u2bs889+gJFQhEChDIh8iDPQbCQdQP/7MQAnwfUnxu7h+EJYQeeRM8C
# DATA UNcqEQCM6pMh6CN6oOzSMiA08GFV9p6S1Y17rHmghueeHrT0mL2Y8WvQhTg9Ahl9iZ+E88VsqwTgPVBdeINFis0u1J+dAGAO7+tR
# DATA 4qb1/1ab5frU/xhhscJKdmvO3op65rfCZTiLQkIb+v631AUPLEOQ0I6TK5YBZPYwloRezNn/qzNa1MWcEuCuTXj1UoA01mARnPr8
# DATA NBpi0GExeBZxxna5JH4IDp2Qzy4LlAdghRXS4NafYwvDgqn/5cdUbT7Re0+0oUlIlZA4a9xgGhcdTVdkAXc3y81YZ6XjPS1xwN0L
# DATA 40QCHUK4OoSgpQEvBQxejiDgjYGCa8AEO0GCCyOCmwUEYqLF6jAw4JnpVdchCWiVWi1/bciiFhfj8MWDpXeUBINFoET/0mz1ATSG
# DATA +TU2lhrML0osZdMnluaPOfSEtTamRUxnYR+e30CxncQBjV9nZm4qcCr76KgCh5AvYwMsx8MyjJPHWbKhigcWWxyfDQQ5IEbHCngq
# DATA D0pbDcWfJXQp5bVU1doKvskiIWeWbzTVV/HeDyEgJxdk0979BWBIEi+ORt5iSs00lzPs/OLUyQg6GUEnI3iNMoI7u6GdJkkXBdQ3
# DATA Oke4zBThKmcITlXQqQo6VUGnKuhUBZ2qoFMVdKqCTlXQqQo6VUGnKuhUBZ2qoFMVdKqCTlXQqQo6VUGnKuhUBZ2qoFMVdKqCTlXQ
# DATA qQo6VUGnKvjMqAqG7XAwrF1SVbDW8cNG8BypChZXoHfSFMyL53Ublnheu2rE89r5eh30w8ZguEZ9r+Xb6nuNTH2v1d1Yt1nDTGrV
# DATA jufX2l6t1vA6ba/bLNeavldr1Ki96Krf9jqdgixfu9Xt9DrrZPlyWeZ9mKv5pRdakoe1tslvMy8wWQ1b/faa533fz56vVzPJxM5u
# DATA z9fllaq+mn5WX7s932ha+a9b9b3j+5sdS/KxUW9f9P21lt3etSz/9R3zb9uLtC0/3tjt8VbbLr4t9rhj9csjqvit7kXfn6+96g6v
# DATA v4hIpHQSLRIpY5klEtlvB4N2LS8SaR4xIpF+td5rdnMikX6v0W41M5HIfnVQHQyNSGSj3+p0GplI5LA2aHWG1y4SOcV4Xk4fLLN1
# DATA DjlCeRxewbqDb4U6NOZi/GBeqxFhDvrIy2g2g2n9mj0sqsLtZCrgLsrjeysV+06NcnZTrMxlVC96KF1EaUF9j6qSR7vWWqVlqRp6
# DATA drWo2zy9qyVfN3rWin3yuUBrQdBxyw4FtR9BylFO6YdJeADSy80qjaYeSoXiboF+xUYubW0vDqaYJhM8uGImAp/8XWqKU3AqkE4F
# DATA 0qlAOhVIpwLpVCCdCqRTgXQqkE4F0qlAOhXIl0wFclXEcRIc3QHUo1EdZ8yoyLfkqz7JgkpQkovv2YwC6FWv0tNkC29jQ+Rebf/V
# DATA T175j99UWPHw3lqeAX5mT9IPZnLYAG+kZPZNOj7S+fcvJJ030OP5+NIkmC6GAfP0y6kuOY9I3XkmR99wqCoQyYXwId3Ihz8JDqTk
# DATA 2nIKibkzOu70vTt9f87p+zVHuNxZfHcW/0nO4m/k47zWM/rCiBjzQeTsuLe4ldcMP+fTp4+5Ca5O8XagUTVZGPIBWYU69yaTfaWS
# DATA qHvolAMgGaGfTsIMa+aCYbRsN/NMkpNoKuteVcU6yatAim8S+2341816isYp26Zy0XxbiZis29dM7v3musz7VtY7uYxXK83NWTf+
# DATA 3s66vqjsaG8QHiUhTdXPKYGVlimBfc2UoLW2+ut27df8LZW/kaFT9xJYtAwQzys7p+VxWQ+R7kykN+sj7jnYh3nTfH2XoVdFOLLe
# DATA W2ad3L6BSfaFPl+aO0znMpTIkyLPaEwiS4Nv7i1FyjE3LmneAeav0KnROEIgUAFEzPdmAhsGEeZ+/Bg4hJlS4yRYiuOR5mTfn2pi
# DATA jaNFQB5nHoZMDa6ILT6jAY7gF47WK1KQNTnagcDzxTuwXvCKDlk7ZH0Osi6AJoeqHarOoerN2krPEvNVvhcEpr4M+dUPob9n2I6w
# DATA ip1xHTGfDELiJcPfJNLF4SRKZ0xB431k1FUYvDNvTojI3EnIyqwlT+/ZgFcKZ1jGT+gR2E8RUecVHFfIrsx95PrfjhT10ShOop/G
# DATA hvJGMfgHXhoMoa8TJgSKmILJtEo6izOGdKYoYtIoNYsIg3TJnncUT0KQ8vBsgnBfSXQyhIoH95K3JscaAULwYJVSbWEVQbGBY6vC
# DATA hilDDtsMQp33d0HMkx8AsXVCsfZADzIbEA0mWkwDBjZkVxXv9Wgaw4boGS2zq4HANHw4ZyDJSyqoIDWOxinCVmqEVRBITGDCL7OE
# DATA QteBibVl+ytbGGEcH+kSfogTzdJuYla5OVuEBVmwf0QZWZHRXRAKr/FSseXziJ8+EEvL/IbeFCn0rynzvw5B1c6F0IykLHrKcmEe
# DATA nwWD3Daqd55uK9QHQuclvSJcKsoseOrZhIcwKaOwggn9bC9rDw4AZuA0mBvCsMwfUV2QwVIZZcKp+JSoyrDLdYz9JWzKOEKT2Aa9
# DATA TBEb59w8pATmBA6jAdRgK96bMXdJuD/DTAYSOAUYhxj8Eis3KwpIjKzO5X01eekFqrEXFoO+WU8xmqTmijiJpVzQJPtqcpZ/nn/M
# DATA T7304lRuWlXlKZAaz7KxjBULxHIzUXtFs/9E76sZ5YlxsFTS4XmoktJIeLXv9NmFslzPIJrI+HO1b8A2xbvva9+BMs3CaT8aX+1b
# DATA eA/3W7oH6SU0ewS92vc1RcBiGJo9Q9TxGEtOqbfl33VrMb42DdoXb37llGjd1Gp3ymA3kXrhJ1IXlZ59tiiEzZ7e69AwLVb2lSuY
# DATA rmE6Pl+/dJxTUBAOYA5D5nmFt8jrPls8ys8jheiOcgtebmO5BuEZ3arUi5lsVFYmx9m0t+QdgaE5m9NgFuYFmABjq5WZh/ZpCmzz
# DATA xwprKyZN6bwwK82iCYVIgsbfQqCbs1pCL8fh+UTSsMlJMNNCDju1wZoW/SAJOaKeY8NOwzTVWoUvEXTLFK56wYMwyclb/cvpl1Cd
# DATA Ovv89E9Kg+r3LHP1xdn/wXJV/9s7+3vITJ3+dlXc6p+hVsWCVNCx+vzsH73T35396vTPp1+e/ZIS/arknf4b3fJH+v5zfPdOvzGp
# DATA QTVrs+DVz6FrRf91mlbPg5It2TCeR7CBDIwpsAOWexYXQWgrYk8wQGgCdOVqcMKcTEIaUw5a8Lg0VMI8A7kUY4yT/bWikUcjR8qR
# DATA rq0SVq9jAy36SYjBwglY2QBUBoGbVq8qtsj1aVeBEnpQeO9aySo2MXPjm2xw1yNWRV5vpjb9wkqxSTgeBEveR0j28SB0glXntduV
# DATA 61S9jm7ALTALE5wVZcZ6HMcbssC2nL70CLuDy0Stglhb8PR6P8jyj5JwEIWIRkOjgMbUMEG0K1tOUeNiNCU4tJAa9iaLVMYzgWFL
# DATA UfXuR7NwRcVqF0vdjGcKXe9pqVftUginW+VQwKVRgJapuoTzfykiTzfk+K/c7+/k9nf1+jfl9MUY86U3Tv5pdZbrUJ/KF9EbheMZ
# DATA 0AkBD0gwm8xlBU5Gy/loghVZKfqBuFoQveOEy5w/QFoa1SKrozRgQs3oHQL4wTH5yVRXRyLUZrz1AGuyyYK5FCn/k8joAm3XnlK7
# DATA IxBhCrFEHfKZLnHEnPsNzlxCHBYgYHki9gWpQIgy+v8gBy94H6DeRKGkgPglTKAAqSn6B3sqgPP0GvliHoMeqs9KXU5gyglMOYGp
# DATA 6xOYOs+P7DSX2R3q3iBqvwxovxrM7pSknJKUU5JySlJOScopSTklKack5ZSknJKUU5JySlJOScopSTklKack5ZSknJKUU5JySlJO
# DATA ScopSTklKack5ZSknJKUU5JySlLPjJJUq95o+e1LKkkNh8PmoP8cKUnlV5530pGyK8VvefV257Nyo1zrdLxas1H2qz79rXk1+qfR
# DATA 9ehrvob6YadXb67qQXXbng/Vp7pXq3Ym5ZpP/zTU14IQFFVytd9bJwRV60rCVP6IHLeWPqpb0kv1ZstqeqWDJKJEeeGqsBGEzXAl
# DATA o412zfM7VOymV6v7k3qnXGs01beVfIa93nBtPuur9lVteo1mc9Sq1t6rNXyv0amNmpovztLAajb8cF2SqxbbalBO67UfdRuTquc3
# DATA y/RPrTPx6TXULB18Lvsd+rL6Q+GlnU6r7ve3vPQiUkfSQ7TUkXQ2S+qoV23X/EFe6mjI/7OljuhrMKzmpI6GtcGwV8ukjto9qqrA
# DATA SB0Ngn6z28ykjjqNZrXWvHapI95hUmboYWsJqczmZ581eEJP/kvd3J4M2JpGMjPYJvLDnit78w7qQ7kgXMsE4WTpbVWgyEp7NSDP
# DATA Hla2zdFD4YNdxYk00vCLCXgX8NdbHtvuvDeKEFktaMcCPYHQm8tTaNw2WrWtmjZfP5uL45SEnJKQUxJySkJOScgpCTklIack5JSE
# DATA nJKQUxJySkIvvZLQUOkI8dErKnDp5M7wu3JptBzI6iHEfgjclFLzUxowouSrS3N1GdKIrC5r9aG3kS4rCA1fpRo6Yn2gjymHcvEk
# DATA L0Skfr9PyfPP6dqf35mCFAlggd7H9y3X3vdRPA/Gcr6P73ovmI8qHDfYG7568mr66lLdbOsMZSdZ3FFpd1Q6f1TaOtfkDky7A9Ob
# DATA qfyegYPUOJM6zMw8WHoBfs/Rm8+Z+UTsGS1gKMJhNyX8DNq88Tg+2X7WdxI95OPHsySOh/r8MXjGTUcl/4utKIskTJ+A25w8YrJE
# DATA UeZUJSifPm55z0sXMwyq4UD16Cg1ykeEbJSwUUIOD9YJOr1xNMciTkyTh5SZsEXIpJ8sJr1DcMNEUz6PnZpD1UMEe4/5/O7HCOHm
# DATA GEwS5nQXBu20H8f8RH8xA822nGvexqD9BjBEspR9dB67qKxoQ5CsgwUQSXKrTsNwkOrhTMqbzhOBy9SOo3g84LOuyDkVlubATAeO
# DATA VhnityPK8njJROGm2kzbCbMO06TjVLpmRecyYCI3jucoOl3qxSdjLxinMR8M3koR/jaZN3cdObZNbw0Tq/GYsLnHaJOrS98cpfoU
# DATA /QlsEcMzk/uMcb4X43jFY0b1bCTvY0NKCHr0aMwnc3E2Pq14bzBbM9uupwVqYA6UeaSK0gYDbATitMwxRMXqH8zPI3XnmuM8n5Aj
# DATA MbyC2I6K8+8ejtLgZdR1ggm/jhwdt46ihO8v5tK42FYzU6eBhSfenPfGlXGkVLhgFj8FTT2L46SG0fyBpCfxFU6RoOHYrpLInOcO
# DATA ksnleM1fFyJqVB11/gsTm6MTXjWz+YeofDTeEMFpGZ2ugdA807YUwiM0BQNRL+MjuAZOc8PMyKBmqvoehln4vGugOL/Hw77BSopN
# DATA 4uaYwF+cg9xZIm5G4WYU+RlF0aTctMJNK3aePmycflzftOI+qiKTw5Hs6CnFM88NeBMSpRJIo8sc+fL2js6TxdQPmAHLXMjUOaqX
# DATA ESStbpb1zEJ7dMv39Rdv79vnZdZ+0GQ4dzFT8eysy3OjaWW5u6uCKscbWaFkPN8hl+r2TOJVfc9BqpWs2ZVZzyukbsmaBD3p51xU
# DATA codM6gdNLs2FDNdW2udl1N+W0Y1CqDJ/hbeyetrzq4YqXS1K82RHhrP0bRpbqHd4R2YuXvJanW97xm69CUHq1Ks31D0niE/TLJ8m
# DATA 0uFRgoGSn9KSWZh+i24W38jDEX9VPGwyMzUipxGz1UZ9M9ThjeFDWTPRUwYsg2FSj7QKVGZMz2WNZZrANhWtMnlaViEw6c+mJZI7
# DATA dfog1CxoO6icvjjY26nvOOy9PZrvgPYLCbQvqrLzlIlQeQdwtkF2FYDaIjRMOhjoCLbhC5UibFahear0qc8FrSD/94o1jQpEr1et
# DATA aLRClbtWz2gH8lprH3VGYYtvIYgr42BYMgo6jLIW6UgBrIKdYqe4tKzaLX57VL/7dhJh3Qa7FDmKSJegUR89BIbh6L+c52K1wygP
# DATA d2gCiVlguG7ZRbFqCpGp8JOqgwy8hUtBnjyAoWmpFVE1qMVk1873faxZIeeE7wo5F9pds6hCueP1C9MnhGNUL8soDVIcJ8P2bGu1
# DATA iOlTeekJZxG3ZBjdfsfc8rG2aczqv5zf+1gJUgt0evoc5slRg/zCHi+ZjM2qH+VRiU9iBQKLYJszSi9bV68vDXenpRxEwK0PHR5L
# DATA O+ifTr88/cPpN2c/O/0Koj+nvz/7FYv6QD3oZ6zh8zn9BnWhX6+KB608fPqns19Bbuhnp38++/z0i9Pf0Y+/ZA2ir0seffry9Osy
# DATA PfEVkvb4nm/oHnqHSAttFBOi1PGWL+gNdKMTFHr2EfUPwV/G68Q8mii1sGVJFgRxSQZatTs1CY+gv6zpnGXhX9mrce4JkzbnVKZp
# DATA NN6qIfTGKBBWA4sy3OkIWehaDQk3rSS0rl2uT02INwSM4pm58WN1Yb2m0DDKhum3o7mJBF+xmpCIGjNekFiRpejzsusI7dJiV64m
# DATA dM8T4XUIgZfni15oWl4i+BH20E482Qle8d6LyQKmRgiRGvEYfO+g9MAaAXN4AJYFarNLgM9j2fSRIHw4YT1GCdYx+BKxRpDEFsWD
# DATA tpvkZhCzpp89Lemg7UVwokHO01/E02udoEs6+JcjdHZTzv1afPtOrv1inv36HbuY5WoNZBtdb663XIdQUFYykGhRAulqnueIuGGz
# DATA pt78p/O7MGXnQ04sJ6IbEAowEf/O+iZYAmO1FbUllN8yCaZUutSUW0prkheZocmMhrDpfCfZIOCrOQ7yox4opWFCo13m9CNZ7tcL
# DATA W0iGyeRYxMgoACWhVJWRRF6KoHLJ8vQxZH7ioUgX40VkiN79OYodccQjGnrUqx6IGsoJDRTYM4g+yBsMEtSdDog69SCnHuTUg65R
# DATA PWg3n7KjqPn5mPeGwftlsPuTQnenHeS0g5x2kNMOctpBTjvIaQc57SCnHeS0g5x2kNMOctpBTjvIaQc57SCnHeS0g5x2kNMOctpB
# DATA TjvIaQc57SCnHeS0g5x2kNMOema0g8LqsDr0L6kdVOvU+83qc6QdtLruvJN+0JEpMu8izGvNDJrhYFjdpDVz93Y/SoD/RdjHl4Io
# DATA YZ82kzQwvUGtphSGcre3qo1zbrd0fihtj+7x6LdyrUt/q/Rvt/l9uj6udat0reX5tQZda5Xb3bLf8EeN7ns+BIvanVG7ManVm+VG
# DATA c9Ral5OGvynjSsDo1lHOgBp+DZmhN0zKNa96LBI9W6oxHPa6rfUSSdUV86Q8N/3qqNWovodSN7rN40Z10qg2yo0qfSpKEHWDdq+1
# DATA Lmn/4mpAYvNaDUi6j6UGRMXot+t5NaBau95pdG01IL/a6DQHOTUgv9Ost4JMDag3HDQGA6MG1Ky3e50wUwMaDvvDTv+61YAUKFkf
# DATA +NBlLWAt5Ymwca28HYV4dDPcTnZvUfjHTJTWTYp0GA1z3VKj0mD9H5/1f1bXo1r5TGlwYw3Tgl24IFTjQVI+wtQYehbVQXhUstbe
# DATA 7c+e3509LH2rXm22Wz0O++2XNqfUvWBSOsvpLOxfVJVIY15ED1cglbUit3lxXC2FS0y4nNIPk/BgECQPNmsPZTVcsrO+GXMUYK/Y
# DATA EGMnpyTklISckpBTEnJKQk5JyCkJOSUhpyTklISckpBTEnpplYSU0s9H1rGu7Dx3/hxXUYZHdIPklDfVkVYXwo4AdCOo8/QnFRbz
# DATA eSOeMAH6yiFvPt6GpSRhqwpwUCWequNrmpA2f1BM+qhM5PRJC3fG2Z1xzh21cUed3VHnSx513kg+eD1HoN+OmOuCz9JyCLJ4elYf
# DATA hX7W6DZugo9bOReYDtmrogxHKff6k/Moms2zZsDKrhiS5s5abu6mTdJcq1XzNM3NLVTX7PxA6aJGL75wW7CsYVGWezKCa/3Q7ZgH
# DATA U5tCusXLPR/S2KfkhdhObt+KFUngmidaXF3kW7xb3jwJHzBX5LmPNflFNgyYANAwfXL+2VtSmh2Iqt/S9gmT9WCyzy9L9XthkC5A
# DATA Go2Dtf0gyQiq78+Fko9Gkjieyw1yrBm0PsERyJ4Rjzohn1XxfsjObRwek9FgAMSgOlFpczdW4jRxYoiHkpjgZMX7kBcABBrJA8y3
# DATA qIj9yJ0s0dDUENE8R18NMa3csX05R+olC5zxxpHrAAfsweFo/Dn4Awmxkc1y46c0O1uks1D4D5kxO5guhnDECeZSkiB0kQbRcIgr
# DATA ix7zqUfw05QYy+6sw3qKhICKMN+Z4PpFOefr6K0dfLXgq8OrLwVevSi39VOm7OF17WwBdju39T3yRgwaGUAyjk0zKgrWUUi3cFzf
# DATA NNnPc8F3cR201qt2feXU1ms5nS5Lb50t+ms4JohCYZ8QyqJscxmpNcOfJUEaEdTkpSB6XcV7XXiDaJYkZDVhMAVE+RgkQkL3ksK5
# DATA scyoKDiyuQFGEeqKNPEzYbiYMA+Bugf0Bq0YcjHD+YEmYjGsTiYc/nIxnuRqxoEhB4YKY6qL5rloXn7s3IiinjKhIesBQ7g4Ho+F
# DATA Z78o2K36SZBmFH4V723R6WaUtI6eL8flN0vifjiAGrdQ0cXJZ4tQYjlPos99LzKizkaNd04eVGsCTqK5SE2LJ/WYy4VzsOBOfhQs
# DATA jshrfkhuWKsFljgBgSWy3KPkHTBgBMMhgmIcKslCnsZPvzOFv5+Lfu1CqUWEk144AAnaIOwl5JFFFZldKJMAYofSVilr8f4ZPaPI
# DATA AQdkCoiDMqegggapRhdgjkO8JpFgqSKfJgwwGIe9IKl47wI/IZtkpFS5gRICGwQYYCCJ0BsL8dqIifHWERnyx9RiLZSQbArV68+o
# DATA 4aMheN4mIdb+ov5WMfIRs1qz8UzniOBwFNkU+WOIcsTDoXdELksXUfZJeuMFVWo/AGMj2zHk1YOTYCmBKZ1P1YapDutw9bEfoGRU
# DATA zqleUmHgRnyJWbgPFa0hqDATPlmgDNeYc05YYw77Yb0Rr0cZCDdGnVWp2dOIbwFNOOuDZ0TVIJwyPYtgTEyFj6BMwvRP0Zh+Luk4
# DATA FBcgE9vpB0myZObGe1RnAcftVEKiMC/icVrH5zhgSr6skt4PIy6VxIkV+yVCckdxPLDC7fLWmDoaecOh9LV8E15O7Bt9ecmsjzTG
# DATA vHZhsW/k7arFvgWXR9LBFX9hNIVwfDi4BtHv16F5r+hC1daRa9D4/rjAQnotb2Jx73fRNWSMIb8m23JSUcy52rfxKaCPjUoiVohm
# DATA QZR4DxAtDlZLd52K4i/GVMcSl4mDZHCE2LotL/P/KhmZb1jUBeowX3qnX53+69nnZ79a1ZP5F7rv96e/FckXvouVX6AK883pH+nj
# DATA F6wl81XJM/oyX53+4fQLyNV8hZ/K+qmvPPr6hU6KbqMX/vzsF0pchvJx9vcea8z8Fto0UKFxojLPgUzjVGt2rcTiZmEMCWjluedC
# DATA MP2Gnq9J3OOIt23DySnRMObuZXrhTLnLOD7KnnaFi+lgq8rMPb4le7PTmMnN5szIcNMqM6vtcn0aM1xAc9f3QCROdT0eFu8bgPvZ
# DATA CHphv+88CZZXKS1DfSAljJ0IgTnNNIDGeCaGhnDiMtub6spVZcwgNIgIxvOJPYE6BF/xFEjuo4ce24X3IW8PkLDtEfZHrttULtqH
# DATA 4GjXTN9os2k4Z05z7P0gH56uaMhss7zNOGWlDz0t/Zht2XfqMc6lP5FL13Iyl/LkL0dM9ua8+DU48Z18+I4u/Lo9uNhisdjZtsmn
# DATA 2GOuQ1KmWNBMWcZwTmQ5p9oMAyUxg/Ab0w0g0jWlJk1ltRbFMPoZ4lYhPXEcJSwXg8bSsjJU8iDFRRwZN4rCWA0Vx3oBEZkl0BbH
# DATA diXFI9lmhmkCfeyNJeJ2lIR8HkCqXW91U7F18v6gQuDv5+qRHML/c5UkFmbIy4yEiROLcWIxTizmGsVizvEZu0nCn4tsbxSeX0qn
# DATA +onAudOHcfowTh/G6cM4fRinD+P0YZw+jNOHcfowTh/G6cM4fRinD+P0YZw+jNOHcfowTh/G6cM4fRinD+P0YZw+jNOHcfowTh/G
# DATA 6cM8M/owrXaj16heUh9mOBz6g+FzpA9TXHPeSR3GrpZ61as126N6u37sdxvfp+/5Gum12+3GYLU6m75X61SpQtvHfqP1ffqef45s
# DATA s9NTuizcltJW0nBL0WHxc7wSjW6+jRuNQkZ6YbddTND365dNcFDt+u3WSoId/2pzWG/UrjaHDTGdq8uh3SjUlldQh1ajXDDBDa1s
# DATA NcqV5NBulCvJod0oV5JDu1HqkvjV9ZQLJnh+T7mSHNqNciU5tBvlSnKYa5Rm42p7ygUTPL+nXEkOc41yFTnMNcpV5LDpW325m2/l
# DATA Wr2QorqQqNovOv9WWC9IcbW6jaCxVixtnehYs1m3RMck/cRIglkgRae6op/mN58sgWanayXQ7F48gVwRuq0nLMJuCVxEz0wwmtYz
# DATA E7hn6ZkFjVajHub1zIb8P1vPjL52w2FOzyzsDILeINMza/darWbL6JkNWv1a0Mn0zDr9RuBfu56ZinqoDQ1mJiTBeMKSHKCwohd6
# DATA kdrMzzq8Urlm0T+fclHH7HshgdgoKElOCntR1iRnByJ5kSefulr3PT8bZvqyfpecvp0mx0fhbktFzV0Wp61Ui6vOdsxE20g+7OzL
# DATA RH5l9bBWtxaJ1b01Px+F0ebKeyxHwSA+4YUYrLhVPW1zVt12OWDBs2Izm9uwn05PYlVtVzdroNl1ek5Ew6qtgk3yZNl3QmhOCM0J
# DATA oTkhNCeE5oTQnBCaE0JzQmhOCM0JoTkhtJdbCO2Rsu6IGu6OkjLDZyp0iYukLuLoHipCbhfWzTs0sJHN7MG0ojvVw+g2P3EYvfrq
# DATA /iNc5NsOo+HeSTQldEU4bDmbx68BxH8IUYzJjzid/Ue6B83usNAaC4HsNfxuo9tq+93WLc7S/nf5j8pC7w4w4A9p9l73ZeCt7R8O
# DATA 4kfyjuIr9nr7h4+ZNnOv9+Pqp3fv0Lv2D4XyDRe+zUm/Wjt8HBJYV1xwVl5E/40T3FP52Ke7FfvobEFeTw17jyV7MI476uefxNF0
# DATA j0crqkHow6EzvKp+lAXavb2g1KPmCF7tlQg9ZkhelXYc3dmIZscRGmYc2QZ5R7oHtRu9ScpGM0e8ljG+zAhwgBz9foatBNPB3jja
# DATA P5Q6yv/Oq9I0cVdD8d1adT9/A1ywys8buLcip6fJ2B5ryTpz9NMxqzhmlVVmFXMY2LGrOHaVC7KrbCTFvgbWlQ9Bx6UZQMYx830w
# DATA Z5chXnm6RF43oU7HUICuSiTIi4dcmHNk6dRD2YikvufYZFcU6WqWIF3LlqOrbRGjY/gC08cHzD/QFAUxOnVPJkanH1rRiGtJUg8F
# DATA Im3WkmOf9Bai6+fdWRM2YEKg593IDLsfnYRjGkTPudevqnunBIEL9+4uXcfmjV7OLfrcqtb9ldZoEH+UEnoIB4Zqz9DrEMgytDgC
# DATA 34tUO6wktxttD5PYeGm8SKDlOxQ5FfBvC2oEh0OmTydRCwKJU0XjQ0VceurQvSGLoXeusMWM6ndt/h8qU50aZqwbhRGZXZvWRl3V
# DATA AuOd1OZeBMaQzJc40OlA5yrozNCFQ50Odabn4smnxvV3n6WGOJMc4obkKMzfgE4jSDaJ+klsUeAtGKEq/ruAete0D3WLVe474xSz
# DATA HqWcoRYpYSq5fjyZhEk/0j6QkWsSYqUFGxd25v7jks3u3pdoVW+JmFmIXSZwo0ZASbR/yZliL8Ua/i113m0VoqrwLCyRPylwqjCH
# DATA /jEDQOYKH3yGdFrI6aj8yXKDEA7qzK/FnibmC50g9TmPPK07zEBpP7UC7BA0RV+A1pTcF23DgRqcv8kAbtNd/RiKG9RdjvnmN7Kv
# DATA m59hI8LdH+DDFnQpjlkjPAmh2pAETmILvMu1MPZ8SIdWRzszSQcalIx2B0esZXVH1aVdFwU5IN4NY/q5BIPZmpIF3+7/5+f/V8uU
# DATA ophtVbMKiimqSjKQZL4UMEb4jj0TNHk0kmQnRNO+MnDXgOeL3r3BANR49LRoAfXR2cj6eaLI+snQXsGDDP/EO7IiilZMBjalt1S8
# DATA 14Nppgo4HcikVH56G4oweEm9Sk7WqATpYyeXqteC9Vyiehubqzdni1LLwMuC4akg82Cs6/ke68mQk5iVpNb0xJprLcAmgHk0CW1R
# DATA ttl4wbNnml8uBNGzApKK6Hv3ognqakhoLR1BrIqhNy7VfHydxSlD9Ir3FsQX8ZpBlPYXKRqIU5JFyauoZdPfLlq/m+tW9Vxdqxjx
# DATA aeid44Ou0zextyfw6v/xmzq0kgZUJ1g8mELP/ATyQWRbC6o7aguZ4qdejRq0i6CFrL/0Q5qDVLwPaMimqfc9MWwxXyhAsU4Sn1f0
# DATA EN449F6378AZQgmX8ExabfKqeN+nryEbMrX/lRnypat4+wiRq+aPydHSJIOSSHQdGzg7pI5fFj6nTAsM3IFkXzCmmdShrPikMhbI
# DATA 3TBSxGkCJT2OCaE8+D64S3EyMGXe0sAkEky1KFVJXka/YQlF8saVfhQJ5Sn0yI6jmHqIejiQkefZGDxaFxo8/noR8cqndt66EaSC
# DATA yX7Jx8Gw2QAZA2lgJNMhVLuXjqMZ1Sd3Dh5bIHTG05se85vqiCAYVOHVhYmVhybvKJxL03EVYiExjSchLhwtQh448HQ0lYkKjUvz
# DATA Kxk+rt/5vcF+CZpIkTFtMyxKWGN+EsuALFWL0TgVCU0hSg6jhLzbCVLRdsw0tpFh+KXpOrp+ono+YUFmdcY7aWjCaUUarY/V5I7S
# DATA xhOTGAu5PHfASMGyEzK8ALMWKzcPV2TZ2IYr5opU1l3qYGqBVxMJi/8WqGjBV+puI+540iiV87SeXoSQSzbbciEXF3JZo6Dgoiwv
# DATA fpRlYwDlmVJUyB0VWPWUY1trwRtHcxxxZiYUlsSEiqXyJhyCyR7k8yRcsU9bguFZ5io/Tz/JOvghq5J89OXubRpIi/1NH33PHa/r
# DATA yFk+61y+XAjGMhwW5SRWjqRL/+3HsA5523La11lRLI9Z3M0ms+f2WCPMYT3HX7g8aiVm5N+9z5jcmAhEkIPp0qxafT8+gRzyUtnO
# DATA ax5fWCA6RajqNe8Nuj+kwRRgCCAkQ8KvYRIWTdjgpumJzB7m2Gjn8dIx8+9HStFVa1NBjDYgbAZ9XHCXEfDqxQ/DFb2ovLW8HbFg
# DATA JgcgqToW/TkVUpr9ZVhysnUuY9bjtlUu/5llKf8XJCfPfu1BkfL0d6dfn36xqnBZuPPPmeAl7i95Zz+ja1/Rf785/do7++XZz0+/
# DATA xBO49yvc/geRwKTbvzn93dl/g3ilRx8+p9v+KLc6HcvnALJ5Kcf9E3UA0Yz1KDRPznkkqHiyW95LFzJhlQ35rFsrD3IHhs9gZ8IR
# DATA galMo4aYsHKHQ5wMSwsj3jy/RcXydaEBE6kMJ2GZh3DS6W9awLLQJNenXgkccGwN98rwWAVdfio+oUzQPPGhMkmY4BQRsSsVtOTd
# DATA EqMg5XgNpH9UoFwhGCdquWsLXrm85T3g0iPBKkY7usTD5gABNi0QZMYsAdpvRsNh1MeGfGxblh03odYA17dOQ0qDfk4k3L+iaLmT
# DATA DW6GJfne9bR0LXcqhBO4dL7+CXy9lre8uIt/SSI0N+Ter9q77+TcL+zbb8y1i1nmqiGTuXxq/eY6RC5zZcSUPMgXDNtKpQBIdjKb
# DATA iyucJRh6oFM3CnoRL/zNU91q9MTRERZYHpAZpDKPJztWy9yYbotnNh54HJFBYvlLFP5SMP4lu0pcohqNJiCmDZT/MQ31OMOGNRAl
# DATA 7ahzz9teV2QllSWVc2BBFoQ4l0yRglRQh6gArHym5VmYlBnVUQssJjzKHlowATciy2UCbBthg9PAdBqYTgPzWjQwd3YwO81kLoCH
# DATA bw7aXwbZXxGwd+KYThzTiWM6cUwnjunEMZ04phPHdOKYThzTiWM6cUwnjunEMZ04phPHdOKYThzTiWM6cUwnjunEMZ04phPHdOKY
# DATA ThzTiWM6ccxnRhzTb9VD1ty6pDhmN+w+R+KYuZXnnZQxLam3WjNTWaznVcXahQqvy+9S43nJskanVW2vqXDIbrb8UaMxKTcaXq0z
# DATA EqkzS3isqEaWCY/VV0TfqlZeC5JqK3mttjbltddrdZrBSl59n/LaaV1VXrtWXtudrXlVYnZr89rodfjXfF7rtarnk/1eTV7rnSux
# DATA gXa/0wpqK3ltVK/SBhrtK7GBQTsYtFbttdG9Shtotq7EBtqtTq/dW8lrs/PkNmAlR6k1Wu1Rq149rrW+3ynI49KA2m9eTsSOxlIt
# DATA YifDsiVi12jRsNHZQcRuMGzmRewaYWNQzUTsmu1Ws900Inb9Tj/s9TMRu3q32Wn71y5ihz1UZVnd0N61YenXWWp1Hcac2f0X06Ur
# DATA Bl3r2VJrS4KunDKfU9ktltraFkvVc8Is0dVVGRVr1tMMTBTUlKvbXFGHQ0wNC07ynzr/bnThoinZlNcRZTgxhkZenU5ZzTqVvcsp
# DATA xsmKgVrEXdsEJrRXjBdsFJuzWmALNl21GKcv5/TlnL6c05dz+nJOX87pyzl9Oacv5/TlnL6c05dz+nJGX47ZG5WUHMc8qdDfla98
# DATA eI++3tK/itAcg81PXnlLHf8bmJOQOKzHSmasydYPo/Eep87KasKfmVY+of9N781xmySrflACbOobi8PodAc04fb4BM+axG8VU+Fk
# DATA rEdT9ghG7szxILqD9psP2rsD9i/wAfuLsh8+Mwfvs8DWdjZEJnnj06xT8lCELECwPKLv27gQn+45/efsxOp57DtZoPI6uBELLARX
# DATA TIxY5HE4hxXxnhLoYTIEqlXqQyknZqiFPlggGsM7GLyjBUTBeiFrgwUW6zd4D2iyDj/tvU1XY5Dca/ZDoYliiQbFrkB2G2sCZzlR
# DATA zqauyBtQ/XymHOfQe2IQeBo2Fz6cybRCsUwXWQ+3MikVuhyi17b4BbNu34/J043UaXXZ/KrJt98PQLdoaPqT8CRIcKBeEYqeBGM5
# DATA mh8oA/XGKAjrJHAAPQoSIaaQzOfPQ88DJkn9wWKOIplD0EWO8tU86lo2qg1TaQlWseEBApswPHwZhIGhUg9SZmlQxFoBy9PwafVo
# DATA viV770D15gKZwyhiMmYRaWhDAgFmSo0fJErAIB6nSo/RqOlwMskD7wSjEOcXp+23ZPIDec2aSnyJTqzbqTiM7DByESMXrMrRUjla
# DATA qsug441o/Nroqr4XcR9gkBAooifNYEM19sDirrphTsSbEAeW4A6L4AA9JiFqDiyV2+WB9WNmdDIXMoXbRvU8ieB6VYDsDirBEnWC
# DATA ZK8JMPElDgnh5edkWD9vMmwuZBlurs+w5FFluVbMcnVznjk0ZpsuTGuPX3xLIlP751ZzXoVZf8/y7K/Nc/OyWdYBM7rhvfUxt3Ny
# DATA nCVgMm1dsup6bbatXCvz0Zlu5vK8URD59UU0HlgeDaPF86uL/J64YfHuwYyP3vACtp5LGeFkHr34lIhih5Lij+ihEHpc97xheMIh
# DATA bQ4cz01EFTxYa4jkjxImqjP+fxoea80rQwH2QzWu66EQgmsBZNGxf5YBecX7G0IKA5730MhoDbME+wfYGSSsa1ojU0LZMpByZ6ES
# DATA yZsZemBKR9MM0YGL5pumbC8wCLe9qwPhDoSvBKpX0JbD4Q6Hb4PVzw5trHJ2uhtwDAx9wWaBh9wO+SrTC48zV6coSksZiym7GkNw
# DATA Cr5O7K2C10HiM6HshHtVQUT0uaEIoqSLSGRm5DDIJs7VS6snZy/ljg0K/B6MQs8iyDsPnH7yLvrJU46h4gmJpm6+U8LJMoXApy3K
# DATA yTqsaAX/oGL77CsoZ7VxQRnJjzZLSOp6FRHJe7nIPULaZDIQpU1CNFNBMDUJj6jGTHyW47AiiUX/GWLurNhnySJTvpFum84jmjDL
# DATA CgTPlSveG0GSLEHKGk/z4fEkYM1GRq3zZKmixEzKij2QiWQMMfN4quPkavJgd9Js9Ud3kWx1yeyBFC+/pfimfjWLIl3gzb7cMQNo
# DATA nJqZyBNphWamfMFmfmtzM+tOoZrZBP2zJRnZa8Ejhm7odzHEAuQEosmaEGLXqxypJVkvXADCFM1LL5J4Oo5PxkuhhE6Y2RiDK3yR
# DATA WeqhNucNfBggR2ZUfKIm3F60G2vE3ChzwXb8cIuYcTZe6R4r0iOKIjkJocVKLmc6UGTg3JJaCSzrp4MooFnghAHqMJwvyZ8uUMeR
# DATA Cl4FuicruTEzmedFF/KumT5aapZwyPk+xIyUY24cAcMCYSSCa0/cN7cV9Mba9dJj8P2dx2Ay2DndIuq6oTdl7e30wXJl/NXaNtKs
# DATA QDVCNM0gYxROonTG3NfeuzxiBhwlGAfJEWilwcw4TbVO/UmcyPgqfUUG12EAiWSEBa6kX64v1bM/rH5/52FV+S7CV6DXR1ED5agG
# DATA gVawNl1S1r0xXMYaLAoORbSFT8eBHAdNqfSto6MpQj0yEdUIE4EVpgYH6ExmCfPV06grzcz5uIq+t0PBnouh9c0LDa2a1h3AZJAE
# DATA J+ggvDthHA2thWoVXNN3KPQQBtgWSpUD2nvBOzaewYyGG0tDnv5iXvE45GfWstX2gH4SzFDnfCRU76fQEbIna9etJbxUi96sgPcT
# DATA RWhf/JhiJoHZD8nbR/00L4H55dnnp1+c/vH0q7Nf0uefQc8SspV/pD8/g47l2ef64jpZzG9O/0D///L067N/YLnLs79jUcw/iiQm
# DATA J/07uvJL1s/8mpUzvbNfnP09BDTPfsHqmJT26R/O/pGS+AX9/TW9k1LATT+jH35PP9M9/0ov+er0T2e/cjKZz0WgFNvSMFypYVFZ
# DATA HiedHkgsil1Yj6YHJf5+hM3uiKL2IVmnhFqOA45cBWaKYGKugYcoXH9U8d56OBsDvtBgisZCrhWgydiBt+pnvjEm/yU9EflzCpp2
# DATA DFWPGTetoLnSKNenoclGae7C1kJeU1cRwBXFTTLtKDa33+evHki7FmOQhF2lgGaUSlYQPZSdjSHO/AbQD1qGc6eeuUvbXYNyJq+S
# DATA 8mp5NMFUF6kZA1DD0zzkI2p92DEf6/feC4N0oZZvqcYWEIVidQW0HI2VJvacss6QN4/GoQpZJxwvJ4A0WIxX5TR3M8nNSKfY156W
# DATA ouZu5XCSmg4XXAcu0Fqbl4EDL8Vy6o1BgatHAjsBgQvhgJuDAWKXhVqw5TaftT51HTqcheJzoRGmZu1Ck5mi+KZmKM4q5xhBjLHS
# DATA 47QP0nBt8dKzYf7LBPj021AZEsvR8pXpg3DeR9x7VznOzONbiIEyl2bufyI4YYB9eWCNAkMN5deTFPlkTQ4P8MI35S0elFUcH/08
# DATA TXkfmcd7uASL6KAieSUUV+JRSq2TN0pw2Cowy2hOetNJbzrpzWuR3tzJ1+w0BboIaL7JKcBlZgBXNQFw0ptOetNJbzrpTSe96aQ3
# DATA nfSmk9500ptOetNJbzrpTSe96aQ3nfSmk9500ptOetNJbzrpTSe96aQ3nfSmk9500ptOetNJbzrpzWdGerPebAxa/mWlN1vD9rDz
# DATA HElvFhafdxLfpNQjcoteX2jGulyX/aWoG3azivUbwkPFv/itvH5hdzAMO6u1DE1Avz6q+c3Pyh2vWfP8mlerdvlPvVnuNDzCx+Vu
# DATA vdwst7vlmt/y/G657Xu1Nn2p5xuj1ek0u6G8I59nv+Fneab3ZXlu+VmWRVnUMoxmvRWuSlm2u16t2R51OuNyrUrZa3/Wpcy26mWf
# DATA fmh1yrVap9wuN5vlWqNbsJZa2A9rBc3DXisYBv46zcPGuqI0JPd9leO2JcLYsIqSt/FBp9/vrVFkrHW8ut/5rNMqN6gk9a5XpTJ1
# DATA vJpf/axMbVFvUAlrXkFaMQjbjdbavDU77SxvlLBVzV3LMqp5tchao99oXUKpkbueVmqUXmwpNVJe+t1dlBpzV6DU6IedcGApNQat
# DATA QXuQKTW2B/4gsJQaa81+p37tSo3Y217eBmnI4VoxLsHG5iGNZGxRQpRyWCvMiBudb3v4l6CGx3AjS0L7W2uJUX5lOLlj1N+38rd2
# DATA LsEpglDYjvlXcTfPQTQ0PbQAeC4Uqtr9YsKKEv7KRCELddKkOqF/6/JvbrWq0TSyke3mt9cqPApYpDLLnC9bLrUWsNZLOG6UajzX
# DATA GDSeXG8FUim+3Xw7p1NoGp7FFiZDTgfS6UA6HUinA+l0IJ0OpNOBdDqQTgfS6UA6HUinA+l0IIcBOvedWln0FGXTMcQfCc1oycf7
# DATA +rz7SajimSz3uKfkInEBT0hSMNW3sdFvr8aSjP2JaD/mElFzVSsVuXJ+MkIiC/JkdZxejtp7syjsh/o0Is7IIX7YQ3vkdSCzkzfu
# DATA dLg7Hb7z6fDiES13UNwdFN/Ou/3MHCC/Hz2ULlQi/zRdYsk/kkOWtvCNOfJokaaiy4zlUCeefbB66hlHQXnkVWenh0hFTmamwTi8
# DATA IH22YbWU0CN3cbo5niA0ap/zdszZuzBn844SNkV82Hwfxkvc9iP6u4Uzm5ziXOQPP5CPzwNftqmDC5JEvr6ZJFLVphBEvo5TnEMc
# DATA 64ZTyvggsVnGI+ROpoLz4DidD11WmvIsQeA5joZygjmeswpEyq4JISgk4w1DsqMxABFNWGI5eMwl0YooT8KdedkqeWPHKnlLc4KS
# DATA T9YV8nowBq8Ac/Vydqkz8QVz5lqWcJhW1BsiukxPo6Z4gYTnddCcI9eMP9QFCf1FcjIfiU2vomJ0P7hgvfxoc71Ij1KWshgwMsls
# DATA ZBokNCf1pjSn9TDOsDAoqFuxIAGagUz8B4iGTSqcikIZCAlS1hGhzzOM98dLDW6eoo381x1t5IN4wRwWP1kcZfWh2aZnmn06ngyx
# DATA aQQyDTQIzDC9QodgNSMlYzQgqEHOrE8VNx7FC5x4q3gfYULA3ArMlCC47mgc/NQQdTwh+2w2FF6wfj7Ywj2rB1WpIZpfezN9SWro
# DATA gyQ+hg1QmWl2cxQa6VjeJEdGEyz6YOG4N/UWUxRXjzAgCGZBVMgyjcG8D6poXlx+iv3mwx37DRu1Ym6xJGuZkWESL8A+vgBTxVjA
# DATA Q8JnZBHvhyrWYKBHFjAtRzKUMiyziXgDMRcar4v1cbNUti8LQ0MGs90k3E3Cd56Euxn3Cz7j3jiZfqYp23gfi9nRIqqsvKvl7m3q
# DATA 0MUW1vsvUVyzra4jWymtzaFyIRjztyL92cq+SDGYfoydQ/Ky5bSvc6JOGt/9wcq2Sj3JX2WXsx7jL1yanH8f55S9ID7BWi/MODYg
# DATA 86QJvI4vZA/x0Wl2N88ob93zROe0I7GtZ7ZUifnmgIPZQLUFqP3nb/5Jwwh+5cgXKjtBkN48HI956qKEJoTR63vAn6l3JCgrmLNa
# DATA xAAsbDRjGS0mPd1cgZeMlvPRRKFZBqw8NziK5GdBfkxGhmkzSM0szi+P9zyCpEtRI5eotpIwI5wzbIB6BVpkhjLpipMgWeHUzTco
# DATA ixoZ4MiKVS8hrZaVjENtDrXtjNpW7M2tnbi1k0sgto3g8DrJd1mgaah49JnMHXXNC/E5Dt6nTwi/DQjgnJ9nr7WsLJ0IVmRsOchd
# DATA y61pyFI/XX6bxl8++81XvL3+5Dyhe/2oGc7MBbPCIAdEipLxtbzQvS0ZX63UNq+/qA0Fdmbl0i65NQ+b7GZXTH67V5ldtfGCfn9P
# DATA 8//O43nOJPa+fV62TSIm29mVc6q5auW7vjXbCr6aBTPZlcqrXGLyIW/xMF0htSSiYGF3b8uZYJVntT3ZDqpll2T8iUSqaka+W4HY
# DATA W5LEE4o/CbZiKa1sCLBZqX+Ymv0l6HwG3L4nwVTD1MySwyejaBxm40QEtto59uokTHlrVjqoN4cZeTPTA6sVTkBc2bgiW98I6hZM
# DATA QO+08gZKqs+MBpo7GEOqNfZQqRYTuh/bg7N0mE+6H0zBHTyjAkQ4pxgkM17o5cgxpMgRrjwZhQLgs4ELJQPRNI9rvLBFoKPiKTE7
# DATA lNAQTaeLGQ09ij84Ty59i+v9ZUHPlggXz9F5DmHrcP2GNbi+PPu56F1BOeub039V0lwQ54IW1xerClz/Qrd9BYEukdY6/TcrHfrE
# DATA Alt/oHu0yNafzn51+r+NStfpF3TjV/yu3539N1bowkkH7/S3p1+e/hsZTTB2glvPBf5ncG9t3YBUYBJD3nWCcYLtzeAYVmpNQU9O
# DATA QxKz99HIOBXW7xPmDZelC027XVK6oUfo7KOgh3FKZuvChs02A7LzXogZwjaxrY/pLpMhJ7WVg/7ZyHDTaluFVrk+rS1R+zb6T7wl
# DATA 23qrdedPUmpufWPewK5SYisQYSstrqAWCKUwTl7rnOa6cmmtDwICnfiZct2slqrVKnsNqgAaoireB+RADOphBQuedI2CGdaC9c7/
# DATA edA7RCZFjjo1IhRorvAhOQKcLShqaJ1rbpthSr7zPC3xrHML4HSznHu/aveuNbMu7tVfjmDeDXr0q3boO/nznd35jXhzscZc0e0Y
# DATA 3bPUh65DIytXcJb4SZVmu11MmnQHqVo0G2DRrAdkHmAncYkKGkHShzpNREUYR9CSmg70a4dBNEa8sh9Aq4i1hfLFgrcNTEVPyMHp
# DATA BeZoms5QJIRIqYfsqpaVpcycAam8j/LPKk28FX1ENofwCl3kM+V82pzjG1Os8PEcdsEKUbNAArDxgCWzBBak5qw4lej+ksDbQ0TK
# DATA okGgTrKHAgzDFPsQo3SEdcwAUY2+6K6gXNEQGxD7o3ASeLzznVW4ZuyLnJSWk9JyUlrXKKV1rg/aaaqzI3y+uVnAZSYBVzAHcNJZ
# DATA TjrLSWc56SwnneWks5x0lpPOctJZTjrLSWc56SwnneWks5x0lpPOctJZTjrLSWc56SwnneWks5x0lpPOctJZTjrLSWc56axnRjrL
# DATA bzSqzUtLZzWG7WH7OZLOyq067yScxRXLeelyxYk0U7WWo6No1Tr5Cq93u5trvFrvNlaFnLo+S1KppCxxqXa10+321olL1SWRfpQw
# DATA BZV6WcvSlqpzPvnAXCevJjXo1tutdc83mzs93+11W711z3cauzzfCXvtoFashInfqHu+3yqTYTe7bN7+pF5rlmt+zeNrZblWrtXq
# DATA 5VqjXW63vVqnZifNG0YL8lydQWfQXVeDLBdWsPx212vUa2TweLVXHXWrheRM3a0k172EBBZ3IS2BJb3RksCqt1q9tn8ZCaxq2A0D
# DATA SwLLp4TamQSWP6gOGpkElt9p1Vrd65fAoplQmX7fadLu++Qr83GrnKcRj6dT9PiAnNF90hhOgU9dYJ1AokMr6xLxFuNHhZCJ5QNW
# DATA 7g4KsN9A8Y6C4tkD2msX54Hr5nw6StjhKKGsDiJOuGaxrZUvRH4hQOaInj3xUUAue8K4wTUrdkUZrrURH22o+QjDJtEuEzxW2UHc
# DATA 2Jp+8fdz6in/ohaKw3HF3NaTzc8bP33OazZM4TbLehkD30mOa5vxbp7WF4x5nU0uxudOLjkLTufL6Xw5nS+n8+V0vpzOl9P5cjpf
# DATA TufL6Xw5nS+n8/WS6XzBFtQJ+XBwaKt+zbFkyhWB0t0RW48XST+EgbBVHUZDBpmqY95tVgF45iOIFbyVJDHy+KZCXuheBHlojE6O
# DATA ZEw2r71TANPWnIAhbAmTi5Kof2FbI7fDvmiOmUToOw0Vn7zCuEbgufd2dvSfcPQyXTMW7B8+Zoz+KMsNtloOoylVh1I1YxpRxftw
# DATA bCX/BgYf6q4IqZZwjnESyBkqbnW8tYc9yjS/5BdZ+VOEujTU4CTU+7HBp94Jziwq9Em/cQbJrLn2cWqnrH+kX17bhju4Dal9snLd
# DATA yUq2/yiXGSGjMnnQJI3qTTgNiHwI6j98bMD8J6+YxCvIG73VXHiVxiqosNE16u3ZMchbcqOuDT57VCyvKq4xtq39hcu5rvF2S4Ym
# DATA c3g9JcR4WepsTzB0f56Macr3t38rX7EZkL7uf+c78p0epTr95JW3WOLhlf1HG5C3At00FKbz+4zY96RRHcW9Y1O4FJuCY1F4sVkU
# DATA Lspu/1TZFUwAVkokZH0Wk/s8gLndfV/TcHNJ+SDrAtSW0eaCvKnP7mfMA5JLPLTtwfvcb3mbFxaFNj6Vqw4BC1bfy566hZxqHkI+
# DATA GruR4N4oMSkqBOrV28ntnzmyiefgcDX/94qVE/KkGFetm1DkGlmrmnBRlqyPk0hBt2jKWo2E3QBmDEuW4QFh5rIUCPgERGaThXA4
# DATA LDlOXTIE+mKMynjYUOAlU2G0tzg9wHEQMKKPh3MWV0pCDqOzApcS3GKg7/HCIPONT8OHHONVzBrn6hi9GOfkTQoO3DlwtxO4KzDl
# DATA OM4sx5l1AVS3ETpeF5fWO0LYRIat5vIqiMBmnin73DRj402Q3KvIgq5cXfTbeieGZhzXt4E1XSJluMzBshzBOlXkeMwRbRZAwFox
# DATA e7fvIMR0iDFNPh2oCwpRy7eS/OGwuLrtx7WSX6p/Sk5R52gDpbwKqtG73uFPbLJ5CWJzixlbs4dWFIB9lmw4iT3eSrJFeLghwBu6
# DATA h4U7V4SCN5LJmxhWZjrPL488pjxCL6Uw0jqKs4UhOJtJrykpCrP/GhwH92WIVWxmUFjRYVB0E1UPzPd2Ms1zoQlrVgCRFjskp/ix
# DATA yGGC9EwkksZLFQg13R0MV0LARU+f4HQXu07mnLLCfxXPNBc8ImHkRX++UCpM42iCi7zRCIRVIIljtQtwd6U6KwVDyKYiNkzOphbS
# DATA WvnQKeaWeoXfhA7VnM9Yzvm08y8GQs3cjIOoDqLuBFFtLOIAqgOoW4Hn0yZ7fT/XSaZwdPNokoky3ZdlUiZALVkqgFI67y1NgwiC
# DATA RRzf4eqi39FVBjH7avByMltocET5wpaz6dLwQe7I4MrZNbkRJSiyAhA6CiCgzkr9PmR+Swwea6J16sTxGqQqexRgYPxJqQMpJKN/
# DATA zMCVucLUE5CcDzkdlTvZc2OGpc1aRWbjA4v+yOc8rrTuMEOi/dQKZMTOAXhHDIxyX7QNYaJH6ljy5rssHluRcTRft6QcptERl/1N
# DATA /rQFu+a1wWUngQ1YlJr5JtiYa2PsrpbOegkBdl0bFxRgf/R4swK7VKwosGMSF2qNdBW0X2ol9o+wZZRKnixS2e7FFjhl7lRFpIs5
# DATA EJQ59Qp0hE0YATZQeL0FAV3FmBr1K96bEROsLpho15tEKc8eZa8LtiuxiihvApFr3Ft5ZViUGCBBRK9LlD7bE0vbFyzoghX8n//w
# DATA h801nLNGqWimdE1CIf5FXDXqR3Mjec+/ZOpLzH1LoFq4VOOZPnU/J2tLmMcXh1fnkeDze0M+FE5zg0kvOlpA91GFfkt6uBOpKFF/
# DATA DAjsM4VvNODfZMJ+FTV6SVudpLvZ6vvBREwBVNZZ1Ym1YIoDBlvZ5yustuCpHodzSGLJ7ibztMcyHhi9WOhjCWlZUeuaghkQHYLQ
# DATA H2WHRk9qCrVBwXSQp29+f30h4xOtM849leKzRbgIdf29ixkcJm00gc6YmE+CiIM5fEEdNw8hAP2mdEhekxDDSTND5YRR9UMcLeD6
# DATA pAqcIoTECc3lKcj0hlBRJFeJRrsS0zND+wUr8p0ttqechNRhcYXSmyfBMfnNEyqDrswP1VGCkSLIDsQsE8Iw4SBVoIBGuemcheOQ
# DATA FnCJzE+oI0/NyKBG1QmNGinPJSNQPFrLqpm43DxSdO4hzX81Czew31Ot1492rdePWIHPWq7C+casd6vlsCQ8wn5wOSBCBUmVy4C3
# DATA ydjrDeV5yrGKDBmGwyHXsD0OBL2UyatphsbhHblHmTNGU0F9EQbbn8hu1kKF5kGC7Fm0QYK5ItVDuFbvLtQTOw62qF1/NBD1RzH4
# DATA swLES6kldUO8FAtvtowetURoK+j98+k3Z393+uXp/z7909mvoXt39jNI4tF/vzn97dmvRBrvd6dfnH1++hX+nv7p9KuzX68q6tnp
# DATA sFbez1iND89+c/ZLPHX6NV1kvT2R3qO/f/Toli/P/oGe+/PZzyGnhxz0kvCkbKT3vj77Bf39NX5mxb0/Omm95yFaI5Zm683LlPNB
# DATA hF46lW3BUGz4oYnNCPM94BghhgGYfhgpyPoGfn+gt5MkYT+aKcyVLjAecW+fxEzWv1VJ7w3Jl9WBnJieHaVB7dy0jt5qm1yflJ6Y
# DATA TraS+KGYklCeFG/GSGStOYYn16KWzTuqZ+rQBVWFTBjxtkk4XTg9vR3a7Mol9QTW81jOQw+izBI36xGA0KOb4Hkexj7KhiUy1/hE
# DATA ifpohXPmWRPpXz50gEaLJhOc0YGYEDW2ESO+kP1tkQEudqqnJbF3fiGcxp7z80/o57Wk3qXc+0uyAHMjrv0aPPtOjv0ifv1m3LqY
# DATA ZLEGLGm9p9l1rkNJr1hUvSgiIdWA6SYLHjG1XSLyv+ITSyKKJYuzssYqTBbH4Tye8TNhygfaY4JL81E8SHeRyfsQdSjLWMUcUfUi
# DATA QsAbd6n4kwgbTGJCZdizJY4+Mxd6Z5AuEgiDBUwwSpXM8fySDtsnIfoPl2jJLSM8OKIEiMAKK9VpY0iDsch99RGs1npmTg3PqeE5
# DATA NbxrVMPbxXvsNFfZFezeKG6/DGy/CtTuVPGcKp5TxXOqeE4Vz6niOVU8p4rnVPGcKp5TxXOqeE4Vz6niOVU8p4rnVPGcKp5TxXOq
# DATA eE4Vz6niOVU8p4rnVPGcKp5TxXOqeM+MKl6z5ffq7cuq4g2H3XDwHKniFVeedxLGy6m+1buWaly9Wjeqb7V2O68bN+x3uqpuKIMR
# DATA eVaTRD1LotGoZm3ji9qeHJ7yu7n02g2/X++vNJTfrHm+74/8dvW41mh8Vm553Vq5Vm96XZ/+VMsdfCl3/TUttyrN1/QptWZ11Gh9
# DATA 1m577Vq5QXZQa5yjOmcSW5GJ89trK6BjKfdR5i3jrDezCqjn3vutRt9v1asrWa63ql6tWfusTGVtkLWU27VJs0F5/6zsd/WVSxeg
# DATA 5l9C6I57hRa6kw5mCd21G/V6o7GD0N1g2MoL3QWDbr+RCd21W81uq2mE7gbtfrVnCd21a/Vao30DQnfoUuXteMNj92LdWtSH+15I
# DATA o0AUlCThwmLeilRcnRfMsuWyfNIKt6wEqXQNrQQiC/F+O611EfgLOVWPY29VBk7qGbUEtrboJqy6mkkDy/MSciptka5bv1WgqGi3
# DATA KrO2tmaM49OrX9VtanA7WMF1QREn7eak3Zy0m5N2c9JuTtrNSbs5aTcn7eak3Zy0m5N2e8mk3WwxNyk2H9i6I0JqA5xye2X/u/KN
# DATA lxxZlktJnsXzYCz3o0e9+l4wH1X+f/betsmN48r39Gt9ipqZcLDbBEAUgMKDqKYuRetpRpJ5Sdrau5bWUQAKjRIBFIQCutmWFSHb
# DATA d+7MxDjWEbsTsRE37u7Exm7EvtkXGnt0LcuW5sV+ge6vMJ9kz/+czKwsPDXQzyRTNkmgUJWVz3nyZOb/xzPJHb64e5tyAMdR6T3K
# DATA iTaGxsxszLfv5N5xR77Rjyn3ItPkLWzH2/HtUD6Uw2RWIPPvnAuGn104cqYJYjIFNEc63CFqd4h62SHquWM+7ji1O0697XHqNcK3
# DATA l3XMWloB28HQa5dVVnPM+hqFPK6CutBVx7NVzcBXb2d/V0na6mY3YgdGJgCvnsr6JvU9YxbkWQzDmAXoAoVtYN+/LDphiwWvRZX8
# DATA 1cK3Mp5CitkMaygGHKqW/D8luvp5E19zwUTYry+LcNOKcGXz+PKgCkobx4OjSVdOiaR6KNPtVd9zHIiFGPpWDJt2BPPRW8l7eKBa
# DATA VGREg55f3MMDtvJ4GGOAFyYn+kDyuz2obKIP4WP4KQ90aHspmSXjAvs0qZUO4PUfHHlQ0kQli8HLE6NIvPVC55Jax+fGqRmqELsU
# DATA BAUIM6evA+wkMHpUSPo4OPMnuCZH6RTr7jylYgmmIVvElggAToOzAiMvo3ZxksyTtZu7thgATDb0fmkyjHRH9B7NXg4wQ+ozAIPb
# DATA dwe7g1WCEO2srzkd0PDiHCx2kFhnya63ZJ3d+oLbrdtCYa9dHogXzK2F4EWjb5CTBGTqT8qi24p/0OZjpDBF1jJUr11V6DlR4LgM
# DATA bOqCAtJFk1OXqEkth6dupoQ4V/+Q1TZNgUWk35ggrWpYZ9X2TEGa9/ToidAsFTiV5qeyLRZhntU9ykm6hB42SsyGyj5DBaMPaaQM
# DATA JQQmNSlvoCh08lt8gzFK5iW4Oc6PWOxVohxRFusYv2smajHPASmqomc0jScFVmbn2GhV9pyFphXvbXwAG6QIiqwAHMFYE+2HWJhb
# DATA H+vHgK6oWPM2pairI/6mlrjq0uwWsaEkcO4VeMpX8I6wWVZUndBjTJP9CCpWJc8yqhNWFh16DCpQ1JdV0dUvXIzxSyRgY/dJztJ0
# DATA luYySzM3TjmPqfOYnmagXr8wpcQgVcqKkyQZskodN4hMnnIwkKayVCSxpOp5QZwVBRmMoDuHZoT1aaaCsWfFk9U71a54GXE7Cthb
# DATA bCUodUdpk2q5kcNEzzdm7CZcwOEAGxhEINtBwTaBgonFZZtWq+40fm6mu+gvq+/XKp2cq+rz6ru1jGfe/Lj5GLEs/7bkuPiv+vXV
# DATA KBddGIJy+dEoos5kzK7FIo4sassQ6xt+4O3bKxmVWpkuKDfih5EikNEUBFvlBkcFstux97dN9aKHr1OMlwgZe0hSrHnIqY6UewgY
# DATA W4dh2hctVW2h06XBIL0IDs6V5N+Tw4Tzr0vj1Dife9VyPvdqTSv3HvNCDZLNfa3KJCiWAug8ZTlKkcaUu8QvPIiAL8JmXU8dwhWh
# DATA 0gvIrVwb3D7DgtUZZjVoybO3qU+l2L014ansWCYwWb5V5mpdtRFY+TaFKcXLZGw4xaPZFEMOREsH+YkVjxgM66GaR7MrRcEzk7AD
# DATA 7Ggc3IC8q2+Rdw9QBSYiK5GtD+ayb67aVSvluewr8FSaTdR9KYqU5qmilApin7RG7EfvTsJDbOXVSwOsN5stDZwnz+w+fMsse391
# DATA fmWjgUL4JU9DbV3rTHqLORXCjQC6T+iFB2RzGDOdLNyn1PAGCu3UZdXhYdJlkp/Xxzqw90iEgplphStm+cSsyqQ00FOusyYvWvRF
# DATA ZJs9mG1d0yqrMy4bGCXjjGMgb6DpPHyMq8rrMvL8JtWwrs6r0KvWec8QVVRsC2QXAk2XlCNGbDfGyHNdS7z9Waz4XsyNVd4bNht5
# DATA y/lNRXi9KA6JDOPVi6eQmLU5Xv/38dcnvzr+9vgrMLa+9o7/9fh3x18f//fjrxi99dUisOt/p5/+5fg7MLZO/h63eILkOv634z/R
# DATA T9+c/PLkHwsIh8KksL6l3/7onfwdfirSHV/T77/iN319/C29+auTLxgPBmSXIoD9ir7+kQKknxyz63lwqWRQP3SZQ5sHJH1IGsMH
# DATA Sk1S4wIns86U1e+lQ6EMi6YCXzzA9C8eigtS2i1cqD2cPgcHAAol/BQ4jLwRlbd7dpRGfhIO1mK83sTKeDc8MjF1HC/b16I6iKsG
# DATA eS0plcsjealamC0ZPVbVchBTPCdH8/dLbdQ3v5urpBcJ84LLUMVEtPBlZ36k4+WAXpsV3YUzvR5HGeggY0FMAEnVXZahcnDJeSl6
# DATA G+wFEhlhhiqYU8Tw/Bzha8l7J+7q2TH1bjK9FueUSukC2ev0yrjanllsZdeF9jo9FQ7t5cyBizcHNO3rbFbAS7HaclUWwGUYABuN
# DATA /1sO/1cz+kvFXMgFC/p1wxrVZXDAFpIPqCnWhlLmvK9PWYFrIFSvOAnz6Xx3qrZG8BYIFgmJw4l5kw6KUy4LTihO5TrYiAz2hH29
# DATA 8AdhA04K11s0CQcFZcnRgBZ3Zyi+qMvFCGNtQjWE15C7GeaJI6xNAbNjBOYBBSouDzinqI3DNROPipTFDGL3yLqYxqNIO6p4+Qyh
# DATA YxkaZktBbBZ6sdghBgTlKGGOEuYoYZdHCdtwyNloDrSp6Xy104CzzAIuYhLgSGGOFOZIYY4U5khhjhTmSGGOFOZIYY4U5khhjhTm
# DATA SGGOFOZIYY4U5khhjhTmSGGOFOZIYY4U5khhjhTmSGGOFOZIYY4UdmNIYbV2tcs/n4kU1ugFvfZzRApbWHreCBVm54sfeFW/2Q/q
# DATA rTnaVJ16x2a0jDZVbUoOcRlJGdRYkVJIWb6fU+qZL7uKbxdePZf/5p250IOWf4mht+pZ4LVWLnBJVRa4X63bELBc4K1es93uzQde
# DATA D1oXHnoO9FYTFptAyvx6BnoLmrkAoiAMm9WFZkGPe77fPKgFg0rT8xunEMhW14nGGQBk3Ng0gEzabQ5AFoSt+gYAstwVAMiCbqdX
# DATA zgBk9U4QNcsGQNbpdSrdyAKQBbVOq3XpADLdQNfCp0p+oClkufvN6KgXCIJNaGP5IDRvLOvHdU4tODKtR9tYlFnyzKbLAqW6skAq
# DATA tuOhUlqyJuyzQZR7c86jIJYBnuP5i/Em+QHZCTCplngkK8YjKZkyv8yyZKEvWHhB5a6ea1Hv7Wd2yVz0m2zPLeOitVqtPA0Nq8yr
# DATA KWW5civMlcUaayd/45zvwbgPHYbMYcgchsxhyByGzGHIHIbMYcgchsxhyByGzGHIXjIMGeoChdIdRIWIl4m6e+UCO93505jM7ijd
# DATA ++nHBThUD6I9tmAL6Ggf4qc9VMm7pkLz6TJYR5Od3c/i3o48tPuZDppaKEyQcNSJSiOyUHeL6lV37eDvsqqzPrixI9HbvYuu4KNb
# DATA T7JjbF3BiX1uzXGwj1C/X0oRxz7WvBfpp6coqazkQRPjyY7qraBPLOmnBIy6t/fGavd++gMYdncpfQj8Nfpt9zN+em98l89kUJzo
# DATA x7/gaxSPpanJJdhk/V2T4Xel1mFCz40+q2GU528pfWfKe4WE0yd/jPKz9wSHpPLnLycUfSZ4UH7EiWSf2PJ3P1/9Oia9daJ4sLND
# DATA SS0izbt32LQF5E1lCcWEkmzqBTUkTn2J3bi7n2UVxroscbfvo4yzuXhZDVKxRK5KDqmxYPezLMNQdCjOmLIxfk2R81jSDemMb9/W
# DATA N5fGMzJNPlMxf1XuxCk7uq/AEaGJ9Yc4dffvX/yTOtMIbF5829+lLoYisRB80d9dEzaOR9phP8JxSV7+WAz986wufK7qCE8mdZtc
# DATA rMrqgbu52n9X6tkeZrC66lk3FCpBOd+iJrORSAkLoY+rA7cyuvD6OgM3a/PqqQnOkJ72FJev3V1YNT/Lgbl+Zl2TeASV1aw9qEQh
# DATA KjpJZg64JFp8BiUe0HzI9Km6BprHZKzYzUWagj2MRzRdXBYoVtLooWgukxwzxulMnFFnwulLvPj6EtuSZG6C7gSvrOT89etxMu/j
# DATA EDyIHBBf1Qenw328apoMkwnNzNYyZW6iaMXzc4T7MkgzixobF42aWSZickbWjJdbIpIqzSts9/yylgYWzKaRE6OXqVsg4Cn1JBP5
# DATA sIXen5JVVhDXk2jZI/LG8pbVvGSMWSTgesJ66M8mU5b6itV7xzTyj0Q/IVFSH0bEfo3Qx2nKoy/QEf1cw3EmlDOhNjSh5vpXJ9rl
# DATA RLus4Xel8XUTxLzemMVgauVlq4yU19uiC2U3JYw84yhBQzvsJ7kRShACegArefchYoOiY02dUObCCj4WPaXmGA7iHhRvILoN54NI
# DATA SI2iqKsxY9vyU0xEFfBByWlDWr2wREnLwVM2gacMEyk61rtXn9cBUSbsRhMJfPm8+m7s9hFu9gP+tPpObe4ovhB/fh7QKXbubamS
# DATA 34ThuFonPyuLHMuCvXpaHJ9nRdnIhvFrksz2+1lj+IRh7yzhoXFJsxEZj6xFlW2YRns+SGLWtuqweejpE/SwGmcsNjdm+V4YmxSH
# DATA /Wh6EZSBc+RfsF3+/TBKn3rsbLfQAtDGVXAnk16WjBNXeMo8Q9t0OAwHTymvtHwgh4fbZgNguhnV6EUjLgMWb8MpCK87m2hxXRqk
# DATA LoZpkTXDbeEMlfX5lrVqybc3aIyXfX/M1JnFpvYp24rqXBStFDLE6tEILAvJS5amk8WEVNG7onRa8v6GgRhRpz+KP51FRkGRKilN
# DATA 6MBKmPYx7eiHXBORr1NVcS8gN7Nuatu8PKUO6l5PcvJDqjusgqilmg2G1GQSpZGrEFuoCjVqkPBk4XaeQgpyzpRVuRey7KJC/g0i
# DATA NcnkbFcackbUu5cfhq+rBde3a8FvhAO2I9RUIbJZNDAOOEPS2RgTMEpgOGkfqblBR3QWZadzyeOVGuQuy5FPFNuNcq0XRRBRxFSL
# DATA LIooHUedmImwon45OWI9QzMJH0WHF5GD9ti3bQUsr8/CbChVsBVUrom5qCm4NO0acteGzl6Resw0rBOCykMZdUgGNkx17KDw+mQR
# DATA on4hy1gFlIUPqVJDB/IAW8XUHpsbC1V5gVwbWRDOr+H8Ghv6NfI1zbk1nFvjjGtCK10gl6ZRrqpsjv4KU5yqufFuXDsrY513g5mM
# DATA Kzn2vNGblzmw+1udXNTXzKSXdzXYI6e5ome9nEvZ+UjsDKFvSa8npkHYFbsg55DgXS30M9tIptfZUdtTdpVfRLfwEW/oxyskUupp
# DATA 0zPq72aeX5XjmxgGJmTck/HCZ+5wcRg+kzvKck4uGvPRvNW+E94kwymxynTjqKqnTVT1dxPVyqlR9ZsbR1W2/SCy/Om0uOnbs9iZ
# DATA KyZ+tWXR863oVdbETq0KGn+WnAvg6R94e3d4n+KQTGy5kc2PyfDeayKtkGUhjoXYdTC7lKtzYxrcp3Ic944EkVVk45ux2oe5tMKB
# DATA IyYRTQa7lqmdU/j/T2SbdvQElSbmPYySBqQjU4bDkIZ3wHbG9CgZaJiBKSpQNovVQEpFJ1STLaGkmr2/FtISQ3IyKDLMknds0Vu6
# DATA 4GEmQhOFF6XgdeOf/zzGkMLuldEshSB/ekS2bzJMMy+qHbN+NBifsnA8V6rZ4rHtV82WgSX/Zc8WPf4QH7ISP1NgspVLGmU0taqP
# DATA 2LBcYi+HVW6xDmcTsonJpLNph/+N4YVfgTaYZxCe/AZ/L9IO/+vxl8wj/NPxd8e/907+88mvj789/ubkv9CT39EnxS1kxiGIhRI4
# DATA h+wxEPFLYBRPvqAbfnfyD/TQN7jtu+N/pXD0k78//g64xK8Zg0hBOubh8zDDMNUrm1hwhQfxBDlKzxSUv5I7HI3EYOEkQ3eWCJNF
# DATA 9JBKUWgEMKwMwYN6Um30jOOoQ7PxdXDDR3obAw0AjFZzaENrMqEL7KrhhgulcnloQ1VH9G3gbGjiDv+ycD+2r1gd7uOkp/a0XDja
# DATA kCOQAxvGKVd2hzXcrNguHGv45rPxAL1MqJ0hw6Q7G4QgrydT1uwpeR+i7+e+K9vnxYtf2BhPz5r9TxSH2ZB7ylS2QcGFkkxDvZYV
# DATA jgQdswA0PL0KrrZa5lvWdeEMT0+Dwxm6kf4cI73mFp5lgH85PIVXNrhf/Ni+0dC+5ch+NQO7VMu5PLCYhdfVci4DTjiXSqwAgASk
# DATA OH9xx0qsPuc4n6BQXJoKKgfamt5EnaJ4ePO1bCvWEt2wkkbsFZ3Ptw2JhMbLmsUunSYdXnHk8Vij4pgfx7WkS3PtUWqiH80miRcO
# DATA Gf/GQ35EZkPcibE0nrMJchZA9AwHixF4N4I3Su2oVmuFZD1Qcb4fhSkixLZdZwpXjBiJ7NURSp2srauibs+OpH45WqGjFTpa4WXR
# DATA Cjccajaa2mxqGV+ljX8WE/8iLHzHKnSsQscqdKxCxyp0rELHKnSsQscqdKxCxyp0rELHKnSsQscqdKxCxyp0rELHKnSsQscqdKxC
# DATA xyp0rELHKnSsQscqdKzCG8MqDPxaLeickVUYdXt+1HiOWIVzC89bkwoD36v65YNiq/Wp3yhWG14joL/71aDyaa3lVbx6xas2Dlqt
# DATA XC51/Ha105vH2FFY9aUYu9oC2VBO+gnAr5UH+AVVf47gV2tmZS3H1jKCX9SMws4iONHiAzaDXPCVaisffKu6MnSTzFzotXKwJvTg
# DATA TKHbJdL0vVqtcVBrDalrLdZaB7XWxjntL8IIG74X+I1+PQjmQukEnXa7sxRFuT12UNqNxg5KE7Swg/Vu0Gx0T8UOhr12r57DDnbp
# DATA 727Fwg5260EjMNjBdqdTa9cs7GAlqDWrl44dNNvUIPy/v9F8fQ23T+xbb8Eu0ub43NvMQKmmXm9H1N3EYUHitxRgGKiVuMoCrQ8L
# DATA iwsvmHO720ajLpD8vJvMPc+HHeDV5Y8dJlunG+dQoE0nZIoYufmg7oXzhoqFDcxH1t5coEd0texVXubtlcWUfNIq8H3yX+qPPeNe
# DATA Txycy9bCfJ6sMVvWJpntCQccdMBBBxx0wEEHHHTAQQccdMBBBxx0wEEHHHTAwZcMOGjz3STZ4sUQUhofFUf0d3/QLN+ulAs0s1Q/
# DATA HXIR7sqUTWO+3pRDMnzQDY3sNv8KLl1niIAj7//737xWGd+6UTQufUT/jUBbo3Dv7ZVf/+jWh6ylzufoeKEGgdCPEkSJpzwUYQnL
# DATA HL5BXLz2Ee5lOl7YThHirnkKn/hd79pH2SR1XpRO4UeOXvX+/Vf/LyKzkPadaqV8W66yuCe6BgSpUWYOIebOdp92ttud6X7Rz3Rv
# DATA Swq7CWe951xs6zFh76FpmCdK3vuo9ra2y1I42LWeDn9+jkZeBgVs/jD7RTPAFiUBzkoAy/tr9Vn995jaJRVBXtOLjK7ND+F6DL1u
# DATA Qj+kh3xG+yGckKhaLAXUD+NJyXscT9n9pAXfpQKKcPlsLMeTVeHmju+HmZTRGKKNSY/PImeiOXMKNwvl/DSCqRwauR3YRFevdHNN
# DATA p2CtFuSMIWcMzRtDCz2qE71xojenmVE3QwznodRXJlp0E4O/+CRpG0WcR0a7gZphvD9S5C+loabwkRMaFjoQt+jhZlGSSEPgV+Ee
# DATA 1Xgc3pDP8h2iQwM35MDWblmimbIx+OsJVGfgH8uUbGweDPsuRLXD4b42w31RUqBPopI+5VazGvbFbkeRheaPq+/l7bncszzhT88D
# DATA vMvKiy25K4/X8JN0rgpx5QFaBZWu2FYCXHlymIhYUzKDYEwIORaBrAzRUrREImp4yF4okWUS85DGtQN4kX8OeZbJMK9eJCpFZPsl
# DATA 2XgXQhCGakcoGvU9NpT1mVNpNGp2sFzYeVEA2iy8iU2SJdDkmJZywNiABWXOGHrAEoQ+H//qzCX3aOOSeyQHzMVK10X3HmwRdIQh
# DATA swGoOPaV+nfKpK9ozOo4iiWUR4eh+FjSR9S+qQhkknpf8xnhMVT7org3HURTBRaYqLik42R6/iLLpezqyizrTbYssx+to5WpfknK
# DATA 7EcQIEI+thOKkA2IYmkivY6iBc32hZFFuUudOC4mPbJGDE+rFx2K5pQe3KYiCY87ZXGHS/qQ6W/MXDGNjku/PUuPzl9a+TQ9B8X1
# DATA wcbF9UEIcDsvZlBfn/Go0r5o6ZvGQL3ePvzhT6MjsfbbIRS0vH4ylIaFycGIQ2ONupFHBTUBLQyoHPCq2AHfi58JPo6hCVlhzgu/
# DATA nb/Q8im7skLLRuEty+zJ6jLT47nqFUU5ENey8hJ/BPbhYxigJpQKK3AgjhiWR+6ocYK9cd59Lt8e47uoE4IIGcY9sTxxbMobz/jw
# DATA HIsnjIB2uYB+L4v7zS+RyqYl8kGklOswfEzVT4pwKeeDIj3ASHMSa0OE+hKPj3ehBRyJIKGAAVWr4f6NZ9YIAGY3D2Vxqo0UlK7o
# DATA 311Am1lMyJmK6WoJc+fCmLwMfjYrCOdoc462eUebXaWcj8352M642LjSJ3dJgtMyJZeZHkZAVG7YmMbFdo1Qg0siz+U8WXrvCex9
# DATA 3mSN5acm75vhmbD6/RTQWRaK6a6sSxk17jTUWX1DDtuh9pYZcBfPC9SuvZ3O8FTAnQSQAe7UdwtwtxQb58tlDY4rbwy5k908cBfi
# DATA gzDGhIIMlWLOqzkHonog8x7qEBZ8do0yY7+wrd07xEIm7y9qlFd7+XyfH3kSPUNP1LWeol/WPFbjx96hu4/sZ2rlNW7ClYg6bZpi
# DATA Ny1ZatPnF1Jnu+4O+xSK9wlZnqPoqGRLPitdZ+kE4BA6TDyfW1o4UbA4vWFtTNMkZbpj1Zk6C4oTplc8cFPQxh0vDg3uW8Rjr9z9
# DATA Wl2bX6y2nXkMuKQCq1bKXO+sFk591EzDL9We3E6+pkJvWsmwUyhahb1AFv4z6fpGFMeBTBVZNXs8mwD0LgvbScr6qZZA9gYQuRfE
# DATA eM4QctSLRJ1J2JtaCLn39bXiyd8ef3fyy5NfASJ3/PtFdNw/L8W/0Zev6Klfn3xx8ktc9uifr+ji7/jvLwGOoyvfHH958ncGCff1
# DATA 8VdKIR0KX2Nop9KQ7TBxN97UZ8s89Eyd8f46PAi9N7uxnMUS0Xu1r4Rnv71JHI261IHwt8NkMuga6x+e79lYfKdwJYjrbHDEdN0E
# DATA Lm2hiLLTIFugUD0PnoqeUUPrrkXIvQEBDdaa8Phv4Uk4jlw2IzCdwlVz5JYXzeXB5PoUHSYXZHBqrq/6+mkwuQehSIJfBlCON1+R
# DATA 7Uj/0pggriuM5mgwDii3WdFdOFBO8ixkM2eEzk3mVWY6pQ0bNZkaSgdFlouuKLzAR8Mb+l22tvdnITWKaUR92w/j9GkB1g89/eDh
# DATA j710HClSBo6/U9qUKsyMbSC4Fqcb0OaW19HVJs7SNnhTsHPLE+PQc856uCTrQWPpzmw0vBQuxKszGC7JXtjIXNjSWrg6Y0Eq6bLM
# DATA MIbCzWxol0Gxs7IBoDksEnejMThUZMqYgdrkEM/mV2RLJxkOZ+iusYD3LmYQHXZYsKRISvnSiewRfxKxg0K8f8iwVG22p5Geioyv
# DATA 9+IJn6JN040JdwBppco3q2FilCEHZBFOxM+hfu3RXDnmAw68I+j95BMa0TxOXocyMOlNS94jHW85oKBgYfNO4AW7Rc4KaASZ0bRg
# DATA khnyA7o4kA7uUybHHfEec9pH4q7hvZzRiDk6OCGP1gUQmaoSlKuOeeeYd455d4nMuw1HrzMd7Fpnll/5TOMiPKpnnWc4AJ4D4DkA
# DATA ngPgOQCeA+A5AJ4D4DkAngPgOQCeA+A5AJ4D4DkAngPgOQCeA+A5AJ4D4DkAngPgOQCeA+A5AJ4D4DkAngPg3RgAXsWvdquVswPw
# DATA qs8VAG/ZCvRGFDyLF1fJcHRyGi3L98acQmnQzGVXLWg1gmiOrFapUAHU1pDVrFe3zvzqZqVdqVfP/upK/cyvrjYb7Vr37K+uVs/8
# DATA 6nqlVa01zv7qWvnayrrWuLayDmrXVtZ1/9rKOteuW82rzPBcu97u1efN8Fy73u7V583wXLve7tXnblzlayvrXLu+2rLOteurLetc
# DATA u77asrbbdSWoX2WG2+16y1efN8Ptdr3lq8+b4Xa73vLV525c5Wsra7tdX3FZ2+36isvabtdXXNZ2u676tSs1FVpnfvV5M9xu11u+
# DATA +rwZbrfrLV997sZVvrayttv1FZe13a6vuKztdn0lZW27Hiplr9qo9IN6+aARvENf806HRrse1DpLH6vVGvxYtb74WA2OjsY25pia
# DATA gFhweb+eC9JvVquVxZgE5cCrBEG/Uh5WA6/cr5TncqMdREG7sRTJ3jwTTb2a0dTFn2PR1JvlMArqeZq636r6lSBHU5/jq4Om3o5a
# DATA nV5GUw8q9XqtbWjqYavdC8sZTb3mB51K+dJp6uwMLrZ5k77xdMpiu8aiZ97Wpjis7WfmgehmKW7ZspveqNHgDZrYnslM9MXdjnX4
# DATA WeU1fBBss20ZdWtbxkqguxXqeta6FJdyWgZm2UXXCD6W0A+7yeGrLfoRf8qeKsXPS/SqIVxgK5ZgKwvBrc/DLEBPbTXV+9dk2cr8
# DATA Ol6y+0Ct9eoaZpYB1F7QzNNdmDtRkF/eLq+GrdsltcYdvqyusZOb/eoOqu6g6g6q7qDqDqruoOoOqu6g6g6q7qDqDqruoOovGVQ9
# DATA sxiVdsPOrrHvKNXeI9H+yIQ/7gqxirtstpUHR4wrF1GR4jDpRnuCrqCLss0WjTq7JiITRdgge5UgqAd8FbM8kU1L9zQbnafGCnGu
# DATA fkOj1IB0RAwuiCmE2faaEng8VLCR7Je6vCCZdhEyFya+oJpz2yilNFRHO+VCvbYL4wgHVXbu/PQj9d+re3/1F/h3wsF8fGe/QOVq
# DATA cdq5bL1FOD1UBfY+OwhH8WAQvlopjAczmvanr1YLkIx7Nfj8pxwVnsaauHys8fSPZ/v7USrjIguQeY/uv/+qwcZ3oniwgzfcns+e
# DATA H5T8JtPk347fEGj9Gyz/k+nwzoUiAYgADk3yEYTmx49jgcr7pYoOEp2zYolgVBDBC2jqidAhv1DVGWjiTSHPNyVzWdcgURKCZIsC
# DATA 0nMmZBqydPX1deYUZ3DcW2HJfmYmGpBIm5OnpaezSr57FyMLHFdzGjkQ+1AJgJKLLXnDMZaB4C8LeYEOp1PndOq20ambE3NxinVO
# DATA sW6J5s9qlsVNUbLzxhO0U9bQysfJSNndz0u67c8gjQthplXabQpsMQJvNu7EKmjM71iNVYtVMY12XpIuj9ZakKMz9/Ur9x5iaKKu
# DATA RUdcvOFabuonMm4rxbSMfAUbOGFCPTCAQN1gGafIKvpTFqiX4FJo+Xoy5uup7l2IxUJrSqnNAbHlWU8yzhPKVhTnCNr4lJQYxrXm
# DATA EPKRv6TH0YmeAaImsl7oqczDNFKtUurjdP9Q2UUst5cp3aqhUaf/sTGkPG1IQbEOeB9RKqb5sFBPVA7FrGNR8n6CkXPhkU5/Bt1i
# DATA rT+mzJWSx5OG3EAreGABoIqntpCjCmcWBRmXUOiTnht9LGNWYkSYQcX0KnOWIF2XI/dVFy85onp1biwmN6bJWLENuK4kE1aTg/pZ
# DATA OhtjhMaWY+g5U13rRF2r/5+GTwWuAKuQ7RlMvsZHqlD14BIehkeZRSUDkMQevmrvScSOTB03BruGlinGIGJ7yOG6FU/XJZvfj7d9
# DATA klCmtTEYhlznaN6gE/4ePCieZdtrVUCmQeX1AoWGyqJdFCUsbI255FhKLuxSFx4bso0SlNMJEBk6DX/SE4xMUE6zbhjQGWatzJhq
# DATA TLXTppzKBupzBskRe33nIWuiDPbiC5xlo44zUJ2Buo2B6szRl8ccXWlm3nBhZXuBfxFhNsjZqdJi6O9pnwck2CrKQs0eYb0ehcK6
# DATA qfLLz5ea6GlAB2srh+DmeIvMvdeog55vqfo4Wm6TV7M8t8lLHTULB/xtWXtZPCYmrb+TwC0lbzwadXR0lPrSvR8tnDJjDz7ZPCuE
# DATA vK1n+Qunaw4CpjfSaK3sN5TN2NfK05w/2hhjg225eLOyyrQ8MPM6ZmPLljQMThrsYY/q6YLBfOUNzLw5ajn45vAV83XhjVmMmr+o
# DATA ty2VYoHYdSrhY6ReXKCITCIyXcI2Wd0K8DHX3nH6VZqCJgD3q/ceDwX4TblpaMjc3FjLN1RE5IP8rIVlwEF9H0fJeEAt9ENe90Be
# DATA ZPMPVjNTxEWRSc7phOcNx2mIiqtBb8ZanEdKc5RV6enoqsmfMfYxe9DlqZhpMsPATgiZcTKWBLMU1VWp0l4TsYcTMiI70/URe8Dr
# DATA DV4Ki/9IR09dlJk0W+BeiKrEeYScPJywanZyOKIpG/0UDyGHrivr0tg8kMneYmxeQpFix012VvxZrfj5Kuf8zM7PfG4DfuV04fL8
# DATA zIYnPs/jMFi1G4n5ugr+sl75pR/efDaWfTu8Ck6mTJTMUu1rPYVnnAVj+j3rkgH4Nk8DMPsbA42N0f8hd4OIWB5grG/IGMtmmjDP
# DATA FVar7PhNOe5XM4jVOrxM8/jj6ntR6my2sd9+DaN4MWW8lm5Sh2+MmFCG+c7b8RunIqatYPJ5oC+aeNZOK5ZgC840r/or6B9FVS5g
# DATA Twi1V8qE9ZE2j1vYaX0l402fFt3qprHljRxZBzakjoH6jrk4YneOjRqfdvOccfluYnffS8li0ss0dlQ3YFK/qVHJ3EFMIl6z0J7p
# DATA 5xdQbdYKpAMehLMRzYewIJBO84xqk/4u4DRsdvEagUUZQs8+AZkZCGnpZUrefVw+iMnesRfJ2BKKnnXUaoYn6xHqqENPUTOxwSMU
# DATA gM1Rig1rPOvgGZsYUbxWoQylSRgrehNY0uFYeuq58swcKKp3zDaR5DLWco8YJM8iFzkrdsmjORzTEg4Tr7DNg5iYadVNIsFHqZmf
# DATA B07UISoZZQYjQztThfcxo9DpnOwXbdZkAbNnadyBlydOLGT28X87+fXxH07+EVTr4z+d/Ob42+MvT37rgZ1NP/zr8dcnv12kZ//T
# DATA 8XfHf6b7/v7425Pf0t3Hf6CH/43u/eXJbwoeffqOnvz98XcnvwJFG0ELSfuX9PfXx18zR/sLeuRf6BaQtP/o0V3gdf+Ggv2agv0S
# DATA Tx//jqL1R36Sgvgd/f0tsNwnXzi69s2fEFInlgyjIshygsjS3CnuqzrUTAHCG/AyMK+WP1QjRKht2oIgwdg5RWbceBApXpiiXVHv
# DATA N9FQe2aDZUbrWor2IzxEfVDk0Nm5+V7WPVw1PNsqkcsjZqtalVozPb7AFTOdv7sdhVl3/QZ94crYjmisv0hUNoXL7OpYj2Rqa8XC
# DATA pO4lZWVvUGgXTsp+0E+gUx8CYk5j6kjbr5TB7HZSREnuTajcFvaAi8+XLBbqpA6iwV3Etc/bpMi+S20vVZhKb6g3p2xT/1ZbMFlr
# DATA ui729amRd9hrN6yfc1jXeOvtRvOXw3N7hSP5RQ7kG43jWw3jVzKKS000Sc92+15rU7kMQLVJo2wPXZU87ryVx4fLuSA7KSkN+yyV
# DATA EU77koYeNkL2ZclWVp9peh4KmXbSP5r2h1mBWXshQ50bClmMoXgTIvUHiWeiK+BdzVzm2IwST1rNcjhvybvPP7JAdypkYlZ0liUs
# DATA 1asioHSajMna6isK7jRsI8PkgJ1YD1mqDCCb8qsTp6JPobO0A2eE40s7vrTjS18iX3qjIWWj+cqGhu/V2O5nMd0vwHJ3IGkHknYg
# DATA aQeSdiBpB5J2IGkHknYgaQeSdiBpB5J2IGkHknYgaQeSdiBpB5J2IGkHknYgaQeSdiBpB5J2IGkHknYgaQeSvjEg6VqlGgbBGUHS
# DATA vWqv3AueI5C0WXHeiB5t5wdcrEHQr5crB9Vq+R36/vP5fIyC1hK8VdPzm7V+UKsfNIG3auYf6/jdRteff2zo1wKvQo9Wy0W/4VWq
# DATA 9MGrNou1mlel/9NvjWLTq1U9wLP8YrXJ1yq4PfCqLa/q425cLnstr9YsVnz7rbwTMs+2qnaDsF5exrZaUjcCxKdx4FfmAW3tettv
# DATA d5aFUluA8dmUtGoeGSzhWgCvelZ9q3mSeRQGjfZCDCuV+vljWPGrWQyD6gXHsNW6gBg261kMG/WLjWG1UTl/DKvcJC6plGvUSM4d
# DATA w1q1cnmlHPjN88cwKAeXV8pBy7+AGDaaF1zK24D0ZBDSID0ZzyyQXqsW+NVWHqQ3j83jK+E8SK/XbUVBBtKrh0HUaBqQXqfR7tIc
# DATA 3YD0WmQdV5uXDtLj7Z/FddZ9qTrHp/vcemiRRZdzCfnN/KxHZwLbWHDZUt5j0+NOsdKN9ndzIc8R+t6OaFyPw4LEfd75XWXXtyx5
# DATA M5xvfv1ehcyTtU3X1ErafGd/btVKOoLx9MajnOVuHAs4YqB94dgYVtxyCai2zAHNfjgrPOUFW8TzqdqULw0UhuWVaGB5Zfl2qIVX
# DATA lBBrslmtWT6ZqLox2CVMVnHQaa2G7mUlXLDLZM0sYrG2qeRa1Ug5u9cXDk8FUOtXTqOygtpuPuoggA4C6CCADgLoIIAOAugggA4C
# DATA 6CCADgLoIIAOAviSQQBRF9REcY+t00KIQ58FSPhOCizDVr4r+cGnw/aktsTd/2kPPxZRW+5yICIesaeGN/WV4vbTcqFSqBXq1EfG
# DATA vfkeUt22u6sfN3ff5deZirgzKsTgv410t7ennrB6vd27o7W5BICcHrGy+Kn3yCj5bO/eM/0G6cnoirJzn6nujP4Dvc6eY4xxdGxn
# DATA 97NcTt7lQ8DaVuQM3Z1L1WjvHiWIj1/CGOV5O5ofn4NDEkpy8lNh/iho7pUUBG+Xzbn8NPSjW+q8HzqKrFbu0ajLErJyypjqozDw
# DATA HsmhYyRhTB0sY+5MwqZs8QK59xfq7bti+S8vm1NSMk329we5lBRiaueoRZIkDvSn+P6xKQIFVEz2uFZq2z/tQOcRyd0t7Od+epsm
# DATA EVSxExqyIsqYUedICo1fQ28rv+43y69Wq+W7+6V9uhfG4k9ww3026ndwaqGgApRt6Li8q++Ono2TEQTbwsGjcDh+kuSfLfuLz94u
# DATA leuIECVkREW0s4/A9Be5G0p68YhXNnEne6B25FMy3lkWYoOKSQrwoWQmCyYC7riDD7d9ZjYmPa/JRcqJ1798v3mX6+KeNZFBSReq
# DATA ZazACQASbpSE69rnak7Cyvgawairw2dZ3b+rqsbnug3wFHiK7UZchPcf7B3GI5pYlfhUOdfLZ9Nf/EJdPIzaT+Op/ZP0Fg92p30a
# DATA p703JxOu3XIk3RqnkT7OIqkHv/gF5oP3H1CEwsMwptkfZx/66SHGySWVectWlIytRiT9ozSUu5/zbN/OEykjiXPevFg8vi6iR6LA
# DATA A+lDOcXdjryIpmm6bVK/Y6ayS7o6Ph8XD2hal+v0UGTmMRnydq1YUqCqFJYEiTV+esQEZT3HWfu6tHoJRnxq5lCt07JxWjbLtGzy
# DATA B62dqI0TtdlU1GalAPllid28iXUXHl2hNjGKbNkWLXxzfQJqV6EyLqYAXX6CD94OiiO9M4xHs2l0mo61ftZ0TuaCkVxWquHzktCy
# DATA N0RpQlfWSVjrY74UbT6uC8X4I3RZnN8JC2dQ6fACWl9Wmrg4KQC5P58xZj3JygnzI5ulvGQtecNToDLfmc8I7cHJssLcmiWdH/Tn
# DATA 1K3Xv8vf/F1+PpvxYGWrd1U2f1cl9y5+sLrVu6qbv6uaexc/WNvqXbXN31VbkFq/F2z1rmDzdwW5d/GD9a3eVd/8XfXcu/jBxlbv
# DATA amz+rsaC/vu9pnmX1lcxbXiluro9fX0BxNT1UCFIF61EZI021Pc9FbQSjs7QVE46MBkhMXsANpkn6UNILU1yXZ6E4Be8asELeDhq
# DATA gKIVjVhI1cMOAg5agMJDQwKzIkYD1XL/qYf+lWEGluyX8bZnqlI0TGHeoBXBMAgiTLEat9cD20DK/PkXE3LQVjd1Wj91cjOlF3Om
# DATA tC2I9dplQXlzV7bP6zIQnpb85gVzO23x0qWwzpU4WdYQ5JOHpqUKFwUy42uwsjdAHPU5EQvcUN7cy3YOauNKvJZ6viwndih3aDIN
# DATA FU2oJBlD675SaA0nLHIFxygZQ3iazCqyr5h/ymsvItY6lmk8b+2CDiPm6byrqYAHVEFlyo08oadCigf0jgPsRBQq0D7YZCw/SS9n
# DATA Rg50+bQY+va5CLOPNSPntGOvUjL9eiylXLV0xpIzlpYZS7muyrmZX3o380oj6/o11XXNp+ocsqz0ETwAI7qPNyNlGuvjCZomZIDn
# DATA Gtn+jObH7GqeREoDe0Hem5qLUQC3lMETNcXnOjTnWM5ZDYsi6uY+Gld1M+YRiUrX6Ctj2Ex6PS88SOIur36Okjhll/hEa2pLd5CB
# DATA x7OEaUW3kveYhmivR6GJiHrK66RylBiD70DikvL+RQRyZLTAqWeZtVNq9LOpGG4sIwfmd1cT4RDjkve+0tn2hnFnkoz77IBR+Lgo
# DATA 7LBbHs9TDkC3Gt3Xck985u4J2dYYKTV4nSmPo6mYEWkm/TxIsJFlCpqvbMAbhww1tLo9DdArefeRmRR0PB4r8DaCYJfcXQ8L27jK
# DATA 6O1Q7rLL3MMZCfTFI+SORr9LujlV3iG9jVfG1yTvgxB2jXCL9xOjOo+rbG5RScAslgLW2Hkqdank02SYTCbJodL3lurPq+S6aLjq
# DATA e5KJI+zrTGYdaMAwBl18V9kh3ixtwnA30HQqKgx8irK8Lj1vsTw/e8awwLMAyBmQRcdTkAjWoligShE+wSA15SGsTyaDbVhSm8Sk
# DATA gU29VExDur2HE+poCmYclOoAHKJgAvCipxHD51HzKBuHUkhMnibLch9VeQASPUVmNsLAjDWlZJzOJ1LsqdNIQW9IPeeVK8RHclRy
# DATA YTbvEUa0ebDJbaS1et2idhxjmFvpVV7nRM4vlJhSWJN5mV+ZX3nO1/ryWvpFmpVpfBf7Gl4ukUaTsbCEWcCN6GLfxgsmj7hkTWWd
# DATA otOxOmG0lIt9Ky+dYN/36oaZf+Gd2eCcvvgXd/aTIS7pbd0kmaQ23/Kfj787+VsAKU/+kbmTv2TC5Rcnvz3+7yBKHn99/NUi4PKf
# DATA mWAJPOUX3vE3+Idhlt8cf33ytx6jL784+Xv682shXKqA6UWMtfyWAv/q+M+aXslgTLrtG1Auvzr5B/rtjw5hefPnbY9lpjVJYCSx
# DATA KYxFo2S2358yI0dkptXwOoinUNeQU8RmIjYbaduFTCmMeiHDW2XAZwsmlZkbMCgwC0M+g7qWX/mYd1xQXxgPvE/IYmQjypEsszmc
# DATA 7gWuGmO5tGAuD2jJ9TK15o+6mgryKH8zKqu59aGquRjeLpJmScYqCymoNUzZa0JNYuxIlhuU1oWDLO+rrVUDah5HxcNw8DQjNZFZ
# DATA Dd4O8D8qWbB1OyGOG9EoO4E8m8LrhF2MEAYaNYoiMvKxAE/18ojnBoqChPPz4wWS5Sk1b7VZsqw5XRfR8pREOJ6lG+PPM8ZrmOVZ
# DATA h/aXwjV7ZcP65YzqGw3q24zpVzCkS71ckgNmQL/G9nMZhMslSfVoHkqfmD0XqmVSSS5iWeB1zhDZHncwziLFnNxlUeaNz+rhSSKg
# DATA QOmb2lg35/iGHLdRDrW3Cdwy5+hGlFQyjPYnu7ux1c87pDk21oBF+SAVKqD34zQzoWTkJ8sNu7x7FLMYhoCgCeMRry0Z2iWsnVhe
# DATA oDzDKDReyLpvoSGVb7Ub0Rg5jMlsOOxHHIvQY9OEN9j1Ike7dLRLR7u8RNrlJkPMRlOajWziqzbvz2Ldn9u4d8hLh7x0yEuHvHTI
# DATA S4e8dMhLh7x0yEuHvHTIS4e8dMhLh7x0yEuHvHTIS4e8dMhLh7x0yEuHvHTIS4e8dMhLh7x0yEuHvLwxyMtKrRYG9bMiL5tRq917
# DATA jpCXS1aet4Vf1iperV73KN88v1oe+OXA8xvl92qNptdoDirNildtznEt6d72Ig5z6LeqXoUyOvCLTfq75bXqxVpQ9P1ihcIPfv5+
# DATA zaewm8GgXi365YbXbHh+pVEM6JZasUqvbxUrQbHamCuTIGq0u4t8wCpFu/GpH5SLQdmrNH2vPK1Vm175oNF8p1bNh1HvNLuNymIY
# DATA zZoX1MqfFivlRrFJkarUij7lBcUoQEyLzcYpZE0TuQWOnt+U13XiCWZLHS7+OkfC63DR+lJzJwIqzMW3GzRrtdoZaHlcfzUtT5qC
# DATA Rctr14Oo6m9Ay6t3oxwtL2p0g1Y7o+UFvTpsa0PLq7ZrzUpGy2s2ar4fXTotj6t9cb1hwN79Od80FRXOXn5uBaBtgxw7TRK9iHNT
# DATA +bro/8MfauF3T1tDWG7srIK/WbE8ncJnQ/bkwe0ge7VFyF4WzBaQPe2AXJlHdk6rDFUYO1X/bI9Rhe00NgbMILZiG4Eeu9UCV3k1
# DATA +y7L14KdVWvMiVNywhDtHHzOweccfM7B5xx8zsHnHHzOweccfM7B5xx8zsHnXiL4HKcNpxGK2uahNL6+bkBjBJHkEMsNLe1PPUMf
# DATA Q28w2Lu3M1jgO6kU7+qO7HUK5tnHMq35qYcPu7cH+UrGNX+39EkSjyiAj+g/8KHuGvPyo1v62HkWl9L0GfL1o1s/XDiRrgK4jc+a
# DATA FPXA7FDQoWrwk2YrOYVwd7B6zcFqd6D6JTlQva1e+PUetGa/ZOZKW8QRDXJamPtJ0sXZYo/9hOaYLZMkEMgane3rPp/9PJxR5L8v
# DATA WKt92UHyi1ZtX34uf6l++wbH5DM/rdEPj0SgDqWtZSdV5TAaM08iikKaDCMIwfDRWqlqfAJeud+YyCK6gfnz5dnJ8QJkkMnWzBo7
# DATA zxmhZwoPcNLrwTGtDzSL7iECl6rGr5g/fL6NiPhCNZEDuWFmnVyPWM11nGY1zzuDyhlUS9TosgrlBGucYM1Z7aiV9trlCNlwn66b
# DATA AVlSol3BGhj9ZJrsT8Jx3xIVvzbdtAsAWNK4/EMlQ2ONXltqFosxgEAuULBYjf16MB+GY84ca8xfpnx7IarFH7K8t/SNVBuhkIKe
# DATA 7xKEi9+Crc4vGnnRM8pHLx1duHwwixa/O0png3Aq6uVHKnmHSOiYOvGeR/3dYHAZssUz1lSaau7MjDXA51rDxb43EOVpSHx3PRGh
# DATA 1+McDX8X+y6mPz6MJilLMWGlivn2IgvDbKNiGJMBPxtTg4wuWI26kXWicxY0FWcIHqwwQMTgvmCJ6DnWZDYtkyDzjkl6SGsFecMj
# DATA Y35Ib2NwlBkA0lZUN8tBmaI8Jgd2/VFN6ChTn5IBTU4cpSukpToALGpdKUuXCqpALC7lPYbAdzTyGLwy6lBBafmpnqIeUN4XjEJW
# DATA onpnLWmKhacjrZXEM6LJrN2GSD6XCzOJUU2SAeOLZRwQjaPJDEJens40o+Ol3JuRvMAsdodKN3Uz1OOLM/2wDAo3AXETkIUJSN7C
# DATA dFMQNwXJT0FWTiyuW0tT8TqYadEPxwwbDjHDsMWx00jp7mkpyDmxSEbtaHVIhT6KZDJj6TxObQFIjJWDQ/CTZoILmZd4lBY7o6ZM
# DATA fReVwkG0ROlxU7VNTu343lu8tJnFu32UzY6Yu9yexYOu0eJTkWFH46LbWB0etQD0Gr0tq/0MrMInZWEpC0j/mMGzzRVWEegzK4Z7
# DATA Nlmcld0rNHRbSclDwNV7zRYCWKXq82uyMUK93LrD9Kz2U68l3MNmhh/W4DHGUrNR97FtmShH7vztNEFVhxne5k+r7+wM4mGbI4oP
# DATA q++jjjnBpiy68035mN17R9J2bw5Trm1NWY23TU2MKGsMzVzpYjOwNHt1RjqznMNJ10xPefODTFRVPubzYQ7MxTupTXcgOwtkYjvj
# DATA 22ve06FJxny8TaZCObJ671HMrKZuxDAhaq1V8RIMk3Q6OFLwS/wEK9FIsfNajfC64tFUhsBI5DCxSzLtJ0pPNBTouRaPZaD4yEjN
# DATA UsvlabF2byspTA+WmbIO1UGtq83A+hYZ+CHNiQfsu48nHZouZlmIOSp1DEBx2R2dmuXAU0Ldwidqiw71ZA94lYBtY95bCbN9mLTx
# DATA CPV+kdRpKoqnqSyaKQoYl8VFZJfVSrbMr9ba/DJNTjLsR5D8pHaxH5msgjeB78nnkUFwSUaWvA9pzCx4rJIXkxF2pPxPCiJG3blQ
# DATA 4mS3irjDNGeehg3GuEXdi8gq0/FsmVGNtRmlejHJpnfgxxFzPh5ZtYpfTRXikGKZsiMmnAzU6qn2zcCJgG1wIbRqZaWLp9n4Gd6/
# DATA /aPMXxhhCRB78oWcC+AY93ncDiGpy+gKvula22SwRZt8DyA69GnU7oqU6KJArkxtsy9TcxNqncpIa+UtCtMjLO5pIhw9Qja/SA9z
# DATA footkgLjZc3Ir7OC+ZXNa9h7CRUxjZGD6IjdBFkdG9AvmYWjvLvi8KPZLTVB9sRlxhoyhHp4dljpRVS1KCrWFtSBcSInUXWUrBVx
# DATA QYFGOIk7S/MtPxDL3jp7IDZXJBvufZDoXXBaeZpNMLU7DU4RVZKKEq3zu3QaQ+xFcUBkLLFxNAWa10aJ/V8CEvOO/3D8pcdYL9C/
# DATA /nzyX46/PP7z8deLGLH/5/ir42+Kx38CAOzkVwCQ/RtwYSe/pOv/evwt/f07+vu7498ff+ed/FpCR9BfAzr25fGfTn5z/M3Jr+nf
# DATA 3+JNYJHRmymMLymELzWY7M/HXzqa2HNAgR7Jyg/28XSUSn1GgR5HyZj5jQxY56Gd2p4YiN0EyufsbcRAY7mklRgu34U+OhNW5zdQ
# DATA DxKLhDw7j9dSxd6GucTs9tGRw4nZPhTVEVw1TSxfIJeLEYtH1hrum7qW6l8WWWKjKQ4Bmj4WX2WkiyYXyRMLp4Io6IcpDaewYMnS
# DATA TXo9hxPbtNQunCn2IBx0sOoYyQLYUQaoDoe8056XQAa8TuL1MJXwmAvHcn9mlQMk3eEw4skvxhJeR4x/HjF9w+vG0XQJRuzUSrfa
# DATA Osm1petjiJ2aAscRc6P7RYzumie29aD+UiyKXNWAfsHj+caLIVuN5lc0mEuNtPMg2251/U3nMlBidlrFMax2cPQTeg6LD/mEIgUm
# DATA lrqwsEi0JunvgsE+GKdCVeKkTcP0qdqrggjEI5wcwzE+lSWbocQAMJKh+gC8LgVr6mZkJ6k2Mqx3tE0A+FSCjXawCbC2FZOBsMQu
# DATA mEF3IZ4usweUNcDgI9gBWL1Kn1JgJh4xnONcm6h+DbBLG3vIZtNJLGWWjDrRZJQ6jpjjiDmO2CVzxDYaaTY8gbGhcXxlRv7ZfI8X
# DATA YOI7mpijiTmamKOJOZqYo4k5mpijiTmamKOJOZqYo4k5mpijiTmamKOJOZqYo4k5mpijiTmamKOJOZqYo4k5mpijiTmamKOJ3Rya
# DATA WCeoLJKuNqWJ9Xq1qPkc0cTsZedtMWJ+UPWqrcanxWq56FP+NKpFP6gPijVgtfxPfb9aDDy/VvH8csVrVIoND3fhDr8JDFg+67q9
# DATA VqvRWyCMAfBVK7e8Cr2j1vBqrWKLLlS8Zh1BBl4AjJfnI+wWXldt5YMN6s1us7cEzFUtW2CuSiswYC6/nK8P7VqjFi0JIKhZAVQt
# DATA sldzsUrUlpHBKo1tn7fypVpteFXKh0rgNYv0l+8PKzWf8shD5pY5i1cnxC5FurMWBP2g0ZwjnZkHFkhn9TNwyrhlGE4ZNzKLU0b1
# DATA qNEIN+CUhb1qjlPWq3QbnbrFKWvVe42MU9ZtdmrtWsYpqzTr1Xrj0jll42h6KqUM44u+bwPMl+Uoq7KbrNTk5TEMabuLJDATssac
# DATA 5Wa6teD7XkB/KgE7HXNoLslRCUFFeDOnmkqVcaxVzHR37u2VGvsC2Y03Z9uI52kNwkunq5CL35ohPHebdoE5ZJdDdjlkl0N2OWSX
# DATA Q3Y5ZJdDdjlkl0N2OWSXQ3a9ZMguZXFYHK5ueJTuvR9O+6XeIKGJDcy+j27hMBal/gcwae6oa3w+ChflK02zYKhSq2Hr86Nb98c0
# DATA wXsGF2U0OKLcuI2gb1Ou9GYiF8bHw3qWzpU6a8WrSCBlAamlD3OF6nAWNMgQpBy7CfmQNg6omDNYovfnKFvu2PG2x47dceMX9bjx
# DATA WfBaN+AYMrvvtL9rPWVLBKxMvJceVV7C17oph5efqzN8lwHcyh+3vmDS1lxlOCtiy3KkZofIVU5nWBDIM4qAvFJd4ezqV++9xRN8
# DATA 1pXTOnRcfSAUOlJ6c3IQ1lSfw5CeaCeHOO0c7c8GkO/TsnNDyIkmPajhd2cTrqDhZKil79WZeH63jsB9sq1jMn5526yOgqaEUfb0
# DATA sEjaZi3OKfxEHm9OEcsES60DThv07Lgt4ERlO8KLu2STzSZtIzz5khz1tMJwdpWzq9aItdmVy+m6OF2XbQ2qNbity9F7+ZtRcoju
# DATA XxQH2uG+aKxBckMNbP7Vy4ldAF2LVyDUDhB9LacNzxN9uvrjEfQWIiXDYtxi3s7T/d05EtCI14Ey0I4KwnRT+nsOh0SJpi4ZejLD
# DATA mOVtyyX02dSzyJYcMY6wlzP7cYWcvfghAPSxBVvG2OJKg/3OqfHVz2f9qr6QQbia5WVxtmOM7Tp2lNdEmD0lTGmCuzrTsUFGnRJX
# DATA 9aiJqv6ew4Wtjae/JpZzBCW1voTWqpwuokbOVd2iJKFS3XtN9pqqeKo1RlvLN7skvUt8ICmg8VcxW+9IEOejQFnMJqt928JHSp9e
# DATA IV5CNHujD/gmXE92A+YGzVop0bNYVFx4uEOPo11Qn86oF4JWeTrb34/YAw1gBK9MqA4imQBjAagSq0pjFOZARwBUDDSNSxho7BtX
# DATA 7Q4CKmTKz9gfT0UDPRgoBIf7hhELBSoYp6mM5N24x9IpU9EfYmVnT23ljUx8RI4e0kQcjSXqRJkkEcsqw9OIyHjhmOocBrhN2U4v
# DATA iLGbG8GcuevM3ZXm7oJp4yxeZ/GuNmFviMLhA1bfg2ZxD4NMPGIZs+V8J82XzaQAJ9EwZkRHYZXq3lvCFFwYbljYbH8Wd4EzzAZG
# DATA Co3aa3cGACEPb/MmcB6asCBwaO6jcd0wTbXviYf6HzMnAOPZJKGhI5zqMZft8CE18BlMKGUHhPuTSOMrF4dMpX9IIXVpqDbJgatq
# DATA YeBkaUCIy7DnKGJNOC+cokJThO/a1HZNhoye8fYovCMG1IByfcWMQCTekgPe36QYnJqfO9YML2zkFFDIs2jSibHfMQdBlQzngmHR
# DATA PkuoUHnJSt7b4GxxN8reNIZ29WFz8V0MMAGxEu6696Ip97OcDJg24XTO34aDayayHh9uAPtkXRrvazlK09/rRH6IWZtm76i+HyqT
# DATA BdHc02AiPIL1RyroQVpgOkZqqJ3a6BIz6QMEhp7yCCaY2mjJI8uEh6Q2LO2oG3dCKUGFz0RWLtR0C3MWPaMxb3C0LpUf8JFiY34x
# DATA vkSn8z7v9FSHRGaTAjzJrDA+1MXP00dFyokBP1Hm6whKfEr802KkcZLySpUl73EUPWVKCNyyzPNAXvKtqlpoxcocX4b9p8INgdoi
# DATA HMTaURymPKkN90dJGqcLZA42xE7T+X6SUMfE+Zl1QdxqtiZFs09bj0EXwom23NyqMcC9zU7sSyBDv4/qq/fBUHMNUXVF/11PUy6B
# DATA Ev0g5yxHm6XyFrrsJZCi34unPCubULcFIUiBQipmDfecIjB5CbDohwN5JzpITm3WuHia1b0EUPR96oB0i0cv1TX6ulyk8BZNuhfM
# DATA Tn7R528WF4eemqY2Fue/AoJz/O3xlye/Ov725B+Pv/JOvgCihr5+RZe/PvntIhnnnxl18y8MtcnfffxHpuR49NMvj393/NXJP6hQ
# DATA /mdwcejadyd/iyfoVb+lX/5ML/yjd/J3OdKOBdNxaJzngCzMYDajXSuMLHh+gfQoyDZU4QL3uNs6BJT7UFlU+xErBj+Fw1lwwlPN
# DATA SmTIKA+iYAjuD9YTcN6Lwh6/xeFvcnNMbu9XTb+xCuPy0DeStKxb5LrT43nY/K0YOcyNPNWb9I+m/eFF4m54ky1Ne/qo8V2eEQC5
# DATA x1sxcbvD3pxaYhfOu8EkN2ljjsn1THussVNETYe5fxmEk6Famsomn3EqruiFPdSin862rcwlqLSoF8O0jkwXOLgX8Dfr699q4yNr
# DATA R9eFvVkfc0e8cYP2FoO2BttsN1a/HL7gqxmnL3KY3miU3nyQvvwxWqqfSbQZkK+uLVwGqcakRwjJ6XxC9P6LbBMD2xP9ZKhhMFaZ
# DATA yEyXBjQMdmGXE8oUdEOkSBVjuZPMJsKmyMZXnXA5yk4vQV5x8Jtxa9QUPzcGh8a5rkdvM26ndGN3Noj0lkhewoJX0UvHUSeO0oKJ
# DATA f8YuVo7WQSyu14g627AXTY9yrkCVDsbpMiaaUcAdSVQ+QQ5Q4wA1DlBz8YCa0weOjeYcm9ivV2N/n8X8Pq/17WA0DkbjYDQORuNg
# DATA NA5G42A0DkbjYDQORuNgNA5G42A0DkbjYDQORuNgNA5G42A0DkbjYDQORuNgNA5G42A0DkbjYDQORnNzYDTVWlTtnhVG4/eC5wpG
# DATA Y5abtyXRVCtNr1or9xk/U6l5fq36TjWo5LOj02uWg0X+SY0SUK01fuJXqvP8k1rQqTWX8U+4lPLBVFstr1Kr/Ee/VfEqlTL9aXgt
# DATA /1M/aHpNz29UPD/w6V1Vr9Kqflrx60W/SmUIYk6t6NfpliJ9o5tqdJNPD9T+Y6VFj1a8KoVQbX7qw4tc82p0T7WeS1ctarbq5UVA
# DATA jESoSCZ80febQ79G+YIX1cvA88yltdPqtsLOsrQq9AyVYkzmh2LX1MpBxq6ptcpWBa7Jl6Mltbnbieqd3hnYMVyRDTuG24TFjqlV
# DATA GmFQPZUd0+51e/UcO4bi0+y0LXZMtd7igIQdQ51EK4wsdkwQtKu1S2fHDKgVnAqPgdPo8+xWQ3mxOC4qdYuOPXbuVejf5vdtc7vB
# DATA 5kMW5OlIGps3w5vtZG/xslgY11VpyfopWVgeliq9uvzJheYpi8YAZXgUNb1/jlwjRTyXYgoTlpEXyB/jGpVkN2Fc2f4c31rjUUE0
# DATA KMN8+qP+1RYmW688IK6k1WxQlvmsy8+xl2bEyoAc1MZBbRzUxkFtHNTGQW0c1MZBbRzUxkFtHNTGQW1eMqiNNgi1tM+t3dfXjWYM
# DATA v9G9Pp+6UI8V0Acu7Vo9lTKrUu3di3Xvtccm8e5dtPOPbj3I1LxwWMWScxlRDitNF0xf88wac/LBnRt254atky/u9LA7PXza6eGV
# DATA WpOXcqr4DdRcKM1lgZuTxdeqP3EBeunQmsObD6PoKZ9wlDZ7Rq25bGy5OLW5KBooVe62rJJQhmj1QeXovgTZOX3eWIHbxlSq3Qm0
# DATA 5zyaI0WDo0vQnHt3hEPNU+lhU6WUDXu5lwlUX4L43BN2fak0kgmienOqEzR2FKF+3b0E3blHcpQYPkAy5VSSDVzgUsqVtec+wFnr
# DATA 0AjQoeXJCAeThcxL7IWaTaILVp9THhgjHZ9pMuaUAbLDrToh5tQsZRi6gGmuB7Ek6jNReJGAh4Tq3GF97o1Kmbpmd3KkMzpDNYSD
# DATA Q3ALhxFLyOMWLFSRoTEYlLz34p5pDgXgHgaLbVGpqI4QlYnXpx8nERasBkfyJHcvh2Eq0dFEIaVWy3VQVN7R2ODNFe1qmlRgif1A
# DATA BUCtg6Ip9aUP3+BEnYiHTiY92qMhZZVkgM4VfdyfuskRTr7zNgMaT1gKgEbqeYmfuZHqUYTjgOoUt0xa5Q4Zd06XjX/OTx475KSz
# DATA 3zP73VnsL5zFvi1S8hp1gHgx3yxEr+dIvhWz/LmCo0D0fOTxXt41EMkrlg+68XIal8GHzESOLhoOactBnZUMaW1S0NOmRzhWZaqD
# DATA TPxYOEUJT1XmChK7GqQU1e5GEBvfmMjDoAFgC52GNt73BrNhPEpmNEU0NtGIKnkCEZtxNBhA2h1jaF8prpP9NSp5P2qL3D4ZJth0
# DATA DS2lPpmkCnPAPBv9djsab8NA47s4MToWH8AuoiAodlR5qdZYZhebfHx+JOJtCEcptNTDlCXUpYVojechJKwn697Pbmgv9+63pQWl
# DATA ZF6mvBRd8t5P0qm2/0RciNk/OtZ3kUHSvsBegvIN9dewDSBsT90IVXWWDZmPyYsuEmP1DM5Wc7aaPTI4Z+vL62xdzZy8TgnH93mx
# DATA UtdnJcDGR68tKCWk9RiOcADtNmk/mfOmwG4EBkyyE007Dkvew0wMEKdwRKXNoH24DNlpEFr6gezTZN9BL+54KU33O8az0uatZJlm
# DATA oGgubqgBySkWx0fW+GWtDzEZhZOJ5gnx4RK8B16fJUaiOuO4SLtU69yopPxJ+cmUJ0v/mAERzRXOcWBHIg5Hnlbup2QwsFKwlABp
# DATA Fs+5msjn12RLgHq5dYfpKO2nXku4w8zcd1h9xog5GOil0Rj+0ERZc/O3k93ArSo5XH3PPps9jMziT6vvbLOdxhrZE7FS9J13JFVZ
# DATA Psh4rL2FsgJt+/kwNKxxFa61GS3PZzjpGic8L/iLO17loJUDcyAp3hlsWr8spXMVmsw4J+6bBMzHWPJyzAbbA4g4xhMImaLeZ2Yr
# DATA 7LWi0uQsiMRoETMzrUFKw9gw6Ubsx5/CnoXhpy04QSnZzkQ4II1UZ8RCQ9rInno/pwG3ZPtXN/SlemabHFsa+aSYrNESZgC8Yrmb
# DATA GxE9Yzld523ZrYonq3xbltDj1SWkq7EU0uMx+2DzJUTNmDsS8bgD+wKtzD7ZP+IGDT2p68rqt9iBZg0Ez8sqiEitJlAfxZQDpYsd
# DATA jMpKOX/Z2Cm4+QXzcNOCeRhOBiwqGw6GumAeJz2GsY5oVGPN1ENM8mgE3c/PzUre/YMkxsyY8t649Qu265tLZUz9CyZnXTVLxPTw
# DATA 3OVhR/zKyiPre7csj79eXR66F5fy+GsyWBY6slmnMxuwmiwWAdVJQtU49GRVsfSol+KVBJzHpiGj5L1DreuoQEVIZkgSD0TleMi9
# DATA WDIcivwzGRdDYYnRTzFy0KwXn7+gshTd/GJ6tGkxPZq12/P92RssYq16s2j0SXKU9WBajKvkfRjTdLc7o45+X5aijHyyXhXKLDww
# DATA tSmvOuFM6HjnLgs72je/E3tr007sjXjS5R0DIziAqHGMrMbTF8Xr/mwYd4tYKGSJcVUePOqkbNhDWmgKy/zDUHOps3V+m7eHEja9
# DATA HYVExpPaNgEtZLiHzl1Oiwk6U2nl7T/Zxmjbf+aK5P29DxK94VBrcIvJLxY3L/0z1DKkGQuyQ5eyWji9HCbac+3xylhoaT+Jcii0
# DATA /+P4X05+ffy7k9+AVQaMGX3+5fFXx/96/C39/TvGo/3RY9jZ18d/OvnNIhjtvzJG7cvjP9Gzv/foLw7w+OsChXj8B/rG6DP633fH
# DATA X5mX2CQ1uunPx1/hk+Ko/SuoaHi/vPe74387+UdHRXsOoNxmmwNveU2mhxq7asjcEC8W8mqBZ0a8zSqCiadZAICGwp3AMjLUAQic
# DATA AR3oGHQDRXSlejyZ8p4xPNeTJSzjFICnYy05DcryaApi5zt8mu3r4y7iqulp8wVyeQg1Gi3CQbKfIb54hyG/fJ7DfacXZ930W/HU
# DATA wndcHEMNprQ6t4EamsgIztng8Gmnl9aF89PeFwy41ybjAju6aN7fp3HHTC8L2shKExyGQkbCkEUy0d2pPa2Y3yjS+DOopERZ58Q6
# DATA XwWyqWQ5chKxZ5EJs/qYwJCKSPAaGKymC2y19fVytREz18quC7C2PvoOsObG/wse/zWE7QzD/kuxvHc1Q/6Fj/gbDfhbjPeXP9xL
# DATA Rcwn3YzyN6v5XAa3LZ9wHiQ5Qwx0zKS6fYSQCnKGcTKTV0lcpwJ0SochFr7M0psn/VI7SuHSiiZYmuRE00CdHVtQ0evGPcN2o2Qf
# DATA eYpksiGzbaLMNd5WgyMrZFCwXyLqPMXYpNBkXMeEe8WnhnknkNDm4pT3UKVToXHx0myUTsVUQL5klsNdRTEDPWs6oxCG4WjWw+eJ
# DATA bSQozyv8BGzTTI6Kycgh2xyyzSHbLhHZtsHostFEZxOT+Art+rOY9ee16h24zYHbHLjNgdscuM2B2xy4zYHbHLjNgdscuM2B2xy4
# DATA zYHbHLjNgdscuM2B2xy4zYHbHLjNgdscuM2B2xy4zYHbHLjNgdtuDLjND6qdavms4LagV496zxG4Lb/mvC29jWxVr1prfloPitW6
# DATA 16wW/WplQP9UKl4z8Pwy/VL1/Ap9qhcr1UG95QV1r1X2Ko1PqzW66lUDr1Z5x/dbnxabxWrDq/jFYC5Lo1av0m3PQc/8Rq1erS2D
# DATA nrUWS65S9mrloB80KgfV+jv0Nf8CE1aewlahFFTqgdfwi35zWKw1vFrTa5SLfoO+1Lxa3as36cvGEfOrCzELfEDiGp8Wq1SoReRF
# DATA /X0KALEdVOlCjhbHOznzL4t6jfoKzJ2qwJ14wifsnkmlr2ToN7/BIDlWNajnW4AJlgKAYePJ02VkrScPN5v5at/r8Xfd/7IcKou/
# DATA VptUbyiMLbFx3Iw0Nk5apIWNi4JmLQjy2Di6qVap57BxcyA5wca1uq0MG1fr1IOgkWHjup1Ou5dh41rdaqscXTo2Du3vdGxcVRsF
# DATA YhLoZ1bw45DMOf9i8H2vRn+q9KcefN8OYo4X9+6QphLTArYCI77eB6zYQV/tmNvTpKBcvjvvzBN3T6F5cFjgVbIVK2IqGoBXjT/b
# DATA dKmgVLPywqtO8sF4ej9FziAx8yXsqtYuPu3lzDPtVCZV6I8faJOffUXxlCysTg5kp33Y1C9XFvBz5dV8OZP7BTsH1pgipySQrQTH
# DATA kXMcOceRcxw5x5FzHDnHkXMcOceRcxw5x5FzHLmXjCOnLI58BxCPKPw92Hsf3ZI2Rwm/Ld+hCMPZwCbmR7eehBOo0PIjntyM5nWb
# DATA L1C1eAub6Xb83duUG51h6SP6b3TfOiX+5o/zx/D44ffDab/EM/QdDucHfilACNnxviWHxjPlW0hxmW5fo+ayYyvuELU7RL3JIWr7
# DATA aJM7S+3OUq/RS77eM9ZyNLigz/ouOWn9yJwLlDpSyCurmUO9cmBVCbLwWWLY0YdKh1lO8kassp8dnhyHR5hMy+FJaK2MrJOTG2sg
# DATA vyWqx21hRHVBoMKrQ9OhoyNwuseb6B53wnQWKtk0fFp9J7pUylrc+qF8XH0vdbDdJOGM/pF8fB4UkLO82FIE8cFqEUSdqyKCSEbZ
# DATA 5KgLHaJwdBCmmQIiTk5S84KCeCdht8lsPMa5Z2w0wGE0byKykCnwHHKYnb1g1NSikketOsbR4TkdHR4Pu5OjgheF6RE3lPPrHs6l
# DATA 4cokKq36d3GKoaYmK51q2A6TGczIrGw6s7RPNTdikVycQZcj1KHIVbOZkxkRsCphlwiGAQXVB/cOXUSmTK30HPh4+Az1A/7Stmae
# DATA nEudOkvAc1AwH25cMI+oqhfhVjmCBrilHMoHmwtUIuOIWw83G91AGCSDgqP+CA1H64biHCEUq6AYHo3ZNkSGW2oaIjiAtS0Z3+JB
# DATA P5mx9Oj59V1zSbmyUjpz5/bepp3b+zF2zkDDYzaxlJFpgkJzPuwKnCZj3XR68WQIcdLZ2FMFk0xYgo1/FfWSQ0rUJGlLdzeJ8JV1
# DATA w2ajPhlVUDewZTzOUyS5mF9ZiViD5JZF8mR1kZjhVsrkySSMB6KXEpJZYwqFvk9hnMB+SySHuzTtgZGHqmlomJNQNQelWQ2YsFaa
# DATA yZQkMrE3EWEZHIna27kLJh/9m99WHm/aVj6UOSlNUOMxVWFTMKjdsJxp6i5bhGBY8zDO01GoeoxTHu8xzQePFhtzFTIrFc1wJRI+
# DATA ZVFrlC48p+cuirkYv7xaxy+CnIh+3Hm3nHdrE++WXcWcd8t5tzb2Yq10gl2Od4uFtwwAL/T2k0RE8bRv68bq167zfeFIg2d7wBac
# DATA WkI3xYYRtQ9ZX8t5m9TyDKOZRth/zxNVtVC60xnuKreXbpgyKUUpSqjmedOVZVeM66fCu2sn6LnRiw1jNpAqvK16GPKWV72RNxrz
# DATA 1uuSv9pBxitIqOWJKtexUS3L+8nUjSZm+sEF15SvCL2we7qver7XGa72Y/mlgB0IFFgcTejuUpC7f8GXpSws4yiUTTcUxJtavnCu
# DATA l7XMJJQfRYEPF+lUye4r23TJLkkTj8U8G9N4OJUN6XckiHMaQGKkYDCy2putZvlkIu5XIcaiH1hQiR6wXuNIe2kLMmNgG469IuF+
# DATA GMuuK2yJF4wUzR5KnoHcZfW05HGhFXjws4AsLF6ZBQm9ylRbx3gdrKlxPBKMFcIki9hIEGJBkRXUcGgMko7tI2meIswXQoHSXkVM
# DATA Z/vg1/JOgWwNU01bR1qCkvUqM9nJGVuoR57ZLqD3xI3ZhtF4WWT1C294ZkONMz2d6bmJ6elszRfX1lxpHd5AtWo+0WFOFyyaYQPL
# DATA DH0bZifHChTySSTLhKm2QrOHWHaJO9+bp2598yVf+W85p3PvNepB5xuWPhaIcM0Rrqac8LPOLMqFcMDf5kW454/rSTPtJJgsyLuO
# DATA Rh0xv43+1b0fLZz24x18VIgL4ubWU/yF07KBsHh2bEXbY3Nw8MPwiKcv0HM2htkDXrKTydHILArCn7hPIY2PZHlR5k6gEY7DA567
# DATA lLxHvJw11RaUukfZZ6iVcBmLM44Nnvm1rhDr4WSlaVrHRpVgvjK9+Ww8QKhp/Axb12UZUqr3lcM9rtx4yjBlVKEOosH+jLoLG1b2
# DATA zye/PvkVY8lAEPuaP/8J6DLGhv0eRDH8cvLrRUrZ/2p+/OXxN8dfA0X2b3zh9ye/Pv4TLhW84z8cf8kosl/hO27g1538Pf0BiOx3
# DATA 9DqAzL6mn79klNk3FMC3+O3kCwrmG8DKTr7wKIwv6cLf4yLQaI5d9lxYh0gbT73gD2G5cl17XwWRNJw8xSpfOIoKcHvQrHTCc8dx
# DATA KNMfDDI0Q8VRaV5Dgl6GNxtxYKxNPosHzEalFh3ybk6aWIZTgaRG2KpPndlaapnApCMZKB20zLYVrQ7jqtFlc6VyeeSybiznMFNz
# DATA 5w/VFa6oC/QyjHvmTqp0UhMnFwwv43l+nPIGBDQH3hmmo+oIZpuV2oVTzHRn04v5uXAgTqW004+6M9kmMhB2PCQ/GOTMvZjHaq+e
# DATA HxSH8Qi2djigyo19JHe1p5fRGWKFTSIKWEAK8QhdsJiByjKSNjkw+OZNq+ZqEyff1K4LX7Y28o5e5iyAC7MANLds+4H/pXAQXeWg
# DATA f9Fj/kZD/pYj/qUP+FIfc4m36WU3ovlcBrcsl2Ivkjl6Kh4ppnB7SS+/b4+zYdqnWO7zugkaXYx9msYyYsTRMBxzwuW16KPk3ADV
# DATA TlCXsNSikUmyX5NHXKn3nhFnSzfElnHOqUrhUXbM8DoZ8AEEEXfZoTYMqAhSxNLr4sAPXv50lBzK6Yiu2lwKbNQ44qLuJ7MJ2F/M
# DATA oIrb8QBZBeuOQSs0HjFuCsaCaCAwnsucIVAgp1GyHD7lOGaOY+Y4ZpfIMdtwpNloyrOBfXx1Jv5ZLPxzGvgOZOZAZg5k5kBmDmTm
# DATA QGYOZOZAZg5k5kBmDmTmQGYOZOZAZg5k5kBmDmTmQGYOZOZAZg5k5kBmDmTmQGYOZOZAZg5k5kBmNwZkVmnWgkblrCCzXi/slZ8j
# DATA kFluxXlbjlmd8qRc69frzYNqq/ZOfR5BVonqnd5iTpZ9yspaP2g2+HMVkDH1uUYZy5+bTc+nHK7WykO/WS7Sv+qzrz/PQb0o57u9
# DATA yjKoV6W5EIVKQFEoVz71G2XP94Fg8yp+eerDbdw8DR/WCMJGZ+mbgvoCDs1vBOCSedVKsVXz/HoNEDQ/oIzzq0x+q7VOeV2nWm8v
# DATA p5VZELUipgMhBPqlRnutJSAziksGMqNIGZCZ4NiyFlCr9hqVjfO3vuRVlXIje1XV9y/xVVUhssmrKvXGJb4qqNipapYv8VV1RtHp
# DATA VFUvOAO3gspxl6ahctI7WlC5WqVebXbzULl5hNxSqFzkR41ukEHlgm49alYNVK5T70QdCypXpfc265cOlZPdhUVZZtDDXJVnEJ5e
# DATA nTK2S1PMP/uZeSjc2xF15nFYWKS/1ZbR3+D/bBwcFuri/1QhD8PNIG+lxjq3pp6eZYHOL5DY5r0unwXPpiqZXDgsbrHC9fVX7SZ1
# DATA YN2802s7O8xjdy2WqlaD4aysWmPPLcQ5Py26ROvQMeYcY84x5hxjzjHmHGPOMeYcY84x5hxjzjHmHGPuJWPMoS7EU5rhT0JosVMF
# DATA u2uwc3v3PjNzknG6x/VEeik+v4yrH1stXxr+3j3T7OPezl/wo6rh7n6muHRauQhiqHLmixFHY+6qxbi8+7m8ujuTtec9O6AfCO4O
# DATA lzIEHnPpZEnHvrfo7/7AD277AaKjQ7snAbRnNF9EoZqYsdwsK9COoqibgnennwEkT2QIUqO91IsOpQMZy6k8EfuiS3yCMZccZDRO
# DATA Me5ps36CF0tWyeLTDk/odkuy+LCzExYOCjEVQnhbGdoHuz/YialplF+vl1/1dwtlbPriVo/1p73h3r2d4b09v1Yrv/7RrQ+oSvIR
# DATA Sw4VGaQMH86n3iChOevwTr28+/1KbZdmYF3Ws9qpFD66Vcbd/Jh+Zvh9unHxprtZzZEsRw3YSTnWqurAebTH8dtB6hk1+O9f/BMy
# DATA Nr2LK7f3lhXmTvxavhBf94NXyzo3OdS7n++WPkniET3L4EKJtPp4e8kre/EoTvtKFNUPdGHitKw4XASA+OMRVCYEB4DnGXq4M1dh
# DATA irpW7NrVghoP1yOTLbsUybtc4FQSRT2roOdfX2cycstD48nC+QzjIBlD6tCxVs7Q4hY6ZM1W1JXOzLsocH0eujR9hn7GiqOE/ViH
# DATA qR+iARdhGUyjPojmlCKcUsR6pQjrmKLTi3B6EVvrRazUKb0UHYmHs2nWAHjXltb0lJHdiErcRBmjq9CxF2NFZNwnYsXMKdfjUqZb
# DATA r+83nZe5YITey61X1YK5Eq5foUevBlxWpJ/iZDnzkIyw944aeU9T0jfBmChlVzIl/Vp5mZR+1ZbSb1TKtpa+H6yW0rcMGkSfI04T
# DATA E5pVcbXKy+nnbrbyzQ5iQS2fY3avWtb2x2pd/RrHsxacfmedw6wvCXNBe18fYKR080HEe8ooFmYQWg7dKr+onMmYUJg0cJry5aYd
# DATA H/OZkCun97PxjIdCmYDcsy7PFcjFvPYRxk1u8fZbs6uX81I5+OjRQDuhbiL35vxPGd4zK5eVdATpyRQm4PlFIrwH/55I3ShjRVvy
# DATA tnKG0Zjp0oTOsvtznTybQRD+yN2iBHipCrP2DCRnWE+D4QYs5qAZBKs0aPKiMzYVbJH/tZwTJhmYmz9gJNQrFOzb0kOQDQE7lW/w
# DATA /Itb5C0MNy9x85JT5iU5+9NNTdzU5PQZx7VK3GGMRwXXkUDmDDKVu7fMRESAB6z5ZNoalV6YssgVBKdYc8yIUBVEOW0YiuPSCKFp
# DATA sYb5ycUcegHbbGzst/BobQNM+JofivBcJIRZuErRvikxVKFTM6VhRhdlT/rpDNHc599m6RGNuSNmelECpbMoKAiRTI/0QMtAeu4u
# DATA 0qc60HE/mSb7k3DMQ/U4giGt5H3jCUuPSRLzw940ZKzy+8lElHXVWDcPNxVEsmX5SWrFHLFwaNyRoW87VBhkbBNUHZv47rE6dQgU
# DATA OfTh7gs/TbAS/dDGi8JDDsIAS63Bt7cu9nGXrbq1kZ83HiUFBikgEOHUEISh4j81oOcOC8Ip/IXWJM6U9YRlm9feU8XSRpctfAKr
# DATA 1w6l/q5J033ssB8lILfOJ0vMhDw3dkFV0VRkMgsfwr2v3ox8JbOtD4KvQjZIFvAPAPYi8lhL7rBsG4yaAirRSJIC5h28t8ksVfmh
# DATA Ao4pH+4fJHGXJalZpQ0ABclSGqASJsYOIbU25pNuvDtl+ZSeY/03QhNRDnCZlOk4Y0E9J1yd9GQWBh264TDpSuNG4fFlU1aePjyX
# DATA 9Hrwqeuy0xrWUoYFbzxrk4ViPcf6c9wIwy4sIG/CdVgqK41dDC/mV3ogsdOgQ5Z2Sm1yXRIfAw2u4F5TDCJWEkEokxdSzxBD24u6
# DATA O0rrmJ7vzQaDI8VbUTFlN07KFVXSPcyRCllZUPqEw36i1BGpg8ROUCriSR/tUAoMffw8olYM0xfPnna0MGdLb6wG7UznF9p03pYV
# DATA ds3q0Pae//WwsCcYCTTsko0qqe/raWE3R036uZBUPY0gke371yyvi4SK5RWyL5opNq84vhQpptxvrOaNQuVdaGQESY1IxaxJBrY7
# DATA NBrrTuzeB6xdIlwxmqqwPrFMmuh99DvueSvOLGf0HpDMHsEuFxoZ1ZvsXpmZwKaV3ekJLLwYUmRH6qY7yWBV8xR7GXYuqi9PLcJl
# DATA Dsa1mBC4Yg3JeUF/HBYYyxCPJ6jRaWSamSg4h2a6KttsyLAf4i6yc3PeVrK5IVpsa6Gzpc1TSMmpGYuSawN3YZ1twdZ70ay8DGt2
# DATA GLWV+LVNNftfjr86/pfiyd8ef8eUsa+Pvz3+PdPF6NPJfz754vhLmzB28mtcWQSc/Z+4fPw7evgrRpR95dGXL+ni13T5W5DJjn/n
# DATA 8T1/YMbZP8h9J79VILMvQVKjF/ya/v2tAplxfL5EnE7+Dgw05p39/vg7+oHu/6Njmz0vtqw0cjQ8Lb7OS1aGvIl1IJrDibo4T94S
# DATA Cm6KVo84Uiv/MVQWmSEv3qPkgL084STzKlkkRDSPtSizd+aj4XBmtk2bdRRXTTNbUjCXRzQTn0q68HJ1ff522UFg7n4UpTQCdWTA
# DATA 5kK6YLSZuJdEzx+uFVn4Y2qBA5ttVHgXzjW771l659nMwNQAXjSGkM5swBSO9hH+xmkK5Z4D9UQiKHbOg4c/pvtF07ygORV6v4uB
# DATA mLD9cwB4sUcXBws8sw1r5mobZ7HZXRfdbMOkOM6ZswbOag1orNnZjICXwql1hQbAZYz/Gw3/243+Vzj4S/1cyAkLdXYtLegyyGYL
# DATA iWS6GWVVuhgtMM5kWdmj6oma+qqAngreO0+ePHxcUAdL1cowlwzvGZ2Q/cArO5wMjNBwSmQ0pYkqS+150Hmqx9xN8WamKniU11AG
# DATA yxsASFncAeYsMwLygLPxJOrCN5I3CmxjoMDNFJ2FBwNj1FHmAVsF4FCJeSjIKY5/Sq/J6GbsVEmPUj5Kqe5pO76Z45s5vtml8s02
# DATA G2s2mvhsZSBfrcV/FoP/wux9hz1z2DOHPXPYM4c9c9gzhz1z2DOHPXPYM4c9c9gzhz1z2DOHPXPYM4c9c9gzhz1z2DOHPXPYM4c9
# DATA c9gzhz1z2DOHPXPYs5uDPWvVWvX6WbFn1V6j136OsGcL688boc84c1XmMSVMaFu1Su6wmF+v5HO9KiwnyfZmLuO6zSiIenP4pmoz
# DATA CATVNY9vqkkWW/GQd0s8hH2VxaM6f2itkkWjNo+tW8YLq1u8ML/VNAyqHCHtr2rdpt+oLtacZo2qTrMvdc5KXlhvtzrhUn7auuRV
# DATA hJR2ScmrWDSvjZNHD11Y8qrC+Lqk5FXV01sljx46V/KqlcqNaCTVavPyGkm17p+jkVSb5XM3Ejt5F95IcsnbupEgeedtJHbyLryR
# DATA 5JK3dSNB8s7bSAK/eSMaSVCtXV4joVico5EEjfq5G4mdvAtvJLnkbd1IkLzzNhI7eRfeSHLJ27qRIHlnayQ2sLXc9GpBcFCr96ut
# DATA 2kGxVh8W/Vbdq9UPqqcBVFc3grPQMNnSNTRMNpotGma1Xa80g7PQMMtR2PMtGma1HjVrhobZ7nS63Y5Fw/QD+flyaZhqM6/M7ixn
# DATA j1p2M3xMnrCTiW471Vq8xr5k20QuVMxfF++Z36qwuGTW5CWzUhNbZWTRLBeqWjBfG3KdV8/yj+lZ4PLNhtndNJvcn4TD3BrdaclV
# DATA zyxZnl+8Qa/UL+T54t2ZF3HVDkl5kS9FJK6AhUCw1LCI+lTVLr9c0Gq14IHZDt7JHqMlqWK34YLveXG70Erup6N1Olqno3U6Wqej
# DATA dTpap6N1Olqno3U6WqejdTpap6N1XgCtcxHNuR+3FUARq3MwPRUcUzOo6Modv1xrBo363dycRT3Gh4fxmEYckmE+G+PKbR9PVmp3
# DATA FRvzTXWMHfoBo2l/cGQ4V4xIpJhQvXoL+/t3KoxFfDt+Q5CK7+GcuZxSHg9mqQfBZk+9iJ9VUVr1/H2vEnzfvC0T2pF5KeXBQcSo
# DATA zh2Kww+wxr+7LCSbZWidM3WCME4QJicIs3jo2KnDOHWYs6vDrFRSvkzVGN1ZQw5C2guKi5UcsNGGd95YEjI3R8fsKoCGMlQy6EMG
# DATA Mlbh4KungAT1k7luPs0h2+BGWAoS9C2OIN9U1ncanOBqmqAZzsESVJ8RNguWjDEo6iR4O38Tv3EaENEKziTFvmZSE5yelsoWyRBr
# DATA Az0AvKJiEuy8f3p89XMmsuaCFdPNMn3DmGo7iNsphBIhOZLZLdR1jePotOqSBZKBJ7NLJuqN02JeXxPrlZA/0wXoKROPh6qQn3vo
# DATA 3zLSn7EQI9P7oWeiOiYsD24eXSOvA9uAizQc8hyAl2dYEEbNNTs0qWK1aIaaYG8kTW8K3mGfKh8Zh5P9yApN5W6vR31tezaBbwPP
# DATA 0eRqEkGhKZ5qgR/lr5aZR8qy3KzERFXqSAxk1sG061nJe5AM2S1GXV9BifWMukb/KRNdUpO5rjwRTpQuUmbLZJDZIcVrNmHfqhIf
# DATA 2oAa+KIpxTjmiZsIrJgIOJv/pbD5tyWd3BSlSHunxHrkydsxj5iilsjr0RCJG7FqD7WtYbSWfXJ98pLPl7raaerSc3s8LgN8siig
# DATA edHwk2U6pEsBKLmy01tipCIvA/y9BXtemwhL72BVz7V3vCGmtTE0tpT7VuQ/xlXGLDgIkIhofIZTKXNlbm6Cw3ycTbs1XvGdJ++/
# DATA V/AePH5cUOOwtBceFpSWOyCWMi8SocUxVEJDraTKSo1UCkb2M06zeYMG23EDj6cYttcQFR9LZyAb3tbDIu9bkVCVWKfoPpRAR0oe
# DATA lWPHCaKEdSPQ/KJRB4qgo4jip/RYC1R7qbr29TKbyLPmVVnXojnzHcgpUdeCs2JN62grmCIb3OqAYST+DIGRwuwX7Xs2oCdHShJT
# DATA xbLkPdScGsScV8d0RxZ6vTAezCbraJaPJBgsXK3iWb5EFrjdXzsb3NngS21wVUmcJ9554nPW3Urj/ebot3Odxkid4ZxDTzyFxgMv
# DATA vpo4xca9hAfJvPi4dqHP089mY+AES95PsEf8yCBa6I7urAMRmSHGYiNtbPztTDRme2djIfdMt0CaJ77ee00bfo9xzJsbNvQrUgXA
# DATA lhmH6gteu2OsxKn03tMJPoowN17VEWc92RuThMZgatj9pTf8WMb0HqjNK275ECYbUila3Cw2jVvv4J139PtlMJqPhjJUlQFnLB5+
# DATA U/feD9XmRK7BBQ/DSo/6/oTKjLGfVNWmXb5TjREFTwbjgpbaBucOmOK0L+F2VbRWxOP9cER1qmvbgiYy9zMJ/LnfJQq26WbsLyrR
# DATA SQTxbl480JbX6RH5STyZzqCozlLiVhxUAbOZx7WVJeW5T5kkAxOZH41ZUcXcQJU8mrJK+pgHT8qgwUBX9dSKzx1VUHdUpVvBpV+P
# DATA /X6s7bws78XkC7tDGvT1LCdj+2glcUVqT/vJbNDldinm7AiWHzaeY2ol6upSwCWP7UuygAfJ0ZCDIPscPOsQ4vCWDD1Y9J8kbR44
# DATA lcT8bMQsRBXSOiD4KDlUeuXadA6nfR39DycsZ0/13mNxE3F283qL9huz05mscQom1N5m9FLU2fE9+IEZqZmNCyQUIIv6dp4YgVQ/
# DATA goOdhvNopO/tKtZjtja4LjHviytapScU8Xz41Y17X3nWETG9npFxFfrRYKz6M1nwtPoilsGngTLJQRXGUfgUJSw9Juoe1iy70RAv
# DATA sGdYCqxAoch8kLHwaAX21EzZMTb43Kx/on7Gww0Z4i+Wbf/55x9//tHo1ivfe9H/o6yPBj9DhxGPZoCqjo8u/B1Yu6zXat9T68Zz
# DATA //rlIKh8r5z9972y7zfK9e955avIgBnaHL3+ey/nf3/5l3/5aCaEiA51IHGXxxlUilsp70UuMvYjqyDeg/fepV6DlzmpfSeDLi/h
# DATA 0wMlCusVkUoh23afD9vo75+Qfag/J+krPHqh0x/EbU9dfkhf9S0T82A6ayv/jL6CI1kYDvT3GZkur7zy4aP7Dx+++QgbqG/duvUK
# DATA n7F5RW2w7Mm+anY27dBkshu92ktv7fJuRpwMuQUG3x3qFe+A6nunM4hpBnPr7iuy1bqXlpAPcPM9Php1dvBQwbtF8/XmLWsH6i12
# DATA ChURejHLrVu7u9q/VIqexdMdf/fuK/P7PvNR43NkP1MP0Ruodzwc8ZuzgKIOcqvg/VRFZvm7Py684nneZ1M5RfKqz9sdCsPw2Ruz
# DATA HvY++vVqs1Z4Slbm43h/FA5evfX43bf/5t333rtVSKfdOHn1p7foOg0Ptwq3xvEY/6jvH3++q7JHbUyNJhMaen7xC71RNeUA7Qu8
# DATA WC4bX1dniewh3sud1tLPdzEWTBN1rELlv44GP/g6F9QRvwQHo/D6v5DDQ6U4fRz2onfJLtrHIQXcXkJ+PcBK9i7unLvmveaVl12+
# DATA x6dtlqZBX1FxPYQhs6PiO/9Guj87tTUflPf5K6jEr7xCU2i4KX/GdKOdeJSOaRT+mRQ6T/53X0URIwt4BR2XYAPwhxJbEymmUDu3
# DATA ird28cMgGu3Ig5SQwK/gGp6cRCXsJ+BtxDuTWz+9X/wfw+LPy8XWz0p3Xv0PxY9v38q/EP9NQkzlfoKEvYni37n17ugAp32snoSf
# DATA ubXLz6iBeI9bei4xuzoRcgtXlh2q+dOf4aQuxbTm/cDDhl71z/o4cLhe9KxDtm4qE0kVA9ibky56A/RHJd79sKPeiarzM+yv3tnd
# DATA zeVpSjGdhqMOqiI/XvBwesBkp7q6S9XO8zfKHTXVVRjTaKJip6/v6Xj+tPyx/KBvxJ5vuYkPJd56t0vFcks9Ho0O4kkyGqq94fZ9
# DATA NJ3rxft072ef78qVN0cHciTITup8JQiLPaoBH39Wr31ON5tY7OpKY2WN9fK57LF+2VWN5zyZhNPQcsCFv2KyLp1GPLJzIHvFYjHy
# DATA /QUcveVI3iI7D09LMHxhMn/hWbk8d2nvltqzItey9y1P1o9H6WyM4YpmF1Y0VaLwH5/2/BmlTHoK3jG4Q68peP7ufGKWt9affWw1
# DATA 249/QE/i1OppMdMZblcfes6KGWd5iYbHaNRVB1BNe50Nd1DIuKVEkw3q3vicH8oe6xCUPfw0Sr4S1Ddovm9a0VjWhP8Ka0twbHhD
# DATA xfH6YdJ5itM1+IcqHz04OeLpU0Hmyx2ujzjJgIJDpywwPTL9SypI7MCivlfR8mDLYE7L9D61SHRX6GdwSemZP3zQLBmK6WLaD7H/
# DATA Spqr6f32KLKjiC+KI0uZLqUnEWyXcHL0QxYWTCZHLGwXP9u7RS8ehZ0ZDpSbkRydN01Vu/rmLAOp1H6mrBjuVc0tu94d75Zd08wj
# DATA 2meeoDtJ0hIIYTs6nAKu/OhnHz760Qfv/SfvF/LtwaM37z/RX978Hx68V/DKCZAeJkxOHf3c63Jo2SuoezqUyFNzi8JhvjbKNTVQ
# DATA oh2WPqGC21FV5jY3zewlUzvhnNGKp7ZnWYklKrCdn+Zuw3+3ulxL0F3KU/hUFPcuPppcL2W5vofDXrAuS/irRgNSP3pWWAy6WFRV
# DATA gkPX/dWreNp847cZc1peTtPsYneSjPfuw+JaFm6ql2jIPt0bJfSewyJmvjFAMun/z967L7d1nfmC/TefYtvx6Q1IuPAmWYYCu2mJ
# DATA idmWJQ5J2UlTDAokNknEIIBgA5LYNLt86XRyJqlk0pWamuqq7j6pMw8gK1asOLbzCtIrzJPMd1v3tQFQidM9czrntEXsvfa6r299
# DATA 19/HtcDKVXHlUqJoeiHL0Qqxl7BF8EvF86pa1KnB38imqAsfX+MPYbDdavcqqCwYT0ZZi10omzujiQReqz+Z+2yuLFbYbkrPy+5C
# DATA WidGFlUxUainGpbc4vNdV6pOjwIWntD5yCRxYkmXdGJjm0oyfyEcvb8fre1HTBlPens8bh8c233dC1ct9r9553xp6qRLZJ7LYM8/
# DATA 3/c6Z0uVK8wZEA+NfGd/XJJfwic3LjC3lpDJnQqml+AATCP67SG6fPQ88gDd1hMbdmPKEo1OeH3gGjvI3OVJeJqa1tc319+9fffW
# DATA rZkrB1+ClBT70qzXFbVc30EAh7JIAHgTlWQbk1CElFtJ2LW10RFp9TfpjSwdF8NYvlZb3oMMUBWmG8akfC+sjVH0DbHw0S+gGPJi
# DATA 8iH9g5/m0gmHYFPcRskIM1iuJv2pJPyLBAzhZh9iGs5knf5BIFZd0bfkxq/ffDMhsTOn1KBCam2FdS25g5d2O6HUPQl6L/VRS3mQ
# DATA wP3UHgJT4zEi26TcX0cpLL09QD9usyMPtA59n54fdkcnWSfFNYKN1mohO9AC/q2ZpK0WrlirlXKnefn+k6oSRxjFfpJ9E2q/+fR/
# DATA K4tXVq/6+r/FxaXV/9L//SX+962X6pN8VN/v9uvAOiTD0/HxoL+y8PLLLxNwB+erReMLG8bQxoAWXzRXDIaZSnqrHLi2FBuVkLTV
# DATA 6wFZmKIVRDPF1VX1C32a1N/H7Rx1g+pnF/HBRpYS8MX1iWxB1D+PJ+NuT/8iGUL/ynvFWkiYD62QbI9sfaSvnxwfjzgZnn4A581R
# DATA XlLvJ6MedJ6JqBoCPCM5EGgM2VESFuQnPO18e5qLVG4ImO81m9Yhdw3iT7J/SkukF4aYdrSojLIfZmIKxLlhATSndVPt3h0ejdqd
# DATA 7F0EPlANh33RVxRME99c6FBWAjEpN5ojprSRgahi8inB+OCSqu/48rcUNyTwUAlLeUNCKDqIpuRQlZZVfSxkDEltKhoAdPhpsiTD
# DATA bYwxMGasZCmqWkm6/KrWzVv56Qn6y5QsvpKGmT7712dPkmefP3v07I/Pnj7/6PnPnj2Gv588+zJ5/o/wx++f/SF5/pNnT55/CM8+
# DATA T55/9Ozpsy+hyNfP/gDF8cVHz754/snzX8Ar+voP+LORoByBnD33QK5H6Q7HPdZOkKkv8Y9ceECSZ1sDm/Mj02lT6UsOi3QiGbAe
# DATA PM+dyckwV++yPto5W+38oNtl/gRdzvCubS4rYY11Mp0KCceE7iQC78n7SD6GWsqtGTEXWAvofdMZUYR/8ERMbARES+yWu+Bomn+A
# DATA EmSTpMci0RNrOjiGHVASIRS72R+UyrwtysVyKs5i9PVhb4JINEEz6Kbst2JKDdC8QInIFGgVr7Ot84EyNKEvAXMBEpo7Ei3ytw47
# DATA lkTvzKeI9Vs3bbH+5sbW+o2dO1vfd7sciNnOOOzW3O+iPLh8S2niI98G3/Bg8eTVaAPnNCnlYO0mfTqD9FIOONuWRUGl1eKonRJE
# DATA NlRBrRQovEtvNIzybM/5Vd07W6xcXTq33pffuFcrX5YHe2fLlasrKAfZTVtk4X8++wKO/+/gkH+MBOIzOPFfAgn4Knn2KVGCZ38E
# DATA kvA1vPwaCiI1eFSBZ/DkQ3j2KHn2FEt8An8/1WpsIoWsKOwhHEpJTQJcVNojsoXXhzq9qDKzplJEOk93KRXvpugxmjfqdaQ9Mq+6
# DATA Ajzq9fawW4e20r34PC9eWQym4f949hmSPqByj5D4AUHk4cFIYU6IZML4n+I7JIg/pcn4EucLfj776tlXQBKfaF03iKmkB3a0pZXU
# DATA 0WcvJd9uig6aipfx9/Ks9cHePMXVeYoNY/uPsZuP5u2+IfF8Fzz/5fOPkazrxRMdgaXBJu0La7Cpo7Z+b0wYPfRvIJzDOPmFbALH
# DATA 4qPX0Ds9TpW71xp7dnVqtk5ZgLd1tbGlfOGF/L0l2iusH/9I7v6gvne5XILDWDdnr9b6hyo8vVSuv5GKsjdQj3OF6MbXR1CnI1Im
# DATA w+yepTUU7Gu19Jw9gM0r+mR3eU/tJJi18oyh++NtOEebNw9FflTN3knoOzzMz3/17MuKoQDqtNPJfwSFH2FFUAwow7PHSAOEPkDl
# DATA aq7/8PznsMO+xu2JOxd+/9KaVQYyjJ1kHuvSHp5kNW57CvHLbl826vRJmHEWaEL+AEcLljyhQX0uzA70+PnPgcuxeyyKKDE0ILKh
# DATA Te34bYzM8bAuRukudPT1sk4frgwFqS6rAGdQYiqNv8ieBUXwMNLGlBXArzSBxb0M2xKfk/kDitG/zWZIoQ/VSymch5fSb3gYzz+J
# DATA rNpXzz+BOaFtjNfSZ7S3fs7nNn5/0e103XkH2xgm7AlPJFYdbNnnP0+4BD7UO0GWm7odW22QUkvjwftZ313fYgM2kIt7tem/gSrY
# DATA VfosPff8E6TsMLK1zY2qOYxzbAgZUSld29xsbd7Z2mmuLC4t3utvrb9ze+29tXfXW5trt9dvte5u3WpKGhvijh+072eNFcR96KfO
# DATA KUzNl9CZ1s6dt9dvk7GCBsGs+MbtnfWt22u3Wn/73k5re/3G1voOFRH5t0ZFW8fZw9IKcu9u/ff6O1t3t3dam1t3vvf95tK9/jtr
# DATA W3/35trt1q31767d+H7r1sbtt1vrt9fevLV+s0lYs2So4dVCydXnwmIrRLp60SCjfCPQtopBo8sbVYbCVcCvq1eurFwJlujfmXYa
# DATA YsNb8/nPeIfBDoa68CV/7y6KaUD1nh2CSZ03zyiEI9zVmwmZxeUp3CDsKLwQocvIJHwBG+cr6PcTpDlfPv+lMIPy5pHStUQYP+mv
# DATA ZeIrGQt9w2U1zs5DY7kuPM1FgFZjd8/hz9H0HTd7kwn7QMPTTTNkm+7twld7BGZH3xWSfOXW2hJjW8myrQ2zbJSDjHM/G426INOn
# DATA qdGFMIokqT6U5XaAnsXdAw4sIPwK7TOraGiyn6EDMWtBiElBdXDTnzV0eg1n7ja38w5a0TRDyhXgjQzfpK7EI/0m7Zr+8VJYNri5
# DATA PiciC/cS7BygOU94y//q2a+JsuIjpLVIij9DVQQcBWBAsNKqKv38Fw6pdq5jWgTuAz2V+cvDeZARb2djNKHnkcnIeS/JTpTDpCoM
# DATA 7+WEmMaviK/5PXYOuQfvUvlKBoT/wG/xA0A2E88RHHjgL+CCw4+gOrytcMKemCWJz7u4dRT3bZ6Zl6vgC+jLL/jekE4Ew+Ib2F8A
# DATA YcVVJ8q4c5YCQa2PGq8uou7qgkDHAiFeb+qm1iiW4nRjN725trP25tr2Ot5G6V65pr61jTKlt7NT0tlVkkD76LWnrauy4upV9KKF
# DATA tcJt+gdaOSTdRAyfMAOCPBo+NLw0LyhwlkA6P0+cjhveSvqh/tTishY8SIq0CCTSElx/oinOMcUn2u+KVsQ7BfRYquAnGIiT2adh
# DATA i91JoFw3pwlB7Zzn1cA2J2OUVsZmtLRlxW3dhuFZxxfHwgol4KbJso+jKlnl5z+z5VqXkTwDAytNb+GJKRwSGQ97XYL/gdmnP9XS
# DATA cAAWPqEOq95zz9b4I3UxlT01Jn3GaszzWGNo3ERVXMmfNvLpSsu1HovYKP+p/riXltghuN/scGH1j9IEqKqs4cBzGky6sbnGFaAg
# DATA +t3eYL/d29i8f1U99HoNg9N7GD5XMybcvX6suhROvOxwhCqXgF5RMmJSgnKZpkNtL1uxTAIMFqlN+sB0ly6pitg2gD5eeKXJ+SGF
# DATA MRW3aZfURIqEYmWQOcXxy4qI5EesGAM54QtSmj+NXg/0gm+B64qPekwk9uck3tkUImH9xBNLq2ZdCM6xVzMSuyRkBl78hsYOwlT8
# DATA CvnXotuhgLpZ94Dqlk1ppdsvTGjdzkI5LqCn7QnKgtbFVUue/Zpv3sfU9Z/Si9/LWD+XVf09rQTJLzdQwtDjur2+896drbc9fik2
# DATA xSpdx0DGK79zcq4sSfEy+s4y43jALHTLvvE8xl6Y4pyuq6Alw7OEBhOMyCoHXzCDXvgR+cc2FgKvobNzh3prrWCE1Q69Wqk0k76Q
# DATA Dsja/3NCcjiLp0+0Idd2/XRUNlqKIk7qQ5J5nyZvr3+/+e7arbvrSk8CDzxPHZIEdP5rWyhgfSXG0FN+XRQMos5GUMOUYUR7/hUZ
# DATA 2T4jZutr1kp8RIK6JVyJbpa1OSh4/T6dQyghV1c1GiZ3jtuYK6+Ynk6dYE9MhT//dxH7SFvKU2utFz31BgBf/1gL3sqjHnpmG05V
# DATA TIUxqC5M9Yt2vLdF+HZd2y1JFplcnMbPicT9ROmIAjrG9BjH9DUPHQb1y4hUa44tWspa+XF7+cpVezSd7hFGMzaVh0BNipSNl61l
# DATA FyZLWDraj9sB8ZAdHE/67+MhIza61z7Z77QbyqJHuRisuINyJdlPfX0696jGMcolqs8Zl7w/zh7yX9pWw5GoLRwIXKnGc1eE98Fg
# DATA HHr1itWsx8lKmOQNmW8lnS06NeNI0B5Md/QQTdb4AfzEG2xoLInbb63BzG3ffWfbUF3UMg4dK/ccESKsQeOay6Yz1M25FCC0aYyR
# DATA nKwntNEf8xnlDQUHQV/WbIrF4dbtcWA0BPsQO9unfDlNkvQy9/AyOfx7vVRrcp/QCFq8NGbeK3yL9NHYnXJ03OxlIgdxxUhp+WI0
# DATA eECsYNB324uhzGoTcoS2ue5CUwmsQ7t6SL6v5SQpeatTRve9wYNiQ4kyAxAbj92OcjSFK6eI1NcWD0PXhaiNn/8Yb5BPgGp9aZFb
# DATA SsrYpBmsx+wQZAWObUX1QrY1PA2IBW5wZeeIjuVf/F4Kh8a9REX/tF1YpF6xRkfTSAy2GpuiCgJ6Bfe98RavcRx2Dd0uxEt4nPkP
# DATA lat3rp8Ib+MU1NyK3rKkduJda3Md3A/qYqoUYOTyoYysPacScj5AlZZ/ou/23+9jtL6GfZUvUi+4SMb97aa/xaztRap2tRjuCuAj
# DATA tQJ8l/tKE5o0ddPx+QrnsRyfHhqZxOjjJyQbWkMpHv5tgjvBV9IBnofUXW51P6QqOXwVc0eMSl0mmF2i3ojWQPE0VNGuWl5CmEv3
# DATA yuV4ldZwvR1SNvJa9Eu6CpSiAHuwa4eMyLThPjvsQs9G5MIrVe9x9Ce2SmRfuWuY4DnpkoxBuuWshP6maFdO+dYiif3uIbME1kTM
# DATA 86U/G6jj2JUsIikb4igtDQkh3MguJx3h0XN5GkPWSfcc6qo+4H2Em4NUQVsDzh/o8xDusCmOl7ZAdSQfeHt3vgP1f8uFKiT5H4Fy
# DATA /RaYYhCVn/+ToWKsqgRiTrIycGcgjiJrGtBxooGaQjLr7IpYQ+cWdE0gQu3ponSDyGyS3t7PBz3Mp2ZNkHyp663jg4W5LgngyAe9
# DATA +5QpKG+Nsl573L2ftcYDO04KGQGnLJlUw1Arh6Wvam5lCj//M2GIjQMgM/GP0cJKM0uKDLTekzD+7Ld477DU8ojm+7FlRlSDVYeG
# DATA iFV4Hc7uMF1dv4S6QVonGf8jJKfFHXbZdHeuFmQH9LPJeNRGIAneCUojAXytxpJBFCGcf2ObQTTBoz6G+HIepV77NBvlCWZyTdqH
# DATA Y8QxH/QpgSz5iV4XsBYOQme0Fd2QttTEHGwMfVM3pvqudto+6dlXqXnBzzkspFr4XeF7eL0XbmKDrFNPtF7dPwiFSxzxPY3qV6U1
# DATA 91xaC2HEQGtnkS6RVmhG7YGHoKw+hYJAR73wbaBP19z4bRqXkUfxwJ2lCj0pbSRn50YTomwOd7anmRzcXpB3qj+z8rqQs31EHO1T
# DATA Op3I1Wo3d6XzI24Dj8mPxVHkS1QzPNZGHjFQPC6gt2xpY/H9M9K5sdqSaPETRxHhesKYxYrZRQW0SJ28QI4UriwuoliXJ5ebdnMu
# DATA OJKD3G+xK5w6mXwrEVRbxmUSoKFuv0rOrnp6BdsL5Pn7DKI06HU0ahNtpwX/Tp3lhB0VUpCpJ7XDP6JC+fnHqgPVQLbk6HvFT6hW
# DATA xYXanF+ZUSqkJi/Cbu6mes7RnmYop4yKW3NKIa+JvKFpzPWKMKgDmh8h/4iVlflnw7l2iudCqRosWqp4Iq8HpmntRV9Ifphzwsc2
# DATA 22SUhI5yLeS0GnNEJ6ptrNlt8jchGAuHzStWls5w1CicMu2lrJCo9dlyW/YHocpHuRn7ZVzsVSVIUuGW+I0/XxcRgsNBziH5umup
# DATA e07aDcq/BHcD4XhnJRWkYQVy9gzWgJiQtPpYrR2q/lEcsq1NZ3SDHQozV0laCKag1DvnNClYrEAn9WsY8adk+mCj0SPlppqE7NPj
# DATA UBulEoK6m1cf7jmEAIr6ZCut2i4YwF8oCdinw3wb3Tru6/jmMWVoptTRDrscVaZsmuFbYrDqMAdLqlgf+iRjoG2G0Z6c2DoheyaJ
# DATA tFpdc43xquAs0jl/j8XnBwEO2zBzx8BqmnrsTo66J23yoS5msKzuSXFPQlSViCVx+v59gVlHbMN2P5mIckZdt0R0XS8BRdDtPnPu
# DATA Hn+53fgoPoz8zB5cccQUbjs3ckn+MbLXSw6PHNc937Oih6wTogEAVsj/zm2IddOmfaUFv33n5npre2dtZ13Hw2ysb9OJFSJK8EB4
# DATA w0pnzLhIyV5EXGcsD+dtclMBp0ZLHFA+ZQ6l/eDYp7WNyjdfWnFiEi5z0s0RrNqNCmNVXx43MMr3WiDx6IbEKuFEevYY6ZUChdHR
# DATA eLYdJJw6VutHB9+kGfjrZHHw6quvGolYz7IdIL6VMYqEIAdn97uDSZ5svLP23fVKMsk5MQL6Az7IrHTR/bHo/uCwDBEN06qRke6S
# DATA H00G43byQ9gSeLHTQj6guPBRBlM7ySj6vEuoRZi9qyNSLIVlTIYm3FyCEZkEVLyTR+6Ee+4ZVfKZW9LWDrqTSZL0/BKgukjpK1hM
# DATA 6VnRAlG5SiCzaR/aXrvfYmBJ1Cu3hJsv8dAqPMsY839w3KU08JYrp2COCEHoNHFLK8WB/LBUlC2ukl7YagWWHkyuCeVBpUNe4Rji
# DATA LrBIzYMu4rTRmj5ojzpGn4C232KVMKvVKdhEhjOtXMB4/DO5YNgKnz+wdZQjxR4pI29CXNoTED4/Yc8YT0tEfiJGPf6LAp9Cz+Ir
# DATA k62QsBwIuRhSHNBhTvaMRDj/AGGxPrj3SgQazvaed5xLWLWI/Xr67HO2YqMSCjhqMiR9EpkKEVhQ8KYIktjQ7nNgMuV710slDwtH
# DATA L+/d8ce81C+X3mjcq/Gf5bOlCgf78dfzDFq5f7Iz0kdkvogPlc1M4fjU3mqZgbrbLRhr8IX4G7pXRDgp/ncvODt+NeV5DYps5rFn
# DATA ynX6jXDfgl1CTmtswBePmQRoLnC7JfRoADl+WCJQMMctvQZXEsZB7S7uJZeS1fJuY9Vj07DiYFbwTPCbqeP7jXhFoJj9iLawLLfE
# DATA G+mRod7oM9YmycDR92OaBfI66+2RUvxOUwzYUj/mw+R4IX8miv2nHJDOGl+1swwWdO4eH/uNFIYrsOV94G7DyDcqy45fVJ6v2V9U
# DATA ghaMNcnfp1Yhy2eFcg/YPRRK5tQp2ETwznXt7J/6rYiz5JQTYIKCXZs7wu8Zfwjtqul0w2ufDH8wNU4hLbn6n/oH1585MykXGKTd
# DATA 12Ap/Kp8dExeUGsx5m9LvtVuRzgN6pmeAatQOCTLDznYpbGWLuCX4ng3cKz2P5EO8SOOzfToU2DAeaLjCX3KxbkVsL+UoMM5fvhk
# DATA m9krhCp2D4/zkm3fwomx0xrwRFxQM2jk3W00qd2+mi3/tNjvdKXwXPeyYJaD+fw3mB+eAu39+gcKLPw0iOT4mkjSJ/Tfj589Fh7n
# DATA onM5HJJXxS4nOxHf9GbT9Jwc9wKbt+wIJ5Id9x9XaLaf/NYb29pxhbtNvgnm5n/AkD6l4MpHz3/x/L8L8Vbzo0Iaolq3P3JcC1Qg
# DATA XAO6Tn9MO/YTqOlJyEZ9oWNeBOClWRA1Ji72m5sSMGiBywqjsLKs9M9cFamdVxdfu6pm5eCY9w21w/51bHe7R8hq98hrheBU98JZ
# DATA +WdnxAWbIqrNfko3Hzkj0gNrDEV6e3GxmKKc17rvQiFKvCOduLqo68ZeFJaAlZGkuV+2KZ+4pM3QWf6rFaXrs9hqXr6SffZhoMcM
# DATA SJdSZWrdlsoMIGPn587wqWOVQDrKs3V08t0kNMlyWVv/iT9DVgydpmsIevR+dpqXdi9JPdLEnv1JLXs4RlXwfPZl5ctnq98964UW
# DATA pLH2RuBuNrdxfY6LI1QdxwPtdE+V3vuMTSPkhsrWP/QIY2V+I+LrFnReeygrko+p3mkiHPtzWgM6kJq5UamaOOzGF7Jxh/Jf5djd
# DATA ol2NXP9acy64NH+qUEoZg9qdVeWvzHw6FWel5RQPfB6xcbufC/z5IpYfWlANtlto4yWslugiT3GB0Z2lVbKtvraDi/GM4cE6K2m0
# DATA ObanVnznu6ePGy1/syfBnADgoTCoxfiAF82X43H2TZ0LoB/iionYc7VOlg3xD1FUWZ6ChqHCmz2tKCov0eKoHX6pGTwscsUp8A/4
# DATA pXKS/4rMani5EzJFgrFSMGe/RWccChc1IeLPP1FXu42RYDGDESeYONemDn9TzcquOeB7NHYDWhE/WlI8CIpxA1BsVuVLbZYouu0d
# DATA drtor2SHhxkpCKHzJaU5nEWu5hmRrnjamIr1Pfjj92o8xOdpH9bC1TeyxaOi4RJoNa6t7h4PkJ87cdZhCBIXCmKQnHpxrKVI9L5L
# DATA 0KW4hwjgTCcX4d51B8ZqU5O1QKNmxqG0qb2Bq5iKMI0HmzabJKIUEu8LiB2kIvmSI1Jws5loJ4lUk5CbGKiHBSMcnjtFsNz9FfWl
# DATA GmWw/7vIgOLm9VZUsmeoiFJZjL+hxdhd3KuNNFoRPakuafyihipjL4fVFqEhwa/x0YiBxNXfPxI49E6XHsOaYjIAxAQHHuUhOcq1
# DATA Ox16AgxZdth9P41aJ5/9e+HJxcP+U9j9yJj+hGK1YH2+4ChQpaFK+AQ9xYNCR4QC0LAcgWl9SB6Uv7Blpk+shZF12JUJxEgu+ssv
# DATA UBsOhqV0f9LtYSINMiJYNp+d424uJARxQtCEMCC4OnRxouQA2sUDX4+Ggx6buPHGVLyCVd8I86FmfdwfDEwsNijMK9CHHiEEZw+D
# DATA d6DCPiU+0PFjCFcMF2ItHKEN8Y/jPLt0KRbw6HNfJgEF3qGWuNQQ4U2DEqao309feUXFJustat8yMapr3x9a24GdssxSdhfDikmS
# DATA 34v1WVKBQFmGubLrESdT/syNmyXFON8Uljqc2QLVu9h3C25AvcUnh50OQ+UV5Sq8eqOEoXiipqxleEc4hf+T3RB67QrnXJscR0Qd
# DATA VcmN29s7a7dvrLd2vr+5jsuK1AxOCBEyxukdMNj+wXHWmfSyUXruaw35f6X9waA3Y+sJFWZO2JlPRZ+bzaSoCk2DygUdsGYe5kN0
# DATA o9gS/LIOIZ9Cbktt/LJz2co8oR7hz3jtaibHxNY+YgPe54RT9wTY0qcSHux4T02/fBnWlo7F5SS9HtpGQq2rEzzKZjLtTPu42Iyq
# DATA /de1Ndh10QrpQcPKfEM8ZYS6eHu4p69sZxMb/ZnFX+IXjrYMH8ytKpvNeH4dYzyfxDFpyMz8hcToz2Cup5DuWeR/BiFnUeyg12ZZ
# DATA zGlxKmmAGdXf2QSd8sTKi9gZeomAcOJsy/Q5euxILArM0IqiCG3zxrT7W1ybCHDFdbXBvxSpmIyDXymuBy1/DMx3wR3v7fozdxob
# DATA CdGb2OV/7gZSuMIxSbk2lqmOn0JC11QOHKF5r8na8Epi60abuyTMs+qvvKdfGhVi0y5gZZ6K8N2WDzLB2yG6emB4tL/cwWJ3oZTw
# DATA BoUFN5nQM9KJ0XcW1OUf+YIvNjV378mdpvczze8U9XvtvKr/Xj2vruofK/Di2mvt/T3nifp7if3kdGNxMsOoHlNhPsPAiEfJxe6H
# DATA J0T+H7FjxE8QD0W5Ahg89Z8HERK7BQuAjLAZlh06caY9JRrJEkbvaPV/w/cbJV6CPTdF4yR70M30ogM60QlK/w0fs2aNFFNGlcUZ
# DATA otDBq6H0LCraF57wqLBbcmqxlPxZce/qbeN5FT0K58oXa6YWnzThCkpXQ6LQzyCoo9ASYgHxkqAZ88W33TYZ/fHa+Q7/cfX878RB
# DATA /56KbaZuoZDrAYDrZDyhPjsSzqrCsvyAaT/qKx7sVfAUv+X416B5E9MawCqbjnuQSO6V7oAdfY03itZnkCNYzJDTgPsAZOdP6XpQ
# DATA 1wedK9G/GkzqatUO8AmhhApX2HQffWXs3Ep5RCHtTnwQQJgbnI/7kmYk5jCIjoRmS+Ivz9uJgEkoglO/y33ItTk98QojZf6Izjto
# DATA ZSu8cuNa7NDkiJ2cFQ5UskryUPaKPgl8pV1jg56RgwCgUpTYXiuuMrvwZQSAdZ4J+poDaMipS5ilL2zN9hSzte2kvnuJO2aoLvAM
# DATA l8xgheqSXSkMv7T81oPoI519tdiQYOInQgwgPBFSxYwAHBcbSPkzeJYR9nQQF0kx87PtHydV3cG/lbwBj/kenrIA4i/2GIsbIuEE
# DATA IRJEvQ7oPumOi46kmD9aLsjQ9FP8okdinlgLqsOLslAG50jgWrCBGnPHzca3Dluqg2jNMMiDO2VZ+umBsfTzz/lJ0yzz/mNNvRhq
# DATA rnB3OKg6xi2dJsp1SJ9tQy/0H7cz8ISu46aE2VweidLR5irmlTebw/8Q2ye71Mb0JrdwjjwdKN3rSbsPHHgnQbWHlTdOnPa5EXRd
# DATA xGTm+K9yI7ddw2Oc+5wegxdCJle7Rn4BA4HJ2y/ixGYx2vzoIhjmf8GTKxp3BVgmTLdrizUXlNqdBbZWi4iy6/lj8rJlDDX2NJ5C
# DATA MqfPGp8qLZ9gBaEznsWYxLj3IAe37XLnu5l5V7LjbLvnML6qlgt4pyNQMjnYCy4ECnG+Bm/2Pol1ImZj5mVzdET42d43ZOCIAOYD
# DATA 3aGzdB6jfMoBQGHCZ1h91sJArhaTJxXIVZJgFyRWFwq9d5HG+B8HZqxv4MOxDX0gVHsufoocBj9qj3lu7g0H4Es1Jsa0CCIpPPJc
# DATA ZhYHq0oZvnvPgCcpXn3+oM0gmk6H0NGsRGI2fQAqHyHIDH0WSpAFOvBNdjgIMp2DdAaIRCBRuZyJS0eDQUeGO/V4qmW1XY/3ipir
# DATA cCPOFzr6v2rYaPGe4bBRUW63aT/0MrQUDx70MWVjvz3Mjwfj0PhtYz6n9we9yYm6bow71fh0iCqmdL/b75C5jDvdsPMNoqGf16mR
# DATA uEMTpu2FQteZ3ppPkSN8IV1c4nraNlzyox1wqRztyYa3RW2NHP9x7pKNaBi8Jyb6Qeo8vHkIjTnJZYtKazTRP1VT7nckhivIv8rW
# DATA laUwSfmXugZbE84CqoKglC/lKOtl7TyTnNWNhZmOlx647OvJ6mKgadSydR827qh7oB1C4QwP7mecRxI2NivupQu+G+j0zDOvnZvI
# DATA Nfqpo9ekzXJxr1S8GUeY6dgy+dCJLnN1X/jZ5aS0WCknl5LSalIVwQ+el4OJJltKyQ6unBnD6YdtBkNIxdOlYgajHVOUn0zgabTg
# DATA uio52M7j9hEhkkodtZEF7txIPeZWYSijRxMns4LPGyGQslQWdNXshtnruFCImJqWyPosdV2GuspQRbV0P3hcfoNevNFon3Surn7Q
# DATA Hp1cXYWHdE8ceaBMZnYU8qgGyTf6ooqFtRq89Nd/MmQg4pKp3M2Ga57bqf9K6dHxwajWHZg8UnX26tK/wr0m10ZLANSNN6dmp3TT
# DATA ZqCEUtH0N2zMR8JA4tJi6G6HLmwLns/MmfE40z5o9Ed1OBo8PPV+VlmoH9kOapZ7W+jqZjzc2OntPNiNBk1sbq8adLCgaNT5HDHi
# DATA DjiWZ7uDKUN1R103yPDtIrZO8+8IxsdQIWgpNpySqMuV3lxtI81F4Sv61zWL2cUifYh1rBLtbbSk1xTeU8DROL10+nZuHxpbpOYR
# DATA Y4YO/INlUM7sIpMox6Sdo4OefwPmPqQBc0omdlp+y/VkAR3kzVLZSTrdsuBow5vWrdfO1NEy+byLv9Ptq6vaoH9ojtvqgCCJGLbX
# DATA aiRAGblIKPd0B3itRNA90fNsFLm6J5F39hTGIRvkShi9L+AYxq//YdXsV5klP2OVdUS5isAr3EEVxrPI5UI7lL3DfD9Af+yKXbfr
# DATA 0gYwS3QKJib2oS6VasbEUPNht99He3R0SwlpN9PqEHa54Oe4uQoGKXFeuzH8BtWzvXlGq9/MFxdrr7EfCw8FC+Ph8TMFdmy/KYRW
# DATA LhXH9truIeppWV2BMgwQVxgzPKjY6XV39o2em9AHHrt9xZ+HWjxquRFxWJ9rwxS2Wo7soovvpOlHhvvnR1nNuXMO2ZeN6bWTMdHS
# DATA aHbQE7wXyYgnWQF9V1vjQcsfcuFbcb9c4ZZsLgLGWmN3hJrS4+ROHHjc60hZb8u+e2ikPlM2EtKUqJ2hIsS93RFPYOYtqb8xz2QX
# DATA NNxZ2eCtAXe5cFgN6fp5yJTOEV8x13aNdcCZ2AvtS68v1PseHWN7DQajI0pUYvZXjaUwF9Rl+lbXdXcjgrp6WQ7d3v0jcqHjwSGf
# DATA FYNWdgwbqF8RN3kllCPxcyamFA6jEnAhITOVOugonBFHQFCekEvlI+D7WAnhMoilcFCVgLMJmTW3Pdc7gWL2v6AWiZcqinrlGfL2
# DATA hfY0mKVRkX8DnC5Vg+/zqp6/LmMJg6RG7S6syF1u9l1ulbCUxfXVxZOxfbRVNnvM2vbf2dG4EXd1fUTf8RTAhxVxTiLjknrLO8Vz
# DATA N1AQxrYBWHsZ+TYWjcCkp6tiDDUxldRUa0zMOFL/s5tGcLHMt1oXjETVrlJ10ZQEpvPYwbu+GLxvIaZ8W4VNxrWmUdQC8YBn2IJv
# DATA AJUg9Rw4LoS+wJ0LsDyifhYaL6jXK3nuPYGXw0xYfXTPCWJYn/8CI9lUMnmDMctvLBQmY/CRzVaEpuA5ljQuhElqm9Ipucs36adJ
# DATA KIwI08Cg3ipSjpPasblgksN9tX+aZO1Rr0s8ltDinO/orN2xqhsQ2uMQZPj2WBAcu1B59ySDr06QO86P253BAxdvthbCLLh+o/X/
# DATA SK/R+gyfUd3n/5Quo3PsOT0AcRo1i+D5jNZjHqMuLKkNTSIupO5pqKkAYbeuRgR214U3iLlpNQLoBiNW2AdJfJIHfZDBen6Gh9jW
# DATA cLQF6kO3P6a+4h7x8of1J0yACcUbL2oPUomdVqxcByouRRNljEeRgNzfaT9BK6j6aydX2y/52cV2hR7fCyO9CEGPGLpdhiGSGMry
# DATA XZwC8KAuRNcpNniKd0iIJGQXtR+bwqaCWK1/SeAIud7xElQEsBhAzNUM8FBcN6QoqhNvna8tTJxi+JQpQBBuBOATdwA+79eIwkM4
# DATA 7F3UE4Io9NQSHp6IJbAbCS5sKpbozW8sWsZrrmROWpFS2oKt4JpivLLpq5/4OYbRpD2jLtHJUxhNL5Q/ZEruEM+jXDnxTSFp1wn8
# DATA i/PGwf33OTz9vYqf+5p5MA9Ikx4ZpFwn6YfvMdzvZA8rmhPMyDTY1gjVM2FzYtlwXk+uXcIcOPSfKY7hBjaKXL6fPv+pygH7KY8V
# DATA Hrjpa8kFB403EZQclTuj4faykqh0FI0kTJkhGepwErDkCVtUFgdXFxfPCwfuoXZAn5RKlFC8vSmxQb0rCXtTNAMH/HLEjziaU6Oi
# DATA 0lMVp5qwI15oybV+A2qynSbUNp3tmnIoridS4fk0VwqbE22pe8kA0vG9ZGUCJfx0YHebTqqMmTRPOXDFzBrkRWlZAhqGKFhGikbM
# DATA kQ/tpTp+Tv7ireBEixV4Uxpefl2TZJDOkJvPE6Q1Cab3OlVSKaORt0eobKScqYzmTpVadeHs15J1SiCGzAJ8lhPoO3mC9ToCaT1E
# DATA wA5qRDgK8uge1+Iw6yG/Ncu73T4LcT5UELT/LBKXL235vKpC/C8HJUKo//n98zUv9WfzT4p7/VshxpL+a53+gd3mpE13El/ZJyxe
# DATA rXvuLEKASjElh/fHHoiQxbbYMAWk0WAYA3dYrNLqdHOSfksWtr2l29QERTDtFbeLm9lGs9f2grh5wYrpitgQhJ+cbULQKn/PDfRC
# DATA lgdNk7hRUa5ImeCK/5cwQzhBnHpe6BIqJvNPHvkOpLYXBgW34scmsX0Rv/wLrXWhrrbwLJXkh9wAg9H7DFrtKgvnN5/UpArU8BkE
# DATA p6hGUEo66kDdAelBWk8LfPmtrPcJzRzDKj0tTPJVyDFVq+aaK0BAxQd72swtD4QvnXNe+DJo8Z3pQ1tV/IbxaJXUZNSToTWFfqZx
# DATA or6OypIfW0DUHLhS9hV905OVO1NM0LwO2OyTxFIBzp7iiCqFcTXikLzz5XKW8RbAZaijqF/b6LhxnZJSBIWDtavGlBOmrusBf25D
# DATA G6PQ+SGd559ZgTOSAMLThpJu0ukxt9B6e/37kWPwP+MNP2FVM+a25SZBjLTrcTQDZwQVdNIWWACbDbKodsAHys5k/2SmoQ1FVjyY
# DATA AM9NWTBvHVeARqKd7owwyG7J/PduutEBJsyt2JG/G3BkuI494vrHo7aFFLC7dz4l+3XDveNRsu9uDkYcdjOEPwwAE7m/b97ZIojo
# DATA Zfhf6vq5UgVyE0IX+jmcsxPtLBW/EsWR1XGRqrjgBowwkqbaEzEKUGKzm3/S/Smg7Be6BS1/E0FHKfY38ZDYw3ipuSANC8HThRil
# DATA ntDB7LD2YYxBXcW8YUQsRu9D/HlWOphvJsuzJ67hEr9yHOSL/DFcP4zzYmC2qXBspRg5ZXivYLvh44BdLk1xAC2/KPCWR4sjIIZh
# DATA 72JfTEM1DNyVXhSpMoqD9g3hVP5H+f++KOyoztTiMrhhzm3Wx36BHgbaTPirZ7+uJIKxFlV7OvBO3wB0oPgu00F3nbaK8PeMyDXQ
# DATA npUF56tEtc+J12e5gGvX9apT3jy2vrRkVfhe07vCPhEEoEsep2P9uWUXCraKYuMZk890pfECh3EmoOkFjn/88meY76k73fitTOFV
# DATA HUXEaDAGRoj9FuGQNVQVu/CDA5bhDza5WpwZCRjyQj44L65712JGiEaiMI7MinxazLCUY/qbEM86clii4JgzI5d3yfZds8JjmimS
# DATA PnSSaaIewYypoORetEEbsSlSO6qz9EKQqMY2+EM60WMmsvFO711ggMp+hwunBsRuGbLOFeOlofujbme14sIJQcUxxRWZb+XLC879
# DATA 2aVL8KiSXLqkazgPU6pXnOPoIGjB1yXo67BHfv7HcIUwy4F/tXC/uaxqbrhUVRZtwwM8WSX1RFk/8/wBJxxn9L28xthlx9nD0spy
# DATA eUEnRSC+K4bX530BW3zzzvbOd7fWt1uba9vb793Zukmaf27Ii56wCt/dXt+iIArrttQvb77pvvJr8cAFD617tlGvqx+NM9WN878x
# DATA 1Luz37iyurJcL679O1t3bu+01m/fbN28887aBobvp8fj8TCHunGrmRVJN9dur98yxfQbv8rtu2+2Nu++eWvjhinscFiTUS8vOatq
# DATA Vh6P1u61BkpZb723cRN6tvbmrXXo3fp31u7ewqUB9mOShQN5Z31na+OGmet256RLTibqBa5YdGWXV8tBbe+tv/nWnTtvy4ZovbW+
# DATA dpOqje4L0dTDQcXIRdnMmoV2jyhvuJB7HrbH42zUpwC8H+DEj7IawVNnePLLFDXXrF16JXUZOpU3Uj6vUC/QGll7xyOj0j38ZLJv
# DATA yktiv1YjCQiMquyw1z7Km1TllMS2VP/lJgGsQg0hubpMr2zigJ8IMSAECKQFPMEU8bmfKc88/qGkZXnlBkBSYiQF/+rnSsLfL6f3
# DATA Rvf6iPv68oX8/QiwVCs8rqN7j6SJEqWouWElu5QNyY5A7fgH2xiFpXNsOsP2KVq0YXBohqjh32jVyrOrq7X9q6tiZVPTovCgONLI
# DATA 8aCOZIWTuummfb/swufIu933hWEQD632jWw03sxO8OT88MF4c7IPdPttgaqHnliv8Se8wV8+ki67w76L685esI7RoWReVJKd0yH/
# DATA GayKPbGfocpPHCAJvFjlXnxEmQVYJWiQ5R4hlAxCxn5EnsYfP3tKymrW2xKE09N4wlPZmYcva8amecb77fxe33SomZ4Joivs6Zdh
# DATA D2+v3/rO9s762q3WWzs7m9v0JSzpa6urKwtU1dqNd6C+tZ234Glav98e1Xvd/bqWZOvtg5Os+iDbHw0G43Th9nc3bn+vdXsNvnlr
# DATA bZu+IYPkiHTqORk/W/sTEPvF+n1lafk67G44X9Z5IvEN7Tggu3VKboQrgqjhIlazA/hnlKbpAuyh3aS6nUR6N5r061RbLR8cvJ/s
# DATA XUebIcOf4AOgiM1XXinB/Z7UUY6o97NxfdLvPtSH9CU2AR0m6X/LkUC8/Mor8uHLyQcJXE3DpLr+I5gZamW3todvX3kltRqizp8k
# DATA 1ersDoquewH+f/YwO0jq4s5FbBn5SNby44TKJ9UjhAXNTgYgWBweXk8XYCr27FnElWlRWvGSD0SjtXKjkuf8jD5qzpIiBQepHP7r
# DATA bQd8PBqkBhIHETIYEUe+DZqV56HLddCqmn75HaB/lNSLICuR9QUZT+I081NyAEGPj0cop8d8pPE8VBeXNAVVkGhS/8n7WD25MCwO
# DATA Xr1ypZJQV9xU6ifZuI3QdzBi9R27OqjxwXmAC21UGqDqF6hdxtDDJBmrj9EtAnGLXwJBkwRwLMTTYBfRnhOLy8vzDloUCmhde+SN
# DATA Hx7MmIGDY2iyRINXRs4H7e6YtwCxYiUVBds9yQaTcXN5UTqG16Edw+lk1CZ0DeAz3iG8I9aNwbXQafdARLWU0lSJdsHEC1bU1KoC
# DATA 1lVbENFeG1nvEH2Ke1SOGopRw4IGY0VduyeWjgIvhQKA1fGb9ERj9sCt1T1EASSbkqeQEEWgZF5HX4KDY6igNoTbTev2TS3BScKu
# DATA Libfdsp4HkrfbiZLK0uLry7PfZRsV6XwHuOdtV016GE6zpeyqqBuxuqN8X0RFX7WPhSGUOUer+L/3lyHyye5sb61s/GdjRtrO+v0
# DATA tHbpDfoXJIXgXVpRTRLnue2sHzYTDPg34XCCwYimzjISKjPWw6HSfuA9CBdBTZya8rxX21x/p4XDbo0HIDRs0d8l7AQIFuVyrdM9
# DATA ynI1BdRrYovxS7jP0adBwH1a8hJuNXIeQCJvTWfZqaEmqGPEKicfcH3vrm9tfOf7re9dWXwNSD1MGWzyG2+BPOR8CVJK92RyYmUg
# DATA x293bm1LFBH+eX+ptSwBMu0O7DncxEgManBrDcbo8lvC+0XoA1OXY7QgM4FAMhgU/7auzA2xEl4btQn48W7DQ1kdxxx0EB5DOAE1
# DATA jTC+PvoiDfqlUrq0/GptEf7fUqo5e0POYAZKy4jf8bBUW6roblX9LmNG8XYOvOWDAj8b7ISa1gej9rDFPSrBF2zDAP5JEY2mFjix
# DATA TmDmJqMi5Ye5Y5y9xp8gHRxm2Yi22X633x7BLhiMToRB1/sNrx21cYubcTODMDDth+hU7EAEolMGhtD9ROV0stF+YbtUmVxQzo+P
# DATA 0nJha2oIeYa3Qq90mH53fQeIIJ7E+lJtCQWmt2CaGsmZmq1zfHZDL20jOeihnxVKVvB/mPiSxJVyedpMLi8uIjHskuKcuwBE+H4J
# DATA mFhl5CjvLu3hHl1dXJw+W3yZMHiRIxlqSVVkjjvbInDYwscG+mD60oeRzPLcccd0byI6DLhF816WDUu1ZRNE5BbkBXXJm51HXlbz
# DATA Q4L4/0NigQ9/xTmJUcDBAL+dG5vkF4V8e+2HwMYSQBIQpgo3WS5L0pc/SkIAJLI/V2lfQoqLZpHfcdYvZFeI3a2yLUhxIkqEQFtk
# DATA yeiC8i46f0Gb4mZ1Cc+XsAGt8cGQdj/5mwm/0eoNBkP0JOPQwUqCjE0LLUN4/TrxhLP0euNe3mp3OqMsz9mXJUVJozFbagG6mpAt
# DATA q4W6ysHBoGci8fSA4glrXAWELuzI35HBMjct385ii/RWOaSQUVyt5Cz2ybny2w6cYSwDmIqJ+wmxEl/6t+vXjrXLmVKlcIZ+LBLR
# DATA XmwoERinEDbfYbrbgGvBeeqwh8E8oKjhTLEOrXW2jXUI3S4Js3hoLpJGwdRQX/Q+6RHsH4rPcmAOU84/RI/PpIHz6yiS4uUnD8gp
# DATA 1u6ACk9lzuACNetv+PqZsyFWfmuNoNr/JuVODUkASMmpVf5o0iZl9yEIsMoe/wq+wavHEPBycnamBNfV5aXrybl2moDieCr5m3+4
# DATA lPzgzO7IObT3RqnBTrPlN16JVYRqBObS+WDT/GghzT7yjt9AuDUMIwLn5trilAQqJF1JPOxTrb57lFBmlCeYwNDJIiRRsz8XDpuP
# DATA hbpnrSPRnoyPB6Pu+NSaf2Jpda9WV1fY7HOYmtnVhyK1JBY9FyNcG94JMHkL1oZRJ+3aor9j7FJ07AqKCH9DiumcVBm2imJ1dfX6
# DATA AizQwozWY8059dM8mPEWtn1m9uQ5VTlg60/yD8kP6vdqD7Jer0rYUKz5AmGr18v6R1ndxel+RfWULehAmM9c/Yn0wDmep8OMdMt1
# DATA OC3dvlWgm7f3MQSCBTfoqfVyjIwbOTa+Mhl1k+bq4iq/lPOhB1C39v3K4rVEWUvO9JY5f2WU/WiSob5h1KVzgTNvzgZDHnoqvstm
# DATA o1xO3H1yFhIemlOgdfoqyxOSE2rL8u+KrAwUGWXkjXsM5BZ41/czPewZWwbOtLdlzvwOFOwJf/GxF7YIHrmroWZX6jb9t75soVmh
# DATA 4OvhqHsfXrvfzpgeXLvlmfOB264+yUd1mL5RxixF/Xh80uP3sO4DCuYxn2TIUrYI/x72UVKH/9SsDzqd1jFIOTCp36veYMm5inrw
# DATA 6h02hwEHkve7h4dJu/egfZoHX20hjuMoG1U3B73uwSkqILsHYwkwqj44zvrVg9Egz+WJU43exz/4h6T+ECcAnfjr9jk76HURQwQE
# DATA stb+oHPK2otFc1SORsODFqsTWISDc7CYe+9RqJj2Hrlr+guOzjQGjrpIDFz8OMIo7t2rld54ySIpdDV1sv4phl9ej59g77zjf+p8
# DATA 6uXA4nldWGCj58bmu1dbt9d33ruz9TbeabqLre7w/tVWhrbVPLUL37hz+zsb30XDMrWddmB3ktNpuj/qdhiVL+sTOYIqVuGFMMbW
# DATA U8y+Toy0XUVrMKTsV2e2618/G6NLTI3rrh3BUYEVJ12mqijtt8fpuVSlgX/OXH86LFuV0cAnS/iBm/GKxivygPI7tY37mLIK+9+p
# DATA KH9dO+xiDs9SGYrl6GkDLqu37BdZAN2qCgU4csw4bGzev9rg5Goc5qBsSU85SzKlrpYkLpJ/QHtbs+OZ5wIKPYhsE3RAlY5YMbOo
# DATA 3OYICPVyN/x2zwOsGgyVt6j6ntWv9o6IJJ8txUrjxpMtyHmb5Ac5ojnl7e2pEY4MqKX9vynfXjXf4l6OFH2I3GW7xyNw31H+Z3oX
# DATA a9Ib32x3UXt78+CX0ljFMt+Bh+3MY1bhY8Z1419/Qu16CoEQ58BOYCwye19O1NLRn9GZUdFClDLbmSWVo0oKXE7SFuoUwk3I2apm
# DATA F4uGOsgZe0rJQHjGq3J+ns4WX219VkFE+xMdoluE2RdLj6HTGxalx8BT8034IM9GcnNala1AO8v3XyaXNCKxRU6zPPl2HZ405ElC
# DATA PM+W0giRjArCTsRP/glppdAS//zHAkBFEFWzXGhBlGyjR6mP9avperkge7b6MOoiaNXK/pAkQ1p+kKqAQx71V5bQaWqCqs6LW0nl
# DATA Rkq5rXM/ZCjac+82usiNJEbGMImuCeJzpy66RfLT/GAcAi3L4+AKibhucslCP03TAGUypyj1MJG5ymkhpQM3WvRk8QJ6YX/cI/J9
# DATA jwLd7tVql+/VlDwnpJf8pEinNB4pDHykkotpTIMcumZJd5RvVnna8eITJCshGZD06EPvcsoT5yce1r7oChHIzngUHCXdX8UMWNs6
# DATA dCezZhOPAIY7BpQ7rlgPjmzIhJydE+SQ6kduwR7SssubmONyV+lUnEtQPYdFXAy/Utds0ddHD1rTKwjPpCqPeFhj2va68m8ni5HM
# DATA wX4fzIdB76CC+Mxe4Kz/3vSnMAZPXacx3oinZ9dMLPrqooFtqaJrnvKZPaPWl/5QwxrUhmRHdL1OU7alIaTROVP3giMEqE+MDBC0
# DATA H+OpCcJDDauRLKKriDVQeHK+4DhFR5h6caRW7cy41kMvSX1iMZggwkwtRPZtvLHojmJOCpM9w7Z6RAYAsh6RchS4qI/Y1kSQgYTg
# DATA om7yGMkKc9/smnsap1N1bKHozomtXjjoiicNBlJ02QpfnS5oafclvEKc6Yp/VypgQoTbI6JrBb+F7GON/Xmd20KPetoay9o6HTcd
# DATA UPuMBeOGl56bI1E8lslxuA9Fdkzs0useHY+VaFCR66qF6q2mBMOT8x48Jwc+/K6OPcDADHaRI8AHVTgbH4hjXZ3fCrCSTAV2YDAZ
# DATA DyfjUnt0NMGQATsQPPAjkAAkDseTH7XRpG++RoCzIYwya3G9YmVEVa/6U1wKlq5Yrsq+AdiqfofLrz8cYsbwGbyZOVVolf25yzHz
# DATA QUMRSXcXHU5ciDwZE60U2sm/wfZUYhxpMx93YJw1VBQOS+UFvUC8B0okZx+2MUIauaggcau1VZJ6okvD31Dc531dzM8pY4xH2HJb
# DATA NDTTEMifNXErD8eooYnYu8kdpfCT4UBTh31UrKLgU6l2kUak7R4DT8q1U45qlCIcIaV//DHb8J89ua5Gxlyfkz/TiLIP2qMO64ek
# DATA x6p1804deFhQMoBbfuNy3nbT7pCce39I/yW9BBWnWMDjwQN7OMqzT9e3S3/RRPBfSPn4JaVJmSjvv052X5wsrYeU+wyqnyAQYS4O
# DATA gfqXgyPBlRaq5+zJK9osMgiuylIIeB23rI16aZv8bpeGsedv4uLssrXG31QxH9LSFUxppet7ccHu9wndzR+Th8Y/Im/3/KPowJSm
# DATA YM6tXNShgp0adgKmfUo3rDXX/hRlPjCjNszMa7w1rD3NCjcW0cIxtA+QTrfgWx7Aclo8o1trVcqj+uHznxLq78e+gqOfsbaPpMVa
# DATA SEt0Y81lI4B9ltyk68zq83yHNhEf+0oi3nw0DXAM+XpMLXgvPI9VdBBrI/+anp3VtsnqVBN3v/NzRAMrLV+rIIO6WA5Ck/yIebsR
# DATA CU0O2oMjPxpzvZVkZQUFcZuIWbm81H7/wf03Svc6l8v3avY/UJtQGBlwmF+C68IMN24GN3peO4JNM0RuCX27ZK6KVrlK+aRZd+gv
# DATA r6zTOprismT52mX0ZVJgUsu1lZXa0mWjnLd4l9i9JN7/DiG1P7GuFme4wvSwRnB4dYwnMGdtN2nJi7evdF9/FJzI68nttR3Zc7/F
# DATA fY4qAfLeYg4AfimWjJiuKdsz0tlDYHYewLVSVfmdmEb3D2UI8XNbPBz1YSL1BdrGz9UQ4OETVxHyRMOXX+jQiYNYFGlqirJaf4v3
# DATA nL4szQESnhr/7OWRs3ob7dvniEFPWi10U80t0CnRQlMDUZtP7KqOtt7t5+grmnLOB7iibSgHDb7iavYLsp0UGY/E1jyH4egmG45m
# DATA mIvWSfrDHeFafGYbi/SXvp0pLLox1SB0kQws8uMFqlHLRNUU7LH/LxuUpnAyhSYBx8TD/qpPKE7vMR5dKv4Ub2wNx/ECwMrXE6d6
# DATA izBo24NKe8FA9YhPqARgP6McTrHJ/RnPakZTIoAWGCWEhhQRzIEtn4wHOHt8xw4OD9MCQzORQuT4viRPEbhC+2oW4CsKbSRq+Any
# DATA IRje+LGNOf8ZOblFIhU9GKEYuLCEuDiZpSvJpenJt3b3ylasD40ZLwccYCOUvOZzCRDXBh+jOxoNG9FYxL97gX5or+RIdUpNcMPO
# DATA chBxGddqBB24Wknezk7ZiRxjCcj3x3FvNJPYT2NxsmGT6NRdyrhK1wKTcYvhJwJjbWTrn8Im+5TMDHomryfFSOfxE8XIrjpNJs95
# DATA O+c4lW+kj6kNeN8fl6Q5ZNqTNTg/jelweGxg9uySz3+GDrMcxnNKyhDoYrCL4j4pTFIOgbwdl2JAo9qUrpHWdIhJqqNdmunK4uIi
# DATA m90fnjY18hLF+LGXO5X2oS4KcNq8x+SIDy0sUQt0FoD0twgBQfnbc0CwfsongR6S8y0FYKbaGTu133H1q6sr6mm3vz+Y9Dvy4hq/
# DATA uWR/4nv761jGuMt/99DriiGzdpfs+MV4aCbu38eyMySEzlBfN7TMDsV02nec90tu1leG9CHzkNPdl5ozOvdr8iaiGHXO/WD5IJPW
# DATA HdNCeG7Jc14Nvikfs07MHqqzGH/OoUb9sb+poRQCLrl99mJftZXAOn6RFSvsUiRS0WRn+ozSpz1hrcqfpbumaxqtZpfiUGKJmiQG
# DATA yj+/kZMbZsXBjE7cBKd0Wom63UtsyvOfJWubGxVnfZ4iOgajmj5Kvjdqnxrghq8kkZMEpRBsgwVNOv0URtEVCrLAzRlCIzKpyV9g
# DATA idZ6PzoH0178RAc9R/ofHq1ri1N7azoLBefpWEHMw5wbjTd84cbTI+NUCxbiyuwYpr/w5NeSZ//sJ1tyfMckrgN3qj6ONSvbl3tX
# DATA RtJ8+4jAKvcKtYqZ1kDoa63dfGfjtov7Mh+9M/lbIgy+AccOcB48vOtivO1i4Jze4OiIdRJnlm8y6icYQhllmqHCvj0DGeJhFd3A
# DATA sdDKIsG/4CMqCo+upOJjjXrBgUp1DjRshB5S6aTfQ+kwHw+Gw6xD2hVuHlOP8l8BAlOhi7LKryCIlB0bSvg8qGbS6550xWG6P5D+
# DATA nqX54BB7trS4eu3Kq1ehQ8ftUcc8OD8/nw8hGuQL5ezEQxcusCm8YNa/z9jzhLhtlrSeYKzs/bS8F9XvUjhnc9eJd5PAogZxkvHP
# DATA 7g96kxPMGCDom1UOgGbXenSmN6CcjOqfN+qwynUYRV0eFNTcyTAAL28N+k0bNLKzL57o/Q6B41FaeclCewwHdHx8mp47eJIMBjr7
# DATA o/NoN/j1wXEGrOVZOoYdhujL6Y13bla331q/dYuU4JNRL6ke5tsU3dGo19Hvv4dMOU7dUp3roJwbZBOAOSFf90VS+IkFmTZ1zlCY
# DATA 41GXUJ6vMgc6GreG2ag76PBZyG1gzJCmBKiUiLE0xIA/xi5MNQGxbFCIRYIQUPGtpQHgGkuv1ZDlf8FNxp4dxycU39FMrywtn+xz
# DATA bQriD+Z45+9wmHd3buA6mv2lemiiNiz01ynNzbOAw6NWN0el+2lSvZu88sqZg6N3nlQ7zsObb54Hi7kyay2XF8/LToReXjDXfGLk
# DATA 4DReqy3Xlqvt3rDbz/6GgQAa7WxxtX1lcXklu9Y56BwcXm1n2aurV1aXD9or17Kl7ArQk9f2251r165lr+4vH+6/9trB8sry/tX2
# DATA 1ZX95SU0lc17bosmVqwx1vdkUxLjDxw7/It/cSQtmlYYwoufAi0/yU5gz1SHFFHE7zI4kmNtRMIgHe4X/va6Jv9QnI5fHE4LXRiv
# DATA vvoqv0Lqhn8tFg6oeJsYaOHqQY+Abqv5HP0Z4mXzp+0SC4HcIoFQCqbUIXFEFNUBiRI/+tfRuIdivue5a79nBq4YQrH4S4qxVVHs
# DATA /ovA+SzyaVOxFOgYFbxGSOFrixUMjT0vRHRWvKEtOLBxnJ1fvxD2SeO9xcQGeqj5O4Z0c/ivp8wrplG833zXRjgOnPX34rQgXKNw
# DATA 9zLX0jy7dIm/3VV8DO29wrCBRixmIHIFTqH09veK6iNneMg5hJz3sXMXYzmCFUbuYyl6bOMMwotd9NNPP0kzhFyXxqlHepihEftl
# DATA uf7NeLDvdRVSJHzAy+UaIsyVRs3Xla9U9rA7Lo1qg/ffWGwslcu1A7KJl8peCXhVRL8cKnNlFpVZWo4wFssuYyE3BNIePOKYO8rL
# DATA rasIjkUgDbXWzN2555D2kJ1wWR/ZKDgr/LbgVPDbxnJtaan2mlyNARfx3Ts319+8+10c2MmkN+6iXR1hQhaRq5Cdl17DAHTsLZCP
# DATA BisV1Z/1SWc4ja2Ic8HBGbmBXeUMMYS7Ry6M1P+6foVgfBWZkSpOaqOO/zXPxCezzv/a1gircZXI68yqiDJ+edX4WcB0gOQZB2qZ
# DATA rCeJnTlM/YlrzQ1i3jj+y3JixjQlDJGiljCy6qyT392z3EEoPYd1iiNJg51CdCTnlonswKRmirfWi/Owwks3HT5aa2KMZC9jrEzZ
# DATA HMA8qG0RjUROK0nwDQivufPR4KieT4a4OoSkH+tySLnRHlXHeVDcV6wbQvYKvj4YjDKdoiH2Oa6jW2ovztqQMhTXMLaP9gJll689
# DATA pbuAYXus9+VQClL7dk+BuwQjIyi+4iUZ93I8q0UXvAVmVES56G1jqbayBMTLkK7Y/lyYxnbHwFan7TTGJGLPakOHGFaA/NU6dfG7
# DATA o0JEkaaTvhecu4vWOvuIXLDCBw8eqApj+ArYx71ITISvZI0EokX3QWTXFUO8+jBimpbaNb4o4T7/c2TJMn2dnScrSJQVbstITnXk
# DATA Ib1UWvjLr9pPlUWZjyJ5sngShYcThM6GTUf8ikmZogvaODzRrCNsXZbsJw9PeS4enobd5fxbjUQZS9LBg37WsXpK7hRqscpzKgPF
# DATA scDmmu+OenmYYmgqAP6FxEI7aeiZ0/ImhR2Ly4P7hsceMPfTDq9TwQ4CpNxFiF3ehxP4s4b/WS2Vy15EVjSZuTp8U6WwcoTrcMZr
# DATA A9w2XUsGm7sUeG2Ttd+OQazMRTbYIOaVcsxkMww8jdhwsdhbUGpLCtEWcJzh3PuTDbDTrTGOKVaZx8qFzbuwvNh+zBYTy9VhJ5nT
# DATA WT3sdEeIwlMycSLyOalbUIrJEYizxOkQ8Sz+7Xs7LSfjBf7YWr+5wX9Rmgc7UQP+rfIvpGVySpIw7jM3GQaUu7mxtX5jR/0KkllU
# DATA Ytko8KHJigO/nCQ2bg4mBX6CSrROK6KFYeekC3qSUcoCU9BKDxq4WGnXG3LEiXQAmBnSvSADLWkb+uiy2uv+fYZwvO3OQuhmxebi
# DATA pvkI3Ww6pWnAyMSFq+jjds9PQCDd1U0r4zRMCTdGtFmPZgoqZ8EciGsfKgVawGqgPN3y8iW5SRBzle+4EfOXQ1t3lDZJusHIRDdn
# DATA 7gIrHkA64ebVa4QuvC+SP9FygL5QDkVl6r+Al6zvK6ezh6lA2CjgRjQY9gBoHOWuKMihplKr+9gcU5OqzZ07CxHZMMbPT/VT8RLs
# DATA nOtD7CRoD7iMM5uGnC8UowqodFnREP3uLArLF4NK2qVn0JBENS4uya3CuuminPvDiemzHb1VFHZIJU3ispeaydSLupBtCBI/Wpdd
# DATA 2EHsR6R0+YIwBaxl1onFTfDALzkW4Y8Si/AluRJ/GI18puBDGjuKJokOPFTuxSeUo8HecfsZrDzQ2/bhGPnJdq83eBA64SkA6BgJ
# DATA sWGyBr0OiqEPvG3NjZQd5VqJWtQeDdNasKFteXWzB5IGOFh9B686VlngEvF/addRmExBoZ1jqhtJpHE7dxJucpiPxsLcZyY4YjM2
# DATA +bxzFsncF9uECI3REwSEl5p6kuNn8E+dPCcmliRYcgbnpE4HwJ4Da5B1SrulE15pdFrGcG75uT2YjA7sBzczDLYgem493XovlbTg
# DATA FNkmGWrfoeaAgpLLuNq4LEfntH9bukf8h9nB8tvavDiXo0EPc6Cm+91+R3RdxJIM8postPRn/Z3bazfubu+0tu7cIRpObgxaFwG9
# DATA NS4ypA7hynFIKVkJddGqeiVe6pYLFfdHLjozMvES4reEPaDGaUMAqGcKmlw+4Oq/ldzB2LbxcQb/N8rwnlBOLcNeuw+iqKgGpMWT
# DATA 9mmynyECZNapJev3MxDYVbJMqZBKUoB8e7/bI4QSyZ7HebD4vJNiC+4Msh8itSVwr/FAaFoXw5MWVMZRdg/iNfpTcxKrLPVSL+aU
# DATA MW5YqjE6jCG9m5qqnOIyYOi4EiS0m6kPCYEuaa2mqgBTOlJ8E+4983Rlz45lmp8E8NfLe2r/kIwBksXOeotlljtbG+vbc9aX0zFV
# DATA fmBc9ZKnGBtlPTi29ykDNRU3J6Cm3rXGAz5QKr+6KUOcevBhN2/N9a3L3DsZ6qRXuLboY6oeUELNnC79ZQ4hdwOu7xlTaZUUbnQg
# DATA qrvt6iECUJ+tLGP0tVsbAiBIXc7jJWLf4iuwqxZqL1yL8BTTL71vrV3EhD6gAzHyjkZuxE4jEHYyfhdCr7gWvtt8fN8R+yfK9W/C
# DATA ZoW1IIPijfZwrdORv26OBoQAsDnq3u/2MnST23OuUI9DMdweed2HdXmHCeiMfdEofruRnFGelPawXJsMh9mINh9OHcZ3dB9CzWub
# DATA LZV0vD2k1jwRCDNOBIRG50qGu8YFKMNFwN7whSP9wn/MZUO/rKsmklhYjVjxRVJRU1effAAsv7Exnc9PCewmaCqL26heuA2on4c5
# DATA c+5gh1qUvLhg1D855E9MBQ3NLSODHD9lBge3wHDQIOMCCvViQ0gj1i9MTWpZyaIFQztXA69/67eFaAt3LafZIuISqhCsMB8FajO3
# DATA U67Ew+v3OpMa7mKrGr+eWrt/cBzJhojxLU42pGSe7GvPP5FslexqTL41bliCqDZKF1RElOfUOeBViC04gEYCO6gEfWpk5ngRD+Qj
# DATA 2H0YafGpFQ2ivKkDMMqn6iHOwNcg/9mkVXOm3rhtplZQcg56bVYcRDQUZOngL5Vpyf7UElVKHcNahyouypVulyAigcA11kPcLOP2
# DATA 6IgznfJftsrVKlobMQhOWmf7Wp3WbT7/Ce66qcpqQVqXCg91L4o5HEsnJqoaKOpfk1JJM3FyizuySAAypOeVPy7P0D4pvhrv6Yfj
# DATA Et/kLvuoV9qNZhTOmsA7aVXogYDdUNuMnyD9cEHpNOcm7cvOF7HLkWntAgSiw6gMvK0ENYW+a8R5w5J9tsxmVEeVy7mnV7CA5ZVn
# DATA 79RJ1tyE7/yJ80xJkdPSAxfVtx2ZilJsLl7yPmRJlvwQeQYshUVsqzt1EqSHOMGy2KfU8k4bIPdy0HAc5LhQyVQQofp7YfoiVElT
# DATA M75NZS8tBCKO2qONApjcYLOacxLZtuVivDxLuRo5jbgzmXFWde3Fz/jUeUNnz+cfwrX1WCUyQ9aY48e+Igx2f6L4ShCyT1caJTcS
# DATA Xhr+j6fP61rZpHFoJrbJu5TGpQyswzZq1o4zSWWLu4hUyPraIBu9/L2bbnTI03OqpZ4ys/Jz/LNMFv8h+wLuioeeIa0VzZbHCWyo
# DATA WD4YYDZCEt53I2RuyoWHm0nR4qZN59zFj14+BaXR8VzdQI73kOrlDLqtyZtgz+FkWCMtuJBttFDnXlaW5zMmK41E6ZoUTeZ1EYqI
# DATA fpu8hxoyYou041bYVSu3ZyrWFan1M3VYVZ87qI1YFzClcLZzRNPtZNu4D3fao43+4QBvOHSNq8lvC1+xRXbqDMRQyWBbQoNxJcF8
# DATA niD/2nCLg3EblWvQEcqUKyWgdy2TzELV0to/HdOMLeLSYZU1jBFx4crlYfJ6srS4vHrp0jLtC2oGHl1NLqnnMRKAYxQdl/TEJPlF
# DATA 22DWyUk9lrcPs4RCuOzcTPxFrbDnmB4TO2JwDjERDOYceVg4QTSgcD5VQZ9hIy8/oAymYl3Sa/SoP+kN+kffTMOq8qLG82F7lGeF
# DATA bUuidSqUcDYUuF3YPg3yOymPScdpluukezRSPBmLUeTVczC2JKmWtIQ+fVn7pKKPAq5Oi5azuaw3yAoaNDAdC79YWoT/SR9ffvnl
# DATA N3FiEk58w7rX3uCoewC7jDYLS7/Jg1GXIJa6/fGANg4BNiCExH3sNHQjq0FlCw63SYKXfdWqQ3JAtLKZLC7ovKLqDA7glJfwr8H+
# DATA D5tqeOwpOPogpZF24Yw2/UNM0CAyLZ76MlMJV4PXTOOwL5ebyZKLltrm1M+sEaQqaiSDs87LV0JwLa/bE43HNfwapNT2Psixk3HG
# DATA ompaq6WUDbYdZL80O+hunw5qPzzVBCCKME7YMHcjjaIcSy+6OQvJijHRjxm1LdETBo9kc5en9Epv4n6M4GA9YW+kfs7ZzGjg9qPX
# DATA rV2cVHnPFPXAInMBVdMHKaHAWrcbjtSnblvMM4jzWbrEytPYNNqCm6e9jQpKU0lylh+0h0gBYKt1otKYO2WyeFFTszWF0+DR7/Y1
# DATA E284tWH7FEHTPEokvYxAgdmT4CaYX1xEhBTkUXPBQImkm5+p1WM6AWfSGlTR8tW4uT+lH3jdHk/G3R5mPHi/NcnbR5lazdoh2o++
# DATA 7ezQy8nV1aLr10KngtNxeNg9wFxfmBrvfSKywGadMOy1d6Btuh+VP9WtLNcBnVfuVTga/kYyB1xgQ6rM5vDlCZx/A4ar/vetZP3h
# DATA QW+SU2FMRI0HaDjK7uNMJ50Je6uos5+zVxVyouoCYbeshUhya+xyxVlZugvSh/spEXcG9GtM3YwHx7ABSrT+1pkgb7+/ThYHS0tL
# DATA bEpZHFxdjCQyYMMds/ZFW88k/9al4+dtv4dJcS1rURtkxC5aaOSzSnL1ypWVqwW5nIXeUC3FKZoLV/IBzNh4NOnjanQKclTzjNZw
# DATA abISNRQvZ6al2iQjU0FZqe8Q9sdxKfI6rx3mp/2DkioHk9gfKNBPDRIFN5h2BBmexrgeS3+sto1De+Fv9iS3kFvRWmO8xtDtBIVQ
# DATA OSgoPlHK16p4nEex0jdpP2LlaDpHvO+m/XZjc52eZ6OR/1y4n+4JYUWgSbqNZiWCRx+VljCkUxV/v9vrWcVrGjxVe7fyc5IMZZIJ
# DATA DwyKaAOh44sYAMFP4SddOPOKoyex3ArX6R88+rDLcAtORr46SrokL2NA9DRUa5t4UOqU+Nx63em2j/oDOOoHOQOTqsLQFB+upasr
# DATA 11bLtU5GKdLTyfiweg0jn7ArObCPnNw3jbaIlfgt6pADVe5BuzsuKQj8ZYt+CK3EeK0bg0mPOatDEHyZVUZiQTyePQajb/TeOFmG
# DATA aBoDvyLk27jJOeHu0hvtPgkdcOn0TulgWXfPde3sYB0RIOoU5d5RIHXUl1Ba0hsdtU69DKjNJj+Qk6K8njFswBql6N6w0Z69WWlz
# DATA H6Cuzd4bFrr/cIC7Jn63Fews+1WwhuJ/3G8P8+OBfShISwr9n/SbbsIEzqfBhZoFNMoGXht7qgzfOCEeJmuJ4LeobXHSfh/kRb4w
# DATA ETiGcsAz67YP84bRrbQdfjQBdgnqOsi6Q3SfkfoOBscZKQvV2GrJFswdgT69n2VDZpUjK99rn8J/gQwPJpRKhUfCgLmkYMakETZx
# DATA NWC6aqBKd7e3V2GXYmHC5s0voQ6X6ZSD7as7I8RCo/eKX5GlftvoCByt37PEdiMWXTlOtW2S25r0+8QDBcazf9eQ5hrd/CtUpRaq
# DATA n7927ISCpWSpYyldjOhePylCKOJB2J7jnlFUdLBWYVKG7mlbIf5EuUVSNLPARw+FjTZuXS/ZulzR3r+YEwlW79m+LUzBLwhjQIFs
# DATA Ra2s3hw/mqbgT81MRGQCLQVYzmh2yrSik+ryGTDF+MGu0kXCLqcp54euWtxlyad6KxnFL06+KGQL3Gq4vr2oN0HhrP6R8jv8fI7p
# DATA M3qcYBIt53Ccpo5km7WIpnPOAh7NVVJjDYUZW74lSO5pbkTmfmcIYjpJVChQTLr5MdHBpL2fI7XrZUdtStmMQTZuZWY704XGrFUd
# DATA 4VPwMoU/SUoTliWvJbczzMudPyBfHqKWIOyji4cvb0259bVdngbKnIZlVIu9LvRi/dcwZ41jlH8aXVzLpnOdnaEQsPMrspcJXC0l
# DATA 3SVI6Q9nIN3HNXjqFJEyCn2plD7ykuyh0VFvsF9KL6Vlb8eiLg85LMwD0MM1KwXCrEor4JAsnLeSeqPdPtwMBOVpEzk1Xwihaf8x
# DATA ef6P5B3xB3SGeBzO69PYoZmiUtRaDRw0rDXn/bZGKCo4llCLNIykvrVNAZait3DAv5li5uMd8fj5z57/VJkJY44vtMdoU5CztEuQ
# DATA vQmgAXmyeLBYahamSufoWaR9CmI0dgr1JtOtQ6bJ4D/Ln6lcIc7SclQeZQrAdZRpSABJxlWjG8WxD6qoY+RVot84Z4Z5OpSl8OAI
# DATA eroVvIbKle5gkmO/rMdAyVCtchqcKGINkWMomZptnwR+H9cR87s5Xe+4cEsyWPEv6TI8YsOkq7TrHmX52CvLIF+R0gV5ghRrcXX1
# DATA nAQKrHL6QfduQoLTV3SPYDEZAJMT7wJ5/ZK9RtHy/akQVo2V+0uEvwy2OzoJWpNBgZQUb0/IeHV4V384ahPoV+RxVSWKOmeZUK0a
# DATA zw9nKKaNuz/pd3qIxzi3a6Tdq5dmb/06qkR4Sgtn9J+9aXmiJuVrzjvC7OxTlWn6MSdas24pdOEgXwKcUJfPe/aIUhBgNT+hZ2oZ
# DATA LPxRBPykih6jU5pJJi9pDx67iU+cDsY3mDqhspUsOgynBv9q8Rb1yjF7PHWq/nWuFHPO3PxKZ2uBQVP6Bngh9FcuI3sT6gxsg7ym
# DATA Q8n6dq5PFCtJHwd8GnEkXUxsaymm0VU5GQ4eoNw3yHOMG0PW6qA9YrNEP3tgVcZCguV0mWxO9nvAghHL8+B4AC0ocVOZDtv900R0
# DATA Lxh1ULM0OlxLlyGXLcR3ZH0xkQJtXJuxIK7eMBPBvWK5QNifSZSO1SDl4WuKezVF9TVIs0l/iu886i4wzVPGJoOGb4GgUCbScsH0
# DATA k24Q26vgrzutrZt3bt/6fvIB/1Kcu35w+8537ty6dec9d0uOY8RXq01Nk17mYl+JYn3JOi37S9Z3kM63BZI+SM8luXQEkb8RSJJ/
# DATA UniQGMyHvcHpCUeSFkVBe9+ctEfvk+CfbqmKk//nw18TI6IS2xuffjxril2DA3avL6BKAnukQpKNxGelHS12mtXpR12Tsk6wbWc3
# DATA VU2xI4y7GioenBJ2mzvST+yAr5VzGXFC+MAnWrxbQ/87vodpcjk2vBDdLq+1O4wHxAfEHCLLNM3pps261amQyVxSct4JiFQs/VfY
# DATA auxLQU3GhE/kV0WLDzvr2b+Q6xmuNqea+Jhd0MIQYiz8P2AHIG70T5R0Y90u6ju7fT/7G2GbSPYw8aJrYO6F3TShrwOCZHdDYb/s
# DATA 7cVqhevATU8Ot9XX5J/3iRVwOL0xJmN6Qst7TrpH/dwKg6f5vIy2kMQO/UJ5hjh3Vkd9RWorGXBVn6Mn1z18frqIcL2UlKjOIaVF
# DATA pmRkeO3XxIpitY4zQB/SCRa/RAS5t262WqKSAtAtCaW+pKyUH7LCR6FXPgrbRZTLJ0DA86TaawcgSeLq/kco+ClyCdC4fEJjqSTG
# DATA X5JSnGDnKNEJBocS1KWEED2m7YSz8CRR2eSePa2FDaa8Fw3+uv4GZaqnUinnpHtkdjT7K+KZUHiC5XAs/yellfmKgNt/5sUfkBcs
# DATA VBlWyEBqYW3YySe8Lf1YBticYT2j7AjEHZQf4oPm04pVkK/tQSd66OBhwupjhVSQDCnGimyNQuvxaE1gRasGFCh+8PcisVwGibAS
# DATA ge7UiI3VYTvPHwxGndr4IQE5WtBhFYXyVWFgrorMYkWEOfwD8bXcuC+XuLHPTygi6tOhYbKcYPiASFI9VtADM13Cb4jRvuyGcCNF
# DATA Vw2z+FqoSPGyMGaoiev2j5piQis7bqhEmH3dCqcSIj0DSAd2FnQ84N/ZuLW+jTMcMLtmuNblErGOkNGdzNTukNlYK7PhXiu6UVwn
# DATA YAfIu6dEk07+sveUIN7td7KHM+6c5z+rINX5cWJc0jXZosQbMUKepnt2AlPZw7Q9GelCga06FiEQMzrGHdccOHSnNrVguiZPmUDR
# DATA oPi1JcIoa6F5oRffsxxSMxnH4ZDigj/xRCaaKiToTk94FU0VDltXhHoFZx3m+RHBCz9yeDezKYiZKai37C5yYR5Xuk7VXU41MzPm
# DATA ZHUxbVjQQuo+5wD8PZ8Pm927Yp4onFCcjn9zdxFeaXPPhIB4emq4I/Ls9gZnk8N3CryOiIIcZbN6/Bu+nmnP/1MEaLohjMxRNtee
# DATA mL4vLERrb2KCBubdHP4GCZqI7BVuzOP4zEmXE2zYteDurAcQL3A110SolVNd3m2sLLs3y8wzHMZk8fpHj7MsMO+ISV8BJHTSWZVa
# DATA GyAYxwWWe579Hl9W3umxOuc66mbUhYfcGqIF7lwn3tXm4f7IGiz/rvhEEjV9SNopGlpCHz1R+QCfPQ15RtXKt8MaX6+zUUswjauX
# DATA 6sJG4z6lAB+Xt4zmIHz2tILaKK2746+ePvucNfssNT2JauXCziIjJPPxuzn4Ucbjlt2vhPhpjCcn2yZEDz3tj7gRnMpPpeQfdByq
# DATA k98nZHN/YwkcT0SCeQx9+4zyZuHAOV2SiBAkiZhZEoFQ2fCB7Vfazaj2DtgEBT7w/MdKFhLbO6kNNZ9i5eUUHkbRijj3QhvTcC+s
# DATA yiF8NDm15LA9ImfRI/q7tjY6mmBTm/RGa4LgxDZbLeDBW62y9SWK6K22fFJKB8NspMKMDo4HqBdpCj4rYjQSL4zKwoEkwxiP2v0c
# DATA EzoTRCjyOFVht+kb+28GEIVfFEigkqu3R8RWk8tIVQLWqzY0GYOvE7AV/n3E8OtM3FJKM5QfV/koSZb27uGp9cAhWQgTGjyU5A/B
# DATA c+k8d20yPFLZfRGRuDuuWqnhMTETatWtRwo8vmqloEZjleU1QQ2K6tR7rFyxbB+Lkbjy6Jp4urGhqnTAnqyC19L5+Es1Dn7rTMYY
# DATA EUr1WhpQHLPuKrsyqxiVM0R0l1WrKl73elEBFVBZWEC5IE1txsiM9nb2ePHiNiwYyWmtaHy/4s6eEP5q4Xte+OL3srE4O9jUvmDy
# DATA i3xKTSNxcMIgyNFR3kSl+tSxwU6b1jEOTzWrUVjSOtNVJ1q7oLw5N2Ita6Yzekq7ED6rEv4KfNgmq1ozpU3d4kzcU5skGOrBn14H
# DATA AspWTxhVxmy7osSre9YQcy8L4sxWJPOPrgCzPBQvAn0nWLzBp5R2ds5mFVrui84QXiZVBfj7ApUwzXY3R+Go/YFSvrfp5Clyacy5
# DATA DZ1P+dzP10uXtw66vLQ4kwjR9Wr2m0qJnJJSSNI16Rr57eyVutBMY0qt4rdoWjOCp/jsS1n6B0vnBu0Ff9U0R2IAQ/mqKXC/oI8s
# DATA 8FgT1azxRrw89tZnKkhZ7GP0ELEOMWqP0tOXPeWU9Zk2p/no5dTUBnYZMaM3126v32ptbL57tXV7fee9O1tvK8gmP/A6lmxekFGE
# DATA OBrsmGi3LM+SspcDnBKGJxmml8sdVpqlqFJK0Dak7yZ/MAvD1R4Ow8OTyV5px5+g95hCGo8vosVOmkVEN+2WBgPPS/5iTq9SmI6G
# DATA Ow/K3OnXVUmCNZ+jxxbT0wi3VlCjnwskDnfjd81fb8uo1t7vkbIOkSXmwwQj5DEDfwWkYO3WLRcrzDFoqjyKJBozEoj9emigz8gd
# DATA 34df18cFp4z7azJDS/+jGZEcdAGnExrX3owimp6Ec0B2EAyMkkDi6KaNssNoboLQMN9soqtFLLfknNTAXURn7uRMnsKOoBgQKcWn
# DATA qz9Ip29OWwIy08sPWvgy48iMmsHMmFqfL6ZcaLMLnEcREJjwiS3ge/h7eVAWYut1cc6ptYooP1TswPRhxkQv606JhIdckGhMFeIs
# DATA RYAUs2NKVDF32BdZRFdqtdLr5tDYuCUvWnIl57FLMKSa9EM+Mbfj7CRipia13JpcyAPe66XyPIOKaQmsPVqIZz91iGYfXuzi8ZQB
# DATA 9lnBFy154dzIUxa1aI6nd8LXP9jWJeaonW5chA5EFAU+jVE+KEUH2CYJzHYRrohUN9/OoyfSnPatFZxG1p9XPLuVoTPmMxP9434q
# DATA WzFMQGk6QnJ1OULARAJuxTaQjaXtkIzAfX7a0CrJrBF4DsHsFN3tDydjB0eHPJAaxviKYig74zYcv0d6GecpOULOENcp1JdiQqx8
# DATA fkXbbJrCysmvQaXm2kFzHdmpzcnpnW+7+iLHrGNaqF4Lzy13wIFRp6JWN2gxKtYRlH7NsO8jluGMiXJ1qdZa0PMWP78QSdGq48a0
# DATA 3aNKlWZxC1YqrygZVUkxcHPPGGugr53eQyndktLTehrSEPohX87oltGv+1xYBTOFEC6TKhLbmhedQUko6fdZX9f0U13WaucHKbWm
# DATA 0oaolByR3q/HM12hAAQDvx53xEPeX1sTrWZtbO29+YTlwmtRWzmmbhE+uVCsNO1kar6Xk7XxD4aZD+cWFVEz9kuouGr4Uoa2LYUJ
# DATA 1OJNOl0sX6QDyrIyZx9UFu4/dzdmrpXT1swl08RzDp3BzKaJ6ccmi12uOR5UJ9fR/IqVS21qHyRzn1mDWQyb5L/KTw0yAfxdY2+y
# DATA PsoPpUUrl0SL6GurZZ0xiS0uB3XqfGsuOmmdE2FOcXWwwnvmAWnGsOwvyKWTEpmHUXu6IzVxhKAfpWFF5Vp1Npv+zHSVg2RdjKHr
# DATA 1nsdDHflSkQRqXKb4s9SSAHczHqa+sbS2Rk7gskZMEsiMx/ptHdNrwH1vJI4ufmsYs7zcqAHmpXXD8ReyvlD5R5k+2gHLw39mwOm
# DATA 03HQtC+Pok3P9uXwvlQXDb0vzcVA6Iyj9uU4lWBzekxrCpyCRUQtvEJjL+xm6HbRyQYqDDmrG+0P7HeRvRPdZ/ZDO2FjJZImsXi/
# DATA hAs/e9P8Ge5yt4p1BMfbxLBxzhU6o5o5+JXrL8YtKB8HKzpiWnKkppvzQ9UpSE8IYB6XKyNJK6cZRKgQpt6bNwWfjWtA303N4sT5
# DATA yqfKwbMtHTHIu1iWO2gsltCuOA9XU8Ycx9iasTz0pS0mBonLApZ7bmZcqc61/blK+Ylm5ICe1uHA7PPsNybagVyc/0ixsh+jS/PT
# DATA 6RlUgnQA+j6dJdmnjWBDS8qz2GUbv0liH0TToauvkHA1KGNTyXBLYSkm8DrFcwv97kv2q3LMwtFIukNYG7Se1bpDLQVqjSgSnC4Q
# DATA PgtzpGiSCMc4SCMamIVU1XsFMOWSqBQTNoVZmooCyHxmHKjkfbYO3UetFAeVTcOg5xqs4LNi1Qf5a13AZuslYla244anIE3ZxN6w
# DATA bujzcMnE66WYagkFknJrgcRpVTJbelxYgHZbtJVaLRp+q4WbtNWSCXCiPtmbz87hGsJ5IeoaoXE1pjHp6oz/2/OfwuH9lCOnClxD
# DATA Z8YRUXNAmZC3byL7z1AlFlgaQY9tn+bj7GT9YXdcWnIGUTL5ZyvJ29mp/IVJBuRPnamWcJ7+dvvO7ZsE5ObnrP1WskGqTEra1u0f
# DATA 9CYdhaNJmdjyRtIn3BYafzLKfsiwVRzJSUHdk14vwQZq3/D01ZJn/27ivZ//nEGfBIRHh51VXByon3G8vEWXOQLNTVf4/GeIV3ih
# DATA 1fir/1/9Dw7Xfg+vWjg9teHpN9IGIq1cXV2lf+F//r+LV1dW9N/0fGlpcWn1r5LFv8QETDAoC5r/q/81//fyyy/j+QGiyE4YKlyc
# DATA wrNVtkfWTXcRiHaU9bJ2jtB5jEqwVFuuvbZcW1jYOca4D7sgJfxNxsdwPRBEqQQVErB09wiT3BxnvSHFLh5TZvD7Gb4dTI6OF6iQ
# DATA lqeTnRubVUbmPszaiHxHXDviKpg+onEBnx4DLwm9yzAaCf0NOjXoWzYiyIYO3KT7eIMiemN/oJ1IDuy7gWDAH2YHE0aTQTRGZEEZ
# DATA GXcB0dln3UQB2Uh3Zo3nGO4iu9PpX4jQODGdBz/M/wPO/6tXryz55395ceW/zv9f4n/pJM+Er06vLyzAQcjHyVmyOermJ+0bvS5p
# DATA cfhXck5BcHSsS+nfDOlh/YDKpOXr8u0PH4ztYsiFPMj22RJX1i1s37izSen27lBqV0IH//ustMup8nI6OQ2VY8KPIcgbCCQKPKkE
# DATA 8qgMe0EclbzPGxLfUFwAOXyoZg97eDjpM9zTKJvkeDuWRoMHZUkMKHit8CT567/Gf2qSN9HB17AbokipFEobdSd+BgImTNDamD7t
# DATA Iyv1wQeJ8+J1Sq19Ezn1cjn4Pj8AWSCvAV09QsAKqITnVD354AOHFZ/rm8vJkhqVFBXGMHejHRuclcnplNSELONpib5Omq9Hq6Lf
# DATA ZZjp84WFNiKyJHrGQTq830URpMS7q0LpjVRyYLUGqNx+qf6D3cXqa+3q4d7ZtfOq/nv1vLqqf6zAi2uvtff3nCfq76Xl81fqtXGW
# DATA j0vYCs4/5gCyJg5z7wwOVWril1gzjMmAUizMj9XcfTtZWS4jJjXsDFw3AQze6JO8ru4pvmDguw4cmm4b8xReVwitsG94L03fSXZ5
# DATA 5YOMwhS6eiY8bbX2sLuDJy6vIY7i3X73RxMQ95IHeA824HjTeM+Tc2m8Xk+2snwCbVPqzaRNF3aVRDGF41hRLlXYHO3RU5X7D7OZ
# DATA 4HAGiH87yu4PDuQePUxG3aPjcV7Ty6Y7DNvsJX2+1NOyWmGafH8qRYmVEC1JDo7b/aOsc10Z9Ykb0FnEHJAOju/goXLaqh4sJ9be
# DATA NDMIC1owhYTPj9OHtKhh9ZD3Jq5ZJVGntmEOLf6n1h88KGGk2dJicilZuXoF/nvt6irdc+gRTUejkezWajU+QBLk6azNDrJQg14n
# DATA ORq1YTgsloHkDyMfDjAbD2bGRuTOCbBNsA6EVa8RPmuwtshSqNoGnNK7jbunfaCBPgnN3Flk5MG6tE/HpyoBfXckbFBsQdXfcxEP
# DATA ax55JQpmX+kqeO+e4ZyfV2glzmT2rMk7P3eWWYg1XEk15DhLZ7JkcOeNcNkaRHgRJ6uHga5rmxuWVrDbhsV8B61zh73BYEQElLdC
# DATA Z40SiCHqPKVtX6LF1B9Cdwoo/BvJGaKkttE20sC0Atl5AhsKCgYtqY/Dhs7LyXnFcoNGIlSBM93uHQ3gwB6fwEje2kb/I9pDU4js
# DATA dwajDSZLUXKLMNP9DukabcobPFQH6qDX7p7k123AfOgWP0XcaVgF9nExVZimznT38TjIAPZgAHAUDhC0EKqqX0rWkk738JDxuMla
# DATA Q7jLQHLehx1vyCqmD8uBjOFZVFu4llyqJ+eOhVT6BluX/yJHDL7LcS/gC7kC5D3RzaZ9D1g3IJ2vP+etZDXqnBdD/6eeHJv0K8qP
# DATA dTXs0egTY8+Lw/iUdfK34HK26tF3tKntPDyJM+532q3cAWIfa2weoBx/nQksDRBpBSDfHh3d54zpTcw3oeaH54VrR/BOODfAhpy5
# DATA mzIykwPmLNFUNMGEJSXmed+ocVXvsmb0jRqzu2/U8mEP5bpaipjpyRtvYAq615vJq3jGQ8tNpz0cY9Zx3I8lzRsT2lt7OKyTyp2H
# DATA mNcVYy0fVYdHabnGvdk8KpfOomYLGESf4S63aWM29DzBRVi7ubaz9uba9nrr7tatCkj4DxvJcmVGPTsMIf9Otwe8cQNIT2sRgb+7
# DATA nV7mvVrhV0F950iV8oPj7KTNI4fWS0XdKtfyDLGpN9ujNmwpBtigb2FpYXpTiuw+QJrmtoQUFFPSwW4HbiACfENN2/JMSdba3qqK
# DATA xrgwgj4HclMc1IDh6SKZ6f49MzrIIiErwuQtsceVhgeiXJJn0wixPU/GaWX77pvbN7Y2Nnc27txu7dx5e/126+7djZtu8bXNTXFs
# DATA qQQpOqZUt7V+F7pMlRoFaA05ihJzXHCOvNwirKvntxJMb31KU6oOIB0zoK61jKeyCIT72ef4iBA90edEo6L8xMJBIoPaF5Rb3OCM
# DATA BJgpca3xr579mmxycbRQH+GqRnF3au4edsc3yEMkWYJryRqpIEfKWIUQv0IOl3ScSizt8AnHq33ASfHOzBaoxHZDRcnJ59cX/gL6
# DATA n5Y5/X9WVfB0/c/Slaurvv53ZfnV/9L//KX0v5vER5m1V17hlJcI1axwbkmiCNQnjpSVdUACo+SVYgVCSnl1Vf1CRZD6e5AvUOYA
# DATA 9H3rdfeV2Qh9SVSRUab+QvOf/lsnkFFPxtnJEOU7rnAygitpn8NeVa3oEISX9YKumqNYBPaDXRDJ+5s89FmDe9iZB45Woc+a37ff
# DATA vHXnxttlk48TUWc7nIyzg1gQkoSNM3JadkfG7yeMWkTv5/deai8LoxIL1bZbG9tb698t2QjwDiS8ynuLCZ1iGY6MMbGUbtx+d+3W
# DATA xk25VRA3xcVE86CRGQpPNYRssaRgOFukqYILPIOnpfJ5FKN+8dVXy7N6ZHrSegdvqzfXW5tbG++u7aw7iRToapIJNQmsrvgJrLSD
# DATA 6YIT+MArT/918qfRE9ki0cJOYiLLZYDekqsCLUVPfxAuxIxFUBlYeLvWAnda6bTaxux1xZDPSvbX3jGF3TUlVY85rFSyg8gI1G8c
# DATA xPLi6jUK3b53j5Jx2WUxiHYw6pQOyqgPW8FH8hO49KXlVzl61P6qPM90cHQ3cVNUWjxDbL8uCvCUjqBEQHHloWOEmkzG8vIBxUii
# DATA 9PEA7dxJMpuls0uXxDlBOVxRBFDob3UenFxTncz1CyRPis8WUJ61W2qubq+9u7Zxa+1N5xirAHcOmrZbvc1vtrMxKnByu/3bXlS8
# DATA X5tOK0HkwYYP1c3h0PGZkIhSejzISSG/P+p2CMoh7aOvbdnJGUFtsELU7y08ZadtTHaCpxrTtvszrfoXy7mU7q5V/65d/XvMgWD+
# DATA bNWqe0C/YKOep6zYu9CkC/JAweSb7Zmk6LDZqFOeAI1YqiFiZYuSk5X6YbvC6cmQBUJ+f/POFrmxMwiH9l+3PYus9vWfmHOH+mGf
# DATA Yw6QJrwA6aN6RXXBfQpVqFvVkAZ1DOFNjSQ3e72hMoKVIngCTWawKG4FmgN4hr+Vbk79Vsiy6vePJhnn0cIfh6P2ETEfujBcubpV
# DATA QlTn1uglXv5AGxZfhOS4A3upqcaiI/Flt02r+62dnc1tqXlr/X+7u7G1fjN1bh2tsx2ZbV1RVQOl39y68+Y6kjFgs1hvoRKOgzCx
# DATA NhkfD0YikzaS9E0QqIHMEJSgL/69t/buemttc4NvGhAvKGAgWkrPhMDXvofwtXoHs2JKerGbfq8K0suD9qiTdfAvcvNK4TzVFuH/
# DATA LaXX4yU3RwOg1nuJnlWUljytJW51YtCwPR57e59WlCT0Nfz7BkPd9RBtoKLzhOasQUXIChbQ6Lsa/RfLXUOtKkjkSjUkqjVSrueZ
# DATA 1q8dZkg4ZsyRwI0D+ZSBYvIDcdRPSfSFTYm66Havwd3gH6yFI8OWarg2eF/Zk2T/cIxU+wA7wHoFVLsik9dcRIiaSf/9vLm7hy+Q
# DATA DHO3SzwceksWGVX9/qBzCpOJn19u0msxZV3vHpbw6eurlygfEv6nfOZM2vVIv1TF0LNz7kttiAls35ygwraG/HmJnoMwfK6nmdzJ
# DATA muRFxlnSpTi8PQA+mCsq18YD1msRNwfMnJku9u384AOlqaXfLzWb6YAsy2Sp40I1vaReaf3C+iw69dYQF/SZdauAF+cqk0RydtCD
# DATA M6g2H+1HHPv5Qok2d6ncfF1vZmXsbvKyEWWvt4fdOhvD69oYXr4OAy9J/9VT5bqJIxDVdDkyAI0VdF01KwbwsNUiU7n1LVSfN9dG
# DATA o/ZprZvTv4JIkZffUIZ1+bcm/8K30PmX3I+wnnKsu3aT8BmW213ce4M14nP3uJ5eplDd7O7Wxg0VmqIqE+06EJxyqaxVVrAuvr7K
# DATA 0iWxD6MF76Ox7R8hlKXWTmGpr9hVkZMVfMZPo5opuhwqCZQheEzMz8NZwVgXZhogFH8bL5iSj3m6L5gyX23VXLqOVIb8l0hkgAL7
# DATA WUniYowcIAKMXDpAVzgUv6IcrIQlKpagQiFD2rAlDHo07bLcXPvuemvjHfxvyE+RaK1E/9pOhoJ9e3R6UwUalRhkBpMVq7yatCNo
# DATA yFUWwQ8HPSDQTn4NFcLHr8oCDaBUYhh1aDosjBmrQCn9QRq5D5o2+8Q60sj9S6UcNWqMZS/JSjhpyF6EcQ/S45AtLFJ5sSzC4r/P
# DATA ZcufFuv//7b37s1tXVeeaP/NT3Esx3MACgAfetiBg3YoCpbZkUgOScVxgwgKJEASMQggOKAkhuZU7ExPpyuppKbr/nFrqrq7+t5b
# DATA 92/FsWPHjp2vQH2j2eux3/scHFC0O50hEovAeezn2muvvR6/RQ9y2TqTbCj1FhKXzofbRIi17j6mE4eIzzKnIUA36sGToqLMBhTZ
# DATA lMCT8Dj8i6KSgxPkedoTtMkwQRWC1RNxoBETOy6ojujTSjFf4znXQblMMK7l8kicPvCo02WYVxOOkVqRHpOSNgZ4XUwoElisB4GX
# DATA XHAspC+5chU3ncqNHM3b6qvrPJ62ZIHqV1ZX69vbrbfFigXxlnKE4jmd2A7oCTVyEWbqSWM+XKNgWVu014r3BT/udkDH/gRO9HJM
# DATA SPv4ZpQctcfk/RFRuiLBgU6NHMzA/QxHdUrYBieIOZ2pNQwpxhkQ7UAqdoYXwndo8cdVo2dxYN2LB7DD53My8xCUpRsFLAezziUF
# DATA GTdHzTCxvPFd7jfBmEn8k2BBw8kRJGdIKcfOv8Zn+VKEL+kUT+bAVKAkyI0hD/mvqKS+cqwsUBZsBQMkEoTNWYxTJQbj7Pxc7iDU
# DATA oaqTRLdhhaPBgeFsfl6y4lAYG+dNDUSylaL5eZq+88Bh2Rg6jW5oFkyQLWcxOkyJpkuCjqHv4jf8OS9FHtmUmGb0VumeG8U1s9V8
# DATA v0UJDKcvQbFfSj3EIwhxf7y+/XgT1APqrOlrgiBrlwkWp4AQSxYKIkbShZQ9JQ0LL181ycIPqKLUXLA1kPRMPQWtDmoK5fJH8GS9
# DATA gQO+sKXlgQaZeia1KRk1ypsNCPOSNevNiq5bDXil5vCfnMO9urH+9sO11Z3AMJuji5FsZ2Jvm4Cioy9ohXK2U/VV+Y4x7u3JpA3c
# DATA C2BJfMpAzP1YJr+0s2Ub4yAL4SGweyZv+u08zwpUMxoGDrQFKBkPeuLdpNCY13XCIBeL3mpWXcBwMH7achhByCPiD00r5x4y/ALe
# DATA KUkfQI4MrM7Z3EsRJ6VPY8o0eIuYC0inivaqyt7d22w5wPcaMUU6QGI9x6JA2STI+xCVZvwC8YRmiqxIbYI6S/IFXNtNrzjO3/ut
# DATA +f9z1OeVhwFl23+Xl2+/ftux/y7fvvb//9bsv9ung31x9h6AsRCCU8jTxvY8Ho57hz1Mrdw2cxyRC55OxIDyFQp8mFnq2cSw7vIV
# DATA zpErjbEH+4NJX/4AWE3xhvypooGv1IYMB/7LWIt/UH8PFJR+7Pvcyvb22oP1R/X1HYx8QEEEEhWN4x8X3qqSu0cj2p00bxbf8l7H
# DATA G/O1yvx3YuBjlUdg0dvvt5Mkuo/LkbYaveuoFBViXIghDobjY3BGYo6Vauvjzdc8hhNrZCsfvR39bXRnaZn8KtkpCxJG7ya7u6+9
# DATA 9erus8XF8u6zpYPdZ68fNGNmYZ4Vz2x6TB1tsWqdt0fHjMA82rBH0BXfGGHERacq5XPaEhg8h8wFCPES3b59K2iemL2D8Cb1UBVS
# DATA IT1UIe51Bu1Y7SfFSh8SB7Np2jqdWwHx/LUAxVlRwZo4DDwioA9/287belAJAE1gXWD1vYPW3LgSywHD/olL8Fd0rEN57cAlEnJU
# DATA Ym5u/Q0Nfk5eOlBR9/sFJzO5WDGLz6Q37M0P4JtYNzFAf40nRT5KjFULDEdMr3REb/FraLDdT9TEX9Hqd3fpXN4pvpWrvktQPWeX
# DATA lbaqRrW81JRkTKkG5UCi5QqpX96T89KXriowLbcXaVoqsTxcwW86AuqsdVb/F7jjK+W/F52ttP5buXlTXFpwrxXnadghoeDsPWUB
# DATA DqmEjCKGw410qRlR0Iglt5kJeLFyk5sFEuzy2VLjzgAjgCt52ixORytvw5F95504sPyuwg2I1yjA76wPJ28D/o+zVMG7hkeiGnJg
# DATA tcBrsC/fqH9RYXYHo8Xl29E8/THuDgByDGZjyU+prZ+a3XdoeTl4MMs3v5j7sz1puz5DRhduRktFc7HB40W7m5ejLZ5PKE8shu87
# DATA EhEsjj7oD8kzxV4O0lelogKegbG+H0/xVnt3SxLl6lZ9ZWcaxZbkmSONvto3U+gr4JaWSmyKlF5uFj01NsqSEEOz/z7XWeJr0LdW
# DATA /Ueiu8bv9XueSvQevNsbHK5tOEs0pX2PN++v7NRb9x5vv2dpOuUrp71uv8N8j2fbnFvplYRQHeCSlBSQGDMdkxRpEpaLTsGHGZkI
# DATA UJ90JZhqQD+Ukp0wfdjXN3Zaj1bWVx4o1ZHSF2aknzfZtbru82x9y2LcugbrmTCE4SwUA/IXZq8PwZ/SbCCilPGMDZw2Z7JHU8EE
# DATA BTNGkJQ6lqLv1ZB14M0i/Fq6myaeOGWxgA6bd0BwoQ0aHZWWSkvLbyhHJdvzCqsNVWhUxv1Nazrfxsa/cUl6IR18LTrT0yozT1ZJ
# DATA EPBvGGIBwj+ez2m4QSzrXKl3qImUIxQba4q/yDbN4ukZdxNQ4kgGY1EAk8ZCxU3BM6mYlpTHg14IeCd7DFc3Hm1ubDtq2wBn8U93
# DATA rMelyBmpni8G1X0zVq/FIZjOBgwW6OtwG7OHSN+k33OuKUERZzBjSdDygj1CEndtlrjj0HMhg6KTcJVtvC1Jk1b2EnmDbKWNZqgq
# DATA y2uWywlig7k1NdQPu1wYFEIBQfc7fiZcVoCeC/hugwDom466F+9JdTceI/CKb+WhOZVVNOWKkBcsQQifBUno1vLl+IEUgDQgKHNP
# DATA HkymImkpFG3A0z4tNqXWwJXbSxzAMVdYRq6J44+6aa2kwcBINO6i54yj1C1aGxgXkl6LhJbjBxviPAdeJXxKrAlutlRsLDUt53OJ
# DATA HdeowuEPPBVviOduxDcMOvrpyRBFA3pw0cxY1JGXsSMFfLIkRVbSrvf66lV4Xgi0VdUEdpWGaMVFVq/EJluBe9+L8FhZwJLkMRJ+
# DATA mCns41fjYm7GYh8OzZGjZi5VRb3NgMJCPgbKKBxUsQ+iLu1VqXzCiEa8V1sq4uAbY206aTFZySQ0hWlkqD1dsAWaHGnN+FtX055f
# DATA n0alIbTENJxqklCppbU/q/So8law3z46sMhszVbtvJXp8ipkj/SQobMZNp0phTxmOtWHDLAZ/NzwK7FNsyGMUtC+ogIa6gxjjMpx
# DATA oGca4o2m9lQyk0NZ+7t8y1Wizs24rTMpyspIm4h6DZacD7uoD2Qdd4WzghTnwnTBSc8t8jBqo+IkOILKPSIVjIA4sReDrhbzzjl1
# DATA InlUqAjiB5KjShhH4gt78XEvSdDfx1pMZzF2Vohw3GlxUKHQRXGJW3bUfSYrkOlz6fle51yuQ2134LAVwvSoYQgAI2nBSYjPGnhw
# DATA 0qcFfUb1D83WWSVldXNYgTqS6fw7hGxWm4FRmPyTOuGvfWMAqQZP52IKc1iIYa5OuhO+iMckOQXoJEVItVtyDs5D2hZ6t+E/3YTi
# DATA qEENPY/N/BLjOyvrD+ohxq5XlKyc2kzZ4ZxrPvVZ4u7xsAO4ch0t/1+anWaxUielJYuzc2mOMRnM8ZJSrYkIzW8HCWmqpDsTk3ZF
# DATA 4SxeHOLH8uyYIlKnNz19p0zvS2U0HBVE9W6okCc1B739/PJwo5BySOrzKiOi64BEhXjvsU8BHhg7J8ejRLm8dQcJOBO1k/1ejxTf
# DATA EKUHICW1ZZmTPofbIleAzBzGfy+OPQeF0EaKa+AV+yRB0osS9AxRme1/UFnKNKZSHzfQLOxkD4NysDRv7mnVO48DmYkhqSnDH789
# DATA l0VJio9cqkPcbvijwnDAJZenRvzxGhWaNXDjgiLUjvwKnZj9SiVvU2dn6z33xC+fzrOxqExyUqFIF5IF1g+KM2QotUwZOgZmcnSO
# DATA v10owm5uNYTKsTV3dO3lVLpcLmUBARVxbXH4OsCOUOaThDRCKY41Op/bcXvQOwAphDO9aQ/DhtW8YPI2mZgLL8LCfIZTz6nhMJWo
# DATA qQcJ7luOH69OCOdIYkZBRVNkylXJuSewY2tLapvrDk6OEey0IIlGD13TyUQ3QRdoQ/Hha9d1BQW96RbDFQVEVoN8QiZAnFmgI6Pf
# DATA 4QU6iyxiVJoynil1hCmrEKYJBvTm0j2Nwlx26Xowp7/JUyWzD9p6S2nEaCfdOn6FOEBvDiV1jMENPRFyM5c561QRKpPBuappsoIz
# DATA 8tkbPdpyTwak6p+bfWMPjW3uydHGVYOpqmPAvHVe+OtAArf8/457h4zvd6UugNn+f7eWbr1+x8V/WVq+c+3/9218Xn1l4SQZL+z1
# DATA BgsQNDE6nRwNB7cgSmxjNCkLNsE5jSF0tD3QcJkeLqkFHQlYnI5XILvTtceH6G83p7wCR6fkjQeaDFi50hNP/qZA3p/BafCl3QA9
# DATA +BjIVCCRZMDLb7pfoOlFOHfpBG5BKJpOl4ZU7Gg6xp84Xb+9J9iej4SwygDIWpX2EJ+0Yr5Mqy0VpKzGFQpYkqdCmZ6lAl7ZYiJb
# DATA 4lUCWpCAZXA3dzHGq/osPOVVGSqhX/VsyaYOmuP7jS7WIOjfAiM5ao8Rj2RZ4ZHgFROSRFyAPVGn7ZNHWtll+4Sbbg9Q6A1m5hsr
# DATA 6Q13x7XtTsej4LqL6ZVLg1POSaYTKVmdGE6D7RYle+iVTZgNQOIXDaY0YdP1jFGRdp99Q5lWM9Rq3KSaSg3Hna3x31Io5k4Z52us
# DATA jsNgqsdiZdZgFZonmKLEyZHhNO1+T4hJiV5obtBZwhGVGHh5abAUuqxiaWU4xUstZ6mFxcRCqKuW/qOUZEhGO+izznxB9oYRQ6jz
# DATA 0tgJsVDOE/fXtwFkxXjEx8PJwmIpTe/ZO+wUy9k3NZTsDPyB3mqq079ULVMiP3Jat5yirVPNVbggp4KenDmgJ+ffLuhJDkdCulbQ
# DATA TS/ZzspMVCXtKg0mwdu3bzkdrmm/axyqNxaL6dYTlakohVvQ/FGWxMmQMnUX8F+DpEBh9kSMADBqe7WWOIw7GzenFLyPtVDLOdyh
# DATA ZhOSvURCAZ9IlIp1yqCJFEu1Ng5xxEUtOrPqE43D6DRa1xzsJsNsOfhA1Pj21sb6Tqu+fl8n40Mz7hNsp3iteO62aMBVem1SNjIQ
# DATA 6VpGlCDaHy7PBuecoMOky+N9CY4KaPNCMsOg/ILVTqrm1eg+sgyJiZaw71d7fzxMkggzFKhgbxXCNhki4Pk++lZi5k8u7CcAww+3
# DATA 5Csca0sYBOI6BcHsdUHwJV/ODuGjt4/3eocnw5OE43I5ijZhT2Z4S2oozcGAAHm8gc8b12pMjxTwHj4cMyR/wYjFLxjlzDxnaR9s
# DATA H1JTg5wY3I2V44zlpko2E92owLyFrCwq8FgveEnLanQzFtZBGJXAdr1WvWAe6vaEuU84JtRTf+tVJqZLIV+pSoB1AWjWk3TsriDr
# DATA VgvT6iN7lko49cTjlInBKmtkkya8/xakAbD87sVqOelPtBIw6RKwomimNlJr9Doyo3EtZgI9wAXNIdisYYZBS+r8PoJpq6KGTwdo
# DATA 8MMiK2N+qEouNYtNyvN4tD+u9IYL/eEE/KgXdLiwBwdjObkYg0CkDHVNmdlxVwggPT5H2Y1aoEaVl5TnT9XuC2rS1OtKRPAbaYU8
# DATA +7fPp1MfFJ5//0S3Mf3D1TPrKZ5K95PuMTiohc6wTgR5wQMfkHgE8tyoLqjAeQokhzp847C8AxMJNfDwAgG7boagOu10cFN0VhkQ
# DATA v1SrQmmWxwN7Y9BTGM1c6wv+02ljxVXZo4zmF5UXOEGFQLCxELshzyVKIzUDd0P8dNekuFRozBsvNckQVqPY8f32CLKItYYnk9GJ
# DATA vDgh3Kna0huLimlyP6lboAjVA2SkFuUYfxJ/rTMFVG3Y2oCGZQ6mKB7hKZIxMuHrCcq/DISSTIb0E+FQJBgKQrycg92FoVMMb1NK
# DATA PIO+X9hqys6I8U4GEE+3nRBwf8FOeBRDfreT/aPIODFAQsgXP7/4GHCSoouvX3z04kPMIglJJz9+8QvICRldfCwzSsYO1Dy40L8/
# DATA EKwiOui3sceM4PQhZvJlqYNfltBPCMz0CVb7h4vPAb6JanESUfp1QaYQcL8ZAuzJoAcZi0WFBjxUdPGZeP/PmN7ynwDE3C9jtT1g
# DATA iFEAMZIyDje00+4eo3ks5gsIZ2XiT30aKpN5RJtdnQxVD77/BaY+/jkm3vwI0K7EyITzfYobgYEuOjOrqBHtskCMlKGQ6J8MGUQB
# DATA gizpljoO9waSiOQlIDSG4zLBt+QAfJ7W1N9EJulcPI/dHKHyQOFnmS0cxBf/izJAi+H45OK5rK1wppbceZHJ5TNE+IKG/RIzRT8H
# DATA YPwSteqT6MxbvudVuAj9P69EZhpqBrQXVP0rUSC8DMhgkPD0xUe2M65eXIJZaC6FTiLAcAqE0YMqFtM1y4sF8SFlHGetUFAIGHp9
# DATA DR6Wp59rD/aP7BMjjzbMbgGG9zlmjYXM2r+fjo6WQuiWCq3h+suMrCbJuGebO5IeDIPWcCzsAJJi0xwF9ajUocnQRrhRKFqmOk+9
# DATA Znf//7bS3v5RcaCXGgimDgVpVYpkdxjNitZ9mVU4Qb2nsys6rMQoRBMNKdC1HlZsd5ClG4cDgZ7kcBDE5RhdWRtx+YDfhHvFZlNi
# DATA hbD1guKUWmQNZGgsVBbyJTLwtsgLUWXB5lynof1ZVNbvdkc1QuaGrxrFylwk2vAQyrIAkXT611wqULVuPS8kkrU4TMks/JG04Ol4
# DATA JT9EC1aYt1hReuJn1YzpJ9WlqiXxuTSeGTyFqVNqPnMpzqUF2djSEhEMQ6DF80SSUvgolwfDMqoGRpiuQF0DiDDkQ5jPlS4fgGsi
# DATA 7lnsIQIzDGKXa6xwxLg5xzfPcs12Qm/wrJO6Zv9ZrNTf8eKkTdJerYGEJnkEljkTEx+5qCbzYoVyHcBuaqPhT4OYt7xiwWJX6QiK
# DATA hy/s1VZ0VeYBADX+2rQebXCm+aY8Ull30dUv3jvp9UH40e5++u0Z4cBsDZ4LCDYdok1XTFpqWadTcN9S2kPJvWFFHeukCrsM2cZE
# DATA +YFT4Pmc5b6FE2nwqKLvuYXwlqCblmZTzDwoLaeVk8k+TvkBXCnEr7332vFrnZ3X3nnt0Wvbf0++bUGvr0b1DVY0zeCahYgPkfQI
# DATA A4csikLFtUbjyC4VNHokYBhBrMExKUUWtH5VLkKISjaDOauRIrXzOd8jBBtXUi0ozmU5klG7ifSlM1m+N6W5wn6XfjG/k1oba6TU
# DATA VWO07DqM5Hnm4nvaTlpjgucUBWoVmMT1NHIlqIN5C0MVHCZLp7hyuU0HtHL5pyc9TJ+rxlsySzeoySxXMz7dgABjtxAz9cnRLMlg
# DATA zqZGxe6vhTCaClvKARlsnRg8IRAx7VNuJJHQ7Vdu7J2SkfLAwIWVQq63Stncb+JbstagVXWcl83GmJCzPlam2RwHLTPFLzKFYGw3
# DATA Kl1smvUkgA8bMoE4DquyVFcRE2TgjWCJTTOWoCOGe9Rv7wsmBoBJ8Xe+43j75ep7StPM/FcmOHJgzEmXqrCReV4NBU01XdWjBQ2y
# DATA 09DMV6e6tRpj5fAVVUgAw8RbalMkeU+VlSKnB5R4WgzXSUKbU+U2yV/k0HjjAD3oTVrcaMnBjamlIfIl92JoZk34QGfc0LAhnnoS
# DATA FFNLtlCOzSh6hzxV0KvR9mQ4GiFK2qFEok3oUiVaiSTzwkRavUS0mbPLomVJnMUjBK2V7lRiBJ+hCfj+vYo3t9RopXFDubfTlZxc
# DATA /JAyVACGeF5QRrlDAcQmU0U9a4NeR48bOMD5m4C53I3Xfb/TFupqIOincHexGA7YDuxKqmuX3JesKq50K3K3PBqxMz/86qjb7mP0
# DATA dvYu9Q4+Zl6BR06SsDtzvh2PDIncAFDXEt+K6cqpa09IKz/NfIMO22TyAby49G3D2zC0gI1lIFed7tTLh6d/UZpVOAaxbhXB9UHJ
# DATA 8RUo90j79TWfsT5D1V6ufJJTVCZx2Fa5J5bu+6FpknNfE2tzIEcdA/Iy50/OPKnYO+LcRspywYc6aZPmDNK/Tz1O6twEL34JusbI
# DATA 1IxefPHiF9HF7+HMiZc4F0FwBFABUljOg7YeUF19hFrjLy++Bm0lKI7/BCrjr1Fd/gl34LczzUyKZiIH+w7vwa1++xQyeJBy5up1
# DATA Ksw55ufl2UJv0W9z4EqoS+e2UOOLDqbWC79bfjkpcQKyCIaiVdsubbL5t1SNymsH7TjHjf/AHYu8/UlRCEfLgoLcGieYOUg6K1dW
# DATA xocnwM428U5BGjlF32utltg2Wq2i8SaYGFttfqUQKy0/wfyDOqQGZJLsDzkRQCLEFWkxQ32llCNI69ntd0jLSWFbJD6xWRZ+kdWP
# DATA bGys+SKsGzTHSTs7sthYBTiV4YgCP2VOGLQ8o9iE9jlMwHIy7psav2D3yqg4wFZmDEK5jGEzEP13OurWVMIwNCjW5Dv4B95K9KkS
# DATA flUM46TgpGrs0mRmegeHpWS6R1gcAB8ipy+xmzvSHd40rN+23wRStDxGhdvIc2rI4TT1Lh/CV2m6LFkKr+OYqQBJNhYsgv+tcft7
# DATA 6JrLxbveI97G6RroaKP8Cg1Ugu3PxGeDymrqkOY26sFUTTVIRtT6hu5WM2tqOfmiydOs3Uaq/c2HqWg60OF3Psnhd8sAgFfUWQJ/
# DATA KVOAUvJr6mmJVQLmfTFpLbR7tFpIAa0WMJVWKw64nhK7SfWSVJk5ftA9nZ6XA8wIXQf9dQxuRvHFv+FW/int3jkNQpYVEuzKb0YB
# DATA kymrnEtkGOUcRZhWG3b0r1/8FiqBwsigCpv8H6F0qL8SCUp8zq2BxEhY9cf47odoyUMZTsgEKNKVIvHah5RoCXTl/2jkDMeWfQ60
# DATA i7YsrBMQaOG0WYPwDHIaMEjxlFIiFZb+OgK4rjL+Cw+qVw7/nh3/tbR4Z+mOm/97eXn59ev4r//Y+K8tDfOOiTq6Y0LgIO2+F/+V
# DATA vCk2J8Es93oTSMUlnRxY2kvyxYD5qPEye2KL/RPCSPGXjwjD7It/8fFhM5mRsY3huE6Nxa91WyqxW8lw3jOlppLlBc/ycg8AK3qT
# DATA UzLgVi3IZzvGvRDvLsaVnwzBgR6ip+Eg8770aSePdlOtGBsORdLuWixqZCMrTr5RXb7dVLjS+8MxIKhqGCAMQtcerZTWzYBDUPiq
# DATA nrUpiaX4SS9lApCaGWEY12Cr/mBte2frvdjGdzKRnajcw/5wrxDPS2xXyzNZeoQEKp6lcsNjwBLU7OBxWR8km0StTmCC86TNfQD1
# DATA r25s3fcTMkNJmVC0as58R0xylw9MnQGNO6f6AZe0K410slfXAwMaFGWNiBAfc9ekmU1ShsmKpoPuej0NZhQnV+Cn7SfdctAeSnAd
# DATA 8CAA7fMSCzbwsWBPkCeoiXZuWP7tAeF1wVHmPE8ftcD+Uh3NPgpwbohB76cIIWVgvSIFQyAAFGZI+viombfIJlyyU1golvRKGMbS
# DATA pOmdjQ2Ar3wPiXrbdouiMmTcLh9HbQwy3ELbnTL6mGsX6+FBRD6kpPc/RtsAc28ZhiIOfN1n7X1JsTJpHbFhBxA8ayEoom85zmXI
# DATA jszrId7GYYbnRt3pq8QGCzWeDlCHrn4qhHVac6zDlOQNrLSHtWQUb60or1rTpaBkLLi4eO7xL3w5GJ1hKP17ncSwXlhGhRQLhox/
# DATA KNoBCgNByQml3rgrw5kDeezb5QMIGj5bWi7dvX0ehx0ToaS8LHx1Y31nZW29vgWYnfX1nQ17I1GEPIsRZR4aQC78YnhIT6cP+GI8
# DATA hk8J201PwEIKx8Ng0N5wIfPBkH5cxYpMqWKWkJJzPyoW5Q1kVhbXMuItUqwcenecIVgmEBYDXvo0oIYKRcYRGISq9VHGVOSK8QnC
# DATA AxlFViC3nSAGPy6poYprmjGcjuEgoBCRepBiDqBnc9y5Rf5+RK5lKmA8DqHJBfvITowpHs9zITgb9DBhLwD4w2J+ch4EFtSLNqDy
# DATA D1t+zJQpTmxyAMfaz6GSjcbDqfHEZqOy0AR7KdFIG2RwmMd6uKsp0YpBJ2saqZR+eKlEUw2Y3tamIB0wzw4AmSRZXU8Vr1HGdYDL
# DATA nLqHSUXmQo0HphLYhyDEvCwsebcnhWIWVmLelCmFUM4UM9aURoZ87+Gy9/zS4uJisZgNn5g9QBvvii0knCs55P2bIzdxMSfIOzG7
# DATA hi0HNi1XQw7TFQIBOoSdu1IGFTE3NVlyLvVsSIaZm3tYf7CySrIlpTnf/ob3v7xboMRQYHsHBuqimGoBKXBXUrLL6cyuOXYrfyQk
# DATA QPDJaISH5SmNSGspLYXUFtqAtVNbOmu4aVFhURx2DWVNa9wVYh+cFaRrRFW6I0qniWwPvKIv3Wu8AOUfNgWiID3w3/EdUzZejPYC
# DATA czLumVl1adcOAw4hI1NdjghnpcBqmcY8woyWEgWHN2t4GTMMw/DUSUuLlgOBx0VlyilIazAdHeSkUhXboU5FP1FO4AG1peVRRbnb
# DATA 1cseUL7hw8llDiZXfShxQ+EPtL+OJcwbC4V81kyfnrWOgWGVBvwUGCJRVA6MAZuc9a9XnFaE4Xm0LOA76ExrnloDVHOvY+Jx6bvF
# DATA fJHqQR6fz/fsEhHpJgd1FJO4WdjrM0XGhzF2FmWepkw7cXinjRlOGvlPGZafd8PPRzPj6cM/ecCYGj8dfkZ5Beg0EQbcvsxRwvAO
# DATA V1rGcWHq4cI5d+Y4WrzkseJSR4q8x4mcR4mrO0ZkHg6u4Iwx+/kixe9Pk8dczpNI/lNIACXERJLQRw7Mf+HqprUjl7gpWGma4A6+
# DATA b91OsqrEMVRlTpErz68WwqKkhlc2WaNakHzWdUUyFWvrh9SS4Kqbb0prWjOVS+5zcEZYPpH+UJh/NEu8QGp6tPZga2VnbWO9tb3x
# DATA eGu1HluBttI7icOPRgRxo5m6mFv9PF1y58vk9iNIs0GwUJbREnc3KFzr0flJ2yzIFz1Kf6WWg2unDAAuJ5X+7dHa9qOVndV3fAsi
# DATA 6Na5fsGXkbhpg5EuVzQ7hAibf/bdCyVj6qGOmgfJAjXIcyK62rH1RdaNOtCWNs1YWEd+Rjd6yUyNniIILaMUhLOUR2ilU+19m56m
# DATA zDopLxOdw8DtS9WTcRwLVHaZU1cDJG4jI3J9q34/TsctzXNocpFw8ozadn3rh2tqFb6KAkUSif0fzV5lQoaSli/azROIgxNDEO2N
# DATA h08TVF6PTiZJZc6TbBqByKX50MJpeukkQxrW6ZmpL2HCdwWClL1KamHEBZkzjwGaW0ImByKgJeEjraaBeBgHTd2TnMi2OuNeg9cT
# DATA tpQFK/mbIFvMBcC5AuZ8SSUNV8QY5JqTM9Z1rQfQPPrRNLcHbiumdc6iyJVH99YePN54vE1TsrOy9aC+E8+WI9Dou04UuCgD4T3e
# DATA 5eTaQsGBiogxRK8aCNFTngDaisSX8Ox3rnxkTkAQFqIA1zc4Od5T6gy0WCMfiRgYjTHYoPY3FayIRAQfdceAo5AgphAijuGixCg2
# DATA 0BgpszV4HGG2bSWSYwu47txaif8kygjLEngV2ghjWXl2RaMyZvK5AsJghExQtoqQVSWg9mR/ZDwFs7YH+TIHhxq2d1NMnzh/49qC
# DATA yYUW8UPQKP6aMHSwZZgTlZX0A+D9pRudAU4JNZoQoJxdpCkBP3sHB11Uz6xt6tKPIeASwDqjNrazEq3jDiHEOaDj9sBwV4QcoV2A
# DATA KwwyCUeGdNa31r54y3sqKp6hgUivYJr6QAqk1umCuQjvkY7QYdxED8+aetIXHfRjZguNV1N5GBdwpnweWSegHB6dxadL9UKdMOmd
# DATA H3iWdsyfCkildADTtR7nVyNAvxrtCD6pJgQWGDn5SL4qpw/2qyddZL3j5Kg3AsTaAcEdyYNWh/EnPctSaLcwRzW4Z+gHQjtHTqwv
# DATA 33gQyPAOcRRtiOdtTYZILQYp5DQT6EVxCaTRuRQcT2X7YWNPxbX+qOTv4ZT0aQnta+SnZVwZjh1bpWrLKzPal9yiHDlbI4Kng4ym
# DATA eBYWi1m8LiiIMsOU1F2E7MKX8K4jygtA7k8DxueLNsyOn9nMzCpBFEyXzehQulSgP5QdlVpl5kq2Y5Ly+BMDZA/yacgbRd6+pm/i
# DATA S4h7uhdSzJOOcIbrrrlHSUnEn8usMHv3HOeivzDQJNWSsWxzWkFeytTGlV4iyp9AZtgCTkcp06nTtQxJD3N/c/UPPd4h3UtTKqVZ
# DATA uO4tIT/MnPxqDddX49CV0gZ6JVSxFsOkc0QJTbIBX95pW770EjWczTzjhoZisIjVRonhcoLYM4aE672EqjXDyTMdWQFT6+oH+TJ4
# DATA iMjMx3bvec8Jtmj6zjPVnySXF4nuZUk1KD4ZtJ+0e/32HoGsxGn66Cs5TqarqaldmDyRGhhzcLa4tDcc9k3/dHUkySiPoper1M9G
# DATA VRzwmo7/Opaqm6lvZRWr/X9Syf48AJKqTtHtzilDwiiQ5WWJaQJgDZxzF7eI46Hgd8NBbx+zcvPzBNl1BICW3kPfU0WEQLTCy2Xm
# DATA pWL7+dunQ8ezf6uLBl59318wRS1tjPXTQEg2coX3fsbKhNIctJIgNH5Kl6xy/HbY6z6jGTZyRxY71ligEgojU726cv895SPEu6ql
# DATA wFbh5FpnrSPMtXCHOAcmvHbXuCS5WX8ojtP59dUbm3Wyhthq63x6do32YLVYtjalRRSwnCWZAOqDLZw4EknTrhCD8Kk+iQyBlWIB
# DATA YrNH8WZpcVEhTuwP+8NxoFjTTmyQXFZbVSsYrEKhWwTaKCdM6nyKvqjlj+YrNZ5xU9CSXElSlQq6MHdpQ9U3EScW0vSBBk/OrgI3
# DATA RaPtBEJRAF2xNxHPsToQoKjAhNgdgcYHM5dKZd80+eAvFgPWhn7VGKYhVFfTqBI4csmHp9pZ2MwB2oLttfUHEr4VNfdK32eSIqu7
# DATA NjCOESxXnXYfjEQsfoJpEBElcZ44rCWpRFKrOzlqTwy9Akw9l4gxo0AFpJI4BFUY6hkmT4dlSRA6o6O0tbRlMhwkiQrjWnY6pwjV
# DATA nKorgLPSqnyMRBXRqhZBnNUABFPci6W8SjNgdYlC2dSh3A4uNEQA2m66KsN9gvz8zLNsc422qwy6N8lWBsIJrXtaFUDLxhGbzCO1
# DATA WE+00GruIVQcDaOz3QGtZszOy2PinSertxaXFncH52bW8eOhOJRSciXqbIO71aSmPBHkf2yNHS5IUNxzgiLTV7aE2frYlZcKAOQW
# DATA 3hFBxxqnJiDi5xmEBt8gUEAeMLtUJHcud6E72V/A5xY0gZCKDsiBulg0U8QoqtHfwXWFumVPoYY/xmBiwbtqMg0wVC7nRbNbVaKc
# DATA 8ishMk0JvNKlcM4PaOQbsGO0dUo5yRhkfeS3TGTWhRKSFqU7Py86WbL4Teswg7mR2sfSG8pkXIHs3Skc7J2V7db9+mZ9/X59fUfy
# DATA M6nNyQEZnZahnnLTG1GD5TDacThL/QxYxeqsOgMMsQs33NRRqjhdeqqqhva3ztso5Ag7afcZHYu2c8CGFNx7KM6c4gD3JnssyV0y
# DATA EiNk+qu/amfwiFiCiI4hUxkpVxI4BghG3h5ExiDiPqyVxopPQKubeAI8UE5TDSMPkTkPMOpQTDO1GCnQQCnxYBjPjrCsYX2yX8v/
# DATA /HQ45tQ3bUBmG3KN9t3UkNx8asBLxPaSw3+736IGuBG5RrOKZMFRv5WHopNHSZWoAu1TQnx1eG9Wcfq8egZUUTVjc3md6aBceOK8
# DATA GFo/5+wPBqihHQvW+j8e4jaVRHJD3mp2jLkEHaiTgoFeFAb1cnBxU1ZHBilL3FxMGhqrDN7dFjtquch9ah5UrAZ5fnXak65HhMHm
# DATA hPzJTL6rAQ+5VM8Y5016UIvtDz+fj+e9rXDGcih9FR4fMGTcL5B37hwUb6ZbC1B/MZfhcav+aEOc3VGrsLqx/vba1qO6A75hL+6q
# DATA 4zpO693eo+03HCXoQVgOCnmHY7ZKDymjaS1lJb9K2yanucyEoHBbpF5G8VsawuVVzp152E1pIxnXc1ZlNE6zhmI6AKjxvGQ5xczE
# DATA Ks7wef7MKUsjGCurssZaQguARjrnqVjIxeO2ulBMjavlEgOk5LcdsteCLIGEbVK4cRsMQr6Q2wyOOug9sojZ38j1VsVep2lYqcYe
# DATA WTK4kglcQWApCkETtdxyH5D6YlbvB3BVIWiHGGiYm0/DWw2uZZOFzDIUU9a3K1/MUIs1jk45LkBwimgSqMJ46mRAB20vdoMOMzZ6
# DATA AQcSeQavYCRVZi+5p5xvAq0Ojo063ecqHIkxVbE1OzRuZkiGCZubDZkLI+nC5JqhBJrqlUUEdImdnE6ncus3OGXVS/ulGGNVvm1D
# DATA I6WBcWiJOKc0bntNuXK5ItGXRAAzff59Ub1o18OKJhNPXnq9y2KMOIAQwo6CvLKeMZUWWl43XUMpW5QZdZw2lyXm1FqhvNlOEnYc
# DATA lQTBYIF44NkXv2GkxW/U5yCe4L40DiRiGnQ2baVOzvBP9mJqPY+cXH4ZxVkn1nXNltm22OZqBXfkWxUy/jsyXZlFsyH6O3ZDQchx
# DATA bPBE04m1xfAdaxzgGkWEQfxV0vtZN/rb6O6dO7fuzuKNXl//oSELaadU8OTogSK6XxjHPw6EgdcKRmhAuXlzt5L9u/gdymiSpa+D
# DATA WJLKIw8xSTls1iyHTXOaHAdNe/OijGlE1zIf2Orj7Z3W9uN726tba5sYIrRVf7xd576BOoSKFoxjd6Asei8XDkN2TycExoxn57gk
# DATA S2a3Hy9qqVhe8tM7/6c10+RQLdI0hnPRBe0qWTZ2hpjQQJrmASZzoK3ViZYKw0TvBowXZQwXHUh0qB17+7o+fxT8+nJR1PlOmSkB
# DATA cilj4yNycGMasiHNBjeg6UBQ2ivBCoPKiaQxpSfijLxeX+WF/F8fr225p+W0NnjOBzA1nTxgHba+f+ashfRaMGdhpsCnJb/5M3HU
# DATA qqo248ErkEjLPjGmoIcEc7icn2fkVEudVEjmnGPheM5jcrCEwNEdT1rMa1vMWBM/MpnYReklkg261pz0gffMAy6zOfdf9reEBhNQ
# DATA 08jFozwEXGcyOR6PaSB+SKUh0Qew4f2k1YH3eLHc33h3XSz8+/XWvYcbqz+o3xejJXY6ENaxVPCfB9Mx/phz6TyU21PfT8vumUIx
# DATA Pl3otHpyc3ffCzyamcKPtkH9MG8ExfQMcTN5AqI0Zq5mGqBiye2KaqaRYo432MvkDEwrPZQ5kk623Cm0n+ZLNJXHnvcXZMPLXt05
# DATA FvE3YdW6vJVqZntYllXrG8pK+CrsxZTxNOmKWRRf+qdv4qHPCCeS0TBJF+Kz6e6w34f6InIoqMz9p7f5hCxaV2dLvHrr4CWtk1dj
# DATA S7S2/yu3fflb7/x84Sx2TWESKXva7oQs0xdq9JELnDOmWdTyZ6u8vO3tEnaFTEvZN57HK+gUOS3xpOkUOZv9ana72MuYa3IbLfys
# DATA ehnqdz+kwjcgWPYy+16WAY4LV4Y1LCf/62nGwpkGPMXEaMDJv4Tx7HJmJJkpkGtxMi5n5t27CvvQZXPyXduWMmxL33bCwlRGZ+Yr
# DATA JLo6GdsaRkfQ17F/KSie9FQqfg+HX0jvEFdLWXCrK+r4Q8PtPGQ78E8kCAahdKTkElsjp5Ths9NaLIFN4unIJTnhShiXIoRJMXdV
# DATA Z8ZcQ88hkZYhw4aRyRF1DIzYHodKe7B/NBxPd+K8v7ZVXwUEC/QhqT/a3HlPx1H2JDzADLYMyyqjpDoJKWF0Roj8CBBXNEBZsZ6X
# DATA aDPaSsBpV8XIKNJRPrj5QmG2Nn5kFEokaYS3y1jlcOCw3Zaa9mqXPXXLS+voxqOVNU9ViXbr/AiupEnv9Sd0TupD7HRNFFBhPGl5
# DATA 8ORZRKuGnFEZ54sWNWOKGHjUP4WRnzk2p59cdSsyZ06iL4iZ+ztBHa36j9a2d7ZjbymS6oZZTbrqhdifpXfpHVjd96nc9Phd0TE1
# DATA 4y7zxKg93j/qPenyyZbLQrfbaDjY774pE9Ab6rRXo5MBAid0dY09yBrTHnAcRheMKZQ4Zm8My147+XJ9aSoZ1bAZXayNonPpaDy2
# DATA kA2S4FwBtmdCRwSKuSyylotUgfuEHLQFeYQ/sZzB9PPZXS8RHFdr+L4xEvrl/SPxYgHfK2ZggFup3MQjvHVo/X1AUV87mkxG1QUN
# DATA 9F69tUihbqGHYZrlMqiMNUxwSIfkW6hLZrstQJozO37XiE6sgmeVoPmkDH6Zoy4FZwoxFdUn1ahhuYOoqoqO4j0eIS6QeP4gXlp+
# DATA vbIo/rdUPYOr5xgi42rqienAG2cOWASJW+XxsJ/mXuKWNDw8pMDms7gz7mE6YjJSlqUOaDiS+sOz+Lj9rAymd3hoafGYdJDPytzf
# DATA +FZ87lZAMaf7R93997GEiRg76Gq8+ug+SpeC6pCn4r8HXUBSuMHzrgcDRmEBja1CVl6gMm8UK4L7DArj2t/KcHNMiTquDN9/a7G6
# DATA VCxW9hGYoVB0nhC3GDlBFCgkGmj6HWTyHNisLwjeBlxKXFhapmDU8aQ16o57Q/Cki5cXk/j8PG1zhRFvyMkSx7ipwB5wtKOvtoX6
# DATA TAa5e05ENC3+PFN0vG4abwdu2/iyDJZgCAaVOttSm5D92XrjTL0hWnGu3oImQfYcmCztb8hd4AJ001zZIk1Zay0kHVclxezLxZ0V
# DATA vQ4aBnYZeWYxAbpYXa4sLVW+K0SUUW/QjXMwBWXwhNF5sHG/fu/xA3j4WAxfD85tk/1RbTHGUZT8IH5jsfoGMrzbt29VxX/G14WT
# DATA zgipWEbEhfiNHib0CauGItOq46GSKcsQBltdgH/1NRqZ6gLrgS3vdRoz2QQaKV2SJAuzHLx2Po0nkzBVlsKUOCy46v1vxv3O4V62
# DATA f3EVwVQKPqU4Jmw3CsCfl0D3ihZkBX05fwmYnlSPQFOjlqkMTdX759CgdqZrFOThzNZtBhVRuW1i525kEyGL2pByjPaMycurvNOP
# DATA EwQVkkl9KyvjwxNYrZt4pyCh70Bh0GqJ2Wu1isabFUHfrTa/UohVhDvQLKEu1xqx0qeXNQw0gbSge39MUD4TPvSwJkPbX07GXcWX
# DATA yyfjPt/h00AZgMlxBwOxSu3dyp8SjyqCXhg+Ak+SZQ5aReZ1knTLwHf0LyqJZCMX80BuhSHMhmbGyJTLQL7iaYjCrW2iCkw6wBjS
# DATA pelkbzsQxSjRI3JgasJda4js8dA9ln3tHdtpSKmoZ1gmW1Woc2RAMcEewh0EMVS7Hos7CZr08Vn8A08nGnEKflVsMIUgpbgoE+i1
# DATA 1jk5HiWFIMA4lksaDvxq4Jnjb5NPdgeJIK9WO9nv9RhimmX5flYLu7Gl+EWjOz5MSjYxA+gKpq+TYy4GT1+Bl5M8l5pGrFrktKBk
# DATA a7vAFxM1V257imou1KuOBU8PvQSKnzbEfF7A78pCRy+lOk0GOjVlLnBZZ1CHBABTrb3MhLs8I6M+F7zZHSVD30bjzcqRS7TKYFsZ
# DATA DTLwgt22wMXLV6w5pAlgEvZAzzkK/MsgzMx2SO7u9l7qrmer1Vg0qIR1m2L4MitVljGQoPGI8bwaoH8W0uGRWFdOOAeGWjy7u3JT
# DATA NDIns8Lfm1h02uzkXYjZ1eoNuOqIvmC6yK56dkY0rSnWju+B6Ctn6JRmFdPXCblXUmp7iGmz/CiDm23x/BJrR2/PPnCSZ5fwe6GG
# DATA U5ooGovN7AoNESDtbGmQu/Sbv4rZ0uKX21WNapQ2T7Jk01IuEbaySU5jbglRVzSshWajVgub1GrBOmy1uEUwx0nvcHCCwIoF+Nru
# DATA V7bXHuzUtx6VIv37ncebZqJ5uk5/ClRAKeJULPMtcRI71boW3/+FZO+5Szt/kriwfZoIWq1DLdqVEzQswyfd0bh70HuW4f9pQ/Va
# DATA aXoVqGGuxJiB5omjcIIZ0V2053SpRrTo4p+jiz+/+PnFpxd/uPhK/PvH6MWHLz4SF56Ln5+/+B8Xn0Zw/cVH4rGLry8+ufji4ssX
# DATA v3nxj+JRuP/b6OILuPMcX/7y4vNKdPH/imeei+I+f/ERvP384hMo/8WH1nMR/B8q/vzi44vn4smvXvwKKv/v4pE/XnwZrWyulcXV
# DATA r0VZUNPzN6Fdv3jxT1CQuP6x+P4b8eu5aIHT4OfYYFH+xWcXf8KXsYCKe8omHe7K6mp9e7v19sraQx6QfxNlfS0a9an4+wWUlqvf
# DATA XOmf8eU/iuep0sgs7sWvcUTe2dnZ3C7rcSlF4vGvsRe/EEV+xd9/La7Tax+KCn8THr3nMHqROVDOcLz4lezAn8XPD8VTMEX/IgaO
# DATA HoPGfqGab43Zi195Y4Yu6623xVi1HkFszz0wGK39cGWnjkP3/6VMHnZQtPsP8FNO+1cwAuIiUN5z6C9ZWbBz0Ai8ZHRy8e7iomj6
# DATA /yOLlSOOv5+Lhoseew2WBkndcGyoQ6JfX/zuxa/E3BINzkKWETYPBw0H80/cqt9hfz8VX5fuRj/o3UttmI4PCLQrben8Tnz5DNr5
# DATA C/Hc5yW8i9V/CYT5ufz9nIcRCbAagX47qS6wz2H3Wft41EdvQK9xSKHcNItZ/F9Ug2iVINXfA/HYLcPKPhWj+Qus+EPxMJYl5o1f
# DATA /ZKn68sXvwZKdwtAGv0z9uTXF5+JYv6II9E+mQzNVp6nM2XJBtGFSnNoIT9c/KsoGabpueASn3uMI7BSeDI/QwqElfjLjGUtvv7P
# DATA 6OIPYk5+jrT9Jc7EF+KprwT5fH7xe7xDdf8G2Jko6wucXkllgqv9ShQpmgB3xT1BlB9VYNP4m+vPX95n0hcy0Ok3W8ei+Ny9fRv/
# DATA io/zd3n59tJdeY2vv760fPdvosVvYwBOQPUmqvw/dP5v3Lix2h1PKBS7G7GTEkjhnFdWG79Jt9h9Gm1JS5x09KIwCQza7h3jeVZq
# DATA g+VvKoh0efIanJ/k92Eyh3FEYM3p9/YivgyHC/nIWBWmRUp15VR9FSx0BOeLOSqQpWNZIJ2lS5Zhq0UXk1KEJxpWcoujwCBJ+oV5
# DATA OBiUEOSUw3IP2r0+nNuYSddiIYl8CjxS8LqfIz+UvHCzLg4CwHkFz/38xX9nbgusmnkly2MgLODG8TU8KHZGEtksGe5zZLaiio+g
# DATA KPHUF7i1P49dZHpD4BadLzRi7gn4IUJfIJEjpEarQZfEYa09mkBvhicTuEgWR4Vqfcdwe0EccbIL7A87WVnknBEKIGlXCONKOjNq
# DATA CmyN2r1x4WiYTBjOQ98qUfIgc+qSWqz8Acn7Sr7J9hbxNvim9Z5QhBAeVo0ii6yuEQUbiPl4nrNetWPswYltH/ESxc48oqhJ/B3v
# DATA DnbHu4vxVBUtHVhQ8AEi4S1aypdCpIhQmAPhEcRpFh+F7IHnhc9f/AMQAwiYH+Mrgkr8PNMjA0kCeuVDACwtLt+O5vHP1Ab/u097
# DATA LBowBavGgwgiGy/6VpZiJ0pyn5uipZA5fgnCZfSod0+l+tvqtjvoCRUlQ5cdwdR3f3oC7jHgHA4utCcJY9ZKFGOwfQANVRQBtIjQ
# DATA xRzjN/DiFFdJNbF3Cgr/oppo6yoFszAfiJ/dWfwuGuMGQ/BzgG/om9EdoEnljbu30cEGGYWqVvZqQ5Syvf1QRpskUQczViGmaS9B
# DATA TALwFZowbv6bYpmAmkhM5OBn3fFQZjWg4BJ+nlasSli1F3eG3YTwDcxlE0tHyKk9gbUjfunFZ/clZ7CxicrjccogGYHE+AmwRaAi
# DATA Rzb/PawFoC060T3Pdt28ivIVH4BxwFUe2CsKFhfSY4a2EOueDNq17T1XOVcvP08zzJV9BoZzEEj4dM6Eo+7HsEsZIyq4gbjyHI9A
# DATA z72zSQ5O+a20ghNKkSyR9IkEQHwAg6AlP/Bv2iJ/Jg1cr0YwTxKGIYn2hpOjaGt7BRdsffX+9sqbYoPiFDnH4CKId4+HnZN+DzFz
# DATA DHY1Otnr9/YB0dgjAnFLsDGLHkL8hplZoKSRfF3ckvQ0akOqEzL/JklVlin5pXY4Nhr3Ss2pJHNV/puni9D7BmwHYhq+FrLPRyjs
# DATA fCR1Y6iwCwk9L34h/TDBXBscKL1a0LLeIS8BZ6wqnS4IMgUvlZEoq4KPwSS3JsNWIh4cdJICViiTg9UoOdhSE1JPSsKoDIZPC5I2
# DATA KieT/WIFfolWHI8KU3gXyntfRKh3+yONAh/xQ4IfnNX/CU7rX5F68/mLf0SVxIcvfmtnQQrsgSqIZHQ6XeAyLF9pspfeVi8nxvF0
# DATA dsGUJTFEnKCOhRjKSBQekvFwbgSni/9FQ4ci0++xUYkjeyFHUbKXIWQpVY8Y4A8FDX+JWpE/xl7TAz7BIS9g4wXPDxjGDOi6EEOO
# DATA rP0jseNURt1jsh/1nkDCTvjJAkq/o/NRme4fWIphPaE8lLLWBbhtwZ7MlKf44v9HZdenuLl+agl6IADa8qwpErpjKl7/Ex5u1Kii
# DATA nGjIs6KDEiF9ZMln1Go/ajhgNrHxAUGAFAP0M7HmcZCIMzh9bk+Gx719rssdOFWOZQth80f+akXX3LDTrFkyEAuxrCQlam4kA9k4
# DATA i5VNeumhpF63R04/3Sg0+2H0SZLPy2RIMvEpoQpCUiQ+oIt1AvrOEazxGkbfkes8whAf9J7V4sqkn5TjwGwiXPIwqRx0gPMXzEri
# DATA p3sxGpYES++2j92sWXCNDZdex4wnDvonyZETBgj1JaeD/YJ8RvRhMCwY0dzDRPnk06RjkDutS4hU7BtdQO6GEmPqXDGPVrB5SeG4
# DATA OzkadkqMg+Ag8JkpyukBK7pMZiI3ToRwxT8U3r31xu3AbeBn0X+JFoeLr7+exWPvr2+bba4KXiC28j8oY4dx9ANuura+phhHhDYC
# DATA aStBtnBXnKkczDFTlVQhpBV2NdSQYhJDzXyVWAfs9IPDQtzoDJLm7iC+id00vDPkfHX7mJEakmAot1XxjvLR646PexMKvS+cwZ3W
# DATA fn940jnot8GkP+qR1TtGwACaN/JCUA9xwh9693B/SK/xW2rqUl6VKSConZRwwm1E95iTHAUaB2KgkYjC7I1RrJKHjJpA8lNPG8m2
# DATA n6A7ihhRYHH8Y8w/VP4OKqSCCSem5Ze4+GcgDmW4JSoS28WLfyAB/ks09OL+8zs2gHzFBzpBg2WlPntOlkx4JHaQ4Uy4P9lXhufJ
# DATA LVL8C5L0pxeficrAYvWhNsD9Ajc8YzFY9TO7u0wIkcV2qTQI0a38ZNgbFA7is/fPwX7+BLz0yRWlZA2/zO5RQVhFzL3LvAaczQ2p
# DATA DSmoFEm2k0MQDCnhbCoGK5jt/Ii1GAGgRmLQcWxAQ1Zu7pabN7+vr1RM8Mjm2XIJEodiadPFlzSVLS0azdOPBGdA/+aYAySotfFN
# DATA /HszxlgIpHrZETNNLM52P9HooPaeqwv3HpdfF560xwv93p5OBbwgLi9YcmHaQ4asKPMEKS5KVd+UM3UTA0Dim+K1m7EfB2KHkRl5
# DATA h1xth9E3UXJC6uj82hPHRyy6WUOWchO4GFE3FlvM29zy1MRJhhOTedYwg2SkWzytETjNjWWqH7EQsHSdoi9AwjqPSnv/uFtuEPE2
# DATA GwrxFKCCuMDpvMYhWsF10OXhT3BO/AiZ3Z8sZsdtIrGAGuvHl2uNNj6RqdGeYTEpHojW50/wiPp5tLL6qK7UvQkavcVmNuruiwOi
# DATA mETSmTzr7m9jUpufngzBvzECnUkHfR33J6SbSY66/b68T/oTIQi2R7SLYUd0jOTuLtDQrvjERuTkDbp4w7z2Glx77TVuoUEflJyK
# DATA G8x/4+KCpIWbsQwitBOkxo3Hg95EyBr3jUiIra5tSNt5uG2ekXcHKwdClqlxxFd5CCJilz3sIg6X5tp2B++2YbcIPou8yWoMh+SI
# DATA 9uxAIIEQkpKjoXju8aN28n5tUUh3uwM1+rUbgtHRmN6Mb+yCkog3qru3b19igHDx5BoeOTDGoIh1JQat3Yc+NXagJPHWxmC1LeTw
# DATA Tntcmy+L/0WLt0pLd6qLi1XgU1bXtwRhiX3zZ93O/W6/fbrd3a/dugtPbYJSPoHDQG0i9lgsf40sm00a3W7n3mkNG5+ogXXGIhAa
# DATA c6momFwBMRJLgiJZRqjSM+UMBXSA8ReAb0LqvcmRitUcS0nW8FVtGKEcplZa/GS9oeXLSrs6BrJQpjcrTCRhqEAVNQZfsdNmrouR
# DATA HwVyU1nj/JtSpuXgyZrMrOw/aXH+kzEOivsWKK1G4dASxx1VDbjhxuxqu9oVaV1uVyx9V7uCGq+2HckNbTJ9YD135dGp5TQtVXXT
# DATA qzFd1Wer0yAho2rjBNquSGFQlMyn0HbFFKHDBTvhqSRomj1hUdMs/9LdIPKuWol5YdzUpi2+0k4YchRmMEkD2ppcnCsEq+ifFVNI
# DATA htedLYm+Gv2g2x2hpVLiF0VyK8YTN+T0Huz3TwDtPALPjL3hJE6iPqAR8IEkqfhZ0hvxpC+DSHlZVo3BtFYzBXtyp0xjeEULBUVe
# DATA 8tazsC7NZ+x0mbQR8DBZIJRhZRMJukYS5kk/CeRzZ/kF/JQIsM3oCcou1l1ocwjjKSizkHnh6xf/QMfHF/+THDPwgInGeThgip3Z
# DATA SQFEbuiiyobVmGbxTfMWtKSZw418ind32L0atm7P09pSjFzK+xqs7z8hwBJM4MoqMhLJxMtPenBcMfiBTjkoEUi6UX94WHFc9uOL
# DATA fzUcW8SIVsUByvBrREg+nXu0S23XPWfdbmy6xLDDIrrYrK2vlbRDhfg/m9shYhc6UjNSqaU7XS79n+iieHLwtHV40h53vkEvwGz/
# DATA v6XlO3eXbf+/pcVbS4vX/n/fkv/fThds2+1xrw+ADwkYWiBvKOMQPX77XSHFYjZd3o5KpH/vDSjpLFgixpRg+jTLBfBgfzDpz+Dv
# DATA lxydTHrqBYqXmc0DkH8DdpFUcKHDDkV4TfGbI7e/sHec2PwdR7nbd7K9LrqDJ7Wz+flhIpMEiP314Wpr5SG6zK8aCt+pfnZb5NFo
# DATA 7GPgI/YJWTVffAinbR0B8bm0uWE4hvj3t3BRvCKm9c0owE8PhND1FHCqLj4GHxmMJ/jFi9/EU334xJi1jO1Q5gOREIRHPTRTGoO8
# DATA ibYbC13LRvpl6zW8WXnaFgxaDvad24t5ADXpzQkoqwfQomJ6QoFAJUuLHsy+0fgdeqr+bGSj1enC3u/1+y6QpK4ly5xmG9LolKkV
# DATA TNKOk6qd9ukjWz8Npli0vn6EOnQghy9VgJAgE23hfglLnthmgpY8MKqR+dssH3ucz9r312XsG3f3hsNJS7LTghi2EqvI9ifieCQW
# DATA mZBohn0hydRY5eKpfssw1rIEkIBOBr1JLVVB472I+LBalaUpj+q9Etr7wvLDyEmBXH8u94rj9vh91KzTS4T6QmAZMWsedxAtTwx3
# DATA GR28fjLcEwtcdBqw+UbDp+Kl/jBJYPj6vfe7UlEpzmKTcXuQ9GDbw4Olq3kUo/jyakfmBDB1pTQVGU4ULkJn9xbNEKMmdYjQHqUq
# DATA NBViEeSp6PQoK+vkqI5+FDWZ3oNGsEhprXYHqXpDu0RTcwigcjwqopAbEefMFXthe6/fNbSMm8NkUls4ScYLe73Bwvg4Kh9EXjOs
# DATA atJUdIgIVT6BA5ChpjO0legRbyyomFKoC7KHo75UiXlPUZNjWksVzHNuzRO1EtJGoNAka5X+PLyVUZBvlYlzCitAobzbkRtkKaKg
# DATA ZdE0DkPoiuET53D+9fSot39UI5mpgj9KUiozE4eJ1wlZELNPkTTEWymWJm7KbwDCaO/phBN88FQ8hDUUYvHDNjOIC94OzgXaWz07
# DATA NNdorJHPSaScpu+Phzcq6MqXwHZAiUhOEsgrTkNuWSgy6uV2ZpQYKC/E2/49JFKx49PXHI38CftICZ72ppSejXC8P1Ms8MVXPIbS
# DATA FqKGly+UxRhZjwiidB8Sl+yZkIWxhkQ9NaVbHOHocG3pKP0xdotES3URHDfdwGIaC+X44Xek00va4+MW8F/woGBSRaKz98BiaBNk
# DATA yGqxGCPUtAW2viB2KbP+FcFjZPkylRzIFqBzAxWGFIIr0UoEcpzgYBIldQyoq+jHC6qKftRjB3yDZXRcyNv9Yb/PAEvlMu7G2Dbi
# DATA 7eWyYD9EczXEhdSMTtzDHQbSiowE9ZzWVvb3T8btfbRdLIG2jBaOzkYuOVWzGEydIVea8QJMhPHGtPXjyTaGRhMbK859x2K8nh51
# DATA Bww2z8Fj7V7f0FyGG2O33jSpZnCJnKs4jeT1skW3cPZC/rlYvJ9D+OvHNm1ffPpmRP5J6NP8R2mBTRVhkB/wDXnxaygCzKTgFI0e
# DATA kBYYrVoZhaI9XuaWxNhhuAYAoU7ZdL5xjLacSGTBd5mWYjhDiAN2TbVoqw4w1/frW7nAv7gY6lJS4Z+NpWpTYVHJa9WlJqhdAWU/
# DATA bpIe0bxvskxZKrNMChbjYhabjtl8muirnd6eX/wOHdyBinzL+BdKy1/03PjiBTHtjoAOPgSV/nD/fe9cBo7wCGEy4BOk+LXRWt2q
# DATA r+xEH9CPrfvvbsnv6xtvbzx8uPGuJakQer8QG8cnI4DCkfgkB2M4vTiOrYiV74CfrK3vmNgn2VgoPh6KTAOg32itPVh3lbY/6J7u
# DATA DYV4tCZbWihmQ7LM1KowQosxKmz4nn4shWkyxgwUYOK0KS4W4J8SXwFglVb9RxmaaU8W1IBkL29h8AYzAywmVkIMCjjiPwxnfTOd
# DATA /32NaAgv/gEjbohXhrVRsW32MJeTYfiYzZ6RAXYTNjmYtSqjg2m7wGDef0K12q9SdWiBDkqJIv5LszFQoppy+xBcEb8hE0Cm/n9p
# DATA 8c7d27dc/f/ri9fx/9/K59VX1MEbMpCPTidHw8GtuRs3bjzk1O2QCYioRDqpVWCdcKp3SuOOGQ4QDg7yGoyHJ4dHKBEqqTm3YeCo
# DATA nYBBQP08bu+TpQCAX1CPAVsO3QS9LyCzbEFMcDJ5R7DG/lXACwgRUn0HV6sJVZtufACeYVkbsLKTcV/UVRlT62Sd3NgS3IaNY041
# DATA gHiPUYt2eEBs4uAdxjyfo+zkaFBne30LXf2FJGfkSJhbfbgGJyac8z5MMKlcpIQRz61urO8IQay+BVhbO1sbD/FxWwwBZep42I/n
# DATA tutbP1xbrdtnMAapQ4pRasS5x+trO62tjY0dLduEnMXmNh9vQQoPSESaUmb5yZKoeWflQX0bQ6RQi8HZXTrDpwNU5GCkFCWZZBha
# DATA ynoRc2rPU34BnDl6AzGVDFrbO5B39gU5D8QLxblHKz9qPdx40Lr33g5WaYTNK7UtpZAaDw/FWCecHWcsZ1oQFGAoIpp9Keo+0eEx
# DATA YlVsQvhkchTtgYlNrCMxDiN6Jilxdg8pl0oxOsFjcvtpxGQoI8FhjdH5jSiuBkrNVg8yPuIFVkbRkdtOsGHlUUUPF1g+CjGbZ3yB
# DATA 1SZGOkHWzrALh6hPZjGXjZD6B/1QmsLGKO+wKwOheaJFKTgmOqkP59CiWScceThidju+5uYx0o2f3efBVn172xa7nQ5TjhQ5r6hS
# DATA kP1ycm4OhqAWwwhQ+KcQOH/LYqwR1lYDlnwA+Xx9OHkbyMGJJjMKOItxlNA/hzJr4F9Up3Y7K4DxLVoEJ2qkJEBSR5B0hnJJDCh5
# DATA sU6e9Iaoi5MVNLj0pkIvgJcEsxBLqotpaIAHCUJNpDYEgAPJq0kQLJgPtS8ULLynQr5MFFIBzWkFDMjPClgTRNBaV2Wjin7vG0Yv
# DATA mg35ILg+HbefFRZLOBVlty96ZJpFr8gKcRZqS41H1H6tJkqlF3EZ4xyCUxqEKOw+W1ws7z5bOth99vqB+PLdgyanTMNni+IMurzY
# DATA nLM7wRMD7S4Ert6MGmdxW88jlgQw+sRE6EHxG/+eN4uN8vLtqlsHZyFcoSzzoqC5UOY+zGnI74R8WqkUl7uRf1fVYTg+L7Ad4/E5
# DATA T1MbTvUaXC/TF6jD84yFap8w1JnC9LCS3lTF9DaGVzqSrbjuULGznpT2YtTvcrSVHrDREcKks/cnPxLzAMMuTwm6VUNs1utzVc/K
# DATA DdkGwDc8k8XzJiu6JqpL3MyxqCOQyw82aS7SWpSu/x5gtRJTF5xbv42ndXmZxq2B41ZtBtM06iFAd5QCL/fk5LigCm1ggc3MsgVz
# DATA KEzlEUU/1Sg6Z6hG1KLFatDlw50rzgTWR5MiWF6Uz1ynl4z67dOojRF1bcjNEN1YjBhs4EbF9T/IJlnDK9BLZStEVYOU9ebhEajc
# DATA SNZgrCBvE5L1zWhJ3lgVQw98p98dFGhcQxk8kHS3J5hRw3qWE9cx+eMBG6tw0zp1x/vE35YWFwPvEAFQ4+bxmQWzFrdJibEtGktG
# DATA X6b0G5JZVsMs1Cm022+PEkhxgrMlXrKosmDUcyDIITmiikgeegpEGGwJbl9FrwcQEX4MDdmS1GXUKy+Z272/pZwLdr7fF6RgyUOG
# DATA k6VUFgtiIcYvET76w0Nm+uzpwHsu5EyFVEWBjJySq2DKCz8nZN7oyrUBOt4rBC9RnC4lRzK22dKvsQxopptR4fcHnbB69d2tjfWH
# DATA 70mdqqVsrf9o9WGmstVDKFCiGPBJP0tm1WWs6nkIyoXGwynBij5zp0pPXoXgimTYpbpsJRglv199h4LHA4AD8hkrgW4aKoIYkf0+
# DATA pDA+6Lh+UAaX0qrVgw7H9ft02ULqLtABiM9WEOcx0UGgfDgiaacQN0BGoLx6k/EB7uDxa++VXzsuv9bZee2d6muPqq9t/31Mrn2V
# DATA w2Pa41GMaKJXAp1DIGUW/KKqyEsiVhG18cnkoPwGRKNCz5NazG4eUgbhNknPI79bjMbElNY11qdNNLmocmVzs75+3yXFVAcrNdyg
# DATA UaWWVl0H+JTxjxmCmmxDEldcKachj5by7KCbxbwlixM4hEkC4h4cmbIpzGBilHdOolt5rEwui9QhxsFJ5YTMAL/dkeIFArcsPsv8
# DATA KntoTHGWRkgqTYzeobubtvhcEWe3zuGgUXm8vvJDMQwr9x7W41QWLNviT80009fWfXMVSLrXv9cR0z6fo+FYwopg0JM9y8eCBzAE
# DATA EvoNAmYGPRfwG3ScUCrbrbXtrfqDgixEYm2kRrHkGEV9AjgZ7LfpoGGWz1AflmLLNspR65Nu930p0Hjvl+33nS6Ceqomy4HTRsF+
# DATA OkCjqQac7B5TMDC+qDAcZL/NkqA94l8wJk/Q6a2whzy7sUwHFvVEowqPjYXU1uFHQACmh8D1m8th8LB0Vp/Rmu6gwycZGGTINlsY
# DATA x2X4AKMGRIOoOc+g9NEP6u/hrZg8z/U473UPe4NBSkH36g/W1nMXBegF1CbY8hHQQ5cOyje8SZ4WQi74nr4rrzn0ygMVN7bq91dW
# DATA d+r3I6MNTdyDxRMNLhewnYqsvhDHH8GjEo1pZa15visBofxzrGXQotNrg/KYyOP3rAoAdXwycy/XojNZI2XuLCnOyHlZ5c9Aqj0W
# DATA cygLocFT5SV56AetMlSFuRPlzcphf7hXiOelUqNRvXsb9EX4kHoqWHMiJBTv7VvLGjqMqgTxkyvP0CYgiIutSsB3PFZnmFnxHTry
# DATA GGI8busBfmeMN7iRkFkDi2gYrzeLxSs/KMNY6D3IkMZ73awhCW5IoYTJl9qeXmaLStt1UverjG2I8TkmvcFJdy4Q6GKksE7n/znZ
# DATA p3k6IrRUpM0KMGc4Fwlu9+PdZL7wVrX7DIxju8nN4lsFhoRpNQ30mOZ8UTxYg4cr88Xv2FmrwVhTeVSshnU+mrMS9/kA6OSpIPUP
# DATA kK98wFLeBzow8gPAWHrr/e7pB7BlgpIMYpY/SNr9yQedBKEDoDONpSbWvJYyynKJ0cPLTcPjDVN0797YjeNi8FXRcFCIYAnF6G9r
# DATA 0e1qaoCSw1PpHXdNeYKkt2CoGEQRGYI2o3BG7Uf0J/wGt5i7B/gCsQHcgJymnyNmZE1cLUmkFzrRG2uR9hv4o3zqqa6SsQk1ZQwK
# DATA b+NShV94q3dcLLRPJkdiif8MVYmCUBrVWpOIa08QQHf8gZjI3n4RaGx3GzBpxvHuklG2uam6NcRchyiscUPwrLd29yziFNe366tb
# DATA 9Z0PNle2t9/d2Lr/AaZ7+YC3zdZbYt/8QDxwv76+s7by8IOVzTW6tvJ4552NrbW/X4G0SEW3UK5MdabY+PHueHfQvBnHs3VgulDR
# DATA 2E12t5vzb4lap4kyH3ynGJdShYOsZuzudU//zuikCQGV9nsvtmkgq/wCwPKI15v8V5Rxs1JuzlcXFmDokoXvV5s3q/StefP73hh+
# DATA P7v1z5b2dhuNxfJbzflGVF4Q/36//N+ktch7T0J67R+1x+19CLBGYB71S6wnfBIUpOZFiI+YxCC3CSal38bFdGs5Ih9H68YrtWhp
# DATA +fUskVUJdPf5uBhxzs6Eor7byYSQ3CvRzlFXKWwt1R1pKsFzhLDa0a2iAjB8LA/aWmp58hNHYfmVMvdOSDcMbwDkiGwsXJLfz/lw
# DATA 2wfE3klLOaK02E+loC3wW2QEj45PJuB9HD3EVxCDvgTtHAh2NMEGg/cEOQmIn+0JAc9Hk/ahYXofDZMeH5V1tCeJPFv1R+srq5By
# DATA aqu+ubG9trOx9R7lBZ5MjtuDBYV6U1bNde1nqdhogs4XnN9Am6o5+YziW/WH9ZXtuor2lGY9dlopaMVTLBMxiZ2uciikkpM9cKld
# DATA wBoXznTF5wvSM2iB5uIt5dbRQteN2pnrpX9uOMETTllSO4tX9mEfArUIOHBAQArgoz4ZdLj6myjRliBzuyi3vMoGwioI5OV9uBYH
# DATA YnTjx4IKyyuHnBdbT4F5jojP6U3D8ZO9dwrKycNImQFC2LibjIaDpOudQPk6yUTLd+6yJwkcMdVcw/YnHgeruH7iUhOII2+jmUDB
# DATA JlEZ27DKrQuol5ehGLEUsI9YDKN6tA9RqaUpueDUKp7grZ99RRwyf7LbETxd/gN8sn3oRGuO7To74/YB2Fp6CZaHqTW9h0ZiR5ep
# DATA qa0nL9NxzusAfQEvdCvsi68xQ5JPknhTTZkJUyAKj4o1KGLLxb/Ft8TwmCVP6cQP61vbQmpQyrcxnrsnJ4J1F47bI0BU5fIk6Dlk
# DATA 8tIoSYPTArwEdLp0+/Xbb9y6e/t1smTAVbETYZGXaQuPHTXpZlRYLBXFOijcjsq4OqhcHTZrudNUMy024WNX0KcbNeHjFEBh1vhx
# DATA gDAuZ8DOvWOtYsSVlqi6uYZhewcSETJVsfxvrF4LkT9MNPkXr1kXDziWwcPKnhQzUSoopZGfP368dp9fRfECv+ZcWf/1cX17J71d
# DATA ibg0Mt1QWjJi/ljsOvIXJ7lVUMDVKd5v7AARcAKbM3C3xW/bRCb6nKV7yq8Qf7y+vfJ2vbW5svNObLUon11TPuxZNX2vPj1mipL0
# DATA YBnQrHQNtccuGpZ+Ph0QyyASVVQJ1VSuJdOoSH1vLDYdpR8Fi6JZzkwPrt4oEl9f2dxs0VEKxeoQxhd4Otci6gnDZ5n6JKWosfpm
# DATA hFCAHsJWuf5Y11qDI8QBIHye3b19LjUNrGHwuyQVAQiTS3mADABZZiP0NOhdby1nEtGjte3ttfUHcgB4VwYtBWC+Hrf3K4PuUy5O
# DATA wf+WIva6LUn360py1BaSB0pjnd4hiH7FgO9YOt2XhPhOStcqVX/uoHjLgoCmCubCLXp5DHiGDKkvMREE2cVYIYM3JOAguAdiqLae
# DATA OXBeQdQxdmQXnIQxAQvxk2H/5LgLjsANy0VQeUc28HVSReE3SN5EJfYOgsqVgrEE8ElmzpTHCS5IGQlBE9H1y3PABhaTt3SlQPHd
# DATA uGVj5UZejYtCKlluFpuGpkctQzF7pyM4eMV7vYEJ8UiAcMxsihrwsepXye7VLYgTEPeBVZ3PhbwXTC8D2CoasiHNUPSmRe9cVevR
# DATA xuP1Haj47YdrqzuBZGhcvGO4w9mTei9Za4jS7a1FIgIbFcghQb276SWt8lOkJVBPeRFWEPv0VUkuBZ92dBEUs9LrIBwBO1lW0Zw7
# DATA a94nnjpOGC4LiWLUxPLPcx/wFQB3u50Wb6S4MXROjkdJQdqji6moFhywXZiC+QpKAnHEB8KGXMVRgfgL6g2kW6dEt3CxcB1ACh/w
# DATA NumBYsLEuFUBMBz8EpXvoend6BpFV4T6hY4gFBGLL5mjA7dQx+E1CsA7oOrhoMyeCbsDvoawtDYcb36sixDp6siLhYgDNkocfO5O
# DATA rZc6UmML+FAZJcKPMESQ7NcVhkZcLg+GT8UXbs3MJY1ppFJLkIcCBEgREizo5CenLDAakouhAQIAXMA86wPHOlV5TwUvxE3tTUl3
# DATA ENPZ7kQTwI6hbbXbFls2DrfSAaWKmCrxQPrGmZGGwBI1pWz6UgKmxNakugKMSsdlaOnRBHvNFMzkNR5xsQ90TbkxS1zjht1ajr5X
# DATA swWgWnR78bt3FWb5kbYpsG6UcIx3xwixg/ogcM+Pm8W/ILlJpmzwZSTlo4kaqaqKyW61emLFtlqiCf0Dsi2bEcviYiWd7NQj+oij
# DATA 3zDPOao6FLmwLt8R3jhHmGW6+55RWPtJl9vtqSasYckqj9914hN0yDrpSzt+m9GgXXNb7VrcOZ+84+3ek6FdDD0LQgB4aVOEExv+
# DATA I2U3p6cEa5WtCcNPWIS3vrHTWlsXB/GH4A2mq5ZqIiq5EfPvAEyH94QeFnDoYoKRakpwAzDPw9PjxRTuHDjThzJOyQMmDixRjucD
# DATA kBkjdgWeTtI+EMlpkfpbN2RLDEmcAUrs6zdGHAyUooiL1WFv+TakH4HH87luhdUd7qCmrrZCDFVh/3Bq3DCX8ODzUHzTE+A0LHsW
# DATA mI4tN0S1SA1fRE3X6MviL3UN5OlEzlb6mDjCKLZo+V1DQhxyLIAiHEcm18kDPgAWl29uoOiGENcxpCs8QzxLokw7DgjDHMWYnXTx
# DATA ACYDHumAZ8QfRWX9rhlIsAiKx9eXF1PiVOAdjnvDGmsyfpJ9MWqCQnfqW1uPN3cszqSajD0TpRDsuJCgqqodgBRuJhYwCU90xUxq
# DATA wN1V5w60hx2CaiZ2AManB0iGm6YCpizj4oiDU2jOz43tyg+vZia6f9Qe+NwTdcZIAIjsQSYEUBi39wkTJ8hh5E3UmRqMMy2YK0uu
# DATA 27wPDgL3Hm+/5/l/noYCqch72O9mBRAvj4T41vtZ11yB1O9iaDJCpdzHP2kunekdMVydyaeTfJTNRd8iZ0OaDuLMipbUJjfrzqZD
# DATA VVVwsTxfSJQl48ghZPbDcbvTzbG3p3N4ZDhBTiW6hkoIc/ypo0KiGD5tdXoJ4pZZUEteRyCEULYT2QVUSKR13B6I4jpk80JindqP
# DATA zZUH9dajtQdb6GKC3VnbsnhC6hqAnykrgG59o/TP3uS5d87pi8dQB4ZiuFPic/y9t5ax9wZf1iwTN271M92ra2aRw2EQsv7pHbvE
# DATA hmUX4Oxa38vYtWaa//w7hnJkc+Uv2iggoI7C7PU8VE3WY0xuVQvbWl+nR8WMRTTGxNW72WsyELHt5NdIpdgUVQphMWYiFbJOrYww
# DATA bwAGaAAYmtAch5aUHdZCivcUiKFWbVGB6gajLz1qPwMlGNAAPOCq5/Cle6D8QaVcan0MUge7ihb7SiydQqas7pjrhwu9TiwZrbgE
# DATA ooPaTyztkuXoESK2wiWxqizCmyKYiePi1k5LRRCxvFTzQ53mwu6eamfJKaoHHhzHZT75lJtnt+6e7/KDoaiuGUg4ZYlbHXYCTWQw
# DATA FADU2sICTLIlK1xSQLjyE+FMrPnSm5izKRerUw6Y/jaW5+xIRn8PxAD0I8z00kRQ6zK4BzpqKRnTVshJpUW3wNb+uMvRTyiRTGeW
# DATA FJ2HSCg64M9YL5Dbht0Q8y0In7rtdgFLCbOAhjoGNRnVSfwuBgSS1AhDXDRy7dbM4dM7l4L7NqbQEDWK4WPfFYuuavS1/CrHQLel
# DATA GZJDrkTifSnJ98rPES8lvoU2DyWGvQxPJseoQISrShtPgK2N1Ydrum9++lXacaWqEnFtwCc0bmbMJvpDcME0l2nl4po0lQvqezO8
# DATA Ezqy0TwlfQnLBKfgUAAD1OkNasab9+s/XH/88CHeAblArj/KN6V+hkSI15cWF8MyeMayXt14tPmwvoM7v72089GDhpaR8oTOlD5j
# DATA HNXlJJzegckEw+TEAfIEEzB9iGS4vPguRZBLCVa43jc267zegwIHcyYD1KMZwAPKscYsa8uJp8/MVKuHsX8CB60UkBHUDd5ddBPX
# DATA YD6AFmk3uZ+krrfXjw+87uncWZyyC7GHpo1JDWtTjL29hNHR7cMKNKGpV9KdopExCcF5gko3qNEnOMDn6QgxKKJTgQbo6XfbooUA
# DATA Z7Y3Hj5NIDkxay0AegYoYNLtn1bC3DJNHZJ64E+/mcvKki64WeQRsMSI4TKmvprpRmKtIoatZ++UHFpk0ObLZVMzCLWYXSd2Ga2I
# DATA 9u7k53E6GY858hDe0WbBGUNEi2nFBnXJ8/Oc8zJuPxGdRzeHqnqJXcvZuUY1Sbvd8IP+QVbhmomHXBA2Q8aiQTk3zX778twDyabc
# DATA UDkyMD/0qI3szJjIsdUq9AaDbigoF69jnCjDHZCrtHS0dm24jAOKgOUlH4TcAsxxQXJgQG8G5Jag6O4ibOt2OjjborYCYkrB2JBw
# DATA Ydxfv1fM1IoFBXaZhwwqFqLW2kaKlskev8zdzRpmi+oCjfJPNzyXz9BnAMsqRfOtcICrrmrmFnP9D/F8aW1oSksvfR38szfdaaEr
# DATA f8k4ietYCnQ0KaUezS+vdU5Ru0xjr2FD9jRdrqWheCl95iUt7VkNTG3cNHTBS3VAOTbRrIM7j5xtl2HnqwrcJ9br79a3nIpejTYG
# DATA XYWpi4LGT4aio+0+8OPk5OCgt99Dxy6I65MxihCiBVoHGJW2OMAd9RIEtfFC0U2gLpPjMbqCwqOUMAvV/DyMid2C6WqAC5SBclms
# DATA lvEKl95MDQF/eWSvbISvnGeGlHIzlO7K85UOTCFFunR91dp215+VWU+4T5dSxKdKIt+O+j1N1e2p5MMOMKVUNfxUnf23o5o3tfJ/
# DATA KSr4XDLuVSrkpzgvQcC59dBMavhMAr4q5buhd7+Mxt3VW6ft6C/td5YLmzxDZ90bHAxDmnkOK82CC9eRSIQAlLuM5GhGPTfcN00I
# DATA Ie36FJIrXoniHFvB2vPpJHzFivNW2EZvqDWJyg6rOdVxqGnSKnYesm6HmC+r1bE19q6EbmBA+jVjpMP7N0WpuVmjDRCBjY0djsex
# DATA uKh+ggWxv9u4Z+2TJg4BBjG31tbf3mi9LRY4lweUXUyNJwkUUF/f2XrPLAEJ23HgcqaJ9nSYJJ3DYW6m87+9Pu0cDAbx6Z6buSIu
# DATA /k0n7qHcPh+/+BXm5foQfloeDCnnIpkSsJYBM5FL8UzKbSEAQPvKMizd0ZWrwpsYUViDqMI8IT9TNdZIy6yuxu+hvfa7aapqDTKg
# DATA TYlIPylPo2d6R8MENIgXqAUSRkJS7tD0erhwMM+RovXgxg9lYho9TWfq63mVE9ucyQLPVYiHeIXvhRfw+e7ghgoBSG9HKKu0sTF5
# DATA HYq+p49CwXqLM7n6yIUJB6St+sr99+JZmjLTsewSxzPLwZ6pQE2OZpWv1PTsXdLRyQRpCNSObMqLsgGhQN2ZdjK6dPWvRvdIqwz1
# DATA UYpdxMU/bp/CcQszLrWjQRdw40eUJUbnWarMTdXOKnrmAa2F6UqqaORTkgyUsIvFpbPBb4g7/7NmxlaONcgqV4VcnZBn7tOLL1/8
# DATA OqKdVLaa0sHk47v6BLPXFpJVydi6DCumBHgMc2PTOPhtseVUenaXKyyh8LTPRNCMzdF6tLb9aGVn9Z34ZWaZEyvBJP/rxe/8bKmf
# DATA YaZUSKf3S0ohGE+Z1KnHtTwmz2minmN2zRbywkWn6nyo3kC2E9/pJzsVUXFq8W72HCf/g5FGx3XYnJ5OJ9u/IGwZsBONQEicmaMo
# DATA 2OrzFHH5EoadTG3UN2oEfxVR0vjoQRgyEEQYoYa9E+2dUozpaNgbTCrRphgECCSONlHRsjDoTuCQHSiVlQ0QnTos4flG1BHtD0eQ
# DATA 10wpOju99uFgmEx6+6DCnAxpf9mXadEvZbJPsce3TAj7/GpQYzlMNX1dmhd55E++zVwz4XDoTSlXeH0KT/sqlbHJpGVzV0nPHi2j
# DATA 4pomBQPwt9/b3qk/am2urP4AMqZIzyZxENx8vBNn9TSYN9VYA6u482zay2DQIQJwjPSv38mqCcd/WsZWY5uSCVv51BtUWF1KvccD
# DATA 5wa8OYnQL+cfkkuCguOUVLwf9xIxCIc2+I+nUkp9WuWAGfSebSP+YsHMcVnZOaKUiIePes/WBiUrAWYFX0JeRa/K9AAIDNCa4KuJ
# DATA qZwBbSBYe3jFuS4uYjcYUDR4KWp3Orzek5ORaBVGgqgXi4F3AL2FT6eFO55NMlC2go8SbS9gzD23hYaE84cWwmlFi2beAWKHx6JM
# DATA UQyrOj3zqrUICZFg1D+VsWRiCZQQQ8x5a2/YObVxNfAhdeIM2CO6g05L4goW4Km0hwhMsRCvEoRmGQAxZEZMCagYUFIGCrAgFksI
# DATA sYhoC3Heqh92B4cTKXGDMQv67fqb4uv67STU+6domCYRA8uwhvwIJy+N/szA+GyiMuEAtHhGuA15kOdDpmiEFQDRtD3uthgtAFvD
# DATA vWV8BBOUmCASxD/3EJAYTz5YQzHdsov7HlLe7cVbIGBJ81b89sbWvbX79+vr8XkOFa88XchspOCj+aC+Q962eIfUzJAvluSIONse
# DATA rhu2DJhmNG7sCxcOkc1RP6UjSEDwKcQLoOSm0P6FVD/brNYoLTYUTVZYp8zm1bb0sJvaUInOmNIeerMp4Z0WsnHBCT8RTofL31wE
# DATA WfqYYvWIfk7fFi8/jERwHM07e2solPwla7fckSkK9lK0H4g8ztmyzY3tl21aHzmyojCDCbUggaPPuRvNTBLj8ghbWoV5WrxtZ9we
# DATA JAfdcbkOmxvFCrL6jd8WlFHpJYI59iZaNbcYfQ9OLQX9DKosbZDcKyNmxvk0EBBp9nDfQdhPpy3FTHcMQ4SFkiUiHI7PhPFCXwEX
# DATA CMQ7wbh4xiXb6j7poXrh/NtesiHCxJa+JHHi4lto71M85V8nVS7fuftXRJQwYwEMBx0a9k3QpubUHP8PDWrItjRJjLZiheQl3a5m
# DATA frJfvtTekErkJBZek/d/BvK21bjfEmGbNO3ZZq6CjtNlautwcNs6HIDp7u2Nx+v33cPBN6oWtRr0XfLgUQogWE6mbynpe26LfSpL
# DATA jaT7dAldkjuPxlh0hi0hDwI8nHXGNO8DTwg/QGoV6ZhD0+R7zcNTChHQeEVB9SEJG9fDWIDOyyFrp3sffxamhy0zpuD2xuoP6iaV
# DATA m+VZHqPocWMqnyZSAUUuOiWphiHMdXyoGixWAl3fNR0TWFGFf1oHQ0wWhAlWe+APz8k1gY5aLZBiWq1YZj0eJ+jIIdYffq+sjA9P
# DATA AMZwE++oTFtgIW0JGWi/1Soab0J+slabXyloF0d03txEDTgDDeMvcT4bjiYLymVTWm6ChZk77f7REJCNawRyjOKhdpp0kA0QJl0G
# DATA nYqhKEskTHxWhpY0M7sh4yAzHyLlefHNtPv99l63n3EfzWzZVYA3aHoBqDbNuM/ovRlPMC4lN4KDWflZ/ANPS/0ThKriZto96bGN
# DATA ddFFl9xGN9/6MziLb51QvhtyK6G1rWCrIVcI0IpOqiAqqtihsDoOaC7NvIFvkXkDv4oB4284O/wdZ4K/46hLdPRwvURBJs4kAO+7
# DATA VXHwE37nkeZfPKrZlXjUaUG62RCubtW5KuAVoYtFbE1dVrGCDqty2LILM9dYRokafwIv4s9eR89NCJWe9NJuUcW5v7n+XH+uP9ef
# DATA 68/15/pz/bn+XH+uP9ef68/15/pz/bn+XH+uP9ef68/15/pz/bn+XH+uP9ef68/15/pz/bn+XH+uP9ef0Od/A1Udg/0AoA8A
# END_REMNACUST_HELPERS_V1
REMNACUST_INSTALLER_PAYLOAD_V1
if [[ $EUID == 0 ]]; then
    bash "$directory/installer.sh" "$@"
else
    sudo bash "$directory/installer.sh" "$@"
fi
