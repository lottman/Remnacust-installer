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
HELPER_BUNDLE_SHA256='08b679834c6e71a648b37a95a9d75e3f3e655e2b69bb08c081cf1e1a4a03cf12'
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
NODE_SITE_MODE='' NODE_SITE_PORT='' NODE_INBOUND_PORT='' NODE_SITE_LOOPBACK=false NODE_HTTP_REDIRECT=false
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
        if $NODE_SITE_LOOPBACK; then options+=(--site-loopback); fi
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
    local choice stored_mode='' stored_loopback='' stored_redirect='' requested_site_port=$NODE_SITE_PORT default_mode=selfsteal default_choice=2
    NODE_SITE_LOOPBACK=false NODE_HTTP_REDIRECT=false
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
    [[ $default_mode != standalone ]] || default_choice=1
    if [[ -z $NODE_SITE_MODE && -t 0 && ( $ACTION == install-node || $ACTION == migrate-remnawave-node ) ]] && ! $YES; then
        printf '\n  Сайт ноды\n  1  Публичный HTTPS-сайт (все интерфейсы)\n  2  Selfsteal через Xray (локальный HTTPS 127.0.0.1:9443)\n'
        choice=$(ask 'Режим сайта' "$default_choice") || return $?
        case "$choice" in 1) NODE_SITE_MODE=standalone;; 2) NODE_SITE_MODE=selfsteal;; *) die 'Выберите 1 или 2';; esac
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
        if ((10#${PORT:-2222} != 9443 && NODE_SITE_PORT != 9443 && NODE_INBOUND_PORT != 9443)) &&
           { [[ $stored_loopback == 9443 ]] || port_free 9443 >/dev/null 2>&1; }; then
            NODE_SITE_LOOPBACK=true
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
        domain=$NODE_DOMAIN; suggested=http
        node_site_wizard || return $?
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
# DATA vI0df6PbD8LOYDBodVr9rUEn3Oq2g9F2s9tuj6I4DDuj7VE/7rTi3ijegie9QRSEcX/QGg1a2+2g2dzA/McNchpvqIt6NuQ+xQ1z
# DATA c88GVVOEHzqdrcGWypncsOAYbLcG4wioIRhFQTOMxv1ONIqb24OgP2634K3tsNfrbPeicXPQHYw68aAZt/rxKOj0x0HU21C331C/
# DATA +qrTMhAG250SAPpx3Ao6QRCHo2hrNBhtBdHWII5G/XZ7O2z1e6NWFHWDVqvfarWwlFUQtbudoDsOm2F/K9qKXADsu/bKYNjqDXol
# DATA QMSD0aDbDdowytZgtB2Pe0G/H24H7bjTDWHCUbfd64zGozGswtb2VjMKtsOtzvZ20B11uq3tUQ6IkoJfZcC0BrAHy1ASbfWarbjf
# DATA Ho1hUTqD7qgf9eN+p9ftdMd4yVLUDMbNNuCss90CRLTHgKs4arU6nUE8DkMXGmY/wxFdsbkOklavlDq2O0AZ281ON4767aDXGw2a
# DATA 3Wir1QE0tftBK2xvdcaDdn9r1O8HUacXA2a67X432gbC3g6jjgsJ3XM3FCG8BpLudq8MJc1eqwOzbzfbW8H2Vhh0wlbQj7v9Vh83
# DATA Rm8cb293+4Cf9qgNoIbdeNSMwn4MGwqWC+iqBJBsDQTb/VISicK4GY7a271xOIatuxX0wuZWH2hhsDVqNgf9UasVj8Zhr9+Oms1g
# DATA q7kFpBo2B4PRaDDY7oW5jQKqMoBAx0XLoehstdvdEjB6gICwNQ66Xdiure1mP4ZNEcXNVj8YA1Kava1B1O9F3c54jBdfAeNojrY7
# DATA 414raAXbvV43D8biF6Ngto4quq1uuwSGdtQbd0ajUdDv9cNmcxuwP253B+0xjD/udsdbvTAeBIPmYHt7PB6PtoPt9vZgq7vVgRVr
# DATA tvttFwa6fW8MWs4N2NFrIGlv9/vbJZCMgKnFzc64OQ5HYR/4yBiYBeyKQdAaRK2tHoDVb24NwrA1aPZ6426nv90dBPEYKLfV64ZB
# DATA CSQZWF3r1qTb2iojzhiWuDfub486UTQYhL3tAXDJcXfQ64WwfYBl97fHgH/gIK0estZ4vNVshltxN+gAww26a6AYhsDMJunlGmiA
# DATA 0rZLKbXVH423x71e3AyieAR4H2xtjYBvRp2wGfRH3e241esBDxlFTSDV7XirP+g2+0FvNGqFQdxquuCQwj+UpMxkebtu33Z7ZQwk
# DATA 2o5awBjCFvwP9mcXtmY37nWDcdwHyuzFrQh463i71YsHURhF7dZWvN1ttrY6g3Yr3o5ysCjTeM3G3QJRVsZOu7DgwMGCcTtCxhVt
# DATA bfUD2LmDbdicwMOBkbYj2Kbd7a2gE8FSbW/D9u4028BdAe4cE+PqpUOS5+tw0SqjEtgN3R6wse0w7HXicLsPrL3VjLdaXdgZzW43
# DATA HPXCwXi73e+Nm3G7uTXubMXA1zvhAG+iy/NS2+xaJ+y6sLqlTL2NQjaGgcOg3wmDdieEfREFwCoH/Sje7sG+7YN87/a7wXYHhF0f
# DATA OF/cjiJ4KWz11gMyNPdYrkENMIUykt1utoJmHGxttYJRt9tqbwG3bUW9Fvyw3RsBv2sC5+iPtoC/tAZhEI6b/bAPKkgb+DtS8T0g
# DATA RSma2OtIptcpY3Ct7nazB+iIRyHQbz8CMdxuAX8FYQOMY9QHtG33m32ADiR1vwWMD6GOu61Buwn76J6lMgUM1/HcTrNXpiYB94DN
# DATA 0R63mt046AZANQOUbQMgZvhvE7hsNxqMA1Bv4kEriLpbve3RFixnOAZ8jYLRPSDN7xGGqHP0SuUx/F8n6vV6g6ALO3sriEFlGm1F
# DATA ca/fA2IGRtweAVTtXjPq9KNRMwyj3nYcBM1toO+w74KznKwVxt2tfhlbaW0PgChA3oJsHbXaPSCbELTmOBqDWBo0w/EWaJBAIONu
# DATA 1I5Bsd6OoGUHJPKo3xx0cvSyGt8ML1fBIlrHaYEcyvjKuBO0OrBleyFsoqA17m2ByhME/VYIPL85HvfH4Va0DVC1uy1Q6MJtUKXD
# DATA rV4L9lWvmddJ2Em0CWuxXifogQZethjbsMSwGDBWGIxB5gQ94Bjtca+9HQDz6IBqMBq1RyGw+S1grUDBMahqICDHQCJRvLWhbz4g
# DATA YDb4ZickRvp6zRfvEhU22o12s7Xh3Xk/+N2/b2X/GwX83+D+7z5oZ3n7H3S739n//7b1fz/DWhHBzFeHLhaS8Cblf7F0UDKdrkjj
# DATA qPvpeEw10pie/DDFewTvq/vL13Oqb/FiMUvVl8tfJHP1GS+6mSQj9TVJf/PiwFerZTLR9YGDBfop9Nd4Ore/c8lgzE842ds/w1sv
# DATA yhxmFe/58fHZwQkmZ1S+mf3QPzl4ebS3//r0bPjFwYtXByenwy9b30Czg6Nn1OaHPnwarmu1d7T/xfEJ3WhOrlo8IbYYbVQ/ndb+
# DATA mFsOP3t99OzFwfD0iz1gs7sV+xaQyo82at7zwxcHp5iOUslv8ArneYqqit9st0TeaV72m6Mm2JcXV4zFhu9oQ5Zuj5yoTzlZolta
# DATA trdy4duWlzNQTs8tQDi3Rl6vAxaeanWM0FLiKMHfHeuYJmRJaL7TsmCU6AmJAed8t0wp/F38ZPhRe6wqNe/l3s+GJ3tfYWn5vltE
# DATA gx7hgsOzdu5R7mRZVMXFVnUNsTJ3FIcAR9WpiCGRIXqurjgZ8eUmdSJwXaZObiuxOpV3Zds25IgvNcCManVZrrwv0nv4Jla3Le94
# DATA a4vSVajWlPpP9dOdTev0A34/b2xe2D/VPq59WlEx0nvPOMj9BcK8BCpdnAnz9Yd4Q0KsrvOQRE0M+yzp6shqZVMdoqHci3HCR8SW
# DATA qzlsXqwxjqEVjPBK6UWsR5RkgA6s58iVY6otrlNU8+6rPqDObhpoVOnORkV37awjw4B30iR8dGxhv4K3/iKuR2k6qZpO4VdrJrpU
# DATA NpAKbTpBJ0uEXZvA+LFaRd6hIaY0VZlH1vyf+K37FuOZvplPlmOcpst4Yc4oCa/FoiMzJ8xGX+vS3pfz5DJVGTxf9pDbNuJZxNk7
# DATA wJYfzDE+NLczlUGoForEYTKTh+c7m3iqB/u/YJDweVkJZQSrig/trCIUGc/2zvb8ilRQtDcGPtzf2//iwLflAG0Q9b3TvqO9gP3W
# DATA ao85Wf96Fr+d870hzix9uarIrAfOi0WWrpTDRECZhfeu9Uu5kNHoGDJWMAtBgXD5ES/nAi8Pn1eZDfmfMD8S+lQQOzQqb+cgtEi5
# DATA dt6UJamONiobtfPWhWaLVBxKszud0HLPACBQoJtyMb1B8DYrwJ37XfwMw9XtXWXqJAeqeso0eJtMV9NdxeQNh3yw4Gb+aHkR/18w
# DATA tum0A1YMw5yU1SRYUE0Hc8bfOnSO1MgDpHNY9woQX80PMmwWB1MzFl2Btys/0ymEqswE+mw5tEPCAbiCPH8EvFTrbJmm/gQzbVwq
# DATA ycs6fd0C18moLgLrkgUcHn+A0TvtQX/rMbiSjgrjy4ytc27Ysz7uHIuYxD3xrsJWLN2hLcKmjlX8TRiuomt13NF1pfDquXrr4sF9
# DATA 9XqWreZzykZVO0rBXan960tYhk7N5OK7y9pyqBztVo3mIOtbDclCiy4cd6u9cMeMdadkj1V6ip6qylOy33BtSeHWpwq5JIo62inf
# DATA kMbuBzMvV9iKqtQ8N1VOqQB8KqeQNlaORFw9c0J08wLWGH6a3/4paPi1PxWl809Z4/wGVM6aHB19hDh0sItAUc2cgqy1sMjFKjQS
# DATA EWWktsjm0DuAnEu8Ax6mC+zBVI/5tnCrnFkXbkxOqnLHDAvmZGdy7nCp4Gr6P/adRkgHimF/SziwUJ7ZDdlq6g7v6IBMAKpuB1KY
# DATA WAmP4GNMW+u4KG4FSxZxpXhJKAO2VpeyZFI20ZGD73D1d1iE0el5XZ2JT+voImd0tlwO8LwrN3vksjFJeyxW6bHPADkcXm/jO2Vp
# DATA yH11VVESaRJ25SJh304vuuIvWy0kKbBOkatmEH/mFnkFgZqX8av7+YDrcEE8OQzBj1Iuoob7oOKIGGE1H+1qgaMxcf955qK2xxeL
# DATA r2E9Ts9FFqQvv7TFMbXmIyu1Qr15uf8SIXfp3UJuoU15paj1JK+uZpzifaWAO+ui0zXEr6/bK5ANsC9znkOmfg+RmeLR+qWS5NtC
# DATA B7iJrFdgEyhfVJ01llrd3qBWUxq9li+OIaUQDQxr6p+ZI92ykrhHP/5YZq5g2MEx7orLr88huqA7x+8kZZrT62mxqxatqLWu5dur
# DATA KnB9BFW0/ukojqKc1m8p1Tm7Uc6M52zHfAW+e4zIOuivYCPYFp0YwzhoRA6+Ct9ziebW+WDnosQgdIxA2gbrTT5HOVLDiHIhX5H5
# DATA 99cVV10vdBTuSqTPLxI5ic+e2sao3xWrSIasa3K18nXJPkAHbuNz+A8eX6Z9n45+vpukjc9wnQ+Pq9x3rdRyAJLKGQ7K9ZU3HERz
# DATA f4TMO3CnmRXEnlIB5cwyzUJcw2zolEwCh+fTBbuVxQ6bQZKBbWCZIobJFaQqDgIVy4/VAhuUB6Qrdh7iamcwBxBXt/lFzHKOCO6U
# DATA RCR3X+py4GdgNkqlX/1iQ0r3ai+jeaJEL2MPa4w8qZhxGrryyDff5H9+nAcCrxkvkKjgsZI/6YLCxRrhwkJ5/JZ89TQzblJjylI3
# DATA dNwMtVm3K1rVPJ1XFZ+rrePu+jWHzaurmorPtUo1i+JFmUwJAxBSdjW8h0RKulrOV3RuwBBm7QEa5ncU6d6sodxSGSAnHB8SBXmv
# DATA 1myc8kEjAuYsWBzCL9WiPocNid7q/BEhVB8xYuHvOtpC3QdB0O3Cn7JjOZjdT0uO79dtBLnSxeLbmtPxb1ViZGiVLeIsqzLecAOT
# DATA yo0VFQiq3aauqC1CgwWFrtqGi/qQffag6456+bZWDb3k5+wxAfMTjkSx55AKomDjhkxdub60iy3/pog4I6bwRl5G5XkC9P12h/6L
# DATA XLvZvFDdsP1CD/AIVDC7jNE7bkuyOr7g1pO0pDl0pKDAIJrS07h+OUe5xE6h9vZeWuet1o5qZdqZWxZ0wQrtoXyiPzXQgcAFNlh/
# DATA qWl2QrE7sX+ctyslGpwik5wBo90pqO/qnr48ODk9PD5SA3Nljwb7RB/j6pNepZAYRzPUbyVmhZaLOaPOsua+lQnnYoLvDnqMEfcY
# DATA Vmi7ie2nikTwZm2qtKHOMzlVQNcssEM4RIamrIqz6t83psjhJIiR9Xssmdj2rnZFYkKN8UbuqE7zbsmdtaauW/NYFxoWfLyrFDrQ
# DATA TFxsvR2Ht9/dK4Ac11ft7s7aeFXrtgecZJ3ewRCjutcJ2c9sudvWl7orniflkAsuALX+j3TxW+4C3bP29ls2CZ/atgwg69n9rKPm
# DATA vEZwqhshqbXaIuwvENkxZLbIUkz5bAyvEt/CGv6kyNsyNlXnGk2PMH/pRjYuc7SoGqisO94ozvzN22aTI12mzZo6QI8Ugeakmro4
# DATA SffLJvA9V3+JpgT2ca8np/uUgWu6AcRZ6+49VBincALcNC4L6aytv/hoNFzGs1hdduPlbl0t+hz0Qep73Q2q/KTraVBnAPW5P/sw
# DATA YMkZQC7B9QpUrHhxzYW2ogAzQiIL6IYvleJ8ShzJYJfeylU3VA8z15skKeEOe+pLDgNdwQDwgq4LSzWmIppLk8NkSKRRUr4ov9ZV
# DATA 2yd4f/040ffWk0KMuUYBcRgqB6aSkJAy8TOG5cfJ291KQwy8TYyCJItdawPV1lPWb+jM0TXHDZwijxwmpPj2Y97TTpxu122vm5pq
# DATA /2rL3Vs6Ic302XvVQ3nRDqFNIU20e2L8UHpTMz1pUGaachq9o2+Ng4OfHZ7ClpBvIMIPXr46+/runhIrhSc/9PdmdNeSFfzG65vm
# DATA q9Ekya5oG2Qo680eUPeLXiVZSXfzRRqClYKH8al8yBK2TLwCpsBX+vkquKQSO7D4g6Tplc3+N2FG9zMkoBR13L2EN3E9FMJ92QXR
# DATA /7qsqrQ+Bk5e0+H6AglOszyazBO5vcLco/KRzUms3xVy9ZtIz05lGbP9H41z8aEo7x6QBrJQybQrqQTDyZGNxXS5iK3NZPsaXNVj
# DATA rSdDiIQ2vPO648G105ToBR2uB9Oy9lspPJDOFa3ZpQPQOqB6ahgjqNS13vVAwYB8DYN7GxOWHt1agr+Pbo409e3g4QUpNn+gtIGq
# DATA ZqARSdUiCIGGLMna0nUHRI2elL/KOLfedYz5Qid2wQMuWaC0XmoqaUKWgaarHrC+yl8sjZhBYrW49nAhDKbN/0XOGORTb7///P9W
# DATA q9ceFPL/W/3f5f9/H/82NjZOYqxQ5WerOV1YE0dWZWTO4ZZa1gE6BTAhNILGISob49XEvpv2nnR/Stf/Fkn6q5HoM/qXW/0Rfa6e
# DATA d3Lw6vj08Oz45JAy3flAkpSAQX/D5VW4aCTpk0m6XIJJ/8RcYKvLxBR+yl/btL6PYmUZp7+Sx/m+JyloYGVQ5R+U3OLCnXGZm/vn
# DATA qirhFH/JD0O/Q893Ht+4SEi18Hm1XM6znSdPLkEXWY3QK66HO8lN4s6ZrAHzUV0wHHfe4cu9z7H+YO4chPiRds6bm9vB5piTf2re
# DATA s4O9Zy8OjzAHnmK4KtAyT7OEqinpWxNM9l/l9yvOtXKFaLC57FrypX+/QsFfVQg932ohzXZ0MwUG7LBgMsSS3FXeUphOni4p46J4
# DATA 04su4WPda0SvIbj8vhVO0GnaGAXCh1ww8jDimxrzcQeFVyv6YLogNdTqke8uYDgfuAnHuXG1agFyAotwFlxmpoLoJ4Xnz8iaNk28
# DATA 4j2K1huPvJ4hXVxS4MtcK9HgTuQiS6v28A16T89hClKsbezeN8jFHm1aohp1Ngs614tYKMiKvna5vMHpwlHueTvyDMydj7IVrc5r
# DATA F/aCAuD5YsuXl1T0TUZK2CmdB96aJR3k4s1g7lm8y/lTSEag6YBmKVlNOBJdGWzNyg8mWcrUThZoJi4x+D0Jsjhr5Hrdu07BHgyy
# DATA N9jzMyo+iJ4b7gDPntF70JH/c8xQ5t8j7DiejN3OylewdG6cQO/iQ56WYO+ipLiWqmBpbRxMrceTMEm4bKCYQ3czXvlcq9mesYmO
# DATA /SnK2llzA2jp2pfd+rkWnnPz5cKNpvFL6ggPob36MSrBdRLTQ1aFc7l9qPXyrQ+dJsKpGa5zK7n+dZOkdGOawnQxTlC1LsFRXf14
# DATA 12/mHblnXNpSuQyI6Yl2CppGEFESDSj3oL1H5i4ZcnzsWlpDY7GaVc+loCUW6cPpXdQ5BUycumEwX+IF0DJd/hEjJeojg7I7BXW/
# DATA 06wbwGtOFooaMVtG0JrycLqPT8QRqoclgTWGZ+igiqNMz3mSTJOlm5tpZZjnxwaQrBXkJXHbyKqPkO+DbcS5o+rmPb5viy8ZdUKz
# DATA 0owjs2Y6t0k8ifgoFN5GAG/u8Psc85WxsBbhkKWWMukTKl8vpFdRdRYDLqyoC5k7KVJqqVkWFS6fu1ykK7o/Qc0MhrCv/FMv6ruz
# DATA ZWwwHTHvMX+BzLt3DaK9O0ws/pg6d8FxVkT37l54WLVKL3KNTymr+yaO5wIcXn4AzFTtG/rN0mXymwgx224WcOGgWBGnNaRlW0tC
# DATA Y+YeVSC/s/WCEze8L5Nb98cM8MH8hFdyH4FVVV11gZwkYR+hfVtsfuU49VOVHbfToTUs6y/xde+RttPQUUiXqUZ4UI/1qalo+ZWa
# DATA dYG65uQIAK7rzoOQRzmwNSmqAQxN6t5dzkzpdmXHDUtkUKH3SfluU5VOl8A5w9zecxmeNSQd5kOb/T4Wp/PUxJjEuY/S1YwsTccT
# DATA KQ0cvbdkY5vhLS2YDxvjfXMgCO9BKW/mtfhUOsau5BSNHX247uiEs2+t2Cu/cX5X/2RXb/qdspKcJ1pmCoqA8eDmiXbWC0f2xO6C
# DATA 3YysP14sXG/vCNq9uTcc6ZoBJVz8wUvQf+hr8TaG9xFlmxiRYFsmiicx2rRPgaf4VIS3rtjhHIiQUgeldr2r6xVWdzGlOrx6aWo5
# DATA nY2X9JNdv/W4IKWlR5zqj2VhS1keVlPMmsisw3Q14evz0Ak/uVWKbbJctzjc37iyj4sKIL8T2O9s74w2lYUYnurqwXRrumKwOUqp
# DATA 1L6La/1bF+G1TaJvU9CXZQ/GNfkqpl1lua5pj6zWKs/LCrD1urIhH/BlK0ntlsUVl7C6q42+kMz+X885rIs0/BbHeKD+S3vQ6rj+
# DATA 3+agN/hd/dfvy//7pURVdT6gcA65yIudrmL7o8ICFjozuPv8vbm6Lfe6f+v+K7DDXoHJ/XaNN9jy/Uq9Frv+BB90JrVVznKx12E3
# DATA X4bCSozme9dI073/IDMlJl2tZm/I97YEnjgJpqMo2HGOKFjWXg1rZOQjtAyRUgSpP/fIET8vqZChQt4cqloGl8CPMrB9lPIjlzfT
# DATA fEyUzEpnt7R8avBEFWbhy0CKiv4EFrf0Pc0fN9lJsb4LK5tVrtbkJEOuCEAnCJzHQnn8HOZ4nzr5/r+8/yXX9laFvP8O/vzLh7/8
# DATA 8Ofv/1Eoc/P9r9//LV5h//4fsBC4ruQh8GfWQb/cFdRy+ad9ps48k/Opjygzf/fgDKjWuMyASo9jAfJfPzADSpwm7fRdcF6htO6L
# DATA HT8gIg2QQJk0eE782VwkFMhS0BWcfJPQao4LDMqBuarPEoKSEz2zEFdMD5on6HhDmjlnfLj3lOMo/DM5IwR3jg+TA7YEmz4NThfK
# DATA JDM7Czpd2C3xRodkaTWUHx48C/j+/1J45XruhPVff/gLIims5A6fsPz7h7+gmvAf/hM8/nsqP/+P8NI/8ZHBkgL6QiwWiHQMAS0B
# DATA YG7qTlkmoGAa9btIOMFiCh/uHoT5v2Dh+V8jkb//W6AahOXXXBYfy9IDpViF6bHe/ft/hKn8JXz/q7XwEskAhHUTWSDYz3NwX5Rn
# DATA hMl1Z2MrsPROj3K3+Q428d0m2COrt5vvsMO7BnDuxuUvKrl0rLlyYYzvCWJZPe+8Yyh14b8LNRgPUylYMSZsQBfn0RKok0nWQzYm
# DATA nPO9j8mytLkRLAQsw6/e/9OHvy7ZxX9TqZWdu1pz5/oj0fH7Eg2r8NXs+RPxZnr6wk12YHzbqTGj/Zv3fw9ffvnhz338gx+AzGB2
# DATA 9/Ksxx97cSE2VQDwtrTyCgAqFri2k//B3rt3t5Vdd4L5m5/iSu6Vi6sCQVJSqWxIqGqWxKpiWyLVJOWqMoWgQeJShAUCCC4giqa5
# DATA lhMnk86Kp5PumT969ayenqyef2etSsVOKrbL/grSV5hPMmc/zjn7PO4FSKnKnelUHBH33vN+7LPPfvw2/tSasEv3Wm2pv05wr32N
# DATA HaXoEPRa9f1nr36j/u+LBeYaSTEGd0H6jW0jk0x91tgbJZh64n6IaEvPiabvX7f6C7UBVvj4LFZ6o9MhUPQV3BIrwWbA7DQyB5PR
# DATA qboSdXSWzmwyYHJKTXjH7BKRi7gTSqdHHwgMjnOZQ/ZihBhPxF8wIf7pq39Qv//jq68TNcK/xPAjv8AoILASf/Pqq+Tj/vST2YHv
# DATA wF0upxR9IB9XROTKJIIDJtmnz4jgoMHUbty4daX9wosBOvDTikXCLKBmSLS7iprTw2nI9jkBfYDkZU2f46vgGZdEfCtj1FpxHkV6
# DATA +d/wQPwFTxLFVOEYKImaKNojas8kWKqihwmV6rpS6ObuS9ar7StR6WhqlZxM+/DMIXB5g0HAt1rAD+1rXqiNfdecEzAnvHDxaGg7
# DATA 83F+4wZ+dLxiuCGGK8EIrMh4mG+aEfH8YWTbVWI6elPYdE298qJbEqrAJdl0F6gGtkCNFkeHqtEfpoC8MAaoGqfYiuqjZp+qNejG
# DATA dVHkcXpAKAw0eM6HNscHNdlGBZML5AbSyrX1NyELo+ir3DMOrSDeTCUHLg7WI4X8+ZnAJsNezTEHcLhO7pPDdy5UCsjdgmJCrjTS
# DATA 6/+Erf4T1ZG/BvZB8Xch66lefanIys/wHPrKGxJgX1Wu138htiK8dK5GSG8M7GL/6KzDfrIMNCbXTD9ytRa9WgTFZPeT9WWVKEb3
# DATA BOP9pZpJIu2KyKdljsvUwHTSVPzjW3azR+0F2lzMTmon5OtuIrOKdN8tOwvKV/GrL6OdV/2Gufr3yFf8JoFIW0Ay1YvfvvonwTcA
# DATA jSocPeeCDv3MmjsylZrwjA+PSjA07xed7kExGsymbIyeNhpoHoVfAeiyKPHl12dozUAIoFuAwAnQoAKLM2DqQoNMpFodaryY/fwd
# DATA Lv+fJ9GB/WUa7ZfuQbFQ1XC2fQmHGMQfU1vpLyECGm2nS1WONYLM2vNxB/0cGVHEoAlSI5Pw4rQyO6NzjybhKg8ya9iGqB1C+cgr
# DATA ouEUNIe51WkddXKNGxruO506lAMVAMLom4upRPtMcuh61m5fYvMhgTF8ClDDX8Dh8OrvYaMJCmpo7tdwo8FtqVmY0gsNHXBIHctw
# DATA JkTHbDjtYE5lQdF5LSnn6tPL95k/U73+ezpgX/8v6vdXc2baQjqJJksUDW1UKW4FnvhVu4hJMac4VfRdbf4c/2eYVriTqWn9M5LM
# DATA 0Ka9wmmDfZM8lJB7WhdlOhzd45N1yjX+C/peeYZ+J7k/UBxb/9AqQUGCXaAJHdXFh+xdawzRc1IZnp7Fw8TqDgajU5IB+gNX10Np
# DATA bvttY5PKpqtr7QtHl6/bbnekeYULDq0V+KLANS9gzoRRGf8ed9s/wu4q23qaUQNLiJZT81IwL+c+C03mFOsO86m4hFFhvm0XzKHj
# DATA ptFv9R66iE9r0X2R92ok3Hdn9Pr16/ehRTg3ap/PugOk9D2+p7CV/FDrNqbHXZBYsHcbGS5a6grKE/dMMOBTHOvV4hGFvABuf22k
# DATA UA71orvBKEU/qcB6sVxF8PlfuApjPgXD/k5LQiNVch0apQsf0M7DMpxEwL/7hkIGG49U7rp/wFioIJFUW24BAVUZw3IZgKjSo6jU
# DATA PgTURGLGQVfgcjFhOXa3WHajAubJDxzv1mhxv1PmmhL2laalud+8iUKCWnowGB1QIAS6+pRYwNABuSDslDcSlz04W/MOTpdXCcCx
# DATA uNClOIMJi1azceZo4BeXZtV+L2yaz7DQ/d3vAh8GVm9pfOTJrLmyE+V8yGW24hwG5RLMybcbwZtsbxwvWi15xJ2CAkySKhJim2OH
# DATA l+I5+zbda6fdZ9U2Q0Yhulh5Vsae/j5ikbvitqqU2g5usW6hqHPRxNo29Kph0LXDL+UnaXNkkQiJM02Sa39ARZBqO2qXrMW8YsoI
# DATA /w9ch827IB47twq2imlUMw6O4odQD4Tq8WDsZNAnEIlYrF9RnB+jnZ/lctAGuW59WljuD5wWT0bGLWb26Y+M3r3h4eKJETEjrC5D
# DATA kYKz1y+baEBpycyKk5Fkf9g4mAFqS0nxRV5ajr6p+SNjrrB6YIKiY/HsNYRNXQIaknVoCaAIH69YJ+6osKW0UAAVCfNnc6x36TDa
# DATA PSvUjWbjpbrfrV3R5tCJZvT7sP9bW7v57s1Vz/979fat2/9i//ct2f/tTbrDgjalutBSDCx1kIH/T8E+DiBNyCfqBmudvRWdAs55
# DATA NJtSWsQVUUnAZrw7KBYP/XY4Gp+9eVC3/jPVePM07U4X9yTXod4mA2C5CXnGfQdmzKCZxfbwO+xRYtOhmKUOv2ZD/O2GkIONTHFZ
# DATA huqgnIJjFWx2vEV3UJameC2LBsOwMYpU665SyDbRKy/aGZAe/GH6NuABjMduS8zwnygaoH0V1OkNs6N4yUMQXiWPDHkgntfSQSsT
# DATA WU96/e6z4Ugx1ock81C8M8LOTEdJcTw6NQsFiRwuFORmZ9wSciDDFcO6b5WZNE/4qZ6MxrQ6HZ9EBnDEIaQYX/Iuo4PguOIHytOy
# DATA 5p8NijRkPlaizPmjsYhUAaxF/oStR/4JFHluqBPdM4qGMDd4T9iC/1tdFv4JJGxBRagCBDMV16wtGtZHhxPScEfWZ9ltjxkm2GKI
# DATA KNkJ5Bg336zVlfoxqx8FswqSZ3/tm12o69ir37nGFdBmAxWrbmDTThcBLKTVMG8IE5dPLjIbvK8Di7NmzYfrifVtYJxjMUBkmqEy
# DATA I6R5d9rY7Ww+2n6wUSOk42kHvlmbWUj4h8nqSB2L5dD0YNTGuRVpgZv3CO+2uXpaZMX8F7ylfqHGUV1J6d75K7Sx+S3IkH4H+mWY
# DATA FnUN/bUa2eBO/pvXPyP9O9y+/5HsEFFh/+vX/yF1gSA7PNZ8VeXRdowsUniVNu16BDhQ8gVpJgT/nKJclR+Tn8DwrK1hgMYX6q4F
# DATA Yl0eDfUCr5gEN6Hfqmc/CEi8XU0rS1UDWhyqLdDnRiFfN5yCP7gHkD0DmYowlc3VG5T21jh9HAqbowrAGjkagVhdE52CSVzAP2JF
# DATA rgCR19Puw63vu+vJyE5Nkp2Nj8Mk5uuDzZ2Kr7vb973ySyWuixNIWHZIlb6ARfcruSRJRy4WZdyQsKJ9RL3kK9pV771HCo7SzXOJ
# DATA jv2tWu8k3Pk77NIvk9d/RkQNTHKrO6S2E1p//wPb7+qBgEyK0qG+GQRIvwILXvWKTN5qooI7q4qB8Gr5KoH4HcbIozseD846LrWj
# DATA P+CXhRd55zjVlxRM0iyJG4J8xAhkSKOCNA2Ufp/2cbsO77c7Ow+2tx5+rvYqPqnltXF/b3vHvNja/mj74cPtTxlMVV5CeX+oZEe4
# DATA O2ydjpax5ux5sdVREmkaxSSiXU/0G6IObWeFhwRZa7xMQUySREFElOJhpi5Lc78iK0E09fk1mxvAqgACzLZOQHopueAhHLNanNG4
# DATA 9CKgd7FRhSEnbD771XZXDwAhOGBdZNHvj8dSFFdRFX44UNylUzP78JgrBdsrCskHMLSdfk+CuAfeBaFcTawmUixSOGASveQ9robL
# DATA dkbSentDHd0hmnN5M8wYGgzPrDWtKyjvIy1CXXPrpJ6oSppRSCXrTeGCkpssQScLgIOucR8AgDZiM+JwdNFekGGV01o+hL1WqQbH
# DATA miV6shQUrT4FZat3snBnMvWe80SnC3A0/0lRyL9DDhBNB3XdkF0zjOEqySR/Z28cfh9xnG0j7UizHha8aWBogjE0LkSQghbVbKix
# DATA XnupoUC554FEyhTzuAg/p5gypBJfkzYiUQcT6BB+TQbUVm2Cpwqa7v89GhiiLSGy3uhLErLMdWphHYxh+VcKKM3Ed+Gb/RTkBbv8
# DATA 0pilMuZy51hdC/UtzvjTAqlwTx1hqc2J1dhnAQ+M3/ClumcD7gXfuykTatGaKxSDht6Q05G2pIeLj3tTVAU0oImof1TDTk2sqJfz
# DATA zNQoaC01PI/VZfl0NOmZZ3WTmD9zf2P9Kf5ECk9cVRceHF/DjCp24E/JAp4OiJ/iifCbBCdSMSLstwSs+uu/QJXTP5VfQA3ImBVZ
# DATA 1GrQdvTV09NU5+7BWoBffzzLAekVfh5Nus9ObBgVB1yobCoYr0jjpKkEbJWisWLQQbKTD1/UQCTLwbslQM3z/IzfmqJjXmndqWo8
# DATA eKZN0j+qfdDMX8KM7CdPp+13sg9gHVhXG1Uie8/A5xutxo1/lUoyCuGycxBy17hUQgkCLqrxyKOr8IEA6yBIgElPLqNJpwnNBxrS
# DATA MktRF3Y06D4rWlhkhT6By4c/OhKyDoSM0VXeCSvgTw7UrsrOAz6ejF6ekfib2uFs0nryvD/stdLDbq93llq5ixnb2gf3romwoo3l
# DATA duYOLhVH41v7IEjLGk6QNYJFE/KjzGsaGlLzA7gPR0NES9MZl1w0LOAgZkM7DcPYPHD3eArM4G9KozDdKv0LDduh5PdFwCEXU4uX
# DATA DIwauT4+6w8dm3e96XiFwKCcZH9Ue1rcQPT7CapvnxbvZLX9P7qr1mrtbhZARwprCOoPBzPEP2ov4QTQ0NGrm4i5R79vtWnFxTRI
# DATA ihXD03BVGKwOJSCLH9sc16FAigGQBLCpILyHEDCQ9PEU6Y5IwHccREWx67gtqjF4m0vPU/JEpULgFf/WJZ3rksJoOK5zFeB7HJGT
# DATA lWwJ5Y8YnAzxfOcBpSJwv52jHA2Lcn29seXvGAuLBi4aqCBLlv2XF97lFsdR47lhtPZw7cjogoUjTeSVOv/k+Vs4VOB2CSfEL5CB
# DATA +CXwCsgkfI3XzF/Qmy+Bm/gd2ip8qTiKv1Zvf4OHziQHH4mcKMhdeYnBiwxcYshVAwVK5svrv0rLwehMuE0A1KknQiwT8Gl0JBnB
# DATA sBXCAQFsWXmS2ZLqNXOYULiJLRSELA/i+4TCUTzKjDwOmyeL3Fd1tRE91UiygshiGAtch5nHKrD6IAAV/Crf/+xbdEISL08wa+Qe
# DATA 7733XnkFCMR+IWdEtV5H1uz1tQeImQ+mHk051pFZW4qPirkn8iGmKxq+QNgx0I8jI1m30ThsILwZ20BiCuKaISO79SJwaBVPGUKU
# DATA mTL36ZcD67pv1xpKe22D4EaAGbTUw4MV40OFcMVwkOkEI9hNj3fRnI9WiSDz05+MhngjphFV94YpReMuIhxRiZsDjxMweCq7Gfh9
# DATA zcDDlKAtmJC9aGLHlxmtEpIt8odff0iFWQFOJUo5g2mltgC/Bk2xUXnarovLYlye2NoAzkHNZ9kn1huJ2oCJ9A61fL13bY7k/E6y
# DATA d5yrE7eYJnrVwW7qzqbHo0lf7br+i5wdD4f5KTTqLrOzFE2I9F5jAGSdjkZhzI0jrZ7qD8uagJKUSf8Z4q+23O2FEyKk6Maxj+a9
# DATA LuiabwUS6T8cvNiI/eW1NgGmaia4jKEmxtNw0apG3dQop+wYb0TpjLgL2JLOVTVNmrcLF5jQTn/5EpXkz20O59l30rfRKB2K1ZsU
# DATA dALYKiDojB9oXrpx0AX6aMobiUD21IH5I7Xql9EJ1UpI+DUygAwVyK/U5vCcSW0hdgfV2bxd7Cmo7iitc7At3UpNccDWC7YjDzp1
# DATA Bu/03BHoY9JyFMPYsEwYqbv2RqxMrkFS3Ve2N0tvpNYUX4MN9hUvNBmPBmwNhu/UBCyjHnzG5oUOMKeUvWir+Ajq4T4HCNdiiXpy
# DATA Q8haQDTeP0TlM+OjuN/RcHdXk0lM0PbqRNIZkl9pAE59lfS2bURGiIZnzPsrqLiGdtNCTG3KBN7JOGFCHgNZBZyArmdfW/wejEaD
# DATA msSK49/U6d0pzYIhHBxwS482LBVkapB4NxNdPWZrohmH4mfyMfyo0TKSujztmmy0eW4G+uyv8wk3oWk6YztccI+LC8FrQCOBGDID
# DATA DY8Wq1NTV1obvKw/8tlAj5vBsz/YWcADWD5n4SxMEpa57sbZySAN21erKADDPjamL2EzkBIa+42Gsn6KLIg5W2HhEOlHoK2F4TRy
# DATA gxxMVEKRvZamucL7OpijdE5ydVbqF6BNRx5VPsOhws/9IYKEyldkrKZOikl+2h0MGKf5BucdjEbjg+7hc9Jq8UsQ/XUmOQ2jo+8y
# DATA Yj/L75DtU01/sVH8zsbo0CcrN2cJ7Co4dWoUO9VJxPdULTy+1lpcpv1/qhvar0Cn/vovWDP0S+cmZm5Zpi64x6GkT6UC4Z+LxgDq
# DATA fLqTgef8X1krFDsxzuUAVaiRpmN0K5vFCO1hoIFAa14Hqf1gNOsdDboI7Jg+OwRKkC1oVfMLwjtC8SdA6hicrN+i9uzvkr2HuyWd
# DATA UlM9mvSM7JqVQAvomazMXq/NhYfE5jAjAiD1xTTvoioDrga97kDlfLMR+CmZZIDQ90/gmg73eL//2t7ENMnVNECbd9W3R9ow3bTT
# DATA 9L/mbCjTP2czZZXjgfUiSIzo+Px+/x+oGP2CcHawx5/s7T3eBRQR+LGM/f8FKi0QIUKKt7/wwEj04gC96S/QPuXnxg2jfPBK0Mug
# DATA rwtO72KzC+KSL1m8/3XV3H4ZivC/eP3nfrNRxYG0UtAzeKwZumoWNj34goDICnlMAchu377FPMDLSfcsWokk1sSMy+c5VW1SYq7t
# DATA u7Y6jWVrV2KrdCEToJ2YB5wyP7WeM6wLs+hu7G48/Gh3b2P9YQdXXOfx9s6eZte4SNkM2mORGsOtE/TC65zeUJpD89r8iZrZHU6i
# DATA eTFnI85vjZtcNsls5oXWvleDULegyzLEGXFWHukHu+M+Djdw2XaZ1u1iuvBxArA4VIPeWsy84r+RMuz1XyXrjzfrzvYB4BRGUvki
# DATA +UxVGRjfWOwUNr5xteix+cfo6RULB+/w0IlFmn9k2m/HL1bohVXf/iOj3QjlrSF3v5YklMkdEdFdj9BzB93VAV377uqlOmDbrzIu
# DATA 0sYoKTc+qcVxd0J6lzl2HmzmFbPZQIbMuQlF1OxQKtka+LRCRItGP0ufFffT64u6SG3v7parwI4F1in2Kmc70ESrUtoYowEMRs3o
# DATA uh11tu09Ma+MdGeV2gvYyxjb4+hQLnleNlbpLgZAFvpkgiEG9lPV9/3V9uXaEtQmRxnm6gF1MyyLZ5I0/kC4OGXm2lurwXSZ8oox
# DATA qeqgOOZpgtxh2Q9ztJ3BqG6U4aXmMxP/2SJFxdU5lTYfjeTV3yJ/8RdonfYFGBb8EpOTmy0Z1Gh7BEAa/Rqz0nvmTr/gl78y0Fs0
# DATA JN69Sr1ETQd8pGlK9SjYy1jLjIZ7MTEcuMObx1x0wyH6f9Ar90/l0JDtJuJsWWNmsp8QRwAQ+9lYWD7RCzK+4h237ACszokFTvk5
# DATA 5LyOKg+2nDL8vFWeoLwF7/ZkIY0Az1qeiFSsKa8xqRo69Ub9C+bRtPyb9kbuylZIbtxMzi8wPCBcmcwjiVGayT6IEMfHAM3cVD/o
# DATA zo9omtQRbhY9ZBcC+7niFuwyFrX4XSt+5ZDBVZiDsRytz/dW87OeadYcXpJUZdYCIX85dWoW7Le2459TRP8o1odrLb/sGLcGyZyB
# DATA 8ZxOUSQERXzEM5B66siwZiGYcxtwEahHgtaoJla0pqxFGgwdsn6IDWsFRRPDuA4Na7krgawXjo7Ub9C78L3APRWuxSk7h94JeQac
# DATA oXPTeOdY1rstjQb+lCZwGmZGyJ5dgbPaVl4KgRXpyZ5VWja+QSVjlWTwPiQjXainqd5nzB+W4Ebl/mYoM0bQ58K1g1VYpw5C9RLS
# DATA 4P5ZJmuXagBw6s286waVy3ftUv2lXWgGY6eedAQhOJrkxXFNu+Cb1td9Hq1eoSP158oAXJCBaYfobMsVGurhjheJvYMtaZod+Sww
# DATA 1hBiffEW2pxgY0Jg9/1ho8inHB2llnJcHdJtuDBAaOEEWDyY2Y8uCTHa8cI503oDepdmnhIcUzhKcMpjQqSC1R+ZCaamOoctkAGT
# DATA uF61RlZedCcrg/6BxcNeUYxCurjjxn83ohPDBBCQ9c/JLv/vyFnOoHYYC3xfGrv3cFdxT/9VymaIWfol3rkkH/alNslU//4HCZ+H
# DATA Y6y1FecpCJqByBz0MZhNyoFK6ZS1e1Lt9sN8AuFSVRoe/2bp0ODx3u11RsPBmb5YCJhJUK0N+j/Oex2zXPZ5EVRPaLVVitcZOhZx
# DATA AYigpyua6vKCdPocrJfVtuxuZDldVDcpsryr+gi4VGJttkVMWvCmEAPlFBwOqOm6u19KVrOiXW58BJCIcJUWiodfGBwbHGzrt2JW
# DATA EI+rcQnz8+lQuHhhth/3qUBEP+IJ1JdEPA5kSi5C3W0cd9sFPWP+q29xhp5hf47y3K/BgF1fa35V6ULDW/ou2Zv9lpGAf063FLKS
# DATA LhlrJ9TgyzO7C+bR731DRdvRIvZvEsySoxc145Z5y6mjLdwiI+uIo+JzxPPsmVyWKI9RiS+Anu1JgyH2zMLeT3e5Be4Sd/TGj7Cz
# DATA NsyIWOoPclAFIdtTvd5ZxGgycrVZYBVKKKLYStoLl/JENI4RqCj7ubNW4EYLRwBb1MeXl48G58wct0vasqoWi+3CkTUNc6aGNPxa
# DATA rp1lJhoTr6PXFbL1roefLMvnRHq9vPcYFijmg3PAS0G6fLWwXCYUUu/PsY+oJ4Jr6R9dmoErmbUdaWTKQFmeOaqGnv9fSU3mySQQ
# DATA whc9yUNJx9eLHN1fMba4C/IVaJWs9ijS81iH/S+aCcDsjnwWUrLdip1Bb21QadpcQnCY3gcsJ7ifeC7HodvBZaxQsGovqkVp897c
# DATA JAW5eF7S+MveS/TGlIxTjUzyG2BvMuemIi5UwuAJLDQNGkAgpBZyjfi0ubpiV+Ixx8w3+t/l9TtBJwIrkUUWnKmBBSDV0pYrCFsc
# DATA 82pZo2sFbubZiUJWFmRI3wtxDWhMPRSXOf2px5Q+rUCPV7/UhLmWKCUzZNwA8mfdwzMEnpgmtVAPGp1jN/5nq6S7QaOj/deqos70
# DATA cFwCSWBqEiGTDJdIHVj8dP4vMVBqRda3oOm+c8EX3o3qLtBodqBmOv76PxoXOdDyOcmNOPtL5AOkBFuLtX2PBw40h5L0r5Az/VNX
# DATA iWZFfkbJ5mgJ4wrReQro/zHVh+ok9T1uXcxOHnhQxhrWqSHGS3vJxZantR9bVKa6iIuE0QMGuzryru7t1YjkEW/OuDTn3xMcdHS2
# DATA kE01g4CFeEjL8GrfpGzLkQKarYeLTG09YYKfuHt4ktN9RDgwhAIiOhTnS4iQxyX83X3CPDnScfmcS3V0OmRwvBKpEaZwpEaMlFIi
# DATA NaKabUJnR21tP9jorN9/tNF5vL73iTMPph948dAP1/TFp73Y3fW/M3nSciTJUCLz6OwK9wKLOvDVtXmqeDIqpPa5jXJlR/iULVXK
# DATA 6XV5YS2VNVAMalmDyyDybhaepHPP5zodOnavp4uLjrkJvsuAqUi6N5KKoRdew9E8OS6EJj2yYNSpjH1H/Qyb0tHkOu5E5+lHO9tb
# DATA e52NrQedB9uP1je3QA4m1fai54/XtzYe2mT6i72Zg2IZ9pvjUq9eeoNI3kXgF6/2xRzVfDtzdgPU4N0ndKdDLTarun1uAFt5rbWo
# DATA ztwds/1098mHncdPPny4eV8Pha4IPTpDf3EX3brKb2p/SAb2Zlz2XX0M0pMhaotQKnHafZEvR9B6jevVksEzjazVyMIRxgjRdcMJ
# DATA tUJMcsctgsCSLHVL2lB55nMtY1NVTlZKJjowNQtkBOG1UDd8PBpHbNXqeDLPtaUCwWMZ9xS5rWQV7XfN++TBWWrdZ2HhKw3cor11
# DATA q/O7a1oWClMcaUupSOXSMgBd4eh0mPecCmMeMlKg4+aox7dJVnfUfO1MbIQ5wDlXJmExAtReugKV+jbJxHmEmjUraNmFO9W8zAIS
# DATA +khDd5ZOfDw1+FmWUB+cO7L9sCEYBKhPc+nN65g/Ud/EyeYSK1N/WSPZi4atYNr7aGyDTxkuJcofc/bhVEuBFFWTc/JY1C1Ax1P2
# DATA cBVoRw+M8Z44LDzQeDpChcMrl3lhQr6r9dfriDPJGMWV7VBirEwOKodMrlqJtKAhPaKRw1EaaCC6fVSzbd3ZdJT63qZvbqghyy11
# DATA Y5ERArlbNqExV/JcWbBg3bdFXFrwDCu1nOaKW7rFV/YPCLxfvnTjMP/ybklwL4PF4IlRUmtpplcr8tEt/FcYTLQc/bM6CNiTi/4g
# DATA 9w2GFC3frCIMkpJPpv0joKm8yFs1h97JzZDNWbaGPFRWsyvWVdFK64ydUUplLSHJrCmbs6tKrYZlMY8pmjjbM4QtVKvwvi6yFVSC
# DATA 7nIo/W5xQz0jYqy6ug/SWA6pW9mgIDX0ByZGqjOvQN1Gsi67cYOzemQLR0LaM0tv11oK4bwPj8E+ZZyfwJ4aT/ovFIHDx6zULTNi
# DATA DKF+OV57C5s9+3bZZIvZKcPii4HeUZYQB84UxCgi5rkKTMSkJIFu1ypEStgBToeaGcQQm55x3aXndUYe/uj25ul6CEOmY7rkXp0Z
# DATA mLwiyxV5hHkFXY1dKBu92E24jBGQ09i2eFDcymoPWpvTvzAv0NdrrQXaH7G2pFqtewG9cLV0XKsH3hdBP3qO8hPPaFBUoR+ypXjg
# DATA qTjPTQW7XLdu09XY7gWVMXHmfP5kVLLu30keIiAZIfHPChAmQpBAOieKZDw7UD1Knuw8TAjumYJAMq4YwWuqEZ7kRdFYTCpF/uIQ
# DATA nXySDyi44JBJAC9eMhYvBU3hbHPQTktDt5VphLlYTwM37I3V2SLpo1wRuiw0SNGa3o1HW+ufrv8AZLcgH1NDR64tMbkTTouuJHMA
# DATA HRVlWLBHZUude4QYmOb3pW2COWe1WXCYqO0p0hfaUpFi4FIaG9KmC9Spx9CnqF4r8NygZXZJsNoYUq058kyhJaC1UQJrMmUlVuc+
# DATA LbcZ2uF57ZWGBwlYTRvUMAaYsA37DoSEQ2AVCwRTIDbecd6fWLgeZooJ/+3llHEW1cl9xnTAIgKZcsBAgjxQwHDBvF42ARwczIv+
# DATA sJe/JMiLLDbOuqunE0UTLB6MZ/ssI/6ShskDvZEIThL8Zi7eC8USYxd9py2mkyleRRhEGX478BOxZAZuliKTcaiXvOD1oYffQX5Y
# DATA YFb57JR9Rc8lPZvkCGeEcjBU/anac5tTZGJlvsxH5IrDx/j2QNoYw2AfEcsfNypBTlbLb4SMLnNhG9kABxlvBsmIADWWQ9yYDrBE
# DATA 0jcsIo0GDTXcwvlrOxYitYiRZV5wAeAQuCSNDRTQYb6sNukkl6hBvXxcmIeDWX/QY7Aldb1AsQoYklUgad6o7afLPcY352Ei5wkq
# DATA Eq2WUQZ6g2K5umEgvAEKTtuy0Ypyb3SId3tnVSg/DJiYs6uO9rWqkV6gHPaEA/btQ0Ci/GV+OJt2DwYI1rSZRmMSgaU2gVLhyjI1
# DATA NcZq5cHMQP002KiZWB6TNBwJFGgijE1giRqCgsKRGpMLWZ4Yh/cwRICN6NRQA4qR3OoUJZMBYYCyjGbT1q3VVRZRUxQ3kXHX/Nxw
# DATA w7VdxnpUqnvJelRCsCSvfkWGE8vaHf31z6LmyRbA5SuNlkkhVdjw+R9QkAMm0r9WWx1DOuF1kSmf4ieBMMoYJuw6WI5JTlSPHPva
# DATA dA+HTTfIaSahzLy3DMXSjZz9/rJoWAguj+8owsdrHdgbN1tkvUZcw2S8BbUxYVbbttmeGxlWa53IUuP0lC18hi+oYJHnssBeYldI
# DATA 9MJ681P6aifv5IR2oDoFJZ1MXZWNJFqDHoaCxX74B9mH1CNyJXfCbnC+FQNph+FEiwbNF/clFr5KHvr6sOYiuNDMEQ4J9EcX5jC4
# DATA zxifJGt1QAVEsGG5GwzeaWNaFBFEQCq3MRuiLfZJv4BbXWf03Csu1Iq6vA0VUxcIsAz66jXCgsHWdftOKFQJke1INBex66RReGbj
# DATA u9imzmWQXMdjSxxaLjmIcG9kdEHcGp9KahV2UIa8OFUKasUew2k5p0rh2ejsNG2HX3L6cn1kO5wZWeA8OhDlURx2D9GAcBe6Vciw
# DATA PNwBIZFlhLPn+ZkMdnJJQm4jaAhPbTOOi4COsfe/1hpow6Z/RFtIOLL+vaM5+OZ3q5UzBBDKvEElVLOLqMwJqiWtuoJrLZ8sLOq/
# DATA FITdc8L5IOjCz+cF9GkkYMT56ksKH67NUNmoFQKuGY8ER2tz5Q3jMFSXoS2uiRk2gZWBKK4kFZdHSCcRO+DpAEIcj8Fkq6+PyEA5
# DATA hMecfVknWGBK7MCczlNw+AbhyA7aWJYlYXvLp93G6WWGjKKG+s6G7JM+TPZ9hYniazzpRIOMi2pZOyL0IHOEKQvAz/WQN70ZqCdy
# DATA DNhtFE948TprCB89lUONqUwJ0TBkiovgorP4ZtdGryRaMEjOkVF2FquoxIglooeibhXyVHXD5dkYfM6BkJXcyjQi+TV9348TgJBt
# DATA irJ/zBZp5g+bFsFappICIJBsztBY/ov0jpLvqrv2B5ct6s3KMNyoW04gVHI9ghx2s82w/ZIdLK/ap2ixlFS8x2cGPa7oBH0CPpj+
# DATA X52rGKZD3WIHuSK83mEV65wWCmkdqcPDuyC0TfegjzY384FrL6JA4iycNVs0JDPNMvhvFsHGcLBKwdvJ1UFkdACx3GzGOqAcD5xK
# DATA 8ntq5HHewPrposVS3GNyAhLtLFGolo2NKQUNO/jhCkPlZn2zwdJlvbXhmr/PqtjtMuDwBYWlEf7C+Pe1tAl4M3pbZtBx8CfGG7C+
# DATA EzvSQfQSQB0HiqexOPlDh0yk1FZ8vZJPD1cw1Yr1C8Q03V53PGWYd89jMH4/XFDaUBqS2JHVmrjEHFkOH2rieJKQLYZ3Yu4q1MF4
# DATA bEoZCmX5Cc43D7LXPc0PQDlU1pzsbU0jSTdcWQckm6ZO9JzIBThYbqEUK83moStpOVdgMb34qbWoXMxwQ4uLxRA9KZCKuQydYVT9
# DATA 0yLK0sW4NeFRsaDQLSipM+iejWboVOwwIeExuSAtCY7KUq4kepeCKV1abBr5RvGhyr+BP9UpIm7bjojWvYSbIKjmGFooCuobQlyb
# DATA 6NtlQHJ2mzajYSW8CYkh6ntwcwaOLkCszBYy1no7YJAo0vRapsjdI32fWsTklaw464yg96g7lteneaj9mYlFnk/6R2fous2kqLmI
# DATA KItvumba2p61aUzU5YiAm+GS7ioeGem1bYw8BLIKob89na+Z01lDzUSb4kQS9MrUYWbjfaQpFcE/HYcq92BTL2rpSnfcX4HwPCsU
# DATA PCIlKwOog9bFigarHAMMF3kMDPoHjUn+x4pFnjZQjdihrzXvGx7Zn6gRH6hv5zoUTS/v9jiGEg7tyUgNxGjYP6yBrH/tJsH/nR5D
# DATA 7KAgwT2TXYjLfNkJhafHJlH8bbR/0xqvdzFSvTrq1MgVkXu2cPD3Z8blO43lSMk9QcxaYMahBjie6WDUO3PjxeiWohCvtrZ683Zy
# DATA I8E/arTKIxR50b2gXAHaFPlKa0/XBpu3KvW+Tcmrtl88HKntsw6mW6DQqiNwRUVEIxIbWQkTCgpBvocavS9M3FcyyyYAmq9f/+zV
# DATA rwlY5EuM4/rqd+iX/ksQIkbuJN4c8BnE6xQFUg3QP1ZJuCimFSFWKa59kodxktFoTR2MKlUCUW/TInnyZPNBw2cdaxRfBC3ZFB2i
# DATA +g/Zqer26u2siiwsvvjina5t72I362LI6+5QqG7ga5+b6xbWSQi3ZDHI83HtJh+UcakvByUgzIDfepgxBC2j5bw8mz999Q/q9398
# DATA 9TWrgAHpn2DkwgC9MWCCX5vYiTpcHKlr30Dte03wOfNVA/+7hcT55eu/BHgFP7oj9C6mrw9PunK+y2ihvzXGq1+MwfkZzQhsTGq0
# DATA SVD0lQQC5LwBUvLUk5pjtgap0vCnI67GNyBQtc5WkYJ1K9NIw03x1UWYYXMUVbRAFiwCdFbLdJgLdb1V5IliaOQQ0tlE55wUeIKq
# DATA VPi7sT55NoPl8xi/1AR/2+p0eqPDTicTORtgc9nlLLXUtCwFw44RWNS09rVSy+i0dGA1abWgTRZEb9RTf3g0MoilsQrVLRNAlusY
# DATA 6af1GBcZnPSKjetJzWg8r+VUnOY6UezrMaa2ukmKA1s2XKctd1GvpOrC4ba4fEIts2WXxTRZoCy0+snulqXhgCCcbG5p2jtYtaN7
# DATA iKsmpev7VE3GAvldI6LLFzIcLeubeFVu15UF5nS5j3cEC8YPWyb1FDOsdXHilUebAZyt9Wlh0y1Oi38gdVHLHLI1HLnI2zVvtwPd
# DATA 13sJDmWiW5VBqrjKnM4CZ3jcsFMI4BgJO8X1JWKzJFRJBcXVjZSo330wd+bYY5iFLrpuH/iZJoEf+P7LT9YJkF8YTC75TLZ0+CwD
# DATA 2oSByICv8cfej0pmi7U4M5EQZTaZCztTTr3JZ1FTREkFJXUUFFHGhSMB49HhcDpwTmVHQ+8dIXTTIVo2Aqo/KuguggI0tBeksNi1
# DATA VDEhqimA91E0tjv3dzbW95Kf0MPOg0939O+t7Y+2Hz7c/rRO4YhtNXTdKRpHPazA1qp6dJribQdqcHk67E3jCD7U4J86v3m4ff/7
# DATA nY3PXE7aZQAivsO05vDS0pudKBZGymrmLUEtdakn+bAAs/1ucdjv6wh1oBwcTls3MzhT1cR20M6y08HV3+nA6u10Umu0XPSfDWcn
# DATA OOHwszto7G5+vLex86ie2OdPnjyWBnf0nv7UqIC6jht/o9NMyA60P63p+5bDu9EhL1mtmuSwDdv9/fyMuOvIRYM4yt0zdbCcbLzs
# DATA T4X23Ef/ocJqmue7z94OuM65Jo8zzbSP5au/tdy3uV8ZVjwwYIlaYs6xvkQwSImfxWhi4HP7u1dfIbLzH/wz+++kO/nxgdq147Nv
# DATA ro5V9d+d27fxr/rP+3vr1u337uh3/P699+7c+YNk9dsYgBlYdqsq/+B/zv++c21lVkxWDvrDlXz4IhmfqTNxeGvp+vXrO3m3p3Yb
# DATA Lg916QcsN4RkQbt7FAUUyfR4Mpo9O475uqn0DVXKEp8w+mKgn0HHBnsc6EVvqt8+y6d4IedHdS88Vjd4/Qg0WP8eFUtoeAM3O5VE
# DATA H2TAuuskE1OZonH6J9Spf0v5gPfOaasr+jNvZ/0etYHJlW4D3lQVjVXXb0XWDweqQ4nRLdN12txVzf1JdZov9urEBxdeRa05jKqq
# DATA Ygwm/f2e+tASDhtkhoPHL3uDWb+CJWnq6ktbRdxzlqbBKVBMe/1ho190p9OzWmgs6PYgfUQGsYnwQ1PFTvrgTUB88WiI4Z27FKHj
# DATA ROdvJi5Xy03iqW/w3xp1G08I6jnR+f5wPJvqj2Z4t0ZaN+nLaUFSo7+xuJa7Rm5D9KXDyWtwAcKrn+IZxqA/AYbwpHimhl9tB7Xk
# DATA 6xDcXdUxd3ygYlO++vEjxMe8CxsHt8sReYWhwAw88Wxn1sd928JOpz/sTzsdbhlJe0fP1UJIHYAdK72m+7dxi4S2OobujeLwWJ2f
# DATA 2lj0nMToBu/iwsjprB8lKPMasOPtE8zRKZiY4JMavMkZ/TyadJ/BYohaT3pj9ES969oxQG5vNJuKPaDG25StS07j/Wm1NBoJ6kFs
# DATA 601H126+11hV/7cGnR2Awy6kgYdmcy29WKTFO/nJaMq0rtAiAnLzoKntJlhwsrv7STKdDaFnsBkgRSo9wQZHDZxL/IUTSjPYmCju
# DATA qD/G0Ag8024uXodoBvjZ8kejyWl30st7y48nI7C8TOx0yq/qF3yzI3BBY2dDsy0wQBwg58Jt0ELaE7FBgdm1+09uO4MmgvIXkMSz
# DATA VTSEf9c8MxviOz5NCK8rxgWMVcfomSs8bFfYpuvGDTmOTuxJOxnuWuC0++n6TLVw0v8xAxqAxPLDXF1FJ0jTbHZ7TepOuyqVb3SM
# DATA mpAoTI3IVPM3NNs9Q2akizAsNCfidoJfswanzeL9uA9OqMPp8h4HEHAH6uXy6ekpOJCcLJtaKYKHrTEcWUf3r86QXFFoWFYTcG6t
# DATA 3RJAO7BTP97YY/XsWraAubBaKOEK2xGrB8YH1IC4dGAAW/CPIdstQ74d5JpQqYIXTrGu6WKLB4JWst2ep2XTLuaMCOLouG7d1Bou
# DATA oegq03NBtAMuKEveT/y889RPPvECFk63RpGWkboGTp7lJdZufCwLZZ1uScyW+lJaJ2NMRxxEVF1UpXYMscFdICezvrySgcbdvvm9
# DATA evLu6k345xb8c/sCk+kFey+5Ga9a6oYUDdEZstLZDwAG5k0MLubkqNsf5L0mnhiJtiK2ncikB2BkImpRpVc92aPFG1OBVQze731U
# DATA VJZhjtJXHpi7oIcEC4wTlfQweby9uwerAs0ufddIaJy63Z2MydfKaneEyAG/1JMagh4cqYU+dcKz58VsAJu4N23oGwtCKHpF1yEB
# DATA vPuxqr0xmx7GBEmlhfWLERDW7pQKazAkQy39IRy976yuNldXPc8LKqsx/TGoNuL+a6Y6TqtLpTytaIN5f3GObqFT1PzUDdvmzLaX
# DATA m6oa/UOhqBy+yCeKDy3AkLr441m3BzzdaNpFcWsLUF26/SEpMox9Ndz8nCOevNvx2kkqec2OClQQvstM1KjOBgPENK5N0v315R92
# DATA l3+8uvy9znL7/Fb91p0Llcdzvi7lT4nl7Y1yOqyP+lPk3ns2sk1C4+AtzEmuMqLXlQ4iPp0VnZPuGBkUuhMBg7J+f2/zBxuoMlA3
# DATA L3V3Aiuk9MHm7vqHDzceIB/WP1H3SXz9cPPR5h69zV+OQTkFbzc+e7y5Q29Hw84xxQC1RZionHbs2B7GhIuyrZs7IsPnw9HpUMsF
# DATA El3SEiGonACQpqoHzKxBamqrhNO4gwkILm81q3spIFtnOukeHfUPdRo5ravJvRZVAT++t7r63tr3vnfz3dvv3V793vfW9K0FU2EL
# DATA Ionm9W5ziOa/CbdCrd0Z3GALM4lgaP3sDHmzSM86sHqnHZ2MOpEOR/Q+zRqz8VjxwhbKTZdnbihb252djV1FfdVcPlj/HP58urHx
# DATA ffj7aHtr7xP48fnG+o68rJRNVKFqG03AWB2rT2yzyAipO4FNh1gA7aBFcApgRVIXbHpv23nXlGM8+CFbcpAfjgBFwiSU24DDhdCK
# DATA 24eR3NdLst2Wq9W+xgaZ1W3VA37l21udT7YfPoDyz4pE74G7qMF7QdsVzrUey5TNDQ6w0vNTS0csgSIVvaFRmB1nW0LA/DCfjNQB
# DATA 2h0WCfgL44ZlDBhJKhrJxsvj7qxAD4LDQwLLP1HPCVWQ8AZvOBdcWMzvt/xKzYZTo7nmG+PwOOOashRGk4+LuIcZToxJVGHATtUu
# DATA 0z5z4Z15iVyTa8QzYPOnbEePLQ06FGrXzV2LeJQczaYznKoh6NeKBK14rVxJXq9jS9Xqz6DZFWvoSQFmTxSmUDE0yY/V5N5V/PJU
# DATA XeupiSfds0TVOqSzoDtAsI6kGAPDr2lH9xnati45R/G5PbaabHqtl3iT58DQ9nW4wFo+g/YDfUop0pqlQfxa60JuKmK3vHZz+dba
# DATA 3s1bzXe/p/73wwD7JOWWPoTZ/BD8Z1V9TMKdb7uacDTNwIIJBh5hm0Afh93BLpzriGEF7CrGvgYrsRqe91kWoLOlQokGBt2mJ4oU
# DATA MqBqGju5SPrc63SnacCm7euv64T97Y+dyCui1/YR68bWwO9SGR9vJohpC2z1a5wqS5bVnL4YgGssjtroR6TtL467vdEpuM4Wohu2
# DATA mMuQ7zFIdg5Hg6bYC8xyodSVkaRI+iwME3Q+xXVhOL26dr4Gh9SabTVZLODjEzVxIHeqia5oSZ/t4GP9BlPKrnrJi8ImdeE2dNv0
# DATA 0cfj6Tv2ePcFLfDm1Pu6FDIipF5mfjSriMtptUTbtM2KIV2Ro4hGa0fNrUG31N0NdA3JXOB5aON3kbdRt31KAU+3bi7S5se6rUYe
# DATA 67Cqkk1lzyb1E1nVSc7Bh13SyVuJugi7KFAVBFMVb9nWKAmXsJTsyoh5gut3cH7KpdqWlxVWVR31XROPrIEwq0KcquEb1c/95bW2
# DATA v04qrw1rd+p3bsO9QVWXLTIx0gGdxLha3tdNimNQE8GKIJkxB/sKTW95AMPpSbEIXHfoNTs7CK9vdXOyGYM9jE/JNzHQzQx7eY97
# DATA 853kvpmaRDFFarFMUUSpzeCS/IXqw+lxTuWfoOQGT+AugJeBeRNwMHwhx/sjUaJ+Pughl+lc2ezGCcmKSzmQmure2vOyHjvAyk6u
# DATA tiGKDJ1OrXJIEn/R40JaBL3MwIgTuBr9FXHc/fs2Dj5eWg0oefT4XsfQX9fkCWXKlUkCtZ0tWw1O/9kQj6PzQo0srQRXtFE4cZQK
# DATA siBBqDmzeaKHOKLKXsgFBSeebWE0UxuJlm6W9WrS5KcDlda6475z9dZkUr3XUt0aSp/A4xLcN1DNvHJwtqzXDjp7ODQBWDLjhdY9
# DATA ykExZtUEEgHHqj6lhb/RkjrRGC1WCHVFTYtagx06Y6gfIpz8AWwt7cBToJwZ+UXQ76BmZ79N4UHqOJb2jB4dHRW5EJOv1pM1soJw
# DATA C9XAcHPH6gMqsaUlh/SISFN/iMyd+ULFuwcb8rhxNCT8RGiv+yk+uXGJnQ+4uDFH6GEBCa0IB+GKIDzJYlQVh5+NDzR8rrrMoSIa
# DATA Z+guSQP1y26CqJOJunf3R73Uc1AEm2WGzd3n1rRDX91Q5JQR1p+vJipv94MZKUtyZsWoavSRLBB/D9pgIiV7nqH5EOxCa7F2ZHdp
# DATA LPTdBR4yP3Y4pkDfcpwSt80Hiil+7h+FzoBAM0Ux78dKKROnaANE3W2aI3vyi3KvBc2LF7qBRfAdFITeOSinWKaBPgIONDzbNy1T
# DATA zRrX4Zw719S7lRduk9pw4VAMTKLR9hhw0MqS0euPLDJn0/FsWhbBuUyfTNYwpskoDYA5OABdsirnYATWNFAad9KmbUUqV3RtNHih
# DATA FX8mLQONELx1wTiJaEGuEc3qiY9C0j8S+WWn0Gh4eFYTX9VZAOVni4hUVb/UDT4BPcEZXGScAdAueUXj8Fg1qCaIrGgaL6cW2EpQ
# DATA /+lNx1g7SM5XJHNOJNC/C3MbAki+/2R3r7P+eLOzt/39jS0grjs6VDnaQJF6ODEhiLWIuOUU9Wh954cfrm91nuxu7GytP0Lxi5aZ
# DATA dnuKeVIlGJMeEV7VsPHx4h6v7+5+ur3zQBans0CbxOAYowJ+NEcGcGjmzMC2rGBSsy1YPKF/yjtd09R2wVp5PF+BJwCn+g4VROcC
# DATA Xv0L9Eq2ArDowdVnVmKZsgDGiT2e99O+x2nIywgsQ8v/tFraWJtydLBAy/hQ+dl8MTBlp/T2RoX7Bcrpybj29tBPWh6boO/dYhFj
# DATA +/Do7RT9HwvEvTppKgtmFvYty6qPKayjwjV03D0DRW1dinZd7UtkcPillXdqw2V9J1N3C7iW+Vpf8j1xZ5d4PPGirtskeP8QdMIU
# DATA JvkvJ/alurToRKbIbOGzV1ACHErCgyNNf69/dJQj/hvdCO5ipSM1ZnCWKI7XO43Rwp0P2/OUm4Lbgsc+1YOvXuqf0lmnGe2uwFfX
# DATA ely3G65jo7a2ridgwFFqeI3F4aKyTfY2uM9QgANB3sXQX8k8M223hVr2qHUoTKJpWNOL0gNaIn7bY5l2REqth0HDH+oNLlSMG970
# DATA V+6FFuqBXumIGYVmcm6ZjAvgDru9M/VS3WDRY3W2f11PyHUKzDXTmBWQXMt2KazKoWJPKOucbCCoU8f2tODqqfnZRSqbiMIbippN
# DATA ZIPCuKgimkbxb2MumTOZyppHwx5PctWCZ8dTozeXJ6K6rxPz3Eh2UPOR2GlwPXJ6k7OOYnp8d4j0gZo99d64GZJinshguHVc4ADj
# DATA LXOmCCv0mYw60/vStBiV+dNjtUmgaR/gSk9UBjjmUL9wBgJrv1n3YYEOyvsLHmqiMcx9gGCepcMgwm6jUJQnXL+gYcQnG8YIcTd4
# DATA 3uVFDYkB6EApHhaTifZdrcaOkMVyum4hMKtprTWpjcBbRi91peZWHgdVwjzQZrUUOSiGaZm7NuO1fSdZt7ZJoF9R/O9gpI5bljEl
# DATA BumFLNDRkBhQUIaHfYAvR3z35EAxqL3BGd0BG9GKHIfvNx/i+DDra68+vfhz1eFVvpXvc39Jmg3O1H1Y35Mc9t/Y7PPpyI5HFC0A
# DATA lrrRgqRtfSaEfaJ4qIs3XRdt90xl4TGTuflHt77tq2NIHSum20h29Hnt4G7F1l7JIak7wHu8HT0umReOHI/i9I4ccCwM5SOOqio9
# DATA DXc/Wb/57p3dJ4920a6FQrKxG0SjOO6qj7WxB3l7nL/s9Z/B9kQxT4KHx5jiearnp8OU1EHIAaM8Xtzcng1GB7X0BpP+LHPPUKLI
# DATA PT7FeJiu8xK63oajTp6MMpF5T8m0WZuThl5CAnvq+HMx96DrTlBmTeqvu4kYbpQrFVj1TL0G7TuzXnxOKc6Ptumoh5sqjfq2X8mt
# DATA PXRLRn4IDGpT37f8biS5IDvRPCW1uFephWoiycGiFeDVZRmuLtpbHi3n1KB11bC31tQNPVYJcmmhv7m0/dKyQ1uY+FzWHMWeLBNS
# DATA XMxHO9aSM1QTlPuDBxn0TWiZb0JVubWHdtQ5G1baGkrJ3TsgvHp3dVXwD9rR2g52M1n7f3/6v70LdoB03zQ6xcidzoTYYZ/Wub6l
# DATA 81w+L3kXEX6haD78b3a3tx4gLnfpVYUIztVuHOatITIYDIS4SuQvQW5DVnoNoeYSBACrV9wwQL6qIlrsDqWqzcrdWNf++Xl7hv/5
# DATA IV2+ff/P99beu/2u6/+5trZ2+71/8f/8/fp/bp8Ok9FQMdNThIjq5cmzWXfSS1BfcTd5nudj9HKCDabOEIRHQLuUM2sD9UJtSEge
# DATA 9QTFGx6HQxMunPyGIBaMX6baisORfuiPOVjim3uGHg/yl/ZhNu0PzNO0a3w9beQg40ean4yBVCwt7YGJYaLDU4KcmMD0cLTSpZ3t
# DATA 7T0tqScUWZNuGXH5DM5ItvRg46P1Jw/3Otufbm3sdDhnujIaT22mdOnJ1qZXYoFEqcd/yypoaFytbOn+9tbezvbDzuOdbYAmdEub
# DATA HZ2uyMiEjZ5fIkzRZAQt3t3c27hqKQUx7Pcfbm5s7V25KYM+uQQ+Wv+sAwV0Pvx8b2MXjCKto4z5CO8VC41D2Nnb+AzHN033nwz7
# DATA 0/bSA8HNWaE/Ln2WZuGcLiGiamuYT09Hk+fAHzTYIqgHoRImepyXKCBR60TxMn1UYHO6pX2OC9legjOzpS6MENJwaeNlfrgLZoct
# DATA syd5PyZVC2cFW6Vot8a4XSKTSmwmnFQtxfMs7W8SQHB76dMunHUfnkUapsZCT+nGR5ufwejs25HYgpFAX8f2UwgyPICoJfqVOkwP
# DATA YEafDiVTTGgNPRpEkwJ2UNFK9dSvP34MNXkV3ceZLVK7QLhJR+n+uc154baF1kOyd/9xvCHsj8vJSG1hG2SVfDfCsGLoVeZgsJJx
# DATA RCwcGfIe7IIG1IyLOOyOwYa1Qzw3vayIW0u1478yqpm+pfAKdLxbjKmpoZGN/rjjpMTQbH0TFm7JdSmBm3X/5SBHCJ7VBLHk8UO/
# DATA 6OCCOewWU/f1DGO/4g3Kv61JBMT1hJMdssvv5mMoR43fMJ9KU6PUUb8CU0h1ZSbYo5paUGaqQowDPUGH6o7SN5LTdU/6AzQF7o/v
# DATA oBdj2kxJ7W+hQPvjVNZ5pDYC6eX70LZzpPEXyfn5UoKxypm3hGe8BAHXCGKq49FI852KpRxNwIZqeW1V3UNAi3uG6208vaty9Q9P
# DATA xpQ1V9ehZe399aOZej1WNx5O8uJOdaKLC90ieKYG9ftHePe/Phhd5xrV23Mah4ukgHWRnGPvL+z33mQ0luUdke9wSR/11+peqtLU
# DATA /4Co6ImjWLM4tLXJbJBrZZxQKMEmSodHU/J9IfdjzEBIbjm8wPnQu9NdxrqkBk0lOv5hdIKyYovULUhk9FfzDgE9aLlcd0jWqxj5
# DATA OFFlU3EaRqc7LOiiCP4iR2kvR0uIcFk9JQDjWMNxC9IKTUG4g0Nmbne6O8uH+O8R/psyoRL1Z2GOirQcpupQXRZP+8Pe6LQGLrD8
# DATA 21gLriM96pleq1aSNfLhYAQG/GgtqHp1P58o1hAJBvCR4E+eMLlMDifqOp1zxGsalzeefkwanUIK7PkGa+Bq60BQFTVsW6NkdAp2
# DATA e8RL90EtjccySHTVOUF6Z32yF4r49QHFDcC9GpZQKw6jO0Er1T96Wtyw+189PD0HuQwOgrrAqvMC5DqNR4qr3Hy4ubVRGsExNjQF
# DATA DrY36CmuDAYhnDtmLPYQKyhmNCk8aZ6M1WUet2xC4U94oFDHArp0jRFBtAT1qNOCNkaiQy41JHpo2aKvuZhhEIkhIVs8QfFNZxUd
# DATA JCoInzvM4d1NjgbdZ4U+mu8qgvdUOMJTuWqCc7hzzPzThM6J6eE46eGV4l/byoiCyrKycBMTQUFnQNp7cyYrhaWRfhf9My/S+PaJ
# DATA TpSsVI3S1WrkMYKfa++eUBs0sZHYrsyisDESgMEZUys06K6yrpLcxk5+NCP38oTTa9eIXh1vb6NJF22o9E2ucfIcbk9jEI63sCqy
# DATA lkKvVMUStdIGrsXlGMath1N31LP4dFC2h08HtVGfiXUzX43Zk2kgjYSTwjjy2jQW3xZhZQZnzg4cFWQLz4HwTD5PlaOScbBLm0IH
# DATA dEQ0RIrt3QGEiRqijHTmBRtGvhpZ9u+u1s9tnos0iAesAf4nomiHD5T3kne45HfU7VhtoKcmDjg2lEPYySZy21tXuKDWkxtVXYQz
# DATA R9EF2Wpt2dEfTh23VJsEnu68++6td6tWsLakoOuVMJxULQe7LpRWNE6P++okSNU71wtavSiN1kuDEdj06fe07oPP7PzhJUGzv0hu
# DATA IMS1TP3pzFQfriFKlbpi5uppTnr0uvzDZHW0evNm1fg8GYK5d/Lko08TMY+6XOleQhXpOJBC1J1Puwy2ohNRM/zzC942djubuzsb
# DATA H9d0Lt1W7I18WdJhP1/YxzfoJzuB2Y6gjhCunhQL0x8EsjVxOg3tMvqItZteuMyyMmra/czVfLveNCpPoe6+eU1sYuRn09oHTUUa
# DATA sg/2V5e/1z5fq797wRu6zl3KKqk8DAo3C0HqZ8MTvuiTvriIEWsmPbQVPe9UOomoxPpl6J4XrQDOTLUFCas6xfj1OqxUTKCSluaG
# DATA kAML5EKdvZ2KOLCQLVbEh7ZsxKJ1seskrgU+MRZBY3caGDaucqd+Az0o7UXcSsFbGbw439KcS0R6Fq6aQKxwT6/TeXfFc8yIa+Eu
# DATA cDJ6kTsH2FVPEwaRbVoSUSGE0YwA2x+gCy28ykLtKBgI0Dd4uqmNzfGQHcfOVsw1NkeqNXagUhY5YlE8ycNE2cLj4/8/p6XpaPwE
# DATA MfOpLmAdPadV58D/aAeq/w0PtffhTLvEURsfpHlHrdCiq4MPwXccr9Knvjj9PlXz1JNi81tHhP0Yp4I1ETU4MLvLR+vLHzWaK+13
# DATA Mi3ErtmTVJ2tdfuUfZD5R6s/K9jKuWMUDk7l0euvJE0dsLL9tbaHawT0iRgLm+lai2kLXPCJgpx0x4TZRMXcbGvv3jpYMWEOb/cv
# DATA 3puDfDAC8/npSDVkND1G83uU0kiTf0VzY1oLprUW4lDd+40jQIT8OgfHjdp+5GBri5HRUfzkYQfqztR6+afTEZ6Fw7PUHEXq30yg
# DATA LqKaSG7cuYcvdoPPIu6FG/t2zununbTsnqmdj76xg9f02+mHWVlx5pD6F3An87irsPiSoZrLfbi+3KjSk9d5sy9Q9R7skubSpVvk
# DATA jTFo2NTIXVyWKLFSwejT4H5eZyNG2LDqds+cTJaJu3u2dMmJtItxoShAerl77FZklJkDG+Td4WzcGWPYUkKU1AaTrnhDfTPBwGWg
# DATA JXKiJGmVjaWOwASNBiufSMA0LSoO7SN9IHGLMFcThnl6fCGQPkzcaoT2uDEBW+gip+BPzDEUGUmJ2hUORIgl17KlNQbe4c3jDAEe
# DATA t0bTj8DiI2LSHcB2MCARnvcPt75fg3rMWT+HQAdDwEyWGgXTzgsJz4E8lnGQtCODuwOEdBM7mbKFplXMbIDqM9ixTtMNu6F9lWph
# DATA bejdIJtE7g5OIWZsfrD3WZbFq/WLcHioB5s77pjGCyE/bK+gWsCNOSXBcOkXSKWgZ2vyLTNXrvlFll16XvHklZMTm2HerjC03l5F
# DATA cFXaq+Tm7jXI2bDBBo+cA/EAJ1gBhy/Z3nr4uR/AxD5vfQjhRhz6VLFvfGDTqrgnk4OYYJk3L+TBXYsnC/wzHNWyav67dMbFVkii
# DATA K3/R1RHBLltsRXjETqAjG867Rq7gDo4uu5ZD0mzh6u/LlWjgcb0W8ETh1aKHNq3qtjw9Wv6uBbzkxXV43B/0JrxoeP1Vniz2SJYn
# DATA SMiOcRPYQ1RXY3H89NopcPtMqH60uVXnt4PcA2cHRtKGcyP4KkGIuZIMgOiMMVWZG4czqntqINXF4MyZ1iIyr6Yz+kTFljXc0H3B
# DATA IGIOOYqUi6/aRyPgkfXFvODDO1LnJDdunfjsTLZO4bMHipHxkWVRSsEgTiVaAMIauYwCwJz+VgXgxHFwm4Ua0FpswYFBYXzB8Z5y
# DATA iCmaH64Q3k6u3VfW7tz67m0LDwDZAnbfp2XQuHG3PykwOHIRg9cVmPIM0lPXmCxDdKILlyXD9VARC6xEgcFBKmWKeY7+qb70lUCW
# DATA AOLHAcAKIJYMpmXuhrUlu6/RAcR86GDXO2A108KfzhaXcD0UyhshexZZFaIXvsGUesWLAo0NiPWvwe9JB4JV2fWKynnzvqpaYvQH
# DATA qhtqJbKlVpEsL2NuCp/I0A2nFA4AVHnO8sNNLRrRsJxxsCotjkXmDLK3yJcEe+moIEQcb6xxB9uHQiR4DBZr6ph/aREFlqIjObYz
# DATA g2o07R4edxiHUvQIxbMw51cZ3x0qjkuvHOFw7XC9aNmXxVUw6T6hmbX3LarZav3OzYvUb3b1suNu6zzepL+FCSfhyiH6yVKxK2RV
# DATA kKofXCutCWSJwDsLEqOnnWpaozhOQ27OyOwcEkclOFSNWbUnw77xVwmcjPVUcQO0g1CvKWVgBJZf6gNdJisRqSASOMjMKSnJt/Bd
# DATA DWzv1VFVSE8t3QiSSS3eQN2gGpzzWDxuk1sI+wOP+82biOe0n3q+Agfd4vjpkA2FkuV89nSIaEEOLYWFSMWAiA4xVYE/AcjS/DBJ
# DATA zWI1aaBflAIkA1kk9iP1JTqw4CQMt5qWKW//3abG+nMWBCKVoEYCPABYeMjZbdHqE9EySgT/6kQgyCj6L9mwdzwbHk5n5DZ8eNyd
# DATA FK307h/+5N77tSz1SgMVyzQvxmAHibWq4qEMLxXUkiP4NJqoOzdVsM+qYTKGTcKusJ7E3/XcjPY7KYeTiV4OS/7DDM60fYfxFf8V
# DATA SjEIYwae/53zvGj50ODRBHiuLsSJgg7dgzAXKNTQ70zBGb5nMEV+V/g3zdJl4i0V3uiWxF1ypbFdI51zhk6pa8OgWOGPuFP4tyXd
# DATA 1GzcVS21q/h7ncmX4/BqqyMTJERR9H0D0KhtM0XaX9OkcHZ02tFuAYjqYSIcm+bSW7AD81vgtxQ1ctiADCkB/b7ceAH/Q8F50KNy
# DATA GZ7ZiVq3Gf4uw3UXSDi1Tm2xaWlStDTFtBqsUANJx4aVOjXs5TCKokd0ZTruo3UefL2HX3lxNV14PBwPTNaGFUidIpEOZH0HdJEy
# DATA O36T2SAJzjtm3XdK9KHnKH0ruVkhHDd91rcXp8QsXuCanuCKwxDmmQ6eaiNo76jxMPmImXHQ2XQ18dPEnCR0PAAKCpJeFCGbzmbs
# DATA 1+5ggvHhvI3mtRO3WdQO9R49w0zo4tMJjNoEZ0mfizgxwWUed4xm0SXH1x33yeir+c0xv1NFB58rNt4WHmNuza51Uke1FUGqkC/2
# DATA UUfVhH08I4t/w0yYygFtEw8cAbJuCg6d2uK4pgBQT0C4z6IVAWAsM/qGOfZd4zRyDU+KuRHgNvTHJXprvXJTukNA8VE3zD7hxOFl
# DATA XTcoZd3JYzQt0CE3ZJBhbR9BNw4neYBULBl/MgtBAE0N1MjGE+9b2wlHYjHOyK3AM5PQuYVpBsyeLXCeJlUEz4BxTpw+OKI5OT0O
# DATA 4FeNqqLQQzqRRgg3rUSRdSQhSCoDufOcJaxnyoK8keI+2omyPsRi72C1xBsySaKlxFMBMGCKuZFbCOq9axs0IrSbdClaZi1WaFq5
# DATA /fH0KGHM3OVu2shADLyXxSbCZtKOvyTd+b2NW+kSkFNsYpLhOUEX7+JQ8SRa0LIUtjI+dC5lQkfqu6CrZbIBBhPDkbe8PPEiaWML
# DATA feoIA2Pt6ncyegEwBkbyS9gp4gXYL/qXXumyWwejGH3xHRMWWcsVcIrDBlsAbYWDN8scwYsLnGzbaiQ0/WmJ6tzEYB2h3hZaX+PJ
# DATA wtMwlO9gFbUDxWr7rdNBJtXFse6QHNM7pBgAGokj04pYeOqkELIdAzJlLCfHB5I5ui0OaA7Ni2bJvBGvzbNSzLJKhg+n2AQrYeNw
# DATA tlwRy9r0WDM2kG9FhyXs9QW8YhrK0cJpYo9ZbzG5zttiORkOs8+wWHGbCefc4wAcGD9673BMuwLRyANDUUP9dbNaiesmvJjlQQzL
# DATA yps8v4d2+qwPcpYthHHlTR05OMfmTlNZTF85Z1rfDuZL/tS4Pv6RueF8l5kch2CFU+PbePkCVBccjhZox7a/lpaYx5UYoqRz5QxH
# DATA 6SWMVeaWFi4ptkbjlRU3agnXrO5wKxiERRakP6+1wBKMTX1ihmBl9mpXXMKe5VxkDdNor8xfykazQv3VUGmFfywOusPSI1GfmXVx
# DATA FC5wni5pryw/Gpo4dYKbAlcUVOno3YwSGO49rGubjMZ9POYAhaIBYjWEZqrho0Zta/RkJB8wW1AHT1AqlyUtcON2p5N80D1bdoxG
# DATA l8FotAFIpSmZBjVcsD5pE5pwI4wJ8zyLHzCN1Aae5QZHjFDgoxXwz1p/bENLgqAqbaTIDagH1AuOOST8OLBQikn1ykyTbGl4BdHt
# DATA ABMqcLNRt4rbaNEwhp8ohKIUIu5lgxxLs3nDgrOgesuq1SOelvP++KIB/pVLYfRgh6Rj8npye/V7d2SXDeN2lBpkkadDgybyeFQw
# DATA okgBwhZVUbJ8VI0o4rZLEtoQTcEfMEXV7nioCtpmD0j8pMIjtvZBE51if8LwAlmAWmA9idSsXyThAaCKtx61t2/fYlfahOXpyfXJ
# DATA 4fJhVxWhuuuVtqySX3coN+hrFW1+0Z30uzgbtbnuvGqZcFN5XC4Stz1VZ9ZRejhlqoOxZlj9T1EoK3uiZipsPobq7Ni1BLtIX6d5
# DATA ueuP/k3cIR/gpJUy+gDQpux8rY56Qx0R2q/SDlhkcdwmgekYue/K7eS0sNXypsOJ3SOrdTehPwiOrqUfNSDD/SVPZ2yIU1Do0Fs0
# DATA wH1fHYr7VAhuoZBzrWhp5IAFm6iT7gTOUTBUJ/qBpz2eC2aNNWFl+VKq4lgN8iGBExzkBjk2vcT14kixC1AlnY1VekRqj1qG2kd1
# DATA 2A/IFxxwvgkJpaOzEBGZhHUSjiq3BL5nIoQjZCu5TrosCkA7JT5zUqanPc4HY0eP7VjCWIWKbj2nLxN21Oi7q0CLAq49HX4DiGtA
# DATA DCBxsMquV2OWqcagdoM6Fy3gEqhmTmlZbOPwVJUM84L3YGrsAnMcrVMYOTncaCmTt7T0rz2gOsmkDkaHBp6AAeOODofTAen11ccO
# DATA W6Lq+uFdGlpsmaQmqElok2rSsGHq/Z2N9T1th7rz4NOdeTaqoEW5o7Uori+EZ1Nq6/99G5S61r2XtSyFIQMoYj1y0gwR56lxhDMo
# DATA zW7pPYxXZ+Mzm/wM7MfiyAsA5gAqSmfY4jK+DnllaA+MwjUg0m+jmuEruG+WY9iwk5HeOMK7umhiTX3w8zJExrui1DVXFGtxpePu
# DATA Dcgo+S511TBeMTRkiuKTD1Ytpn5rUXA1e6drrV7FCEubAFdZX11ZrbdUof6QcjYhfDXaxaXgk399vYyF3CUk8qxV3RpJe8NQCh+y
# DATA GXetx8bzviK2oZGlg/zTqVdf3uHW789xFg5a2X7yTbjuJizJ2Q+6Ngq1DqYLsFKpbe0sauaAmes2rsTi+mN/sfZ8+wqJHO8bo1TL
# DATA RqxVeOx8mrd4qhdQxRqpGsjKtfCGg1g+kOWDGWlF2dHvr8qS8Xa9KgvrtRNS6oUhxq5GnrklKF4qc+4c1lICjz2cDpAy9wuNubas
# DATA GDoULs6HlRXMmcD5S9OrbFQp9wKb6AbINp/nZ0VNnpCxE6PUtzTSza6qfris7lUQn8Wt3PpJqRbU5snq6l6DomFVbNiFyQmK0ZYi
# DATA 0VIYO70kVIUMAtRAUGR9o6/hU2Nja3tja6+emKe9jUeP9z43LzY+29zdq4o/Uk4qaQN4ilmaQEXuyVHa2NYQIptBWNfxd1wKyliD
# DATA AG+nnYvlEV43YBgko6cDwO58fhHgMwmQ1gpMit8DcpOqEjj+ACwC7yEOrk6lLoKSB5gRyFZ7nyR3PQdKh3hkmlU/HiOWSjEkbZhI
# DATA L4KkMUR+0R/Nik7ELyJ63ZLwCSjejacyg4OiRXYYcZYHIjLIystUVkL5xTkdzbLzaUkABlmssuAYdD+3ElROx1rjaandIdMGXrGM
# DATA 1tILAsMIq3vcCYtlSrRdFuVxeg2iuICb9QzRaE+3XABepwtvCOAJZBx1MIEsoJ5E/ZGADrcDPQkW44IblEMHLrAbBADICP3TzskR
# DATA myLMe0Bb0mnPYmiF7dNGqxRExCpBA1gdH57AWZ++VMQvLY4m5BThwwBExh4XRqeDRhIdd8cGPOQ5q3ubRg1p7UaaicTPcrdm022V
# DATA +mxXb1Ms24s4jhcyWM42dIeGVdHO/mtH5MH+ZmzJHUOgaeE+82wWsmjVXqJ2sGfDJCUz42wBpK+92cmYNZuZP58kdjUC1qvwQ2FK
# DATA Mod5E7aQ4J+lLX4EuyFgo7wVLlioQP7iiiaMpgOBZRvoVBhDGOMNVhkzb2GOs1qbLpA3ZBP9W4kcNL1gGNxXLthS3GhfBaG6v490
# DATA s7yDlReCeRMeoeuLrriSrBIezQnNhVG4rhSfC797sZ4IAdsJUIWsKXUa1x33X3G8iE6iZVIpU6veMtE+lG2ByfkyG6JTPjg107rw
# DATA dDAPKChEV6r+VFRioNvaFc1e5korkyChXB6T8V4Yt2t1buZlTVbj8a9sUch8V5Wmbut+QyBSVzxxf4hqjiBDVQWByK5s2BwXRh27
# DATA i9LGAnhhqC0N6d4yExoKapA7ojDKyCKVOQE6gGbAwDfLo02lO8yyeVESIu2SK1FGJaWbkHQJptDxluFzWaYAS4gdfSzbF3bJb4u3
# DATA DSS+huNF67XERKEmx9QFKoMbsLsheZ+6PjzhHGIisgt12+B4D1C+SlHpPCHafEHaWxGmRURZenk3nAtDyT0h9NfI3tAq0B07Rmbb
# DATA X217Qd4cXwbktLAmPMZWTYFWDxBfMroefoyJ5apXrEd5LbpP5bU0jrXsq/4gbsJR/yU4KKkWL9OkCkCeF6N+r0D11AqqrCfq5C8U
# DATA uZ2MChspYFI0SoUJ38IFX1d7afHDldsG4yEUno7OdFGlp6Pk9NB1oKAyvHapDmRwtLgiMLKSiHmI29TuE7wF8KcG6KIWW8B8AGr5
# DATA 1JFObnVH4HNtb4tm06FQzR5CwX4wmLLBPnKFaSabhTp2UYfnbKA4kbyUVMgnoSaAuKBnlaAPRrjhH3hCwoHOUg6lYsFqJaFrLkJ7
# DATA tXnslcOsycKqFb5ilCChRPkuR1X2hASu1XY97pRWgW0YTW8ta9/sThtdcsg1ewtNRAIIVr67wlFYF1nmwYguegS8vcVeGaGdtrg/
# DATA W2+ls/NRFcvGutRfKNqQcslotoCGooT80E3tbdMdT3pBTL7n4FCxTJE/Lbv4eWtHBl8KDhVTxAKBfTmW77z4rzB/31Ds17nxX9dW
# DATA b95Z9eO/rt587/a/xH/9Nv7zg7Lq52J6ufish3AzL6LRWjl8vXmcngwuGbe1njyeTfLHgLdSEsY1P1THbhEN3XpmXkPQbLVn7q/v
# DATA rT/c/rjzeH3vE30kW9m21fGmZm901BHdHYyekVEi2J7pMnSw0ZscaVQGHH20vrX50cbuno1ICpav+Al0sg/X6e0deoVOgjpG6Z3b
# DATA YTxTCMkhSkc97ubWxyaP+u5+0Bnv3I40zqR6sPEYh+G7S7t7qkWdrfVHaBnaMCFwiDIu/ZvtJztb6w8jCZZF/DhOjOxxpCiyc9zZ
# DATA uL+x+XjPJLAlHXQPn8/GXMj2wwed3b0nH4I+Lb13rTfCRYYL6P178G8y6A6fta7nw+vv3wPAd8SMKfJp6zpCMqq36DX2PjtF3Fuh
# DATA x3tj/QbYaGsye29l/P69FSweXB42H2xs7W1+tLmxQ/40h6OTcR9IP0JpaRwthNG6/d7F0x+qpfHJxmeRtEeIwX7nNqXZ2/7+xlZp
# DATA qls3KdXGZ3sbW7ub21u7qFJpQKvQBeawKPDvj+hP8eIZ/p2+nPJrZKDSxktOf5ofqK3aP1KnYnqhVv/hoKvukrtqsOnqZW9hRqha
# DATA aJ+rTgjb50P2zYXrq4bqYzGXaU364Mnjh5v3YSFC1PjO9zc+dxQIcWA+F5SP2w4jQQigzagaTUgeCK/v4Gwa2JUwMGIU7tPzB1sA
# DATA /68jAACZu6pJpDFmfKHnD3Lxdic/nKH/BMe9D01DgnHc3PrB+sPNBziK6g6ElBXz6OFBEuehV3rgEjZabObE2gBMCMa4VE9r38WL
# DATA f/r0KfpR4YeKhj3Z2l3/aKOzvru7sYckOM0cLG1J6GV4NGC/45DacLkjjNNrGl1TI2EYkG2Aw3jXB6YCP/AYUN768g81Vp752Wng
# DATA Rv/eu4iX151MozBa8AEG4Zx8WBqN9IJc5yZTAWzWSKOZvWbUPmiqo/Yn48nwJ93Zy58MZ4OfKHqxv6aa9ZPBeIo/MpXoaaNxI/uA
# DATA W4XRHjdD3vmIW+FCj2fGr6+YHR31X6rle5pDgBK++VoilF1hRiMYpZ3eCFnSS687Z1p57b2f3Hz31gJb4MH2o/XNrVggKEPMsMTG
# DATA BOIij3F+1GzRZu/3hl31qPd+tzjs99UzD1QZZOBldqhuntyjEpOPYx9TdzWiSwW+o1oS8mi6s3ahv+AqUUedlN6X+6LBYENaS7p1
# DATA iI1GmmXZZQc+SqNB6BfgIDvWW28BYF8vcrggmZIaaqUdjyYLrGtCb7DL+p874D4Mh7pwd6eKbMIHUDpOif2Fd/0DNZQF3thBcPvy
# DATA 9urqnCMbB2j380cPN7e+75qcxvHwq7Hr51QmJ2V9675ir7d33Epro4IsM+E+jBiNJMMvrzJqb1eJ9F+F4L/IaH26s4kmUCVdsOPW
# DATA EuMmDFILNFt589HExmxt73VUxo37qh2fX7ohqKq/eiiBhVuoynvycH0Hrzul0QA6pMEgioI+Clh3LGiHpD1WhBlsbrO12a3zhtzi
# DATA 7SyIdGz3clws2DnpPs9tDAYbMgKx7N5912m2/Vm+rZCi2VoDsoaVYl9FVbbDsTF0W0j9hkaUDinqUzo0KBZunp49M7xJqWENDqzQ
# DATA QLndDi1o1Da3s407nqMGU1PVl85Rr0U1BpJc25GIlXZZ5AeuJBL+wWyfUO1U0Y5K4S6opygWsPRCcwel0vSp0g3Nrgq5A3gB+LE0
# DATA yjeOsNOhSNgtb3T0QTMCez47LHS8BJ8/3NxaVyQIPsb0dB0RgwOry0Q0DMW75d2TCOKz8V6kFAvGxNCgy4J42Veua6J9Py/ahU/X
# DATA UL7zcPPR5l4Y34JbWxbhons0zSdzexeLg4H25rbN/eGo7nVBPp+AF0pnSKDQNazV5DJPlMk8mjwVzBX2//4n61sfbzwIQ2uUuNc6
# DATA JKbpLWITrttRVWtm4JphBpqu76arORXKu/iCrt7uS9X0g4izXrzhfSR2S4Noj8jG7q81PYRYHS3D1gEXQCzc0J2Yy24lVYhSQawp
# DATA xrpWugZrQcsVOamyoA6XYaZoim3jLu2pG9CcSGj6t3L8VcQbEvVm852MSujz5bR6c5dHqIyTW9gdb/ElcpzSPgvOzegpznMCUjYt
# DATA k6/FxHvj7hmkgdOKsNCEyN9x0Q1k+dUBmxa51xNl4zIfbe7ubm59HN7uneYyIllLt9sXNVpolKcTQtx3YWo0OHiqqwWpHzwHRxxW
# DATA JPEoGAVby1k4gQvCT2E38QNi0fBbOP/mnHJaEuCMyQP1V6Liq+ST7gCDA0Md+wKc22D3M9ARgJ2gIhQUVGSjWeP8vC/T/EV3kGYV
# DATA kLm2mAbgPdaxqPsj/EwguugV5iVruEF91Gn7FroO5xv3hXvRgeb7dXsRUseTGmQkeF7K9hbaMumCWQkUbGRfUtAdF1fvng2n3ZdR
# DATA KbU6h9UwXl5gHWljRDKGgrHuacZQEM4WXnRvSsaLmS5SGkDBJaJJkuxjjB7cFfmUmatroKUpDo/zk6424y5I+IurCRLt6+9t38/Q
# DATA /eptrIVGSrNQo9OC1RX73IZ2SU8gqQCOdoT78A1l+46u8opNiiiMVPl4t1bVuHg5YRu9wVZveKz7PXQsA4UemdsbS38EQgQfYRz/
# DATA 4NQK69iHwtquwNkq/6SQVafFZObJSkhj9WlxrVcnKLG8eD38tkFiaIPIrd/DYj/pvuyfzE7KQmzIeBpeKA0ecC7JqO10gSDHrJnh
# DATA XFsFe52aN6q37qxm7Sy7ArGRrtUMs4ijR9NUBXDOvvdmEcDnW3qdkie4XqhWg36ZFmIGx/V70EMwPVhurkc48SvCkYighKKuRKRf
# DATA cxEVdQ/Vy8ah4r+gKnAaHOpKuX+i+1yZXSjp05erqyjg1u3gVcKPPvHO5oDlXH6ANGzi+TnJ9y8unOZoxh57KXReqMDOFuXpqeiO
# DATA Ijz3Nz7ZfvhgY6cDuKcbn+15LaGRA9eOmjeurlA4xegX1Aqt3qKlCIN6e/V2/FOUepyn3YPRbGp08vi0Iiq4aPQxdE+OJhG8TBeS
# DATA dO5s/Nsn6nL5QHGqH2/sWvbRgcYpeHV6iAlgcAbI1qgORX7Z+Jqa5eu+0feRoad2xWWrhZykTbBlwk26kS7UG2C31bw9fLgJSsRQ
# DATA kW8oaJsIQqmiyOP1dQTMc0XCmoaqaaJGpnYV50N2IU8h7zZBjJ7az20rDkNTPzqMUH8Z2ELAgDX1FrDcutgidTRb0XCTVEw9+ePZ
# DATA aMoWtJkhDcGmsW7puYA9rKBLjEosSaymUhwrh9eK0abOJxuuqTorBPVY0fk8O6kqsDr/Ffi4nY0toAuSjYutHZo+tOMy467GQk3R
# DATA VMuv6TXwf6yf5mmWPJW3TAyCBJekCYfL00TUV9/f2v50iyir5qzcxov1Vuzr4ttm6RnV6dnwUArChKyrFZF1LSaj+NbE34HkAgVJ
# DATA 0KWYwCEq364S2kivWmLZA6HNJaTZn+7IzjquJhuf3X/4jYu5WfQDLiolwm4W/lK38ULifzoazIpjF9Gparm4GghPtuyLoszcBTJo
# DATA ng6iBT3H7INXe02Y+rPdRz4s1GnUQVOLFkeCAIrWAfQfjrdX5GpFddWUF61aWgcC30wzHRYqC26w3A6V4aR/yEMrG1OyCmD3jSZd
# DATA jCSPO0AYhwrzRxz2ZUDIBQvTBvxzWx0kxzlHF+PlaEqr+yMSEQVXSPEW38pzRI48d/q4Eu0Lgy7HPdhjuZlMCIpRTA47Dh1Qm7KY
# DATA dkpIg6VsDfkpoAFMfKnOEmUr++ebdGYl8IeoIsEZ8Len2jR4hpUqTdEwHr24CFTtNLhHmli+7NNJvSA3riCeOLwujydu9CCT/FDd
# DATA IQUU/nQ0RfkcOWECbioH2eOK1K1QRNHj7033RjUBB/ExklxO0BiPxrXMW/A6retU5BxJjr5mATLmzCCVX7phSs8/yveNnoAcf50q
# DATA 1bHbRWMg3rZ48kPucM/Crkfjui8W/d2LAs8LwwSB90zQQZCFU/x+ElqYN0stzuLM3d7ORqga9fcUQN5jt5MV6glOULwLpK+iVKix
# DATA iseGj3sd5YoH67/I9TGgnzvTUY1hP8HZSq29WlY2gNXmRziZb2KVVaYBiuOR2I7hjJrYIql1va2bXmfl+fVW1vmZ48JVAOrqeM5y
# DATA NJQF9FclykWBC+w5QCwT/WpWmjxecRFa6vhOy2lKaepe/1leAKVmr5hGcdy9+e6dWnn534RhRRSJ5g2MLWL/XcIAo2Ru36JRxjV3
# DATA etAGQr/oD0e4BR2bCJlDPWbNuRazi5g4lO9DG7rWbXllNjpwTeb5bTxgV3ppXHKi7ruAaHinbkvK5hsI8/xgic2F4j2/yQDZrdOY
# DATA jcGGrYYVz89kR3aZZMYL5COBlxmgtW948hcz5Slp6LduyfM2ex8cPwi0Z0+esDu8BtTVin7VpKNwVExQyjZdwuiBOWSPZJtLnBa3
# DATA MXuUZbJ9Rl6DaDCuwMZYsUvkT8e2PQbs4bHrjupS2u6FPoiZK2hCkFLVKm4byQ24ubFvpt21K2pFn/eHJJVlqRYKZlGsZXV28Fnd
# DATA bULd3dX0qPY1Vo4vfQQzRA/wq4t0cd82fBFtoZ8lcPox0kZMyAPRxlFzX0UUQ5SAhbt27IMuGF2ZkyGiMyutA2fD6+8nG5+FHcV0
# DATA CzmGkMfAnhV9Wik280f9YeI0OFSyxRRsEX09FlfZeExxKaWmbPkCRotw4ORgxjsejM4AeywmgbRf1V3GeM86HDAGApqgM2xkAS+/
# DATA WNNxulxBkpSFUhGBjdMGkh/PsyT0VvFMg3OIg4jl4ZKl35fVLkJX08Dh5XE+QUxFtiUpwcKOHzsfPtn9PLQZcW71kreViEFVTHVE
# DATA RhcbISmNGE4jAUbZF/2keHE4mQZf6TW6SSuexTX9pk8P1cr48CFEbVlbREIXQFA5V4tFYp2ocRHPWx8Gk1UNWH6ZSbp6QJWOagsi
# DATA jNcG+RF4QfafHU/dg7Y4KxpAiRWtOXEiMqkDdvYyzeKh4AmAqn/AUmCCOWjcf/DwIYejmBV5B+EOBBDO0WzIgB1mSXERBAOpFkh3
# DATA elMtK4uVqBppclXGpncqaHQnz7BFII3jth12ENnRPIHxR2csXsz5PFPf224tAKkCnvctp5BQPgpjj/dD+NHRsl79leYEPuOvTkSI
# DATA qmusOQUgY8wiffhAgSrrTjFuKvyik92kgPelkcYZSbwn+qdmjSbVKvowAbj2GmD93c93Dao+0jTztP14a3tv98njxxcVc0gbgzdP
# DATA 7RDNXUHyp85R88aqUDBKAhlIgoClmKrNASPlSK/1d7sS9eFi0ntiYfElJhmO22ZsgHhlfW9ze4tkLbsigPTCmyyyR+ZurtLdM3cH
# DATA RXuzvrf9aPN+RyuT1XnbebK1/oP1zYdgTi5tgr6V7bbolgu2HU07CWbwZ7D15IKBZOK5U6I4MlvRK1JuMzYK5n0WFuqmlmuNs6z5
# DATA sKfWpbVqO4azOncbGUym0gMadVnIVMa22VJ4xF5tPZF6i0dOKgW83cj6pGvaLLrhz1NHq8u9LIZkEJYK4twJ9tJVfBoTFiIUAnQh
# DATA CjVIqgZbmG7lSpJSbUUKvw1TCtc5h97o+lqiELSlpPfA9vuFF6xY0Kmt9Qh/X9CF+8P1+99/8hgBTatc0inIUMCsx0UAIwBXBE2d
# DATA IndgeYbGVyJvoImOigYm3VN9zS65Izi3A4vT45mNVN38w9AEIqSzjUVi4hVY46fDXHFazgLqTg6PQS/QLJM/cALVVon0UyGReAsy
# DATA BdtAI0KoM7Tbty1LYBSjQKTAl3rbUCwhXHFlOCXVEBnutZY3sWN0tS8v6qE4Qg8IDlk7CAlci0oHOPV88QAnzLLFJQS0Y1PJydiV
# DATA ZXeBc0kmNwZ/GcrEJZsjmjqLRPIwC9ajBeA1IHc3krvuaUg+kW2xQh4emHlcF5MvV6gaViHOB0+EZ30bYpILcq+cgFlN7mx2cYrU
# DATA k+noea5YyNGgV0+G+SlDg9b5iJLIHXoeYqRtyQYiKGk6OXaLqh02TxwRFmm4l7+AMRV53I8L3UppjFEe9vnu3sYjwQPq5eFUoRZL
# DATA TaCXgQkQDpEwa/C86bkY9PZfXXU9e8pmUohx4kvaOKxEU7o02EitDRFtJmuajjYr6Vk9YL4kMWtGKJmmxE1cMmF2WvvN5E220kXm
# DATA 2w7p80mvMzKWcc7Q9PT0lFzYYBEqshVfqZBAfbicHzMfiN744rpQv3kLMb/E0W2AbZCrHcJJDHo8bIqfyk/Vb9hwzhBCmt23MIJe
# DATA qXpSeG+ntLnhBf64kD5YZjXh2azNeD3kwxvJzXkjaHJIbbu213NmTsIQknFnFNiJeKKj/rBfHJfRM0cOyjcIYTGbH8Di97kvXDky
# DATA 6NGzIIljHIgpYpRBhMxahKIEVUeljy5FxXObVj/3JnOCGtAn3RAUk6gSIi7FHKOR0tX10Pjyx8Ua0IJgfKfiC45QReVGtMdF1GnU
# DATA s4jnM92I3INGei/yJNft+gviSBZFNOzMvKVExfxI7ZAh2sqVrlkpkuTkofpPf7iyBpALqJdsxzdnu4mcuXSMqRYTrLqgT4YTt+Tk
# DATA 7fHkC6jtsLEek4o4nKEWi5Jmcd5ddLatceXlKohx7uElOsZNL8jQx5H9fA4fZqFdT8wDTUKE5Y+OFkzeAgw9Jiu9RNAkL3yL4OSm
# DATA 1qjflQd4Z6mkRE9Ndb91mZe5ceztrG/trt/fs95KGjc8phC3lxrkSktvT+7VgQsi0eci54a7MJcuw4xGsopjx7KI9mSZe+rlL8eK
# DATA lUUPSbEOgjDjzqQzSjpdPGHf6ELecF46i4hH5l1EDmcTlGG13oiHYj3RC306QZ3OuVfnZzv9mVZMQjQnSG/sSTDkQXw4g2uobr65
# DATA T9r9bkPXDHCx2HHHLzgyLd2AuWJ/GleX1aVomILoLFUxIlWyJLk6HDbgEiICLqtnxt5wNkbAWkqchBx40n+GzmDu1nKzLrlK8bBf
# DATA VEpWvegvedu3e+xZ7vBxenph1ClYFQ9EVA9ibkTcU3kbirfxCu20bKNbSz3xN4DPSse3Cdw3vF5yBm9Vl/fdLsvI9RqbaiuN8LjI
# DATA 30aYUdFSH3WvlB0NVPVUvynTXbiXaKSgQPVwP1TQonp0y2Cfcdzlcpsz8GKKKiQ8l+lKpAOSBGIDFztVWDdzf/sHGzufg0v5Rw83
# DATA 7++lWRXdMt2dv73CboUzGU4O6TpLSJbZ7aZNGKeIM8+llpUd/jbPRk5wzRw4bkzj8lNsIfTZyNk0P9ye9gKzvETlFmVphE3N4s+s
# DATA lPmRyjocX78m3QK+rkkNoT8VfOk75zsIC4308Rlbu1a+k6TP8mE+wSWpMup94sl9jKVi0zBsxnZxDjNyoW/J6pI87XcH5G2td6tj
# DATA hsMvy/3QjElG3OvrMn7ORuZwGVdn3cC35OvliGm0j8Xl3btI/WEOCIYMAJOrmOPWUX+CTiZDiGPEKXx7Ca3nx6TlkYC9SfFzWnRF
# DATA CbAB18aw6mrr68BAxnPdouoWdd2KuY+8IQx2CGD8PukEHc+Sa2Ruq2OXZAt2NJDmORMO3JMY38AxiuVbhixWFBVzCVusRY6iuaxh
# DATA Tt9RqKefAmGcaW09BNrL3rQHMXfhRfwAqmwMAZQtn7yI2fK6cH5aZuAfqq5ucalkMFhImYUFChddPgzgy6wAvY1pHMjYiEcFBQL7
# DATA zwvHPjo4ItqQt3cc+AcOvzMnlzwyOKop43OIG5SP1dFKJ4pojk7QPwR9zjU4gLioSRVkJaoHeI+DwJGLMrQJotJFTOF1I6xYzLwi
# DATA KwBqmrlxRx0CDOrIwvIogAPa2DUgdXbOHIMdR+Fm94YV5URMzPkyZlMvKrq27t+B9FqNSkxw7big03BbPxcuDZ59zsAkquIqJGGK
# DATA 7k9MJa/yrXLLqEA3RHiL0GLByjk3kSWhr/ZrJV6kzPxfO0C9yFn8s4iyyjRK5/MvK2KQo9R7AZJBCBsBxTB3r6g7lyQXpnWuw4xL
# DATA E0Qi8b4tyYRIwu/aF76vh1xQV15Aiy2iS4kdI+dA7JoR6UVchFrONi/eeJLWRdYvcVk0RPAVhMPnTgVlrm/7bdekrb5YLuPpV8E8
# DATA 1P3s5ovj/lfagMqlErvnwztGcXIG4ypDXQEaRcjdo/4hmRH3eypj/6ifT1CVIx4ZTUo3vzZ/kVjsTuBM4Y0ortUKz/HMCjKLfKDl
# DATA +rUFz3uP3tD5z6EYG9TFGveU4M3MkdkSRybm0l+cm7tuURRa69LwWhJ80sHY0vUIjC3r2/88Bw7Cx/UJ9P+RE7bSCsDnYX0zIRYS
# DATA hSFB3GyXRaWcdifqzoMO4NDulSTAy+CjjBIaSP3SBkh4I8xiWuJbvloIrtu33Q4whIfFrTvn3t+QKEAMWKgIL4XkfpY3Js8Go4Na
# DATA eiPNsos6IP+1Bt2Tg14XkzX9CHB1HcuFuhCT1foYKsOcBWOhOU+FuZTj4do0y9j6ujY1bxt3jGafx6aGFfTIYBnQpyOOm78wLspq
# DATA Z4MtaZvhkFLH7MeMUIntzyLCu6jtj6OoMHKcaxEbkUWdz6U0/LKGjh1HgyleBVEgJX/FdLGXCj4yevogCUz5JhRlxyKWd2XsWdni
# DATA c7ivSJ8s36VHSrJdGksRY2uHlzVKWDeixY6trfR+FoVmD3OX2yFEki98s/p4Y2tjZ10olL/Ry9VV7x9Wzy9aRKkyz7OCkwq/EVmp
# DATA hphe0IJCF4ZuOpfyr0gXvfqA7VHpTTNzLpVV6eIWUlWQPsaSoPN4Y+uBi65r9R0lXPJlRDuhaiOyYLF/C1pNcEkL9dOu7wgpZIU1
# DATA MULlOvmYqSKNi2c54vTXJNYqQzi39Tuwp6UadcfeSBvO9KjX8eYlasvPF2eqfL6djvVYklX4k+R+lrOl++xfH7wWO/XN5Tetv9ai
# DATA RxgvGquJrHttMNb7zqavPtco/xuKDVyRgTeMztXDG7QSw2Us0znlbJelUAGhp4OjDSWEioV94cYfVfziBE2lnuHvxvrk2QwG+zF+
# DATA qQlY6Va6SQd4cjAb9tQxnijy1x0kQGT1cVEgYRzNpgmOG0i+IAIDtLlomEDIUDIgmne6XFktXV6WyGwguWw9NoKEshzEbVamEUgs
# DATA ahC6amSMmLUyH43e8oTMPhdrD3NAcLwc0oARMzFVC6e6NhijK2TjZbNwAzV5XhaLSJ/DCMHG+fAP5CxwwWTR8OLwuQEND/Y/beBQ
# DATA KIDGFpiNGx6Y7eBHJ/qmNQhQX2LHi59Gs6H6mYXklZo57jb509pxVX3545lqTJGI1YlEMTqUdbP2zVKAVnjrNBgnh+V0B6DujFa9
# DATA dBD4S1SYGur554+zHbPFxssfHM7ftUPYS2ZDdTeDkYQlA0XPCkVVS8bE0ZlEx0QrT/DBKi/kEqgalfGkr7aEgGamqhfBZs6Co2N1
# DATA nqIrghwSNOA8xRR8qOBvuPSH7VF8MdxzW4BEUEzVdX4SNGhNkXyzXU14GxDG2ZAuIkCA2antpbie1SkCwgbAxRXxiTodFHV1OjAb
# DATA nQ7bKUDTFH87reGZowbsD35//8HphOtISykb47O3Xceq+u/O7dv4V/3n/L25tnbr9q339Dt6v7b23nvv/kGy+m0MwAxQKlT1f/A/
# DATA 539+xLjz6yTmut5cq19HluV6c//8er93vXkdGcSpojNqy12vX8fYGur1q795/dPXf/7qq9d/+uqXr371+k9f/+z1T199kbz6Knn1
# DATA O/Xrt6//RL1Tb159Db9effnqtyqzYJygiP9Lff7HV3+nEv+0JFc9UX//XNXwm9d/pZK8+jV8UpWqpKrIX0Ft6n+/Um9//frnqhk/
# DATA U3//WmWkElXy377+S/XxF6++aqjqURR2vXl+XUd+UY24d603QsAJDNXx/tOnw3vwIxkoTq319On1fKj+ef/ecd7tvX/vJJ92Ma5S
# DATA kU/hI0rh8Dt+gc0Pr1/081MAYFI/tSQOXp/2e9PjVk9xp4f5Mj7Utc5huVBMY95as2UdT6fjZTgnXkDW+1TK8i5EW+tPz5Yfjwb9
# DATA wzOvAmbmlovJYfI0LfLB0dP0bkJD7r+cng1y713/5JnzBo3ymneT0cGP1PTzp6E6/CDxQbfIl1VbxCuAf1kmds2+DUdHLAKv/evJ
# DATA i34xQ+55mh+MRs8TDLKjuOVnx3C3OVYH0vFo0CvwSJ0eKw67q47XpDgBBpwuJRAnOwG5unqvjreTJO8WoAiZjuBwbSS701nvDPOO
# DATA Jr3+EACeGLNWMYbAmp8A9CS2Gpf6+49BZg5s0hHYqSQ/Sf7trJ9PkxejgWIh761QontoGTTJB9CN/iH1TDX3CJ5XuoVaL8UKvG8U
# DATA L57BN+RNIe2JKn5FvXzn5ckAa5Ul4SwVx3k+jZUHU9A4LIpLZkONos5GUwFg/UGSH0EKuCDkk/fvrVBC9QN3AmwTCFKISwSFSZBd
# DATA kgosXW2WgSoS2/S8P5at+Q4cg5BoV32A2eF1cG+lS7sNahX5D+CC4nTHKhGhGHdWVBnD7gvF6/S7y4PuAQ3LI+C/1Ov+sy4vPqih
# DATA pLztF/kE9jGWJVIVav3088Kk2x13YQMn/N5PDkvQpN2B9Xg6mjzHucGkK6o9PKjQYWIxe5BVj889Dihlh2IMWiXIQZRp7f29466a
# DATA wjHw1sZ1Ti1x9VvxfMOGKn7t/XtjlSxPIK/aHmfJcfeF+jF6AVJiiFd4jBsAAlDiZ5gNZFdhpY4aicqrrt9oeKc4erXbprDFzkYz
# DATA mDrIrAVeeuuqWsfv3+v1X9h2E2ko/JVxMJtOvQ3jTsWHilnV1Rzk6v4MyL480F4poIgcDXtqVzvl/X/sveuSI8d1Lvoq5ZAldmsA
# DATA DFC4d3OGe3iTuE1S3BxKDIfIHwWg0CgNgAKrgO6BxhNBSbZ1dshxtMMn4iiOI8527B/nPyWL2zQlURH2C3S/gp/krG+tzKyswqXR
# DATA Pd09t5RINlCoysrLylxfrsz8vl0a7TblFXYutb2m2tUFqXT/7g8SbxZRxhYzqiQaWoYLqpQ4HqO6fVT3G8G4v+CFz+E45llEGMhO
# DATA co9He2+QBCcYcbCDEDVM7WWMwxvEoTTlIJyDF5FmIoSBF+hblHGsMDNFDlMm9WOC+hGC6VLrF7E/U97bMLi7rw5pSgBLnOV7FFmX
# DATA XRWIHstsA+lmileUHt14V7d9LiuZfBqeuccj+3eCyewQuP846C+RIe/f/9W7UP6l1XSub2NQQn9SvpycfvZa5+2dtz/P24tZXsLJ
# DATA X7GPv5yLP9/DP0cO/or9+07u/WLe/Uacu1ikXXzj0J+dHsQD/vm+k0b6OA21B72n3aaEBemN7N21/7SLDFwTZMWMh+qoJZWdzIrD
# DATA M6qJVBX0o4SdLwcCCxXB1cOQRrvglMNy4zBIWDRgQk6bLGtcYgdMhYgm4cDrLaLxHCXA+JhKkSmnP0zxCKMtnT9dArwh8+h9jQfS
# DATA IiAQOBBPx8uK985cY7g+1Mnh8VFx5LY4Yp0tj2soEAzgYThMyVlEo5QZFqCvpykzJnn3w/CB9xnZCraF6UWKUTieccwLmfSC4RCt
# DATA BEASDMP50pTwr+NFkvloVTRCOqmXLKYGavawrSpMKt5bStIIVYpyLGZAK8CZ2gph4yljGLoBYg0xQBINDynuCcbLedRndENlC5M5
# DATA 9gocUREC7OPQm+iQVn8U9h9w6JSXiDh8msvMf37+/6SqrIgW8/6itB/PKB3Gk1abVbw30P4er+8ztwYVbImSq7TwBLJ6jFeEE2qp
# DATA oU6UI7fU14OIxqJxWGIcCL0UAGWp22mWc+oTc25seobuMDXi8REEZVizu2/GJ1OBeahI2cPWJ4vB3rhC1sRO5ZYUIJyySr0cI1w/
# DATA FEMfxak0LXYvJgzxH4ThLOvUQb8P7D+O0Rn6fb5+hIQicDGC4okrk7wH0kkr3vsx37fgVqPbw4SbDHVpehQSnSHDo1APEmQ+72G0
# DATA ieZSBEra7i5UYwsybjZz1Vt1rwwfElhEEU8oMVMVQ5685BryHcqx2QCVgkYE+/4GMsB4OMhCLZRE+gTrIEAWK97rGHxkDwOaJIFf
# DATA DGlsUeZK78FJMf5NTEqh/UtPc3ZzNjvNcHaEyTcG9i+D9a8A6udBE+H97z7qxQ8JvvwUQjk9ttIyXXmMhx4R4onH43IvpLlwFCcH
# DATA 6YSSHj1Guo8mQULWcFA9xErJUYLQz8FxkOyVy7NgFib7h/14TI/IJcJl+4cYvw5q7dnD27VKq+nJL0hr/xD72WnIPymfJMHsoEcW
# DATA +KBMZRs8Dh5JMtGUOkg0P4SKQHmBTaqE9cJyPBxSgQ4qvh9OHgcHI6TziO8ZQHWEO0mZjL//YEp998CfPXwsRlKKprPFvCT7wEp4
# DATA Ar7mEWdRvUvfWZG/jwZRSm54ST/zq4fj8OEheYujaZm3Dh70Q4hbH/6Eemc0XJZV/9KXaX5KoAV+9aDRmD08nAk4OKCaoDHTq1Vq
# DATA +HsoLXBQmz30UprSDDyr/lYqGoPHdJ6vaSqvvqxaMwkG0SJVP8uXEuVA2qN8InlqNauHNJVKKZ1ZzCrdh4VqPMAERtVJxXQxXTvZ
# DATA lUdWNmmYmqay82rFHFRSP2aEil3jaTi4g8XrTx+tFJSLbycgJqaSOKCWgVcZPIpnQZ9mgweVZlOXRs0ByTiGBBDSMuHBCB5IPZq/
# DATA yEZRuCYmUrioDaZ472JC3WKZv/qIujYs5qBeaFS+i2xffta2TE3zWPJB4/Xej3mKxG6ceuWn+9ZFNGX86f6KDfNM+qBWrX47Z3Qt
# DATA MroN1oXX7+/ejzPTheVW2pbhamOr60IU8l+yLkr+VXZ96pqHKqv8WYy4vDqIULcrp6OEvhxUH+eSI6z+6SOduepjUyFWLdQ6VUqb
# DATA jC36aXjAyInc1GOeH5n+fZREg8MjGoYqdS5ZrptUq3J3hYtkntk0GHAybaRS7P92qg1KdQh9B2r/R1vbSJeuVvGbOlWpQMpXeERe
# DATA /JGdcLtaNY9UvUqDHnk8qpVGfmlUL83UEF6exzN6fFST0U9eh/kVYLIkVII+NPzdZLbnVxp4dalVaR6flJoVfNmnEb3aUDlVdbJ/
# DATA OCYkRCaBsCsyIL/SkMAaHqVypVpv0qOHk+ChKkOt1R8dqkz1YuqfEyponTPt75a5mgynpTplzeeKR9ZqnXOyRnnxm6jO/Lv5zXV5
# DATA M73EU7VOKdaLCeaf5J7xGBWsi9Zq90ePo8lRKT0+MlbDmmuHVn9VBhIs5vFjmROXeL+CeHTVVSBMV/OrZMglTJj28KRX9loY001G
# DATA xEnZKZ1rq0XHxeFy8v3zkzCcsiXXKs2CKdeqTTOsmGpbZ7mPKxy9kLpsS102pC791brUteZXySDW+iGaS+QLxOMCowf8Rzqer1wr
# DATA /33M4ZBza6HYTze93QvEc6mo/h1A4E+L0OPAIJXDQrd8XEE06BFoGvjGYfQwHBz+tMwxGCr3ITpluYZWPoS2B9U0KnrDEG2GBZST
# DATA UxYX9Aip4MnHFYI0sR4cy6JO2ELb5Uc9+o/Z+4axdzGZpge1YeLRv5vGN+6gnL5XIeRAr+Gy8hCrYU3WpI0mdQS5exgdLZLQAMns
# DATA aj/gaKiVTqXjJ1n/RKkqHX6tmkqcbwudwvM16aMVBfgLVdOsZmbNd6+3afUwD0j5LOzcmexKpeF7Zfhr2rnkF3k0GObvoqpDyz3a
# DATA oS2TcEazwr16ieycGmWvWqKWpWEjy9HjSj9IBo8sz2J5nRa7+qIVpotkiMPi5+CL7XBU3uvNDjD7L/dH0XiwWky+pYLweakyWdCk
# DATA 9JENEPgKJYTfbePpSh2eYHu/jQa6a/vUevjcpEG2Qf/W6d8WoFWhndg+cw3AMbt8d9kA1I2DQSKF0VDKfDCdj6RO9vzpvqfLsqkl
# DATA /FXU9rhi4qZFW6dhgIqFQcLc4ik0IBVoHD9cK7w+PiBFxCotJ9fuoG/zVc92fu0qrlN5ovkuNkqVqUYcPbzkegnL5zyuILZg0J5/
# DATA nXaJN/FizipE1L6lIvDtAj3QX9sDOS3ZVPgoN1gJ3LPHeU/Z3BYbUCVj/9FYN6O0+kJdhqOTER/LxGh1QJMyHkV1jg6oKPOlKSN7
# DATA wopsf89h7EpTo2bV/XwZVnQscg3Sbtilqx7irjIv4Ki3ZHHMcfRoB7hRmKPQyEHzpqgfPrKrpDgf091Rdw/xuxVpFJpeHlkgymS9
# DATA uoObkGe9ANMNmg/uYCQ52/DMNx/fgOlWO4TtU/LjtVfdDaDlc+nNLMesfkrJuU+PHhXiBtRBgqNidESg7RbbNA3kyyQyydtMp7U6
# DATA qdzQNXtBAdvqnrTiWwu4oDiECyBQSXoyKcQjBzVrnlVr8EgpXSGr6GLwZhCkozBfwT8eRYNBOP0014H+QoQIg+n8MXW3RyYO9pCh
# DATA uz03wvwge1/jnK5vV2VnU8cuhN2C6fIEYejHWBuRVh4Gk2i8PHiDIFZMfrn0ySvvRj29h/69eBp/8kppQn843Xyfp7ockB+OxqlV
# DATA Tf7u9qhiKY8KUali0KqA1/U7vdzslruwmkSd110P896Rc+yriU+WYt129+tA5w4AsGjynSyXVu+zbKAJ/6puyIU1eKayW3ySRuws
# DATA Wl2YiW4wh8osGo/LSXxyPspWmHoezkyr62G0kf2EQdz0/4YaoOcI4XF6xV7wmH/SDUdD5DiYpYRK1Ad7Am1bIDvm+ag0H8i0jOvi
# DATA ALnJ+dGdjHG+DWs9rlAOwkc8kssAflC7Xa6xb7RiRBZoEMwQL+azxZxPNhQrS+ZUvNu/jGWbNWgWx9yCeZw80m53HZYVi9YDnTHo
# DATA x/9lEg6iYM+CaC0a1vYfbQw62JGGegtjr4oq5HuLwiSr3omNRU5jYLor1WTbDM9PN84/C52yjpmrXZX5+aQJujR5rOa50YXAmAar
# DATA m/Njv3z9FLKOxYb8DHHHalkBDJun5f5QxxibFkrRD96151K2efoF+Kxh7KpdNOpsF1yHJY1yN+aHwzISemGv3s0aJzeh8CVMp6aa
# DATA efewe+l3Li4PImvmPzyQkymZcs94STMtJ+Fg0Q8H5UnMzSJfqXesWxPjxL9b+u6BbPqgD8EQ/SaYRpMsZJT5+UNeFInW/KKzIad8
# DATA dF+UbljSi1HFgIfgY25NBT+skK+s1FmjAqMANTfs0fz0gZltFG96/Di3Yqh3bWGHIP3xHk7GU177xL68g9u3T05OKif1Spwc3far
# DATA 1epttcELG4hejx/ixqpX9VoN+oeXfWHxnmwApO980ZOBLPue8HM1H5+H5IJ4z1S9Wh80utj4ePdVpj3h3ULv1VperTuq+8ed7/uN
# DATA 41p1RP/tfL/W+mnu4aE/rA/r8jCymF8VTclDhk9eyA5N5GkyzyWIx2p/G9+YbcYiw+0t8Qvvm8t216nNT+aqveh8kO3oMXsAwgGv
# DATA hS/NBjyrSrpVr9FoevVuw/Ob1XG96nu1Tr1cr7a9WqOer5hBa9ALq6u12q579U79R7V2a+z7tXK36fk1erzaOaa/7yLpZtXPJxUO
# DATA hzWuY54uPODyf6vRbFabYXaxbJq+vvJSpNqpHTf82qRa9msNvLLc7XJmVEa8mljFJd/g+1XPb9SOa359XKvVvGbnR36389P3GvWu
# DATA V6+R+fidca3aLjfaP/JbnXzxOv1uGAQrSbabVCvdUc2vTsqtKv1zjI8NulxvdEa1Gl1uNumfY/pYyHmv1as2huty3thoqWr7Ihnq
# DATA AU4oPlKR4ANl4Yc8vz9QneVQT20PvtVqtnp1XDDRJ3qE/3doAM3qFf/gW2EtbIbtQxVjO/hWs9tqt5uHgjAOvtUb9jt9PMFhZ/p5
# DATA 0Kr7g0NZ3j/45JX74VEcej98h6YLHwUjwp6le7x9LKWhsJyGSYRn9ZC20+0YnirYbUmQKRvSDwRNen4+6NwRIGBuN95IzW++F1Kf
# DATA joKSJF1YmjssBsIAzkrtSuP4pNSWQBgnrHbK7TK93xrfoplqPsVioNyGeaphVh/QMfS8n8jdNcuhSoGcfAP8Tz/CTqJHF1geyNYC
# DATA JAJYgEUStKpeDNx4CNEWN2LkowLVjWA2V9rSStHOA3cqsrdiYwwbrhOpPF7t6z9BV//kFezeo0Ei6s95J/mUN0B6fwniMu/OXbMF
# DATA svLZIkyW93lfQJzspfvWvebme0kSLCvDJJ7srX/u3nhMj1rPqr18fxUuQfKon0EPr2A7IOWW55beLe+TVw7sDE7CCU55i8DZe8Fs
# DATA jxM1quRMnPwgXJa8YTAew7j3vUcgDqD/SgJCyM97yu5LJqB9/Q5V9Z6VqVvgOts/NPrFrONCL12Mx95r3p7kojIKUrxsny6pK5SU
# DATA XDmwMnDg4eincBowrf+h9xhHnvsjypV6w0VSxOOP7VLz4XwpthKlfaQfT+Vx/cOhqotc+dMN5S9JvmEl06NouNQCWaZasMVmTVmG
# DATA OCS+mslguYfJ875pihBUuH+598kr35LI7yevUNIgLQrHEIOt4G51OoNuxLfDQpKj+GRjmgJGL5zmdDHZiwb7WWneX0x6YbLHaX4C
# DATA ekH6taJrM/foQG0i3RNaOCQuvBj0pk9ewdfb1J2j6aE+5iJnXF7Jcr9IkP0ffvhuRXZc/oCPh9B3sMB5r4OL78dI59OS9wgJP0Zj
# DATA yKOB3ZHk6bfGIfNufPJKwNUQVLD7D9w3yRjfdH7RmyjHuNQfR/0H1Kew9fSjaBLGi/ne3j76ODKVhMcEKrJMUTpQmCf8qqpCsoL1
# DATA Dd0KmE3g5XY9xVNsaN4bTlFwtA0eYEK9CQhD3jqmTL+rOFsojXTRm0TUkCUvPOZmu0uP8ccK2Gfo75uyMWtPNTUnRNNxmgr9CDoh
# DATA 0Xy5t0/pT3HDY5XVv0T2fiwHLoLj8FPKZIUefCvoj/bU5k9+0ZhAcxoIqR2PLpQhfEV+fvypeuNfyAgYpfx3j2+gN+rnfvypbiWq
# DATA f+yOBwPovqQv15fMmcn3V8irjBeDMFXZyAZE+pXeZzbJze9pEn20sLX1DVm7z512bwleUPNM3vjxztfIMO9LcWiAkc84b/T4UGd1
# DATA L3t8TduwveB9ujhXUVX68w7VQQWQuwhU09R27xi5gErxHW/t7QfejysV/jworbvDNBQh4BTF5Hzw8GoVRjKdqyKMbtkzplrNPvTF
# DATA bKA3k+c28Kt6f11te1+/x/1QnpG0eEt7qraz40woAYrjsMI9/LH8mzdvs+CVt/H4YWbgfEuqm41+MpViHt7chPIwtaFJBY2IRFYw
# DATA wCevrNvJZ2eLf5eM8UfJADeDJJ/Zg/yuR2L5ts5E+eSNbaMKgmRsvBZ+2ZbtA5WXT0AFOiHsIdZmsrDJcjbUp86Ash79lfDd9Igm
# DATA g4A+HsN4z7yXLhasTPeWDXZ1aA5UrLcsmE1mN8p2dP0ArhoPzd/USC43kNenuRWDMb5Ffy8O99I13xFOVFP9XMnMhMwpvya16P3N
# DATA 31CuYRA0fk326E/8bnwSJm9Q5e2ZKqaOkDKJm35l7mlCSSg42zVOTNB91UPP6hCo1LzR0QXbNJi8ESRAdN0eNPO5ySyRy7Lvfec7
# DATA 3p7O2p07OifIFCdkTMDU2507qiiwX9wiy3r05r/gLEh344/7UpZbt6ShFNjByqGufv6SwR1825c7smSlPjA6VjOPpBiPpA1xg0lE
# DATA fttX9xTch6TFVso5DFN2HNTyukXXdEbuR+iLllGgOKYdt3bg3EP0IuRRmSlVsk5kP29xuFEhjr39O3cZM37yytvmUBi6ya09wL5P
# DATA XpGuR+X/rnznOSB393n8NrbV7fn7t1Dgf/9d5RP63/RNPUuO4zmHWr1g7tVoxnJLEuDDZpQAPbT+PQSebudvzd5V43f9x2+sB3WG
# DATA dniuP5HOLTPA7ECmO5jtDmafdzDbHch+oQ9ke7ntxuoc9DN9UNtEzvjn3AnAsXV8+/6MWffg2aIBZE306e3sdt5WzOfknq3z3M/L
# DATA qcbziFvsQCnnXyLOd1+lkbbYDfUiGbJhVio6st5lreDJhWDM3/IH1YuLV9Kl+zEqV960nPZ1NlQc++4PVta+GKYSHigc/Lee4S9c
# DATA Dq6A2V1u2gNqd/DBUHsBDyXzJTYVm+dnwhuQjgI+EastylMbLmhayMeRFz3yax6iuh7mIJTmZ5wP3qUUxUnF+8EsnPI53yGf3aeH
# DATA 1GF+NlaP0hrB6sgmPdmGwIJPuJveDK0GSmiqeAN2ZN7xCjFuzSPA54k524QWCGQf4VyaoeH5KxxzhsHhdDcrQ3gfLEy415viMrMf
# DATA yTsi+mkxA2xIKx6wFP+YMqSKhwjyUI8ZAKmpbkNwOWYKgOEiIRSxWGVDeDEP25oUHHpz6O089Ja3MMev4/h1LgrbNgLE6+LduY8t
# DATA bBYdBF6D2CaI8wwDz9PjeNvmLrG7z7Pp6nJIjtc/GH9gUURtydHXuLExCAmO5ZiArmQVBdyb7L8qMVHdAae8HoVGktTMc2a4yq5w
# DATA VIy3f1SavIlIc2FT8XlDFC5OAt5v1FSbScIZ7z6qyMh+m/NYyKpEIYw54NsOGdVPmXyaCyab9UrrCrMpkRH6WUdp+MKrEmhVmdL3
# DATA mEyZh16NecDPMufjzXdrB3711duxQoXFe5rqnuaWe2pVdRN9yO66LdnKiqKwuq5NtQpGD2bdYG5THhFs4CcYSCQTei/vCVblVKuh
# DATA 8F7aNLNLMvJEx/yiGfnpudTAbUkC8ydVW7JOa6eSXdI71MyVuxbgDDAhswYAm5qKQaN0+wWVCsQvBlC+R86QxmcBjTpqbfV/+Nhw
# DATA yj2fgaJxtFEiOLLi3RsMPD4Tq2BBqt1nhiG9d7GGolg9MREwnnYB+nUJ9DIoFSBOIw7eiF0Y9LbZYjzmHxdYhiWnHiUa/P8wDYV5
# DATA R0hshPcn6kVUxUJVr0mktM1jwTblLBAsAbBgKI2RCPOaKMW0kIo0lcFPs1wxXh+DQN8a5eADeyHzZXKl8QAvTcKt8eKjZtsBOuDs
# DATA gPN5wLkAkBxydsh5Oxx+BhgrP6K3cedIhTMvGKjekMHmAmcjnIvheWNGxAfhnBp0eiTUdnnqRdEWi4fwW7GigMyYEoUPsQiSC/FZ
# DATA bFeUVlBbFl8d1Zl/ThM5685OOa5LyMyQVALBYJ8S+BYDyS6TYcfDIbZ/gaaPx4LUG8Un9LNHLSTukuu64ilwAUpLyt0x/C7GmXjI
# DATA AwPXuUVfKTErLk7e6c0DjmbeS+CuxsbTmRLZRXuXg3JBnzAOiDRPaMTKSgbPW+Ypg2yIZsnUYJzydjEgHRTxiLBYqke1ATXeiEYz
# DATA biUuppzyoRSmTCqOMCJBpyOZOwmI0fGyeEKoca7YBQOgggeeZgrZUs43gyWPxNsLijaUUCXaWJfxvoo/DsOQijWIhkztR7M7ADUQ
# DATA HGIPI/YhkFnNZQsG6yjTL+iK+IUhoPcRy/l4rFOIBBlZsTYtAoNkirogBtH1Fksx6uUc9oxNolsK+WGYrimgwIqcCa8SqhpTJ5TK
# DATA ccsTsMLDyMbogux1knAdiEWTljSOhFJcMIhw9k4cneBURSZJ1vsh+F8GVImECxn7ofjAeQsCE/zEA4m46pAyi53BuifyTsGTeiqt
# DATA qU6HUTLhxZF1c1su1EdUNzIfh9bvDMdICSYZtnXqQQY9Z4vfqcSv5X6qDzZHggJqeh6kgoV5dPLe0+SeNLqy2ANDaSX5bWLI1Hke
# DATA MDzG1ICAL7V0sJhHGDaChHm6Jop5ktlPZUCBvpSEjQkh4LqaUmws7V9N4xOxT/QS6iIYI0HYqgv8Zszpz7GvErUtfZEKNEMogYdG
# DATA 9m2CS6y4Ajo/tTK2NERjI9KV8HQhoeam6iOMRBUmJaQmxwFp7MgIVhhkc8MwTxGmyyKbrJlP2LSyFs4XzPwCov3Hj0tGQ2d+BJHf
# DATA ZGkr6Px/Z784/f3pN6f/+/RLpZHz5emf6P9fnP3aO/0XaNrQD5/Tv79elc75n/TDV3TTV7ifxW/+dPar0y89+vJbI6LzNSUql/kr
# DATA hHZ+fvarknf2t/QcPYPboJ7zDb3pDyzj8/f0g2jq/OH0q7Nf6sz8mW75vQj1QGzHaek8B7MZDMo4vkQDTo/+zHOk2UdhTOkkUV9D
# DATA sIr31sPZWPzzmEfEUMaGdBTNaLQYW9EIPThiFXEWZjGDbC4Uj8fKP9FLNc3vVlEdLCeq9FRPcdI6+fmNHkFuWlhnXctcn7xOZjrm
# DATA VkC67HLxgbHwTZu735Xv7NGvWGGH/Zpy67Ha3Apn6gR2dmy2q5fYwdp7yOgTjVPKQowMflF7CMikYZgDpiPyJ1yPTLefzjFTLexW
# DATA 1tKcSMIcSonmK/o655vf5oDmmp71tGR2zi+G09lxSOA6kIAW3LkkAHhJgps35vyvxffv5Pov6vlvxvGLea7WQ6bB8+z1rusQ47Fq
# DATA gKV48q9eU95VIQ963WSmVhJV41GdJXipEr4JpWpSVTclT1Fge8loOR9NOBU5YMIVtKsEj2qybCGSBuIxy8sssFILlvQ5anuu4rNy
# DATA TG4YHMfwCkprRucYLxBxE3an9KBGDOpc3WGGF0SxCLEfwIiTYDq3w2L9eOY0dpzGjtPYuU6NnV29yk7TnF1R8g1D/ssg/qsA/E5t
# DATA x6ntOLUdp7bj1Hac2o5T23FqO05tx6ntOLUdp7bj1Hac2o5T23FqO05tx6ntOLUdp7bj1Hac2o5T23FqO05tx6ntOLUdp7bzLKnt
# DATA +M3gsmo77WFz2H+O1HZW15530tzh2lW1h12ZHr+r1coxpDUbhVpvtDp53Zww7AyVsBEON1L2+pxovcU0IH1O1ZdkmCqj1mjlRXzq
# DATA VOFrpJHaDa/hVz2o29Sa3XGtU/X8VkG1p1VrNju9VaWcRt1r1Lo/qnUbo0bn2Pebk1q75lV/VKvWR432cb2Wz0LfHzR6vTWFaHaq
# DATA WSFqftcUop5PwO/6g+aqYg9VrNdo+yNVi5Z6jnlgRT2ndQn1HLZYSz2HjD+nntNsdILLqOc0B+GwlqnntPxWrT0w6jn9Tm846Gbq
# DATA Oa1Ws9a5fvUcZeNlNmPjF+qioKPdbe6mdYGqOvuRUvf4pNRhJJVbY2r2R4c7K+0U36YC3HZoSyCGugtHC65GbsdOcVVuR000Owas
# DATA oo0PeSfHKBjEJwdVD9GNqqdbMifQw/169RU67G6geVvWT3K1Xrgpt1Ym7rwghnO4YT/AqrdSKknrIrWybrslZTXUKNemO0pmGQ2T
# DATA v/NDqWrM2Kzik2vtczBirvLsxlSF0ZMXoBCnsuNUdpzKjlPZcSo7TmXHqew4lR2nsuNUdpzKjlPZeblUdqKh4Dese8DiH9nfxHbu
# DATA KI+pHJf8VmJb3D98bMn0PJJ6Q2Xc4WRw6sgkc4uegPzOJ6/cWn2HMupD7VDUS1ZvzG5RBzToLsa5h0ok6H0c45Kez1B+vOTTOfqt
# DATA xSxVvL9WZ+CtQ2l88AxtTQZlslDWN9APr23z+FdUFQYzm6Ly4lRl/nCelZlGx09eedc6eWeKQcOlKoFMdAvnfNwRdHcEfecj6PkD
# DATA Ye4sujuLvnpqcCPf5rNwRr1g47neYpPTcOSPCWhhzGnGlqKIb6NBGKQ56RY+EQ1mSygXsadJaTiTc8KaSYW30hVOy+56Bp2LwPyM
# DATA 8OVMzqcoQelVCKHOhI+vx7SLyN+aw6Bql9Uqf73CrjBB/qTY4BVxuP4x4zM3V3i7Leg/Q07HZC9KrarezPJuADFTo8vnPMe7dYcZ
# DATA Pu2nVhjagShxuBMDmtzH5K6bCN3VkMppfU993ny3HK9nljv+tPlOHnMVzWw/3HyfjNtcfv60hVReDppqOnfBoTabO1zMFi73nCUg
# DATA fm7Tuma/IFrPQ52eB8gnXefFOiuQbXJY34wCgqrZ8pIF18Z//uZ/mHIUM27V/4wpSjHmjINZxr+qlhJ5T1qyAEUCMFrMVAxTMMEz
# DATA FzXYSiOyQhZlCmYzsknm16WBGb2PJrHTuRz/Bx/rHPxHmoeWuap58UOTzJ6QcavD4irmZffM7OSz7hrZwWoTOMNlVRRTM/roJV3g
# DATA WDBbCt1rCQEUWVsv1ESZoV60gf7uf21uIG300jzvoBnIkFPdQB+dxNRHExrYPH3KL1UQhMakxRSRSHJJs4r3Dnl5gJxJfCyEFFQG
# DATA JhwAscFRyMMqGkj2D6t2CjW7hWqtJ28VU4IbaxczLFy0Wf7hf25uFjXESKsIHWg/TmgyYnrOVE2E5TJPc3rM6cq8yvLJmwXoWAOB
# DATA DsLgO6QxPD5RTZTHkUzNzrA45wety9EcIPrJW8ku0Y01VDYuX3iE+/XmltJjvDTVx0Ey8Xh3VzbEneCaiOMMjsGFTS1zRA3D6xcY
# DATA 60Jx99OBUGmEzB4LnulwChEcaQE1G+iFrNwRzYWTA7tj7Z9ZdeLJ2ycrxo21zpN4oP/7X3b3QG/AyYaJuASLB3zCuJrylTxQSJu7
# DATA VDBm9vLAmyzI/4yDBPvkZqBPRkV7PxLwqBwMQSRoGEi3QYs/eUvksvs8dJV/3LWr3I+Hc68Hsw/QOtmwBh/foyqagMsGnDF98jyY
# DATA HDAjdDD4SYD9OcriUzRWwng8mkRjnDdATYGlgpD6Z4tI2GrAgsjEKtKAmhH6CrpKrhiXaqA8CJSIpg0CzRWp7rvvxzr2qDmFePah
# DATA YoJxIqqMcNAxD+K6YRXxz5NoB70c5C5OnNuF0i4RSnORs5ckcnZRve5ngt0xt/9yu2y3zLnJkc6xVZMQ5REHtTYqdz+jLJDPEWna
# DATA edzQ9r7H61DxXu0lV67lvZZGdJOi92rJ1W2GHVuCL5gEVbyaocTmYFJJYkfCBnkSm8BFFmRSqn0qIDyBKLeh+csauuQtUpEvBS0g
# DATA JYOdEVKEtMiFvcZqFD8322TGp3kpLvD3EemaHkE0UATGhbfHUIFbzIJa+EZxZh0YOlHA6oxU1GYS9ThmQoh1Lq2FeQ/Qt4eNuODb
# DATA PM7Zg2xmk8ri7argRJ1mHV64C3VtoYYrLxN4tJNw8NHBx53ho21rbh3WrcM+IWrcCFKvZx32PdH9tJmiM8XDp6NUcRMq4bz3B+bF
# DATA xwZzy5zqp0xeW926sl6YLSRly2Ob1hbt5Q17tWbT/YVAe2EpYdNTufBvLqa96YlimLIYZt30XDF6VowKblw5zbUCb7JCTmFOg2jA
# DATA 9iALTa+9qukrVbOoe6FfLntORUtcnTPVSufFRXAcMtf6ezai8rTuPQ3qNqaSkJl+9Q4q4rypYLLMdaDnV0IcC01zVkKdYaRPFVKN
# DATA x/Zbwpn2JzLjZAge6pmUEZGk/mNWqxYMFSg1egbPvakHEowttnv2FEEITwAMZFdPfQwkLmOPrDsOJLTM+8opJyDuxgKNeuJ2vNpw
# DATA 2bxxfdA4s7VsbyF0PPUYRS1daOHzNcBfHJRsiQMyFVI8yWkD/g8l4vfN6Z/o3z+efgUZvq88fGNZvm+g9fen0y8hyreqDvi/Tv/M
# DATA in+/U3d/dfq1x0KBvz39w9n/efr70y/Ofk7P/kEl+rWSEPz67Be4Rr99c/a5R1+gSChCgFAmRB7kOQgWsm7gn50Y4POA+nNj9zA8
# DATA IezAk+hZAOpaJQKAUX0yBH1ED5RdWgaEBj6syt5TsrpxjzUP1PDc04OWHrMXM34NuhCnRyCjL/GTcL6YbZUAvAeqC2+wSLHZhfqz
# DATA EwDM4X09Sty0/t9qs1yf+h8jLFZYyW7N2VtRz/x2uAxnUUhoQ9//lrrggWUIEtpxcsUygMwexpLQizn7f3VGi7qYUwLctQmvXgqQ
# DATA xhosglOfn0ZDDDosBs8iztgul8QPwaET8tllgfIArLBCGtz6c2xhWDD1v/yYqs0neu+JNjQJqRISZ40bTOOio+mKLODuZrkZ66x0
# DATA vKclDrh7YZxIoEMIV4cQtDTgpYDByxEEvDFQcA2YYCdIcGFEcLOAQEy0WB0GBjwzveo6JAGtUqvlrw1Z1OJiHL54sPSOkmCwCJTo
# DATA X5qtPoDGML/GxlKD+UWJpWz6xNL8MYeesNbGtIjpLOzD8xsotpM4oPHrzMxNBU5lHx1V4BDyZWyA5XhYhnHyOEs2VPHAYovjs4Eg
# DATA B8ToWAFP5UFpq6H4s4QupbyWqlpbwTdZJOTM8o2m+ire+yEE5OSCbNq7vwAMSeLF0chbTKmZ5nKGnV+cOhlBJyPoZASvUUZwZze0
# DATA 0yTpooD6RucIl5kiXOUMwakKOlVBpyroVAWdqqBTFXSqgk5V0KkKOlVBpyroVAWdqqBTFXSqgk5V0KkKOlVBpyroVAWdqqBTFXSq
# DATA gk5V0KkKOlVBpyroVAWfGVXBsB0OhrVLqgrWOn7YCJ4jVcHiCvROmoJ58bxuwxLPa1eNeF47X6+DftgYDNeo77V8W32vkanvtbob
# DATA 6zZrmEmt2vH8Wtur1Rpep+11m+Va0/dqjRq1F131216nU5Dla7e6nV5nnSxfLsu8D3M1v/RCS/Kw1jb5beYFJqthq99e87zv+9nz
# DATA 9WommdjZ7fm6vFLVV9PP6mu35xtNK/91q753fH+zY0k+Nurti76/1rLbu5blv75j/m17kbblxxu7Pd5q28W3xR53rH55RBW/1b3o
# DATA +/O1V93h9RcRiZROokUiZSyzRCL77WDQruVFIs0jRiTSr9Z7zW5OJNLvNdqtZiYS2a8OqoOhEYls9FudTiMTiRzWBq3O8NpFIqcY
# DATA z8vpg2W2ziFHKI/DK1h38K1Qh8ZcjB/MazUizEEfeRnNZjCtX7OHRVW4nUwF3EV5fG+lYt+pUc5uipW5jOpFD6WLKC2o71FV8mjX
# DATA Wqu0LFVDz64WdZund7Xk60bPWrFPPhdoLQg6btmhoPYjSDnKKf0wCQ9AerlZpdHUQ6lQ3C3Qr9jIpa3txcEU02SCB1fMROCTv0tN
# DATA cQpOBdKpQDoVSKcC6VQgnQqkU4F0KpBOBdKpQDoVSKcC+ZKpQK6KOE6CozuAejSq44wZFfm2fNUnWVAJSnLxPZtRAL3qFj1NtvA2
# DATA NkTu1fZvffLKf/ymwoqH99byDPAze5J+MJPDBngjJbNv0vGRzr9/Iem8gR7Px5cmwXQxDJinX051yXlE6s4zOfqGQ1WBSC6ED+lG
# DATA PvxJcCAl15ZTSMyd0XGn793p+3NO3685wuXO4ruz+E9yFn8jH+e1ntEXRsSYDyJnx73Frbxm+DmfPn3MTXB1ircDjarJwpAPyCrU
# DATA uTeZ7CuVRN1DpxwAyQj9dBJmWDMXDKNlu5lnkpxEU1n3qirWSV4FUnyT2G/Dv27WUzRO2TaVi+bbSsRk3b5mcu8312Xet7LeyWW8
# DATA Wmluzrrx93bW9UVlR3uD8CgJaap+TgmstEwJ7GumBK211V+3a7/mb6n8jQydupfAomWAeF7ZOS2Py3qIdGcivVkfcc/BPsyb5uu7
# DATA DL0qwpH13jLr5PYNTLIv9PnS3GE6l6FEnhR5RmMSWRp8c28pUo65cUnzDjB/hU6NxhECgQogYr43E9gwiDD348fAIcyUGifBUhyP
# DATA NCf7/lQTaxwtAvI48zBkanBFbPEZDXAEv3C0XpGCrMnRDgSeL96B9YJXdMjaIetzkHUBNDlU7VB1DlVv1lZ6lpiv8r0gMPVlyK9+
# DATA CP09w3aEVeyM64j5ZBASLxn+JpEuDidROmMKGu8jo67C4J15c0JE5k5CVmYteXrPBrxSOMMyfkKPwH6KiDqv4LhCdmXuI9f/dqSo
# DATA j0ZxEv00NpQ3isE/8NJgCH2dMCFQxBRMplXSWZwxpDNFEZNGqVlEGKRL9ryjeBKClIdnE4T7SqKTIVQ8uJe8NTnWCBCCB6uUagur
# DATA CIoNHFsVNkwZcthmEOq8vwtinvwAiK0TirUHepDZgGgw0WIaMLAhu6p4r0fTGDZEz2iZXQ0EpuHDOQNJXlJBBalxNE4RtlIjrIJA
# DATA YgITfpklFLoOTKwt21/Zwgjj+EiX8EOcaJZ2E7PKzdkiLMiC/SPKyIqM7oJQeI2Xii2fR/z0gVha5jf0pkihf02Z/3UIqnYuhGYk
# DATA ZdFTlgvz+CwY5LZRvfN0W6E+EDov6RXhUlFmwVPPJjyESRmFFUzoZ3tZe3AAMAOnwdwQhmX+iOqCDJbKKBNOxadEVYZdrmPsL2FT
# DATA xhGaxDboZYrYOOfmISUwJ3AYDaAGW/HejLlLwv0ZZjKQwCnAOMTgl1i5WVFAYmR1Lu+ryUsvUI29sBj0zXqK0SQ1V8RJLOWCJtlX
# DATA k7P88/xjfuqlF6dy06oqT4HUeJaNZaxYIJabidormv0nel/NKE+Mg6WSDs9DlZRGwqt9p88ulOV6BtFExp+rfQO2Kd59X/sOlGkW
# DATA TvvR+Grfwnu439I9SC+h2SPo1b6vKQIWw9DsGaKOx1hySr0t/67bi/G1adC+ePMrp0Trpla7Uwa7idQLP5G6qPTss0UhbPb0XoeG
# DATA abGyr1zBdA3T8fn6peOcgoJwAHMYMs8rvEVe99niUX4eKUR3lFvwchvLNQjP6FalXsxko7IyOc6mvSXvCAzN2ZwGszAvwAQYW63M
# DATA PLRPU2CbP1ZYWzFpSueFWWkWTShEEjT+FgLdnNUSejkOzyeShk1OgpkWctipDda06AdJyBH1HBt2Gqap1ip8iaBbpnDVCx6ESU7e
# DATA 6p9Pv4Tq1Nnnp39SGlS/Z5mrL87+D5ar+jfv7O8gM3X621Vxq3+CWhULUkHH6vOzf/BOf3f2q9M/n3559ktK9KuSd/qvdMsf6fvP
# DATA 8d07/cakBtWszYJXP4euFf3XaVo9D0q2ZMN4HsEGMjCmwA5Y7llcBKGtiD3BAKEJ0JWrwQlzMglpTDlowePSUAnzDORSjDFO9teK
# DATA Rh6NHClHurZKWL2ODbToJyEGCydgZQNQGQRuWr2q2CLXp10FSuhB4b1rJavYxMyNb7LBXY9YFXm9mdr0CyvFJuF4ECx5HyHZx4PQ
# DATA CVad125XrlP1OroBt8AsTHBWlBnrcRxvyALbcvrSI+wOLhO1CmJtwdPr/SDLP0rCQRQiGg2NAhpTwwTRrmw5RY2L0ZTg0EJq2Jss
# DATA UhnPBIYtRdW7H83CFRWrXSx1M54pdL2npV61SyGcbpVDAZdGAVqm6hLO/6WIPN2Q479yv7+T29/V69+U0xdjzJfeOPmn1VmuQ30q
# DATA X0RvFI5nQCcEPCDBbDKXFTgZLeejCVZkpegH4mpB9I4TLnP+AGlpVIusjtKACTWjdwjgB8fkJ1NdHYlQm/HWA6zJJgvmUqT8TyKj
# DATA C7Rde0rtjkCEKcQSdchnusQRc+43OHMJcViAgOWJ2BekAiHK6P+DHLzgfYB6E4WSAuKXMIECpKboH+ypAM7Ta+SLeQx6qD4rdTmB
# DATA KScw5QSmrk9g6jw/stNcZneoe4Oo/TKg/Wowu1OSckpSTknKKUk5JSmnJOWUpJySlFOSckpSTknKKUk5JSmnJOWUpJySlFOSckpS
# DATA TknKKUk5JSmnJOWUpJySlFOSckpSTknKKUk9M0pSrXqj5bcvqSQ1HA6bg/5zpCSVX3neSUfKrhS/5dXbnc/KjXKt0/FqzUbZr/r0
# DATA t+bV6J9G16Ov+Rrqh51evbmqB9Vtez5Un+perdqZlGs+/dNQXwtCUFTJ1X5vnRBUrSsJU/kjctxa+qhuSS/Vmy2r6ZUOkogS5YWr
# DATA wkYQNsOVjDbaNc/vULGbXq3uT+qdcq3RVN9W8hn2esO1+ayv2le16TWazVGrWnuv1vC9Rqc2amq+OEsDq9nww3VJrlpsq0E5rdd+
# DATA 1G1Mqp7fLNM/tc7Ep9dQs3Twuex36MvqD4WXdjqtut/f8tKLSB1JD9FSR9LZLKmjXrVd8wd5qaMh/8+WOqKvwbCakzoa1gbDXi2T
# DATA Omr3qKoCI3U0CPrNbjOTOuo0mtVa89qljniHSZmhh60lpDKbn33W4Ak9+S91c3syYGsaycxgm8gPe67szTuoD+WCcC0ThJOlt1WB
# DATA Iivt1YA8e1jZNkcPhQ92FSfSSMMvJuBdwF9veWy7894oQmS1oB0L9ARCby5PoXHbaNW2atp8/WwujlMSckpCTknIKQk5JSGnJOSU
# DATA hJySkFMSckpCTknIKQm99EpCQ6UjxEevqMClkzvD78ql0XIgq4cQ+yFwU0rNT2nAiJKvLs3VZUgjsrqs1YfeRrqsIDS8RTV0xPpA
# DATA H1MO5eJJXohI/X6fkuef07U/vzMFKRLAAr2P71uuve+jeB6M5Xwf3/VeMB9VOG6wN7x1ciu9tVQ32zpD2UkWd1TaHZXOH5W2zjW5
# DATA A9PuwPRmKr9n4CA1zqQOMzMPll6A33P05nNmPhF7RgsYinDYTQk/gzZvPI5Ptp/1nUQP+fjxLInjoT5/DJ5x01HJ/2IryiIJ0yfg
# DATA NiePmCxRlDlVCcqnj1ve89LFDINqOFA9OkqN8hEhGyVslJDDg3WCTm8czbGIE9PkIWUmbBEy6SeLSe8Q3DDRlM9jp+ZQ9RDB3mM+
# DATA v/sxQrg5BpOEOd2FQTvtxzE/0V/MQLMt55q3MWi/AQyRLGUfnccuKivaECTrYAFEktyq0zAcpHo4k/Km80TgMrXjKB4P+Kwrck6F
# DATA pTkw04GjVYb47YiyPF4yUbipNtN2wqzDNOk4la5Z0bkMmMiN4zmKTpd68cnYC8ZpzAeDt1KEv03mzV1Hjm3TW8PEajwmbO4x2uTq
# DATA 0jdHqT5FfwJbxPDM5D5jnO/FOF7xmFE9G8n72JASgh49GvPJXJyNTyveG8zWzLbraYEamANlHqmitMEAG4E4LXMMUbH6B/PzSN25
# DATA 5jjPJ+RIDK8gtqPi/LuHozR4GXWdYMKvI0fHraMo4fuLuTQuttXM1Glg4Yk3571xZRwpFS6YxU9BU8/iOKlhNH8g6Ul8hVMkaDi2
# DATA qyQy57mDZHI5XvPXhYgaVUed/8LE5uiEV81s/iEqH403RHBaRqdrIDTPtC2F8AhNwUDUy/gIroHT3DAzMqiZqr6HYRY+7xoozu/x
# DATA sG+wkmKTuDkm8BfnIHeWiJtRuBlFfkZRNCk3rXDTip2nDxunH9c3rbiPqsjkcCQ7ekrxzHMD3oREqQTS6DJHvry9o/NkMfUDZsAy
# DATA FzJ1juplBEmrm2U9s9Ae3fJ9/cXb+/Z5mbUfNBnOXcxUPDvr8txoWlnu7qqgyvFGVigZz3fIpbo9k3hV33OQaiVrdmXW8wqpW7Im
# DATA QU/6OReV3CGT+kGTS3Mhw7WV9nkZ9bdldKMQqsxf4a2snvb8qqFKV4vSPNmR4Sx9m8YW6h3ekZmLl7xW59uesVtvQpA69eoNdc8J
# DATA 4tM0y6eJdHiUYKDkp7RkFqbfopvFN/JwxF8VD5vMTI3IacRstVHfDHV4Y/hQ1kz0lAHLYJjUI60ClRnTc1ljmSawTUWrTJ6WVQhM
# DATA +rNpieROnT4INQvaDiqnLw72duo7Dntvj+Y7oP1CAu2Lquw8ZSJU3gGcbZBdBaC2CA2TDgY6gm34QqUIm1Vonip96nNBK8j/vWJN
# DATA owLR61UrGq1Q5a7VM9qBvNbaR51R2OJbCOLKOBiWjIIOo6xFOlIAq2Cn2CkuLat2i786qt99O4mwboNdihxFpEvQqI8eAsNw9F/O
# DATA c7HaYZSHOzSBxCwwXLfsolg1hchU+EnVQQbewqUgTx7A0LTUiqga1GKya+f7PtaskHPCd4WcC+2uWVSh3PH6hekTwjGql2WUBimO
# DATA k2F7trVaxPSpvPSEs4hbMoxuv2Nu+VjbNGb1X87vfawEqQU6PX0O8+SoQX5hj5dMxmbVj/KoxCexAoFFsM0ZpZetq9eXhrvTUg4i
# DATA 4NaHDo+lHfSPp1+e/uH0m7OfnX4F0Z/T35/9ikV9oB70M9bw+Zx+g7rQr1fFg1YePv3T2a8gN/Sz0z+ffX76xenv6MdfsgbR1yWP
# DATA Pn15+nWZnvgKSXt8zzd0D71DpIU2iglR6njLF/QGutEJCj37iPqH4C/jdWIeTZRa2LIkC4K4JAOt2p2ahEfQX9Z0zrLwr+zVOPeE
# DATA SZtzKtM0Gm/VEHpjFAirgUUZ7nSELHSthoSbVhJa1y7XpybEGwJG8czc+LG6sF5TaBhlw/Tb0dxEgq9YTUhEjRkvSKzIUvR52XWE
# DATA dmmxK1cTuueJ8DqEwMvzRS80LS8R/Ah7aCee7ASveO/FZAFTI4RIjXgMvndQemCNgDk8AMsCtdklwOexbPpIED6csB6jBOsYfIlY
# DATA I0hii+JB201yM4hZ08+elnTQ9iI40SDn6S/i6bVO0CUd/MsROrsp534tvn0n134xz379jl3McrUGso2uN9dbrkMoKCsZSLQogXQ1
# DATA z3NE3LBZU2/+0/ldmLLzISeWE9ENCAWYiH9nfRMsgbHaitoSym+ZBFMqXWrKLaU1yYvM0GRGQ9h0vpNsEPDVHAf5UQ+U0jCh0S5z
# DATA +pEs9+uFLSTDZHIsYmQUgJJQqspIIi9FULlkefoYMj/xUKSL8SIyRO/+HMWOOOIRDT3qVQ9EDeWEBgrsGUQf5A0GCepOB0SdepBT
# DATA D3LqQdeoHrSbT9lR1Px8zHvD4P0y2P1JobvTDnLaQU47yGkHOe0gpx3ktIOcdpDTDnLaQU47yGkHOe0gpx3ktIOcdpDTDnLaQU47
# DATA yGkHOe0gpx3ktIOcdpDTDnLaQU47yGkHPTPaQWF1WB36l9QOqnXq/Wb1OdIOWl133kk/6MgUmXcR5rVmBs1wMKxu0pq5+2o/SoD/
# DATA RdjHl4IoYZ82kzQwvUGtphSGcre3qo1zbrd0fihtj+7x6LdyrUt/q/Rvt/l9uj6udat0reX5tQZda5Xb3bLf8EeN7ns+BIvanVG7
# DATA ManVm+VGc9Ral5OGvynjSsDo9lHOgBp+DZmhN0zKNa96LBI9W6oxHPa6rfUSSdUV86Q8N/3qqNWovodSN7rN40Z10qg2yo0qfSpK
# DATA EHWDdq+1Lmn/4mpAYvNaDUi6j6UGRMXot+t5NaBau95pdG01IL/a6DQHOTUgv9Ost4JMDag3HDQGA6MG1Ky3e50wUwMaDvvDTv+6
# DATA 1YAUKFkf+NBlLWAt5Ymwca28HYV4dDPcTnZvUfjHTJTWTYp0GA1z3VKj0mD9H5/1f1bXo1r5TGlwYw3Tgl24IFTjQVI+wtQYehbV
# DATA QXhUstbe7c+e3509LH2rXm22Wz0O++2XNqfUvWBSOsvpLOxfVJVIY15ED1cglbUit3lxXC2FS0y4nNIPk/BgECQPNmsPZTVcsrO+
# DATA GXMUYK/YEGMnpyTklISckpBTEnJKQk5JyCkJOSUhpyTklISckpBTEnpplYSU0s9H1rGu7Dx3/hxXUYZHdIPklDfVkVYXwo4AdCOo
# DATA 8/QnFRbzeSOeMAH6yiFvPt6GpSRhqwpwUCWequNrmpA2f1BM+qhM5PRJC3fG2Z1xzh21cUed3VHnSx513kg+eD1HoN+OmOuCz9Jy
# DATA CLJ4elYfhX7W6DZugo9bOReYDtmrogxHKff6k/Moms2zZsDKrhiS5s5abu6mTdJcq1XzNM3NLVTX7PxA6aJGL77wqmBZw6Is92QE
# DATA 1/qhV2MeTG0K6RYv93xIY5+SF2I7efV2rEgC1zzR4uoi3+Ld9uZJ+IC5Is99rMkvsmHABICG6ZPzz96W0uxAVP2Wtk+YrAeTfX5Z
# DATA qt8Lg3QB0mgcrO0HSUZQfX8ulHw0ksTxXG6QY82g9QmOQPaMeNQJ+ayK90N2buPwmIwGAyAG1YlKm7uxEqeJE0M8lMQEJyveh7wA
# DATA INBIHmC+RUXsR+5kiYamhojmOfpqiGnlju3LOVIvWeCMN45cBzhgDw5H48/BH0iIjWyWGz+l2dkinYXCf8iM2cF0MYQjTjCXkgSh
# DATA izSIhkNcWfSYTz2Cn6bEWHZnHdZTJARUhPnOBNcvyjlfR2/t4KsFXx1efSnw6kW5rZ8yZQ+va2cLsNu5re+RN2LQyACScWyaUVGw
# DATA jkK6heP6psl+ngu+i+ugtV616yuntl7L6XRZeuts0V/DMUEUCvuEUBZlm8tIrRn+LAnSiKAmLwXR6yre68IbRLMkIasJgykgyscg
# DATA ERK6lxTOjWVGRcGRzQ0wilBXpImfCcPFhHkI1D2gN2jFkIsZzg80EYthdTLh8JeL8SRXMw4MOTBUGFNdNM9F8/Jj50YU9ZQJDVkP
# DATA GMLF8XgsPPtFwW7VT4I0o/CreG+LTjejpHX0fDkuv1kS98MB1LiFii5OPluEEst5En3ue5ERdTZqvHPyoFoTcBLNRWpaPKnHXC6c
# DATA gwV38qNgcURe80Nyw1otsMQJCCyR5R4l74ABIxgOERTjUEkW8jR++p0p/P1c9GsXSi0inPTCAUjQBmEvIY8sqsjsQpkEEDuUtkpZ
# DATA i/fP6BlFDjggU0AclDkFFTRINboAcxziNYkESxX5NGGAwTjsBUnFexf4CdkkI6XKDZQQ2CDAAANJhN5YiNdGTIy3jsiQP6YWa6GE
# DATA ZFOoXn9GDR8NwfM2CbH2F/W3ipGPmNWajWc6RwSHo8imyB9DlCMeDr0jclm6iLJP0hsvqFL7ARgb2Y4hrx6cBEsJTOl8qjZMdViH
# DATA q4/9ACWjck71kgoDN+JLzMJ9qGgNQYWZ8MkCZbjGnHPCGnPYD+uNeD3KQLgx6qxKzZ5GfAtowlkfPCOqBuGU6VkEY2IqfARlEqZ/
# DATA isb0c0nHobgAmdhOP0iSJTM33qM6CzhupxIShXkRj9M6PscBU/JllfR+GHGpJE6s2C8RkjuK44EVbpe3xtTRyBsOpa/lm/ByYt/o
# DATA y0tmfaQx5rULi30jb1ct9i24PJIOrvgLoymE48PBNYh+vw7Ne0UXqraOXIPG98cFFtJreROLe7+LriFjDPk12ZaTimLO1b6NTwF9
# DATA bFQSsUI0C6LEe4BocbBauutUFH8xpjqWuEwcJIMjxNZteZn/V8nIfMOiLlCH+dI7/er0X84+P/vVqp7MP9N9vz/9rUi+8F2s/AJV
# DATA mG9O/0gfv2Atma9KntGX+er0D6dfQK7mK/xU1k995dHXL3RSdBu98Odnv1DiMpSPs7/zWGPmt9CmgQqNE5V5DmQap1qzayUWNwtj
# DATA SEArzz0Xguk39HxN4h5HvG0bTk6JhjF3L9MLZ8pdxvFR9rQrXEwHW1Vm7vEt2ZudxkxuNmdGhptWmVltl+vTmOECmru+ByJxquvx
# DATA sHjfANzPRtAL+33nSbC8SmkZ6gMpYexECMxppgE0xjMxNIQTl9neVFeuKmMGoUFEMJ5P7AnUIfiKp0ByHz302C68D3l7gIRtj7A/
# DATA ct2mctE+BEe7ZvpGm03DOXOaY+8H+fB0RUNmm+Vtxikrfehp6cdsy75Tj3Eu/YlcupaTuZQnfzlisjfnxa/Bie/kw3d04dftwcUW
# DATA i8XOtk0+xR5zHZIyxYJmyjKGcyLLOdVmGCiJGYTfmG4Aka4pNWkqq7UohtHPELcK6YnjKGG5GDSWlpWhkgcpLuLIuFEUxmqoONYL
# DATA iMgsgbY4tispHsk2M0wT6GNvLBG3oyTk8wBS7Xqrm4qtk/cHFQJ/P1eP5BD+n6sksTBDXmYkTJxYjBOLcWIx1ygWc47P2E0S/lxk
# DATA e6Pw/FI61U8Ezp0+jNOHcfowTh/G6cM4fRinD+P0YZw+jNOHcfowTh/G6cM4fRinD+P0YZw+jNOHcfowTh/G6cM4fRinD+P0YZw+
# DATA jNOHcfowTh/mmdGHabUbvUb1kvoww+HQHwyfI32Y4przTuowdrXUq16t2R7V2/Vjv9v4Pn3P10iv3W43BqvV2fS9WqdKFdo+9hut
# DATA 79P3/HNkm52e0mXhtpS2koZbig6Ln+OVaHTzbdxoFDLSC7vtYoK+X79sgoNq12+3VhLs+Febw3qjdrU5bIjpXF0O7UahtryCOrQa
# DATA 5YIJbmhlq1GuJId2o1xJDu1GuZIc2o1Sl8SvrqdcMMHze8qV5NBulCvJod0oV5LDXKM0G1fbUy6Y4Pk95UpymGuUq8hhrlGuIodN
# DATA 3+rL3Xwr1+qFFNWFRNV+0fm3wnpBiqvVbQSNtWJp60THms26JTom6SdGEswCKTrVFf00v/lkCTQ7XSuBZvfiCeSK0G09YRF2S+Ai
# DATA emaC0bSemcA9S88saLQa9TCvZzbk/9l6ZvS1Gw5zemZhZxD0BpmeWbvXajVbRs9s0OrXgk6mZ9bpNwL/2vXMVNRDbWgwMyEJxhOW
# DATA 5ACFFb3Qi9Rmftbhlco1i/75lIs6Zt8LCcRGQUlyUtiLsiY5OxDJizz51NW67/nZMNOX9bvk9O00OT4Kd1sqau6yOG2lWlx1tmMm
# DATA 2kbyYWdfJvIrq4e1urVIrO6t+fkojDZX3mM5CgbxCS/EYMWt6mmbs+q2ywELnhWb2dyG/XR6Eqtqu7pZA82u03MiGlZtFWySJ8u+
# DATA E0JzQmhOCM0JoTkhNCeE5oTQnBCaE0JzQmhOCM0Job3cQmiPlHVH1HB3lJQZPlOhS1wkdRFH91ARcruwbt6hgY1sZg+mFd2pHkav
# DATA 8hOH0a1b+49wkW87jIZ7J9GU0BXhsOVsHr8GEP8hRDEmP+J09h/pHjS7w0JrLASy1/C7jW6r7XdbtzlL+9/lPyoLvTvAgD+k2Xvd
# DATA l4G3tn84iB/JO4qv2OvtHz5m2sy93o+rn969Q+/aPxTKN1z4Nid9q3b4OCSwrrjgrLyI/hsnuKfysU93K/bR2YK8nhr2Hkv2YBx3
# DATA 1M8/iaPpHo9WVIPQh0NnuKV+lAXavb2g1KPmCG71SoQeMySvSjuO7mxEs+MIDTOObIO8I92D2o3eJGWjmSNeyxhfZgQ4QI5+P8NW
# DATA gulgbxztH0od5X/nVWmauKuh+G6tup+/AS5Y5ecN3FuR09NkbI+1ZJ05+umYVRyzyiqzijkM7NhVHLvKBdlVNpJiXwPryoeg49IM
# DATA IOOY+T6Ys8sQrzxdIq+bUKdjKEBXJRLkxUMuzDmydOqhbERS33NssiuKdDVLkK5ly9HVtojRMXyB6eMD5h9oioIYnbonE6PTD61o
# DATA xLUkqYcCkTZrybFPegvR9fPurAkbMCHQ825kht2PTsIxDaLn3OtX1b1TgsCFe3eXrmPzRi/nFn1uVev+Sms0iD9KCT2EA0O1Z+h1
# DATA CGQZWhyB70WqHVaS2422h0lsvDReJNDyHYqcCvi3BTWCwyHTp5OoBYHEqaLxoSIuPXXo3pDF0DtX2GJG9bs2/w+VqU4NM9aNwojM
# DATA rk1ro65qgfFOanMvAmNI5ksc6HSgcxV0ZujCoU6HOtNz8eRT4/q7z1JDnEkOcUNyFOZvQKcRJJtE/SS2KPAWjFAV/11AvWvah7rF
# DATA KvedcYpZj1LOUIuUMJVcP55MwqQfaR/IyDUJsdKCjQs7c/9xyWZ370u0qrdEzCzELhO4USOgJNq/5Eyxl2IN/5Y677YKUVV4FpbI
# DATA nxQ4VZhD/5gBIHOFDz5DOi3kdFT+ZLlBCAd15tdiTxPzhU6Q+pxHntYdZqC0n1oBdgiaoi9Aa0rui7bhQA3O32QAt+mufgzFDeou
# DATA x3zzG9nXzc+wEeHuD/BhC7oUx6wRnoRQbUgCJ7EF3uVaGHs+pEOro52ZpAMNSka7gyPWsrqj6tKui4IcEO+GMf1cgsFsTcmCb/f/
# DATA 8/P/q2VKUcy2qlkFxRRVJRlIMl8KGCN8x54JmjwaSbITomlfGbhrwPNF795gAGo8elq0gProbGT9PFFk/WRor+BBhn/iHVkRRSsm
# DATA A5vSWyre68E0UwWcDmRSKj+9DUUYvKReJSdrVIL0sZNL1WvBei5RvY3N1ZuzRall4GXB8FSQeTDW9XyP9WTIScxKUmt6Ys21FmAT
# DATA wDyahLYo22y84NkzzS8XguhZAUlF9L170QR1NSS0lo4gVsXQG5dqPr7O4pQhesV7C+KLeM0gSvuLFA3EKcmi5FXUsulvF63fzXWr
# DATA eq6uVYz4NPTO8UHX6ZvY2xN49f/4TR1aSQOqEyweTKFnfgL5ILKtBdUdtYVM8VOvRg3aRdBC1l/6Ic1BKt4HNGTT1PueGLaYLxSg
# DATA WCeJzyt6CG8ceq/bd+AMoYRLeCatNnlVvO/T15ANmdr/ygz50lW8fYTIVfPH5GhpkkFJJLqODZwdUscvC59TpgUG7kCyLxjTTOpQ
# DATA VnxSGQvkbhgp4jSBkh7HhFAefB/cpTgZmDJvaWASCaZalKokL6PfsIQieeNKP4qE8hR6ZMdRTD1EPRzIyPNsDB6tCw0e/20R8cqn
# DATA dt66EaSCyX7Jx8Gw2QAZA2lgJNMhVLuXjqMZ1Sd3Dh5bIHTG05se85vqiCAYVOHVhYmVhybvKJxL03EVYiExjSchLhwtQh448HQ0
# DATA lYkKjUvzKxk+rt/5vcF+CZpIkTFtMyxKWGN+EsuALFWL0TgVCU0hSg6jhLzbCVLRdsw0tpFh+KXpOrp+ono+YUFmdcY7aWjCaUUa
# DATA rY/V5I7SxhOTGAu5PHfASMGyEzK8ALMWKzcPV2TZ2IYr5opU1l3qYGqBVxMJi/8WqGjBV+puI+540iiV87SeXoSQSzbbciEXF3JZ
# DATA o6DgoiwvfpRlYwDlmVJUyB0VWPWUY1trwRtHcxxxZiYUlsSEiqXyJhyCyR7k8yRcsU9bguFZ5io/Tz/JOvghq5J89OXuqzSQFvub
# DATA PvqeO17XkbN81rl8uRCMZTgsykmsHEmX/tuPYR3ytuW0r7OiWB6zuJtNZs/tsUaYw3qOv3B51ErMyL97nzG5MRGIIAfTpVm1+n58
# DATA AjnkpbKd1zy+sEB0ilDVa94bdH9IgynAEEBIhoRfwyQsmrDBTdMTmT3MsdHO46Vj5t+PlKKr1qaCGG1A2Az6uOAuI+DVix+GK3pR
# DATA eWt5O2LBTA5AUnUs+nMqpDT7y7DkZOtcxqzHbatc/hPLUv5vSE6e/dqDIuXp706/Pv1iVeGycOefM8FL3F/yzn5G176i/35z+rV3
# DATA 9suzn59+iSdw71e4/Q8igUm3f3P6u7P/DvFKjz58Trf9UW51OpbPAWTzUo77J+oAohnrUWienPNIUPFkt7yXLmTCKhvyWbdWHuQO
# DATA DJ/BzoQjAlOZRg0xYeUOhzgZlhZGvHl+i4rl60IDJlIZTsIyD+Gk09+0gGWhSa5PvRI44Nga7pXhsQq6/FR8QpmgeeJDZZIwwSki
# DATA YlcqaMm7JUZByvEaSP+oQLlCME7UctcWvHJ5y3vApUeCVYx2dImHzQECbFogyIxZArTfjIbDqI8N+di2LDtuQq0Brm+dhpQG/ZxI
# DATA uH9F0XInG9wMS/K962npWu5UCCdw6Xz9E/h6LW95cRf/kkRobsi9X7V338m5X9i335hrF7PMVUMmc/nU+s11iFzmyogpeZAvGLaV
# DATA SgGQ7GQ2F1c4SzD0QKduFPQiXvibp7rV6ImjIyywPCAzSGUeT3aslrkx3RbPbDzwOCKDxPKXKPylYPxLdpW4RDUaTUBMGyj/Yxrq
# DATA cYYNayBK2lHnnre9rshKKksq58CCLAhxLpkiBamgDlEBWPlMy7MwKTOqoxZYTHiUPbRgAm5ElssE2DbCBqeB6TQwnQbmtWhg7uxg
# DATA dprJXAAP3xy0vwyyvyJg78QxnTimE8d04phOHNOJYzpxTCeO6cQxnTimE8d04phOHNOJYzpxTCeO6cQxnTimE8d04phOHNOJYzpx
# DATA TCeO6cQxnTimE8d04pjPjDim36qHrLl1SXHMbth9jsQxcyvPOyljWlJvtWamsljPq4q1CxVel9+lxvOSZY1Oq9peU+GQ3Wz5o0Zj
# DATA Um40vFpnJFJnlvBYUY0sEx6rr4i+Va28FiTVVvJabW3Ka6/X6jSDlbz6PuW107qqvHatvLY7W/OqxOzW5rXR6/Cv+bzWa1XPJ/u9
# DATA mrzWO1diA+1+pxXUVvLaqF6lDTTaV2IDg3YwaK3aa6N7lTbQbF2JDbRbnV67t5LXZufJbcBKjlJrtNqjVr16XGt9v1OQx6UBtd+8
# DATA nIgdjaVaxE6GZUvErtGiYaOzg4jdYNjMi9g1wsagmonYNdutZrtpROz6nX7Y62cidvVus9P2r13EDnuoyrK6ob1rw9Kvs9TqOow5
# DATA s/svpktXDLrWs6XWlgRdOWU+p7JbLLW1LZaq54RZoqurMirWrKcZmCioKVe3uaIOh5gaFpzkP3X+3ejCRVOyKa8jynBiDI28Op2y
# DATA mnUqe5dTjJMVA7WIu7YJTGivGC/YKDZntcAWbLpqMU5fzunLOX05py/n9OWcvpzTl3P6ck5fzunLOX05py/n9OWMvhyzNyopOY55
# DATA UqG/K1/58B59va1/FaE5BpufvPKWOv43MCchcViPlcxYk60fRuM9Tp2V1YQ/M618Qv+b3pvjNklW/aAE2NQ3FofR6Q5owu3xCZ41
# DATA id8upsLJWI+m7BGM3JnjQXQH7TcftHcH7F/gA/YXZT98Zg7eZ4Gt7WyITPLGp1mn5KEIWYBgeUTft3EhPt1z+s/ZidXz2HeyQOV1
# DATA cCMWWAiumBixyONwDiviPSXQw2QIVKvUh1JOzFALfbBANIZ3MHhHC4iC9ULWBgss1m/wHtBkHX7ae5uuxiC51+yHQhPFEg2KXYHs
# DATA NtYEznKinE1dkTeg+vlMOc6h98Qg8DRsLnw4k2mFYpkush5uZVIqdDlEr23xC2bdvh+Tpxup0+qy+VWTb78fgG7R0PQn4UmQ4EC9
# DATA IhQ9CcZyND9QBuqNURDWSeAAehQkQkwhmc+fh54HTJL6g8UcRTKHoIsc5at51LVsVBum0hKsYsMDBDZhePgyCANDpR6kzNKgiLUC
# DATA lqfh0+rRfEv23oHqzQUyh1HEZMwi0tCGBALMlBo/SJSAQTxOlR6jUdPhZJIH3glGIc4vTttvyeQH8po1lfgSnVi3U3EY2WHkIkYu
# DATA WJWjpXK0VJdBxxvR+LXRVX0v4j7AICFQRE+awYZq7IHFXXXDnIg3IQ4swR0WwQF6TELUHFgqt8sD68fM6GQuZAq3jep5EsH1qgDZ
# DATA HVSCJeoEyV4TYOJLHBLCy8/JsH7eZNhcyDLcXJ9hyaPKcq2Y5ermPHNozDZdmNYev/i2RKb2z63mvAqz/p7l2V+b5+Zls6wDZnTD
# DATA e+tjbufkOEvAZNq6ZNX12mxbuVbmozPdzOV5oyDy64toPLA8GkaL51cX+T1xw+LdgxkfveEFbD2XMsLJPHrxKRHFDiXFH9FDIfS4
# DATA 7nnD8IRD2hw4npuIKniw1hDJHyVMVGf8/zQ81ppXhgLsh2pc10MhBNcCyKJj/ywD8or314QUBjzvoZHRGmYJ9g+wM0hY17RGpoSy
# DATA ZSDlzkIlkjcz9MCUjqYZogMXzTdN2V5gEG57VwfCHQhfCVSvoC2Hwx0O3warnx3aWOXsdDfgGBj6gs0CD7kd8lWmFx5nrk5RlJYy
# DATA FlN2NYbgFHyd2FsFr4PEZ0LZCfeqgojoc0MRREkXkcjMyGGQTZyrl1ZPzl7KHRsU+D0YhZ5FkHceOP3kXfSTpxxDxRMSTd18p4ST
# DATA ZQqBT1uUk3VY0Qr+QcX22VdQzmrjgjKSH22WkNT1KiKS93KRe4S0yWQgSpuEaKaCYGoSHlGNmfgsx2FFEov+M8TcWbHPkkWmfCPd
# DATA Np1HNGGWFQieK1e8N4IkWYKUNZ7mw+NJwJqNjFrnyVJFiZmUFXsgE8kYYubxVMfJ1eTB7qTZ6o/uItnqktkDKV5+S/FN/WoWRbrA
# DATA m325YwbQODUzkSfSCs1M+YLN/NbmZtadQjWzCfpnSzKy14JHDN3Q72KIBcgJRJM1IcSuVzlSS7JeuACEKZqXXiTxdByfjJdCCZ0w
# DATA szEGV/gis9RDbc4b+DBAjsyo+ERNuL1oN9aIuVHmgu344RYx42y80j1WpEcURXISQouVXM50oMjAuSW1EljWTwdRQLPACQPUYThf
# DATA kj9doI4jFbwKdE9WcmNmMs+LLuRdM3201CzhkPN9iBkpx9w4AoYFwkgE1564b24r6I2166XH4Ps7j8FksHO6RdR1Q2/K2tvpg+XK
# DATA +Ku1baRZgWqEaJpBxiicROmMua+9d3nEDDhKMA6SI9BKg5lxmmqd+pM4kfFV+ooMrsMAEskIC1xJv1xfqmd/WP3+zsOq8l2Er0Cv
# DATA j6IGylENAq1gbbqkrHtjuIw1WBQcimgLn44DOQ6aUulbR0dThHpkIqoRJgIrTA0O0JnMEuarp1FXmpnzcRV9b4eCPRdD65sXGlo1
# DATA rTuAySAJTtBBeHfCOBpaC9UquKbvUOghDLAtlCoHtPeCd2w8gxkNN5aGPP3FvOJxyM+sZavtAf0kmKHO+Uio3k+hI2RP1q5bS3ip
# DATA Fr1ZAe8nitC++DHFTAKzH5K3j/ppXgLzy7PPT784/ePpV2e/pM8/g54lZCv/SH9+Bh3Ls8/1xXWymN+c/oH+/+Xp12d/z3KXZ3/L
# DATA oph/FElMTvp3dOWXrJ/5NStneme/OPs7CGie/YLVMSnt0z+c/QMl8Qv6+2t6J6WAm35GP/yefqZ7/oVe8tXpn85+5WQyn4tAKbal
# DATA YbhSw6KyPE46PZBYFLuwHk0PSvz9CJvdEUXtQ7JOCbUcBxy5CswUwcRcAw9RuP6o4r31cDYGfKHBFI2FXCtAk7EDb9XPfGNM/kt6
# DATA IvLnFDTtGKoeM25aQXOlUa5PQ5ON0tyFrYW8pq4igCuKm2TaUWxuv89fPZB2LcYgCbtKAc0olawgeig7G0Oc+Q2gH7QM5049c5e2
# DATA uwblTF4l5dXyaIKpLlIzBqCGp3nIR9T6sGM+1u+9FwbpQi3fUo0tIArF6gpoORorTew5ZZ0hbx6NQxWyTjheTgBpsBivymnuZpKb
# DATA kU6xrz0tRc3dyuEkNR0uuA5coLU2LwMHXorl1BuDAlePBHYCAhfCATcHA8QuC7Vgy20+a33qOnQ4C8XnQiNMzdqFJjNF8U3NUJxV
# DATA zjGCGGOlx2kfpOHa4qVnw/yXCfDpt6EyJJaj5SvTB+G8j7j3rnKcmce3EANlLs3c/0RwwgD78sAaBYYayq8nKfLJmhwe4IVvyls8
# DATA KKs4Pvp5mvI+Mo/3cAkW0UFF8koorsSjlFonb5TgsFVgltGc9KaT3nTSm9civbmTr9lpCnQR0HyTU4DLzACuagLgpDed9KaT3nTS
# DATA m05600lvOulNJ73ppDed9KaT3nTSm05600lvOulNJ73ppDed9KaT3nTSm05600lvOulNJ73ppDed9KaT3nTSm8+M9Ga92Ri0/MtK
# DATA b7aG7WHnOZLeLCw+7yS+SalH5Ba9vtCMdbku+0tRN+xmFes3hIeKf/Fbef3C7mAYdlZrGZqAfn1U85uflTtes+b5Na9W7fKferPc
# DATA aXiEj8vderlZbnfLNb/l+d1y2/dqbfpSzzdGq9NpdkN5Rz7PfsPP8kzvy/Lc8rMsi7KoZRjNeitclbJsd71asz3qdMblWpWy1/6s
# DATA S5lt1cs+/dDqlGu1TrldbjbLtUa3YC21sB/WCpqHvVYwDPx1moeNdUVpSO77KsdtS4SxYRUlb+ODTr/fW6PIWOt4db/zWadVblBJ
# DATA 6l2vSmXqeDW/+lmZ2qLeoBLWvIK0YhC2G621eWt22lneKGGrmruWZVTzapG1Rr/RuoRSI3c9rdQovdhSaqS89Lu7KDXmrkCp0Q87
# DATA 4cBSagxag/YgU2psD/xBYCk11pr9Tv3alRqxt728DdKQw7ViXIKNzUMaydiihCjlsFaYETc63/bwL0ENj+FGloT2t9YSo/zKcHLH
# DATA qL9v5W/tXIJTBKGwHfOv4m6eg2hoemgB8FwoVLX7xYQVJfyViUIW6qRJdUL/1uXf3GpVo2lkI9vNb69VeBSwSGWWOV+2XGotYK2X
# DATA cNwo1XiuMWg8ud4KpFJ8u/l2TqfQNDyLLUyGnA6k04F0OpBOB9LpQDodSKcD6XQgnQ6k04F0OpBOB9LpQA4DdO47tbLoKcqmY4g/
# DATA EprRko/39Xn3k1DFM1nucU/JReICnpCkYKpvY6PfXo0lGfsT0X7MJaLmqlYqcuX8ZIREFuTJ6ji9HLX3ZlHYD/VpRJyRQ/ywh/bI
# DATA 60BmJ2/c6XB3Onzn0+HFI1ruoLg7KL6dd/uZOUB+P3ooXahE/mm6xJJ/JIcsbeEbc+TRIk1FlxnLoU48+2D11DOOgvLIq85OD5GK
# DATA nMxMg3F4Qfpsw2opoUfu4nRzPEFo1D7n7Zizd2HO5h0lbIr4sPk+jJe47Uf0dwtnNjnFucgffiAfnwe+bFMHFySJfH0zSaSqTSGI
# DATA fB2nOIc41g2nlPFBYrOMR8idTAXnwXE6H7qsNOVZgsBzHA3lBHM8ZxWIlF0TQlBIxhuGZEdjACKasMRy8JhLohVRnoQ787JV8saO
# DATA VfKW5gQln6wr5PVgDF4B5url7FJn4gvmzLUs4TCtqDdEdJmeRk3xAgnP66A5R64Zf6gLEvqL5GQ+EpteRcXofnDBevnR5nqRHqUs
# DATA ZTFgZJLZyDRIaE7qTWlO62GcYWFQULdiQQI0A5n4DxANm1Q4FYUyEBKkrCNCn2cY74+XGtw8RRv5rzvayAfxgjksfrI4yupDs03P
# DATA NPt0PBli0whkGmgQmGF6hQ7BakZKxmhAUIOcWZ8qbjyKFzjxVvE+woSAuRWYKUFw3dE4+Kkh6nhC9tlsKLxg/XywhXtWD6pSQzS/
# DATA 9mb6ktTQB0l8DBugMtPs5ig00rG8SY6MJlj0wcJxb+otpiiuHmFAEMyCqJBlGoN5H1TRvLj8FPvNhzv2GzZqxdxiSdYyI8MkXoB9
# DATA fAGmirGAh4TPyCLeD1WswUCPLGBajmQoZVhmE/EGYi40Xhfr42apbF8WhoYMZrtJuJuE7zwJdzPuF3zGvXEy/UxTtvE+FrOjRVRZ
# DATA eVfL3VepQxdbWO+/RHHNtrqObKW0NofKhWDM34r0Zyv7IsVg+jF2DsnLltO+zok6aXz3ByvbKvUkf5VdznqMv3Bpcv59nFP2gvgE
# DATA a70w49iAzJMm8Dq+kD3ER6fZ3TyjvHXPE53TjsS2ntlSJeabAw5mA9UWoPafv/lHDSP4lSNfqOwEQXrzcDzmqYsSmhBGr+8Bf6be
# DATA kaCsYM5qEQOwsNGMZbSY9HRzBV4yWs5HE4VmGbDy3OAokp8F+TEZGabNIDWzOL883vMIki5FjVyi2krCjHDOsAHqFWiRGcqkK06C
# DATA ZIVTN9+gLGpkgCMrVr2EtFpWMg61OdS2M2pbsTe3duLWTi6B2DaCw+sk32WBpqHi0Wcyd9Q1L8TnOHifPiH8NiCAc36evdaysnQi
# DATA WJGx5SB3LbemIUv9dPltGn/57Ddf8fb6k/OE7vWjZjgzF8wKgxwQKUrG1/JC97ZkfLVS27z+ojYU2JmVS7vk1jxssptdMfntXmV2
# DATA 1cYL+v09zf87j+c5k9j79nnZNomYbGdXzqnmqpXv+tZsK/hqFsxkVyqvconJh7zFw3SF1JKIgoXdfVXOBKs8q+3JdlAtuyTjTyRS
# DATA VTPy3QrE3pYknlD8SbAVS2llQ4DNSv3D1OwvQecz4PY9CaYapmaWHD4ZReMwGycisNXOsVcnYcpbs9JBvTnMyJuZHlitcALiysYV
# DATA 2fpGULdgAnqnlTdQUn1mNNDcwRhSrbGHSrWY0P3YHpylw3zS/WAK7uAZFSDCOcUgmfFCL0eOIUWOcOXJKBQAnw1cKBmIpnlc44Ut
# DATA Ah0VT4nZoYSGaDpdzGjoUfzBeXLp21zvLwt6tkS4eI7Ocwhbh+s3rMH15dnPRe8KylnfnP6LkuaCOBe0uL5YVeD6Z7rtKwh0ibTW
# DATA 6b9a6dAnFtj6A92jRbb+dPar038zKl2nX9CNX/G7fnf231mhCycdvNPfnn55+q9kNMHYCW49F/ifwb21dQNSgUkMedcJxgm2N4Nj
# DATA WKk1BT05DUnM3kcj41RYv0+YN1yWLjTtdknphh6hs4+CHsYpma0LGzbbDMjOeyFmCNvEtj6mu0yGnNRWDvpnI8NNq20VWuX6tLZE
# DATA 7dvoP/GWbOut1p0/Sam59Y15A7tKia1AhK20uIJaIJTCOHmtc5rryqW1PggIdOJnynWzWqpWq+w1qAJoiKp4H5ADMaiHFSx40jUK
# DATA ZlgL1jv/50HvEJkUOerUiFCgucKH5AhwtqCooXWuuW2GKfnO87TEs84tgNPNcu79qt271sy6uFd/OYJ5N+jRr9qh7+TPd3bnN+LN
# DATA xRpzRbdjdM9SH7oOjaxcwVniJ1Wa7XYxadIdpGrRbIBFsx6QeYCdxCUqaARJH+o0ERVhHEFLajrQrx0G0Rjxyn4ArSLWFsoXC942
# DATA MBU9IQenF5ijaTpDkRAipR6yq1pWljJzBqTyPso/qzTxVvQR2RzCK3SRz5TzaXOOb0yxwsdz2AUrRM0CCcDGA5bMEliQmrPiVKL7
# DATA SwJvDxEpiwaBOskeCjAMU+xDjNIR1jEDRDX6oruCckVDbEDsj8JJ4PHOd1bhmrEvclJaTkrLSWldo5TWuT5op6nOjvD55mYBl5kE
# DATA XMEcwElnOeksJ53lpLOcdJaTznLSWU46y0lnOeksJ53lpLOcdJaTznLSWU46y0lnOeksJ53lpLOcdJaTznLSWU46y0lnOeksJ53l
# DATA pLOeGeksv9GoNi8tndUYtoft50g6K7fqvJNwFlcs56XLFSfSTNVajo6iVevkK7ze7W6u8Wq921gVcur6LEmlkrLEpdrVTrfbWycu
# DATA VZdE+lHCFFTqZS1LW6rO+eQDc528mtSgW2+31j3fbO70fLfXbfXWPd9p7PJ8J+y1g1qxEiZ+o+75fqtMht3ssnn7k3qtWa75NY+v
# DATA leVauVarl2uNdrnd9mqdmp00bxgtyHN1Bp1Bd10NslxYwfLbXa9Rr5HB49VeddStFpIzdbeSXPcSEljchbQElvRGSwKr3mr12v5l
# DATA JLCqYTcMLAksnxJqZxJY/qA6aGQSWH6nVWt1r18Ci2ZCZfp9p0m775OvzMetcp5GPJ5O0eMDckb3SWM4BT51gXUCiQ6trEvEW4wf
# DATA FUImlg9YuTsowH4DxTsKimcPaK9dnAeum/PpKGGHo4SyOog44ZrFtla+EPmFAJkjevbERwG57AnjBtes2BVluNZGfLSh5iMMm0S7
# DATA TPBYZQdxY2v6xd/Pqaf8i1ooDscVc1tPNj9v/PQ5r9kwhdss62UMfCc5rm3Gu3laXzDmdTa5GJ87ueQsOJ0vp/PldL6czpfT+XI6
# DATA X07ny+l8OZ0vp/PldL6cztdLpvMFW1An5MPBoa36NceSKVcESndHbD1eJP0QBsJWdRgNGWSqjnm3WQXgmY8gVvBWksTI45sKeaF7
# DATA EeShMTo5kjHZvPZOAUxbcwKGsCVMLkqi/oVtjdwO+6I5ZhKh7zRUfPIK4xqB597b2dF/wtHLdM1YsH/4mDH6oyw32Go5jKZUHUrV
# DATA jGlEFe/DsZX8Gxh8qLsipFrCOcZJIGeouNXx1h72KNP8kl9k5U8R6tJQg5NQ78cGn3onOLOo0Cf9xhkks+bax6mdsv6RfnltG+7g
# DATA NqT2ycp1JyvZ/qNcZoSMyuRBkzSqN+E0IPIhqP/wsQHzn7xiEq8gb/RWc+EWjVVQYaNr1NuzY5C35UZdG3z2qFheVVxjbFv7C5dz
# DATA XePtlgxN5vB6SojxstTZnmDo/jwZ05Tvb/5GvmIzIH3d/8535Ds9SnX6yStvscTDK/uPNiBvBbppKEzn9xmx70mjOop7x6ZwKTYF
# DATA x6LwYrMoXJTd/qmyK5gArJRIyPosJvd5AHO7+76m4eaS8kHWBagto80FeVOf3c+YBySXeGjbg/e53/I2LywKbXwqVx0CFqy+lz11
# DATA GznVPIR8NHYjwb1RYlJUCNSrt5PbP3NkE8/B4Wr+7xUrJ+RJMa5aN6HINbJWNeGiLFkfJ5GCbtGUtRoJuwHMGJYswwPCzGUpEPAJ
# DATA iMwmC+FwWHKcumQI9MUYlfGwocBLpsJob3F6gOMgYEQfD+csrpSEHEZnBS4luMVA3+OFQeYbn4YPOcarmDXO1TF6Mc7JmxQcuHPg
# DATA bidwV2DKcZxZjjPrAqhuI3S8Li6td4SwiQxbzeVVEIHNPFP2uWnGxpsguVeRBV25uuiv6p0YmnFc3wbWdImU4TIHy3IE61SR4zFH
# DATA tFkAAWvF7N2+gxDTIcY0+XSgLihELd9K8ofD4uq2H9dKfqn+KTlFnaMNlPIqqEbveoc/scnmJYjNLWZszR5aUQD2WbLhJPZ4K8kW
# DATA 4eGGAG/oHhbuXBEK3kgmb2JYmek8vzzymPIIvZTCSOsozhaG4GwmvaakKMz+a3Ac3JchVrGZQWFFh0HRTVQ9MN/byTTPhSasWQFE
# DATA WuyQnOLHIocJ0jORSBovVSDUdHcwXAkBFz19gtNd7DqZc8oK/1U801zwiISRF/35QqkwjaMJLvJGIxBWgSSO1S7A3ZXqrBQMIZuK
# DATA 2DA5m1pIa+VDp5hb6hV+EzpUcz5jOefTzr8YCDVzMw6iOoi6E0S1sYgDqA6gbgWeT5vs9f1cJ5nC0c2jSSbKdF+WSZkAtWSpAErp
# DATA vLc0DSIIFnF8h6uLfkdXGcTsq8HLyWyhwRHlC1vOpkvDB7kjgytn1+RGlKDICkDoKICAOiv1+5D5LTF4rInWqRPHa5Cq7FGAgfEn
# DATA pQ6kkIz+MQNX5gpTT0ByPuR0VO5kz40ZljZrFZmNDyz6I5/zuNK6wwyJ9lMrkBE7B+AdMTDKfdE2hIkeqWPJm++yeGxFxtF83ZJy
# DATA mEZHXPY3+dMW7JrXBpedBDZgUWrmm2Bjro2xu1o66yUE2HVtXFCA/dHjzQrsUrGiwI5JXKg10lXQfqmV2D/CllEqebJIZbsXW+CU
# DATA uVMVkS7mQFDm1CvQETZhBNhA4fUWBHQVY2rUr3hvRkywumCiXW8SpTx7lL0u2K7EKqK8CUSucW/llWFRYoAEEb0uUfpsTyxtX7Cg
# DATA C1bwf/79HzbXcM4apaKZ0jUJhfgXcdWoH82N5D3/kqkvMfctgWrhUo1n+tT9nKwtYR5fHF6dR4LP7w35UDjNDSa96GgB3UcV+i3p
# DATA 4U6kokT9MSCwzxS+0YB/kwn7VdToJW11ku5mq+8HEzEFUFlnVSfWgikOGGxln6+w2oKnehzOIYklu5vM0x7LeGD0YqGPJaRlRa1r
# DATA CmZAdAhCf5QdGj2pKdQGBdNBnr75/bcLGZ9onXHuqRSfLcJFqOvvXczgMGmjCXTGxHwSRBzM4QvquHkIAeg3pUPymoQYTpoZKieM
# DATA qh/iaAHXJ1XgFCEkTmguT0GmN4SKIrlKNNqVmJ4Z2i9Yke9ssT3lJKQOiyuU3jwJjslvnlAZdGV+qI4SjBRBdiBmmRCGCQepAgU0
# DATA yk3nLByHtIBLZH5CHXlqRgY1qk5o1Eh5LhmB4tFaVs3E5eaRonMPaf6rWbiB/Z5qvX60a71+xAp81nIVzjdmvVsthyXhEfaDywER
# DATA KkiqXAa8TcZebyjPU45VZMgwHA65hu1xIOilTF5NMzQO78g9ypwxmgrqizDY/kR2sxYqNA8SZM+iDRLMFakewrV6d6Ge2HGwRe36
# DATA o4GoP4rBnxUgXkotqRvipVh4s2X0qCVCW0Hvn06/Ofvb0y9P/+30T2e/hu7d2c8giUf//eb0t2e/Emm8351+cfb56Vf4e/qn06/O
# DATA fr2qqGenw1p5P2M1Pjz7zdkv8dTp13SR9fZEeo/+/tGjW748+3t67s9nP4ecHnLQS8KTspHe+/rsF/T31/iZFff+6KT1nodojVia
# DATA rTcvU84HEXrpVLYFQ7HhhyY2I8z3gGOEGAZg+mGkIOsb+P2B3k6ShP1opjBXusB4xL19EjNZ/1YlvTckX1YHcmJ6dpQGtXPTOnqr
# DATA bXJ9UnpiOtlK4odiSkJ5UrwZI5G15hieXItaNu+onqlDF1QVMmHE2ybhdOH09HZosyuX1BNYz2M5Dz2IMkvcrEcAQo9ugud5GPso
# DATA G5bIXOMTJeqjFc6ZZ02kf/nQARotmkxwRgdiQtTYRoz4Qva3RQa42KmelsTe+YVwGnvOzz+hn9eSepdy7y/JAsyNuPZr8Ow7OfaL
# DATA +PWbcetiksUasKT1nmbXuQ4lvWJR9aKIhFQDppsseMTUdonI/4pPLIkolizOyhqrMFkch/N4xs+EKR9ojwkuzUfxIN1FJu9D1KEs
# DATA YxVzRNWLCAFv3KXiTyJsMIkJlWHPljj6zFzonUG6SCAMFjDBKFUyx/NLOmyfhOg/XKIlt4zw4IgSIAIrrFSnjSENxiL31UewWuuZ
# DATA OTU8p4bn1PCuUQ1vF++x01xlV7B7o7j9MrD9KlC7U8VzqnhOFc+p4jlVPKeK51TxnCqeU8VzqnhOFc+p4jlVPKeK51TxnCqeU8Vz
# DATA qnhOFc+p4jlVPKeK51TxnCqeU8VzqnhOFc+p4j0zqnjNlt+rty+rijccdsPBc6SKV1x53kkYL6f6Vu9aqnH1at2ovtXa7bxu3LDf
# DATA 6aq6oQxG5FlNEvUsiUajmrWNL2p7cnjK7+bSazf8fr2/0lB+s+b5vj/y29XjWqPxWbnldWvlWr3pdX36Uy138KXc9de03Ko0X9On
# DATA 1JrVUaP1WbvttWvlBtlBrXGO6pxJbEUmzm+vrYCOpdxHmbeMs97MKqCee++3Gn2/Va+uZLneqnq1Zu2zMpW1QdZSbtcmzQbl/bOy
# DATA 39VXLl2Amn8JoTvuFVroTjqYJXTXbtTrjcYOQneDYSsvdBcMuv1GJnTXbjW7raYRuhu0+9WeJXTXrtVrjfYNCN2hS5W34w2P3Yt1
# DATA a1Ef7nshjQJRUJKEC4t5K1JxdV4wy5bL8kkr3LISpNI1tBKILMT77bTWReAv5FQ9jr1VGTipZ9QS2Nqim7DqaiYNLM9LyKm0Rbpu
# DATA /VaBoqLdqsza2poxjk+vflW3qcHtYAXXBUWctJuTdnPSbk7azUm7OWk3J+3mpN2ctJuTdnPSbk7a7SWTdrPF3KTYfGDrjgipDXDK
# DATA 7ZX978o3XnJkWS4leRbPg7Hcjx51671gPqrwTHKPL+7fohrAcVR6jwqizcAxs5jx7Xu5d9yWb/RjyqPIPH4b2/H2anYqH8thMiuR
# DATA 4jsLyfCzK0fOtIKYTAHNkQ53iNodol53iLpwzMcdp3bHqS96nHoL8e11HbOWXsA4GHztsspqjlk/RSKPm1BdGKjj2coy8NXbO9pX
# DATA lLa62005gJERwKunsrFJfc80C/JaDJOICeiaSraBY/+y6IQtFrwWValtJr4VfwoqZuPW0Aw4VC31f0529fMmv+aCyXCttS7DHSvD
# DATA /u75ZacKlTbOB2eTrpyTSfVQxturvud0IFZyWLNy2LEzmM/eRr2HN1SPCg1p0PMr9/AGozx2YyzghcmJPpD8zhAsmxhD+Bh+yo4O
# DATA fS8lWDIrcUyTeukYUf/x0gOTJowsgl6egCKJ1os6l1gdnxunbqhSHFASlCBgzkgn2I8BelRK+jg460+wJYfpHOvuPKViCqYJI2KL
# DATA BACnwZmBkZdRBzhJ5snazaFNBgDIhtEvjSehHojepdnLMWZIIxbA4P7dx+5gVSBkOxtrzhdoeHEOFjuRWIdktyNZh1tfcNx6UVHY
# DATA p04PxAvm1kLwKugb5ygBWfUnZdJtpX/Q42OkgCJbNVSfOqvQc8LAcR2yqSsMSFetnLqGTWq9eOpuTIgF+0NV22oKTCL9eoKyKrfO
# DATA rO0ZgzTv6dEToUUq4lRaP5WxWIh51mCZo3QJPGyUWEwUPoOB0Yc0VEAJiYkl5QGKkk5+m28woKRIwc15/pDJXiXLIVWxzvE7ZqIW
# DATA 8RyQsip8RvMoKTEzO+dGs7LnEJpmvLflAxiQIilCATiCsSXbH2Bhbnuu70N0ReWatymFA53xtzTF1YBmt8gNFYFrr8RTvpK3xGZZ
# DATA YXXCiDGPj0KwWFU8C1THzCw68VioQKm+bMqufuFqjl8iAht7THJI0yHNdUgz56dcxNRFTM8DqE+fmFJykCpmxSSOJ8xSxx3i/2fv
# DATA XZvcOM58T7/Wpyjb4ehuE2iiABQuopo6FEVdZnThIWlrz1paRQEoNEoEUBAK6GZbVoRsnTkzE+NYR+xOxEacOLsTG7sR+2ZfaGzr
# DATA WJYtzYv9At1fYT7JPv/nyczKwq2BvrFJpmySQKEqK+/55JOZ/18mT9nvS1NZKJK4q+p5QZwVBRmMoDuHZoT1aaaCsWfFk9U71a54
# DATA GXEzCtgbbCUodUdpk2q5kcNEzzdi7CZcwGEfGxhEINtBwdaBgonFZZtWy+40fm6mu+gvy+/XKp2cq+rz8ru1jGfe/Lj+GLEs/zbk
# DATA uPgv+7XlKBddGIJyeX8YUWcyYtdiEUcWtWWI9Q0/8PbtlYxytUQXlBvxg0gRyGgKgq1y/aMC2e3Y+9uietHF1wnGS4SMPSQp1jzk
# DATA VEfKPQSMrcMw7YmWqrbQ6VK/n14EB+dK8u/RYcL516FxapTPvUopn3vVhpV7D3mhBsnmvlZlEhRLAXSesBylSGPKXeIX7kfAF2Gz
# DATA rqcO4YpQ6QXkVq4Nbp5hwfIMsxq05Nmb1KdS7N4Y81R2JBOYLN/KM7WuUg+sfJvAlOJlMjac4uF0giEHoqX9/MSKRwyG9VDNo9mV
# DATA ouCZSdgBdjT2r0He1TbIu7uoAmORlcjWB3PZN1PtKuXSTPYVeCrNJuq+FEVK81RRSgWxT1oj9qN3xuEhtvLqpQHWm82WBs6TZ3Yf
# DATA vmGWvbs8v7LRQCH8ksehtq51Jr3BnArhRgDdJ/TCA7I5jJlOFu5janh9hXbqsOrwIOkwyc/rYR3YeyBCwcy0whWzfGJWZVIa6CnX
# DATA WZMXLfoiss0ezDauaeXlGZcNjJJxxjGQN9B0Hj7EVeV1GXp+g2pYR+dV6FVqvGeIKiq2BbILgaZLyhEjthtj5LmuJd7+NFZ8L+bG
# DATA Ku8Nm4285fy6IryeF4dEhvHqxhNIzNocr//7+JuT3xx/d/w1GFvfeMd/PP798TfH//34a0ZvfT0P7Prf6ad/Pf4ejK2Tf8AtniC5
# DATA jv/t+C/007cnvz75pwLCoTAprO/otz97J3+Pn4p0xzf0+2/4Td8cf0dv/vrkC8aDAdmlCGC/oa9/pgDpJ8fsehZcKhnUD13mwOYB
# DATA SR+SxvCBUpPUuMDxtD1h9XvpUCjDoonAFw8w/YsH4oKUdgsXahenz8EBgEIJPwUOI29E5e2ebaWRn4T9lRive1gZ74RHJqaO42X7
# DATA WlQHcdUgrwWlcnkkL1ULsyWjh6pa9mOK5/ho9n6pjfrmt3OV9CJhXnAZqpiIFr7szI90vBzQa72iu3Cm18MoAx1kLIgxIKm6yzJU
# DATA Di45L0Vvg71AIiPMUAVzihienyN83fXeijt6dky9m0yvxTmlUjpH9jq9Mi63Z+Zb2dNCe52eCof2cubAxZsDmvZ1NivghVhtuSoL
# DATA 4DIMgLXG/w2H/6sZ/aVizuWCBf26Zo3qMjhgc8kH1BRrQylz3lenrMA1EKpXnITZdL49UVsjeAsEi4TE4di8SQfFKZcFJxSnch2s
# DATA RQZ7xL5e+IOwASeF6y0ah/2CsuRoQIs7UxRf1OFihLE2phrCa8idDPPEEdamgNkxAvOAAhWXB5xT1MbhmomHRcpiBrF7ZF1M4mGk
# DATA HVW8fIbQsQwNs6UgNgu9WOwQA4JylDBHCXOUsMujhK055Kw1B1rXdL7aacBZZgEXMQlwpDBHCnOkMEcKc6QwRwpzpDBHCnOkMEcK
# DATA c6QwRwpzpDBHCnOkMEcKc6QwRwpzpDBHCnOkMEcKc6QwRwpzpDBHCnOkMEcKuzaksGqr0uGfz0QKq3eDbusZIoXNLT2vhQqz88UP
# DATA vIrf6AW15gxtqka9YyNaRJuqNCSHuIykDKqsSCmkLN/PKfXMll3Ztwuvlst/885c6EHTv8TQm7Us8GozF7ikKgvcr9RsCFgu8Ga3
# DATA 0Wp1ZwOvBc0LDz0HeqsKi00gZX4tA70FjVwAURCGjcpcs6DHPd9vHFSDfrnh+fVTCGTL60T9DAAybmwaQCbtNgcgC8JmbQ0AWe4K
# DATA AGRBp90tZQCyWjuIGiUDIGt32+VOZAHIgmq72bx0AJluoCvhU7t+oClkufvN6KgXCIJ1aGP5IDRvLOvHdU7NOTKtR1tYlFnwzLrL
# DATA Ars1ZYGUbcdDeXfBmrDPBlHuzTmPglgGeI7nL8ab5AdkJ8CkWuCRLBuPpGTK7DLLgoW+YO4F5Vt6rkW9t5/ZJTPRb7A9t4iL1mw2
# DATA 8zQ0rDIvp5Tlyq0wUxYrrJ38jTO+B+M+dBgyhyFzGDKHIXMYMochcxgyhyFzGDKHIXMYMoche8EwZKgLFEqnHxUiXibq7JUK7HTn
# DATA TyMyu6N07xcfFeBQPYj22IItoKO9j5/2UCVvmQrNp8tgHY23dz6Lu9vy0M5nOmhqoTBBwmE72h2ShbpTVK+6ZQd/i1Wd9cGNbYne
# DATA zi10BR9uPcqOsXUEJ/a5NcfBPkL9filFHPtY8V6kn56ipLKSB02Mx9uqt4I+saSfEjDs3Ngbqd376U9h2N2i9CHwV+i3nc/46b3R
# DATA LT6TQXGiH3/I1ygeC1OTS7DJ+lsmw29JrcOEnht9VsMoz99Q+s6U9woJp0/+GOVn7xEOSeXPX44p+kzwoPyIE8k+seVvfb78dUx6
# DATA a0dxf3ubklpEmndusmkLyJvKEooJJdnUC2pInPpdduPufJZVGOuyxN2+jzLO5uJlNUjFErkqOaTGgp3PsgxD0aE4Y8rG+BVFzmNJ
# DATA N6QzvnFD37w7mpJp8pmK+ctyJ07Z0X0FjghNrD/Aqbt//+Kf1ZlGYPPiG/4OdTEUibngi/7OirBxPNIO+wGOS/Lyx3zon2d14XNV
# DATA R3gyqdvkfFVWD9zK1f5bUs/2MIPVVc+6oVAOSvkWNZ4ORUpYCH1cHbiV0YVXVxm4WZtXT41xhvS0p7h87e7CqvlZDsz0M6uaxAOo
# DATA rGbtQSUKUdFJMnPABdHiMyhxn+ZDpk/VNdA8JmPFTi7SFOxhPKTp4qJAsZJGD0UzmeSYMU5n4ow6E05f4vnXl9iUJHMddCd4ZSXn
# DATA r1+Nk3kXh+BB5ID4qj44He7jVZNkkIxpZraSKXMdRSuenSPcl0GamdfYuGjUzCIRkzOyZrzcEpFUaV5hu+2XtDSwYDaNnBi9TN0C
# DATA AU+pJ5nIhy30/pissoK4nkTLHpE3lres5iUjzCIB1xPWQ286nrDUV6zeO6KRfyj6CYmS+jAi9iuEPk5THn2OjujnGo4zoZwJtaYJ
# DATA NdO/OtEuJ9plDb9Lja/rIOb12jQGUysvW2WkvN4UXSi7KWHkGUUJGtphL8mNUIIQ0APYrncHIjYoOtbUCWUurOBj0WNqjmE/7kLx
# DATA BqLbcD6IhNQwijoaM7YpP8VEVAEflJw2pNULC5S0HDxlHXjKIJGiY7179XkVEGXMbjSRwJfPy+/Gbh/hZt/lT8vv1OaO4gvx52cB
# DATA nWLn3oYq+Q0Yjst18rOyyLEs2KunxfF5VpSNbBi/xsl0v5c1hk8Y9s4SHhqXNB2S8chaVNmGabTngyRmbas2m4eePkEPq3HKYnMj
# DATA lu+FsUlx2I8mF0EZOEf+BZvl3+tR+thjZ7uFFoA2roI7mfSyZJy4wlPmGdqmw2HYf0x5peUDOTzcNu0D082oRi8achmweBtOQXid
# DATA 6ViL69IgdTFMi6wZbgpnKK/Ot6xVS769RmO87Ptjps40NrVP2VZU56JoqZAhVo+GYFlIXrI0nSwmpIreFaWTXe9vGYgRtXvD+NNp
# DATA ZBQUqZLShA6shEkP045eyDUR+TpRFfcCcjPrpjbNy1PqoO71JCc/oLrDKohaqtlgSE0mURq5CrGFqlCjBglPFm77MaQgZ0xZlXsh
# DATA yy4q5F8/UpNMznalIWdEvbv5YfhpteDaZi34tbDPdoSaKkQ2iwbGAWdIOh1hAkYJDMetIzU3aIvOoux03vV4pQa5y3LkY8V2o1zr
# DATA RhFEFDHVIosiSkdRO2YirKhfjo9Yz9BMwofR4UXkoD32bVoBS6uzMBtKFWwFlWtsLmoKLk27Bty1obNXpB4zDWuHoPJQRh2SgQ1T
# DATA HTsovB5ZhKhfyDJWAWXhQ6rU0IE8wFYxtcfm2kJVniPXRhaE82s4v8aafo18TXNuDefWOOOa0FIXyKVplKsqm6O/whSnam68G0+d
# DATA lbHKu8FMxqUce97ozcsc2P2tTi7qa2bSy7sa7JHTXNGzXs6l7HwkdobQt6TbFdMg7IhdkHNI8K4W+pltJNPrbKvtKTvKL6Jb+JA3
# DATA 9OMVEin1tOkZ9Xczz6/I8U0MA2My7sl44TN3uDgIn8gdJTknF434aN5y3wlvkuGUWGW6dlTV0yaq+ruJavnUqPqNtaMq234QWf50
# DATA Wtz07VnszBUTv+qi6PlW9MorYqdWBY0/S84F8PQPvL2bvE9xQCa23Mjmx3hw+xWRVsiyEMdC7DqYXcrVuREN7hM5jntTgsgqsvHN
# DATA WO3DXFriwBGTiCaDHcvUzin8/yeyTdt6gkoT8y5GSQPSkSnDYUjDO2A7I3qUDDTMwBQVKJvFaiClohOqyZZQUs3eXwtpiSE56RcZ
# DATA Zsk7tugtHfAwE6GJwotS8DrxL38ZY0hh98pwmkKQPz0i2zcZpJkX1Y5ZL+qPTlk4ninVbPHY9qtmy8CS/7Jnix6/jw9ZiZ8pMNnK
# DATA JY0ymljVR2xYLrEXwyq3WIfTMdnEZNLZtMP/xvDCr0EbzDMIT36Lv+dph//1+CvmEf7l+PvjP3gn//nky+Pvjr89+S/05Pf0SXEL
# DATA mXEIYqEEziF7DET8ChjFky/oht+f/CM99C1u+/74jxSOfvIPx98Dl/gNYxApSMc8fBZmGKZ6ZRMLrvAgniBH6ZmC8ldyh6ORGCyc
# DATA ZOjOEmGyiO5TKQqNAIaVIXhQT6qNnlEctWk2vgpu+EBvY6ABgNFqDm1oTSZ0gV013HCuVC4PbajqiL4NnA1N3OFf5u7H9hWrw32Y
# DATA dNWelgtHG3IEcmDDOOXK7rCG6xXbhWMN7z0Z9dHLhNoZMkg6034I8noyYc2eXe8D9P3cd2X7vHjxCxvj6Vmz/4niMB1wT5nKNii4
# DATA UJJJqNeywqGgY+aAhqdXweVWy2zLelo4w9PT4HCGbqQ/x0ivuYVnGeBfDE/hlQ3uFz+2rzW0bziyX83ALtVyJg8sZuHTajmXASec
# DATA SSVWAEACUpy/uG0lVp9znE1QKC5NBZUDbU1vok5RPLz5WrYVa4luWElD9orO5tuaRELjZc1il06SNq848nisUXHMj+Na0qG59jA1
# DATA 0Y+m48QLB4x/4yE/IrMhbsdYGs/ZBDkLIHqCg8UIvBPBG6V2VKu1QrIeqDjfjcIUEWLbrj2BK0aMRPbqCKVO1tZVUbemR1K/HK3Q
# DATA 0QodrfCyaIVrDjVrTW3WtYyv0sY/i4l/ERa+YxU6VqFjFTpWoWMVOlahYxU6VqFjFTpWoWMVOlahYxU6VqFjFTpWoWMVOlahYxU6
# DATA VqFjFTpWoWMVOlahYxU6VqFjFTpW4bVhFQZ+tRq0z8gqjDpdP6o/Q6zCmYXnjUmFge9V/NJBsdn81K8XK3WvHtDfvUpQ/rTa9Mpe
# DATA rexV6gfNZi6X2n6r0u7OYuworNpCjF11jmwoJ/0E4NfMA/yCij9D8Ks2srKWY2sZwS9qRGF7Hpxo8QEbQS74cqWZD75ZWRq6SWYu
# DATA 9GopWBF6cKbQ7RJp+F61Wj+oNgfUtRarzYNqc+2c9udhhHXfC/x6rxYEM6G0g3ar1V6IotwcOyjtRmMHpQla2MFaJ2jUO6diB8Nu
# DATA q1vLYQc79HenbGEHO7WgHhjsYKvdrraqFnawHFQblUvHDpptahD+319rvr6C2yf2rTdnF2lzfOZtZqBUU683I+pu4rAg8VsIMAzU
# DATA Slx5jtaHhcW5F8y43W2jURdIft5N5p7nww7wavLHDpOt07VzKNCmEzJFjNx8ULfDWUPFwgbmI2tvLtAjulr2Ki3y9spiSj5pZfg+
# DATA +S/1x55xryYOzmRrYTZPVpgtK5PM9oQDDjrgoAMOOuCgAw464KADDjrgoAMOOuCgAw464OALBhy0+W6SbPFiCCmNj4oj+js/bZRu
# DATA lEsFmlmqnw65CHdkyqYxX/fkkAwfdEMju8G/gkvXHiDgyPv//jevWcK3ThSNdj+k/4agrVG4t/dKr3649QFrqfM5Ol6oQSD0owSx
# DATA y1MeirCEZQ7fIC5e6wj3Mh0vbKUIccc8hU/8rrfto2ySOi9KJ/AjRy97//6b/xeRmUv7dqVcuiFXWdwTXQOC1CgzhxBzZ7tPO9vt
# DATA znQ/72e6NyWFXYez3jMuttWYsHfQNMwTu967qPa2tstCONhTPR3+7ByNvAwK2Oxh9otmgM1LApyVAJb31+qz+u8wtUsqgrymGxld
# DATA m9fhegy9TkI/pId8Rvs+nJCoWiwF1Avj8a73MJ6w+0kLvksFFOHy6UiOJ6vCzR3fDzMpoxFEG5Mun0XORHNmFG7myvlxBFM5NHI7
# DATA sImuXunmKZ2CtVqQM4acMTRrDM31qE70xonenGZGXQ8xnPtSX5lo0UkM/uKTpGUUcR4Y7QZqhvH+UJG/lIaawkeOaVhoQ9yii5tF
# DATA SSINgV+Fe1TjcXhDPst3iA4N3JB9W7tlgWbK2uCvR1CdgX8sU7KxeTDsuxDVDof7Wg/3RUmBPolK+oRbzXLYF7sdRRaaPy6/l7fn
# DATA cs/yiD89C/AuKy825K48XMFP0rkqxJW7aBVUumJbCXDl0WEiYk3JFIIxIeRYBLIyQEvREomo4SF7oUSWScxDGtcO4EX+JeRZxoO8
# DATA epGoFJHtl2TjXQhBGKodoWjUd9lQ1mdOpdGo2cFiYed5AWiz8CY2SZZAk2NaygFjAxaUOWPoAUsQ+nz8qzOX3IO1S+6BHDAXK10X
# DATA 3TuwRdARhswGoOLYV+rfKZO+ohGr4yiWUB4dhuJjSR9R+6YikEnqHc1nhMdQ7Yvi3rQfTRRYYKziko6SyfmLLJeyqyuzrDfZsMze
# DATA X0UrU/2SlNn7ECBCPrYSipANiGJpIr2OogXN9oWRRblLnTguJl2yRgxPqxsdiuaUHtwmIgmPO2Vxh0v6kOlvzFwxjY5LvzVNj85f
# DATA Wvk0PQPF9d7axfVeCHA7L2ZQX5/xqNKeaOmbxkC93j784Y+jI7H2WyEUtLxeMpCGhcnBkENjjbqhRwU1Bi0MqBzwqtgB342fCD6O
# DATA oQlZYc4Kv52/0PIpu7JCy0bhDcvs0fIy0+O56hVFORDXsvISfwT24WMYoCaUCiuwL44Ylkduq3GCvXHeHS7fLuO7qBOCCBnGPbE8
# DATA cWzKG0358ByLJwyBdrmAfi+L+/UvkfK6JfJepJTrMHxM1E+KcCnngyI9wEhzEmtDhPoSj493oQUciSChgAFVq+H+jWfWCABmNw9l
# DATA caqNFJSu6N9dQJuZT8iZiulqCXPnwpi8CH42KwjnaHOOtllHm12lnI/N+djOuNi41Cd3SYLTMiWXmR5GQFRu2JjGxfYUoQaXRJ7L
# DATA ebL03hPY+7zJGstPDd43wzNh9fspoLMsFNNdWZcyatxpqLPamhy2Q+0tM+AunheoXXvb7cGpgDsJIAPcqe8W4G4hNs6XyxocV1ob
# DATA cie7eeAuxAdhjAkFGSrFnFczDkT1QOY91CHM+ezqJcZ+YVu7d4iFTN5fVC8t9/L5Pj/yKHqCnqhjPUW/rHisyo+9RXcf2c9USyvc
# DATA hEsRddo0xW5astQmzy6kznbdHfYoFO8TsjyH0dGuLfmsdJ2lE4BD6DDxfG5p4VjB4vSGtRFNk5TpjlVn6iwoTphe8cBNQRt3vDg0
# DATA uG8Rj71y92t1bX6x2nbmMeCSCqxSLnG9s1o49VFTDb9Ue3Lb+ZoKvWklw06haBX2Aln4T6TrG1Ic+zJVZNXs0XQM0LssbCcp66da
# DATA AtlrQOSeE+M5Q8hRLxK1x2F3YiHk3tXXiid/d/z9ya9PfgOI3PEf5tFx/7IQ/0Zfvqanvjz54uTXuOzRP1/Txd/z318BHEdXvj3+
# DATA 6uTvDRLum+OvlUI6FL5G0E6lIdth4q69qc+WeeiZOuP9TXgQevc6sZzFEtF7ta+EZ7/dcRwNO9SB8LfDZNzvGOsfnu/pSHyncCWI
# DATA 66x/xHTdBC5toYiy0yBboFA9D56KnlBD66xEyL0GAQ3WmvD4b+FJOI5cNiMwncJVc+QWF83lweR6FB0mF2Rwaq6v+vppMLm7oUiC
# DATA XwZQjjdfke1I/9KYIK4rjOZoMA4ot17RXThQTvIsZDNniM5N5lVmOqUNGzWZGkgHRZaLrii8wEfDG/pdtrb3pyE1iklEfdvrcfq4
# DATA AOuHnr57/2deOooUKQPH3yltShVmyjYQXIuTNWhzi+vochNnYRu8Lti5xYlx6DlnPVyS9aCxdGc2Gl4IF+LVGQyXZC+sZS5saC1c
# DATA nbEglXRRZhhD4Xo2tMug2FnZANAcFok70QgcKjJlzEBtcohn80uypZ0MBlN011jAexsziDY7LFhSJKV8aUf2iD+O2EEh3j9kWKo2
# DATA 29NIT0XG17vxmE/RpunahDuAtFLlm9UwMcqQA7IIx+LnUL92aa4c8wEH3hH0bvIJjWgeJ69NGZh0J7veAx1vOaCgYGGzTuA5u0XO
# DATA CmgEmdG0YJIZ8gO6OJAO7lEmx23xHnPah+Ku4b2c0ZA5Ojghj9YFEJmqEpSrjnnnmHeOeXeJzLs1R68zHexaZZZf+UzjIjyqZ51n
# DATA OACeA+A5AJ4D4DkAngPgOQCeA+A5AJ4D4DkAngPgOQCeA+A5AJ4D4DkAngPgOQCeA+A5AJ4D4DkAngPgOQCeA+A5AJ4D4F0bAF7Z
# DATA r3Qq5bMD8CrPFABv0Qr0WhQ8ixdXznB0choty/f6jEJp0MhlVzVo1oNohqxWLlMBVFeQ1axXN8/86ka5Va5Vzv7qcu3Mr6406q1q
# DATA 5+yvrlTO/OpauVmp1s/+6mrpqZV1tf7UyjqoPrWyrvlPraxz7brZuMoMz7XrzV593gzPtevNXn3eDM+1681efe7GVXpqZZ1r11db
# DATA 1rl2fbVlnWvXV1vWdrsuB7WrzHC7XW/46vNmuN2uN3z1eTPcbtcbvvrcjav01MrabtdXXNZ2u77isrbb9RWXtd2uK371Sk2F5plf
# DATA fd4Mt9v1hq8+b4bb7XrDV5+7cZWeWlnb7fqKy9pu11dc1na7vpKytl0P5ZJXqZd7Qa10UA/eoq95p0O9VQuq7YWPVat1fqxSm3+s
# DATA CkdHfRNzTE1ALLi8X8sF6TcqlfJ8TIJS4JWDoFcuDSqBV+qVSzO50QqioFVfiGRvnImmXslo6uLPsWjqjVIYBbU8Td1vVvxykKOp
# DATA z/DVQVNvRc12N6OpB+VardoyNPWw2eqGpYymXvWDdrl06TR1dgYXW7xJ33g6ZbFdY9Ezb2tDHNb2M7NAdLMUt2jZTW/UqPMGTWzP
# DATA ZCb6/G7HGvys8ho+CLbetoyatS1jKdDdCnU1a12KSzktA7PsomsEH0vohZ3k8OUm/Yg/JU+V4ue79KoBXGBLlmDLc8GtzsMsQE9t
# DATA NdX712TZyvw6WrD7QK316hpmlgHUXtDM012YOVGQX94uLYet2yW1wh2+qK6xk5v96g6q7qDqDqruoOoOqu6g6g6q7qDqDqruoOoO
# DATA qu6g6i8YVD2zGJV2w/aOse8o1d4D0f7IhD9uCbGKu2y2lftHjCsXUZHiIOlEe4KuoIuyzRaNOrsmIhNF2CB75SCoBXwVszyRTUv3
# DATA NBudp8YKca5+Q6PUgHREDC6ICYTZ9hoSeDxQsJHsl5q8IJl0EDIXJr6gmnPb2E1pqI62S4VadQfGEQ6qbN/8xYfqv5f3fvxD/Dvm
# DATA YD66uV+gcrU47Vy23jycHqoCe58dhMO43w9fLhdG/SlN+9OXKwVIxr0cfP4LjgpPY01cPtJ4+ofT/f0olXGRBci8B3fefdlg49tR
# DATA 3N/GG27MZs9Pd/0G0+TfjF8TaP1rLP+T6fDOhCIBiAAOTfIRhObHj2KByvu7ZR0kOmfFEsGoIIIX0NQToUN+oaoz0MSbQJ5vQuay
# DATA rkGiJATJFgWk50zINGTp6qurzCnO4Li7xJL9zEw0IJE2I09LT2eVfOcWRhY4rmY0ciD2oRIAJRdb8oZjLAPBjwp5gQ6nU+d06jbR
# DATA qZsRc3GKdU6xboHmz3KWxXVRsvNGY7RT1tDKx8lI2d3JS7rtTyGNC2GmZdptCmwxBG82bscqaMzvWI1Vi1UxjXZWki6P1pqTozP3
# DATA 9cq372Nooq5FR1y84Vpu6ucybivFtIx8BRs4YUI9MIBA3WAZp8gq+hMWqJfgUmj5ejLm66nuLYjFQmtKqc0BseVZTzLOE8pWFOcI
# DATA 2viUlBjGteYQ8pG/pMvRiZ4AoiayXuipzMM0Ui1T6uN0v67sIpbby5Ru1dCo0//QGFKeNqSgWAe8jygV03xYqCcqh2LWsdj1fo6R
# DATA c+6Rdm8K3WKtP6bMlV2PJw25gVbwwAJAFU9tIUcVziwKMi6h0Cc9N/pYxqzEiDCDiulV5ixBuipH7qguXnJE9ercWExuTJKRYhtw
# DATA XUnGrCYH9bN0OsIIjS3H0HOmutaOOlb/PwkfC1wBViHbM5h8jY5UoerBJTwMjzKLSgYgiT181d6jiB2ZOm4Mdg0tU4xBxPaQw3Ur
# DATA nqxKNr8fb/skoUxrYTAMuc7RvEEn/B14UDzLtteqgEyDyusFCg2VRbsoSljYGnHJsZRc2KEuPDZkGyUopxMgMnQa/qQnGJmgnGbd
# DATA MKAzzFqZMdWYaqdNOZUN1Of0kyP2+s5C1kQZ7PkXOMtGHWegOgN1EwPVmaMvjjm61My85sLK9gL/PMKsn7NTpcXQ35MeD0iwVZSF
# DATA mj3Cej0KhXVd5ZefLTXR04AO1lYOwc3xFpnbr1AHPdtS9XG03CavRmlmk5c6ahb2+dui9jJ/TExafzuBW0reeDRs6+go9aXb78+d
# DATA MmMPPtk8S4S8rWf5C6drBgKmN9JorezXlM3Y08rTnD/aGGODbbF4s7LKtDww8zqmI8uWNAxOGuxhj+rpgsF85Q3MvDlqOfhm8BWz
# DATA deG1aYyaP6+3LZVijth1KuFjqF5coIiMIzJdwhZZ3QrwMdPecfpVmoImAPcqtx8OBPhNuWloyNzcWMs3VETkg/yshWXAQX0fRcmo
# DATA Ty30A173QF5k8w9WM1PERZFJzumE5w3HSYiKq0FvxlqcRUpzlFXp6eiqyZ8x9jF70OWpmGkyw8BOCJlxMpYEsxTVVanSXhGx+2My
# DATA ItuT1RG7y+sNXgqL/0hHT12UmTRb4F6IqsR5hJw8HLNqdnI4pCkb/RQPIIeuK+vC2NyVyd58bF5AkWLHTXZW/Fmt+Nkq5/zMzs98
# DATA bgN+6XTh8vzMhic+y+MwWLVrifm6Cv6yXvmlH+49Gcm+HV4FJ1MmSqap9rWewjPOgjH9nnXJAHwbpwGY/bWBxsbo/4C7QUQsDzDW
# DATA N2SMZTNNmOUKq1V2/KYc98sZxGodXqZ5/HH5vSh1NtvYb7+CUTyfMl5LN6nDN0ZMKMN8+834tVMR01Yw+TzQF008q6cVS7ABZ5pX
# DATA /RX0j6IqF7AnhNorZcLqSJvHLey0vpLxpk+LbmXd2PJGjqwDG1DHQH3HTByxO8dGjU86ec64fDexu+OlZDHpZRo7qmswqe9pVDJ3
# DATA EOOI1yy0Z/rZBVSbtQLpgPvhdEjzISwIpJM8o9qkvwM4DZtdvEZgUYbQs49BZgZCWnqZXe8OLh/EZO/Yi2RsCUVP2mo1w5P1CHXU
# DATA oauomdjgEQrA5ijFhjWedfCMTYwoXqtQhtI4jBW9CSzpcCQ99Ux5Zg4U1Ttmm0hyGWu5RwySZ56LnBW75NEMjmkBh4lX2GZBTMy0
# DATA 6iSR4KPUzM8DJ+oQlYwyg5Gh7YnC+5hR6HRO9vM2a7KA2dM0bsPLEycWMvv4v518efynk38C1fr4Lye/Pf7u+KuT33lgZ9MPfzz+
# DATA 5uR38/Tsfz7+/vivdN8/HH938ju6+/hP9PC/0b2/PvltwaNP39OTfzj+/uQ3oGgjaCFp/5r+/ub4G+Zof0GP/CvdApL2nz26C7zu
# DATA 31Kw31CwX+Hp499TtP7MT1IQv6e/vwOW++QLR9e+/hNC6sSSQVQEWU4QWZo7xX1Vm5opQHh9Xgbm1fL7aoQItU1bECQYO6fIjBv1
# DATA I8ULU7Qr6v3GGmrPbLDMaF1J0X6Ah6gPihw6Ozffy7qHq4ZnWyVyecRsVatSa6bHF7hiprN3t6Iw665foy9cGVsRjfUXicqmcJld
# DATA HeuRTG2tmJvUvaCs7DUK7cJJ2Xd7CXTqQ0DMaUwdavuVMpjdToooyb0JldvcHnDx+ZLFQp3UQdS/hbj2eJsU2Xep7aUKU+kN9eaU
# DATA Terfcgsma01Pi319auQd9toN6+cc1jXeerPR/MXw3F7hSH6RA/la4/hGw/iVjOJSE03Ss92+T7WpXAag2qRRtocuSx533srjw+Vc
# DATA kJ2UlIZ9lsoIJz1JQxcbIXuyZCurzzQ9D4VMO+4dTXqDrMCsvZChzg2FLMZQvA6R+r3EM9EV8K5mLnNshoknrWYxnHfXu8M/skB3
# DATA KmRiVnSWJSzVqyKgdJKMyNrqKQruJGwhw+SAnVgPWaoMIJvyqx2nok+hs7QNZ4TjSzu+tONLXyJfeq0hZa35ypqG79XY7mcx3S/A
# DATA cncgaQeSdiBpB5J2IGkHknYgaQeSdiBpB5J2IGkHknYgaQeSdiBpB5J2IGkHknYgaQeSdiBpB5J2IGkHknYgaQeSdiBpB5K+NiDp
# DATA arkSBsEZQdLdSrfUDZ4hkLRZcV6LHm3nB1ysQdCrlcoHlUrpLfr+y9l8jILmArxVw/Mb1V5QrR00gLdq5B9r+516x599bOBXA69M
# DATA j1ZKRb/ulSv0was0itWqV6H/02/1YsOrVjzAs/xipcHXyrg98CpNr+LjblwueU2v2iiWffutvBMyz7aqdIKwVlrEtlpQNwLEp37g
# DATA l2cBba1ay2+1F4VSnYPx2ZS0Sh4ZLOFaAK9aVn0reZJ5FAb11lwMy+Xa+WNY9itZDIPKBcew2byAGDZqWQzrtYuNYaVePn8MK9wk
# DATA LqmUq9RIzh3DaqV8eaUc+I3zxzAoBZdXykHTv4AY1hsXXMqbgPRkENIgPRnPLJBesxr4lWYepDeLzeMr4SxIr9tpRkEG0quFQVRv
# DATA GJBeu97q0BzdgPSaZB1XGpcO0uPtn8VV1v1uZYZP97n10DyLLucS8hv5WY/OBLax4LKlvMemx+1iuRPt7+RCniH0vRnRuB6HBYn7
# DATA rPO7wq5vWfJmON/s+r0KmSdr666p7Wrznf25FSvpCMbTG49ylrtxLOCIgfaFY2NYccMloOoiBzT74azwlBdsHs+nalO+NFAYllei
# DATA juWVxduh5l6xi1iTzWrN8slE1Y3BLmGyioN2czl0Lyvhgl0mK2YR87VNJdeqRsrZvbpweCqAWr90GpUV1GbzUQcBdBBABwF0EEAH
# DATA AXQQQAcBdBBABwF0EEAHAXQQwBcMAoi6oCaKe2ydFkIc+ixAwndcYBm20i3JDz4dtie1Je78T3v4sYjacosDEfGIPTW8qa8Ut1+U
# DATA CuVCtVCjPjLuzvaQ6radHf24ufsWv85UxO1hIQb/bai7vT31hNXr7dwarswlAOT0iJXFT71HRskne7ef6DdIT0ZXlJ37RHVn9B/o
# DATA dfYcY4SjY9s7n+Vy8hYfAta2Imfozkyqhnu3KUF8/BLGKM/b0fz4HBySsCsnPxXmj4LmXklB8HbYnMtPQz/cUuf90FFktXKPRl2W
# DATA kJVTxlQfhYH3QA4dIwkj6mAZc2cSNmGLF8i9H6q374jlv7hsTknJJNnf7+dSUoipnaMWSZI40F/g+0emCBRQMdnjWqlt/7QNnUck
# DATA d6ewn/vpTZpEUMVOaMiKKGOG7SMpNH4Nva30qt8ovVyplG7t7+7TvTAWf44b7rBRv41TCwUVoGxDx+UdfXf0ZJQMIdgW9h+Eg9Gj
# DATA JP9syZ9/9sZuqYYIUUKGVETb+whMf5G7oaQXD3llE3eyB2pbPiWj7UUh1qmYpADvS2ayYCLgjtv4cMNnZmPS9RpcpJx4/ctPGre4
# DATA Lu5ZExmUdKFSwgqcACDhRkm4rn2u5iSsjK8RjLo6fJbV/Vuqanyu2wBPgSfYbsRFeOfu3mE8pInVLp8q53r5ZPKrX6mLh1HrcTyx
# DATA f5Le4u7OpEfjtHdvPObaLUfSrXEa6eMsknrwq19hPnjnLkUoPAxjmv1x9qGfHmCcXFCZN2xFychqRNI/SkO59TnP9u08kTKSOOfN
# DATA i/nj6yJ6JAo8kD6UU9ytyItomqbbJvU7Ziq7oKvj83Fxn6Z1uU4PRWYekyFvx4olBapKYUGQWOOnR0xQ1nOcta9Kq5dgxKdmDtU6
# DATA LRunZbNIyyZ/0NqJ2jhRm3VFbZYKkF+W2M09rLvw6Aq1iWFky7Zo4ZunJ6B2FSrjYgrQ5Uf44G2jONKbg3g4nUSn6VjrZ03nZC4Y
# DATA yWWlGj4rCS17Q5QmdHmVhLU+5kvR5uO6UIw/QpfF+Z2wcAaVDi+g9WSliYuTApD78xlj1pOsnDA/slnKS9aSNzwFKvGd+YzQHpws
# DATA K8ytWdL5QX9G3Xr1u/z13+XnsxkPljd6V3n9d5Vz7+IHKxu9q7L+uyq5d/GD1Y3eVV3/XdU5qfXbwUbvCtZ/V5B7Fz9Y2+hdtfXf
# DATA Vcu9ix+sb/Su+vrvqs/pv99umHdpfRXThpeqq9vT1+dATF0PFYJ00UpE1mhDfd9jQSvh6AxN5aQDkxESswdgk3mSPoDU0jjX5UkI
# DATA fsGrFLyAh6M6KFrRkIVUPewg4KAFKDwwJDArYjRQLfafeuhfGWZgyX4Zb3umKkXDFOYNWhEMgyDCFKtxcz2wNaTMn30xIQdtdVOn
# DATA 1VMnN1N6PmdKm4JYn7osKG/uyvZ5XQbC05LfvGBupy1euhDWuRQnyxqCfPLQtFThokBmfAVW9hqIoz4jYoFrypt72c5BbVyJ11LP
# DATA l+XEDuUOTaahogmVJGNo3VEKreGYRa7gGCVjCE+TWUX2FfNPee1FxFpHMo3nrV3QYcQ8nXc1FfCAKqhMuZEn9FRIcZ/ecYCdiEIF
# DATA 2gebjOUn6eXMyIEunxZD3zwXYfaxZuSMduxVSqY/HUspVy2dseSMpUXGUq6rcm7mF97NvNTIevqa6rrmU3UOWVb6CB6AId3Hm5Ey
# DATA jfXRGE0TMsAzjWx/SvNjdjWPI6WBPSfvTc3FKIBbyuCJmuJzHZpxLOeshnkRdXMfjau6GfOIRKVr9JUxbCbdrhceJHGHVz+HSZyy
# DATA S3ysNbWlO8jA41nCtKLbrveQhmivS6GJiHrK66RylBiDb1/ikvL+RQRyZLTAqWeZtlJq9NOJGG4sIwfmd0cT4RDjXe9dpbPtDeL2
# DATA OBn12AGj8HFR2Ga3PJ6nHIBuNbqvxZ74zN0Tsq0xVGrwOlMeRhMxI9JM+rmfYCPLBDRf2YA3ChlqaHV7GqC3691BZlLQ8WikwNsI
# DATA gl1ytzwsbOMqo7dDucsucw9nJNAXD5E7Gv0u6eZUeYf0Nl4ZX5G890LYNcIt3k+M6jyusrlFJQGzWApYY+ep1KWST5JBMh4nh0rf
# DATA W6o/r5LrouGq70kmDrGvM5m2oQHDGHTxXWWHeLO0CcPdQNOpqDDwKcryqvS8wfL87BnDAs8cIKdPFh1PQSJYi2KBKkX4BIPUhIew
# DATA HpkMtmFJbRKTBjb1UjEN6fYuTqijKZhxUKoDcIiCCcCLHkcMn0fNo2wcSCExeZosy31U5T5I9BSZ6RADM9aUklE6m0ixp04jBb0m
# DATA 9ZxXrhAfyVHJhemsRxjR5sEmt5HW6nWL2nGMYW6pV3mVEzm/UGJKYUXmZX5lfuU5X+vLa+kXaVam8V3sa3i5RBpNxsISZgE3oot9
# DATA Gy+YPOCSNZV1gk7H6oTRUi72rbx0gn3fyxtm/oU3p/1z+uKf39lPhrikt3WSZJzafMt/Of7+5O8ApDz5J+ZO/poJl1+c/O74v4Mo
# DATA efzN8dfzgMt/YYIl8JRfeMff4h+GWX57/M3J33mMvvzi5B/oz5dCuFQB04sYa/kdBf718V81vZLBmHTbt6Bcfn3yj/Tbnx3C8vrP
# DATA 2x7KTGucwEhiUxiLRsl0vzdhRo7ITKvhtR9PoK4hp4jNRGw61LYLmVIY9UKGt8qAzxZMKjM3YFBgFoZ8BnUlv/Ih77igvjDue5+Q
# DATA xchGlCNZZnM43QtcNcZyYcFcHtCS62VqzR91NRXkUf5mVFZz631VczG8XSTNkoxVFlJQa5iy14SaxMiRLNcorQsHWd5RW6v61DyO
# DATA iodh/3FGaiKzGrwd4H9UsmDrtkMcN6JRdgx5NoXXCTsYIQw0ahhFZORjAZ7q5RHPDRQFCefnR3Mky1Nq3nKzZFFzelpEy1MS4XiW
# DATA bow/zxivYZZnHdpfCNfslQ3rlzOqrzWobzKmX8GQLvVyQQ6YAf0ptp/LIFwuSKpH81D6xOy5UC2TSnIRywKvc4bI9riNcRYp5uQu
# DATA ijJvfFYPjxMBBUrf1MK6Occ35LgNc6i9deCWOUc3oqSSYbQ/2d2NrX7eIc2xsQYsygepUAG9n6WZCSUjP1lu2OXdpZjFMAQETRgP
# DATA eW3J0C5h7cTyAuUZRqHxQtYdCw2pfKudiMbIQUxmw2Ev4liEHpsmvMGuGznapaNdOtrlJdIu1xli1prSrGUTX7V5fxbr/tzGvUNe
# DATA OuSlQ1465KVDXjrkpUNeOuSlQ1465KVDXjrkpUNeOuSlQ1465KVDXjrkpUNeOuSlQ1465KVDXjrkpUNeOuSlQ1465OW1QV6Wq9Uw
# DATA qJ0VedmImq3uM4S8XLDyvCn8slr2qrWaR/nm+ZVS3y8Fnl8vvVOtN7x6o19ulL1KY4ZrSfe25nGYA79Z8cqU0YFfbNDfTa9ZK1aD
# DATA ou8XyxR+8Mt3qz6F3Qj6tUrRL9W9Rt3zy/ViQLdUixV6fbNYDoqV+kyZBFG91ZnnA1Yo2vVP/aBUDEpeueF7pUm10vBKB/XGW9VK
# DATA Poxau9Gpl+fDaFS9oFr6tFgu1YsNilS5WvQpLyhGAWJabNRPIWuayM1x9PyGvK4djzFbanPx1zgSXpuL1peaOxZQYS6+naBRrVbP
# DATA QMvj+qtpedIULFpeqxZEFX8NWl6tE+VoeVG9EzRbGS0v6NZgWxtaXqVVbZQzWl6jXvX96NJpeVzti6sNA/buz/imqahw9vJzKwBt
# DATA G+TYaZLoeZybytd5/x/+UAu/ddoawmJjZxn8zYrl6RQ+G7InD24G2avOQ/ayYDaA7GkH5NI8snNaZajC2Kn6Z3uMymynsTFgBrEl
# DATA 2wj02K0WuErL2XdZvhbsrFphTpySE4Zo5+BzDj7n4HMOPufgcw4+5+BzDj7n4HMOPufgcw4+9wLB5zhtOI1Q1DYPpfHVVQMaI4gk
# DATA h1huaGF/6hn6GHqD/t7t7f4c30mleEd3ZK9SME8+kmnNLzx82LnRz1cyrvk7u58k8ZAC+JD+Ax/qljEvP9zSx86zuOxOniBfP9x6
# DATA fe5EugrgBj5rUtRds0NBh6rBT5qt5BTC3cHqFQer3YHqF+RA9aZ64U/3oDX7JTNX2jyOqJ/TwtxPkg7OFnvsJzTHbJkkgUBW6Gw/
# DATA 7fPZz8IZRf77grXaFx0kv2jV9sXn8hfqt69xTD7z0xr98EgE6lDaWnZSVQ6jMfMooiikySCCEAwfrZWqxifglfuNiSyiG5g/X56d
# DATA HC9ABplszayx85wReqbwACfdLhzT+kCz6B4icKlq/IrZw+ebiIjPVRM5kBtm1snTEat5GqdZzfPOoHIG1QI1uqxCOcEaJ1hzVjtq
# DATA qb12OUI23KfrZkCWlGhXsAZGL5kk++Nw1LNExZ+abtoFACxpXH5dydBYo9eGmsViDCCQCxQsVmO/HswH4YgzxxrzFynfXohq8Qcs
# DATA 7y19I9VGKKSg57sE4eI3YKvzi4Ze9ITy0UuHFy4fzKLFbw/TaT+ciHr5kUreIRI6ok6861F/1+9fhmzxlDWVJpo7M2UN8JnWcLHv
# DATA DUR5GhLfHU9E6PU4R8Pfxb6L6Y/3o3HKUkxYqWK+vcjCMNuoGMZkwE9H1CCjC1ajrmed6IwFTcUZggcrDBAxuC9YInqGNZlNyyTI
# DATA vGOSHtJaQd7gyJgf0tsYHGUGgLQV1c1yUKYoj8mBXX9UEzrK1KdkQJMTR+kSaak2AItaV8rSpYIqEItLeQ8h8B0NPQavDNtUUFp+
# DATA qquoB5T3BaOQlajeWUuaYuHpSGsl8YxoPG21IJLP5cJMYlSTpM/4YhkHRONoPIWQl6czzeh4KfdmJC8wi92h0k1dD/X4/Ew/LIPC
# DATA TUDcBGRuApK3MN0UxE1B8lOQpROLp62lqXgdzLTohSOGDYeYYdji2GmkdPe0FOSMWCSjdrQ6pEIfRTKZsXQeJ7YAJMbK/iH4SVPB
# DATA hcxKPEqLnVJTpr6LSuEgWqD0uK7aJqd2dPsNXtrM4t06ymZHzF1uTeN+x2jxqciwo3HebawOj1oAeo3eltV+Blbhk7KwlAWkf8zg
# DATA 2eYKqwj0mBXDPZsszsruFRq6raTkIeDqvWYLAaxS9fkV2RihXm7dYXpW+6lXEu5hM8MPa/AYY6nZqPvYtkyUI3f2dpqgqsMMb/Kn
# DATA 5Xe2+/GgxRHFh+X3UcecYFMW3XlPPmb33pS03Z7BlGtbU1bjbVMTI8oKQzNXutgMLM1enZHOLOdw3DHTU978IBNVlY/5fJgBc/FO
# DATA atMdyM4CmdhO+faq93hgkjEbb5OpUI6s3H4QM6upEzFMiFprRbwEgySd9I8U/BI/wUo0Uuy8ViO8rng4kSEwEjlM7JJMe4nSEw0F
# DATA eq7FYxkoPjRSs9RyeVqs3dtKCtODZaasQ3VQ62ozsLZBBn5Ac+I+++7jcZumi1kWYo5KHQNQXHZHp2Y58JRQt/CJ2qJDPdldXiVg
# DATA 25j3VsJsHyQtPEK9XyR1moricSqLZooCxmVxEdlltZIN86u5Mr9Mk5MMex+Sn9Qu9iOTVfAm8D35PDIILsnIXe8DGjMLHqvkxWSE
# DATA HSn/k4KIUXculDjZrSLuMM2Zp2GDMW5R5yKyynQ8G2ZUfWVGqV5Msukt+HHEnI+HVq3iV1OFOKRYpuyICcd9tXqqfTNwImAbXAit
# DATA Wlnp4mk2fob3b/8o8xdGWALEnnwh5wI4xn0et0NI6jK6gm96qm0y2KBNvgMQHfo0andFSnRRIFemttmXqbkJtU5lpLXyFoXpERb3
# DATA NBGOHiGbX6SHOT/FFkmB8bJm5E+zgvnl9WvYOwkVMY2R/eiI3QRZHevTL5mFo7y74vCj2S01QfbEZcYaMoR6eHZY6UVUtSgq1hbU
# DATA gXEiJ1F1lKwVcUGBRjiO2wvzLT8Qy946eyA2VyQbbr+X6F1wWnmaTTC1Ow1OEVWSihKt83v3NIbY8+KAyFhio2gCNK+NEvu/BCTm
# DATA Hf/p+CuPsV6gf/315L8cf3X81+Nv5jFi/8/x18ffFo//AgDYyW8AIPs34MJOfk3X/3j8Hf39e/r7++M/HH/vnXwpoSPobwAd++r4
# DATA Lye/Pf725Ev693d4E1hk9GYK4ysK4SsNJvvr8VeOJvYMUKCHsvKDfTxtpVKfUaBHUTJifiMD1nlop7YnBmIngfI5exsx0FguaSWG
# DATA y3ehj86E1fkN1IPEIiHPzuOVVLE3YS4xu3145HBitg9FdQRXTRPLF8jlYsTiobWGe0/XUv3LPEtsOMEhQNPH4quMdNH4Inli4UQQ
# DATA Bb0wpeEUFixZukm363Bi65bahTPF7ob9NlYdI1kAO8oA1eGAd9rzEkif10m8LqYSHnPhWO7PrHKApDsYRDz5xVjC64jxLyOmb3id
# DATA OJoswIidWumWWye5tvT0GGKnpsBxxNzofhGju+aJbTyovxCLIlc1oF/weL72YshGo/kVDeZSI+08yLZbPf2mcxkoMTut4hhWOzh6
# DATA CT2HxYd8QpECE0tdWFgkWpH0t8Fg749SoSpx0iZh+ljtVUEE4iFOjuEYn8qS9VBiABjJUH0AXpeCNXUyspNUGxnW29omAHwqwUY7
# DATA 2ARY24rJQFhgF0yhuxBPFtkDyhpg8BHsAKxepY8pMBOPGM5xrk1Uv/rYpY09ZNPJOJYyS4btaDxMHUfMccQcR+ySOWJrjTRrnsBY
# DATA 0zi+MiP/bL7HCzDxHU3M0cQcTczRxBxNzNHEHE3M0cQcTczRxBxNzNHEHE3M0cQcTczRxBxNzNHEHE3M0cQcTczRxBxNzNHEHE3M
# DATA 0cQcTczRxK4PTawdlOdJV+vSxLrdatR4hmhi9rLzphgxP6h4lWb902KlVPQpf+qVoh/U+sUqsFr+p75fKQaeXy17fqns1cvFuoe7
# DATA cIffAAYsn3WdbrNZ784RxgD4qpaaXpneUa171WaxSRfKXqOGIAMvAMbL8xF2E6+rNPPBBrVGp9FdAOaqlCwwV7kZGDCXX8rXh1a1
# DATA Xo0WBBBUrQAqFtmrMV8lqovIYOX6ps9b+VKp1L0K5UM58BpF+sv3B+WqT3nkIXNLnMXLE2KXIt1ZDYJeUG/MkM7MA3Oks9oZOGXc
# DATA MgynjBuZxSmjelSvh2twysJuJccp65Y79XbN4pQ1a916xinrNNrVVjXjlJUbtUqtfumcslE0OZVShvFF37cG5stylFXYTbbb4OUx
# DATA DGk78yQwE7LGnOVmutXgJ15Af8oBOx1zaC7JUQlBRXg9p5pKlXGslc10d+bt5Sr7AtmNN2PbiOdpBcJLp6uQi9+KITx3m3aBOWSX
# DATA Q3Y5ZJdDdjlkl0N2OWSXQ3Y5ZJdDdjlkl0N2vWDILmVxWByuTniU7r0bTnq73X5CExuYfR9u4TAWpf6nMGluqmt8PgoX5StNs2Co
# DATA Uqth6/PDrTsjmuA9gYsy6h9RbtxA0DcoV7pTkQvj42FdS+dKnbXiVSSQsoDU0oe5QnU4CxpkCFKO3YR8SBsHVMwZLNH7c5Qtd+x4
# DATA 02PH7rjx83rc+Cx4rWtwDJndd9rftZqyJQJWJt4Ljyov4Gtdl8PLz9QZvssAbuWPW18waWumMpwVsWU5UrND5CqnMywI5BlFQF6p
# DATA rnB29Sq33+AJPuvKaR06rj4QCh0qvTk5CGuqz2FIT7SSQ5x2jvanfcj3adm5AeREky7U8DvTMVfQcDzQ0vfqTDy/W0fgDtnWMRm/
# DATA vG1WR0FTwih7ulgkbbEW5wR+Io83p4hlgqXWPqcNenbcFnCishXhxR2yyabjlhGefEGOelphOLvK2VUrxNrsyuV0XZyuy6YG1Qrc
# DATA 1uXovfztMDlE9y+KA61wXzTWILmhBjb/6uXELoCuxSsQageIvpbThueJPl392RB6C5GSYTFuMW/78f7ODAloyOtAGWhHBWG6Kf09
# DATA h0OiRFOXDD2ZQczytqVd9NnUs8iWHDGOsJcz+3GJnL34IQD0sQVbRtjiSoP99qnx1c9n/aq+kEG4GqVFcbZjjO06dpRXRJg9JUxp
# DATA grs607FBRp0SV/Woiar+nsOFrYynvyKWMwQltb6E1qqcLqJGzlXdoiShUt1+RfaaqniqNUZbyze7JL1LfCApoPFXMVtvShDno0BZ
# DATA zCarfdvCR0qfXiFeQjR7ow94D64nuwFzg2atlOhJLCouPNyhx9EuqE+n1AtBqzyd7u9H7IEGMIJXJlQHkYyBsQBUiVWlMQpzoEMA
# DATA KvqaxiUMNPaNq3YHARUy5afsj6eigR4MFILDfcOIhQIVjNNURvJO3GXplInoD7Gys6e28kYmPiJHD2kijsYCdaJMkohlleFpRGS8
# DATA cER1DgPcumyn58TYzY1gztx15u5Sc3fOtHEWr7N4l5uw10Th8C6r70GzuItBJh6yjNlivpPmy2ZSgONoEDOio7BMde8NYQrODTcs
# DATA bLY/jTvAGWYDI4VG7bUzBYCQh7dZEzgPTZgTODT30bhumKba98RD/c+YE4DxbJzQ0BFO9JjLdviAGvgUJpSyA8L9caTxlfNDptI/
# DATA pJA6NFSb5MBVNTdwsjQgxGXYcxSxJpwXTlChKcK3bGq7JkNGT3h7FN4RA2pAub5kRiASb8kB729SDE7Nzx1phhc2cgoo5Ek0bsfY
# DATA 75iDoEqGc8GwaJ8lVKi8ZLvem+BscTfK3jSGdvVgc/FdDDABsRLuuneiCfeznAyYNuFkxt+Gg2smsh4fbgD7ZFUa72g5StPf60R+
# DATA gFmbZu+ovh8qkwXR3NNgIjyC9Ucq6H5aYDpGaqid2ugSM+k9BIae8ggmmNpoySPLmIekFiztqBO3QylBhc9EVs7VdAtzFj2hMa9/
# DATA tCqV7/GRYmN+Mb5Ep/MO7/RUh0Sm4wI8yawwPtDFz9NHRcqJAT9R5usQSnxK/NNipHGS8kqVu97DKHrMlBC4ZZnngbzkW1W10IqV
# DATA Ob4M+0+FGwK1RTiItaM4THlSG+4PkzRO58gcbIidpvP9KKGOifMz64K41WxMimafth6DLoQTbbm5VWOAe5ud2JdAhn4X1Vfvg6Hm
# DATA GqLqiv67nqZcAiX6bs5ZjjZL5S102UsgRb8TT3hWNqZuC0KQAoVUzBruOUVg8hJg0ff78k50kJzarHHxNKtzCaDoO9QB6RaPXqpj
# DATA 9HW5SOEtGncumJ38vM/fLC4OPTVJbSzOfwUE5/i7469OfnP83ck/HX/tnXwBRA19/Zouf3Pyu3kyzr8w6uZfGWqTv/v4z0zJ8ein
# DATA Xx///vjrk39UofzP4OLQte9P/g5P0Kt+R7/8lV74Z+/k73OkHQum49A4zwBZmMFsRrtWGFnw/ALpUZBtqMIF7nK3dQgo96GyqPYj
# DATA Vgx+DIez4IQnmpXIkFEeRMEQ3O+vJuC8E4VdfovD3+TmmNzer5p+YxXG5aFvJGlZt8h1p8vzsNlbMXKYG3mqN+4dTXqDi8Td8CZb
# DATA mvb0UOM7PCMAco+3YuJ2h705tcQunHeDSW7SwhyT65n2WGOniJoOc//SD8cDtTSVTT7jVFzRc3uoRT+dbVuZS1BpUS+GaR2ZLnBw
# DATA z+FvVte/5cZH1o6eFvZmdcwd8cYN2hsM2hpss9lY/WL4gq9mnL7IYXqtUXr9Qfryx2ipfibRZkC+urZwGaQakx4hJKezCdH7L7JN
# DATA DGxP9JKBhsFYZSIzXRrQMNiFHU4oU9ANkSJVjOV2Mh0LmyIbX3XC5Sg7vQR5xcGvx61RU/zcGBwa57oevc24ndKNnWk/0lsieQkL
# DATA XkUvHUXtOEoLJv4Zu1g5WvuxuF4j6mzDbjQ5yrkCVToYp8uYaEYBtyVR+QQ5QI0D1DhAzcUDak4fONaac6xjv16N/X0W8/u81reD
# DATA 0TgYjYPROBiNg9E4GI2D0TgYjYPROBiNg9E4GI2D0TgYjYPROBiNg9E4GI2D0TgYjYPROBiNg9E4GI2D0TgYjYPROBjN9YHRVKpR
# DATA pXNWGI3fDZ4pGI1Zbt6URFMpN7xKtdRj/Ey56vnVyluVoJzPjna3UQrm+SdVSkClWv+5X67M8k+qQbvaWMQ/4VLKB1NpNr1ytfwf
# DATA /WbZK5dL9KfuNf1P/aDhNTy/Xvb8wKd3Vbxys/Jp2a8V/QqVIYg51aJfo1uK9I1uqtJNPj1Q/Y/lJj1a9ioUQqXxqQ8vctWr0j2V
# DATA Wi5d1ajRrJXmATESoSKZ8EXfbwz8KuULXlQrAc8zk9Z2s9MM24vSqtAzVIoxmR+KXVMtBRm7ptosWRW4Kl+OFtTmTjuqtbtnYMdw
# DATA RTbsGG4TFjumWq6HQeVUdkyr2+nWcuwYik+j3bLYMZVakwMSdgx1Es0wstgxQdCqVC+dHdOnVnAqPAZOo8+zWw3lxeK4qNTNO/bY
# DATA uVemfxs/sc3tOpsPWZCnI2ls3gxvtpO9xYtiYVxXuwvWT8nC8rBU6dXkTy40T1k0BijDo6jp/XPkGinimRRTmLCMvED+GNeoJLsB
# DATA 48r25/jWGo8Kok4Z5tMf9a+2MNl65QFxKa1mjbLMZ11+jr0wI5YG5KA2DmrjoDYOauOgNg5q46A2DmrjoDYOauOgNg5q84JBbbRB
# DATA qKV9tnZeXTWaMfxG9/p86kI9VkAfuLBr9VTKrEq1dzvWvdcem8Q7t9DOP9y6m6l54bCKJecypBxWmi6YvuaZNebkgzs37M4NWydf
# DATA 3Olhd3r4tNPDS7UmL+VU8WuouVCaywI3J4ufqv7EBeilQ2sObz6Mosd8wlHa7Bm15rKx5eLU5qKor1S5W7JKQhmi1QeVo/sSZOf0
# DATA eWMFbhtRqXbG0J7zaI4U9Y8uQXPu7SEONU+kh02VUjbs5W4mUH0J4nOP2PWl0kgmiOrNqU7Q2FGE+nXnEnTnHshRYvgAyZRTSTZw
# DATA gUspV9aeew9nrUMjQIeWJyMcTBYyL7EXajqOLlh9TnlgjHR8psmYUwbIDrfqhJhTs5Rh6AImuR7EkqjPROFFAh4SqjOH9bk32s3U
# DATA NTvjI53RGaoh7B+CWziIWEIet2ChigyNfn/XeyfumuZQAO6hP98WlYrqEFEZez36cRxhwap/JE9y93IYphIdTRRSarVcB0XlHY0N
# DATA 3lzRrqZJBZbYD1QA1DoomlJfevANjtWJeOhk0qNdGlKWSQboXNHH/ambHOLkO28zoPGEpQBopJ6V+JkZqR5EOA6oTnHLpFXukHHn
# DATA dNn4Z/zksUNOOvs9s9+dxf7cWeybIiWfog4QL+abhejVHMk3YpY/V3AUiJ4PPd7LuwIiecXyQddeTuMy+JCZyNFFwyFtOaizkiGt
# DATA TQp62vQAx6pMdZCJHwunKOGp8kxBYleDlKLa3Qhi42tjeRg0AGyh09DGO15/OoiHyZSmiMYmGlIlTyBiM4r6fUi7YwztKcV1sr+G
# DATA u977LZHbJ8MEm66hpdQjk1RhDphno99uR+NNGGh8FydGx+I92EUUBMWOKi/VGsvsYpOPz49EvA3hKIWWepiyhLq0EK3xPICE9XjV
# DATA +9kN7eXe/aa0oJTMy5SXone9d5N0ou0/ERdi9o+O9S1kkLQvsJegfEP9NWwDCNtTN0JVnWVDZmPyvIvEWD2Ds9WcrWaPDM7Z+uI6
# DATA W5czJ5+mhOO7vFip67MSYOOj1xaUEtJ6DEc4gHabtJ/MeVNgNwIDJtmJph2Hu979TAwQp3BEpc2gfbgM2WkQWvqB7NNk30E3bnsp
# DATA TffbxrPS4q1kmWagaC6uqQHJKRbHR9b4Za0PMRmG47HmCfHhErwHXp8FRqI64zhPu1Tr3Kik/En5yZQnS/+YARHNFc5xYEciDkee
# DATA Vu6npN+3UrCQAGkWz7mayOdXZEuAerl1h+ko7adeSbjDzNx3WH3GiNnv66XRGP7QRFlzs7eT3cCtKjlcfs8+mz2MzOJPy+9ssZ3G
# DATA GtljsVL0nTclVVk+yHisvYWyAm37+TA0rHAVrrQZLc9nOO4YJzwv+Is7XuWglQMzICneGWxavyylcxUaTzkn7pgEzMZY8nLEBttd
# DATA iDjGYwiZot5nZivstaLS5CyIxGgRMzOtQUrD2CDpROzHn8CeheGnLThBKdnORDggjVRnxEJD2sieeL+kAXfX9q+u6Uv1zDY5tjTy
# DATA STFZoyXMAHjFcjc3InrGcrrO2rIbFU9W+TYsoYfLS0hXYymkhyP2weZLiJoxdyTicQf2BVqZPbJ/xA0aelLXldVvsQPNGgiel1UQ
# DATA kVpNoD6KKQdKFzsYlZVy/rKxU3D9C+b+ugVzPxz3WVQ27A90wTxMugxjHdKoxpqph5jk0Qi6n5+b7Xp3DpIYM2PKe+PWL9iuby6V
# DATA EfUvmJx11CwR08Nzl4cd8Ssrj6zv3bA8/mZ5eeheXMrjb8hgmevIpu32tM9qslgEVCcJVePQk1XF0qNeilcScB6bhoxd7y1qXUcF
# DATA KkIyQ5K4LyrHA+7FksFA5J/JuBgIS4x+ipGDZr34/AWVpej6F9ODdYvpwbTVmu3PXmMRa9WbRcNPkqOsB9NiXLveBzFNdztT6uj3
# DATA ZSnKyCfrVaHMwgNTm/KqHU6FjnfusrCjff07sTfW7cRei8cd3jEwhAOIGsfQajw9UbzuTQdxp4iFQpYYV+XBo07Khj2khSawzD8I
# DATA NZc6W+e3eXsoYdPbUUhkPKltE9BChnvo3OU0n6AzlVbe/pNtjLb9Z65I3t9+L9EbDrUGt5j8YnHz0j9DLUOasSA7dCmrhdPLYaI9
# DATA 0x6vjIWW9pIoh0L7P47/9eTL49+f/BasMmDM6POvj78+/uPxd/T37xmP9mePYWffHP/l5LfzYLT/yhi1r47/Qs/+waO/OMDjbwoU
# DATA 4vGf6Bujz+h/3x9/bV5ik9Topr8ef41PiqP2R1DR8H557/fH/3byT46K9gxAuc02B97ymkwONXbVkLkhXizk1QLPjHibVQQTT7MA
# DATA AA2FO4FlZKgDEDgDOtAR6AaK6Er1eDzhPWN4ritLWMYpAE/HSnIalOXRFMTOd/g029fHXcRV09NmC+TyEGo0WoT9ZD9DfPEOQ375
# DATA LIf7ZjfOuuk34omF77g4hhpMaXVuAzU0kRGcs8Hh004vrQvnp70rGHCvRcYFdnTRvL9H446ZXha0kZUmOAyFjIQhi2Siu1N7WjG/
# DATA UaTxJ1BJibLOiXW+CmRTyXLkOGLPIhNm9TGBARWR4DUwWE3m2Gqr6+VyI2amlT0twNrq6DvAmhv/L3j81xC2Mwz7L8Ty3tUM+Rc+
# DATA 4q814G8w3l/+cC8VMZ90M8pfr+ZzGdy2fMJ5kOQMMdAxk+rWEUIqyBnG8VReJXGdCNApHYRY+DJLb570S60ohUsrGmNpkhNNA3V2
# DATA bEFFrxN3DduNkn3kKZLJmsy2sTLXeFsNjqyQQcF+iaj9GGOTQpNxHRPuFZ8a5p1AQpuLU95DlU6ExsVLs1E6EVMB+ZJZDrcUxQz0
# DATA rMmUQhiEw2kXn8e2kaA8r/ATsE0zPiomQ4dsc8g2h2y7RGTbGqPLWhOddUziK7Trz2LWn9eqd+A2B25z4DYHbnPgNgduc+A2B25z
# DATA 4DYHbnPgNgduc+A2B25z4DYHbnPgNgduc+A2B25z4DYHbnPgNgduc+A2B25z4DYHbrs24DY/qLQrpbOC24JuLeo+Q+C2/JrzpvQ2
# DATA slW9SrXxaS0oVmpeo1L0K+U+/VMue43A80v0S8Xzy/SpVixX+rWmF9S8Zskr1z+tVOmqVwm8avkt329+WmwUK3Wv7BeDmSyNmt1y
# DATA pzUDPfPr1Vqlugh61pwvuXLJq5aCXlAvH1Rqb9HX/AtMWHkKW5lSUK4FXt0v+o1BsVr3qg2vXir6dfpS9ao1r9agL2tHzK/MxSzw
# DATA AYmrf1qsUKEWkRe1dykAxLZfoQs5Whzv5My/LOrWa0swd6oCt+Mxn7B7IpW+nKHf/DqD5FjVoJZvASZYCgCGjSdPl5C1njzcaOSr
# DATA fbfL33X/y3KoLP5aaVC9oTA2xMZxM9LYOGmRFjYuChrVIMhj4+imarmWw8bNgOQEG9fsNDNsXLVdC4J6ho3rtNutboaNa3YqzVJ0
# DATA 6dg4tL/TsXEVbRSISaCfWcKPQzJn/IvBT7wq/anQn1rwEzuIGV7c2wOaSkwK2AqM+HrvsWIHfbVjbk+TglLp1qwzT9w9hcbBYYFX
# DATA yZasiKloAF41+mzdpYLdqpUXXmWcD8bT+ylyBomZL2FXtXbxaS9nnmmnMqlMf/xAm/zsK4onZGG1cyA77cOmfrk8h58rLefLmdwv
# DATA 2DmwwhQ5JYFsJTiOnOPIOY6c48g5jpzjyDmOnOPIOY6c48g5jpzjyL1gHDllceQ7gHhI4e/B3vtwS9ocJfyGfIciDGcDm5gfbj0K
# DATA x1Ch5Uc8uRnN6wZfoGrxBjbTbfs7Nyg32oPdD+m/4R3rlPi9n+WP4fHD74aT3i7P0Lc5nJ/6uwFCyI73LTg0ninfQorLdPsaNZcd
# DATA W3GHqN0h6nUOUdtHm9xZaneWeoVe8tM9Yy1Hgwv6rO+Ck9YPzLlAqSOFvLKaOdQrB1aVIAufJYYdfah0mOUkb8Qq+9nhyVF4hMm0
# DATA HJ6E1srQOjm5tgbyG6J63BJGVAcEKrw6NB06OgKne7yO7nE7TKehkk3Dp+V3okulrMWtH8jH5fdSB9tJEs7o9+Xjs6CAnOXFhiKI
# DATA d5eLIOpcFRFEMsrGRx3oEIXDgzDNFBBxcpKaFxTE2wm7TaajEc49Y6MBDqN5Y5GFTIHnkMPs7AWjphbtetSqYxwdntHR4fGwMz4q
# DATA eFGYHnFDOb/u4Uwarkyi0qp/F6cYamqy0qmG7TCewozMyqY9TXtUcyMWycUZdDlCHYpcNZs5mREBqxJ2iWAYUFA9cO/QRWTK1ErP
# DATA gY+HT1E/4C9taebJudSpswQ8AwXzwdoF84CqehFulSNogFvKoXywuUAlMoq49XCz0Q2EQTIoOOqP0HC0bijOEUKxCorh0YhtQ2S4
# DATA paYhggNY25LxLe73kilLj55f3zWXlCsrpTN3bu+s27m9G2PnDDQ8pmNLGZkmKDTnw67ASTLSTacbjwcQJ52OPFUwyZgl2PhXUS85
# DATA pESNk5Z0d+MIX1k3bDrskVEFdQNbxuM8RZKL+ZWViDVIblgkj5YXiRlupUwejcO4L3opIZk1plDo+wTGCey3RHK4Q9MeGHmomoaG
# DATA OQ5Vc1Ca1YAJa6WZTEkiE3sTEZb+kai9nbtg8tG//m3l4bpt5QOZk9IENR5RFTYFg9oNy5mm7rJFCIY1D+M8HYWqxyjl8R7TfPBo
# DATA sTFXIbNS0QxXIuETFrVG6cJzeu6imInxi6t1/DzIiejHnXfLebfW8W7ZVcx5t5x3a20v1lIn2OV4t1h4ywDwQm8/SUQUT/u2rq1+
# DATA 7SrfF440eLYHbM6pJXRTbBhR+5D1tZy3SS3PMJppiP33PFFVC6Xb7cGOcnvphimTUpSihGqeN11ZdsW4fsq8u3aMnhu92CBmA6nM
# DATA 26oHIW951Rt5oxFvvd71lzvIeAUJtTxR5ToyqmV5P5m60cRMPzjnmvIVoRd2T+dlz/fag+V+LH83YAcCBRZHY7p7N8jdP+fLUhaW
# DATA cRTKphsK4p6WL5zpZS0zCeVHUeDDRTpVsvvKNl2yS9LEYzHPRjQeTmRD+k0J4pwGkBgpGIys9marWT4ai/tViLHoB+ZUovus1zjU
# DATA XtqCzBjYhmOvSLgfxrLrClviBSNFs4ddz0Dusnq663GhFXjws4AsLF6ZBQm9ylRbx3gdrKlRPBSMFcIki9hIEGJBkRXUcGgMko6t
# DATA I2meIswXQoHSXkVMp/vg1/JOgWwNU01bh1qCkvUqM9nJKVuoR57ZLqD3xI3YhtF4WWT1c294ZkONMz2d6bmO6elszefX1lxqHV5D
# DATA tWo+0WFOF8ybYX3LDH0TZifHChTycSTLhKm2QrOHWHaJO9/rp259/SVf+W85p3P7FepBZxuWPhaIcM0Rroac8LPOLMqFsM/fZkW4
# DATA Z4/rSTNtJ5gsyLuOhm0xv43+1e3350778Q4+KsQ5cXPrKf7CaVlDWDw7tqLtsRk4+GF4xNMX6Dkbw+wuL9nJ5GhoFgXhT9ynkEZH
# DATA srwocyfQCEfhAc9ddr0HvJw10RaUukfZZ6iVcBmLM44Nntm1rhDr4WSlaVrHWpVgtjLdezLqI9Q0foKt67IMKdX7yuEeV248ZZgy
# DATA qlAHUX9/St2FDSv7l5MvT37DWDIQxL7hz38BuoyxYX8AUQy/nHw5Tyn7X82Pvz7+9vgboMj+jS/84eTL47/gUsE7/tPxV4wi+w2+
# DATA 4wZ+3ck/0B+AyH5PrwPI7Bv6+StGmX1LAXyH306+oGC+Bazs5AuPwviKLvwDLgKN5thlz4R1iLTx1Av+EJYr17X3ZRBJw/FjrPKF
# DATA w6gAtwfNSsc8dxyFMv3BIEMzVByV5jUk6GV40yEHxtrk07jPbFRq0SHv5qSJZTgRSGqErfrUma2klglMOpKB0kHLbFvR6jCuGl02
# DATA UyqXRy7rxHIOMzV3vq6ucEWdo5dh3DN3UqWTmji+YHgZz/PjlDcgoDnwzjAdVUcwW6/ULpxipjubbszPhX1xKqXtXtSZyjaRvrDj
# DATA IfnBIGfuxTxWe/X8oDiIh7C1wz5VbuwjuaU9vYzOECtsHFHAAlKIh+iCxQxUlpG0yb7BN69bNZebOPmm9rTwZSsj7+hlzgK4MAtA
# DATA c8s2H/hfCAfRVQ76Fz3mrzXkbzjiX/qAL/Uxl3ibXnYtms9lcMtyKfYimaOn4pFiCreXdPP79jgbJj2K5T6vm6DRxdinaSwjRhwN
# DATA whEnXF6LPkrODVDtBHUJSy0amST7NXnElXrvGXG2dE1sGeecqhQeZccUr5MBH0AQcZcdasOAiiBFLL0ODvzg5Y+HyaGcjuiozaXA
# DATA Ro0iLupeMh2D/cUMqrgV95FVsO4YtELjEeOmYCyIBgLjucwZAgVyGiaL4VOOY+Y4Zo5jdokcszVHmrWmPGvYx1dn4p/Fwj+nge9A
# DATA Zg5k5kBmDmTmQGYOZOZAZg5k5kBmDmTmQGYOZOZAZg5k5kBmDmTmQGYOZOZAZg5k5kBmDmTmQGYOZOZAZg5k5kBmDmR2bUBm5UY1
# DATA qJfPCjLrdsNu6RkCmeVWnDflmNUoT0rVXq3WOKg0q2/VZhFk5ajW7s7nZMmnrKz2gkadP1cAGVOfq5Sx/LnR8HzK4Uq1NPAbpSL9
# DATA qz77+vMM1ItyvtMtL4J6lRtzUSgHFIVS+VO/XvJ8Hwg2r+yXJj7cxo3T8GH1IKy3F74pqM3h0Px6AC6ZVykXm1XPr1UBQfMDyji/
# DATA wuS3avOU17UrtdZiWpkFUStiOhBCoF9qtNdcADKjuGQgM4qUAZkJji1rAdVKt15eO39rC15VLtWzV1V8/xJfVREim7yqXKtf4quC
# DATA sp2qRukSX1VjFJ1OVeWCM3AjqBx3aRoqJ72jBZWrlmuVRicPlZtFyC2EykV+VO8EGVQu6NSiRsVA5dq1dtS2oHIVem+jdulQOdld
# DATA WJRlBj3MVXgG4enVKWO7NMT8s5+ZhcK9GVFnHoeFefpbdRH9Df7P+sFhoSb+TxXyIFwP8rZbX+XW1NOzLNDZBRLbvNflM+fZVCWT
# DATA C4fFLZa4vn7calAH1sk7vTazwzx212KpajkYzsqqFfbcXJzz06JLtA4dY84x5hxjzjHmHGPOMeYcY84x5hxjzjHmHGPOMeZeMMYc
# DATA 6kI8oRn+OIQWO1WwWwY7t3f7MzMnGaV7XE+kl+Lzy7j6kdXypeHv3TbNPu5u/5AfVQ135zPFpdPKRRBDlTNfjDgacVctxuWtz+XV
# DATA namsPe/ZAf1UcHe4lCHwmEsnSzr2vUV/56d+cMMPEB0d2m0JoDWl+SIK1cSM5WZZgXYYRZ0UvDv9DCB5IkOQGu2lbnQoHchITuWJ
# DATA 2Bdd4hOMueQgo3GKcU+b9WO8WLJKFp+2eUK3syuLD9vbYeGgEFMhhDeUoX2w89PtmJpG6dVa6WV/p1DCpi9u9Vh/2hvs3d4e3N7z
# DATA q9XSqx9uvUdVko9YcqjIIGX4cD51+wnNWQc3a6Wdn5SrOzQD67Ce1Xa58OFWCXfzY/qZwU/oxvmbbmU1R7IcNWA75VirqgPn0R7H
# DATA bxupZ9Tgv3/xz8jY9Bau3NhbVJjb8Sv5QnzVD14u6dzkUG99vrP7SRIP6VkGF0qk1ccbC17ZjYdx2lOiqH6gCxOnZcXhIgDEnw2h
# DATA MiE4ADzP0MPtmQpT1LVix64W1Hi4Hpls2aFI3uICp5Io6lkFPf/qKpORWx4aTxbOZxgHyRhSh461coYWt9Aha7airnRm3kWB6/PQ
# DATA u5Mn6GesOErYD3WY+iEacBGWwTTqg2hOKcIpRaxWirCOKTq9CKcXsbFexFKd0kvRkbg/nWQNgHdtaU1PGdmNqMR1lDG6Ch17MVZE
# DATA xn0sVsyMcj0uZbr1+n7TeZkLRui91HxZLZgr4folevRqwGVF+glOljMPyQh7b6uR9zQlfROMiVJ2JVPSr5YWSelXbCn9erlka+n7
# DATA wXIpfcugQfQ54jQxoVkVV6u8nH7uZivf7CDm1PI5ZrcrJW1/LNfVr3I8q8Hpd9Y4zNqCMOe09/UBRko3H0S8rYxiYQah5dCt8ovK
# DATA mYwJhUkDpylfbtrxMZsJuXJ6NxvPeCiUCcht6/JMgVzMax9g3OQWb781u3o5L5WDjx4NtGPqJnJvzv+U4T2zcllKR5CeTGECnl0k
# DATA wjvw74nUjTJWtCVvK2cYjZkOTegsuz/XybMZBOGP3C1KgJeqMGvPQHKG9TQYbsBiDppBsEyDJi86Y1PB5vlfizlhkoG5+QNGQr1C
# DATA wb4tPQTZELBT+QbPvrhF3sJw8xI3LzllXpKzP93UxE1NTp9xPFWJO4zxqOA6EsicfqZy94aZiAjwgDWfTFuj0gtTFrmC4BRrjhkR
# DATA qoIopw1CcVwaITQt1jA7uZhBL2CbjY39Fh6tbYAJX/MDEZ6LhDALVynaNyWGKnRqpjTM6KLsST+dIpr7/Ns0PaIxd8hML0qgdBYF
# DATA BSGS6ZEeaBlIz91F+lgHOuolk2R/HI54qB5FMKSVvG88ZukxSWJ+2JuEjFV+NxmLsq4a62bhpoJItiw/Sa2YIxYOjTsy9G2HCoOM
# DATA bYKqYxPfPVanDoEihz7cHeGnCVaiF9p4UXjIQRhgqTX49lbFPu6wVbcy8rPGo6TAIAUEIpwagjBU/CcG9NxmQTiFv9CaxJmynrBs
# DATA 89p7qlha6LKFT2D12qHU3xVpuoMd9sME5NbZZImZkOfGzqkqmopMZuF9uPfVm5GvZLb1QPBVyAbJAv4BwF5EHmvJbZZtg1FTQCUa
# DATA SlLAvIP3NpmmKj9UwDHlw52DJO6wJDWrtAGgIFlKA1TCxNgBpNZGfNKNd6csntJzrP9WaCLKAS6TMh1nLKjnhKuTrszCoEM3GCQd
# DATA adwoPL5sysrTh+eSbhc+dV12WsNayrDgjaYtslCs51h/jhth2IEF5I25DktlpbGL4cX8Sg8kdhp0yNJOqU2uSuJDoMEV3GuCQcRK
# DATA Ighl8kLqGWJoe1F3R2kd0fPdab9/pHgrKqbsxkm5okq6BzlSISsLSp9w2EuUOiJ1kNgJSkU87qEdSoGhj59F1Iph+vzZ044W5mzp
# DATA tdWgnen8XJvOm7LCnrI6tL3nfzUs7BFGAg27ZKNK6vtqWtj1UZN+JiRVTyNIZPv+NcvrIqFieYXsi2aKzSqOL0SKKfcbq3mjUHkX
# DATA GhlBUiNSMWuSvu0OjUa6E7v9HmuXCFeMpiqsTyyTJnof/Y573ogzyxm9BySzh7DLhUZG9Sa7V2YmsGlld3oCCy+GFNmRuulm0l/W
# DATA PMVehp2L6stTi3CRg3ElJgSuWENyntMfhwXGMsSjMWp0GplmJgrOoZmuyjYbMuwHuIvs3Jy3lWxuiBbbWuhsafMUUnJqyqLk2sCd
# DATA W2ebs/WeNysvw5odRi0lfm1Tzf6X46+P/7V48nfH3zNl7Jvj747/wHQx+nTyn0++OP7KJoydfIkr84Cz/xOXj39PD3/NiLKvPfry
# DATA FV38hi5/BzLZ8e89vudPzDj7R7nv5HcKZPYVSGr0gi/p398pkBnH5yvE6eTvwUBj3tkfjr+nH+j+Pzu22bNiy0ojR8PT4uu8ZGXI
# DATA m1gHojmcqIvz5C2h4CZo9YgjtfKfQWWRGfLiPUoO2MsTjjOvkkVCRPNYiTJ7azYaDmdm27RZR3HVNLMFBXN5RDPxqaRzL1fXZ2+X
# DATA HQTm7gdRSiNQWwZsLqQLRpuJe0n0/OFakYU/phY4sNlahXfhXLM7nqV3ns0MTA3gRWMI6Uz7TOFoHeFvnKZQ7jlQTySCYufcvf8z
# DATA ul80zQuaU6H3uxiICds/B4AXe3SxP8czW7NmLrdx5pvd06KbrZkUxzlz1sBZrQGNNTubEfBCOLWu0AC4jPF/reF/s9H/Cgd/qZ9z
# DATA OWGhzp5KC7oMstlcIpluRlmVzkcLjDNZVvaoeqKmviygp4L31qNH9x8W1MFStTLMJcN7RsdkP/DKDicDIzScEhlNaazKUnsedJ7q
# DATA MXddvJmpCh7lNZTB8gYAUha3gTnLjIA84Gw0jjrwjeSNAtsYKHAzRWfhwcAYtpV5wFYBOFRiHgpyiuOf0msyuhk7VdKjlI9Sqnta
# DATA jm/m+GaOb3apfLP1xpq1Jj4bGchXa/GfxeC/MHvfYc8c9sxhzxz2zGHPHPbMYc8c9sxhzxz2zGHPHPbMYc8c9sxhzxz2zGHPHPbM
# DATA Yc8c9sxhzxz2zGHPHPbMYc8c9sxhzxz27Ppgz5rVZq12VuxZpVvvtp4h7Nnc+vNa6DPOXJV5TAkT2la1nDss5tfK+VyvCMtJsr2R
# DATA y7hOIwqi7gy+qdIIAkF1zeKbqpLFVjzk3RIPYV9l8ajMHlorZ9GozmLrFvHCahYvzG82DIMqR0j7cbXT8OuV+ZrTqFLVafSkzlnJ
# DATA C2utZjtcyE9blbyykNIuKXlli+a1dvLooQtLXkUYX5eUvIp6eqPk0UPnSl6lXL4WjaRSaVxeI6nU/HM0kkqjdO5GYifvwhtJLnkb
# DATA NxIk77yNxE7ehTeSXPI2biRI3nkbSeA3rkUjCSrVy2skFItzNJKgXjt3I7GTd+GNJJe8jRsJknfeRmIn78IbSS55GzcSJO9sjcQG
# DATA tpYaXjUIDqq1XqVZPShWa4Oi36x51dpB5TSA6vJGcBYaJlu6hobJRrNFw6y0auVGcBYaZikKu75Fw6zUokbV0DBb7Xan07ZomH4g
# DATA P18uDVNt5pXZneXsUctuho/JE3Yy0W2nWpPX2Bdsm8iFivnr/D2zWxXml8wavGS228BWGVk0y4WqFsxXhlzj1bP8Y3oWuHizYXY3
# DATA zSb3x+Egt0Z3WnLVMwuW5+dv0Cv1c3k+f3fmRVy2Q1Je5EsRiStgLhAsNcyjPlW1yy8XNJtNeGA2g3eyx2hBqthtOOd7nt8utJT7
# DATA 6WidjtbpaJ2O1ulonY7W6WidjtbpaJ2O1ulonY7W6WidF0DrnEdz7sctBVDE6hxMTwXH1AwqunLTL1UbQb12KzdnUY/x4WE8phGH
# DATA ZJhPR7hyw8eT5eotxca8p46xQz9gOOn1jwznihGJFBOqV29gf/92mbGIb8avCVLxHZwzl1PKo/409SDY7KkX8bMqSsuev+OVg5+Y
# DATA t2VCOzIvpTw4iBjVuU1x+CnW+HcWhWSzDK1zpk4QxgnC5ARh5g8dO3UYpw5zdnWYpUrKl6kaoztryEFIe0FxsZIDNtrwzhtLQub6
# DATA 6JhdBdBQhkoGfchAxiocfPUUkKB+MtfNpzlkG9wIC0GCvsUR5JtK+k6DE1xOEzTDOViC6jPCZsGSEQZFnQRv+2/j104DIlrBmaTY
# DATA 10xqgtPTUt4gGWJtoAeAV1RMgu13T4+vfs5E1lywYrpepq8ZU20HcTuFUCIkRzK7hbquURydVl2yQDLwZHbJRL1+WsxrK2K9FPJn
# DATA ugA9ZeLxUBXyMw/9W0T6MxZiZHo/9ExUx4Tlwc2jY+R1YBtwkYYDngPw8gwLwqi5ZpsmVawWzVAT7I2k6U3BO+xR5SPjcLwfWaGp
# DATA 3O12qa9tTcfwbeA5mlyNIyg0xRMt8KP81TLzSFmWm5WYqEodiYHMOph2Pdv17iYDdotR11dQYj3DjtF/ykSX1GSuI0+EY6WLlNky
# DATA GWR2QPGajtm3qsSH1qAGPm9KMY554iYCSyYCzuZ/IWz+TUkn10Up0t4psRp58mbMI6aoJfJ6NETihqzaQ21rEK1knzw9eclnS13t
# DATA NHXpmT0elwE+mRfQvGj4ySId0oUAlFzZ6S0xUpEXAf7egD2vTYSFd7Cq58o7XhPT2hgaG8p9K/If4ypjFhwESEQ0PsOJlLkyN9fB
# DATA YT7Mpt0ar/jWo3ffKXh3Hz4sqHFY2gsPC0rLHRBLmReJ0OIIKqGhVlJlpUYqBSP7GafZvEGD7biBxxMM2yuIig+lM5ANb6thkXes
# DATA SKhKrFN0B0qgQyWPyrHjBFHCOhFoftGwDUXQYUTxU3qsBaq9VF17eplN5Fnzqqwr0Zz5DuSUqGvBWbGmdbQVTJENbnXAMBJ/hsBI
# DATA YfaL9j0b0OMjJYmpYrnr3decGsScV8d0RxZ63TDuT8eraJYPJBgsXC3jWb5AFrjdXzsb3NngC21wVUmcJ9554nPW3VLj/frot3Od
# DATA xkid4ZxDTzyFxgMvvpo4xca9hAfJvPi4dqHP0s+mI+AEd72fY4/4kUG00B2daRsiMgOMxUba2PjbmWjM9s7aQu6ZboE0T3y9/Yo2
# DATA /B7imDc3bOhXpAqALTMO1Re8ctNYiRPpvSdjfBRhbryqLc56sjfGCY3B1LB7C2/4mYzpXVCbl9zyAUw2pFK0uFlsGrfexDtv6vfL
# DATA YDQbDWWoKgPOWDz8ps7t19XmRK7BBQ/DSpf6/oTKjLGfVNUmHb5TjREFTwbjgpbaBucOmOK0J+F2VLSWxOPdcEh1qmPbgiYydzIJ
# DATA /JnfJQq26WbsLyrRcQTxbl480JbX6RH5eTyeTKGozlLiVhxUAbOZx7WVJeW5TxknfROZ90esqGJuoEoeTVglfcSDJ2VQv6+remrF
# DATA 56YqqJuq0i3h0q/Gfj/Udl6W92LyhZ0BDfp6lpOxfbSSuCK1p71k2u9wuxRzdgjLDxvPMbUSdXUp4F2P7UuygPvJ0YCDIPscPOsQ
# DATA 4vCWDD1Y9J8kLR44lcT8dMgsRBXSKiD4MDlUeuXadA4nPR39D8YsZ0/13mNxE3F283qL9huz05mscQom1N5m9FLU2fE9+IEZqZmN
# DATA CyQUIIv6dp4YgVQ/hIOdhvNoqO/tKNZjtja4KjHviitapScU8Xz41Y17X3nWETG9npFxFXpRf6T6M1nwtPoilsGngTLJQRVGUfgY
# DATA JSw9Juoe1iw70QAvsGdYCqxAoch8kLHwaAX21EzZMTb43Kx/on7GgzUZ4s+Xbf/55x99/uFw66UfPO//UdZH/Y/RYcTDKaCqo6ML
# DATA fwfWLmvV6g/UuvHMv34pCMo/KGX//aDk+/VS7Qde6SoyYIo2R6//wYv5349+9KMHUyFEtKkDiTs8zqBSbKW8F7nI2I+sgnh333mb
# DATA eg1e5qT2nfQ7vIRPD+xSWC+JVArZtvt82EZ//4TsQ/05SV/i0Qudfj9ueeryffqqbxmbB9NpS/ln9BUcycJwoL9PyXR56aUPHty5
# DATA f//eA2yg3traeonP2LykNlh2ZV81O5u2aTLZiV7upls7vJsRJ0O2wOC7Sb3iTVB9b7b7Mc1gtm69JFutu+ku8gFuvodHw/Y2Hip4
# DATA WzRfb2xZO1C32ClUROjFLLe2dna0f2k3ehJPtv2dWy/N7vvMR43PkX2sHqI3UO94OOQ3ZwFFbeRWwfuFiszid39UeMnzvM8mcork
# DATA ZZ+3OxQG4ZPXpl3sffRrlUa18JiszIfx/jDsv7z18O03//btd97ZKqSTTpy8/Istuk7Dw1ZhaxSP8I/6/tHnOyp71MbUaDymoedX
# DATA v9IbVVMO0L7Ai+Wy8XV5lsge4r3caS39fAdjwSRRxypU/uto8IOvckEd8UtwMAqv/6EcHtqN04dhN3qb7KJ9HFLA7bvIr7tYyd7B
# DATA nTPXvFe80qLLt/m0zcI06CsqrocwZLZVfGffSPdnp7Zmg/I+fwmV+KWXaAoNN+XHTDfajofpiEbhj6XQefK/8zKKGFnAK+i4BBuA
# DATA P+yyNZFiCrW9VdzawQ/9aLgtD1JCAr+Ma3hyHO1iPwFvI94eb/3iTvF/DIu/LBWbH+/efPk/FD+6sZV/If4bh5jK/RwJu4fi3956
# DATA e3iA0z5WT8LPbO3wM2og3uOWnkvMjk6E3MKVZZtq/uRjnNSlmFa9n3rY0Kv+WR0HDteLnrTJ1k1lIqliAHtz3EFvgP5ol3c/bKt3
# DATA oup8jP3V2zs7uTxNKaaTcNhGVeTHCx5OD5jsVFd3qNp5/lq5o6a6CmMajVXs9PU9Hc9flD6SH/SN2PMtN/GhxK23O1QsW+rxaHgQ
# DATA j5PhQO0Nt++j6Vw33qd7P/t8R67cGx7IkSA7qbOVICx2qQZ89Fmt+jndbGKxoyuNlTXWy2eyx/plRzWe82QSTkPLARf+ism6dBrx
# DATA 0M6B7BXzxcj3F3D0liO5RXYenpZg+MJ49sKTUmnm0t6W2rMi17L3LU7Wz4bpdIThimYXVjRVovAfn/b8mFImPQXvGNym1xQ8f2c2
# DATA MYtb68cfWc32o5/Skzi1elrMdIbb1Yees2LGWb5Lw2M07KgDqKa9TgfbKGTcskuTDere+Jwfyh7rEJQ9/DRKvhzU1mi+96xoLGrC
# DATA P8baEhwb3kBxvF5P2o9xugb/UOWjB8dHPH0qyHy5zfURJxlQcOiUBaZHpv+uChI7sKjvVbQ82DKY0zK9Ty0S3RL6GVxSeuYPHzRL
# DATA hmK6mPZC7L+S5mp6vz2K7DDii+LIUqbL7qMItks4PnqdhQWT8REL28VP9rboxcOwPcWBcjOSo/OmqWpH35xlIJXax8qK4V7V3LLj
# DATA 3fS27JpmHtE+8wTdSZLughC2rcMp4Mr7H3/w4P333vlP3q/k290H9+480l/u/Q933yl4pQRIDxMmp45+7nY4tOwV1D0dSuSpuUXh
# DATA IF8b5ZoaKNEOdz+hgttWVeYGN83sJRM74ZzRiqe2Z1mJu1Rg27/I3Yb/tjpcS9BdylP4VBT3Lj6aXN/Ncn0Ph71gXe7iryoNSL3o
# DATA SWE+6GJRVQkOXfdXL+Np843fZsxpeTlNs4udcTLauwOLa1G4qV6iIft0b5jQew6LmPnGAMmkEgqVXBElt8U9minInYUBIpZURfCk
# DATA tnl1KLrV4DvMFD3g42d8UQZ2PtiPCnAWTKbj6GPZQrn3aDxVB6/1R7E+9yqlgqyb8vWdfEFaLUYVqjai4KcabedvX2+40mHO9IBL
# DATA W+h63SRbYl7MPrGJ3UuKfaEs+tn6aFU/Nsok08PJJGz37Lh+NF9qi/5bN8/9lZmuTublDez18/vDzmd+IRDLgG1o2J3Dybb6puzk
# DATA lzfIW2uSKZGay16WA8heYn7tYstHf6Z7oGibjJ2PxooiGg+kfGgYa0f54vEkm/asp1+/9/P3fvbOO6eWHD1Js6RFT2blFejiegMC
# DATA DjtqBoCRaFtVY54UoefWM+zdO+N99urf519U0cltOMv3cah+pzlAURndlCa998KqGMueYRN+4RN0G2wx9SD/g0dTFYlch83nNraz
# DATA yQzu21XxKXjyjScYypp9Agynd4//gRCrCejHasS/+fprHk87U0aDqq7Wdljveu9j0A49Rvd42L00hJey7dH4FI7IqJkxRB6yc/8e
# DATA ZmFb7yXYx53VyLbxobf4ejceD6LOFsqIKtrHH8Mc+Jjstz1v6+OPUWIff7wlkZbiu6auxDFOsQ+iy3D7ref/q5R8vxrM+P/wgPP/
# DATA XcV/P/7hzWk6vtmKhzfJdPBGR5NeMqy89KMf/YiFO4RXi8UXWRjDGgNWfLFckYwiDb3VG7geaDPK49lWv0/dwgqvIJYpalX9DXua
# DATA 9OdemMI3qL/G0AcbW07As/sTZQXRfO1NJ3HffOM5hPmW9pd7ISk/jEMyHNv+yFn/5KQ3FhieuUDtLee85Nj//+y9+3Jb15knOn/z
# DATA KbYcT+8NCdjgTbIMBVZTEm2zrQuHpOxOUwwKJDZJRCCAYAOi2DS6fOl0MmNXctKVOnWqq7p7UnMeQFastnzNK1CvME9y1ndZ97UB
# DATA ULHTfWo6M20Re6+97utb3/X3jQYd0XkionII4hnKgYLGoB0lIkF+RNNOt6e+SPmGEPO9YtI64K6F+BPtnuASqYVBph0sKoPsZxmb
# DATA AmFuSADNcd1ku/f7B4NmK3sXgA9kw35f1BUlpoluLnAoS4SYlGvNEVHawEBkMf4UYXxgSeV3dPkbihsUeLCEobxBIRQcRGN0qIpL
# DATA sj4SMvqoNmUNADj81EmSoTaGEBgzlLIUVi0lXXqVtvNGfnIE/jKJwVfiMOOzfz57Fp19cfbk7I9nz198+OKTs6fi72dn30Qv/l78
# DATA 8eXZ19GLX549e/GBePZF9OLDs+dn34gi3519LYrDiw/Pvnrx8Ytfi1f49dfwsxaBHAGcPfWAr0fuDsU9pkfA1Cf0I2ceEOXZRs/k
# DATA /NB0Wpf6kv0inUgmWA+a59boqJ/Ld1kX7JyNZr7XbhN/Ai5ncNfWF6WwRjqZVhmFY0R3YoH36CGQj76SclMt5grWQvS+bo0owD84
# DATA IiY0IkRL6Ja94GCaPwYJso7SY5HoCTXtHYodkLAQCt3s9pISbYtSsZwKsxh8vd8ZARKN1wy4Kbut6FI9MC9gIjIJWkXrbOp8RBmc
# DATA 0AuCuRASmj0SJfI39luGRG/NJ4v1G7dMsf7W2sbqza17Gz+xu+yJ2dY4zNbs74I8OH+LaeID33rf0GDh5KW4gXOclJK3dqMunkF8
# DATA yQecbMusoFJqcdBOMSIbqKCWChTeyfWaVp7tWL8qO6fz5SsLY+N96fqDtHSJH+ycLpavLIEcZDZtkIX/dfaVOP7/Jg75R0AgPhcn
# DATA /htBAr6Nzj5DSnD2R0ESvhMvvxMFgRo8KYtn4skH4tmT6Ow5lPhY/P1cqbGRFJKisANwKImcBHFRKY/IBlwf8vSCysyYShbpHN0l
# DATA V7wdg8doXqtWgfbwvKoK4KhXm/12VbQV74Tnef7yvDcN/9fZ50D6BJV7AsRPEEQanhipmBMkmWL8z+EdEMRf4WR8A/Mlfp59e/at
# DATA IInPlK5biKmoB7a0peXY0mcvRD+usw4ai5fg9+K09YHePIfVeQ4NQ/tPoZtPZu2+JvF0F7z4zYuPgKyrxWMdgaHBRu0LabCxo6Z+
# DATA b4gYPfivJ5yLcdIL3gSWxUetoXN6rCq3r9Z2zOrkbJ2QAG/qakNL+dIL+aUh2kusH/dIbv+0unOplIjDWNVnL238XUU8vViqXo9Z
# DATA 2eupx6lCcOPrAqjTASqTxeyexikI9mkaj8kDWL/CT7YXd+ROErNWmjJ0d7w162jT5sHIj4reOxF+B4f5xW/PvilrCiBPO578J6Lw
# DATA E6hIFBOU4ewp0ACmD6JyOddfv/hU7LDvYHvCzhW/f2PMKgEZhk4yjXVhB06yHLc5hfBlu8sbdfIkTDkLOCFfi6MlljzCQX3BzI7o
# DATA 8YtPBZdj9pgVUWxoAGRDk9rR2xCZo2Gdj9Kd6+irZZ08XB4KUF1SAU6hxFgafqE9SxSBw4gbk1cAvlIEFvay2JbwHM0fohj+W6/7
# DATA FHpfvuTCuX8p/Z6G8eLjwKp9++JjMSe4jeFa+hz31qd0bsP3F95O16x3YhuLCXtGEwlVe1v2xacRlYCHaifwcmO3Q6stpNRk2HuY
# DATA de31LTZgC3LxIJ38W1AFs0qXpaeefwyUXYxsZX2tog/jDBuCR5TEK+vrjfV7G1v1pfmF+QfdjdU7d1feW3l3tbG+cnf1duP+xu06
# DATA p7FB7vi4+SirLQHuQze2TmGsvxSdaWzde2f1LhorcBDEiq/d3VrduLtyu/FX7201NldvbqxuYRGWf1Ms2jjMHidLwL3b9T/obm3c
# DATA 39xqrG/c++uf1BcedO+sbPzNjZW7jdurb63c/Enj9trddxqrd1du3F69VUesWTTU0GqB5OpyYaEVQl09a5BBvmFoW8mg4eUNKkPm
# DATA KsSvK5cvL132luhfiXZqYkNb88UntMPEDhZ1wUv63l4U3YDsPTkEozpvllEwR7itNhMwi4sTuEGxo+BCFF0GJuErsXG+Ff1+BjTn
# DATA mxe/YWaQ3zyRupYA48f9NUx8ibbQ12xW43TsG8tV4UkuArga2zsWfw6m77DZG03YewqebpIhW3dvW3y1g2B2+F0hyZdurQ02tiWG
# DATA ba2fZYNcyDiPssGgLWT6ONa6EEKRRNWHtNz2wLO4vUeBBYhfoXxmJQ2NdjNwICYtCDIpoA6uu7MGTq/+zN2ldu6AFU0xpFQB3Mji
# DATA m9iWeLjfqF1TPy74Zb2b6wsksuJeEjtH0JxntOV/e/Y7pKzwCGgtkOLPQRUhjoJgQKDSiiz94tcWqbauY1wE6gM+5fnL/XngEW9m
# DATA QzCh54HJyGkv8U7kwyQr9O/lCJnGb5Gv+RI6B9yDc6l8ywOCf8Rv9gMANhPOkTjwgr8QFxx8JKqD2wom7JlekvC8s1tHcd9mmXm+
# DATA Cr4Sffk13RvcCW9YdAO7C8CsuOxECXbOgieodUHj1QbUXVVQ0DFPiFebuq40ikmYbmzHt1a2Vm6sbK7CbRTvlFL5rWmUSd7JTlBn
# DATA V4487aPTnrKu8orLV8GLVqwVbNOvceWAdCMxfEYMCPBo8FDz0rSggrMUpPOLyOq45q24H/JPJS4rwQOlSINAAi2B9UeaYh1TeKL8
# DATA rnBFnFOAj7kKegKBOJl5GjbInUSUa+c4IaCdc7wayOakjdLS2AyWtqy4rbtieMbxhbGQQklw02jZh1ElRvnZz2wpbROSp2dgxekt
# DATA PDGFQ0LjYaeN8D9i9vFPuTQUgAVPsMOy99SzFfpIXkwlR42Jn5EacxxqDIyboIpL3GlDn664lHZIxAb5T/bHvrTYDkH9JocLo3+Y
# DATA JkBWZQxHPMfBxGvrK1QBCKJvdXq7zc7a+qMr8qHTazE4tYfF53LGmLtXj2WX/InnHQ5Q5RzQy0pGSEpQKuF0yO1lKpZRgIEi6agr
# DATA mO7koqyIbAPg4wVXGp8fVBhjcZN2cU2oSChWBulTHL6skEh+SIoxISd8hUrz58HrAV/QLXBN8lFPkcR+iuKdSSEi0k88M7RqxoVg
# DATA HXs5I6FLgmfg5W9o6KCYit8C/1p0OxRQN+MekN0yKS13+6UJrd1ZUY4KqGl7BrKgcXGl0dnv6OZ9il3/Fb74ksf6Ba/ql7gSKL/c
# DATA BAlDjevu6tZ79zbecfil0BTLdB09Hi//ztG5MuHiJfCdJcZxj1johnnjOYw9M8U5XldeS5pn8Q0mEJFV8r4gBr3wI/SPrc15XkOn
# DATA Y4t6K61ggNX2vVqxNJE+nw7w2v9jhHI4iafPlCHXdP20VDZKikJO6gOUeZ9H76z+pP7uyu37q1JPIh44njooCaj816ZQQPpKiKHH
# DATA /LogGASdjUQNE4YR7Pm3aGT7HJmt70gr8SEK6oZwxbpZ0uaA4PVlPINQgq6ucjRE7iy3MVte0T2dOMGOmCr+/B8s9qG2lKbWWC98
# DATA 6gxAfP0LJXhLj3rRM9NwKmMqtEF1bqJftOW9zcK37dpuSLLA5MI0foEk7pdSR+TRMaLHMKbvaOhiUL8JSLX62IKlrJEfNhcvXzFH
# DATA 02ofQDRjXXoIpFykpL1sDbswWsLiwW7YDgiHbO9w1H0IhwzZ6E7zaLfVrEmLHuZiMOIOSuVoN3b16dSjlGKUE6zPGhe/P8we01/K
# DATA VkORqA0YiLhStecuC++93tD36mWrWYeSlRDJ6xPfijpbcGqGkYA9GO/oPpis4QPxE26wvrYkbr69ImZu8/6dTU11QcvYt6zcM0SI
# DATA kAaNai7pzmA3Z1KA4KbRRnK0nuBGf0pnlDaUOAjqsiZTLAy3ao4DoiHIh9jaPqVLcRTFl6iHl9Dh3+mlXJNHiEbQoKXR816mW6QL
# DATA xu6YouOmLxM6iEtGSskXg94xsoJe300vhhKpTdAR2uS6C00lYh2alX30fS1FUeKsTgnc93rHxYYSaQZANh66HeRoCldOEqnvDB4G
# DATA rwtWG7/4BdwgHwuq9Y1BbjEpYx1nsBqyQ6AVOLQV5Qve1uKpRyxgg0s7R3As/+T2kjk06iUo+iftwiL1ijE6nEZksOXYJFVg0Ctx
# DATA 32tv8ZTisFNwu2Av4WHmPpSu3rl6wryNVVBxK2rLotqJdq3JdVA/sIuxVIChy4c0snasStD5AFRa7om+333YhWh9BfvKX8ROcBGP
# DATA +8d1d4sZ2wtV7XIx7BWAR3IF6C53lSY4afKmo/Plz2MpPD04Mo7Rh09QNjSGUjz8uwh3Aq+4AzQPsb3c8n6IZXL4CuSOGCRtIpht
# DATA pN6A1oDxNFjRtlxeRJiLd0qlcJXGcJ0dUtLyWvBLvAqkogB6sG2GjPC0wT7bb4ueDdCFl6veoehPaBXJvnTX0MFz3CUeA3fLWgn1
# DATA TdGunPCtQRK77X1iCYyJmOVLdzZAx7HNWURiMsRhWhoUQqiRbUo6QqOn8jiGrBXvWNRVfkD7CDYHqoI2epQ/0OUh7GFjHC9ugcqA
# DATA P3D27mwH6v/lC5VJ8t8LyvUHwRQLUfnFP2gqRqpKQcxRVhbcmRBHgTX16DjSQEUhiXW2Ray+dQvaJhCm9nhR2kFkJklv7ua9DuRT
# DATA MyaIv1T1VuHB3EyXhODIe51HmCkobwyyTnPYfpQ1hj0zTgoYAassmlT9UCuLpa8obmUCP/8JM8TaAZCY+KdgYcWZRUUGWO9RGD/7
# DATA A9w7JLU8wfl+apgR5WDloUFi5V+H0zuMV9dvRN1CWkcZ/0Mgp8Udttl0e67meAd0s9Fw0AQgCdoJUiMh+FqFJQMoQjD/2jYDaIIH
# DATA XQjxpTxKneZJNsgjyOQaNfeHgGPe62ICWfQTvcZgLRSETmgrqiFlqQk52Gj6Jm9M+V160jzqmFepfkHPKSykUvhd4XvxesffxBpZ
# DATA pxopvbp7EAqXOOB7GtSvcmv2uTQWQouBxs5CXSKu0JTaPQ9BXn0MBREddcK3BX26asdv47i0PAoH7jSW6ElxLToda02ItDnc25xk
# DATA crB7gd6p7szy60LO9glytM/xdAJXq9zcpc4PuQ04Jr9gR5FvQM3wVBl52EDxtIDekqWNxPfPUedGakukxc8sRYTtCaMXK2QXZdAi
# DATA efI8OZK5srCIYlyeVG7SzTlnSQ58v4WucOxk9KOIUW0Jl4mBhtrdCjq7qullbC8hzz8iEKVep6VQm3A7zbl36jQn7KCQAkw9qh3+
# DATA HhTKLz6SHah4siVF30t+QrbKLtT6/PKMYiE5eQF2cztWcw72NE05eVTUmlUKeE3gDXVjtleERh1Q/Aj6RywtzT4b1rVTPBdS1WDQ
# DATA UskTOT3QTSsv+kLyQ5wTPDbZJq0ktJRrPqdVmyE6UW5jxW6jvwnCWFhsXrGydIqjRuGUKS9liUStzpbdsjsIWT7IzZgvw2KvLIGS
# DATA CrVEb9z5Oo8Q7A9yBsnXXkvVc9RuYP4lcTcgjneWyCANI5Czo7EG2ISk1Mdy7UD1D+KQaW06xRtsn5m5ctQAMAWp3hnjpECxAp3U
# DATA 78SIP0PTBxmNnkg31chnn5762iiZENTevOpwzyAEYNQnWWnldoEA/kJJwDwd+tvg1rFfhzePLoMzJY+23+WgMmVdD98Qg2WHKVhS
# DATA xvrgJxkBbROM9ujI1AmZM4mk1eiabYyXBaeRztl7zD4/AHDYFDN3KFhNXY/ZyUH7qIk+1MUMltE9Lu5IiLIStiRO3r8vMeuAbdjs
# DATA RiNWzsjrFomu7SUgCbrZZ8rd4y63HR9Fh5GemYMrjpiCbWdHLvE/Wva6YPHIYd3zAyN6yDghCgBgCf3v7IZIN63bl1rwu/durTY2
# DATA t1a2VlU8zNrqJp5YJqIIDwQ3LHdGjwuV7EXEdcryUN4mOxVwrLXEHuWT5lDcD5Z9WtmoXPOlESfG4TJH7RzAqu2oMFL15WEDI3+v
# DATA BBKHbnCsEkykY4/hXklQGBWNZ9pB/KkjtX5w8HWcgb+I5nuvvfaalojVLJsB4hsZoUgwcnD2qN0b5dHanZW3VsvRKKfECOAPeJwZ
# DATA 6aK7Q9b9icPSBzRMo0ZCuot+PuoNm9HPxJaAix0X8hjjwgeZmNpRhtHnbUQtguxdLZZiMSxj1Nfh5hyMSCSg7Jw8dCfcsc+olM/s
# DATA kqZ20J5MlKRnlwDlRYpficXknhUtEJYrezKb8qHtNLsNApYEvXKDufmEhlamWYaY/73DNqaBN1w5GXOECUKrDltaKg74h6GibFCV
# DATA +MJUK5D0oHNNSA8qFfIqjiHsAoPUHLcBpw3X9Lg5aGl9Ath+i1XCpFbHYBMezqRyHuPxj+iCYSp8vibrKEWKPZFG3gi5tGdC+PyY
# DATA PGMcLRH6iWj1+K8LfAodiy9PtkTCsiDkQkhxgg5Tsmcgwvn7AIv1/oNXA9Bwpve85VxCqkXo1/OzL8iKDUoowVGjIenjwFSwwAKC
# DATA N0aQhIb2iAKTMd+7Wip+WDh6fm+PP+Slfim5XnuQ0p+l04UyBfvR17MMWrp/kjPSh2i+CA+VzEz++OTeauiB2tvNG6v3Bfsb2leE
# DATA Pynudy85O241pVkNimTmMWfKdvoNcN+MXYJOa2TAZ4+ZSNBcwe0m4NEg5Ph+gqBgllt6Kq4kiIPant+JLkbLpe3assOmQcXerMCZ
# DATA oDcTx/d79ooAMfsJbmFebo43UiMDvdHnpE3igYPvxyQL5DXS2wOl+DdFMcSW+gUdJssL+XNW7D+ngHTS+MqdpbGgc/v4mG+4sLgC
# DATA G84H9jYMfCOz7LhF+fmK+UXZa0Fbk9x9ahQyfFYw94DZQ6ZkVp2MTSTe2a6d3RO3FXaWnHACdFCwbXMH+D3tD6FcNa1uOO2j4U9M
# DATA jVVISa7up+7BdWdOT8o5Bmn21VsKtyoXHZMW1FiM2dvib5XbEUyDfKZmwCjkD8nwQ/Z2aailc/ilWN4NFKv9D6hD/JBiMx365Blw
# DATA nql4QpdyUW4F6C8m6LCOHzzZJPYKoIrtw2O9JNs3c2LktCZ4IiqoGDT07taa1HZXzpZ7Wsx3qlLxXPWyYJa9+fwXMT80Bcr79WsM
# DATA LPzMi+T4DknSx/jfj86eMo9z3rns99GrYpuSnbBver2ue46Oe57Nm3eEFckO+48q1NuPf6uNbey4wt3G33hz8z/FkD7D4MonL379
# DATA 4r8z8ZbzI0Maglq3P1Jci6iAuQZwnf4Id+zHoqZnPhv1lYp5YYCXekHUGLvYr69zwKABLsuMwtKi1D9TVah2Xp5//Yqclb1D2jfY
# DATA DvnXkd3tASKrPUCvFYRT3fFn5R+tERdsiqA2+znefOiMiA+MMRTp7dnFYoJyXum+C4Uo9o604uqCrhs7QVgCUkai5n7RpHzskjZF
# DATA Z/nPRpSuy2LLefmW99kHnh7TI11Slal0WzIzAI+dnlvDx46VPekoz1bByXcd0SRLJWX9R/4MWDFwmk4B9OhhdpIn2xe5Hm5ix/wk
# DATA zR4PQRU8m31Z+vKZ6nfHeqEEaai95rmbzWxcn+Hi8FXH4UA71VOp9z4l0wi6oZL1DzzCSJlfC/i6eZ1XHsqS5EOqd5wIy/4cp4IO
# DATA xHpuZKomCrtxhWzYofRXKXS3KFcj279WnwsqTZ9KlFLCoLZnVforE5+OxUlpOcEDn0as3e5nAn8+j+UHF1SB7RbaeBGrJbjIE1xg
# DATA VGdxlUyrr+ngoj1jaLDWSmptjumpFd759umjRks/7EnQJ0DwUBDUon3Ai+bL8jj7oc6FoB/signYc2kry/rwByuqDE9BzVDBzR6X
# DATA JZXnaHHQDl+oew+LXHEK/AN+I53kv0WzGlzuiEwRQayUmLM/gDMOhovqEPEXH8ur3cRIMJjBgBNMmGuTh78uZ2VbH/AdHLsGrQgf
# DATA LS7uBcXYASgmq/KNMksU3fYWu120V7L9/QwVhKLzidQcTiNXs4xIVTxpTMX6HvjxpRwP8nnKh7Vw9bVs8aRouAhaDWurukcDpOdW
# DATA nLUfgkSFvBgkq14YaxKI3rcJOhd3EAGs6aQi1Lt2T1ttUl4LMGpmFEobmxu4AqkI43Cwab2OIkoh8T6H2IEqkm8oIgU2m4524kg1
# DATA DrkJgXoYMML+uZMEy95fQV+qQSb2fxsYUNi8zopy9gwZUcqL8Ze4GNvzO+lAoRXhk8qCwi+qyTLmchhtIRqS+DU8GBCQuPz75wyH
# DATA 3mrjY7GmkAwAMMEFj/IYHeWarRY+EQxZtt9+GAetk2f/Wnhy4bD/Sux+YEx/ibFaYn2+oihQqaGK6AQ9h4OCRwQD0KAcgml9gB6U
# DATA vzZlpo+NheF12OYJhEgu/MstkPZ7/STeHbU7kEgDjQiGzWfrsJ0zCQGcEDAh9BCuDlycMDmAcvGA14N+r0MmbrgxJa9g1DeAfKhZ
# DATA F/YHAROzDQryCnRFjwCCswPBO6LCLiY+UPFjAFcsLsTUH6EJ8Q/jPL14MRTw6HJfOgEF3KGGuFRj4U2BEsag349ffVXGJqstat4y
# DATA Iapr3h9K2wGdMsxSZhf9ilGS3wn1mVOBiLIEc2XWw06m9JkdN4uKcbopDHU4sQWyd6Hv5uyAeoNP9jvth8pLylV49QYJQ/FETVhL
# DATA /46wCv8HuyHU2hXOuTI5DpA6ypJrdze3Vu7eXG1s/WR9FZYVqJk4IUjICKe3R2D7e4dZa9TJBvHY1RrS/5LdXq8zZesxFSZO2JpP
# DATA SZ/r9aioCkWDSgUdMGZezAfrRqEl8cs4hHQKqS258UvWZcvzBHqE7/HaVUyOjq19Qga8LxCn7plgS59zeLDlPTX58iVYWzwWl6L4
# DATA mm8b8bWuVvAomcmUM+3TYjOq8l9X1mDbRcunBzUj8w3ylAHq4uzhjrqyrU2s9WcGfwlfWNoyeDCzqmw64/ldiPF8FsakQTPzVxyj
# DATA P4W5nkC6p5H/KYScRLG9TpNkMavFiaRBzKj6ziTomCeWX4TO0AUEwgmzLZPn6KklsUgwQyOKwrfNa9PuH2BtAsAV1+QG/4alYjQO
# DATA fiu5HrD8ETDfOXe8s+tP7WmsRUhvQpf/2A6ksIVjlHJNLFMVPwWEri4dOHzzXp204eXI1I3Wt1GYJ9VfaUe91CrEulnAyDwV4LsN
# DATA H2SEtwN0dc/waH65BcXui1LMGxQWXCdCT0gnWt9ZUJd75Au+WFfcvSN36t5PNb9j1O/VcUX9vTyuLKsfS+LF1debuzvWE/n3AvnJ
# DATA qcbCZIZQPSbCfPqBEU+i890Pz5D8PyHHiF8CHop0BdB46p96ERLbBQsAjLAelhk6cao8JWrRAkTvKPV/zfUbRV6CPDdZ48R70M70
# DATA ogI6wQlK/S0+Js0aKqa0KosyRIGDV03qWWS0r3hCo4Ju8amFUvxn2b6rN7XnVfAojKUv1lQtPmrCJZSugkTBn15QR6ElxADiRUEz
# DATA 5Itvum0S+uPV8Rb9cWX8N+yg/0DGNmO3QMh1AMBVMh5fnx0IZ5VhWW7AtBv1FQ72KngK31L8q9e8jmn1YJV1xx1IJPtKt8COvoMb
# DATA Rekz0BEsZMipiftAyM6f4fUgrw88V6x/1ZjUlYoZ4ONDCRWusO4++MqYuZXygELanngvgDDXOB+POM1IyGEQHAn1loRfjrcTApNg
# DATA BKd6l7uQazN64hVGyvwRnHfAylZ45Ya12L7JETo5LRwoMUrSUHaKPvF8pW1jg5qRPQ+gkpXYTiu2MrvwZQCAdZYJ+o4CaNCpi5ml
# DATA r0zN9gSztemkvn2ROqapruAZLurBMtVFu5Iffmn4rXvRRyr7arEhQcdP+BhAcCK4iikBODY2kPRncCwj5OnALpJs5ifbP0yqvIP/
# DATA wHkDntI9PGEB2F/sKRTXRMIKQkSIehXQfdQeFh1JNn80bJChyaf4ZY/ELLEWWIcTZSENzoHANW8D1WaOmw1vHbJUe9GafpAHdcqw
# DATA 9OMDbemnn7OTpmnm/aeKehHUXOHusFB1tFs6TpTtkD7dhl7oP25m4PFdx3UJvbkcEqWizWXMK202i/9Bto93qYnpjW7hFHnak7rX
# DATA o2ZXcOCtCNQeRt44dtqnRsB1EZKZw7/Sjdx0DQ9x7jN6DJ4LmVzuGv4lGAhI3n4eJzaD0aZH58Ew/zOeXNa4S8AyZrptW6y+oOTu
# DATA LLC1GkSUXM+fopctYaiRp/EEkjl51uhUKfkEKvCd8QzGJMS9ezm4TZc7183MuZItZ9sdi/GVtZzDOx2AktHBnnEhQIhzNXjT90mo
# DATA EyEbMy2bpSOCz3Z+IANHADBf0B08S+MQ5ZMOABITPoPqswYEcjWIPMlAroSDXYBYnSv03kYao38smLGuhg+HNtSBkO3Z+Cl8GNyo
# DATA PeK5qTcUgM/V6BjTIogk/8hTmWkcrCyl+e4dDZ4kefXZgza9aDoVQoezEojZdAGoXIQgPfRpKEEG6MAP2WEvyHQG0ukhEgmJyuZM
# DATA bDrqDTow3InHUy6r6Xq8U8Rc+RtxttDR/1PDRov3DIWNsnK7ifuhk4GluHfchZSN3WY/P+wNfeO3ifkcP+p1RkfyutHuVMOTPqiY
# DATA 4t12t4XmMup0zcw3CIZ+WqdaZA+NmbaXCl0neqs/BY7wpXRxke1pW7PJj3LAxXK4J2vOFjU1cvTH2CYbwTB4R0x0g9RpeLMQGn2S
# DATA SwaVVmiif6qm3O1ICFeQfpWMK0tiktIveQ02RpQFVAZBSV/KQdbJmnnGOatrc1MdLx1w2Tei5XlP06hk667YuIP2nnIIFWe49yij
# DATA PJJiY5PinrvguoFOzjzz+lhHruFPFb3GbZaKeyXjzSjCTMWW8YdWdJmt+4LPLkXJfLkUXYyS5ajCgp94XvImGm0piRlcOTWG0w3b
# DATA 9IYQs6dLWQ9GOaZIPxnP02jOdlWysJ2HzQNEJOU60oEB7lyLHeZWYiiDRxMlsxKf13wgZa7M66reDdPXca4QMTVO0PrMdV0SdZVE
# DATA FZXkkfe4dB1fXK81j1pXlt9vDo6uLIuHeE8cOKBMenYk8qgCydf6orKBteq9dNd/1Ccg4kRXbmfD1c/N1H9JfHC4N0jbPZ1Hqkpe
# DATA XeqXv9f42mgwgLr25lTslGpaDxRRKuruhg35SGhIXFwM1W3fhW3O8Zk51R5nygcN/6j0B73HJ87PCgn1A9NBzXBv813dtIcbOb2N
# DATA vd2o0cRm9qoBBwuMRp3NESPsgGN4tluYMlh30HUDDd82Yusk/w5vfAQVApZizSmxulzqzeU2UlwUvMJ/bbOYWSzQh1DHysHeBks6
# DATA TcE9JTgaq5dW38bmoTFFahoxZOiAP0gGpcwuPIl8TJo5OOi5N2DuQhoQp6Rjp/k3X08G0EFeT0pW0umGAUfr37R2vWamjobO5138
# DATA nWpfXtUa/UNx3EYHGElEs71GIx7KyHlCuSc7wCslguqJmmetyFU9CbwzpzAM2cBXwuAhg2Nov/7HFb1feZbcjFXGEaUqPK9wC1UY
# DATA ziKV8+1Q5g5z/QDdsUt23axLGcAM0cmbmNCHqlSsGBNNzfvtbhfs0cEtxaRdT6tF2PmCn+HmKhgkx3lth/AbZM92ZhmtejNbXKy5
# DATA xm4svChYGA8Pn0mwY/NNIbRyUhzba7qHyKcleQXyMIS4QpjhXsVWr9vTb/Rchz7Q2M0rfuxr8bDlWsBhfaYNU9hqKbCLzr+TJh8Z
# DATA 6p8bZTXjztknXzai11bGREOj2QJP8E4gIx5nBXRdbbUHLX1IhW+H/XKZWzK5CDHWlNwRUqnHya048LDXkbTellz30EB9umwgpCmS
# DATA O0NGiDu7I5zAzFlSd2Oe8i6o2bOyRltD3OXMYdW462OfKZ0hvmKm7RrqgDWx59qXTl+w9x08xuYa9AYHmKhE76+UpDAb1GXyVld1
# DATA twOCunxZ8t3e3SNyruNBIZ9ljVZ2KDZQt8xu8lIoB+JnTUziD6PscSE+MxVb6CiUEYdBUJ6hS+UTwfeREsJmEBN/UGWPs/GZNbs9
# DATA 2zsBY/a/whaRlyqKeqUZcvaF8jSYplHhfz2cLlmD6/Mqn7/BY/GDpAbNtliR+9Tsu9QqYimz66uNJ2P6aMts9pC17b+To3Et7Or6
# DATA BL+jKRAfltk5CY1L8i3tFMfdQEIYmwZg5WXk2lgUApOarrI21IRUUhOtMSHjSPV7N43AYulvlS4YiKpZpeyiLimYzkML7/p88L6F
# DATA mPJNGTYZ1poGUQvYA55gC34AVILYceA4F/oCdc7D8gj6WSi8oE4ncdx7PC+HqbD64J7jxbC++DVEsslk8hpjlt4YKEza4MObrQhN
# DATA wXEsqZ0Lk9Q0pWNylx/STxNRGAGmgUC9ZaQcJbUjc8EoF/fV7kmUNQedNvJYTItzuqOzZsuorodoj30hwzeHjODYFpW3jzLx1RFw
# DATA x/lhs9U7tvFmUx9mwfYbrf57eo1Wp/iMqj7/h3QZnWHPqQGw06heBMdntBryGLVhSU1oEnYhtU9DKgOE7bpqAdhdG94g5KZV86Ab
# DATA tFhhHiT2Se51hQzWcTM8hLaGpS2QH9r90fUV94iW368/IgKMKN5wUTuQSuS0YuQ6kHEpiihDPAoH5P6b8hM0gqq/s3K1/YaenW9X
# DATA qPG9NNILE/SAodtmGAKJoQzfxQkAD/JCtJ1ivadwh/hIQmZR87EurCsI1frnBI7g6x0uQUkAiwHEbM0ADcV2QwqiOtHW+c7AxCmG
# DATA T5kABGFHAD6zB+DyfrUgPITF3gU9IZBCTyzh4IkYAruW4PymQone3MaCZZzmEn3SipTSBmwF1RTilXVf3cTPIYwm5Rl1EU+exGh6
# DATA qfwhE3KHOB7l0olvAkm7huBflDdO3H9fiKdfyvi574gHc4A08ZFGyrWSfrgew91W9risOMEMTYNNhVA9FTYnlA3njejqRciBg/+Z
# DATA 4BiuYaPQ5fv5i1/JHLCf0VjFAzt9LbrggPEmgJIjc2fU7F6WI5mOohb5KTM4Qx1MApQ8IovKfO/K/Py4cOAOaofok1SJIoq3MyUm
# DATA qHc5Im+KuueAXwr4EQdzapRleqriVBNmxAsuudJviJpMpwm5Tae7puyz6wlXOJ7kSmFyog15L2lAOrqXjEygiJ8u2N26lSpjKs2T
# DATA DlwhswZ6URqWgJomCoaRohZy5AN7qYqf479oK1jRYgXelJqXX1UkWUhnwM3nEdCaCNJ7nUiplNDImwNQNmLOVEJzx0qNumD202gV
# DATA E4gBsyA+yxH0HT3BOi2GtO4DYAc2whwFenQP0zDMus9vTfNuN89CmA9lBO3vReJypS2XV5WI/yWvhA/1P7t/vuKlvjf/pLDXvxFi
# DATA zOm/VvEfsdustOlW4ivzhIWrtc+dQQhAKSbl8O7QAREy2BYTpgA1GgRjYA+LVFqtdo7Sb2Jg2xu6TUVQGNNecruwmU00e2UvCJsX
# DATA jJiugA2B+cnpJgSl8nfcQM9leVA0iRpl5QqX8a74f/IzhCPEqeOFzqFiPP/okW9BajthUOJW/Egnti/il3+ttC7Y1QacpYR/8A3Q
# DATA Gzwk0GpbWTi7+STlKkDDpxGcghpBLmmpA1UHuAdxNS7w5Tey3kc4cwSr9LwwyVchx1Sp6GuuAAEVHuwoMzc/YL50xnmhy6BBd6YL
# DATA bVV2G4ajlcjJqEZ9YwrdTONIfS2VJT02gKgpcKXkKvomJyu3phiheS2w2WeRoQKcPsUBVQrhaoQheWfL5czjLYDLkEdRvTbRccM6
# DATA JakI8gdrVg0pJ3Rd1zz+3IQ2BqHzAzzPnxiBM5wAwtGGom7S6jG10Hhn9SeBY/C/wg0/I1Uz5LalJoUYadZjaQZOESroqMmwACYb
# DATA ZFBtjw/knUn+yURDa5KsODABjpsyY95argC1SDndaWGQ3JLp7+14rSWYMLtiS/6uiSNDdewg1z8cNA2kgO2d8YTs1zX7jgfJvr3e
# DATA G1DYTV/8oQGY0P19/d4GQkQviv/Ftp8rVsA3oehCNxfn7Eg5S4WvRHZktVykyja4ASGMxLHyRAwClJjs5p90fzIo+7luQcPfhNFR
# DATA iv1NHCR2P15qJkjDQvB0JkaxI3QQO6x8GENQVyFvGBaLwfsQfp4me7PNZGn6xNVs4lcKg3yhP4bthzEuBmabCMeWhMgpwXt52w0e
# DATA e+xyMsEBtPSywFsOLQ6AGPq9C30xCdXQc1d6WaTKIA7aD4RT+e/l//uysKMqU4vN4Po5t0kf+xV4GCgz4W/PfleOGGMtqPa04J1+
# DATA AOhA9l3Gg247bRXh72mRq6c8KwvOV4K1z4jXZ7iAK9f1ilVePza+NGRV8b2id4V9QghAmzxOxvqzy84VbBXJxhMmn+5K7SUO41RA
# DATA 03Mc//DlTzDfE3e69luZwKtaiohBbygYIfJbFIesJqvYFj8oYFn8QSZXgzNDAYNf8Afj4rq3DWYEaSQI48Cs8KfFDEsppL/x8awD
# DATA hyUIjjk1cnkbbd+pER5Tj4H0gZNMHfQIekwFJXeCDZqITYHaQZ2lFgJFNbLB7+OJHhKRDXd65xwDlPY7WDg5IHLL4HUuay8N1R95
# DATA O8sVZ05IVBxSXKH5lr8859yfXrwoHpWjixdVDWM/pXrZOo4Wgpb4OhF97XfQz/9QXCHEcsBfDdhvNquaay5VlgXbcA9OViKfSOtn
# DATA nh9TwnFC38tTwi47zB4nS4ulOZUUAfmuEF6f84XY4uv3Nrfe2ljdbKyvbG6+d2/jFmr+qSEnesIofH9zdQODKIzbUr28dcN+5dbi
# DATA gAvuG/dsrVqVP2qnshvjv9TUu7Vbu7y8tFgtrv3NjXt3txqrd281bt27s7IG4fvx4XDYz0XdsNX0isTrK3dXb+ti6o1b5eb9G431
# DATA +zdur93UhS0OazTo5Im1qnrl4WhtX62BlPX2e2u3RM9WbtxeFb1bfXPl/m1YGsF+jDJ/IHdWtzbWbuq5braO2uhkIl/AigVXdnG5
# DATA 5NX23uqNt+/de4c3ROPt1ZVbWG1wX7CmXhxUiFzkzaxYaPuI0obzued+czjMBl0MwPspTPwgSxGeOoOTX8KouXp68dXYZuhk3kj+
# DATA vIy9AGtkescho9w9+GS0q8tzYr9GLfIIjKxsv9M8yOtY5YTEtlj/pToCrIoafHJ1CV+ZxAE+YWKACBBAC2iCMeJzN5OeefRDSsv8
# DATA yg6AxMRIEv7VzZUEv1+JHwwedAH39ZVz+fshYKlSeFwD9x5OE8VKUX3DcnYpE5IdgNrhD7IxMktn2XT6zROwaIvBgRkihb/BqpVn
# DATA V5bT3SvLbGWT0yLxoCjSyPKgDmSF47rxpn1YsuFz+N32Q2YY2EOreTMbDNezIzg5Pzsero92Bd1+h6HqRU+M1/BTvIFfLpIuucO+
# DATA C+tOXrCW0SHRL8rR1kmf/vRWxZzYz0Hlxw6QCF4scy8+wcwCpBLUyHJPAEoGIGM/RE/jj86eo7Ka9LYI4fQ8nPCUd+b+K4qxqZ/S
# DATA fhs/6OoO1eNTRnQVe/oVsYc3V2+/ubm1unK78fbW1vomfimW9PXl5aU5rGrl5h1R38rW2+JpXH3UHFQ77d2qkmSrzb2jrHKc7Q56
# DATA vWFsHgqUwcAYIwSwVmKHqQISGqxEJdsT/wziOJ4TG2E7qmxGgSYGo24Va0vz3t7DaOcaGP4IwwQeCLJWf/XVRFzSURWEgWo3G1ZH
# DATA 3fZjddIukB1nP4r/aw6n/JVXX+UPX4nej8T90o8qqz8Xw8NWttMdePvqq7HREHb+KKpUpneQFdZz4v9nj7O9qMo+WchboaNjmh9G
# DATA WD6qHAC2Z3bUE9LB/v61eE5MxY45izC9DcwNnrhoMkq1NkgcD2ZwNLPWBciwEK3Ff501hceDXqxxbQDmgmBt+FuvWX7u+017rcrp
# DATA 598ehEciX3iphYwv0AISJnyfoRcHuG08AWE75OgMm7oyv6DIoMQ14/qPHkL16Icw33vt8uVyhF2x86EfZcMm4NeJEcvvyF9Bju+w
# DATA mYtbaZD0QH8rSFZG+MEo3sqPwbcBwIcvCGkRpWgoRNNgFlHuD/OLi7MOmrUCYCJ74oxfPJgyA3uHoskEBy8tlcfN9pC2APJTiQxl
# DATA bR9lvdGwvjjPHYM7zQzEtNJiI0SGYBbuIGgRKbgEbW81O0LONDTLWInyo4RbknXNsgJSOBs4z04bWWcfHIM7WA4bCpG0ggZDRW3j
# DATA JZQOoif5XLzR8Vv4RAHviKunvQ9SRDYh2SDCgoiSeRUcAvYORQVpX1xRSkGva/FOEnR1PvqxVcZxM/pxPVpYWph/bXHmo2T6G/mX
# DATA Ee2szYqGAFPBupgaBRQsRm+0Awvr4bPmPnN1MoF4Bf53Y/WttbvRzdWNrbU3126ubK3i0/TidfxXsPveu7gsm0T2cdNaP2jGG/Dv
# DATA /eF4g2F1m2Hpk7aox32pwgBPHnERpOyZlOeddH31TgOG3Rj2BOe/gX8n0AkhHZRKaat9kOVyCrDXyNvCl+JSBscERuhp8Etxq6EH
# DATA ABB5YzpLVg0pQ4chvxu9T/W9u7qx9uZPGn99ef51QerFlIlNfvNtIdRYXwpRo300OjLSiMO3W7c3ORQI/ny00FjkKJdmS+w52MRA
# DATA DFJxa/WG4LebwP3C9IGoyyGYgYlAABn0iv9YVWbHSTHDDCoB+Hi75kClDkNeNoBxwZyAnEYxvi44FPW6SRIvLL6Wzov/txAr9lyT
# DATA MzEDySKAcDxO0oWy6lbF7TKkBW/mgkE8LnCWgU7IaT0eNPsN6lEiviBDRDZoSKJRV1Ij1Ck4stGgSIOh7xhrr9EnQAf7WTbAbbbb
# DATA 7jYHYhf0BkfMZav9BteO3LjFzdjpPQhd9gPwDLZw/sCzAuLgfikTM5mQvWK7VIhcYOKOD+NSYWtyCHkGt0In2Y/fWt0SRBBOYnUh
# DATA XQCp520xTbXoVM7WGJ7dVEtbi/Y64CwF4pH4P8heiTJHqTRpJhfn54EYtlH7TV0QRPhRcnlhUVoqStsLO7BHl+fnJ88WXSaEQGSJ
# DATA d0rcZMHh3iZLDaYEsQaOlK4IocWrPLd8Ku2bCA8DbNG8k2X9JF3UkUB2QVpQm7yZyeB5NT9AnP6vIwNB+FtKLAxSCkTpbd1cR+cm
# DATA 4NvTnwk2FlGOBGEqU5OlEmdu+SOj+gOR/VTmbvEpLtg2/o1SdwG7guxuhQw6khORIgQYFBOt0Mnb4MEl2mRfqYtwvpgNaAz3+rj7
# DATA 0WmM+Y1Gp9frgzsYxf+VI2BsGmDegevXCgqcppwT1YMgpG5l1ZdwwhhbAaAKW/JvoJ/ECPO30zgatcr7GLIJEx2dhj4ZS79pzxnF
# DATA MEDJmLRfIhfwjXsxfmdZm2g29mPKjQNIddE8ktr5mpQ+4UK59qBrlNiuCaruvI7nJkwGiArWPKv4VmvZjUME/brkdEzdArWCyTF7
# DATA IveGtdbWrrHsx37v9F0m1u/q/IREGsigc1zkc6XGeRJhhoxnkMjOyibD0ZOfMpNGyyNJtbE0zdHwsDdoD8E4qzY1cEWqV0LEJ/X/
# DATA fqwprFqY2GB61VwM9oV8SndZdHo6F1j2q/ORZGGo3LU5d+kLivAVif3U/bHeofIyR0mZau2RZj76u+in1QfpcdbpVBC3h7QSgofu
# DATA dLLuQVa1MZRflX0n66Y4tKe2WMytEs9DPQVkRNT7VfsdQRWMAu28uQvu6cSPi94ZL4dwH6PT2aujQTuqL88v08vx2B5AVXRJCvRL
# DATA 81cjqck+Vcs4fnWQ/XyUgRg5aF+DCsT/B3WBbbXgpboUFa4UaEZq07Us4jREaEBvgIGkt9frXJs7FedqPHWt8k7DlHgCTQ07jpAT
# DATA /LIBqtiCr/uD9iPx2v5WdjSPkGtNF/nfJSoCc7qolqdgS+F2qI7yQVVwWoOMZqR6ODzq0HuxHj0MgNCfZHCDNxAzXKxvVBX/SY0P
# DATA Wq3GoWAqxTr8deUmCSoV0B1W7pEJQdwaebe9vx81O8fNk9z7agOw7wbZoLLe67T3TkDf094bclBG5fgw61b2Br085ydWNWp//fTv
# DATA oupjmABwfK6a+3+v0wbcBcH/NnZ7rRMSFuf1Fj4Y9PcaJL0Rxyz253zuvAcebtJ7YGbwL7GlJ+0/7CLuv/AxEaN48CBNrl8wjnoJ
# DATA jk4r655AyNq18MlyziH8p0qnkQ8SnKO5OTIUra2/e6Vxd3XrvXsb7wD9V11stPuPrjQysEflsVn45r27b669BcY4bDtuid2Jjnrx
# DATA 7qDdIiSzrItkQlSxLF4wH2I8hYzVyLeYVTR6fcwYdGq6S3WzIbgRpFR3eiCOilhxVB3JiuJucxiPuSoFlnJq+yBB2QqPRnyyAB/Y
# DATA WYJwvMx+SV890yAKaX6g/62y9HE0XdVn8MbjoRjOcSZIrXxLvmQFcJeykIe9RZfs2vqjKzVKSEWu4VL//pwyy2K6X058wZjtykOV
# DATA nHUctznRg8A2Aac97ogRZwi6RPIaly+3/W93HJCfXl962MnvSdtl7ohAws4kVBo2Hm9BynXDP9B5xypvbk+FCqOBAM3/Tfj2iv4W
# DATA 9nKg6GOw3jU7NAL7HebMxXehJp3xTXexM7c3DX4hDlXM8+15JU49ZmU6ZlQ3/PUn1K6mUBDiXFzzEL9JHmsjuXT4Z3BmZIQFphm2
# DATA Zknm9eECQj5rgAjnb0LK8DO9WNA9nM/Yc0ygQDNe4fPzfLrIYaoPCqKAn6mwxvOkrVcp4YpSCsCp+SH8NqejX1mt8lbAneX6fKIb
# DATA D5LYIkdDmnyzDkdycKQGmmdDRgf0lwJXffYtfiaToH/34hcM2oOwPtPcDpvDYRO88Fx8VEXXSwUZh+WHQbcqo1byIUN5y/AdkwUs
# DATA 8qi+MgQ0XZOoalzcSsw3Ukxtjd0wi2DPndvoPDcS23T8xKM68MmeuuAWyU/yvaEPTsuPvSsk4O5GJQt923QDmP0ZI3v95M8yDwCX
# DATA 9lwPwfrvBEGK/fEAyfcDDA56kKaXHqRSzmLSi74lqAIYDiRuOFDJ+TiksPPdWbg70p+lNOl40QnileCsMWr0vkcu5tZyk7Uq/12J
# DATA omJmifGOkuqvZAaMbe274BizCUcAQsQ8yh3WY3pH1mdCTscI0yL7kRtQcbjs/Cbk7NmW+gfrEpTPxSLO+1/Ja7bo64PjxuQK/DMp
# DATA ywOG0BC3var8x9F8INuq2wf9odc7UUF4Zs9x1r/U/SmMW5LXaYg3ounZ1hML/o1gz1goq5onfGbOqPGlO1S/BrkhyXlXrdOEbakJ
# DATA aXDO5L1gCQHyEy0DeO2HeGqEPZDDqkXzYJk3BiqejOcsR9IAU8/Op7KdKde671mmTiw4YAeYqbnAvg03FtxRxElBglyxrZ6g0haV
# DATA 9ahIFFzUh6TaR5g1RL2QN3mIZPn5Qrb1PQ3TKTs2V3TnhFbPH3TZkQY9KbpkhPxNFrSUtwhcIdZ0hb9LCpgQ5vaQ6BoBQz77mJIP
# DATA pHVbqFFPWmNeW6vjugNyn5FgXHNSGpP3vsMyWU7KvsgOyTA67YPDoRQNynxdNUC9VecAYvSVEs/RXwq+q0IPwJmdPJIwSF4WzoZ7
# DATA 7MdUpbcMRsNTAR3ojYb90TBpDg5G4GZtBs96ZlsO2qAQJv6RDkZd/TWAQvXFKLMG1ctGHVDByj/Zgrtw2XDvdO1tRvVbVH71cR+y
# DATA LE/hzfSpAiPYpzbHTAcNRCTVXbDv27BiPCZcKTBL/oDtyWQi3GY+bIlxpqAo7CelObVAtAcSlLP3mxBVClyUl+zS2CpRNVKlxd+i
# DATA uMv72jiJE8YYjkqktnBouiEhf6bsiuuPUcG5kDOJPUrmJ/2Bxhb7KFlFxvSR7QKNiJsdAuvja6cU1CgFOEJMmfcLMpmePbsmR0Zc
# DATA n5VzUIuyx81Bi/RD3GPZun4nD7xYUHT3N3xt+bxtx+0++lL+DP+LegksjvFTh71jczjSkUrVt41/4UTQX0D56CWmlhhJZ6tW9oh9
# DATA 2oyHmC9KVD8C8Lac/a/ULyv2niotVM+Zk1e0WXgQVJWhEHA6bljm1NLW6d02DmPH3cTFGTnT2l9WIIfMwmVIA6Tqe3nB7ssI7+aP
# DATA 0CD+98DbvfgwODCpKZhxKxd1qGCn+p0Q0z6hG8aaSysLqPrgwAyaYmZep61h7GlSuJGI5o+huQd0uiG+pQEsxsUzurFSwdyTH7z4
# DATA FSKlfuQqOLoZaftQWkx9WqIaqy9qAezz6BZeZ0afZzu0Ebs0lyN2nsJpEMeQrsfYgESC81gBf5wm8K/x6Wm6iVanlL2rxmNAUEoW
# DATA r5aBQZ0veeEcbpSx2QiHc3rtiSM/GFK95WhpCQRxk4gZ+Y/kfv/po+vJg9al0oPU/EfUxhSGB+xj8lNdkBXEznqFz9MDsWn6wC2B
# DATA Kw3PVdEqVzAHL+kO3eXldVoFU1wWLV69BK4jEoBnMV1aShcuaeW8wbuE7iV2trYIqfmJcbVYw2WmhzSC/StDOIE5abtRS168fbn7
# DATA 6iPvRF6L7q5s8Z77A+xzUAmgswxxAOKXZMmQ6ZqwPQOd3RfMzrG4VioyJw7R6O4+DyF8bouHIz+MuD5P2/iFHIJ4+MxWhDxTkM/n
# DATA OnTsjxNE55mgrFbfwj2nLkt9gJinhj87eeCs3gWb9hhwu1GrBV6BuQHUw1pobCBo8wld1cHW290cXPNiwskXV7QZ/q4AK2zNfkGG
# DATA iCLjEduaZzAc3SLD0RRz0SpKf7AjbIvPdGOR+tK1M/lF1yYahM6TtYJ/vEQ1cpmwmoI99v9ng9IETqbQJGCZeMg98BnGNj2Fo4vF
# DATA n8ONrSAMXgKM9lpkVW8QBmV7kKkCCNxbJn+HmXSzcMEU63yJ4UxQOCUMAgBBGWBIYcFcsOWjYQ9mj+7Y3v5+XGBoRlIIHN836Cki
# DATA rtCunAXxFYaDITX8GPgQCAn7yMTp/hwdwgLRXQ70SgiQlSMKrGy85eji5IRF2zslI7QCxwyXAwyw5ktes7kEsGuDi2scjCAMaCzC
# DATA 371EP5QTaKA6qSa4aSLDBzx0lRpBBfuVo3eyE/LZBddt9P2xXAH1JHbjUGyh3yT40CYZVWlbYDJq0f+EoX+1bP0rsck+QzODmslr
# DATA UTE6dPhEERqmSi1Ic97MKSzgB+ljbIKEd4cJNwdMe7Qizk9tMoQYGZgdu+SLT1JxSClq4gSVIaKL3i4K+6QQSdkX5O0wCYEzKlO6
# DATA QqdSHv2xCi6ox0vz8/Nkdn98UldoNRhSRU7FWNqFByjAtnIeo9+zaGEBW8CzIEh/A6PGpXszxV+qp3QSKFc9OKpivFusfGdj8x1V
# DATA v7y8JJ+2u7u9UbfFL67Sm4vmJ65ztQodC3tYt/edrmgya3bJDBcLR8LB/n3KO4MjljT1tSN5zMg3q33L4TqxM2Wq/PROdy/Up3Tu
# DATA d+hNhHG9hJdv+Oui1h2g9B0X3hmvBteUD0j904dqLcb3OdSg7/IPNZRCkBq7z06oobISGMcvsGKFXQoEhumMNp9jyqlnpFX5Xrqr
# DATA u6YQPrYxdiCU3IZDTtzzGzi5fiYRyIJDTVAanKWgizrHE7z4JFpZXytb6/McEAUICfJJ9NeD5okOdv+Wk99wIAGGuhtwjpNPYTAi
# DATA vSBz1oxhDyyTasx3Q7RW+9E6mObiRyrGNNB//2hdnZ/YW91ZUXCWjhXEB8y40WjDF248NTKCpzdQKqbHnfyZJz+Nzv7RTVBj+Y5x
# DATA DATsVHUcUyNDkn1XBlIjuyiqMl8FtgrZqYTQ11i5dWftro2VMRu90zkvAgy+BhT2wuodjOBijOJisJFO7+CAdBKnhm8y6CcIdhZk
# DATA mr7ECz0VMsTjCriBQ6GleYTMgEdYVDy6HLOPNegFezI9NKYbh9ejbgekw3zY6/ezFmpXqHlI10h/eag1hS7KEpOeUfxaJvzq2Ktm
# DATA 1Gkftdlhutvj/p7GeW8ferYwv3z18mtXRIcOm4OWfjAej2dD1RXyhXR2oqEzF1hnXjDrPiK8bkQp1ktajSA08VFc2gnqdzF6rr69
# DATA HxsRShyEU0NOMvzZo15ndAQo64xYWKF4U3KtB2d6DWRISOh5rSpWuSpGUeUHBTW3MgiOzxu9bt0E2mvtsid6t4WAYpiKmzN3HooD
# DATA Ojw8iccWBh8BKE7/aBzsBr3eO8wEa3kaD8UOA8Ta+OadW5XNt1dv30Yl+GjQiSr7+SZGd9SqVfD77wBTDlO3UKU6ME8B2gTEnKCv
# DATA +zwq/NiCjJs6J/jA4aCNyLhXiAMdDBv9bNDutegs5CaYoE9TPCQ/wKXpi3ctwnuLFQExbFAA/QCwOeGtpUCzaguvp8Dyv+QmI8+O
# DATA wyOM76jHlxcWj3apNgmLJuZ4629gmPe3bsI66v0le6ijNgzEzAnNzbKA/YNGOwel+0lUuR+9+uqphT02jiot6+GtG2NvMZemreXi
# DATA /LhkRbPlBXNNJ4YPTu31dDFdrDQ7/XY3+0uKu641s/nl5uX5xaXsamuvtbd/pZllry1fXl7cay5dzRayy4KevL7bbF29ejV7bXdx
# DATA f/f11/cWlxZ3rzSvLO0uLoCpbNZzWzSxbI0xvkebEht/xLGDv+gXoVyAaYVgj+ipoOVH2ZHYM5U+RhTRu0wcyaEyIkGQDvULfjtd
# DATA 438wTsctLk4LXhivvfYavQLqBn/NFw6oeJtoONbKXgfBQSv5DP3pw2Xzp+0SA7XZIIGilJhSi8QhUZQHJEj88F9L4+6L+Y7nrvme
# DATA GLhi2LniLzEeVUYeuy8857PAp3XJUoBjlPcaYFivzpchjHRciIIreUNTcCDjODm/fsXsk8LICokN+FDxdwSDZfFfz4lXjIMYqfm2
# DATA iQrrOevvhGmBv0b+7iWupX568SJ9uy35GNx7hWEDtVDMQOAKnEDpze8l1QfOcJ/yrljvQ+cuxHJ4Kwzcx0Lw2IYZhJe76CeffpRm
# DATA ECgsDlOPeD8DI/YrfP3r8UDfqzKkiPmAV0opAHolg/ob0lcqe9weJoO09/D6fG2hVEr30CaelJwS4lUR/bKozOVpVGZhMcBYLNqM
# DATA Bd8QQHvgiEO+HScfqSQ4BoHU1Foxd2PHIe0xOeGSPrJWcFbobcGpoLe1xXRhIX2dr0aPi3jr3q3VG/ffgoEdjTrDNtjVAZVhHrgK
# DATA 3nnxVQgVh94K8lEjpaL8szpq9SexFWEu2DsjN6GrlFUDYc7QhRH7X1WvAPuszDNSgUmtVeG/+hn7ZFbpX9MaYTQukx+dGhVhliSn
# DATA GjdzkgqQPKVALZ0pIjKzLck/Ya2pQci1RX8ZTsyQ2gHVRWoJA6tOOvntHcMdBFMaGKc4kGjVKoRHcmaZyAxMqsdwa708D8u8dN3i
# DATA o5UmRkv2PMbyhM0hmAe5LYKRyHE58r4RwmtufdQ7qOajPqwOoo+HuuxTbrBHVWEeJPcV6gaTvYKv93qDTMHahz6HdbRL7YRZG1SG
# DATA whqG9tGOp+xytad4FxBKivG+5EtBct/uSOA1b2SIfFa8JMNODme16II3sGOKKBe+rS2kSwuCeGnSFdqfc5PY7hC25aSdRpAK5Fmt
# DATA 6RDBCqC/WqvKfndYCCnSZNL3knN33lqnH5FzVnh8fCwrDOErQB93AjERrpI1EIgW3AeBXVeMqOmiNilaatb4soR7/H1kFtJ9nZ5b
# DATA yEsu5G/LQB5q4CGd9EPwy63aTS+E2WICuYVoEpmHY0DEmklH3IpRmaIKmpg1wUwNZF3mjBGPT2guHp/43aWcRbVIGkvi3nE3axk9
# DATA RXcKuVilGZWB7Fhgcs33B53cT8syETT8XGKhmWjx1Gp5HcOO2eXBfkNj95j7SYfXqmALAFLuA6Ip7cOR+DOF/ywnpZITkRVMAC0P
# DATA 30QpLJTe3RqviSdaty0ZZO6SWKF10n5bBrESFVkjg5hTyjKTTTHw1ELDhWJvi1IbXAi3gOUMZ9+fZICdbI2xTLHSPFYqbN5GQYX2
# DATA Q7aYUH4DMzGXyoRgpogBFJ5Ex4nw56huASkmB9zDhFLIwVn8q/e2GlaWAPixsXprjf5CaHwT3B7+lpj1cQmdkjiM+9ROICDK3Vrb
# DATA WL25JX95CQDKIQR/eKgziYhfVuIPO2+NBD9BYbQhrjiQ4xpObhM7YVkuc5PWQn5aYGMNJ0U3nMm5JjuRVc33/3yZhGWG9+y5kpZJ
# DATA O/E5XCy9PPZSYJVRlEG0hmAk5Z44IAgWX5C0SOYydoEdJmYxmjlZDcBsQYCYm1uj7GS0GCtfQisjsndFnZobcDxXHJIu89ME47vb
# DATA 044nURWZJUfNoD5PclxUkloV66aKEti+FRAWzENu+mj/hly+/8gu39+gx+YHwQBTjPHCDQEcYKTiu6QX5xEij5trI1PVN/eHcG03
# DATA O53esevrxJ3tdVrAyh87q0s1lCwFRYLVlcwsFzA7ooba3MyT7a2N+JzCoC8A1s/x1Lk8+3+U852YJ8ZenGEWjYlDwRzYWPQIpWwY
# DATA e+KOFjdA1kq2kyM6DuC5CDGd/HOzNxrsmQ9uZeBxjefSeLrxXsz5VDG8hVP73cHmxElAv1E588RM57gADdUj+kMvAf82Zh/O3qDX
# DATA geRx8W6722KBF83fvTzleef+rN65u3Lz/uZWY+PePTyLaMtUAonorbaTo0xElcOQYjQV6ITa8hW7qhp+FNQfJlh6ZOwqQG8xAFmO
# DATA 04wDls8kHCx/QNX/KLoHAS6QsHx4OMjgvEvLdr/T7Ap+lOUDbvGoeRLtZgADl7XSaBWzoMssY1whlsQo2eZuu4MwBZx2iBKIoMsH
# DATA Sbfi7KMRAdhARPgZ9vjEtSFGwclwTGv0pyZzDKY9VhkBuDFELPIP7MQcr+icLYYOK4Gcu556/1yqksZqygogFxYGOcDe00+XdsyA
# DATA hkDWsxBmhmxqe3FH7h9kNAR7sbXaIMbl3sba6uaM9eV4TKUzCFW94EjHg6wjju0jTN2JxfUJSOW7xrBHB0ompjXTJcP95X7Yzhsz
# DATA fYtXm+UqrFL7cK9gbcHRTD7ATGQ5+hUtUhypHXVp5rxHqRsPRGW7WdnHxPdLixCCadcGUdBcl/V4Aa/h8Apsy4Xa8dfCP8X4S+1b
# DATA YxcRoffoQIi8Y87kT8krCMMiivEXbDX/XTq+d9gIAsz9DbFZxVqgVeFms7/SavFftwY9DANeH7QfCakffGV2rBvNuT91fj90vfXr
# DATA cg6ToDPmRSP5plp0itj0zX5JiGr9bICbD6YOnLzbj0XNK0Iy4GytTUytnTisLKB8e4RGJZkUd42NUgSLAL2hC4f7Bf/oywZ/GVdN
# DATA ICOjHDHTSVlRXVUfvS9YN61oHs9OCcwmcCqL26icuw1RPw1z6tyJHWpQ8uKCQSdFnz/RFdQULwfsW/iUaTDMAu1hDTWMIGGxIjEO
# DATA qMAhp5uhKg8W9JXdNbj+jd8GrKW4aym1CRKXUAJqN93N7J55HBSr3qvsNbCLjWrcetJmd+8wkEbKyzUfzZLx5sXHnOaL/A3RwG77
# DATA JrM1JzmnQFmaUXZ0kljTFDtJr7GRqeMFUAArs7VK3k4ulR4i3XP5EGbgOyGdmKRVcabOuE2mlqEy9jpNEgADkqaRHFvql81PDckh
# DATA aWnWuuSFU2GSWbMEEglArzAewmYZNgcHlCKO/jL1LkbRdEBIGHGVlOxVXLfZjKjUdV2V0QK3zhXuq14UcziGboNFblHUvSa5knpk
# DATA JWW1ZBEPaUTNK31cmqJFkHw13NOPhwnd5Db7qFbaDmlizhoR/HBV8AEjXmDbFETN/bCRqRTnxu3zzmexyxIxzQKIpEGh2bStGDoB
# DATA v6uFecPEPFt6M8qjSuXs08uAoPzKMXqoxDZ2plz6xHompchJeRWL6tsMTEUSmosLzockyaIzEs2AkdQktNWtOjGunz3hSOyTwG9W
# DATA G0LupcjBMNJpoQqkIEztS2b6AlRJUTO6TXkvzXkijtyjtQKsTG+z6nMS2LalYtAsQ0kWOI2YBRoZZ1nXTviMT5w38Ph68YG4tp7K
# DATA 5DHAGlMQybcIxOxOFF0JTPbxSsOsFMxLi/+j6XO6VtJY7vXItHslcVjKgDpMy0Z6mHH6QNhFqApU1wYa6vjv7Xithe5eE811mA2P
# DATA nsOfJTT79ckhaJvddDRpLSu2PExgfQXhXg8yQKHwvh0gcxMuPNhMkhbXTTpnL37w8ikoDd6n8gayXAhkL6fQbUXeGIAKJsMYacGF
# DATA bEIGWveyND+dElmpRVLXJGkyrQtTRHDeoj1U4xEbpB22wrZcuR1dsapIrp+uw6h6bEG3QV2CKRVnOwdIzVa2CftwqzlY6+734IYD
# DATA /5iUfxsgaw00VmVCDOWsgQlYjcoR5FAT8q+JudYbNkG5JjqC2Qm5hOhdQyPay1oauydDnLF5WDqoMgVHcRuzmB9Gb0QL84vLFy8u
# DATA 4r7AZsSjK9FF+TxEAmCMrOPinujEihCOnbVyVI/lzf0swjgOM5kJfZEW9hxSkkFHNNgZZIOAxAOPCycIB+TPpyzoMmzo6iMog65Y
# DATA lXQaPeiOOr3uwQ/TsKy8qPG83xzkWWHbnKEWC0WUEkHcLpSLWMjvqDxGHaderqP2wUDyZCRGoWl/b2hIUg1uCRx7suZRWR0FWJ0G
# DATA Lmd9UW2QpTIlmucXC/Pif9zHV1555QZMTETZL0j32ukdtPfELsPNQtJvdDxoI85Kuzvs4cbBqG2II38EnRbdyFJR2ZzFbaLgZV61
# DATA 8pDsIa2sR/NzKpebPIM9ccoT+Ku3+7O6HB65Cw3ej3GkbXFG6+4hRnwAnhZHfZnJJHfea6Jx0JdL9WjBhkxsUrpN0ghiFSnK4KTz
# DATA cpUQVMsb5kTDcfW/FlJqc1fIsaNhRqJqnKYxZuBrehnH9A6638WD2vVPNaIIApYLNEzdiINQp9yLdk5CsmRM1GOCborUhIlHvLlL
# DATA E3qlNnE3RHCgHr83XD/lySRIYPPRG8Yujiq0Z4p6YJA5j6qpgxRhdJ3dDUvqk7ctpFmD+UwukvI0NI2m4OZob4OC0kSSTJnbBQUQ
# DATA W60VlMbsKePFC2JRG1M4CSP5flcx8ZpTk8nFbUrEvQzgAZmTYCf1nZ8HmATgUXMGQgik+J2q1SM6Ic6kMaii5UupuT+lH3DdHo6G
# DATA 7Q7Anj9sjPLmQSZXM90H+9GPrR16KbqyXHT9GhA14nTs77f3IOEP5K16iERWsFlHhH3rHGiT7gflT3kr83WA55V65Y+GvmH48HNs
# DATA SJlNVnx5JM6/RsSU//tRtPp4rzPKsTAk/4QD1B9kj2Cmo9aIvA7k2c8J4wQ4UXmBkJvRXCChKHS5bK0s3gXx490YiTuhetUmbkaV
# DATA X3l+3jgTKs3zwsICmVLme1fmA2jmZLgj1r5o6+mEq6p0+LztdiCxl2EtagoZsQ0WGv6sHF25fHnpSkH+TKY3WEtxWszClTwWMzYc
# DATA jLqwGq2CvKA0oyksTZZgQ+FyeloqdTQyFZTl+vbF/jhMAq/zdD8/6e4lspyYxG5PIv8ppBhxgyk3hf5JiOsx9Mdy21i0V/xN7qQG
# DATA fGM/NvTOKj87HxQQn1IMfGG30yBg8jruR6gcTOcA+ls3366tr+LzbDBwnzP30z7CgHEwSTfBrIQYyYNkAeK6ZPGH7U7HKJ4qBEXl
# DATA 4kbPUTLkSUZQIFFEGQgt3CcPDXoCP2ljGpctPYmB5LSK/8DRF7sMtuBo4KqjuEv8MoRGjUM1tomDp4zJZo3XrXbzoNsTR30vJ3RC
# DATA WVg0RYdr4crS1eVS2sowLW08Gu5XrkL4A3QlF+xjJqRASxXmVOK2qPyOZTlI1Z4Yidl1xAbRSgjauNkbdYiz2m9DKuZD4vsj5PHM
# DATA MWh9o/PGSjWC02jkOtV8GzU5I+ZVfLPZRaFDXDqdEzxYxt1zTTk7GEdEEHUMdW1JpCrsiy8tqY0OWqdOJqjNOj3gkyJdH8F32Bgl
# DATA 696g0Y65WXFz74GuzdwbBsR3vwe7Jny3Fews85W3hkRq8m6znx/2zEOBWlLR/1G3bqOmE6g+FaoX0CgTfWnoqDKCCe5/FK1EDOIg
# DATA t8VR86GQF+nCBPQIzLtLrBsmn25ntIt+PhLskqhrL2v3wX2G69vrHWaoLJRjS6MNMXeI/PIwy/rEKgdWvtM8Ef8VZLg3wnwKNBJC
# DATA zUQFMyDHm8RVI2rKgUrd3c5Omfw7mQmbFWReHi7dKQvgU3WGiYWC8GS/IkP9ttZiTEq3Z5HpDsq6cphq0yS3Mep2kQfyjGf/qnCN
# DATA FcQxJnAuVD9/Z9kJGVDFUMdizgjWvX5cBFNCg9DKzx3XKMo6WKMwKkN3lK0QfoLcwvlTSeDDh8xGa7euC6Yul7X3L+dEAtU7tm8D
# DATA WOwrDDSWSDtBK6szx08mKfhjPRMBmUBJAYYzmpk3qeik2nyGmGL4YFvqIsUuxymnh7Za3GbJJ3oracUvTD4rZAvcaqi+naA3QeGs
# DATA /hFB3j+dYfq0HsebRMPJF6apxSknDaJpnTOPR7OV1FBDYdqGHzGcc5xrkbnb6gsxHSUqEChG7fwQ6WDU3M2B2nWygybmbQVPe7sy
# DATA vZ3xQiPWqgoYCnCZij9RSmOWJU+juxnk882P0ZcHqaUQ9sHFw5W3Jtz6yi6PAyVOwzCqhV4XerH+s5+4wjLKPw8urmHT4XTxgNr3
# DATA LdrLGLMSM28iruwHU+Cuwxo8eYpQGQW+VFIfeZH30OCg09tN4otxydmxoMsDDgvAwDuwZoknzEpscYtkwbwl8o1y+7BhyEuTJnJi
# DATA 0gCE1P1j9OLv0Tvia3CGeOrP6/PQoZmgUlRaDRi0WGtK/muMkFVwJKEWaRhRfWuaAgxFb+GAfz/BzEc74umLT178SpoJQ44vuMdw
# DATA U6CztE2QnQnAATmyuLdYchYmSufgWaR8CkI0dgL1RtOtRabR4D/Nn6lURs7ScFQeZBLFcZCpuGDOyJPijWLZB2XoIfAqwW+sM0M8
# DATA HchScHAYQtmAEQblSrs3yqFfxmNByUCtcuKdKGQNgWNIdM2mTwK9D+uI6d2MrndUuMFpbOgXd1k8IsOkrbRrH2T50ClLSD+B0gXJ
# DATA QiRrcWV5jAIFVDn5oDs3IWJqS7qH2HiEgkfZNwV5/Ya8RsHy/RkTVgWY+RvAwPO2OzgJGpOB0VQYdIvwWFXxrvp40ETkn8DjiswW
# DATA MyaZUK4azQ+lKcWNuzvqtjoAyjaza6TZqwvTt34VVCI0pYUz+o/OtDyTk/IdJR8gdva5TDf7lLItGbcUuHCgLwFMqM3nnT1BHHKo
# DATA 5pf4TC6DAUIIqH9Y0VNwStMZpRn7/Kmd/cDqYHiDyRPKW8mgw+LUwF8N2qJOOWKPJ07VP8+UZ8qam9+qlA1i0IjhLl4w/eXLyNyE
# DATA Kg1TL0cGm9BlzYR/IFaiPk7waciRtCG7paGYBlflqN87Brmvl+cQoASs1V5zQGaJbnZsVEZCguF0Ga2PdjuCBUOW5/iwJ1qQ4qY0
# DATA HTa7JxHrXiDqIDU0OlRLm3BXDdhnYH0BTR03rslYIFevmQnvXjFcIMzPOErHaBCTcdXZvRqjs2qo2cQ/2XcedBeQ6yUjk0HNtUBg
# DATA TC1qucT0o24Q2ivDr3uNjVv37t7+SfQ+/ZKcu3pw996b927fvveevSWHIeKr1Ka6SSd9qatEMb4knZb5Jek7UOfbEJK+kJ4TvnQY
# DATA lrvmSZJ/UngQG8z7nd7JEUUEYp0cyjdBlj1qDh6i4B9vyIqj//3B75ARkdmttU8/nDXJrokD9qDLyCqMfSLjQ7XEZ+QeLHaaVTkI
# DATA bZOyyrJrpjiUTZEjjL0aFP9HUqNxR7ro7vBaOpchJwQPXKJFu9X3v6N7GCeX0IsLIa7ytNkiUBA6IPoQGaZpyjmr162KhXT6gsR6
# DATA x0gyoRxAfquhLxk6FbK+oF8VLr7YWWf/hK5nsNqEN/8RuaD5oaBQ+H+KHQDgsb+U0o1xu8jvzPbdFFAIcMAphNiLrgYA7NtxhF97
# DATA BMnshgSA2NkJ1SquAztHsbitvkP/vI+NgMPJjREZUxNa2rFyvqnnRjgzzuclsIVEZugXyDPIuZM66ltUW/GAK+ocPbvmgHTjRQTr
# DATA JaXEcJb5lK0oRuswA/ghnmD2SwSka+NmSyOJDI63pCj1Daam+4AUPhLC7onfLkDdPRMEPI8qnaaHlMKu7n8UBT8DLkE0zp/gWMqR
# DATA 9pfEPAfQOcx2AMGhiHfHIURPcTt9SwnDZarw56nfYEx7UYMwq29ApnrOlVJiqid6R5O/IpwJCSpW8sfyf2NuiW8RvfkTJ/4AvWBF
# DATA lX6FhKbk1wadfEbb0o1lEJvTr2eQHQhxB+SH8KDptEIV6Gu71woeOvEwIvWxjDiP+hhjhbZGpvVwtEZiRSsaGSR88HcCsVwajqwc
# DATA wO9TsG2VfjPPj3uDVjp8jGhuBn5QWUL9lAmdp8yzWGZhDv4AkB077ssmbuTz44uI6nQorBwrVNsjkliPEfRATBfzG2y0L9kR1UDR
# DATA ZcMkvhYqUpxUbBlo4trdgzqb0EqWGyoSZle3QvlEUM8gpAMzFTIc8DfXbq9uwgx7zK4ernG5BKwjaHRHM7U9ZDLW8mzY14pqFNZJ
# DATA sAPo3ZPgpKO/7AMpiLe7rezxlDvnxSdloDq/iLRLuiJbiL4fIuRxvGNmMeQ9jNuTEAsk4qJlERJiRku74+oDB+7UuhbI2eIoEzAa
# DATA FL42RBhpLdQv1OI7lkNsJqM4HFRc0CeOyIRTBQTd6gmtoq7CYuuKoG/EWRfz/AQxRp9YvJveFMjMFNRbshe5MJkjXqfyLseaiRmz
# DATA UjvoNoxMVfI+pwD8HZcPm967Yp7In1CYjn+xdxFcaTPPBCP5OWq4A/TsdgZnksM7BV5HSEEOsmk9/j1dz7jn/yGANltjRuYgm2lP
# DATA TN4XBqytMzFeA7NuDneDeE0E9go15nB8+qTzCdbsmnd3Vj1AJnE1pyzUykTf27WlRftmmXqG/ZgsWv/gceYFph0x6kqAhFY8rVJj
# DATA A3jjOMdyz7Lfw8tKOz1U50xHXY+68JAbQzQQXqvIu5o83B9Jg+XeFR9ztpYPUDuFQ4vwo2cyKdjZc59nlK382K/xjSoZtRjYtHKx
# DATA ymw07FMM8LF5y2AisrPnZdBGKd0dffX87AvS7JPU9CyolfM7C4wQz8e/zcCPEigv734pxE9iPCnjLiJ6qGl/Qo3AVH7GJb9WcahW
# DATA kg+fzf29IXA8Ywnmqejb55g8BwZOOVNYhEBJRM8SC4TShi/YfqndDGrvBJsgwQde/CLVebmRDoDaUPEpRnI+5mEkrQhzL7gxNfdC
# DATA qhwEBOVTiw7bA3QWPcC/0xVOYb+Ob5QmSJzYeqMhePBGo2R8CSJ6Q2a9T+JePxvIMKO9wx7oReoM0ghAbcgLg7Kwx4j4w0Gzm0NW
# DATA V8QJBB6nwuw2fmP+TSiCkHwdAglkhuXmANlqdBmpcMB6xYSYIgRmRFCCvw8Ig5mIW4y5RvLDCh0lTtXc3j8xHlgkC7ACvYeMAO89
# DATA 585T10b9A5niE2BJ28OKkR8asrOAVt14JBGkK0YeWjBWGV4T2CCrTp3H0hXL9LEYsCuPqommGxqqcAfMySp4zZ0Pv5TjoLfWZAwB
# DATA plCtpQbF0esuU6ySilE6QwR3WaUi43WvFRWQAZWFBaQL0sRmtMxobmeHFy9uQ19EE1tROG3FnT1CEMbC97Twxe95Y1GKoIl9AQT8
# DATA fEJNA3ZwgiDIwUFeB6X6xLGJnTapYxSeqlejsKRxpitWtHZBeX1u2FpWj6f0FHeh+KyC+CviwyZa1eoxbuoGpeOd2CRi0fb+9DoA
# DATA VbJyRKgyetsVZV/cMYaYO6nQprbC6T9UBQD1XrwI+B0DcnqfYu7JGZuVkJkvO0NwmVQk6udLVEI0294chaN2B4pJnyaTp8ClMeM2
# DATA tD6lcz9bL23e2uvywvxUIoTXq95vMi9qLLN+WzuN3k5fqXPNNOTVKX4LpjUteLLPPpfFf6C0kQIefqWKI9HAj3TVFLhf4EeEGepE
# DATA NSu8ESeZtfGZDFJm+xg+BABDiNrDHNUlRzllfKbMaS6EMTa1Bl0G4Fg/x7mEbHIDr0MZpxkZhYmjxo4JdsvwLCk5iYAxazAnGrdY
# DATA aZKikhihbVDfjf5gBhanORzCiEaTvdSOPwPvMQk3HF5Eg53Uiwhu2g2FCJwn7mJOrpKZjpo9D9Lc6dZVjrw1n6HHBtNT87eWV6Ob
# DATA ECAMd+N2zV1vw6gGCedBWQfIErNhgiHymIa/EqRg5fZtGyvMMmjKZGooGhMSiPm6r6HP0B3fxWBWxwWmjPqr08Ny/4NpUSx0AasT
# DATA CtxajyKYo4ASwbUADAwzwcHoJo2yRWhujNAw22yCq0UowdyM1MBeRGvu+EyeiB2BMSBcik5XtxdP3pymBKSnlx404GVGkRmpxsyY
# DATA WJ8rppxrszOcRxEQGPOJDcH30Pf8oMTE1unijFNrFJF+qNCBycMMiV7GnRIIDzkn0ZgoxBmKAC5mxpTIYvawz7OIttRq5NjMRWPD
# DATA Br9o8JWchy5Bn2riD/5E347TMwnpmuRyK3LBD2ivJ6VZBhXSEhh7tBBcfOIQ9T4838XjKAPMswIvGvzCupEnLGrRHE/uhKt/MK1L
# DATA xFFb3TgPHQgoClwaI31Qig6wSRKI7UJcEa5utp2HT7g55VvLOI2kPy87ditNZ/RnOvrH/pS3op+FTncE5epSgICxBNwIbSAT2toi
# DATA GZ77/KShlaNpI3Acgskput3tj4YWjg56INW08RXEUHLGrVl+j/gyzFNShJwmrhOoL8aEGEm9irbZJIWVla0dS820g2Y6shOb49M7
# DATA 23Z1RY5px7RQveafW+qAlV0EixrdwMUoG0eQ+zXFvg9YhlMmytalGmuBzxv0/FwkRamOa5N2jyyVTOMWjHw+QTIqkxvA5p4yVk9f
# DATA O7mHXLrBpSf11Kch+IO/nNItrV93ubAyZHxAXCZZJLQ1zzuDnFXO7bO6rvGnvKzlzvfy6kykDUEpOSC9XwunuwEBSAz8WtgRD3h/
# DATA ZU00mjWxtXdmE5YLr0Vl5Zi4RejkimLJpJOp+F7K2EQ/CGben1tQRE3ZL77iquZKGcq25GdRCjdpdbF0ng5Iy8qMfZCpeL/vbkxd
# DATA K6utqUumiOcMOoOpTSPTD00Wu1xTPKhKkqL4FSOh0sQ+cPouvQbTGLb2ESYgzk80MoH4OyVvsi7ID8m8kUuigfS10TDOGMcWl7w6
# DATA VdIlG520StnwJrg6GOE9s4A0Q1j2V+jSidmM/ag91ZGUHSHwR9Ivy4SL1mZTn+muUpCsjTF0zXivguEuXw4oImWCQ/iZ+BTATq+l
# DATA qG8op5W2I+icAdMkMv2Ryn1VdxqQz8uRlaDLKGY9L3l6oGnJvYTYixlpsNxxtgt28KTv3hxiOi0HTfPyKNr0ZF/270t50eD7ZCYG
# DATA QqUdNC/HiQSbcuQZU2AVLCJqgWzYgRdmM3i7qGQDZYKcVY12e+a7wN4J7jPzoZm1rRzIlVa8X/yFn75pvoe73K5iFcDx1iFsnBIG
# DATA TqlmBn7l2stxC9LHwRItvFRMHps2MwMn1a3KZlnBnDaxp/A/+732c0fnVk73Ds6szyfnzvCA4BUlnSbTxTWPLnCO2xCZDdOQ0AfB
# DATA bLjyK9iyNczVk+h70i9FR1tl+GyAx3ViviqFdNu1qN0XMwx2k7TdV/y/0oXBVmuLLW+gTRRNEiLYzrkBQ55BQFa9UwBQjR+WMVWP
# DATA n5+nKHTIZcPE+XhEdoFHoI+gcKJJ6ONUgxF2VCz0oqfOOax1Th5OaTWsOaqxmIyrNYM2j/0lY38HE1EpmOWRy614soZRyXS5YW5O
# DATA tNvArdRo4PAbDdikjQZPgBXvR35ccwbMlg/kBHhbiMNUm8SeyTP+Ly9+JQ7vZxQzU+AUODWCBJsT9AUziAPjRyAVBkwWgk5tnuTD
# DATA 7Gj1cXuYLFiDSN6FXYG9L0fvZCf8F8DL85/3NvkPRPj5q817d28hhBc+LZmxrGuoxMJ0Xe3uXmfUkgiKmIMrr0VdROzA8UeD7GcE
# DATA WEQxfBjOO+p0Imgg/YGnL43O/lVH+r74lOB+GH5FBRyVbQSgTyhS2qDLFHtkJ6p78Qkg1Z1rNf7Lf/7vP+r/BKXY7cDtL0hB2j/5
# DATA QdoAwJAry8v4r/if++/8laUl9Tc+X1iYX1j+L9H8n2MCRhBbJJr/P3T9X3nlFSAGgsKTL4GMesYoY5m0kFSsbcBTHWSdrJkDAhwF
# DATA 1y+ki+nri+nc3NYhhC+YBTH/aDQ8FHcdIm1ybBziI7cPIFfLYdbpYwjeIZBAwHAVb3ujg8M5LKTEwmjr5nqFAKb3syYAuKEdH+AB
# DATA dB9BRw5PD5uPMtG7DIJqwGzeSkXfsgEiD7QEW7AL7ACAEHZ7yhdiz7zoEM36cbY3IlAUABUErpgAXucAZHzaterRwHhr2ngOxcVq
# DATA djr+M1FNKzRx72f5v8P5f+3K5QX3/C/OL/3n+f9z/C8e5RkLCfG1uTlxEPJhdBqtD9r5UfNmp43KCPoVjTGWC491Ev9lHx9W97BM
# DATA XLrG3/7seGgWA5bqONslg1JJtbB58946Zo27hxlKEeT6b7NkmzK+5XhyajJVgusKn9cAD1Mw2ByPIhPFeeFA/D6vsZt+cQEQV0Q1
# DATA O9DD/VGXUIsG2SiH2zEZ9I5LnN9O5lPvHUd/8RfwT8rp/yyYCLMhDPiJRWmttYPPssd9MUErQ/y0C3zh++9H1os3MMXxLRA7SiXv
# DATA +3xPCDZ5KujqAeAuiEpoTuWT99+35IqZvrkULchRcVHmcnM7aK9GyYWsTnFNwP+eJPh1VH8jWBX+LomZHs/NNQFYJFIzLkTdR22Q
# DATA pxLaXWXM0iNz3Mo1AB3thepPt+crrzcr+zunV8cV9ffyuLKsfiyJF1dfb+7uWE/k3wuL41er6TDLhwm0AvMPqWyMiYMUMr19mWH3
# DATA Aik4IadNDIXpsZy7H0dLiyWAVhY7A9aNcW/Xuqh8kPcUXTDiu5Y4NO0mpNu7JoFGxb7h5O0Td5JZXrrSgmQIHosRTVva7Le34MTl
# DATA KcAB3u+2fz4Ssmt0DPdgTRxvHO84GnPj1Wq0keUj0TZmkIyaeGFXUK6UcIRl6RkEzeEePZEp7CApBwynBzCug+xRb4/v0f1o0D44
# DATA HOapWjbVYbHNLqjzJZ+W5Arj5LtTyV6IEdKSaO+w2T3IWtekbRq5AZUMy8KaoDAFGiplX+qI5YTa63oGxYIWTCHCzMP0AS2qGT2k
# DATA vQlrVo7kqa3pQwv/Sbu94wQCphbmo4vR0pXL4r9XryzjPQeOvXg0atF2mqZ0gDhW0VqbLWChep1WdDBoiuGQjLnXG4iR93uQVAYS
# DATA PAMA5UiwTWIdEHJdAVWmYm2BpZC19SgzdRN2T3NP4VUiKLe1yMCDtXGfDmmpcYzMBoUWVP49E/Ew5pFWomD2peKF9u4pzPm4jCtx
# DATA yrNnTN54bC0zE2txJaXAcSanvGTizhvAstWQ8ALcUwfiNVfW14zQvXZTLOYdMDLtd3q9ARJQ2gqtFcyDBeDpmH18ARdTfSi6U0Dh
# DATA r0enAPbZBBV/DdDxs3EkNpQo6LUkP/YbGpeicdnw5gUiVBZnutk56IkDe3gkRvL2JrjR4B6aQGTf7A3WiCwFyS2gJXdbqDg1Ka/3
# DATA UB6ovU6zfZRfM3HfRbfoKcAni1UgVw1dhW7qVHUfjgMPYEcMQByFPcDeE1VVL0YrUau9v0+w0mh0QPhgQXIeih2vySpkwcoFGYOz
# DATA KLdwGl2sRmPL0Md9E1uX/kJ/ArrLYS/AC74C+D3Szbp5Dxg3IJ6v7/NWMhq1zoum/xNPjkn6JeWHumrmaNSJMefFYnxKKoeZdzkb
# DATA 9ag7Wtc29k/ilPsddyt1ANnHlHLXYqq61kgsjSDSEge9OTh4RIm/65A2Qc4PzQvVDhiU4twINuTU3pSBmewRZwlJDEaQdyMhnvd6
# DATA SlW9S2re6ymxu9fTvN8BuS6NAfo7un4dMqm9UY9egzPu6bcFF9sfQvJs2I+J4o0RtKzZ71fRfkBDzKuSseaPKv2DuJRSb9YPSslp
# DATA 0JgqBtEl1MZN3Jg1NU/iIkxvrWyt3FjZXG3c37hdFhL+41q0WJ5SzxYhod9pdwRvXBOkpzEP+NXtVidzXi3RK6++MVClfO8wO2rS
# DATA yEXrSVG3SmmeAcTyenPQFFuKcCLwW7G0YnpjDFDeA5pmtwQUFDKrid0uuIEAfgs2bcozCa+1uVUljbHR8FwO5Bb7WQmGpw1kpv23
# DATA xOgAiwSsCJG3yBxX7B+IUsLPJhFic56078Xm/RubNzfW1rfW7t1tbN17Z/Vu4/79tVt28ZX1dfbPKHuZJiZUt7F6X3QZK9Xa3BQ4
# DATA ioQ4LnGOnBQZZHigtxwTbnyKUyoPIB4zQV3TjKayCEv67At4hMCU4DqhwD1+acD5oHXwK0yRreEyPOiPsAr8t2e/QwNjGPTSBWpK
# DATA MXxMzt3j9vAmOjpEC+JaMkbKAIg8VibEr6LfIB6nhKQdOuFwtfcot9up3gLl0G4oSzl5fG3uz6D/aejT/72qgifrfxYuX1l29b9L
# DATA i6/9p/7nz6X/XUc+Sq+9dG7G9DqgZhXnFiUKT31iSVlZS0hgmIORTVpAKa8sy1+gCJJ/9/I5BMAHF65Oe1fawMAlQhYZZPIvsGWq
# DATA v1UeFPlkmB31Qb6jCkcDcSXtUvSmrBX8WuCynlNVUzAGo1eQJx06MaOjOWlw91uzoKpKEFX9++6N2/duvlPSaSUBPLVFOSVbAGnA
# DATA ucQosaRhRCUYeoRaBRB6eu9kqDKgFqFQutlY29xYfSsxgcwtZHOZvhXyEoUS9WjLaBKv3X135fbaLb5VAP7DhvZyEH4J0U02BGwx
# DATA ZxI4ncepEhd4Jp4mpXEQan3+tddK03qke9K4A7fVjdXG+sbauytbq1Y+ALyaeEJ1HqbLbh4m5Sc5Z/nv08rjf600YPiEt0iwsJVf
# DATA x/B/wLfod4FL0VEf+AsxZRFkIhHarqnnFcqdltuYnIcIuVjK/sphp7C7uqTsMUVHcpILHoH8DYNYnF++ihHIDx5gTimzLMSC9gat
# DATA ZK8E+rAleMQ/BZe+sPgaBUGaX5VmmQ4KUkZuCkuzm4uZcQzjFLkjIBFgeLTv5SEnkyCpXFwslChdWDszBRDPZnJ68SJ7WsjgWQxk
# DATA 8QOkx97J1dXJhPTnzwEUni1BeVZuy7m6u/LuytrtlRvWMZZx2hT7a7Z6l95sZkNQ4ORm+3ed4G63NpUdAcmDiYKpmoOhwzMmEUl8
# DATA 2MtRIb87aLcQkSDugstoyUp9gG2QQtTtrXhKvseQswNONWQfd2da9i+UOijeXqn8TbPytwDlr/9spJUdQb/ERh3HpNg716RzAH3B
# DATA 5OvtGcXgd1irIty9At5USKe8RdFjTP4wvfPUZPACAb+/fm8DvbEJS0K5YZtuUkb76k9IHYP9MM8xxfli2Dv3Ub7CusR9KqqQt6om
# DATA DfIYijcpSm7meovKEB0Jo+wVmYGisBVwDsQz+C11c/K3BEiVv38+yigdFPzYHzQPkPlQhcWVq1pFYHBqDV/C5S9ow/zLkBx7YBfq
# DATA ciwqoJx326S6397aWt/kmjdW/9v9tY3VW7F16yid7UBv67KsWlD69Y17N1aBjAk2i/QWMm+2ECZWRsPD3oBl0loU3xACtSAziIjn
# DATA in/vrby72lhZX6ObRogX6PceLKVmglFY3wMUVrWDSTHFvdiO/7oipJfj5qCVteAv9FmLxXlK58X/W4ivhUuuD3qCWu9EalZBWnK0
# DATA lrDVkUGD9mjszV1cUZTQV+Dvm4TY1oGg+bJKd5mTBhWQF0hAw+9S/C+UuwpaVSGRS9UQq9ZQuZ5nSr+2nwHhmDJHjJotyCcPFDD8
# DATA 2d88RtFXbErQRTc7NeoG/SAtHBq2ZMNp76G0J/H+oVCf5h50gPQKoHYFJq8+D0gro+7DvL69Ay+ADFO3ExoOvkWLjKx+t9c6EZMJ
# DATA n1+q42s2ZV1r7yfw9I3li5jWB/5TOrUm7VqgX7Ji0bMx9SXtQx7WGyNQ2KbAnyf4XAjDYzXN6BtXR5c4SvbNxcXbPcEHU0WldNgj
# DATA vRZyc4KZ09NFjqrvvy81tfj7Qr0e99CyjJY6KpSqJXVKqxfGZ8GpN4Y4p86sXYV4MZYJEaLTvY44g3Lz4X6EsY/nEtzcSan+htrM
# DATA 0thdp2VDyl5t9ttVMoZXlTG8dE0MPOH+y6fSDxVGwKrpUmAACvLmmmyWDeB+q0WmcuNbUX1eXxkMmidpO8d/GVghL12XhnX+N+V/
# DATA xbei8xfsj6CeUqi7ZpPiMyi3Pb9znTTiM/e4Gl/CiNPs/sbaTRlhIStj7bogOKWkpFRWYl1cfZWhSyKHTAOlRkG0PwFERqWdglLf
# DATA kt8lYe5/Tk+Dmim8HMqRKIMoj5BmhpJbkS5MN4Bg9CbsLebQcnRfYspctVV94RpQGfRfQpFBFNjNEg7v0HIACzB86Qi6QhHlZelg
# DATA xSxRsQTlCxnchilh4KNJl+X6ylurjbU78F+fn0LRWor+6VYGgn1zcHJLxsskhJUCOXdlekjcETjkCong+72OINBWmggZiUavShzh
# DATA LlViEDynO8yMGalAEcU/DtwHdZN9Ih1p4P7FUpYaNcSyJ7wSVjatl2HcvSwvaAsLVF4si5D473LZ/KfB+lNBrlsnRA1lkMLNpdO6
# DATA 7iBSWLaHWbEhcLHCaProE959VFI7cxuq3JH4iVAc/ouskgN344UNEEJHL0cVgjUSIdCIhR0kaiBaWinN1nmG7K9UCI20UukL6QNF
# DATA nYzRSk1UQepFcaRc0Rzgc7GguMFiPQl85IJzIR3jld+76SFvpBreVH+6nvBFRxZ2/crNm6ubm403xYkF9pZSXaKcTmQH9IQagAcT
# DATA zhQRH25RkKwNumvF94IeZy3QsT8CiV7OCWkfr0X5YXNA3h8RZd0RFOjESCUM1M/wuqe8YyBBzOmEo2FkLE7kZyNhsWe/YL5Dhz+u
# DATA GSOLA+deFMABj+dkAh2oS3cKSA4mT8sTGf5F3TAhqfFbHjehcUkYj2BFveEh5BgoqMdOI8ayfDnCj3SmInNiUqgJUjxIIf+Cyk0r
# DATA 58rCFsFeMM4fIbGcxrhUYjJOx2N5g9CAak4u2O3YRNkBgeH04kVJiiW8gikrc/pPmR9JfQqahosXafnGAWHZmDoN0mdWTMgjpzE6
# DATA TImuyw0dw9jFb/hnXI68bVPmPaOvSlduFM/MXvP7BuXhm34ExX0p9RB3IFL7/t3N++ugHlCypq8JguRTJuaZwvMrW2B+GNwXUvaU
# DATA Nbq5/NTcFn50GGWYgquBuGcaKWh1UFMojz9iAOsLHGByLS0PdMjUM6lLyWhRvtyGmDXZsr6s6LnVgQt1h/7MON0379198/baza3A
# DATA NJuzi2F5p+JuG4KioyP2CqUep+Zr8htj3pvDYROoF6Br+DsDoeNjmcPRTvpszIOshKfAHpl86fdzPCnqzugYONAmUDMKeuLbPNm+
# DATA qNuESS6VvNOshoCxbVzachhB5B6iDztW6jgk+Am+KUsfQA5zrM3Z1EttTsoCxjvToC1iLSArKNqr0t0ry2w5wO+2Y4p0gPxwjkWB
# DATA kiKQ9yEqzfgDogk7Bbwi9QnaLMsP8GzveNVxGto/m/8/h7B+72FAk+2/i4vLry079t/F5f/0//+z2X83T7p7QvbugrEQglPI08b2
# DATA PO4N2gdtzBDcNFP1kAuezieA/BUyfJgg6fHQsO7yE071Ko2x+3vdYUf+AHRI8YX8qUKbv1cbMgj8L2Mtfmf1J6Cg3Lx/o7F+/4Yg
# DATA 9I1b9+6srN2N51Y2N9feuntn9e4WRj4gIwL5dgbxT5PrNXL32I4eDHcula57n+OLi/X04qsx0LH0Dlj09jrNPI9u4XGkq0bfOirT
# DATA gpgXIojd3uAInJGYYhXa+vjyNcVwIo1s5aOvozeiywuL5FfJTlmQ9/hB/uDBf73+oweP5+crDx4v7D94/Nr+TswkzLPimV2PaaAN
# DATA Vq3z9eiYEZhGG/YIeuIbI4wg70Kl/Iy2BMaAIXMBIpVEy8tLQfPE+QcIX9IIVSUp6aGSuN3qNmN1n5TSDuS/ZdO0JZ1b0f38ZwLV
# DATA WSHOenMYsDqwP/xre9beg0oA9gS2BVbfy2jNjdNYThiOTzyCf8XAWpSeDVwiIdUippjWf6HBz0mvBirqTidxEmyLEzP/WHrDXnof
# DATA /hLnJgYEq8GwxKLEQPXAcMT0akcQEr+Fbbb7iZb4T7T6XVkYyzel6zO19xK7npOkSlvVdq2ysCO3MWXMkxP5/7X3rs1tXVeacH/m
# DATA rziW4zmABIAXXezAQTsUCcvsSCSHpOK4QTQKJEASMQggOIAkRuZU7ExPpyuppKbr/fDWVHV39czUfFYcO3bs2PkL1D+avS77vs/B
# DATA AUW70xmxOxZwsM++rr322uvyLLRcIfXL3+S69KWrCizLrSValkosL1fwna6AOvmaNf5FHvhq+W/FYCut/1Ju3hCPFt1nxes07ZAX
# DATA b/6RsgCHVEJGEcPhRrrUjChoxJLbzDyy2LjJzQJ5YvluqeFTgBHAkzx9Frej1bfhyr73ThzYflfhBsR7FFBkNoeTtwHGxtmq4F3D
# DATA M1ENObAqJwc1lm/Uv6gwv4PR0sqt6Dr9Y/w6AOQsWI1lPzO0LjW/79DKSvBilm99MYVle9J2fYaMIdyIlovmZoPiRXuYl6MtXk+o
# DATA T2yG7zsSEWyOPugPyTPF3g7SV6WiAp6Bsb4fz/BWe3dHEuXaTn11bxbFluSdI42+2jdS6CvglpZKbIqUXmwVPTU2ypIQQ3P4PrdZ
# DATA 4mcwtlb9R2K4xvfNu55K9C682xscb2w5WzSlfw+311f36q27D3ffszSd8pWzXrffYb7Hq22urfRKQtwRcElKCkiMmY5JijQJmEZn
# DATA ksPEQoQLT7oSRMzXhVKS7KVP++bWXuvB6ubqPaU6UvrCjCzqJrtWz32erX+yGLduwSoTRuKbh2JA/sIk7CEUT1oNBLkyytj4Xwsm
# DATA ezQVTFAxAx5JqWM5+l4NWQf+WIRvy3fSxBOnLhbQ4fAOCC50QKOj0nJpeeUN5ahke15hs6EGjcZ4vGld55+x829ckl5IB1+Lnupl
# DATA lQkUqyQI+D8YYgGiGJ4vaNQ8rOtcqXeoi5TqEjtrir/INs3qqYx7CChxJIOxKJxEY6PioeCZVExLysNBL4QilD2Ha1sPtrd2HbVt
# DATA gLP4tzvW41LkjFTPF4Pqvjmb1+IQLGcDJgv0dXiM2VOkf6TvC64pQRFnMPFG0PKCI0ISd22WeOJQuZBB0ckbyjbelqRJKwmH/IFs
# DATA pY1mqCnLa5brCQKduS011Be7XpgUQgFB9zsuE64rQM8FfLdBOOpNR92Lv0l1N14j8Ilv5aE1lU005Y6QDyxBCMuCJHRz5XL8QApA
# DATA GteSuSdPJlORtBSKPuBtnzabUmvgzu0lDnqaKywj18T5R920VtJgYCQad9FzxlHqFq0DjCtJb0Xi5HHBhrjPgVcJ3xJrgpstFxvL
# DATA Tcv5XALhNapw+QNPxWui3LX4mkFHP5kOUTSggktm4p2OfIwDKWDJkhRZSbve66tXobwQaKuqC+wqDdGKS6xeiU22Ar99L8JrZQFr
# DATA ktdI+GJmYo9fjYu5GYt9OTRnjrq5XBXtNgMKC1kMlFE4qeIcRF3aq1L5hBGN+FttuYiTb8y16aTFZCVzqRRmkaH2dMEeaHKkPeMf
# DATA XU17fX0alYbQEtNwqklCZUjW/qzSo8rbwX7/6MIikw5brfNRpuurkD3SAzjOZth0p4Rk9oZTfcgAm8HPDb8S2zTrt3QUgfYVFdDQ
# DATA ZjXoJiHngco0xBtN7alk5jiyznf5lqtEXZjzWGdSlI2RNhH1Giw5H3dRH8g67gontyguhOmCc3db5GG0RtVJcASVQkMqGAFx4iAG
# DATA XS2mT3PaRPKoUBXEDyRHlZiUxBcO4tNekqC/j7WZnsY4WCHC8aDFRYVCF8Uj7tlJ94lsQGaBpfK9zrnch9ruwGErhOlRwxAARtKC
# DATA mxDfNfDipG8L+o7qX5qtu0rK7uawAnUl02lkCNmsNgejMPknDcLf+8YEUguezsUU5rASw1yddCf8EK9JcgnQSWqEkCc7cg3OQ9oW
# DATA erfhl25CddShhl7HZn6J8Z3VzXv1EGPXO0o2Tn2mJGfOM5/6LHH3dNgBXLmOlv8vzU6zWKmTmZHF2YU0x5gM5nhJqdborHw7SEgz
# DATA Jd25mLQrCmfx4hA/lnfHFJE6vevpJ2X6WCqj4aggmndDhTypOejt59eHB4WUQ1LLq8R+rgMSVeK9xz4FeGHsTE9HiXJ56w4ScCZq
# DATA J4e9Him+IUoPQEpqKzK1eg63RW4AmTnM/0Ecew4KoYMU98Ar9k2CpBcl6BmiMtv/oLGUZUylPu6gWdn0AINysDZv7WnXO8WBzMSU
# DATA 1JThj99eyKIkxUcuNSDuN/yjwnDAJZeXRvzjdSq0auDGBVWoE/kVujH7jUrepu7O1nvujV+WznOwqIRoUqFID5JF1g+KO2QoQ0oZ
# DATA BgZmcnSOv1UowmludYTqsTV39OzFVLpcLyWzABVxbWn4OsCOUAKPhDRCKY41Oi3ZaXvQOwIphBOWaQ/DhtW9YA4ymV8KH8LGfIJL
# DATA zxnOMCOmqQcJnluOH6/Oa+ZIYkZFRVNkytXIuSewY29L6pjrDqanCHZakESjp67pJFSboAu0ofjwteu6gYI+dIvhhgIiq0E+IRMg
# DATA rizQkTHu8AadRxYxGk2Zz5Q2wpRVCNMEo5Nz7Z5GYSG7dj2Zs9/kpZJJ9Gy9pTRitJNuHT9CHKC3hpI6xuCGngi5meucd6kIlcng
# DATA XNU0WcGZ+eyDHm250wGp+hfmP9hDc5t7cbRx1WCq6hpw3bov/GXAmlv+f6e9Y8b3u1IXwGz/v5vLN1+/7eK/LK/cfun/9238vfrK
# DATA 4jQZLx70BosQNDE6m5wMBzchSmxrNCkLNsGpeSF0tD3QcJkeLqkFHQlYnI5XILvTtcfH6G+3oLwCR2fkjQeaDNi50hNPfqdA3p/C
# DATA bfCF3QA9+BhIuyCRZMDLb7ZfoOlFuHDpPGRBKJpOl6ZUnGg6xp84Xb99INiej4SwxgDIWpV2H0taMV+m1ZYqUlbjCgUsyVuhzDVT
# DATA Aa9ssZAt8SoBLUjAMvg1dzXGq/ouPONVGSqhX/VsyaYOmuP7jSHWIOjfAiM5aY8Rj2RF4ZHgExOSRDyAM1Fnn5NXWjlk+4abbg9Q
# DATA 6A1mGh8rgw8Px7Xtzsaj4LaL6Y1Lg1PORaYbKVmdGE6D7RYle+qVTZgNQOIbTaY0YdPzjFmRdp9DQ5lWM9Rq3KWaynDGg63xv6VQ
# DATA zJ0yztdYHYfBVA/FzqzBLjRvMEWJkyPDadr9nhCTEr3R3KCzhCMqMfDy0mAp9FjF0spwihfazlILi1mSUFct/UcpY5KMdtB3nesF
# DATA ORpGDKHBS2MnxEI5JdY3dwFkxSji4+FkYbGUZo/sHXaK5SSSGkp2Dv5AbzXV7V+qlikfHTmtW07R1q3mKlyQU0FPnjqgJ+ffLuhJ
# DATA DkdCelbQXS/ZzspMVCXtKg0mwVu3bjoDrmm/a5yqN5aK6dYTlXYphVvQ+lGyv8mQEk4X8L8GSYHC7JGYAWDU9m4tcRh3Nm5OKfg7
# DATA tkI953CHmk1I9hYJBXwiUSrWKYMmUizV2jjEERe16KnVnugcRqfRvuZgNxlmy8EHosW3d7Y291r1zXX5jE28j7Cf4rXiudujATfp
# DATA 9UnZyECkaxlRgmh/uDwbXHCCDpMuz/clOCqgzQvJDIPyC1Y/qZlXo3VkGRITLWHfr/bheJgkEWYoUMHeKoRtMkTA80P0rcQEllzZ
# DATA jwGGH36Sr3CsLWEQiOcUBHPQBcGXfDk7hI/ePj3oHU+H04TjcjmKNmFPZnhLaijNyYAAefwByxvPakyPFPAevhwzJH/BiMUvGPXM
# DATA vWZpf9g/pKYGOTG4ByvHGctDlWwmulOBdQtZWVTgsd7wkpbV7GZsrKMwKoHteq1GwTzUHQlzn3BMqKf+1rtMLJdCvlKNAOsC0KxH
# DATA 6dhdQdatNqY1RvYslXDqiccpE4NV1sgmTXj/LUgDYPndi90y7U+0EjDpErCi6KY2Umv0OjKjcStmNkDABc0h2GxgukRL6vw+gmmr
# DATA qoaPB2jwwyorYy5UJZeapSYlrTw5HFd6w8X+cAJ+1Is6XNiDg7GcXIxJIFKGtmas7LgrBJAe36PsTi1Sp8rLyvOnao8FNWnqdSUi
# DATA +J20Qp79n89nUx9Unv/8RLcx/cXVM+slnkn3k+4pOKiF7rBOBHnBAx+QeATy3qgeqMB5CiSHNnzjsPwFFhJa4OkFAnbdDEF12ung
# DATA oejsMiB+qVaF2iyPB/bGoFIYzVzrC/7TaWPDVTmijO4XlRc4QYVAsLEQuyFpJ0ojNQN3Q3x196R4VGhcN15qkiGsRrHjh+0RZBFr
# DATA DaeT0VQ+nBDuVG35jSXFNHmcNCxQhOoJMvKkcow/ib/WnQKaNmxtQMMyB1MUj/AWyRiZ8HGK8i8DoSSTIX1FOBQJhoIQL+dgd2Ho
# DATA FMPblBLPoO8X9ppSTWK8kwHE020nBNxfsBMexZDfbXp4Ehk3Bshu+fxnFx8DTlJ08fXzj55/iCkxIYPmx89/Dgkuo4uPZXrM2IGa
# DATA Bxf69weCVURH/TaOmBGcPsS0xCx18MsS+gmBmT7BZn9/8TnAN1ErTlZNvy3IFALuN0OAPRn0uh1s0ICHii4+E+//CXN1/iOAmPt1
# DATA rLUHDDEKIEZSxuGOdtrdUzSPxfwA4axM/KlPQ3Uyj2izq5Oh6sH3v8A8zj/DLKIfAdqVmJlw8lLxQ2Cii87KKmpEuywQI2UoJPon
# DATA QwZRgCBL+kldh3sDSUTyERAaw3GZ4FtyAj5P6+qvI5N0Lp7FbsJTeaHwU+YWjuKL/0HprMV0fHLxTLZWeKq23HmRyeUzRPiCjv0C
# DATA 014/A2D8EvXqk+ipt33Pq/AQxn9eicyc2gxoL6j6l6JCeBmQwSB76/OPbGdcvbkEs9BcCp1EgOEUCKMHVSyma5YXC+JDyjjOWqGg
# DATA EDD0+ho8rE+Xaw8OT+wbI882rG4BpvcZpsCFNOG/m42OlkLolgqt4frLjKwuybhnmzuSHgyD1nAu7ACSYtOcBVVU6tBkaCP8UCha
# DATA pjpPvWYP//+3cvj+QXGgF5oIpg4FaVWK5HAYzYr2fZlVOEG9p3MqOqzEqEQTDSnQtR5WHHeQchynA4Ge5HQQxOUYXVkbcfmI34Tf
# DATA is2mxAph6wXFKbXIGsjQWKgs5Edk4G2RF6JK6c25TkPns2is3+2OaoTMDR81ipW5SbThIZRlASLp9LeFVKBq3XveSCRrcZiSWfkD
# DATA acHT8Up+iBbsMG+zovTEZdWK6ZLqUdWS+FwazwyewtQpNZ+5FBfSgmxsaYkIhiHQ4utEklL4KJcHwzKqBkaYrkA9A4gw5EOYz5Ue
# DATA H4FrIp5Z7CECKwxil2uscMS4Bcc3z3LNdkJv8K6Tumf/SezU3/LmpEPS3q2BhCZ5BJYFExMfuagm82KFch3AaWqj4c+CmLe8YsFi
# DATA V+kIiocP7NVWdFXmAQA1/ti0ijZi3I3kSQefrF/R1S8+mPb6IPxodz/99pxwYLYGzwUEmw3RphsmLbVs06m4byntoebesKKudVKF
# DATA XYZsY6L+wC3wfMFy38KFNHhU0ffcQnhL0E1LsylmHpSW08p0cohLfgRPCvFr7712+lpn77V3Xnvw2u7fkm9b0OurUX2DFU1zuGYh
# DATA 4kMkPcLAIYuiUHGv0TyySwXNHgkYRhBrcE5KkQWtX5WbEKKSzWDOaqRI7XzB9wjBzpVUD4oLWY5k1G8ifelMlu9Naa6w36VvzO+k
# DATA 1saaKfXUmC27DSN5nrn5HreT1pjgOUWFWgUmcT2NXAnqYt7CUAWHydItrlxu0wWtXP7JtIfpc9V8S2bpBjWZ9WrGpzsQYOwWYqa+
# DATA OZo1GczZ1KjY47UQRlNhSzkgg60Tg0cEIqZ9yo0kErr/yo29UzJSHhi4sFLI9XYpm/tNfEvWGrSqjvOy2RkTctbHyjS746BlpvhF
# DATA phCM7Ualq02zngTwYUMmEMdhVdbqKmKCDLwRrLFpxhJ0xHSP+u1DwcQAMCn+znccb79cY0/pmpn/ygRHDsw56VIVNjKvq6Ggqaar
# DATA erSgQXYaWvnqTLdWY64cvqIqCWCYeFtthiTvqbJS5PSAEk+L4TpJaHOm3Cb5i5wabx5gBL1JizstObixtDRFvuReDK2sCR/ozBsa
# DATA NkSpR0ExtWQL5diNonfJUxW9Gu1OhqMRoqQdSyTahB5VotVIMi9MpNVLRJ85uyxalsRdPELQWulOJWbwCZqA1+9WvLWlTiuNG8q9
# DATA na7k5OKLlKECMMTXBWWUOxRAbDJV1LM26HX0uIELnH8ImNvdeN33O22hrgaCfgp3lorhgO3AqaSGdslzyWriSo8i98ijGXvqh1+d
# DATA dNt9jN7OPqXewWLmEygyTcLuzPlOPDIkcgdAXUt8K6YnZ649Ia3+NPMNOmyTyQfw4tKPDe/A0AI21oFcdbZTL1+e/llpVuEaxLpV
# DATA BNcHJcdXoNwj7dfXfMf6DFV7ufJJzlCZxGFb5YHYuu+HlkmufU3szYGcdQzIy1w/ufKkYu+IexspywUf6qQtmjNJ/zbzOqlzEzz/
# DATA BegaI1MzevHF859HF7+DOyc+4lwEwRlABUhhJQ/aekB19RFqjb+8+Bq0laA4/iOojL9GdfknPIDfzLUyKZqJHOw7fAa3+u0zyOBB
# DATA ypmr16kw57h+Xd4t9BH9NgeuhIZ0bgs1vuhgar3ws+WXkxInIKtgKFp17NIhm/9I1ai8dtCOc934dzyxyNufFIVwtSwoyK1xgpmD
# DATA pLNyZXV8PAV2to2/FKSRU4y91mqJY6PVKhpvgomx1eZXCrHS8hPMP6hDakAmyeGQEwEkQlyRFjPUV0o5grSe3X6HtJwUtkXiE5tl
# DATA 4RtZ/cjGxpovwrpBc5y0syOLjVWAUxmuKPBV5oRByzOKTWifwwQs03Hf1PgFh1dGxQH2MmMSymUMm4Hov7NRt6YShqFBsSbfwX/g
# DATA rUTfKuFbxTBOCk6q5i5NZqZ3cFpKpnuExQGwEDl9idPcke7wR8P6bftNIEXLa1S4j7ymhhxOS+/yIXyVlsuSpfA5zpkKkGRjwRL4
# DATA 3xo/fw9dc7l613vEOzhdAx0dlF+hgUqw/bn4bFBZTQPS3EYVTNVUg2REvW/oYTWzlpaTL5o8zTptpNrfLExV04UOP/NNDj9bBgB8
# DATA ou4S+E2ZApSSX1NPS+wSMO+LRWuh3aPVQgpotYCptFpxwPWU2E2ql6TKzPGD7tnsvBxgRug66K9jcDOKL/4Vj/JP6fTOaRCyrJBg
# DATA V34zCphMWeVcIsMo5yjCtNpwon/9/DfQCFRGBlU45P8AtUP7lUhQ4jPuDSRGwqY/xnc/REseynBCJkCRrhSJ1z6kREugK/8HI2c4
# DATA 9uxzoF20ZWGbgEALt80ahGeQ04BBimeUEqmw/JcRwHWV8V94Ub1y+Pfs+K/lpdvLt9383ysrK6+/jP/6943/2tEw75ioozsmBA7S
# DATA 7nvxX8mb4nASzPKgN4FUXNLJgaW9JF8MmI8aL7Mnttg/IYwUf/mIMMy++GcfHzaXGRn7GI7r1Fj8WrelEruVDOc9U2oqWV7wLC/3
# DATA ALCiNzkjA27Vgny2Y9wL8f5SXPnxEBzoIXoaLjLvS5928mg31Yqx4VAk7a7FokY2suLkG9WVW02FK304HAOCqoYBwiB07dFKad0M
# DATA OASFr+pZm5JYip/0UiYAqZkRhnENdur3Nnb3dt6LbXwnE9mJ6j3uDw8K8XWJ7Wp5JkuPkEDD8zRueAxYgpodPC7bg2STqNUJLHCe
# DATA tLn3oP21rZ11PyEz1JQJRavWzHfEJHf5wNIZ0LgLahzwSLvSSCd79TwwoUFR1ogI8TF3TZrZJmWYbGg26K430mBGcXIFftx+1C0H
# DATA 7aEE1wEFAWift1iwgw8Fe4I8QU20c8P2bw8IrwuuMud5xqgF9hcaaPZVgHNDDHo/QQgpA+sVKRgCAaAyQ9LHombeIptwyU5hoVjS
# DATA K2EYS5Om97a2AL7yPSTqXdstiuqQcbt8HbUxyPAIbXfK6GOuXayHRxH5kJLe/xRtA8y9ZRiKuPB1n7QPJcXKpHXEhh1A8KyNoIi+
# DATA 5TiXITsyn4d4G4cZnhttp+8SGyzUKB2gDt38TAjrtO5YlynJG1hpD3vJqN7aUV6zpktBydhwcfHc41/4cjA6w1D69zqJYb2wjAop
# DATA FgwZ/1C0AxQGgpITSr1xR4YzB/LYt8tHEDT8dHmldOfWeRx2TISa8rLwta3NvdWNzfoOYHbWN/e27INEEfI8RpTr0AFy4RfTQ3o6
# DATA fcEX8zF8TNhuegEWUzgeBoP2houZBUP6cRUrMqOJeUJKzv2oWJQ3kFlZXMuIt0ixcujTcY5gmUBYDHjp04QaKhQZR2AQqtZHGUuR
# DATA K8YnCA9kVFmB3HaCGPy4pIaqrmnGcDqGg4BCROpBijmAns155x755xG5lqmA8TiEJhccIzsxpng8L4TgbNDDhL0A4B8W85PzILCg
# DATA 3rQBlX/Y8mOmTHFikwM41n4OlWw0Hk6NJw4blYUmOEqJRtogg8N1bIeHmhKtGHSypplKGYeXSjTVgOkdbQrSAfPsAJBJkjX0VPEa
# DATA ZVwHuMxpe5hUZC7UeGAqgX0IQszLwpJ3e1IoZmEl5k2ZUgjlTDFjTWlmyPceHnvll5eWlorFbPjE7AnaelccIeFcySHv3xy5iYs5
# DATA Qd6J2TVsObBpuRpymK4QCNAh7NyVMqiKhZnJknOpZ0MyzMLC/fq91TWSLSnN+e43fP7lPQIlhgLbOzBQF8VUC0iBh5KSXU5nds1x
# DATA WvkzIQGCp6MRXpZndCKtp7QVUntoA9bO7Om84aZFhUVx3DWUNa1xV4h9cFeQrhFV6Y4onSayPfCKvnSv8QKUf9gMiIL0wH/Hd0zZ
# DATA eDHaC8zJeGZmtaVdOww4hIxMdTkinJUCq2Ua8wgzWkoUHN6s4WXMMAzDUyctLVoOBB4XlSmnIK3BdHSQk0pVbIc6Ff1EOYEC6kjL
# DATA o4pyj6sXvaB8w5eTy1xMrvpS4obCH2l/HUuYNzYK+ayZPj0bHQPDKg34KTBFoqocGAM2Oetvrzi9CMPzaFnAd9CZ1T21B6jlXsfE
# DATA 49K/FvNFqgd5fD7fs0tEpJsc1FFM4mFh788UGR/m2NmUeboy68bh3TbmuGnkv2VYft4NPx/NnLcP/+YBc2p8dfgZ5RWg20QYcPsy
# DATA VwnDO1xpGceFmZcL596Z42rxgteKS10p8l4ncl4lru4akXk5uII7xvz3ixS/P00eCzlvIvlvIQGUEBNJQl85MP+Fq5vWjlziR8FK
# DATA 0wR38H3rdpI1JY6hKnOGXHl+tRAWJTW9sssa1YLks64rkqlYWz+klgRX3X1TWtOaqVxyn4MzwvKJ9IfC/KNZ4gVS04ONezurextb
# DATA m63drYc7a/XYCrSV3kkcfjQiiBvN1MXa6vL0yF0vk9uPIM0GwUJZRks83aByrUfnkrZZkB96lP5KLQfXTpkA3E4q/duDjd0Hq3tr
# DATA 7/gWRNCtc/uCLyNx0wEjXa5odQgRNv/quw9KxtJDGzUPkgVakPdEdLVj64tsG3WgLW2asbCO/Ixu9JKZGj1FEFpBKQhXKY/QSrfa
# DATA dZueZqw6KS8TncPAHUvVk3EcC1R2nTN3AyRuIyNyfae+Hqfjlua5NLlIOHlmbbe+88MNtQtfRYEiicT5j2avMiFDScsXneYJxMGJ
# DATA KYgOxsPHCSqvR9NJUlnwJJtGIHLpemjjNL10kiEN6+zM1Jcw4bsCQcpZJbUw4oHMmccAzS0hkwMR0JbwkVbTQDyMi6YeSU5kW51x
# DATA r8H7CXvKgpX8TpAt5gbgXAELvqSShitiTHLNyRnrutYDaB59aZrHA/cV0zpnUeTqg7sb9x5uPdylJdlb3blX34vnyxFojF0nClyS
# DATA gfAe73JybaHgQFXEGKJXDYToKU8AbUXiR3j3O1c+MlMQhIUowO0NpqcHSp2BFmvkIxEDozEGG7T+poIVkYjgo+4YcBQSxBRCxDHc
# DATA lBjFBhojZbYGjyPMtq1EcuwBt51bK/EfRBlhWQKvQhthbCvPrmg0xkw+V0AYzJAJylYRsqoE1J4cjoxSsGoHkC9zcKxhe7fF8on7
# DATA N+4tWFzoEReCTvHHhKGDLcOcaKykC4D3l+50BjgltGhCgHJ2kaYE/OwdHXVRPbOxrWs/hYBLAOuM2tjPSrSJJ4QQ54CO2wPDXRFy
# DATA hHYBrjDIJBwZ0tnfWvvibe+ZqHiGBiK9gVnqAymQWrcL5iJ8RjpCh/EjenjWVElfdNDFzB4ar6byMK7gqfJ5ZJ2Acnh0Np+u1Qt1
# DATA wqR3fuBZ2jV/JiCV0gHM1nqcX40A/Wq0J/ikWhDYYOTkI/mqXD44rx51kfWOk5PeCBBrBwR3JC9aHcaf9CxLodPCnNXgmaELhE6O
# DATA nFhfvvEgkOEd4ijaEM/bmgyRWgxSyGkm0JviEkijCyk4nsr2w8aeimv9Ucnfwynp0xLa18hPy3gyHDu2StWXV+a0L7lVOXK2RgRP
# DATA BxlN8SwsFrN4XVAQZYYpqbsI2YUv4V1HlBeA3J8FjM8PbZgdP7OZmVWCKJgem9Gh9KhA/1B2VOqVmSvZjknK408MkD3IpyFvFHn7
# DATA mr6JLyDu6VFIMU86whmuu+YZJSURfy2zwuzde5yL/sJAk9RKxrbNaQV5IVMbN3qJKH8CmWELOF2lTKdO1zIkPcz9w9W/9HiXdC9N
# DATA qZRm4bm3hfwwc/KrNVxfjUtXSh/olVDDWgyTzhElNMkGfHlnHfnSS9RwNvOMGxqKwSJWGyWG6wlizxgSrvcSqtYMJ890ZAVMrasL
# DATA 8mPwEJGZj+3R85kT7NHsk2emP0kuLxI9ypLqUDwdtB+1e/32AYGsxGn66Cu5TqarqalfmDyROhhzcLZ4dDAc9k3/dHUlyaiPoper
# DATA NM5GVVzwmo7/Otaqu6l/yqpW+/+kkv15ACRV3aLbnTOGhFEgyysS0wTAGjjnLh4Rp0PB74aD3iFm5ebyBNl1AoCWXqHvqSpCIFrh
# DATA 7TL3VrH9/O3boePZv9NFA6/+3d8wRS1tjHVpICQbucJ7P2NnQm0OWkkQGj9lSFY9fj/sfZ/RDRu5I4sdayxQCYWRqV5dXX9P+Qjx
# DATA qWopsFU4udZZ6whzLdwhzoEJr901Hklu1h+K63R+ffXWdp2sIbbaOp+eXaM9WD2WvU3pEQUsZ0kmgPpgCyeORNK0G8QgfGpPIkNg
# DATA o1iBOOxRvFleWlKIE4fD/nAcqNa0Exskl9VX1QsGq1DoFoE+ygWTOp+iL2r5s/lKjVfcFLQkV5JUpYIuzFPaUPVNxI2FNH2gwZOr
# DATA q8BN0Wg7gVAUQFfsTUQ5VgcCFBWYELsj0Phg5lKp7JslH/zZYsDa0K8awzSE6moaVQJXLll4pp2FzRygLdjd2Lwn4VtRc6/0fSYp
# DATA srprC+MYwXLVaffBSMTiJ5gGEVES14nDWpJKJLW6k5P2xNArwNJzjRgzClRAKoljUIWhnmHyeFiWBKEzOkpbS1smw0GSqDCuZadz
# DATA hlDNqboCuCutyWIkqohetQjirAYgmOK3WMqrtALWkCiUTV3K7eBCQwSg46arMtwnyM+fepZtbtF2lUH3JtnLQDih9ZtWBdC2ccQm
# DATA 80ot9hNttJp7CRVXw+jp/oB2M2bn5Tnx7pPVm0vLS/uDczPr+OlQXEopuRINtsHDalJXHgnyP7XmDjckKO45QZHpK1vCbH3syksV
# DATA AHILn4igY41TExBxeQahwTcIFJAnzK4VyZ3rXexODhex3KImEFLRATnQEItmihhFNfozuK7QsOwl1PDHGEwseFdNpgGGxuW6aHar
# DATA apRLfiVEpimBd7oUzrmARr4BO0Zbp5STjEG2R37LRGZdqCFpUbrz86KTJYvftC4zmBupfSq9oUzGFcjencLB3lndba3Xt+ub6/XN
# DATA PcnPpDYnB2R0WoZ6yk1vRA2Ww2jH4Sz1c2AVq7vqHDDELtxwU0ep4nLppaoa2t86H6OQI2za7jM6Fh3ngA0puPdQ3DnFBe5N9liS
# DATA p2QkZsj0V3/VzuARsQQRnUKmMlKuJHANEIy8PYiMScRzWCuNFZ+AXjfxBniknKYaRh4icx1g1qGaZmo1UqCBWuLBMJ4fYVnD+mS/
# DATA lr/8bDjm1DdtQGYbco3O3dSQ3HxqwEvE9pLDf7vfog64EblGt4pkwVHflYeik0dJ1agC7VNCfHV4b1Z1+r76FKiiasbm8j7TQblQ
# DATA 4rwY2j/n7A8GqKEdC9b63x/iNpVEckPeanaMuQQdqJOCgV4UBvVycHFTdkcGKUvcXEwaGqsM3t0WO2q5yH1qHVSsBnl+ddqTrkeE
# DATA we6E/MlMvqsBD7lWzxjnLXpQi+1PP9+Pr3tH4Zz1UPoqvD5gyLhfIZ/cOSjeTLcWoP5iLsPjTv3Blri7o1ZhbWvz7Y2dB3UHfMPe
# DATA 3FXHdZz2u31G2284StCjsBwU8g7HbJUeUkbT2spKfpW2TU5zmQlB4fZIvYzitzSEy6ecO/O4m9JHMq7nbMronGYNxXQAUKO8ZDnF
# DATA zMQqzvR5/swpWyMYK6uyxlpCC4BGOvepWMjF47Z6UEyNq+UaA6Tk9x2y14IsgYRtUrjxMxiEfCG3GZx10HtkEbN/kOujir1O07BS
# DATA jTOyZHAlE7iCwFIUgiZqueU5IPXFrN4P4KpC0A4x0DA3n4W3GtzLJguZZypm7G9XvpijFWsenXpcgOAU0STQhFFqOqCLthe7QZcZ
# DATA G72AA4k8g1cwkipzlDxSzjeBVgfHRp3ucxWOxJip2JofGjczJMOEzc2GzIWZdGFyzVACTfXKIgK6xE5Op1N59Bucsuql/VKMsSrf
# DATA tqGR0sA4tEScUxq3vaZcuVyR6AsigJk+/76oXrTbYUWTiScvvd5lNUYcQAhhR0FeWWVMpYWW103XUMoWZUYdp61liTm1Vihvt5OE
# DATA HUclQTBYIF54DsV3mGnxHfU5iCd4KI0DiVgGnU1bqZMz/JO9mFrPIyeXX0Zx3oV1XbNlti22uVrBHfl2hYz/jkxXZtFtiP6O3VAQ
# DATA chwbPNJ0Yh0x/Is1D/CMIsIg/irp/bQb/XV05/btm3fm8Uavb/7QkIW0Uyp4cvRAEd0vjOO/C4SB1wpGaEC5eWO/kv29+B3KaJKl
# DATA r4NYksoDDzFJOWzWLIdNc5kcB0378KKMaUTXMh/Y2sPdvdbuw7u7azsb2xgitFN/uFvnsYE6hKoWjGN/oCx6LxYOQ3ZPJwTGjGfn
# DATA uCRLZreLF7VULB/56Z3/w5ppcqgWaRnDueiCdpUsGztDTGggTfMCkznR1u5ES4VhoncDxosyhosuJDrUjr19XZ8/Cn59sSjqfLfM
# DATA lAC5lLnxETm4Mw3ZkWaDO9B0ICjtnWCFQeVE0pgxEnFH3qyv8Ub+zw83dtzbclofPOcDWJpOHrAOW98/d9ZCei2YszBT4NOS3/Wn
# DATA 4qpVVX3Gi1cgkZZ9Y0xBDwnmcDk/z8iplrqokMw5x8bxnMfkZAmBozuetJjXtpixJn5kMrGL0gskG3StOekT75kHXGZz7r/sHwkN
# DATA JqCmkYtHeQi4zmRyPh7SRPyQakOiD2DD+0mrA+/xZlnfendTbPz1euvu/a21H9TXxWyJkw6EdawV/OfBdIxfFlw6D+X21L+nZfdM
# DATA oRifLnRaPXm4u+8Fimam8KNjUBfmg6CYniFuLk9AlMbM3UwTVCy5Q1HdNFLM8QF7mZyBabWHMkfSzZYHhfbTfImm8tjz/oxseNm7
# DATA O8cm/iasWpe3Us1tD8uyan1DWQlfhbOYMp4mXbGK4kP/7E289BnhRDIaJulCfDb9Ouz3ob2IHAoqC//hbT4hi9bV2RKv3jp4Sevk
# DATA 1dgSreP/ym1f/tF7/XrhaeyawiRS9qzTCVmmL9ToKxc4Z8yyqOXPVnl529sl7AqZlrJvPI9X0ClyVuJJ0ylyPvvV/HaxFzHX5DZa
# DATA +Fn1MtTvfkiFb0Cw7GX2b1kGOK5cGdawnvyvpxkL55rwFBOjASf/Asazy5mRZKZAbsXJuJyZd+8q7EOXzcn30raUYVv6thMWpjI6
# DATA M18h0dV0bGsYHUFfx/6loHhSqVT8Hg6/kN4hrpay4DZX1PGHhtt5yHbg30gQDELpSMkltkZOKcMnZ7VYApvEs5FLcsKVMC5FCJNi
# DATA 4arujLmmnkMiLUOGDSOTI+oYGLE9D5X24PBkOJ7txLm+sVNfAwQL9CGpP9jee0/HUfYkPMActgzLKqOkOgkpYQxGiPwIEFc0QFmx
# DATA nRfoM9pKwGlXxcgo0lE+uPlCYXa2fmRUSiRphLfLWOVw4LDdl5r2apcjdetLG+jWg9UNT1WJduv8CK6kSe/1J3RP6kPsdE1UUGE8
# DATA aXnx5FVEq4ZcURnnixY1Y4kYeNS/hZGfOXann1x1LzJXTqIviJX7G0EdrfqPNnb3dmNvK5LqhllNuuqF2J+ld+kdWcP3qdz0+F3V
# DATA MTXjLvPEqD0+POk96vLNlutCt9toODjsvikT0BvqtFej6QCBE7q6xR5kjWkPOA6jC8YUShxzMIZtr518ub00lYzq2Jwu1kbVuXQ0
# DATA HlvIBklwngDbM6EjAtVcFlnLRarAc0JO2qK8wk8tZzBdPnvoJYLjag3fN2ZCv3x4Il4s4HvFDAxwK5WbKMJHh9bfBxT1tZPJZFRd
# DATA 1EDv1ZtLFOoWKgzLLLdBZaxhgkM6JN9CXTL7bQHSPLXjd43oxCp4VgmaT8rglznqUnCmEFNRfVKNGpY7iGqq6Cje4xHiAonyR/Hy
# DATA yuuVJfF/y9Wn8PQcQ2RcTT0xHXjjqQMWQeJWeTzsp7mXuDUNj48psPlp3Bn3MB0xGSnLUgc0HEn94dP4tP2kDKZ3KLS8dEo6yCdl
# DATA Hm98Mz53G6CY08OT7uH7WMNEzB0MNV57sI7SpaA65Kn436MuIClc43XXkwGzsIjGViErL1Kd14oVwX0GhXHtr2W4OaZEHVeG77+1
# DATA VF0uFiuHCMxQKDolxE+MnCAqFBINdP02MnkObNYPBG8DLiUeLK9QMOp40hp1x70heNLFK0tJfH6edrjCjDfkYolr3ExgD7ja0Ufb
# DATA Qv1UBrl7TkS0LP46U3S87hofB27f+LEMlmAIBpU621KbkP3ZeuOpekP04ly9BV2C7DmwWNrfkIfAFeiuubJFmrLW2kg6rkqK2ZeL
# DATA Oyt6AzQM7DLyzGIC9LC6UllernxXiCij3qAb52AKyuAJs3Nva71+9+E9KHwqpq8H97bJ4ai2FOMsSn4Qv7FUfQMZ3q1bN6vif8bH
# DATA xWlnhFQsI+JC/EZPE/qEVUORadXxUMmUZQiDrS7Cf/UzmpnqIuuBLe91mjPZBZopXZMkC7MefHY+iyeTMFWWwpS4LLjq/W/G/c7h
# DATA XrZ/cRXBVAo+pTgmbDcKwF+XwPCKFmQFfTh/AZieVI9AU6OWqQxN1fvn0KB2ZmsU5OXM1m0GFVG5bWLnbmQTIYvakHKM9ozJy6t8
# DATA 0o8TBBWSSX0rq+PjKezWbfylIKHvQGHQaonVa7WKxpsVQd+tNr9SiFWEO9AsoS7XGrHSp5c1DDSBtKB7f0xQPhO+9LAmQ9tfpuOu
# DATA 4svl6bjPv/BtoAzA5HiCgVilzm7lT4lXFUEvDB+BN8kyB60i85om3TLwHf2NaiLZyMU8kEdhCLOhmTEz5TKQrygNUbi1bVSBSQcY
# DATA Q7o0nextB6IYJXpEDkxNuGtNkT0fesRyrL1TOw0pVfUE62SrCg2ODCgm2EN4gCCGatdj8UuCJn0si/9A6UQjTsG3ig2mEKQUF2UC
# DATA vdY609NRUggCjGO9pOHAjwaeOX43+WR3kAjyarWTw16PIaZZlu9n9bAbW4pfNLpjYVKyiRVAVzD9nBxzMXj6Cryc5L3UNGLVIqcH
# DATA JVvbBb6YqLly+1NUa6FedSx4euolUPysKeb7An5WFjp6KdVpMjCoGWuB2zqDOiQAmOrtZRbc5RkZ7bngze4sGfo2mm9WjlyiVwbb
# DATA yuiQgRfs9gUeXr5hzSFNAJOwB3rOWeBvBmFm9kNyd3f0Unc9X6vGpkElrNsVw5dZqbKMiQSNR4z31QD9s5AORWLdOOEcGGrx7OHK
# DATA Q9HInMwKf29h0Wmzk3cjZjerD+CqI/qC6SK76fkZ0ayuWCe+B6KvnKFTulVM3yfkXkmp7SGmzfKjDB62xfNL7B19PPvASZ5dwh+F
# DATA mk5pomgsNbMbNESAtLulQe7Sb/4qVkuLX+5QNapR2jrJmk1LuUTYyiY5jbklRF3RsRaajVot7FKrBfuw1eIewRonvePBFIEVC/Cx
# DATA 3a/sbtzbq+88KEX6+zsPt81E8/Sc/ilQBaWIU7Fcb4mb2JnWtfj+LyR7L1za+ZPEhd2zRNBqHVrRrpygYRk+6o7G3aPekwz/Txuq
# DATA 10rTq0ANcyXGDHRPXIUTzIjuoj2nSzWiRxf/FF386fnPLj69+P3FV+K/f4ief/j8I/Hgmfj6+fP/dvFpBM+ffySKXXx98cnFFxdf
# DATA Pv/1838QReH330QXX8Avz/DlLy8+r0QX/0uUeSaq+/z5R/D2s4tPoP7nH1rlIvh/aPjzi48vnomSXz3/JTT+X0WRP1x8Ga1ub5TF
# DATA 069FXdDSszehXz9//o9QkXj+sfj8a/HtmeiB0+Fn2GFR/8VnF3/El7GCinvLJh3u6tpafXe39fbqxn2ekH8VdX0tOvWp+PcLqC3X
# DATA uLnRP+HLfxDlqdHIrO75r3BG3tnb294t63kpRaL41ziKn4sqv+LPvxLP6bUPRYO/Ds/eM5i9yJwoZzqe/1IO4E/i64eiFCzRP4uJ
# DATA o2LQ2S9U9605e/5Lb87QZb31tpir1gOI7bkLBqONH67u1XHq/nfK4uEARb9/D1/lsn8FMyAeAuU9g/GSlQUHB53AR8Ygl+4sLYmu
# DATA /09ZrZxx/P5MdFyM2OuwNEjqjmNHHRL9+uK3z38p1pZocB6yjLB7OGk4mX/kXv0Wx/up+Lh8J/pB725qx3R8QKBfaVvnt+LDZ9DP
# DATA n4tyn5fwV2z+SyDMz+X3ZzyNSIDVCPTbSXWRfQ67T9qnoz56A3qdQwrlrlnM4v+jFkSvBKn+DojH7hk29qmYzZ9jwx+KwliXWDd+
# DATA 9Uteri+f/woo3a0AafRPOJJfXXwmqvkDzkR7OhmavTxPZ8qSDaILlebQQn64+BdRMyzTM8ElPvcYR2Cn8GJ+hhQIO/EXGdtafPzv
# DATA 0cXvxZr8DGn7S1yJL0SprwT5fH7xO/yF2v41sDNR1xe4vJLKBFf7pahSdAF+Fb8JovyoAofGX738+/P7m/SFDHT2zbaxJP7u3LqF
# DATA /4o/59+VlVvLd+Qzfv768sqdv4qWvo0JmILqTTT5/+j6X7t2ba07nlAodjdiJyWQwjmvrDZ+k26x+zjakZY46ehFYRIYtN07xfus
# DATA 1AbL71QR6fLkM7g/yc/DZAHjiMCa0+8dRPwYLheyyFhVpkVK9eRMfRQsdAT3iwWqkKVjWSHdpUuWYatFD5NShDcaVnKLq8AgSfqF
# DATA 63AxKCHIKYflHrV7fbi3MZOuxUIS+RR4pOB1P0N+KHnhdl1cBIDzCp77+fP/ytwWWDXzSpbHQFjAg+NrKChORhLZLBnuc2S2oomP
# DATA oCpR6gs82p/FLjK9IXCLwRcaMY8E/BBhLJDIEVKj1WBI4rLWHk1gNMPpBB6SxVGhWt823F4QR5zsAofDTlYWOWeGAkjaFcK4ks6M
# DATA mgJbo3ZvXDgZJhOG89A/lSh5kLl0SS1W/oDkfSXfZHuLeBt803qPKEIIL6tGlUVW14iKDcR8vM9Zr9ox9uDEdoh4ieJkHlHUJH6P
# DATA 9wf74/2leKaKli4sKPgAkfARLeVLIVJEKMyB8AjiNIuPQvbA+8Lnz/8eiAEEzI/xFUElfp7pkYEkAaPyIQCWl1ZuRdfxn5kd/jef
# DATA 9lg0YApWnQcRRHZejK0sxU6U5D43RUshc/wChMvoQe+uSvW302130BMqSoYuO4Kl7/5kCu4x4BwOLrTThDFrJYox2D6AhiqKAFpE
# DATA 6GKN8RN4cYqnpJo4OAOFf1EttPWUglmYD8RPbi99F41xgyH4OcAn9M3oDtCk8sadW+hgg4xCNStHtSVq2d29L6NNkqiDGasQ07SX
# DATA ICYB+ApNGDf/TbFNQE0kFnLw0+54KLMaUHAJl6cdqxJWHcSdYTchfANz28TSEXLmSGDviG9689ljyRlsbKLyeJwySEYgMX4CbBGo
# DATA yJHNfwd7AWiLbnTPsl03r6J+xQdgHnCXB86KgsWF9JyhLcT6TQbt2vaeq1yrF1+nOdbKvgPDPQgkfLpnwlX3YziljBkV3EA8eYZX
# DATA oGfe3SQHp/xWesEJpUiWSPpEAiA+gEHQkh/4Ox2RP5UGrlcjWCcJw5BEB8PJSbSzu4obtr62vrv6pjigOEXOKbgI4q+nw86030PM
# DATA HINdjaYH/d4hIBp7RCB+EmzMoocQv2FmFqhpJF8XP0l6GrUh1QmZf5OkKuuU/FI7HBude6XmNJK5K//V00XocwOOA7EMXwvZ5yMU
# DATA dj6SujFU2IWEnuc/l36YYK4NTpTeLWhZ75CXgDNXlU4XBJmCl8pI1FXBYrDIrcmwlYiCg05SwAZlcrAaJQdbbkLqSUkYlcHwcUHS
# DATA RmU6OSxW4JvoxemoMIN3obz3RYR6tz/QLPAVPyT4wV39H+G2/hWpN589/wdUSXz4/Dd2FqTAGaiCSEZnswUuw/KVJnvpY/VyYhwv
# DATA ZxdMWRJDxAnqWIyhjkThIRmFcyM4XfwPmjoUmX6HnUoc2Qs5ipK9DCFLqXrEBH8oaPhL1Ir8Ifa6HvAJDnkBGy94fsAwZ0DXhRhy
# DATA ZB2eiBOnMuqekv2o9wgSdsJXFlD6HZ2PynT/wFoM6wnloZStLsLPFuzJXHmKL/4PKrs+xcP1U0vQAwHQlmdNkdCdU/H6H/Fyo2YV
# DATA 5URDnhUDlAjpI0s+o177UcMBs4mNDwgCpJign4o9j5NEnMEZc3syPO0dclvuxKl6LFsImz/yNyuG5oadZq2SgViIdSUpUXMjGcjG
# DATA Waxs0ksPJfWGPXLG6Uah2YXRJ0mWl8mQZOJTQhWEpEh8QRf7BPSdI9jjNYy+I9d5hCE+6j2pxZVJPynHgdVEuORhUjnqAOcvmI3E
# DATA jw9iNCwJlt5tn7pZs+AZGy69gRkljvrT5MQJA4T2krPBYUGWEWMYDAtGNPcwUT75tOgY5E77EiIV+8YQkLuhxJi6VsyjFWxeUjjt
# DATA Tk6GnRLjIDgIfGaKcipgRZfJTOTGjRCe+JfCOzffuBX4GfhZ9J+ipeHS669n8dj1zV2zz1XBC8RR/ntl7DCufsBNNzY3FOOI0EYg
# DATA bSXIFu6IO5WDOWaqkiqEtMKuhhpSTGKoma8S64CTfnBciBudQdLcH8Q3cJiGd4Zcr24fM1JDEgzltireUT563fFpb0Kh94Wn8Evr
# DATA sD+cdo76bTDpj3pk9Y4RMIDWjbwQVCFO+EPvHh8O6TV+Sy1dyqsyBQT1kxJOuJ3onnKSo0DnQAw0ElGYozGqVfKQ0RJIfqq0kWz7
# DATA EbqjiBkFFsdfxvxF5e+gSiqYcGJWfomLfwLiUIZboiJxXDz/exLgv0RDL54/v2UDyFd8oRM0WFbqs2dkyYQisYMMZ8L9ybEyPE9u
# DATA keKfkaQ/vfhMNAYWqw+1Ae7neOAZm8Fqn9ndZUKILLZLtUGIbuXHw96gcBQ/ff8c7OePwEufXFFK1vTL7B4VhFXE3LvMa8DZ3JDa
# DATA kIJKkWQ7OQTBkBLOpmKwgtnOj9iKEQBqJAYdxwY0ZOXGfrl54/v6ScUEj2w+XSlB4lCsbbb4kqaypU2jefqJ4Azo3xxzgAT1Nr6B
# DATA /96IMRYCqV4OxEwTi6vdTzQ6qH3m6sq94vLj4qP2eLHfO9CpgBfF40VLLkwrZMiKMk+Q4qLU9A25UjcwACS+IV67EftxIHYYmZF3
# DATA yNV2GGMTNSekjs6vPXF8xKIbNWQpN4CLEXVjtcW83S3PTJxkODGZdw0zSEa6xdMegdvcWKb6ERsBa9cp+gIkrPOotA9Pu+UGEW+z
# DATA oRBPASqIK5zNaxyiFVwHXR7+CPfEj5DZ/dFidtwnEguos358udZoY4lMjfYcm0nxQLQ+f4JX1M+j1bUHdaXuTdDoLQ6zUfdQXBDF
# DATA IpLO5En3cBeT2vxkOgT/xgh0Jh30dTyckG4mOen2+/J30p8IQbA9olMMB6JjJPf3gYb2xV9sRE5eo4fXzGevwbPXXuMeGvRByam4
# DATA w/xvXFyUtHAjlkGEdoLUuPFw0JsIWWPdiITY6dqGtL37u+YdeX+weiRkmRpHfJWHICJ22cMu4nBpbm1/8G4bTotgWeRNVmc4JEf0
# DATA Zw8CCYSQlJwMRbmHD9rJ+7UlId3tD9Ts164JRkdzeiO+tg9KIj6o7ty6dYkJws2Ta3rkxBiTIvaVmLR2H8bU2IOaxFtbg7W2kMM7
# DATA 7XHteln8X7R0s7R8u7q0VAU+ZQ19RxCWODd/2u2sd/vts93uYe3mHSi1DUr5BC4DtYk4Y7H+DbJsNml2u527ZzXsfKIm1pmLQGjM
# DATA paJicgXESCwJimQZoUrPlDMU0AHGXwC+Can3JicqVnMsJVnDV7VhhHKYWmnxlfWGli8rneoYyEKZ3qwwkYShAlXUGHzEQZu5LkZ+
# DATA FMgNZY3zf5QyLQdP1mRmZb+kxfmnY5wU9y1QWo3CoSWOO6qacMON2dV2tSvSutyuWPqudgU1Xm07khv6ZPrAeu7KozPLaVqq6mY3
# DATA Y7qqz9emQUJG08YNtF2RwqComW+h7YopQocrdsJTSdA0R8Kipln/pYdB5F21EvPCvKlDW3ykkzDkKMxgkga0Nbk4VwhW0b8rppAM
# DATA 7ztbEn01+kG3O0JLpcQviuRRjDduyOk9OOxPAe08As+Mg+EkTqI+oBHwhSSp+FnSG/GkL4NIeVtWjcm0djMFe/KgTGN4RQsFRd7y
# DATA VlnYl2YZO10mHQQ8TRYIZVjZRIKukYR50k8C+dxZfgE/JQJsM0aCsov1K/Q5hPEUlFnIvPD187+n6+Pz/06OGXjBROM8XDDFyeyk
# DATA ACI3dNFkw+pMs/im+RP0pJnDjXyGd3fYvRqObs/T2lKMXMr7GqzvPybAEkzgyioyEsnEy496cF0x+IFOOSgRSLpRf3hccVz244t/
# DATA MRxbxIxWxQXK8GtESD6de7RLfdcjZ91ubLrEsMMiuthsbG6UtEOF+H82t0PELgykZqRSS3e6XP5/0UVxevS4dTxtjzvfoBdgtv/f
# DATA 8srtOyu2/9/y0s3lpZf+f9+S/99eF2zb7XGvD4APCRhaIG8o4xA9fPtdIcViNl0+jkqkf+8NKOksWCLGlGD6LMsF8OhwMOnP4e+X
# DATA nEwnPfUCxcvM5wHI3wG7SCq40GGHIrxm+M2R21/YO04c/o6j3K3b2V4X3cGj2tPr14eJTBIgztf7a63V++gyv2YofGf62e2QR6Nx
# DATA joGP2Cdk1Xz+Idy2dQTE59LmhuEY4r+/gYfiFbGsb0YBfnokhK7HgFN18TH4yGA8wc+f/zqe6cMn5qxlHIcyH4iEIDzpoZnSmORt
# DATA tN1Y6Fo20i9br+HNyuO2YNBysm/fWsoDqElvTkBZPYAeFdMTCgQaWV7yYPaNzu9RqfqTkY1Wpyt7v9fvu0CSupUsc5ptSKNbplYw
# DATA STtOqnbap49s/TSYYtH6+hHq0IEcvlQBQoJMtIX7BSx54pgJWvLAqEbmb7N+HHE+a99flrFv3D0YDictyU4LYtpKrCI7nIjrkdhk
# DATA QqIZ9oUkU2OVi6f6LcNcyxpAApoOepNaqoLGexHxYbUqS1MetXsltPeF5YeRkwK5/VzuFaft8fuoWaeXCPWFwDJi1jzuIVqemO4y
# DATA Onj9eHggNrgYNGDzjYaPxUv9YZLA9PV773elolLcxSbj9iDpwbGHF0tX8yhm8cXVjswJYOlKaSoyXCjchM7pLbohZk3qEKE/SlVo
# DATA KsQiyFPR6VFW1slJHf0oajK9B81gkdJa7Q9S9YZ2jabmEEDleFZEJdcizpkrzsL2Qb9raBm3h8mktjhNxosHvcHi+DQqH0VeN6xm
# DATA 0lR0iAhVnsIFyFDTGdpK9Ig3NlRMKdQF2cNVX6rEvFLU5Zj2UgXznFvrRL2EtBEoNMlWpT8PH2UU5Ftl4pzBClAo73bkAVmKKGhZ
# DATA dI3DELpi+sQ9nL89PukdntRIZqrgl5KUyszEYeJ1QhbE7FMkDfFRirWJH+UnAGG0z3TCCT56LAphC4VYfLHNDOKBd4JzhfZRzw7N
# DATA NZpr5HMSKafp++PhDxV05UvgOKBEJNME8orTlFsWiox2uZ8ZNQbqC/G2fwuJVOz49DVHI3/CPlKCp70ppWcjHO9PFAt88RXPobSF
# DATA qOnlB2UxR1YRQZRuIfHIXglZGWtIVKkZw+IIR4drS0fpj3FYJFqqh+C46QYW01woxw9/IJ1e0h6ftoD/ggcFkyoSnX0GFkOHIENW
# DATA i80YoaYtcPQFsUuZ9a8KHiPrl6nkQLYAnRuoMKQQXIlWI5DjBAeTKKljQF1FP15QVfSjHjvgGyyj40LeHg77fQZYKpfxNMa+EW8v
# DATA lwX7IZqrIS6kZnTiNzxhIK3ISFDPWW318HA6bh+i7WIZtGW0cXQ2csmpmsVg6gy504wXYCGMN2btH0+2MTSa2Flx7zsV8/X4pDtg
# DATA sHkOHmv3+obmMtwZu/emSTWDS+TcxWkkr7ctuoWzF/LPxOb9HMJfP7Zp++LTNyPyT0Kf5j9IC2yqCIP8gH+QD7+GKsBMCk7R6AFp
# DATA gdGqnVEo2vNlHkmMHYZ7ABDqlE3nG8doy4lEFnyXaSmGO4S4YNdUj3bqAHO9Xt/JBf7F1dCQkgp/bSxXmwqLSj6rLjdB7Qoo+3GT
# DATA 9Ijm7ybLlLUyy6RgMa5mqemYzWeJvtrp7dnFb9HBHajIt4x/obT8Rc+NL14Uy+4I6OBDUOkPD9/37mXgCI8QJgO+QYpvW621nfrq
# DATA XvQBfdlZf3dHft7cenvr/v2tdy1JhdD7hdg4no4ACkfikxyN4fbiOLYiVr4DfrKxuWdin2Rjofh4KDINgH6jtXFv01Xa/qB7djAU
# DATA 4tGG7GmhmA3JMlevwggtxqyw4Xv2tRSWyZgzUICJ26Z4WID/lPgJAKu06j/K0Ex7sqAGJHtxC4M3mRlgMbESYlDAEf/DcNY30/nf
# DATA 14iG8PzvMeKGeGVYGxXbZg9zOxmGj/nsGRlgN2GTg9mqMjqYtgsM5v1HVKv9MlWHFhiglCjiPzcbAyWqKbePwRXxGzIBZOr/l5du
# DATA 37l109X/v770Mv7/W/l79RV18YYM5KOzyclwcHPh2rVr9zl1O2QCIiqRTmoV2Cec6p3SuGOGA4SDg7wG4+H0+AQlQiU15zYMnLQT
# DATA MAior6ftQ7IUAPAL6jHgyKEfQe8LyCw7EBOcTN4RrLF/FfACQoRUn8HVakLNphsfgGdY1gZsbDrui7YqY+qdbJM7W4Kf4eBYUB0g
# DATA 3mO0oh0eEJs4+Atjni9QdnI0qLO9voWu/kKSM3IkLKzd34AbE655HxaYVC5SwogX1rY294QgVt8BrK29na37WNwWQ0CZOh7244Xd
# DATA +s4PN9bq9h2MQeqQYpQaceHh5sZea2dra0/LNiFnsYXthzuQwgMSkabUWX60LFreW71X38UQKdRicHaXzvDxABU5GClFSSYZhpay
# DATA XsSc2vOMXwBnjt5ALCWD1vaO5C+HgpwH4oXiwoPVH7Xub91r3X1vD5s0wuaV2pZSSI2Hx2KuE86OM5YrLQgKMBQRzb4UdR/p8Bix
# DATA K7YhfDI5iQ7AxCb2kZiHEZVJSpzdQ8qlUoxO8JrcfhwxGcpIcNhjdH8jiquBUrPVg4yP+ICVUXTlthNsWHlU0cMFto9CzOYVX2S1
# DATA iZFOkLUz7MIh2pNZzGUnpP5BF0pT2Bj1HXdlIDQvtKgF50Qn9eEcWrTqhCMPV8xux9fcPES68bP73Nup7+7aYrczYMqRItcVVQpy
# DATA XE7OzcEQ1GIYAQr/KQTu37Iaa4a11YAlH0A+3xxO3gZycKLJjAqexjhL6J9DmTXwX1SndjurgPEtegQ3aqQkQFJHkHSGckkMKHmx
# DATA Tx71hqiLkw00uPamQi+AlwSzEFuqi2logAcJQk2kNgSAA8mrSRAsmA+1LxRsvMdCvkwUUgGtaQUMyE8K2BJE0FpPZaeK/ugbxiia
# DATA DVkQXJ9O208KSyVcirI7Fj0zzaJXZYU4C/WlxjNqv1YTtdKLuI1xDcEpDUIU9p8sLZX3nywf7T95/Uh8+O5Rk1OmYdmiuIOuLDUX
# DATA 7EHwwkC/C4GnN6LG07it1xFrAhh9YiJUUHzHf8+bxUZ55VbVbYOzEK5SlnlR0UIocx/mNOR3Qj6tVIvL3ci/q+owHJ8X2I7xWM7T
# DATA 1IZTvQb3y+wN6vA8Y6PaNwx1pzA9rKQ3VTG9j+GdjmQrnjtU7Ownpb0Y9bscbaUnbHSCMOns/clFYp5gOOUpQbfqiM16fa7qWbkh
# DATA 2wD4hmeyeD5kxdBEc4mbORZ1BHL7wSHNVVqb0vXfA6xWYuqCc+u38bYuH9O8NXDeqs1gmkY9BeiOUuDtnkxPC6rSBlbYzKxbMIfC
# DATA TB5R9FONonOG6kQtWqoGXT7cteJMYH00KYLlRfnMdXrJqN8+i9oYUdeG3AzRtaWIwQauVVz/g2ySNbwCvVS2QlQ1SFkfHh6ByoNk
# DATA A+YK8jYhWd+IluUPa2Lqge/0u4MCzWsogweS7u4EM2pYZTlxHZM/XrCxCTetU3d8SPxteWkp8A4RAHXuOpZZNFtxu5QYx6KxZfRj
# DATA Sr8hmWU1zEKdSrv99iiBFCe4WuIliyoLRjtHghySE2qI5KHHQITBnuDxVfRGABHhp9CRHUldRrvykXnc+0fKuWDnh31BCpY8ZDhZ
# DATA SmWxIBZi/BLhoz88ZqbPng585kLOVEhVFMjIKbkKprzwc0Lmja7cGKDjvULwEtXpWnIkY5sv/RrLgGa6GRV+f9QJq1ff3dnavP+e
# DATA 1Klaytb6j9buZypbPYQCJYoBn/SzZFZdxqrKQ1AudB5uCVb0mbtUevEqBFckwy7VYyvBKPn96l8oeDwAOCDLWAl001ARxIwc9iGF
# DATA 8VHH9YMyuJRWrR51OK7fp8sWUneBLkB8t4I4j4kOAuXLEUk7hbgBMgLl1ZuMj/AEj197r/zaafm1zt5r71Rfe1B9bfdvY3Ltqxyf
# DATA 0hmPYkQTvRLoHgIps+AbNUVeErGKqI2nk6PyGxCNCiNPajG7eUgZhPskPY/8YTEaE1Na19ifNtHkosrV7e365rpLiqkOVmq6QaNK
# DATA Pa26DvAp8x8zBDXZhiSuuFJOQx4t5dlBPxbz1ixu4BAmCYh7cGXKpjCDiVHeOYlu5bEyuS1SpxgnJ5UTMgP8dmeKNwj8ZPFZ5lfZ
# DATA U2OKszRDUmlijA7d3bTF54o4u3UPB43Kw83VH4ppWL17vx6nsmDZF39pZpm+dtbNXSDpXn/fREz7fI6GYwkrgkFP9iqfCh7AEEjo
# DATA NwiYGVQu4DfoOKFUdlsbuzv1ewVZicTaSI1iyTGL+gYwHRy26aJh1s9QH5ZiyzbKUe+Tbvd9KdB475ft950hgnqqJuuB20bBLh2g
# DATA 0VQDTvaIKRgYX1QYDnLcZk3QH/FfMCZP0OmtcIA8u7FCFxZVolGFYmMhtXW4CAjAVAhcv7keBg9LZ/UZvekOOnyTgUmGbLOFcVyG
# DATA P2DUgGgQNa8zKH30g/p7+FNMnud6ng+6x73BIKWiu/V7G5u5qwL0AuoTHPkI6KFrB+Ub/kieFkIu+J7+VT5z6JUnKm7s1NdX1/bq
# DATA 65HRhyaewaJEg+sFbKciqy/E9UfwqERjWll7nn+VgFD+PdYyaNHttUF5TOT1e14FgLo+mbmXa9FT2SJl7iwpzsh5WeXXQKo9FnMo
# DATA C6HBU+UjeekHrTI0hbkT5Y+V4/7woBBfl0qNRvXOLdAXYSFVKthyIiQU7+2bKxo6jJoE8ZMbz9AmIIiLrUrAdzxWZ5hZ8R268hhi
# DATA PB7rAX5nzDe4kZBZA6toGK83i8UrvyjDXOgzyJDGe92sKQkeSKGEyZc6nl7kiEo7dVLPq4xjiPE5Jr3BtLsQCHQxUlin8/+c7NO8
# DATA HRFaKtJmBZgz3IsEt/u7/eR64a1q9wkYx/aTG8W3CgwJ02oa6DHN60VRsAaFK9eL37GzVoOxpvKgWA3rfDRnJe7zAdDJY0HqHyBf
# DATA +YClvA90YOQHgLH01vvdsw/gyAQlGcQsf5C0+5MPOglCB8BgGstNbHkjZZblFqPCK03D4w1TdO9f24/jYvBV0XFQiGANxeiva9Gt
# DATA amqAksNT6R13T3mCpLdhqBpEERmCNqPwlPqP6E/4CX5i7h7gC8QG8AByun6OmJE18bQkkV7oRm/sRTpv4B/lU09tlYxDqCljUPgY
# DATA lyr8wlu902KhPZ2ciC3+U1QlCkJpVGtNIq4DQQDd8QdiIXuHRaCx/V3ApBnH+8tG3eah6rYQcxuissY1wbPe2j+wiFM8362v7dT3
# DATA Pthe3d19d2tn/QNM9/IBH5utt8S5+YEosF7f3NtYvf/B6vYGPVt9uPfO1s7G365CWqSiWyk3pgZTbPzd/nh/0LwRx/MNYLZQ0dhP
# DATA 9neb198Src4SZT74TjEupQoHWd3YP+ie/Y0xSBMCKu37QWzTQFb9BYDlEa83+V9Rx41KuXm9urgIU5csfr/avFGlT80b3/fm8PvZ
# DATA vX+yfLDfaCyV32peb0TlRfHf75f/i7QWee9JSK/Dk/a4fQgB1gjMo76J/YQlQUFqPoT4iEkMcptgUvpt3Ew3VyLycbR+eKUWLa+8
# DATA niWyKoFuna+LEefsTCjqu51MCMm9Eu2ddJXC1lLdkaYSPEcIqx3dKioAw8fyoK2lljc/cRWWHylz74R0w/AGQI7IzsIj+fmcL7d9
# DATA QOydtJQjSov9VAraAr9DRvDodDoB7+PoPr6CGPQl6OdAsKMJdhi8J8hJQHxtTwh4Ppq0jw3T+2iY9PiqrKM9SeTZqT/YXF2DlFM7
# DATA 9e2t3Y29rZ33KC/wZHLaHiwq1Juy6q5rP0vFRhN0vuh8B9pU3clnFN+p36+v7tZVtKc067HTSkErnmKZiEmcdJVjIZVMD8CldhFb
# DATA XHyqGz5flJ5Bi7QWbym3jha6btSeul7654YTPOGUJbWn8eohnEOgFgEHDghIAXzUR4MON38DJdoSZG4X9ZbX2EBYBYG8fAjP4kCM
# DATA bvxQUGF59ZjzYuslMO8R8Tm9aTh+svdOQTl5GCkzQAgbd5PRcJB0vRsoPyeZaOX2HfYkgSumWms4/kRxsIrrEpdaQJx5G80EKjaJ
# DATA yjiGVW5dQL28DMWIrYBjxGoY1aN9jEotTckFp1VRgo9+9hVxyPzRfkfwdPkf4JPtYydac2y32Rm3j8DW0kuwPkyt6RUaiRNdpqa2
# DATA Sl5m4JzXAcYCXuhW2Bc/Y4YkS5J4U01ZCVMgCs+KNSniyMV/i2+J6TFrnjGIH9Z3doXUoJRvY7x3T6aCdRdO2yNAVOX6JOg5ZPLS
# DATA KEmDswK8BHS6fOv1W2/cvHPrdbJkwFNxEmGVl+kLzx116UZUWCoVxT4o3IrKuDuoXh02a7nTVDMtNuFrV9CnGzXh4xRAYdb4cYAw
# DATA bmfAzr1t7WLElZaourmmYXcPEhEyVbH8b+xeC5E/TDT5N6/ZFk841sHTyp4Uc1EqKKWRnz98uLHOr6J4gR9z7qz//LC+u5fer0Q8
# DATA GpluKC0ZMX8qTh35jZPcKijg6gzvN3aACDiBLRi42+K7bSITY87SPeVXiD/c3F19u97aXt17J7Z6lM+uKQt7Vk3fq0/PmaIkPVkG
# DATA NCs9Q+2xi4aly6cDYhlEoqoqoZrKtWQaDanPjaWmo/SjYFE0y5npwdUbReLrq9vbLbpKoVgdwvgCT+daRCNh+CxTn6QUNdbYjBAK
# DATA 0EPYKte/063W4ApxBAifT+/cOpeaBtYw+EOSigCEyaU8QAaALLMRKg1615srmUT0YGN3d2PznpwAPpVBSwGYr6ftw8qg+5irU/C/
# DATA pYi9bkvS/bqSnLSF5IHSWKd3DKJfMeA7lk73JSG+k9K1Ss2fOyjesiKgqYK5cYteHgNeIUPqS0wEQXYxVsjgDQk4CO6BGKqtVw6c
# DATA VxB1jB3ZBSdhTMBC/GjYn552wRG4YbkIKu/IBr5Oqij8BMmbqMbeUVC5UjC2AJZk5kx5nOCBlJEQNBFdvzwHbGAxeWtXChTfjVt2
# DATA Vh7k1bgopJKVZrFpaHrUNhSrdzaCi1d80BuYEI8ECMfMpqgBH6t+k+xe3YI4AfE7sKrzhZD3gullAEdFQ3akGYretOidm2o92Hq4
# DATA uQcNv31/Y20vkAyNq3cMd7h6Uu8lWw1Run20SERgowE5Jah3N72kVX6KtATqKS/CDmKfvirJpeDTji6CYlV6HYQjYCfLKppz5837
# DATA xEvHCcNlJVGMmlj+eu4DvgLgbrfT4oMUD4bO9HSUFKQ9upiKasEB24UZmK+gJBBXfCBsyFUcFYi/oN5AunVKdAsXC9cBpPABb5Me
# DATA KCZMjFsVAMPBL1H5LprejaFRdEVoXOgIQhGx+JI5O/AT6ji8TgF4BzQ9HJTZM2F/wM8QltaG482PdREiXR15sRhxwEaJg8/dpfVS
# DATA R2psAR8qo0T4EYYIkv26wtCIy+XB8LH4wL2Zu6YxzVRqDfJSgAApQoIFnfzkjAVGQ3IxNEAAgAuYZ33gWGcq76nghXiovSnpDmI6
# DATA 251oAtgxdKx22+LIxulWOqBUEVMlHkg/ODPSEFiippRNX0jAlNia1FaAUem4DC09mmCvmYKZfMYzLs6Brik3Zolr3LGbK9H3arYA
# DATA VItuLX33jsIsP9E2BdaNEo7x/hghdlAfBO75cbP4ZyQ3yZQNvoykfDRRI1VVMdmtVk/s2FZLdKF/RLZlM2JZPKykk50qoq84+g3z
# DATA nqOaQ5EL2/Id4Y17hFmne+4ZlbUfdbnfnmrCmpas+vhdJz5Bh6yTvrTj9xkN2jW3167FnfPJO97uPRnaxdCzIASAlzZFOLHhP1J2
# DATA cyolWKvsTRh+wiK8za291samuIjfB28w3bRUE1HNjZi/B2A6vBJ6WsChiwlGqinBDcC8D8+OF1O4c+BMH8o4JS+YOLFEOZ4PQGaM
# DATA 2BV4Okn7QCSXRepv3ZAtMSVxBiixr98YcTBQiiIuVpe9lVuQfgSK53PdCqs73ElN3W2FGJrC8eHSuGEu4cnnqfimF8DpWPYqMB1b
# DATA bohqkxq+iJqu0ZfF3+oayNOJnK30MXGEUW3R8ruGhDjkWABVOI5MrpMH/AFYXL61gaobQlzHkK7wCvEqiTrtOCAMcxRzNu3iBUwG
# DATA PNIFz4g/isr6XTOQYAkUj6+vLKXEqcA7HPeGLdZk/CT7YtQEhe7Vd3Yebu9ZnEl1GUcmaiHYcSFBVVU/ACncTCxgEp4YipnUgIer
# DATA 7h1oDzsG1UzsAIzPDpAMd00FTFnGxREHp9CanxvHlR9ezUz08KQ98Lkn6oyRABDZg0wIoDBuHxImTpDDyB9RZ2owzrRgriy5bnsd
# DATA HATuPtx9z/P/PAsFUpH3sD/MCiBengjxrffTrrkDadzF0GKEalnHf9JcOtMHYrg6k08n+Sibm75Fzoa0HMSZFS2pQ27ek02Hqqrg
# DATA Ynm/kChLxpVDyOzH43anm+NsT+fwyHCCnEoMDZUQ5vzTQIVEMXzc6vQSxC2zoJa8gUAIoewnsgtokEjrtD0Q1XXI5oXEOnMc26v3
# DATA 6q0HG/d20MUEh7OxY/GE1D0AX1N2AP30jdI/e5PnPjlnbx5DHRiK4U6Jz/HP3lrG2Rt8WbNMPLjV13SvrrlFDodByPZnD+wSB5Zd
# DATA gXNqfS/j1Jpr/fOfGMqRzZW/6KCAgDoKs9frUDVZj7G4VS1sa32dnhUzFtGYE1fvZu/JQMS2k18jlWJTVCmExZiJVMg6tTLCvAEY
# DATA oAFgaEJzHFtSdlgLKd5TIIZatUUVqh8YfelB+wkowYAGoICrnsOX7oLyB5Vyqe0xSB2cKlrsK7F0CpmyumNuHx70OrFktOIRiA7q
# DATA PLG0S5ajR4jYCpfEqrIIb4ZgJq6LO3stFUHE8lLND3VaCLt7qpMlp6geKDiOy3zzKTef3rxzvs8FQ1Fdc5Bwyha3BuwEmshgKACo
# DATA tYUFWGRLVrikgHDlN8K5WPOlDzHnUC5WZ1ww/WMsz92RjP4eiAHoR5jppYmg1mNwD3TUUjKmrZCTSotuha3DcZejn1Aimc0sKToP
# DATA kVB0wJ+xXyC3Dbsh5tsQPnXb/QKWEmYBDXUNajKqk/heDAgkqRGGuGnk3q2Z06dPLgX3bSyhIWoUw9e+KxZd1exr+VXOge5LMySH
# DATA XInE+0KS75XfI15IfAsdHkoMexGeTI5RgQhXlTaeAFsba/c39Nj89Kt04kpVJeLagE9o3MxYTfSH4IppLdPqxT1pKhfU52b4JHRk
# DATA o+uU9CUsE5yBQwFMUKc3qBlvrtd/uPnw/n38BeQCuf8o35T6GhIhXl9eWgrL4Bnbem3rwfb9+h6e/PbWzkcPGlpGyhM6U/qccVSX
# DATA k3B6RyYTDJMTB8gTTMDsKZLh8uKzFEEuJVjhft/arvN+DwoczJkMUI9mAA8oxx6zrC1TT5+ZqVYPY/8ELlopICOoG7yz5CauwXwA
# DATA LdJu8jhJXW/vHx943dO5szhlV2JPTRuTGtZmGHt7CaOj25cV6EJT76TbRSNjEoLzBJVu0KJPcIDP0xFiUES3Ag3Q0++2RQ8Bzuxg
# DATA PHycQHJi1loA9AxQwKTbP6uEuWWaOiT1wp/+Yy4rS7rgZpFHwBIjpstY+mqmG4m1ixi2nr1TcmiRQZsvt03NINRidps4ZLQi2qeT
# DATA n8dpOh5z5CG8o82Cc4aIFtOqDeqSr1/nnJdx+5EYPLo5VNVL7FrOzjWqS9rthgv6F1mFayYKuSBshoxFk3Jumv0O5b0Hkk25oXJk
# DATA YL7vURvZmTGRY6tV6A0G3VBQLj7HOFGGOyBXaelo7dpwGQcUActLPgi5BZjjguTAhN4IyC1B0d1F2Nb9dHC2RWsFxJSCuSHhwvh9
# DATA 824xUysWFNhlHjJoWIhaG1spWiZ7/jJPN2uaLaoLdMq/3fBaPkGfAayrFF1vhQNcdVNz95jbv4/3S+tAU1p66evg373plxa68peM
# DATA m7iOpUBHk1Lq1fzyWucUtcss9ho2ZM/S5VoaihfSZ17S0p7VwdTOzUIXvNQAlGMTrTq488jVdhl2vqbAfWKz/m59x2no1Whr0FWY
# DATA uiho/HgoBtruAz9OpkdHvcMeOnZBXJ+MUYQQLdA6wKy0xQXupJcgqI0Xim4CdZkcj9EVFB6lhFmo5udhTOwWTFcDXKAMlMtitYxP
# DATA uPZmagj4iyN7ZSN85bwzpNSboXRXnq90YQop0qXrq9a2u/6szHrCY7qUIj5VEvl21O9pqm5PJR92gCmlquFn6uy/HdW8qZX/c1HB
# DATA 55Jxr1IhP8N5CQLOrUJzqeEzCfiqlO+G3v0yGndXb512or+w31kubPIMnXVvcDQMaeY5rDQLLlxHIhECUO46kpM59dzwu2lCCGnX
# DATA Z5Bc8UoU59gL1p7PJuErVpy3wjZ6Q61JVHZczamOQ02TVrHzlHU7xHxZrY69sU8ldAMD0q8ZMx0+vylKzc0abYAIbG3tcTyOxUV1
# DATA CRbE/mbrrnVOmjgEGMTc2th8e6v1ttjgXB9QdjE1niRQQX1zb+c9swYkbMeBy1kmOtNhkXQOh4W57v/2/rRzMBjEp0du5oq4+Fed
# DATA uIdy+3z8/JeYl+tD+Gp5MKTci2RKwFoGzEQuxTMpt4UAAP0ry7B0R1euKm9iRGENogrzhPzM1FgjLbO6Gj+HztrvpqmqNciANiUi
# DATA /aSURs/0joYJaBAvUBskjISk3KHp9XDlYJ4jRevRtR/KxDR6mZ6qj+dVTmzzVFZ4rkI8xCv8W3gDn+8PrqkQgPR+hLJKGweTN6Do
# DATA e/oqFGy3OJerj9yYcEHaqa+uvxfP05W5rmWXuJ5ZDvZMBWpxNKt8paZX75KOTiZIQ6B1ZFNelA0IBeqXWTejSzf/anSXtMrQHqXY
# DATA RVz80/YZXLcw41I7GnQBN35EWWJ0nqXKwkztrKJnntBamK6kikaWkmSghF2sLp0NfkPc+Z80M7ZyrEFWuSrk6oQ8c59efPn8VxGd
# DATA pLLXlA4mH9/VN5iDtpCsSsbRZVgxJcBjmBubxsFviy2n0rO7XWELhZd9LoJmbI7Wg43dB6t7a+/EL7LKnFgJFvlfLn7rZ0v9DDOl
# DATA Qjq9X1AKwXjGos68ruUxec4S9Ryza7aQF646VedD7QaynfhOP9mpiIozq3ez5zj5H4w0Oq7D5ux0Otn+BWHLgJ1oBELizBxFwV6f
# DATA p4jLlzDsZGqjvlEj+KuIksZXD8KQgSDCCDXsnejgjGJMR8PeYFKJtsUkQCBxtI2KlsVBdwKX7ECtrGyA6NRhCe83oo3ocDiCvGZK
# DATA 0dnptY8Hw2TSOwQV5mRI58uhTIt+KZN9ij2+ZULY51eDGtthpunr0rzII3/ybeaWCYdDH0q5wutTeNpXqYxNJi1buEp69mgZFde0
# DATA KBiAv/ve7l79QWt7de0HkDFFejaJi+D2w704a6TBvKnGHljDk2fb3gaDDhGAY6R//XZWSzj/szK2GseUTNjKt96gwupS6j2eODfg
# DATA zUmEfjn/kFwSFFynpOL9tJeISTi2wX88lVJqaZUDZtB7sov4iwUzx2Vl74RSIh4/6D3ZGJSsBJgVfAl5Fb0q0wMgMEBrgq8mpnIG
# DATA tIFg7eEd57q4iNNgQNHgpajd6fB+T6Yj0SuMBFEvFgPvAHoL304Ltz2bZKBuBR8l+l7AmHvuC00J5w8thNOKFs28A8QOT0WdohpW
# DATA dXrmVWsTEiLBqH8mY8nEFighhpjz1sGwc2bjamAhdeMM2CO6g05L4goWoFRaIQJTLMRrBKFZBkAMmRFTAioGlJSBCiyIxRJCLCLa
# DATA Qpy36fvdwfFEStxgzIJxu/6m+Lp+OwmN/jEapknEwDqsKT/BxUujPzMwPpuoTDgALZ4RbkMe5PmQKRphBUA0bY+7LUYLwN7waBkf
# DATA wQQlJogE8Z+7CEiMNx9soZhu2cVzDynv1tJNELCkeSt+e2vn7sb6en0zPs+h4pW3C5mNFHw079X3yNsWfyE1M+SLJTkizraH646t
# DATA AKYZzRv7woVDZHO0T+kIEhB8CvEiKLkptH8x1c82qzdKiw1VkxXWqbN5tT097qZ2VKIzpvSH3mxKeKfFbFxwwk+E2+HKNxdBlj6n
# DATA 2Dyin9OnpctPIxEcR/PO3xsKJX/B1i13ZIqCvRTtByKPc/Zse2v3RbvWR46sKMxgQi1I4Ohz7kYzk8S4PsKWVmGeFm/bG7cHyVF3
# DATA XK7D4Uaxgqx+47cFZVR6iWCOvYlWzS1F34NbS0GXQZWlDZJ7ZcTMOJ8GAiKtHp47CPvp9KWY6Y5hiLBQs0SEw/mZMF7oK+ACgXgn
# DATA GBfPuGQ73Uc9VC+cf9tbNkSY2NMXJE7cfIvtQ4qn/MukypXbd/6CiBJWLIDhoEPDvgna1Jya4/+hQw3ZlyaJ0VaskHyk+9XMT/Yr
# DATA lzobUomcxMKX5P0fgbxtNe63RNgmTXu2maug43SZ2roc3LIuB2C6e3vr4ea6ezn4RtWiVoe+Sx48SgEE28n0LSV9zy1xTmWpkfSY
# DATA LqFLctfRmIvOsCXkQYCHs+6Y5u/AE8IFSK0iHXNomXyveSilEAGNVxRUH5Kw8TyMBei8HLJ2ur/j18LssGXGFNzdWvtB3aRysz7L
# DATA YxQ9bkzl00QqoMhFpyTVMIS5joWqwWol0PUd0zGBFVX4T+toiMmCMMFqD/zhObkm0FGrBVJMqxXLrMfjBB05xP7Dz5XV8fEUYAy3
# DATA 8ReVaQsspC0hAx22WkXjTchP1mrzKwXt4ojOm9uoAWegYfwm7mfD0WRRuWxKy02wMvOkPTwZArJxjUCOUTzUTpMOsgHCpMugUzEV
# DATA ZYmEiWVlaEkzcxgyDjKzECnPi2+m/d5vH3T7Gb+jmS27CfAGTa8A1aYZvzN6b0YJxqXkTnAwK5fFf6C01D9BqCoept1pj22sSy66
# DATA 5C66+dafwF18Z0r5bsithPa2gq2GXCFAKzqpgmioYofC6jighTTzBr5F5g38KCaMP+Hq8GdcCf6Msy7R0cPtEgWZOJMAvO82xcFP
# DATA +Jlnmr/xrGY34lGnBelmQ7i6TedqgHeErhaxNXVdxQo6rMppy67M3GMZNWr8CXyIX3sdvTYhVHrSS7tVFRf+6uXfy7+Xfy//Xv69
# DATA /Hv59/Lv5d/Lv5d/L/9e/r38e9G//wuETSdaAHgPAA==
# END_REMNACUST_HELPERS_V1
REMNACUST_INSTALLER_PAYLOAD_V1
if [[ $EUID == 0 ]]; then
    bash "$directory/installer.sh" "$@"
else
    sudo bash "$directory/installer.sh" "$@"
fi
