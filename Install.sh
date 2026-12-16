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
HELPER_BUNDLE_SHA256='749e4333e17216ff23afc9a5c70be8a061f46124cc8aa50e94c6b44924e145cb'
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
# DATA zRfvEhU22o02Sog77we/+/et7H+jgP8b3P/dB+0sb/+Dbvc7+//ftv7vZ1grIpj56tDFQhLepPwvlg5KptMVaRx1Px2PqUYa05Mf
# DATA pniP4H11f/l6TvUtXixmqfpy+Ytkrj7jRTeTZKS+JulvXhz4arVMJro+cLBAP4X+Gk/n9ncuGYz5CSd7+2d460WZw6ziPT8+Pjs4
# DATA weSMyjezH/onBy+P9vZfn54Nvzh48erg5HT4ZesbaHZw9Iza/NCHT8N1rfaO9r84PqEbzclViyfEFqON6qfT2h9zy+Fnr4+evTgY
# DATA nn6xB2x2t2LfAlL50UbNe3744uAU01Eq+Q1e4TxPUVXxm+2WyDvNy35z1AT78uKKsdjwHW3I0u2RE/UpJ0t0S8v2Vi582/JyBsrp
# DATA uQUI59bI63XAwlOtjhFaShwl+LtjHdOELAnNd1oWjBI9ITHgnO+WKYW/i58MP2qPVaXmvdz72fBk7yssLd93i2jQI1xweNbOPcqd
# DATA LIuquNiqriFW5o7iEOCoOhUxJDJEz9UVJyO+3KROBK7L1MltJVan8q5s24Yc8aUGmFGtLsuV90V6D9/E6rblHW9tUboK1ZpS/6l+
# DATA urNpnX7A7+eNzQv7p9rHtU8rKkZ67xkHub9AmJdApYszYb7+EG9IiNV1HpKoiWGfJV0dWa1sqkM0lHsxTviI2HI1h82LNcYxtIIR
# DATA Xim9iPWIkgzQgfUcuXJMtcV1imrefdUH1NlNA40q3dmo6K6ddWQY8E6ahI+OLexX8NZfxPUoTSdV0yn8as1El8oGUqFNJ+hkibBr
# DATA Exg/VqvIOzTElKYq88ia/xO/dd9iPNM388lyjNN0GS/MGSXhtVh0ZOaE2ehrXdr7cp5cpiqD58secttGPIs4ewfY8oM5xofmdqYy
# DATA CNVCkThMZvLwfGcTT/Vg/xcMEj4vK6GMYFXxoZ1VhCLj2d7Znl+RCor2xsCH+3v7Xxz4thygDaK+d9p3tBew31rtMSfrX8/it3O+
# DATA N8SZpS9XFZn1wHmxyNKVcpgIKLPw3rV+KRcyGh1DxgpmISgQLj/i5Vzg5eHzKrMh/xPmR0KfCmKHRuXtHIQWKdfOm7Ik1dFGZaN2
# DATA 3rrQbJGKQ2l2pxNa7hkABAp0Uy6mNwjeZgW4c7+Ln2G4ur2rTJ3kQFVPmQZvk+lququYvOGQDxbczB8tL+L/C8Y2nXbAimGYk7Ka
# DATA BAuq6WDO+FuHzpEaeYB0DuteAeKr+UGGzeJgasaiK/B25Wc6hVCVmUCfLYd2SDgAV5Dnj4CXap0t09SfYKaNSyV5WaevW+A6GdVF
# DATA YF2ygMPjDzB6pz3obz0GV9JRYXyZsXXODXvWx51jEZO4J95V2IqlO7RF2NSxir8Jw1V0rY47uq4UXj1Xb108uK9ez7LVfE7ZqGpH
# DATA KbgrtX99CcvQqZlcfHdZWw6Vo92q0RxkfashWWjRheNutRfumLHulOyxSk/RU1V5SvYbri0p3PpUIZdEUUc75RvS2P1g5uUKW1GV
# DATA muemyikVgE/lFNLGypGIq2dOiG5ewBrDT/PbPwUNv/anonT+KWuc34DKWZOjo48Qhw52ESiqmVOQtRYWuViFRiKijNQW2Rx6B5Bz
# DATA iXfAw3SBPZjqMd8WbpUz68KNyUlV7phhwZzsTM4dLhVcTf/HvtMI6UAx7G8JBxbKM7shW03d4R0dkAlA1e1AChMr4RF8jGlrHRfF
# DATA rWDJIq4ULwllwNbqUpZMyiY6cvAdrv4OizA6Pa+rM/FpHV3kjM6WywGed+Vmj1w2JmmPxSo99hkgh8PrbXynLA25r64qSiJNwq5c
# DATA JOzb6UVX/GWrhSQF1ily1Qziz9wiryBQ8zJ+dT8fcB0uiCeHIfhRykXUcB9UHBEjrOajXS1wNCbuP89c1Pb4YvE1rMfpuciC9OWX
# DATA tjim1nxkpVaoNy/3XyLkLr1byC20Ka8UtZ7k1dWMU7yvFHBnXXS6hvj1dXsFsgH2Zc5zyNTvITJTPFq/VJJ8W+gAN5H1CmwC5Yuq
# DATA s8ZSq9sb1GpKo9fyxTGkFKKBYU39M3OkW1YS9+jHH8vMFQw7OMZdcfn1OUQXdOf4naRMc3o9LXbVohW11rV8e1UFro+gitY/HcVR
# DATA lNP6LaU6ZzfKmfGc7ZivwHePEVkH/RVsBNuiE2MYB43IwVfhey7R3Dof7FyUGISOEUjbYL3J5yhHahhRLuQrMv/+uuKq64WOwl2J
# DATA 9PlFIifx2VPbGPW7YhXJkHVNrla+LtkH6MBtfA7/wePLtO/T0c93k7TxGa7z4XGV+66VWg5AUjnDQbm+8oaDaO6PkHkH7jSzgthT
# DATA KqCcWaZZiGuYDZ2SSeDwfLpgt7LYYTNIMrANLFPEMLmCVMVBoGL5sVpgg/KAdMXOQ1ztDOYA4uo2v4hZzhHBnZKI5O5LXQ78DMxG
# DATA qfSrX2xI6V7tZTRPlOhl7GGNkScVM05DVx755pv8z4/zQOA14wUSFTxW8iddULhYI1xYKI/fkq+eZsZNakxZ6oaOm6E263ZFq5qn
# DATA 86ric7V13F2/5rB5dVVT8blWqWZRvCiTKWEAQsquhveQSElXy/mKzg0Ywqw9QMP8jiLdmzWUWyoD5ITjQ6Ig79WajVM+aETAnAWL
# DATA Q/ilWtTnsCHRW50/IoTqI0Ys/F1HW6j7IAi6XfhTdiwHs/tpyfH9uo0gV7pYfFtzOv6tSowMrbJFnGVVxhtuYFK5saICQbXb1BW1
# DATA RWiwoNBV23BRH7LPHnTdUS/f1qqhl/ycPSZgfsKRKPYcUkEUbNyQqSvXl3ax5d8UEWfEFN7Iy6g8T4C+3+7Qf5FrN5sXqhu2X+gB
# DATA HoEKZpcxesdtSVbHF9x6kpY0h44UFBhEU3oa1y/nKJfYKdTe3kvrvNXaUa1MO3PLgi5YoT2UT/SnBjoQuMAG6y81zU4odif2j/N2
# DATA pUSDU2SSM2C0OwX1Xd3Tlwcnp4fHR2pgruzRYJ/oY1x90qsUEuNohvqtxKzQcjFn1FnW3Lcy4VxM8N1BjzHiHsMKbTex/VSRCN6s
# DATA TZU21HkmpwromgV2CIfI0JRVcVb9+8YUOZwEMbJ+jyUT297VrkhMqDHeyB3Vad4tubPW1HVrHutCw4KPd5VCB5qJi6234/D2u3sF
# DATA kOP6qt3dWRuvat32gJOs0zsYYlT3OiH7mS132/pSd8XzpBxywQWg1v+RLn7LXaB71t5+yybhU9uWAWQ9u5911JzXCE51IyS1VluE
# DATA /QUiO4bMFlmKKZ+N4VXiW1jDnxR5W8am6lyj6RHmL93IxmWOFlUDlXXHG8WZv3nbbHKky7RZUwfokSLQnFRTFyfpftkEvufqL9GU
# DATA wD7u9eR0nzJwTTeAOGvdvYcK4xROgJvGZSGdtfUXH42Gy3gWq8tuvNytq0Wfgz5Ifa+7QZWfdD0N6gygPvdnHwYsOQPIJbhegYoV
# DATA L6650FYUYEZIZAHd8KVSnE+JIxns0lu56obqYeZ6kyQl3GFPfclhoCsYAF7QdWGpxlREc2lymAyJNErKF+XXumr7BO+vHyf63npS
# DATA iDHXKCAOQ+XAVBISUiZ+xrD8OHm7W2mIgbeJUZBksWttoNp6yvoNnTm65riBU+SRw4QU337Me9qJ0+267XVTU+1fbbl7SyekmT57
# DATA r3ooL9ohtCmkiXZPjB9Kb2qmJw3KTFNOo3f0rXFw8LPDU9gS8g1E+MHLV2df391TYqXw5If+3ozuWrKC33h903w1miTZFW2DDGW9
# DATA 2QPqftGrJCvpbr5IQ7BS8DA+lQ9ZwpaJV8AU+Eo/XwWXVGIHFn+QNL2y2f8mzOh+hgSUoo67l/AmrodCuC+7IPpfl1WV1sfAyWs6
# DATA XF8gwWmWR5N5IrdXmHtUPrI5ifW7Qq5+E+nZqSxjtv+jcS4+FOXdA9JAFiqZdiWVYDg5srGYLhextZlsX4Oreqz1ZAiR0IZ3Xnc8
# DATA uHaaEr2gw/VgWtZ+K4UH0rmiNbt0AFoHVE8NYwSVuta7HigYkK9hcG9jwtKjW0vw99HNkaa+HTy8IMXmD5Q2UNUMNCKpWgQh0JAl
# DATA WVu67oCo0ZPyVxnn1ruOMV/oxC54wCULlNZLTSVNyDLQdNUD1lf5i6URM0isFtceLoTBtPm/yBmDfOrt95//32r12oNC/n+r/7v8
# DATA /+/j38bGxkmMFar8bDWnC2viyKqMzDncUss6QKcAJoRG0DhEZWO8mth3096T7k/p+t8iSX81En1G/3KrP6LP1fNODl4dnx6eHZ8c
# DATA UqY7H0iSEjDob7i8CheNJH0ySZdLMOmfmAtsdZmYwk/5a5vW91GsLOP0V/I43/ckBQ2sDKr8g5JbXLgzLnNz/1xVJZziL/lh6Hfo
# DATA +c7jGxcJqRY+r5bLebbz5Mkl6CKrEXrF9XAnuUncOZM1YD6qC4bjzjt8ufc51h/MnYMQP9LOeXNzO9gcc/JPzXt2sPfsxeER5sBT
# DATA DFcFWuZpllA1JX1rgsn+q/x+xblWrhANNpddS77071co+KsKoedbLaTZjm6mwIAdFkyGWJK7ylsK08nTJWVcFG960SV8rHuN6DUE
# DATA l9+3wgk6TRujQPiQC0YeRnxTYz7uoPBqRR9MF6SGWj3y3QUM5wM34Tg3rlYtQE5gEc6Cy8xUEP2k8PwZWdOmiVe8R9F645HXM6SL
# DATA Swp8mWslGtyJXGRp1R6+Qe/pOUxBirWN3fsGudijTUtUo85mQed6EQsFWdHXLpc3OF04yj1vR56BufNRtqLVee3CXlAAPF9s+fKS
# DATA ir7JSAk7pfPAW7Okg1y8Gcw9i3c5fwrJCDQd0CwlqwlHoiuDrVn5wSRLmdrJAs3EJQa/J0EWZ41cr3vXKdiDQfYGe35GxQfRc8Md
# DATA 4Nkzeg868n+OGcr8e4Qdx5Ox21n5CpbOjRPoXXzI0xLsXZQU11IVLK2Ng6n1eBImCZcNFHPobsYrn2s12zM20bE/RVk7a24ALV37
# DATA sls/18Jzbr5cuNE0fkkd4SG0Vz9GJbhOYnrIqnAutw+1Xr71odNEODXDdW4l179ukpRuTFOYLsYJqtYlOKqrH+/6zbwj94xLWyqX
# DATA ATE90U5B0wgiSqIB5R6098jcJUOOj11La2gsVrPquRS0xCJ9OL2LOqeAiVM3DOZLvABapss/YqREfWRQdqeg7neadQN4zclCUSNm
# DATA ywhaUx5O9/GJOEL1sCSwxvAMHVRxlOk5T5JpsnRzM60M8/zYAJK1grwkbhtZ9RHyfbCNOHdU3bzH923xJaNOaFaacWTWTOc2iScR
# DATA H4XC2wjgzR1+n2O+MhbWIhyy1FImfULl64X0KqrOYsCFFXUhcydFSi01y6LC5XOXi3RF9yeomcEQ9pV/6kV9d7aMDaYj5j3mL5B5
# DATA 965BtHeHicUfU+cuOM6K6N7dCw+rVulFrvEpZXXfxPFcgMPLD4CZqn1Dv1m6TH4TIWbbzQIuHBQr4rSGtGxrSWjM3KMK5He2XnDi
# DATA hvdlcuv+mAE+mJ/wSu4jsKqqqy6QkyTsI7Rvi82vHKd+qrLjdjq0hmX9Jb7uPdJ2GjoK6TLVCA/qsT41FS2/UrMuUNecHAHAdd15
# DATA EPIoB7YmRTWAoUndu8uZKd2u7LhhiQwq9D4p322q0ukSOGeY23suw7OGpMN8aLPfx+J0npoYkzj3UbqakaXpeCKlgaP3lmxsM7yl
# DATA BfNhY7xvDgThPSjlzbwWn0rH2JWcorGjD9cdnXD2rRV75TfO7+qf7OpNv1NWkvNEy0xBETAe3DzRznrhyJ7YXbCbkfXHi4Xr7R1B
# DATA uzf3hiNdM6CEiz94CfoPfS3exvA+omwTIxJsy0TxJEab9inwFJ+K8NYVO5wDEVLqoNSud3W9wuouplSHVy9NLaez8ZJ+suu3Hhek
# DATA tPSIU/2xLGwpy8NqilkTmXWYriZ8fR464Se3SrFNlusWh/sbV/ZxUQHkdwL7ne2d0aayEMNTXT2Ybk1XDDZHKZXad3Gtf+sivLZJ
# DATA 9G0K+rLswbgmX8W0qyzXNe2R1VrleVkBtl5XNuQDvmwlqd2yuOISVne10ReS2f/rOYd1kYbf4hgP1H9pD1od1//bHPQGv6v/+n35
# DATA f7+UqKrOBxTOIRd5sdNVbH9UWMBCZwZ3n783V7flXvdv3X8FdtgrMLnfrvEGW75fqddi15/gg86ktspZLvY67ObLUFiJ0XzvGmm6
# DATA 9x9kpsSkq9XsDfnelsATJ8F0FAU7zhEFy9qrYY2MfISWIVKKIPXnHjni5yUVMlTIm0NVy+AS+FEGto9SfuTyZpqPiZJZ6eyWlk8N
# DATA nqjCLHwZSFHRn8Dilr6n+eMmOynWd2Fls8rVmpxkyBUB6ASB81goj5/DHO9TJ9//l/e/5NreqpD338Gff/nwlx/+/P0/CWVuvv/1
# DATA +7/FK+zf/wMWAteVPAT+zDrol7uCWi7/tM/UmWdyPvURZebvHpwB1RqXGVDpcSxA/usHZkCJ06SdvgvOK5TWfbHjB0SkARIokwbP
# DATA iT+bi4QCWQq6gpNvElrNcYFBOTBX9VlCUHKiZxbiiulB8wQdb0gz54wP955yHIV/JmeE4M7xYXLAlmDTp8HpQplkZmdBpwu7Jd7o
# DATA kCythvLDg2cB3/9fCq9cz52w/usPf0EkhZXc4ROWf//wF1QT/sN/gsd/T+Xn/wle+mc+MlhSQF+IxQKRjiGgJQDMTd0pywQUTKN+
# DATA FwknWEzhw92DMP8XLDz/ayTy938LVIOw/JrL4mNZeqAUqzA91rt//08wlb+E73+1Fl4iGYCwbiILBPt5Du6L8owwue5sbAWW3ulR
# DATA 7jbfwSa+2wR7ZPV28x12eNcAzt24/EUll441Vy6M8T1BLKvnnXcMpS78d6EG42EqBSvGhA3o4jxaAnUyyXrIxoRzvvcxWZY2N4KF
# DATA gGX4x/f//OGvS3bx31RqZeeu1ty5/kh0/L5Ewyp8NXv+RLyZnr5wkx0Y33ZqzGj/5v3fw5dffvhzH//gByAzmN29POvxx15ciE0V
# DATA ALwtrbwCgIoFru2EPqpI2LeeNWypv/Zpr/2KJsq3Q/wP9t62u63sOhPMZ/6KK7lXLq4KgEhJpSpDhapmSawqxhKpISlXlSkEAxKX
# DATA IlwggOAComiaazlxMumseDpJz3zoNbN6erJmvs5alYqdOLbL/gvSX5hfMme/nHP2ebkXIKUq93TiTpeIe88972fvffbLs+mxGvtP
# DATA X/5G/b8vl1hrJMWY3AXpN/aNXDI1r7E3SnD1xPMQsZaeE03fv27tF+oA3GT2Wdzsj09HQNFv4pG4GRwG/Jxm5mA6PlVXoq7+pDuf
# DATA DpmcUhfeMqdEfEXSCZXTsw8EBue5LCB7OUKMHPHnTIh/8vKf1N9/9/LrRM3wLzD9yM8xCwjsxN+8/GXy8WD2yfzAD+Au11OKMVCM
# DATA KyJyZRLBAYvs02tEcNBgajdu3L7SeeHNAAP4ScUmYRFQCyQ6XEWt6eEsFPuchD5A8rKWL/FVyIwrIr+VcWqt4EeRUf5XZIg/50Wi
# DATA nCqcAyVRC0VnRJ2ZBGtV9DChWt1QCt3dfSl6dXwjKrGmdgln2offnAKXDxgkfKsF8tC+loU6OHYtOYFwwhsXWUPHWY/zGzfwpRMV
# DATA wx0xUglmYEXBw7zTgogXDyP7rgoT603h0LX0zoseSWgCt2TL3aAa2AItWpwdqkb/MAXkjTFE0zjlVlQvtfhUbUE3oYviG2cEhMJA
# DATA k+e86HB+UPPZuGBygdJAWrm3/jYUYRR9lWfGoRUkm6niIMXBfqSUPz8V2GQ4qgXuAI7UyWNy5M6lagG9W1BNKJVGRv2fsNd/qgby
# DATA NyA+KPkuFD3Vo68UWfkp8qFfelMC4qv66tVfiqMID52rEdIbA7s4ODrrcpwsA43JPTOIXK3FqJZBMdn9ZL2hCsXonhC8v1IrSaRd
# DATA Efm0LHCZOphOW0p+fMNh9mi9QJ+L+UnthGLdTWZWUe7dMl5QvotffhUdvBo3rNV/QLniNwlk2gKSqR789uW/CLkBaFTh2DmXDOhn
# DATA 0dzRqdREZHzIKsHRfFB0ewfFeDifsTN62myiexS+BaDLoiSWX/PQmoEQwLAAgROgQQWWF8DUhQaFSLU71Hyx+Pk73P4/S6IT+4s0
# DATA Oi49gmKppoG3fQVMDPKPqaP0V5ABjY7TpRrHFkFn7cW4g32OnChi0ASp0Ul4eVpZnNFfj6fhLg8+1rANUT+E8plXRMOpaIFwq8s6
# DATA 5uQadzQ8d7p0qAcqAITRdxdThfaZ5ND1rNO5xOFDAmPkFKCGPwfm8PIf4aAJCmpo7tdwo8FjqUWY0gsNMTikjmU4E2JgNp12sKay
# DATA oui6ltRz9eXl+8yfq1H/IzHYV/+T+vuXC1baQjqJLksUDe1UKW4FnvpVh4hJNafgKvqutniN/zMsK9zJ1LL+OWlm6NBegdvg2KQM
# DATA JfSeNkSZmKPLPtmmXON/wd4reeh3kvtDJbENDq0RFDTYBbrQUVvMZO9ZZ4i+U8rI9KweJlF3OByfkg7Qn7i6nkpz2+8Yn1R2XV3r
# DATA XDi2fN13eyLNI9xw6K3AFwVueQl3JszK+I942v4ZTlfZ0dOCGnhCtJ2WV4J1OfdFaHKnWHeETyUljAvzbrtgCR0PjX6qz9BFfFmL
# DATA 3vO8XyPlvrui169fvw89wrVR53zeGyKl7/M9hb3kR9q2MTvugcaCo9vIcdFSVzCeuDzBgE9xrleLRxTKAnj8tZNCOdSLHgajFP24
# DATA AuvFShXB63+TKoz7FEz7W20JjVQpdWiULvyBfh5W4CQC/u5rKhlsPlJ56v4Jc6GCRlIduSUUVGUCy2UAokpZUal/CJiJxIqDrcCV
# DATA YsJ67Gmx4kYFzJOfON5t0eJ+pyw1JRwrTVtzv3ULlQS19GA4PqBECHT1KfGAIQa5JOyUNxOXZZztRYzTlVUCcCyudCUuYMKm1WKc
# DATA YQ384NKi2u9FTPMFFrq/+0NgZmDtliZGntyaKwdRLodc5iguEFAuIZx8uxm8yffGiaLVmkc8KajAJK0iIbY5fngp8tk3GV476z2r
# DATA 9hkyBtHl6rM69vT3kYvcVbdVldR+cMsNC1WdyxbWvqFXTYOuA37pe9I2RzaJ0DjTIrn+B1QFmbajfslazSuWjPD/IHTYPAvysXOv
# DATA 4KiYTrXi4Ch+CvVAqR5Pxk4OfQKRiNX6FdX5Odr5t9wO2iHXbU8ry/2J0+rJyLzF3D79mdGnN2QunhoRP4TdZShSwHv9uokGlNbM
# DATA ojg5SQ5GzYM5oLaUVF/kpfXom5o/M+YKqycmqDqWz15D2NQloCF5h5YAijB7xTbxRIU9pY0CqEj4fbbAe5eY0e5ZoW40Gy/U/W7t
# DATA ij6HTjaj34f/H4R/r/r531bv3L7zb/5/35L/3960NyroUKoLLeXAUowM4n8KjnEAbUI+VTdYG+yt6BRIzuP5jMoirogqAj7jvWGx
# DATA fOq3w/Hk7PWTug2eqc6bX7PebPlIcp3qbToEkZuQZ9xn4MYMllnsDz/DESW2HKpZ6vDXfIR/uynk4CBTXpaRYpQzCKyCw4636C7q
# DATA 0pSsZdFgGDZGkWo9VErZJkblZTsD0oN/mLENeQLjudsSM/0nigboWAXFvWF1lCx5CMqr5JEhDyTzWjpodSLrSX/QezYaK8H6kHQe
# DATA SnZG2JnZOCmOx6dmoyCRw42C0uyce0IBZLhj2PatPibLE76qJ+MJ7U4nJpEBHHEKKceXvMvoJDiu+oG+aVv3zyZlGjIvK1Hm/NlY
# DATA RqsA3iJ/yt4j/wKGPDfViR4ZZUNYmLwn7MH/rS4L/wIatqAhNAGCm4rr1hZN66PTCWm4Ixuz7PbHTBMcMUSU7AZ6jFuv1+tK+5i1
# DATA j4JbBemzv/bdLtR17OXvXOcK6LOBilU3sFm3hwAW0muYD4TJyyc3mU3e14XNWbPuw/XExjYwzrGYIHLNUB8jpHlv1tztbj7afrBR
# DATA I6TjWRfeWZ9ZKPiHyepYscVyaHpwauOvFWmBm/cY77a5+rXMjvnf8Jb6pZpHdSWle+ev0Mfmt6BD+h3Yl2FZ1DX012pmgzv5b179
# DATA lOzvcPv+Z/JDRIP9r1/9x9QFguzyXPNVlWfbcbJI4VHasvsR4EApFqSVEPxzinpV/pn8GKZnbQ0TND5Xdy1Q6/JsqAd4xSS4Cf1U
# DATA /faTgMT71bK6VDWhxaE6AgPuFMp1oxnEg3sA2XPQqQhX2Vw9QW1vjcvHobA5qwDskaMxqNU10SmYxAXyIzbkKhB5P+0+3Pqeu5+M
# DATA 7tQU2dn4OCxi3j7Y3Kl4u7t936u/VOO6PIGEbYdU6UvYdL+SW5Js5GJTxh0JK/pH1Es+olP1zjtk4Cg9PJcY2N+r/U7KnX/AIf0i
# DATA efXnRNTAJbd6QOo4off3P7H/rp4I+EhROrQ3gwLpV+DBqx6Ry1tNNHB3VQkQXiu/TCB/h3Hy6E0mw7OuS+3oH4jLwou8w071JQWL
# DATA tEryhqAcMQYd0rggSwOV36dz3KnD8+3uzoPtrYefq7OKv9T22ri/t71jHmxtf7T98OH2pwymKi+hfD5UsSM8HbZNx8pYc868OOqo
# DATA iTSdYhLRqSf6CVGHjrPDQ4KsLV6mIiZJoiIiSvE0U5elub8kL0F09fk1uxvArgACzL5OQHqpuJAhHLdaXNG49iKgd7FZhSknbD77
# DATA 1g5XTwAhOGBb5NHvz8dKFFdRVX44VNKl0zLH8JgrBfsrCs0HCLTdQV+CuAfRBaFeTewmMixSOmBSveR9bobrdmbSRntDG70RunN5
# DATA K8wYGgzPrC2tN1HfR1aEupbWyTxRVTSjlEo2msIFJTefBIMsAA66xmMAANqIz4gj0UVHQY5VTm+ZCXu9Uh2OdUuMZCWoWr0K6lbP
# DATA ZOXOYuoz56lOl5Bo/pOikP+AEiC6Duq24XMtMIa7JJPynb1x+GPEebadtDPNdliIpoGpCebQhBBBCdpU85HGeu2nhgLlXgQSGVPM
# DATA z2XkOSWUIZX4mqwRiWJMYEP4NTlQW7MJchV03f9HdDBEX0IUvTGWJBSZ69TDOjjD8l8poDST3IVP9lPQF+zyQ+OWypjL3WN1LdS3
# DATA OBNPC6TC5TrCU5sLq7nPAhkY3+FDdc8G3Au+d9NHaEVr3aQcNPSEgo60Jz1cfNyboqqgCV1E+6OadupiRbv8zVzNgrZSw++Juiyf
# DATA jqd981vdJBav3N/aeIo/lcoT19SFjONrWFElDvwZecATg/gJcoTfJLiQShDhuCUQ1V/9JZqc/qX8AmpAxqzKolaDvmOsnl6mOg8P
# DATA 9gL89SfzHJBe4c+jae/ZiU2j4oALlS0F4xVpnDRVgL1SNFYMBkh289HzGqhkOXm3BKj5Ij/jp6bqWFRab6Y6D5Fp0/SPax+08hew
# DATA IvvJ01nnrewD2Ac21EbVyNEz8PpGu3nj36WSjEK67ByU3DWulVCCQIpqPvLoKrwgwDpIEmDKU8ho0m1B94GGtM1W1JUdDXvPijZW
# DATA WWFP4PrhH50JWSdCxuwqb4UN8CsHald9blLDq4stqMABJVoJP5CoG/9b6ByPBkhbr8F81JfOKkc6MA8dOPBTB+xCHG2GCUbAlUBD
# DATA LiLnqEEdDQp/L+lQ8MWIcMBkGB4Yujjc8WAw6qd4ORDvNRgclIBbKP0uScLufYu2A5i5FNOCWk1AfPXMKEXe+Faa7d/q+E9WO1ce
# DATA O0dYQATROY3lonVONV20puPUlxzpu/GUV1akwFlGtD1KX/5X5iDgxP4z5L8ssv4KVAKKEJFg+4tE9yKhK1/cC3Hr2WD0wklWRPsN
# DATA hyU3Mb7gXTyZjl+ckRGHTpPDaurJF2rh2+lhr98/S6320FCI2gfvXRPJcZuNTuaSCKqOqETtg6As2+lBYw5dxVsV35gMJ2QVpZ3T
# DATA kdo3YwRhpw9XXEw3kIPnI0tMRjFqwsNjQmJIyKZ0bdS90n9heAbU/L5Im+Uiw/HugFmjAF5ck5bXQ0vnYFJOsj+uPS1uYA6HKToh
# DATA PC3eymr7f3xPUdzavSwAQBU+PTQeTsmJ/yiOgAtAU0ePbiFyJP19u0N0M2YHVRcKlOlWhdv1SMIKaaqlEzIiNRV4RwD1AZ5BhFoS
# DATA wl6SVwnlayRG9h0HF1QcMO6L6gySjvQ8pXhqqgQe8d+6pnNdU5jTyQ0RBJSaIwoVlD2h7yNuUyOUUnlCqQrkGueoDcaqXMQC7Plb
# DATA xk+oiZsGGsiShv/wwlPR4DxqVEL4kYV7R+bILBydOO/UxfLT34NoBDoSkHN+jmLwL0DiRVH3a1SW/JyefAUy8e/Q4+YrRZX+Rj39
# DATA DYpO0xwifXKiIPfkVRypFlzFKeAI1aLmzau/TsshFU3SWICFqidCuRjcNkiwMuYNy0CAjbetVtQcSfWY70lQucmQJXY/5XUKslSF
# DATA Kn4UyAwbx+7JKvdVWx3EADb62CA/Hma0b3JaUGwCmw/SqMFf5eefI+ROSG/rmReM9u6dd94pbwDTCVzIFVG91/lh+wMdx2TWg6lH
# DATA S851ZNVW4rNitB0siumGRs8RPA+8PPA6VLc5ZWw6xzl78mIJEiPgQw5OR/jbqptRCLRn6tynvxxw4n2719BmYTsE91r8QOvuPGGN
# DATA mQqh4+EkEwcj8FhPAtfyuzbsoQg/mI5HqNehGVW33xnllC8icn1JsA7PE1xT1Odm4vf1NRSWBD0ahQZREzu+kmvDpuyRP/36RSqc
# DATA Y3ApUfIIlpX6ArcO6IrNLdVxA7WWu6uIow0QM9R91uBju5HcI1hIn1B7O/WUP5Evv5PsHeeK4xazRO86OE29+ex4PB2oUzd4nnP4
# DATA 7Cg/hU7d40sZ5cQi6+0EYIVn43GYOeZIG1kHo7IuoD5wOniGKMJt93jhgghbkAlPpXWvC7rm+zJFxg+MFzux31jrEOyvvsqVXQvp
# DATA +mTugqpF3dXofc9xQYrSGXGjtTWdq2ZatG4XLrymXf7yLVouo/M3+075DoZWQLX6kIJlC3sFBJ1RMM1Dg/hL9MNi6KZ8kAgqUjHM
# DATA H6pd38BQaqvn48coADLgJT9Sh8MLibaV2BNU5yANcaaguaO0zinjdC81xQGPRTiOPOk0GNRM8UBgjEnbcW/AjmUi1ML1mmOXiBoU
# DATA 1WNlr8n0RmoDSjRk5kDJQtPJeMg+jfhMLUADvTnm7CTrwMtKDaKO7Yhgd+5zmnutXKsnN4TGEAw8g0N0oWCUH/c9up/vajKJBTpe
# DATA m0g6Q/IrwxhorJLedoziEzEdTZBKBRXXAIVaFa8d8iDGHhdMaBXhUwGKodvZ137rB+PxsCYRD/lvGvTujFbBEA5OG6dnG7YKCjVI
# DATA vFuJbh4/a6EzkpJn8gn8UaNtJC3SOsDe2KTdD+i1v8+n3IWWGYwdcMEjLi6ErAGdBGLIAjT8tIizmrrS3uBt/ZEvBnrSDPL+4GSB
# DATA DGDlnKU/YZLQ4LabZyfDNOxfraICTF7anL2Aw0CuFDhudPf2S2RB5uQKP53IOAKfA5hOozfIwdEqNDxpnbBrgqqDU1X3JFe8Uj8A
# DATA nxCUUeVvYCr8ezBCqFv5iFwuFaeY5qe94ZDRxm/wt8PxeHLQO/xC1gf66+40p1l0jLZGd23FHXLgq+k3NhXl2QSjUmXbhpXAoQKm
# DATA U6MEwE4hvqZqC8i19vKGmf9DXdB8LZC8iJlLlmkLrnGorlalQIPtQoqATwpdyQD+4a+tK5VdF+dugH4Aka5jijb7ibE8wUQDfdai
# DATA DhL74XjePxr2EJ00fXYIhCBb0jXs5wTahTp8wIUyYG+/RRPwPyR7D3dLBqWWejztGwMMWzKXMJZaw5PemktPif3CzAhkWihmeQ/t
# DATA cXAz6PeG6svXm4GfkF8RWC7+FG7pcI33x6+dpkyXXHMZ9HlXvXukoytMP834a855MuNzDlNWOR/YLiIdiYEvHvf/jtb9LwksCkf8
# DATA yd7e412AwoE/Gjj+n6PlDWFOpI3mSw9RR28OMP7/HJ2sfmZiiconrwSCD8a65PIut7qgLfmKbVRfV63tV6Ed6stXf+F3G+10SCoF
# DATA PYOfNUNWzcamH74eILJDHlMWvTt3brMI8GLaO4s2Imk1yeLy94KmNqkwt/aubU4DMtud2C7dyGSmEOuAS+aX1muGbeEnehi7Gw8/
# DATA 2t3bWH/YxR3Xfby9s6elNa5SdoPOWKTFWthpPe/2gcz74bzyxq3PmpbdvOF8ohZ9h4toKc05o5UdDY80uqj6bS93LLwWhDkRQ/Ih
# DATA j46zKcn+3ZsMcCVA/rY7uG732YWPg4HVoXXr9nLuQ/+VjL2v/jpZf7xZd04WAAMxUtCXyWeqycC5zGIDsXOZ6yUS2xowI1V7Cm/3
# DATA MIhlTUTUfzt/sUovrHvCPzOak3BOMJTw15K6MiUk+rrr8QAeoLs7YGjvrl5qALb/6sNl+hil8ibmujjuTckis8CPid0YYz5JKKs5
# DATA d6SIGwnUSr40PhkR2dAxjtgX0v3y+govSttbvRU4cGCB95W95NkBtNBWSgdjPITJqBlfDsddw46e5FpGcrROG0v4gxnf+uhUrnhR
# DATA ZNapREyArPTJFFNo7Kdq7Purncv1JWhNzjKs1QMaZlgXryR5tADh4pKZG0+gJtOV1yvmpGqAQgKgBXKnZT/8ouNMRnWnjJi1WM74
# DATA zxYJLW7oqfRpaiYv/x5Fj79E78svwTb9CyxOYeTkMKb9bQBJ92v8lJ6z4PolP/yVgZajKfGuXOoh2kDgJS1TqmfB3tPaZjbcO4sR
# DATA zh2xPRaCHk7R/4NR538mp4Z8kxFHzjrrk3+QYAFA7OcT4dlHD8i5kE9cwwEQXpDrnr6HxPWDaQ2vxavjd8BXmeKZCpkIQt3OUROD
# DATA t36KAEAAc61pRCrWkjecVE2deqL+C+7/tP1b9q7ual1Io9xKzi8w/SXcpsxPUrC0kn1QLk6OAXq8pf4gbQCixdJAuFv0I7sQ2OYV
# DATA F2RXsKjFr2Hx24hMHsQSjBV2fZG4WtT1XA8XiJlkRLO+CfmLmdOykMx1nMqCKgZHsTFca/t1x6Q1KOZMjBdUjcoiqOIjXoHUM1SG
# DATA LQuVnduBi8BwEvRGdbGiN2U90mD/8OmH2LF2UDUJjOvQsba7E8iv4ehI/Q0WGb4yuFzhWpyyc2qpUGbAFTo3nXfYsj5taTSxrXTx
# DATA 1DBKQivtqqLVsfJKCCxUTyutyrJbDpofq3SG96EYWUk9G/Y+Y1qxbjdqETBTmXGGCK5cBxCGbeokay+gDJ6fBvnBVAPc02gWXTeo
# DATA Xr6Gl1o27UYzGFL1pCsIwdE0L45rGmLC9L7uy2j1Cuupv1YGwIUcqLtEZ9uuPlFPd7xKHB0cSdPtyGuBIYgpBJbvof0SvQ0RTXgw
# DATA ahb5jLP/1FLOG0VWDxfmCn2fIq6KlD0VHNTwwjnXFgXjjOiax7GEYx6nb0wKYPBqJTfY1DTniAUyIRi3q/bIzee96c3h4MDivd9U
# DATA gkK6fGDS/2W0KkYIIKD2n1HcyT9QMKhBpSl119t7uKukp/8i1TYkLP0C71xSDvtKuxyr//5HCQ+Jc6ztGOfki9liR0zQOJHvJXFZ
# DATA eybVaT/Mp5AOWJXh+W+VTg2yd+2HyRcLAaMKRrfh4Ed5v2u2yz5vguoFrfZX8QZDbBE3gEjqe1NTXd6QzpiD/bLakcONbKeL6i5F
# DATA tnfVGAF3TezNjsi5DNFCYqKcisMJNUN3z0vJbla0y83/ARoRbtJCTfEDg9PEXrxGcal3EM+rCXn0vzPevXBhti/3qcKO5xYMNSA7
# DATA kCW5CnW3ccLJl4z8+i++LxpGPv4Fqnq/hgANfa35VWWIGB/pe+SJ5rrbchRAyVw7qTRfnNlTsIh+7xsq2olWsX+LYMQci6mZt8zb
# DATA Tl3t+xaZWUcdFV8jXmfPGbPErIzmfQFkbjkNppA0G3s/3eUeuFvcsSg/wsHaNDpiqz/IwUqEYk/1fmcVo/mQm80Cf1FCycVe0lm4
# DATA VKStCfxBG9rPnL0CN1pgARwxEt9ePtqhs3LcL+nlqnosjgtnjjXCmZrS8G253ZaFaCy8jlGFKNa7EayyLl8S6ffz/mPYoPgd8AGv
# DATA BFn51cZyhVAovb/Ac6KeCKllcHRpAa5k1Xak+ykDwXmOqjq1wv9MFjRPJ4EQ1YiUEGo6vl6Gdf+SsfNdELvA4GQNS5GRxwbsv9FC
# DATA AH7u6GehJHu02BX09gbVph0phITpvcB6gvuJF1IfBmZcxj8Fm/aytpR27/WdVVCK5y2Nf9l7iT6YUnCqkbN+EzxRFtxUxIVKuEKB
# DATA 76ZBuwiU1EKvEV8214zsajwWOABH//em7DvQjUUbzdTKSo9qDcsVFCyus7VO1Or4g5t1dbLqrUQSZuk7IK63xodE1ZgzjnrMwNMO
# DATA 7Hv1pRfHdUYpWQlPl4Iym+573YyiSeltKRqhpge09fHm1mfdrfVHG91P1nc/ycIIjMg2dag9Ys1FyrkVDfNnvcOzS82kNjB1Z4eT
# DATA EqCO0HIa1XCJh0aopQ7VuWNXmpxFccJBxJXiLBhx5Uc+fOld6u4Bm2CMAmYlr/7ORKGCodEpbjTqX6EoIpXoWrPuh2NwLkdU5v8S
# DATA heM/k94MFYvpaCSNDdAxYsbttYtM5/9tWjcVo/cD3l3IXF4UsBUbya4pRDsdpBrb9tbxbVmV7zKxHcZMGRCiyLO6R2IiilG82OO2
# DATA XXyNcZITsGtvqs8cVuIBncOjfVOyI2cK9p6eLvIRzkJlFDHgxdoolDI99k3cu0FRdA1C5UZWLhYPYKp6qLmsCt7F2pXgcjOfHd7E
# DATA Wm9CRc3+zdXVSP0O2bZtlHqaDyRKG7blMCzSTdtYwKILkNbdgzlK7wgZtnbr3XtPR5dQbEXiTNG7jBKpctYo8rlCChSNMFUvmN7R
# DATA gavso3cdYm0W0eWamSQBQ3uInphVy+IsNpRvnOYHDHNsaPz2g43u+n1F4h+v732ywJcB2wwshaHyzdnD8BF3zAYERTm32xjshfIu
# DATA xHeKO2tQNha0yTRJBPIuFIrqZAi0FCtdXj/PXfAjNkxDMrqU7Dj9UNeB3uFxwZOM9eI2RHXsOzZ+IC2OudyJ5jpPP9rZ3trrbmw9
# DATA 6D7YfrS+uQXKRukbIUb+eH1r46Etpt9Y9QdY7+Ga6+ByqIfeJFJwF4BrKOK4wP+hkzm0FVrwLm160KGrAPsT+CQFe3mtvaxjgjtn
# DATA ++nukw+7j598+HDzvp4K3RAG1IagE6FMWRa2tj+i+AYzL/uu0QtV/SMke6j6Oe09zxsRyG8T+bYiBNVgr0Y2jvD4iO4bLqitjvI6
# DATA 0iYcPXmHaUtHNc99sW0c18pJT8lCB/58nVA09+/euuOT8STiEFhHirLQYQ20u2UyYER2zCr677pXSvZf6l1pc0tUehFGR+s25w/X
# DATA 9CzUWDkqrVK91aUVLbrB8eko7zsNxgKUpNbM/aIePyZZ3bGldjJxEBagb12ZhMUIUGflClTq2yQT5xFq1qqgZRfuUvM2C0joI43/
# DATA W7rw8dIQ5lpCfXDtyMHG5nERyGCtlddvY/FCfROczSVWpv2yTnIQE7sadfbRowl/ZbiV6PtYrBWXWglU1ZqcU8Co7gHG/XKAsYBM
# DATA e2A8JAWz8DJPEAsV8cZcJ28f8mzqdwVPMp6HZSeUBCvzBdVDfm3tRLopkbHWKDupDHQQw26qxbbefDZO/WDf1/eGkfWWhhHJNKM8
# DATA LFvQ+IR5oURYsR7bMiFFyMNK3dO54bbu8ZXjM4Loo6/cZO6/uFd2c9JQGJ6iKLXufHq3ohzdxv+KG0/bMfIrRsCBdPQPSt/grdL2
# DATA fVdC+KN8OhscAU3lTd6uOfROHoZswbY15KGymV2xr4p2WmfoklIqawlJZv0FnVNV6potq3mMOIXaaSTsodqF93WV7aARjFZEE0Ob
# DATA O+p5amPT1WOQ2nGkbmWTgtTQn5gYqc68CnUfyYXvxg3+1CNbOBPSaVwGG9fSo/lweHgMTkCT/ATO1GQ6eK4IHP7MSqNiIx4n6i8n
# DATA anJp33Lf+Z0cXrtlgJ4x5Ez6JASTNBUxiIv5XYXlYkqSv1nPWp1KxAEuh+YvBCKcnXHbpfw6I4AFDDv0lPQE4dM1Q3KvzpzdoOKT
# DATA K8oIiyq6mrhQNnuxm3CZICCXsWPhuLiX1QHM9kv/wrzEWK+1l+h/xKWVWrUxHPTANYVyqx4CaAR86gvUn3iemaIJ/SNbiWevi8vc
# DATA VLErdes+XU3sXtIKFhfOFy9Gpej+neQh4sFROo95AVArkGmU+ESRTOYHakTJk52HCWHGUyZZhnUjjF41w9O8KJrLaaUoXP9ZDgLo
# DATA kDKUjpgE8OYlj/xSzBr+bAFkcilkYZnZnav1MjyN+hPFWyR9lDtC14VeP9qcvvFoa/3T9e+DIhX0Y2rqKH4opnfCZdGNZA4qrKIM
# DATA S46obKvziBBI1/x9acdr/rLa9zos1PG8FZY6UpFq4FIam9KWi/ar59CnqF4vkG/QNrsk4nUM7tqwPFNpCfJ1lMCaj7IS136fltsP
# DATA OiG/9mpDRgKu6Qa0jfE9bMe+A3klEdfG4vCg0Vyd8MHUoiWxUEzwey9mDHOpOPcZ0wELyGTqAS8UCvMB7xDzuGGywDiQI4NRP39B
# DATA iCNZbJ71UE+niiZYOB7PwVymDSc7mYc5JAG0JPbQQrgdSkjIEAlOX8wgU7yKMBI7/O2gf8SKGcxqSm/I+aLygveHnn4HeWOJVWXe
# DATA KceK4WF6NSna0CjlYKoGM3XmNmcoxMrvMh8QLY7e4ztd6QA8Az1FIn/ccwclWa2/ETq6zEXNZC8nFLxxQjgDTpguOt5HMwDWSPre
# DATA W2TRoKmGWzi/7cTyLBcxsswbLsB7griviUFiOswb6pBOcwna1M8nhflxMB8M+4x1pa4XqFYBb70KINMbtf200eckCTxNFKFCVaJr
# DATA OOpAb1BCaDeXjDdBAbctm62o9EZMvNc/qwJZYrzKnOOhdEBbjewC5bAznPVzH7Ka5S/yw/msdzBErKzNNJrYDNzhCRMMd5ZpqTlR
# DATA Ow9WBtqnyUbLRGNC2nAkUGCJMI6XJWYIyixJpk6upDE1qAJhnhGbFq6pJhTTQdYp1S7j8QBlGc9n7durq6yiplSQ4sNd8+eGm/Px
# DATA Mi660kmTXHQlBE7y8lfk/tHQMf+vfhr1AbcAOr/UYKWUl4m9y/8JFTngh/5rddQxLxxeF5nyKXkSCKNMhMTxmeWJDYjqUfRkh+7h
# DATA cOiGOa0k1Jn3G1At3cg5uDKL5pbh+viOIgLp1kG8cT+L7NdI/J1M2qIOJqxqx3bbi9XDZm2kXmoiy7KlefiSBhbJlwX0FcebYqjb
# DATA 63Ppq3He6QmdQMUFJZ1MXZONJFrDPuaTxnH4jOxDGhHF6zu5e/i7mwZREHMSF01aLx5LLAeeZPqaWXMVXGnmKIcE+KaLMhncZ0zg
# DATA l/U6oAoi0Lw8DMZOtYlxYj4YVG9zPkKH95NBAbe67viL9iKoeFe2oWrqAoCXMXe9Tlgs3rru3wnlOyKyHUkJJU6d9LzPbJIo29WF
# DATA ApIb3W2JQ9slBxHpjZwuSFpjrqR2YRd1yMtTpaBVHDFwywVNivBR56TpYIcS7svtkYN2trSjcVRGccQ9RGPCU+g2IXN78QCERpYx
# DATA 477Iz2TGpEsScpuGR4TDm3lcBvSNIRa01UBHIf4zensCy/oPjuXgmz+tVs8QIFjzAZVI2S6gNReo1rTqBq61fbKwbJBYkLvTyQmG
# DATA yBY/W5QVrJmAK+rLrxANQruGarddyNpowj4cq82VD4wjUF2GtrieZtgFNgaiupJMXB4h9TOVs/2jCfrk7qQ30CwyMA4hm7MP64TK
# DATA TIUdlNlFBg5PHUXioE2IW5L7u3zZbbJvFsgo9bAf0cmB/6Nk3zeYKLnG0040ybmolnUiSg9yR5ixAvxcT3nLW4F6IueAY3ORw4vH
# DATA WVMEQqov1JzKkpBSR5a4CC46yx927bpLqgUDpB2ZZWezikaMWiLKFHWvUKaqGynPJvJ0GEJWcivTgPDX9H0/TgBCsSkq/rFYpIU/
# DATA 7FoE6ppqCtBWsgVTY+UvsjtKuavu+h9ctqrXq8NIo249gVLJDbtyxM0OZ02Q4mB50z5Fi5Wk6j05MxhxxSDoFcjB9P8VX0WvY3WL
# DATA HeaK8HrMKjY4rRTSNlJHhncxgFsuo492N/Nxgy+iOO6snDVHNCQzrTL0dVbBxsDGSrHzKWBDfOigjrmfGe+Acjh2qskfqdHHeRPr
# DATA l4tWS8nTKfpK9LPEoFo2N6YWdOzgH1eYKvfT15ssXdcbm67F56xK3C7DbV9SWRqRL0wQZVu7gLeit2XGfIegbbwB6zuxox3EXFRo
# DATA 40D1NFYn/9B5V6m0VV9jLAaWummDL7FMr9+bzBhl3wvLLE0ltoy2oTSvuaOrNcnNOT0l/qgJ9iRxcYzsxNJVaIPxxJQyqM9yDs43
# DATA D/LX5fiIsu5kb2oZSbvh6jqg2Cx1khdFLsDBdgu1WGm2CMJK67kCj+nludayejEjDS2vFkOIqkAr5gp0RlD1uUVUpItJayKiYkml
# DATA W1BTd9g7G88xctsRQkI2uSQtCVhlqVQSvUvBkq4st4x8o/hQfb+BfyouIm7bjorWvYSbTMqGDS2VSvk1IcbZoHZeitZnj2krmtXD
# DATA W5BYQgMP089g/gWwoNlSzlpvBnETVZpezxS5e6TvU8u4vJIXZ51hCh/1JvL6tChpQqaz7D7Pp4OjM4yPZ1LUWkaVxTdds2wdz9s0
# DATA pupyVMCtcEv3lIyM9Np2RjKBrELpb7nzNcOdNZ5PtCtOIkevTp2rOj5GWlKRQdgJqHIZm3pQS2/2JoObkB3pJuXuSMnLANqgfXFT
# DATA I4JOAOuMIgaGg4PmNP8TJSLPmmhG7NLbmvcOWfYnasaH6t25zgTUz3t9TmGFU3syVhMxHg0Oa6DrX7tFGIunx5C6KSjwnvlcqMt8
# DATA 3QlY47jDTfiH/N+0xevtDFQZitWpmSsi92y2KcdWxpU7jedIyT1BrFrgxqEmOP7Rwbh/5qbr0T1FJV5tbfXWneRGgv+o2SpPEOUl
# DATA V4N6BTJW5K1O+UqtweGtKr1vS/KuHRQPx+r4rIPrFhi06ogOUpFQitRGVsOEikLQ76FF70uTPJrcsgnl5+tXP335a0Jv+QqTQb/8
# DATA HUbe/wKUiJE7ibcGzIN4n6JCqgn2xyoNF6UUI1gwJbVP8zDZOjqtKcaoSiWQOjstkidPNh80fdGxRuld0JMNMu1i+4ccVHVn9U5W
# DATA RRaW33zxQde2d3GYdTHldXcq1DDwsS/N9QobJIRHshjm+aR2ixllXOvLSSEIFeG3HjAP4fdoPS+v5k9e/pP6++9efs0mYMi0QFh9
# DATA YZbvGPTCr03qSp2tj8y1r2H2vSbknMWmgf/V4g794tVfAYCEn1wTRhez14ecrlzuMlbob03wGhQTAMdCNwKb2B59EhR9JYUABW+A
# DATA ljz1tOb4WZNMafino67GJ6BQtcFWkYp1L9NIx0311VWYaXMMVbRBlqwCbFYNYubCXG8NeaIamjnEzTbJUacFclBVCv9urk+fzWH7
# DATA PMY3NSHftrvd/viw283El03wuezxJ7XU9CwFx44xeNS097VRy9i0dF476bWgXRbEaNSvwehobGBhYw2qWybF8QNsXfsxbjLg9EqM
# DATA 60vLaPxbK6k43UV5hS+lfiwXOy1XVqsksIaROm29y0YlVVcOt8XGCfXM1l2WU2aJutDrJ7tXVoYTsnAxrE1HAHfJ9FegL7H5+GQ+
# DATA m6ub7FlXHfHhvBg8z7vPpuP5pBb/ON4pXUoNp3eImy8lLcBMrSnA7ipRrp06GVDSJesHn7DKJo7A6aqyDR4t3P0Zb6SohYnEFk+9
# DATA 6zEVHWplJWooWu1Q9bUbtwMbuDHAC5FN7wD0IfWsUGxiypz4mlg3QIy3ATzsp8Zl8R8oXdQyh0aPxi6We80jbcDkNOEACYSIdGVG
# DATA NG4yJ8bnTI+b4wwhQSM5zri9RFCGhBqpYC+6kxLTbAC+3ZznDj+hW707Bv5Ni8A/+LLPv2zEIz8wKG/yNzkO4m+ZPSlMegdCnD/3
# DATA fgY8W62FBorkw7PFXKSgclZFAZqa/EuSL1mBIP8yByFpU48OR7OhI4I47ggev6RrHRHuMbC4cUEXL9QWonMkpWCvpUrigrNdhyLb
# DATA 3fs7G+t7yY/px86DT3f031vbH20/fLj9aZ1SX9tm6G5XNI/62IBtVY3oNMWrHbTgCrA4muYRvKjBf+r85OH2/e91Nz5zrw2utBMJ
# DATA lKY9hze0/vxEyWtSMbVoC2oVUz3JRwXEKPSKw8GgzZ7GYAkdzdq3MhAg1MJ20am028Xd3+3C7u12U+uhXQyejeYnuODwZ2/Y3N38
# DATA eG9j51E9sb8/efJYehfSc/qnRhXUk2Hv5KDfS250Wwk5vQ5mNX25dARVkmikXFmT1wlzx/hefkZXicitisTn3TPFRU82XgxmwlXA
# DATA A3TOqTKD7nOfQztwn3NLnhie6YDSl39vrxrmMmnuHYG3TtTtdIGrKcKLSsgzAc30OwBjUtTsD/7tf7/H/530pj86UDRocvbNtbGq
# DATA /nf3zh38V/3P+/f27Tvv3NXP+Pk779y9+wfJ6rcxAXNwyldN/itd/+9cuzkvpjcPBqOb+eh5MjlTHH50e+X69es7ea+vaAduj7RA
# DATA MEFE08GQCdTiFMnsWEnTz45jYYqqfFPVssL8Ut/p9G8wjwLFAurXn+mnz/IZ6lL4J+CxDQcH+idwFP33uFhBnym4lKsimi3DrUsX
# DATA mZrGFMXWf0Kb+m+p2vGeOX11tbbm6XzQpz4w8dV9QCWD4hjjXl8xqcOhGlBi3AJIE2LUDObqqwbNOhklv0D0teI9nIBYNTGBaIxB
# DATA X71oi1gb8qBCYYID+WxIyIr0UvYV5fRUZugCnlbM+oNRc1D0ZrOzWujn6Y4gfUS+zIkIIVTVTgcQCEJS/niEidF7lMHmRH/fSlwZ
# DATA nbvES9/kf2s0bOR3NHLiWoPRZD7TL830bo21WdlXsYOSTb9jTTsPjSK+6E2Xi9fg7oq3diUBTcD0BeLtSfFMTb86DmrL15NRfqra
# DATA WDg/0LCpX/3xQ0S8vQcHB4/LEQX0oa4TgijtYNYnA9vDbncwGsy6Xe4ZKerHX6iNkDrYSNbwQKoTE9EKfXViFJrF4bGSBrSf7zlZ
# DATA QAxUyYVRsdoQWLDDNuHE21+wRqfgHYS/1ORNz+jPo2nvGWyGqOOrN0dP1LOenQOUXcfzmTgDar5N3brmND6edlsDyaAJy/beDHTt
# DATA 1jvNVfX/1mCwQ4i1hjLwo9VaSy+W6fFOfjKeMa0rtHaHInRoaXsJVpzs7n6SzOYjGBkcBiiRyiC+4VET1xL/wgWlFWxOlaw3mGDq
# DATA EF5p9yveh+jB+Vnjo/H0tDft5/3G4+kYnGYTu5zyrfoL3tkZuKC5s6kLl5ggTiB14XZoKcOXOKAgutvzJ4+dAYJB1RkYUdihXc3g
# DATA ib4BcAyFE46GsNRiXsDPeIJB1SI4+ia74924IefRyc1qF8PdC1x2P12fqx5OBz9iLApQNn+Yq4v1FGma/dxe+nozgHj1/cXRiFWK
# DATA mMkf1fwDzS7r8DHSRZgWWhNx18K3WZPLZvFx3If44dGssccJNtyJetE4PT2F2J+ThmmVMtzYFsOZddw2FA/JFYWGbTWFuOTabYGR
# DATA BCf14409tqyvZUt4equNEu6wHbF7YH7AgotbByawDf8xZLttyLcDOhTaw/D6LPY1XdORIWj76J1FBlKNDsBgLo558vYtbZwUNsoy
# DATA EyVkA+GKsuT9xP92keXQJ14gwuneKNIyVpfa6bO8xFGR2bKws+qexNzgL2UwNH6QJEFELX1VFmP3OMkavf3l1Qw07s6t79aTt1dv
# DATA wX9uw3/uXBCGLW/Y95Jb8aalWU/REP1BVrr6ATbEooXBzZwc9QbDvN9CjpFoB3A7iEwGb0YWoha1V9aTPdq8MetlxeT93mdFfTLK
# DATA UZfME3MPTMjgPHOiih4mj7d392BXoMesH9UKnVO3u5MJhclZw5xQoOCbelJDvIojtdFnmeNXUsyHcIj7s6a+sSD6pVd1HQrAsx+p
# DATA 1pvz2WFMLVZa2aAYA2HtzaiyJqNp1NIfAOt9a3W1tbrqBc1QXc3Zj8AqFQ89NM1xWV0rfdOOdpjPF3/RK3SJml+6afuc2f5yV1Wn
# DATA fyBszKPn+VTJoQX4wBd/Mu/1QaYbz3qoPG4DIE9vMCIblHGNh5ufw+IJmACvneRNocVRAejCd5mpmtX5cIjpimrTdH+98YNe40er
# DATA je92G53z2/Xbdy/UN17cfKl8SiJvf5wTsz4azFB679vMTwnNg7cxp7n6EAPmVnTwzbzonvQmKKDQnQgElPX7e5vf30ADiLp5qbsT
# DATA OJClDzZ31z98uPEA5bDBibpP4uOHm4829+hp/mICdkV4uvHZ480dejoedY8pR66twmSttXPHrkwmnZrt3cIZGX0xGp+OtF4g0TWR
# DATA uQt6Wod2wEMedMC2SeDGXSxASIerWd0rAZ91Z9Pe0dHgUJeRy7qavNemJuCP766uvrP23e/eevvOO3dWv/vdNX1rwVLYg0ihRaPb
# DATA HKHndsK9UHt3DjfYwiwi+Mg/O0PZLDKyLuzeWVcXo0GkozE9T7PmfDJRsrBF4dP1mRvK1nZ3Z2NXUV+1lg/WP4d/Pt3Y+B78+2h7
# DATA a+8T+OPzjfUdeVkpW6hCtTaeQpwBNp/YbpH/WG8Khw5hHDpBj4ALYEPSjG9Gb/t5z9RjwBfgs+QgPxwDAIgpKI8Bp9ahHbcPM7mv
# DATA t2SnI3erfYwdMrvbGjv8xre3up9sP3wA9Z8ViT4D99Ae+ZyOK/C1PmvIzQ0O0O7zU0tHLIEi7wpDo/BzXG2J3vODfDpWDLQ3KhII
# DATA 9cYDy/A9klQ0k40Xx715gcEfh4eUMOJE/U6ogYQPeNO54MJmfr/tN2oOnJrNtSA1A80z7ilLYTT5uIgHB+LCmEIVsQfUbIPOmYvM
# DATA zVvkmtwjnu+hv2Q7em5p0qFSu2/uWbCq5Gg+m+NSjcBaWCTogG31SvJ6Hduq1hoI3a7YQ08K8FijNJ5KoEl+pBb3npKXZ+paT108
# DATA 6Z0lqtUR8YLeEHFWkmICAr+mHb1n6Ja84rDic8u2Wuw1r7d4i9fA0PZ1uMBaOYPOA71KKROhpUH8WFt2bili11i71bi9tnfrduvt
# DATA 76r/+0EAW5NyTx/Can4Ioc+qPSbhzrtdTThaZmLBewZZ2CbQx1FvuAt8HeHHQFzF3PDg4FdDfp9lAbBeKkyC4ItvRqJIIWPhpjHO
# DATA Rdrnfrc3SwMxbV+/XSfYdn/uxLciu/MAYYpsC/wslfkj54KYtiHMosalsqSh1vT5EKKacdbGPyTfheK41x+fQtRzIYZhq7kM+Z6A
# DATA ZudwPGyJs8AiF2pdGQSMtM/CzUJ/p6QuTDdZ13HzEEtcs70m/wv8+UQtHOidamIoWtNnB/hYP8GScqhe8aKwRV2kFN03zfp4PoNM
# DATA X+59QSu8ufS+roX8P2mUjpgMtUeihas12qZvVg3ppcex2ZrtrLkt6J66p4GuIZmbMwD6+C7KNuq2TyXg1+1by/T5se6r0cc6oqoU
# DATA UzkoTf2Jouo05+TcLunko0RDhFMUmAqCpYr3bGuchFtYanZlRkkh9TsQTeVabSvLCoe4rnqviUfWRIRcoU7VyJvqz/3GWsffJ5XX
# DATA hrW79bt34N6gmsuWWRiJHUBqXK3v6yXFMZiJYEeQzpgT0YVe0zyB4fKkWAXuOwx4nh+E17e64WzG1xLzt/JNDGwzo37e59F8J7lv
# DATA liZRQpHaLDNUUWoPxiR/rsZwepxT/SeouUEO3APcOXDWAgmGL+R4fyRKNMiHfZQynSubPTghWXEpB1JTPVrLL+sxBlbGuTqGKDLq
# DATA PfXKIUn8Rs8LWRH0NgP/W5Bq9FuE4Pfv2zj5eGk1ePJR9r2OueeuSQ5l6pVFArOdrVtNzuDZCNnReaFmlnaCq9oonOz0BfnDIEqg
# DATA OTxRJo6AwBdyQwHHsz2MftRBoqW7ZQPSNPnpQqO13mTgXL01mVTPtVa3htonCJaFyBs0M988OGvovYNxOg5NAJHMBBD2jnIwjFkz
# DATA gQQvsqZPGZxhrKROtlIL80JDUcui9mCXeAyNw8RnAS6TOlo69qpAPTPKi2DfQcvOfocyu9RxLi2PHh8dFblQk6/WkzXygnAr1Zh+
# DATA C+fqA6qxrTWH9BNBwv4QhTvzhqp3GRvKuHEgK3xFQL37Kf5y83Y7L3Bz4xdhcAwUtCocRJqCzDLLUVWcfnY+0MjH6jKHhmhcoXuk
# DATA DdQPewkChibq3j0Y91MvthTczRnxeJ970wnDrEOVU0Ywjb6ZqLzfD+ZkLMlZFKOmMby1QOhE6IPJJO4F9eYj8HKtxfqR3aO50HcX
# DATA +OGsKMgUWAJhAXBJ3D4fKKH4C58VOhMC3RTVvB+rpUydot0p9bBpjSznF/VeC7oXr3QDq+A7KCi9czBOsU4DwzscVH/2b2pQyxqS
# DATA 45wH19KnlTdui/pw4VAMLKKBEhkr0uqSMWCT/Evns8l8VpbhvMyeTN4wpsuoDYA1OABbsqrnYAzeNFAbD9KWbUcaV3RtPHyuDX+m
# DATA LGPEEDJ5wRCX6PyvwejqiQ8gMzgS38tBoQv06Kwm3ipeAPVny6hU1bjUDT4BO8EZXGScCdDRlEXz8Fh1qCaIrOgab6c2+ErQ+OlJ
# DATA 13g7SMlXFHM4EtjfhbsNYVvff7K7111/vNnd2/7exhYQ1x1AjD+EdQGLBJmHE5OiW6uI205Vj9Z3fvDh+lb3ye7GDiTrRQ0e60x7
# DATA fSU8qRqMS49IJGzE+Hh1j9d3dz/d3nkgq9OfQJ/E5BinAv5pWAZIaIZnYF9uYlFzLFg9of+Ud7qWae2CrfLIX0EmADyELlVEfAGv
# DATA /gUGlFsFWJRxDViUaNAnAE9j2fN+OvAkDXkZgW1o5Z92W7ue0xddrNAKPlR/tlgNTJ9TeXujwvMC9YgRpXYbwFhdMUHfu8Umxv4h
# DATA 68UMoxaFrU6WyoKFhX0rsmo2hW1URPVOemdgqK1L1a5rfYlMDj+0+k7thq3vZOpuAdcy3+pLYUPu6pKMJx7UdZ+E7B/ihZjKpPyl
# DATA oRT1pUUXMlVmS/NeQQlwKgnKjyz9/cHRUY7QfXQjuIeNjtWcAS9REq/HjdFfn5ntecpdwWPBc5/qyVcP9Z8yzqoVHe5FFgSjusNw
# DATA Y1K173g9AQeOUjdyrA43le2yd8B9gQLCIfIeZm1LFjmduz3UukdtQ2ESTdOaXpQyaAnWbtkynYiUeg+Thn+oJ7hRH2GOTH/nXmil
# DATA HtiVjlhQaCXnVsi4AOmw1z9TD9UNFoON5/vX9YJcp5xqcw03AsW1bpcy4hwq8YQ+XfAZKOoU254V3Dx1P7tIZRdReYNegUw2KAOP
# DATA qqJlDP9+dl44LljXIhr2eJqrHjw7nhm7ueSI6r5OwnMz2UHLR2KXwY0v6k/Pukro8YM70gdq9dRzEyFKhnkig+HRcTEfTOzPmSKs
# DATA MGZy6kzvS9diNObPjtUhga59gDs9UR8Am0P7whkorP1u3YcNOiwfLwQXis6w9AGKedYOgwq7g0pRXnD9gKYRf9kMVAiZwusuL2pI
# DATA DMAGSqnMmEx07mkzdoQsltN1i15aTWutS20EmTR6qSt1t/IkqBLhgQ6rpchBNUzL3L0Zb+07ybr1TQL7ipJ/h2PFblnHlBiQHvJA
# DATA R0diALAZHQ4AeR6h+ZMDJaD2h2d0B2xGG3Ji9V9/iuPTrK+9mnvx6yrmVX6U7/N4SZsNcfAD2N/THM7fxJzz2djORxToAba6sYKk
# DATA Hc0TwjFRKtvlu66rtmemsvKYy9xi1q1v+4oNKbZiho1kR/NrBzIttvdKmKQeAJ/xTpRdsiwcYY+Ce0cYHCtDmcVRU6XccPeT9Vtv
# DATA 39198mgX/Voomx6HQTSL4556WZt4aMXH+Yv+4BkcT1TzJMg8JpSKVf1+OkrJHIQSMOrjxc3t2XB8UEtvMOnPMpeHEkXuMxfjabrO
# DATA W+h6B1id5IyykHlOxbRbm1OGHkIBy3X8tVjI6HpT1FmT+eteIqYb9UoFNj1Xj8H6zqIX8ykl+dExHffxUKVRWIIrIRKEQdYoD4FD
# DATA berDAtyLFBdkJ/pNSSvuVWqplkhzsGwDeHVpwNVFAx2g5xyHnrfX1A091ghKaSFUgPT90rpDW5l4XdYdJZ40COQvFnEe68kZmgnK
# DATA o9uDD/RNqME3oaqvdbx5NNQcdtoaasndOyA8ent1VcgPOmzcTnYrWft/f/K/vA1+gHTfNDbFyJ3OZEfiCN2FkbKLAlgveRcRUa7o
# DATA PvxHu9tbDxBSvfSqQgTnajcO89QQGczjQlIlypegtyEvvaYwcwkCgM0raRjQelUVbQ6HUs1m5UG5a/89xK762Xi+/fjPd27dWfPi
# DATA P9fW1u7c/rf4z99v/Of26SgZj5QwPUN0r36ePJv3pv0E7RX3ki/yfIJRTnDAFA9BsAf0SzmzPlDP1YGE4tFIULzhcSY7EcLJTwgw
# DATA wsRlqqM4GusfgwnnuXz9yNDjYf7C/pjPBkPza9YzsZ426ZOJI81PJkAqVlb2wMUw0ZlFQU9MOIg4W+nKzvb2ntbUEwCwKddASEWD
# DATA mpKtPNj4aP3Jw73u9qdbGztd/jK9OZ7M7EfpypOtTa/GAolSn/8ta6CpIdGylfvbW3s72w+7j3e2AVXSrW1+dHpTJpVs9v0aYYmm
# DATA Y+jx7ubexlVrKUhgv/9wc2Nr78pdGQ4oJPDR+mddqKD74ed7G7vgFGkDZcxLeK5EaJzC7t7GZzi/abr/ZDSYdVYeCGnOKv1x67M2
# DATA C9d0BcFw26N8djqefgHyQZM9gvqQ5WKq53mFckm1T5QsM0ADNpdb2eeUnp0V4JltdWGEbJQrGy/yw11wO2ybM8nnManaODexV4p2
# DATA a3jiFXKpxG4Cp2ormWdlf5OwnTsrn/aA1314FumYmgu9pBsfbX4Gs7NvZ2ILZgJjHTtPIT/0EBLO6EeKmR7Aij4dSaGYsCf6NImm
# DATA BJygop3qpV9//Bha8hq6jytbpHaDcJeO0v1z++WF2xfaD8ne/cfxjnA8Lhcjs4XtkDXy3QgzwmFUmQOfS84RsUxyKHtwCBpQM67i
# DATA sDcBH9Yuydz0sCLlMLWO/5UJ6fQthXegE91iXE0NjWwOJl2nJGbVG5iMfituSAncrAcvhjkCCq0mmAYAXwyKLm6Yw14xcx/PMW0v
# DATA 3qD825oEr1xPuNghh/xuPoZ61PyN8pl0NUod8ysIhdRWZvJ0qqUFY6aqxATQE+qrHii9Iz1d72QwRFfgweQuRjGmrZTM/hbFdTBJ
# DATA ZZtH6iCQXX4AfTtHGn+RnJ+vJJhmnmVL+I2XIJAaQU11PB5ruVOJlOMp+FA11lbVPQSsuGe43yaze+qrweHJhD7N1XWooaO/fjhX
# DATA jyfqxsNFnt+tLnRxoXsEv6lDg8ER3v2vD8fXuUX19Jzm4SIpYF8k5zj6C/u+Px1PZH1HFDtcMkb9tnqUqjb1f0BU9MJRmmCc2tp0
# DATA Psy1MU4YlOAQpaOjGcW+UPgxfkAgfDk8wPXQp9PdxrqmJi0lBv5hYomyaovUrUh86O/mHQJ60Hq53oi8VzFpdaLqpuo0KFBvVNBF
# DATA EeJFjtJ+jp4Q4bZ6StjTsY7jEaQdmoJyB6fM3O70cBqH+N8j/G/KhEq0n4VfVJTlDGOH6rJ4Ohj1x6c1CIHlv4234DrSo74Zteol
# DATA eSMfDsfgwI/egmpU9/OpEg2RYIAcCfHkCZPL5HCqrtM5JyuneXnt5cei0SWknKyvsQeutg8EVVHTtjVOxqfgt0ey9ADM0siWQaOr
# DATA +ATZnTVnLxTxGwAmHUCVNS2hVhJGb4peqn/8tLhhz7/68fQc9DI4CeoCq/gF6HWaj5RUuflwc2ujNPlmbGoKnGxv0lPcGYwfuXDO
# DATA WO0hdlDMaVJE0jyZqMs8HtmEMtfwRKGNBWzpGiOCaAnaUWcFHYxEZ8tqSuDXsk1fcxHQIIlGQr54guKbwSo6SFQQXndZwruXHA17
# DATA zwrNmu8pgvdUBMJTvWqBc7hzzH1uQnxidjhJ+nil+Pe2MaKgsq4sPMREUDAYkM7egsVKYWuk72J85kUaPz7RhZKNqlm6Wos8R/Dn
# DATA 2tsn1AdNbCQsL4so7IwE0HbG1Qoduqu8q6S0sZMfzSm8POHyOjSiX8fb23jaQx8qfZNrnnwBt6cJKMfb2BR5S2FUqhKJ2mkT92Ij
# DATA Bk/soe4d9S3aHtTtoe1BazRmEt3MW+P2ZDpIM+GUMIG8toyFJkZYmeGZcwLHBfnCcw5D851nylHFOE+pLaFzcSK2I6Vl7wLCRA1R
# DATA RrqL8kSjXI0i+7ur9XP7zUUapHLWuRmmompHDpT3kre45rfU7VgdoKcmhTt2lLMPyi5y39tXuKDWkxtVQwSeo+iC7LX27BiMZk5Y
# DATA qi0Cv+6+/fbtt6t2sPakoOuVcJxUPQe/LtRWNE+PB4oTpOqZGwWtHpQmWqbJCHz69HPa98FrDv7wiqDbX+RrIMS1TP3TnasxXEOU
# DATA KnXFzNWvBeUx6vIPk9Xx6q1bVfPzZATu3smTjz5NxDrqemV4CTWkU3gKVXc+6zHYii5E3fD5Fzxt7nY3d3c2Pq7pr3RfcTTyYcmA
# DATA /e/CMb7GODkIzA4EbYRw9aQ0pv4kkK+JM2jol7FHrN3yMp2W1VHT4Weu5duNplHfFOrum9fEIUZ5Nq190FKkIftgf7Xx3c75Wv3t
# DATA Cz7QdR5SVknlYVK4W5hfYD464Ys+2YuLGLFm0kNH0YtOJU5ENdYvQ/e8RBPAM9URJJhx4Hbzic4IFlOopKVfQ7aIJb5Cm71dijiw
# DATA kK1WpPa2YsSybXHoJO4F5hjLAOk7HQw7V3lSv4ERlI4i7qXg7QzenG9ozWUyAVaumhy6cE+vE7+7Ih8z6lq4C5yMn+cOA7sqN2FI
# DATA 3JYlERVKGC0IsP8BhtDCoyy0joKDAL2DX7e0szky2UmMt+JXE8NSrbMD1bIMi0X1JE8TfRayj/9+uKUZaJyDmPVUF7CuXtMqPvDf
# DATA GkP13yFTex942iVYbXySFrFaYUVXjA/Bd5yo0qe+Ov0+NfPU02LzU0eF/RiXgi0RNWCYvcbReuOjZutm561MK7FrlpMq3lq3v7IP
# DATA Mp+1+quCvVw4R+HkVLJefydp6oCN7a91PFwjoE8kWNiPrrWZtsAFnyjISW9CmE1Uza2Oju6tgxcTfuGd/uVHc5APx+A+Pxurjoxn
# DATA x+h+j1oa6fKvaG7MasG01kIcqnu/CQSIkF+Hcdyo7UcYW0fMjE7AKJkdmDtTG+WfzsbIC0dnqWFF6r+ZQF1EM5E8uAuZLw6DeRGP
# DATA wk1bvIC7e5yWwzN18NE3xnjNuJ1xmJ0VFw5pfIF0ski6CqsvmaqF0ocby40mPXmdN+cCTe/BKWmtXLpH3hyDhU3N3MVliRIbFYw9
# DATA De7ndXZihAOrbvcsyWSZuLtnK5dcSLsZl0rgpLe7J25FZpklsGHeG80n3QlmnCVESe0w6ao31DuTx13myKIgStJW9Q6K8XCuppeA
# DATA CZpNNj6RgmlWVDDtI82QuEf4VQumeXZ8IZA+TMpxhPa4MQVf6CKnvF0sMRQZaYk6FQFEiCXXtrU1hx7z5nmG3Jxb49lH4PERcekO
# DATA YDsYkAj5/cOt79WgHcPrFxDoYApYyFKzYPp5IeE5UMYyAZJ2ZvB0gJJuahdT9tD0ioUNMH0GJ9bpuhE3dKxSLWwNoxtklyjcwanE
# DATA zM339z7LsnizfhWODPVgc8ed03glFIftVVQLpDGnJpgu/QCpFIxsTT5l4cp1v8iyS68rcl65OLEV5uMKU+udVQRXpbNKYe5eh5wD
# DATA GxzwCB+Ip2vBBjgZy/bWw8/9dCz299aHkDzFoU8V58YHNq3K4jI9iCmW+fDCN3hqkbPAf0bjWlYtf5euuDgKSXTnL7s7Ithly+0I
# DATA j9gJdGQjedcoFNzB0eXQciiaLd38fbkTDTyu1wNeKLxa9NGnVd2WZ0eNdy3gJW+uw+PBsD/lTcP7r5KzWJYsOUgojnEXOEJUN2Nx
# DATA /PTeKfD4TKl99LlV/NtB7gHegUnQgW8EbyUIMTeSARCdcaYqC+NwZnVPTaS6GJw5y1pE1tUMRnNU7FnTzboYTCJ+IWeRvuKr9tEY
# DATA ZGR9MS+YeUfanOYmrBN/O4utS/jigRJkfGRZ1FIwiFOJFYCwRi5jADDc35oAnDwObrfQAlqLbThwKIxvOD5TDjFF98ObhLeT6/CV
# DATA tbu3371j4QHgs0Dc92kZdG7SG0wLzGtdxOB1BaY8g/TUNSbLCIPowm3JcD1UxRI7UWBwkEmZ0tVjfKqvfSWQJYD4cQCwAoglg2mZ
# DATA uxmJye9rfAA5H7o49C54zbTxT+eIS7geysKOkD3L7AoxCt9hSj3iTYHOBiT61+DvaRdSb9n9isZ587yqWRL0h2oYaieyp1aRNBr4
# DATA NWW+ZOiGU0oHAKY8Z/vhoRadaFrJONiVFscicybZ2+QrQrx0TBAiBTu2uIP9QyUS/Aw2a+q4f2kVBdaik3B2MoNqNOsdHncZh1KM
# DATA CNWzsOZXmd8dqo5rr5zhcO9wu+jZl8VNMOk+oZl19i2q2Wr97q2L1O929bbjYetvvEV/AwtOypVDjJOlam+SV0Gq/uBWaU+gSATR
# DATA WVAYI+1U15rFcRpKc0Zn55A4qsGhaiyqPRkNTLxKEGSsl4o7oAOE+i2pAyOw/NIY6DJdiSgFSdxBZ05FSb+Fz2rge69YVSEjtXQn
# DATA SCe1fAd1h2rA57F6PCa3EfYHfu63biGe037qxQoc9IrjpyN2FEoa+fzpCNGCHFoKG5GqARUdYqqCfAKQpflhkprNasrAuKgEaAay
# DATA SCZLGkt0YiFIGG41bVPf/tstjfXnbAhEKkGLBEQAsPKQP7dVq1dEy6gQ/FcXAkVGMXjBjr2T+ehwNqew4cPj3rRop/f+8MfvvV/L
# DATA Uq82MLHM8mICfpDYqqoe6vBKQSs5gk+ji7pzUwX/rBoWY9gkHArbSfxTz93ovJVyOpno5bDkf/iBs2zfYXzFf4daDMKYgd//o/N7
# DATA 2fqhw+MpyFw9yBMFA3oP0lygUkM/MxVn+JzBFPlZ4d80S7eJt1X4oFsSd7mdpo+Rkl0k7HDNUCx1gRgWQLLQF1c9gGNzSN6QHg6Z
# DATA zYer33P2W/Vn4+3m2lpz1Xtyq6kDAS8klBbPCAjppJWgB/urHahed1m8WOswvLWiF2mUCJ1OQSyeIn6jH5WA7nSbKXKdmibC86PT
# DATA rg5IQDwRkxbbTA89tUA+3JkWDIHby5Dk6MYZgUwP771EllQ3v1uXpBI0kTqOM9FHaF9W2/LbMN3lzzV0rZ5WOH+HJl2wP6XL9Atk
# DATA REpghFGnDfjNgeZ6duHfBqgEgM3RPCoyNCstit64WFYDOmqwbbWgZh64tzzCUT9/kbSDOabtcDxAN0Yo8p5clJaLI4jTicVw69HI
# DATA SPcFn74FRltnTcWmNEVwc+Kn+06NPkYflW9zF+NWBDNwfc1zasziFa6ZJS+XGmC1iUNXe4t7PNkDLySpz4Gx083E2a5hucRHAS4G
# DATA eRTq2s1gMwYAcMDTWIrZRj/kqdst6od6jiF0JmO1PoiwSnq/48IEWg884PouI0Xj3mRA3nGtb+6WMFMM4wt137GVx24Bhuw4paNm
# DATA naBUeIHw4VnVgn08p9AII3WZxgGWFDmzQKM3FYfRf3EAWEDyJ8TgZ9GGAFmXb0TmFuHHEGqIH14Uc3XCY+jPS/R6f+Wu9EYAd6Su
# DATA 4gMC1EOthu5Qykamx+iDoXOTyNzS2pGErmZO8QDSWd6QyH8GkUY1P2Evk/etk4mj2plkFH/h+ZPor4UPC6yerXCRyVlkGYF5Tpwx
# DATA ODpMuTwOMlqNmqIcTbqQhlI3vUTdfqQgqHQDBf2CLaxXyqLhkYdDdBBlY4glKcJmSYhmkkRbiZcC8NIUW5VHCNq9Zzs0JligdCVa
# DATA Zy1WaVp5/JF7lEiw7nY3fWTECj7L4hBhN+nEX5Lu/N7mrXQLyCU2yduQT5CGojhUgonWSK2EvYxPnUuZMOL8Hhi1mWyAZ8lo7G0v
# DATA Tw9LZutCcx3hia1jIk/GzwHvwajICWRGPABHT187IGOb6+A9pDUEEwJta7uaYMFssAfQV2C8WeZoqFyEadtXo8oazEp8DEyy2jEa
# DATA uKH3NV4s5IahIgybqB2om4jfO52NU92w6w7JMaNDigHomjgz7YgrrC5aT/IRZq7K2KCAP0g56/Y4oDm0Llok82a8tsidM8sqBT5c
# DATA YpPVhb3o2cVHbGszYi3YwHc3df7G/kDgUKahwjFcJg4t9jaTG+UutpORMAeMHxZ3LnH4HmcqwUTbe4cTOhUI2x541Brqr7vVTtx4
# DATA 6uVcNGKgX97i+SO0y2eDtbNsKTAwb+koEjy2dprKYvnKNdOOCeDn5S+NC4YQWRv+7jKL4xCscGl8Zzhf0+yi6NEG7dr+19ISP8IS
# DATA j510oULmKL2EV8/C2sItxW57vLPi3j/hntUDbgeTsMyG9Ne1FrjMsU9UzGOuzLHvilvYczGM7GGa7ZuLt7IxQdF4NaZc4bPFYW9U
# DATA yhI1z6wLVrgEP13R4Wt+2jjBdYKbAjcUNOkYKI21HO49bJScjicDZHMA19EE/SNiWNXwp4a3a/ZlyiPw71CMJ6iV65KuynEH3Wk+
# DATA 7J01HO/aBnjXNgHSNSUfqqaLaiidZxPuhPH1XuQaBT6k2hO23DOLoRx8WAf+szaY2BycEN+aNlOUBtQPNKBOSBIYTAJXrpj6s8yH
# DATA y9aGVxDdD/A1Y63XHXT9mMCfqImiEiJBaJMicLNF04KroEbLNugjXpbzweSiCYGoK2GaZYekY/F6cmf1u3flkI3gdpQaCJanIwO7
# DATA 8nhcMPRKAcoW1VDSOKqGXnH7JQltCDvhT5iianc9+Ant3AgkfloROlz7oIXRwz9mHIYsgHewIVdq1S+SkAGo6m3o8Z07tznmOGHD
# DATA Q3J9etg47Kkq1HC92hqq+HWHcoNhW9Hm573poIerUVsY96y2CXeV5+UicftTxbOO0sMZUx1MysN+EpSus3IkaqXC7mNO067dS3CK
# DATA 9HWat7t+6d/EHfIB0WwpwzQAbcrO1+poYNWps/0m7YRFNscdUphOUPquPE5OD9ttbzmcJEeyWfcQ+pPgGKUGUU87PF+SO2NHnIrC
# DATA yOeiCTgHiinuUyV4hELJtaKnEQYLzmMnvSnwUfDoJ/qB3B75gtljLdhZvpaqOFaTfEgoDge5gdhNL3G9OFLiAjRJvLHK4Er9UdtQ
# DATA B/OOBgH5Agbn+9pQOeKFCF0l3LhwVrkn8D4TuS7hs5LrpCuiAAZW4gsnZQbt43w4cQz+jsuQtf/o3nP5MmVHjd67lsYoMt3T0TcA
# DATA TQfEAAoHu+x6Nbib6gxaN2hw0QouAf/m1JbFDg4vVck0L3kPps4uscbRNoU3mCONlgp5Kyv/3kP0k0LqcHxocBwYWe/ocDQbkgOE
# DATA etlll13dPjxLQ9c2U9Rkfwmdd00Z9uC9v7OxvqcddncefLqzyJkXrCh3tRXFDRrxnG9t+79vz1vXDfqyLrgwZYDZrGdO+mviOjWP
# DATA cAWlfzI9h/nqbnxmi5+Bo10cogJQL8BO6UxbXMfXpfAVHapSuJ5W+mnUkn2FONdysB+OxtIHR4ShFy1saQABcYbIeFeUupaKYj2u
# DATA jHC+AR9KuUtdNUz4EE2ZovgUrFaLmd/alIXO3unaq1fxVtO+0lVualc2661UmD+knk0oX411cSV45V9fL+NKeAmNPFtVt8bSMTPU
# DATA wodixj0b2vLFQBHb0BvVgUjq1qsv73Dr99c4Cyet7Dz5vm73Etbk7AdDG4dWBzME2KnUt04W9XXAj+s2Acfy9mN/s/Z9JwsJse97
# DATA flTrRqz7fIw/Ldo81RuoYo9UTWTlXnjNSSyfyPLJjPSijPX7u7Jkvt3w08KGN4WUemkstquRZ+4JqpfKomBHtZRQdg9nQ6TMg0KD
# DATA 0zWUQIfKxcX4u0I4E4CIaXqVgyr1XuA83gTd5hf5WVGTHDLGMUqDcCPD7KnmRw11r4JENm7jNqAMfNgW6erqXoei+WdsforpCarR
# DATA ViJpZRhkviSnh8yW1ET0aH2jr+Gv5sbW9sbWXj0xv/Y2Hj3e+9w82Phsc3evKlFLOamkA+AZZmkBFbmniHLjW0PQdQaKXicqciko
# DATA gzICDqCOwpYsvG5QQ0hHTwzAnnx+EABZCTTbCvCO3wPElWoSJP4AVQPvIQ4AUaUtgooH4BooVnuvpHS9AHOIZGRaVT9xJdZKyTZt
# DATA Pk0v1abx2H4+GM+LbiSAJHrdkjgTqN6NlzKTg6pFjqxxtgdCV8jGy0xWwvjFXzqWZefVikBWsqBuARt0X7cTNE7HeuNZqd0p0w5e
# DATA sQ+tpxdk0BHhCXgSlvso0X5Z9I0zalDFBdKs54hGZ7rtIhU7Q3hNpFMg42iDCXQB9SQauAV0uBPYSbAaFwWiHGNxidMgkFLGGMh3
# DATA ThHrWKuPSCajGy3YWNg/7blK2VasETTAH/JxHJz96WtF/NrisEtOFT5eQmTucWN0u+gk0XVPbCBDnrO5t2XMkNZvpJVIoDH3aLbc
# DATA XqnXdve2xLa9iAOeoYDlHEN3atgU7Zy/TkQf7B/GtjwxhC4XnjPPZyGLNu0V6gRnNixSsjLOEUD62p+fTNiymfnrSWpXo2C9ijwU
# DATA liR3mNcRCwknWwYtREAuAjHK2+FChAr0L65qwlg6EIG3idGXMSg2PmCVyQWXljirrekCokR20b+VyEnTG4ZRkOWGLQXY9k0Qavj7
# DATA SDfLB1h5IVi04BG6vuyOK/lU4sg5OcwwXdmVEpnhey8pFsU5OJm8UDSlQeO+4/EriRdhXLROKmVq1W8Q7UPdFricN9gRnb4DrpnW
# DATA RbiD+YGKQow5G8xEIwbjrlPR7QY3WlkECWVjQs57YYKz1YUfNzRZjScKs1Wh8F1Vm7qt+x2BlGbxwoMRmjmCD6oaCFR2ZdPmxHrq
# DATA JGdUNpbpDHOS6eCatlnQUFGD0hHlm0YRqSxa0kF+AwG+VZ6WK91hkc1LJxHpl9yJMn0r3YRk7DR+KQQ+V2QKQJc42seKfeGQ/L54
# DATA x0ACkTjhxl5PTLpuiuBdojEMNHMOJJ9TN4YnXEMsRH6hbh+c6AH6rlJVukiJtliR9kaUaRFVlt7eTefCUHJPCOM1stf0CnTnjiHs
# DATA MHrvqDSWASUtbAnZ2Kqp0NoB4ltGt8M/Y2q56h3rUV4Lg1R5LY2DUvumP0gwcTR4AQFKqscNWlSBXPR8POgXaJ66iSbrqeL8hSK3
# DATA 03FhUypMi2apMuFbuODrZi+tfrhy32A+hMHTsZkua/R0jJweDBFUVAZsL82BjCIXNwRGdhIJD3Gf2n3CAQH51CCC1GIbmBmg1k8d
# DATA 6eLWdgTB6fa2aA4dKtUsEwrOgwHfDc6Rq0wzn1lMaBeeecEBihPJS2mFfBJqMq0LelaJjmGUGz7DExoODJZyKBUrVisJXWsZ2qvd
# DATA Y6+cj05WVm3wFbMEBSUcejn8tKckcL226/GgtAoQyGh561n7enfa6JZDqdnbaCJlQrDz3R2OyrrINg9mdFkW8OY2e2Uqezri/mq9
# DATA kcEuhp8sm+vSeKFoR8o1o9kSFooS8kM3tTdNdzztBQn5XoBDxTZF+bTs4uftHZmlKmAqpoolMiBz0uN/fflf0ZsNtuU3lPt3Yf7f
# DATA tdVbd1ff9vL/rt56586/5f/9Nv7nJ+XVv4vZ5fLzHoLCoYhm64Wk6ep783N2Mrxk3t568ng+zR8D3k5JGt/8UEkTRTR175l5DEnT
# DATA FSm4v763/nD74+7j9b1PtKRhVfbWdJ2as9FVkkdvOH5GvpbgUqfr0Mlmb3GmWZlw9tH61uZHG7t7NiMtOPTiKzA1P1ynp3fpEcY+
# DATA 6hy1d++E+WwhJYuoHc3Tm1sfm2/Ue/eF/vDunUjnTKkHG49xGt5d2d1TPepurT9Ch9emSYFEBH/lj7af7GytP4wUaIj8gVwYpf5I
# DATA VeS+ubNxf2Pz8Z4pYGs66B1+MZ9wJdsPH3R39558CGbC9L1r/TFuMtxA778H/02GvdGz9vV8dP399wDwHzGDinzWvo6QnOopBsO9
# DATA z7Ee792kn+9N9BO4HVhP4PduTt5/7yZWD5Ecmw82tvY2P9rc2KEwocPxyWQAHA2h1DSOGsKo3Xnn4ukP1Nb4ZOOzSNkjxOC/e4fK
# DATA 7G1/b2OrtNTtW1Rq47O9ja3dze2tXbQUNaFXGNlzWBT47w/pn+L5M/x39mLGj1EuTJsvuPxpfqCO6uBIMfv0Qu3+w2FPXZF31WTT
# DATA jdJeLo2uuNChZN0QttGHbFwI11gN1cjaO9Ob9MGTxw8378NG/KPd7a3u9zY+d+wicWBGF5SR+w4zQQiwrah1UChUCK/x4GwWuMsw
# DATA MGYU7tULc1sC/7ErACBZaKxJpDmW52HkD3LxdCc/nGNYCK1TxOMlmMfNre+vP9x8gLOornZIWfEbPT1I4jz0Ug8zw2YLzpxcKwB1
# DATA wRin6tfau6jPSJ8+xfAwfFHRsSdbu+sfbXTXd3c39pAEp5mDpS4JvUyPB7eKOKQ63FkJ4/aaRlfVAB8GZB1QPt72gckgvD0GlLje
# DATA +IHGSjR/dpt40L/7NuIl9qazKIwavIBJOKfQnGYzvaCIwOlMANs10+jHXjdqH7QUq/3xZDr6cW/+4sej+fDHil7sr6lu/Xg4meEf
# DATA mSr0tNm8kX3AvcJsn5vhleCIe+FCz2cmXLGYHx0NXqjte5pDghq+0FsilF1hRSMYtd3+GCXtS+87Z1l5772f3Hr79hJH4MH2o/XN
# DATA rVgiMEPMsMbmFPJiT3B91GrRYR/0Rz31U5/9XnE4GKjfPFFlkJGXOaG6e/KMSkxGzn1Nw9VANRX4nmpLSNZ0d+1Cv8FdolidNEqU
# DATA h9jBZENZS7p1ipVmmmXZZSc+SqNBlxngYDtOaW8gwYLe5HDvMzU11U47Hk+X2NcESmG39f/fEy7AdDxTwtJMkU14AbbUGYm/8Gxw
# DATA oKayQEUE6KNf3FldXcCycYJ2P3/0cHPre64nbTwfQnXuggWNyUVZ37qvxOvtHbfR2rggh1O45iNGJ5kmypuMuhFWZnqoyuCwzGx9
# DATA urOJnl0lQ7Dz1hbzJvxsC/TGef3ZxM5sbe911Ycb91U/Pr90R9AD4eqpJJbuoarvycP1HbzulGaD6JJhhigKhl5g27GkLZL2WM1s
# DATA cLjN0eZo1RvyiHeyINO1PctxbWf3pPdFbnNw2JQhCNH39ttOt+2f5ccKKZptNSBr2CiOVTRlBxybQ7eHNG7oROmUopmoS5Ni0w3Q
# DATA b8+7cFrqL4QTKwxr7rBDxyB1zO1q44nnrNHUVfWme9RvU4uBgtoOJOJ8Xpb5gxuJpP8wxye0plX0o1JnDVY3ygUtg+vcSan06KqM
# DATA rrO7Qp4A3gB+LpXygyPcjygTetubHc1oxuCmaKeF2Evw+sPNrXVFguBlzPzYFTlYsLlMZENRslveO4kgfpugTCqxZE4UDbotiJd9
# DATA 5EZc2ueLsp34dA31Ow83H23uhflNuLdlGU56R7N8unB0sTwo6EZv+zwYjeveEOTvEwiu6Y4IFLyGrZqvzC/6yPw031QIVzj++5+s
# DATA b3288SBMrVISNeyQmJa3iU26dscCr4WBa0YYaLkhqa5BWNgk4xu6+rivVNMPIs5684b3kdgtDbJ9ohi7v9bygG91thTbBlwAsXJD
# DATA d2KRyJVUIUoFsaWY6FoZ8awVLVeUpMqSelxGmKIltp27dAByQHOYyZCTxBtkfxX5pkS72eLYqRL6fDlj5cLtEdoY5RF251u8ibBT
# DATA OmcB34xycV4T0LJpnXwtpt6b9M6gDHArgngTKn8n8jjQ5Vcn7FrmXk+Ujet8tLm7u7n1cXi7d7rLQGtt3W9f1WgRX55OKeOCi74z
# DATA zY8GANmd6mZB6we/AxaHDUmYDfrW6Fm4gJuEgdKu4guE2OGnwP8WcDmtCXDm5IH6V2ZFUMWnvSEmh4Y2EIWdu2VyNzB+E2C4EGJ7
# DATA r5iR62mNv+dzmebPe8M0q0ACttU0AcayjlXdH+NrwgbGYDevWNNN6qS47RsYOvA3HguPogvd99v2MuROpjX4kFCH6bM30JdpD7xl
# DATA oGKj+5KK7ri6evdsNOu9iGqpFR9W03h5hXWkjxHNGCrGeqcZI1w4R3jZsykFLxa6yGgAFZeoJkmzjzma8FTkMxauroGVpjg8zk96
# DATA 2ju9IOUv7iYotK/fd/zwSfetd7CWmiktQo1PCzZX7HMfOiUjgaICD9tR7sM71O07tsordiliMFL1491aNePCAIV99CZbPeG5HvQx
# DATA Xg4MehRFYAIYEN8RQp9x/gOuFbaxD5V1XIWzNf5JJasui8XML6shjbWn1bVem2DE8vI18dMmqaEN0Lh+Dpv9pPdicDI/KUuxIvOp
# DATA eKlUeMK5JmO20xWCHrNmpnNtFdyQat6s3r67mnWy7ArERkaMM3okzh4tUxVuO0MKmE0Ar2/rfUoB7nqjWgv6ZXqIHzgR7cM+YgTC
# DATA dgvztDjxUYSQFI2QIvuaCxSpR6geNg+V/AVNQSzkSDfK4xPD58bsRkmfvlhdRQW37gfvEv7pE+9sAQbQ5SdIo0Gen5N+/+LC6Y4W
# DATA 7HGUwuaFBuxsWZmequ4qwnN/45Pthw82droA57rx2Z7XE5o5iFipefPqKoVTTOpBvdDmLdqKMKl3Vu/EX0Wpx3naOxjPZ8Ymj79u
# DATA igYumgNM3ZSjSwRv06U0nTsb/8MTdbl8oCTVjzd2rfjoIP4UvDs9IAjwowPAbjSHorxsQmidNEP2ib6PjDyzK25breQka4KtE27S
# DATA zXSp0YC4rdbt4cNNMCKGhnxDQTtEEEoNRZ6srzOgnisS1jJUTRM18iCs4A/ZheRC3m2CBD11njtWHYYejMSM0H4Z+ELAhLX0EbDS
# DATA ujgidXRb0SiaVE09+ZP5eMaOwZkhDcGhsdH2uUBzrKBLDLYsSaymUplJGAV7xVhTF5MN1wOfDYJ6rog/z0+qKqz+/gpy3M7GFtAF
# DATA KcbF9g4tH/pxmXlXc6GWaKb11/QY5D+2T/MyS5nK2yYGGINr0oTDlWki5qvvbW1/ukWUVUtWbufFfiv2dfUds/WM6fRsdCgVYULX
# DATA 1Y7oupbTUXxr6u9Ac4GKJBhSTOEQ1W9XKW1ksDCJ7IHS5hLa7E935GCdCJqNz+4//MbV3Kz6gcibEmU3K39p2Hgh8V8dDefFsQtU
# DATA VbVdXAuEp1v2VVFm7QIdNC8H0YK+4/bBu70mIhjY7yMfFYobddHVos0JLoCidQHUiPMtFrnaUT215EW7ltaBwLfSTGe7yoIbLPdD
# DATA fXAyOOSplZ0p2QVw+sbT3vQsIeundA4V7o847Q0A/gUP0yb8545iJMf5Cza00LqY2ur+jERUwRVavOWP8gKVI6+dZleif2HS7Xhg
# DATA fuxrJhOCYhTTw65DB9ShLGbdEtJgKVtTvgpoABNfarPE2MqwA6ac2Qn8ImpIcCb8zZk2DUxjpUlTdIxnL64CVScN7pEmlzOHqtIo
# DATA KDotyCcPj8vzyRs7yDQ/VHdIgfA/G89QP0expQAHywkEuSF1KxTJAfl9y71RTSHufYIklws0J+NJLfM2vC7rxko5LMmx1yxBxpwV
# DATA pPpLD0wp/6PvvlEOCInrBzkznQKN9VPB2zDfuvjlZxLikYVD53pbUZ9AeIkCc2kpqXCjjYH5RSMu6KDIwiV+Pwk9zFulHmdx4W5v
# DATA ZyM0jfpnCpD8cdjJTRoJLlB8CGSvolJosVJfDsenOiK4iKFwyHQEs8HzXLMB/bs7G9cYzRRiyNTeq2VlE1jtfoSL+TpeWWUWoDjM
# DATA ih0YrqhJmZLaiOK6GXVW/r0+yvp7lrhwF4C5Ov5lOcjLEvarEuOigDv2AiAaRL9alS6PV9yEljq+1Xa6Ulq6P3iWF0CpOSqmWRz3
# DATA br19t1Ze/zfhWBEF2HkNZ4vY/y7hgFGytm/QKeOauzzoA6EfDEZjPIKOT4T8Qv3MWgs9ZpdxcSg/hzYtr9vzys+I4ZqPF/fxgBEC
# DATA pHPJibrvAlDj3bqtKVvsIMzrgzW2lsr3/ToTZI9Ocz4BH7YaNrz4IzuzDdIZL/EdKbzMBK19w4u/nCtPSUe/dU+eNzn6gP0gfqDl
# DATA POFweA+oqxX9VZPxz1E1QanYdAmnB5aQPZJtLnFa3cbiUZbJ/hl9DYLcuAob48UuAU0d3/YYXoknrjumS+m7F8YgZq6iCbFXVa+4
# DATA b6Q34O7G3pl+165oFf1iMCKtLGu1UDGLai1rs4PX6m4T2u6uZke1j7HxDidnd+AjEBTBby4yxH3b8WWshf4nQdCP0TZiQZ6IDs6a
# DATA +yhiGKICrNy1cx8MwdjKnA8iNrPSNnA1vPF+svFZOFAst1RgCEUM7FnVp9Vis3w0GCVOh0MjW8zAFrHXY3WVnccSlzJqyp4v4bQI
# DATA DCcHN97JcHwGkGoxDaR9q+4yJnrWkYAxv9EUg2EjG7jxfE2nH3MVSVIXSlUEPk4bSH68yJIwWsVzDc4hvSPWh1uW/r6sdRGGmgYB
# DATA L4/zKUJFsi9JCcR3nO18+GT389BnxLnVS9lWAiFVCdURHV1shqQ2YjSL5E3lWPST4vnhdBa8pccYJq1kFtf1m149VDvjw4eQjGZt
# DATA GQ1dgKzlXC2WSeGi5kX83vowWKxqHPbLLNLV88R0VV8QOL02zI8gCnLw7HjmMtrirGgCJVa05sRJNKUY7PxFmsUz3BOu1uCAtcAE
# DATA c9C8/+DhQ86yMS/yLsIdCHyfo/mIcUjMluIqCN1SbZDe7JbaVhYCUnXSfFWWSNN2SBdt9qbPsEegjeO+HXYRsNL8AueP7kQ8WPB6
# DATA rt533FYAKQYi79tOJaF+FOYe74fwR1frevVbWhN4jX91I0pU3WLNqQAFY1bpwwvKv1l3qnFL4Rtd7BamqFstTaDOAOl9MT61arSo
# DATA 1tCHBSC01+QL2P181yQLQJpmfm0/3tre233y+PFFxRrSweDDUztEd1fQ/Ck+ap5YEwomfyAHSVCwFDN1OGCmHO21fm93omYupryn
# DATA FhZvYprhuG/GBqhX1vc2t7dI17Ir8mIvfcgiZ2Th4So9PQtPUHQ063vbjzbvd7UxWfHb7pOt9e+vbz4Ed3LpE/StHLdlj1xw7GjZ
# DATA STGDfwZHT24YKCZ+d0sMR+YoelXKY8ZOwXzOwkrd0nKv8SdrPpqrDWmtOo7hqi48RgZqqpRBoy0LhcrYMVsJWezV9hOZt3jmpFHA
# DATA O41sT7qm3aKb/jp1tbnc+8SQDMJSQfg+IV66hk/jwkKEQoAuRBEUydRgK9O9vJmk1FqRwt9GKIXrnENvdHttUQn6UtJzEPv9ygs2
# DATA LOjS1nuE3y8Zwv3h+v3vPXmMOK1VIemUOykQ1uMqgDFgRoKlTpE78DxD5yvxbWCJjqoGpr1Tfc0uuSM4twOL0+O5jVTd/MOMCyJT
# DATA tU2xYtIwWOenw1xJWs4G6k0Pj8Eu0CrTP3AB1VeJ9FOhkXgDOgXbQaNCqDNi3betS2AUo0ClwJd621GsIdxxZTgl1RAZ7rWWD7Hj
# DATA dLUvL+qhOkJPCE5ZJ8h0XItqB7j0YvUAF8yy5TUEdGJTKcnYnWVPgXNJpjAGfxvKwiWHI1o6iyQoMRvWowUQNSBPN5K73mlIPlFs
# DATA sUoenphFUheTL1epGjYh+IOnwrOxDTHNBYVXTsGtJncOu+Ai9WQ2/iJXIuR42K8no/yUEU/rzKIkcodehxhpW7H5FUq6ToHdomlH
# DATA zBMswgIo9/PnMKfiG/flUrdSmmPUh32+u7fxSMiAens4TajNUhPoZeAChFMk3Bq8aHquBqP9V1fdyJ6ylRRqnPiWNgEr0ZIuDTZa
# DATA a0NEW8mapqOtSnpWD4QvScxaEUqmKXELt0z4Oe39VvI6R+ki832HNH/S+4ycZRwemp6enlIIG2xCRbbiOxUKqBeXi2NmhujNL+4L
# DATA 9TcfIZaXOGkPiA1yt0OWjGGfp03JU/mp+hsOnDOFUGb3DcygV6teFD7bKR1ueIB/XMgYLLObkDdrN14P+fBGcmvRDJovpLVd++s5
# DATA KydhCMm5MwrsRDLR0WA0KI7L6JmjB+UbhPCYzQ9g8/vSF+4cmcvpWVDEcQ7EEjHKIDKBLUNRgqaj2keXoiLfpt3Po8mcXA30SncE
# DATA 1SSqhkhIMaeepHJ1PTW+/nG5DrQhx+CpeIMzVNG4Ue1xFXWa9SwS+Uw3IpfRyOhFXuS63X9BesyiiGbTWbSVqJofqhMyQl+50j0r
# DATA VZJcPDT/6RdXtgByBfWS4/j6YjeRM5eOMdViglUX9MlI4pacvDmZfAmzHXbWE1IRhzO0YlHRLC67i8F2NFy+3AUxyT28RMek6SUF
# DATA +jiyny/hwyp06on5QYsQEfmjswWLt4RAj8VKLxG0yEvfIri4aTUad+UB3lkqKdFTUz1uXedlbhx7O+tbu+v392y0koZDjxnE7aUG
# DATA pdLS25N7deCKSPW5DN9wN+bKZYTRyKeC7VgR0XKWhVwvfzFRoixGSIp9EGRPdxadwd/p4gnnRlfymuvSXUY9sugicjifog6r/Voy
# DATA FNuJnmvuBG06fK/Ov+3yZ9owCUmqoLzxJ8FMDvHpDK6huvvmPmnPu83IM8TNYucd3+DMtHUHFqr9aV5dUZeSfAqis1IliFTpkuTu
# DATA cMSAS6gIuK6+mXsj2RgFaylxEnrg6eAZBoO5R8v9dMU1iofjolqy6k1/ydu+PWPPckeO08sLs045uHgionYQcyPikcrbULyPV+in
# DATA FRvdVuqJfwB8UTp+TOC+4Y2SP/B2dfnY7baMXK+xq7bRiIyL8m1EGBU99VH3SsXRwFRP7Zs63Y17iU4KClQPz0MFLapHjwyOGedd
# DATA brcFEy+WqELDc5mhRAYgSSB2cDmuwraZ+9vf39j5HELKP3q4eX8vzarolhnu4uMVDitcyXBxyNZZQrLMaTd9wvRL/PFCalk54G+T
# DATA N3KBa4bhuKmay7nYUuizEd60OIugjgKzskTlEWVthC3N6s+sVPiRxjqcX78l3QO+rkkLob8UfOk75zsIK400+4ztXavfSdJn+Sif
# DATA 4pZUH+pz4ul9jKdiywhsxndxgTByoW/J6pI8G/SGFG2tT6vjhsMPy+PQjEtGPOrrMnHORudwmVBn3cE3FOvlqGl0jMXlw7vI/GEY
# DATA BEMGgMtVLHDraDDFIJMRpGfiEr6/hLbzY9HyBMfeovhfWnRFCbAB18aw6Wrv68BBxgvdouaWDd2KhY+8Jgx2CGD8PtkEnciSa+Ru
# DATA q3OXZEsONNDmOQsO0pOY3yAwivVbhixWVBULCVuuR46huaxjzthRqad/Bco409t6CLSXve4IYuHCy8QBVPkYAihbPn0e8+V14fy0
# DATA zsBnqq5tcaVkMlhJmYUVihBdZgbwZl6A3cZ0DnRsJKOCAYHj50VgHzGOiDXkzbEDn+HwM8O5JMvgZK2MzyFuUD5WRzudKqI5PsH4
# DATA EIw51+AA4qImTZCVqB4QPQ4KR67K0CZIthdxhdedsGox84i8AKhr5sYdDQgwqCNL66MADmhj14DU2TVzHHYcg5s9G1aVE3Ex58uY
# DATA Lb2s6tqGfwfaazUrMcW1E4JO023jXLg2+O1LBqZQlVQhCVP0fGIpeZVvl3tGBbYhwluEHgtRzrmJrAh7td8qySJl7v86AOp5zuqf
# DATA ZYxVplP6O/+yIiY5Sr2XIBmEsBFQDHP3ioZzSXJheucGzLg0QRQSzzuSTIgi/Kxz4cd6yA115Q203Ca6lNoxwgdi14zIKOIq1HKx
# DATA efnOk7Yusn9JyqIpgregHD53GigLfdvvuC5t9eW+MpF+FcJD3f/cvHHC/0o7ULlVYvd8eMYoTs5kXGWqK0CjCLl7PDgkN+JBX304
# DATA OBrkUzTliJ+MJqW7X1u8SSx2J0im8ERU126HfDyziswiH2q9fm1Jfu/RG+L/nIqxSUOs8UgJ3sywzLZgmfiVfuPc3HWPotBal4bX
# DATA kuCTDsaWbkdgbNnY/i9ykCB8XJ/A/h/hsJVeAL4M67sJsZIoTAnifnZZVMpZb6ruPBgADv2+mQR4GczKqKCB1C/tgIQ3wk9MT3zP
# DATA VwvBdeeOOwCG8LC4dec8+hsSBYgBCxXhpUzjz/Lm9NlwfFBLb6RZdlEH5L/2sHdy0O9hsZafAa6uc7nQEGK6Wh9DZZSzYix056lw
# DATA l3IiXFtmG9tY15aWbeOB0Rzz2NKwgh4ZLAP6dNRxizfGRVnr7LAlfTMcUuq4/ZgZKvH9WUZ5F/X9cQwVRo9zLeIjsmzwudSGX9bR
# DATA setYMMWjIAuklK+YLvZTIUdGuQ+SwJRvQlFxLOJ5VyaelW0+R/qKjMnKXXqmpNilsRQxZXh4WaOCdaNa7NrWSu9nUWj28OtyP4RI
# DATA 8aVvVh9vbG3srAuD8jd6ubrq/cPa+UWPqFTmRVZwURE3IhvVENNLelDoyjBM51LxFemyVx/wPSq9aWbOpbKqXNxDqgrSx3gSdB9v
# DATA bD1w0XWtvaNESr6Maic0bUQ2LI5vSa8Jrmmpcdr9HSGFbLAmQajcJh9zVaR58TxHnPGawtpkCHxbPwN/WmpRD+y1rOFMj/pdb12i
# DATA vvx8cabGF/vp2Igl2YS/SO5ruVp6zP71weux095CedPGay3LwnjTWEtk3euD8d53Dn01X6PvX1Nt4KoMvGl0rh7epJU4LmOdDpez
# DATA Q5ZKBYSeDlgbagiVCPvczT+q5MUpuko9w7+b69Nnc5jsx/imJmCl2+kmMfDkYD7qKzaeKPLXGyZAZDW7KJAwjuezBOcNNF+QgQH6
# DATA XDRNImSoGRDNuz1urJY2GhKZDTSX7cdGkVD2BUmblWUEEouahJ6aGaNmrfyOZq8xJbfP5frDEhCwl0OaMBImZmrjVLcGc3SFz3jb
# DATA LN1BTZ4bYhNpPowQbPwd/gNfFrhhsmh6cXjdhI4H558OcKgUQGcL/Iw7Hrjt4Esn+6Z1CFBvYuzFL6PFUP2bleSVljkeNsXT2nlV
# DATA Y/mTuepMkYjdiUQxOpV1s/fNVoBeePs0mCdH5HQnoO7MVr10EvhNVJka2vkXz7Ods+Xmy58c/r5np7CfzEfqbgYzCVsGqp4XiqqW
# DATA zIljM4nOiTae4A9rvJBboGpWJtOBOhICmpmaXgabOQtYx+oiQ1cEOSTowHmKJZip4N9w6Q/7o+RiuOe2AYmgmKnr/DTo0Joi+ea4
# DATA mvQ2oIyzKV1EggBzUjsrcTurUwWkDYCLK+ITdbuo6up2YTW6XfZTgK4p+XZWQ56jJuwPfn//A+6E+0hrKZuTszfdxqr63907d/Bf
# DATA 9T/n31tra7fv3H5HP6Pna2vvvPP2HySr38YEzAGlQjX/B/86/+dnjDu/Tmqu6621+nUUWa639s+vD/rXW9dRQJwpOqOO3PX6dcyt
# DATA oR6//NtXP3n1Fy9/+erPXv7i5a9e/dmrn776ycsvk5e/TF7+Tv3121d/qp6pJy+/hr9efvXyt+pjIThBFf+nev3PL/9BFf5JyVf1
# DATA RP37F6qF37z6a1Xk5a/hlWpUFVVV/gpaU//3K/X0169+prrxU/Xv36gPqUZV/Lev/kq9/PnLXzZV86gKu946v64zv6hOvHetP0bA
# DATA CUzV8f7Tp6P34I9kqCS19tOn1/OR+s/77x3nvf77753ksx7mVSryGbxELRy+xzdw+OHx80F+CgBM6k+tiYPHp4P+7LjdV9LpYd7A
# DATA H3Vtc2gUSmjM22u2ruPZbNIAPvEcPr1PtTR2IdvaYHbWeDweDg7PvAZYmGsU08PkaVrkw6On6b2Eptx/ODsb5t6zwckz5wk65bXu
# DATA JeODH6rl51cjxfyg8EGvyBuqL+IRwL80SFyzT8PZEZvA6/968nxQzFF6nuUH4/EXCSbZUdLys2O42xwrhnQ8HvYLZKmzYyVh9xR7
# DATA TYoTEMDpUgJ5shPQq6vnir2dJHmvAEPIbAzMtZnszub9M/x2/P+x97ZLjhzXteirlEOW2K0BMEDhu3tmeIZfEo9JiuZQYjhE/igA
# DATA hUZpABRYBXQPNJ4ISrKte0KOqxO+EVdxHXGP4/y4/ylZPOahJCrCfoHuV/CT3L32zszKKnw0uqe7Z4aTEskGClVZ+bEz98qdmWsl
# DATA g2gKgifFWUvAENB8AupJzjWb+r33ETMHTBpin4r3t95fL6Jw7h3HY4KQd27LTXd4Z1ASjlGMqC8lo+wO8f12kJK9pLdxvZIeH+E3
# DATA xqa4d0LJ36aLtx5NxvxWOyVupXQUhvN16aEJKv00veBjvKKoH5OmAFn/yi0/wR2YIITJvTu35Ub6wD0B3QQihWwiHEzC4/ZQwalT
# DATA ZxlTkpynh9HMzs234AZx0wP6Aa2j7ODO7UB6G95qPd/DBCVXnGwREcnkW4XSmAbHhHWioDwOelIt7wJ/0eXoKFDGhzdsSO8Hx2GC
# DATA fsxpWXelZD9RmJr7HswCdGBPXS/eDhM0934AezyJk4fcNnzrbcqPqlQUWCDmAI/q+rmjBKWyqphhVQlPyMhUu/fhKKAmnAFbm6Nz
# DATA ZOL0mTDftELJ1+7dmdFtoYdnqXssvVFwTB/iY0SJoVc44g4AAUr+Ga3BcBWWGlc8epam37zxjhA99bY5utgyXqDp8LAOeOmuS2+d
# DATA 3bsziI6zfMvQkBYto7eYzwsdJt8UrxFY1a/phTR/BrOvquhCKliIjKcD6tW59HZptNuUV9i51PaaalcXpNL9ez9IvFlEGVvMqJJo
# DATA aBkuqFLieIzq9lHdrwfj/oIXPofjmGcRYSA7yT0e7b1BEpxgxMEOQtQwtZcxDm8Qh9KUg3AOXkSaiRAGXqBvUcaxwswUOUyZ1I8J
# DATA 6kcIpkutX8T+THlvw+Du3RnSlACWOMv3KLIuuyoQPZbZBtLNFK8oPbrxnm77XFYy+TQ8c59H9u8Ek9khcP9x0F8iQ96//5t3ofxL
# DATA q+lc38aghP6kfDk5/ey1zts7b3+etxezvISTv2IffzkXf76Hf4Ec/BX7953c+8W8+404d7FIu/jGoT8/PYgH/PN9J430cRpqD3pf
# DATA u00JC9Ib2btr/2kXGbgmyIoZD9VRSyo7mRWHZ1QTqSroRwk7Xw4EFiqCq4chjXbBKYflxmGQsGjAhJw2Wda4xA6YChFNwoHXW0Tj
# DATA OUqA8TGVIlNOf5jiEUZbOn+6BHhD5tH7Gg+kRUAgcCCejpcV7+25xnB9qJPD46PiyG1xxDpbHtdQIBjAw3CYkrOIRikzLEBfT1Nm
# DATA TPIehOFD71OyFWwL04sUo3A845gXMukFwyFaCYAkGIbzpSnh38SLJPPRqmiEdFIvWUwN1OxhW1WYVLw3laQRqhTlWMyAVoAztRXC
# DATA xlPGMHQDxBpigCQaHlLcE4yX86jP6IbKFiZz7BU4oiIE2MehN9Ehrf4o7D/k0CkvEXH4NJeZ//zs/0lVWREt5v1FaT+eUTqMJ602
# DATA q3ivo/09Xt9nbg0q2BIlV2nhCWT1GK8IJ9RSQ50oR26prwcRjUXjsMQ4EHopAMpSt9Ms59Qn5tzY9AzdYWrE4yMIyrBm996IT6YC
# DATA 81CRsoetTxaDvXGFrImdyi0pQDhllXo5Rrh+KIY+ilNpWuxeTBjiPwzDWdapg34f2H8cozP0+3z9CAlF4GIExRNXJnkPpJNWvPdi
# DATA vm/BrUa3hwk3GerS9CgkOkOGR6EeJMh83sVoE82lCJS03V2oxhZk3GzmqrfqXhk+IrCIIp5QYqYqhjx5yTXk25RjswEqBY0I9v0N
# DATA ZIDxcJCFWiiJ9AnWQYAsVrzXMPjIHgY0SQK/GNLYosyV3oOTYvybmJRC+5ee5uzmbHaa4ewIk28M7F8G618B1M+DJsL7333cix8R
# DATA fPkphHJ6bKVluvIEDz0mxBOPx+VeSHPhKE4O0gklPXqCdB9PgoSs4aB6iJWSowShn4PjINkrl2fBLEz2D/vxmB6RS4TL9g8xfh3U
# DATA 2rNHt2uVVtOTX5DW/iH2s9OQf1I+SYLZQY8s8GGZyjZ4EjyWZKIpdZBofggVgfICm1QJ64XleDikAh1UfD+cPAkORkjnMd8zgOoI
# DATA d5IyGX//4ZT67oE/e/REjKQUTWeLeUn2gZXwBHzNY86iepe+syJ/Hw+ilNzwkn7mVw/H4aND8hZH0zJvHTzohxC3PvwJ9c5ouCyr
# DATA /qUv0/yUQAv86kGjMXt0OBNwcEA1QWOmV6vU8PdQWuCgNnvkpTSlGXhW/a1UNAaP6Txf01RefVm1ZhIMokWqfpYvJcqBtEf5RPLU
# DATA alYPaSqVUjqzmFW6DwvVeIAJjKqTiuliunayK4+tbNIwNU1l59WKOaikfswIFbvG03BwF4vXnzxeKSgX305ATEwlcUAtA68yeBzP
# DATA gj7NBg8qzaYujZoDknEMCSCkZcKDETyQejR/kY2icE1MpHBRG0zx3sWEusUyf/UxdW1YzEG90Kh8F9m+/KxtmZrmieSDxuu9H/MU
# DATA id049cpP9q2LaMr4k/0VG+aZ9EGtWv12zuhaZHQbrAuv39+9H2emC8uttC3D1cZW14Uo5L9kXZT8q+z61DUPVVb5sxhxeXUQoW5X
# DATA TkcJfTmoPsklR1j9k8c6c9UnpkKsWqh1qpQ2GVv00/CAkRO5qSc8PzL9+yiJBodHNAxV6lyyXDepVuXuChfJPLNpMOBk2kil2P/t
# DATA VBuU6hD6DtT+j7e2kS5dreI3dapSgZSv8Ii8+GM74Xa1ah6pepUGPfJkVCuN/NKoXpqpIbw8j2f0+Kgmo5+8DvMrwGRJqAR9aPi7
# DATA yWzPrzTw6lKr0jw+KTUr+LJPI3q1oXKq6mT/cExIiEwCYVdkQH6lIYE1PErlSrXepEcPJ8EjVYZaqz86VJnqxdQ/J1TQOmfa3y1z
# DATA NRlOS3XKms8Vj6zVOudkjfLiN1Gd+Xfzm+vyZnqJp2qdUqwXE8w/yT3jCSpYF63V7o+eRJOjUnp8ZKyGNdcOrf6qDCRYzOMnMicu
# DATA 8X4F8eiqq0CYruZXyZBLmDDt4Umv7LUwppuMiJOyUzrXVouOi8Pl5PvnJ2E4ZUuuVZoFU65Vm2ZYMdW2znKfVDh6IXXZlrpsSF36
# DATA q3Wpa82vkkGs9UM0l8gXiMcFRg/4j3Q8X7lW/vuEwyHn1kKxn256uxeI51JR/buAwJ8UoceBQSqHhW75pIJo0GPQNPCNw+hRODj8
# DATA aZljMFTuQ3TKcg2tfAhtD6ppVPSGIdoMCygnpywu6DFSwZNPKgRpYj04lkWdsIW2y4969B+z9w1j72IyTQ9qw8SjfzeNb9xBOX2v
# DATA QsiBXsNl5SFWw5qsSRtN6ghy9zA6WiShAZLZ1X7A0VArnUrHT7L+iVJVOvxaNZU43xY6hedr0kcrCvAXqqZZzcya715v0+phHpDy
# DATA Wdi5M9mVSsP3yvDXtHPJL/JoMMzfRVWHlnu8Q1sm4YxmhXv1Etk5NcpetUQtS8NGlqMnlX6QDB5bnsXyOi129UUrTBfJEIfFz8EX
# DATA 2+GovNebHWD2X+6PovFgtZh8SwXh81JlsqBJ6WMbIPAVSgi/28bTlTo8wfZ+Gw101/ap9fC5SYNsg/6t078tQKtCO7F95hqAY3b5
# DATA 7rIBqBsHg0QKo6GU+WA6H0md7PnTfU+XZVNL+Kuo7UnFxE2Ltk7DABULg4S5xVNoQCrQOH64Vnh9fECKiFVaTq7dQd/mq57t/NpV
# DATA XKfyRPNdbJQqU404enjJ9RKWz3lSQWzBoD3/Ou0Sb+LFnFWIqH1LReDbBXqgv7YHclqyqfBxbrASuGeP856yuS02oErG/qOxbkZp
# DATA 9YW6DEcnIz6WidHqgCZlPIrqHB1QUeZLU0b2hBXZ/p7D2JWmRs2q+/kyrOhY5Bqk3bBLVz3EXWVewFFvyeKY4+jxDnCjMEehkYPm
# DATA TVE/fGxXSXE+pruj7h7idyvSKDS9PLJAlMl6dQc3Ic96AaYbNB/cwUhytuGZbz6+AdOtdgjbp+THa6+6G0DL59KbWY5Z/ZSSc58e
# DATA PS7EDaiDBEfF6IhA2y22aRrIl0lkkreZTmt1Urmha/aCArbVPWnFtxZwQXEIF0CgkvRkUohHDmrWPKvW4JFSukJW0cXgzSBIR2G+
# DATA gn88igaDcPpJrgP9hQgRBtP5E+puj00c7BFDd3tuhPlB9r7GOV3frsrOpo5dCLsF0+UJwtBPsDYirTwMJtF4efA6QayY/HLp41fe
# DATA iXp6D/278TT++JXShP5wuvk+T3U5ID8cjVOrmvzd7VHFUh4XolLFoFUBr+t3ernZLXdhNYk6r7se5r0j59hXE58sxbrt7teBzh0A
# DATA YNHkO1kurd5n2UAT/lXdkAtr8Exlt/gkjdhZtLowE91gDpVZNB6Xk/jkfJStMPU8nJlW18NoI/sJg7jp/w01QM8RwuP0ir3gCf+k
# DATA G46GyHEwSwmVqA/2BNq2QHbM81FpPpBpGdfFAXKT86M7GeN8G9Z6UqEchI95JJcB/KB2u1xj32jFiCzQIJghXsxnizmfbChWlsyp
# DATA eLd/Gcs2a9AsjrkF8zh5rN3uOiwrFq0HOmPQT/7LJBxEwZ4F0Vo0rO0/3hh0sCMN9RbGXhVVyPcWhUlWvRMbi5zGwHRXqsm2GZ6f
# DATA bpx/FjplHTNXuyrz80kTdGnyWM1zowuBMQ1WN+fHfvn6KWQdiw35GeKO1bICGDZPy/2hjjE2LZSiH7xnz6Vs8/QL8FnD2FW7aNTZ
# DATA LrgOSxrlbswPh2Uk9MJevZs1Tm5C4UuYTk018+5h99LvXFweRNbMf3ggJ1My5Z7xkmZaTsLBoh8OypOYm0W+Uu9YtybGiX+39N0D
# DATA 2fRBH4Ih+k0wjSZZyCjz84e8KBKt+UVnQ0756L4o3bCkF6OKAQ/Bx9yaCn5YIV9ZqbNGBUYBam7Yo/npQzPbKN705EluxVDv2sIO
# DATA QfrjPZqMp7z2iX15B7dvn5ycVE7qlTg5uu1Xq9XbaoMXNhC9Fj/CjVWv6rUa9A8v+8LiPdkASN/5oicDWfY94edqPj4PyQXxnql6
# DATA tT5odLHx8d4dpj3h3ULv1lperTuq+8ed7/uN41p1RP/tfL/W+mnu4aE/rA/r8jCymF8VTclDhk9fyA5N5GkyzyWIx2p/G9+YbcYi
# DATA w+0t8Qvvm8t216nNT+aqveh8kO3oMXsAwgGvhS/NBjyrSrpVr9FoevVuw/Ob1XG96nu1Tr1cr7a9WqOer5hBa9ALq6u12q579U79
# DATA R7V2a+z7tXK36fk1erzaOaa/7yDpZtXPJxUOhzWuY54uPOTyf6vRbFabYXaxbJq+vvJSpNqpHTf82qRa9msNvLLc7XJmVEa8mljF
# DATA Jd/g+1XPb9SOa359XKvVvGbnR36389N3G/WuV6+R+fidca3aLjfaP/JbnXzxOv1uGAQrSbabVCvdUc2vTsqtKv1zjI8NulxvdEa1
# DATA Gl1uNumfY/pYyHmv1as2huty3thoqWr7IhnqAU4oPlaR4ANl4Yc8vz9QneVQT20PvtVqtnp1XDDRJ3qE/3doAM3qFf/gW2EtbIbt
# DATA QxVjO/hWs9tqt5uHgjAOvtUb9jt9PMFhZ/p50Kr7g0NZ3j/4+JUH4VEcej98m6YLHwYjwp6l+7x9LKWhsJyGSYRn9ZC20+0YnirY
# DATA bUmQKRvSDwRNen4+6NwRIGBuN95IzW++F1KfjoKSJF1YmjssBsIAzkrtSuP4pNSWQBgnrHbK7TK93xrfoplqPsVioNyGeaphVh/Q
# DATA MfS8n8jdNcuhSoGcfAP8Tz/CTqLHF1geyNYCJAJYgEUStKpeDNx4CNEWN2LkowLVjWA2V9rSStHOA3cqsrdiYwwbrhOpPFnt6z9B
# DATA V//4Fezeo0Ei6s95J/mUN0B6fwniMu/uPbMFsvLpIkyWD3hfQJzspfvWvebm+0kSLCvDJJ7srX/u/nhMj1rPqr18fxUuQfKon0EP
# DATA r2A7IOWW55beLe/jVw7sDE7CCU55i8DZu8FsjxM1quRMnPwwXJa8YTAew7j3vccgDqD/SgJCyM97yh5IJqB9/TZV9Z6VqVvgOts/
# DATA NPrFrONCL12Mx96r3p7kojIKUrxsny6pK5SUXDmwMnDg4eincBowrf+h9wRHnvsjypV6w0VSxONP7FLz4XwpthKlfawfT+Vx/cOh
# DATA qotc+dMN5S9JvmEl06NouNQCWaZasMVmTVmGOCS+mslguYfJ875pihBUuH+59/Er35LI78evUNIgLQrHEIOt4G51OoNuxLfDQpKj
# DATA +GRjmgJGL5zmdDHZiwb7WWneW0x6YbLHaX4MekH6taJrM/foQG0i3RNaOCQuvBj0po9fwdfb1J2j6aE+5iJnXF7Jcr9IkP0ffvBO
# DATA RXZc/oCPh9B3sMB5r4GL78dI55OS9xgJP0FjyKOB3ZHk6TfHIfNufPxKwNUQVLD7D9w3yRjfdH7RmyjHuNQfR/2H1Kew9fTDaBLG
# DATA i/ne3j76ODKVhMcEKrJMUTpQmCf8qqpCsoL1Dd0KmE3g5XY9xVNsaN4bTlFwtA0eYEK9CQhD3jymTL+jOFsojXTRm0TUkCUvPOZm
# DATA u0eP8ccK2Gfo7xuyMWtPNTUnRNNxmgr9CDoh0Xy5t0/pT3HDE5XVv0T2fiwHLoLj8BPKZIUefDPoj/bU5k9+0ZhAcxoIqR2PLpQh
# DATA fEV+fvyJeuNfyAgYpfx3j2+gN+rnfvyJbiWqf+yOBwPovqQv15fMmcn3V8irjBeDMFXZyAZE+pXeZzbJze9rEn20sLX1DVl7wJ12
# DATA bwleUPNM3vjxzlfJMB9IcWiAkc84b/TkUGd1L3t8TduwveB9ujhXUVX68w7VQQWQuwhU09R27xi5gErxXW/t7QfejysV/jworbvD
# DATA NBQh4BTF5Hzw8GoVRjKdqyKMbtkzplrNPvTFbKA3k+c28Kt6f01te1+/x/1QnpG0eEt7qraz40woAYrjsMI9/In8mzdvs+CVt/H4
# DATA UWbgfEuqm41+MpViHt7chPIwtaFJBY2IRFYwwMevrNvJZ2eLf5eM8UfJADeDJJ/Zg/yuR2L5ts5E+eSNbaMKgmRsvBZ+2ZbtA5WX
# DATA j0EFOiHsIdZmsrDJcjbUp86Ash79lfDd9Igmg4A+HsN4z7yXLhasTPeWDXZ1aA5UrLcsmE1mN8p2dP0ArhoPzd/USC43kNenuRWD
# DATA Mb5Ffy8O99I13xZOVFP9XMnMhMwpvyq16P3t31KuYRA0fk326E/8TnwSJq9T5e2ZKqaOkDKJm35l7mlCSSg42zVOTNB91UPP6hCo
# DATA 1LzR0QXbNJi8ESRAdN0eNPO5ySyRy7Lvfec73p7O2t27OifIFCdkTMDU2927qiiwX9wiy3r05r/gLEh344/7UpZbt6ShFNjByqGu
# DATA fv6SwR1825c7smSlPjA6VjOPpBiPpA1xg0lEfttX9xTch6TFVso5DFN2HNTyukXXdEbuR+iLllGgOKYdt3bg3EP0IuRRmSlVsk5k
# DATA P29xuFEhjr39u/cYM378ylvmUBi6ya09wL6PX5GuR+X/rnznOSB393n8FrbV7fn7t1Dgf/9d5WP63/QNPUuO4zmHWr1g7tVoxnJL
# DATA EuDDZpQAPbT+PQSebudvzd5V43f9x2+sB3WGdniuP5HOLTPA7ECmO5jtDmafdzDbHcj+Rh/I9nLbjdU56Of6oLaJnPHPuROAY+v4
# DATA 9oMZs+7Bs0UDyJro09vZ7bytmM/JPV/nuV+UU43nEbfYgVLOv0Sc792hkbbYDfUiGbJhVio6st5lreDJhWDM3/IH1YuLV9Kl+zEq
# DATA V960nPZ1NlQc+94PVta+GKYSHigc/Lee4S9cDq6A2T1u2gNqd/DBUHsBDyXzJTYVm+dnwhuQjgI+EastylMbLmhayMeRFz3yax6i
# DATA uh7mIJTmp5wP3qUUxUnF+8EsnPI53yGf3aeH1GF+NlaP0hrB6sgmPdmGwIJPuJveDK0GSmiqeAN2ZN7xCjFuzSPA54k524QWCGQf
# DATA 4VyaoeH5KxxzhsHhdDcrQ3jvL0y415viMrMfyTsi+mkxA2xIKx6wFP+YMqSKhwjyUI8ZAKmpbkNwOWYKgOEiIRSxWGVD+GYetjUp
# DATA OPTm0Nt56C1vYY5fx/HrXBS2bQSI18W78wBb2Cw6CLwGsU0Q5xkGnmfH8bbNXWJ3n2fT1eWQHK9/MP7AoojakqOvcWNjEBIcyzEB
# DATA XckqCrg32b8jMVHdAae8HoVGktTMc2a4yq5wVIy3f1SavIlIc2FT8XlDFC5OAt5v1FSbScIZ7z6qyMh+m/NYyKpEIYw54NsOGdVP
# DATA mXyaCyab9UrrCrMpkRH6WUdp+MIdCbSqTOl7TKbMQ3diHvCzzPl4873agV+9cztWqLB4T1Pd09xyT62qbqIP2V23JVtZURRW17Wp
# DATA VsHowawbzG3KI4IN/AQDiWRC7+U9waqcajUU3kubZnZJRp7omF80Iz89lxq4LUlg/qRqS9Zp7VSyS3qHmrlyzwKcASZk1gBgU1Mx
# DATA aJRuv6BSgfjFAMp3yRnS+CygUUetrf4PHxtOueczUDSONkoER1a8+4OBx2diFSxItfvMMKT3DtZQFKsnJgLG0y5Avy6BXgalAsRp
# DATA xMEbsQuD3jZbjMf84wLLsOTUo0SD/x+moTDvCImN8P5EvYiqWKjqNYmUtnks2KacBYIlABYMpTESYV4TpZgWUpGmMvhplivG62MQ
# DATA 6FujHHxgL2S+TK40HuClSbg1vvmo2XaADjg74HwecC4AJIecHXLeDoefA8bKD+lt3DlS4cwLBqo3ZLC5wNkI52J43pgR8WE4pwad
# DATA Hgm1XZ56UbTF4iH8VqwoIDOmROFDLILkQnwW2xWlFdSWxTujOvPPaSJn3dkpx3UJmRmSSiAY7FMC32Ig2WUy7Hg4xPYv0PTxWJB6
# DATA o/iEfvaohcRdcl1XPAUuQGlJuTuG38U4Ew95YOA6t+grJWbFxck7vXnA0cz7CdzV2Hg6UyK7aO9wUC7oE8YBkeYJjVhZyeB5yzxl
# DATA kA3RLJkajFPeLgakgyIeERZL9ag2oMYb0WjGrcTFlFM+lMKUScURRiTodCRzJwExOl4WTwg1zhW7YABU8NDTTCFbyvlGsOSReHtB
# DATA 0YYSqkQb6zI+UPHHYRhSsQbRkKn9aHYHoAaCQ+xhxD4EMqu5bMFgHWX6BV0RvzAE9D5kOR+PdQqRICMr1qZFYJBMURfEILreYilG
# DATA vZzDnrFJdEshPwjTNQUUWJEz4VVCVWPqhFI5bnkCVngY2RhdkL1OEq4DsWjSksaRUIoLBhHO3omjE5yqyCTJej8A/8uAKpFwIWM/
# DATA FB84b0Fggp94KBFXHVJmsTNY90TeKXhST6U11ekwSia8OLJubsuF+pDqRubj0Pqd4RgpwSTDtk49yKDnbPE7lfi13E/1weZIUEBN
# DATA z4NUsDCPTt67mtyTRlcWe2AorSS/TQyZOs9DhseYGhDwpZYOFvMIw0aQME/XRDFPMvupDCjQl5KwMSEEXFdTio2l/atpfCL2iV5C
# DATA XQRjJAhbdYHfiDn9OfZVoralL1KBZggl8NDIvk1wiRVXQOenVsaWhmhsRLoSni4k1NxUfYSRqMKkhNTkOCCNHRnBCoNsbhjmKcJ0
# DATA WWSTNfMJm1bWwvmCmb+BaP/Jk5LR0JkfQeQ3WdoKOv/f2S9Of3/69en/Ov1CaeR8cfon+v/nZ7/2Tv8Vmjb0w2f0769XpXP+B/3w
# DATA Jd30Je5n8Zs/nf3q9AuPvvzWiOh8RYnKZf4KoZ2fn/2q5J39HT1Hz+A2qOd8TW/6A8v4/AP9IJo6fzj98uyXOjN/plt+L0I9ENtx
# DATA WjovwGwGgzKOL9GA06M/8xxp9lEYUzpJ1NcQrOK9+Wg2Fv885hExlLEhHUUzGi3GVjRCD45YRZyFWcwgmwvF47HyT/RSTfO7VVQH
# DATA y4kqPdVTnLROfn6jR5CbFtZZ1zLXJ6+TmY65FZAuu1x8YCx80+bud+Q7e/QrVthhv6bceqw2t8KZOoGdHZvt6iV2sPYeMvpE45Sy
# DATA ECODX9QeAjJpGOaA6Yj8Cdcj0+2nc8xUC7uVtTQnkjCHUqL5ir7O+ea3OaC5pmc9K5md84vhdHYcErgOJKAFdy4JAF6S4OaNOf9r
# DATA 8f07uf6Lev6bcfxinqv1kGnwPH+96zrEeKwaYCme/KvXlHdVyINeN5mplUTVeFRnCV6qhG9CqZpU1U3JUxTYXjJazkcTTkUOmHAF
# DATA 7SrBo5osW4ikgXjM8jILrNSCJX2O2p6r+KwckxsGxzG8gtKa0TnGC0TchN0pPagRgzpXd5jhBVEsQuwHMOIkmM7tsFg/njmNHaex
# DATA 4zR2rlNjZ1evstM0Z1eUfMOQ/zKI/yoAv1PbcWo7Tm3Hqe04tR2ntuPUdpzajlPbcWo7Tm3Hqe04tR2ntuPUdpzajlPbcWo7Tm3H
# DATA qe04tR2ntuPUdpzajlPbcWo7Tm3Hqe08T2o7fjO4rNpOe9gc9l8gtZ3VteedNHe4dlXtYVemx+9qtXIMac1GodYbrU5eNycMO0Ml
# DATA bITDjZS9PidabzENSJ9T9SUZpsqoNVp5EZ86VfgaaaR2w2v4VQ/qNrVmd1zrVD2/VVDtadWazU5vVSmnUfcate6Pat3GqNE59v3m
# DATA pNauedUf1ar1UaN9XK/ls9D3B41eb00hmp1qVoia3zWFqOcT8Lv+oLmq2EMV6zXa/kjVoqWeYx5YUc9pXUI9hy3WUs8h48+p5zQb
# DATA neAy6jnNQTisZeo5Lb9Vaw+Mek6/0xsOupl6TqvVrHWuXz1H2XiZzdj4hboo6Gh3m7tpXaCqzn6k1D0+KXUYSeXWmJr90eHOSjvF
# DATA t6kAtx3aEoih7sLRgquR27FTXJXbURPNjgGraOND3skxCgbxyUHVQ3Sj6umWzAn0cL9efYUOuxto3pb1k1ytF27KrZWJOy+I4Rxu
# DATA 2A+w6q2UStK6SK2s225JWQ01yrXpjpJZRsPk7/xQqhozNqv45Fr7HIyYqzy7MVVh9OQFKMSp7DiVHaey41R2nMqOU9lxKjtOZcep
# DATA 7DiVHaey41R2Xi6VnWgo+A3rHrD4x/Y3sZ27ymMqxyW/ldgW9w+fWDI9j6XeUBl3ORmcOjLJ3KInIL/z8Su3Vt+hjPpQOxT1ktUb
# DATA s1vUAQ26i3HuoRIJeg/HuKTnM5QfL/l0jn5rMUsV72/UGXjrUBofPENbk0GZLJT1DfTDq9s8/hVVhcHMpqi8OFWZP5pnZabR8eNX
# DATA 3rFO3pli0HCpSiAT3cI5H3cE3R1B3/kIev5AmDuL7s6ir54a3Mi3+TycUS/YeK632OQ0HPljAloYc5qxpSji22gQBmlOuoVPRIPZ
# DATA EspF7GlSGs7knLBmUuGtdIXTsrueQeciMD8jfDmT8ylKUHoVQqgz4ePrMe0i8rfmMKjaZbXKX6+wK0yQPyk2eEUcrn/M+MzNFd5u
# DATA C/rPkNMx2YtSq6o3s7wbQMzU6PI5z/Fu3WGGT/upFYZ2IEoc7sSAJvcxuesmQnc1pHJa31OfN98tx+uZ5Y4/bb6Tx1xFM9sPN98n
# DATA 4zaXnz9tIZWXg6aazl1wqM3mDhezhcs9ZwmIn9u0rtkviNbzUKfnAfJJ13mxzgpkmxzWN6OAoGq2vGTBtfGfv/nvphzFjFv1P2OK
# DATA Uow542CW8a+qpUTek5YsQJEAjBYzFcMUTPDMRQ220oiskEWZgtmMbJL5dWlgRu+jSex0Lsf/wcc6B/+R5qFlrmpe/NAksydk3Oqw
# DATA uIp52T0zO/msu0Z2sNoEznBZFcXUjD56SRc4FsyWQvdaQgBF1tYLNVFmqBdtoL//n5sbSBu9NM/baAYy5FQ30IcnMfXRhAY2T5/y
# DATA SxUEoTFpMUUkklzSrOK9TV4eIGcSHwshBZWBCQdAbHAU8rCKBpL9w6qdQs1uoVrr6VvFlODG2sUMCxdtln/8H5ubRQ0x0ipCB9qP
# DATA E5qMmJ4zVRNhuczTnB5zujKvsnzyZgE61kCggzD4DmkMj09UE+VxJFOzMyzO+UHrcjQHiH76VrJLdGMNlY3LFx7hfr25pfQYL031
# DATA UZBMPN7dlQ1xJ7gm4jiDY3BhU8scUcPw+gXGulDc/XQgVBohs8eCZzqcQgRHWkDNBnohK3dEc+HkwO5Y+2dWnXj69smKcWOt8zQe
# DATA 6P/+19090OtwsmEiLsHiAZ8wrqZ8JQ8V0uYuFYyZvTzwJgvyP+MgwT65GeiTUdHejwQ8KgdDEAkaBtJt0OJP3xK57L4IXeWfdu0q
# DATA D+Lh3OvB7AO0Tjaswcf3qIom4LIBZ0yfPA8mB8wIHQx+EmB/jrL4FI2VMB6PJtEY5w1QU2CpIKT+6SISthqwIDKxijSgZoS+gq6S
# DATA K8alGigPAiWiaYNAc0Wq+957sY49ak4hnn2omGCciCojHHTMg7huWEX88zTaQS8HuYsT53ahtEuE0lzk7CWJnF1Ur/u5YHfM7b/c
# DATA Ltstc25ypHNs1SREecRBrY3K3c8pC+QLRJp2Hje0ve/xOlS8V3vJlWt5r6UR3aTovVpydZthx5bgCyZBFa9mKLE5mFSS2JGwQZ7E
# DATA JnCRBZmUap8KCE8gym1o/rKGLnmLVORLQQtIyWBnhBQhLXJhr7Eaxc/NNpnxaV6KC/w9RLqmRxANFIFx4e0xVOAWs6AWvlGcWQeG
# DATA ThSwOiMVtZlEPY6ZEGKdS2th3gP07WEjLvg2j3P2IJvZpLJ4uyo4UadZhxfuQl1bqOHKywQe7SQcfHTwcWf4aNuaW4d167BPiRo3
# DATA gtTrWYd9V3Q/baboTPHw2ShV3IRKOO/9gXnxscHcMqf6KZPXVreurBdmC0nZ8timtUV7ecNerdl0fyHQXlhK2PRULvybi2lveqIY
# DATA piyGWTc9V4yeFaOCG1dOc63Am6yQU5jTIBqwPchC06t3NH2lahZ1L/TLZc+paImrc6Za6by4CI5D5lp/z0ZUnta9p0HdxlQSMtOv
# DATA 3kFFnDcVTJa5DvTiSohjoWnOSqgzjPSpQqrx2H5LONP+RGacDMFDPZMyIpLUf8xq1YKhAqVGz+C5N/RAgrHFds+eIgjhCYCB7Oqp
# DATA j4DEZeyRdceBhJZ5XznlBMTdWKBRT9yOVxsumzeuDxpntpbtLYSOpx6jqKULLXy+Bvg3ByVb4oBMhRRPctqA/12J+H19+if694+n
# DATA X0KG70sP31iW72to/f3p9AuI8q2qA/7P0z+z4t/v1N1fnn7lsVDgb0//cPZ/nv7+9POzn9Ozf1CJfqUkBL86+wWu0W9fn33m0Rco
# DATA EooQIJQJkQd5DoKFrBv4ZycG+CKg/tzYPQxPCDvwJHoWgLpWiQBgVJ8MQR/RA2WXlgGhgQ+rsveVrG7cY80DNTz39KClx+zFjF+D
# DATA LsTpEcjoS/wknC9mWyUA74PqwhssUmx2of7sBABzeF+PEjet/7faLNen/scIixVWsltz9lbUM78dLsNZFBLa0Pe/qS54YBmChHac
# DATA XLEMILOHsST0Ys7+X53Roi7mlAB3bcKrlwKksQaL4NTnp9EQgw6LwbOIM7bLJfEjcOiEfHZZoDwAK6yQBrf+HFsYFkz9Lz+mavOJ
# DATA 3nuiDU1CqoTEWeMG07joaLoiC7i7WW7GOisd71mJA+5eGCcS6BDC1SEELQ14KWDwcgQBbwwUXAMm2AkSXBgR3CwgEBMtVoeBAc9N
# DATA r7oOSUCr1Gr5a0MWtbgYhy8eLr2jJBgsAiX6l2arD6AxzK+xsdRgflFiKZs+sTR/zKEnrLUxLWI6C/vw/AaK7SQOaPw6M3NTgVPZ
# DATA R0cVOIR8GRtgOR6WYZw8zpINVTyw2OL4bCDIATE6VsBTeVDaaij+LKFLKa+lqtZW8E0WCTmzfKOpvor3XggBObkgm/YeLABDknhx
# DATA NPIWU2qmuZxh5xenTkbQyQg6GcFrlBHc2Q3tNEm6KKC+0TnCZaYIVzlDcKqCTlXQqQo6VUGnKuhUBZ2qoFMVdKqCTlXQqQo6VUGn
# DATA KuhUBZ2qoFMVdKqCTlXQqQo6VUGnKuhUBZ2qoFMVdKqCTlXQqQo6VcHnRlUwbIeDYe2SqoK1jh82ghdIVbC4Ar2TpmBePK/bsMTz
# DATA 2lUjntfO1+ugHzYGwzXqey3fVt9rZOp7re7Gus0aZlKrdjy/1vZqtYbXaXvdZrnW9L1ao0btRVf9ttfpFGT52q1up9dZJ8uXyzLv
# DATA w1zNL73QkjystU1+m3mByWrY6rfXPO/7fvZ8vZpJJnZ2e74ur1T11fSz+trt+UbTyn/dqu8d39/sWJKPjXr7ou+vtez2rmX5r++Y
# DATA f9tepG358cZuj7fadvFtsccdq18eUcVvdS/6/nztVXd4/UVEIqWTaJFIGcsskch+Oxi0a3mRSPOIEYn0q/Ves5sTifR7jXarmYlE
# DATA 9quD6mBoRCIb/Van08hEIoe1QaszvHaRyCnG83L6cJmtc8gRyuPwCtYdfCvUoTEX4wfzWo0Ic9BHXkazGUzr1+xhURVuJ1MBd1Ee
# DATA 31up2HdqlLObYmUuo3rRQ+kiSgvqe1SVPN611iotS9XQs6tF3ebpXS35utGzVuyTzwVaC4KOW3YoqP0IUo5ySj9MwgOQXm5WaTT1
# DATA UCoUdwv0KzZyaWt7cTDFNJngwRUzEfjk71JTnIJTgXQqkE4F0qlAOhVIpwLpVCCdCqRTgXQqkE4F0qlAvmQqkKsijpPg6C6gHo3q
# DATA OGNGRb4tX/VJFlSCklx812YUQK+6RU+TLbyFDZF7tf1bH7/yH7+psOLh/bU8A/zMnqQfzOSwAd5IyeybdHyk8++fSzqvo8fz8aVJ
# DATA MF0MA+bpl1Ndch6RuvNMjr7hUFUgkgvhI7qRD38SHEjJteUUEnNndNzpe3f6/pzT92uOcLmz+O4s/tOcxd/Ix3mtZ/SFETHmg8jZ
# DATA cW9xK68afs5nTx9zE1yd4u1Ao2qyMOQDsgp17k0m+0olUffQKQdAMkI/nYQZ1swFw2jZbuaZJCfRVNa9qop1kleBFN8k9tvwr5v1
# DATA FI1Ttk3lovm2EjFZt6+Z3PvNdZn3rax3chmvVpqbs278vZ11fVHZ0d4gPEpCmqqfUwIrLVMC+5opQWtt9dft2q/5Wyp/I0On7iWw
# DATA aBkgXlR2Tsvjsh4i3ZlIb9ZH3HOwD/Om+fouQ6+KcGS9t8w6uX0Dk+wLfb40d5jOZSiRJ0We0ZhElgbf3FuKlGNuXNK8A8xfoVOj
# DATA cYRAoAKImO/NBDYMIsz9+DFwCDOlxkmwFMcjzcm+P9XEGkeLgDzOPAyZGlwRW3xKAxzBLxytV6Qga3K0A4HnN+/AesErOmTtkPU5
# DATA yLoAmhyqdqg6h6o3ays9T8xX+V4QmPoy5Fc/hP6eYTvCKnbGdcR8MgiJlwx/k0gXh5MonTEFjfehUVdh8M68OSEicychK7OWPL1n
# DATA A14pnGEZP6FHYD9FRJ1XcFwhuzL3ket/K1LUR6M4iX4aG8obxeAfeGkwhL5OmBAoYgom0yrpLM4Y0pmiiEmj1CwiDNIle95RPAlB
# DATA ysOzCcJ9JdHJECoe3EvemhxrBAjBg1VKtYVVBMUGjq0KG6YMOWwzCHXe3wExT34AxNYJxdoDPchsQDSYaDENGNiQXVW816JpDBui
# DATA Z7TMrgYC0/DRnIEkL6mggtQ4GqcIW6kRVkEgMYEJv8wSCl0HJtaW7a9sYYRxfKRL+AFONEu7iVnl5mwRFmTB/hFlZEVGd0EovMZL
# DATA xZbPI376UCwt8xt6U6TQv6bM/zoEVTsXQjOSsugpy4V5fBYMctuo3nm6rVDvC52X9IpwqSiz4KlnEx7CpIzCCib0s72sPTgAmIHT
# DATA YG4IwzJ/RHVBBktllAmn4lOiKsMu1zH2l7Ap4whNYhv0MkVsnHPziBKYEziMBlCDrXhvxNwl4f4MMxlI4BRgHGLwS6zcrCggMbI6
# DATA l/fV5KUXqMZeWAz6Zj3FaJKaK+IklnJBk+yryVn+ef4xP/XSi1O5aVWVp0BqPMvGMlYsEMvNRO0Vzf5Tva9mlCfGwVJJh+ehSkoj
# DATA 4dW+02cXynI9g2gi48/VvgHbFO+9p30HyjQLp/1ofLVv4T3cb+oepJfQ7BH0at/XFAGLYWj2DFHHYyw5pd6Wf9ftxfjaNGi/efMr
# DATA p0Trpla7Uwa7idQ3fiJ1UenZ54tC2OzpvQ4N02JlX7mC6Rqm4/P1S8c5BQXhAOYwZJ5XeIu87vPFo/wiUojuKLfg5TaWaxCe0a1K
# DATA vZjJRmVlcpxNe0veERiaszkNZmFegAkwtlqZeWifpsA2f6ywtmLSlM4Ls9IsmlCIJGj8LQS6Oasl9HIcnk8kDZucBDMt5LBTG6xp
# DATA 0feTkCPqOTbsNExTrVX4EkG3TOGqFzwMk5y81b+cfgHVqbPPTv+kNKh+zzJXn5/9HyxX9b+9s7+HzNTpb1fFrf4ZalUsSAUdq8/O
# DATA /tE7/d3Zr07/fPrF2S8p0S9L3um/0S1/pO8/x3fv9GuTGlSzNgte/Ry6VvRfp2n1IijZkg3jeQQbyMCYAjtguWdxEYS2IvYEA4Qm
# DATA QFeuBifMySSkMeWgBY9LQyXMM5BLMcY42V8rGnk0cqQc6doqYfUaNtCin4QYLJyAlQ1AZRC4afWqYotcn3YVKKEHhfeulaxiEzM3
# DATA vsEGdz1iVeT1ZmrTL6wUm4TjQbDkfYRkHw9DJ1h1XrtduU7Va+gG3AKzMMFZUWasx3G8IQtsy+lLj7A7uEzUKoi1BU+v94Ms/ygJ
# DATA B1GIaDQ0CmhMDRNEu7LlFDUuRlOCQwupYW+ySGU8Exi2FFXvfjQLV1SsdrHUzXim0PWelXrVLoVwulUOBVwaBWiZqks4/5ci8nRD
# DATA jv/K/f5Obn9Xr39TTl+MMV964+SfVWe5DvWpfBG9UTieAZ0Q8IAEs8lcVuBktJyPJliRlaIfiKsF0TtOuMz5A6SlUS2yOkoDJtSM
# DATA 3iaAHxyTn0x1dSRCbcZbD7AmmyyYS5HyP4mMLtB27Sm1OwIRphBL1CGf6RJHzLnf4MwlxGEBApYnYl+QCoQoo/8PcvCC9wHqTRRK
# DATA CohfwgQKkJqif7CnAjhPr5Ev5jHoofqs1OUEppzAlBOYuj6BqfP8yE5zmd2h7g2i9suA9qvB7E5JyilJOSUppyTllKSckpRTknJK
# DATA Uk5JyilJOSUppyTllKSckpRTknJKUk5JyilJOSUppyTllKSckpRTknJKUk5JyilJOSUppyT13ChJteqNlt++pJLUcDhsDvovkJJU
# DATA fuV5Jx0pu1L8lldvdz4tN8q1TserNRtlv+rT35pXo38aXY++5muoH3Z69eaqHlS37flQfap7tWpnUq759E9DfS0IQVElV/u9dUJQ
# DATA ta4kTOWPyHFr6aO6Jb1Ub7asplc6SCJKlBeuChtB2AxXMtpo1zy/Q8VuerW6P6l3yrVGU31byWfY6w3X5rO+al/VptdoNketau3d
# DATA WsP3Gp3aqKn54iwNrGbDD9cluWqxrQbltF77UbcxqXp+s0z/1DoTn15DzdLB57LfoS+rPxRe2um06n5/y0svInUkPURLHUlns6SO
# DATA etV2zR/kpY6G/D9b6oi+BsNqTupoWBsMe7VM6qjdo6oKjNTRIOg3u81M6qjTaFZrzWuXOuIdJmWGHraWkMpsfvZZgyf05L/Uze3J
# DATA gK1pJDODbSI/7LmyN++gPpQLwrVMEE6W3lYFiqy0VwPy7GFl2xw9FD7cVZxIIw2/mIB3AX+95bHtznujCJHVgnYs0BMIvbk8hcZt
# DATA o1Xbqmnz9bO5OE5JyCkJOSUhpyTklISckpBTEnJKQk5JyCkJOSUhpyT00isJDZWOEB+9ogKXTu4OvyuXRsuBrB5C7IfATSk1P6UB
# DATA I0q+ujRXlyGNyOqyVh96C+mygtDwFtXQEesDfUQ5lIsneSEi9fsDSp5/Ttf+/PYUpEgAC/Q+vm+59r4P43kwlvN9fNe7wXxU4bjB
# DATA 3vDWya301lLdbOsMZSdZ3FFpd1Q6f1TaOtfkDky7A9Obqfyeg4PUOJM6zMw8WHoBfs/Rm8+Z+UTsGS1gKMJhNyX8DNq88Tg+2X7W
# DATA dxI94uPHsySOh/r8MXjGTUcl/4utKIskTJ+C25w8YrJEUeZUJSifPm5530sXMwyq4UD16Cg1ykeEbJSwUUIOD9YJOr1xNMciTkyT
# DATA h5SZsEXIpJ8sJr1DcMNEUz6PnZpD1UMEe4/5/O5HCOHmGEwS5nQXBu20H8f8RH8xA822nGvexqD9OjBEspR9dB67qKxoQ5CsgwUQ
# DATA SXKrTsNwkOrhTMqbzhOBy9SOo3g84LOuyDkVlubATAeOVhnityPK8njJROGm2kzbCbMO06TjVLpmRecyYCI3jucoOl3qxSdjLxin
# DATA MR8M3koR/haZN3cdObZNbw0Tq/GYsLnHaJOrS98cpfoU/QlsEcMzk/uMcb4X43jFY0b1bCTvY0NKCHr0aMwnc3E2Pq14rzNbM9uu
# DATA pwVqYA6UeaSK0gYDbATitMwxRMXqH8zPI3XnmuM8n5AjMbyC2I6K8+8ejtLgZdR1ggm/jhwdt46ihO8v5tK42FYzU6eBhSfenPfG
# DATA lXGkVLhgFj8FTT2L46SG0fyhpCfxFU6RoOHYrpLInOcOksnleM1fEyJqVB11/gsTm6MTXjWz+QeofDTeEMFpGZ2ugdA807YUwiM0
# DATA BQNRL+MjuAZOc8PMyKBmqvoehln4vGugOL/Pw77BSopN4uaYwL85B7mzRNyMws0o8jOKokm5aYWbVuw8fdg4/bi+acUDVEUmhyPZ
# DATA 0VOK554b8CYkSiWQRpc58uXtHZ0ni6kfMAOWuZCpc1QvI0ha3SzrmYX26Jbv6y/e3rfPy6z9oMlw7mKm4tlZl+dG08pyd1cFVY43
# DATA skLJeL5DLtXtmcSr+p6DVCtZsyuznldI3ZI1CXrSz7mo5A6Z1A+aXJoLGa6ttM/LqL8toxuFUGX+Cm9l9bQXVw1VulqU5smODGfp
# DATA WzS2UO/wjsxcvOS1Ot/2jN16E4LUqVdvqHtOEJ+mWT5NpMOjBAMlP6UlszD9Ft0svpGHI/6qeNhkZmpETiNmq436ZqjDG8NHsmai
# DATA pwxYBsOkHmkVqMyYnssayzSBbSpaZfK0rEJg0p9NSyR36vRBqFnQdlA5/eZgb6e+47D39mi+A9rfSKB9UZWdZ0yEyjuAsw2yqwDU
# DATA FqFh0sFAR7ANX6gUYbMKzTOlT30haAX5v1esaVQger1qRaMVqty1ekY7kNda+6gzClt8C0FcGQfDklHQYZS1SEcKYBXsFDvFpWXV
# DATA bvE7o/q9t5II6zbYpchRRLoEjfroETAMR//lPBerHUZ5uEMTSMwCw3XLLopVU4hMhZ9UHWTgLVwK8uQBDE1LrYiqQS0mu3a+H2DN
# DATA CjknfFfIudDumkUVyh2vX5g+IRyjellGaZDiOBm2Z1urRUyfyktPOIu4JcPo9jvmlo+1TWNW/+X8PsBKkFqg09PnME+OGuQX9njJ
# DATA ZGxW/SiPSnwSKxBYBNucUXrZunp9abg7LeUgAm596PBY2kH/dPrF6R9Ovz772emXEP05/f3Zr1jUB+pBP2MNn8/oN6gL/XpVPGjl
# DATA 4dM/nf0KckM/O/3z2Wenn5/+jn78JWsQfVXy6NMXp1+V6YkvkbTH93xN99A7RFpoo5gQpY63fE5voBudoNDzj6h/CP4yXifm0USp
# DATA hS1LsiCISzLQqt2pSXgE/WVN5ywL/8pejXNPmLQ5pzJNo/FWDaHXR4GwGliU4U5HyELXaki4aSWhde1yfWpCvCFgFM/MjR+pC+s1
# DATA hYZRNky/Fc1NJPiK1YRE1JjxgsSKLEWfl11HaJcWu3I1ofueCK9DCLw8X/RC0/ISwY+wh3biyU7wivduTBYwNUKI1IjH4HsHpQfW
# DATA CJjDA7AsUJtdAnwey6aPBOHDCesxSrCOwZeINYIktigetN0kN4OYNf3sWUkHbS+CEw1ynv4inl7rBF3Swb8cobObcu7X4tt3cu0X
# DATA 8+zX79jFLFdrINvoenO95TqEgrKSgUSLEkhX8zxHxA2bNfXmP53fhSk7H3JiORHdgFCAifh31jfBEhirragtofyWSTCl0qWm3FJa
# DATA k7zIDE1mNIRN5zvJBgFfzXGQH/VAKQ0TGu0ypx/Jcr9e2EIyTCbHIkZGASgJpaqMJPJSBJVLlqePIfMTD0W6GC8iQ/QezFHsiCMe
# DATA 0dCjXvVQ1FBOaKDAnkH0Qd5gkKDudEDUqQc59SCnHnSN6kG7+ZQdRc3Px7w3DN4vg92fFro77SCnHeS0g5x2kNMOctpBTjvIaQc5
# DATA 7SCnHeS0g5x2kNMOctpBTjvIaQc57SCnHeS0g5x2kNMOctpBTjvIaQc57SCnHeS0g5x20HOjHRRWh9Whf0ntoFqn3m9WXyDtoNV1
# DATA 5530g45MkXkXYV5rZtAMB8PqJq2Ze3f6UQL8L8I+vhRECfu0maSB6Q1qNaUwlLu9VW2cc7ul80Npe3SPR7+Va136W6V/u83v0/Vx
# DATA rVulay3PrzXoWqvc7pb9hj9qdN/1IVjU7ozajUmt3iw3mqPWupw0/E0ZVwJGt49yBtTwa8gMvWFSrnnVY5Ho2VKN4bDXba2XSKqu
# DATA mCfluelXR61G9V2UutFtHjeqk0a1UW5U6VNRgqgbtHutdUn7F1cDEpvXakDSfSw1ICpGv13PqwHV2vVOo2urAfnVRqc5yKkB+Z1m
# DATA vRVkakC94aAxGBg1oGa93euEmRrQcNgfdvrXrQakQMn6wIcuawFrKU+EjWvl7SjEo5vhdrJ7i8I/ZqK0blKkw2iY65YalQbr//is
# DATA /7O6HtXKZ0qDG2uYFuzCBaEaD5LyEabG0LOoDsKjkrX2bn/2/O7sUelb9Wqz3epx2G+/tDml7gWT0llOZ2H/oqpEGvMiergCqawV
# DATA uc2L42opXGLC5ZR+mIQHgyB5uFl7KKvhkp31zZijAHvFhhg7OSUhpyTklISckpBTEnJKQk5JyCkJOSUhpyTklIScktBLqySklH4+
# DATA tI51Zee58+e4ijI8ohskp7ypjrS6EHYEoBtBnac/qbCYz+vxhAnQVw558/E2LCUJW1WAgyrxVB1f04S0+YNi0kdlIqdPWrgzzu6M
# DATA c+6ojTvq7I46X/Ko80bywes5Av1WxFwXfJaWQ5DF07P6KPTzRrdxE3zcyrnAdMheFWU4SrnXn5xH0WyeNQNWdsWQNHfWcnM3bZLm
# DATA Wq2ap2lubqG6ZucHShc1evGFO4JlDYuy3JMRXOuH7sQ8mNoU0i1e7vmAxj4lL8R2cud2rEgC1zzR4uoi3+Ld9uZJ+JC5Is99rMkv
# DATA smHABICG6ZPzz96W0uxAVP2mtk+YrAeTfXFZqt8Ng3QB0mgcrO0HSUZQ/WAulHw0ksTxXG6QY82g9QmOQPaMeNQJ+ayK90N2buPw
# DATA mIwGAyAG1YlKm7uxEqeJE0M8lMQEJyveB7wAINBIHmC+RUXsR+5kiYamhojmOfpqiGnlju3LOVIvWeCMN45cBzhgDw5H48/BH0iI
# DATA jWyWGz+l2dkinYXCf8iM2cF0MYQjTjCXkgShizSIhkNcWfSYTz2Cn6bEWHZnHdZTJARUhPnOBNfflHO+jt7awVcLvjq8+lLg1Yty
# DATA Wz9jyh5e184WYLdzW98nb8SgkQEk49g0o6JgHYV0C8f1TZP9vBB8F9dBa71q11dObb2W0+my9NbZor+GY4IoFPYJoSzKNpeRWjP8
# DATA WRKkEUFNXgqi11W814Q3iGZJQlYTBlNAlI9AIiR0LymcG8uMioIjmxtgFKGuSBM/E4aLCfMQqHtIb9CKIRcznB9oIhbD6mTC4S8X
# DATA 40muZhwYcmCoMKa6aJ6L5uXHzo0o6hkTGrIeMISL4/FYePaLgt2qnwRpRuFX8d4SnW5GSevo+XJcfrMk7ocDqHELFV2cfLoIJZbz
# DATA NPrc9yMj6mzUeOfkQbUm4CSai9S0eFKPuVw4Bwvu5EfB4oi85gfkhrVaYIkTEFgiyz1K3gEDRjAcIijGoZIs5Gn89NtT+Pu56Ncu
# DATA lFpEOOmFA5CgDcJeQh5ZVJHZhTIJIHYobZWyFu+f0TOKHHBApoA4KHMKKmiQanQB5jjEaxIJliryacIAg3HYC5KK9w7wE7JJRkqV
# DATA GyghsEGAAQaSCL2xEK+NmBhvHZEhf0wt1kIJyaZQvf6UGj4agudtEmLtL+pvFSMfMas1G890jggOR5FNkT+CKEc8HHpH5LJ0EWWf
# DATA pDdeUKX2AzA2sh1DXj04CZYSmNL5VG2Y6rAOVx/7AUpG5ZzqJRUGbsSXmIX7UNEaggoz4ZMFynCNOeeENeawH9Yb8XqUgXBj1FmV
# DATA mj2N+BbQhLM+eEZUDcIp07MIxsRU+AjKJEz/FI3p55KOQ3EBMrGdfpAkS2ZuvE91FnDcTiUkCvMiHqd1fI4DpuTLKum9MOJSSZxY
# DATA sV8iJHcUxwMr3C5vjamjkTccSl/LN+HlxL7Rl5fM+khjzKsXFvtG3q5a7FtweSQdXPEXRlMIx4eDaxD9fg2a94ouVG0duQaN748K
# DATA LKTX8iYW934HXUPGGPJrsi0nFcWcq30bnwL6yKgkYoVoFkSJ9xDR4mC1dNepKP7NmOpY4jJxkAyOEFu35WX+XyUj8zWLukAd5gvv
# DATA 9MvTfz377OxXq3oy/0L3/f70tyL5wnex8gtUYb4+/SN9/Jy1ZL4seUZf5svTP5x+DrmaL/FTWT/1pUdfP9dJ0W30wp+f/UKJy1A+
# DATA zv7eY42Z30KbBio0TlTmBZBpnGrNrpVY3CyMIQGtPPdcCKZf1/M1iXsc8bZtODklGsbcvUwvnCl3GcdH2dOucDEdbFWZuc+3ZG92
# DATA GjO52ZwZGW5aZWa1Xa5PY4YLaO76HojEqa7Hw+J9A3A/G0Ev7PedJ8HyKqVlqA+khLETITCnmQbQGM/E0BBOXGZ7U125qowZhAYR
# DATA wXg+sSdQh+ArngLJffTIY7vwPuDtARK2PcL+yHWbykX7EBztmukbbTYN58xpjr0f5MPTFQ2ZbZa3Gaes9KFnpR+zLftOPca59Kdy
# DATA 6VpO5lKe/OWIyd6cF78GJ76TD9/RhV+3BxdbLBY72zb5DHvMdUjKFAuaKcsYzoks51SbYaAkZhB+Y7oBRLqm1KSprNaiGEY/Q9wq
# DATA pCeOo4TlYtBYWlaGSh6kuIgj40ZRGKuh4lgvICKzBNri2K6keCTbzDBNoI+9sUTcjpKQzwNIteutbiq2Tt4fVAj8/Vw9kkP4f66S
# DATA xMIMeZmRMHFiMU4sxonFXKNYzDk+YzdJ+HOR7Y3C80vpVD8VOHf6ME4fxunDOH0Ypw/j9GGcPozTh3H6ME4fxunDOH0Ypw/j9GGc
# DATA PozTh3H6ME4fxunDOH0Ypw/j9GGcPozTh3H6ME4fxunDOH2Y50YfptVu9BrVS+rDDIdDfzB8gfRhimvOO6nD2NVSr3q1ZntUb9eP
# DATA /W7j+/Q9XyO9drvdGKxWZ9P3ap0qVWj72G+0vk/f88+RbXZ6SpeF21LaShpuKTosfo5XotHNt3GjUchIL+y2iwn6fv2yCQ6qXb/d
# DATA Wkmw419tDuuN2tXmsCGmc3U5tBuF2vIK6tBqlAsmuKGVrUa5khzajXIlObQb5UpyaDdKXRK/up5ywQTP7ylXkkO7Ua4kh3ajXEkO
# DATA c43SbFxtT7lgguf3lCvJYa5RriKHuUa5ihw2fasvd/OtXKsXUlQXElX7ReffCusFKa5WtxE01oqlrRMdazbrluiYpJ8YSTALpOhU
# DATA V/TT/ObTJdDsdK0Emt2LJ5ArQrf1lEXYLYGL6JkJRtN6ZgL3LD2zoNFq1MO8ntmQ/2frmdHXbjjM6ZmFnUHQG2R6Zu1eq9VsGT2z
# DATA QatfCzqZnlmn3wj8a9czU1EPtaHBzIQkGE9YkgMUVvRCL1Kb+VmHVyrXLPrnUy7qmH0vJBAbBSXJSWEvyprk7EAkL/LkU1frvudn
# DATA w0xf1u+S07fT5Pgo3G2pqLnL4rSVanHV2Y6ZaBvJh519mcivrB7W6tYisbq35uejMNpceY/lKBjEJ7wQgxW3qqdtzqrbLgcseFZs
# DATA ZnMb9tPpSayq7epmDTS7Ts+JaFi1VbBJniz7TgjNCaE5ITQnhOaE0JwQmhNCc0JoTgjNCaE5ITQnhPZyC6E9VtYdUcPdVVJm+EyF
# DATA LnGR1EUc3UNFyO3CunmXBjaymT2YVnS3ehjd4ScOo1u39h/jIt92GA33TqIpoSvCYcvZPH4VIP4DiGJMfsTp7D/WPWh2l4XWWAhk
# DATA r+F3G91W2++2bnOW9r/Lf1QWeneBAX9Is/e6LwNvbf9wED+WdxRfsdfbP3zCtJl7vR9XP7l3l961fyiUb7jwbU76Vu3wSUhgXXHB
# DATA WXkR/TdOcE/lY5/uVuyjswV5PTXsPZHswTjuqp9/EkfTPR6tqAahD4fOcEv9KAu0e3tBqUfNEdzqlQg9ZkhelXYc3d2IZscRGmYc
# DATA 2QZ5V7oHtRu9ScpGM0e8ljG+zAhwgBz9foatBNPB3jjaP5Q6yv/Oq9I0cVdD8b1adT9/A1ywys/ruLcip6fJ2J5oyTpz9NMxqzhm
# DATA lVVmFXMY2LGrOHaVC7KrbCTFvgbWlQ9Ax6UZQMYx830wZ5chXnm2RF43oU7HUICuSiTIi4dcmHNk6dRD2YikvufYZFcU6WqWIF3L
# DATA lqOrbRGjY/gC08cHzD/QFAUxOnVPJkanH1rRiGtJUo8EIm3WkmOf9Cai6+fdWRM2YEKg593IDLsfnoRjGkTPudevqnunBIEL9+4u
# DATA XcfmjV7OLfrCqtb9ldZoEH+UEnoIB4Zqz9DrEMgytDgC34tUO6wktxttD5PYeGm8SKDlOxQ5FfBvC2oEh0OmTydRCwKJU0XjQ0Vc
# DATA eurQvSGLoXeusMWM6vds/h8qU50aZqwbhRGZXZvWRl3VAuOd1Oa+CYwhmS9xoNOBzlXQmaELhzod6kzPxZPPjOvvAUsNcSY5xA3J
# DATA UZi/AZ1GkGwS9ZPYosBbMEJV/HcB9a5pH+oWq9x3xilmPUo5Qy1SwlRy/XgyCZN+pH0gI9ckxEoLNi7szP3HJZvdeyDRqt4SMbMQ
# DATA u0zgRo2Akmj/kjPFXoo1/FvqvNsqRFXhWVgif1LgVGEO/WMGgMwVPvgM6bSQ01H5k+UGIRzUmV+LPU3MFzpB6nMeeVp3mIHSfmoF
# DATA 2CFoir4ArSm5L9qGAzU4f4MB3Ka7+jEUN6i7HPPNr2dfNz/DRoS738eHLehSHLNGeBJCtSEJnMQWeJdrYez5kA6tjnZmkg40KBnt
# DATA Do5Yy+qOqku7LgpyQLwbxvRzCQazNSULvt3/z8/+r5YpRTHbqmYVFFNUlWQgyXwpYIzwHXsmaPJoJMlOiKZ9ZeCuAc8XvfuDAajx
# DATA 6GnRAuqjs5H180SR9ZOhvYIHGf6Jd2RFFK2YDGxKb6l4rwXTTBVwOpBJqfz0FhRh8JJ6lZysUQnSx04uVa8F67lE9TY2V2/OFqWW
# DATA gZcFw1NB5sFY1/N91pMhJzErSa3piTXXWoBNAPNoEtqibLPxgmfPNL9cCKJnBSQV0ffuRxPU1ZDQWjqCWBVDb1yq+fg6i1OG6BXv
# DATA TYgv4jWDKO0vUjQQpySLkldRy6a/XbR+N9et6rm6VjHi09A7xwddp29gb0/g1f/jN3VoJQ2oTrB4MIWe+Qnkg8i2FlR31BYyxU+9
# DATA GjVoF0ELWX/phzQHqXjv05BNU+/7YthivlCAYp0kPq/oIbxx6L1m34EzhBIu4Zm02uRV8b5PX0M2ZGr/KzPkS1fx9hEiV80fkaOl
# DATA SQYlkeg6NnB2SB2/LHxOmRYYuAPJvmBMM6lDWfFJZSyQu2GkiNMESnocE0J58D1wl+JkYMq8pYFJJJhqUaqSvIx+wxKK5I0r/SgS
# DATA ylPokR1HMfUQ9XAgI8/zMXi0LjR4/PUi4pVP7bx1I0gFk/2Sj4NhswEyBtLASKZDqHYvHUczqk/uHDy2QOiMpzc95jfVEUEwqMKr
# DATA CxMrD03eUTiXpuMqxEJiGk9CXDhahDxw4OloKhMVGpfmVzJ8XL/ze539EjSRImPaZliUsMb8JJYBWaoWo3EqEppClBxGCXm3E6Si
# DATA 7ZhpbCPD8EvTdXT9RPV8woLM6ox30tCE04o0Wh+ryR2ljScmMRZyee6AkYJlJ2R4AWYtVm4ersiysQ1XzBWprHvUwdQCryYSFv8t
# DATA UNGCr9TdRtzxpFEq52k9fRNCLtlsy4VcXMhljYKCi7J886MsGwMoz5WiQu6owKqnHNtaC944muOIMzOhsCQmVCyVN+EQTPYgnyfh
# DATA in3WEgzPM1f5efpJ1sEPWZXkoy/37tBAWuxv+uh77nhdR87yWefy5UIwluGwKCexciRd+m8/hnXI25bTvs6KYnnM4m42mT23xxph
# DATA Dus5/sLlUSsxI//eA8bkxkQgghxMl2bV6vvxCeSQl8p2XvX4wgLRKUJVr3qv0/0hDaYAQwAhGRJ+FZOwaMIGN01PZPYwx0Y7j5eO
# DATA mX8/UoquWpsKYrQBYTPo44K7jIBXL34UruhF5a3lrYgFMzkASdWx6M+pkNLsL8OSk61zGbMet61y+c8sS/m/IDl59msPipSnvzv9
# DATA 6vTzVYXLwp1/zgQvcX/JO/sZXfuS/vv16Vfe2S/Pfn76BZ7AvV/i9j+IBCbd/vXp787+G8QrPfrwGd32R7nV6Vi+AJDNSznun6gD
# DATA iGasR6F5cs4jQcWT3fJeupAJq2zIZ91aeZA7MHwGOxOOCExlGjXEhJU7HOJkWFoY8eb5LSqWrwkNmEhlOAnLPISTTn/TApaFJrk+
# DATA 9UrggGNruFeGxyro8lPxCWWC5okPlEnCBKeIiF2poCXvlhgFKcdrIP2jAuUKwThRy11b8MrlLe8Dlx4JVjHa0SUeNgcIsGmBIDNm
# DATA CdB+IxoOoz425GPbsuy4CbUGuL51GlIa9HMi4f4VRcudbHAzLMn3rmela7lTIZzApfP1T+HrtbzlxV38SxKhuSH3ftXefSfnfmHf
# DATA fmOuXcwyVw2ZzOUz6zfXIXKZKyOm5EG+YNhWKgVAspPZXFzhLMHQA526UdCLeOFvnupWoyeOjrDA8pDMIJV5PNmxWubGdFs8s/HA
# DATA 44gMEstfovCXgvEv2VXiEtVoNAExbaD8j2moxxk2rIEoaUede972uiIrqSypnAMLsiDEuWSKFKSCOkQFYOUzLc/CpMyojlpgMeFR
# DATA 9tCCCbgRWS4TYNsIG5wGptPAdBqY16KBubOD2WkmcwE8fHPQ/jLI/oqAvRPHdOKYThzTiWM6cUwnjunEMZ04phPHdOKYThzTiWM6
# DATA cUwnjunEMZ04phPHdOKYThzTiWM6cUwnjunEMZ04phPHdOKYThzTiWM+N+KYfqsesubWJcUxu2H3BRLHzK0876SMaUm91ZqZymI9
# DATA ryrWLlR4XX6XGs9LljU6rWp7TYVDdrPljxqNSbnR8GqdkUidWcJjRTWyTHisviL6VrXyWpBUW8lrtbUpr71eq9MMVvLq+5TXTuuq
# DATA 8tq18trubM2rErNbm9dGr8O/5vNar1U9n+z3avJa71yJDbT7nVZQW8lro3qVNtBoX4kNDNrBoLVqr43uVdpAs3UlNtBudXrt3kpe
# DATA m52ntwErOUqt0WqPWvXqca31/U5BHpcG1H7zciJ2NJZqETsZli0Ru0aLho3ODiJ2g2EzL2LXCBuDaiZi12y3mu2mEbHrd/phr5+J
# DATA 2NW7zU7bv3YRO+yhKsvqhvauDUu/zlKr6zDmzO6/mC5dMehaz5ZaWxJ05ZT5nMpusdTWtliqnhNmia6uyqhYs55mYKKgplzd5oo6
# DATA HGJqWHCS/9T5d6MLF03JpryOKMOJMTTy6nTKatap7F1OMU5WDNQi7tomMKG9Yrxgo9ic1QJbsOmqxTh9Oacv5/TlnL6c05dz+nJO
# DATA X87pyzl9Oacv5/TlnL6c05cz+nLM3qik5DjmSYX+rnzlw3v09bb+VYTmGGx+/Mqb6vjfwJyExGE9VjJjTbZ+GI33OHVWVhP+zLTy
# DATA Mf1ven+O2yRZ9YMSYFPfWBxGpzugCbfHJ3jWJH67mAonYz2askcwcmeOB9EdtN980N4dsP8GH7C/KPvhc3PwPgtsbWdDZJI3Ps06
# DATA JQ9FyAIEyyP6vo0L8dme03/BTqyex76TBSqvgxuxwEJwxcSIRR6Hc1gR7yuBHiZDoFqlPpRyYoZa6P0FojG8g8E7WkAUrBeyNlhg
# DATA sX6D94Am6/DT3lt0NQbJvWY/FJoolmhQ7Apkt7EmcJYT5WzqirwB1c9nynEOvScGgadhc+GjmUwrFMt0kfVwK5NSocshem2LXzDr
# DATA 9oOYPN1InVaXza+afPu9AHSLhqY/CU+CBAfqFaHoSTCWo/mBMlBvjIKwTgIH0KMgEWIKyXz+PPQ8YJLUHyzmKJI5BF3kKF/No65l
# DATA o9owlZZgFRseILAJw8OXQRgYKvUgZZYGRawVsDwNn1aP5luy9zZUby6QOYwiJmMWkYY2JBBgptT4QaIEDOJxqvQYjZoOJ5M89E4w
# DATA CnF+cdp+Sybfl9esqcSX6MS6nYrDyA4jFzFywaocLZWjpboMOt6Ixq+Nrup7EfcBBgmBInrSDDZUYw8t7qob5kS8CXFgCe6wCA7Q
# DATA YxKi5sBSuV0eWD9mRidzIVO4bVTPkwiuVwXI7qASLFEnSPaaABNf4pAQXn5OhvXzJsPmQpbh5voMSx5VlmvFLFc355lDY7bpwrT2
# DATA +MW3JTK1f24151WY9fcsz/7aPDcvm2UdMKMb3l0fczsnx1kCJtPWJauu12bbyrUyH53pZi7PGwWRX1tE44Hl0TBavLi6yO+KGxbv
# DATA Hsz46A0vYOu5lBFO5tGLT4kodigp/ogeCqHHdd8bhicc0ubA8dxEVMGDtYZI/ihhojrj/6fhsda8MhRgP1Tjuh4KIbgWQBYd+2cZ
# DATA kFe8vyGkMOB5D42M1jBLsH+AnUHCuqY1MiWULQMpdxYqkbyZoQemdDTNEB24aL5pyvYNBuG2d3Ug3IHwlUD1CtpyONzh8G2w+vmh
# DATA jVXOTncDjoGhL9gs8JDbIV9leuFx5uoURWkpYzFlV2MITsHXib1V8DpIfCaUnXCvKoiIPjcUQZR0EYnMjBwG2cS5emn15Oyl3LFB
# DATA gd+DUehZBHnngdNP3kU/ecoxVDwh0dTNd0o4WaYQ+LRFOVmHFa3gH1Rsn38F5aw2Ligj+eFmCUldryIieT8XuUdIm0wGorRJiGYq
# DATA CKYm4RHVmInPchxWJLHoP0PMnRX7LFlkyjfSbdN5RBNmWYHguXLFez1IkiVIWeNpPjyeBKzZyKh1nixVlJhJWbEHMpGMIWYeT3Wc
# DATA XE0e7E6arf7oLpKtLpk9kOLltxTf1K9mUaQLvNmXO2YAjVMzE3kqrdDMlC/YzG9ubmbdKVQzm6B/tiQjey14xNAN/Q6GWICcQDRZ
# DATA E0LsepUjtSTrhQtAmKJ56UUST8fxyXgplNAJMxtjcIUvMks91Oa8gQ8D5MiMik/VhNuLdmONmBtlLtiOH2wRM87GK91jRXpEUSQn
# DATA IbRYyeVMB4oMnFtSK4Fl/XQQBTQLnDBAHYbzJfnTBeo4UsGrQPdkJTdmJvO86ELeNdNHS80SDjnfR5iRcsyNI2BYIIxEcO2p++a2
# DATA gt5Yu156DH6w8xhMBjunW0RdN/SmrL2dPlyujL9a20aaFahGiKYZZIzCSZTOmPvae4dHzICjBOMgOQKtNJgZp6nWqT+JExlfpa/I
# DATA 4DoMIJGMsMCV9Mv1pXr+h9Xv7zysKt9F+Ar0+ihqoBzVINAK1qZLyro3hstYg0XBoYi28Ok4kOOgKZW+dXQ0RahHJqIaYSKwwtTg
# DATA AJ3JLGG+ehp1pZk5H1fR93Yo2AsxtL5xoaFV07oDmAyS4AQdhHcnjKOhtVCtgmv6DoUewgDbQqlyQHsveMfGM5jRcGNpyNNfzCse
# DATA h/zMWrbaHtBPghnqnI+E6v0UOkL2dO26tYSXatGbFfB+qgjtNz+mmElg9kPy9lE/zUtgfnH22ennp388/fLsl/T5Z9CzhGzlH+nP
# DATA z6BjefaZvrhOFvPr0z/Q/784/ersH1ju8uzvWBTzjyKJyUn/jq78kvUzv2LlTO/sF2d/DwHNs1+wOialffqHs3+kJH5Bf39N76QU
# DATA cNPP6Iff0890z7/SS748/dPZr5xM5gsRKMW2NAxXalhUlsdJpwcSi2IX1qPpQYm/H2GzO6KofUjWKaGW44AjV4GZIpiYa+AhCtcf
# DATA Vbw3H83GgC80mKKxkGsFaDJ24K36ma+PyX9JT0T+nIKmHUPVY8ZNK2iuNMr1aWiyUZq7sLWQ19RVBHBFcZNMO4rN7Q/4qwfSrsUY
# DATA JGFXKaAZpZIVRA9lZ2OIM78B9IOW4dypZ+7SdtegnMmrpLxaHk0w1UVqxgDU8DQP+YhaH3bMx/q9d8MgXajlW6qxBUShWF0BLUdj
# DATA pYk9p6wz5M2jcahC1gnHywkgDRbjVTnN3UxyM9Ip9rVnpai5WzmcpKbDBdeBC7TW5mXgwEuxnHpjUODqkcBOQOBCOODmYIDYZaEW
# DATA bLnN561PXYcOZ6H4XGiEqVm70GSmKL6pGYqzyjlGEGOs9DjtgzRcW7z0bJj/MgE+/TZUhsRytHxl+jCc9xH33lWOM/P4FmKgzKWZ
# DATA +58IThhgXx5Yo8BQQ/n1JEU+WZPDA7zwTXmLB2UVx0c/T1PeR+bxHi7BIjqoSF4JxZV4lFLr5I0SHLYKzDKak9500ptOevNapDd3
# DATA 8jU7TYEuAppvcgpwmRnAVU0AnPSmk9500ptOetNJbzrpTSe96aQ3nfSmk9500ptOetNJbzrpTSe96aQ3nfSmk9500ptOetNJbzrp
# DATA TSe96aQ3nfSmk9500ptOevO5kd6sNxuDln9Z6c3WsD3svEDSm4XF553ENyn1iNyi1xeasS7XZX8p6obdrGL9hvBQ8S9+K69f2B0M
# DATA w85qLUMT0K+Pan7z03LHa9Y8v+bVql3+U2+WOw2P8HG5Wy83y+1uuea3PL9bbvterU1f6vnGaHU6zW4o78jn2W/4WZ7pfVmeW36W
# DATA ZVEWtQyjWW+Fq1KW7a5Xa7ZHnc64XKtS9tqfdimzrXrZpx9anXKt1im3y81mudboFqylFvbDWkHzsNcKhoG/TvOwsa4oDcl9X+W4
# DATA bYkwNqyi5G180On3e2sUGWsdr+53Pu20yg0qSb3rValMHa/mVz8tU1vUG1TCmleQVgzCdqO1Nm/NTjvLGyVsVXPXsoxqXi2y1ug3
# DATA WpdQauSup5UapRdbSo2Ul353F6XG3BUoNfphJxxYSo1Ba9AeZEqN7YE/CCylxlqz36lfu1Ij9raXt0EacrhWjEuwsXlIIxlblBCl
# DATA HNYKM+JG59se/iWo4THcyJLQ/tZaYpRfGU7uGPX3rfytnUtwiiAUtmP+VdzNcxANTQ8tAJ4Lhap2v5iwooS/MlHIQp00qU7o37r8
# DATA m1utajSNbGS7+e21Co8CFqnMMufLlkutBaz1Eo4bpRrPNQaNJ9dbgVSKbzffzukUmoZnsYXJkNOBdDqQTgfS6UA6HUinA+l0IJ0O
# DATA pNOBdDqQTgfS6UA6HchhgM59t1YWPUXZdAzxR0IzWvLxgT7vfhKqeCbLPe4puUhcwBOSFEz1LWz026uxJGN/ItqPuUTUXNVKRa6c
# DATA n4yQyII8WR2nl6P23iwK+6E+jYgzcogf9tAeeR3I7OSNOx3uTofvfDq8eETLHRR3B8W3824/NwfIH0SPpAuVyD9Nl1jyj+SQpS18
# DATA Y448WqSp6DJjOdSJZx+unnrGUVAeedXZ6SFSkZOZaTAOL0ifbVgtJfTIXZxujicIjdrnvB1z9i7M2byjhE0RHzbfh/ESt/2I/m7h
# DATA zCanOBf5w/fl44vAl23q4IIkka9tJolUtSkEka/hFOcQx7rhlDI+SGyW8Qi5k6ngPDhO50OXlaY8SxB4jqOhnGCO56wCkbJrQggK
# DATA yXjDkOxoDEBEE5ZYDh5zSbQiytNwZ162Sl7fsUre1Jyg5JN1hbwWjMErwFy9nF3qTHzBnLmWJRymFfWGiC7T06gpXiDheR0058g1
# DATA 4w91QUJ/kZzMR2LTq6gY3Q8uWC8/2lwv0qOUpSwGjEwyG5kGCc1JvSnNaT2MMywMCupWLEiAZiAT/wGiYZMKp6JQBkKClHVE6PMM
# DATA 4/3xUoObZ2gj/3VHG3k/XjCHxU8WR1l9aLbpmWafjidDbBqBTAMNAjNMr9AhWM1IyRgNCGqQM+tTxY1H8QIn3ireh5gQMLcCMyUI
# DATA rjsaBz81RB1PyT6bDYUXrJ/3t3DP6kFVaojm195MX5Iaej+Jj2EDVGaa3RyFRjqWN8mR0QSLPlg47k+9xRTF1SMMCIJZEBWyTGMw
# DATA 74MqmheXn2G/+WDHfsNGrZhbLMlaZmSYxAuwjy/AVDEW8JDwGVnE+6GKNRjokQVMy5EMpQzLbCLeQMyFxutifdwsle3LwtCQwWw3
# DATA CXeT8J0n4W7G/Q2fcW+cTD/XlG28j8XsaBFVVt7Vcu8OdehiC+v9lyiu2VbXka2U1uZQuRCM+VuR/mxlX6QYTD/GziF52XLa1zlR
# DATA J43v/WBlW6We5K+yy1mP8RcuTc6/j3PKXhCfYK0XZhwbkHnSBF7HF7KH+Og0u5vnlLfuRaJz2pHY1jNbqsR8c8DBbKDaAtT+8zf/
# DATA pGEEv3LkC5WdIEhvHo7HPHVRQhPC6PU94M/UOxKUFcxZLWIAFjaasYwWk55ursBLRsv5aKLQLANWnhscRfKzID8mI8O0GaRmFueX
# DATA x3seQdKlqJFLVFtJmBHOGTZAvQItMkOZdMVJkKxw6uYblEWNDHBkxaqXkFbLSsahNofadkZtK/bm1k7c2sklENtGcHid5Lss0DRU
# DATA PPpM5o665oX4HAfvsyeE3wYEcM7Ps9daVpZOBCsythzkruXWNGSpny6/ReMvn/3mK95ef3Ke0L1+1Axn5oJZYZADIkXJ+Fpe6N6W
# DATA jK9WapvXX9SGAjuzcmmX3JqHTXazKya/3avMrtp4Qb+/q/l/5/E8ZxJ73z4v2yYRk+3syjnVXLXyXd+abQVfzYKZ7ErlVS4x+ZC3
# DATA eJiukFoSUbCwe3fkTLDKs9qebAfVsksy/kQiVTUj361A7G1J4inFnwRbsZRWNgTYrNQ/TM3+EnQ+A27flWCqYWpmyeGTUTQOs3Ei
# DATA AlvtHHt1Eqa8NSsd1JvDjLyZ6YHVCicgrmxcka1vBHULJqB3WnkDJdVnRgPNHYwh1Rp7qFSLCd2P7cFZOswn3Q+m4A6eUQEinFMM
# DATA khkv9HLkGFLkCFeejEIB8NnAhZKBaJrHNV7YItBR8ZSYHUpoiKbTxYyGHsUfnCeXvs31/rKgZ0uEi+foPIewdbh+wxpcX5z9XPSu
# DATA oJz19em/KmkuiHNBi+vzVQWuf6HbvoRAl0hrnf6blQ59YoGtP9A9WmTrT2e/Ov3fRqXr9HO68Ut+1+/O/hsrdOGkg3f629MvTv+N
# DATA jCYYO8GtFwL/M7i3tm5AKjCJIe86wTjB9mZwDCu1pqAnpyGJ2ftoZJwK6/cJ84bL0oWm3S4p3dAjdPZR0MM4JbN1YcNmmwHZeS/E
# DATA DGGb2NZHdJfJkJPaykH/bGS4abWtQqtcn9aWqH0b/Sfekm291brzJyk1t74xb2BXKbEViLCVFldQC4RSGCevdU5zXbm01vsBgU78
# DATA TLluVkvVapW9BlUADVEV731yIAb1sIIFT7pGwQxrwXrn/zzoHSKTIkedGhEKNFf4iBwBzhYUNbTONbfNMCXfeZ6VeNa5BXC6Wc69
# DATA X7V715pZF/fqL0cw7wY9+lU79J38+c7u/Ea8uVhjruh2jO556kPXoZGVKzhL/KRKs90uJk26g1Qtmg2waNYDMg+wk7hEBY0g6UOd
# DATA JqIijCNoSU0H+rXDIBojXtkPoFXE2kL5YsHbBqaiJ+Tg9AJzNE1nKBJCpNRDdlXLylJmzoBU3kf5Z5Um3oo+IptDeIUu8plyPm3O
# DATA 8Y0pVvh4DrtghahZIAHYeMCSWQILUnNWnEr0YEng7REiZdEgUCfZQwGGYYp9iFE6wjpmgKhGX3RXUK5oiA2I/VE4CTze+c4qXDP2
# DATA RU5Ky0lpOSmta5TSOtcH7TTV2RE+39ws4DKTgCuYAzjpLCed5aSznHSWk85y0llOOstJZznpLCed5aSznHSWk85y0llOOstJZznp
# DATA LCed5aSznHSWk85y0llOOstJZznpLCed5aSznHTWcyOd5Tca1ealpbMaw/aw/QJJZ+VWnXcSzuKK5bx0ueJEmqlay9FRtGqdfIXX
# DATA u93NNV6tdxurQk5dnyWpVFKWuFS72ul2e+vEpeqSSD9KmIJKvaxlaUvVOZ98YK6TV5MadOvt1rrnm82dnu/2uq3euuc7jV2e74S9
# DATA dlArVsLEb9Q932+VybCbXTZvf1KvNcs1v+bxtbJcK9dq9XKt0S63216tU7OT5g2jBXmuzqAz6K6rQZYLK1h+u+s16jUyeLzaq466
# DATA 1UJypu5WkuteQgKLu5CWwJLeaElg1VutXtu/jARWNeyGgSWB5VNC7UwCyx9UB41MAsvvtGqt7vVLYNFMqEy/7zRp933ylfm4Vc7T
# DATA iMfTKXp8QM7oPmkMp8CnLrBOINGhlXWJeIvx40LIxPIBK3cHBdhvoHhHQfHsAe21i/PAdXM+HSXscJRQVgcRJ1yz2NbKFyK/ECBz
# DATA RM+e+Cgglz1h3OCaFbuiDNfaiI821HyEYZNolwkeq+wgbmxNv/j7OfWUf1ELxeG4Ym7ryebnjZ8+5zUbpnCbZb2Mge8kx7XNeDdP
# DATA 6wvGvM4mF+NzJ5ecBafz5XS+nM6X0/lyOl9O58vpfDmdL6fz5XS+nM6X0/l6yXS+YAvqhHw4OLRVv+ZYMuWKQOnuiq3Hi6QfwkDY
# DATA qg6jIYNM1THvNasAPPMRxAreTJIYeXxDIS90L4I8NEYnRzImm9feLYBpa07AELaEyUVJ1L+wrZHbYV80x0wi9J2Gio9fYVwj8Nx7
# DATA Kzv6Tzh6ma4ZC/YPnzBGf5zlBlsth9GUqkOpmjGNqOJ9OLaSfx2DD3VXhFRLOMc4CeQMFbc63trDHmWaX/KLrPwpQl0aanAS6r3Y
# DATA 4FPvBGcWFfqk3ziDZNZc+zi1U9Y/0i+vbsMd3IbUPlm57mYl23+cy4yQUZk8aJJG9SacBkQ+BPUfPjFg/uNXTOIV5I3eai7corEK
# DATA Kmx0jXp7dgzyttyoa4PPHhXLq4prjG1rf+Fyrmu83ZKhyRxeTwkxXpY62xMM3Z8nY5ry/e3fyldsBqSv+9/5jnynR6lOP37lTZZ4
# DATA eGX/8QbkrUA3DYXp/AEj9j1pVEdx79gULsWm4FgUvtksChdlt3+m7AomACslErI+i8l9HsDc7r2nabi5pHyQdQFqy2hzQd7QZ/cz
# DATA 5gHJJR7a9uAD7re8zQuLQhufylWHgAWr72VP3UZONQ8hH43dSHBvlJgUFQL16u3k9s8d2cQLcLia/3vFygl5Uoyr1k0oco2sVU24
# DATA KEvWR0mkoFs0Za1Gwm4AM4Yly/CAMHNZCgR8AiKzyUI4HJYcpy4ZAn0xRmU8bCjwkqkw2lucHuA4CBjRx8M5iyslIYfRWYFLCW4x
# DATA 0Pd4YZD5xqfhI47xKmaNc3WMvhnn5E0KDtw5cLcTuCsw5TjOLMeZdQFUtxE6XheX1ttC2ESGrebyKojAZp4p+9w0Y+NNkNyryIKu
# DATA XF30O3onhmYc17eBNV0iZbjMwbIcwTpV5HjMEW0WQMBaMXu37yDEdIgxTT4dqAsKUcu3kvzhsLi67ce1kl+qf0JOUedoA6W8CqrR
# DATA u97mT2yyeQlic4sZW7OHVhSAfZZsOIk93kqyRXi4IcAbuoeFO1eEgjeSyZsYVmY6Ly6PPKY8Qi+lMNI6irOFITibSa8pKQqz/xoc
# DATA Bw9kiFVsZlBY0WFQdBNVD8z3djLNc6EJa1YAkRY7JKf4schhgvRMJJLGSxUINd0dDFdCwEVPn+B0F7tO5pyywn8VzzQXPCJh5EV/
# DATA vlAqTONogou80QiEVSCJY7ULcHelOisFQ8imIjZMzqYW0lr50CnmlnqF34QO1ZzPWM75tPPfDISauRkHUR1E3Qmi2ljEAVQHULcC
# DATA z2dN9vperpNM4ejm0SQTZXogy6RMgFqyVACldN6bmgYRBIs4vsPVRb+jqwxi9tXg5WS20OCI8oUtZ9Ol4YPckcGVs2tyI0pQZAUg
# DATA dBRAQJ2V+n3I/JYYPNZE69SJ4zVIVfYowMD4k1IHUkhG/5iBK3OFqScgOR9yOip3sufGDEubtYrMxgcW/ZHPeVxp3WGGRPupFciI
# DATA nQPwjhgY5b5oG8JEj9Sx5M13WTy2IuNovm5JOUyjIy77G/xpC3bNa4PLTgIbsCg1802wMdfG2F0tnfUSAuy6Ni4owP74yWYFdqlY
# DATA UWDHJC7UGukqaL/USuwfYssolTxZpLLdiy1wytypikgXcyAoc+oV6AibMAJsoPB6CwK6ijE16le8NyImWF0w0a43iVKePcpeF2xX
# DATA YhVR3gQi17i38sqwKDFAgohelyh9tqeWti9Y0AUr+D//4Q+bazhnjVLRTOmahEL8i7hq1I/mRvKef8nUl5j7lkC1cKnGM33qfk7W
# DATA ljCPLw6vziPB5/eHfCic5gaTXnS0gO6jCv2W9HAnUlGi/hgQ2GcK32jAv8mE/Spq9JK2Okl3s9X3gomYAqiss6oTa8EUBwy2ss9X
# DATA WG3BUz0O55DEkt1N5mmPZTwwerHQxxLSsqLWNQUzIDoEoT/KDo2e1BRqg4LpIM/e/P76QsYnWmeceyrFp4twEer6ewczOEzaaAKd
# DATA MTGfBBEHc/iCOm4eQgD6DemQvCYhhpNmhsoJo+qHOFrA9UkVOEUIiROay1OQ6Q2hokiuEo12JaZnhvYLVuTbW2xPOQmpw+IKpTdP
# DATA gmPymydUBl2ZH6ijBCNFkB2IWSaEYcJBqkABjXLTOQvHIS3gEpmfUEeempFBjaoTGjVSnktGoHi0llUzcbl5pOjcQ5r/ahZuYL9n
# DATA Wq8f7lqvH7ICn7VchfONWe9Wy2FJeIT94HJAhAqSKpcBb5Ox1xvK85RjFRkyDIdDrmF7HAh6KZNX0wyNwztyjzJnjKaC+iIMtj+R
# DATA 3ayFCs2DBNmzaIMEc0Wqh3Ct3l2oJ3YcbFG7/mgg6o9i8GcFiJdSS+qGeCkW3mwZPWqJ0FbQ++fTr8/+7vSL0/99+qezX0P37uxn
# DATA kMSj/359+tuzX4k03u9OPz/77PRL/D390+mXZ79eVdSz02GtvJ+xGh+e/frsl3jq9Cu6yHp7Ir1Hf//o0S1fnP0DPffns59DTg85
# DATA 6CXhSdlI73119gv6+2v8zIp7f3TSei9CtEYszdablynnwwi9dCrbgqHY8EMTmxHme8AxQgwDMP0wUpD1Dfz+UG8nScJ+NFOYK11g
# DATA POLePomZrH+rkt7rki+rAzkxPTtKg9q5aR291Ta5Pik9MZ1sJfEDMSWhPCnejJHIWnMMT65FLZt3VM/UoQuqCpkw4m2TcLpweno7
# DATA tNmVS+oJrOexnIceRJklbtYjAKFHN8HzPIx9mA1LZK7xiRL10QrnzLMm0r986ACNFk0mOKMDMSFqbCNGfCH72yIDXOxUz0pi7/xC
# DATA OI095+ef0s9rSb1LufeXZAHmRlz7NXj2nRz7Rfz6zbh1McliDVjSes+y61yHkl6xqHpRREKqAdNNFjxiartE5H/FJ5ZEFEsWZ2WN
# DATA VZgsjsN5PONnwpQPtMcEl+ajeJDuIpP3AepQlrGKOaLqRYSAN+5S8ScRNpjEhMqwZ0scfWYu9M4gXSQQBguYYJQqmeP5JR22T0L0
# DATA Hy7RkltGeHBECRCBFVaq08aQBmOR++ojWK31zJwanlPDc2p416iGt4v32GmusivYvVHcfhnYfhWo3aniOVU8p4rnVPGcKp5TxXOq
# DATA eE4Vz6niOVU8p4rnVPGcKp5TxXOqeE4Vz6niOVU8p4rnVPGcKp5TxXOqeE4Vz6niOVU8p4rnVPGeG1W8Zsvv1duXVcUbDrvh4AVS
# DATA xSuuPO8kjJdTfat3LdW4erVuVN9q7XZeN27Y73RV3VAGI/KsJol6lkSjUc3axhe1PTk85Xdz6bUbfr/eX2kov1nzfN8f+e3qca3R
# DATA +LTc8rq1cq3e9Lo+/amWO/hS7vprWm5Vmq/pU2rN6qjR+rTd9tq1coPsoNY4R3XOJLYiE+e311ZAx1Luo8xbxllvZhVQz733W42+
# DATA 36pXV7Jcb1W9WrP2aZnK2iBrKbdrk2aD8v5p2e/qK5cuQM2/hNAd9wotdCcdzBK6azfq9UZjB6G7wbCVF7oLBt1+IxO6a7ea3VbT
# DATA CN0N2v1qzxK6a9fqtUb7BoTu0KXK2/GGx+7FurWoD/e9kEaBKChJwoXFvBWpuDovmGXLZfmkFW5ZCVLpGloJRBbi/XZa6yLwF3Kq
# DATA Hsfeqgyc1DNqCWxt0U1YdTWTBpbnJeRU2iJdt36rQFHRblVmbW3NGMenV7+q29TgdrCC64IiTtrNSbs5aTcn7eak3Zy0m5N2c9Ju
# DATA TtrNSbs5aTcn7faSSbvZYm5SbD6wdVeE1AY45fbK/nflGy85siyXkjyL58FY7kePuvVuMB9VeCa5xxf3b1EN4DgqvUcF0WbgmFnM
# DATA +Pa93Dtuyzf6MeVRZB6/he14ezU7lY/kMJmVSPGdhWT42ZUjZ1pBTKaA5kiHO0TtDlGvO0RdOObjjlO749QXPU69hfj2uo5ZSy9g
# DATA HAy+dlllNcesnyGRx02oLgzU8WxlGfjq7R3tK0pb3e2mHMDICODVU9nYpL5nmgV5LYZJxAR0TSXbwLF/WXTCFgtei/r/2XvbHkeO
# DATA K9/Tr/UpcmZgdJVFspkkkw9qVeu22nqakeS+3W1r71paIUkmi6kmmRSTrOqyLEC27tyZwRhrYHeABS7u7mCxC+ybfaGxR9eybGle
# DATA 7Beo+grzSfb8z4mIjORTkfXc3SG7u8lkZmQ8x4kTEf9fyV8tfCvjKaSYzbCGYsChasn/U6KrnzfxNRdMhP36sgg3rQhXNo8vD6qg
# DATA tHE8OJp05ZRIqocy3V71PceBWIihb8WwaUcwH72VvIf7qkVFRjTo2cU93Gcrj4cxBnhhcqIPJL/Tg8om+hA+hp/yQIe2l5JZMi6w
# DATA T5Na6QBe/8GRByVNVLIYvDwxisRbL3QuqXV8bpyaoQqxS0FQgDBz+jrATgKjR4Wkj4Mzf4JrcpROse7OUyqWYBqyRWyJAOA0OCsw
# DATA 8jJqFyfJPFm7uWOLAcBkQ++XJsNId0Tv0uzlADOkPgMwuH13sDtYJQjRzvqa0wENz8/BYgeJdZbsekvW2a3Pud26LRT22uWBeMHc
# DATA WgheNPoGOUlApv6kLLqt+AdtPkYKU2QtQ/XaVYWeEQWOy8CmLiggXTQ5dYma1HJ46mZKiHP1D1lt0xRYRPr1CdKqhnVWbc8UpHlP
# DATA j54IzVKBU2l+KttiEeZZ3aOcpEvoYaPEbKjsM1Qw+pBGylBCYFKT8gaKQie/yTcYo2Regpvj/JDFXiXKEWWxjvE7ZqIW8xyQoip6
# DATA RtN4UmBldo6NVmXPWWha8d7GB7BBiqDICsARjDXRfoCFufWxfgToioo1b1OKujrib2iJqy7NbhEbSgLnXoGnfAXvCJtlRdUJPcY0
# DATA 2Y+gYlXyLKM6YWXRocegAkV9WRVd/cLFGL9AAjZ2n+QsTWdpLrM0c+OU85g6j+lpBur1C1NKDFKlrDhJkiGr1HGDyOQpBwNpKktF
# DATA EkuqnhfEWVGQwQi6c2hGWJ9mKhh7VjxZvVPtipcRt6OAvclWglJ3lDaplhs5TPR8Y8ZuwgUcDrCBQQSyHRRsEyiYWFy2abXqTuPn
# DATA ZrqL/rL6fq3SybmqPq++W8t45s2Pm48Ry/JvS46L/4pfX41y0YUhKJefjCLqTMbsWiziyKK2DLG+4Qfevr2SUamV6YJyI34QKQIZ
# DATA TUGwVW5wVCC7HXt/21Qvevg6xXiJkLGHJMWah5zqSLmHgLF1GKZ90VLVFjpdGgzSi+DgXEn+PT5MOP+6NE6N87lXLedzr9a0cu8R
# DATA L9Qg2dzXqkyCYimAzlOWoxRpTLlL/MKDCPgibNb11CFcESq9gNzKtcHtMyxYnWFWg5Y8e4v6VIrdmxOeyo5lApPlW2Wu1lUbgZVv
# DATA U5hSvEzGhlM8mk0x5EC0dJCfWPGIwbAeqnk0u1IUPDMJO8COxsENyLv6Fnl3H1VgIrIS2fpgLvvmql21Up7LvgJPpdlE3ZeiSGme
# DATA KkqpIPZJa8R+9O4kPMRWXr00wHqz2dLAefLM7sO3zLL3VudXNhoohF/yJNTWtc6kN5lTIdwIoPuEXnhANocx08nCfUINb6DQTl1W
# DATA HR4mXSb5eX2sA3sPRSiYmVa4YpZPzKpMSgM95Tpr8qJFX0S22YPZ1jWtsjrjsoFRMs44BvIGms7DR7iqvC4jz29SDevqvAq9ap33
# DATA DFFFxbZAdiHQdEk5YsR2Y4w817XE25/Fiu/F3FjlvWGzkbec31SE1/PikMgwXr14ColZm+P1fx9/c/Lr4++OvwZj6xvv+F+Pf3f8
# DATA zfF/P/6a0VtfLwK7/nf66V+Ovwdj6+TvcYsnSK7jfzv+E/307cmvTv6xgHAoTArrO/rtj97J3+GnIt3xDf3+a37TN8ff0Zu/PvmC
# DATA 8WBAdikC2K/p6x8pQPrJMbueBZdKBvVDlzm0eUDSh6QxfKDUJDUucDLrTFn9XjoUyrBoKvDFA0z/4qG4IKXdwoXaw+lzcACgUMJP
# DATA gcPIG1F5u2dHaeQn4WAtxusNrIx3wyMTU8fxsn0tqoO4apDXklK5PJKXqoXZktEjVS0HMcVzcjR/v9RGffM7uUp6kTAvuAxVTEQL
# DATA X3bmRzpeDui1WdFdONPrUZSBDjIWxASQVN1lGSoHl5yXorfBXiCREWaogjlFDM/PEb6WvLfjrp4dU+8m02txTqmULpC9Tq+Mq+2Z
# DATA xVZ2XWiv01Ph0F7OHLh4c0DTvs5mBbwQqy1XZQFchgGw0fi/5fB/NaO/VMyFXLCgXzesUV0GB2wh+YCaYm0oZc77+pQVuAZC9YqT
# DATA MJ/Od6ZqawRvgWCRkDicmDfpoDjlsuCE4lSug43IYI/Z1wt/EDbgpHC9RZNwUFCWHA1ocXeG4ou6XIww1iZUQ3gNuZthnjjC2hQw
# DATA O0ZgHlCg4vKAc4raOFwz8ahIWcwgdo+si2k8irSjipfPEDqWoWG2FMRmoReLHWJAUI4S5ihhjhJ2eZSwDYecjeZAm5rOVzsNOMss
# DATA 4CImAY4U5khhjhTmSGGOFOZIYY4U5khhjhTmSGGOFOZIYY4U5khhjhTmSGGOFOZIYY4U5khhjhTmSGGOFOZIYY4U5khhjhTmSGE3
# DATA hhRWa1e7/POZSGGNXtBrP0OksIWl541QYXa++IFX9Zv9oN6ao03VqXdsRstoU9Wm5BCXkZRBjRUphZTl+zmlnvmyq/h24dVz+W/e
# DATA mQs9aPmXGHqrngVea+UCl1RlgfvVug0BywXe6jXb7d584PWgdeGh50BvNWGxCaTMr2egt6CZCyAKwrBZXWgW9Ljn+82DWjCoND2/
# DATA cQqBbHWdaJwBQMaNTQPIpN3mAGRB2KpvACDLXQGALOh2euUMQFbvBFGzbABknV6n0o0sAFlQ67Ralw4g0w10LXyq5AeaQpa734yO
# DATA eoEg2IQ2lg9C88ayflzn1IIj03q0jUWZJc9suixQqisLpGI7HiqlJWvCPhtEuTfnPApiGeA5nr8Yb5IfkJ0Ak2qJR7JiPJKSKfPL
# DATA LEsW+oKFF1Tu6LkW9d5+ZpfMRb/J9twyLlqr1crT0LDKvJpSliu3wlxZrLF28jfO+R6M+9BhyByGzGHIHIbMYcgchsxhyByGzGHI
# DATA HIbMYcgchuwFw5ChLlAo3UFUiHiZqLtXLrDTnT+NyeyO0r2ff1SAQ/Ug2mMLtoCO9gF+2kOVvGMqNJ8ug3U02dn9LO7tyEO7n+mg
# DATA qYXCBAlHnag0Igt1t6hedccO/g6rOuuDGzsSvd076Ao+vPU4O8bWFZzY59YcB/sI9fulFHHsY817kX56ipLKSh40MZ7sqN4K+sSS
# DATA fkrAqPvy3ljt3k9/BMPuDqUPgb9Kv+1+xk/vje/wmQyKE/34F3yN4rE0NbkEm6y/YzL8jtQ6TOi50Wc1jPL8TaXvTHmvkHD65I9R
# DATA fvYe45BU/vzlhKLPBA/KjziR7BNb/s7nq1/HpLdOFA92diipRaR59zabtoC8qSyhmFCSTb2ghsSpL7Ebd/ezrMJYlyXu9n2UcTYX
# DATA L6tBKpbIVckhNRbsfpZlGIoOxRlTNsavKnIeS7ohnfHLL+ubS+MZmSafqZi/InfilB3dV+CI0MT6A5y6+/cv/kmdaQQ2L37Z36Uu
# DATA hiKxEHzR310TNo5H2mE/xHFJXv5YDP3zrC58ruoITyZ1m1ysyuqBO7naf0fq2R5msLrqWTcUKkE536Ims5FICQuhj6sDtzK68No6
# DATA Azdr8+qpCc6QnvYUl6/dXVg1P8uBuX5mXZN4CJXVrD2oRCEqOklmDrgkWnwGJR7QfMj0qboGmsdkrNjNRZqCPYxHNF1cFihW0uih
# DATA aC6THDPG6UycUWfC6Us8//oS25JkboLuBK+s5Pz163Ey7+EQPIgcEF/VB6fDfbxqmgyTCc3M1jJlbqJoxbNzhPsySDOLGhsXjZpZ
# DATA JmJyRtaMl1sikirNK2x3/bKWBhbMppETo5epWyDgKfUkE/mwhd6fkFVWENeTaNkj8sbyltW8ZIxZJOB6wnrozyZTlvqK1XvHNPKP
# DATA RD8hUVIfRsR+jdDHacqjz9ER/VzDcSaUM6E2NKHm+lcn2uVEu6zhd6XxdRPEvF6fxWBq5WWrjJTXW6ILZTcljDzjKEFDO+wnuRFK
# DATA EAJ6ACt59yBig6JjTZ1Q5sIKPhY9oeYYDuIeFG8gug3ng0hIjaKoqzFj2/JTTEQV8EHJaUNavbBEScvBUzaBpwwTKTrWu1ef1wFR
# DATA JuxGEwl8+bz6buz2EW72ff60+k5t7ii+EH9+FtApdu5tqZLfhOG4Wic/K4scy4K9elocn2dF2ciG8WuSzPb7WWP4hGHvLOGhcUmz
# DATA ERmPrEWVbZhGez5IYta26rB56OkT9LAaZyw2N2b5XhibFIf9aHoRlIFz5F+wXf79OEqfeOxst9AC0MZVcCeTXpaME1d4yjxD23Q4
# DATA DAdPKK+0fCCHh9tmA2C6GdXoRSMuAxZvwykIrzubaHFdGqQuhmmRNcNt4QyV9fmWtWrJt9dpjJd9f8zUmcWm9inbiupcFK0UMsTq
# DATA 0QgsC8lLlqaTxYRU0buidFry/oaBGFGnP4o/nUVGQZEqKU3owEqY9jHt6IdcE5GvU1VxLyA3s25q27w8pQ7qXk9y8gOqO6yCqKWa
# DATA DYbUZBKlkasQW6gKNWqQ8GThdp5ACnLOlFW5F7LsokL+DSI1yeRsVxpyRtS7lx+Gr6sF17drwa+HA7Yj1FQhslk0MA44Q9LZGBMw
# DATA SmA4aR+puUFHdBZlp3PJ45Ua5C7LkU8U241yrRdFEFHEVIssiigdR52YibCifjk5Yj1DMwkfRYcXkYP22LdtBSyvz8JsKFWwFVSu
# DATA ibmoKbg07Rpy14bOXpF6zDSsE4LKQxl1SAY2THXsoPD6ZBGifiHLWAWUhQ+pUkMH8gBbxdQemxsLVXmOXBtZEM6v4fwaG/o18jXN
# DATA uTWcW+OMa0IrXSCXplGuqmyO/gpTnKq58W5cOytjnXeDmYwrOfa80ZuXObD7W51c1NfMpJd3Ndgjp7miZ72cS9n5SOwMoW9Jryem
# DATA QdgVuyDnkOBdLfQz20im19lR21N2lV9Et/ARb+jHKyRS6mnTM+rvZp5fleObGAYmZNyT8cJn7nBxGD6VO8pyTi4a89G81b4T3iTD
# DATA KbHKdOOoqqdNVPV3E9XKqVH1mxtHVbb9ILL86bS46duz2JkrJn61ZdHzrehV1sROrQoaf5acC+DpH3h7t3mf4pBMbLmRzY/J8O6r
# DATA Iq2QZSGOhdh1MLuUq3NjGtynchz3tgSRVWTjm7Hah7m0woEjJhFNBruWqZ1T+P9PZJt29ASVJuY9jJIGpCNThsOQhnfAdsb0KBlo
# DATA mIEpKlA2i9VASkUnVJMtoaSavb8W0hJDcjIoMsySd2zRW7rgYSZCE4UXpeB141/8IsaQwu6V0SyFIH96RLZvMkwzL6ods340GJ+y
# DATA cDxXqtnise1XzZaBJf9lzxY9/gAfshI/U2CylUsaZTS1qo/YsFxiL4ZVbrEOZxOyicmks2mH/43hhV+DNphnEJ78Bn8v0g7/6/FX
# DATA zCP80/H3x7/3Tv7zyZfH3x1/e/Jf6Mnv6ZPiFjLjEMRCCZxD9hiI+BUwiidf0A2/O/kHeuhb3Pb98b9SOPrJ3x9/D1ziN4xBpCAd
# DATA 8/BZmGGY6pVNLLjCg3iCHKVnCspfyR2ORmKwcJKhO0uEySJ6QKUoNAIYVobgQT2pNnrGcdSh2fg6uOFDvY2BBgBGqzm0oTWZ0AV2
# DATA 1XDDhVK5PLShqiP6NnA2NHGHf1m4H9tXrA73UdJTe1ouHG3IEciBDeOUK7vDGm5WbBeONXzj6XiAXibUzpBh0p0NQpDXkylr9pS8
# DATA D9D3c9+V7fPixS9sjKdnzf4nisNsyD1lKtug4EJJpqFeywpHgo5ZABqeXgVXWy3zLeu6cIanp8HhDN1If46RXnMLzzLAvxiewisb
# DATA 3C9+bN9oaN9yZL+agV2q5VweWMzC62o5lwEnnEslVgBAAlKcv7hjJVafc5xPUCguTQWVA21Nb6JOUTy8+Vq2FWuJblhJI/aKzufb
# DATA hkRC42XNYpdOkw6vOPJ4rFFxzI/jWtKlufYoNdGPZpPEC4eMf+MhPyKzIe7EWBrP2QQ5CyB6ioPFCLwbwRuldlSrtUKyHqg434vC
# DATA FBFi264zhStGjET26gilTtbWVVG3Z0dSvxyt0NEKHa3wsmiFGw41G01tNrWMr9LGP4uJfxEWvmMVOlahYxU6VqFjFTpWoWMVOlah
# DATA YxU6VqFjFTpWoWMVOlahYxU6VqFjFTpWoWMVOlahYxU6VqFjFTpWoWMVOlahYxU6VuGNYRUGfq0WdM7IKoy6PT9qPEOswrmF561J
# DATA hYHvVf3yQbHV+tRvFKsNrxHQ3/1qUPm01vIqXr3iVRsHrVYulzp+u9rpzWPsKKz6UoxdbYFsKCf9BODXygP8gqo/R/CrNbOylmNr
# DATA GcEvakZhZxGcaPEBm0Eu+Eq1lQ++VV0ZuklmLvRaOVgTenCm0O0SafperdY4qLWG1LUWa62DWmvjnPYXYYQN3wv8Rr8eBHOhdIJO
# DATA u91ZiqLcHjso7UZjB6UJWtjBejdoNrqnYgfDXrtXz2EHu/R3t2JhB7v1oBEY7GC706m1axZ2sBLUmtVLxw6abWoQ/t/faL6+htsn
# DATA 9q23YBdpc3zubWagVFOvtyLqbuKwIPFbCjAM1EpcZYHWh4XFhRfMud1to1EXSH7eTeae58MO8Oryxw6TrdONcyjQphMyRYzcfFB3
# DATA w3lDxcIG5iNrby7QI7pa9iov8/bKYko+aRX4Pvkv9ceeca8nDs5la2E+T9aYLWuTzPaEAw464KADDjrgoAMOOuCgAw464KADDjrg
# DATA oAMOOuDgCwYctPlukmzxYggpjY+KI/q7P2qWX66UCzSzVD8dchHuypRNY77ekEMyfNANjexl/hVcus4QAUfe//e/ea0yvnWjaFz6
# DATA kP4bgbZG4d7dK7/24a0PWEudz9HxQg0CoR8liBJPeSjCEpY5fIO4eO0j3Mt0vLCdIsRd8xQ+8bvesY+ySeq8KJ3Cjxy94v37r/9f
# DATA RGYh7TvVSvllucrinugaEKRGmTmEmDvbfdrZbnem+3k/070tKewmnPWec7Gtx4S9i6Zhnih576Ha29ouS+Fg13o6/Nk5GnkZFLD5
# DATA w+wXzQBblAQ4KwEs76/VZ/XfZWqXVAR5TS8yujY/husx9LoJ/ZAe8hntB3BComqxFFA/jCcl71E8ZfeTFnyXCijC5bOxHE9WhZs7
# DATA vh9mUkZjiDYmPT6LnInmzCncLJTzkwimcmjkdmATXb3SzTWdgrVakDOGnDE0bwwt9KhO9MaJ3pxmRt0MMZwHUl+ZaNFNDP7ik6Rt
# DATA FHEeGu0Gaobx/kiRv5SGmsJHTmhY6EDcooebRUkiDYFfhXtU43F4Qz7Ld4gODdyQA1u7ZYlmysbgr8dQnYF/LFOysXkw7LsQ1Q6H
# DATA +9oM90VJgT6JSvqUW81q2Be7HUUWmj+uvpe353LP8pg/PQvwLisvtuSuPFrDT9K5KsSV+2gVVLpiWwlw5fFhImJNyQyCMSHkWASy
# DATA MkRL0RKJqOEhe6FElknMQxrXDuBF/gXkWSbDvHqRqBSR7Zdk410IQRiqHaFo1PfYUNZnTqXRqNnBcmHnRQFos/AmNkmWQJNjWsoB
# DATA YwMWlDlj6AFLEPp8/Kszl9zDjUvuoRwwFytdF927sEXQEYbMBqDi2Ffq3ymTvqIxq+MollAeHYbiY0kfUfumIpBJ6j3NZ4THUO2L
# DATA 4t50EE0VWGCi4pKOk+n5iyyXsqsrs6w32bLMfrKOVqb6JSmzn0CACPnYTihCNiCKpYn0OooWNNsXRhblLnXiuJj0yBoxPK1edCia
# DATA U3pwm4okPO6UxR0u6UOmvzFzxTQ6Lv32LD06f2nl0/QMFNf7GxfX+yHA7byYQX19xqNK+6KlbxoD9Xr78Ic/iY7E2m+HUNDy+slQ
# DATA GhYmByMOjTXqRh4V1AS0MKBywKtiB3wvfir4OIYmZIU5L/x2/kLLp+zKCi0bhbcss8ery0yP56pXFOVAXMvKS/wR2IePYYCaUCqs
# DATA wIE4YlgeuaPGCfbGefe4fHuM76JOCCJkGPfE8sSxKW8848NzLJ4wAtrlAvq9LO43v0Qqm5bI+5FSrsPwMVU/KcKlnA+K9AAjzUms
# DATA DRHqSzw+3oUWcCSChAIGVK2G+zeeWSMAmN08lMWpNlJQuqJ/dwFtZjEhZyqmqyXMnQtj8iL42awgnKPNOdrmHW12lXI+NudjO+Ni
# DATA 40qf3CUJTsuUXGZ6GAFRuWFjGhfbNUINLok8l/Nk6b0nsPd5kzWWn5q8b4Znwur3U0BnWSimu7IuZdS401Bn9Q05bIfaW2bAXTwv
# DATA ULv2djrDUwF3EkAGuFPfLcDdUmycL5c1OK68MeROdvPAXYgPwhgTCjJUijmv5hyI6oHMe6hDWPDZNcqM/cK2du8QC5m8v6hRXu3l
# DATA 831+5HH0FD1R13qKflnzWI0fe5vuPrKfqZXXuAlXIuq0aYrdtGSpTZ9dSJ3tujvsUyjeJ2R5jqKjki35rHSdpROAQ+gw8XxuaeFE
# DATA weL0hrUxTZOU6Y5VZ+osKE6YXvHATUEbd7w4NLhvEY+9cvdrdW1+sdp25jHgkgqsWilzvbNaOPVRMw2/VHtyO/maCr1pJcNOoWgV
# DATA 9gJZ+E+l6xtRHAcyVWTV7PFsAtC7LGwnKeunWgLZG0DknhPjOUPIUS8SdSZhb2oh5N7T14onf3v8/cmvTn4NiNzx7xfRcf+8FP9G
# DATA X76mp748+eLkV7js0T9f08Xf8d9fARxHV749/urk7wwS7pvjr5VCOhS+xtBOpSHbYeJuvKnPlnnomTrj/XV4EHpvdGM5iyWi92pf
# DATA Cc9+e5M4GnWpA+Fvh8lk0DXWPzzfs7H4TuFKENfZ4Ijpuglc2kIRZadBtkCheh48FT2lhtZdi5B7HQIarDXh8d/Ck3AcuWxGYDqF
# DATA q+bILS+ay4PJ9Sk6TC7I4NRcX/X102By90ORBL8MoBxvviLbkf6lMUFcVxjN0WAcUG6zortwoJzkWchmzgidm8yrzHRKGzZqMjWU
# DATA DoosF11ReIGPhjf0u2xt789CahTTiPq2H8fpkwKsH3r6/oOfeuk4UqQMHH+ntClVmBnbQHAtTjegzS2vo6tNnKVt8KZg55YnxqHn
# DATA nPVwSdaDxtKd2Wh4IVyIV2cwXJK9sJG5sKW1cHXGglTSZZlhDIWb2dAug2JnZQNAc1gk7kZjcKjIlDEDtckhns2vyJZOMhzO0F1j
# DATA Ae8dzCA67LBgSZGU8qUT2SP+JGIHhXj/kGGp2mxPIz0VGV/vxRM+RZumGxPuANJKlW9Ww8QoQw7IIpyIn0P92qO5cswHHHhH0HvJ
# DATA JzSieZy8DmVg0puWvIc63nJAQcHC5p3AC3aLnBXQCDKjacEkM+QHdHEgHdynTI474j3mtI/EXcN7OaMRc3RwQh6tCyAyVSUoVx3z
# DATA zjHvHPPuEpl3G45eZzrYtc4sv/KZxkV4VM86z3AAPAfAcwA8B8BzADwHwHMAPAfAcwA8B8BzADwHwHMAPAfAcwA8B8BzADwHwHMA
# DATA PAfAcwA8B8BzADwHwHMAPAfAcwA8B8C7MQC8il/tVitnB+BVnykA3rIV6I0oeBYvrpLh6OQ0WpbvjTmF0qCZy65a0GoE0RxZrVKh
# DATA AqitIatZr26d+dXNSrtSr5791ZX6mV9dbTbate7ZX12tnvnV9UqrWmuc/dW18rWVda1xbWUd1K6trOv+tZV1rl23mleZ4bl2vd2r
# DATA z5vhuXa93avPm+G5dr3dq8/duMrXVta5dn21ZZ1r11db1rl2fbVlbbfrSlC/ygy32/WWrz5vhtvtestXnzfD7Xa95avP3bjK11bW
# DATA dru+4rK22/UVl7Xdrq+4rO12XfVrV2oqtM786vNmuN2ut3z1eTPcbtdbvvrcjat8bWVtt+srLmu7XV9xWdvt+krK2nY9VMpetVHp
# DATA B/XyQSN4m77mnQ6Ndj2odZY+Vqs1+LFqffGxGhwdjW3MMTUBseDyfj0XpN+sViuLMQnKgVcJgn6lPKwGXrlfKc/lRjuIgnZjKZK9
# DATA eSaaejWjqYs/x6KpN8thFNTzNHW/VfUrQY6mPsdXB029HbU6vYymHlTq9Vrb0NTDVrsXljOaes0POpXypdPU2RlcbPMmfePplMV2
# DATA jUXPvK1NcVjbz8wD0c1S3LJlN71Ro8EbNLE9k5noi7sd6/Czymv4INhm2zLq1raMlUB3K9T1rHUpLuW0DMyyi64RfCyhH3aTw1da
# DATA 9CP+lD1Vip+X6FVDuMBWLMFWFoJbn4dZgJ7aaqr3r8mylfl1vGT3gVrr1TXMLAOovaCZp7swd6Igv7xdXg1bt0tqjTt8WV1jJzf7
# DATA 1R1U3UHVHVTdQdUdVN1B1R1U3UHVHVTdQdUdVN1B1V8wqHpmMSrthp1dY99Rqr2Hov2RCX/cEWIVd9lsKw+OGFcuoiLFYdKN9gRd
# DATA QRdlmy0adXZNRCaKsEH2KkFQD/gqZnkim5buaTY6T40V4lz9hkapAemIGFwQUwiz7TUl8HioYCPZL3V5QTLtImQuTHxBNee2UUpp
# DATA qI52yoV6bRfGEQ6q7Nz++Yfqv1f2/uov8O+Eg/no9n6BytXitHPZeotweqgK7H12EI7iwSB8pVIYD2Y07U9fqRYgGfdK8PnPOSo8
# DATA jTVx+Ujj6R/N9vejVMZFFiDzHt577xWDje9E8WAHb3h5Pnt+VPKbTJN/K35doPWvs/xPpsM7F4oEIAI4NMlHEJofP44FKu+XKjpI
# DATA dM6KJYJRQQQvoKknQof8QlVnoIk3hTzflMxlXYNESQiSLQpIz5mQacjS1dfWmVOcwXFvhSX7mZloQCJtTp6Wns4q+e4djCxwXM1p
# DATA 5EDsQyUASi625A3HWAaCvyzkBTqcTp3TqdtGp25OzMUp1jnFuiWaP6tZFjdFyc4bT9BOWUMrHycjZXcvL+m2P4M0LoSZVmm3KbDF
# DATA CLzZuBOroDG/YzVWLVbFNNp5Sbo8WmtBjs7c16/cfYChiboWHXHxhmu5qZ/JuK0U0zLyFWzghAn1wAACdYNlnCKr6E9ZoF6CS6Hl
# DATA 68mYr6e6dyAWC60ppTYHxJZnPck4TyhbUZwjaONTUmIY15pDyEf+kh5HJ3oKiJrIeqGnMg/TSLVKqY/T/WNlF7HcXqZ0q4ZGnf5H
# DATA xpDytCEFxTrgfUSpmObDQj1RORSzjkXJ+xlGzoVHOv0ZdIu1/pgyV0oeTxpyA63ggQWAKp7aQo4qnFkUZFxCoU96bvSxjFmJEWEG
# DATA FdOrzFmCdF2O3FNdvOSI6tW5sZjcmCZjxTbgupJMWE0O6mfpbIwRGluOoedMda0Tda3+fxo+EbgCrEK2ZzD5Gh+pQtWDS3gYHmUW
# DATA lQxAEnv4qr3HETsyddwY7BpaphiDiO0hh+tWPF2XbH4/3vZJQpnWxmAYcp2jeYNO+LvwoHiWba9VAZkGldcLFBoqi3ZRlLCwNeaS
# DATA Yym5sEtdeGzINkpQTidAZOg0/ElPMDJBOc26YUBnmLUyY6ox1U6bciobqM8ZJEfs9Z2HrIky2PMvcJaNOs5AdQbqNgaqM0dfHHN0
# DATA pZl5w4WV7QX+RYTZIGenSouhv6d9HpBgqygLNXuE9XoUCuumyi8/W2qipwEdrK0cgpvjLTJ3X6UOer6l6uNouU1ezfLcJi911Cwc
# DATA 8Ldl7WXxmJi0/k4Ct5S88WjU0dFR6kt3f7Jwyow9+GTzrBDytp7lL5yuOQiY3kijtbJfVzZjXytPc/5oY4wNtuXizcoq0/LAzOuY
# DATA jS1b0jA4abCHPaqnCwbzlTcw8+ao5eCbw1fM14XXZzFq/qLetlSKBWLXqYSPkXpxgSIyich0CdtkdSvAx1x7x+lXaQqaANyv3n00
# DATA FOA35aahIXNzYy3fUBGRD/KzFpYBB/V9HCXjAbXQD3jdA3mRzT9YzUwRF0UmOacTnjccpyEqrga9GWtxHinNUValp6OrJn/G2Mfs
# DATA QZenYqbJDAM7IWTGyVgSzFJUV6VKe03EHkzIiOxM10fsPq83eCks/iMdPXVRZtJsgXshqhLnEXLycMKq2cnhiKZs9FM8hBy6rqxL
# DATA Y3NfJnuLsXkBRYodN9lZ8We14uernPMzOz/zuQ34ldOFy/MzG574PI/DYNVuJObrKvjLeuWXfnjj6Vj27fAqOJkyUTJLta/1FJ5x
# DATA Fozp96xLBuDbPA3A7G8MNDZG/wfcDSJieYCxviFjLJtpwjxXWK2y4zfluF/NIFbr8DLN44+r70Wps9nGfvs1jOLFlPFaukkdvjFi
# DATA QhnmO2/Fr5+KmLaCyeeBvmjiWTutWIItONO86q+gfxRVuYA9IdReKRPWR9o8bmGn9ZWMN31adKubxpY3cmQd2JA6Buo75uKI3Tk2
# DATA anzazXPG5buJ3T0vJYtJL9PYUd2ASf2GRiVzBzGJeM1Ce6afXUC1WSuQDngQzkY0H8KCQDrNM6pN+ruA07DZxWsEFmUIPfsEZGYg
# DATA pKWXKXn3cPkgJnvHXiRjSyh62lGrGZ6sR6ijDj1FzcQGj1AANkcpNqzxrINnbGJE8VqFMpQmYazoTWBJh2PpqefKM3OgqN4x20SS
# DATA y1jLPWKQPItc5KzYJY/mcExLOEy8wjYPYmKmVTeJBB+lZn4eOFGHqGSUGYwM7UwV3seMQqdzsp+3WZMFzJ6lcQdenjixkNnH/+3k
# DATA y+M/nPwjqNbHfzr5zfF3x1+d/NYDO5t++Nfjb05+u0jP/qfj74//TPf9/fF3J7+lu4//QA//G937q5PfFDz69D09+fvj709+DYo2
# DATA ghaS9q/o72+Ov2GO9hf0yL/QLSBp/9Gju8Dr/g0F+w0F+xWePv4dReuP/CQF8Tv6+ztguU++cHTtmz8hpE4sGUZFkOUEkaW5U9xX
# DATA daiZAoQ34GVgXi1/oEaIUNu0BUGCsXOKzLjxIFK8MEW7ot5voqH2zAbLjNa1FO2HeIj6oMihs3Pzvax7uGp4tlUil0fMVrUqtWZ6
# DATA fIErZjp/dzsKs+76dfrClbEd0Vh/kahsCpfZ1bEeydTWioVJ3QvKyt6g0C6clH2/n0CnPgTEnMbUkbZfKYPZ7aSIktybULkt7AEX
# DATA ny9ZLNRJHUSDO4hrn7dJkX2X2l6qMJXeUG9O2ab+rbZgstZ0XezrUyPvsNduWD/nsK7x1tuN5i+G5/YKR/KLHMg3Gse3GsavZBSX
# DATA mmiSnu32vdamchmAapNG2R66KnnceSuPD5dzQXZSUhr2WSojnPYlDT1shOzLkq2sPtP0PBQy7aR/NO0PswKz9kKGOjcUshhD8SZE
# DATA 6vcTz0RXwLuaucyxGSWetJrlcN6Sd49/ZIHuVMjErOgsS1iqV0VA6TQZk7XVVxTcadhGhskBO7EeslQZQDblVydORZ9CZ2kHzgjH
# DATA l3Z8aceXvkS+9EZDykbzlQ0N36ux3c9iul+A5e5A0g4k7UDSDiTtQNIOJO1A0g4k7UDSDiTtQNIOJO1A0g4k7UDSDiTtQNIOJO1A
# DATA 0g4k7UDSDiTtQNIOJO1A0g4k7UDSDiR9Y0DStUo1DIIzgqR71V65FzxDIGmz4rwRPdrOD7hYg6BfL1cOqtXy2/T9F/P5GAWtJXir
# DATA puc3a/2gVj9oAm/VzD/W8buNrj//2NCvBV6FHq2Wi37Dq1Tpg1dtFms1r0r/p98axaZXq3qAZ/nFapOvVXB74FVbXtXH3bhc9lpe
# DATA rVms+PZbeSdknm1V7QZhvbyMbbWkbgSIT+PAr8wD2tr1tt/uLAultgDjsylp1TwyWMK1AF71rPpW8yTzKAwa7YUYVir188ew4lez
# DATA GAbVC45hq3UBMWzWsxg26hcbw2qjcv4YVrlJXFIp16iRnDuGtWrl8ko58Jvnj2FQDi6vlIOWfwExbDQvuJS3AenJIKRBejKeWSC9
# DATA Vi3wq608SG8em8dXwnmQXq/bioIMpFcPg6jRNCC9TqPdpTm6Aem1yDquNi8dpMfbP4vrrPtSdY5P97n10CKLLucS8pv5WY/OBLax
# DATA 4LKlvMemx51ipRvt7+ZCniP0vRXRuB6HBYn7vPO7yq5vWfJmON/8+r0KmSdrm66plbT5zv7cqpV0BOPpjUc5y904FnDEQPvCsTGs
# DATA uOUSUG2ZA5r9cFZ4ygu2iOdTtSlfGigMyyvRwPLK8u1QC68oIdZks1qzfDJRdWOwS5is4qDTWg3dy0q4YJfJmlnEYm1TybWqkXJ2
# DATA ry8cngqg1q+cRmUFtd181EEAHQTQQQAdBNBBAB0E0EEAHQTQQQAdBNBBAB0E8AWDAKIuqIniHlunhRCHPguQ8J0UWIatfEfyg0+H
# DATA 7Ultibv/0x5+LKK23OFARDxiTw1v6ivF7eflQqVQK9Spj4x78z2kum13Vz9u7r7DrzMVcWdUiMF/G+lub089YfV6u3dGa3MJADk9
# DATA YmXxU++RUfLp3t2n+g3Sk9EVZec+Vd0Z/Qd6nT3HGOPo2M7uZ7mcvMOHgLWtyBm6O5eq0d5dShAfv4QxyvN2ND8+B4cklOTkp8L8
# DATA UdDcKykI3i6bc/lp6Ie31Hk/dBRZrdyjUZclZOWUMdVHYeA9lEPHSMKYOljG3JmETdniBXLvL9Tbd8XyX142p6RkmuzvD3IpKcTU
# DATA zlGLJEkc6M/x/SNTBAqomOxxrdS2f9qBziOSu1vYz/30Fk0iqGInNGRFlDGjzpEUGr+G3lZ+zW+WX6lWy3f2S/t0L4zFn+GGe2zU
# DATA 7+DUQkEFKNvQcXlX3x09HScjCLaFg4fhcPw4yT9b9heffblUriNClJARFdHOPgLTX+RuKOnFI17ZxJ3sgdqRT8l4Z1mIDSomKcAH
# DATA kpksmAi44w4+vOwzszHpeU0uUk68/uWHzTtcF/esiQxKulAtYwVOAJBwoyRc1z5XcxJWxtcIRl0dPsvq/h1VNT7XbYCnwFNsN+Ii
# DATA vHd/7zAe0cSqxKfKuV4+nf7yl+riYdR+Ek/tn6S3uL877dM47b0xmXDtliPp1jiN9HEWST345S8xH7x3nyIUHoYxzf44+9BPDzFO
# DATA LqnMW7aiZGw1IukfpaHc+Zxn+3aeSBlJnPPmxeLxdRE9EgUeSB/KKe525EU0TdNtk/odM5Vd0tXx+bh4QNO6XKeHIjOPyZC3a8WS
# DATA AlWlsCRIrPHTIyYo6znO2tek1Usw4lMzh2qdlo3TslmmZZM/aO1EbZyozaaiNisFyC9L7OYNrLvw6Aq1iVFky7Zo4ZvrE1C7CpVx
# DATA MQXo8mN88HZQHOntYTyaTaPTdKz1s6ZzMheM5LJSDZ+XhJa9IUoTurJOwlof86Vo83FdKMYfocvi/E5YOINKhxfQ+rLSxMVJAcj9
# DATA +Ywx60lWTpgf2SzlJWvJG54ClfnOfEZoD06WFebWLOn8oD+nbr3+Xf7m7/Lz2YwHK1u9q7L5uyq5d/GD1a3eVd38XdXcu/jB2lbv
# DATA qm3+rtqC1PrdYKt3BZu/K8i9ix+sb/Wu+ubvqufexQ82tnpXY/N3NRb03+82zbu0voppwyvV1e3p63Mgpq6HCkG6aCUia7Shvu+J
# DATA oJVwdIamctKByQiJ2QOwyTxJH0JqaZLr8iQEv+BVC17Aw1EDFK1oxEKqHnYQcNACFB4aEpgVMRqolvtPPfSvDDOwZL+Mtz1TlaJh
# DATA CvMGrQiGQRBhitW4vR7YBlLmz76YkIO2uqnT+qmTmyk9nzOlbUGs1y4Lypu7sn1el4HwtOQ3L5jbaYuXLoV1rsTJsoYgnzw0LVW4
# DATA KJAZX4OVvQHiqM+IWOCG8uZetnNQG1fitdTzZTmxQ7lDk2moaEIlyRha95RCazhhkSs4RskYwtNkVpF9xfxTXnsRsdaxTON5axd0
# DATA GDFP511NBTygCipTbuQJPRVSPKB3HGAnolCB9sEmY/lJejkzcqDLp8XQt89FmH2sGTmnHXuVkunXYynlqqUzlpyxtMxYynVVzs38
# DATA wruZVxpZ16+prms+VeeQZaWP4AEY0X28GSnTWB9P0DQhAzzXyPZnND9mV/MkUhrYC/Le1FyMArilDJ6oKT7XoTnHcs5qWBRRN/fR
# DATA uKqbMY9IVLpGXxnDZtLreeFBEnd59XOUxCm7xCdaU1u6gww8niVMK7qVvEc0RHs9Ck1E1FNeJ5WjxBh8BxKXlPcvIpAjowVOPcus
# DATA nVKjn03FcGMZOTC/u5oIhxiXvPeUzrY3jDuTZNxnB4zCx0Vhh93yeJ5yALrV6L6We+Izd0/ItsZIqcHrTHkUTcWMSDPp50GCjSxT
# DATA 0HxlA944ZKih1e1pgF7Ju4fMpKDj8ViBtxEEu+TueFjYxlVGb4dyl13mHs5IoC8eIXc0+l3SzanyDultvDK+Jnnvh7BrhFu8nxjV
# DATA eVxlc4tKAmaxFLDGzlOpSyWfJsNkMkkOlb63VH9eJddFw1Xfk0wcYV9nMutAA4Yx6OK7yg7xZmkThruBplNRYeBTlOV16XmT5fnZ
# DATA M4YFngVAzoAsOp6CRLAWxQJVivAJBqkpD2F9Mhlsw5LaJCYNbOqlYhrS7T2cUEdTMOOgVAfgEAUTgBc9iRg+j5pH2TiUQmLyNFmW
# DATA +6jKA5DoKTKzEQZmrCkl43Q+kWJPnUYKel3qOa9cIT6So5ILs3mPMKLNg01uI63V6xa14xjD3Eqv8joncn6hxJTCmszL/Mr8ynO+
# DATA 1pfX0i/SrEzju9jX8HKJNJqMhSXMAm5EF/s2XjB5yCVrKusUnY7VCaOlXOxbeekE+75XN8z8C2/PBuf0xT+/s58McUlv6ybJJLX5
# DATA lv98/P3J3wJIefKPzJ38FRMuvzj57fF/B1Hy+JvjrxcBl//MBEvgKb/wjr/FPwyz/Pb4m5O/9Rh9+cXJ39OfL4VwqQKmFzHW8jsK
# DATA /OvjP2t6JYMx6bZvQbn8+uQf6Lc/OoTlzZ+3PZKZ1iSBkcSmMBaNktl+f8qMHJGZVsPrIJ5CXUNOEZuJ2GykbRcypTDqhQxvlQGf
# DATA LZhUZm7AoMAsDPkM6lp+5SPecUF9YTzwPiGLkY0oR7LM5nC6F7hqjOXSgrk8oCXXy9SaP+pqKsij/M2orObWB6rmYni7SJolGass
# DATA pKDWMGWvCTWJsSNZblBaFw6yvKe2Vg2oeRwVD8PBk4zURGY1eDvA/6hkwdbthDhuRKPsBPJsCq8TdjFCGGjUKIrIyMcCPNXLI54b
# DATA KAoSzs+PF0iWp9S81WbJsuZ0XUTLUxLheJZujD/PGK9hlmcd2l8I1+yVDeuXM6pvNKhvM6ZfwZAu9XJJDpgB/Rrbz2UQLpck1aN5
# DATA KH1i9lyolkkluYhlgdc5Q2R73ME4ixRzcpdFmTc+q4cniYACpW9qY92c4xty3EY51N4mcMucoxtRUskw2p/s7sZWP++Q5thYAxbl
# DATA g1SogN5P08yEkpGfLDfs8u5RzGIYAoImjEe8tmRol7B2YnmB8gyj0Hgh656FhlS+1W5EY+QwJrPhsB9xLEKPTRPeYNeLHO3S0S4d
# DATA 7fISaZebDDEbTWk2somv2rw/i3V/buPeIS8d8tIhLx3y0iEvHfLSIS8d8tIhLx3y0iEvHfLSIS8d8tIhLx3y0iEvHfLSIS8d8tIh
# DATA Lx3y0iEvHfLSIS8d8tIhLx3y8sYgLyu1WhjUz4q8bEatdu8ZQl4uWXneFn5Zq3i1et2jfPP8annglwPPb5TfrTWaXqM5qDQrXrU5
# DATA x7Wke9uLOMyh36p6FcrowC826e+W16oXa0HR94sVCj/4xXs1n8JuBoN6teiXG16z4fmVRjGgW2rFKr2+VawExWpjrkyCqNHuLvIB
# DATA qxTtxqd+UC4GZa/S9L3ytFZteuWDRvPtWjUfRr3T7DYqi2E0a15QK39arJQbxSZFqlIr+pQXFKMAMS02G6eQNU3kFjh6flNe14kn
# DATA mC11uPjrHAmvw0XrS82dCKgwF99u0KzVameg5XH91bQ8aQoWLa9dD6KqvwEtr96NcrS8qNENWu2Mlhf06rCtDS2v2q41Kxktr9mo
# DATA +X506bQ8rvbF9YYBe/fnfNNUVDh7+bkVgLYNcuw0SfQizk3l66L/D3+ohd85bQ1hubGzCv5mxfJ0Cp8N2ZMHt4Ps1RYhe1kwW0D2
# DATA tANyZR7ZOa0yVGHsVP2zPUYVttPYGDCD2IptBHrsVgtc5dXsuyxfC3ZWrTEnTskJQ7Rz8DkHn3PwOQefc/A5B59z8DkHn3PwOQef
# DATA c/A5B597geBznDacRihqm4fS+Nq6AY0RRJJDLDe0tD/1DH0MvcFg7+7OYIHvpFK8qzuy1yiYpx/JtObnHj7svjzIVzKu+bulT5J4
# DATA RAF8SP+BD3XHmJcf3tLHzrO4lKZPka8f3vrxwol0FcDL+KxJUffNDgUdqgY/abaSUwh3B6vXHKx2B6pfkAPV2+qFX+9Ba/ZLZq60
# DATA RRzRIKeFuZ8kXZwt9thPaI7ZMkkCgazR2b7u89nPwhlF/vuCtdqXHSS/aNX25efyl+q3b3BMPvPTGv3wSATqUNpadlJVDqMx8zii
# DATA KKTJMIIQDB+tlarGJ+CV+42JLKIbmD9fnp0cL0AGmWzNrLHznBF6pvAAJ70eHNP6QLPoHiJwqWr8ivnD59uIiC9UEzmQG2bWyfWI
# DATA 1VzHaVbzvDOonEG1RI0uq1BOsMYJ1pzVjlppr12OkA336boZkCUl2hWsgdFPpsn+JBz3LVHxa9NNuwCAJY3LP1YyNNbotaVmsRgD
# DATA COQCBYvV2K8H82E45syxxvxlyrcXolr8Act7S99ItREKKej5LkG4+E3Y6vyikRc9pXz00tGFywezaPE7o3Q2CKeiXn6kkneIhI6p
# DATA E+951N8NBpchWzxjTaWp5s7MWAN8rjVc7HsDUZ6GxHfXExF6Pc7R8Hex72L644NokrIUE1aqmG8vsjDMNiqGMRnwszE1yOiC1agb
# DATA WSc6Z0FTcYbgwQoDRAzuC5aInmNNZtMyCTLvmKSHtFaQNzwy5of0NgZHmQEgbUV1sxyUKcpjcmDXH9WEjjL1KRnQ5MRRukJaqgPA
# DATA otaVsnSpoArE4lLeIwh8RyOPwSujDhWUlp/qKeoB5X3BKGQlqnfWkqZYeDrSWkk8I5rM2m2I5HO5MJMY1SQZML5YxgHROJrMIOTl
# DATA 6UwzOl7KvRnJC8xid6h0UzdDPT4/0w/LoHATEDcBWZiA5C1MNwVxU5D8FGTlxOK6tTQVr4OZFv1wzLDhEDMMWxw7jZTunpaCnBOL
# DATA ZNSOVodU6KNIJjOWzuPUFoDEWDk4BD9pJriQeYlHabEzasrUd1EpHERLlB43Vdvk1I7vvslLm1m820fZ7Ii5y+1ZPOgaLT4VGXY0
# DATA LrqN1eFRC0Cv0duy2s/AKnxSFpaygPSPGTzbXGEVgT6zYrhnk8VZ2b1CQ7eVlDwEXL3XbCGAVao+vyobI9TLrTtMz2o/9WrCPWxm
# DATA +GENHmMsNRt1H9uWiXLkzt9OE1R1mOEt/rT6zs4gHrY5oviw+j7qmBNsyqI735CP2b23JW135zDl2taU1Xjb1MSIssbQzJUuNgNL
# DATA s1dnpDPLOZx0zfSUNz/IRFXlYz4f5sBcvJPadAeys0AmtjO+veY9GZpkzMfbZCqUI6t3H8bMaupGDBOi1loVL8EwSaeDIwW/xE+w
# DATA Eo0UO6/VCK8rHk1lCIxEDhO7JNN+ovREQ4Gea/FYBoqPjNQstVyeFmv3tpLC9GCZKetQHdS62gysb5GBH9CceMC++3jSoeliloWY
# DATA o1LHABSX3dGpWQ48JdQtfKK26FBPdp9XCdg25r2VMNuHSRuPUO8XSZ2moniSyqKZooBxWVxEdlmtZMv8aq3NL9PkJMN+AslPahf7
# DATA kckqeBP4nnweGQSXZGTJ+4DGzILHKnkxGWFHyv+kIGLUnQslTnariDtMc+Zp2GCMW9S9iKwyHc+WGdVYm1GqF5Nseht+HDHn45FV
# DATA q/jVVCEOKZYpO2LCyUCtnmrfDJwI2AYXQqtWVrp4mo2f4f3bP8r8hRGWALEnX8i5AI5xn8ftEJK6jK7gm661TQZbtMl3AaJDn0bt
# DATA rkiJLgrkytQ2+zI1N6HWqYy0Vt6iMD3C4p4mwtEjZPOL9DDnp9giKTBe1oz8OiuYX9m8hr2bUBHTGDmIjthNkNWxAf2SWTjKuysO
# DATA P5rdUhNkT1xmrCFDqIdnh5VeRFWLomJtQR0YJ3ISVUfJWhEXFGiEk7izNN/yA7HsrbMHYnNFsuHu+4neBaeVp9kEU7vT4BRRJako
# DATA 0Tq/S6cxxJ4XB0TGEhtHU6B5bZTY/yUgMe/4D8dfeYz1Av3rzyf/5fir4z8ff7OIEft/jr8+/rZ4/CcAwE5+DQDZvwEXdvIruv6v
# DATA x9/R37+jv78//v3x997JlxI6gv4G0LGvjv908pvjb0++pH9/izeBRUZvpjC+ohC+0mCyPx9/5WhizwAFeiQrP9jH01Eq9RkFehwl
# DATA Y+Y3MmCdh3Zqe2IgdhMon7O3EQON5ZJWYrh8F/roTFid30A9SCwS8uw8XksVewvmErPbR0cOJ2b7UFRHcNU0sXyBXC5GLB5Za7hv
# DATA 6Fqqf1lkiY2mOARo+lh8lZEumlwkTyycCqKgH6Y0nMKCJUs36fUcTmzTUrtwptj9cNDBqmMkC2BHGaA6HPJOe14CGfA6idfDVMJj
# DATA LhzL/ZlVDpB0h8OIJ78YS3gdMf5FxPQNrxtH0yUYsVMr3WrrJNeWro8hdmoKHEfMje4XMbprntjWg/oLsShyVQP6BY/nGy+GbDWa
# DATA X9FgLjXSzoNsu9X1N53LQInZaRXHsNrB0U/oOSw+5BOKFJhY6sLCItGapL8DBvtgnApViZM2DdMnaq8KIhCPcHIMx/hUlmyGEgPA
# DATA SIbqA/C6FKypm5GdpNrIsN7RNgHgUwk22sEmwNpWTAbCErtgBt2FeLrMHlDWAIOPYAdg9Sp9QoGZeMRwjnNtovo1wC5t7CGbTSex
# DATA lFky6kSTUeo4Yo4j5jhil8wR22ik2fAExobG8ZUZ+WfzPV6Aie9oYo4m5mhijibmaGKOJuZoYo4m5mhijibmaGKOJuZoYo4m5mhi
# DATA jibmaGKOJuZoYo4m5mhijibmaGKOJuZoYo4m5mhijiZ2c2hinaCySLralCbW69Wi5jNEE7OXnbfFiPlB1au2Gp8Wq+WiT/nTqBb9
# DATA oD4o1oDV8j/1/Wox8PxaxfPLFa9RKTY83IU7/CYwYPms6/ZarUZvgTAGwFet3PIq9I5aw6u1ii26UPGadQQZeAEwXp6PsFt4XbWV
# DATA DzaoN7vN3hIwV7VsgbkqrcCAufxyvj60a41atCSAoGYFULXIXs3FKlFbRgarNLZ93sqXarXhVSkfKoHXLNJfvj+s1HzKIw+ZW+Ys
# DATA Xp0QuxTpzloQ9INGc450Zh5YIJ3Vz8Ap45ZhOGXcyCxOGdWjRiPcgFMW9qo5Tlmv0m106hanrFXvNTJOWbfZqbVrGaes0qxX641L
# DATA 55SNo+mplDKML/q+DTBflqOsym6yUpOXxzCk7S6SwEzIGnOWm+nWgh96Af2pBOx0zKG5JEclBBXhzZxqKlXGsVYx0925t1dq7Atk
# DATA N96cbSOepzUIL52uQi5+a4bw3G3aBeaQXQ7Z5ZBdDtnlkF0O2eWQXQ7Z5ZBdDtnlkF0O2fWCIbuUxWFxuLrhUbr3Xjjtl3qDhCY2
# DATA MPs+vIXDWJT6H8Gkua2u8fkoXJSvNM2CoUqthq3PD2/dG9ME7ylclNHgiHLjZQT9MuVKbyZyYXw8rGfpXKmzVryKBFIWkFr6MFeo
# DATA DmdBgwxByrGbkA9p44CKOYMlen+OsuWOHW977NgdN35ejxufBa91A44hs/tO+7vWU7ZEwMrEe+lR5SV8rZtyePmZOsN3GcCt/HHr
# DATA CyZtzVWGsyK2LEdqdohc5XSGBYE8owjIK9UVzq5+9e6bPMFnXTmtQ8fVB0KhI6U3JwdhTfU5DOmJdnKI087R/mwA+T4tOzeEnGjS
# DATA gxp+dzbhChpOhlr6Xp2J53frCNwj2zom45e3zeooaEoYZU8Pi6Rt1uKcwk/k8eYUsUyw1DrgtEHPjtsCTlS2I7y4SzbZbNI2wpMv
# DATA yFFPKwxnVzm7ao1Ym125nK6L03XZ1qBag9u6HL2Xvxklh+j+RXGgHe6LxhokN9TA5l+9nNgF0LV4BULtANHXctrwPNGnqz8dQW8h
# DATA UjIsxi3m7TzZ350jAY14HSgD7aggTDelv+dwSJRo6pKhJzOMWd62XEKfTT2LbMkR4wh7ObMfV8jZix8CQB9bsGWMLa402O+cGl/9
# DATA fNav6gsZhKtZXhZnO8bYrmNHeU2E2VPClCa4qzMdG2TUKXFVj5qo6u85XNjaePprYjlHUFLrS2ityukiauRc1S1KEirV3Vdlr6mK
# DATA p1pjtLV8s0vSu8QHkgIafxWz9bYEcT4KlMVsstq3LXyk9OkV4iVEszf6gG/A9WQ3YG7QrJUSPY1FxYWHO/Q42gX16Yx6IWiVp7P9
# DATA /Yg90ABG8MqE6iCSCTAWgCqxqjRGYQ50BEDFQNO4hIHGvnHV7iCgQqb8jP3xVDTQg4FCcLhvGLFQoIJxmspI3o17LJ0yFf0hVnb2
# DATA 1FbeyMRH5OghTcTRWKJOlEkSsawyPI2IjBeOqc5hgNuU7fScGLu5EcyZu87cXWnuLpg2zuJ1Fu9qE/aGKBzeZ/U9aBb3MMjEI5Yx
# DATA W8530nzZTApwEg1jRnQUVqnuvSlMwYXhhoXN9mdxFzjDbGCk0Ki9dmcAEPLwNm8C56EJCwKH5j4a1w3TVPueeKj/KXMCMJ5NEho6
# DATA wqkec9kOH1IDn8GEUnZAuD+JNL5ycchU+ocUUpeGapMcuKoWBk6WBoS4DHuOItaE88IpKjRF+I5NbddkyOgpb4/CO2JADSjXV8wI
# DATA ROItOeD9TYrBqfm5Y83wwkZOAYU8jSadGPsdcxBUyXAuGBbts4QKlZes5L0FzhZ3o+xNY2hXHzYX38UAExAr4a57N5pyP8vJgGkT
# DATA Tuf8bTi4ZiLr8eEGsE/WpfGelqM0/b1O5AeYtWn2jur7oTJZEM09DSbCI1h/pIIepAWmY6SG2qmNLjGT3kdg6CmPYIKpjZY8skx4
# DATA SGrD0o66cSeUElT4TGTlQk23MGfRUxrzBkfrUvk+Hyk25hfjS3Q67/FOT3VIZDYpwJPMCuNDXfw8fVSknBjwE2W+jqDEp8Q/LUYa
# DATA JymvVFnyHkXRE6aEwC3LPA/kJd+qqoVWrMzxZdh/KtwQqC3CQawdxWHKk9pwf5SkcbpA5mBD7DSd78cJdUycn1kXxK1ma1I0+7T1
# DATA GHQhnGjLza0aA9zb7MS+BDL0e6i+eh8MNdcQVVf03/U05RIo0fdzznK0WSpvocteAin63XjKs7IJdVsQghQopGLWcM8pApOXAIt+
# DATA MJB3ooPk1GaNi6dZ3UsARd+jDki3ePRSXaOvy0UKb9Gke8Hs5Od9/mZxceipaWpjcf4rIDjH3x1/dfLr4+9O/vH4a+/kCyBq6OvX
# DATA dPmbk98uknH+mVE3/8JQm/zdx39kSo5HP/3q+HfHX5/8gwrlfwYXh659f/K3eIJe9Vv65c/0wj96J3+XI+1YMB2HxnkGyMIMZjPa
# DATA tcLIgucXSI+CbEMVLnCPu61DQLkPlUW1H7Fi8BM4nAUnPNWsRIaM8iAKhuD+YD0B590o7PFbHP4mN8fk9n7V9BurMC4PfSNJy7pF
# DATA rjs9nofN34qRw9zIU71J/2jaH14k7oY32dK0p48a3+UZAZB7vBUTtzvszaklduG8G0xykzbmmFzPtMcaO0XUdJj7l0E4GaqlqWzy
# DATA Gafiil7YQy366WzbylyCSot6MUzryHSBg3sBf7O+/q02PrJ2dF3Ym/Uxd8QbN2hvMWhrsM12Y/WL4Qu+mnH6IofpjUbpzQfpyx+j
# DATA pfqZRJsB+erawmWQakx6hJCczidE77/INjGwPdFPhhoGY5WJzHRpQMNgF3Y5oUxBN0SKVDGWO8lsImyKbHzVCZej7PQS5BUHvxm3
# DATA Rk3xc2NwaJzrevQ243ZKN3Zng0hvieQlLHgVvXQcdeIoLZj4Z+xi5WgdxOJ6jaizDXvR9CjnClTpYJwuY6IZBdyRROUT5AA1DlDj
# DATA ADUXD6g5feDYaM6xif16Nfb3Wczv81rfDkbjYDQORuNgNA5G42A0DkbjYDQORuNgNA5G42A0DkbjYDQORuNgNA5G42A0DkbjYDQO
# DATA RuNgNA5G42A0DkbjYDQORuNgNDcHRlOtRdXuWWE0fi94pmA0Zrl5WxJNtdL0qrVyn/EzlZrn16pvV4NKPjs6vWY5WOSf1CgB1Vrj
# DATA Z36lOs8/qQWdWnMZ/4RLKR9MtdXyKrXKf/RbFa9SKdOfhtfyP/WDptf0/EbF8wOf3lX1Kq3qpxW/XvSrVIYg5tSKfp1uKdI3uqlG
# DATA N/n0QO0/Vlr0aMWrUgjV5qc+vMg1r0b3VOu5dNWiZqteXgTESISKZMIXfb859GuUL3hRvQw8z1xaO61uK+wsS6tCz1ApxmR+KHZN
# DATA rRxk7Jpaq2xV4Jp8OVpSm7udqN7pnYEdwxXZsGO4TVjsmFqlEQbVU9kx7V63V8+xYyg+zU7bYsdU6y0OSNgx1Em0wshixwRBu1q7
# DATA dHbMgFrBqfAYOI0+z241lBeL46JSt+jYY+dehf5t/tA2txtsPmRBno6ksXkzvNlO9hYvi4VxXZWWrJ+SheVhqdKry59caJ6yaAxQ
# DATA hkdR0/vnyDVSxHMppjBhGXmB/DGuUUl2E8aV7c/xrTUeFUSDMsynP+pfbWGy9coD4kpazQZlmc+6/Bx7aUasDMhBbRzUxkFtHNTG
# DATA QW0c1MZBbRzUxkFtHNTGQW0c1OYFg9pog1BL+9zafW3daMbwG93r86kL9VgBfeDSrtVTKbMq1d7dWPdee2wS795BO//w1v1MzQuH
# DATA VSw5lxHlsNJ0wfQ1z6wxJx/cuWF3btg6+eJOD7vTw6edHl6pNXkpp4pfR82F0lwWuDlZfK36Exeglw6tObz5MIqe8AlHabNn1JrL
# DATA xpaLU5uLooFS5W7LKglliFYfVI7uS5Cd0+eNFbhtTKXanUB7zqM5UjQ4ugTNuXdGONQ8lR42VUrZsJd7mUD1JYjPPWbXl0ojmSCq
# DATA N6c6QWNHEerX3UvQnXsoR4nhAyRTTiXZwAUupVxZe+59nLUOjQAdWp6McDBZyLzEXqjZJLpg9TnlgTHS8ZkmY04ZIDvcqhNiTs1S
# DATA hqELmOZ6EEuiPhOFFwl4SKjOHdbn3qiUqWt2J0c6ozNUQzg4BLdwGLGEPG7BQhUZGoNByXs37pnmUADuYbDYFpWK6ghRmXh9+nES
# DATA YcFqcCRPcvdyGKYSHU0UUmq1XAdF5R2NDd5c0a6mSQWW2A9UANQ6KJpSX/rwDU7UiXjoZNKjPRpSVkkG6FzRx/2pmxzh5DtvM6Dx
# DATA hKUAaKSel/iZG6keRjgOqE5xy6RV7pBx53TZ+Gf85LFDTjr7PbPfncX+3Fns2yIlr1EHiBfzzUL0eo7kmzHLnys4CkTPRx7v5V0D
# DATA kbxi+aAbL6dxGXzITOToouGQthzUWcmQ1iYFPW16iGNVpjrIxI+FU5TwVGWuILGrQUpR7W4EsfH1iTwMGgC20Glo4z1vMBvGo2RG
# DATA U0RjE42okicQsRlHgwGk3TGG9pXiOtlfo5L3k7bI7ZNhgk3X0FLqk0mqMAfMs9Fvt6PxFgw0vosTo2PxPuwiCoJiR5WXao1ldrHJ
# DATA x+dHIt6GcJRCSz1MWUJdWojWeB5Cwnqy7v3shvZy735LWlBK5mXKS9El770knWr7T8SFmP2jY30HGSTtC+wlKN9Qfw3bAML21I1Q
# DATA VWfZkPmYPO8iMVbP4Gw1Z6vZI4Nztr64ztbVzMnrlHB8jxcrdX1WAmx89NqCUkJaj+EIB9Buk/aTOW8K7EZgwCQ70bTjsOQ9yMQA
# DATA cQpHVNoM2ofLkJ0GoaUfyD5N9h304o6X0nS/Yzwrbd5KlmkGiubihhqQnGJxfGSNX9b6EJNROJlonhAfLsF74PVZYiSqM46LtEu1
# DATA zo1Kyp+Un0x5svSPGRDRXOEcB3Yk4nDkaeV+SgYDKwVLCZBm8ZyriXx+VbYEqJdbd5iO0n7q1YQ7zMx9h9VnjJiDgV4ajeEPTZQ1
# DATA N3872Q3cqpLD1ffss9nDyCz+tPrONttprJE9EStF33lbUpXlg4zH2lsoK9C2nw9DwxpX4Vqb0fJ8hpOuccLzgr+441UOWjkwB5Li
# DATA ncGm9ctSOlehyYxz4p5JwHyMJS/HbLDdh4hjPIGQKep9ZrbCXisqTc6CSIwWMTPTGqQ0jA2TbsR+/CnsWRh+2oITlJLtTIQD0kh1
# DATA Riw0pI3sqfcLGnBLtn91Q1+qZ7bJsaWRT4rJGi1hBsArlru5EdEzltN13pbdqniyyrdlCT1aXUK6GkshPRqzDzZfQtSMuSMRjzuw
# DATA L9DK7JP9I27Q0JO6rqx+ix1o1kDwvKyCiNRqAvVRTDlQutjBqKyU85eNnYKbXzAPNi2YB+FkwKKy4WCoC+ZR0mMY64hGNdZMPcQk
# DATA j0bQ/fzcrOTdO0hizIwp741bv2C7vrlUxtS/YHLWVbNETA/PXR52xK+sPLK+d8vy+OvV5aF7cSmPvyaDZaEjm3U6swGryWIRUJ0k
# DATA VI1DT1YVS496KV5JwHlsGjJK3tvUuo4KVIRkhiTxQFSOh9yLJcOhyD+TcTEUlhj9FCMHzXrx+QsqS9HNL6aHmxbTw1m7Pd+fvc4i
# DATA 1qo3i0afJEdZD6bFuEreBzFNd7sz6uj3ZSnKyCfrVaHMwgNTm/KqE86EjnfusrCjffM7sTc37cRejydd3jEwggOIGsfIajx9Ubzu
# DATA z4Zxt4iFQpYYV+XBo07Khj2khaawzD8INZc6W+e3eXsoYdPbUUhkPKltE9BChnvo3OW0mKAzlVbe/pNtjLb9Z65I3t99P9EbDrUG
# DATA t5j8YnHz0j9DLUOasSA7dCmrhdPLYaI90x6vjIWW9pMoh0L7P47/5eTL49+d/AasMmDM6POvjr8+/tfj7+jv3zEe7Y8ew86+Of7T
# DATA yW8WwWj/lTFqXx3/iZ79vUd/cYDH3xQoxOM/0DdGn9H/vj/+2rzEJqnRTX8+/hqfFEftX0FFw/vlvd8f/9vJPzoq2jMA5TbbHHjL
# DATA azI91NhVQ+aGeLGQVws8M+JtVhFMPM0CADQU7gSWkaEOQOAM6EDHoBsooivV48mU94zhuZ4sYRmnADwda8lpUJZHUxA73+HTbF8f
# DATA dxFXTU+bL5DLQ6jRaBEOkv0M8cU7DPnl8xzu270466bfjKcWvuPiGGowpdW5DdTQREZwzgaHTzu9tC6cn/aeYMC9NhkX2NFF8/4+
# DATA jTtmelnQRlaa4DAUMhKGLJKJ7k7tacX8RpHGn0IlJco6J9b5KpBNJcuRk4g9i0yY1ccEhlREgtfAYDVdYKutr5erjZi5VnZdgLX1
# DATA 0XeANTf+X/D4ryFsZxj2X4jlvasZ8i98xN9owN9ivL/84V4qYj7pZpS/Wc3nMrht+YTzIMkZYqBjJtXtI4RUkDOMk5m8SuI6FaBT
# DATA Ogyx8GWW3jzpl9pRCpdWNMHSJCeaBurs2IKKXjfuGbYbJfvIUySTDZltE2Wu8bYaHFkhg4L9ElHnCcYmhSbjOibcKz41zDuBhDYX
# DATA p7yHKp0KjYuXZqN0KqYC8iWzHO4oihnoWdMZhTAMR7MePk9sI0F5XuEnYJtmclRMRg7Z5pBtDtl2ici2DUaXjSY6m5jEV2jXn8Ws
# DATA P69V78BtDtzmwG0O3ObAbQ7c5sBtDtzmwG0O3ObAbQ7c5sBtDtzmwG0O3ObAbQ7c5sBtDtzmwG0O3ObAbQ7c5sBtDtzmwG0O3HZj
# DATA wG1+UO1Uy2cFtwW9etR7hsBt+TXnbeltZKt61Vrz03pQrNa9ZrXoVysD+qdS8ZqB55fpl6rnV+hTvVipDuotL6h7rbJXaXxardFV
# DATA rxp4tcrbvt/6tNgsVhtexS8Gc1katXqVbnsOeuY3avVqbRn0rLVYcpWyVysH/aBROajW36av+ReYsPIUtgqloFIPvIZf9JvDYq3h
# DATA 1Zpeo1z0G/Sl5tXqXr1JXzaOmF9diFngAxLX+LRYpUItIi/q71EAiO2gShdytDjeyZl/WdRr1Fdg7lQF7sQTPmH3VCp9JUO/+Q0G
# DATA ybGqQT3fAkywFAAMG0+eLiNrPXm42cxX+16Pv+v+l+VQWfy12qR6Q2FsiY3jZqSxcdIiLWxcFDRrQZDHxtFNtUo9h42bA8kJNq7V
# DATA bWXYuFqnHgSNDBvX7XTavQwb1+pWW+Xo0rFxaH+nY+Oq2igQk0A/s4Ifh2TO+ReDH3o1+lOlP/Xgh3YQc7y4d4Y0lZgWsBUY8fXe
# DATA Z8UO+mrH3J4mBeXynXlnnrh7Cs2DwwKvkq1YEVPRALxq/NmmSwWlmpUXXnWSD8bT+ylyBomZL2FXtXbxaS9nnmmnMqlCf/xAm/zs
# DATA K4qnZGF1ciA77cOmfrmygJ8rr+bLmdwv2DmwxhQ5JYFsJTiOnOPIOY6c48g5jpzjyDmOnOPIOY6c48g5jpzjyL1gHDllceQ7gHhE
# DATA 4e/B3vvwlrQ5SvjL8h2KMJwNbGJ+eOtxOIEKLT/iyc1oXi/zBaoWb2Iz3Y6/+zLlRmdY+pD+G92zTom/8dP8MTx++L1w2i/xDH2H
# DATA w/mRXwoQQna8b8mh8Uz5FlJcptvXqLns2Io7RO0OUW9yiNo+2uTOUruz1Gv0kq/3jLUcDS7os75LTlo/NOcCpY4U8spq5lCvHFhV
# DATA gix8lhh29KHSYZaTvBGr7GeHJ8fhESbTcngSWisj6+TkxhrIb4rqcVsYUV0QqPDq0HTo6Aic7vEmusedMJ2FSjYNn1bfiS6Vsha3
# DATA fiAfV99LHWw3STijfyIfnwUF5CwvthRBvL9aBFHnqoggklE2OepChygcHYRppoCIk5PUvKAg3knYbTIbj3HuGRsNcBjNm4gsZAo8
# DATA hxxmZy8YNbWo5FGrjnF0eE5Hh8fD7uSo4EVhesQN5fy6h3NpuDKJSqv+XZxiqKnJSqcatsNkBjMyK5vOLO1TzY1YJBdn0OUIdShy
# DATA 1WzmZEYErErYJYJhQEH1wb1DF5EpUys9Bz4ePkP9gL+0rZkn51KnzhLwDBTMBxsXzEOq6kW4VY6gAW4ph/LB5gKVyDji1sPNRjcQ
# DATA Bsmg4Kg/QsPRuqE4RwjFKiiGR2O2DZHhlpqGCA5gbUvGt3jQT2YsPXp+fddcUq6slM7cub27aef2XoydM9DwmE0sZWSaoNCcD7sC
# DATA p8lYN51ePBlCnHQ29lTBJBOWYONfRb3kkBI1SdrS3U0ifGXdsNmoT0YV1A1sGY/zFEku5ldWItYguWWRPF5dJGa4lTJ5PAnjgeil
# DATA hGTWmEKh71MYJ7DfEsnhLk17YOShahoa5iRUzUFpVgMmrJVmMiWJTOxNRFgGR6L2du6CyUf/5reVR5u2lQ9kTkoT1HhMVdgUDGo3
# DATA LGeaussWIRjWPIzzdBSqHuOUx3tM88GjxcZchcxKRTNciYRPWdQapQvP6bmLYi7GL67W8fMgJ6Ifd94t593axLtlVzHn3XLerY29
# DATA WCudYJfj3WLhLQPAC739JBFRPO3burH6tet8XzjS4NkesAWnltBNsWFE7UPW13LeJrU8w2imEfbf80RVLZTudIa7yu2lG6ZMSlGK
# DATA Eqp53nRl2RXj+qnw7toJem70YsOYDaQKb6sehrzlVW/kjca89brkr3aQ8QoSanmiynVsVMvyfjJ1o4mZfnDBNeUrQi/snu4rnu91
# DATA hqv9WH4pYAcCBRZHE7q7FOTuX/BlKQvLOApl0w0F8YaWL5zrZS0zCeVHUeDDRTpVsvvKNl2yS9LEYzHPxjQeTmVD+m0J4pwGkBgp
# DATA GIys9marWT6eiPtViLHoBxZUoges1zjSXtqCzBjYhmOvSLgfxrLrClviBSNFs4eSZyB3WT0teVxoBR78LCALi1dmQUKvMtXWMV4H
# DATA a2ocjwRjhTDJIjYShFhQZAU1HBqDpGP7SJqnCPOFUKC0VxHT2T74tbxTIFvDVNPWkZagZL3KTHZyxhbqkWe2C+g9cWO2YTReFln9
# DATA 3Bue2VDjTE9nem5iejpb8/m1NVdahzdQrZpPdJjTBYtm2MAyQ9+C2cmxAoV8EskyYaqt0Owhll3izvfmqVvffMlX/lvO6dx9lXrQ
# DATA +YaljwUiXHOEqykn/Kwzi3IhHPC3eRHu+eN60kw7CSYL8q6jUUfMb6N/dfcnC6f9eAcfFeKCuLn1FH/htGwgLJ4dW9H22Bwc/DA8
# DATA 4ukL9JyNYXafl+xkcjQyi4LwJ+5TSOMjWV6UuRNohOPwgOcuJe8hL2dNtQWl7lH2GWolXMbijGODZ36tK8R6OFlpmtaxUSWYr0xv
# DATA PB0PEGoaP8XWdVmGlOp95XCPKzeeMkwZVaiDaLA/o+7ChpX988mXJ79mLBkIYt/w5z8BXcbYsN+DKIZfTr5cpJT9r+bHXx1/e/wN
# DATA UGT/xhd+f/Ll8Z9wqeAd/+H4K0aR/RrfcQO/7uTv6Q9AZL+j1wFk9g39/BWjzL6lAL7DbydfUDDfAlZ28oVHYXxFF/4eF4FGc+yy
# DATA Z8I6RNp46gV/CMuV69r7Coik4eQJVvnCUVSA24NmpROeO45Dmf5gkKEZKo5K8xoS9DK82YgDY23yWTxgNiq16JB3c9LEMpwKJDXC
# DATA Vn3qzNZSywQmHclA6aBltq1odRhXjS6bK5XLI5d1YzmHmZo7f6yucEVdoJdh3DN3UqWTmji5YHgZz/PjlDcgoDnwzjAdVUcw26zU
# DATA LpxipjubXszPhQNxKqWdftSdyTaRgbDjIfnBIGfuxTxWe/X8oDiMR7C1wwFVbuwjuaM9vYzOECtsElHAAlKIR+iCxQxUlpG0yYHB
# DATA N29aNVebOPmmdl34srWRd/QyZwFcmAWguWXbD/wvhIPoKgf9ix7zNxrytxzxL33Al/qYS7xNL7sRzecyuGW5FHuRzNFT8UgxhdtL
# DATA evl9e5wN0z7Fcp/XTdDoYuzTNJYRI46G4ZgTLq9FHyXnBqh2grqEpRaNTJL9mjziSr33jDhbuiG2jHNOVQqPsmOG18mADyCIuMsO
# DATA tWFARZAill4XB37w8iej5FBOR3TV5lJgo8YRF3U/mU3A/mIGVdyOB8gqWHcMWqHxiHFTMBZEA4HxXOYMgQI5jZLl8CnHMXMcM8cx
# DATA u0SO2YYjzUZTng3s46sz8c9i4Z/TwHcgMwcycyAzBzJzIDMHMnMgMwcycyAzBzJzIDMHMnMgMwcycyAzBzJzIDMHMnMgMwcycyAz
# DATA BzJzIDMHMnMgMwcycyAzBzK7MSCzSrMWNCpnBZn1emGv/AyBzHIrzttyzOqUJ+Vav15vHlRbtbfr8wiySlTv9BZzsuxTVtb6QbPB
# DATA n6uAjKnPNcpY/txsej7lcLVWHvrNcpH+VZ99/XkO6kU53+1VlkG9Ks2FKFQCikK58qnfKHu+DwSbV/HLUx9u4+Zp+LBGEDY6S98U
# DATA 1BdwaH4jAJfMq1aKrZrn12uAoPkBZZxfZfJbrXXK6zrVens5rcyCqBUxHQgh0C812mstAZlRXDKQGUXKgMwEx5a1gFq116hsnL/1
# DATA Ja+qlBvZq6q+f4mvqgqRTV5VqTcu8VVBxU5Vs3yJr6ozik6nqnrBGbgVVI67NA2Vk97RgsrVKvVqs5uHys0j5JZC5SI/anSDDCoX
# DATA dOtRs2qgcp16J+pYULkqvbdZv3SonOwuLMoygx7mqjyD8PTqlLFdmmL+2c/MQ+Heiqgzj8PCIv2ttoz+Bv9n4+CwUBf/pwp5GG4G
# DATA eSs11rk19fQsC3R+gcQ273X5LHg2VcnkwmFxixWur79qN6kD6+adXtvZYR67a7FUtRoMZ2XVGntuIc75adElWoeOMecYc44x5xhz
# DATA jjHnGHOOMecYc44x5xhzjjHnGHMvGGMOdSGe0gx/EkKLnSrYHYOd27v7mZmTjNM9rifSS/H5ZVz9yGr50vD37ppmH/d2/oIfVQ13
# DATA 9zPFpdPKRRBDlTNfjDgac1ctxuWdz+XV3ZmsPe/ZAf1IcHe4lCHwmEsnSzr2vUV/90d+8LIfIDo6tLsSQHtG80UUqokZy82yAu0o
# DATA iropeHf6GUDyRIYgNdpLvehQOpCxnMoTsS+6xCcYc8lBRuMU45426yd4sWSVLD7t8IRutySLDzs7YeGgEFMhhC8rQ/tg90c7MTWN
# DATA 8mv18iv+bqGMTV/c6rH+tDfcu7szvLvn12rl1z689T5VST5iyaEig5Thw/nUGyQ0Zx3erpd3f1ip7dIMrMt6VjuVwoe3yribH9PP
# DATA DH9INy7edCerOZLlqAE7KcdaVR04j/Y4fjtIPaMG//2Lf0LGpndw5eW9ZYW5E7+aL8TX/OCVss5NDvXO57ulT5J4RM8yuFAirT6+
# DATA vOSVvXgUp30liuoHujBxWlYcLgJA/OkIKhOCA8DzDD3cmaswRV0rdu1qQY2H65HJll2K5B0ucCqJop5V0POvrTMZueWh8WThfIZx
# DATA kIwhdehYK2docQsdsmYr6kpn5l0UuD4PXZo+RT9jxVHCfqTD1A/RgIuwDKZRH0RzShFOKWK9UoR1TNHpRTi9iK31IlbqlF6KjsSD
# DATA 2TRrALxrS2t6yshuRCVuoozRVejYi7EiMu4TsWLmlOtxKdOt1/ebzstcMELv5dYrasFcCdev0KNXAy4r0k9xspx5SEbYe0eNvKcp
# DATA 6ZtgTJSyK5mSfq28TEq/akvpNyplW0vfD1ZL6VsGDaLPEaeJCc2quFrl5fRzN1v5ZgexoJbPMbtbLWv7Y7Wufo3jWQtOv7POYdaX
# DATA hLmgva8PMFK6+SDiXWUUCzMILYdulV9UzmRMKEwaOE35ctOOj/lMyJXTe9l4xkOhTEDuWpfnCuRiXvsQ4ya3ePut2dXLeakcfPRo
# DATA oJ1QN5F7c/6nDO+ZlctKOoL0ZAoT8OwiEd6Ff0+kbpSxoi15WznDaMx0aUJn2f25Tp7NIAh/5G5RArxUhVl7BpIzrKfBcAMWc9AM
# DATA glUaNHnRGZsKtsj/Ws4JkwzMzR8wEuoVCvZt6SHIhoCdyjd49sUt8haGm5e4eckp85Kc/emmJm5qcvqM41ol7jDGo4LrSCBzBpnK
# DATA 3ZtmIiLAA9Z8Mm2NSi9MWeQKglOsOWZEqAqinDYMxXFphNC0WMP85GIOvYBtNjb2W3i0tgEmfM0PRHguEsIsXKVo35QYqtCpmdIw
# DATA o4uyJ/10hmju82+z9IjG3BEzvSiB0lkUFIRIpkd6oGUgPXcX6RMd6LifTJP9STjmoXocwZBW8r7xhKXHJIn5YW8aMlb5vWQiyrpq
# DATA rJuHmwoi2bL8JLVijlg4NO7I0LcdKgwytgmqjk1891idOgSKHPpw94SfJliJfmjjReEhB2GApdbg21sX+7jLVt3ayM8bj5ICgxQQ
# DATA iHBqCMJQ8Z8a0HOHBeEU/kJrEmfKesKyzWvvqWJpo8sWPoHVa4dSf9ek6R522I8SkFvnkyVmQp4bu6CqaCoymYUP4N5Xb0a+ktnW
# DATA B8FXIRskC/gHAHsReawld1i2DUZNAZVoJEkB8w7e22SWqvxQAceUD/cOkrjLktSs0gaAgmQpDVAJE2OHkFob80k33p2yfErPsf4b
# DATA oYkoB7hMynScsaCeE65OejILgw7dcJh0pXGj8PiyKStPH55Lej341HXZaQ1rKcOCN561yUKxnmP9OW6EYRcWkDfhOiyVlcYuhhfz
# DATA Kz2Q2GnQIUs7pTa5LomPgAZXcK8pBhEriSCUyQupZ4ih7UXdHaV1TM/3ZoPBkeKtqJiyGyfliirpHuZIhawsKH3CYT9R6ojUQWIn
# DATA KBXxpI92KAWGPn4eUSuG6fNnTztamLOlN1aDdqbzc206b8sKu2Z1aHvP/3pY2GOMBBp2yUaV1Pf1tLCboyb9TEiqnkaQyPb9a5bX
# DATA RULF8grZF80Um1ccX4oUU+43VvNGofIuNDKCpEakYtYkA9sdGo11J3b3fdYuEa4YTVVYn1gmTfQ++h33vBlnljN6D0hmj2CXC42M
# DATA 6k12r8xMYNPK7vQEFl4MKbIjddPtZLCqeYq9DDsX1ZenFuEyB+NaTAhcsYbkvKA/DguMZYjHE9ToNDLNTBScQzNdlW02ZNgPcRfZ
# DATA uTlvK9ncEC22tdDZ0uYppOTUjEXJtYG7sM62YOs9b1ZehjU7jNpK/Nqmmv0vx18f/0vx5G+Pv2fK2DfH3x3/nuli9OnkP598cfyV
# DATA TRg7+RJXFgFn/ycuH/+OHv6aEWVfe/TlK7r4DV3+DmSy4995fM8fmHH2D3LfyW8VyOwrkNToBV/Sv79VIDOOz1eI08nfgYHGvLPf
# DATA H39PP9D9f3Rss2fFlpVGjoanxdd5ycqQN7EORHM4URfnyVtCwU3R6hFHauU/hcoiM+TFe5QcsJcnnGReJYuEiOaxFmX29nw0HM7M
# DATA tmmzjuKqaWZLCubyiGbiU0kXXq6uz98uOwjM3Q+jlEagjgzYXEgXjDYT95Lo+cO1Igt/TC1wYLONCu/CuWb3PEvvPJsZmBrAi8YQ
# DATA 0pkNmMLRPsLfOE2h3HOgnkgExc65/+CndL9omhc0p0LvdzEQE7Z/DgAv9ujiYIFntmHNXG3jLDa766KbbZgUxzlz1sBZrQGNNTub
# DATA EfBCOLWu0AC4jPF/o+F/u9H/Cgd/qZ8LOWGhzq6lBV0G2WwhkUw3o6xKF6MFxpksK3tUPVFTXxHQU8F7+/HjB48K6mCpWhnmkuE9
# DATA oxOyH3hlh5OBERpOiYymNFFlqT0POk/1mLsp3sxUBY/yGspgeQMAKYs7wJxlRkAecDaeRF34RvJGgW0MFLiZorPwYGCMOso8YKsA
# DATA HCoxDwU5xfFP6TUZ3YydKulRykcp1T1txzdzfDPHN7tUvtlmY81GE5+tDOSrtfjPYvBfmL3vsGcOe+awZw575rBnDnvmsGcOe+aw
# DATA Zw575rBnDnvmsGcOe+awZw575rBnDnvmsGcOe+awZw575rBnDnvmsGcOe+awZw57dnOwZ61aq14/K/as2mv02s8Q9mxh/Xkj9Bln
# DATA rso8poQJbatWyR0W8+uVfK5XheUk2d7MZVy3GQVRbw7fVG0GgaC65vFNNcliKx7ybomHsK+yeFTnD61VsmjU5rF1y3hhdYsX5rea
# DATA hkGVI6T9Va3b9BvVxZrTrFHVafalzlnJC+vtVidcyk9bl7yKkNIuKXkVi+a1cfLooQtLXlUYX5eUvKp6eqvk0UPnSl61UrkRjaRa
# DATA bV5eI6nW/XM0kmqzfO5GYifvwhtJLnlbNxIk77yNxE7ehTeSXPK2biRI3nkbSeA3b0QjCaq1y2skFItzNJKgUT93I7GTd+GNJJe8
# DATA rRsJknfeRmIn78IbSS55WzcSJO9sjcQGtpabXi0IDmr1frVVOyjW6sOi36p7tfpB9TSA6upGcBYaJlu6hobJRrNFw6y265VmcBYa
# DATA ZjkKe75Fw6zWo2bN0DDbnU6327FomH4gP18uDVNt5pXZneXsUctuho/JE3Yy0W2nWovX2Jdsm8iFivnr4j3zWxUWl8yavGRWamKr
# DATA jCya5UJVC+ZrQ67z6ln+MT0LXL7ZMLubZpP7k3CYW6M7LbnqmSXL84s36JX6hTxfvDvzIq7aISkv8qWIxBWwEAiWGhZRn6ra5ZcL
# DATA Wq0WPDDbwTvZY7QkVew2XPA9L24XWsn9dLROR+t0tE5H63S0TkfrdLROR+t0tE5H63S0TkfrdLTOC6B1LqI59+O2AihidQ6mp4Jj
# DATA agYVXbntl2vNoFG/k5uzqMf48DAe04hDMsxnY1x52ceTldodxcZ8Qx1jh37AaNofHBnOFSMSKSZUr97E/v6dCmMR34pfF6Tiuzhn
# DATA LqeUx4NZ6kGw2VMv4mdVlFY9f8+rBD80b8uEdmReSnlwEDGqc4fi8COs8e8uC8lmGVrnTJ0gjBOEyQnCLB46duowTh3m7OowK5WU
# DATA L1M1RnfWkIOQ9oLiYiUHbLThnTeWhMzN0TG7CqChDJUM+pCBjFU4+OopIEH9ZK6bT3PINrgRloIEfYsjyDeV9Z0GJ7iaJmiGc7AE
# DATA 1WeEzYIlYwyKOgnezt/Er58GRLSCM0mxr5nUBKenpbJFMsTaQA8Ar6iYBDvvnR5f/ZyJrLlgxXSzTN8wptoO4nYKoURIjmR2C3Vd
# DATA 4zg6rbpkgWTgyeySiXrjtJjX18R6JeTPdAF6ysTjoSrkZx76t4z0ZyzEyPR+6JmojgnLg5tH18jrwDbgIg2HPAfg5RkWhFFzzQ5N
# DATA qlgtmqEm2BtJ05uCd9inykfG4WQ/skJTudvrUV/bnk3g28BzNLmaRFBoiqda4Ef5q2XmkbIsNysxUZU6EgOZdTDtelby7idDdotR
# DATA 11dQYj2jrtF/ykSX1GSuK0+EE6WLlNkyGWR2SPGaTdi3qsSHNqAGPm9KMY554iYCKyYCzuZ/IWz+bUknN0Up0t4psR558lbMI6ao
# DATA JfJ6NETiRqzaQ21rGK1ln1yfvOSzpa52mrr03B6PywCfLApoXjT8ZJkO6VIASq7s9JYYqcjLAH9vwp7XJsLSO1jVc+0dr4tpbQyN
# DATA LeW+FfmPcZUxCw4CJCIan+FUylyZm5vgMB9l026NV3z78XvvFrz7jx4V1Dgs7YWHBaXlDoilzItEaHEMldBQK6myUiOVgpH9jNNs
# DATA 3qDBdtzA4ymG7TVExUfSGciGt/WwyHtWJFQl1im6ByXQkZJH5dhxgihh3Qg0v2jUgSLoKKL4KT3WAtVeqq59vcwm8qx5Vda1aM58
# DATA B3JK1LXgrFjTOtoKpsgGtzpgGIk/Q2CkMPtF+54N6MmRksRUsSx5DzSnBjHn1THdkYVeL4wHs8k6muVDCQYLV6t4li+QBW73184G
# DATA dzb4UhtcVRLniXee+Jx1t9J4vzn67VynMVJnOOfQE0+h8cCLryZOsXEv4UEyLz6uXejz9LPZGDjBkvcz7BE/MogWuqM760BEZoix
# DATA 2EgbG387E43Z3tlYyD3TLZDmia93X9WG3yMc8+aGDf2KVAGwZcah+oJXbxsrcSq993SCjyLMjVd1xFlP9sYkoTGYGnZ/6Q0/lTG9
# DATA B2rzils+gMmGVIoWN4tN49bbeOdt/X4ZjOajoQxVZcAZi4ff1L37Y7U5kWtwwcOw0qO+P6EyY+wnVbVpl+9UY0TBk8G4oKW2wbkD
# DATA pjjtS7hdFa0V8XgvHFGd6tq2oInMvUwCf+53iYJtuhn7i0p0EkG8mxcPtOV1ekR+Fk+mMyiqs5S4FQdVwGzmcW1lSXnuUybJwETm
# DATA J2NWVDE3UCWPpqySPubBkzJoMNBVPbXic1sV1G1V6VZw6ddjvx9pOy/LezH5wu6QBn09y8nYPlpJXJHa034yG3S5XYo5O4Llh43n
# DATA mFqJuroUcMlj+5Is4EFyNOQgyD4HzzqEOLwlQw8W/SdJmwdOJTE/GzELUYW0Dgg+Sg6VXrk2ncNpX0f/gwnL2VO991jcRJzdvN6i
# DATA /cbsdCZrnIIJtbcZvRR1dnwPfmBGambjAgkFyKK+nSdGINWP4GCn4Twa6Xu7ivWYrQ2uS8x74opW6QlFPB9+dePeV551REyvZ2Rc
# DATA hX40GKv+TBY8rb6IZfBpoExyUIVxFD5BCUuPibqHNctuNMQL7BmWAitQKDIfZCw8WoE9NVN2jA0+N+ufqJ/xcEOG+PNl23/++Uef
# DATA fzi69dIPnvf/KOujwcfoMOLRDFDV8dGFvwNrl/Va7Qdq3XjuX78cBJUflLP/flD2/Ua5/gOvfBUZMEObo9f/4MX87y//8i8fzoQQ
# DATA 0aEOJO7yOINKcSvlvchFxn5kFcS7/+471GvwMie172TQ5SV8eqBEYb0kUilk2+7zYRv9/ROyD/XnJH2JRy90+oO47anLD+irvmVi
# DATA HkxnbeWf0VdwJAvDgf4+I9PlpZc+eHjvwYM3HmID9a1bt17iMzYvqQ2WPdlXzc6mHZpMdqNXeumtXd7NiJMht8Dgu0294m1QfW93
# DATA BjHNYG7deUm2WvfSEvIBbr5HR6PODh4qeLdovt68Ze1AvcVOoSJCL2a5dWt3V/uXStHTeLrj7955aX7fZz5qfI7sY/UQvYF6x8MR
# DATA vzkLKOogtwrez1Vklr/7o8JLnud9NpVTJK/4vN2hMAyfvj7rYe+jX682a4UnZGU+ivdH4eCVW4/eeetv3nn33VuFdNqNk1d+fouu
# DATA 0/Bwq3BrHI/xj/r+0ee7KnvUxtRoMqGh55e/1BtVUw7QvsCL5bLxdXWWyB7ivdxpLf18F2PBNFHHKlT+62jwg69xQR3xS3AwCq//
# DATA Czk8VIrTR2Eveofson0cUsDtJeTXfaxk7+LOuWveq1552eW7fNpmaRr0FRXXQxgyOyq+82+k+7NTW/NBeZ+/hEr80ks0hYab8mOm
# DATA G+3Eo3RMo/DHUug8+d99BUWMLOAVdFyCDcAfSmxNpJhC7dwq3trFD4NotCMPUkICv4JreHISlbCfgLcR70xu/fxe8X8Mi78oF1sf
# DATA l26/8h+KH718K/9C/DcJMZX7GRL2Bop/59Y7owOc9rF6En7m1i4/owbiPW7pucTs6kTILVxZdqjmTz/GSV2Kac37kYcNveqf9XHg
# DATA cL3oaYds3VQmkioGsDcnXfQG6I9KvPthR70TVedj7K/e2d3N5WlKMZ2Gow6qIj9e8HB6wGSnurpL1c7zN8odNdVVGNNoomKnr+/p
# DATA eP68/JH8oG/Enm+5iQ8l3nqnS8VySz0ejQ7iSTIaqr3h9n00nevF+3TvZ5/vypU3RgdyJMhO6nwlCIs9qgEffVavfU43m1js6kpj
# DATA ZY318rnssX7ZVY3nPJmE09BywIW/YrIunUY8snMge8ViMfL9BRy95UjeIjsPT0swfGEyf+FpuTx3ae+W2rMi17L3LU/WT0fpbIzh
# DATA imYXVjRVovAfn/b8mFImPQXvGNyh1xQ8f3c+Mctb68cfWc32ox/Rkzi1elrMdIbb1Yees2LGWV6i4TEaddUBVNNeZ8MdFDJuKdFk
# DATA g7o3PueHssc6BGUPP42SrwT1DZrvG1Y0ljXhv8LaEhwb3lBxvH6cdJ7gdA3+ocpHD06OePpUkPlyh+sjTjKg4NApC0yPTP+SChI7
# DATA sKjvVbQ82DKY0zK9Ty0S3RH6GVxSeuYPHzRLhmK6mPZD7L+S5mp6vz2K7Cjii+LIUqZL6XEE2yWcHP2YhQWTyREL28VP927Ri0dh
# DATA Z4YD5WYkR+dNU9WuvjnLQCq1j5UVw72quWXXu+3dsmuaeUT7zBN0J0laAiFsR4dTwJWffPzBw5+8/+5/8n4p3+4/fOPeY/3ljf/h
# DATA /rsFr5wA6WHC5NTRz70uh5a9grqnQ4k8NbcoHOZro1xTAyXaYekTKrgdVWVe5qaZvWRqJ5wzWvHU9iwrsUQFtvPz3G3471aXawm6
# DATA S3kKn4ri3sVHk+ulLNf3cNgL1mUJf9VoQOpHTwuLQReLqkpw6Lq/egVPm2/8NmNOy8tpml3sTpLx3j1YXMvCTfUSDdmne6OE3nNY
# DATA xMw3BkgmlVCo5IoouVvco5mC3F0aIGJJVQRPaptXh6JbDb7DTNEDPn7GF2Vg54P9qABnwXQ2iT6WLZR7jyczdfBafxTrc69aLsi6
# DATA KV/fzRek1WJUoWojCn6q8U7+9s2GKx3mXA+4soVu1k2yJebF7BOb2r2k2BfKop+vj1b1Y6NMMj2cTsNO347rR4ultuy/TfP8/2fv
# DATA 7Zfbuq58wf6bT3Hs+PYBJAD8lCxDgd20xMRsyxKHpOykKQYFEockYhBAcABJbBpddtzp5E5cyaQrNTXVVd19U3ceQFasWHFs5xWk
# DATA V5gnmfW1v/cBQCVO98zt3NsWcc7e++yPtddea+21fmt56qRLZJ4rYM8/3/fa58uVKywZkAyNcmdvVJJfIifXLzC3lpLJnQqml+AA
# DATA zEf02yN0+eh67AG6rSc27MaUJRqe8vrAMXaYucuT8DQ1rNo3N969fffWrZkrBzVBS4rVNOt1RS3XdxDAoSwaAJ5EJSFjUoqQcysN
# DATA u7Y+PCar/ha9kaXjYhjL12zJe9ABqiJ0w5iU74VFGEV1SISP1oBiKItJRfoHq+bSCYdhU9xGySgzWK4m/akk/IsUDJFmH2IazmSD
# DATA /kEgVt3Qt+TEX7z5ZkJqZ06pQYXV2gbrWnIHD+1WQql7EvRe6qGV8jCB86k1AKHGE0R2yLi/gVpYeruPftyGIg+1Df2Anh91hqdZ
# DATA O8U1AkJrNlEcaIL81kjSZhNXrNlMudO8fP9JTYlDjGI/zb4Js9989r9VEAivLnv2P7QK/pf97y/xv2+9tDjOh4sHnd4iiA7J4Gx0
# DATA 0u+tLrz88ssE3MH5avHyhS/G8I4Bb3zxuqI/yFTSW+XAta3EqIS0rW4X2MIUqyBeU1xdU7/Qp0n9fdLK0TaofnYQH2xoGQFf3J7I
# DATA N4j658l41OnqX6RD6F95t9gKCfOhDZKtoW2P9O2To5MhJ8PTD2C/OcZL6v142IXOMxNVQ4BnpAcCj6F7lIQV+TFPO5+e5iCVEwLm
# DATA e93mdShdg/qTHJzREumFIaEdb1SG2Q8zuQrEuWEFNKd1U9+9OzgettrZuwh8oD4c9kUfUTBNfHKhQ1kJ1KTcWI6Y00YGoopJVYLx
# DATA wSVV9fjwtww3pPBQCct4Q0ooOoim5FCVllV7rGQMyGwqFgB0+GmwJsPfGGFgzEjpUtS00nT5Va2TN/OzU/SXKVlyJQ0zffavz54k
# DATA zz5/9ujZH589ff7R858/ewx/P3n2ZfL8H+GP3z/7Q/L8p8+ePP8Qnn2ePP/o2dNnX0KRr5/9AYrji4+effH84+e/gFdU+w/4s56g
# DATA HoGSPfdAjkfpDsc91k5RqC/xj1xkQNJnm31b8qOr04aylxwV2UQyED14ntvj00Gu3mU9vOdstvLDToflE3Q5w7O2saKUNbbJtCuk
# DATA HBO6kyi8p+8j+xhoLbdm1FwQLaD3DWdEEfnBUzHxI6BaYrfcBcer+QeoQTZIeyxSPbGlwxOggJIoodjNXr9UZrIoF+upOIvR10fd
# DATA MSLRBJ9BN2X/K6ZUH68XKBGZAq3idbZtPlCGJvQlEC5AQ3NHolX+5lHb0uid+RS1fvumrdbf3NzeuLF7Z/v7bpcDNdsZh/01t15U
# DATA Bpe6lCY+Ujeow4PFnVcjAs5pUsrB2o17tAfppWxwvlsWA5U2i6N1ShDZ0AS1WmDwLr1RN8azfedXdf98qXJ1eWK9L79xr1a+LA/2
# DATA z1cqV1dRD7I/bbGF//nsC9j+v4NN/mNkEJ/Bjv8SWMBXybNPiRM8+yOwhK/h5ddQELnBowo8gycfwrNHybOnWOJj+PupNmMTK2RD
# DATA YRfhUEpqEuCg0h6RTTw+1O5Fk5k1laLSebZLaXgvRY/RvL64iLxH5lU3gFt9sTXoLMK30v34PC9dWQqm4f949hmyPuByj5D5AUPk
# DATA 4cFIYU6IZcL4n+I7ZIg/o8n4EucLfj776tlXwBKfaFs3qKlkB3aspZXUsWcvJ99uiA2aipfx98qs9cHePMXVeYofxu8/xm4+mrf7
# DATA hsXzWfD8l89/jGxdL57YCCwLNllf2IJNHbXteyPC6KF/A+UcxskvhAicGx+9ht7ucZrcu1bft5tTs3XGCrxtq40t5Qsv5O8t1V5h
# DATA /fhbcu8Hi/uXyyXYjItm79Wa/1CFp5fKi2+kYuwNzOPcILrx9RDU6ZiMyTC752kNFftaLZ2wB7B5RVX2VvYVJcGslWcM3R9v3dna
# DATA TDwU+VE1tJNQPdzMz3/17MuK4QBqt9POfwSFH2FDUAw4w7PHyAOEP0Djaq7/8PwToLCvkTyRcuH3L61ZZSDD2E7msS7v405W47an
# DATA EGt2ekKo0ydhxl6gCfkDbC1Y8oQG9bkIO9Dj55+AlGP3WAxRctGAyIY2t+O3MTbHw7oYp7vQ1tfLOn24MhTkumwCnMGJqTT+ovss
# DATA KIKbkQhTVgBraQaLtAxkic/p+gOK0b+NRsihj9RLKZyHh9JveBjPP46s2lfPP4Y5ITLGY+kzoq1PeN/Gzy86na4774CMYcKe8ERi
# DATA 0wHJPv8k4RL4UFOCLDd1O7baoKWWRv33s567vsUX2MAu7tWm/wauYDfpi/Tc84+Rs8PI1rc2q2YzzkEQMqJSur611dy6s73bWF1a
# DATA XrrX29545/b6e+vvbjS31m9v3Gre3b7VkDQ2JB0/aN3P6quI+9BLnV2YmprQmebunbc3btNlBQ2CRfHN27sb27fXbzX/9r3d5s7G
# DATA je2NXSoi+m+NijZPsoelVZTe3fbv9Xa37+7sNre273zv+43le7131rf/7s31281bG99dv/H95q3N2283N26vv3lr42aDsGbpooZX
# DATA CzVXXwqLrRDZ6sWCjPqNQNsqAY0ObzQZilQBv65eubJ6JViif2feaZgNk+bznzOFAQVDW/iS67uLYj6ges8OwWTOm2cUIhHuaWJC
# DATA YXFlijQIFIUHInQZhYQvgHC+gn4/QZ7z5fNfijAobx4pW0tE8JP+Wld8JXNDX3dFjfNJeFmuC09zEaDV2Nt35HO8+o5fe9MV9qGG
# DATA p5t2kW26twe19gnMjuoVsnzl1tqUy7aSdbc2yLJhDjrO/Ww47IBOn6bGFsIokmT6UDe3ffQs7hxyYAHhV2ifWcVDk4MMHYjZCkJC
# DATA CpqDG/6sodNrOHO3+Tvv4C2aFki5ATyRoU7qajzSb7Ku6R8vhWWDk+tzYrJwLgHlAM95wiT/q2e/Js6Kj5DXIiv+DE0RsBVAAMFG
# DATA q6r08184rNo5jmkRuA/0VOYvD+dBRryTjfAKPY9MRs60JJQom0k1GJ7LCQmNX5Fc83vsHEoP3qHylQwI/4Hf4geAYibuI9jwIF/A
# DATA AYeVoDk8rXDCnpglic+7uHUU922emZej4Avoyy/43JBOBMPiE9hfABHFVSfKSDnLgaLWQ4tXB1F3dUHgY4ESr4m6oS2KpTjf2Etv
# DATA ru+uv7m+s4GnUbpfrqm69qVM6e3sjGx2lSSwPnrf07ersuLqVfSghbVCMv0DrRyybmKGT1gAQRkNHxpZmhcUJEtgnZ8nTseNbCX9
# DATA UH9qdVkrHqRFWgwSeQmuP/EUZ5viE+13RSvi7QJ6LE3wEwzEyezdsM3uJFCuk9OEoHXO82rgOydzKa0um/GmLSv+1m0YnrV9cSxs
# DATA UAJpmm72cVQlq/z8e7Zc6zCSZ3DBStNbuGMKh0SXh90Owf/A7NOfamk4AAufUIdV77ln61xJHUxlz4xJ1diMOYl9DC830RRX8qeN
# DATA fLrScq3LKjbqf6o/7qEl9xDcb3a4sPpHaQJUU9Zw4DkNJt3cWucGUBH9brd/0Opubt2/qh56vYbBaRqG6mrGRLrXj1WXwokXCkeo
# DATA cgnoFSMjJiUol2k6FHnZhmVSYLBIbdwDobt0STXEdwPo44VHmuwfMhhTcZt3SUtkSCg2BpldHD+siEl+xIYx0BO+IKP50+jxQC/4
# DATA FLiu5KjHxGI/IfXO5hAJ2yeeWFY160Bwtr2akdghITPw4ic0dhCm4lcovxadDgXczToHVLdsTivdfmFG63YWynEBPW1PUBe0Dq5a
# DATA 8uzXfPI+pq7/jF78Xsb6uazq72klSH+5gRqGHtftjd337my/7clLsSlW6Tr6Ml75nZNzZUmKl9F3lgXHQxahm/aJ5wn2IhTndFwF
# DATA XzIyS3hhghFZ5aAGC+iFlcg/tr4QeA2dTxzura2CEVE79Gql0sz6Qj4ga//PCenhrJ4+0Re5tuunY7LRWhRJUh+Szvs0eXvj+413
# DATA 12/d3VB2EnjgeeqQJqDzX9tKAdsrMYae8uuiYhB1NoIWpgwj2vOv6JLtMxK2vmarxEekqFvKldhm2ZqDitfv0zmUEnJ1VaNhdue4
# DATA jbn6iunp1An21FT4838XtY+spTy11nrRU28AUPsnWvFWHvXQM/viVMVUmAvVhal+0Y73tijfrmu7pcmikIvT+DmxuJ8qG1HAx5gf
# DATA 45i+5qHDoH4Z0WrNtsWbsmZ+0lq5ctUeTbtzjNGMDeUhUJMiZeNla90L001YOjyI3wPiJjs8Gffex01GYnS3dXrQbtXVjR7lYrDi
# DATA DsqV5CD17encoxrHKJeoPWdc8v4ke8h/6bsajkRt4kDgSDWeu6K89/uj0KtXbs26nKyEWd6A5Vay2aJTM44E74PpjB7glTVWgJ94
# DATA gg3MTeLOW+swczt339kxXBetjAPnlnuOCBG2oHHLZdMZ6uZcBhAiGnNJTrcnROiPeY8yQcFG0Ic1X8XicBftcWA0BPsQO+RTvpwm
# DATA SXqZe3iZHP69Xqo1uU9oBE1eGjPvFT5FenjZnXJ03OxlIgdxJUhp/WLYf0CiYNB324uhzGYTcoS2pe7CqxJYh1b1iHxfy0lS8lan
# DATA jO57/QfFFyXqGoDEeOx2VKIpXDnFpL62ZBg6LsRs/PwneIJ8DFzrS4vdUlLGBs3gYuwegm6BY6SoXghZw9OAWSCBq3uO6Fj+xe+l
# DATA SGjcSzT0T6PCIvOKNTqaRhKw1dgUVxDQKzjvjbd4jeOwa+h2IV7Co8x/qFy9c/1EZBunoJZWNMmS2Ymp1pY6uB/UxVQZwMjlQ12y
# DATA dp1GyPkATVr+jr7be7+H0foa9lVqpF5wkYz72w2fxCzyIlO7Wgx3BfCRWgE+y32jCU2aOul4f4XzWI5PD41MYvSxCumG1lCKh3+b
# DATA 4E7wlXSA5yF1l1udD6lKDl/F3BHDUocZZoe4N6I1UDwNNbSnlpcQ5tL9cjnepDVcj0LKRl+L1qSjQBkKsAd7dsiITBvS2VEHejYk
# DATA F15pep+jP/GrxPaVu4YJnpMuyRikW85K6DpFVDmlrsUSe50jFgmsiZinpj8baOPYkywiKV/EUVoaUkL4I3ucdIRHz+VpDFk73Xe4
# DATA q6rAdITEQaag7T7nD/RlCHfYFMdLJFAdSgWPdufbUP+3HKjCkv8RONdvQSgGVfn5PxkuxqZKYOakK4N0BuooiqYBHyceqDkki86u
# DATA ijVwTkH3CkS4PR2UbhCZzdJbB3m/i/nUrAmSmrrdRXywMNchARJ5v3ufMgXlzWHWbY0697PmqG/HSaEg4JSlK9Uw1MoR6ataWpki
# DATA z/9cBGLjAMhC/GO8YaWZJUMG3t6TMv7st3jusNbyiOb7sXWNqAarNg0xq/A4nN1hOrp+CW2Dtk46/kfITos77Irp7lwtCAX0svFo
# DATA 2EIgCaYEZZEAuVZjySCKEM6/uZtBNMHjHob4ch6lbussG+YJZnJNWkcjxDHv9yiBLPmJXhewFg5CZ7QV/SF9UxNzsDH8TZ2Yql7t
# DATA rHXatY9S84Kfc1hItbBe4Xt4vR8SsUHWWUy0Xd3fCIVLHPE9jdpX5WvuvrQWwqiBFmWRLZFWaEbrgYegrD6FgkBHvfBt4E/X3Pht
# DATA GpfRR3HDnacKPSmtJ+cTYwlRdw53dqZdObi9IO9Uf2bldaFk+4gk2qe0O1Gq1W7uyuZH0gZuk5+Io8iXaGZ4rC955ILicQG/5Zs2
# DATA Vt8/I5sbmy2JFz9xDBGuJ4xZrNi9qIAWqZ0X6JEilcVVFOvw5HLTTs4FR3OQ8y12hFMnk28lgmrLuEwCNNTpVcnZVU+vYHuBPn+f
# DATA QZT63bZGbSJyWvDP1FlO2FElBYV6Mjv8IxqUn/9YdaAa6JYcfa/kCfVVcaE2+1dmlAqpyYuIm3upnnO8TzOcU0bFX3NKoayJsqH5
# DATA mOsVYVAHtDxC/hGrq/PPhnPsFM+FMjVYvFTJRF4PzKe1F30h+2HJCR/bYpMxEjrGtVDSqs8RnajIWIvb5G9CMBaOmFdsLJ3hqFE4
# DATA ZdpLWSFR673lftkfhCoflWbsl3G1V5UgTYW/xG/8+bqIEhwOcg7N111L3XOyblD+JTgbCMc7K6kgDSuQs2uwBuQKSZuP1dqh6R/V
# DATA Ifu26ZxOsCMR5ipJE8EUlHlnQpOCxQpsUr+GEX9KVx98afRIuakmofj0OLRGqYSgLvHqzT2HEkBRn3xLq8gFA/gLNQF7d5i6UdJx
# DATA X8eJx5ShmVJbO+xy1JiyZYZvqcGqwxwsqWJ9qErGQNsMoz0+tW1C9kwSa7W65l7Gq4KzWOf8PRafHwQ4bMHMnYCoadqxOznsnLbI
# DATA h7pYwLK6J8U9DVE1IjeJ0+n3BWYdsQ1bvWQsxhl13BLTdb0EFEO3+8y5e/zlduOjeDPyM3twxRFTSHZu5JL8Y3SvlxwZOW57vmdF
# DATA D1k7RAMArJL/nfshtk2b7ysr+O07NzeaO7vruxs6HmZzY4d2rDBRggfCE1Y6Y8ZFRvYi5jpjeThvk5sKODVW4oDzqetQogfnflrf
# DATA UfnXl1acmITLnHZyBKt2o8LY1JfHLxilvlZIPL4hsUo4kd59jPRKgcLoaDz7HiScOjbrRwffoBn462Sp/+qrrxqNWM+yHSC+nTGK
# DATA hCAHZ/c7/XGebL6z/t2NSjLOOTEC+gM+yKx00b2R2P5gswwQDdNqkZHukh+N+6NW8kMgCTzYaSEfUFz4MIOpHWcUfd4h1CLM3tUW
# DATA LZbCMsYDE24uwYjMAireziN3wn13jyr9zC1pWwfdySRNen4NUB2kVAsWU3pWtEBUrhLobNqHttvqNRlYEu3KTZHmSzy0Cs8yxvwf
# DATA nnQoDbzlyimYI8IQ2g0kaWU4kB+WibLJTdIL26zA2oPJNaE8qHTIK2xDpAKL1TzoIE4bremD1rBt7Al491tsEmazOgWbyHCmlQsE
# DATA j38mFwzb4PMHvh3lSLFH6pI3ISntCSifH7NnjGclIj8RYx7/RYFPoXfjK5OtkLAcCLkYUhzwYU72jEw4/wBhsT6490oEGs72nnec
# DATA S9i0iP16+uxzvsVGIxRI1HSR9HFkKkRhQcWbIkhiQ7vPgcmU710vlTwsHL28d8cf81K/XHqjfq/Gf5bPlysc7Me15xm0cv9kZ6SP
# DATA 6PoiPlS+ZgrHp2iraQbqklsw1qCG+Bu6R0Q4KX69F5wdv5nyvBeKfM1jz5Tr9BuRvgW7hJzW+AJfPGYS4Lkg7ZbQowH0+EGJQMEc
# DATA t/QaHEkYB7W3tJ9cStbKe/U1T0zDhoNZwT3Bb6aO7zfiFYFq9iMiYVluiTfSI0O70WdsTZKBo+/HtBvI62y3R07xO80xgKR+wpvJ
# DATA 8UL+TAz7TzkgnS2+irIMFnTubh/7jRSGI7DpVXDJMFJHZdnxi8rzdbtGJfiCuU3y6dQqZPmsUO4Bu4fCyZw2BZsI3rmunb0z/yvi
# DATA LDllB5igYPfOHeH3jD+EdtV0uuF9ny7+YGqcQlpz9av6G9efOTMpFxik3ddgKfymfHRMXlBrMeb/ltTVbkc4DeqZngGrUDgkyw85
# DATA oNLYly7gl+J4N3Cs9j+RDfEjjs30+FNwgfNExxP6nItzK2B/KUGHs/3wyQ6LVwhV7G4e5yXffYskxk5rIBNxQS2gkXe3saR2emq2
# DATA /N1iv9ONwnPdy4JZDubz32B+eAq09+sfKLDw0yCS42tiSR/Tf3/87LHIOBedy8GAvCr2ONmJ+KY3Gqbn5LgX3HkLRTiR7Eh/3KAh
# DATA P/mtCduiuEJqkzrB3PwPGNKnFFz56Pkvnv93Yd5qflRIQ9Tq9keOa4EGRGpA1+kfE8V+DC09CcWoL3TMiwC8NAqixsTFfmtLAgYt
# DATA cFkRFFZXlP2ZmyKz89rSa1fVrByeMN3Qd9i/ju/d7hGy2j3yWiE41f1wVv7ZGXEBUUSt2U/p5CNnRHpgjaHIbi8uFlOM89r2XahE
# DATA iXekE1cXdd3Yj8ISsDGSLPcrNucTl7QZNst/taJ0fRFbzctXQmcfBnbMgHUpU6a2banMADJ2fu4MnzpWCbSjPNtAJ98tQpMsl/Xt
# DATA P8lnKIqh03QNQY/ez87y0t4laUc+sW9XqWUPR2gKnu9+Wfny2eZ37/ZCK9LYej1wN5v7cn2OgyM0HccD7XRPld37nK9GyA2Vb//Q
# DATA I4yN+fWIr1vQee2hrFg+pnqniXDun9Ma8IHUzI1K1cRhN76SjRTKf5VjZ4t2NXL9a82+4NJcVaGUMga1O6vKX5nldCrORsspHvg8
# DATA YuN2Pxf480VufmhBNdhu4R0vYbVEF3mKC4zuLK2SfetrO7gYzxgerLOSxppje2rFKd/dffzR8je7E8wOABkKg1qMD3jRfDkeZ9/U
# DATA vgD+Ia6YiD1Xa2fZAP8QQ5XlKWgEKjzZ04ri8hItjtbhlxrBwyJXnAL/gF8qJ/mv6FoND3dCpkgwVgrm7LfojEPhoiZE/PnH6mi3
# DATA MRIsYTDiBBOX2tTmb6hZ2TMbfJ/GbkAr4ltLigdBMW4Aii2qfKmvJYpOe0fcLqKV7OgoIwMhdL6kLIez2NU8I9INTxtTsb0Hf/xe
# DATA jYfkPO3DWrj6Rrd4VDRcAq3GtdXd4wHycyfOOgxB4kJBDJLTLo61FInedxm6FPcQAZzp5CLcu07f3NrUZC3wUjPjUNrUJuAqpiJM
# DATA 48GmjQapKIXM+wJqB5lIvuSIFCQ2E+0kkWoSchMD9bBghMN9pxiWS19RX6phBvTfQQEUiddbUcmeoSJKZTH+hhZjb2m/NtRoRfSk
# DATA uqzxi+qqjL0c1rcIDQl+jY6HDCSu/v6RwKG3O/QY1hSTASAmOMgoD8lRrtVu0xMQyLKjzvtp9Hby2b8X7lzc7D8D6kfB9KcUqwXr
# DATA 8wVHgSoLVcI76CluFNoiFICG5QhM60PyoPyFrTN9bC2MrMOeTCBGctFffoHaoD8opQfjThcTadAlgnXns3vSyYWFIE4IXiH0Ca4O
# DATA XZwoOYB28cDXw0G/y1fceGIqWcFqb4j5ULMe0gcDE8sdFOYV6EGPEIKzi8E70GCPEh/o+DGEK4YDsRaO0Ib4x3GeX7oUC3j0pS+T
# DATA gALPUEtdqovypkEJU7Tvp6+8omKTNYnap0yM69rnh7Z2YKesaym7i2HDpMnvx/osqUCgLMNc2e2IkylXc+NmyTDOJ4VlDmexQPUu
# DATA Vm/BDai35OSw02GovOJchUdvlDEUT9SUtQzPCKfwf7ITQq9d4ZzrK8chcUdVcvP2zu767Rsbzd3vb23gsiI3gx1CjIxxevsMtn94
# DATA krXH3WyYTnyrIf+vdNDvd2eQnnBhloSd+VT8udFIiprQPKhc0AFr5mE+xDaKX4Jf1ibkXcjfUoRfdg5bmSe0I/wZj10t5JjY2kd8
# DATA gfc54dQ9AbH0qYQHO95T0w9fhrWlbXE5Sa+HdyOh1dUJHuVrMu1M+7j4GlX7r+vbYNdFK+QHdSvzDcmUEe7i0XBXH9kOERv7mSVf
# DATA Yg3HWoYP5jaVzRY8v44Jnk/imDR0zfyFxOjPEK6nsO5Z7H8GI2dV7LDbYl3M+eJU1gAzquvZDJ3yxMqL2B56iYBw4mLL9Dl67Ggs
# DATA CszQiqII7+bN1e5vcW0iwBXXFYF/KVoxXQ5+paQevPljYL4LUrxH9efuNNYT4jexw3/iBlK4yjFpuTaWqY6fQkbXUA4c4fVeg63h
# DATA lcS2jTb2SJln0195X780JsSGXcDKPBWRuy0fZIK3Q3T14OLRrrmLxe5CKZENCgtuMaNnpBNj7yxoy9/yBTW2tHTv6Z2m9zOv3ynq
# DATA 99qkqv9em1TX9I9VeHHttdbBvvNE/b3MfnL6Y3E2w6geU2E+w8CIR8nFzocnxP4fsWPETxEPRbkCGDz1T4IIib2CBUBB2AzLDp04
# DATA 154S9WQZo3e0+b/u+42SLMGem2JxEhp0M73ogE50gtJ/Q2W2rJFhypiyOEMUOnjVlZ1FRfvCEx4Vdkt2LZaSPyvuWb1jPK+iW2Gi
# DATA fLFmWvHJEq6gdDUkCv0MgjoKb0IsIF5SNGO++LbbJqM/Xpvs8h9XJ38nDvr3VGwzdQuVXA8AXCfjCe3ZkXBWFZblB0z7UV/xYK+C
# DATA p1iX41+Dz5uY1gBW2XTcg0Ryj3QH7OhrPFG0PYMcwWIXOXU4D0B3/pSOB3V80L4S+6vBpK5W7QCfEEqocIVN99FXxs6tlEcM0u7E
# DATA BwGEucH5uC9pRmIOg+hIaEgSf3neTgRMQhGc+l3uQ67N6YlXGCnzR3TewVu2wiM3bsUOrxyxk7PCgUpWSR7KflGVwFfavWzQM3IY
# DATA AFSKEdv7imvMLnwZAWCdZ4K+5gAacuoSYekL27I95dradlLfu8QdM1wXZIZLZrDCdeleKQy/tPzWg+gjnX21+CLBxE+EGEC4I6SJ
# DATA GQE4LjaQ8mfwbkbY00FcJOWan+/+cVLVGfxbyRvwmM/hKQsg/mKPsbhhEk4QIkHU64Du086oaEvK9UfTBRmavotfdEvME2tBbXhR
# DATA FurCORK4FhBQfe642Tjp8E11EK0ZBnlwp6ybfnpgbvr55/ysadb1/mPNvRhqrpA6HFQd45ZOE+U6pM++Qy/0H7cz8ISu46aEIS6P
# DATA RelocxXzysTmyD8k9gmV2pje5BbOkad9ZXs9bfVAAm8naPaw8saJ0z5/BF0XMZk5/qvcyG3X8JjkPqfH4IWQyRXVyC8QIDB5+0Wc
# DATA 2CxBmx9dBMP8L7hzxeKuAMtE6HbvYs0Bpaiz4K7VYqLsev6YvGwZQ409jaewzOmzxrtK6yfYQOiMZwkmMek9yMFtu9z5bmbekew4
# DATA 2+47gq9q5QLe6QiUTA72gguBSpxvwZtNJ7FOxO6YedkcGxFW2/+GLjgigPnAd2gvTWKcTzkAKEz4DJvPmhjI1WT2pAK5ShLsgszq
# DATA QqH3LtIY/+PAjPUMfDh+Q28I9T0XP0U2gx+1xzI394YD8KUZE2NaBJEUbnkuM0uCVaWM3L1vwJOUrD5/0GYQTadD6GhWIjGbPgCV
# DATA jxBkhj4LJcgCHfgmOxwEmc7BOgNEItCoXMnE5aPBoCPDnbo91bLarsf7RcJVSIjzhY7+rxo2WkwzHDYqxu0W0UM3w5vi/oMepmzs
# DATA tQb5SX8UXn7bmM/p/X53fKqOG+NONToboIkpPej02nRdxp2u2/kG8aKf16meuEMToe2FQteZ35qqKBG+kC0ucT1t6y770Q64VI5o
# DATA su6RqG2R4z8mLtuIhsF7aqIfpM7Dm4fRmJ1ctri0RhP9Uy3lfkdiuIL8q2wdWQqTlH+pY7A55iygKghK+VIOs27WyjPJWV1fmOl4
# DATA 6YHLvp6sLQWWRq1b94Bwh51D7RAKe7h/P+M8kkDYbLiXLvhuoNMzz7w2MZFr9FNHr8k3y8W9UvFmHGGmY8ukohNd5tq+sNrlpLRU
# DATA KSeXktJaUhXFD56Xg4mmu5SSHVw5M4bTD9sMhpCKp0vFDEY7pig/mcDTaMF1VXKwnUetY0IklTZqQwvcuZ56wq3CUEaPJk5mBdXr
# DATA IZCyNBZ01VDD7HVcKERMTUt0+yxtXYa2ytBEtXQ/eFx+g168UW+dtq+ufdAanl5dg4d0Thx7oExmdhTyqAbJN/aiioW1Grz01388
# DATA YCDikmnczYZrntup/0rp8cnhsNbpmzxSi+zVpX+FtCbHRlMA1I03pxan9KfNQAmlouETbMxHwkDi0mLobocubAuez8y58TjTPmj0
# DATA R3Uw7D88835WWakf2g5qlntb6OpmPNzY6W0SUKNBE5vbqwYdLCgadT5HjLgDjuXZ7mDKUNtR1w26+HYRW6f5dwTjY6gQvCk2kpKY
# DATA y5XdXJGRlqLwFf3rXovZxSJ9iHWsEu1ttKT3KTynQKJxeun0bWJvGlul5hFjhg78g3VQzuwikyjbpJWjg55/AuY+pAFLSiZ2Wn7L
# DATA 8WQBHeSNUtlJOt204GjDk9Zt187U0TT5vIvr6e+ro9qgf2iJ2+qAIIkYsdf6SIAycpFQ7ukO8NqIoHui59kYcnVPIu/sKYxDNsiR
# DATA MHxfwDGMX//DqqFXmSU/Y5W1RbmJwCvcQRXGvcjlwnsom8J8P0B/7Epct9vSF2CW6hRMTKyiLpVqwcRw80Gn18P76ChJCWs30+ow
# DATA djng5zi5CgYpcV57MfwG1bP9eUar38wXF2uvsR8LDwUL4+GxmgI7tt8UQiuXimN7bfcQ9bSsjkAZBqgrjBkeNOz0ujP7RM9N6AOP
# DATA 3T7iJ6EVj75cjzisz0UwhV8tR6jo4pQ0fctw//woqzkp54h92ZhfOxkTLYtmGz3Bu5GMeJIV0He1NR60XJEL34r75Yq0ZEsRMNYa
# DATA uyPUlB0nd+LA415H6va27LuHRtozZSMhTYmiDBUh7lFHPIGZt6Q+YZ4LFdTdWdlk0oCzXCSsunR9Egqlc8RXzEWusQ44E3shuvT6
# DATA Qr3v0ja216A/PKZEJYa+aqyFuaAu00ldt92JKOrqZTl0e/e3yIW2B4d8Vgxa2QkQUK8ibvJKKUfm50xMKRxGJZBCQmEqddBROCOO
# DATA gKA8IZfKRyD3sRHCFRBL4aAqgWQTCmvu91zvBIrZ/4K+SLJUUdQrz5BHF9rTYJZFRf4NcLpUC77Pq3r+uowlDJIatjqwInf5s+/y
# DATA VwlLWVxfXTwZ20dbZbPHrG3/nR2N63FX10dUj6cAKlbEOYkul9RbphTP3UBBGNsXwNrLyL9j0QhMeroq5qImZpKaehsTuxxZ/LNf
# DATA jeBimbraFoxM1W5SddGUBKHzxMG7vhi8byGmfEuFTcatplHUAvGAZ9iCbwCVIPUcOC6EvsCdC7A8on4WGi+o2y157j2Bl8NMWH10
# DATA zwliWJ//AiPZVDJ5gzHLbywUJnPhI8RWhKbgOZbUL4RJal+lU3KXb9JPk1AYEaaBQb1VpBwntePrgnEO59XBWZK1ht0OyVjCi3M+
# DATA o7NW22quT2iPA9DhWyNBcOxA453TDGqdonScn7Ta/Qcu3mwthFlw/UYX/yO9Rhdn+IzqPv+ndBmdg+b0AMRp1CyC5zO6GPMYdWFJ
# DATA bWgScSF1d0NNBQi7bdUjsLsuvEHMTaseQDcYtcLeSOKT3O+BDtb1MzzESMOxFqiKbn9Me8U94uUP20+YAROKNx7UHqQSO61YuQ5U
# DATA XIpmyhiPIgG5v9N+glZQ9ddOrrZf8rOLUYUe3wsjvQhDj1x0uwJDJDGU5bs4BeBBHYiuU2zwFM+QEEnILmo/NoVNA7FW/5LAEXK8
# DATA 4yGoGGAxgJhrGeChuG5IUVQnJp2vLUycYviUKUAQbgTgE3cAvuxXj8JDOOJd1BOCOPTUEh6eiKWwGw0u/FQs0Zv/sWgZ73Mls9OK
# DATA jNIWbAW3FJOVTV/9xM8xjCbtGXWJdp7CaHqh/CFTcod4HuXKiW8KS7tO4F+cNw7Ov8/h6e9V/NzXLIN5QJr0yCDlOkk/fI/hXjt7
# DATA WNGSYEZXgy2NUD0TNieWDef15NolzIFD/5niGG5go8jl++nzn6kcsJ/yWOGBm76WXHDw8iaCkqNyZ9TdXlYSlY6inoQpMyRDHU4C
# DATA ljzlG5Wl/tWlpUnhwD3UDuiTMokSirc3JTaodyVhb4pG4IBfjvgRR3NqVFR6quJUE3bECy25tm9AS7bThCLT2a4pR+J6Ig1OprlS
# DATA 2JJoU51LBpCOzyUrEyjhp4O423BSZczkecqBK3atQV6U1k1A3TAF65KiHnPkw/tSHT8nfzEpONFiBd6URpbf0CwZtDOU5vMEeU2C
# DATA 6b3OlFbKaOStIRobKWcqo7lTo1ZbOPu1ZIMSiKGwANVyAn0nT7BuWyCtBwjYQR8RiYI8uke1OMx6KG/N8m6390JcDhUE7T+LxuVr
# DATA W76sqhD/y0GJEOp/fv98LUv92fyT4l7/VoixpP/aoH+A2py06U7iK3uHxZt1953FCNAopvTw3sgDEbLEFhumgCwaDGPgDotNWu1O
# DATA TtpvycK2t2ybmqEIpr2SdpGYbTR7fV8Qv16wYroidwgiT86+QtAmf88N9EI3D5on8UfFuCJlgiP+X8IM4QRx6nmhS6iYzD955DuQ
# DATA 2l4YFJyKPzaJ7Yvk5V9oqwt1tYl7qSQ/5AToD99n0GrXWDj/9UlNmkALn0FwiloEpaRjDtQdkB6ki2mBL7+V9T6hmWNYpaeFSb4K
# DATA JaZq1RxzBQio+GBfX3PLA5FL55wXPgyafGb60FYV/8O4tUpqMhaTgTWFfqZx4r6OyZIfW0DUHLhS9g1905OVO1NM0LwO2OyTxDIB
# DATA zp7iiCmFcTXikLzz5XKW8RbAZaitqF/b6Lhxm5IyBIWDtZvGlBOmreuBfG5DG6PS+SHt559bgTOSAMKzhpJt0ukxf6H59sb3I9vg
# DATA f8Y//IRNzZjblj8JaqTdjmMZOCeooNOWwALYYpDFtQM5UCiT/ZOZh9YVW/FgAjw3ZcG8dVwB6ol2ujPKILsl89976WYbhDC3YUf/
# DATA rsOW4Tb2SeofDVsWUsDe/mRK9uu6e8ajZt/Z6g857GYAfxgAJnJ/37qzTRDRK/C/1PVzpQbkJIQu9HLYZ6faWSp+JIojq+MiVXHB
# DATA DRhhJE21J2IUoMQWN/+k81NA2S90Clr+JoKOUuxv4iGxh/FSc0EaFoKnCzNKPaWDxWHtwxiDuop5w4hajN6H+PO8dDjfTJZnT1zd
# DATA ZX7lOMgX+WO4fhiTYmC2qXBspRg7ZXivgNzwcSAul6Y4gJZfFHjL48UREMOwd7Ea01ANA3elF0WqjOKgfUM4lf9R/r8vCjuqM7W4
# DATA Am6Yc5vtsV+gh4G+JvzVs19XEsFYi5o9HXinbwA6UHyXaaO7TltF+HtG5eprz8qC/VWi1ufE67NcwLXretUpbx5bNS1dFeprflfY
# DATA J4IAdNnjdKw/t+xCAakoMZ4x+UxX6i+wGWcCml5g+8cPf4b5nkrpxm9liqzqGCKG/REIQuy3CJusrprYgx8csAx/8JWrJZmRgiEv
# DATA pMKkuO09SxghHonKOAorUrVYYCnH7DchnnVks0TBMWdGLu/R3XfNCo9ppMj60EmmgXYEM6aCkvvRD9qITZHW0ZylF4JUNb6DP6Id
# DATA PWImG+/0/gUGqO7vcOHUgNgtQ9a5Yrw0dH/U6axWXCQhaDhmuKLrW6l5wbk/v3QJHlWSS5d0C5MwpXrF2Y4OghbULkFfB13y8z+B
# DATA I4RFDvyrifTmiqq5kVJVWbwb7uPOKqkn6vYzzx9wwnFG38trjF12kj0sra6UF3RSBJK7Ynh9Xg0g8a07O7vf3d7YaW6t7+y8d2f7
# DATA Jln++UNe9IRV+O7OxjYFUVinpX558033ld+KBy54ZJ2z9cVF9aN+rrox+RvDvdsH9StrqyuLxa1/Z/vO7d3mxu2bzZt33lnfxPD9
# DATA 9GQ0GuTQNpKaWZF0a/32xi1TTL/xm9y5+2Zz6+6btzZvmMKOhDUedvOSs6pm5XFr7V2ro5b11nubN6Fn62/e2oDebXxn/e4tXBoQ
# DATA P8ZZOJB3Nna3N2+YuW61TzvkZKJe4IpFV3ZlrRy09t7Gm2/dufO2EETzrY31m9RslC7EUg8bFSMXhZi1CO1uUSa4UHoetEajbNij
# DATA ALwf4MQPsxrBU2e488sUNdeoXXoldQU6lTdSqleoF3gbWXvHY6PSPawyPjDlJbFfs54EDEY1dtRtHecNanJKYltq/3KDAFahhZBd
# DATA XaZXNnPAKsIMCAECeQFPMEV8HmTKM49/KG1ZXrkBkJQYScG/+rmS8PfL6b3hvR7ivr58IX8/AizVBo/r6N4jaaLEKGpOWMkuZUOy
# DATA I1A7/sF3jCLSOXc6g9YZ3mjD4PAaooZ/461Wnl1dqx1cXZNbNjUtCg+KI40cD+pIVjhpm07a98sufI6823tfBAbx0GrdyIajrewU
# DATA d84PH4y2xgfAt98WqHroifUaf8Ib/OUj6bI77Lu47uwF61w6lMyLSrJ7NuA/g1WxJ/YzNPmJAySBF6vci48oswCbBA2y3COEkkHI
# DATA 2I/I0/jHz56SsZrttgTh9DSe8FQo8+hlLdg0zpneJvd6pkON9FwQXYGmXwYa3tm49Z2d3Y31W823dne3dqgmLOlra2urC9TU+o13
# DATA oL313bfgabp4vzVc7HYOFrUmu9g6PM2qD7KDYb8/Shduf3fz9veat9ehzlvrO1SHLiSHZFPP6fKzeTAGtV9uv68sr1wH6ob9Ze0n
# DATA Ut/wHgd0t3bJjXBFEDVcxGp2CP8M0zRdABraS6o7SaR3w3FvkVqr5f3D95P963hnyPAn+AA4YuOVV0pwvieLqEcs9rLR4rjXeag3
# DATA 6Ut8BXSUpP8tRwbx8iuvSMWXkw8SOJoGSXXjRzAz9JW92j6+feWV1PoQdf40qVZnd1Bs3Qvw/7OH2WGyKO5cJJaRj2QtP0mofFI9
# DATA RljQ7LQPisXR0fV0AaZi355FXJkmpRUv+UA02io3LHnOz+ij5iwpcnDQyuG/Hjng42E/NZA4iJDBiDhSN/isPA9droOvqumX3wH6
# DATA R0m9CLISWTXo8iTOMz8lBxD0+HiEenrMRxr3Q3VpWXNQBYkm7Z++j82TC8NS/9UrVyoJdcVNpX6ajVoIfQcjVvXY1UGND/YDHGjD
# DATA Uh9Nv8DtMoYeJs1YVUa3CMQtfgkUTVLAsRBPg11Ee04srazMO2gxKODt2iNv/PBgxgwcnsAnSzR4dcn5oNUZMQmQKFZSUbCd06w/
# DATA HjVWlqRjeBzaMZxORm1C1wA54x3CO2LbGBwL7VYXVFTLKE2NaBdMPGDFTK0aYFu1BRHtfSPrHqFPcZfK0Ydi3LDgg7Gi7r0nlo4C
# DATA L4UKgNXxm/REY/bAqdU5QgUkm5KnkBBFoGS+iL4EhyfQQG0Ap5u27ZtWgp2EXV1Kvu2U8TyUvt1IlleXl15dmXsr2a5K4TnGlLVT
# DATA NehhOs6XsqqgbcbqjfF9ERN+1joSgVDlHq/i/97cgMMnubGxvbv5nc0b67sb9LR26Q36FzSF4F1aUZ8kyXPHWT/8TDDg34TDCQYj
# DATA ljrrklBdYz0cKOsHnoNwENTEqSnPu7WtjXeaOOzmqA9Kwzb9XcJOgGJRLtfaneMsV1NAvSaxGGvCeY4+DQLu05SXcKqR8wAyeWs6
# DATA y04LNUEdI1E5+YDbe3dje/M7329+78rSa8DqYcqAyG+8BfqQUxO0lM7p+NTKQI51d2/tSBQR/nl/ubkiATKtNtAcEjEygxqcWv0R
# DATA uvyW8HwR/sDc5QRvkJlBIBsMin9bN+aGWImsjdYErLxX91BWRzEHHYTHEElATSOMr4e+SP1eqZQur7xaW4L/t5xqyd6wM5iB0gri
# DATA dzws1ZYrultVv8uYUbyVg2z5oMDPBjuhpvXBsDVoco9KUIPvMEB+UkyjoRVObBOEufGwyPhhzhiH1rgK8sFBlg2JzA46vdYQqKA/
# DATA PBUBXdMbHjuKcIs/42YGYWDaD9Gp2IEIRKcMDKH7qcrpZKP9ArlUmV1Qzo+P0nLh19QQ8gxPhW7pKP3uxi4wQdyJi8u1ZVSY3oJp
# DATA qifnarYm+OyGXtp6cthFPyvUrOD/MPElqSvl8rSZXFlaQmbYIcM5dwGY8P0SCLHqkqO8t7yPNLq2tDR9tvgwYfAiRzPUmqroHHd2
# DATA ROGwlY9N9MH0tQ+jmeW5447pnkS0GZBE826WDUq1FRNE5BbkBXXZm51HXlbzQ4L4/0NigQ9/xTmJUcHBAL/dG1vkF4Vye+2HIMYS
# DATA QBIwpgp/slyWpC9/lIQAyGQ/UWlfQo6L1yK/46xfKK6QuFvluyAliSgVAu8iS8YWlHfQ+Qu+KW5Wl3B/iRjQHB0OiPrJ30zkjWa3
# DATA 3x+gJxmHDlYSFGyaeDOEx68TTzjLrjfq5s1Wuz3M8px9WVLUNOqztRbgqwndZTXRVtk/7HdNJJ4eUDxhjWuA0IUd/TsyWJampe4s
# DATA sUiTyhGFjOJqJeexKhPltx04w1gXYCom7qckSnzpn65fO7ddzpQqgzP0Y4mY9lJdqcA4hUB8R+leHY4F56kjHgbzgKqGM8U6tNYh
# DATA G2sTul0SYfHIHCT1gqmhvmg66RLsH6rPsmGOUs4/RI/P5QOT66iS4uEnD8gp1u6ACk9lyeACLes6fPzM+SE2fmuLoKJ/k3KnhiwA
# DATA tOTUKn88bpGx+wgUWHUf/wq+waPHMPBycn6uFNe1leXryUQ7TUBx3JVc5x8uJT84tzsyge+9Uaqz02z5jVdiDaEZgaV03tg0P1pJ
# DATA s7e84zcQkoYRRGDfXFuakkCFtCuJh32qzXePEsqM8gQTGDpZhCRq9hORsHlbqHPW2hKt8eikP+yMzqz5J5FW92ptbZWvfY5SM7t6
# DATA U6SWxqLnYohrw5QAk7dgEYzaadeWfIqxS9G2Kygi8g0ZpnMyZdgmirW1tesLsEALM74e+5zTPs2DGW/ht88NTU6oyT7f/iT/kPxg
# DATA 8V7tQdbtVgkbii1foGx1u1nvOFt0cbpfUT3lG3RgzOeu/UR64GzPs0FGtuVF2C2dnlWgk7cOMASCFTfoqfVyhIIbOTa+Mh52ksba
# DATA 0hq/lP2hB7Bo0f3q0rVE3Zaca5KZvDLMfjTO0N4w7NC+wJk3e4MhDz0T32VDKJcTl07OQ8ZDcwq8Th9leUJ6Qm1F/l2VlYEiw4y8
# DATA cU+A3YLs+n6mhz2DZGBPeyRz7neggCb8xcde2Cp45KyGll2t2/TfqtnEa4WC2oNh5z68duvOmB5cu5WZ84FktzjOh4swfcOMRYrF
# DATA k9Fpl9/DuvcpmMdUyVCkbBL+PdBRsgj/qVkV2u3mCWg5MKnfq95gzbmKdvDqHb4OAwkk73WOjpJW90HrLA9qbSOO4zAbVrf63c7h
# DATA GRogO4cjCTCqPjjJetXDYT/P5YnTjKbjH/xDsvgQJwCd+BftfXbY7SCGCChkzYN++4ytF0tmqxwPB4dNNiewCgf7YCn33qNSMe09
# DATA Stf0F2ydaQIcdZEEuPh2hFHcu1crvfGSxVLoaGpnvTMMv7we38Hefsf/LPKulw2L+3VhgS89N7fevdq8vbH73p3tt/FM011sdgb3
# DATA rzYzvFvNU7vwjTu3v7P5XbxYpm+nbaBOcjpND4adNqPyZT1iR9DEGrwQwdh6itnXSZC2m2j2B5T96tx2/etlI3SJqXHbtWPYKrDi
# DATA ZMtUDaW91iidSFMa+Ofc9afDslUZDVRZxgpuxisar+gDyu/UvtzHlFXY/3ZF+evaYRdzeJbKUCxHTxtwWb1lv8gC6FZVKMCRY8Fh
# DATA c+v+1TonV+MwB3WX9JSzJFPqakniIvkHtLc1O555LqDQgwiZoAOqdMSKmUXjNkdAqJd7Yd19D7CqP1Deoqo+m19tiogkny3FSiPh
# DATA CQly3ib5QY5oTnmbPDXCkQG1tP83pe5VUxdpOVL0IUqXrS6PwH1H+Z/pXeyT3vhmu4va5M2DX05jDct8Bx62M7dZhbcZt41//Qmt
# DATA 6ykERpyDOIGxyOx9OVZLR39GZ0ZFC1HKbGeWVI4qKXA5SZtoUwiJkLNVzS4WDXWQPfaUkoHwjFdl/zydrb7a9qyCiPYnOkS3CLMv
# DATA lh5DpzcsSo+Bu+ab8EGejeTmfFVIgSjL918mlzRisUVOszz5dhueNuRpQjzPltEIkYwKwk7ET/4JWaXwJv75TwSAiiCqZrnQgirZ
# DATA Qo9SH+tX8/VyQfZsVTHqImi1yv6QpENafpCqgMMedS1L6TQtQVOT4q+kciKl/K2JHzIU7bl3Gl3kRJJLxjCJrgnic6cuSiL5WX44
# DATA CoGW5XFwhERcN7lkoZ+m+QBlMqco9TCRucppIaUDN1r0ZPECeoE+7hH7vkeBbvdqtcv3akqfE9ZLflJkUxoNFQY+csmlNGZBDl2z
# DATA pDvKN6s8bXvxDpKVkAxIevShdznlifMTD2tfdIUIZGc8CraS7q8SBiyyDt3JrNnELYDhjgHnjhvWgy0bCiHnE4IcUv3ILdhDWnZ5
# DATA E3Nc7iibinMIquewiEthLXXMFtU+ftCc3kC4J1V5xMMaEdnrxr+dLEUyB/t9MBWD3kED8Zm9wF7/velPYQyeOk5jshFPz56ZWPTV
# DATA xQu25YpueUo1e0atmv5QwxYUQbIjul6nKWRpGGl0ztS54CgBqorRAYLvx2RqgvBQw6onS+gqYg0UnkwWHKfoiFAvjtTqOzOO9dBL
# DATA Uu9YDCaICFMLEbqNfyxKUSxJYbJnIKtHdAFAt0dkHAUp6iO+ayLIQEJwUSd5jGWFuW/2zDmN06k6tlB05sRWLxx0xdMGAy26bIWv
# DATA Tle0tPsSHiHOdMXrlQqEEJH2iOlawW+h+Fhjf17ntNCjnrbGsrZOx00HFJ2xYlz30nNzJIonMjkO96HKjoldup3jk5FSDSpyXDXR
# DATA vNWQYHhy3oPn5MCH9RaxBxiYwS5yBPigCmejQ3GsW+S3AqwkU4Ed6I9Hg/Go1BoejzFkwA4ED/wIJACJw/HkR2047pnaCHA2gFFm
# DATA TW5XbhnR1Kv+FJeC5SuWq7J/AWw1v8vlNx4OMGP4DNnM7Cq8lf3ElZh5o6GKpLuLDicuRJ6MiVYK78m/we+pxDjyzXzUhnHW0FA4
# DATA KJUX9AIxDZRIzz5qYYQ0SlFB4laLVJLFRJeGv6G4L/u6mJ9TxhiPsOVv0dDMh0D/rIlbeThGDU3E3k3uKEWeDAeaOuKjEhUFn0p9
# DATA F3lE2uoy8KQcO+WoRSkiEVL6x5/wHf6zJ9fVyFjqc/JnGlX2QWvYZvuQ9Fh93bxTGx4WlC7ALb9x2W97aWdAzr0/pP+SXYKKUyzg
# DATA Sf+BPRzl2afb26O/aCL4L+R8/JLSpIyV9187uy9OltZDyn0GzY8RiDAXh0D9y8GR4EYLzXP25BURiwyCm7IMAl7HrdtGvbQNfrdH
# DATA w9j3ibg4u2yt/jdVzIe0fAVTWun2Xlyx+31CZ/OPyUPjH1G2e/5RdGDKUjAnKRd1qIBSw07AtE/phrXm2p+izBtm2IKZeY1Jw6Jp
# DATA NrixihaOoXWIfLoJdXkAK2nxjG6vVymP6ofPf0aovz/2DRy9jK19pC3WQl6iP9ZYMQrYZ8lNOs6sPs+3aRPxsa8k4s1H0wDbkI/H
# DATA 1IL3wv1YRQexFsqv6fl5bYdunWri7jeZIBpYaeVaBQXUpXIQmuRHzNsfkdDk4Huw5YcjbreSrK6iIm4zMSuXl6L3H9x/o3Svfbl8
# DATA r2b/A60Jh5EBh/kluC3McONmcKPntWMgmgFKS+jbJXNVtMpVyifNtkN/eWWdNvAqLktWrl1GXyYFJrVSW12tLV82xnlLdomdS+L9
# DATA 7zBSu4p1tDjDFaGHLYKDqyPcgTlbu8lKXky+0n1dKdiR15Pb67tCc79FOkeTAHlvsQQAv5RIRkLXFPKMdPYIhJ0HcKxUVX4n5tG9
# DATA IxlCfN8WD0dVTKS9wNr4uRoCPHziGkKeaPjyC206cRCLIk1NMVbrunjO6cPSbCCRqfHPbh7Zq7fxfnuCGPRk1UI31dwCnRIrNH0g
# DATA eucTO6qjX+/0cvQVTTnnAxzRNpSDBl9xLfsF2U6KLo/krnmOi6ObfHE047pog7Q/pAj3xmf2ZZGu6d8zhUU3p14IXSQDi/x4gWbU
# DATA MlEzBTT2/+ULpSmSTOGVgHPFw/6qTyhO7zFuXSr+FE9sDcfxAsDK1xOneYsx6LsHlfaCgeoRn1ApwH5GOZxik/szntWMpkQALTBK
# DATA CC9SRDEHsXw86uPs8RnbPzpKCy6aiRWixPcleYrAEdpTswC1KLSRuOHHKIdgeOOPbcz5z8jJLRKp6MEIxcCFJcTFySxdSS5NT761
# DATA t1+2Yn1ozHg44ADroeY1n0uAuDb4GN3RaNiIxSJe7wX6ob2SI80pM8ENO8tBxGVcmxF04GoleTs7YydyjCUg3x/HvdFMYi+NxcmG
# DATA n0Sn7lLGTbo3MBl/MawiMNZGt/4ZENmndM2gZ/J6Uox0Ht9RjOyq02TynLdyjlP5RvqY2oD3vVFJPodCe7IO+6c+HQ6PL5i9e8nn
# DATA P0eHWQ7jOSNjCHQxoKK4TwqzlCNgbyelGNCovkrXSGs6xCTV0S6NdHVpaYmv3R+eNTTyEsX4sZc7lfahLgpw2rzH5IgPX1imL9Be
# DATA ANbfJAQE5W/PAcH6Ke8EekjOtxSAmWpn7NR+x82vra2qp53eQX/ca8uLa/zmkl3F9/bXsYxxl//OkdcVw2btLtnxi/HQTKTfx0IZ
# DATA EkJnuK8bWmaHYjrfd5z3S27WV4b0oeshp7svNWZ07tfkTUQx6pz7wfJBJqs7poXw3JLnPBr8q3zMOjF7qM5i/DmHGvXH/qaGUgi4
# DATA 5PbZi33VtwTW9ousWGGXIpGKJjvTZ5Q+7QlbVf4s3TVd02g1exSHEkvUJDFQ/v6N7NwwKw5mdOJPcEqn1ajbvcSmPP95sr61WXHW
# DATA 5ymiYzCq6aPke8PWmQFu+EoSOUlQCsE2WNCk03dhFF2hIAvcnCE0opOa/AWWaq3p0dmY9uInOug50v9wa11bmtpb01koOE/HCmIe
# DATA 5iQ0JvhCwtMj41QLFuLK7Bimv/Dk15Jn/+wnW3J8xySuAylVb8eale3LPSsjab59RGCVe4W+ipnWQOlrrt98Z/O2i/syH78z+Vsi
# DATA Ar4Bxw5wHjy862K87WLgnG7/+JhtEueWbzLaJxhCGXWagcK+PQcd4mEV3cCx0OoSwb/gIyoKj66k4mONdsG+SnUOPGyIHlLpuNdF
# DATA 7TAf9QeDrE3WFf48ph7lvwIEpkIXZZVfQRAp2zaU8CRoZtztnHbEYbrXl/6ep3n/CHu2vLR27cqrV6FDJ61h2zyYTCbzIUSDfqGc
# DATA nXjoIgU2RBbMevcZe54Qt82SLiYYK3s/Le9H7bsUztnYc+LdJLCoTpJkvNr9fnd8ihkDBH2zygHQ7FqPzvQGlJNR/fP6IqzyIoxi
# DATA UR4UtNzOMAAvb/Z7DRs0sn0gnui9NoHjUVp5yUJ7Aht0dHKWThw8SQYDnV1pEu0Gvz48yUC0PE9HQGGIvpzeeOdmdeetjVu3yAg+
# DATA HnaT6lG+Q9Ed9cVF9PvvolCOU7e8yG1Qzg26E4A5IV/3JTL4yQ0yEXXOUJijYYdQnq+yBDocNQfZsNNv817IbWDMkKcEqJSIsTTA
# DATA gD/GLkw1A7HuoBCLBCGg4qSlAeDqy6/VUOR/QSJjz46TU4rvaKRXlldOD7g1BfEHc7z7dzjMu7s3cB0NfakemqgNC/11yufmWcDB
# DATA cbOTo9H9LKneTV555dzB0Zsk1bbz8Oabk2AxV2et5crSpOxE6OUFc807RjZO/bXaSm2l2uoOOr3sbxgIoN7KltZaV5ZWVrNr7cP2
# DATA 4dHVVpa9unZlbeWwtXotW86uAD957aDVvnbtWvbqwcrRwWuvHa6srhxcbV1dPVhZxquyefdt0cTKbYxVn+6U5PIHth3+xb84khav
# DATA VhjCi58CLz/NToFmqgOKKOJ3GWzJkb5EwiAd7hf+9rom/1Ccjl8cdgsdGK+++iq/Qu6Gfy0VDqiYTAy0cPWwS0C31XyO/gzwsPnT
# DATA qMRCILdYIJSCKXVYHDFFtUGizI/+dSzuoZrvee7a71mAK4ZQLK5JMbYqit1/ETifRao2lEiBjlHBa4QUvrZUwdDYSSGis5INbcWB
# DATA L8fZ+fULEZ803ltMbaCHWr5jSDdH/nrKsmIaxfvN92yE48BZfz/OC8I1CqmXpZbG+aVLXHdPyTFEe4VhA/VYzEDkCJzC6e36iuuj
# DATA ZHjEOYSc97F9FxM5ghVG6WM5um3jAsKLHfTTdz9pM4Rcl8a5R3qU4SX2y3L8m/Fg3xdVSJHIAS+Xa4gwVxo2Xle+UtnDzqg0rPXf
# DATA f2Opvlwu1w7pTrxU9krAqyL+5XCZK7O4zPJKRLBYcQULOSGQ9+AWx9xRXm5dxXAsBmm4tRbuJp5D2kN2wmV7ZL1gr/Dbgl3Bb+sr
# DATA teXl2mtyNAZSxHfv3Nx48+53cWCn4+6og/fqCBOyhFKFUF56DQPQsbfAPupsVFR/Lo7bg2liRVwKDvbIDewqZ4gh3D1yYaT+L+pX
# DATA CMZXkRmp4qTWF/G/5pn4ZC7yv/ZthPVxlcjr3GqIMn55zfhZwHSA5DkHapmsJ4mdOUz9iWvNH8S8cfyX5cSMaUoYIkUtYWTV2Sa/
# DATA t2+5g1B6DmsXR5IGO4VoS86tE9mBSY0UT60Xl2FFlm44crS2xBjNXsZYmUIcIDwosohGIqeVJKgDymvuVOofL+bjAa4OIenHuhxy
# DATA bryPWsR5UNJXrBvC9gpqH/aHmU7REKuO6+iW2o+LNmQMxTWM0dF+YOzyrad0FjBsj/W+HGpBim73FbhLMDKC4iteklE3x71adMBb
# DATA YEZFnIve1pdrq8vAvAzritHnwjSxOwa2Oo3SGJOIPasNH2JYAfJXay+K3x0VIo40nfW94NxdtNXZW+SCDT548EA1GMNXwD7uR2Ii
# DATA fCNrJBAtSgcRqiuGePVhxDQvtVt8UcY9+XNkyTJ9nZ0nK0iUFZJlJKc6ypBeKi385Tftp8qizEeRPFk8iSLDCUJn3eYjfsNkTNEF
# DATA bRyeaNYRvl2W7CcPz3guHp6F3eX8W/VEXZak/Qe9rG31lNwp1GKV5zQGimOBLTXfHXbzMMXQVAD8C6mFdtLQc+fLWxR2LC4P7hse
# DATA eyDcT9u8TgO7CJByFyF2mQ7H8GcN/7NWKpe9iKxoMnO1+aZqYeWI1OGM1wa4bbg3GXzdpcBrG2z9di7Eylxkky/EvFLONdmMC556
# DATA bLhY7C0otS2FiAQcZzj3/OQL2Om3Mc5VrLoeKxd+3oXlxe/H7mJiuTrsJHM6q4ed7ghReEomTkSqk7kFtZgcgThLnA4R9+Lfvrfb
# DATA dDJe4I/tjZub/BelebATNeDfKv9CWianJAnjPneTYUC5m5vbGzd21a8gmUUllo0CH5qsOPDLSWLj5mBS4CekjDbhiEM9runl6XGT
# DATA 7+Uqz2495qeFd6zRPWE7k0tLblK2euj/+SLJ9yzv2Qsl4FP3xBdwsfQdrXTqKRVFGUVriEZSHsIGocQHBQm4VF5uH9hhakauuRMv
# DATA IZwXBoj5eWIqXnaWifYldLJ7B0fUuU2Ak4XikHSVayka392ZtT2Zq6iMT3oGzX5S4+KS/FVYN12UE0c4AWGuMU/nbzY+2r9kl+8/
# DATA isv3l+Sx+WE0wJRivIggUAJMdHyX8uI8JSh8e204dXolaR2N8Nhudbv9B76vk3S2322jKP/AW11uoewYKErUXNnO2IKzAy3UF+ae
# DATA 7GBtoDqHQb+EWD8PZs7ls/9LO9/BPAmO5xyzaE0cKeYoxpJHKGd2OYQzGk6ArF3aK53ydkDPRYzplJ87/fHw0H5wM0OPa9qX1tPt
# DATA 91LJDUzhLZKm8h36HOwE8htVM8/CdE4L0NQ94j/MEshva/Zx7w37XUyEmB50em1ReOn6u5/XZN6lPxvv3F6/cXdnt7l95w7tRbrL
# DATA 1AoJ9Nbck5NOxI3jkFK6KjDJ4dUrcVW1/Ci4P8KwzMjEVYDfUgCyGqcdB6yeKXxiqcDNfyu5gwEuo5MM/m+Y4X5XN9uDbqsH8qjo
# DATA B/LF09ZZcpAhDFzWriUb9zNKm80Z86RBKklRsq2DTpdgCiSFFifDIZcP1m5h79MlAoqBhPAz6suO62CMgpetm9foT01MGk3hrVNU
# DATA yMcIsSjcsFPzFZNzNgwdV4IkdzP14b7UJa3VVA1gXjcKckDaM09X9+2AhkgGvxhmhvrU3sq+oh8SNEC82N1osuByZ3tzY2fO9nLa
# DATA psoZhJte9rTjYdaFbXuf0tBScbMDaupdc9TnDaWSLNupv/H88it28uZcdeloc1yFdZoq6RWuLTqaqQeUVS8nv6IVjiN1oy7vmfuS
# DATA KmndtCGqe63qEaLQnq+uYAim2xpGQUtbzuNlOobjK7CnFmo/XItwF9MvTbcWFTGjD/hAjL1T/u9P2CuIwiKK8RdcM/9t3r7vyCUI
# DATA CvdvArHCWtCtwo3WYL3dlr9uDvsUBrw17NwHrR99ZfadE807P02uSnK9DdvyNhPwGfugUXJTPTmnZAmtQRlUtUE2JOLDqUMn785D
# DATA aHkdNAPJPNyiNPElT5RF2PmA0eiEqXDWuChFuAjYGz5wpF/4jzls6Jd11ESyi6oRC59UDTV088kHILoZQ/Nkfk5gf4Kmsvgb1Qt/
# DATA A9rnYc6cO6BQi5MXF4w6KYbyiWmgrmU5FN/iu8yAYRZYD+tkYUQNSwyJacQEjvkJLVN5tGBo7K7j8W/9tmAt4azlXDvEXGLJ1P38
# DATA S/N75klQrH6v0ykhFVvN+O3UWr3Dk0hKNHRyd1KiJPOkYHr+saSsY39DumB3fZPlNqd0QYWyPKfu6CVk5yn2ErjTR2aOF0EBnCzt
# DATA Mg7lUhkg0j1VD3EGvgbtxGatWjL1xm0LtQKVcdhtsQIY0TStRO/KvmxXtTSHUtuI1uUgnIoSJtsliEkgeoX1EIll1Boec7pD/su2
# DATA u1hFa0NGwkgX2ci+SOs23yUqd900ZX1Bvi4NHuleFEs4lm1DVG4o6h+T0kgjcRIMO7pIgDSi55Url2dYEZRcjef0w1GJT3JXfNQr
# DATA 7YY0iWRNCH60KvRAEC/o2xxELf1wkam05CbfF8oXtctRMe0ChKTBodlMVgKdQPXqcdmwZO8tQ4xqq3I5d/cKIKi88i49dKYlN+sz
# DATA V3GeKS1yWo7QovZ2IlNRis3FS15F1mTJGYlnwMqyEyN1p02K6xdPOFb7FPCb8w3QezlyMI50WmgCKQhT+70IfRGupLkZn6ZCSwuB
# DATA iqNotF6AlRkQq9knEbItF4NmWUayyG6kjOYkOKu29uN7fOq8ocfX8w/h2HqsshmhaMxBJF8RELM/UXwkCNunI40ynIgsDf/H0+d1
# DATA rWyw3BuJfe9VSuNaBrZh32zUTjLJZ4lURKZAfWzQRZ38vZdutsnda+p1HaVn5Of4Z5mu/QbsELQnbjqGtVa0WB5nsKGB8LCPKclI
# DATA ed+LsLkpBx4Sk+LFDZvPuYsfPXwKSqP3qTqBHBcC1csZfFuzNwGgwsmwRlpwINuQgc65rK6fzpmt1BNla1I8mddFOCI6bzEN1WXE
# DATA FmtHUthTK7dvGtYNqfUzbVhNTxzoNmwLhFLY2zlCarazHaTD3dZws3fUxxMO/WNq8tsCWWvSZVUGaqiksSzhrVElwaR+oP/amGv9
# DATA UQuNa9ARSpcpJaB3TYNor1ppHpyNaMaWcOmwyRo6iruYxfIweT1ZXlpZu3RpheiCPgOPriaX1PMYC8Axio1LemIyfWI4dtbOyTyW
# DATA t46yhOI47AQtXKNW2HPMkYcdMWBnmA0CEw88LJwgGlA4n6qgL7CRqw9wBtOwLul99Lg37vZ7x9/Mh1XjRR/PB61hnhV+W7ItU6GE
# DATA UyLA6cJ5tUF/J+Mx2TjNcp12jodKJmM1iq72D0eWJtWUL6FjT9Y6reitgKvTpOVsrGgCWUWLPOZk4BfLS/A/6ePLL7/8Jk5Mwtkv
# DATA 2Pba7R93DoHKiFhY+00eDDuEs9LpjfpEOBS1jXHk97HT0I2sBo0tONImKV72Uas2ySHxykaytKCTC6o92IddXsK/+gc/bKjhsbvQ
# DATA 8IOURtqBPdrwNzHhA8i0eObLTGVdDF4zj8O+XG4kyy5kYovzv7JFkJqokQ7ONi/fCMGtvG5PNG7XsDZoqa0D0GPHo4xV1bRWSykl
# DATA ZCtIgWco6G6PNmov3NWEIohYLvhh7kYahTqVXnRyVpKVYKIfM3RToicMHglxl6f0ShNxL8ZwsJ2wN9I+J25lSGD70esWFSdVppmi
# DATA HlhsLuBqeiMlFF3ndsPR+tRpi8nGcD5Ll9h4GptGW3HzrLdRRWkqS87yw9YAOQCQWjuqjblTJosXxaK2pnAaRvLdnhbijaQmCes9
# DATA TiS9jOAB2ZPgZpleWkKYBJRRcwFCiOScnmnVYz4Be9IaVNHy1fhzf0o/8Lg9GY86XYQ9f785zlvHmVrN2hHeH33bodDLydW1ouPX
# DATA gqiB3XF01DnEhD+YH+t9YrIgZp0y9q23oW2+H9U/1aksxwHtV+5VOBquI/DhFyBIld4Yap7C/jeImOp/30o2Hh52xzkVxmy0uIEG
# DATA w+w+znTSHrPXgdr7OWOcoCSqDhB2M1qIZLjFLleclaWzIH14kBJzZ1Sv+lRi1Am/l5asPaHzji8vL/NVylL/6lIEzZwv7li0LyI9
# DATA kwFYl47vt4MuZsa0botaoCN28IZGqlWSq1eurF4tSOgq/IZaKc7TWriSD2DGRsNxD1ejXZColme0hkuTlehD8XJmWqoNumQqKCvt
# DATA HQF9nJQir/PaUX7WOyypcjCJvb5C/tNIMXCCaTeFwVlM6rHsx4psHN4Lf7M7qQXfOEgtuzM5RaASKhsF1SfK+1gVt9MoYPIW0SM2
# DATA jlfnCPrbsN9ubm3Q82w49J+L9NM5pYBxvJJu4bUSYSQPS8sY16WKv9/pdq3iNY2gqF3c+DlphjLJBAoERfQFoYP7FKBBT5EnXUzj
# DATA imMnsZCcNugf3PpAZUiC46FvjpIuycsYGjUN1SITD0+Zsh9br9ud1nGvD1v9MGd0QlUYPsWba/nq6rW1cq2dUZ7kdDw6ql7D8Afs
# DATA Sg7iI2f4TKNfxEb8L2q/Y1XuQaszKikc7BWLfwivxKCNG/1xlyWrow7mBj9huT8hGc8eg7E3em+cVCM0jVbeXCO38SfnxLxKb7R6
# DATA pHTAodM9o41lnT3XtbODtUWAqVOoa1shVVFfQm1JEzpanboZcJstfiA7Rbk+ou+wNUqxveFHuzaxEnEfoq3Npg0L4nvQR6qJn20F
# DATA lGW/CtaQWU3eaw3yk769KchKCv0f9xouajqD6nOhRgGPstGXRp4pw7+cEA+T9URAHBRZnLbeB32RD0xEj6BE0Cy6UTb0TsZU9KMx
# DATA iEvQ1mHWGaD7jLR32D/JyFioxlZLtmHuCPnl/SwbsKgcWflu6wz+C2y4P6Z8CjwSRs0kAzMix9vM1SBqqoEq293+foX9O0UImxdk
# DATA Xm0u0ykH4FN3RpiFhvAUvyLL/LbZFkxKv2eJ7Q4qtnKcavtKbnvc65EMFFye/bvGNdYQx5RRvND8/LVzTyiAKpY5lnJGiO314yKY
# DATA Eh6EMX7u+5eiYoO1CpMxdF/fFeJP1FskTysrfPRQxGjj1vWSbcsV6/2LOZFg897dtwUs9gUFGiuknegtqzfHj6YZ+FMzExGdQGsB
# DATA ljOanTepaKe6cgZMMVbYU7ZIoHKacn7omsVdkXyqt5Ix/OLki0G2wK2G29uPehMUzuofCeT9kzmmz9hxgkm0nHxxmtqSctJims4+
# DATA C2Q010iNLRSmbfiWwDmnuVGZe+0BqOmkUaFCMe7kJ8QHk9ZBjtyumx23KG8retq7jRlypgONRatFxFDAwxT+JC1NRJa8ltzOMDlv
# DATA /oB8eYhbdilfd83Xt6ac+vpengbKkoZ1qRZ7XejF+q9h4grnUv5pdHGtO53r7AyFqH1f0X2ZYFZS5k3Clf1wBtx13IKndhEZo9CX
# DATA StkjLwkNDY+7/YNSeiktexSLtjyUsBAMvItrVgqUWYUt7rAsnLeSeqPdPlwY8vK0iZyaNIAgdf+YPP9H8o74AzpDPA7n9Wls00wx
# DATA KWqrBg4a1pqT/1ojFBMca6hFFkYy39pXAZaht3DAv5lyzccU8fj5z5//TF0TxhxfiMaIKMhZ2mXI3gTQgDxdPFgsNQtTtXP0LNI+
# DATA BTEeO4V709Wtw6bpwn+WP1O5QpKl5ag8zBSK4zDTccGSkadGJ4pzP6hCD1FWidZx9gzLdKhL4cYRCGULRhiNK53+OMd+WY+Bk6FZ
# DATA 5SzYUSQaosRQMi3bPgn8Pm4j5ndzut5x4aakseFf0mV4xBeTrtGuc5zlI68sI/1EShckC1GixdW1CSkU2OT0je6dhISprfgeYeMx
# DATA Ch5n3wT2+iV7jeLN96fCWDVg5i8RAy8gd3QStCaDoqko6JbgsRbh3eLDYYuQfyKPqypbzIR1QrVqPD+cppQI92Dca3cRlG1u10i7
# DATA Vy/NJv1FNInwlBbO6D970/JETcrXnHyAxdmnKt3sY862ZJ1S6MJBvgQ4oa6c9+wR4ZBjMz+lZ2oZLBBCRP2jhh6jU5rJKC3Y54/d
# DATA 7AdOB+MEpnaokJLFh2HX4F9NJlGvHIvHU6fqX+fKM+XMza90ygYYNGG4wwvhv3IY2USo0zD1cxKwGV3WTviHaiXZ40BOI4mkg9kt
# DATA LcM0uiong/4D1Pv6eY4BSihaHbaGfC3Ryx5YjbGSYDldJlvjgy6IYCTyPDjpwxeUuqmuDlu9s0RsLxh1ULMsOtxKh3FXLdhnFH0R
# DATA TZ0I1xYsSKo3wkRwrlguEHY1idKxPkjJuBriXk3RWXWybNKf4juPtgvM9ZLxlUHdv4GgmFqycsH0k20Qv1fBX3ea2zfv3L71/eQD
# DATA /qUkd/3g9p3v3Ll16857LkmOYsxXm03NJ730pb4RxarJNi27Jts7yObbBE0ftOeSHDoCy10PNMk/KTxILswH3f7ZKUcEUpsSyjdF
# DATA lz1tDd8nxT/dVg0n/8+HvyZBRGW3Nj79uNeUuAYb7F5PkFUE+0TFhxqNz8o9WOw0q3MQulfKOsuuneJQfYodYdzV4Pg/1hqtM9JH
# DATA d8fXyrmMJCF84DMtptbQ/47PYZpcRi8uhLjKa602g4LwBjGbyLqa5pyzZt0WqZBJX1By3gmSTCwHUPjVWE2BTsWsL+RXRYsPlPXs
# DATA X8j1DFeb8eZ/zC5oYSgoFv4fQAEIHvtTpd1Yp4uqZ3/fTwFFAAeSQki86OoIwL6XJlQ7YEh2NxQAxP5+rFU4DtwcxXBafU3+eR9b
# DATA AYfTP8ZsTE9oed/J+aafW+HMNJ+X8S4ksUO/UJ8hyZ3NUV+R2UoGXNX76Ml1D6SbDiJcL6UlxrPM1+QWxfo6zgBVpB0sfomIdG2d
# DATA bLVEIYPTKQmlvqTUdB+ywUdB2D0Kv4tQd0+AgedJtdsKkFLE1f2PUPBTlBLg41KFxlJJjL8k5TnAzlG2AwwOJbw7CSF6TOT0FScM
# DATA V6nCn9bCD6ZMiwaEWddBneqpNMqJqR4ZimZ/RdwTClSsHI7l/6TcEl8RevPPvfgD8oKFJsMGGU0pbA07+YTJ0o9lAOIM2xlmx6Du
# DATA oP4QHzTvVmyCfG0P29FNBw8TNh+riPNkQDFWdNcovB631hhWtGqQQeIbfz8Sy2XgyCoR/D4N21YdtPL8QX/Yro0eEpqbhR9UUVA/
# DATA FUbnqcgsVkSZwz8QZMeN+3KZG/v8hCqi3h0aK8cJ1Q6YJLVjBT2w0CXyhlzal92IauTo6sOsvhYaUrxUbBla4jq944ZcoZUdN1Ri
# DATA zL5thfOJkJ0BtAM7FTJu8O9s3trYwRkOhF0zXOtwidyO0KU7XVO7Q+bLWpkN91jRH8V1AnGAvHtKNOnkL3tPKeKdXjt7OOPMef7z
# DATA CnKdnyTGJV2zLULfjzHyNN23sxgKDRN5MmKBQlx0boRAzWgbd1yz4dCd2rSCOVs8YwJFg2JtS4VRt4XmhV587+aQPpNxHA4ZLriK
# DATA pzLRVCFDd3rCq2iacMS6Iugb2Oswz48IY/SRI7sZoiBhpqDdsrvIhckc6ThVZzm1zMKYk9rBfMPKVKXOcw7A3/flsNm9K5aJwgnF
# DATA 6fg3l4rwSJt7JgTJzzPDHZNntzc4mx2+U+B1RBzkOJvV49/w8Uw0/08RtNm6CDLH2Vw0MZ0uLFhbb2KCD8xLHD6BBJ+I0Ap/zJP4
# DATA zE6XHWzEteDsXAwAmeBorolSqxJ979VXV9yTZeYeDmOyeP2j21kWmCli3FMACe10VqMWAQTjuMByz0Pv8WVlSo+1OddWN6Mu3OTW
# DATA EC2E10WSXW0Z7o9swfLPio8lW8uHZJ2ioSVU6YlKCvbsaSgzqq98O2zx9UW+1BJg0+qlRRGjkU4pwMeVLaOJyJ49raA1StvuuNbT
# DATA Z5+zZZ+1pidRq1zYWRSEZD5+N4c8yqC8Qv1KiZ8meHLGXUL00NP+iD+CU/mplPyDjkN1knyEYu5vLIXjiWgwj6Fvn1HyHBw450wR
# DATA FYI0ETNLohCqO3wQ+5V1M2q9AzFBgQ88/0nN5OUmPoBmQy2nWMn5RIZRvCIuvRBhGumFTTkECCq7lhy2h+Qsekx/19Ylhf0WvdGW
# DATA INixjWYTZPBms2zVRBW9qbLel9L+IBuqMKPDkz7aRRoC0ohAbSQLo7GwL4j4o2Grl2NWV8IJRBmnKuI21bH/ZhRBTL6OgQQqw3Jr
# DATA SGI1uYxUJWC9akNMMQIzISjh38eMwczMLaVcI/lJlbeSpGruHJ1ZDxyWhViBwUNBgA+eS+e5a+PBsUrxibCknVHVyg+N2VnQqm49
# DATA UgjSVSsPLV5WWV4T9EExnXqPlSuW7WMxFFce3RJPN36oKh2wJ6vgtXQ+/lKNg986kzFCmEK9lgYUx6y7SrHKJkblDBGlsmpVxete
# DATA LyqgAioLCygXpKmfMTqjTc6eLF78DXMQTf2Kxmkr7uwpgTAWvueFL34vhMUpgqb2BRHw8yktDcXBCYMgh8d5A43qU8cGlDatYxye
# DATA alajsKS1p6tOtHZBebNv5Laskc7oKVEhVKsS/gpUbNGtWiMlom5yOt6pnyQs2v6f3gaiSlZPGVXGkF1R9sV9a4i5lwpt5lck/Ydu
# DATA AKHeixeB6gkgZ1CVck/O+VkFmfmiM4SHSVWhfr5AI8yzXeIoHLU/UEr6NJ09RQ6NOcnQqcr7fr5eurJ10OXlpZlMiI5XQ28qL2qq
# DATA sn47lMZvZ6/UhWYa8+oUv8WrNaN4is++lKV/sLSVAh5/1bREYoAf+agpcL+gSowZ6kU1a7wRL5m1VU0FKcv9GD1EAEOM2qMc1WXP
# DATA OGVV09dpPoQxfWoTu4zAsWGOcwXZ5AdexzJOCzKKMEeDHRPtluVZUvYSAVPWYEk07ojSrEWVUoK2IXs3+YNZWJz2cBgjmq7slXX8
# DATA CXqPKbjh+CJa4qRZRHTTbmpE4LzkL+b0JkXoqLvzoK47/bYqSbDmc/TYEnrqIWkFLfoJAeJwN37X/PW2LtUw4Twa6xBZYj5MMEIe
# DATA M/BXwArWb91yscKcC02VTI1UY0YCsV8PDPQZueP7GMx6u+CUcX9NeljpfzQtioMu4HRCg1ubUURzFHAiuDaCgVEmOBzdtFG2Gc1N
# DATA EBrmm010tYglmJuTG7iL6Myd7MkzoAiKAZFSvLt6/XQ6cdoakJleftDElxlHZtQMZsbU9nw15ULELnAeRUBgIic2Qe7h+vKgLMzW
# DATA 6+KcU2sVUX6o2IHpw4ypXtaZEgkPuSDTmKrEWYYAKWbHlKhi7rAvsoiu1mrl2MzhY6OmvGjKkZzHDsGQa9IPqWJOx9mZhExLark1
# DATA u5AHTOul8jyDilkJLBotBBefOkRDhxc7eDxjgL1X8EVTXjgn8pRFLZrj6Z3w7Q/27RJL1E43LsIHIoYCn8coH5SiDWyzBBa7CFdE
# DATA mpuP8uiJfE771gpOI9vPK969leEzppqJ/nGrCimGWehMR0ivLkcYmGjAzRgB2dDWDssI3OenDa2SzBqB5xDMTtGd3mA8cnB0yAOp
# DATA bi5fUQ1lZ9y64/dIL+MyJUfIGeY6hftSTIiV1KuIzKYZrJxs7VRqLgqaa8tO/Zzs3vnI1Vc5Zm3TQvNauG+5A052ESpqdYMWo2Jt
# DATA QenXjPt9xDKcMVGuLdVaC3re5OcXYinadFyfRj2qVGmWtGDl84myUZXcAIl7xlgDe+30HkrpppSe1tOQh9APqTmjW8a+7kthFcz4
# DATA QLhMqkiMNC86g5JVzu+zPq7ppzqsFeUHeXWm8oaolhzR3q/H092gAgQDvx53xEPZX98mWp+1sbX351OWC49FfcsxlUR450Kx0rSd
# DATA qeVeztjEPxhmPpxbNETNoJfQcFX3tQx9txRmUYp/0uli+SIdUDcrc/ZBpeL9c3dj5lo535q5ZJp5zmEzmPlpEvrxk8Uu1xwPqpOk
# DATA aHnFSqg0tQ+SvsuswSyBrXNKCYjzM4NMAH/X2Jush/pDacnKJdEk/tpsWntMYovLQZs66ZKLTrrI2fCmuDpY4T3zgDRjWPYX5NJJ
# DATA 2YzDqD3dkZo4QtCP0qCiEi46xKarma5ykKyLMXTdeq+D4a5ciRgiVYJD/FkKOYCbXktz31hOK3OPYHIGzNLITCWd+6rhfUA9ryRO
# DATA gi6rmPO8HNiBZiX3ArWXMtJQuQfZAd6Dlwb+yQHT6Tho2odHEdHz/XJ4XqqDht6X5hIgdNpB+3CcyrA5R541BU7BIqYWyYYdeWF/
# DATA hk4XnWygwpCz+qO9vv0uQjtROrMf2lnbKpFcacX0Ei78bKL5M5zlbhMbCI63hWHjnDBwRjNzyCvXX0xaUD4OjmoRpGIKxLS5BThl
# DATA btV3llXKaZMGBv9nvzF+7uTcKune0Zn16fTcGQEQvOaks3S6tB7wBclxG2OzcR4SqxDNhqtqIcnWKVdPyZyTYSne2jrDZxM9rkv2
# DATA q3LMtl1POgOYYbw3qXUGWv7XtjAktQ6QvIU2UTRJhGC74AcMBRcCqun9AoBqqlihVD1hfp6i0CFfDIP9cZ/vBe6jPYLDiaahj3ML
# DATA VthRsdJLnjoXuK3z8nCqW8O6ZxpL+XK1bvHmSbhk4u9gIypFszxKufVA17Aama03LCzAd5tESs0mDb/ZRCJtNmUCnHg/9uNasGC2
# DATA QiAnxNsiHKb6NPFM7fF/e/4z2LyfcsxMgVPgzAgS+hzwF8ogjoIfg1RYMFkEOrVzlo+y042HnVFp2RlE6V2kCup9JXk7O5O/EF5e
# DATA /ryzI38Qws/f7ty5fZMgvOhp2Y5l3SQjFqXr6vQOu+O2QlCkHFx5PekRYgeNPxlmP2TAIo7ho3Decbeb4Adq3/D01ZJn/24ifZ9/
# DATA wnA/Ar+iA44qLgLQzzlS2uLLHHvkJqp7/nNEqrvQavzV/7/+B7vroIsnJmyf2uDsG/kGgmxcXVujf+F//r9LV1dX9d/0fHl5aXnt
# DATA r5Klv8QEjDEeBz7/V/9r/u/ll1/GDQRcke/fVaQwReaqRH9sluwgBukw62atHFHTOCB9ubZSe22ltrCwe4Iu/3ZBytmZjE7gfCB0
# DATA SoknI0zhzjHmNznJugMKWztBtoG4p/C2Pz4+WaBCWpVKdm9sVRmU+ShrIegZ3X1jSL3po6S0T05a9zPoXYaBKHjV3K5B37IhReu3
# DATA 4Sg9wCMUgft6fe0/cGgfDoQA/TA7HDOQCALxoSTJoKgLCMw96ygK+Ea6O2s8J3AY2Z1O/0KcxgnnO/xh/h+w/1+9emXZ3/8rS6v/
# DATA tf//Ev9Lx3kmgnV6fWEBNkI+Ss6TrWEnP23d6HZIgedfyYTin2hbl9K/GdDDxUMqk5avS90fPhjZxVAMeZAd8CVMWX9h58adLcq0
# DATA doeyehIw9N9npT3OkpbTzqmr9AK++3heRwxJEEolhkMlVwtCaOR9XhfX9uICKOJDM/vYw6Nxj5F+htk4x9OxNOw/KEtOOJWDvP8g
# DATA +eu/xn9qkjLPgVawP0RBMimUNpYurJY9HMAErY+oag9lqQ8+SJwXr1Na4JsoqpfLQf38EJSBvAZ89RixCqARnlP15IMPHFl8rjqX
# DATA k2U1KikqkmHuBrrVOSGP0ylpCWXGsxLVThqvR5ui32WY6cnCQgvBOBI946Ae3u+gDlJi6qpQZhuVF1atAdo1X1r8wd5S9bVW9Wj/
# DATA /Nqkqv9em1TX9I9VeHHttdbBvvNE/b28MnllsTbK8lEJv4Lzj+lfrInDtCv9I5WV9iU2CmIemBQL82M1d99OVlfKCEcMlIHrJlix
# DATA mz1S2NU5xQcM1GvDpum0MEXddQXOCXQjCc+nUpJdXrmfojaFXn4JT1utNejs4o7Lawihd7fX+dEY9L3kAZ6DddjeNN5JMpGPLy4m
# DATA 21k+hm9T1sWkRQd2lXQxBeFXUd40+Dmi0TOV9g0TWeBw+gh9Oszu9w/lHD1Khp3jk1Fe08umOwxk9pLeX+ppWa0wTb4/leK5lxAv
# DATA SQ5PWr3jrH1d3eeSNKATSDn4DOzaz0PljEVdWE5svWFmEBa0YAoJmh2nD3lR3eoh0yauWSVRu7ZuNi3+p9brPyhhkNHyUnIpWb16
# DATA Bf577eoanXPoDEtbo57s1Wo13kAS3+eszS6KUP1uOzketmA4rJeB6g8jH/QxEQsmRUbQxjGITbAOBFOuwR1rsLYoUqjW+pzNuYXU
# DATA 0zrUGI8EZO0sMspgHaLTES81jVHEoNiCqr/nYh7WPPJKFMy+MlYw7Z7jnE8qtBLnMnvW5E0mzjILs4YjqYYSZ+lclgzOvCEuW50Y
# DATA L0IkdTHGcX1r0wp367RgMd/Bi5mjbr8/JAbKpNBep9xRCDhOGbuXaTF1RehOAYd/IzlHgMwWmsXriCifTRIgKCgYfElVDj80KSeT
# DATA iuUBi0yoAnu61T3uw4Y9OYWRvLWDridEQ1OY7Hf6w01mS1F2iwjDvTYZG23OGzxUG+qw2+qc5tdtrHToFj9FyGFYBXZvME2YT53r
# DATA 7uN2kAHswwBgKxwiXh00tXgpWU/anaMjhmImQz1B7gLLeR8o3rBVzByVAxvDvahIuJZcWkwmzuWY9A1Il/+iO3g+y5EW8IUcAfKe
# DATA +GbDPgesE5D215/zVLI+6uwXw/+n7hyb9SvOj23V7dHoHWPPiyP4lHXer+BwttrRZ7RpbRLuxBnnO1Erd4DExxrne6X0bu0xLA0w
# DATA aYUd3hoe3+dk2Q1MNaDmh+eFW0fcRtg3IIacu0QZmck+S5YI/D/GXBUllnnfqHFT77Jp9I0ai7tv1PJBF/W6Wopw2ckbb2D2sdcb
# DATA yau4xwObMEixgxEmnEZ6LGnZmIC+WoPBItnceYj5ohKspVJ1cJyWa9ybreNy6Tx6AQmD6DHS4Q4RZl3PExyEtZvru+tvru9sNO9u
# DATA 36qAhv+wnqxUZrSzy+jh73S6IBvXgfU0lxDzudPuZt6rVX4VtDdBrpQfnmSnLR45fL1U1K1yLc8QlnirNWwBSTG2AtWFpYXpTSmo
# DATA 9xB5mvsl5KCYjQyoHaSBCOYJfdrWZ0qy1japKh7jIsj5EshN8U0CgaeDbKbz9yzooIiEogizt8QeVxpuiHJJnk1jxPY8GX+Fnbtv
# DATA 7tzY3tza3bxzu7l75+2N2827dzdvusXXt7bEp6ESZGeY0tz2xl3oMjVqLKA1lChKLHHBPvLSSrCxnt9KHLVVlaZUbUDaZsBdaxlP
# DATA ZRH+8rPP8RGBOaK7gQbE+KkFgUM3al9QWmkDMRHAZcTNxr969mu6lIsDRfrgRjUKuVJz97AzukHOAckyHEvWSAU0UMYqjPgV8rWj
# DATA 7VRibYd3OB7tfc6Hdm5IoBKjhorSkyfXF/4C9p+m2f1/VlPwdPvP8pWra779d3Xl1f+y//yl7L9bJEeZtVcOwZSSBs2ssG9JowjM
# DATA J46WlbVBA6O8hXINhJzy6pr6hYYg9Xc/XyDQeHR76nYO1L0RuhGoIsNM/YX3f/pvnTtEPRllpwPU77jB8RCOpAOOeFStoi8IHtYL
# DATA umkOYBDEB/Y+I8dfcs5mC+5Rex4kUgU8an7ffvPWnRtvl00qRgQcbXMexjbCAEj+LU7GaF08MnQ7wZMicDu/97I6WfCEWKi209zc
# DATA 2d74bskG/3bQwFXKU8zlE0tuY24TS+nm7XfXb23elFMFITNcOCwPFZdR0NSHUCwW9P3zJZoqOMAzeFoqT6Lw5Euvvlqe1SPTk+Y7
# DATA eFq9udHc2t58d313w8HQp6NJJtTkLrri5y7SvoULjs87rzz910mdRU+ERKKFnZw0ls8AvSVfBVqKrq4QLsSMRVDJN5hca4EnpXRa
# DATA kTE73DDar9L9tZNLYXdNSdVjjiiUxBAyAvUbB7GytHaNonbv3aM8THZZjJ/sD9ulwzLaw1bxkfwEKX155VUOHLRrleeZDg7sJWmK
# DATA SotriJ2li2L7pCOoEVBIcegZoSaTYZx8LCnSKH0oODttjsxm6fzSJfFOUAGnFPwRBhVPgp1rmlNJ3C+eNyc+W8B51m+pubq9/u76
# DATA 5q31N51trGKbOV7W/uptfrOTjdCAk9vfv+0FRPut6YwCxB5s5Ej9ORw6PhMWUUpP+jkZ5A+GnTZF8ac9dLMsO+kC6BtsEPV7C0/Z
# DATA XxfzXOCuxozd/kyr/sXS7aR769W/a1X/HuHvzZ/NWnUf+BcQ6iRlw96FJl2Czgsm35BnkqKvXn2RIOI1WKVGBxUSJS8r9cP2aNOT
# DATA IQuE8v7WnW3yYGb8Be26bLsWWd/Xf2K6FeqHvY85NpZCxaWP6hW1BecpNKFOVcMa1DaENzXS3Oz1hsYIUYgi0zWbwaJICjQH8Ax/
# DATA K9uc+q1ARdXvH40zTqGEP46GrWMSPnRhOHL1VwlMm79GL/HwB96w9CIsxx3YSw01Fh2ELdQ2re23dne3dqTl7Y3/7e7m9sbN1Dl1
# DATA tM12aMi6opoGTr+1fefNDWRjIGax3ULlmgZlYn08OukPRSetJ+mboFADmyEUOV/9e2/93Y3m+tYmnzSgXpCveLSUnglBLn0PkUs1
# DATA BbNhSnqxl36vCtrLg9awnbXxL/LzSmE/1Zbg/y2n1+Mlt4Z94Nb7iZ5V1JY8qyWSOglo+D0ee+uAVpQ09HX8+wajnHUx0LyiU0Tm
# DATA bEFFtAJW0Khejf6L5a6hVRU0cmUaEtMaGdfzTNvXjjJkHDPmSJCmgX3KQBH3Xny0U1J9gSjRFt3q1rkb/IOtcHSxpT5c67+v7pOE
# DATA fjg8pnWIHWC7AppdUchrLCE6ybj3ft7Y28cXyIa52yUeDr2lGxnV/EG/fQaTidUvN+i1XGVd7xyV8Onra5coFQ7+p3zuTNr1SL9U
# DATA w9CzCfelNsDcpW+O0WBbQ/m8RM9BGZ7oaSZ/sga5kXGCbCkObw9BDuaGyrVRn+1aJM2BMGemi507P/hAWWrp90uNRtqnm2W6qeNC
# DATA Nb2kXmn9wqoWnXpriAt6z7pNwIuJSiKQnB92YQ8q4iN6xLFPFkpE3KVy43VNzOqyu8HLRpx9sTXoLPJl+KK+DC9fh4GXpP/qqfLd
# DATA xBGIabocGYCGibmuPisX4OFXi67KrbrQfN5YHw5bZ7VOTv8KGEFefkNdrMu/NfkX6kLnX3IrYTvlWHftT0I1LLe3tP8GW8Tn7vFi
# DATA epmiNLO725s3VFSCakys68BwyqWyNlnBuvj2KsuWxE6MFrKLhjV/hCiG2jqFpb5iX0XGqf+Mn0YtU3Q4VBIoQ8iImJqFE0KxLcx8
# DATA gADcbahYyjvl2b5gynyzVWP5OnIZ8l8ilQEKHGQlCYkweoAoMHLoAF/hKOyKcrASkahYgwqVDPmGrWHQo2mH5db6dzeam+/gf0N5
# DATA ilRrpfrXdjNU7FvDs5sqxqTE+CKYp1alVCSKoCFXWQU/6neBQTupFVT0Fr8qS1S4MolhwJnpsAhmbAIl5Ps0ch40bPGJbaSR85dK
# DATA OWbUmMhekpVwMlC9iOAeZEahu7BI48W6CKv/vpQtf1qiPxeUtk0S0VjWJSIukwp1n9C1skPKJI3BflVBoCc/6t79sqbMPWxyX2EO
# DATA YnH8L4lKHkRM4GrPqBb9nEwIzkhAoYGFHZb0QIy2Up6v8wJzX60ygme1OgDtg1SdTBA+bSQ+7kVxdFnRHNBzWFAisNRMgmy56Fwo
# DATA Z3LtK257lVvpeXf0n773eNGWRapfv3FjY2en+R3YsSjecnpI0tOZ7aCd0IDWUJKWIuYjXwSWtc1nLdQHfpy10cZ+HzV6NSdsfbye
# DATA 5CetIXt/JJypBjjQmZV+F7mf5anOubpQg1gwSTrjaFKS/M5FjxJveBC+Y5s/rVsjSyP7HgrQgCcLKukMtmU6hSyHEo7lJRUyxd2w
# DATA YZyproybEawU9EW0of7oBHH5C9pxU2+JLl9JqJLJ7mNPTA1bwrQISsl/SedzVXPl4HFQLwQbj9FLzlNaKpiM88lEnSA8oLqXP3Uv
# DATA tZFpUGE4v3RJsWIFSWDrypIyU+UU0lXR0nDpEi/fJKIsW1NngO3shhmt4zwlhynouiLoFMcOv/GfSSUJyKYiNGOOSl9vhGd2r+V9
# DATA k3PXzd6CcF4qO8Q7GN189/bO3S00D2hdM7QEYcImGydMY+BVHAA8Coj7f9t79+a2ritPtP/mpziW4zmABIAPUbIDB+1QJCyzI5Ec
# DATA kkriBhEUSIAkYhBAcABJjMyp2JmeTldSSU3X/ePWVHV39b237t+KYyeOHTtfgfpGs9djv/c5OKBodzpjdccEDvbZz7XXXns9fiuk
# DATA 7ClpRHD5qkkWfkQVZWWCo4GkZxopaHVQUyi3P+Lm6gMcoGUtLQ90yNQzqUPJaFH+2IA4L9myPqzoudWBV2oO/8k53evbW28/2Fzf
# DATA D0yzObsYyvZMnG0TUHT0Ba1Qum5qvirfMea9PZm0gXsBIoVPGQi3Hsu8h3aiZGMeZCU8BfbI5I9+Py+yItWMjoEDbQFqxoueeDcp
# DATA NG7qNmGSi0VvN6shYDwYl7YcRhDthvhD00q3hgy/gL+UpA8ghwZWF2zupYiTMmcxZRq8RawFZNJEe1Xl8O4qWw7wvUZMkQ6QU82x
# DATA KFAiAfI+RKUZv0A8oZkiK1KfoM2SfAH3dtOrjlO3fm3+/xz2ee1hQNn235WV1ddXHfvvyuo3/v9fm/1373xwJO7eAzAWQnAKedrY
# DATA nsfDce+kh1l122Z6G3LB0xj8KF+hwIdJhZ5ODOsuP+H0qNIYe3w0mPTlF0BUFG/Iryoc+FptyHDhv4q1+Hv1d0FBuffoXmvn0T3B
# DATA 6Fsb2w/XNrfihbW9vc37Ww/rW/sY+YCCCOSoGcc/KrxVJXePRnQwad4qvuW9jj/crFVufisGPlZ5CBa9o347SaIN3I501OhTR2Un
# DATA EPNCDHEwHJ+BMxJzrFRbHx++5jWcWCNb+ejt6G+jO8sr5FfJTlmQK/ggOTh47a1XD54uLZUPni4fHzx9/bgZMwvzrHhm12MaaItV
# DATA 63w8OmYE5tGGPYKe+MYIIzA6VSmf05bAuClkLkB0j2h19XbQPDH/AOFNGqGqpEJ6qELc6wzasTpPipU+5Ixl07R1O7ci4vljAaqz
# DATA woI1cRhQNEAf/rGdt/egEgCawLbA6nsHrblxJZYThuMTj+CvGFiHUpqBSySkJ8S0zPoTGvyclGSgou73C05SarFjlp5Kb9hb78Mn
# DATA sW9iQH0aT4p8lRirHhiOmF7tCNzht9Bgu59oiT+i1e/u8oX8pfhWrvauQPWcWFTaqhrV8nJTkjFlmZMTiZYrpH75m1yXvnRVgWVZ
# DATA XaJlqcTycgXf6QqoE5ZZ41/kga+V/14MttL6b+XmLfFo0X1WvEnTDrnk5h8pC3BIJWQUMRxupEvNiIJGLLnNzL2KjZvcLJBble+W
# DATA GnIEGAE8ydNncTtaexuu7PvvxIHtdx1uQLxHAXllazh5G6BfnK0K3jU8E9WQA6tyclBj+Ur9iwrzOxgtraxGN+mP8esA0KZgNZb9
# DATA bMq61Py+QysrwYtZvvXFtI/tSdv1GTKGcCtaLpqbDYoX7WFejbZ4PaE+sRm+60hEsDn6oD8kzxR7O0hflYoKeAbG+l48w1vtB7uS
# DATA KNd362v7syi2JO8cafTVvpVCXwG3tFRiU6T0cqvoqbFRloQYmqP3uM0SP4Oxteo/FMM1vm/d81Si9+Dd3uBkc9vZoin9e7SzsbZf
# DATA b917tPeupemUr5z3uv0O8z1ebXNtpVcSYnWAS1JSQGLMdExSpElgLjr7GibjISx10pUgyrwulJKYLn3at7b3Ww/XttbuK9WR0hdm
# DATA ZB432bXObe/xbP2Txbh1C1aZMHrdPBQD8hcmLg8hX9JqIDCUUcbGzFow2aOpYIKKGSRISh3L0XdqyDrwxyJ8W76bJp44dbGADod3
# DATA QHChAxodlZZLyytvKEcl2/MKmw01aDTG403rOv+MnX/jivQis8U/08sqkw5WSRDwfzDEAkT+u1jQSHNY14VOO49dpPSQ2FlT/EW2
# DATA aVZPZdxDQIkjGYxFYQsaGxUPBc+kYlpSHg16IeSd7Dlc3364s73nqG0DnMW/3bEelyJnpHq+GFT3zdm8FodgORswWaCvw2PMniL9
# DATA I31fcE0JijiDySqClhccEZK4a7PEE4fKhQyKTq5NtvG2JE1aiSvkD2QrbTRDTVles1xPEBzMbamhvtj1wqQQCgi633kJ5826AvRc
# DATA wHcbhD3edNS9+JtUd+M1Ap/4Vh5aU9lEU+4I+cAShLAsSEK3V67GD6QApLEgmXvyZDIVSUuh6APe9mmzKbUG7txe4iCOucIyck2c
# DATA f9RNayUNBkaicRc9ZxylbtE6wLiS9FYkthwXbIj7HHiV8C2xJrjZcrGx3LSczyV4XKMKlz/wVLwhyt2Ibxh09JPpEEUDKrhkJqvp
# DATA yMc4kAKWLEmRlbTrvb56FcoLgbaqusCu0hCtuMTqldhkK/DbdyK8VhawJnmNhC9m9vL41biYm7HYl0Nz5qiby1XRbjOgsJDFQBmF
# DATA kyrOQdSlvSqVTxjRiL/Vlos4+cZcm05aTFYy/0hhFhlqTxfsgSZH2jP+0dW019enUWkILTENp5okjMTz8nIkPaq8Hez3jy4sMlGv
# DATA 1TofZbq+CtkjPVDgbIZNd0pIAG841YcMsBn83PArsU2zfkvHEWhfUQENbVaDbhJyHqhMQ7zR1J5KZl4g63yXb7lK1IU5j3UmRdkY
# DATA aRNRr8GS80kX9YGs465wQojiQpguON+1RR5Ga1SdBEdQaSekghEQJw5j0NViyjGnTSSPClVB/EByVInjSHzhMD7rJQn6+1ib6VmM
# DATA gxUiHA9aXFQodFE84p6ddp/KBmTmVCrf61zIfajtDhy2QpgeNQwBYCQtuAnxXQMvTvq2oO+o/qXZuquk7G4OK1BXMp16hZDNanMw
# DATA CpN/0iD8vW9MILXg6VxMYQ4rMczVSXfCD/GaJJcAnaRGCHmyK9fgIqRtoXcbfukmVEcdauh1bOaXGN9Z27pfDzF2vaNk49RnSgzm
# DATA PPOpzxJ3z4YdwJXraPn/yuw0i5U62QxZnF1Ic4zJYI5XlGqNzsq3g4Q0U9Kdi0m7onAWLw7xY3l3TBGp07ueflKmj6UyGo4Konk3
# DATA VMiTmoPefn59eFBIOSS1vEqG5zogUSXee+xTgBfGzvRslCiXt+4gAWeidnLU65HiG6L0AKSktiLTkedwW+QGkJnD/B/GseegEDpI
# DATA cQ+8Yt8kSHpRgp4hKrP9DxpLWcZU6uMOmpVNDzEoB2vz1p52vVMcyExMSU0Z/vjthSxKUnzkSgPifsMfFYYDLrm8NOKP16nQqoEb
# DATA F1ShTuRX6MbsNyp5m7o7W++5N35ZOs/BopKISYUiPUgWWT8o7pChrCJlGBiYydE5frVQhNPc6gjVY2vu6NnLqXS5XkoAASri2tLw
# DATA dYAdoaQXCWmEUhxrdCqvs/agdwxSCCf50h6GDat7wbxdMicTPoSN+RSXnrOCYRZJUw8SPLccP16dC8yRxIyKiqbIlKuRC09gx96W
# DATA 1DHXHUzPEOy0IIlGT13TSUI2QRdoQ/Hha9d1AwV96BbDDQVEVoN8QiZAXFmgI2Pc4Q06jyxiNJoynylthCmrEKYJRvTm2j2NwkJ2
# DATA 7XoyZ7/JSyUTz9l6S2nEaCfdOn6EOEBvDSV1jMENPRFyM9c571IRKpPBuappsoIz89kHPdpypwNS9S/Mf7CH5jb34mjjqsFU1TXg
# DATA pnVf+OuAArf8/856J4zvd60ugNn+f7eXb79+x8V/WV65843/39fx79VXFqfJePGwN1iEoInR+eR0OLgNUWLbo0lZsAlOZwuho+2B
# DATA hsv0cEkt6EjA4nS8Atmdrj0+QX+7BeUVODonbzzQZMDOlZ548jsF8v4UboMv7QbowcdAqgKJJANefrP9Ak0vwoUr5+4KQtF0ujSl
# DATA 4kTTMf7E6frtQ8H2fCSEdQZA1qq0B1jSivkyrbZUkbIaVyhgSd4KZX6WCnhli4VsiVcJaEEClsGvuasxXtV34RmvylAJ/apnSzZ1
# DATA 0BzfbwyxBkH/FhjJaXuMeCQrCo8En5iQJOIBnIk6Y5u80soh2zfcdHuAQm8wU99YWW94OK5tdzYeBbddTG9cGpxyLjLdSMnqxHAa
# DATA bLco2VOvbMJsABLfaDKlCZueZ8yKtPscGcq0mqFW4y7VVFYwHmyN/5ZCMXfKOF9jdRwGUz0SO7MGu9C8wRQlTo4Mp2n3e0JMSvRG
# DATA c4POEo6oxMDLK4Ol0GMVSyvDKV5qO0stLGYWQl219B+lLEMy2kHfdW4W5GgYMYQGL42dEAvllNjY2gOQFaOIj4eThcVSmj2yd9gp
# DATA lhMvaijZOfgDvdVUt3+pWqYcbuS0bjlFW7ea63BBTgU9eeaAnlx8vaAnORwJ6VlBd71kOyszUZW0qzSYBFdXbzsDrmm/a5yqN5aK
# DATA 6dYTlaoohVvQ+lGCvMmQkjQX8L8GSYHC7LGYAWDU9m4tcRh3Nm5OKfg7tkI953CHmk1I9hYJBXwiUSrWKYMmUizV2jjEERe16JnV
# DATA nugcRqfRvuZgNxlmy8EHosW3d7e39lv1rQ35jE28j7GfkOH+wu3RgJv0+qRsZCDStYwoQbQ/XJ0NLjhBh0mX5/sKHBXQ5oVkhkH5
# DATA Bauf1Myr0QayDImJlrDvV/toPEySCDMUqGBvFcI2GSLg+RH6VmLSR67sxwDDDz/JVzjWljAIxHMKgjnsguBLvpwdwkdvnx32TqbD
# DATA acJxuRxFm7AnM7wlNZTmZECAPP6A5Y1nNaZHCngPX44Zkr9gxOIXjHrmXrO0f9g/pKYGOTG4ByvHGctDlWwmulOBdQtZWVTgsd7w
# DATA kpbV7GZsrOMwKoHteq1GwTzUHQlzn3BMqKf+1rtMLJdCvlKNAOsC0KzH6dhdQdatNqY1RvYslXDqiccpE4NV1sgmTXj/LUgDYPnd
# DATA i90y7U+0EjDpErCi6KY2Umv0OjKjcStmBj3ABc0h2GxiikFL6vwugmmrqoZPBmjwwyorYy5UJZeapSYlejw9Gld6w8X+cAJ+1Is6
# DATA XNiDg7GcXIxJIFKGtmas7LgrBJAe36PsTi1Sp8rLyvOnao8FNWnqdSUi+J20Qp79ny9mUx9Unv/8RLcx/cXVM+slnkn3k+4ZOKiF
# DATA 7rBOBHnBAx+QeATy3qgeqMB5CiSHNnzjsPwFFhJa4OkFAnbdDEF12ungoejsMiB+qVaF2iyPB/bGoFIYzVzrC/7TaWPDVTmijO4X
# DATA lRc4QYVAsLEQuyHRJUojNQN3Q3x196R4VGjcNF5qkiGsRrHjR+0RZBFrDaeT0VQ+nBDuVG35jSXFNHmcNCxQhOoJMnKLcow/ib/W
# DATA nQKaNmxtQMMyB1MUj/AWyRiZ8HGK8i8DoSSTIX1FOBQJhoIQLxdgd2HoFMPblBLPoO8X9prSM2K8kwHE020nBNxfsBMexZDfbXp0
# DATA Ghk3BsgI+eJnlx8BTlJ0+eWLD198gGkkIevkRy9+Dkkho8uPZErJ2IGaBxf69waCVUTH/TaOmBGcPsBUvix18MsS+gmBmT7GZn9/
# DATA +SnAN1ErTiZKvy3IFALuN0OAPRn0uh1s0ICHii7/IN7/M+a3/CcAMffrWG8PGGIUQIykjMMd7bS7Z2gei/kBwlmZ+FOfhOpkHtFm
# DATA VydD1YPvf4a5j3+GmTc/BLQrMTPhhJ/ih8BEF52VVdSIdlkgRspQSPRPhgyiAEGW9JO6DvcGkojkIyA0huMywbfkBHya1tVfRybp
# DATA XD6P3SSh8kLhp5ktHMeX/4tSQIvp+PjyuWyt8ExtuYsik8sfEOELOvYLTBX9HIDxS9Srj6Nn3va9qMJDGP9FJTLzUDOgvaDqX4oK
# DATA 4WVABoOMpy8+tJ1x9eYSzEJzKXQSAYZTIIweVLGYrlleLIgPKeM4a4WCQsDQ62vwsD5drj04OrVvjDzbsLoFmN7nmDYWUmv/bjY6
# DATA WgqhWyq0husvM7K6JOOebe5IejAMWsO5sANIik1zFlRRqUOToY3wQ6Fomeo89Zo9/P/bynv7R8WBXmoimDoUpFUpksNhNCva92VW
# DATA 4QT1ns6p6LASoxJNNKRA13pYcdxBmm6cDgR6ktNBEJdjdGVtxOVjfhN+KzabEiuErRcUp9QiayBDY6GykB+RgbdFXogqDTbnOg2d
# DATA z6Kxfrc7qhEyN3zUKFbmJtGGh1CWBYik098WUoGqde95I5GsxWFKZuUPpQVPxyv5IVqww7zNitITl1UrpkuqR1VL4nNpPDN4ClOn
# DATA 1HzmUlxIC7KxpSUiGIZAi28SSUrho1weDMuoGhhhugL1DCDCkA9hPld6fAyuiXhmsYcIrDCIXa6xwhHjFhzfPMs12wm9wbtO6p79
# DATA Z7FTf8ubkw5Je7cGEprkEVgWTEx85KKazIsVynUAp6mNhj8LYt7yigWLXaUjKB4+sFdb0VWZBwDU+GPTKtrgVPNNeaWyfkVXv/hw
# DATA 2uuD8KPd/fTbc8KB2Ro8FxBsNkSbbpi01LJNp+K+pbSHmnvDirrWSRV2GbKNifoDt8CLBct9CxfS4FFF33ML4S1BNy3Npph5UFpO
# DATA K9PJES75MTwpxK+9+9rZa53919557eFre39Pvm1Br69G9Q1WNM3hmoWID5H0CAOHLIpCxb1G88guFTR7JGAYQazBOSlFFrR+VW5C
# DATA iEo2gzmrkSK1iwXfIwQ7V1I9KC5kOZJRv4n0pTNZvjelucJ+l74xv5NaG2um1FNjtuw2jOR55uZ70k5aY4LnFBVqFZjE9TRyJaiL
# DATA eQtDFRwmS7e4crlNF7Ry+SfTHqbPVfMtmaUb1GTWqxmf7kCAsVuImfrmaNZkMGdTo2KP10IYTYUt5YAMtk4MHhOImPYpN5JI6P4r
# DATA N/ZOyUh5YODCSiHX26Vs7jfxLVlr0Ko6zstmZ0zIWR8r0+yOg5aZ4heZQjC2G5WuNs16EsCHDZlAHIdVWauriAky8EawxqYZS9AR
# DATA 0z3qt48EEwPApPhb33K8/XKNPaVrZv4rExw5MOekS1XYyLyuhoKmmq7q0YIG2Wlo5asz3VqNuXL4iqokgGHibbUZkrynykqR0wNK
# DATA PC2G6yShzZlym+Qvcmq8eYAR9CYt7rTk4MbS0hT5knsxtLImfKAzb2jYEKUeB8XUki2UYzeK3iVPVfRqtDcZjkaIknYikWgTelSJ
# DATA 1iLJvDCRVi8RfebssmhZEnfxCEFrpTuVmMGnaALeuFfx1pY6rTRuKPd2upKTiy9ShgrAEN8UlFHuUACxyVRRz9qg19HjBi5w/iFg
# DATA bnfjdd/vtIW6Ggj6KdxdKoYDtgOnkhraFc8lq4lrPYrcI49m7JkffnXabfcxejv7lHoHi5lPoMg0Cbsz5zvxyJDIHQB1LfGtmJ6c
# DATA u/aEtPrTzDfosE0mH8CLSz82vANDC9hYB3LV2U69fHn6F6VZhWsQ61YRXB+UHF+Aco+0X1/yHesPqNrLlU9yhsokDtsqD8XWfS+0
# DATA THLta2JvDuSsY0Be5vrJlScVe0fc20hZLvhQJ23RnEn695nXSZ2b4MUvQNcYmZrRy89e/Dy6/B3cOfER5yIIzgAqQAoredDWA6qr
# DATA D1Fr/Pnll6CtBMXxn0Bl/CWqyz/mAfxmrpVJ0UzkYN/hM7jVb59DBg9Szly/ToU5x82b8m6hj+i3OXAlNKQLW6jxRQdT64WfLb+c
# DATA lDgBWQVD0apjlw7Z/EeqRuW1g3ac68Z/4IlF3v6kKISrZUFBbo0TzBwknZUra+OTKbCzHfylII2cYuy1VkscG61W0XgTTIytNr9S
# DATA iJWWn2D+QR1SAzJJjoacCCAR4oq0mKG+UsoRpPXs9juk5aSwLRKf2CwL38jqRzY21nwR1g2a46SdHVlsrAKcynBFga8yJwxanlFs
# DATA QvscJmCZjvumxi84vDIqDrCXGZNQLmPYDET/nY+6NZUwDA2KNfkO/oG3En2rhG8VwzgpOKmauzSZmd7BaSmZ7hEWB8BC5PQlTnNH
# DATA usMfDeu37TeBFC2vUeE+8poacjgtvcuH8FVaLkuWwuc4ZypAko0FS+B/a/z8HXTN5epd7xHv4HQNdHRQfoEGKsH25+KzQWU1DUhz
# DATA G1UwVVMNkhH1vqGH1cxaWk6+aPI067SRan+zMFVNFzr8zDc5/GwZAPCJukvgN2UKUEp+TT0tsUvAvC8WrYV2j1YLKaDVAqbSasUB
# DATA 11NiN6lekiozx/e657PzcoAZoeugv47BzSi+/Dc8yj+h0zunQciyQoJd+c0oYDJllXOJDKOcowjTasOJ/uWL30AjUBkZVOGQ/yPU
# DATA Du1XIkGJz7k3kBgJm/4I3/0ALXkowwmZAEW6UiRe+4ASLYGu/B+NnOHYs0+BdtGWhW0CAi3cNmsQnkFOAwYpnlNKpMLyX0cA13XG
# DATA f+FF9drh37Pjv5aX7izfcfN/r6ysvP5N/Nd/bPzXroZ5x0Qd3TEhcJB234v/St4Uh5Ngloe9CaTikk4OLO0l+WLAfNR4mT2xxf4J
# DATA YaT4q0eEYfbFv/j4sLnMyNjHcFynxuLXui2V2K1kOO+ZUlPJ8oJnebkHgBW9yTkZcKsW5LMd416ID5biyo+H4EAP0dNwkXlP+rST
# DATA R7upVowNhyJpdy0WNbKRFSffqK6sNhWu9NFwDAiqGgYIg9C1RyuldTPgEBS+qmdtSmIpftJLmQCkZkYYxjXYrd/f3NvffTe28Z1M
# DATA ZCeq96Q/PCzENyW2q+WZLD1CAg3P07jhMWAJanbwuGwPkk2iViewwHnS5t6H9te3dzf8hMxQUyYUrVoz3xGT3OUDS2dA4y6occAj
# DATA 7UojnezV88CEBkVZIyLEx9w1aWaHlGGyodmgu95IgxnFyRX4Sftxtxy0hxJcBxQEoH3eYsEOPhLsCfIENdHODdu/PSC8LrjKXOQZ
# DATA oxbYX2qg2VcBzg0x6P0EIaQMrFekYAgEgMoMSR+LmnmLbMIlO4WFYkmvhGEsTZre394G+Mp3kaj3bLcoqkPG7fJ11MYgwyO03Smj
# DATA j7l2sR4eR+RDSnr/M7QNMPeWYSjiwtd92j6SFCuT1hEbdgDBszaCIvqW41yG7Mh8HuJtHGZ4YbSdvktssFCjdIA6dPMzIazTumNd
# DATA piRvYKU97CWjemtHec2aLgUlY8PFxQuPf+HLwegMQ+nf6ySG9cIyKqRYMGT8Q9EOUBgISk4o9cZdGc4cyGPfLh9D0PCz5ZXS3dWL
# DATA OOyYCDXlZeHr21v7a5tb9V3A7Kxv7W/bB4ki5HmMKDehA+TCL6aH9HT6gi/mY/iEsN30AiymcDwMBu0NFzMLhvTjKlZkRhPzhJRc
# DATA +FGxKG8gs7K4lhFvkWLl0KfjHMEygbAY8NKnCTVUKDKOwCBUrY8yliJXjE8QHsiosgK57QQx+HFJDVVd04zhdAwHAYWI1IMUcwA9
# DATA m/POPfLPI3ItUwHjcQhNLjhGdmJM8XheCMHZoIcJewHAHxbzk4sgsKDetAGVf9jyY6ZMcWKTAzjWfg6VbDQeTo0nDhuVhSY4SolG
# DATA 2iCDw01sh4eaEq0YdLKmmUoZh5dKNNWA6R1tCtIB8+wAkEmSNfRU8RplXAe4zGl7mFRkLtR4YCqBfQhCzMvCknd7UihmYSXmTZlS
# DATA COVMMWNNaWbI9x4ee+WXl5aWisVs+MTsCdr+gThCwrmSQ96/OXITF3OCvBOza9hyYNNyNeQwXSEQoEPYhStlUBULM5Ml51LPhmSY
# DATA hYUH9ftr6yRbUprzva/4/Mt7BEoMBbZ3YKAuiqkWkAIPJSW7nM7smuO08mdCAgRPRyO8LM/oRFpPaSuk9tAGrJ3Z03nDTYsKi+Kk
# DATA ayhrWuOuEPvgriBdI6rSHVE6TWR74BV96V7jBSj/sBkQBemB/47vmLLxYrQXmJPxzMxqS7t2GHAIGZnqckQ4KwVWyzTmEWa0lCg4
# DATA vFnDy5hhGIanTlpatBwIPC4qU05BWoPp6CAnlarYDnUq+olyAgXUkZZHFeUeVy97QfmKLydXuZhc96XEDYU/1v46ljBvbBTyWTN9
# DATA ejY7BoZVGvBTYIpEVTkwBmxy1t9ecXoRhufRsoDvoDOre2oPUMu9jonHpX8t5otUD/L4fL5nV4hINzmoo5jEw8LenykyPsyxsynz
# DATA dGXWjcO7bcxx08h/y7D8vBt+Ppo5bx/+zQPm1Pjq8DPKK0C3iTDg9lWuEoZ3uNIyjgszLxfOvTPH1eIlrxVXulLkvU7kvEpc3zUi
# DATA 83JwDXeM+e8XKX5/mjwWct5E8t9CAighJpKEvnJg/gtXN60ducSPgpWmCe7g+9btJOtKHENV5gy58uJ6ISxKanpllzWqBclnXVck
# DATA U7G2fkgtCa66+6a0pjVTueQ+B2eE5RPpD4X5R7PEC6Smh5v3d9f2N7e3Wnvbj3bX67EVaCu9kzj8aEQQN5qpi7XV5emRu14mtx9B
# DATA mg2ChbKMlni6QeVaj84lbbMgP/Qo/ZVaDq6dMgG4nVT6t4ebew/X9tff8S2IoFvn9gVfRuKmA0a6XNHqECJs/tV3H5SMpYc2ah4k
# DATA C7Qg74noasfWF9k26kBb2jRjYR35Gd3oJTM1eoogtIJSEK5SHqGVbrUbNj3NWHVSXiY6h4E7lqon4zgWqOw6Z+4GSNxGRuT6bn0j
# DATA TsctzXNpcpFw8szaXn33+5tqF76KAkUSifMfzV5lQoaSli86zROIgxNTEB2Oh08SVF6PppOksuBJNo1A5NLN0MZpeukkQxrW2Zmp
# DATA r2DCdwWClLNKamHEA5kzjwGaW0ImByKgLeEjraaBeBgXTT2SnMi2OuNeg/cT9pQFK/mdIFvMDcC5AhZ8SSUNV8SY5JqTM9Z1rQfQ
# DATA PPrSNI8H7iumdc6iyLWH9zbvP9p+tEdLsr+2e7++H8+XI9AYu04UuCQD4T3e5eTaQsGBqogxRK8aCNFTngDaisSP8O53oXxkpiAI
# DATA C1GA2xtMzw6VOgMt1shHIgZGYww2aP1NBSsiEcFH3THgKCSIKYSIY7gpMYoNNEbKbA0eR5htW4nk2ANuO7dW4j+JMsKyBF6HNsLY
# DATA Vp5d0WiMmXyugDCYIROUrSJkVQmoPTkaGaVg1Q4hX+bgRMP27ojlE/dv3FuwuNAjLgSd4o8JQwdbhjnRWEkXAO8v3ekMcEpo0YQA
# DATA 5ewiTQn42Ts+7qJ6ZnNH134GAZcA1hm1sZ+VaAtPCCHOAR23B4a7IuQI7QJcYZBJODKks7+19sXb3jNR8QwNRHoDs9QHUiC1bhfM
# DATA RfiMdIQO40f08Kypkr7ooIuZPTReTeVhXMEz5fPIOgHl8OhsPl2rF+qESe/8wLO0a/5MQCqlA5it9bi4HgH61Whf8Em1ILDByMlH
# DATA 8lW5fHBePe4i6x0np70RINYOCO5IXrQ6jD/pWZZCp4U5q8EzQxcInRw5sb5840EgwzvEUbQhnrc1GSK1GKSQ00ygN8UVkEYXUnA8
# DATA le2HjT0V1/qjkr+HU9KnJbSvkZ+W8WQ4dmyVqi+vzGlfcqty5GyNCJ4OMpriWVgsZvG6oCDKDFNSdxGyC1/Bu44oLwC5PwsYnx/a
# DATA MDt+ZjMzqwRRMD02o0PpUYH+UHZU6pWZK9mOScrjTwyQPcinIW8UefuavokvIe7pUUgxTzrCGa675hklJRF/LbPC7N17nIv+wkCT
# DATA 1ErGts1pBXkpUxs3eoUofwKZYQs4XaVMp07XMiQ9zP3D1b/0eJd0L02plGbhubeF/DBz8qs1XF+NS1dKH+iVUMNaDJPOESU0yQZ8
# DATA eWcd+dJL1HA284wbGorBIlYbJYbrCWLPGBKu9xKq1gwnz3RkBUytqwvyY/AQkZmP7dHzmRPs0eyTZ6Y/SS4vEj3KkupQPB20H7d7
# DATA /fYhgazEafroa7lOpqupqV+YPJE6GHNwtnh0OBz2Tf90dSXJqI+il6s0zkZVXPCajv861qq7qX/Kqlb7/6SS/UUAJFXdotudc4aE
# DATA USDLKxLTBMAaOOcuHhFnQ8HvhoPeEWbl5vIE2XUKgJZeoe+oKkIgWuHtMvdWsf387duh49m/20UDr/7d3zBFLW2MdWkgJBu5wns/
# DATA Y2dCbQ5aSRAaP2VIVj1+P+x9n9ENG7kjix1rLFAJhZGpXl3beFf5CPGpaimwVTi51lnrCHMt3CHOgQmv3TUeSW7WH4rrdH599fZO
# DATA nawhtto6n55doz1YPZa9TekRBSxnSSaA+mALJ45E0rQbxCB8ak8iQ2CjWIE47FG8WV5aUogTR8P+cByo1rQTGySX1VfVCwarUOgW
# DATA gT7KBZM6n6Ivavmz+UqNV9wUtCRXklSlgi7MU9pQ9U3EjYU0faDBk6urwE3RaDuBUBRAV+xNRDlWBwIUFZgQuyPQ+GDmUqnsmyUf
# DATA /MViwNrQrxrDNITqahpVAlcuWXimnYXNHKAt2Nvcui/hW1Fzr/R9Jimyumsb4xjBctVp98FIxOInmAYRURLXicNakkoktbqT0/bE
# DATA 0CvA0nONGDMKVEAqiRNQhaGeYfJkWJYEoTM6SltLWybDQZKoMK5lp3OOUM2pugK4K63LYiSqiF61COKsBiCY4rdYyqu0AtaQKJRN
# DATA Xcrt4EJDBKDjpqsy3CfIz595lm1u0XaVQfcm2ctAOKH1m1YF0LZxxCbzSi32E220mnsJFVfD6NnBgHYzZuflOfHuk9XbS8tLB4ML
# DATA M+v42VBcSim5Eg22wcNqUlceC/I/s+YONyQo7jlBkekrW8JsfezKSxUAcgufiKBjjVMTEHF5BqHBNwgUkCfMrhXJnetd7E6OFrHc
# DATA oiYQUtEBOdAQi2aKGEU1+jO4rtCw7CXU8McYTCx4V02mAYbG5bpodqtqlEt+LUSmKYF3uhTOuYBGvgE7RlunlJOMQbZHfstEZl2o
# DATA IWlRuvOLopMli9+0LjOYG6l9Jr2hTMYVyN6dwsHeWdtrbdR36lsb9a19yc+kNicHZHRahnrKTW9EDZbDaMfhLPVzYBWru+ocMMQu
# DATA 3HBTR6nicumlqhra3zofo5AjbNruMzoWHeeADSm491DcOcUF7k32WJKnZCRmyPRXf9XO4BGxBBGdQaYyUq4kcA0QjLw9iIxJxHNY
# DATA K40Vn4BeN/EGeKycphpGHiJzHWDWoZpmajVSoIFa4sEwnh9hWcP6ZL+Wv/xsOObUN21AZhtyjc7d1JDcfGrAK8T2ksN/u9+iDrgR
# DATA uUa3imTBUd+Vh6KTR0nVqALtU0J8dXhvVnX6vvoMqKJqxubyPtNBuVDiohjaPxfsDwaooR0L1vo/HuI2lURyQ95qdoy5BB2ok4KB
# DATA XhQG9XJwcVN2RwYpS9xcTBoaqwze3RY7arnIfWodVKwGeX512pOuR4TB7oT8yUy+qwEPuVbPGOctelCL7U8/349vekfhnPVQ+iq8
# DATA PmDIuF8hn9w5KN5Mtxag/mIuw+Nu/eG2uLujVmF9e+vtzd2HdQd8w97cVcd1nPa7fUbbbzhK0OOwHBTyDsdslR5SRtPaykp+lbZN
# DATA TnOZCUHh9ki9jOK3NITLp5w786Sb0kcyrudsyuicZg3FdABQo7xkOcXMxCrO9Hn+zClbIxgrq7LGWkILgEY696lYyMXjtnpQTI2r
# DATA 5RoDpOT3HbLXgiyBhG1SuPEzGIR8IbcZnHXQe2QRs3+Q66OKvU7TsFKNM7JkcCUTuILAUhSCJmq55Tkg9cWs3g/gqkLQDjHQMDef
# DATA hbca3MsmC5lnKmbsb1e+mKMVax6delyA4BTRJNCEUWo6oIu2F7tBlxkbvYADiTyDVzCSKnOUPFLON4FWB8dGne5zFY7EmKnYmh8a
# DATA NzMkw4TNzYbMhZl0YXLNUAJN9coiArrETk6nU3n0G5yy6qX9UoyxKt+2oZHSwDi0RJxTGre9ply5XJHoSyKAmT7/vqhetNthRZOJ
# DATA Jy+93mU1RhxACGFHQV5ZZUylhZbXTddQyhZlRh2nrWWJObVWKO+0k4QdRyVBMFggXniOxHeYafEd9TmIJ3gkjQOJWAadTVupkzP8
# DATA k72YWs8jJ5dfRnHehXVds2W2Lba5WsEd+XaFjP+OTFdm0W2I/o7dUBByHBs81nRiHTH8izUP8IwiwiD+Kun9tBv9bXT3zp3bd+fx
# DATA Rq9vfd+QhbRTKnhy9EAR3S+M4x8FwsBrBSM0oNy8dVDJ/l78FmU0ydLXQSxJ5aGHmKQcNmuWw6a5TI6Dpn14UcY0omuZD2z90d5+
# DATA a+/Rvb313c0dDBHarT/aq/PYQB1CVQvGcTBQFr2XC4chu6cTAmPGs3NckiWz28WLWiqWj/z0zv9pzTQ5VIu0jOFcdEG7SpaNnSEm
# DATA NJCmeYHJnGhrd6KlwjDRuwHjRRnDRRcSHWrH3r6uzx8Fv75cFHW+W2ZKgFzK3PiIHNyZhuxIs8EdaDoQlPZOsMKgciJpzBiJuCNv
# DATA 1dd5I//XR5u77m05rQ+e8wEsTScPWIet7587ayG9FsxZmCnwacnv5jNx1aqqPuPFK5BIy74xpqCHBHO4XFxk5FRLXVRI5pxj43jO
# DATA Y3KyhMDRHU9azGtbzFgTPzKZ2EXpJZINutac9In3zAMus7nwX/aPhAYTUNPIxaM8BFxnMjkfj2givk+1IdEHsOH9pNWB93izbGz/
# DATA YEts/I16696D7fXv1TfEbImTDoR1rBX858F0jF8WXDoP5fbUv6dl90yhGJ8udFo9ebi77wWKZqbwo2NQF+aDoJieIW4uT0CUxszd
# DATA TBNULLlDUd00UszxAXuVnIFptYcyR9LNlgeF9tN8iaby2PP+gmx42bs7xyb+KqxaV7dSzW0Py7JqfUVZCV+Fs5gyniZdsYriQ//8
# DATA Tbz0GeFEMhom6UJ8Nv067PehvYgcCioL/+ltPiGL1vXZEq/fOnhF6+T12BKt4//abV/+0XvzZuFZ7JrCJFL2rNMJWaYv1OgrFzhn
# DATA zLKo5c9WeXXb2xXsCpmWsq88j1fQKXJW4knTKXI++9X8drGXMdfkNlr4WfUy1O9+SIVvQLDsZfZvWQY4rlwZ1rCe/K+nGQvnmvAU
# DATA E6MBJ/8SxrOrmZFkpkBuxcm4nJl37zrsQ1fNyfeNbSnDtvR1JyxMZXRmvkKiq+nY1jA6gr6O/UtB8aRSqfg9HH4hvUNcLWXBba6o
# DATA 4w8Nt/OQ7cC/kSAYhNKRkktsjZxShk/Pa7EENolnI5fkhCthXIoQJsXCdd0Zc009h0RahgwbRiZH1DEwYnseKu3B0elwPNuJc2Nz
# DATA t74OCBboQ1J/uLP/ro6j7El4gDlsGZZVRkl1ElLCGIwQ+REgrmiAsmI7L9FntJWA066KkVGko3xw84XC7G7/0KiUSNIIb5exyuHA
# DATA YbsvNe3VLkfq1pc20O2Ha5ueqhLt1vkRXEmT3utP6J7Uh9jpmqigwnjS8uLJq4hWDbmiMs4XLWrGEjHwqH8LIz9z7E4/ue5eZK6c
# DATA RF8QK/d3gjpa9R9u7u3vxd5WJNUNs5p01QuxP0vv0ju2hu9Tuenxu6ZjasZd5olRe3x02nvc5Zst14Vut9FwcNR9UyagN9Rpr0bT
# DATA AQIndHWLPcga0x5wHEYXjCmUOOZwDNteO/lye2kqGdWxOV2sjapz6Wg8tpANkuA8AbZnQkcEqrkqspaLVIHnhJy0RXmFn1rOYLp8
# DATA 9tBLBMfVGr5nzIR++ehUvFjA94oZGOBWKjdRhI8Orb8PKOprp5PJqLqogd6rt5co1C1UGJZZboPKWMMEh3RIvoW6ZPbbAqR5Zsfv
# DATA GtGJVfCsEjSflMEvc9Sl4EwhpqL6pBo1LHcQ1VTRUbzHI8QFEuWP4+WV1ytL4v+Wq8/g6QWGyLiaemI68MYzByyCxK3yeNhPcy9x
# DATA axqenFBg87O4M+5hOmIyUpalDmg4kvrDZ/FZ+2kZTO9QaHnpjHSQT8s83vh2fOE2QDGnR6fdo/ewhomYOxhqvP5wA6VLQXXIU/G/
# DATA x11AUrjB664nA2ZhEY2tQlZepDpvFCuC+wwK49rfynBzTIk6rgzfe2upulwsVo4QmKFQdEqInxg5QVQoJBro+h1k8hzYrB8I3gZc
# DATA SjxYXqFg1PGkNeqOe0PwpItXlpL44iLtcIUZb8jFEte4mcAecLWjj7aF+pkMcveciGhZ/HWm6HjdNT4O3L7xYxkswRAMKnW2pTYh
# DATA +7P1xjP1hujFhXoLugTZc2CxtL8hD4Er0F1zZYs0Za21kXRclRSzrxZ3VvQGaBjYZeSZxQToYXWlsrxc+bYQUUa9QTfOwRSUwRNm
# DATA 5/72Rv3eo/tQ+ExMXw/ubZOjUW0pxlmU/CB+Y6n6BjK81dXbVfE/4+PitDNCKpYRcSF+o6cJfcKqoci06nioZMoyhMFWF+G/+hnN
# DATA THWR9cCW9zrNmewCzZSuSZKFWQ8+u5jFk0mYKkthSlwWXPX+V+N+53Av27+4imAqBZ9SHBO2GwXgr0tgeEULsoI+XLwETE+qR6Cp
# DATA UctUhqbq/XNoUDuzNQrycmbrNoOKqNw2sQs3somQRW1IOUZ7xuTlVT7pxwmCCsmkvpW18ckUdusO/lKQ0HegMGi1xOq1WkXjzYqg
# DATA 71abXynEKsIdaJZQl2uNWOnTyxoGmkBa0L0/JiifCV96WJOh7S/TcVfx5fJ03Odf+DZQBmByPMFArFJnt/KnxKuKoBeGj8CbZJmD
# DATA VpF5TZNuGfiO/kY1kWzkYh7IozCE2dDMmJlyGchXlIYo3NoOqsCkA4whXZpO9rYDUYwSPSIHpibctabIng89YjnW3pmdhpSqeop1
# DATA slWFBkcGFBPsITxAEEO167H4JUGTPpbFP1A60YhT8K1igykEKcVFmUCvtc70bJQUggDjWC9pOPCjgWeO300+2R0kgrxa7eSo12OI
# DATA aZbl+1k97MaW4heN7liYlGxiBdAVTD8nx1wMnr4GLyd5LzWNWLXI6UHJ1naBLyZqrtz+FNVaqFcdC56eegkUP2uK+b6An5WFjl5K
# DATA dZoMDGrGWuC2zqAOCQCmenuVBXd5RkZ7LnizO0uGvo3mm5UjV+iVwbYyOmTgBbt9gYdXb1hzSBPAJOyBnnMW+JtBmJn9kNzdHb3U
# DATA Xc/XqrFpUAnrdsXwZVaqLGMiQeMR4301QP8spEORWDdOOAeGWjx7uPJQNDIns8LfW1h02uzk3YjZzeoDuOqIvmC6yG56fkY0qyvW
# DATA ie+B6Ctn6JRuFdP3CblXUmp7iGmz/CiDh23x4gp7Rx/PPnCSZ5fwR6GmU5ooGkvN7AYNESDtbmmQu/Sbv47V0uKXO1SNapS2TrJm
# DATA 01IuEbaySU5jbglRV3SshWajVgu71GrBPmy1uEewxknvZDBFYMUCfGz3K3ub9/fruw9Lkf7+zqMdM9E8Pac/BaqgFHEqlpstcRM7
# DATA 17oW3/+FZO+FKzt/kriwd54IWq1DK9qVEzQsw8fd0bh73Hua4f9pQ/VaaXoVqGGuxJiB7omrcIIZ0V2053SpRvTo8p+jyz+/+Nnl
# DATA J5e/v/xC/PeP0YsPXnwoHjwXXz998T8uP4ng+YsPRbHLLy8/vvzs8vMXv37xj6Io/P6b6PIz+OU5vvz55aeV6PL/FWWei+o+ffEh
# DATA vP388mOo/8UHVrkI/h8a/vTyo8vnouQXL34Jjf93UeSPl59HazubZfH0S1EXtPT8TejXz1/8E1Qknn8kPv9afHsueuB0+Dl2WNR/
# DATA +YfLP+HLWEHFvWWTDndtfb2+t9d6e23zAU/Iv4m6vhSd+kT8/QxqyzVubvTP+PIfRXlqNDKre/ErnJF39vd39sp6XkqRKP4ljuLn
# DATA osov+POvxHN67QPR4K/Ds/ccZi8yJ8qZjhe/lAP4s/j6gSgFS/QvYuKoGHT2M9V9a85e/NKbM3RZb70t5qr1EGJ77oHBaPP7a/t1
# DATA nLr/L2XxcICi37+Hr3LZv4AZEA+B8p7DeMnKgoODTuAjY5BLd5eWRNf/H1mtnHH8/lx0XIzY67A0SOqOY0cdEv3y8rcvfinWlmhw
# DATA HrKMsHs4aTiZf+Je/RbH+4n4uHw3+l7vXmrHdHxAoF9pW+e34sMfoJ8/F+U+LeGv2PznQJifyu/PeRqRAKsR6LeT6iL7HHafts9G
# DATA ffQG9DqHFMpds5jF/0UtiF4JUv0dEI/dM2zsEzGbP8eGPxCFsS6xbvzq57xcn7/4FVC6WwHS6J9xJL+6/IOo5o84E+3pZGj28iKd
# DATA KUs2iC5UmkML+eHyX0XNsEzPBZf41GMcgZ3Ci/kHpEDYib/I2Nbi4/+MLn8v1uRnSNuf40p8Jkp9Icjn08vf4S/U9q+BnYm6PsPl
# DATA lVQmuNovRZWiC/Cr+E0Q5YcVODT+5pt/f3n/Jn0hA51/tW0siX93V1fxr/jn/F1ZWV2+K5/x89eXV+7+TbT0dUzAFFRvosn/Q9f/
# DATA xo0b693xhEKxuxE7KYEUznlltfGbdIvdJ9GutMRJRy8Kk8Cg7d4Z3melNlh+p4pIlyefwf1Jfh4mCxhHBNacfu8w4sdwuZBFxqoy
# DATA LVKqJ+fqo2ChI7hfLFCFLB3LCukuXbIMWy16mJQivNGwkltcBQZJ0i/chItBCUFOOSz3uN3rw72NmXQtFpLIJ8AjBa/7GfJDyQt3
# DATA 6uIiAJxX8NxPX/x35rbAqplXsjwGwgIeHF9CQXEykshmyXCfIrMVTXwIVYlSn+HR/jx2kekNgVsMvtCIeSTghwhjgUSOkBqtBkMS
# DATA l7X2aAKjGU4n8JAsjgrV+o7h9oI44mQXOBp2srLIOTMUQNKuEMaVdGbUFNgatXvjwukwmTCch/6pRMmDzKVLarHyByTvK/km21vE
# DATA 2+Cb1ntMEUJ4WTWqLLK6RlRsIObjfc561Y6xBye2I8RLFCfziKIm8Xt8MDgYHyzFM1W0dGFBwQeIhI9oKV8KkSJCYQ6ERxCnWXwU
# DATA sgfeFz598Q9ADCBgfoSvCCrx80yPDCQJGJUPAbC8tLIa3cQ/Mzv87z7tsWjAFKw6DyKI7LwYW1mKnSjJfWqKlkLm+AUIl9HD3j2V
# DATA 6m+32+6gJ1SUDF12BEvf/ckU3GPAORxcaKcJY9ZKFGOwfQANVRQBtIjQxRrjJ/DiFE9JNXF4Dgr/olpo6ykFszAfiJ/eWfo2GuMG
# DATA Q/BzgE/om9EdoEnljbur6GCDjEI1K0e1LWrZ23sgo02SqIMZqxDTtJcgJgH4Ck0YN/9NsU1ATSQWcvDT7ngosxpQcAmXpx2rElYd
# DATA xp1hNyF8A3PbxNIRcuZIYO+Ib3rz2WPJGWxsovJ4nDJIRiAxfgxsEajIkc1/B3sBaItudM+zXTevo37FB2AecJcHzoqCxYX0nKEt
# DATA xPpNBu3a9p7rXKuXX6c51sq+A8M9CCR8umfCVfcjOKWMGRXcQDx5jleg597dJAen/Fp6wQmlSJZI+kQCID6AQdCSH/g7HZE/lQau
# DATA VyNYJwnDkESHw8lptLu3hhu2vr6xt/amOKA4Rc4ZuAjir2fDzrTfQ8wcg12Npof93hEgGntEIH4SbMyihxC/YWYWqGkkXxc/SXoa
# DATA tSHVCZl/k6Qq65T8UjscG517peY0krkr/83TRehzA44DsQxfCtnnQxR2PpS6MVTYhYSeFz+Xfphgrg1OlN4taFnvkJeAM1eVThcE
# DATA mYKXykjUVcFisMitybCViIKDTlLABmVysBolB1tuQupJSRiVwfBJQdJGZTo5Klbgm+jF2agwg3ehvPdZhHq3P9Is8BU/JPjBXf2f
# DATA 4Lb+Bak3n7/4R1RJfPDiN3YWpMAZqIJIRuezBS7D8pUme+lj9WpiHC9nF0xZEkPECepYjKGOROEhGYVzIzhd/i+aOhSZfoedShzZ
# DATA CzmKkr0MIUupesQEfyBo+HPUivwx9roe8AkOeQEbL3h+wDBnQNeFGHJkHZ2KE6cy6p6R/aj3GBJ2wlcWUPodnY/KdP/AWgzrCeWh
# DATA lK0uws8W7MlceYov/39Udn2Ch+snlqAHAqAtz5oioTun4vU/4eVGzSrKiYY8KwYoEdJHlnxGvfajhgNmExsfEARIMUE/FXseJ4k4
# DATA gzPm9mR41jvittyJU/VYthA2f+RvVgzNDTvNWiUDsRDrSlKi5kYykI2zWNmklx5K6g175IzTjUKzC6NPkiwvkyHJxKeEKghJkfiC
# DATA LvYJ6DtHsMdrGH1HrvMIQ3zce1qLK5N+Uo4Dq4lwycOkctwBzl8wG4mfHMZoWBIsvds+c7NmwTM2XHoDM0oc96fJqRMGCO0l54Oj
# DATA giwjxjAYFoxo7mGifPJp0THInfYlRCr2jSEgd0OJMXWtmEcr2LykcNadnA47JcZBcBD4zBTlVMCKLpOZyI0bITzxL4V3b7+xGvgZ
# DATA +Fn0X6Kl4dLrr2fx2I2tPbPPVcELxFH+e2XsMK5+wE03tzYV44jQRiBtJcgW7oo7lYM5ZqqSKoS0wq6GGlJMYqiZrxLrgJN+cFKI
# DATA G51B0jwYxLdwmIZ3hlyvbh8zUkMSDOW2Kt5RPnrd8VlvQqH3hWfwS+uoP5x2jvttMOmPemT1jhEwgNaNvBBUIU74Q++eHA3pNX5L
# DATA LV3KqzIFBPWTEk64neiecZKjQOdADDQSUZijMapV8pDREkh+qrSRbPsxuqOIGQUWx1/G/EXl76BKKphwYlZ+ict/BuJQhluiInFc
# DATA vPgHEuA/R0Mvnj+/ZQPIF3yhEzRYVuqz52TJhCKxgwxnwv3JsTI8T26R4l+QpD+5/INoDCxWH2gD3M/xwDM2g9U+s7urhBBZbJdq
# DATA gxDdyo+HvUHhOH723gXYzx+Dlz65opSs6ZfZPSoIq4i5d5nXgLO5IbUhBZUiyXZyCIIhJZxNxWAFs50fsRUjANRIDDqODWjIyq2D
# DATA cvPWd/WTigke2Xy2UoLEoVjbbPElTWVLm0bz9FPBGdC/OeYACeptfAv/3ooxFgKpXg7ETBOLq91PNDqofebqyr3i8uPi4/Z4sd87
# DATA 1KmAF8XjRUsuTCtkyIoyT5DiotT0LblStzAAJL4lXrsV+3EgdhiZkXfI1XYYYxM1J6SOzq89cXzEols1ZCm3gIsRdWO1xbzdLc9M
# DATA nGQ4MZl3DTNIRrrF0x6B29xYpvoRGwFr1yn6AiSs86i0j8665QYRb7OhEE8BKogrnM1rHKIVXAddHv4E98QPkdn9yWJ23CcSC6iz
# DATA fny51mhjiUyN9hybSfFAtD5/jFfUT6O19Yd1pe5N0OgtDrNR90hcEMUiks7kafdoD5Pa/GQ6BP/GCHQmHfR1PJqQbiY57fb78nfS
# DATA nwhBsD2iUwwHomMkDw6Ahg7Ev9iInLxBD2+Yz16DZ6+9xj006IOSU3GH+W9cXJS0cCuWQYR2gtS48WjQmwhZY8OIhNjt2oa0/Qd7
# DATA 5h35YLB2LGSZGkd8lYcgInbZwy7icGlu7WDwgzacFsGyyJusznBIjujPPgQSCCEpOR2Kco8etpP3aktCujsYqNmv3RCMjub0Vnzj
# DATA AJREfFDdXV29wgTh5sk1PXJijEkR+0pMWrsPY2rsQ03ire3BelvI4Z32uHazLP4vWrpdWr5TXVqqAp+yhr4rCEucmz/tdja6/fb5
# DATA XveodvsulNoBpXwCl4HaRJyxWP8mWTabNLvdzr3zGnY+URPrzEUgNOZKUTG5AmIklgRFsoxQpWfKGQroAOMvAN+E1HuTUxWrOZaS
# DATA rOGr2jBCOUyttPjKekPLl5VOdQxkoUxvVphIwlCBKmoMPuKgzVwXIz8K5Jayxvk/SpmWgydrMrOyX9Li/NMxTor7FiitRuHQEscd
# DATA VU244cbsarvaFWldblcsfVe7ghqvth3JDX0yfWA9d+XRueU0LVV1s5sxXdXna9MgIaNp4wbarkhhUNTMt9B2xRShwxU74akkaJoj
# DATA YVHTrP/KwyDyrlqJeWHe1KEtPtJJGHIUZjBJA9qaXJwrBKvo3xVTSIb3nS2Jvhp9r9sdoaVS4hdF8ijGGzfk9B4c9aeAdh6BZ8bh
# DATA cBInUR/QCPhCklT8LOmNeNKXQaS8LavGZFq7mYI9eVCmMbyihYIib3mrLOxLs4ydLpMOAp4mC4QyrGwiQddIwjzpJ4F87iy/gJ8S
# DATA AbYZI0HZxfoV+hzCeArKLGRe+PLFP9D18cX/JMcMvGCicR4umOJkdlIAkRu6aLJhdaZZfNP8CXrSzOFGPsO7O+xeDUe352ltKUau
# DATA 5H0N1vcfE2AJJnBlFRmJZOLlxz24rhj8QKcclAgk3ag/PKk4Lvvx5b8aji1iRqviAmX4NSIkn8492qW+65Gzbjc2XWLYYRFdbDa3
# DATA NkvaoUL8P5vbIWIXBlIzUqmlO10u/5/oojg9ftI6mbbHna/QCzDb/2955c7dFdv/b3np9vLSN/5/X5P/334XbNvtca8PgA8JGFog
# DATA byjjED16+wdCisVsunwclUj/3htQ0lmwRIwpwfR5lgvg8dFg0p/D3y85nU566gWKl5nPA5C/A3aRVHChww5FeM3wmyO3v7B3nDj8
# DATA HUe51TvZXhfdwePas5s3h4lMEiDO1wfrrbUH6DK/bih8Z/rZ7ZJHo3GOgY/Yx2TVfPEB3LZ1BMSn0uaG4Rjiv7+Bh+IVsaxvRgF+
# DATA eiyErieAU3X5EfjIYDzBz1/8Op7pwyfmrGUchzIfiIQgPO2hmdKY5B203VjoWjbSL1uv4c3Kk7Zg0HKy76wu5QHUpDcnoKweQI+K
# DATA 6QkFAo0sL3kw+0bn96lU/enIRqvTlb3X6/ddIEndSpY5zTak0S1TK5ikHSdVO+3TR7Z+GkyxaH39EHXoQA6fqwAhQSbawv0Sljxx
# DATA zAQteWBUI/O3WT+OOJ+176/L2DfuHg6Hk5ZkpwUxbSVWkR1NxPVIbDIh0Qz7QpKpscrFU/2WYa5lDSABTQe9SS1VQeO9iPiwWpWl
# DATA KY/avRba+8zyw8hJgdx+LveKs/b4PdSs00uE+kJgGTFrHvcRLU9MdxkdvH48PBQbXAwasPlGwyfipf4wSWD6+r33ulJRKe5ik3F7
# DATA kPTg2MOLpat5FLP48mpH5gSwdKU0FRkuFG5C5/QW3RCzJnWI0B+lKjQVYhHkqej0KCvr5LSOfhQ1md6DZrBIaa0OBql6Q7tGU3MI
# DATA oHI8K6KSGxHnzBVnYfuw3zW0jDvDZFJbnCbjxcPeYHF8FpWPI68bVjNpKjpEhCpP4QJkqOkMbSV6xBsbKqYU6oLs4aovVWJeKepy
# DATA THupgnnOrXWiXkLaCBSaZKvSn4ePMgryrTJxzmAFKJR3O/KALEUUtCy6xmEIXTF94h7O356c9o5OayQzVfBLSUplZuIw8TohC2L2
# DATA KZKG+CjF2sSP8hOAMNpnOuEEHz8RhbCFQiy+2GYG8cA7wblC+6hnh+YazTXyOYmU0/T98fCHCrryJXAcUCKSaQJ5xWnKLQtFRrvc
# DATA z4waA/WFeNu/h0Qqdnz6kqORP2YfKcHT3pTSsxGO92eKBb78gudQ2kLU9PKDspgjq4ggSreQeGSvhKyMNSSq1IxhcYSjw7Wlo/RH
# DATA OCwSLdVDcNx0A4tpLpTjhz+QTi9pj89awH/Bg4JJFYnOPgOLoUOQIavFZoxQ0xY4+oLYpcz61wSPkfXLVHIgW4DODVQYUgiuRGsR
# DATA yHGCg0mU1DGgrqIfL6gq+lGPHfANltFxIW+Phv0+AyyVy3gaY9+It5fLgv0QzdUQF1IzOvEbnjCQVmQkqOe8tnZ0NB23j9B2sQza
# DATA Mto4Ohu55FTNYjB1htxpxguwEMYbs/aPJ9sYGk3srLj3nYn5enLaHTDYPAePtXt9Q3MZ7ozde9OkmsElcu7iNJLX2xbdwtkL+Wdi
# DATA 834K4a8f2bR9+cmbEfknoU/zH6UFNlWEQX7AP8iHX0IVYCYFp2j0gLTAaNXOKBTt+TKPJMYOwz0ACHXKpvOVY7TlRCILvsu0FMMd
# DATA Qlywa6pHu3WAud6o7+YC/+JqaEhJhb82lqtNhUUln1WXm6B2BZT9uEl6RPN3k2XKWpllUrAYV7PUdMzms0Rf7fT2/PK36OAOVORb
# DATA xj9TWv6i58YXL4pldwR08CGo9IdH73n3MnCERwiTAd8gxbft1vpufW0/ep++7G78YFd+3tp+e/vBg+0fWJIKofcLsXE8HQEUjsQn
# DATA OR7D7cVxbEWsfAf8ZHNr38Q+ycZC8fFQZBoA/UZr8/6Wq7T9Xvf8cCjEo03Z00IxG5Jlrl6FEVqMWWHD9+xrKSyTMWegABO3TfGw
# DATA AP8p8RMAVmnVf5ihmfZkQQ1I9vIWBm8yM8BiYiXEoIAj/ofhrG+m878vEQ3hxT9gxA3xyrA2KrbNHuZ2Mgwf89kzMsBuwiYHs1Vl
# DATA dDBtFxjM+0+oVvtlqg4tMEApUcR/aTYGSlRTbp+AK+JXZALI1P8vL925u3rb1f+/vvRN/P/X8u/VV9TFGzKQj84np8PB7YUbN248
# DATA 4NTtkAmIqEQ6qVVgn3Cqd0rjjhkOEA4O8hqMh9OTU5QIldSc2zBw2k7AIKC+nrWPyFIAwC+ox4Ajh34EvS8gs+xCTHAyeUewxv51
# DATA wAsIEVJ9BlerCTWbbnwAnmFZG7Cx6bgv2qqMqXeyTe5sCX6Gg2NBdYB4j9GKdnhAbOLgL4x5vkDZydGgzvb6Frr6C0nOyJGwsP5g
# DATA E25MuOZ9WGBSuUgJI15Y397aF4JYfRewtvZ3tx9gcVsMAWXqeNiPF/bqu9/fXK/bdzAGqUOKUWrEhUdbm/ut3e3tfS3bhJzFFnYe
# DATA 7UIKD0hEmlJn+fGyaHl/7X59D0OkUIvB2V06wycDVORgpBQlmWQYWsp6EXNqz3N+AZw5egOxlAxa2zuWvxwJch6IF4oLD9d+2Hqw
# DATA fb917919bNIIm1dqW0ohNR6eiLlOODvOWK60ICjAUEQ0+1LUfazDY8Su2IHwyeQ0OgQTm9hHYh5GVCYpcXYPKZdKMTrBa3L7ScRk
# DATA KCPBYY/R/Y0orgZKzVYPMj7iA1ZG0ZXbTrBh5VFFDxfYPgoxm1d8kdUmRjpB1s6wC4doT2Yxl52Q+gddKE1hY9R30pWB0LzQohac
# DATA E53Uh3No0aoTjjxcMbsdX3PzCOnGz+5zf7e+t2eL3c6AKUeKXFdUKchxOTk3B0NQi2EEKPynELh/y2qsGdZWA5Z8APl8azh5G8jB
# DATA iSYzKngW4yyhfw5l1sC/qE7tdtYA41v0CG7USEmApI4g6QzlkhhQ8mKfPO4NURcnG2hw7U2FXgAvCWYhtlQX09AADxKEmkhtCAAH
# DATA kleTIFgwH2pfKNh4T4R8mSikAlrTChiQnxawJYigtZ7KThX90TeMUTQbsiC4Pp21nxaWSrgUZXcsemaaRa/KCnEW6kuNZ9R+rSZq
# DATA pRdxG+MaglMahCgcPF1aKh88XT4+ePr6sfjw7eMmp0zDskVxB11Zai7Yg+CFgX4XAk9vRY1ncVuvI9YEMPrERKig+I5/L5rFRnll
# DATA teq2wVkI1yjLvKhoIZS5D3Ma8jshn1aqxeVu5N9VdRiOzwtsx3gs52lqw6leg/tl9gZ1eJ6xUe0bhrpTmB5W0puqmN7H8E5HshXP
# DATA HSp29pPSXoz6XY620hM2OkWYdPb+5CIxTzCc8pSgW3XEZr0+V/Ws3JBtAHzDM1k8H7JiaKK5xM0cizoCuf3gkOYqrU3p+u8BVisx
# DATA dcG59dt4W5ePad4aOG/VZjBNo54CdEcp8HZPpmcFVWkDK2xm1i2YQ2Emjyj6qUbROUN1ohYtVYMuH+5acSawPpoUwfKifOY6vWTU
# DATA b59HbYyoa0NuhujGUsRgAzcqrv9BNskaXoFeKlshqhqkrA8Pj0DlQbIJcwV5m5Csb0XL8od1MfXAd/rdQYHmNZTBA0l3b4IZNayy
# DATA nLiOyR8v2NiEm9apOz4i/ra8tBR4hwiAOncTyyyarbhdSoxj0dgy+jGl35DMshpmoU6l3X57lECKE1wt8ZJFlQWjnWNBDskpNUTy
# DATA 0BMgwmBP8PgqeiOAiPAz6MiupC6jXfnIPO79I+VCsPOjviAFSx4ynCylslgQCzF+ifDRH54w02dPBz5zIWcqpCoKZOSUXAVTXvg5
# DATA IfNGV24O0PFeIXiJ6nQtOZKxzZd+jWVAM92MCr8/7oTVqz/Y3d568K7UqVrK1voP1x9kKls9hAIligGf9LNkVl3GqspDUC50Hm4J
# DATA VvSZu1R68SoEVyTDLtVjK8Eo+f3qXyh4PAA4IMtYCXTTUBHEjBz1IYXxccf1gzK4lFatHnc4rt+nyxZSd4EuQHy3gjiPiQ4C5csR
# DATA STuFuAEyAuXVm4yP8QSPX3u3/NpZ+bXO/mvvVF97WH1t7+9jcu2rnJzRGY9iRBO9EugeAimz4Bs1RV4SsYqojaeT4/IbEI0KI09q
# DATA Mbt5SBmE+yQ9j/xhMRoTU1rX2J820eSiyrWdnfrWhkuKqQ5WarpBo0o9rboO8CnzHzMENdmGJK64Uk5DHi3l2UE/FvPWLG7gECYJ
# DATA iHtwZcqmMIOJUd45iW7lsTK5LVKnGCcnlRMyA/x6Z4o3CPxk8VnmV9lTY4qzNENSaWKMDt3dtMXnmji7dQ8HjcqjrbXvi2lYu/eg
# DATA HqeyYNkXf2lmmb52N8xdIOlef99CTPt8joZjCSuCQU/2Kp8JHsAQSOg3CJgZVC7gN+g4oVT2Wpt7u/X7BVmJxNpIjWLJMYv6BjAd
# DATA HLXpomHWz1AflmLLNspR75Nu9z0p0Hjvl+33nSGCeqom64HbRsEuHaDRVANO9ogpGBhfVBgOctxmTdAf8V8wJk/Q6a1wiDy7sUIX
# DATA FlWiUYViYyG1dbgICMBUCFy/uR4GD0tn9Rm96Q46fJOBSYZss4VxXIZ/wKgB0SBq3mRQ+uh79Xfxp5g8z/U8H3ZPeoNBSkX36vc3
# DATA t3JXBegF1Cc48hHQQ9cOyjf8kTwthFzwHf2rfObQK09U3Nitb6yt79c3IqMPTTyDRYkG1wvYTkVWX4jrj+BRica0svY8/yoBofx7
# DATA rGXQottrg/KYyOv3vAoAdX0ycy/XomeyRcrcWVKckfOyyq+BVHss5lAWQoOnykfy0g9aZWgKcyfKHysn/eFhIb4plRqN6t1V0Bdh
# DATA IVUq2HIiJBTv7dsrGjqMmgTxkxvP0CYgiIutSsB3PFZnmFnxHbryGGI8HusBfmfMN7iRkFkDq2gYrzeLxWu/KMNc6DPIkMZ73awp
# DATA CR5IoYTJVzqeXuaISjt1Us+rjGOI8TkmvcG0uxAIdDFSWKfz/5zs07wdEVoq0mYFmDPciwS3+9FBcrPwVrX7FIxjB8mt4lsFhoRp
# DATA NQ30mObNoihYg8KVm8Vv2VmrwVhTeVishnU+mrMS93kf6OSJIPX3ka+8z1Le+zow8n3AWHrrve75+3BkgpIMYpbfT9r9yfudBKED
# DATA YDCN5Sa2vJkyy3KLUeGVpuHxhim6D24cxHEx+KroOChEsIZi9Le1aLWaGqDk8FR6x91TniDpbRiqBlFEhqDNKDyj/iP6E36Cn5i7
# DATA B/gCsQE8gJyuXyBmZE08LUmkF7rRG3uRzhv4o3zqqa2ScQg1ZQwKH+NShV94q3dWLLSnk1OxxX+KqkRBKI1qrUnEdSgIoDt+Xyxk
# DATA 76gINHawB5g04/hg2ajbPFTdFmJuQ1TWuCF41lsHhxZxiud79fXd+v77O2t7ez/Y3t14H9O9vM/HZustcW6+Lwps1Lf2N9cevL+2
# DATA s0nP1h7tv7O9u/n3a5AWqehWyo2pwRQbPzoYHwyat+J4vgHMFioaB8nBXvPmW6LVWaLM+98qxqVU4SCrGweH3fO/MwZpQkClfT+M
# DATA bRrIqr8AsDzi9Sb/FXXcqpSbN6uLizB1yeJ3q81bVfrUvPVdbw6/m937p8uHB43GUvmt5s1GVF4U//1u+b9Ja5H3noT0Ojptj9tH
# DATA EGCNwDzqm9hPWBIUpOZDiI+YxCC3CSal38bNdHslIh9H64dXatHyyutZIqsS6Db4uhhxzs6Eor7byYSQ3CvR/mlXKWwt1R1pKsFz
# DATA hLDa0a2iAjB8LA/aWmp58xNXYfmRMvdOSDcMbwDkiOwsPJKfL/hy2wfE3klLOaK02E+loC3wu2QEj86mE/A+jh7gK4hBX4J+DgQ7
# DATA mmCHwXuCnATE1/aEgOejSfvEML2PhkmPr8o62pNEnt36w621dUg5tVvf2d7b3N/efZfyAk8mZ+3BokK9KavuuvazVGw0QeeLzneg
# DATA TdWdfEbx3fqD+tpeXUV7SrMeO60UtOIplomYxElXORFSyfQQXGoXscXFZ7rhi0XpGbRIa/GWcutooetG7ZnrpX9hOMETTllSexav
# DATA HcE5BGoRcOCAgBTAR3086HDzt1CiLUHmdlFveZ0NhFUQyMtH8CwOxOjGjwQVltdOOC+2XgLzHhFf0JuG4yd77xSUk4eRMgOEsHE3
# DATA GQ0HSde7gfJzkolW7txlTxK4Yqq1huNPFAeruC5xpQXEmbfRTKBik6iMY1jl1gXUy6tQjNgKOEashlE92ieo1NKUXHBaFSX46Gdf
# DATA EYfMHx90BE+X/wE+2T5xojXHdpudcfsYbC29BOvD1JpeoZE40WVqaqvkVQbOeR1gLOCFboV98TNmSLIkiTfVlJUwBaLwrFiTIo5c
# DATA /Ft8S0yPWfOMQXy/vrsnpAalfBvjvXsyFay7cNYeAaIq1ydBzyGTl0ZJGpwX4CWg0+XV11ffuH139XWyZMBTcRJhlVfpC88ddelW
# DATA VFgqFcU+KKxGZdwdVK8Om7XcaaqZFpvwtSvo042a8HEKoDBr/DhAGLczYOfesXYx4kpLVN1c07C3D4kImapY/jd2r4XIHyaa/JvX
# DATA bIsnHOvgaWVPirkoFZTSyM8fPdrc4FdRvMCPOXfWf31U39tP71ciHo1MN5SWjJg/E6eO/MZJbhUUcHWG9xs7QAScwBYM3G3x3TaR
# DATA iTFn6Z7yK8Qfbe2tvV1v7aztvxNbPcpn15SFPaum79Wn50xRkp4sA5qVnqH22EXD0uXTAbEMIlFVlVBN5VoyjYbU58ZS01H6UbAo
# DATA muXM9ODqjSLx9bWdnRZdpVCsDmF8gadzLaKRMHyWqU9SihprbEYIBeghbJXrj3SrNbhCHAPC57O7qxdS08AaBn9IUhGAMLmUB8gA
# DATA kGU2QqVB73p7JZOIHm7u7W1u3ZcTwKcyaCkA8/WsfVQZdJ9wdQr+txSx121Jul9XktO2kDxQGuv0TkD0KwZ8x9LpviTEd1K6Vqn5
# DATA CwfFW1YENFUwN27Ry2PAK2RIfYmJIMguxgoZvCEBB8E9EEO19cqB8wqijrEju+AkjAlYiB8P+9OzLjgCNywXQeUd2cDXSRWFnyB5
# DATA E9XYOw4qVwrGFsCSzJwpjxM8kDISgiai65fngA0sJm/tSoHiu3HLzsqDvBoXhVSy0iw2DU2P2oZi9c5HcPGKD3sDE+KRAOGY2RQ1
# DATA 4GPVb5Ldq1sQJyB+B1Z1sRDyXjC9DOCoaMiONEPRmxa9c1Oth9uPtvah4bcfbK7vB5KhcfWO4Q5XT+q9ZKshSrePFokIbDQgpwT1
# DATA 7qaXtMpPkZZAPeVF2EHs01cluRR82tFFUKxKr4NwBOxkWUVz7rx5n3jpOGG4rCSKURPLXy98wFcA3O12WnyQ4sHQmZ6NkoK0RxdT
# DATA US04YLswA/MVlATiig+EDbmKowLxF9QbSLdOiW7hYuE6gBQ+4G3SA8WEiXGrAmA4+CUq30PTuzE0iq4IjQsdQSgiFl8yZwd+Qh2H
# DATA 1ykA74Cmh4MyeyYcDPgZwtLacLz5sS5CpKsjLxYjDtgocfC5u7Re6kiNLeBDZZQIP8IQQbJfVxgacbk8GD4RH7g3c9c0pplKrUFe
# DATA ChAgRUiwoJOfnLPAaEguhgYIAHAB86wPHOtc5T0VvBAPtTcl3UFMZ7sTTQA7ho7Vblsc2TjdSgeUKmKqxAPpB2dGGgJL1JSy6UsJ
# DATA mBJbk9oKMCodl6GlRxPsNVMwk894xsU50DXlxixxjTt2eyX6Ts0WgGrR6tK37yrM8lNtU2DdKOEYH4wRYgf1QeCeHzeLf0Fyk0zZ
# DATA 4MtIykcTNVJVFZPdavXEjm21RBf6x2RbNiOWxcNKOtmpIvqKo98w7zmqORS5sC3fEd64R5h1uueeUVn7cZf77akmrGnJqo/fdeIT
# DATA dMg66Us7fp/RoF1ze+1a3DmfvOPt3pOhXQw9C0IAeGlThBMb/iNlN6dSgrXK3oThJyzC29reb21uiYv4A/AG001LNRHV3Ij5ewCm
# DATA wyuhpwUcuphgpJoS3ADM+/DseDGFOwfO9KGMU/KCiRNLlOP5AGTGiF2Dp5O0D0RyWaT+1g3ZElMSZ4AS+/qNEQcDpSjiYnXZW1mF
# DATA 9CNQPJ/rVljd4U5q6m4rxNAUjg+Xxg1zCU8+T8VXvQBOx7JXgenYckNUm9TwRdR0jb4s/lbXQJ5O5Gylj4kjjGqLlt81JMQhxwKo
# DATA wnFkcp084B+AxeVbG6i6IcR1DOkKrxCvkqjTjgPCMEcxZ9MuXsBkwCNd8Iz4o6is3zUDCZZA8fj6ylJKnAq8w3Fv2GJNxk+yL0ZN
# DATA UOh+fXf30c6+xZlUl3FkohaCHRcSVFX1A5DCzcQCJuGJoZhJDXi46t6B9rATUM3EDsD47ADJcNdUwJRlXBxxcAqt+YVxXPnh1cxE
# DATA j07bA597os4YCQCRPciEAArj9hFh4gQ5jPwRdaYG40wL5sqS63Y2wEHg3qO9dz3/z/NQIBV5D/vDrADi5akQ33o/7Zo7kMZdDC1G
# DATA qJYN/JPm0pk+EMPVmXw6yUfZ3PQtcjak5SDOrGhJHXLznmw6VFUFF8v7hURZMq4cQmY/Gbc73RxnezqHR4YT5FRiaKiEMOefBiok
# DATA iuGTVqeXIG6ZBbXkDQRCCGU/kV1Ag0RaZ+2BqK5DNi8k1pnj2Fm7X2893Ly/iy4mOJzNXYsnpO4B+JqyA+inr5T+2Zs898k5e/MY
# DATA 6sBQDHdKfI5/9tYyzt7gy5pl4sGtvqZ7dc0tcjgMQrY/e2BXOLDsCpxT6zsZp9Zc65//xFCObK78RQcFBNRRmL1eh6rJeozFrWph
# DATA W+vr9KyYsYjGnLh6N3tPBiK2nfwaqRSbokohLMZMpELWqZUR5g3AAA0AQxOa48SSssNaSPGeAjHUqi2qUP3A6EsP209BCQY0AAVc
# DATA 9Ry+dA+UP6iUS22PQergVNFiX4mlU8iU1R1z+/Cg14kloxWPQHRQ54mlXbIcPULEVrgiVpVFeDMEM3Fd3N1vqQgilpdqfqjTQtjd
# DATA U50sOUX1QMFxXOabT7n57PbdiwMuGIrqmoOEU7a4NWAn0EQGQwFArS0swCJbssIVBYRrvxHOxZqvfIg5h3KxOuOC6R9jee6OZPT3
# DATA QAxAP8JML00EtR6De6CjlpIxbYWcVFp0K2wdjbsc/YQSyWxmSdF5iISiA/6M/QK5bdgNMd+G8Knb7hewlDALaKhrUJNRncT3YkAg
# DATA SY0wxE0j927NnD59cim4b2MJDVGjGL72XbPoqmZfy69yDnRfmiE55Fok3peSfK/9HvFS4lvo8FBi2MvwZHKMCkS4qrTxBNjaWH+w
# DATA qcfmp1+lE1eqKhHXBnxC42bGaqI/BFdMa5lWL+5JU7mgPjfDJ6EjG92kpC9hmeAcHApggjq9Qc14c6P+/a1HDx7gLyAXyP1H+abU
# DATA 15AI8fry0lJYBs/Y1uvbD3ce1Pfx5Le3dj560NAyUp7QmdLnjKO6moTTOzaZYJicOECeYAJmT5EMlxefpQhyJcEK9/v2Tp33e1Dg
# DATA YM5kgHo0A3hAOfaYZW2ZevrMTLV6GPsncNFKARlB3eDdJTdxDeYDaJF2k8dJ6np7//jA657OncUpuxJ7atqY1LA2w9jbSxgd3b6s
# DATA QBeaeifdKRoZkxCcJ6h0gxZ9ggN8no4QgyK6FWiAnn63LXoIcGaH4+GTBJITs9YCoGeAAibd/nklzC3T1CGpF/70H3NZWdIFN4s8
# DATA ApYYMV3G0lcz3UisXcSw9eydkkOLDNp8uW1qBqEWs9vEIaMV0T6d/DxO0/GYIw/hHW0WnDNEtJhWbVCXfPMm57yM24/F4NHNoape
# DATA Ytdydq5RXdJuN1zQv8gqXDNRyAVhM2QsmpQL0+x3JO89kGzKDZUjA/MDj9rIzoyJHFutQm8w6IaCcvE5xoky3AG5SktHa9eGyzig
# DATA CFhe8kHILcAcFyQHJvRWQG4Jiu4uwrbup4OzLVorIKYUzA0JF8bvW/eKmVqxoMAu85BBw0LU2txO0TLZ85d5ulnTbFFdoFP+7YbX
# DATA 8in6DGBdpehmKxzgqpuau8fc/gO8X1oHmtLSS18H/+5Nv7TQlb9k3MR1LAU6mpRSr+ZX1zqnqF1msdewIXuWLtfSULyUPvOKlvas
# DATA DqZ2bha64JUGoBybaNXBnUeutsuw8zUF7hNb9R/Ud52GXo22B12FqYuCxo+HYqDtPvDjZHp83DvqoWMXxPXJGEUI0QKtA8xKW1zg
# DATA TnsJgtp4oegmUJfJ8RhdQeFRSpiFan4exsRuwXQ1wAXKQLksVsv4hGtvpoaAvzyyVzbCV847Q0q9GUp35flKF6aQIl26vmptu+vP
# DATA yqwnPKYrKeJTJZGvR/2epur2VPJhB5hSqhp+ps7+61HNm1r5vxQVfC4Z9zoV8jOclyDg3Co0lxo+k4CvS/lu6N2vonF39dZpJ/pL
# DATA +53lwibP0Fn3BsfDkGaew0qz4MJ1JBIhAOWuIzmdU88Nv5smhJB2fQbJFa9FcY69YO35bBK+ZsV5K2yjN9SaRGUn1ZzqONQ0aRU7
# DATA T1m3Q8yX1erYG/tUQjcwIP2aMdPh85ui1Nys0QaIwPb2PsfjWFxUl2BB7O+271nnpIlDgEHMrc2tt7dbb4sNzvUBZRdT40kCFdS3
# DATA 9nffNWtAwnYcuJxlojMdFknncFiY6/5v7087B4NBfHrkZq6Iy3/TiXsot89HL36Jebk+gK+WB0PKvUimBKxlwEzkUjyTclsIANC/
# DATA sgxLd3TlqvImRhTWIKowT8jPTI010jKrq/Fz6Kz9dpqqWoMMaFMi0k9KafRM72iYgAbxArVBwkhIyh2aXg9XDuY5UrQe3/i+TEyj
# DATA l+mZ+nhR5cQ2z2SFFyrEQ7zCv4U38MXB4IYKAUjvRyirtHEweQOKvqOvQsF2i3O5+siNCRek3fraxrvxPF2Z61p2heuZ5WDPVKAW
# DATA R7PKV2p69a7o6GSCNARaRzblRdmAUKB+mXUzunLzr0b3SKsM7VGKXcTFP2ufw3ULMy61o0EXcONHlCVG51mqLMzUzip65gmthelK
# DATA qmhkKUkGStjF6tLZ4FfEnf9ZM2MrxxpklatCrk7IM/fJ5ecvfhXRSSp7Telg8vFdfYM5bAvJqmQcXYYVUwI8hrmxaRz8uthyKj27
# DATA 2xW2UHjZ5yJoxuZoPdzce7i2v/5O/DKrzImVYJH/9fK3frbUP2CmVEin9wtKIRjPWNSZ17U8Js9Zop5jds0W8sJVp+p8qN1AthPf
# DATA 6Sc7FVFxZvVu9hwn/4ORRsd12JydTifbvyBsGbATjUBInJmjKNjrixRx+QqGnUxt1FdqBH8VUdL46kEYMhBEGKGGvRMdnlOM6WjY
# DATA G0wq0Y6YBAgkjnZQ0bI46E7gkh2olZUNEJ06LOH9RrQRHQ1HkNdMKTo7vfbJYJhMekegwpwM6Xw5kmnRr2SyT7HHt0wI+/xqUGM7
# DATA zDR9XZkXeeRPvs3cMuFw6EMpV3h9Ck/7IpWxyaRlC9dJzx4to+KaFgUD8Pfe3duvP2ztrK1/DzKmSM8mcRHcebQfZ400mDfV2APr
# DATA ePLs2Ntg0CECcIz0r9/Jagnnf1bGVuOYkglb+dYbVFhdSb3HE+cGvDmJ0K/mH5JLgoLrlFS8n/USMQknNviPp1JKLa1ywAx6T/cQ
# DATA f7Fg5ris7J9SSsSTh72nm4OSlQCzgi8hr6JXZXoABAZoTfDVxFTOgDYQrD2841wXF3EaDCgavBS1Ox3e78l0JHqFkSDqxWLgHUBv
# DATA 4dtp4Y5nkwzUreCjRN8LGHPPfaEp4fyhhXBa0aKZd4DY4ZmoU1TDqk7PvGptQkIkGPXPZSyZ2AIlxBBz3jocds5tXA0spG6cAXtE
# DATA d9BpSVzBApRKK0RgioV4nSA0ywCIITNiSkDFgJIyUIEFsVhCiEVEW4jzNv2gOziZSIkbjFkwbtffFF/Xbyeh0T9BwzSJGFiHNeWn
# DATA uHhp9GcGxmcTlQkHoMUzwm3IgzwfMkUjrACIpu1xt8VoAdgbHi3jI5igxASRIP5zDwGJ8eaDLRTTLbt47iHlrS7dBgFLmrfit7d3
# DATA 721ubNS34oscKl55u5DZSMFH8359n7xt8RdSM0O+WJIj4mx7uO7YCmCa0byxL1w4RDZH+5SOIAHBpxAvgpKbQvsXU/1ss3qjtNhQ
# DATA NVlhnTqb19vTk25qRyU6Y0p/6M2mhHdazMYFJ/xEuB2ufHURZOlzis0j+jl9Wrr6NBLBcTTv/L2hUPKXbN1yR6Yo2CvRfiDyOGfP
# DATA drb3XrZrfeTIisIMJtSCBI4+5240M0mM6yNsaRXmafG2/XF7kBx3x+U6HG4UK8jqN35bUEallwjm2Jto1dxS9B24tRR0GVRZ2iC5
# DATA 10bMjPNpICDS6uG5g7CfTl+Kme4YhggLNUtEOJyfCeOFvgIuEIh3gnHxjEu2233cQ/XCxde9ZUOEiT19SeLEzbfYPqJ4yr9Oqly5
# DATA c/eviChhxQIYDjo07KugTc2pOf4fOtSQfWmSGG3FCslHul/N/GS/cqWzIZXISSz8hrz/M5C3rcb9mgjbpGnPNnMddJwuU1uXg1Xr
# DATA cgCmu7e3H21tuJeDr1QtanXo2+TBoxRAsJ1M31LS96yKcypLjaTHdAVdkruOxlx0hi0hDwI8nHXHNH8HnhAuQGoV6ZhDy+R7zUMp
# DATA hQhovKKg+pCEjedhLEDn5ZC10/0dvxZmhy0zpuDe9vr36iaVm/VZHqPocWMqnyZSAUUuOiWphiHMdSxUDVYrga7vmo4JrKjCP63j
# DATA ISYLwgSrPfCH5+SaQEetFkgxrVYssx6PE3TkEPsPP1fWxidTgDHcwV9Upi2wkLaEDHTUahWNNyE/WavNrxS0iyM6b+6gBpyBhvGb
# DATA uJ8NR5NF5bIpLTfBysyT9uh0CMjGNQI5RvFQO006yAYIky6DTsVUlCUSJpaVoSXNzGHIOMjMQqQ8L76Z9nu/fdjtZ/yOZrbsJsAb
# DATA NL0CVJtm/M7ovRklGJeSO8HBrFwW/0BpqX+CUFU8TLvTHttYl1x0yT10860/hbv47pTy3ZBbCe1tBVsNuUKAVnRSBdFQxQ6F1XFA
# DATA C2nmDXyLzBv4UUwYf8LV4c+4EvwZZ12io4fbJQoycSYBeN9tioOf8DPPNH/jWc1uxKNOC9LNhnB1m87VAO8IXS1ia+q6ihV0WJXT
# DATA ll2ZuccyatT4E/gQv/Y6em1CqPSkl3arKi78zTf/vvn3zb9v/n0V//43/9K0lAB4DwA=
# END_REMNACUST_HELPERS_V1
REMNACUST_INSTALLER_PAYLOAD_V1
if [[ $EUID == 0 ]]; then
    bash "$directory/installer.sh" "$@"
else
    sudo bash "$directory/installer.sh" "$@"
fi
