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
HELPER_BUNDLE_SHA256='98a3d6ac41ac09e6521d47d4df76234523a0642a318a2246d4a04453f5682465'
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
# DATA H4sIAAAAAAAC/+y9a3MjyXUgqs/1K2oohQHMgGi8QbJFjTls9gwtNtkm2TMac2huoapAlhpAwSiAbKrNCNvavfdGeOP6F+x9xP0D
# DATA ste61not6S90/6M9r3xVFUj2yBrHrtW2hgAqK/PkyZPnnScP9nf3Dk/2vvf7/NeEf/1ul/7CP/dvq9lutfvqN/m9P+h1v+c3v/cd
# DATA /Ftmi2AOQ37v3+e/zw9f+TvPn+8dH/mf7x3uHe8c+C9ffXawv+sfMGV4X8bzLEmnfqfub/p/EkyXwfzWbzfbPc/bTWe38+TyauFX
# DATA d2v0m38cT6bBTXAd+z+8Wixm2daTJ5fJ4mo5bITp5MlcPf2Rt3cdz2/TaewnmT+L55NksYgjf5H6IXTqB9PIj5JsMU+Gy0XsQ9th
# DATA sEgm+DCJMy8d+YsreHGchPE0i/0oDZeTeLqo+9DcD6+C6WUyvfSTBfY+TRd+MB6nN3HU8Dxf/r2cx8FkOI497/Qq9gkNo1E8T/3P
# DATA 42k8D8b+y+UQuvcPZAjoKPBH8ziuE4TjeLTQw4/SuZelo8VNMI8J9HRxFc/918k0ynyA9Sadv87qfjaLw2SUhADMrR/FWXI55SlD
# DATA J8t57IVpCpiAeQK2bwBpMMcYBptMltNkcesnU/4hgBGh02m8wH79LJ4Denw1foMnJKBlCJs/SbOFXwLgbB6EC4SHIfTxqYLLA7gW
# DATA wWtofhPc+rfpck6zj9IJQpxdqZ4I2TFBRp00fP+zW4B6upgH2aLu4YvlKOXxkukinkaMh0ugrQC+x/nxvMJ4gEOkCqRMQnEAk0kv
# DATA 58FkfR06miDgiFMkASC6IIFW2J1ZJsQLdpIsMn8JOMwAcV9dxYD5GBcqeI294isacXV8hK/OYyCUORIYDCVA1pHMvNkcpgYYOHpg
# DATA 0vbiG1gXV8ECZ+5d4f5BjFoYt3YDb4ICfH5V8DO/ZJKEHiZ+MsIugZ6yq1pdDwFzCOPkGl9ezkPsMgKimgNxTf3LeEE7h170bmBB
# DATA 4Kv1KraxVl0PD68DIn2ALWTosJMp0OmNR3DKAsFGQDh1d6+n6Y3uN0qxzwx7BvzimjyLr+Mx7ouMX8Eh7qMpGGURhwumIGJOmceb
# DATA 6QbIdhEDS/KrrZofZLDoC9rLzMLSqTMdhrLarsFMYLk9hJB4jmIIN1dJeOVfAhIzAn8cXwI4xMoyYpjCy+rW0nnQ5xPakFEyunXG
# DATA g6nuwF6GjRMhgx3C9EaAQEBjBOQ2jZDckF6JViuaMhJGi5dMYOLXMTLBDEgqwo0F7RfxfBowA9VbBUeVtajjKsP3W0/Rw00CtDkD
# DATA 3hjhSMBPAaIJkP11kIwDYJe0b5h7RNbKpF4yDdP5LAX2hRvgRTC9tRsUaBX/dxUHc9j8sA0ALV4MHSznwSV8HTJq5nG2HC9w4hZn
# DATA hM6/AFYOE6rnOKLZ2wB5hOvpssiszgvI3QKSbv0RzIrXCec4TJeLhhYHK+QAyyrE8WtaEl7LBAYUHNNkxvGCACdccwdBCNsiw02B
# DATA bRTbRtKEYX2cEEA2joOMJVfm2VtzkVpdNT5AZmlO4wgfWC+WOUQ8hMhsCdSMmCQ0xWZaNhhMDZkhB08A01IKlmcfWe5fLBPAMz3j
# DATA pUOyQTadE1sACRJuEilmYrGjkQuIwu98OZ0KbucKMx5tC34FmAR3DrCcYhsgWaBkWYYlS8/iutVhXbxAmgGOeL0SpHnuri6bvbim
# DATA ggQG3rsPeNzlUz8dRzB1EdGgT8CaoCyA9vevJ1IWjZxd8S7h5iCYgsyRKQBXOplhOz9LJrBUc/8yDcYZYQSoIslgpgAZvA0Mw0BC
# DATA qpJGtMxBwfTygNUr+X4VZB4TLG5gZPOrXxRmqfYOvEYj4iouQfijqDLanJA3MKEwQUkAL2Us+oE3JgtiY8iFkLlCDxZ/VbuPsR6y
# DATA JjVKUffDTveOX5z4O4fP/N2jw2f7p/tHhyee12z4z4DTTrljaLZ2anH5NRb2tMRqdh01vwc3IPamdeQ1YMcZiPs4APi12FkfJyD+
# DATA x8GNiLdgNqP9mVMhPaVC4i6Fxc7iSYLoWIa4sSZB9lpAj0GxJdZuQ47MWI9IXJy2oOA74jUg5ugpyH1/L4ChpAmrv1EEW5pWO/PX
# DATA QOStQas1eSHO1gj1a7hqoAKAGFojFjtESRQlsMOXMH9UEtL5ZTBNfhYohJ+m/hoLROiCIWMkKWNgNAdBh+paFMxIlccvM5AdaiHw
# DATA HQ/lHTD07Ip4BDEgFh1KwBvRXBfsAsZZgggzR74w9eI3oBXTe8xALDlEwAEqZMcGAri1wdcEJg9k2zhBBo+vIPD8aW0YsHBao4Ht
# DATA VqQBrIUgxefQAn9ZE0TEiYALom2qR5SFtjqnvj1RZOSxIBiY7Cy4BOFcxHFEBEIKF5sdIKJYLIhw8mzM3aTLccRKK2o9EbD5cAEk
# DATA C1Ao7SWBr+NEaQuwMCNcCdJNhNSQymF/YguzPrAJ6n78JoxhkeM3cbhciA2Hu9pDhgYaFJKPqE8sfkHlvg5YKcb1einzRCIAlWS8
# DATA BLaoOYXncIoqTTY1MthmG6ArKwmvVR8RNcz7WT9EwYm6A6guYPCQVk5LhXbVNbAUlJUZ2A3jsawDYOg6zhM67k/c6Ug7M2sCxBHi
# DATA KQ4uHXtI9tirMhzSuVbl2SxA5SsWu4rMO2VMBqQ6Qp/zdHl5BfxfY1REMq83yAAfTLdpNopFYrMSK4Y0ww94YUmmR7mOuXv6YRSA
# DATA DAdcz8bBLbCKnRlOap7gMh2QlnyYgtkJLEOpD/GbBRIHzZesBlm4gMebIj8hfENHk2QK34DErhOSzt4oDhbafELVXo8Muzuwxjak
# DATA NqXxtYrvLWCBWLALjoKFqBc0bZCvczRMb0nuKI7jV4VYhS7sScgLidh7ouJEygJTbDUjFsk4pT6oX8OOlSBhSK/AUEI5lICo5WXx
# DATA lSPEsO39Edp91jqAHM3IKghg2Ix4Jk0SVbaApAus84yYsZEvgQe7dVlns5oxDguD5iQzF+ppEseLjMcP5/B0zgpOq+GfsBq3C5qQ
# DATA SPM1S7NbY+PbYUMs8NGuBs4GjycObycnBm9He5PSNkgWKIaOhj+NiWtj92ZXTdPpuqhlqtPAYrYniwAZVuTvK3SZly0U8j5kJpzQ
# DATA M7AJkzAJxl6meohQiWCtLMAtmV6CjEP1WRpk/jCNYB+lRbtFD5QpLZ1xgNjH7R4uUYETk22CSBiD9b0EUwl11lgMwIxsN9gXZP0E
# DATA kxTaWRYYTpr4qbAV1YVan5PbDNf3IBnOA2RkaywNhRMbpUH2phYZIks9LUupFZIQKH3pOBaKrwY1RJ28HSkUTGFRgB/I2gB3C18H
# DATA l8zYXwQ/BRTsApNKp9q1x3qk8CKjAsAA1NyzmtPeHtZYeQcqn7JexexUmQEaYPG3ASIL4+KWBzIDfZpFWOAXyYaWi4EDDUK3FTmU
# DATA FYSIMiBIfhiTB/EA1LzjreWgWBOiwa2WwqBvAC4hVNgY2BQ1M2A4gMxQveRVX4P5H4+RsU8jYB4ZrTGjBlRRkHIKB8o6FGMNV4Ab
# DATA e9UEyeC2hlKYJ8gM26UKsMmyOmsiOHwyjudMh2zfgZ5qXITcDvaQ2bK814ABLMx72CdubqHP3RRYQzZL2RPCDMZhJInbI5GUoGg8
# DATA 9vLG5TSOldORVPdFjBiGzToeC+mMGEozU2LONQKLzFprMHJopbZbhyfK5E7YBA45W5CnhHyj6RiapWjTaU3B8WwsQC2LmczVjlPd
# DATA VjIvv1kJpTyR8fpsOZ9hz4s0ZYVbHqBNa9w46AxVHjlFucp1YimZgFWgCEQmm9wuyLgnPfOyuykZWpjVcyTPNwFuirpfto6eFviW
# DATA +qCNMn+UjEmPytIQ5XjEm1VWkx+Ku1PQzv7FOL+12GsdgfAStHGY4XYaTNgv4o2T6Wvk2cuhRo3SBbTuv9KLL06PuqeE6BB99otk
# DATA grpHFCwC5SURw5RMWCaFEVioYCktbuJ4ykj2bBgsjz1gN3PQy9ujDKtE4w4FaTVfeVLnmYde13msNoEfLBcpACzTY8urOLIznMfD
# DATA 3QeJu03zHE87MbNgomfVbvifBRlwpJfa+EBjcQesP/bq+pcUK4hK1CUiRvVYqWzoR0AZU/D4vlS+UEQzhSRgBtcpmydKc2N6WiD5
# DATA eZYfAptP4oXyq6jx4zdo3ySopQagKaADg/zRy+k4mSTYh+snVjylaN2JCQrmCejqvB7K/4U2kbEVySyV7+Q/tcAh2ceeXumJfVlT
# DATA 8jOSQEFBBx+yRbIAm4A1b9N5fn4gpqfpDZjAl+z8nnuyJujnDRIOBGhHMe6L62DMUjkzKB3eutYfLO/XYFKiSoy2TZ3QIlo/G68O
# DATA UJmJIYAJi+EXVqS13Wo7jEDcjVEjCmQlVOiOILxBP5OEidCPACRDYRwFjSjoucHFR5NpCstSJBjmvhiivAquxU85YWPN1V3Behgv
# DATA M1iGMdsVABfxceUPpegLcjrgh8mY+S22M/5PZMbiGLLoVIVp0AN4S7jwFP1neYMBt6M26ci1gtxqnrBOJnKBMeyJ+UcMS68bUQZJ
# DATA m6uldoo7QOYWzZOp+pNlhkIOV8bGBGwIWqBhfBWMR3XZ3fQT+xoSdNOyNxBBqdM2prnR1AERV8mQXBiAdtowypBnLxiHzjzqUU8j
# DATA jszEgXIy8Ucn5JPn9bpKZix44M0Gxr4V1sSlAb0zuYfJPFxOUO9Hjd4JbyOFoIYuPs/YoVBiLjBv9Fb6/gkpiOIkdaPYT9HTQiKk
# DATA 1fSQsCiqAAjHwFsWzG8BvE4DOQhGwvD9Vxw0YuP7mLfqc0TNDsin9V0C+BrVR+jzgDbiYeosG4pOII4hymXQbCMt5lFDGo1i9gDA
# DATA cFfTdJxeovgACzKgEIPBj+X2ge3uj5ZjkN5johiY7KXsC2mPhg8oXa2WEjpf7b88shjGYg52P/QZgfHK4Z52038GKJgM4fXW5mYf
# DATA d5On/N/kYlXEoYg0RncQoyh0kABDohRXc9DBYd5YxA1cDlnnKGuAaMCpSjQQlousByD6YQKSIz+IgzFfjea7bhEOzdivorXHaGc2
# DATA CkrqPEyIVIQRlwhFIl6Uzai2gh6a35osANmpl4XjIJnQTChAvxBBReLLN2kKgGDH2W6bVGQDsgYOP8dT5KpkMAIrR1XbVmhJF6nz
# DATA NidumsyZxmC3VgSZMjONzcKSeeXYhLXrNnyzX79UySS77DAzUkdWNpdtoiYlErmSOQoMCxQdP004moaIg22SLCflrHmazcCsT5fZ
# DATA mHJdPMtNBb9IjAdpOkYvvKTE3OvMeuq9juMZrhZ6r3Gz8u/MWLTS56pJqPBMbz30kiiF5FpHXCKx0zGYNFdKtzCegQlUMBlF9wAg
# DATA +AuGYKGGHH0D9Cif2lMC45I2DhhqJn6wwscFrVLlqXb93HoZOQUCB6GEDKSoaSqfUfwYpNpLgqqDp7YA9kOBf9h9s1mKzG5u3ICS
# DATA ZMDhJVRtRzHqvz2bzF4oTU50YMmjKqE323tfUEpFt8i7vbRVnYhW6Lwk3hXl8rLpVTGG2NMKgVrUbhmtStAqlsDLSPIzjODa8ryg
# DATA Rkoq+/NQrIeAqFvLdVhKioRmQZKXiMcG6IDdPxhavMbckwgzCjxv+K3GoAwwE6YsMxV4D9iSmCmf2wpuvIFSgcXKI0+QQJ9JtoJ5
# DATA gEaOQiou1tqKrbEGEwtrrGfinJRWSswf2NpcW7SWP60YrZMYH/oCoY3PMXoYDWg+zbI4U0HZwES1rJdvQAaztxsD5byx6/Yuy4lu
# DATA zQM8QBShDJgtEVNd8QOC1BYGYlxJvhXZknVYlstgHo0xgo7aMnq3r3A7oMOcHIFxlDc8OAI/TXP2k403ZWUahewmuGXvoeVVATUf
# DATA TJIEiYvlq9WhpExRFlYWA7DMlYXFR+yUimr+viXsroLsnmAIYIZ4Duu8HJ7wVoZFniIuxA/kiJ78KLbnmMid7SA1gr9yBJa0HG3Q
# DATA XgIyUUhrJq2cPOTszNOy3dV5mDoYxwpPEhWL4hlm9U0XKnDtOok4wQe06ymHbkjRcRKUHMWEuLLbAwA2JH+7ilgqpwurBxOMdqAU
# DATA 0H7zOhp2aJJimPg6HS8nkgeSLVLMOsJnTnhQiW8r3Dv11oLLSyRbjKMmClKDIpr8InMyl5SYFsg95d5kVYoEI2eRAACOopMW+q9I
# DATA qqI3jGGzI0rEN2Ui7GKcssmB4aApmVZly0cRc/h/NSPjcQyDJafgmY2HHMaW+CYaaeS76ggop29LwkNQL0QIPoelKZWAriujxJWr
# DATA 5RazGs/IrQx4LCK+t1J8WQG2CWxDoJt1zHAjblbqr8oNlldBmJamsRGHwGJEEO7qsXIObhLlYJyAzCC9ioJrV7cZ6aoszRde1XiM
# DATA racldFmrS5JPME10xpxX7nxL3rBeEfjRcs5eLdUzd+aFwJfSCUfuiT7JW6rS6YjLcMYnC+J/szkG3s0cLekp62Z1n3g462AgPUHI
# DATA 437ARMPbOJiz49RqknmWD0ipdzOWN0TIYLwTJiy1j5077Fgg8EHoY0gFIwdi7Cm5K8JWpb1ZmJHYIeWdekapvc9byjLZXgROPmAo
# DATA RLtZ6fKrl6+3x4j1H73edRWHJN0Z5O4k5Ui7eGlgG2XpVBI5OLisxkI7xo4cJJlnPE1aKSWKwSxbk0onivkqakZlt5BGGKD+J4o/
# DATA 61RCoxZndK05e3kkP8JaGJfOECo7S7EMMKVVqZxbMgYz5bJhF2wahkFG+hKbfRiexpgAGu/4G2lJnvLWWmnaUTnILPP0ZtC2midP
# DATA h0pV6w9ZY1mxcYdi69CW5HUQNHN8g7zeoFEA+quXaPnTVmHKYJzXWMFjbBl/r5sgWb6gYquw7z+4VQkq5kcemFbYGy3n7GPjlWYX
# DATA rdZgRAX3LRvyQXrKWZMWWiiZgoO1BAGF7mYlbC8r0GN9JZl4khPH21NnYAoZV9mzwvuZeBSi2HhDbmse57cyc8psVEuSk+UttuQh
# DATA m7RogCRTLwRGaXlTQeaD/qUFuzWzLKAeb1Si7SjhwJq3YgMcOwr9jcnEBYU2o1SR8lfrQusIoXIF2idjbFvOzUQHVq5YuonoZkih
# DATA HIfNHLsMNY945S5Ykv9sFsfz9UW6jn85EUqnvils0lmAZMrWNQfHYkqxYDyVxIbL4mWur2yOydXMGUfE0GU5JHarE45pF4iDQyxU
# DATA a5tHcooAdXHi+0AkllvOAgs1cnTb266BRGISOEXtUyjfNEjyThAaeJfehkMd0I3c+EKBielEHHRQo5WDsm2NALEkJmXNZcsJK/PU
# DATA RBkUOtPHW+CZL5ozLAWZpGj7xLBn7KQRzDaxZZ5qDHIumIA0rHspEis8Bws2UsGczEgpFUHVgV8SnGPuzZyBIB8tGuCwyTH7DxPm
# DATA UBmH91CjTKayrzhZUE2LWUl+snUvSpfDxWg55vx844uHhUnH14zlUXDNKfakEQTEHJ/ncoi09qDFCmUrWUlGaF7U/TUHUU4msbe4
# DATA nZG+lnIGGRCXTqUB4gzHAW9+BbvvGvkqirqUM3xxfnCfJ0EbI6AzbybpJNfUAyN4qaDkJYrfoHObpBMR84w95AA4HWaRky8IGGbZ
# DATA aJWuFO05yNViWX2QOY7bbxFQ5o1nZDkK42iJGi2jCj2segAGdzmlrkmG4y8wnqTqkWeetACkMXL7sbMpluQ96xQPzcXz1vY5d4XN
# DATA 0H3iTfRZpcjYG8zKj5vApNIoqyNlhHGE7vI65gBcpXPJ0PZfx7eMXGZ1ielbsVZCsCTPkKnOOTPF0w9ZiQ9B5aM5ACL38UqO1tCh
# DATA smy1/hU74KG3xcuWmKoX54WJBN/ARl8iK1hOiYOKauqc3GCG5SkOiSfaUk7dg+XC4AMzAXbF8Lw4PYVCfcOYjGk3SoJ0M8RUDzyo
# DATA Bau3P3ICS9MCk7Qdl4rZi7WFg3Ggy85LGclhPDbBbNya7BhLGw/DJVpLmafDeiz6AjWUtQsld2Jk+xaxS0OXnrOWmNwh+cSWXNMq
# DATA mmQYzeLFEg+5Kr3SY6uVkjaqpY5CF8KMVEL4BlrszyTRdoXGx/N2vcEKqeSgG8a23enJabRVOwwPvC4X6miZ8QFrbwr5TbwET+yy
# DATA UMO1nqYcErV0O3h7QQdVOViCStytvbNyFCmHpFh7djBOqWs64cp2UXpEddIhy43joxc1Sd2xobcsnlUTL2aoBV6uC7XD7O6UYY2a
# DATA ISVhq6gKkfNyhi5ZzhKQuAjtV7NlNBbm1kT0iUGhqroQkldAjqbl5KFOUURo8yXwlIYvCnwUk1Pi5iqeFgI0yKTi8UinFKggX4R8
# DATA LOakIJJT5nicpaWpgQCW6yQdIzp4cssxp6whs16kIWb3jUQMm6yyIJynWWZ3RMkK9+wD5ggrV1lpveT0smOBpRuHT+HQy9pHoY7U
# DATA eeqYPuCNzipLdMHP5cuuTpb18qljYnfS6Mr6A/ZMvBBVQNBGbhBgQBPIMaKI5RSDCxSIRiegpAKI9QS4GjT8HRPXOI3ZYblm/WZC
# DATA BXjoaR7b6SdI3ZInXHAf6ojL8FblpPAJAj7SRrl205gPuMxjJexMYKrhlQMhJ8ckdiNRGpVCwFEkFUAg1RG4AGdP8FEuzJViextU
# DATA ZT46Yidp204lJy/BU4KUQzbsZyuc78G8LjKkg1LYPfYqq+xsO3tURzPZ/YZPZO+R+m4iM55i5Kk6n8t9c9CnBAuqIsAlKiKctO8V
# DATA UiUwgYwFj5p2+QxWpIawK6ksSQQnEcgBdT54AWxzkkriSPkgKsYbLOQ4DrI3ctFgkJuR5pHDv7qCRgR1yq9l8lUlEpPeCBjwHhpt
# DATA YDmhNc4Wx42aYC7DuVEzSXLkJPFWgI8cQphhXeKr4uEgG8mN9riZZxSGU6UJyONamgVhRqPspQUuIZ29UKlfquRFiueGFLe1iZsP
# DATA mUgSGOZ0AJwl4Ok1pMx4UZWNCDIQXdExX0o2o4VTfdfuZRJuug494sDCM0nKIctRJSJgzAjjSHQoJFFKg/YrqRTesnB/5rd6xDxb
# DATA /fzYT1GfREf/sT5GSabJ/FoLKnNQxXIBc/hKp32AhUboAWrXrv1MK/wm326ufICFeKUn8UoV0WQ0c4gLdYuADelkwRCHNdziOsML
# DATA 6EHbVI6EhRW7TKbaaDWUCZ2Yk6P8rMyEIZtNwz/E86Pz18QvPQsbN3QELbO8fNqpwgAEuoQJgx/VYAFkMeUsGjspSPzhwip/BNV/
# DATA CSb8gYPf6dzCuLa1FZA8QFzDBLkxIw0DGEhEuYyxOZgkOB3O0BMzgtz1E6AhfMoj101TNg9FnyNcZDzeyKYgDApPpk6qmIGcsgNs
# DATA 0IOFZxB862Y3II/NnOn5VXUqNLdUwBNrvJO4Ig15DPAowXIiYpfAsLTtnBqJGgPl85k2IvU4Caa0T30oFhSblPKvPRZOpROWrHbm
# DATA T7lUrHyGBUladCSARoYcaU0c4p5OZSSlBGcsewptfRVx0VmjxrWtRKKbxhZRHpuYKEomJ5wizjZKINu8LN3GEqsrM7cCNu2Uigg6
# DATA Y3EihtWKfGTUx3RGCjWKQv0nDZ+nO/StDkkfKCtCwEcxnHxeW2Gz5HaZSDBk6M7cClXbpz6talVuvJpStkqgRjuLsq+zJWyxa0lY
# DATA WQW/8ScQsKyapiVul1W6PM3WI5WaZLpOJ9MpWfbRmzqlUAACCP/iACiQrVvbgDeDvE6GnhATRutCoievEHRwlFvRyncKCUjW3knz
# DATA u6mulCBJtZaQqjkYaiX7KD1Jl8ZADrdQKrNR2596bK0jedqRBpmsWPwgCgDajQaZE8mU/QYmC4LOTekzDqY+UG7N5LgxjY9iLQPV
# DATA V1NQMbUN7VdUKGEewJiskw5sjOvRPBmNq6Vdp4lYhJQX5p4HWgj4sV1eyS7hoXa6HeMnFrKw6owUj+7E7AdB91MAz2ZXDrtqoYPi
# DATA CyslilRtzOjjMmBkJJeqdAvRW+eeLtXGcU3LlZxX2Hzy45AXgA3VmqeVRg7SiueWnF5gWIxL9T7nDBDY7KNk6qLQPYhizqsivQZ8
# DATA xL1ucoykc086x8JFtK1x44wkVshtDTqACVFxAksnIc8vlinjQ639ph+RljJayDrQCQIhzxdghaaEc+fIzKNQ6FkotGZUmJB6g+aR
# DATA xJk1E+/hmUhFp4S1gVEyx/yPZBJrw8EINOEw0PVKelFnPlnDrBmby8uDa1Llw6WE/EyvGrsdG7ue5EsAODNt4jJQ6H4zfAGfFXaX
# DATA 62zRjjezHxFfenuhc1bqRKDGRBaURoRKg9AD0DRxLsV9zHLWhob6Ip+ZHjuSVIaFvdDW+tetI1r+X4CuRBZkqutWYOUgp1yhivwb
# DATA DdDJxUX9xfM2G+Sdm9ExG8xrFFVTAntf8NkrJ8Vf5Q7aYYsg5BIOuTNRIBg57UMBiZYBnkazk0SsM3o70xC4ZcAJybp+RzHljjzt
# DATA pA5LfCBQoSeASWXHPxCI9iywBB4sIkSsXVOGMu4DjSPreDEqExTFdMrg2Gm2yJ95L7qJtmVyg7Onc4cFYzknzBYfF4Cxdr0wcTlV
# DATA VrIIbu0udJjpmi98RI6RXDgGycQmeoSIKYODwo7n8jeU7Ipa8Y6SdtJAFOdn6Q3QMhYMBSJTqSXwCpVI0vxmxbkgN9rhyFPFnTJL
# DATA lS3aiNpoqMtR0brWD9gXLCvChUdozGzJIQLStRykuvsAXcJSRAVDBuqIDp8dTAhjw1v3NI6lL5oqVztTfw19bGgemajMGmv2dpxG
# DATA R4J4FD5MyGWX7LJQrG6ZyCpulDHZWDHnm4IxqNpQfhcrGsU+JvH8kmnGrjlFXG3VRuWsaM7gVXlQU784O0np5tANIRoEhT1XZL3W
# DATA AtuMg3M+MDVVN8BsGdychourXHqOgXD4+7aCh9jiiE76seOEAo9gLQBrjtgQWI4jjzxlRr3CUGWSLin1njUsUJXHS4RLTtPlzwqs
# DATA DJ/ZU9DEugImVGC8/HNKYl/kqo3K4TQt3uPRCBOcckqy2NPIcUoMpUxFw+Q4nI5H5g6Mo5CnU9mr1GanYIGYfp49vtmtWA94nt4G
# DATA Y4lfpVZ6Gp81MrB4Dx5cN3qFnjHWQMDdjSldTK1uAi2Fe9b5uB6vPmVv0ncKxuDBxyW6QTCodalMdc9Sy6WxYdSRiVDUWRoBS+Es
# DATA lrrJFKSqx8GYNyJiZq49V3ZpMhzHpCHR2YlWq+G/pLEzVfRsyh7CdL6mkmByCiLuJu1tpTz4soMwrmC2SqM51UvUYxiJDl2xsPFk
# DATA py0zUxnPJP+rhAEBE/ahDbUu/yanJpx2pjSLjXCJHSFfc372QNjEkVUdYmw7l3XHdZM+NMY4FhasFLUG1gVFJyv16te6kg9Yvo0C
# DATA ddZak3INqtsUVVt9XNkrJhWP8mRBjj8+wyvBqjxK6h56XUT9U5FinupKkCgcRGWocqqR2vVlh05Lxua97NluU5qQKS5Sl2VMx2um
# DATA 7JhJc1BOUk+WKFOnsumAFRXfQaSxSy6jJjqV1HEHUBDAkZl7fAjRwGwpXQF5LvSxeKy6Nx9HWN9Jc5t1ruDiGNYWw3dJcAUFokLh
# DATA cakFyo/ClZQNzhnhtLt5a5siJFwt4R41hEeXaa8iC3RTqVOKmCPNrIPqRCsRRb6lNXeKzB6mt8oF4kHTWHxPHApPFuxbkzNUGKhP
# DATA xVDhAqeUCUQlHsiKpVBmVRc+m6qeC5ov1Uo37/B41/E04MOHVKZ8KR57bmFXPqwhk0n9NVrlNUndzjlGONGANQpdnlHqg3Om94rZ
# DATA FualCMM+ak39FrONcuoqFvYAmOm825j17WkBUD6RtTI91FYRVOkCN22X3PmerpBNtaExd1Gd3I0ePIKj88QDz5Ts1YPkjgdowUwR
# DATA f7e4LzsSvIUOcaLj00o/VYehVswV5oAexdQkJptkUQzSXbKREWOdSrZHKDVEUGSV+abTHS45sDGcZLavRVfQqnb0CHWbF3mP4EXF
# DATA sD6F9COhE9oSY9tE0vaPSa3Hqns/zhOLKp+n/S8SHdHlYqSyKIoEZernSMuXyhxW0rBXcF1LwU3WuZRnhQHjQ3Jl5wg9902WO9o4
# DATA tVMvEjy6CAKGk6hZU1GBS086MGfMxL+CuiuTwziJr2OTFEF7DgtQz7NlwIlRrCbDJKexU6ITherYTW3DABQvM/M167S6bQqTpYZZ
# DATA nEtlW0ELsXnrBSOZjlpT9K+MB5E6YOfnxpmYqmUlXbRapovdqHxbDZsSFZ4OVOBcVc052zIq2M7TEhqhBHwGH6WB46JmQhbnDhaL
# DATA MmdB3CFY3SNHN8WT9fF7UlF38miBgdawLsY8IWGSzm/pBGhZoTaOvnHJOZiblcnDmdl1XYcky5srrEtnpsSUqQjAGoExbHKpQlpn
# DATA MelAbkroaqvDqnRkSrzmDWLx2JDKaoxeFEmGOHVoz0pqlAifJzGkIeqNkshpjvyRP0zdu8AAmgQQEoCz4HZCOUepCRfICE7dBCmZ
# DATA onyoUqrulhPjhaXkKsXZ4+X7Zp2sropoazZtnKvMRZQ/rrA3lHO1Tsd9bPLJM3uqkFnkCe6pNYed6URWSaWpch5bEssNEGKdp5mq
# DATA DVxjwYFBBoCDjv9xouU0Khtab1DJM89E6VDHkTPFDynmWrJ9JVCCsMXkEYi4KoEQqGFqnj5k6eIE69oL3daNX7294b8I5rBa7WZz
# DATA wNk+V7q0qeXc0+ckqLDZfKljd2I8W8kzZA5jGmJC9QHFmDQ3XYy0S8apZi3pI8DXtGI8jN38Re1Yt+OXappUaqnVbviHqX+yBO2C
# DATA GsJaH1FlsYr/nK/5YK0tV3eOnRGRVMzyq8oepLJqS6pYwqEKS2c0gNZUNhmmMERJqFPi1RBlwbRbVWkNkIhCFsfVPqDV7+owAnp8
# DATA bBbjCvYslQP86gBXlkyW40UwjblQDmfMFSpFOQ4AVc5DnctCnwRN3bwmYqXgebcdPQIgcPeACnbknUKKGyJqyVFnotzq/BpF0UnD
# DATA BQsey34oy40UH32QUes51m6Ft4C1TCxR7+USIuV8iFzNxD4/jbZhSlpf6lye4GBJm9wUShjNcftyjqTKGHMPbZkaO61OA+/4SmF+
# DATA h6Jj75tK408x19ponauvUfm2OXqCd5OG6GmkEHUUToxwGoNVNZytW32TjqfLaVjV7+c0wbE5i1oslk7ZfzSkjOTpM5lkq1nl12t0
# DATA ooMe8kVeVvxmVTFNLcDUPFi5U55u59qR0mOmDx+TNhYUqXu6kLU+BB+AjNLlu+RUaaCLWuhT3HJ9kRRqKQWGGbFdx3b1uXeJvtoH
# DATA 2/XFG5518caKK1JUQpF1HVHkaN6c8aE8DtrX8G0JUhs6+YI009ciLbFMSSFGpjQl5x4OyWMuvWdk1Q0/fMaQzQbPFEUxZXDt6he5
# DATA myzkyFR5jjplf9jnN5zyH5QTps9VFgu2qMRrM1d96IKKFujiLaSh07lfO3dK7alHoAB5Uhd5EqwQvPylc9GV43DDuaI8BXKTQgfP
# DATA wZKL5KxYYMquzaUvuazLutlG/HiPuXuJ2TnGBhFl8JdqOgIK7O48QgD6D6RKIRaOmiXzRB/HlvRVc0kRYhaB5axSfCHCY0N4jZUn
# DATA N7TQEECzoGlMRGcD+Taf6pClojBAD5eBJd0U6WIJ80fyUC2mS6ymqNMFPX2OQNJ/lbGh88X5BffIXjnCvBzC1mT344EX409nrUlU
# DATA r4XZbwQNZ88Te7J8iCuuDBKXjkrGU4B6GtC5qkznQOA7Fy4t8jTkGRoqJlVqy5DRdWvdrcTDK4PiQXIyGYjhVapCYKovcnNqML0y
# DATA MC1SZ13SBrOwmEA7b275Pj54Eqm77kZLLNbk5e+Se3gvYE9ybKOui6m8ua1k4rpzEwjdcL1BmZ1GZEWClJrFeKHe1RvKw2TUlwNa
# DATA WqXg65kgYi/FP2fn3FJNKMne9uwzH1apdhCo9huWeppT0vGUuiTEpyU5U6SPyt10SvrTpNRFk0TioDM75Insr9fQhwOYpL6S4wHI
# DATA 9L7YO97z90/8wyP/q53j453D06/950fHPjzwXx4ffX6886Lunx7R972fnO4dnvov945f7J+e7j3zP/va23n58mB/d+ezgz3/YOcr
# DATA vBfqJ7t7L0/9r77YO/SPsPuv9k/2/JPTHXxh/9D/6nj/dP/wc+pw9+jl18f7n39x6n1xdPBs75iu33oCo9OL/sud49P9vROE48v9
# DATA Z3s2TP7azgmAveZ/tX/6xdGrUw28d/QcOvna//H+4bO6v7dPHe395OXx3skJAAB9778AiPfg4f7h7sGrZwBL3f8Mejg8OvUP9mFm
# DATA 0Oz0qI6oUW1V7wgM9P9i73j3C/i689n+wT7gC+8Me75/eghDEO52GPLdVwc7x97LV8cvj072UJgiCqETQPjx/smPfZiBIPZPX+3o
# DATA jgC70MeLncPdPRzLmrMHy4TT9b8+eoXSAuZ98MxBCiJqz3+293xv93T/y706toRhTl692BN8n5xCp97OwYF/uLcL8O4cf+2f7B1/
# DATA ub9LeDjee7mzf4xY2j06PsZejg6RhPoNPnqgA2oHKt8d2cUhUs/el0gbrw4PEAvHe3/6CuaJFOK7FIJ973x+vEdItujB+2ofgMKV
# DATA 00ThM1HU6RV4YIjiayCvI//F0bP957gkQjS7R4df7n194tkYARwbct357AiR8hkAsk/wAASIIVyzZzsvdj7fO7GoAsf05NLjun/y
# DATA cm93Hz/Ac6BFWPwDRtPhCcwVlxV+kE78HVhf7AEJk9fQewWbAInvUBENjI2/2cBWzdhFgvQPjk6Q+rxnO6c7PkEMfz/bw9bHe4eA
# DATA KNpfO7u7r45hr2ELfAOgOXkFu2//kFcD50vbe//4mac2GNHs8539g1fHeaLDkY8AhdglEZ+1EtzipFb3cPH9/ecw1O4Xsmy+s42/
# DATA 9r+ApfhsD5rtPPtyn7aijANA7gtOYHbUg+ARKW/QYAMSL//Q1HdSOKJkpFbksDp9EgqbjR0SNkc2dOEWztMWJ8QwFu1nnGJBCz68
# DATA xFWVJTdeOC8fkOMEcw+Vw/iGraAlmXtk3LB2LD0FN+rwENYpHad85hcPN72h2yAyD/2mwywdY5UEKhrNygeq3Ml1MrZgL/HLOWav
# DATA SkZ2zoSZwyguIsyx9ixXiEynRGBVBxDzbmFbID9aztIbFL/ga6l2CAOc+XeqTh18jVLsENRR6T/T4Ue5mkhujpzZdzBwJW26cUrC
# DATA awLkJR1azUAUpxK8W2a5Q8J1CatlCy4mhRmeVxSO0ZnCElJNFp57JS0rObG6l5wvxrCuXbZun9bBycycRTiVVMI6ZtwH4ks2eqk6
# DATA Faf1epU6uk8mURaMcGIIr357oi8WXcgRHMo4s05f8KUzGK9UNdjHtx4pU+IMt4o/uvWWqSfqIrsiZxAp1aqIHtk4a6G5unLMRixe
# DATA eThLybfBTipV8Gi01EVtcTYj1DYBJz9ERNK7qlyeNfdKRifJpNvhPIlHGHgLdO0oia00fpS7aP6HWNzvR77/Q3o9Vacwf4QmXpKp
# DATA 7gkOe4G39C3TzrImC9+5ldlLFuXB58doukH2eEW8rkySgsFv8m3mXtU9KlwrWiiN4rzN9PRNW1cYiFKHtJTZCdsHVo7NdaVoIf9X
# DATA ytZT+35i7kc5yQ27GXl5fQlwuUpd8o26dBLHjzN+5A57ujcdTV2VFWhTrk5vdxMtH+zbc+q/GSyyMQcUjVkxsf/Dq8Vilm09eXJz
# DATA c9O4nC4b6fzyicoEevIjOsKXkSHgVKDBWi/MHSlIwteSU8F+dAnP0ymW9MILToIZJjXB3HR+hlWPMQzMRYsMKd92fI+b0tN3Ot4a
# DATA RHEpb/e6+WShpCPLEF06hm/15uxMVfG+3As+tykP+oiHKtTBVI53zJh7ndhVrSoUB/6ausqLXGZ8Ti4OokzDwDFGYOLXsaejYJFO
# DATA EOcreLig/G1mecOlvKcUmKObnrQpR5KXFAy1E4bxYiFZT+a8rrqA6SnRgD5+0FGGpQ6w5ovMfZ1DOqKRMBUD4tJbzCwRT7a5KUHd
# DATA 7xfPa5RVh7YfbE2+fo0ikFgNiquhKW5odKE1k05hXe1u3QjyXOc2uPSJRO9cL8maDP4gFqfeR3QDNGDCe3A3fO8P//4n+Qc2yP7u
# DATA XmMS/R7HaMK/frdLf+Ff/m+r22mpz/L7oN0dfM9vfhcIWKJyBUP+O13/7/s7C+fydH0Uy/OO48k0wFiQnNDmo85cRJTdoeN0sQDe
# DATA i9nc03gs58AilNOU7UY+cOrlhrTLaSQ1roiXrHcazXUMYz41Z12UlsyX5lLJCVZh5MoOudmyQYGLn8xZXL3WlbNQVC1nkqr2AoZo
# DATA N5ra2yen1LB/fh/GRtUUlMEFXQZk+khvpmCZ7+4doqLyGShsmIOdjsPj012lfhNKVJn78NaU5FNAcxANYDY5LV+dPn958FSCIJQV
# DATA CZIfEPdkqu7AvJyLK/kUk1DWOQlFj4JmG90koa6mort8ENNq0UD2vFLzZ0C3fMWsL0FzWA4bgMQnc7UmT4ZB+Bo6r9/fChYSE3of
# DATA ajalwqIlTX5yenDyBJdrHdEhsRg830O3YpJzF0vwM9nIoZt7R7LfXad3qxuNZqNZU6hWBNYA+yoz9EWLurtnlV9wSI5pIEbT5d/J
# DATA /sd7KTGBqhH+NPu34f/tZm8wcPl/q9lu9/7A/7+Lf08+9o+XVBJQFTcHq5JTKIg1gb1HtWSP+AJKXf/jKgATN8Oiv+i7CvF4Fx0w
# DATA ANb68ROvgn4ZPpdVeUoJyQt/lPnbSk+uVpBVbI2ySk09Due3M9A+8034Z9Psrf9ynmSTYHfM9Vn4m39nv/gETOUnoMYSP7oAqx4L
# DATA 5z354xk1fRLSm6bHaAjvVqs1f/tH/lvPh3+Y3Muf8B+3khvSoekhRe6qPPCnDe5Vws6fNrj3Txtg3iSLaqVRqZ01z/1PP/WbNf9H
# DATA 2/7A/9TqGv8FUTADy2OL3GDVR85BXlqfXVZqDYbk5WWt6vYswIvr8GSBaWtblCIMNkEjnl430MP82c7J3sWr4wMsjvFmy2/X7+nj
# DATA FCyNdLl4gZf2ZVt+q3kB2xUMDRCPuUcdfuT0dVeH1QOzJp4EPFsYtboKnFoji9HqexmgAdYAA6pa4XcrNURnhd19Ff+uZka587eI
# DATA /dNN7E/1z+LQnJIb0hBPVda0xi3vwM5egJJhkIhm9Q29tjefp/Nq5ZkwSzmVN1YlcrEaA17LSFvn1rfnUVG9e3e1KtIcFUjevYrD
# DATA 19Sp5CtnPIT/9s578oSVEyWyOAAe+Sd/emAq84FxTwUmAs4lpaMglOPMlXJ0bRPoTIVYWW2Bl9I56E9HVHCPHJhgzmMt4wQvwqHS
# DATA zry3SSCa+vJPsS88HRPh/bW+XKnlTxJRWTjTitOgwS6Xq210oZSG7DYzzAv1Jm4qRnql3Wz3m5utVrvZAfK5iOfBRTBGu/5C51Re
# DATA UCn5ypa1TgILITVbTrb8Smuz2YmC4UY7GHVG7Va/3Wk3u52N3qA56PSa7Y3+aDBotTbCjX443Bh2oo1W3Azbm71gMwri5mBYMTSl
# DATA Ts6q3oG4zxyyrnTDaNAeRaN4EMW9Jrwe9KLNuB+GQau90Q432v2NURj0h8Fgc9DdCJtDgKjXacabg04Y9aJBxd0mlXAU9HqDsD8c
# DATA bo7ibjQKNzfbUdCJBhutVmvUGgStzajfikYdnEx7tNHp9AZtmM3GqB20g6Bn9XfOH+/q3p1idxnf2r6NRxOWMTK9Pzk5OmxkxB6A
# DATA eqv0e92vXtT9a2KKi9tZjGUz/O3tbb8yRLJcVICPXTcWKXMVYJ5b0FgNgfRjD8A8vBGS9/4LeAhb+Spo9/rAvLjea5Wh4rFrtUaU
# DATA XMYZ7Pir+A1uIFWeWd27F0cHMWiBmYJ1FixwwLPzugqgA0Xd1YREkpHPDf0/+iM9GYYNJ8TVdCv48KOdOeiojSSjvwINPZAOqKTF
# DATA NMQegBfIs8+W6C+Ct/iDmoRDoAjUWQ7RCHXtHEC9IpQIHDXDt9CjU2WUYvFSTAumNg0sya2HKcXJGTQBbJw1Gg0cpu7zdwZEM7x4
# DATA nMWPAo7H4teEm/JrT707a3XGoBoorBncOyj/CFHOw1T8v/xL/yP6uUERjuwrUPWrlTew7VtbFZiaDEVNeHDGxvAWy+ds+4J5NBeq
# DATA 0g8aQtU+mAEVZNT9rsKnQeN2jh4nQajpse6Ix52XLy9O9naP9041nRJw69ANTmD9ulXRtOqMEyYzdOznhnoW8+/JdbUSxNk6jLh+
# DATA GU4qtDp1nlUDLJuAqA8Ea6tdU93SiyATFztgtZwGl9Vc61a77rc3au4aCX4w/StYVM+kE5lKrgN8ua7GoWJF1dp5zWzxynIx2kBs
# DATA 3nlBdjsNdc10P5sGs+wqXVQVq1SLz7ignY2rBZYbRnSGjR/8xTKe3x4HN6+mGPaqrp3sHeztnnLLCwrqPD8+emF7Ki9Y9jeks68o
# DATA q4Xb85NtpRCsOQvBRRK3SYifgA7B7zcmway6IN7WMIMq5FnbboZ3mQPtnp1VgmiSTGGpiAIu+BvusIo2Si9gdTCHLtOtSh6dn9uM
# DATA AbcHgdiAbVbF0UBbJK6S+7V1XqtZ+ojRH6oVgHQ0lkuMMYYd3grKjeph8IEOAyNv8R+52UGmVZII4YaFnC8ulkv+hg8REvy8mKc/
# DATA DaYXqqQy/nSNoWfdGD7qh+dGBhGqcICyTtULF8hm8Id5Oo7tt3F2yeUFbEsqFweK4xLPKBcxK094xjYJWBLB/jmZDjESB1vJpo8i
# DATA CZyFwRTjNHRHSBKPo+zc4sQxnmsGpkt4dXg+vy0Lsu3rXljoMP2AELXJCYQof634n5gXnua6VPLbUIhuCpqxNdCW1YThwOcCEaPr
# DATA qUOJH1HXMAn6loOY6KSyiggpMQ5rJ3Krpzpz+KmQn4HfnI65hyVUhCWEeFHj9H6ewG1KmcIPWpStYPb49g/a/tExZq98hmHKCPnc
# DATA xSzNKH2PCJK5SJ3fqeWRr8ba1nrhpw1DIeefamBAtDG14Cc9ZWI8IelEDWtqNWC4eG0YP/oItgqx6OgiWCBMLD3o23lDFSmohrWa
# DATA u3wydAPT+aUnMzD9GOCPgT0yrS309NC6aiVDMID2hUOlBUwlEa6vO35x5kJbyBmQOPkT7gP4k+8xo6BpjP2iXqO27BnWK4TvMv3z
# DATA 2nn+RZjYvfLnPwix/eCtGsKsU2Wt8kn4Cfy31vhpCtpNpV6p3TEprv3gLRHJ3dp/KMxeTChkOoptfHa7H1lcKMdmEPnAVhDUWs5D
# DATA ULIZc1yxkn9F72hXoYXeG/zqpw3hfzAaamHmiX7QAKvvEpTAFZQhY1M1n2mq2Glm668l05RmMtX8kGXT0FORRiCwLxFki38Th7Me
# DATA P0jNGORdcoQ61iDBi2XA0/jWWEEUOWMV37jzVn+zUCEbCbWLMtnqSNOatcEpRSu9qeF/zvgn1NNZ+bZ+y0HGFHkm2hy2S6Jzo+EX
# DATA KZ+6Oq/lujG0XNaVSEVUyPeUZCx0fBaW+Jhc+i5RnFApYpCoCUov9KWhyydvAQnkziDORO7ylpnh4LhDhZPUtZOTJ71lTf7OZb2l
# DATA wqDmqBGk4rOtUKZAqB6s9xs8fK2MH8hqolVHJhV3XLZ/hNgobw35j14PW+SUbzvxfI6j5yzJjNCzoWSkwMwRGETA+dPVm1h3po07
# DATA PJdb/oI0yCHK9MAypXrGBi7Zf+fksDCWpkWtGjr4D75xXrZzS36jjcfYe5gjiozEoIpGeV5SwufKFv8k3Ypg8Sv5zXaXo9i7cgM8
# DATA Z49hiLZqG+DKpg3ml9dnbd4/AG0MZsPl1aJS1FontmvuQR1NtyaJDjakeMpw30wpE+4CS35wJasLDDjCdxGhF+zQvjAjrlWKwtS4
# DATA JtHJUyo/E7yKEMtT6Y7Ktg22ariA1Iyq6hWJn3UU6r3hzvNpofOPnvz5WbD+s531P2uub16cf/KDJw1MViUDj6UsdWMhZRUl4eFF
# DATA zLBaWP7VvGwyI45guPO3/e6dGpCGUatQWz0I39hiPLihcaACdRLYZTgRb5sJUUhQwqD+iXofad383sj+Ylwp61H5c0ZZI34Di52d
# DATA AEGzCwp4PPyKZXueg7Zh/Z43YCybawRdUZefFtwX0BPVNK8++Wb+zfTJJWy6bwqoVSxTHL6qNwDljD7UYQj8n9WZdDXHzs5Z1HEJ
# DATA rEf6P6V1zvOJszw7L1l3DZsxB/KLvkoSYCWeqRHVIEiObqbVMrd8nUkApl329AwfnpcugwaTx0LKLwGYHjZyvnveJ/yo4Hn/kMm6
# DATA 8Rub7pdTBsu+MUKTqCF9/5PSPslD/9RHfKAx5OwYByok/ac6TOI2rGp0nLXOccYVUqVFPS2IgaIaSQqdXpTGbAk0VbJf70o0Hmbn
# DATA 2meXsyGtTpWwU9IjW0TpctHAwvjA+79E3kGHqy3uXGQlGU/Y6tYIO8SQu/nKh9JRNy2y6F6vODIviyt7pbBT03VkXeloEojIYykH
# DATA 7EPjcSCwRLLqOqzbHHaZBfMsruY5XBO9ZMSvLOTkQNLO1ofQ91KrJeScqcuFnuRywjRxDCDyVdFkS1JqjNK6dTJAYeq8t3KiRF9l
# DATA x35iVkQaFFatxhTfRF2TUJGO4wb9JA+syIoVHP3UN6tPJCWhVqYqerMxwQzXyxidBivaSlhWR1SNX79ukSzT6K06Nqx9quIyxhIt
# DATA VpoDVqPBsjQNdHbpoMGbZLGLqVzbfuspaJMNKfov2QWoQ2HGLsfTq7i4//b5PzEmJGPs+GIc3CLZzG6/2/yfbrvX6uXyf9qtZucP
# DATA +T/fSf7nR0+W2fzJMJk+iafX/ux2cZVOO97a2toLvpHO53K0hk74JH5mGTSkEKqDImTU4L55loavsXYS7MkGdOepMqLzS2J66jsm
# DATA s6vPo+kEeYX6+tMMb9Hmz2nGJU1wrHEyVEVJX8JX1WSu+8xuM/URKy+oz+hc9Dx4SDFR0CaAHy6Q2QIXrGJP1YsL5IEXF6gn0tXa
# DATA wL4AWtTManoYvPNjIhVW7DxEY8T4em6TSYBZk5S4msUXyJw8z4tirKM7m8WRimCDVYu5VDe1LWW1JZliiaoNQCmPLSsQQcf3gB1y
# DATA 4BfEdhV/hB5rta1z7EoFu331O10tasVdce30S6Szg+giNk+tVoM0Bp5ZhOlM5ob6kDU1viId7bREYrrnq3vGilTFnt+C7Nry7+me
# DATA vCzOGA38llVrju3M0+KFUGuDNJFV2SNZWBAdREJybURxPMMP0rqmY0bqDrREmeeSuMQ/Y2DwLUgFGh1AMtOTBmcV2INEghV0RMk8
# DATA Sx7a0wb0mSdUQESAoAU8O3es5Wt0bcVWKwaQf0b4zs4tsEpWhxrK8pCo5F+4G4z0A+Vwmsg0qmwVlFZufVbhbCR7lvkn1hSdGZBu
# DATA DvBXxQlO0dYsBtG8yCo52L/vnwgu6AZ7rPIlZw452SLjgsCYUUSMJXsqmdVRHI6DuVXGYRiP05tGwZWrskIcbLIXpIDI+0mdcFnR
# DATA a0iPtkotEN7mlTyVOD/nkTei8tLpcvYYzDkTs8iYOlhFwf8as/u2MzNEbW86Q9PlED9E2JUoxiVlgC0ijzBHfX6RzhbStzsRRcd2
# DATA s/Mz1VkJwa9omJ+o4/UT1gV6N4gmUFrVvBLy0orYqUJnJIOxs8qMlnt9HfRR/vAXyyQGg0gyVWuKFVMGX5QVmfq5DQaK5sY4DSLk
# DATA mCWjAV7xaAKM9DF0BsKTAdbbMKqy11byicku4VxBDGrh3tw+TKexTGskxfCppZyIl9cMnOMANilPXx7yeu0SsQsZ0C8H1LJCYvDt
# DATA nU0QLgh8HIYa84sw1QZPsiFSoyFNmeu5r2/lnUrkZTTWGjIcdGg+boQGnhQEveoiSua4gJVaMYrif/zIviR+yMFD6kwlLNfL+z2b
# DATA YNFj7pcPbPJrcjR3ScXO85h/gb+LUDk/t/EcTCW7Tmkl7NNbpZbwU9FLHPZESMztQCHR07kgW74/B6tNyXw0pS+UVK6iVlbXt5py
# DATA IvN2a6Mp/UZgmtNBoW2u4zVJYY+g6ltFmKQ9tby5ojP5+UY/1F1Y3MfZqQzBqj0Km4iAc/cqERXVDEW95EM3JLE/gCGvJMDPqEFK
# DATA x0TV+J3H52Mz43E1FErASgP2zjpeTqfkwWIrekWrL+JgvLiyf8EmS9yRKJ4O6XKfyhW1upUVD4m+BKrS9ZaHeTL7FkBQSsJUjf/Q
# DATA 8MN5HLw2OeO4+NkYFMRqWxh3gGVhv0SKFXfJ7s7h0eH+7s7BxcHO10evTi8Oj04vjvd2nn1dUYxSDjxfLKdYNKs6T9NF3Rx/s/mm
# DATA xSLJDkNlBGwPealxOU6HVf0i7qH1jys1VwzyXVANrOFA9lcVvsRZGMxi8yaS+ryy/k30ttW9gz+fVDjttsE+Yhm9kWQX2e0Ej3JX
# DATA a3wB50I/AMbFP94jBWoPME3BC572gNn5TzDNM3y9nGVPgArwmpN19mJU4JEGL/+2mHSNyWsEaZJG8XYzHeBJBn6QbSPvQIEE5s1F
# DATA +pq+1hzCko44WpHXgwyQqh1yMooaVdUvKjqyjo4sNEwb+J8u2JtX8ZuzrQ0rfE3zALis1/NkIgqd0AkVALGxastSMMV3BD72g0tC
# DATA mKozTTev0M0xplAy1UQBY+/aUqTJpif6xoXg9TBWsyTaKbLbZpi0XOKfSf/MH+SraE3EvM6nCkBxpSNJ+BqeilnxuqW5FHbe/uGX
# DATA Owf7zy52j168PDrcOzyV0Szvxjb5FKoEL3BQuskZNKzKuYbLNC4ld/cxEf19IL06PNl5vnfxbO/lwdHXL1aAZPWZQzHWKo0CDp9R
# DATA XLuME9ggwcoSTCgBSuyLqssIKqI5fNOYq8PAyAM27k7hv/27P0NO8E0DhY/DD8oMF8UiJO3Lr+wGUXSLKkhjSNf8rdP9nevXs2ml
# DATA rAN9yWSBz3AFDf4V+6vWzm1t1uCooNTivvAsYUG94NLDPoStnyU/i/0f+Rv+x36r2e6qPzaGTef3rvLB3uc7u18D3R0+3//84vTo
# DATA CFj/8ed7FbVR1E7FWLNR6nkX6GdJRgCzzDa/i5JziXd+zDk9jqj3XAsGoGG86dkQRFVxT34NyLvWmJOoqHzMq5kTEdyDg/acEF5F
# DATA 2Md7n++fnB5/ba2pgbWBphCoKuJTIwWmymPVuH3A55sxb0UpPrYbyXTl2q/otCRLQbxEFJpjX4zFMV6Y4DrbArlJOaomdWlxsCx+
# DATA LupzqanPgFO6GPsW6X2Xo8AK8GkJs6t5it/3d3kIcydVMhVU6EDNIk0b/g4z7ohrOWGlmGwhJU2CqfSlvEN1H70yrK7XJbOaL/BC
# DATA HwBXP7WueMoWKRqq2rfhmXxsS3W1XZvMNWukugqYyKQ/piRWZYbBs2m6TgVhZnhlbqx/AzjXCRFLlY27vs7ZvviZyZKA0NWu8oqv
# DATA 8cZZDh9pEy0ns6yqXwXxPsUyOBdBFibJNlkH/Cp7oC6UffaWVk9OtcBWsL7iflBl3KriMbX49hPLfVqWE2m8Rznh6JDWXQEolTTg
# DATA DEVs1XWQaQZLEvMymb4hw69Sq5WojKZ7Z+O7fHU1Ey54gh7FSovbpshHTo5eHe/urWKdhqfo9f5km0K1oFeJ5hREF4v4zaIKj1PU
# DATA Z7YxuLq+IT3M8IL0OaU6nS3S17GUjaVPxGEwiheh1TOvVCpnf/5NtlZ5e/e0fv4JfK1bA7Mr9mNyGPHr0E/l09z3M/OdGTRtRxr9
# DATA Pht7hfvj0fY3wmb1f4qe2rq4aS2PrQMSIPLM9nxleaAsd7feV/d6vL2yXfAIl/Tv5IU+F31KECBWxyqHJ8+9QM5I9CvclgUjxexX
# DATA PFleZAi1nBJnDaNe2+admc51uRH2dYjpkpVsnJzXo+D5eIS6aD1WO1hDqpRwlkL36Gf3WXe6kbMSKzoz2qIMbbbaPcOjGidxxIb8
# DATA DVE0maOiuNtrat74RZBLXGBl0k8JqVQ1hLAlGk80x+FftOOq9uHqKK+yWFUWs56LHSRGb8XyCVj0rN+WD0/oTZerz8vMl6r8rsxa
# DATA i93PbXvmsbrfZzu7P3718uLlzukXlVoOvBLre4W9Le3DK2hbpaaiGmozW8+zWmFrdp1VgVLj2nm5AIWIxoSPLJ69rdBJtS17YVXy
# DATA 3pYKBTcoaMy/8pLnXagVHED1YoQi/ur/kQ8DDwZ3K3aiuN1lJM7pUTMHBR50sAQrhyob7K2lYG4RDRr+g4oZu3y3eIZ3NWH312w2
# DATA nKvyFy5v5G0c06V3ANvPklnVwFfnrlYoAHkKW4kx/6NtHuFMoff8McqBaAVYffLzvWcXz14d7x9+frFzvPvF/pd5FaHEj2J7idzG
# DATA hBNlnhguxR5+/zPgKHuqtEERWcyssDwnsDjqqVYqUGjsks12r25FVnoZ/GpuLk8lnDFTwYylauXd//v+b9794v1fvf/bd7/03/3z
# DATA u9+8++27X737FX/89fv/CF/+6/ufv/8raPO/8YPfvvslfP3lu1/D37/Gv+//lhOwkLyUR8qJUql6jRJhH8fBdDm7MMZa3qHpBHsK
# DATA eRXo18l8neWB1iHzadKbM0O5rvrrOosc/kgJzAUbGBmI8ss1LHNjFUF/ewu4oFi7XfG8So1jlij27FFLe/vxx2znWs61rTLv2F3O
# DATA eiZc0moYJe38Xp8EDx3H04JNznWHlTnjmhGWhbOckh6HOfhsdlvuaco9ZM+bmQiecCmVc6XKl2Z//rbJ6ynx5uVNbuXc06+TQhpP
# DATA H+eQfsgDW7NSPeIpeQX0SMqZO0VTdwx2Un53mKSgB12i38r7udqDK46jFXvFCSvYG4YpYdsvc+t4RYowS11zltpXRFVCOPfNU8+P
# DATA Aiv7hyenOwcHe88EOAqrL/AGrPucvXU1ZQ3Nw7sCZgWdo/LO3W99eyr5gPhPMSMMerXgEZMBMUtTQu/YOCp1XX+bIBD2ReLHzPb7
# DATA /t4bPF2ZLKi60XwajJ9INUSjjHBeDV2Ok4z5UheWud8eaWUIwAFkujr+xKtTwAA2M7pZFF8rlLm/PsKZbwJ8luqbOOkPRIV29oPQ
# DATA oMonOGfWKKA6OoLVCz92sHG/G5rjjc/28eqPo+OvYXNcvDrZMxCWjUd3i2uUPRjQMJM/RT8Nb0I9onK6SIYFyK7QCrBavm48dve4
# DATA BI7a45Iz8ghmMTe8VXkA6Or73YeUzoBB+dbEZNA7myoVCvAW0nhala/EAfG7AYzGRLO2uEUrZzvrfxas/wxPgJmPF43187fNeqs9
# DATA uKvUJd9trp02SkGyBniM0Hh5fPQnsIRAMXgPjFlJyrff9kvcwPyYQjvlCQqS9fB78xU7OU2oq9g4/SGrLwxfmdPqgagda3V4KYtG
# DATA Dd+zo3YTB1G3c/mlPF7dlkLcXEo+WGmfzOhWNTxzXcXnHPaZC0tAWc2Uua4oE1hdRXS7fBd4Vvv2Jd7rQP2sGOGsqW1RTPLAAR2n
# DATA c51p3SBZpd6S5vJQxsi5aA4cc8j37XZMa2o7hrgT2dHkGylmCFTYP0DpAeQYcLMiVrsK+P0HsgVqJWa6QGKpTRLpVMa6tU9WvalW
# DATA z32Rv93/JhYHNF4BtKrEIYBJ3ljPJ5XvQlxYfEcWY0thFJ0dvCLUlj6J00CdpuEiF155TCNPQkUbTIC3NwnLRvaUeiZ6LMOdKb8a
# DATA Hh0M0Bd5sUg52x1pt5rz+dfq9zldVLTtWTwK6N41sNnHeI2ALmaIv8xVaVQ8SmiOPbBDhK5DaRQCKmpi03i5mAfjCzVB1V/Gszwj
# DATA /XMm7siVeLMDjL9PTKyiJXLx5GhQw1GzAtDz2wvN8S2qUFh5RNx56/dkcku6oV+0pnWTKaDpQrUrOZ9hc2ElWcwrH22XBQhyaClf
# DATA M7K/adFMwFA55SznvZQBEqvduD1EUYZ1VlaNxQXkmOC6MW6KTr6cQMaNzhJVkhvxS6eJuYOWBLXRkFMbXRTIQ9fzpoC1djio39Im
# DATA /0jhwglu2KJB0+JWwePnK2tMYqSlbspywLXTcDll6jMKgbNP7hW5dVYEbCq7uShTmkTq1gqrol54UFWSjG7X70I8O+/EKHS8nGnN
# DATA Cky0TH8ZLpNxxN9mS85KpYrPugFl6iJlyEjO6CJFHjt6pNW4MAbljun9g+H6WEZ1/bkmU9bN/TVQlL5WDL1yP0VCkUoRVd36TFkR
# DATA 56UWxNl91sO5V8yeksOr25YexGfwy06ZSJ7PSmD2ptcMCQZXgXNJezXKvc1tlJxV9rE+OPvozNvyY/kBllIvPl1geHxBNy/un36t
# DATA PPolmWDAJy4kOOxrwKuS3XOI0RqQdPL1WYy3GkuKjySr2/xiRZzcipFzHJnHKwEGyed3BeahqP3joWGHjwboo20bvscuxrOj3R/D
# DATA Snx5dPDqxd5jFkQp48bGxoPfJ4qUy8e1bAyZPZkeNmFFFffsmpKYdft0kiNdlcFRKgVE9VC9eO4yfpjk1/4c7ss+r6BVm+IdFdmT
# DATA SomEeSDekdCJ88VtCekBzDI3klImyVi9UzXzqpUFNcrFme64buGlfNk1CB8xDOVrnVNcVFxDv12aLrpC8lIQDjSirQcmsRp+tx3D
# DATA VPcL0tdpJmfjlYx2ZPr9IUFKu7nOS2BH+8oLxlKt4MPVMo5jU/2Brfvqrfn3qi9ly65fvkdvcgYpX0Zbiav7VTRS6liSJa45Kl35
# DATA pn5AE+M+rS4LL7taKVpNJQn+Sku9P9Fft1qhvv4uzCtHrS4PK1jJTgqBu+u2fg+Kr9o8lh/jMXpnUedUWuQHanofrHN+d/pm2Qmz
# DATA QkMTmzfqaT6oVB4F0YxInUnyHhU1shtLtER68jy8afCC5MfFBakZFxcoxy8u5Bg3VW2Y06EWruDQ2JlfLjGU85KeVKNYi7Dtiwvg
# DATA JRcXNetNDHpeBPJKFRCJ4GGhXVBstl8Su5bbTyLLo7biXfsMSXiVIpK3zx5zPOT8/m45U2Hd5FcFVFNvu0IFny6wWKFy786pcLR0
# DATA RH+wK5Xk6HB4YiiXWUMlQkj3ORotZknQS7yK/L4OxHmrZaEuVWDiyY/ox04Q+X/e/eLd37/7zfv//d2v3v03zAv5BWaMvPvv737z
# DATA 7r9y4oeUzSwejxFhWDUKZd0/OpEPP45v6VPBs35yCxOe7L3BA6jv/r93v4Wx/+r93737R4HhH2DwX8PfX/rv/yN8/G8EyT/4mI/i
# DATA v/sn+OUfMEHl/f9BKSq/afjv/u/3f4Ut6Nf/DLBDs9/CT9QTfP31+7/Fef3/lOXya5zZU//dr97/NQ787r+//8/v/un9z6Gvf6EM
# DATA GTXk+7+VATF15j9RX7+CTz9//3++/5v3f/3+7xpAF/8T1n+5isczEvnTBV4vSxrid3z/Y7/Tzt//1Rp023+o//Nd/MMCZWvkyZZ0
# DATA vLUtf60dNrvNbhSMwjgIo2aw0W11w7DX6/ba3e6oH3X7cTdqNfubYdTqBlG8MWz3B8P+MO5sjOKoH61h/uMaOY3X1EU9a3Kf4pq5
# DATA uWeNqinCD53OxmBD5UyuGTi6g83WYBQBNQTDKGiG0ajfiYZxc3MQ9EftFry1CVB1NnvRqDnoDoadeNCMW/14GHT6oyDqranbb6hf
# DATA fdVpGQiDzU4JAP04bgWdIIjDYbQxHAw3gmhjEEfDfru9Gbb6vWErirpBq9VvtVpYyiqI2t1O0B2FzbC/EW1ELgD2XXtlMGz0Br0S
# DATA IOLBcNDtBm0YZWMw3IxHvaDfDzeDdtzphjDhqNvudYaj4SgKwo3NjWYUbIYbnc3NoDvsdFubwxwQJQW/yoBpDQbdVhlKoo1esxX3
# DATA 28MRLEpn0B32o37c7/S6ne4IL1kCehk124CzzmYLENEeAa7iqNXqdAbxKAxdaJj9XAzpis1VkLR6pdSx2QHK2Gx2ukBy7aDXGw6A
# DATA ZjdaHUBTux+0wvZGZzRo9zeG/X4QdXoxYKbb7nejzcGgBZTbcSGhe+4uRAivgKS72StDSbPX6sDs2832RrC5EQadsBXADum3+gNY
# DATA kt4o3tzs9gE/7WEbQA278bAZhf14s9mF5QK6KgEkWwHBZr+URKIwbobD9mZvFI6CsLMR9MLmRh9oYbAxbDYH/WGrFQ9HYa/fjpqw
# DATA nZsbQKphczAYDgeDzV6Y2yigKgMIdFy0HArYcb1uCRhBpxkOekG3C3D0mu3hIG4Po/ZGNAiAl3SCITzrbDY3261w0BoAYnrtKIri
# DATA fmsQDwC1gwIY858Ng+kqqgCe1C6BoR31Rp3hcBj0e/2w2dwE7I/a3UF7FLaaI+BeG70wHgSD5mBzczQaDTeDzfbmYKO70YEVa7b7
# DATA bRcGun1vBFrODdjRKyBpb272+yWQhMNBvxO0O8gOBv1gMAg7sCgb0Qiwvtlvd1obUdiCP71Ov7sZBqN22O/3gYxbww3YVGG3BJIM
# DATA rK5Va9JtbZQRZwxL3Bv1N4edKAIQepsD4JKj7qDXA+Y9aAGMm6NWAEAMWz1krfFoo9kMN+IuLmYUrILiIgRmNk4vV0ADlLZZSqmt
# DATA /nC0Oer14ibIDZgoMP6NIfDNqBM2g/6wuxm3ej3gIcOoCaS6GW/0B91mP+gNh60wiFtNFxxS+C8kKTNZ3K7at91eGQOJNqMWMIaw
# DATA Bf+D/dkFnHfjXjcYxf3eoNmLWxHw1tFmqxcPojCK2q2NeLPbbG10Bu1WvBnlYFGm8QpyRaWmWQLEYLTZHQKPaIbtUSvq9eB/o1Gv
# DATA G7ebzSFspiZe/dYMgXs0N8J22O53wmFnuNkdgNrUgt2co1cuX3pBAn0VMlplZALboQuDdzZBznficLMPvL3VjDdaXdgazW43HPZC
# DATA ALXd742aANvGqLMRA2PvhAO8ii7PTG27a5W068LylnL1NkrZGAYOA5gtbKCwvwnKCPDKQT+KN3uwcfsg4Lv9brDZAWnXB9YXIyfZ
# DATA iMNWbzUgF+YiyxWoAa5QRrObzVbQjIONjVYw7HZbwNBCoI1eC37Y7A3DFmAEaHS4AQwG2FoQjpr9sA86SBsYPJLxPSBFKdrYq5h9
# DATA r1PG4VrdzWYP0BEPQyDgfgRyuN0C/grSJmy3gHME/c1+sw/Qgajut4DzIdRxtzVoN2Ej3bNUpoLhKiruNHtlehKwD9gdQMDNbhx0
# DATA A6CaAQq3QbSxAf9tApvtRoNRACw+HrSCqLvR2xxuwHKGI8DXMBjeA9LsHmmISkevVCDD/3VgM/UGQRe29kYQg8403IjiXr8HxNwZ
# DATA Re0hQNXuNaNOPxo2wzDqbcZB0NwE+g77LjiL8Upp3N0oY/xRa3MARAECF4TrsNXuAdmEYdiJkfWD6AlHG6BCAoGMulE7DoabmxG0
# DATA 7IBIHvabg06OXpajm4vLZTCPVrFaIIcyPQ0EbqsDW7YXwiYKWqPeBug8QdBvhcD0m6NRfxRuRJsAVbvbAo0u3ARdOtzotWBf9Zp5
# DATA pYS9ROuwFquVgh6o4GWLAbINhE8PxgIhB0InAB43aoPw3wyAeXT6AWClDbyu29wA3goUHIOuNohaIyARsC3W9NUHBMwaX+2ExEhf
# DATA r/nmXaLCRrvRbgP67rzv/eHfh9j/RgH/N7j/uw/aWd7+b/3B/v+3rv/7GdaKCKa+OnQxl4Q3Kf+LpYOSyWRJCkfdT0cjqpHG9OSH
# DATA Kd4jeF/dX76eU32L5/Npqr5c/iyZqc940c04GaqvSfq7Fwe+Wi6Ssa4PHMzRT6G/xpOZ/Z1LBmN+wvHO7ineelHmMKt4z4+OTveO
# DATA MTmj8s30+/7x3ovDnd1XJ6cXX+wdvNw7Prn4svUNNNs7fEZtvu/Dp4tVrXYOd784OqYbzclViyfE5sO16qeT2p9zy4vPXh0+O9i7
# DATA OPliB7jsdsW+BaTyg7Wa93z/YO8E01Eq+Q1e4TxPUVXxm+2WyDvNy35ztAT78uKKsdjwHW3I0u2RY/UpJ0p0S8v2Vi582/JyBsqp
# DATA uQUIZ9bIq1XAwlOtjRFaShwl+LtjHdOELAHNd1oWjBI9ITHgnO+WKYW/i58MP2qPVaXmvdj5ycXxzldYWr7vFtGgR7jg8Kyde5Q7
# DATA WRZVcbFVXUOszB3FIcBRdSpiSGSInqsrToZ8uUmdCFyXqZPbSqxO5V3Ztg054ksNMKNaXZYr74vwvngdq9uWt7yVRekqVGtK/af6
# DATA 6da6dfoBv5811s/tn2of1z6tqBjpvWcc5P4CYV4ClS7OhPn6F3hDQqyu85BETQz7LOjqyGplXR2iodyLUcJHxBbLGWxerDGOoRWM
# DATA 8ErpRaxHlGSADqznyJVjqi2uU1Tz7qs+oM5uGmhU6c5GRXftrCPDgHfSJHx0bG6/grf+Iq6HaTqumk7hV2smulQ2kAptOkEnS4Rt
# DATA m8D4sVpF3qEhpjRVmUfW/B/5rfsW45m+mU+WY5Smi3huzigJr8WiI1MnzEZf69Lel/PkMlUZPF/2kNs24mnE2TvAlh/MMd43tzOV
# DATA QagWisRhMpWHZ1vreKoH+z9nkPB5WQllBKuKD+2sIhQZz3ZOd/yKVFC0NwY+3N3Z/WLPt+UAbRD1vdO+o72A/dZqjzlZ/2oav5nx
# DATA vSHOLH25qsisB86LRZaulMNEQJmF9671C7mQ0egYMlYwDUGBcPkRL+ccLw+fVZkN+Z8wPxL6VBA7NCpv5yC0SLl21pQlqQ7XKmu1
# DATA s9a5ZotUHEqzO53Qcs8AIFCgm3IxvUbwNivAnftd/AzD1e1dZeokB6p6yiR4k0yWk23F5A2HfLDgZv5oeRH/XzC26bQDVgzDnJTl
# DATA OJhTTQdzxt86dI7UyAOkM1j3ChBfzQ8ybBYHEzMWXYG3LT/TKYSqzAT6bDm0Q8IBuII8fwS8VOtskab+GDNtXCrJyzp93QLXyajO
# DATA A+uSBRwef4DRO+1Bf+MxuJKOCuPLjK1zbtizPu4ci5jEPfG2wkYs3aEtwqaOVfxNGK6ia3Xc0XWl8OqZeuv8wX31apotZzPKRlU7
# DATA SsFdqf3rS1iGTs3k/NvL2nKoHO1WjeYg64OGZKFFF4671V64Y8a6U7LHKj1FT1XlKdlvuLakcOtThVwSRR3tlG9IY/eDmZcrbEVV
# DATA ap6bKqdUAD6VU0gbK0cirp45Ibp+DmsMP81u/xI0/NpfitL5l6xxfgMqZ02Ojj5CHDrYRaCoZk5B1lpY5GIVGomIMlJbZHPoHUC+
# DATA Jd4BD9MF9mCqx3wo3Cpn1oUbk5Oq3DHDgjnZmZw7XCi4mv4PfacR0oFi2B8IBxbKM7shW07c4R0dkAlA1e1AChMr4RF8jGlrFRfF
# DATA rWDJIq4ULwllwNbqUpZMyiY6cvAtrv4WizA6Pa+rM/FpHV3kjM6WywGet+Vmj1w2JmmPxSo99hkgh8PrbXynLA25r64qSiJNwq5c
# DATA JOzb6UVX/GWrhSQF1ily1Qziz9wiryBQ8zJ+dT8fcB0uiCeHIfhRykXUcB9UHBEjrOajbS1wNCbuP89c1Pb4YvEVrMfpuciC9OWX
# DATA tjim1nxkpVaoNy/3XyLkLr1byC20Ka8UtZrk1dWME7yvFHBnXXS6gvj1dXsFsgH2Zc5zyNTvITJTPFq/VJJ8W+gAN5H1CmwC5Yuq
# DATA s8ZSq9sb1GpKo9fyxTGkFKKBYUX9M3OkW1YS9+jHH8vMFQxbOMZdcfn1OUQXdOf4naRMc3o9LXbVohW11rV8e1UFro+gitY/GcZR
# DATA lNP6LaU6ZzfKmfGc7ZivwHePEVkH/RVsBNuiE2MYB43IwVfhey7R3DobbJ2XGISOEUjbYLXJ5yhHahhRLuQrMv/+quKqq4WOwl2J
# DATA 9PlZIifx2VPbGPa7YhXJkHVNrla+LtkH6MBtfA7/wePLtO/T4U+3k7TxGa7z/lGV+66VWg5AUjnDQbm+8oaDaO6PkHl77jSzgthT
# DATA KqCcWaZZiGuYDZ2SSeDwfLpguzLfYjNIMrANLBPEMLmCVMVBoGL5sVpgg/KAdMXOQ1ztFOYA4uo2v4hZzhHBnZKI5O5LXQ78DMxG
# DATA qfSrX2xI6V7tZTRPlOhl7GGNkScVM05DVx755pv8z4/zQOA14wUSFTxW8iddULhYI5xbKI/fkK+eZsZNakxZ6oaOmwtt1m2LVjVL
# DATA Z1XF52qruLt+zWHz6qqm4nOtUk2jeF4mU8IAhJRdDe8hkZIuF7MlnRswhFl7gIb5HUW6Nysot1QGyAnHh0RB3qs1HaV80IiAOQ3m
# DATA +/BLtajPYUOitzp/RAjVR4xY+NuOtlD3QRB0u/Cn7FgOZvfTkuP7dRtBrnSx+LbmdPxblRgZWmXzOMuqjDfcwKRyY0UFgmq7qStq
# DATA i9BgQaGrtuGiPmSfPei6o14+1Kqhl/ycPSZgfsKRKPYcUkEUbNyQqSvXl3ax5d8UEWfEFN7Iy6g8S4C+32zRf5FrN5vnqhu2X+gB
# DATA HoEKppcxesdtSVbHF9x6kpY0h44UFBhEU3oa1y/nKJfYKdTe3kurvNXaUa1MO3PLgi5YoT2UT/SnBjoQuMAG6y81zU4odif2j/N2
# DATA pUSDU2SSM2C0OwX1Xd3Tl3vHJ/tHh2pgruzRYJ/oY1x90qsUEuNohvqtxKzQcjFn1FnW3AeZcC4m+O6gxxhxj2GFtpvYfqpIBG/W
# DATA pkob6jyTUwV0xQI7hENkaMqqOKv+XWOKHE6CGFm/x5KJbe9qVyTm0xhv5JbqNO+W3Fpp6ro1j3WhYcHH20qhA83Exdbbcnj73b0C
# DATA yHF91e7urI1XtW57wEnW6R0MMap7nZD9TBfbbX2pu+J5Ug654AJQ6/9IF7/lLtA9a2+/ZZPwqW3LALKe3c86as5rBKe6EZJaqy3C
# DATA /gKRHRfMFlmKKZ+N4VXiW1jBnxR5W8am6lyj6RHmL93IxmWO5lUDlXXHG8WZv3nTbHKky7RZUQfokSLQnFRTFyfpftkEvufqL9GU
# DATA wD7u9eR0nzJwTTeAOGvdvYcK4xROgJvGZSGdlfUXH42Gy3gaq8tuvNytq0Wfgz5Ifa+7QZWfdD0N6gygPvdnHwYsOQPIJbhegooV
# DATA z6+50FYUYEZIZAHd8KVSnE+JIxns0lu56obqYeZ6kyQl3GFPfclhoCsYAF7QdWGpRlREc2FymAyJNErKF+XXumr7BO+vHyf63mpS
# DATA iDHXKCAOQ+XAVBISUiZ+xrD8KHmzXWmIgbeOUZBkvm1toNpqyvodnTm65riBU+SRw4QU337Me9qJ0+267XVTU+1fbbl7SyekmT57
# DATA r3ooL9ohtCmkiXZPjB9Kb2qmJw3KTFNOo7f0rbG395P9E9gS8g1E+N6Ll6df391TYqXw5Pv+zpTuWrKC33h902w5HCfZFW2DDGW9
# DATA 2QPqftGrJCvpbjZPQ7BS8DA+lQ9ZwJaJl8AU+Eo/XwWXVGIHFn+QNL2y2f8uzOh+hgSUoo67l/AmrodCuC+7IPpfl1WV1sfAyWs6
# DATA XF0gwWmWR5N5IrdXmHtUPrI5ifW7Qq5+E+nZqSxjtv+jcS4+FOXdA9JAFiqZdiWVYDg5sjGfLOaxtZlsX4Oreqz0ZAiR0IZ3Xnc8
# DATA uHaaEr2gw/VgWtZ+L4UH0pmiNbt0AFoHVE8NYwSVuta7HigYkK9hcG9jwtKjW0vw99HNkaY+DB5ekGLzB0obqGoGGpFULYIQaMiS
# DATA rC1dd0DU6HH5q4xz613HmC90Yhc84JIFSuulppImZBlouuoB66v8xdKIGSRWi2sPF8Jg2vxf5IhBPvX2u8//b7V6xfP/rVb/D/n/
# DATA 38W/tbW14xgrVPnZckYX1sSRVRmZc7illnWATgFMCI2gcYjKxmg5tu+mvSfdn9L1PyBJfzkUfUb/cqs/os/V8473Xh6d7J8eHe9T
# DATA pjufR5ISMOhvuLwK540kfTJOFwsw6Z+YC2x1mZjCT/lrm1b3Uaws4/RX8jjf9zgFDawMqvyDkltcuDMuc3P/XFUlnOIv+WHod+j5
# DATA zuMbFwmpFj6vFotZtvXkySXoIsshesX1cMe5Sdw5kzVgPqoLhuPO23+x8znWH8ydgxA/0tZZc30zWB9x8k/Ne7a38+xg/xBz4CmG
# DATA qwItszRLqJqSvjXBZP9V/rjiXCtXiAaby64lX/qPKxT8VYXQ863m0mxLN1NgwA4LxhdYkrvKWwrTydMFZVwUb3rRJXyse43oNQSX
# DATA 37fCCTpNG6NA+JALRu5HfFNjPu6g8GpFH0wXpIZaPfLdBQznAzfhODeuVi1AjmERToPLzFQQ/aTw/BlZ06aJV7xH0XrjkdczpPNL
# DATA CnyZayUa3IlcZGnVHr5B7+kZTEGKtY3c+wa52KNNS1SjzmZBZ3oRCwVZ0dculzc4XTjKPW9HnoG581G2otV57dxeUAA8X2z58pKK
# DATA vslICTul88Bbs6SDXLwZzD2Ldzl/CskINB3QLCWrCUeiK4OtWfnBOEuZ2skCzcQlBr8nQRZnjVyvO9cp2INB9hp7fkbFB9Fzwx3g
# DATA 2TN6Dzryf4oZyvx7hB3H45HbWfkKls6NE+hdfMjTEuydlxTXUhUsrY2DqfV4EiYJFw0Uc+huxiufazXbMzbWsT9FWVsrbgAtXfuy
# DATA Wz9XwnNmvpy70TR+SR3hIbRXP0YluE5i+oJV4VxuH2q9fOtDp4lwaobr3Equf10nKd2YpDBdjBNUrUtwVFc/3PabeUfuKZe2VC4D
# DATA YnqinYKmEUSURAPKPWjvkblLhhwf25bW0Jgvp9UzKWiJRfpweud1TgETp24YzBZ4AbRMl3/ESIn6yKBsT0Dd7zTrBvCak4WiRswW
# DATA EbSmPJzu4xNxhOphSWCN4Rk6qOIo03MeJ5Nk4eZmWhnm+bEBJGsFeUncNrLqQ+T7YBtx7qi6eY/v2+JLRp3QrDTjyKyZzm0SjyM+
# DATA CoW3EcCbW/w+x3xlLKxFeMFSS5n0CZWvF9KrqDqLARdW1IXMnRQptdQsiwqXz13O0yXdn6BmBkPYV/6pF/Xd2TI2mI6Y95i/QObt
# DATA 2wbR3h0mFn9MnbvgOCuie3cvPKxapRe5xqeU1X0dxzMBDi8/AGaq9g39Zuky+U2EmG03C7hwUKyI0xrSsq0loTFzjyqQ39l6wYkb
# DATA 3pfJrftjBvhgfsJLuY/AqqquukBOkrCP0L4tNr9ynPqpyo7b6dAaltWX+Lr3SNtp6Ciky1QjPKjH+tREtPxKzbpAXXNyBADXdetB
# DATA yKMc2JoU1QCGJnXvLmemdLuy44YlMqjQ+7h8t6lKpwvgnGFu77kMzxqSDvOhzX4fi9N5amJM4tyH6XJKlqbjiZQGjt5bsrHN8JYW
# DATA zIeN8b45EIT3oJQ380p8Kh1jW3KKRo4+XHd0wukHK/bKb5zf1T/a1pt+q6wk57GWmYIiYDy4eaKt1cKRPbHbYDcj64/nc9fbO4R2
# DATA r+8NR7pmQAkXf/AS9O/7WryN4H1E2TpGJNiWieJxjDbtU+ApPhXhrSt2OAMipNRBqV3v6nqF1Z1PqA6vXppaTmfjJf1k2289Lkhp
# DATA 6REn+mNZ2FKWh9UUsyYy6zBdjvn6PHTCj2+VYpssVi0O9zeq7OKiAshvBfY72zujTWUhhqe6ejDdmq4YbI5SKrVv41r/4CK8tkn0
# DATA IQV9WfZgXJOvYtpWluuK9shqrfK8rABbrysb8gFftpLUbllccQmru9roC8ns//Wcw7pIw+9xjAfqv7QHrY7r/20OeoPWH/y/35H/
# DATA 90uJqup8QOEccpEXO13F9keFBSx0ZnD3+XtzdVvudf/W/Zdgh70Ek/vNCm+w5fuVei12/Qk+6Exqq5zlYq/Ddr4MhZUYzfeukaZ7
# DATA /0FmSky6Wk5fk+9tATxxHEyGUbDlHFGwrL0a1sjIR2gZIqUIUn/ukSN+XlIhQ4W8OVS1CC6BH2Vg+yjlRy5vpvmYKJmVzm5p+dTg
# DATA iSrMwpeBFBX9MSxu6XuaP66zk2J1F1Y2q1ytyUmGXBGAThA4j4Xy+DnM8T518t1/efdLru2tCnn/A/z57fufv//rd/8slLn+7jfv
# DATA /h6vsH/3T1gIXFfyEPgz66Bf7gpqufzTPlNnnsn51EeUmb97cAZUa1xmQKXHsQD5bx6YASVOk3b6NjirUFr3+ZYfEJEGSKBMGjwn
# DATA /mwuEgpkKegKTr5JaDnDBQblwFzVZwlByYmeWogrpgfNEnS8Ic2cMT7ce8pxFP6ZnBGCO8eHyQFbgk2fBqcLZZKpnQWdzu2WeKND
# DATA srAayg8PngV8938pvHI9d8L6b97/DZEUVnKHT1j+/f3fUE349/8JHv8jlZ//Z3jpX/jIYEkBfSEWC0Q6hoCWADA3dacsE1Awifpd
# DATA JJxgPoEPdw/C/F+w8PxvkMjf/T1QDcLyGy6Lj2XpgVKswvRY7/7dP8NUfg7f/3YlvEQyAGHdRBYI9rMc3OflGWFy3dnICiy91aPc
# DATA rb+FTXy3DvbI8s36W+zwrgGcu3H5s0ouHWumXBije4JYVs9bbxlKXffvXA3Gw1QKVowJG9DFebQE6mSS9ZCNCed872OyLG1uBAsB
# DATA y/Crd//y/u9KdvEvKrWyc1cr7lx/JDr+WKJhFb6aPX8i3kxPX7jJDowPnRoz2l+8+0f48sv3f+3jH/wAZAazu5dnPf7YiwuxqQKA
# DATA t6WVVwBQscCVndBHFQn74FnDlvo7n/bar2mifDsE/wxz//m7f4H/+8X/YO9tu9vKrjPBfOavuJJ75eKqAIiUVKoyVKhqlsSqYiyR
# DATA GpJyVZlCMCBxKcIFAgguIIqmuZYTJ5POiqeT9MyHXjOrpydr5uus5VRciWO77L8g/YX5JXP2yzlnn5d7AVKqck8n7nSJuPfc8372
# DATA 3me/PHuJtUZSjMldkH5j38glU/Mae6MEV088DxFr6TnR9P3r1n6hDsBNZp/Fzf74dAQU/SYeiZvBYcDPaWYOpuNTdSXq6k+68+mQ
# DATA ySl14S1zSsRXJJ1QOT37QGBwnssCspcjxMgRf8GE+Ccv/0n9/Xcvv07UDH+F6Ud+gVlAYCf+5uUvk48Hs0/mB34Ad7meUoyBYlwR
# DATA kSuTCA5YZJ9eI4KDBlO7ceP2lc4LbwYYwE8qNgmLgFog0eEqak0PZ6HY5yT0AZKXtXyJr0JmXBH5rYxTawU/iozyvyJD/AUvEuVU
# DATA 4RwoiVooOiPqzCRYq6KHCdXqhlLo7u5L0avjG1GJNbVLONM+/OYUuHzAIOFbLZCH9rUs1MGxa8kJhBPeuMgaOs56nN+4gS+dqBju
# DATA iJFKMAMrCh7mnRZEvHgY2XdVmFhvCoeupXde9EhCE7glW+4G1cAWaNHi7FA1+ocpIG+MIZrGKbeieqnFp2oLugldFN84IyAUBpo8
# DATA 50WH84Oaz8YFkwuUBtLKvfW3oQij6Ks8Mw6tINlMFQcpDvYjpfz5qcAmw1EtcAdwpE4ekyN3LlUL6N2CakKpNDLq/4S9/lM1kL8B
# DATA 8UHJd6HoqR59qcjKT5EP/dKbEhBf1Vev/lIcRXjoXI2Q3hjYxcHRWZfjZBloTO6ZQeRqLUa1DIrJ7ifrDVUoRveE4P2lWkki7YrI
# DATA p2WBy9TBdNpS8uMbDrNH6wX6XMxPaicU624ys4py75bxgvJd/PLL6ODVuGGt/gPKFb9JINMWkEz14Lcv/0XIDUCjCsfOuWRAP4vm
# DATA jk6lJiLjQ1YJjuaDots7KMbD+Yyd0dNmE92j8C0AXRYlsfyah9YMhACGBQicAA0qsLwApi40KESq3aHmi8XP3+H2/1kSndiv0ui4
# DATA 9AiKpZoG3vYlMDHIP6aO0l9BBjQ6TpdqHFsEnbUX4w72OXKiiEETpEYn4eVpZXFGfz2ehrs8+FjDNkT9EMpnXhENp6IFwq0u65iT
# DATA a9zR8Nzp0qEeqAAQRt9dTBXaZ5JD17NO5xKHDwmMkVOAGv4CmMPLf4SDJiiooblfw40Gj6UWYUovNMTgkDqW4UyIgdl02sGayoqi
# DATA 61pSz9WXl+8zf65G/Y/EYF/9T+rvXy5YaQvpJLosUTS0U6W4FXjqVx0iJtWcgqvou9riNf7PsKxwJ1PL+uekmaFDewVug2OTMpTQ
# DATA e9oQZWKOLvtkm3KN/wV7r+Sh30nuD5XENji0RlDQYBfoQkdtMZO9Z50h+k4pI9OzephE3eFwfEo6QH/i6noqzW2/Y3xS2XV1rXPh
# DATA 2PJ13+2JNI9ww6G3Al8UuOUl3JkwK+M/4mn7ZzhdZUdPC2rgCdF2Wl4J1uXcF6HJnWLdET6VlDAuzLvtgiV0PDT6qT5DF/FlLXrP
# DATA 836NlPvuil6/fv0+9AjXRp3zeW+IlL7P9xT2kh9p28bsuAcaC45uI8dFS13BeOLyBAM+xbleLR5RKAvg8ddOCuVQL3oYjFL04wqs
# DATA FytVBK//Taow7lMw7W+1JTRSpdShUbrwB/p5WIGTCPi7r6lksPlI5an7J8yFChpJdeSWUFCVCSyXAYgqZUWl/iFgJhIrDrYCV4oJ
# DATA 67GnxYobFTBPfuJ4t0WL+52y1JRwrDRtzf3WLVQS1NKD4fiAEiHQ1afEA4YY5JKwU95MXJZxthcxTldWCcCxuNKVuIAJm1aLcYY1
# DATA 8INLi2q/FzHNF1jo/u4PgZmBtVuaGHlya64cRLkccpmjuEBAuYRw8u1m8CbfGyeKVmse8aSgApO0ioTY5vjhpchn32R47az3rNpn
# DATA yBhEl6vP6tjT30cuclfdVlVS+8EtNyxUdS5bWPuGXjUNug74pe9J2xzZJELjTIvk+h9QFWTajvolazWvWDLC/4PQYfMsyMfOvYKj
# DATA YjrVioOj+CnUA6V6PBk7OfQJRCJW61dU5+do599yO2iHXLc9rSz3J06rJyPzFnP79GdGn96QuXhqRPwQdpehSAHv9esmGlBaM4vi
# DATA 5CQ5GDUP5oDaUlJ9kZfWo29q/syYK6yemKDqWD57DWFTl4CG5B1aAijC7BXbxBMV9pQ2CqAi4ffZAu9dYka7Z4W60Wy8UPe7tSv6
# DATA HDrZjH4f/n8Q/r3q539bvXP7zr/5/31L/n97096ooEOpLrSUA0sxMoj/KTjGAbQJ+VTdYG2wt6JTIDmP5zMqi7giqgj4jPeGxfKp
# DATA 3w7Hk7PXT+o2eKY6b37NerPlI8l1qrfpEERuQp5xn4EbM1hmsT/8DEeU2HKoZqnDX/MR/u2mkIODTHlZRopRziCwCg473qK7qEtT
# DATA spZFg2HYGEWq9VApZZsYlZftDEgP/mHGNuQJjOduS8z0nygaoGMVFPeG1VGy5CEor5JHhjyQzGvpoNWJrCf9Qe/ZaKwE60PSeSjZ
# DATA GWFnZuOkOB6fmo2CRA43Ckqzc+4JBZDhjmHbt/qYLE/4qp6MJ7Q7nZhEBnDEKaQcX/Iuo5PguOoH+qZt3T+blGnIvKxEmfNnYxmt
# DATA AniL/Cl7j/wLGPLcVCd6ZJQNYWHynrAH/7e6LPwLaNiChtAECG4qrltbNK2PTiek4Y5szLLbHzNNcMQQUbIb6DFuvV6vK+1j1j4K
# DATA bhWkz/7ad7tQ17GXv3OdK6DPBipW3cBm3R4CWEivYT4QJi+f3GQ2eV8XNmfNug/XExvbwDjHYoLINUN9jJDmvVlzt7v5aPvBRo2Q
# DATA jmddeGd9ZqHgHyarY8UWy6HpwamNv1akBW7eY7zb5urXMjvmf8Nb6s/VPKorKd07f4U+Nr8FHdLvwL4My6Kuob9WMxvcyX/z6qdk
# DATA f4fb9z+THyIa7H/96j+mLhBkl+ear6o8246TRQqP0pbdjwAHSrEgrYTgn1PUq/LP5McwPWtrmKDxubprgVqXZ0M9wCsmwU3op+q3
# DATA nwQk3q+W1aWqCS0O1REYcKdQrhvNIB7cA8ieg05FuMrm6glqe2tcPg6FzVkFYI8cjUGtrolOwSQukB+xIVeByPtp9+HW99z9ZHSn
# DATA psjOxsdhEfP2weZOxdvd7fte/aUa1+UJJGw7pEo/h033K7klyUYuNmXckbCif0S95CM6Ve+8QwaO0sNziYH9vdrvpNz5BxzSV8mr
# DATA PyeiBi651QNSxwm9v/+J/Xf1RMBHitKhvRkUSL8CD171iFzeaqKBu6tKgPBa+WUC+TuMk0dvMhmedV1qR/9AXBZe5B12qi8pWKRV
# DATA kjcE5Ygx6JDGBVkaqPw+neNOHZ5vd3cebG89/FydVfylttfG/b3tHfNga/uj7YcPtz9lMFV5CeXzoYod4emwbTpWxppz5sVRR02k
# DATA 6RSTiE490U+IOnScHR4SZG3xMhUxSRIVEVGKp5m6LM39JXkJoqvPr9ndAHYFEGD2dQLSS8WFDOG41eKKxrUXAb2LzSpMOWHz2bd2
# DATA uHoCCMEB2yKPfn8+VqK4iqryw6GSLp2WOYbHXCnYX1FoPkCg7Q76EsQ9iC4I9WpiN5FhkdIBk+ol73MzXLczkzbaG9rojdCdy1th
# DATA xtBgeGZtab2J+j6yItS1tE7miaqiGaVUstEULii5+SQYZAFw0DUeAwDQRnxGHIkuOgpyrHJ6y0zY65XqcKxbYiQrQdXqVVC3eiYr
# DATA dxZTnzlPdbqERPOfFIX8B5QA0XVQtw2fa4Ex3CWZlO/sjcMfI86z7aSdabbDQjQNTE0whyaECErQppqPNNZrPzUUKPcikMiYYn4u
# DATA I88poQypxNdkjUgUYwIbwq/JgdqaTZCroOv+P6KDIfoSouiNsSShyFynHtbBGZb/SgGlmeQufLKfgr5glx8at1TGXO4eq2uhvsWZ
# DATA eFogFS7XEZ7aXFjNfRbIwPgOH6p7NuBe8L2bPkIrWusm5aChJxR0pD3p4eLj3hRVBU3oItof1bRTFyva5W/maha0lRp+T9Rl+XQ8
# DATA 7Zvf6iaxeOX+1sZT/KlUnrimLmQcX8OKKnHgz8gDnhjET5Aj/CbBhVSCCMctgaj+6i/R5PQv5RdQAzJmVRa1GvQdY/X0MtV5eLAX
# DATA 4K8/meeA9Ap/Hk17z05sGhUHXKhsKRivSOOkqQLslaKxYjBAspuPntdAJcvJuyVAzRf5GT81Vcei0noz1XmITJumf1z7oJW/gBXZ
# DATA T57OOm9lH8A+sKE2qkaOnoHXN9rNG/8ulWQU0mXnoOSuca2EEgRSVPORR1fhBQHWQZIAU55CRpNuC7oPNKRttqKu7GjYe1a0scoK
# DATA ewLXD//oTMg6ETJmV3krbIBfOVC76nOTGl5dbEEFDijRSviBRN3430LneDRA2noN5qO+dFY50oF56MCBnzpgF+JoM0wwAq4EGnIR
# DATA OUcN6mhQ+HtJh4IvRoQDJsPwwNDF4Y4Hg1E/xcuBeK/B4KAE3ELpd0kSdu9btB3AzKWYFtRqAuKrZ0Yp8sa30mz/Vsd/stq58tg5
# DATA wgIiiM5pLBetc6rpojUdp77kSN+Np7yyIgXOMqLtUfryvzIHASf2nyH/ZZH1V6ASUISIBNuvEt2LhK58cS/ErWeD0QsnWRHtNxyW
# DATA 3MT4gnfxZDp+cUZGHDpNDqupJ1+ohW+nh71+/yy12kNDIWofvHdNJMdtNjqZSyKoOqIStQ+CsmynB405dBVvVXxjMpyQVZR2Tkdq
# DATA 34wRhJ0+XHEx3UAOno8sMRnFqAkPjwmJISGb0rVR90r/heEZUPP7Im2WiwzHuwNmjQJ4cU1aXg8tnYNJOcn+uPa0uIE5HKbohPC0
# DATA eCur7f/xPUVxa/eyAABV+PTQeDglJ/6jOAIuAE0dPbqFyJH09+0O0c2YHVRdKFCmWxVu1yMJK6Splk7IiNRU4B0B1Ad4BhFqSQh7
# DATA SV4llK+RGNl3HFxQccC4L6ozSDrS85TiqakSeMR/65rOdU1hTic3RBBQao4oVFD2hL6PuE2NUErlCaUqkGucozYYq3IRC7Dnbxk/
# DATA oSZuGmggSxr+wwtPRYPzqFEJ4UcW7h2ZI7NwdOK8UxfLT38PohHoSEDO+QWKwV+BxIui7teoLPkFPfkSZOLfocfNl4oq/Y16+hsU
# DATA naY5RPrkREHuyas4Ui24ilPAEapFzZtXf52WQyqapLEAC1VPhHIxuG2QYGXMG5aBABtvW62oOZLqMd+ToHKTIUvsfsrrFGSpClX8
# DATA KJAZNo7dk1Xuq7Y6iAFs9LFBfjzMaN/ktKDYBDYfpFGDv8rPP0fInZDe1jMvGO3dO++8U94AphO4kCuieq/zw/YHOo7JrAdTj5ac
# DATA 68iqrcRnxWg7WBTTDY2eI3geeHngdahuc8rYdI5z9uTFEiRGwIccnI7wt1U3oxBoz9S5T3854MT7dq+hzcJ2CO61+IHW3XnCGjMV
# DATA QsfDSSYORuCxngSu5Xdt2EMRfjAdj1CvQzOqbr8zyilfROT6kmAdnie4pqjPzcTv62soLAl6NAoNoiZ2fCXXhk3ZI3/69YtUOMfg
# DATA UqLkESwr9QVuHdAVm1uq4wZqLXdXEUcbIGao+6zBx3YjuUewkD6h9nbqKX8iX34n2TvOFcctZonedXCaevPZ8Xg6UKdu8Dzn8NlR
# DATA fgqduseXMsqJRdbbCcAKz8bjMHPMkTayDkZlXUB94HTwDFGE2+7xwgURtiATnkrrXhd0zfdliowfGC92Yr+x1iHYX32VK7sW0vXJ
# DATA 3AVVi7qr0fue44IUpTPiRmtrOlfNtGjdLlx4Tbv85Vu0XEbnb/ad8h0MrYBq9SEFyxb2Cgg6o2Cahwbxl+iHxdBN+SARVKRimD9U
# DATA u76BodRWz8ePUQBkwEt+pA6HFxJtK7EnqM5BGuJMQXNHaZ1TxuleaooDHotwHHnSaTComeKBwBiTtuPegB3LRKiF6zXHLhE1KKrH
# DATA yl6T6Y3UBpRoyMyBkoWmk/GQfRrxmVqABnpzzNlJ1oGXlRpEHdsRwe7c5zT3WrlWT24IjSEYeAaH6ELBKD/ue3Q/39VkEgt0vDaR
# DATA dIbkV4Yx0Fglve0YxSdiOpoglQoqrgEKtSpeO+RBjD0umNAqwqcCFEO3s6/91g/G42FNIh7y3zTo3RmtgiEcnDZOzzZsFRRqkHi3
# DATA Et08ftZCZyQlz+QT+KNG20hapHWAvbFJux/Qa3+fT7kLLTMYO+CCR1xcCFkDOgnEkAVo+GkRZzV1pb3B2/ojXwz0pBnk/cHJAhnA
# DATA yjlLf8IkocFtN89OhmnYv1pFBZi8tDl7AYeBXClw3Oju7ZfIgszJFX46kXEEPgcwnUZvkIOjVWh40jph1wRVB6eq7kmueKV+AD4h
# DATA KKPK38BU+PdghFC38hG5XCpOMc1Pe8Mho43f4G+H4/HkoHf4hawP9NfdaU6z6Bhtje7aijvkwFfTb2wqyrMJRqXKtg0rgUMFTKdG
# DATA CYCdQnxN1RaQa+3lDTP/h7qg+VogeREzlyzTFlzjUF2tSoEG24UUAZ8UupIB/MNfW1cquy7O3QD9ACJdxxRt9hNjeYKJBvqsRR0k
# DATA 9sPxvH807CE6afrsEAhBtqRr2C8ItAt1+IALZcDefosm4H9I9h7ulgxKLfV42jcGGLZkLmEstYYnvTWXnhL7hZkRyLRQzPIe2uPg
# DATA ZtDvDdWXrzcDPyG/IrBc/Cnc0uEa749fO02ZLrnmMujzrnr3SEdXmH6a8dec82TG5xymrHI+sF1EOhIDXzzu/x2t+z8nsCgc8Sd7
# DATA e493AQoH/mjg+H+BljeEOZE2mp97iDp6c4Dx/xfoZPUzE0tUPnklEHww1iWXd7nVBW3Jl2yj+rpqbb8M7VA/f/UXfrfRToekUtAz
# DATA +FkzZNVsbPrh6wEiO+QxZdG7c+c2iwAvpr2zaCOSVpMsLn8vaGqTCnNr79rmNCCz3Ynt0o1MZgqxDrhkfmm9ZtgWfqKHsbvx8KPd
# DATA vY31h13ccd3H2zt7WlrjKmU36IxFWqyFndbzbh/IvB/OK2/c+qxp2c0bzidq0Xe4iJbSnDNa2dHwSKOLqt/2csfCa0GYEzEkH/Lo
# DATA OJuS7N+9yQBXAuRvu4Prdp9d+DgYWB1at24v5z70X8nY++qvk/XHm3XnZAEwECMF/Tz5TDUZOJdZbCB2LnO9RGJbA2akak/h7R4G
# DATA sayJiPpv5y9W6YV1T/hnRnMSzgmGEv5aUlemhERfdz0ewAN0dwcM7d3VSw3A9l99uEwfo1TexFwXx70pWWQW+DGxG2PMJwllNeeO
# DATA FHEjgVrJl8YnIyIbOsYR+0K6X15f4UVpe6u3AgcOLPC+spc8O4AW2krpYIyHMBk148vhuGvY0ZNcy0iO1mljCX8w41sfncoVL4rM
# DATA OpWICZCVPpliCo39VI19f7Vzub4ErclZhrV6QMMM6+KVJI8WIFxcMnPjCdRkuvJ6xZxUDVBIALRA7rTsh190nMmo7pQRsxbLGf/Z
# DATA IqHFDT2VPk3N5OXfo+jxl+h9+XOwTX+FxSmMnBzGtL8NIOl+jZ/ScxZcf84Pf2Wg5WhKvCuXeog2EHhJy5TqWbD3tLaZDffOYoRz
# DATA R2yPhaCHU/T/YNT5n8mpId9kxJGzzvrkHyRYABD7+UR49tEDci7kE9dwAIQX5Lqn7yFx/WBaw2vx6vgd8FWmeKZCJoJQt3PUxOCt
# DATA nyIAEMBcaxqRirXkDSdVU6eeqP+C+z9t/5a9q7taF9Iot5LzC0x/Cbcp85MULK1kH5SLk2OAHm+pP0gbgGixNBDuFv3ILgS2ecUF
# DATA 2RUsavFrWPw2IpMHsQRjhV1fJK4WdT3XwwViJhnRrG9C/mLmtCwkcx2nsqCKwVFsDNfaft0xaQ2KORPjBVWjsgiq+IhXIPUMlWHL
# DATA QmXnduAiMJwEvVFdrOhNWY802D98+iF2rB1UTQLjOnSs7e4E8ms4OlJ/g0WGrwwuV7gWp+ycWiqUGXCFzk3nHbasT1saTWwrXTw1
# DATA jJLQSruqaHWsvBICC9XTSquy7JaD5scqneF9KEZWUs+Gvc+YVqzbjVoEzFRmnCGCK9cBhGGbOsnaCyiD56dBfjDVAPc0mkXXDaqX
# DATA r+Gllk270QyGVD3pCkJwNM2L45qGmDC9r/syWr3CeuqvlQFwIQfqLtHZtqtP1NMdrxJHB0fSdDvyWmAIYgqB5Xtov0RvQ0QTHoya
# DATA RT7j7D+1lPNGkdXDhblC36eIqyJlTwUHNbxwzrVFwTgjuuZxLOGYx+kbkwIYvFrJDTY1zTligUwIxu2qPXLzeW96czg4sHjvN5Wg
# DATA kC4fmPR/Ga2KEQIIqP1nFHfyDxQMalBpSt319h7uKunpv0i1DQlLX+GdS8phX2qXY/Xf/yjhIXGOtR3jnHwxW+yICRon8r0kLmvP
# DATA pDrth/kU0gGrMjz/rdKpQfau/TD5YiFgVMHoNhz8KO93zXbZ501QvaDV/ireYIgt4gYQSX1vaqrLG9IZc7BfVjtyuJHtdFHdpcj2
# DATA rhoj4K6JvdkROZchWkhMlFNxOKFm6O55KdnNina5+T9AI8JNWqgpfmBwmtiL1ygu9Q7ieTUhj/53xrsXLsz25T5V2PHcgqEGZAey
# DATA JFeh7jZOOPmSkV//xfdFw8jHv0BV79cQoKGvNb+qDBHjI32PPNFcd1uOAiiZayeV5oszewoW0e99Q0U70Sr2bxGMmGMxNfOWedup
# DATA q33fIjPrqKPia8Tr7DljlpiV0bwvgMwtp8EUkmZj76e73AN3izsW5Uc4WJtGR2z1BzlYiVDsqd7vrGI0H3KzWeAvSii52Es6C5eK
# DATA tDWBP2hD+5mzV+BGCyyAI0bi28tHO3RWjvslvVxVj8Vx4cyxRjhTUxq+LbfbshCNhdcxqhDFejeCVdblSyL9ft5/DBsUvwM+4JUg
# DATA K7/aWK4QCqX3F3hO1BMhtQyOLi3AlazajnQ/ZSA4z1FVp1b4n8mC5ukkEKIakRJCTcfXy7DuXzJ2vgtiFxicrGEpMvLYgP03WgjA
# DATA zx39LJRkjxa7gt7eoNq0I4WQML0XWE9wP/FC6sPAjMv4p2DTXtaW0u69vrMKSvG8pfEvey/RB1MKTjVy1m+CJ8qCm4q4UAlXKPDd
# DATA NGgXgZJa6DXiy+aakV2NxwIH4Oj/3pR9B7qxaKOZWlnpUa1huYKCxXW21olaHX9ws65OVr2VSMIsfQfE9db4kKgac8ZRjxl42oF9
# DATA r7704rjOKCUr4elSUGbTfa+bUTQpvS1FI9T0gLY+3tz6rLu1/mij+8n67idZGIER2aYOtUesuUg5t6Jh/qx3eHapmdQGpu7scFIC
# DATA 1BFaTqMaLvHQCLXUoTp37EqTsyhOOIi4UpwFI678yIefe5e6e8AmGKOAWcmrvzNRqGBodIobjfqXKIpIJbrWrPvhGJzLEZX5v0Th
# DATA +M+kN0PFYjoaSWMDdIyYcXvtItP5f5vWTcXo/YB3FzKXFwVsxUayawrRTgepxra9dXxbVuW7TGyHMVMGhCjyrO6RmIhiFC/2uG0X
# DATA X2Oc5ATs2pvqM4eVeEDn8GjflOzImYK9p6eLfISzUBlFDHixNgqlTI99E/duUBRdg1C5kZWLxQOYqh5qLquCd7F2JbjczGeHN7HW
# DATA m1BRs39zdTVSv0O2bRulnuYDidKGbTkMi3TTNhaw6AKkdfdgjtI7Qoat3Xr33tPRJRRbkThT9C6jRKqcNYp8rpACRSNM1Qumd3Tg
# DATA KvvoXYdYm0V0uWYmScDQHqInZtWyOIsN5Run+QHDHBsav/1go7t+X5H4x+t7nyzwZcA2A0thqHxz9jB8xB2zAUFRzu02BnuhvAvx
# DATA neLOGpSNBW0yTRKBvAuFojoZAi3FSpfXz3MX/IgN05CMLiU7Tj/UdaB3eFzwJGO9uA1RHfuOjR9Ii2Mud6K5ztOPdra39robWw+6
# DATA D7YfrW9ugbJR+kaIkT9e39p4aIvpN1b9AdZ7uOY6uBzqoTeJFNwF4BqKOC7wf+hkDm2FFrxLmx506CrA/gQ+ScFeXmsv65jgztl+
# DATA uvvkw+7jJx8+3Lyvp0I3hAG1IehEKFOWha3tjyi+wczLvmv0QlX/CMkeqn5Oe8/zRgTy20S+rQhBNdirkY0jPD6i+4YLaqujvI60
# DATA CUdP3mHa0lHNc19sG8e1ctJTstCBP18nFM39u7fu+GQ8iTgE1pGiLHRYA+1umQwYkR2ziv677pWS/Zd6V9rcEpVehNHRus35wzU9
# DATA CzVWjkqrVG91aUWLbnB8Osr7ToOxACWpNXO/qMePSVZ3bKmdTByEBehbVyZhMQLUWbkClfo2ycR5hJq1KmjZhbvUvM0CEvpI4/+W
# DATA Lny8NIS5llAfXDtysLF5XAQyWGvl9dtYvFDfBGdziZVpv6yTHMTErkadffRowl8ZbiX6PhZrxaVWAlW1JucUMKp7gHG/HGAsINMe
# DATA GA9JwSy8zBPEQkW8MdfJ24c8m/pdwZOM52HZCSXBynxB9ZBfWzuRbkpkrDXKTioDHcSwm2qxrTefjVM/2Pf1vWFkvaVhRDLNKA/L
# DATA FjQ+YV4oEVasx7ZMSBHysFL3dG64rXt85fiMIProSzeZ+1f3ym5OGgrDUxSl1p1P71aUo9v4X3HjaTtGfsUIOJCO/kHpG7xV2r7v
# DATA Sgh/lE9ngyOgqbzJ2zWH3snDkC3YtoY8VDazK/ZV0U7rDF1SSmUtIcmsv6Bzqkpds2U1jxGnUDuNhD1Uu/C+rrIdNILRimhiaHNH
# DATA PU9tbLp6DFI7jtStbFKQGvoTEyPVmVeh7iO58N24wZ96ZAtnQjqNy2DjWno0Hw4Pj8EJaJKfwJmaTAfPFYHDn1lpVGzE40T95URN
# DATA Lu1b7ju/k8NrtwzQM4acSZ+EYJKmIgZxMb+rsFxMSfI361mrU4k4wOXQ/IVAhLMzbruUX2cEsIBhh56SniB8umZI7tWZsxtUfHJF
# DATA GWFRRVcTF8pmL3YTLhME5DJ2LBwX97I6gNl+6V+YlxjrtfYS/Y+4tFKrNoaDHrimUG7VQwCNgE99gfoTzzNTNKF/ZCvx7HVxmZsq
# DATA dqVu3aerid1LWsHiwvnixagU3b+TPEQ8OErnMS8AagUyjRKfKJLJ/ECNKHmy8zAhzHjKJMuwboTRq2Z4mhdFczmtFIXrP8tBAB1S
# DATA htIRkwDevOSRX4pZw58tgEwuhSwsM7tztV6Gp1F/oniLpI9yR+i60OtHm9M3Hm2tf7r+fVCkgn5MTR3FD8X0TrgsupHMQYVVlGHJ
# DATA EZVtdR4RAumavy/teM1fVvteh4U6nrfCUkcqUg1cSmNT2nLRfvUc+hTV6wXyDdpml0S8jsFdG5ZnKi1Bvo4SWPNRVuLa79Ny+0En
# DATA 5NdebchIwDXdgLYxvoft2HcgryTi2lgcHjSaqxM+mFq0JBaKCX7vxYxhLhXnPmM6YAGZTD3ghUJhPuAdYh43TBYYB3JkMOrnLwhx
# DATA JIvNsx7q6VTRBAvH4zmYy7ThZCfzMIckgJbEHloIt0MJCRkiwemLGWSKVxFGYoe/HfSPWDGDWU3pDTlfVF7w/tDT7yBvLLGqzDvl
# DATA WDE8TK8mRRsapRxM1WCmztzmDIVY+V3mA6LF0Xt8pysdgGegp0jkj3vuoCSr9TdCR5e5qJns5YSCN04IZ8AJ00XH+2gGwBpJ33uL
# DATA LBo01XAL57edWJ7lIkaWecMFeE8Q9zUxSEyHeUMd0mkuQZv6+aQwPw7mg2Gfsa7U9QLVKuCtVwFkeqO2nzb6nCSBp4kiVKhKdA1H
# DATA HegNSgjt5pLxJijgtmWzFZXeiIn3+mdVIEuMV5lzPJQOaKuRXaAcdoazfu5DVrP8RX44n/UOhoiVtZlGE5uBOzxhguHOMi01J2rn
# DATA wcpA+zTZaJloTEgbjgQKLBHG8bLEDEGZJcnUyZU0pgZVIMwzYtPCNdWEYjrIOqXaZTweoCzj+ax9e3WVVdSUClJ8uGv+3HBzPl7G
# DATA RVc6aZKLroTASV7+itw/Gjrm/9VPoz7gFkDnlxqslPIysXf5P6EiB/zQf62OOuaFw+siUz4lTwJhlImQOD6zPLEBUT2KnuzQPRwO
# DATA 3TCnlYQ6834DqqUbOQdXZtHcMlwf31FEIN06iDfuZ5H9Gom/k0lb1MGEVe3YbnuxetisjdRLTWRZtjQPX9LAIvmygL7ieFMMdXt9
# DATA Ln01zjs9oROouKCkk6lrspFEa9jHfNI4Dp+RfUgjonh9J3cPf3fTIApiTuKiSevFY4nlwJNMXzNrroIrzRzlkADfdFEmg/uMCfyy
# DATA XgdUQQSal4fB2Kk2MU7MB4Pqbc5H6PB+MijgVtcdf9FeBBXvyjZUTV0A8DLmrtcJi8Vb1/07oXxHRLYjKaHEqZOe95lNEmW7ulBA
# DATA cqO7LXFou+QgIr2R0wVJa8yV1C7sog55eaoUtIojBm65oEkRPuqcNB3sUMJ9uT1y0M6WdjSOyiiOuIdoTHgK3SZkbi8egNDIMmbc
# DATA F/mZzJh0SUJu0/CIcHgzj8uAvjHEgrYa6CjEf0ZvT2BZ/8GxHHzzp9XqGQIEaz6gEinbBbTmAtWaVt3AtbZPFpYNEgtydzo5wRDZ
# DATA 4meLsoI1E3BFffklokFo11DttgtZG03Yh2O1ufKBcQSqy9AW19MMu8DGQFRXkonLI6R+pnK2fzRBn9yd9AaaRQbGIWRz9mGdUJmp
# DATA sIMyu8jA4amjSBy0CXFLcn+XL7tN9s0CGaUe9iM6OfB/lOz7BhMl13jaiSY5F9WyTkTpQe4IM1aAn+spb3krUE/kHHBsLnJ48Thr
# DATA ikBI9YWaU1kSUurIEhfBRWf5w65dd0m1YIC0I7PsbFbRiFFLRJmi7hXKVHUj5dlEng5DyEpuZRoQ/pq+78cJQCg2RcU/Fou08Idd
# DATA i0BdU00B2kq2YGqs/EV2Ryl31V3/g8tW9Xp1GGnUrSdQKrlhV4642eGsCVIcLG/ap2ixklS9J2cGI64YBL0COZj+v+Kr6HWsbrHD
# DATA XBFej1nFBqeVQtpG6sjwLgZwy2X00e5mPm7wRRTHnZWz5oiGZKZVhr7OKtgY2Fgpdj4FbIgPHdQx9zPjHVAOx041+SM1+jhvYv1y
# DATA 0WopeTpFX4l+lhhUy+bG1IKOHfzjClPlfvp6k6XremPTtficVYnbZbjtSypLI/KFCaJsaxfwVvS2zJjvELSNN2B9J3a0g5iLCm0c
# DATA qJ7G6uQfOu8qlbbqa4zFwFI3bfAllun1e5MZo+x7YZmlqcSW0TaU5jV3dLUmuTmnp8QfNcGeJC6OkZ1YugptMJ6YUgb1Wc7B+eZB
# DATA /rocH1HWnexNLSNpN1xdBxSbpU7yosgFONhuoRYrzRZBWGk9V+AxvTzXWlYvZqSh5dViCFEVaMVcgc4Iqj63iIp0MWlNRFQsqXQL
# DATA auoOe2fjOUZuO0JIyCaXpCUBqyyVSqJ3KVjSleWWkW8UH6rvN/BPxUXEbdtR0bqXcJNJ2bChpVIpvybEOBvUzkvR+uwxbUWzengL
# DATA Ekto4GH6Gcy/ABY0W8pZ680gbqJK0+uZIneP9H1qGZdX8uKsM0zho95EXp8WJU3IdJbd5/l0cHSG8fFMilrLqLL4pmuWreN5m8ZU
# DATA XY4KuBVu6Z6SkZFe285IJpBVKP0td75muLPG84l2xUnk6NWpc1XHx0hLKjIIOwFVLmNTD2rpzd5kcBOyI92k3B0peRlAG7QvbmpE
# DATA 0AlgnVHEwHBw0Jzmf6JE5FkTzYhdelvz3iHL/kTN+FC9O9eZgPp5r88prHBqT8ZqIsajwWENdP1rtwhj8fQYUjcFBd4znwt1ma87
# DATA AWscd7gJ/5D/m7Z4vZ2BKkOxOjVzReSezTbl2Mq4cqfxHCm5J4hVC9w41ATHPzoY98/cdD26p6jEq62t3rqT3EjwHzVb5QmivORq
# DATA UK9Axoq81SlfqTU4vFWl921J3rWD4uFYHZ91cN0Cg1Yd0UEqEkqR2shqmFBRCPo9tOj93CSPJrdsQvn5+tVPX/6a0Fu+xGTQL3+H
# DATA kfdfgRIxcifx1oB5EO9TVEg1wf5YpeGilGIEC6ak9mkeJltHpzXFGFWpBFJnp0Xy5Mnmg6YvOtYovQt6skGmXWz/kIOq7qzeyarI
# DATA wvKbLz7o2vYuDrMuprzuToUaBj72pbleYYOE8EgWwzyf1G4xo4xrfTkpBKEi/NYD5iH8Hq3n5dX8yct/Un//3cuv2QQMmRYIqy/M
# DATA 8h2DXvi1SV2ps/WRufY1zL7XhJyz2DTwv1rcoa9e/RUASPjJNWF0MXt9yOnK5S5jhf7WBK9BMQFwLHQjsInt0SdB0VdSCFDwBmjJ
# DATA U09rjp81yZSGfzrqanwCClUbbBWpWPcyjXTcVF9dhZk2x1BFG2TJKsBm1SBmLsz11pAnqqGZQ9xskxx1WiAHVaXw7+b69Nkcts9j
# DATA fFMT8m272+2PD7vdTHzZBJ/LHn9SS03PUnDsGINHTXtfG7WMTUvntZNeC9plQYxG/RqMjsYGFjbWoLplUhw/wNa1H+MmA06vxLi+
# DATA tIzGv7WSitNdlFf4UurHcrHTcmW1SgJrGKnT1rtsVFJ15XBbbJxQz2zdZTlllqgLvX6ye2VlOCELF8PadARwl0x/BfoSm49P5rO5
# DATA usmeddURH86LwfO8+2w6nk9q8Y/jndKl1HB6h7j5UtICzNSaAuyuEuXaqZMBJV2yfvAJq2ziCJyuKtvg0cLdn/FGilqYSGzx1Lse
# DATA U9GhVlaihqLVDlVfu3E7sIEbA7wQ2fQOQB9SzwrFJqbMia+JdQPEeBvAw35qXBb/gdJFLXNo9GjsYrnXPNIGTE4TDpBAiEhXZkTj
# DATA JnNifM70uDnOEBI0kuOM20sEZUiokQr2ojspMc0G4NvNee7wE7rVu2Pg37QI/IMv+/zLRjzyA4PyJn+T4yD+ltmTwqR3IMT5c+9n
# DATA wLPVWmigSD48W8xFCipnVRSgqcm/JPmSFQjyL3MQkjb16HA0GzoiiOOO4PFLutYR4R4DixsXdPFCbSE6R1IK9lqqJC4423Uost29
# DATA v7Oxvpf8mH7sPPh0R/+9tf3R9sOH25/WKfW1bYbudkXzqI8N2FbViE5TvNpBC64Ai6NpHsGLGvynzk8ebt//XnfjM/fa4Eo7kUBp
# DATA 2nN4Q+vPT5S8JhVTi7agVjHVk3xUQIxCrzgcDNrsaQyW0NGsfSsDAUItbBedSrtd3P3dLuzebje1HtrF4NlofoILDn/2hs3dzY/3
# DATA NnYe1RP7+5Mnj6V3IT2nf2pUQT0Z9k4O+r3kRreVkNPrYFbTl0tHUCWJRsqVNXmdMHeM7+VndJWI3KpIfN49U1z0ZOPFYCZcBTxA
# DATA 55wqM+g+9zm0A/c5t+SJ4ZkOKH359/aqYS6T5t4ReOtE3U4XuJoivKiEPBPQTL8DMCZFzf7g3/73e/zfSW/6owNFgyZn31wbq+p/
# DATA d+/cwX/V/7x/b9++885d/Yyfv/PO3bt/kKx+GxMwB6d81eS/0vX/zrWb82J682AwupmPnieTM8XhR7dXrl+/vpP3+op24PZICwQT
# DATA RDQdDJlALU6RzI6VNP3sOBamqMo3VS0rzC/1nU7/BvMoUCygfv2Zfvosn6EuhX8CHttwcKB/AkfRf4+LFfSZgku5KqLZMty6dJGp
# DATA aUxRbP0ntKn/lqod75nTV1dra57OB33qAxNf3QdUMiiOMe71FZM6HKoBJcYtgDQhRs1grr5q0KyTUfILRF8r3sMJiFUTE4jGGPTV
# DATA i7aItSEPKhQmOJDPhoSsSC9lX1FOT2WGLuBpxaw/GDUHRW82O6uFfp7uCNJH5MuciBBCVe10AIEgJOWPR5gYvUcZbE70963EldG5
# DATA S7z0Tf63RsNGfkcjJ641GE3mM/3STO/WWJuVfRU7KNn0O9a089Ao4ovedLl4De6ueGtXEtAETF8g3p4Uz9T0q+Ogtnw9GeWnqo2F
# DATA 8wMNm/rVHz9ExNt7cHDwuBxRQB/qOiGI0g5mfTKwPex2B6PBrNvlnpGifvyF2gipg41kDQ+kOjERrdBXJ0ahWRweK2lA+/mekwXE
# DATA QJVcGBWrDYEFO2wTTrz9BWt0Ct5B+EtN3vSM/jya9p7BZog6vnpz9EQ969k5QNl1PJ+JM6Dm29Sta07j42m3NZAMmrBs781A1269
# DATA 01xV/28NBjuEWGsoAz9arbX0Ypke7+Qn4xnTukJrdyhCh5a2l2DFye7uJ8lsPoKRwWGAEqkM4hseNXEt8S9cUFrB5lTJeoMJpg7h
# DATA lXa/4n2IHpyfNT4aT097037ebzyejsFpNrHLKd+qv+CdnYELmjubunCJCeIEUhduh5YyfIkDCqK7PX/y2BkgGFSdgRGFHdrVDJ7o
# DATA GwDHUDjhaAhLLeYF/IwnGFQtgqNvsjvejRtyHp3crHYx3L3AZffT9bnq4XTwI8aiAGXzh7m6WE+RptnP7aWvNwOIV99fHI1YpYiZ
# DATA /FHNP9Dssg4fI12EaaE1EXctfJs1uWwWH8d9iB8ezRp7nGDDnagXjdPTU4j9OWmYVinDjW0xnFnHbUPxkFxRaNhWU4hLrt0WGElw
# DATA Uj/e2GPL+lq2hKe32ijhDtsRuwfmByy4uHVgAtvwH0O224Z8O6BDoT0Mr89iX9M1HRmCto/eWWQg1egADObimCdv39LGSWGjLDNR
# DATA QjYQrihL3k/8bxdZDn3iBSKc7o0iLWN1qZ0+y0scFZktCzur7knMDf5SBkPjB0kSRNTSV2Uxdo+TrNHbX17NQOPu3PpuPXl79Rb8
# DATA 5zb8584FYdjyhn0vuRVvWpr1FA3RH2Slqx9gQyxaGNzMyVFvMMz7LeQYiXYAt4PIZPBmZCFqUXtlPdmjzRuzXlZM3u99VtQnoxx1
# DATA yTwx98CEDM4zJ6roYfJ4e3cPdgV6zPpRrdA5dbs7mVCYnDXMCQUKvqknNcSrOFIbfZY5fiXFfAiHuD9r6hsLol96VdehADz7kWq9
# DATA OZ8dxtRipZUNijEQ1t6MKmsymkYt/QGw3rdWV1urq17QDNXVnP0IrFLx0EPTHJfVtdI37WiH+XzxF71Cl6j5pZu2z5ntL3dVdfoH
# DATA wsY8ep5PlRxagA988SfzXh9kuvGsh8rjNgDy9AYjskEZ13i4+TksnoAJ8NpJ3hRaHBWALnyXmapZnQ+HmK6oNk331xs/6DV+tNr4
# DATA brfROb9dv333Qn3jxc2Xyqck8vbHOTHro8EMpfe+zfyU0Dx4G3Oaqw8xYG5FB9/Mi+5Jb4ICCt2JQEBZv7+3+f0NNICom5e6O4ED
# DATA Wfpgc3f9w4cbD1AOG5yo+yQ+frj5aHOPnuYvJmBXhKcbnz3e3KGn41H3mHLk2ipM1lo7d+zKZNKp2d4tnJHRF6Px6UjrBRJdE5m7
# DATA oKd1aAc85EEHbJsEbtzFAoR0uJrVvRLwWXc27R0dDQ51Gbmsq8l7bWoC/vju6uo7a9/97q2377xzZ/W7313TtxYshT2IFFo0us0R
# DATA em4n3Au1d+dwgy3MIoKP/LMzlM0iI+vC7p11dTEaRDoa0/M0a84nEyULWxQ+XZ+5oWxtd3c2dhX1VWv5YP1z+OfTjY3vwb+Ptrf2
# DATA PoE/Pt9Y35GXlbKFKlRr4ynEGWDzie0W+Y/1pnDoEMahE/QIuAA2JM34ZvS2n/dMPQZ8AT5LDvLDMQCAmILyGHBqHdpx+zCT+3pL
# DATA djpyt9rH2CGzu62xw298e6v7yfbDB1D/WZHoM3AP7ZHP6bgCX+uzhtzc4ADtPj+1dMQSKPKuMDQKP8fVlug9P8inY8VAe6MigVBv
# DATA PLAM3yNJRTPZeHHcmxcY/HF4SAkjTtTvhBpI+IA3nQsubOb3236j5sCp2VwLUjPQPOOeshRGk4+LeHAgLowpVBF7QM026Jy5yNy8
# DATA Ra7JPeL5HvpLtqPnliYdKrX75p4Fq0qO5rM5LtUIrIVFgg7YVq8kr9exrWqtgdDtij30pACPNUrjqQSa5Edqce8peXmmrvXUxZPe
# DATA WaJaHREv6A0RZyUpJiDwa9rRe4ZuySsOKz63bKvFXvN6i7d4DQxtX4cLrJUz6DzQq5QyEVoaxI+1ZeeWInaNtVuN22t7t2633v6u
# DATA +r8fBLA1Kff0IazmhxD6rNpjEu6829WEo2UmFrxnkIVtAn0c9Ya7wNcRfgzEVcwNDw5+NeT3WRYA66XCJAi++GYkihQyFm4a41yk
# DATA fe53e7M0ENP29dt1gm335058K7I7DxCmyLbAz1KZP3IuiGkbwixqXCpLGmpNnw8hqhlnbfxD8l0ojnv98SlEPRdiGLaay5DvCWh2
# DATA DsfDljgLLHKh1pVBwEj7LNws9HdK6sJ0k3UdNw+xxDXba/K/wJ9P1MKB3qkmhqI1fXaAj/UTLCmH6hUvClvURUrRfdOsj+czyPTl
# DATA 3he0wptL7+tayP+TRumIyVB7JFq4WqNt+mbVkF56HJut2c6a24LuqXsa6BqSuTkDoI/vomyjbvtUAn7dvrVMnx/rvhp9rCOqSjGV
# DATA g9LUnyiqTnNOzu2STj5KNEQ4RYGpIFiqeM+2xkm4haVmV2aUFFK/A9FUrtW2sqxwiOuq95p4ZE1EyBXqVI28qf7cb6x1/H1SeW1Y
# DATA u1u/ewfuDaq5bJmFkdgBpMbV+r5eUhyDmQh2BOmMORFd6DXNExguT4pV4L7DgOf5QXh9qxvOZnwtMX8r38TANjPq530ezXeS+2Zp
# DATA EiUUqc0yQxWl9mBM8udqDKfHOdV/gpob5MA9wJ0DZy2QYPhCjvdHokSDfNhHKdO5stmDE5IVl3IgNdWjtfyyHmNgZZyrY4gio95T
# DATA rxySxG/0vJAVQW8z8L8FqUa/RQh+/76Nk4+XVoMnH2Xf65h77prkUKZeWSQw29m61eQMno2QHZ0XamZpJ7iqjcLJTl+QPwyiBJrD
# DATA E2XiCAh8ITcUcDzbw+hHHSRauls2IE2Tny40WutNBs7VW5NJ9VxrdWuofYJgWYi8QTPzzYOzht47GKfj0AQQyUwAYe8oB8OYNRNI
# DATA 8CJr+pTBGcZK6mQrtTAvNBS1LGoPdonH0DhMfBbgMqmjpWOvCtQzo7wI9h207Ox3KLNLHefS8ujx0VGRCzX5aj1ZIy8It1KN6bdw
# DATA rj6gGttac0g/ESTsD1G4M2+oepexoYwbB7LCVwTUu5/iLzdvt/MCNzd+EQbHQEGrwkGkKcgssxxVxeln5wONfKwuc2iIxhW6R9pA
# DATA /bCXIGBoou7dg3E/9WJLwd2cEY/3uTedMMw6VDllBNPom4nK+/1gTsaSnEUxahrDWwuEToQ+mEziXlBvPgIv11qsH9k9mgt9d4Ef
# DATA zoqCTIElEBYAl8Tt84ESir/wWaEzIdBNUc37sVrK1CnanVIPm9bIcn5R77Wge/FKN7AKvoOC0jsH4xTrNDC8w0H1Z/+mBrWsITnO
# DATA eXAtfVp547aoDxcOxcAiGiiRsSKtLhkDNsm/dD6bzGdlGc7L7MnkDWO6jNoAWIMDsCWreg7G4E0DtfEgbdl2pHFF18bD59rwZ8oy
# DATA RgwhkxcMcYnO/xqMrp74ADKDI/G9HBS6QI/OauKt4gVQf7aMSlWNS93gE7ATnMFFxpkAHU1ZNA+PVYdqgsiKrvF2aoOvBI2fnnSN
# DATA t4OUfEUxhyOB/V242xC29f0nu3vd9ceb3b3t721sAXHdAcT4Q1gXsEiQeTgxKbq1irjtVPVofecHH65vdZ/sbuxAsl7U4LHOtNdX
# DATA wpOqwbj0iETCRoyPV/d4fXf30+2dB7I6/Qn0SUyOcSrgn4ZlgIRmeAb25SYWNceC1RP6T3mna5nWLtgqj/wVZALAQ+hSRcQX8Opf
# DATA YEC5VYBFGdeARYkGfQLwNJY976cDT9KQlxHYhlb+abe16zl90cUKreBD9WeL1cD0OZW3Nyo8L1CPGFFqtwGM1RUT9L1bbGLsH7Je
# DATA zDBqUdjqZKksWFjYtyKrZlPYRkVU76R3BobaulTtutaXyOTwQ6vv1G7Y+k6m7hZwLfOtvhQ25K4uyXjiQV33Scj+IV6IqUzKXxpK
# DATA UV9adCFTZbY07xWUAKeSoPzI0t8fHB3lCN1HN4J72OhYzRnwEiXxetwY/fWZ2Z6n3BU8Fjz3qZ589VD/KeOsWtHhXmRBMKo7DDcm
# DATA VfuO1xNw4Ch1I8fqcFPZLnsH3BcoIBwi72HWtmSR07nbQ6171DYUJtE0relFKYOWYO2WLdOJSKn3MGn4h3qCG/UR5sj0d+6FVuqB
# DATA XemIBYVWcm6FjAuQDnv9M/VQ3WAx2Hi+f10vyHXKqTbXcCNQXOt2KSPOoRJP6NMFn4GiTrHtWcHNU/ezi1R2EZU36BXIZIMy8Kgq
# DATA Wsbw72fnheOCdS2iYY+nuerBs+OZsZtLjqju6yQ8N5MdtHwkdhnc+KL+9KyrhB4/uCN9oFZPPTcRomSYJzIYHh0X88HE/pwpwgpj
# DATA JqfO9L50LUZj/uxYHRLo2ge40xP1AbA5tC+cgcLa79Z92KDD8vFCcKHoDEsfoJhn7TCosDuoFOUF1w9oGvGXzUCFkCm87vKihsQA
# DATA bKCUyozJROeeNmNHyGI5XbfopdW01rrURpBJo5e6UncrT4IqER7osFqKHFTDtMzdm/HWvpOsW98ksK8o+Xc4VuyWdUyJAekhD3R0
# DATA JAYAm9HhAJDnEZo/OVACan94RnfAZrQhJ1b/9ac4Ps362qu5F7+uYl7lR/k+j5e02RAHP4D9Pc3h/E3MOZ+N7XxEgR5gqxsrSNrR
# DATA PCEcE6WyXb7rump7Ziorj7nMLWbd+rav2JBiK2bYSHY0v3Yg02J7r4RJ6gHwGe9E2SXLwhH2KLh3hMGxMpRZHDVVyg13P1m/9fbd
# DATA 3SePdtGvhbLpcRhEszjuqZe1iYdWfJy/6A+ewfFENU+CzGNCqVjV76ejlMxBKAGjPl7c3J4Nxwe19AaT/ixzeShR5D5zMZ6m67yF
# DATA rneA1UnOKAuZ51RMu7U5ZeghFLBcx1+LhYyuN0WdNZm/7iViulGvVGDTc/UYrO8sejGfUpIfHdNxHw9VGoUluBIiQRhkjfIQONSm
# DATA PizAvUhxQXai35S04l6llmqJNAfLNoBXlwZcXTTQAXrOceh5e03d0GONoJQWQgVI3y+tO7SViddl3VHiSYNA/mIR57GenKGZoDy6
# DATA PfhA34QafBOq+lrHm0dDzWGnraGW3L0DwqO3V1eF/KDDxu1kt5K1//cn/8vb4AdI901jU4zc6Ux2JI7QXRgpuyiA9ZJ3ERHliu7D
# DATA f7S7vfUAIdVLrypEcK524zBPDZHBPC4kVaJ8CXob8tJrCjOXIADYvJKGAa1XVdHmcCjVbFYelLv230Psqp+N59uP/3zn1p01L/5z
# DATA bW3tzu1/i//8/cZ/bp+OkvFICdMzRPfq58mzeW/aT9BecS/5Is8nGOUEB0zxEAR7QL+UM+sD9VwdSCgejQTFGx5nshMhnPyEACNM
# DATA XKY6iqOx/jGYcJ7L148MPR7mL+yP+WwwNL9mPRPraZM+mTjS/GQCpGJlZQ9cDBOdWRT0xISDiLOVruxsb+9pTT0BAJtyDYRUNKgp
# DATA 2cqDjY/Wnzzc625/urWx0+Uv05vjycx+lK482dr0aiyQKPX537IGmhoSLVu5v721t7P9sPt4ZxtQJd3a5kenN2VSyWbfrxGWaDqG
# DATA Hu9u7m1ctZaCBPb7Dzc3tvau3JXhgEICH61/1oUKuh9+vrexC06RNlDGvITnSoTGKezubXyG85um+09Gg1ln5YGQ5qzSH7c+a7Nw
# DATA TVcQDLc9ymen4+kXIB802SOoD1kupnqeVyiXVPtEyTIDNGBzuZV9TunZWQGe2VYXRshGubLxIj/cBbfDtjmTfB6Tqo1zE3ulaLeG
# DATA J14hl0rsJnCqtpJ5VvY3Cdu5s/JpD3jdh2eRjqm50Eu68dHmZzA7+3YmtmAmMNax8xTyQw8h4Yx+pJjpAazo05EUigl7ok+TaErA
# DATA CSraqV769cePoSWvofu4skVqNwh36SjdP7dfXrh9of2Q7N1/HO8Ix+NyMTJb2A5ZI9+NMCMcRpU58LnkHBHLJIeyB4egATXjKg57
# DATA E/Bh7ZLMTQ8rUg5T6/hfmZBO31J4BzrRLcbV1NDI5mDSdUpiVr2Byei34oaUwM168GKYI6DQaoJpAPDFoOjihjnsFTP38RzT9uIN
# DATA yr+tSfDK9YSLHXLI7+ZjqEfN3yifSVej1DG/glBIbWUmT6daWjBmqkpMAD2hvuqB0jvS0/VOBkN0BR5M7mIUY9pKyexvUVwHk1S2
# DATA eaQOAtnlB9C3c6TxF8n5+UqCaeZZtoTfeAkCqRHUVMfjsZY7lUg5noIPVWNtVd1DwIp7hvttMrunvhocnkzo01xdhxo6+uuHc/V4
# DATA om48XOT53epCFxe6R/CbOjQYHOHd//pwfJ1bVE/PaR4ukgL2RXKOo7+w7/vT8UTWd0SxwyVj1G+rR6lqU/8HREUvHKUJxqmtTefD
# DATA XBvjhEEJDlE6OppR7AuFH+MHBMKXwwNcD3063W2sa2rSUmLgHyaWKKu2SN2KxIf+bt4hoAetl+uNyHsVk1Ynqm6qToMC9UYFXRQh
# DATA XuQo7efoCRFuq6eEPR3rOB5B2qEpKHdwysztTg+ncYj/PcL/pkyoRPtZ+EVFWc4wdqgui6eDUX98WoMQWP7beAuuIz3qm1GrXpI3
# DATA 8uFwDA786C2oRnU/nyrREAkGyJEQT54wuUwOp+o6nXOycpqX115+LBpdQsrJ+hp74Gr7QFAVNW1b42R8Cn57JEsPwCyNbBk0uopP
# DATA kN1Zc/ZCEb8BYNIBVFnTEmolYfSm6KX6x0+LG/b8qx9Pz0Evg5OgLrCKX4Bep/lISZWbDze3NkqTb8ampsDJ9iY9xZ3B+JEL54zV
# DATA HmIHxZwmRSTNk4m6zOORTShzDU8U2ljAlq4xIoiWoB11VtDBSHS2rKYEfi3b9DUXAQ2SaCTkiycovhmsooNEBeF1lyW8e8nRsPes
# DATA 0Kz5niJ4T0UgPNWrFjiHO8fc5ybEJ2aHk6SPV4p/bxsjCirrysJDTAQFgwHp7C1YrBS2RvouxmdepPHjE10o2aiapau1yHMEf669
# DATA fUJ90MRGwvKyiMLOSABtZ1yt0KG7yrtKShs7+dGcwssTLq9DI/p1vL2Npz30odI3uebJF3B7moByvI1NkbcURqUqkaidNnEvNmLw
# DATA xB7q3lHfou1B3R7aHrRGYybRzbw1bk+mgzQTTgkTyGvLWGhihJUZnjkncFyQLzznMDTfeaYcVYzzlNoSOhcnYjtSWvYuIEzUEGWk
# DATA uyhPNMrVKLK/u1o/t99cpEEqZ52bYSqqduRAeS95i2t+S92O1QF6alK4Y0c5+6DsIve9fYULaj25UTVE4DmKLshea8+OwWjmhKXa
# DATA IvDr7ttv3367agdrTwq6XgnHSdVz8OtCbUXz9HigOEGqnrlR0OpBaaJlmozAp08/p30fvObgD68Iuv1FvgZCXMvUP925GsM1RKlS
# DATA V8xc/VpQHqMu/zBZHa/eulU1P09G4O6dPPno00Sso65XhpdQQzqFp1B157Meg63oQtQNn3/B0+Zud3N3Z+Pjmv5K9xVHIx+WDNj/
# DATA Lhzja4yTg8DsQNBGCFdPSmPqTwL5mjiDhn4Ze8TaLS/TaVkdNR1+5lq+3Wga9U2h7r55TRxilGfT2gctRRqyD/ZXG9/tnK/V377g
# DATA A13nIWWVVB4mhbuF+QXmoxO+6JO9uIgRayY9dBS96FTiRFRj/TJ0z0s0ATxTHUGCGQduN5/ojGAxhUpa+jVki1jiK7TZ26WIAwvZ
# DATA akVqbytGLNsWh07iXmCOsQyQvtPBsHOVJ/UbGEHpKOJeCt7O4M35htZcJhNg5arJoQv39DrxuyvyMaOuhbvAyfh57jCwq3IThsRt
# DATA WRJRoYTRggD7H2AILTzKQusoOAjQO/h1SzubI5OdxHgrfjUxLNU6O1Aty7BYVE/yNNFnIfv474dbmoHGOYhZT3UB6+o1reID/60x
# DATA VP8dMrX3gaddgtXGJ2kRqxVWdMX4EHzHiSp96qvT71MzTz0tNj91VNiPcSnYElEDhtlrHK03Pmq2bnbeyrQSu2Y5qeKtdfsr+yDz
# DATA Wau/KtjLhXMUTk4l6/V3kqYO2Nj+WsfDNQL6RIKF/eham2kLXPCJgpz0JoTZRNXc6ujo3jp4MeEX3ulffjQH+XAM7vOzserIeHaM
# DATA 7veopZEu/4rmxqwWTGstxKG695tAgAj5dRjHjdp+hLF1xMzoBIyS2YG5M7VR/ulsjLxwdJYaVqT+mwnURTQTyYO7kPniMJgX8Sjc
# DATA tMULuLvHaTk8UwcffWOM14zbGYfZWXHhkMYXSCeLpKuw+pKpWih9uLHcaNKT13lzLtD0HpyS1sqle+TNMVjY1MxdXJYosVHB2NPg
# DATA fl5nJ0Y4sOp2z5JMlom7e7ZyyYW0m3GpBE56u3viVmSWWQIb5r3RfNKdYMZZQpTUDpOuekO9M3ncZY4sCqIkbVXvoBgP52p6CZig
# DATA 2WTjEymYZkUF0z7SDIl7hF+1YJpnxxcC6cOkHEdojxtT8IUucsrbxRJDkZGWqFMRQIRYcm1bW3PoMW+eZ8jNuTWefQQeHxGX7gC2
# DATA gwGJkN8/3PpeDdoxvH4BgQ6mgIUsNQumnxcSngNlLBMgaWcGTwco6aZ2MWUPTa9Y2ADTZ3Bina4bcUPHKtXC1jC6QXaJwh2cSszc
# DATA fH/vsyyLN+tX4chQDzZ33DmNV0Jx2F5FtUAac2qC6dIPkErByNbkUxauXPeLLLv0uiLnlYsTW2E+rjC13llFcFU6qxTm7nXIObDB
# DATA AY/wgXi6FmyAk7Fsbz383E/HYn9vfQjJUxz6VHFufGDTqiwu04OYYpkPL3yDpxY5C/xnNK5l1fJ36YqLo5BEd/6yuyOCXbbcjvCI
# DATA nUBHNpJ3jULBHRxdDi2HotnSzd+XO9HA43o94IXCq0UffVrVbXl21HjXAl7y5jo8Hgz7U940vP8qOYtlyZKDhOIYd4EjRHUzFsdP
# DATA 750Cj8+U2kefW8W/HeQe4B2YBB34RvBWghBzIxkA0RlnqrIwDmdW99REqovBmbOsRWRdzWA0R8WeNd2si8Ek4hdyFukrvmofjUFG
# DATA 1hfzgpl3pM1pbsI68bez2LqELx4oQcZHlkUtBYM4lVgBCGvkMgYAw/2tCcDJ4+B2Cy2gtdiGA4fC+IbjM+UQU3Q/vEl4O7kOX1m7
# DATA e/vdOxYeAD4LxH2flkHnJr3BtMC81kUMXldgyjNIT11jsowwiC7clgzXQ1UssRMFBgeZlCldPcan+tpXAlkCiB8HACuAWDKYlrmb
# DATA kZj8vsYHkPOhi0PvgtdMG/90jriE66Es7AjZs8yuEKPwHabUI94U6GxAon8N/p52IfWW3a9onDfPq5olQX+ohqF2IntqFUmjgV9T
# DATA 5kuGbjildABgynO2Hx5q0YmmlYyDXWlxLDJnkr1NviLES8cEIVKwY4s72D9UIsHPYLOmjvuXVlFgLToJZyczqEaz3uFxl3EoxYhQ
# DATA PQtrfpX53aHquPbKGQ73DreLnn1Z3AST7hOaWWffopqt1u/eukj9bldvOx62/sZb9Dew4KRcOcQ4War2JnkVpOoPbpX2BIpEEJ0F
# DATA hTHSTnWtWRynoTRndHYOiaMaHKrGotqT0cDEqwRBxnqpuAM6QKjfkjowAssvjYEu05WIUpDEHXTmVJT0W/isBr73ilUVMlJLd4J0
# DATA Ust3UHeoBnweq8djchthf+DnfusW4jntp16swEGvOH46YkehpJHPn44QLcihpbARqRpQ0SGmKsgnAFmaHyap2aymDIyLSoBmIItk
# DATA sqSxRCcWgoThVtM29e2/3dJYf86GQKQStEhABAArD/lzW7V6RbSMCsF/dSFQZBSDF+zYO5mPDmdzChs+PO5Ni3Z67w9//N77tSz1
# DATA agMTyywvJuAHia2q6qEOrxS0kiP4NLqoOzdV8M+qYTGGTcKhsJ3EP/Xcjc5bKaeTiV4OS/6HHzjL9h3GV/x3qMUgjBn4/T86v5et
# DATA Hzo8noLM1YM8UTCg9yDNBSo19DNTcYbPGUyRnxX+TbN0m3hbhQ+6JXGX22n6GCnZRcIO1wzFUheIYQEkC31x1QM4NofkDenhkNl8
# DATA uPo9Z79Vfzbebq6tNVe9J7eaOhDwQkJp8YyAkE5aCXqwv9qB6nWXxYu1DsNbK3qRRonQ6RTE4iniN/pRCehOt5ki16lpIjw/Ou3q
# DATA gATEEzFpsc300FML5MOdacEQuL0MSY5unBHI9PDeS2RJdfO7dUkqQROp4zgTfYT2ZbUtvw3TXf5cQ9fqaYXzd2jSBftTuky/QEak
# DATA BEYYddqA3xxormcX/m2ASgDYHM2jIkOz0qLojYtlNaCjBttWC2rmgXvLIxz18xdJO5hj2g7HA3RjhCLvyUVpuTiCOJ1YDLcejYx0
# DATA X/DpW2C0ddZUbEpTBDcnfrrv1Ohj9FH5NncxbkUwA9fXPKfGLF7hmlnycqkBVps4dLW3uMeTPfBCkvocGDvdTJztGpZLfBTgYpBH
# DATA oa7dDDZjAAAHPI2lmG30Q5663aJ+qOcYQmcyVuuDCKuk9zsuTKD1wAOu7zJSNO5NBuQd1/rmbgkzxTC+UPcdW3nsFmDIjlM6atYJ
# DATA SoUXCB+eVS3Yx3MKjTBSl2kcYEmRMws0elNxGP0XB4AFJH9CDH4WbQiQdflGZG4RfgyhhvjhRTFXJzyG/rxEr/dX7kpvBHBH6io+
# DATA IEA91GroDqVsZHqMPhg6N4nMLa0dSehq5hQPIJ3lDYn8ZxBpVPMT9jJ53zqZOKqdSUbxF54/if5a+LDA6tkKF5mcRZYRmOfEGYOj
# DATA w5TL4yCj1agpytGkC2koddNL1O1HCoJKN1DQL9jCeqUsGh55OEQHUTaGWJIibJaEaCZJtJV4KQAvTbFVeYSg3Xu2Q2OCBUpXonXW
# DATA YpWmlccfuUeJBOtud9NHRqzgsywOEXaTTvwl6c7vbd5Kt4BcYpO8DfkEaSiKQyWYaI3UStjL+NS5lAkjzu+BUZvJBniWjMbe9vL0
# DATA sGS2LjTXEZ7YOibyZPwc8B6MipxAZsQDcPT0tQMytrkO3kNaQzAh0La2qwkWzAZ7AH0FxptljobKRZi2fTWqrMGsxMfAJKsdo4Eb
# DATA el/jxUJuGCrCsInagbqJ+L3T2TjVDbvukBwzOqQYgK6JM9OOuMLqovUkH2HmqowNCviDlLNujwOaQ+uiRTJvxmuL3DmzrFLgwyU2
# DATA WV3Yi55dfMS2NiPWgg18d1Pnb+wPBA5lGiocw2Xi0GJvM7lR7mI7GQlzwPhhcecSh+9xphJMtL13OKFTgbDtgUetof66W+3Ejade
# DATA zkUjBvrlLZ4/Qrt8Nlg7y5YCA/OWjiLBY2unqSyWr1wz7ZgAfl7+0rhgCJG14e8uszgOwQqXxneG8zXNLooebdCu7X8tLfEjLPHY
# DATA SRcqZI7SS3j1LKwt3FLstsc7K+79E+5ZPeB2MAnLbEh/XWuByxz7RMU85soc+664hT0Xw8geptm+uXgrGxMUjVdjyhU+Wxz2RqUs
# DATA UfPMumCFS/DTFR2+5qeNE1wnuClwQ0GTjoHSWMvh3sNGyel4MkA2B3AdTdA/IoZVDX9qeLtmX6Y8Av8OxXiCWrku6aocd9Cd5sPe
# DATA WcPxrm2Ad20TIF1T8qFquqiG0nk24U4YX+9FrlHgQ6o9Ycs9sxjKwYd14D9rg4nNwQnxrWkzRWlA/UAD6oQkgcEkcOWKqT/LfLhs
# DATA bXgF0f0AXzPWet1B148J/ImaKCohEoQ2KQI3WzQtuApqtGyDPuJlOR9MLpoQiLoSpll2SDoWryd3Vr97Vw7ZCG5HqYFgeToysCuP
# DATA xwVDrxSgbFENJY2jaugVt1+S0IawE/6EKap214Of0M6NQOKnFaHDtQ9aGD38Y8ZhyAJ4BxtypVb9IgkZgKrehh7fuXObY44TNjwk
# DATA 16eHjcOeqkIN16utoYpfdyg3GLYVbX7emw56uBq1hXHPaptwV3leLhK3P1U86yg9nDHVwaQ87CdB6TorR6JWKuw+5jTt2r0Ep0hf
# DATA p3m765f+TdwhHxDNljJMA9Cm7HytjgZWnTrbb9JOWGRz3CGF6QSl78rj5PSw3faWw0lyJJt1D6E/CY5RahD1tMPzJbkzdsSpKIx8
# DATA LpqAc6CY4j5VgkcolFwrehphsOA8dtKbAh8Fj36iH8jtkS+YPdaCneVrqYpjNcmHhOJwkBuI3fQS14sjJS5Ak8Qbqwyu1B+1DXUw
# DATA 72gQkC9gcL6vDZUjXojQVcKNC2eVewLvM5HrEj4ruU66IgpgYCW+cFJm0D7OhxPH4O+4DFn7j+49ly9TdtTovWtpjCLTPR19A9B0
# DATA QAygcLDLrleDu6nOoHWDBhet4BLwb05tWezg8FKVTPOS92Dq7BJrHG1TeIM50mipkLey8u89RD8ppA7HhwbHgZH1jg5HsyE5QKiX
# DATA XXbZ1e3DszR0bTNFTfaX0HnXlGEP3vs7G+t72mF358GnO4ucecGKcldbUdygEc/51rb/+/a8dd2gL+uCC1MGmM165qS/Jq5T8whX
# DATA UPon03OYr+7GZ7b4GTjaxSEqAPUC7JTOtMV1fF0KX9GhKoXraaWfRi3ZV4hzLQf74WgsfXBEGHrRwpYGEBBniIx3RalrqSjW48oI
# DATA 5xvwoZS71FXDhA/RlCmKT8FqtZj5rU1Z6Oydrr16FW817Std5aZ2ZbPeSoX5Q+rZhPLVWBdXglf+9fUyroSX0MizVXVrLB0zQy18
# DATA KGbcs6EtXwwUsQ29UR2IpG69+vIOt35/jbNw0srOk+/rdi9hTc5+MLRxaHUwQ4CdSn3rZFFfB/y4bhNwLG8/9jdr33eykBD7vudH
# DATA tW7Eus/H+NOizVO9gSr2SNVEVu6F15zE8oksn8xIL8pYv78rS+bbDT8tbHhTSKmXxmK7GnnmnqB6qSwKdlRLCWX3cDZEyjwoNDhd
# DATA Qwl0qFxcjL8rhDMBiJimVzmoUu8FzuNN0G1+kZ8VNckhYxyjNAg3Msyean7UUPcqSGTjNm4DysCHbZGuru51KJp/xuanmJ6gGm0l
# DATA klaGQeZLcnrIbElNRI/WN/oa/mpubG1vbO3VE/Nrb+PR473PzYONzzZ396oStZSTSjoAnmGWFlCRe4ooN741BF1noOh1oiKXgjIo
# DATA I+AA6ihsycLrBjWEdPTEAOzJ5wcBkJVAs60A7/g9QFypJkHiD1A18B7iABBV2iKoeACugWK190pK1wswh0hGplX1E1dirZRs0+bT
# DATA 9FJtGo/t54PxvOhGAkii1y2JM4Hq3XgpMzmoWuTIGmd7IHSFbLzMZCWMX/ylY1l2Xq0IZCUL6hawQfd1O0HjdKw3npXanTLt4BX7
# DATA 0Hp6QQYdEZ6AJ2G5jxLtl0XfOKMGVVwgzXqOaHSm2y5SsTOE10Q6BTKONphAF1BPooFbQIc7gZ0Eq3FRIMoxFpc4DQIpZYyBfOcU
# DATA sY61+ohkMrrRgo2F/dOeq5RtxRpBA/whH8fB2Z++VsSvLQ675FTh4yVE5h43RreLThJd98QGMuQ5m3tbxgxp/UZaiQQac49my+2V
# DATA em13b0ts24s44BkKWM4xdKeGTdHO+etE9MH+YWzLE0PocuE583wWsmjTXqFOcGbDIiUr4xwBpK/9+cmELZuZv56kdjUK1qvIQ2FJ
# DATA cod5HbGQcLJl0EIE5CIQo7wdLkSoQP/iqiaMpQMReJsYfRmDYuMDVplccGmJs9qaLiBKZBf9W4mcNL1hGAVZbthSgG3fBKGGv490
# DATA s3yAlReCRQseoevL7riSTyWOnJPDDNOVXSmRGb73kmJRnIOTyQtFUxo07jsev5J4EcZF66RSplb9BtE+1G2By3mDHdHpO+CaaV2E
# DATA O5gfqCjEmLPBTDRiMO46Fd1ucKOVRZBQNibkvBcmOFtd+HFDk9V4ojBbFQrfVbWp27rfEUhpFi88GKGZI/igqoFAZVc2bU6sp05y
# DATA RmVjmc4wJ5kOrmmbBQ0VNSgdUb5pFJHKoiUd5DcQ4FvlabnSHRbZvHQSkX7JnSjTt9JNSMZO45dC4HNFpgB0iaN9rNgXDsnvi3cM
# DATA JBCJE27s9cSk66YI3iUaw0Az50DyOXVjeMI1xELkF+r2wYkeoO8qVaWLlGiLFWlvRJkWUWXp7d10Lgwl94QwXiN7Ta9Ad+4Ywg6j
# DATA 945KYxlQ0sKWkI2tmgqtHSC+ZXQ7/DOmlqvesR7ltTBIldfSOCi1b/qDBBNHgxcQoKR63KBFFchFz8eDfoHmqZtosp4qzl8ocjsd
# DATA FzalwrRolioTvoULvm720uqHK/cN5kMYPB2b6bJGT8fI6cEQQUVlwPbSHMgocnFDYGQnkfAQ96ndJxwQkE8NIkgttoGZAWr91JEu
# DATA bm1HEJxub4vm0KFSzTKh4DwY8N3gHLnKNPOZxYR24ZkXHKA4kbyUVsgnoSbTuqBnlegYRrnhMzyh4cBgKYdSsWK1ktC1lqG92j32
# DATA yvnoZGXVBl8xS1BQwqGXw097SgLXa7seD0qrAIGMlreeta93p41uOZSavY0mUiYEO9/d4aisi2zzYEaXZQFvbrNXprKnI+6v1hsZ
# DATA 7GL4ybK5Lo0XinakXDOaLWGhKCE/dFN703TH016QkO8FOFRsU5RPyy5+3t6RWaoCpmKqWCIDMic9/teX/xW92WBbfkO5fxfm/11b
# DATA vXV39W0v/+/qrXfu/Fv+32/jf35SXv27mF0uP+8hKByKaLZeSJquvjc/ZyfDS+btrSeP59P8MeDtlKTxzQ+VNFFEU/eemceQNF2R
# DATA gvvre+sPtz/uPl7f+0RLGlZlb03XqTkbXSV59IbjZ+RrCS51ug6dbPYWZ5qVCWcfrW9tfrSxu2cz0oJDL74CU/PDdXp6lx5h7KPO
# DATA UXv3TpjPFlKyiNrRPL259bH5Rr13X+gP796JdM6UerDxGKfh3ZXdPdWj7tb6I3R4bZoUSETwV/5o+8nO1vrDSIGGyB/IhVHqj1RF
# DATA 7ps7G/c3Nh/vmQK2poPe4RfzCVey/fBBd3fvyYdgJkzfu9Yf4ybDDfT+e/DfZNgbPWtfz0fX338PAP8RM6jIZ+3rCMmpnmIw3Psc
# DATA 6/HeTfr53kQ/gduB9QR+7+bk/fduYvUQybH5YGNrb/OjzY0dChM6HJ9MBsDREEpN46ghjNqddy6e/kBtjU82PouUPUIM/rt3qMze
# DATA 9vc2tkpL3b5FpTY+29vY2t3c3tpFS1ETeoWRPYdFgf/+kP4pnj/Df2cvZvwY5cK0+YLLn+YH6qgOjhSzTy/U7j8c9tQVeVdNNt0o
# DATA 7eXS6IoLHUrWDWEbfcjGhXCN1VCNrL0zvUkfPHn8cPM+bMQ/2t3e6n5v43PHLhIHZnRBGbnvMBOEANuKWgeFQoXwGg/OZoG7DANj
# DATA RuFevTC3JfAfuwIAkoXGmkSaY3keRv4gF0938sM5hoXQOkU8XoJ53Nz6/vrDzQc4i+pqh5QVv9HTgyTOQy/1MDNstuDMybUCUBeM
# DATA cap+rb2L+oz06VMMD8MXFR17srW7/tFGd313d2MPSXCaOVjqktDL9Hhwq4hDqsOdlTBur2l0VQ3wYUDWAeXjbR+YDMLbY0CJ640f
# DATA aKxE82e3iQf9u28jXmJvOovCqMELmIRzCs1pNtMLigiczgSwXTONfux1o/ZBS7HaH0+mox/35i9+PJoPf6zoxf6a6taPh5MZ/pGp
# DATA Qk+bzRvZB9wrzPa5GV4JjrgXLvR8ZsIVi/nR0eCF2r6nOSSo4Qu9JULZFVY0glHb7Y9R0r70vnOWlffe+8mtt28vcQQebD9a39yK
# DATA JQIzxAxrbE4hL/YE10etFh32QX/UUz/12e8Vh4OB+s0TVQYZeZkTqrsnz6jEZOTc1zRcDVRTge+ptoRkTXfXLvQb3CWK1UmjRHmI
# DATA HUw2lLWkW6dYaaZZll124qM0GnSZAQ6245T2BhIs6E0O9z5TU1PttOPxdIl9TaAUdlv//z3hAkzHMyUszRTZhBdgS52R+AvPBgdq
# DATA KgtURIA++sWd1dUFLBsnaPfzRw83t77netLG8yFU5y5Y0JhclPWt+0q83t5xG62NC3I4hWs+YnSSaaK8yagbYWWmh6oMDsvM1qc7
# DATA m+jZVTIEO29tMW/Cz7ZAb5zXn03szNb2Xld9uHFf9ePzS3cEPRCunkpi6R6q+p48XN/B605pNoguGWaIomDoBbYdS9oiaY/VzAaH
# DATA 2xxtjla9IY94JwsyXduzHNd2dk96X+Q2B4dNGYIQfW+/7XTb/ll+rJCi2VYDsoaN4lhFU3bAsTl0e0jjhk6UTimaibo0KTbdAP32
# DATA vAunpf5COLHCsOYOO3QMUsfcrjaeeM4aTV1Vb7pH/Ta1GCio7UAizudlmT+4kUj6D3N8QmtaRT8qddZgdaNc0DK4zp2USo+uyug6
# DATA uyvkCeAN4OdSKT84wv2IMqG3vdnRjGYMbop2Woi9BK8/3NxaVyQIXsbMj12RgwWby0Q2FCW75b2TCOK3CcqkEkvmRNGg24J42Udu
# DATA xKV9vijbiU/XUL/zcPPR5l6Y34R7W5bhpHc0y6cLRxfLg4Ju9LbPg9G47g1B/j6B4JruiEDBa9iq+cr8oo/MT/NNhXCF47//yfrW
# DATA xxsPwtQqJVHDDolpeZvYpGt3LPBaGLhmhIGWG5LqGoSFTTK+oauP+0o1/SDirDdveB+J3dIg2yeKsftrLQ/4VmdLsW3ABRArN3Qn
# DATA FolcSRWiVBBbiomulRHPWtFyRUmqLKnHZYQpWmLbuUsHIAc0h5kMOUm8QfZXkW9KtJstjp0qoc+XM1Yu3B6hjVEeYXe+xZsIO6Vz
# DATA FvDNKBfnNQEtm9bJ12LqvUnvDMoAtyKIN6HydyKPA11+dcKuZe71RNm4zkebu7ubWx+Ht3unuwy01tb99lWNFvHl6ZQyLrjoO9P8
# DATA aACQ3aluFrR+8DtgcdiQhNmgb42ehQu4SRgo7Sq+QIgdfgr8bwGX05oAZ04eqH9lVgRVfNobYnJoaANR2LlbJncD4zcBhgshtveK
# DATA Gbme1vh7Ppdp/rw3TLMKJGBbTRNgLOtY1f0xviZsYAx284o13aROitu+gaEDf+Ox8Ci60H2/bS9D7mRagw8JdZg+ewN9mfbAWwYq
# DATA NrovqeiOq6t3z0az3ouollrxYTWNl1dYR/oY0YyhYqx3mjHChXOElz2bUvBioYuMBlBxiWqSNPuYowlPRT5j4eoaWGmKw+P8pKe9
# DATA 0wtS/uJugkL7+n3HD59033oHa6mZ0iLU+LRgc8U+96FTMhIoKvCwHeU+vEPdvmOrvGKXIgYjVT/erVUzLgxQ2EdvstUTnutBH+Pl
# DATA wKBHUQQmgAHxHSH0Gec/4FphG/tQWcdVOFvjn1Sy6rJYzPyyGtJYe1pd67UJRiwvXxM/bZIa2gCN6+ew2U96LwYn85OyFCsyn4qX
# DATA SoUnnGsyZjtdIegxa2Y611bBDanmzertu6tZJ8uuQGxkxDijR+Ls0TJV4bYzpIDZBPD6tt6nFOCuN6q1oF+mh/iBE9E+7CNGIGy3
# DATA ME+LEx9FCEnRCCmyr7lAkXqE6mHzUMlf0BTEQo50ozw+MXxuzG6U9OmL1VVUcOt+8C7hnz7xzhZgAF1+gjQa5Pk56fcvLpzuaMEe
# DATA RylsXmjAzpaV6anqriI89zc+2X74YGOnC3CuG5/teT2hmYOIlZo3r65SOMWkHtQLbd6irQiTemf1TvxVlHqcp72D8XxmbPL466Zo
# DATA 4KI5wNRNObpE8DZdStO5s/E/PFGXywdKUv14Y9eKjw7iT8G70wOCAD86AOxGcyjKyyaE1kkzZJ/o+8jIM7vittVKTrIm2DrhJt1M
# DATA lxoNiNtq3R4+3AQjYmjINxS0QwSh1FDkyfo6A+q5ImEtQ9U0USMPwgr+kF1ILuTdJkjQU+e5Y9Vh6MFIzAjtl4EvBExYSx8BK62L
# DATA I1JHtxWNoknV1JM/mY9n7BicGdIQHBobbZ8LNMcKusRgy5LEaiqVmYRRsFeMNXUx2XA98NkgqOeK+PP8pKrC6u+vIMftbGwBXZBi
# DATA XGzv0PKhH5eZdzUXaolmWn9Nj0H+Y/s0L7OUqbxtYoAxuCZNOFyZJmK++t7W9qdbRFm1ZOV2Xuy3Yl9X3zFbz5hOz0aHUhEmdF3t
# DATA iK5rOR3Ft6b+DjQXqEiCIcUUDlH9dpXSRgYLk8geKG0uoc3+dEcO1omg2fjs/sNvXM3Nqh+IvClRdrPyl4aNFxL/1dFwXhy7QFVV
# DATA 28W1QHi6ZV8VZdYu0EHzchAt6DtuH7zbayKCgf0+8lGhuFEXXS3anOACKFoXQI0432KRqx3VU0tetGtpHQh8K810tqssuMFyP9QH
# DATA J4NDnlrZmZJdAKdvPO1NzxKyfkrnUOH+iNPeAOBf8DBtwn/uKEZynL9gQwuti6mt7s9IRBVcocVb/igvUDny2ml2JfoXJt2OB+bH
# DATA vmYyIShGMT3sOnRAHcpi1i0hDZayNeWrgAYw8aU2S4ytDDtgypmdwC+ihgRnwt+cadPANFaaNEXHePbiKlB10uAeaXI5c6gqjYKi
# DATA 04J88vC4PJ+8sYNM80N1hxQI/7PxDPVzFFsKcLCcQJAbUrdCkRyQ37fcG9UU4t4nSHK5QHMyntQyb8Prsm6slMOSHHvNEmTMWUGq
# DATA v/TAlPI/+u4b5YCQuH6QM9Mp0Fg/FbwN862LX34mIR5ZOHSutxX1CYSXKDCXlpIKN9oYmF804oIOiixc4veT0MO8VepxFhfu9nY2
# DATA QtOof6YAyR+HndykkeACxYdA9ioqhRYr9eVwfKojgosYCodMRzAbPM81G9C/u7NxjdFMIYZM7b1aVjaB1e5HuJiv45VVZgGKw6zY
# DATA geGKmpQpqY0orptRZ+Xf66Osv2eJC3cBmKvjX5aDvCxhvyoxLgq4Yy8AokH0q1Xp8njFTWip41ttpyulpfuDZ3kBlJqjYprFce/W
# DATA 23dr5fV/E44VUYCd13C2iP3vEg4YJWv7Bp0yrrnLgz4Q+sFgNMYj6PhEyC/Uz6y10GN2GReH8nNo0/K6Pa/8jBiu+XhxHw8YIUA6
# DATA l5yo+y4ANd6t25qyxQ7CvD5YY2upfN+vM0H26DTnE/Bhq2HDiz+yM9sgnfES35HCy0zQ2je8+Mu58pR09Fv35HmTow/YD+IHWs4T
# DATA Dof3gLpa0V81Gf8cVROUik2XcHpgCdkj2eYSp9VtLB5lmeyf0dcgyI2rsDFe7BLQ1PFtj+GVeOK6Y7qUvnthDGLmKpoQe1X1ivtG
# DATA egPubuyd6XftilbRLwYj0sqyVgsVs6jWsjY7eK3uNqHt7mp2VPsYG+9wcnYHPgJBEfzmIkPctx1fxlrofxIE/RhtIxbkiejgrLmP
# DATA IoYhKsDKXTv3wRCMrcz5IGIzK20DV8Mb7ycbn4UDxXJLBYZQxMCeVX1aLTbLR4NR4nQ4NLLFDGwRez1WV9l5LHEpo6bs+RJOi8Bw
# DATA cnDjnQzHZwCpFtNA2rfqLmOiZx0JGPMbTTEYNrKBG8/XdPoxV5EkdaFUReDjtIHkx4ssCaNVPNfgHNI7Yn24Zenvy1oXYahpEPDy
# DATA OJ8iVCT7kpRAfMfZzodPdj8PfUacW72UbSUQUpVQHdHRxWZIaiNGs0jeVI5FPymeH05nwVt6jGHSSmZxXb/p1UO1Mz58CMlo1pbR
# DATA 0AXIWs7VYpkULmpexO+tD4PFqsZhv8wiXT1PTFf1BYHTa8P8CKIgB8+OZy6jLc6KJlBiRWtOnERTisHOX6RZPMM94WoNDlgLTDAH
# DATA zfsPHj7kLBvzIu8i3IHA9zmajxiHxGwproLQLdUG6c1uqW1lISBVJ81XZYk0bYd00WZv+gx7BNo47tthFwErzS9w/uhOxIMFr+fq
# DATA fcdtBZBiIPK+7VQS6kdh7vF+CH90ta5Xv6U1gdf4VzeiRNUt1pwKUDBmlT68oPybdacatxS+0cVuYYq61dIE6gyQ3hfjU6tGi2oN
# DATA fVgAQntNvoDdz3dNsgCkaebX9uOt7b3dJ48fX1SsIR0MPjy1Q3R3Bc2f4qPmiTWhYPIHcpAEBUsxU4cDZsrRXuv3didq5mLKe2ph
# DATA 8SamGY77ZmyAemV9b3N7i3QtuyIv9tKHLHJGFh6u0tOz8ARFR7O+t/1o835XG5MVv+0+2Vr//vrmQ3Anlz5B38pxW/bIBceOlp0U
# DATA M/hncPTkhoFi4ne3xHBkjqJXpTxm7BTM5yys1C0t9xp/suajudqQ1qrjGK7qwmNkoKZKGTTaslCojB2zlZDFXm0/kXmLZ04aBbzT
# DATA yPaka9otuumvU1eby71PDMkgLBWE7xPipWv4NC4sRCgE6EIUQZFMDbYy3cubSUqtFSn8bYRSuM459Ea31xaVoC8lPQex36+8YMOC
# DATA Lm29R/j9kiHcH67f/96Tx4jTWhWSTrmTAmE9rgIYA2YkWOoUuQPPM3S+Et8GluioamDaO9XX7JI7gnM7sDg9nttI1c0/zLggMlXb
# DATA FCsmDYN1fjrMlaTlbKDe9PAY7AKtMv0DF1B9lUg/FRqJN6BTsB00KoQ6I9Z927oERjEKVAp8qbcdxRrCHVeGU1INkeFea/kQO05X
# DATA +/KiHqoj9ITglHWCTMe1qHaASy9WD3DBLFteQ0AnNpWSjN1Z9hQ4l2QKY/C3oSxccjiipbNIghKzYT1aAFED8nQjueudhuQTxRar
# DATA 5OGJWSR1MflylaphE4I/eCo8G9sQ01xQeOUU3Gpy57ALLlJPZuMvciVCjof9ejLKTxnxtM4sSiJ36HWIkbYVm1+hpOsU2C2adsQ8
# DATA wSIsgHI/fw5zKr5xXy51K6U5Rn3Y57t7G4+EDKi3h9OE2iw1gV4GLkA4RcKtwYum52ow2n911Y3sKVtJocaJb2kTsBIt6dJgo7U2
# DATA RLSVrGk62qqkZ/VA+JLErBWhZJoSt3DLhJ/T3m8lr3OULjLfd0jzJ73PyFnG4aHp6ekphbDBJlRkK75ToYB6cbk4ZmaI3vzivlB/
# DATA 8xFieYmT9oDYIHc7ZMkY9nnalDyVn6q/4cA5Uwhldt/ADHq16kXhs53S4YYH+MeFjMEyuwl5s3bj9ZAPbyS3Fs2g+UJa27W/nrNy
# DATA EoaQnDujwE4kEx0NRoPiuIyeOXpQvkEIj9n8ADa/L33hzpG5nJ4FRRznQCwRowwiE9gyFCVoOqp9dCkq8m3a/TyazMnVQK90R1BN
# DATA omqIhBRz6kkqV9dT4+sfl+tAG3IMnoo3OEMVjRvVHldRp1nPIpHPdCNyGY2MXuRFrtv9F6THLIpoNp1FW4mq+aE6ISP0lSvds1Il
# DATA ycVD859+cWULIFdQLzmOry92Ezlz6RhTLSZYdUGfjCRuycmbk8mXMNthZz0hFXE4QysWFc3isrsYbEfD5ctdEJPcw0t0TJpeUqCP
# DATA I/v5Ej6sQqeemB+0CBGRPzpbsHhLCPRYrPQSQYu89C2Ci5tWo3FXHuCdpZISPTXV49Z1XubGsbezvrW7fn/PRitpOPSYQdxealAq
# DATA Lb09uVcHrohUn8vwDXdjrlxGGI18KtiOFREtZ1nI9fIXEyXKYoSk2AdB9nRn0Rn8nS6ecG50Ja+5Lt1l1COLLiKH8ynqsNqvJUOx
# DATA nei55k7QpsP36vzbLn+mDZOQpArKG38SzOQQn87gGqq7b+6T9rzbjDxD3Cx23vENzkxbd2Ch2p/m1RV1KcmnIDorVYJIlS5J7g5H
# DATA DLiEioDr6pu5N5KNUbCWEiehB54OnmEwmHu03E9XXKN4OC6qJave9Je87dsz9ix35Di9vDDrlIOLJyJqBzE3Ih6pvA3F+3iFflqx
# DATA 0W2lnvgHwBel48cE7hveKPkDb1eXj91uy8j1GrtqG43IuCjfRoRR0VMfda9UHA1M9dS+qdPduJfopKBA9fA8VNCievTI4Jhx3uV2
# DATA WzDxYokqNDyXGUpkAJIEYgeX4ypsm7m//f2Nnc8hpPyjh5v399Ksim6Z4S4+XuGwwpUMF4dsnSUky5x20ydMv8QfL6SWlQP+Nnkj
# DATA F7hmGI6bqrmciy2FPhvhTYuzCOooMCtLVB5R1kbY0qz+zEqFH2msw/n1W9I94OuatBD6S8GXvnO+g7DSSLPP2N61+p0kfZaP8ilu
# DATA SfWhPiee3sd4KraMwGZ8FxcIIxf6lqwuybNBb0jR1vq0Om44/LA8Ds24ZMSjvi4T52x0DpcJddYdfEOxXo6aRsdYXD68i8wfhkEw
# DATA ZAC4XMUCt44GUwwyGUF6Ji7h+0toOz8WLU9w7C2K/6VFV5QAG3BtDJuu9r4OHGS80C1qbtnQrVj4yGvCYIcAxu+TTdCJLLlG7rY6
# DATA d0m25EADbZ6z4CA9ifkNAqNYv2XIYkVVsZCw5XrkGJrLOuaMHZV6+legjDO9rYdAe9nrjiAWLrxMHECVjyGAsuXT5zFfXhfOT+sM
# DATA fKbq2hZXSiaDlZRZWKEI0WVmAG/mBdhtTOdAx0YyKhgQOH5eBPYR44hYQ94cO/AZDj8znEuyDE7Wyvgc4gblY3W006kimuMTjA/B
# DATA mHMNDiAuatIEWYnqAdHjoHDkqgxtgmR7EVd43QmrFjOPyAuAumZu3NGAAIM6srQ+CuCANnYNSJ1dM8dhxzG42bNhVTkRF3O+jNnS
# DATA y6qubfh3oL1WsxJTXDsh6DTdNs6Fa4PfvmRgClVJFZIwRc8nlpJX+Xa5Z1RgGyK8ReixEOWcm8iKsFf7rZIsUub+rwOgnues/lnG
# DATA WGU6pb/zLytikqPUewmSQQgbAcUwd69oOJckF6Z3bsCMSxNEIfG8I8mEKMLPOhd+rIfcUFfeQMttokupHSN8IHbNiIwirkItF5uX
# DATA 7zxp6yL7l6QsmiJ4C8rhc6eBstC3/Y7r0lZf7isT6VchPNT9z80bJ/yvtAOVWyV2z4dnjOLkTMZVproCNIqQu8eDQ3IjHvTVh4Oj
# DATA QT5FU474yWhSuvu1xZvEYneCZApPRHXtdsjHM6vILPKh1uvXluT3Hr0h/s+pGJs0xBqPlODNDMtsC5aJX+k3zs1d9ygKrXVpeC0J
# DATA PulgbOl2BMaWje3/IgcJwsf1Cez/EQ5b6QXgy7C+mxAricKUIO5nl0WlnPWm6s6DAeDQ75tJgJfBrIwKGkj90g5IeCP8xPTE93y1
# DATA EFx37rgDYAgPi1t3zqO/IVGAGLBQEV7KNP4sb06fDccHtfRGmmUXdUD+aw97Jwf9HhZr+Rng6jqXCw0hpqv1MVRGOSvGQneeCncp
# DATA J8K1ZbaxjXVtadk2HhjNMY8tDSvokcEyoE9HHbd4Y1yUtc4OW9I3wyGljtuPmaES359llHdR3x/HUGH0ONciPiLLBp9LbfhlHR27
# DATA jgVTPAqyQEr5iuliPxVyZJT7IAlM+SYUFccinndl4lnZ5nOkr8iYrNylZ0qKXRpLEVOGh5c1Klg3qsWuba30fhaFZg+/LvdDiBRf
# DATA +mb18cbWxs66MCh/o5erq94/rJ1f9IhKZV5kBRcVcSOyUQ0xvaQHha4Mw3QuFV+RLnv1Ad+j0ptm5lwqq8rFPaSqIH2MJ0H38cbW
# DATA Axdd19o7SqTky6h2QtNGZMPi+Jb0muCalhqn3d8RUsgGaxKEym3yMVdFmhfPc8QZrymsTYbAt/Uz8KelFvXAXssazvSo3/XWJerL
# DATA zxdnanyxn46NWJJN+IvkvparpcfsXx+8HjvtLZQ3bbzWsiyMN421RNa9PhjvfefQV/M1+v411QauysCbRufq4U1aieMy1ulwOTtk
# DATA qVRA6OmAtaGGUImwz938o0penKKr1DP8u7k+fTaHyX6Mb2oCVrqdbhIDTw7mo75i44kif71hAkRWs4sCCeN4Pktw3kDzBRkYoM9F
# DATA 0yRChpoB0bzb48ZqaaMhkdlAc9l+bBQJZV+QtFlZRiCxqEnoqZkxatbK72j2GlNy+1yuPywBAXs5pAkjYWKmNk51azBHV/iMt83S
# DATA HdTkuSE2kebDCMHG3+E/8GWBGyaLpheH103oeHD+6QCHSgF0tsDPuOOB2w6+dLJvWocA9SbGXvwyWgzVv1lJXmmZ42FTPK2dVzWW
# DATA P5mrzhSJ2J1IFKNTWTd732wF6IW3T4N5ckROdwLqzmzVSyeB30SVqaGdf/E82zlbbr78yeHve3YK+8l8pO5mMJOwZaDqeaGoasmc
# DATA ODaT6Jxo4wn+sMYLuQWqZmUyHagjIaCZqellsJmzgHWsLjJ0RZBDgg6cp1iCmQr+DZf+sD9KLoZ7bhuQCIqZus5Pgw6tKZJvjqtJ
# DATA bwPKOJvSRSQIMCe1sxK3szpVQNoAuLgiPlG3i6qubhdWo9tlPwXompJvZzXkOWrC/uD39z/gTriPtJayOTl7022sqv/dvXMH/1X/
# DATA c/69tbZ2+87td/Qzer629s47b/9BsvptTMAcUCpU83/wr/N/fsa48+uk5rreWqtfR5Hlemv//Pqgf711HQXEmaIz6shdr1/H3Brq
# DATA 8cu/ffWTV3/x8pev/uzlVy9/9erPXv301U9e/jx5+cvk5e/UX7999afqmXry8mv46+WXL3+rPhaCE1Txf6rX//zyH1Thn5R8VU/U
# DATA v3+hWvjNq79WRV7+Gl6pRlVRVeWvoDX1f79ST3/96meqGz9V//6N+pBqVMV/++qv1MtfvPxlUzWPqrDrrfPrOvOL6sR71/pjBJzA
# DATA VB3vP306eg/+SIZKUms/fXo9H6n/vP/ecd7rv//eST7rYV6lIp/BS9TC4Xt8A4cfHj8f5KcAwKT+1Jo4eHw66M+O230lnR7mDfxR
# DATA 1zaHRqGExry9Zus6ns0mDeATz+HT+1RLYxeyrQ1mZ43H4+Hg8MxrgIW5RjE9TJ6mRT48epreS2jK/Yezs2HuPRucPHOeoFNe614y
# DATA PvihWn5+NVLMDwof9Iq8ofoiHgH8S4PENfs0nB2xCbz+ryfPB8UcpedZfjAef5Fgkh0lLT87hrvNsWJIx+Nhv0CWOjtWEnZPsdek
# DATA OAEBnC4lkCc7Ab26eq7Y20mS9wowhMzGwFybye5s3j/Db8fT/mAEAE+MWasEw/+PvbddcuS4rkVfpRyyxG4NgAEK390zwzP8knhM
# DATA UjSHEsMh8kcBKDRKA6DAKqB7oPFEUJJt3RNyXJ3wjbiK64h7HOfH/U/J4jEPJVER9gt0v4Kf5O61d2ZWVuGj0T3dPTOclEg2UKjK
# DATA yo+duVfuzFwL0HwC6knONZv6vfcRMwdMGmKfive33l8vonDuHcdjgpB3bstNd3hnUBKOUYyoLyWj7A7x/XaQkr2kt3G9kh4f4TfG
# DATA prh3Qsnfpou3Hk3G/FY7JW6ldBSG83XpoQkq/TS94GO8oqgfk6YAWf/KLT/BHZgghMm9O7flRvrAPQHdBCKFbCIcTMLj9lDBqVNn
# DATA GVOSnKeH0czOzbfgBnHTA/oBraPs4M7tQHob3mo938MEJVecbBERyeRbhdKYBseEdaKgPA56Ui3vAn/R5egoUMaHN2xI7wfHYYJ+
# DATA zGlZd6VkP1GYmvsezAJ0YE9dL94OEzT3fgB7PImTh9w2fOttyo+qVBRYIOYAj+r6uaMEpbKqmGFVCU/IyFS79+EooCacAVubo3Nk
# DATA 4vSZMN+0QsnX7t2Z0W2hh2epeyy9UXBMH+JjRImhVzjiDgABSv4ZrcFwFZYaVzx6lqbfvPGOED31tjm62DJeoOnwsA546a5Lb53d
# DATA uzOIjrN8y9CQFi2jt5jPCx0m3xSvEVjVr+mFNH8Gs6+q6EIqWIiMpwPq1bn0dmm025RX2LnU9ppqVxek0v17P0i8WUQZW8yokmho
# DATA GS6oUuJ4jOr2Ud2vB+P+ghc+h+OYZxFhIDvJPR7tvUESnGDEwQ5C1DC1lzEObxCH0pSDcA5eRJqJEAZeoG9RxrHCzBQ5TJnUjwnq
# DATA RwimS61fxP5MeW/D4O7dGdKUAJY4y/cosi67KhA9ltkG0s0Uryg9uvGebvtcVjL5NDxzn0f27wST2SFw/3HQXyJD3r//m3eh/Eur
# DATA 6VzfxqCE/qR8OTn97LXO2ztvf563F7O8hJO/Yh9/ORd/vod/gRz8Ffv3ndz7xbz7jTh3sUi7+MahPz89iAf8830njfRxGmoPel+7
# DATA TQkL0hvZu2v/aRcZuCbIihkP1VFLKjuZFYdnVBOpKuhHCTtfDgQWKoKrhyGNdsEph+XGYZCwaMCEnDZZ1rjEDpgKEU3CgddbROM5
# DATA SoDxMZUiU05/mOIRRls6f7oEeEPm0fsaD6RFQCBwIJ6OlxXv7bnGcH2ok8Pjo+LIbXHEOlse11AgGMDDcJiSs4hGKTMsQF9PU2ZM
# DATA 8h6E4UPvU7IVbAvTixSjcDzjmBcy6QXDIVoJgCQYhvOlKeHfxIsk89GqaIR0Ui9ZTA3U7GFbVZhUvDeVpBGqFOVYzIBWgDO1FcLG
# DATA U8YwdAPEGmKAJBoeUtwTjJfzqM/ohsoWJnPsFTiiIgTYx6E30SGt/ijsP+TQKS8Rcfg0l5n//Oz/SVVZES3m/UVpP55ROownrTar
# DATA eK+j/T1e32duDSrYEiVXaeEJZPUYrwgn1FJDnShHbqmvBxGNReOwxDgQeikAylK30yzn1Cfm3Nj0DN1hasTjIwjKsGb33ohPpgLz
# DATA UJGyh61PFoO9cYWsiZ3KLSlAOGWVejlGuH4ohj6KU2la7F5MGOI/DMNZ1qmDfh/YfxyjM/T7fP0ICUXgYgTFE1cmeQ+kk1a892K+
# DATA b8GtRreHCTcZ6tL0KCQ6Q4ZHoR4kyHzexWgTzaUIlLTdXajGFmTcbOaqt+peGT4isIginlBipiqGPHnJNeTblGOzASoFjQj2/Q1k
# DATA gPFwkIVaKIn0CdZBgCxWvNcw+MgeBjRJAr8Y0tiizJXeg5Ni/JuYlEL7l57m7OZsdprh7AiTbwzsXwbrXwHUz4MmwvvffdyLHxF8
# DATA +SmEcnpspWW68gQPPSbEE4/H5V5Ic+EoTg7SCSU9eoJ0H0+ChKzhoHqIlZKjBKGfg+Mg2SuXZ8EsTPYP+/GYHpFLhMv2DzF+HdTa
# DATA s0e3a5VW05NfkNb+Ifaz05B/Uj5JgtlBjyzwYZnKNngSPJZkoil1kGh+CBWB8gKbVAnrheV4OKQCHVR8P5w8CQ5GSOcx3zOA6gh3
# DATA kjIZf//hlPrugT979ESMpBRNZ4t5SfaBlfAEfM1jzqJ6l76zIn8fD6KU3PCSfuZXD8fho0PyFkfTMm8dPOiHELc+/An1zmi4LKv+
# DATA pS/T/JRAC/zqQaMxe3Q4E3BwQDVBY6ZXq9Tw91Ba4KA2e+SlNKUZeFb9rVQ0Bo/pPF/TVF59WbVmEgyiRap+li8lyoG0R/lE8tRq
# DATA Vg9pKpVSOrOYVboPC9V4gAmMqpOK6WK6drIrj61s0jA1TWXn1Yo5qKR+zAgVu8bTcHAXi9efPF4pKBffTkBMTCVxQC0DrzJ4HM+C
# DATA Ps0GDyrNpi6NmgOScQwJIKRlwoMRPJB6NH+RjaJwTUykcFEbTPHexYS6xTJ/9TF1bVjMQb3QqHwX2b78rG2ZmuaJ5IPG670f8xSJ
# DATA 3Tj1yk/2rYtoyviT/RUb5pn0Qa1a/XbO6FpkdBusC6/f370fZ6YLy620LcPVxlbXhSjkv2RdlPyr7PrUNQ9VVvmzGHF5dRChbldO
# DATA Rwl9Oag+ySVHWP2Txzpz1SemQqxaqHWqlDYZW/TT8ICRE7mpJzw/Mv37KIkGh0c0DFXqXLJcN6lW5e4KF8k8s2kw4GTaSKXY/+1U
# DATA G5TqEPoO1P6Pt7aRLl2t4jd1qlKBlK/wiLz4YzvhdrVqHql6lQY98mRUK4380qhemqkhvDyPZ/T4qCajn7wO8yvAZEmoBH1o+LvJ
# DATA bM+vNPDqUqvSPD4pNSv4sk8jerWhcqrqZP9wTEiITAJhV2RAfqUhgTU8SuVKtd6kRw8nwSNVhlqrPzpUmerF1D8nVNA6Z9rfLXM1
# DATA GU5LdcqazxWPrNU652SN8uI3UZ35d/Ob6/Jmeomnap1SrBcTzD/JPeMJKlgXrdXuj55Ek6NSenxkrIY11w6t/qoMJFjM4ycyJy7x
# DATA fgXx6KqrQJiu5lfJkEuYMO3hSa/stTCmm4yIk7JTOtdWi46Lw+Xk++cnYThlS65VmgVTrlWbZlgx1bbOcp9UOHohddmWumxIXfqr
# DATA dalrza+SQaz1QzSXyBeIxwVGD/iPdDxfuVb++4TDIefWQrGfbnq7F4jnUlH9u4DAnxShx4FBKoeFbvmkgmjQY9A08I3D6FE4OPxp
# DATA mWMwVO5DdMpyDa18CG0PqmlU9IYh2gwLKCenLC7oMVLBk08qBGliPTiWRZ2whbbLj3r0H7P3DWPvYjJND2rDxKN/N41v3EE5fa9C
# DATA yIFew2XlIVbDmqxJG03qCHL3MDpaJKEBktnVfsDRUCudSsdPsv6JUlU6/Fo1lTjfFjqF52vSRysK8BeqplnNzJrvXm/T6mEekPJZ
# DATA 2Lkz2ZVKw/fK8Ne0c8kv8mgwzN9FVYeWe7xDWybhjGaFe/US2Tk1yl61RC1Lw0aWoyeVfpAMHluexfI6LXb1RStMF8kQh8XPwRfb
# DATA 4ai815sdYPZf7o+i8WC1mHxLBeHzUmWyoEnpYxsg8BVKCL/bxtOVOjzB9n4bDXTX9qn18LlJg2yD/q3Tvy1Aq0I7sX3mGoBjdvnu
# DATA sgGoGweDRAqjoZT5YDofSZ3s+dN9T5dlU0v4q6jtScXETYu2TsMAFQuDhLnFU2hAKtA4frhWeH18QIqIVVpOrt1B3+arnu382lVc
# DATA p/JE811slCpTjTh6eMn1EpbPeVJBbMGgPf867RJv4sWcVYiofUtF4NsFeqC/tgdyWrKp8HFusBK4Z4/znrK5LTagSsb+o7FuRmn1
# DATA hboMRycjPpaJ0eqAJmU8iuocHVBR5ktTRvaEFdn+nsPYlaZGzar7+TKs6FjkGqTdsEtXPcRdZV7AUW/J4pjj6PEOcKMwR6GRg+ZN
# DATA UT98bFdJcT6mu6PuHuJ3K9IoNL08skCUyXp1Bzchz3oBphs0H9zBSHK24ZlvPr4B0612CNun5Mdrr7obQMvn0ptZjln9lJJznx49
# DATA LsQNqIMER8XoiEDbLbZpGsiXSWSSt5lOa3VSuaFr9oICttU9acW3FnBBcQgXQKCS9GRSiEcOatY8q9bgkVK6QlbRxeDNIEhHYb6C
# DATA fzyKBoNw+kmuA/2FCBEG0/kT6m6PTRzsEUN3e26E+UH2vsY5Xd+uys6mjl0IuwXT5QnC0E+wNiKtPAwm0Xh58DpBrJj8cunjV96J
# DATA enoP/bvxNP74ldKE/nC6+T5PdTkgPxyNU6ua/N3tUcVSHheiUsWgVQGv63d6udktd2E1iTqvux7mvSPn2FcTnyzFuu3u14HOHQBg
# DATA 0eQ7WS6t3mfZQBP+Vd2QC2vwTGW3+CSN2Fm0ujAT3WAOlVk0HpeT+OR8lK0w9TycmVbXw2gj+wmDuOn/DTVAzxHC4/SKveAJ/6Qb
# DATA jobIcTBLCZWoD/YE2rZAdszzUWk+kGkZ18UBcpPzozsZ43wb1npSoRyEj3kklwH8oHa7XGPfaMWILNAgmCFezGeLOZ9sKFaWzKl4
# DATA t38ZyzZr0CyOuQXzOHms3e46LCsWrQc6Y9BP/sskHETBngXRWjSs7T/eGHSwIw31FsZeFVXI9xaFSVa9ExuLnMbAdFeqybYZnp9u
# DATA nH8WOmUdM1e7KvPzSRN0afJYzXOjC4ExDVY358d++fopZB2LDfkZ4o7VsgIYNk/L/aGOMTYtlKIfvGfPpWzz9AvwWcPYVbto1Nku
# DATA uA5LGuVuzA+HZST0wl69mzVObkLhS5hOTTXz7mH30u9cXB5E1sx/eCAnUzLlnvGSZlpOwsGiHw7Kk5ibRb5S71i3JsaJf7f03QPZ
# DATA 9EEfgiH6TTCNJlnIKPPzh7woEq35RWdDTvnovijdsKQXo4oBD8HH3JoKflghX1mps0YFRgFqbtij+elDM9so3vTkSW7FUO/awg5B
# DATA +uM9moynvPaJfXkHt2+fnJxUTuqVODm67Ver1dtqgxc2EL0WP8KNVa/qtRr0Dy/7wuI92QBI3/miJwNZ9j3h52o+Pg/JBfGeqXq1
# DATA Pmh0sfHx3h2mPeHdQu/WWl6tO6r7x53v+43jWnVE/+18v9b6ae7hoT+sD+vyMLKYXxVNyUOGT1/IDk3kaTLPJYjHan8b35htxiLD
# DATA 7S3xC++by3bXqc1P5qq96HyQ7egxewDCAa+FL80GPKtKulWv0Wh69W7D85vVcb3qe7VOvVyvtr1ao56vmEFr0Aurq7Xarnv1Tv1H
# DATA tXZr7Pu1crfp+TV6vNo5pr/vIOlm1c8nFQ6HNa5jni485PJ/q9FsVpthdrFsmr6+8lKk2qkdN/zapFr2aw28stztcmZURryaWMUl
# DATA 3+D7Vc9v1I5rfn1cq9W8ZudHfrfz03cb9a5Xr5H5+J1xrdouN9o/8ludfPE6/W4YBCtJtptUK91Rza9Oyq0q/XOMjw26XG90RrUa
# DATA XW426Z9j+ljIea/VqzaG63Le2GipavsiGeoBTig+VpHgA2Xhhzy/P1Cd5VBPbQ++1Wq2enVcMNEneoT/d2gAzeoV/+BbYS1shu1D
# DATA FWM7+Faz22q3m4eCMA6+1Rv2O308wWFn+nnQqvuDQ1neP/j4lQfhURx6P3ybpgsfBiPCnqX7vH0spaGwnIZJhGf1kLbT7RieKtht
# DATA SZApG9IPBE16fj7o3BEgYG433kjNb74XUp+OgpIkXViaOywGwgDOSu1K4/ik1JZAGCesdsrtMr3fGt+imWo+xWKg3IZ5qmFWH9Ax
# DATA 9LyfyN01y6FKgZx8A/xPP8JOoscXWB7I1gIkAliARRK0ql4M3HgI0RY3YuSjAtWNYDZX2tJK0c4Ddyqyt2JjDBuuE6k8We3rP0FX
# DATA //gV7N6jQSLqz3kn+ZQ3QHp/CeIy7+49swWy8ukiTJYPeF9AnOyl+9a95ub7SRIsK8Mknuytf+7+eEyPWs+qvXx/FS5B8qifQQ+v
# DATA YDsg5Zbnlt4t7+NXDuwMTsIJTnmLwNm7wWyPEzWq5Eyc/DBclrxhMB7DuPe9xyAOoP9KAkLIz3vKHkgmoH39NlX1npWpW+A62z80
# DATA +sWs40IvXYzH3qvenuSiMgpSvGyfLqkrlJRcObAycODh6KdwGjCt/6H3BEee+yPKlXrDRVLE40/sUvPhfCm2EqV9rB9P5XH9w6Gq
# DATA i1z50w3lL0m+YSXTo2i41AJZplqwxWZNWYY4JL6ayWC5h8nzvmmKEFS4f7n38Svfksjvx69Q0iAtCscQg63gbnU6g27Et8NCkqP4
# DATA ZGOaAkYvnOZ0MdmLBvtZad5bTHphssdpfgx6Qfq1omsz9+hAbSLdE1o4JC68GPSmj1/B19vUnaPpoT7mImdcXslyv0iQ/R9+8E5F
# DATA dlz+gI+H0HewwHmvgYvvx0jnk5L3GAk/QWPIo4HdkeTpN8ch8258/ErA1RBUsPsP3DfJGN90ftGbKMe41B9H/YfUp7D19MNoEsaL
# DATA +d7ePvo4MpWExwQqskxROlCYJ/yqqkKygvUN3QqYTeDldj3FU2xo3htOUXC0DR5gQr0JCEPePKZMv6M4WyiNdNGbRNSQJS885ma7
# DATA R4/xxwrYZ+jvG7Ixa081NSdE03GaCv0IOiHRfLm3T+lPccMTldW/RPZ+LAcuguPwE8pkhR58M+iP9tTmT37RmEBzGgipHY8ulCF8
# DATA RX5+/Il641/ICBil/HePb6A36ud+/IluJap/7I4HA+i+pC/Xl8yZyfdXyKuMF4MwVdnIBkT6ld5nNsnN72sSfbSwtfUNWXvAnXZv
# DATA CV5Q80ze+PHOV8kwH0hxaICRzzhv9ORQZ3Uve3xN27C94H26OFdRVfrzDtVBBZC7CFTT1HbvGLmASvFdb+3tB96PKxX+PCitu8M0
# DATA FCHgFMXkfPDwahVGMp2rIoxu2TOmWs0+9MVsoDeT5zbwq3p/TW17X7/H/VCekbR4S3uqtrPjTCgBiuOwwj38ifybN2+z4JW38fhR
# DATA ZuB8S6qbjX4ylWIe3tyE8jC1oUkFjYhEVjDAx6+s28lnZ4t/l4zxR8kAN4Mkn9mD/K5HYvm2zkT55I1towqCZGy8Fn7Zlu0DlZeP
# DATA QQU6Iewh1maysMlyNtSnzoCyHv2V8N30iCaDgD4ew3jPvJcuFqxM95YNdnVoDlSstyyYTWY3ynZ0/QCuGg/N39RILjeQ16e5FYMx
# DATA vkV/Lw730jXfFk5UU/1cycyEzCm/KrXo/e3fUq5hEDR+TfboT/xOfBImr1Pl7Zkqpo6QMombfmXuaUJJKDjbNU5M0H3VQ8/qEKjU
# DATA vNHRBds0mLwRJEB03R4087nJLJHLsu995zvens7a3bs6J8gUJ2RMwNTb3buqKLBf3CLLevTmv+AsSHfjj/tSllu3pKEU2MHKoa5+
# DATA /pLBHXzblzuyZKU+MDpWM4+kGI+kDXGDSUR+21f3FNyHpMVWyjkMU3Yc1PK6Rdd0Ru5H6IuWUaA4ph23duDcQ/Qi5FGZKVWyTmQ/
# DATA b3G4USGOvf279xgzfvzKW+ZQGLrJrT3Avo9fka5H5f+ufOc5IHf3efwWttXt+fu3UOB//13lY/rf9A09S47jOYdavWDu1WjGcksS
# DATA 4MNmlAA9tP49BJ5u52/N3lXjd/3Hb6wHdYZ2eK4/kc4tM8DsQKY7mO0OZp93MNsdyP5GH8j2ctuN1Tno5/qgtomc8c+5E4Bj6/j2
# DATA gxmz7sGzRQPImujT29ntvK2Yz8k9X+e5X5RTjecRt9iBUs6/RJzv3aGRttgN9SIZsmFWKjqy3mWt4MmFYMzf8gfVi4tX0qX7MSpX
# DATA 3rSc9nU2VBz73g9W1r4YphIeKBz8t57hL1wOroDZPW7aA2p38MFQewEPJfMlNhWb52fCG5COAj4Rqy3KUxsuaFrIx5EXPfJrHqK6
# DATA HuYglOannA/epRTFScX7wSyc8jnfIZ/dp4fUYX42Vo/SGsHqyCY92YbAgk+4m94MrQZKaKp4A3Zk3vEKMW7NI8DniTnbhBYIZB/h
# DATA XJqh4fkrHHOGweF0NytDeO8vTLjXm+Iysx/JOyL6aTEDbEgrHrAU/5gypIqHCPJQjxkAqaluQ3A5ZgqA4SIhFLFYZUP4Zh62NSk4
# DATA 9ObQ23noLW9hjl/H8etcFLZtBIjXxbvzAFvYLDoIvAaxTRDnGQaeZ8fxts1dYnefZ9PV5ZAcr38w/sCiiNqSo69xY2MQEhzLMQFd
# DATA ySoKuDfZvyMxUd0Bp7wehUaS1MxzZrjKrnBUjLd/VJq8iUhzYVPxeUMULk4C3m/UVJtJwhnvPqrIyH6b81jIqkQhjDng2w4Z1U+Z
# DATA fJoLJpv1SusKsymREfpZR2n4wh0JtKpM6XtMpsxDd2Ie8LPM+XjzvdqBX71zO1aosHhPU93T3HJPrapuog/ZXbclW1lRFFbXtalW
# DATA wejBrBvMbcojgg38BAOJZELv5T3BqpxqNRTeS5tmdklGnuiYXzQjPz2XGrgtSWD+pGpL1mntVLJLeoeauXLPApwBJmTWAGBTUzFo
# DATA lG6/oFKB+MUAynfJGdL4LKBRR62t/g8fG0655zNQNI42SgRHVrz7g4HHZ2IVLEi1+8wwpPcO1lAUqycmAsbTLkC/LoFeBqUCxGnE
# DATA wRuxC4PeNluMx/zjAsuw5NSjRIP/H6ahMO8IiY3w/kS9iKpYqOo1iZS2eSzYppwFgiUAFgylMRJhXhOlmBZSkaYy+GmWK8brYxDo
# DATA W6McfGAvZL5MrjQe4KVJuDW++ajZdoAOODvgfB5wLgAkh5wdct4Oh58DxsoP6W3cOVLhzAsGqjdksLnA2QjnYnjemBHxYTinBp0e
# DATA CbVdnnpRtMXiIfxWrCggM6ZE4UMsguRCfBbbFaUV1JbFO6M6889pImfd2SnHdQmZGZJKIBjsUwLfYiDZZTLseDjE9i/Q9PFYkHqj
# DATA +IR+9qiFxF1yXVc8BS5AaUm5O4bfxTgTD3lg4Dq36CslZsXFyTu9ecDRzPsJ3NXYeDpTIrto73BQLugTxgGR5gmNWFnJ4HnLPGWQ
# DATA DdEsmRqMU94uBqSDIh4RFkv1qDagxhvRaMatxMWUUz6UwpRJxRFGJOh0JHMnATE6XhZPCDXOFbtgAFTw0NNMIVvK+Uaw5JF4e0HR
# DATA hhKqRBvrMj5Q8cdhGFKxBtGQqf1odgegBoJD7GHEPgQyq7lswWAdZfoFXRG/MAT0PmQ5H491CpEgIyvWpkVgkExRF8Qgut5iKUa9
# DATA nMOesUl0SyE/CNM1BRRYkTPhVUJVY+qEUjlueQJWeBjZGF2QvU4SrgOxaNKSxpFQigsGEc7eiaMTnKrIJMl6PwD/y4AqkXAhYz8U
# DATA HzhvQWCCn3goEVcdUmaxM1j3RN4peFJPpTXV6TBKJrw4sm5uy4X6kOpG5uPQ+p3hGCnBJMO2Tj3IoOds8TuV+LXcT/XB5khQQE3P
# DATA g1SwMI9O3rua3JNGVxZ7YCitJL9NDJk6z0OGx5gaEPCllg4W8wjDRpAwT9dEMU8y+6kMKNCXkrAxIQRcV1OKjaX9q2l8IvaJXkJd
# DATA BGMkCFt1gd+IOf059lWitqUvUoFmCCXw0Mi+TXCJFVdA56dWxpaGaGxEuhKeLiTU3FR9hJGowqSE1OQ4II0dGcEKg2xuGOYpwnRZ
# DATA ZJM18wmbVtbC+YKZv4Fo/8mTktHQmR9B5DdZ2go6/9/ZL05/f/r16f86/UJp5Hxx+if6/+dnv/ZO/xWaNvTDZ/Tvr1elc/4H/fAl
# DATA 3fQl7mfxmz+d/er0C4++/NaI6HxFicpl/gqhnZ+f/arknf0dPUfP4Dao53xNb/oDy/j8A/0gmjp/OP3y7Jc6M3+mW34vQj0Q23Fa
# DATA Oi/AbAaDMo4v0YDToz/zHGn2URhTOknU1xCs4r35aDYW/zzmETGUsSEdRTMaLcZWNEIPjlhFnIVZzCCbC8XjsfJP9FJN87tVVAfL
# DATA iSo91VOctE5+fqNHkJsW1lnXMtcnr5OZjrkVkC67XHxgLHzT5u535Dt79CtW2GG/ptx6rDa3wpk6gZ0dm+3qJXaw9h4y+kTjlLIQ
# DATA I4Nf1B4CMmkY5oDpiPwJ1yPT7adzzFQLu5W1NCeSMIdSovmKvs755rc5oLmmZz0rmZ3zi+F0dhwSuA4koAV3LgkAXpLg5o05/2vx
# DATA /Tu5/ot6/ptx/GKeq/WQafA8f73rOsR4rBpgKZ78q9eUd1XIg143mamVRNV4VGcJXqqEb0KpmlTVTclTFNheMlrORxNORQ6YcAXt
# DATA KsGjmixbiKSBeMzyMgus1IIlfY7anqv4rByTGwbHMbyC0prROcYLRNyE3Sk9qBGDOld3mOEFUSxC7Acw4iSYzu2wWD+eOY0dp7Hj
# DATA NHauU2NnV6+y0zRnV5R8w5D/Moj/KgC/U9txajtObcep7Ti1Hae249R2nNqOU9txajtObcep7Ti1Hae249R2nNqOU9txajtObcep
# DATA 7Ti1Hae249R2nNqOU9txajtObcep7TxPajt+M7is2k572Bz2XyC1ndW15500d7h2Ve1hV6bH72q1cgxpzUah1hutTl43Jww7QyVs
# DATA hMONlL0+J1pvMQ1In1P1JRmmyqg1WnkRnzpV+BpppHbDa/hVD+o2tWZ3XOtUPb9VUO1p1ZrNTm9VKadR9xq17o9q3cao0Tn2/eak
# DATA 1q551R/VqvVRo31cr+Wz0PcHjV5vTSGanWpWiJrfNYWo5xPwu/6guarYQxXrNdr+SNWipZ5jHlhRz2ldQj2HLdZSzyHjz6nnNBud
# DATA 4DLqOc1BOKxl6jktv1VrD4x6Tr/TGw66mXpOq9Wsda5fPUfZeJnN2PiFuijoaHebu2ldoKrOfqTUPT4pdRhJ5daYmv3R4c5KO8W3
# DATA qQC3HdoSiKHuwtGCq5HbsVNcldtRE82OAato40PeyTEKBvHJQdVDdKPq6ZbMCfRwv159hQ67G2jelvWTXK0XbsqtlYk7L4jhHG7Y
# DATA D7DqrZRK0rpIrazbbklZDTXKtemOkllGw+Tv/FCqGjM2q/jkWvscjJirPLsxVWH05AUoxKnsOJUdp7LjVHacyo5T2XEqO05lx6ns
# DATA OJUdp7LjVHZeLpWdaCj4DesesPjH9jexnbvKYyrHJb+V2Bb3D59YMj2Ppd5QGXc5GZw6Msncoicgv/PxK7dW36GM+lA7FPWS1Ruz
# DATA W9QBDbqLce6hEgl6D8e4pOczlB8v+XSOfmsxSxXvb9QZeOtQGh88Q1uTQZkslPUN9MOr2zz+FVWFwcymqLw4VZk/mmdlptHx41fe
# DATA sU7emWLQcKlKIBPdwjkfdwTdHUHf+Qh6/kCYO4vuzqKvnhrcyLf5PJxRL9h4rrfY5DQc+WMCWhhzmrGlKOLbaBAGaU66hU9Eg9kS
# DATA ykXsaVIazuScsGZS4a10hdOyu55B5yIwPyN8OZPzKUpQehVCqDPh4+sx7SLyt+YwqNpltcpfr7ArTJA/KTZ4RRyuf8z4zM0V3m4L
# DATA +s+Q0zHZi1KrqjezvBtAzNTo8jnP8W7dYYZP+6kVhnYgShzuxIAm9zG56yZCdzWkclrfU5833y3H65nljj9tvpPHXEUz2w833yfj
# DATA NpefP20hlZeDpprOXXCozeYOF7OFyz1nCYif27Su2S+I1vNQp+cB8knXebHOCmSbHNY3o4Cgara8ZMG18Z+/+e+mHMWMW/U/Y4pS
# DATA jDnjYJbxr6qlRN6TlixAkQCMFjMVwxRM8MxFDbbSiKyQRZmC2Yxskvl1aWBG76NJ7HQux//BxzoH/5HmoWWual780CSzJ2Tc6rC4
# DATA innZPTM7+ay7Rnaw2gTOcFkVxdSMPnpJFzgWzJZC91pCAEXW1gs1UWaoF22gv/+fmxtIG700z9toBjLkVDfQhycx9dGEBjZPn/JL
# DATA FQShMWkxRSSSXNKs4r1NXh4gZxIfCyEFlYEJB0BscBTysIoGkv3Dqp1CzW6hWuvpW8WU4MbaxQwLF22Wf/wfm5tFDTHSKkIH2o8T
# DATA moyYnjNVE2G5zNOcHnO6Mq+yfPJmATrWQKCDMPgOaQyPT1QT5XEkU7MzLM75QetyNAeIfvpWskt0Yw2VjcsXHuF+vbml9BgvTfVR
# DATA kEw83t2VDXEnuCbiOINjcGFTyxxRw/D6Bca6UNz9dCBUGiGzx4JnOpxCBEdaQM0GeiErd0Rz4eTA7lj7Z1adePr2yYpxY63zNB7o
# DATA //7X3T3Q63CyYSIuweIBnzCupnwlDxXS5i4VjJm9PPAmC/I/4yDBPrkZ6JNR0d6PBDwqB0MQCRoG0m3Q4k/fErnsvghd5Z927SoP
# DATA 4uHc68HsA7RONqzBx/eoiibgsgFnTJ88DyYHzAgdDH4SYH+OsvgUjZUwHo8m0RjnDVBTYKkgpP7pIhK2GrAgMrGKNKBmhL6CrpIr
# DATA xqUaKA8CJaJpg0BzRar73nuxjj1qTiGefaiYYJyIKiMcdMyDuG5YRfzzNNpBLwe5ixPndqG0S4TSXOTsJYmcXVSv+7lgd8ztv9wu
# DATA 2y1zbnKkc2zVJER5xEGtjcrdzykL5AtEmnYeN7S97/E6VLxXe8mVa3mvpRHdpOi9WnJ1m2HHluALJkEVr2YosTmYVJLYkbBBnsQm
# DATA cJEFmZRqnwoITyDKbWj+soYueYtU5EtBC0jJYGeEFCEtcmGvsRrFz802mfFpXooL/D1EuqZHEA0UgXHh7TFU4BazoBa+UZxZB4ZO
# DATA FLA6IxW1mUQ9jpkQYp1La2HeA/TtYSMu+DaPc/Ygm9mksni7KjhRp1mHF+5CXVuo4crLBB7tJBx8dPBxZ/ho25pbh3XrsE+JGjeC
# DATA 1OtZh31XdD9tpuhM8fDZKFXchEo47/2BefGxwdwyp/opk9dWt66sF2YLSdny2Ka1RXt5w16t2XR/IdBeWErY9FQu/JuLaW96ohim
# DATA LIZZNz1XjJ4Vo4IbV05zrcCbrJBTmNMgGrA9yELTq3c0faVqFnUv9Mtlz6loiatzplrpvLgIjkPmWn/PRlSe1r2nQd3GVBIy06/e
# DATA QUWcNxVMlrkO9OJKiGOhac5KqDOM9KlCqvHYfks40/5EZpwMwUM9kzIiktR/zGrVgqECpUbP4Lk39ECCscV2z54iCOEJgIHs6qmP
# DATA gMRl7JF1x4GElnlfOeUExN1YoFFP3I5XGy6bN64PGme2lu0thI6nHqOopQstfL4G+DcHJVvigEyFFE9y2oD/XYn4fX36J/r3j6df
# DATA QobvSw/fWJbva2j9/en0C4jyraoD/s/TP7Pi3+/U3V+efuWxUOBvT/9w9n+e/v7087Of07N/UIl+pSQEvzr7Ba7Rb1+ffebRFygS
# DATA ihAglAmRB3kOgoWsG/hnJwb4IqD+3Ng9DE8IO/AkehaAulaJAGBUnwxBH9EDZZeWAaGBD6uy95WsbtxjzQM1PPf0oKXH7MWMX4Mu
# DATA xOkRyOhL/CScL2ZbJQDvg+rCGyxSbHah/uwEAHN4X48SN63/t9os16f+xwiLFVayW3P2VtQzvx0uw1kUEtrQ97+pLnhgGYKEdpxc
# DATA sQwgs4exJPRizv5fndGiLuaUAHdtwquXAqSxBovg1Oen0RCDDovBs4gztssl8SNw6IR8dlmgPAArrJAGt/4cWxgWTP0vP6Zq84ne
# DATA e6INTUKqhMRZ4wbTuOhouiILuLtZbsY6Kx3vWYkD7l4YJxLoEMLVIQQtDXgpYPByBAFvDBRcAybYCRJcGBHcLCAQEy1Wh4EBz02v
# DATA ug5JQKvUavlrQxa1uBiHLx4uvaMkGCwCJfqXZqsPoDHMr7Gx1GB+UWIpmz6xNH/MoSestTEtYjoL+/D8BortJA5o/Dozc1OBU9lH
# DATA RxU4hHwZG2A5HpZhnDzOkg1VPLDY4vhsIMgBMTpWwFN5UNpqKP4soUspr6Wq1lbwTRYJObN8o6m+ivdeCAE5uSCb9h4sAEOSeHE0
# DATA 8hZTaqa5nGHnF6dORtDJCDoZwWuUEdzZDe00SboooL7ROcJlpghXOUNwqoJOVdCpCjpVQacq6FQFnaqgUxV0qoJOVdCpCjpVQacq
# DATA 6FQFnaqgUxV0qoJOVdCpCjpVQacq6FQFnaqgUxV0qoJOVdCpCjpVwedGVTBsh4Nh7ZKqgrWOHzaCF0hVsLgCvZOmYF48r9uwxPPa
# DATA VSOe187X66AfNgbDNep7Ld9W32tk6nut7sa6zRpmUqt2PL/W9mq1htdpe91mudb0vVqjRu1FV/221+kUZPnarW6n11kny5fLMu/D
# DATA XM0vvdCSPKy1TX6beYHJatjqt9c87/t+9ny9mkkmdnZ7vi6vVPXV9LP62u35RtPKf92q7x3f3+xYko+Nevui76+17PauZfmv75h/
# DATA 216kbfnxxm6Pt9p28W2xxx2rXx5RxW91L/r+fO1Vd3j9RUQipZNokUgZyyyRyH47GLRreZFI84gRifSr9V6zmxOJ9HuNdquZiUT2
# DATA q4PqYGhEIhv9VqfTyEQih7VBqzO8dpHIKcbzcvpwma1zyBHK4/AK1h18K9ShMRfjB/NajQhz0EdeRrMZTOvX7GFRFW4nUwF3UR7f
# DATA W6nYd2qUs5tiZS6jetFD6SJKC+p7VJU83rXWKi1L1dCzq0Xd5uldLfm60bNW7JPPBVoLgo5bdiio/QhSjnJKP0zCA5BeblZpNPVQ
# DATA KhR3C/QrNnJpa3txMMU0meDBFTMR+OTvUlOcglOBdCqQTgXSqUA6FUinAulUIJ0KpFOBdCqQTgXSqUC+ZCqQqyKOk+DoLqAejeo4
# DATA Y0ZFvi1f9UkWVIKSXHzXZhRAr7pFT5MtvIUNkXu1/Vsfv/Ifv6mw4uH9tTwD/MyepB/M5LAB3kjJ7Jt0fKTz759LOq+jx/PxpUkw
# DATA XQwD5umXU11yHpG680yOvuFQVSCSC+EjupEPfxIcSMm15RQSc2d03Ol7d/r+nNP3a45wubP47iz+05zF38jHea1n9IURMeaDyNlx
# DATA b3Errxp+zmdPH3MTXJ3i7UCjarIw5AOyCnXuTSb7SiVR99ApB0AyQj+dhBnWzAXDaNlu5pkkJ9FU1r2qinWSV4EU3yT22/Cvm/UU
# DATA jVO2TeWi+bYSMVm3r5nc+811mfetrHdyGa9Wmpuzbvy9nXV9UdnR3iA8SkKaqp9TAistUwL7milBa2311+3ar/lbKn8jQ6fuJbBo
# DATA GSBeVHZOy+OyHiLdmUhv1kfcc7AP86b5+i5Dr4pwZL23zDq5fQOT7At9vjR3mM5lKJEnRZ7RmESWBt/cW4qUY25c0rwDzF+hU6Nx
# DATA hECgAoiY780ENgwizP34MXAIM6XGSbAUxyPNyb4/1cQaR4uAPM48DJkaXBFbfEoDHMEvHK1XpCBrcrQDgec378B6wSs6ZO2Q9TnI
# DATA ugCaHKp2qDqHqjdrKz1PzFf5XhCY+jLkVz+E/p5hO8IqdsZ1xHwyCImXDH+TSBeHkyidMQWN96FRV2Hwzrw5ISJzJyErs5Y8vWcD
# DATA XimcYRk/oUdgP0VEnVdwXCG7MveR638rUtRHoziJfhobyhvF4B94aTCEvk6YEChiCibTKukszhjSmaKISaPULCIM0iV73lE8CUHK
# DATA w7MJwn0l0ckQKh7cS96aHGsECMGDVUq1hVUExQaOrQobpgw5bDMIdd7fATFPfgDE1gnF2gM9yGxANJhoMQ0Y2JBdVbzXomkMG6Jn
# DATA tMyuBgLT8NGcgSQvqaCC1DgapwhbqRFWQSAxgQm/zBIKXQcm1pbtr2xhhHF8pEv4AU40S7uJWeXmbBEWZMH+EWVkRUZ3QSi8xkvF
# DATA ls8jfvpQLC3zG3pTpNC/psz/OgRVOxdCM5Ky6CnLhXl8Fgxy26jeebqtUO8LnZf0inCpKLPgqWcTHsKkjMIKJvSzvaw9OACYgdNg
# DATA bgjDMn9EdUEGS2WUCafiU6Iqwy7XMfaXsCnjCE1iG/QyRWycc/OIEpgTOIwGUIOteG/E3CXh/gwzGUjgFGAcYvBLrNysKCAxsjqX
# DATA 99XkpReoxl5YDPpmPcVokpor4iSWckGT7KvJWf55/jE/9dKLU7lpVZWnQGo8y8YyViwQy81E7RXN/lO9r2aUJ8bBUkmH56FKSiPh
# DATA 1b7TZxfKcj2DaCLjz9W+AdsU772nfQfKNAun/Wh8tW/hPdxv6h6kl9DsEfRq39cUAYthaPYMUcdjLDml3pZ/1+3F+No0aL958yun
# DATA ROumVrtTBruJ1Dd+InVR6dnni0LY7Om9Dg3TYmVfuYLpGqbj8/VLxzkFBeEA5jBknld4i7zu88Wj/CJSiO4ot+DlNpZrEJ7RrUq9
# DATA mMlGZWVynE17S94RGJqzOQ1mYV6ACTC2Wpl5aJ+mwDZ/rLC2YtKUzguz0iyaUIgkaPwtBLo5qyX0chyeTyQNm5wEMy3ksFMbrGnR
# DATA 95OQI+o5Nuw0TFOtVfgSQbdM4aoXPAyTnLzVv5x+AdWps89O/6Q0qH7PMlefn/0fLFf1v72zv4fM1OlvV8Wt/hlqVSxIBR2rz87+
# DATA 0Tv93dmvTv98+sXZLynRL0ve6b/RLX+k7z/Hd+/0a5MaVLM2C179HLpW9F+nafUiKNmSDeN5BBvIwJgCO2C5Z3ERhLYi9gQDhCZA
# DATA V64GJ8zJJKQx5aAFj0tDJcwzkEsxxjjZXysaeTRypBzp2iph9Ro20KKfhBgsnICVDUBlELhp9apii1yfdhUooQeF966VrGITMze+
# DATA wQZ3PWJV5PVmatMvrBSbhONBsOR9hGQfD0MnWHVeu125TtVr6AbcArMwwVlRZqzHcbwhC2zL6UuPsDu4TNQqiLUFT6/3gyz/KAkH
# DATA UYhoNDQKaEwNE0S7suUUNS5GU4JDC6lhb7JIZTwTGLYUVe9+NAtXVKx2sdTNeKbQ9Z6VetUuhXC6VQ4FXBoFaJmqSzj/lyLydEOO
# DATA /8r9/k5uf1evf1NOX4wxX3rj5J9VZ7kO9al8Eb1ROJ4BnRDwgASzyVxW4GS0nI8mWJGVoh+IqwXRO064zPkDpKVRLbI6SgMm1Ize
# DATA JoAfHJOfTHV1JEJtxlsPsCabLJhLkfI/iYwu0HbtKbU7AhGmEEvUIZ/pEkfMud/gzCXEYQEClidiX5AKhCij/w9y8IL3AepNFEoK
# DATA iF/CBAqQmqJ/sKcCOE+vkS/mMeih+qzU5QSmnMCUE5i6PoGp8/zITnOZ3aHuDaL2y4D2q8HsTknKKUk5JSmnJOWUpJySlFOSckpS
# DATA TknKKUk5JSmnJOWUpJySlFOSckpSTknKKUk5JSmnJOWUpJySlFOSckpSTknKKUk5JSmnJPXcKEm16o2W376kktRwOGwO+i+QklR+
# DATA 5XknHSm7UvyWV293Pi03yrVOx6s1G2W/6tPfmlejfxpdj77ma6gfdnr15qoeVLft+VB9qnu1amdSrvn0T0N9LQhBUSVX+711QlC1
# DATA riRM5Y/IcWvpo7olvVRvtqymVzpIIkqUF64KG0HYDFcy2mjXPL9DxW56tbo/qXfKtUZTfVvJZ9jrDdfms75qX9Wm12g2R61q7d1a
# DATA w/candqoqfniLA2sZsMP1yW5arGtBuW0XvtRtzGpen6zTP/UOhOfXkPN0sHnst+hL6s/FF7a6bTqfn/LSy8idSQ9REsdSWezpI56
# DATA 1XbNH+Sljob8P1vqiL4Gw2pO6mhYGwx7tUzqqN2jqgqM1NEg6De7zUzqqNNoVmvNa5c64h0mZYYetpaQymx+9lmDJ/Tkv9TN7cmA
# DATA rWkkM4NtIj/subI376A+lAvCtUwQTpbeVgWKrLRXA/LsYWXbHD0UPtxVnEgjDb+YgHcBf73lse3Oe6MIkdWCdizQEwi9uTyFxm2j
# DATA VduqafP1s7k4TknIKQk5JSGnJOSUhJySkFMSckpCTknIKQk5JSGnJPTSKwkNlY4QH72iApdO7g6/K5dGy4GsHkLsh8BNKTU/pQEj
# DATA Sr66NFeXIY3I6rJWH3oL6bKC0PAW1dAR6wN9RDmUiyd5ISL1+wNKnn9O1/789hSkSAAL9D6+b7n2vg/jeTCW831817vBfFThuMHe
# DATA 8NbJrfTWUt1s6wxlJ1ncUWl3VDp/VNo61+QOTLsD05up/J6Dg9Q4kzrMzDxYegF+z9Gbz5n5ROwZLWAowmE3JfwM2rzxOD7ZftZ3
# DATA Ej3i48ezJI6H+vwxeMZNRyX/i60oiyRMn4LbnDxiskRR5lQlKJ8+bnnfSxczDKrhQPXoKDXKR4RslLBRQg4P1gk6vXE0xyJOTJOH
# DATA lJmwRciknywmvUNww0RTPo+dmkPVQwR7j/n87kcI4eYYTBLmdBcG7bQfx/xEfzEDzbaca97GoP06MESylH10HruorGhDkKyDBRBJ
# DATA cqtOw3CQ6uFMypvOE4HL1I6jeDzgs67IORWW5sBMB45WGeK3I8ryeMlE4abaTNsJsw7TpONUumZF5zJgIjeO5yg6XerFJ2MvGKcx
# DATA HwzeShH+Fpk3dx05tk1vDROr8Ziwucdok6tL3xyl+hT9CWwRwzOT+4xxvhfjeMVjRvVsJO9jQ0oIevRozCdzcTY+rXivM1sz266n
# DATA BWpgDpR5pIrSBgNsBOK0zDFExeofzM8jdeea4zyfkCMxvILYjorz7x6O0uBl1HWCCb+OHB23jqKE7y/m0rjYVjNTp4GFJ96c98aV
# DATA caRUuGAWPwVNPYvjpIbR/KGkJ/EVTpGg4diuksic5w6SyeV4zV8TImpUHXX+CxOboxNeNbP5B6h8NN4QwWkZna6B0DzTthTCIzQF
# DATA A1Ev4yO4Bk5zw8zIoGaq+h6GWfi8a6A4v8/DvsFKik3i5pjAvzkHubNE3IzCzSjyM4qiSblphZtW7Dx92Dj9uL5pxQNURSaHI9nR
# DATA U4rnnhvwJiRKJZBGlzny5e0dnSeLqR8wA5a5kKlzVC8jSFrdLOuZhfbolu/rL97et8/LrP2gyXDuYqbi2VmX50bTynJ3VwVVjjey
# DATA Qsl4vkMu1e2ZxKv6noNUK1mzK7OeV0jdkjUJetLPuajkDpnUD5pcmgsZrq20z8uovy2jG4VQZf4Kb2X1tBdXDVW6WpTmyY4MZ+lb
# DATA NLZQ7/COzFy85LU63/aM3XoTgtSpV2+oe04Qn6ZZPk2kw6MEAyU/pSWzMP0W3Sy+kYcj/qp42GRmakROI2arjfpmqMMbw0eyZqKn
# DATA DFgGw6QeaRWozJieyxrLNIFtKlpl8rSsQmDSn01LJHfq9EGoWdB2UDn95mBvp77jsPf2aL4D2t9IoH1RlZ1nTITKO4CzDbKrANQW
# DATA oWHSwUBHsA1fqBRhswrNM6VPfSFoBfm/V6xpVCB6vWpFoxWq3LV6RjuQ11r7qDMKW3wLQVwZB8OSUdBhlLVIRwpgFewUO8WlZdVu
# DATA 8Tuj+r23kgjrNtilyFFEugSN+ugRMAxH/+U8F6sdRnm4QxNIzALDdcsuilVTiEyFn1QdZOAtXAry5AEMTUutiKpBLSa7dr4fYM0K
# DATA OSd8V8i50O6aRRXKHa9fmD4hHKN6WUZpkOI4GbZnW6tFTJ/KS084i7glw+j2O+aWj7VNY1b/5fw+wEqQWqDT0+cwT44a5Bf2eMlk
# DATA bFb9KI9KfBIrEFgE25xRetm6en1puDst5SACbn3o8FjaQf90+sXpH06/PvvZ6ZcQ/Tn9/dmvWNQH6kE/Yw2fz+g3qAv9elU8aOXh
# DATA 0z+d/QpyQz87/fPZZ6efn/6OfvwlaxB9VfLo0xenX5XpiS+RtMf3fE330DtEWmijmBCljrd8Tm+gG52g0POPqH8I/jJeJ+bRRKmF
# DATA LUuyIIhLMtCq3alJeAT9ZU3nLAv/yl6Nc0+YtDmnMk2j8VYNoddHgbAaWJThTkfIQtdqSLhpJaF17XJ9akK8IWAUz8yNH6kL6zWF
# DATA hlE2TL8VzU0k+IrVhETUmPGCxIosRZ+XXUdolxa7cjWh+54Ir0MIvDxf9ELT8hLBj7CHduLJTvCK925MFjA1QojUiMfgewelB9YI
# DATA mMMDsCxQm10CfB7Lpo8E4cMJ6zFKsI7Bl4g1giS2KB603SQ3g5g1/exZSQdtL4ITDXKe/iKeXusEXdLBvxyhs5ty7tfi23dy7Rfz
# DATA 7Nfv2MUsV2sg2+h6c73lOoSCspKBRIsSSFfzPEfEDZs19eY/nd+FKTsfcmI5Ed2AUICJ+HfWN8ESGKutqC2h/JZJMKXSpabcUlqT
# DATA vMgMTWY0hE3nO8kGAV/NcZAf9UApDRMa7TKnH8lyv17YQjJMJsciRkYBKAmlqowk8lIElUuWp48h8xMPRboYLyJD9B7MUeyIIx7R
# DATA 0KNe9VDUUE5ooMCeQfRB3mCQoO50QNSpBzn1IKcedI3qQbv5lB1Fzc/HvDcM3i+D3Z8WujvtIKcd5LSDnHaQ0w5y2kFOO8hpBznt
# DATA IKcd5LSDnHaQ0w5y2kFOO8hpBzntIKcd5LSDnHaQ0w5y2kFOO8hpBzntIKcd5LSDnHbQc6MdFFaH1aF/Se2gWqfeb1ZfIO2g1XXn
# DATA nfSDjkyReRdhXmtm0AwHw+omrZl7d/pRAvwvwj6+FEQJ+7SZpIHpDWo1pTCUu71VbZxzu6XzQ2l7dI9Hv5VrXfpbpX+7ze/T9XGt
# DATA W6VrLc+vNehaq9zulv2GP2p03/UhWNTujNqNSa3eLDeao9a6nDT8TRlXAka3j3IG1PBryAy9YVKuedVjkejZUo3hsNdtrZdIqq6Y
# DATA J+W56VdHrUb1XZS60W0eN6qTRrVRblTpU1GCqBu0e611SfsXVwMSm9dqQNJ9LDUgKka/Xc+rAdXa9U6ja6sB+dVGpznIqQH5nWa9
# DATA FWRqQL3hoDEYGDWgZr3d64SZGtBw2B92+tetBqRAyfrAhy5rAWspT4SNa+XtKMSjm+F2snuLwj9morRuUqTDaJjrlhqVBuv/+Kz/
# DATA s7oe1cpnSoMba5gW7MIFoRoPkvIRpsbQs6gOwqOStfZuf/b87uxR6Vv1arPd6nHYb7+0OaXuBZPSWU5nYf+iqkQa8yJ6uAKprBW5
# DATA zYvjailcYsLllH6YhAeDIHm4WXsoq+GSnfXNmKMAe8WGGDs5JSGnJOSUhJySkFMSckpCTknIKQk5JSGnJOSUhJyS0EurJKSUfj60
# DATA jnVl57nz57iKMjyiGySnvKmOtLoQdgSgG0Gdpz+psJjP6/GECdBXDnnz8TYsJQlbVYCDKvFUHV/ThLT5g2LSR2Uip09auDPO7oxz
# DATA 7qiNO+rsjjpf8qjzRvLB6zkC/VbEXBd8lpZDkMXTs/oo9PNGt3ETfNzKucB0yF4VZThKudefnEfRbJ41A1Z2xZA0d9ZyczdtkuZa
# DATA rZqnaW5uobpm5wdKFzV68YU7gmUNi7LckxFc64fuxDyY2hTSLV7u+YDGPiUvxHZy53asSALXPNHi6iLf4t325kn4kLkiz32syS+y
# DATA YcAEgIbpk/PP3pbS7EBU/aa2T5isB5N9cVmq3w2DdAHSaBys7QdJRlD9YC6UfDSSxPFcbpBjzaD1CY5A9ox41An5rIr3Q3Zu4/CY
# DATA jAYDIAbViUqbu7ESp4kTQzyUxAQnK94HvAAg0EgeYL5FRexH7mSJhqaGiOY5+mqIaeWO7cs5Ui9Z4Iw3jlwHOGAPDkfjz8EfSIiN
# DATA bJYbP6XZ2SKdhcJ/yIzZwXQxhCNOMJeSBKGLNIiGQ1xZ9JhPPYKfpsRYdmcd1lMkBFSE+c4E19+Uc76O3trBVwu+Orz6UuDVi3Jb
# DATA P2PKHl7XzhZgt3Nb3ydvxKCRASTj2DSjomAdhXQLx/VNk/28EHwX10FrvWrXV05tvZbT6bL01tmiv4ZjgigU9gmhLMo2l5FaM/xZ
# DATA EqQRQU1eCqLXVbzXhDeIZklCVhMGU0CUj0AiJHQvKZwby4yKgiObG2AUoa5IEz8ThosJ8xCoe0hv0IohFzOcH2giFsPqZMLhLxfj
# DATA Sa5mHBhyYKgwprponovm5cfOjSjqGRMash4whIvj8Vh49ouC3aqfBGlG4Vfx3hKdbkZJ6+j5clx+syTuhwOocQsVXZx8uggllvM0
# DATA +tz3IyPqbNR45+RBtSbgJJqL1LR4Uo+5XDgHC+7kR8HiiLzmB+SGtVpgiRMQWCLLPUreAQNGMBwiKMahkizkafz021P4+7no1y6U
# DATA WkQ46YUDkKANwl5CHllUkdmFMgkgdihtlbIW75/RM4occECmgDgocwoqaJBqdAHmOMRrEgmWKvJpwgCDcdgLkor3DvATsklGSpUb
# DATA KCGwQYABBpIIvbEQr42YGG8dkSF/TC3WQgnJplC9/pQaPhqC520SYu0v6m8VIx8xqzUbz3SOCA5HkU2RP4IoRzwcekfksnQRZZ+k
# DATA N15QpfYDMDayHUNePTgJlhKY0vlUbZjqsA5XH/sBSkblnOolFQZuxJeYhftQ0RqCCjPhkwXKcI0554Q15rAf1hvxepSBcGPUWZWa
# DATA PY34FtCEsz54RlQNwinTswjGxFT4CMokTP8Ujennko5DcQEysZ1+kCRLZm68T3UWcNxOJSQK8yIep3V8jgOm5Msq6b0w4lJJnFix
# DATA XyIkdxTHAyvcLm+NqaORNxxKX8s34eXEvtGXl8z6SGPMqxcW+0berlrsW3B5JB1c8RdGUwjHh4NrEP1+DZr3ii5UbR25Bo3vjwos
# DATA pNfyJhb3fgddQ8YY8muyLScVxZyrfRufAvrIqCRihWgWRIn3ENHiYLV016ko/s2Y6ljiMnGQDI4QW7flZf5fJSPzNYu6QB3mC+/0
# DATA y9N/Pfvs7FerejL/Qvf9/vS3IvnCd7HyC1Rhvj79I338nLVkvix5Rl/my9M/nH4OuZov8VNZP/WlR18/10nRbfTCn5/9QonLUD7O
# DATA /t5jjZnfQpsGKjROVOYFkGmcas2ulVjcLIwhAa0891wIpl/X8zWJexzxtm04OSUaxty9TC+cKXcZx0fZ065wMR1sVZm5z7dkb3Ya
# DATA M7nZnBkZblplZrVdrk9jhgto7voeiMSprsfD4n0DcD8bQS/s950nwfIqpWWoD6SEsRMhMKeZBtAYz8TQEE5cZntTXbmqjBmEBhHB
# DATA eD6xJ1CH4CueAsl99Mhju/A+4O0BErY9wv7IdZvKRfsQHO2a6RttNg3nzGmOvR/kw9MVDZltlrcZp6z0oWelH7Mt+049xrn0p3Lp
# DATA Wk7mUp785YjJ3pwXvwYnvpMP39GFX7cHF1ssFjvbNvkMe8x1SMoUC5opyxjOiSznVJthoCRmEH5jugFEuqbUpKms1qIYRj9D3Cqk
# DATA J46jhOVi0FhaVoZKHqS4iCPjRlEYq6HiWC8gIrME2uLYrqR4JNvMME2gj72xRNyOkpDPA0i1661uKrZO3h9UCPz9XD2SQ/h/rpLE
# DATA wgx5mZEwcWIxTizGicVco1jMOT5jN0n4c5HtjcLzS+lUPxU4d/owTh/G6cM4fRinD+P0YZw+jNOHcfowTh/G6cM4fRinD+P0YZw+
# DATA jNOHcfowTh/G6cM4fRinD+P0YZw+jNOHcfowTh/G6cM4fZjnRh+m1W70GtVL6sMMh0N/MHyB9GGKa847qcPY1VKverVme1Rv14/9
# DATA buP79D1fI712u90YrFZn0/dqnSpVaPvYb7S+T9/zz5FtdnpKl4XbUtpKGm4pOix+jlei0c23caNRyEgv7LaLCfp+/bIJDqpdv91a
# DATA SbDjX20O643a1eawIaZzdTm0G4Xa8grq0GqUCya4oZWtRrmSHNqNciU5tBvlSnJoN0pdEr+6nnLBBM/vKVeSQ7tRriSHdqNcSQ5z
# DATA jdJsXG1PuWCC5/eUK8lhrlGuIoe5RrmKHDZ9qy93861cqxdSVBcSVftF598K6wUprla3ETTWiqWtEx1rNuuW6JiknxhJMAuk6FRX
# DATA 9NP85tMl0Ox0rQSa3YsnkCtCt/WURdgtgYvomQlG03pmAvcsPbOg0WrUw7ye2ZD/Z+uZ0dduOMzpmYWdQdAbZHpm7V6r1WwZPbNB
# DATA q18LOpmeWaffCPxr1zNTUQ+1ocHMhCQYT1iSAxRW9EIvUpv5WYdXKtcs+udTLuqYfS8kEBsFJclJYS/KmuTsQCQv8uRTV+u+52fD
# DATA TF/W75LTt9Pk+CjcbamoucvitJVqcdXZjploG8mHnX2ZyK+sHtbq1iKxurfm56Mw2lx5j+UoGMQnvBCDFbeqp23OqtsuByx4Vmxm
# DATA cxv20+lJrKrt6mYNNLtOz4loWLVVsEmeLPtOCM0JoTkhNCeE5oTQnBCaE0JzQmhOCM0JoTkhNCeE9nILoT1W1h1Rw91VUmb4TIUu
# DATA cZHURRzdQ0XI7cK6eZcGNrKZPZhWdLd6GN3hJw6jW7f2H+Mi33YYDfdOoimhK8Jhy9k8fhUg/gOIYkx+xOnsP9Y9aHaXhdZYCGSv
# DATA 4Xcb3Vbb77Zuc5b2v8t/VBZ6d4EBf0iz97ovA29t/3AQP5Z3FF+x19s/fMK0mXu9H1c/uXeX3rV/KJRvuPBtTvpW7fBJSGBdccFZ
# DATA eRH9N05wT+Vjn+5W7KOzBXk9New9kezBOO6qn38SR9M9Hq2oBqEPh85wS/0oC7R7e0GpR80R3OqVCD1mSF6Vdhzd3YhmxxEaZhzZ
# DATA BnlXuge1G71JykYzR7yWMb7MCHCAHP1+hq0E08HeONo/lDrK/86r0jRxV0PxvVp1P38DXLDKz+u4tyKnp8nYnmjJOnP00zGrOGaV
# DATA VWYVcxjYsas4dpULsqtsJMW+BtaVD0DHpRlAxjHzfTBnlyFeebZEXjehTsdQgK5KJMiLh1yYc2Tp1EPZiKS+59hkVxTpapYgXcuW
# DATA o6ttEaNj+ALTxwfMP9AUBTE6dU8mRqcfWtGIa0lSjwQibdaSY5/0JqLr591ZEzZgQqDn3cgMux+ehGMaRM+516+qe6cEgQv37i5d
# DATA x+aNXs4t+sKq1v2V1mgQf5QSeggHhmrP0OsQyDK0OALfi1Q7rCS3G20Pk9h4abxIoOU7FDkV8G8LagSHQ6ZPJ1ELAolTReNDRVx6
# DATA 6tC9IYuhd66wxYzq92z+HypTnRpmrBuFEZldm9ZGXdUC453U5r4JjCGZL3Gg04HOVdCZoQuHOh3qTM/Fk8+M6+8BSw1xJjnEDclR
# DATA mL8BnUaQbBL1k9iiwFswQlX8dwH1rmkf6har3HfGKWY9SjlDLVLCVHL9eDIJk36kfSAj1yTESgs2LuzM/cclm917INGq3hIxsxC7
# DATA TOBGjYCSaP+SM8VeijX8W+q82ypEVeFZWCJ/UuBUYQ79YwaAzBU++AzptJDTUfmT5QYhHNSZX4s9TcwXOkHqcx55WneYgdJ+agXY
# DATA IWiKvgCtKbkv2oYDNTh/gwHcprv6MRQ3qLsc882vZ183P8NGhLvfx4ct6FIcs0Z4EkK1IQmcxBZ4l2th7PmQDq2OdmaSDjQoGe0O
# DATA jljL6o6qS7suCnJAvBvG9HMJBrM1JQu+3f/Pz/6vlilFMduqZhUUU1SVZCDJfClgjPAdeyZo8mgkyU6Ipn1l4K4Bzxe9+4MBqPHo
# DATA adEC6qOzkfXzRJH1k6G9ggcZ/ol3ZEUUrZgMbEpvqXivBdNMFXA6kEmp/PQWFGHwknqVnKxRCdLHTi5VrwXruUT1NjZXb84WpZaB
# DATA lwXDU0HmwVjX833WkyEnMStJremJNddagE0A82gS2qJss/GCZ880v1wIomcFJBXR9+5HE9TVkNBaOoJYFUNvXKr5+DqLU4boFe9N
# DATA iC/iNYMo7S9SNBCnJIuSV1HLpr9dtH43163qubpWMeLT0DvHB12nb2BvT+DV/+M3dWglDahOsHgwhZ75CeSDyLYWVHfUFjLFT70a
# DATA NWgXQQtZf+mHNAepeO/TkE1T7/ti2GK+UIBinSQ+r+ghvHHovWbfgTOEEi7hmbTa5FXxvk9fQzZkav8rM+RLV/H2ESJXzR+Ro6VJ
# DATA BiWR6Do2cHZIHb8sfE6ZFhi4A8m+YEwzqUNZ8UllLJC7YaSI0wRKehwTQnnwPXCX4mRgyrylgUkkmGpRqpK8jH7DEorkjSv9KBLK
# DATA U+iRHUcx9RD1cCAjz/MxeLQuNHj89SLilU/tvHUjSAWT/ZKPg2GzATIG0sBIpkOodi8dRzOqT+4cPLZA6IynNz3mN9URQTCowqsL
# DATA EysPTd5ROJem4yrEQmIaT0JcOFqEPHDg6WgqExUal+ZXMnxcv/N7nf0SNJEiY9pmWJSwxvwklgFZqhajcSoSmkKUHEYJebcTpKLt
# DATA mGlsI8PwS9N1dP1E9XzCgszqjHfS0ITTijRaH6vJHaWNJyYxFnJ57oCRgmUnZHgBZi1Wbh6uyLKxDVfMFamse9TB1AKvJhIW/y1Q
# DATA 0YKv1N1G3PGkUSrnaT19E0Iu2WzLhVxcyGWNgoKLsnzzoywbAyjPlaJC7qjAqqcc21oL3jia44gzM6GwJCZULJU34RBM9iCfJ+GK
# DATA fdYSDM8zV/l5+knWwQ9ZleSjL/fu0EBa7G/66HvueF1HzvJZ5/LlQjCW4bAoJ7FyJF36bz+GdcjbltO+zopieczibjaZPbfHGmEO
# DATA 6zn+wuVRKzEj/94DxuTGRCCCHEyXZtXq+/EJ5JCXynZe9fjCAtEpQlWveq/T/SENpgBDACEZEn4Vk7BowgY3TU9k9jDHRjuPl46Z
# DATA fz9Siq5amwpitAFhM+jjgruMgFcvfhSu6EXlreWtiAUzOQBJ1bHoz6mQ0uwvw5KTrXMZsx63rXL5zyxL+b8gOXn2aw+KlKe/O/3q
# DATA 9PNVhcvCnX/OBC9xf8k7+xld+5L++/XpV97ZL89+fvoFnsC9X+L2P4gEJt3+9envzv4bxCs9+vAZ3fZHudXpWL4AkM1LOe6fqAOI
# DATA ZqxHoXlyziNBxZPd8l66kAmrbMhn3Vp5kDswfAY7E44ITGUaNcSElTsc4mRYWhjx5vktKpavCQ2YSGU4Ccs8hJNOf9MCloUmuT71
# DATA SuCAY2u4V4bHKujyU/EJZYLmiQ+UScIEp4iIXamgJe+WGAUpx2sg/aMC5QrBOFHLXVvwyuUt7wOXHglWMdrRJR42BwiwaYEgM2YJ
# DATA 0H4jGg6jPjbkY9uy7LgJtQa4vnUaUhr0cyLh/hVFy51scDMsyfeuZ6VruVMhnMCl8/VP4eu1vOXFXfxLEqG5Ifd+1d59J+d+Yd9+
# DATA Y65dzDJXDZnM5TPrN9chcpkrI6bkQb5g2FYqBUCyk9lcXOEswdADnbpR0It44W+e6lajJ46OsMDykMwglXk82bFa5sZ0Wzyz8cDj
# DATA iAwSy1+i8JeC8S/ZVeIS1Wg0ATFtoPyPaajHGTasgShpR5173va6IiupLKmcAwuyIMS5ZIoUpII6RAVg5TMtz8KkzKiOWmAx4VH2
# DATA 0IIJuBFZLhNg2wgbnAam08B0GpjXooG5s4PZaSZzATx8c9D+Msj+ioC9E8d04phOHNOJYzpxTCeO6cQxnTimE8d04phOHNOJYzpx
# DATA TCeO6cQxnTimE8d04phOHNOJYzpxTCeO6cQxnTimE8d04phOHNOJYz434ph+qx6y5tYlxTG7YfcFEsfMrTzvpIxpSb3VmpnKYj2v
# DATA KtYuVHhdfpcaz0uWNTqtantNhUN2s+WPGo1JudHwap2RSJ1ZwmNFNbJMeKy+IvpWtfJakFRbyWu1tSmvvV6r0wxW8ur7lNdO66ry
# DATA 2rXy2u5szasSs1ub10avw7/m81qvVT2f7Pdq8lrvXIkNtPudVlBbyWujepU20GhfiQ0M2sGgtWqvje5V2kCzdSU20G51eu3eSl6b
# DATA nae3ASs5Sq3Rao9a9epxrfX9TkEelwbUfvNyInY0lmoROxmWLRG7RouGjc4OInaDYTMvYtcIG4NqJmLXbLea7aYRset3+mGvn4nY
# DATA 1bvNTtu/dhE77KEqy+qG9q4NS7/OUqvrMObM7r+YLl0x6FrPllpbEnTllPmcym6x1Na2WKqeE2aJrq7KqFiznmZgoqCmXN3mijoc
# DATA YmpYcJL/1Pl3owsXTcmmvI4ow4kxNPLqdMpq1qnsXU4xTlYM1CLu2iYwob1ivGCj2JzVAluw6arFOH05py/n9OWcvpzTl3P6ck5f
# DATA zunLOX05py/n9OWcvpzTlzP6cszeqKTkOOZJhf6ufOXDe/T1tv5VhOYYbH78ypvq+N/AnITEYT1WMmNNtn4Yjfc4dVZWE/7MtPIx
# DATA /W96f47bJFn1gxJgU99YHEanO6AJt8cneNYkfruYCidjPZqyRzByZ44H0R2033zQ3h2w/wYfsL8o++Fzc/A+C2xtZ0Nkkjc+zTol
# DATA D0XIAgTLI/q+jQvx2Z7Tf8FOrJ7HvpMFKq+DG7HAQnDFxIhFHodzWBHvK4EeJkOgWqU+lHJihlro/QWiMbyDwTtaQBSsF7I2WGCx
# DATA foP3gCbr8NPeW3Q1Bsm9Zj8UmiiWaFDsCmS3sSZwlhPlbOqKvAHVz2fKcQ69JwaBp2Fz4aOZTCsUy3SR9XArk1KhyyF6bYtfMOv2
# DATA g5g83UidVpfNr5p8+70AdIuGpj8JT4IEB+oVoehJMJaj+YEyUG+MgrBOAgfQoyARYgrJfP489DxgktQfLOYokjkEXeQoX82jrmWj
# DATA 2jCVlmAVGx4gsAnDw5dBGBgq9SBllgZFrBWwPA2fVo/mW7L3NlRvLpA5jCImYxaRhjYkEGCm1PhBogQM4nGq9BiNmg4nkzz0TjAK
# DATA cX5x2n5LJt+X16ypxJfoxLqdisPIDiMXMXLBqhwtlaOlugw63ojGr42u6nsR9wEGCYEietIMNlRjDy3uqhvmRLwJcWAJ7rAIDtBj
# DATA EqLmwFK5XR5YP2ZGJ3MhU7htVM+TCK5XBcjuoBIsUSdI9poAE1/ikBBefk6G9fMmw+ZCluHm+gxLHlWWa8UsVzfnmUNjtunCtPb4
# DATA xbclMrV/bjXnVZj19yzP/to8Ny+bZR0woxveXR9zOyfHWQIm09Ylq67XZtvKtTIfnelmLs8bBZFfW0TjgeXRMFq8uLrI74obFu8e
# DATA zPjoDS9g67mUEU7m0YtPiSh2KCn+iB4Kocd13xuGJxzS5sDx3ERUwYO1hkj+KGGiOuP/p+Gx1rwyFGA/VOO6HgohuBZAFh37ZxmQ
# DATA V7y/IaQw4HkPjYzWMEuwf4CdQcK6pjUyJZQtAyl3FiqRvJmhB6Z0NM0QHbhovmnK9g0G4bZ3dSDcgfCVQPUK2nI43OHwbbD6+aGN
# DATA Vc5OdwOOgaEv2CzwkNshX2V64XHm6hRFaSljMWVXYwhOwdeJvVXwOkh8JpSdcK8qiIg+NxRBlHQRicyMHAbZxLl6afXk7KXcsUGB
# DATA 34NR6FkEeeeB00/eRT95yjFUPCHR1M13SjhZphD4tEU5WYcVreAfVGyffwXlrDYuKCP54WYJSV2vIiJ5Pxe5R0ibTAaitEmIZioI
# DATA pibhEdWYic9yHFYkseg/Q8ydFfssWWTKN9Jt03lEE2ZZgeC5csV7PUiSJUhZ42k+PJ4ErNnIqHWeLFWUmElZsQcykYwhZh5PdZxc
# DATA TR7sTpqt/ugukq0umT2Q4uW3FN/Ur2ZRpAu82Zc7ZgCNUzMTeSqt0MyUL9jMb25uZt0pVDOboH+2JCN7LXjE0A39DoZYgJxANFkT
# DATA Qux6lSO1JOuFC0CYonnpRRJPx/HJeCmU0AkzG2NwhS8ySz3U5ryBDwPkyIyKT9WE24t2Y42YG2Uu2I4fbBEzzsYr3WNFekRRJCch
# DATA tFjJ5UwHigycW1IrgWX9dBAFNAucMEAdhvMl+dMF6jhSwatA92QlN2Ym87zoQt4100dLzRIOOd9HmJFyzI0jYFggjERw7an75raC
# DATA 3li7XnoMfrDzGEwGO6dbRF039KasvZ0+XK6Mv1rbRpoVqEaIphlkjMJJlM6Y+9p7h0fMgKME4yA5Aq00mBmnqdapP4kTGV+lr8jg
# DATA OgwgkYywwJX0y/Wlev6H1e/vPKwq30X4CvT6KGqgHNUg0ArWpkvKujeGy1iDRcGhiLbw6TiQ46Aplb51dDRFqEcmohphIrDC1OAA
# DATA ncksYb56GnWlmTkfV9H3dijYCzG0vnGhoVXTugOYDJLgBB2EdyeMo6G1UK2Ca/oOhR7CANtCqXJAey94x8YzmNFwY2nI01/MKx6H
# DATA /Mxattoe0E+CGeqcj4Tq/RQ6QvZ07bq1hJdq0ZsV8H6qCO03P6aYSWD2Q/L2UT/NS2B+cfbZ6eenfzz98uyX9Pln0LOEbOUf6c/P
# DATA oGN59pm+uE4W8+vTP9D/vzj96uwfWO7y7O9YFPOPIonJSf+OrvyS9TO/YuVM7+wXZ38PAc2zX7A6JqV9+oezf6QkfkF/f03vpBRw
# DATA 08/oh9/Tz3TPv9JLvjz909mvnEzmCxEoxbY0DFdqWFSWx0mnBxKLYhfWo+lBib8fYbM7oqh9SNYpoZbjgCNXgZkimJhr4CEK1x9V
# DATA vDcfzcaALzSYorGQawVoMnbgrfqZr4/Jf0lPRP6cgqYdQ9Vjxk0raK40yvVpaLJRmruwtZDX1FUEcEVxk0w7is3tD/irB9KuxRgk
# DATA YVcpoBmlkhVED2VnY4gzvwH0g5bh3Kln7tJ216CcyaukvFoeTTDVRWrGANTwNA/5iFofdszH+r13wyBdqOVbqrEFRKFYXQEtR2Ol
# DATA iT2nrDPkzaNxqELWCcfLCSANFuNVOc3dTHIz0in2tWelqLlbOZykpsMF14ELtNbmZeDAS7GcemNQ4OqRwE5A4EI44OZggNhloRZs
# DATA uc3nrU9dhw5nofhcaISpWbvQZKYovqkZirPKOUYQY6z0OO2DNFxbvPRsmP8yAT79NlSGxHK0fGX6MJz3EffeVY4z8/gWYqDMpZn7
# DATA nwhOGGBfHlijwFBD+fUkRT5Zk8MDvPBNeYsHZRXHRz9PU95H5vEeLsEiOqhIXgnFlXiUUuvkjRIctgrMMpqT3nTSm05681qkN3fy
# DATA NTtNgS4Cmm9yCnCZGcBVTQCc9KaT3nTSm05600lvOulNJ73ppDed9KaT3nTSm05600lvOulNJ73ppDed9KaT3nTSm05600lvOulN
# DATA J73ppDed9KaT3nTSm05687mR3qw3G4OWf1npzdawPey8QNKbhcXnncQ3KfWI3KLXF5qxLtdlfynqht2sYv2G8FDxL34rr1/YHQzD
# DATA zmotQxPQr49qfvPTcsdr1jy/5tWqXf5Tb5Y7DY/wcblbLzfL7W655rc8v1tu+16tTV/q+cZodTrNbijvyOfZb/hZnul9WZ5bfpZl
# DATA URa1DKNZb4WrUpbtrldrtkedzrhcq1L22p92KbOtetmnH1qdcq3WKbfLzWa51ugWrKUW9sNaQfOw1wqGgb9O87CxrigNyX1f5bht
# DATA iTA2rKLkbXzQ6fd7axQZax2v7nc+7bTKDSpJvetVqUwdr+ZXPy1TW9QbVMKaV5BWDMJ2o7U2b81OO8sbJWxVc9eyjGpeLbLW6Dda
# DATA l1Bq5K6nlRqlF1tKjZSXfncXpcbcFSg1+mEnHFhKjUFr0B5kSo3tgT8ILKXGWrPfqV+7UiP2tpe3QRpyuFaMS7CxeUgjGVuUEKUc
# DATA 1goz4kbn2x7+JajhMdzIktD+1lpilF8ZTu4Y9fet/K2dS3CKIBS2Y/5V3M1zEA1NDy0AnguFqna/mLCihL8yUchCnTSpTujfuvyb
# DATA W61qNI1sZLv57bUKjwIWqcwy58uWS60FrPUSjhulGs81Bo0n11uBVIpvN9/O6RSahmexhcmQ04F0OpBOB9LpQDodSKcD6XQgnQ6k
# DATA 04F0OpBOB9LpQDodyGGAzn23VhY9Rdl0DPFHQjNa8vGBPu9+Eqp4Jss97im5SFzAE5IUTPUtbPTbq7EkY38i2o+5RNRc1UpFrpyf
# DATA jJDIgjxZHaeXo/beLAr7oT6NiDNyiB/20B55Hcjs5I07He5Oh+98Orx4RMsdFHcHxbfzbj83B8gfRI+kC5XIP02XWPKP5JClLXxj
# DATA jjxapKnoMmM51IlnH66eesZRUB551dnpIVKRk5lpMA4vSJ9tWC0l9MhdnG6OJwiN2ue8HXP2LszZvKOETREfNt+H8RK3/Yj+buHM
# DATA Jqc4F/nD9+Xji8CXberggiSRr20miVS1KQSRr+EU5xDHuuGUMj5IbJbxCLmTqeA8OE7nQ5eVpjxLEHiOo6GcYI7nrAKRsmtCCArJ
# DATA eMOQ7GgMQEQTllgOHnNJtCLK03BnXrZKXt+xSt7UnKDkk3WFvBaMwSvAXL2cXepMfMGcuZYlHKYV9YaILtPTqCleIOF5HTTnyDXj
# DATA D3VBQn+RnMxHYtOrqBjdDy5YLz/aXC/So5SlLAaMTDIbmQYJzUm9Kc1pPYwzLAwK6lYsSIBmIBP/AaJhkwqnolAGQoKUdUTo8wzj
# DATA /fFSg5tnaCP/dUcbeT9eMIfFTxZHWX1otumZZp+OJ0NsGoFMAw0CM0yv0CFYzUjJGA0IapAz61PFjUfxAifeKt6HmBAwtwIzJQiu
# DATA OxoHPzVEHU/JPpsNhResn/e3cM/qQVVqiObX3kxfkhp6P4mPYQNUZprdHIVGOpY3yZHRBIs+WDjuT73FFMXVIwwIglkQFbJMYzDv
# DATA gyqaF5efYb/5YMd+w0atmFssyVpmZJjEC7CPL8BUMRbwkPAZWcT7oYo1GOiRBUzLkQylDMtsIt5AzIXG62J93CyV7cvC0JDBbDcJ
# DATA d5PwnSfhbsb9DZ9xb5xMP9eUbbyPxexoEVVW3tVy7w516GIL6/2XKK7ZVteRrZTW5lC5EIz5W5H+bGVfpBhMP8bOIXnZctrXOVEn
# DATA je/9YGVbpZ7kr7LLWY/xFy5Nzr+Pc8peEJ9grRdmHBuQedIEXscXsof46DS7m+eUt+5FonPakdjWM1uqxHxzwMFsoNoC1P7zN/+k
# DATA YQS/cuQLlZ0gSG8ejsc8dVFCE8Lo9T3gz9Q7EpQVzFktYgAWNpqxjBaTnm6uwEtGy/lootAsA1aeGxxF8rMgPyYjw7QZpGYW55fH
# DATA ex5B0qWokUtUW0mYEc4ZNkC9Ai0yQ5l0xUmQrHDq5huURY0McGTFqpeQVstKxqE2h9p2Rm0r9ubWTtzaySUQ20ZweJ3kuyzQNFQ8
# DATA +kzmjrrmhfgcB++zJ4TfBgRwzs+z11pWlk4EKzK2HOSu5dY0ZKmfLr9F4y+f/eYr3l5/cp7QvX7UDGfmgllhkAMiRcn4Wl7o3paM
# DATA r1Zqm9df1IYCO7NyaZfcmodNdrMrJr/dq8yu2nhBv7+r+X/n8TxnEnvfPi/bJhGT7ezKOdVctfJd35ptBV/NgpnsSuVVLjH5kLd4
# DATA mK6QWhJRsLB7d+RMsMqz2p5sB9WySzL+RCJVNSPfrUDsbUniKcWfBFuxlFY2BNis1D9Mzf4SdD4Dbt+VYKphambJ4ZNRNA6zcSIC
# DATA W+0ce3USprw1Kx3Um8OMvJnpgdUKJyCubFyRrW8EdQsmoHdaeQMl1WdGA80djCHVGnuoVIsJ3Y/twVk6zCfdD6bgDp5RASKcUwyS
# DATA GS/0cuQYUuQIV56MQgHw2cCFkoFomsc1Xtgi0FHxlJgdSmiIptPFjIYexR+cJ5e+zfX+sqBnS4SL5+g8h7B1uH7DGlxfnP1c9K6g
# DATA nPX16b8qaS6Ic0GL6/NVBa5/odu+hECXSGud/puVDn1iga0/0D1aZOtPZ786/d9Gpev0c7rxS37X787+Gyt04aSDd/rb0y9O/42M
# DATA Jhg7wa0XAv8zuLe2bkAqMIkh7zrBOMH2ZnAMK7WmoCenIYnZ+2hknArr9wnzhsvShabdLind0CN09lHQwzgls3Vhw2abAdl5L8QM
# DATA YZvY1kd0l8mQk9rKQf9sZLhpta1Cq1yf1paofRv9J96Sbb3VuvMnKTW3vjFvYFcpsRWIsJUWV1ALhFIYJ691TnNdubTW+wGBTvxM
# DATA uW5WS9Vqlb0GVQANURXvfXIgBvWwggVPukbBDGvBeuf/POgdIpMiR50aEQo0V/iIHAHOFhQ1tM41t80wJd95npV41rkFcLpZzr1f
# DATA tXvXmlkX9+ovRzDvBj36VTv0nfz5zu78Rry5WGOu6HaM7nnqQ9ehkZUrOEv8pEqz3S4mTbqDVC2aDbBo1gMyD7CTuEQFjSDpQ50m
# DATA oiKMI2hJTQf6tcMgGiNe2Q+gVcTaQvliwdsGpqIn5OD0AnM0TWcoEkKk1EN2VcvKUmbOgFTeR/lnlSbeij4im0N4hS7ymXI+bc7x
# DATA jSlW+HgOu2CFqFkgAdh4wJJZAgtSc1acSvRgSeDtESJl0SBQJ9lDAYZhin2IUTrCOmaAqEZfdFdQrmiIDYj9UTgJPN75zipcM/ZF
# DATA TkrLSWk5Ka1rlNI61wftNNXZET7f3CzgMpOAK5gDOOksJ53lpLOcdJaTznLSWU46y0lnOeksJ53lpLOcdJaTznLSWU46y0lnOeks
# DATA J53lpLOcdJaTznLSWU46y0lnOeksJ53lpLOcdNZzI53lNxrV5qWlsxrD9rD9Akln5VaddxLO4orlvHS54kSaqVrL0VG0ap18hde7
# DATA 3c01Xq13G6tCTl2fJalUUpa4VLva6XZ768Sl6pJIP0qYgkq9rGVpS9U5n3xgrpNXkxp06+3WuuebzZ2e7/a6rd665zuNXZ7vhL12
# DATA UCtWwsRv1D3fb5XJsJtdNm9/Uq81yzW/5vG1slwr12r1cq3RLrfbXq1Ts5PmDaMFea7OoDPorqtBlgsrWH676zXqNTJ4vNqrjrrV
# DATA QnKm7laS615CAou7kJbAkt5oSWDVW61e27+MBFY17IaBJYHlU0LtTALLH1QHjUwCy++0aq3u9Utg0UyoTL/vNGn3ffKV+bhVztOI
# DATA x9MpenxAzug+aQynwKcusE4g0aGVdYl4i/HjQsjE8gErdwcF2G+geEdB8ewB7bWL88B1cz4dJexwlFBWBxEnXLPY1soXIr8QIHNE
# DATA z574KCCXPWHc4JoVu6IM19qIjzbUfIRhk2iXCR6r7CBubE2/+Ps59ZR/UQvF4bhibuvJ5ueNnz7nNRumcJtlvYyB7yTHtc14N0/r
# DATA C8a8ziYX43Mnl5wFp/PldL6czpfT+XI6X07ny+l8OZ0vp/PldL6czpfT+XrJdL5gC+qEfDg4tFW/5lgy5YpA6e6KrceLpB/CQNiq
# DATA DqMhg0zVMe81qwA88xHECt5Mkhh5fEMhL3Qvgjw0RidHMiab194tgGlrTsAQtoTJRUnUv7CtkdthXzTHTCL0nYaKj19hXCPw3Hsr
# DATA O/pPOHqZrhkL9g+fMEZ/nOUGWy2H0ZSqQ6maMY2o4n04tpJ/HYMPdVeEVEs4xzgJ5AwVtzre2sMeZZpf8ous/ClCXRpqcBLqvdjg
# DATA U+8EZxYV+qTfOINk1lz7OLVT1j/SL69uwx3chtQ+WbnuZiXbf5zLjJBRmTxokkb1JpwGRD4E9R8+MWD+41dM4hXkjd5qLtyisQoq
# DATA bHSNent2DPK23Khrg88eFcurimuMbWt/4XKua7zdkqHJHF5PCTFeljrbEwzdnydjmvL97d/KV2wGpK/73/mOfKdHqU4/fuVNlnh4
# DATA Zf/xBuStQDcNhen8ASP2PWlUR3Hv2BQuxabgWBS+2SwKF2W3f6bsCiYAKyUSsj6LyX0ewNzuvadpuLmkfJB1AWrLaHNB3tBn9zPm
# DATA AcklHtr24APut7zNC4tCG5/KVYeABavvZU/dRk41DyEfjd1IcG+UmBQVAvXq7eT2zx3ZxAtwuJr/e8XKCXlSjKvWTShyjaxVTbgo
# DATA S9ZHSaSgWzRlrUbCbgAzhiXL8IAwc1kKBHwCIrPJQjgclhynLhkCfTFGZTxsKPCSqTDaW5we4DgIGNHHwzmLKyUhh9FZgUsJbjHQ
# DATA 93hhkPnGp+EjjvEqZo1zdYy+GefkTQoO3DlwtxO4KzDlOM4sx5l1AVS3ETpeF5fW20LYRIat5vIqiMBmnin73DRj402Q3KvIgq5c
# DATA XfQ7eieGZhzXt4E1XSJluMzBshzBOlXkeMwRbRZAwFoxe7fvIMR0iDFNPh2oCwpRy7eS/OGwuLrtx7WSX6p/Qk5R52gDpbwKqtG7
# DATA 3uZPbLJ5CWJzixlbs4dWFIB9lmw4iT3eSrJFeLghwBu6h4U7V4SCN5LJmxhWZjovLo88pjxCL6Uw0jqKs4UhOJtJrykpCrP/GhwH
# DATA D2SIVWxmUFjRYVB0E1UPzPd2Ms1zoQlrVgCRFjskp/ixyGGC9EwkksZLFQg13R0MV0LARU+f4HQXu07mnLLCfxXPNBc8ImHkRX++
# DATA UCpM42iCi7zRCIRVIIljtQtwd6U6KwVDyKYiNkzOphbSWvnQKeaWeoXfhA7VnM9Yzvm0898MhJq5GQdRHUTdCaLaWMQBVAdQtwLP
# DATA Z032+l6uk0zh6ObRJBNleiDLpEyAWrJUAKV03puaBhEEizi+w9VFv6OrDGL21eDlZLbQ4IjyhS1n06Xhg9yRwZWza3IjSlBkBSB0
# DATA FEBAnZX6fcj8lhg81kTr1InjNUhV9ijAwPiTUgdSSEb/mIErc4WpJyA5H3I6Kney58YMS5u1iszGBxb9kc95XGndYYZE+6kVyIid
# DATA A/COGBjlvmgbwkSP1LHkzXdZPLYi42i+bkk5TKMjLvsb/GkLds1rg8tOAhuwKDXzTbAx18bYXS2d9RIC7Lo2LijA/vjJZgV2qVhR
# DATA YMckLtQa6Spov9RK7B9iyyiVPFmkst2LLXDK3KmKSBdzIChz6hXoCJswAmyg8HoLArqKMTXqV7w3IiZYXTDRrjeJUp49yl4XbFdi
# DATA FVHeBCLXuLfyyrAoMUCCiF6XKH22p5a2L1jQBSv4P//hD5trOGeNUtFM6ZqEQvyLuGrUj+ZG8p5/ydSXmPuWQLVwqcYzfep+TtaW
# DATA MI8vDq/OI8Hn94d8KJzmBpNedLSA7qMK/Zb0cCdSUaL+GBDYZwrfaMC/yYT9Kmr0krY6SXez1feCiZgCqKyzqhNrwRQHDLayz1dY
# DATA bcFTPQ7nkMSS3U3maY9lPDB6sdDHEtKyotY1BTMgOgShP8oOjZ7UFGqDgukgz978/vpCxidaZ5x7KsWni3AR6vp7BzM4TNpoAp0x
# DATA MZ8EEQdz+II6bh5CAPoN6ZC8JiGGk2aGygmj6oc4WsD1SRU4RQiJE5rLU5DpDaGiSK4SjXYlpmeG9gtW5NtbbE85CanD4gqlN0+C
# DATA Y/KbJ1QGXZkfqKMEI0WQHYhZJoRhwkGqQAGNctM5C8chLeASmZ9QR56akUGNqhMaNVKeS0ageLSWVTNxuXmk6NxDmv9qFm5gv2da
# DATA rx/uWq8fsgKftVyF841Z71bLYUl4hP3gckCECpIqlwFvk7HXG8rzlGMVGTIMh0OuYXscCHopk1fTDI3DO3KPMmeMpoL6Igy2P5Hd
# DATA rIUKzYME2bNogwRzRaqHcK3eXagndhxsUbv+aCDqj2LwZwWIl1JL6oZ4KRbebBk9aonQVtD759Ovz/7u9IvT/336p7NfQ/fu7GeQ
# DATA xKP/fn3627NfiTTe704/P/vs9Ev8Pf3T6Zdnv15V1LPTYa28n7EaH579+uyXeOr0K7rIensivUd//+jRLV+c/QM99+ezn0NODzno
# DATA JeFJ2UjvfXX2C/r7a/zMint/dNJ6L0K0RizN1puXKefDCL10KtuCodjwQxObEeZ7wDFCDAMw/TBSkPUN/P5QbydJwn40U5grXWA8
# DATA 4t4+iZmsf6uS3uuSL6sDOTE9O0qD2rlpHb3VNrk+KT0xnWwl8QMxJaE8Kd6MkchacwxPrkUtm3dUz9ShC6oKmTDibZNwunB6eju0
# DATA 2ZVL6gms57Gchx5EmSVu1iMAoUc3wfM8jH2YDUtkrvGJEvXRCufMsybSv3zoAI0WTSY4owMxIWpsI0Z8IfvbIgNc7FTPSmLv/EI4
# DATA jT3n55/Sz2tJvUu595dkAeZGXPs1ePadHPtF/PrNuHUxyWINWNJ6z7LrXIeSXrGoelFEQqoB000WPGJqu0Tkf8UnlkQUSxZnZY1V
# DATA mCyOw3k842fClA+0xwSX5qN4kO4ik/cB6lCWsYo5oupFhIA37lLxJxE2mMSEyrBnSxx9Zi70ziBdJBAGC5hglCqZ4/klHbZPQvQf
# DATA LtGSW0Z4cEQJEIEVVqrTxpAGY5H76iNYrfXMnBqeU8NzanjXqIa3i/fYaa6yK9i9Udx+Gdh+FajdqeI5VTyniudU8ZwqnlPFc6p4
# DATA ThXPqeI5VTyniudU8ZwqnlPFc6p4ThXPqeI5VTyniudU8ZwqnlPFc6p4ThXPqeI5VTyniudU8Z4bVbxmy+/V25dVxRsOu+HgBVLF
# DATA K6487ySMl1N9q3ct1bh6tW5U32rtdl43btjvdFXdUAYj8qwmiXqWRKNRzdrGF7U9OTzld3PptRt+v95faSi/WfN83x/57epxrdH4
# DATA tNzyurVyrd70uj79qZY7+FLu+mtablWar+lTas3qqNH6tN322rVyg+yg1jhHdc4ktiIT57fXVkDHUu6jzFvGWW9mFVDPvfdbjb7f
# DATA qldXslxvVb1as/ZpmcraIGspt2uTZoPy/mnZ7+orly5Azb+E0B33Ci10Jx3MErprN+r1RmMHobvBsJUXugsG3X4jE7prt5rdVtMI
# DATA 3Q3a/WrPErpr1+q1RvsGhO7Qpcrb8YbH7sW6tagP972QRoEoKEnChcW8Fam4Oi+YZctl+aQVblkJUukaWglEFuL9dlrrIvAXcqoe
# DATA x96qDJzUM2oJbG3RTVh1NZMGlucl5FTaIl23fqtAUdFuVWZtbc0Yx6dXv6rb1OB2sILrgiJO2s1JuzlpNyft5qTdnLSbk3Zz0m5O
# DATA 2s1JuzlpNyft9pJJu9liblJsPrB1V4TUBjjl9sr+d+UbLzmyLJeSPIvnwVjuR4+69W4wH1V4JrnHF/dvUQ3gOCq9RwXRZuCYWcz4
# DATA 9r3cO27LN/ox5VFkHr+F7Xh7NTuVj+QwmZVI8Z2FZPjZlSNnWkFMpoDmSIc7RO0OUa87RF045uOOU7vj1Bc9Tr2F+Pa6jllLL2Ac
# DATA DL52WWU1x6yfIZHHTaguDNTxbGUZ+OrtHe0rSlvd7aYcwMgI4NVT2dikvmeaBXkthknEBHRNJdvAsX9ZdMIWC16LqtQ2E9+KPwUV
# DATA s3FraIb/n7237XHkuPI9/VqfImcGRldZJJtJMvmgVrVuq62nGUnu29229q6lFZJksphqkkkxyaouywJk686dGYyxBnYHWODi7g4W
# DATA u8C+2Rcae3Qty5bmxX6Bqq8wn2TP/5yIyEg+FVnP3R2yu5tMZkbGc5w4EfH/4VC15P8p0dXPm/iaCybCfn1ZhJtWhCubx5cHVVDa
# DATA OB4cTbpySiTVQ5lur/qe40AsxNC3Yti0I5iP3krew33VoiIjGvTs4h7us5XHwxgDvDA50QeS3+lBZRN9CB/DT3mgQ9tLySwZF9in
# DATA Sa10AK//4MiDkiYqWQxenhhF4q0XOpfUOj43Ts1QhdilIChAmDl9HWAngdGjQtLHwZk/wTU5SqdYd+cpFUswDdkitkQAcBqcFRh5
# DATA GbWLk2SerN3cscUAYLKh90uTYaQ7ondp9nKAGVKfARjcvjvYHawShGhnfc3pgIbn52Cxg8Q6S3a9Jevs1ufcbt0WCnvt8kC8YG4t
# DATA BC8afYOcJCBTf1IW3Vb8gzYfI4Upspaheu2qQs+IAsdlYFMXFJAumpy6RE1qOTx1MyXEufqHrLZpCiwi/foEaVXDOqu2ZwrSvKdH
# DATA T4RmqcCpND+VbbEI86zuUU7SJfSwUWI2VPYZKhh9SCNlKCEwqUl5A0Whk9/kG4xRMi/BzXF+yGKvEuWIsljH+B0zUYt5DkhRFT2j
# DATA aTwpsDI7x0arsucsNK14b+MD2CBFUGQF4AjGmmg/wMLc+lg/AnRFxZq3KUVdHfE3tMRVl2a3iA0lgXOvwFO+gneEzbKi6oQeY5rs
# DATA R1CxKnmWUZ2wsujQY1CBor6siq5+4WKMXyABG7tPcpamszSXWZq5ccp5TJ3H9DQD9fqFKSUGqVJWnCTJkFXquEFk8pSDgTSVpSKJ
# DATA JVXPC+KsKMhgBN05NCOsTzMVjD0rnqzeqXbFy4jbUcDeZCtBqTtKm1TLjRwmer4xYzfhAg4H2MAgAtkOCrYJFEwsLtu0WnWn8XMz
# DATA 3UV/WX2/VunkXFWfV9+tZTzz5sfNx4hl+bclx8V/xa+vRrnowhCUy09GEXUmY3YtFnFkUVuGWN/wA2/fXsmo1Mp0QbkRP4gUgYym
# DATA INgqNzgqkN2Ovb9tqhc9fJ1ivETI2EOSYs1DTnWk3EPA2DoM075oqWoLnS4NBulFcHCuJP8eHyacf10ap8b53KuW87lXa1q594gX
# DATA apBs7mtVJkGxFEDnKctRijSm3CV+4UEEfBE263rqEK4IlV5AbuXa4PYZFqzOMKtBS569RX0qxe7NCU9lxzKByfKtMlfrqo3Ayrcp
# DATA TCleJmPDKR7NphhyIFo6yE+seMRgWA/VPJpdKQqemYQdYEfj4AbkXX2LvLuPKjARWYlsfTCXfXPVrlopz2VfgafSbKLuS1GkNE8V
# DATA pVQQ+6Q1Yj96dxIeYiuvXhpgvdlsaeA8eWb34Vtm2Xur8ysbDRTCL3kSautaZ9KbzKkQbgTQfUIvPCCbw5jpZOE+oYY3UGinLqsO
# DATA D5Muk/y8PtaBvYciFMxMK1wxyydmVSalgZ5ynTV50aIvItvswWzrmlZZnXHZwCgZZxwDeQNN5+EjXFVel5HnN6mGdXVehV61znuG
# DATA qKJiWyC7EGi6pBwxYrsxRp7rWuLtz2LF92JurPLesNnIW85vKsLreXFIZBivXjyFxKzN8fq/j785+fXxd8dfg7H1jXf8r8e/O/7m
# DATA +L8ff83ora8XgV3/O/30L8ffg7F18ve4xRMk1/G/Hf+Jfvr25Fcn/1hAOBQmhfUd/fZH7+Tv8FOR7viGfv81v+mb4+/ozV+ffMF4
# DATA MCC7FAHs1/T1jxQg/eSYXc+CSyWD+qHLHNo8IOlD0hg+UGqSGhc4mXWmrH4vHQplWDQV+OIBpn/xUFyQ0m7hQu3h9Dk4AFAo4afA
# DATA YeSNqLzds6M08pNwsBbj9QZWxrvhkYmp43jZvhbVQVw1yGtJqVweyUvVwmzJ6JGqloOY4jk5mr9faqO++Z1cJb1ImBdchiomooUv
# DATA O/MjHS8H9Nqs6C6c6fUoykAHGQtiAkiq7rIMlYNLzkvR22AvkMgIM1TBnCKG5+cIX0ve23FXz46pd5PptTinVEoXyF6nV8bV9sxi
# DATA K7sutNfpqXBoL2cOXLw5oGlfZ7MCXojVlquyAC7DANho/N9y+L+a0V8q5kIuWNCvG9aoLoMDtpB8QE2xNpQy5319ygpcA6F6xUmY
# DATA T+c7U7U1grdAsEhIHE7Mm3RQnHJZcEJxKtfBRmSwx+zrhT8IG3BSuN6iSTgoKEuOBrS4O0PxRV0uRhhrE6ohvIbczTBPHGFtCpgd
# DATA IzAPKFBxecA5RW0crpl4VKQsZhC7R9bFNB5F2lHFy2cIHcvQMFsKYrPQi8UOMSAoRwlzlDBHCbs8StiGQ85Gc6BNTeernQacZRZw
# DATA EZMARwpzpDBHCnOkMEcKc6QwRwpzpDBHCnOkMEcKc6QwRwpzpDBHCnOkMEcKc6QwRwpzpDBHCnOkMEcKc6QwRwpzpDBHCnOksBtD
# DATA Cqu1q13++UyksEYv6LWfIVLYwtLzRqgwO1/8wKv6zX5Qb83RpurUOzajZbSpalNyiMtIyqDGipRCyvL9nFLPfNlVfLvw6rn8N+/M
# DATA hR60/EsMvVXPAq+1coFLqrLA/WrdhoDlAm/1mu12bz7wetC68NBzoLeasNgEUubXM9Bb0MwFEAVh2KwuNAt63PP95kEtGFSant84
# DATA hUC2uk40zgAg48amAWTSbnMAsiBs1TcAkOWuAEAWdDu9cgYgq3eCqFk2ALJOr1PpRhaALKh1Wq1LB5DpBroWPlXyA00hy91vRke9
# DATA QBBsQhvLB6F5Y1k/rnNqwZFpPdrGosySZzZdFijVlQVSsR0PldKSNWGfDaLcm3MeBbEM8BzPX4w3yQ/IToBJtcQjWTEeScmU+WWW
# DATA JQt9wcILKnf0XIt6bz+zS+ai32R7bhkXrdVq5WloWGVeTSnLlVthrizWWDv5G+d8D8Z96DBkDkPmMGQOQ+YwZA5D5jBkDkPmMGQO
# DATA Q+YwZA5D9oJhyFAXKJTuICpEvEzU3SsX2OnOn8Zkdkfp3s8/KsChehDtsQVbQEf7AD/toUreMRWaT5fBOprs7H4W93bkod3PdNDU
# DATA QmGChKNOVBqRhbpbVK+6Ywd/h1Wd9cGNHYne7h10BR/eepwdY+sKTuxza46DfYT6/VKKOPax5r1IPz1FSWUlD5oYT3ZUbwV9Ykk/
# DATA JWDUfXlvrHbvpz+CYXeH0ofAX6Xfdj/jp/fGd/hMBsWJfvwLvkbxWJqaXIJN1t8xGX5Hah0m9NzosxpGef6m0nemvFdIOH3yxyg/
# DATA e49xSCp//nJC0WeCB+VHnEj2iS1/5/PVr2PSWyeKBzs7lNQi0rx7m01bQN5UllBMKMmmXlBD4tSX2I27+1lWYazLEnf7Pso4m4uX
# DATA 1SAVS+Sq5JAaC3Y/yzIMRYfijCkb41cVOY8l3ZDO+OWX9c2l8YxMk89UzF+RO3HKju4rcERoYv0BTt39+xf/pM40ApsXv+zvUhdD
# DATA kVgIvujvrgkbxyPtsB/iuCQvfyyG/nlWFz5XdYQnk7pNLlZl9cCdXO2/I/VsDzNYXfWsGwqVoJxvUZPZSKSEhdDH1YFbGV14bZ2B
# DATA m7V59dQEZ0hPe4rL1+4urJqf5cBcP7OuSTyEymrWHlSiEBWdJDMHXBItPoMSD2g+ZPpUXQPNYzJW7OYiTcEexiOaLi4LFCtp9FA0
# DATA l0mOGeN0Js6oM+H0JZ5/fYltSTI3QXeCV1Zy/vr1OJn3cAgeRA6Ir+qD0+E+XjVNhsmEZmZrmTI3UbTi2TnCfRmkmUWNjYtGzSwT
# DATA MTkja8bLLRFJleYVtrt+WUsDC2bTyInRy9QtEPCUepKJfNhC70/IKiuI60m07BF5Y3nLal4yxiwScD1hPfRnkylLfcXqvWMa+Uei
# DATA n5AoqQ8jYr9G6OM05dHn6Ih+ruE4E8qZUBuaUHP9qxPtcqJd1vC70vi6CWJer89iMLXyslVGyust0YWymxJGnnGUoKEd9pPcCCUI
# DATA AT2Albx7ELFB0bGmTihzYQUfi55QcwwHcQ+KNxDdhvNBJKRGUdTVmLFt+Skmogr4oOS0Ia1eWKKk5eApm8BThokUHevdq8/rgCgT
# DATA dqOJBL58Xn03dvsIN/s+f1p9pzZ3FF+IPz8L6BQ797ZUyW/CcFytk5+VRY5lwV49LY7Ps6JsZMP4NUlm+/2sMXzCsHeW8NC4pNmI
# DATA jEfWoso2TKM9HyQxa1t12Dz09Al6WI0zFpsbs3wvjE2Kw340vQjKwDnyL9gu/34cpU88drZbaAFo4yq4k0kvS8aJKzxlnqFtOhyG
# DATA gyeUV1o+kMPDbbMBMN2MavSiEZcBi7fhFITXnU20uC4NUhfDtMia4bZwhsr6fMtateTb6zTGy74/ZurMYlP7lG1FdS6KVgoZYvVo
# DATA BJaF5CVL08liQqroXVE6LXl/w0CMqNMfxZ/OIqOgSJWUJnRgJUz7mHb0Q66JyNepqrgXkJtZN7VtXp5SB3WvJzn5AdUdVkHUUs0G
# DATA Q2oyidLIVYgtVIUaNUh4snA7TyAFOWfKqtwLWXZRIf8GkZpkcrYrDTkj6t3LD8PX1YLr27Xg18MB2xFqqhDZLBoYB5wh6WyMCRgl
# DATA MJy0j9TcoCM6i7LTueTxSg1yl+XIJ4rtRrnWiyKIKGKqRRZFlI6jTsxEWFG/nByxnqGZhI+iw4vIQXvs27YCltdnYTaUKtgKKtfE
# DATA XNQUXJp2DblrQ2evSD1mGtYJQeWhjDokAxumOnZQeH2yCFG/kGWsAsrCh1SpoQN5gK1iao/NjYWqPEeujSwI59dwfo0N/Rr5mubc
# DATA Gs6tccY1oZUukEvTKFdVNkd/hSlO1dx4N66dlbHOu8FMxpUce97ozcsc2P2tTi7qa2bSy7sa7JHTXNGzXs6l7HwkdobQt6TXE9Mg
# DATA 7IpdkHNI8K4W+pltJNPr7KjtKbvKL6Jb+Ig39OMVEin1tOkZ9Xczz6/K8U0MAxMy7sl44TN3uDgMn8odZTknF435aN5q3wlvkuGU
# DATA WGW6cVTV0yaq+ruJauXUqPrNjaMq234QWf50Wtz07VnszBUTv9qy6PlW9CprYqdWBY0/S84F8PQPvL3bvE9xSCa23Mjmx2R491WR
# DATA VsiyEMdC7DqYXcrVuTEN7lM5jntbgsgqsvHNWO3DXFrhwBGTiCaDXcvUzin8/yeyTTt6gkoT8x5GSQPSkSnDYUjDO2A7Y3qUDDTM
# DATA wBQVKJvFaiClohOqyZZQUs3eXwtpiSE5GRQZZsk7tugtXfAwE6GJwotS8LrxL34RY0hh98polkKQPz0i2zcZppkX1Y5ZPxqMT1k4
# DATA nivVbPHY9qtmy8CS/7Jnix5/gA9ZiZ8pMNnKJY0ymlrVR2xYLrEXwyq3WIezCdnEZNLZtMP/xvDCr0EbzDMIT36Dvxdph//1+Cvm
# DATA Ef7p+Pvj33sn//nky+Pvjr89+S/05Pf0SXELmXEIYqEEziF7DET8ChjFky/oht+d/AM99C1u+/74Xykc/eTvj78HLvEbxiBSkI55
# DATA +CzMMEz1yiYWXOFBPEGO0jMF5a/kDkcjMVg4ydCdJcJkET2gUhQaAQwrQ/CgnlQbPeM46tBsfB3c8KHexkADAKPVHNrQmkzoArtq
# DATA uOFCqVwe2lDVEX0bOBuauMO/LNyP7StWh/so6ak9LReONuQI5MCGccqV3WENNyu2C8cavvF0PEAvE2pnyDDpzgYhyOvJlDV7St4H
# DATA 6Pu578r2efHiFzbG07Nm/xPFYTbknjKVbVBwoSTTUK9lhSNBxywADU+vgqutlvmWdV04w9PT4HCGbqQ/x0ivuYVnGeBfDE/hlQ3u
# DATA Fz+2bzS0bzmyX83ALtVyLg8sZuF1tZzLgBPOpRIrACABKc5f3LESq885zicoFJemgsqBtqY3UacoHt58LduKtUQ3rKQRe0Xn821D
# DATA IqHxsmaxS6dJh1cceTzWqDjmx3Et6dJce5Sa6EezSeKFQ8a/8ZAfkdkQd2IsjedsgpwFED3FwWIE3o3gjVI7qtVaIVkPVJzvRWGK
# DATA CLFt15nCFSNGInt1hFIna+uqqNuzI6lfjlboaIWOVnhZtMINh5qNpjabWsZXaeOfxcS/CAvfsQodq9CxCh2r0LEKHavQsQodq9Cx
# DATA Ch2r0LEKHavQsQodq9CxCh2r0LEKHavQsQodq9CxCh2r0LEKHavQsQodq9CxCh2r8MawCgO/Vgs6Z2QVRt2eHzWeIVbh3MLz1qTC
# DATA wPeqfvmg2Gp96jeK1YbXCOjvfjWofFpreRWvXvGqjYNWK5dLHb9d7fTmMXYUVn0pxq62QDaUk34C8GvlAX5B1Z8j+NWaWVnLsbWM
# DATA 4Bc1o7CzCE60+IDNIBd8pdrKB9+qrgzdJDMXeq0crAk9OFPodok0fa9WaxzUWkPqWou11kGttXFO+4swwobvBX6jXw+CuVA6Qafd
# DATA 7ixFUW6PHZR2o7GD0gQt7GC9GzQb3VOxg2Gv3avnsINd+rtbsbCD3XrQCAx2sN3p1No1CztYCWrN6qVjB802NQj/7280X1/D7RP7
# DATA 1luwi7Q5Pvc2M1CqqddbEXU3cViQ+C0FGAZqJa6yQOvDwuLCC+bc7rbRqAskP+8mc8/zYQd4dfljh8nW6cY5FGjTCZkiRm4+qLvh
# DATA vKFiYQPzkbU3F+gRXS17lZd5e2UxJZ+0Cnyf/Jf6Y8+41xMH57K1MJ8na8yWtUlme8IBBx1w0AEHHXDQAQcdcNABBx1w0AEHHXDQ
# DATA AQcdcPAFAw7afDdJtngxhJTGR8UR/d0fNcsvV8oFmlmqnw65CHdlyqYxX2/IIRk+6IZG9jL/Ci5dZ4iAI+//+9+8VhnfulE0Ln1I
# DATA /41AW6Nw7+6VX/vw1gespc7n6HihBoHQjxJEiac8FGEJyxy+QVy89hHuZTpe2E4R4q55Cp/4Xe/YR9kkdV6UTuFHjl7x/v3X/y8i
# DATA s5D2nWql/LJcZXFPdA0IUqPMHELMne0+7Wy3O9P9vJ/p3pYUdhPOes+52NZjwt5F0zBPlLz3UO1tbZelcLBrPR3+7ByNvAwK2Pxh
# DATA 9otmgC1KApyVAJb31+qz+u8ytUsqgrymFxldmx/D9Rh63YR+SA/5jPYDOCFRtVgKqB/Gk5L3KJ6y+0kLvksFFOHy2ViOJ6vCzR3f
# DATA DzMpozFEG5Men0XORHPmFG4WyvlJBFM5NHI7sImuXunmmk7BWi3IGUPOGJo3hhZ6VCd640RvTjOjboYYzgOpr0y06CYGf/FJ0jaK
# DATA OA+NdgM1w3h/pMhfSkNN4SMnNCx0IG7Rw82iJJGGwK/CParxOLwhn+U7RIcGbsiBrd2yRDNlY/DXY6jOwD+WKdnYPBj2XYhqh8N9
# DATA bYb7oqRAn0QlfcqtZjXsi92OIgvNH1ffy9tzuWd5zJ+eBXiXlRdbclcereEn6VwV4sp9tAoqXbGtBLjy+DARsaZkBsGYEHIsAlkZ
# DATA oqVoiUTU8JC9UCLLJOYhjWsH8CL/AvIsk2FevUhUisj2S7LxLoQgDNWOUDTqe2wo6zOn0mjU7GC5sPOiALRZeBObJEugyTEt5YCx
# DATA AQvKnDH0gCUIfT7+1ZlL7uHGJfdQDpiLla6L7l3YIugIQ2YDUHHsK/XvlElf0ZjVcRRLKI8OQ/GxpI+ofVMRyCT1nuYzwmOo9kVx
# DATA bzqIpgosMFFxScfJ9PxFlkvZ1ZVZ1ptsWWY/WUcrU/2SlNlPIECEfGwnFCEbEMXSRHodRQua7Qsji3KXOnFcTHpkjRieVi86FM0p
# DATA PbhNRRIed8riDpf0IdPfmLliGh2XfnuWHp2/tPJpegaK6/2Ni+v9EOB2Xsygvj7jUaV90dI3jYF6vX34w59ER2Ltt0MoaHn9ZCgN
# DATA C5ODEYfGGnUjjwpqAloYUDngVbEDvhc/FXwcQxOywpwXfjt/oeVTdmWFlo3CW5bZ49Vlpsdz1SuKciCuZeUl/gjsw8cwQE0oFVbg
# DATA QBwxLI/cUeMEe+O8e1y+PcZ3UScEETKMe2J54tiUN57x4TkWTxgB7XIB/V4W95tfIpVNS+T9SCnXYfiYqp8U4VLOB0V6gJHmJNaG
# DATA CPUlHh/vQgs4EkFCAQOqVsP9G8+sEQDMbh7K4lQbKShd0b+7gDazmJAzFdPVEubOhTF5EfxsVhDO0eYcbfOONrtKOR+b87GdcbFx
# DATA pU/ukgSnZUouMz2MgKjcsDGNi+0aoQaXRJ7LebL03hPY+7zJGstPTd43wzNh9fspoLMsFNNdWZcyatxpqLP6hhy2Q+0tM+Aunheo
# DATA XXs7neGpgDsJIAPcqe8W4G4pNs6XyxocV94Ycie7eeAuxAdhjAkFGSrFnFdzDkT1QOY91CEs+OwaZcZ+YVu7d4iFTN5f1Civ9vL5
# DATA Pj/yOHqKnqhrPUW/rHmsxo+9TXcf2c/UymvchCsRddo0xW5astSmzy6kznbdHfYpFO8TsjxH0VHJlnxWus7SCcAhdJh4Pre0cKJg
# DATA cXrD2pimScp0x6ozdRYUJ0yveOCmoI07Xhwa3LeIx165+7W6Nr9YbTvzGHBJBVatlLneWS2c+qiZhl+qPbmdfE2F3rSSYadQtAp7
# DATA gSz8p9L1jSiOA5kqsmr2eDYB6F0WtpOU9VMtgewNIHLPifGcIeSoF4k6k7A3tRBy7+lrxZO/Pf7+5FcnvwZE7vj3i+i4f16Kf6Mv
# DATA X9NTX558cfIrXPbon6/p4u/4768AjqMr3x5/dfJ3Bgn3zfHXSiEdCl9jaKfSkO0wcTfe1GfLPPRMnfH+OjwIvTe6sZzFEtF7ta+E
# DATA Z7+9SRyNutSB8LfDZDLoGusfnu/ZWHyncCWI62xwxHTdBC5toYiy0yBboFA9D56KnlJD665FyL0OAQ3WmvD4b+FJOI5cNiMwncJV
# DATA c+SWF83lweT6FB0mF2Rwaq6v+vppMLn7oUiCXwZQjjdfke1I/9KYIK4rjOZoMA4ot1nRXThQTvIsZDNnhM5N5lVmOqUNGzWZGkoH
# DATA RZaLrii8wEfDG/pdtrb3ZyE1imlEfduP4/RJAdYPPX3/wU+9dBwpUgaOv1PalCrMjG0guBanG9DmltfR1SbO0jZ4U7BzyxPj0HPO
# DATA ergk60Fj6c5sNLwQLsSrMxguyV7YyFzY0lq4OmNBKumyzDCGws1saJdBsbOyAaA5LBJ3ozE4VGTKmIHa5BDP5ldkSycZDmforrGA
# DATA 9w5mEB12WLCkSEr50onsEX8SsYNCvH/IsFRttqeRnoqMr/fiCZ+iTdONCXcAaaXKN6thYpQhB2QRTsTPoX7t0Vw55gMOvCPoveQT
# DATA GtE8Tl6HMjDpTUveQx1vOaCgYGHzTuAFu0XOCmgEmdG0YJIZ8gO6OJAO7lMmxx3xHnPaR+Ku4b2c0Yg5Ojghj9YFEJmqEpSrjnnn
# DATA mHeOeXeJzLsNR68zHexaZ5Zf+UzjIjyqZ51nOACeA+A5AJ4D4DkAngPgOQCeA+A5AJ4D4DkAngPgOQCeA+A5AJ4D4DkAngPgOQCe
# DATA A+A5AJ4D4DkAngPgOQCeA+A5AJ4D4N0YAF7Fr3arlbMD8KrPFABv2Qr0RhQ8ixdXyXB0choty/fGnEJp0MxlVy1oNYJojqxWqVAB
# DATA 1NaQ1axXt8786malXalXz/7qSv3Mr642G+1a9+yvrlbP/Op6pVWtNc7+6lr52sq61ri2sg5q11bWdf/ayjrXrlvNq8zwXLve7tXn
# DATA zfBcu97u1efN8Fy73u7V525c5Wsr61y7vtqyzrXrqy3rXLu+2rK223UlqF9lhtvtestXnzfD7Xa95avPm+F2u97y1eduXOVrK2u7
# DATA XV9xWdvt+orL2m7XV1zWdruu+rUrNRVaZ371eTPcbtdbvvq8GW636y1ffe7GVb62srbb9RWXtd2ur7is7XZ9JWVtux4qZa/aqPSD
# DATA evmgEbxNX/NOh0a7HtQ6Sx+r1Rr8WLW++FgNjo7GNuaYmoBYcHm/ngvSb1arlcWYBOXAqwRBv1IeVgOv3K+U53KjHURBu7EUyd48
# DATA E029mtHUxZ9j0dSb5TAK6nmaut+q+pUgR1Of46uDpt6OWp1eRlMPKvV6rW1o6mGr3QvLGU295gedSvnSaersDC62eZO+8XTKYrvG
# DATA omfe1qY4rO1n5oHoZilu2bKb3qjR4A2a2J7JTPTF3Y51+FnlNXwQbLNtGXVrW8ZKoLsV6nrWuhSXcloGZtlF1wg+ltAPu8nhKy36
# DATA EX/KnirFz0v0qiFcYCuWYCsLwa3PwyxAT2011fvXZNnK/DpesvtArfXqGmaWAdRe0MzTXZg7UZBf3i6vhq3bJbXGHb6srrGTm/3q
# DATA DqruoOoOqu6g6g6q7qDqDqruoOoOqu6g6g6q7qDqLxhUPbMYlXbDzq6x7yjV3kPR/siEP+4IsYq7bLaVB0eMKxdRkeIw6UZ7gq6g
# DATA i7LNFo06uyYiE0XYIHuVIKgHfBWzPJFNS/c0G52nxgpxrn5Do9SAdEQMLogphNn2mhJ4PFSwkeyXurwgmXYRMhcmvqCac9sopTRU
# DATA RzvlQr22C+MIB1V2bv/8Q/XfK3t/9Rf4d8LBfHR7v0DlanHauWy9RTg9VAX2PjsIR/FgEL5SKYwHM5r2p69UC5CMeyX4/OccFZ7G
# DATA mrh8pPH0j2b7+1Eq4yILkHkP7733isHGd6J4sIM3vDyfPT8q+U2myb8Vvy7Q+tdZ/ifT4Z0LRQIQARya5CMIzY8fxwKV90sVHSQ6
# DATA Z8USwaggghfQ1BOhQ36hqjPQxJtCnm9K5rKuQaIkBMkWBaTnTMg0ZOnqa+vMKc7guLfCkv3MTDQgkTYnT0tPZ5V89w5GFjiu5jRy
# DATA IPahEgAlF1vyhmMsA8FfFvICHU6nzunUbaNTNyfm4hTrnGLdEs2f1SyLm6Jk540naKesoZWPk5Gyu5eXdNufQRoXwkyrtNsU2GIE
# DATA 3mzciVXQmN+xGqsWq2Ia7bwkXR6ttSBHZ+7rV+4+wNBEXYuOuHjDtdzUz2TcVoppGfkKNnDChHpgAIG6wTJOkVX0pyxQL8Gl0PL1
# DATA ZMzXU907EIuF1pRSmwNiy7OeZJwnlK0ozhG08SkpMYxrzSHkI39Jj6MTPQVETWS90FOZh2mkWqXUx+n+sbKLWG4vU7pVQ6NO/yNj
# DATA SHnakIJiHfA+olRM82GhnqgcilnHouT9DCPnwiOd/gy6xVp/TJkrJY8nDbmBVvDAAkAVT20hRxXOLAoyLqHQJz03+ljGrMSIMIOK
# DATA 6VXmLEG6LkfuqS5eckT16txYTG5Mk7FiG3BdSSasJgf1s3Q2xgiNLcfQc6a61om6Vv8/DZ8IXAFWIdszmHyNj1Sh6sElPAyPMotK
# DATA BiCJPXzV3uOIHZk6bgx2DS1TjEHE9pDDdSuerks2vx9v+yShTGtjMAy5ztG8QSf8XXhQPMu216qATIPK6wUKDZVFuyhKWNgac8mx
# DATA lFzYpS48NmQbJSinEyAydBr+pCcYmaCcZt0woDPMWpkx1Zhqp005lQ3U5wySI/b6zkPWRBns+Rc4y0YdZ6A6A3UbA9WZoy+OObrS
# DATA zLzhwsr2Av8iwmyQs1OlxdDf0z4PSLBVlIWaPcJ6PQqFdVPll58tNdHTgA7WVg7BzfEWmbuvUgc931L1cbTcJq9meW6TlzpqFg74
# DATA 27L2snhMTFp/J4FbSt54NOro6Cj1pbs/WThlxh58snlWCHlbz/IXTtccBExvpNFa2a8rm7Gvlac5f7QxxgbbcvFmZZVpeWDmdczG
# DATA li1pGJw02MMe1dMFg/nKG5h5c9Ry8M3hK+brwuuzGDV/UW9bKsUCsetUwsdIvbhAEZlEZLqEbbK6FeBjrr3j9Ks0BU0A7lfvPhoK
# DATA 8Jty09CQubmxlm+oiMgH+VkLy4CD+j6OkvGAWugHvO6BvMjmH6xmpoiLIpOc0wnPG47TEBVXg96MtTiPlOYoq9LT0VWTP2PsY/ag
# DATA y1Mx02SGgZ0QMuNkLAlmKaqrUqW9JmIPJmREdqbrI3af1xu8FBb/kY6euigzabbAvRBVifMIOXk4YdXs5HBEUzb6KR5CDl1X1qWx
# DATA uS+TvcXYvIAixY6b7Kz4s1rx81XO+Zmdn/ncBvzK6cLl+ZkNT3yex2GwajcS83UV/GW98ks/vPF0LPt2eBWcTJkomaXa13oKzzgL
# DATA xvR71iUD8G2eBmD2NwYaG6P/A+4GEbE8wFjfkDGWzTRhniusVtnxm3Lcr2YQq3V4mebxx9X3otTZbGO//RpG8WLKeC3dpA7fGDGh
# DATA DPOdt+LXT0VMW8Hk80BfNPGsnVYswRacaV71V9A/iqpcwJ4Qaq+UCesjbR63sNP6SsabPi261U1jyxs5sg5sSB0D9R1zccTuHBs1
# DATA Pu3mOePy3cTunpeSxaSXaeyobsCkfkOjkrmDmES8ZqE9088uoNqsFUgHPAhnI5oPYUEgneYZ1Sb9XcBp2OziNQKLMoSefQIyMxDS
# DATA 0suUvHu4fBCTvWMvkrElFD3tqNUMT9Yj1FGHnqJmYoNHKACboxQb1njWwTM2MaJ4rUIZSpMwVvQmsKTDsfTUc+WZOVBU75htIsll
# DATA rOUeMUieRS5yVuySR3M4piUcJl5hmwcxMdOqm0SCj1IzPw+cqENUMsoMRoZ2pgrvY0ah0znZz9usyQJmz9K4Ay9PnFjI7OP/dvLl
# DATA 8R9O/hFU6+M/nfzm+Lvjr05+64GdTT/86/E3J79dpGf/0/H3x3+m+/7++LuT39Ldx3+gh/+N7v3VyW8KHn36np78/fH3J78GRRtB
# DATA C0n7V/T3N8ffMEf7C3rkX+gWkLT/6NFd4HX/hoL9hoL9Ck8f/46i9Ud+koL4Hf39HbDcJ184uvbNnxBSJ5YMoyLIcoLI0twp7qs6
# DATA 1EwBwhvwMjCvlj9QI0SobdqCIMHYOUVm3HgQKV6Yol1R7zfRUHtmg2VG61qK9kM8RH1Q5NDZufle1j1cNTzbKpHLI2arWpVaMz2+
# DATA wBUznb+7HYVZd/06feHK2I5orL9IVDaFy+zqWI9kamvFwqTuBWVlb1BoF07Kvt9PoFMfAmJOY+pI26+Uwex2UkRJ7k2o3Bb2gIvP
# DATA lywW6qQOosEdxLXP26TIvkttL1WYSm+oN6dsU/9WWzBZa7ou9vWpkXfYazesn3NY13jr7UbzF8Nze4Uj+UUO5BuN41sN41cyiktN
# DATA NEnPdvtea1O5DEC1SaNsD12VPO68lceHy7kgOykpDfsslRFO+5KGHjZC9mXJVlafaXoeCpl20j+a9odZgVl7IUOdGwpZjKF4EyL1
# DATA +4lnoivgXc1c5tiMEk9azXI4b8m7xz+yQHcqZGJWdJYlLNWrIqB0mozJ2uorCu40bCPD5ICdWA9Zqgwgm/KrE6eiT6GztANnhONL
# DATA O76040tfIl96oyFlo/nKhobv1djuZzHdL8BydyBpB5J2IGkHknYgaQeSdiBpB5J2IGkHknYgaQeSdiBpB5J2IGkHknYgaQeSdiBp
# DATA B5J2IGkHknYgaQeSdiBpB5J2IGkHkr4xIOlapRoGwRlB0r1qr9wLniGQtFlx3ogebecHXKxB0K+XKwfVavlt+v6L+XyMgtYSvFXT
# DATA 85u1flCrHzSBt2rmH+v43UbXn39s6NcCr0KPVstFv+FVqvTBqzaLtZpXpf/Tb41i06tVPcCz/GK1ydcquD3wqi2v6uNuXC57La/W
# DATA LFZ8+628EzLPtqp2g7BeXsa2WlI3AsSnceBX5gFt7Xrbb3eWhVJbgPHZlLRqHhks4VoAr3pWfat5knkUBo32Qgwrlfr5Y1jxq1kM
# DATA g+oFx7DVuoAYNutZDBv1i41htVE5fwyr3CQuqZRr1EjOHcNatXJ5pRz4zfPHMCgHl1fKQcu/gBg2mhdcytuA9GQQ0iA9Gc8skF6r
# DATA FvjVVh6kN4/N4yvhPEiv121FQQbSq4dB1GgakF6n0e7SHN2A9FpkHVeblw7S4+2fxXXWfak6x6f73HpokUWXcwn5zfysR2cC21hw
# DATA 2VLeY9PjTrHSjfZ3cyHPEfreimhcj8OCxH3e+V1l17cseTOcb379XoXMk7VN19RK2nxnf27VSjqC8fTGo5zlbhwLOGKgfeHYGFbc
# DATA cgmotswBzX44KzzlBVvE86nalC8NFIbllWhgeWX5dqiFV5QQa7JZrVk+mai6MdglTFZx0Gmthu5lJVywy2TNLGKxtqnkWtVIObvX
# DATA Fw5PBVDrV06jsoLabj7qIIAOAugggA4C6CCADgLoIIAOAugggA4C6CCADgL4gkEAURfURHGPrdNCiEOfBUj4Tgosw1a+I/nBp8P2
# DATA pLbE3f9pDz8WUVvucCAiHrGnhjf1leL283KhUqgV6tRHxr35HlLdtrurHzd33+HXmYq4MyrE4L+NdLe3p56wer3dO6O1uQSAnB6x
# DATA svip98go+XTv7lP9BunJ6Iqyc5+q7oz+A73OnmOMcXRsZ/ezXE7e4UPA2lbkDN2dS9Vo7y4liI9fwhjleTuaH5+DQxJKcvJTYf4o
# DATA aO6VFARvl825/DT0w1vqvB86iqxW7tGoyxKycsqY6qMw8B7KoWMkYUwdLGPuTMKmbPECufcX6u27YvkvL5tTUjJN9vcHuZQUYmrn
# DATA qEWSJA705/j+kSkCBVRM9rhWats/7UDnEcndLeznfnqLJhFUsRMasiLKmFHnSAqNX0NvK7/mN8uvVKvlO/ulfboXxuLPcMM9Nup3
# DATA cGqhoAKUbei4vKvvjp6OkxEE28LBw3A4fpzkny37i8++XCrXESFKyIiKaGcfgekvcjeU9OIRr2ziTvZA7cinZLyzLMQGFZMU4APJ
# DATA TBZMBNxxBx9e9pnZmPS8JhcpJ17/8sPmHa6Le9ZEBiVdqJaxAicASLhREq5rn6s5CSvjawSjrg6fZXX/jqoan+s2wFPgKbYbcRHe
# DATA u793GI9oYlXiU+VcL59Of/lLdfEwaj+Jp/ZP0lvc3532aZz23phMuHbLkXRrnEb6OIukHvzyl5gP3rtPEQoPw5hmf5x96KeHGCeX
# DATA VOYtW1EythqR9I/SUO58zrN9O0+kjCTOefNi8fi6iB6JAg+kD+UUdzvyIpqm6bZJ/Y6Zyi7p6vh8XDygaV2u00ORmcdkyNu1YkmB
# DATA qlJYEiTW+OkRE5T1HGfta9LqJRjxqZlDtU7LxmnZLNOyyR+0dqI2TtRmU1GblQLklyV28wbWXXh0hdrEKLJlW7TwzfUJqF2FyriY
# DATA AnT5MT54OyiO9PYwHs2m0Wk61vpZ0zmZC0ZyWamGz0tCy94QpQldWSdhrY/5UrT5uC4U44/QZXF+JyycQaXDC2h9WWni4qQA5P58
# DATA xpj1JCsnzI9slvKSteQNT4HKfGc+I7QHJ8sKc2uWdH7Qn1O3Xv8uf/N3+flsxoOVrd5V2fxdldy7+MHqVu+qbv6uau5d/GBtq3fV
# DATA Nn9XbUFq/W6w1buCzd8V5N7FD9a3eld983fVc+/iBxtbvaux+bsaC/rvd5vmXVpfxbThlerq9vT1ORBT10OFIF20EpE12lDf90TQ
# DATA Sjg6Q1M56cBkhMTsAdhknqQPIbU0yXV5EoJf8KoFL+DhqAGKVjRiIVUPOwg4aAEKDw0JzIoYDVTL/ace+leGGViyX8bbnqlK0TCF
# DATA eYNWBMMgiDDFatxeD2wDKfNnX0zIQVvd1Gn91MnNlJ7PmdK2INZrlwXlzV3ZPq/LQHha8psXzO20xUuXwjpX4mRZQ5BPHpqWKlwU
# DATA yIyvwcreAHHUZ0QscEN5cy/bOaiNK/Fa6vmynNih3KHJNFQ0oZJkDK17SqE1nLDIFRyjZAzhaTKryL5i/imvvYhY61im8by1CzqM
# DATA mKfzrqYCHlAFlSk38oSeCike0DsOsBNRqED7YJOx/CS9nBk50OXTYujb5yLMPtaMnNOOvUrJ9OuxlHLV0hlLzlhaZizluirnZn7h
# DATA 3cwrjazr11TXNZ+qc8iy0kfwAIzoPt6MlGmsjydompABnmtk+zOaH7OreRIpDewFeW9qLkYB3FIGT9QUn+vQnGM5ZzUsiqib+2hc
# DATA 1c2YRyQqXaOvjGEz6fW88CCJu7z6OUrilF3iE62pLd1BBh7PEqYV3UreIxqivR6FJiLqKa+TylFiDL4DiUvK+xcRyJHRAqeeZdZO
# DATA qdHPpmK4sYwcmN9dTYRDjEvee0pn2xvGnUky7rMDRuHjorDDbnk8TzkA3Wp0X8s98Zm7J2RbY6TU4HWmPIqmYkakmfTzIMFGlilo
# DATA vrIBbxwy1NDq9jRAr+TdQ2ZS0PF4rMDbCIJdcnc8LGzjKqO3Q7nLLnMPZyTQF4+QOxr9LunmVHmH9DZeGV+TvPdD2DXCLd5PjOo8
# DATA rrK5RSUBs1gKWGPnqdSlkk+TYTKZJIdK31uqP6+S66Lhqu9JJo6wrzOZdaABwxh08V1lh3iztAnD3UDTqagw8CnK8rr0vMny/OwZ
# DATA wwLPAiBnQBYdT0EiWItigSpF+ASD1JSHsD6ZDLZhSW0SkwY29VIxDen2Hk6ooymYcVCqA3CIggnAi55EDJ9HzaNsHEohMXmaLMt9
# DATA VOUBSPQUmdkIAzPWlJJxOp9IsadOIwW9LvWcV64QH8lRyYXZvEcY0ebBJreR1up1i9pxjGFupVd5nRM5v1BiSmFN5mV+ZX7lOV/r
# DATA y2vpF2lWpvFd7Gt4uUQaTcbCEmYBN6KLfRsvmDzkkjWVdYpOx+qE0VIu9q28dIJ936sbZv6Ft2eDc/rin9/ZT4a4pLd1k2SS2nzL
# DATA fz7+/uRvAaQ8+UfmTv6KCZdfnPz2+L+DKHn8zfHXi4DLf2aCJfCUX3jH3+Ifhll+e/zNyd96jL784uTv6c+XQrhUAdOLGGv5HQX+
# DATA 9fGfNb2SwZh027egXH598g/02x8dwvLmz9seyUxrksBIYlMYi0bJbL8/ZUaOyEyr4XUQT6GuIaeIzURsNtK2C5lSGPVChrfKgM8W
# DATA TCozN2BQYBaGfAZ1Lb/yEe+4oL4wHnifkMXIRpQjWWZzON0LXDXGcmnBXB7Qkutlas0fdTUV5FH+ZlRWc+sDVXMxvF0kzZKMVRZS
# DATA UGuYsteEmsTYkSw3KK0LB1neU1urBtQ8joqH4eBJRmoisxq8HeB/VLJg63ZCHDeiUXYCeTaF1wm7GCEMNGoURWTkYwGe6uURzw0U
# DATA BQnn58cLJMtTat5qs2RZc7ououUpiXA8SzfGn2eM1zDLsw7tL4Rr9sqG9csZ1Tca1LcZ069gSJd6uSQHzIB+je3nMgiXS5Lq0TyU
# DATA PjF7LlTLpJJcxLLA65whsj3uYJxFijm5y6LMG5/Vw5NEQIHSN7Wxbs7xDTluoxxqbxO4Zc7RjSipZBjtT3Z3Y6ufd0hzbKwBi/JB
# DATA KlRA76dpZkLJyE+WG3Z59yhmMQwBQRPGI15bMrRLWDuxvEB5hlFovJB1z0JDKt9qN6IxchiT2XDYjzgWocemCW+w60WOdulol452
# DATA eYm0y02GmI2mNBvZxFdt3p/Fuj+3ce+Qlw556ZCXDnnpkJcOeemQlw556ZCXDnnpkJcOeemQlw556ZCXDnnpkJcOeemQlw556ZCX
# DATA DnnpkJcOeemQlw556ZCXDnl5Y5CXlVotDOpnRV42o1a79wwhL5esPG8Lv6xVvFq97lG+eX61PPDLgec3yu/WGk2v0RxUmhWv2pzj
# DATA WtK97UUc5tBvVb0KZXTgF5v0d8tr1Yu1oOj7xQqFH/zivZpPYTeDQb1a9MsNr9nw/EqjGNAttWKVXt8qVoJitTFXJkHUaHcX+YBV
# DATA inbjUz8oF4OyV2n6Xnlaqza98kGj+Xatmg+j3ml2G5XFMJo1L6iVPy1Wyo1ikyJVqRV9yguKUYCYFpuNU8iaJnILHD2/Ka/rxBPM
# DATA ljpc/HWOhNfhovWl5k4EVJiLbzdo1mq1M9DyuP5qWp40BYuW164HUdXfgJZX70Y5Wl7U6AatdkbLC3p12NaGlldt15qVjJbXbNR8
# DATA P7p0Wh5X++J6w4C9+3O+aSoqnL383ApA2wY5dpokehHnpvJ10f+HP9TC75y2hrDc2FkFf7NieTqFz4bsyYPbQfZqi5C9LJgtIHva
# DATA Abkyj+ycVhmqMHaq/tkeowrbaWwMmEFsxTYCPXarBa7yavZdlq8FO6vWmBOn5IQh2jn4nIPPOficg885+JyDzzn4nIPPOficg885
# DATA +JyDz71A8DlOG04jFLXNQ2l8bd2AxggiySGWG1ran3qGPobeYLB3d2ewwHdSKd7VHdlrFMzTj2Ra83MPH3ZfHuQrGdf83dInSTyi
# DATA AD6k/8CHumPMyw9v6WPnWVxK06fI1w9v/XjhRLoK4GV81qSo+2aHgg5Vg580W8kphLuD1WsOVrsD1S/Igept9cKv96A1+yUzV9oi
# DATA jmiQ08LcT5IuzhZ77Cc0x2yZJIFA1uhsX/f57GfhjCL/fcFa7csOkl+0avvyc/lL9ds3OCaf+WmNfngkAnUobS07qSqH0Zh5HFEU
# DATA 0mQYQQiGj9ZKVeMT8Mr9xkQW0Q3Mny/PTo4XIINMtmbW2HnOCD1TeICTXg+OaX2gWXQPEbhUNX7F/OHzbUTEF6qJHMgNM+vkesRq
# DATA ruM0q3neGVTOoFqiRpdVKCdY4wRrzmpHrbTXLkfIhvt03QzIkhLtCtbA6CfTZH8SjvuWqPi16aZdAMCSxuUfKxkaa/TaUrNYjAEE
# DATA coGCxWrs14P5MBxz5lhj/jLl2wtRLf6A5b2lb6TaCIUU9HyXIFz8Jmx1ftHIi55SPnrp6MLlg1m0+J1ROhuEU1EvP1LJO0RCx9SJ
# DATA 9zzq7waDy5AtnrGm0lRzZ2asAT7XGi72vYEoT0Piu+uJCL0e52j4u9h3Mf3xQTRJWYoJK1XMtxdZGGYbFcOYDPjZmBpkdMFq1I2s
# DATA E52zoKk4Q/BghQEiBvcFS0TPsSazaZkEmXdM0kNaK8gbHhnzQ3obg6PMAJC2orpZDsoU5TE5sOuPakJHmfqUDGhy4ihdIS3VAWBR
# DATA 60pZulRQBWJxKe8RBL6jkcfglVGHCkrLT/UU9YDyvmAUshLVO2tJUyw8HWmtJJ4RTWbtNkTyuVyYSYxqkgwYXyzjgGgcTWYQ8vJ0
# DATA phkdL+XejOQFZrE7VLqpm6Een5/ph2VQuAmIm4AsTEDyFqabgrgpSH4KsnJicd1amorXwUyLfjhm2HCIGYYtjp1GSndPS0HOiUUy
# DATA akerQyr0USSTGUvncWoLQGKsHByCnzQTXMi8xKO02Bk1Zeq7qBQOoiVKj5uqbXJqx3ff5KXNLN7to2x2xNzl9iwedI0Wn4oMOxoX
# DATA 3cbq8KgFoNfobVntZ2AVPikLS1lA+scMnm2usIpAn1kx3LPJ4qzsXqGh20pKHgKu3mu2EMAqVZ9flY0R6uXWHaZntZ96NeEeNjP8
# DATA sAaPMZaajbqPbctEOXLnb6cJqjrM8BZ/Wn1nZxAP2xxRfFh9H3XMCTZl0Z1vyMfs3tuStrtzmHJta8pqvG1qYkRZY2jmShebgaXZ
# DATA qzPSmeUcTrpmesqbH2SiqvIxnw9zYC7eSW26A9lZIBPbGd9e854MTTLm420yFcqR1bsPY2Y1dSOGCVFrrYqXYJik08GRgl/iJ1iJ
# DATA Roqd12qE1xWPpjIERiKHiV2SaT9ReqKhQM+1eCwDxUdGapZaLk+LtXtbSWF6sMyUdagOal1tBta3yMAPaE48YN99POnQdDHLQsxR
# DATA qWMAisvu6NQsB54S6hY+UVt0qCe7z6sEbBvz3kqY7cOkjUeo94ukTlNRPEll0UxRwLgsLiK7rFayZX611uaXaXKSYT+B5Ce1i/3I
# DATA ZBW8CXxPPo8MgksysuR9QGNmwWOVvJiMsCPlf1IQMerOhRInu1XEHaY58zRsMMYt6l5EVpmOZ8uMaqzNKNWLSTa9DT+OmPPxyKpV
# DATA /GqqEIcUy5QdMeFkoFZPtW8GTgRsgwuhVSsrXTzNxs/w/u0fZf7CCEuA2JMv5FwAx7jP43YISV1GV/BN19omgy3a5LsA0aFPo3ZX
# DATA pEQXBXJlapt9mZqbUOtURlorb1GYHmFxTxPh6BGy+UV6mPNTbJEUGC9rRn6dFcyvbF7D3k2oiGmMHERH7CbI6tiAfsksHOXdFYcf
# DATA zW6pCbInLjPWkCHUw7PDSi+iqkVRsbagDowTOYmqo2StiAsKNMJJ3Fmab/mBWPbW2QOxuSLZcPf9RO+C08rTbIKp3WlwiqiSVJRo
# DATA nd+l0xhiz4sDImOJjaMp0Lw2Suz/EpCYd/yH4688xnqB/vXnk/9y/NXxn4+/WcSI/T/HXx9/Wzz+EwBgJ78GgOzfgAs7+RVd/9fj
# DATA 7+jv39Hf3x///vh77+RLCR1BfwPo2FfHfzr5zfG3J1/Sv7/Fm8AiozdTGF9RCF9pMNmfj79yNLFngAI9kpUf7OPpKJX6jAI9jpIx
# DATA 8xsZsM5DO7U9MRC7CZTP2duIgcZySSsxXL4LfXQmrM5voB4kFgl5dh6vpYq9BXOJ2e2jI4cTs30oqiO4appYvkAuFyMWj6w13Dd0
# DATA LdW/LLLERlMcAjR9LL7KSBdNLpInFk4FUdAPUxpOYcGSpZv0eg4ntmmpXThT7H446GDVMZIFsKMMUB0Oeac9L4EMeJ3E62Eq4TEX
# DATA juX+zCoHSLrDYcSTX4wlvI4Y/yJi+obXjaPpEozYqZVutXWSa0vXxxA7NQWOI+ZG94sY3TVPbOtB/YVYFLmqAf2Cx/ONF0O2Gs2v
# DATA aDCXGmnnQbbd6vqbzmWgxOy0imNY7eDoJ/QcFh/yCUUKTCx1YWGRaE3S3wGDfTBOharESZuG6RO1VwURiEc4OYZjfCpLNkOJAWAk
# DATA Q/UBeF0K1tTNyE5SbWRY72ibAPCpBBvtYBNgbSsmA2GJXTCD7kI8XWYPKGuAwUewA7B6lT6hwEw8YjjHuTZR/Rpglzb2kM2mk1jK
# DATA LBl1oskodRwxxxFzHLFL5ohtNNJseAJjQ+P4yoz8s/keL8DEdzQxRxNzNDFHE3M0MUcTczQxRxNzNDFHE3M0MUcTczQxRxNzNDFH
# DATA E3M0MUcTczQxRxNzNDFHE3M0MUcTczQxRxNzNDFHE7s5NLFOUFkkXW1KE+v1alHzGaKJ2cvO22LE/KDqVVuNT4vVctGn/GlUi35Q
# DATA HxRrwGr5n/p+tRh4fq3i+eWK16gUGx7uwh1+ExiwfNZ1e61Wo7dAGAPgq1ZueRV6R63h1VrFFl2oeM06ggy8ABgvz0fYLbyu2soH
# DATA G9Sb3WZvCZirWrbAXJVWYMBcfjlfH9q1Ri1aEkBQswKoWmSv5mKVqC0jg1Ua2z5v5Uu12vCqlA+VwGsW6S/fH1ZqPuWRh8wtcxav
# DATA TohdinRnLQj6QaM5RzozDyyQzupn4JRxyzCcMm5kFqeM6lGjEW7AKQt71RynrFfpNjp1i1PWqvcaGaes2+zU2rWMU1Zp1qv1xqVz
# DATA ysbR9FRKGcYXfd8GmC/LUVZlN1mpyctjGNJ2F0lgJmSNOcvNdGvBD72A/lQCdjrm0FySoxKCivBmTjWVKuNYq5jp7tzbKzX2BbIb
# DATA b862Ec/TGoSXTlchF781Q3juNu0Cc8guh+xyyC6H7HLILofscsguh+xyyC6H7HLILofsesGQXcrisDhc3fAo3XsvnPZLvUFCExuY
# DATA fR/ewmEsSv2PYNLcVtf4fBQuyleaZsFQpVbD1ueHt+6NaYL3FC7KaHBEufEygn6ZcqU3E7kwPh7Ws3Su1FkrXkUCKQtILX2YK1SH
# DATA s6BBhiDl2E3Ih7RxQMWcwRK9P0fZcseOtz127I4bP6/Hjc+C17oBx5DZfaf9XespWyJgZeK99KjyEr7WTTm8/Eyd4bsM4Fb+uPUF
# DATA k7bmKsNZEVuWIzU7RK5yOsOCQJ5RBOSV6gpnV796902e4LOunNah4+oDodCR0puTg7Cm+hyG9EQ7OcRp52h/NoB8n5adG0JONOlB
# DATA Db87m3AFDSdDLX2vzsTzu3UE7pFtHZPxy9tmdRQ0JYyyp4dF0jZrcU7hJ/J4c4pYJlhqHXDaoGfHbQEnKtsRXtwlm2w2aRvhyRfk
# DATA qKcVhrOrnF21RqzNrlxO18XpumxrUK3BbV2O3svfjJJDdP+iONAO90VjDZIbamDzr15O7ALoWrwCoXaA6Gs5bXie6NPVn46gtxAp
# DATA GRbjFvN2nuzvzpGARrwOlIF2VBCmm9LfczgkSjR1ydCTGcYsb1suoc+mnkW25IhxhL2c2Y8r5OzFDwGgjy3YMsYWVxrsd06Nr34+
# DATA 61f1hQzC1Swvi7MdY2zXsaO8JsLsKWFKE9zVmY4NMuqUuKpHTVT19xwubG08/TWxnCMoqfUltFbldBE1cq7qFiUJleruq7LXVMVT
# DATA rTHaWr7ZJeld4gNJAY2/itl6W4I4HwXKYjZZ7dsWPlL69ArxEqLZG33AN+B6shswN2jWSomexqLiwsMdehztgvp0Rr0QtMrT2f5+
# DATA xB5oACN4ZUJ1EMkEGAtAlVhVGqMwBzoCoGKgaVzCQGPfuGp3EFAhU37G/ngqGujBQCE43DeMWChQwThNZSTvxj2WTpmK/hArO3tq
# DATA K29k4iNy9JAm4mgsUSfKJIlYVhmeRkTGC8dU5zDAbcp2ek6M3dwI5sxdZ+6uNHcXTBtn8TqLd7UJe0MUDu+z+h40i3sYZOIRy5gt
# DATA 5ztpvmwmBTiJhjEjOgqrVPfeFKbgwnDDwmb7s7gLnGE2MFJo1F67MwAIeXibN4Hz0IQFgUNzH43rhmmqfU881P+UOQEYzyYJDR3h
# DATA VI+5bIcPqYHPYEIpOyDcn0QaX7k4ZCr9QwqpS0O1SQ5cVQsDJ0sDQlyGPUcRa8J54RQVmiJ8x6a2azJk9JS3R+EdMaAGlOsrZgQi
# DATA 8ZYc8P4mxeDU/NyxZnhhI6eAQp5Gk06M/Y45CKpkOBcMi/ZZQoXKS1by3gJni7tR9qYxtKsPm4vvYoAJiJVw170bTbmf5WTAtAmn
# DATA c/42HFwzkfX4cAPYJ+vSeE/LUZr+XifyA8zaNHtH9f1QmSyI5p4GE+ERrD9SQQ/SAtMxUkPt1EaXmEnvIzD0lEcwwdRGSx5ZJjwk
# DATA tWFpR924E0oJKnwmsnKhpluYs+gpjXmDo3WpfJ+PFBvzi/ElOp33eKenOiQymxTgSWaF8aEufp4+KlJODPiJMl9HUOJT4p8WI42T
# DATA lFeqLHmPougJU0LglmWeB/KSb1XVQitW5vgy7D8VbgjUFuEg1o7iMOVJbbg/StI4XSBzsCF2ms7344Q6Js7PrAviVrM1KZp92noM
# DATA uhBOtOXmVo0B7m12Yl8CGfo9VF+9D4aaa4iqK/rveppyCZTo+zlnOdoslbfQZS+BFP1uPOVZ2YS6LQhBChRSMWu45xSByUuART8Y
# DATA yDvRQXJqs8bF06zuJYCi71EHpFs8eqmu0dflIoW3aNK9YHby8z5/s7g49NQ0tbE4/xUQnOPvjr86+fXxdyf/ePy1d/IFEDX09Wu6
# DATA /M3JbxfJOP/MqJt/YahN/u7jPzIlx6OffnX8u+OvT/5BhfI/g4tD174/+Vs8Qa/6Lf3yZ3rhH72Tv8uRdiyYjkPjPANkYQazGe1a
# DATA YWTB8wukR0G2oQoXuMfd1iGg3IfKotqPWDH4CRzOghOealYiQ0Z5EAVDcH+wnoDzbhT2+C0Of5ObY3J7v2r6jVUYl4e+kaRl3SLX
# DATA nR7Pw+ZvxchhbuSp3qR/NO0PLxJ3w5tsadrTR43v8owAyD3eionbHfbm1BK7cN4NJrlJG3NMrmfaY42dImo6zP3LIJwM1dJUNvmM
# DATA U3FFL+yhFv10tm1lLkGlRb0YpnVkusDBvYC/WV//VhsfWTu6LuzN+pg74o0btLcYtDXYZrux+sXwBV/NOH2Rw/RGo/Tmg/Tlj9FS
# DATA /UyizYB8dW3hMkg1Jj1CSE7nE6L3X2SbGNie6CdDDYOxykRmujSgYbALu5xQpqAbIkWqGMudZDYRNkU2vuqEy1F2egnyioPfjFuj
# DATA pvi5MTg0znU9eptxO6Ubu7NBpLdE8hIWvIpeOo46cZQWTPwzdrFytA5icb1G1NmGvWh6lHMFqnQwTpcx0YwC7kii8glygBoHqHGA
# DATA mosH1Jw+cGw059jEfr0a+/ss5vd5rW8Ho3EwGgejcTAaB6NxMBoHo3EwGgejcTAaB6NxMBoHo3EwGgejcTAaB6NxMBoHo3EwGgej
# DATA cTAaB6NxMBoHo3EwGgejcTCamwOjqdaiavesMBq/FzxTMBqz3LwtiaZaaXrVWrnP+JlKzfNr1berQSWfHZ1esxws8k9qlIBqrfEz
# DATA v1Kd55/Ugk6tuYx/wqWUD6baanmVWuU/+q2KV6mU6U/Da/mf+kHTa3p+o+L5gU/vqnqVVvXTil8v+lUqQxBzakW/TrcU6RvdVKOb
# DATA fHqg9h8rLXq04lUphGrzUx9e5JpXo3uq9Vy6alGzVS8vAmIkQkUy4Yu+3xz6NcoXvKheBp5nLq2dVrcVdpalVaFnqBRjMj8Uu6ZW
# DATA DjJ2Ta1VtipwTb4cLanN3U5U7/TOwI7himzYMdwmLHZMrdIIg+qp7Jh2r9ur59gxFJ9mp22xY6r1Fgck7BjqJFphZLFjgqBdrV06
# DATA O2ZAreBUeAycRp9ntxrKi8VxUalbdOyxc69C/zZ/aJvbDTYfsiBPR9LYvBnebCd7i5fFwriuSkvWT8nC8rBU6dXlTy40T1k0BijD
# DATA o6jp/XPkGiniuRRTmLCMvED+GNeoJLsJ48r25/jWGo8KokEZ5tMf9a+2MNl65QFxJa1mg7LMZ11+jr00I1YG5KA2DmrjoDYOauOg
# DATA Ng5q46A2DmrjoDYOauOgNg5q84JBbbRBqKV9bu2+tm40Y/iN7vX51IV6rIA+cGnX6qmUWZVq726se689Nol376Cdf3jrfqbmhcMq
# DATA lpzLiHJYabpg+ppn1piTD+7csDs3bJ18caeH3enh004Pr9SavJRTxa+j5kJpLgvcnCy+Vv2JC9BLh9Yc3nwYRU/4hKO02TNqzWVj
# DATA y8WpzUXRQKlyt2WVhDJEqw8qR/clyM7p88YK3DamUu1OoD3n0RwpGhxdgubcOyMcap5KD5sqpWzYy71MoPoSxOces+tLpZFMENWb
# DATA U52gsaMI9evuJejOPZSjxPABkimnkmzgApdSrqw99z7OWodGgA4tT0Y4mCxkXmIv1GwSXbD6nPLAGOn4TJMxpwyQHW7VCTGnZinD
# DATA 0AVMcz2IJVGficKLBDwkVOcO63NvVMrUNbuTI53RGaohHByCWziMWEIet2ChigyNwaDkvRv3THMoAPcwWGyLSkV1hKhMvD79OImw
# DATA YDU4kie5ezkMU4mOJgoptVqug6LyjsYGb65oV9OkAkvsByoAah0UTakvffgGJ+pEPHQy6dEeDSmrJAN0rujj/tRNjnDynbcZ0HjC
# DATA UgA0Us9L/MyNVA8jHAdUp7hl0ip3yLhzumz8M37y2CEnnf2e2e/OYn/uLPZtkZLXqAPEi/lmIXo9R/LNmOXPFRwFoucjj/fyroFI
# DATA XrF80I2X07gMPmQmcnTRcEhbDuqsZEhrk4KeNj3EsSpTHWTix8IpSniqMleQ2NUgpah2N4LY+PpEHgYNAFvoNLTxnjeYDeNRMqMp
# DATA orGJRlTJE4jYjKPBANLuGEP7SnGd7K9RyftJW+T2yTDBpmtoKfXJJFWYA+bZ6Lfb0XgLBhrfxYnRsXgfdhEFQbGjyku1xjK72OTj
# DATA 8yMRb0M4SqGlHqYsoS4tRGs8DyFhPVn3fnZDe7l3vyUtKCXzMuWl6JL3XpJOtf0n4kLM/tGxvoMMkvYF9hKUb6i/hm0AYXvqRqiq
# DATA s2zIfEyed5EYq2dwtpqz1eyRwTlbX1xn62rm5HVKOL7Hi5W6PisBNj56bUEpIa3HcIQDaLdJ+8mcNwV2IzBgkp1o2nFY8h5kYoA4
# DATA hSMqbQbtw2XIToPQ0g9knyb7Dnpxx0tput8xnpU2byXLNANFc3FDDUhOsTg+ssYva32IySicTDRPiA+X4D3w+iwxEtUZx0XapVrn
# DATA RiXlT8pPpjxZ+scMiGiucI4DOxJxOPK0cj8lg4GVgqUESLN4ztVEPr8qWwLUy607TEdpP/Vqwh1m5r7D6jNGzMFAL43G8Icmypqb
# DATA v53sBm5VyeHqe/bZ7GFkFn9afWeb7TTWyJ6IlaLvvC2pyvJBxmPtLZQVaNvPh6Fhjatwrc1oeT7DSdc44XnBX9zxKgetHJgDSfHO
# DATA YNP6ZSmdq9BkxjlxzyRgPsaSl2M22O5DxDGeQMgU9T4zW2GvFZUmZ0EkRouYmWkNUhrGhkk3Yj/+FPYsDD9twQlKyXYmwgFppDoj
# DATA FhrSRvbU+wUNuCXbv7qhL9Uz2+TY0sgnxWSNljAD4BXL3dyI6BnL6Tpvy25VPFnl27KEHq0uIV2NpZAejdkHmy8hasbckYjHHdgX
# DATA aGX2yf4RN2joSV1XVr/FDjRrIHheVkFEajWB+iimHChd7GBUVsr5y8ZOwc0vmAebFsyDcDJgUdlwMNQF8yjpMYx1RKMaa6YeYpJH
# DATA I+h+fm5W8u4dJDFmxpT3xq1fsF3fXCpj6l8wOeuqWSKmh+cuDzviV1YeWd+7ZXn89ery0L24lMdfk8Gy0JHNOp3ZgNVksQioThKq
# DATA xqEnq4qlR70UryTgPDYNGSXvbWpdRwUqQjJDknggKsdD7sWS4VDkn8m4GApLjH6KkYNmvfj8BZWl6OYX08NNi+nhrN2e789eZxFr
# DATA 1ZtFo0+So6wH02JcJe+DmKa73Rl19PuyFGXkk/WqUGbhgalNedUJZ0LHO3dZ2NG++Z3Ym5t2Yq/Hky7vGBjBAUSNY2Q1nr4oXvdn
# DATA w7hbxEIhS4yr8uBRJ2XDHtJCU1jmH4SaS52t89u8PZSw6e0oJDKe1LYJaCHDPXTuclpM0JlKK2//yTZG2/4zVyTv776f6A2HWoNb
# DATA TH6xuHnpn6GWIc1YkB26lNXC6eUw0Z5pj1fGQkv7SZRDof0fx/9y8uXx705+A1YZMGb0+VfHXx//6/F39PfvGI/2R49hZ98c/+nk
# DATA N4tgtP/KGLWvjv9Ez/7eo784wONvChTi8R/oG6PP6H/fH39tXmKT1OimPx9/jU+Ko/avoKLh/fLe74//7eQfHRXtGYBym20OvOU1
# DATA mR5q7Kohc0O8WMirBZ4Z8TarCCaeZgEAGgp3AsvIUAcgcAZ0oGPQDRTRlerxZMp7xvBcT5awjFMAno615DQoy6MpiJ3v8Gm2r4+7
# DATA iKump80XyOUh1Gi0CAfJfob44h2G/PJ5DvftXpx102/GUwvfcXEMNZjS6twGamgiIzhng8OnnV5aF85Pe08w4F6bjAvs6KJ5f5/G
# DATA HTO9LGgjK01wGAoZCUMWyUR3p/a0Yn6jSONPoZISZZ0T63wVyKaS5chJxJ5FJszqYwJDKiLBa2Cwmi6w1dbXy9VGzFwruy7A2vro
# DATA O8CaG/8vePzXELYzDPsvxPLe1Qz5Fz7ibzTgbzHeX/5wLxUxn3Qzyt+s5nMZ3LZ8wnmQ5Awx0DGT6vYRQirIGcbJTF4lcZ0K0Ckd
# DATA hlj4MktvnvRL7SiFSyuaYGmSE00DdXZsQUWvG/cM242SfeQpksmGzLaJMtd4Ww2OrJBBwX6JqPMEY5NCk3EdE+4VnxrmnUBCm4tT
# DATA 3kOVToXGxUuzUToVUwH5klkOdxTFDPSs6YxCGIajWQ+fJ7aRoDyv8BOwTTM5KiYjh2xzyDaHbLtEZNsGo8tGE51NTOIrtOvPYtaf
# DATA 16p34DYHbnPgNgduc+A2B25z4DYHbnPgNgduc+A2B25z4DYHbnPgNgduc+A2B25z4DYHbnPgNgduc+A2B25z4DYHbnPgNgduuzHg
# DATA Nj+odqrls4Lbgl496j1D4Lb8mvO29DayVb1qrflpPShW616zWvSrlQH9U6l4zcDzy/RL1fMr9KlerFQH9ZYX1L1W2as0Pq3W6KpX
# DATA Dbxa5W3fb31abBarDa/iF4O5LI1avUq3PQc98xu1erW2DHrWWiy5StmrlYN+0KgcVOtv09f8C0xYeQpbhVJQqQdewy/6zWGx1vBq
# DATA Ta9RLvoN+lLzanWv3qQvG0fMry7ELPABiWt8WqxSoRaRF/X3KADEdlClCzlaHO/kzL8s6jXqKzB3qgJ34gmfsHsqlb6Sod/8BoPk
# DATA WNWgnm8BJlgKAIaNJ0+XkbWePNxs5qt9r8ffdf/Lcqgs/lptUr2hMLbExnEz0tg4aZEWNi4KmrUgyGPj6KZapZ7Dxs2B5AQb1+q2
# DATA MmxcrVMPgkaGjet2Ou1eho1rdautcnTp2Di0v9OxcVVtFIhJoJ9ZwY9DMuf8i8EPvRr9qdKfevBDO4g5Xtw7Q5pKTAvYCoz4eu+z
# DATA Ygd9tWNuT5OCcvnOvDNP3D2F5sFhgVfJVqyIqWgAXjX+bNOlglLNyguvOskH4+n9FDmDxMyXsKtau/i0lzPPtFOZVKE/fqBNfvYV
# DATA xVOysDo5kJ32YVO/XFnAz5VX8+VM7hfsHFhjipySQLYSHEfOceQcR85x5BxHznHkHEfOceQcR85x5BxHznHkXjCOnLI48h1APKLw
# DATA 92DvfXhL2hwl/GX5DkUYzgY2MT+89TicQIWWH/HkZjSvl/kCVYs3sZlux999mXKjMyx9SP+N7lmnxN/4af4YHj/8Xjjtl3iGvsPh
# DATA /MgvBQghO9635NB4pnwLKS7T7WvUXHZsxR2idoeoNzlEbR9tcmep3VnqNXrJ13vGWo4GF/RZ3yUnrR+ac4FSRwp5ZTVzqFcOrCpB
# DATA Fj5LDDv6UOkwy0neiFX2s8OT4/AIk2k5PAmtlZF1cnJjDeQ3RfW4LYyoLghUeHVoOnR0BE73eBPd406YzkIlm4ZPq+9El0pZi1s/
# DATA kI+r76UOtpsknNE/kY/PggJylhdbiiDeXy2CqHNVRBDJKJscdaFDFI4OwjRTQMTJSWpeUBDvJOw2mY3HOPeMjQY4jOZNRBYyBZ5D
# DATA DrOzF4yaWlTyqFXHODo8p6PD42F3clTwojA94oZyft3DuTRcmUSlVf8uTjHU1GSlUw3bYTKDGZmVTWeW9qnmRiySizPocoQ6FLlq
# DATA NnMyIwJWJewSwTCgoPrg3qGLyJSplZ4DHw+foX7AX9rWzJNzqVNnCXgGCuaDjQvmIVX1ItwqR9AAt5RD+WBzgUpkHHHr4WajGwiD
# DATA ZFBw1B+h4WjdUJwjhGIVFMOjMduGyHBLTUMEB7C2JeNbPOgnM5YePb++ay4pV1ZKZ+7c3t20c3svxs4ZaHjMJpYyMk1QaM6HXYHT
# DATA ZKybTi+eDCFOOht7qmCSCUuw8a+iXnJIiZokbenuJhG+sm7YbNQnowrqBraMx3mKJBfzKysRa5Dcskgery4SM9xKmTyehPFA9FJC
# DATA MmtModD3KYwT2G+J5HCXpj0w8lA1DQ1zEqrmoDSrARPWSjOZkkQm9iYiLIMjUXs7d8Hko3/z28qjTdvKBzInpQlqPKYqbAoGtRuW
# DATA M03dZYsQDGsexnk6ClWPccrjPab54NFiY65CZqWiGa5Ewqcsao3Shef03EUxF+MXV+v4eZAT0Y8775bzbm3i3bKrmPNuOe/Wxl6s
# DATA lU6wy/FusfCWAeCF3n6SiCie9m3dWP3adb4vHGnwbA/YglNL6KbYMKL2IetrOW+TWp5hNNMI++95oqoWSnc6w13l9tINUyalKEUJ
# DATA 1TxvurLsinH9VHh37QQ9N3qxYcwGUoW3VQ9D3vKqN/JGY956XfJXO8h4BQm1PFHlOjaqZXk/mbrRxEw/uOCa8hWhF3ZP9xXP9zrD
# DATA 1X4svxSwA4ECi6MJ3V0Kcvcv+LKUhWUchbLphoJ4Q8sXzvWylpmE8qMo8OEinSrZfWWbLtklaeKxmGdjGg+nsiH9tgRxTgNIjBQM
# DATA RlZ7s9UsH0/E/SrEWPQDCyrRA9ZrHGkvbUFmDGzDsVck3A9j2XWFLfGCkaLZQ8kzkLusnpY8LrQCD34WkIXFK7MgoVeZausYr4M1
# DATA NY5HgrFCmGQRGwlCLCiyghoOjUHSsX0kzVOE+UIoUNqriOlsH/xa3imQrWGqaetIS1CyXmUmOzljC/XIM9sF9J64MdswGi+LrH7u
# DATA Dc9sqHGmpzM9NzE9na35/NqaK63DG6hWzSc6zOmCRTNsYJmhb8Hs5FiBQj6JZJkw1VZo9hDLLnHne/PUrW++5Cv/Led07r5KPeh8
# DATA w9LHAhGuOcLVlBN+1plFuRAO+Nu8CPf8cT1ppp0EkwV519GoI+a30b+6+5OF0368g48KcUHc3HqKv3BaNhAWz46taHtsDg5+GB7x
# DATA 9AV6zsYwu89LdjI5GplFQfgT9ymk8ZEsL8rcCTTCcXjAc5eS95CXs6baglL3KPsMtRIuY3HGscEzv9YVYj2crDRN69ioEsxXpjee
# DATA jgcINY2fYuu6LENK9b5yuMeVG08Zpowq1EE02J9Rd2HDyv755MuTXzOWDASxb/jzn4AuY2zY70EUwy8nXy5Syv5X8+Ovjr89/gYo
# DATA sn/jC78/+fL4T7hU8I7/cPwVo8h+je+4gV938vf0ByCy39HrADL7hn7+ilFm31IA3+G3ky8omG8BKzv5wqMwvqILf4+LQKM5dtkz
# DATA YR0ibTz1gj+E5cp17X0FRNJw8gSrfOEoKsDtQbPSCc8dx6FMfzDI0AwVR6V5DQl6Gd5sxIGxNvksHjAblVp0yLs5aWIZTgWSGmGr
# DATA PnVma6llApOOZKB00DLbVrQ6jKtGl82VyuWRy7qxnMNMzZ0/Vle4oi7QyzDumTup0klNnFwwvIzn+XHKGxDQHHhnmI6qI5htVmoX
# DATA TjHTnU0v5ufCgTiV0k4/6s5km8hA2PGQ/GCQM/diHqu9en5QHMYj2NrhgCo39pHc0Z5eRmeIFTaJKGABKcQjdMFiBirLSNrkwOCb
# DATA N62aq02cfFO7LnzZ2sg7epmzAC7MAtDcsu0H/hfCQXSVg/5Fj/kbDflbjviXPuBLfcwl3qaX3YjmcxncslyKvUjm6Kl4pJjC7SW9
# DATA /L49zoZpn2K5z+smaHQx9mkay4gRR8NwzAmX16KPknMDVDtBXcJSi0YmyX5NHnGl3ntGnC3dEFvGOacqhUfZMcPrZMAHEETcZYfa
# DATA MKAiSBFLr4sDP3j5k1FyKKcjumpzKbBR44iLup/MJmB/MYMqbscDZBWsOwat0HjEuCkYC6KBwHguc4ZAgZxGyXL4lOOYOY6Z45hd
# DATA Isdsw5FmoynPBvbx1Zn4Z7Hwz2ngO5CZA5k5kJkDmTmQmQOZOZCZA5k5kJkDmTmQmQOZOZCZA5k5kJkDmTmQmQOZOZCZA5k5kJkD
# DATA mTmQmQOZOZCZA5k5kJkDmd0YkFmlWQsalbOCzHq9sFd+hkBmuRXnbTlmdcqTcq1frzcPqq3a2/V5BFklqnd6izlZ9ikra/2g2eDP
# DATA VUDG1OcaZSx/bjY9n3K4WisP/Wa5SP+qz77+PAf1opzv9irLoF6V5kIUKgFFoVz51G+UPd8Hgs2r+OWpD7dx8zR8WCMIG52lbwrq
# DATA Czg0vxGAS+ZVK8VWzfPrNUDQ/IAyzq8y+a3WOuV1nWq9vZxWZkHUipgOhBDolxrttZaAzCguGciMImVAZoJjy1pArdprVDbO3/qS
# DATA V1XKjexVVd+/xFdVhcgmr6rUG5f4qqBip6pZvsRX1RlFp1NVveAM3Aoqx12ahspJ72hB5WqVerXZzUPl5hFyS6FykR81ukEGlQu6
# DATA 9ahZNVC5Tr0TdSyoXJXe26xfOlROdhcWZZlBD3NVnkF4enXK2C5NMf/sZ+ahcG9F1JnHYWGR/lZbRn+D/7NxcFioi/9ThTwMN4O8
# DATA lRrr3Jp6epYFOr9AYpv3unwWPJuqZHLhsLjFCtfXX7Wb1IF1806v7ewwj921WKpaDYazsmqNPbcQ5/y06BKtQ8eYc4w5x5hzjDnH
# DATA mHOMOceYc4w5x5hzjDnHmHOMuReMMYe6EE9phj8JocVOFeyOwc7t3f3MzEnG6R7XE+ml+Pwyrn5ktXxp+Ht3TbOPezt/wY+qhrv7
# DATA meLSaeUiiKHKmS9GHI25qxbj8s7n8uruTNae9+yAfiS4O1zKEHjMpZMlHfveor/7Iz942Q8QHR3aXQmgPaP5IgrVxIzlZlmBdhRF
# DATA 3RS8O/0MIHkiQ5Aa7aVedCgdyFhO5YnYF13iE4y55CCjcYpxT5v1E7xYskoWn3Z4QrdbksWHnZ2wcFCIqRDCl5WhfbD7o52Ymkb5
# DATA tXr5FX+3UMamL271WH/aG+7d3Rne3fNrtfJrH956n6okH7HkUJFByvDhfOoNEpqzDm/Xy7s/rNR2aQbWZT2rnUrhw1tl3M2P6WeG
# DATA P6QbF2+6k9UcyXLUgJ2UY62qDpxHexy/HaSeUYP//sU/IWPTO7jy8t6ywtyJX80X4mt+8EpZ5yaHeufz3dInSTyiZxlcKJFWH19e
# DATA 8spePIrTvhJF9QNdmDgtKw4XASD+dASVCcEB4HmGHu7MVZiirhW7drWgxsP1yGTLLkXyDhc4lURRzyro+dfWmYzc8tB4snA+wzhI
# DATA xpA6dKyVM7S4hQ5ZsxV1pTPzLgpcn4cuTZ+in7HiKGE/0mHqh2jARVgG06gPojmlCKcUsV4pwjqm6PQinF7E1noRK3VKL0VH4sFs
# DATA mjUA3rWlNT1lZDeiEjdRxugqdOzFWBEZ94lYMXPK9biU6dbr+03nZS4Yofdy6xW1YK6E61fo0asBlxXppzhZzjwkI+y9o0be05T0
# DATA TTAmStmVTEm/Vl4mpV+1pfQblbKtpe8Hq6X0LYMG0eeI08SEZlVcrfJy+rmbrXyzg1hQy+eY3a2Wtf2xWle/xvGsBaffWecw60vC
# DATA XNDe1wcYKd18EPGuMoqFGYSWQ7fKLypnMiYUJg2cpny5acfHfCbkyum9bDzjoVAmIHety3MFcjGvfYhxk1u8/dbs6uW8VA4+ejTQ
# DATA TqibyL05/1OG98zKZSUdQXoyhQl4dpEI78K/J1I3yljRlrytnGE0Zro0obPs/lwnz2YQhD9ytygBXqrCrD0DyRnW02C4AYs5aAbB
# DATA Kg2avOiMTQVb5H8t54RJBubmDxgJ9QoF+7b0EGRDwE7lGzz74hZ5C8PNS9y85JR5Sc7+dFMTNzU5fcZxrRJ3GONRwXUkkDmDTOXu
# DATA TTMREeABaz6ZtkalF6YscgXBKdYcMyJUBVFOG4biuDRCaFqsYX5yMYdewDYbG/stPFrbABO+5gciPBcJYRauUrRvSgxV6NRMaZjR
# DATA RdmTfjpDNPf5t1l6RGPuiJlelEDpLAoKQiTTIz3QMpCeu4v0iQ503E+myf4kHPNQPY5gSCt533jC0mOSxPywNw0Zq/xeMhFlXTXW
# DATA zcNNBZFsWX6SWjFHLBwad2To2w4VBhnbBFXHJr57rE4dAkUOfbh7wk8TrEQ/tPGi8JCDMMBSa/DtrYt93GWrbm3k541HSYFBCghE
# DATA ODUEYaj4Tw3oucOCcAp/oTWJM2U9YdnmtfdUsbTRZQufwOq1Q6m/a9J0DzvsRwnIrfPJEjMhz41dUFU0FZnMwgdw76s3I1/JbOuD
# DATA 4KuQDZIF/AOAvYg81pI7LNsGo6aASjSSpIB5B+9tMktVfqiAY8qHewdJ3GVJalZpA0BBspQGqISJsUNIrY35pBvvTlk+pedY/43Q
# DATA RJQDXCZlOs5YUM8JVyc9mYVBh244TLrSuFF4fNmUlacPzyW9Hnzquuy0hrWUYcEbz9pkoVjPsf4cN8KwCwvIm3AdlspKYxfDi/mV
# DATA HkjsNOiQpZ1Sm1yXxEdAgyu41xSDiJVEEMrkhdQzxND2ou6O0jqm53uzweBI8VZUTNmNk3JFlXQPc6RCVhaUPuGwnyh1ROogsROU
# DATA injSRzuUAkMfP4+oFcP0+bOnHS3M2dIbq0E70/m5Np23ZYVdszq0ved/PSzsMUYCDbtko0rq+3pa2M1Rk34mJFVPI0hk+/41y+si
# DATA oWJ5heyLZorNK44vRYop9xureaNQeRcaGUFSI1Ixa5KB7Q6NxroTu/s+a5cIV4ymKqxPLJMmeh/9jnvejDPLGb0HJLNHsMuFRkb1
# DATA JrtXZiawaWV3egILL4YU2ZG66XYyWNU8xV6GnYvqy1OLcJmDcS0mBK5YQ3Je0B+HBcYyxOMJanQamWYmCs6hma7KNhsy7Ie4i+zc
# DATA nLeVbG6IFtta6Gxp8xRScmrGouTawF1YZ1uw9Z43Ky/Dmh1GbSV+bVPN/pfjr4//pXjyt8ffM2Xsm+Pvjn/PdDH6dPKfT744/som
# DATA jJ18iSuLgLP/E5ePf0cPf82Isq89+vIVXfyGLn8HMtnx7zy+5w/MOPsHue/ktwpk9hVIavSCL+nf3yqQGcfnK8Tp5O/AQGPe2e+P
# DATA v6cf6P4/OrbZs2LLSiNHw9Pi67xkZcibWAeiOZyoi/PkLaHgpmj1iCO18p9CZZEZ8uI9Sg7YyxNOMq+SRUJE81iLMnt7PhoOZ2bb
# DATA tFlHcdU0syUFc3lEM/GppAsvV9fnb5cdBObuh1FKI1BHBmwupAtGm4l7SfT84VqRhT+mFjiw2UaFd+Fcs3uepXeezQxMDeBFYwjp
# DATA zAZM4Wgf4W+cplDuOVBPJIJi59x/8FO6XzTNC5pTofe7GIgJ2z8HgBd7dHGwwDPbsGautnEWm9110c02TIrjnDlr4KzWgMaanc0I
# DATA eCGcWldoAFzG+L/R8L/d6H+Fg7/Uz4WcsFBn19KCLoNstpBIpptRVqWL0QLjTJaVPaqeqKmvCOip4L39+PGDRwV1sFStDHPJ8J7R
# DATA CdkPvLLDycAIDadERlOaqLLUngedp3rM3RRvZqqCR3kNZbC8AYCUxR1gzjIjIA84G0+iLnwjeaPANgYK3EzRWXgwMEYdZR6wVQAO
# DATA lZiHgpzi+Kf0moxuxk6V9Cjlo5Tqnrbjmzm+meObXSrfbLOxZqOJz1YG8tVa/Gcx+C/M3nfYM4c9c9gzhz1z2DOHPXPYM4c9c9gz
# DATA hz1z2DOHPXPYM4c9c9gzhz1z2DOHPXPYM4c9c9gzhz1z2DOHPXPYM4c9c9gzhz27OdizVq1Vr58Ve1btNXrtZwh7trD+vBH6jDNX
# DATA ZR5TwoS2VavkDov59Uo+16vCcpJsb+YyrtuMgqg3h2+qNoNAUF3z+KaaZLEVD3m3xEPYV1k8qvOH1ipZNGrz2LplvLC6xQvzW03D
# DATA oMoR0v6q1m36jepizWnWqOo0+1LnrOSF9XarEy7lp61LXkVIaZeUvIpF89o4efTQhSWvKoyvS0peVT29VfLooXMlr1qp3IhGUq02
# DATA L6+RVOv+ORpJtVk+dyOxk3fhjSSXvK0bCZJ33kZiJ+/CG0kueVs3EiTvvI0k8Js3opEE1drlNRKKxTkaSdCon7uR2Mm78EaSS97W
# DATA jQTJO28jsZN34Y0kl7ytGwmSd7ZGYgNby02vFgQHtXq/2qodFGv1YdFv1b1a/aB6GkB1dSM4Cw2TLV1Dw2Sj2aJhVtv1SjM4Cw2z
# DATA HIU936JhVutRs2ZomO1Op9vtWDRMP5CfL5eGqTbzyuzOcvaoZTfDx+QJO5notlOtxWvsS7ZN5ELF/HXxnvmtCotLZk1eMis1sVVG
# DATA Fs1yoaoF87Uh13n1LP+YngUu32yY3U2zyf1JOMyt0Z2WXPXMkuX5xRv0Sv1Cni/enXkRV+2QlBf5UkTiClgIBEsNi6hPVe3yywWt
# DATA VgsemO3gnewxWpIqdhsu+J4Xtwut5H46WqejdTpap6N1Olqno3U6WqejdTpap6N1Olqno3U6WucF0DoX0Zz7cVsBFLE6B9NTwTE1
# DATA g4qu3PbLtWbQqN/JzVnUY3x4GI9pxCEZ5rMxrrzs48lK7Y5iY76hjrFDP2A07Q+ODOeKEYkUE6pXb2J//06FsYhvxa8LUvFdnDOX
# DATA U8rjwSz1INjsqRfxsypKq56/51WCH5q3ZUI7Mi+lPDiIGNW5Q3H4Edb4d5eFZLMMrXOmThDGCcLkBGEWDx07dRinDnN2dZiVSsqX
# DATA qRqjO2vIQUh7QXGxkgM22vDOG0tC5ubomF0F0FCGSgZ9yEDGKhx89RSQoH4y182nOWQb3AhLQYK+xRHkm8r6ToMTXE0TNMM5WILq
# DATA M8JmwZIxBkWdBG/nb+LXTwMiWsGZpNjXTGqC09NS2SIZYm2gB4BXVEyCnfdOj69+zkTWXLBiulmmbxhTbQdxO4VQIiRHMruFuq5x
# DATA HJ1WXbJAMvBkdslEvXFazOtrYr0S8me6AD1l4vFQFfIzD/1bRvozFmJkej/0TFTHhOXBzaNr5HVgG3CRhkOeA/DyDAvCqLlmhyZV
# DATA rBbNUBPsjaTpTcE77FPlI+Nwsh9Zoanc7fWor23PJvBt4DmaXE0iKDTFUy3wo/zVMvNIWZablZioSh2Jgcw6mHY9K3n3kyG7xajr
# DATA KyixnlHX6D9loktqMteVJ8KJ0kXKbJkMMjukeM0m7FtV4kMbUAOfN6UYxzxxE4EVEwFn878QNv+2pJObohRp75RYjzx5K+YRU9QS
# DATA eT0aInEjVu2htjWM1rJPrk9e8tlSVztNXXpuj8dlgE8WBTQvGn6yTId0KQAlV3Z6S4xU5GWAvzdhz2sTYekdrOq59o7XxbQ2hsaW
# DATA ct+K/Me4ypgFBwESEY3PcCplrszNTXCYj7Jpt8Yrvv34vXcL3v1HjwpqHJb2wsOC0nIHxFLmRSK0OIZKaKiVVFmpkUrByH7GaTZv
# DATA 0GA7buDxFMP2GqLiI+kMZMPbeljkPSsSqhLrFN2DEuhIyaNy7DhBlLBuBJpfNOpAEXQUUfyUHmuBai9V175eZhN51rwq61o0Z74D
# DATA OSXqWnBWrGkdbQVTZINbHTCMxJ8hMFKY/aJ9zwb05EhJYqpYlrwHmlODmPPqmO7IQq8XxoPZZB3N8qEEg4WrVTzLF8gCt/trZ4M7
# DATA G3ypDa4qifPEO098zrpbabzfHP12rtMYqTOcc+iJp9B44MVXE6fYuJfwIJkXH9cu9Hn62WwMnGDJ+xn2iB8ZRAvd0Z11ICIzxFhs
# DATA pI2Nv52JxmzvbCzknukWSPPE17uvasPvEY55c8OGfkWqANgy41B9wau3jZU4ld57OsFHEebGqzrirCd7Y5LQGEwNu7/0hp/KmN4D
# DATA tXnFLR/AZEMqRYubxaZx622887Z+vwxG89FQhqoy4IzFw2/q3v2x2pzINbjgYVjpUd+fUJkx9pOq2rTLd6oxouDJYFzQUtvg3AFT
# DATA nPYl3K6K1op4vBeOqE51bVvQROZeJoE/97tEwTbdjP1FJTqJIN7Niwfa8jo9Ij+LJ9MZFNVZStyKgypgNvO4trKkPPcpk2RgIvOT
# DATA MSuqmBuokkdTVkkf8+BJGTQY6KqeWvG5rQrqtqp0K7j067Hfj7Sdl+W9mHxhd0iDvp7lZGwfrSSuSO1pP5kNutwuxZwdwfLDxnNM
# DATA rURdXQq45LF9SRbwIDkachBkn4NnHUIc3pKhB4v+k6TNA6eSmJ+NmIWoQloHBB8lh0qvXJvO4bSvo//BhOXsqd57LG4izm5eb9F+
# DATA Y3Y6kzVOwYTa24xeijo7vgc/MCM1s3GBhAJkUd/OEyOQ6kdwsNNwHo30vV3FeszWBtcl5j1xRav0hCKeD7+6ce8rzzoiptczMq5C
# DATA PxqMVX8mC55WX8Qy+DRQJjmowjgKn6CEpcdE3cOaZTca4gX2DEuBFSgUmQ8yFh6twJ6aKTvGBp+b9U/Uz3i4IUP8+bLtP//8o88/
# DATA HN166QfP+3+U9dHgY3QY8WgGqOr46MLfgbXLeq32A7VuPPevXw6Cyg/K2X8/KPt+o1z/gVe+igyYoc3R63/wYv73l3/5lw9nQojo
# DATA UAcSd3mcQaW4lfJe5CJjP7IK4t1/9x3qNXiZk9p3MujyEj49UKKwXhKpFLJt9/mwjf7+CdmH+nOSvsSjFzr9Qdz21OUH9FXfMjEP
# DATA prO28s/oKziSheFAf5+R6fLSSx88vPfgwRsPsYH61q1bL/EZm5fUBsue7KtmZ9MOTSa70Su99NYu72bEyZBbYPDdpl7xNqi+tzuD
# DATA mGYwt+68JFute2kJ+QA336OjUWcHDxW8WzRfb96ydqDeYqdQEaEXs9y6tbur/Uul6Gk83fF377w0v+8zHzU+R/axeojeQL3j4Yjf
# DATA nAUUdZBbBe/nKjLL3/1R4SXP8z6byimSV3ze7lAYhk9fn/Ww99GvV5u1whOyMh/F+6Nw8MqtR++89TfvvPvurUI67cbJKz+/Rddp
# DATA eLhVuDWOx/hHff/o812VPWpjajSZ0NDzy1/qjaopB2hf4MVy2fi6OktkD/Fe7rSWfr6LsWCaqGMVKv91NPjB17igjvglOBiF1/+F
# DATA HB4qxemjsBe9Q3bRPg4p4PYS8us+VrJ3cefcNe9Vr7zs8l0+bbM0DfqKiushDJkdFd/5N9L92amt+aC8z19CJX7pJZpCw035MdON
# DATA duJROqZR+GMpdJ78776CIkYW8Ao6LsEG4A8ltiZSTKF2bhVv7eKHQTTakQcpIYFfwTU8OYlK2E/A24h3Jrd+fq/4P4bFX5SLrY9L
# DATA t1/5D8WPXr6VfyH+m4SYyv0MCXsDxb9z653RAU77WD0JP3Nrl59RA/Eet/RcYnZ1IuQWriw7VPOnH+OkLsW05v3Iw4Ze9c/6OHC4
# DATA XvS0Q7ZuKhNJFQPYm5MuegP0RyXe/bCj3omq8zH2V+/s7ubyNKWYTsNRB1WRHy94OD1gslNd3aVq5/kb5Y6a6iqMaTRRsdPX93Q8
# DATA f17+SH7QN2LPt9zEhxJvvdOlYrmlHo9GB/EkGQ3V3nD7PprO9eJ9uvezz3flyhujAzkSZCd1vhKExR7VgI8+q9c+p5tNLHZ1pbGy
# DATA xnr5XPZYv+yqxnOeTMJpaDngwl8xWZdOIx7ZOZC9YrEY+f4Cjt5yJG+RnYenJRi+MJm/8LRcnru0d0vtWZFr2fuWJ+uno3Q2xnBF
# DATA swsrmipR+I9Pe35MKZOegncM7tBrCp6/O5+Y5a3144+sZvvRj+hJnFo9LWY6w+3qQ89ZMeMsL9HwGI266gCqaa+z4Q4KGbeUaLJB
# DATA 3Ruf80PZYx2CsoefRslXgvoGzfcNKxrLmvBfYW0Jjg1vqDheP046T3C6Bv9Q5aMHJ0c8fSrIfLnD9REnGVBw6JQFpkemf0kFiR1Y
# DATA 1PcqWh5sGcxpmd6nFonuCP0MLik984cPmiVDMV1M+yH2X0lzNb3fHkV2FPFFcWQp06X0OILtEk6OfszCgsnkiIXt4qd7t+jFo7Az
# DATA w4FyM5Kj86apalffnGUgldrHyorhXtXcsuvd9m7ZNc08on3mCbqTJC2BELajwyngyk8+/uDhT95/9z95v5Rv9x++ce+x/vLG/3D/
# DATA 3YJXToD0MGFy6ujnXpdDy15B3dOhRJ6aWxQO87VRrqmBEu2w9AkV3I6qMi9z08xeMrUTzhmteGp7lpVYogLb+XnuNvx3q8u1BN2l
# DATA PIVPRXHv4qPJ9VKW63s47AXrsoS/ajQg9aOnhcWgi0VVJTh03V+9gqfNN36bMafl5TTNLnYnyXjvHiyuZeGmeomG7NO9UULvOSxi
# DATA 5hsDJJNKKFRyRZTcLe7RTEHuLg0QsaQqgie1zatD0a0G32Gm6AEfP+OLMrDzwX5UgLNgOptEH8sWyr3Hk5k6eK0/ivW5Vy0XZN2U
# DATA r+/mC9JqMapQtREFP9V4J3/7ZsOVDnOuB1zZQjfrJtkS82L2iU3tXlLsC2XRz9dHq/qxUSaZHk6nYadvx/WjxVJb9t+mee6vzXR1
# DATA Mi9vYG+e3x92/3/23n25revMF+y/+RTbjk9vQMKFN8kyFNhNS0zMtixxSMpOmmJQILFJIgYBBBuQxKbZ5UunkzNJJZOu1NRUV3X3
# DATA SZ15AFmxYsWxnVeQXmGeZL7buq8NgEqc7pnTOactYu+1131967v+vrOlyhXmDIiHRr6zPy7JL+GTGxeYW0vI5E4F00twAKYR/fYQ
# DATA XT56HnmAbuuJDbsxZYlGJ7w+cI0dZO7yJDxNTevrm+vv3r5769bMlYMvQUqKfWnW64paru8ggENZJAC8iUqyjUkoQsqtJOza2uiI
# DATA tPqb9EaWjothLF+rLe9BBqgK0w1jUr4X1sYo+oZY+OgXUAx5MfmQ/sFPc+mEQ7ApbqNkhBksV5P+VBL+RQKGcLMPMQ1nsk7/IBCr
# DATA ruhbcuPXb76ZkNiZU2pQIbW2wrqW3MFLu51Q6p4EvZf6qKU8SOB+ag+BqfEYkW1S7q+jFJbeHqAft9mRB1qHvk/PD7ujk6yT4hrB
# DATA Rmu1kB1oAf/WTNJWC1es1Uq507x8/0lViSOMYj/Jvgm133z6v5XFK6tXff3f4uLS6n/p//4S//vWS/VJPqrvd/t1YB2S4en4eNBf
# DATA WXj55ZcJuIPz1aLxhQ1jaGNAiy+aKwbDTCW9VQ5cW4qNSkja6vWALEzRCqKZ4uqq+oU+Terv43aOukH1s4v4YCNLCfji+kS2IOqf
# DATA x5Nxt6d/kQyhf+W9Yi0kzIdWSLZHtj7S10+Oj0ecDE8/gPPmKC+p95NRDzrPRFQNAZ6RHAg0huwoCQvyE552vj3NRSo3BMz3mk3r
# DATA kLsG8SfZP6Ul0gtDTDtaVEbZDzMxBeLcsACa07qpdu8Oj0btTvYuAh+ohsO+6CsKpolvLnQoK4GYlBvNEVPayEBUMfmUYHxwSdV3
# DATA fPlbihsSeKiEpbwhIRQdRFNyqErLqj4WMoakNhUNADr8NFmS4TbGGBgzVrIUVa0kXX5V6+at/PQE/WVKFl9Jw0yf/euzJ8mzz589
# DATA evbHZ0+ff/T8Z88ew99Pnn2ZPP9H+OP3z/6QPP/JsyfPP4RnnyfPP3r29NmXUOTrZ3+A4vjio2dfPP/k+S/gFX39B/zZSFCOQM6e
# DATA eyDXo3SH4x5rJ8jUl/hHLjwgybOtgc35kem0qfQlh0U6kQxYD57nzuRkmKt3WR/tnK12ftDtMn+CLmd41zaXlbDGOplOhYRjQncS
# DATA gffkfSQfQy3l1oyYC6wF9L7pjCjCP3giJjYCoiV2y11wNM0/QAmySdJjkeiJNR0cww4oiRCK3ewPSmXeFuViORVnMfr6sDdBJJqg
# DATA GXRT9lsxpQZoXqBEZAq0itfZ1vlAGZrQl4C5AAnNHYkW+VuHHUuid+ZTxPqtm7ZYf3Nja/3Gzp2t77tdDsRsZxx2a+53UR5cvqU0
# DATA 8ZFvg294sHjyarSBc5qUcrB2kz6dQXopB5xty6Kg0mpx1E4JIhuqoFYKFN6lNxpGebbn/KrunS1Wri6dW+/Lb9yrlS/Lg72z5crV
# DATA FZSD7KYtsvA/n30Bx/93cMg/RgLxGZz4L4EEfJU8+5QowbM/Akn4Gl5+DQWRGjyqwDN48iE8e5Q8e4olPoG/n2o1NpFCVhT2EA6l
# DATA pCYBLirtEdnC60OdXlSZWVMpIp2nu5SKd1P0GM0b9TrSHplXXQEe9Xp72K1DW+lefJ4XrywG0/B/PPsMSR9QuUdI/IAg8vBgpDAn
# DATA RDJh/E/xHRLEn9JkfInzBT+fffXsKyCJT7SuG8RU0gM72tJK6uizl5JvN0UHTcXL+Ht51vpgb57i6jzFhrH9x9jNR/N235B4vgue
# DATA //L5x0jW9eKJjsDSYJP2hTXY1FFbvzcmjB76NxDOYZz8QjaBY/HRa+idHqfK3WuNPbs6NVunLMDbutrYUr7wQv7eEu0V1o9/JHd/
# DATA UN+7XC7BYaybs1dr/UMVnl4q199IRdkbqMe5QnTj6yOo0xEpk2F2z9IaCva1WnrOHsDmFX2yu7yndhLMWnnG0P3xNpyjzZuHIj+q
# DATA Zu8k9B0e5ue/evZlxVAAddrp5D+Cwo+wIigGlOHZY6QBQh+gcjXXf3j+c9hhX+P2xJ0Lv39pzSoDGcZOMo91aQ9Pshq3PYX4Zbcv
# DATA G3X6JMw4CzQhf4CjBUue0KA+F2YHevz858Dl2D0WRZQYGhDZ0KZ2/DZG5nhYF6N0Fzr6elmnD1eGglSXVYAzKDGVxl9kz4IieBhp
# DATA Y8oK4FeawOJehm2Jz8n8AcXo32YzpNCH6qUUzsNL6Tc8jOefRFbtq+efwJzQNsZr6TPaWz/ncxu/v+h2uu68g20ME/aEJxKrDrbs
# DATA 858nXAIf6p0gy03djq02SKml8eD9rO+ub7EBG8jFvdr030AV7Cp9lp57/glSdhjZ2uZG1RzGOTaEjKiUrm1utjbvbO00VxaXFu/1
# DATA t9bfub323tq7663Ntdvrt1p3t241JY0NcccP2vezxgriPvRT5xSm5kvoTGvnztvrt8lYQYNgVnzj9s761u21W62/fW+ntb1+Y2t9
# DATA h4qI/Fujoq3j7GFpBbl3t/57/Z2tu9s7rc2tO9/7fnPpXv+dta2/e3PtduvW+nfXbny/dWvj9tut9dtrb95av9kkrFky1PBqoeTq
# DATA c2GxFSJdvWiQUb4RaFvFoNHljSpD4Srg19UrV1auBEv070w7DbHhrfn8Z7zDYAdDXfiSv3cXxTSges8OwaTOm2cUwhHu6s2EzOLy
# DATA FG4QdhReiNBlZBK+gI3zFfT7CdKcL5//UphBefNI6VoijJ/01zLxlYyFvuGyGmfnobFcF57mIkCrsbvn8Odo+o6bvcmEfaDh6aYZ
# DATA sk33duGrPQKzo+8KSb5ya22Jsa1k2daGWTbKQca5n41GXZDp09ToQhhFklQfynI7QM/i7gEHFhB+hfaZVTQ02c/QgZi1IMSkoDq4
# DATA 6c8aOr2GM3eb23kHrWiaIeUK8EaGb1JX4pF+k3ZN/3gpLBvcXJ8TkYV7CXYO0JwnvOV/9ezXRFnxEdJaJMWfoSoCjgIwIFhpVZV+
# DATA /guHVDvXMS0C94Geyvzl4TzIiLezMZrQ88hk5LyXZCfKYVIVhvdyQkzjV8TX/B47h9yDd6l8JQPCf+C3+AEgm4nnCA488BdwweFH
# DATA UB3eVjhhT8ySxOdd3DqK+zbPzMtV8AX05Rd8b0gngmHxDewvgLDiqhNl3DlLgaDWR41XF1F3dUGgY4EQrzd1U2sUS3G6sZveXNtZ
# DATA e3Ntex1vo3SvXFPf2kaZ0tvZKensKkmgffTa09ZVWXH1KnrRwlrhNv0DrRySbiKGT5gBQR4NHxpemhcUOEsgnZ8nTscNbyX9UH9q
# DATA cVkLHiRFWgQSaQmuP9EU55jiE+13RSvinQJ6LFXwEwzEyezTsMXuJFCum9OEoHbO82pgm5MxSitjM1rasuK2bsPwrOOLY2GFEnDT
# DATA ZNnHUZWs8vOf2XKty0iegYGVprfwxBQOiYyHvS7B/8Ds059qaTgAC59Qh1XvuWdr/JG6mMqeGpM+YzXmeawxNG6iKq7kTxv5dKXl
# DATA Wo9FbJT/VH/cS0vsENxvdriw+kdpAlRV1nDgOQ0m3dhc4wpQEP1ub7Df7m1s3r+qHnq9hsHpPQyfqxkT7l4/Vl0KJ152OEKVS0Cv
# DATA KBkxKUG5TNOhtpetWCYBBovUJn1gukuXVEVsG0AfL7zS5PyQwpiK27RLaiJFQrEyyJzi+GVFRPIjVoyBnPAFKc2fRq8HesG3wHXF
# DATA Rz0mEvtzEu9sCpGwfuKJpVWzLgTn2KsZiV0SMgMvfkNjB2EqfoX8a9HtUEDdrHtAdcumtNLtFya0bmehHBfQ0/YEZUHr4qolz37N
# DATA N+9j6vpP6cXvZayfy6r+nlaC5JcbKGHocd1e33nvztbbHr8Um2KVrmMg45XfOTlXlqR4GX1nmXE8YBa6Zd94HmMvTHFO11XQkuFZ
# DATA QoMJRmSVgy+YQS/8iPxjGwuB19DZuUO9tVYwwmqHXq1UmklfSAdk7f85ITmcxdMn2pBru346KhstRREn9SHJvE+Tt9e/33x37dbd
# DATA daUngQeepw5JAjr/tS0UsL4SY+gpvy4KBlFnI6hhyjCiPf+KjGyfEbP1NWslPiJB3RKuRDfL2hwUvH6fziGUkKurGg2TO8dtzJVX
# DATA TE+nTrAnpsKf/7uIfaQt5am11oueegOAr3+sBW/lUQ89sw2nKqbCGFQXpvpFO97bIny7ru2WJItMLk7j50TifqJ0RAEdY3qMY/qa
# DATA hw6D+mVEqjXHFi1lrfy4vXzlqj2aTvcIoxmbykOgJkXKxsvWsguTJSwd7cftgHjIDo4n/ffxkBEb3Wuf7HfaDWXRo1wMVtxBuZLs
# DATA p74+nXtU4xjlEtXnjEveH2cP+S9tq+FI1BYOBK5U47krwvtgMA69esVq1uNkJUzyhsy3ks4WnZpxJGgPpjt6iCZr/AB+4g02NJbE
# DATA 7bfWYOa2776zbaguahmHjpV7jggR1qBxzWXTGermXAoQ2jTGSE7WE9roj/mM8oaCg6AvazbF4nDr9jgwGoJ9iJ3tU76cJkl6mXt4
# DATA mRz+vV6qNblPaAQtXhoz7xW+Rfpo7E45Om72MpGDuGKktHwxGjwgVjDou+3FUGa1CTlC21x3oakE1qFdPSTf13KSlLzVKaP73uBB
# DATA saFEmQGIjcduRzmawpVTROpri4eh60LUxs9/jDfIJ0C1vrTILSVlbNIM1mN2CLICx7aieiHbGp4GxAI3uLJzRMfyL34vhUPjXqKi
# DATA f9ouLFKvWKOjaSQGW41NUQUBvYL73niL1zgOu4ZuF+IlPM78h8rVO9dPhLdxCmpuRW9ZUjvxrrW5Du4HdTFVCjBy+VBG1p5TCTkf
# DATA oErLP9F3++/3MVpfw77KF6kXXCTj/nbT32LW9iJVu1oMdwXwkVoBvst9pQlNmrrp+HyF81iOTw+NTGL08ROSDa2hFA//NsGd4Cvp
# DATA AM9D6i63uh9SlRy+irkjRqUuE8wuUW9Ea6B4GqpoVy0vIcyle+VyvEpruN4OKRt5LfolXQVKUYA92LVDRmTacJ8ddqFnI3Lhlar3
# DATA OPoTWyWyr9w1TPCcdEnGIN1yVkJ/U7Qrp3xrkcR+95BZAmsi5vnSnw3UcexKFpGUDXGUloaEEG5kl5OO8Oi5PI0h66R7DnVVH/A+
# DATA ws1BqqCtAecP9HkId9gUx0tboDqSD7y9O9+B+r/lQhWS/I9AuX4LTDGIys//yVAxVlUCMSdZGbgzEEeRNQ3oONFATSGZdXZFrKFz
# DATA C7omEKH2dFG6QWQ2SW/v54Me5lOzJki+1PXW8cHCXJcEcOSD3n3KFJS3RlmvPe7ez1rjgR0nhYyAU5ZMqmGolcPSVzW3MoWf/5kw
# DATA xMYBkJn4x2hhpZklRQZa70kYf/ZbvHdYanlE8/3YMiOqwapDQ8QqvA5nd5iurl9C3SCtk4z/EZLT4g67bLo7VwuyA/rZZDxqI5AE
# DATA 7wSlkQC+VmPJIIoQzr+xzSCa4FEfQ3w5j1KvfZqN8gQzuSbtwzHimA/6lECW/ESvC1gLB6Ez2opuSFtqYg42hr6pG1N9Vzttn/Ts
# DATA q9S84OccFlIt/K7wPbzeCzexQdapJ1qv7h+EwiWO+J5G9avSmnsurYUwYqC1s0iXSCs0o/bAQ1BWn0JBoKNe+DbQp2tu/DaNy8ij
# DATA eODOUoWelDaSs3OjCVE2hzvb00wObi/IO9WfWXldyNk+Io72KZ1O5Gq1m7vS+RG3gcfkx+Io8iWqGR5rI48YKB4X0Fu2tLH4/hnp
# DATA 3FhtSbT4iaOIcD1hzGLF7KICWqROXiBHClcWF1Gsy5PLTbs5FxzJQe632BVOnUy+lQiqLeMyCdBQt18lZ1c9vYLtBfL8fQZRGvQ6
# DATA GrWJttOCf6fOcsKOCinI1JPa4R9Rofz8Y9WBaiBbcvS94idUq+JCbc6vzCgVUpMXYTd3Uz3naE8zlFNGxa05pZDXRN7QNOZ6RRjU
# DATA Ac2PkH/Eysr8s+FcO8VzoVQNFi1VPJHXA9O09qIvJD/MOeFjm20ySkJHuRZyWo05ohPVNtbsNvmbEIyFw+YVK0tnOGoUTpn2UlZI
# DATA 1PpsuS37g1Dlo9yM/TIu9qoSJKlwS/zGn6+LCMHhIOeQfN211D0n7QblX4K7gXC8s5IK0rACOXsGa0BMSFp9rNYOVf8oDtnWpjO6
# DATA wQ6FmaskLQRTUOqdc5oULFagk/o1jPhTMn2w0eiRclNNQvbpcaiNUglB3c2rD/ccQgBFfbKVVm0XDOAvlATs02G+jW4d93V885gy
# DATA NFPqaIddjipTNs3wLTFYdZiDJVWsD32SMdA2w2hPTmydkD2TRFqtrrnGeFVwFumcv8fi84MAh22YuWNgNU09didH3ZM2+VAXM1hW
# DATA 96S4JyGqSsSSOH3/vsCsI7Zhu59MRDmjrlsiuq6XgCLodp85d4+/3G58FB9GfmYPrjhiCredG7kk/xjZ6yWHR47rnu9Z0UPWCdEA
# DATA ACvkf+c2xLpp077Sgt++c3O9tb2ztrOu42E21rfpxAoRJXggvGGlM2ZcpGQvIq4zlofzNrmpgFOjJQ4onzKH0n5w7NPaRuWbL604
# DATA MQmXOenmCFbtRoWxqi+PGxjley2QeHRDYpVwIj17jPRKgcLoaDzbDhJOHav1o4Nv0gz8dbI4ePXVV41ErGfZDhDfyhhFQpCDs/vd
# DATA wSRPNt5Z++56JZnknBgB/QEfZFa66P5YdH9wWIaIhmnVyEh3yY8mg3E7+SFsCbzYaSEfUFz4KIOpnWQUfd4l1CLM3tURKZbCMiZD
# DATA E24uwYhMAireySN3wj33jCr5zC1pawfdySRJen4JUF2k9BUspvSsaIGoXCWQ2bQPba/dbzGwJOqVW8LNl3hoFZ5ljPk/OO5SGnjL
# DATA lVMwR4QgdJq4pZXiQH5YKsoWV0kvbLUCSw8m14TyoNIhr3AMcRdYpOZBF3HaaE0ftEcdo09A22+xSpjV6hRsIsOZVi5gPP6ZXDBs
# DATA hc8f2DrKkWKPlJE3IS7tCQifn7BnjKclIj8Rox7/RYFPoWfxlclWSFgOhFwMKQ7oMCd7RiKcf4CwWB/ceyUCDWd7zzvOJaxaxH49
# DATA ffY5W7FRCQUcNRmSPolMhQgsKHhTBElsaPc5MJnyveulkoeFo5f37vhjXuqXS2807tX4z/LZUoWD/fjreQat3D/ZGekjMl/Eh8pm
# DATA pnB8am+1zEDd7RaMNfhC/A3dKyKcFP+7F5wdv5ryvAZFNvPYM+U6/Ua4b8EuIac1NuCLx0wCNBe43RJ6NIAcPywRKJjjll6DKwnj
# DATA oHYX95JLyWp5t7HqsWlYcTAreCb4zdTx/Ua8IlDMfkRbWJZb4o30yFBv9Blrk2Tg6PsxzQJ5nfX2SCl+pykGbKkf82FyvJA/E8X+
# DATA Uw5IZ42v2lkGCzp3j4/9RgrDFdjyPnC3YeQblWXHLyrP1+wvKkELxprk71OrkOWzQrkH7B4KJXPqFGwieOe6dvZP/VbEWXLKCTBB
# DATA wa7NHeH3jD+EdtV0uuG1T4Y/mBqnkJZc/U/9g+vPnJmUCwzS7muwFH5VPjomL6i1GPO3Jd9qtyOcBvVMz4BVKByS5Ycc7NJYSxfw
# DATA S3G8GzhW+59Ih/gRx2Z69Ckw4DzR8YQ+5eLcCthfStDhHD98ss3sFUIVu4fHecm2b+HE2GkNeCIuqBk08u42mtRuX82Wf1rsd7pS
# DATA eK57WTDLwXz+G8wPT4H2fv0DBRZ+GkRyfE0k6RP678fPHguPc9G5HA7Jq2KXk52Ib3qzaXpOjnuBzVt2hBPJjvuPKzTbT37rjW3t
# DATA uMLdJt8Ec/M/YEifUnDlo+e/eP7fhXir+VEhDVGt2x85rgUqEK4BXac/ph37CdT0JGSjvtAxLwLw0iyIGhMX+81NCRi0wGWFUVhZ
# DATA VvpnrorUzquLr11Vs3JwzPuG2mH/Ora73SNktXvktUJwqnvhrPyzM+KCTRHVZj+lm4+cEemBNYYivb24WExRzmvdd6EQJd6RTlxd
# DATA 1HVjLwpLwMpI0twv25RPXNJm6Cz/1YrS9VlsNS9fyT77MNBjBqRLqTK1bktlBpCx83Nn+NSxSiAd5dk6OvluEppkuayt/8SfISuG
# DATA TtM1BD16PzvNS7uXpB5pYs/+pJY9HKMqeD77svLls9XvnvVCC9JYeyNwN5vbuD7HxRGqjuOBdrqnSu99xqYRckNl6x96hLEyvxHx
# DATA dQs6rz2UFcnHVO80EY79Oa0BHUjN3KhUTRx24wvZuEP5r3LsbtGuRq5/rTkXXJo/VSiljEHtzqryV2Y+nYqz0nKKBz6P2LjdzwX+
# DATA fBHLDy2oBtsttPESVkt0kae4wOjO0irZVl/bwcV4xvBgnZU02hzbUyu+893Tx42Wv9mTYE4A8FAY1GJ8wIvmy/E4+6bOBdAPccVE
# DATA 7LlaJ8uG+IcoqixPQcNQ4c2eVhSVl2hx1A6/1AweFrniFPgH/FI5yX9FZjW83AmZIsFYKZiz36IzDoWLmhDx55+oq93GSLCYwYgT
# DATA TJxrU4e/qWZl1xzwPRq7Aa2IHy0pHgTFuAEoNqvypTZLFN32DrtdtFeyw8OMFITQ+ZLSHM4iV/OMSFc8bUzF+h788Xs1HuLztA9r
# DATA 4eob2eJR0XAJtBrXVnePB8jPnTjrMASJCwUxSE69ONZSJHrfJehS3EMEcKaTi3DvugNjtanJWqBRM+NQ2tTewFVMRZjGg02bTRJR
# DATA Con3BcQOUpF8yREpuNlMtJNEqknITQzUw4IRDs+dIlju/or6Uo0y2P9dZEBx83orKtkzVESpLMbf0GLsLu7VRhqtiJ5UlzR+UUOV
# DATA sZfDaovQkODX+GjEQOLq7x8JHHqnS49hTTEZAGKCA4/ykBzl2p0OPQGGLDvsvp9GrZPP/r3w5OJh/ynsfmRMf0KxWrA+X3AUqNJQ
# DATA JXyCnuJBoSNCAWhYjsC0PiQPyl/YMtMn1sLIOuzKBGIkF/3lF6gNB8NSuj/p9jCRBhkRLJvPznE3FxKCOCFoQhgQXB26OFFyAO3i
# DATA ga9Hw0GPTdx4YypewapvhPlQsz7uDwYmFhsU5hXoQ48QgrOHwTtQYZ8SH+j4MYQrhguxFo7QhvjHcZ5duhQLePS5L5OAAu9QS1xq
# DATA iPCmQQlT1O+nr7yiYpP1FrVvmRjVte8Pre3ATllmKbuLYcUkye/F+iypQKAsw1zZ9YiTKX/mxs2SYpxvCksdzmyB6l3suwU3oN7i
# DATA k8NOh6HyinIVXr1RwlA8UVPWMrwjnML/yW4IvXaFc65NjiOijqrkxu3tnbXbN9ZbO9/fXMdlRWoGJ4QIGeP0Dhhs/+A460x62Sg9
# DATA 97WG/L/S/mDQm7H1hAozJ+zMp6LPzWZSVIWmQeWCDlgzD/MhulFsCX5Zh5BPIbelNn7ZuWxlnlCP8Ge8djWTY2JrH7EB73PCqXsC
# DATA bOlTCQ92vKemX74Ma0vH4nKSXg9tI6HW1QkeZTOZdqZ9XGxG1f7r2hrsumiF9KBhZb4hnjJCXbw93NNXtrOJjf7M4i/xC0dbhg/m
# DATA VpXNZjy/jjGeT+KYNGRm/kJi9Gcw11NI9yzyP4OQsyh20GuzLOa0OJU0wIzq72yCTnli5UXsDL1EQDhxtmX6HD12JBYFZmhFUYS2
# DATA eWPa/S2uTQS44rra4F+KVEzGwa8U14OWPwbmu+CO93b9mTuNjYToTezyP3cDKVzhmKRcG8tUx08hoWsqB47QvNdkbXglsXWjzV0S
# DATA 5ln1V97TL40KsWkXsDJPRfhuyweZ4O0QXT0wPNpf7mCxu1BKeIPCgptM6BnpxOg7C+ryj3zBF5uau/fkTtP7meZ3ivq9dl7Vf6+e
# DATA V1f1jxV4ce219v6e80T9vcR+crqxOJlhVI+pMJ9hYMSj5GL3wxMi/4/YMeIniIeiXAEMnvrPgwiJ3YIFQEbYDMsOnTjTnhKNZAmj
# DATA d7T6v+H7jRIvwZ6bonGSPehmetEBnegEpf+Gj1mzRoopo8riDFHo4NVQehYV7QtPeFTYLTm1WEr+rLh39bbxvIoehXPlizVTi0+a
# DATA cAWlqyFR6GcQ1FFoCbGAeEnQjPni226bjP547XyH/7h6/nfioH9PxTZTt1DI9QDAdTKeUJ8dCWdVYVl+wLQf9RUP9ip4it9y/GvQ
# DATA vIlpDWCVTcc9SCT3SnfAjr7GG0XrM8gRLGbIacB9ALLzp3Q9qOuDzpXoXw0mdbVqB/iEUEKFK2y6j74ydm6lPKKQdic+CCDMDc7H
# DATA fUkzEnMYREdCsyXxl+ftRMAkFMGp3+U+5NqcnniFkTJ/ROcdtLIVXrlxLXZocsROzgoHKlkleSh7RZ8EvtKusUHPyEEAUClKbK8V
# DATA V5ld+DICwDrPBH3NATTk1CXM0he2ZnuK2dp2Ut+9xB0zVBd4hktmsEJ1ya4Uhl9afutB9JHOvlpsSDDxEyEGEJ4IqWJGAI6LDaT8
# DATA GTzLCHs6iIukmPnZ9o+Tqu7g30regMd8D09ZAPEXe4zFDZFwghAJol4HdJ90x0VHUswfLRdkaPopftEjMU+sBdXhRVkog3MkcC3Y
# DATA QI2542bjW4ct1UG0ZhjkwZ2yLP30wFj6+ef8pGmWef+xpl4MNVe4OxxUHeOWThPlOqTPtqEX+o/bGXhC13FTwmwuj0TpaHMV88qb
# DATA zeF/iO2TXWpjepNbOEeeDpTu9aTdBw68k6Daw8obJ0773Ai6LmIyc/xXuZHbruExzn1Oj8ELIZOrXSO/gIHA5O0XcWKzGG1+dBEM
# DATA 87/gyRWNuwIsE6bbtcWaC0rtzgJbq0VE2fX8MXnZMoYaexpPIZnTZ41PlZZPsILQGc9iTGLce5CD23a5893MvCvZcbbdcxhfVcsF
# DATA vNMRKJkc7AUXAoU4X4M3e5/EOhGzMfOyOToi/GzvGzJwRADzge7QWTqPUT7lAKAw4TOsPmthIFeLyZMK5CpJsAsSqwuF3rtIY/yP
# DATA AzPWN/Dh2IY+EKo9Fz9FDoMftcc8N/eGA/ClGhNjWgSRFB55LjOLg1WlDN+9Z8CTFK8+f9BmEE2nQ+hoViIxmz4AlY8QZIY+CyXI
# DATA Ah34JjscBJnOQToDRCKQqFzOxKWjwaAjw516PNWy2q7He0XMVbgR5wsd/V81bLR4z3DYqCi327QfehlaigcP+piysd8e5seDcWj8
# DATA tjGf0/uD3uREXTfGnWp8OkQVU7rf7XfIXMadbtj5BtHQz+vUSNyhCdP2QqHrTG/Np8gRvpAuLnE9bRsu+dEOuFSO9mTD26K2Ro7/
# DATA OHfJRjQM3hMT/SB1Ht48hMac5LJFpTWa6J+qKfc7EsMV5F9l68pSmKT8S12DrQlnAVVBUMqXcpT1snaeSc7qxsJMx0sPXPb1ZHUx
# DATA 0DRq2boPG3fUPdAOoXCGB/czziMJG5sV99IF3w10euaZ185N5Br91NFr0ma5uFcq3owjzHRsmXzoRJe5ui/87HJSWqyUk0tJaTWp
# DATA iuAHz8vBRJMtpWQHV86M4fTDNoMhpOLpUjGD0Y4pyk8m8DRacF2VHGzncfuIEEmljtrIAndupB5zqzCU0aOJk1nB540QSFkqC7pq
# DATA dsPsdVwoRExNS2R9lrouQ11lqKJauh88Lr9BL95otE86V1c/aI9Orq7CQ7onjjxQJjM7CnlUg+QbfVHFwloNXvrrPxkyEHHJVO5m
# DATA wzXP7dR/pfTo+GBU6w5MHqk6e3XpX+Fek2ujJQDqxptTs1O6aTNQQqlo+hs25iNhIHFpMXS3Qxe2Bc9n5sx4nGkfNPqjOhwNHp56
# DATA P6ss1I9sBzXLvS10dTMebuz0dh7sRoMmNrdXDTpYUDTqfI4YcQccy7PdwZShuqOuG2T4dhFbp/l3BONjqBC0FBtOSdTlSm+utpHm
# DATA ovAV/euaxexikT7EOlaJ9jZa0msK7yngaJxeOn07tw+NLVLziDFDB/7BMihndpFJlGPSztFBz78Bcx/SgDklEzstv+V6soAO8map
# DATA 7CSdbllwtOFN69ZrZ+pomXzexd/p9tVVbdA/NMdtdUCQRAzbazUSoIxcJJR7ugO8ViLonuh5Nopc3ZPIO3sK45ANciWM3hdwDOPX
# DATA /7Bq9qvMkp+xyjqiXEXgFe6gCuNZ5HKhHcreYb4foD92xa7bdWkDmCU6BRMT+1CXSjVjYqj5sNvvoz06uqWEtJtpdQi7XPBz3FwF
# DATA g5Q4r90YfoPq2d48o9Vv5ouLtdfYj4WHgoXx8PiZAju23xRCK5eKY3tt9xD1tKyuQBkGiCuMGR5U7PS6O/tGz03oA4/dvuLPQy0e
# DATA tdyIOKzPtWEKWy1HdtHFd9L0I8P986Os5tw5h+zLxvTayZhoaTQ76Anei2TEk6yAvqut8aDlD7nwrbhfrnBLNhcBY62xO0JN6XFy
# DATA Jw487nWkrLdl3z00Up8pGwlpStTOUBHi3u6IJzDzltTfmGeyCxrurGzw1oC7XDishnT9PGRK54ivmGu7xjrgTOyF9qXXF+p9j46x
# DATA vQaD0RElKjH7q8ZSmAvqMn2r67q7EUFdvSyHbu/+EbnQ8eCQz4pBKzuGDdSviJu8EsqR+DkTUwqHUQm4kJCZSh10FM6IIyAoT8il
# DATA 8hHwfayEcBnEUjioSsDZhMya257rnUAx+19Qi8RLFUW98gx5+0J7GszSqMi/AU6XqsH3eVXPX5exhEFSo3YXVuQuN/sut0pYyuL6
# DATA 6uLJ2D7aKps9Zm377+xo3Ii7uj6i73gK4MOKOCeRcUm95Z3iuRsoCGPbAKy9jHwbi0Zg0tNVMYaamEpqqjUmZhyp/9lNI7hY5lut
# DATA C0aialepumhKAtN57OBdXwzetxBTvq3CJuNa0yhqgXjAM2zBN4BKkHoOHBdCX+DOBVgeUT8LjRfU65U8957Ay2EmrD665wQxrM9/
# DATA gZFsKpm8wZjlNxYKkzH4yGYrQlPwHEsaF8IktU3plNzlm/TTJBRGhGlgUG8VKcdJ7dhcMMnhvto/TbL2qNclHktocc53dNbuWNUN
# DATA CO1xCDJ8eywIjl2ovHuSwVcnyB3nx+3O4IGLN1sLYRZcv9H6f6TXaH2Gz6ju839Kl9E59pwegDiNmkXwfEbrMY9RF5bUhiYRF1L3
# DATA NNRUgLBbVyMCu+vCG8TctBoBdIMRK+yDJD7Jgz7IYD0/w0NsazjaAvWh2x9TX3GPePnD+hMmwITijRe1B6nETitWrgMVl6KJMsaj
# DATA SEDu77SfoBVU/bWTq+2X/Oxiu0KP74WRXoSgRwzdLsMQSQxl+S5OAXhQF6LrFBs8xTskRBKyi9qPTWFTQazWvyRwhFzveAkqAlgM
# DATA IOZqBngorhtSFNWJt87XFiZOMXzKFCAINwLwiTsAn/drROEhHPYu6glBFHpqCQ9PxBLYjQQXNhVL9OY3Fi3jNVcyJ61IKW3BVnBN
# DATA MV7Z9NVP/BzDaNKeUZfo5CmMphfKHzIld4jnUa6c+KaQtOsE/sV54+D++xye/l7Fz33NPJgHpEmPDFKuk/TD9xjud7KHFc0JZmQa
# DATA bGuE6pmwObFsOK8n1y5hDhz6zxTHcAMbRS7fT5//VOWA/ZTHCg/c9LXkgoPGmwhKjsqd0XB7WUlUOopGEqbMkAx1OAlY8oQtKouD
# DATA q4uL54UD91A7oE9KJUoo3t6U2KDelYS9KZqBA3454kcczalRUempilNN2BEvtORavwE12U4TapvOdk05FNcTqfB8miuFzYm21L1k
# DATA AOn4XrIygRJ+OrC7TSdVxkyapxy4YmYN8qK0LAENQxQsI0Uj5siH9lIdPyd/8VZwosUKvCkNL7+uSTJIZ8jN5wnSmgTTe50qqZTR
# DATA yNsjVDZSzlRGc6dKrbpw9mvJOiUQQ2YBPssJ9J08wXodgbQeImAHNSIcBXl0j2txmPWQ35rl3W6fhTgfKgjafxaJy5e2fF5VIf6X
# DATA gxIh1P/8/vmal/qz+SfFvf6tEGNJ/7VO/8Buc9KmO4mv7BMWr9Y9dxYhQKWYksP7Yw9EyGJbbJgC0mgwjIE7LFZpdbo5Sb8lC9ve
# DATA 0m1qgiKY9orbxc1so9lre0HcvGDFdEVsCMJPzjYhaJW/5wZ6IcuDpkncqChXpExwxf9LmCGcIE49L3QJFZP5J498B1LbC4OCW/Fj
# DATA k9i+iF/+hda6UFdbeJZK8kNugMHofQatdpWF85tPalIFavgMglNUIyglHXWg7oD0IK2nBb78Vtb7hGaOYZWeFib5KuSYqlVzzRUg
# DATA oOKDPW3mlgfCl845L3wZtPjO9KGtKn7DeLRKajLqydCaQj/TOFFfR2XJjy0gag5cKfuKvunJyp0pJmheB2z2SWKpAGdPcUSVwrga
# DATA cUje+XI5y3gL4DLUUdSvbXTcuE5JKYLCwdpVY8oJU9f1gD+3oY1R6PyQzvPPrMAZSQDhaUNJN+n0mFtovb3+/cgx+J/xhp+wqhlz
# DATA 23KTIEba9TiagTOCCjppCyyAzQZZVDvgA2Vnsn8y09CGIiseTIDnpiyYt44rQCPRTndGGGS3ZP57N93oABPmVuzI3w04MlzHHnH9
# DATA 41HbQgrY3Tufkv264d7xKNl3NwcjDrsZwh8GgInc3zfvbBFE9DL8L3X9XKkCuQmhC/0cztmJdpaKX4niyOq4SFVccANGGElT7YkY
# DATA BSix2c0/6f4UUPYL3YKWv4mgoxT7m3hI7GG81FyQhoXg6UKMUk/oYHZY+zDGoK5i3jAiFqP3If48Kx3MN5Pl2RPXcIlfOQ7yRf4Y
# DATA rh/GeTEw21Q4tlKMnDK8V7Dd8HHALpemOICWXxR4y6PFERDDsHexL6ahGgbuSi+KVBnFQfuGcCr/o/x/XxR2VGdqcRncMOc262O/
# DATA QA8DbSb81bNfVxLBWIuqPR14p28AOlB8l+mgu05bRfh7RuQaaM/KgvNVotrnxOuzXMC163rVKW8eW19asip8r+ldYZ8IAtAlj9Ox
# DATA /tyyCwVbRbHxjMlnutJ4gcM4E9D0Asc/fvkzzPfUnW78Vqbwqo4iYjQYAyPEfotwyBqqil34wQHL8AebXC3OjAQMeSEfnBfXvWsx
# DATA I0QjURhHZkU+LWZYyjH9TYhnHTksUXDMmZHLu2T7rlnhMc0USR86yTRRj2DGVFByL9qgjdgUqR3VWXohSFRjG/whnegxE9l4p/cu
# DATA MEBlv8OFUwNitwxZ54rx0tD9UbezWnHhhKDimOKKzLfy5QXn/uzSJXhUSS5d0jWchynVK85xdBC04OsS9HXYIz//Y7hCmOXAv1q4
# DATA 31xWNTdcqiqLtuEBnqySeqKsn3n+gBOOM/peXmPssuPsYWllubygkyIQ3xXD6/O+gC2+eWd757tb69utzbXt7ffubN0kzT835EVP
# DATA WIXvbq9vURCFdVvqlzffdF/5tXjggofWPduo19WPxpnqxvnfGOrd2W9cWV1ZrhfX/p2tO7d3Wuu3b7Zu3nlnbQPD99Pj8XiYQ924
# DATA 1cyKpJtrt9dvmWL6jV/l9t03W5t337y1ccMUdjisyaiXl5xVNSuPR2v3WgOlrLfe27gJPVt789Y69G79O2t3b+HSAPsxycKBvLO+
# DATA s7Vxw8x1u3PSJScT9QJXLLqyy6vloLb31t98686dt2VDtN5aX7tJ1Ub3hWjq4aBi5KJsZs1Cu0eUN1zIPQ/b43E26lMA3g9w4kdZ
# DATA jeCpMzz5ZYqaa9YuvZK6DJ3KGymfV6gXaI2sveORUekefjLZN+UlsV+rkQQERlV22Gsf5U2qckpiW6r/cpMAVqGGkFxdplc2ccBP
# DATA hBgQAgTSAp5givjcz5RnHv9Q0rK8cgMgKTGSgn/1cyXh75fTe6N7fcR9fflC/n4EWKoVHtfRvUfSRIlS1Nywkl3KhmRHoHb8g22M
# DATA wtI5Np1h+xQt2jA4NEPU8G+0auXZ1dXa/tVVsbKpaVF4UBxp5HhQR7LCSd10075fduFz5N3u+8IwiIdW+0Y2Gm9mJ3hyfvhgvDnZ
# DATA B7r9tkDVQ0+s1/gT3uAvH0mX3WHfxXVnL1jH6FAyLyrJzumQ/wxWxZ7Yz1DlJw6QBF6sci8+oswCrBI0yHKPEEoGIWM/Ik/jj589
# DATA JWU1620JwulpPOGp7MzDlzVj0zzj/XZ+r2861EzPBNEV9vTLsIe31299Z3tnfe1W662dnc1t+hKW9LXV1ZUFqmrtxjtQ39rOW/A0
# DATA rd9vj+q97n5dS7L19sFJVn2Q7Y8Gg3G6cPu7G7e/17q9Bt+8tbZN35BBckQ69ZyMn639CYj9Yv2+srR8HXY3nC/rPJH4hnYckN06
# DATA JTfCFUHUcBGr2QH8M0rTdAH20G5S3U4ivRtN+nWqrZYPDt5P9q6jzZDhT/ABUMTmK6+U4H5P6ihH1PvZuD7pdx/qQ/oSm4AOk/S/
# DATA 5UggXn7lFfnw5eSDBK6mYVJd/xHMDLWyW9vDt6+8kloNUedPkmp1dgdF170A/z97mB0kdXHnIraMfCRr+XFC5ZPqEcKCZicDECwO
# DATA D6+nCzAVe/Ys4sq0KK14yQei0Vq5UclzfkYfNWdJkYKDVA7/9bYDPh4NUgOJgwgZjIgj3wbNyvPQ5TpoVU2//A7QP0rqRZCVyPqC
# DATA jCdxmvkpOYCgx8cjlNNjPtJ4HqqLS5qCKkg0qf/kfayeXBgWB69euVJJqCtuKvWTbNxG6DsYsfqOXR3U+OA8wIU2Kg1Q9QvULmPo
# DATA YZKM1cfoFoG4xS+BoEkCOBbiabCLaM+JxeXleQctCgW0rj3yxg8PZszAwTE0WaLBKyPng3Z3zFuAWLGSioLtnmSDybi5vCgdw+vQ
# DATA juF0MmoTugbwGe8Q3hHrxuBa6LR7IKJaSmmqRLtg4gUrampVAeuqLYhor42sd4g+xT0qRw3FqGFBg7Girt0TS0eBl0IBwOr4TXqi
# DATA MXvg1uoeogCSTclTSIgiUDKvoy/BwTFUUBvC7aZ1+6aW4CRhVxeTbztlPA+lbzeTpZWlxVeX5z5KtqtSeI/xztquGvQwHedLWVVQ
# DATA N2P1xvi+iAo/ax8KQ6hyj1fxf2+uw+WT3Fjf2tn4zsaNtZ11elq79Ab9C5JC8C6tqCaJ89x21g+bCQb8m3A4wWBEU2cZCZUZ6+FQ
# DATA aT/wHoSLoCZOTXneq22uv9PCYbfGAxAatujvEnYCBItyudbpHmW5mgLqNbHF+CXc5+jTIOA+LXkJtxo5DyCRt6az7NRQE9QxYpWT
# DATA D7i+d9e3Nr7z/db3riy+BqQepgw2+Y23QB5yvgQppXsyObEykOO3O7e2JYoI/7y/1FqWAJl2B/YcbmIkBjW4tQZjdPkt4f0i9IGp
# DATA yzFakJlAIBkMin9bV+aGWAmvjdoE/Hi34aGsjmMOOgiPIZyAmkYYXx99kQb9UildWn61tgj/bynVnL0hZzADpWXE73hYqi1VdLeq
# DATA fpcxo3g7B97yQYGfDXZCTeuDUXvY4h6V4Au2YQD/pIhGUwucWCcwc5NRkfLD3DHOXuNPkA4Os2xE22y/22+PYBcMRifCoOv9hteO
# DATA 2rjFzbiZQRiY9kN0KnYgAtEpA0PofqJyOtlov7BdqkwuKOfHR2m5sDU1hDzDW6FXOky/u74DRBBPYn2ptoQC01swTY3kTM3WOT67
# DATA oZe2kRz00M8KJSv4P0x8SeJKuTxtJpcXF5EYdklxzl0AIny/BEysMnKUd5f2cI+uLi5Ony2+TBi8yJEMtaQqMsedbRE4bOFjA30w
# DATA fenDSGZ57rhjujcRHQbconkvy4al2rIJInIL8oK65M3OIy+r+SFB/P8hscCHv+KcxCjgYIDfzo1N8otCvr32Q2BjCSAJCFOFmyyX
# DATA JenLHyUhABLZn6u0LyHFRbPI7zjrF7IrxO5W2RakOBElQqAtsmR0QXkXnb+gTXGzuoTnS9iA1vhgSLuf/M2E32j1BoMhepJx6GAl
# DATA QcamhZYhvH6deMJZer1xL2+1O51Rlufsy5KipNGYLbUAXU3IltVCXeXgYNAzkXh6QPGENa4CQhd25O/IYJmblm9nsUV6qxxSyCiu
# DATA VnIW++Rc+W0HzjCWAUzFxP2EWIkv/dv1a8fa5UypUjhDPxaJaC82lAiMUwib7zDdbcC14Dx12MNgHlDUcKZYh9Y628Y6hG6XhFk8
# DATA NBdJo2BqqC96n/QI9g/FZzkwhynnH6LHZ9LA+XUUSfHykwfkFGt3QIWnMmdwgZr1N3z9zNkQK7+1RlDtf5Nyp4YkAKTk1Cp/NGmT
# DATA svsQBFhlj38F3+DVYwh4OTk7U4Lr6vLS9eRcO01AcTyV/M0/XEp+cGZ35Bzae6PUYKfZ8huvxCpCNQJz6XywaX60kGYfecdvINwa
# DATA hhGBc3NtcUoCFZKuJB72qVbfPUooM8oTTGDoZBGSqNmfC4fNx0Lds9aRaE/Gx4NRd3xqzT+xtLpXq6srbPY5TM3s6kORWhKLnosR
# DATA rg3vBJi8BWvDqJN2bdHfMXYpOnYFRYS/IcV0TqoMW0Wxurp6fQEWaGFG67HmnPppHsx4C9s+M3vynKocsPUn+YfkB/V7tQdZr1cl
# DATA bCjWfIGw1etl/aOs7uJ0v6J6yhZ0IMxnrv5EeuAcz9NhRrrlOpyWbt8q0M3b+xgCwYIb9NR6OUbGjRwbX5mMuklzdXGVX8r50AOo
# DATA W/t+ZfFaoqwlZ3rLnL8yyn40yVDfMOrSucCZN2eDIQ89Fd9ls1EuJ+4+OQsJD80p0Dp9leUJyQm1Zfl3RVYGiowy8sY9BnILvOv7
# DATA mR72jC0DZ9rbMmd+Bwr2hL/42AtbBI/c1VCzK3Wb/ltfttCsUPD1cNS9D6/db2dMD67d8sz5wG1Xn+SjOkzfKGOWon48Punxe1j3
# DATA AQXzmE8yZClbhH8P+yipw39q1gedTusYpByY1O9Vb7DkXEU9ePUOm8OAA8n73cPDpN170D7Ng6+2EMdxlI2qm4Ne9+AUFZDdg7EE
# DATA GFUfHGf96sFokOfyxKlG7+Mf/ENSf4gTgE78dfucHfS6iCECAllrf9A5Ze3FojkqR6PhQYvVCSzCwTlYzL33KFRMe4/cNf0FR2ca
# DATA A0ddJAYufhxhFPfu1UpvvGSRFLqaOln/FMMvr8dPsHfe8T91PvVyYPG8Liyw0XNj892rrdvrO+/d2Xob7zTdxVZ3eP9qK0Pbap7a
# DATA hW/cuf2dje+iYZnaTjuwO8npNN0fdTuMypf1iRxBFavwQhhj6ylmXydG2q6iNRhS9qsz2/Wvn43RJabGddeO4KjAipMuU1WU9tvj
# DATA 9Fyq0sA/Z64/HZatymjgkyX8wM14ReMVeUD5ndrGfUxZhf3vVJS/rh12MYdnqQzFcvS0AZfVW/aLLIBuVYUCHDlmHDY2719tcHI1
# DATA DnNQtqSnnCWZUldLEhfJP6C9rdnxzHMBhR5Etgk6oEpHrJhZVG5zBIR6uRt+u+cBVg2GyltUfc/qV3tHRJLPlmKlcePJFuS8TfKD
# DATA HNGc8vb21AhHBtTS/t+Ub6+ab3EvR4o+RO6y3eMRuO8o/zO9izXpjW+2u6i9vXnwS2msYpnvwMN25jGr8DHjuvGvP6F2PYVAiHNg
# DATA JzAWmb0vJ2rp6M/ozKhoIUqZ7cySylElBS4naQt1CuEm5GxVs4tFQx3kjD2lZCA841U5P09ni6+2Pqsgov2JDtEtwuyLpcfQ6Q2L
# DATA 0mPgqfkmfJBnI7k5rcpWoJ3l+y+TSxqR2CKnWZ58uw5PGvIkIZ5nS2mESEYFYSfiJ/+EtFJoiX/+YwGgIoiqWS60IEq20aPUx/rV
# DATA dL1ckD1bfRh1EbRqZX9IkiEtP0hVwCGP+itL6DQ1QVXnxa2kciOl3Na5HzIU7bl3G13kRhIjY5hE1wTxuVMX3SL5aX4wDoGW5XFw
# DATA hURcN7lkoZ+maYAymVOUepjIXOW0kNKBGy16sngBvbA/7hH5vkeBbvdqtcv3akqeE9JLflKkUxqPFAY+UsnFNKZBDl2zpDvKN6s8
# DATA 7XjxCZKVkAxIevShdznlifMTD2tfdIUIZGc8Co6S7q9iBqxtHbqTWbOJRwDDHQPKHVesB0c2ZELOzglySPUjt2APadnlTcxxuat0
# DATA Ks4lqJ7DIi6GX6lrtujrowet6RWEZ1KVRzysMW17Xfm3k8VI5mC/D+bDoHdQQXxmL3DWf2/6UxiDp67TGG/E07NrJhZ9ddHAtlTR
# DATA NU/5zJ5R60t/qGENakOyI7pepynb0hDS6Jype8ERAtQnRgYI2o/x1AThoYbVSBbRVcQaKDw5X3CcoiNMvThSq3ZmXOuhl6Q+sRhM
# DATA EGGmFiL7Nt5YdEcxJ4XJnmFbPSIDAFmPSDkKXNRHbGsiyEBCcFE3eYxkhblvds09jdOpOrZQdOfEVi8cdMWTBgMpumyFr04XtLT7
# DATA El4hznTFvysVMCHC7RHRtYLfQvaxxv68zm2hRz1tjWVtnY6bDqh9xoJxw0vPzZEoHsvkONyHIjsmdul1j47HSjSoyHXVQvVWU4Lh
# DATA yXkPnpMDH35Xxx5gYAa7yBHggyqcjQ/Esa7ObwVYSaYCOzCYjIeTcak9OppgyIAdCB74EUgAEofjyY/aaNI3XyPA2RBGmbW4XrEy
# DATA oqpX/SkuBUtXLFdl3wBsVb/D5dcfDjFj+AzezJwqtMr+3OWY+aChiKS7iw4nLkSejIlWCu3k32B7KjGOtJmPOzDOGioKh6Xygl4g
# DATA 3gMlkrMP2xghjVxUkLjV2ipJPdGl4W8o7vO+LubnlDHGI2y5LRqaaQjkz5q4lYdj1NBE7N3kjlL4yXCgqcM+KlZR8KlUu0gj0naP
# DATA gSfl2ilHNUoRjpDSP/6YbfjPnlxXI2Ouz8mfaUTZB+1Rh/VD0mPVunmnDjwsKBnALb9xOW+7aXdIzr0/pP+SXoKKUyzg8eCBPRzl
# DATA 2afr26W/aCL4L6R8/JLSpEyU918nuy9OltZDyn0G1U8QiDAXh0D9y8GR4EoL1XP25BVtFhkEV2UpBLyOW9ZGvbRNfrdLw9jzN3Fx
# DATA dtla42+qmA9p6QqmtNL1vbhg9/uE7uaPyUPjH5G3e/5RdGBKUzDnVi7qUMFODTsB0z6lG9aaa3+KMh+YURtm5jXeGtaeZoUbi2jh
# DATA GNoHSKdb8C0PYDktntGttSrlUf3w+U8J9fdjX8HRz1jbR9JiLaQlurHmshHAPktu0nVm9Xm+Q5uIj30lEW8+mgY4hnw9pha8F57H
# DATA KjqItZF/Tc/OattkdaqJu9/5OaKBlZavVZBBXSwHoUl+xLzdiIQmB+3BkR+Nud5KsrKCgrhNxKxcXmq//+D+G6V7ncvlezX7H6hN
# DATA KIwMOMwvwXVhhhs3gxs9rx3Bphkit4S+XTJXRatcpXzSrDv0l1fWaR1NcVmyfO0y+jIpMKnl2spKbemyUc5bvEvsXhLvf4eQ2p9Y
# DATA V4szXGF6WCM4vDrGE5iztpu05MXbV7qvPwpO5PXk9tqO7Lnf4j5HlQB5bzEHAL8US0ZM15TtGensITA7D+Baqar8Tkyj+4cyhPi5
# DATA LR6O+jCR+gJt4+dqCPDwiasIeaLhyy906MRBLIo0NUVZrb/Fe05fluYACU+Nf/byyFm9jfbtc8SgJ60WuqnmFuiUaKGpgajNJ3ZV
# DATA R1vv9nP0FU055wNc0TaUgwZfcTX7BdlOioxHYmuew3B0kw1HM8xF6yT94Y5wLT6zjUX6S9/OFBbdmGoQukgGFvnxAtWoZaJqCvbY
# DATA /5cNSlM4mUKTgGPiYX/VJxSn9xiPLhV/ije2huN4AWDl64lTvUUYtO1Bpb1goHrEJ1QCsJ9RDqfY5P6MZzWjKRFAC4wSQkOKCObA
# DATA lk/GA5w9vmMHh4dpgaGZSCFyfF+SpwhcoX01C/AVhTYSNfwE+RAMb/zYxpz/jJzcIpGKHoxQDFxYQlyczNKV5NL05Fu7e2Ur1ofG
# DATA jJcDDrARSl7zuQSIa4OP0R2Nho1oLOLfvUA/tFdypDqlJrhhZzmIuIxrNYIOXK0kb2en7ESOsQTk++O4N5pJ7KexONmwSXTqLmVc
# DATA pWuBybjF8BOBsTay9U9hk31KZgY9k9eTYqTz+IliZFedJpPnvJ1znMo30sfUBrzvj0vSHDLtyRqcn8Z0ODw2MHt2yec/Q4dZDuM5
# DATA JWUIdDHYRXGfFCYph0DejksxoFFtStdIazrEJNXRLs10ZXFxkc3uD0+bGnmJYvzYy51K+1AXBTht3mNyxIcWlqgFOgtA+luEgKD8
# DATA 7TkgWD/lk0APyfmWAjBT7Yyd2u+4+tXVFfW0298fTPodeXGN31yyP/G9/XUsY9zlv3vodcWQWbtLdvxiPDQT9+9j2RkSQmeorxta
# DATA ZodiOu07zvslN+srQ/qQecjp7kvNGZ37NXkTUYw6536wfJBJ645pITy35DmvBt+Uj1knZg/VWYw/51Cj/tjf1FAKAZfcPnuxr9pK
# DATA YB2/yIoVdikSqWiyM31G6dOesFblz9Jd0zWNVrNLcSixRE0SA+Wf38jJDbPiYEYnboJTOq1E3e4lNuX5z5K1zY2Ksz5PER2DUU0f
# DATA Jd8btU8NcMNXkshJglIItsGCJp1+CqPoCgVZ4OYMoRGZ1OQvsERrvR+dg2kvfqKDniP9D4/WtcWpvTWdhYLzdKwg5mHOjcYbvnDj
# DATA 6ZFxqgULcWV2DNNfePJrybN/9pMtOb5jEteBO1Ufx5qV7cu9KyNpvn1EYJV7hVrFTGsg9LXWbr6zcdvFfZmP3pn8LREG34BjBzgP
# DATA Ht51Md52MXBOb3B0xDqJM8s3GfUTDKGMMs1QYd+egQzxsIpu4FhoZZHgX/ARFYVHV1LxsUa94EClOgcaNkIPqXTS76F0mI8Hw2HW
# DATA Ie0KN4+pR/mvAIGp0EVZ5VcQRMqODSV8HlQz6XVPuuIw3R9If8/SfHCIPVtaXL125dWr0KHj9qhjHpyfn8+HEA3yhXJ24qELF9gU
# DATA XjDr32fseULcNktaTzBW9n5a3ovqdymcs7nrxLtJYFGDOMn4Z/cHvckJZgwQ9M0qB0Czaz060xtQTkb1zxt1WOU6jKIuDwpq7mQY
# DATA gJe3Bv2mDRrZ2RdP9H6HwPEorbxkoT2GAzo+Pk3PHTxJBgOd/dF5tBv8+uA4A9byLB3DDkP05fTGOzer22+t37pFSvDJqJdUD/Nt
# DATA iu5o1Ovo999DphynbqnOdVDODbIJwJyQr/siKfzEgkybOmcozPGoSyjPV5kDHY1bw2zUHXT4LOQ2MGZIUwJUSsRYGmLAH2MXppqA
# DATA WDYoxCJBCKj41tIAcI2l12rI8r/gJmPPjuMTiu9opleWlk/2uTYF8QdzvPN3OMy7OzdwHc3+Uj00URsW+uuU5uZZwOFRq5uj0v00
# DATA qd5NXnnlzMHRO0+qHefhzTfPg8VcmbWWy4vnZSdCLy+Yaz4xcnAar9WWa8vVdm/Y7Wd/w0AAjXa2uNq+sri8kl3rHHQODq+2s+zV
# DATA 1SurywftlWvZUnYF6Mlr++3OtWvXslf3lw/3X3vtYHllef9q++rK/vISmsrmPbdFEyvWGOt7simJ8QeOHf7FvziSFk0rDOHFT4GW
# DATA n2QnsGeqQ4oo4ncZHMmxNiJhkA73C397XZN/KE7HLw6nhS6MV199lV8hdcO/FgsHVLxNDLRw9aBHQLfVfI7+DPGy+dN2iYVAbpFA
# DATA KAVT6pA4IorqgESJH/3raNxDMd/z3LXfMwNXDKFY/CXF2Koodv9F4HwW+bSpWAp0jApeI6TwtcUKhsaeFyI6K97QFhzYOM7Or18I
# DATA +6Tx3mJiAz3U/B1Dujn811PmFdMo3m++ayMcB876e3FaEK5RuHuZa2meXbrE3+4qPob2XmHYQCMWMxC5AqdQevt7RfWRMzzkHELO
# DATA +9i5i7EcwQoj97EUPbZxBuHFLvrpp5+kGUKuS+PUIz3M0Ij9slz/ZjzY97oKKRI+4OVyDRHmSqPm68pXKnvYHZdGtcH7byw2lsrl
# DATA 2gHZxEtlrwS8KqJfDpW5MovKLC1HGItll7GQGwJpDx5xzB3l5dZVBMcikIZaa+bu3HNIe8hOuKyPbBScFX5bcCr4bWO5trRUe02u
# DATA xoCL+O6dm+tv3v0uDuxk0ht30a6OMCGLyFXIzkuvYQA69hbIR4OViurP+qQznMZWxLng4IzcwK5yhhjC3SMXRup/Xb9CML6KzEgV
# DATA J7VRx/+aZ+KTWed/bWuE1bhK5HVmVUQZv7xq/CxgOkDyjAO1TNaTxM4cpv7EteYGMW8c/2U5MWOaEoZIUUsYWXXWye/uWe4glJ7D
# DATA OsWRpMFOITqSc8tEdmBSM8Vb68V5WOGlmw4frTUxRrKXMVambA5gHtS2iEYip5Uk+AaE19z5aHBUzydDXB1C0o91OaTcaI+q4zwo
# DATA 7ivWDSF7BV8fDEaZTtEQ+xzX0S21F2dtSBmKaxjbR3uBssvXntJdwLA91vtyKAWpfbunwF2CkREUX/GSjHs5ntWiC94CMyqiXPS2
# DATA sVRbWQLiZUhXbH8uTGO7Y2Cr03YaYxKxZ7WhQwwrQP5qnbr43VEhokjTSd8Lzt1Fa519RC5Y4YMHD1SFMXwF7ONeJCbCV7JGAtGi
# DATA +yCy64ohXn0YMU1L7RpflHCf/zmyZJm+zs6TFSTKCrdlJKc68pBeKi385Vftp8qizEeRPFk8icLDCUJnw6YjfsWkTNEFbRyeaNYR
# DATA ti5L9pOHpzwXD0/D7nL+rUaijCXp4EE/61g9JXcKtVjlOZWB4lhgc813R708TDE0FQD/QmKhnTT0zGl5k8KOxeXBfcNjD5j7aYfX
# DATA qWAHAVLuIsQu78MJ/FnD/6yWymUvIiuazFwdvqlSWDnCdTjjtQFum64lg81dCry2ydpvxyBW5iIbbBDzSjlmshkGnkZsuFjsLSi1
# DATA JYVoCzjOcO79yQbY6dYYxxSrzGPlwuZdWF5sP2aLieXqsJPM6awedrojROEpmTgR+ZzULSjF5AjEWeJ0iHgW//a9nZaT8QJ/bK3f
# DATA 3OC/KM2DnagB/1b5F9IyOSVJGPeZmwwDyt3c2Fq/saN+BcksKrFsFPjQZMWBX04SGzcHkwI/QSVapxXRwrBz0gU9yShlgSlopQcN
# DATA XKy06w054kQ6AMwM6V6QgZa0DX10We11/z5DON52ZyF0s2JzcdN8hG42ndI0YGTiwlX0cbvnJyCQ7uqmlXEapoQbI9qsRzMFlbNg
# DATA DsS1D5UCLWA1UJ5uefmS3CSIucp33Ij5y6GtO0qbJN1gZKKbM3eBFQ8gnXDz6jVCF94XyZ9oOUBfKIeiMvVfwEvW95XT2cNUIGwU
# DATA cCMaDHsANI5yVxTkUFOp1X1sjqlJ1ebOnYWIbBjj56f6qXgJds71IXYStAdcxplNQ84XilEFVLqsaIh+dxaF5YtBJe3SM2hIohoX
# DATA l+RWYd10Uc794cT02Y7eKgo7pJImcdlLzWTqRV3INgSJH63LLuwg9iNSunxBmALWMuvE4iZ44Jcci/BHiUX4klyJP4xGPlPwIY0d
# DATA RZNEBx4q9+ITytFg77j9DFYe6G37cIz8ZLvXGzwInfAUAHSMhNgwWYNeB8XQB9625kbKjnKtRC1qj4ZpLdjQtry62QNJAxysvoNX
# DATA HasscIn4v7TrKEymoNDOMdWNJNK4nTsJNznMR2Nh7jMTHLEZm3zeOYtk7ottQoTG6AkCwktNPcnxM/inTp4TE0sSLDmDc1KnA2DP
# DATA gTXIOqXd0gmvNDotYzi3/NweTEYH9oObGQZbED23nm69l0pacIpskwy171BzQEHJZVxtXJajc9q/Ld0j/sPsYPltbV6cy9GghzlQ
# DATA 0/1uvyO6LmJJBnlNFlr6s/7O7bUbd7d3Wlt37hANJzcGrYuA3hoXGVKHcOU4pJSshLpoVb0SL3XLhYr7IxedGZl4CfFbwh5Q47Qh
# DATA ANQzBU0uH3D130ruYGzb+DiD/xtleE8op5Zhr90HUVRUA9LiSfs02c8QATLr1JL1+xkI7CpZplRIJSlAvr3f7RFCiWTP4zxYfN5J
# DATA sQV3BtkPkdoSuNd4IDSti+FJCyrjKLsH8Rr9qTmJVZZ6qRdzyhg3LNUYHcaQ3k1NVU5xGTB0XAkS2s3Uh4RAl7RWU1WAKR0pvgn3
# DATA nnm6smfHMs1PAvjr5T21f0jGAMliZ73FMsudrY317Tnry+mYKj8wrnrJU4yNsh4c2/uUgZqKmxNQU+9a4wEfKJVf3ZQhTj34sJu3
# DATA 5vrWZe6dDHXSK1xb9DFVDyihZk6X/jKHkLsB1/eMqbRKCjc6ENXddvUQAajPVpYx+tqtDQEQpC7n8RKxb/EV2FULtReuRXiK6Zfe
# DATA t9YuYkIf0IEYeUcjN2KnEQg7Gb8LoVdcC99tPr7viP0T5fo3YbPCWpBB8UZ7uNbpyF83RwNCANgcde93exm6ye05V6jHoRhuj7zu
# DATA w7q8wwR0xr5oFL/dSM4oT0p7WK5NhsNsRJsPpw7jO7oPoea1zZZKOt4eUmueCIQZJwJCo3Mlw13jApThImBv+MKRfuE/5rKhX9ZV
# DATA E0ksrEas+CKpqKmrTz4Alt/YmM7npwR2EzSVxW1UL9wG1M/DnDl3sEMtSl5cMOqfHPInpoKG5paRQY6fMoODW2A4aJBxAYV6sSGk
# DATA EesXpia1rGTRgqGdq4HXv/XbQrSFu5bTbBFxCVUIVpiPArWZ2ylX4uH1e51JDXexVY1fT63dPziOZEPE+BYnG1IyT/a1559Itkp2
# DATA NSbfGjcsQVQbpQsqIspz6hzwKsQWHEAjgR1Ugj41MnO8iAfyEew+jLT41IoGUd7UARjlU/UQZ+BrkP9s0qo5U2/cNlMrKDkHvTYr
# DATA DiIaCrJ08JfKtGR/aokqpY5hrUMVF+VKt0sQkUDgGushbpZxe3TEmU75L1vlahWtjRgEJ62zfa1O6zaf/wR33VRltSCtS4WHuhfF
# DATA HI6lExNVDRT1r0mppJk4ucUdWSQAGdLzyh+XZ2ifFF+N9/TDcYlvcpd91CvtRjMKZ03gnbQq9EDAbqhtxk+QfrigdJpzk/Zl54vY
# DATA 5ci0dgEC0WFUBt5WgppC3zXivGHJPltmM6qjyuXc0ytYwPLKs3fqJGtuwnf+xHmmpMhp6YGL6tuOTEUpNhcveR+yJEt+iDwDlsIi
# DATA ttWdOgnSQ5xgWexTanmnDZB7OWg4DnJcqGQqiFD9vTB9EaqkqRnfprKXFgIRR+3RRgFMbrBZzTmJbNtyMV6epVyNnEbcmcw4q7r2
# DATA 4md86ryhs+fzD+HaeqwSmSFrzPFjXxEGuz9RfCUI2acrjZIbCS8N/8fT53WtbNI4NBPb5F1K41IG1mEbNWvHmaSyxV1EKmR9bZCN
# DATA Xv7eTTc65Ok51VJPmVn5Of5ZJov/kH0Bd8VDz5DWimbL4wQ2VCwfDDAbIQnvuxEyN+XCw82kaHHTpnPu4kcvn4LS6HiubiDHe0j1
# DATA cgbd1uRNsOdwMqyRFlzINlqocy8ry/MZk5VGonRNiibzughFRL9N3kMNGbFF2nEr7KqV2zMV64rU+pk6rKrPHdRGrAuYUjjbOaLp
# DATA drJt3Ic77dFG/3CANxy6xtXkt4Wv2CI7dQZiqGSwLaHBuJJgPk+Qf224xcG4jco16AhlypUS0LuWSWahamntn45pxhZx6bDKGsaI
# DATA uHDl8jB5PVlaXF69dGmZ9gU1A4+uJpfU8xgJwDGKjkt6YpL8om0w6+SkHsvbh1lCIVx2bib+olbYc0yPiR0xOIeYCAZzjjwsnCAa
# DATA UDifqqDPsJGXH1AGU7Eu6TV61J/0Bv2jb6ZhVXlR4/mwPcqzwrYl0ToVSjgbCtwubJ8G+Z2Ux6TjNMt10j0aKZ6MxSjy6jkYW5JU
# DATA S1pCn76sfVLRRwFXp0XL2VzWG2QFDRqYjoVfLC3C/6SPL7/88ps4MQknvmHda29w1D2AXUabhaXf5MGoSxBL3f54QBuHABsQQuI+
# DATA dhq6kdWgsgWH2yTBy75q1SE5IFrZTBYXdF5RdQYHcMpL+Ndg/4dNNTz2FBx9kNJIu3BGm/4hJmgQmRZPfZmphKvBa6Zx2JfLzWTJ
# DATA RUttc+pn1ghSFTWSwVnn5SshuJbX7YnG4xp+DVJqex/k2Mk4Y1E1rdVSygbbDrJfmh10t08HtR+eagIQRRgnbJi7kUZRjqUX3ZyF
# DATA ZMWY6MeM2pboCYNHsrnLU3qlN3E/RnCwnrA3Uj/nbGY0cPvR69YuTqq8Z4p6YJG5gKrpg5RQYK3bDUfqU7ct5hnE+SxdYuVpbBpt
# DATA wc3T3kYFpakkOcsP2kOkALDVOlFpzJ0yWbyoqdmawmnw6Hf7mok3nNqwfYqgaR4lkl5GoMDsSXATzC8uIkIK8qi5YKBE0s3P1Oox
# DATA nYAzaQ2qaPlq3Nyf0g+8bo8n424PMx6835rk7aNMrWbtEO1H33Z26OXk6mrR9WuhU8HpODzsHmCuL0yN9z4RWWCzThj22jvQNt2P
# DATA yp/qVpbrgM4r9yocDX8jmQMusCFVZnP48gTOvwHDVf/7VrL+8KA3yakwJqLGAzQcZfdxppPOhL1V1NnP2asKOVF1gbBb1kIkuTV2
# DATA ueKsLN0F6cP9lIg7A/o1pm7Gg2PYACVaf+tMkLffXyeLg6WlJTalLA6uLkYSGbDhjln7oq1nkn/r0vHztt/DpLiWtagNMmIXLTTy
# DATA WSW5euXKytWCXM5Cb6iW4hTNhSv5AGZsPJr0cTU6BTmqeUZruDRZiRqKlzPTUm2SkamgrNR3CPvjuBR5ndcO89P+QUmVg0nsDxTo
# DATA pwaJghtMO4IMT2Ncj6U/VtvGob3wN3uSW8itaK0xXmPodoJCqBwUFJ8o5WtVPM6jWOmbtB+xcjSdI9530367sblOz7PRyH8u3E/3
# DATA hLAi0CTdRrMSwaOPSksY0qmKv9/t9aziNQ2eqr1b+TlJhjLJhAcGRbSB0PFFDIDgp/CTLpx5xdGTWG6F6/QPHn3YZbgFJyNfHSVd
# DATA kpcxIHoaqrVNPCh1Snxuve5020f9ARz1g5yBSVVhaIoP19LVlWur5VonoxTp6WR8WL2GkU/YlRzYR07um0ZbxEr8FnXIgSr3oN0d
# DATA lxQE/rJFP4RWYrzWjcGkx5zVIQi+zCojsSAezx6D0Td6b5wsQzSNgV8R8m3c5Jxwd+mNdp+EDrh0eqd0sKy757p2drCOCBB1inLv
# DATA KJA66ksoLemNjlqnXgbUZpMfyElRXs8YNmCNUnRv2GjP3qy0uQ9Q12bvDQvdfzjAXRO/2wp2lv0qWEPxP+63h/nxwD4UpCWF/k/6
# DATA TTdhAufT4ELNAhplA6+NPVWGb5wQD5O1RPBb1LY4ab8P8iJfmAgcQzngmXXbh3nD6FbaDj+aALsEdR1k3SG6z0h9B4PjjJSFamy1
# DATA ZAvmjkCf3s+yIbPKkZXvtU/hv0CGBxNKpcIjYcBcUjBj0gibuBowXTVQpbvb26uwS7EwYfPml1CHy3TKwfbVnRFiodF7xa/IUr9t
# DATA dASO1u9ZYrsRi64cp9o2yW1N+n3igQLj2b9rSHONbv4VqlIL1c9fO3ZCwVKy1LGULkZ0r58UIRTxIGzPcc8oKjpYqzApQ/e0rRB/
# DATA otwiKZpZ4KOHwkYbt66XbF2uaO9fzIkEq/ds3xam4BeEMaBAtqJWVm+OH01T8KdmJiIygZYCLGc0O2Va0Ul1+QyYYvxgV+kiYZfT
# DATA lPNDVy3usuRTvZWM4hcnXxSyBW41XN9e1JugcFb/SPkdfj7H9Bk9TjCJlnM4TlNHss1aRNM5ZwGP5iqpsYbCjC3fEiT3NDcic78z
# DATA BDGdJCoUKCbd/JjoYNLez5Ha9bKjNqVsxiAbtzKznelCY9aqjvApeJnCnySlCcuS15LbGeblzh+QLw9RSxD20cXDl7em3PraLk8D
# DATA ZU7DMqrFXhd6sf5rmLPGMco/jS6uZdO5zs5QCNj5FdnLBK6Wku4SpPSHM5Du4xo8dYpIGYW+VEofeUn20OioN9gvpZfSsrdjUZeH
# DATA HBbmAejhmpUCYValFXBIFs5bSb3Rbh9uBoLytImcmi+E0LT/mDz/R/KO+AM6QzwO5/Vp7NBMUSlqrQYOGtaa835bIxQVHEuoRRpG
# DATA Ut/apgBL0Vs44N9MMfPxjnj8/GfPf6rMhDHHF9pjtCnIWdolyN4E0IA8WTxYLDULU6Vz9CzSPgUxGjuFepPp1iHTZPCf5c9UrhBn
# DATA aTkqjzIF4DrKNCSAJOOq0Y3i2AdV1DHyKtFvnDPDPB3KUnhwBD3dCl5D5Up3MMmxX9ZjoGSoVjkNThSxhsgxlEzNtk8Cv4/riPnd
# DATA nK53XLglGaz4l3QZHrFh0lXadY+yfOyVZZCvSOmCPEGKtbi6ek4CBVY5/aB7NyHB6Su6R7CYDIDJiXeBvH7JXqNo+f5UCKvGyv0l
# DATA wl8G2x2dBK3JoEBKircnZLw6vKs/HLUJ9CvyuKoSRZ2zTKhWjeeHMxTTxt2f9Ds9xGOc2zXS7tVLs7d+HVUiPKWFM/rP3rQ8UZPy
# DATA NecdYXb2qco0/ZgTrVm3FLpwkC8BTqjL5z17RCkIsJqf0DO1DBb+KAJ+UkWP0SnNJJOXtAeP3cQnTgfjG0ydUNlKFh2GU4N/tXiL
# DATA euWYPZ46Vf86V4o5Z25+pbO1wKApfQO8EPorl5G9CXUGtkFe06FkfTvXJ4qVpI8DPo04ki4mtrUU0+iqnAwHD1DuG+Q5xo0ha3XQ
# DATA HrFZop89sCpjIcFyukw2J/s9YMGI5XlwPIAWlLipTIft/mkiuheMOqhZGh2upcuQyxbiO7K+mEiBNq7NWBBXb5iJ4F6xXCDszyRK
# DATA x2qQ8vA1xb2aovoapNmkP8V3HnUXmOYpY5NBw7dAUCgTablg+kk3iO1V8Ned1tbNO7dvfT/5gH8pzl0/uH3nO3du3brznrslxzHi
# DATA q9Wmpkkvc7GvRLG+ZJ2W/SXrO0jn2wJJH6Tnklw6gsjfCCTJPyk8SAzmw97g9IQjSYuioL1vTtqj90nwT7dUxcn/8+GviRFRie2N
# DATA Tz+eNcWuwQG71xdQJYE9UiHJRuKz0o4WO83q9KOuSVkn2Lazm6qm2BHGXQ0VD04Ju80d6Sd2wNfKuYw4IXzgEy3eraH/Hd/DNLkc
# DATA G16IbpfX2h3GA+IDYg6RZZrmdNNm3epUyGQuKTnvBEQqlv4rbDX2paAmY8In8quixYed9exfyPUMV5tTTXzMLmhhCDEW/h+wAxA3
# DATA +idKurFuF/Wd3b6f/Y2wTSR7mHjRNTD3wm6a0NcBQbK7obBf9vZitcJ14KYnh9vqa/LP+8QKOJzeGJMxPaHlPSfdo35uhcHTfF5G
# DATA W0hih36hPEOcO6ujviK1lQy4qs/Rk+sePj9dRLheSkpU55DSIlMyMrz2a2JFsVrHGaAP6QSLXyKC3Fs3Wy1RSQHoloRSX1JWyg9Z
# DATA 4aPQKx+F7SLK5RMg4HlS7bUDkCRxdf8jFPwUuQRoXD6hsVQS4y9JKU6wc5ToBINDCepSQoge03bCWXiSqGxyz57WwgZT3osGf11/
# DATA gzLVU6mUc9I9Mjua/RXxTCg8wXI4lv+T0sp8RcDtP/PiD8gLFqoMK2QgtbA27OQT3pZ+LANszrCeUXYE4g7KD/FB82nFKsjX9qAT
# DATA PXTwMGH1sUIqSIYUY0W2RqH1eLQmsKJVAwoUP/h7kVgug0RYiUB3asTG6rCd5w8Go05t/JCAHC3osIpC+aowMFdFZrEiwhz+gfha
# DATA btyXS9zY5ycUEfXp0DBZTjB8QCSpHivogZku4TfEaF92Q7iRoquGWXwtVKR4WRgz1MR1+0dNMaGVHTdUIsy+boVTCZGeAaQDOws6
# DATA HvDvbNxa38YZDphdM1zrcolYR8joTmZqd8hsrJXZcK8V3SiuE7AD5N1Tokknf9l7ShDv9jvZwxl3zvOfVZDq/DgxLumabFHijRgh
# DATA T9M9O4Gp7GHanox0ocBWHYsQiBkd445rDhy6U5taMF2Tp0ygaFD82hJhlLXQvNCL71kOqZmM43BIccGfeCITTRUSdKcnvIqmCoet
# DATA K0K9grMO8/yI4IUfObyb2RTEzBTUW3YXuTCPK12n6i6nmpkZc7K6mDYsaCF1n3MA/p7Ph83uXTFPFE4oTse/ubsIr7S5Z0JAPD01
# DATA 3BF5dnuDs8nhOwVeR0RBjrJZPf4NX8+05/8pAjTdEEbmKJtrT0zfFxaitTcxQQPzbg5/gwRNRPYKN+ZxfOakywk27Fpwd9YDiBe4
# DATA mmsi1MqpLu82Vpbdm2XmGQ5jsnj9o8dZFph3xKSvABI66axKrQ0QjOMCyz3Pfo8vK+/0WJ1zHXUz6sJDbg3RAneuE+9q83B/ZA2W
# DATA f1d8IomaPiTtFA0toY+eqHyAz56GPKNq5dthja/X2aglmMbVS3Vho3GfUoCPy1tGcxA+e1pBbZTW3fFXT599zpp9lpqeRLVyYWeR
# DATA EZL5+N0c/CjjccvuV0L8NMaTk20Tooee9kfcCE7lp1LyDzoO1cnvE7K5v7EEjiciwTyGvn1GebNw4JwuSUQIkkTMLIlAqGz4wPYr
# DATA 7WZUewdsggIfeP5jJQuJ7Z3UhppPsfJyCg+jaEWce6GNabgXVuUQPpqcWnLYHpGz6BH9XVsbHU2wqU16ozVBcGKbrRbw4K1W2foS
# DATA RfRWWz4ppYNhNlJhRgfHA9SLNAWfFTEaiRdGZeFAkmGMR+1+jgmdCSIUeZyqsNv0jf03A4jCLwokUMnV2yNiq8llpCoB61UbmozB
# DATA 1wnYCv8+Yvh1Jm4ppRnKj6t8lCRLe/fw1HrgkCyECQ0eSvKH4Ll0nrs2GR6p7L6ISNwdV63U8JiYCbXq1iMFHl+1UlCjscrymqAG
# DATA RXXqPVauWLaPxUhceXRNPN3YUFU6YE9WwWvpfPylGge/dSZjjAilei0NKI5Zd5VdmVWMyhkiusuqVRWve72ogAqoLCygXJCmNmNk
# DATA Rns7e7x4cRsWjOS0VjS+X3FnTwh/tfA9L3zxe9lYnB1sal8w+UU+paaRODhhEOToKG+iUn3q2GCnTesYh6ea1SgsaZ3pqhOtXVDe
# DATA nBuxljXTGT2lXQifVQl/BT5sk1WtmdKmbnEm7qlNEgz14E+vAwFlqyeMKmO2XVHi1T1riLmXBXFmK5L5R1eAWR6KF4G+Eyze4FNK
# DATA Oztnswot90VnCC+TqgL8fYFKmGa7m6Nw1P5AKd/bdPIUuTTm3IbOp3zu5+uly1sHXV5anEmE6Ho1+02lRE5JKSTpmnSN/Hb2Sl1o
# DATA pjGlVvFbNK0ZwVN89qUs/YOlc4P2gr9qmiMxgKF81RS4X9BHFnisiWrWeCNeHnvrMxWkLPYxeohYhxi1R+npy55yyvpMm9N89HJq
# DATA agO7jJjRm2u312+1Njbfvdq6vb7z3p2ttxVkkx94HUs2L8goQhwNdky0W5ZnSdnLAU4Jw5MM08vlDivNUlQpJWgb0neTP5iF4WoP
# DATA h+HhyWSvtONP0HtMIY3HF9FiJ80iopt2S4OB5yV/MadXKUxHw50HZe7066okwZrP0WOL6WmEWyuo0c8FEoe78bvmr7dlVGvv90hZ
# DATA h8gS82GCEfKYgb8CUrB265aLFeYYNFUeRRKNGQnEfj000Gfkju/Dr+vjglPG/TWZoaX/0YxIDrqA0wmNa29GEU1PwjkgOwgGRkkg
# DATA cXTTRtlhNDdBaJhvNtHVIpZbck5q4C6iM3dyJk9hR1AMiJTi09UfpNM3py0BmenlBy18mXFkRs1gZkytzxdTLrTZBc6jCAhM+MQW
# DATA 8D38vTwoC7H1ujjn1FpFlB8qdmD6MGOil3WnRMJDLkg0pgpxliJAitkxJaqYO+yLLKIrtVrpdXNobNySFy25kvPYJRhSTfohn5jb
# DATA cXYSMVOTWm5NLuQB7/VSeZ5BxbQE1h4txLOfOkSzDy928XjKAPus4IuWvHBu5CmLWjTH0zvh6x9s6xJz1E43LkIHIooCn8YoH5Si
# DATA A2yTBGa7CFdEqptv59ETaU771gpOI+vPK57dytAZ85mJ/nE/la0YJqA0HSG5uhwhYCIBt2IbyMbSdkhG4D4/bWiVZNYIPIdgdoru
# DATA 9oeTsYOjQx5IDWN8RTGUnXEbjt8jvYzzlBwhZ4jrFOpLMSFWPr+ibTZNYeXk16BSc+2guY7s1Obk9M63XX2RY9YxLVSvheeWO+DA
# DATA qFNRqxu0GBXrCEq/Ztj3EctwxkS5ulRrLeh5i59fiKRo1XFj2u5RpUqzuAUrlVeUjKqkGLi5Z4w10NdO76GUbknpaT0NaQj9kC9n
# DATA dMvo130urIKZQgiXSRWJbc2LzqAklPT7rK9r+qkua7Xzg5RaU2lDVEqOSO/X45muUACCgV+PO+Ih76+tiVazNrb23nzCcuG1qK0c
# DATA U7cIn1woVpp2MjXfy8na+AfDzIdzi4qoGfslVFw1fClD25bCBGrxJp0uli/SAWVZmbMPKgv3n7sbM9fKaWvmkmniOYfOYGbTxPRj
# DATA k8Uu1xwPqpPraH7FyqU2tQ+Suc+swSyGTfJf5acGmQD+rrE3WR/lh9KilUuiRfS11bLOmMQWl4M6db41F520zokwp7g6WOE984A0
# DATA Y1j2F+TSSYnMw6g93ZGaOELQj9KwonKtOptNf2a6ykGyLsbQdeu9Doa7ciWiiFS5TfFnKaQAbmY9TX1j6eyMHcHkDJglkZmPdNq7
# DATA pteAel5JnNx8VjHneTnQA83K6wdiL+X8oXIPsn20g5eG/s0B0+k4aNqXR9GmZ/tyeF+qi4bel+ZiIHTGUftynEqwOT2mNQVOwSKi
# DATA Fl6hsRd2M3S76GQDFYac1Y32B/a7yN6J7jP7oZ2wsRJJk1i8X8KFn71p/gx3uVvFOoLjbWLYOOcKnVHNHPzK9RfjFpSPgxUdMS05
# DATA UtPN+aHqFKQnBDCPy5WRpJXTDCJUCFPvzZuCz8Y1oO+mZnHifOVT5eDZlo4Y5F0syx00FktoV5yHqyljjmNszVge+tIWE4PEZQHL
# DATA PTczrlTn2v5cpfxEM3JAT+twYPZ59hsT7UAuzn+kWNmP0aX56fQMKkE6AH2fzpLs00awoSXlWeyyjd8ksQ+i6dDVV0i4GpSxqWS4
# DATA pbAUE3id4rmFfvcl+1U5ZuFoJN0hrA1az2rdoZYCtUYUCU4XCJ+FOVI0SYRjHKQRDcxCquq9AphySVSKCZvCLE1FAWQ+Mw5U8j5b
# DATA h+6jVoqDyqZh0HMNVvBZseqD/LUuYLP1EjEr23HDU5CmbGJvWDf0ebhk4vVSTLWEAkm5tUDitCqZLT0uLEC7LdpKrRYNv9XCTdpq
# DATA yQQ4UZ/szWfncA3hvBB1jdC4GtOYdHXG/+35T+HwfsqRUwWuoTPjiKg5oEzI2zeR/WeoEgssjaDHtk/zcXay/rA7Li05gyiZ/LOV
# DATA 5O3sVP7CJAPyp85USzhPf7t95/ZNAnLzc9Z+K9kgVSYlbev2D3qTjsLRpExseSPpE24LjT8ZZT9k2CqO5KSg7kmvl2ADtW94+mrJ
# DATA s3838d7Pf86gTwLCo8POKi4O1M84Xt6iyxyB5qYrfP4zxCu80Gr81f+v/geHa7+HVy2cntrw9BtpA5FWrq6u0r/wP//fxasrK/pv
# DATA er60tLi0+lfJ4l9iAiYYlAXN/9X/mv97+eWX8fwAUWQnDBUuTuHZKtsj66a7CEQ7ynpZO0foPEYlWKot115bri0s7Bxj3IddkBL+
# DATA JuNjuB4IolSCCglYunuESW6Os96QYhePKTP4/QzfDiZHxwtUSMvTyc6NzSojcx9mbUS+I64dcRVMH9G4gE+PgZeE3mUYjYT+Bp0a
# DATA 9C0bEWRDB27SfbxBEb2xP9BOJAf23UAw4A+zgwmjySAaI7KgjIy7gOjss26igGykO7PGcwx3kd3p9C9EaJyYzoMf5v8B5//Vq1eW
# DATA /PO/vLjyX+f/L/G/dJJnwlen1xcW4CDk4+Qs2Rx185P2jV6XtDj8KzmnIDg61qX0b4b0sH5AZdLydfn2hw/GdjHkQh5k+2yJK+sW
# DATA tm/c2aR0e3cotSuhg/99VtrlVHk5nZyGyjHhxxDkDQQSBZ5UAnlUhr0gjkre5w2JbygugBw+VLOHPTyc9BnuaZRNcrwdS6PBg7Ik
# DATA BhS8VniS/PVf4z81yZvo4GvYDVGkVAqljboTPwMBEyZobUyf9pGV+uCDxHnxOqXWvomcerkcfJ8fgCyQ14CuHiFgBVTCc6qefPCB
# DATA w4rP9c3lZEmNSooKY5i70Y4NzsrkdEpqQpbxtERfJ83Xo1XR7zLM9PnCQhsRWRI94yAd3u+iCFLi3VWh9EYqObBaA1Ruv1T/we5i
# DATA 9bV29XDv7Np5Vf+9el5d1T9W4MW119r7e84T9ffS8vkr9do4y8clbAXnH3MAWROHuXcGhyo18UusGcZkQCkW5sdq7r6drCyXEZMa
# DATA dgaumwAGb/RJXlf3FF8w8F0HDk23jXkKryuEVtg3vJem7yS7vPJBRmEKXT0TnrZae9jdwROX1xBH8W6/+6MJiHvJA7wHG3C8abzn
# DATA ybk0Xq8nW1k+gbYp9WbSpgu7SqKYwnGsKJcqbI726KnK/YfZTHA4A8S/HWX3Bwdyjx4mo+7R8Tiv6WXTHYZt9pI+X+ppWa0wTb4/
# DATA laLESoiWJAfH7f5R1rmujPrEDegsYg5IB8d38FA5bVUPlhNrb5oZhAUtmELC58fpQ1rUsHrIexPXrJKoU9swhxb/U+sPHpQw0mxp
# DATA MbmUrFy9Av+9dnWV7jn0iKaj0Uh2a7UaHyAJ8nTWZgdZqEGvkxyN2jAcFstA8oeRDweYjQczYyNy5wTYJlgHwqrXCJ81WFtkKVRt
# DATA A07p3cbd0z7QQJ+EZu4sMvJgXdqn41OVgL47EjYotqDq77mIhzWPvBIFs690Fbx3z3DOzyu0Emcye9bknZ87yyzEGq6kGnKcpTNZ
# DATA MrjzRrhsDSK8iJPVw0DXtc0NSyvYbcNivoPWucPeYDAiAspbobNGCcQQdZ7Sti/RYuoPoTsFFP6N5AxRUttoG2lgWoHsPIENBQWD
# DATA ltTHYUPn5eS8YrlBIxGqwJlu944GcGCPT2Akb22j/xHtoSlE9juD0QaTpSi5RZjpfod0jTblDR6qA3XQa3dP8us2YD50i58i7jSs
# DATA Avu4mCpMU2e6+3gcZAB7MAA4CgcIWghV1S8la0mne3jIeNxkrSHcZSA578OON2QV04flQMbwLKotXEsu1ZNzx0IqfYOty3+RIwbf
# DATA 5bgX8IVcAfKe6GbTvgesG5DO15/zVrIadc6Lof9TT45N+hXlx7oa9mj0ibHnxWF8yjr5W3A5W/XoO9rUdh6exBn3O+1W7gCxjzU2
# DATA D1COv84ElgaItAKQb4+O7nPG9Cbmm1Dzw/PCtSN4J5wbYEPO3E0ZmckBc5ZoKppgwpIS87xv1Liqd1kz+kaN2d03avmwh3JdLUXM
# DATA 9OSNNzAF3evN5FU846HlptMejjHrOO7HkuaNCe2tPRzWSeXOQ8zrirGWj6rDo7Rc495sHpVLZ1GzBQyiz3CX27QxG3qe4CKs3Vzb
# DATA WXtzbXu9dXfrVgUk/IeNZLkyo54dhpB/p9sD3rgBpKe1iMDf3U4v816t8KugvnOkSvnBcXbS5pFD66WibpVreYbY1JvtURu2FANs
# DATA 0LewtDC9KUV2HyBNc1tCCoop6WC3AzcQAb6hpm15piRrbW9VRWNcGEGfA7kpDmrA8HSRzHT/nhkdZJGQFWHyltjjSsMDUS7Js2mE
# DATA 2J4n47SyfffN7RtbG5s7G3dut3buvL1+u3X37sZNt/ja5qY4tlSCFB1TqttavwtdpkqNArSGHEWJOS44R15uEdbV81sJprc+pSlV
# DATA B5COGVDXWsZTWQTC/exzfESInuhzolFRfmLhIJFB7QvKLW5wRgLMlLjW+FfPfk02uThaqI9wVaO4OzV3D7vjG+QhkizBtWSNVJAj
# DATA ZaxCiF8hh0s6TiWWdviE49U+4KR4Z2YLVGK7oaLk5PPrC38B/U/LnP4/qyp4uv5n6crVVV//u7L86n/pf/5S+t9N4qPM2iuvcMpL
# DATA hGpWOLckUQTqE0fKyjoggVHySrECIaW8uqp+oSJI/T3IFyhzAPq+9br7ymyEviSqyChTf6H5T/+tE8ioJ+PsZIjyHVc4GcGVtM9h
# DATA r6pWdAjCy3pBV81RLAL7wS6I5P1NHvqswT3szANHq9Bnze/bb966c+PtssnHiaizHU7G2UEsCEnCxhk5Lbsj4/cTRi2i9/N7L7WX
# DATA hVGJhWrbrY3trfXvlmwEeAcSXuW9xYROsQxHxphYSjduv7t2a+Om3CqIm+JionnQyAyFpxpCtlhSMJwt0lTBBZ7B01L5PIpRv/jq
# DATA q+VZPTI9ab2Dt9Wb663NrY1313bWnUQKdDXJhJoEVlf8BFbawXTBCXzglaf/OvnT6IlskWhhJzGR5TJAb8lVgZaipz8IF2LGIqgM
# DATA LLxda4E7rXRabWP2umLIZyX7a++Ywu6akqrHHFYq2UFkBOo3DmJ5cfUahW7fu0fJuOyyGEQ7GHVKB2XUh63gI/kJXPrS8qscPWp/
# DATA VZ5nOji6m7gpKi2eIbZfFwV4SkdQIqC48tAxQk0mY3n5gGIkUfp4gHbuJJnN0tmlS+KcoByuKAIo9Lc6D06uqU7m+gWSJ8VnCyjP
# DATA 2i01V7fX3l3buLX2pnOMVYA7B03brd7mN9vZGBU4ud3+bS8q3q9Np5Ug8mDDh+rmcOj4TEhEKT0e5KSQ3x91OwTlkPbR17bs5Iyg
# DATA Nlgh6vcWnrLTNiY7wVONadv9mVb9i+VcSnfXqn/Xrv495kAwf7Zq1T2gX7BRz1NW7F1o0gV5oGDyzfZMUnTYbNQpT4BGLNUQsbJF
# DATA yclK/bBd4fRkyAIhv795Z4vc2BmEQ/uv255FVvv6T8y5Q/2wzzEHSBNegPRRvaK64D6FKtStakiDOobwpkaSm73eUBnBShE8gSYz
# DATA WBS3As0BPMPfSjenfitkWfX7R5OM82jhj8NR+4iYD10YrlzdKiGqc2v0Ei9/oA2LL0Jy3IG91FRj0ZH4stum1f3Wzs7mttS8tf6/
# DATA 3d3YWr+ZOreO1tmOzLauqKqB0m9u3XlzHckYsFmst1AJx0GYWJuMjwcjkUkbSfomCNRAZghK0Bf/3lt7d721trnBNw2IFxQwEC2l
# DATA Z0Lga99D+Fq9g1kxJb3YTb9XBenlQXvUyTr4F7l5pXCeaovw/5bS6/GSm6MBUOu9RM8qSkue1hK3OjFo2B6Pvb1PK0oS+hr+fYOh
# DATA 7nqINlDReUJz1qAiZAULaPRdjf6L5a6hVhUkcqUaEtUaKdfzTOvXDjMkHDPmSODGgXzKQDH5gTjqpyT6wqZEXXS71+Bu8A/WwpFh
# DATA SzVcG7yv7EmyfzhGqn2AHWC9AqpdkclrLiJEzaT/ft7c3cMXSIa52yUeDr0li4yqfn/QOYXJxM8vN+m1mLKudw9L+PT11UuUDwn/
# DATA Uz5zJu16pF+qYujZOfelNsQEtm9OUGFbQ/68RM9BGD7X00zuZE3yIuMs6VIc3h4AH8wVlWvjAeu1iJsDZs5MF/t2fvCB0tTS75ea
# DATA zXRAlmWy1HGhml5Sr7R+YX0WnXpriAv6zLpVwItzlUkiOTvowRlUm4/2I479fKFEm7tUbr6uN7Mydjd52Yiy19vDbp2N4XVtDC9f
# DATA h4GXpP/qqXLdxBGIarocGYDGCrqumhUDeNhqkanc+haqz5tro1H7tNbN6V9BpMjLbyjDuvxbk3/hW+j8S+5HWE851l27SfgMy+0u
# DATA 7r3BGvG5e1xPL1OobnZ3a+OGCk1RlYl2HQhOuVTWKitYF19fZemS2IfRgvfR2PaPEMpSa6ew1FfsqsjJCj7jp1HNFF0OlQTKEDwm
# DATA 5ufhrGCsCzMNEIq/jRdMycc83RdMma+2ai5dRypD/kskMkCB/awkcTFGDhABRi4doCscil9RDlbCEhVLUKGQIW3YEgY9mnZZbq59
# DATA d7218Q7+N+SnSLRWon9tJ0PBvj06vakCjUoMMoPJilVeTdoRNOQqi+CHgx4QaCe/hgrh41dlgQZQKjGMOjQdFsaMVaCU/iCN3AdN
# DATA m31iHWnk/qVSjho1xrKXZCWcNGQvwrgH6XHIFhapvFgWYfHf57LlT4v154JSt8kkG0u9RZvL5MPdI4i17IDSiWPEZ1XSEJAbdf9+
# DATA We/MXaxyTwFPYnH8L7FKHk5Q4GnP0CaDnFQIzkhAoIGFHZX0QIy0Up6v85LroFplGNdqdQjSB4k6mcC82nCM3IvimJSiOaDnsKC0
# DATA wVIzCXLkonOhfMm1q7jtVG7laN7Wf/rO40VHFnf92o0b69vbre/AiUX2lnOEkpzOZAf1hAa5iDL1/L/tvXtzW9eVJ9p/81Mcy/Ec
# DATA gALAhx524KAdioJldiSSQ1Jx3CCCAgmQRAwCCA4oiaE5FTvT0+lKKqnpun/cmqrurr731v1bcezYsWPnK1DfaPZ67Pc+BwcU7U5n
# DATA iMQicB77ufbaa6/Hb6UxH65RsKwt2mvF+4IfdzugY38CJ3o5JqR9fDNKjtpj8v6IKF2R4ECnRg5m4H6GozolbIMTxJzO1BqGFOMM
# DATA iHYgFTvDC+E7tPjjqtGzOLDuxQPY4fM5mXkIytKNApaDWeeSgoybo2aYWN74LvebYMwk/kmwoOHkCJIzpJRj51/js3wpwpd0iidz
# DATA YCpQEuTGkIf8V1RSXzlWFigLtoIBEgnC5izGqRKDcXZ+LncQ6lDVSaLbsMLR4MBwNj8vWXEojI3zpgYi2UrR/DxN33ngsGwMnUY3
# DATA NAsmyJazGB2mRNMlQcfQd/Eb/pyXIo9sSkwzeqt0z43imtlqvt+iBIbTl6DYL6Ue4hGEuD9e3368CeoBddb0NUGQtcsEi1NAiCUL
# DATA BREj6ULKnpKGhZevmmThB1RRai7YGkh6pp6CVgc1hXL5I3iy3sABX9jS8kCDTD2T2pSMGuXNBoR5yZr1ZkXXrQa8UnP4T87hXt1Y
# DATA f/vh2upOYJjN0cVItjOxt01A0dEXtEI526n6qnzHGPf2ZNIG7gWwJD5lIOZ+LJNf2tmyjXGQhfAQ2D2TN/12nmcFqhkNAwfaApSM
# DATA Bz3xblJozOs6YZCLRW81qy5gOBg/bTmMIOQR8YemlXMPGX4B75SkDyBHBlbnbO6liJPSpzFlGrxFzAWkU0V7VWXv7m22HOB7jZgi
# DATA HSCxnmNRoGwS5H2ISjN+gXhCM0VWpDZBnSX5Aq7tplcc5+/91vz/OerzysOAsu2/y8u3X7/t2H+Xb1/7/39r9t/t08G+OHsPwFgI
# DATA wSnkaWN7Hg/HvcMeplZumzmOyAVPJ2JA+QoFPsws9WxiWHf5CufIlcbYg/3BpC9/AKymeEP+VNHAV2pDhgP/ZazFP6i/BwpKP/Z9
# DATA bmV7e+3B+qP6+g5GPqAgAomKxvGPC29Vyd2jEe1OmjeLb3mv4435WmX+OzHwscojsOjt99tJEt3H5Uhbjd51VIoKMS7EEAfD8TE4
# DATA IzHHSrX18eZrHsOJNbKVj96O/ja6s7RMfpXslAUJo3eT3d3X3np199niYnn32dLB7rPXD5oxszDPimc2PaaOtli1ztujY0ZgHm3Y
# DATA I+iKb4ww4qJTlfI5bQkMnkPmAoR4iW7fvhU0T8zeQXiTeqgKqZAeqhD3OoN2rPaTYqUPiYPZNG2dzq2AeP5agOKsqGBNHAYeEdCH
# DATA v23nbT2oBIAmsC6w+t5Ba25cieWAYf/EJfgrOtahvHbgEgk5KjE3t/6GBj8nLx2oqPv9gpOZXKyYxWfSG/bmB/BNrJsYoL/GkyIf
# DATA JcaqBYYjplc6orf4NTTY7idq4q9o9bu7dC7vFN/KVd8lqJ6zy0pbVaNaXmpKMqZUg3Ig0XKF1C/vyXnpS1cVmJbbizQtlVgeruA3
# DATA HQF11jqr/wvc8ZXy34vOVlr/rdy8KS4tuNeK8zTskFBw9p6yAIdUQkYRw+FGutSMKGjEktvMBLxYucnNAgl2+WypcWeAEcCVPG0W
# DATA p6OVt+HIvvNOHFh+V+EGxGsU4HfWh5O3Af/HWargXcMjUQ05sFrgNdiXb9S/qDC7g9Hi8u1onv4YdwcAOQazseSn1NZPze47tLwc
# DATA PJjlm1/M/dmetF2fIaMLN6OlornY4PGi3c3L0RbPJ5QnFsP3HYkIFkcf9IfkmWIvB+mrUlEBz8BY34+neKu9uyWJcnWrvrIzjWJL
# DATA 8syRRl/tmyn0FXBLSyU2RUovN4ueGhtlSYih2X+f6yzxNehbq/4j0V3j9/o9TyV6D97tDQ7XNpwlmtK+x5v3V3bqrXuPt9+zNJ3y
# DATA ldNet99hvsezbc6t9EpCqA5wSUoKSIyZjkmKNAnLRafgw4xMBKhPuhJMNaAfSslOmD7s6xs7rUcr6ysPlOpI6Qsz0s+b7Fpd93m2
# DATA vmUxbl2D9UwYwnAWigH5C7PXh+BPaTYQUcp4xgZOmzPZo6lggoIZI0hKHUvR92rIOvBmEX4t3U0TT5yyWECHzTsguNAGjY5KS6Wl
# DATA 5TeUo5LteYXVhio0KuP+pjWdb2Pj37gkvZAOvhad6WmVmSerJAj4NwyxAOEfz+c03CCWda7UO9REyhGKjTXFX2SbZvH0jLsJKHEk
# DATA g7EogEljoeKm4JlUTEvK40EvBLyTPYarG482N7YdtW2As/inO9bjUuSMVM8Xg+q+GavX4hBMZwMGC/R1uI3ZQ6Rv0u8515SgiDOY
# DATA sSRoecEeIYm7Nkvccei5kEHRSbjKNt6WpEkre4m8QbbSRjNUleU1y+UEscHcmhrqh10uDAqhgKD7HT8TLitAzwV8t0EA9E1H3Yv3
# DATA pLobjxF4xbfy0JzKKppyRcgLliCEz4IkdGv5cvxACkAaEJS5Jw8mU5G0FIo24GmfFptSa+DK7SUO4JgrLCPXxPFH3bRW0mBgJBp3
# DATA 0XPGUeoWrQ2MC0mvRULL8YMNcZ4DrxI+JdYEN1sqNpaalvO5xI5rVOHwB56KN8RzN+IbBh399GSIogE9uGhmLOrIy9iRAj5ZkiIr
# DATA add7ffUqPC8E2qpqArtKQ7TiIqtXYpOtwL3vRXisLGBJ8hgJP8wU9vGrcTE3Y7EPh+bIUTOXqqLeZkBhIR8DZRQOqtgHUZf2qlQ+
# DATA YUQj3qstFXHwjbE2nbSYrGQSmsI0MtSeLtgCTY60Zvytq2nPr0+j0hBaYhpONUmo1NLan1V6VHkr2G8fHVhktmardt7KdHkVskd6
# DATA yNDZDJvOlEIeM53qQwbYDH5u+JXYptkQRiloX1EBDXWGMUblONAzDfFGU3sqmcmhrP1dvuUqUedm3NaZFGVlpE1EvQZLzodd1Aey
# DATA jrvCWUGKc2G64KTnFnkYtVFxEhxB5R6RCkZAnNiLQVeLeeecOpE8KlQE8QPJUSWMI/GFvfi4lyTo72MtprMYOytEOO60OKhQ6KK4
# DATA xC076j6TFcj0ufR8r3Mu16G2O3DYCmF61DAEgJG04CTEZw08OOnTgj6j+odm66ySsro5rEAdyXT+HUI2q83AKEz+SZ3w174xgFSD
# DATA p3MxhTksxDBXJ90JX8RjkpwCdJIipNotOQfnIW0Lvdvwn25CcdSghp7HZn6J8Z2V9Qf1EGPXK0pWTm2m7HDONZ/6LHH3eNgBXLmO
# DATA lv8vzU6zWKmT0pLF2bk0x5gM5nhJqdZEhOa3g4Q0VdKdiUm7onAWLw7xY3l2TBGp05uevlOm96UyGo4Kono3VMiTmoPefn55uFFI
# DATA OST1eZUR0XVAokK899inAA+MnZPjUaJc3rqDBJyJ2sl+r0eKb4jSA5CS2rLMSZ/DbZErQGYO478Xx56DQmgjxTXwin2SIOlFCXqG
# DATA qMz2P6gsZRpTqY8baBZ2sodBOViaN/e06p3HgczEkNSU4Y/fnsuiJMVHLtUhbjf8UWE44JLLUyP+eI0KzRq4cUERakd+hU7MfqWS
# DATA t6mzs/Wee+KXT+fZWFQmOalQpAvJAusHxRkylFqmDB0DMzk6x98uFGE3txpC5diaO7r2cipdLpeygICKuLY4fB1gRyjzSUIaoRTH
# DATA Gp3P7bg96B2AFMKZ3rSHYcNqXjB5m0zMhRdhYT7DqefUcJhK1NSDBPctx49XJ4RzJDGjoKIpMuWq5NwT2LG1JbXNdQcnxwh2WpBE
# DATA o4eu6WSim6ALtKH48LXruoKC3nSL4YoCIqtBPiETIM4s0JHR7/ACnUUWMSpNGc+UOsKUVQjTBAN6c+meRmEuu3Q9mNPf5KmS2Qdt
# DATA vaU0YrSTbh2/QhygN4eSOsbghp4IuZnLnHWqCJXJ4FzVNFnBGfnsjR5tuScDUvXPzb6xh8Y29+Ro46rBVNUxYN46L/x1IIFb/n/H
# DATA vUPG97tSF8Bs/79bS7dev+Pivywt37n2//s2Pq++snCSjBf2eoMFCJoYnU6OhoNbECW2MZqUBZvgnMYQOtoeaLhMD5fUgo4ELE7H
# DATA K5Dd6drjQ/S3m1NegaNT8sYDTQasXOmJJ39TIO/P4DT40m6AHnwMZCqQSDLg5TfdL9D0Ipy7dAK3IBRNp0tDKnY0HeNPnK7f3hNs
# DATA z0dCWGUAZK1Ke4hPWjFfptWWClJW4woFLMlToUzPUgGvbDGRLfEqAS1IwDK4m7sY41V9Fp7yqgyV0K96tmRTB83x/UYXaxD0b4GR
# DATA HLXHiEeyrPBI8IoJSSIuwJ6o0/bJI63ssn3CTbcHKPQGM/ONlfSGu+PadqfjUXDdxfTKpcEp5yTTiZSsTgynwXaLkj30yibMBiDx
# DATA iwZTmrDpesaoSLvPvqFMqxlqNW5STaWG487W+G8pFHOnjPM1VsdhMNVjsTJrsArNE0xR4uTIcJp2vyfEpEQvNDfoLOGISgy8vDRY
# DATA Cl1WsbQynOKllrPUwmJiIdRVS/9RSjIkox30WWe+IHvDiCHUeWnshFgo54n769sAsmI84uPhZGGxlKb37B12iuXsmxpKdgb+QG81
# DATA 1elfqpYpkR85rVtO0dap5ipckFNBT84c0JPzbxf0JIcjIV0r6KaXbGdlJqqSdpUGk+Dt27ecDte03zUO1RuLxXTricpUlMItaP4o
# DATA S+JkSJm6C/ivQVKgMHsiRgAYtb1aSxzGnY2bUwrex1qo5RzuULMJyV4ioYBPJErFOmXQRIqlWhuHOOKiFp1Z9YnGYXQarWsOdpNh
# DATA thx8IGp8e2tjfadVX7+vk/GhGfcJtlO8Vjx3WzTgKr02KRsZiHQtI0oQ7Q+XZ4NzTtBh0uXxvgRHBbR5IZlhUH7BaidV82p0H1mG
# DATA xERL2PervT8eJkmEGQpUsLcKYZsMEfB8H30rMfMnF/YTgOGHW/IVjrUlDAJxnYJg9rog+JIvZ4fw0dvHe73Dk+FJwnG5HEWbsCcz
# DATA vCU1lOZgQIA83sDnjWs1pkcKeA8fjhmSv2DE4heMcmaes7QPtg+pqUFODO7GynHGclMlm4luVGDeQlYWFXisF7ykZTW6GQvrIIxK
# DATA YLteq14wD3V7wtwnHBPqqb/1KhPTpZCvVCXAugA060k6dleQdauFafWRPUslnHriccrEYJU1skkT3n8L0gBYfvditZz0J1oJmHQJ
# DATA WFE0UxupNXodmdG4FjOBHuCC5hBs1jDDoCV1fh/BtFVRw6cDNPhhkZUxP1Qll5rFJuV5PNofV3rDhf5wAn7UCzpc2IODsZxcjEEg
# DATA Uoa6pszsuCsEkB6fo+xGLVCjykvK86dq9wU1aep1JSL4jbRCnv3b59OpDwrPv3+i25j+4eqZ9RRPpftJ9xgc1EJnWCeCvOCBD0g8
# DATA AnluVBdU4DwFkkMdvnFY3oGJhBp4eIGAXTdDUJ12OrgpOqsMiF+qVaE0y+OBvTHoKYxmrvUF/+m0seKq7FFG84vKC5ygQiDYWIjd
# DATA kOcSpZGagbshfrprUlwqNOaNl5pkCKtR7Ph+ewRZxFrDk8noRF6cEO5UbemNRcU0uZ/ULVCE6gEyUotyjD+Jv9aZAqo2bG1AwzIH
# DATA UxSP8BTJGJnw9QTlXwZCSSZD+olwKBIMBSFezsHuwtAphrcpJZ5B3y9sNWVnxHgnA4in204IuL9gJzyKIb/byf5RZJwYICHki59f
# DATA fAw4SdHF1y8+evEhZpGEpJMfv/gF5ISMLj6WGSVjB2oeXOjfHwhWER3029hjRnD6EDP5stTBL0voJwRm+gSr/cPF5wDfRLU4iSj9
# DATA uiBTCLjfDAH2ZNCDjMWiQgMeKrr4TLz/Z0xv+U8AYu6XsdoeMMQogBhJGYcb2ml3j9E8FvMFhLMy8ac+DZXJPKLNrk6Gqgff/wJT
# DATA H/8cE29+BGhXYmTC+T7FjcBAF52ZVdSIdlkgRspQSPRPhgyiAEGWdEsdh3sDSUTyEhAaw3GZ4FtyAD5Pa+pvIpN0Lp7Hbo5QeaDw
# DATA s8wWDuKL/0UZoMVwfHLxXNZWOFNL7rzI5PIZInxBw36JmaKfAzB+iVr1SXTmLd/zKlyE/p9XIjMNNQPaC6r+lSgQXgZkMEh4+uIj
# DATA 2xlXLy7BLDSXQicRYDgFwuhBFYvpmuXFgviQMo6zVigoBAy9vgYPy9PPtQf7R/aJkUcbZrcAw/scs8ZCZu3fT0dHSyF0S4XWcP1l
# DATA RlaTZNyzzR1JD4ZBazgWdgBJsWmOgnpU6tBkaCPcKBQtU52nXrO7/39baW//qDjQSw0EU4eCtCpFsjuMZkXrvswqnKDe09kVHVZi
# DATA FKKJhhToWg8rtjvI0o3DgUBPcjgI4nKMrqyNuHzAb8K9YrMpsULYekFxSi2yBjI0FioL+RIZeFvkhaiyYHOu09D+LCrrd7ujGiFz
# DATA w1eNYmUuEm14CGVZgEg6/WsuFahat54XEslaHKZkFv5IWvB0vJIfogUrzFusKD3xs2rG9JPqUtWS+FwazwyewtQpNZ+5FOfSgmxs
# DATA aYkIhiHQ4nkiSSl8lMuDYRlVAyNMV6CuAUQY8iHM50qXD8A1Efcs9hCBGQaxyzVWOGLcnOObZ7lmO6E3eNZJXbP/LFbq73hx0iZp
# DATA r9ZAQpM8AsuciYmPXFSTebFCuQ5gN7XR8KdBzFtesWCxq3QExcMX9moruirzAIAaf21ajzY403xTHqmsu+jqF++d9Pog/Gh3P/32
# DATA jHBgtgbPBQSbDtGmKyYttazTKbhvKe2h5N6woo51UoVdhmxjovzAKfB8znLfwok0eFTR99xCeEvQTUuzKWYelJbTyslkH6f8AK4U
# DATA 4tfee+34tc7Oa++89ui17b8n37ag11ej+gYrmmZwzULEh0h6hIFDFkWh4lqjcWSXCho9EjCMINbgmJQiC1q/KhchRCWbwZzVSJHa
# DATA +ZzvEYKNK6kWFOeyHMmo3UT60pks35vSXGG/S7+Y30mtjTVS6qoxWnYdRvI8c/E9bSetMcFzigK1Ckziehq5EtTBvIWhCg6TpVNc
# DATA udymA1q5/NOTHqbPVeMtmaUb1GSWqxmfbkCAsVuImfrkaJZkMGdTo2L310IYTYUt5YAMtk4MnhCImPYpN5JI6PYrN/ZOyUh5YODC
# DATA SiHXW6Vs7jfxLVlr0Ko6zstmY0zIWR8r02yOg5aZ4heZQjC2G5UuNs16EsCHDZlAHIdVWaqriAky8EawxKYZS9ARwz3qt/cFEwPA
# DATA pPg733G8/XL1PaVpZv4rExw5MOakS1XYyDyvhoKmmq7q0YIG2Wlo5qtT3VqNsXL4iiokgGHiLbUpkrynykqR0wNKPC2G6yShzaly
# DATA m+Qvcmi8cYAe9CYtbrTk4MbU0hD5knsxNLMmfKAzbmjYEE89CYqpJVsox2YUvUOeKujVaHsyHI0QJe1QItEmdKkSrUSSeWEirV4i
# DATA 2szZZdGyJM7iEYLWSncqMYLP0AR8/17Fm1tqtNK4odzb6UpOLn5IGSoAQzwvKKPcoQBik6minrVBr6PHDRzg/E3AXO7G677faQt1
# DATA NRD0U7i7WAwHbAd2JdW1S+5LVhVXuhW5Wx6N2JkffnXUbfcxejt7l3oHHzOvwCMnSdidOd+OR4ZEbgCoa4lvxXTl1LUnpJWfZr5B
# DATA h20y+QBeXPq24W0YWsDGMpCrTnfq5cPTvyjNKhyDWLeK4Pqg5PgKlHuk/fqaz1ifoWovVz7JKSqTOGyr3BNL9/3QNMm5r4m1OZCj
# DATA jgF5mfMnZ55U7B1xbiNlueBDnbRJcwbp36ceJ3Vughe/BF1jZGpGL7548Yvo4vdw5sRLnIsgOAKoACks50FbD6iuPkKt8ZcXX4O2
# DATA EhTHfwKV8deoLv+EO/DbmWYmRTORg32H9+BWv30KGTxIOXP1OhXmHPPz8myht+i3OXAl1KVzW6jxRQdT64XfLb+clDgBWQRD0apt
# DATA lzbZ/FuqRuW1g3ac48Z/4I5F3v6kKISjZUFBbo0TzBwknZUrK+PDE2Bnm3inII2cou+1VktsG61W0XgTTIytNr9SiJWWn2D+QR1S
# DATA AzJJ9oecCCAR4oq0mKG+UsoRpPXs9juk5aSwLRKf2CwLv8jqRzY21nwR1g2a46SdHVlsrAKcynBEgZ8yJwxanlFsQvscJmA5GfdN
# DATA jV+we2VUHGArMwahXMawGYj+Ox11ayphGBoUa/Id/ANvJfpUCb8qhnFScFI1dmkyM72Dw1Iy3SMsDoAPkdOX2M0d6Q5vGtZv228C
# DATA KVoeo8Jt5Dk15HCaepcP4as0XZYshddxzFSAJBsLFsH/1rj9PXTN5eJd7xFv43QNdLRRfoUGKsH2Z+KzQWU1dUhzG/VgqqYaJCNq
# DATA fUN3q5k1tZx80eRp1m4j1f7mw1Q0HejwO5/k8LtlAMAr6iyBv5QpQCn5NfW0xCoB876YtBbaPVotpIBWC5hKqxUHXE+J3aR6SarM
# DATA HD/onk7PywFmhK6D/joGN6P44t9wK/+Udu+cBiHLCgl25TejgMmUVc4lMoxyjiJMqw07+tcvfguVQGFkUIVN/o9QOtRfiQQlPufW
# DATA QGIkrPpjfPdDtOShDCdkAhTpSpF47UNKtAS68n80coZjyz4H2kVbFtYJCLRw2qxBeAY5DRikeEopkQpLfx0BXFcZ/4UH1SuHf8+O
# DATA /1pavLN0x83/vby8/Pp1/Nd/bPzXloZ5x0Qd3TEhcJB234v/St4Um5Nglnu9CaTikk4OLO0l+WLAfNR4mT2xxf4JYaT4y0eEYfbF
# DATA v/j4sJnMyNjGcFynxuLXui2V2K1kOO+ZUlPJ8oJnebkHgBW9ySkZcKsW5LMd416Idxfjyk+G4EAP0dNwkHlf+rSTR7upVowNhyJp
# DATA dy0WNbKRFSffqC7fbipc6f3hGBBUNQwQBqFrj1ZK62bAISh8Vc/alMRS/KSXMgFIzYwwjGuwVX+wtr2z9V5s4zuZyE5U7mF/uFeI
# DATA 5yW2q+WZLD1CAhXPUrnhMWAJanbwuKwPkk2iVicwwXnS5j6A+lc3tu77CZmhpEwoWjVnviMmucsHps6Axp1T/YBL2pVGOtmr64EB
# DATA DYqyRkSIj7lr0swmKcNkRdNBd72eBjOKkyvw0/aTbjloDyW4DngQgPZ5iQUb+FiwJ8gT1EQ7Nyz/9oDwuuAoc56nj1pgf6mOZh8F
# DATA ODfEoPdThJAysF6RgiEQAAozJH181MxbZBMu2SksFEt6JQxjadL0zsYGwFe+h0S9bbtFURkybpePozYGGW6h7U4Zfcy1i/XwICIf
# DATA UtL7H6NtgLm3DEMRB77us/a+pFiZtI7YsAMInrUQFNG3HOcyZEfm9RBv4zDDc6Pu9FVig4UaTweoQ1c/FcI6rTnWYUryBlbaw1oy
# DATA irdWlFet6VJQMhZcXDz3+Be+HIzOMJT+vU5iWC8so0KKBUPGPxTtAIWBoOSEUm/cleHMgTz27fIBBA2fLS2X7t4+j8OOiVBSXha+
# DATA urG+s7K2Xt8CzM76+s6GvZEoQp7FiDIPDSAXfjE8pKfTB3wxHsOnhO2mJ2AhheNhMGhvuJD5YEg/rmJFplQxS0jJuR8Vi/IGMiuL
# DATA axnxFilWDr07zhAsEwiLAS99GlBDhSLjCAxC1fooYypyxfgE4YGMIiuQ204Qgx+X1FDFNc0YTsdwEFCISD1IMQfQsznu3CJ/PyLX
# DATA MhUwHofQ5IJ9ZCfGFI/nuRCcDXqYsBcA/GExPzkPAgvqRRtQ+YctP2bKFCc2OYBj7edQyUbj4dR4YrNRWWiCvZRopA0yOMxjPdzV
# DATA lGjFoJM1jVRKP7xUoqkGTG9rU5AOmGcHgEySrK6nitco4zrAZU7dw6Qic6HGA1MJ7EMQYl4Wlrzbk0IxCysxb8qUQihnihlrSiND
# DATA vvdw2Xt+aXFxsVjMhk/MHqCNd8UWEs6VHPL+zZGbuJgT5J2YXcOWA5uWqyGH6QqBAB3Czl0pg4qYm5osOZd6NiTDzM09rD9YWSXZ
# DATA ktKcb3/D+1/eLVBiKLC9AwN1UUy1gBS4KynZ5XRm1xy7lT8SEiD4ZDTCw/KURqS1lJZCagttwNqpLZ013LSosCgOu4aypjXuCrEP
# DATA zgrSNaIq3RGl00S2B17Rl+41XoDyD5sCUZAe+O/4jikbL0Z7gTkZ98ysurRrhwGHkJGpLkeEs1JgtUxjHmFGS4mCw5s1vIwZhmF4
# DATA 6qSlRcuBwOOiMuUUpDWYjg5yUqmK7VCnop8oJ/CA2tLyqKLc7eplDyjf8OHkMgeTqz6UuKHwB9pfxxLmjYVCPmumT89ax8CwSgN+
# DATA CgyRKCoHxoBNzvrXK04rwvA8WhbwHXSmNU+tAaq51zHxuPTdYr5I9SCPz+d7domIdJODOopJ3Czs9Zki48MYO4syT1OmnTi808YM
# DATA J438pwzLz7vh56OZ8fThnzxgTI2fDj+jvAJ0mggDbl/mKGF4hyst47gw9XDhnDtzHC1e8lhxqSNF3uNEzqPE1R0jMg8HV3DGmP18
# DATA keL3p8ljLudJJP8pJIASYiJJ6CMH5r9wddPakUvcFKw0TXAH37duJ1lV4hiqMqfIledXC2FRUsMrm6xRLUg+67oimYq19UNqSXDV
# DATA zTelNa2ZyiX3OTgjLJ9IfyjMP5olXiA1PVp7sLWys7ax3treeLy1Wo+tQFvpncThRyOCuNFMXcytfp4uufNlcvsRpNkgWCjLaIm7
# DATA GxSu9ej8pG0W5Isepb9Sy8G1UwYAl5NK//ZobfvRys7qO74FEXTrXL/gy0jctMFIlyuaHUKEzT/77oWSMfVQR82DZIEa5DkRXe3Y
# DATA +iLrRh1oS5tmLKwjP6MbvWSmRk8RhJZRCsJZyiO00qn2vk1PU2adlJeJzmHg9qXqyTiOBSq7zKmrARK3kRG5vlW/H6fjluY5NLlI
# DATA OHlGbbu+9cM1tQpfRYEiicT+j2avMiFDScsX7eYJxMGJIYj2xsOnCSqvRyeTpDLnSTaNQOTSfGjhNL10kiEN6/TM1Jcw4bsCQcpe
# DATA JbUw4oLMmccAzS0hkwMR0JLwkVbTQDyMg6buSU5kW51xr8HrCVvKgpX8TZAt5gLgXAFzvqSShitiDHLNyRnrutYDaB79aJrbA7cV
# DATA 0zpnUeTKo3trDx5vPN6mKdlZ2XpQ34lnyxFo9F0nClyUgfAe73JybaHgQEXEGKJXDYToKU8AbUXiS3j2O1c+MicgCAtRgOsbnBzv
# DATA KXUGWqyRj0QMjMYYbFD7mwpWRCKCj7pjwFFIEFMIEcdwUWIUG2iMlNkaPI4w27YSybEFXHdurcR/EmWEZQm8Cm2Esaw8u6JRGTP5
# DATA XAFhMEImKFtFyKoSUHuyPzKeglnbg3yZg0MN27sppk+cv3FtweRCi/ghaBR/TRg62DLMicpK+gHw/tKNzgCnhBpNCFDOLtKUgJ+9
# DATA g4MuqmfWNnXpxxBwCWCdURvbWYnWcYcQ4hzQcXtguCtCjtAuwBUGmYQjQzrrW2tfvOU9FRXP0ECkVzBNfSAFUut0wVyE90hH6DBu
# DATA oodnTT3piw76MbOFxqupPIwLOFM+j6wTUA6PzuLTpXqhTpj0zg88SzvmTwWkUjqA6VqP86sRoF+NdgSfVBMCC4ycfCRfldMH+9WT
# DATA LrLecXLUGwFi7YDgjuRBq8P4k55lKbRbmKMa3DP0A6GdIyfWl288CGR4hziKNsTztiZDpBaDFHKaCfSiuATS6FwKjqey/bCxp+Ja
# DATA f1Ty93BK+rSE9jXy0zKuDMeOrVK15ZUZ7UtuUY6crRHB00FGUzwLi8UsXhcURJlhSuouQnbhS3jXEeUFIPenAePzRRtmx89sZmaV
# DATA IAqmy2Z0KF0q0B/KjkqtMnMl2zFJefyJAbIH+TTkjSJvX9M38SXEPd0LKeZJRzjDddfco6Qk4s9lVpi9e45z0V8YaJJqyVi2Oa0g
# DATA L2Vq40ovEeVPIDNsAaejlOnU6VqGpIe5v7n6hx7vkO6lKZXSLFz3lpAfZk5+tYbrq3HoSmkDvRKqWIth0jmihCbZgC/vtC1feoka
# DATA zmaecUNDMVjEaqPEcDlB7BlDwvVeQtWa4eSZjqyAqXX1g3wZPERk5mO797znBFs0feeZ6k+Sy4tE97KkGhSfDNpP2r1+e49AVuI0
# DATA ffSVHCfT1dTULkyeSA2MOThbXNobDvumf7o6kmSUR9HLVepnoyoOeE3Hfx1L1c3Ut7KK1f4/qWR/HgBJVafodueUIWEUyPKyxDQB
# DATA sAbOuYtbxPFQ8LvhoLePWbn5eYLsOgJAS++h76kiQiBa4eUy81Kx/fzt06Hj2b/VRQOvvu8vmKKWNsb6aSAkG7nCez9jZUJpDlpJ
# DATA EBo/pUtWOX477HWf0QwbuSOLHWssUAmFkaleXbn/nvIR4l3VUmCrcHKts9YR5lq4Q5wDE167a1yS3Kw/FMfp/Prqjc06WUNstXU+
# DATA PbtGe7BaLFub0iIKWM6STAD1wRZOHImkaVeIQfhUn0SGwEqxALHZo3iztLioECf2h/3hOFCsaSc2SC6rraoVDFah0C0CbZQTJnU+
# DATA RV/U8kfzlRrPuCloSa4kqUoFXZi7tKHqm4gTC2n6QIMnZ1eBm6LRdgKhKICu2JuI51gdCFBUYELsjkDjg5lLpbJvmnzwF4sBa0O/
# DATA agzTEKqraVQJHLnkw1PtLGzmAG3B9tr6Awnfipp7pe8zSZHVXRsYxwiWq067D0YiFj/BNIiIkjhPHNaSVCKp1Z0ctSeGXgGmnkvE
# DATA mFGgAlJJHIIqDPUMk6fDsiQIndFR2lraMhkOkkSFcS07nVOEak7VFcBZaVU+RqKKaFWLIM5qAIIp7sVSXqUZsLpEoWzqUG4HFxoi
# DATA AG03XZXhPkF+fuZZtrlG21UG3ZtkKwPhhNY9rQqgZeOITeaRWqwnWmg19xAqjobR2e6AVjNm5+Ux8c6T1VuLS4u7g3Mz6/jxUBxK
# DATA KbkSdbbB3WpSU54I8j+2xg4XJCjuOUGR6Stbwmx97MpLBQByC++IoGONUxMQ8fMMQoNvECggD5hdKpI7l7vQnewv4HMLmkBIRQfk
# DATA QF0smiliFNXo7+C6Qt2yp1DDH2MwseBdNZkGGCqX86LZrSpRTvmVEJmmBF7pUjjnBzTyDdgx2jqlnGQMsj7yWyYy60IJSYvSnZ8X
# DATA nSxZ/KZ1mMHcSO1j6Q1lMq5A9u4UDvbOynbrfn2zvn6/vr4j+ZnU5uSAjE7LUE+56Y2owXIY7TicpX4GrGJ1Vp0BhtiFG27qKFWc
# DATA Lj1VVUP7W+dtFHKEnbT7jI5F2zlgQwruPRRnTnGAe5M9luQuGYkRMv3VX7UzeEQsQUTHkKmMlCsJHAMEI28PImMQcR/WSmPFJ6DV
# DATA TTwBHiinqYaRh8icBxh1KKaZWowUaKCUeDCMZ0dY1rA+2a/lf346HHPqmzYgsw25RvtuakhuPjXgJWJ7yeG/3W9RA9yIXKNZRbLg
# DATA qN/KQ9HJo6RKVIH2KSG+Orw3qzh9Xj0Dqqiasbm8znRQLjxxXgytn3P2BwPU0I4Fa/0fD3GbSiK5IW81O8Zcgg7UScFALwqDejm4
# DATA uCmrI4OUJW4uJg2NVQbvbosdtVzkPjUPKlaDPL867UnXI8Jgc0L+ZCbf1YCHXKpnjPMmPajF9oefz8fz3lY4YzmUvgqPDxgy7hfI
# DATA O3cOijfTrQWov5jL8LhVf7Qhzu6oVVjdWH97betR3QHfsBd31XEdp/Vu79H2G44S9CAsB4W8wzFbpYeU0bSWspJfpW2T01xmQlC4
# DATA LVIvo/gtDeHyKufOPOymtJGM6zmrMhqnWUMxHQDUeF6ynGJmYhVn+Dx/5pSlEYyVVVljLaEFQCOd81Qs5OJxW10opsbVcokBUvLb
# DATA DtlrQZZAwjYp3LgNBiFfyG0GRx30HlnE7G/keqtir9M0rFRjjywZXMkEriCwFIWgiVpuuQ9IfTGr9wO4qhC0Qww0zM2n4a0G17LJ
# DATA QmYZiinr25UvZqjFGkenHBcgOEU0CVRhPHUyoIO2F7tBhxkbvYADiTyDVzCSKrOX3FPON4FWB8dGne5zFY7EmKrYmh0aNzMkw4TN
# DATA zYbMhZF0YXLNUAJN9coiArrETk6nU7n1G5yy6qX9UoyxKt+2oZHSwDi0RJxTGre9ply5XJHoSyKAmT7/vqhetOthRZOJJy+93mUx
# DATA RhxACGFHQV5Zz5hKCy2vm66hlC3KjDpOm8sSc2qtUN5sJwk7jkqCYLBAPPDsi98w0uI36nMQT3BfGgcSMQ06m7ZSJ2f4J3sxtZ5H
# DATA Ti6/jOKsE+u6ZstsW2xztYI78q0KGf8dma7MotkQ/R27oSDkODZ4ounE2mL4jjUOcI0iwiD+Kun9rBv9bXT3zp1bd2fxRq+v/9CQ
# DATA hbRTKnhy9EAR3S+M4x8HwsBrBSM0oNy8uVvJ/l38DmU0ydLXQSxJ5ZGHmKQcNmuWw6Y5TY6Dpr15UcY0omuZD2z18fZOa/vxve3V
# DATA rbVNDBHaqj/ernPfQB1CRQvGsTtQFr2XC4chu6cTAmPGs3NckiWz248XtVQsL/npnf/TmmlyqBZpGsO56IJ2lSwbO0NMaCBN8wCT
# DATA OdDW6kRLhWGidwPGizKGiw4kOtSOvX1dnz8Kfn25KOp8p8yUALmUsfERObgxDdmQZoMb0HQgKO2VYIVB5UTSmNITcUZer6/yQv6v
# DATA j9e23NNyWhs85wOYmk4esA5b3z9z1kJ6LZizMFPg05Lf/Jk4alVVm/HgFUikZZ8YU9BDgjlczs8zcqqlTiokc86xcDznMTlYQuDo
# DATA jict5rUtZqyJH5lM7KL0EskGXWtO+sB75gGX2Zz7L/tbQoMJqGnk4lEeAq4zmRyPxzQQP6TSkOgD2PB+0urAe7xY7m+8uy4W/v16
# DATA 697DjdUf1O+L0RI7HQjrWCr4z4PpGH/MuXQeyu2p76dl90yhGJ8udFo9ubm77wUezUzhR9ugfpg3gmJ6hriZPAFRGjNXMw1QseR2
# DATA RTXTSDHHG+xlcgamlR7KHEknW+4U2k/zJZrKY8/7C7LhZa/uHIv4m7BqXd5KNbM9LMuq9Q1lJXwV9mLKeJp0xSyKL/3TN/HQZ4QT
# DATA yWiYpAvx2XR32O9DfRE5FFTm/tPbfEIWrauzJV69dfCS1smrsSVa2/+V2778rXd+vnAWu6YwiZQ9bXdClukLNfrIBc4Z0yxq+bNV
# DATA Xt72dgm7Qqal7BvP4xV0ipyWeNJ0ipzNfjW7XexlzDW5jRZ+Vr0M9bsfUuEbECx7mX0vywDHhSvDGpaT//U0Y+FMA55iYjTg5F/C
# DATA eHY5M5LMFMi1OBmXM/PuXYV96LI5+a5tSxm2pW87YWEqozPzFRJdnYxtDaMj6OvYvxQUT3oqFb+Hwy+kd4irpSy41RV1/KHhdh6y
# DATA HfgnEgSDUDpScomtkVPK8NlpLZbAJvF05JKccCWMSxHCpJi7qjNjrqHnkEjLkGHDyOSIOgZGbI9DpT3YPxqOpztx3l/bqq8CggX6
# DATA kNQfbe68p+MoexIeYAZbhmWVUVKdhJQwOiNEfgSIKxqgrFjPS7QZbSXgtKtiZBTpKB/cfKEwWxs/MgolkjTC22Wscjhw2G5LTXu1
# DATA y5665aV1dOPRypqnqkS7dX4EV9Kk9/oTOif1IXa6JgqoMJ60PHjyLKJVQ86ojPNFi5oxRQw86p/CyM8cm9NPrroVmTMn0RfEzP2d
# DATA oI5W/Udr2zvbsbcUSXXDrCZd9ULsz9K79A6s7vtUbnr8ruiYmnGXeWLUHu8f9Z50+WTLZaHbbTQc7HfflAnoDXXaq9HJAIETurrG
# DATA HmSNaQ84DqMLxhRKHLM3hmWvnXy5vjSVjGrYjC7WRtG5dDQeW8gGSXCuANszoSMCxVwWWctFqsB9Qg7agjzCn1jOYPr57K6XCI6r
# DATA NXzfGAn98v6ReLGA7xUzMMCtVG7iEd46tP4+oKivHU0mo+qCBnqv3lqkULfQwzDNchlUxhomOKRD8i3UJbPdFiDNmR2/a0QnVsGz
# DATA StB8Uga/zFGXgjOFmIrqk2rUsNxBVFVFR/EejxAXSDx/EC8tv15ZFP9bqp7B1XMMkXE19cR04I0zByyCxK3yeNhPcy9xSxoeHlJg
# DATA 81ncGfcwHTEZKctSBzQcSf3hWXzcflYG0zs8tLR4TDrIZ2Xub3wrPncroJjT/aPu/vtYwkSMHXQ1Xn10H6VLQXXIU/Hfgy4gKdzg
# DATA edeDAaOwgMZWISsvUJk3ihXBfQaFce1vZbg5pkQdV4bvv7VYXSoWK/sIzFAoOk+IW4ycIAoUEg00/Q4yeQ5s1hcEbwMuJS4sLVMw
# DATA 6njSGnXHvSF40sXLi0l8fp62ucKIN+RkiWPcVGAPONrRV9tCfSaD3D0nIpoWf54pOl43jbcDt218WQZLMASDSp1tqU3I/my9cabe
# DATA EK04V29BkyB7DkyW9jfkLnABummubJGmrLUWko6rkmL25eLOil4HDQO7jDyzmABdrC5XlpYq3xUiyqg36MY5mIIyeMLoPNi4X7/3
# DATA +AE8fCyGrwfntsn+qLYY4yhKfhC/sVh9Axne7du3quI/4+vCSWeEVCwj4kL8Rg8T+oRVQ5Fp1fFQyZRlCIOtLsC/+hqNTHWB9cCW
# DATA 9zqNmWwCjZQuSZKFWQ5eO5/Gk0mYKkthShwWXPX+N+N+53Av27+4imAqBZ9SHBO2GwXgz0uge0ULsoK+nL8ETE+qR6CpUctUhqbq
# DATA /XNoUDvTNQrycGbrNoOKqNw2sXM3somQRW1IOUZ7xuTlVd7pxwmCCsmkvpWV8eEJrNZNvFOQ0HegMGi1xOy1WkXjzYqg71abXynE
# DATA KsIdaJZQl2uNWOnTyxoGmkBa0L0/JiifCR96WJOh7S8n467iy+WTcZ/v8GmgDMDkuIOBWKX2buVPiUcVQS8MH4EnyTIHrSLzOkm6
# DATA ZeA7+heVRLKRi3kgt8IQZkMzY2TKZSBf8TRE4dY2UQUmHWAM6dJ0srcdiGKU6BE5MDXhrjVE9njoHsu+9o7tNKRU1DMsk60q1Dky
# DATA oJhgD+EOghiqXY/FnQRN+vgs/oGnE404Bb8qNphCkFJclAn0WuucHI+SQhBgHMslDQd+NfDM8bfJJ7uDRJBXq53s93oMMc2yfD+r
# DATA hd3YUvyi0R0fJiWbmAF0BdPXyTEXg6evwMtJnktNI1YtclpQsrVd4IuJmiu3PUU1F+pVx4Knh14CxU8bYj4v4HdloaOXUp0mA52a
# DATA Mhe4rDOoQwKAqdZeZsJdnpFRnwve7I6SoW+j8WblyCVaZbCtjAYZeMFuW+Di5SvWHNIEMAl7oOccBf5lEGZmOyR3d3svddez1Wos
# DATA GlTCuk0xfJmVKssYSNB4xHheDdA/C+nwSKwrJ5wDQy2e3V25KRqZk1nh700sOm128i7E7Gr1Blx1RF8wXWRXPTsjmtYUa8f3QPSV
# DATA M3RKs4rp64TcKym1PcS0WX6Uwc22eH6JtaO3Zx84ybNL+L1QwylNFI3FZnaFhgiQdrY0yF36zV/FbGnxy+2qRjVKmydZsmkplwhb
# DATA 2SSnMbeEqCsa1kKzUauFTWq1YB22WtwimOOkdzg4QWDFAnxt9yvbaw926luPSpH+/c7jTTPRPF2nPwUqoBRxKpb5ljiJnWpdi+//
# DATA QrL33KWdP0lc2D5NBK3WoRbtygkaluGT7mjcPeg9y/D/tKF6rTS9CtQwV2LMQPPEUTjBjOgu2nO6VCNadPHP0cWfX/z84tOLP1x8
# DATA Jf79Y/TiwxcfiQvPxc/PX/yPi08juP7iI/HYxdcXn1x8cfHli9+8+EfxKNz/bXTxBdx5ji9/efF5Jbr4f8Uzz0Vxn7/4CN5+fvEJ
# DATA lP/iQ+u5CP4PFX9+8fHFc/HkVy9+BZX/d/HIHy++jFY218ri6teiLKjp+ZvQrl+8+CcoSFz/WHz/jfj1XLTAafBzbLAo/+Kziz/h
# DATA y1hAxT1lkw53ZXW1vr3dentl7SEPyL+Jsr4WjfpU/P0CSsvVb670z/jyH8XzVGlkFvfi1zgi7+zsbG6X9biUIvH419iLX4giv+Lv
# DATA vxbX6bUPRYW/CY/ecxi9yBwoZzhe/Ep24M/i54fiKZiifxEDR49BY79QzbfG7MWvvDFDl/XW22KsWo8gtuceGIzWfriyU8eh+/9S
# DATA Jg87KNr9B/gpp/0rGAFxESjvOfSXrCzYOWgEXjI6uXh3cVE0/f+RxcoRx9/PRcNFj70GS4Okbjg21CHRry9+9+JXYm6JBmchywib
# DATA h4OGg/knbtXvsL+fiq9Ld6Mf9O6lNkzHBwTalbZ0fie+fAbt/IV47vMS3sXqvwTC/Fz+fs7DiARYjUC/nVQX2Oew+6x9POqjN6DX
# DATA OKRQbprFLP4vqkG0SpDq74F47JZhZZ+K0fwFVvyheBjLEvPGr37J0/Xli18DpbsFII3+GXvy64vPRDF/xJFon0yGZivP05myZIPo
# DATA QqU5tJAfLv5VlAzT9Fxwic89xhFYKTyZnyEFwkr8ZcayFl//Z3TxBzEnP0fa/hJn4gvx1FeCfD6/+D3eobp/A+xMlPUFTq+kMsHV
# DATA fiWKFE2Au+KeIMqPKrBp/M315y/vM+kLGej0m61jUXzu3r6Nf8XH+bu8fHvprrzG119fWr77N9HitzEAJ6B6E1X+Hzr/N27cWO2O
# DATA JxSK3Y3YSQmkcM4rq43fpFvsPo22pCVOOnpRmAQGbfeO8TwrtcHyNxVEujx5Dc5P8vswmcM4IrDm9Ht7EV+Gw4V8ZKwK0yKlunKq
# DATA vgoWOoLzxRwVyNKxLJDO0iXLsNWii0kpwhMNK7nFUWCQJP3CPBwMSghyymG5B+1eH85tzKRrsZBEPgUeKXjdz5EfSl64WRcHAeC8
# DATA gud+/uK/M7cFVs28kuUxEBZw4/gaHhQ7I4lslgz3OTJbUcVHUJR46gvc2p/HLjK9IXCLzhcaMfcE/BChL5DIEVKj1aBL4rDWHk2g
# DATA N8OTCVwki6NCtb5juL0gjjjZBfaHnawscs4IBZC0K4RxJZ0ZNQW2Ru3euHA0TCYM56FvlSh5kDl1SS1W/oDkfSXfZHuLeBt803pP
# DATA KEIID6tGkUVW14iCDcR8PM9Zr9ox9uDEto94iWJnHlHUJP6Odwe7493FeKqKlg4sKPgAkfAWLeVLIVJEKMyB8AjiNIuPQvbA88Ln
# DATA L/4BiAEEzI/xFUElfp7pkYEkAb3yIQCWFpdvR/P4Z2qD/92nPRYNmIJV40EEkY0XfStLsRMluc9N0VLIHL8E4TJ61LunUv1tddsd
# DATA 9ISKkqHLjmDquz89AfcYcA4HF9qThDFrJYox2D6AhiqKAFpE6GKO8Rt4cYqrpJrYOwWFf1FNtHWVglmYD8TP7ix+F41xgyH4OcA3
# DATA 9M3oDtCk8sbd2+hgg4xCVSt7tSFK2d5+KKNNkqiDGasQ07SXICYB+ApNGDf/TbFMQE0kJnLws+54KLMaUHAJP08rViWs2os7w25C
# DATA +AbmsomlI+TUnsDaEb/04rP7kjPY2ETl8ThlkIxAYvwE2CJQkSOb/x7WAtAWneieZ7tuXkX5ig/AOOAqD+wVBYsL6TFDW4h1Twbt
# DATA 2vaeq5yrl5+nGebKPgPDOQgkfDpnwlH3Y9iljBEV3EBceY5HoOfe2SQHp/xWWsEJpUiWSPpEAiA+gEHQkh/4N22RP5MGrlcjmCcJ
# DATA w5BEe8PJUbS1vYILtr56f3vlTbFBcYqcY3ARxLvHw85Jv4eYOQa7Gp3s9Xv7gGjsEYG4JdiYRQ8hfsPMLFDSSL4ubkl6GrUh1QmZ
# DATA f5OkKsuU/FI7HBuNe6XmVJK5Kv/N00XofQO2AzENXwvZ5yMUdj6SujFU2IWEnhe/kH6YYK4NDpReLWhZ75CXgDNWlU4XBJmCl8pI
# DATA lFXBx2CSW5NhKxEPDjpJASuUycFqlBxsqQmpJyVhVAbDpwVJG5WTyX6xAr9EK45HhSm8C+W9LyLUu/2RRoGP+CHBD87q/wSn9a9I
# DATA vfn8xT+iSuLDF7+1syAF9kAVRDI6nS5wGZavNNlLb6uXE+N4OrtgypIYIk5Qx0IMZSQKD8l4ODeC08X/oqFDken32KjEkb2QoyjZ
# DATA yxCylKpHDPCHgoa/RK3IH2Ov6QGf4JAXsPGC5wcMYwZ0XYghR9b+kdhxKqPuMdmPek8gYSf8ZAGl39H5qEz3DyzFsJ5QHkpZ6wLc
# DATA tmBPZspTfPH/o7LrU9xcP7UEPRAAbXnWFAndMRWv/wkPN2pUUU405FnRQYmQPrLkM2q1HzUcMJvY+IAgQIoB+plY8zhIxBmcPrcn
# DATA w+PePtflDpwqx7KFsPkjf7Wia27YadYsGYiFWFaSEjU3koFsnMXKJr30UFKv2yOnn24Umv0w+iTJ52UyJJn4lFAFISkSH9DFOgF9
# DATA 5wjWeA2j78h1HmGID3rPanFl0k/KcWA2ES55mFQOOsD5C2Yl8dO9GA1LgqV328du1iy4xoZLr2PGEwf9k+TICQOE+pLTwX5BPiP6
# DATA MBgWjGjuYaJ88mnSMcid1iVEKvaNLiB3Q4kxda6YRyvYvKRw3J0cDTslxkFwEPjMFOX0gBVdJjORGydCuOIfCu/eeuN24Dbws+i/
# DATA RIvDxddfz+Kx99e3zTZXBS8QW/kflLHDOPoBN11bX1OMI0IbgbSVIFu4K85UDuaYqUqqENIKuxpqSDGJoWa+SqwDdvrBYSFudAZJ
# DATA c3cQ38RuGt4Zcr66fcxIDUkwlNuqeEf56HXHx70Jhd4XzuBOa78/POkc9Ntg0h/1yOodI2AAzRt5IaiHOOEPvXu4P6TX+C01dSmv
# DATA yhQQ1E5KOOE2onvMSY4CjQMx0EhEYfbGKFbJQ0ZNIPmpp41k20/QHUWMKLA4/jHmHyp/BxVSwYQT0/JLXPwzEIcy3BIVie3ixT+Q
# DATA AP8lGnpx//kdG0C+4gOdoMGyUp89J0smPBI7yHAm3J/sK8Pz5BYp/gVJ+tOLz0RlYLH6UBvgfoEbnrEYrPqZ3V0mhMhiu1QahOhW
# DATA fjLsDQoH8dn752A/fwJe+uSKUrKGX2b3qCCsIubeZV4DzuaG1IYUVIok28khCIaUcDYVgxXMdn7EWowAUCMx6Dg2oCErN3fLzZvf
# DATA 11cqJnhk82y5BIlDsbTp4kuaypYWjebpR4IzoH9zzAES1Nr4Jv69GWMsBFK97IiZJhZnu59odFB7z9WFe4/LrwtP2uOFfm9PpwJe
# DATA EJcXLLkw7SFDVpR5ghQXpapvypm6iQEg8U3x2s3YjwOxw8iMvEOutsPomyg5IXV0fu2J4yMW3awhS7kJXIyoG4st5m1ueWriJMOJ
# DATA yTxrmEEy0i2e1gic5sYy1Y9YCFi6TtEXIGGdR6W9f9wtN4h4mw2FeApQQVzgdF7jEK3gOujy8Cc4J36EzO5PFrPjNpFYQI3148u1
# DATA RhufyNRoz7CYFA9E6/MneET9PFpZfVRX6t4Ejd5iMxt198UBUUwi6Uyedfe3ManNT0+G4N8Ygc6kg76O+xPSzSRH3X5f3if9iRAE
# DATA 2yPaxbAjOkZydxdoaFd8YiNy8gZdvGFeew2uvfYat9CgD0pOxQ3mv3FxQdLCzVgGEdoJUuPG40FvImSN+0YkxFbXNqTtPNw2z8i7
# DATA g5UDIcvUOOKrPAQRscsedhGHS3Ntu4N327BbBJ9F3mQ1hkNyRHt2IJBACEnJ0VA89/hRO3m/tiiku92BGv3aDcHoaExvxjd2QUnE
# DATA G9Xd27cvMUC4eHINjxwYY1DEuhKD1u5Dnxo7UJJ4a2Ow2hZyeKc9rs2Xxf+ixVulpTvVxcUq8Cmr61uCsMS++bNu53633z7d7u7X
# DATA bt2FpzZBKZ/AYaA2EXsslr9Gls0mjW63c++0ho1P1MA6YxEIjblUVEyugBiJJUGRLCNU6ZlyhgI6wPgLwDch9d7kSMVqjqUka/iq
# DATA NoxQDlMrLX6y3tDyZaVdHQNZKNObFSaSMFSgihqDr9hpM9fFyI8Cuamscf5NKdNy8GRNZlb2n7Q4/8kYB8V9C5RWo3BoieOOqgbc
# DATA cGN2tV3tirQutyuWvqtdQY1X247khjaZPrCeu/Lo1HKalqq66dWYruqz1WmQkFG1cQJtV6QwKErmU2i7YorQ4YKd8FQSNM2esKhp
# DATA ln/pbhB5V63EvDBuatMWX2knDDkKM5ikAW1NLs4VglX0z4opJMPrzpZEX41+0O2O0FIp8YsiuRXjiRtyeg/2+yeAdh6BZ8becBIn
# DATA UR/QCPhAklT8LOmNeNKXQaS8LKvGYFqrmYI9uVOmMbyihYIiL3nrWViX5jN2ukzaCHiYLBDKsLKJBF0jCfOknwTyubP8An5KBNhm
# DATA 9ARlF+sutDmE8RSUWci88PWLf6Dj44v/SY4ZeMBE4zwcMMXO7KQAIjd0UWXDakyz+KZ5C1rSzOFGPsW7O+xeDVu352ltKUYu5X0N
# DATA 1vefEGAJJnBlFRmJZOLlJz04rhj8QKcclAgk3ag/PKw4Lvvxxb8aji1iRKviAGX4NSIkn8492qW2656zbjc2XWLYYRFdbNbW10ra
# DATA oUL8n83tELELHakZqdTSnS6X/k90UTw5eNo6PGmPO9+gF2C2/9/S8p27y7b/39LiraXFa/+/b8n/b6cLtu32uNcHwIcEDC2QN5Rx
# DATA iB6//a6QYjGbLm9HJdK/9waUdBYsEWNKMH2a5QJ4sD+Y9Gfw90uOTiY99QLFy8zmAci/AbtIKrjQYYcivKb4zZHbX9g7Tmz+jqPc
# DATA 7TvZXhfdwZPa2fz8MJFJAsT++nC1tfIQXeZXDYXvVD+7LfJoNPYx8BH7hKyaLz6E07aOgPhc2twwHEP8+1u4KF4R0/pmFOCnB0Lo
# DATA ego4VRcfg48MxhP84sVv4qk+fGLMWsZ2KPOBSAjCox6aKY1B3kTbjYWuZSP9svUa3qw8bQsGLQf7zu3FPICa9OYElNUDaFExPaFA
# DATA oJKlRQ9m32j8Dj1Vfzay0ep0Ye/3+n0XSFLXkmVOsw1pdMrUCiZpx0nVTvv0ka2fBlMsWl8/Qh06kMOXKkBIkIm2cL+EJU9sM0FL
# DATA HhjVyPxtlo89zmft++sy9o27e8PhpCXZaUEMW4lVZPsTcTwSi0xINMO+kGRqrHLxVL9lGGtZAkhAJ4PepJaqoPFeRHxYrcrSlEf1
# DATA XgntfWH5YeSkQK4/l3vFcXv8PmrW6SVCfSGwjJg1jzuIlieGu4wOXj8Z7okFLjoN2Hyj4VPxUn+YJDB8/d77XamoFGexybg9SHqw
# DATA 7eHB0tU8ilF8ebUjcwKYulKaigwnChehs3uLZohRkzpEaI9SFZoKsQjyVHR6lJV1clRHP4qaTO9BI1iktFa7g1S9oV2iqTkEUDke
# DATA FVHIjYhz5oq9sL3X7xpaxs1hMqktnCTjhb3eYGF8HJUPIq8ZVjVpKjpEhCqfwAHIUNMZ2kr0iDcWVEwp1AXZw1FfqsS8p6jJMa2l
# DATA CuY5t+aJWglpI1BokrVKfx7eyijIt8rEOYUVoFDe7cgNshRR0LJoGochdMXwiXM4/3p61Ns/qpHMVMEfJSmVmYnDxOuELIjZp0ga
# DATA 4q0USxM35TcAYbT3dMIJPngqHsIaCrH4YZsZxAVvB+cC7a2eHZprNNbI5yRSTtP3x8MbFXTlS2A7oEQkJwnkFachtywUGfVyOzNK
# DATA DJQX4m3/HhKp2PHpa45G/oR9pARPe1NKz0Y43p8pFvjiKx5DaQtRw8sXymKMrEcEUboPiUv2TMjCWEOinprSLY5wdLi2dJT+GLtF
# DATA oqW6CI6bbmAxjYVy/PA70ukl7fFxC/gveFAwqSLR2XtgMbQJMmS1WIwRatoCW18Qu5RZ/4rgMbJ8mUoOZAvQuYEKQwrBlWglAjlO
# DATA cDCJkjoG1FX04wVVRT/qsQO+wTI6LuTt/rDfZ4Clchl3Y2wb8fZyWbAforka4kJqRifu4Q4DaUVGgnpOayv7+yfj9j7aLpZAW0YL
# DATA R2cjl5yqWQymzpArzXgBJsJ4Y9r68WQbQ6OJjRXnvmMxXk+PugMGm+fgsXavb2guw42xW2+aVDO4RM5VnEbyetmiWzh7If9cLN7P
# DATA Ifz1Y5u2Lz59MyL/JPRp/qO0wKaKMMgP+Ia8+DUUAWZScIpGD0gLjFatjELRHi9zS2LsMFwDgFCnbDrfOEZbTiSy4LtMSzGcIcQB
# DATA u6ZatFUHmOv79a1c4F9cDHUpqfDPxlK1qbCo5LXqUhPUroCyHzdJj2jeN1mmLJVZJgWLcTGLTcdsPk301U5vzy9+hw7uQEW+ZfwL
# DATA peUvem588YKYdkdABx+CSn+4/753LgNHeIQwGfAJUvzaaK1u1Vd2og/ox9b9d7fk9/WNtzcePtx415JUCL1fiI3jkxFA4Uh8koMx
# DATA nF4cx1bEynfAT9bWd0zsk2wsFB8PRaYB0G+01h6su0rbH3RP94ZCPFqTLS0UsyFZZmpVGKHFGBU2fE8/lsI0GWMGCjBx2hQXC/BP
# DATA ia8AsEqr/qMMzbQnC2pAspe3MHiDmQEWEyshBgUc8R+Gs76Zzv++RjSEF/+AETfEK8PaqNg2e5jLyTB8zGbPyAC7CZsczFqV0cG0
# DATA XWAw7z+hWu1XqTq0QAelRBH/pdkYKFFNuX0IrojfkAkgU/+/tHjn7u1brv7/9cXr+P9v5fPqK+rgDRnIR6eTo+Hg1tyNGzcecup2
# DATA yAREVCKd1CqwTjjVO6VxxwwHCAcHeQ3Gw5PDI5QIldSc2zBw1E7AIKB+Hrf3yVIAwC+ox4Ath26C3heQWbYgJjiZvCNYY/8q4AWE
# DATA CKm+g6vVhKpNNz4Az7CsDVjZybgv6qqMqXWyTm5sCW7DxjGnGkC8x6hFOzwgNnHwDmOez1F2cjSos72+ha7+QpIzciTMrT5cgxMT
# DATA znkfJphULlLCiOdWN9Z3hCBW3wKsrZ2tjYf4uC2GgDJ1POzHc9v1rR+urdbtMxiD1CHFKDXi3OP1tZ3W1sbGjpZtQs5ic5uPtyCF
# DATA ByQiTSmz/GRJ1Lyz8qC+jSFSqMXg7C6d4dMBKnIwUoqSTDIMLWW9iDm15ym/AM4cvYGYSgat7R3IO/uCnAfiheLco5UftR5uPGjd
# DATA e28HqzTC5pXallJIjYeHYqwTzo4zljMtCAowFBHNvhR1n+jwGLEqNiF8MjmK9sDEJtaRGIcRPZOUOLuHlEulGJ3gMbn9NGIylJHg
# DATA sMbo/EYUVwOlZqsHGR/xAiuj6MhtJ9iw8qiihwssH4WYzTO+wGoTI50ga2fYhUPUJ7OYy0ZI/YN+KE1hY5R32JWB0DzRohQcE53U
# DATA h3No0awTjjwcMbsdX3PzGOnGz+7zYKu+vW2L3U6HKUeKnFdUKch+OTk3B0NQi2EEKPxTCJy/ZTHWCGurAUs+gHy+Ppy8DeTgRJMZ
# DATA BZzFOEron0OZNfAvqlO7nRXA+BYtghM1UhIgqSNIOkO5JAaUvFgnT3pD1MXJChpcelOhF8BLglmIJdXFNDTAgwShJlIbAsCB5NUk
# DATA CBbMh9oXChbeUyFfJgqpgOa0AgbkZwWsCSJorauyUUW/9w2jF82GfBBcn47bzwqLJZyKstsXPTLNoldkhTgLtaXGI2q/VhOl0ou4
# DATA jHEOwSkNQhR2ny0ulnefLR3sPnv9QHz57kGTU6bhs0VxBl1ebM7ZneCJgXYXAldvRo2zuK3nEUsCGH1iIvSg+I1/z5vFRnn5dtWt
# DATA g7MQrlCWeVHQXChzH+Y05HdCPq1UisvdyL+r6jAcnxfYjvH4nKepDad6Da6X6QvU4XnGQrVPGOpMYXpYSW+qYnobwysdyVZcd6jY
# DATA WU9KezHqdznaSg/Y6Ahh0tn7kx+JeYBhl6cE3aohNuv1uapn5YZsA+AbnsnieZMVXRPVJW7mWNQRyOUHmzQXaS1K138PsFqJqQvO
# DATA rd/G07q8TOPWwHGrNoNpGvUQoDtKgZd7cnJcUIU2sMBmZtmCORSm8oiin2oUnTNUI2rRYjXo8uHOFWcC66NJESwvymeu00tG/fZp
# DATA 1MaIujbkZohuLEYMNnCj4vofZJOs4RXopbIVoqpBynrz8AhUbiRrMFaQtwnJ+ma0JG+siqEHvtPvDgo0rqEMHki62xPMqGE9y4nr
# DATA mPzxgI1VuGmduuN94m9Li4uBd4gAqHHz+MyCWYvbpMTYFo0loy9T+g3JLKthFuoU2u23RwmkOMHZEi9ZVFkw6jkQ5JAcUUUkDz0F
# DATA Igy2BLevotcDiAg/hoZsSeoy6pWXzO3e31LOBTvf7wtSsOQhw8lSKosFsRDjlwgf/eEhM332dOA9F3KmQqqiQEZOyVUw5YWfEzJv
# DATA dOXaAB3vFYKXKE6XkiMZ22zp11gGNNPNqPD7g05Yvfru1sb6w/ekTtVSttZ/tPowU9nqIRQoUQz4pJ8ls+oyVvU8BOVC4+GUYEWf
# DATA uVOlJ69CcEUy7FJdthKMkt+vvkPB4wHAAfmMlUA3DRVBjMh+H1IYH3RcPyiDS2nV6kGH4/p9umwhdRfoAMRnK4jzmOggUD4ckbRT
# DATA iBsgI1Bevcn4AHfw+LX3yq8dl1/r7Lz2TvW1R9XXtv8+Jte+yuEx7fEoRjTRK4HOIZAyC35RVeQlEauI2vhkclB+A6JRoedJLWY3
# DATA DymDcJuk55HfLUZjYkrrGuvTJppcVLmyuVlfv++SYqqDlRpu0KhSS6uuA3zK+McMQU22IYkrrpTTkEdLeXbQzWLeksUJHMIkAXEP
# DATA jkzZFGYwMco7J9GtPFYml0XqEOPgpHJCZoDf7kjxAoFbFp9lfpU9NKY4SyMklSZG79DdTVt8roizW+dw0Kg8Xl/5oRiGlXsP63Eq
# DATA C5Zt8admmulr6765CiTd69/riGmfz9FwLGFFMOjJnuVjwQMYAgn9BgEzg54L+A06TiiV7dba9lb9QUEWIrE2UqNYcoyiPgGcDPbb
# DATA dNAwy2eoD0uxZRvlqPVJt/u+FGi898v2+04XQT1Vk+XAaaNgPx2g0VQDTnaPKRgYX1QYDrLfZknQHvEvGJMn6PRW2EOe3VimA4t6
# DATA olGFx8ZCauvwIyAA00Pg+s3lMHhYOqvPaE130OGTDAwyZJstjOMyfIBRA6JB1JxnUProB/X38FZMnud6nPe6h73BIKWge/UHa+u5
# DATA iwL0AmoTbPkI6KFLB+Ub3iRPCyEXfE/fldcceuWBihtb9fsrqzv1+5HRhibuweKJBpcL2E5FVl+I44/gUYnGtLLWPN+VgFD+OdYy
# DATA aNHptUF5TOTxe1YFgDo+mbmXa9GZrJEyd5YUZ+S8rPJnINUeizmUhdDgqfKSPPSDVhmqwtyJ8mblsD/cK8TzUqnRqN69DfoifEg9
# DATA Faw5ERKK9/atZQ0dRlWC+MmVZ2gTEMTFViXgOx6rM8ys+A4deQwxHrf1AL8zxhvcSMisgUU0jNebxeKVH5RhLPQeZEjjvW7WkAQ3
# DATA pFDC5EttTy+zRaXtOqn7VcY2xPgck97gpDsXCHQxUlin8/+c7NM8HRFaKtJmBZgznIsEt/vxbjJfeKvafQbGsd3kZvGtAkPCtJoG
# DATA ekxzvigerMHDlfnid+ys1WCsqTwqVsM6H81Zift8AHTyVJD6B8hXPmAp7wMdGPkBYCy99X739APYMkFJBjHLHyTt/uSDToLQAdCZ
# DATA xlITa15LGWW5xOjh5abh8YYpundv7MZxMfiqaDgoRLCEYvS3teh2NTVAyeGp9I67pjxB0lswVAyiiAxBm1E4o/Yj+hN+g1vM3QN8
# DATA gdgAbkBO088RM7ImrpYk0gud6I21SPsN/FE+9VRXydiEmjIGhbdxqcIvvNU7LhbaJ5MjscR/hqpEQSiNaq1JxLUnCKA7/kBMZG+/
# DATA CDS2uw2YNON4d8ko29xU3RpirkMU1rgheNZbu3sWcYrr2/XVrfrOB5sr29vvbmzd/wDTvXzA22brLbFvfiAeuF9f31lbefjByuYa
# DATA XVt5vPPOxtba369AWqSiWyhXpjpTbPx4d7w7aN6M49k6MF2oaOwmu9vN+bdErdNEmQ++U4xLqcJBVjN297qnf2d00oSASvu9F9s0
# DATA kFV+AWB5xOtN/ivKuFkpN+erCwswdMnC96vNm1X61rz5fW8Mv5/d+mdLe7uNxmL5reZ8IyoviH+/X/5v0lrkvSchvfaP2uP2PgRY
# DATA IzCP+iXWEz4JClLzIsRHTGKQ2wST0m/jYrq1HJGPo3XjlVq0tPx6lsiqBLr7fFyMOGdnQlHf7WRCSO6VaOeoqxS2luqONJXgOUJY
# DATA 7ehWUQEYPpYHbS21PPmJo7D8Spl7J6QbhjcAckQ2Fi7J7+d8uO0DYu+kpRxRWuynUtAW+C0ygkfHJxPwPo4e4iuIQV+Cdg4EO5pg
# DATA g8F7gpwExM/2hIDno0n70DC9j4ZJj4/KOtqTRJ6t+qP1lVVIObVV39zYXtvZ2HqP8gJPJsftwYJCvSmr5rr2s1RsNEHnC85voE3V
# DATA nHxG8a36w/rKdl1Fe0qzHjutFLTiKZaJmMROVzkUUsnJHrjULmCNC2e64vMF6Rm0QHPxlnLraKHrRu3M9dI/N5zgCacsqZ3FK/uw
# DATA D4FaBBw4ICAF8FGfDDpc/U2UaEuQuV2UW15lA2EVBPLyPlyLAzG68WNBheWVQ86LrafAPEfE5/Sm4fjJ3jsF5eRhpMwAIWzcTUbD
# DATA QdL1TqB8nWSi5Tt32ZMEjphqrmH7E4+DVVw/cakJxJG30UygYJOojG1Y5dYF1MvLUIxYCthHLIZRPdqHqNTSlFxwahVP8NbPviIO
# DATA mT/Z7QieLv8BPtk+dKI1x3adnXH7AGwtvQTLw9Sa3kMjsaPL1NTWk5fpOOd1gL6AF7oV9sXXmCHJJ0m8qabMhCkQhUfFGhSx5eLf
# DATA 4ltieMySp3Tih/WtbSE1KOXbGM/dkxPBugvH7REgqnJ5EvQcMnlplKTBaQFeAjpduv367Tdu3b39Olky4KrYibDIy7SFx46adDMq
# DATA LJaKYh0UbkdlXB1Urg6btdxpqpkWm/CxK+jTjZrwcQqgMGv8OEAYlzNg596xVjHiSktU3VzDsL0DiQiZqlj+N1avhcgfJpr8i9es
# DATA iwccy+BhZU+KmSgVlNLIzx8/XrvPr6J4gV9zrqz/+ri+vZPerkRcGpluKC0ZMX8sdh35i5PcKijg6hTvN3aACDiBzRm42+K3bSIT
# DATA fc7SPeVXiD9e3155u97aXNl5J7ZalM+uKR/2rJq+V58eM0VJerAMaFa6htpjFw1LP58OiGUQiSqqhGoq15JpVKS+NxabjtKPgkXR
# DATA LGemB1dvFImvr2xutugohWJ1COMLPJ1rEfWE4bNMfZJS1Fh9M0IoQA9hq1x/rGutwRHiABA+z+7ePpeaBtYw+F2SigCEyaU8QAaA
# DATA LLMRehr0rreWM4no0dr29tr6AzkAvCuDlgIwX4/b+5VB9ykXp+B/SxF73Zak+3UlOWoLyQOlsU7vEES/YsB3LJ3uS0J8J6Vrlao/
# DATA d1C8ZUFAUwVz4Ra9PAY8Q4bUl5gIguxirJDBGxJwENwDMVRbzxw4ryDqGDuyC07CmICF+Mmwf3LcBUfghuUiqLwjG/g6qaLwGyRv
# DATA ohJ7B0HlSsFYAvgkM2fK4wQXpIyEoIno+uU5YAOLyVu6UqD4btyysXIjr8ZFIZUsN4tNQ9OjlqGYvdMRHLzivd7AhHgkQDhmNkUN
# DATA +Fj1q2T36hbECYj7wKrO50LeC6aXAWwVDdmQZih606J3rqr1aOPx+g5U/PbDtdWdQDI0Lt4x3OHsSb2XrDVE6fbWIhGBjQrkkKDe
# DATA 3fSSVvkp0hKop7wIK4h9+qokl4JPO7oIilnpdRCOgJ0sq2jOnTXvE08dJwyXhUQxamL557kP+AqAu91OizdS3Bg6J8ejpCDt0cVU
# DATA VAsO2C5MwXwFJYE44gNhQ67iqED8BfUG0q1Tolu4WLgOIIUPeJv0QDFhYtyqABgOfonK99D0bnSNoitC/UJHEIqIxZfM0YFbqOPw
# DATA GgXgHVD1cFBmz4TdAV9DWFobjjc/1kWIdHXkxULEARslDj53p9ZLHamxBXyojBLhRxgiSPbrCkMjLpcHw6fiC7dm5pLGNFKpJchD
# DATA AQKkCAkWdPKTUxYYDcnF0AABAC5gnvWBY52qvKeCF+Km9qakO4jpbHeiCWDH0LbabYstG4db6YBSRUyVeCB948xIQ2CJmlI2fSkB
# DATA U2JrUl0BRqXjMrT0aIK9Zgpm8hqPuNgHuqbcmCWuccNuLUffq9kCUC26vfjduwqz/EjbFFg3SjjGu2OE2EF9ELjnx83iX5DcJFM2
# DATA +DKS8tFEjVRVxWS3Wj2xYlst0YT+AdmWzYhlcbGSTnbqEX3E0W+Y5xxVHYpcWJfvCG+cI8wy3X3PKKz9pMvt9lQT1rBklcfvOvEJ
# DATA OmSd9KUdv81o0K65rXYt7pxP3vF278nQLoaeBSEAvLQpwokN/5Gym9NTgrXK1oThJyzCW9/Yaa2ti4P4Q/AG01VLNRGV3Ij5dwCm
# DATA w3tCDws4dDHBSDUluAGY5+Hp8WIKdw6c6UMZp+QBEweWKMfzAciMEbsCTydpH4jktEj9rRuyJYYkzgAl9vUbIw4GSlHExeqwt3wb
# DATA 0o/A4/lct8LqDndQU1dbIYaqsH84NW6YS3jweSi+6QlwGpY9C0zHlhuiWqSGL6Kma/Rl8Ze6BvJ0ImcrfUwcYRRbtPyuISEOORZA
# DATA EY4jk+vkAR8Ai8s3N1B0Q4jrGNIVniGeJVGmHQeEYY5izE66eACTAY90wDPij6KyftcMJFgExePry4spcSrwDse9YY01GT/Jvhg1
# DATA QaE79a2tx5s7FmdSTcaeiVIIdlxIUFXVDkAKNxMLmIQnumImNeDuqnMH2sMOQTUTOwDj0wMkw01TAVOWcXHEwSk05+fGduWHVzMT
# DATA 3T9qD3zuiTpjJABE9iATAiiM2/uEiRPkMPIm6kwNxpkWzJUl123eBweBe4+33/P8P09DgVTkPex3swKIl0dCfOv9rGuuQOp3MTQZ
# DATA oVLu4580l870jhiuzuTTST7K5qJvkbMhTQdxZkVLapObdWfToaoquFieLyTKknHkEDL74bjd6ebY29M5PDKcIKcSXUMlhDn+1FEh
# DATA UQyftjq9BHHLLKglryMQQijbiewCKiTSOm4PRHEdsnkhsU7tx+bKg3rr0dqDLXQxwe6sbVk8IXUNwM+UFUC3vlH6Z2/y3Dvn9MVj
# DATA qANDMdwp8Tn+3lvL2HuDL2uWiRu3+pnu1TWzyOEwCFn/9I5dYsOyC3B2re9l7FozzX/+HUM5srnyF20UEFBHYfZ6Hqom6zEmt6qF
# DATA ba2v06NixiIaY+Lq3ew1GYjYdvJrpFJsiiqFsBgzkQpZp1ZGmDcAAzQADE1ojkNLyg5rIcV7CsRQq7aoQHWD0ZcetZ+BEgxoAB5w
# DATA 1XP40j1Q/qBSLrU+BqmDXUWLfSWWTiFTVnfM9cOFXieWjFZcAtFB7SeWdsly9AgRW+GSWFUW4U0RzMRxcWunpSKIWF6q+aFOc2F3
# DATA T7Wz5BTVAw+O4zKffMrNs1t3z3f5wVBU1wwknLLErQ47gSYyGAoAam1hASbZkhUuKSBc+YlwJtZ86U3M2ZSL1SkHTH8by3N2JKO/
# DATA B2IA+hFmemkiqHUZ3AMdtZSMaSvkpNKiW2Brf9zl6CeUSKYzS4rOQyQUHfBnrBfIbcNuiPkWhE/ddruApYRZQEMdg5qM6iR+FwMC
# DATA SWqEIS4auXZr5vDpnUvBfRtTaIgaxfCx74pFVzX6Wn6VY6Db0gzJIVci8b6U5Hvl54iXEt9Cm4cSw16GJ5NjVCDCVaWNJ8DWxurD
# DATA Nd03P/0q7bhSVYm4NuATGjczZhP9Ibhgmsu0cnFNmsoF9b0Z3gkd2Wiekr6EZYJTcCiAAer0BjXjzfv1H64/fvgQ74BcINcf5ZtS
# DATA P0MixOtLi4thGTxjWa9uPNp8WN/Bnd9e2vnoQUPLSHlCZ0qfMY7qchJO78BkgmFy4gB5ggmYPkQyXF58lyLIpQQrXO8bm3Ve70GB
# DATA gzmTAerRDOAB5VhjlrXlxNNnZqrVw9g/gYNWCsgI6gbvLrqJazAfQIu0m9xPUtfb68cHXvd07ixO2YXYQ9PGpIa1KcbeXsLo6PZh
# DATA BZrQ1CvpTtHImITgPEGlG9ToExzg83SEGBTRqUAD9PS7bdFCgDPbGw+fJpCcmLUWAD0DFDDp9k8rYW6Zpg5JPfCn38xlZUkX3Czy
# DATA CFhixHAZU1/NdCOxVhHD1rN3Sg4tMmjz5bKpGYRazK4Tu4xWRHt38vM4nYzHHHkI72iz4IwhosW0YoO65Pl5znkZt5+IzqObQ1W9
# DATA xK7l7FyjmqTdbvhB/yCrcM3EQy4ImyFj0aCcm2a/fXnugWRTbqgcGZgfetRGdmZM5NhqFXqDQTcUlIvXMU6U4Q7IVVo6Wrs2XMYB
# DATA RcDykg9CbgHmuCA5MKA3A3JLUHR3EbZ1Ox2cbVFbATGlYGxIuDDur98rZmrFggK7zEMGFQtRa20jRctkj1/m7mYNs0V1gUb5pxue
# DATA y2foM4BllaL5VjjAVVc1c4u5/od4vrQ2NKWll74O/tmb7rTQlb9knMR1LAU6mpRSj+aX1zqnqF2msdewIXuaLtfSULyUPvOSlvas
# DATA BqY2bhq64KU6oBybaNbBnUfOtsuw81UF7hPr9XfrW05Fr0Ybg67C1EVB4ydD0dF2H/hxcnJw0NvvoWMXxPXJGEUI0QKtA4xKWxzg
# DATA jnoJgtp4oegmUJfJ8RhdQeFRSpiFan4exsRuwXQ1wAXKQLksVst4hUtvpoaAvzyyVzbCV84zQ0q5GUp35flKB6aQIl26vmptu+vP
# DATA yqwn3KdLKeJTJZFvR/2epur2VPJhB5hSqhp+qs7+21HNm1r5vxQVfC4Z9yoV8lOclyDg3HpoJjV8JgFflfLd0LtfRuPu6q3TdvSX
# DATA 9jvLhU2eobPuDQ6GIc08h5VmwYXrSCRCAMpdRnI0o54b7psmhJB2fQrJFa9EcY6tYO35dBK+YsV5K2yjN9SaRGWH1ZzqONQ0aRU7
# DATA D1m3Q8yX1erYGntXQjcwIP2aMdLh/Zui1Nys0QaIwMbGDsfjWFxUP8GC2N9t3LP2SROHAIOYW2vrb2+03hYLnMsDyi6mxpMECqiv
# DATA 72y9Z5aAhO04cDnTRHs6TJLO4TA30/nfXp92DgaD+HTPzVwRF/+mE/dQbp+PX/wK83J9CD8tD4aUc5FMCVjLgJnIpXgm5bYQAKB9
# DATA ZRmW7ujKVeFNjCisQVRhnpCfqRprpGVWV+P30F773TRVtQYZ0KZEpJ+Up9EzvaNhAhrEC9QCCSMhKXdoej1cOJjnSNF6cOOHMjGN
# DATA nqYz9fW8yoltzmSB5yrEQ7zC98IL+Hx3cEOFAKS3I5RV2tiYvA5F39NHoWC9xZlcfeTChAPSVn3l/nvxLE2Z6Vh2ieOZ5WDPVKAm
# DATA R7PKV2p69i7p6GSCNARqRzblRdmAUKDuTDsZXbr6V6N7pFWG+ijFLuLiH7dP4biFGZfa0aALuPEjyhKj8yxV5qZqZxU984DWwnQl
# DATA VTTyKUkGStjF4tLZ4DfEnf9ZM2MrxxpklatCrk7IM/fpxZcvfh3RTipbTelg8vFdfYLZawvJqmRsXYYVUwI8hrmxaRz8tthyKj27
# DATA yxWWUHjaZyJoxuZoPVrbfrSys/pO/DKzzImVYJL/9eJ3frbUzzBTKqTT+yWlEIynTOrU41oek+c0Uc8xu2YLeeGiU3U+VG8g24nv
# DATA 9JOdiqg4tXg3e46T/8FIo+M6bE5Pp5PtXxC2DNiJRiAkzsxRFGz1eYq4fAnDTqY26hs1gr+KKGl89CAMGQgijFDD3on2TinGdDTs
# DATA DSaVaFMMAgQSR5uoaFkYdCdwyA6UysoGiE4dlvB8I+qI9ocjyGumFJ2dXvtwMEwmvX1QYU6GtL/sy7TolzLZp9jjWyaEfX41qLEc
# DATA ppq+Ls2LPPIn32aumXA49KaUK7w+had9lcrYZNKyuaukZ4+WUXFNk4IB+Nvvbe/UH7U2V1Z/ABlTpGeTOAhuPt6Js3oazJtqrIFV
# DATA 3Hk27WUw6BABOEb61+9k1YTjPy1jq7FNyYStfOoNKqwupd7jgXMD3pxE6JfzD8klQcFxSirej3uJGIRDG/zHUymlPq1ywAx6z7YR
# DATA f7Fg5ris7BxRSsTDR71na4OSlQCzgi8hr6JXZXoABAZoTfDVxFTOgDYQrD284lwXF7EbDCgavBS1Ox1e78nJSLQKI0HUi8XAO4De
# DATA wqfTwh3PJhkoW8FHibYXMOae20JDwvlDC+G0okUz7wCxw2NRpiiGVZ2eedVahIRIMOqfylgysQRKiCHmvLU37JzauBr4kDpxBuwR
# DATA 3UGnJXEFC/BU2kMEpliIVwlCswyAGDIjpgRUDCgpAwVYEIslhFhEtIU4b9UPu4PDiZS4wZgF/Xb9TfF1/XYS6v1TNEyTiIFlWEN+
# DATA hJOXRn9mYHw2UZlwAFo8I9yGPMjzIVM0wgqAaNoed1uMFoCt4d4yPoIJSkwQCeKfewhIjCcfrKGYbtnFfQ8p7/biLRCwpHkrfntj
# DATA 697a/fv19fg8h4pXni5kNlLw0XxQ3yFvW7xDambIF0tyRJxtD9cNWwZMMxo39oULh8jmqJ/SESQg+BTiBVByU2j/QqqfbVZrlBYb
# DATA iiYrrFNm82pbethNbahEZ0xpD73ZlPBOC9m44ISfCKfD5W8ugix9TLF6RD+nb4uXH0YiOI7mnb01FEr+krVb7sgUBXsp2g9EHuds
# DATA 2ebG9ss2rY8cWVGYwYRakMDR59yNZiaJcXmELa3CPC3etjNuD5KD7rhch82NYgVZ/cZvC8qo9BLBHHsTrZpbjL4Hp5aCfgZVljZI
# DATA 7pURM+N8GgiINHu47yDsp9OWYqY7hiHCQskSEQ7HZ8J4oa+ACwTinWBcPOOSbXWf9FC9cP5tL9kQYWJLX5I4cfEttPcpnvKvkyqX
# DATA 79z9KyJKmLEAhoMODfsmaFNzao7/hwY1ZFuaJEZbsULykm5XMz/ZL19qb0glchILr8n7PwN522rcb4mwTZr2bDNXQcfpMrV1OLht
# DATA HQ7AdPf2xuP1++7h4BtVi1oN+i558CgFECwn07eU9D23xT6VpUbSfbqELsmdR2MsOsOWkAcBHs46Y5r3gSeEHyC1inTMoWnyvebh
# DATA KYUIaLyioPqQhI3rYSxA5+WQtdO9jz8L08OWGVNwe2P1B3WTys3yLI9R9LgxlU8TqYAiF52SVMMQ5jo+VA0WK4Gu75qOCayowj+t
# DATA gyEmC8IEqz3wh+fkmkBHrRZIMa1WLLMejxN05BDrD79XVsaHJwBjuIl3VKYtsJC2hAy032oVjTchP1mrza8UtIsjOm9uogacgYbx
# DATA lzifDUeTBeWyKS03wcLMnXb/aAjIxjUCOUbxUDtNOsgGCJMug07FUJQlEiY+K0NLmpndkHGQmQ+R8rz4Ztr9fnuv28+4j2a27CrA
# DATA GzS9AFSbZtxn9N6MJxiXkhvBwaz8LP6Bp6X+CUJVcTPtnvTYxrrooktuo5tv/RmcxbdOKN8NuZXQ2law1ZArBGhFJ1UQFVXsUFgd
# DATA BzSXZt7At8i8gV/FgPE3nB3+jjPB33HUJTp6uF6iIBNnEoD33ao4+Am/80jzLx7V7Eo86rQg3WwIV7fqXBXwitDFIramLqtYQYdV
# DATA OWzZhZlrLKNEjT+BF/Fnr6PnJoRKT3ppt6ji3N9cf64/15/rz/Xn+nP9uf5cf64/15/rz/Xn+nP9uf5cf64/15/rz/Xn+nP9uf5c
# DATA f64/15/rz/Xn+nP9uf5cf64/15/rz/Xn+uN+/je0O4pXAKAPAA==
# END_REMNACUST_HELPERS_V1
REMNACUST_INSTALLER_PAYLOAD_V1
if [[ $EUID == 0 ]]; then
    bash "$directory/installer.sh" "$@"
else
    sudo bash "$directory/installer.sh" "$@"
fi
