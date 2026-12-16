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
HELPER_BUNDLE_SHA256='a0df39b34fc5c695c4ce9052480a9e5fea6014ec8f238e6f33bee539defed181'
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
# DATA zRfvEhU22g1giRvenfeD3/37Vva/UcD/De7/7oN2lrf/Qbf7nf3/b1v/9zOsFRHMfHXoYiEJb1L+F0sHJdPpijSOup+Ox1QjjenJ
# DATA D1O8R/C+ur98Paf6Fi8Ws1R9ufxFMlef8aKbSTJSX5P0Ny8OfLVaJhNdHzhYoJ9Cf42nc/s7lwzG/ISTvf0zvPWizGFW8Z4fH58d
# DATA nGByRuWb2Q/9k4OXR3v7r0/Phl8cvHh1cHI6/LL1DTQ7OHpGbX7ow6fhulZ7R/tfHJ/QjebkqsUTYovRRvXTae2PueXws9dHz14c
# DATA DE+/2AM2u1uxbwGp/Gij5j0/fHFwiukolfwGr3Cep6iq+M12S+Sd5mW/OWqCfXlxxVhs+I42ZOn2yIn6lJMluqVleysXvm15OQPl
# DATA 9NwChHNr5PU6YOGpVscILSWOEvzdsY5pQpaE5jstC0aJnpAYcM53y5TC38VPhh+1x6pS817u/Wx4svcVlpbvu0U06BEuODxr5x7l
# DATA TpZFVVxsVdcQK3NHcQhwVJ2KGBIZoufqipMRX25SJwLXZerkthKrU3lXtm1DjvhSA8yoVpflyvsivYdvYnXb8o63tihdhWpNqf9U
# DATA P93ZtE4/4PfzxuaF/VPt49qnFRUjvfeMg9xfIMxLoNLFmTBff4g3JMTqOg9J1MSwz5KujqxWNtUhGsq9GCd8RGy5msPmxRrjGFrB
# DATA CK+UXsR6REkG6MB6jlw5ptriOkU1777qA+rspoFGle5sVHTXzjoyDHgnTcJHxxb2K3jrL+J6lKaTqukUfrVmoktlA6nQphN0skTY
# DATA tQmMH6tV5B0aYkpTlXlkzf+J37pvMZ7pm/lkOcZpuowX5oyS8FosOjJzwmz0tS7tfTlPLlOVwfNlD7ltI55FnL0DbPnBHONDcztT
# DATA GYRqoUgcJjN5eL6ziad6sP8LBgmfl5VQRrCq+NDOKkKR8WzvbM+vSAVFe2Pgw/29/S8OfFsO0AZR3zvtO9oL2G+t9piT9a9n8ds5
# DATA 3xvizNKXq4rMeuC8WGTpSjlMBJRZeO9av5QLGY2OIWMFsxAUCJcf8XIu8PLweZXZkP8J8yOhTwWxQ6Pydg5Ci5Rr501Zkupoo7JR
# DATA O29daLZIxaE0u9MJLfcMAAIFuikX0xsEb7MC3Lnfxc8wXN3eVaZOcqCqp0yDt8l0Nd1VTN5wyAcLbuaPlhfx/wVjm047YMUwzElZ
# DATA TYIF1XQwZ/ytQ+dIjTxAOod1rwDx1fwgw2ZxMDVj0RV4u/IznUKoykygz5ZDOyQcgCvI80fAS7XOlmnqTzDTxqWSvKzT1y1wnYzq
# DATA IrAuWcDh8QcYvdMe9LcegyvpqDC+zNg654Y96+POsYhJ3BPvKmzF0h3aImzqWMXfhOEqulbHHV1XCq+eq7cuHtxXr2fZaj6nbFS1
# DATA oxTcldq/voRl6NRMLr67rC2HytFu1WgOsr7VkCy06MJxt9oLd8xYd0r2WKWn6KmqPCX7DdeWFG59qpBLoqijnfINaex+MPNyha2o
# DATA Ss1zU+WUCsCncgppY+VIxNUzJ0Q3L2CN4af57Z+Chl/7U1E6/5Q1zm9A5azJ0dFHiEMHuwgU1cwpyFoLi1ysQiMRUUZqi2wOvQPI
# DATA ucQ74GG6wB5M9ZhvC7fKmXXhxuSkKnfMsGBOdibnDpcKrqb/Y99phHSgGPa3hAML5ZndkK2m7vCODsgEoOp2IIWJlfAIPsa0tY6L
# DATA 4lawZBFXipeEMmBrdSlLJmUTHTn4Dld/h0UYnZ7X1Zn4tI4uckZny+UAz7tys0cuG5O0x2KVHvsMkMPh9Ta+U5aG3FdXFSWRJmFX
# DATA LhL27fSiK/6y1UKSAusUuWoG8WdukVcQqHkZv7qfD7gOF8STwxD8KOUiargPKo6IEVbz0a4WOBoT959nLmp7fLH4Gtbj9FxkQfry
# DATA S1scU2s+slIr1JuX+y8RcpfeLeQW2pRXilpP8upqxineVwq4sy46XUP8+rq9AtkA+zLnOWTq9xCZKR6tXypJvi10gJvIegU2gfJF
# DATA 1VljqdXtDWo1pdFr+eIYUgrRwLCm/pk50i0riXv0449l5gqGHRzjrrj8+hyiC7pz/E5Spjm9nha7atGKWutavr2qAtdHUEXrn47i
# DATA KMpp/ZZSnbMb5cx4znbMV+C7x4isg/4KNoJt0YkxjING5OCr8D2XaG6dD3YuSgxCxwikbbDe5HOUIzWMKBfyFZl/f11x1fVCR+Gu
# DATA RPr8IpGT+OypbYz6XbGKZMi6JlcrX5fsA3TgNj6H/+DxZdr36ejnu0na+AzX+fC4yn3XSi0HIKmc4aBcX3nDQTT3R8i8A3eaWUHs
# DATA KRVQzizTLMQ1zIZOySRweD5dsFtZ7LAZJBnYBpYpYphcQariIFCx/FgtsEF5QLpi5yGudgZzAHF1m1/ELOeI4E5JRHL3pS4HfgZm
# DATA o1T61S82pHSv9jKaJ0r0MvawxsiTihmnoSuPfPNN/ufHeSDwmvECiQoeK/mTLihcrBEuLJTHb8lXTzPjJjWmLHVDx81Qm3W7olXN
# DATA 03lV8bnaOu6uX3PYvLqqqfhcq1SzKF6UyZQwACFlV8N7SKSkq+V8RecGDGHWHqBhfkeR7s0ayi2VAXLC8SFRkPdqzcYpHzQiYM6C
# DATA xSH8Ui3qc9iQ6K3OHxFC9REjFv6uoy3UfRAE3S78KTuWg9n9tOT4ft1GkCtdLL6tOR3/ViVGhlbZIs6yKuMNNzCp3FhRgaDabeqK
# DATA 2iI0WFDoqm24qA/ZZw+67qiXb2vV0Et+zh4TMD/hSBR7DqkgCjZuyNSV60u72PJviogzYgpv5GVUnidA32936L/ItZvNC9UN2y/0
# DATA AI9ABbPLGL3jtiSr4wtuPUlLmkNHCgoMoik9jeuXc5RL7BRqb++ldd5q7ahWpp25ZUEXrNAeyif6UwMdCFxgg/WXmmYnFLsT+8d5
# DATA u1KiwSkyyRkw2p2C+q7u6cuDk9PD4yM1MFf2aLBP9DGuPulVColxNEP9VmJWaLmYM+osa+5bmXAuJvjuoMcYcY9hhbab2H6qSARv
# DATA 1qZKG+o8k1MFdM0CO4RDZGjKqjir/n1jihxOghhZv8eSiW3valckJtQYb+SO6jTvltxZa+q6NY91oWHBx7tKoQPNxMXW23F4+929
# DATA AshxfdXu7qyNV7Vue8BJ1ukdDDGqe52Q/cyWu219qbvieVIOueACUOv/SBe/5S7QPWtvv2WT8KltywCynt3POmrOawSnuhGSWqst
# DATA wv4CkR1DZossxZTPxvAq8S2s4U+KvC1jU3Wu0fQI85duZOMyR4uqgcq6443izN+8bTY50mXarKkD9EgRaE6qqYuTdL9sAt9z9Zdo
# DATA SmAf93pyuk8ZuKYbQJy17t5DhXEKJ8BN47KQztr6i49Gw2U8i9VlN17u1tWiz0EfpL7X3aDKT7qeBnUGUJ/7sw8DlpwB5BJcr0DF
# DATA ihfXXGgrCjAjJLKAbvhSKc6nxJEMdumtXHVD9TBzvUmSEu6wp77kMNAVDAAv6LqwVGMqork0OUyGRBol5Yvya121fYL3148TfW89
# DATA KcSYaxQQh6FyYCoJCSkTP2NYfpy83a00xMDbxChIsti1NlBtPWX9hs4cXXPcwCnyyGFCim8/5j3txOl23fa6qan2r7bcvaUT0kyf
# DATA vVc9lBftENoU0kS7J8YPpTc105MGZaYpp9E7+tY4OPjZ4SlsCfkGIvzg5auzr+/uKbFSePJDf29Gdy1ZwW+8vmm+Gk2S7Iq2QYay
# DATA 3uwBdb/oVZKVdDdfpCFYKXgYn8qHLGHLxCtgCnyln6+CSyqxA4s/SJpe2ex/E2Z0P0MCSlHH3Ut4E9dDIdyXXRD9r8uqSutj4OQ1
# DATA Ha4vkOA0y6PJPJHbK8w9Kh/ZnMT6XSFXv4n07FSWMdv/0TgXH4ry7gFpIAuVTLuSSjCcHNlYTJeL2NpMtq/BVT3WejKESGjDO687
# DATA Hlw7TYle0OF6MC1rv5XCA+lc0ZpdOgCtA6qnhjGCSl3rXQ8UDMjXMLi3MWHp0a0l+Pvo5khT3w4eXpBi8wdKG6hqBhqRVC2CEGjI
# DATA kqwtXXdA1OhJ+auMc+tdx5gvdGIXPOCSBUrrpaaSJmQZaLrqAeur/MXSiBkkVotrDxfCYNr8X+SMQT719vvP/2+1eu1BIf+/1f9d
# DATA /v/38W9jY+MkxgpVfraa04U1cWRVRuYcbqllHaBTABNCI2gcorIxXk3su2nvSfendP1vkaS/Gok+o3+51R/R5+p5Jwevjk8Pz45P
# DATA DinTnQ8kSQkY9DdcXoWLRpI+maTLJZj0T8wFtrpMTOGn/LVN6/soVpZx+it5nO97koIGVgZV/kHJLS7cGZe5uX+uqhJO8Zf8MPQ7
# DATA 9Hzn8Y2LhFQLn1fL5TzbefLkEnSR1Qi94nq4k9wk7pzJGjAf1QXDcecdvtz7HOsP5s5BiB9p57y5uR1sjjn5p+Y9O9h79uLwCHPg
# DATA KYarAi3zNEuompK+NcFk/1V+v+JcK1eIBpvLriVf+vcrFPxVhdDzrRbSbEc3U2DADgsmQyzJXeUthenk6ZIyLoo3vegSPta9RvQa
# DATA gsvvW+EEnaaNUSB8yAUjDyO+qTEfd1B4taIPpgtSQ60e+e4ChvOBm3CcG1erFiAnsAhnwWVmKoh+Unj+jKxp08Qr3qNovfHI6xnS
# DATA xSUFvsy1Eg3uRC6ytGoP36D39BymIMXaxu59g1zs0aYlqlFns6BzvYiFgqzoa5fLG5wuHOWetyPPwNz5KFvR6rx2YS8oAJ4vtnx5
# DATA SUXfZKSEndJ54K1Z0kEu3gzmnsW7nD+FZASaDmiWktWEI9GVwdas/GCSpUztZIFm4hKD35Mgi7NGrte96xTswSB7gz0/o+KD6Lnh
# DATA DvDsGb0HHfk/xwxl/j3CjuPJ2O2sfAVL58YJ9C4+5GkJ9i5KimupCpbWxsHUejwJk4TLBoo5dDfjlc+1mu0Zm+jYn6KsnTU3gJau
# DATA fdmtn2vhOTdfLtxoGr+kjvAQ2qsfoxJcJzE9ZFU4l9uHWi/f+tBpIpya4Tq3kutfN0lKN6YpTBfjBFXrEhzV1Y93/WbekXvGpS2V
# DATA y4CYnminoGkEESXRgHIP2ntk7pIhx8eupTU0FqtZ9VwKWmKRPpzeRZ1TwMSpGwbzJV4ALdPlHzFSoj4yKLtTUPc7zboBvOZkoagR
# DATA s2UErSkPp/v4RByhelgSWGN4hg6qOMr0nCfJNFm6uZlWhnl+bADJWkFeEreNrPoI+T7YRpw7qm7e4/u2+JJRJzQrzTgya6Zzm8ST
# DATA iI9C4W0E8OYOv88xXxkLaxEOWWopkz6h8vVCehVVZzHgwoq6kLmTIqWWmmVR4fK5y0W6ovsT1MxgCPvKP/WivjtbxgbTEfMe8xfI
# DATA vHvXINq7w8Tij6lzFxxnRXTv7oWHVav0Itf4lLK6b+J4LsDh5QfATNW+od8sXSa/iRCz7WYBFw6KFXFaQ1q2tSQ0Zu5RBfI7Wy84
# DATA ccP7Mrl1f8wAH8xPeCX3EVhV1VUXyEkS9hHat8XmV45TP1XZcTsdWsOy/hJf9x5pOw0dhXSZaoQH9VifmoqWX6lZF6hrTo4A4Lru
# DATA PAh5lANbk6IawNCk7t3lzJRuV3bcsEQGFXqflO82Vel0CZwzzO09l+FZQ9JhPrTZ72NxOk9NjEmc+yhdzcjSdDyR0sDRe0s2thne
# DATA 0oL5sDHeNweC8B6U8mZei0+lY+xKTtHY0Yfrjk44+9aKvfIb53f1T3b1pt8pK8l5omWmoAgYD26eaGe9cGRP7C7Yzcj648XC9faO
# DATA oN2be8ORrhlQwsUfvAT9h74Wb2N4H1G2iREJtmWieBKjTfsUeIpPRXjrih3OgQgpdVBq17u6XmF1F1Oqw6uXppbT2XhJP9n1W48L
# DATA Ulp6xKn+WBa2lOVhNcWsicw6TFcTvj4PnfCTW6XYJst1i8P9jSv7uKgA8juB/c72zmhTWYjhqa4eTLemKwabo5RK7bu41r91EV7b
# DATA JPo2BX1Z9mBck69i2lWW65r2yGqt8rysAFuvKxvyAV+2ktRuWVxxCau72ugLyez/9ZzDukjDb3GMB+q/tAetjuv/bQ56g9/Vf/2+
# DATA /L9fSlRV5wMK55CLvNjpKrY/KixgoTODu8/fm6vbcq/7t+6/AjvsFZjcb9d4gy3fr9RrsetP8EFnUlvlLBd7HXbzZSisxGi+d400
# DATA 3fsPMlNi0tVq9oZ8b0vgiZNgOoqCHeeIgmXt1bBGRj5CyxApRZD6c48c8fOSChkq5M2hqmVwCfwoA9tHKT9yeTPNx0TJrHR2S8un
# DATA Bk9UYRa+DKSo6E9gcUvf0/xxk50U67uwslnlak1OMuSKAHSCwHkslMfPYY73qZPv/8v7X3Jtb1XI++/gz798+MsPf/7+n4QyN9//
# DATA +v3f4hX27/8BC4HrSh4Cf2Yd9MtdQS2Xf9pn6swzOZ/6iDLzdw/OgGqNywyo9DgWIP/1AzOgxGnSTt8F5xVK677Y8QMi0gAJlEmD
# DATA 58SfzUVCgSwFXcHJNwmt5rjAoByYq/osISg50TMLccX0oHmCjjekmXPGh3tPOY7CP5MzQnDn+DA5YEuw6dPgdKFMMrOzoNOF3RJv
# DATA dEiWVkP54cGzgO//L4VXrudOWP/1h78gksJK7vAJy79/+AuqCf/hP8Hjv6fy8/8EL/0zHxksKaAvxGKBSMcQ0BIA5qbulGUCCqZR
# DATA v4uEEyym8OHuQZj/Cxae/zUS+fu/BapBWH7NZfGxLD1QilWYHuvdv/8nmMpfwve/WgsvkQxAWDeRBYL9PAf3RXlGmFx3NrYCS+/0
# DATA KHeb72AT322CPbJ6u/kOO7xrAOduXP6ikkvHmisXxvieIJbV8847hlIX/rtQg/EwlYIVY8IGdHEeLYE6mWQ9ZGPCOd/7mCxLmxvB
# DATA QsAy/OP7f/7w1yW7+G8qtbJzV2vuXH8kOn5fomEVvpo9fyLeTE9fuMkOjG87NWa0f/P+7+HLLz/8uY9/8AOQGczuXp71+GMvLsSm
# DATA CgDellZeAUDFAtd2Qh9VJOxbzxq21F/7tNd+RRP9H+y9bXdb2XUmmM/8FVdyr1xcFQCRkkpVhgpVzZJYVYwlUkNSripTCAYkLkW4
# DATA QADBBUTRNNdy4mTSWfF0kp750Gtm9fRkzXydtSoVO3Fsl/0XpL8wv2TOfjnn7PNyL0BKVe7pxJ0uEfeee97P3vvsl2dTdgh6rMb+
# DATA 05e/Uf/vyyXWGkkxJndB+o19I5dMzWvsjRJcPfE8RKyl50TT969b+4U6ADeZfRY3++PTEVD0m3gkbgaHAT+nmTmYjk/VlairP+nO
# DATA p0Mmp9SFt8wpEV+RdELl9OwDgcF5LgvIXo4QI0f8ORPin7z8J/X33738OlEz/AtMP/JzzAICO/E3L3+ZfDyYfTI/8AO4y/WUYgwU
# DATA 44qIXJlEcMAi+/QaERw0mNqNG7evdF54M8AAflKxSVgE1AKJDldRa3o4C8U+J6EPkLys5Ut8FTLjishvZZxaK/hRZJT/FRniz3mR
# DATA KKcK50BJ1ELRGVFnJsFaFT1MqFY3lEJ3d1+KXh3fiEqsqV3CmfbhN6fA5QMGCd9qgTy0r2WhDo5dS04gnPDGRdbQcdbj/MYNfOlE
# DATA xXBHjFSCGVhR8DDvtCDixcPIvqvCxHpTOHQtvfOiRxKawC3ZcjeoBrZAixZnh6rRP0wBeWMM0TROuRXVSy0+VVvQTeii+MYZAaEw
# DATA 0OQ5LzqcH9R8Ni6YXKA0kFburb8NRRhFX+WZcWgFyWaqOEhxsB8p5c9PBTYZjmqBO4AjdfKYHLlzqVpA7xZUE0qlkVH/J+z1n6qB
# DATA /A2ID0q+C0VP9egrRVZ+inzol96UgPiqvnr1l+IowkPnaoT0xsAuDo7Ouhwny0Bjcs8MIldrMaplUEx2P1lvqEIxuicE76/UShJp
# DATA V0Q+LQtcpg6m05aSH99wmD1aL9DnYn5SO6FYd5OZVZR7t4wXlO/il19FB6/GDWv1H1Cu+E0CmbaAZKoHv335L0JuABpVOHbOJQP6
# DATA WTR3dCo1ERkfskpwNB8U3d5BMR7OZ+yMnjab6B6FbwHosiiJ5dc8tGYgBDAsQOAEaFCB5QUwdaFBIVLtDjVfLH7+Drf/z5LoxP4i
# DATA jY5Lj6BYqmngbV8BE4P8Y+oo/RVkQKPjdKnGsUXQWXsx7mCfIyeKGDRBanQSXp5WFmf01+NpuMuDjzVsQ9QPoXzmFdFwKlog3Oqy
# DATA jjm5xh0Nz50uHeqBCgBh9N3FVKF9Jjl0Pet0LnH4kMAYOQWo4c+BObz8RzhogoIamvs13GjwWGoRpvRCQwwOqWMZzoQYmE2nHayp
# DATA rCi6riX1XH15+T7z52rU/0gM9tX/pP7+5YKVtpBOossSRUM7VYpbgad+1SFiUs0puIq+qy1e4/8Mywp3MrWsf06aGTq0V+A2ODYp
# DATA Qwm9pw1RJubosk+2Kdf4X7D3Sh76neT+UElsg0NrBAUNdoEudNQWM9l71hmi75QyMj2rh0nUHQ7Hp6QD9CeurqfS3PY7xieVXVfX
# DATA OheOLV/33Z5I8wg3HHor8EWBW17CnQmzMv4jnrZ/htNVdvS0oAaeEG2n5ZVgXc59EZrcKdYd4VNJCePCvNsuWELHQ6Of6jN0EV/W
# DATA ovc879dIue+u6PXr1+9Dj3Bt1Dmf94ZI6ft8T2Ev+ZG2bcyOe6Cx4Og2cly01BWMJy5PMOBTnOvV4hGFsgAef+2kUA71oofBKEU/
# DATA rsB6sVJF8PrfpArjPgXT/lZbQiNVSh0apQt/oJ+HFTiJgL/7mkoGm49Unrp/wlyooJFUR24JBVWZwHIZgKhSVlTqHwJmIrHiYCtw
# DATA pZiwHntarLhRAfPkJ453W7S43ylLTQnHStPW3G/dQiVBLT0Yjg8oEQJdfUo8YIhBLgk75c3EZRlnexHjdGWVAByLK12JC5iwabUY
# DATA Z1gDP7i0qPZ7EdN8gYXu7/4QmBlYu6WJkSe35spBlMshlzmKCwSUSwgn324Gb/K9caJoteYRTwoqMEmrSIhtjh9einz2TYbXznrP
# DATA qn2GjEF0ufqsjj39feQid9VtVSW1H9xyw0JV57KFtW/oVdOg64Bf+p60zZFNIjTOtEiu/wFVQabtqF+yVvOKJSP8PwgdNs+CfOzc
# DATA KzgqplOtODiKn0I9UKrHk7GTQ59AJGK1fkV1fo52/i23g3bIddvTynJ/4rR6MjJvMbdPf2b06Q2Zi6dGxA9hdxmKFPBev26iAaU1
# DATA syhOTpKDUfNgDqgtJdUXeWk9+qbmz4y5wuqJCaqO5bPXEDZ1CWhI3qElgCLMXrFNPFFhT2mjACoSfp8t8N4lZrR7VqgbzcYLdb9b
# DATA u6LPoZPN6Pfh/wfh36t+/rfVO7fv/Jv/37fk/7c37Y0KOpTqQks5sBQjg/ifgmMcQJuQT9UN1gZ7KzoFkvN4PqOyiCuiioDPeG9Y
# DATA LJ/67XA8OXv9pG6DZ6rz5tesN1s+klynepsOQeQm5Bn3Gbgxg2UW+8PPcESJLYdqljr8NR/h324KOTjIlJdlpBjlDAKr4LDjLbqL
# DATA ujQla1k0GIaNUaRaD5VStolRednOgPTgH2ZsQ57AeO62xEz/iaIBOlZBcW9YHSVLHoLyKnlkyAPJvJYOWp3IetIf9J6NxkqwPiSd
# DATA h5KdEXZmNk6K4/Gp2ShI5HCjoDQ7555QABnuGLZ9q4/J8oSv6sl4QrvTiUlkAEecQsrxJe8yOgmOq36gb9rW/bNJmYbMy0qUOX82
# DATA ltEqgLfIn7L3yL+AIc9NdaJHRtkQFibvCXvwf6vLwr+Ahi1oCE2A4KbiurVF0/rodEIa7sjGLLv9MdMERwwRJbuBHuPW6/W60j5m
# DATA 7aPgVkH67K99twt1HXv5O9e5AvpsoGLVDWzW7SGAhfQa5gNh8vLJTWaT93Vhc9as+3A9sbENjHMsJohcM9THCGnemzV3u5uPth9s
# DATA 1AjpeNaFd9ZnFgr+YbI6VmyxHJoenNr4a0Va4OY9xrttrn4ts2P+N7ylfqnmUV1J6d75K/Sx+S3okH4H9mVYFnUN/bWa2eBO/ptX
# DATA PyX7O9y+/5n8ENFg/+tX/zF1gSC7PNd8VeXZdpwsUniUtux+BDhQigVpJQT/nKJelX8mP4bpWVvDBI3P1V0L1Lo8G+oBXjEJbkI/
# DATA Vb/9JCDxfrWsLlVNaHGojsCAO4Vy3WgG8eAeQPYcdCrCVTZXT1DbW+PycShszioAe+RoDGp1TXQKJnGB/IgNuQpE3k+7D7e+5+4n
# DATA ozs1RXY2Pg6LmLcPNncq3u5u3/fqL9W4Lk8gYdshVfoSNt2v5JYkG7nYlHFHwor+EfWSj+hUvfMOGThKD88lBvb3ar+TcucfcEi/
# DATA SF79ORE1cMmtHpA6Tuj9/U/sv6snAj5SlA7tzaBA+hV48KpH5PJWEw3cXVUChNfKLxPI32GcPHqTyfCs61I7+gfisvAi77BTfUnB
# DATA Iq2SvCEoR4xBhzQuyNJA5ffpHHfq8Hy7u/Nge+vh5+qs4i+1vTbu723vmAdb2x9tP3y4/SmDqcpLKJ8PVewIT4dt07Ey1pwzL446
# DATA aiJNp5hEdOqJfkLUoePs8JAga4uXqYhJkqiIiFI8zdRlae4vyUsQXX1+ze4GsCuAALOvE5BeKi5kCMetFlc0rr0I6F1sVmHKCZvP
# DATA vrXD1RNACA7YFnn0+/OxEsVVVJUfDpV06bTMMTzmSsH+ikLzAQJtd9CXIO5BdEGoVxO7iQyLlA6YVC95n5vhup2ZtNHe0EZvhO5c
# DATA 3gozhgbDM2tL603U95EVoa6ldTJPVBXNKKWSjaZwQcnNJ8EgC4CDrvEYAIA24jPiSHTRUZBjldNbZsJer1SHY90SI1kJqlavgrrV
# DATA M1m5s5j6zHmq0yUkmv+kKOQ/oASIroO6bfhcC4zhLsmkfGdvHP4YcZ5tJ+1Msx0WomlgaoI5NCFEUII21XyksV77qaFAuReBRMYU
# DATA 83MZeU4JZUglviZrRKIYE9gQfk0O1NZsglwFXff/ER0M0ZcQRW+MJQlF5jr1sA7OsPxXCijNJHfhk/0U9AW7/NC4pTLmcvdYXQv1
# DATA Lc7E0wKpcLmO8NTmwmrus0AGxnf4UN2zAfeC7930EVrRWjcpBw09oaAj7UkPFx/3pqgqaEIX0f6opp26WNEufzNXs6Ct1PB7oi7L
# DATA p+Np3/xWN4nFK/e3Np7iT6XyxDV1IeP4GlZUiQN/Rh7wxCB+ghzhNwkupBJEOG4JRPVXf4kmp38pv4AakDGrsqjVoO8Yq6eXqc7D
# DATA g70Af/3JPAekV/jzaNp7dmLTqDjgQmVLwXhFGidNFWCvFI0VgwGS3Xz0vAYqWU7eLQFqvsjP+KmpOhaV1pupzkNk2jT949oHrfwF
# DATA rMh+8nTWeSv7APaBDbVRNXL0DLy+0W7e+HepJKOQLjsHJXeNayWUIJCimo88ugovCLAOkgSY8hQymnRb0H2gIW2zFXVlR8Pes6KN
# DATA VVbYE7h++EdnQtaJkDG7ylthA/zKgdpVn5vU8OpiCypwQIlWwg8k6sb/FjrHowHS1mswH/Wls8qRDsxDBw781AG7EEebYYIRcCXQ
# DATA kIvIOWpQR4PC30s6FHwxIhwwGYYHhi4OdzwYjPopXg7Eew0GByXgFkq/S5Kwe9+i7QBmLsW0oFYTEF89M0qRN76VZvu3Ov6T1c6V
# DATA x84RFhBBdE5juWidU00Xrek49SVH+m485ZUVKXCWEW2P0pf/lTkIOLH/DPkvi6y/ApWAIkQk2P4i0b1I6MoX90LcejYYvXCSFdF+
# DATA w2HJTYwveBdPpuMXZ2TEodPksJp68oVa+HZ62Ov3z1KrPTQUovbBe9dEctxmo5O5JIKqIypR+yAoy3Z60JhDV/FWxTcmwwlZRWnn
# DATA dKT2zRhB2OnDFRfTDeTg+cgSk1GMmvDwmJAYErIpXRt1r/RfGJ4BNb8v0ma5yHC8O2DWKIAX16Tl9dDSOZiUk+yPa0+LG5jDYYpO
# DATA CE+Lt7La/h/fUxS3di8LAFCFTw+Nh1Ny4j+KI+AC0NTRo1uIHEl/3+4Q3YzZQdWFAmW6VeF2PZKwQppq6YSMSE0F3hFAfYBnEKGW
# DATA hLCX5FVC+RqJkX3HwQUVB4z7ojqDpCM9TymemiqBR/y3rulc1xTmdHJDBAGl5ohCBWVP6PuI29QIpVSeUKoCucY5aoOxKhexAHv+
# DATA lvETauKmgQaypOE/vPBUNDiPGpUQfmTh3pE5MgtHJ847dbH89PcgGoGOBOScn6MY/AuQeFHU/RqVJT+nJ1+BTPw79Lj5SlGlv1FP
# DATA f4Oi0zSHSJ+cKMg9eRVHqgVXcQo4QrWoefPqr9NySEWTNBZgoeqJUC4Gtw0SrIx5wzIQYONtqxU1R1I95nsSVG4yZIndT3mdgixV
# DATA oYofBTLDxrF7ssp91VYHMYCNPjbIj4cZ7ZucFhSbwOaDNGrwV/n55wi5E9LbeuYFo7175513yhvAdAIXckVU73V+2P5AxzGZ9WDq
# DATA 0ZJzHVm1lfisGG0Hi2K6odFzBM8DLw+8DtVtThmbznHOnrxYgsQI+JCD0xH+tupmFALtmTr36S8HnHjf7jW0WdgOwb0WP9C6O09Y
# DATA Y6ZC6Hg4ycTBCDzWk8C1/K4NeyjCD6bjEep1aEbV7XdGOeWLiFxfEqzD8wTXFPW5mfh9fQ2FJUGPRqFB1MSOr+TasCl75E+/fpEK
# DATA 5xhcSpQ8gmWlvsCtA7pic0t13ECt5e4q4mgDxAx1nzX42G4k9wgW0ifU3k495U/ky+8ke8e54rjFLNG7Dk5Tbz47Hk8H6tQNnucc
# DATA PjvKT6FT9/hSRjmxyHo7AVjh2XgcZo450kbWwaisC6gPnA6eIYpw2z1euCDCFmTCU2nd64Ku+b5MkfED48VO7DfWOgT7q69yZddC
# DATA uj6Zu6BqUXc1et9zXJCidEbcaG1N56qZFq3bhQuvaZe/fIuWy+j8zb5TvoOhFVCtPqRg2cJeAUFnFEzz0CD+Ev2wGLopHySCilQM
# DATA 84dq1zcwlNrq+fgxCoAMeMmP1OHwQqJtJfYE1TlIQ5wpaO4orXPKON1LTXHAYxGOI086DQY1UzwQGGPSdtwbsGOZCLVwvebYJaIG
# DATA RfVY2WsyvZHagBINmTlQstB0Mh6yTyM+UwvQQG+OOTvJOvCyUoOoYzsi2J37nOZeK9fqyQ2hMQQDz+AQXSgY5cd9j+7nu5pMYoGO
# DATA 1yaSzpD8yjAGGquktx2j+ERMRxOkUkHFNUChVsVrhzyIsccFE1pF+FSAYuh29rXf+sF4PKxJxEP+mwa9O6NVMISD08bp2YatgkIN
# DATA Eu9WopvHz1rojKTkmXwCf9RoG0mLtA6wNzZp9wN67e/zKXehZQZjB1zwiIsLIWtAJ4EYsgANPy3irKautDd4W3/ki4GeNIO8PzhZ
# DATA IANYOWfpT5gkNLjt5tnJMA37V6uoAJOXNmcv4DCQKwWOG929/RJZkDm5wk8nMo7A5wCm0+gNcnC0Cg1PWifsmqDq4FTVPckVr9QP
# DATA wCcEZVT5G5gK/x6MEOpWPiKXS8UppvlpbzhktPEb/O1wPJ4c9A6/kPWB/ro7zWkWHaOt0V1bcYcc+Gr6jU1FeTbBqFTZtmElcKiA
# DATA 6dQoAbBTiK+p2gJyrb28Yeb/UBc0XwskL2LmkmXagmscqqtVKdBgu5Ai4JNCVzKAf/hr60pl18W5G6AfQKTrmKLNfmIsTzDRQJ+1
# DATA qIPEfjie94+GPUQnTZ8dAiHIlnQN+zmBdqEOH3ChDNjbb9EE/A/J3sPdkkGppR5P+8YAw5bMJYyl1vCkt+bSU2K/MDMCmRaKWd5D
# DATA exzcDPq9ofry9WbgJ+RXBJaLP4VbOlzj/fFrpynTJddcBn3eVe8e6egK008z/ppznsz4nMOUVc4HtotIR2Lgi8f9v6N1/0sCi8IR
# DATA f7K393gXoHDgjwaO/+doeUOYE2mj+dJD1NGbA4z/P0cnq5+ZWKLyySuB4IOxLrm8y60uaEu+YhvV11Vr+1Voh/ry1V/43UY7HZJK
# DATA Qc/gZ82QVbOx6YevB4jskMeURe/OndssAryY9s6ijUhaTbK4/L2gqU0qzK29a5vTgMx2J7ZLNzKZKcQ64JL5pfWaYVv4iR7G7sbD
# DATA j3b3NtYfdnHHdR9v7+xpaY2rlN2gMxZpsRZ2Ws+7fSDzfjivvHHrs6ZlN284n6hF3+EiWkpzzmhlR8MjjS6qftvLHQuvBWFOxJB8
# DATA yKPjbEqyf/cmA1wJkL/tDq7bfXbh42BgdWjdur2c+9B/JWPvq79O1h9v1p2TBcBAjBT0ZfKZajJwLrPYQOxc5nqJxLYGzEjVnsLb
# DATA PQxiWRMR9d/OX6zSC+ue8M+M5iScEwwl/LWkrkwJib7uejyAB+juDhjau6uXGoDtv/pwmT5GqbyJuS6Oe1OyyCzwY2I3xphPEspq
# DATA zh0p4kYCtZIvjU9GRDZ0jCP2hXS/vL7Ci9L2Vm8FDhxY4H1lL3l2AC20ldLBGA9hMmrGl8Nx17CjJ7mWkRyt08YS/mDGtz46lSte
# DATA FJl1KhETICt9MsUUGvupGvv+audyfQlak7MMa/WAhhnWxStJHi1AuLhk5sYTqMl05fWKOakaoJAAaIHcadkPv+g4k1HdKSNmLZYz
# DATA /rNFQosbeip9mprJy79H0eMv0fvyS7BN/wKLUxg5OYxpfxtA0v0aP6XnLLh+yQ9/ZaDlaEq8K5d6iDYQeEnLlOpZsPe0tpkN985i
# DATA hHNHbI+FoIdT9P9g1Pmfyakh32TEkbPO+uQfJFgAEPv5RHj20QNyLuQT13AAhBfkuqfvIXH9YFrDa/Hq+B3wVaZ4pkImglC3c9TE
# DATA 4K2fIgAQwFxrGpGKteQNJ1VTp56o/4L7P23/lr2ru1oX0ii3kvMLTH8JtynzkxQsrWQflIuTY4Aeb6k/SBuAaLE0EO4W/cguBLZ5
# DATA xQXZFSxq8WtY/DYikwexBGOFXV8krhZ1PdfDBWImGdGsb0L+Yua0LCRzHaeyoIrBUWwM19p+3TFpDYo5E+MFVaOyCKr4iFcg9QyV
# DATA YctCZed24CIwnAS9UV2s6E1ZjzTYP3z6IXasHVRNAuM6dKzt7gTyazg6Un+DRYavDC5XuBan7JxaKpQZcIXOTecdtqxPWxpNbCtd
# DATA PDWMktBKu6poday8EgIL1dNKq7LsloPmxyqd4X0oRlZSz4a9z5hWrNuNWgTMVGacIYIr1wGEYZs6ydoLKIPnp0F+MNUA9zSaRdcN
# DATA qpev4aWWTbvRDIZUPekKQnA0zYvjmoaYML2v+zJavcJ66q+VAXAhB+ou0dm2q0/U0x2vEkcHR9J0O/JaYAhiCoHle2i/RG9DRBMe
# DATA jJpFPuPsP7WU80aR1cOFuULfp4irImVPBQc1vHDOtUXBOCO65nEs4ZjH6RuTAhi8WskNNjXNOWKBTAjG7ao9cvN5b3pzODiweO83
# DATA laCQLh+Y9H8ZrYoRAgio/WcUd/IPFAxqUGlK3fX2Hu4q6em/SLUNCUu/wDuXlMO+0i7H6r//UcJD4hxrO8Y5+WK22BETNE7ke0lc
# DATA 1p5JddoP8ymkA1ZleP5bpVOD7F37YfLFQsCogtFtOPhR3u+a7bLPm6B6Qav9VbzBEFvEDSCS+t7UVJc3pDPmYL+sduRwI9vporpL
# DATA ke1dNUbAXRN7syNyLkO0kJgop+JwQs3Q3fNSspsV7XLzf4BGhJu0UFP8wOA0sRevUVzqHcTzakIe/e+Mdy9cmO3Lfaqw47kFQw3I
# DATA DmRJrkLdbZxw8iUjv/6L74uGkY9/gareryFAQ19rflUZIsZH+h55ornuthwFUDLXTirNF2f2FCyi3/uGinaiVezfIhgxx2Jq5i3z
# DATA tlNX+75FZtZRR8XXiNfZc8YsMSujeV8AmVtOgykkzcbeT3e5B+4WdyzKj3CwNo2O2OoPcrASodhTvd9ZxWg+5GazwF+UUHKxl3QW
# DATA LhVpawJ/0Ib2M2evwI0WWABHjMS3l4926Kwc90t6uaoei+PCmWONcKamNHxbbrdlIRoLr2NUIYr1bgSrrMuXRPr9vP8YNih+B3zA
# DATA K0FWfrWxXCEUSu8v8JyoJ0JqGRxdWoArWbUd6X7KQHCeo6pOrfA/kwXN00kgRDUiJYSajq+XYd2/ZOx8F8QuMDhZw1Jk5LEB+2+0
# DATA EICfO/pZKMkeLXYFvb1BtWlHCiFhei+wnuB+4oXUh4EZl/FPwaa9rC2l3Xt9ZxWU4nlL41/2XqIPphScauSs3wRPlAU3FXGhEq5Q
# DATA 4Ltp0C4CJbXQa8SXzTUjuxqPBQ7A0f+9KfsOdGPRRjO1stKjWsNyBQWL62ytE7U6/uBmXZ2seiuRhFn6DojrrfEhUTXmjKMeM/C0
# DATA A/tefenFcZ1RSlbC06WgzKb7XjejaFJ6W4pGqOkBbX28ufVZd2v90Ub3k/XdT7IwAiOyTR1qj1hzkXJuRcP8We/w7FIzqQ1M3dnh
# DATA pASoI7ScRjVc4qERaqlDde7YlSZnUZxwEHGlOAtGXPmRD196l7p7wCYYo4BZyau/M1GoYGh0ihuN+lcoikglutas++EYnMsRlfm/
# DATA ROH4z6Q3Q8ViOhpJYwN0jJhxe+0i0/l/m9ZNxej9gHcXMpcXBWzFRrJrCtFOB6nGtr11fFtW5btMbIcxUwaEKPKs7pGYiGIUL/a4
# DATA bRdfY5zkBOzam+ozh5V4QOfwaN+U7MiZgr2np4t8hLNQGUUMeLE2CqVMj30T925QFF2DULmRlYvFA5iqHmouq4J3sXYluNzMZ4c3
# DATA sdabUFGzf3N1NVK/Q7ZtG6We5gOJ0oZtOQyLdNM2FrDoAqR192CO0jtChq3devfe09ElFFuROFP0LqNEqpw1inyukAJFI0zVC6Z3
# DATA dOAq++hdh1ibRXS5ZiZJwNAeoidm1bI4iw3lG6f5AcMcGxq//WCju35fkfjH63ufLPBlwDYDS2GofHP2MHzEHbMBQVHO7TYGe6G8
# DATA C/Gd4s4alI0FbTJNEoG8C4WiOhkCLcVKl9fPcxf8iA3TkIwuJTtOP9R1oHd4XPAkY724DVEd+46NH0iLYy53ornO0492trf2uhtb
# DATA D7oPth+tb26BslH6RoiRP17f2nhoi+k3Vv0B1nu45jq4HOqhN4kU3AXgGoo4LvB/6GQObYUWvEubHnToKsD+BD5JwV5eay/rmODO
# DATA 2X66++TD7uMnHz7cvK+nQjeEAbUh6EQoU5aFre2PKL7BzMu+a/RCVf8IyR6qfk57z/NGBPLbRL6tCEE12KuRjSM8PqL7hgtqq6O8
# DATA jrQJR0/eYdrSUc1zX2wbx7Vy0lOy0IE/XycUzf27t+74ZDyJOATWkaIsdFgD7W6ZDBiRHbOK/rvulZL9l3pX2twSlV6E0dG6zfnD
# DATA NT0LNVaOSqtUb3VpRYtucHw6yvtOg7EAJak1c7+ox49JVndsqZ1MHIQF6FtXJmExAtRZuQKV+jbJxHmEmrUqaNmFu9S8zQIS+kjj
# DATA /5YufLw0hLmWUB9cO3KwsXlcBDJYa+X121i8UN8EZ3OJlWm/rJMcxMSuRp199GjCXxluJfo+FmvFpVYCVbUm5xQwqnuAcb8cYCwg
# DATA 0x4YD0nBLLzME8RCRbwx18nbhzyb+l3Bk4znYdkJJcHKfEH1kF9bO5FuSmSsNcpOKgMdxLCbarGtN5+NUz/Y9/W9YWS9pWFEMs0o
# DATA D8sWND5hXigRVqzHtkxIEfKwUvd0brite3zl+Iwg+ugrN5n7L+6V3Zw0FIanKEqtO5/erShHt/G/4sbTdoz8ihFwIB39g9I3eKu0
# DATA fd+VEP4on84GR0BTeZO3aw69k4chW7BtDXmobGZX7KuindYZuqSUylpCkll/QedUlbpmy2oeI06hdhoJe6h24X1dZTtoBKMV0cTQ
# DATA 5o56ntrYdPUYpHYcqVvZpCA19CcmRqozr0LdR3Lhu3GDP/XIFs6EdBqXwca19Gg+HB4egxPQJD+BMzWZDp4rAoc/s9Ko2IjHifrL
# DATA iZpc2rfcd34nh9duGaBnDDmTPgnBJE1FDOJifldhuZiS5G/Ws1anEnGAy6H5C4EIZ2fcdim/zghgAcMOPSU9Qfh0zZDcqzNnN6j4
# DATA 5IoywqKKriYulM1e7CZcJgjIZexYOC7uZXUAs/3SvzAvMdZr7SX6H3FppVZtDAc9cE2h3KqHABoBn/oC9SeeZ6ZoQv/IVuLZ6+Iy
# DATA N1XsSt26T1cTu5e0gsWF88WLUSm6fyd5iHhwlM5jXgDUCmQaJT5RJJP5gRpR8mTnYUKY8ZRJlmHdCKNXzfA0L4rmclopCtd/loMA
# DATA OqQMpSMmAbx5ySO/FLOGP1sAmVwKWVhmdudqvQxPo/5E8RZJH+WO0HWh1482p2882lr/dP37oEgF/ZiaOoofiumdcFl0I5mDCqso
# DATA w5IjKtvqPCIE0jV/X9rxmr+s9r0OC3U8b4WljlSkGriUxqa05aL96jn0KarXC+QbtM0uiXgdg7s2LM9UWoJ8HSWw5qOsxLXfp+X2
# DATA g07Ir73akJGAa7oBbWN8D9ux70BeScS1sTg8aDRXJ3wwtWhJLBQT/N6LGcNcKs59xnTAAjKZesALhcJ8wDvEPG6YLDAO5Mhg1M9f
# DATA EOJIFptnPdTTqaIJFo7HczCXacPJTuZhDkkALYk9tBBuhxISMkSC0xczyBSvIozEDn876B+xYgazmtIbcr6ovOD9oaffQd5YYlWZ
# DATA d8qxYniYXk2KNjRKOZiqwUyduc0ZCrHyu8wHRIuj9/hOVzoAz0BPkcgf99xBSVbrb4SOLnNRM9nLCQVvnBDOgBOmi4730QyANZK+
# DATA 9xZZNGiq4RbObzuxPMtFjCzzhgvwniDua2KQmA7zhjqk01yCNvXzSWF+HMwHwz5jXanrBapVwFuvAsj0Rm0/bfQ5SQJPE0WoUJXo
# DATA Go460BuUENrNJeNNUMBty2YrKr0RE+/1z6pAlhivMud4KB3QViO7QDnsDGf93IesZvmL/HA+6x0MEStrM40mNgN3eMIEw51lWmpO
# DATA 1M6DlYH2abLRMtGYkDYcCRRYIozjZYkZgjJLkqmTK2lMDapAmGfEpoVrqgnFdJB1SrXLeDxAWcbzWfv26iqrqCkVpPhw1/y54eZ8
# DATA vIyLrnTSJBddCYGTvPwVuX80dMz/q59GfcAtgM4vNVgp5WVi7/J/QkUO+KH/Wh11zAuH10WmfEqeBMIoEyFxfGZ5YgOiehQ92aF7
# DATA OBy6YU4rCXXm/QZUSzdyDq7MorlluD6+o4hAunUQb9zPIvs1En8nk7aogwmr2rHd9mL1sFkbqZeayLJsaR6+pIFF8mUBfcXxphjq
# DATA 9vpc+mqcd3pCJ1BxQUknU9dkI4nWsI/5pHEcPiP7kEZE8fpO7h7+7qZBFMScxEWT1ovHEsuBJ5m+ZtZcBVeaOcohAb7pokwG9xkT
# DATA +GW9DqiCCDQvD4OxU21inJgPBtXbnI/Q4f1kUMCtrjv+or0IKt6VbaiaugDgZcxdrxMWi7eu+3dC+Y6IbEdSQolTJz3vM5skynZ1
# DATA oYDkRndb4tB2yUFEeiOnC5LWmCupXdhFHfLyVCloFUcM3HJBkyJ81DlpOtihhPtye+SgnS3taByVURxxD9GY8BS6TcjcXjwAoZFl
# DATA zLgv8jOZMemShNym4RHh8GYelwF9Y4gFbTXQUYj/jN6ewLL+g2M5+OZPq9UzBAjWfEAlUrYLaM0FqjWtuoFrbZ8sLBskFuTudHKC
# DATA IbLFzxZlBWsm4Ir68itEg9CuodptF7I2mrAPx2pz5QPjCFSXoS2upxl2gY2BqK4kE5dHSP1M5Wz/aII+uTvpDTSLDIxDyObswzqh
# DATA MlNhB2V2kYHDU0eROGgT4pbk/i5fdpvsmwUySj3sR3Ry4P8o2fcNJkqu8bQTTXIuqmWdiNKD3BFmrAA/11Pe8lagnsg54Nhc5PDi
# DATA cdYUgZDqCzWnsiSk1JElLoKLzvKHXbvukmrBAGlHZtnZrKIRo5aIMkXdK5Sp6kbKs4k8HYaQldzKNCD8NX3fjxOAUGyKin8sFmnh
# DATA D7sWgbqmmgK0lWzB1Fj5i+yOUu6qu/4Hl63q9eow0qhbT6BUcsOuHHGzw1kTpDhY3rRP0WIlqXpPzgxGXDEIegVyMP1/xVfR61jd
# DATA Yoe5Irwes4oNTiuFtI3UkeFdDOCWy+ij3c183OCLKI47K2fNEQ3JTKsMfZ1VsDGwsVLsfArYEB86qGPuZ8Y7oByOnWryR2r0cd7E
# DATA +uWi1VLydIq+Ev0sMaiWzY2pBR07+McVpsr99PUmS9f1xqZr8TmrErfLcNuXVJZG5AsTRNnWLuCt6G2ZMd8haBtvwPpO7GgHMRcV
# DATA 2jhQPY3VyT903lUqbdXXGIuBpW7a4Ess0+v3JjNG2ffCMktTiS2jbSjNa+7oak1yc05PiT9qgj1JXBwjO7F0FdpgPDGlDOqznIPz
# DATA zYP8dTk+oqw72ZtaRtJuuLoOKDZLneRFkQtwsN1CLVaaLYKw0nquwGN6ea61rF7MSEPLq8UQoirQirkCnRFUfW4RFeli0pqIqFhS
# DATA 6RbU1B32zsZzjNx2hJCQTS5JSwJWWSqVRO9SsKQryy0j3yg+VN9v4J+Ki4jbtqOidS/hJpOyYUNLpVJ+TYhxNqidl6L12WPaimb1
# DATA 8BYkltDAw/QzmH8BLGi2lLPWm0HcRJWm1zNF7h7p+9QyLq/kxVlnmMJHvYm8Pi1KmpDpLLvP8+ng6Azj45kUtZZRZfFN1yxbx/M2
# DATA jam6HBVwK9zSPSUjI722nZFMIKtQ+lvufM1wZ43nE+2Kk8jRq1Pnqo6PkZZUZBB2AqpcxqYe1NKbvcngJmRHukm5O1LyMoA2aF/c
# DATA 1IigE8A6o4iB4eCgOc3/RInIsyaaEbv0tua9Q5b9iZrxoXp3rjMB9fNen1NY4dSejNVEjEeDwxro+tduEcbi6TGkbgoKvGc+F+oy
# DATA X3cC1jjucBP+If83bfF6OwNVhmJ1auaKyD2bbcqxlXHlTuM5UnJPEKsWuHGoCY5/dDDun7npenRPUYlXW1u9dSe5keA/arbKE0R5
# DATA ydWgXoGMFXmrU75Sa3B4q0rv25K8awfFw7E6PuvgugUGrTqig1QklCK1kdUwoaIQ9Hto0fvSJI8mt2xC+fn61U9f/prQW77CZNAv
# DATA f4eR978AJWLkTuKtAfMg3qeokGqC/bFKw0UpxQgWTEnt0zxMto5Oa4oxqlIJpM5Oi+TJk80HTV90rFF6F/Rkg0y72P4hB1XdWb2T
# DATA VZGF5TdffNC17V0cZl1Med2dCjUMfOxLc73CBgnhkSyGeT6p3WJGGdf6clIIQkX4rQfMQ/g9Ws/Lq/mTl/+k/v67l1+zCRgyLRBW
# DATA X5jlOwa98GuTulJn6yNz7WuYfa8JOWexaeB/tbhDv3j1VwAg4SfXhNHF7PUhpyuXu4wV+lsTvAbFBMCx0I3AJrZHnwRFX0khQMEb
# DATA oCVPPa05ftYkUxr+6air8QkoVG2wVaRi3cs00nFTfXUVZtocQxVtkCWrAJtVg5i5MNdbQ56ohmYOcbNNctRpgRxUlcK/m+vTZ3PY
# DATA Po/xTU3It+1utz8+7HYz8WUTfC57/EktNT1LwbFjDB417X1t1DI2LZ3XTnotaJcFMRr1azA6GhtY2FiD6pZJcfwAW9d+jJsMOL0S
# DATA 4/rSMhr/1koqTndRXuFLqR/LxU7LldUqCaxhpE5b77JRSdWVw22xcUI9s3WX5ZRZoi70+snulZXhhCxcDGvTEcBdMv0V6EtsPj6Z
# DATA z+bqJnvWVUd8OC8Gz/Pus+l4PqnFP453SpdSw+kd4uZLSQswU2sKsLtKlGunTgaUdMn6wSessokjcLqqbINHC3d/xhspamEiscVT
# DATA 73pMRYdaWYkailY7VH3txu3ABm4M8EJk0zsAfUg9KxSbmDInvibWDRDjbQAP+6lxWfwHShe1zKHRo7GL5V7zSBswOU04QAIhIl2Z
# DATA EY2bzInxOdPj5jhDSNBIjjNuLxGUIaFGKtiL7qTENBuAbzfnucNP6FbvjoF/0yLwD77s8y8b8cgPDMqb/E2Og/hbZk8Kk96BEOfP
# DATA vZ8Bz1ZroYEi+fBsMRcpqJxVUYCmJv+S5EtWIMi/zEFI2tSjw9Fs6IggjjuCxy/pWkeEewwsblzQxQu1hegcSSnYa6mSuOBs16HI
# DATA dvf+zsb6XvJj+rHz4NMd/ffW9kfbDx9uf1qn1Ne2GbrbFc2jPjZgW1UjOk3xagctuAIsjqZ5BC9q8J86P3m4ff973Y3P3GuDK+1E
# DATA AqVpz+ENrT8/UfKaVEwt2oJaxVRP8lEBMQq94nAwaLOnMVhCR7P2rQwECLWwXXQq7XZx93e7sHu73dR6aBeDZ6P5CS44/NkbNnc3
# DATA P97b2HlUT+zvT548lt6F9Jz+qVEF9WTYOzno95Ib3VZCTq+DWU1fLh1BlSQaKVfW5HXC3DG+l5/RVSJyqyLxefdMcdGTjReDmXAV
# DATA 8ACdc6rMoPvc59AO3OfckieGZzqg9OXf26uGuUyae0fgrRN1O13gaorwohLyTEAz/Q7AmBQ1+4N/+9/v8X8nvemPDhQNmpx9c22s
# DATA qv/dvXMH/1X/8/69ffvOO3f1M37+zjt37/5BsvptTMAcnPJVk/9K1/87127Oi+nNg8HoZj56nkzOFIcf3V65fv36Tt7rK9qB2yMt
# DATA EEwQ0XQwZAK1OEUyO1bS9LPjWJiiKt9Utawwv9R3Ov0bzKNAsYD69Wf66bN8hroU/gl4bMPBgf4JHEX/PS5W0GcKLuWqiGbLcOvS
# DATA RaamMUWx9Z/Qpv5bqna8Z05fXa2teTof9KkPTHx1H1DJoDjGuNdXTOpwqAaUGLcA0oQYNYO5+qpBs05GyS8Qfa14DycgVk1MIBpj
# DATA 0Fcv2iLWhjyoUJjgQD4bErIivZR9RTk9lRm6gKcVs/5g1BwUvdnsrBb6ebojSB+RL3MiQghVtdMBBIKQlD8eYWL0HmWwOdHftxJX
# DATA Rucu8dI3+d8aDRv5HY2cuNZgNJnP9EszvVtjbVb2VeygZNPvWNPOQ6OIL3rT5eI1uLvirV1JQBMwfYF4e1I8U9OvjoPa8vVklJ+q
# DATA NhbODzRs6ld//BARb+/BwcHjckQBfajrhCBKO5j1ycD2sNsdjAazbpd7Ror68RdqI6QONpI1PJDqxES0Ql+dGIVmcXispAHt53tO
# DATA FhADVXJhVKw2BBbssE048fYXrNEpeAfhLzV50zP682jaewabIer46s3RE/WsZ+cAZdfxfCbOgJpvU7euOY2Pp93WQDJowrK9NwNd
# DATA u/VOc1X9vzUY7BBiraEM/Gi11tKLZXq8k5+MZ0zrCq3doQgdWtpeghUnu7ufJLP5CEYGhwFKpDKIb3jUxLXEv3BBaQWbUyXrDSaY
# DATA OoRX2v2K9yF6cH7W+Gg8Pe1N+3m/8Xg6BqfZxC6nfKv+gnd2Bi5o7mzqwiUmiBNIXbgdWsrwJQ4oiO72/MljZ4BgUHUGRhR2aFcz
# DATA eKJvABxD4YSjISy1mBfwM55gULUIjr7J7ng3bsh5dHKz2sVw9wKX3U/X56qH08GPGIsClM0f5upiPUWaZj+3l77eDCBefX9xNGKV
# DATA ImbyRzX/QLPLOnyMdBGmhdZE3LXwbdbksll8HPchfng0a+xxgg13ol40Tk9PIfbnpGFapQw3tsVwZh23DcVDckWhYVtNIS65dltg
# DATA JMFJ/Xhjjy3ra9kSnt5qo4Q7bEfsHpgfsODi1oEJbMN/DNluG/LtgA6F9jC8Pot9Tdd0ZAjaPnpnkYFUowMwmItjnrx9SxsnhY2y
# DATA zEQJ2UC4oix5P/G/XWQ59IkXiHC6N4q0jNWldvosL3FUZLYs7Ky6JzE3+EsZDI0fJEkQUUtflcXYPU6yRm9/eTUDjbtz67v15O3V
# DATA W/Cf2/CfOxeEYcsb9r3kVrxpadZTNER/kJWufoANsWhhcDMnR73BMO+3kGMk2gHcDiKTwZuRhahF7ZX1ZI82b8x6WTF5v/dZUZ+M
# DATA ctQl88TcAxMyOM+cqKKHyePt3T3YFegx60e1QufU7e5kQmFy1jAnFCj4pp7UEK/iSG30Web4lRTzIRzi/qypbyyIfulVXYcC8OxH
# DATA qvXmfHYYU4uVVjYoxkBYezOqrMloGrX0B8B631pdba2uekEzVFdz9iOwSsVDD01zXFbXSt+0ox3m88Vf9ApdouaXbto+Z7a/3FXV
# DATA 6R8IG/PoeT5VcmgBPvDFn8x7fZDpxrMeKo/bAMjTG4zIBmVc4+Hm57B4AibAayd5U2hxVAC68F1mqmZ1PhxiuqLaNN1fb/yg1/jR
# DATA auO73Ubn/Hb99t0L9Y0XN18qn5LI2x/nxKyPBjOU3vs281NC8+BtzGmuPsSAuRUdfDMvuie9CQoodCcCAWX9/t7m9zfQAKJuXuru
# DATA BA5k6YPN3fUPH248QDlscKLuk/j44eajzT16mr+YgF0Rnm589nhzh56OR91jypFrqzBZa+3csSuTSadme7dwRkZfjManI60XSHRN
# DATA ZO6CntahHfCQBx2wbRK4cRcLENLhalb3SsBn3dm0d3Q0ONRl5LKuJu+1qQn447urq++sffe7t96+886d1e9+d03fWrAU9iBSaNHo
# DATA NkfouZ1wL9TencMNtjCLCD7yz85QNouMrAu7d9bVxWgQ6WhMz9OsOZ9MlCxsUfh0feaGsrXd3dnYVdRXreWD9c/hn083Nr4H/z7a
# DATA 3tr7BP74fGN9R15WyhaqUK2NpxBngM0ntlvkP9abwqFDGIdO0CPgAtiQNOOb0dt+3jP1GPAF+Cw5yA/HAABiCspjwKl1aMftw0zu
# DATA 6y3Z6cjdah9jh8zutsYOv/Htre4n2w8fQP1nRaLPwD20Rz6n4wp8rc8acnODA7T7/NTSEUugyLvC0Cj8HFdbovf8IJ+OFQPtjYoE
# DATA Qr3xwDJ8jyQVzWTjxXFvXmDwx+EhJYw4Ub8TaiDhA950Lriwmd9v+42aA6dmcy1IzUDzjHvKUhhNPi7iwYG4MKZQRewBNdugc+Yi
# DATA c/MWuSb3iOd76C/Zjp5bmnSo1O6bexasKjmaz+a4VCOwFhYJOmBbvZK8Xse2qrUGQrcr9tCTAjzWKI2nEmiSH6nFvafk5Zm61lMX
# DATA T3pniWp1RLygN0SclaSYgMCvaUfvGbolrzis+NyyrRZ7zest3uI1MLR9HS6wVs6g80CvUspEaGkQP9aWnVuK2DXWbjVur+3dut16
# DATA +7vq/34QwNak3NOHsJofQuizao9JuPNuVxOOlplY8J5BFrYJ9HHUG+4CX0f4MRBXMTc8OPjVkN9nWQCslwqTIPjim5EoUshYuGmM
# DATA c5H2ud/tzdJATNvXb9cJtt2fO/GtyO48QJgi2wI/S2X+yLkgpm0Is6hxqSxpqDV9PoSoZpy18Q/Jd6E47vXHpxD1XIhh2GouQ74n
# DATA oNk5HA9b4iywyIVaVwYBI+2zcLPQ3ympC9NN1nXcPMQS12yvyf8Cfz5RCwd6p5oYitb02QE+1k+wpByqV7wobFEXKUX3TbM+ns8g
# DATA 05d7X9AKby69r2sh/08apSMmQ+2RaOFqjbbpm1VDeulxbLZmO2tuC7qn7mmga0jm5gyAPr6Lso267VMJ+HX71jJ9fqz7avSxjqgq
# DATA xVQOSlN/oqg6zTk5t0s6+SjREOEUBaaCYKniPdsaJ+EWlppdmVFSSP0ORFO5VtvKssIhrqvea+KRNREhV6hTNfKm+nO/sdbx90nl
# DATA tWHtbv3uHbg3qOayZRZGYgeQGlfr+3pJcQxmItgRpDPmRHSh1zRPYLg8KVaB+w4DnucH4fWtbjib8bXE/K18EwPbzKif93k030nu
# DATA m6VJlFCkNssMVZTagzHJn6sxnB7nVP8Jam6QA/cAdw6ctUCC4Qs53h+JEg3yYR+lTOfKZg9OSFZcyoHUVI/W8st6jIGVca6OIYqM
# DATA ek+9ckgSv9HzQlYEvc3A/xakGv0WIfj9+zZOPl5aDZ58lH2vY+65a5JDmXplkcBsZ+tWkzN4NkJ2dF6omaWd4Ko2Cic7fUH+MIgS
# DATA aA5PlIkjIPCF3FDA8WwPox91kGjpbtmANE1+utBorTcZOFdvTSbVc63VraH2CYJlIfIGzcw3D84aeu9gnI5DE0AkMwGEvaMcDGPW
# DATA TCDBi6zpUwZnGCupk63UwrzQUNSyqD3YJR5D4zDxWYDLpI6Wjr0qUM+M8iLYd9Cys9+hzC51nEvLo8dHR0Uu1OSr9WSNvCDcSjWm
# DATA 38K5+oBqbGvNIf1EkLA/ROHOvKHqXcaGMm4cyApfEVDvfoq/3Lzdzgvc3PhFGBwDBa0KB5GmILPMclQVp5+dDzTysbrMoSEaV+ge
# DATA aQP1w16CgKGJuncPxv3Uiy0Fd3NGPN7n3nTCMOtQ5ZQRTKNvJirv94M5GUtyFsWoaQxvLRA6EfpgMol7Qb35CLxca7F+ZPdoLvTd
# DATA BX44KwoyBZZAWABcErfPB0oo/sJnhc6EQDdFNe/HailTp2h3Sj1sWiPL+UW914LuxSvdwCr4DgpK7xyMU6zTwPAOB9Wf/Zsa1LKG
# DATA 5DjnwbX0aeWN26I+XDgUA4tooETGirS6ZAzYJP/S+Wwyn5VlOC+zJ5M3jOkyagNgDQ7AlqzqORiDNw3UxoO0ZduRxhVdGw+fa8Of
# DATA KcsYMYRMXjDEJTr/azC6euIDyAyOxPdyUOgCPTqribeKF0D92TIqVTUudYNPwE5wBhcZZwJ0NGXRPDxWHaoJIiu6xtupDb4SNH56
# DATA 0jXeDlLyFcUcjgT2d+FuQ9jW95/s7nXXH29297a/t7EFxHUHEOMPYV3AIkHm4cSk6NYq4rZT1aP1nR98uL7VfbK7sQPJelGDxzrT
# DATA Xl8JT6oG49IjEgkbMT5e3eP13d1Pt3ceyOr0J9AnMTnGqYB/GpYBEprhGdiXm1jUHAtWT+g/5Z2uZVq7YKs88leQCQAPoUsVEV/A
# DATA q3+BAeVWARZlXAMWJRr0CcDTWPa8nw48SUNeRmAbWvmn3dau5/RFFyu0gg/Vny1WA9PnVN7eqPC8QD1iRKndBjBWV0zQ926xibF/
# DATA yHoxw6hFYauTpbJgYWHfiqyaTWEbFVG9k94ZGGrrUrXrWl8ik8MPrb5Tu2HrO5m6W8C1zLf6UtiQu7ok44kHdd0nIfuHeCGmMil/
# DATA aShFfWnRhUyV2dK8V1ACnEqC8iNLf39wdJQjdB/dCO5ho2M1Z8BLlMTrcWP012dme55yV/BY8NynevLVQ/2njLNqRYd7kQXBqO4w
# DATA 3JhU7TteT8CBo9SNHKvDTWW77B1wX6CAcIi8h1nbkkVO524Pte5R21CYRNO0phelDFqCtVu2TCcipd7DpOEf6glu1EeYI9PfuRda
# DATA qQd2pSMWFFrJuRUyLkA67PXP1EN1g8Vg4/n+db0g1ymn2lzDjUBxrduljDiHSjyhTxd8Boo6xbZnBTdP3c8uUtlFVN6gVyCTDcrA
# DATA o6poGcO/n50XjgvWtYiGPZ7mqgfPjmfGbi45orqvk/DcTHbQ8pHYZXDji/rTs64SevzgjvSBWj313ESIkmGeyGB4dFzMBxP7c6YI
# DATA K4yZnDrT+9K1GI35s2N1SKBrH+BOT9QHwObQvnAGCmu/W/dhgw7LxwvBhaIzLH2AYp61w6DC7qBSlBdcP6BpxF82AxVCpvC6y4sa
# DATA EgOwgVIqMyYTnXvajB0hi+V03aKXVtNa61IbQSaNXupK3a08CapEeKDDailyUA3TMndvxlv7TrJufZPAvqLk3+FYsVvWMSUGpIc8
# DATA 0NGRGABsRocDQJ5HaP7kQAmo/eEZ3QGb0YacWP3Xn+L4NOtrr+Ze/LqKeZUf5fs8XtJmQxz8APb3NIfzNzHnfDa28xEFeoCtbqwg
# DATA aUfzhHBMlMp2+a7rqu2Zqaw85jK3mHXr275iQ4qtmGEj2dH82oFMi+29EiapB8BnvBNllywLR9ij4N4RBsfKUGZx1FQpN9z9ZP3W
# DATA 23d3nzzaRb8WyqbHYRDN4rinXtYmHlrxcf6iP3gGxxPVPAkyjwmlYlW/n45SMgehBIz6eHFzezYcH9TSG0z6s8zloUSR+8zFeJqu
# DATA 8xa63gFWJzmjLGSeUzHt1uaUoYdQwHIdfy0WMrreFHXWZP66l4jpRr1SgU3P1WOwvrPoxXxKSX50TMd9PFRpFJbgSogEYZA1ykPg
# DATA UJv6sAD3IsUF2Yl+U9KKe5VaqiXSHCzbAF5dGnB10UAH6DnHoeftNXVDjzWCUloIFSB9v7Tu0FYmXpd1R4knDQL5i0Wcx3pyhmaC
# DATA 8uj24AN9E2rwTajqax1vHg01h522hlpy9w4Ij95eXRXygw4bt5PdStb+35/8L2+DHyDdN41NMXKnM9mROEJ3YaTsogDWS95FRJQr
# DATA ug//0e721gOEVC+9qhDBudqNwzw1RAbzuJBUifIl6G3IS68pzFyCAGDzShoGtF5VRZvDoVSzWXlQ7tp/D7Grfjaebz/+851bd9a8
# DATA +M+1tbU7t/8t/vP3G/+5fTpKxiMlTM8Q3aufJ8/mvWk/QXvFveSLPJ9glBMcMMVDEOwB/VLOrA/Uc3UgoXg0EhRveJzJToRw8hMC
# DATA jDBxmeoojsb6x2DCeS5fPzL0eJi/sD/ms8HQ/Jr1TKynTfpk4kjzkwmQipWVPXAxTHRmUdATEw4izla6srO9vac19QQAbMo1EFLR
# DATA oKZkKw82Plp/8nCvu/3p1sZOl79Mb44nM/tRuvJka9OrsUCi1Od/yxpoaki0bOX+9tbezvbD7uOdbUCVdGubH53elEklm32/Rlii
# DATA 6Rh6vLu5t3HVWgoS2O8/3NzY2rtyV4YDCgl8tP5ZFyrofvj53sYuOEXaQBnzEp4rERqnsLu38RnOb5ruPxkNZp2VB0Kas0p/3Pqs
# DATA zcI1XUEw3PYon52Op1+AfNBkj6A+ZLmY6nleoVxS7RMlywzQgM3lVvY5pWdnBXhmW10YIRvlysaL/HAX3A7b5kzyeUyqNs5N7JWi
# DATA 3RqeeIVcKrGbwKnaSuZZ2d8kbOfOyqc94HUfnkU6puZCL+nGR5ufwezs25nYgpnAWMfOU8gPPYSEM/qRYqYHsKJPR1IoJuyJPk2i
# DATA KQEnqGineunXHz+GlryG7uPKFqndINylo3T/3H554faF9kOyd/9xvCMcj8vFyGxhO2SNfDfCjHAYVebA55JzRCyTHMoeHIIG1Iyr
# DATA OOxNwIe1SzI3PaxIOUyt439lQjp9S+Ed6ES3GFdTQyObg0nXKYlZ9QYmo9+KG1ICN+vBi2GOgEKrCaYBwBeDoosb5rBXzNzHc0zb
# DATA izco/7YmwSvXEy52yCG/m4+hHjV/o3wmXY1Sx/wKQiG1lZk8nWppwZipKjEB9IT6qgdK70hP1zsZDNEVeDC5i1GMaSsls79FcR1M
# DATA UtnmkToIZJcfQN/OkcZfJOfnKwmmmWfZEn7jJQikRlBTHY/HWu5UIuV4Cj5UjbVVdQ8BK+4Z7rfJ7J76anB4MqFPc3Udaujorx/O
# DATA 1eOJuvFwked3qwtdXOgewW/q0GBwhHf/68PxdW5RPT2nebhICtgXyTmO/sK+70/HE1nfEcUOl4xRv60epapN/R8QFb1wlCYYp7Y2
# DATA nQ9zbYwTBiU4ROnoaEaxLxR+jB8QCF8OD3A99Ol0t7GuqUlLiYF/mFiirNoidSsSH/q7eYeAHrRerjci71VMWp2ouqk6DQrUGxV0
# DATA UYR4kaO0n6MnRLitnhL2dKzjeARph6ag3MEpM7c7PZzGIf73CP+bMqES7WfhFxVlOcPYobosng5G/fFpDUJg+W/jLbiO9KhvRq16
# DATA Sd7Ih8MxOPCjt6Aa1f18qkRDJBggR0I8ecLkMjmcqut0zsnKaV5ee/mxaHQJKSfra+yBq+0DQVXUtG2Nk/Ep+O2RLD0AszSyZdDo
# DATA Kj5BdmfN2QtF/AaASQdQZU1LqJWE0Zuil+ofPy1u2POvfjw9B70MToK6wCp+AXqd5iMlVW4+3NzaKE2+GZuaAifbm/QUdwbjRy6c
# DATA M1Z7iB0Uc5oUkTRPJuoyj0c2ocw1PFFoYwFbusaIIFqCdtRZQQcj0dmymhL4tWzT11wENEiikZAvnqD4ZrCKDhIVhNddlvDuJUfD
# DATA 3rNCs+Z7iuA9FYHwVK9a4BzuHHOfmxCfmB1Okj5eKf69bYwoqKwrCw8xERQMBqSzt2CxUtga6bsYn3mRxo9PdKFko2qWrtYizxH8
# DATA ufb2CfVBExsJy8siCjsjAbSdcbVCh+4q7yopbezkR3MKL0+4vA6N6Nfx9jae9tCHSt/kmidfwO1pAsrxNjZF3lIYlapEonbaxL3Y
# DATA iMETe6h7R32Ltgd1e2h70BqNmUQ389a4PZkO0kw4JUwgry1joYkRVmZ45pzAcUG+8JzD0HznmXJUMc5TakvoXJyI7Uhp2buAMFFD
# DATA lJHuojzRKFejyP7uav3cfnORBqmcdW6GqajakQPlveQtrvktdTtWB+ipSeGOHeXsg7KL3Pf2FS6o9eRG1RCB5yi6IHutPTsGo5kT
# DATA lmqLwK+7b799++2qHaw9Keh6JRwnVc/Brwu1Fc3T44HiBKl65kZBqweliZZpMgKfPv2c9n3wmoM/vCLo9hf5GghxLVP/dOdqDNcQ
# DATA pUpdMXP1a0F5jLr8w2R1vHrrVtX8PBmBu3fy5KNPE7GOul4ZXkIN6RSeQtWdz3oMtqILUTd8/gVPm7vdzd2djY9r+ivdVxyNfFgy
# DATA YP+7cIyvMU4OArMDQRshXD0pjak/CeRr4gwa+mXsEWu3vEynZXXUdPiZa/l2o2nUN4W6++Y1cYhRnk1rH7QUacg+2F9tfLdzvlZ/
# DATA +4IPdJ2HlFVSeZgU7hbmF5iPTviiT/biIkasmfTQUfSiU4kTUY31y9A9L9EE8Ex1BAlmHLjdfKIzgsUUKmnp15AtYomv0GZvlyIO
# DATA LGSrFam9rRixbFscOol7gTnGMkD6TgfDzlWe1G9gBKWjiHspeDuDN+cbWnOZTICVqyaHLtzT68TvrsjHjLoW7gIn4+e5w8Cuyk0Y
# DATA ErdlSUSFEkYLAux/gCG08CgLraPgIEDv4Nct7WyOTHYS46341cSwVOvsQLUsw2JRPcnTRJ+F7OO/H25pBhrnIGY91QWsq9e0ig/8
# DATA t8ZQ/XfI1N4HnnYJVhufpEWsVljRFeND8B0nqvSpr06/T8089bTY/NRRYT/GpWBLRA0YZq9xtN74qNm62Xkr00rsmuWkirfW7a/s
# DATA g8xnrf6qYC8XzlE4OZWs199JmjpgY/trHQ/XCOgTCRb2o2ttpi1wwScKctKbEGYTVXOro6N76+DFhF94p3/50RzkwzG4z8/GqiPj
# DATA 2TG636OWRrr8K5obs1owrbUQh+rebwIBIuTXYRw3avsRxtYRM6MTMEpmB+bO1Eb5p7Mx8sLRWWpYkfpvJlAX0UwkD+5C5ovDYF7E
# DATA o3DTFi/g7h6n5fBMHXz0jTFeM25nHGZnxYVDGl8gnSySrsLqS6ZqofThxnKjSU9e5825QNN7cEpaK5fukTfHYGFTM3dxWaLERgVj
# DATA T4P7eZ2dGOHAqts9SzJZJu7u2colF9JuxqUSOOnt7olbkVlmCWyY90bzSXeCGWcJUVI7TLrqDfXO5HGXObIoiJK0Vb2DYjycq+kl
# DATA YIJmk41PpGCaFRVM+0gzJO4RftWCaZ4dXwikD5NyHKE9bkzBF7rIKW8XSwxFRlqiTkUAEWLJtW1tzaHHvHmeITfn1nj2EXh8RFy6
# DATA A9gOBiRCfv9w63s1aMfw+gUEOpgCFrLULJh+Xkh4DpSxTICknRk8HaCkm9rFlD00vWJhA0yfwYl1um7EDR2rVAtbw+gG2SUKd3Aq
# DATA MXPz/b3PsizerF+FI0M92Nxx5zReCcVhexXVAmnMqQmmSz9AKgUjW5NPWbhy3S+y7NLripxXLk5shfm4wtR6ZxXBVemsUpi71yHn
# DATA wAYHPMIH4ulasAFOxrK99fBzPx2L/b31ISRPcehTxbnxgU2rsrhMD2KKZT688A2eWuQs8J/RuJZVy9+lKy6OQhLd+cvujgh22XI7
# DATA wiN2Ah3ZSN41CgV3cHQ5tByKZks3f1/uRAOP6/WAFwqvFn30aVW35dlR410LeMmb6/B4MOxPedPw/qvkLJYlSw4SimPcBY4Q1c1Y
# DATA HD+9dwo8PlNqH31uFf92kHuAd2ASdOAbwVsJQsyNZABEZ5ypysI4nFndUxOpLgZnzrIWkXU1g9EcFXvWdLMuBpOIX8hZpK/4qn00
# DATA BhlZX8wLZt6RNqe5CevE385i6xK+eKAEGR9ZFrUUDOJUYgUgrJHLGAAM97cmACePg9sttIDWYhsOHArjG47PlENM0f3wJuHt5Dp8
# DATA Ze3u7XfvWHgA+CwQ931aBp2b9AbTAvNaFzF4XYEpzyA9dY3JMsIgunBbMlwPVbHEThQYHGRSpnT1GJ/qa18JZAkgfhwArABiyWBa
# DATA 5m5GYvL7Gh9AzocuDr0LXjNt/NM54hKuh7KwI2TPMrtCjMJ3mFKPeFOgswGJ/jX4e9qF1Ft2v6Jx3jyvapYE/aEahtqJ7KlVJI0G
# DATA fk2ZLxm64ZTSAYApz9l+eKhFJ5pWMg52pcWxyJxJ9jb5ihAvHROESMGOLe5g/1CJBD+DzZo67l9aRYG16CScncygGs16h8ddxqEU
# DATA I0L1LKz5VeZ3h6rj2itnONw73C569mVxE0y6T2hmnX2LarZav3vrIvW7Xb3teNj6G2/R38CCk3LlEONkqdqb5FWQqj+4VdoTKBJB
# DATA dBYUxkg71bVmcZyG0pzR2TkkjmpwqBqLak9GAxOvEgQZ66XiDugAoX5L6sAILL80BrpMVyJKQRJ30JlTUdJv4bMa+N4rVlXISC3d
# DATA CdJJLd9B3aEa8HmsHo/JbYT9gZ/7rVuI57SferECB73i+OmIHYWSRj5/OkK0IIeWwkakakBFh5iqIJ8AZGl+mKRms5oyMC4qAZqB
# DATA LJLJksYSnVgIEoZbTdvUt/92S2P9ORsCkUrQIgERAKw85M9t1eoV0TIqBP/VhUCRUQxesGPvZD46nM0pbPjwuDct2um9P/zxe+/X
# DATA stSrDUwss7yYgB8ktqqqhzq8UtBKjuDT6KLu3FTBP6uGxRg2CYfCdhL/1HM3Om+lnE4mejks+R9+4Czbdxhf8d+hFoMwZuD3/+j8
# DATA XrZ+6PB4CjJXD/JEwYDegzQXqNTQz0zFGT5nMEV+Vvg3zdJt4m0VPuiWxF1up+ljpGQXCTtcMxRLXSCGBZAs9MVVD+DYHJI3pIdD
# DATA ZvPh6vec/Vb92Xi7ubbWXPWe3GrqQMALCaXFMwJCOmkl6MH+ageq110WL9Y6DG+t6EUaJUKnUxCLp4jf6EcloDvdZopcp6aJ8Pzo
# DATA tKsDEhBPxKTFNtNDTy2QD3emBUPg9jIkObpxRiDTw3svkSXVze/WJakETaSO40z0EdqX1bb8Nkx3+XMNXaunFc7foUkX7E/pMv0C
# DATA GZESGGHUaQN+c6C5nl34twEqAWBzNI+KDM1Ki6I3LpbVgI4abFstqJkH7i2PcNTPXyTtYI5pOxwP0I0RirwnF6Xl4gjidGIx3Ho0
# DATA MtJ9wadvgdHWWVOxKU0R3Jz46b5To4/RR+Xb3MW4FcEMXF/znBqzeIVrZsnLpQZYbeLQ1d7iHk/2wAtJ6nNg7HQzcbZrWC7xUYCL
# DATA QR6FunYz2IwBABzwNJZittEPeep2i/qhnmMInclYrQ8irJLe77gwgdYDD7i+y0jRuDcZkHdc65u7JcwUw/hC3Xds5bFbgCE7Tumo
# DATA WScoFV4gfHhWtWAfzyk0wkhdpnGAJUXOLNDoTcVh9F8cABaQ/Akx+Fm0IUDW5RuRuUX4MYQa4ocXxVyd8Bj68xK93l+5K70RwB2p
# DATA q/iAAPVQq6E7lLKR6TH6YOjcJDK3tHYkoauZUzyAdJY3JPKfQaRRzU/Yy+R962TiqHYmGcVfeP4k+mvhwwKrZytcZHIWWUZgnhNn
# DATA DI4OUy6Pg4xWo6YoR5MupKHUTS9Rtx8pCCrdQEG/YAvrlbJoeOThEB1E2RhiSYqwWRKimSTRVuKlALw0xVblEYJ279kOjQkWKF2J
# DATA 1lmLVZpWHn/kHiUSrLvdTR8ZsYLPsjhE2E068ZekO7+3eSvdAnKJTfI25BOkoSgOlWCiNVIrYS/jU+dSJow4vwdGbSYb4FkyGnvb
# DATA y9PDktm60FxHeGLrmMiT8XPAezAqcgKZEQ/A0dPXDsjY5jp4D2kNwYRA29quJlgwG+wB9BUYb5Y5GioXYdr21aiyBrMSHwOTrHaM
# DATA Bm7ofY0XC7lhqAjDJmoH6ibi905n41Q37LpDcszokGIAuibOTDviCquL1pN8hJmrMjYo4A9Szro9DmgOrYsWybwZry1y58yySoEP
# DATA l9hkdWEvenbxEdvajFgLNvDdTZ2/sT8QOJRpqHAMl4lDi73N5Ea5i+1kJMwB44fFnUscvseZSjDR9t7hhE4FwrYHHrWG+ututRM3
# DATA nno5F40Y6Je3eP4I7fLZYO0sWwoMzFs6igSPrZ2msli+cs20YwL4eflL44IhRNaGv7vM4jgEK1wa3xnO1zS7KHq0Qbu2/7W0xI+w
# DATA xGMnXaiQOUov4dWzsLZwS7HbHu+suPdPuGf1gNvBJCyzIf11rQUuc+wTFfOYK3Psu+IW9lwMI3uYZvvm4q1sTFA0Xo0pV/hscdgb
# DATA lbJEzTPrghUuwU9XdPianzZOcJ3gpsANBU06BkpjLYd7Dxslp+PJANkcwHU0Qf+IGFY1/Knh7Zp9mfII/DsU4wlq5bqkq3LcQXea
# DATA D3tnDce7tgHetU2AdE3Jh6rpohpK59mEO2F8vRe5RoEPqfaELffMYigHH9aB/6wNJjYHJ8S3ps0UpQH1Aw2oE5IEBpPAlSum/izz
# DATA 4bK14RVE9wN8zVjrdQddPybwJ2qiqIRIENqkCNxs0bTgKqjRsg36iJflfDC5aEIg6kqYZtkh6Vi8ntxZ/e5dOWQjuB2lBoLl6cjA
# DATA rjweFwy9UoCyRTWUNI6qoVfcfklCG8JO+BOmqNpdD35COzcCiZ9WhA7XPmhh9PCPGYchC+AdbMiVWvWLJGQAqnobenznzm2OOU7Y
# DATA 8JBcnx42DnuqCjVcr7aGKn7dodxg2Fa0+XlvOujhatQWxj2rbcJd5Xm5SNz+VPGso/RwxlQHk/KwnwSl66wciVqpsPuY07Rr9xKc
# DATA In2d5u2uX/o3cYd8QDRbyjANQJuy87U6Glh16my/STthkc1xhxSmE5S+K4+T08N221sOJ8mRbNY9hP4kOEapQdTTDs+X5M7YEaei
# DATA MPK5aALOgWKK+1QJHqFQcq3oaYTBgvPYSW8KfBQ8+ol+ILdHvmD2WAt2lq+lKo7VJB8SisNBbiB200tcL46UuABNEm+sMrhSf9Q2
# DATA 1MG8o0FAvoDB+b42VI54IUJXCTcunFXuCbzPRK5L+KzkOumKKICBlfjCSZlB+zgfThyDv+MyZO0/uvdcvkzZUaP3rqUxikz3dPQN
# DATA QNMBMYDCwS67Xg3upjqD1g0aXLSCS8C/ObVlsYPDS1UyzUveg6mzS6xxtE3hDeZIo6VC3srKv/cQ/aSQOhwfGhwHRtY7OhzNhuQA
# DATA oV522WVXtw/P0tC1zRQ12V9C511Thj147+9srO9ph92dB5/uLHLmBSvKXW1FcYNGPOdb2/7v2/PWdYO+rAsuTBlgNuuZk/6auE7N
# DATA I1xB6Z9Mz2G+uhuf2eJn4GgXh6gA1AuwUzrTFtfxdSl8RYeqFK6nlX4atWRfIc61HOyHo7H0wRFh6EULWxpAQJwhMt4Vpa6loliP
# DATA KyOcb8CHUu5SVw0TPkRTpig+BavVYua3NmWhs3e69upVvNW0r3SVm9qVzXorFeYPqWcTyldjXVwJXvnX18u4El5CI89W1a2xdMwM
# DATA tfChmHHPhrZ8MVDENvRGdSCSuvXqyzvc+v01zsJJKztPvq/bvYQ1OfvB0Mah1cEMAXYq9a2TRX0d8OO6TcCxvP3Y36x938lCQuz7
# DATA nh/VuhHrPh/jT4s2T/UGqtgjVRNZuRdecxLLJ7J8MiO9KGP9/q4smW83/LSw4U0hpV4ai+1q5Jl7guqlsijYUS0llN3D2RAp86DQ
# DATA 4HQNJdChcnEx/q4QzgQgYppe5aBKvRc4jzdBt/lFflbUJIeMcYzSINzIMHuq+VFD3asgkY3buA0oAx+2Rbq6utehaP4Zm59ieoJq
# DATA tJVIWhkGmS/J6SGzJTURPVrf6Gv4q7mxtb2xtVdPzK+9jUeP9z43DzY+29zdq0rUUk4q6QB4hllaQEXuKaLc+NYQdJ2BoteJilwK
# DATA yqCMgAOoo7AlC68b1BDS0RMDsCefHwRAVgLNtgK84/cAcaWaBIk/QNXAe4gDQFRpi6DiAbgGitXeKyldL8AcIhmZVtVPXIm1UrJN
# DATA m0/TS7VpPLafD8bzohsJIIletyTOBKp346XM5KBqkSNrnO2B0BWy8TKTlTB+8ZeOZdl5tSKQlSyoW8AG3dftBI3Tsd54Vmp3yrSD
# DATA V+xD6+kFGXREeAKehOU+SrRfFn3jjBpUcYE06zmi0Zluu0jFzhBeE+kUyDjaYAJdQD2JBm4BHe4EdhKsxkWBKMdYXOI0CKSUMQby
# DATA nVPEOtbqI5LJ6EYLNhb2T3uuUrYVawQN8Id8HAdnf/paEb+2OOySU4WPlxCZe9wY3S46SXTdExvIkOds7m0ZM6T1G2klEmjMPZot
# DATA t1fqtd29LbFtL+KAZyhgOcfQnRo2RTvnrxPRB/uHsS1PDKHLhefM81nIok17hTrBmQ2LlKyMcwSQvvbnJxO2bGb+epLa1ShYryIP
# DATA hSXJHeZ1xELCyZZBCxGQi0CM8na4EKEC/YurmjCWDkTgbWL0ZQyKjQ9YZXLBpSXOamu6gCiRXfRvJXLS9IZhFGS5YUsBtn0ThBr+
# DATA PtLN8gFWXggWLXiEri+740o+lThyTg4zTFd2pURm+N5LikVxDk4mLxRNadC473j8SuJFGBetk0qZWvUbRPtQtwUu5w12RKfvgGum
# DATA dRHuYH6gohBjzgYz0YjBuOtUdLvBjVYWQULZmJDzXpjgbHXhxw1NVuOJwmxVKHxX1aZu635HIKVZvPBghGaO4IOqBgKVXdm0ObGe
# DATA OskZlY1lOsOcZDq4pm0WNFTUoHRE+aZRRCqLlnSQ30CAb5Wn5Up3WGTz0klE+iV3okzfSjchGTuNXwqBzxWZAtAljvaxYl84JL8v
# DATA 3jGQQCROuLHXE5OumyJ4l2gMA82cA8nn1I3hCdcQC5FfqNsHJ3qAvqtUlS5Soi1WpL0RZVpElaW3d9O5MJTcE8J4jew1vQLduWMI
# DATA O4zeOyqNZUBJC1tCNrZqKrR2gPiW0e3wz5harnrHepTXwiBVXkvjoNS+6Q8STBwNXkCAkupxgxZVIBc9Hw/6BZqnbqLJeqo4f6HI
# DATA 7XRc2JQK06JZqkz4Fi74utlLqx+u3DeYD2HwdGymyxo9HSOnB0MEFZUB20tzIKPIxQ2BkZ1EwkPcp3afcEBAPjWIILXYBmYGqPVT
# DATA R7q4tR1BcLq9LZpDh0o1y4SC82DAd4Nz5CrTzGcWE9qFZ15wgOJE8lJaIZ+Emkzrgp5VomMY5YbP8ISGA4OlHErFitVKQtdahvZq
# DATA 99gr56OTlVUbfMUsQUEJh14OP+0pCVyv7Xo8KK0CBDJa3nrWvt6dNrrlUGr2NppImRDsfHeHo7Iuss2DGV2WBby5zV6Zyp6OuL9a
# DATA b2Swi+Eny+a6NF4o2pFyzWi2hIWihPzQTe1N0x1Pe0FCvhfgULFNUT4tu/h5e0dmqQqYiqliiQzInPT4X1/+V/Rmg235DeX+XZj/
# DATA d2311t3Vt738v6u33rnzb/l/v43/+Ul59e9idrn8vIegcCii2Xohabr63vycnQwvmbe3njyeT/PHgLdTksY3P1TSRBFN3XtmHkPS
# DATA dEUK7q/vrT/c/rj7eH3vEy1pWJW9NV2n5mx0leTRG46fka8luNTpOnSy2VucaVYmnH20vrX50cbuns1ICw69+ApMzQ/X6eldeoSx
# DATA jzpH7d07YT5bSMkiakfz9ObWx+Yb9d59oT+8eyfSOVPqwcZjnIZ3V3b3VI+6W+uP0OG1aVIgEcFf+aPtJztb6w8jBRoifyAXRqk/
# DATA UhW5b+5s3N/YfLxnCtiaDnqHX8wnXMn2wwfd3b0nH4KZMH3vWn+Mmww30PvvwX+TYW/0rH09H11//z0A/EfMoCKfta8jJKd6isFw
# DATA 73Osx3s36ed7E/0EbgfWE/i9m5P337uJ1UMkx+aDja29zY82N3YoTOhwfDIZAEdDKDWNo4YwanfeuXj6A7U1Ptn4LFL2CDH4796h
# DATA Mnvb39vYKi11+xaV2vhsb2Nrd3N7axctRU3oFUb2HBYF/vtD+qd4/gz/nb2Y8WOUC9PmCy5/mh+oozo4Usw+vVC7/3DYU1fkXTXZ
# DATA dKO0l0ujKy50KFk3hG30IRsXwjVWQzWy9s70Jn3w5PHDzfuwEf9od3ur+72Nzx27SByY0QVl5L7DTBACbCtqHRQKFcJrPDibBe4y
# DATA DIwZhXv1wtyWwH/sCgBIFhprEmmO5XkY+YNcPN3JD+cYFkLrFPF4CeZxc+v76w83H+AsqqsdUlb8Rk8PkjgPvdTDzLDZgjMn1wpA
# DATA XTDGqfq19i7qM9KnTzE8DF9UdOzJ1u76Rxvd9d3djT0kwWnmYKlLQi/T48GtIg6pDndWwri9ptFVNcCHAVkHlI+3fWAyCG+PASWu
# DATA N36gsRLNn90mHvTvvo14ib3pLAqjBi9gEs4pNKfZTC8oInA6E8B2zTT6sdeN2gctxWp/PJmOftybv/jxaD78saIX+2uqWz8eTmb4
# DATA R6YKPW02b2QfcK8w2+dmeCU44l640POZCVcs5kdHgxdq+57mkKCGL/SWCGVXWNEIRm23P0ZJ+9L7zllW3nvvJ7fevr3EEXiw/Wh9
# DATA cyuWCMwQM6yxOYW82BNcH7VadNgH/VFP/dRnv1ccDgbqN09UGWTkZU6o7p48oxKTkXNf03A1UE0FvqfaEpI13V270G9wlyhWJ40S
# DATA 5SF2MNlQ1pJunWKlmWZZdtmJj9Jo0GUGONiOU9obSLCgNznc+0xNTbXTjsfTJfY1gVLYbf3/94QLMB3PlLA0U2QTXoAtdUbiLzwb
# DATA HKipLFARAfroF3dWVxewbJyg3c8fPdzc+p7rSRvPh1Cdu2BBY3JR1rfuK/F6e8dttDYuyOEUrvmI0UmmifImo26ElZkeqjI4LDNb
# DATA n+5somdXyRDsvLXFvAk/2wK9cV5/NrEzW9t7XfXhxn3Vj88v3RH0QLh6Komle6jqe/JwfQevO6XZILpkmCGKgqEX2HYsaYukPVYz
# DATA Gxxuc7Q5WvWGPOKdLMh0bc9yXNvZPel9kdscHDZlCEL0vf220237Z/mxQopmWw3IGjaKYxVN2QHH5tDtIY0bOlE6pWgm6tKk2HQD
# DATA 9NvzLpyW+gvhxArDmjvs0DFIHXO72njiOWs0dVW96R7129RioKC2A4k4n5dl/uBGIuk/zPEJrWkV/ajUWYPVjXJBy+A6d1IqPboq
# DATA o+vsrpAngDeAn0ul/OAI9yPKhN72ZkczmjG4KdppIfYSvP5wc2tdkSB4GTM/dkUOFmwuE9lQlOyW904iiN8mKJNKLJkTRYNuC+Jl
# DATA H7kRl/b5omwnPl1D/c7DzUebe2F+E+5tWYaT3tEsny4cXSwPCrrR2z4PRuO6NwT5+wSCa7ojAgWvYavmK/OLPjI/zTcVwhWO//4n
# DATA 61sfbzwIU6uURA07JKblbWKTrt2xwGth4JoRBlpuSKprEBY2yfiGrj7uK9X0g4iz3rzhfSR2S4NsnyjG7q+1POBbnS3FtgEXQKzc
# DATA 0J1YJHIlVYhSQWwpJrpWRjxrRcsVJamypB6XEaZoiW3nLh2AHNAcZjLkJPEG2V9FvinRbrY4dqqEPl/OWLlwe4Q2RnmE3fkWbyLs
# DATA lM5ZwDejXJzXBLRsWidfi6n3Jr0zKAPciiDehMrfiTwOdPnVCbuWudcTZeM6H23u7m5ufRze7p3uMtBaW/fbVzVaxJenU8q44KLv
# DATA TPOjAUB2p7pZ0PrB74DFYUMSZoO+NXoWLuAmYaC0q/gCIXb4KfC/BVxOawKcOXmg/pVZEVTxaW+IyaGhDURh526Z3A2M3wQYLoTY
# DATA 3itm5Hpa4+/5XKb5894wzSqQgG01TYCxrGNV98f4mrCBMdjNK9Z0kzopbvsGhg78jcfCo+hC9/22vQy5k2kNPiTUYfrsDfRl2gNv
# DATA GajY6L6kojuurt49G816L6JaasWH1TReXmEd6WNEM4aKsd5pxggXzhFe9mxKwYuFLjIaQMUlqknS7GOOJjwV+YyFq2tgpSkOj/OT
# DATA nvZOL0j5i7sJCu3r9x0/fNJ96x2spWZKi1Dj04LNFfvch07JSKCowMN2lPvwDnX7jq3yil2KGIxU/Xi3Vs24MEBhH73JVk94rgd9
# DATA jJcDgx5FEZgABsR3hNBnnP+Aa4Vt7ENlHVfhbI1/Usmqy2Ix88tqSGPtaXWt1yYYsbx8Tfy0SWpoAzSun8NmP+m9GJzMT8pSrMh8
# DATA Kl4qFZ5wrsmY7XSFoMesmelcWwU3pJo3q7fvrmadLLsCsZER44weibNHy1SF286QAmYTwOvbep9SgLveqNaCfpke4gdORPuwjxiB
# DATA sN3CPC1OfBQhJEUjpMi+5gJF6hGqh81DJX9BUxALOdKN8vjE8Lkxu1HSpy9WV1HBrfvBu4R/+sQ7W4ABdPkJ0miQ5+ek37+4cLqj
# DATA BXscpbB5oQE7W1amp6q7ivDc3/hk++GDjZ0uwLlufLbn9YRmDiJWat68ukrhFJN6UC+0eYu2IkzqndU78VdR6nGe9g7G85mxyeOv
# DATA m6KBi+YAUzfl6BLB23QpTefOxv/wRF0uHyhJ9eONXSs+Oog/Be9ODwgC/OgAsBvNoSgvmxBaJ82QfaLvIyPP7IrbVis5yZpg64Sb
# DATA dDNdajQgbqt1e/hwE4yIoSHfUNAOEYRSQ5En6+sMqOeKhLUMVdNEjTwIK/hDdiG5kHebIEFPneeOVYehByMxI7RfBr4QMGEtfQSs
# DATA tC6OSB3dVjSKJlVTT/5kPp6xY3BmSENwaGy0fS7QHCvoEoMtSxKrqVRmEkbBXjHW1MVkw/XAZ4Ogniviz/OTqgqrv7+CHLezsQV0
# DATA QYpxsb1Dy4d+XGbe1VyoJZpp/TU9BvmP7dO8zFKm8raJAcbgmjThcGWaiPnqe1vbn24RZdWSldt5sd+KfV19x2w9Yzo9Gx1KRZjQ
# DATA dbUjuq7ldBTfmvo70FygIgmGFFM4RPXbVUobGSxMInugtLmENvvTHTlYJ4Jm47P7D79xNTerfiDypkTZzcpfGjZeSPxXR8N5cewC
# DATA VVVtF9cC4emWfVWUWbtAB83LQbSg77h98G6viQgG9vvIR4XiRl10tWhzggugaF0ANeJ8i0WudlRPLXnRrqV1IPCtNNPZrrLgBsv9
# DATA UB+cDA55amVnSnYBnL7xtDc9S8j6KZ1DhfsjTnsDgH/Bw7QJ/7mjGMlx/oINLbQupra6PyMRVXCFFm/5o7xA5chrp9mV6F+YdDse
# DATA mB/7msmEoBjF9LDr0AF1KItZt4Q0WMrWlK8CGsDEl9osMbYy7IApZ3YCv4gaEpwJf3OmTQPTWGnSFB3j2YurQNVJg3ukyeXMoao0
# DATA CopOC/LJw+PyfPLGDjLND9UdUiD8z8Yz1M9RbCnAwXICQW5I3QpFckB+33JvVFOIe58gyeUCzcl4Usu8Da/LurFSDkty7DVLkDFn
# DATA Ban+0gNTyv/ou2+UA0Li+kHOTKdAY/1U8DbMty5++ZmEeGTh0LneVtQnEF6iwFxaSircaGNgftGICzoosnCJ309CD/NWqcdZXLjb
# DATA 29kITaP+mQIkfxx2cpNGggsUHwLZq6gUWqzUl8PxqY4ILmIoHDIdwWzwPNdsQP/uzsY1RjOFGDK192pZ2QRWux/hYr6OV1aZBSgO
# DATA s2IHhitqUqakNqK4bkadlX+vj7L+niUu3AVgro5/WQ7ysoT9qsS4KOCOvQCIBtGvVqXL4xU3oaWOb7WdrpSW7g+e5QVQao6KaRbH
# DATA vVtv362V1/9NOFZEAXZew9ki9r9LOGCUrO0bdMq45i4P+kDoB4PRGI+g4xMhv1A/s9ZCj9llXBzKz6FNy+v2vPIzYrjm48V9PGCE
# DATA AOlccqLuuwDUeLdua8oWOwjz+mCNraXyfb/OBNmj05xPwIethg0v/sjObIN0xkt8RwovM0Fr3/DiL+fKU9LRb92T502OPmA/iB9o
# DATA OU84HN4D6mpFf9Vk/HNUTVAqNl3C6YElZI9km0ucVrexeJRlsn9GX4MgN67CxnixS0BTx7c9hlfiieuO6VL67oUxiJmraELsVdUr
# DATA 7hvpDbi7sXem37UrWkW/GIxIK8taLVTMolrL2uzgtbrbhLa7q9lR7WNsvMPJ2R34CARF8JuLDHHfdnwZa6H/SRD0Y7SNWJAnooOz
# DATA 5j6KGIaoACt37dwHQzC2MueDiM2stA1cDW+8n2x8Fg4Uyy0VGEIRA3tW9Wm12CwfDUaJ0+HQyBYzsEXs9VhdZeexxKWMmrLnSzgt
# DATA AsPJwY13MhyfAaRaTANp36q7jImedSRgzG80xWDYyAZuPF/T6cdcRZLUhVIVgY/TBpIfL7IkjFbxXINzSO+I9eGWpb8va12EoaZB
# DATA wMvjfIpQkexLUgLxHWc7Hz7Z/Tz0GXFu9VK2lUBIVUJ1REcXmyGpjRjNInlTORb9pHh+OJ0Fb+kxhkkrmcV1/aZXD9XO+PAhJKNZ
# DATA W0ZDFyBrOVeLZVK4qHkRv7c+DBarGof9Mot09TwxXdUXBE6vDfMjiIIcPDueuYy2OCuaQIkVrTlxEk0pBjt/kWbxDPeEqzU4YC0w
# DATA wRw07z94+JCzbMyLvItwBwLf52g+YhwSs6W4CkK3VBukN7ultpWFgFSdNF+VJdK0HdJFm73pM+wRaOO4b4ddBKw0v8D5ozsRDxa8
# DATA nqv3HbcVQIqByPu2U0moH4W5x/sh/NHVul79ltYEXuNf3YgSVbdYcypAwZhV+vCC8m/WnWrcUvhGF7uFKepWSxOoM0B6X4xPrRot
# DATA qjX0YQEI7TX5AnY/3zXJApCmmV/bj7e293afPH58UbGGdDD48NQO0d0VNH+Kj5on1oSCyR/IQRIULMVMHQ6YKUd7rd/bnaiZiynv
# DATA qYXFm5hmOO6bsQHqlfW9ze0t0rXsirzYSx+yyBlZeLhKT8/CExQdzfre9qPN+11tTFb8tvtka/3765sPwZ1c+gR9K8dt2SMXHDta
# DATA dlLM4J/B0ZMbBoqJ390Sw5E5il6V8pixUzCfs7BSt7Tca/zJmo/makNaq45juKoLj5GBmipl0GjLQqEydsxWQhZ7tf1E5i2eOWkU
# DATA 8E4j25Ouabfopr9OXW0u9z4xJIOwVBC+T4iXruHTuLAQoRCgC1EERTI12Mp0L28mKbVWpPC3EUrhOufQG91eW1SCvpT0HMR+v/KC
# DATA DQu6tPUe4fdLhnB/uH7/e08eI05rVUg65U4KhPW4CmAMmJFgqVPkDjzP0PlKfBtYoqOqgWnvVF+zS+4Izu3A4vR4biNVN/8w44LI
# DATA VG1TrJg0DNb56TBXkpazgXrTw2OwC7TK9A9cQPVVIv1UaCTegE7BdtCoEOqMWPdt6xIYxShQKfCl3nYUawh3XBlOSTVEhnut5UPs
# DATA OF3ty4t6qI7QE4JT1gkyHdei2gEuvVg9wAWzbHkNAZ3YVEoydmfZU+BckimMwd+GsnDJ4YiWziIJSsyG9WgBRA3I043krncakk8U
# DATA W6yShydmkdTF5MtVqoZNCP7gqfBsbENMc0HhlVNwq8mdwy64SD2Zjb/IlQg5HvbrySg/ZcTTOrMoidyh1yFG2lZsfoWSrlNgt2ja
# DATA EfMEi7AAyv38Ocyp+MZ9udStlOYY9WGf7+5tPBIyoN4eThNqs9QEehm4AOEUCbcGL5qeq8Fo/9VVN7KnbCWFGie+pU3ASrSkS4ON
# DATA 1toQ0Vaypuloq5Ke1QPhSxKzVoSSaUrcwi0Tfk57v5W8zlG6yHzfIc2f9D4jZxmHh6anp6cUwgabUJGt+E6FAurF5eKYmSF684v7
# DATA Qv3NR4jlJU7aA2KD3O2QJWPY52lT8lR+qv6GA+dMIZTZfQMz6NWqF4XPdkqHGx7gHxcyBsvsJuTN2o3XQz68kdxaNIPmC2lt1/56
# DATA zspJGEJy7owCO5FMdDQYDYrjMnrm6EH5BiE8ZvMD2Py+9IU7R+ZyehYUcZwDsUSMMohMYMtQlKDpqPbRpajIt2n382gyJ1cDvdId
# DATA QTWJqiESUsypJ6lcXU+Nr39crgNtyDF4Kt7gDFU0blR7XEWdZj2LRD7TjchlNDJ6kRe5bvdfkB6zKKLZdBZtJarmh+qEjNBXrnTP
# DATA SpUkFw/Nf/rFlS2AXEG95Di+vthN5MylY0y1mGDVBX0ykrglJ29OJl/CbIed9YRUxOEMrVhUNIvL7mKwHQ2XL3dBTHIPL9ExaXpJ
# DATA gT6O7OdL+LAKnXpiftAiRET+6GzB4i0h0GOx0ksELfLStwgublqNxl15gHeWSkr01FSPW9d5mRvH3s761u76/T0braTh0GMGcXup
# DATA Qam09PbkXh24IlJ9LsM33I25chlhNPKpYDtWRLScZSHXy19MlCiLEZJiHwTZ051FZ/B3unjCudGVvOa6dJdRjyy6iBzOp6jDar+W
# DATA DMV2oueaO0GbDt+r82+7/Jk2TEKSKihv/Ekwk0N8OoNrqO6+uU/a824z8gxxs9h5xzc4M23dgYVqf5pXV9SlJJ+C6KxUCSJVuiS5
# DATA Oxwx4BIqAq6rb+beSDZGwVpKnIQeeDp4hsFg7tFyP11xjeLhuKiWrHrTX/K2b8/Ys9yR4/TywqxTDi6eiKgdxNyIeKTyNhTv4xX6
# DATA acVGt5V64h8AX5SOHxO4b3ij5A+8XV0+drstI9dr7KptNCLjonwbEUZFT33UvVJxNDDVU/umTnfjXqKTggLVw/NQQYvq0SODY8Z5
# DATA l9ttwcSLJarQ8FxmKJEBSBKIHVyOq7Bt5v729zd2PoeQ8o8ebt7fS7MqumWGu/h4hcMKVzJcHLJ1lpAsc9pNnzD9En+8kFpWDvjb
# DATA 5I1c4JphOG6q5nIuthT6bIQ3Lc4iqKPArCxReURZG2FLs/ozKxV+pLEO59dvSfeAr2vSQugvBV/6zvkOwkojzT5je9fqd5L0WT7K
# DATA p7gl1Yf6nHh6H+Op2DICm/FdXCCMXOhbsrokzwa9IUVb69PquOHww/I4NOOSEY/6ukycs9E5XCbUWXfwDcV6OWoaHWNx+fAuMn8Y
# DATA BsGQAeByFQvcOhpMMchkBOmZuITvL6Ht/Fi0PMGxtyj+lxZdUQJswLUxbLra+zpwkPFCt6i5ZUO3YuEjrwmDHQIYv082QSey5Bq5
# DATA 2+rcJdmSAw20ec6Cg/Qk5jcIjGL9liGLFVXFQsKW65FjaC7rmDN2VOrpX4EyzvS2HgLtZa87gli48DJxAFU+hgDKlk+fx3x5XTg/
# DATA rTPwmaprW1wpmQxWUmZhhSJEl5kBvJkXYLcxnQMdG8moYEDg+HkR2EeMI2INeXPswGc4/MxwLskyOFkr43OIG5SP1dFOp4pojk8w
# DATA PgRjzjU4gLioSRNkJaoHRI+DwpGrMrQJku1FXOF1J6xazDwiLwDqmrlxRwMCDOrI0voogAPa2DUgdXbNHIcdx+Bmz4ZV5URczPky
# DATA Zksvq7q24d+B9lrNSkxx7YSg03TbOBeuDX77koEpVCVVSMIUPZ9YSl7l2+WeUYFtiPAWocdClHNuIivCXu23SrJImfu/DoB6nrP6
# DATA ZxljlemU/s6/rIhJjlLvJUgGIWwEFMPcvaLhXJJcmN65ATMuTRCFxPOOJBOiCD/rXPixHnJDXXkDLbeJLqV2jPCB2DUjMoq4CrVc
# DATA bF6+86Sti+xfkrJoiuAtKIfPnQbKQt/2O65LW325r0ykX4XwUPc/N2+c8L/SDlRuldg9H54xipMzGVeZ6grQKELuHg8OyY140Fcf
# DATA Do4G+RRNOeIno0np7tcWbxKL3QmSKTwR1bXbIR/PrCKzyIdar19bkt979Ib4P6dibNIQazxSgjczLLMtWCZ+pd84N3fdoyi01qXh
# DATA tST4pIOxpdsRGFs2tv+LHCQIH9cnsP9HOGylF4Avw/puQqwkClOCuJ9dFpVy1puqOw8GgEO/byYBXgazMipoIPVLOyDhjfAT0xPf
# DATA 89VCcN254w6AITwsbt05j/6GRAFiwEJFeCnT+LO8OX02HB/U0htpll3UAfmvPeydHPR7WKzlZ4Cr61wuNISYrtbHUBnlrBgL3Xkq
# DATA 3KWcCNeW2cY21rWlZdt4YDTHPLY0rKBHBsuAPh113OKNcVHWOjtsSd8Mh5Q6bj9mhkp8f5ZR3kV9fxxDhdHjXIv4iCwbfC614Zd1
# DATA dOw6FkzxKMgCKeUrpov9VMiRUe6DJDDlm1BUHIt43pWJZ2Wbz5G+ImOycpeeKSl2aSxFTBkeXtaoYN2oFru2tdL7WRSaPfy63A8h
# DATA Unzpm9XHG1sbO+vCoPyNXq6uev+wdn7RIyqVeZEVXFTEjchGNcT0kh4UujIM07lUfEW67NUHfI9Kb5qZc6msKhf3kKqC9DGeBN3H
# DATA G1sPXHRda+8okZIvo9oJTRuRDYvjW9Jrgmtaapx2f0dIIRusSRAqt8nHXBVpXjzPEWe8prA2GQLf1s/An5Za1AN7LWs406N+11uX
# DATA qC8/X5yp8cV+OjZiSTbhL5L7Wq6WHrN/ffB67LS3UN608VrLsjDeNNYSWff6YLz3nUNfzdfo+9dUG7gqA28anauHN2kljstYp8Pl
# DATA 7JClUgGhpwPWhhpCJcI+d/OPKnlxiq5Sz/Dv5vr02Rwm+zG+qQlY6Xa6SQw8OZiP+oqNJ4r89YYJEFnNLgokjOP5LMF5A80XZGCA
# DATA PhdNkwgZagZE826PG6uljYZEZgPNZfuxUSSUfUHSZmUZgcSiJqGnZsaoWSu/o9lrTMntc7n+sAQE7OWQJoyEiZnaONWtwRxd4TPe
# DATA Nkt3UJPnhthEmg8jBBt/h//AlwVumCyaXhxeN6HjwfmnAxwqBdDZAj/jjgduO/jSyb5pHQLUmxh78ctoMVT/ZiV5pWWOh03xtHZe
# DATA 1Vj+ZK46UyRidyJRjE5l3ex9sxWgF94+DebJETndCag7s1UvnQR+E1Wmhnb+xfNs52y5+fInh7/v2SnsJ/ORupvBTMKWgarnhaKq
# DATA JXPi2Eyic6KNJ/jDGi/kFqialcl0oI6EgGamppfBZs4C1rG6yNAVQQ4JOnCeYglmKvg3XPrD/ii5GO65bUAiKGbqOj8NOrSmSL45
# DATA ria9DSjjbEoXkSDAnNTOStzO6lQBaQPg4or4RN0uqrq6XViNbpf9FKBrSr6d1ZDnqAn7g9/f/4A74T7SWsrm5OxNt7Gq/nf3zh38
# DATA V/3P+ffW2trtO7ff0c/o+draO++8/QfJ6rcxAXNAqVDN/8G/zv/5GePOr5Oa63prrX4dRZbrrf3z64P+9dZ1FBBnis6oI3e9fh1z
# DATA a6jHL//21U9e/cXLX776s5e/ePmrV3/26qevfvLyy+TlL5OXv1N//fbVn6pn6snLr+Gvl1+9/K36WAhOUMX/qV7/88t/UIV/UvJV
# DATA PVH//oVq4Tev/loVeflreKUaVUVVlb+C1tT//Uo9/fWrn6lu/FT9+zfqQ6pRFf/tq79SL3/+8pdN1Tyqwq63zq/rzC+qE+9d648R
# DATA cAJTdbz/9OnoPfgjGSpJrf306fV8pP7z/nvHea///nsn+ayHeZWKfAYvUQuH7/ENHH54/HyQnwIAk/pTa+Lg8emgPztu95V0epg3
# DATA 8Edd2xwahRIa8/aaret4Nps0gE88h0/vUy2NXci2NpidNR6Ph4PDM68BFuYaxfQweZoW+fDoaXovoSn3H87Ohrn3bHDyzHmCTnmt
# DATA e8n44Idq+fnVSDE/KHzQK/KG6ot4BPAvDRLX7NNwdsQm8Pq/njwfFHOUnmf5wXj8RYJJdpS0/OwY7jbHiiEdj4f9Alnq7FhJ2D3F
# DATA XpPiBARwupRAnuwE9OrquWJvJ0neK8AQMhsDc20mu7N5/wy//f/Ye9slR47rWvRVyiFL7NYAGKDw3T0zPMMvicckRXMoMRwifxSA
# DATA QqM0AAqsAroHGk8EJdnWPSHH1QnfiKu4jrjHcX7c/5QsHvNQEhVhv0D3K/hJ7l57Z2ZlFT4a3dPdM8NJiWQDhaqs/NiZe+XOzLXi
# DATA ZBBNQfCkOGsJGAKaT0A9yblmU7/3PmLmgElD7FPx/tb760UUzr3jeEwQ8s5tuekO7wxKwjGKEfWlZJTdIb7fDlKyl/Q2rlfS4yP8
# DATA xtgU904o+dt08dajyZjfaqfErZSOwnC+Lj00QaWfphd8jFcU9WPSFCDrX7nlJ7gDE4QwuXfnttxIH7gnoJtApJBNhINJeNweKjh1
# DATA 6ixjSpLz9DCa2bn5FtwgbnpAP6B1lB3cuR1Ib8Nbred7mKDkipMtIiKZfKtQGtPgmLBOFJTHQU+q5V3gL7ocHQXK+PCGDen94DhM
# DATA 0I85LeuulOwnClNz34NZgA7sqevF22GC5t4PYI8ncfKQ24ZvvU35UZWKAgvEHOBRXT93lKBUVhUzrCrhCRmZavc+HAXUhDNga3N0
# DATA jkycPhPmm1Yo+dq9OzO6LfTwLHWPpTcKjulDfIwoMfQKR9wBIEDJP6M1GK7CUuOKR8/S9Js33hGip942Rxdbxgs0HR7WAS/ddemt
# DATA s3t3BtFxlm8ZGtKiZfQW83mhw+Sb4jUCq/o1vZDmz2D2VRVdSAULkfF0QL06l94ujXab8go7l9peU+3qglS6f+8HiTeLKGOLGVUS
# DATA DS3DBVVKHI9R3T6q+/Vg3F/wwudwHPMsIgxkJ7nHo703SIITjDjYQYgapvYyxuEN4lCachDOwYtIMxHCwAv0Lco4VpiZIocpk/ox
# DATA Qf0IwXSp9YvYnynvbRjcvTtDmhLAEmf5HkXWZVcFoscy20C6meIVpUc33tNtn8tKJp+GZ+7zyP6dYDI7BO4/DvpLZMj793/zLpR/
# DATA aTWd69sYlNCflC8np5+91nl75+3P8/Zilpdw8lfs4y/n4s/38C+Qg79i/76Te7+Yd78R5y4WaRffOPTnpwfxgH++76SRPk5D7UHv
# DATA a7cpYUF6I3t37T/tIgPXBFkx46E6akllJ7Pi8IxqIlUF/Shh58uBwEJFcPUwpNEuOOWw3DgMEhYNmJDTJssal9gBUyGiSTjweoto
# DATA PEcJMD6mUmTK6Q9TPMJoS+dPlwBvyDx6X+OBtAgIBA7E0/Gy4r091xiuD3VyeHxUHLktjlhny+MaCgQDeBgOU3IW0ShlhgXo62nK
# DATA jEnegzB86H1KtoJtYXqRYhSOZxzzQia9YDhEKwGQBMNwvjQl/Jt4kWQ+WhWNkE7qJYupgZo9bKsKk4r3ppI0QpWiHIsZ0ApwprZC
# DATA 2HjKGIZugFhDDJBEw0OKe4Lxch71Gd1Q2cJkjr0CR1SEAPs49CY6pNUfhf2HHDrlJSIOn+Yy85+f/T+pKiuixby/KO3HM0qH8aTV
# DATA ZhXvdbS/x+v7zK1BBVui5CotPIGsHuMV4YRaaqgT5cgt9fUgorFoHJYYB0IvBUBZ6naa5Zz6xJwbm56hO0yNeHwEQRnW7N4b8clU
# DATA YB4qUvaw9clisDeukDWxU7klBQinrFIvxwjXD8XQR3EqTYvdiwlD/IdhOMs6ddDvA/uPY3SGfp+vHyGhCFyMoHjiyiTvgXTSivde
# DATA zPctuNXo9jDhJkNdmh6FRGfI8CjUgwSZz7sYbaK5FIGStrsL1diCjJvNXPVW3SvDRwQWUcQTSsxUxZAnL7mGfJtybDZApaARwb6/
# DATA gQwwHg6yUAslkT7BOgiQxYr3GgYf2cOAJkngF0MaW5S50ntwUox/E5NSaP/S05zdnM1OM5wdYfKNgf3LYP0rgPp50ER4/7uPe/Ej
# DATA gi8/hVBOj620TFee4KHHhHji8bjcC2kuHMXJQTqhpEdPkO7jSZCQNRxUD7FScpQg9HNwHCR75fIsmIXJ/mE/HtMjcolw2f4hxq+D
# DATA Wnv26Hat0mp68gvS2j/EfnYa8k/KJ0kwO+iRBT4sU9kGT4LHkkw0pQ4SzQ+hIlBeYJMqYb2wHA+HVKCDiu+HkyfBwQjpPOZ7BlAd
# DATA 4U5SJuPvP5xS3z3wZ4+eiJGUoulsMS/JPrASnoCvecxZVO/Sd1bk7+NBlJIbXtLP/OrhOHx0SN7iaFrmrYMH/RDi1oc/od4ZDZdl
# DATA 1b/0ZZqfEmiBXz1oNGaPDmcCDg6oJmjM9GqVGv4eSgsc1GaPvJSmNAPPqr+VisbgMZ3na5rKqy+r1kyCQbRI1c/ypUQ5kPYon0ie
# DATA Ws3qIU2lUkpnFrNK92GhGg8wgVF1UjFdTNdOduWxlU0apqap7LxaMQeV1I8ZoWLXeBoO7mLx+pPHKwXl4tsJiImpJA6oZeBVBo/j
# DATA WdCn2eBBpdnUpVFzQDKOIQGEtEx4MIIHUo/mL7JRFK6JiRQuaoMp3ruYULdY5q8+pq4NizmoFxqV7yLbl5+1LVPTPJF80Hi992Oe
# DATA IrEbp175yb51EU0Zf7K/YsM8kz6oVavfzhldi4xug3Xh9fu79+PMdGG5lbZluNrY6roQhfyXrIuSf5Vdn7rmocoqfxYjLq8OItTt
# DATA yukooS8H1Se55Airf/JYZ676xFSIVQu1TpXSJmOLfhoeMHIiN/WE50emfx8l0eDwiIahSp1Llusm1arcXeEimWc2DQacTBupFPu/
# DATA nWqDUh1C34Ha//HWNtKlq1X8pk5VKpDyFR6RF39sJ9yuVs0jVa/SoEeejGqlkV8a1UszNYSX5/GMHh/VZPST12F+BZgsCZWgDw1/
# DATA N5nt+ZUGXl1qVZrHJ6VmBV/2aUSvNlROVZ3sH44JCZFJIOyKDMivNCSwhkepXKnWm/To4SR4pMpQa/VHhypTvZj654QKWudM+7tl
# DATA ribDaalOWfO54pG1WuecrFFe/CaqM/9ufnNd3kwv8VStU4r1YoL5J7lnPEEF66K12v3Rk2hyVEqPj4zVsObaodVflYEEi3n8RObE
# DATA Jd6vIB5ddRUI09X8KhlyCROmPTzplb0WxnSTEXFSdkrn2mrRcXG4nHz//CQMp2zJtUqzYMq1atMMK6ba1lnukwpHL6Qu21KXDalL
# DATA f7Uuda35VTKItX6I5hL5AvG4wOgB/5GO5yvXyn+fcDjk3Foo9tNNb/cC8Vwqqn8XEPiTIvQ4MEjlsNAtn1QQDXoMmga+cRg9CgeH
# DATA Py1zDIbKfYhOWa6hlQ+h7UE1jYreMESbYQHl5JTFBT1GKnjySYUgTawHx7KoE7bQdvlRj/5j9r5h7F1MpulBbZh49O+m8Y07KKfv
# DATA VQg50Gu4rDzEaliTNWmjSR1B7h5GR4skNEAyu9oPOBpqpVPp+EnWP1GqSodfq6YS59tCp/B8TfpoRQH+QtU0q5lZ893rbVo9zANS
# DATA Pgs7dya7Umn4Xhn+mnYu+UUeDYb5u6jq0HKPd2jLJJzRrHCvXiI7p0bZq5aoZWnYyHL0pNIPksFjy7NYXqfFrr5ohekiGeKw+Dn4
# DATA Yjsclfd6swPM/sv9UTQerBaTb6kgfF6qTBY0KX1sAwS+Qgnhd9t4ulKHJ9jeb6OB7to+tR4+N2mQbdC/dfq3BWhVaCe2z1wDcMwu
# DATA 3102AHXjYJBIYTSUMh9M5yOpkz1/uu/psmxqCX8VtT2pmLhp0dZpGKBiYZAwt3gKDUgFGscP1wqvjw9IEbFKy8m1O+jbfNWznV+7
# DATA iutUnmi+i41SZaoRRw8vuV7C8jlPKogtGLTnX6dd4k28mLMKEbVvqQh8u0AP9Nf2QE5LNhU+zg1WAvfscd5TNrfFBlTJ2H801s0o
# DATA rb5Ql+HoZMTHMjFaHdCkjEdRnaMDKsp8acrInrAi299zGLvS1KhZdT9fhhUdi1yDtBt26aqHuKvMCzjqLVkccxw93gFuFOYoNHLQ
# DATA vCnqh4/tKinOx3R31N1D/G5FGoWml0cWiDJZr+7gJuRZL8B0g+aDOxhJzjY8883HN2C61Q5h+5T8eO1VdwNo+Vx6M8sxq59Scu7T
# DATA o8eFuAF1kOCoGB0RaLvFNk0D+TKJTPI202mtTio3dM1eUMC2uiet+NYCLigO4QIIVJKeTArxyEHNmmfVGjxSSlfIKroYvBkE6SjM
# DATA V/CPR9FgEE4/yXWgvxAhwmA6f0Ld7bGJgz1i6G7PjTA/yN7XOKfr21XZ2dSxC2G3YLo8QRj6CdZGpJWHwSQaLw9eJ4gVk18uffzK
# DATA O1FP76F/N57GH79SmtAfTjff56kuB+SHo3FqVZO/uz2qWMrjQlSqGLQq4HX9Ti83u+UurCZR53XXw7x35Bz7auKTpVi33f060LkD
# DATA ACyafCfLpdX7LBtowr+qG3JhDZ6p7BafpBE7i1YXZqIbzKEyi8bjchKfnI+yFaaehzPT6noYbWQ/YRA3/b+hBug5QnicXrEXPOGf
# DATA dMPREDkOZimhEvXBnkDbFsiOeT4qzQcyLeO6OEBucn50J2Ocb8NaTyqUg/Axj+QygB/Ubpdr7ButGJEFGgQzxIv5bDHnkw3FypI5
# DATA Fe/2L2PZZg2axTG3YB4nj7XbXYdlxaL1QGcM+sl/mYSDKNizIFqLhrX9xxuDDnakod7C2KuiCvneojDJqndiY5HTGJjuSjXZNsPz
# DATA 043zz0KnrGPmaldlfj5pgi5NHqt5bnQhMKbB6ub82C9fP4WsY7EhP0PcsVpWAMPmabk/1DHGpoVS9IP37LmUbZ5+AT5rGLtqF406
# DATA 2wXXYUmj3I354bCMhF7Yq3ezxslNKHwJ06mpZt497F76nYvLg8ia+Q8P5GRKptwzXtJMy0k4WPTDQXkSc7PIV+od69bEOPHvlr57
# DATA IJs+6EMwRL8JptEkCxllfv6QF0WiNb/obMgpH90XpRuW9GJUMeAh+JhbU8EPK+QrK3XWqMAoQM0NezQ/fWhmG8WbnjzJrRjqXVvY
# DATA IUh/vEeT8ZTXPrEv7+D27ZOTk8pJvRInR7f9arV6W23wwgai1+JHuLHqVb1Wg/7hZV9YvCcbAOk7X/RkIMu+J/xczcfnIbkg3jNV
# DATA r9YHjS42Pt67w7QnvFvo3VrLq3VHdf+4832/cVyrjui/ne/XWj/NPTz0h/VhXR5GFvOroil5yPDpC9mhiTxN5rkE8Vjtb+Mbs81Y
# DATA ZLi9JX7hfXPZ7jq1+clctRedD7IdPWYPQDjgtfCl2YBnVUm36jUaTa/ebXh+szquV32v1qmX69W2V2vU8xUzaA16YXW1Vtt1r96p
# DATA /6jWbo19v1buNj2/Ro9XO8f09x0k3az6+aTC4bDGdczThYdc/m81ms1qM8wulk3T11deilQ7teOGX5tUy36tgVeWu13OjMqIVxOr
# DATA uOQbfL/q+Y3acc2vj2u1mtfs/Mjvdn76bqPe9eo1Mh+/M65V2+VG+0d+q5MvXqffDYNgJcl2k2qlO6r51Um5VaV/jvGxQZfrjc6o
# DATA VqPLzSb9c0wfCznvtXrVxnBdzhsbLVVtXyRDPcAJxccqEnygLPyQ5/cHqrMc6qntwbdazVavjgsm+kSP8P8ODaBZveIffCushc2w
# DATA fahibAffanZb7XbzUBDGwbd6w36njyc47Ew/D1p1f3Aoy/sHH7/yIDyKQ++Hb9N04cNgRNizdJ+3j6U0FJbTMInwrB7Sdrodw1MF
# DATA uy0JMmVD+oGgSc/PB507AgTM7cYbqfnN90Lq01FQkqQLS3OHxUAYwFmpXWkcn5TaEgjjhNVOuV2m91vjWzRTzadYDJTbME81zOoD
# DATA Ooae9xO5u2Y5VCmQk2+A/+lH2En0+ALLA9lagEQAC7BIglbVi4EbDyHa4kaMfFSguhHM5kpbWinaeeBORfZWbIxhw3UilSerff0n
# DATA 6Oofv4LdezRIRP057ySf8gZI7y9BXObdvWe2QFY+XYTJ8gHvC4iTvXTfutfcfD9JgmVlmMSTvfXP3R+P6VHrWbWX76/CJUge9TPo
# DATA 4RVsB6Tc8tzSu+V9/MqBncFJOMEpbxE4ezeY7XGiRpWciZMfhsuSNwzGYxj3vvcYxAH0X0lACPl5T9kDyQS0r9+mqt6zMnULXGf7
# DATA h0a/mHVc6KWL8dh71duTXFRGQYqX7dMldYWSkisHVgYOPBz9FE4DpvU/9J7gyHN/RLlSb7hIinj8iV1qPpwvxVaitI/146k8rn84
# DATA VHWRK3+6ofwlyTesZHoUDZdaIMtUC7bYrCnLEIfEVzMZLPcwed43TRGCCvcv9z5+5VsS+f34FUoapEXhGGKwFdytTmfQjfh2WEhy
# DATA FJ9sTFPA6IXTnC4me9FgPyvNe4tJL0z2OM2PQS9Iv1Z0beYeHahNpHtCC4fEhReD3vTxK/h6m7pzND3Ux1zkjMsrWe4XCbL/ww/e
# DATA qciOyx/w8RD6DhY47zVw8f0Y6XxS8h4j4SdoDHk0sDuSPP3mOGTejY9fCbgaggp2/4H7Jhnjm84vehPlGJf646j/kPoUtp5+GE3C
# DATA eDHf29tHH0emkvCYQEWWKUoHCvOEX1VVSFawvqFbAbMJvNyup3iKDc17wykKjrbBA0yoNwFhyJvHlOl3FGcLpZEuepOIGrLkhcfc
# DATA bPfoMf5YAfsM/X1DNmbtqabmhGg6TlOhH0EnJJov9/Yp/SlueKKy+pfI3o/lwEVwHH5CmazQg28G/dGe2vzJLxoTaE4DIbXj0YUy
# DATA hK/Iz48/UW/8CxkBo5T/7vEN9Eb93I8/0a1E9Y/d8WAA3Zf05fqSOTP5/gp5lfFiEKYqG9mASL/S+8wmufl9TaKPFra2viFrD7jT
# DATA 7i3BC2qeyRs/3vkqGeYDKQ4NMPIZ542eHOqs7mWPr2kbthe8TxfnKqpKf96hOqgAcheBapra7h0jF1Apvuutvf3A+3Glwp8HpXV3
# DATA mIYiBJyimJwPHl6twkimc1WE0S17xlSr2Ye+mA30ZvLcBn5V76+pbe/r97gfyjOSFm9pT9V2dpwJJUBxHFa4hz+Rf/PmbRa88jYe
# DATA P8oMnG9JdbPRT6ZSzMObm1AepjY0qaARkcgKBvj4lXU7+exs8e+SMf4oGeBmkOQze5Df9Ugs39aZKJ+8sW1UQZCMjdfCL9uyfaDy
# DATA 8jGoQCeEPcTaTBY2Wc6G+tQZUNajvxK+mx7RZBDQx2MY75n30sWClenessGuDs2BivWWBbPJ7EbZjq4fwFXjofmbGsnlBvL6NLdi
# DATA MMa36O/F4V665tvCiWqqnyuZmZA55VelFr2//VvKNQyCxq/JHv2J34lPwuR1qrw9U8XUEVImcdOvzD1NKAkFZ7vGiQm6r3roWR0C
# DATA lZo3OrpgmwaTN4IEiK7bg2Y+N5klcln2ve98x9vTWbt7V+cEmeKEjAmYert7VxUF9otbZFmP3vwXnAXpbvxxX8py65Y0lAI7WDnU
# DATA 1c9fMriDb/tyR5as1AdGx2rmkRTjkbQhbjCJyG/76p6C+5C02Eo5h2HKjoNaXrfoms7I/Qh90TIKFMe049YOnHuIXoQ8KjOlStaJ
# DATA 7OctDjcqxLG3f/ceY8aPX3nLHApDN7m1B9j38SvS9aj835XvPAfk7j6P38K2uj1//xYK/O+/q3xM/5u+oWfJcTznUKsXzL0azVhu
# DATA SQJ82IwSoIfWv4fA0+38rdm7avyu//iN9aDO0A7P9SfSuWUGmB3IdAez3cHs8w5muwPZ3+gD2V5uu7E6B/1cH9Q2kTP+OXcCcGwd
# DATA 334wY9Y9eLZoAFkTfXo7u523FfM5uefrPPeLcqrxPOIWO1DK+ZeI8707NNIWu6FeJEM2zEpFR9a7rBU8uRCM+Vv+oHpx8Uq6dD9G
# DATA 5cqbltO+zoaKY9/7wcraF8NUwgOFg//WM/yFy8EVMLvHTXtA7Q4+GGov4KFkvsSmYvP8THgD0lHAJ2K1RXlqwwVNC/k48qJHfs1D
# DATA VNfDHITS/JTzwbuUojipeD+YhVM+5zvks/v0kDrMz8bqUVojWB3ZpCfbEFjwCXfTm6HVQAlNFW/Ajsw7XiHGrXkE+DwxZ5vQAoHs
# DATA I5xLMzQ8f4VjzjA4nO5mZQjv/YUJ93pTXGb2I3lHRD8tZoANacUDluIfU4ZU8RBBHuoxAyA11W0ILsdMATBcJIQiFqtsCN/Mw7Ym
# DATA BYfeHHo7D73lLczx6zh+nYvCto0A8bp4dx5gC5tFB4HXILYJ4jzDwPPsON62uUvs7vNsurockuP1D8YfWBRRW3L0NW5sDEKCYzkm
# DATA oCtZRQH3Jvt3JCaqO+CU16PQSJKaec4MV9kVjorx9o9KkzcRaS5sKj5viMLFScD7jZpqM0k4491HFRnZb3MeC1mVKIQxB3zbIaP6
# DATA KZNPc8Fks15pXWE2JTJCP+soDV+4I4FWlSl9j8mUeehOzAN+ljkfb75XO/Crd27HChUW72mqe5pb7qlV1U30IbvrtmQrK4rC6ro2
# DATA 1SoYPZh1g7lNeUSwgZ9gIJFM6L28J1iVU62Gwntp08wuycgTHfOLZuSn51IDtyUJzJ9Ubck6rZ1KdknvUDNX7lmAM8CEzBoAbGoq
# DATA Bo3S7RdUKhC/GED5LjlDGp8FNOqotdX/4WPDKfd8BorG0UaJ4MiKd38w8PhMrIIFqXafGYb03sEaimL1xETAeNoF6Ncl0MugVIA4
# DATA jTh4I3Zh0Ntmi/GYf1xgGZacepRo8P/DNBTmHSGxEd6fqBdRFQtVvSaR0jaPBduUs0CwBMCCoTRGIsxrohTTQirSVAY/zXLFeH0M
# DATA An1rlIMP7IXMl8mVxgO8NAm3xjcfNdsO0AFnB5zPA84FgOSQs0PO2+Hwc8BY+SG9jTtHKpx5wUD1hgw2Fzgb4VwMzxszIj4M59Sg
# DATA 0yOhtstTL4q2WDyE34oVBWTGlCh8iEWQXIjPYruitILasnhnVGf+OU3krDs75bguITNDUgkEg31K4FsMJLtMhh0Ph9j+BZo+HgtS
# DATA bxSf0M8etZC4S67riqfABSgtKXfH8LsYZ+IhDwxc5xZ9pcSsuDh5pzcPOJp5P4G7GhtPZ0pkF+0dDsoFfcI4INI8oRErKxk8b5mn
# DATA DLIhmiVTg3HK28WAdFDEI8JiqR7VBtR4IxrNuJW4mHLKh1KYMqk4wogEnY5k7iQgRsfL4gmhxrliFwyACh56milkSznfCJY8Em8v
# DATA KNpQQpVoY13GByr+OAxDKtYgGjK1H83uANRAcIg9jNiHQGY1ly0YrKNMv6Ar4heGgN6HLOfjsU4hEmRkxdq0CAySKeqCGETXWyzF
# DATA qJdz2DM2iW4p5AdhuqaAAityJrxKqGpMnVAqxy1PwAoPIxujC7LXScJ1IBZNWtI4EkpxwSDC2TtxdIJTFZkkWe8H4H8ZUCUSLmTs
# DATA h+ID5y0ITPATDyXiqkPKLHYG657IOwVP6qm0pjodRsmEF0fWzW25UB9S3ch8HFq/MxwjJZhk2NapBxn0nC1+pxK/lvupPtgcCQqo
# DATA 6XmQChbm0cl7V5N70ujKYg8MpZXkt4khU+d5yPAYUwMCvtTSwWIeYdgIEubpmijmSWY/lQEF+lISNiaEgOtqSrGxtH81jU/EPtFL
# DATA qItgjARhqy7wGzGnP8e+StS29EUq0AyhBB4a2bcJLrHiCuj81MrY0hCNjUhXwtOFhJqbqo8wElWYlJCaHAeksSMjWGGQzQ3DPEWY
# DATA LotssmY+YdPKWjhfMPM3EO0/eVIyGjrzI4j8JktbQef/O/vF6e9Pvz79X6dfKI2cL07/RP///OzX3um/QtOGfviM/v31qnTO/6Af
# DATA vqSbvsT9LH7zp7NfnX7h0ZffGhGdryhRucxfIbTz87Nflbyzv6Pn6BncBvWcr+lNf2AZn3+gH0RT5w+nX579Umfmz3TL70WoB2I7
# DATA TkvnBZjNYFDG8SUacHr0Z54jzT4KY0onifoaglW8Nx/NxuKfxzwihjI2pKNoRqPF2IpG6MERq4izMIsZZHOheDxW/oleqml+t4rq
# DATA YDlRpad6ipPWyc9v9Ahy08I661rm+uR1MtMxtwLSZZeLD4yFb9rc/Y58Z49+xQo77NeUW4/V5lY4Uyews2OzXb3EDtbeQ0afaJxS
# DATA FmJk8IvaQ0AmDcMcMB2RP+F6ZLr9dI6ZamG3spbmRBLmUEo0X9HXOd/8Ngc01/SsZyWzc34xnM6OQwLXgQS04M4lAcBLEty8Med/
# DATA Lb5/J9d/Uc9/M45fzHO1HjINnuevd12HGI9VAyzFk3/1mvKuCnnQ6yYztZKoGo/qLMFLlfBNKFWTqropeYoC20tGy/lowqnIAROu
# DATA oF0leFSTZQuRNBCPWV5mgZVasKTPUdtzFZ+VY3LD4DiGV1BaMzrHeIGIm7A7pQc1YlDn6g4zvCCKRYj9AEacBNO5HRbrxzOnseM0
# DATA dpzGznVq7OzqVXaa5uyKkm8Y8l8G8V8F4HdqO05tx6ntOLUdp7bj1Hac2o5T23FqO05tx6ntOLUdp7bj1Hac2o5T23FqO05tx6nt
# DATA OLUdp7bj1Hac2o5T23FqO05tx6ntOLWd50ltx28Gl1XbaQ+bw/4LpLazuva8k+YO166qPezK9PhdrVaOIa3ZKNR6o9XJ6+aEYWeo
# DATA hI1wuJGy1+dE6y2mAelzqr4kw1QZtUYrL+JTpwpfI43UbngNv+pB3abW7I5rnarntwqqPa1as9nprSrlNOpeo9b9Ua3bGDU6x77f
# DATA nNTaNa/6o1q1Pmq0j+u1fBb6/qDR660pRLNTzQpR87umEPV8An7XHzRXFXuoYr1G2x+pWrTUc8wDK+o5rUuo57DFWuo5ZPw59Zxm
# DATA oxNcRj2nOQiHtUw9p+W3au2BUc/pd3rDQTdTz2m1mrXO9avnKBsvsxkbv1AXBR3tbnM3rQtU1dmPlLrHJ6UOI6ncGlOzPzrcWWmn
# DATA +DYV4LZDWwIx1F04WnA1cjt2iqtyO2qi2TFgFW18yDs5RsEgPjmoeohuVD3dkjmBHu7Xq6/QYXcDzduyfpKr9cJNubUycecFMZzD
# DATA DfsBVr2VUklaF6mVddstKauhRrk23VEyy2iY/J0fSlVjxmYVn1xrn4MRc5VnN6YqjJ68AIU4lR2nsuNUdpzKjlPZcSo7TmXHqew4
# DATA lR2nsuNUdpzKzsulshMNBb9h3QMW/9j+JrZzV3lM5bjktxLb4v7hE0um57HUGyrjLieDU0cmmVv0BOR3Pn7l1uo7lFEfaoeiXrJ6
# DATA Y3aLOqBBdzHOPVQiQe/hGJf0fIby4yWfztFvLWap4v2NOgNvHUrjg2doazIok4WyvoF+eHWbx7+iqjCY2RSVF6cq80fzrMw0On78
# DATA yjvWyTtTDBouVQlkols45+OOoLsj6DsfQc8fCHNn0d1Z9NVTgxv5Np+HM+oFG8/1FpuchiN/TEALY04zthRFfBsNwiDNSbfwiWgw
# DATA W0K5iD1NSsOZnBPWTCq8la5wWnbXM+hcBOZnhC9ncj5FCUqvQgh1Jnx8PaZdRP7WHAZVu6xW+esVdoUJ8ifFBq+Iw/WPGZ+5ucLb
# DATA bUH/GXI6JntRalX1ZpZ3A4iZGl0+5znerTvM8Gk/tcLQDkSJw50Y0OQ+JnfdROiuhlRO63vq8+a75Xg9s9zxp8138piraGb74eb7
# DATA ZNzm8vOnLaTyctBU07kLDrXZ3OFitnC55ywB8XOb1jX7BdF6Hur0PEA+6Tov1lmBbJPD+mYUEFTNlpcsuDb+8zf/3ZSjmHGr/mdM
# DATA UYoxZxzMMv5VtZTIe9KSBSgSgNFipmKYggmeuajBVhqRFbIoUzCbkU0yvy4NzOh9NImdzuX4P/hY5+A/0jy0zFXNix+aZPaEjFsd
# DATA FlcxL7tnZiefddfIDlabwBkuq6KYmtFHL+kCx4LZUuheSwigyNp6oSbKDPWiDfT3/3NzA2mjl+Z5G81AhpzqBvrwJKY+mtDA5ulT
# DATA fqmCIDQmLaaIRJJLmlW8t8nLA+RM4mMhpKAyMOEAiA2OQh5W0UCyf1i1U6jZLVRrPX2rmBLcWLuYYeGizfKP/2Nzs6ghRlpF6ED7
# DATA cUKTEdNzpmoiLJd5mtNjTlfmVZZP3ixAxxoIdBAG3yGN4fGJaqI8jmRqdobFOT9oXY7mANFP30p2iW6sobJx+cIj3K83t5Qe46Wp
# DATA PgqSice7u7Ih7gTXRBxncAwubGqZI2oYXr/AWBeKu58OhEojZPZY8EyHU4jgSAuo2UAvZOWOaC6cHNgda//MqhNP3z5ZMW6sdZ7G
# DATA A/3f/7q7B3odTjZMxCVYPOATxtWUr+ShQtrcpYIxs5cH3mRB/mccJNgnNwN9Mira+5GAR+VgCCJBw0C6DVr86Vsil90Xoav8065d
# DATA 5UE8nHs9mH2A1smGNfj4HlXRBFw24Izpk+fB5IAZoYPBTwLsz1EWn6KxEsbj0SQa47wBagosFYTUP11EwlYDFkQmVpEG1IzQV9BV
# DATA csW4VAPlQaBENG0QaK5Idd97L9axR80pxLMPFROME1FlhIOOeRDXDauIf55GO+jlIHdx4twulHaJUJqLnL0kkbOL6nU/F+yOuf2X
# DATA 22W7Zc5NjnSOrZqEKI84qLVRufs5ZYF8gUjTzuOGtvc9XoeK92ovuXIt77U0opsUvVdLrm4z7NgSfMEkqOLVDCU2B5NKEjsSNsiT
# DATA 2AQusiCTUu1TAeEJRLkNzV/W0CVvkYp8KWgBKRnsjJAipEUu7DVWo/i52SYzPs1LcYG/h0jX9AiigSIwLrw9hgrcYhbUwjeKM+vA
# DATA 0IkCVmekojaTqMcxE0Ksc2ktzHuAvj1sxAXf5nHOHmQzm1QWb1cFJ+o06/DCXahrCzVceZnAo52Eg48OPu4MH21bc+uwbh32KVHj
# DATA RpB6Peuw74rup80UnSkePhuliptQCee9PzAvPjaYW+ZUP2Xy2urWlfXCbCEpWx7btLZoL2/YqzWb7i8E2gtLCZueyoV/czHtTU8U
# DATA w5TFMOum54rRs2JUcOPKaa4VeJMVcgpzGkQDtgdZaHr1jqavVM2i7oV+uew5FS1xdc5UK50XF8FxyFzr79mIytO69zSo25hKQmb6
# DATA 1TuoiPOmgsky14FeXAlxLDTNWQl1hpE+VUg1HttvCWfan8iMkyF4qGdSRkSS+o9ZrVowVKDU6Bk894YeSDC22O7ZUwQhPAEwkF09
# DATA 9RGQuIw9su44kNAy7yunnIC4Gws06onb8WrDZfPG9UHjzNayvYXQ8dRjFLV0oYXP1wD/5qBkSxyQqZDiSU4b8L8rEb+vT/9E//7x
# DATA 9EvI8H3p4RvL8n0Nrb8/nX4BUb5VdcD/efpnVvz7nbr7y9OvPBYK/O3pH87+z9Pfn35+9nN69g8q0a+UhOBXZ7/ANfrt67PPPPoC
# DATA RUIRAoQyIfIgz0GwkHUD/+zEAF8E1J8bu4fhCWEHnkTPAlDXKhEAjOqTIegjeqDs0jIgNPBhVfa+ktWNe6x5oIbnnh609Ji9mPFr
# DATA 0IU4PQIZfYmfhPPFbKsE4H1QXXiDRYrNLtSfnQBgDu/rUeKm9f9Wm+X61P8YYbHCSnZrzt6Keua3w2U4i0JCG/r+N9UFDyxDkNCO
# DATA kyuWAWT2MJaEXszZ/6szWtTFnBLgrk149VKANNZgEZz6/DQaYtBhMXgWccZ2uSR+BA6dkM8uC5QHYIUV0uDWn2MLw4Kp/+XHVG0+
# DATA 0XtPtKFJSJWQOGvcYBoXHU1XZAF3N8vNWGel4z0rccDdC+NEAh1CuDqEoKUBLwUMXo4g4I2BgmvABDtBggsjgpsFBGKixeowMOC5
# DATA 6VXXIQlolVotf23IohYX4/DFw6V3lASDRaBE/9Js9QE0hvk1NpYazC9KLGXTJ5bmjzn0hLU2pkVMZ2Efnt9AsZ3EAY1fZ2ZuKnAq
# DATA ++ioAoeQL2MDLMfDMoyTx1myoYoHFlscnw0EOSBGxwp4Kg9KWw3FnyV0KeW1VNXaCr7JIiFnlm801Vfx3gshICcXZNPegwVgSBIv
# DATA jkbeYkrNNJcz7Pzi1MkIOhlBJyN4jTKCO7uhnSZJFwXUNzpHuMwU4SpnCE5V0KkKOlVBpyroVAWdqqBTFXSqgk5V0KkKOlVBpyro
# DATA VAWdqqBTFXSqgk5V0KkKOlVBpyroVAWdqqBTFXSqgk5V0KkKOlVBpyr43KgKhu1wMKxdUlWw1vHDRvACqQoWV6B30hTMi+d1G5Z4
# DATA XrtqxPPa+Xod9MPGYLhGfa/l2+p7jUx9r9XdWLdZw0xq1Y7n19perdbwOm2v2yzXmr5Xa9Soveiq3/Y6nYIsX7vV7fQ662T5clnm
# DATA fZir+aUXWpKHtbbJbzMvMFkNW/32mud938+er1czycTObs/X5ZWqvpp+Vl+7Pd9oWvmvW/W94/ubHUvysVFvX/T9tZbd3rUs//Ud
# DATA 82/bi7QtP97Y7fFW2y6+Lfa4Y/XLI6r4re5F35+vveoOr7+ISKR0Ei0SKWOZJRLZbweDdi0vEmkeMSKRfrXea3ZzIpF+r9FuNTOR
# DATA yH51UB0MjUhko9/qdBqZSOSwNmh1htcuEjnFeF5OHy6zdQ45QnkcXsG6g2+FOjTmYvxgXqsRYQ76yMtoNoNp/Zo9LKrC7WQq4C7K
# DATA 43srFftOjXJ2U6zMZVQveihdRGlBfY+qkse71lqlZakaena1qNs8vaslXzd61op98rlAa0HQccsOBbUfQcpRTumHSXgA0svNKo2m
# DATA HkqF4m6BfsVGLm1tLw6mmCYTPLhiJgKf/F1qilNwKpBOBdKpQDoVSKcC6VQgnQqkU4F0KpBOBdKpQDoVyJdMBXJVxHESHN0F1KNR
# DATA HWfMqMi35as+yYJKUJKL79qMAuhVt+hpsoW3sCFyr7Z/6+NX/uM3FVY8vL+WZ4Cf2ZP0g5kcNsAbKZl9k46PdP79c0nndfR4Pr40
# DATA CaaLYcA8/XKqS84jUneeydE3HKoKRHIhfEQ38uFPggMpubacQmLujI47fe9O359z+n7NES53Ft+dxX+as/gb+Tiv9Yy+MCLGfBA5
# DATA O+4tbuVVw8/57OljboKrU7wdaFRNFoZ8QFahzr3JZF+pJOoeOuUASEbop5Mww5q5YBgt2808k+Qkmsq6V1WxTvIqkOKbxH4b/nWz
# DATA nqJxyrapXDTfViIm6/Y1k3u/uS7zvpX1Ti7j1Upzc9aNv7ezri8qO9obhEdJSFP1c0pgpWVKYF8zJWitrf66Xfs1f0vlb2To1L0E
# DATA Fi0DxIvKzml5XNZDpDsT6c36iHsO9mHeNF/fZehVEY6s95ZZJ7dvYJJ9oc+X5g7TuQwl8qTIMxqTyNLgm3tLkXLMjUuad4D5K3Rq
# DATA NI4QCFQAEfO9mcCGQYS5Hz8GDmGm1DgJluJ4pDnZ96eaWONoEZDHmYchU4MrYotPaYAj+IWj9YoUZE2OdiDw/OYdWC94RYesHbI+
# DATA B1kXQJND1Q5V51D1Zm2l54n5Kt8LAlNfhvzqh9DfM2xHWMXOuI6YTwYh8ZLhbxLp4nASpTOmoPE+NOoqDN6ZNydEZO4kZGXWkqf3
# DATA bMArhTMs4yf0COyniKjzCo4rZFfmPnL9b0WK+mgUJ9FPY0N5oxj8Ay8NhtDXCRMCRUzBZFolncUZQzpTFDFplJpFhEG6ZM87iich
# DATA SHl4NkG4ryQ6GULFg3vJW5NjjQAheLBKqbawiqDYwLFVYcOUIYdtBqHO+zsg5skPgNg6oVh7oAeZDYgGEy2mAQMbsquK91o0jWFD
# DATA 9IyW2dVAYBo+mjOQ5CUVVJAaR+MUYSs1wioIJCYw4ZdZQqHrwMTasv2VLYwwjo90CT/AiWZpNzGr3JwtwoIs2D+ijKzI6C4Ihdd4
# DATA qdjyecRPH4qlZX5Db4oU+teU+V+HoGrnQmhGUhY9Zbkwj8+CQW4b1TtPtxXqfaHzkl4RLhVlFjz1bMJDmJRRWMGEfraXtQcHADNw
# DATA GswNYVjmj6guyGCpjDLhVHxKVGXY5TrG/hI2ZRyhSWyDXqaIjXNuHlECcwKH0QBqsBXvjZi7JNyfYSYDCZwCjEMMfomVmxUFJEZW
# DATA 5/K+mrz0AtXYC4tB36ynGE1Sc0WcxFIuaJJ9NTnLP88/5qdeenEqN62q8hRIjWfZWMaKBWK5mai9otl/qvfVjPLEOFgq6fA8VElp
# DATA JLzad/rsQlmuZxBNZPy52jdgm+K997TvQJlm4bQfja/2LbyH+03dg/QSmj2CXu37miJgMQzNniHqeIwlp9Tb8u+6vRhfmwbtN29+
# DATA 5ZRo3dRqd8pgN5H6xk+kLio9+3xRCJs9vdehYVqs7CtXMF3DdHy+fuk4p6AgHMAchszzCm+R132+eJRfRArRHeUWvNzGcg3CM7pV
# DATA qRcz2aisTI6zaW/JOwJDczanwSzMCzABxlYrMw/t0xTY5o8V1lZMmtJ5YVaaRRMKkQSNv4VAN2e1hF6Ow/OJpGGTk2CmhRx2aoM1
# DATA Lfp+EnJEPceGnYZpqrUKXyLolilc9YKHYZKTt/qX0y+gOnX22emflAbV71nm6vOz/4Plqv63d/b3kJk6/e2quNU/Q62KBamgY/XZ
# DATA 2T96p787+9Xpn0+/OPslJfplyTv9N7rlj/T95/junX5tUoNq1mbBq59D14r+6zStXgQlW7JhPI9gAxkYU2AHLPcsLoLQVsSeYIDQ
# DATA BOjK1eCEOZmENKYctOBxaaiEeQZyKcYYJ/trRSOPRo6UI11bJaxewwZa9JMQg4UTsLIBqAwCN61eVWyR69OuAiX0oPDetZJVbGLm
# DATA xjfY4K5HrIq83kxt+oWVYpNwPAiWvI+Q7ONh6ASrzmu3K9epeg3dgFtgFiY4K8qM9TiON2SBbTl96RF2B5eJWgWxtuDp9X6Q5R8l
# DATA 4SAKEY2GRgGNqWGCaFe2nKLGxWhKcGghNexNFqmMZwLDlqLq3Y9m4YqK1S6WuhnPFLres1Kv2qUQTrfKoYBLowAtU3UJ5/9SRJ5u
# DATA yPFfud/fye3v6vVvyumLMeZLb5z8s+os16E+lS+iNwrHM6ATAh6QYDaZywqcjJbz0QQrslL0A3G1IHrHCZc5f4C0NKpFVkdpwISa
# DATA 0dsE8INj8pOpro5EqM146wHWZJMFcylS/ieR0QXarj2ldkcgwhRiiTrkM13iiDn3G5y5hDgsQMDyROwLUoEQZfT/QQ5e8D5AvYlC
# DATA SQHxS5hAAVJT9A/2VADn6TXyxTwGPVSflbqcwJQTmHICU9cnMHWeH9lpLrM71L1B1H4Z0H41mN0pSTklKack5ZSknJKUU5JySlJO
# DATA ScopSTklKack5ZSknJKUU5JySlJOScopSTklKack5ZSknJKUU5JySlJOScopSTklKack5ZSknhslqVa90fLbl1SSGg6HzUH/BVKS
# DATA yq8876QjZVeK3/Lq7c6n5Ua51ul4tWaj7Fd9+lvzavRPo+vR13wN9cNOr95c1YPqtj0fqk91r1btTMo1n/5pqK8FISiq5Gq/t04I
# DATA qtaVhKn8ETluLX1Ut6SX6s2W1fRKB0lEifLCVWEjCJvhSkYb7Zrnd6jYTa9W9yf1TrnWaKpvK/kMe73h2nzWV+2r2vQazeaoVa29
# DATA W2v4XqNTGzU1X5ylgdVs+OG6JFctttWgnNZrP+o2JlXPb5bpn1pn4tNrqFk6+Fz2O/Rl9YfCSzudVt3vb3npRaSOpIdoqSPpbJbU
# DATA Ua/arvmDvNTRkP9nSx3R12BYzUkdDWuDYa+WSR21e1RVgZE6GgT9ZreZSR11Gs1qrXntUke8w6TM0MPWElKZzc8+a/CEnvyXurk9
# DATA GbA1jWRmsE3khz1X9uYd1IdyQbiWCcLJ0tuqQJGV9mpAnj2sbJujh8KHu4oTaaThFxPwLuCvtzy23XlvFCGyWtCOBXoCoTeXp9C4
# DATA bbRqWzVtvn42F8cpCTklIack5JSEnJKQUxJySkJOScgpCTklIack5JSEXnoloaHSEeKjV1Tg0snd4Xfl0mg5kNVDiP0QuCml5qc0
# DATA YETJV5fm6jKkEVld1upDbyFdVhAa3qIaOmJ9oI8oh3LxJC9EpH5/QMnzz+nan9+eghQJYIHex/ct1973YTwPxnK+j+96N5iPKhw3
# DATA 2BveOrmV3lqqm22doewkizsq7Y5K549KW+ea3IFpd2B6M5Xfc3CQGmdSh5mZB0svwO85evM5M5+IPaMFDEU47KaEn0GbNx7HJ9vP
# DATA +k6iR3z8eJbE8VCfPwbPuOmo5H+xFWWRhOlTcJuTR0yWKMqcqgTl08ct73vpYoZBNRyoHh2lRvmIkI0SNkrI4cE6Qac3juZYxIlp
# DATA 8pAyE7YImfSTxaR3CG6YaMrnsVNzqHqIYO8xn9/9CCHcHINJwpzuwqCd9uOYn+gvZqDZlnPN2xi0XweGSJayj85jF5UVbQiSdbAA
# DATA Iklu1WkYDlI9nEl503kicJnacRSPB3zWFTmnwtIcmOnA0SpD/HZEWR4vmSjcVJtpO2HWYZp0nErXrOhcBkzkxvEcRadLvfhk7AXj
# DATA NOaDwVspwt8i8+auI8e26a1hYjUeEzb3GG1ydembo1Sfoj+BLWJ4ZnKfMc73YhyveMyono3kfWxICUGPHo35ZC7OxqcV73Vma2bb
# DATA 9bRADcyBMo9UUdpggI1AnJY5hqhY/YP5eaTuXHOc5xNyJIZXENtRcf7dw1EavIy6TjDh15Gj49ZRlPD9xVwaF9tqZuo0sPDEm/Pe
# DATA uDKOlAoXzOKnoKlncZzUMJo/lPQkvsIpEjQc21USmfPcQTK5HK/5a0JEjaqjzn9hYnN0wqtmNv8AlY/GGyI4LaPTNRCaZ9qWQniE
# DATA pmAg6mV8BNfAaW6YGRnUTFXfwzALn3cNFOf3edg3WEmxSdwcE/g35yB3loibUbgZRX5GUTQpN61w04qdpw8bpx/XN614gKrI5HAk
# DATA O3pK8dxzA96ERKkE0ugyR768vaPzZDH1A2bAMhcydY7qZQRJq5tlPbPQHt3yff3F2/v2eZm1HzQZzl3MVDw76/LcaFpZ7u6qoMrx
# DATA RlYoGc93yKW6PZN4Vd9zkGola3Zl1vMKqVuyJkFP+jkXldwhk/pBk0tzIcO1lfZ5GfW3ZXSjEKrMX+GtrJ724qqhSleL0jzZkeEs
# DATA fYvGFuod3pGZi5e8VufbnrFbb0KQOvXqDXXPCeLTNMuniXR4lGCg5Ke0ZBam36KbxTfycMRfFQ+bzEyNyGnEbLVR3wx1eGP4SNZM
# DATA 9JQBy2CY1COtApUZ03NZY5kmsE1Fq0yellUITPqzaYnkTp0+CDUL2g4qp98c7O3Udxz23h7Nd0D7Gwm0L6qy84yJUHkHcLZBdhWA
# DATA 2iI0TDoY6Ai24QuVImxWoXmm9KkvBK0g//eKNY0KRK9XrWi0QpW7Vs9oB/Jaax91RmGLbyGIK+NgWDIKOoyyFulIAayCnWKnuLSs
# DATA 2i1+Z1S/91YSYd0GuxQ5ikiXoFEfPQKG4ei/nOditcMoD3doAolZYLhu2UWxagqRqfCTqoMMvIVLQZ48gKFpqRVRNajFZNfO9wOs
# DATA WSHnhO8KORfaXbOoQrnj9QvTJ4RjVC/LKA1SHCfD9mxrtYjpU3npCWcRt2QY3X7H3PKxtmnM6r+c3wdYCVILdHr6HObJUYP8wh4v
# DATA mYzNqh/lUYlPYgUCi2CbM0ovW1evLw13p6UcRMCtDx0eSzvon06/OP3D6ddnPzv9EqI/p78/+xWL+kA96Ges4fMZ/QZ1oV+viget
# DATA PHz6p7NfQW7oZ6d/Pvvs9PPT39GPv2QNoq9KHn364vSrMj3xJZL2+J6v6R56h0gLbRQTotTxls/pDXSjExR6/hH1D8FfxuvEPJoo
# DATA tbBlSRYEcUkGWrU7NQmPoL+s6Zxl4V/Zq3HuCZM251SmaTTeqiH0+igQVgOLMtzpCFnoWg0JN60ktK5drk9NiDcEjOKZufEjdWG9
# DATA ptAwyobpt6K5iQRfsZqQiBozXpBYkaXo87LrCO3SYleuJnTfE+F1CIGX54teaFpeIvgR9tBOPNkJXvHejckCpkYIkRrxGHzvoPTA
# DATA GgFzeACWBWqzS4DPY9n0kSB8OGE9RgnWMfgSsUaQxBbFg7ab5GYQs6afPSvpoO1FcKJBztNfxNNrnaBLOviXI3R2U879Wnz7Tq79
# DATA Yp79+h27mOVqDWQbXW+ut1yHUFBWMpBoUQLpap7niLhhs6be/KfzuzBl50NOLCeiGxAKMBH/zvomWAJjtRW1JZTfMgmmVLrUlFtK
# DATA a5IXmaHJjIaw6Xwn2SDgqzkO8qMeKKVhQqNd5vQjWe7XC1tIhsnkWMTIKAAloVSVkUReiqByyfL0MWR+4qFIF+NFZIjegzmKHXHE
# DATA Ixp61KseihrKCQ0U2DOIPsgbDBLUnQ6IOvUgpx7k1IOuUT1oN5+yo6j5+Zj3hsH7ZbD700J3px3ktIOcdpDTDnLaQU47yGkHOe0g
# DATA px3ktIOcdpDTDnLaQU47yGkHOe0gpx3ktIOcdpDTDnLaQU47yGkHOe0gpx3ktIOcdpDTDnputIPC6rA69C+pHVTr1PvN6gukHbS6
# DATA 7ryTftCRKTLvIsxrzQya4WBY3aQ1c+9OP0qA/0XYx5eCKGGfNpM0ML1BraYUhnK3t6qNc263dH4obY/u8ei3cq1Lf6v0b7f5fbo+
# DATA rnWrdK3l+bUGXWuV292y3/BHje67PgSL2p1RuzGp1ZvlRnPUWpeThr8p40rA6PZRzoAafg2ZoTdMyjWveiwSPVuqMRz2uq31EknV
# DATA FfOkPDf96qjVqL6LUje6zeNGddKoNsqNKn0qShB1g3avtS5p/+JqQGLzWg1Iuo+lBkTF6LfreTWgWrveaXRtNSC/2ug0Bzk1IL/T
# DATA rLeCTA2oNxw0BgOjBtSst3udMFMDGg77w07/utWAFChZH/jQZS1gLeWJsHGtvB2FeHQz3E52b1H4x0yU1k2KdBgNc91So9Jg/R+f
# DATA 9X9W16Na+UxpcGMN04JduCBU40FSPsLUGHoW1UF4VLLW3u3Pnt+dPSp9q15ttls9Dvvtlzan1L1gUjrL6SzsX1SVSGNeRA9XIJW1
# DATA Ird5cVwthUtMuJzSD5PwYBAkDzdrD2U1XLKzvhlzFGCv2BBjJ6ck5JSEnJKQUxJySkJOScgpCTklIack5JSEnJKQUxJ6aZWElNLP
# DATA h9axruw8d/4cV1GGR3SD5JQ31ZFWF8KOAHQjqPP0JxUW83k9njAB+sohbz7ehqUkYasKcFAlnqrja5qQNn9QTPqoTOT0SQt3xtmd
# DATA cc4dtXFHnd1R50sedd5IPng9R6Dfipjrgs/ScgiyeHpWH4V+3ug2boKPWzkXmA7Zq6IMRyn3+pPzKJrNs2bAyq4YkubOWm7upk3S
# DATA XKtV8zTNzS1U1+z8QOmiRi++cEewrGFRlnsygmv90J2YB1ObQrrFyz0f0Nin5IXYTu7cjhVJ4JonWlxd5Fu82948CR8yV+S5jzX5
# DATA RTYMmADQMH1y/tnbUpodiKrf1PYJk/Vgsi8uS/W7YZAuQBqNg7X9IMkIqh/MhZKPRpI4nssNcqwZtD7BEcieEY86IZ9V8X7Izm0c
# DATA HpPRYADEoDpRaXM3VuI0cWKIh5KY4GTF+4AXAAQayQPMt6iI/cidLNHQ1BDRPEdfDTGt3LF9OUfqJQuc8caR6wAH7MHhaPw5+AMJ
# DATA sZHNcuOnNDtbpLNQ+A+ZMTuYLoZwxAnmUpIgdJEG0XCIK4se86lH8NOUGMvurMN6ioSAijDfmeD6m3LO19FbO/hqwVeHV18KvHpR
# DATA butnTNnD69rZAux2buv75I0YNDKAZBybZlQUrKOQbuG4vmmynxeC7+I6aK1X7frKqa3Xcjpdlt46W/TXcEwQhcI+IZRF2eYyUmuG
# DATA P0uCNCKoyUtB9LqK95rwBtEsSchqwmAKiPIRSISE7iWFc2OZUVFwZHMDjCLUFWniZ8JwMWEeAnUP6Q1aMeRihvMDTcRiWJ1MOPzl
# DATA YjzJ1YwDQw4MFcZUF81z0bz82LkRRT1jQkPWA4ZwcTweC89+UbBb9ZMgzSj8Kt5botPNKGkdPV+Oy2+WxP1wADVuoaKLk08XocRy
# DATA nkaf+35kRJ2NGu+cPKjWBJxEc5GaFk/qMZcL52DBnfwoWByR1/yA3LBWCyxxAgJLZLlHyTtgwAiGQwTFOFSShTyNn357Cn8/F/3a
# DATA hVKLCCe9cAAStEHYS8gjiyoyu1AmAcQOpa1S1uL9M3pGkQMOyBQQB2VOQQUNUo0uwByHeE0iwVJFPk0YYDAOe0FS8d4BfkI2yUip
# DATA cgMlBDYIMMBAEqE3FuK1ERPjrSMy5I+pxVooIdkUqtefUsNHQ/C8TUKs/UX9rWLkI2a1ZuOZzhHB4SiyKfJHEOWIh0PviFyWLqLs
# DATA k/TGC6rUfgDGRrZjyKsHJ8FSAlM6n6oNUx3W4epjP0DJqJxTvaTCwI34ErNwHypaQ1BhJnyyQBmuMeecsMYc9sN6I16PMhBujDqr
# DATA UrOnEd8CmnDWB8+IqkE4ZXoWwZiYCh9BmYTpn6Ix/VzScSguQCa20w+SZMnMjfepzgKO26mERGFexOO0js9xwJR8WSW9F0ZcKokT
# DATA K/ZLhOSO4nhghdvlrTF1NPKGQ+lr+Sa8nNg3+vKSWR9pjHn1wmLfyNtVi30LLo+kgyv+wmgK4fhwcA2i369B817RhaqtI9eg8f1R
# DATA gYX0Wt7E4t7voGvIGEN+TbblpKKYc7Vv41NAHxmVRKwQzYIo8R4iWhyslu46FcW/GVMdS1wmDpLBEWLrtrzM/6tkZL5mUReow3zh
# DATA nX55+q9nn539alVP5l/ovt+f/lYkX/guVn6BKszXp3+kj5+zlsyXJc/oy3x5+ofTzyFX8yV+KuunvvTo6+c6KbqNXvjzs18ocRnK
# DATA x9nfe6wx81to00CFxonKvAAyjVOt2bUSi5uFMSSgleeeC8H063q+JnGPI962DSenRMOYu5fphTPlLuP4KHvaFS6mg60qM/f5luzN
# DATA TmMmN5szI8NNq8ystsv1acxwAc1d3wORONX1eFi8bwDuZyPohf2+8yRYXqW0DPWBlDB2IgTmNNMAGuOZGBrCictsb6orV5Uxg9Ag
# DATA IhjPJ/YE6hB8xVMguY8eeWwX3ge8PUDCtkfYH7luU7loH4KjXTN9o82m4Zw5zbH3g3x4uqIhs83yNuOUlT70rPRjtmXfqcc4l/5U
# DATA Ll3LyVzKk78cMdmb8+LX4MR38uE7uvDr9uBii8ViZ9smn2GPuQ5JmWJBM2UZwzmR5ZxqMwyUxAzCb0w3gEjXlJo0ldVaFMPoZ4hb
# DATA hfTEcZSwXAwaS8vKUMmDFBdxZNwoCmM1VBzrBURklkBbHNuVFI9kmxmmCfSxN5aI21ES8nkAqXa91U3F1sn7gwqBv5+rR3II/89V
# DATA kliYIS8zEiZOLMaJxTixmGsUiznHZ+wmCX8usr1ReH4pneqnAudOH8bpwzh9GKcP4/RhnD6M04dx+jBOH8bpwzh9GKcP4/RhnD6M
# DATA 04dx+jBOH8bpwzh9GKcP4/RhnD6M04dx+jBOH8bpwzh9GKcP89zow7TajV6jekl9mOFw6A+GL5A+THHNeSd1GLta6lWv1myP6u36
# DATA sd9tfJ++52uk1263G4PV6mz6Xq1TpQptH/uN1vfpe/45ss1OT+mycFtKW0nDLUWHxc/xSjS6+TZuNAoZ6YXddjFB369fNsFBteu3
# DATA WysJdvyrzWG9UbvaHDbEdK4uh3ajUFteQR1ajXLBBDe0stUoV5JDu1GuJId2o1xJDu1GqUviV9dTLpjg+T3lSnJoN8qV5NBulCvJ
# DATA Ya5Rmo2r7SkXTPD8nnIlOcw1ylXkMNcoV5HDpm/15W6+lWv1QorqQqJqv+j8W2G9IMXV6jaCxlqxtHWiY81m3RIdk/QTIwlmgRSd
# DATA 6op+mt98ugSana6VQLN78QRyRei2nrIIuyVwET0zwWhaz0zgnqVnFjRajXqY1zMb8v9sPTP62g2HOT2zsDMIeoNMz6zda7WaLaNn
# DATA Nmj1a0En0zPr9BuBf+16ZirqoTY0mJmQBOMJS3KAwope6EVqMz/r8ErlmkX/fMpFHbPvhQRio6AkOSnsRVmTnB2I5EWefOpq3ff8
# DATA bJjpy/pdcvp2mhwfhbstFTV3WZy2Ui2uOtsxE20j+bCzLxP5ldXDWt1aJFb31vx8FEabK++xHAWD+IQXYrDiVvW0zVl12+WABc+K
# DATA zWxuw346PYlVtV3drIFm1+k5EQ2rtgo2yZNl3wmhOSE0J4TmhNCcEJoTQnNCaE4IzQmhOSE0J4TmhNBebiG0x8q6I2q4u0rKDJ+p
# DATA 0CUukrqIo3uoCLldWDfv0sBGNrMH04ruVg+jO/zEYXTr1v5jXOTbDqPh3kk0JXRFOGw5m8evAsR/AFGMyY84nf3HugfN7rLQGguB
# DATA 7DX8bqPbavvd1m3O0v53+Y/KQu8uMOAPafZe92Xgre0fDuLH8o7iK/Z6+4dPmDZzr/fj6if37tK79g+F8g0Xvs1J36odPgkJrCsu
# DATA OCsvov/GCe6pfOzT3Yp9dLYgr6eGvSeSPRjHXfXzT+JousejFdUg9OHQGW6pH2WBdm8vKPWoOYJbvRKhxwzJq9KOo7sb0ew4QsOM
# DATA I9sg70r3oHajN0nZaOaI1zLGlxkBDpCj38+wlWA62BtH+4dSR/nfeVWaJu5qKL5Xq+7nb4ALVvl5HfdW5PQ0GdsTLVlnjn46ZhXH
# DATA rLLKrGIOAzt2FceuckF2lY2k2NfAuvIB6Lg0A8g4Zr4P5uwyxCvPlsjrJtTpGArQVYkEefGQC3OOLJ16KBuR1Pccm+yKIl3NEqRr
# DATA 2XJ0tS1idAxfYPr4gPkHmqIgRqfuycTo9EMrGnEtSeqRQKTNWnLsk95EdP28O2vCBkwI9LwbmWH3w5NwTIPoOff6VXXvlCBw4d7d
# DATA pevYvNHLuUVfWNW6v9IaDeKPUkIP4cBQ7Rl6HQJZhhZH4HuRaoeV5Haj7WESGy+NFwm0fIcipwL+bUGN4HDI9OkkakEgcapofKiI
# DATA S08dujdkMfTOFbaYUf2ezf9DZapTw4x1ozAis2vT2qirWmC8k9rcN4ExJPMlDnQ60LkKOjN04VCnQ53puXjymXH9PWCpIc4kh7gh
# DATA OQrzN6DTCJJNon4SWxR4C0aoiv8uoN417UPdYpX7zjjFrEcpZ6hFSphKrh9PJmHSj7QPZOSahFhpwcaFnbn/uGSzew8kWtVbImYW
# DATA YpcJ3KgRUBLtX3Km2Euxhn9LnXdbhagqPAtL5E8KnCrMoX/MAJC5wgefIZ0Wcjoqf7LcIISDOvNrsaeJ+UInSH3OI0/rDjNQ2k+t
# DATA ADsETdEXoDUl90XbcKAG528wgNt0Vz+G4gZ1l2O++fXs6+Zn2Ihw9/v4sAVdimPWCE9CqDYkgZPYAu9yLYw9H9Kh1dHOTNKBBiWj
# DATA 3cERa1ndUXVp10VBDoh3w5h+LsFgtqZkwbf7//nZ/9UypShmW9WsgmKKqpIMJJkvBYwRvmPPBE0ejSTZCdG0rwzcNeD5ond/MAA1
# DATA Hj0tWkB9dDayfp4osn4ytFfwIMM/8Y6siKIVk4FN6S0V77VgmqkCTgcyKZWf3oIiDF5Sr5KTNSpB+tjJpeq1YD2XqN7G5urN2aLU
# DATA MvCyYHgqyDwY63q+z3oy5CRmJak1PbHmWguwCWAeTUJblG02XvDsmeaXC0H0rICkIvre/WiCuhoSWktHEKti6I1LNR9fZ3HKEL3i
# DATA vQnxRbxmEKX9RYoG4pRkUfIqatn0t4vW7+a6VT1X1ypGfBp65/ig6/QN7O0JvPp//KYOraQB1QkWD6bQMz+BfBDZ1oLqjtpCpvip
# DATA V6MG7SJoIesv/ZDmIBXvfRqyaep9XwxbzBcKUKyTxOcVPYQ3Dr3X7DtwhlDCJTyTVpu8Kt736WvIhkztf2WGfOkq3j5C5Kr5I3K0
# DATA NMmgJBJdxwbODqnjl4XPKdMCA3cg2ReMaSZ1KCs+qYwFcjeMFHGaQEmPY0IoD74H7lKcDEyZtzQwiQRTLUpVkpfRb1hCkbxxpR9F
# DATA QnkKPbLjKKYeoh4OZOR5PgaP1oUGj79eRLzyqZ23bgSpYLJf8nEwbDZAxkAaGMl0CNXupeNoRvXJnYPHFgid8fSmx/ymOiIIBlV4
# DATA dWFi5aHJOwrn0nRchVhITONJiAtHi5AHDjwdTWWiQuPS/EqGj+t3fq+zX4ImUmRM2wyLEtaYn8QyIEvVYjRORUJTiJLDKCHvdoJU
# DATA tB0zjW1kGH5puo6un6ieT1iQWZ3xThqacFqRRutjNbmjtPHEJMZCLs8dMFKw7IQML8CsxcrNwxVZNrbhirkilXWPOpha4NVEwuK/
# DATA BSpa8JW624g7njRK5Tytp29CyCWbbbmQiwu5rFFQcFGWb36UZWMA5blSVMgdFVj1lGNba8EbR3MccWYmFJbEhIql8iYcgske5PMk
# DATA XLHPWoLheeYqP08/yTr4IauSfPTl3h0aSIv9TR99zx2v68hZPutcvlwIxjIcFuUkVo6kS//tx7AOedty2tdZUSyPWdzNJrPn9lgj
# DATA zGE9x1+4PGolZuTfe8CY3JgIRJCD6dKsWn0/PoEc8lLZzqseX1ggOkWo6lXvdbo/pMEUYAggJEPCr2ISFk3Y4Kbpicwe5tho5/HS
# DATA MfPvR0rRVWtTQYw2IGwGfVxwlxHw6sWPwhW9qLy1vBWxYCYHIKk6Fv05FVKa/WVYcrJ1LmPW47ZVLv+ZZSn/FyQnz37tQZHy9Hen
# DATA X51+vqpwWbjzz5ngJe4veWc/o2tf0n+/Pv3KO/vl2c9Pv8ATuPdL3P4HkcCk278+/d3Zf4N4pUcfPqPb/ii3Oh3LFwCyeSnH/RN1
# DATA ANGM9Sg0T855JKh4slveSxcyYZUN+axbKw9yB4bPYGfCEYGpTKOGmLByh0OcDEsLI948v0XF8jWhAROpDCdhmYdw0ulvWsCy0CTX
# DATA p14JHHBsDffK8FgFXX4qPqFM0DzxgTJJmOAUEbErFbTk3RKjIOV4DaR/VKBcIRgnarlrC165vOV94NIjwSpGO7rEw+YAATYtEGTG
# DATA LAHab0TDYdTHhnxsW5YdN6HWANe3TkNKg35OJNy/omi5kw1uhiX53vWsdC13KoQTuHS+/il8vZa3vLiLf0kiNDfk3q/au+/k3C/s
# DATA 22/MtYtZ5qohk7l8Zv3mOkQuc2XElDzIFwzbSqUASHYym4srnCUYeqBTNwp6ES/8zVPdavTE0REWWB6SGaQyjyc7VsvcmG6LZzYe
# DATA eByRQWL5SxT+UjD+JbtKXKIajSYgpg2U/zEN9TjDhjUQJe2oc8/bXldkJZUllXNgQRaEOJdMkYJUUIeoAKx8puVZmJQZ1VELLCY8
# DATA yh5aMAE3IstlAmwbYYPTwHQamE4D81o0MHd2MDvNZC6Ah28O2l8G2V8RsHfimE4c04ljOnFMJ47pxDGdOKYTx3TimE4c04ljOnFM
# DATA J47pxDGdOKYTx3TimE4c04ljOnFMJ47pxDGdOKYTx3TimE4c04ljOnHM50Yc02/VQ9bcuqQ4ZjfsvkDimLmV552UMS2pt1ozU1ms
# DATA 51XF2oUKr8vvUuN5ybJGp1Vtr6lwyG62/FGjMSk3Gl6tMxKpM0t4rKhGlgmP1VdE36pWXguSait5rbY25bXXa3WawUpefZ/y2mld
# DATA VV67Vl7bna15VWJ2a/Pa6HX413xe67Wq55P9Xk1e650rsYF2v9MKait5bVSv0gYa7SuxgUE7GLRW7bXRvUobaLauxAbarU6v3VvJ
# DATA a7Pz9DZgJUepNVrtUatePa61vt8pyOPSgNpvXk7EjsZSLWInw7IlYtdo0bDR2UHEbjBs5kXsGmFjUM1E7JrtVrPdNCJ2/U4/7PUz
# DATA Ebt6t9lp+9cuYoc9VGVZ3dDetWHp11lqdR3GnNn9F9OlKwZd69lSa0uCrpwyn1PZLZba2hZL1XPCLNHVVRkVa9bTDEwU1JSr21xR
# DATA h0NMDQtO8p86/2504aIp2ZTXEWU4MYZGXp1OWc06lb3LKcbJioFaxF3bBCa0V4wXbBSbs1pgCzZdtRinL+f05Zy+nNOXc/pyTl/O
# DATA 6cs5fTmnL+f05Zy+nNOXc/pyRl+O2RuVlBzHPKnQ35WvfHiPvt7Wv4rQHIPNj195Ux3/G5iTkDisx0pmrMnWD6PxHqfOymrCn5lW
# DATA Pqb/Te/PcZskq35QAmzqG4vD6HQHNOH2+ATPmsRvF1PhZKxHU/YIRu7M8SC6g/abD9q7A/bf4AP2F2U/fG4O3meBre1siEzyxqdZ
# DATA p+ShCFmAYHlE37dxIT7bc/ov2InV89h3skDldXAjFlgIrpgYscjjcA4r4n0l0MNkCFSr1IdSTsxQC72/QDSGdzB4RwuIgvVC1gYL
# DATA LNZv8B7QZB1+2nuLrsYgudfsh0ITxRINil2B7DbWBM5yopxNXZE3oPr5TDnOoffEIPA0bC58NJNphWKZLrIebmVSKnQ5RK9t8Qtm
# DATA 3X4Qk6cbqdPqsvlVk2+/F4Bu0dD0J+FJkOBAvSIUPQnGcjQ/UAbqjVEQ1kngAHoUJEJMIZnPn4eeB0yS+oPFHEUyh6CLHOWredS1
# DATA bFQbptISrGLDAwQ2YXj4MggDQ6UepMzSoIi1Apan4dPq0XxL9t6G6s0FModRxGTMItLQhgQCzJQaP0iUgEE8TpUeo1HT4WSSh94J
# DATA RiHOL07bb8nk+/KaNZX4Ep1Yt1NxGNlh5CJGLliVo6VytFSXQccb0fi10VV9L+I+wCAhUERPmsGGauyhxV11w5yINyEOLMEdFsEB
# DATA ekxC1BxYKrfLA+vHzOhkLmQKt43qeRLB9aoA2R1UgiXqBMleE2DiSxwSwsvPybB+3mTYXMgy3FyfYcmjynKtmOXq5jxzaMw2XZjW
# DATA Hr/4tkSm9s+t5rwKs/6e5dlfm+fmZbOsA2Z0w7vrY27n5DhLwGTaumTV9dpsW7lW5qMz3czleaMg8muLaDywPBpGixdXF/ldccPi
# DATA 3YMZH73hBWw9lzLCyTx68SkRxQ4lxR/RQyH0uO57w/CEQ9ocOJ6biCp4sNYQyR8lTFRn/P80PNaaV4YC7IdqXNdDIQTXAsiiY/8s
# DATA A/KK9zeEFAY876GR0RpmCfYPsDNIWNe0RqaEsmUg5c5CJZI3M/TAlI6mGaIDF803Tdm+wSDc9q4OhDsQvhKoXkFbDoc7HL4NVj8/
# DATA tLHK2eluwDEw9AWbBR5yO+SrTC88zlydoigtZSym7GoMwSn4OrG3Cl4Hic+EshPuVQUR0eeGIoiSLiKRmZHDIJs4Vy+tnpy9lDs2
# DATA KPB7MAo9iyDvPHD6ybvoJ085hoonJJq6+U4JJ8sUAp+2KCfrsKIV/IOK7fOvoJzVxgVlJD/cLCGp61VEJO/nIvcIaZPJQJQ2CdFM
# DATA BcHUJDyiGjPxWY7DiiQW/WeIubNinyWLTPlGum06j2jCLCsQPFeueK8HSbIEKWs8zYfHk4A1Gxm1zpOlihIzKSv2QCaSMcTM46mO
# DATA k6vJg91Js9Uf3UWy1SWzB1K8/Jbim/rVLIp0gTf7cscMoHFqZiJPpRWamfIFm/nNzc2sO4VqZhP0z5ZkZK8Fjxi6od/BEAuQE4gm
# DATA a0KIXa9ypJZkvXABCFM0L71I4uk4PhkvhRI6YWZjDK7wRWaph9qcN/BhgByZUfGpmnB70W6sEXOjzAXb8YMtYsbZeKV7rEiPKIrk
# DATA JIQWK7mc6UCRgXNLaiWwrJ8OooBmgRMGqMNwviR/ukAdRyp4FeierOTGzGSeF13Iu2b6aKlZwiHn+wgzUo65cQQMC4SRCK49dd/c
# DATA VtAba9dLj8EPdh6DyWDndIuo64belLW304fLlfFXa9tIswLVCNE0g4xROInSGXNfe+/wiBlwlGAcJEeglQYz4zTVOvUncSLjq/QV
# DATA GVyHASSSERa4kn65vlTP/7D6/Z2HVeW7CF+BXh9FDZSjGgRawdp0SVn3xnAZa7AoOBTRFj4dB3IcNKXSt46Opgj1yERUI0wEVpga
# DATA HKAzmSXMV0+jrjQz5+Mq+t4OBXshhtY3LjS0alp3AJNBEpygg/DuhHE0tBaqVXBN36HQQxhgWyhVDmjvBe/YeAYzGm4sDXn6i3nF
# DATA 45CfWctW2wP6STBDnfORUL2fQkfInq5dt5bwUi16swLeTxWh/ebHFDMJzH5I3j7qp3kJzC/OPjv9/PSPp1+e/ZI+/wx6lpCt/CP9
# DATA +Rl0LM8+0xfXyWJ+ffoH+v8Xp1+d/QPLXZ79HYti/lEkMTnp39GVX7J+5lesnOmd/eLs7yGgefYLVsektE//cPaPlMQv6O+v6Z2U
# DATA Am76Gf3we/qZ7vlXesmXp386+5WTyXwhAqXYlobhSg2LyvI46fRAYlHswno0PSjx9yNsdkcUtQ/JOiXUchxw5CowUwQTcw08ROH6
# DATA o4r35qPZGPCFBlM0FnKtAE3GDrxVP/P1Mfkv6YnIn1PQtGOoesy4aQXNlUa5Pg1NNkpzF7YW8pq6igCuKG6SaUexuf0Bf/VA2rUY
# DATA gyTsKgU0o1Syguih7GwMceY3gH7QMpw79cxd2u4alDN5lZRXy6MJprpIzRiAGp7mIR9R68OO+Vi/924YpAu1fEs1toAoFKsroOVo
# DATA rDSx55R1hrx5NA5VyDrheDkBpMFivCqnuZtJbkY6xb72rBQ1dyuHk9R0uOA6cIHW2rwMHHgpllNvDApcPRLYCQhcCAfcHAwQuyzU
# DATA gi23+bz1qevQ4SwUnwuNMDVrF5rMFMU3NUNxVjnHCGKMlR6nfZCGa4uXng3zXybAp9+GypBYjpavTB+G8z7i3rvKcWYe30IMlLk0
# DATA c/8TwQkD7MsDaxQYaii/nqTIJ2tyeIAXvilv8aCs4vjo52nK+8g83sMlWEQHFckrobgSj1JqnbxRgsNWgVlGc9KbTnrTSW9ei/Tm
# DATA Tr5mpynQRUDzTU4BLjMDuKoJgJPedNKbTnrTSW866U0nvemkN530ppPedNKbTnrTSW866U0nvemkN530ppPedNKbTnrTSW866U0n
# DATA vemkN530ppPedNKbTnrTSW8+N9Kb9WZj0PIvK73ZGraHnRdIerOw+LyT+CalHpFb9PpCM9bluuwvRd2wm1Ws3xAeKv7Fb+X1C7uD
# DATA YdhZrWVoAvr1Uc1vflrueM2a59e8WrXLf+rNcqfhET4ud+vlZrndLdf8lud3y23fq7XpSz3fGK1Op9kN5R35PPsNP8szvS/Lc8vP
# DATA sizKopZhNOutcFXKst31as32qNMZl2tVyl770y5ltlUv+/RDq1Ou1TrldrnZLNca3YK11MJ+WCtoHvZawTDw12keNtYVpSG576sc
# DATA ty0RxoZVlLyNDzr9fm+NImOt49X9zqedVrlBJal3vSqVqePV/OqnZWqLeoNKWPMK0opB2G601uat2WlneaOErWruWpZRzatF1hr9
# DATA RusSSo3c9bRSo/RiS6mR8tLv7qLUmLsCpUY/7IQDS6kxaA3ag0ypsT3wB4Gl1Fhr9jv1a1dqxN728jZIQw7XinEJNjYPaSRjixKi
# DATA lMNaYUbc6Hzbw78ENTyGG1kS2t9aS4zyK8PJHaP+vpW/tXMJThGEwnbMv4q7eQ6ioemhBcBzoVDV7hcTVpTwVyYKWaiTJtUJ/VuX
# DATA f3OrVY2mkY1sN7+9VuFRwCKVWeZ82XKptYC1XsJxo1Tjucag8eR6K5BK8e3m2zmdQtPwLLYwGXI6kE4H0ulAOh1IpwPpdCCdDqTT
# DATA gXQ6kE4H0ulAOh1IpwM5DNC579bKoqcom44h/khoRks+PtDn3U9CFc9kucc9JReJC3hCkoKpvoWNfns1lmTsT0T7MZeImqtaqciV
# DATA 85MRElmQJ6vj9HLU3ptFYT/UpxFxRg7xwx7aI68DmZ28cafD3enwnU+HF49ouYPi7qD4dt7t5+YA+YPokXShEvmn6RJL/pEcsrSF
# DATA b8yRR4s0FV1mLIc68ezD1VPPOArKI686Oz1EKnIyMw3G4QXpsw2rpYQeuYvTzfEEoVH7nLdjzt6FOZt3lLAp4sPm+zBe4rYf0d8t
# DATA nNnkFOcif/i+fHwR+LJNHVyQJPK1zSSRqjaFIPI1nOIc4lg3nFLGB4nNMh4hdzIVnAfH6XzostKUZwkCz3E0lBPM8ZxVIFJ2TQhB
# DATA IRlvGJIdjQGIaMISy8FjLolWRHka7szLVsnrO1bJm5oTlHyyrpDXgjF4BZirl7NLnYkvmDPXsoTDtKLeENFleho1xQskPK+D5hy5
# DATA ZvyhLkjoL5KT+UhsehUVo/vBBevlR5vrRXqUspTFgJFJZiPTIKE5qTelOa2HcYaFQUHdigUJ0Axk4j9ANGxS4VQUykBIkLKOCH2e
# DATA Ybw/Xmpw8wxt5L/uaCPvxwvmsPjJ4iirD802PdPs0/FkiE0jkGmgQWCG6RU6BKsZKRmjAUENcmZ9qrjxKF7gxFvF+xATAuZWYKYE
# DATA wXVH4+CnhqjjKdlns6HwgvXz/hbuWT2oSg3R/Nqb6UtSQ+8n8TFsgMpMs5uj0EjH8iY5Mppg0QcLx/2pt5iiuHqEAUEwC6JClmkM
# DATA 5n1QRfPi8jPsNx/s2G/YqBVziyVZy4wMk3gB9vEFmCrGAh4SPiOLeD9UsQYDPbKAaTmSoZRhmU3EG4i50HhdrI+bpbJ9WRgaMpjt
# DATA JuFuEr7zJNzNuL/hM+6Nk+nnmrKN97GYHS2iysq7Wu7doQ5dbGG9/xLFNdvqOrKV0tocKheCMX8r0p+t7IsUg+nH2DkkL1tO+zon
# DATA 6qTxvR+sbKvUk/xVdjnrMf7Cpcn593FO2QviE6z1woxjAzJPmsDr+EL2EB+dZnfznPLWvUh0TjsS23pmS5WYbw44mA1UW4Daf/7m
# DATA nzSM4FeOfKGyEwTpzcPxmKcuSmhCGL2+B/yZekeCsoI5q0UMwMJGM5bRYtLTzRV4yWg5H00UmmXAynODo0h+FuTHZGSYNoPUzOL8
# DATA 8njPI0i6FDVyiWorCTPCOcMGqFegRWYok644CZIVTt18g7KokQGOrFj1EtJqWck41OZQ286obcXe3NqJWzu5BGLbCA6vk3yXBZqG
# DATA ikefydxR17wQn+PgffaE8NuAAM75efZay8rSiWBFxpaD3LXcmoYs9dPlt2j85bPffMXb60/OE7rXj5rhzFwwKwxyQKQoGV/LC93b
# DATA kvHVSm3z+ovaUGBnVi7tklvzsMludsXkt3uV2VUbL+j3dzX/7zye50xi79vnZdskYrKdXTmnmqtWvutbs63gq1kwk12pvMolJh/y
# DATA Fg/TFVJLIgoWdu+OnAlWeVbbk+2gWnZJxp9IpKpm5LsViL0tSTyl+JNgK5bSyoYAm5X6h6nZX4LOZ8DtuxJMNUzNLDl8MorGYTZO
# DATA RGCrnWOvTsKUt2alg3pzmJE3Mz2wWuEExJWNK7L1jaBuwQT0TitvoKT6zGiguYMxpFpjD5VqMaH7sT04S4f5pPvBFNzBMypAhHOK
# DATA QTLjhV6OHEOKHOHKk1EoAD4buFAyEE3zuMYLWwQ6Kp4Ss0MJDdF0upjR0KP4g/Pk0re53l8W9GyJcPEcnecQtg7Xb1iD64uzn4ve
# DATA FZSzvj79VyXNBXEuaHF9vqrA9S9025cQ6BJprdN/s9KhTyyw9Qe6R4ts/ensV6f/26h0nX5ON37J7/rd2X9jhS6cdPBOf3v6xem/
# DATA kdEEYye49ULgfwb31tYNSAUmMeRdJxgn2N4MjmGl1hT05DQkMXsfjYxTYf0+Yd5wWbrQtNslpRt6hM4+CnoYp2S2LmzYbDMgO++F
# DATA mCFsE9v6iO4yGXJSWznon40MN622VWiV69PaErVvo//EW7Ktt1p3/iSl5tY35g3sKiW2AhG20uIKaoFQCuPktc5priuX1no/INCJ
# DATA nynXzWqpWq2y16AKoCGq4r1PDsSgHlaw4EnXKJhhLVjv/J8HvUNkUuSoUyNCgeYKH5EjwNmCoobWuea2GabkO8+zEs86twBON8u5
# DATA 96t271oz6+Je/eUI5t2gR79qh76TP9/Znd+INxdrzBXdjtE9T33oOjSycgVniZ9UabbbxaRJd5CqRbMBFs16QOYBdhKXqKARJH2o
# DATA 00RUhHEELanpQL92GERjxCv7AbSKWFsoXyx428BU9IQcnF5gjqbpDEVCiJR6yK5qWVnKzBmQyvso/6zSxFvRR2RzCK/QRT5TzqfN
# DATA Ob4xxQofz2EXrBA1CyQAGw9YMktgQWrOilOJHiwJvD1CpCwaBOokeyjAMEyxDzFKR1jHDBDV6IvuCsoVDbEBsT8KJ4HHO99ZhWvG
# DATA vshJaTkpLSeldY1SWuf6oJ2mOjvC55ubBVxmEnAFcwAnneWks5x0lpPOctJZTjrLSWc56SwnneWks5x0lpPOctJZTjrLSWc56Swn
# DATA neWks5x0lpPOctJZTjrLSWc56SwnneWks5x0lpPOem6ks/xGo9q8tHRWY9getl8g6azcqvNOwllcsZyXLlecSDNVazk6ilatk6/w
# DATA ere7ucar9W5jVcip67MklUrKEpdqVzvdbm+duFRdEulHCVNQqZe1LG2pOueTD8x18mpSg2693Vr3fLO50/PdXrfVW/d8p7HL852w
# DATA 1w5qxUqY+I265/utMhl2s8vm7U/qtWa55tc8vlaWa+VarV6uNdrldturdWp20rxhtCDP1Rl0Bt11NchyYQXLb3e9Rr1GBo9Xe9VR
# DATA t1pIztTdSnLdS0hgcRfSEljSGy0JrHqr1Wv7l5HAqobdMLAksHxKqJ1JYPmD6qCRSWD5nVat1b1+CSyaCZXp950m7b5PvjIft8p5
# DATA GvF4OkWPD8gZ3SeN4RT41AXWCSQ6tLIuEW8xflwImVg+YOXuoAD7DRTvKCiePaC9dnEeuG7Op6OEHY4Syuog4oRrFtta+ULkFwJk
# DATA jujZEx8F5LInjBtcs2JXlOFaG/HRhpqPMGwS7TLBY5UdxI2t6Rd/P6ee8i9qoTgcV8xtPdn8vPHT57xmwxRus6yXMfCd5Li2Ge/m
# DATA aX3BmNfZ5GJ87uSSs+B0vpzOl9P5cjpfTufL6Xw5nS+n8+V0vpzOl9P5cjpfL5nOF2xBnZAPB4e26tccS6ZcESjdXbH1eJH0QxgI
# DATA W9VhNGSQqTrmvWYVgGc+gljBm0kSI49vKOSF7kWQh8bo5EjGZPPauwUwbc0JGMKWMLkoifoXtjVyO+yL5phJhL7TUPHxK4xrBJ57
# DATA b2VH/wlHL9M1Y8H+4RPG6I+z3GCr5TCaUnUoVTOmEVW8D8dW8q9j8KHuipBqCecYJ4GcoeJWx1t72KNM80t+kZU/RahLQw1OQr0X
# DATA G3zqneDMokKf9BtnkMyaax+ndsr6R/rl1W24g9uQ2icr192sZPuPc5kRMiqTB03SqN6E04DIh6D+wycGzH/8ikm8grzRW82FWzRW
# DATA QYWNrlFvz45B3pYbdW3w2aNieVVxjbFt7S9cznWNt1syNJnD6ykhxstSZ3uCofvzZExTvr/9W/mKzYD0df8735Hv9CjV6cevvMkS
# DATA D6/sP96AvBXopqEwnT9gxL4njeoo7h2bwqXYFByLwjebReGi7PbPlF3BBGClRELWZzG5zwOY2733NA03l5QPsi5AbRltLsgb+ux+
# DATA xjwgucRD2x58wP2Wt3lhUWjjU7nqELBg9b3sqdvIqeYh5KOxGwnujRKTokKgXr2d3P65I5t4AQ5X83+vWDkhT4px1boJRa6RtaoJ
# DATA F2XJ+iiJFHSLpqzVSNgNYMawZBkeEGYuS4GAT0BkNlkIh8OS49QlQ6AvxqiMhw0FXjIVRnuL0wMcBwEj+ng4Z3GlJOQwOitwKcEt
# DATA BvoeLwwy3/g0fMQxXsWsca6O0TfjnLxJwYE7B+52AncFphzHmeU4sy6A6jZCx+vi0npbCJvIsNVcXgUR2MwzZZ+bZmy8CZJ7FVnQ
# DATA lauLfkfvxNCM4/o2sKZLpAyXOViWI1inihyPOaLNAghYK2bv9h2EmA4xpsmnA3VBIWr5VpI/HBZXt/24VvJL9U/IKeocbaCUV0E1
# DATA etfb/IlNNi9BbG4xY2v20IoCsM+SDSexx1tJtggPNwR4Q/ewcOeKUPBGMnkTw8pM58XlkceUR+ilFEZaR3G2MARnM+k1JUVh9l+D
# DATA 4+CBDLGKzQwKKzoMim6i6oH53k6meS40Yc0KINJih+QUPxY5TJCeiUTSeKkCoaa7g+FKCLjo6ROc7mLXyZxTVviv4pnmgkckjLzo
# DATA zxdKhWkcTXCRNxqBsAokcax2Ae6uVGelYAjZVMSGydnUQlorHzrF3FKv8JvQoZrzGcs5n3b+m4FQMzfjIKqDqDtBVBuLOIDqAOpW
# DATA 4PmsyV7fy3WSKRzdPJpkokwPZJmUCVBLlgqglM57U9MggmARx3e4uuh3dJVBzL4avJzMFhocUb6w5Wy6NHyQOzK4cnZNbkQJiqwA
# DATA hI4CCKizUr8Pmd8Sg8eaaJ06cbwGqcoeBRgYf1LqQArJ6B8zcGWuMPUEJOdDTkflTvbcmGFps1aR2fjAoj/yOY8rrTvMkGg/tQIZ
# DATA sXMA3hEDo9wXbUOY6JE6lrz5LovHVmQczdctKYdpdMRlf4M/bcGueW1w2UlgAxalZr4JNubaGLurpbNeQoBd18YFBdgfP9mswC4V
# DATA KwrsmMSFWiNdBe2XWon9Q2wZpZIni1S2e7EFTpk7VRHpYg4EZU69Ah1hE0aADRReb0FAVzGmRv2K90bEBKsLJtr1JlHKs0fZ64Lt
# DATA SqwiyptA5Br3Vl4ZFiUGSBDR6xKlz/bU0vYFC7pgBf/nP/xhcw3nrFEqmildk1CIfxFXjfrR3Eje8y+Z+hJz3xKoFi7VeKZP3c/J
# DATA 2hLm8cXh1Xkk+Pz+kA+F09xg0ouOFtB9VKHfkh7uRCpK1B8DAvtM4RsN+DeZsF9FjV7SVifpbrb6XjARUwCVdVZ1Yi2Y4oDBVvb5
# DATA CqsteKrH4RySWLK7yTztsYwHRi8W+lhCWlbUuqZgBkSHIPRH2aHRk5pCbVAwHeTZm99fX8j4ROuMc0+l+HQRLkJdf+9gBodJG02g
# DATA MybmkyDiYA5fUMfNQwhAvyEdktckxHDSzFA5YVT9EEcLuD6pAqcIIXFCc3kKMr0hVBTJVaLRrsT0zNB+wYp8e4vtKSchdVhcofTm
# DATA SXBMfvOEyqAr8wN1lGCkCLIDMcuEMEw4SBUooFFuOmfhOKQFXCLzE+rIUzMyqFF1QqNGynPJCBSP1rJqJi43jxSde0jzX83CDez3
# DATA TOv1w13r9UNW4LOWq3C+MevdajksCY+wH1wOiFBBUuUy4G0y9npDeZ5yrCJDhuFwyDVsjwNBL2XyapqhcXhH7lHmjNFUUF+EwfYn
# DATA spu1UKF5kCB7Fm2QYK5I9RCu1bsL9cSOgy1q1x8NRP1RDP6sAPFSakndEC/Fwpsto0ctEdoKev98+vXZ351+cfq/T/909mvo3p39
# DATA DJJ49N+vT3979iuRxvvd6ednn51+ib+nfzr98uzXq4p6djqslfczVuPDs1+f/RJPnX5FF1lvT6T36O8fPbrli7N/oOf+fPZzyOkh
# DATA B70kPCkb6b2vzn5Bf3+Nn1lx749OWu9FiNaIpdl68zLlfBihl05lWzAUG35oYjPCfA84RohhAKYfRgqyvoHfH+rtJEnYj2YKc6UL
# DATA jEfc2ycxk/VvVdJ7XfJldSAnpmdHaVA7N62jt9om1yelJ6aTrSR+IKYklCfFmzESWWuO4cm1qGXzjuqZOnRBVSETRrxtEk4XTk9v
# DATA hza7ckk9gfU8lvPQgyizxM16BCD06CZ4noexD7Nhicw1PlGiPlrhnHnWRPqXDx2g0aLJBGd0ICZEjW3EiC9kf1tkgIud6llJ7J1f
# DATA CKex5/z8U/p5Lal3Kff+kizA3IhrvwbPvpNjv4hfvxm3LiZZrAFLWu9Zdp3rUNIrFlUvikhINWC6yYJHTG2XiPyv+MSSiGLJ4qys
# DATA sQqTxXE4j2f8TJjygfaY4NJ8FA/SXWTyPkAdyjJWMUdUvYgQ8MZdKv4kwgaTmFAZ9myJo8/Mhd4ZpIsEwmABE4xSJXM8v6TD9kmI
# DATA /sMlWnLLCA+OKAEisMJKddoY0mAscl99BKu1nplTw3NqeE4N7xrV8HbxHjvNVXYFuzeK2y8D268CtTtVPKeK51TxnCqeU8VzqnhO
# DATA Fc+p4jlVPKeK51TxnCqeU8VzqnhOFc+p4jlVPKeK51TxnCqeU8VzqnhOFc+p4jlVPKeK51TxnCrec6OK12z5vXr7sqp4w2E3HLxA
# DATA qnjFleedhPFyqm/1rqUaV6/Wjepbrd3O68YN+52uqhvKYESe1SRRz5JoNKpZ2/iitieHp/xuLr12w+/X+ysN5Tdrnu/7I79dPa41
# DATA Gp+WW163Vq7Vm17Xpz/Vcgdfyl1/TcutSvM1fUqtWR01Wp+22167Vm6QHdQa56jOmcRWZOL89toK6FjKfZR5yzjrzawC6rn3fqvR
# DATA 91v16kqW662qV2vWPi1TWRtkLeV2bdJsUN4/LftdfeXSBaj5lxC6416hhe6kg1lCd+1Gvd5o7CB0Nxi28kJ3waDbb2RCd+1Ws9tq
# DATA GqG7Qbtf7VlCd+1avdZo34DQHbpUeTve8Ni9WLcW9eG+F9IoEAUlSbiwmLciFVfnBbNsuSyftMItK0EqXUMrgchCvN9Oa10E/kJO
# DATA 1ePYW5WBk3pGLYGtLboJq65m0sDyvIScSluk69ZvFSgq2q3KrK2tGeP49OpXdZsa3A5WcF1QxEm7OWk3J+3mpN2ctJuTdnPSbk7a
# DATA zUm7OWk3J+3mpN1eMmk3W8xNis0Htu6KkNoAp9xe2f+ufOMlR5blUpJn8TwYy/3oUbfeDeajCs8k9/ji/i2qARxHpfeoINoMHDOL
# DATA Gd++l3vHbflGP6Y8iszjt7Adb69mp/KRHCazEim+s5AMP7ty5EwriMkU0BzpcIeo3SHqdYeoC8d83HFqd5z6oseptxDfXtcxa+kF
# DATA jIPB1y6rrOaY9TMk8rgJ1YWBOp6tLANfvb2jfUVpq7vdlAMYGQG8eiobm9T3TLMgr8UwiZiArqlkGzj2L4tO2GLx/7P3tj2OHFe+
# DATA p1/rU+TMwOgqi2QzSSYf1KrWbbX1NCPJfbvb1t61tEKSTBZTTTIpJlnVZVmAbN25M4Mx1sDuAAtc3N3BYhfYN/tCY4+uZdnSvNgv
# DATA UPUV5pPs+Z8TERnJpyLrubtDdneTyczIeI4TJyL+P16LKvmrhW9lPIUUsxnWUAw4VC35f0p09fMmvuaCibBfXxbhphXhyubx5UEV
# DATA lDaOB0eTrpwSSfVQpturvuc4EAsx9K0YNu0I5qO3kvdwX7WoyIgGPbu4h/ts5fEwxgAvTE70geR3elDZRB/Cx/BTHujQ9lIyS8YF
# DATA 9mlSKx3A6z848qCkiUoWg5cnRpF464XOJbWOz41TM1QhdikIChBmTl8H2Elg9KiQ9HFw5k9wTY7SKdbdeUrFEkxDtogtEQCcBmcF
# DATA Rl5G7eIkmSdrN3dsMQCYbOj90mQY6Y7oXZq9HGCG1GcABrfvDnYHqwQh2llfczqg4fk5WOwgsc6SXW/JOrv1Obdbt4XCXrs8EC+Y
# DATA WwvBi0bfICcJyNSflEW3Ff+gzcdIYYqsZaheu6rQM6LAcRnY1AUFpIsmpy5Rk1oOT91MCXGu/iGrbZoCi0i/PkFa1bDOqu2ZgjTv
# DATA 6dEToVkqcCrNT2VbLMI8q3uUk3QJPWyUmA2VfYYKRh/SSBlKCExqUt5AUejkN/kGY5TMS3BznB+y2KtEOaIs1jF+x0zUYp4DUlRF
# DATA z2gaTwqszM6x0arsOQtNK97b+AA2SBEUWQE4grEm2g+wMLc+1o8AXVGx5m1KUVdH/A0tcdWl2S1iQ0ng3CvwlK/gHWGzrKg6oceY
# DATA JvsRVKxKnmVUJ6wsOvQYVKCoL6uiq1+4GOMXSMDG7pOcpekszWWWZm6cch5T5zE9zUC9fmFKiUGqlBUnSTJklTpuEJk85WAgTWWp
# DATA SGJJ1fOCOCsKMhhBdw7NCOvTTAVjz4onq3eqXfEy4nYUsDfZSlDqjtIm1XIjh4meb8zYTbiAwwE2MIhAtoOCbQIFE4vLNq1W3Wn8
# DATA 3Ex30V9W369VOjlX1efVd2sZz7z5cfMxYln+bclx8V/x66tRLrowBOXyk1FEncmYXYtFHFnUliHWN/zA27dXMiq1Ml1QbsQPIkUg
# DATA oykItsoNjgpkt2Pvb5vqRQ9fpxgvETL2kKRY85BTHSn3EDC2DsO0L1qq2kKnS4NBehEcnCvJv8eHCedfl8apcT73quV87tWaVu49
# DATA 4oUaJJv7WpVJUCwF0HnKcpQijSl3iV94EAFfhM26njqEK0KlF5BbuTa4fYYFqzPMatCSZ29Rn0qxe3PCU9mxTGCyfKvM1bpqI7Dy
# DATA bQpTipfJ2HCKR7MphhyIlg7yEyseMRjWQzWPZleKgmcmYQfY0Ti4AXlX3yLv7qMKTERWIlsfzGXfXLWrVspz2VfgqTSbqPtSFCnN
# DATA U0UpFcQ+aY3Yj96dhIfYyquXBlhvNlsaOE+e2X34lln23ur8ykYDhfBLnoTautaZ9CZzKoQbAXSf0AsPyOYwZjpZuE+o4Q0U2qnL
# DATA qsPDpMskP6+PdWDvoQgFM9MKV8zyiVmVSWmgp1xnTV606IvINnsw27qmVVZnXDYwSsYZx0DeQNN5+AhXlddl5PlNqmFdnVehV63z
# DATA niGqqNgWyC4Emi4pR4zYboyR57qWePuzWPG9mBurvDdsNvKW85uK8HpeHBIZxqsXTyExa3O8/u/jb05+ffzd8ddgbH3jHf/r8e+O
# DATA vzn+78dfM3rr60Vg1/9OP/3L8fdgbJ38PW7xBMl1/G/Hf6Kfvj351ck/FhAOhUlhfUe//dE7+Tv8VKQ7vqHff81v+ub4O3rz1ydf
# DATA MB4MyC5FAPs1ff0jBUg/OWbXs+BSyaB+6DKHNg9I+pA0hg+UmqTGBU5mnSmr30uHQhkWTQW+eIDpXzwUF6S0W7hQezh9Dg4AFEr4
# DATA KXAYeSMqb/fsKI38JBysxXi9gZXxbnhkYuo4XravRXUQVw3yWlIql0fyUrUwWzJ6pKrlIKZ4To7m75faqG9+J1dJLxLmBZehiolo
# DATA 4cvO/EjHywG9Niu6C2d6PYoy0EHGgpgAkqq7LEPl4JLzUvQ22AskMsIMVTCniOH5OcLXkvd23NWzY+rdZHotzimV0gWy1+mVcbU9
# DATA s9jKrgvtdXoqHNrLmQMXbw5o2tfZrIAXYrXlqiyAyzAANhr/txz+r2b0l4q5kAsW9OuGNarL4IAtJB9QU6wNpcx5X5+yAtdAqF5x
# DATA EubT+c5UbY3gLRAsEhKHE/MmHRSnXBacUJzKdbARGewx+3rhD8IGnBSut2gSDgrKkqMBLe7OUHxRl4sRxtqEagivIXczzBNHWJsC
# DATA ZscIzAMKVFwecE5RG4drJh4VKYsZxO6RdTGNR5F2VPHyGULHMjTMloLYLPRisUMMCMpRwhwlzFHCLo8StuGQs9EcaFPT+WqnAWeZ
# DATA BVzEJMCRwhwpzJHCHCnMkcIcKcyRwhwpzJHCHCnMkcIcKcyRwhwpzJHCHCnMkcIcKcyRwhwpzJHCHCnMkcIcKcyRwhwpzJHCHCns
# DATA xpDCau1ql38+Eyms0Qt67WeIFLaw9LwRKszOFz/wqn6zH9Rbc7SpOvWOzWgZbaralBziMpIyqLEipZCyfD+n1DNfdhXfLrx6Lv/N
# DATA O3OhBy3/EkNv1bPAa61c4JKqLHC/WrchYLnAW71mu92bD7wetC489BzorSYsNoGU+fUM9BY0cwFEQRg2qwvNgh73fL95UAsGlabn
# DATA N04hkK2uE40zAMi4sWkAmbTbHIAsCFv1DQBkuSsAkAXdTq+cAcjqnSBqlg2ArNPrVLqRBSALap1W69IBZLqBroVPlfxAU8hy95vR
# DATA US8QBJvQxvJBaN5Y1o/rnFpwZFqPtrEos+SZTZcFSnVlgVRsx0OltGRN2GeDKPfmnEdBLAM8x/MX403yA7ITYFIt8UhWjEdSMmV+
# DATA mWXJQl+w8ILKHT3Xot7bz+ySueg32Z5bxkVrtVp5GhpWmVdTynLlVpgrizXWTv7GOd+DcR86DJnDkDkMmcOQOQyZw5A5DJnDkDkM
# DATA mcOQOQyZw5C9YBgy1AUKpTuIChEvE3X3ygV2uvOnMZndUbr3848KcKgeRHtswRbQ0T7AT3uokndMhebTZbCOJju7n8W9HXlo9zMd
# DATA NLVQmCDhqBOVRmSh7hbVq+7Ywd9hVWd9cGNHord7B13Bh7ceZ8fYuoIT+9ya42AfoX6/lCKOfax5L9JPT1FSWcmDJsaTHdVbQZ9Y
# DATA 0k8JGHVf3hur3fvpj2DY3aH0IfBX6bfdz/jpvfEdPpNBcaIf/4KvUTyWpiaXYJP1d0yG35Fahwk9N/qshlGev6n0nSnvFRJOn/wx
# DATA ys/eYxySyp+/nFD0meBB+REnkn1iy9/5fPXrmPTWieLBzg4ltYg0795m0xaQN5UlFBNKsqkX1JA49SV24+5+llUY67LE3b6PMs7m
# DATA 4mU1SMUSuSo5pMaC3c+yDEPRoThjysb4VUXOY0k3pDN++WV9c2k8I9PkMxXzV+ROnLKj+wocEZpYf4BTd//+xT+pM43A5sUv+7vU
# DATA xVAkFoIv+rtrwsbxSDvshzguycsfi6F/ntWFz1Ud4cmkbpOLVVk9cCdX++9IPdvDDFZXPeuGQiUo51vUZDYSKWEh9HF14FZGF15b
# DATA Z+BmbV49NcEZ0tOe4vK1uwur5mc5MNfPrGsSD6GymrUHlShERSfJzAGXRIvPoMQDmg+ZPlXXQPOYjBW7uUhTsIfxiKaLywLFSho9
# DATA FM1lkmPGOJ2JM+pMOH2J519fYluSzE3QneCVlZy/fj1O5j0cggeRA+Kr+uB0uI9XTZNhMqGZ2VqmzE0UrXh2jnBfBmlmUWPjolEz
# DATA y0RMzsia8XJLRFKleYXtrl/W0sCC2TRyYvQydQsEPKWeZCIfttD7E7LKCuJ6Ei17RN5Y3rKal4wxiwRcT1gP/dlkylJfsXrvmEb+
# DATA kegnJErqw4jYrxH6OE159Dk6op9rOM6EcibUhibUXP/qRLucaJc1/K40vm6CmNfrsxhMrbxslZHyekt0oeymhJFnHCVoaIf9JDdC
# DATA CUJAD2Al7x5EbFB0rKkTylxYwceiJ9Qcw0Hcg+INRLfhfBAJqVEUdTVmbFt+iomoAj4oOW1IqxeWKGk5eMom8JRhIkXHevfq8zog
# DATA yoTdaCKBL59X343dPsLNvs+fVt+pzR3FF+LPzwI6xc69LVXymzAcV+vkZ2WRY1mwV0+L4/OsKBvZMH5Nktl+P2sMnzDsnSU8NC5p
# DATA NiLjkbWosg3TaM8HSczaVh02Dz19gh5W44zF5sYs3wtjk+KwH00vgjJwjvwLtsu/H0fpE4+d7RZaANq4Cu5k0suSceIKT5lnaJsO
# DATA h+HgCeWVlg/k8HDbbABMN6MavWjEZcDibTgF4XVnEy2uS4PUxTAtsma4LZyhsj7fslYt+fY6jfGy74+ZOrPY1D5lW1Gdi6KVQoZY
# DATA PRqBZSF5ydJ0spiQKnpXlE5L3t8wECPq9Efxp7PIKChSJaUJHVgJ0z6mHf2QayLydaoq7gXkZtZNbZuXp9RB3etJTn5AdYdVELVU
# DATA s8GQmkyiNHIVYgtVoUYNEp4s3M4TSEHOmbIq90KWXVTIv0GkJpmc7UpDzoh69/LD8HW14Pp2Lfj1cMB2hJoqRDaLBsYBZ0g6G2MC
# DATA RgkMJ+0jNTfoiM6i7HQuebxSg9xlOfKJYrtRrvWiCCKKmGqRRRGl46gTMxFW1C8nR6xnaCbho+jwInLQHvu2rYDl9VmYDaUKtoLK
# DATA NTEXNQWXpl1D7trQ2StSj5mGdUJQeSijDsnAhqmOHRRenyxC1C9kGauAsvAhVWroQB5gq5jaY3NjoSrPkWsjC8L5NZxfY0O/Rr6m
# DATA ObeGc2uccU1opQvk0jTKVZXN0V9hilM1N96Na2dlrPNuMJNxJceeN3rzMgd2f6uTi/qamfTyrgZ75DRX9KyXcyk7H4mdIfQt6fXE
# DATA NAi7YhfkHBK8q4V+ZhvJ9Do7anvKrvKL6BY+4g39eIVESj1tekb93czzq3J8E8PAhIx7Ml74zB0uDsOnckdZzslFYz6at9p3wptk
# DATA OCVWmW4cVfW0iar+bqJaOTWqfnPjqMq2H0SWP50WN317FjtzxcSvtix6vhW9yprYqVVB48+ScwE8/QNv7zbvUxySiS03svkxGd59
# DATA VaQVsizEsRC7DmaXcnVuTIP7VI7j3pYgsopsfDNW+zCXVjhwxCSiyWDXMrVzCv//iWzTjp6g0sS8h1HSgHRkynAY0vAO2M6YHiUD
# DATA DTMwRQXKZrEaSKnohGqyJZRUs/fXQlpiSE4GRYZZ8o4teksXPMxEaKLwohS8bvyLX8QYUti9MpqlEORPj8j2TYZp5kW1Y9aPBuNT
# DATA Fo7nSjVbPLb9qtkysOS/7Nmixx/gQ1biZwpMtnJJo4ymVvURG5ZL7MWwyi3W4WxCNjGZdDbt8L8xvPBr0AbzDMKT3+DvRdrhfz3+
# DATA inmEfzr+/vj33sl/Pvny+Lvjb0/+Cz35PX1S3EJmHIJYKIFzyB4DEb8CRvHkC7rhdyf/QA99i9u+P/5XCkc/+fvj74FL/IYxiBSk
# DATA Yx4+CzMMU72yiQVXeBBPkKP0TEH5K7nD0UgMFk4ydGeJMFlED6gUhUYAw8oQPKgn1UbPOI46NBtfBzd8qLcx0ADAaDWHNrQmE7rA
# DATA rhpuuFAql4c2VHVE3wbOhibu8C8L92P7itXhPkp6ak/LhaMNOQI5sGGccmV3WMPNiu3CsYZvPB0P0MuE2hkyTLqzQQjyejJlzZ6S
# DATA 9wH6fu67sn1evPiFjfH0rNn/RHGYDbmnTGUbFFwoyTTUa1nhSNAxC0DD06vgaqtlvmVdF87w9DQ4nKEb6c8x0mtu4VkG+BfDU3hl
# DATA g/vFj+0bDe1bjuxXM7BLtZzLA4tZeF0t5zLghHOpxAoASECK8xd3rMTqc47zCQrFpamgcqCt6U3UKYqHN1/LtmIt0Q0racRe0fl8
# DATA 25BIaLysWezSadLhFUcejzUqjvlxXEu6NNcepSb60WySeOGQ8W885EdkNsSdGEvjOZsgZwFET3GwGIF3I3ij1I5qtVZI1gMV53tR
# DATA mCJCbNt1pnDFiJHIXh2h1Mnauirq9uxI6pejFTpaoaMVXhatcMOhZqOpzaaW8VXa+Gcx8S/CwnesQscqdKxCxyp0rELHKnSsQscq
# DATA dKxCxyp0rELHKnSsQscqdKxCxyp0rELHKnSsQscqdKxCxyp0rELHKnSsQscqdKxCxyq8MazCwK/Vgs4ZWYVRt+dHjWeIVTi38Lw1
# DATA qTDwvapfPii2Wp/6jWK14TUC+rtfDSqf1lpexatXvGrjoNXK5VLHb1c7vXmMHYVVX4qxqy2QDeWknwD8WnmAX1D15wh+tWZW1nJs
# DATA LSP4Rc0o7CyCEy0+YDPIBV+ptvLBt6orQzfJzIVeKwdrQg/OFLpdIk3fq9UaB7XWkLrWYq11UGttnNP+Ioyw4XuB3+jXg2AulE7Q
# DATA abc7S1GU22MHpd1o7KA0QQs7WO8GzUb3VOxg2Gv36jnsYJf+7lYs7GC3HjQCgx1sdzq1ds3CDlaCWrN66dhBs00Nwv/7G83X13D7
# DATA xL71FuwibY7Pvc0MlGrq9VZE3U0cFiR+SwGGgVqJqyzQ+rCwuPCCObe7bTTqAsnPu8nc83zYAV5d/thhsnW6cQ4F2nRCpoiRmw/q
# DATA bjhvqFjYwHxk7c0FekRXy17lZd5eWUzJJ60C3yf/pf7YM+71xMG5bC3M58kas2VtktmecMBBBxx0wEEHHHTAQQccdMBBBxx0wEEH
# DATA HHTAQQccfMGAgzbfTZItXgwhpfFRcUR/90fN8suVcoFmluqnQy7CXZmyaczXG3JIhg+6oZG9zL+CS9cZIuDI+//+N69VxrduFI1L
# DATA H9J/I9DWKNy7e+XXPrz1AWup8zk6XqhBIPSjBFHiKQ9FWMIyh28QF699hHuZjhe2U4S4a57CJ37XO/ZRNkmdF6VT+JGjV7x///X/
# DATA i8gspH2nWim/LFdZ3BNdA4LUKDOHEHNnu0872+3OdD/vZ7q3JYXdhLPecy629Ziwd9E0zBMl7z1Ue1vbZSkc7FpPhz87RyMvgwI2
# DATA f5j9ohlgi5IAZyWA5f21+qz+u0ztkoogr+lFRtfmx3A9hl43oR/SQz6j/QBOSFQtlgLqh/Gk5D2Kp+x+0oLvUgFFuHw2luPJqnBz
# DATA x/fDTMpoDNHGpMdnkTPRnDmFm4VyfhLBVA6N3A5soqtXurmmU7BWC3LGkDOG5o2hhR7Vid440ZvTzKibIYbzQOorEy26icFffJK0
# DATA jSLOQ6PdQM0w3h8p8pfSUFP4yAkNCx2IW/RwsyhJpCHwq3CPajwOb8hn+Q7RoYEbcmBrtyzRTNkY/PUYqjPwj2VKNjYPhn0Xotrh
# DATA cF+b4b4oKdAnUUmfcqtZDftit6PIQvPH1ffy9lzuWR7zp2cB3mXlxZbclUdr+Ek6V4W4ch+tgkpXbCsBrjw+TESsKZlBMCaEHItA
# DATA VoZoKVoiETU8ZC+UyDKJeUjj2gG8yL+APMtkmFcvEpUisv2SbLwLIQhDtSMUjfoeG8r6zKk0GjU7WC7svCgAbRbexCbJEmhyTEs5
# DATA YGzAgjJnDD1gCUKfj3915pJ7uHHJPZQD5mKl66J7F7YIOsKQ2QBUHPtK/Ttl0lc0ZnUcxRLKo8NQfCzpI2rfVAQySb2n+YzwGKp9
# DATA UdybDqKpAgtMVFzScTI9f5HlUnZ1ZZb1JluW2U/W0cpUvyRl9hMIECEf2wlFyAZEsTSRXkfRgmb7wsii3KVOHBeTHlkjhqfViw5F
# DATA c0oPblORhMedsrjDJX3I9DdmrphGx6XfnqVH5y+tfJqegeJ6f+Piej8EuJ0XM6ivz3hUaV+09E1joF5vH/7wJ9GRWPvtEApaXj8Z
# DATA SsPC5GDEobFG3cijgpqAFgZUDnhV7IDvxU8FH8fQhKww54Xfzl9o+ZRdWaFlo/CWZfZ4dZnp8Vz1iqIciGtZeYk/AvvwMQxQE0qF
# DATA FTgQRwzLI3fUOMHeOO8el2+P8V3UCUGEDOOeWJ44NuWNZ3x4jsUTRkC7XEC/l8X95pdIZdMSeT9SynUYPqbqJ0W4lPNBkR5gpDmJ
# DATA tSFCfYnHx7vQAo5EkFDAgKrVcP/GM2sEALObh7I41UYKSlf07y6gzSwm5EzFdLWEuXNhTF4EP5sVhHO0OUfbvKPNrlLOx+Z8bGdc
# DATA bFzpk7skwWmZkstMDyMgKjdsTONiu0aowSWR53KeLL33BPY+b7LG8lOT983wTFj9fgroLAvFdFfWpYwadxrqrL4hh+1Qe8sMuIvn
# DATA BWrX3k5neCrgTgLIAHfquwW4W4qN8+WyBseVN4bcyW4euAvxQRhjQkGGSjHn1ZwDUT2QeQ91CAs+u0aZsV/Y1u4dYiGT9xc1yqu9
# DATA fL7PjzyOnqIn6lpP0S9rHqvxY2/T3Uf2M7XyGjfhSkSdNk2xm5YstemzC6mzXXeHfQrF+4Qsz1F0VLIln5Wus3QCcAgdJp7PLS2c
# DATA KFic3rA2pmmSMt2x6kydBcUJ0yseuClo444Xhwb3LeKxV+5+ra7NL1bbzjwGXFKBVStlrndWC6c+aqbhl2pPbidfU6E3rWTYKRSt
# DATA wl4gC/+pdH0jiuNApoqsmj2eTQB6l4XtJGX9VEsgewOI3HNiPGcIOepFos4k7E0thNx7+lrx5G+Pvz/51cmvAZE7/v0iOu6fl+Lf
# DATA 6MvX9NSXJ1+c/AqXPfrna7r4O/77K4Dj6Mq3x1+d/J1Bwn1z/LVSSIfC1xjaqTRkO0zcjTf12TIPPVNnvL8OD0LvjW4sZ7FE9F7t
# DATA K+HZb28SR6MudSD87TCZDLrG+ofnezYW3ylcCeI6GxwxXTeBS1soouw0yBYoVM+Dp6Kn1NC6axFyr0NAg7UmPP5beBKOI5fNCEyn
# DATA cNUcueVFc3kwuT5Fh8kFGZya66u+fhpM7n4okuCXAZTjzVdkO9K/NCaI6wqjORqMA8ptVnQXDpSTPAvZzBmhc5N5lZlOacNGTaaG
# DATA 0kGR5aIrCi/w0fCGfpet7f1ZSI1iGlHf9uM4fVKA9UNP33/wUy8dR4qUgePvlDalCjNjGwiuxekGtLnldXS1ibO0Dd4U7NzyxDj0
# DATA nLMeLsl60Fi6MxsNL4QL8eoMhkuyFzYyF7a0Fq7OWJBKuiwzjKFwMxvaZVDsrGwAaA6LxN1oDA4VmTJmoDY5xLP5FdnSSYbDGbpr
# DATA LOC9gxlEhx0WLCmSUr50InvEn0TsoBDvHzIsVZvtaaSnIuPrvXjCp2jTdGPCHUBaqfLNapgYZcgBWYQT8XOoX3s0V475gAPvCHov
# DATA +YRGNI+T16EMTHrTkvdQx1sOKChY2LwTeMFukbMCGkFmNC2YZIb8gC4OpIP7lMlxR7zHnPaRuGt4L2c0Yo4OTsijdQFEpqoE5apj
# DATA 3jnmnWPeXSLzbsPR60wHu9aZ5Vc+07gIj+pZ5xkOgOcAeA6A5wB4DoDnAHgOgOcAeA6A5wB4DoDnAHgOgOcAeA6A5wB4DoDnAHgO
# DATA gOcAeA6A5wB4DoDnAHgOgOcAeA6A5wB4NwaAV/Gr3Wrl7AC86jMFwFu2Ar0RBc/ixVUyHJ2cRsvyvTGnUBo0c9lVC1qNIJojq1Uq
# DATA VAC1NWQ169WtM7+6WWlX6tWzv7pSP/Orq81Gu9Y9+6ur1TO/ul5pVWuNs7+6Vr62sq41rq2sg9q1lXXdv7ayzrXrVvMqMzzXrrd7
# DATA 9XkzPNeut3v1eTM81663e/W5G1f52so6166vtqxz7fpqyzrXrq+2rO12XQnqV5nhdrve8tXnzXC7XW/56vNmuN2ut3z1uRtX+drK
# DATA 2m7XV1zWdru+4rK22/UVl7Xdrqt+7UpNhdaZX33eDLfb9ZavPm+G2+16y1efu3GVr62s7XZ9xWVtt+srLmu7XV9JWduuh0rZqzYq
# DATA /aBePmgEb9PXvNOh0a4Htc7Sx2q1Bj9WrS8+VoOjo7GNOaYmIBZc3q/ngvSb1WplMSZBOfAqQdCvlIfVwCv3K+W53GgHUdBuLEWy
# DATA N89EU69mNHXx51g09WY5jIJ6nqbut6p+JcjR1Of46qCpt6NWp5fR1INKvV5rG5p62Gr3wnJGU6/5QadSvnSaOjuDi23epG88nbLY
# DATA rrHombe1KQ5r+5l5ILpZilu27KY3ajR4gya2ZzITfXG3Yx1+VnkNHwTbbFtG3dqWsRLoboW6nrUuxaWcloFZdtE1go8l9MNucvhK
# DATA i37En7KnSvHzEr1qCBfYiiXYykJw6/MwC9BTW031/jVZtjK/jpfsPlBrvbqGmWUAtRc083QX5k4U5Je3y6th63ZJrXGHL6tr7ORm
# DATA v7qDqjuouoOqO6i6g6o7qLqDqjuouoOqO6i6g6o7qPoLBlXPLEal3bCza+w7SrX3ULQ/MuGPO0Ks4i6bbeXBEePKRVSkOEy60Z6g
# DATA K+iibLNFo86uichEETbIXiUI6gFfxSxPZNPSPc1G56mxQpyr39AoNSAdEYMLYgphtr2mBB4PFWwk+6UuL0imXYTMhYkvqObcNkop
# DATA DdXRTrlQr+3COMJBlZ3bP/9Q/ffK3l/9Bf6dcDAf3d4vULlanHYuW28RTg9Vgb3PDsJRPBiEr1QK48GMpv3pK9UCJONeCT7/OUeF
# DATA p7EmLh9pPP2j2f5+lMq4yAJk3sN7771isPGdKB7s4A0vz2fPj0p+k2nyb8WvC7T+dZb/yXR450KRAEQAhyb5CELz48exQOX9UkUH
# DATA ic5ZsUQwKojgBTT1ROiQX6jqDDTxppDnm5K5rGuQKAlBskUB6TkTMg1ZuvraOnOKMzjurbBkPzMTDUikzcnT0tNZJd+9g5EFjqs5
# DATA jRyIfagEQMnFlrzhGMtA8JeFvECH06lzOnXb6NTNibk4xTqnWLdE82c1y+KmKNl54wnaKWto5eNkpOzu5SXd9meQxoUw0yrtNgW2
# DATA GIE3G3diFTTmd6zGqsWqmEY7L0mXR2styNGZ+/qVuw8wNFHXoiMu3nAtN/UzGbeVYlpGvoINnDChHhhAoG6wjFNkFf0pC9RLcCm0
# DATA fD0Z8/VU9w7EYqE1pdTmgNjyrCcZ5wllK4pzBG18SkoM41pzCPnIX9Lj6ERPAVETWS/0VOZhGqlWKfVxun+s7CKW28uUbtXQqNP/
# DATA yBhSnjakoFgHvI8oFdN8WKgnKodi1rEoeT/DyLnwSKc/g26x1h9T5krJ40lDbqAVPLAAUMVTW8hRhTOLgoxLKPRJz40+ljErMSLM
# DATA oGJ6lTlLkK7LkXuqi5ccUb06NxaTG9NkrNgGXFeSCavJQf0snY0xQmPLMfScqa51oq7V/0/DJwJXgFXI9gwmX+MjVah6cAkPw6PM
# DATA opIBSGIPX7X3OGJHpo4bg11DyxRjELE95HDdiqfrks3vx9s+SSjT2hgMQ65zNG/QCX8XHhTPsu21KiDToPJ6gUJDZdEuihIWtsZc
# DATA ciwlF3apC48N2UYJyukEiAydhj/pCUYmKKdZNwzoDLNWZkw1ptppU05lA/U5g+SIvb7zkDVRBnv+Bc6yUccZqM5A3cZAdeboi2OO
# DATA rjQzb7iwsr3Av4gwG+TsVGkx9Pe0zwMSbBVloWaPsF6PQmHdVPnlZ0tN9DSgg7WVQ3BzvEXm7qvUQc+3VH0cLbfJq1me2+SljpqF
# DATA A/62rL0sHhOT1t9J4JaSNx6NOjo6Sn3p7k8WTpmxB59snhVC3taz/IXTNQcB0xtptFb268pm7Gvlac4fbYyxwbZcvFlZZVoemHkd
# DATA s7FlSxoGJw32sEf1dMFgvvIGZt4ctRx8c/iK+brw+ixGzV/U25ZKsUDsOpXwMVIvLlBEJhGZLmGbrG4F+Jhr7zj9Kk1BE4D71buP
# DATA hgL8ptw0NGRubqzlGyoi8kF+1sIy4KC+j6NkPKAW+gGveyAvsvkHq5kp4qLIJOd0wvOG4zRExdWgN2MtziOlOcqq9HR01eTPGPuY
# DATA PejyVMw0mWFgJ4TMOBlLglmK6qpUaa+J2IMJGZGd6fqI3ef1Bi+FxX+ko6cuykyaLXAvRFXiPEJOHk5YNTs5HNGUjX6Kh5BD15V1
# DATA aWzuy2RvMTYvoEix4yY7K/6sVvx8lXN+ZudnPrcBv3K6cHl+ZsMTn+dxGKzajcR8XQV/Wa/80g9vPB3Lvh1eBSdTJkpmqfa1nsIz
# DATA zoIx/Z51yQB8m6cBmP2NgcbG6P+Au0FELA8w1jdkjGUzTZjnCqtVdvymHPerGcRqHV6mefxx9b0odTbb2G+/hlG8mDJeSzepwzdG
# DATA TCjDfOet+PVTEdNWMPk80BdNPGunFUuwBWeaV/0V9I+iKhewJ4TaK2XC+kibxy3stL6S8aZPi25109jyRo6sAxtSx0B9x1wcsTvH
# DATA Ro1Pu3nOuHw3sbvnpWQx6WUaO6obMKnf0Khk7iAmEa9ZaM/0swuoNmsF0gEPwtmI5kNYEEineUa1SX8XcBo2u3iNwKIMoWefgMwM
# DATA hLT0MiXvHi4fxGTv2ItkbAlFTztqNcOT9Qh11KGnqJnY4BEKwOYoxYY1nnXwjE2MKF6rUIbSJIwVvQks6XAsPfVceWYOFNU7ZptI
# DATA chlruUcMkmeRi5wVu+TRHI5pCYeJV9jmQUzMtOomkeCj1MzPAyfqEJWMMoORoZ2pwvuYUeh0TvbzNmuygNmzNO7AyxMnFjL7+L+d
# DATA fHn8h5N/BNX6+E8nvzn+7virk996YGfTD/96/M3Jbxfp2f90/P3xn+m+vz/+7uS3dPfxH+jhf6N7f3Xym4JHn76nJ39//P3Jr0HR
# DATA RtBC0v4V/f3N8TfM0f6CHvkXugUk7T96dBd43b+hYL+hYL/C08e/o2j9kZ+kIH5Hf38HLPfJF46uffMnhNSJJcOoCLKcILI0d4r7
# DATA qg41U4DwBrwMzKvlD9QIEWqbtiBIMHZOkRk3HkSKF6ZoV9T7TTTUntlgmdG6lqL9EA9RHxQ5dHZuvpd1D1cNz7ZK5PKI2apWpdZM
# DATA jy9wxUzn725HYdZdv05fuDK2IxrrLxKVTeEyuzrWI5naWrEwqXtBWdkbFNqFk7Lv9xPo1IeAmNOYOtL2K2Uwu50UUZJ7Eyq3hT3g
# DATA 4vMli4U6qYNocAdx7fM2KbLvUttLFabSG+rNKdvUv9UWTNaarot9fWrkHfbaDevnHNY13nq70fzF8Nxe4Uh+kQP5RuP4VsP4lYzi
# DATA UhNN0rPdvtfaVC4DUG3SKNtDVyWPO2/l8eFyLshOSkrDPktlhNO+pKGHjZB9WbKV1WeanodCpp30j6b9YVZg1l7IUOeGQhZjKN6E
# DATA SP1+4pnoCnhXM5c5NqPEk1azHM5b8u7xjyzQnQqZmBWdZQlL9aoIKJ0mY7K2+oqCOw3byDA5YCfWQ5YqA8im/OrEqehT6CztwBnh
# DATA +NKOL+340pfIl95oSNlovrKh4Xs1tvtZTPcLsNwdSNqBpB1I2oGkHUjagaQdSNqBpB1I2oGkHUjagaQdSNqBpB1I2oGkHUjagaQd
# DATA SNqBpB1I2oGkHUjagaQdSNqBpB1I2oGkbwxIulaphkFwRpB0r9or94JnCCRtVpw3okfb+QEXaxD06+XKQbVafpu+/2I+H6OgtQRv
# DATA 1fT8Zq0f1OoHTeCtmvnHOn630fXnHxv6tcCr0KPVctFveJUqffCqzWKt5lXp//Rbo9j0alUP8Cy/WG3ytQpuD7xqy6v6uBuXy17L
# DATA qzWLFd9+K++EzLOtqt0grJeXsa2W1I0A8Wkc+JV5QFu73vbbnWWh1BZgfDYlrZpHBku4FsCrnlXfap5kHoVBo70Qw0qlfv4YVvxq
# DATA FsOgesExbLUuIIbNehbDRv1iY1htVM4fwyo3iUsq5Ro1knPHsFatXF4pB37z/DEMysHllXLQ8i8gho3mBZfyNiA9GYQ0SE/GMwuk
# DATA 16oFfrWVB+nNY/P4SjgP0ut1W1GQgfTqYRA1mgak12m0uzRHNyC9FlnH1ealg/R4+2dxnXVfqs7x6T63Hlpk0eVcQn4zP+vRmcA2
# DATA Fly2lPfY9LhTrHSj/d1cyHOEvrciGtfjsCBxn3d+V9n1LUveDOebX79XIfNkbdM1tZI239mfW7WSjmA8vfEoZ7kbxwKOGGhfODaG
# DATA FbdcAqotc0CzH84KT3nBFvF8qjblSwOFYXklGlheWb4dauEVJcSabFZrlk8mqm4MdgmTVRx0Wquhe1kJF+wyWTOLWKxtKrlWNVLO
# DATA 7vWFw1MB1PqV06isoLabjzoIoIMAOgiggwA6CKCDADoIoIMAOgiggwA6CKCDAL5gEEDUBTVR3GPrtBDi0GcBEr6TAsuwle9IfvDp
# DATA sD2pLXH3f9rDj0XUljsciIhH7KnhTX2luP28XKgUaoU69ZFxb76HVLft7urHzd13+HWmIu6MCjH4byPd7e2pJ6xeb/fOaG0uASCn
# DATA R6wsfuo9Mko+3bv7VL9BejK6ouzcp6o7o/9Ar7PnGGMcHdvZ/SyXk3f4ELC2FTlDd+dSNdq7Swni45cwRnnejubH5+CQhJKc/FSY
# DATA PwqaeyUFwdtlcy4/Df3wljrvh44iq5V7NOqyhKycMqb6KAy8h3LoGEkYUwfLmDuTsClbvEDu/YV6+65Y/svL5pSUTJP9/UEuJYWY
# DATA 2jlqkSSJA/05vn9kikABFZM9rpXa9k870HlEcncL+7mf3qJJBFXshIasiDJm1DmSQuPX0NvKr/nN8ivVavnOfmmf7oWx+DPccI+N
# DATA +h2cWiioAGUbOi7v6rujp+NkBMG2cPAwHI4fJ/lny/7isy+XynVEiBIyoiLa2Udg+ovcDSW9eMQrm7iTPVA78ikZ7ywLsUHFJAX4
# DATA QDKTBRMBd9zBh5d9ZjYmPa/JRcqJ17/8sHmH6+KeNZFBSReqZazACQASbpSE69rnak7Cyvgawairw2dZ3b+jqsbnug3wFHiK7UZc
# DATA hPfu7x3GI5pYlfhUOdfLp9Nf/lJdPIzaT+Kp/ZP0Fvd3p30ap703JhOu3XIk3RqnkT7OIqkHv/wl5oP37lOEwsMwptkfZx/66SHG
# DATA ySWVectWlIytRiT9ozSUO5/zbN/OEykjiXPevFg8vi6iR6LAA+lDOcXdjryIpmm6bVK/Y6ayS7o6Ph8XD2hal+v0UGTmMRnydq1Y
# DATA UqCqFJYEiTV+esQEZT3HWfuatHoJRnxq5lCt07JxWjbLtGzyB62dqI0TtdlU1GalAPllid28gXUXHl2hNjGKbNkWLXxzfQJqV6Ey
# DATA LqYAXX6MD94OiiO9PYxHs2l0mo61ftZ0TuaCkVxWquHzktCyN0RpQlfWSVjrY74UbT6uC8X4I3RZnN8JC2dQ6fACWl9Wmrg4KQC5
# DATA P58xZj3JygnzI5ulvGQtecNToDLfmc8I7cHJssLcmiWdH/Tn1K3Xv8vf/F1+PpvxYGWrd1U2f1cl9y5+sLrVu6qbv6uaexc/WNvq
# DATA XbXN31VbkFq/G2z1rmDzdwW5d/GD9a3eVd/8XfXcu/jBxlbvamz+rsaC/vvdpnmX1lcxbXiluro9fX0OxNT1UCFIF61EZI021Pc9
# DATA EbQSjs7QVE46MBkhMXsANpkn6UNILU1yXZ6E4Be8asELeDhqgKIVjVhI1cMOAg5agMJDQwKzIkYD1XL/qYf+lWEGluyX8bZnqlI0
# DATA TGHeoBXBMAgiTLEat9cD20DK/NkXE3LQVjd1Wj91cjOl53OmtC2I9dplQXlzV7bP6zIQnpb85gVzO23x0qWwzpU4WdYQ5JOHpqUK
# DATA FwUy42uwsjdAHPUZEQvcUN7cy3YOauNKvJZ6viwndih3aDINFU2oJBlD655SaA0nLHIFxygZQ3iazCqyr5h/ymsvItY6lmk8b+2C
# DATA DiPm6byrqYAHVEFlyo08oadCigf0jgPsRBQq0D7YZCw/SS9nRg50+bQY+va5CLOPNSPntGOvUjL9eiylXLV0xpIzlpYZS7muyrmZ
# DATA X3g380oj6/o11XXNp+ocsqz0ETwAI7qPNyNlGuvjCZomZIDnGtn+jObH7GqeREoDe0Hem5qLUQC3lMETNcXnOjTnWM5ZDYsi6uY+
# DATA Gld1M+YRiUrX6Ctj2Ex6PS88SOIur36Okjhll/hEa2pLd5CBx7OEaUW3kveIhmivR6GJiHrK66RylBiD70DikvL+RQRyZLTAqWeZ
# DATA tVNq9LOpGG4sIwfmd1cT4RDjkvee0tn2hnFnkoz77IBR+Lgo7LBbHs9TDkC3Gt3Xck985u4J2dYYKTV4nSmPoqmYEWkm/TxIsJFl
# DATA CpqvbMAbhww1tLo9DdArefeQmRR0PB4r8DaCYJfcHQ8L27jK6O1Q7rLL3MMZCfTFI+SORr9LujlV3iG9jVfG1yTv/RB2jXCL9xOj
# DATA Oo+rbG5RScAslgLW2Hkqdank02SYTCbJodL3lurPq+S6aLjqe5KJI+zrTGYdaMAwBl18V9kh3ixtwnA30HQqKgx8irK8Lj1vsjw/
# DATA e8awwLMAyBmQRcdTkAjWoligShE+wSA15SGsTyaDbVhSm8SkgU29VExDur2HE+poCmYclOoAHKJgAvCiJxHD51HzKBuHUkhMnibL
# DATA ch9VeQASPUVmNsLAjDWlZJzOJ1LsqdNIQa9LPeeVK8RHclRyYTbvEUa0ebDJbaS1et2idhxjmFvpVV7nRM4vlJhSWJN5mV+ZX3nO
# DATA 1/ryWvpFmpVpfBf7Gl4ukUaTsbCEWcCN6GLfxgsmD7lkTWWdotOxOmG0lIt9Ky+dYN/36oaZf+Ht2eCcvvjnd/aTIS7pbd0kmaQ2
# DATA 3/Kfj78/+VsAKU/+kbmTv2LC5Rcnvz3+7yBKHn9z/PUi4PKfmWAJPOUX3vG3+Idhlt8ef3Pytx6jL784+Xv686UQLlXA9CLGWn5H
# DATA gX99/GdNr2QwJt32LSiXX5/8A/32R4ewvPnztkcy05okMJLYFMaiUTLb70+ZkSMy02p4HcRTqGvIKWIzEZuNtO1CphRGvZDhrTLg
# DATA swWTyswNGBSYhSGfQV3Lr3zEOy6oL4wH3idkMbIR5UiW2RxO9wJXjbFcWjCXB7Tkepla80ddTQV5lL8ZldXc+kDVXAxvF0mzJGOV
# DATA hRTUGqbsNaEmMXYkyw1K68JBlvfU1qoBNY+j4mE4eJKRmsisBm8H+B+VLNi6nRDHjWiUnUCeTeF1wi5GCAONGkURGflYgKd6ecRz
# DATA A0VBwvn58QLJ8pSat9osWdacrotoeUoiHM/SjfHnGeM1zPKsQ/sL4Zq9smH9ckb1jQb1bcb0KxjSpV4uyQEzoF9j+7kMwuWSpHo0
# DATA D6VPzJ4L1TKpJBexLPA6Z4hsjzsYZ5FiTu6yKPPGZ/XwJBFQoPRNbaybc3xDjtsoh9rbBG6Zc3QjSioZRvuT3d3Y6ucd0hwba8Ci
# DATA fJAKFdD7aZqZUDLyk+WGXd49ilkMQ0DQhPGI15YM7RLWTiwvUJ5hFBovZN2z0JDKt9qNaIwcxmQ2HPYjjkXosWnCG+x6kaNdOtql
# DATA o11eIu1ykyFmoynNRjbxVZv3Z7Huz23cO+SlQ1465KVDXjrkpUNeOuSlQ1465KVDXjrkpUNeOuSlQ1465KVDXjrkpUNeOuSlQ146
# DATA 5KVDXjrkpUNeOuSlQ1465KVDXt4Y5GWlVguD+lmRl82o1e49Q8jLJSvP28IvaxWvVq97lG+eXy0P/HLg+Y3yu7VG02s0B5Vmxas2
# DATA 57iWdG97EYc59FtVr0IZHfjFJv3d8lr1Yi0o+n6xQuEHv3iv5lPYzWBQrxb9csNrNjy/0igGdEutWKXXt4qVoFhtzJVJEDXa3UU+
# DATA YJWi3fjUD8rFoOxVmr5XntaqTa980Gi+Xavmw6h3mt1GZTGMZs0LauVPi5Vyo9ikSFVqRZ/ygmIUIKbFZuMUsqaJ3AJHz2/K6zrx
# DATA BLOlDhd/nSPhdbhofam5EwEV5uLbDZq1Wu0MtDyuv5qWJ03BouW160FU9Teg5dW7UY6WFzW6Qaud0fKCXh22taHlVdu1ZiWj5TUb
# DATA Nd+PLp2Wx9W+uN4wYO/+nG+aigpnLz+3AtC2QY6dJolexLmpfF30/+EPtfA7p60hLDd2VsHfrFieTuGzIXvy4HaQvdoiZC8LZgvI
# DATA nnZArswjO6dVhiqMnap/tseownYaGwNmEFuxjUCP3WqBq7yafZfla8HOqjXmxCk5YYh2Dj7n4HMOPufgcw4+5+BzDj7n4HMOPufg
# DATA cw4+5+BzLxB8jtOG0whFbfNQGl9bN6AxgkhyiOWGlvannqGPoTcY7N3dGSzwnVSKd3VH9hoF8/Qjmdb83MOH3ZcH+UrGNX+39EkS
# DATA jyiAD+k/8KHuGPPyw1v62HkWl9L0KfL1w1s/XjiRrgJ4GZ81Keq+2aGgQ9XgJ81Wcgrh7mD1moPV7kD1C3Kgelu98Os9aM1+ycyV
# DATA togjGuS0MPeTpIuzxR77Cc0xWyZJIJA1OtvXfT77WTijyH9fsFb7soPkF63avvxc/lL99g2OyWd+WqMfHolAHUpby06qymE0Zh5H
# DATA FIU0GUYQguGjtVLV+AS8cr8xkUV0A/Pny7OT4wXIIJOtmTV2njNCzxQe4KTXg2NaH2gW3UMELlWNXzF/+HwbEfGFaiIHcsPMOrke
# DATA sZrrOM1qnncGlTOolqjRZRXKCdY4wZqz2lEr7bXLEbLhPl03A7KkRLuCNTD6yTTZn4TjviUqfm26aRcAsKRx+cdKhsYavbbULBZj
# DATA AIFcoGCxGvv1YD4Mx5w51pi/TPn2QlSLP2B5b+kbqTZCIQU93yUIF78JW51fNPKip5SPXjq6cPlgFi1+Z5TOBuFU1MuPVPIOkdAx
# DATA deI9j/q7weAyZItnrKk01dyZGWuAz7WGi31vIMrTkPjueiJCr8c5Gv4u9l1Mf3wQTVKWYsJKFfPtRRaG2UbFMCYDfjamBhldsBp1
# DATA I+tE5yxoKs4QPFhhgIjBfcES0XOsyWxaJkHmHZP0kNYK8oZHxvyQ3sbgKDMApK2obpaDMkV5TA7s+qOa0FGmPiUDmpw4SldIS3UA
# DATA WNS6UpYuFVSBWFzKewSB72jkMXhl1KGC0vJTPUU9oLwvGIWsRPXOWtIUC09HWiuJZ0STWbsNkXwuF2YSo5okA8YXyzggGkeTGYS8
# DATA PJ1pRsdLuTcjeYFZ7A6VbupmqMfnZ/phGRRuAuImIAsTkLyF6aYgbgqSn4KsnFhct5am4nUw06Ifjhk2HGKGYYtjp5HS3dNSkHNi
# DATA kYza0eqQCn0UyWTG0nmc2gKQGCsHh+AnzQQXMi/xKC12Rk2Z+i4qhYNoidLjpmqbnNrx3Td5aTOLd/somx0xd7k9iwddo8WnIsOO
# DATA xkW3sTo8agHoNXpbVvsZWIVPysJSFpD+MYNnmyusItBnVgz3bLI4K7tXaOi2kpKHgKv3mi0EsErV51dlY4R6uXWH6Vntp15NuIfN
# DATA DD+swWOMpWaj7mPbMlGO3PnbaYKqDjO8xZ9W39kZxMM2RxQfVt9HHXOCTVl05xvyMbv3tqTt7hymXNuashpvm5oYUdYYmrnSxWZg
# DATA afbqjHRmOYeTrpme8uYHmaiqfMznwxyYi3dSm+5AdhbIxHbGt9e8J0OTjPl4m0yFcmT17sOYWU3diGFC1Fqr4iUYJul0cKTgl/gJ
# DATA VqKRYue1GuF1xaOpDIGRyGFil2TaT5SeaCjQcy0ey0DxkZGapZbL02Lt3lZSmB4sM2UdqoNaV5uB9S0y8AOaEw/Ydx9POjRdzLIQ
# DATA c1TqGIDisjs6NcuBp4S6hU/UFh3qye7zKgHbxry3Emb7MGnjEer9IqnTVBRPUlk0UxQwLouLyC6rlWyZX621+WWanGTYTyD5Se1i
# DATA PzJZBW8C35PPI4PgkowseR/QmFnwWCUvJiPsSPmfFESMunOhxMluFXGHac48DRuMcYu6F5FVpuPZMqMaazNK9WKSTW/DjyPmfDyy
# DATA ahW/mirEIcUyZUdMOBmo1VPtm4ETAdvgQmjVykoXT7PxM7x/+0eZvzDCEiD25As5F8Ax7vO4HUJSl9EVfNO1tslgizb5LkB06NOo
# DATA 3RUp0UWBXJnaZl+m5ibUOpWR1spbFKZHWNzTRDh6hGx+kR7m/BRbJAXGy5qRX2cF8yub17B3EypiGiMH0RG7CbI6NqBfMgtHeXfF
# DATA 4UezW2qC7InLjDVkCPXw7LDSi6hqUVSsLagD40ROouooWSviggKNcBJ3luZbfiCWvXX2QGyuSDbcfT/Ru+C08jSbYGp3GpwiqiQV
# DATA JVrnd+k0htjz4oDIWGLjaAo0r40S+78EJOYd/+H4K4+xXqB//fnkvxx/dfzn428WMWL/z/HXx98Wj/8EANjJrwEg+zfgwk5+Rdf/
# DATA 9fg7+vt39Pf3x78//t47+VJCR9DfADr21fGfTn5z/O3Jl/Tvb/EmsMjozRTGVxTCVxpM9ufjrxxN7BmgQI9k5Qf7eDpKpT6jQI+j
# DATA ZMz8Rgas89BObU8MxG4C5XP2NmKgsVzSSgyX70IfnQmr8xuoB4lFQp6dx2upYm/BXGJ2++jI4cRsH4rqCK6aJpYvkMvFiMUjaw33
# DATA DV1L9S+LLLHRFIcATR+LrzLSRZOL5ImFU0EU9MOUhlNYsGTpJr2ew4ltWmoXzhS7Hw46WHWMZAHsKANUh0Peac9LIANeJ/F6mEp4
# DATA zIVjuT+zygGS7nAY8eQXYwmvI8a/iJi+4XXjaLoEI3ZqpVttneTa0vUxxE5NgeOIudH9IkZ3zRPbelB/IRZFrmpAv+DxfOPFkK1G
# DATA 8ysazKVG2nmQbbe6/qZzGSgxO63iGFY7OPoJPYfFh3xCkQITS11YWCRak/R3wGAfjFOhKnHSpmH6RO1VQQTiEU6O4RifypLNUGIA
# DATA GMlQfQBel4I1dTOyk1QbGdY72iYAfCrBRjvYBFjbislAWGIXzKC7EE+X2QPKGmDwEewArF6lTygwE48YznGuTVS/BtiljT1ks+kk
# DATA ljJLRp1oMkodR8xxxBxH7JI5YhuNNBuewNjQOL4yI/9svscLMPEdTczRxBxNzNHEHE3M0cQcTczRxBxNzNHEHE3M0cQcTczRxBxN
# DATA zNHEHE3M0cQcTczRxBxNzNHEHE3M0cQcTczRxBxNzNHEbg5NrBNUFklXm9LEer1a1HyGaGL2svO2GDE/qHrVVuPTYrVc9Cl/GtWi
# DATA H9QHxRqwWv6nvl8tBp5fq3h+ueI1KsWGh7twh98EBiyfdd1eq9XoLRDGAPiqlVtehd5Ra3i1VrFFFypes44gAy8AxsvzEXYLr6u2
# DATA 8sEG9Wa32VsC5qqWLTBXpRUYMJdfzteHdq1Ri5YEENSsAKoW2au5WCVqy8hglca2z1v5Uq02vCrlQyXwmkX6y/eHlZpPeeQhc8uc
# DATA xasTYpci3VkLgn7QaM6RzswDC6Sz+hk4ZdwyDKeMG5nFKaN61GiEG3DKwl41xynrVbqNTt3ilLXqvUbGKes2O7V2LeOUVZr1ar1x
# DATA 6ZyycTQ9lVKG8UXftwHmy3KUVdlNVmry8hiGtN1FEpgJWWPOcjPdWvBDL6A/lYCdjjk0l+SohKAivJlTTaXKONYqZro79/ZKjX2B
# DATA 7Mabs23E87QG4aXTVcjFb80QnrtNu8AcssshuxyyyyG7HLLLIbscssshuxyyyyG7HLLLIbteMGSXsjgsDlc3PEr33gun/VJvkNDE
# DATA Bmbfh7dwGItS/yOYNLfVNT4fhYvylaZZMFSp1bD1+eGte2Oa4D2FizIaHFFuvIygX6Zc6c1ELoyPh/UsnSt11opXkUDKAlJLH+YK
# DATA 1eEsaJAhSDl2E/IhbRxQMWewRO/PUbbcseNtjx2748bP63Hjs+C1bsAxZHbfaX/XesqWCFiZeC89qryEr3VTDi8/U2f4LgO4lT9u
# DATA fcGkrbnKcFbEluVIzQ6Rq5zOsCCQZxQBeaW6wtnVr959kyf4rCundei4+kAodKT05uQgrKk+hyE90U4Ocdo52p8NIN+nZeeGkBNN
# DATA elDD784mXEHDyVBL36sz8fxuHYF7ZFvHZPzytlkdBU0Jo+zpYZG0zVqcU/iJPN6cIpYJlloHnDbo2XFbwInKdoQXd8kmm03aRnjy
# DATA BTnqaYXh7CpnV60Ra7Mrl9N1cbou2xpUa3Bbl6P38jej5BDdvygOtMN90ViD5IYa2PyrlxO7ALoWr0CoHSD6Wk4bnif6dPWnI+gt
# DATA REqGxbjFvJ0n+7tzJKARrwNloB0VhOmm9PccDokSTV0y9GSGMcvblkvos6lnkS05YhxhL2f24wo5e/FDAOhjC7aMscWVBvudU+Or
# DATA n8/6VX0hg3A1y8vibMcY23XsKK+JMHtKmNIEd3WmY4OMOiWu6lETVf09hwtbG09/TSznCEpqfQmtVTldRI2cq7pFSUKluvuq7DVV
# DATA 8VRrjLaWb3ZJepf4QFJA469itt6WIM5HgbKYTVb7toWPlD69QryEaPZGH/ANuJ7sBswNmrVSoqexqLjwcIceR7ugPp1RLwSt8nS2
# DATA vx+xBxrACF6ZUB1EMgHGAlAlVpXGKMyBjgCoGGgalzDQ2Deu2h0EVMiUn7E/nooGejBQCA73DSMWClQwTlMZybtxj6VTpqI/xMrO
# DATA ntrKG5n4iBw9pIk4GkvUiTJJIpZVhqcRkfHCMdU5DHCbsp2eE2M3N4I5c9eZuyvN3QXTxlm8zuJdbcLeEIXD+6y+B83iHgaZeMQy
# DATA Zsv5Tpovm0kBTqJhzIiOwirVvTeFKbgw3LCw2f4s7gJnmA2MFBq11+4MAEIe3uZN4Dw0YUHg0NxH47phmmrfEw/1P2VOAMazSUJD
# DATA RzjVYy7b4UNq4DOYUMoOCPcnkcZXLg6ZSv+QQurSUG2SA1fVwsDJ0oAQl2HPUcSacF44RYWmCN+xqe2aDBk95e1ReEcMqAHl+ooZ
# DATA gUi8JQe8v0kxODU/d6wZXtjIKaCQp9GkE2O/Yw6CKhnOBcOifZZQofKSlby3wNnibpS9aQzt6sPm4rsYYAJiJdx170ZT7mc5GTBt
# DATA wumcvw0H10xkPT7cAPbJujTe03KUpr/XifwAszbN3lF9P1QmC6K5p8FEeATrj1TQg7TAdIzUUDu10SVm0vsIDD3lEUwwtdGSR5YJ
# DATA D0ltWNpRN+6EUoIKn4msXKjpFuYsekpj3uBoXSrf5yPFxvxifIlO5z3e6akOicwmBXiSWWF8qIufp4+KlBMDfqLM1xGU+JT4p8VI
# DATA 4yTllSpL3qMoesKUELhlmeeBvORbVbXQipU5vgz7T4UbArVFOIi1ozhMeVIb7o+SNE4XyBxsiJ2m8/04oY6J8zPrgrjVbE2KZp+2
# DATA HoMuhBNtublVY4B7m53Yl0CGfg/VV++DoeYaouqK/rueplwCJfp+zlmONkvlLXTZSyBFvxtPeVY2oW4LQpAChVTMGu45RWDyEmDR
# DATA DwbyTnSQnNqscfE0q3sJoOh71AHpFo9eqmv0dblI4S2adC+Ynfy8z98sLg49NU1tLM5/BQTn+Lvjr05+ffzdyT8ef+2dfAFEDX39
# DATA mi5/c/LbRTLOPzPq5l8YapO/+/iPTMnx6KdfHf/u+OuTf1Ch/M/g4tC170/+Fk/Qq35Lv/yZXvhH7+TvcqQdC6bj0DjPAFmYwWxG
# DATA u1YYWfD8AulRkG2owgXucbd1CCj3obKo9iNWDH4Ch7PghKealciQUR5EwRDcH6wn4LwbhT1+i8Pf5OaY3N6vmn5jFcbloW8kaVm3
# DATA yHWnx/Ow+Vsxcpgbeao36R9N+8OLxN3wJlua9vRR47s8IwByj7di4naHvTm1xC6cd4NJbtLGHJPrmfZYY6eImg5z/zIIJ0O1NJVN
# DATA PuNUXNELe6hFP51tW5lLUGlRL4ZpHZkucHAv4G/W17/VxkfWjq4Le7M+5o544wbtLQZtDbbZbqx+MXzBVzNOX+QwvdEovfkgfflj
# DATA tFQ/k2gzIF9dW7gMUo1JjxCS0/mE6P0X2SYGtif6yVDDYKwykZkuDWgY7MIuJ5Qp6IZIkSrGcieZTYRNkY2vOuFylJ1egrzi4Dfj
# DATA 1qgpfm4MDo1zXY/eZtxO6cbubBDpLZG8hAWvopeOo04cpQUT/4xdrBytg1hcrxF1tmEvmh7lXIEqHYzTZUw0o4A7kqh8ghygxgFq
# DATA HKDm4gE1pw8cG805NrFfr8b+Pov5fV7r28FoHIzGwWgcjMbBaByMxsFoHIzGwWgcjMbBaByMxsFoHIzGwWgcjMbBaByMxsFoHIzG
# DATA wWgcjMbBaByMxsFoHIzGwWgcjObmwGiqtajaPSuMxu8FzxSMxiw3b0uiqVaaXrVW7jN+plLz/Fr17WpQyWdHp9csB4v8kxoloFpr
# DATA /MyvVOf5J7WgU2su459wKeWDqbZaXqVW+Y9+q+JVKmX60/Ba/qd+0PSant+oeH7g07uqXqVV/bTi14t+lcoQxJxa0a/TLUX6RjfV
# DATA 6CafHqj9x0qLHq14VQqh2vzUhxe55tXonmo9l65a1GzVy4uAGIlQkUz4ou83h36N8gUvqpeB55lLa6fVbYWdZWlV6BkqxZjMD8Wu
# DATA qZWDjF1Ta5WtClyTL0dLanO3E9U7vTOwY7giG3YMtwmLHVOrNMKgeio7pt3r9uo5dgzFp9lpW+yYar3FAQk7hjqJVhhZ7JggaFdr
# DATA l86OGVArOBUeA6fR59mthvJicVxU6hYde+zcq9C/zR/a5naDzYcsyNORNDZvhjfbyd7iZbEwrqvSkvVTsrA8LFV6dfmTC81TFo0B
# DATA yvAoanr/HLlGinguxRQmLCMvkD/GNSrJbsK4sv05vrXGo4JoUIb59Ef9qy1Mtl55QFxJq9mgLPNZl59jL82IlQE5qI2D2jiojYPa
# DATA OKiNg9o4qI2D2jiojYPaOKiNg9q8YFAbbRBqaZ9bu6+tG80YfqN7fT51oR4roA9c2rV6KmVWpdq7G+vea49N4t07aOcf3rqfqXnh
# DATA sIol5zKiHFaaLpi+5pk15uSDOzfszg1bJ1/c6WF3evi008MrtSYv5VTx66i5UJrLAjcni69Vf+IC9NKhNYc3H0bREz7hKG32jFpz
# DATA 2dhycWpzUTRQqtxtWSWhDNHqg8rRfQmyc/q8sQK3jalUuxNoz3k0R4oGR5egOffOCIeap9LDpkopG/ZyLxOovgTxucfs+lJpJBNE
# DATA 9eZUJ2jsKEL9unsJunMP5SgxfIBkyqkkG7jApZQra8+9j7PWoRGgQ8uTEQ4mC5mX2As1m0QXrD6nPDBGOj7TZMwpA2SHW3VCzKlZ
# DATA yjB0AdNcD2JJ1Gei8CIBDwnVucP63BuVMnXN7uRIZ3SGaggHh+AWDiOWkMctWKgiQ2MwKHnvxj3THArAPQwW26JSUR0hKhOvTz9O
# DATA IixYDY7kSe5eDsNUoqOJQkqtluugqLyjscGbK9rVNKnAEvuBCoBaB0VT6ksfvsGJOhEPnUx6tEdDyirJAJ0r+rg/dZMjnHznbQY0
# DATA nrAUAI3U8xI/cyPVwwjHAdUpbpm0yh0y7pwuG/+Mnzx2yElnv2f2u7PYnzuLfVuk5DXqAPFivlmIXs+RfDNm+XMFR4Ho+cjjvbxr
# DATA IJJXLB904+U0LoMPmYkcXTQc0paDOisZ0tqkoKdND3GsylQHmfixcIoSnqrMFSR2NUgpqt2NIDa+PpGHQQPAFjoNbbznDWbDeJTM
# DATA aIpobKIRVfIEIjbjaDCAtDvG0L5SXCf7a1TyftIWuX0yTLDpGlpKfTJJFeaAeTb67XY03oKBxndxYnQs3oddREFQ7KjyUq2xzC42
# DATA +fj8SMTbEI5SaKmHKUuoSwvRGs9DSFhP1r2f3dBe7t1vSQtKybxMeSm65L2XpFNt/4m4ELN/dKzvIIOkfYG9BOUb6q9hG0DYnroR
# DATA quosGzIfk+ddJMbqGZyt5mw1e2RwztYX19m6mjl5nRKO7/Fipa7PSoCNj15bUEpI6zEc4QDabdJ+MudNgd0IDJhkJ5p2HJa8B5kY
# DATA IE7hiEqbQftwGbLTILT0A9mnyb6DXtzxUprud4xnpc1byTLNQNFc3FADklMsjo+s8ctaH2IyCicTzRPiwyV4D7w+S4xEdcZxkXap
# DATA 1rlRSfmT8pMpT5b+MQMimiuc48CORByOPK3cT8lgYKVgKQHSLJ5zNZHPr8qWAPVy6w7TUdpPvZpwh5m577D6jBFzMNBLozH8oYmy
# DATA 5uZvJ7uBW1VyuPqefTZ7GJnFn1bf2WY7jTWyJ2Kl6DtvS6qyfJDxWHsLZQXa9vNhaFjjKlxrM1qez3DSNU54XvAXd7zKQSsH5kBS
# DATA vDPYtH5ZSucqNJlxTtwzCZiPseTlmA22+xBxjCcQMkW9z8xW2GtFpclZEInRImZmWoOUhrFh0o3Yjz+FPQvDT1twglKynYlwQBqp
# DATA zoiFhrSRPfV+QQNuyfavbuhL9cw2ObY08kkxWaMlzAB4xXI3NyJ6xnK6ztuyWxVPVvm2LKFHq0tIV2MppEdj9sHmS4iaMXck4nEH
# DATA 9gVamX2yf8QNGnpS15XVb7EDzRoInpdVEJFaTaA+iikHShc7GJWVcv6ysVNw8wvmwaYF8yCcDFhUNhwMdcE8SnoMYx3RqMaaqYeY
# DATA 5NEIup+fm5W8ewdJjJkx5b1x6xds1zeXypj6F0zOumqWiOnhucvDjviVlUfW925ZHn+9ujx0Ly7l8ddksCx0ZLNOZzZgNVksAqqT
# DATA hKpx6MmqYulRL8UrCTiPTUNGyXubWtdRgYqQzJAkHojK8ZB7sWQ4FPlnMi6GwhKjn2LkoFkvPn9BZSm6+cX0cNNiejhrt+f7s9dZ
# DATA xFr1ZtHok+Qo68G0GFfJ+yCm6W53Rh39vixFGflkvSqUWXhgalNedcKZ0PHOXRZ2tG9+J/bmpp3Y6/GkyzsGRnAAUeMYWY2nL4rX
# DATA /dkw7haxUMgS46o8eNRJ2bCHtNAUlvkHoeZSZ+v8Nm8PJWx6OwqJjCe1bQJayHAPnbucFhN0ptLK23+yjdG2/8wVyfu77yd6w6HW
# DATA 4BaTXyxuXvpnqGVIMxZkhy5ltXB6OUy0Z9rjlbHQ0n4S5VBo/8fxv5x8efy7k9+AVQaMGX3+1fHXx/96/B39/TvGo/3RY9jZN8d/
# DATA OvnNIhjtvzJG7avjP9Gzv/foLw7w+JsChXj8B/rG6DP63/fHX5uX2CQ1uunPx1/jk+Ko/SuoaHi/vPf74387+UdHRXsGoNxmmwNv
# DATA eU2mhxq7asjcEC8W8mqBZ0a8zSqCiadZAICGwp3AMjLUAQicAR3oGHQDRXSlejyZ8p4xPNeTJSzjFICnYy05DcryaApi5zt8mu3r
# DATA 4y7iqulp8wVyeQg1Gi3CQbKfIb54hyG/fJ7DfbsXZ930m/HUwndcHEMNprQ6t4EamsgIztng8Gmnl9aF89PeEwy41ybjAju6aN7f
# DATA p3HHTC8L2shKExyGQkbCkEUy0d2pPa2Y3yjS+FOopERZ58Q6XwWyqWQ5chKxZ5EJs/qYwJCKSPAaGKymC2y19fVytREz18quC7C2
# DATA PvoOsObG/wse/zWE7QzD/guxvHc1Q/6Fj/gbDfhbjPeXP9xLRcwn3YzyN6v5XAa3LZ9wHiQ5Qwx0zKS6fYSQCnKGcTKTV0lcpwJ0
# DATA SochFr7M0psn/VI7SuHSiiZYmuRE00CdHVtQ0evGPcN2o2QfeYpksiGzbaLMNd5WgyMrZFCwXyLqPMHYpNBkXMeEe8WnhnknkNDm
# DATA 4pT3UKVToXHx0myUTsVUQL5klsMdRTEDPWs6oxCG4WjWw+eJbSQozyv8BGzTTI6Kycgh2xyyzSHbLhHZtsHostFEZxOT+Art+rOY
# DATA 9ee16h24zYHbHLjNgdscuM2B2xy4zYHbHLjNgdscuM2B2xy4zYHbHLjNgdscuM2B2xy4zYHbHLjNgdscuM2B2xy4zYHbHLjNgdtu
# DATA DLjND6qdavms4LagV496zxC4Lb/mvC29jWxVr1prfloPitW616wW/WplQP9UKl4z8Pwy/VL1/Ap9qhcr1UG95QV1r1X2Ko1PqzW6
# DATA 6lUDr1Z52/dbnxabxWrDq/jFYC5Lo1av0m3PQc/8Rq1erS2DnrUWS65S9mrloB80KgfV+tv0Nf8CE1aewlahFFTqgdfwi35zWKw1
# DATA vFrTa5SLfoO+1Lxa3as36cvGEfOrCzELfEDiGp8Wq1SoReRF/T0KALEdVOlCjhbHOznzL4t6jfoKzJ2qwJ14wifsnkqlr2ToN7/B
# DATA IDlWNajnW4AJlgKAYePJ02VkrScPN5v5at/r8Xfd/7IcKou/VptUbyiMLbFx3Iw0Nk5apIWNi4JmLQjy2Di6qVap57BxcyA5wca1
# DATA uq0MG1fr1IOgkWHjup1Ou5dh41rdaqscXTo2Du3vdGxcVRsFYhLoZ1bw45DMOf9i8EOvRn+q9Kce/NAOYo4X986QphLTArYCI77e
# DATA +6zYQV/tmNvTpKBcvjPvzBN3T6F5cFjgVbIVK2IqGoBXjT/bdKmgVLPywqtO8sF4ej9FziAx8yXsqtYuPu3lzDPtVCZV6I8faJOf
# DATA fUXxlCysTg5kp33Y1C9XFvBz5dV8OZP7BTsH1pgipySQrQTHkXMcOceRcxw5x5FzHDnHkXMcOceRcxw5x5FzHLkXjCOnLI58BxCP
# DATA KPw92Hsf3pI2Rwl/Wb5DEYazgU3MD289DidQoeVHPLkZzetlvkDV4k1sptvxd1+m3OgMSx/Sf6N71inxN36aP4bHD78XTvslnqHv
# DATA cDg/8ksBQsiO9y05NJ4p30KKy3T7GjWXHVtxh6jdIepNDlHbR5vcWWp3lnqNXvL1nrGWo8EFfdZ3yUnrh+ZcoNSRQl5ZzRzqlQOr
# DATA SpCFzxLDjj5UOsxykjdilf3s8OQ4PMJkWg5PQmtlZJ2c3FgD+U1RPW4LI6oLAhVeHZoOHR2B0z3eRPe4E6azUMmm4dPqO9GlUtbi
# DATA 1g/k4+p7qYPtJgln9E/k47OggJzlxZYiiPdXiyDqXBURRDLKJkdd6BCFo4MwzRQQcXKSmhcUxDsJu01m4zHOPWOjAQ6jeRORhUyB
# DATA 55DD7OwFo6YWlTxq1TGODs/p6PB42J0cFbwoTI+4oZxf93AuDVcmUWnVv4tTDDU1WelUw3aYzGBGZmXTmaV9qrkRi+TiDLocoQ5F
# DATA rprNnMyIgFUJu0QwDCioPrh36CIyZWql58DHw2eoH/CXtjXz5Fzq1FkCnoGC+WDjgnlIVb0It8oRNMAt5VA+2FygEhlH3Hq42egG
# DATA wiAZFBz1R2g4WjcU5wihWAXF8GjMtiEy3FLTEMEBrG3J+BYP+smMpUfPr++aS8qVldKZO7d3N+3c3ouxcwYaHrOJpYxMExSa82FX
# DATA 4DQZ66bTiydDiJPOxp4qmGTCEmz8q6iXHFKiJklburtJhK+sGzYb9cmogrqBLeNxniLJxfzKSsQaJLcskseri8QMt1ImjydhPBC9
# DATA lJDMGlMo9H0K4wT2WyI53KVpD4w8VE1Dw5yEqjkozWrAhLXSTKYkkYm9iQjL4EjU3s5dMPno3/y28mjTtvKBzElpghqPqQqbgkHt
# DATA huVMU3fZIgTDmodxno5C1WOc8niPaT54tNiYq5BZqWiGK5HwKYtao3ThOT13UczF+MXVOn4e5ET048675bxbm3i37CrmvFvOu7Wx
# DATA F2ulE+xyvFssvGUAeKG3nyQiiqd9WzdWv3ad7wtHGjzbA7bg1BK6KTaMqH3I+lrO26SWZxjNNML+e56oqoXSnc5wV7m9dMOUSSlK
# DATA UUI1z5uuLLtiXD8V3l07Qc+NXmwYs4FU4W3Vw5C3vOqNvNGYt16X/NUOMl5BQi1PVLmOjWpZ3k+mbjQx0w8uuKZ8ReiF3dN9xfO9
# DATA znC1H8svBexAoMDiaEJ3l4Lc/Qu+LGVhGUehbLqhIN7Q8oVzvaxlJqH8KAp8uEinSnZf2aZLdkmaeCzm2ZjGw6lsSL8tQZzTABIj
# DATA BYOR1d5sNcvHE3G/CjEW/cCCSvSA9RpH2ktbkBkD23DsFQn3w1h2XWFLvGCkaPZQ8gzkLqunJY8LrcCDnwVkYfHKLEjoVabaOsbr
# DATA YE2N45FgrBAmWcRGghALiqyghkNjkHRsH0nzFGG+EAqU9ipiOtsHv5Z3CmRrmGraOtISlKxXmclOzthCPfLMdgG9J27MNozGyyKr
# DATA n3vDMxtqnOnpTM9NTE9naz6/tuZK6/AGqlXziQ5zumDRDBtYZuhbMDs5VqCQTyJZJky1FZo9xLJL3PnePHXrmy/5yn/LOZ27r1IP
# DATA Ot+w9LFAhGuOcDXlhJ91ZlEuhAP+Ni/CPX9cT5ppJ8FkQd51NOqI+W30r+7+ZOG0H+/go0JcEDe3nuIvnJYNhMWzYyvaHpuDgx+G
# DATA Rzx9gZ6zMczu85KdTI5GZlEQ/sR9Cml8JMuLMncCjXAcHvDcpeQ95OWsqbag1D3KPkOthMtYnHFs8MyvdYVYDycrTdM6NqoE85Xp
# DATA jafjAUJN46fYui7LkFK9rxzuceXGU4Ypowp1EA32Z9Rd2LCyfz758uTXjCUDQewb/vwnoMsYG/Z7EMXwy8mXi5Sy/9X8+Kvjb4+/
# DATA AYrs3/jC70++PP4TLhW84z8cf8Uosl/jO27g1538Pf0BiOx39DqAzL6hn79ilNm3FMB3+O3kCwrmW8DKTr7wKIyv6MLf4yLQaI5d
# DATA 9kxYh0gbT73gD2G5cl17XwGRNJw8wSpfOIoKcHvQrHTCc8dxKNMfDDI0Q8VRaV5Dgl6GNxtxYKxNPosHzEalFh3ybk6aWIZTgaRG
# DATA 2KpPndlaapnApCMZKB20zLYVrQ7jqtFlc6VyeeSybiznMFNz54/VFa6oC/QyjHvmTqp0UhMnFwwv43l+nPIGBDQH3hmmo+oIZpuV
# DATA 2oVTzHRn04v5uXAgTqW004+6M9kmMhB2PCQ/GOTMvZjHaq+eHxSH8Qi2djigyo19JHe0p5fRGWKFTSIKWEAK8QhdsJiByjKSNjkw
# DATA +OZNq+ZqEyff1K4LX7Y28o5e5iyAC7MANLds+4H/hXAQXeWgf9Fj/kZD/pYj/qUP+FIfc4m36WU3ovlcBrcsl2Ivkjl6Kh4ppnB7
# DATA SS+/b4+zYdqnWO7zugkaXYx9msYyYsTRMBxzwuW16KPk3ADVTlCXsNSikUmyX5NHXKn3nhFnSzfElnHOqUrhUXbM8DoZ8AEEEXfZ
# DATA oTYMqAhSxNLr4sAPXv5klBzK6Yiu2lwKbNQ44qLuJ7MJ2F/MoIrb8QBZBeuOQSs0HjFuCsaCaCAwnsucIVAgp1GyHD7lOGaOY+Y4
# DATA ZpfIMdtwpNloyrOBfXx1Jv5ZLPxzGvgOZOZAZg5k5kBmDmTmQGYOZOZAZg5k5kBmDmTmQGYOZOZAZg5k5kBmDmTmQGYOZOZAZg5k
# DATA 5kBmDmTmQGYOZOZAZg5k5kBmNwZkVmnWgkblrCCzXi/slZ8hkFluxXlbjlmd8qRc69frzYNqq/Z2fR5BVonqnd5iTpZ9yspaP2g2
# DATA +HMVkDH1uUYZy5+bTc+nHK7WykO/WS7Sv+qzrz/PQb0o57u9yjKoV6W5EIVKQFEoVz71G2XP94Fg8yp+eerDbdw8DR/WCMJGZ+mb
# DATA gvoCDs1vBOCSedVKsVXz/HoNEDQ/oIzzq0x+q7VOeV2nWm8vp5VZELUipgMhBPqlRnutJSAziksGMqNIGZCZ4NiyFlCr9hqVjfO3
# DATA vuRVlXIje1XV9y/xVVUhssmrKvXGJb4qqNipapYv8VV1RtHpVFUvOAO3gspxl6ahctI7WlC5WqVebXbzULl5hNxSqFzkR41ukEHl
# DATA gm49alYNVK5T70QdCypXpfc265cOlZPdhUVZZtDDXJVnEJ5enTK2S1PMP/uZeSjcWxF15nFYWKS/1ZbR3+D/bBwcFuri/1QhD8PN
# DATA IG+lxjq3pp6eZYHOL5DY5r0unwXPpiqZXDgsbrHC9fVX7SZ1YN2802s7O8xjdy2WqlaD4aysWmPPLcQ5Py26ROvQMeYcY84x5hxj
# DATA zjHmHGPOMeYcY84x5hxjzjHmHGPuBWPMoS7EU5rhT0JosVMFu2Owc3t3PzNzknG6x/VEeik+v4yrH1ktXxr+3l3T7OPezl/wo6rh
# DATA 7n6muHRauQhiqHLmixFHY+6qxbi887m8ujuTtec9O6AfCe4OlzIEHnPpZEnHvrfo7/7ID172A0RHh3ZXAmjPaL6IQjUxY7lZVqAd
# DATA RVE3Be9OPwNInsgQpEZ7qRcdSgcyllN5IvZFl/gEYy45yGicYtzTZv0EL5asksWnHZ7Q7ZZk8WFnJywcFGIqhPBlZWgf7P5oJ6am
# DATA UX6tXn7F3y2UsemLWz3Wn/aGe3d3hnf3/Fqt/NqHt96nKslHLDlUZJAyfDifeoOE5qzD2/Xy7g8rtV2agXVZz2qnUvjwVhl382P6
# DATA meEP6cbFm+5kNUeyHDVgJ+VYq6oD59Eex28HqWfU4L9/8U/I2PQOrry8t6wwd+JX84X4mh+8Uta5yaHe+Xy39EkSj+hZBhdKpNXH
# DATA l5e8sheP4rSvRFH9QBcmTsuKw0UAiD8dQWVCcAB4nqGHO3MVpqhrxa5dLajxcD0y2bJLkbzDBU4lUdSzCnr+tXUmI7c8NJ4snM8w
# DATA DpIxpA4da+UMLW6hQ9ZsRV3pzLyLAtfnoUvTp+hnrDhK2I90mPohGnARlsE06oNoTinCKUWsV4qwjik6vQinF7G1XsRKndJL0ZF4
# DATA MJtmDYB3bWlNTxnZjajETZQxugodezFWRMZ9IlbMnHI9LmW69fp+03mZC0bovdx6RS2YK+H6FXr0asBlRfopTpYzD8kIe++okfc0
# DATA JX0TjIlSdiVT0q+Vl0npV20p/UalbGvp+8FqKX3LoEH0OeI0MaFZFVervJx+7mYr3+wgFtTyOWZ3q2Vtf6zW1a9xPGvB6XfWOcz6
# DATA kjAXtPf1AUZKNx9EvKuMYmEGoeXQrfKLypmMCYVJA6cpX27a8TGfCblyei8bz3golAnIXevyXIFczGsfYtzkFm+/Nbt6OS+Vg48e
# DATA DbQT6iZyb87/lOE9s3JZSUeQnkxhAp5dJMK78O+J1I0yVrQlbytnGI2ZLk3oLLs/18mzGQThj9wtSoCXqjBrz0ByhvU0GG7AYg6a
# DATA QbBKgyYvOmNTwRb5X8s5YZKBufkDRkK9QsG+LT0E2RCwU/kGz764Rd7CcPMSNy85ZV6Ssz/d1MRNTU6fcVyrxB3GeFRwHQlkziBT
# DATA uXvTTEQEeMCaT6atUemFKYtcQXCKNceMCFVBlNOGoTgujRCaFmuYn1zMoRewzcbGfguP1jbAhK/5gQjPRUKYhasU7ZsSQxU6NVMa
# DATA ZnRR9qSfzhDNff5tlh7RmDtiphclUDqLgoIQyfRID7QMpOfuIn2iAx33k2myPwnHPFSPIxjSSt43nrD0mCQxP+xNQ8Yqv5dMRFlX
# DATA jXXzcFNBJFuWn6RWzBELh8YdGfq2Q4VBxjZB1bGJ7x6rU4dAkUMf7p7w0wQr0Q9tvCg85CAMsNQafHvrYh932apbG/l541FSYJAC
# DATA AhFODUEYKv5TA3rusCCcwl9oTeJMWU9YtnntPVUsbXTZwieweu1Q6u+aNN3DDvtRAnLrfLLETMhzYxdUFU1FJrPwAdz76s3IVzLb
# DATA +iD4KmSDZAH/AGAvIo+15A7LtsGoKaASjSQpYN7Be5vMUpUfKuCY8uHeQRJ3WZKaVdoAUJAspQEqYWLsEFJrYz7pxrtTlk/pOdZ/
# DATA IzQR5QCXSZmOMxbUc8LVSU9mYdChGw6TrjRuFB5fNmXl6cNzSa8Hn7ouO61hLWVY8MazNlko1nOsP8eNMOzCAvImXIelstLYxfBi
# DATA fqUHEjsNOmRpp9Qm1yXxEdDgCu41xSBiJRGEMnkh9QwxtL2ou6O0jun53mwwOFK8FRVTduOkXFEl3cMcqZCVBaVPOOwnSh2ROkjs
# DATA BKUinvTRDqXA0MfPI2rFMH3+7GlHC3O29MZq0M50fq5N521ZYdesDm3v+V8PC3uMkUDDLtmokvq+nhZ2c9SknwlJ1dMIEtm+f83y
# DATA ukioWF4h+6KZYvOK40uRYsr9xmreKFTehUZGkNSIVMyaZGC7Q6Ox7sTuvs/aJcIVo6kK6xPLpIneR7/jnjfjzHJG7wHJ7BHscqGR
# DATA Ub3J7pWZCWxa2Z2ewMKLIUV2pG66nQxWNU+xl2Hnovry1CJc5mBciwmBK9aQnBf0x2GBsQzxeIIanUammYmCc2imq7LNhgz7Ie4i
# DATA OzfnbSWbG6LFthY6W9o8hZScmrEouTZwF9bZFmy9583Ky7Bmh1FbiV/bVLP/5fjr438pnvzt8fdMGfvm+Lvj3zNdjD6d/OeTL46/
# DATA sgljJ1/iyiLg7P/E5ePf0cNfM6Lsa4++fEUXv6HL34FMdvw7j+/5AzPO/kHuO/mtApl9BZIaveBL+ve3CmTG8fkKcTr5OzDQmHf2
# DATA ++Pv6Qe6/4+Obfas2LLSyNHwtPg6L1kZ8ibWgWgOJ+riPHlLKLgpWj3iSK38p1BZZIa8eI+SA/byhJPMq2SRENE81qLM3p6PhsOZ
# DATA 2TZt1lFcNc1sScFcHtFMfCrpwsvV9fnbZQeBufthlNII1JEBmwvpgtFm4l4SPX+4VmThj6kFDmy2UeFdONfsnmfpnWczA1MDeNEY
# DATA QjqzAVM42kf4G6cplHsO1BOJoNg59x/8lO4XTfOC5lTo/S4GYsL2zwHgxR5dHCzwzDasmattnMVmd110sw2T4jhnzho4qzWgsWZn
# DATA MwJeCKfWFRoAlzH+bzT8bzf6X+HgL/VzIScs1Nm1tKDLIJstJJLpZpRV6WK0wDiTZWWPqidq6isCeip4bz9+/OBRQR0sVSvDXDK8
# DATA Z3RC9gOv7HAyMELDKZHRlCaqLLXnQeepHnM3xZuZquBRXkMZLG8AIGVxB5izzAjIA87Gk6gL30jeKLCNgQI3U3QWHgyMUUeZB2wV
# DATA gEMl5qEgpzj+Kb0mo5uxUyU9Svkopbqn7fhmjm/m+GaXyjfbbKzZaOKzlYF8tRb/WQz+C7P3HfbMYc8c9sxhzxz2zGHPHPbMYc8c
# DATA 9sxhzxz2zGHPHPbMYc8c9sxhzxz2zGHPHPbMYc8c9sxhzxz2zGHPHPbMYc8c9sxhz24O9qxVa9XrZ8WeVXuNXvsZwp4trD9vhD7j
# DATA zFWZx5QwoW3VKrnDYn69ks/1qrCcJNubuYzrNqMg6s3hm6rNIBBU1zy+qSZZbMVD3i3xEPZVFo/q/KG1ShaN2jy2bhkvrG7xwvxW
# DATA 0zCocoS0v6p1m36julhzmjWqOs2+1DkreWG93eqES/lp65JXEVLaJSWvYtG8Nk4ePXRhyasK4+uSkldVT2+VPHroXMmrVio3opFU
# DATA q83LayTVun+ORlJtls/dSOzkXXgjySVv60aC5J23kdjJu/BGkkve1o0EyTtvIwn85o1oJEG1dnmNhGJxjkYSNOrnbiR28i68keSS
# DATA t3UjQfLO20js5F14I8klb+tGguSdrZHYwNZy06sFwUGt3q+2agfFWn1Y9Ft1r1Y/qJ4GUF3dCM5Cw2RL19Aw2Wi2aJjVdr3SDM5C
# DATA wyxHYc+3aJjVetSsGRpmu9PpdjsWDdMP5OfLpWGqzbwyu7OcPWrZzfAxecJOJrrtVGvxGvuSbRO5UDF/XbxnfqvC4pJZk5fMSk1s
# DATA lZFFs1yoasF8bch1Xj3LP6Zngcs3G2Z302xyfxIOc2t0pyVXPbNkeX7xBr1Sv5Dni3dnXsRVOyTlRb4UkbgCFgLBUsMi6lNVu/xy
# DATA QavVggdmO3gne4yWpIrdhgu+58XtQiu5n47W6WidjtbpaJ2O1ulonY7W6WidjtbpaJ2O1ulonY7WeQG0zkU0537cVgBFrM7B9FRw
# DATA TM2goiu3/XKtGTTqd3JzFvUYHx7GYxpxSIb5bIwrL/t4slK7o9iYb6hj7NAPGE37gyPDuWJEIsWE6tWb2N+/U2Es4lvx64JUfBfn
# DATA zOWU8ngwSz0INnvqRfysitKq5+95leCH5m2Z0I7MSykPDiJGde5QHH6ENf7dZSHZLEPrnKkThHGCMDlBmMVDx04dxqnDnF0dZqWS
# DATA 8mWqxujOGnIQ0l5QXKzkgI02vPPGkpC5OTpmVwE0lKGSQR8ykLEKB189BSSon8x182kO2QY3wlKQoG9xBPmmsr7T4ARX0wTNcA6W
# DATA oPqMsFmwZIxBUSfB2/mb+PXTgIhWcCYp9jWTmuD0tFS2SIZYG+gB4BUVk2DnvdPjq58zkTUXrJhulukbxlTbQdxOIZQIyZHMbqGu
# DATA axxHp1WXLJAMPJldMlFvnBbz+ppYr4T8mS5AT5l4PFSF/MxD/5aR/oyFGJneDz0T1TFheXDz6Bp5HdgGXKThkOcAvDzDgjBqrtmh
# DATA SRWrRTPUBHsjaXpT8A77VPnIOJzsR1ZoKnd7Pepr27MJfBt4jiZXkwgKTfFUC/wof7XMPFKW5WYlJqpSR2Igsw6mXc9K3v1kyG4x
# DATA 6voKSqxn1DX6T5nokprMdeWJcKJ0kTJbJoPMDileswn7VpX40AbUwOdNKcYxT9xEYMVEwNn8L4TNvy3p5KYoRdo7JdYjT96KecQU
# DATA tURej4ZI3IhVe6htDaO17JPrk5d8ttTVTlOXntvjcRngk0UBzYuGnyzTIV0KQMmVnd4SIxV5GeDvTdjz2kRYegereq6943UxrY2h
# DATA saXctyL/Ma4yZsFBgERE4zOcSpkrc3MTHOajbNqt8YpvP37v3YJ3/9GjghqHpb3wsKC03AGxlHmRCC2OoRIaaiVVVmqkUjCyn3Ga
# DATA zRs02I4beDzFsL2GqPhIOgPZ8LYeFnnPioSqxDpF96AEOlLyqBw7ThAlrBuB5heNOlAEHUUUP6XHWqDaS9W1r5fZRJ41r8q6Fs2Z
# DATA 70BOiboWnBVrWkdbwRTZ4FYHDCPxZwiMFGa/aN+zAT05UpKYKpYl74Hm1CDmvDqmO7LQ64XxYDZZR7N8KMFg4WoVz/IFssDt/trZ
# DATA 4M4GX2qDq0riPPHOE5+z7lYa7zdHv53rNEbqDOcceuIpNB548dXEKTbuJTxI5sXHtQt9nn42GwMnWPJ+hj3iRwbRQnd0Zx2IyAwx
# DATA FhtpY+NvZ6Ix2zsbC7lnugXSPPH17qva8HuEY97csKFfkSoAtsw4VF/w6m1jJU6l955O8FGEufGqjjjryd6YJDQGU8PuL73hpzKm
# DATA 90BtXnHLBzDZkErR4maxadx6G++8rd8vg9F8NJShqgw4Y/Hwm7p3f6w2J3INLngYVnrU9ydUZoz9pKo27fKdaowoeDIYF7TUNjh3
# DATA wBSnfQm3q6K1Ih7vhSOqU13bFjSRuZdJ4M/9LlGwTTdjf1GJTiKId/Pigba8To/Iz+LJdAZFdZYSt+KgCpjNPK6tLCnPfcokGZjI
# DATA /GTMiirmBqrk0ZRV0sc8eFIGDQa6qqdWfG6rgrqtKt0KLv167PcjbedleS8mX9gd0qCvZzkZ20criStSe9pPZoMut0sxZ0ew/LDx
# DATA HFMrUVeXAi55bF+SBTxIjoYcBNnn4FmHEIe3ZOjBov8kafPAqSTmZyNmIaqQ1gHBR8mh0ivXpnM47evofzBhOXuq9x6Lm4izm9db
# DATA tN+Ync5kjVMwofY2o5eizo7vwQ/MSM1sXCChAFnUt/PECKT6ERzsNJxHI31vV7Ees7XBdYl5T1zRKj2hiOfDr27c+8qzjojp9YyM
# DATA q9CPBmPVn8mCp9UXsQw+DZRJDqowjsInKGHpMVH3sGbZjYZ4gT3DUmAFCkXmg4yFRyuwp2bKjrHB52b9E/UzHm7IEH++bPvPP//o
# DATA 8w9Ht176wfP+H2V9NPgYHUY8mgGqOj668Hdg7bJeq/1ArRvP/euXg6Dyg3L23w/Kvt8o13/gla8iA2Zoc/T6H7yY//3lX/7lw5kQ
# DATA IjrUgcRdHmdQKW6lvBe5yNiPrIJ49999h3oNXuak9p0MuryETw+UKKyXRCqFbNt9Pmyjv39C9qH+nKQv8eiFTn8Qtz11+QF91bdM
# DATA zIPprK38M/oKjmRhONDfZ2S6vPTSBw/vPXjwxkNsoL5169ZLfMbmJbXBsif7qtnZtEOTyW70Si+9tcu7GXEy5BYYfLepV7wNqu/t
# DATA ziCmGcytOy/JVuteWkI+wM336GjU2cFDBe8Wzdebt6wdqLfYKVRE6MUst27t7mr/Uil6Gk93/N07L83v+8xHjc+RfaweojdQ73g4
# DATA 4jdnAUUd5FbB+7mKzPJ3f1R4yfO8z6ZyiuQVn7c7FIbh09dnPex99OvVZq3whKzMR/H+KBy8cuvRO2/9zTvvvnurkE67cfLKz2/R
# DATA dRoebhVujeMx/lHfP/p8V2WP2pgaTSY09Pzyl3qjasoB2hd4sVw2vq7OEtlDvJc7raWf72IsmCbqWIXKfx0NfvA1LqgjfgkORuH1
# DATA fyGHh0px+ijsRe+QXbSPQwq4vYT8uo+V7F3cOXfNe9UrL7t8l0/bLE2DvqLieghDZkfFd/6NdH92ams+KO/zl1CJX3qJptBwU37M
# DATA dKOdeJSOaRT+WAqdJ/+7r6CIkQW8go5LsAH4Q4mtiRRTqJ1bxVu7+GEQjXbkQUpI4FdwDU9OohL2E/A24p3JrZ/fK/6PYfEX5WLr
# DATA 49LtV/5D8aOXb+VfiP8mIaZyP0PC3kDx79x6Z3SA0z5WT8LP3NrlZ9RAvMctPZeYXZ0IuYUryw7V/OnHOKlLMa15P/KwoVf9sz4O
# DATA HK4XPe2QrZvKRFLFAPbmpIveAP1RiXc/7Kh3oup8jP3VO7u7uTxNKabTcNRBVeTHCx5OD5jsVFd3qdp5/ka5o6a6CmMaTVTs9PU9
# DATA Hc+flz+SH/SN2PMtN/GhxFvvdKlYbqnHo9FBPElGQ7U33L6PpnO9eJ/u/ezzXbnyxuhAjgTZSZ2vBGGxRzXgo8/qtc/pZhOLXV1p
# DATA rKyxXj6XPdYvu6rxnCeTcBpaDrjwV0zWpdOIR3YOZK9YLEa+v4CjtxzJW2Tn4WkJhi9M5i88LZfnLu3dUntW5Fr2vuXJ+ukonY0x
# DATA XNHswoqmShT+49OeH1PKpKfgHYM79JqC5+/OJ2Z5a/34I6vZfvQjehKnVk+Lmc5wu/rQc1bMOMtLNDxGo646gGra62y4g0LGLSWa
# DATA bFD3xuf8UPZYh6Ds4adR8pWgvkHzfcOKxrIm/FdYW4JjwxsqjtePk84TnK7BP1T56MHJEU+fCjJf7nB9xEkGFBw6ZYHpkelfUkFi
# DATA Bxb1vYqWB1sGc1qm96lFojtCP4NLSs/84YNmyVBMF9N+iP1X0lxN77dHkR1FfFEcWcp0KT2OYLuEk6Mfs7BgMjliYbv46d4tevEo
# DATA 7MxwoNyM5Oi8aara1TdnGUil9rGyYrhXNbfsere9W3ZNM49on3mC7iRJSyCE7ehwCrjyk48/ePiT99/9T94v5dv9h2/ce6y/vPE/
# DATA 3H+34JUTID1MmJw6+rnX5dCyV1D3dCiRp+YWhcN8bZRraqBEOyx9QgW3o6rMy9w0s5dM7YRzRiue2p5lJZaowHZ+nrsN/93qci1B
# DATA dylP4VNR3Lv4aHK9lOX6Hg57wbos4a8aDUj96GlhMehiUVUJDl33V6/gafON32bMaXk5TbOL3Uky3rsHi2tZuKleoiH7dG+U0HsO
# DATA i5j5xgDJpBIKlVwRJXeLezRTkLtLA0QsqYrgSW3z6lB0q8F3mCl6wMfP+KIM7HywHxXgLJjOJtHHsoVy7/Fkpg5e649ife5VywVZ
# DATA N+Xru/mCtFqMKlRtRMFPNd7J377ZcKXDnOsBV7bQzbpJtsS8mH1iU7uXFPtCWfTz9dGqfmyUSaaH02nY6dtx/Wix1Jb99/+z9/bL
# DATA bV1XvmD/zac4dnz7ABIAfkqWocBuWmJitmWJQ1J20hSDAolDEjEIIDiAJDaNLjvudHInrmTSlZqa6qruvqk7DyArVqw4tvMK0ivM
# DATA k8z62t/7AKASp3vmdu5tizhn7332x9prr7X2Wr8175wvT510icxzBez55/te+3y5coUlA5KhUe7sjUryS+Tk+gXm1lIyuVPB9BIc
# DATA gPmIfnuELh9djz1At/XEht2YskTDU14fOMYOM3d5Ep6mhlX75sa7t+/eujVz5aAmaEmxmma9rqjl+g4COJRFA8CTqCRkTEoRcm6l
# DATA YdfWh8dk1d+iN7J0XAxj+ZoteQ86QFWEbhiT8r2wCKOoDonw0RpQDGUxqUj/YNVcOuEwbIrbKBllBsvVpD+VhH+RgiHS7ENMw5ls
# DATA 0D8IxKob+pac+Is330xI7cwpNaiwWttgXUvu4KHdSih1T4LeSz20Uh4mcD61BiDUeILIDhn3N1ALS2/30Y/bUOShtqEf0POjzvA0
# DATA a6e4RkBozSaKA02Q3xpJ2mziijWbKXeal+8/qSlxiFHsp9k3Yfabz/63CgLh1WXP/odWwf+y//0l/vetlxbH+XDxoNNbBNEhGZyN
# DATA Tvq91YWXX36ZgDs4Xy1evvDFGN4x4I0vXlf0B5lKeqscuLaVGJWQttXtAluYYhXEa4qra+oX+jSpv09aOdoG1c8O4oMNLSPgi9sT
# DATA +QZR/zwZjzpd/Yt0CP0r7xZbIWE+tEGyNbTtkb59cnQy5GR4+gHsN8d4Sb0fD7vQeWaiagjwjPRA4DF0j5KwIj/maefT0xykckLA
# DATA fK/bvA6la1B/koMzWiK9MCS0443KMPthJleBODesgOa0buq7dwfHw1Y7exeBD9SHw77oIwqmiU8udCgrgZqUG8sRc9rIQFQxqUow
# DATA Prikqh4f/pbhhhQeKmEZb0gJRQfRlByq0rJqj5WMAZlNxQKADj8N1mT4GyMMjBkpXYqaVpouv6p18mZ+dor+MiVLrqRhps/+9dmT
# DATA 5Nnnzx49++Ozp88/ev7zZ4/h7yfPvkye/yP88ftnf0ie//TZk+cfwrPPk+cfPXv67Eso8vWzP0BxfPHRsy+ef/z8F/CKav8Bf9YT
# DATA 1CNQsuceyPEo3eG4x9opCvUl/pGLDEj6bLNvS350ddpQ9pKjIptIBqIHz3N7fDrI1bush/eczVZ+2OmwfIIuZ3jWNlaUssY2mXaF
# DATA lGNCdxKF9/R9ZB8DreXWjJoLogX0vuGMKCI/eComfgRUS+yWu+B4Nf8ANcgGaY9Fqie2dHgCFFASJRS72euXykwW5WI9FWcx+vqo
# DATA O0YkmuAz6Kbsf8WU6uP1AiUiU6BVvM62zQfK0IS+BMIFaGjuSLTK3zxqWxq9M5+i1m/ftNX6m5vbGzd272x/3+1yoGY747C/5taL
# DATA yuBSl9LER+oGdXiwuPNqRMA5TUo5WLtxj/YgvZQNznfLYqDSZnG0TgkiG5qgVgsM3qU36sZ4tu/8qu6fL1WuLk+s9+U37tXKl+XB
# DATA /vlK5eoq6kH2py228D+ffQHb/3ewyX+MDOIz2PFfAgv4Knn2KXGCZ38ElvA1vPwaCiI3eFSBZ/DkQ3j2KHn2FEt8DH8/1WZsYoVs
# DATA KOwiHEpJTQIcVNojsonHh9q9aDKzplJUOs92KQ3vpegxmtcXF5H3yLzqBnCrL7YGnUX4Vrofn+elK0vBNPwfzz5D1gdc7hEyP2CI
# DATA PDwYKcwJsUwY/1N8hwzxZzQZX+J8wc9nXz37CljiE23rBjWV7MCOtbSSOvbs5eTbDbFBU/Ey/l6ZtT7Ym6e4Ok/xw/j9x9jNR/N2
# DATA 37B4Pgue//L5j5Gt68UTG4FlwSbrC1uwqaO2fW9EGD30b6Ccwzj5hRCBc+Oj19DbPU6Te9fq+3ZzarbOWIG3bbWxpXzhhfy9pdor
# DATA rB9/S+79YHH/crkEm3HR7L1a8x+q8PRSefGNVIy9gXmcG0Q3vh6COh2TMRlm9zytoWJfq6UT9gA2r6jK3sq+oiSYtfKMofvjrTtb
# DATA m4mHIj+qhnYSqoeb+fmvnn1ZMRxA7Xba+Y+g8CNsCIoBZ3j2GHmA8AdoXM31H55/AhT2NZInUi78/qU1qwxkGNvJPNblfdzJatz2
# DATA FGLNTk8IdfokzNgLNCF/gK0FS57QoD4XYQd6/PwTkHLsHoshSi4aENnQ5nb8NsbmeFgX43QX2vp6WacPV4aCXJdNgDM4MZXGX3Sf
# DATA BUVwMxJhygpgLc1gkZaBLPE5XX9AMfq30Qg59JF6KYXz8FD6DQ/j+ceRVfvq+ccwJ0TGeCx9RrT1Ce/b+PlFp9N15x2QMUzYE55I
# DATA bDog2eefJFwCH2pKkOWmbsdWG7TU0qj/ftZz17f4AhvYxb3a9N/AFewmfZGee/4xcnYY2frWZtVsxjkIQkZUSte3tppbd7Z3G6tL
# DATA y0v3etsb79xef2/93Y3m1vrtjVvNu9u3GpLGhqTjB637WX0VcR96qbMLU1MTOtPcvfP2xm26rKBBsCi+eXt3Y/v2+q3m376329zZ
# DATA uLG9sUtFRP+tUdHmSfawtIrSu9v+vd7u9t2d3ebW9p3vfb+xfK/3zvr23725frt5a+O76ze+37y1efvt5sbt9TdvbdxsENYsXdTw
# DATA aqHm6kthsRUiW71YkFG/EWhbJaDR4Y0mQ5Eq4NfVK1dWrwRL9O/MOw2zYdJ8/nOmMKBgaAtfcn13UcwHVO/ZIZjMefOMQiTCPU1M
# DATA KCyuTJEGgaLwQIQuo5DwBRDOV9DvJ8hzvnz+SxEG5c0jZWuJCH7SX+uKr2Ru6OuuqHE+CS/LdeFpLgK0Gnv7jnyOV9/xa2+6wj7U
# DATA 8HTTLrJN9/ag1j6B2VG9Qpav3FqbctlWsu7WBlk2zEHHuZ8Nhx3Q6dPU2EIYRZJMH+rmto+exZ1DDiwg/ArtM6t4aHKQoQMxW0FI
# DATA SEFzcMOfNXR6DWfuNn/nHbxF0wIpN4AnMtRJXY1H+k3WNf3jpbBscHJ9TkwWziWgHOA5T5jkf/Xs18RZ8RHyWmTFn6EpArYCCCDY
# DATA aFWVfv4Lh1U7xzEtAveBnsr85eE8yIh3shFeoeeRyciZloQSZTOpBsNzOSGh8SuSa36PnUPpwTtUvpIB4T/wW/wAUMzEfQQbHuQL
# DATA OOCwEjSHpxVO2BOzJPF5F7eO4r7NM/NyFHwBffkFnxvSiWBYfAL7CyCiuOpEGSlnOVDUemjx6iDqri4IfCxQ4jVRN7RFsRTnG3vp
# DATA zfXd9TfXdzbwNEr3yzVV176UKb2dnZHNrpIE1kfve/p2VVZcvYoetLBWSKZ/oJVD1k3M8AkLICij4UMjS/OCgmQJrPPzxOm4ka2k
# DATA H+pPrS5rxYO0SItBIi/B9See4mxTfKL9rmhFvF1Aj6UJfoKBOJm9G7bZnQTKdXKaELTOeV4NfOdkLqXVZTPetGXF37oNw7O2L46F
# DATA DUogTdPNPo6qZJWff8+Wax1G8gwuWGl6C3dM4ZDo8rDbIfgfmH36Uy0NB2DhE+qw6j33bJ0rqYOp7JkxqRqbMSexj+HlJpriSv60
# DATA kU9XWq51WcVG/U/1xz205B6C+80OF1b/KE2AasoaDjynwaSbW+vcACqi3+32D1rdza37V9VDr9cwOE3DUF3NmEj3+rHqUjjxQuEI
# DATA VS4BvWJkxKQE5TJNhyIv27BMCgwWqY17IHSXLqmG+G4AfbzwSJP9QwZjKm7zLmmJDAnFxiCzi+OHFTHJj9gwBnrCF2Q0fxo9HugF
# DATA nwLXlRz1mFjsJ6Te2RwiYfvEE8uqZh0IzrZXMxI7JGQGXvyExg7CVPwK5dei06GAu1nngOqWzWml2y/MaN3OQjkuoKftCeqC1sFV
# DATA S579mk/ex9T1n9GL38tYP5dV/T2tBOkvN1DD0OO6vbH73p3ttz15KTbFKl1HX8Yrv3NyrixJ8TL6zrLgeMgidNM+8TzBXoTinI6r
# DATA 4EtGZgkvTDAiqxzUYAG9sBL5x9YXAq+h84nDvbVVMCJqh16tVJpZX8gHZO3/OSE9nNXTJ/oi13b9dEw2WosiSepD0nmfJm9vfL/x
# DATA 7vqtuxvKTgIPPE8d0gR0/mtbKWB7JcbQU35dVAyizkbQwpRhRHv+FV2yfUbC1tdslfiIFHVLuRLbLFtzUPH6fTqHUkKurmo0zO4c
# DATA tzFXXzE9nTrBnpoKf/7vovaRtZSn1loveuoNAGr/RCveyqMeemZfnKqYCnOhujDVL9rx3hbl23VttzRZFHJxGj8nFvdTZSMK+Bjz
# DATA YxzT1zx0GNQvI1qt2bZ4U9bMT1orV67ao2l3jjGasaE8BGpSpGy8bK17YboJS4cH8XtA3GSHJ+Pe+7jJSIzutk4P2q26utGjXAxW
# DATA 3EG5khykvj2de1TjGOUSteeMS96fZA/5L31Xw5GoTRwIHKnGc1eU935/FHr1yq1Zl5OVMMsbsNxKNlt0asaR4H0wndEDvLLGCvAT
# DATA T7CBuUnceWsdZm7n7js7huuilXHg3HLPESHCFjRuuWw6Q92cywBCRGMuyen2hAj9Me9RJijYCPqw5qtYHO6iPQ6MhmAfYod8ypfT
# DATA JEkvcw8vk8O/10u1JvcJjaDJS2PmvcKnSA8vu1OOjpu9TOQgrgQprV8M+w9IFAz6bnsxlNlsQo7QttRdeFUC69CqHpHvazlJSt7q
# DATA lNF9r/+g+KJEXQOQGI/djko0hSunmNTXlgxDx4WYjZ//BE+Qj4FrfWmxW0rK2KAZXIzdQ9AtcIwU1Qsha3gaMAskcHXPER3Lv/i9
# DATA FAmNe4mG/mlUWGResUZH00gCthqb4goCegXnvfEWr3Ecdg3dLsRLeJT5D5Wrd66fiGzjFNTSiiZZMjsx1dpSB/eDupgqAxi5fKhL
# DATA 1q7TCDkfoEnL39F3e+/3MFpfw75KjdQLLpJxf7vhk5hFXmRqV4vhrgA+UivAZ7lvNKFJUycd769wHsvx6aGRSYw+ViHd0BpK8fBv
# DATA E9wJvpIO8Dyk7nKr8yFVyeGrmDtiWOoww+wQ90a0BoqnoYb21PISwly6Xy7Hm7SG61FI2ehr0Zp0FChDAfZgzw4ZkWlDOjvqQM+G
# DATA 5MIrTe9z9Cd+ldi+ctcwwXPSJRmDdMtZCV2niCqn1LVYYq9zxCKBNRHz1PRnA20ce5JFJOWLOEpLQ0oIf2SPk47w6Lk8jSFrp/sO
# DATA d1UVmI6QOMgUtN3n/IG+DOEOm+J4iQSqQ6ng0e58G+r/lgNVWPI/Auf6LQjFoCo//yfDxdhUCcycdGWQzkAdRdE04OPEAzWHZNHZ
# DATA VbEGzinoXoEIt6eD0g0is1l66yDvdzGfmjVBUlO3u4gPFuY6JEAi73fvU6agvDnMuq1R537WHPXtOCkUBJyydKUahlo5In1VSytT
# DATA 5Pmfi0BsHABZiH+MN6w0s2TIwNt7Usaf/RbPHdZaHtF8P7auEdVg1aYhZhUeh7M7TEfXL6Ft0NZJx/8I2Wlxh10x3Z2rBaGAXjYe
# DATA DVsIJMGUoCwSINdqLBlEEcL5N3cziCZ43MMQX86j1G2dZcM8wUyuSetohDjm/R4lkCU/0esC1sJB6Iy2oj+kb2piDjaGv6kTU9Wr
# DATA nbVOu/ZRal7wcw4LqRbWK3wPr/dDIjbIOouJtqv7G6FwiSO+p1H7qnzN3ZfWQhg10KIssiXSCs1oPfAQlNWnUBDoqBe+Dfzpmhu/
# DATA TeMy+ihuuPNUoSel9eR8Yiwh6s7hzs60Kwe3F+Sd6s+svC6UbB+RRPuUdidKtdrNXdn8SNrAbfITcRT5Es0Mj/Ulj1xQPC7gt3zT
# DATA xur7Z2RzY7Ml8eInjiHC9YQxixW7FxXQIrXzAj1SpLK4imIdnlxu2sm54GgOcr7FjnDqZPKtRFBtGZdJgIY6vSo5u+rpFWwv0Ofv
# DATA M4hSv9vWqE1ETgv+mTrLCTuqpKBQT2aHf0SD8vMfqw5UA92So++VPKG+Ki7UZv/KjFIhNXkRcXMv1XOO92mGc8qo+GtOKZQ1UTY0
# DATA H3O9IgzqgJZHyD9idXX+2XCOneK5UKYGi5cqmcjrgfm09qIvZD8sOeFjW2wyRkLHuBZKWvU5ohMVGWtxm/xNCMbCEfOKjaUzHDUK
# DATA p0x7KSskar233C/7g1Dlo9KM/TKu9qoSpKnwl/iNP18XUYLDQc6h+bprqXtO1g3KvwRnA+F4ZyUVpGEFcnYN1oBcIWnzsVo7NP2j
# DATA OmTfNp3TCXYkwlwlaSKYgjLvTGhSsFiBTerXMOJP6eqDL40eKTfVJBSfHofWKJUQ1CVevbnnUAIo6pNvaRW5YAB/oSZg7w5TN0o6
# DATA 7us48ZgyNFNqa4ddjhpTtszwLTVYdZiDJVWsD1XJGGibYbTHp7ZNyJ5JYq1W19zLeFVwFuucv8fi84MAhy2YuRMQNU07dieHndMW
# DATA +VAXC1hW96S4pyGqRuQmcTr9vsCsI7Zhq5eMxTijjltiuq6XgGLodp85d4+/3G58FG9GfmYPrjhiCsnOjVySf4zu9ZIjI8dtz/es
# DATA 6CFrh2gAgFXyv3M/xLZp831lBb995+ZGc2d3fXdDx8NsbuzQjhUmSvBAeMJKZ8y4yMhexFxnLA/nbXJTAafGShxwPnUdSvTg3E/r
# DATA Oyr/+tKKE5NwmdNOjmDVblQYm/ry+AWj1NcKicc3JFYJJ9K7j5FeKVAYHY1n34OEU8dm/ejgGzQDf50s9V999VWjEetZtgPEtzNG
# DATA kRDk4Ox+pz/Ok8131r+7UUnGOSdGQH/AB5mVLro3EtsfbJYBomFaLTLSXfKjcX/USn4IJIEHOy3kA4oLH2YwteOMos87hFqE2bva
# DATA osVSWMZ4YMLNJRiRWUDF23nkTrjv7lGln7klbeugO5mkSc+vAaqDlGrBYkrPihaIylUCnU370HZbvSYDS6JduSnSfImHVuFZxpj/
# DATA w5MOpYG3XDkFc0QYQruBJK0MB/LDMlE2uUl6YZsVWHswuSaUB5UOeYVtiFRgsZoHHcRpozV90Bq2jT0B736LTcJsVqdgExnOtHKB
# DATA 4PHP5IJhG3z+wLejHCn2SF3yJiSlPQHl82P2jPGsROQnYszjvyjwKfRufGWyFRKWAyEXQ4oDPszJnpEJ5x8gLNYH916JQMPZ3vOO
# DATA cwmbFrFfT599zrfYaIQCiZoukj6OTIUoLKh4UwRJbGj3OTCZ8r3rpZKHhaOX9+74Y17ql0tv1O/V+M/y+XKFg/249jyDVu6f7Iz0
# DATA EV1fxIfK10zh+BRtNc1AXXILxhrUEH9D94gIJ8Wv94Kz4zdTnvdCka957JlynX4j0rdgl5DTGl/gi8dMAjwXpN0SejSAHj8oESiY
# DATA 45ZegyMJ46D2lvaTS8laea++5olp2HAwK7gn+M3U8f1GvCJQzX5EJCzLLfFGemRoN/qMrUkycPT9mHYDeZ3t9sgpfqc5BpDUT3gz
# DATA OV7In4lh/ykHpLPFV1GWwYLO3e1jv5HCcAQ2vQouGUbqqCw7flF5vm7XqARfMLdJPp1ahSyfFco9YPdQOJnTpmATwTvXtbN35n9F
# DATA nCWn7AATFOzeuSP8nvGH0K6aTje879PFH0yNU0hrrn5Vf+P6M2cm5QKDtPsaLIXflI+OyQtqLcb835K62u0Ip0E90zNgFQqHZPkh
# DATA B1Qa+9IF/FIc7waO1f4nsiF+xLGZHn8KLnCe6HhCn3NxbgXsLyXocLYfPtlh8Qqhit3N47zku2+RxNhpDWQiLqgFNPLuNpbUTk/N
# DATA lr9b7He6UXiue1kwy8F8/hvMD0+B9n79AwUWfhpEcnxNLOlj+u+Pnz0WGeeiczkYkFfFHic7Ed/0RsP0nBz3gjtvoQgnkh3pjxs0
# DATA 5Ce/NWFbFFdIbVInmJv/AUP6lIIrHz3/xfP/LsxbzY8KaYha3f7IcS3QgEgN6Dr9Y6LYj6GlJ6EY9YWOeRGAl0ZB1Ji42G9tScCg
# DATA BS4rgsLqirI/c1Nkdl5beu2qmpXDE6Yb+g771/G92z1CVrtHXisEp7ofzso/OyMuIIqoNfspnXzkjEgPrDEU2e3FxWKKcV7bvguV
# DATA KPGOdOLqoq4b+1FYAjZGkuV+xeZ84pI2w2b5r1aUri9iq3n5Sujsw8COGbAuZcrUti2VGUDGzs+d4VPHKoF2lGcb6OS7RWiS5bK+
# DATA /Sf5DEUxdJquIejR+9lZXtq7JO3IJ/btKrXs4QhNwfPdLytfPtv87t1eaEUaW68H7mZzX67PcXCEpuN4oJ3uqbJ7n/PVCLmh8u0f
# DATA eoSxMb8e8XULOq89lBXLx1TvNBHO/XNaAz6QmrlRqZo47MZXspFC+a9y7GzRrkauf63ZF1yaqyqUUsagdmdV+SuznE7F2Wg5xQOf
# DATA R2zc7ucCf77IzQ8tqAbbLbzjJayW6CJPcYHRnaVVsm99bQcX4xnDg3VW0lhzbE+tOOW7u48/Wv5md4LZASBDYVCL8QEvmi/H4+yb
# DATA 2hfAP8QVE7Hnau0sG+AfYqiyPAWNQIUne1pRXF6ixdE6/FIjeFjkilPgH/BL5ST/FV2r4eFOyBQJxkrBnP0WnXEoXNSEiD//WB3t
# DATA NkaCJQxGnGDiUpva/A01K3tmg+/T2A1oRXxrSfEgKMYNQLFFlS/1tUTRae+I20W0kh0dZWQghM6XlOVwFruaZ0S64WljKrb34I/f
# DATA q/GQnKd9WAtX3+gWj4qGS6DVuLa6ezxAfu7EWYchSFwoiEFy2sWxliLR+y5Dl+IeIoAznVyEe9fpm1ubmqwFXmpmHEqb2gRcxVSE
# DATA aTzYtNEgFaWQeV9A7SATyZcckYLEZqKdJFJNQm5ioB4WjHC47xTDcukr6ks1zID+OyiAIvF6KyrZM1REqSzG39Bi7C3t14YarYie
# DATA VJc1flFdlbGXw/oWoSHBr9HxkIHE1d8/Ejj0docew5piMgDEBAcZ5SE5yrXabXoCAll21Hk/jd5OPvv3wp2Lm/1nQP0omP6UYrVg
# DATA fb7gKFBloUp4Bz3FjUJbhALQsByBaX1IHpS/sHWmj62FkXXYkwnESC76yy9QG/QHpfRg3OliIg26RLDufHZPOrmwEMQJwSuEPsHV
# DATA oYsTJQfQLh74ejjod/mKG09MJStY7Q0xH2rWQ/pgYGK5g8K8Aj3oEUJwdjF4BxrsUeIDHT+GcMVwINbCEdoQ/zjO80uXYgGPvvRl
# DATA ElDgGWqpS3VR3jQoYYr2/fSVV1RssiZR+5SJcV37/NDWDuyUdS1ldzFsmDT5/VifJRUIlGWYK7sdcTLlam7cLBnG+aSwzOEsFqje
# DATA xeotuAH1lpwcdjoMlVecq/DojTKG4omaspbhGeEU/k92Qui1K5xzfeU4JO6oSm7e3tldv31jo7n7/a0NXFbkZrBDiJExTm+fwfYP
# DATA T7L2uJsN04lvNeT/lQ76/e4M0hMuzJKwM5+KPzcaSVETmgeVCzpgzTzMh9hG8Uvwy9qEvAv5W4rwy85hK/OEdoQ/47GrhRwTW/uI
# DATA L/A+J5y6JyCWPpXwYMd7avrhy7C2tC0uJ+n18G4ktLo6waN8TaadaR8XX6Nq/3V9G+y6aIX8oG5lviGZMsJdPBru6iPbIWJjP7Pk
# DATA S6zhWMvwwdymstmC59cxwfNJHJOGrpm/kBj9GcL1FNY9i/3PYOSsih12W6yLOV+cyhpgRnU9m6FTnlh5EdtDLxEQTlxsmT5Hjx2N
# DATA RYEZWlEU4d28udr9La5NBLjiuiLwL0UrpsvBr5TUgzd/DMx3QYr3qP7cncZ6QvwmdvhP3EAKVzkmLdfGMtXxU8joGsqBI7zea7A1
# DATA vJLYttHGHinzbPor7+uXxoTYsAtYmacicrflg0zwdoiuHlw82jV3sdhdKCWyQWHBLWb0jHRi7J0FbflbvqDGlpbuPb3T9H7m9TtF
# DATA /V6bVPXfa5Pqmv6xCi+uvdY62HeeqL+X2U9OfyzOZhjVYyrMZxgY8Si52PnwhNj/I3aM+CnioShXAIOn/kkQIbFXsAAoCJth2aET
# DATA 59pTop4sY/SONv/Xfb9RkiXYc1MsTkKDbqYXHdCJTlD6b6jMljUyTBlTFmeIQgevurKzqGhfeMKjwm7JrsVS8mfFPat3jOdVdCtM
# DATA lC/WTCs+WcIVlK6GRKGfQVBH4U2IBcRLimbMF99222T0x2uTXf7j6uTvxEH/noptpm6hkusBgOtkPKE9OxLOqsKy/IBpP+orHuxV
# DATA 8BTrcvxr8HkT0xrAKpuOe5BI7pHugB19jSeKtmeQI1jsIqcO5wHozp/S8aCOD9pXYn81mNTVqh3gE0IJFa6w6T76yti5lfKIQdqd
# DATA +CCAMDc4H/clzUjMYRAdCQ1J4i/P24mASSiCU7/Lfci1OT3xCiNl/ojOO3jLVnjkxq3Y4ZUjdnJWOFDJKslD2S+qEvhKu5cNekYO
# DATA A4BKMWJ7X3GN2YUvIwCs80zQ1xxAQ05dIix9YVu2p1xb207qe5e4Y4brgsxwyQxWuC7dK4Xhl5bfehB9pLOvFl8kmPiJEAMId4Q0
# DATA MSMAx8UGUv4M3s0IezqIi6Rc8/PdP06qOoN/K3kDHvM5PGUBxF/sMRY3TMIJQiSIeh3QfdoZFW1Juf5ouiBD03fxi26JeWItqA0v
# DATA ykJdOEcC1wICqs8dNxsnHb6pDqI1wyAP7pR1008PzE0//5yfNc263n+suRdDzRVSh4OqY9zSaaJch/TZd+iF/uN2Bp7QddyUMMTl
# DATA sSgdba5iXpnYHPmHxD6hUhvTm9zCOfK0r2yvp60eSODtBM0eVt44cdrnj6DrIiYzx3+VG7ntGh6T3Of0GLwQMrmiGvkFAgQmb7+I
# DATA E5slaPOji2CY/wV3rljcFWCZCN3uXaw5oBR1Fty1WkyUXc8fk5ctY6ixp/EUljl91nhXaf0EGwid8SzBJCa9Bzm4bZc7383MO5Id
# DATA Z9t9R/BVrVzAOx2BksnBXnAhUInzLXiz6STWidgdMy+bYyPCavvf0AVHBDAf+A7tpUmM8ykHAIUJn2HzWRMDuZrMnlQgV0mCXZBZ
# DATA XSj03kUa438cmLGegQ/Hb+gNob7n4qfIZvCj9ljm5t5wAL40Y2JMiyCSwi3PZWZJsKqUkbv3DXiSktXnD9oMoul0CB3NSiRm0weg
# DATA 8hGCzNBnoQRZoAPfZIeDINM5WGeASAQalSuZuHw0GHRkuFO3p1pW2/V4v0i4CglxvtDR/1XDRotphsNGxbjdInroZnhT3H/Qw5SN
# DATA vdYgP+mPwstvG/M5vd/vjk/VcWPcqUZnAzQxpQedXpuuy7jTdTvfIF708zrVE3doIrS9UOg681tTFSXCF7LFJa6nbd1lP9oBl8oR
# DATA TdY9ErUtcvzHxGUb0TB4T030g9R5ePMwGrOTyxaX1miif6ql3O9IDFeQf5WtI0thkvIvdQw2x5wFVAVBKV/KYdbNWnkmOavrCzMd
# DATA Lz1w2deTtaXA0qh16x4Q7rBzqB1CYQ/372ecRxIImw330gXfDXR65pnXJiZyjX7q6DX5Zrm4VyrejCPMdGyZVHSiy1zbF1a7nJSW
# DATA KuXkUlJaS6qi+MHzcjDRdJdSsoMrZ8Zw+mGbwRBS8XSpmMFoxxTlJxN4Gi24rkoOtvOodUyIpNJGbWiBO9dTT7hVGMro0cTJrKB6
# DATA PQRSlsaCrhpqmL2OC4WIqWmJbp+lrcvQVhmaqJbuB4/Lb9CLN+qt0/bVtQ9aw9Ora/CQzoljD5TJzI5CHtUg+cZeVLGwVoOX/vqP
# DATA BwxEXDKNu9lwzXM79V8pPT45HNY6fZNHapG9uvSvkNbk2GgKgLrx5tTilP60GSihVDR8go35SBhIXFoM3e3QhW3B85k5Nx5n2geN
# DATA /qgOhv2HZ97PKiv1Q9tBzXJvC13djIcbO71NAmo0aGJze9WggwVFo87niBF3wLE82x1MGWo76rpBF98uYus0/45gfAwVgjfFRlIS
# DATA c7mymysy0lIUvqJ/3Wsxu1ikD7GOVaK9jZb0PoXnFEg0Ti+dvk3sTWOr1DxizNCBf7AOypldZBJlm7RydNDzT8DchzRgScnETstv
# DATA OZ4soIO8USo7SaebFhxteNK67dqZOpomn3dxPf19dVQb9A8tcVsdECQRI/ZaHwlQRi4Syj3dAV4bEXRP9DwbQ67uSeSdPYVxyAY5
# DATA EobvCziG8et/WDX0KrPkZ6yytig3EXiFO6jCuBe5XHgPZVOY7wfoj12J63Zb+gLMUp2CiYlV1KVSLZgYbj7o9Hp4Hx0lKWHtZlod
# DATA xi4H/BwnV8EgJc5rL4bfoHq2P89o9Zv54mLtNfZj4aFgYTw8VlNgx/abQmjlUnFsr+0eop6W1REowwB1hTHDg4adXndmn+i5CX3g
# DATA sdtH/CS04tGX6xGH9bkIpvCr5QgVXZySpm8Z7p8fZTUn5RyxLxvzaydjomXRbKMneDeSEU+yAvqutsaDlity4Vtxv1yRlmwpAsZa
# DATA Y3eEmrLj5E4ceNzrSN3eln330Eh7pmwkpClRlKEixD3qiCcw85bUJ8xzoYK6OyubTBpwlouEVZeuT0KhdI74irnINdYBZ2IvRJde
# DATA X6j3XdrG9hr0h8eUqMTQV421MBfUZTqp67Y7EUVdvSyHbu/+FrnQ9uCQz4pBKzsBAupVxE1eKeXI/JyJKYXDqARSSChMpQ46CmfE
# DATA ERCUJ+RS+QjkPjZCuAJiKRxUJZBsQmHN/Z7rnUAx+1/QF0mWKop65Rny6EJ7GsyyqMi/AU6XasH3eVXPX5exhEFSw1YHVuQuf/Zd
# DATA /iphKYvrq4snY/toq2z2mLXtv7OjcT3u6vqI6vEUQMWKOCfR5ZJ6y5TiuRsoCGP7Alh7Gfl3LBqBSU9XxVzUxExSU29jYpcji3/2
# DATA qxFcLFNX24KRqdpNqi6akiB0njh41xeD9y3ElG+psMm41TSKWiAe8Axb8A2gEqSeA8eF0Be4cwGWR9TPQuMFdbslz70n8HKYCauP
# DATA 7jlBDOvzX2Akm0ombzBm+Y2FwmQufITYitAUPMeS+oUwSe2rdEru8k36aRIKI8I0MKi3ipTjpHZ8XTDO4bw6OEuy1rDbIRlLeHHO
# DATA Z3TWalvN9QntcQA6fGskCI4daLxzmkGtU5SO85NWu//AxZuthTALrt/o4n+k1+jiDJ9R3ef/lC6jc9CcHoA4jZpF8HxGF2Meoy4s
# DATA qQ1NIi6k7m6oqQBht616BHbXhTeIuWnVA+gGo1bYG0l8kvs90MG6foaHGGk41gJV0e2Paa+4R7z8YfsJM2BC8caD2oNUYqcVK9eB
# DATA ikvRTBnjUSQg93faT9AKqv7aydX2S352MarQ43thpBdh6JGLbldgiCSGsnwXpwA8qAPRdYoNnuIZEiIJ2UXtx6awaSDW6l8SOEKO
# DATA dzwEFQMsBhBzLQM8FNcNKYrqxKTztYWJUwyfMgUIwo0AfOIOwJf96lF4CEe8i3pCEIeeWsLDE7EUdqPBhZ+KJXrzPxYt432uZHZa
# DATA kVHagq3glmKysumrn/g5htGkPaMu0c5TGE0vlD9kSu4Qz6NcOfFNYWnXCfyL88bB+fc5PP29ip/7mmUwD0iTHhmkXCfph+8x3Gtn
# DATA DytaEszoarClEapnwubEsuG8nly7hDlw6D9THMMNbBS5fD99/jOVA/ZTHis8cNPXkgsOXt5EUHJU7oy628tKotJR1JMwZYZkqMNJ
# DATA wJKnfKOy1L+6tDQpHLiH2gF9UiZRQvH2psQG9a4k7E3RCBzwyxE/4mhOjYpKT1WcasKOeKEl1/YNaMl2mlBkOts15UhcT6TByTRX
# DATA ClsSbapzyQDS8blkZQIl/HQQdxtOqoyZPE85cMWuNciL0roJqBumYF1S1GOOfHhfquPn5C8mBSdarMCb0sjyG5olg3aG0nyeIK9J
# DATA ML3XmdJKGY28NURjI+VMZTR3atRqC2e/lmxQAjEUFqBaTqDv5AnWbQuk9QABO+gjIlGQR/eoFodZD+WtWd7t9l6Iy6GCoP1n0bh8
# DATA bcuXVRXifzkoEUL9z++fr2WpP5t/Utzr3woxlvRfG/QPUJuTNt1JfGXvsHiz7r6zGAEaxZQe3ht5IEKW2GLDFJBFg2EM3GGxSavd
# DATA yUn7LVnY9pZtUzMUwbRX0i4Ss41mr+8L4tcLVkxX5A5B5MnZVwja5O+5gV7o5kHzJP6oGFekTHDE/0uYIZwgTj0vdAkVk/knj3wH
# DATA UtsLg4JT8ccmsX2RvPwLbXWhrjZxL5Xkh5wA/eH7DFrtGgvnvz6pSRNo4TMITlGLoJR0zIG6A9KDdDEt8OW3st4nNHMMq/S0MMlX
# DATA ocRUrZpjrgABFR/s62tueSBy6ZzzwodBk89MH9qq4n8Yt1ZJTcZiMrCm0M80TtzXMVnyYwuImgNXyr6hb3qycmeKCZrXAZt9klgm
# DATA wNlTHDGlMK5GHJJ3vlzOMt4CuAy1FfVrGx03blNShqBwsHbTmHLCtHU9kM9taGNUOj+k/fxzK3BGEkB41lCyTTo95i803974fmQb
# DATA /M/4h5+wqRlz2/InQY2023EsA+cEFXTaElgAWwyyuHYgBwplsn8y89C6YiseTIDnpiyYt44rQD3RTndGGWS3ZP57L91sgxDmNuzo
# DATA 33XYMtzGPkn9o2HLQgrY259MyX5dd8941Ow7W/0hh90M4A8DwETu71t3tgkiegX+l7p+rtSAnITQhV4O++xUO0vFj0RxZHVcpCou
# DATA uAEjjKSp9kSMApTY4uafdH4KKPuFTkHL30TQUYr9TTwk9jBeai5Iw0LwdGFGqad0sDisfRhjUFcxbxhRi9H7EH+elw7nm8ny7Imr
# DATA u8yvHAf5In8M1w9jUgzMNhWOrRRjpwzvFZAbPg7E5dIUB9DyiwJvebw4AmIY9i5WYxqqYeCu9KJIlVEctG8Ip/I/yv/3RWFHdaYW
# DATA V8ANc26zPfYL9DDQ14S/evbrSiIYa1GzpwPv9A1AB4rvMm1012mrCH/PqFx97VlZsL9K1PqceH2WC7h2Xa865c1jq6alq0J9ze8K
# DATA +0QQgC57nI7155ZdKCAVJcYzJp/pSv0FNuNMQNMLbP/44c8w31Mp3fitTJFVHUPEsD8CQYj9FmGT1VUTe/CDA5bhD75ytSQzUjDk
# DATA hVSYFLe9ZwkjxCNRGUdhRaoWCyzlmP0mxLOObJYoOObMyOU9uvuuWeExjRRZHzrJNNCOYMZUUHI/+kEbsSnSOpqz9EKQqsZ38Ee0
# DATA o0fMZOOd3r/AANX9HS6cGhC7Zcg6V4yXhu6POp3VioskBA3HDFd0fSs1Lzj355cuwaNKcumSbmESplSvONvRQdCC2iXo66BLfv4n
# DATA cISwyIF/NZHeXFE1N1KqKot3w33cWSX1RN1+5vkDTjjO6Ht5jbHLTrKHpdWV8oJOikByVwyvz6sBJL51Z2f3u9sbO82t9Z2d9+5s
# DATA 3yTLP3/Ii56wCt/d2dimIArrtNQvb77pvvJb8cAFj6xztr64qH7Uz1U3Jn9juHf7oH5lbXVlsbj172zfub3b3Lh9s3nzzjvrmxi+
# DATA n56MRoMc2kZSMyuSbq3f3rhliuk3fpM7d99sbt1989bmDVPYkbDGw25eclbVrDxurb1rddSy3npv8yb0bP3NWxvQu43vrN+9hUsD
# DATA 4sc4Cwfyzsbu9uYNM9et9mmHnEzUC1yx6MqurJWD1t7bePOtO3feFoJovrWxfpOajdKFWOpho2LkohCzFqHdLcoEF0rPg9ZolA17
# DATA FID3A5z4YVYjeOoMd36ZouYatUuvpK5Ap/JGSvUK9QJvI2vveGxUuodVxgemvCT2a9aTgMGoxo66reO8QU1OSWxL7V9uEMAqtBCy
# DATA q8v0ymYOWEWYASFAIC/gCaaIz4NMeebxD6Utyys3AJISIyn4Vz9XEv5+Ob03vNdD3NeXL+TvR4Cl2uBxHd17JE2UGEXNCSvZpWxI
# DATA dgRqxz/4jlFEOudOZ9A6wxttGBxeQ9Twb7zVyrOra7WDq2tyy6amReFBcaSR40EdyQonbdNJ+37Zhc+Rd3vvi8AgHlqtG9lwtJWd
# DATA 4s754YPR1vgA+PbbAlUPPbFe4094g798JF12h30X1529YJ1Lh5J5UUl2zwb8Z7Aq9sR+hiY/cYAk8GKVe/ERZRZgk6BBlnuEUDII
# DATA GfsReRr/+NlTMlaz3ZYgnJ7GE54KZR69rAWbxjnT2+Rez3SokZ4LoivQ9MtAwzsbt76zs7uxfqv51u7u1g7VhCV9bW1tdYGaWr/x
# DATA DrS3vvsWPE0X77eGi93OwaLWZBdbh6dZ9UF2MOz3R+nC7e9u3v5e8/Y61HlrfYfq0IXkkGzqOV1+Ng/GoPbL7feV5ZXrQN2wv6z9
# DATA ROob3uOA7tYuuRGuCKKGi1jNDuGfYZqmC0BDe0l1J4n0bjjuLVJrtbx/+H6yfx3vDBn+BB8AR2y88koJzvdkEfWIxV42Whz3Og/1
# DATA Jn2Jr4COkvS/5cggXn7lFan4cvJBAkfTIKlu/Ahmhr6yV9vHt6+8klofos6fJtXq7A6KrXsB/n/2MDtMFsWdi8Qy8pGs5ScJlU+q
# DATA xwgLmp32QbE4OrqeLsBU7NuziCvTpLTiJR+IRlvlhiXP+Rl91JwlRQ4OWjn81yMHfDzspwYSBxEyGBFH6gafleehy3XwVTX98jtA
# DATA /yipF0FWIqsGXZ7Eeean5ACCHh+PUE+P+UjjfqguLWsOqiDRpP3T97F5cmFY6r965Uoloa64qdRPs1ELoe9gxKoeuzqo8cF+gANt
# DATA WOqj6Re4XcbQw6QZq8roFoG4xS+BokkKOBbiabCLaM+JpZWVeQctBgW8XXvkjR8ezJiBwxP4ZIkGry45H7Q6IyYBEsVKKgq2c5r1
# DATA x6PGypJ0DI9DO4bTyahN6BogZ7xDeEdsG4Njod3qgopqGaWpEe2CiQesmKlVA2yrtiCivW9k3SP0Ke5SOfpQjBsWfDBW1L33xNJR
# DATA 4KVQAbA6fpOeaMweOLU6R6iAZFPyFBKiCJTMF9GX4PAEGqgN4HTTtn3TSrCTsKtLybedMp6H0rcbyfLq8tKrK3NvJdtVKTzHmLJ2
# DATA qgY9TMf5UlYVtM1YvTG+L2LCz1pHIhCq3ONV/N+bG3D4JDc2tnc3v7N5Y313g57WLr1B/4KmELxLK+qTJHnuOOuHnwkG/JtwOMFg
# DATA xFJnXRKqa6yHA2X9wHMQDoKaODXlebe2tfFOE4fdHPVBadimv0vYCVAsyuVau3Oc5WoKqNckFmNNOM/Rp0HAfZryEk41ch5AJm9N
# DATA Z9lpoSaoYyQqJx9we+9ubG9+5/vN711Zeg1YPUwZEPmNt0AfcmqCltI5HZ9aGcix7u6tHYkiwj/vLzdXJECm1QaaQyJGZlCDU6s/
# DATA QpffEp4vwh+Yu5zgDTIzCGSDQfFv68bcECuRtdGagJX36h7K6ijmoIPwGCIJqGmE8fXQF6nfK5XS5ZVXa0vw/5ZTLdkbdgYzUFpB
# DATA /I6HpdpyRXer6ncZM4q3cpAtHxT42WAn1LQ+GLYGTe5RCWrwHQbIT4ppNLTCiW2CMDceFhk/zBnj0BpXQT44yLIhkdlBp9caAhX0
# DATA h6cioGt6w2NHEW7xZ9zMIAxM+yE6FTsQgeiUgSF0P1U5nWy0XyCXKrMLyvnxUVou/JoaQp7hqdAtHaXf3dgFJog7cXG5towK01sw
# DATA TfXkXM3WBJ/d0EtbTw676GeFmhX8Hya+JHWlXJ42kytLS8gMO2Q45y4AE75fAiFWXXKU95b3kUbXlpamzxYfJgxe5GiGWlMVnePO
# DATA jigctvKxiT6YvvZhNLM8d9wx3ZOINgOSaN7NskGptmKCiNyCvKAue7PzyMtqfkgQ/39ILPDhrzgnMSo4GOC3e2OL/KJQbq/9EMRY
# DATA AkgCxlThT5bLkvTlj5IQAJnsJyrtS8hx8Vrkd5z1C8UVEnerfBekJBGlQuBdZMnYgvIOOn/BN8XN6hLuLxEDmqPDAVE/+ZuJvNHs
# DATA 9vsD9CTj0MFKgoJNE2+G8Ph14gln2fVG3bzZareHWZ6zL0uKmkZ9ttYCfDWhu6wm2ir7h/2uicTTA4onrHENELqwo39HBsvStNSd
# DATA JRZpUjmikFFcreQ8VmWi/LYDZxjrAkzFxP2URIkv/dP1a+e2y5lSZXCGfiwR016qKxUYpxCI7yjdq8Ox4Dx1xMNgHlDVcKZYh9Y6
# DATA ZGNtQrdLIiwemYOkXjA11BdNJ12C/UP1WTbMUcr5h+jxuXxgch1VUjz85AE5xdodUOGpLBlcoGVdh4+fOT/Exm9tEVT0b1Lu1JAF
# DATA gJacWuWPxy0ydh+BAqvu41/BN3j0GAZeTs7PleK6trJ8PZlopwkojruS6/zDpeQH53ZHJvC9N0p1dpotv/FKrCE0I7CUzhub5kcr
# DATA afaWd/wGQtIwggjsm2tLUxKokHYl8bBPtfnuUUKZUZ5gAkMni5BEzX4iEjZvC3XOWluiNR6d9Ied0Zk1/yTS6l6tra3ytc9RamZX
# DATA b4rU0lj0XAxxbZgSYPIWLIJRO+3akk8xdinadgVFRL4hw3ROpgzbRLG2tnZ9ARZoYcbXY59z2qd5MOMt/Pa5ockJNdnn25/kH5If
# DATA LN6rPci63SphQ7HlC5StbjfrHWeLLk73K6qnfIMOjPnctZ9ID5zteTbIyLa8CLul07MKdPLWAYZAsOIGPbVejlBwI8fGV8bDTtJY
# DATA W1rjl7I/9AAWLbpfXbqWqNuSc00yk1eG2Y/GGdobhh3aFzjzZm8w5KFn4rtsCOVy4tLJech4aE6B1+mjLE9IT6ityL+rsjJQZJiR
# DATA N+4JsFuQXd/P9LBnkAzsaY9kzv0OFNCEv/jYC1sFj5zV0LKrdZv+WzWbeK1QUHsw7NyH127dGdODa7cycz6Q7BbH+XARpm+YsUix
# DATA eDI67fJ7WPc+BfOYKhmKlE3Cvwc6ShbhPzWrQrvdPAEtByb1e9UbrDlX0Q5evcPXYSCB5L3O0VHS6j5oneVBrW3EcRxmw+pWv9s5
# DATA PEMDZOdwJAFG1QcnWa96OOznuTxxmtF0/IN/SBYf4gSgE/+ivc8Oux3EEAGFrHnQb5+x9WLJbJXj4eCwyeYEVuFgHyzl3ntUKqa9
# DATA R+ma/oKtM02Aoy6SABffjjCKe/dqpTdeslgKHU3trHeG4ZfX4zvY2+/4n0Xe9bJhcb8uLPCl5+bWu1ebtzd237uz/TaeabqLzc7g
# DATA /tVmhnereWoXvnHn9nc2v4sXy/TttA3USU6n6cGw02ZUvqxH7AiaWIMXIhhbTzH7OgnSdhPN/oCyX53brn+9bIQuMTVuu3YMWwVW
# DATA nGyZqqG01xqlE2lKA/+cu/50WLYqo4Eqy1jBzXhF4xV9QPmd2pf7mLIK+9+uKH9dO+xiDs9SGYrl6GkDLqu37BdZAN2qCgU4ciw4
# DATA bG7dv1rn5Goc5qDukp5ylmRKXS1JXCT/gPa2ZsczzwUUehAhE3RAlY5YMbNo3OYICPVyL6y77wFW9QfKW1TVZ/OrTRGR5LOlWGkk
# DATA PCFBztskP8gRzSlvk6dGODKglvb/ptS9auoiLUeKPkTpstXlEbjvKP8zvYt90hvfbHdRm7x58MtprGGZ78DDduY2q/A247bxrz+h
# DATA dT2FwIhzECcwFpm9L8dq6ejP6MyoaCFKme3MkspRJQUuJ2kTbQohEXK2qtnFoqEOsseeUjIQnvGq7J+ns9VX255VENH+RIfoFmH2
# DATA xdJj6PSGRekxcNd8Ez7Is5HcnK8KKRBl+f7L5JJGLLbIaZYn327D04Y8TYjn2TIaIZJRQdiJ+Mk/IasU3sQ//4kAUBFE1SwXWlAl
# DATA W+hR6mP9ar5eLsierSpGXQStVtkfknRIyw9SFXDYo65lKZ2mJWhqUvyVVE6klL818UOGoj33TqOLnEhyyRgm0TVBfO7URUkkP8sP
# DATA RyHQsjwOjpCI6yaXLPTTNB+gTOYUpR4mMlc5LaR04EaLnixeQC/Qxz1i3/co0O1erXb5Xk3pc8J6yU+KbEqjocLARy65lMYsyKFr
# DATA lnRH+WaVp20v3kGyEpIBSY8+9C6nPHF+4mHti64QgeyMR8FW0v1VwoBF1qE7mTWbuAUw3DHg3HHDerBlQyHkfEKQQ6ofuQV7SMsu
# DATA b2KOyx1lU3EOQfUcFnEprKWO2aLaxw+a0xsI96Qqj3hYIyJ73fi3k6VI5mC/D6Zi0DtoID6zF9jrvzf9KYzBU8dpTDbi6dkzE4u+
# DATA unjBtlzRLU+pZs+oVdMfatiCIkh2RNfrNIUsDSONzpk6FxwlQFUxOkDw/ZhMTRAealj1ZAldRayBwpPJguMUHRHqxZFafWfGsR56
# DATA Seodi8EEEWFqIUK38Y9FKYolKUz2DGT1iC4A6PaIjKMgRX3Ed00EGUgILuokj7GsMPfNnjmncTpVxxaKzpzY6oWDrnjaYKBFl63w
# DATA 1emKlnZfwiPEma54vVKBECLSHjFdK/gtFB9r7M/rnBZ61NPWWNbW6bjpgKIzVozrXnpujkTxRCbH4T5U2TGxS7dzfDJSqkFFjqsm
# DATA mrcaEgxPznvwnBz4sN4i9gADM9hFjgAfVOFsdCiOdYv8VoCVZCqwA/3xaDAelVrD4zGGDNiB4IEfgQQgcTie/KgNxz1TGwHOBjDK
# DATA rMntyi0jmnrVn+JSsHzFclX2L4Ct5ne5/MbDAWYMnyGbmV2Ft7KfuBIzbzRUkXR30eHEhciTMdFK4T35N/g9lRhHvpmP2jDOGhoK
# DATA B6Xygl4gpoES6dlHLYyQRikqSNxqkUqymOjS8DcU92VfF/NzyhjjEbb8LRqa+RDonzVxKw/HqKGJ2LvJHaXIk+FAU0d8VKKi4FOp
# DATA 7yKPSFtdBp6UY6cctShFJEJK//gTvsN/9uS6GhlLfU7+TKPKPmgN22wfkh6rr5t3asPDgtIFuOU3LvttL+0MyLn3h/RfsktQcYoF
# DATA POk/sIejPPt0e3v0F00E/4Wcj19SmpSx8v5rZ/fFydJ6SLnPoPkxAhHm4hCofzk4EtxooXnOnrwiYpFBcFOWQcDruHXbqJe2we/2
# DATA aBj7PhEXZ5et1f+mivmQlq9gSivd3osrdr9P6Gz+MXlo/CPKds8/ig5MWQrmJOWiDhVQatgJmPYp3bDWXPtTlHnDDFswM68xaVg0
# DATA zQY3VtHCMbQOkU83oS4PYCUtntHt9SrlUf3w+c8I9ffHvoGjl7G1j7TFWshL9McaK0YB+yy5SceZ1ef5Nm0iPvaVRLz5aBpgG/Lx
# DATA mFrwXrgfq+gg1kL5NT0/r+3QrVNN3P0mE0QDK61cq6CAulQOQpP8iHn7IxKaHHwPtvxwxO1WktVVVMRtJmbl8lL0/oP7b5TutS+X
# DATA 79Xsf6A14TAy4DC/BLeFGW7cDG70vHYMRDNAaQl9u2Suila5Svmk2XboL6+s0wZexWXJyrXL6MukwKRWaqurteXLxjhvyS6xc0m8
# DATA /x1GalexjhZnuCL0sEVwcHWEOzBnazdZyYvJV7qvKwU78npye31XaO63SOdoEiDvLZYA4JcSyUjomkKekc4egbDzAI6VqsrvxDy6
# DATA dyRDiO/b4uGoiom0F1gbP1dDgIdPXEPIEw1ffqFNJw5iUaSpKcZqXRfPOX1Ymg0kMjX+2c0je/U23m9PEIOerFropppboFNihaYP
# DATA RO98Ykd19OudXo6+oinnfIAj2oZy0OArrmW/INtJ0eWR3DXPcXF0ky+OZlwXbZD2hxTh3vjMvizSNf17prDo5tQLoYtkYJEfL9CM
# DATA WiZqpoDG/r98oTRFkim8EnCueNhf9QnF6T3GrUvFn+KJreE4XgBY+XriNG8xBn33oNJeMFA94hMqBdjPKIdTbHJ/xrOa0ZQIoAVG
# DATA CeFFiijmIJaPR32cPT5j+0dHacFFM7FClPi+JE8ROEJ7ahagFoU2Ejf8GOUQDG/8sY05/xk5uUUiFT0YoRi4sIS4OJmlK8ml6cm3
# DATA 9vbLVqwPjRkPBxxgPdS85nMJENcGH6M7Gg0bsVjE671AP7RXcqQ5ZSa4YWc5iLiMazOCDlytJG9nZ+xEjrEE5PvjuDeaSeylsTjZ
# DATA 8JPo1F3KuEn3BibjL4ZVBMba6NY/AyL7lK4Z9ExeT4qRzuM7ipFddZpMnvNWznEq30gfUxvwvjcqyedQaE/WYf/Up8Ph8QWzdy/5
# DATA /OfoMMthPGdkDIEuBlQU90lhlnIE7O2kFAMa1VfpGmlNh5ikOtqlka4uLS3xtfvDs4ZGXqIYP/Zyp9I+1EUBTpv3mBzx4QvL9AXa
# DATA C8D6m4SAoPztOSBYP+WdQA/J+ZYCMFPtjJ3a77j5tbVV9bTTO+iPe215cY3fXLKr+N7+OpYx7vLfOfK6Ytis3SU7fjEemon0+1go
# DATA Q0LoDPd1Q8vsUEzn+47zfsnN+sqQPnQ95HT3pcaMzv2avIkoRp1zP1g+yGR1x7QQnlvynEeDf5WPWSdmD9VZjD/nUKP+2N/UUAoB
# DATA l9w+e7Gv+pbA2n6RFSvsUiRS0WRn+ozSpz1hq8qfpbumaxqtZo/iUGKJmiQGyt+/kZ0bZsXBjE78CU7ptBp1u5fYlOc/T9a3NivO
# DATA +jxFdAxGNX2UfG/YOjPADV9JIicJSiHYBguadPoujKIrFGSBmzOERnRSk7/AUq01PTob0178RAc9R/ofbq1rS1N7azoLBefpWEHM
# DATA w5yExgRfSHh6ZJxqwUJcmR3D9Bee/Fry7J/9ZEuO75jEdSCl6u1Ys7J9uWdlJM23jwiscq/QVzHTGih9zfWb72zednFf5uN3Jn9L
# DATA RMA34NgBzoOHd12Mt10MnNPtHx+zTeLc8k1G+wRDKKNOM1DYt+egQzysohs4FlpdIvgXfERF4dGVVHys0S7YV6nOgYcN0UMqHfe6
# DATA qB3mo/5gkLXJusKfx9Sj/FeAwFTooqzyKwgiZduGEp4EzYy7ndOOOEz3+tLf8zTvH2HPlpfWrl159Sp06KQ1bJsHk8lkPoRo0C+U
# DATA sxMPXaTAhsiCWe8+Y88T4rZZ0sUEY2Xvp+X9qH2Xwjkbe068mwQW1UmSjFe73++OTzFjgKBvVjkAml3r0ZnegHIyqn9eX4RVXoRR
# DATA LMqDgpbbGQbg5c1+r2GDRrYPxBO91yZwPEorL1loT2CDjk7O0omDJ8lgoLMrTaLd4NeHJxmIlufpCCgM0ZfTG+/crO68tXHrFhnB
# DATA x8NuUj3Kdyi6o764iH7/XRTKceqWF7kNyrlBdwIwJ+TrvkQGP7lBJqLOGQpzNOwQyvNVlkCHo+YgG3b6bd4LuQ2MGfKUAJUSMZYG
# DATA GPDH2IWpZiDWHRRikSAEVJy0NABcffm1Gor8L0hk7NlxckrxHY30yvLK6QG3piD+YI53/w6HeXf3Bq6joS/VQxO1YaG/TvncPAs4
# DATA OG52cjS6nyXVu8krr5w7OHqTpNp2Ht58cxIs5uqstVxZmpSdCL28YK55x8jGqb9WW6mtVFvdQaeX/Q0DAdRb2dJa68rSymp2rX3Y
# DATA Pjy62sqyV9eurK0ctlavZcvZFeAnrx202teuXctePVg5OnjttcOV1ZWDq62rqwcry3hVNu++LZpYuY2x6tOdklz+wLbDv/gXR9Li
# DATA 1QpDePFT4OWn2SnQTHVAEUX8LoMtOdKXSBikw/3C317X5B+K0/GLw26hA+PVV1/lV8jd8K+lwgEVk4mBFq4edgnotprP0Z8BHjZ/
# DATA GpVYCOQWC4RSMKUOiyOmqDZIlPnRv47FPVTzPc9d+z0LcMUQisU1KcZWRbH7LwLns0jVhhIp0DEqeI2QwteWKhgaOylEdFayoa04
# DATA 8OU4O79+IeKTxnuLqQ30UMt3DOnmyF9PWVZMo3i/+Z6NcBw46+/HeUG4RiH1stTSOL90ievuKTmGaK8wbKAeixmIHIFTOL1dX3F9
# DATA lAyPOIeQ8z6272IiR7DCKH0sR7dtXEB4sYN++u4nbYaQ69I490iPMrzEflmOfzMe7PuiCikSOeDlcg0R5krDxuvKVyp72BmVhrX+
# DATA +28s1ZfL5doh3YmXyl4JeFXEvxwuc2UWl1leiQgWK65gIScE8h7c4pg7ysutqxiOxSANt9bC3cRzSHvITrhsj6wX7BV+W7Ar+G19
# DATA pba8XHtNjsZAivjunZsbb979Lg7sdNwddfBeHWFCllCqEMpLr2EAOvYW2EedjYrqz8VxezBNrIhLwcEeuYFd5QwxhLtHLozU/0X9
# DATA CsH4KjIjVZzU+iL+1zwTn8xF/te+jbA+rhJ5nVsNUcYvrxk/C5gOkDznQC2T9SSxM4epP3Gt+YOYN47/spyYMU0JQ6SoJYysOtvk
# DATA 9/YtdxBKz2Ht4kjSYKcQbcm5dSI7MKmR4qn14jKsyNINR47Wlhij2csYK1OIA4QHRRbRSOS0kgR1QHnNnUr948V8PMDVIST9WJdD
# DATA zo33UYs4D0r6inVD2F5B7cP+MNMpGmLVcR3dUvtx0YaMobiGMTraD4xdvvWUzgKG7bHel0MtSNHtvgJ3CUZGUHzFSzLq5rhXiw54
# DATA C8yoiHPR2/pybXUZmJdhXTH6XJgmdsfAVqdRGmMSsWe14UMMK0D+au1F8bujQsSRprO+F5y7i7Y6e4tcsMEHDx6oBmP4CtjH/UhM
# DATA hG9kjQSiRekgQnXFEK8+jJjmpXaLL8q4J3+OLFmmr7PzZAWJskKyjORURxnSS6WFv/ym/VRZlPkokieLJ1FkOEHorNt8xG+YjCm6
# DATA oI3DE806wrfLkv3k4RnPxcOzsLucf6ueqMuStP+gl7WtnpI7hVqs8pzGQHEssKXmu8NuHqYYmgqAfyG10E4aeu58eYvCjsXlwX3D
# DATA Yw+E+2mb12lgFwFS7iLELtPhGP6s4X/WSuWyF5EVTWauNt9ULawckTqc8doAtw33JoOvuxR4bYOt386FWJmLbPKFmFfKuSabccFT
# DATA jw0Xi70FpbalEJGA4wznnp98ATv9Nsa5ilXXY+XCz7uwvPj92F1MLFeHnWROZ/Ww0x0hCk/JxIlIdTK3oBaTIxBnidMh4l782/d2
# DATA m07GC/yxvXFzk/+iNA92ogb8W+VfSMvklCRh3OduMgwod3Nze+PGrvoVJLOoxLJR4EOTFQd+OUls3BxMCvyElNEmHHGoxzW9PD1u
# DATA 8r1c5dmtx/y08I41uidsZ3JpyU3KVg/9P18k+Z7lPXuhBHzqnvgCLpa+o5VOPaWiKKNoDdFIykPYIJT4oCABl8rL7QM7TM3INXfi
# DATA JYTzwgAxP09MxcvOMtG+hE527+CIOrcJcLJQHJKuci1F47s7s7YncxWV8UnPoNlPalxckr8K66aLcuIIJyDMNebp/M3GR/uX7PL9
# DATA R3H5/pI8Nj+MBphSjBcRBEqAiY7vUl6cpwSFb68Np06vJK2jER7brW63/8D3dZLO9rttFOUfeKvLLZQdA0WJmivbGVtwdqCF+sLc
# DATA kx2sDVTnMOiXEOvnwcy5fPZ/aec7mCfB8ZxjFq2JI8UcxVjyCOXMLodwRsMJkLVLe6VT3g7ouYgxnfJzpz8eHtoPbmbocU370nq6
# DATA /V4quYEpvEXSVL5Dn4OdQH6jauZZmM5pAZq6R/yHWQL5bc0+7r1hv4uJENODTq8tCi9df/fzmsy79GfjndvrN+7u7Da379yhvUh3
# DATA mVohgd6ae3LSibhxHFJKVwUmObx6Ja6qlh8F90cYlhmZuArwWwpAVuO044DVM4VPLBW4+W8ldzDAZXSSwf8NM9zv6mZ70G31QB4V
# DATA /UC+eNo6Sw4yhIHL2rVk435GabM5Y540SCUpSrZ10OkSTIGk0OJkOOTywdot7H26REAxkBB+Rn3ZcR2MUfCydfMa/amJSaMpvHWK
# DATA CvkYIRaFG3ZqvmJyzoah40qQ5G6mPtyXuqS1mqoBzOtGQQ5Ie+bp6r4d0BDJ4BfDzFCf2lvZV/RDggaIF7sbTRZc7mxvbuzM2V5O
# DATA 21Q5g3DTy552PMy6sG3vUxpaKm52QE29a476vKFUkmU79TeeX37FTt6cqy4dbY6rsE5TJb3CtUVHM/WAsurl5Fe0wnGkbtTlPXNf
# DATA UiWtmzZEda9VPUIU2vPVFQzBdFvDKGhpy3m8TMdwfAX21ELth2sR7mL6penWoiJm9AEfiLF3yv/9CXsFUVhEMf6Ca+a/zdv3HbkE
# DATA QeH+TSBWWAu6VbjRGqy32/LXzWGfwoC3hp37oPWjr8y+c6J556fJVUmut2Fb3mYCPmMfNEpuqifnlCyhNSiDqjbIhkR8OHXo5N15
# DATA CC2vg2YgmYdblCa+5ImyCDsfMBqdMBXOGhelCBcBe8MHjvQL/zGHDf2yjppIdlE1YuGTqqGGbj75AEQ3Y2iezM8J7E/QVBZ/o3rh
# DATA b0D7PMyZcwcUanHy4oJRJ8VQPjEN1LUsh+JbfJcZMMwC62GdLIyoYYkhMY2YwDE/oWUqjxYMjd11PP6t3xasJZy1nGuHmEssmbqf
# DATA f2l+zzwJitXvdTolpGKrGb+dWqt3eBJJiYZO7k5KlGSeFEzPP5aUdexvSBfsrm+y3OaULqhQlufUHb2E7DzFXgJ3+sjM8SIogJOl
# DATA XcahXCoDRLqn6iHOwNegndisVUum3rhtoVagMg67LVYAI5qmlehd2ZftqpbmUGob0bochFNRwmS7BDEJRK+wHiKxjFrDY053yH/Z
# DATA dheraG3ISBjpIhvZF2nd5rtE5a6bpqwvyNelwSPdi2IJx7JtiMoNRf1jUhppJE6CYUcXCZBG9Lxy5fIMK4KSq/Gcfjgq8Unuio96
# DATA pd2QJpGsCcGPVoUeCOIFfZuDqKUfLjKVltzk+0L5onY5KqZdgJA0ODSbyUqgE6hePS4bluy9ZYhRbVUu5+5eAQSVV96lh8605GZ9
# DATA 5irOM6VFTssRWtTeTmQqSrG5eMmryJosOSPxDFhZdmKk7rRJcf3iCcdqnwJ+c74Bei9HDsaRTgtNIAVhar8XoS/ClTQ349NUaGkh
# DATA UHEUjdYLsDIDYjX7JEK25WLQLMtIFtmNlNGcBGfV1n58j0+dN/T4ev4hHFuPVTYjFI05iOQrAmL2J4qPBGH7dKRRhhORpeH/ePq8
# DATA rpUNlnsjse+9Smlcy8A27JuN2kkm+SyRisgUqI8NuqiTv/fSzTa5e029rqP0jPwc/yzTtd+AHYL2xE3HsNaKFsvjDDY0EB72MSUZ
# DATA Ke97ETY35cBDYlK8uGHzOXfxo4dPQWn0PlUnkONCoHo5g29r9iYAVDgZ1kgLDmQbMtA5l9X10zmzlXqibE2KJ/O6CEdE5y2mobqM
# DATA 2GLtSAp7auX2TcO6IbV+pg2r6YkD3YZtgVAKeztHSM12toN0uNsabvaO+njCoX9MTX5bIGtNuqzKQA2VNJYlvDWqJJjUD/RfG3Ot
# DATA P2qhcQ06QukypQT0rmkQ7VUrzYOzEc3YEi4dNllDR3EXs1geJq8ny0sra5curRBd0Gfg0dXkknoeYwE4RrFxSU9Mpk8Mx87aOZnH
# DATA 8tZRllAch52ghWvUCnuOOfKwIwbsDLNBYOKBh4UTRAMK51MV9AU2cvUBzmAa1iW9jx73xt1+7/ib+bBqvOjj+aA1zLPCb0u2ZSqU
# DATA cEoEOF04rzbo72Q8JhunWa7TzvFQyWSsRtHV/uHI0qSa8iV07MlapxW9FXB1mrScjRVNIKtokcecDPxieQn+J318+eWX38SJSTj7
# DATA Bdteu/3jziFQGRELa7/Jg2GHcFY6vVGfCIeitjGO/D52GrqR1aCxBUfaJMXLPmrVJjkkXtlIlhZ0ckG1B/uwy0v4V//ghw01PHYX
# DATA Gn6Q0kg7sEcb/iYmfACZFs98mamsi8Fr5nHYl8uNZNmFTGxx/le2CFITNdLB2eblGyG4ldfticbtGtYGLbV1AHrseJSxqprWaiml
# DATA hGwFKfAMBd3t0UbthbuaUAQRywU/zN1Io1Cn0otOzkqyEkz0Y4ZuSvSEwSMh7vKUXmki7sUYDrYT9kba58StDAlsP3rdouKkyjRT
# DATA 1AOLzQVcTW+khKLr3G44Wp86bTHZGM5n6RIbT2PTaCtunvU2qihNZclZftgaIAcAUmtHtTF3ymTxoljU1hROw0i+29NCvJHUJGG9
# DATA x4mklxE8IHsS3CzTS0sIk4Ayai5ACJGc0zOteswnYE9agypavhp/7k/pBx63J+NRp4uw5+83x3nrOFOrWTvC+6NvOxR6Obm6VnT8
# DATA WhA1sDuOjjqHmPAH82O9T0wWxKxTxr71NrTN96P6pzqV5Tig/cq9CkfDdQQ+/AIEqdIbQ81T2P8GEVP971vJxsPD7jinwpiNFjfQ
# DATA YJjdx5lO2mP2OlB7P2eME5RE1QHCbkYLkQy32OWKs7J0FqQPD1Ji7ozqVZ9KjDrh99KStSd03vHl5WW+SlnqX12KoJnzxR2L9kWk
# DATA ZzIA69Lx/XbQxcyY1m1RC3TEDt7QSLVKcvXKldWrBQldhd9QK8V5WgtX8gHM2Gg47uFqtAsS1fKM1nBpshJ9KF7OTEu1QZdMBWWl
# DATA vSOgj5NS5HVeO8rPeoclVQ4msddXyH8aKQZOMO2mMDiLST2W/ViRjcN74W92J7XgGwepZXcmpwhUQmWjoPpEeR+r4nYaBUzeInrE
# DATA xvHqHEF/G/bbza0Nep4Nh/5zkX46pxQwjlfSLbxWIozkYWkZ47pU8fc73a5VvKYRFLWLGz8nzVAmmUCBoIi+IHRwnwI06CnypItp
# DATA XHHsJBaS0wb9g1sfqAxJcDz0zVHSJXkZQ6OmoVpk4uEpU/Zj63W70zru9WGrH+aMTqgKw6d4cy1fXb22Vq61M8qTnI5HR9VrGP6A
# DATA XclBfOQMn2n0i9iI/0Xtd6zKPWh1RiWFg71i8Q/hlRi0caM/7rJkddTB3OAnLPcnJOPZYzD2Ru+Nk2qEptHKm2vkNv7knJhX6Y1W
# DATA j5QOOHS6Z7SxrLPnunZ2sLYIMHUKdW0rpCrqS6gtaUJHq1M3A26zxQ9kpyjXR/QdtkYptjf8aNcmViLuQ7S12bRhQXwP+kg18bOt
# DATA gLLsV8EaMqvJe61BftK3NwVZSaH/417DRU1nUH0u1CjgUTb60sgzZfiXE+Jhsp4IiIMii9PW+6Av8oGJ6BGUCJpFN8qG3smYin40
# DATA BnEJ2jrMOgN0n5H2DvsnGRkL1dhqyTbMHSG/vJ9lAxaVIyvfbZ3Bf4EN98eUT4FHwqiZZGBG5HibuRpETTVQZbvb36+wf6cIYfOC
# DATA zKvNZTrlAHzqzgiz0BCe4ldkmd8224JJ6fcssd1BxVaOU21fyW2Pez2SgYLLs3/XuMYa4pgyihean7927gkFUMUyx1LOCLG9flwE
# DATA U8KDMMbPff9SVGywVmEyhu7ru0L8iXqL5GllhY8eihht3Lpesm25Yr1/MScSbN67+7aAxb6gQGOFtBO9ZfXm+NE0A39qZiKiE2gt
# DATA wHJGs/MmFe1UV86AKcYKe8oWCVROU84PXbO4K5JP9VYyhl+cfDHIFrjVcHv7UW+Cwln9I4G8fzLH9Bk7TjCJlpMvTlNbUk5aTNPZ
# DATA Z4GM5hqpsYXCtA3fEjjnNDcqc689ADWdNCpUKMad/IT4YNI6yJHbdbPjFuVtRU97tzFDznSgsWi1iBgKeJjCn6SliciS15LbGSbn
# DATA zR+QLw9xyy7l6675+taUU1/fy9NAWdKwLtVirwu9WP81TFzhXMo/jS6udadznZ2hELXvK7ovE8xKyrxJuLIfzoC7jlvw1C4iYxT6
# DATA Uil75CWhoeFxt39QSi+lZY9i0ZaHEhaCgXdxzUqBMquwxR2WhfNWUm+024cLQ16eNpFTkwYQpO4fk+f/SN4Rf0BniMfhvD6NbZop
# DATA JkVt1cBBw1pz8l9rhGKCYw21yMJI5lv7KsAy9BYO+DdTrvmYIh4///nzn6lrwpjjC9EYEQU5S7sM2ZsAGpCniweLpWZhqnaOnkXa
# DATA pyDGY6dwb7q6ddg0XfjP8mcqV0iytByVh5lCcRxmOi5YMvLU6ERx7gdV6CHKKtE6zp5hmQ51Kdw4AqFswQijcaXTH+fYL+sxcDI0
# DATA q5wFO4pEQ5QYSqZl2yeB38dtxPxuTtc7LtyUNDb8S7oMj/hi0jXadY6zfOSVZaSfSOmCZCFKtLi6NiGFApucvtG9k5AwtRXfI2w8
# DATA RsHj7JvAXr9kr1G8+f5UGKsGzPwlYuAF5I5OgtZkUDQVBd0SPNYivFt8OGwR8k/kcVVli5mwTqhWjeeH05QS4R6Me+0ugrLN7Rpp
# DATA 9+ql2aS/iCYRntLCGf1nb1qeqEn5mpMPsDj7VKWbfczZlqxTCl04yJcAJ9SV8549IhxybOan9EwtgwVCiKh/1NBjdEozGaUF+/yx
# DATA m/3A6WCcwNQOFVKy+DDsGvyrySTqlWPxeOpU/etceaacufmVTtkAgyYMd3gh/FcOI5sIdRqmfk4CNqPL2gn/UK0kexzIaSSRdDC7
# DATA pWWYRlflZNB/gHpfP88xQAlFq8PWkK8letkDqzFWEiyny2RrfNAFEYxEngcnffiCUjfV1WGrd5aI7QWjDmqWRYdb6TDuqgX7jKIv
# DATA oqkT4dqCBUn1RpgIzhXLBcKuJlE61gcpGVdD3KspOqtOlk36U3zn0XaBuV4yvjKo+zcQFFNLVi6YfrIN4vcq+OtOc/vmndu3vp98
# DATA wL+U5K4f3L7znTu3bt15zyXJUYz5arOp+aSXvtQ3olg12aZl12R7B9l8m6Dpg/ZckkNHYLnrgSb5J4UHyYX5oNs/O+WIQGpTQvmm
# DATA 6LKnreH7pPin26rh5P/58NckiKjs1sanH/eaEtdgg93rCbKKYJ+o+FCj8Vm5B4udZnUOQvdKWWfZtVMcqk+xI4y7Ghz/x1qjdUb6
# DATA 6O74WjmXkSSED3ymxdQa+t/xOUyTy+jFhRBXea3VZlAQ3iBmE1lX05xz1qzbIhUy6QtKzjtBkonlAAq/Gqsp0KmY9YX8qmjxgbKe
# DATA /Qu5nuFqM978j9kFLQwFxcL/AygAwWN/qrQb63RR9ezv+ymgCOBAUgiJF10dAdj30oRqBwzJ7oYCgNjfj7UKx4GboxhOq6/JP+9j
# DATA K+Bw+seYjekJLe87Od/0cyucmebzMt6FJHboF+ozJLmzOeorMlvJgKt6Hz257oF000GE66W0xHiW+ZrcolhfxxmgirSDxS8Rka6t
# DATA k62WKGRwOiWh1JeUmu5DNvgoCLtH4XcR6u4JMPA8qXZbAVKKuLr/EQp+ilICfFyq0FgqifGXpDwH2DnKdoDBoYR3JyFEj4mcvuKE
# DATA 4SpV+NNa+MGUadGAMOs6qFM9lUY5MdUjQ9Hsr4h7QoGKlcOx/J+UW+IrQm/+uRd/QF6w0GTYIKMpha1hJ58wWfqxDECcYTvD7BjU
# DATA HdQf4oPm3YpNkK/tYTu66eBhwuZjFXGeDCjGiu4ahdfj1hrDilYNMkh84+9HYrkMHFklgt+nYduqg1aeP+gP27XRQ0Jzs/CDKgrq
# DATA p8LoPBWZxYooc/gHguy4cV8uc2Ofn1BF1LtDY+U4odoBk6R2rKAHFrpE3pBL+7IbUY0cXX2Y1ddCQ4qXii1DS1ynd9yQK7Sy44ZK
# DATA jNm3rXA+EbIzgHZgp0LGDf6dzVsbOzjDgbBrhmsdLpHbEbp0p2tqd8h8WSuz4R4r+qO4TiAOkHdPiSad/GXvKUW802tnD2ecOc9/
# DATA XkGu85PEuKRrtkXo+zFGnqb7dhZDoWEiT0YsUIiLzo0QqBlt445rNhy6U5tWMGeLZ0ygaFCsbakw6rbQvNCL790c0mcyjsMhwwVX
# DATA 8VQmmipk6E5PeBVNE45YVwR9A3sd5vkRYYw+cmQ3QxQkzBS0W3YXuTCZIx2n6iynllkYc1I7mG9YmarUec4B+Pu+HDa7d8UyUTih
# DATA OB3/5lIRHmlzz4Qg+XlmuGPy7PYGZ7PDdwq8joiDHGezevwbPp6J5v8pgjZbF0HmOJuLJqbThQVr601M8IF5icMnkOATEVrhj3kS
# DATA n9npsoONuBacnYsBIBMczTVRalWi77366op7sszcw2FMFq9/dDvLAjNFjHsKIKGdzmrUIoBgHBdY7nnoPb6sTOmxNufa6mbUhZvc
# DATA GqKF8LpIsqstw/2RLVj+WfGxZGv5kKxTNLSEKj1RScGePQ1lRvWVb4ctvr7Il1oCbFq9tChiNNIpBfi4smU0EdmzpxW0RmnbHdd6
# DATA +uxztuyz1vQkapULO4uCkMzH7+aQRxmUV6hfKfHTBE/OuEuIHnraH/FHcCo/lZJ/0HGoTpKPUMz9jaVwPBEN5jH07TNKnoMD55wp
# DATA okKQJmJmSRRCdYcPYr+ybkatdyAmKPCB5z+pmbzcxAfQbKjlFCs5n8gwilfEpRciTCO9sCmHAEFl15LD9pCcRY/p79q6pLDfojfa
# DATA EgQ7ttFsggzebJatmqiiN1XW+1LaH2RDFWZ0eNJHu0hDQBoRqI1kYTQW9gURfzRs9XLM6ko4gSjjVEXcpjr234wiiMnXMZBAZVhu
# DATA DUmsJpeRqgSsV22IKUZgJgQl/PuYMZiZuaWUayQ/qfJWklTNnaMz64HDshArMHgoCPDBc+k8d208OFYpPhGWtDOqWvmhMTsLWtWt
# DATA RwpBumrlocXLKstrgj4oplPvsXLFsn0shuLKo1vi6cYPVaUD9mQVvJbOx1+qcfBbZzJGCFOo19KA4ph1VylW2cSonCGiVFatqnjd
# DATA 60UFVEBlYQHlgjT1M0ZntMnZk8WLv2EOoqlf0ThtxZ09JRDGwve88MXvhbA4RdDUviACfj6lpaE4OGEQ5PA4b6BRferYgNKmdYzD
# DATA U81qFJa09nTVidYuKG/2jdyWNdIZPSUqhGpVwl+Bii26VWukRNRNTsc79ZOERdv/09tAVMnqKaPKGLIryr64bw0x91KhzfyKpP/Q
# DATA DSDUe/EiUD0B5AyqUu7JOT+rIDNfdIbwMKkq1M8XaIR5tkschaP2B0pJn6azp8ihMScZOlV538/XS1e2Drq8vDSTCdHxauhN5UVN
# DATA VdZvh9L47eyVutBMY16d4rd4tWYUT/HZl7L0D5a2UsDjr5qWSAzwIx81Be4XVIkxQ72oZo034iWztqqpIGW5H6OHCGCIUXuUo7rs
# DATA Gaesavo6zYcwpk9tYpcRODbMca4gm/zA61jGaUFGEeZosGOi3bI8S8peImDKGiyJxh1RmrWoUkrQNmTvJn8wC4vTHg5jRNOVvbKO
# DATA P0HvMQU3HF9ES5w0i4hu2k2NCJyX/MWc3qQIHXV3HtR1p99WJQnWfI4eW0JPPSStoEU/IUAc7sbvmr/e1qUaJpxHYx0iS8yHCUbI
# DATA Ywb+CljB+q1bLlaYc6GpkqmRasxIIPbrgYE+I3d8H4NZbxecMu6vSQ8r/Y+mRXHQBZxOaHBrM4pojgJOBNdGMDDKBIejmzbKNqO5
# DATA CULDfLOJrhaxBHNzcgN3EZ25kz15BhRBMSBSindXr59OJ05bAzLTyw+a+DLjyIyawcyY2p6vplyI2AXOowgITOTEJsg9XF8elIXZ
# DATA el2cc2qtIsoPFTswfZgx1cs6UyLhIRdkGlOVOMsQIMXsmBJVzB32RRbR1VqtHJs5fGzUlBdNOZLz2CEYck36IVXM6Tg7k5BpSS23
# DATA ZhfygGm9VJ5nUDErgUWjheDiU4do6PBiB49nDLD3Cr5oygvnRJ6yqEVzPL0Tvv3Bvl1iidrpxkX4QMRQ4PMY5YNStIFtlsBiF+GK
# DATA SHPzUR49kc9p31rBaWT7ecW7tzJ8xlQz0T9uVSHFMAud6Qjp1eUIAxMNuBkjIBva2mEZgfv8tKFVklkj8ByC2Sm60xuMRw6ODnkg
# DATA 1c3lK6qh7Ixbd/we6WVcpuQIOcNcp3BfigmxknoVkdk0g5WTrZ1KzUVBc23ZqZ+T3Tsfufoqx6xtWmheC/ctd8DJLkJFrW7QYlSs
# DATA LSj9mnG/j1iGMybKtaVaa0HPm/z8QixFm47r06hHlSrNkhasfD5RNqqSGyBxzxhrYK+d3kMp3ZTS03oa8hD6ITVndMvY130prIIZ
# DATA HwiXSRWJkeZFZ1Cyyvl91sc1/VSHtaL8IK/OVN4Q1ZIj2vv1eLobVIBg4Nfjjngo++vbROuzNrb2/nzKcuGxqG85ppII71woVpq2
# DATA M7Xcyxmb+AfDzIdzi4aoGfQSGq7qvpah75bCLErxTzpdLF+kA+pmZc4+qFS8f+5uzFwr51szl0wzzzlsBjM/TUI/frLY5ZrjQXWS
# DATA FC2vWAmVpvZB0neZNZglsHVOKQFxfmaQCeDvGnuT9VB/KC1ZuSSaxF+bTWuPSWxxOWhTJ11y0UkXORveFFcHK7xnHpBmDMv+glw6
# DATA KZtxGLWnO1ITRwj6URpUVMJFh9h0NdNVDpJ1MYauW+91MNyVKxFDpEpwiD9LIQdw02tp7hvLaWXuEUzOgFkamamkc181vA+o55XE
# DATA SdBlFXOelwM70KzkXqD2UkYaKvcgO8B78NLAPzlgOh0HTfvwKCJ6vl8Oz0t10ND70lwChE47aB+OUxk258izpsApWMTUItmwIy/s
# DATA z9DpopMNVBhyVn+017ffRWgnSmf2QztrWyWSK62YXsKFn000f4az3G1iA8HxtjBsnBMGzmhmDnnl+otJC8rHwVEtglRMgZg2twCn
# DATA zK36zrJKOW3SwOD/7DfGz52cWyXdOzqzPp2eOyMAgtecdJZOl9YDviA5bmNsNs5DYhWi2XBVLSTZOuXqKZlzMizFW1tn+Gyix3XJ
# DATA flWO2bbrSWcAM4z3JrXOQMv/2haGpNYBkrfQJoomiRBsF/yAoeBCQDW9XwBQTRUrlKonzM9TFDrki2GwP+7zvcB9tEdwONE09HFu
# DATA wQo7KlZ6yVPnArd1Xh5OdWtY90xjKV+u1i3ePAmXTPwdbESlaJZHKbce6BpWI7P1hoUF+G6TSKnZpOE3m0ikzaZMgBPvx35cCxbM
# DATA VgjkhHhbhMNUnyaeqT3+b89/Bpv3U46ZKXAKnBlBQp8D/kIZxFHwY5AKCyaLQKd2zvJRdrrxsDMqLTuDKL2LVEG9ryRvZ2fyF8LL
# DATA y593duQPQvj52507t28ShBc9LduxrJtkxKJ0XZ3eYXfcVgiKlIMrryc9Quyg8SfD7IcMWMQxfBTOO+52E/xA7Ruevlry7N9NpO/z
# DATA TxjuR+BXdMBRxUUA+jlHSlt8mWOP3ER1z3+OSHUXWo2/+v/X/2B3HXTxxITtUxucfSPfQJCNq2tr9C/8z/936erqqv6bni8vLy2v
# DATA /VWy9JeYgDHG48Dn/+p/zf+9/PLLuIGAK/L9u4oUpshcleiPzZIdxCAdZt2slSNqGgekL9dWaq+t1BYWdk/Q5d8uSDk7k9EJnA+E
# DATA TinxZIQp3DnG/CYnWXdAYWsnyDYQ9xTe9sfHJwtUSKtSye6NrSqDMh9lLQQ9o7tvDKk3fZSU9slJ634GvcswEAWvmts16Fs2pGj9
# DATA NhylB3iEInBfr6/9Bw7tw4EQoB9mh2MGEkEgPpQkGRR1AYG5Zx1FAd9Id2eN5wQOI7vT6V+I0zjhfIc/zP8D9v+rV68s+/t/ZWn1
# DATA v/b/X+J/6TjPRLBOry8swEbIR8l5sjXs5KetG90OKfD8K5lQ/BNt61L6NwN6uHhIZdLydan7wwcjuxiKIQ+yA76EKesv7Ny4s0WZ
# DATA 1u5QVk8Chv77rLTHWdJy2jl1lV7Adx/P64ghCUKpxHCo5GpBCI28z+vi2l5cAEV8aGYfe3g07jHSzzAb53g6lob9B2XJCadykPcf
# DATA JH/91/hPTVLmOdAK9ocoSCaF0sbShdWyhwOYoPURVe2hLPXBB4nz4nVKC3wTRfVyOaifH4IykNeArx4jVgE0wnOqnnzwgSOLz1Xn
# DATA crKsRiVFRTLM3UC3OifkcTolLaHMeFai2knj9WhT9LsMMz1ZWGghGEeiZxzUw/sd1EFKTF0Vymyj8sKqNUC75kuLP9hbqr7Wqh7t
# DATA n1+bVPXfa5Pqmv6xCi+uvdY62HeeqL+XVyavLNZGWT4q4Vdw/jH9izVxmHalf6Sy0r7ERkHMA5NiYX6s5u7byepKGeGIgTJw3QQr
# DATA drNHCrs6p/iAgXpt2DSdFqaou67AOYFuJOH5VEqyyyv3U9Sm0Msv4WmrtQadXdxxeQ0h9O72Oj8ag76XPMBzsA7bm8Y7SSby8cXF
# DATA ZDvLx/BtyrqYtOjArpIupiD8KsqbBj9HNHqm0r5hIgscTh+hT4fZ/f6hnKNHybBzfDLKa3rZdIeBzF7S+0s9LasVpsn3p1I89xLi
# DATA JcnhSat3nLWvq/tckgZ0AikHn4Fd+3monLGoC8uJrTfMDMKCFkwhQbPj9CEvqls9ZNrENaskatfWzabF/9R6/QclDDJaXkouJatX
# DATA r8B/r11do3MOnWFpa9STvVqtxhtI4vuctdlFEarfbSfHwxYMh/UyUP1h5IM+JmLBpMgI2jgGsQnWgWDKNbhjDdYWRQrVWp+zObeQ
# DATA elqHGuORgKydRUYZrEN0OuKlpjGKGBRbUPX3XMzDmkdeiYLZV8YKpt1znPNJhVbiXGbPmrzJxFlmYdZwJNVQ4iydy5LBmTfEZasT
# DATA 40WIpC7GOK5vbVrhbp0WLOY7eDFz1O33h8RAmRTa65Q7CgHHKWP3Mi2mrgjdKeDwbyTnCJDZQrN4HRHls0kCBAUFgy+pyuGHJuVk
# DATA UrE8YJEJVWBPt7rHfdiwJ6cwkrd20PWEaGgKk/1Of7jJbCnKbhFhuNcmY6PNeYOHakMddlud0/y6jZUO3eKnCDkMq8DuDaYJ86lz
# DATA 3X3cDjKAfRgAbIVDxKuDphYvJetJu3N0xFDMZKgnyF1gOe8DxRu2ipmjcmBjuBcVCdeSS4vJxLkck74B6fJfdAfPZznSAr6QI0De
# DATA E99s2OeAdQLS/vpznkrWR539Yvj/1J1js37F+bGtuj0avWPseXEEn7LO+xUczlY7+ow2rU3CnTjjfCdq5Q6Q+FjjfK+U3q09hqUB
# DATA Jq2ww1vD4/ucLLuBqQbU/PC8cOuI2wj7BsSQc5coIzPZZ8kSgf/HmKuixDLvGzVu6l02jb5RY3H3jVo+6KJeV0sRLjt54w3MPvZ6
# DATA I3kV93hgEwYpdjDChNNIjyUtGxPQV2swWCSbOw8xX1SCtVSqDo7Tco17s3VcLp1HLyBhED1GOtwhwqzreYKDsHZzfXf9zfWdjebd
# DATA 7VsV0PAf1pOVyox2dhk9/J1OF2TjOrCe5hJiPnfa3cx7tcqvgvYmyJXyw5PstMUjh6+XirpVruUZwhJvtYYtICnGVqC6sLQwvSkF
# DATA 9R4iT3O/hBwUs5EBtYM0EME8oU/b+kxJ1tomVcVjXAQ5XwK5Kb5JIPB0kM10/p4FHRSRUBRh9pbY40rDDVEuybNpjNieJ+OvsHP3
# DATA zZ0b25tbu5t3bjd377y9cbt59+7mTbf4+taW+DRUguwMU5rb3rgLXaZGjQW0hhJFiSUu2EdeWgk21vNbiaO2qtKUqg1I2wy4ay3j
# DATA qSzCX372OT4iMEd0N9CAGD+1IHDoRu0LSittICYCuIy42fhXz35Nl3JxoEgf3KhGIVdq7h52RjfIOSBZhmPJGqmABspYhRG/Qr52
# DATA tJ1KrO3wDsejvc/50M4NCVRi1FBRevLk+sJfwP7TNLv/z2oKnm7/Wb5ydc23/66uvPpf9p+/lP13i+Qos/bKIZhS0qCZFfYtaRSB
# DATA +cTRsrI2aGCUt1CugZBTXl1Tv9AQpP7u5wsEGo9uT93Ogbo3QjcCVWSYqb/w/k//rXOHqCej7HSA+h03OB7CkXTAEY+qVfQFwcN6
# DATA QTfNAQyC+MDeZ+T4S87ZbME9as+DRKqAR83v22/eunPj7bJJxYiAo23Ow9hGGADJv8XJGK2LR4ZuJ3hSBG7n915WJwueEAvVdpqb
# DATA O9sb3y3Z4N8OGrhKeYq5fGLJbcxtYindvP3u+q3Nm3KqIGSGC4floeIyCpr6EIrFgr5/vkRTBQd4Bk9L5UkUnnzp1VfLs3pketJ8
# DATA B0+rNzeaW9ub767vbjgY+nQ0yYSa3EVX/NxF2rdwwfF555Wn/zqps+iJkEi0sJOTxvIZoLfkq0BL0dUVwoWYsQgq+QaTay3wpJRO
# DATA KzJmhxtG+1W6v3ZyKeyuKal6zBGFkhhCRqB+4yBWltauUdTuvXuUh8kui/GT/WG7dFhGe9gqPpKfIKUvr7zKgYN2rfI808GBvSRN
# DATA UWlxDbGzdFFsn3QENQIKKQ49I9RkMoyTjyVFGqUPBWenzZHZLJ1fuiTeCSrglII/wqDiSbBzTXMqifvF8+bEZws4z/otNVe3199d
# DATA 37y1/qazjVVsM8fL2l+9zW92shEacHL7+7e9gGi/NZ1RgNiDjRypP4dDx2fCIkrpST8ng/zBsNOmKP60h26WZSddAH2DDaJ+b+Ep
# DATA ++tingvc1Zix259p1b9Yup10b736d63q3yP8vfmzWavuA/8CQp2kbNi70KRL0HnB5BvyTFL01asvEkS8BqvU6KBCouRlpX7YHm16
# DATA MmSBUN7furNNHsyMv6Bdl23XIuv7+k9Mt0L9sPcxx8ZSqLj0Ub2ituA8hSbUqWpYg9qG8KZGmpu93tAYIQpRZLpmM1gUSYHmAJ7h
# DATA b2WbU78VqKj6/aNxximU8MfRsHVMwocuDEeu/iqBafPX6CUe/sAbll6E5bgDe6mhxqKDsIXaprX91u7u1o60vL3xv93d3N64mTqn
# DATA jrbZDg1ZV1TTwOm3tu+8uYFsDMQstluoXNOgTKyPRyf9oeik9SR9ExRqYDOEIuerf++tv7vRXN/a5JMG1AvyFY+W0jMhyKXvIXKp
# DATA pmA2TEkv9tLvVUF7edAatrM2/kV+Xinsp9oS/L/l9Hq85NawD9x6P9GzitqSZ7VEUicBDb/HY28d0IqShr6Of99glLMuBppXdIrI
# DATA nC2oiFbAChrVq9F/sdw1tKqCRq5MQ2JaI+N6nmn72lGGjGPGHAnSNLBPGSji3ouPdkqqLxAl2qJb3Tp3g3+wFY4uttSHa/331X2S
# DATA 0A+Hx7QOsQNsV0CzKwp5jSVEJxn33s8be/v4Atkwd7vEw6G3dCOjmj/ot89gMrH65Qa9lqus652jEj59fe0SpcLB/5TPnUm7HumX
# DATA ahh6NuG+1AaYu/TNMRpsayifl+g5KMMTPc3kT9YgNzJOkC3F4e0hyMHcULk26rNdi6Q5EObMdLFz5wcfKEst/X6p0Uj7dLNMN3Vc
# DATA qKaX1CutX1jVolNvDXFB71m3CXgxUUkEkvPDLuxBRXxEjzj2yUKJiLtUbryuiVlddjd42YizL7YGnUW+DF/Ul+Hl6zDwkvRfPVW+
# DATA mzgCMU2XIwPQMDHX1WflAjz8atFVuVUXms8b68Nh66zWyelfASPIy2+oi3X5tyb/Ql3o/EtuJWynHOuu/UmohuX2lvbfYIv43D1e
# DATA TC9TlGZ2d3vzhopKUI2JdR0YTrlU1iYrWBffXmXZktiJ0UJ20bDmjxDFUFunsNRX7KvIOPWf8dOoZYoOh0oCZQgZEVOzcEIotoWZ
# DATA DxCAuw0VS3mnPNsXTJlvtmosX0cuQ/5LpDJAgYOsJCERRg8QBUYOHeArHIVdUQ5WIhIVa1ChkiHfsDUMejTtsNxa/+5Gc/Md/G8o
# DATA T5FqrVT/2m6Gin1reHZTxZiUGF8E89SqlIpEETTkKqvgR/0uMGgntYKK3uJXZYkKVyYxDDgzHRbBjE2ghHyfRs6Dhi0+sY00cv5S
# DATA KceMGhPZS7ISTgaqFxHcg8wodBcWabxYF2H135ey5U9L9OeC0rZJIhrLukTEZVKh7hO6VnZImaQx2K8qCPTkR927X9aUuYdN7ivM
# DATA QSyO/yVRyYOICVztGdWin5MJwRkJKDSwsMOSHojRVsrzdV5g7qtVRvCsVgegfZCqkwnCp43Ex70oji4rmgN6DgtKBJaaSZAtF50L
# DATA 5UyufcVtr3IrPe+O/tP3Hi/askj16zdubOzsNL8DOxbFW04PSXo6sx20ExrQGkrSUsR85IvAsrb5rIX6wI+zNtrY76NGr+aErY/X
# DATA k/ykNWTvj4Qz1QAHOrPS7yL3szzVOVcXahALJklnHE1Kkt+56FHiDQ/Cd2zzp3VrZGlk30MBGvBkQSWdwbZMp5DlUMKxvKRCprgb
# DATA Nowz1ZVxM4KVgr6INtQfnSAuf0E7buot0eUrCVUy2X3sialhS5gWQSn5L+l8rmquHDwO6oVg4zF6yXlKSwWTcT6ZqBOEB1T38qfu
# DATA pTYyDSoM55cuKVasIAlsXVlSZqqcQroqWhouXeLlm0SUZWvqDLCd3TCjdZyn5DAFXVcEneLY4Tf+M6kkAdlUhGbMUenrjfDM7rW8
# DATA b3LuutlbEM5LZYd4B6Ob797eubuF5gGta4aWIEzYZOOEaQy8igOA9/+29+7NbV1Xnmj/zU9xLMdzAAkAH6JkBw7aoUhYZkciOSSV
# DATA xA0iKJAAScQggOAAkhiZU7EzPZ2upJKarvvHranq7up7b92/FcdOHDt2vgL1jWavx37vc3BA0e50xuqOCRzss59rr732evwWBsSF
# DATA lD0ljQguXzXJwo+ooqxMcDSQ9EwjBa0Oagrl9kfcXH2AA7SspeWBDpl6JnUoGS3KHxsQ5yVb1ocVPbc68ErN4T85p3t9e+vtB5vr
# DATA +4FpNmcXQ9meibNtAoqOvqAVStdNzVflO8a8tyeTNnAvQKTwKQPh1mOZ99BOlGzMg6yEp8AemfzR7+dFVqSa0TFwoC1AzXjRE+8m
# DATA hcZN3SZMcrHo7WY1BIwH49KWwwii3RB/aFrp1pDhF/CXkvQB5NDA6oLNvRRxUuYspkyDt4i1gEyaaK+qHN5dZcsBvteIKdIBcqo5
# DATA FgVKJEDeh6g04xeIJzRTZEXqE7RZki/g3m561XHq1q/N/5/DPq89DCjb/ruysvr6qmP/XVn9xv//a7P/7p0PjsTdewDGQghOIU8b
# DATA 2/N4OO6d9DCrbttMb0MueBqDH+UrFPgwqdDTiWHd5SecHlUaY4+PBpO+/AKIiuIN+VWFA1+rDRku/FexFn+v/i4oKPce3WvtPLon
# DATA GH1rY/vh2uZWvLC2t7d5f+thfWsfIx9QEIEcNeP4R4W3quTu0YgOJs1bxbe81/GHm7XKzW/FwMcqD8Gid9RvJ0m0gduRjhp96qjs
# DATA BGJeiCEOhuMzcEZijpVq6+PD17yGE2tkKx+9Hf1tdGd5hfwq2SkLcgUfJAcHr7316sHTpaXywdPl44Onrx83Y2ZhnhXP7HpMA22x
# DATA ap2PR8eMwDzasEfQE98YYQRGpyrlc9oSGDeFzAWI7hGtrt4OmifmHyC8SSNUlVRID1WIe51BO1bnSbHSh5yxbJq2budWRDx/LEB1
# DATA VliwJg4Digbowz+28/YeVAJAE9gWWH3voDU3rsRywnB84hH8FQPrUEozcImE9ISYlll/QoOfk5IMVNT9fsFJSi12zNJT6Q176334
# DATA JPZNDKhP40mRrxJj1QPDEdOrHYE7/BYabPcTLfFHtPrdXb6QvxTfytXeFaieE4tKW1WjWl5uSjKmLHNyItFyhdQvf5Pr0peuKrAs
# DATA q0u0LJVYXq7gO10BdcIya/yLPPC18t+LwVZa/63cvCUeLbrPijdp2iGX3PwjZQEOqYSMIobDjXSpGVHQiCW3mblXsXGTmwVyq/Ld
# DATA UkOOACOAJ3n6LG5Ha2/DlX3/nTiw/a7DDYj3KCCvbA0nbwP0i7NVwbuGZ6IacmBVTg5qLF+pf1FhfgejpZXV6Cb9MX4dANoUrMay
# DATA n01Zl5rfd2hlJXgxy7e+mPaxPWm7PkPGEG5Fy0Vzs0Hxoj3Mq9EWryfUJzbDdx2JCDZHH/SH5Jlibwfpq1JRAc/AWN+LZ3ir/WBX
# DATA EuX6bn1tfxbFluSdI42+2rdS6CvglpZKbIqUXm4VPTU2ypIQQ3P0HrdZ4mcwtlb9h2K4xvete55K9B682xucbG47WzSlf492Ntb2
# DATA 6617j/betTSd8pXzXrffYb7Hq22urfRKQqwOcElKCkiMmY5JijQJzEVnX8NkPISlTroSRJnXhVIS06VP+9b2fuvh2tbafaU6UvrC
# DATA jMzjJrvWue09nq1/shi3bsEqE0avm4diQP7CxOUh5EtaDQSGMsrYmFkLJns0FUxQMYMESaljOfpODVkH/liEb8t308QTpy4W0OHw
# DATA DggudECjo9JyaXnlDeWoZHteYbOhBo3GeLxpXeefsfNvXJFeZLb4Z3pZZdLBKgkC/g+GWIDIfxcLGmkO67rQaeexi5QeEjtrir/I
# DATA Ns3qqYx7CChxJIOxKGxBY6PioeCZVExLyqNBL4S8kz2H69sPd7b3HLVtgLP4tzvW41LkjFTPF4Pqvjmb1+IQLGcDJgv0dXiM2VOk
# DATA f6TvC64pQRFnMFlF0PKCI0ISd22WeOJQuZBB0cm1yTbelqRJK3GF/IFspY1mqCnLa5brCYKDuS011Be7XpgUQgFB9zsv4bxZV4Ce
# DATA C/hug7DHm466F3+T6m68RuAT38pDayqbaModIR9YghCWBUno9srV+IEUgDQWJHNPnkymImkpFH3A2z5tNqXWwJ3bSxzEMVdYRq6J
# DATA 84+6aa2kwcBINO6i54yj1C1aBxhXkt6KxJbjgg1xnwOvEr4l1gQ3Wy42lpuW87kEj2tU4fIHnoo3RLkb8Q2Djn4yHaJoQAWXzGQ1
# DATA HfkYB1LAkiUpspJ2vddXr0J5IdBWVRfYVRqiFZdYvRKbbAV++06E18oC1iSvkfDFzF4evxoXczMW+3Jozhx1c7kq2m0GFBayGCij
# DATA cFLFOYi6tFel8gkjGvG32nIRJ9+Ya9NJi8lK5h8pzCJD7emCPdDkSHvGP7qa9vr6NCoNoSWm4VSThJF4Xl6OpEeVt4P9/tGFRSbq
# DATA tVrno0zXVyF7pAcKnM2w6U4JCeANp/qQATaDnxt+JbZp1m/pOALtKyqgoc1q0E1CzgOVaYg3mtpTycwLZJ3v8i1Xibow57HOpCgb
# DATA I20i6jVYcj7poj6QddwVTghRXAjTBee7tsjDaI2qk+AIKu2EVDAC4sRhDLpaTDnmtInkUaEqiB9IjipxHIkvHMZnvSRBfx9rMz2L
# DATA cbBChONBi4sKhS6KR9yz0+5T2YDMnErle50LuQ+13YHDVgjTo4YhAIykBTchvmvgxUnfFvQd1b80W3eVlN3NYQXqSqZTrxCyWW0O
# DATA RmHyTxqEv/eNCaQWPJ2LKcxhJYa5OulO+CFek+QSoJPUCCFPduUaXIS0LfRuwy/dhOqoQw29js38EuM7a1v36yHGrneUbJz6TInB
# DATA nGc+9Vni7tmwA7hyHS3/X5mdZrFSJ5shi7MLaY4xGczxilKt0Vn5dpCQZkq6czFpVxTO4sUhfizvjikidXrX00/K9LFURsNRQTTv
# DATA hgp5UnPQ28+vDw8KKYekllfJ8FwHJKrEe499CvDC2JmejRLl8tYdJOBM1E6Oej1SfEOUHoCU1FZkOvIcbovcADJzmP/DOPYcFEIH
# DATA Ke6BV+ybBEkvStAzRGW2/0FjKcuYSn3cQbOy6SEG5WBt3trTrneKA5mJKakpwx+/vZBFSYqPXGlA3G/4o8JwwCWXl0b88ToVWjVw
# DATA 44Iq1In8Ct2Y/UYlb1N3Z+s998YvS+c5WFQSMalQpAfJIusHxR0ylFWkDAMDMzk6x68WinCaWx2hemzNHT17OZUu10sJIEBFXFsa
# DATA vg6wI5T0IiGNUIpjjU7lddYe9I5BCuEkX9rDsGF1L5i3S+ZkwoewMZ/i0nNWMMwiaepBgueW48erc4E5kphRUdEUmXI1cuEJ7Njb
# DATA kjrmuoPpGYKdFiTR6KlrOknIJugCbSg+fO26bqCgD91iuKGAyGqQT8gEiCsLdGSMO7xB55FFjEZT5jOljTBlFcI0wYjeXLunUVjI
# DATA rl1P5uw3ealk4jlbbymNGO2kW8ePEAforaGkjjG4oSdCbuY6510qQmUyOFc1TVZwZj77oEdb7nRAqv6F+Q/20NzmXhxtXDWYqroG
# DATA 3LTuC38dUOCW/99Z74Tx/a7VBTDb/+/28u3X77j4L8srd77x//s6/r36yuI0GS8e9gaLEDQxOp+cDge3IUpsezQpCzbB6WwhdLQ9
# DATA 0HCZHi6pBR0JWJyOVyC707XHJ+hvt6C8Akfn5I0HmgzYudITT36nQN6fwm3wpd0APfgYSFUgkWTAy2+2X6DpRbhw5dxdQSiaTpem
# DATA VJxoOsafOF2/fSjYno+EsM4AyFqV9gBLWjFfptWWKlJW4woFLMlboczPUgGvbLGQLfEqAS1IwDL4NXc1xqv6LjzjVRkqoV/1bMmm
# DATA Dprj+40h1iDo3wIjOW2PEY9kReGR4BMTkkQ8gDNRZ2yTV1o5ZPuGm24PUOgNZuobK+sND8e17c7Go+C2i+mNS4NTzkWmGylZnRhO
# DATA g+0WJXvqlU2YDUDiG02mNGHT84xZkXafI0OZVjPUatylmsoKxoOt8d9SKOZOGedrrI7DYKpHYmfWYBeaN5iixMmR4TTtfk+ISYne
# DATA aG7QWcIRlRh4eWWwFHqsYmllOMVLbWephcXMQqirlv6jlGVIRjvou87NghwNI4bQ4KWxE2KhnBIbW3sAsmIU8fFwsrBYSrNH9g47
# DATA xXLiRQ0lOwd/oLea6vYvVcuUw42c1i2naOtWcx0uyKmgJ88c0JOLrxf0JIcjIT0r6K6XbGdlJqqSdpUGk+Dq6m1nwDXtd41T9cZS
# DATA Md16olIVpXALWj9KkDcZUpLmAv7XIClQmD0WMwCM2t6tJQ7jzsbNKQV/x1ao5xzuULMJyd4ioYBPJErFOmXQRIqlWhuHOOKiFj2z
# DATA 2hOdw+g02tcc7CbDbDn4QLT49u721n6rvrUhn7GJ9zH2EzLcX7g9GnCTXp+UjQxEupYRJYj2h6uzwQUn6DDp8nxfgaMC2ryQzDAo
# DATA v2D1k5p5NdpAliEx0RL2/WofjYdJEmGGAhXsrULYJkMEPD9C30pM+siV/Rhg+OEn+QrH2hIGgXhOQTCHXRB8yZezQ/jo7bPD3sl0
# DATA OE04LpejaBP2ZIa3pIbSnAwIkMcfsLzxrMb0SAHv4csxQ/IXjFj8glHP3GuW9g/7h9TUICcG92DlOGN5qJLNRHcqsG4hK4sKPNYb
# DATA XtKymt2MjXUcRiWwXa/VKJiHuiNh7hOOCfXU33qXieVSyFeqEWBdAJr1OB27K8i61ca0xsiepRJOPfE4ZWKwyhrZpAnvvwVpACy/
# DATA e7Fbpv2JVgImXQJWFN3URmqNXkdmNG7FzKAHuKA5BJtNTDFoSZ3fRTBtVdXwyQANflhlZcyFquRSs9SkRI+nR+NKb7jYH07Aj3pR
# DATA hwt7cDCWk4sxCUTK0NaMlR13hQDS43uU3alF6lR5WXn+VO2xoCZNva5EBL+TVsiz//PFbOqDyvOfn+g2pr+4ema9xDPpftI9Awe1
# DATA 0B3WiSAveOADEo9A3hvVAxU4T4Hk0IZvHJa/wEJCCzy9QMCumyGoTjsdPBSdXQbEL9WqUJvl8cDeGFQKo5lrfcF/Om1suCpHlNH9
# DATA ovICJ6gQCDYWYjckukRppGbgboiv7p4UjwqNm8ZLTTKE1Sh2/Kg9gixireF0MprKhxPCnaotv7GkmCaPk4YFilA9QUZuUY7xJ/HX
# DATA ulNA04atDWhY5mCK4hHeIhkjEz5OUf5lIJRkMqSvCIciwVAQ4uUC7C4MnWJ4m1LiGfT9wl5TekaMdzKAeLrthID7C3bCoxjyu02P
# DATA TiPjxgAZIV/87PIjwEmKLr988eGLDzCNJGSd/OjFzyEpZHT5kUwpGTtQ8+BC/95AsIrouN/GETOC0weYypelDn5ZQj8hMNPH2Ozv
# DATA Lz8F+CZqxclE6bcFmULA/WYIsCeDXreDDRrwUNHlH8T7f8b8lv8EIOZ+HevtAUOMAoiRlHG4o5129wzNYzE/QDgrE3/qk1CdzCPa
# DATA 7OpkqHrw/c8w9/HPMPPmh4B2JWYmnPBT/BCY6KKzsooa0S4LxEgZCon+yZBBFCDIkn5S1+HeQBKRfASExnBcJviWnIBP07r668gk
# DATA ncvnsZskVF4o/DSzheP48n9RCmgxHR9fPpetFZ6pLXdRZHL5AyJ8Qcd+gaminwMwfol69XH0zNu+F1V4COO/qERmHmoGtBdU/UtR
# DATA IbwMyGCQ8fTFh7Yzrt5cglloLoVOIsBwCoTRgyoW0zXLiwXxIWUcZ61QUAgYen0NHtany7UHR6f2jZFnG1a3ANP7HNPGQmrt381G
# DATA R0shdEuF1nD9ZUZWl2Tcs80dSQ+GQWs4F3YASbFpzoIqKnVoMrQRfigULVOdp16zh/9/W3lv/6g40EtNBFOHgrQqRXI4jGZF+77M
# DATA Kpyg3tM5FR1WYlSiiYYU6FoPK447SNON04FAT3I6COJyjK6sjbh8zG/Cb8VmU2KFsPWC4pRaZA1kaCxUFvIjMvC2yAtRpcHmXKeh
# DATA 81k01u92RzVC5oaPGsXK3CTa8BDKsgCRdPrbQipQte49bySStThMyaz8obTg6XglP0QLdpi3WVF64rJqxXRJ9ahqSXwujWcGT2Hq
# DATA lJrPXIoLaUE2trREBMMQaPFNIkkpfJTLg2EZVQMjTFegngFEGPIhzOdKj4/BNRHPLPYQgRUGscs1Vjhi3ILjm2e5ZjuhN3jXSd2z
# DATA /yx26m95c9Ihae/WQEKTPALLgomJj1xUk3mxQrkO4DS10fBnQcxbXrFgsat0BMXDB/ZqK7oq8wCAGn9sWkUbnGq+Ka9U1q/o6hcf
# DATA Tnt9EH60u59+e044MFuD5wKCzYZo0w2Tllq26VTct5T2UHNvWFHXOqnCLkO2MVF/4BZ4sWC5b+FCGjyq6HtuIbwl6Kal2RQzD0rL
# DATA aWU6OcIlP4Ynhfi1d187e62z/9o7rz18be/vybct6PXVqL7BiqY5XLMQ8SGSHmHgkEVRqLjXaB7ZpYJmjwQMI4g1OCelyILWr8pN
# DATA CFHJZjBnNVKkdrHge4Rg50qqB8WFLEcy6jeRvnQmy/emNFfY79I35ndSa2PNlHpqzJbdhpE8z9x8T9pJa0zwnKJCrQKTuJ5GrgR1
# DATA MW9hqILDZOkWVy636YJWLv9k2sP0uWq+JbN0g5rMejXj0x0IMHYLMVPfHM2aDOZsalTs8VoIo6mwpRyQwdaJwWMCEdM+5UYSCd1/
# DATA 5cbeKRkpDwxcWCnkeruUzf0mviVrDVpVx3nZ7IwJOetjZZrdcdAyU/wiUwjGdqPS1aZZTwL4sCETiOOwKmt1FTFBBt4I1tg0Ywk6
# DATA YrpH/faRYGIAmBR/61uOt1+usad0zcx/ZYIjB+acdKkKG5nX1VDQVNNVPVrQIDsNrXx1plurMVcOX1GVBDBMvK02Q5L3VFkpcnpA
# DATA iafFcJ0ktDlTbpP8RU6NNw8wgt6kxZ2WHNxYWpoiX3IvhlbWhA905g0NG6LU46CYWrKFcuxG0bvkqYpejfYmw9EIUdJOJBJtQo8q
# DATA 0VokmRcm0uolos+cXRYtS+IuHiForXSnEjP4FE3AG/cq3tpSp5XGDeXeTldycvFFylABGOKbgjLKHQogNpkq6lkb9Dp63MAFzj8E
# DATA zO1uvO77nbZQVwNBP4W7S8VwwHbgVFJDu+K5ZDVxrUeRe+TRjD3zw69Ou+0+Rm9nn1LvYDHzCRSZJmF35nwnHhkSuQOgriW+FdOT
# DATA c9eekFZ/mvkGHbbJ5AN4cenHhndgaAEb60CuOtuply9P/6I0q3ANYt0qguuDkuMLUO6R9utLvmP9AVV7ufJJzlCZxGFb5aHYuu+F
# DATA lkmufU3szYGcdQzIy1w/ufKkYu+IexspywUf6qQtmjNJ/z7zOqlzE7z4BegaI1MzevnZi59Hl7+DOyc+4lwEwRlABUhhJQ/aekB1
# DATA 9SFqjT+//BK0laA4/hOojL9EdfnHPIDfzLUyKZqJHOw7fAa3+u1zyOBBypnr16kw57h5U94t9BH9NgeuhIZ0YQs1vuhgar3ws+WX
# DATA kxInIKtgKFp17NIhm/9I1ai8dtCOc934DzyxyNufFIVwtSwoyK1xgpmDpLNyZW18MgV2toO/FKSRU4y91mqJY6PVKhpvgomx1eZX
# DATA CrHS8hPMP6hDakAmydGQEwEkQlyRFjPUV0o5grSe3X6HtJwUtkXiE5tl4RtZ/cjGxpovwrpBc5y0syOLjVWAUxmuKPBV5oRByzOK
# DATA TWifwwQs03Hf1PgFh1dGxQH2MmMSymUMm4Hov/NRt6YShqFBsSbfwT/wVqJvlfCtYhgnBSdVc5cmM9M7OC0l0z3C4gBYiJy+xGnu
# DATA SHf4o2H9tv0mkKLlNSrcR15TQw6npXf5EL5Ky2XJUvgc50wFSLKxYAn8b42fv4OuuVy96z3iHZyugY4Oyi/QQCXY/lx8NqispgFp
# DATA bqMKpmqqQTKi3jf0sJpZS8vJF02eZp02Uu1vFqaq6UKHn/kmh58tAwA+UXcJ/KZMAUrJr6mnJXYJmPfForXQ7tFqIQW0WsBUWq04
# DATA 4HpK7CbVS1Jl5vhe93x2Xg4wI3Qd9NcxuBnFl/+GR/kndHrnNAhZVkiwK78ZBUymrHIukWGUcxRhWm040b988RtoBCojgyoc8n+E
# DATA 2qH9SiQo8Tn3BhIjYdMf4bsfoCUPZTghE6BIV4rEax9QoiXQlf+jkTMce/Yp0C7asrBNQKCF22YNwjPIacAgxXNKiVRY/usI4LrO
# DATA +C+8qF47/Ht2/Nfy0p3lO27+75WVlde/if/6j43/2tUw75ioozsmBA7S7nvxX8mb4nASzPKwN4FUXNLJgaW9JF8MmI8aL7Mnttg/
# DATA IYwUf/WIMMy++BcfHzaXGRn7GI7r1Fj8WrelEruVDOc9U2oqWV7wLC/3ALCiNzknA27Vgny2Y9wL8cFSXPnxEBzoIXoaLjLvSZ92
# DATA 8mg31Yqx4VAk7a7FokY2suLkG9WV1abClT4ajgFBVcMAYRC69miltG4GHILCV/WsTUksxU96KROA1MwIw7gGu/X7m3v7u+/GNr6T
# DATA iexE9Z70h4eF+KbEdrU8k6VHSKDheRo3PAYsQc0OHpftQbJJ1OoEFjhP2tz70P769u6Gn5AZasqEolVr5jtikrt8YOkMaNwFNQ54
# DATA pF1ppJO9eh6Y0KAoa0SE+Ji7Js3skDJMNjQbdNcbaTCjOLkCP2k/7paD9lCC64CCALTPWyzYwUeCPUGeoCbauWH7tweE1wVXmYs8
# DATA Y9QC+0sNNPsqwLkhBr2fIISUgfWKFAyBAFCZIeljUTNvkU24ZKewUCzplTCMpUnT+9vbAF/5LhL1nu0WRXXIuF2+jtoYZHiEtjtl
# DATA 9DHXLtbD44h8SEnvf4a2AebeMgxFXPi6T9tHkmJl0jpiww4geNZGUETfcpzLkB2Zz0O8jcMML4y203eJDRZqlA5Qh25+JoR1Wnes
# DATA y5TkDay0h71kVG/tKK9Z06WgZGy4uHjh8S98ORidYSj9e53EsF5YRoUUC4aMfyjaAQoDQckJpd64K8OZA3ns2+VjCBp+trxSurt6
# DATA EYcdE6GmvCx8fXtrf21zq74LmJ31rf1t+yBRhDyPEeUmdIBc+MX0kJ5OX/DFfAyfELabXoDFFI6HwaC94WJmwZB+XMWKzGhinpCS
# DATA Cz8qFuUNZFYW1zLiLVKsHPp0nCNYJhAWA176NKGGCkXGERiEqvVRxlLkivEJwgMZVVYgt50gBj8uqaGqa5oxnI7hIKAQkXqQYg6g
# DATA Z3PeuUf+eUSuZSpgPA6hyQXHyE6MKR7PCyE4G/QwYS8A+MNifnIRBBbUmzag8g9bfsyUKU5scgDH2s+hko3Gw6nxxGGjstAERynR
# DATA SBtkcLiJ7fBQU6IVg07WNFMp4/BSiaYaML2jTUE6YJ4dADJJsoaeKl6jjOsAlzltD5OKzIUaD0wlsA9BiHlZWPJuTwrFLKzEvClT
# DATA CqGcKWasKc0M+d7DY6/88tLSUrGYDZ+YPUHbPxBHSDhXcsj7N0du4mJOkHdidg1bDmxaroYcpisEAnQIu3ClDKpiYWay5Fzq2ZAM
# DATA s7DwoH5/bZ1kS0pzvvcVn395j0CJocD2DgzURTHVAlLgoaRkl9OZXXOcVv5MSIDg6WiEl+UZnUjrKW2F1B7agLUzezpvuGlRYVGc
# DATA dA1lTWvcFWIf3BWka0RVuiNKp4lsD7yiL91rvADlHzYDoiA98N/xHVM2Xoz2AnMynplZbWnXDgMOISNTXY4IZ6XAapnGPMKMlhIF
# DATA hzdreBkzDMPw1ElLi5YDgcdFZcopSGswHR3kpFIV26FORT9RTqCAOtLyqKLc4+plLyhf8eXkKheT676UuKHwx9pfxxLmjY1CPmum
# DATA T89mx8CwSgN+CkyRqCoHxoBNzvrbK04vwvA8WhbwHXRmdU/tAWq51zHxuPSvxXyR6kEen8/37AoR6SYHdRSTeFjY+zNFxoc5djZl
# DATA nq7MunF4t405bhr5bxmWn3fDz0cz5+3Dv3nAnBpfHX5GeQXoNhEG3L7KVcLwDldaxnFh5uXCuXfmuFq85LXiSleKvNeJnFeJ67tG
# DATA ZF4OruGOMf/9IsXvT5PHQs6bSP5bSAAlxESS0FcOzH/h6qa1I5f4UbDSNMEdfN+6nWRdiWOoypwhV15cL4RFSU2v7LJGtSD5rOuK
# DATA ZCrW1g+pJcFVd9+U1rRmKpfc5+CMsHwi/aEw/2iWeIHU9HDz/u7a/ub2Vmtv+9Huej22Am2ldxKHH40I4kYzdbG2ujw9ctfL5PYj
# DATA SLNBsFCW0RJPN6hc69G5pG0W5Icepb9Sy8G1UyYAt5NK//Zwc+/h2v76O74FEXTr3L7gy0jcdMBIlytaHUKEzb/67oOSsfTQRs2D
# DATA ZIEW5D0RXe3Y+iLbRh1oS5tmLKwjP6MbvWSmRk8RhFZQCsJVyiO00q12w6anGatOystE5zBwx1L1ZBzHApVd58zdAInbyIhc361v
# DATA xOm4pXkuTS4STp5Z26vvfn9T7cJXUaBIInH+o9mrTMhQ0vJFp3kCcXBiCqLD8fBJgsrr0XSSVBY8yaYRiFy6Gdo4TS+dZEjDOjsz
# DATA 9RVM+K5AkHJWSS2MeCBz5jFAc0vI5EAEtCV8pNU0EA/joqlHkhPZVmfca/B+wp6yYCW/E2SLuQE4V8CCL6mk4YoYk1xzcsa6rvUA
# DATA mkdfmubxwH3FtM5ZFLn28N7m/Ufbj/ZoSfbXdu/X9+P5cgQaY9eJApdkILzHu5xcWyg4UBUxhuhVAyF6yhNAW5H4Ed79LpSPzBQE
# DATA YSEKcHuD6dmhUmegxRr5SMTAaIzBBq2/qWBFJCL4qDsGHIUEMYUQcQw3JUaxgcZIma3B4wizbSuRHHvAbefWSvwnUUZYlsDr0EYY
# DATA 28qzKxqNMZPPFRAGM2SCslWErCoBtSdHI6MUrNoh5MscnGjY3h2xfOL+jXsLFhd6xIWgU/wxYehgyzAnGivpAuD9pTudAU4JLZoQ
# DATA oJxdpCkBP3vHx11Uz2zu6NrPIOASwDqjNvazEm3hCSHEOaDj9sBwV4QcoV2AKwwyCUeGdPa31r5423smKp6hgUhvYJb6QAqk1u2C
# DATA uQifkY7QYfyIHp41VdIXHXQxs4fGq6k8jCt4pnweWSegHB6dzadr9UKdMOmdH3iWds2fCUildACztR4X1yNAvxrtCz6pFgQ2GDn5
# DATA SL4qlw/Oq8ddZL3j5LQ3AsTaAcEdyYtWh/EnPctS6LQwZzV4ZugCoZMjJ9aXbzwIZHiHOIo2xPO2JkOkFoMUcpoJ9Ka4AtLoQgqO
# DATA p7L9sLGn4lp/VPL3cEr6tIT2NfLTMp4Mx46tUvXllTntS25VjpytEcHTQUZTPAuLxSxeFxREmWFK6i5CduEreNcR5QUg92cB4/ND
# DATA G2bHz2xmZpUgCqbHZnQoPSrQH8qOSr0ycyXbMUl5/IkBsgf5NOSNIm9f0zfxJcQ9PQop5klHOMN11zyjpCTir2VWmL17j3PRXxho
# DATA klrJ2LY5rSAvZWrjRq8Q5U8gM2wBp6uU6dTpWoakh7l/uPqXHu+S7qUpldIsPPe2kB9mTn61huurcelK6QO9EmpYi2HSOaKEJtmA
# DATA L++sI196iRrOZp5xQ0MxWMRqo8RwPUHsGUPC9V5C1Zrh5JmOrICpdXVBfgweIjLzsT16PnOCPZp98sz0J8nlRaJHWVIdiqeD9uN2
# DATA r98+JJCVOE0ffS3XyXQ1NfULkydSB2MOzhaPDofDvumfrq4kGfVR9HKVxtmoigte0/Ffx1p1N/VPWdVq/59Usr8IgKSqW3S7c86Q
# DATA MApkeUVimgBYA+fcxSPibCj43XDQO8Ks3FyeILtOAdDSK/QdVUUIRCu8XebeKrafv307dDz7d7to4NW/+xumqKWNsS4NhGQjV3jv
# DATA Z+xMqM1BKwlC46cMyarH74e97zO6YSN3ZLFjjQUqoTAy1atrG+8qHyE+VS0Ftgon1zprHWGuhTvEOTDhtbvGI8nN+kNxnc6vr97e
# DATA qZM1xFZb59Oza7QHq8eytyk9ooDlLMkEUB9s4cSRSJp2gxiET+1JZAhsFCsQhz2KN8tLSwpx4mjYH44D1Zp2YoPksvqqesFgFQrd
# DATA ItBHuWBS51P0RS1/Nl+p8YqbgpbkSpKqVNCFeUobqr6JuLGQpg80eHJ1FbgpGm0nEIoC6Iq9iSjH6kCAogITYncEGh/MXCqVfbPk
# DATA g79YDFgb+lVjmIZQXU2jSuDKJQvPtLOwmQO0BXubW/clfCtq7pW+zyRFVndtYxwjWK467T4YiVj8BNMgIkriOnFYS1KJpFZ3ctqe
# DATA GHoFWHquEWNGgQpIJXECqjDUM0yeDMuSIHRGR2lractkOEgSFca17HTOEao5VVcAd6V1WYxEFdGrFkGc1QAEU/wWS3mVVsAaEoWy
# DATA qUu5HVxoiAB03HRVhvsE+fkzz7LNLdquMujeJHsZCCe0ftOqANo2jthkXqnFfqKNVnMvoeJqGD07GNBuxuy8PCfefbJ6e2l56WBw
# DATA YWYdPxuKSyklV6LBNnhYTerKY0H+Z9bc4YYExT0nKDJ9ZUuYrY9deakCQG7hExF0rHFqAiIuzyA0+AaBAvKE2bUiuXO9i93J0SKW
# DATA W9QEQio6IAcaYtFMEaOoRn8G1xUalr2EGv4Yg4kF76rJNMDQuFwXzW5VjXLJr4XINCXwTpfCORfQyDdgx2jrlHKSMcj2yG+ZyKwL
# DATA NSQtSnd+UXSyZPGb1mUGcyO1z6Q3lMm4Atm7UzjYO2t7rY36Tn1ro761L/mZ1ObkgIxOy1BPuemNqMFyGO04nKV+DqxidVedA4bY
# DATA hRtu6ihVXC69VFVD+1vnYxRyhE3bfUbHouMcsCEF9x6KO6e4wL3JHkvylIzEDJn+6q/aGTwiliCiM8hURsqVBK4BgpG3B5ExiXgO
# DATA a6Wx4hPQ6ybeAI+V01TDyENkrgPMOlTTTK1GCjRQSzwYxvMjLGtYn+zX8pefDcec+qYNyGxDrtG5mxqSm08NeIXYXnL4b/db1AE3
# DATA ItfoVpEsOOq78lB08iipGlWgfUqIrw7vzapO31efAVVUzdhc3mc6KBdKXBRD++eC/cEANbRjwVr/x0PcppJIbshbzY4xl6ADdVIw
# DATA 0IvCoF4OLm7K7sggZYmbi0lDY5XBu9tiRy0XuU+tg4rVIM+vTnvS9Ygw2J2QP5nJdzXgIdfqGeO8RQ9qsf3p5/vxTe8onLMeSl+F
# DATA 1wcMGfcr5JM7B8Wb6dYC1F/MZXjcrT/cFnd31Cqsb2+9vbn7sO6Ab9ibu+q4jtN+t89o+w1HCXocloNC3uGYrdJDymhaW1nJr9K2
# DATA yWkuMyEo3B6pl1H8loZw+ZRzZ550U/pIxvWcTRmd06yhmA4AapSXLKeYmVjFmT7PnzllawRjZVXWWEtoAdBI5z4VC7l43FYPiqlx
# DATA tVxjgJT8vkP2WpAlkLBNCjd+BoOQL+Q2g7MOeo8sYvYPcn1UsddpGlaqcUaWDK5kAlcQWIpC0EQttzwHpL6Y1fsBXFUI2iEGGubm
# DATA s/BWg3vZZCHzTMWM/e3KF3O0Ys2jU48LEJwimgSaMEpNB3TR9mI36DJjoxdwIJFn8ApGUmWOkkfK+SbQ6uDYqNN9rsKRGDMVW/ND
# DATA 42aGZJiwudmQuTCTLkyuGUqgqV5ZRECX2MnpdCqPfoNTVr20X4oxVuXbNjRSGhiHlohzSuO215QrlysSfUkEMNPn3xfVi3Y7rGgy
# DATA 8eSl17usxogDCCHsKMgrq4yptNDyuukaStmizKjjtLUsMafWCuWddpKw46gkCAYLxAvPkfgOMy2+oz4H8QSPpHEgEcugs2krdXKG
# DATA f7IXU+t55OTyyyjOu7Cua7bMtsU2Vyu4I9+ukPHfkenKLLoN0d+xGwpCjmODx5pOrCOGf7HmAZ5RRBjEXyW9n3ajv43u3rlz++48
# DATA 3uj1re8bspB2SgVPjh4oovuFcfyjQBh4rWCEBpSbtw4q2d+L36KMJln6OoglqTz0EJOUw2bNctg0l8lx0LQPL8qYRnQt84GtP9rb
# DATA b+09ure3vru5gyFCu/VHe3UeG6hDqGrBOA4GyqL3cuEwZPd0QmDMeHaOS7Jkdrt4UUvF8pGf3vk/rZkmh2qRljGciy5oV8mysTPE
# DATA hAbSNC8wmRNt7U60VBgmejdgvChjuOhCokPt2NvX9fmj4NeXi6LOd8tMCZBLmRsfkYM705AdaTa4A00HgtLeCVYYVE4kjRkjEXfk
# DATA rfo6b+T/+mhz170tp/XBcz6ApenkAeuw9f1zZy2k14I5CzMFPi353XwmrlpV1We8eAUSadk3xhT0kGAOl4uLjJxqqYsKyZxzbBzP
# DATA eUxOlhA4uuNJi3ltixlr4kcmE7sovUSyQdeakz7xnnnAZTYX/sv+kdBgAmoauXiUh4DrTCbn4xFNxPepNiT6ADa8n7Q68B5vlo3t
# DATA H2yJjb9Rb917sL3+vfqGmC1x0oGwjrWC/zyYjvHLgkvnodye+ve07J4pFOPThU6rJw93971A0cwUfnQM6sJ8EBTTM8TN5QmI0pi5
# DATA m2mCiiV3KKqbRoo5PmCvkjMwrfZQ5ki62fKg0H6aL9FUHnveX5ANL3t359jEX4VV6+pWqrntYVlWra8oK+GrcBZTxtOkK1ZRfOif
# DATA v4mXPiOcSEbDJF2Iz6Zfh/0+tBeRQ0Fl4T+9zSdk0bo+W+L1WwevaJ28Hluidfxfu+3LP3pv3iw8i11TmETKnnU6Icv0hRp95QLn
# DATA jFkWtfzZKq9ue7uCXSHTUvaV5/EKOkXOSjxpOkXOZ7+a3y72Muaa3EYLP6tehvrdD6nwDQiWvcz+LcsAx5UrwxrWk//1NGPhXBOe
# DATA YmI04ORfwnh2NTOSzBTIrTgZlzPz7l2HfeiqOfm+sS1l2Ja+7oSFqYzOzFdIdDUd2xpGR9DXsX8pKJ5UKhW/h8MvpHeIq6UsuM0V
# DATA dfyh4XYesh34NxIEg1A6UnKJrZFTyvDpeS2WwCbxbOSSnHAljEsRwqRYuK47Y66p55BIy5Bhw8jkiDoGRmzPQ6U9ODodjmc7cW5s
# DATA 7tbXAcECfUjqD3f239VxlD0JDzCHLcOyyiipTkJKGIMRIj8CxBUNUFZs5yX6jLYScNpVMTKKdJQPbr5QmN3tHxqVEkka4e0yVjkc
# DATA OGz3paa92uVI3frSBrr9cG3TU1Wi3To/gitp0nv9Cd2T+hA7XRMVVBhPWl48eRXRqiFXVMb5okXNWCIGHvVvYeRnjt3pJ9fdi8yV
# DATA k+gLYuX+TlBHq/7Dzb39vdjbiqS6YVaTrnoh9mfpXXrH1vB9Kjc9ftd0TM24yzwxao+PTnuPu3yz5brQ7TYaDo66b8oE9IY67dVo
# DATA OkDghK5usQdZY9oDjsPogjGFEsccjmHbaydfbi9NJaM6NqeLtVF1Lh2NxxayQRKcJ8D2TOiIQDVXRdZykSrwnJCTtiiv8FPLGUyX
# DATA zx56ieC4WsP3jJnQLx+dihcL+F4xAwPcSuUmivDRofX3AUV97XQyGVUXNdB79fYShbqFCsMyy21QGWuY4JAOybdQl8x+W4A0z+z4
# DATA XSM6sQqeVYLmkzL4ZY66FJwpxFRUn1SjhuUOopoqOor3eIS4QKL8cby88nplSfzfcvUZPL3AEBlXU09MB9545oBFkLhVHg/7ae4l
# DATA bk3DkxMKbH4Wd8Y9TEdMRsqy1AENR1J/+Cw+az8tg+kdCi0vnZEO8mmZxxvfji/cBijm9Oi0e/Qe1jARcwdDjdcfbqB0KagOeSr+
# DATA 97gLSAo3eN31ZMAsLKKxVcjKi1TnjWJFcJ9BYVz7WxlujilRx5Xhe28tVZeLxcoRAjMUik4J8RMjJ4gKhUQDXb+DTJ4Dm/UDwduA
# DATA S4kHyysUjDqetEbdcW8InnTxylISX1ykHa4w4w25WOIaNxPYA6529NG2UD+TQe6eExEti7/OFB2vu8bHgds3fiyDJRiCQaXOttQm
# DATA ZH+23nim3hC9uFBvQZcgew4slvY35CFwBbprrmyRpqy1NpKOq5Ji9tXizoreAA0Du4w8s5gAPayuVJaXK98WIsqoN+jGOZiCMnjC
# DATA 7Nzf3qjfe3QfCp+J6evBvW1yNKotxTiLkh/EbyxV30CGt7p6uyr+Z3xcnHZGSMUyIi7Eb/Q0oU9YNRSZVh0PlUxZhjDY6iL8Vz+j
# DATA makush7Y8l6nOZNdoJnSNUmyMOvBZxezeDIJU2UpTInLgqve/2rc7xzuZfsXVxFMpeBTimPCdqMA/HUJDK9oQVbQh4uXgOlJ9Qg0
# DATA NWqZytBUvX8ODWpntkZBXs5s3WZQEZXbJnbhRjYRsqgNKcdoz5i8vMon/ThBUCGZ1LeyNj6Zwm7dwV8KEvoOFAatlli9VqtovFkR
# DATA 9N1q8yuFWEW4A80S6nKtESt9elnDQBNIC7r3xwTlM+FLD2sytP1lOu4qvlyejvv8C98GygBMjicYiFXq7Fb+lHhVEfTC8BF4kyxz
# DATA 0Coyr2nSLQPf0d+oJpKNXMwDeRSGMBuaGTNTLgP5itIQhVvbQRWYdIAxpEvTyd52IIpRokfkwNSEu9YU2fOhRyzH2juz05BSVU+x
# DATA Traq0ODIgGKCPYQHCGKodj0WvyRo0sey+AdKJxpxCr5VbDCFIKW4KBPotdaZno2SQhBgHOslDQd+NPDM8bvJJ7uDRJBXq50c9XoM
# DATA Mc2yfD+rh93YUvyi0R0Lk5JNrAC6gunn5JiLwdPX4OUk76WmEasWOT0o2dou8MVEzZXbn6JaC/WqY8HTUy+B4mdNMd8X8LOy0NFL
# DATA qU6TgUHNWAvc1hnUIQHAVG+vsuAuz8hozwVvdmfJ0LfRfLNy5Aq9MthWRocMvGC3L/Dw6g1rDmkCmIQ90HPOAn8zCDOzH5K7u6OX
# DATA uuv5WjU2DSph3a4YvsxKlWVMJGg8YryvBuifhXQoEuvGCefAUItnD1ceikbmZFb4ewuLTpudvBsxu1l9AFcd0RdMF9lNz8+IZnXF
# DATA OvE9EH3lDJ3SrWL6PiH3SkptDzFtlh9l8LAtXlxh7+jj2QdO8uwS/ijUdEoTRWOpmd2gIQKk3S0Ncpd+89exWlr8coeqUY3S1knW
# DATA bFrKJcJWNslpzC0h6oqOtdBs1Gphl1ot2IetFvcI1jjpnQymCKxYgI/tfmVv8/5+ffdhKdLf33m0Yyaap+f0p0AVlCJOxXKzJW5i
# DATA 51rX4vu/kOy9cGXnTxIX9s4TQat1aEW7coKGZfi4Oxp3j3tPM/w/baheK02vAjXMlRgz0D1xFU4wI7qL9pwu1YgeXf5zdPnnFz+7
# DATA /OTy95dfiP/+MXrxwYsPxYPn4uunL/7H5ScRPH/xoSh2+eXlx5efXX7+4tcv/lEUhd9/E11+Br88x5c/v/y0El3+v6LMc1Hdpy8+
# DATA hLefX34M9b/4wCoXwf9Dw59efnT5XJT84sUvofH/Lor88fLzaG1nsyyefinqgpaevwn9+vmLf4KKxPOPxOdfi2/PRQ+cDj/HDov6
# DATA L/9w+Sd8GSuouLds0uGura/X9/Zab69tPuAJ+TdR15eiU5+Iv59BbbnGzY3+GV/+oyhPjUZmdS9+hTPyzv7+zl5Zz0spEsW/xFH8
# DATA XFT5BX/+lXhOr30gGvx1ePaew+xF5kQ50/Hil3IAfxZfPxClYIn+RUwcFYPOfqa6b83Zi196c4Yu6623xVy1HkJszz0wGG1+f22/
# DATA jlP3/6UsHg5Q9Pv38FUu+xcwA+IhUN5zGC9ZWXBw0Al8ZAxy6e7Skuj6/yOrlTOO35+LjosRex2WBkndceyoQ6JfXv72xS/F2hIN
# DATA zkOWEXYPJw0n80/cq9/ieD8RH5fvRt/r3UvtmI4PCPQrbev8Vnz4A/Tz56LcpyX8FZv/HAjzU/n9OU8jEmA1Av12Ul1kn8Pu0/bZ
# DATA qI/egF7nkEK5axaz+L+oBdErQaq/A+Kxe4aNfSJm8+fY8AeiMNYl1o1f/ZyX6/MXvwJKdytAGv0zjuRXl38Q1fwRZ6I9nQzNXl6k
# DATA M2XJBtGFSnNoIT9c/quoGZbpueASn3qMI7BTeDH/gBQIO/EXGdtafPyf0eXvxZr8DGn7c1yJz0SpLwT5fHr5O/yF2v41sDNR12e4
# DATA vJLKBFf7pahSdAF+Fb8JovywAofG33zz7y/v36QvZKDzr7aNJfHv7uoq/hX/nL8rK6vLd+Uzfv768srdv4mWvo4JmILqTTT5f+j6
# DATA 37hxY707nlAodjdiJyWQwjmvrDZ+k26x+yTalZY46ehFYRIYtN07w/us1AbL71QR6fLkM7g/yc/DZAHjiMCa0+8dRvwYLheyyFhV
# DATA pkVK9eRcfRQsdAT3iwWqkKVjWSHdpUuWYatFD5NShDcaVnKLq8AgSfqFm3AxKCHIKYflHrd7fbi3MZOuxUIS+QR4pOB1P0N+KHnh
# DATA Tl1cBIDzCp776Yv/ztwWWDXzSpbHQFjAg+NLKChORhLZLBnuU2S2ookPoSpR6jM82p/HLjK9IXCLwRcaMY8E/BBhLJDIEVKj1WBI
# DATA 4rLWHk1gNMPpBB6SxVGhWt8x3F4QR5zsAkfDTlYWOWeGAkjaFcK4ks6MmgJbo3ZvXDgdJhOG89A/lSh5kLl0SS1W/oDkfSXfZHuL
# DATA eBt803qPKUIIL6tGlUVW14iKDcR8vM9Zr9ox9uDEdoR4ieJkHlHUJH6PDwYH44OleKaKli4sKPgAkfARLeVLIVJEKMyB8AjiNIuP
# DATA QvbA+8KnL/4BiAEEzI/wFUElfp7pkYEkAaPyIQCWl1ZWo5v4Z2aH/92nPRYNmIJV50EEkZ0XYytLsRMluU9N0VLIHL8A4TJ62Lun
# DATA Uv3tdtsd9ISKkqHLjmDpuz+ZgnsMOIeDC+00YcxaiWIMtg+goYoigBYRulhj/ARenOIpqSYOz0HhX1QLbT2lYBbmA/HTO0vfRmPc
# DATA YAh+DvAJfTO6AzSpvHF3FR1skFGoZuWotkUte3sPZLRJEnUwYxVimvYSxCQAX6EJ4+a/KbYJqInEQg5+2h0PZVYDCi7h8rRjVcKq
# DATA w7gz7CaEb2Bum1g6Qs4cCewd8U1vPnssOYONTVQej1MGyQgkxo+BLQIVObL572AvAG3Rje55tuvmddSv+ADMA+7ywFlRsLiQnjO0
# DATA hVi/yaBd295znWv18us0x1rZd2C4B4GET/dMuOp+BKeUMaOCG4gnz/EK9Ny7m+TglF9LLzihFMkSSZ9IAMQHMAha8gN/pyPyp9LA
# DATA 9WoE6yRhGJLocDg5jXb31nDD1tc39tbeFAcUp8g5AxdB/PVs2Jn2e4iZY7Cr0fSw3zsCRGOPCMRPgo1Z9BDiN8zMAjWN5OviJ0lP
# DATA ozakOiHzb5JUZZ2SX2qHY6Nzr9ScRjJ35b95ugh9bsBxIJbhSyH7fIjCzodSN4YKu5DQ8+Ln0g8TzLXBidK7BS3rHfIScOaq0umC
# DATA IFPwUhmJuipYDBa5NRm2ElFw0EkK2KBMDlaj5GDLTUg9KQmjMhg+KUjaqEwnR8UKfBO9OBsVZvAulPc+i1Dv9keaBb7ihwQ/uKv/
# DATA E9zWvyD15vMX/4gqiQ9e/MbOghQ4A1UQyeh8tsBlWL7SZC99rF5NjOPl7IIpS2KIOEEdizHUkSg8JKNwbgSny/9FU4ci0++wU4kj
# DATA eyFHUbKXIWQpVY+Y4A8EDX+OWpE/xl7XAz7BIS9g4wXPDxjmDOi6EEOOrKNTceJURt0zsh/1HkPCTvjKAkq/o/NRme4fWIthPaE8
# DATA lLLVRfjZgj2ZK0/x5f+Pyq5P8HD9xBL0QAC05VlTJHTnVLz+J7zcqFlFOdGQZ8UAJUL6yJLPqNd+1HDAbGLjA4IAKSbop2LP4yQR
# DATA Z3DG3J4Mz3pH3JY7caoeyxbC5o/8zYqhuWGnWatkIBZiXUlK1NxIBrJxFiub9NJDSb1hj5xxulFodmH0SZLlZTIkmfiUUAUhKRJf
# DATA 0MU+AX3nCPZ4DaPvyHUeYYiPe09rcWXST8pxYDURLnmYVI47wPkLZiPxk8MYDUuCpXfbZ27WLHjGhktvYEaJ4/40OXXCAKG95Hxw
# DATA VJBlxBgGw4IRzT1MlE8+LToGudO+hEjFvjEE5G4oMaauFfNoBZuXFM66k9Nhp8Q4CA4Cn5minApY0WUyE7lxI4Qn/qXw7u03VgM/
# DATA Az+L/ku0NFx6/fUsHruxtWf2uSp4gTjKf6+MHcbVD7jp5tamYhwR2gikrQTZwl1xp3Iwx0xVUoWQVtjVUEOKSQw181ViHXDSD04K
# DATA caMzSJoHg/gWDtPwzpDr1e1jRmpIgqHcVsU7ykevOz7rTSj0vvAMfmkd9YfTznG/DSb9UY+s3jECBtC6kReCKsQJf+jdk6MhvcZv
# DATA qaVLeVWmgKB+UsIJtxPdM05yFOgciIFGIgpzNEa1Sh4yWgLJT5U2km0/RncUMaPA4vjLmL+o/B1USQUTTszKL3H5z0AcynBLVCSO
# DATA ixf/QAL852joxfPnt2wA+YIvdIIGy0p99pwsmVAkdpDhTLg/OVaG58ktUvwLkvQnl38QjYHF6gNtgPs5HnjGZrDaZ3Z3lRAii+1S
# DATA bRCiW/nxsDcoHMfP3rsA+/lj8NInV5SSNf0yu0cFYRUx9y7zGnA2N6Q2pKBSJNlODkEwpISzqRisYLbzI7ZiBIAaiUHHsQENWbl1
# DATA UG7e+q5+UjHBI5vPVkqQOBRrmy2+pKlsadNonn4qOAP6N8ccIEG9jW/h31sxxkIg1cuBmGlicbX7iUYHtc9cXblXXH5cfNweL/Z7
# DATA hzoV8KJ4vGjJhWmFDFlR5glSXJSaviVX6hYGgMS3xGu3Yj8OxA4jM/IOudoOY2yi5oTU0fm1J46PWHSrhizlFnAxom6stpi3u+WZ
# DATA iZMMJybzrmEGyUi3eNojcJsby1Q/YiNg7TpFX4CEdR6V9tFZt9wg4m02FOIpQAVxhbN5jUO0guugy8Of4J74ITK7P1nMjvtEYgF1
# DATA 1o8v1xptLJGp0Z5jMykeiNbnj/GK+mm0tv6wrtS9CRq9xWE26h6JC6JYRNKZPO0e7WFSm59Mh+DfGIHOpIO+jkcT0s0kp91+X/5O
# DATA +hMhCLZHdIrhQHSM5MEB0NCB+BcbkZM36OEN89lr8Oy117iHBn1QciruMP+Ni4uSFm7FMojQTpAaNx4NehMha2wYkRC7XduQtv9g
# DATA z7wjHwzWjoUsU+OIr/IQRMQue9hFHC7NrR0MftCG0yJYFnmT1RkOyRH92YdAAiEkJadDUe7Rw3byXm1JSHcHAzX7tRuC0dGc3opv
# DATA HICSiA+qu6urV5gg3Dy5pkdOjDEpYl+JSWv3YUyNfahJvLU9WG8LObzTHtdulsX/RUu3S8t3qktLVeBT1tB3BWGJc/On3c5Gt98+
# DATA 3+se1W7fhVI7oJRP4DJQm4gzFuvfJMtmk2a327l3XsPOJ2pinbkIhMZcKSomV0CMxJKgSJYRqvRMOUMBHWD8BeCbkHpvcqpiNcdS
# DATA kjV8VRtGKIeplRZfWW9o+bLSqY6BLJTpzQoTSRgqUEWNwUcctJnrYuRHgdxS1jj/RynTcvBkTWZW9ktanH86xklx3wKl1SgcWuK4
# DATA o6oJN9yYXW1XuyKty+2Kpe9qV1Dj1bYjuaFPpg+s5648OrecpqWqbnYzpqv6fG0aJGQ0bdxA2xUpDIqa+RbarpgidLhiJzyVBE1z
# DATA JCxqmvVfeRhE3lUrMS/Mmzq0xUc6CUOOwgwmaUBbk4tzhWAV/btiCsnwvrMl0Vej73W7I7RUSvyiSB7FeOOGnN6Do/4U0M4j8Mw4
# DATA HE7iJOoDGgFfSJKKnyW9EU/6MoiUt2XVmExrN1OwJw/KNIZXtFBQ5C1vlYV9aZax02XSQcDTZIFQhpVNJOgaSZgn/SSQz53lF/BT
# DATA IsA2YyQou1i/Qp9DGE9BmYXMC1+++Ae6Pr74n+SYgRdMNM7DBVOczE4KIHJDF002rM40i2+aP0FPmjncyGd4d4fdq+Ho9jytLcXI
# DATA lbyvwfr+YwIswQSurCIjkUy8/LgH1xWDH+iUgxKBpBv1hycVx2U/vvxXw7FFzGhVXKAMv0aE5NO5R7vUdz1y1u3GpksMOyyii83m
# DATA 1mZJO1SI/2dzO0TswkBqRiq1dKfL5f8TXRSnx09aJ9P2uPMVegFm+/8tr9y5u2L7/y0v3V5e+sb/72vy/9vvgm27Pe71AfAhAUML
# DATA 5A1lHKJHb/9ASLGYTZePoxLp33sDSjoLlogxJZg+z3IBPD4aTPpz+Pslp9NJT71A8TLzeQDyd8AukgoudNihCK8ZfnPk9hf2jhOH
# DATA v+Mot3on2+uiO3hce3bz5jCRSQLE+fpgvbX2AF3m1w2F70w/u13yaDTOMfAR+5ismi8+gNu2joD4VNrcMBxD/Pc38FC8Ipb1zSjA
# DATA T4+F0PUEcKouPwIfGYwn+PmLX8czffjEnLWM41DmA5EQhKc9NFMak7yDthsLXctG+mXrNbxZedIWDFpO9p3VpTyAmvTmBJTVA+hR
# DATA MT2hQKCR5SUPZt/o/D6Vqj8d2Wh1urL3ev2+CySpW8kyp9mGNLplagWTtOOkaqd9+sjWT4MpFq2vH6IOHcjhcxUgJMhEW7hfwpIn
# DATA jpmgJQ+MamT+NuvHEeez9v11GfvG3cPhcNKS7LQgpq3EKrKjibgeiU0mJJphX0gyNVa5eKrfMsy1rAEkoOmgN6mlKmi8FxEfVquy
# DATA NOVRu9dCe59Zfhg5KZDbz+VecdYev4eadXqJUF8ILCNmzeM+ouWJ6S6jg9ePh4dig4tBAzbfaPhEvNQfJglMX7/3XlcqKsVdbDJu
# DATA D5IeHHt4sXQ1j2IWX17tyJwAlq6UpiLDhcJN6Jzeohti1qQOEfqjVIWmQiyCPBWdHmVlnZzW0Y+iJtN70AwWKa3VwSBVb2jXaGoO
# DATA AVSOZ0VUciPinLniLGwf9ruGlnFnmExqi9NkvHjYGyyOz6LyceR1w2omTUWHiFDlKVyADDWdoa1Ej3hjQ8WUQl2QPVz1pUrMK0Vd
# DATA jmkvVTDPubVO1EtIG4FCk2xV+vPwUUZBvlUmzhmsAIXybkcekKWIgpZF1zgMoSumT9zD+duT097RaY1kpgp+KUmpzEwcJl4nZEHM
# DATA PkXSEB+lWJv4UX4CEEb7TCec4OMnohC2UIjFF9vMIB54JzhXaB/17NBco7lGPieRcpq+Px7+UEFXvgSOA0pEMk0grzhNuWWhyGiX
# DATA +5lRY6C+EG/795BIxY5PX3I08sfsIyV42ptSejbC8f5MscCXX/AcSluIml5+UBZzZBURROkWEo/slZCVsYZElZoxLI5wdLi2dJT+
# DATA CIdFoqV6CI6bbmAxzYVy/PAH0ukl7fFZC/gveFAwqSLR2WdgMXQIMmS12IwRatoCR18Qu5RZ/5rgMbJ+mUoOZAvQuYEKQwrBlWgt
# DATA AjlOcDCJkjoG1FX04wVVRT/qsQO+wTI6LuTt0bDfZ4ClchlPY+wb8fZyWbAforka4kJqRid+wxMG0oqMBPWc19aOjqbj9hHaLpZB
# DATA W0YbR2cjl5yqWQymzpA7zXgBFsJ4Y9b+8WQbQ6OJnRX3vjMxX09OuwMGm+fgsXavb2guw52xe2+aVDO4RM5dnEbyetuiWzh7If9M
# DATA bN5PIfz1I5u2Lz95MyL/JPRp/qO0wKaKMMgP+Af58EuoAsyk4BSNHpAWGK3aGYWiPV/mkcTYYbgHAKFO2XS+coy2nEhkwXeZlmK4
# DATA Q4gLdk31aLcOMNcb9d1c4F9cDQ0pqfDXxnK1qbCo5LPqchPUroCyHzdJj2j+brJMWSuzTAoW42qWmo7ZfJboq53enl/+Fh3cgYp8
# DATA y/hnSstf9Nz44kWx7I6ADj4Elf7w6D3vXgaO8AhhMuAbpPi23Vrfra/tR+/Tl92NH+zKz1vbb28/eLD9A0tSIfR+ITaOpyOAwpH4
# DATA JMdjuL04jq2Ile+An2xu7ZvYJ9lYKD4eikwDoN9obd7fcpW23+ueHw6FeLQpe1ooZkOyzNWrMEKLMSts+J59LYVlMuYMFGDitike
# DATA FuA/JX4CwCqt+g8zNNOeLKgByV7ewuBNZgZYTKyEGBRwxP8wnPXNdP73JaIhvPgHjLghXhnWRsW22cPcTobhYz57RgbYTdjkYLaq
# DATA jA6m7QKDef8J1Wq/TNWhBQYoJYr4L83GQIlqyu0TcEX8ikwAmfr/5aU7d1dvu/r/15e+if//Wv69+oq6eEMG8tH55HQ4uL1w48aN
# DATA B5y6HTIBEZVIJ7UK7BNO9U5p3DHDAcLBQV6D8XB6cooSoZKacxsGTtsJGATU17P2EVkKAPgF9Rhw5NCPoPcFZJZdiAlOJu8I1ti/
# DATA DngBIUKqz+BqNaFm040PwDMsawM2Nh33RVuVMfVOtsmdLcHPcHAsqA4Q7zFa0Q4PiE0c/IUxzxcoOzka1Nle30JXfyHJGTkSFtYf
# DATA bMKNCde8DwtMKhcpYcQL69tb+0IQq+8C1tb+7vYDLG6LIaBMHQ/78cJefff7m+t1+w7GIHVIMUqNuPBoa3O/tbu9va9lm5Cz2MLO
# DATA o11I4QGJSFPqLD9eFi3vr92v72GIFGoxOLtLZ/hkgIocjJSiJJMMQ0tZL2JO7XnOL4AzR28glpJBa3vH8pcjQc4D8UJx4eHaD1sP
# DATA tu+37r27j00aYfNKbUsppMbDEzHXCWfHGcuVFgQFGIqIZl+Kuo91eIzYFTsQPpmcRodgYhP7SMzDiMokJc7uIeVSKUYneE1uP4mY
# DATA DGUkOOwxur8RxdVAqdnqQcZHfMDKKLpy2wk2rDyq6OEC20chZvOKL7LaxEgnyNoZduEQ7cks5rITUv+gC6UpbIz6TroyEJoXWtSC
# DATA c6KT+nAOLVp1wpGHK2a342tuHiHd+Nl97u/W9/ZssdsZMOVIkeuKKgU5Lifn5mAIajGMAIX/FAL3b1mNNcPaasCSDyCfbw0nbwM5
# DATA ONFkRgXPYpwl9M+hzBr4F9Wp3c4aYHyLHsGNGikJkNQRJJ2hXBIDSl7sk8e9IeriZAMNrr2p0AvgJcEsxJbqYhoa4EGCUBOpDQHg
# DATA QPJqEgQL5kPtCwUb74mQLxOFVEBrWgED8tMCtgQRtNZT2amiP/qGMYpmQxYE16ez9tPCUgmXouyORc9Ms+hVWSHOQn2p8Yzar9VE
# DATA rfQibmNcQ3BKgxCFg6dLS+WDp8vHB09fPxYfvn3c5JRpWLYo7qArS80FexC8MNDvQuDprajxLG7rdcSaAEafmAgVFN/x70Wz2Civ
# DATA rFbdNjgL4RplmRcVLYQy92FOQ34n5NNKtbjcjfy7qg7D8XmB7RiP5TxNbTjVa3C/zN6gDs8zNqp9w1B3CtPDSnpTFdP7GN7pSLbi
# DATA uUPFzn5S2otRv8vRVnrCRqcIk87en1wk5gmGU54SdKuO2KzX56qelRuyDYBveCaL50NWDE00l7iZY1FHILcfHNJcpbUpXf89wGol
# DATA pi44t34bb+vyMc1bA+et2gymadRTgO4oBd7uyfSsoCptYIXNzLoFcyjM5BFFP9UoOmeoTtSipWrQ5cNdK84E1keTIlhelM9cp5eM
# DATA +u3zqI0RdW3IzRDdWIoYbOBGxfU/yCZZwyvQS2UrRFWDlPXh4RGoPEg2Ya4gbxOS9a1oWf6wLqYe+E6/OyjQvIYyeCDp7k0wo4ZV
# DATA lhPXMfnjBRubcNM6dcdHxN+Wl5YC7xABUOduYplFsxW3S4lxLBpbRj+m9BuSWVbDLNSptNtvjxJIcYKrJV6yqLJgtHMsyCE5pYZI
# DATA HnoCRBjsCR5fRW8EEBF+Bh3ZldRltCsfmce9f6RcCHZ+1BekYMlDhpOlVBYLYiHGLxE++sMTZvrs6cBnLuRMhVRFgYyckqtgygs/
# DATA J2Te6MrNATreKwQvUZ2uJUcytvnSr7EMaKabUeH3x52wevUHu9tbD96VOlVL2Vr/4fqDTGWrh1CgRDHgk36WzKrLWFV5CMqFzsMt
# DATA wYo+c5dKL16F4Ipk2KV6bCUYJb9f/QsFjwcAB2QZK4FuGiqCmJGjPqQwPu64flAGl9Kq1eMOx/X7dNlC6i7QBYjvVhDnMdFBoHw5
# DATA ImmnEDdARqC8epPxMZ7g8Wvvll87K7/W2X/tneprD6uv7f19TK59lZMzOuNRjGiiVwLdQyBlFnyjpshLIlYRtfF0clx+A6JRYeRJ
# DATA LWY3DymDcJ+k55E/LEZjYkrrGvvTJppcVLm2s1Pf2nBJMdXBSk03aFSpp1XXAT5l/mOGoCbbkMQVV8ppyKOlPDvox2LemsUNHMIk
# DATA AXEPrkzZFGYwMco7J9GtPFYmt0XqFOPkpHJCZoBf70zxBoGfLD7L/Cp7akxxlmZIKk2M0aG7m7b4XBNnt+7hoFF5tLX2fTENa/ce
# DATA 1ONUFiz74i/NLNPX7oa5CyTd6+9biGmfz9FwLGFFMOjJXuUzwQMYAgn9BgEzg8oF/AYdJ5TKXmtzb7d+vyArkVgbqVEsOWZR3wCm
# DATA g6M2XTTM+hnqw1Js2UY56n3S7b4nBRrv/bL9vjNEUE/VZD1w2yjYpQM0mmrAyR4xBQPjiwrDQY7brAn6I/4LxuQJOr0VDpFnN1bo
# DATA wqJKNKpQbCyktg4XAQGYCoHrN9fD4GHprD6jN91Bh28yMMmQbbYwjsvwDxg1IBpEzZsMSh99r/4u/hST57me58PuSW8wSKnoXv3+
# DATA 5lbuqgC9gPoERz4CeujaQfmGP5KnhZALvqN/lc8ceuWJihu79Y219f36RmT0oYlnsCjR4HoB26nI6gtx/RE8KtGYVtae518lIJR/
# DATA j7UMWnR7bVAeE3n9nlcBoK5PZu7lWvRMtkiZO0uKM3JeVvk1kGqPxRzKQmjwVPlIXvpBqwxNYe5E+WPlpD88LMQ3pVKjUb27Cvoi
# DATA LKRKBVtOhITivX17RUOHUZMgfnLjGdoEBHGxVQn4jsfqDDMrvkNXHkOMx2M9wO+M+QY3EjJrYBUN4/VmsXjtF2WYC30GGdJ4r5s1
# DATA JcEDKZQw+UrH08scUWmnTup5lXEMMT7HpDeYdhcCgS5GCut0/p+TfZq3I0JLRdqsAHOGe5Hgdj86SG4W3qp2n4Jx7CC5VXyrwJAw
# DATA raaBHtO8WRQFa1C4crP4LTtrNRhrKg+L1bDOR3NW4j7vA508EaT+PvKV91nKe18HRr4PGEtvvdc9fx+OTFCSQczy+0m7P3m/kyB0
# DATA AAymsdzEljdTZlluMSq80jQ83jBF98GNgzguBl8VHQeFCNZQjP62Fq1WUwOUHJ5K77h7yhMkvQ1D1SCKyBC0GYVn1H9Ef8JP8BNz
# DATA 9wBfIDaAB5DT9QvEjKyJpyWJ9EI3emMv0nkDf5RPPbVVMg6hpoxB4WNcqvALb/XOioX2dHIqtvhPUZUoCKVRrTWJuA4FAXTH74uF
# DATA 7B0VgcYO9gCTZhwfLBt1m4eq20LMbYjKGjcEz3rr4NAiTvF8r76+W99/f2dtb+8H27sb72O6l/f52Gy9Jc7N90WBjfrW/ubag/fX
# DATA djbp2dqj/Xe2dzf/fg3SIhXdSrkxNZhi40cH44NB81YczzeA2UJF4yA52GvefEu0OkuUef9bxbiUKhxkdePgsHv+d8YgTQiotO+H
# DATA sU0DWfUXAJZHvN7kv6KOW5Vy82Z1cRGmLln8brV5q0qfmre+683hd7N7/3T58KDRWCq/1bzZiMqL4r/fLf83aS3y3pOQXken7XH7
# DATA CAKsEZhHfRP7CUuCgtR8CPERkxjkNsGk9Nu4mW6vROTjaP3wSi1aXnk9S2RVAt0GXxcjztmZUNR3O5kQknsl2j/tKoWtpbojTSV4
# DATA jhBWO7pVVACGj+VBW0stb37iKiw/UubeCemG4Q2AHJGdhUfy8wVfbvuA2DtpKUeUFvupFLQFfpeM4NHZdALex9EDfAUx6EvQz4Fg
# DATA RxPsMHhPkJOA+NqeEPB8NGmfGKb30TDp8VVZR3uSyLNbf7i1tg4pp3brO9t7m/vbu+9SXuDJ5Kw9WFSoN2XVXdd+loqNJuh80fkO
# DATA tKm6k88ovlt/UF/bq6toT2nWY6eVglY8xTIRkzjpKidCKpkegkvtIra4+Ew3fLEoPYMWaS3eUm4dLXTdqD1zvfQvDCd4wilLas/i
# DATA tSM4h0AtAg4cEJAC+KiPBx1u/hZKtCXI3C7qLa+zgbAKAnn5CJ7FgRjd+JGgwvLaCefF1ktg3iPiC3rTcPxk752CcvIwUmaAEDbu
# DATA JqPhIOl6N1B+TjLRyp277EkCV0y11nD8ieJgFdclrrSAOPM2mglUbBKVcQyr3LqAenkVihFbAceI1TCqR/sElVqakgtOq6IEH/3s
# DATA K+KQ+eODjuDp8j/AJ9snTrTm2G6zM24fg62ll2B9mFrTKzQSJ7pMTW2VvMrAOa8DjAW80K2wL37GDEmWJPGmmrISpkAUnhVrUsSR
# DATA i3+Lb4npMWueMYjv13f3hNSglG9jvHdPpoJ1F87aI0BU5fok6Dlk8tIoSYPzArwEdLq8+vrqG7fvrr5Olgx4Kk4irPIqfeG5oy7d
# DATA igpLpaLYB4XVqIy7g+rVYbOWO00102ITvnYFfbpREz5OARRmjR8HCON2BuzcO9YuRlxpiaqbaxr29iERIVMVy//G7rUQ+cNEk3/z
# DATA mm3xhGMdPK3sSTEXpYJSGvn5o0ebG/wqihf4MefO+q+P6nv76f1KxKOR6YbSkhHzZ+LUkd84ya2CAq7O8H5jB4iAE9iCgbstvtsm
# DATA MjHmLN1TfoX4o629tbfrrZ21/Xdiq0f57JqysGfV9L369JwpStKTZUCz0jPUHrtoWLp8OiCWQSSqqhKqqVxLptGQ+txYajpKPwoW
# DATA RbOcmR5cvVEkvr62s9OiqxSK1SGML/B0rkU0EobPMvVJSlFjjc0IoQA9hK1y/ZFutQZXiGNA+Hx2d/VCahpYw+APSSoCECaX8gAZ
# DATA ALLMRqg06F1vr2QS0cPNvb3NrftyAvhUBi0FYL6etY8qg+4Trk7B/5Yi9rotSffrSnLaFpIHSmOd3gmIfsWA71g63ZeE+E5K1yo1
# DATA f+GgeMuKgKYK5sYtenkMeIUMqS8xEQTZxVghgzck4CC4B2Kotl45cF5B1DF2ZBechDEBC/HjYX961gVH4IblIqi8Ixv4Oqmi8BMk
# DATA b6Iae8dB5UrB2AJYkpkz5XGCB1JGQtBEdP3yHLCBxeStXSlQfDdu2Vl5kFfjopBKVprFpqHpUdtQrN75CC5e8WFvYEI8EiAcM5ui
# DATA Bnys+k2ye3UL4gTE78CqLhZC3gumlwEcFQ3ZkWYoetOid26q9XD70dY+NPz2g831/UAyNK7eMdzh6km9l2w1ROn20SIRgY0G5JSg
# DATA 3t30klb5KdISqKe8CDuIffqqJJeCTzu6CIpV6XUQjoCdLKtozp037xMvHScMl5VEMWpi+euFD/gKgLvdTosPUjwYOtOzUVKQ9uhi
# DATA KqoFB2wXZmC+gpJAXPGBsCFXcVQg/oJ6A+nWKdEtXCxcB5DCB7xNeqCYMDFuVQAMB79E5XtoejeGRtEVoXGhIwhFxOJL5uzAT6jj
# DATA 8DoF4B3Q9HBQZs+EgwE/Q1haG443P9ZFiHR15MVixAEbJQ4+d5fWSx2psQV8qIwS4UcYIkj26wpDIy6XB8Mn4gP3Zu6axjRTqTXI
# DATA SwECpAgJFnTyk3MWGA3JxdAAAQAuYJ71gWOdq7ynghfiofampDuI6Wx3oglgx9Cx2m2LIxunW+mAUkVMlXgg/eDMSENgiZpSNn0p
# DATA AVNia1JbAUal4zK09GiCvWYKZvIZz7g4B7qm3JglrnHHbq9E36nZAlAtWl369l2FWX6qbQqsGyUc44MxQuygPgjc8+Nm8S9IbpIp
# DATA G3wZSflookaqqmKyW62e2LGtluhC/5hsy2bEsnhYSSc7VURfcfQb5j1HNYciF7blO8Ib9wizTvfcMyprP+5yvz3VhDUtWfXxu058
# DATA gg5ZJ31px+8zGrRrbq9dizvnk3e83XsytIuhZ0EIAC9tinBiw3+k7OZUSrBW2Zsw/IRFeFvb+63NLXERfwDeYLppqSaimhsxfw/A
# DATA dHgl9LSAQxcTjFRTghuAeR+eHS+mcOfAmT6UcUpeMHFiiXI8H4DMGLFr8HSS9oFILovU37ohW2JK4gxQYl+/MeJgoBRFXKwueyur
# DATA kH4Eiudz3QqrO9xJTd1thRiawvHh0rhhLuHJ56n4qhfA6Vj2KjAdW26IapMavoiartGXxd/qGsjTiZyt9DFxhFFt0fK7hoQ45FgA
# DATA VTiOTK6TB/wDsLh8awNVN4S4jiFd4RXiVRJ12nFAGOYo5mzaxQuYDHikC54RfxSV9btmIMESKB5fX1lKiVOBdzjuDVusyfhJ9sWo
# DATA CQrdr+/uPtrZtziT6jKOTNRCsONCgqqqfgBSuJlYwCQ8MRQzqQEPV9070B52AqqZ2AEYnx0gGe6aCpiyjIsjDk6hNb8wjis/vJqZ
# DATA 6NFpe+BzT9QZIwEgsgeZEEBh3D4iTJwgh5E/os7UYJxpwVxZct3OBjgI3Hu0967n/3keCqQi72F/mBVAvDwV4lvvp11zB9K4i6HF
# DATA CNWygX/SXDrTB2K4OpNPJ/kom5u+Rc6GtBzEmRUtqUNu3pNNh6qq4GJ5v5AoS8aVQ8jsJ+N2p5vjbE/n8MhwgpxKDA2VEOb800CF
# DATA RDF80ur0EsQts6CWvIFACKHsJ7ILaJBI66w9ENV1yOaFxDpzHDtr9+uth5v3d9HFBIezuWvxhNQ9AF9TdgD99JXSP3uT5z45Z28e
# DATA Qx0YiuFOic/xz95axtkbfFmzTDy41dd0r665RQ6HQcj2Zw/sCgeWXYFzan0n49Saa/3znxjKkc2Vv+iggIA6CrPX61A1WY+xuFUt
# DATA bGt9nZ4VMxbRmBNX72bvyUDEtpNfI5ViU1QphMWYiVTIOrUywrwBGKABYGhCc5xYUnZYCyneUyCGWrVFFaofGH3pYfspKMGABqCA
# DATA q57Dl+6B8geVcqntMUgdnCpa7CuxdAqZsrpjbh8e9DqxZLTiEYgO6jyxtEuWo0eI2ApXxKqyCG+GYCaui7v7LRVBxPJSzQ91Wgi7
# DATA e6qTJaeoHig4jst88yk3n92+e3HABUNRXXOQcMoWtwbsBJrIYCgAqLWFBVhkS1a4ooBw7TfCuVjzlQ8x51AuVmdcMP1jLM/dkYz+
# DATA HogB6EeY6aWJoNZjcA901FIypq2Qk0qLboWto3GXo59QIpnNLCk6D5FQdMCfsV8gtw27IebbED512/0ClhJmAQ11DWoyqpP4XgwI
# DATA JKkRhrhp5N6tmdOnTy4F920soSFqFMPXvmsWXdXsa/lVzoHuSzMkh1yLxPtSku+13yNeSnwLHR5KDHsZnkyOUYEIV5U2ngBbG+sP
# DATA NvXY/PSrdOJKVSXi2oBPaNzMWE30h+CKaS3T6sU9aSoX1Odm+CR0ZKOblPQlLBOcg0MBTFCnN6gZb27Uv7/16MED/AXkArn/KN+U
# DATA +hoSIV5fXloKy+AZ23p9++HOg/o+nvz21s5HDxpaRsoTOlP6nHFUV5NwescmEwyTEwfIE0zA7CmS4fLisxRBriRY4X7f3qnzfg8K
# DATA HMyZDFCPZgAPKMces6wtU0+fmalWD2P/BC5aKSAjqBu8u+QmrsF8AC3SbvI4SV1v7x8feN3TubM4ZVdiT00bkxrWZhh7ewmjo9uX
# DATA FehCU++kO0UjYxKC8wSVbtCiT3CAz9MRYlBEtwIN0NPvtkUPAc7scDx8kkByYtZaAPQMUMCk2z+vhLllmjok9cKf/mMuK0u64GaR
# DATA R8ASI6bLWPpqphuJtYsYtp69U3JokUGbL7dNzSDUYnabOGS0Itqnk5/HaToec+QhvKPNgnOGiBbTqg3qkm/e5JyXcfuxGDy6OVTV
# DATA S+xazs41qkva7YYL+hdZhWsmCrkgbIaMRZNyYZr9juS9B5JNuaFyZGB+4FEb2ZkxkWOrVegNBt1QUC4+xzhRhjsgV2npaO3acBkH
# DATA FAHLSz4IuQWY44LkwITeCsgtQdHdRdjW/XRwtkVrBcSUgrkh4cL4feteMVMrFhTYZR4yaFiIWpvbKVome/4yTzdrmi2qC3TKv93w
# DATA Wj5FnwGsqxTdbIUDXHVTc/eY23+A90vrQFNaeunr4N+96ZcWuvKXjJu4jqVAR5NS6tX86lrnFLXLLPYaNmTP0uVaGoqX0mde0dKe
# DATA 1cHUzs1CF7zSAJRjE606uPPI1XYZdr6mwH1iq/6D+q7T0KvR9qCrMHVR0PjxUAy03Qd+nEyPj3tHPXTsgrg+GaMIIVqgdYBZaYsL
# DATA 3GkvQVAbLxTdBOoyOR6jKyg8SgmzUM3Pw5jYLZiuBrhAGSiXxWoZn3DtzdQQ8JdH9spG+Mp5Z0ipN0Pprjxf6cIUUqRL11etbXf9
# DATA WZn1hMd0JUV8qiTy9ajf01Tdnko+7ABTSlXDz9TZfz2qeVMr/5eigs8l416nQn6G8xIEnFuF5lLDZxLwdSnfDb37VTTurt467UR/
# DATA ab+zXNjkGTrr3uB4GNLMc1hpFly4jkQiBKDcdSSnc+q54XfThBDSrs8gueK1KM6xF6w9n03C16w4b4Vt9IZak6jspJpTHYeaJq1i
# DATA 5ynrdoj5slode2OfSugGBqRfM2Y6fH5TlJqbNdoAEdje3ud4HIuL6hIsiP3d9j3rnDRxCDCIubW59fZ2622xwbk+oOxiajxJoIL6
# DATA 1v7uu2YNSNiOA5ezTHSmwyLpHA4Lc93/7f1p52AwiE+P3MwVcflvOnEP5fb56MUvMS/XB/DV8mBIuRfJlIC1DJiJXIpnUm4LAQD6
# DATA V5Zh6Y6uXFXexIjCGkQV5gn5mamxRlpmdTV+Dp21305TVWuQAW1KRPpJKY2e6R0NE9AgXqA2SBgJSblD0+vhysE8R4rW4xvfl4lp
# DATA 9DI9Ux8vqpzY5pms8EKFeIhX+LfwBr44GNxQIQDp/QhllTYOJm9A0Xf0VSjYbnEuVx+5MeGCtFtf23g3nqcrc13LrnA9sxzsmQrU
# DATA 4mhW+UpNr94VHZ1MkIZA68imvCgbEArUL7NuRldu/tXoHmmVoT1KsYu4+Gftc7huYcaldjToAm78iLLE6DxLlYWZ2llFzzyhtTBd
# DATA SRWNLCXJQAm7WF06G/yKuPM/a2Zs5ViDrHJVyNUJeeY+ufz8xa8iOkllrykdTD6+q28wh20hWZWMo8uwYkqAxzA3No2DXxdbTqVn
# DATA d7vCFgov+1wEzdgcrYebew/X9tffiV9mlTmxEizyv17+1s+W+gfMlArp9H5BKQTjGYs687qWx+Q5S9RzzK7ZQl646lSdD7UbyHbi
# DATA O/1kpyIqzqzezZ7j5H8w0ui4Dpuz0+lk+xeELQN2ohEIiTNzFAV7fZEiLl/BsJOpjfpKjeCvIkoaXz0IQwaCCCPUsHeiw3OKMR0N
# DATA e4NJJdoRkwCBxNEOKloWB90JXLIDtbKyAaJThyW834g2oqPhCPKaKUVnp9c+GQyTSe8IVJiTIZ0vRzIt+pVM9in2+JYJYZ9fDWps
# DATA h5mmryvzIo/8ybeZWyYcDn0o5QqvT+FpX6QyNpm0bOE66dmjZVRc06JgAP7eu3v79YetnbX170HGFOnZJC6CO4/246yRBvOmGntg
# DATA HU+eHXsbDDpEAI6R/vU7WS3h/M/K2GocUzJhK996gwqrK6n3eOLcgDcnEfrV/ENySVBwnZKK97NeIibhxAb/8VRKqaVVDphB7+ke
# DATA 4i8WzByXlf1TSol48rD3dHNQshJgVvAl5FX0qkwPgMAArQm+mpjKGdAGgrWHd5zr4iJOgwFFg5eidqfD+z2ZjkSvMBJEvVgMvAPo
# DATA LXw7LdzxbJKBuhV8lOh7AWPuuS80JZw/tBBOK1o08w4QOzwTdYpqWNXpmVetTUiIBKP+uYwlE1ughBhizluHw865jauBhdSNM2CP
# DATA 6A46LYkrWIBSaYUITLEQrxOEZhkAMWRGTAmoGFBSBiqwIBZLCLGIaAtx3qYfdAcnEylxgzELxu36m+Lr+u0kNPonaJgmEQPrsKb8
# DATA FBcvjf7MwPhsojLhALR4RrgNeZDnQ6ZohBUA0bQ97rYYLQB7w6NlfAQTlJggEsR/7iEgMd58sIViumUXzz2kvNWl2yBgSfNW/Pb2
# DATA 7r3NjY36VnyRQ8UrbxcyGyn4aN6v75O3Lf5CambIF0tyRJxtD9cdWwFMM5o39oULh8jmaJ/SESQg+BTiRVByU2j/YqqfbVZvlBYb
# DATA qiYrrFNn83p7etJN7ahEZ0zpD73ZlPBOi9m44ISfCLfDla8ugix9TrF5RD+nT0tXn0YiOI7mnb83FEr+kq1b7sgUBXsl2g9EHufs
# DATA 2c723st2rY8cWVGYwYRakMDR59yNZiaJcX2ELa3CPC3etj9uD5Lj7rhch8ONYgVZ/cZvC8qo9BLBHHsTrZpbir4Dt5aCLoMqSxsk
# DATA 99qImXE+DQREWj08dxD20+lLMdMdwxBhoWaJCIfzM2G80FfABQLxTjAunnHJdruPe6heuPi6t2yIMLGnL0mcuPkW20cUT/nXSZUr
# DATA d+7+FRElrFgAw0GHhn0VtKk5Ncf/Q4casi9NEqOtWCH5SPermZ/sV650NqQSOYmF35D3fwbyttW4XxNhmzTt2Waug47TZWrrcrBq
# DATA XQ7AdPf29qOtDfdy8JWqRa0OfZs8eJQCCLaT6VtK+p5VcU5lqZH0mK6gS3LX0ZiLzrAl5EGAh7PumObvwBPCBUitIh1zaJl8r3ko
# DATA pRABjVcUVB+SsPE8jAXovByydrq/49fC7LBlxhTc217/Xt2kcrM+y2MUPW5M5dNEKqDIRack1TCEuY6FqsFqJdD1XdMxgRVV+Kd1
# DATA PMRkQZhgtQf+8JxcE+io1QIpptWKZdbjcYKOHGL/4efK2vhkCjCGO/iLyrQFFtKWkIGOWq2i8SbkJ2u1+ZWCdnFE580d1IAz0DB+
# DATA E/ez4WiyqFw2peUmWJl50h6dDgHZuEYgxygeaqdJB9kAYdJl0KmYirJEwsSyMrSkmTkMGQeZWYiU58U3037vtw+7/Yzf0cyW3QR4
# DATA g6ZXgGrTjN8ZvTejBONScic4mJXL4h8oLfVPEKqKh2l32mMb65KLLrmHbr71p3AX351SvhtyK6G9rWCrIVcI0IpOqiAaqtihsDoO
# DATA aCHNvIFvkXkDP4oJ40+4OvwZV4I/46xLdPRwu0RBJs4kAO+7TXHwE37mmeZvPKvZjXjUaUG62RCubtO5GuAdoatFbE1dV7GCDqty
# DATA 2rIrM/dYRo0afwIf4tdeR69NCJWe9NJuVcWFv/nm3zf/vvn3zb+v4t//Bj+LmjIAeA8A
# END_REMNACUST_HELPERS_V1
REMNACUST_INSTALLER_PAYLOAD_V1
if [[ $EUID == 0 ]]; then
    bash "$directory/installer.sh" "$@"
else
    sudo bash "$directory/installer.sh" "$@"
fi
